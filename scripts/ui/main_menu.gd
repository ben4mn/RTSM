extends Control
## A small war table: clear play intent, a visible match draft and optional detail.

const THEME := preload("res://scripts/ui/kingdom_theme.gd")
const DIORAMA := preload("res://scripts/ui/menu_diorama.gd")
const MAP_PREVIEW := preload("res://scripts/ui/map_preview.gd")
const BANNER := preload("res://scripts/ui/kingdom_banner.gd")
const RIVAL_PLAN := preload("res://scripts/ai/rival_plan.gd")
const WEB_SHELL_BRIDGE := preload("res://scripts/ui/web_shell_bridge.gd")
const HOME_NOTE := "English · French · Mongols\nSolo against AI · Friends or quick match"
const OUTDATED_SAVE_NOTE := "Your saved solo battle is from an older version\nand can't be resumed. Start a new one."
const INK := Color("1d302c")
const IVORY := Color("f4eddd")
const MUTED := Color("bec9b8")
const GOLD := Color("e8bf77")
const TEAL := Color("b1ceb4")
const BORDER := Color("617467")
const SOLO_RECORDS := preload("res://scripts/managers/solo_records.gd")
const MATCH_STORY := preload("res://scripts/main/match_story.gd")
const DIFFICULTY_NAMES: Array[String] = ["Easy", "Medium", "Hard"]
const DIFFICULTY_DESCRIPTIONS: Array[String] = ["Time to build. Light pressure.", "Regular raids. Balanced pressure.", "Early raids. Relentless pressure."]
const MAP_TRAITS: Array[String] = ["Room to manoeuvre", "Control the crossings", "Find the side routes", "Raid around the lakes", "Contest the central gold"]
# Expanded cards, tabs, header and footer need 545px with the current fonts.
# Leave a little rounding headroom inside the frame, after safe areas and chrome.
const EXPANDED_LAYOUT_MIN_HEIGHT: float = 560.0
## From this frame on, kingdoms and map styles stand open on the setup page
## itself: an opened folding phone, a tablet, a desktop window.
const OPEN_LAYOUT_MIN_SIZE := Vector2(700.0, 520.0)

@export var main_menu_diagnostics: Dictionary = {}
var _shared_settings: Control
var _civilization_picker: Control
var _civilization_button: Button
var _civilization_name: Label
var _civilization_line: Label
var _civilization_picture: Control
var _civilization_change: Label
var _kingdom_heading: Label
var _kingdoms: VBoxContainer
var _kingdom_cards: Array[Button] = []
var _kingdom_signature: Label
var _kingdom_facts: Label
var _abilities_button: Button
var _room_civilizations: Label
var _active_safe_area := Rect2()
var _compact_layout: bool = false
var _open_layout: bool = false
var _screen: String = "home"
var _mode: String = "solo"
var _selected_difficulty: int = 0
var _selected_population_limit: int = SkirmishData.DEFAULT_POPULATION_LIMIT
var _network_search_active: bool = false
var _room_waiting: bool = false
var _web_update_safe: bool = false
var _session: Node
var _transition: Tween
var _root_margin: MarginContainer
var _frame_rect := Rect2()
var _frame_reflow_queued: bool = false
var _shell: VBoxContainer
var _header: HBoxContainer
var _browser_header_space: Control
var _browser_header_enabled: bool = false
var _page_title: Label
var _back_button: Button
var settings_button: Button
var _home: BoxContainer
var _hero: VBoxContainer
var _home_eyebrow: Label
var title_label: Label
var _brand_logo: TextureRect
var promise_label: Label
var _hero_art: Control
var _home_actions: VBoxContainer
var _home_intro: Label
var _home_note: Label
## Said once when the game closed before the results card opened.
var _missed_result: String = ""
var _new_game_button: Button
var _resume_button: Button
var _save_service: Node
var _online_button: Button
var _setup: VBoxContainer
var _tabs: HBoxContainer
var _solo_tab: Button
var _online_tab: Button
var _columns: BoxContainer
var _map_scroll: ScrollContainer
var _map_panel: VBoxContainer
var _map_cards: GridContainer
var _map_picker_expanded: bool = false
var _map_choice_button: Button
var _selected_map_preview: Control
var _selected_map_name: Label
var _selected_map_detail: Label
var _map_disclosure: Control
var _map_buttons: Array[Button] = []
var _map_previews: Array[Control] = []
var _map_names: Array[Label] = []
var _map_badges: Array[Label] = []
var map_summary_label: Label
var _map_heading: Label
var _options_panel: PanelContainer
var _options_scroll: ScrollContainer
var _options_body: VBoxContainer
var _solo_options: VBoxContainer
var _solo_choices: BoxContainer
var _multiplayer_options: VBoxContainer
var _ways_in: BoxContainer
var _difficulty_row: HBoxContainer
var _difficulty_buttons: Array[Button] = []
var difficulty_option: OptionButton
var difficulty_description: Label
var guided_opening_toggle: CheckButton
var _population_buttons: Array[Button] = []
var _population_migration_note: Label
var _rules_option: OptionButton
var _rival_option: OptionButton
var _rival_gap: Control
var _rules_description: Label
var _advanced_button: Button
var _advanced_options: VBoxContainer
var _advanced_overlay: ColorRect
var _advanced_card: PanelContainer
var _advanced_focus_modes: Dictionary = {}
var _advanced_previous_focus: Control
var seed_input: LineEdit
var random_seed_button: Button
var _host_button: Button
var _join_input: LineEdit
var _join_button: Button
var _quick_match_button: Button
var _room_details: VBoxContainer
var _room_facts: BoxContainer
var _room_code: Label
var _room_players: Label
var _network_status: Label
var _footer: HBoxContainer
var _selection_summary: Label
var start_button: Button
var _leave_button: Button


func _ready() -> void:
	GameManager.set_state(GameManager.GameState.MENU)
	theme = _create_menu_theme()
	_selected_difficulty = clampi(GameManager.selected_difficulty, 0, 2)
	_selected_population_limit = GameManager.selected_population_limit
	_session = get_node_or_null("/root/NetworkSession")
	_save_service = get_node_or_null("/root/SoloSave")
	var missed: Dictionary = SOLO_RECORDS.take_unseen()
	if not missed.is_empty():
		_missed_result = "Last match: %s in %s" % ["victory" if missed.won else "defeat", MATCH_STORY.clock(missed.seconds)]
	_build_interface()
	if _save_service != null and _save_service.has_signal("save_changed"):
		_save_service.connect("save_changed", _on_solo_save_changed)
	_refresh_resume()
	if _session != null:
		_session.connect("status_changed", _on_network_status_changed)
		if _session.has_signal("room_changed"):
			_session.connect("room_changed", _on_room_changed)
		_on_network_status_changed(str(_session.get("state")), str(_session.get("status_text")))
	_refresh_selection()
	_show_screen("home")
	if GameManager.has_meta("open_new_game"):
		var requested_mode: String = str(GameManager.get_meta("open_new_game"))
		GameManager.remove_meta("open_new_game")
		_open_new_game("multiplayer" if requested_mode == "multiplayer" else "solo")
	get_viewport().size_changed.connect(_refresh_responsive_layout)
	WEB_SHELL_BRIDGE.watch_safe_area(self, _refresh_responsive_layout)
	WEB_SHELL_BRIDGE.set_controls_visible(true)
	_refresh_web_update_safety()
	call_deferred("_refresh_responsive_layout")
	preload("res://scripts/managers/dev_hooks.gd").menu_ready(self)  # Inert outside localhost ?dev=1 sessions.


func _exit_tree() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.PocketWebShell && window.PocketWebShell.clearMenuHeader && window.PocketWebShell.clearMenuHeader();", true)
	WEB_SHELL_BRIDGE.set_update_safe(false)
	WEB_SHELL_BRIDGE.set_controls_visible(false)


func _input(event: InputEvent) -> void:
	if is_instance_valid(_shared_settings) or is_instance_valid(_civilization_picker):
		return
	if event.is_action_pressed("cancel") and _screen != "home":
		_on_back_pressed()
		get_viewport().set_input_as_handled()


func _build_interface() -> void:
	var background := ColorRect.new()
	background.name = "Background"
	background.color = INK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var atmosphere := Control.new()
	atmosphere.name = "WarTableAtmosphere"
	atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atmosphere.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atmosphere.draw.connect(func() -> void:
		var canvas: Vector2 = atmosphere.size
		atmosphere.draw_circle(Vector2(canvas.x * 0.24, canvas.y * 0.54), canvas.y * 0.56, Color("223b32"))
		atmosphere.draw_arc(Vector2(canvas.x * 0.24, canvas.y * 0.54), canvas.y * 0.47, 0, TAU, 100, Color("3b5140"), 1.0, true)
		atmosphere.draw_line(Vector2(22, canvas.y - 20), Vector2(canvas.x - 22, canvas.y - 20), Color("405341"), 1.0, true)
	)
	atmosphere.resized.connect(atmosphere.queue_redraw)
	add_child(atmosphere)
	_root_margin = MarginContainer.new()
	_root_margin.name = "MenuFrame"
	add_child(_root_margin)
	_root_margin.minimum_size_changed.connect(_queue_frame_reflow)
	_shell = VBoxContainer.new()
	_shell.add_theme_constant_override("separation", 14)
	_root_margin.add_child(_shell)
	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 16)
	_shell.add_child(_header)
	_back_button = _button("Back", "BackButton", _on_back_pressed)
	_back_button.icon = load("res://assets/ui/icons/back.svg")
	_back_button.add_theme_constant_override("icon_max_width", 18)
	_header.add_child(_back_button)
	_page_title = _label("POCKET KINGDOMS", 22)
	THEME.apply_title(_page_title)
	_page_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_page_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.add_child(_page_title)
	_browser_header_space = Control.new()
	_browser_header_space.name = "BrowserHeaderSpace"
	_browser_header_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_browser_header_space.visible = false
	_header.add_child(_browser_header_space)
	settings_button = _button("Settings", "SettingsButton", _on_settings_pressed)
	THEME.apply_icon_button(settings_button, load("res://assets/ui/icons/settings.svg"), "Settings")
	_apply_pill(_back_button)
	_header.add_child(settings_button)
	var rule := HSeparator.new()
	var rule_style := StyleBoxLine.new()
	rule_style.color = BORDER
	rule_style.thickness = 1
	rule.add_theme_stylebox_override("separator", rule_style)
	_shell.add_child(rule)
	_build_home()
	_build_setup()
	_footer = HBoxContainer.new()
	_footer.name = "GameFooter"
	_footer.add_theme_constant_override("separation", 12)
	_shell.add_child(_footer)
	_selection_summary = _label("", 15, true)
	THEME.apply_note(_selection_summary)
	_selection_summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_selection_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(_selection_summary)
	_leave_button = _button("Leave room", "LeaveRoomButton", _leave_room)
	_footer.add_child(_leave_button)
	start_button = _button("Start game", "StartButton", _on_start_pressed)
	start_button.custom_minimum_size.x = 184
	_apply_primary(start_button)
	_footer.add_child(start_button)


func _build_home() -> void:
	_home = BoxContainer.new()
	_home.name = "Home"
	_home.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_home.add_theme_constant_override("separation", 48)
	_shell.add_child(_home)
	_hero = VBoxContainer.new()
	_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero.add_theme_constant_override("separation", 6)
	_home.add_child(_hero)
	_home_eyebrow = _label("YOUR NEXT GREAT LITTLE CONQUEST", 12)
	THEME.apply_eyebrow(_home_eyebrow)
	_hero.add_child(_home_eyebrow)
	title_label = _label("Pocket\nKingdoms", 52)
	_apply_heading(title_label, 52)
	_hero.add_child(title_label)
	title_label.visible = false
	_brand_logo = TextureRect.new()
	_brand_logo.name = "KingdomWordmark"
	_brand_logo.texture = preload("res://assets/ui/pocket_kingdoms_logo.svg")
	_brand_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_brand_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_brand_logo.custom_minimum_size.y = 138
	_brand_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero.add_child(_brand_logo)
	_hero_art = Control.new()
	_hero_art.set_script(DIORAMA)
	_hero_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hero_art.clip_contents = true
	_hero.add_child(_hero_art)
	_home_actions = VBoxContainer.new()
	_home_actions.name = "HomeActions"
	_home_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_home_actions.custom_minimum_size.x = 290
	_home_actions.add_theme_constant_override("separation", 12)
	_home.add_child(_home_actions)
	promise_label = _label("Your kingdom\nawaits.", 28)
	THEME.apply_title(promise_label, 28)
	_home_actions.add_child(promise_label)
	_home_intro = _label("Raise a village. Rally your people.\nMake your next great move.", 16, true)
	_home_intro.add_theme_color_override("font_color", MUTED)
	_home_actions.add_child(_home_intro)
	_resume_button = _button("Resume solo", "ResumeSoloButton", _resume_solo)
	_resume_button.icon = load("res://assets/ui/icons/play_dark.svg")
	_resume_button.add_theme_constant_override("icon_max_width", 28)
	_resume_button.custom_minimum_size.y = 64
	_apply_primary(_resume_button)
	_home_actions.add_child(_resume_button)
	_new_game_button = _button("Play solo", "NewGameButton", _open_new_game.bind("solo"))
	_new_game_button.icon = load("res://assets/ui/icons/play_dark.svg")
	_new_game_button.add_theme_constant_override("icon_max_width", 28)
	_new_game_button.custom_minimum_size.y = 58
	_apply_primary(_new_game_button)
	_home_actions.add_child(_new_game_button)
	_online_button = _button("Play online", "JoinFriendButton", _open_new_game.bind("multiplayer"))
	_online_button.icon = load("res://assets/ui/icons/online.svg")
	_online_button.add_theme_constant_override("icon_max_width", 28)
	_online_button.custom_minimum_size.y = 54
	_apply_pill(_online_button)
	_home_actions.add_child(_online_button)
	_home_note = _label(HOME_NOTE, 13, true)
	_home_note.add_theme_color_override("font_color", MUTED)
	_home_actions.add_child(_home_note)


func _has_solo_save() -> bool:
	return is_instance_valid(_save_service) and bool(_save_service.call("has_save"))


func _has_outdated_save() -> bool:
	return is_instance_valid(_save_service) and _save_service.has_method("has_outdated_save") and bool(_save_service.call("has_outdated_save"))


func _refresh_resume() -> void:
	var available: bool = _has_solo_save()
	# A checkpoint from an older version cannot resume; say so once, here.
	var outdated: bool = not available and _has_outdated_save()
	_home_note.text = OUTDATED_SAVE_NOTE if outdated else HOME_NOTE if _missed_result.is_empty() else _missed_result
	if outdated or not _missed_result.is_empty():
		_home_note.visible = true
	_resume_button.visible = available
	_new_game_button.text = "New solo" if available else "Play solo"
	if available:
		var summary: Dictionary = _save_service.call("get_summary")
		var elapsed: int = maxi(0, int(summary.get("game_time", 0)))
		_resume_button.text = "Resume solo\n%d:%02d · %s" % [elapsed / 60, elapsed % 60, str(summary.get("map_name", "Saved battle"))]
		_resume_button.tooltip_text = "Continue your saved solo battle."
		_apply_pill(_new_game_button)
		_new_game_button.icon = null
	else:
		_apply_primary(_new_game_button)
		_new_game_button.icon = load("res://assets/ui/icons/play_dark.svg")
	_home_intro.visible = not _compact_layout and not available


func _on_solo_save_changed() -> void:
	_refresh_resume()
	_refresh_selection()
	call_deferred("_refresh_responsive_layout")


func _resume_solo() -> void:
	if not _has_solo_save() or not WEB_SHELL_BRIDGE.begin_match():
		return
	_resume_button.disabled = true
	if not bool(_save_service.call("resume_match")):
		_resume_button.disabled = false
		_refresh_resume()
		_resume_button.tooltip_text = "This save could not be opened. You can start a new solo battle."
		_refresh_web_update_safety()


func _build_setup() -> void:
	_setup = VBoxContainer.new()
	_setup.name = "NewGame"
	_setup.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_setup.add_theme_constant_override("separation", 12)
	_shell.add_child(_setup)
	_tabs = HBoxContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.add_theme_constant_override("separation", 8)
	_setup.add_child(_tabs)
	_solo_tab = _button("Solo", "SoloTab", _set_mode.bind("solo"))
	_online_tab = _button("Online 1v1", "MultiplayerTab", _set_mode.bind("multiplayer"))
	for button: Button in [_solo_tab, _online_tab]:
		button.toggle_mode = true
		button.custom_minimum_size.x = 160
		_tabs.add_child(button)
	var draft_spacer := Control.new()
	draft_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.add_child(draft_spacer)
	_build_kingdoms()
	_columns = BoxContainer.new()
	_columns.name = "SetupColumns"
	_columns.add_theme_constant_override("separation", 20)
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_setup.add_child(_columns)
	_map_scroll = ScrollContainer.new()
	_map_scroll.name = "BattlefieldScroll"
	_map_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_scroll.size_flags_stretch_ratio = 1.1
	_map_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_map_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_columns.add_child(_map_scroll)
	_map_panel = VBoxContainer.new()
	_map_panel.name = "BattlefieldSelection"
	_map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_panel.add_theme_constant_override("separation", 8)
	_map_scroll.add_child(_map_panel)
	# Who and where belong together; mode was already chosen on Home.
	_kingdom_heading = _label("YOUR KINGDOM", 12)
	THEME.apply_eyebrow(_kingdom_heading)
	_map_panel.add_child(_kingdom_heading)
	_civilization_button = _build_civilization_choice()
	_map_panel.add_child(_civilization_button)
	_map_heading = _label("MAP STYLE", 12)
	THEME.apply_eyebrow(_map_heading)
	map_summary_label = _label("", 13)
	_map_panel.add_child(_heading_row(_map_heading, map_summary_label))
	_build_selected_map_card()
	_map_cards = GridContainer.new()
	_map_cards.columns = 3
	_map_cards.name = "MapChoices"
	_map_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_cards.add_theme_constant_override("h_separation", 10)
	_map_cards.add_theme_constant_override("v_separation", 10)
	_map_cards.visible = false
	_map_panel.add_child(_map_cards)
	var group := ButtonGroup.new()
	for archetype: int in MapData.MAP_ARCHETYPES:
		var button := _button("", "Map%dButton" % archetype, _select_map.bind(archetype))
		button.tooltip_text = MapData.get_archetype_description(archetype)
		button.accessibility_name = MapData.get_archetype_name(archetype) + ". " + button.tooltip_text
		button.toggle_mode = true
		button.button_group = group
		THEME.apply_card_button(button)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map_cards.add_child(button)
		_map_buttons.append(button)
		var stack := VBoxContainer.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.offset_left = 3
		stack.offset_top = 5
		stack.offset_right = -3
		stack.offset_bottom = -7
		stack.add_theme_constant_override("separation", 2)
		button.add_child(stack)
		var preview: Control = MAP_PREVIEW.new()
		preview.set("archetype", archetype)
		preview.custom_minimum_size.y = 82
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		stack.add_child(preview)
		_map_previews.append(preview)
		var name_label := _label("", 17)
		name_label.add_theme_font_override("font", THEME.FONT_MEDIUM)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stack.add_child(name_label)
		_map_names.append(name_label)
		var badge := _label("", 11)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_color_override("font_color", MUTED)
		stack.add_child(badge)
		_map_badges.append(badge)
	_build_options()


## A section's name, and beside it what the present choice means.
func _heading_row(heading: Label, line: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	heading.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(heading)
	line.add_theme_color_override("font_color", MUTED)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(line)
	return row


## The open layout: three pictures, one tap chooses, and what it means below.
func _build_kingdoms() -> void:
	_kingdoms = VBoxContainer.new()
	_kingdoms.name = "Kingdoms"
	_kingdoms.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_kingdoms.add_theme_constant_override("separation", 8)
	_setup.add_child(_kingdoms)
	var pictures := HBoxContainer.new()
	pictures.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pictures.add_theme_constant_override("separation", 10)
	_kingdoms.add_child(pictures)
	for id: int in CivilizationData.ORDERED_IDS:
		var card := BANNER.new()
		card.setup(id)
		card.pressed.connect(_on_kingdom_tapped.bind(card))
		pictures.add_child(card)
		_kingdom_cards.append(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_kingdoms.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 2)
	row.add_child(words)
	_kingdom_signature = _label("", 18)
	_kingdom_signature.add_theme_font_override("font", THEME.FONT_MEDIUM)
	_kingdom_signature.add_theme_color_override("font_color", GOLD)
	words.add_child(_kingdom_signature)
	_kingdom_facts = _label("", 15, true)
	words.add_child(_kingdom_facts)
	_abilities_button = _button("Abilities  ›", "KingdomAbilitiesButton", _open_abilities)
	THEME.apply_tertiary(_abilities_button)
	_abilities_button.add_theme_font_size_override("font_size", 14)
	row.add_child(_abilities_button)


func _on_kingdom_tapped(card: Button) -> void:
	_choose_kingdom(card.kingdom)
	card.hop()


func _open_abilities() -> void:
	_open_civilization_picker()
	if is_instance_valid(_civilization_picker):
		_civilization_picker.call("_toggle_abilities")


func _build_selected_map_card() -> void:
	_map_choice_button = _button("", "SelectedBattlefieldButton", _toggle_map_picker)
	_map_choice_button.size_flags_vertical = Control.SIZE_FILL
	THEME.apply_card_button(_map_choice_button)
	_map_choice_button.add_theme_stylebox_override("pressed", _map_choice_button.get_theme_stylebox("hover"))
	_map_panel.add_child(_map_choice_button)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10
	row.offset_top = 8
	row.offset_right = -10
	row.offset_bottom = -8
	row.add_theme_constant_override("separation", 12)
	_map_choice_button.add_child(row)
	_selected_map_preview = MAP_PREVIEW.new()
	_selected_map_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selected_map_preview.size_flags_stretch_ratio = 1.0
	row.add_child(_selected_map_preview)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_stretch_ratio = 1.35
	text.add_theme_constant_override("separation", 6)
	row.add_child(text)
	_selected_map_name = _label("", 20, true)
	_selected_map_name.add_theme_font_override("font", THEME.FONT_MEDIUM)
	_selected_map_name.add_theme_color_override("font_color", IVORY)
	text.add_child(_selected_map_name)
	_selected_map_detail = _label("", 13, true)
	_selected_map_detail.add_theme_color_override("font_color", MUTED)
	text.add_child(_selected_map_detail)
	_map_disclosure = Control.new()
	_map_disclosure.custom_minimum_size = Vector2(20, 24)
	_map_disclosure.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_map_disclosure.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_disclosure.draw.connect(func() -> void:
		var points := PackedVector2Array([Vector2(4, 9), Vector2(10, 15), Vector2(16, 9)])
		if _map_picker_expanded:
			points = PackedVector2Array([Vector2(4, 15), Vector2(10, 9), Vector2(16, 15)])
		_map_disclosure.draw_polyline(points, GOLD, 2.0, true)
	)
	row.add_child(_map_disclosure)


func _toggle_map_picker() -> void:
	if _map_choice_button.disabled or is_instance_valid(_shared_settings) or is_instance_valid(_civilization_picker) or _advanced_overlay.visible:
		return
	_set_map_picker_expanded(not _map_picker_expanded)


func _set_map_picker_expanded(expanded: bool) -> void:
	_map_picker_expanded = expanded
	_map_cards.visible = expanded
	_selected_map_preview.visible = not expanded
	_selected_map_detail.visible = not expanded
	_map_disclosure.queue_redraw()
	_map_scroll.scroll_vertical = 0
	_refresh_responsive_layout()
	if not expanded and _map_choice_button.is_visible_in_tree():
		_map_choice_button.grab_focus()


func _build_options() -> void:
	_options_panel = PanelContainer.new()
	_options_panel.name = "MatchOptions"
	_options_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_columns.add_child(_options_panel)
	_options_scroll = ScrollContainer.new()
	_options_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_options_panel.add_child(_options_scroll)
	_options_body = VBoxContainer.new()
	_options_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options_body.add_theme_constant_override("separation", 12)
	_options_scroll.add_child(_options_body)
	_solo_options = VBoxContainer.new()
	_solo_options.add_theme_constant_override("separation", 8)
	_options_body.add_child(_solo_options)
	var label := _label("DIFFICULTY", 12)
	label.name = "DifficultyHeading"
	THEME.apply_eyebrow(label)
	difficulty_description = _label("", 13, true)
	_solo_options.add_child(_heading_row(label, difficulty_description))
	_solo_choices = BoxContainer.new()
	_solo_choices.vertical = true
	_solo_options.add_child(_solo_choices)
	_difficulty_row = HBoxContainer.new()
	_difficulty_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_difficulty_row.size_flags_stretch_ratio = 1.4
	_difficulty_row.add_theme_constant_override("separation", 4)
	_solo_choices.add_child(_difficulty_row)
	difficulty_option = OptionButton.new()
	for difficulty: String in DIFFICULTY_NAMES:
		difficulty_option.add_item(difficulty)
	difficulty_option.hide()
	_solo_options.add_child(difficulty_option)
	for i: int in DIFFICULTY_NAMES.size():
		var button := _button(DIFFICULTY_NAMES[i], DIFFICULTY_NAMES[i] + "Difficulty", _on_difficulty_changed.bind(i))
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		THEME.apply_choice(button)
		button.add_theme_font_size_override("font_size", 14)
		# One to three gold pips show the pressure at a glance.
		var pips := Control.new()
		pips.name = "Pips"
		pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		pips.offset_top = -11
		pips.offset_bottom = -4
		var level: int = i + 1
		pips.draw.connect(func() -> void:
			var pressed: bool = button.button_pressed
			for pip: int in 3:
				var center := Vector2(pips.size.x * 0.5 + (float(pip) - 1.0) * 10.0, 3.5)
				var lit: bool = pip < level
				pips.draw_circle(center, 3.0, (GOLD if pressed else Color(GOLD, 0.7)) if lit else Color(MUTED, 0.35))
		)
		button.toggled.connect(func(_on: bool) -> void: pips.queue_redraw())
		button.add_child(pips)
		_difficulty_row.add_child(button)
		_difficulty_buttons.append(button)
	_rival_option = OptionButton.new()
	_rival_option.name = "RivalOption"
	_rival_option.custom_minimum_size.y = 48
	for rival: String in ["Rival: Surprise me", "Rival: the Wolf", "Rival: the Mason"]:
		_rival_option.add_item(rival)
	_rival_option.item_selected.connect(func(index: int) -> void:
		GameManager.selected_rival = index
		_refresh_selection()
	)
	_rival_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_solo_choices.add_child(_rival_option)
	# Holds the rival's place in the open row, so that nothing beside it moves.
	_rival_gap = Control.new()
	_rival_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rival_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_solo_choices.add_child(_rival_gap)
	guided_opening_toggle = CheckButton.new()
	guided_opening_toggle.name = "GuidedOpeningToggle"
	guided_opening_toggle.text = "Guided start"
	guided_opening_toggle.tooltip_text = "Shows the first steps of a match."
	guided_opening_toggle.accessibility_name = "Guided start. Shows the first steps of a match."
	guided_opening_toggle.custom_minimum_size.y = 48
	guided_opening_toggle.add_theme_font_size_override("font_size", 14)
	guided_opening_toggle.set_pressed_no_signal(GameManager.guided_opening_enabled)
	guided_opening_toggle.toggled.connect(_on_guided_opening_toggled)
	_solo_options.add_child(guided_opening_toggle)
	_rules_option = OptionButton.new()
	_rules_option.name = "MatchRulesOption"
	_rules_option.custom_minimum_size.y = 48
	for mode: int in SkirmishData.MatchMode.values():
		_rules_option.add_item(SkirmishData.get_mode_name(mode))
	_rules_option.select(GameManager.selected_match_mode)
	_rules_option.item_selected.connect(func(index: int) -> void:
		GameManager.selected_match_mode = index
		_refresh_selection()
	)
	_rules_description = _label("", 13, true)
	_rules_description.add_theme_color_override("font_color", MUTED)
	_population_migration_note = _label("Normal battles now allow %d. Other limits remain available here." % SkirmishData.DEFAULT_POPULATION_LIMIT, 13, true)
	_advanced_button = _button("More options  ›", "MoreOptionsButton", _toggle_advanced_options)
	_advanced_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	THEME.apply_field(_advanced_button)
	_advanced_button.add_theme_font_size_override("font_size", 14)
	_advanced_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_solo_choices.add_child(_advanced_button)
	_advanced_options = VBoxContainer.new()
	_advanced_options.name = "AdvancedMatchOptions"
	_advanced_options.add_theme_constant_override("separation", 8)
	_advanced_options.hide()
	_build_advanced_sheet()
	_advanced_options.add_child(_section("Match rules"))
	_advanced_options.add_child(_rules_option)
	_advanced_options.add_child(_rules_description)
	_advanced_options.add_child(_population_migration_note)
	_advanced_options.add_child(_section("Population per player"))
	var population := GridContainer.new()
	population.columns = 3
	population.add_theme_constant_override("h_separation", 6)
	population.add_theme_constant_override("v_separation", 6)
	_advanced_options.add_child(population)
	for limit: int in SkirmishData.POPULATION_OPTIONS:
		var button := _button(str(limit), "Population%dButton" % limit, _on_population_selected.bind(limit))
		button.toggle_mode = true
		button.accessibility_name = "%d population per player. Houses raise housing up to this match limit." % limit
		button.tooltip_text = button.accessibility_name
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		THEME.apply_choice(button)
		population.add_child(button)
		_population_buttons.append(button)
	_advanced_options.add_child(_label("Houses raise housing up to the chosen match limit.", 13, true))
	_advanced_options.add_child(_section("Map seed (optional)"))
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	_advanced_options.add_child(seed_row)
	seed_input = LineEdit.new()
	seed_input.name = "MapSeedInput"
	seed_input.placeholder_text = "Random"
	seed_input.text = str(GameManager.selected_map_seed) if GameManager.selected_map_seed >= 0 else ""
	seed_input.custom_minimum_size = Vector2(90, 48)
	seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_input.text_changed.connect(_on_seed_text_changed)
	seed_row.add_child(seed_input)
	random_seed_button = _button("Random", "RandomSeedButton", _on_random_seed_pressed)
	seed_row.add_child(random_seed_button)
	var opponent_note := _label("Your rival’s kingdom is chosen automatically when the match begins.", 13, true)
	opponent_note.add_theme_color_override("font_color", MUTED)
	_advanced_options.add_child(opponent_note)
	guided_opening_toggle.reparent(_advanced_options)
	_advanced_options.add_child(_label("Easy gives you time to build and sends nobody before %s. Medium brings regular raids. Hard brings early, sustained pressure." % _clock(minf(AIController.EASY_FIRST_ATTACK_SECONDS, SkirmishData.AI_RAID_START_SECONDS[0])), 13, true))
	_build_multiplayer_options()


static func _clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func _build_advanced_sheet() -> void:
	_advanced_overlay = ColorRect.new()
	_advanced_overlay.name = "MatchOptionsOverlay"
	_advanced_overlay.color = THEME.SCRIM
	_advanced_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_advanced_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_advanced_overlay.mouse_force_pass_scroll_events = false
	_advanced_overlay.z_index = 180
	_advanced_overlay.hide()
	add_child(_advanced_overlay)
	_advanced_card = PanelContainer.new()
	_advanced_card.name = "MatchOptionsCard"
	_advanced_card.add_theme_stylebox_override("panel", THEME.modal_style())
	_advanced_overlay.add_child(_advanced_card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_advanced_card.add_child(column)
	var close := _button("", "CloseMatchOptions", _toggle_advanced_options)
	THEME.apply_icon_button(close, load("res://assets/ui/icons/close.svg"), "Close match options")
	column.add_child(THEME.make_header_bar(_label("Match options", 22), null, [close]))
	var scroll := ScrollContainer.new()
	scroll.name = "MatchOptionsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	column.add_child(scroll)
	_advanced_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_advanced_options)
	var done := _button("Done", "MatchOptionsDone", _toggle_advanced_options)
	column.add_child(THEME.make_footer([], done))


func _build_multiplayer_options() -> void:
	_multiplayer_options = VBoxContainer.new()
	_multiplayer_options.name = "MultiplayerSetup"
	_multiplayer_options.add_theme_constant_override("separation", 10)
	_options_body.add_child(_multiplayer_options)
	var heading := _label("A ROOM FOR TWO", 12)
	THEME.apply_eyebrow(heading)
	_multiplayer_options.add_child(_heading_row(heading, _label("Standard rules · %d population" % SkirmishData.DEFAULT_POPULATION_LIMIT, 13, true)))
	_ways_in = BoxContainer.new()
	_ways_in.vertical = true
	_multiplayer_options.add_child(_ways_in)
	var host := _way_in("Host on this battlefield.")
	_host_button = _button("Create room", "HostGameButton", _host_game)
	_apply_primary(_host_button)
	host.add_child(_host_button)
	var join := _way_in("Already have a code?")
	_join_input = LineEdit.new()
	_join_input.name = "RoomCodeInput"
	_join_input.placeholder_text = "Enter room code"
	_join_input.max_length = 6
	_join_input.custom_minimum_size.y = 48
	_join_input.text_changed.connect(func(_text: String) -> void: _join_button.disabled = _join_input.text.strip_edges().length() != 6)
	_join_input.text_submitted.connect(func(_text: String) -> void: _join_game())
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 6)
	join.add_child(join_row)
	_join_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_input.custom_minimum_size.x = 90
	join_row.add_child(_join_input)
	_join_button = _button("Join", "JoinGameButton", _join_game)
	_join_button.disabled = true
	join_row.add_child(_join_button)
	_quick_match_button = _button("Quick match", "QuickMatchButton", func() -> void:
		if _session != null:
			_session.call("find_match")
	)
	_way_in("Any opponent, any battlefield.").add_child(_quick_match_button)
	_room_details = VBoxContainer.new()
	_room_details.name = "RoomDetails"
	_room_details.add_theme_constant_override("separation", 12)
	_options_body.add_child(_room_details)
	var room_heading := _label("YOUR ROOM", 12)
	THEME.apply_eyebrow(room_heading)
	_room_details.add_child(_heading_row(room_heading, _label("Standard rules · %d population" % SkirmishData.DEFAULT_POPULATION_LIMIT, 13, true)))
	_room_facts = BoxContainer.new()
	_room_facts.vertical = true
	_room_details.add_child(_room_facts)
	_room_code = _label("", 30)
	THEME.apply_title(_room_code, 30, GOLD)
	_room_facts.add_child(_room_code)
	_room_players = _label("", 16, true)
	_room_facts.add_child(_room_players)
	_room_civilizations = _label("", 14, true)
	_room_civilizations.name = "RoomCivilizations"
	_room_facts.add_child(_room_civilizations)
	for fact: Label in [_room_code, _room_players, _room_civilizations]:
		fact.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fact.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_network_status = _label("", 14, true)
	_network_status.name = "NetworkStatus"
	_network_status.add_theme_color_override("font_color", MUTED)
	_options_body.add_child(_network_status)
	_options_body.move_child(_network_status, 0)


## One of the ways into an online match: what it does, and its button.
func _way_in(line: String) -> VBoxContainer:
	var way := VBoxContainer.new()
	way.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	way.add_theme_constant_override("separation", 4)
	way.add_child(_label(line, 15, true))
	_ways_in.add_child(way)
	return way


func _create_menu_theme() -> Theme:
	return THEME.create_menu_theme()


func _section(text: String) -> Label:
	var label := _label(text, THEME.SECTION_SIZE)
	THEME.apply_section_label(label)
	return label


func _apply_heading(label: Label, size_value: int) -> void:
	label.add_theme_font_override("font", THEME.FONT_MEDIUM)
	label.add_theme_font_size_override("font_size", size_value)
	label.add_theme_color_override("font_color", IVORY)


func _apply_primary(button: Button) -> void:
	THEME.apply_menu_primary(button)


func _apply_pill(button: Button) -> void:
	THEME.apply_menu_secondary(button)


func _build_civilization_choice() -> Button:
	var button := _button("", "ChooseCivilizationButton", _open_civilization_picker)
	THEME.apply_card_button(button)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 5
	row.offset_top = 5
	row.offset_right = -14
	row.offset_bottom = -5
	row.add_theme_constant_override("separation", 12)
	button.add_child(row)
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	frame.add_theme_stylebox_override("panel", THEME.panel_style(INK, INK, THEME.PANEL_RADIUS - 5))
	row.add_child(frame)
	_civilization_picture = BANNER.new()
	_civilization_picture.bare = true
	_civilization_picture.disabled = true
	_civilization_picture.focus_mode = Control.FOCUS_NONE
	_civilization_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_civilization_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(_civilization_picture)
	var copy := VBoxContainer.new()
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.alignment = BoxContainer.ALIGNMENT_CENTER
	copy.add_theme_constant_override("separation", 0)
	row.add_child(copy)
	_civilization_name = _label("", 16)
	_civilization_name.add_theme_font_override("font", THEME.FONT_MEDIUM)
	_civilization_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(_civilization_name)
	_civilization_line = _label("", 13)
	_civilization_line.add_theme_color_override("font_color", MUTED)
	_civilization_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(_civilization_line)
	_civilization_change = _label("Change ›", 12)
	_civilization_change.add_theme_color_override("font_color", TEAL)
	_civilization_change.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_civilization_change)
	return button


func _button(text: String, node_name: String, callback: Callable) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(48, 48)
	button.add_theme_font_size_override("font_size", 16)
	button.pressed.connect(callback)
	return button


func _label(text: String, font_size: int, wrap: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _open_new_game(mode: String = "solo") -> void:
	_set_mode(mode)
	_set_map_picker_expanded(false)
	_show_screen("setup")


func _show_screen(screen: String) -> void:
	if screen == "home" and is_instance_valid(_civilization_picker):
		_civilization_picker.call("close")
	var changed: bool = _screen != screen
	_screen = screen
	_home.visible = screen == "home"
	_setup.visible = screen != "home"
	_footer.visible = screen != "home"
	_tabs.visible = false
	_back_button.visible = screen != "home"
	_page_title.text = "" if screen == "home" else ("Solo battle" if _mode == "solo" else "Online 1v1")
	_refresh_selection()
	if changed and not GameManager.reduced_motion:
		if _transition != null:
			_transition.kill()
		var surface: Control = _home if screen == "home" else _setup
		surface.modulate.a = 0.0
		_transition = create_tween()
		_transition.tween_property(surface, "modulate:a", 1.0, 0.16)
		# Choices arrive one after another, settling from slightly small.
		var lineup: Array[Control] = []
		for child: Node in (_home_actions.get_children() if screen == "home" else [_kingdoms] + _columns.get_children()) if DisplayServer.get_name() != "headless" else []:
			if child is Control and (child as Control).visible:
				lineup.append(child as Control)
		for index: int in lineup.size():
			var item: Control = lineup[index]
			item.pivot_offset = item.size * 0.5
			item.scale = Vector2(0.94, 0.94)
			item.modulate.a = 0.0
			var settle: Tween = create_tween().set_parallel(true)
			settle.tween_property(item, "modulate:a", 1.0, 0.22).set_delay(0.05 + 0.06 * index)
			settle.tween_property(item, "scale", Vector2.ONE, 0.28).set_delay(0.05 + 0.06 * index).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	call_deferred("_refresh_responsive_layout")


func _set_mode(mode: String) -> void:
	if _is_room_open() or _network_search_active or is_instance_valid(_civilization_picker) or is_instance_valid(_shared_settings) or _advanced_overlay.visible:
		return
	_mode = mode
	_options_scroll.scroll_vertical = 0
	_refresh_selection()


func _select_map(archetype: int) -> void:
	if _network_search_active or _room_waiting:
		return
	if _is_room_open():
		if not bool(_session.get("room_host")):
			return
		_session.call("set_hosted_map", archetype)
		_set_map_picker_expanded(false)
		return
	GameManager.selected_map_archetype = MapData.normalize_archetype(archetype)
	_set_map_picker_expanded(false)
	_refresh_selection()


func _refresh_selection() -> void:
	if not is_instance_valid(start_button):
		return
	var room: bool = _is_room_open()
	var online: bool = _mode == "multiplayer" or room
	var archetype: int = int(_session.get("match_map_archetype")) if room else GameManager.selected_map_archetype
	var guest: bool = room and not bool(_session.get("room_host"))
	_map_choice_button.disabled = guest or _network_search_active or _room_waiting
	if _map_choice_button.disabled and _map_picker_expanded:
		_set_map_picker_expanded(false)
	_selected_map_name.text = MapData.get_archetype_name(archetype)
	_selected_map_detail.text = MAP_TRAITS[archetype]
	_map_choice_button.accessibility_name = "Map style: %s. %s" % [_selected_map_name.text, "Chosen by host." if guest else "Show or hide map choices."]
	_map_choice_button.tooltip_text = MapData.get_archetype_description(archetype)
	if int(_selected_map_preview.get("archetype")) != archetype:
		_selected_map_preview.call("refresh", archetype)
	for i: int in _map_buttons.size():
		_map_buttons[i].set_pressed_no_signal(i == archetype)
		_map_buttons[i].disabled = guest or _network_search_active or _room_waiting
		_map_names[i].add_theme_color_override("font_color", GOLD if i == archetype else IVORY)
		_map_buttons[i].modulate.a = 0.5 if _map_buttons[i].disabled and i != archetype else 1.0
		_map_buttons[i].add_theme_stylebox_override("disabled", _map_buttons[i].get_theme_stylebox("pressed") if i == archetype else _map_buttons[i].get_theme_stylebox("normal"))
		_map_badges[i].text = "SELECTED" if i == archetype else MAP_TRAITS[i]
		_map_badges[i].add_theme_color_override("font_color", GOLD if i == archetype else MUTED)
	_map_heading.text = "HOST’S MAP STYLE" if guest else "MAP STYLE"
	map_summary_label.text = MapData.get_archetype_description(archetype)
	# Every choice is already visible above; the footer only adds what isn't.
	_selection_summary.text = "Replaces your saved solo" if not online and _has_solo_save() else _network_status.text if online and _open_layout else ""
	_selection_summary.add_theme_color_override("font_color", _network_status.get_theme_color("font_color") if online else MUTED)
	var standard: bool = GameManager.selected_match_mode == SkirmishData.MatchMode.STANDARD
	_rules_description.text = "Destroy every rival Town Center, or hold the Sacred Site." if standard else "Faster ages. The Sacred Site counts from the start."
	_advanced_button.text = "More options  ·  %s%d population" % ["" if standard else "%s, " % SkirmishData.get_mode_name(GameManager.selected_match_mode), _selected_population_limit]
	_page_title.text = "" if _screen == "home" else ("Online 1v1" if online else "Solo battle")
	_refresh_civilizations(room)
	_solo_tab.set_pressed_no_signal(not online)
	_online_tab.set_pressed_no_signal(online)
	_solo_tab.disabled = room or _network_search_active
	_online_tab.disabled = room or _network_search_active
	_solo_options.visible = not online
	_multiplayer_options.visible = online and not room
	_room_details.visible = room
	_network_status.visible = online and not _open_layout and not _network_status.text.is_empty()
	_leave_button.visible = room or _network_search_active
	start_button.visible = not online or room
	start_button.text = "Waiting for host" if guest else "Start match"
	if not online and _has_solo_save():
		start_button.text = "Start new solo"
	start_button.disabled = _network_search_active or _room_waiting or (room and (guest or int(_session.get("room_players")) < 2))
	_host_button.disabled = _network_search_active
	_quick_match_button.disabled = _network_search_active
	_leave_button.text = "Cancel search" if _network_search_active and not room else "Leave room"
	_join_button.disabled = _network_search_active or _join_input.text.strip_edges().length() != 6
	_join_input.editable = not _network_search_active
	for i: int in _difficulty_buttons.size():
		_difficulty_buttons[i].set_pressed_no_signal(i == _selected_difficulty)
	difficulty_option.select(_selected_difficulty)
	# Easy and small battles have no named rival.
	_rival_option.visible = _selected_difficulty > 0 and _selected_population_limit >= 80
	_rival_gap.visible = _open_layout and not _rival_option.visible
	_rival_option.select(GameManager.selected_rival)
	difficulty_description.text = RIVAL_PLAN.TRAITS.get(GameManager.selected_rival, "") if _rival_option.visible else ""
	if difficulty_description.text.is_empty():
		difficulty_description.text = DIFFICULTY_DESCRIPTIONS[_selected_difficulty]
	var best: String = SOLO_RECORDS.best_line(_selected_difficulty, GameManager.selected_match_mode)
	if not best.is_empty():
		difficulty_description.text += " " + best.replace(" ", "\u00a0")  # Stays in one piece.
	for button: Button in _population_buttons:
		button.set_pressed_no_signal(int(button.text) == _selected_population_limit)
	_population_migration_note.visible = GameManager.population_limit_migrated
	_refresh_main_menu_diagnostics()


func _is_room_open() -> bool:
	return _session != null and str(_session.get("room_code")) != "" and str(_session.get("state")) in ["lobby", "loading", "playing"]


func _draft_civilization() -> int:
	if _is_room_open():
		var civilizations: Variant = _session.get("room_civilizations")
		var slot: int = 0 if bool(_session.get("room_host")) else 1
		if civilizations is Array and civilizations.size() > slot:
			return CivilizationData.normalize(int(civilizations[slot]))
	return GameManager.selected_civilization


func _refresh_civilizations(room: bool) -> void:
	var definition: Dictionary = CivilizationData.get_definition(_draft_civilization())
	_civilization_name.text = str(definition.name)
	_civilization_button.accessibility_name = "Your kingdom: %s. Change kingdom." % definition.name
	_civilization_button.accessibility_description = str(definition.caption)
	_civilization_button.disabled = _network_search_active or _room_waiting
	_civilization_line.text = definition.caption
	if _civilization_picture.hero == null or _civilization_picture.kingdom != _draft_civilization():
		_civilization_picture.setup(_draft_civilization())
	_civilization_button.get_child(0).modulate.a = 0.55 if _civilization_button.disabled else 1.0
	for card: Button in _kingdom_cards:
		card.set_pressed_no_signal(card.kingdom == _draft_civilization())
		card.disabled = _civilization_button.disabled
		card.modulate.a = 0.5 if card.disabled and not card.button_pressed else 1.0
		card.queue_redraw()
	_kingdom_signature.text = definition.signature
	_kingdom_facts.text = "%s %s" % [definition.strengths, definition.weakness]
	_abilities_button.disabled = _civilization_button.disabled
	if not room:
		return
	var civilizations: Variant = _session.get("room_civilizations")
	if civilizations is Array and civilizations.size() >= 2 and int(_session.get("room_players")) >= 2:
		var other_slot: int = 1 if bool(_session.get("room_host")) else 0
		_room_civilizations.text = "Opponent: " + CivilizationData.get_civilization_name(int(civilizations[other_slot]))
	else:
		_room_civilizations.text = "Your opponent will choose their own kingdom."


func _choose_kingdom(id: int) -> void:
	GameManager.selected_civilization = id
	if _is_room_open() and bool(_session.call("set_room_civilization", id)):
		# Shown at once. The server's next word on the room confirms it.
		var civilizations: Variant = _session.get("room_civilizations")
		var slot: int = 0 if bool(_session.get("room_host")) else 1
		if civilizations is Array and civilizations.size() > slot:
			civilizations[slot] = id
	GameManager.save_preferences()
	_refresh_selection()


func _open_civilization_picker() -> void:
	if _screen != "setup" or is_instance_valid(_civilization_picker) or is_instance_valid(_shared_settings) or _network_search_active or _room_waiting or _advanced_overlay.visible:
		return
	var opened_room: String = str(_session.get("room_code")) if _is_room_open() else ""
	_civilization_picker = preload("res://scripts/ui/civilization_picker.gd").open(self, _draft_civilization())
	_civilization_picker.set_meta("room_code", opened_room)
	_civilization_picker.connect("chosen", func(id: int) -> void:
		var current_room: String = str(_session.get("room_code")) if _is_room_open() else ""
		# A room can close or start while its comparison is open. Never commit
		# that stale choice into a different room or a loading match.
		if current_room != opened_room or _network_search_active or _room_waiting:
			return
		_choose_kingdom(id)
	)
	_civilization_picker.connect("closed", func() -> void:
		_civilization_picker = null
		WEB_SHELL_BRIDGE.set_controls_visible(true)
		_refresh_web_update_safety()
		call_deferred("_refresh_responsive_layout")
	)
	_refresh_web_update_safety()


func _host_game() -> void:
	if _session != null and not _network_search_active:
		_session.call("host_game", GameManager.selected_map_archetype)


func _join_game() -> void:
	if _session != null and not _join_button.disabled:
		_session.call("join_game", _join_input.text.strip_edges().to_upper())


func _on_room_changed() -> void:
	var current_room: String = str(_session.get("room_code")) if _is_room_open() else ""
	if is_instance_valid(_civilization_picker) and str(_civilization_picker.get_meta("room_code", "")) != current_room:
		_civilization_picker.call("close")
	if _is_room_open():
		_mode = "multiplayer"
		_show_screen("setup")
		_room_code.text = str(_session.get("room_code"))
		_room_players.text = "You are the host\n%d / 2 players joined" % int(_session.get("room_players")) if bool(_session.get("room_host")) else "You joined the room\n2 / 2 players joined"
	_refresh_selection()


func _on_network_status_changed(state: String, message: String) -> void:
	_network_search_active = state in ["connecting", "searching", "hosting", "joining", "loading"]
	_room_waiting = state == "lobby" and message == "Waiting for an arena…"
	if (_network_search_active or _room_waiting) and is_instance_valid(_civilization_picker):
		_civilization_picker.call("close")
	_network_status.text = message
	_network_status.add_theme_color_override("font_color", THEME.RUST if state == "error" else MUTED)
	_refresh_web_update_safety()
	_on_room_changed()
	_refresh_selection()


func _leave_room() -> void:
	if _session != null:
		_session.call("leave_match")
	_refresh_selection()


func _on_back_pressed() -> void:
	if _advanced_overlay.visible:
		_toggle_advanced_options()
		return
	if is_instance_valid(_civilization_picker):
		_civilization_picker.call("close")
		return
	if _is_room_open() or _network_search_active:
		_leave_room()
	else:
		_show_screen("home")


func _on_difficulty_changed(index: int) -> void:
	_selected_difficulty = clampi(index, 0, 2)
	GameManager.selected_difficulty = _selected_difficulty
	_refresh_selection()


func _on_population_selected(limit: int) -> void:
	_selected_population_limit = SkirmishData.normalize_population_limit(limit)
	GameManager.selected_population_limit = _selected_population_limit
	GameManager.population_limit_migrated = false
	_refresh_selection()


func _toggle_advanced_options() -> void:
	_advanced_options.visible = not _advanced_options.visible
	_advanced_overlay.visible = _advanced_options.visible
	if _advanced_options.visible:
		_advanced_previous_focus = get_viewport().gui_get_focus_owner()
		for control: Control in find_children("*", "Control", true, false):
			if not _advanced_overlay.is_ancestor_of(control) and control.focus_mode != Control.FOCUS_NONE:
				_advanced_focus_modes[control] = control.focus_mode
				control.focus_mode = Control.FOCUS_NONE
		var focus_order: Array[Control] = [find_child("CloseMatchOptions", true, false), _rules_option]
		for button: Button in _population_buttons:
			focus_order.append(button)
		focus_order.append_array([seed_input, random_seed_button, guided_opening_toggle, find_child("MatchOptionsDone", true, false)])
		for index: int in focus_order.size():
			var control: Control = focus_order[index]
			control.focus_next = control.get_path_to(focus_order[(index + 1) % focus_order.size()])
			control.focus_previous = control.get_path_to(focus_order[posmod(index - 1, focus_order.size())])
		focus_order[0].grab_focus()
	else:
		for control: Control in _advanced_focus_modes:
			if is_instance_valid(control):
				control.focus_mode = _advanced_focus_modes[control]
		_advanced_focus_modes.clear()
		if is_instance_valid(_advanced_previous_focus) and _advanced_previous_focus.is_visible_in_tree():
			_advanced_previous_focus.grab_focus()
		else:
			_advanced_button.grab_focus()
	WEB_SHELL_BRIDGE.set_controls_visible(not _advanced_options.visible)
	_refresh_web_update_safety()
	_refresh_selection()
	call_deferred("_refresh_responsive_layout")


func _on_guided_opening_toggled(enabled: bool) -> void:
	GameManager.guided_opening_enabled = enabled
	_refresh_main_menu_diagnostics()


func _on_seed_text_changed(_text: String) -> void:
	_refresh_main_menu_diagnostics()


func _on_random_seed_pressed() -> void:
	seed_input.text = ""
	GameManager.selected_map_seed = -1
	seed_input.release_focus()
	_refresh_main_menu_diagnostics()


func _on_settings_pressed() -> void:
	if is_instance_valid(_shared_settings) or is_instance_valid(_civilization_picker) or _advanced_overlay.visible:
		return
	_shared_settings = preload("res://scripts/ui/settings_panel.gd").open(self)
	_shared_settings.closed.connect(_on_settings_closed)
	_refresh_web_update_safety()
	call_deferred("_refresh_responsive_layout")


func _on_settings_closed() -> void:
	_shared_settings = null
	_refresh_web_update_safety()
	call_deferred("_refresh_responsive_layout")


func _refresh_web_update_safety() -> void:
	# A waiting room is a live connection too. Status changes and closing Settings
	# must not let a pending service-worker update reload a room or loading match.
	var session_state: String = str(_session.get("state")) if _session != null else "idle"
	_web_update_safe = not is_instance_valid(_shared_settings) and not is_instance_valid(_civilization_picker) and not _advanced_options.visible and session_state in ["idle", "error"]
	WEB_SHELL_BRIDGE.set_update_safe(_web_update_safe)


func _on_start_pressed() -> void:
	if start_button.disabled or is_instance_valid(_civilization_picker) or is_instance_valid(_shared_settings) or _advanced_overlay.visible:
		return
	if _is_room_open():
		_session.call("start_hosted_match")
		return
	if _mode != "solo" or not WEB_SHELL_BRIDGE.begin_match():
		return
	# Browsing setup or Online never removes a save. This explicit new-start
	# action is labeled with its replacement effect when a resumable match exists.
	if _has_solo_save() or _has_outdated_save():
		_save_service.call("discard_save", "new_match")
	GameManager.selected_difficulty = _selected_difficulty
	GameManager.selected_population_limit = _selected_population_limit
	GameManager.population_limit_migrated = false
	GameManager.guided_opening_enabled = guided_opening_toggle.button_pressed
	var seed_text: String = seed_input.text.strip_edges()
	GameManager.selected_map_seed = maxi(-1, int(seed_text)) if seed_text.is_valid_int() else -1
	GameManager.save_preferences()
	# GameMap consumes this after resolving the real map seed. Direct scene
	# fixtures can still supply explicit rival identities without this marker.
	GameManager.set_meta("auto_solo_opponent", true)
	start_button.disabled = true
	# Preserve input dispatch lifetime on touch/Web, including repeat presses.
	get_tree().call_deferred("change_scene_to_file", "res://scenes/main/main.tscn")


func _refresh_responsive_layout() -> void:
	if not is_node_ready():
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))
	call_deferred("_refresh_main_menu_diagnostics")


func apply_mobile_layout(viewport_size: Vector2, safe_area: Rect2, shell_top_clearance: float = -1.0) -> void:
	_active_safe_area = safe_area.intersection(Rect2(Vector2.ZERO, viewport_size))
	if not _active_safe_area.has_area():
		_active_safe_area = Rect2(Vector2.ZERO, viewport_size)
	if is_instance_valid(_shared_settings):
		_shared_settings.apply_mobile_layout(viewport_size, _active_safe_area)
	if is_instance_valid(_civilization_picker):
		_civilization_picker.apply_mobile_layout(viewport_size, _active_safe_area)
	var web_clearance: float = shell_top_clearance if shell_top_clearance >= 0.0 else WEB_SHELL_BRIDGE.get_menu_top_clearance(viewport_size)
	var browser_width: float = _get_browser_header_width(viewport_size)
	_browser_header_enabled = browser_width >= 0.0 and shell_top_clearance < 0.0
	_browser_header_space.visible = _browser_header_enabled
	_browser_header_space.custom_minimum_size.x = maxf(0.0, browser_width) if _browser_header_enabled else 0.0
	if _browser_header_enabled:
		# Browser actions share this row instead of reserving a second toolbar.
		web_clearance = 0.0
	var expanded_frame: Rect2 = _menu_frame_rect(_active_safe_area, 32.0, web_clearance)
	_compact_layout = expanded_frame.size.y < EXPANDED_LAYOUT_MIN_HEIGHT
	var compact: bool = _compact_layout
	_page_title.visible = true
	_home_intro.visible = not compact and not _has_solo_save()
	_home_note.visible = not compact or not _missed_result.is_empty() or (_has_outdated_save() and not _has_solo_save())
	_home_eyebrow.visible = not compact
	var margin: float = 12.0 if compact else 32.0
	var available: Rect2 = _menu_frame_rect(_active_safe_area, margin, web_clearance)
	var frame_size: Vector2 = _menu_frame_rect(_active_safe_area, 12.0, web_clearance).size
	_open_layout = frame_size.x >= OPEN_LAYOUT_MIN_SIZE.x and frame_size.y >= OPEN_LAYOUT_MIN_SIZE.y
	var open: bool = _open_layout
	var expanded_maps: bool = _map_picker_expanded and not open
	# On the shortest UI-scaled phones the browser toolbar leaves less than the
	# compact body's minimum. Keep actions fixed and scroll battlefield details.
	var short_body: bool = compact and available.size.y < 336.0
	var minimal_maps: bool = compact and available.size.y < 294.0
	_kingdoms.visible = open
	_map_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if not open and (short_body or expanded_maps) else ScrollContainer.SCROLL_MODE_DISABLED
	_options_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if open else ScrollContainer.SCROLL_MODE_AUTO
	_map_heading.get_parent().visible = open or not (short_body or expanded_maps)
	_kingdom_heading.visible = not (open or short_body or expanded_maps)
	_civilization_button.visible = not (open or (expanded_maps and compact))
	map_summary_label.visible = open
	map_summary_label.add_theme_font_size_override("font_size", 13 if compact else 15)
	_map_choice_button.visible = not open
	_map_cards.visible = open or expanded_maps
	_map_cards.columns = MapData.MAP_ARCHETYPES.size() if open else 3
	_map_choice_button.custom_minimum_size.y = 48 if expanded_maps else (80 if minimal_maps else (100 if compact else 144))
	# Beside the options the two cards fill their column together.
	var fills: bool = not (short_body or expanded_maps or available.size.x < 500)
	for card: Button in [_civilization_button, _map_choice_button]:
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL if fills else Control.SIZE_FILL
	_selected_map_preview.custom_minimum_size.x = 72 if minimal_maps else (112 if compact else 130)
	_selected_map_preview.size_flags_horizontal = Control.SIZE_FILL
	_selected_map_name.add_theme_font_size_override("font_size", 16 if compact else 22)
	_selected_map_detail.add_theme_font_size_override("font_size", 12 if compact else 14)
	var max_width: float = 1280.0
	if available.size.x > max_width:
		available.position.x += (available.size.x - max_width) * 0.5
		available.size.x = max_width
	_frame_rect = available
	_root_margin.position = available.position
	_root_margin.size = available.size
	_shell.add_theme_constant_override("separation", (9 if open else 6) if compact else 14)
	_setup.add_theme_constant_override("separation", 14 if open or not compact else 6)
	_columns.add_theme_constant_override("separation", 14 if open else (18 if compact else 24))
	_columns.size_flags_stretch_ratio = 0.6 if open else 1.0
	_map_cards.add_theme_constant_override("h_separation", 6 if compact else 12)
	_map_cards.add_theme_constant_override("v_separation", 6 if compact else 12)
	_map_panel.add_theme_constant_override("separation", 4 if compact else 8)
	_options_panel.custom_minimum_size.x = 236 if compact else 310
	# The settings scroll, so their frame has no height of its own: shrunk to fit it closed over every choice.
	_options_panel.size_flags_vertical = Control.SIZE_FILL
	for choices: BoxContainer in [_solo_choices, _ways_in, _room_facts]:
		choices.vertical = not open
		choices.add_theme_constant_override("separation", 12 if open else (6 if compact else 8))
	_footer.custom_minimum_size.y = 48 if open else 0
	_options_body.add_theme_constant_override("separation", 6 if compact else 12)
	_solo_options.add_theme_constant_override("separation", 4 if compact else 8)
	_columns.vertical = open or available.size.x < 500
	_page_title.add_theme_font_size_override("font_size", THEME.TITLE_SIZE_COMPACT if compact else THEME.TITLE_SIZE)
	_header.add_theme_constant_override("separation", 8 if compact else 16)
	_solo_tab.custom_minimum_size.x = 108 if compact else 180
	_online_tab.custom_minimum_size.x = 112 if compact else 180
	for button: Button in [_solo_tab, _online_tab]:
		button.add_theme_font_size_override("font_size", 14 if compact else 16)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var tab_style: StyleBoxFlat = theme.get_stylebox(state, "Button").duplicate()
			tab_style.content_margin_left = 9 if compact else 16
			tab_style.content_margin_right = 9 if compact else 16
			button.add_theme_stylebox_override(state, tab_style)
	_civilization_button.custom_minimum_size = Vector2(0, 48 if minimal_maps else (56 if short_body else (68 if compact else 84)))
	_civilization_picture.get_parent().custom_minimum_size.x = 72 if short_body else (112 if compact else 130)
	_civilization_name.add_theme_font_size_override("font_size", 16 if compact else 20)
	# Utilities in the header bar are round icon buttons at every size.
	settings_button.text = ""
	settings_button.tooltip_text = "Settings"
	settings_button.accessibility_name = "Settings"
	_tabs.add_theme_constant_override("separation", 6 if compact else 8)
	# On a phone wide enough for a name in one line both rows fit without scrolling.
	var low_tiles: bool = compact and not short_body and available.size.x >= 690.0
	for i: int in _map_buttons.size():
		_map_buttons[i].custom_minimum_size.y = 88 if open else (83 if low_tiles else (106 if compact else 156))
		_map_previews[i].visible = true
		_map_previews[i].custom_minimum_size.y = 56 if open else (50 if compact else 86)
		_map_names[i].text = MapData.get_archetype_name(i) if open or low_tiles else MapData.get_archetype_name(i).replace(" ", "\n")
		_map_names[i].add_theme_font_size_override("font_size", 14 if compact else (18 if available.size.x >= 900.0 else 16))
		# The selected border carries state; traits already appear on the closed
		# choice. Avoid a third text row spilling below the illustrated card.
		_map_badges[i].visible = false
		_map_badges[i].add_theme_font_size_override("font_size", 10 if compact else 12)
	_home.add_theme_constant_override("separation", 24 if compact else 64)
	_home_actions.custom_minimum_size.x = minf(310, available.size.x * 0.43)
	_home_actions.add_theme_constant_override("separation", 8 if compact else 14)
	_new_game_button.custom_minimum_size.y = 48 if _has_solo_save() else (54 if compact else 64)
	_resume_button.custom_minimum_size.y = 64 if compact else 76
	_resume_button.add_theme_font_size_override("font_size", 15 if compact else 18)
	_online_button.custom_minimum_size.y = 48 if compact else 54
	title_label.text = "Pocket Kingdoms" if compact else "Pocket\nKingdoms"
	title_label.add_theme_font_size_override("font_size", 34 if compact else 60)
	_brand_logo.custom_minimum_size.y = 86 if compact else 138
	promise_label.add_theme_font_size_override("font_size", 22 if compact else 30)
	promise_label.text = "Choose your battle" if compact else "Your kingdom\nawaits."
	_selection_summary.add_theme_font_size_override("font_size", 13 if compact else 16)
	start_button.custom_minimum_size.x = 158 if compact else 200
	start_button.custom_minimum_size.y = 48 if compact else 56
	var advanced_size := Vector2(minf(560, _active_safe_area.size.x - 20), minf(520, _active_safe_area.size.y - 16))
	_advanced_card.position = _active_safe_area.get_center() - advanced_size * 0.5
	_advanced_card.size = advanced_size
	if available.size.x < 500:
		_home.vertical = true
		_home_actions.custom_minimum_size.x = 0
		_hero_art.custom_minimum_size.y = 90
	else:
		_home.vertical = false
		_hero_art.custom_minimum_size.y = 0
	# Where the network speaks and who holds the rival's place follow the layout.
	_refresh_selection()
	call_deferred("_sync_browser_header")


func _get_browser_header_width(viewport_size: Vector2) -> float:
	if not OS.has_feature("web") or viewport_size.x <= 0.0:
		return -1.0
	var normalized: Variant = JavaScriptBridge.eval("window.PocketWebShell && window.PocketWebShell.getMenuHeaderWidth ? window.PocketWebShell.getMenuHeaderWidth(%f) : -1;" % viewport_size.x, true)
	if not (normalized is float or normalized is int) or not is_finite(float(normalized)) or float(normalized) < 0.0:
		return -1.0
	return float(normalized) * viewport_size.x


func _sync_browser_header() -> void:
	if not _browser_header_enabled or not is_inside_tree():
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var slot: Rect2 = _browser_header_space.get_global_rect()
	var settings: Rect2 = settings_button.get_global_rect()
	var bounds: Array[float] = [slot.position.x / viewport_size.x, settings.position.y / viewport_size.y, slot.size.x / viewport_size.x, settings.size.y / viewport_size.y]
	JavaScriptBridge.eval("window.PocketWebShell && window.PocketWebShell.setMenuHeader && window.PocketWebShell.setMenuHeader(%s);" % JSON.stringify(bounds), true)


func _queue_frame_reflow() -> void:
	if _frame_reflow_queued:
		return
	_frame_reflow_queued = true
	call_deferred("_restore_frame_size")


func _restore_frame_size() -> void:
	_frame_reflow_queued = false
	if not is_inside_tree() or not _frame_rect.has_area():
		return
	# First-show autowrap can briefly inflate a manually sized Container. Once
	# its minimum settles, restore the viewport allocation instead of retaining
	# that transient height and stretching the map cards off screen.
	_root_margin.size = _frame_rect.size
	call_deferred("_sync_browser_header")


static func _menu_frame_rect(safe_area: Rect2, margin: float, top_clearance: float) -> Rect2:
	var available: Rect2 = safe_area.grow(-margin)
	if top_clearance > available.position.y:
		available.size.y -= top_clearance - available.position.y
		available.position.y = top_clearance
	return available


func _get_safe_area_rect(viewport_size: Vector2) -> Rect2:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	if OS.has_feature("web"):
		return WEB_SHELL_BRIDGE.get_safe_area_rect(viewport_size)
	if not OS.has_feature("mobile"):
		return viewport_rect
	var safe_rect: Rect2i = DisplayServer.get_display_safe_area()
	var screen_id: int = DisplayServer.SCREEN_OF_MAIN_WINDOW
	return map_display_safe_area_to_viewport(Rect2(safe_rect), Rect2(Vector2(DisplayServer.screen_get_position(screen_id)), Vector2(DisplayServer.screen_get_size(screen_id))), viewport_size)


static func map_display_safe_area_to_viewport(raw_safe_area: Rect2, display_rect: Rect2, viewport_size: Vector2) -> Rect2:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	if not raw_safe_area.has_area() or not display_rect.has_area():
		return viewport_rect
	var clipped: Rect2 = raw_safe_area.intersection(display_rect)
	if not clipped.has_area():
		return viewport_rect
	var factor := viewport_size / display_rect.size
	return Rect2((clipped.position - display_rect.position) * factor, clipped.size * factor).intersection(viewport_rect)


func _refresh_main_menu_diagnostics() -> void:
	if not is_inside_tree() or not is_instance_valid(start_button) or OS.has_feature("production"):
		return
	main_menu_diagnostics = {
		"ready": is_node_ready(), "screen": _screen, "mode": _mode,
		"title": title_label.text, "map_summary": map_summary_label.text,
		"selected_map_archetype": int(_session.get("match_map_archetype")) if _is_room_open() else GameManager.selected_map_archetype,
		"selected_difficulty": _selected_difficulty, "selected_population_limit": _selected_population_limit,
		"selected_civilization": _draft_civilization(), "selected_opponent_civilization": GameManager.selected_opponent_civilization,
		"civilization_button": _control_diag(_civilization_button), "civilization_picker_open": is_instance_valid(_civilization_picker),
		"compact_layout": _compact_layout, "open_layout": _open_layout, "kingdom_choices": _button_diagnostics(_kingdom_cards),
		"viewport_width": get_viewport().get_visible_rect().size.x, "viewport_height": get_viewport().get_visible_rect().size.y,
		"safe_area": {"x": _active_safe_area.position.x, "y": _active_safe_area.position.y, "width": _active_safe_area.size.x, "height": _active_safe_area.size.y},
		"main_menu_bounds": _control_diag(_root_margin), "kingdom_preview": _control_diag(_hero),
		"start_button": _control_diag(start_button), "new_game_button": _control_diag(_new_game_button),
		"settings_button": _control_diag(settings_button), "guided_opening_toggle": _control_diag(guided_opening_toggle),
		"seed_input": _control_diag(seed_input), "random_seed_button": _control_diag(random_seed_button),
		"difficulty_option": _control_diag(difficulty_option), "difficulty_choices": _button_diagnostics(_difficulty_buttons),
		"map_choices": _button_diagnostics(_map_buttons), "map_picker_expanded": _map_picker_expanded,
		"selected_map_button": _control_diag(_map_choice_button), "population_choices": _button_diagnostics(_population_buttons),
		"settings_open": is_instance_valid(_shared_settings), "room_open": _is_room_open(),
		"web_update_safe": _web_update_safe,
	}


func _button_diagnostics(buttons: Array[Button]) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for button: Button in buttons:
		results.append(_control_diag(button))
	return results


func _control_diag(control: Control) -> Dictionary:
	var rect: Rect2 = control.get_global_rect()
	return {"name": control.name, "path": str(control.get_path()), "visible": control.is_visible_in_tree(), "disabled": control.disabled if control is BaseButton else false, "x": rect.position.x, "y": rect.position.y, "width": rect.size.x, "height": rect.size.y, "within_viewport": Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).grow(0.5).encloses(rect), "within_safe_area": _active_safe_area.grow(0.5).encloses(rect)}
