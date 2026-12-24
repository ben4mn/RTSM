extends Node
## Real Godot GUI contacts, with controlled hit times and public objective states.
## No live units, visibility data, browser, or device timing implied.

class FixtureHUD extends CanvasLayer:
	var _progression_hint_panel: Control
	var _strategy_overview: Control
	var safe_width := 844.0
	func get_hold_safe_rect() -> Rect2:
		return Rect2(0, 64, safe_width, 300)
	func _refresh_dismissal_shield() -> void:
		pass
	func set_battlefield_alerts_active(_active: bool) -> void:
		pass
	func close_secondary_surface() -> void:
		pass

class FixtureMap extends Node2D:
	var sacred_site: Node2D

const WEST := Vector2(100, 180)
const EAST := Vector2(500, 180)
const NORTH := Vector2(290, 490)
var _hud := FixtureHUD.new()
var _feedback: Control
var _views: Array[Vector2] = []
var _failures: Array[String] = []
var _checks := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	GameManager.set_state(GameManager.GameState.PLAYING)
	var map := FixtureMap.new()
	add_child(map)
	add_child(_hud)
	_feedback = load("res://scripts/ui/battlefield_feedback.gd").new()
	_feedback.theme = KingdomTheme.create_theme()
	_hud.add_child(_feedback)
	_feedback.setup(_hud, map, func(point: Vector2) -> void: _views.append(point))
	_check_site()
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		get_window().size = phone
		get_window().content_scale_size = phone
		_hud.safe_width = float(phone.x)
		await _frames()
		await _check_cards()
		await _check_touch()
	for failure: String in _failures:
		push_error("[FAIL] front_alert_contacts: " + failure)
	if _failures.is_empty():
		print("[PASS] front_alert_contacts: %d checks on objective labels, raid/battle widths and live GUI releases" % _checks)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_site() -> void:
	_expect(_feedback.has_method("_site_caption"), "fog badge needs public clock state")
	if not _feedback.has_method("_site_caption"):
		return
	var status := {"owner": 1, "phase": "contested", "wake_remaining": 278.37, "draining": false, "clock_ticking": false, "match_mode": SkirmishData.MatchMode.STANDARD}
	_expect("4:39" in _feedback._site_caption(status), "pre-wake fight shows time until opening, rounded up")
	status.phase = "neutral"
	_expect("capture for gold" in _feedback._site_caption(status), "pre-wake capture already pays")
	status.phase = "contested"
	status.wake_remaining = 0.0
	_expect("fading" not in _feedback._site_caption(status), "empty Standard clock cannot fade")
	status.draining = true
	_expect("fading" in _feedback._site_caption(status), "actual time loss reported")
	status.draining = false
	status.match_mode = SkirmishData.MatchMode.QUICK_CONTROL
	status.total = 180.0
	status.remaining = 180.0
	_expect("contested" in _feedback._site_caption(status), "no clock to pause before the first capture")
	status.remaining = 169.59
	for phase: String in ["contested", "neutralizing"]:
		status.phase = phase
		var caption: String = _feedback._site_caption(status)
		_expect("paused" in caption and "fading" not in caption, "Quick Control keeps bank in " + phase)
	status.phase = "capturing"
	status.capture_progress = 0.545
	_expect("54%" in _feedback._site_caption(status), "a fight for control shows public capture progress")
	status.phase = "holding"
	_expect("win" not in _feedback._site_caption(status), "capture transition never claims a running clock")
	status.clock_ticking = true
	_expect("contest" in _feedback._site_caption(status), "a ticking rival clock invites counterplay")
	status.owner = 0
	_expect("defend" in _feedback._site_caption(status), "a ticking player clock invites defense")
	status.clock_ticking = false
	status.phase = "unguarded"
	status.match_mode = SkirmishData.MatchMode.STANDARD
	_expect("fighter" in _feedback._site_caption(status), "guard requirement survives an empty clock")
	var safe := Rect2(44, 64, 579, 225)
	for center: Vector2 in [safe.position + Vector2.ONE, safe.get_center(), safe.end - Vector2.ONE]:
		var rect: Rect2 = _feedback._site_caption_rect(center, safe, Vector2(196, 25))
		_expect(safe.encloses(rect) and absf(rect.get_center().y - center.y) > 23.0, "caption clears edges and flag at " + str(center))


func _check_cards() -> void:
	_reset()
	_feedback.report_loss("Resource Camp", WEST)
	_feedback.report_attack("Town Center", EAST)
	await _frames()
	var first: Button = _feedback._buttons[0]
	var second: Button = _feedback._buttons[1]
	_expect("1 lost" in first.text and "Under" in first.text and "view" in first.text, "a single loss retains danger and view cue: " + first.text)
	_expect("Town Center" in second.text and "view" in second.text, "ordinary raid identifies building and action")
	var background: Color = first.get_theme_stylebox("normal").bg_color
	var foreground: Color = first.get_theme_color("font_color")
	var contrast: float = (foreground.srgb_to_linear().get_luminance() + 0.05) / (background.srgb_to_linear().get_luminance() + 0.05)
	_expect(contrast >= 4.5, "normal attack text contrast %.2f" % contrast)
	_feedback.report_loss("Resource Camp", WEST)
	_feedback.fronts[0].last_hit = GameManager.game_time - 8.0
	await _frames()
	_expect("2 lost" in first.text and "8s ago" in first.text, "loss count and recency survive together: " + first.text)
	_feedback.report_attack("Resource Camp", WEST)
	_expect("2 lost" in first.text and "Under" in first.text, "fresh hit restores danger without erasing losses")
	_feedback.offer_response("bell", "Bell", null, func() -> void: pass)
	var bell: Button = _feedback.get_node("Response_bell")
	var full_width: float = _hud.safe_width
	for width: float in [full_width, 460.0, 410.0, 352.0]:
		_hud.safe_width = width
		_feedback.fronts[0].last_hit = GameManager.game_time - 9.0
		await _frames()
		_feedback.report_attack("Resource Camp", WEST)
		_expect(("now" in first.text or "Under" in first.text) and "2 lost" in first.text and "ago" not in first.text, "current hit takes priority over a previous loss: " + first.text)
		for age: float in [0.0, 19.0]:
			_feedback.fronts[0].last_hit = GameManager.game_time - age
			await _frames()
			_expect("2 lost" in first.text and (("now" in first.text or "Under" in first.text) if age < 3.0 else "19s" in first.text), "tight card retains danger or recency and losses: " + first.text)
			for card: Button in [first, second]:
				var text_size: Vector2 = card.get_theme_font("font").get_multiline_string_size(card.text, HORIZONTAL_ALIGNMENT_LEFT, -1, card.get_theme_font_size("font_size"))
				var required: Vector2 = text_size + card.get_theme_stylebox("normal").get_minimum_size()
				_expect(card.size.x >= 48 and card.size.y >= 48 and required.x <= card.size.x + 0.5 and required.y <= card.size.y + 0.5, "legible 48px card: " + card.text)
				_expect(card.get_global_rect().end.x + 3.5 <= bell.get_global_rect().position.x, "card stays clear of bell: " + card.text)
	_hud.safe_width = full_width
	_feedback.withdraw_response("bell")


func _check_touch() -> void:
	_reset()
	_feedback.report_attack("Town Center", WEST)
	_feedback.fronts[0].last_hit -= 5.0
	_feedback.report_attack("Villager", EAST)
	await _frames()
	var first: Button = _feedback._buttons[0]
	var second: Button = _feedback._buttons[1]
	var point := second.get_global_rect().get_center()
	await _contact(point, true)
	_expect(second.is_pressed() and _views.is_empty(), "second front held until release")
	_feedback.report_attack("House", NORTH)
	await _contact(point, false)
	_expect(_views == [EAST], "third attack keeps the held front: " + str(_views))
	# North replaces West in row one. East stays in row two, including for
	# a fresh tap after replacement and a press held across a moving target.
	_expect(second.get_global_rect().get_center() == point and "RAID 2 · Villager" in second.accessibility_name, "third attack leaves East in row two")
	_views.clear()
	await _contact(point, true)
	_feedback.report_attack("Trader", EAST + Vector2(60, 0))
	await _contact(point, false)
	_expect(_views == [EAST], "moving target retains pressed location")
	_views.clear()
	await _contact(point, true)
	_feedback.fronts[0].last_hit -= 21.0
	await _frames()
	await _contact(point, false)
	_expect(_views.is_empty(), "expired front never redirects to its replacement")
	_expect(not second.visible and first.visible and "RAID 1 · House" in first.accessibility_name, "North still occupies row one")
	point = first.get_global_rect().get_center()
	_views.clear()
	await _contact(point, true)
	await _contact(point, false, true)
	_expect(_views.is_empty(), "canceled contact cannot jump camera")
	_views.clear()
	await _contact(point, true)
	var drag := InputEventScreenDrag.new()
	drag.position = get_viewport().get_final_transform() * (point + Vector2(300, 0))
	drag.relative = Vector2(300, 0)
	Input.parse_input_event(drag)
	await _frames()
	await _contact(point + Vector2(300, 0), false)
	_expect(_views.is_empty(), "dragging off cancels navigation")
	_views.clear()
	await _contact(point, true)
	await _contact(point, false)
	_expect(_views == [NORTH], "next release goes to current front exactly once")


func _reset() -> void:
	_views.clear()
	_feedback.fronts.clear()
	_feedback._refresh()


func _contact(point: Vector2, down: bool, canceled: bool = false) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = get_viewport().get_final_transform() * point
	touch.pressed = down
	touch.canceled = canceled
	Input.parse_input_event(touch)
	await _frames()


func _frames() -> void:
	for i: int in 3:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(message)
