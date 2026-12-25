extends SceneTree
## Synthetic match receipts. Run with tools/run_focused_tests.py --only test_battle_result.
## Optional PNGs: run this script with a renderer and AOEM_CAPTURE_UX_DIR set
## in a private test project. No saves, settings or actual matches are needed.

const DEFEAT := {
	"winner_id": 1, "is_victory": false, "game_time": "05:26", "victory_reason": "Town Center destroyed",
	"match_mode": SkirmishData.MatchMode.STANDARD, "player_civilization": 2, "opponent_civilization": 1,
	"player_age": 2, "player_feudal_seconds": 233, "ai_age": 3, "ai_castle_seconds": 360,
	"army_trained": 36, "ai_army_trained": 53, "units_lost": 37, "ai_units_lost": 15,
	"buildings_lost": 1, "ai_buildings_lost": 0, "resources_gathered": 3952, "ai_resources_gathered": 8459,
	"sacred_control_seconds": 0, "ai_sacred_control_seconds": 0, "battle": {"losses_by_matchup": [[1, 2, 13]]},
}
const VICTORY := {
	"winner_id": 0, "is_victory": true, "game_time": "17:44", "victory_reason": "Sacred Site held for 5:00",
	"match_mode": SkirmishData.MatchMode.STANDARD, "player_civilization": 0, "opponent_civilization": 2,
	"player_age": 3, "player_castle_seconds": 530, "ai_age": 3, "ai_castle_seconds": 620,
	"army_trained": 21, "ai_army_trained": 29, "units_lost": 6, "ai_units_lost": 18,
	"buildings_lost": 0, "ai_buildings_lost": 0, "resources_gathered": 9060, "ai_resources_gathered": 12980,
	"sacred_control_seconds": 322, "ai_sacred_control_seconds": 0, "battle": {"losses_by_matchup": [[3, 1, 4]]},
}
var _failures: Array[String] = []
var _case: String
var _screen: CanvasLayer


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var manager: Node = root.get_node("GameManager")
	manager.reduced_motion = true
	manager.selected_match_mode = SkirmishData.MatchMode.QUICK_CONTROL
	_screen = load("res://scenes/ui/game_over_screen.tscn").instantiate()
	root.add_child(_screen)
	_screen.rematch_requested.connect(func() -> void: pass)
	await _profile("early-defeat", Vector2i(667, 375), 1.0, false, true, DEFEAT.merged({"game_time": "04:26"}, true))
	_expect(not _cell(4, 0).visible and "Clock opens at %d:%02d" % [int(SkirmishData.SACRED_VICTORY_WAKE_SECONDS) / 60, int(SkirmishData.SACRED_VICTORY_WAKE_SECONDS) % 60] in _cell(4, 2).text, "early Standard result showed a score")
	_expect("Archers killed 13" in _screen.story_label.text and "Riders" in _screen._debrief_label.text, "missing observed counter")
	_check_pair(0, 36, 53)
	_check_pair(1, 37, 15)
	_check_pair(2, 1, 0)
	await _profile("sacred-victory", Vector2i(844, 390), 1.0, false, true, VICTORY)
	_expect(_cell(4, 0).text == "05:22" and _cell(4, 2).text == "00:00", "earned time was capped or lost its units")
	_expect(_screen.summary_diagnostics.sacred_control_seconds == 322, "changed raw telemetry")
	_check_pair(2, 0, 0)
	_check_pair(3, 9060, 12980)
	_check_pair(4, 322, 0)
	var race := DEFEAT.merged({"match_mode": SkirmishData.MatchMode.QUICK_CONTROL,
		"victory_reason": "Sacred control banked for 3:00", "sacred_control_seconds": 75,
		"ai_sacred_control_seconds": 180, "battle": {}, "learning": {"objective_contests": 2}}, true)
	await _profile("control-race", Vector2i(667, 375), 1.15, true, true, race)
	_expect(_cell(4, 0).text == "01:15" and _cell(4, 2).text == "03:00", "banked time lost")
	_check_pair(4, 75, 180)
	await _profile("large-text", Vector2i(844, 390), 1.15, true, true, VICTORY)
	await _profile("large-phone", Vector2i(932, 430), 1.075, true, false, DEFEAT)
	for change: Dictionary in [{"game_time": "12:00"}, {"game_time": ""}, {"game_time": "09:64"},
			{"match_mode": SkirmishData.MatchMode.QUICK_CONTROL}, {"match_mode": -1}]:
		_screen.show_defeat(DEFEAT.merged(change, true))
		_expect(_cell(4, 0).text == "00:00" and _cell(4, 2).text == "00:00", "false closed clock for " + str(change))
	_screen.show_defeat({"game_time": "09:26"})
	_expect(_cell(4, 0).text == "—" and _cell(4, 2).text == "—", "missing metrics treated as zero")
	root.get_node("NetworkSession").online = true
	await _profile("online", Vector2i(844, 390), 1.15, true, true, DEFEAT)
	_expect(not _screen.score_bar.visible and not _screen.rematch_button.visible and not _screen._stats_header.get_node("Right").visible, "online comparison or rematch")
	_expect(_screen.stats_container.get_child_count() == 4 and "Rival" not in _screen.time_label.text, "online control or age comparison")
	for row: HBoxContainer in _screen.stats_container.get_children():
		_expect(not row.get_child(2).visible and row.find_child("Track", true, false) == null, "online rival value or relative bar")
	root.get_node("NetworkSession").online = false
	_screen.free()
	# Over the picture of a clip the card is narrow and leaves most of it free.
	for clip: String in ["victory_blue", "victory_red", "victory_green", "defeat"]:
		_screen = load("res://scenes/ui/game_over_screen.tscn").instantiate()
		_screen.picture = load("res://assets/ui/cinema/%s.webp" % clip)
		root.add_child(_screen)
		_screen.rematch_requested.connect(func() -> void: pass)
		_screen.harder_rival = "the Mason, Sunstride Clans"
		var stats: Dictionary = (VICTORY.merged({"difficulty": 1, "facts": {"best_unit": {"name": "Archer Wilhelmina", "kills": 12}}}) if clip != "defeat" else DEFEAT)
		for web: bool in [true, false]:
			await _profile(clip + "-duo", Vector2i(867, 669), 1.0, false, web, stats)
			await _profile(clip + "-phone", Vector2i(874, 402), 1.0, true, web, stats)
			await _profile(clip + "-large-text", Vector2i(844, 390), 1.15, true, web, stats)
		# The longest words both cards can have.
		var long: Dictionary = VICTORY.merged({"difficulty": 1, "units_killed": 118, "units_lost": 104, "record": {"is_new": true, "previous": 0.0, "best": 1064.0},
			"facts": {"best_unit": {"name": "Thierry, Warrior", "kills": 112}, "best_fight": {"at": 754, "down": 34, "lost": 12, "lead_before": 1, "lead_after": 9}}}, true) if clip != "defeat" else DEFEAT.merged({
			"victory_reason": "Surrender", "battle": {}, "learning": {"army_losses": 114, "army_replacements": 104, "worker_losses": 0, "paid_army": 9}}, true)
		for web: bool in [true, false]:
			await _profile(clip + "-long-duo", Vector2i(867, 669), 1.0, false, web, long)
			await _profile(clip + "-long-phone", Vector2i(874, 402), 1.0, true, web, long)
			await _profile(clip + "-long-large-text", Vector2i(844, 390), 1.15, true, web, long)
			for column: Control in _screen.facts.get_children():
				for label: Label in column.get_children():
					_expect(label.get_minimum_size().x <= label.size.x + 0.5, "cut off: " + label.text)
		_screen.free()
	paused = false
	for failure in _failures:
		push_error("[FAIL] battle_result: " + failure)
	if _failures.is_empty():
		print("[PASS] battle_result: earned time, closed clock, proportional totals, safe areas, web tools and private online result")
	quit(0 if _failures.is_empty() else 1)


func _profile(tag: String, phone: Vector2i, scale: float, notch: bool, web: bool, stats: Dictionary) -> void:
	_case = tag
	var manager: Node = root.get_node("GameManager")
	manager.ui_scale = scale
	root.size = phone
	root.content_scale_size = Vector2i(844, 390)
	await process_frame
	root.content_scale_factor = manager.display_scale_for_screen(Vector2(phone), Vector2(root.content_scale_size), scale)
	await process_frame
	var logical := root.get_visible_rect().size
	var ratio := logical / Vector2(phone)
	var inset := Vector2(44, 18) * ratio if notch else Vector2.ZERO
	var safe := Rect2(Vector2(inset.x, 0), logical - Vector2(inset.x * 2, inset.y))
	var clearance := 68.0 * ratio.y if web else 0.0
	if stats.is_victory:
		_screen.show_victory(stats)
	else:
		_screen.show_defeat(stats)
	for details: bool in [false, true]:
		_screen._show_details(details)
		_screen._fit_panel_to_size(logical, safe, clearance)
		for frame: int in 4:
			await process_frame
		if not details:
			_check_front(safe, clearance, ratio, bool(stats.is_victory))
			if _screen.picture != null:
				_check_picture(safe, logical)
	var panel: Rect2 = _screen.panel.get_global_rect()
	var totals: Rect2 = _screen.stats_container.get_global_rect()
	_expect(safe.grow(0.5).encloses(panel), "statistics outside safe bounds " + str(panel))
	_expect(panel.position.y >= clearance - 0.5 or panel.end.x <= logical.x - 290, "statistics under the web tools")
	_expect(panel.encloses(totals) and panel.encloses(_screen.stats_button.get_global_rect()), "totals or Back overflow")
	var folder := OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if not folder.is_empty() and DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(folder)
		await RenderingServer.frame_post_draw
		var bitmap := root.get_texture().get_image()
		_expect(bitmap.get_size() == phone, "unexpected capture dimensions " + str(bitmap.get_size()))
		_expect(bitmap.save_png(folder.path_join("battle-result-" + tag + ".png")) == OK, "capture failed")


func _check_front(safe: Rect2, clearance: float, ratio: Vector2, won: bool) -> void:
	var panel: Rect2 = _screen.panel.get_global_rect()
	var lesson: Label = _screen._debrief_label
	_expect(safe.grow(0.5).encloses(panel), "panel outside safe bounds " + str(panel))
	_expect(panel.position.y >= clearance - 0.5 or panel.end.x <= root.get_visible_rect().size.x - 290, "web tool overlap")
	_expect(lesson.visible != won and _screen.facts.visible == won, "a win shows facts, a defeat shows one thing to try")
	_expect(not _screen.stats_container.visible and not _screen.story_label.text.is_empty(), "the front is not one line and a few facts")
	for button: Button in _screen.rematch_button.get_parent().get_children():
		if button.visible:
			var rect := button.get_global_rect()
			_expect(panel.encloses(rect) and rect.size.x >= 48 and rect.size.y >= 48, "action outside panel or too small")
			_expect(rect.end.y <= safe.end.y - 72.0 * ratio.y, "action under the last command %s" % rect)
	if _screen.rematch_button.visible:
		_expect(_screen.result_label.get_node("PlayerCrest").visible and _screen.result_label.get_node("RivalCrest").visible, "missing kingdom crests")
		_expect(_screen.rematch_button.size.x >= _screen.main_menu_button.size.x, "same-map action lost priority")


func _check_picture(safe: Rect2, logical: Vector2) -> void:
	var panel: Rect2 = _screen.panel.get_global_rect()
	var title: Rect2 = _screen.result_label.get_global_rect()
	_expect(safe.grow(0.5).encloses(title) and title.end.y <= panel.position.y, "the word is not in the sky above the card")
	# A light word needs a dark edge in front of a sky, a dark word none.
	var ink: Color = _screen.result_label.get_theme_color("font_color")
	var edge: int = _screen.result_label.get_theme_constant("outline_size")
	_expect(edge == 0 if ink == KingdomTheme.INK else edge >= 6 and _screen.result_label.get_theme_color("font_outline_color") == KingdomTheme.INK, "'%s' is lost in the sky" % _screen.result_label.text)
	_expect(panel.end.x <= logical.x * 0.54, "the card covers the middle of the picture: %s" % panel)
	_expect(panel.get_area() + title.get_area() < logical.x * logical.y * 0.45, "too little of the picture is left")
	# On a phone the people stand beside the card, and the picture still fills the screen.
	var behind: TextureRect = _screen.get_node("Picture")
	var drawn: Vector2 = behind.texture.get_size() * maxf(logical.x / behind.texture.get_width(), logical.y / behind.texture.get_height())
	var share: float = _screen.PEOPLE_FROM[behind.texture.resource_path.get_file().get_basename()]
	var people: Vector2 = behind.get_global_transform() * Vector2((logical.x - drawn.x) * 0.5 + drawn.x * share, 0.0)
	_expect(behind.get_global_rect().grow(0.5).encloses(Rect2(Vector2.ZERO, logical)), "the picture leaves an edge free")
	if safe.size.y < 400.0:
		_expect(people.x >= panel.end.x - logical.x * 0.02, "the card stands on the people: %.0f, card to %.0f" % [people.x, panel.end.x])
	else:
		_expect(behind.scale == Vector2.ONE, "closer without a need")


func _cell(row: int, column: int) -> Label:
	return _screen.stats_container.get_child(row).get_child(column)


func _check_pair(row: int, player: int, rival: int) -> void:
	var peak := maxi(player, rival)
	for side: int in [0, 2]:
		var value := player if side == 0 else rival
		var cell := _cell(row, side)
		var fill := cell.get_node_or_null("Track/Fill") as ColorRect
		if value == 0:
			_expect(fill == null, "zero has visible fill")
			continue
		var track := cell.get_node("Track") as ColorRect
		_expect(fill != null and absf(fill.size.x - track.size.x * value / peak) <= 1.0, "incorrect comparison length")
		_expect(track.size.x >= 20.0 and cell.get_global_rect().encloses(track.get_global_rect()), "track outside its column")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(_case + ": " + message)
