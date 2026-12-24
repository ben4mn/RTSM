extends Node
## Run via run_focused_tests.py --only test_wood_save, or run isolated writer
## and reader projects with a shared private user directory. For a beta.12
## checkpoint use --phase=writer --case=cut, then --phase=reader --case=cut.
const STEP := 1.0 / 30.0
const EXPECTED := "user://wood_haul_expected.bin"
var _main: Node
var _failures: Array[String] = []
var _case := ""
var _phase := "both"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _run() -> void:
	var user_dir: String = ProjectSettings.get_setting("application/config/custom_user_dir_name", "")
	if not ProjectSettings.get_setting("application/config/use_custom_user_dir", false) or not user_dir.begins_with("aoem-focused-probes/"):
		push_error("Use an isolated focused test project for wood save checks.")
		get_tree().quit(1)
		return
	get_tree().current_scene = null
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	var cases: Array[String] = ["before", "handoff", "last", "depleted", "mixed", "capacity", "delivery", "manual", "queued", "move", "gold"]
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="): _phase = arg.trim_prefix("--phase=")
		if arg.begins_with("--case="): cases.assign([arg.trim_prefix("--case=")])
	if _phase not in ["both", "writer", "reader"] or (_phase != "both" and cases.size() != 1):
		push_error("Separate writer and reader phases require one --case.")
		get_tree().quit(1)
		return
	for mode: String in cases:
		_case = mode
		if _phase != "reader":
			await _write_checkpoint()
		if _phase != "writer" and _failures.is_empty():
			await _read_checkpoint()
		if not _failures.is_empty():
			break
	if is_instance_valid(_main):
		_main.queue_free()
		await get_tree().process_frame
	print("WOOD_SAVE ", ProjectSettings.get_setting("application/config/version"), " ", _phase, " ", cases, " failures=", _failures)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _wait_main() -> bool:
	_main = null
	for frame: int in 900:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene != null and scene.get("_building_placement") != null:
			_main = scene
			_main.process_mode = Node.PROCESS_MODE_DISABLED
			return true
	_check(false, "Main did not start")
	return false


func _write_checkpoint() -> void:
	SoloSave.discard_save("wood_fixture")
	GameManager.selected_map_seed = 1613
	GameManager.selected_map_archetype = MapData.MapArchetype.WOODLAND_FLANKS
	GameManager.guided_opening_enabled = false
	get_tree().change_scene_to_file("res://scenes/main/main.tscn")
	if not await _wait_main():
		return
	await get_tree().process_frame # flush opening assignment and deferred checkpoint
	if _case == "before":
		_check_older_record()
	var map: Node = _main.game_map
	var worker: Villager = _main._player_units[0][0]
	var first: ResourceNode
	var second: ResourceNode
	for source: ResourceNode in map.resource_nodes.values():
		if source.resource_type != "wood":
			continue
		var distance := source.position.distance_to(_main._player_town_center.position)
		if distance < 520.0 or distance > 820.0:
			continue
		var neighbor := map.resource_nodes.get(source.tile_position + Vector2i.RIGHT) as ResourceNode
		if neighbor != null and neighbor.resource_type == "wood":
			first = source
			second = neighbor
			first.remaining = 3
			second.remaining = 3
			break
	_check(first != null, "two adjacent trees")
	if first == null:
		return
	# Keep a finite pair among the real map's registered trees. Remove only
	# competing neighbors in the fixture, without crediting the player.
	for source: ResourceNode in map.resource_nodes.values():
		if source == first or source == second or source.resource_type != "wood":
			continue
		if source.tile_position.distance_squared_to(first.tile_position) <= 8:
			source.harvest(source.remaining)
	worker.gather_rate = 1.0  # One wood a bite, so every step can be caught.
	worker.command_stop()
	worker.position = map.tile_to_world(first.tile_position + Vector2i.LEFT)
	_main._update_fog_of_war()
	if _case in ["mixed", "capacity", "gold"]:
		var kind: String = {"mixed": "food", "gold": "gold", "capacity": "wood"}[_case]
		var amount := UnitData.VILLAGER_CARRY_CAPACITY - 3 if _case == "capacity" else 2
		for source: ResourceNode in map.resource_nodes.values():
			if source.resource_type == kind and source.remaining > amount:
				worker.carried_resource_type = kind
				worker.carried_amount = source.harvest(amount)
				worker._cargo = {kind: worker.carried_amount}
				break
		_check(worker.carried_amount == amount, "seeded partial bag from real stock")
	var move_goal := first.position
	if _case == "gold":
		_check(worker.command_dropoff(_main._player_town_center), "manual gold delivery accepted")
	else:
		_check(worker.command_gather(first), "first tree visible and accepted")
	if _case == "queued":
		_check(worker.enqueue_order({"kind": "move", "position": move_goal}), "queue a move before depletion")
	var reached := false
	for tick: int in 900:
		worker._process(STEP)
		match _case:
			"before": reached = first.remaining == 1
			"handoff": reached = first.remaining == 0 and worker.gather_target == second
			"last": reached = second.remaining == 2 and worker.gather_timer >= 0.5
			"depleted": reached = second.remaining == 0
			"cut", "queued": reached = first.remaining == 0
			"move":
				if first.remaining == 1:
					worker.command_move(move_goal)
					reached = true
			"mixed", "capacity", "delivery", "gold": reached = worker.is_returning_resources()
			"manual": reached = first.remaining == 1 and worker.command_dropoff(_main._player_town_center)
		if reached: break
	_check(reached, "reached requested transition")
	if not reached:
		return
	var expected := {
		"bank": ResourceManager.get_all_resources(0).duplicate(), "cargo": worker.get_carried_resources(),
		"first": first.tile_position, "second": second.tile_position, "left": [first.remaining, second.remaining],
		"path": worker.path, "point": worker._service_destination, "state": worker.current_state,
		"timer": worker.gather_timer, "work": worker._fractional_harvest
	}
	_check(SoloSave.save_current("wood_fixture") and SoloSave.get_status().durable, "checkpoint persisted")
	var file := FileAccess.open(EXPECTED, FileAccess.WRITE)
	file.store_var(expected, false)
	file.close()
	print("WROTE ", _case, " cargo=", expected.cargo, " trees=", expected.left, " path=", worker.path.size())


func _check_older_record() -> void:
	const STATE = preload("res://scripts/main/solo_match_state.gd")
	var codec := STATE.new()
	var snapshot: Dictionary = codec.capture(_main)
	for actor: Dictionary in snapshot.actors:
		if actor.has("worker"):
			actor.worker.erase("_service_target_id")
			actor.worker.erase("_gather_last_known_instance_id")
			break
	_check(STATE.validate(snapshot) == "Incomplete worker job.", "incomplete save rejected before restore")
	# The field reader also supports partial records. Missing or zero IDs
	# cannot prove that a worker's observed resource has been exhausted.
	var probe := Villager.new()
	probe.current_state = UnitBase.State.GATHERING
	probe._gather_last_known_instance_id = 123
	for record: Dictionary in [{"_service_kind": "work", "carried_amount": 3}, {"_service_kind": "work", "_service_target_id": 0}, {"_service_kind": "work", "_service_target_id": 999}]:
		codec._restore_worker(probe, record)
		_check(probe._gather_last_known_instance_id == 123, "partial record preserves last observation")
	probe.current_state = UnitBase.State.MOVING
	for i: int in 2:
		codec._restore_worker(probe, {"_dropoff_route_active": true})
	_check(probe.arrived_at_destination.get_connections().size() == 1, "repeat restore connects arrival only once")
	probe.free()


func _read_checkpoint() -> void:
	SoloSave.reload_save()
	if not SoloSave.has_save() or not SoloSave.resume_match():
		_check(false, "resume accepted")
		return
	if not await _wait_main():
		return
	var expected: Dictionary = FileAccess.open(EXPECTED, FileAccess.READ).get_var(false)
	var worker: Villager = _main._player_units[0][0]
	var map: Node = _main.game_map
	_check(ResourceManager.get_all_resources(0) == expected.bank, "restore never pays cargo early")
	_check(worker.get_carried_resources() == expected.cargo and worker.current_state == expected.state, "restores work and manifest")
	_check(is_equal_approx(worker.gather_timer, expected.timer) and is_equal_approx(worker._fractional_harvest, expected.work), "restores work progress")
	for index: int in 2:
		var node := map.resource_nodes.get([expected.first, expected.second][index]) as ResourceNode
		_check((node.remaining if node != null else 0) == expected.left[index], "depleted tiles stay depleted and live stock is exact")
	if _case in ["before", "handoff", "last"]:
		var target: ResourceNode = map.resource_nodes[expected.first if _case == "before" else expected.second]
		_check(worker.gather_target == target and worker._gather_last_known_instance_id == target.get_instance_id(), "live tree rebound")
		_check(worker._service_target_id == target.get_instance_id() and worker._service_destination == expected.point and worker.path == expected.path, "route and reservation rebound")
	var deliveries: Dictionary = {}
	worker.resource_deposited.connect(func(kind: String, amount: int) -> void:
		deliveries[kind] = int(deliveries.get(kind, 0)) + amount
	)
	var connected := worker.arrived_at_destination.is_connected(worker._on_arrived_for_dropoff)
	_check(connected == worker._dropoff_route_active, "only a real depot route gets an arrival callback")
	if _case in ["depleted", "cut", "queued"]:
		_check(worker._service_target_id == 0 and worker._gather_last_known_instance_id == 0, "no stale ID for the exhausted work point")
	for tick: int in 3600:
		worker._process(STEP)
		if not deliveries.is_empty() or worker.current_state == UnitBase.State.IDLE:
			break
	if _case in ["queued", "move"]:
		_check(worker.current_state == UnitBase.State.IDLE and worker.queued_orders.is_empty(), "manual move runs to completion")
		_check(worker.position.distance_to(map.tile_to_world(expected.first)) < 5.0, "move destination preserved")
		_check(deliveries.is_empty() and worker.get_carried_resources() == expected.cargo and ResourceManager.get_all_resources(0) == expected.bank, "manual movement keeps cargo without inventing a return")
		return
	var owed := {"wood": 6}
	match _case:
		"cut", "delivery": owed = expected.cargo
		"manual": owed = {"wood": 2}
		"gold": owed = {"gold": 2}
		"capacity": owed = {"wood": UnitData.VILLAGER_CARRY_CAPACITY}
		"mixed": owed = {"food": 2, "wood": 3}
	print("READ ", _case, " arrival_connected=", connected, " delivered=", deliveries, " cargo=", worker.get_carried_resources())
	_check(not worker._dropoff_route_active and not worker.arrived_at_destination.is_connected(worker._on_arrived_for_dropoff), "one-shot callback and route both retired")
	_check(deliveries == owed and worker.carried_amount == 0, "actual delivery and empty bag")
	for kind: String in ["food", "wood", "gold"]:
		_check(ResourceManager.get_resource(0, kind) == expected.bank[kind] + int(owed.get(kind, 0)), kind + " exactly once")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(_case + " " + message)
