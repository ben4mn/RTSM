extends Node
## A late recruit tap must not leave the match, even after the fade. Statistics and
## Report a bug may sit lower: they keep the result, and the ending already
## holds the card back for seconds after the last blow.
## Run via tools/run_focused_tests.py --only test_result_action_safety.

const RESULT := preload("res://scenes/ui/game_over_screen.tscn")
const COMMAND_STRIP_HEIGHT := 72.0
const STATS := {
	"game_time": "09:41", "victory_reason": "Sacred Site held for 6:00",
	"player_age": 2, "player_feudal_seconds": 134.0, "ai_age": 3, "ai_castle_seconds": 360.0,
	"ai_sacred_control_seconds": 360, "learning": {"objective_contests": 12},
}
var _failures: Array[String] = []
var _actions: Array[String] = []
var _finger := 900


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Input.emulate_mouse_from_touch = true
	AudioManager.set_all_enabled(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for preference: float in [1.0, 1.15]:
			get_window().size = phone
			get_window().content_scale_size = Vector2i(844, 390)
			get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(844, 390), preference)
			await _settle()
			for web: bool in [false, true]:
				for notch: bool in [false, true]:
					await _check_phone(phone, preference, web, notch)
	for failure: String in _failures:
		push_error("[FAIL] result_action_safety: " + failure)
	if _failures.is_empty():
		print("[PASS] result_action_safety: 16 phone layouts, late command taps, full debrief and one-tap Rematch")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_phone(phone: Vector2i, preference: float, web: bool, notch: bool) -> void:
	var profile := "%s scale %.2f web %s notch %s: " % [phone, preference, web, notch]
	var logical := get_viewport().get_visible_rect().size
	var ratio := logical / Vector2(phone)
	var inset := Vector2(44, 18) * ratio if notch else Vector2.ZERO
	var safe := Rect2(Vector2(inset.x, 0), logical - Vector2(2 * inset.x, inset.y))
	var clearance := 68.0 * ratio.y if web else 0.0
	var screen: CanvasLayer = RESULT.instantiate()
	add_child(screen)
	_actions.clear()
	screen.restart_requested.connect(func() -> void: _actions.append("new"))
	screen.main_menu_requested.connect(func() -> void: _actions.append("menu"))
	screen.rematch_requested.connect(func() -> void: _actions.append("rematch"))
	screen.show_defeat(STATS)
	# Reserve both supported lines, independent of platform font wrapping.
	var lesson: Label = screen._debrief_label
	screen.story_label.text = "Enemy Outriders killed 14 of your Longbows."
	lesson.text = "Next time: Keep soldiers in the ring.\nThat runs their clock down."
	screen._fit_panel_to_size(logical, safe, clearance)
	await _settle()
	var panel: Rect2 = screen.panel.get_global_rect()
	_expect(safe.grow(0.5).encloses(panel), profile + "panel outside safe area " + str(panel))
	_expect(panel.position.y >= clearance - 0.5 or panel.end.x <= logical.x - 290.0, profile + "browser overlap")
	_expect(lesson.visible and lesson.get_line_count() == 2 and lesson.get_visible_line_count() == 2, profile + "clipped or missing long debrief")
	_expect(panel.encloses(lesson.get_global_rect()), profile + "debrief outside panel")
	var bottom := safe.end.y - COMMAND_STRIP_HEIGHT * ratio.y
	var actions: Array[Button] = [screen.main_menu_button, screen.rematch_button]
	for button: Button in actions:
		var rect := button.get_global_rect()
		_expect(rect.end.y <= bottom, profile + button.text + " reaches command strip " + str(rect))
		_expect(button.is_visible_in_tree() and rect.size.y >= 48 and rect.size.x >= 48, profile + button.text + " touch size")
		_expect(not rect.intersects(lesson.get_global_rect()) and panel.encloses(rect), profile + button.text + " overlaps debrief or escapes panel")
	var row: Control = screen.rematch_button.get_parent()
	print("[RESULT] ", profile, "row ", row.get_global_rect(), " strip begins ", bottom, " panel ", panel, " lines ", lesson.get_line_count())
	while Time.get_ticks_msec() <= screen._accept_actions_at_msec:
		await get_tree().process_frame
	# A tap of the match on 667x375, then late taps across the whole former row.
	await _tap(Vector2(279, 343))
	for button: Button in actions:
		var center: Vector2 = get_viewport().get_final_transform() * button.get_global_rect().get_center()
		await _tap(Vector2(center.x, phone.y - inset.y / ratio.y - 34.0))
	_expect(_actions.is_empty() and screen.visible and get_tree().paused, profile + "late tap activated " + str(_actions))
	screen._show_details(false)
	screen._fit_panel_to_size(logical, safe, clearance)
	await _settle()
	await _tap(get_viewport().get_final_transform() * screen.rematch_button.get_global_rect().get_center())
	_expect(_actions == ["rematch"], profile + "one deliberate tap should request one rematch")
	screen.rematch_unavailable()
	screen._fit_panel_to_size(logical, safe, clearance)
	await _settle()
	var fallback: Rect2 = screen.panel.get_global_rect()
	_expect(safe.grow(0.5).encloses(fallback), profile + "fallback panel outside safe area " + str(fallback))
	_expect(fallback.position.y >= clearance - 0.5 or fallback.end.x <= logical.x - 290.0, profile + "fallback browser overlap")
	_expect(row.get_global_rect().end.y <= bottom and not screen.rematch_button.visible, profile + "fallback actions reach command strip")
	screen.free()
	get_tree().paused = false


func _tap(point: Vector2) -> void:
	_finger += 1
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = _finger
		event.position = point
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame


func _settle() -> void:
	for frame: int in 3:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
