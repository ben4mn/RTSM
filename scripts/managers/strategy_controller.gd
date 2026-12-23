extends Node
## Watches the player's economy and losses for the deck, and moves one worker
## from one job to another.

signal worker_allocation_accepted(resource_type: String)

const BATTLE_RECEIPTS = preload("res://scripts/main/battle_receipts.gd")
const SOURCES: PackedStringArray = ["idle", "food", "wood", "gold"]
const RESOURCES: PackedStringArray = ["food", "wood", "gold"]
const FOOD_SURVEY_SECONDS: float = 1.4
const FOOD_ALERT_STARTUP_GRACE := 12.0
const FOOD_ALERT_GAP_GRACE := 6.0
const FOOD_LOW_GRACE := 3.0
const FOOD_NEARBY_RADIUS_WORLD: float = 192.0

## What the last look at the economy found: {"attention", "no_food", "food_low"}.
var economy_status: Dictionary = {}
var _main: Node
var _hud: CanvasLayer
var _map: Node2D
var _elapsed: float = 0.0
var _food_survey: Dictionary = {}
var _food_survey_msec: int = 0
var _food_gap_started: float = -1.0
var _food_low_started: float = -1.0


func setup(main: Node, hud: CanvasLayer, map: Node2D) -> void:
	_main = main
	_hud = hud
	_map = map
	_refresh()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 0.35:
		_elapsed = 0.0
		var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
		_refresh(true)
		if PerfProbe.on: PerfProbe.add(&"strategy.refresh", _pp)


func _playing() -> bool:
	return is_instance_valid(_main) and GameManager.current_state == GameManager.GameState.PLAYING


func _own_workers(owner: int = 0) -> Array[Villager]:
	var workers: Array[Villager] = []
	for entry: Variant in (_main.get("_player_units") as Array)[owner]:
		if is_instance_valid(entry) and entry is Villager and entry.player_owner == owner and entry.current_state != UnitBase.State.DEAD:
			workers.append(entry as Villager)
	return workers


static func _worker_source(worker: Villager) -> String:
	if bool(worker.get_meta("network_recovering", worker.is_auto_recovering())):
		return "recovering"
	if bool(worker.get_meta("network_building", worker.has_active_build_order())):
		return "build"
	var task: String = worker.get_economy_task()
	if task in ["food", "wood", "gold"]:
		return task
	return "idle" if worker.current_state == UnitBase.State.IDLE else "moving"


## `periodic` (the 0.35 s timer): the visible-food survey (a walk over every
## resource node, ~5 ms in the web build) is reused for up to
## FOOD_SURVEY_SECONDS. Direct calls (setup, fixtures) redo it.
func _refresh(periodic: bool = false) -> void:
	if not is_instance_valid(_main):
		return
	var own_workers: Array[Villager] = _own_workers()
	var food_workers: int = 0
	var recovering: int = 0
	for worker: Villager in own_workers:
		match _worker_source(worker):
			"food": food_workers += 1
			"recovering": recovering += 1
	var queued_workers: int = 0
	var refund_food: int = 0
	var active_worker_producer: bool = false
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase or entry.player_owner != 0 or entry.state == BuildingBase.State.DESTROYED:
			continue
		var building := entry as BuildingBase
		var queue := building.get_production_queue() as ProductionQueue
		if queue == null:
			continue
		var trains_workers: bool = building.state == BuildingBase.State.ACTIVE and UnitData.UnitType.VILLAGER in building.trainable_units
		active_worker_producer = active_worker_producer or trains_workers
		for index: int in queue.queue.size():
			refund_food += int(queue.get_paid_cost(index).get("food", 0))
			if trains_workers and queue.queue[index] == UnitData.UnitType.VILLAGER:
				queued_workers += 1
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var now_msec: int = Time.get_ticks_msec()
	if not periodic or _food_survey.is_empty() or now_msec - _food_survey_msec >= int(FOOD_SURVEY_SECONDS * 1000.0):
		_food_survey = _observed_food_stock(own_workers)
		_food_survey_msec = now_msec
	if PerfProbe.on: PerfProbe.add(&"strategy.food_stock", started)
	var facts: Dictionary = _food_survey.duplicate()
	facts.merge({"workers": own_workers.size(), "recovering": recovering, "food_workers": food_workers, "queued_workers": queued_workers,
		"refund_food": refund_food, "active_worker_producer": active_worker_producer, "food": ResourceManager.get_resource(0, "food")})
	var attention: String = EconomyAssessment.attention(facts)
	economy_status = {
		"attention": attention,
		"no_food": _update_food_attention(own_workers.size(), food_workers, recovering),
		"food_low": _update_food_low_attention(attention, recovering),
	}
	# Only hits the player saw, or the server's own summary for them.
	var receipts: RefCounted = _main.get("_battle_receipts")
	_hud.update_battle_lesson(BATTLE_RECEIPTS.get_counter_lesson(receipts.call("get_field_summary", 0), GameManager.get_player_civilization(0), GameManager.get_player_civilization(1)))


func _update_food_attention(workers: int, food_workers: int, recovering: int) -> bool:
	# Gameplay time excludes pause/loading. Brief travel, startup auto-allocation,
	# and sheltering workers must not flash an urgent income warning.
	if not _playing() or workers <= 0 or food_workers > 0 or recovering > 0:
		_food_gap_started = -1.0
		return false
	if _food_gap_started < 0.0 or GameManager.game_time < _food_gap_started:
		_food_gap_started = GameManager.game_time
	return GameManager.game_time >= FOOD_ALERT_STARTUP_GRACE and GameManager.game_time - _food_gap_started >= FOOD_ALERT_GAP_GRACE


func _update_food_low_attention(attention: String, recovering: int) -> bool:
	# Reuse the assessment of visible supply around current food work. A healthy
	# nearby patch, staffed Farm, loss of food work or recovery clears the grace.
	if not _playing() or recovering > 0 or attention != "Food low!":
		_food_low_started = -1.0
		return false
	if _food_low_started < 0.0 or GameManager.game_time < _food_low_started:
		_food_low_started = GameManager.game_time
	return GameManager.game_time >= FOOD_ALERT_STARTUP_GRACE and GameManager.game_time - _food_low_started >= FOOD_LOW_GRACE


func _observed_food_stock(workers: Array[Villager]) -> Dictionary:
	# Check visibility before inspecting a neutral node's stock or type. Own
	# fields are known through the ownership registry; enemy fields are excluded.
	var permanent_worked: bool = false
	var known: Dictionary = {}
	var known_berry_positions: Dictionary = {}
	for entry: Variant in (_map.get("resource_nodes") as Dictionary).values():
		if not is_instance_valid(entry) or not entry is ResourceNode:
			continue
		var node := entry as ResourceNode
		if not _map.is_resource_target_visible_to_player(node, 0):
			continue
		if not _map.is_resource_target_valid(node, "food", 0):
			continue
		known[node.get_instance_id()] = node.remaining
		known_berry_positions[node.get_instance_id()] = node.global_position
	# Wildlife (workstream A): visible sheep the player owns, deer and carcasses
	# are finite food exactly like berries. A live boar is not counted.
	if _map.has_method("get_wildlife_nodes"):
		for animal: Node2D in _map.call("get_wildlife_nodes"):
			var wildlife := animal as WildlifeNode
			if wildlife == null or wildlife.is_fighting() or not _map.is_resource_target_visible_to_player(wildlife, 0) or not _map.is_resource_target_valid(wildlife, "food", 0):
				continue
			known[wildlife.get_instance_id()] = wildlife.remaining
			known_berry_positions[wildlife.get_instance_id()] = wildlife.global_position
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase:
			continue
		var building := entry as BuildingBase
		if building.player_owner == 0 and building.provides_food and building.is_harvestable_by(0):
			known[building.get_instance_id()] = -1
	var worked_ids: Dictionary = {}
	var worked: int = 0
	var worked_berry_positions: Array[Vector2] = []
	for worker: Villager in workers:
		if _worker_source(worker) != "food" or not is_instance_valid(worker.gather_target):
			continue
		var id: int = worker.gather_target.get_instance_id()
		if known.has(id) and not worked_ids.has(id):
			if int(known[id]) < 0:
				permanent_worked = true
			else:
				worked += int(known[id])
				worked_berry_positions.append(known_berry_positions[id])
			worked_ids[id] = true
	# This is a bounded visibility hint, not a promise that terrain admits a
	# route. Reuse only the filtered snapshot and anchor it to worked berries,
	# so hauling workers and overlapping patches cannot inflate or flicker it.
	var nearby: int = 0
	var radius_squared: float = FOOD_NEARBY_RADIUS_WORLD * FOOD_NEARBY_RADIUS_WORLD
	for id: int in known_berry_positions:
		var position: Vector2 = known_berry_positions[id]
		for anchor: Vector2 in worked_berry_positions:
			if position.distance_squared_to(anchor) <= radius_squared:
				nearby += int(known[id])
				break
	return {"worked_food": worked, "nearby_food": nearby, "permanent_food_worked": permanent_worked}


func try_allocate_worker(owner: int, source: String, destination: String) -> Dictionary:
	# Resolve the job and eligible worker on the simulation authority. Replica
	# snapshots can be stale and must never steal a builder or recovering worker.
	if not _playing() or owner not in [0, 1] or source not in SOURCES or destination not in RESOURCES or source == destination:
		return {"error": "Invalid worker assignment"}
	var candidates: Array[Villager] = []
	for worker: Villager in _own_workers(owner):
		if _worker_source(worker) == source:
			candidates.append(worker)
	# Stable least-cargo choice minimizes interruption without stealing builders
	# or recovering workers. Destination discovery is visible and path-aware.
	candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
		return a.get_instance_id() < b.get_instance_id() if a.carried_amount == b.carried_amount else a.carried_amount < b.carried_amount)
	for worker: Villager in candidates:
		var target: Node2D = _map.get_nearest_reachable_resource_node(destination, worker.global_position, owner, {}, worker)
		if target != null and worker.command_gather(target):
			if _main.has_method("_supersede_worker_orders"):
				_main.call("_supersede_worker_orders", owner, [worker])
			return {"worker": worker}
	# Beta 31: nothing in sight, but the player has explored more of it. Send
	# the worker to the nearest remembered one (fog-safe, position only).
	if not candidates.is_empty() and candidates[0].call("_try_remembered_resource", _map, destination):
		if _main.has_method("_supersede_worker_orders"):
			_main.call("_supersede_worker_orders", owner, [candidates[0]])
		return {"worker": candidates[0], "remembered": true}
	if candidates.is_empty():
		return {"error": "No %s worker is free." % source}
	return {"error": "No free food. Build a Farm." if destination == "food" else "No %s seen yet. Scout for more." % destination, "no_work": true}
