extends SceneTree
## Real Site and HUD, simulated census and match time. Start with the paid
## mixed-army lesson complete; test_sacred_lesson covers the route to the ring.

var _manager: Node
var _site: Node2D
var _coach: RefCounted
var _hud: CanvasLayer
var _clock: Label
var _hint: Label
var _changes := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# AudioManager auto-connects every Site's capture signal, even in a
	# SubViewport. Keep the fixture from starting playback during teardown.
	root.get_node("AudioManager").set_all_enabled(false)
	_manager = root.get_node("GameManager")
	_manager.set_process(false)
	root.get_node("ResourceManager").initialize_player(0)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		var viewport := SubViewport.new()
		viewport.size = phone
		root.add_child(viewport)
		_site = load("res://scenes/map/sacred_site.tscn").instantiate()
		viewport.add_child(_site)
		_site.set_process(false)
		_coach = load("res://scripts/main/match_learning.gd").new()
		_coach.paid_army = 2
		_coach._counter_demonstrated = true
		_coach.start()
		_hud = load("res://scenes/ui/hud.tscn").instantiate()
		viewport.add_child(_hud)
		_hud.set_match_learning_active(true)
		_clock = _hud.get("_sacred_site_label")
		_hint = _hud.get("_progression_hint_label")
		_hud.sacred_lesson_changed.connect(func() -> void: _changes += 1)
		await _check_capture()
		_check_interruptions()
		_coach.stop()
		_coach = null
		_clock = null
		_hint = null
		_hud = null
		_site = null
		# Finish deferred layout and button setup before freeing the subtree.
		await process_frame
		viewport.queue_free()
		await process_frame
	_manager = null
	for failure: String in _failures:
		push_error("[FAIL] quiet_sacred: " + failure)
	if _failures.is_empty():
		print("[PASS] quiet_sacred: early income, ten-second lesson, interruptions and both scoring modes")
	quit(0 if _failures.is_empty() else 1)


func _check_capture() -> void:
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)
	_site._handle_neutral(1, 0, 0.0)
	_site._handle_capturing(1, 0, 15.0)
	_refresh(177.0)
	_expect(_clock.text == "Your claim 50%\nScoring in 9:03" and "Stay in the ring" in _hint.text, "claim is not income")
	_site._handle_capturing(1, 0, 15.0)
	_refresh(178.25)
	await process_frame
	await process_frame
	_expect(_clock.text == "You earn gold\nScoring in 9:02", "income and rounded pre-scoring countdown")
	var button: Button = _hud.get("_sacred_site_button")
	_expect("Scoring in 9:02" in button.accessibility_name and "Scoring in 9:02" in button.tooltip_text, "spoken and inspected clock agree")
	for line: String in _clock.text.split("\n"):
		_expect(_clock.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, _clock.get_theme_font_size("font_size")).x <= _clock.size.x + 0.1, "clock fits " + line)
	var success := _hint.text
	_expect(_hint.is_visible_in_tree() and _hint.get_line_count() <= 2 and _hud.get("_guidance_dismiss_button").is_visible_in_tree(), "success fits alongside Skip")
	for cue: String in ["captured", "gold now", "12:00", "fighter", "5:00", "win"]:
		_expect(cue in success, "missing capture cue " + cue)
	var before := _changes
	_refresh(188.0)
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	_expect(not _hint.is_visible_in_tree(), "Pause hides the card")
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	_refresh(188.0)
	_expect(_hint.is_visible_in_tree() and _hint.text == success and _changes == before, "resume and clock ticks preserve the same notice")
	_refresh(188.25)
	_expect(not _hint.is_visible_in_tree() and _coach.active and _clock.is_visible_in_tree(), "ten seconds retires only the card")
	_refresh(420.0)
	_expect(not _hint.is_visible_in_tree() and "Scoring in 5:00" in _clock.text, "the clock stays live through the quiet wait")


func _check_interruptions() -> void:
	_coach.worker_losses = 1
	_refresh(421.0)
	_expect("Recover" in _hint.text, "recovery takes priority")
	_coach.worker_replacements = 1
	_refresh(422.0)
	_expect(_hint.text.is_empty(), "recovery does not replay old success")
	_site._handle_captured(0, 1, 1.0)
	_refresh(423.0)
	_expect("Losing" in _hint.text and "gold" not in _clock.text, "losing control interrupts the wait")
	_site._handle_captured(1, 1, 1.0)
	_refresh(424.0)
	_expect("Drive enemies out" in _hint.text, "contest is actionable")
	_site._handle_contested(1, 0, 1.0)
	_site._handle_capturing(1, 0, 2.0)
	_refresh(427.0)
	_expect("captured" in _hint.text, "fresh local capture receives feedback")
	_refresh(719.5)
	_expect(_hint.text.is_empty() and "Scoring in 0:01" in _clock.text, "never round down to zero")
	_manager.game_time = 720.0
	_site._handle_captured(1, 0, 2.0, 1)
	_refresh(722.0)
	_expect("Keep a fighter" in _hint.text and "You win in 4:58" in _clock.text, "guarded scoring restores the lesson")
	var before := _changes
	_site._handle_captured(0, 0, 0.5)
	_refresh(722.5)
	_expect(_changes == before + 1 and "draining" in _hint.text and "drain" in _clock.text, "drain requests immediate lesson refresh")
	_site._handle_captured(1, 0, 0.5, 1)
	_refresh(723.0)
	_expect(_changes == before + 2 and "draining" not in _hint.text and "You win" in _clock.text, "guard return clears drain immediately")
	_site.configure_match_mode(SkirmishData.MatchMode.QUICK_CONTROL)
	_site._handle_captured(0, 0, 1.0)
	_refresh(724.0)
	_expect("bank" in _hint.text and "0:01 banked" in _clock.text and "Scoring in" not in _clock.text, "Control scores immediately without a guard")
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)
	_site.owning_player = 1
	_refresh(100.0)
	_refresh(120.0)
	_expect("Rival earns gold" in _clock.text and "contest" in _hint.text, "rival control never quiets the response")


func _refresh(elapsed: float) -> void:
	_manager.game_time = elapsed
	_hud.update_sacred_site_status(_site.get_status())
	var guidance: Dictionary = _coach.observe_state([], [], [], _site, elapsed)
	_hud.set_primary_action(guidance.text, guidance.focus, guidance.unit_type, guidance.building_type, false)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(str(_hud.get_viewport().size) + " " + message)
