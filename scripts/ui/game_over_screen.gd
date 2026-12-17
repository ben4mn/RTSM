extends CanvasLayer
## Game over screen. Shows victory/defeat with player vs AI comparison.

## Width of the browser shell's Updates + Full screen buttons (as in HUD).
const WEB_TOOLS_WIDTH := 290.0
const RESULT_FADE_MSEC := 400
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
@onready var stats_container: VBoxContainer = %StatsContainer
@onready var play_again_button: Button = %PlayAgainButton
@onready var rematch_button: Button = %RematchButton
@onready var main_menu_button: Button = %MainMenuButton
@onready var report_button: Button = %ReportButton

@export var summary_diagnostics: Dictionary = {}

const COLOR_WIN := KingdomTheme.TEAL
const COLOR_LOSE := KingdomTheme.RUST
const COLOR_TIE := KingdomTheme.MUTED
var _debrief_label: Label = null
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
	panel.get_node("Margin/VBox/StatsHeader/Left").add_theme_color_override("font_color", KingdomTheme.TEAL)
	panel.get_node("Margin/VBox/StatsHeader/Right").add_theme_color_override("font_color", KingdomTheme.RUST)
	KingdomTheme.apply_note(time_label, 14)
	KingdomTheme.apply_menu_primary(rematch_button)
	var cue: Label = rematch_button.get_node("SameMap")
	KingdomTheme.apply_note(cue, 12)
	cue.add_theme_color_override("font_color", KingdomTheme.INK)
	for state: String in KingdomTheme.FLAT_STATES:
		var plaque: StyleBox = rematch_button.get_theme_stylebox(state)
		plaque.content_margin_top = 3
		plaque.content_margin_bottom = 17
	# A final battlefield tap can land on the result row as it fades in.
	# Decide on down so holding past the fade cannot turn it into a choice.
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
	_debrief_label = Label.new()
	_debrief_label.name = "MatchDebriefLabel"
	_debrief_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debrief_label.max_lines_visible = 3
	_debrief_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_debrief_label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	var vbox: VBoxContainer = panel.get_node("Margin/VBox")
	vbox.add_child(_debrief_label)
	vbox.move_child(_debrief_label, vbox.get_node("Spacer").get_index())
	_debrief_label.visible = false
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
	var compact: bool = viewport_size.y <= 500.0
	var target_size := Vector2(
		minf(480.0, safe_bounds.size.x - 16.0),
		minf(440.0, safe_bounds.size.y - 16.0)
	)
	var panel_center: Vector2 = safe_bounds.position + safe_bounds.size * 0.5
	# Beta 30: the browser's Updates / Full screen buttons sit top-right over
	# this card on phones. Move the card left of them when it fits, else below.
	if web_tools_clearance < 0.0:
		web_tools_clearance = preload("res://scripts/ui/web_shell_bridge.gd").get_menu_top_clearance(viewport_size)
	if web_tools_clearance > 0.0:
		var tools_left: float = viewport_size.x - WEB_TOOLS_WIDTH - 16.0
		if panel_center.x + target_size.x * 0.5 > tools_left:
			if tools_left - target_size.x >= safe_bounds.position.x + 8.0:
				panel_center.x = tools_left - target_size.x * 0.5
			elif safe_bounds.end.y - web_tools_clearance >= 200.0:
				target_size.y = minf(target_size.y, safe_bounds.end.y - web_tools_clearance - 8.0)
				panel_center.y = web_tools_clearance + (safe_bounds.end.y - web_tools_clearance) * 0.5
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
	var tight: bool = target_size.y < 320.0
	var style: StyleBox = panel.get_theme_stylebox("panel")
	style.content_margin_top = 4.0 if tight else (KingdomTheme.SPACE_S if compact else KingdomTheme.SPACE_L)
	style.content_margin_bottom = style.content_margin_top
	stats_container.add_theme_constant_override("separation", 0 if tight else 4)
	vbox.get_node("Separator").visible = not tight
	time_label.add_theme_constant_override("line_spacing", 0 if tight else 3)
	_debrief_label.add_theme_constant_override("line_spacing", 0 if tight else 3)
	var show_scores: bool = not _online_result and (not compact or not _debrief_label.visible) and not (tight and rematch_button.visible)
	score_bar.visible = show_scores
	vbox.get_node("Separator2").visible = show_scores
	margin.add_theme_constant_override("margin_left", 14 if compact else 24)
	margin.add_theme_constant_override("margin_right", 14 if compact else 24)
	var padding: int = 0 if tight else (3 if compact else 20)
	margin.add_theme_constant_override("margin_top", padding)
	margin.add_theme_constant_override("margin_bottom", padding)
	vbox.add_theme_constant_override("separation", 0 if tight else (2 if compact else 12))
	button_row.add_theme_constant_override("separation", 4 if compact or rematch_button.visible else 10)
	result_label.add_theme_font_size_override("font_size", 20 if tight else (24 if compact else 36))
	_debrief_label.add_theme_font_size_override("font_size", 12 if tight else (13 if compact else 14))
	time_label.add_theme_font_size_override("font_size", 12 if compact else 14)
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
	_show_result("VICTORY", KingdomTheme.TEAL, stats)


func show_defeat(stats: Dictionary) -> void:
	_show_result("DEFEAT", KingdomTheme.RUST, stats)


func _show_result(text: String, color: Color, stats: Dictionary) -> void:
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
	var a_age_name: String = age_names[clampi(ai_age, 1, 3)]
	var reason: String = str(stats.get("victory_reason", "Match concluded"))
	# H: say what each side reached and when ("Feudal — vs —" read as broken).
	time_label.text = "%s  •  %s\nYou: %s  •  Rival: %s" % [time_str, reason,
		_age_line(player_age, float(stats.get("player_feudal_seconds", -1.0)), float(stats.get("player_castle_seconds", -1.0))),
		_age_line(ai_age, float(stats.get("ai_feudal_seconds", -1.0)), float(stats.get("ai_castle_seconds", -1.0)))]
	if _online_result:
		time_label.text = "%s  •  %s\nYour age: %s" % [time_str, reason, p_age_name]
	# Opponent economy and statistics remain private during online play.
	# Display only our authoritative statistics, without fabricated comparisons.
	panel.get_node("Margin/VBox/StatsHeader/Right").visible = not _online_result

	# Scores
	var player_score: int = stats.get("score", 0)
	var ai_score: int = stats.get("ai_score", 0)
	player_score_label.text = "You: %d" % player_score
	ai_score_label.text = "AI: %d" % ai_score
	if player_score == ai_score:
		player_score_label.add_theme_color_override("font_color", COLOR_TIE)
		ai_score_label.add_theme_color_override("font_color", COLOR_TIE)
	else:
		player_score_label.add_theme_color_override("font_color",
			COLOR_WIN if player_score > ai_score else COLOR_LOSE)
		ai_score_label.add_theme_color_override("font_color",
			COLOR_WIN if ai_score > player_score else COLOR_LOSE)

	# Stat comparison rows
	for child in stats_container.get_children():
		child.queue_free()
	_add_stat_row("Army Produced", stats.get("army_trained", 0), stats.get("ai_army_trained", 0))
	_add_stat_row("Units Lost", stats.get("units_lost", 0), stats.get("ai_units_lost", 0), true)
	_add_stat_row("Buildings Lost", stats.get("buildings_lost", 0), stats.get("ai_buildings_lost", 0), true)
	_add_stat_row("Resources Gathered", stats.get("resources_gathered", 0), stats.get("ai_resources_gathered", 0))
	if not _online_result:
		_add_stat_row("Sacred Control", stats.get("sacred_control_seconds", 0), stats.get("ai_sacred_control_seconds", 0))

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
	_animate_in()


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


func _add_stat_row(label_text: String, player_val: int, ai_val: int, lower_is_better: bool = false) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var p_label := Label.new()
	p_label.text = str(player_val)
	p_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	p_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var compact: bool = get_viewport().get_visible_rect().size.y <= 500.0
	p_label.add_theme_font_size_override("font_size", 13 if compact else 16)

	var center := Label.new()
	center.text = label_text
	center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_theme_font_size_override("font_size", 12 if compact else 14)
	center.add_theme_color_override("font_color", KingdomTheme.MUTED)

	var a_label := Label.new()
	a_label.text = str(ai_val)
	a_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	a_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a_label.add_theme_font_size_override("font_size", 13 if compact else 16)

	# Color code: green for winner, red for loser
	if _online_result:
		p_label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
		a_label.visible = false
	elif player_val != ai_val:
		var player_wins: bool
		if lower_is_better:
			player_wins = player_val < ai_val
		else:
			player_wins = player_val > ai_val
		p_label.add_theme_color_override("font_color", COLOR_WIN if player_wins else COLOR_LOSE)
		a_label.add_theme_color_override("font_color", COLOR_LOSE if player_wins else COLOR_WIN)
	else:
		p_label.add_theme_color_override("font_color", COLOR_TIE)
		a_label.add_theme_color_override("font_color", COLOR_TIE)

	row.add_child(p_label)
	row.add_child(center)
	row.add_child(a_label)
	stats_container.add_child(row)


func _animate_in() -> void:
	# Keep the same short input guard while paused, even with reduced motion.
	_accept_actions_at_msec = Time.get_ticks_msec() + RESULT_FADE_MSEC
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
