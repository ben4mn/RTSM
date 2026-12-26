extends ColorRect
## Shared preferences surface. A paused match remains paused beneath this panel.

signal closed()

const THEME := preload("res://scripts/ui/kingdom_theme.gd")
const SECTIONS: Array[String] = ["Audio", "Controls", "Display", "Guide"]
const SCALE_VALUES: Array[float] = [1.0, 1.075, 1.15]
const SENSITIVITY_VALUES: Array[float] = [0.75, 1.0, 1.25]
var from_match: bool = false
var _panel: PanelContainer
var _body: VBoxContainer
var _scroll: ScrollContainer
var _tabs: Array[Button] = []
var _section: int = 0
var _status: Label
var _safe_area: Rect2
var _closing: bool = false
var _setting_rows: Array[BoxContainer] = []


static func open(parent: Node, in_match: bool = false) -> Control:
	var existing: Control = parent.get_node_or_null("SettingsPanel") as Control
	if existing != null:
		return existing
	var panel: Control = load("res://scripts/ui/settings_panel.gd").new()
	panel.name = "SettingsPanel"
	panel.set("from_match", in_match)
	parent.add_child(panel)
	return panel


func _ready() -> void:
	preload("res://scripts/ui/web_shell_bridge.gd").set_update_safe(false)
	preload("res://scripts/ui/web_shell_bridge.gd").set_controls_visible(false)
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 200
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	color = THEME.SCRIM
	theme = THEME.create_menu_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.name = "PreferencesCard"
	var panel_style: StyleBoxFlat = THEME.modal_style()
	panel_style.content_margin_top = 6
	panel_style.content_margin_bottom = 6
	panel_style.content_margin_left = 4
	panel_style.content_margin_right = 4
	_panel.add_theme_stylebox_override("panel", panel_style)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.mouse_force_pass_scroll_events = false
	add_child(_panel)
	var margin := MarginContainer.new()
	for edge: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 10 if edge in ["left", "right"] else 4)
	_panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	margin.add_child(column)
	var heading := Label.new()
	heading.name = "SettingsTitle"
	heading.text = "Settings"
	heading.accessibility_name = "Settings and Guide"
	column.add_child(THEME.make_header_bar(heading))
	heading.add_theme_font_size_override("font_size", THEME.TITLE_SIZE_COMPACT)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 5)
	column.add_child(tabs)
	var group := ButtonGroup.new()
	for i: int in SECTIONS.size():
		var button := Button.new()
		button.name = SECTIONS[i] + "Tab"
		button.text = SECTIONS[i]
		button.custom_minimum_size = Vector2(0, 48)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 15)
		button.toggle_mode = true
		button.button_group = group
		THEME.apply_choice(button)
		button.pressed.connect(_show_section.bind(i))
		tabs.add_child(button)
		_tabs.append(button)
	_scroll = ScrollContainer.new()
	_scroll.name = "SettingsScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_scroll.mouse_force_pass_scroll_events = false
	column.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.name = "SectionBody"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 4)
	_scroll.add_child(_body)
	var reset := _button("Reset", "ResetDefaultsButton", _reset_application_preferences)
	THEME.apply_tertiary(reset)
	reset.accessibility_name = "Reset application settings to defaults"
	reset.tooltip_text = reset.accessibility_name
	reset.pressed.connect(func() -> void:
		_show_section(_section)
		_status.text = "Defaults restored"
	)
	_status = Label.new()
	_status.text = "Changes save automatically"
	THEME.apply_note(_status, 12)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var done := _button("Done", "SettingsDoneButton", close)
	done.custom_minimum_size.x = 120
	var footer: HBoxContainer = THEME.make_footer([reset, _status], done)
	# The status line takes the room; no extra spacer between it and Done.
	footer.get_node("FooterSpacer").queue_free()
	column.add_child(footer)
	get_viewport().size_changed.connect(_layout)
	preload("res://scripts/ui/web_shell_bridge.gd").watch_safe_area(self, _layout)
	_show_section(0)
	_layout()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if _closing:
		return
	_closing = true
	preload("res://scripts/ui/web_shell_bridge.gd").set_controls_visible(true)
	GameManager.save_preferences()
	# The owner restores its own update gate: a menu may still contain a live
	# multiplayer room, and an in-match panel must keep reloads blocked.
	closed.emit()
	queue_free()


func _layout() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var safe := Rect2(Vector2.ZERO, viewport_size)
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_method("_get_safe_area_rect"):
			safe = ancestor.call("_get_safe_area_rect", viewport_size)
			break
		ancestor = ancestor.get_parent()
	apply_mobile_layout(viewport_size, safe)


func apply_mobile_layout(viewport_size: Vector2, safe: Rect2) -> void:
	_safe_area = safe.intersection(Rect2(Vector2.ZERO, viewport_size))
	if not _safe_area.has_area():
		_safe_area = Rect2(Vector2.ZERO, viewport_size)
	var card_size := Vector2(minf(660.0, _safe_area.size.x - 16.0), minf(550.0, _safe_area.size.y - 12.0))
	_panel.position = _safe_area.position + (_safe_area.size - card_size) * 0.5
	_panel.size = card_size
	for row: BoxContainer in _setting_rows:
		row.vertical = card_size.x < 480
		(row.get_child(0) as Control).custom_minimum_size.x = 0 if row.vertical else 128


func _show_section(index: int) -> void:
	_section = index
	_setting_rows.clear()
	for i: int in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == index)
	for child: Node in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	match index:
		0: _build_audio()
		1: _build_controls()
		2: _build_display()
		3: _build_guide()
	_status.text = "Tap a line to read it" if index == 3 else "Changes save automatically"
	var reset: Button = find_child("ResetDefaultsButton", true, false) as Button
	if reset != null:
		reset.visible = index != 3
	# Keep the safe area supplied by the owning menu/HUD when changing a tab.
	# A viewport alone cannot recover the browser toolbar or display cutout.
	if _safe_area.has_area():
		apply_mobile_layout(get_viewport().get_visible_rect().size, _safe_area)
	else:
		_layout()


func _build_guide() -> void:
	_body.add_child(ButtonLegend.new())
	_body.add_child(PlaceLegend.new())
	for entry: Array in preload("res://scripts/ui/field_guide.gd").entries():
		var column := VBoxContainer.new()
		column.name = "Guide_" + str(entry[0])
		_body.add_child(column)
		var button := Button.new()
		button.name = "LearnButton"
		# Let the ScrollContainer cancel a row tap when it turns into a swipe.
		button.mouse_filter = Control.MOUSE_FILTER_PASS
		button.theme = theme
		CommandIcons.apply(button, entry[0], "Learn: " + str(entry[1]), entry[1])
		# Guide rows are disclosure fields: same soft shape as every dropdown.
		THEME.apply_field(button)
		button.toggle_mode = true
		button.custom_minimum_size.y = 48
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 15)
		column.add_child(button)
		var explanation := Label.new()
		explanation.name = "Explanation"
		explanation.text = entry[2]
		explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		explanation.add_theme_font_size_override("font_size", 14)
		explanation.add_theme_color_override("font_color", THEME.PARCHMENT)
		explanation.mouse_filter = Control.MOUSE_FILTER_IGNORE
		explanation.visible = false
		column.add_child(explanation)
		button.toggled.connect(func(expanded: bool) -> void:
			explanation.visible = expanded
			button.accessibility_name = ("Hide: " if expanded else "Learn: ") + str(entry[1])
		)



func _build_audio() -> void:
	var row := HBoxContainer.new()
	for setting: Array in [["Sound enabled", "audio_enabled"], ["Voices", "voices_enabled"]]:
		_toggle(setting[0], setting[1])
		var toggle: Control = _body.get_child(-1)
		_body.remove_child(toggle)
		row.add_child(toggle)
		toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	row.add_child(_button("Preview", "AudioPreviewButton", AudioManager.preview))
	_volume("Master", "master_volume")
	_volume("Music", "music_volume")
	_volume("World effects", "sfx_volume")
	_volume("UI & alerts", "ui_alert_volume")


func _build_controls() -> void:
	_choice("Map speed", "camera_speed_scale", ["Relaxed", "Standard", "Fast"], SENSITIVITY_VALUES)
	_choice("Zoom speed", "zoom_sensitivity_scale", ["Relaxed", "Standard", "Fast"], SENSITIVITY_VALUES)
	_toggle("Hold buttons", "hold_shortcuts_enabled")
	_note("Hold a soldier to train more. Hold Train, Build or Age up and the bar closes when you let go. Switched off, everything works with taps.")
	_toggle("Vibration", "haptics_enabled")



func _build_display() -> void:
	_choice("Text and button size", "ui_scale", ["Standard", "Large", "Extra Large"], SCALE_VALUES)
	_toggle("Reduced motion", "reduced_motion")
	_toggle("Reduced flashes", "reduced_flashes")
	_toggle("Marks under feet", "clearer_player_markers")


func _row(label_text: String) -> HBoxContainer:
	var wrapper := BoxContainer.new()
	wrapper.add_theme_constant_override("separation", 8)
	_body.add_child(wrapper)
	_setting_rows.append(wrapper)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size.x = 128
	label.add_theme_font_size_override("font_size", 15)
	wrapper.add_child(label)
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 48
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	wrapper.add_child(row)
	return row


func _toggle(label: String, property: String) -> void:
	var toggle := CheckButton.new()
	toggle.name = property.to_pascal_case() + "Toggle"
	toggle.text = label
	toggle.custom_minimum_size.y = 48
	toggle.add_theme_font_size_override("font_size", 15)
	toggle.set_pressed_no_signal(bool(GameManager.get(property)))
	toggle.toggled.connect(func(value: bool) -> void:
		GameManager.set(property, value)
		_save()
	)
	_body.add_child(toggle)


func _volume(label: String, property: String) -> void:
	var row := _row(label)
	var slider := HSlider.new()
	slider.name = property.to_pascal_case() + "Slider"
	slider.custom_minimum_size = Vector2(72, 48)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 5
	slider.scrollable = false
	slider.value = float(GameManager.get(property)) * 100.0
	row.add_child(slider)
	var value := Label.new()
	value.custom_minimum_size.x = 44
	value.add_theme_font_size_override("font_size", 14)
	value.text = "%d%%" % slider.value
	row.add_child(value)
	slider.value_changed.connect(func(amount: float) -> void:
		GameManager.set(property, amount / 100.0)
		value.text = "%d%%" % amount
		GameManager.apply_preferences()
	)
	slider.drag_ended.connect(func(_changed: bool) -> void: _save())
	if property != "master_volume":
		var mute_property: String = str({"sfx_volume": "sfx_muted", "music_volume": "music_muted"}.get(property, "ui_alert_muted"))
		var mute := CheckButton.new()
		mute.name = mute_property.to_pascal_case() + "Toggle"
		mute.text = "Mute"
		mute.custom_minimum_size = Vector2(76, 48)
		mute.add_theme_font_size_override("font_size", 13)
		mute.set_pressed_no_signal(bool(GameManager.get(mute_property)))
		mute.toggled.connect(func(enabled: bool) -> void:
			GameManager.set(mute_property, enabled)
			_save()
		)
		row.add_child(mute)


func _choice(label: String, property: String, labels: Array, values: Array) -> void:
	var row := _row(label)
	var choice := OptionButton.new()
	choice.name = property.to_pascal_case() + "Option"
	choice.custom_minimum_size = Vector2(190, 48)
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.add_theme_font_size_override("font_size", 15)
	var current: float = float(GameManager.get(property))
	var nearest: int = 0
	for i: int in labels.size():
		choice.add_item(str(labels[i]))
		if absf(float(values[i]) - current) < absf(float(values[nearest]) - current):
			nearest = i
	choice.select(nearest)
	choice.item_selected.connect(func(i: int) -> void:
		GameManager.set(property, values[i])
		_save()
	)
	row.add_child(choice)


func _note(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", THEME.MUTED)
	_body.add_child(label)
	return label


func _button(text: String, node_name: String, callback: Callable) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(90, 48)
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(callback)
	return button


func _save() -> void:
	GameManager.apply_preferences()
	_status.text = "Saved" if GameManager.save_preferences() else "Could not save preferences"


func _reset_application_preferences() -> void:
	# Reset application preferences without changing the draft game being created.
	var match_keys: Array[String] = ["selected_difficulty", "selected_rival", "selected_population_limit", "selected_map_seed", "selected_map_archetype", "selected_match_mode", "guided_opening_enabled", "lessons_left"]
	var draft: Dictionary = {}
	for key: String in match_keys:
		draft[key] = GameManager.get(key)
	GameManager.reset_preferences()
	for key: String in match_keys:
		GameManager.set(key, draft[key])
	GameManager.save_preferences()
