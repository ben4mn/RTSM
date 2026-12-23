extends Node
## Real Main/SelectionManager/UnitBase route feedback with a deterministic
## navigation barrier. Fixture units and flat navigation are synthetic; no
## paid match or physical-phone claim. Movement and orders use runtime code.

const OUTPUT := "res://output/mobile-orders-2026-10-10"
const INFANTRY_SCENE: PackedScene = preload("res://scenes/units/infantry.tscn")
const START := Vector2i(21, 23)
const GOAL := Vector2i(27, 23)
const GAP := Vector2i(24, 28)

var _failures: Array[String] = []
var _records: Array[Dictionary] = []
var _main: Node
var _map: Node2D
var _selection: SelectionManager
var _overlay: Node2D
var _navigation: CountingPathfinding


class CountingPathfinding extends Pathfinding:
	var requests: int = 0

	func _init(generator: MapGenerator) -> void:
		super(generator)

	func get_tile_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
		requests += 1
		return super.get_tile_path(from, to)

	func get_tile_path_to_any(from: Vector2i, destinations: Array[Vector2i], max_path_checks: int = 32, start_recovery_radius: int = 4) -> Array[Vector2i]:
		requests += 1
		return super.get_tile_path_to_any(from, destinations, max_path_checks, start_recovery_radius)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.selected_population_limit = 30
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_expect(_main.get("_building_placement") != null, "real Main did not initialize")
	if _main.get("_building_placement") == null:
		_finish()
		return
	_map = _main.get("game_map") as Node2D
	_selection = _map.get("selection_mgr") as SelectionManager
	_overlay = _map.get_node_or_null("CommandPaths") as Node2D
	_expect(_overlay != null, "production GameMap does not attach CommandPaths")
	if _overlay == null:
		_finish()
		return
	_main.set_process(false)
	_map.set_process(false)
	(_main.get("ai_controller") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	var flat := MapGenerator.new(101)
	flat.call("_init_grid")
	_navigation = CountingPathfinding.new(flat)
	for y: int in MapData.MAP_HEIGHT:
		_navigation.set_solid(Vector2i(GAP.x, y), y != GAP.y)
	_map.set("pathfinding", _navigation)
	var worker: UnitBase = (_main.get("_player_units")[0] as Array)[0] as UnitBase
	worker.command_stop()
	worker.global_position = _map.tile_to_world(START)
	_selection.select_single(worker)
	_main.call("_arm_move_command")
	_main.call("_on_move_command", GOAL)
	var issued_path: PackedVector2Array = worker.path.duplicate()
	_expect(issued_path.has(_map.tile_to_world(GAP)), "Main-issued path did not use the only barrier gap")
	_expect(_polyline_length(issued_path) > worker.global_position.distance_to(worker.move_target) * 1.2, "navigation fixture does not require a meaningful detour")
	var routes: Array[Dictionary] = _routes()
	_expect(routes.size() == 1, "one moving worker must have one feedback route")
	if routes.size() == 1:
		var points: PackedVector2Array = routes[0]["points"]
		_expect(points.has(_map.tile_to_world(GAP)), "feedback replaced the obstacle detour with a straight line")
		_expect(points[0].is_equal_approx(worker.global_position), "feedback must start at the unit's current position")
		_expect(points[-1] == worker.move_target and not routes[0]["work"], "the line does not end where the villager was sent")
	_record("issued_detour", routes, worker)
	var shown: Dictionary = _overlay.get("_shown_order")
	shown["started"] = Time.get_ticks_msec() / 1000.0 - 1.7
	var fading: Array[Dictionary] = _routes()
	_expect(fading.size() == 1 and float(fading[0]["opacity"]) > 0.0 and float(fading[0]["opacity"]) < 0.6, "route preview does not fade gently after its brief display")
	shown["started"] = Time.get_ticks_msec() / 1000.0 - 2.1
	_expect(_routes().is_empty(), "route lines remain visible beyond two seconds")
	_selection.deselect_all()
	_selection.select_single(worker)
	_expect(not _routes().is_empty(), "reselection must offer a fresh brief route preview")
	var before_feedback: int = _navigation.requests
	for repeat: int in 20:
		_routes()
		worker.get_remaining_navigation_path()
	_expect(_navigation.requests == before_feedback, "reading route feedback invokes pathfinding")
	var initial_position: Vector2 = worker.global_position
	for step: int in 80:
		worker.call("_process_moving", 0.05)
	_expect(worker.global_position.distance_to(initial_position) > 30.0 and worker.path_index > 1, "runtime movement did not consume waypoints naturally")
	routes = _routes()
	if not routes.is_empty():
		var points: PackedVector2Array = routes[0]["points"]
		_expect(points[0].is_equal_approx(worker.global_position), "moving route remains anchored at the original command position")
		_expect(not points.has(initial_position), "feedback retains already consumed waypoints")
	_record("advanced_detour", routes, worker)
	_selection.deselect_all()
	_expect(_routes().is_empty(), "deselect leaves a command path visible")
	_selection.select_single(worker)
	_expect(not _routes().is_empty(), "reselecting a moving unit does not restore its live route")
	worker.command_stop()
	_expect(_routes().is_empty() and worker.get_remaining_navigation_path().is_empty(), "Stop leaves stale waypoints or a destination marker")
	worker.command_move_path(PackedVector2Array([worker.global_position, _map.tile_to_world(Vector2i(21, 29))]))
	for step: int in 1200:
		if worker.current_state != UnitBase.State.MOVING:
			break
		worker.call("_process_moving", 0.05)
	_expect(worker.current_state == UnitBase.State.IDLE, "bounded runtime movement did not arrive")
	_expect(_routes().is_empty(), "arrival leaves a command path visible")
	_record("arrival", _routes(), worker)
	_test_who_has_a_line()
	_finish()


## Only one villager or Scout: no soldier, no group, no enemy, nobody hidden.
func _test_who_has_a_line() -> void:
	var goal: Vector2 = _map.tile_to_world(Vector2i(15, 15))
	var walk := func(unit: UnitBase) -> UnitBase:
		unit.command_move_path(PackedVector2Array([unit.global_position, goal]))
		return unit
	var warrior: UnitBase = walk.call(_fixture_unit(0, Vector2i(10, 10)))
	var archer: UnitBase = walk.call(_fixture_unit(0, Vector2i(10, 11)))
	_selection.select_single(warrior)
	_expect(_routes().is_empty(), "a soldier shows a line")
	_selection.select_many([warrior, archer])
	_expect(_routes().is_empty(), "a group shows a line")
	var scout: UnitBase = load("res://scenes/units/scout.tscn").instantiate()
	scout.position = _map.tile_to_world(Vector2i(10, 12))
	_map.get_node("UnitsContainer").add_child(scout)
	scout.set_process(false)
	walk.call(scout)
	_selection.select_single(scout)
	_expect(_routes().size() == 1, "a Scout sent by hand has no line")
	scout.hide()
	_expect(_routes().is_empty(), "a hidden Scout shows his way")
	scout.show()
	scout.player_owner = 1
	_expect(_routes().is_empty(), "an enemy shows his way")
	scout.player_owner = 0
	_selection.select_many([scout, warrior])
	_expect(_routes().is_empty(), "a Scout among soldiers shows a line")
	_selection.deselect_all()
	_expect(_routes().is_empty(), "nobody is picked and a line is left")


func _fixture_unit(owner: int, tile: Vector2i) -> UnitBase:
	var unit := INFANTRY_SCENE.instantiate() as UnitBase
	unit.player_owner = owner
	unit.position = _map.tile_to_world(tile)
	_map.get_node("UnitsContainer").add_child(unit)
	unit.set_process(false)
	unit.stance = UnitBase.Stance.STAND_GROUND
	return unit


func _routes() -> Array[Dictionary]:
	var route: Dictionary = _overlay.call("get_display_route")
	var routes: Array[Dictionary] = []
	if not route.is_empty():
		routes.append(route)
	return routes


func _polyline_length(points: PackedVector2Array) -> float:
	var total: float = 0.0
	for index: int in range(1, points.size()):
		total += points[index - 1].distance_to(points[index])
	return total


func _record(name: String, routes: Array[Dictionary], unit: UnitBase) -> void:
	var serialized: Array[Dictionary] = []
	for route: Dictionary in routes:
		var points: Array = []
		for point: Vector2 in route["points"]:
			points.append([point.x, point.y])
		serialized.append({"work": route["work"], "points": points})
	_records.append({"state": name, "unit_position": str(unit.global_position), "path_index": unit.path_index, "routes": serialized, "navigation_requests": _navigation.requests})


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _finish() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var evidence := FileAccess.open(OUTPUT + "/command-path-regression.json", FileAccess.WRITE)
	evidence.store_string(JSON.stringify({"evidence": "Real Main orders, real selection and natural UnitBase movement with a synthetic flat A* map/one-gap barrier and injected combat/group fixtures. No paid match or physical device claim.", "records": _records, "failures": _failures}, "  "))
	if is_instance_valid(_main):
		_main.free()
	for failure: String in _failures:
		push_error("[FAIL] command_path_feedback: " + failure)
	if _failures.is_empty():
		print("[PASS] command_path_feedback")
	get_tree().quit(0 if _failures.is_empty() else 1)
