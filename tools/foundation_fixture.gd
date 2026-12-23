extends Node
## One quiet match for tests of sites and their builders: nothing moves or
## thinks by itself, and `_place` pays for a real foundation near home.

const SEND := FoundationRescue.ACTION
var _failures: Array[String] = []
var _main: Node
var _map: Node2D
var _hud: CanvasLayer
var _selection: SelectionManager
var _profile: String
var _workers: Array[Villager] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	pass


func _start_match(phone: Vector2i) -> void:
	_profile = str(phone)
	get_window().size = phone
	get_window().content_scale_size = Vector2i(844, 390)
	GameManager.ui_scale = 1.0
	get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(get_window().content_scale_size), 1.0)
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_map_seed = 1612
	GameManager.guided_opening_enabled = false
	await _frames(3)
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main._building_placement != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_map = _main.game_map
	_hud = _main.hud
	_selection = _map.selection_mgr
	_main.set_process(false)
	_main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	_main.get_node("StrategyController").set_process(false)
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	await _frames(5)
	_main._update_fog_of_war()
	_workers.assign(_main._player_units[0].filter(func(u: UnitBase) -> bool: return u is Villager))


func _place(kind: int) -> BuildingBase:
	var home: Vector2i = _map.map_generator.spawn_positions[0]
	for radius: int in range(4, 11):
		for y: int in range(-radius, radius + 1):
			for x: int in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius: continue
				var point: Vector2 = _map.tile_to_world(home + Vector2i(x, y))
				if not _main._building_placement.revalidate_confirmation(kind, point, 0): continue
				var bank := ResourceManager.get_all_resources(0).duplicate()
				var cost := BuildingData.get_building_cost(kind, 0)
				_expect(TouchEconomy.of(_main).place_at(kind, home + Vector2i(x, y), _selection.selected[0] if not _selection.selected.is_empty() else null), "place " + BuildingData.get_building_name(kind))
				for key: String in cost:
					_expect(ResourceManager.get_resource(0, key) == bank[key] - cost[key], "paid " + BuildingData.get_building_name(kind))
				return _main._player_buildings[0].back()
	_expect(false, "no legal site for " + BuildingData.get_building_name(kind))
	return null


func _assigned(site: BuildingBase) -> Array[Villager]:
	return _workers.filter(func(worker: Villager) -> bool: return worker.build_target == site and worker.has_active_build_order())


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(_profile + ": " + message)
