extends CanvasLayer
## Everything on the screen that is not the deck: the pause card, the
## guide, and the way news reaches the notice row. The deck itself
## (scripts/ui/deck/) is created here.

signal surrender_requested()
signal save_and_exit_requested()
signal worker_order_undo_requested(record_id: int)
signal pause_requested()
signal resume_requested()
signal quit_to_menu_requested()
signal problem_report_requested()

const GAME_SPEEDS: Array[float] = [0.5, 1.0, 2.0, 3.0]
const SPEED_LABELS: Array[String] = ["0.5x", "1x", "2x", "3x"]
const PAUSE_MENU_WIDTH := 248.0
const SURRENDER_ASK_SECONDS := 3.0
## The second half of a double tap is not an answer.
const SURRENDER_GUARD_MSEC := 500
const WEB_SHELL := preload("res://scripts/ui/web_shell_bridge.gd")
const DISMISS_SHIELD := preload("res://scripts/ui/modal_dismiss_shield.gd")

enum UIModalState { NONE, PAUSE_MENU }
enum SecondarySurface { NONE, HELP }

## The touch controls.
var deck: ControlDeck = null
## (text, action, is it a hint) for everything the match announces, and for what is no longer true.
var notice_router: Callable = Callable()
var notice_retirer: Callable = Callable()

var _ui_modal_state: UIModalState = UIModalState.NONE
var _secondary_surface: SecondarySurface = SecondarySurface.NONE
var _secondary_dismissal_shield: Control = null
var _hotkey_panel: PanelContainer = null
var _world_safe_rect := Rect2()
var _layout_queued: bool = false

var _pause_overlay: ColorRect = null
var _speed_button: Button = null
var _game_speed_index: int = 1
var _save_status: Dictionary = {}
var _save_status_label: Label
var _save_exit_button: Button
var _surrender_button: Button = null
var _surrender_asked: bool = false
var _surrender_question: int = 0
var _surrender_asked_msec: int = 0

var _worker_undo_id: int = 0
var _sacred_site_status: Dictionary = {}
var _sacred_notice_format := ""


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	($Root as Control).theme = KingdomTheme.create_theme()
	_secondary_dismissal_shield = DISMISS_SHIELD.new()
	_secondary_dismissal_shield.name = "SecondaryDismissalShield"
	_secondary_dismissal_shield.z_index = 50
	add_child(_secondary_dismissal_shield)
	_secondary_dismissal_shield.connect("dismiss_requested", close_secondary_surface)
	deck = ControlDeck.new()
	$Root.add_child(deck)
	GameManager.game_state_changed.connect(_on_game_state_changed)
	get_viewport().size_changed.connect(_queue_mobile_layout_refresh)
	WEB_SHELL.watch_safe_area(self, _on_web_safe_area_changed)
	_apply_mobile_layout_for_current_viewport()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_SIZE_CHANGED, NOTIFICATION_APPLICATION_FOCUS_OUT] and is_node_ready():
		close_secondary_surface()
		if what == NOTIFICATION_WM_SIZE_CHANGED:
			_queue_mobile_layout_refresh()


func _on_web_safe_area_changed() -> void:
	# Reversing landscape can move the cutout without resizing the canvas.
	close_secondary_surface()
	_queue_mobile_layout_refresh()


func _queue_mobile_layout_refresh() -> void:
	if not is_node_ready() or _layout_queued:
		return
	_layout_queued = true
	call_deferred("_apply_mobile_layout_for_current_viewport")


func _apply_mobile_layout_for_current_viewport() -> void:
	_layout_queued = false
	if not is_inside_tree():
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))


func apply_mobile_layout(viewport_size: Vector2, safe_area: Rect2) -> void:
	_world_safe_rect = safe_area
	_layout_pause_menu(viewport_size, safe_area)
	deck.apply_layout(safe_area, Rect2(Vector2.ZERO, viewport_size))
	_layout_guide()


## Where the guide goes: under the notice row.
func _notice_area() -> Rect2:
	var notices: Rect2 = deck.geometry["notices"]
	var top: float = notices.end.y + 6.0
	return Rect2(notices.position.x, top, notices.size.x, _world_safe_rect.end.y - top)


func _get_safe_area_rect(viewport_size: Vector2) -> Rect2:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return viewport_rect
	# The full canvas renders beneath cutouts; only controls use CSS safe bounds.
	if OS.has_feature("web"):
		return WEB_SHELL.get_safe_area_rect(viewport_size)

	# DisplayServer reports safe areas in physical display coordinates, while
	# Control layout uses root-viewport coordinates.  These only happened to
	# match at the old 1280x720 desktop test size.  In a resized Web canvas (and
	# on HiDPI phones), mixing the two spaces creates phantom right/bottom
	# insets and pushes the HUD toward the middle of the screen.
	#
	# Desktop safe-area fallbacks describe the whole monitor/taskbar, not this
	# window, so only consume them on the platforms where the game owns the
	# display surface.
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
	var raw_safe_area := Rect2(Vector2(safe_rect_i.position), Vector2(safe_rect_i.size))
	return map_display_safe_area_to_viewport(raw_safe_area, display_rect, viewport_size)


static func map_display_safe_area_to_viewport(raw_safe_area: Rect2, display_rect: Rect2, viewport_size: Vector2) -> Rect2:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return viewport_rect
	if display_rect.size.x <= 0.0 or display_rect.size.y <= 0.0:
		return viewport_rect
	if raw_safe_area.size.x <= 0.0 or raw_safe_area.size.y <= 0.0:
		return viewport_rect

	var clipped_safe_area: Rect2 = raw_safe_area.intersection(display_rect)
	if not clipped_safe_area.has_area():
		return viewport_rect
	var display_to_viewport := Vector2(
		viewport_size.x / display_rect.size.x,
		viewport_size.y / display_rect.size.y
	)
	var mapped := Rect2(
		(clipped_safe_area.position - display_rect.position) * display_to_viewport,
		clipped_safe_area.size * display_to_viewport
	).intersection(viewport_rect)
	if not mapped.has_area():
		return viewport_rect
	return mapped


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if GameManager.current_state not in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]:
		return
	if event.is_action("cancel") and _secondary_surface == SecondarySurface.HELP:
		close_secondary_surface()
		get_viewport().set_input_as_handled()
		return
	# Main is pausable and cannot receive Escape while the match menu is open.
	# Settings consumes its own Back in _input, leaving this as the next layer.
	var menu_back: bool = event.is_action("cancel") and GameManager.current_state == GameManager.GameState.PAUSED
	if event.is_action("pause") or menu_back:
		if is_instance_valid(_pause_overlay) and _pause_overlay.has_node("SettingsPanel"):
			get_viewport().set_input_as_handled()
			return
		_on_pause_pressed()
		get_viewport().set_input_as_handled()
	elif GameManager.current_state == GameManager.GameState.PLAYING and event is InputEventKey and event.keycode == KEY_F2:
		_toggle_hotkey_panel()
		get_viewport().set_input_as_handled()


func _on_pause_pressed() -> void:
	AudioManager.play_ui("button_click")
	if GameManager.current_state == GameManager.GameState.PAUSED:
		resume_requested.emit()
	else:
		pause_requested.emit()


func _on_speed_pressed() -> void:
	if NetworkSession.is_network_match():
		return
	AudioManager.play_ui("button_click")
	_game_speed_index = (_game_speed_index + 1) % GAME_SPEEDS.size()
	var new_speed: float = GAME_SPEEDS[_game_speed_index]
	Engine.time_scale = new_speed
	if is_instance_valid(_speed_button):
		_speed_button.text = SPEED_LABELS[_game_speed_index]


func sync_speed_display(speed: float) -> void:
	for i in GAME_SPEEDS.size():
		if absf(GAME_SPEEDS[i] - speed) < 0.01:
			_game_speed_index = i
			if is_instance_valid(_speed_button):
				_speed_button.text = SPEED_LABELS[i]
			return


func _toggle_pause_overlay(shown: bool) -> void:
	if shown and _pause_overlay == null:
		_create_pause_overlay()
	if _pause_overlay == null:
		return
	_pause_overlay.visible = shown
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP if shown else Control.MOUSE_FILTER_IGNORE
	_ask_surrender(false)
	if not shown:
		return
	if not NetworkSession.is_client():
		(_pause_overlay.get_node("PauseMenu/PauseHelpLabel") as Label).text = GameManager.get_formatted_time() + ("" if DisplayServer.is_touchscreen_available() else " · Esc or P to resume")
	var plans := _pause_overlay.get_node("PauseMenu/PausePlans") as Label
	plans.text = plans_line(get_parent().named_rival() if get_parent().has_method("named_rival") else "")
	plans.visible = not plans.text.is_empty()
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_layout_pause_menu(viewport_size, _get_safe_area_rect(viewport_size))


## "You: Raiders, Guardians · Mason: Settlers", as far as it is known.
static func plans_line(rival: String) -> String:
	var parts := PackedStringArray()
	for player_id: int in 2:
		var plans: String = Plans.names(player_id)
		if not plans.is_empty():
			parts.append("%s: %s" % ["You" if player_id == 0 else (rival if rival != "" else "Rival"), plans])
	return " · ".join(parts)


func _create_pause_overlay() -> void:
	var online: bool = NetworkSession.is_client()
	_speed_button = null
	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.color = Color(KingdomTheme.INK, 0.78)
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_overlay.z_index = 100
	var root_theme: Theme = ($Root as Control).theme

	var vbox := VBoxContainer.new()
	vbox.name = "PauseMenu"
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.set_anchors_preset(Control.PRESET_TOP_LEFT)
	vbox.custom_minimum_size = Vector2(PAUSE_MENU_WIDTH, 0)
	vbox.process_mode = Node.PROCESS_MODE_ALWAYS

	var title := Label.new()
	title.name = "PauseTitle"
	title.text = "Match running" if online else "Paused"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	KingdomTheme.apply_heading(title, 26)
	title.add_theme_font_override("font", KingdomTheme.FONT_HEADING)
	vbox.add_child(title)

	var pause_help := Label.new()
	pause_help.name = "PauseHelpLabel"
	pause_help.text = "Still running · leaving forfeits" if online else ""
	pause_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_help.custom_minimum_size = Vector2(PAUSE_MENU_WIDTH, 16)
	pause_help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pause_help.clip_text = true
	pause_help.add_theme_font_size_override("font_size", 12)
	pause_help.add_theme_color_override("font_color", KingdomTheme.AMBER)
	vbox.add_child(pause_help)
	var plans := Label.new()
	plans.name = "PausePlans"
	plans.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plans.add_theme_font_size_override("font_size", 12)
	plans.add_theme_color_override("font_color", KingdomTheme.MUTED)
	vbox.add_child(plans)

	var resume_btn := Button.new()
	resume_btn.name = "ResumeButton"
	resume_btn.theme = root_theme
	resume_btn.custom_minimum_size = Vector2(PAUSE_MENU_WIDTH, 50)
	resume_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume_btn.process_mode = Node.PROCESS_MODE_ALWAYS
	resume_btn.pressed.connect(func() -> void:
		resume_requested.emit()
	)
	vbox.add_child(resume_btn)
	KingdomTheme.apply_primary(resume_btn)
	CommandIcons.apply(resume_btn, "resume", "Return to match [Esc / P]", "Back to battle" if online else "Resume")
	resume_btn.add_theme_font_size_override("font_size", 18)
	FieldStyle.soften(resume_btn, 24)
	if not online:
		_save_exit_button = Button.new()
		_save_exit_button.name = "SaveAndExitButton"
		_save_exit_button.theme = root_theme
		var solo_speed: bool = not NetworkSession.is_network_match()
		_save_exit_button.custom_minimum_size = Vector2(PAUSE_MENU_WIDTH - (56.0 if solo_speed else 0.0), 48)
		_save_exit_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_save_exit_button.pressed.connect(func() -> void: save_and_exit_requested.emit())
		if solo_speed:
			# Game speed sits beside Save & exit on the pause card rather than
			# as a permanent pill on the field (single player only).
			var exit_row := HBoxContainer.new()
			exit_row.name = "ExitSpeedRow"
			exit_row.alignment = BoxContainer.ALIGNMENT_CENTER
			exit_row.add_theme_constant_override("separation", 8)
			vbox.add_child(exit_row)
			exit_row.add_child(_save_exit_button)
			_speed_button = Button.new()
			_speed_button.name = "SpeedButton"
			_speed_button.theme = root_theme
			_speed_button.text = SPEED_LABELS[_game_speed_index]
			_speed_button.custom_minimum_size = Vector2(48, 48)
			_speed_button.focus_mode = Control.FOCUS_NONE
			_speed_button.process_mode = Node.PROCESS_MODE_ALWAYS
			_speed_button.tooltip_text = "Game speed: tap to cycle"
			_speed_button.accessibility_name = _speed_button.tooltip_text
			_speed_button.pressed.connect(_on_speed_pressed)
			exit_row.add_child(_speed_button)
			KingdomTheme.apply_secondary(_speed_button)
			FieldStyle.soften(_speed_button, 24, true)
		else:
			vbox.add_child(_save_exit_button)
		CommandIcons.apply(_save_exit_button, "back", "Save the match and return to the menu", "Save & exit")
		FieldStyle.soften(_save_exit_button, 24, true)
		_save_status_label = Label.new()
		_save_status_label.name = "SavedStatus"
		_save_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_save_status_label.custom_minimum_size.x = PAUSE_MENU_WIDTH
		_save_status_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_save_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_save_status_label.add_theme_font_size_override("font_size", 11)
		_save_status_label.add_theme_color_override("font_color", KingdomTheme.MUTED)
		vbox.add_child(_save_status_label)
		set_save_status(_save_status)

	# Small round tools under the two big choices: an icon and one word each.
	var utility_row := HBoxContainer.new()
	utility_row.name = "UtilityRow"
	utility_row.alignment = BoxContainer.ALIGNMENT_CENTER
	utility_row.add_theme_constant_override("separation", 8)
	vbox.add_child(utility_row)
	var sound_btn := _pause_tool("SettingsButton", "settings", "Settings: sound, controls and display", "Settings")
	sound_btn.pressed.connect(func() -> void:
		var settings: Node = load("res://scripts/ui/settings_panel.gd").open(_pause_overlay, true)
		# Settings restores the browser buttons on close; the pause card keeps
		# them hidden (see main._on_game_state_changed).
		if settings != null and settings.has_signal("closed") and not settings.is_connected("closed", _hide_web_tools_while_paused):
			settings.connect("closed", _hide_web_tools_while_paused)
	)
	utility_row.add_child(sound_btn)
	var guide_btn := _pause_tool("FieldGuideButton", "info", "Guide: how to play", "Guide")
	guide_btn.pressed.connect(func() -> void: _set_secondary_surface(SecondarySurface.HELP))
	utility_row.add_child(guide_btn)
	var report_btn := _pause_tool("ReportProblemButton", "queue", "Report a problem", "Report")
	report_btn.pressed.connect(func() -> void: problem_report_requested.emit())
	utility_row.add_child(report_btn)
	var departure_row := HBoxContainer.new()
	departure_row.name = "DepartureRow"
	departure_row.alignment = BoxContainer.ALIGNMENT_CENTER
	departure_row.add_theme_constant_override("separation", 8)
	utility_row.add_sibling(departure_row)
	_surrender_button = Button.new()
	_surrender_button.name = "SurrenderButton"
	_surrender_button.theme = root_theme
	_surrender_button.custom_minimum_size = Vector2((PAUSE_MENU_WIDTH - 8.0) * 0.5, 48)
	_surrender_button.focus_mode = Control.FOCUS_NONE
	_surrender_button.process_mode = Node.PROCESS_MODE_ALWAYS
	_surrender_button.add_theme_font_size_override("font_size", 13)
	_surrender_button.pressed.connect(_on_surrender_pressed)
	FieldStyle.soften(_surrender_button, 24, true)
	departure_row.add_child(_surrender_button)
	_ask_surrender(false)
	if online:
		# Online, Lessons give way to leaving the match.
		var quit_btn := Button.new()
		quit_btn.name = "QuitButton"
		quit_btn.text = "Leave match"
		quit_btn.custom_minimum_size = _surrender_button.custom_minimum_size
		quit_btn.add_theme_font_size_override("font_size", 14)
		quit_btn.add_theme_color_override("font_color", KingdomTheme.RUST)
		quit_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		quit_btn.process_mode = Node.PROCESS_MODE_ALWAYS
		quit_btn.pressed.connect(func() -> void:
			if quit_btn.disabled:
				return
			quit_btn.disabled = true
			quit_to_menu_requested.emit()
		)
		departure_row.add_child(quit_btn)

	var frame := Panel.new()
	frame.name = "PauseFrame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame_style := FieldStyle.surface(22)
	frame_style.border_width_top = 2
	frame_style.border_color = Color(KingdomTheme.GOLD, 0.55)
	frame_style.shadow_size = 18
	frame_style.shadow_color = Color(0, 0, 0, 0.35)
	frame.add_theme_stylebox_override("panel", frame_style)
	_pause_overlay.add_child(frame)
	# The kingdom's little village sits beside the choices when there is room.
	var art := Control.new()
	art.name = "PauseArt"
	art.set_script(load("res://scripts/ui/menu_diorama.gd"))
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(art)
	var crest := TextureRect.new()
	crest.name = "PauseCrest"
	crest.texture = load("res://assets/ui/pocket_kingdoms_crest.svg")
	crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(crest)
	_pause_overlay.add_child(vbox)
	vbox.minimum_size_changed.connect(func() -> void:
		if not is_inside_tree():
			return
		var current_size: Vector2 = get_viewport().get_visible_rect().size
		_layout_pause_menu(current_size, _get_safe_area_rect(current_size))
	, CONNECT_DEFERRED)
	get_node("Root").add_child(_pause_overlay)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_layout_pause_menu(viewport_size, _get_safe_area_rect(viewport_size))


## The first tap asks, a second one within SURRENDER_ASK_SECONDS gives up.
func _on_surrender_pressed() -> void:
	if not _surrender_asked:
		_ask_surrender(true)
		var question: int = _surrender_question
		get_tree().create_timer(SURRENDER_ASK_SECONDS, true, false, true).timeout.connect(func() -> void:
			if question == _surrender_question:
				_ask_surrender(false))
		return
	if Time.get_ticks_msec() - _surrender_asked_msec < SURRENDER_GUARD_MSEC:
		return
	_ask_surrender(false)
	surrender_requested.emit()


func _ask_surrender(asked: bool) -> void:
	_surrender_asked = asked
	_surrender_question += 1
	_surrender_asked_msec = Time.get_ticks_msec()
	_surrender_button.text = "Sure? Surrender" if asked else "Surrender"
	_surrender_button.accessibility_name = "Tap again to give up this match" if asked else "Surrender: give up this match"
	_surrender_button.add_theme_color_override("font_color", KingdomTheme.GOLD if asked else KingdomTheme.RUST.lightened(0.25))


func _hide_web_tools_while_paused() -> void:
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		WEB_SHELL.set_controls_visible(false)


func _pause_tool(node_name: String, icon: String, accessible: String, caption: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.theme = ($Root as Control).theme
	# Four tools share the card's width (4 x 56 + 3 x 8 = PAUSE_MENU_WIDTH).
	button.custom_minimum_size = Vector2(56, 52)
	button.focus_mode = Control.FOCUS_NONE
	button.process_mode = Node.PROCESS_MODE_ALWAYS
	CommandIcons.apply_labeled(button, icon, accessible, caption)
	if button.icon == null:
		button.icon = load("res://assets/ui/icons/%s.svg" % icon)
	button.add_theme_font_size_override("font_size", 11)
	FieldStyle.soften(button, 18, true)
	return button


func set_save_status(status: Dictionary) -> void:
	_save_status = status.duplicate()
	if is_instance_valid(_save_exit_button): _save_exit_button.disabled = str(status.get("state", "")) in ["saving", "pending"]
	if is_instance_valid(_save_status_label):
		var state: String = str(status.get("state", ""))
		var failed: bool = state in ["error", "failed"]
		var reason: String = str(status.get("error", "")).strip_edges()
		_save_status_label.text = (reason if not reason.is_empty() else "Save failed. Keep the game open and retry.") if failed else "Saving…" if state in ["saving", "pending"] else "Saved" if state in ["saved", "durable"] else ""
		_save_status_label.tooltip_text = reason
		var menu := _save_status_label.get_parent() as VBoxContainer
		if menu:
			menu.add_theme_constant_override("separation", 4 if failed else 6)


func _layout_pause_menu(viewport_size: Vector2, safe_area: Rect2) -> void:
	if _pause_overlay == null:
		return
	var pause_menu: Control = _pause_overlay.get_node_or_null("PauseMenu")
	if pause_menu == null:
		return
	var safe_bounds: Rect2 = safe_area.intersection(Rect2(Vector2.ZERO, viewport_size))
	if not safe_bounds.has_area():
		safe_bounds = Rect2(Vector2.ZERO, viewport_size)
	# The browser's Updates / Full screen buttons are hidden while paused in a
	# match, so the card always centres in the safe area.
	var available_size := Vector2(maxf(200.0, safe_bounds.size.x - 16.0), maxf(200.0, safe_bounds.size.y - 16.0))
	pause_menu.add_theme_constant_override("separation", 6)
	var desired_size: Vector2 = pause_menu.get_combined_minimum_size()
	# The frame stands 14 outside of the menu on both sides.
	if desired_size.y + 40.0 > safe_bounds.size.y:
		pause_menu.add_theme_constant_override("separation", 3)
		desired_size = pause_menu.get_combined_minimum_size()
	desired_size.x = minf(maxf(250.0, desired_size.x), available_size.x)
	desired_size.y = minf(desired_size.y, available_size.y)
	pause_menu.size = desired_size
	var art := _pause_overlay.get_node_or_null("PauseArt") as Control
	var crest := _pause_overlay.get_node_or_null("PauseCrest") as Control
	# Landscape phones get a two-part card: the village on the left, choices on
	# the right. Narrow screens keep the choices alone.
	var art_width: float = clampf(desired_size.y * 0.72, 170.0, 230.0)
	var show_art: bool = available_size.x >= desired_size.x + art_width + 72.0
	var card_width: float = desired_size.x + (art_width + 24.0 if show_art else 0.0)
	var card_left: float = safe_bounds.position.x + (safe_bounds.size.x - card_width) * 0.5
	pause_menu.position = Vector2(card_left + (art_width + 24.0 if show_art else 0.0), maxf(safe_bounds.position.y + (safe_bounds.size.y - desired_size.y) * 0.5, minf(18.0, (viewport_size.y - desired_size.y) * 0.5)))
	if art:
		art.visible = show_art
		var art_height: float = minf(desired_size.y - 52.0, art_width * 0.92)
		art.size = Vector2(art_width, maxf(80.0, art_height))
		art.position = Vector2(card_left, pause_menu.position.y + 52.0 + (desired_size.y - 52.0 - art.size.y) * 0.5)
	if crest:
		crest.visible = show_art
		crest.size = Vector2(40, 40)
		crest.position = Vector2(card_left + art_width * 0.5 - 20.0, pause_menu.position.y + 4.0)
	var frame := _pause_overlay.get_node_or_null("PauseFrame") as Control
	if frame:
		var inner := Rect2(Vector2(card_left, pause_menu.position.y), Vector2(card_width, desired_size.y))
		var margin := Vector2(minf(20.0, maxf(0.0, (viewport_size.x - inner.size.x) * 0.5 - 2.0)), minf(14.0, maxf(0.0, (viewport_size.y - inner.size.y) * 0.5 - 2.0)))
		frame.position = inner.position - margin
		frame.size = inner.size + margin * 2.0


func set_ui_modal_state(state: UIModalState) -> void:
	if state == _ui_modal_state:
		return
	_ui_modal_state = state
	close_secondary_surface()
	var paused: bool = state == UIModalState.PAUSE_MENU
	_toggle_pause_overlay(paused)
	if paused:
		deck.cancel_presses()
	_apply_mobile_layout_for_current_viewport()


func get_world_safe_rect() -> Rect2:
	return _world_safe_rect if _world_safe_rect.has_area() else get_viewport().get_visible_rect()


## What lies over the map, for framing the camera.
func get_world_occlusion_rects() -> Array[Rect2]:
	var obstacles: Array[Rect2] = deck.get_occlusion_rects()
	if _hotkey_panel != null and _hotkey_panel.is_visible_in_tree():
		obstacles.append(_hotkey_panel.get_global_rect())
	return obstacles


func _on_game_state_changed(new_state: int) -> void:
	if new_state in [GameManager.GameState.GAME_OVER, GameManager.GameState.MENU]:
		close_secondary_surface()
	elif new_state == GameManager.GameState.PAUSED:
		set_ui_modal_state(UIModalState.PAUSE_MENU)
	else:
		set_ui_modal_state(UIModalState.NONE)


## A new or restored match.
func refresh_match_state() -> void:
	_queue_mobile_layout_refresh()


## News for the notice row. An offer (`keep_while`) waits while the player
## watches a fight, unless it belongs to one (`in_fight`).
func show_notification(text: String, _color: Color = Color.WHITE, _duration: float = 0.0, action: Callable = Callable(), _priority: int = -1, keep_while: Callable = Callable(), in_fight: bool = false) -> void:
	if notice_router.is_valid():
		notice_router.call(text, action, keep_while.is_valid() and not in_fight)


## A tip: it waits while the player watches a fight.
func show_hint(text: String, _color: Color = Color.WHITE, _duration: float = 0.0, action: Callable = Callable(), _keep_while: Callable = Callable()) -> void:
	if notice_router.is_valid():
		notice_router.call(text, action, true)


## What this said is no longer true.
func dismiss_notification(text: String) -> void:
	if notice_retirer.is_valid():
		notice_retirer.call(text)


func _create_hotkey_panel() -> void:
	_hotkey_panel = PanelContainer.new()
	_hotkey_panel.theme = ($Root as Control).theme
	_hotkey_panel.add_theme_stylebox_override("panel", FieldStyle.surface(16))
	_hotkey_panel.visible = false
	_hotkey_panel.process_mode = Node.PROCESS_MODE_ALWAYS

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "Guide"
	KingdomTheme.apply_heading(title, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(title)
	vbox.add_child(ButtonLegend.new())
	vbox.add_child(PlaceLegend.new())
	for entry: Array in preload("res://scripts/ui/field_guide.gd").entries():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.custom_minimum_size.y = 48
		var glyph := TextureRect.new()
		glyph.texture = CommandIcons.get_icon(entry[0])
		glyph.custom_minimum_size = Vector2(26, 26)
		glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(glyph)
		var words := VBoxContainer.new()
		words.add_theme_constant_override("separation", 0)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(words)
		var heading := Label.new()
		heading.text = entry[1]
		heading.add_theme_font_size_override("font_size", 15)
		heading.add_theme_color_override("font_color", KingdomTheme.GOLD)
		words.add_child(heading)
		var explanation := Label.new()
		explanation.text = entry[2]
		explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		explanation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		explanation.add_theme_font_size_override("font_size", 13)
		words.add_child(explanation)
		vbox.add_child(row)
	var keyboard := VBoxContainer.new()
	keyboard.name = "Keyboard"
	keyboard.visible = not DisplayServer.is_touchscreen_available()
	vbox.add_child(keyboard)
	var keyboard_heading := Label.new()
	keyboard_heading.text = "Keyboard shortcuts [F2]"
	KingdomTheme.apply_eyebrow(keyboard_heading)
	keyboard.add_child(keyboard_heading)

	var hotkeys: Array = [
		["Q", "Train the selected building's first unit"],
		["B", "Open or close Build"],
		["H", "Select the Town Center"],
		["M", "Select all fighters"],
		["F", "Look at your army"],
		["Space", "Look at the selection"],
		[".", "Next idle villager"],
		["R", "Patrol, then click the ground"],
		["T", "Stop"],
		["Del", "Demolish the selected building"],
		["Ctrl+A", "Select all your units"],
		["Ctrl+0-9", "Save a group"],
		["0-9", "Pick a group. Twice: look at it"],
		["+/-", "Game speed (0.5x-3x)"],
		["P", "Pause / Resume"],
		["Esc", "Back / Deselect / Match menu"],
	]

	for pair in hotkeys:
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		var key_lbl := Label.new()
		key_lbl.text = pair[0]
		key_lbl.custom_minimum_size = Vector2(80, 0)
		key_lbl.add_theme_font_size_override("font_size", 13)
		key_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
		hbox.add_child(key_lbl)
		var desc_lbl := Label.new()
		desc_lbl.text = pair[1]
		desc_lbl.add_theme_font_size_override("font_size", 13)
		hbox.add_child(desc_lbl)
		keyboard.add_child(hbox)

	var margin := MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 10)
	var outer := VBoxContainer.new()
	margin.add_child(outer)
	var guide_header := HBoxContainer.new()
	outer.add_child(guide_header)
	title.reparent(guide_header)
	var close_button := Button.new()
	close_button.name = "CloseFieldGuide"
	close_button.theme = ($Root as Control).theme
	CommandIcons.apply(close_button, "close", "Close field guide")
	close_button.custom_minimum_size = Vector2(48, 48)
	close_button.pressed.connect(close_secondary_surface)
	guide_header.add_child(close_button)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_force_pass_scroll_events = false
	outer.add_child(scroll)
	scroll.add_child(vbox)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hotkey_panel.add_child(margin)
	add_child(_hotkey_panel)


func _toggle_hotkey_panel() -> void:
	_set_secondary_surface(SecondarySurface.NONE if _secondary_surface == SecondarySurface.HELP else SecondarySurface.HELP)


## A notice belongs to one phase and owner. Use the same public status as
## the chip, including on replicas where no local capture signal fires.
func show_sacred_notice(message: String, color: Color, action: Callable = Callable()) -> void:
	if not _sacred_notice_format.is_empty():
		dismiss_notification(_sacred_notice_text(_sacred_site_status))
	_sacred_notice_format = message
	show_notification(_sacred_notice_text(_sacred_site_status), color, 0.0, action)


func _sacred_notice_text(status: Dictionary) -> String:
	return _sacred_notice_format.replace("%s", _sacred_clock(float(status.get("remaining", 0.0))))


func _refresh_sacred_notice(status: Dictionary) -> void:
	if _sacred_notice_format.is_empty():
		return
	if status.get("phase") != _sacred_site_status.get("phase") or status.get("owner") != _sacred_site_status.get("owner") \
			or status.get("match_mode") != _sacred_site_status.get("match_mode") or float(status.get("remaining", 0.0)) <= 0.0:
		dismiss_notification(_sacred_notice_text(_sacred_site_status))
		_sacred_notice_format = ""


func update_sacred_site_status(status: Dictionary) -> void:
	_refresh_sacred_notice(status)
	_sacred_site_status = status.duplicate()


func _sacred_clock(seconds: float) -> String:
	var whole_seconds: int = maxi(0, ceili(seconds))
	return "%d:%02d" % [int(whole_seconds / 60.0), whole_seconds % 60]


func get_secondary_surface_name() -> String:
	return SecondarySurface.keys()[_secondary_surface].to_lower()


func close_secondary_surface() -> bool:
	var had_surface: bool = _secondary_surface != SecondarySurface.NONE
	_set_secondary_surface(SecondarySurface.NONE)
	return had_surface


func _set_secondary_surface(surface: SecondarySurface) -> void:
	_secondary_surface = surface
	var guide_open: bool = surface == SecondarySurface.HELP
	if guide_open:
		if _hotkey_panel == null:
			_create_hotkey_panel()
			_layout_guide()
		# Hit testing follows tree order: the shield, then the guide above it.
		move_child(_secondary_dismissal_shield, -1)
		move_child(_hotkey_panel, -1)
		_hotkey_panel.z_index = 120 if _ui_modal_state == UIModalState.PAUSE_MENU else 60
	if _hotkey_panel != null:
		_hotkey_panel.visible = guide_open
	_secondary_dismissal_shield.call("set_active", guide_open)


func _layout_guide() -> void:
	if _hotkey_panel == null:
		return
	var area: Rect2 = _notice_area()
	_hotkey_panel.size = Vector2(minf(440.0, _world_safe_rect.size.x - 24.0), minf(300.0, area.size.y - 16.0))
	_hotkey_panel.position = Vector2(_world_safe_rect.get_center().x - _hotkey_panel.size.x * 0.5, area.position.y + (area.size.y - _hotkey_panel.size.y) * 0.5)


func set_worker_order_undo(status: Dictionary) -> void:
	var new_id: int = int(status.get("id", 0))
	var count: int = int(status.get("count", 0))
	if new_id <= 0 or count <= 0:
		deck.undo.remove(&"workers")
	elif new_id != _worker_undo_id:
		deck.undo.push("%d moved" % count, float(status.get("remaining_ms", 0)) / 1000.0, worker_order_undo_requested.emit.bind(new_id), &"workers")
	_worker_undo_id = new_id


## The place on the field under a point of the small map, else INF.
func get_minimap_world(point: Vector2) -> Vector2:
	return (deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap).world_at(point)


func update_minimap(grid: Array, player_units: Array, enemy_units: Array, player_buildings: Array, enemy_buildings: Array, fog: Node, shrines: Array) -> void:
	(deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap).show_field(grid, fog.fog_grid if fog != null else [], player_units, enemy_units, player_buildings, enemy_buildings, shrines, _sacred_marker_color())


func _sacred_marker_color() -> Color:
	var owner_id: int = int(_sacred_site_status.get("owner", -1))
	if str(_sacred_site_status.get("phase", "neutral")) in ["contested", "neutralizing"] or owner_id == 1:
		return KingdomTheme.RUST
	return KingdomTheme.TEAL if owner_id == 0 else KingdomTheme.PARCHMENT


## The Build key.
func _on_build_menu_pressed() -> void:
	if _ui_modal_state == UIModalState.NONE:
		deck.toggle_bar(&"build")
