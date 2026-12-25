class_name TouchEconomy
extends Node2D
## What the player's economy needs beyond the deck, one node per match:
## - Job memory (authority): what each villager of a person last worked on. Who
##   stands idle goes back to it or on to the next work by himself (WorkFinder).
## - "Back to work" for those hidden by hand, and which Town Centers stand still.
## - find_site and place_at: the tidy spot for a building, paid and founded.
## - A Farm by the home Town Center for a worker whose food ran out.
##
## Network: ext commands `back_to_work`, `dropoff` and `lure` (the authority
## runs the same functions). Placement reuses the built-in `place` command.

const SECTION := "villagers"
const NO_WORK_TEXT := "No work in reach. Tap Build, then Camp."
## Standing about this long, a villager looks for work.
const STANDS_SECONDS: float = 3.0
const LOOK_AGAIN_SECONDS: float = 3.0
## One whose source is empty does not stand that long.
const RAN_OUT_SECONDS: float = 0.9
## So long nobody touches a man after an order of the player.
const TOLD_SECONDS: float = 5.0
const POLL_SECONDS: float = 0.5
const JOB_POLL_SECONDS: float = 1.0
## So many hidden villagers put "Back to work" on the bell.
const OFFER_MIN_IDLE: int = 2
const TC_IDLE_GRACE_SECONDS: float = 2.0
const TC_IDLE_OFFER_MAX: int = 3
const SITE_SEARCH_RADIUS: int = 7
const MAX_SITE_ANCHORS: int = 6
const MAX_SITE_CHECKS: int = 140
## No automatic Farm while this much food is already banked (wood is scarcer).
const FARM_FOOD_BANK_LIMIT: int = 800
## Automatic Farms leave this much wood for the player's own plans.
const FARM_WOOD_RESERVE: int = 100
## A site this far built stays where it is.
const MOVES_UNTIL: float = 0.6

var main: Node = null
## instance id -> what he did last and what became of it: {"resource", "target":
## WeakRef, "position", "build": WeakRef, "idle_since", "next_look", "lent": number
## of his last order when he had to leave food for other work, "order": number of
## his last order, "told_at": when it was first seen}
var _jobs: Dictionary = {}
var _poll: float = 0.0
var _job_poll: float = 0.0
var _waiting_count: int = 0
var _idle_centers: Array[BuildingBase] = []
var _tc_busy_at: Dictionary = {}  # instance id -> game_time last seen busy
var _selection_hooked: bool = false
## After an Undo nobody starts a Farm by himself for so long.
const FARM_REFUSED_SECONDS := 60.0
var _farm_retry_at: Dictionary[int, float] = {}
var finder: WorkFinder = null
## A match saved before villagers looked for work: who stood idle in it stays.
var _old_save: bool = false
var _lures: Array[Dictionary] = []  # {"worker": WeakRef, "boar": WeakRef, "until": game seconds}
var _lure_poll: float = 0.0
const LURE_SECONDS: float = 25.0
const LURE_REENGAGE_TILES: float = 3.0


static func install(match_main: Node) -> void:
	var node := TouchEconomy.new()
	node.name = "TouchEconomy"
	node.main = match_main
	node.process_mode = Node.PROCESS_MODE_PAUSABLE
	node.finder = WorkFinder.new(match_main)
	node._old_save = SoloSave.is_restoring()
	match_main.add_child(node)
	match_main.ext.register_save(SECTION, node._capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, node._finalize)
	preload("res://scripts/main/economy_hints.gd").install(match_main)
	match_main.ext.register_command("back_to_work", node._command_back_to_work, func(p: Dictionary) -> bool: return p.get("ids") is Array)
	match_main.ext.register_command("dropoff", node._command_dropoff, func(p: Dictionary) -> bool: return p.get("ids") is Array and p.has("target"))
	match_main.ext.register_command("move_site", node._command_move_site, func(p: Dictionary) -> bool: return p.get("ids") is Array and p.get("from") is Array and p.from.size() == 2 and p.has("position") and p.has("type"))
	match_main.ext.register_command("lure", node._command_lure, func(p: Dictionary) -> bool: return p.get("ids") is Array and p.has("target"))


static func of(match_main: Node) -> TouchEconomy:
	return match_main.get_node_or_null("TouchEconomy") as TouchEconomy if is_instance_valid(match_main) else null


func _process(delta: float) -> void:
	if not is_instance_valid(main) or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if not _selection_hooked:
		_hook_selection()
	if _is_authority():
		_job_poll -= delta
		if _job_poll <= 0.0:
			_job_poll = JOB_POLL_SECONDS
			_remember_jobs()
		if not _lures.is_empty():
			_lure_poll -= delta
			if _lure_poll <= 0.0:
				_lure_poll = 0.25
				_advance_lures()
	if _headless():
		return
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = POLL_SECONDS
	_refresh_idle_centers()
	_count_waiting()


func _headless() -> bool:
	return NetworkSession.server_mode or main.get("hud") == null


func _is_authority() -> bool:
	return not NetworkSession.is_client()


func _human_seats() -> Array[int]:
	var seats: Array[int] = []
	for player_id: int in [0, 1]:
		if NetworkSession.server_mode or player_id == 0:
			if main.has_method("_ai_for") and main.call("_ai_for", player_id) != null and not NetworkSession.server_mode:
				continue
			seats.append(player_id)
	return seats


func _units_of(player_id: int) -> Array:
	var rosters: Variant = main.get("_player_units")
	if rosters is Array and player_id < (rosters as Array).size():
		return rosters[player_id]
	return []


func _buildings_of(player_id: int) -> Array:
	var rosters: Variant = main.get("_player_buildings")
	if rosters is Array and player_id < (rosters as Array).size():
		return rosters[player_id]
	return []


func _map() -> Node2D:
	return main.get("game_map") as Node2D


# =============================================================================
#  Job memory and Back to work (authority)
# =============================================================================

func _remember_jobs() -> void:
	var alive: Dictionary = {}
	var people: Array[int] = _human_seats()
	for player_id: int in [0, 1]:
		for entry: Variant in _units_of(player_id):
			if not is_instance_valid(entry) or not entry is Villager:
				continue
			var worker := entry as Villager
			worker.work_finder = finder if player_id in people else null
			if worker.work_finder == null or worker.current_state == UnitBase.State.DEAD:
				continue
			if _old_save and worker.current_state == UnitBase.State.IDLE:
				worker.parked = true
			var id: int = worker.get_instance_id()
			alive[id] = true
			var job: Dictionary = _jobs.get_or_add(id, {})
			if worker.current_state == UnitBase.State.BUILDING and is_instance_valid(worker.build_target):
				job["build"] = weakref(worker.build_target)
			elif worker.current_state == UnitBase.State.GATHERING and worker.has_active_gather_order() and worker.carried_resource_type in WorkFinder.JOBS:
				job.erase("build")
				job["resource"] = worker.carried_resource_type
				job["target"] = weakref(worker.gather_target) if is_instance_valid(worker.gather_target) else null
				job["position"] = worker.gather_target.global_position if is_instance_valid(worker.gather_target) else worker.global_position
			if job.get_or_add("order", 0) != _order_number(worker):
				job["order"] = _order_number(worker)
				job["told_at"] = GameManager.game_time
			_look_after(worker, job)
	_old_save = false
	for id: Variant in _jobs.keys():
		if not alive.has(id):
			_jobs.erase(id)


## Who stands without work for a moment is sent to the next one. The player
## notices nothing of it. Whom he parked or has picked stays.
func _look_after(worker: Villager, job: Dictionary) -> void:
	var now: float = GameManager.game_time
	if job.has("lent"):
		if _order_number(worker) != job["lent"]:
			job.erase("lent")
		elif worker.current_state == UnitBase.State.GATHERING and now >= job.get("next_look", 0.0):
			job["next_look"] = now + LOOK_AGAIN_SECONDS
			_call_back_to_food(worker, job)
	if worker.current_state != UnitBase.State.IDLE or worker.parked or worker.is_selected \
			or worker.is_auto_recovering() or not worker.queued_orders.is_empty() or _is_luring(worker):
		job.erase("idle_since")
		return
	var ran_out: bool = _ran_out(worker, job)
	if now - job.get_or_add("idle_since", now) < (RAN_OUT_SECONDS if ran_out else STANDS_SECONDS) or now < job.get("next_look", 0.0) or now - job.get("told_at", -TOLD_SECONDS) < TOLD_SECONDS:
		return
	# Raiders in town keep people from going out, but not from leaving an empty
	# mine: the way there and the place are safe, or he stays.
	if finder.is_town_threatened(worker.player_owner) and (not ran_out or finder.does_bell_ring(worker.player_owner)):
		return
	job["next_look"] = now + LOOK_AGAIN_SECONDS
	put_to_work(worker)


## The source he worked on is empty.
func _ran_out(worker: Villager, job: Dictionary) -> bool:
	if not job.has("resource") or job.has("build"):
		return false
	var target: Variant = job["target"].get_ref() if job.get("target") is WeakRef else null
	return not is_instance_valid(target) or not _harvestable(target, worker)


## His own work, the next one like it, the source beside the Camp he built, then
## whatever needs hands most. False when there is nothing for him anywhere.
func put_to_work(worker: Villager) -> bool:
	var job: Dictionary = _jobs.get_or_add(worker.get_instance_id(), {})
	var old: Dictionary = resumable_job(worker)
	if old.get("kind", "") == "build":
		worker.command_build(old.target)
		return worker.build_target == old.target
	if not old.is_empty() and not finder.is_dangerous(worker.player_owner, Vector2(_map().world_to_tile(old.target.global_position))) and worker.command_gather(old.target):
		return true
	var kind: String = job.get("resource", "")
	var needs: Array[String] = finder.by_stock(worker.player_owner) if _ran_out(worker, job) else finder.by_need(worker.player_owner, worker)
	var built: Variant = job["build"].get_ref() if job.get("build") is WeakRef else null
	if is_instance_valid(built) and built.building_type == BuildingData.BuildingType.RESOURCE_CAMP:
		var beside: Array[String] = needs.duplicate()
		if not kind.is_empty():
			beside.erase(kind)
			beside.push_front(kind)
		for each: String in beside:
			if finder.go_on(worker, each, built.global_position, WorkFinder.PATCH_TILES):
				return true
	if not kind.is_empty() and finder.go_on(worker, kind, job.get("position", worker.global_position), INF):
		return true
	for each: String in needs:
		if each != kind and finder.send(worker, each):
			if kind == "food":
				job["lent"] = _order_number(worker)
			return true
		if each == "food" and (kind == "food" or job.has("lent")) and _maybe_found_farm(worker):
			return true
	return needs.any(func(each: String) -> bool: return finder.send(worker, each, true))


## A food worker who had to take other work comes back once there is food again,
## while food is what lacks hands most.
func _call_back_to_food(worker: Villager, job: Dictionary) -> void:
	if worker.is_selected or worker.carried_amount * 2 > worker.carry_capacity or finder.is_town_threatened(worker.player_owner) \
			or finder.by_need(worker.player_owner, worker)[0] != "food":
		return
	if finder.send(worker, "food") or _maybe_found_farm(worker):
		job.erase("lent")


## Every order of the player gives a villager the next number.
static func _order_number(worker: Villager) -> int:
	return int(worker.get_meta(WorkerMoves.ORDER_UNDO.REVISION_META, 0))


func _is_luring(worker: Villager) -> bool:
	return _lures.any(func(lure_order: Dictionary) -> bool: return lure_order["worker"].get_ref() == worker)


## A food worker without food in reach founds a Farm by the home Town Center when
## wood allows.
func _maybe_found_farm(worker: Villager) -> bool:
	if not would_found_farm(worker.player_owner):
		return false
	if GameManager.game_time < _farm_retry_at.get(worker.player_owner, 0.0):
		return false
	var placed: bool = place_farm_for(worker) if worker.player_owner == 0 else _place_for_seat(worker)
	if not placed:
		# A crowded base has no room beside it: do not search every second.
		_farm_retry_at[worker.player_owner] = GameManager.game_time + 15.0
	elif worker.player_owner == 0 and not NetworkSession.server_mode:
		_tell_farm(worker.build_target)
	return placed


## Each one that starts by itself names its price and has its own Undo.
func _tell_farm(farm: BuildingBase) -> void:
	var hud: Node = main.get("hud") as Node
	if hud == null or farm == null:
		return
	var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0)
	hud.call("show_hint", "No food in reach: a Farm, %d wood." % int(cost["wood"]))
	var kept: WeakRef = weakref(farm)
	var tile: Vector2i = _map().call("world_to_tile", farm.global_position)
	var is_open: Callable = func() -> bool:
		var site := kept.get_ref() as BuildingBase
		return site != null and site.state == BuildingBase.State.CONSTRUCTING
	hud.get("deck").undo.push("Farm", UndoStack.SECONDS, func() -> void:
		# Nobody starts the next one at once: the player said no.
		_farm_retry_at[0] = GameManager.game_time + FARM_REFUSED_SECONDS
		_undo_placement(kept, tile, cost), &"", is_open)


## Food workers without food would start a Farm by themselves now.
func would_found_farm(owner: int) -> bool:
	return can_pay_farm(owner) and ResourceManager.get_resource(owner, "food") < FARM_FOOD_BANK_LIMIT


func can_pay_farm(owner: int) -> bool:
	var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.FARM, owner).duplicate()
	cost["wood"] = int(cost.get("wood", 0)) + FARM_WOOD_RESERVE
	return ResourceManager.can_afford(owner, cost)


func _place_for_seat(worker: Villager) -> bool:
	# Server seats other than 0: the same transaction, paid by that seat.
	var site: Variant = _home_farm_site(worker.player_owner)
	if site == null:
		return false
	var map: Node2D = _map()
	var world: Vector2 = map.call("tile_to_world", site)
	var placement: Node = main.get("_building_placement") as Node
	if not bool(placement.call("revalidate_confirmation", BuildingData.BuildingType.FARM, world, worker.player_owner)):
		return false
	var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.FARM, worker.player_owner)
	if not ResourceManager.try_spend(worker.player_owner, cost):
		return false
	var building: BuildingBase = main.call("_spawn_building", BuildingData.BuildingType.FARM, worker.player_owner, site) as BuildingBase
	if building == null:
		ResourceManager.refund(worker.player_owner, cost)
		return false
	building.start_construction()
	worker.command_build(building)
	return true


## The work this villager would go back to, or {} when there is none.
## {"kind": "build", "target": building} or {"kind": "gather", "target": node}.
func resumable_job(worker: Villager) -> Dictionary:
	if not is_instance_valid(worker) or worker.current_state == UnitBase.State.DEAD:
		return {}
	var job: Dictionary = _jobs.get(worker.get_instance_id(), {})
	if job.is_empty():
		return {}
	var site: Variant = (job["build"] as WeakRef).get_ref() if job.get("build") is WeakRef else null
	if is_instance_valid(site) and worker._is_build_target_valid(site):
		return {"kind": "build", "target": site}
	var resource: String = str(job.get("resource", ""))
	if resource.is_empty():
		return {}
	var target: Variant = (job["target"] as WeakRef).get_ref() if job.get("target") is WeakRef else null
	if is_instance_valid(target) and _harvestable(target, worker):
		return {"kind": "gather", "target": target}
	return {}


func _harvestable(target: Node2D, worker: Villager) -> bool:
	var map: Node2D = _map()
	if map != null and map.has_method("is_resource_target_available_to_worker"):
		return bool(map.call("is_resource_target_available_to_worker", target, "", worker.player_owner, worker))
	return target.has_method("get_remaining") and int(target.call("get_remaining")) > 0


## Who was hidden in a building by hand stays there until he is called. All
## others find their way back by themselves.
func is_waiting_for_work(worker: Variant) -> bool:
	if not is_instance_valid(worker) or not worker is Villager or worker.current_state != UnitBase.State.GARRISONED:
		return false
	if NetworkSession.is_client():
		return true
	return is_instance_valid(worker._garrison_target) and not Garrison.is_kept(worker)


## Authority: every hidden villager of `owner` comes out and works. Returns how
## many found something to do.
func back_to_work(owner: int) -> int:
	var sent: int = 0
	for entry: Variant in _units_of(owner):
		if is_waiting_for_work(entry):
			Garrison.release_unit(entry)
			entry._clear_recovery()
			sent += int(put_to_work(entry))
	return sent


func _command_back_to_work(owner: int, _packet: Dictionary, _units: Array, _target: Node2D, _position: Vector2) -> String:
	if finder.is_town_threatened(owner):
		return "Enemies are still in town"
	return "" if back_to_work(owner) > 0 else NO_WORK_TEXT


## Nobody is asked back while raiders are still in the base.
func _count_waiting() -> void:
	_waiting_count = 0 if Garrison.is_base_threatened(main, 0) else _units_of(0).filter(is_waiting_for_work).size()


## Local player: one tap.
func request_back_to_work() -> int:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return 0
	# A raid or bell can start between the half-second polls.
	_count_waiting()
	if _waiting_count == 0:
		return 0
	var sent: int = _waiting_count
	if NetworkSession.is_client():
		NetworkSession.send_command("back_to_work", {"ids": []})
	else:
		sent = back_to_work(0)
	var hud: Node = main.get("hud") as Node
	if is_instance_valid(hud):
		if sent == 0:
			hud.call("show_notification", NO_WORK_TEXT, Color(1.0, 0.45, 0.35), 4.0)
		else:
			hud.call("show_notification", "%d back to work" % sent, Color(0.62, 0.86, 0.6), 2.0)
			AudioManager.play_ui("command_move")
	return sent


# --- Save ---

func _capture(codec: RefCounted) -> Dictionary:
	var parked: Array = []
	for entry: Variant in _units_of(0):
		if is_instance_valid(entry) and entry is Villager and entry.parked:
			parked.append(codec.encode(entry))
	return {"parked": parked}


func _finalize(saved: Dictionary, codec: RefCounted) -> void:
	_old_save = false
	for reference: Variant in saved.get("parked", []):
		var worker: Villager = codec.decode(reference) as Villager
		if worker != null:
			worker.parked = true


# =============================================================================
#  Tapping an own Town Center / drop-off with villagers selected
# =============================================================================

func _hook_selection() -> void:
	var map: Node2D = _map()
	if map == null or map.get("selection_mgr") == null:
		return
	var selection: Node = map.selection_mgr
	_selection_hooked = true
	if selection.has_signal("dropoff_command"):
		selection.connect("dropoff_command", _on_player_dropoff)
		selection.connect("lure_command", _on_player_lure)


func _selected_own_villagers() -> Array:
	var villagers: Array = []
	for entry: Variant in _map().selection_mgr.selected:
		if is_instance_valid(entry) and entry is Villager and (entry as Villager).player_owner == 0:
			villagers.append(entry)
	return villagers


func _on_player_dropoff(building: Node2D) -> void:
	var villagers: Array = _selected_own_villagers()
	if villagers.is_empty() or not building is BuildingBase:
		return
	if NetworkSession.is_client():
		NetworkSession.send_command("dropoff", {"ids": NetworkSession.selection_ids(villagers), "target": NetworkSession.entity_id(building)})
		VFX.move_indicator(get_tree(), building.global_position)
		return
	if deliver(0, villagers, building as BuildingBase) > 0:
		VFX.move_indicator(get_tree(), building.global_position)
		AudioManager.play_ui("command_move")


## Authority: villagers with cargo walk it to `building` now (and then resume
## their gathering); empty-handed ones simply keep working.
func deliver(owner: int, villagers: Array, building: BuildingBase) -> int:
	var sent: int = 0
	for entry: Variant in villagers:
		if is_instance_valid(entry) and entry is Villager and (entry as Villager).player_owner == owner and (entry as Villager).carried_amount > 0:
			if (entry as Villager).command_dropoff(building):
				sent += 1
	return sent


func _command_dropoff(owner: int, _packet: Dictionary, units: Array, target: Node2D, _position: Vector2) -> String:
	if not target is BuildingBase or (target as BuildingBase).player_owner != owner:
		return "Select your building"
	return "" if deliver(owner, units, target as BuildingBase) > 0 else "Nothing to deliver"


func _on_player_lure(building: Node2D) -> void:
	var villagers: Array = _selected_own_villagers()
	if villagers.is_empty() or not building is BuildingBase:
		return
	if NetworkSession.is_client():
		NetworkSession.send_command("lure", {"ids": NetworkSession.selection_ids(villagers), "target": NetworkSession.entity_id(building)})
		VFX.move_indicator(get_tree(), building.global_position)
		return
	if lure(0, villagers, building as BuildingBase) > 0:
		VFX.move_indicator(get_tree(), building.global_position)
		AudioManager.play_ui("command_move")


## Authority: villagers fighting a boar run to the Town Center's doorstep; the
## boar follows its attacker. Once it is close again they strike it there.
func lure(owner: int, villagers: Array, town_center: BuildingBase) -> int:
	var map: Node2D = _map()
	var sent: int = 0
	for entry: Variant in villagers:
		if not is_instance_valid(entry) or not entry is Villager or (entry as Villager).player_owner != owner:
			continue
		var worker := entry as Villager
		var boar: Variant = worker.gather_target
		var doorstep: Vector2 = Garrison._pick_exit(town_center, map, worker.global_position, {})
		worker.command_move(doorstep)
		worker.parked = false
		if is_instance_valid(boar) and boar is WildlifeNode:
			_lures.append({"worker": weakref(worker), "boar": weakref(boar), "until": GameManager.game_time + LURE_SECONDS})
		sent += 1
	return sent


func _command_lure(owner: int, _packet: Dictionary, units: Array, target: Node2D, _position: Vector2) -> String:
	if not target is BuildingBase or (target as BuildingBase).player_owner != owner:
		return "Select your Town Center"
	return "" if lure(owner, units, target as BuildingBase) > 0 else "Nobody to send"


func _advance_lures() -> void:
	var now: float = GameManager.game_time
	for index: int in range(_lures.size() - 1, -1, -1):
		var entry: Dictionary = _lures[index]
		var worker: Villager = (entry.worker as WeakRef).get_ref() as Villager
		var boar: WildlifeNode = (entry.boar as WeakRef).get_ref() as WildlifeNode
		if worker == null or boar == null or now > float(entry.until) or worker.current_state == UnitBase.State.DEAD \
				or boar.remaining <= 0 or (worker.current_state != UnitBase.State.MOVING and worker.current_state != UnitBase.State.IDLE):
			_lures.remove_at(index)
			continue
		if worker.current_state == UnitBase.State.IDLE and worker.global_position.distance_to(boar.global_position) <= LURE_REENGAGE_TILES * MapData.TILE_WIDTH:
			worker.command_gather(boar)
			_lures.remove_at(index)


# =============================================================================
#  Placing a building
# =============================================================================

## Pays for and founds `building_type` at `tile` like a confirmed placement.
## `builder` (optional) is the one villager sent to build it; otherwise Main's
## usual choice (selected villagers, else the nearest free one) applies.
func place_at(building_type: int, tile: Vector2i, builder: Villager = null) -> bool:
	var map: Node2D = _map()
	var world: Vector2 = map.call("tile_to_world", tile)
	var hud: Node = main.get("hud") as Node
	if NetworkSession.is_client():
		var payload: Dictionary = {"type": building_type, "position": [world.x, world.y]}
		if builder != null:
			payload["ids"] = [NetworkSession.entity_id(builder)]
			return NetworkSession.send_command("place", payload)
		return bool(main.call("_send_network_selection", "place", payload))
	var building: BuildingBase = start_site(building_type, tile)
	if building == null:
		return false
	if builder != null and is_instance_valid(builder):
		builder.command_build(building)
	else:
		main.call("_send_villager_to_build", building)
	return true


## Pays and lays the foundation; nobody is sent. Null when it cannot be.
func start_site(building_type: int, tile: Vector2i) -> BuildingBase:
	var world: Vector2 = _map().call("tile_to_world", tile)
	var hud: Node = main.get("hud") as Node
	var placement: Node = main.get("_building_placement") as Node
	if placement == null or not bool(placement.call("revalidate_confirmation", building_type, world, 0)):
		return null
	var cost: Dictionary = BuildingData.get_building_cost(building_type, 0)
	if not ResourceManager.try_spend(0, cost):
		if hud != null: hud.call("show_notification", "Need %s" % main.call("_format_missing_resources", ResourceManager.get_missing_resources(0, cost)), Color(1.0, 0.45, 0.35))
		return null
	var building: BuildingBase = main.call("_spawn_building", building_type, 0, tile) as BuildingBase
	if building == null:
		ResourceManager.refund(0, cost)
		return null
	building.start_construction()
	VFX.move_indicator(get_tree(), building.global_position)
	AudioManager.play_ui("button_click")
	return building


## With `moves` the same builders get their order from the caller: whoever is sent
## to work in between might start a Farm with the price of the site.
func _undo_placement(building_ref: WeakRef, tile: Vector2i, cost: Dictionary, moves: bool = false) -> void:
	var building: BuildingBase = building_ref.get_ref() as BuildingBase
	if building == null or building.state != BuildingBase.State.CONSTRUCTING:
		return
	var builders: Array = []
	var owner: int = building.player_owner
	for entry: Variant in _units_of(owner):
		if is_instance_valid(entry) and entry is Villager and (entry as Villager).build_target == building:
			builders.append(entry)
			(entry as Villager).build_target = null
			if (entry as Villager).current_state == UnitBase.State.BUILDING:
				(entry as Villager).command_stop()
				(entry as Villager).parked = false
	(main.get("_player_buildings")[owner] as Array).erase(building)
	var map: Node2D = _map()
	map.call("remove_building_obstacle", tile, building.footprint)
	# Another site may take this ground before the frame ends.
	building.state = BuildingBase.State.DESTROYED
	building.queue_free()
	ResourceManager.refund(owner, cost)
	if not moves:
		for builder: Villager in builders:
			put_to_work(builder)


## The same for a site that goes to another place: what was paid for it comes back,
## which is not what one more would cost now.
func lift_site(site: BuildingBase, tile: Vector2i) -> void:
	_undo_placement(weakref(site), tile, Plans.paid_cost(site), true)


## Whoever built the old site and cannot get to the new one.
func release_builders(crew: Array) -> void:
	for worker: Villager in crew:
		if worker.current_state == UnitBase.State.IDLE and worker.build_target == null:
			put_to_work(worker)


## Asks as if `site`, null for none, did not stand there.
func without(site: BuildingBase, question: Callable) -> Variant:
	if site == null:
		return question.call()
	var tile: Vector2i = _map().call("world_to_tile", site.global_position)
	var state: int = site.state
	site.state = BuildingBase.State.DESTROYED
	_map().call("remove_building_obstacle", tile, site.footprint)
	var answer: Variant = question.call()
	_map().call("place_building_obstacle", tile, site.footprint)
	site.state = state
	return answer


## Server: a site that was placed a moment ago goes to another place, `from` is
## its first tile. Its price goes back and is paid again. `ids`: who builds it.
func _command_move_site(owner: int, packet: Dictionary, units: Array, _target: Node2D, position: Vector2) -> String:
	var map: Node2D = _map()
	var from := Vector2i(int(packet.from[0]), int(packet.from[1]))
	var type: int = int(packet.type)
	for entry: Variant in _buildings_of(owner):
		if not is_instance_valid(entry) or entry.building_type != type or entry.state != BuildingBase.State.CONSTRUCTING or map.call("world_to_tile", entry.global_position) != from:
			continue
		var site := entry as BuildingBase
		if site.build_progress > MOVES_UNTIL:
			return "It is nearly built"
		var fits: bool = without(site, func() -> bool:
			return main.get("_building_placement").call("revalidate_confirmation", type, position, owner))
		var builders: Array[Villager] = []
		for unit: Variant in units:
			if unit is Villager and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] and not unit.is_auto_recovering() \
					and main.call("_can_ai_builder_reach", unit, position, site.footprint):
				builders.append(unit)
		if not fits:
			return "Choose clear, visible ground"
		if builders.is_empty():
			return "No worker can reach this site"
		var crew: Array = _units_of(owner).filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit is Villager and unit.build_target == site)
		var cost: Dictionary = Plans.paid_cost(site)
		lift_site(site, from)
		ResourceManager.try_spend(owner, cost)
		var moved: BuildingBase = main.call("_spawn_building", type, owner, map.call("world_to_tile", position))
		moved.start_construction()
		for builder: Villager in builders:
			builder.command_build(moved)
		release_builders(crew)
		main.get("_worker_order_undo").supersede(owner, builders)
		return ""
	return "It is not there any more"


## Nearest valid site for `building_type`, preferring a tidy spot beside the
## same kind of building, then around the Town Center. Tiles next to trees,
## mines and bushes lose points so camps and lanes stay open.
func find_site(building_type: int, owner: int, anchors: Array = []) -> Variant:
	var map: Node2D = _map()
	var placement: Node = main.get("_building_placement") as Node
	if map == null or placement == null:
		return null
	var footprint: Vector2i = BuildingData.get_building_stats(building_type).get("footprint", Vector2i(2, 2))
	if anchors.is_empty():
		for entry: Variant in _buildings_of(owner):
			if is_instance_valid(entry) and entry is BuildingBase and (entry as BuildingBase).building_type == building_type and (entry as BuildingBase).state != BuildingBase.State.DESTROYED:
				anchors.append(entry)
		for entry: Variant in _buildings_of(owner):
			if is_instance_valid(entry) and entry is BuildingBase and (entry as BuildingBase).building_type == BuildingData.BuildingType.TOWN_CENTER and (entry as BuildingBase).state == BuildingBase.State.ACTIVE:
				anchors.append(entry)
	var candidates: Array = []
	var seen: Dictionary = {}
	var anchor_rank: int = 0
	for anchor: Variant in anchors.slice(0, MAX_SITE_ANCHORS):
		if not is_instance_valid(anchor):
			continue
		var origin: Vector2i = map.call("world_to_tile", (anchor as Node2D).global_position)
		var anchor_size: Vector2i = (anchor as BuildingBase).footprint if anchor is BuildingBase else Vector2i.ONE
		var rank_penalty: float = 0.0 if (anchor is BuildingBase and (anchor as BuildingBase).building_type == building_type) else 4.0
		for dy: int in range(-SITE_SEARCH_RADIUS - footprint.y, anchor_size.y + SITE_SEARCH_RADIUS + 1):
			for dx: int in range(-SITE_SEARCH_RADIUS - footprint.x, anchor_size.x + SITE_SEARCH_RADIUS + 1):
				var tile: Vector2i = origin + Vector2i(dx, dy)
				var gap: float = _rect_gap(Rect2i(origin, anchor_size), Rect2i(tile, footprint))
				if gap < float(BuildingData.BUILDING_CLEARANCE_TILES):
					continue  # Overlaps the anchor or its path ring.
				var score: float = gap + rank_penalty + float(anchor_rank) * 0.25
				if seen.has(tile) and float(seen[tile]) <= score:
					continue
				seen[tile] = score
		anchor_rank += 1
	for tile: Variant in seen:
		candidates.append([float(seen[tile]), tile])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	# Cheapest first; the expensive placement check runs on a bounded number
	# of the best-scored tiles (a crowded base must never stall a frame).
	var best: Variant = null
	var best_score: float = INF
	var checks: int = 0
	for entry: Array in candidates:
		var base_score: float = entry[0]
		if base_score >= best_score or checks >= MAX_SITE_CHECKS:
			break
		var tile: Vector2i = entry[1]
		var score: float = base_score + _clutter_penalty(map, tile, footprint)
		if score >= best_score:
			continue
		checks += 1
		if not bool(placement.call("revalidate_confirmation", building_type, map.call("tile_to_world", tile), owner)):
			continue
		best_score = score
		best = tile
	return best


static func _rect_gap(a: Rect2i, b: Rect2i) -> float:
	var gap_x: int = maxi(0, maxi(a.position.x - b.end.x, b.position.x - a.end.x))
	var gap_y: int = maxi(0, maxi(a.position.y - b.end.y, b.position.y - a.end.y))
	return float(gap_x + gap_y)


func _clutter_penalty(map: Node2D, tile: Vector2i, footprint: Vector2i) -> float:
	if not map.has_method("get_resource_node_at"):
		return 0.0
	var penalty: float = 0.0
	for dy: int in range(-1, footprint.y + 1):
		for dx: int in range(-1, footprint.x + 1):
			if dx >= 0 and dx < footprint.x and dy >= 0 and dy < footprint.y:
				continue
			if map.call("get_resource_node_at", tile + Vector2i(dx, dy)) != null:
				penalty += 1.5
	return penalty


# =============================================================================
#  A Farm by the Town Center
# =============================================================================

## Buildings are registered in spawn order. A new expansion or a worker's
## nearby Resource Camp must not move the home ring to the front.
func home_town_center(owner: int) -> BuildingBase:
	for entry: Variant in _buildings_of(owner):
		if not is_instance_valid(entry) or not entry is BuildingBase:
			continue
		var building := entry as BuildingBase
		if building.player_owner == owner and building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.state == BuildingBase.State.ACTIVE:
			return building
	return null


func _home_farm_site(owner: int) -> Variant:
	var home: BuildingBase = home_town_center(owner)
	if home == null or home.bell_active or Garrison._armed_enemy_near(home, Garrison.ALL_CLEAR_RADIUS_TILES):
		return null
	# A blocked ring leaves the site up to the player. Passing an empty list
	# would let find_site expand around existing Farms anywhere on the map.
	return find_site(BuildingData.BuildingType.FARM, owner, [home])


## The worker builds the Farm and then farms it.
func place_farm_for(worker: Villager) -> bool:
	if not is_instance_valid(worker) or worker.player_owner != 0:
		return false
	var site: Variant = _home_farm_site(worker.player_owner)
	if site == null:
		return false
	return place_at(BuildingData.BuildingType.FARM, site as Vector2i, worker)


# =============================================================================
#  Town Centers that stand still
# =============================================================================

func _refresh_idle_centers() -> void:
	_idle_centers.clear()
	var now: float = GameManager.game_time
	for entry: Variant in _buildings_of(0):
		if not is_instance_valid(entry) or not entry is BuildingBase:
			continue
		var building := entry as BuildingBase
		if building.building_type != BuildingData.BuildingType.TOWN_CENTER or building.state != BuildingBase.State.ACTIVE:
			continue
		var id: int = building.get_instance_id()
		var queue: Node = building.get_production_queue() if building.has_method("get_production_queue") else null
		var busy: bool = queue != null and int(queue.call("get_queue_size")) > 0
		if busy or not _tc_busy_at.has(id):
			_tc_busy_at[id] = now
			continue
		if now - float(_tc_busy_at[id]) >= TC_IDLE_GRACE_SECONDS:
			_idle_centers.append(building)


func _idle_offer_count(center: BuildingBase) -> int:
	if center == null or not UnitData.UnitType.VILLAGER in center.trainable_units:
		return 0
	var cost: int = maxi(1, int(UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, 0).get("food", 50)))
	var by_food: int = ResourceManager.get_resource(0, "food") / cost
	var cap: int = int(GameManager.players.get(0, {}).get("population_cap", 0))
	var room: int = cap - GameManager.get_committed_population(0)
	return clampi(mini(by_food, room), 0, TC_IDLE_OFFER_MAX)


## Town Centers that stand still although a Villager could be paid and housed.
func count_wasted_town_centers() -> int:
	return _idle_centers.filter(func(center: Variant) -> bool: return is_instance_valid(center) and _idle_offer_count(center) > 0).size()
