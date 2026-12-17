extends ColorRect
## Compare a kingdom's actual tradeoffs before committing the match draft.

signal chosen(civilization: int)
signal closed()

const THEME := preload("res://scripts/ui/kingdom_theme.gd")
const WEB := preload("res://scripts/ui/web_shell_bridge.gd")
const BANNER := preload("res://scripts/ui/kingdom_banner.gd")
var selected: int = 0
var heading: String = "Choose your kingdom"
var _panel: PanelContainer
var _panel_size := Vector2.ZERO
var _cards: Array[Button] = []
var _title: Label
var _row: HBoxContainer
var _summary: VBoxContainer
var _captions: Label
var _abilities: Button
var _ability: Label
var _ability_text: Label
var _research: Label
var _research_text: Label
var _lore: Label
var _lore_text: Label
var _tagline: Label
var _detail: Label
var _portrait: TextureRect
var _confirm: Button
var _scroll: ScrollContainer
var _closing: bool = false


static func open(parent: Node, civilization: int, title: String = "Choose your kingdom") -> Control:
	var picker: Control = load("res://scripts/ui/civilization_picker.gd").new()
	picker.name = "CivilizationPicker"
	picker.set("selected", CivilizationData.normalize(civilization))
	picker.set("heading", title)
	parent.add_child(picker)
	return picker


func _ready() -> void:
	WEB.set_update_safe(false)
	WEB.set_controls_visible(false)
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 200
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	color = THEME.SCRIM
	theme = THEME.create_menu_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.name = "KingdomComparison"
	_panel.add_theme_stylebox_override("panel", THEME.modal_style())
	add_child(_panel)
	_panel.minimum_size_changed.connect(_fit_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_panel.add_child(column)
	_title = _label(heading, 22)
	column.add_child(THEME.make_header_bar(_title))
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 8)
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_row)
	for id: int in CivilizationData.ORDERED_IDS:
		var card := BANNER.new()
		card.setup(id)
		card.pressed.connect(select_civilization.bind(id))
		_row.add_child(card)
		_cards.append(card)

	_summary = VBoxContainer.new()
	_summary.add_theme_constant_override("separation", 4)
	column.add_child(_summary)
	_tagline = _heading("Signature")
	_summary.add_child(_tagline)
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", 12)
	_summary.add_child(facts)
	_captions = _label("Economy\nTradeoff", 16)
	_captions.add_theme_color_override("font_color", THEME.TEAL)
	facts.add_child(_captions)
	_detail = _label("", 16)
	_detail.name = "KingdomTradeoffs"
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.add_child(_detail)
	for label: Label in [_captions, _detail]:
		label.add_theme_constant_override("line_spacing", 3)
		label.add_theme_font_override("font", THEME.FONT_MEDIUM)
	_build_abilities(column)
	var cancel := Button.new()
	cancel.name = "CancelKingdomButton"
	cancel.text = "Back"
	cancel.icon = load("res://assets/ui/icons/back.svg")
	cancel.add_theme_constant_override("icon_max_width", 18)
	cancel.custom_minimum_size = Vector2(96, 48)
	cancel.pressed.connect(close)
	THEME.apply_menu_secondary(cancel)
	_confirm = Button.new()
	_confirm.name = "ChooseKingdomButton"
	_confirm.custom_minimum_size = Vector2(220, 48)
	_confirm.pressed.connect(_choose)
	_abilities = Button.new()
	_abilities.name = "KingdomAbilities"
	_abilities.text = "Abilities"
	_abilities.icon = load("res://assets/ui/icons/info.svg")
	_abilities.add_theme_constant_override("icon_max_width", 18)
	_abilities.custom_minimum_size.x = 120
	_abilities.pressed.connect(_toggle_abilities)
	THEME.apply_menu_secondary(_abilities)
	column.add_child(THEME.make_footer([cancel, _abilities], _confirm))
	var focus_order: Array[Control] = []
	for card: Button in _cards:
		focus_order.append(card)
	focus_order.append(cancel)
	focus_order.append(_abilities)
	focus_order.append(_confirm)
	for index: int in focus_order.size():
		var control: Control = focus_order[index]
		control.focus_next = control.get_path_to(focus_order[(index + 1) % focus_order.size()])
		control.focus_previous = control.get_path_to(focus_order[posmod(index - 1, focus_order.size())])
	select_civilization(selected)
	get_viewport().size_changed.connect(_layout)
	WEB.watch_safe_area(self, _layout)
	_layout()
	for card: Button in _cards:
		if card.button_pressed:
			card.grab_focus()
			break


func _label(text: String, size_value: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size_value)
	return label


func _heading(node_name: String) -> Label:
	var label := _label("", 17)
	label.name = node_name
	label.add_theme_font_override("font", THEME.FONT_MEDIUM)
	label.add_theme_color_override("font_color", THEME.GOLD)
	return label


func _build_abilities(column: VBoxContainer) -> void:
	_scroll = ScrollContainer.new()
	_scroll.name = "KingdomDetailsScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.hide()
	column.add_child(_scroll)
	var comparison := HBoxContainer.new()
	comparison.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	comparison.add_theme_constant_override("separation", 14)
	_scroll.add_child(comparison)
	_portrait = TextureRect.new()
	_portrait.name = "SignaturePortrait"
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	comparison.add_child(_portrait)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 5)
	comparison.add_child(details)
	_ability = _heading("Ability")
	_ability_text = _label("", 15)
	_research = _heading("Research")
	_research_text = _label("", 15)
	_lore = _heading("Story")
	_lore_text = _label("", 15)
	for label: Label in [_ability, _ability_text, _research, _research_text, _lore, _lore_text]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_child(label)


func _toggle_abilities() -> void:
	var reading := not _scroll.visible
	_scroll.visible = reading
	_summary.visible = not reading
	_scroll.scroll_vertical = 0
	_abilities.text = "Compare" if reading else "Abilities"
	_abilities.accessibility_name = "Compare kingdoms" if reading else "Abilities, research and story"
	_row.size_flags_vertical = Control.SIZE_FILL if reading else Control.SIZE_EXPAND_FILL
	for card: Button in _cards:
		card.call("show_compact", reading)


func select_civilization(id: int) -> void:
	if _closing:
		return
	selected = CivilizationData.normalize(id)
	var definition: Dictionary = CivilizationData.get_definition(selected)
	for index: int in _cards.size():
		var is_selected: bool = CivilizationData.ORDERED_IDS[index] == selected
		_cards[index].set_pressed_no_signal(is_selected)
		_cards[index].queue_redraw()
		if is_selected:
			_portrait.texture = _cards[index].get("hero") as Texture2D
	_tagline.text = definition.signature
	_detail.text = "%s\n%s" % [definition.strengths, definition.weakness]
	_detail.accessibility_name = "Economy. %s. Tradeoff. %s." % [definition.strengths, definition.weakness]
	var tech: Dictionary = TechData.get_research_definition(CivilizationData.get_unique_tech(selected))
	var age := clampi(int(tech.age_required) - 1, 0, SkirmishData.AGE_NAMES.size() - 1)
	# Emplace contains a second colon and research can span several sentences.
	# Only peel off the heading, keeping the complete rule if there isn't one.
	var ability := UnitAbilities.describe_for_civilization(selected).split(": ", true, 1)
	_ability.text = str(definition.signature).get_slice(" — ", 0)
	if ability.size() == 2:
		_ability.text += " · " + ability[0]
	var action := ability[-1]
	_ability_text.text = action.left(1).to_upper() + action.substr(1)
	_research.text = "%s · %s · %s" % [tech.name, BuildingData.get_building_name(int(tech.building_type)), SkirmishData.AGE_NAMES[age]]
	var research := str(tech.details).split(". ", true, 1)
	_research_text.text = research[1] if research.size() == 2 and research[0].ends_with("unique technology") else str(tech.details)
	_lore.text = definition.tagline
	_lore_text.text = definition.description
	_confirm.text = "Choose " + str(definition.name)
	_confirm.accessibility_name = "Confirm " + str(definition.name)
	_scroll.scroll_vertical = 0


func apply_mobile_layout(viewport_size: Vector2, safe_area: Rect2) -> void:
	var safe: Rect2 = safe_area.intersection(Rect2(Vector2.ZERO, viewport_size))
	if not safe.has_area():
		safe = Rect2(Vector2.ZERO, viewport_size)
	var available: Rect2 = safe.grow(-8)
	var width_value := minf(960, available.size.x)
	var height_value := minf(530, available.size.y)
	var compact := height_value < 400 or width_value < 700
	var narrow := width_value < 590
	var padding := 8 if narrow else (12 if compact else 20)
	var panel_style: StyleBoxFlat = _panel.get_theme_stylebox("panel")
	panel_style.set_content_margin_all(padding)
	(_row.get_parent() as VBoxContainer).add_theme_constant_override("separation", 6 if compact else 12)
	_title.add_theme_font_size_override("font_size", THEME.TITLE_SIZE_COMPACT if compact else THEME.TITLE_SIZE)
	_confirm.custom_minimum_size.x = 176 if narrow else 220
	_portrait.custom_minimum_size = Vector2.ONE * (80 if narrow else (110 if compact else 150))
	# Size against the longest kingdom, not the current kingdom. Swapping
	# kingdoms must not shift the illustrations or action targets.
	var text_width := width_value - padding * 2 - 16
	var px := 15 if compact else 18
	while px > 12 and not _facts_fit(px, text_width):
		px -= 1
	for label: Label in [_detail, _captions]:
		label.add_theme_font_size_override("font_size", px)
	_tagline.add_theme_font_size_override("font_size", px + 2)
	for label: Label in [_ability_text, _research_text, _lore_text]:
		label.add_theme_font_size_override("font_size", 14 if compact else 17)
	_panel_size = Vector2(width_value, height_value)
	_panel.position = available.get_center() - _panel_size * 0.5
	_fit_panel()


func _fit_panel() -> void:
	# A newly arrived safe area can shrink the label font. Containers drop
	# their previous minimum one layout pass later. Refit after that signal
	# without discarding the host's insets or changing the font again.
	if _panel_size != Vector2.ZERO and not _panel.size.is_equal_approx(_panel_size):
		_panel.size = _panel_size


func _facts_fit(px: int, width: float) -> bool:
	var font := THEME.FONT_MEDIUM
	var key := font.get_string_size("Economy", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	for id: int in CivilizationData.ORDERED_IDS:
		var data: Dictionary = CivilizationData.DEFINITIONS[id]
		for line: String in [data.strengths, data.weakness]:
			if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + key > width:
				return false
		if font.get_string_size(data.signature, HORIZONTAL_ALIGNMENT_LEFT, -1, px + 2).x > width:
			return false
	return true


func _layout() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, WEB.get_safe_area_rect(viewport_size))


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("cancel"):
		get_viewport().set_input_as_handled()
		close()


func _choose() -> void:
	_dismiss(true)


func close() -> void:
	_dismiss(false)


func _dismiss(confirm: bool) -> void:
	if _closing:
		return
	_closing = true
	# Hide before the owner clears its reference. Rapid reopen/confirm cannot
	# leave a second visible modal or commit this queued-for-deletion instance.
	hide()
	set_process_input(false)
	if confirm:
		chosen.emit(selected)
	closed.emit()
	queue_free()
