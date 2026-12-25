extends CanvasLayer
## The results card: one true line about the match, a few numbers and what to do
## next. The full comparison is one tap away.

## Width of the browser shell's Updates + Full screen buttons (as in HUD).
const WEB_TOOLS_WIDTH := 290.0
const RESULT_FADE_MSEC := 400
const RECENT_WORLD_TOUCH_MSEC := 450
const BATTLE_INPUT_GUARD_MSEC := 900
## A press the card ignored keeps it closed to presses until the tapping stops.
const TAP_PAUSE_MSEC := 700
## But never longer than this: the card has been read by then.
const LONGEST_GUARD_MSEC := 2000
const WAITING_ALPHA := 0.45
const CARD_WIDTH := 560.0
const FRONT_HEIGHT := 296.0
## So high is the table of numbers.
const TABLE_HEIGHT := 370.0
## Over the picture the card is a narrow one at the left edge, under the sky.
const SIDE_WIDTH := 344.0
const SLIDE := 36.0
## Where the people begin in each picture, as a share of its width. On a phone
## the card would stand on their heads: while it slides in, the view moves
## closer until they are beside it.
const PEOPLE_FROM: Dictionary[String, float] = {"victory_blue": 0.42, "victory_red": 0.42, "victory_green": 0.475, "defeat": 0.345}
const CLOSEST := 1.55
const CLOSER_SECONDS := 1.6
## What stays where it is meanwhile: the left edge, at their feet.
const CLOSER_FROM := Vector2(0.0, 0.87)
const FACT_SIZE := 19
const HARDEST := 2
const DIFFICULTY_NAMES: Array[String] = ["Easy", "Medium", "Hard"]
signal restart_requested()
signal rematch_requested()
signal harder_requested()
signal main_menu_requested()
signal problem_report_requested()

@onready var panel: PanelContainer = %GameOverPanel
@onready var result_label: Label = %ResultLabel
@onready var story_label: Label = %StoryLabel
@onready var facts: HBoxContainer = %Facts
@onready var time_label: Label = %TimeLabel
@onready var score_bar: HBoxContainer = %ScoreBar
@onready var player_score_label: Label = %PlayerScoreLabel
@onready var ai_score_label: Label = %AIScoreLabel
@onready var _separator: HSeparator = panel.get_node("Margin/VBox/Separator2")
@onready var _stats_header: HBoxContainer = panel.get_node("Margin/VBox/StatsHeader")
@onready var _button_row: HFlowContainer = panel.get_node("Margin/VBox/ButtonRow")
@onready var _debrief_label: Label = %MatchDebriefLabel
@onready var stats_container: VBoxContainer = %StatsContainer
@onready var play_again_button: Button = %PlayAgainButton
@onready var harder_button: Button = %HarderButton
@onready var rematch_button: Button = %RematchButton
@onready var main_menu_button: Button = %MainMenuButton
@onready var stats_button: Button = %StatsButton
@onready var report_button: Button = %ReportButton

@export var summary_diagnostics: Dictionary = {}

# Colours identify sides throughout, including on rows where fewer is better.
const HOME := Color("a4d9c0")
const RIVAL := Color("f2ae98")
## Taps from the end of the fight may still be coming.
## Who comes with the harder match: "the Mason, English".
var harder_rival: String = ""
var opened_by_tap: bool = false
var picture: Texture2D  # fills the screen behind the card
var _title_color: Color = KingdomTheme.GOLD
var _entrance: Tween
var _online_result: bool = false
var _details_open: bool = false
var _accept_actions_at_msec: int = 0
var _accept_latest_at_msec: int = 0
var _blocked_presses: Dictionary[Button, bool] = {}
const MATCH_DEBRIEF := preload("res://scripts/main/match_debrief.gd")
const MATCH_STORY := preload("res://scripts/main/match_story.gd")

const HUD_LAYOUT_SCRIPT := preload("res://scripts/ui/hud.gd")


func _ready() -> void:
	layer = 20
	visible = false
	panel.theme = KingdomTheme.create_menu_theme()
	panel.add_theme_stylebox_override("panel", KingdomTheme.modal_style())
	# Same scrim as Pause: the field stays faintly visible behind the result.
	(get_node("Background") as ColorRect).color = Color(KingdomTheme.INK, 0.62)
	if picture != null:
		_show_picture()
	KingdomTheme.apply_title(result_label, 36)
	KingdomTheme.apply_heading(story_label, 18)
	KingdomTheme.apply_heading(time_label, 14)
	for heading: Label in _stats_header.get_children():
		KingdomTheme.apply_section_label(heading)
	_stats_header.get_node("Left").add_theme_color_override("font_color", HOME)
	_stats_header.get_node("Right").add_theme_color_override("font_color", RIVAL)
	KingdomTheme.apply_heading(player_score_label)
	KingdomTheme.apply_heading(ai_score_label)
	KingdomTheme.apply_section_label(score_bar.get_node("VSLabel"))
	KingdomTheme.apply_heading(_debrief_label, 15)
	var lesson := KingdomTheme.panel_style(KingdomTheme.INK, KingdomTheme.GOLD, 8)
	lesson.set_border_width_all(0)
	lesson.border_width_left = 3
	lesson.content_margin_left = 36.0
	lesson.content_margin_right = 10.0
	lesson.content_margin_top = 8.0
	lesson.content_margin_bottom = 8.0
	_debrief_label.add_theme_stylebox_override("normal", lesson)
	KingdomTheme.apply_menu_secondary(main_menu_button)
	KingdomTheme.apply_tertiary(stats_button)
	KingdomTheme.apply_tertiary(report_button)
	for button: Button in [stats_button, report_button]:
		button.add_theme_font_size_override("font_size", 16)
	_dress_next(rematch_button, true)
	_dress_next(harder_button, false)
	# A final battlefield tap can land on the result row as it fades in.
	# Decide on down so holding past the deadline cannot turn it into a choice.
	for button: Button in _actions():
		button.button_down.connect(func() -> void:
			_blocked_presses[button] = Time.get_ticks_msec() < _accept_actions_at_msec
		)
		button.gui_input.connect(func(event: InputEvent) -> void:
			# Godot's emulated mouse can still emit pressed on cancellation.
			if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.canceled:
				_blocked_presses[button] = true
		)
	rematch_button.pressed.connect(_leave_with.bind(rematch_button, rematch_requested))
	harder_button.pressed.connect(_leave_with.bind(harder_button, harder_requested))
	play_again_button.pressed.connect(_on_play_again)
	main_menu_button.pressed.connect(_on_main_menu)
	stats_button.pressed.connect(_on_stats)
	report_button.pressed.connect(_on_report)
	get_viewport().size_changed.connect(_fit_panel_to_viewport)
	preload("res://scripts/ui/web_shell_bridge.gd").watch_safe_area(self, _fit_panel_to_viewport)
	_fit_panel_to_viewport()


## Runs before the buttons see the press, wherever on the screen it lands.
func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey) or not event.is_pressed() or event.is_echo():
		return
	var now: int = Time.get_ticks_msec()
	if now < _accept_actions_at_msec:
		_accept_actions_at_msec = clampi(now + TAP_PAUSE_MSEC, _accept_actions_at_msec, _accept_latest_at_msec)


## Buttons that do not answer yet look like it.
func _process(_delta: float) -> void:
	var waiting: bool = Time.get_ticks_msec() < _accept_actions_at_msec
	for button: Button in _actions():
		button.self_modulate.a = WAITING_ALPHA if waiting else 1.0
	set_process(waiting)


func _actions() -> Array[Button]:
	return [rematch_button, harder_button, play_again_button, main_menu_button, stats_button, report_button]


func _fit_panel_to_viewport() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_fit_panel_to_size(viewport_size, _get_safe_area_rect(viewport_size))


func _fit_panel_to_size(viewport_size: Vector2, safe_area: Rect2 = Rect2(), web_tools_clearance: float = -1.0) -> void:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	var safe_bounds: Rect2 = safe_area.intersection(viewport_rect) if safe_area.has_area() else viewport_rect
	if not safe_bounds.has_area():
		safe_bounds = viewport_rect
	if _entrance != null:
		_entrance.kill()
		panel.modulate.a = 1.0
	if _place_title(picture != null and not _details_open):
		_fit_beside_picture(safe_bounds, viewport_size)
		return
	_size_facts(FACT_SIZE)
	var width: float = minf(CARD_WIDTH, safe_bounds.size.x - 16.0)
	var height: float = safe_bounds.size.y - 16.0
	var panel_center: Vector2 = safe_bounds.get_center()
	# Beta 30: the browser's Updates / Full screen buttons sit top-right over
	# this card on phones. Move the card left of them when it fits, else below.
	if web_tools_clearance < 0.0:
		web_tools_clearance = preload("res://scripts/ui/web_shell_bridge.gd").get_menu_top_clearance(viewport_size)
	if web_tools_clearance > 0.0:
		var tools_left: float = viewport_size.x - WEB_TOOLS_WIDTH - 16.0
		if panel_center.x + width * 0.5 > tools_left:
			var beside_tools := tools_left - safe_bounds.position.x - 8.0
			var below_tools := safe_bounds.end.y - web_tools_clearance
			# The short front fits below them in the middle, the table only on an opened Duo.
			if beside_tools >= 480.0 and below_tools < (TABLE_HEIGHT if _details_open else FRONT_HEIGHT):
				width = minf(width, beside_tools)
				panel_center.x = tools_left - width * 0.5
			elif below_tools >= 200.0:
				height = minf(height, below_tools - 8.0)
				panel_center.y = web_tools_clearance + below_tools * 0.5
	var below_browser_tools: bool = web_tools_clearance > 0.0 and is_equal_approx(panel_center.x, safe_bounds.get_center().x)
	var tight := height < 305.0
	var roomy := height >= 350.0
	var body_size := 13 if tight else 14
	var style: StyleBox = panel.get_theme_stylebox("panel")
	style.content_margin_top = 4.0 if tight else 10.0
	style.content_margin_bottom = 2.0 if tight else 6.0
	var margin: MarginContainer = panel.get_node("Margin")
	for side: String in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 14)
	for side: String in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 0)
	margin.get_node("VBox").add_theme_constant_override("separation", (1 if _details_open else 6) if tight else (3 if _details_open else 10))
	stats_container.add_theme_constant_override("separation", 0 if tight else 2)
	for row: HBoxContainer in stats_container.get_children():
		row.get_child(0).add_theme_font_size_override("font_size", body_size + 1)
		row.get_child(1).add_theme_font_size_override("font_size", body_size)
		row.get_child(2).add_theme_font_size_override("font_size", body_size + 1)
	result_label.add_theme_font_size_override("font_size", (22 if tight else 28) if _details_open else (30 if tight else (44 if roomy else 38)))
	story_label.add_theme_font_size_override("font_size", 17 if tight else 19)
	time_label.add_theme_font_size_override("font_size", body_size)

	# The card is as tall as its contents and grows from its own middle.
	panel.custom_minimum_size = Vector2(width, 0.0)
	panel.offset_left = panel_center.x - viewport_size.x * 0.5 - width * 0.5
	panel.offset_right = panel.offset_left + width
	# Under the browser buttons it hangs from them instead, so the choices stay
	# clear of the bottom strip where the last battle taps land.
	panel.grow_vertical = Control.GROW_DIRECTION_END if below_browser_tools else Control.GROW_DIRECTION_BOTH
	panel.offset_top = (web_tools_clearance if below_browser_tools else panel_center.y) - viewport_size.y * 0.5
	panel.offset_bottom = panel.offset_top
	result_label.visible = not (_details_open and tight)


## The word stands in the sky of the picture, the card below it.
func _fit_beside_picture(safe: Rect2, viewport_size: Vector2) -> void:
	var tight: bool = safe.size.y < 400.0
	var width: float = minf(SIDE_WIDTH, safe.size.x - 16.0)
	var corner: Vector2 = safe.position + (Vector2(8.0, 4.0) if tight else Vector2(20.0, 28.0))
	var style: StyleBox = panel.get_theme_stylebox("panel")
	style.content_margin_top = 8.0 if tight else 12.0
	style.content_margin_bottom = 2.0 if tight else 6.0
	var margin: MarginContainer = panel.get_node("Margin")
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 0)
	margin.get_node("VBox").add_theme_constant_override("separation", 4 if tight else 10)
	result_label.add_theme_font_size_override("font_size", 40 if tight else 44)
	story_label.add_theme_font_size_override("font_size", 16 if tight else 18)
	# A long name must not push the card wider, over the edge of the screen.
	var room: float = width - style.content_margin_left - style.content_margin_right
	for size: int in [FACT_SIZE, 17, 15]:
		_size_facts(size)
		if facts.get_combined_minimum_size().x <= room:
			break
	result_label.position = corner
	result_label.size = Vector2(width, 0.0)
	panel.custom_minimum_size = Vector2(width, 0.0)
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.offset_left = corner.x - viewport_size.x * 0.5
	panel.offset_right = panel.offset_left + width
	panel.offset_top = corner.y + result_label.get_combined_minimum_size().y + (2.0 if tight else 8.0) - viewport_size.y * 0.5
	panel.offset_bottom = panel.offset_top
	result_label.show()
	_fit_picture(corner.x + width if tight else 0.0, viewport_size)


func _size_facts(size: int) -> void:
	for column: Node in facts.get_children():
		(column.get_child(0) as Label).add_theme_font_size_override("font_size", size)


## Takes the word out of the card, or puts it back on top. The buttons follow:
## the narrow card has the same map beside Menu and the harder rival below.
func _place_title(in_sky: bool) -> bool:
	if in_sky != (result_label.get_parent() == self):
		result_label.reparent(self if in_sky else panel.get_node("Margin/VBox"), false)
		if not in_sky:
			result_label.get_parent().move_child(result_label, 0)
		_button_row.move_child(harder_button, 3 if in_sky else 2)
	# Gold is lost in a golden sky: there the word is dark. Any other word is
	# light and gets a dark edge, as over the battlefield (MatchEnding).
	var dark: bool = in_sky and _title_color == KingdomTheme.GOLD
	result_label.add_theme_color_override("font_color", KingdomTheme.INK if dark else _title_color)
	result_label.add_theme_color_override("font_outline_color", KingdomTheme.INK)
	result_label.add_theme_constant_override("outline_size", 6 if in_sky and not dark else 0)
	if picture != null:
		(get_node("Background") as ColorRect).color.a = 0.0 if in_sky else 0.62
	return in_sky


## `card_end`: where the card ends that stands in front of the people.
func _fit_picture(card_end: float, viewport_size: Vector2) -> void:
	var behind: TextureRect = get_node("Picture")
	var width: float = maxf(viewport_size.x, viewport_size.y * picture.get_size().aspect())
	var people: float = (viewport_size.x - width) * 0.5 + width * PEOPLE_FROM.get(picture.resource_path.get_file().get_basename(), 1.0)
	behind.pivot_offset = viewport_size * CLOSER_FROM
	behind.scale = Vector2.ONE * clampf(card_end / people, 1.0, CLOSEST)


func _show_picture() -> void:
	var behind := TextureRect.new()
	behind.name = "Picture"
	behind.texture = picture
	behind.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	behind.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	behind.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(behind)
	move_child(behind, 0)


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
	_show_result("Victory", KingdomTheme.GOLD, stats)


func show_defeat(stats: Dictionary) -> void:
	_show_result("Defeat", RIVAL, stats)


func _show_result(text: String, color: Color, stats: Dictionary) -> void:
	# Sample once, before layout. A field command may already be on its way
	# when the town falls.
	var guard_msec := BATTLE_INPUT_GUARD_MSEC if opened_by_tap else RESULT_FADE_MSEC
	var selection := get_node_or_null("../GameMap/SelectionManager") as SelectionManager
	if selection != null:
		var last_touch := selection.get_last_world_touch_msec()
		if last_touch >= 0 and Time.get_ticks_msec() - last_touch < RECENT_WORLD_TOUCH_MSEC:
			guard_msec = BATTLE_INPUT_GUARD_MSEC
	_online_result = NetworkSession.is_client()
	var decided: bool = not _online_result or int(stats.get("winner_id", -1)) >= 0
	if not decided:
		text = "Match ended"
		color = KingdomTheme.PARCHMENT
	var won: bool = decided and color == KingdomTheme.GOLD
	_configure_actions(not _online_result and rematch_requested.has_connections(), won and int(stats.get("difficulty", HARDEST)) < HARDEST)
	if harder_button.visible:
		harder_button.text = "Harder: %s" % harder_rival
		(harder_button.get_child(0) as Label).text = "%s, new map" % DIFFICULTY_NAMES[int(stats.difficulty) + 1]
	result_label.text = text
	_title_color = color
	_fill_front(stats, won, decided)
	_fill_details(stats)
	summary_diagnostics = stats.duplicate(true)
	summary_diagnostics["result"] = text
	summary_diagnostics["story"] = story_label.text
	summary_diagnostics["debrief"] = _debrief_label.text
	_show_details(false)
	visible = true
	get_tree().paused = true
	_animate_in(guard_msec)


## A win tells its best moment. A defeat says why, and one thing to try.
func _fill_front(stats: Dictionary, won: bool, decided: bool) -> void:
	for child: Node in facts.get_children():
		child.free()
	var reason: String = str(stats.get("victory_reason", ""))
	story_label.text = reason
	_debrief_label.text = ""
	if won:
		var line: String = MATCH_STORY.win_line(stats)
		if not line.is_empty():
			story_label.text = line
		var game_time: String = str(stats.get("game_time", "00:00")).trim_prefix("0")
		_add_fact(game_time, _record_note(stats.get("record", {}), int(stats.get("difficulty", 0))), bool(stats.get("record", {}).get("is_new", false)))
		_add_fact("Lost %d" % int(stats.get("units_lost", 0)), "They lost %d" % int(stats.get("units_killed", 0)))
		var best: Dictionary = stats.get("facts", {}).get("best_unit", {})
		if not _online_result and not best.is_empty():
			_add_fact(str(best.name), "Best soldier, %d kills" % int(best.kills))
	elif decided:
		var known: Dictionary = stats
		if _online_result:
			# Never infer lessons from a client's own incomplete records.
			known = stats.duplicate()
			known.erase("learning")
		var lesson: Dictionary = MATCH_DEBRIEF.explain(known)
		if not lesson.is_empty():
			story_label.text = lesson.why
			if not str(lesson["try"]).is_empty():
				_debrief_label.text = "Next time: " + str(lesson["try"])


func _record_note(record: Dictionary, difficulty: int) -> String:
	if record.is_empty():
		return "Match time"
	if not record.is_new:
		return "Best %s" % MATCH_STORY.clock(record.best)
	return ("New best on %s" if float(record.previous) > 0.0 else "First win on %s") % DIFFICULTY_NAMES[clampi(difficulty, 0, HARDEST)]


func _add_fact(value: String, note: String, bright: bool = false) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", -2)
	var number := Label.new()
	number.text = value
	KingdomTheme.apply_heading(number, FACT_SIZE)
	var caption := Label.new()
	caption.text = note
	KingdomTheme.apply_note(caption, 13)
	if bright:
		caption.add_theme_color_override("font_color", KingdomTheme.GOLD)
	for label: Label in [number, caption]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
	facts.add_child(column)


func _fill_details(stats: Dictionary) -> void:
	var player_age: int = stats.get("player_age", 1)
	var times: String = "%s  •  %s" % [stats.get("game_time", "00:00"), stats.get("victory_reason", "Match concluded")]
	if _online_result:
		time_label.text = "%s\nYour age: %s" % [times, _age_line(player_age, -1.0, -1.0)]
	else:
		time_label.text = "%s\nYou: %s  •  %s: %s" % [times,
			_age_line(player_age, float(stats.get("player_feudal_seconds", -1.0)), float(stats.get("player_castle_seconds", -1.0))),
			stats.get("rival", "Rival"), _age_line(int(stats.get("ai_age", 1)), float(stats.get("ai_feudal_seconds", -1.0)), float(stats.get("ai_castle_seconds", -1.0)))]
	# Opponent economy and statistics remain private during online play.
	# Display only our authoritative statistics, without fabricated comparisons.
	_stats_header.get_node("Right").visible = not _online_result
	_stats_header.get_node("Center").text = "YOUR TOTALS" if _online_result else "MATCH TOTALS"
	_stats_header.get_node("Center").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if _online_result else HORIZONTAL_ALIGNMENT_CENTER
	_set_kingdom(true, int(stats.get("player_civilization", -1)), "YOU")
	_set_kingdom(false, int(stats.get("opponent_civilization", -1)), str(stats.get("rival", "Rival")).to_upper())
	score_bar.set_meta("known", not _online_result and stats.has_all(["score", "ai_score"]))
	player_score_label.text = "" if _online_result else "You: %d" % stats.get("score", 0)
	ai_score_label.text = "" if _online_result else "%s: %d" % [stats.get("rival", "Rival"), stats.get("ai_score", 0)]
	for child in stats_container.get_children():
		child.free()
	_add_stat_row("Army Produced", "army_trained", stats)
	_add_stat_row("Units Lost", "units_lost", stats)
	_add_stat_row("Buildings Lost", "buildings_lost", stats)
	_add_stat_row("Resources Gathered", "resources_gathered", stats)
	if not _online_result:
		_add_stat_row("Sacred Control", "sacred_control_seconds", stats)
	_add_words("Raids", RaidLoot.summary(stats.get("raids", {})), "" if _online_result else RaidLoot.summary(stats.get("ai_raids", {})))
	# In the headings two plans each made the card wider than the screen.
	_add_words("Chose", str(stats.get("plan", "")), "" if _online_result else str(stats.get("ai_plan", "")))


func _show_details(open: bool) -> void:
	_details_open = open
	for part: Control in [time_label, _stats_header, stats_container]:
		part.visible = open
	score_bar.visible = open and bool(score_bar.get_meta("known", false))
	_separator.visible = score_bar.visible
	story_label.visible = not open and not story_label.text.is_empty()
	facts.visible = not open and facts.get_child_count() > 0
	_debrief_label.visible = not open and not _debrief_label.text.is_empty()
	_button_row.visible = not open
	stats_button.text = "Back" if open else "Statistics"
	_fit_panel_to_viewport()


func _age_line(age: int, feudal_seconds: float, castle_seconds: float) -> String:
	# With the time of the age reached; a resumed save may not know it.
	var reached: float = castle_seconds if age >= 3 else (feudal_seconds if age == 2 else -1.0)
	return DeckWords.AGES[clampi(age, 1, 3)] + (" at %s" % _format_timing(reached) if reached >= 0.0 else "")


func _format_timing(seconds_value: float) -> String:
	if seconds_value < 0.0:
		return "—"
	var total_seconds: int = int(round(seconds_value))
	@warning_ignore("integer_division")
	return "%d:%02d" % [total_seconds / 60, total_seconds % 60]


func _set_kingdom(home: bool, civilization: int, who: String) -> void:
	var heading: Label = _stats_header.get_node("Left" if home else "Right")
	var crest: TextureRect = result_label.get_node("PlayerCrest" if home else "RivalCrest")
	heading.text = who
	crest.visible = not _online_result and CivilizationData.is_valid(civilization)
	if crest.visible:
		var kingdom: Dictionary = CivilizationData.DEFINITIONS[civilization]
		crest.texture = load(kingdom.icon_path)
		var land: String = str(kingdom.name).to_upper()
		heading.text = "%s · %s" % ([who, land] if home else [land, who])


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


func _add_words(title: String, own: String, theirs: String) -> void:
	if own.is_empty() and theirs.is_empty():
		return
	_add_stat_row(title, "", {})
	var row: HBoxContainer = stats_container.get_child(-1)
	for side: Array in [[row.get_child(0), own], [row.get_child(2), theirs]]:
		side[0].text = side[1] if side[1] != "" else "—"
		side[0].add_theme_font_override("font", DeckCard.FACE)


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
	_accept_latest_at_msec = Time.get_ticks_msec() + maxi(guard_msec, LONGEST_GUARD_MSEC)
	set_process(true)
	# Keep all actions at their full 48px target size throughout the transition.
	panel.scale = Vector2.ONE
	panel.modulate = Color.WHITE
	if GameManager.reduced_motion:
		return
	panel.modulate.a = 0.0

	_entrance = create_tween().set_ignore_time_scale(true)
	var tween: Tween = _entrance
	tween.set_parallel(true)
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_CUBIC)

	tween.tween_property(panel, "modulate", Color(1, 1, 1, 1), RESULT_FADE_MSEC / 1000.0)
	if result_label.get_parent() == self:
		# Slides in from the edge it stands at. The buttons do not answer yet.
		for side: String in ["offset_left", "offset_right"]:
			var there: float = panel.get(side)
			panel.set(side, there - SLIDE)
			tween.tween_property(panel, side, there, RESULT_FADE_MSEC / 1000.0)
		var behind: TextureRect = get_node("Picture")
		tween.tween_property(behind, "scale", behind.scale, CLOSER_SECONDS).from(Vector2.ONE).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _configure_actions(can_rematch: bool, can_go_harder: bool) -> void:
	rematch_button.visible = can_rematch
	harder_button.visible = can_rematch and can_go_harder
	# Gold is the next match worth playing: after a win the harder rival.
	_dress_next(rematch_button, not harder_button.visible)
	_dress_next(harder_button, true)
	play_again_button.visible = not can_rematch
	KingdomTheme.apply_menu_primary(play_again_button)
	_lock_actions(false)


## Two lines on a button: the caption moves up, the note sits below it.
func _dress_next(button: Button, gold: bool) -> void:
	if gold:
		KingdomTheme.apply_menu_primary(button)
	else:
		KingdomTheme.apply_menu_secondary(button)
	var cue: Label = button.get_child(0)
	KingdomTheme.apply_note(cue, 12)
	if gold:
		cue.add_theme_color_override("font_color", KingdomTheme.INK)
	for state: String in KingdomTheme.FLAT_STATES:
		var plate: StyleBox = button.get_theme_stylebox(state)
		plate.content_margin_top = 3
		plate.content_margin_bottom = 17


func _lock_actions(locked: bool) -> void:
	for button: Button in _actions():
		button.disabled = locked


func rematch_unavailable() -> void:
	_configure_actions(false, false)
	_fit_panel_to_viewport()


func _can_activate(button: Button) -> bool:
	return button.is_visible_in_tree() and not button.disabled and not _blocked_presses.get(button, false)


func _leave_with(button: Button, request: Signal) -> void:
	if not _can_activate(button):
		return
	if not preload("res://scripts/ui/web_shell_bridge.gd").begin_match():
		return
	_lock_actions(true)
	AudioManager.play_ui("button_click")
	request.emit()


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


func _on_stats() -> void:
	if not _can_activate(stats_button):
		return
	AudioManager.play_ui("button_click")
	_show_details(not _details_open)
