class_name WorkerMoves
extends RefCounted
## One villager from one job to another: who goes, where to, and the way back.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const ORDER_UNDO := preload("res://scripts/main/worker_order_undo.gd")
const JOBS: Array[String] = ["food", "wood", "gold"]
## In tiles from the nearest building that takes the food.
const ANIMAL_TILES := 11.0
const BERRY_TILES := 16.0
## No place with an armed enemy this near, in tiles.
const DANGER_TILES := 7.0
## Beside an enemy Town Center or Watch Tower it is never safe.
const TOWER_TILES := 9.0
## The walk there is made once, the walk to the drop-off again and again.
const WALK_WEIGHT := 0.25
const ROUTE_CHECKS := 8
## Online the numbers follow about a second after the order.
const PENDING_MSEC := 1500

var main: Node2D
var deck: ControlDeck
## The moves one Undo takes back: {"job", "label", "entries", "sources"}.
var _group: Dictionary = {}
var _groups: int = 0
var _restorer: RefCounted = ORDER_UNDO.new()
var _pending: Array[Dictionary] = []


func setup(for_main: Node2D, for_deck: ControlDeck) -> void:
	main = for_main
	deck = for_deck


## Index of the villager who goes, or -1. Each of `workers` is {"job": food,
## wood, gold, idle, build, moving or recovering, "heavy": more than half a
## load, "distance": to the place}. Without `from`: an idle one, else one from
## the largest job, but never the last of a job. With `from` that job gives,
## its last one too: the player named it.
static func donor(workers: Array[Dictionary], job: String, from: String = "") -> int:
	if from != "":
		return -1 if from == job or from not in JOBS else _best(workers, from)
	var idle: int = _best(workers, "idle")
	if idle >= 0:
		return idle
	var givers: Array[String] = JOBS.filter(func(each: String) -> bool: return each != job and _count(workers, each) > 1)
	givers.sort_custom(func(a: String, b: String) -> bool:
		var more: int = _count(workers, a) - _count(workers, b)
		return more > 0 if more != 0 else JOBS.find(a) < JOBS.find(b))
	var loaded: int = -1
	for giver: String in givers:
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


## Sends one more villager to `job`. Returns {"worker", "source", "at"} or
## {"why": "busy" | "danger" | "nothing" | "offline"}.
func send(job: String, from: String = "") -> Dictionary:
	var found: Dictionary = _places(job)
	var places: Array[Array] = found["places"]
	var units: Array[Villager] = _villagers()
	var goal: Vector2 = places[0][1].global_position if not places.is_empty() else (main._player_town_center.global_position if is_instance_valid(main._player_town_center) else Vector2.ZERO)
	var facts: Array[Dictionary] = _describe(units, goal)
	var chosen: int = donor(facts, job, from)
	if chosen < 0:
		return {"why": "busy"}
	var worker: Villager = units[chosen]
	var source: String = facts[chosen]["job"]
	var sent: Dictionary = {"worker": worker, "source": source, "at": worker.global_position}
	if NetworkSession.is_client():
		if places.is_empty() and job == "food":
			return {"why": "danger" if found["danger"] else "nothing"}
		if not NetworkSession.send_command("allocate", {"source": source, "destination": job}):
			return {"why": "offline"}
		_pending.append({"from": source, "to": job, "id": worker.get_instance_id(), "until": Time.get_ticks_msec() + PENDING_MSEC})
		return sent
	var before: Array[Dictionary] = main._worker_order_undo.capture(0, [worker])
	if not _go(worker, job, places):
		return {"why": "danger" if found["danger"] else "nothing"}
	var mark: int = int(worker.get_meta(ORDER_UNDO.REVISION_META, 0))
	main._supersede_worker_orders(0, [worker])
	_remember(job, source, before, mark)
	return sent


## The nearest villager who may be sent to build: idle, else from a job.
func nearest_free(place: Vector2) -> Villager:
	var units: Array[Villager] = _villagers()
	var facts: Array[Dictionary] = _describe(units, place)
	var best: int = _best(facts, "idle")
	if best < 0:
		for index: int in facts.size():
			if facts[index]["job"] in JOBS and (best < 0 or facts[index]["distance"] < facts[best]["distance"]):
				best = index
	return units[best] if best >= 0 else null


## What the moves of the current Undo add up to: "Wood: 2 idle, 1 from Food".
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


## True when an armed enemy one can see, or an enemy tower one knows, is near.
func is_dangerous(place: Vector2) -> bool:
	return _near_danger(main.game_map.world_to_tile(place), _dangers())


func _go(worker: Villager, job: String, places: Array[Array]) -> bool:
	var map: Node2D = main.game_map
	var here: Vector2i = map.world_to_tile(worker.global_position)
	var ranked: Array[Array] = []
	for entry: Array in places:
		var walk: float = Vector2(here - map.world_to_tile(entry[1].global_position)).length()
		ranked.append([entry[0] + walk * WALK_WEIGHT, entry[1]])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var checks: int = 0
	for entry: Array in ranked:
		var place: Node2D = entry[1]
		if not map.is_resource_target_available_to_worker(place, job, 0, worker):
			continue
		if checks >= ROUTE_CHECKS:
			break
		checks += 1
		if map.can_reach_resource(worker.global_position, place) and worker.command_gather(place):
			return true
	if job == "food":
		return false
	# Nothing in sight: the nearest one the player has seen before.
	var memory: Node = map.get("fog_memory") as Node
	if not is_instance_valid(memory):
		return false
	var seen: Dictionary = memory.nearest_remembered_resource(job, worker.global_position, 0)
	return not seen.is_empty() and not is_dangerous(seen["position"]) and worker.command_gather_last_observed(job, seen["position"], int(seen["id"]), false)


## Good places for a job, best first, seen from the building that takes it.
## {"places": [[score, node], ...], "danger": some were left out because of enemies}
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
	var dangers: Array[Array] = _dangers()
	var ranked: Array[Array] = []
	var danger: bool = false
	for node: Node2D in nodes:
		if not map.is_resource_target_available_to_worker(node, job, 0):
			continue
		var tile: Vector2i = map.world_to_tile(node.global_position)
		var haul: float = 100.0 if takers.is_empty() else INF
		for taker: Vector2i in takers:
			haul = minf(haul, Vector2(tile - taker).length())
		var score: float = haul
		if job == "food":
			if node is WildlifeNode:
				if haul > ANIMAL_TILES:
					continue
			elif node is BuildingBase:
				score += 2000.0
			elif haul > BERRY_TILES:
				continue
			else:
				score += 1000.0
		if not map.is_resource_target_visible_to_player(node, 0):
			continue
		if _near_danger(tile, dangers):
			danger = true
			continue
		ranked.append([score, node])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return {"places": ranked, "danger": danger}


## [[tile, radius], ...]
func _dangers() -> Array[Array]:
	var map: Node2D = main.game_map
	var found: Array[Array] = []
	for enemy: UnitBase in map.get_visible_enemy_units_for_player(0):
		if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.damage > 0.0 \
				and enemy.unit_type != UnitData.UnitType.SCOUT and not (enemy is Villager and enemy.current_state != UnitBase.State.ATTACKING):
			found.append([map.world_to_tile(enemy.global_position), DANGER_TILES])
	var memory: Node = map.get("fog_memory") as Node
	if is_instance_valid(memory):
		for seen: Dictionary in memory.buildings.values():
			if int(seen.type) in [BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.WATCH_TOWER]:
				found.append([seen.tile, TOWER_TILES])
	return found


static func _near_danger(tile: Vector2i, dangers: Array[Array]) -> bool:
	return dangers.any(func(danger: Array) -> bool: return Vector2(tile - (danger[0] as Vector2i)).length() <= danger[1])


func _villagers() -> Array[Villager]:
	var units: Array[Villager] = []
	for entry: Variant in main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and entry.current_state != UnitBase.State.DEAD:
			units.append(entry)
	return units


func _describe(units: Array[Villager], goal: Vector2) -> Array[Dictionary]:
	var now: int = Time.get_ticks_msec()
	_pending = _pending.filter(func(each: Dictionary) -> bool: return each["until"] > now)
	var facts: Array[Dictionary] = []
	for worker: Villager in units:
		var job: String = STRATEGY._worker_source(worker)
		for move: Dictionary in _pending:
			if move["id"] == worker.get_instance_id():
				job = move["to"]
		facts.append({"job": job, "heavy": worker.carried_amount * 2 > worker.carry_capacity, "distance": worker.global_position.distance_to(goal)})
	return facts


# --- Undo ---

func _remember(job: String, source: String, before: Array[Dictionary], mark: int) -> void:
	if _group.get("job", "") != job or not _is_open():
		_groups += 1
		_group = {"job": job, "label": "", "entries": [], "sources": {}, "key": StringName("moves:%d" % _groups)}
	_group["sources"][source] = int(_group["sources"].get(source, 0)) + 1
	for entry: Dictionary in before:
		var worker: Villager = entry["worker"].get_ref()
		for older: Dictionary in _group["entries"]:
			if older["worker"].get_ref() == worker:
				entry = older
		entry["before"] = entry.get("before", mark)
		entry["mark"] = int(worker.get_meta(ORDER_UNDO.REVISION_META, 0))
		if entry not in _group["entries"]:
			_group["entries"].append(entry)
	_group["label"] = "%d to %s" % [_group["entries"].size(), job.capitalize()]
	deck.undo.push(_group["label"], UndoStack.SECONDS, _undo.bind(_group), _group["key"])


## The newest thing that can be undone is still this group.
func _is_open() -> bool:
	return deck.undo.newest_label() != "" and deck.undo.newest_label() == _group.get("label", "")


## Only who still does what this move told him goes back.
func _undo(group: Dictionary) -> void:
	var entries: Array[Dictionary] = []
	var workers: Array = []
	for entry: Dictionary in group["entries"]:
		var worker: Variant = entry["worker"].get_ref()
		if is_instance_valid(worker) and int(worker.get_meta(ORDER_UNDO.REVISION_META, 0)) == entry["mark"] and not worker.has_active_build_order():
			entries.append(entry)
			workers.append(worker)
	_restorer.remember(0, entries, workers)
	_restorer.restore(0, int(_restorer.status(0).get("id", 0)), main.game_map)
	for entry: Dictionary in entries:
		# An older move of the same man can now be undone as well.
		entry["worker"].get_ref().set_meta(ORDER_UNDO.REVISION_META, entry["before"])
