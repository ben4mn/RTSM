extends Node
## Watches the player's economy and losses for the deck, and moves one worker
## from one job to another.

const SOURCES: PackedStringArray = ["idle", "food", "wood", "gold"]
const RESOURCES: PackedStringArray = ["food", "wood", "gold"]
const FOOD_ALERT_STARTUP_GRACE := 12.0
const FOOD_ALERT_GAP_GRACE := 6.0

## What the last look at the economy found: {"attention", "no_food"}.
var economy_status: Dictionary = {}
var _main: Node
var _hud: CanvasLayer
var _map: Node2D
var _elapsed: float = 0.0
var _food_gap_started: float = -1.0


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
		_refresh()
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


func _refresh() -> void:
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
	var facts: Dictionary = {"workers": own_workers.size(), "recovering": recovering, "food_workers": food_workers, "queued_workers": queued_workers,
		"refund_food": refund_food, "active_worker_producer": active_worker_producer, "food": ResourceManager.get_resource(0, "food")}
	economy_status = {
		"attention": EconomyAssessment.attention(facts),
		"no_food": _update_food_attention(own_workers.size(), food_workers, recovering),
	}


func _update_food_attention(workers: int, food_workers: int, recovering: int) -> bool:
	# Gameplay time excludes pause/loading. Brief travel, startup auto-allocation,
	# and sheltering workers must not flash an urgent income warning.
	if not _playing() or workers <= 0 or food_workers > 0 or recovering > 0:
		_food_gap_started = -1.0
		return false
	if _food_gap_started < 0.0 or GameManager.game_time < _food_gap_started:
		_food_gap_started = GameManager.game_time
	return GameManager.game_time >= FOOD_ALERT_STARTUP_GRACE and GameManager.game_time - _food_gap_started >= FOOD_ALERT_GAP_GRACE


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
