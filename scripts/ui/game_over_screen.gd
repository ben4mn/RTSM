extends CanvasLayer
## Game over screen. Shows victory/defeat with player vs AI comparison.

## Width of the browser shell's Updates + Full screen buttons (as in HUD).
const WEB_TOOLS_WIDTH := 290.0
const RESULT_FADE_MSEC := 400
const RECENT_WORLD_TOUCH_MSEC := 450
const BATTLE_INPUT_GUARD_MSEC := 900
signal restart_requested()
signal rematch_requested()
signal main_menu_requested()
signal problem_report_requested()

@onready var panel: PanelContainer = %GameOverPanel
@onready var result_label: Label = %ResultLabel
@onready var time_label: Label = %TimeLabel
@onready var score_bar: HBoxContainer = %ScoreBar
@onready var player_score_label: Label = %PlayerScoreLabel
@onready var ai_score_label: Label = %AIScoreLabel
@onready var _stats_header: HBoxContainer = panel.get_node("Margin/VBox/StatsHeader")
@onready var _debrief_label: Label = %MatchDebriefLabel
@onready var stats_container: VBoxContainer = %StatsContainer
@onready var play_again_button: Button = %PlayAgainButton
@onready var rematch_button: Button = %RematchButton
@onready var main_menu_button: Button = %MainMenuButton
@onready var report_button: Button = %ReportButton

@export var summary_diagnostics: Dictionary = {}

# Colours identify sides throughout, including on rows where fewer is better.
const HOME := Color("a4d9c0")
const RIVAL := Color("f2ae98")
var _online_result: bool = false
var _accept_actions_at_msec: int = 0
var _blocked_presses: Dictionary[Button, bool] = {}
const MATCH_DEBRIEF := preload("res://scripts/main/match_debrief.gd")

const HUD_LAYOUT_SCRIPT := preload("res://scripts/ui/hud.gd")


func _ready() -> void:
	layer = 20
	visible = false
	panel.theme = KingdomTheme.create_menu_theme()
	panel.add_theme_stylebox_override("panel", KingdomTheme.modal_style())
	var scrim := get_node_or_null("Background") as ColorRect
	if scrim != null:
		# Same scrim as Pause: the field stays faintly visible behind the result.
		scrim.color = Color(KingdomTheme.INK, 0.78)
	KingdomTheme.apply_title(result_label, 36)
	KingdomTheme.apply_heading(time_label, 14)
	for heading: Label in _stats_header.get_children():
		KingdomTheme.apply_section_label(heading)
	_stats_header.get_node("Left").add_theme_color_override("font_color", HOME)
	_stats_header.get_node("Right").add_theme_color_override("font_color", RIVAL)
	KingdomTheme.apply_heading(player_score_label)
	KingdomTheme.apply_heading(ai_score_label)
	KingdomTheme.apply_section_label(score_bar.get_node("VSLabel"))
	KingdomTheme.apply_heading(_debrief_label, 14)
	var lesson := KingdomTheme.panel_style(KingdomTheme.INK, KingdomTheme.GOLD, 8)
	lesson.set_border_width_all(0)
	lesson.border_width_left = 3
	lesson.content_margin_left = 36.0
	lesson.content_margin_right = 10.0
	_debrief_label.add_theme_stylebox_override("normal", lesson)
	KingdomTheme.apply_menu_primary(rematch_button)
	var cue: Label = rematch_button.get_node("SameMap")
	KingdomTheme.apply_note(cue, 12)
	cue.add_theme_color_override("font_color", KingdomTheme.INK)
	for state: String in KingdomTheme.FLAT_STATES:
		var plaque: StyleBox = rematch_button.get_theme_stylebox(state)
		plaque.content_margin_top = 3
		plaque.content_margin_bottom = 17
	# A final battlefield tap can land on the result row as it fades in.
	# Decide on down so holding past the deadline cannot turn it into a choice.
	for button: Button in [rematch_button, play_again_button, main_menu_button, report_button]:
		button.button_down.connect(func() -> void:
			_blocked_presses[button] = Time.get_ticks_msec() < _accept_actions_at_msec
		)
		button.gui_input.connect(func(event: InputEvent) -> void:
			# Godot's emulated mouse can still emit pressed on cancellation.
			if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.canceled:
				_blocked_presses[button] = true
		)
	rematch_button.pressed.connect(_on_rematch)
	play_again_button.pressed.connect(_on_play_again)
	main_menu_button.pressed.connect(_on_main_menu)
	report_button.pressed.connect(_on_report)
	get_viewport().size_changed.connect(_fit_panel_to_viewport)
	preload("res://scripts/ui/web_shell_bridge.gd").watch_safe_area(self, _fit_panel_to_viewport)
	_fit_panel_to_viewport()


func _fit_panel_to_viewport() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_fit_panel_to_size(viewport_size, _get_safe_area_rect(viewport_size))


func _fit_panel_to_size(viewport_size: Vector2, safe_area: Rect2 = Rect2(), web_tools_clearance: float = -1.0) -> void:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	var safe_bounds: Rect2 = safe_area.intersection(viewport_rect) if safe_area.has_area() else viewport_rect
	if not safe_bounds.has_area():
		safe_bounds = viewport_rect
	var target_size := Vector2(
		minf(560.0, safe_bounds.size.x - 16.0),
		minf(510.0, safe_bounds.size.y - 16.0)
	)
	var panel_center: Vector2 = safe_bounds.position + safe_bounds.size * 0.5
	# Beta 30: the browser's Updates / Full screen buttons sit top-right over
	# this card on phones. Move the card left of them when it fits, else below.
	if web_tools_clearance < 0.0:
		web_tools_clearance = preload("res://scripts/ui/web_shell_bridge.gd").get_menu_top_clearance(viewport_size)
	if web_tools_clearance > 0.0:
		var tools_left: float = viewport_size.x - WEB_TOOLS_WIDTH - 16.0
		if panel_center.x + target_size.x * 0.5 > tools_left:
			var beside_tools := tools_left - safe_bounds.position.x - 8.0
			if beside_tools >= 480.0:
				target_size.x = minf(target_size.x, beside_tools)
				panel_center.x = tools_left - target_size.x * 0.5
			elif safe_bounds.end.y - web_tools_clearance >= 200.0:
				target_size.y = minf(target_size.y, safe_bounds.end.y - web_tools_clearance - 8.0)
				panel_center.y = web_tools_clearance + (safe_bounds.end.y - web_tools_clearance) * 0.5
	var compact := target_size.y < 470.0 or viewport_size.y <= 500.0
	var margin: MarginContainer = panel.get_node("Margin")
	var vbox: VBoxContainer = margin.get_node("VBox")
	var button_row: BoxContainer = vbox.get_node("ButtonRow")
	# On phones the footer is still under the player's last recruit/army taps.
	# Put actions just after the outcome, leaving only the breakdown below.
	vbox.move_child(button_row, time_label.get_index() + 1 if compact else -1)
	vbox.get_node("Spacer").visible = not compact
	var centered := Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	button_row.size_flags_vertical = centered if compact else Control.SIZE_FILL
	_debrief_label.size_flags_vertical = centered if compact else Control.SIZE_FILL
	# Fit the longest three-line lesson. Refit existing rows on rotation,
	# after a safe-area change, and when browser controls return.
	var tight := target_size.y < 305.0
	var roomy := target_size.y >= 350.0
	var body_size := 12 if tight else (14 if roomy else 13)
	var value_size := 13 if tight else (16 if roomy else 15)
	var style: StyleBox = panel.get_theme_stylebox("panel")
	style.content_margin_top = 4.0 if tight else (8.0 if roomy else 6.0)
	style.content_margin_bottom = style.content_margin_top
	var lesson: StyleBox = _debrief_label.get_theme_stylebox("normal")
	lesson.content_margin_top = 0.0 if tight else (6.0 if roomy else 3.0)
	lesson.content_margin_bottom = lesson.content_margin_top
	stats_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_container.add_theme_constant_override("separation", 0 if tight else 2)
	for row: HBoxContainer in stats_container.get_children():
		row.get_child(0).add_theme_font_size_override("font_size", value_size)
		row.get_child(1).add_theme_font_size_override("font_size", body_size)
		row.get_child(2).add_theme_font_size_override("font_size", value_size)
	time_label.add_theme_constant_override("line_spacing", 0 if tight else 1)
	_debrief_label.add_theme_constant_override("line_spacing", 0 if tight else 1)
	var show_scores := not _online_result and (not compact or not _debrief_label.visible) and summary_diagnostics.has_all(["score", "ai_score"])
	score_bar.visible = show_scores
	vbox.get_node("Separator2").visible = show_scores
	margin.add_theme_constant_override("margin_left", 14 if compact else 24)
	margin.add_theme_constant_override("margin_right", 14 if compact else 24)
	margin.add_theme_constant_override("margin_top", 0 if compact else 6)
	margin.add_theme_constant_override("margin_bottom", 0 if compact else 6)
	vbox.add_theme_constant_override("separation", 0 if tight else (3 if roomy else 1))
	button_row.add_theme_constant_override("separation", 4 if compact or rematch_button.visible else 10)
	result_label.add_theme_font_size_override("font_size", 36 if not compact else (20 if tight else (30 if roomy else 26)))
	_debrief_label.add_theme_font_size_override("font_size", body_size)
	time_label.add_theme_font_size_override("font_size", body_size)
	player_score_label.add_theme_font_size_override("font_size", 16 if compact else 20)
	ai_score_label.add_theme_font_size_override("font_size", 16 if compact else 20)
	for action: Button in [play_again_button, main_menu_button, report_button, rematch_button]:
		action.add_theme_font_size_override("font_size", 16 if compact or rematch_button.visible else 18)

	# Fit after updating minimum sizes, including when browser controls return.
	var center_offset: Vector2 = panel_center - viewport_size * 0.5
	panel.custom_minimum_size = target_size
	panel.offset_left = center_offset.x - target_size.x * 0.5
	panel.offset_right = center_offset.x + target_size.x * 0.5
	panel.offset_top = center_offset.y - target_size.y * 0.5
	panel.offset_bottom = center_offset.y + target_size.y * 0.5


func _get_safe_area_rect(viewport_size: Vector2) -> Rect2:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	if OS.has_feature("web"):
		return preload("res://scripts/ui/web_shell_bridge.gd").get_safe_area_rect(viewport_size)
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		return viewport_rect
	var safe_rect_i: Rect2i = DisplayServer.get_display_safe_area()
	if safe_rect_i.size.x <= 0 or safe_rect_i.size.y <= 0:
		return viewport_rect
	var screen_id: int = DisplayServer.SCREEN_OF_MAIN_WINDOW
	var display_rect := Rect2(
		Vector2(DisplayServer.screen_get_position(screen_id)),
		Vector2(DisplayServer.screen_get_size(screen_id))
	)
	return HUD_LAYOUT_SCRIPT.map_display_safe_area_to_viewport(
		Rect2(Vector2(safe_rect_i.position), Vector2(safe_rect_i.size)),
		display_rect,
		viewport_size
	)


func show_victory(stats: Dictionary) -> void:
	_show_result("VICTORY", KingdomTheme.GOLD, stats)


func show_defeat(stats: Dictionary) -> void:
	_show_result("DEFEAT", RIVAL, stats)


func _show_result(text: String, color: Color, stats: Dictionary) -> void:
	# Sample once, before layout. A field command may already be on its way
	# when the town falls. Tapping the result itself never extends this guard.
	var guard_msec := RESULT_FADE_MSEC
	var selection := get_node_or_null("../GameMap/SelectionManager") as SelectionManager
	if selection != null:
		var last_touch := selection.get_last_world_touch_msec()
		if last_touch >= 0 and Time.get_ticks_msec() - last_touch < RECENT_WORLD_TOUCH_MSEC:
			guard_msec = BATTLE_INPUT_GUARD_MSEC
	_online_result = NetworkSession.is_client()
	if _online_result and int(stats.get("winner_id", -1)) < 0:
		text = "MATCH ENDED"
		color = KingdomTheme.PARCHMENT
	_configure_actions(not _online_result and rematch_requested.has_connections())
	summary_diagnostics = stats.duplicate(true)
	summary_diagnostics["result"] = text
	result_label.text = text
	result_label.add_theme_color_override("font_color", color)

	# Time and age
	var time_str: String = stats.get("game_time", "00:00")
	var player_age: int = stats.get("player_age", 1)
	var ai_age: int = stats.get("ai_age", 1)
	var age_names: Array = ["", "Dark Age", "Feudal Age", "Castle Age"]
	var p_age_name: String = age_names[clampi(player_age, 1, 3)]
	var reason: String = str(stats.get("victory_reason", "Match concluded"))
	# H: say what each side reached and when ("Feudal — vs —" read as broken).
	time_label.text = "%s  •  %s\nYou: %s  •  Rival: %s" % [time_str, reason,
		_age_line(player_age, float(stats.get("player_feudal_seconds", -1.0)), float(stats.get("player_castle_seconds", -1.0))),
		_age_line(ai_age, float(stats.get("ai_feudal_seconds", -1.0)), float(stats.get("ai_castle_seconds", -1.0)))]
	if _online_result:
		time_label.text = "%s  •  %s\nYour age: %s" % [time_str, reason, p_age_name]
	# Opponent economy and statistics remain private during online play.
	# Display only our authoritative statistics, without fabricated comparisons.
	_stats_header.get_node("Right").visible = not _online_result
	_stats_header.get_node("Center").text = "YOUR TOTALS" if _online_result else "MATCH TOTALS"
	_stats_header.get_node("Center").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if _online_result else HORIZONTAL_ALIGNMENT_CENTER
	_set_kingdom(true, int(stats.get("player_civilization", -1)))
	_set_kingdom(false, int(stats.get("opponent_civilization", -1)))
	player_score_label.text = "" if _online_result else "You: %d" % stats.get("score", 0)
	ai_score_label.text = "" if _online_result else "AI: %d" % stats.get("ai_score", 0)
	for child in stats_container.get_children():
		child.free()
	_add_stat_row("Army Produced", "army_trained", stats)
	_add_stat_row("Units Lost", "units_lost", stats)
	_add_stat_row("Buildings Lost", "buildings_lost", stats)
	_add_stat_row("Resources Gathered", "resources_gathered", stats)
	if not _online_result:
		_add_stat_row("Sacred Control", "sacred_control_seconds", stats)

	var debrief_stats: Dictionary = stats
	if _online_result:
		# Only the recipient's authority receipts and public kingdom identities
		# are complete online. Never infer lessons from client-local learning.
		debrief_stats = {
			"battle": stats.get("battle", {}),
			"player_civilization": stats.get("player_civilization", 0),
			"opponent_civilization": stats.get("opponent_civilization", 0),
		}
	_debrief_label.text = MATCH_DEBRIEF.describe(debrief_stats)
	_debrief_label.visible = not _debrief_label.text.is_empty()
	summary_diagnostics["debrief"] = _debrief_label.text
	_fit_panel_to_viewport()
	visible = true
	get_tree().paused = true
	_animate_in(guard_msec)


func _age_line(age: int, feudal_seconds: float, castle_seconds: float) -> String:
	# The age reached comes first: a Castle kingdom whose Castle time is unknown
	# (e.g. a resumed save) still reads "Castle Age", never its Feudal time.
	if age >= 3:
		return "Castle Age at %s" % _format_timing(castle_seconds) if castle_seconds >= 0.0 else "Castle Age"
	if age >= 2 and feudal_seconds >= 0.0:
		return "Feudal Age at %s" % _format_timing(feudal_seconds)
	return ["", "Dark Age", "Feudal Age", "Castle Age"][clampi(age, 1, 3)]


func _format_timing(seconds_value: float) -> String:
	if seconds_value < 0.0:
		return "—"
	var total_seconds: int = int(round(seconds_value))
	@warning_ignore("integer_division")
	return "%d:%02d" % [total_seconds / 60, total_seconds % 60]


func _set_kingdom(home: bool, civilization: int) -> void:
	var heading: Label = _stats_header.get_node("Left" if home else "Right")
	var crest: TextureRect = result_label.get_node("PlayerCrest" if home else "RivalCrest")
	heading.text = "YOU" if home else "AI"
	crest.visible = not _online_result and CivilizationData.is_valid(civilization)
	if crest.visible:
		var kingdom: Dictionary = CivilizationData.DEFINITIONS[civilization]
		crest.texture = load(kingdom.icon_path)
		heading.text = ("YOU · %s" if home else "%s · AI") % str(kingdom.name).to_upper()


func _closed_clock_note(stats: Dictionary) -> String:
	# Use the finished match's latched mode and MM:SS clock, never the next
	# game's preferences. Missing receipts and actual earned time take priority.
	if stats.get("match_mode", -1) != SkirmishData.MatchMode.STANDARD:
		return ""
	if stats.get("sacred_control_seconds", -1) != 0 or stats.get("ai_sacred_control_seconds", -1) != 0:
		return ""
	var clock := str(stats.get("game_time", ""))
	var parts := clock.split(":")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return ""
	var minutes := int(parts[0])
	var seconds := int(parts[1])
	if minutes < 0 or seconds < 0 or seconds >= 60 or clock != "%02d:%02d" % [minutes, seconds]:
		return ""
	var wake := SkirmishData.get_sacred_wake_seconds(stats.match_mode)
	return "Clock opens at %s" % _format_timing(wake) if minutes * 60 + seconds < wake else ""


func _stat_value(value: int, timed: bool) -> String:
	if value < 0:
		return "—"
	if timed:
		@warning_ignore("integer_division")
		return "%02d:%02d" % [value / 60, value % 60]
	return str(value)


func _add_stat_row(label_text: String, key: String, stats: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	var timed := key == "sacred_control_seconds"
	var player := int(stats.get(key, -1))
	var rival := -1 if _online_result else int(stats.get("ai_" + key, -1))
	var left := Label.new()
	var center := Label.new()
	var right := Label.new()
	for label: Label in [left, center, right]:
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.size_flags_vertical = Control.SIZE_FILL
		row.add_child(label)
	# Start at the smallest supported sizes. A visible container can grow to a
	# transient minimum while replacing rows and keep that size after fitting.
	KingdomTheme.apply_heading(left, 13)
	KingdomTheme.apply_heading(right, 13)
	center.add_theme_font_size_override("font_size", 12)
	left.text = _stat_value(player, timed)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.text = label_text
	center.custom_minimum_size.x = 148.0
	center.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if _online_result else HORIZONTAL_ALIGNMENT_CENTER
	right.text = _stat_value(rival, timed)
	right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.visible = not _online_result
	var note := _closed_clock_note(stats) if timed else ""
	if not note.is_empty():
		# A single shared rule in place of two apparent scores.
		left.visible = false
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		center.custom_minimum_size.x = 0.0
		right.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		right.text = "·  " + note
		right.add_theme_color_override("font_color", KingdomTheme.GOLD)
	elif player >= 0 and rival >= 0 and maxi(player, rival) > 0:
		var peak := float(maxi(player, rival))
		_add_bar(left, player / peak, true)
		_add_bar(right, rival / peak, false)
	stats_container.add_child(row)


# Bars share one scale per pair and grow away from the metric. Zero earns no
# fill. Plain anchored rectangles track layout without a redraw or frame loop.
func _add_bar(label: Label, fraction: float, home: bool) -> void:
	var track := ColorRect.new()
	track.name = "Track"
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.color = KingdomTheme.INK
	label.add_child(track)
	track.anchor_top = 0.5
	track.anchor_bottom = 0.5
	track.anchor_right = 1.0
	track.offset_left = 58.0 if home else 0.0
	track.offset_right = 0.0 if home else -58.0
	track.offset_top = -2.0
	track.offset_bottom = 2.0
	if fraction <= 0.0:
		return
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.color = Color(HOME if home else RIVAL, 0.72)
	fill.anchor_right = 1.0 if home else fraction
	fill.anchor_left = 1.0 - fraction if home else 0.0
	fill.anchor_bottom = 1.0
	track.add_child(fill)


func _animate_in(guard_msec: int) -> void:
	# Wall time keeps the guard independent of speed, pause and reduced motion.
	_accept_actions_at_msec = Time.get_ticks_msec() + guard_msec
	# Keep all actions at their full 48px target size throughout the transition.
	panel.scale = Vector2.ONE
	panel.modulate = Color.WHITE
	if GameManager.reduced_motion:
		return
	panel.modulate.a = 0.0

	var tween := create_tween().set_ignore_time_scale(true)
	tween.set_parallel(true)
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_CUBIC)

	# Fade without moving the panel outside its fitted safe rectangle.
	tween.tween_property(panel, "modulate", Color(1, 1, 1, 1), RESULT_FADE_MSEC / 1000.0)


func _configure_actions(can_rematch: bool) -> void:
	rematch_button.visible = can_rematch
	play_again_button.text = "New game"
	KingdomTheme.apply_menu_secondary(main_menu_button)
	KingdomTheme.apply_tertiary(report_button)
	report_button.custom_minimum_size.x = 70 if can_rematch else 96
	if can_rematch:
		KingdomTheme.apply_menu_secondary(play_again_button)
		for button: Button in [main_menu_button, play_again_button, report_button]:
			for state: String in KingdomTheme.FLAT_STATES:
				var style: StyleBox = button.get_theme_stylebox(state)
				style.content_margin_left = 10.0
				style.content_margin_right = 10.0
	else:
		KingdomTheme.apply_menu_primary(play_again_button)
	_lock_actions(false)


func _lock_actions(locked: bool) -> void:
	for button: Button in [rematch_button, play_again_button, main_menu_button, report_button]:
		button.disabled = locked


func rematch_unavailable() -> void:
	_configure_actions(false)
	_fit_panel_to_viewport()


func _can_activate(button: Button) -> bool:
	return button.is_visible_in_tree() and not button.disabled and not _blocked_presses.get(button, false)


func _on_rematch() -> void:
	if not _can_activate(rematch_button):
		return
	if not preload("res://scripts/ui/web_shell_bridge.gd").begin_match():
		return
	_lock_actions(true)
	AudioManager.play_ui("button_click")
	rematch_requested.emit()


func _on_play_again() -> void:
	if not _can_activate(play_again_button):
		return
	_lock_actions(true)
	AudioManager.play_ui("button_click")
	get_tree().paused = false
	visible = false
	restart_requested.emit()


func _on_main_menu() -> void:
	if not _can_activate(main_menu_button):
		return
	_lock_actions(true)
	AudioManager.play_ui("button_click")
	get_tree().paused = false
	visible = false
	main_menu_requested.emit()


func _on_report() -> void:
	if not _can_activate(report_button):
		return
	# The existing private report flow keeps this concluded match and its
	# result available when the player closes the report card.
	problem_report_requested.emit()
