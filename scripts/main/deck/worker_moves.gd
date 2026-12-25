class_name WorkerMoves
extends RefCounted
## One villager from one job to another: who goes, where to, and the way back.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const ORDER_UNDO := preload("res://scripts/main/worker_order_undo.gd")
const JOBS: Array[String] = ["food", "wood", "gold"]
## In tiles from the nearest building that takes the food. What lies farther but near
## home comes after all the rest.
const ANIMAL_TILES := 11.0
const BERRY_TILES := 16.0
## No place this near to an armed enemy, an enemy Town Center or Watch Tower.
const DANGER_TILES := 9.0
## The walk there is made once, the walk to the drop-off again and again.
const WALK_WEIGHT := 0.25
const ROUTE_CHECKS := 8
## Online the numbers follow about a second after the order.
const PENDING_MSEC := 1500

var main: Node2D
var deck: ControlDeck
## The moves one Undo takes back: {"job", "entries", "sources", "key", "until"}.
var _group: Dictionary = {}
var _groups: int = 0
var _restorer: RefCounted = ORDER_UNDO.new()
var _pending: Array[Dictionary] = []


func setup(for_main: Node2D, for_deck: ControlDeck) -> void:
	main = for_main
	deck = for_deck


## Index of the villager who goes, or -1. Each of `workers` is {"job": food,
## wood, gold, idle, build, moving or recovering, "heavy": more than half a
## load, or enemies beside him so that he would run, "distance": to the place}.
## An idle one, else one from the job he has most of in `stocks`, of equals the
## largest, loaded or not, but never the last of a job.
static func donor(workers: Array[Dictionary], job: String, stocks: Dictionary = {}) -> int:
	var idle: int = _best(workers, "idle")
	if idle >= 0:
		return idle
	var givers: Array[String] = JOBS.filter(func(each: String) -> bool: return each != job and _count(workers, each) > 1)
	var rank: Callable = func(giver: String) -> Array: return [int(stocks.get(giver, 0)), _count(workers, giver)]
	var most: Array = givers.reduce(func(so_far: Array, each: String) -> Array: return rank.call(each) if rank.call(each) > so_far else so_far, [-1, 0])
	var loaded: int = -1
	for giver: String in givers:
		if rank.call(giver) != most:
			continue
		var one: int = _best(workers, giver)
		if not workers[one]["heavy"]:
			return one
		if loaded < 0:
			loaded = one
	return loaded


static func _count(workers: Array[Dictionary], job: String) -> int:
	return workers.reduce(func(sum: int, each: Dictionary) -> int: return sum + int(each["job"] == job), 0)


static func _best(workers: Array[Dictionary], job: String) -> int:
	var best: int = -1
	for index: int in workers.size():
		var one: Dictionary = workers[index]
		if one["job"] != job:
			continue
		if best < 0 or (one["heavy"] != workers[best]["heavy"] and not one["heavy"]) \
				or (one["heavy"] == workers[best]["heavy"] and one["distance"] < workers[best]["distance"]):
			best = index
	return best


## Sends one more villager to `job`, with `only_idle` nobody who works. Returns
## {"worker", "source", "at"} or {"why": "busy" | "danger" | "nothing" | "offline"}.
func send(job: String, only_idle: bool = false) -> Dictionary:
	var found: Dictionary = _places(job)
	var places: Array[Dictionary] = found["places"]
	var units: Array[Villager] = villagers()
	var goal: Vector2 = places[0]["at"] if not places.is_empty() else _home()
	var facts: Array[Dictionary] = _describe(units, goal)
	var chosen: int = donor(facts, job, ResourceManager.get_all_resources(0))
	if chosen < 0 or only_idle and facts[chosen]["job"] != "idle":
		return {"why": "busy"}
	var worker: Villager = units[chosen]
	var source: String = facts[chosen]["job"]
	var sent: Dictionary = {"worker": worker, "source": source, "at": worker.global_position}
	if NetworkSession.is_client():
		if places.is_empty() and job == "food":
			return {"why": "danger" if found["danger"] else "nothing"}
		if not NetworkSession.send_command("allocate", {"source": source, "destination": job}):
			return {"why": "offline"}
		_pending.append({"to": job, "id": worker.get_instance_id(), "until": Time.get_ticks_msec() + PENDING_MSEC})
		_remember(job, source, [])
		return sent
	var before: Array[Dictionary] = note_orders([worker])
	if not _go(worker, job, places):
		return {"why": "danger" if found["danger"] else "nothing"}
	main._supersede_worker_orders(0, [worker])
	seal_orders(before)
	_remember(job, source, before)
	return sent


## Whom `send` would take for a place the player chose himself: {"worker",
## "source"}, or {}.
func spare(job: String, place: Vector2) -> Dictionary:
	var units: Array[Villager] = villagers()
	var facts: Array[Dictionary] = _describe(units, place)
	var chosen: int = donor(facts, job, ResourceManager.get_all_resources(0))
	return {} if chosen < 0 else {"worker": units[chosen], "source": facts[chosen]["job"]}


## He went there. `before`: from `note_orders`, empty online. The line for it.
func note_spare(job: String, spared: Dictionary, before: Array[Dictionary]) -> String:
	if NetworkSession.is_client():
		_pending.append({"to": job, "id": spared["worker"].get_instance_id(), "until": Time.get_ticks_msec() + PENDING_MSEC})
	_remember(job, spared["source"], before)
	return summary(job, spared["source"])


## Online the map shows them idle until the server has answered.
func note_sent(workers: Array[Villager], job: String) -> void:
	for worker: Villager in workers:
		_pending.append({"to": job, "id": worker.get_instance_id(), "until": Time.get_ticks_msec() + PENDING_MSEC})


func is_sent(worker: Villager) -> bool:
	return _pending.any(func(move: Dictionary) -> bool: return move["id"] == worker.get_instance_id() and Time.get_ticks_msec() < move["until"])


## What the moves one after another add up to: "Wood: 2 idle, 1 from Food".
func summary(job: String, source: String) -> String:
	var sources: Dictionary = _group.get("sources", {}) if _group.get("job", "") == job and _is_open() else {source: 1}
	var parts: PackedStringArray = []
	for each: String in ["idle", "food", "wood", "gold"]:
		var count: int = sources.get(each, 0)
		if count > 0:
			parts.append(("%d idle" % count) if each == "idle" else "%d from %s" % [count, each.capitalize()])
	if parts.size() == 1 and sources.has("idle"):
		parts[0] += " villager" if int(sources["idle"]) == 1 else " villagers"
	return "%s: %s" % [job.capitalize(), ", ".join(parts)]


func _go(worker: Villager, job: String, places: Array[Dictionary]) -> bool:
	var map: Node2D = main.game_map
	var here: Vector2i = map.world_to_tile(worker.global_position)
	var cost: Callable = func(entry: Dictionary) -> float: return entry["score"] + Vector2(here - map.world_to_tile(entry["at"])).length() * WALK_WEIGHT
	var ranked: Array[Dictionary] = places.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return cost.call(a) < cost.call(b))
	var checks: int = 0
	for entry: Dictionary in ranked:
		if entry.has("seen"):
			if worker.command_gather_last_observed(job, entry["at"], int(entry["seen"]), false):
				return true
			continue
		var place: Node2D = entry["node"]
		if not map.is_resource_target_available_to_worker(place, job, 0, worker):
			continue
		if checks >= ROUTE_CHECKS:
			break
		checks += 1
		if map.can_reach_resource(worker.global_position, place) and worker.command_gather(place):
			return true
	return false


## Good places for a job, best first, seen from the building that takes it.
## {"places": [{"score", "at", "node"}, ...], "danger": some were left out because
## of enemies}. Wood or gold the player saw earlier has its id in "seen" instead
## of a "node": out of sight, but often nearer than what the Scout sees now.
func _places(job: String) -> Dictionary:
	var map: Node2D = main.game_map
	var takers: Array[Vector2i] = []
	var nodes: Array[Node2D] = []
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or entry.state != BuildingBase.State.ACTIVE:
			continue
		if entry.is_drop_off_point(job):
			takers.append(map.world_to_tile(entry.global_position))
		if job == "food" and entry.provides_food:
			nodes.append(entry)
	for entry: Variant in map.resource_nodes.values():
		if is_instance_valid(entry):
			nodes.append(entry)
	if job == "food":
		nodes.append_array(map.get_wildlife_nodes())
	var dangers: Array[Vector3] = _dangers()
	var ranked: Array[Dictionary] = []
	var danger: bool = false
	var haul_from: Callable = func(tile: Vector2i) -> float:
		return takers.reduce(func(least: float, taker: Vector2i) -> float: return minf(least, Vector2(tile - taker).length()), 100.0 if takers.is_empty() else INF)
	for node: Node2D in nodes:
		if not map.is_resource_target_available_to_worker(node, job, 0):
			continue
		var tile: Vector2i = map.world_to_tile(node.global_position)
		var haul: float = haul_from.call(tile)
		var score: float = haul
		if job == "food":
			if node is BuildingBase:
				score += 2000.0
			elif haul > (ANIMAL_TILES if node is WildlifeNode else BERRY_TILES):
				if not (main.deck_orders.handlers[&"jobs"] as MapJobs).is_near_home(node.global_position):
					continue
				score += 3000.0
			elif not node is WildlifeNode:
				score += 1000.0
		if not map.is_resource_target_visible_to_player(node, 0):
			continue
		if _near_danger(tile, dangers):
			danger = true
			continue
		ranked.append({"score": score, "at": node.global_position, "node": node})
	var memory: Node = map.get("fog_memory") as Node
	if job != "food" and is_instance_valid(memory):
		var seen: Dictionary = memory.nearest_remembered_resource(job, _home(), 0)
		if not seen.is_empty():
			if _near_danger(seen["tile"], dangers):
				danger = true
			else:
				ranked.append({"score": haul_from.call(seen["tile"]), "at": seen["position"], "seen": seen["id"]})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] < b["score"])
	# With enemies at the door it is no time for a new Farm or a Scout either.
	return {"places": ranked, "danger": danger or _near_danger(map.world_to_tile(_home()), dangers)}


func _dangers() -> Array[Vector3]:
	return TouchEconomy.of(main).finder.dangers(0, true)


static func _near_danger(tile: Vector2i, dangers: Array[Vector3]) -> bool:
	return dangers.any(func(danger: Vector3) -> bool: return Vector2(tile).distance_to(Vector2(danger.x, danger.y)) <= danger.z)


func _home() -> Vector2:
	return main._player_town_center.global_position if is_instance_valid(main._player_town_center) else Vector2.ZERO


## Those on the map: who shelters in a building takes no orders.
func villagers() -> Array[Villager]:
	var units: Array[Villager] = []
	for entry: Variant in main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and entry.is_inside_tree() and entry.current_state != UnitBase.State.DEAD:
			units.append(entry)
	return units


func _describe(units: Array[Villager], goal: Vector2) -> Array[Dictionary]:
	var now: int = Time.get_ticks_msec()
	_pending = _pending.filter(func(each: Dictionary) -> bool: return each["until"] > now)
	var dangers: Array[Vector3] = _dangers()
	var facts: Array[Dictionary] = []
	for worker: Villager in units:
		var job: String = "build" if (main.deck_orders.handlers[&"build"] as BuildOrders).is_last_walker(worker) else STRATEGY._worker_source(worker)
		for move: Dictionary in _pending:
			if move["id"] == worker.get_instance_id():
				job = move["to"]
		facts.append({"job": job, "distance": worker.global_position.distance_to(goal),
			"heavy": worker.carried_amount * 2 > worker.carry_capacity or _near_danger(main.game_map.world_to_tile(worker.global_position), dangers)})
	return facts


# --- Undo ---

## What these villagers do now, so that `send_back` can restore it. Call
## `seal_orders` once they have their new order.
func note_orders(workers: Array) -> Array[Dictionary]:
	var entries: Array[Dictionary] = main._worker_order_undo.capture(0, workers)
	for entry: Dictionary in entries:
		entry["before"] = _order_number(entry)
	return entries


func seal_orders(entries: Array[Dictionary]) -> void:
	for entry: Dictionary in entries:
		entry["mark"] = _order_number(entry)


## Those who have no newer order since `seal_orders`.
static func still_ours(entries: Array[Dictionary]) -> Array[Dictionary]:
	return entries.filter(func(entry: Dictionary) -> bool: return _order_number(entry) == entry["mark"])


## Only who still does what he was told then goes back. False when nobody does.
func send_back(entries: Array[Dictionary]) -> bool:
	return put_back(still_ours(entries).filter(func(entry: Dictionary) -> bool: return not entry["worker"].get_ref().has_active_build_order()))


## The newest order was no order: they go back, and Undo no longer names them.
## `source`: the job one of them was spared from, or "" when they stood idle.
func take_back(entries: Array[Dictionary], source: String) -> void:
	if source == "" or _group.get("entries", []).size() <= 1:
		deck.undo.pop()
		return
	send_back(entries)
	_group["entries"].erase(entries[0])
	_group["sources"][source] = int(_group["sources"].get(source, 1)) - 1
	deck.undo.push("%d to %s" % [_group["entries"].size(), _group["job"].capitalize()], UndoStack.SECONDS, send_back.bind(_group["entries"]), _group["key"])


func put_back(ours: Array[Dictionary]) -> bool:
	_restorer.remember(0, ours, ours.map(func(entry: Dictionary) -> Villager: return entry["worker"].get_ref()))
	_restorer.restore(0, int(_restorer.status(0).get("id", 0)), main.game_map)
	for entry: Dictionary in ours:
		# An older order of the same man can now be undone as well.
		entry["worker"].get_ref().set_meta(ORDER_UNDO.REVISION_META, entry["before"])
	return not ours.is_empty()


## Every order of the player gives a villager the next number. -1: he is gone.
static func _order_number(entry: Dictionary) -> int:
	var worker: Variant = entry["worker"].get_ref()
	return int(worker.get_meta(ORDER_UNDO.REVISION_META, 0)) if is_instance_valid(worker) else -1


## Adds `later` to `entries`. Who is in there already keeps his older place to go back to.
static func join(entries: Array, later: Array[Dictionary]) -> void:
	for entry: Dictionary in later:
		var again: Array = entries.filter(func(older: Dictionary) -> bool: return older["worker"].get_ref() == entry["worker"].get_ref())
		if again.is_empty():
			entries.append(entry)
		else:
			again[0]["mark"] = entry["mark"]


## The server cannot take a villager's order back, so online there is no Undo:
## the moves only add up in the line.
func _remember(job: String, source: String, entries: Array[Dictionary]) -> void:
	if _group.get("job", "") != job or not _is_open():
		_groups += 1
		_group = {"job": job, "entries": [] as Array[Dictionary], "sources": {}, "key": StringName("moves:%d" % _groups)}
	_group["sources"][source] = int(_group["sources"].get(source, 0)) + 1
	_group["until"] = Time.get_ticks_msec() + int(UndoStack.SECONDS * 1000.0)
	if NetworkSession.is_client():
		return
	join(_group["entries"], entries)
	deck.undo.push("%d to %s" % [_group["entries"].size(), job.capitalize()], UndoStack.SECONDS, send_back.bind(_group["entries"]), _group["key"])


## The newest thing that can be undone is still this group.
func _is_open() -> bool:
	if NetworkSession.is_client():
		return Time.get_ticks_msec() < int(_group.get("until", 0))
	return deck.undo.newest().get("key", &"") == _group.get("key", &"none")
