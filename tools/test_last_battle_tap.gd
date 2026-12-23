extends Node
## Run via tools/run_focused_tests.py --only test_last_battle_tap.
## Real viewport contacts on either side of the final 667x375 battle frame.

const RESULT := preload("res://scenes/ui/game_over_screen.tscn")
const SCOUT := Vector2(610, 85)
const DEFEND := Vector2(494, 192)
var _actions: Array[String] = []
var _failures: Array[String] = []
var _field_presses: Array[int] = []
var _finger := 500


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	Input.emulate_touch_from_mouse = true
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_size = Vector2i(844, 390)
	get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(667, 375), Vector2(844, 390), 1.0)
	Engine.time_scale = 1.5
	$GameMap/SelectionManager.world_gesture_started.connect(func(index: int, _pos: Vector2) -> void:
		# Emulated mouse can also enter the world dispatcher as index -1.
		if index >= 0:
			_field_presses.append(index)
	)
	for frame: int in 3:
		await get_tree().process_frame
	for reduced: bool in [false, true]:
		GameManager.reduced_motion = reduced
		await _check_battle()
	# The last real field press is now stale. Neither a desktop click with
	# touch emulation nor a HUD-owned contact should start another long guard.
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = SCOUT
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		Input.parse_input_event(mouse)
		await get_tree().process_frame
	var hud := ColorRect.new()
	hud.size = get_viewport().get_visible_rect().size
	hud.gui_input.connect(func(_event: InputEvent) -> void: hud.accept_event())
	add_child(hud)
	await _tap(SCOUT)
	hud.free()
	var screen := _show_result()
	await _until(Time.get_ticks_msec() + 430)
	await _tap(_center(screen.rematch_button))
	_expect(_actions == ["rematch"], "ordinary one-tap Rematch delayed after mouse or HUD contact")
	screen.free()
	get_tree().paused = false
	for failure: String in _failures:
		push_error("[FAIL] last_battle_tap: " + failure)
	if _failures.is_empty():
		print("[PASS] last_battle_tap: late battlefield taps, held release, reduced motion and fresh Rematch")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_battle() -> void:
	_field_presses.clear()
	var first_finger := _finger + 1
	var first := Time.get_ticks_msec()
	await _tap(SCOUT)
	await _until(first + 385)
	await _tap(SCOUT)
	_expect(_field_presses == [first_finger, first_finger + 1], "expected Scout fingers %d and %d, received %s" % [first_finger, first_finger + 1, _field_presses])
	var screen := _show_result()
	var shown := Time.get_ticks_msec()
	# Replay the recorded point, then hit each action directly in case native
	# font metrics place the Web tap just outside the row.
	await _until(shown + 450)
	await _tap(DEFEND)
	for button: Button in [screen.report_button, screen.main_menu_button, screen.play_again_button, screen.rematch_button]:
		await _tap(_center(button))
		_expect(not button.disabled and button.size.y >= 48, button.text + " unavailable during guard")
	_expect(_actions.is_empty() and screen.visible and get_tree().paused, "battle order escaped into " + str(_actions))
	var rematch := _center(screen.rematch_button)
	_expect(Time.get_ticks_msec() - shown < 850, "fixture missed the extended guard")
	await _contact(rematch, true)
	await _until(shown + 960)
	await _contact(rematch, false)
	_expect(_actions.is_empty(), "holding through the deadline requested an action")
	# Each tap during the guard asks for a short pause; the dimmed buttons light up after it.
	await _until(Time.get_ticks_msec() + screen.TAP_PAUSE_MSEC + 60)
	_expect(is_equal_approx(screen.rematch_button.self_modulate.a, 1.0), "Rematch still dimmed after the pause")
	await _tap(rematch)
	_expect(_actions == ["rematch"] and screen.rematch_button.disabled, "fresh tap must start exactly one rematch")
	screen.free()
	get_tree().paused = false


func _show_result() -> CanvasLayer:
	_actions.clear()
	var screen: CanvasLayer = RESULT.instantiate()
	add_child(screen)
	screen.problem_report_requested.connect(func() -> void: _actions.append("report"))
	screen.main_menu_requested.connect(func() -> void: _actions.append("menu"))
	screen.restart_requested.connect(func() -> void: _actions.append("new"))
	screen.rematch_requested.connect(func() -> void: _actions.append("rematch"))
	screen.show_defeat({"game_time": "17:04", "winner_id": 1, "victory_reason": "Town Center destroyed"})
	var logical := get_viewport().get_visible_rect().size
	screen._fit_panel_to_size(logical, Rect2(), 68.0 * logical.y / 375.0)
	return screen


func _center(button: Button) -> Vector2:
	return get_viewport().get_final_transform() * button.get_global_rect().get_center()


func _tap(point: Vector2) -> void:
	await _contact(point, true)
	await _contact(point, false)


func _contact(point: Vector2, down: bool) -> void:
	if down:
		_finger += 1
	var event := InputEventScreenTouch.new()
	event.index = _finger
	event.position = point
	event.pressed = down
	Input.parse_input_event(event)
	await get_tree().process_frame


func _until(deadline: int) -> void:
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
