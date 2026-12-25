extends "res://tools/deck_fixture.gd"
## Keyboard and mouse on a computer: every shortcut once, the mouse on the map
## and on cards, and a save that holds what only the keyboard can set.

const B := BuildingData.BuildingType
const U := UnitData.UnitType


func run_cases() -> void:
	case_name = "deck_keyboard"
	await _test_picking()
	await _test_orders()
	await _test_town()
	await _test_match_keys()
	await _test_mouse()
	await _test_old_save()


func key(code: Key, ctrl: bool = false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.ctrl_pressed = ctrl
		event.pressed = pressed
		get_viewport().push_input(event, true)


func mouse(button: MouseButton, at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = at
	event.global_position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func click(button: MouseButton, at: Vector2) -> void:
	mouse(button, at, true)
	mouse(button, at, false)
	await frames(2)


func picked() -> Array:
	return map.selection_mgr.selected


func _test_picking() -> void:
	var near: Vector2 = tc.global_position + Vector2(150, 110)
	for index: int in 3:
		place(U.INFANTRY, 0, near + Vector2(index * 22, 0))
	key(KEY_M)
	expect(picked().size() == 3, "M picks the fighters, not %d" % picked().size())
	key(KEY_1, true)
	key(KEY_ESCAPE)
	expect(picked().is_empty(), "Esc unpicks")
	key(KEY_1)
	expect(picked().size() == 3, "1 recalls the group saved with Ctrl+1")
	map.camera.position = near + Vector2(900, 0)
	key(KEY_SPACE)
	expect(map.camera.position.distance_to(near) < 200.0, "Space looks at what is picked")
	key(KEY_ESCAPE)
	map.camera.position = near + Vector2(900, 0)
	key(KEY_F)
	expect(map.camera.position.distance_to(near) < 200.0, "F looks at the army")
	key(KEY_A, true)
	expect(picked().size() > 3, "Ctrl+A picks everybody")
	key(KEY_ESCAPE)
	var worker: Villager = main._player_units[0].filter(func(unit: Node) -> bool: return unit is Villager)[0]
	worker.set_state(UnitBase.State.IDLE)
	key(KEY_PERIOD)
	expect(picked() == [worker], "the full stop finds an idle villager")
	key(KEY_ESCAPE)


func _test_orders() -> void:
	key(KEY_M)
	var fighters: Array = picked().duplicate()
	key(KEY_R)
	await look_at_place(fighters[0].global_position)
	await click(MOUSE_BUTTON_LEFT, open_ground())
	expect(fighters.all(func(unit: UnitBase) -> bool: return unit._patrol_active), "R and a click patrol")
	key(KEY_T)
	expect(fighters.all(func(unit: UnitBase) -> bool: return not unit._patrol_active and unit.current_state == UnitBase.State.IDLE), "T stops them")
	key(KEY_R)
	key(KEY_ESCAPE)
	expect(picked().size() == 3 and not map.selection_mgr.unit_command_armed, "Esc puts the patrol away first")
	key(KEY_ESCAPE)


func _test_town() -> void:
	give(2000)
	key(KEY_H)
	expect(picked() == [tc], "H picks the Town Center")
	var queue: ProductionQueue = tc.get_production_queue()
	var before: int = queue.get_queue_size()
	key(KEY_Q)
	expect(queue.get_queue_size() == before + 1, "Q trains")
	queue.cancel_all()
	deck.close_bar()
	map.selection_mgr.deselect_all()
	key(KEY_B)
	expect(deck.bar_name == &"build", "B opens Build, not %s" % deck.bar_name)
	key(KEY_B)
	expect(deck.bar_name == &"", "and closes it")
	var house: BuildingBase = main._spawn_building(B.HOUSE, 0, map.world_to_tile(tc.global_position) + Vector2i(7, 7))
	house.state = BuildingBase.State.ACTIVE
	map.selection_mgr.select_single(house)
	key(KEY_DELETE)
	await frames(2)
	expect(not is_instance_valid(house) or house.state == BuildingBase.State.DESTROYED, "Delete takes the building down")
	deck.close_bar()
	map.selection_mgr.deselect_all()


func _test_match_keys() -> void:
	var pace: float = Engine.time_scale
	Engine.time_scale = 1.0
	key(KEY_EQUAL)
	expect(Engine.time_scale > 1.0, "+ is faster")
	key(KEY_MINUS)
	expect(is_equal_approx(Engine.time_scale, 1.0), "- is slower")
	Engine.time_scale = pace
	key(KEY_P)
	expect(GameManager.current_state == GameManager.GameState.PAUSED, "P pauses")
	await frames(2)
	key(KEY_P)
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "and goes on")
	key(KEY_F2)
	expect(main.hud.get_secondary_surface_name() != "none", "F2 opens the guide")
	key(KEY_ESCAPE)
	expect(main.hud.get_secondary_surface_name() == "none" and GameManager.current_state == GameManager.GameState.PLAYING, "Esc closes it")
	key(KEY_ESCAPE)
	expect(GameManager.current_state == GameManager.GameState.PAUSED, "Esc with nothing open pauses")
	await frames(2)
	key(KEY_ESCAPE)
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "and goes on")


func _test_mouse() -> void:
	var fighters: Array = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == U.INFANTRY)
	await look_at_place(fighters[0].global_position)
	map.selection_mgr._last_touch_input_msec = -100000
	var from: Vector2 = screen_of(fighters[0].global_position)
	var to: Vector2 = from
	for unit: UnitBase in fighters:
		from = from.min(screen_of(unit.global_position) - Vector2(30, 40))
		to = to.max(screen_of(unit.global_position) + Vector2(30, 30))
	mouse(MOUSE_BUTTON_LEFT, from, true)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(motion, true)
	mouse(MOUSE_BUTTON_LEFT, to, false)
	await frames(2)
	expect(picked().size() == 3, "a drag draws a box around the three, not %d" % picked().size())
	var spot: Vector2 = open_ground()
	await click(MOUSE_BUTTON_RIGHT, spot)
	expect(fighters.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and unit.attack_move), "a right click sends them, ready to fight like a tap")
	expect(picked().size() == 3, "a mouse keeps them picked, not %d" % picked().size())
	var zoom: float = map.camera.zoom.x
	await click(MOUSE_BUTTON_WHEEL_DOWN, spot)
	await wait(0.3)
	expect(not is_equal_approx(map.camera.zoom.x, zoom), "the wheel zooms")
	key(KEY_T)
	key(KEY_ESCAPE)


## Patrols and groups come back, nobody goes on standing his ground, and a Repeat switch of an old save is
## read and does nothing.
func _test_old_save() -> void:
	key(KEY_M)
	key(KEY_2, true)
	var fighter: UnitBase = picked()[0]
	fighter.stance = UnitBase.Stance.STAND_GROUND
	fighter.command_patrol(fighter.global_position + Vector2(200, 0))
	expect(fighter._patrol_active, "no patrol to save")
	give(500)
	var data: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
	expect(data.get("schema", data.get("version", 3)) == 3, "the save has another number")
	for record: Dictionary in data.actors:
		if record.has("queue"):
			record.queue["auto_queue_enabled"] = true
			record.queue["auto_queue_unit_type"] = U.VILLAGER
	expect(SAVE.validate(data) == "", "the old save is refused: %s" % SAVE.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	rich = false
	expect(await boot(), "the old save does not start")
	key(KEY_2)
	expect(picked().size() == 3, "the group came back with %d" % picked().size())
	expect(picked().all(func(unit: UnitBase) -> bool: return unit.stance == UnitBase.Stance.AGGRESSIVE), "somebody still stands his ground and nobody can tell him not to")
	expect(picked().any(func(unit: UnitBase) -> bool: return unit._patrol_active), "the patrol did not come back")
	var queue: ProductionQueue = tc.get_production_queue()
	await step(3.0)
	expect(queue.get_queue_size() == 0, "Repeat trains by itself")
