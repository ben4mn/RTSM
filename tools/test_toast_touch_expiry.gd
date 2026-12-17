extends "res://tools/garrison_fixture.gd"
## A staged offer in the live 844px HUD, with real GUI, selection and camera
## routing. This isolates the input path from the timing of actual mining.

const OFFER := "Gold is running out · tap: next gold"
const POINT := Vector2(642, 81)
var _lane: ToastLane
var _actions := 0
var _orders := 0
var _starts := 0


func boot() -> bool:
	GameManager.selected_map_seed = 1610
	GameManager.selected_map_archetype = MapData.MapArchetype.OPEN_PLAINS
	GameManager.selected_population_limit = 80
	GameManager.selected_difficulty = 1
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_size = get_window().size
	return await super.boot()


func run_cases() -> void:
	case_name = "toast_touch_expiry"
	Input.emulate_mouse_from_touch = true
	Engine.time_scale = 1.5
	main.set_process(false)
	TouchEconomy.of(main).process_mode = Node.PROCESS_MODE_DISABLED
	EconomyHints.of(main).process_mode = Node.PROCESS_MODE_DISABLED
	_lane = main.hud._notification_container
	var fighter := spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(4, 0))
	map.selection_mgr.select_single(fighter)
	map.selection_mgr.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	map.selection_mgr.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	await _frames()
	main.hud._set_secondary_surface(main.hud.SecondarySurface.RECRUIT)
	await _frames()
	expect(main.hud._strategy_overview._field_recruit != null and main.hud._strategy_overview._field_recruit.is_visible_in_tree(), "Recruit + is open")
	var camera: Vector2 = map.camera.position
	_lane.clear()
	_lane.push(OFFER, KingdomTheme.AMBER, 8.0, _answer, 2, func() -> bool: return true)
	await get_tree().create_timer(4.9, true, false, true).timeout
	expect(_lane.is_showing(OFFER), "the offer survives until the feedback arrives")
	if not _lane.is_showing(OFFER):
		return
	var bounds := _lane._live_pills()[0].get_global_rect()
	expect(bounds.has_point(POINT), "reported phone tap is in the live offer: " + str(bounds))
	_lane.push("Unit trained: Warrior")
	await get_tree().create_timer(0.2, true, false, true).timeout
	expect(_lane.is_showing(OFFER) and _lane._live_pills()[0].get_global_rect() == bounds, "routine feedback leaves a five-second reading window")
	await _touch(POINT, true)
	await _touch(POINT, false)
	print("TOAST at 5.1s, Recruit + open, ", POINT, ": actions=", _actions, " orders=", _orders)
	expect(_actions == 1 and _orders == 0, "late intentional tap answers exactly once")
	await get_tree().create_timer(0.45, true, false, true).timeout
	expect(_lane.is_showing("Unit trained: Warrior"), "recent feedback appears as soon as the action retires")
	_lane.clear()
	Engine.time_scale = 4.0
	_lane.push(OFFER, Color.WHITE, 1.0, _answer)
	await get_tree().create_timer(0.6, true, false, true).timeout
	expect(_lane.is_showing(OFFER), "an action's lifetime uses real seconds at 4x")
	var deadline := Time.get_ticks_msec() + 2000
	while _lane.visible_count() > 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	expect(_lane.visible_count() == 0, "the timed action expires")
	var orders_before := _orders
	Input.emulate_touch_from_mouse = false
	await _mouse(true)
	expect(map.selection_mgr._mouse_contact_tokens.is_empty(), "a physical left press has no world owner during grace")
	await _mouse(false)
	await _touch(POINT, true)
	expect(_world_clear(), "a late press on the expired target cannot begin an order or pan")
	await get_tree().create_timer(0.4, true, false, true).timeout
	await _touch(POINT, false)
	print("TOAST after expiry at 4x, held past grace: new orders=", _orders - orders_before)
	expect(_orders == orders_before and map.selection_mgr.selected == [fighter], "release after grace cannot move the army")
	await _touch(POINT, true)
	expect(not _world_clear(), "the old target promptly returns to the map")
	await _touch(POINT, false, true)

	_lane.push(OFFER, Color.WHITE, 8.0, _answer, 2, Callable(), true, func() -> void: _starts += 1)
	await _frames()
	await _touch(POINT, true)
	_lane.dismiss(OFFER)
	await _touch(POINT, false)
	expect(_starts == 1 and _actions == 1 and _orders == 0, "dismissal while held cannot commit an action or move")
	await _touch(POINT, true)
	expect(_world_clear(), "a repeat tap on a withdrawn offer stays off the map")
	await get_tree().create_timer(0.4, true, false, true).timeout
	var drag := InputEventScreenDrag.new()
	drag.position = get_viewport().get_final_transform() * (POINT + Vector2(55, 35))
	drag.relative = Vector2(55, 35)
	Input.parse_input_event(drag)
	await _frames()
	expect(map.camera.position.is_equal_approx(camera), "the retired contact cannot start a pan after grace")
	await _touch(POINT + Vector2(55, 35), false)
	_lane.push(OFFER, Color.WHITE, 8.0, _answer)
	await _frames()
	_lane.dismiss(OFFER)
	var outside := bounds.position + Vector2(-1, 10)
	await _touch(outside, true)
	expect(not _world_clear(), "outside the exact former target is still playable")
	await _touch(outside, false, true)
	_lane.push(OFFER, Color.WHITE, 8.0, _answer)
	await _frames()
	await _touch(POINT, true)
	await _touch(POINT, false)
	expect(_actions == 2, "a new overlapping action takes precedence over grace")
	_lane.clear()
	Input.emulate_touch_from_mouse = true
	await _mouse(true)
	expect(map.selection_mgr._mouse_contact_tokens.is_empty() and _world_clear(), "late left mouse and emulated contacts stay off the map")
	await _mouse(false)
	expect(_orders == 0 and map.selection_mgr.selected == [fighter] and map.camera.position.is_equal_approx(camera), "no camera jump, selection change or world order")
	await get_tree().create_timer(0.4, true, false, true).timeout
	_lane.push("Plain message", Color.WHITE, 1.0)
	await _frames()
	_lane.clear()
	await _touch(POINT, true)
	expect(not _world_clear(), "passive messages never reserve the map")
	await _touch(POINT, false, true)
	await _check_priority()


func _check_priority() -> void:
	_lane.push(OFFER, Color.WHITE, 8.0, _answer, 2, func() -> bool: return true)
	await get_tree().create_timer(0.25, true, false, true).timeout
	_lane.push("Town under attack", Color.WHITE, 4.0, Callable(), ToastLane.Priority.HIGH)
	expect(_lane.is_showing("Town under attack") and _lane.is_hint_waiting(OFFER), "an urgent alert still preempts the offer")
	_lane.dismiss("Town under attack")
	await get_tree().create_timer(0.25, true, false, true).timeout
	var pill := _lane._live_pills()[0]
	_lane.push("Waypoint added")
	expect(_lane.is_showing(OFFER), "routine feedback waits for the restored offer")
	(pill.get_meta("toast_tween") as Tween).custom_step(6.0)
	expect(_lane.is_showing("Waypoint added") and _lane.is_hint_waiting(OFFER), "routine feedback wins once the reading window ends")


func _answer() -> void:
	_actions += 1


func _world_clear() -> bool:
	return map._touch_points.is_empty() and map.selection_mgr._active_touch_indices.is_empty()


func _touch(point: Vector2, down: bool, canceled: bool = false) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = get_viewport().get_final_transform() * point
	touch.pressed = down
	touch.canceled = canceled
	Input.parse_input_event(touch)
	await _frames()


func _mouse(down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = get_viewport().get_final_transform() * POINT
	event.global_position = event.position
	event.pressed = down
	Input.parse_input_event(event)
	await _frames()


func _frames() -> void:
	for frame: int in 3:
		await get_tree().process_frame
