extends Node
## Exercise actual public Site state transitions, then stress the same HUD
## with long labels, large resource counters and simulated phone cutouts.

const SITE := preload("res://scenes/map/sacred_site.tscn")
const HUD := preload("res://scenes/ui/hud.tscn")
const RULES := preload("res://scripts/map/sacred_site.gd")
var _failures: Array[String] = []
var _hud: CanvasLayer
var _site: Node
var _label: Label
var _button: Button
var _focus_count := 0
var _samples: Array[Dictionary] = []
var _sample_times: Array[float] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	ResourceManager.initialize_player(0)
	_site = SITE.instantiate()
	add_child(_site)
	_site.set_process(false)
	_hud = HUD.instantiate()
	add_child(_hud)
	_label = _hud.get("_sacred_site_label")
	_button = _hud.get("_sacred_site_button")
	_hud.sacred_site_pressed.connect(func() -> void: _focus_count += 1)
	await _frames(4)
	_check_clocks()
	await _frames(4)
	await _tap(_button)
	_expect(_focus_count == 1, "one Sacred tap, one camera request")
	_hud.show_sacred_site_selection(_site.get_status())
	await _frames(4)
	await _tap(_hud.get("_selection_info_button"))
	var body: Label = _hud.get("_info_body")
	_expect(body.is_visible_in_tree() and body.text.contains("0:11") and body.text.contains("3:00") and "paus" in body.text.to_lower(), "Control info explains live bank and pause")
	GameManager.game_time = 237.0
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)
	_publish()
	_expect(body.text.contains("8:03") and body.text.contains("12:00") and "fighter" in body.text.to_lower(), "open inspector follows the objective")
	_hud.free()
	_site.free()
	for size: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for scale: float in [1.0, 1.15]:
			await _check_layout(size, scale)
	for failure: String in _failures:
		push_error("[FAIL] sacred_clock_hud: " + failure)
	if _failures.is_empty():
		print("[PASS] sacred_clock_hud: live Standard and Control phases, touch locator, inspector, contrast, bounds and notches")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_clocks() -> void:
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)
	GameManager.game_time = 237.25
	_site.owning_player = 0
	_site.state = RULES.SiteState.CAPTURING
	_site.capture_progress = 0.423
	_publish()
	_expect("42%" in _label.text and "8:03" in _label.text, "capture progress and rounded opening time")
	_site._handle_capturing(0, 0, 3.0)
	_publish()
	_expect("32%" in _label.text and "left" in _label.text and "8:03" in _label.text, "falling capture is distinct from a clock drain")
	_site._handle_capturing(1, 0, 3.0)
	_publish()
	_expect("42%" in _label.text and "left" not in _label.text, "renewed capture stops the decay cue")
	_site._handle_capturing(1, 0, 30.0)
	_publish()
	_expect("8:03" in _label.text and "5:00" not in _label.text, "early capture is not a victory countdown")
	_site._handle_captured(1, 1, 0.1, 1)
	_publish()
	_expect("contest" in _label.text.to_lower() and "8:03" in _label.text and "5:00" not in _label.text, "03:57 contested opening")
	_site.state = RULES.SiteState.CAPTURED
	_site.owning_player = 1
	_site._handle_captured(1, 0, 0.5, 0)
	_publish()
	_expect("8:03" in _label.text and "5:00" not in _label.text, "pre-wake takeover")
	GameManager.game_time = SkirmishData.SACRED_VICTORY_WAKE_SECONDS
	_site._handle_captured(0, 1, 0.0, 0)
	_publish()
	_expect("guard" in _label.text.to_lower() and "drain" not in _label.text.to_lower(), "no guard, no progress to drain")
	GameManager.game_time += 240.25
	_site._handle_captured(0, 1, 240.25, 1)
	_publish()
	_expect("1:00" in _label.text and "win" in _label.text.to_lower(), "real winner and round-up at 59.75s")
	GameManager.game_time += 59.5
	_site._handle_captured(0, 1, 59.5, 1)
	_publish()
	_expect("0:01" in _label.text, "never announce zero early")
	GameManager.game_time += 1.0
	_site._handle_captured(0, 1, 1.0, 0)
	_publish()
	_expect("drain" in _label.text.to_lower() and "win" not in _label.text.to_lower(), "unguarded progress is draining")
	_site._handle_captured(1, 1, 0.1, 0)
	_site._handle_contested(1, 1, 1.0)
	_publish()
	_expect("drain" in _label.text.to_lower() and "contest" in _label.text.to_lower(), "contested drain")
	_site._handle_contested(1, 1, 400.0)
	_publish()
	_expect("drain" not in _label.text.to_lower() and "win" not in _label.text.to_lower(), "empty contested hold")
	GameManager.game_time = 387.0
	_site.configure_match_mode(SkirmishData.MatchMode.QUICK_CONTROL)
	_site.state = RULES.SiteState.CAPTURED
	_site.owning_player = 0
	_site._handle_captured(0, 0, 11.75, 0)
	_publish()
	_expect("2:49" in _label.text and "win" in _label.text.to_lower(), "unguarded Control ownership still scores")
	_site._handle_captured(1, 1, 0.1, 0)
	_site._handle_contested(1, 1, 3.0)
	_publish()
	_expect("0:11" in _label.text and "bank" in _label.text.to_lower() and "drain" not in _label.text.to_lower(), "Control preserves only earned seconds")


func _publish() -> void:
	var status: Dictionary = _site.get_status()
	_samples.append(status)
	_sample_times.append(GameManager.game_time)
	_hud.update_sacred_site_status(status)
	var owner := "You" if int(status.owner) == 0 else "Rival"
	_expect(owner in _label.text, "owner visible for " + status.phase)
	_expect(_button.accessibility_name.contains(_label.text.get_slice("\n", 0)), "spoken state follows " + status.phase)
	print("SACRED_CLOCK ", status.phase, " ", _label.text.replace("\n", " / "))


func _check_layout(phone: Vector2i, scale: float) -> void:
	var viewport := SubViewport.new()
	var logical := Vector2(Vector2i(Vector2(phone) / scale))
	viewport.size = Vector2i(logical)
	var capture := OS.get_environment("PK_SACRED_CLOCK_CAPTURES")
	if not capture.is_empty() and DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(capture)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var hud: CanvasLayer = HUD.instantiate()
	viewport.add_child(hud)
	await _frames(3)
	hud._update_resource_display({"food": 99999, "wood": 99999, "gold": 99999})
	hud.update_population(120, 120)
	var chip: Control = hud.get("_sacred_site_panel")
	var label: Label = hud.get("_sacred_site_label")
	var button: Button = hud.get("_sacred_site_button")
	var top: Control = hud.get("top_bar")
	var pause: Button = hud.get("_pause_button")
	var style := chip.get_theme_stylebox("panel") as StyleBoxFlat
	var inset := Vector2(44, 18) / scale
	var safe := Rect2(Vector2(inset.x, 0), logical - Vector2(2 * inset.x, inset.y))
	for index: int in _samples.size():
		var status: Dictionary = _samples[index]
		GameManager.game_time = _sample_times[index]
		hud.update_sacred_site_status(status)
		await _frames(1)
		hud.apply_mobile_layout(logical, safe)
		await _frames(2)
		if not capture.is_empty() and viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS and scale > 1.0:
			await RenderingServer.frame_post_draw
			var path := capture.path_join("%d-%02d-%s.png" % [phone.x, index, status.phase])
			viewport.get_texture().get_image().save_png(path)
		var tag := "%s × %.2f %s" % [phone, scale, status.phase]
		var rect := chip.get_global_rect()
		_expect(safe.encloses(rect) and button.size.y >= 48 and button.size.x >= 48 and chip.is_visible_in_tree(), tag + " safe target")
		_expect(not top.get_global_rect().intersects(rect) and not pause.get_global_rect().intersects(rect), tag + " clear of resources and Pause " + str([top.get_global_rect(), rect, pause.get_global_rect()]))
		var font := label.get_theme_font("font")
		var size := label.get_theme_font_size("font_size")
		for line: String in label.text.split("\n"):
			_expect(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= label.size.x + 0.1, tag + " readable line " + line)
		_expect(rect.encloses(label.get_global_rect()) and label.get_minimum_size().y <= label.size.y + 0.1, tag + " label visible " + str(label.get_global_rect()))
		var foreground := label.get_theme_color("font_color").srgb_to_linear().get_luminance()
		var background := style.bg_color.srgb_to_linear().get_luminance()
		_expect((foreground + 0.05) / (background + 0.05) >= 4.5, tag + " small-text contrast")
	print("SACRED_FIT ", phone, " ", scale, " ", [top.get_global_rect(), chip.get_global_rect(), pause.get_global_rect()])
	viewport.free()


func _tap(button: Button) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 14
		event.position = get_viewport().get_final_transform() * button.get_global_rect().get_center()
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(3)


func _frames(count: int) -> void:
	for index: int in count:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
