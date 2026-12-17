extends Node
## Dispatch real contacts through viewport hit testing, including the emulated
## mouse events that drive Godot's buttons and ScrollContainers on phones.

var _failures: Array[String] = []
var _hud: CanvasLayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	await _check_phone(Vector2i(844, 390), SkirmishData.MatchMode.STANDARD, 80)
	await _check_phone(Vector2i(667, 375), SkirmishData.MatchMode.QUICK_CONTROL, 30)
	await _check_phone(Vector2i(844, 390), SkirmishData.MatchMode.STANDARD, 40)
	for failure: String in _failures:
		push_error("[FAIL] field_guide_touch: " + failure)
	if _failures.is_empty():
		print("[PASS] field_guide_touch: paused Guide and Settings, touch scroll, close and outside dismissal, Standard and Control race")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_phone(size: Vector2i, mode: int, limit: int) -> void:
	get_window().size = size
	get_window().content_scale_size = size
	_hud = load("res://scenes/ui/hud.tscn").instantiate()
	add_child(_hud)
	GameManager.selected_match_mode = mode
	GameManager.selected_population_limit = limit
	GameManager.initialize_game(1)
	ResourceManager.initialize_player(0, SkirmishData.STARTING_RESOURCES)
	GameManager.set_state(GameManager.GameState.PAUSED)
	# Next-match settings must not change either paused Guide.
	GameManager.selected_match_mode = 1 - mode
	GameManager.selected_population_limit = 120
	await _settle()
	var pause: Control = _hud.get("_pause_overlay")
	var open: Button = pause.find_child("FieldGuideButton", true, false)
	await _tap(open)
	var panel: Control = _hud.get("_hotkey_panel")
	var scroll: ScrollContainer = panel.find_children("*", "ScrollContainer", true, false)[0]
	_expect(panel.is_visible_in_tree(), "touch opens Guide")
	_check_text(panel, mode, limit)
	await _tap_at(scroll.get_global_rect().get_center())
	_expect(panel.visible, "inside tap keeps the Guide open")
	if not panel.visible:
		await _tap(open)
	var start := Vector2(386, 332) if size.x == 844 else Vector2(318, 308)
	var end := Vector2(379, 225) if size.x == 844 else Vector2(321, 150)
	_expect(scroll.get_global_rect().has_point(start), "swipe starts on text")
	await _swipe(start, end)
	print("GUIDE ", size, " ", SkirmishData.get_mode_name(mode), " cap=", limit, " visible=", panel.visible, " scroll=", scroll.scroll_vertical)
	_expect(panel.visible and scroll.scroll_vertical > 40, "text swipe scrolls Guide without dismissal")
	if panel.visible:
		# Interrupt momentum and drag the scrollbar from its top position.
		await _tap_at(scroll.get_global_rect().get_center())
		scroll.scroll_vertical = 0
		await _settle()
		var bar := scroll.get_v_scroll_bar().get_global_rect()
		var handle := Vector2(bar.get_center().x, bar.position.y + 10)
		await _swipe(handle, handle + Vector2(0, 75))
		_expect(panel.visible and scroll.scroll_vertical > 50, "scrollbar drag keeps Guide open")
		await _tap(panel.find_child("CloseFieldGuide", true, false))
		_expect(not panel.visible and pause.visible and get_tree().paused, "close returns to pause")
	await _tap(open)
	_expect(panel.visible, "Guide reopens")
	await _swipe(Vector2(24, 144), scroll.get_global_rect().get_center())
	_expect(not panel.visible and pause.visible and get_tree().paused, "outside drag only dismisses Guide")
	await _tap(pause.find_child("SettingsButton", true, false))
	var settings: Control = pause.get_node("SettingsPanel")
	await _tap(settings.find_child("GuideTab", true, false))
	_check_text(settings, mode, limit)
	var row: Control = settings.find_child("Guide_sacred", true, false)
	await _tap(row.get_node("LearnButton"))
	_expect(row.get_node("Explanation").visible, "tap expands Victory")
	scroll = settings.get("_scroll")
	var next: Button = row.get_parent().get_child(row.get_index() + 1).get_node("LearnButton")
	var center := next.get_global_rect().get_center()
	_expect(scroll.get_global_rect().has_point(center), "swipe starts on a clickable row")
	await _swipe(center, center - Vector2(0, 100))
	_expect(not next.button_pressed, "row swipe does not expand it")
	print("SETTINGS ", size, " scroll=", scroll.scroll_vertical)
	_expect(scroll.scroll_vertical > 40 and row.get_node("Explanation").visible, "swipe scrolls Settings Guide without toggling entries")
	await _tap(settings.find_child("SettingsDoneButton", true, false))
	_expect(not is_instance_valid(settings) and pause.visible and get_tree().paused, "Done returns to pause")
	GameManager.set_state(GameManager.GameState.MENU)
	_hud.free()
	await _settle()
	# Menu Settings must now show the selected rules, not the previous roster.
	var menu: Control = preload("res://scripts/ui/settings_panel.gd").open(self)
	await _settle()
	await _tap(menu.find_child("GuideTab", true, false))
	_check_text(menu, 1 - mode, 120)
	menu.free()
	await _settle()


func _check_text(panel: Control, mode: int, limit: int) -> void:
	var copy := ""
	for label: Label in panel.find_children("*", "Label", true, false):
		copy += label.text + "\n"
	var feudal := SkirmishData.get_age_up_cost(2, limit, mode)
	var castle := SkirmishData.get_age_up_cost(3, limit, mode)
	_expect("Feudal Age costs %d food" % feudal.food in copy, "Feudal price")
	_expect("Castle Age costs %d food and %d gold" % [castle.food, castle.gold] in copy, "Castle price")
	_expect("15 housing" in copy and "limit of %d per player" % limit in copy and "2 spaces" in copy, "housing and siege")
	if mode == SkirmishData.MatchMode.QUICK_CONTROL:
		_expect("Control race" in copy and "3:00" in copy and "12:00" not in copy, "banked Control race")
	else:
		_expect("12:00" in copy and "5:00" in copy and "drains" in copy, "Standard clock")
	for action: String in ["March", "Recruit +", "Army spot", "Send builder"]:
		_expect(action in copy, "missing " + action)


func _tap(button: Button) -> void:
	await _tap_at(button.get_global_rect().get_center())


func _tap_at(center: Vector2) -> void:
	await _contact(center, true)
	await _contact(center, false)


func _contact(point: Vector2, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = get_viewport().get_final_transform() * point
	touch.pressed = down
	Input.parse_input_event(touch)
	await _settle()


func _swipe(start: Vector2, end: Vector2) -> void:
	await _contact(start, true)
	var transform := get_viewport().get_final_transform()
	var last := transform * start
	for step: int in range(1, 7):
		var drag := InputEventScreenDrag.new()
		drag.position = transform * start.lerp(end, step / 6.0)
		drag.relative = drag.position - last
		drag.screen_relative = drag.relative
		last = drag.position
		Input.parse_input_event(drag)
		await get_tree().process_frame
	await _contact(end, false)


func _settle() -> void:
	for frame: int in 4:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
