class_name StrategyOverview
extends Control
## Selection-independent, paid economy/production and two deliberate army groups.
## All mutations are requests: the controller revalidates current ownership/state.

signal surface_requested(surface: String)
signal world_gesture_cancel_requested()
signal base_requested()
signal army_requested()
signal army_focus_requested()
signal scouts_requested()
signal idle_requested()
signal trader_requested()
signal timber_requested()
signal allocation_requested(source: String, destination: String)
signal levy_requested(building: BuildingBase)
signal training_requested(building: Node2D, unit_type: int)
signal cancellation_requested(building: Node2D, index: int)
signal repeat_requested(building: Node2D, enabled: bool)
signal rally_requested(building: Node2D)
signal sacred_rally_requested(building: Node2D)
signal field_rally_requested(destination: String)
signal field_build_requested(unit_type: int, source: Rect2)
signal farm_requested()
signal home_farm_requested(price: int)
signal barracks_requested()
## I2: the Economy sheet's build row. `building_type` < 0 opens the full Build
## menu; otherwise that building goes straight to placement. The nearest free
## worker builds unless villagers are selected.
signal build_requested(building_type: int)
## I2: the persistent "back to work" chip beside the idle chip.
signal back_to_work_requested()
signal save_group_requested(index: int)
signal recall_group_requested(index: int)
## Research page (Round 2 B): one tap starts `research_id` in `building`.
signal research_requested(building: Node2D, research_id: String)

const SOURCES: PackedStringArray = ["idle", "food", "wood", "gold"]
const RESOURCES: PackedStringArray = ["food", "wood", "gold"]
const RAIL_BUTTON_SIZE := CommandIcons.TARGET_SIZE
const RAIL_GAP := CommandIcons.GAP
const RAIL_BUTTON_COUNT := 3
const RAIL_WIDTH := RAIL_BUTTON_SIZE * RAIL_BUTTON_COUNT + RAIL_GAP * (RAIL_BUTTON_COUNT - 1)
const ACTION_TILE := preload("res://scripts/ui/compact_action_tile.gd")
const BATTLE_RECEIPTS := preload("res://scripts/main/battle_receipts.gd")
const DOUBLE_TAP := preload("res://scripts/ui/double_tap_gesture.gd")
const JOB_CHIP_WIDTH := 64.0
const JOB_CHIP_MIN_WIDTH := 54.0
const TRAIN_CARD_WIDTH := 84.0
const SHEET_MAX_WIDTH := 300.0
const BUILD_TILE_SIZE := Vector2(64, 56)
const TIMBER_RECEIPT_SECONDS := 1.2
const FARM_BURST_MSEC := 1500
var rail: HBoxContainer
var panel: PanelContainer
var _title: Label
var _header: HBoxContainer
var _scroll: ScrollContainer
var _economy: VBoxContainer
var _army: VBoxContainer
var _army_notes: VBoxContainer
var _first_army_note_icon: TextureRect
var _first_army_note_title: Label
var _first_army_note_body: Label
var _summary: Label
var _economy_health: Label
var _food_stock: Label
var _farm_blocker: Label
var _farm_button: Button
var _farm_sources: Array[String] = []
var _farm_burst_until_msec: int = 0
var _home_farm: Button
var _home_farm_exit: Timer
var _home_farm_count := 0
var _trade_actions: HBoxContainer
var _trader_button: Button
var _timber_button: Button
var _timber_hold: HUDHoldControl
var _timber_pressed_at: int = -1
var _timber_receipt: Label
var _population: Label
var _feedback: Label
var _feedback_until_msec: int = 0
var _source_buttons: Dictionary = {}
var _destination_buttons: Dictionary = {}
var _producer_list: VBoxContainer
var _producer_rows: Dictionary = {}
var field_recruit_raised: bool = false
var _field_recruit: PanelContainer
var _field_dock_inset: float = 0.0
var _field_tiles: Dictionary = {}
var _field_train_holds: Dictionary[int, HUDHoldControl] = {}
var _field_levy: Button
var _levy_barracks: BuildingBase
var _levy_hold: HUDHoldControl
var _field_safe_rect: Rect2
var _field_advice: Label
var _field_advice_role: int = -1
var field_build_offer: Callable
var _field_build: Button
var _field_build_role: int = -1
var _field_suggests_timber: bool = false
var _field_build_holds: Array[HUDHoldControl] = []
var field_roster_width: Callable
var _field_roster_reserve: float = 0.0
var _field_rally: PanelContainer
var _field_rally_label: Label
var _field_destination: Label
var recruit_rally: Callable
var rally_destinations: Callable
var _inspect_rallies: Button
var _show_rallies := false
var _rally_list: GridContainer
var _field_rally_until_msec: int = 0
var _held_field_rally: String = ""
const FIELD_ROLES := {
	UnitData.UnitType.INFANTRY: "Barracks",
	UnitData.UnitType.ARCHER: "Range",
	UnitData.UnitType.CAVALRY: "Stable",
	UnitData.UnitType.SIEGE: "Workshop",
}
var _group_rows: Dictionary = {}
var _economy_button: Button
var _army_button: Button
## Research is a page of the Economy sheet, opened from the Workers page's
## Tech tile: one launcher fewer on the field. The next age has its own chip
## in the top bar. The tile's badge counts what could be started right now.
var _research_button: Button
var _research_ready: int = 0
## An Army selection arms one quick repeat. A field order can leave the
## whole army selected, so selection alone cannot identify that repeat.
const ARMY_REPEAT_MSEC: int = 1000
const ARMY_HOLD_MSEC: int = 450
var _army_selected_msec: int = -1
var army_roster: Callable
var _army_cue: Label
var _army_cue_style: StyleBoxFlat
var _army_hold_timer: Timer
var _army_hold_consumed: bool = false
var _army_held: bool = false
var _idle_button: Button
var _select_army_button: Button
var _focus_army_button: Button
var _select_scouts_button: Button
var _scout_count: int = -1
var _scout_receipt: Label
var _source: String = "idle"
var _preferred_source: String = ""
var _surface: String = ""
var _snapshot: Dictionary = {}
var _sheet_width: float = SHEET_MAX_WIDTH
var _production_page: bool = false
var _army_recruit_page: bool = true
var _army_page_initialized: bool = false
var _page_layout_signature: String = ""
var _producer_index: int = 0
var _army_producer_index: int = 0
var _economy_producer_id: int = 0
var _army_producer_id: int = 0
var _workers_tab: Button
var _production_tab: Button
var _research_page: bool = false
var _research_list: VBoxContainer
var _research_tiles: Dictionary = {}  # research id ("age" for the age-up) -> Button
var _research_headings: Dictionary = {}  # building type -> Label
var _recruit_tab: Button
var _groups_tab: Button
var _recruit_empty: VBoxContainer
var _barracks_button: Button
var _barracks_blocker: Label
var _previous_producer: Button
var _next_producer: Button
var _info_button: Button
var _details: VBoxContainer
var _detail_lines: Array[Label] = []
var _details_page: bool = false
var _sheet_stale: bool = true
var _last_panel_minimum := Vector2(-1.0, -1.0)
var _tucking: bool = false
var _tucked_train: bool = false
## H: army group chips above the rail (control groups 1-3, shared with the
## keyboard and the Army sheet). Tap selects (twice: camera), hold saves the
## current selection. Only saved groups show; empty slots stay hidden.
const GROUP_CHIP_COUNT: int = 3
const GROUP_CHIP_SIZE := Vector2(52, 40)
const GROUP_CHIP_HOLD_MSEC: int = 450
var group_chips: VBoxContainer
var _group_chip_buttons: Array[Button] = []
var _group_chip_timer: Timer
var _group_chip_held: int = -1
var _group_chip_consumed: bool = false
var _group_chips_wanted: bool = false
## Bottom-left corner of the chip column (above the rail) and the highest
## the column may reach; the column holds only the saved groups.
var _chips_anchor := Vector2.ZERO
var _chips_top_limit: float = 0.0
var _chips_field_visible: bool = false
var _chips_fit: bool = false
## H: a glanceable idle-worker chip above the Economy button (tap: next idle
## worker; tap again before an order: every idle worker).
var idle_chip: Button
var _idle_count: int = 0
## I2: villagers that could go back to a remembered job (fled a raid, rang the
## bell, sheltered, or idled beside an exhausted resource). Fed by TouchEconomy.
var work_chip: Button
var _work_count: int = 0
var _recovering_count: int = 0
var _work_exit: Timer
const SHELTER_HELP := "Hiding includes villagers inside and those fleeing danger. When safe, tap All clear or gold Work to resume."
const NO_SHELTER_CONTACT := -2
var _shelter_contact := NO_SHELTER_CONTACT
var _build_row: HBoxContainer
var _build_menu_button: Button
var _build_house_button: Button
var _build_camp_button: Button


func _ready() -> void:
	set_process(false)
	theme = KingdomTheme.create_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail = HBoxContainer.new()
	rail.name = "StrategyRail"
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_theme_constant_override("separation", int(RAIL_GAP))
	add_child(rail)
	var base := _icon_button("base", "Base: select and view your Town Center", "BaseButton", RAIL_BUTTON_SIZE)
	base.custom_minimum_size.y = RAIL_BUTTON_SIZE
	base.pressed.connect(func() -> void: base_requested.emit())
	rail.add_child(base)
	CommandIcons.apply(base, "base", base.accessibility_name)
	_economy_button = _icon_button("economy", "Economy: manage workers and paid production", "EconomyButton", RAIL_BUTTON_SIZE)
	_economy_button.custom_minimum_size.y = RAIL_BUTTON_SIZE
	_economy_button.toggle_mode = true
	_economy_button.pressed.connect(_on_economy_rail_pressed)
	rail.add_child(_economy_button)
	CommandIcons.apply(_economy_button, "economy", _economy_button.accessibility_name)
	_army_button = _icon_button("army", "Army: select fighters. Tap twice or hold for recruiting and groups.", "ArmyButton", RAIL_BUTTON_SIZE)
	_army_button.custom_minimum_size.y = RAIL_BUTTON_SIZE
	_army_button.toggle_mode = true
	_army_button.pressed.connect(_on_army_rail_pressed)
	_army_button.button_down.connect(_on_army_rail_down)
	_army_button.button_up.connect(func() -> void: _army_held = false)
	_army_button.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.canceled:
			# Touch cancellation may still produce an emulated mouse release.
			_army_held = false
			_army_hold_consumed = true
			_clear_rail_repeat())
	rail.add_child(_army_button)
	CommandIcons.apply(_army_button, "army", _army_button.accessibility_name)
	_army_cue = _label("", 12)
	_army_cue.name = "ArmyNextAction"
	_army_cue.autowrap_mode = TextServer.AUTOWRAP_OFF
	_army_cue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_army_cue.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_army_cue.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	_army_cue.add_theme_color_override("font_color", KingdomTheme.INK)
	_army_cue_style = KingdomTheme.panel_style(KingdomTheme.GOLD, Color.TRANSPARENT, 10)
	_army_cue_style.set_content_margin_all(0)
	_army_cue.add_theme_stylebox_override("normal", _army_cue_style)
	_army_cue.hide()
	_army_button.add_child(_army_cue)
	_army_cue.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_army_cue.offset_left = 2
	_army_cue.offset_right = -2
	_army_cue.offset_top = -23
	_army_cue.offset_bottom = -3
	_build_group_chips()
	_build_home_farm()
	panel = PanelContainer.new()
	panel.name = "StrategyPanel"
	panel.z_index = 60
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	# Header, padding and exhausted scroll gestures belong to the sheet.
	panel.mouse_force_pass_scroll_events = false
	var sheet_style: StyleBoxFlat = FieldStyle.surface(16)
	# A little more cloth around the tiles gives a double tap somewhere to land.
	sheet_style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sheet_style)
	panel.gui_input.connect(_on_gui_contact)
	add_child(panel)
	panel.minimum_size_changed.connect(_on_panel_minimum_changed)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	panel.add_child(body)
	var header := HBoxContainer.new()
	_header = header
	header.add_theme_constant_override("separation", 2)
	body.add_child(header)
	_title = _label("Economy & production", 16)
	KingdomTheme.apply_heading(_title, 16)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_workers_tab = _button("Workers", "WorkersTab", 76)
	_workers_tab.toggle_mode = true
	_workers_tab.pressed.connect(func() -> void: _set_production_page(false))
	header.add_child(_workers_tab)
	_production_tab = _button("Train", "ProductionTab", 58)
	_production_tab.toggle_mode = true
	_production_tab.pressed.connect(func() -> void: _set_production_page(true))
	header.add_child(_production_tab)
	_recruit_tab = _button("Recruit", "RecruitTab", 68)
	_recruit_tab.toggle_mode = true
	_recruit_tab.pressed.connect(func() -> void: _set_army_recruit_page(true))
	header.add_child(_recruit_tab)
	_groups_tab = _button("Groups", "GroupsTab", 66)
	_groups_tab.toggle_mode = true
	_groups_tab.pressed.connect(func() -> void: _set_army_recruit_page(false))
	header.add_child(_groups_tab)
	_previous_producer = _button("‹", "PreviousProducer", 48)
	_previous_producer.add_theme_font_size_override("font_size", 28)
	_previous_producer.tooltip_text = "Previous production building"
	_previous_producer.accessibility_name = _previous_producer.tooltip_text
	_previous_producer.pressed.connect(func() -> void: _step_producer(-1))
	header.add_child(_previous_producer)
	_next_producer = _button("›", "NextProducer", 48)
	_next_producer.add_theme_font_size_override("font_size", 28)
	_next_producer.tooltip_text = "Next production building"
	_next_producer.accessibility_name = _next_producer.tooltip_text
	_next_producer.pressed.connect(func() -> void: _step_producer(1))
	header.add_child(_next_producer)
	_info_button = _icon_button("info", "Show current worker or producer details", "StrategyInfo", 48)
	_info_button.toggle_mode = true
	_info_button.pressed.connect(func() -> void:
		_details_page = not _details_page
		_refresh_pages())
	header.add_child(_info_button)
	var close := _icon_button("close", "Close management panel", "CloseStrategyButton", 48)
	close.pressed.connect(func() -> void: surface_requested.emit(""))
	header.add_child(close)
	_scroll = ScrollContainer.new()
	_scroll.name = "StrategyScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.mouse_force_pass_scroll_events = false
	_scroll.gui_input.connect(_on_gui_contact)
	body.add_child(_scroll)
	# Double-tap the sheet's background to tuck it into its launcher; the
	# launcher brings it back on the same page.
	DOUBLE_TAP.attach([panel, _scroll, body, header], tuck)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(content)
	_economy = VBoxContainer.new()
	_economy.add_theme_constant_override("separation", int(CommandIcons.GAP))
	content.add_child(_economy)
	_build_economy()
	_build_timber_button()
	_trade_actions = HBoxContainer.new()
	_trade_actions.name = "TradeActions"
	header.add_child(_trade_actions)
	_trader_button = _icon_button("find", "Find your traders", "FindTrader", 48)
	_trader_button.icon = load(UnitData.get_unit_icon_path(UnitData.UnitType.TRADER, 0))
	_trader_button.add_theme_constant_override("icon_max_width", 36)
	_trader_button.pressed.connect(func() -> void: trader_requested.emit())
	_trade_actions.add_child(_trader_button)
	_recruit_empty = VBoxContainer.new()
	_recruit_empty.name = "RecruitEmpty"
	_recruit_empty.add_theme_constant_override("separation", 8)
	content.add_child(_recruit_empty)
	var recruit_heading: Label = _label("No army yet", 18)
	KingdomTheme.apply_heading(recruit_heading, 18)
	_recruit_empty.add_child(recruit_heading)
	_recruit_empty.add_child(_label("Barracks train Warriors."))
	_barracks_button = _icon_button("build", "Plan a paid Barracks", "PlanBarracks", 168, "Barracks · 120W")
	_barracks_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_barracks_button.pressed.connect(func() -> void: barracks_requested.emit())
	_recruit_empty.add_child(_barracks_button)
	_barracks_blocker = _label("", 12)
	_barracks_blocker.add_theme_color_override("font_color", KingdomTheme.MUTED)
	_recruit_empty.add_child(_barracks_blocker)
	_army = VBoxContainer.new()
	_army.add_theme_constant_override("separation", int(CommandIcons.GAP))
	content.add_child(_army)
	_build_army()
	_army_notes = VBoxContainer.new()
	_army_notes.name = "ArmyFieldNotes"
	_army_notes.add_theme_constant_override("separation", 6)
	content.add_child(_army_notes)
	_build_army_notes()
	_details = VBoxContainer.new()
	_details.name = "StrategyDetails"
	_details.add_theme_constant_override("separation", 4)
	content.add_child(_details)
	for index: int in range(8):
		var line := _label("", 13)
		line.name = "Detail%d" % index
		_details.add_child(line)
		_detail_lines.append(line)
	set_surface("")


func _button(text: String, control_name: String, width: float = 96.0) -> Button:
	var button := Button.new()
	# Icon decoration captures styles before this button joins the scene tree.
	button.theme = theme
	button.name = control_name
	button.text = text
	button.custom_minimum_size = Vector2(width, CommandIcons.TARGET_SIZE)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	KingdomTheme.apply_secondary(button)
	for state: String in ["hover_pressed", "focus"]:
		button.add_theme_stylebox_override(state, theme.get_stylebox(state, "Button").duplicate())
	FieldStyle.soften(button, 10, true)
	button.gui_input.connect(_on_gui_contact)
	return button


func _attach_repeat(button: Button, action: Callable) -> void:
	var hold := HUDHoldControl.attach_to(button, self, func() -> Dictionary: return {}, func() -> Variant: return [_surface, _source])
	hold.repeat_action = action
	hold.admission_provider = func() -> bool: return panel.visible and GameManager.current_state == GameManager.GameState.PLAYING
	hold.ownership_started.connect(func(_contact: int) -> void: world_gesture_cancel_requested.emit())


func _label(text: String, font_size: int = 13) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _icon_button(key: String, label: String, control_name: String, width: float = 88.0, caption: String = "") -> Button:
	var button := _button(caption, control_name, width)
	CommandIcons.apply(button, key, label, caption)
	return button


func _build_economy() -> void:
	_summary = _label("Workers: Food 0 · Wood 0 · Gold 0")
	_summary.max_lines_visible = 1
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_economy.add_child(_summary)
	_economy_health = _label("", 13)
	_economy_health.name = "EconomyHealth"
	_economy.add_child(_economy_health)
	_food_stock = _label("", 12)
	_food_stock.name = "FoodStock"
	_economy.add_child(_food_stock)
	_summary.tooltip_text = "Choose a current job, then a destination to move one worker."
	var sources := HBoxContainer.new()
	sources.add_theme_constant_override("separation", 6)
	_economy.add_child(sources)
	for resource: String in SOURCES:
		var button := _icon_button(resource, "Workers currently on " + resource, "Source_" + resource, JOB_CHIP_WIDTH, resource.capitalize())
		button.toggle_mode = true
		button.pressed.connect(_choose_source.bind(resource))
		_source_buttons[resource] = button
		sources.add_child(button)
	var destinations := HBoxContainer.new()
	destinations.add_theme_constant_override("separation", 6)
	_economy.add_child(destinations)
	for resource: String in RESOURCES:
		var button := _icon_button(resource, "Move one worker to " + resource, "Assign_" + resource, JOB_CHIP_WIDTH, "+")
		# Beta 32: a bare "+" read as nothing; say what it adds to.
		CommandIcons.apply_labeled(button, resource, "Move one worker to " + resource, "+ " + resource.capitalize())
		button.pressed.connect(func() -> void: allocation_requested.emit(_source, resource))
		_destination_buttons[resource] = button
		destinations.add_child(button)
		_attach_repeat(button, func() -> bool:
			if button.disabled: return false
			allocation_requested.emit(_source, resource)
			return true)
	_idle_button = _icon_button("idle", "Select the next idle worker", "FindIdleButton", JOB_CHIP_WIDTH, "")
	_idle_button.pressed.connect(func() -> void: idle_requested.emit())
	destinations.add_child(_idle_button)
	# I2: building is reachable from Economy at any time, whatever is selected.
	_build_row = HBoxContainer.new()
	_build_row.name = "BuildRow"
	_build_row.add_theme_constant_override("separation", 6)
	_economy.add_child(_build_row)
	_build_menu_button = _icon_button("build", "Open the Build menu. The nearest free worker builds unless villagers are selected.", "EconomyBuild", BUILD_TILE_SIZE.x, "Build")
	_build_menu_button.custom_minimum_size = BUILD_TILE_SIZE
	# Icon over caption, so four tiles share the job chips' columns.
	CommandIcons.apply_labeled(_build_menu_button, "build", _build_menu_button.accessibility_name, "Build")
	_build_menu_button.pressed.connect(func() -> void: build_requested.emit(-1))
	_build_row.add_child(_build_menu_button)
	_build_house_button = _button("", "EconomyHouse", BUILD_TILE_SIZE.x)
	_build_house_button.pressed.connect(func() -> void: build_requested.emit(BuildingData.BuildingType.HOUSE))
	_build_row.add_child(_build_house_button)
	_build_camp_button = _button("", "EconomyCamp", BUILD_TILE_SIZE.x)
	_build_camp_button.pressed.connect(func() -> void: build_requested.emit(BuildingData.BuildingType.RESOURCE_CAMP))
	_build_row.add_child(_build_camp_button)
	# Research lives here, the fourth tile of the build row (one launcher fewer
	# on the field; the next age has its own chip in the top bar). Its badge
	# counts what could start now; the Research page's tabs lead back.
	_research_button = _icon_button("research", "Research: every technology", "ResearchButton", JOB_CHIP_WIDTH, "Tech")
	_research_button.custom_minimum_size.y = BUILD_TILE_SIZE.y
	CommandIcons.apply_labeled(_research_button, "research", _research_button.accessibility_name, "Tech")
	_research_button.toggle_mode = true
	_research_button.pressed.connect(_on_research_rail_pressed)
	_build_row.add_child(_research_button)
	_feedback = _label("", 12)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_OFF
	_feedback.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_feedback.add_theme_color_override("font_color", KingdomTheme.MUTED)
	_economy.add_child(_feedback)
	var farm_row := HBoxContainer.new()
	farm_row.add_theme_constant_override("separation", int(CommandIcons.GAP))
	_economy.add_child(farm_row)
	_farm_button = _icon_button("farm", "Plan a paid permanent Farm", "PlanFarm", TRAIN_CARD_WIDTH, "75")
	_farm_button.pressed.connect(func() -> void: farm_requested.emit())
	# Loop 5: Farm sits after both page tabs. Hidden on the Train page, it must
	# not shift Train (or let Info slide under a second Train tap).
	_workers_tab.get_parent().add_child(_farm_button)
	_workers_tab.get_parent().move_child(_farm_button, _production_tab.get_index() + 1)
	# A canceled touch can still produce an emulated mouse release.
	var farm_hold := HUDHoldControl.attach_to(_farm_button, self, Callable(), func() -> Array:
		return [_farm_button.get_global_rect(), _farm_button.disabled, _tucking, NetworkSession.is_client(), NetworkSession.match_id])
	farm_hold.hold_enabled = false
	farm_hold.ownership_started.connect(func(_contact: int) -> void: world_gesture_cancel_requested.emit())
	_farm_button.visibility_changed.connect(func() -> void:
		if not _farm_button.is_visible_in_tree():
			_farm_burst_until_msec = 0
			farm_hold.cancel_gesture("workers_closed"))
	_farm_blocker = _label("", 12)
	_farm_blocker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	farm_row.add_child(_farm_blocker)
	_population = _label("")
	_economy.add_child(_population)

	_producer_list = VBoxContainer.new()
	_producer_list.add_theme_constant_override("separation", 8)
	_economy.add_child(_producer_list)
	_build_research()


func _build_timber_button() -> void:
	# Workers can already have six header targets. Anchor a tab to the cloth
	# itself, in the gap above Work and left of the saved groups. A plain
	# Control keeps its minimum out of both the header and the scrolling grid.
	var anchor := Control.new()
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(anchor)
	_timber_button = _button("", "BuyTimber", 96)
	anchor.add_child(_timber_button)
	KingdomTheme.apply_primary(_timber_button)
	CommandIcons.apply_labeled(_timber_button, "wood", "Buy wood", "")
	_timber_button.add_theme_font_size_override("font_size", 12)
	_timber_button.add_theme_constant_override("icon_max_width", 16)
	_timber_button.add_theme_constant_override("h_separation", 0)
	_timber_button.add_theme_color_override("font_disabled_color", KingdomTheme.MUTED)
	# The Trade header can grow four pixels. Measure from the fixed left
	# edge so a trader appearing under a held thumb cannot move this button.
	_timber_button.position = Vector2(SHEET_MAX_WIDTH + 2, 0)
	_timber_button.custom_minimum_size = Vector2(96, 66)
	_timber_button.size = _timber_button.custom_minimum_size
	_timber_button.pressed.connect(_on_timber_pressed)
	_timber_hold = HUDHoldControl.attach_to(_timber_button, self, Callable(), func() -> Array:
		return [_timber_button.get_global_rect(), _timber_button.disabled, _tucking,
			ResourceManager.timber_blocker(0), NetworkSession.is_client(), NetworkSession.match_id, NetworkSession.player_slot])
	_timber_hold.hold_enabled = false
	_timber_hold.ownership_started.connect(func(_contact: int) -> void:
		_timber_pressed_at = Time.get_ticks_msec()
		world_gesture_cancel_requested.emit())
	_timber_button.visibility_changed.connect(func() -> void:
		if not _timber_button.is_visible_in_tree():
			_timber_pressed_at = -1
			_timber_hold.cancel_gesture("workers_closed"))
	_timber_receipt = _make_field_receipt("TimberReceipt")


## When an action closes the sheet, keep only its visible confirmation
## over the old button so a second tap cannot redirect the selection.
func _make_field_receipt(control_name: String) -> Label:
	var receipt := _label("", 13)
	receipt.name = control_name
	receipt.hide()
	receipt.z_index = panel.z_index
	receipt.mouse_filter = Control.MOUSE_FILTER_STOP
	receipt.mouse_force_pass_scroll_events = false
	receipt.gui_input.connect(_on_gui_contact)
	receipt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	receipt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	receipt.autowrap_mode = TextServer.AUTOWRAP_OFF
	receipt.add_theme_stylebox_override("normal", FieldStyle.surface(10))
	receipt.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	add_child(receipt)
	var timer := Timer.new()
	timer.name = "Expiry"
	timer.one_shot = true
	timer.ignore_time_scale = true
	timer.timeout.connect(receipt.hide)
	receipt.add_child(timer)
	get_viewport().size_changed.connect(receipt.hide)
	return receipt


func _show_field_receipt(receipt: Label, bounds: Rect2, color: Color, seconds: float) -> void:
	receipt.add_theme_color_override("font_color", color)
	receipt.accessibility_name = receipt.text.replace("\n", " ")
	receipt.global_position = bounds.position
	receipt.size = bounds.size
	receipt.show()
	(receipt.get_node("Expiry") as Timer).start(seconds)


func show_timber_receipt(requested: bool) -> void:
	var bounds := _timber_button.get_global_rect()
	if requested:
		_timber_receipt.text = "Requested\n%d wood\nfor %d gold" % [ResourceManager.TIMBER_WOOD, ResourceManager.TIMBER_GOLD_COST]
	else:
		_timber_receipt.text = "Paid %d gold\n+%d wood" % [ResourceManager.TIMBER_GOLD_COST, ResourceManager.TIMBER_WOOD]
	_show_field_receipt(_timber_receipt, bounds, KingdomTheme.AMBER if requested else KingdomTheme.TEAL, TIMBER_RECEIPT_SECONDS)


func _on_timber_pressed() -> void:
	# Only a fresh short tap may spend, even with hold shortcuts disabled.
	var started := _timber_pressed_at
	_timber_pressed_at = -1
	if started < 0 or Time.get_ticks_msec() - started >= HUDHoldControl.HOLD_MSEC:
		return
	if not _tucking and _timber_button.is_visible_in_tree() and not _timber_button.disabled:
		timber_requested.emit()


func _refresh_timber_button() -> void:
	var blocker := ResourceManager.timber_blocker(0)
	var price := "Buy %d wood\nfor %d gold" % [ResourceManager.TIMBER_WOOD, ResourceManager.TIMBER_GOLD_COST]
	var caption := price
	if not blocker.is_empty():
		var reason := "Unavailable"
		if blocker == "Need Feudal Age":
			reason = "Need Feudal"
		elif blocker.ends_with("more gold"):
			reason = "%d gold short" % (ResourceManager.TIMBER_GOLD_COST - ResourceManager.get_resource(0, "gold"))
		caption += "\n" + reason
	_timber_button.disabled = not blocker.is_empty()
	_timber_button.icon = null if _timber_button.disabled else CommandIcons.get_icon("wood")
	_timber_button.text = caption
	_timber_button.accessibility_name = price.replace("\n", " ") + (". " + blocker if not blocker.is_empty() else "")
	if not _timber_hold.is_gesture_active():
		_timber_button.tooltip_text = _timber_button.accessibility_name


func _show_timber_cue() -> bool:
	var short_for_build := _surface == "recruit" and _field_build_role >= 0 and _field_suggests_timber
	return _surface != "economy" and (short_for_build or ResourceManager.get_resource(0, "wood") < ResourceManager.TIMBER_WOOD) \
		and ResourceManager.timber_blocker(0).is_empty()


func _refresh_economy_launcher(description: String) -> void:
	var food_alert := bool(_snapshot.get("food_attention_ready", false)) or bool(_snapshot.get("food_low_attention_ready", false))
	if _show_timber_cue() and not food_alert:
		# The regular face keeps the caption inside the original 48px target.
		if not _economy_button.has_theme_font_override("font"):
			_economy_button.add_theme_font_override("font", KingdomTheme.FONT_BODY)
		CommandIcons.apply_labeled(_economy_button, "economy", description, "Buy wood")
	else:
		CommandIcons.apply(_economy_button, "food" if food_alert and _surface != "economy" else "economy", description)


func _build_army() -> void:
	# Group buttons carry accessible names; keep three action rows visible.
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", int(CommandIcons.GAP))
	_army.add_child(actions)
	_select_army_button = _icon_button("army", "Select all armed fighters. Scouts keep their own orders.", "SelectAllArmy", 120, "Select fighters")
	_select_army_button.pressed.connect(func() -> void: army_requested.emit())
	actions.add_child(_select_army_button)
	_focus_army_button = _icon_button("find", "View your fighters. Scouts keep exploring independently.", "FindArmy", 66, "Find")
	_focus_army_button.pressed.connect(func() -> void: army_focus_requested.emit())
	actions.add_child(_focus_army_button)
	# Keep this slot even without Scouts. Save and Recall must never move
	# under a thumb as a unit trains or falls.
	_select_scouts_button = _button("", "SelectScouts", 68)
	CommandIcons.apply_labeled(_select_scouts_button, "move", "Select Scouts", "Scouts")
	# Let the art fit whatever the 48px row leaves above the count. An
	# AtlasTexture must not enlarge the button and scroll its top edge away.
	_select_scouts_button.expand_icon = true
	_select_scouts_button.icon = load(UnitData.get_unit_icon_path(UnitData.UnitType.SCOUT, 0))
	_select_scouts_button.add_theme_constant_override("icon_max_width", 24)
	_select_scouts_button.add_theme_font_size_override("font_size", 12)
	_select_scouts_button.pressed.connect(func() -> void:
		if not _tucking and _select_scouts_button.is_visible_in_tree() and not _select_scouts_button.disabled:
			scouts_requested.emit())
	actions.add_child(_select_scouts_button)
	_scout_receipt = _make_field_receipt("ScoutReceipt")
	_scout_receipt.add_theme_font_size_override("font_size", 12)
	set_scout_count(0)
	for index: int in [1, 2]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(CommandIcons.GAP))
		_army.add_child(row)
		var label := _label("Group %d · empty" % index)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var save := _icon_button("group_save", "Save current selection to group %d" % index, "SaveGroup%d" % index, 48, "")
		CommandIcons.apply_labeled(save, "group_save", "Save current selection to group %d" % index, "Save")
		save.pressed.connect(func() -> void: save_group_requested.emit(index))
		row.add_child(save)
		var recall := _icon_button("group_recall", "Recall group %d. Then open Camera and choose Center to view the group." % index, "RecallGroup%d" % index, 48, "")
		CommandIcons.apply_labeled(recall, "group_recall", "Recall group %d. Then open Camera and choose Center to view the group." % index, "Recall")
		recall.pressed.connect(func() -> void: recall_group_requested.emit(index))
		row.add_child(recall)
		_group_rows[index] = {"label": label, "save": save, "recall": recall}


func set_scout_count(count: int) -> void:
	if _scout_count == count:
		return
	_scout_count = count
	_select_scouts_button.disabled = count <= 0
	_select_scouts_button.text = "Scouts %d" % count if count < 100 else "Scouts 99+"
	var description := "Select %d unarmed Scout%s. Keep the current view and routes." % [count, "" if count == 1 else "s"] if count > 0 else "No Scouts. Train one at your Town Center."
	_select_scouts_button.tooltip_text = description
	_select_scouts_button.accessibility_name = description


func show_scout_selection(count: int) -> void:
	_scout_receipt.text = "%d Scout%s\nselected" % [count, "" if count == 1 else "s"]
	# A hidden Label can still have a pending minimum from its previous
	# text. Settle its actual content before it owns a possible second tap.
	_scout_receipt.reset_size()
	_show_field_receipt(_scout_receipt, _select_scouts_button.get_global_rect(), KingdomTheme.TEAL, 0.55)


func _build_army_notes() -> void:
	# A deliberate Info page: tactics stay available without another field banner.
	var notes: Array[Dictionary] = [
		{"icon": "move", "title": "01  Assemble", "body": "Tap ground to assemble. Let Warriors catch up with cavalry."},
		{"icon": "attack", "title": "02  Commit together", "body": "Tap ground to attack-move. Hold to add a waypoint."},
		{"icon": "rally", "title": "03  Preserve your army", "body": "Double-tap safe ground to retreat."},
	]
	for note: Dictionary in notes:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_army_notes.add_child(row)
		var icon := TextureRect.new()
		icon.texture = CommandIcons.get_icon(note.icon)
		icon.custom_minimum_size = Vector2(36, 36)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.modulate = KingdomTheme.TEAL
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		var copy := VBoxContainer.new()
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		copy.add_theme_constant_override("separation", 2)
		row.add_child(copy)
		var heading: Label = _label(note.title, 18)
		heading.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
		copy.add_child(heading)
		var body: Label = _label(note.body, 13)
		body.add_theme_color_override("font_color", KingdomTheme.MUTED)
		copy.add_child(body)
		if _first_army_note_body == null:
			_first_army_note_icon = icon
			_first_army_note_title = heading
			_first_army_note_body = body


func _choose_source(resource: String) -> void:
	if _source != resource:
		_clear_feedback()
	_preferred_source = resource
	_source = resource
	_refresh_allocation_buttons()


## Suggest a staffed source only on entry. A live refresh must never retarget
## a held transfer when the original group runs out or a worker becomes idle.
func _enter_workers() -> void:
	var workers: Dictionary = _snapshot.get("workers", {})
	_source = "idle"
	if int(workers.get("idle", 0)) == 0:
		if int(workers.get(_preferred_source, 0)) > 0:
			_source = _preferred_source
		else:
			# Strict comparison breaks ties in the same order as the job chips.
			for resource: String in RESOURCES:
				if int(workers.get(resource, 0)) > int(workers.get(_source, 0)):
					_source = resource
	_refresh_allocation_buttons()


func update_snapshot(snapshot: Dictionary, light: bool = false) -> void:
	var traders: int = int(snapshot.get("traders", 0))
	var waiting: int = int(snapshot.get("waiting_traders", 0))
	_trader_button.disabled = traders == 0
	_trader_button.tooltip_text = "Find %d traders · %d paused or waiting. Tap to cycle; no orders changed." % [traders, waiting]
	_trader_button.accessibility_name = _trader_button.tooltip_text
	CommandIcons.set_badge(_trader_button, str(traders) if traders < 100 else "99+", waiting > 0)
	if _feedback_until_msec > 0 and Time.get_ticks_msec() >= _feedback_until_msec:
		_clear_feedback()
	if int(_snapshot.get("home_farm_price", 0)) > 0 and int(snapshot.get("home_farm_price", 0)) == 0 and _home_farm.visible:
		# Absorb a follow-up tap when the last worker, wood or berries go.
		_home_farm_exit.start(1.1)
	_snapshot = snapshot
	if _surface == "recruit":
		_refresh_field_recruit()
	_refresh_research()
	var battle_lesson: Dictionary = snapshot.get("battle_lesson", {})
	var field_text: String = str(battle_lesson.get("field_text", ""))
	_first_army_note_icon.texture = CommandIcons.get_icon("army" if not field_text.is_empty() else "move")
	_first_army_note_title.text = "01  Learn from losses" if not field_text.is_empty() else "01  Assemble"
	_first_army_note_body.text = field_text if not field_text.is_empty() else "Tap ground to assemble. Let Warriors catch up with cavalry."
	var workers: Dictionary = snapshot.get("workers", {})
	var warnings: PackedStringArray = []
	for resource: String in RESOURCES:
		if int(workers.get(resource, 0)) == 0:
			warnings.append("No " + resource + " workers")
	var idle: int = int(workers.get("idle", 0))
	var recovering := int(workers.get("recovering", 0))
	if recovering != _recovering_count:
		_recovering_count = recovering
		_refresh_work_chip()
	var fighters: int = maxi(0, int(snapshot.get("fighters", 0)))
	var economy: Dictionary = snapshot.get("economy", {})
	var attention: String = str(economy.get("attention", ""))
	var economy_description := "Economy: manage workers and paid production"
	if idle > 0:
		economy_description += "\n%d idle worker%s. Choose Idle, then a job." % [idle, "" if idle == 1 else "s"]
	if not warnings.is_empty():
		economy_description += "\n" + "; ".join(warnings)
	if not attention.is_empty():
		economy_description += "\n" + attention
	if int(economy.get("severity", 0)) > 0:
		economy_description += "\n%s\n%s" % [str(economy.get("title", "")), str(economy.get("detail", ""))]
	if _show_timber_cue():
		economy_description += "\nOpen Workers to buy %d wood for %d gold." % [ResourceManager.TIMBER_WOOD, ResourceManager.TIMBER_GOLD_COST]
	_refresh_economy_launcher(economy_description)
	# Keep unused workers visible even when another worker still staffs each job.
	# This is a count of observed idle workers, never an automatic assignment.
	# Declutter: an unstaffed job ("No wood workers") is normal in the opening,
	# so it stays in the tooltip and sheet; the "!" is for real attention only.
	# Loop 4: the idle chip above Economy already shows the count; repeat it on
	# the button only while that chip is hidden (a sheet or placement owns the field).
	var idle_on_chip: bool = idle > 0 and _chips_field_visible
	var economy_badge: String = (str(idle) if idle < 100 else "99+") if idle > 0 and not idle_on_chip else ("!" if not attention.is_empty() else "")
	CommandIcons.set_badge(_economy_button, economy_badge, true)
	if _army_cue.visible and (fighters == 0 or int(snapshot.get("selected_fighters", 0)) < fighters):
		_clear_rail_repeat()
	else:
		_refresh_army_launcher()
	_refresh_group_chips()
	_show_home_farm()
	var worker_count: int = 0
	for amount: Variant in workers.values():
		worker_count += int(amount)
	_summary.text = "%d workers · %d building · %d recovering" % [worker_count, int(workers.get("build", 0)), int(workers.get("recovering", 0))]
	if bool(snapshot.get("food_attention_ready", false)):
		_summary.text = "No food income · assign workers."
	elif bool(snapshot.get("food_low_attention_ready", false)):
		_summary.text = "Food low · scout or build a Farm."
	elif idle > 0:
		_summary.text = "%d idle · choose Idle, then a job." % idle
	_summary.add_theme_color_override("font_color", KingdomTheme.AMBER if idle > 0 or not warnings.is_empty() or bool(snapshot.get("food_low_attention_ready", false)) else KingdomTheme.PARCHMENT)
	if light and not panel.visible:
		# Perf (Round 2 E2): a closed sheet only needs the rail badges above;
		# set_surface re-applies the stored snapshot when it opens.
		_sheet_stale = true
		return
	_sheet_stale = false
	_economy_health.text = ""
	if int(economy.get("severity", 0)) > 0:
		_economy_health.text = "%s\n%s" % [str(economy.get("title", "")), str(economy.get("detail", ""))]
	if not warnings.is_empty():
		_economy_health.text += ("\n" if not _economy_health.text.is_empty() else "") + " · ".join(warnings)
	_economy_health.visible = not _economy_health.text.is_empty()
	_economy_health.add_theme_color_override("font_color", KingdomTheme.AMBER if int(economy.get("severity", 0)) > 0 else KingdomTheme.PARCHMENT)
	_food_stock.text = str(economy.get("stock", ""))
	_farm_blocker.text = str(snapshot.get("farm_blocker", ""))
	var farm_wood: int = int(BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0).get("wood", 75))
	CommandIcons.apply(_farm_button, "farm", "Plan a Farm: %d wood, permanent food. %s" % [farm_wood, _farm_blocker.text])
	ACTION_TILE.apply(_farm_button, CommandIcons.get_icon("farm"), {"wood": farm_wood}, Vector2(48,48))
	_farm_button.disabled = not bool(snapshot.get("can_plan_farm", false))
	_barracks_blocker.text = str(snapshot.get("barracks_blocker", ""))
	var barracks_wood: int = int(BuildingData.get_building_cost(BuildingData.BuildingType.BARRACKS, 0).get("wood", 120))
	CommandIcons.apply(_barracks_button, "build", "Plan a Barracks: %d wood. %s" % [barracks_wood, _barracks_blocker.text])
	ACTION_TILE.apply(_barracks_button, load(BuildingBase.get_sprite_texture_path(BuildingData.BuildingType.BARRACKS, 0)), {"wood": barracks_wood}, Vector2(84,68))
	_barracks_button.disabled = not bool(snapshot.get("can_plan_barracks", false))
	for entry: Array in [[_build_house_button, BuildingData.BuildingType.HOUSE], [_build_camp_button, BuildingData.BuildingType.RESOURCE_CAMP]]:
		var tile_type: int = int(entry[1])
		var tile_button: Button = entry[0]
		var tile_cost: Dictionary = BuildingData.get_building_cost(tile_type, 0)
		var tile_name: String = BuildingData.get_building_name(tile_type)
		ACTION_TILE.apply(tile_button, load(BuildingBase.get_sprite_texture_path(tile_type, 0)), tile_cost, BUILD_TILE_SIZE)
		tile_button.tooltip_text = "Place a %s; the nearest free worker builds it unless villagers are selected." % tile_name
		tile_button.accessibility_name = tile_button.tooltip_text
		tile_button.disabled = not ResourceManager.can_afford(0, tile_cost)
	_population.text = str(snapshot.get("population_text", ""))
	CommandIcons.apply_labeled(_idle_button, "idle", "Find the next of %d idle workers · tap again before giving an order to select them all" % idle, "Find idle")
	_idle_button.disabled = idle <= 0
	_select_army_button.disabled = fighters <= 0
	_focus_army_button.disabled = fighters <= 0
	_refresh_allocation_buttons()
	_refresh_producers(snapshot.get("producers", []))
	_refresh_pages()
	_fit_economy_rows(_sheet_width)
	var counts: Dictionary = snapshot.get("groups", {})
	for index: int in [1, 2]:
		var row: Dictionary = _group_rows[index]
		var count: int = int(counts.get(index, 0))
		var member_name: String = "members" if bool((snapshot.get("group_has_buildings", {}) as Dictionary).get(index, false)) else "units"
		(row.label as Label).text = "Group %d · %s" % [index, "%d %s" % [count, member_name] if count > 0 else "empty"]
		(row.save as Button).disabled = int(snapshot.get("selection_count", 0)) <= 0
		(row.recall as Button).disabled = count <= 0


func _refresh_allocation_buttons() -> void:
	var workers: Dictionary = _snapshot.get("workers", {})
	for resource: String in SOURCES:
		var button: Button = _source_buttons[resource]
		var count: int = int(workers.get(resource, 0))
		button.set_pressed_no_signal(resource == _source)
		if resource == _source:
			KingdomTheme.apply_primary(button)
		else:
			KingdomTheme.apply_secondary(button)
		CommandIcons.apply(button, resource, "%s: %d workers. Choose this current job before assigning one worker." % [resource.capitalize(), count], str(count))
	for resource: String in RESOURCES:
		(_destination_buttons[resource] as Button).disabled = resource == _source or int(workers.get(_source, 0)) <= 0


## The four ordinary roles and Levy keep separate, fixed slots whether or
## not they can be bought. The tray stays 376px wide even on a mixed dock.
func _build_field_recruit() -> void:
	_field_recruit = PanelContainer.new()
	_field_recruit.name = "FieldRecruit"
	_field_recruit.mouse_filter = Control.MOUSE_FILTER_STOP
	_field_recruit.gui_input.connect(_on_gui_contact)
	var style := FieldStyle.surface()
	style.set_content_margin_all(4)
	_field_recruit.add_theme_stylebox_override("panel", style)
	add_child(_field_recruit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_field_recruit.add_child(row)
	_field_levy = _button("", "FieldLevy", 50)
	row.add_child(_field_levy)
	ACTION_TILE.apply(_field_levy, preload("res://assets/ui/icons/tech_shield.svg"), EmergencyLevy.COST, Vector2(50, 56), "Levy")
	_field_levy.pressed.connect(_request_field_levy)
	_levy_hold = HUDHoldControl.attach_to(_field_levy, self, _levy_information, _levy_context, func() -> Rect2: return _field_safe_rect)
	_levy_hold.ownership_started.connect(func(_contact: int) -> void: world_gesture_cancel_requested.emit())
	# Archers and cavalry have three cost icons. Siege has two three-digit amounts.
	const WIDTHS := {UnitData.UnitType.INFANTRY: 54, UnitData.UnitType.SIEGE: 58}
	for unit_type: int in FIELD_ROLES:
		var width: int = WIDTHS.get(unit_type, 74)
		var button := _button("", "FieldTrain_%d" % unit_type, width)
		row.add_child(button)
		ACTION_TILE.apply(button, load(UnitData.get_unit_icon_path(unit_type, 0)), UnitData.get_unit_cost(unit_type, 0), Vector2(width, 56))
		button.pressed.connect(_request_field_recruit.bind(unit_type))
		_add_field_build_hint(button, unit_type)
		_attach_field_repeat(button, unit_type)
		_field_tiles[unit_type] = button
	# Between Warrior and Archer, Levy misses all four old recruit centers.
	row.move_child(_field_levy, 1)
	var close := _icon_button("close", "Close recruitment", "CloseFieldRecruit", 48)
	close.pressed.connect(func() -> void: surface_requested.emit(""))
	row.add_child(close)
	_build_field_rally()
	_build_field_advice()
	_field_build = _button("", "PlaceFieldProducer", 216)
	add_child(_field_build)
	KingdomTheme.apply_primary(_field_build)
	_field_build.add_theme_color_override("font_disabled_color", KingdomTheme.PARCHMENT)
	_field_build.hide()
	_field_build.pressed.connect(_request_field_build)
	_guard_field_build(_field_build)


func _attach_field_repeat(button: Button, unit_type: int) -> void:
	# Own a role, not a building. Each purchase can pick a new shortest queue.
	var hold := HUDHoldControl.attach_to(button, self, Callable(), func() -> Array:
		return [_surface, button.disabled, GameManager.current_state, NetworkSession.is_client()])
	hold.admission_provider = func() -> bool:
		return _surface == "recruit" and GameManager.current_state == GameManager.GameState.PLAYING and not button.get_node("PlanProducer").visible
	hold.repeat_action = _request_field_recruit.bind(unit_type)
	hold.ownership_started.connect(func(_contact: int) -> void: world_gesture_cancel_requested.emit())
	_field_train_holds[unit_type] = hold


func _add_field_build_hint(train: Button, unit_type: int) -> void:
	# A missing producer owns a different contact from its paid recruit. Never
	# reinterpret a held training press as a build request (or vice versa).
	var hint := Button.new()
	hint.name = "PlanProducer"
	hint.focus_mode = Control.FOCUS_NONE
	hint.icon = CommandIcons.get_icon("build")
	hint.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	hint.add_theme_constant_override("icon_max_width", 14)
	var clear := StyleBoxEmpty.new()
	clear.set_content_margin_all(5)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		hint.add_theme_stylebox_override(state, clear)
		hint.add_theme_color_override("icon_" + state + "_color", KingdomTheme.GOLD)
	hint.tooltip_text = "Show cost to build %s at home" % FIELD_ROLES[unit_type]
	hint.accessibility_name = hint.tooltip_text
	train.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hint.pressed.connect(_show_field_build.bind(unit_type))
	_guard_field_build(hint)


func _guard_field_build(button: Button) -> void:
	var hold := HUDHoldControl.attach_to(button, self, Callable(), func() -> Array:
		return [_surface, _field_build_role, button.disabled, button.text])
	hold.hold_enabled = false
	hold.ownership_started.connect(func(_contact: int) -> void: world_gesture_cancel_requested.emit())
	_field_build_holds.append(hold)


func _show_field_build(unit_type: int) -> void:
	if _surface == "recruit" and _field_tiles[unit_type].get_node("PlanProducer").is_visible_in_tree():
		_field_build_role = unit_type
		_refresh_field_recruit()


func _refresh_field_build() -> void:
	if _field_build_role < 0:
		return
	var offer: Dictionary = field_build_offer.call(_field_build_role)
	_field_suggests_timber = bool(offer.get("suggest_timber", false))
	_refresh_economy_launcher(_economy_button.accessibility_name)
	if offer.is_empty():
		_field_build_role = -1
		_field_build.hide()
		return
	var title: String = FIELD_ROLES[_field_build_role]
	var ready: bool = offer.blocker.is_empty()
	var copy := "Place %s at home\n%s · Pay on Build" % [title, offer.price] if ready else "%s · %s\n%s" % [title, offer.price, offer.blocker]
	_field_build.disabled = not ready
	if _field_build.text != copy:
		CommandIcons.apply(_field_build, "build", copy, copy)
	_field_build.show()


func _request_field_build() -> void:
	if _surface == "recruit" and _field_build_role >= 0 and _field_build.is_visible_in_tree() and not _field_build.disabled:
		field_build_requested.emit(_field_build_role, _field_build.get_global_rect())


func _build_field_advice() -> void:
	# A sibling never contributes to the minimum size of either touch row.
	_field_advice = _label("", 13)
	_field_advice.name = "FieldAdvice"
	_field_advice.autowrap_mode = TextServer.AUTOWRAP_OFF
	_field_advice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_field_advice.mouse_filter = Control.MOUSE_FILTER_STOP
	_field_advice.gui_input.connect(_on_gui_contact)
	_field_advice.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	_field_advice.add_theme_color_override("font_color", KingdomTheme.GOLD)
	var cloth := KingdomTheme.panel_style(KingdomTheme.INK, KingdomTheme.BORDER, 12)
	cloth.content_margin_left = 10
	cloth.content_margin_right = 10
	_field_advice.add_theme_stylebox_override("normal", cloth)
	add_child(_field_advice)
	var outline := KingdomTheme.panel_style(Color.TRANSPARENT, KingdomTheme.GOLD, KingdomTheme.soft_radius(14))
	outline.set_border_width_all(2)
	for button: Button in _field_tiles.values():
		var ring := Panel.new()
		ring.name = "CounterOutline"
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.add_theme_stylebox_override("panel", outline)
		button.add_child(ring)
		ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ring.hide()


func _refresh_field_advice() -> void:
	# Use only the strongest witnessed matchup. Its lifetime is independent of
	# the short-lived, tappable field tip and any other message in that lane.
	var lesson: Dictionary = _snapshot.get("battle_lesson", {})
	var role := int(lesson.get("unit_type", -1))
	if role != _field_advice_role:
		for unit_type: int in _field_tiles:
			_field_tiles[unit_type].get_node("CounterOutline").visible = unit_type == role
		_field_advice_role = role
	_field_advice.visible = role in _field_tiles and not _field_build.visible
	if not _field_advice.visible:
		_layout_field_advice()
		return
	var own := GameManager.get_player_civilization(0)
	var enemy := GameManager.get_player_civilization(1)
	_field_advice.text = "%s beat %d %s · Try %s" % [
		BATTLE_RECEIPTS._plural_unit_name(lesson.attacker_type, enemy), lesson.count,
		BATTLE_RECEIPTS._plural_unit_name(lesson.victim_type, own),
		BATTLE_RECEIPTS._plural_unit_name(role, own)]
	_layout_field_advice()


func _layout_field_advice() -> void:
	var control: Control = _field_build if _field_build.visible else _field_advice
	if not control.visible:
		return
	var extent := control.get_combined_minimum_size()
	extent.x = maxf(extent.x, _field_rally.size.x)
	var paid := _field_recruit.get_rect()
	var rally := _field_rally.get_rect()
	var origin := Vector2(rally.position.x, minf(paid.position.y, rally.position.y) - extent.y - 4.0)
	# A high tray on a notched phone leaves a gap below it. Otherwise keep
	# the text clear of the battlefield center even with a very wide roster.
	if rally.position.y - paid.end.y >= extent.y + 8.0:
		origin.y = paid.end.y + 4.0
	var center := get_viewport_rect().get_center()
	if absf(origin.y + extent.y * 0.5 - center.y) < 36.0:
		origin.x = maxf(_field_safe_rect.position.x, minf(origin.x, center.x - extent.x - 36.0))
	control.size = extent
	control.position = origin.round()


func _build_field_rally() -> void:
	# A sibling keeps the four paid targets and Close independent of this row.
	_field_rally = PanelContainer.new()
	_field_rally.name = "FieldRally"
	_field_rally.mouse_filter = Control.MOUSE_FILTER_STOP
	_field_rally.gui_input.connect(_on_gui_contact)
	var style := FieldStyle.surface()
	style.set_content_margin_all(3)
	_field_rally.add_theme_stylebox_override("panel", style)
	add_child(_field_rally)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_field_rally.add_child(row)
	_inspect_rallies = _button("", "InspectRallies", 48)
	_inspect_rallies.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_rallies.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
	row.add_child(_inspect_rallies)
	_bind_field_rally(_inspect_rallies, "Mixed")
	var readout := VBoxContainer.new()
	readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	readout.alignment = BoxContainer.ALIGNMENT_CENTER
	readout.add_theme_constant_override("separation", 1)
	_inspect_rallies.add_child(readout)
	readout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field_rally_label = _label("Rally\nrecruits", 11)
	_field_rally_label.name = "RallyReceipt"
	_field_rally_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_field_rally_label.clip_text = true
	_field_rally_label.custom_minimum_size.x = 48
	_field_rally_label.add_theme_constant_override("line_spacing", 0)
	_field_rally_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_field_rally_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_field_rally_label.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	readout.add_child(_field_rally_label)
	_field_destination = _destination_label()
	readout.add_child(_field_destination)
	_add_field_rally(row, "Home", "base", "near your Town Center")
	_add_field_rally(row, "Army spot", "rally", "to the selected fighters’ current spot, fixed until changed")
	_add_field_rally(row, "Sacred", "sacred", "to the Sacred Site")


func _add_field_rally(row: HBoxContainer, destination: String, icon: String, target: String) -> void:
	var button := _button("", "FieldRally" + destination.replace(" ", ""), 48)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(button)
	CommandIcons.apply_labeled(button, icon, "Rally new troops from all finished military buildings %s. Existing units keep their orders." % target, destination)
	_bind_field_rally(button, destination)


func _bind_field_rally(button: Button, destination: String) -> void:
	# A canceled touch can still produce pressed via mouse emulation.
	button.button_down.connect(func() -> void: _held_field_rally = destination)
	button.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.canceled:
			_held_field_rally = "")
	button.pressed.connect(func() -> void:
		if _surface == "recruit" and _held_field_rally == destination:
			_held_field_rally = ""
			if button == _inspect_rallies:
				# Reuse the Army sheet's scroll area, dismissal shield and
				# Back button. No training or rally action on this page.
				surface_requested.emit("army")
				if _surface == "army":
					_army_recruit_page = true
					_details_page = true
					_show_rallies = true
					_refresh_pages()
			else:
				field_rally_requested.emit(destination))


# A noninteractive strip in the existing receipt space. Keep it visible
# during a receipt, especially while a network request is still in flight.
func _destination_label() -> Label:
	var label := _label("", 11)
	label.name = "RallyDestination"
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	label.add_theme_color_override("font_color", KingdomTheme.INK)
	var style := KingdomTheme.panel_style(KingdomTheme.GOLD, Color.TRANSPARENT, 7)
	style.set_content_margin_all(1)
	style.set_border_width_all(0)
	label.add_theme_stylebox_override("normal", style)
	return label


func _refresh_destination(label: Label, producer_id: int = 0) -> void:
	var destination: Dictionary = recruit_rally.call(producer_id) if recruit_rally.is_valid() else {}
	if producer_id == 0:
		var mixed: bool = destination.get("short", "") == "Mixed"
		_inspect_rallies.disabled = not mixed
		_inspect_rallies.tooltip_text = "View each building’s rally point" if mixed else ""
		_inspect_rallies.accessibility_name = _inspect_rallies.tooltip_text
		if not mixed and _held_field_rally == "Mixed":
			_held_field_rally = ""
		if _field_rally_until_msec < 0:
			_field_rally_label.text = "View\nrallies" if mixed else "Rally\nrecruits"
	label.visible = not destination.is_empty()
	if destination.is_empty():
		return
	var detail: String = destination.detail
	var caption := "Rally · " + detail
	if destination.has("share"):
		# The count describes buildings using this order, not the page.
		if destination.short == "Local":
			caption = "Rally · Local"
		elif destination.short == "Route":
			caption = detail
		caption += " · " + str(destination.share)
	_set_destination(label, destination.short, destination.short if producer_id == 0 else caption)
	label.accessibility_name = "Current rally · " + detail + (" · " + str(destination.share) if destination.has("share") else "")


func _set_destination(label: Label, title: String, caption: String) -> void:
	label.text = caption
	var style := label.get_theme_stylebox("normal") as StyleBoxFlat
	style.bg_color = KingdomTheme.RUST if title == "Mixed" else (KingdomTheme.TEAL if title == "Local" else KingdomTheme.GOLD)


func show_field_rally_result(message: String, success: bool = false) -> void:
	_refresh_destination(_field_destination)
	_field_rally_label.text = message
	_field_rally_label.add_theme_color_override("font_color", KingdomTheme.TEAL if success else KingdomTheme.RUST)
	_field_rally_until_msec = Time.get_ticks_msec() + 2500


func layout_field_recruit(metrics: Dictionary) -> void:
	var extent := _field_recruit.get_combined_minimum_size()
	# Hold the dock space while this tray is open. Casualties can remove
	# Build, Recruit or the entire dock. A resize still follows the safe edge.
	var right := float(metrics.safe_left) + float(metrics.safe_width)
	_field_dock_inset = maxf(_field_dock_inset, right - float(metrics.selection_left))
	var corner := Vector2(right - _field_dock_inset - 10.0, float(metrics.viewport_height) + float(metrics.selection_bottom))
	# Use the unused bottom strip first. At large interface scales the tray
	# replaces the temporary type chips above the dock, clear of the rail.
	field_recruit_raised = corner.x - extent.x < float(metrics.minimap_right) + 6.0
	if field_recruit_raised:
		corner.x = rail.position.x - 6.0
		corner.y = float(metrics.viewport_height) + float(metrics.selection_top) - 6.0
		if corner.x - extent.x < float(metrics.minimap_right) + 6.0:
			corner.y = minf(corner.y, float(metrics.viewport_height) + float(metrics.minimap_top) - 6.0)
	_field_recruit.size = extent
	_field_recruit.position = (corner - extent).round()
	_layout_field_rally(metrics, right)
	_layout_field_advice()


func _layout_field_rally(metrics: Dictionary, right: float) -> void:
	var left := float(metrics.minimap_right) + 4.0
	var bottom := float(metrics.viewport_height) + float(metrics.selection_bottom)
	var space := right - _field_dock_inset - 4.0 - left
	var extent := _field_rally.get_combined_minimum_size()
	# If Recruit rose above the dock, use the vacant strip underneath it.
	# This leaves the center of even a short, notched battlefield playable.
	var below := field_recruit_raised and space >= extent.x
	extent.x = minf(space, 268.0) if below else 268.0
	var font_size := 10 if extent.x < 232.0 else 11
	if _field_rally_label.get_theme_font_size("font_size") != font_size:
		_field_rally_label.add_theme_font_size_override("font_size", font_size)
	var origin := _field_recruit.position - Vector2(0, extent.y + 4.0)
	if below:
		origin.x = clampf(origin.x, left, left + space - extent.x)
		origin.y = bottom - extent.y - 4.0
	elif not field_recruit_raised and field_roster_width.is_valid():
		# Reserve the widest mixed roster seen this opening, even as fighters die.
		_field_roster_reserve = maxf(_field_roster_reserve, field_roster_width.call())
		var end := rail.position.x - 12.0 - _field_roster_reserve
		if end - extent.x >= left:
			origin.x = minf(origin.x, end - extent.x)
		else:
			origin.y -= CommandIcons.TARGET_SIZE + 4.0
	_field_rally.size = extent
	_field_rally.position = origin.round()


## A finished producer can still be short on resources or population room.
func has_field_producer(unit_type: int) -> bool:
	return FIELD_ROLES.has(unit_type) and _field_offer(unit_type).building != null


func _field_offer(unit_type: int) -> Dictionary:
	# Producers arrive in player building order. Comparing strictly preserves
	# the first on a tie. Check live queues again when the contact is released.
	var offer := {"building": null, "missing": true, "blocker": "Build " + FIELD_ROLES[unit_type], "paid": 0, "progress": -1.0}
	var shortest: int = ProductionQueue.MAX_QUEUE_SIZE + 1
	for producer: Dictionary in _snapshot.get("producers", []):
		if not producer.military or unit_type not in producer.trainable or not is_instance_valid(producer.building):
			continue
		var building: BuildingBase = producer.building
		if building.player_owner != 0 or building.is_queued_for_deletion() or building.state == BuildingBase.State.DESTROYED:
			continue
		offer.missing = false
		if building.state != BuildingBase.State.ACTIVE:
			if offer.building == null:
				offer.blocker = "under construction"
			continue
		var queue := building.get_production_queue() as ProductionQueue
		if queue == null or unit_type not in building.trainable_units:
			continue
		if unit_type == UnitData.UnitType.INFANTRY and not offer.has("idle") and queue.queue.is_empty() and not queue.is_training and not building.is_researching() and building.hp > 0:
			offer["idle"] = building
		offer.paid += queue.queue.count(unit_type)
		if not queue.queue.is_empty() and queue.queue[0] == unit_type:
			offer.progress = maxf(offer.progress, queue.get_current_progress())
		if queue.get_queue_size() < shortest:
			shortest = queue.get_queue_size()
			offer.building = building
			offer.blocker = producer.unit_status[unit_type]
	return offer


func _refresh_field_recruit() -> void:
	_refresh_field_build()
	_refresh_field_advice()
	if _field_rally_until_msec >= 0 and Time.get_ticks_msec() >= _field_rally_until_msec:
		_field_rally_until_msec = -1
		_field_rally_label.add_theme_color_override("font_color", KingdomTheme.GOLD)
	_refresh_destination(_field_destination)
	for unit_type: int in _field_tiles:
		var button: Button = _field_tiles[unit_type]
		var offer := _field_offer(unit_type)
		if unit_type == UnitData.UnitType.INFANTRY:
			_refresh_field_levy(offer.get("idle", offer.building))
		button.disabled = offer.blocker != "ready"
		# Client taps await server confirmation. Never repeat speculative orders.
		_field_train_holds[unit_type].hold_enabled = not button.disabled and not NetworkSession.is_client()
		button.tooltip_text = "%s · %s" % [UnitData.get_unit_name(unit_type, 0), offer.blocker]
		button.accessibility_name = button.tooltip_text
		button.get_node("TilePortrait").modulate = Color(0.60, 0.60, 0.60) if button.disabled else Color.WHITE
		var status := _short_blocker(offer.blocker)
		if status in ["Build Barracks", "Build Workshop"]:
			status = status.replace("Build ", "+ ")
		ACTION_TILE.set_status(button, status)
		var missing: bool = offer.missing and field_build_offer.is_valid()
		button.get_node("PlanProducer").visible = missing
		var label := button.get_node_or_null("TileStatus") as Label
		if label != null:
			var color := KingdomTheme.GOLD if missing else KingdomTheme.RUST.lightened(0.25)
			if label.get_theme_color("font_color") != color:
				label.add_theme_color_override("font_color", color)
		CommandIcons.set_badge(button, str(offer.paid) if offer.paid > 0 else "")
		FieldStyle.production_meter(button, offer.progress)


func _levy_information() -> Dictionary:
	return {"title": "Levy · %s" % UnitData.get_unit_name(UnitData.UnitType.INFANTRY, 0), "body": EmergencyLevy.details(0)}


func _refresh_field_levy(barracks: BuildingBase) -> void:
	_levy_barracks = barracks
	var reason := EmergencyLevy.blocked_reason(barracks, 0) if barracks != null else "Barracks"
	_field_levy.disabled = not reason.is_empty()
	var info := _levy_information()
	_field_levy.tooltip_text = "%s · %d food\n%s" % [info.title, EmergencyLevy.FOOD_COST, reason if _field_levy.disabled else info.body]
	_field_levy.accessibility_name = _field_levy.tooltip_text
	_field_levy.get_node("TilePortrait").modulate = Color(0.6, 0.6, 0.6) if _field_levy.disabled else Color.WHITE
	ACTION_TILE.set_status(_field_levy, EmergencyLevy.short_reason(reason))


func _levy_context() -> Array:
	# Keep the original producer through a press, even when another goes idle.
	return [_surface, _field_levy.disabled, _levy_barracks.get_instance_id() if is_instance_valid(_levy_barracks) else 0]


func _request_field_levy() -> void:
	if _surface != "recruit" or _field_levy.disabled or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if is_instance_valid(_levy_barracks) and EmergencyLevy.blocked_reason(_levy_barracks, 0).is_empty():
		levy_requested.emit(_levy_barracks)
	_refresh_field_recruit()


func _request_field_recruit(unit_type: int) -> bool:
	if _surface != "recruit" or _field_tiles[unit_type].disabled or GameManager.current_state != GameManager.GameState.PLAYING:
		return false
	var offer := _field_offer(unit_type)
	if offer.building == null or offer.blocker != "ready":
		_refresh_field_recruit()
		return false
	var queue := offer.building.get_production_queue() as ProductionQueue
	var before := queue.get_queue_size()
	training_requested.emit(offer.building, unit_type)
	# Only a confirmed addition earns the hold receipt and another repeat.
	return is_instance_valid(queue) and queue.get_queue_size() > before


func _refresh_producers(producers: Array) -> void:
	var live_ids: Array[int] = []
	for producer: Dictionary in producers:
		var building: Node2D = producer.get("building")
		if not is_instance_valid(building):
			continue
		var id: int = building.get_instance_id()
		live_ids.append(id)
		if not _producer_rows.has(id):
			_create_producer(producer)
		var row: Dictionary = _producer_rows[id]
		row["trade"] = building.building_type == BuildingData.BuildingType.TRADE_POST
		(row.rallies as Control).visible = not row.trade
		row["military"] = bool(producer.get("military", false))
		(row.status as Label).text = str(producer.get("status", ""))
		var queue: Array = producer.get("queue", [])
		(row.status as Label).hide()
		(row.repeat as Button).hide()
		(row.undo as Button).disabled = queue.is_empty()
		(row.clear as Button).disabled = queue.is_empty()
		var rally: Button = row.rally
		var active: bool = bool(producer.get("active", false))
		var army_selected: bool = int(_snapshot.get("selected_military", 0)) > 0
		rally.disabled = not army_selected or not active
		var rally_help: String = "Rally future recruits to the selected army's current location. Existing units keep their orders." if army_selected else "Select your own troops first, then rally future recruits to their current location."
		if not active:
			rally_help = "Rally becomes available when this building is complete. Select your own troops to choose their location."
		if row.military:
			var caption: String = "Army spot" if army_selected else "Select army"
			CommandIcons.apply_labeled(rally, "rally", rally_help, caption if active else "Building…")
		else:
			CommandIcons.apply(rally, "rally", rally_help)
		(row.sacred as Button).disabled = not bool(producer.get("sacred_available", false)) or not bool(producer.get("active", false))
		if not row.military:
			(row.rally_status as Label).text = str(producer.get("rally_status", ""))
		row["queue_size"] = queue.size()
		var current := building.get_production_queue() as ProductionQueue
		row["levy_paid"] = current != null and not current.queue.is_empty() and current.queue[0] == UnitData.UnitType.INFANTRY and current.get_paid_cost(0) == EmergencyLevy.COST
		CommandIcons.set_badge(row.queue_toggle, str(queue.size()) if not queue.is_empty() else "")
		(row.status as Label).tooltip_text = "%s\nQueue includes the unit currently training.\n%s\n%s" % [str(producer.get("status", "")), " / ".join(queue), str(producer.get("rally_status", ""))]
		for unit_type: int in row.train:
			var button: Button = row.train[unit_type]
			button.disabled = not bool(producer.get("active", false))
			var blocker: String = str((producer.get("unit_status", {}) as Dictionary).get(unit_type, ""))
			var status_label: Label = row.train_status[unit_type]
			var role: String = "Gather & build" if unit_type == UnitData.UnitType.VILLAGER else UnitData.get_unit_counter_description(unit_type, 0)
			button.tooltip_text = "%s\n%s\n%s" % [UnitData.get_unit_name(unit_type, 0), role, blocker.capitalize()]
			var paid_queue: ProductionQueue = building.get_production_queue()
			var count: int = paid_queue.queue.count(unit_type) if paid_queue != null else 0
			CommandIcons.set_badge(button, str(count) if count > 0 else "")
			FieldStyle.production_meter(button, paid_queue.get_current_progress() if paid_queue != null and not paid_queue.queue.is_empty() and paid_queue.queue[0] == unit_type else -1.0)
			button.get_node("TilePortrait").modulate = Color.WHITE if blocker == "ready" else Color(0.65, 0.65, 0.65)
			status_label.text = role if blocker == "ready" else blocker.capitalize()
			ACTION_TILE.set_status(button, _short_blocker(blocker))
			status_label.add_theme_color_override("font_color", KingdomTheme.MUTED if blocker == "ready" else KingdomTheme.AMBER)
	for id: int in _producer_rows.keys():
		if id not in live_ids:
			var card: Control = _producer_rows[id].card
			card.visible = false
			card.queue_free()
			_producer_rows.erase(id)


static func apply_repeat_caption(button: Button, unit_type: int, enabled: bool) -> void:
	var state: String = "ON" if enabled else "OFF"
	var full_name: String = UnitData.get_unit_name(unit_type, 0) if unit_type >= 0 else "Train first"
	# The recruitment card and accessible action retain the full unit name.
	var caption: String = "Siege" if unit_type == UnitData.UnitType.SIEGE else full_name
	CommandIcons.apply(button, "repeat", "Repeat %s: %s. Each training order is paid. Turning Repeat OFF leaves paid units queued; Clear & stop refunds them." % [full_name, state], "%s\n%s" % [caption, state])


func _create_producer(producer: Dictionary) -> void:
	var building: Node2D = producer.building
	var id: int = building.get_instance_id()
	var card := PanelContainer.new()
	card.name = "Producer_%d" % id
	card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_producer_list.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	card.add_child(content)
	var status := _label("")
	status.autowrap_mode = TextServer.AUTOWRAP_OFF
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(status)
	var military: bool = bool(producer.get("military", false))
	var paid := _label("", 13)
	paid.name = "RecruitReceipt"
	paid.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	paid.add_theme_constant_override("line_spacing", 0)
	paid.max_lines_visible = 3
	paid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paid.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var training := HBoxContainer.new()
	training.add_theme_constant_override("separation", 6)
	content.add_child(training)
	var train_buttons: Dictionary = {}
	var train_status: Dictionary = {}
	for unit_type: int in producer.get("trainable", []):
		var cost: Dictionary = UnitData.get_unit_cost(unit_type, 0)
		var costs: PackedStringArray = []
		for resource: String in RESOURCES:
			if int(cost.get(resource, 0)) > 0:
				costs.append("%d%s" % [int(cost[resource]), resource.left(1).to_upper()])
		var unit_card := VBoxContainer.new()
		unit_card.custom_minimum_size.x = TRAIN_CARD_WIDTH
		unit_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		training.add_child(unit_card)
		var button := _button("%s\n%s" % [UnitData.get_unit_name(unit_type, 0), " ".join(costs)], "Train_%d" % unit_type, TRAIN_CARD_WIDTH)
		button.add_theme_font_size_override("font_size", 12)
		var portrait_path: String = UnitData.get_unit_icon_path(unit_type, 0)
		if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
			button.icon = load(portrait_path)
			button.add_theme_constant_override("icon_max_width", int(CommandIcons.GLYPH_SIZE))
			button.expand_icon = false
		button.pressed.connect(func() -> void:
			if is_instance_valid(building):
				training_requested.emit(building, unit_type))
		unit_card.add_child(button)
		ACTION_TILE.apply(button, load(portrait_path) if not portrait_path.is_empty() else null, cost, Vector2(TRAIN_CARD_WIDTH, 64))
		_attach_repeat(button, func() -> bool:
			if not is_instance_valid(building) or button.disabled:
				return false
			training_requested.emit(building, unit_type)
			return true)
		train_buttons[unit_type] = button
		var unit_status := _label("", 12)
		unit_status.name = "TrainingStatus_%d" % unit_type
		unit_card.add_child(unit_status)
		unit_status.hide()
		train_status[unit_type] = unit_status
	# Military producers train one role each. Keep the receipt in the spare
	# space beside that portrait, so its expiry cannot move a touch target.
	var rally_status := _destination_label() if military else _label("", 12)
	if military:
		var readout := VBoxContainer.new()
		readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Three 16px receipt lines and the 16px destination fill the
		# portrait exactly. Pin the strip even when the receipt is short.
		paid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		readout.add_theme_constant_override("separation", 0)
		training.add_child(readout)
		readout.add_child(paid)
		readout.add_child(rally_status)
	else:
		training.add_child(paid)
		paid.hide()
		rally_status.name = "RallyStatus"
		content.add_child(rally_status)
		rally_status.hide()
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	actions.hide()
	var queue_toggle := _icon_button("queue", "Expand queue refunds", "QueueDisclosure", 48)
	if not military:
		content.add_child(actions)
		content.add_child(queue_toggle)
	queue_toggle.pressed.connect(func() -> void:
		actions.visible = not actions.visible
		queue_toggle.set_pressed_no_signal(actions.visible)
		if military and get_parent().has_method("_queue_mobile_layout_refresh"):
			get_parent().call("_queue_mobile_layout_refresh"))
	var repeat_button := _icon_button("repeat", "Repeat paid training while resources and population room allow", "Repeat", 120, "Repeat\nOFF")
	repeat_button.toggle_mode = true
	repeat_button.toggled.connect(func(enabled: bool) -> void:
		if is_instance_valid(building):
			repeat_requested.emit(building, enabled))
	actions.add_child(repeat_button)
	repeat_button.hide()
	var undo := _icon_button("undo", "Refund the last paid unit", "UndoLast", 120, "")
	undo.tooltip_text = "Refund the last paid unit and its population reservation."
	undo.pressed.connect(func() -> void:
		if is_instance_valid(building) and _producer_rows.has(id):
			cancellation_requested.emit(building, int(_producer_rows[id].queue_size) - 1))
	actions.add_child(undo)
	var clear := _icon_button("clear", "Refund all queued units", "ClearAndStop", 120, "")
	clear.tooltip_text = "Refund every queued unit and reserved population slot."
	clear.pressed.connect(func() -> void:
		if is_instance_valid(building):
			cancellation_requested.emit(building, ProductionQueue.CANCEL_ALL_INDEX))
	actions.add_child(clear)
	var rallies := HBoxContainer.new()
	rallies.add_theme_constant_override("separation", 6)
	content.add_child(rallies)
	if military:
		# Put refunds below their disclosure. A second tap at the same point
		# closes the row instead of cancelling the last paid order.
		rallies.add_child(queue_toggle)
		content.add_child(actions)
		queue_toggle.custom_minimum_size.x = TRAIN_CARD_WIDTH
		CommandIcons.apply_labeled(queue_toggle, "queue", queue_toggle.tooltip_text, "Queue")
		CommandIcons.apply_labeled(undo, "undo", undo.tooltip_text, "Refund last")
		CommandIcons.apply_labeled(clear, "clear", clear.tooltip_text, "Refund all")
	var rally := _icon_button("rally", "Rally future recruits to the selected army", "RallyToArmy", TRAIN_CARD_WIDTH, "Rally to army")
	rally.tooltip_text = "Send future trained units to the selected army’s current location. Existing units keep their orders."
	rally.pressed.connect(func() -> void:
		if is_instance_valid(building):
			rally_requested.emit(building))
	rallies.add_child(rally)
	var sacred := _icon_button("sacred", "Rally future recruits to the Sacred Site", "RallyToSacred", TRAIN_CARD_WIDTH, "")
	sacred.tooltip_text = "All future recruits go to the public Sacred location. Existing units keep their orders."
	sacred.pressed.connect(func() -> void:
		if is_instance_valid(building):
			sacred_rally_requested.emit(building))
	rallies.add_child(sacred)
	if military:
		CommandIcons.apply_labeled(sacred, "sacred", sacred.tooltip_text, "Sacred")
	_producer_rows[id] = {"card": card, "training": training, "queue_toggle": queue_toggle, "status": status, "paid": paid, "repeat": repeat_button, "undo": undo, "clear": clear, "rally": rally, "sacred": sacred, "rallies": rallies, "rally_status": rally_status, "train": train_buttons, "train_status": train_status, "queue_size": 0}


func show_farm_receipt(source: String, requested: bool) -> void:
	# The client can request the same worker and site more than once before
	# the next snapshot. Only count foundations placed by the local authority.
	if requested:
		show_feedback("%s worker requested for a Farm at home" % source.capitalize())
		return
	var now := Time.get_ticks_msec()
	if now >= _farm_burst_until_msec:
		_farm_sources.clear()
	_farm_sources.append(source)
	var message := "%s worker building a Farm at home" % source.capitalize()
	if _farm_sources.size() > 1:
		message = "+%d Farms" % _farm_sources.size()
		var transfers: PackedStringArray = []
		for job: String in ["wood", "gold"]:
			var count := _farm_sources.count(job)
			if count > 0:
				var role := "woodcutter" if job == "wood" else "miner"
				transfers.append("%d %s%s" % [count, role, "" if count == 1 else "s"])
		if not transfers.is_empty():
			message += " · " + ", ".join(transfers)
		message += " · Undo last only"
	show_feedback(message)
	if _farm_button.is_visible_in_tree():
		_farm_burst_until_msec = now + FARM_BURST_MSEC


func show_feedback(message: String, success: bool = true) -> void:
	_farm_burst_until_msec = 0
	_feedback_until_msec = Time.get_ticks_msec() + 6000
	_feedback.text = message
	_feedback.tooltip_text = message
	_feedback.add_theme_color_override("font_color", KingdomTheme.TEAL if success else KingdomTheme.AMBER)


func show_queue_refund(returned: PackedStringArray) -> void:
	# Remove the earlier payment even when the server has not confirmed a
	# refund. Only the military card has room for an inline receipt.
	_clear_feedback()
	if not returned.is_empty() and bool(_producer_rows.get(_selected_producer_id(), {}).get("military", false)):
		show_feedback("Refunded " + " · ".join(returned))


func _clear_feedback() -> void:
	_farm_burst_until_msec = 0
	_feedback_until_msec = 0
	_feedback.text = ""
	_feedback.tooltip_text = ""
	_feedback.add_theme_color_override("font_color", KingdomTheme.MUTED)


func tuck() -> void:
	if _tucking or not panel.visible or _surface.is_empty():
		return
	_tucking = true
	var launcher: Control = _economy_button if _surface == "economy" else _army_button
	panel.pivot_offset = launcher.get_global_rect().get_center() - panel.get_global_rect().position
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tween: Tween = create_tween().set_parallel(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(panel, "scale", Vector2(0.12, 0.12), 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(panel, "modulate:a", 0.0, 0.16)
	tween.chain().tween_callback(func() -> void:
		_tucking = false
		panel.scale = Vector2.ONE
		panel.modulate.a = 1.0
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		var resume_train := _surface == "economy" and _showing_production()
		surface_requested.emit("")
		# Only the deliberate tuck gesture grants one return to Train.
		# Ordinary closes and subsequent sheets invalidate it in set_surface.
		if resume_train and _surface in ["", "none"]:
			_tucked_train = true
			set_process_input(true))


func is_tucking() -> bool:
	return _tucking


func _input(event: InputEvent) -> void:
	# Observe the next press without claiming it from the field or HUD.
	if not event.is_pressed():
		return
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		if _tucked_train and _economy_button.get_global_rect().has_point(event.position):
			return
		if _army_selected_msec >= 0 and _army_button.get_global_rect().has_point(event.position):
			return
	_clear_rail_repeat()


func _clear_rail_repeat() -> void:
	_tucked_train = false
	_army_selected_msec = -1
	set_process_input(false)
	set_process(false)
	if _army_cue.visible:
		_army_cue.hide()
		_refresh_army_launcher()


func set_surface(surface: String) -> void:
	_clear_rail_repeat()
	if surface not in ["", "none"]:
		_timber_receipt.hide()
		_scout_receipt.hide()
	var changed: bool = _surface != surface
	_surface = surface
	_show_home_farm()
	if surface == "army" and not _army_page_initialized:
		# The opening Scout is unarmed: first-time players need recruitment.
		_army_recruit_page = _next_army_page_is_recruit()
		_army_page_initialized = true
	panel.visible = surface in ["economy", "army"]
	if surface == "recruit":
		if changed:
			_field_dock_inset = 0.0
			_field_roster_reserve = 0.0
			_field_rally_until_msec = 0
		if _field_recruit == null:
			_build_field_recruit()
		_refresh_field_recruit()
	if _field_recruit != null:
		_field_recruit.visible = surface == "recruit"
		_field_rally.visible = surface == "recruit"
		if surface != "recruit":
			_levy_hold.cancel_gesture("tray_closed")
			for hold: HUDHoldControl in _field_train_holds.values():
				hold.cancel_gesture("tray_closed")
			for hold: HUDHoldControl in _field_build_holds:
				hold.cancel_gesture("tray_closed")
			_field_build_role = -1
			_field_build.hide()
			_field_advice.hide()
	_economy.visible = surface == "economy"
	_army.visible = surface == "army"
	if surface != "economy":
		# Research is a page of the economy sheet with its own launcher; closing
		# the sheet returns the Economy launcher to Workers.
		_research_page = false
		_cancel_armed_key = ""
	_title.text = "Economy" if surface == "economy" else "Army"
	_army_button.set_pressed_no_signal(surface == "army")
	if panel.visible and _sheet_stale and not _snapshot.is_empty():
		update_snapshot(_snapshot)
	if changed:
		_shelter_contact = NO_SHELTER_CONTACT
		_held_field_rally = ""
		_clear_feedback()
		_scroll.scroll_vertical = 0
		_details_page = false
		if surface == "economy" and not _production_page and not _research_page:
			_enter_workers()
	_refresh_pages()


func _set_production_page(enabled: bool) -> void:
	if _production_page != enabled or _research_page:
		_clear_feedback()
		if not enabled and _surface == "economy":
			_enter_workers()
	_research_page = false
	_production_page = enabled
	_details_page = false
	_scroll.scroll_vertical = 0
	_refresh_pages()


func _set_army_recruit_page(enabled: bool) -> void:
	if _army_recruit_page != enabled:
		_clear_feedback()
	_army_recruit_page = enabled
	_army_page_initialized = true
	_details_page = false
	_scroll.scroll_vertical = 0
	_refresh_pages()


func _showing_production() -> bool:
	return _army_recruit_page if _surface == "army" else (_production_page and not _research_page)


# --- Research page -------------------------------------------------------------
# Opened in one tap from its own rail launcher. Every technology, grouped by
# the building that researches it, with one-tap start in an idle building of
# that type; the age-up is the wide gold tile at the top. Running research
# shows its meter and is cancelled by two separate taps (the first arms the
# tile: "Cancel?"), so neither a double tap nor a stray thumb can undo it.

const RESEARCH_TILE_SIZE := Vector2(66, 54)
const RESEARCH_AGE_TILE_SIZE := Vector2(136, 54)
const RESEARCH_HEADING_WIDTH := 52.0
const RESEARCH_ROW_GAP := 4
## Building types with a row of their own; the rest share the last row.
const RESEARCH_OWN_ROWS := 3
## Heading, age tile and two tiles (or four tiles), plus the sheet's padding.
const RESEARCH_SHEET_WIDTH := RESEARCH_HEADING_WIDTH + 4.0 + 66.0 * 4.0 + 4.0 * 3.0 + 16.0
var _research_group_headings: Array[Dictionary] = []
var _research_notice_text: String = ""
var _research_notice_until_msec: int = 0
const RESEARCH_AGE_KEY: String = "age"
var _cancel_armed_key: String = ""


func _on_research_rail_pressed() -> void:
	if _showing_research():
		_research_button.set_pressed_no_signal(true)
		return
	_research_page = true
	_details_page = false
	if _surface == "economy":
		_set_research_page(true)
	else:
		surface_requested.emit("economy")
		# The HUD may refuse a sheet (pause, placement): do not stay latched.
		if _surface != "economy":
			_research_page = false
			_research_button.set_pressed_no_signal(false)


func _on_economy_rail_pressed() -> void:
	# Refunds on Train can sit directly under the job grid. An ordinary bag
	# opening must land on Workers before the very first assignment tap.
	if _surface != "economy":
		_production_page = _tucked_train and not _show_timber_cue()
	surface_requested.emit("" if _surface == "economy" else "economy")


func open_research() -> void:
	if not _showing_research():
		_on_research_rail_pressed()


## Researches (and the age-up) that could be started this instant.
func count_ready_research() -> int:
	var ready: int = 0
	var keys: Array = _research_tiles.keys()
	for key: String in keys:
		var research_id: String = _research_id_for(key)
		var definition: Dictionary = GameManager.get_research_definition(0, research_id)
		if definition.is_empty() or (key == RESEARCH_AGE_KEY and GameManager.get_player_age(0) >= GameManager.MAX_AGE):
			continue
		var building: Node2D = _research_building_for(research_id, int(definition["building_type"]))
		if building == null or str(building.get("research_id")) == research_id:
			continue
		if str(GameManager.get_research_failure_reason(0, building, research_id)).is_empty():
			ready += 1
	return ready


func _refresh_research_badge() -> void:
	if _research_button == null:
		return
	_research_ready = count_ready_research() if GameManager.current_state == GameManager.GameState.PLAYING else 0
	# H: ink badge (amber is the idle-worker count on Economy beside it).
	CommandIcons.set_badge(_research_button, str(_research_ready) if _research_ready > 0 else "", false)
	var label: String = "Research: every technology"
	if _research_ready > 0:
		label += " · %d ready" % _research_ready
	_research_button.tooltip_text = label
	_research_button.accessibility_name = label


func _set_research_page(enabled: bool) -> void:
	if _research_page != enabled:
		_clear_feedback()
	_research_page = enabled
	_details_page = false
	_scroll.scroll_vertical = 0
	_refresh_research()
	_refresh_pages()


func _showing_research() -> bool:
	return _surface == "economy" and _research_page


func _build_research() -> void:
	## Four rows that fit a phone without scrolling: Town Center, Resource
	## Camp, Blacksmith, and the three military buildings together. Each row
	## is named at its left; a chain (Forging, then Iron Casting) is one tile.
	_research_list = VBoxContainer.new()
	_research_list.name = "ResearchList"
	_research_list.add_theme_constant_override("separation", RESEARCH_ROW_GAP)
	_economy.add_child(_research_list)
	var groups: Array = []
	var military: Array[int] = []
	for building_type: int in TechData.RESEARCH_BUILDING_ORDER:
		if groups.size() < RESEARCH_OWN_ROWS:
			groups.append([building_type])
		else:
			military.append(building_type)
	if not military.is_empty():
		groups.append(military)
	for group: Array in groups:
		var row := HBoxContainer.new()
		row.name = "ResearchRow_%d" % int(group[0])
		row.add_theme_constant_override("separation", 4)
		_research_list.add_child(row)
		var heading: Label = _label("", 10)
		heading.name = "ResearchHeading_%d" % int(group[0])
		heading.custom_minimum_size = Vector2(RESEARCH_HEADING_WIDTH, RESEARCH_TILE_SIZE.y)
		heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		heading.add_theme_constant_override("line_spacing", -1)
		heading.add_theme_color_override("font_color", KingdomTheme.MUTED)
		row.add_child(heading)
		_research_group_headings.append({"label": heading, "types": group})
		for building_type: int in group:
			_research_headings[building_type] = heading
			var keys: Array[String] = []
			if building_type == BuildingData.BuildingType.TOWN_CENTER:
				keys.append(RESEARCH_AGE_KEY)
			for definition: Dictionary in TechData.RESEARCH_DEFS:
				if int(definition["building_type"]) == building_type and TechData.is_available_to(definition, GameManager.get_player_civilization(0)):
					keys.append(str(definition["id"]))
			for key: String in keys:
				var tile: Button = _button("", "ResearchTile_" + key, _research_tile_size(key).x)
				tile.pressed.connect(_on_research_tile_pressed.bind(key))
				row.add_child(tile)
				_research_tiles[key] = tile


static func _research_group_name(types: Array) -> String:
	if types.size() > 1:
		return "Military"
	match int(types[0]):
		BuildingData.BuildingType.TOWN_CENTER: return "Town Center"
		BuildingData.BuildingType.RESOURCE_CAMP: return "Resource Camp"
	return BuildingData.get_building_name(int(types[0]))


func _research_tile_hidden(key: String) -> bool:
	## One tile per chain: a finished tier makes way for its successor, and a
	## successor waits out of sight until its predecessor is done.
	if key == RESEARCH_AGE_KEY:
		return false
	var requires: String = str(TechData.get_research_definition(key).get("requires", ""))
	if not requires.is_empty() and not GameManager.has_research(0, requires):
		return true
	if GameManager.has_research(0, key):
		for definition: Dictionary in TechData.RESEARCH_DEFS:
			if str(definition.get("requires", "")) == key:
				return true
	return false


func _research_notice(message: String) -> void:
	## Research feedback lives in the sheet's title line, so the four rows
	## never move under the thumb.
	_research_notice_text = message
	_research_notice_until_msec = Time.get_ticks_msec() + CommandRow.CANCEL_ARM_MSEC
	_title.text = message


func _research_tile_size(key: String) -> Vector2:
	return RESEARCH_AGE_TILE_SIZE if key == RESEARCH_AGE_KEY else RESEARCH_TILE_SIZE


func _research_cancel_key(building: Node2D, research_id: String) -> String:
	return CommandRow.cancel_key(building, research_id)


func _research_id_for(key: String) -> String:
	if key != RESEARCH_AGE_KEY:
		return key
	return TechData.age_research_id(mini(GameManager.get_player_age(0) + 1, GameManager.MAX_AGE))


func _research_building_for(research_id: String, building_type: int) -> Node2D:
	## The building researching it, else an idle completed one, else any of the type.
	var fallback: Node2D = null
	var idle: Node2D = null
	for building: Node2D in GameManager.get_player_buildings(0):
		if int(building.get("building_type")) != building_type:
			continue
		if str(building.get("research_id")) == research_id:
			return building
		var active: bool = int(building.get("state")) == BuildingBase.State.ACTIVE
		if active and str(building.get("research_id")).is_empty() and idle == null:
			idle = building
		if fallback == null or active:
			fallback = building
	return idle if idle != null else fallback


func _refresh_research() -> void:
	_refresh_research_badge()
	if _research_list == null or not _showing_research():
		return
	for group: Dictionary in _research_group_headings:
		var built: bool = GameManager.count_active_buildings(0, group.types) > 0
		var heading: Label = group.label
		heading.text = _research_group_name(group.types)
		heading.add_theme_color_override("font_color", KingdomTheme.PARCHMENT if built else KingdomTheme.MUTED.darkened(0.2))
	if not _research_notice_text.is_empty() and Time.get_ticks_msec() >= _research_notice_until_msec:
		_research_notice_text = ""
		_title.text = "Research"
	for key: String in _research_tiles:
		var tile: Button = _research_tiles[key]
		tile.visible = not _research_tile_hidden(key)
		if not tile.visible:
			continue
		var research_id: String = _research_id_for(key)
		var definition: Dictionary = GameManager.get_research_definition(0, research_id)
		if definition.is_empty() or (key == RESEARCH_AGE_KEY and GameManager.get_player_age(0) >= GameManager.MAX_AGE):
			ACTION_TILE.apply(tile, CommandIcons.get_icon("age_up"), {}, _research_tile_size(key), GameManager.get_age_name(GameManager.get_player_age(0)))
			ACTION_TILE.set_status(tile, "Final age")
			FieldStyle.production_meter(tile, -1.0)
			tile.disabled = true
			continue
		var host_type: int = int(definition["building_type"])
		var host_name: String = BuildingData.get_building_name(host_type)
		var building: Node2D = _research_building_for(research_id, host_type)
		var running: bool = building != null and str(building.get("research_id")) == research_id
		var reason: String = "" if running else ("needs_host" if building == null else str(GameManager.get_research_failure_reason(0, building, research_id)))
		var status: String = ""
		var blocked_copy: String = ""
		var cancel_armed: bool = running and _cancel_armed_key == _research_cancel_key(building, research_id) and CommandRow.is_cancel_armed(_cancel_armed_key)
		if running:
			status = "Cancel?" if cancel_armed else "%d%%" % int(float(building.call("get_research_ratio")) * 100.0)
			blocked_copy = "In progress in your %s. Tap, then tap again to cancel for a full refund." % host_name
		elif reason in ["needs_host", "building_incomplete"]:
			status = "Not built"
			blocked_copy = "Build a %s first." % host_name
		elif not reason.is_empty():
			blocked_copy = str(GameManager.describe_research_failure(0, research_id, reason))
			status = blocked_copy
			match reason:
				"already_researched": status = "Done"
				"building_busy": status = "Busy"
				"needs_building": status = "Need building"
				"age_required": status = status.trim_suffix(" Age")
		var icon_path: String = str(definition.get("icon", ""))
		var icon: Texture2D = load(icon_path) as Texture2D if not icon_path.is_empty() and ResourceLoader.exists(icon_path) else null
		var caption: String = str(definition.get("short", definition.get("name", research_id)))
		if key == RESEARCH_AGE_KEY:
			# The age-up is the headline of the page: wide, gold-rimmed, named in full.
			caption = GameManager.get_age_name(mini(GameManager.get_player_age(0) + 1, GameManager.MAX_AGE))
			if icon == null:
				icon = CommandIcons.get_icon("age_up")
		ACTION_TILE.apply(tile, icon, definition.get("cost", {}), _research_tile_size(key), caption)
		ACTION_TILE.set_status(tile, status)
		if key == RESEARCH_AGE_KEY:
			_gild_age_tile(tile, reason.is_empty() or running)
		FieldStyle.production_meter(tile, float(building.call("get_research_ratio")) if running else -1.0)
		tile.disabled = not running and not reason.is_empty()
		(tile.get_node("TilePortrait") as CanvasItem).modulate = Color.WHITE if reason.is_empty() or running or reason == "already_researched" else Color(0.6, 0.6, 0.6)
		tile.tooltip_text = "%s\n%s\n%d seconds · %s" % [str(definition.get("name", research_id)), str(definition.get("desc", "")), ceili(float(definition.get("time", 0.0))), blocked_copy if not blocked_copy.is_empty() else "Tap to research"]
		tile.accessibility_name = tile.tooltip_text.replace("\n", ". ")


func _gild_age_tile(tile: Button, lit: bool) -> void:
	for state: String in ["normal", "hover", "disabled"]:
		var style := tile.get_theme_stylebox(state) as StyleBoxFlat
		if style == null:
			continue
		style = style.duplicate() as StyleBoxFlat
		style.border_color = KingdomTheme.GOLD if lit else KingdomTheme.GOLD.darkened(0.45)
		style.set_border_width_all(2)
		tile.add_theme_stylebox_override(state, style)
	var name_label := tile.get_node_or_null("TileName") as Label
	if name_label != null:
		name_label.add_theme_color_override("font_color", KingdomTheme.GOLD if lit else KingdomTheme.MUTED)


func _on_research_tile_pressed(key: String) -> void:
	var research_id: String = _research_id_for(key)
	var definition: Dictionary = GameManager.get_research_definition(0, research_id)
	if definition.is_empty():
		return
	var building: Node2D = _research_building_for(research_id, int(definition["building_type"]))
	if building != null and str(building.get("research_id")) == research_id:
		# Running: the first tap arms, a second separate tap cancels.
		var cancel_key: String = _research_cancel_key(building, research_id)
		if CommandRow.tap_cancel(cancel_key):
			_cancel_armed_key = ""
			research_requested.emit(building, research_id)
			_research_notice("%s cancelled · refunded" % str(definition.get("name", research_id)))
		else:
			_cancel_armed_key = cancel_key
			_research_notice("Tap again to cancel")
		_refresh_research.call_deferred()
		return
	if building == null or not GameManager.can_research(0, building, research_id):
		_research_notice("%s: unavailable" % str(definition.get("name", research_id)))
		return
	research_requested.emit(building, research_id)
	_research_notice("%s · %d s" % [str(definition.get("name", research_id)), ceili(float(definition.get("time", 0.0)))])
	_refresh_research.call_deferred()


func _visible_producer_ids() -> Array[int]:
	var ids: Array[int] = []
	for id: int in _producer_rows:
		if _surface != "army" or bool(_producer_rows[id].get("military", false)):
			ids.append(id)
	return ids


func _selected_producer_id() -> int:
	var ids: Array[int] = _visible_producer_ids()
	if ids.is_empty():
		return 0
	var held_id: int = _army_producer_id if _surface == "army" else _economy_producer_id
	var index: int = _army_producer_index if _surface == "army" else _producer_index
	index = ids.find(held_id) if held_id in ids else clampi(index, 0, ids.size() - 1)
	if _surface == "army":
		_army_producer_index = index
		_army_producer_id = ids[index]
	else:
		_producer_index = index
		_economy_producer_id = ids[index]
	return ids[index]


func _step_producer(direction: int) -> void:
	var ids: Array[int] = _visible_producer_ids()
	if ids.is_empty():
		return
	var current: int = ids.find(_selected_producer_id())
	var next: int = posmod(current + direction, ids.size())
	if next != current:
		_clear_feedback()
	if _surface == "army":
		_army_producer_index = next
		_army_producer_id = ids[next]
	else:
		_producer_index = next
		_economy_producer_id = ids[next]
	_refresh_pages()


func _refresh_pages() -> void:
	var economy_open: bool = _surface == "economy"
	var army_open: bool = _surface == "army"
	var recruiting: bool = army_open and _army_recruit_page
	_show_rallies = _show_rallies and recruiting and _details_page
	var production: bool = _showing_production()
	# Expanded finite queue controls must stay reachable in the bounded sheet.
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var ids: Array[int] = _visible_producer_ids()
	var empty_recruit: bool = recruiting and ids.is_empty()
	_refresh_economy_launcher(_economy_button.accessibility_name)
	_economy.visible = (economy_open or recruiting) and not _details_page and not empty_recruit
	_details.visible = (economy_open or recruiting) and _details_page
	_army.visible = army_open and not _army_recruit_page and not _details_page
	_army_notes.visible = army_open and not _army_recruit_page and _details_page
	_recruit_empty.visible = empty_recruit and not _details_page
	for child: Node in _recruit_empty.get_children():
		if child is Label: child.hide()
	_farm_button.visible = economy_open and not production and not _details_page
	_info_button.visible = economy_open or army_open
	_info_button.set_pressed_no_signal(_details_page)
	var info_description: String = "Army field notes: assemble, attack-move and withdraw" if army_open and not recruiting else "Show current worker or producer details"
	if army_open and not recruiting and not (_snapshot.get("battle_lesson", {}) as Dictionary).is_empty():
		info_description = "Army field notes: observed losses, counters, attack-move and withdraw"
	CommandIcons.apply(_info_button, "back" if _details_page else "info", "Back to actions" if _details_page else info_description)
	if army_open:
		_title.text = "Army field notes" if _details_page else "Army & groups"
	var research: bool = _showing_research()
	if research:
		_title.text = _research_notice_text if not _research_notice_text.is_empty() and Time.get_ticks_msec() < _research_notice_until_msec else "Research"
	_title.visible = research
	_workers_tab.visible = economy_open
	_production_tab.visible = economy_open
	_economy_button.set_pressed_no_signal(economy_open)
	_research_button.set_pressed_no_signal(research)
	_recruit_tab.visible = army_open
	_groups_tab.visible = army_open
	_recruit_tab.set_pressed_no_signal(_army_recruit_page)
	_groups_tab.set_pressed_no_signal(not _army_recruit_page)
	# Research has its own rail launcher, so the Train header has room for both
	# producer arrows again (Workers, Train, previous, next, Info, Close).
	_previous_producer.visible = (economy_open or army_open) and production and ids.size() > 1 and not _show_rallies
	_next_producer.visible = (economy_open or army_open) and production and ids.size() > 1 and not _show_rallies
	_previous_producer.disabled = ids.size() <= 1
	_next_producer.disabled = ids.size() <= 1
	_workers_tab.set_pressed_no_signal(not _production_page and not research)
	_production_tab.set_pressed_no_signal(_production_page and not research)
	for child: Node in _economy.get_children():
		if child is Control:
			(child as Control).visible = child == _research_list if research else (child != _research_list and (child == _producer_list) == production)
	if research:
		_info_button.visible = false
		_farm_button.visible = false
	_timber_button.visible = _farm_button.visible
	if _timber_button.visible:
		_refresh_timber_button()
	# Details have their own touch-accessible page, keeping actions unscrolled.
	_economy_health.hide()
	_food_stock.hide()
	_population.hide()
	_summary.hide()
	_farm_blocker.hide()
	_feedback.visible = Time.get_ticks_msec() < _feedback_until_msec and not research
	# Beta 33: each page tab names itself under its icon.
	for entry: Array in [[_workers_tab, "economy", "Assign workers", "Workers"], [_production_tab, "base", "Train workers", "Train"], [_recruit_tab, "army", "Recruit fighters", "Recruit"], [_groups_tab, "group_recall", "Army groups", "Groups"]]:
		CommandIcons.apply_labeled(entry[0], entry[1], entry[2], entry[3])
		(entry[0] as Button).custom_minimum_size.x = 48
	var selected_id: int = _selected_producer_id()
	for id: int in _producer_rows:
		(_producer_rows[id].card as Control).visible = id == selected_id
	if production and bool(_producer_rows.get(selected_id, {}).get("military", false)):
		_refresh_destination(_producer_rows[selected_id].rally_status, selected_id)
		var receipt: Label = _producer_rows[selected_id].paid
		var unit_type: int = _producer_rows[selected_id].train.keys()[0]
		var detail := UnitData.get_unit_name(unit_type, 0) + "\nHold to queue more"
		if _producer_rows[selected_id].get("levy_paid", false):
			detail = "Levy · %s\nPaid %d food" % [UnitData.get_unit_name(unit_type, 0), EmergencyLevy.FOOD_COST]
		receipt.text = _feedback.text if _feedback.visible else detail
		receipt.tooltip_text = receipt.text
		receipt.add_theme_color_override("font_color", _feedback.get_theme_color("font_color") if _feedback.visible else KingdomTheme.MUTED)
		_feedback.hide()
	var trade_production: bool = production and bool(_producer_rows.get(selected_id, {}).get("trade", false))
	var trade_parent: HBoxContainer = _producer_rows[selected_id].training if economy_open and trade_production else _header
	if _trade_actions.get_parent() != trade_parent:
		_trade_actions.reparent(trade_parent, false)
	if trade_parent == _header:
		var before_info: int = _info_button.get_index() - (1 if _trade_actions.get_index() < _info_button.get_index() else 0)
		_header.move_child(_trade_actions, before_info)
	_trade_actions.visible = economy_open and not research and not _details_page and bool(_snapshot.get("has_trade", false)) and (not production or trade_production)
	# Six 48px targets fit the worker header without widening the sheet. Trade
	# production uses spare room beside its sole unit card, never another row.
	_header.add_theme_constant_override("separation", 0 if _trade_actions.visible and trade_parent == _header else 2)
	_refresh_details()
	var signature: String = "%s:%s:%s:%s:%s:%s:%s" % [_surface, production, selected_id, ids.size(), _details_page, research, _farm_button.visible and _feedback.visible]
	if signature != _page_layout_signature:
		_page_layout_signature = signature
		if panel.visible and get_parent().has_method("_queue_mobile_layout_refresh"):
			get_parent().call("_queue_mobile_layout_refresh")


func _refresh_rally_list() -> void:
	if _rally_list == null:
		_rally_list = GridContainer.new()
		_rally_list.name = "RallyBreakdown"
		_rally_list.columns = 2
		_rally_list.add_theme_constant_override("h_separation", 8)
		_rally_list.add_theme_constant_override("v_separation", 6)
		_details.add_child(_rally_list)
		_details.move_child(_rally_list, 0)
		for heading: String in ["Building", "Rally point"]:
			var header := _label(heading)
			KingdomTheme.apply_eyebrow(header)
			header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if heading == "Rally point":
				header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_rally_list.add_child(header)
	var rows: Array[Dictionary] = rally_destinations.call()
	_rally_list.visible = not rows.is_empty()
	for index: int in rows.size():
		var cell := 2 + index * 2
		if cell == _rally_list.get_child_count():
			_rally_list.add_child(_label("", 12))
			_rally_list.add_child(_destination_label())
		var source: Label = _rally_list.get_child(cell)
		source.text = rows[index].source
		_set_destination(_rally_list.get_child(cell + 1), rows[index].short, rows[index].detail)
	for index: int in _rally_list.get_child_count():
		_rally_list.get_child(index).visible = index < 2 + rows.size() * 2


func _refresh_details() -> void:
	var lines: PackedStringArray = []
	if _rally_list != null and not _show_rallies:
		_rally_list.hide()
	if _show_rallies:
		_refresh_rally_list()
		lines.append("Tap Recruit to change a rally point." if _rally_list.visible else "No finished military buildings.")
	elif not _showing_production():
		var economy: Dictionary = _snapshot.get("economy", {})
		var facts: Dictionary = _snapshot.get("economy_facts", {})
		var workers: Dictionary = _snapshot.get("workers", {})
		lines.append(_summary.text)
		lines.append("Food %d · Wood %d · Gold %d · Idle %d" % [int(workers.get("food", 0)), int(workers.get("wood", 0)), int(workers.get("gold", 0)), int(workers.get("idle", 0))])
		lines.append(str(economy.get("title", "Economy")))
		lines.append(_worker_recovery_hint(economy, facts))
		lines.append(str(_snapshot.get("population_text", "")).get_slice(" · ", 0).get_slice("\n", 0))
		lines.append("Visible berry food %d · %d permanent Farms" % [int(facts.get("berry_food", 0)), int(facts.get("permanent_farms", 0))])
		if bool(_snapshot.get("has_trade", false)):
			lines.append(_trade_summary())
			lines.append(_trade_help())
	else:
		var producers: Array = _snapshot.get("producers", [])
		if _visible_producer_ids().is_empty():
			lines.append("Build a Barracks to recruit Warriors.")
			lines.append(_barracks_button.tooltip_text)
			lines.append("Scouts explore but cannot fight. Use Groups to save selected fighters.")
		else:
			var selected_id: int = _selected_producer_id()
			for producer: Dictionary in producers:
				var building: Node2D = producer.get("building")
				if is_instance_valid(building) and building.get_instance_id() == selected_id:
					lines = _producer_details(producer)
					break
	for index: int in range(_detail_lines.size()):
		_detail_lines[index].text = lines[index] if index < lines.size() else ""
		_detail_lines[index].visible = not _detail_lines[index].text.is_empty()


func _worker_recovery_hint(economy: Dictionary, facts: Dictionary) -> String:
	var population_full: bool = int(facts.get("free_population", 1)) <= 0
	var living_full: bool = int(facts.get("population_room_after_refunds", 1)) <= 0
	var worker_food: int = int(UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, 0).get("food", 50))
	var farm_wood: int = int(BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0).get("wood", 75))
	match str(economy.get("title", "")):
		"Replacement already paid":
			return "Keep the paid Villager's producer safe."
		"Economy cannot restart":
			return "Army can still fight. Pause → Quit to Main Menu to restart."
		"Recover through a paid refund":
			return "Refund paid food; a living population slot must also open." if living_full else "Refund paid units, then train a %d-food Villager." % worker_food
		"Rebuild your workforce":
			if population_full:
				return "A living population slot must open before training." if living_full else "Refund reserved slots, then train a %d-food Villager." % worker_food
			return "Train a %d-food Villager and protect its work area." % worker_food
		"Workers sheltering from danger":
			return "Protect their work area; saved jobs resume when safe."
		"No workers on food":
			return "Assign a worker to food." if int(facts.get("visible_food", 0)) > 0 else "Scout berries or build a %d-wood Farm; assign a worker." % farm_wood
		"Nearby food is running low":
			return "%d food visible nearby. Scout berries or plan a %d-wood Farm." % [int(facts.get("nearby_food", facts.get("worked_food", 0))), farm_wood]
	return "Protect workers; keep food and wood staffed."


func _producer_details(producer: Dictionary) -> PackedStringArray:
	var status: String = str(producer.get("status", ""))
	if status.contains(" · repeat waiting:"):
		status = status.get_slice(" · repeat waiting:", 0) + " · Repeat waiting"
	var lines: PackedStringArray = [status]
	var blockers: PackedStringArray = []
	var named_blockers: PackedStringArray = []
	for unit_type: int in producer.get("trainable", []):
		var cost: Dictionary = UnitData.get_unit_cost(unit_type, 0)
		var costs: PackedStringArray = []
		for resource: String in RESOURCES:
			if int(cost.get(resource, 0)) > 0:
				costs.append("%d%s" % [int(cost[resource]), resource.left(1).to_upper()])
		var role: String = "Gather & build" if unit_type == UnitData.UnitType.VILLAGER else UnitData.get_unit_role_description(unit_type, 0)
		if unit_type == UnitData.UnitType.SCOUT:
			role = UnitData.get_unit_counter_description(unit_type, 0)
		var counter: String = UnitData.get_unit_counter_name(unit_type, 0)
		if not counter.is_empty():
			role += "; beats " + counter
		lines.append("%s · %s · %s" % [UnitData.get_unit_name(unit_type, 0), " ".join(costs), role])
		var blocker: String = str((producer.get("unit_status", {}) as Dictionary).get(unit_type, "ready"))
		if blocker == "population blocked — refund paid slots":
			blocker = "Full · queued units reserve space"
		else:
			blocker = blocker.replace("population blocked — ", "Population: ").replace("; refunds alone cannot help", "").replace("living units must free a slot", "living slot must open")
		if blocker not in blockers:
			blockers.append(blocker)
		named_blockers.append(UnitData.get_unit_name(unit_type, 0) + ": " + blocker)
	var queue: Array = producer.get("queue", [])
	# The producer header already shows the current unit's progress. Its
	# availability checks apply to the next purchase, even while training.
	var availability := "; ".join(blockers if blockers.size() <= 1 else named_blockers)
	lines.append(("Training: " if queue.is_empty() else "Next order: ") + availability)
	var counts: Dictionary = {}
	for unit_name: String in queue:
		counts[unit_name] = int(counts.get(unit_name, 0)) + 1
	var paid: PackedStringArray = []
	for unit_name: String in counts:
		paid.append("%s ×%d" % [unit_name, counts[unit_name]])
	lines.append("Queue: %s" % [", ".join(paid) if not paid.is_empty() else "empty"])
	var building: BuildingBase = producer.get("building") as BuildingBase
	if is_instance_valid(building) and building.building_type == BuildingData.BuildingType.TRADE_POST:
		lines.append(_trade_summary())
		lines.append(_trade_help())
	else:
		lines.append(str(producer.get("rally_status", "")).replace(" · fixed until changed.", ".").replace(" Includes new Villagers.", " New Villagers too."))
	return lines


func _trade_summary() -> String:
	return "Traders %d · %d paused or waiting. Trader icon finds them." % [int(_snapshot.get("traders", 0)), int(_snapshot.get("waiting_traders", 0))]


func _trade_help() -> String:
	return "New traders use a distant reachable Town Center automatically. Gold pays on return. Move or Stop pauses trade; select the trader, then tap your Trade Post to resume."


func apply_layout(safe: Rect2, field_visible: bool, card_area: Rect2, dock_height: float = 72.0, placing: bool = false) -> void:
	for receipt: Label in [_timber_receipt, _scout_receipt]:
		if receipt.visible and (not field_visible or placing or not safe.encloses(receipt.get_global_rect())):
			receipt.hide()
	# Beta 32: while a building is being placed the rail stays where it was,
	# dimmed and inert. A tap there used to land on the map and move (or even
	# place) the preview where Home and Army had just been.
	var paused: bool = placing and not field_visible
	_field_safe_rect = safe
	rail.visible = field_visible or placing
	rail.modulate.a = 0.35 if paused else 1.0
	for button: Node in rail.get_children():
		if button is BaseButton:
			(button as BaseButton).disabled = paused
	var rail_bottom: float = safe.end.y - dock_height - 16.0
	rail.position = Vector2(safe.end.x - RAIL_WIDTH - 8.0, rail_bottom - RAIL_BUTTON_SIZE)
	rail.size = Vector2(RAIL_WIDTH, RAIL_BUTTON_SIZE)
	# H: group chips stand in a column above the rail's right end, clear of the
	# top bar; they step aside while a building is placed.
	_chips_field_visible = field_visible and not placing
	_chips_anchor = Vector2(safe.end.x - GROUP_CHIP_SIZE.x - 8.0, rail.position.y - 8.0)
	_chips_top_limit = safe.position.y + 52.0
	_place_group_chips()
	# H: the idle chip stands above the Economy button, where workers live.
	idle_chip.size = GROUP_CHIP_SIZE
	idle_chip.position = Vector2(rail.position.x + (RAIL_BUTTON_SIZE + RAIL_GAP) * 1.0 + (RAIL_BUTTON_SIZE - GROUP_CHIP_SIZE.x) * 0.5, rail.position.y - 8.0 - GROUP_CHIP_SIZE.y)
	idle_chip.visible = _idle_count > 0 and _chips_field_visible
	# I2: "back to work" lives beside the idle chip (above Base) while anyone
	# could resume a remembered job, so a raid's aftermath has a fixed home.
	work_chip.size = work_chip.custom_minimum_size
	work_chip.position = Vector2(idle_chip.position.x - RAIL_GAP - work_chip.size.x, idle_chip.position.y)
	_show_work_chip()
	# Reserve the tutorial's full row even when it closes. On short screens
	# defer to Work and Idle if the two rows no longer fit together.
	var forage_y := maxf(safe.position.y + 116.0, idle_chip.position.y - _home_farm.size.y - RAIL_GAP)
	_home_farm.position = Vector2(idle_chip.position.x + GROUP_CHIP_SIZE.x - _home_farm.size.x - 4.0, forage_y)
	_show_home_farm()
	# The sheet leaves its launchers reachable for switching and tap-to-collapse.
	var card_left: float = card_area.position.x + 8.0
	var card_right: float = minf(card_area.end.x - 8.0, rail.position.x - 8.0)
	_sheet_width = minf(220.0 if _recruit_empty.visible else (RESEARCH_SHEET_WIDTH if _showing_research() else SHEET_MAX_WIDTH), card_right - card_left)
	_fit_economy_rows(_sheet_width)
	# Give the single Workers receipt line the bottom inset on short screens.
	# The fixed top edge keeps Farm and the job rows in place during a burst.
	var bottom_inset := 4.0 if _farm_button.visible and _feedback.visible else 16.0
	var sheet_slot_height: float = minf(310.0, card_area.size.y - bottom_inset)
	var content_height: float = (_scroll.get_child(0) as Control).get_combined_minimum_size().y
	# The sheet's cloth padding grew from 4 to 8px; its height grows with it.
	var extra_padding: float = maxf(0.0, panel.get_theme_stylebox("panel").get_minimum_size().y - 8.0)
	var card_height: float = minf(sheet_slot_height, content_height + CommandIcons.TARGET_SIZE + 16.0 + extra_padding)
	if (_surface == "economy" or _army_recruit_page) and _details_page:
		card_height = minf(card_height, 240.0)
	if _surface == "army":
		# Fit the current Army page so recruitment leaves more battlefield visible.
		# Two pixels absorb container rounding at fractional interface scales.
		var active_page: Control = _recruit_empty if _recruit_empty.visible else (_details if _details_page else _producer_list) if _army_recruit_page else (_army_notes if _details_page else _army)
		content_height = active_page.get_combined_minimum_size().y
		card_height = minf(card_height, content_height + CommandIcons.TARGET_SIZE + 14.0 + extra_padding)
	_last_panel_minimum = panel.get_combined_minimum_size()
	card_height = maxf(card_height, _last_panel_minimum.y)
	if _showing_research():
		# H (G1): the Research page is taller than a phone's free band; it
		# scrolls inside its slot instead of pushing its last row over the dock.
		card_height = minf(card_height, sheet_slot_height)
	var card_size := Vector2(_sheet_width, card_height)
	var centered: Vector2 = card_area.position + (card_area.size - card_size) * 0.5
	# Anchor all pages just below the resource bar. Page height and hidden labels'
	# unsettled wrapping must not move the tabs or the Info return control.
	# Compact pages still expose more battlefield below their shorter body.
	panel.position = Vector2(clampf(centered.x, card_left, card_right - card_size.x), maxf(safe.position.y, card_area.position.y))
	panel.size = card_size
	panel.visible = field_visible and _surface in ["economy", "army"]


func _on_panel_minimum_changed() -> void:
	if not panel.is_visible_in_tree():
		return
	var minimum: Vector2 = panel.get_combined_minimum_size()
	if minimum.is_equal_approx(_last_panel_minimum):
		return
	_last_panel_minimum = minimum
	# First opening sizes wrapped labels before their real width has settled.
	# Refit after that minimum changes, through the HUD's coalesced deferred
	# layout. Ordinary snapshot text updates with the same minimum do nothing.
	if get_parent().has_method("_queue_mobile_layout_refresh"):
		get_parent().call("_queue_mobile_layout_refresh")


func _fit_economy_rows(sheet_width: float) -> void:
	# Reserve the real scroll bar even before it becomes visible. Reflow widths
	# before sizing the panel, so a stale child minimum cannot enlarge the sheet.
	var panel_padding: float = panel.get_theme_stylebox("panel").get_minimum_size().x
	var scroll_width: float = 0.0
	var content_width: float = sheet_width - panel_padding - scroll_width
	var chip_width: float = clampf(floorf((content_width - CommandIcons.GAP * 3.0) / 4.0), JOB_CHIP_MIN_WIDTH, JOB_CHIP_WIDTH)
	for button: Button in _source_buttons.values():
		button.custom_minimum_size.x = chip_width
	for button: Button in _destination_buttons.values():
		button.custom_minimum_size.x = chip_width
	_idle_button.custom_minimum_size.x = chip_width
	# Build, House, Camp and Tech share the same four columns.
	for button: Button in [_build_menu_button, _build_house_button, _build_camp_button, _research_button]:
		button.custom_minimum_size.x = chip_width
	for row: Dictionary in _producer_rows.values():
		var producer: PanelContainer = row.card
		var inner_padding: float = producer.get_theme_stylebox("panel").get_minimum_size().x
		var action_width: float = minf(120.0, floorf((content_width - inner_padding - CommandIcons.GAP) / 2.0))
		for button: Button in [row.undo, row.clear]:
			button.custom_minimum_size.x = maxf(CommandIcons.TARGET_SIZE, action_width)


func _build_group_chips() -> void:
	group_chips = VBoxContainer.new()
	group_chips.name = "GroupChips"
	group_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group_chips.add_theme_constant_override("separation", 4)
	group_chips.visible = false
	add_child(group_chips)
	for index: int in range(1, GROUP_CHIP_COUNT + 1):
		var chip := _button("", "GroupChip%d" % index, GROUP_CHIP_SIZE.x)
		chip.custom_minimum_size = GROUP_CHIP_SIZE
		chip.add_theme_font_size_override("font_size", 15)
		chip.expand_icon = true
		chip.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		chip.add_theme_constant_override("icon_max_width", 22)
		chip.button_down.connect(_on_group_chip_down.bind(index))
		chip.button_up.connect(func() -> void: _group_chip_held = -1)
		chip.pressed.connect(_on_group_chip_pressed.bind(index))
		var number := Label.new()
		number.name = "GroupNumber"
		number.text = str(index)
		number.mouse_filter = Control.MOUSE_FILTER_IGNORE
		number.add_theme_font_size_override("font_size", 10)
		number.add_theme_color_override("font_color", KingdomTheme.MUTED)
		number.position = Vector2(4, 1)
		chip.add_child(number)
		group_chips.add_child(chip)
		_group_chip_buttons.append(chip)
	idle_chip = _button("", "IdleChip", GROUP_CHIP_SIZE.x)
	idle_chip.custom_minimum_size = GROUP_CHIP_SIZE
	idle_chip.icon = CommandIcons.get_icon("idle")
	idle_chip.expand_icon = true
	idle_chip.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	idle_chip.add_theme_constant_override("icon_max_width", 20)
	idle_chip.add_theme_font_size_override("font_size", 15)
	KingdomTheme.apply_primary(idle_chip)
	idle_chip.visible = false
	idle_chip.pressed.connect(func() -> void: idle_requested.emit())
	add_child(idle_chip)
	work_chip = _button("", "BackToWorkChip", GROUP_CHIP_SIZE.x + 12.0)
	work_chip.custom_minimum_size = Vector2(GROUP_CHIP_SIZE.x + 12.0, GROUP_CHIP_SIZE.y)
	KingdomTheme.apply_primary(work_chip)
	# Keep the hit rectangle fixed as the count or caption changes.
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		# Before tree entry a disabled lookup can freeze the engine's
		# translucent fallback over the battlefield. Use opaque cloth.
		var style := work_chip.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if state == "disabled":
			style = KingdomTheme.button_style("secondary", "disabled")
			style.border_color = KingdomTheme.TEAL
		style.content_margin_left = 3
		style.content_margin_right = 3
		work_chip.add_theme_stylebox_override(state, style)
	work_chip.add_theme_color_override("font_disabled_color", KingdomTheme.PARCHMENT)
	work_chip.visible = false
	work_chip.gui_input.connect(_on_shelter_contact)
	work_chip.visibility_changed.connect(func() -> void: _shelter_contact = NO_SHELTER_CONTACT)
	work_chip.pressed.connect(func() -> void:
		if _work_count > 0:
			back_to_work_requested.emit())
	_work_exit = Timer.new()
	_work_exit.one_shot = true
	_work_exit.ignore_time_scale = true
	_work_exit.timeout.connect(_show_work_chip)
	add_child(_work_exit)
	add_child(work_chip)
	_group_chip_timer = Timer.new()
	_group_chip_timer.one_shot = true
	_group_chip_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_group_chip_timer.timeout.connect(_on_group_chip_hold)
	add_child(_group_chip_timer)


func _build_home_farm() -> void:
	_home_farm = _button("", "HomeFarm", 124)
	KingdomTheme.apply_primary(_home_farm)
	_home_farm.custom_minimum_size = Vector2(124, 48)
	_home_farm.size = _home_farm.custom_minimum_size
	_home_farm.icon = CommandIcons.get_icon("farm")
	_home_farm.expand_icon = true
	_home_farm.add_theme_constant_override("icon_max_width", 22)
	_home_farm.add_theme_constant_override("h_separation", 2)
	_home_farm.add_theme_color_override("font_disabled_color", KingdomTheme.PARCHMENT)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var style := KingdomTheme.button_style("primary", state)
		style.set_content_margin_all(4)
		_home_farm.add_theme_stylebox_override(state, style)
		_home_farm.add_theme_color_override("icon_" + state + "_color", KingdomTheme.PARCHMENT if state == "disabled" else KingdomTheme.INK)
	_home_farm.hide()
	add_child(_home_farm)
	_home_farm.pressed.connect(func() -> void:
		if _home_farm.is_visible_in_tree() and not _home_farm.disabled:
			home_farm_requested.emit(int(_snapshot.get("home_farm_price", 0))))
	var hold := HUDHoldControl.attach_to(_home_farm, self, Callable(), func() -> Array:
		return [_home_farm.get_global_rect(), _home_farm.disabled, _snapshot.get("home_farm_price", 0), NetworkSession.is_client()])
	hold.hold_enabled = false
	hold.ownership_started.connect(func(_contact: int) -> void: world_gesture_cancel_requested.emit())
	_home_farm.visibility_changed.connect(func() -> void:
		if not _home_farm.is_visible_in_tree():
			hold.cancel_gesture("home_farm_hidden"))
	_home_farm_exit = Timer.new()
	_home_farm_exit.one_shot = true
	_home_farm_exit.ignore_time_scale = true
	_home_farm_exit.timeout.connect(func() -> void:
		_home_farm_count = 0
		_show_home_farm())
	add_child(_home_farm_exit)


func home_farm_built() -> void:
	_home_farm_count += 1
	_home_farm_exit.start(1.5)


func _show_home_farm() -> void:
	var price := int(_snapshot.get("home_farm_price", 0))
	if not _chips_field_visible or _surface not in ["", "none"] or (price <= 0 and _home_farm_exit.is_stopped()):
		_home_farm.hide()
		return
	var bounds := _home_farm.get_global_rect()
	if bounds.position.y < _chips_top_limit:
		_home_farm.hide()
		return
	var hud := get_parent()
	if hud.has_method("get_world_occlusion_rects"):
		for other: Rect2 in hud.call("get_world_occlusion_rects"):
			if other != bounds and other.intersects(bounds):
				_home_farm.hide()
				return
	_home_farm.disabled = price <= 0
	if price > 0:
		var headline := "Forage low" if _home_farm_count == 0 else "+%d building" % _home_farm_count
		_home_farm.text = "%s\nHome Farm %dW" % [headline, price]
		_home_farm.accessibility_name = "Forage low. Send a local forager to build a Farm at home for %d wood." % price
	else:
		_home_farm.text = "Farm ×%d\nBuilding" % _home_farm_count if _home_farm_count > 0 else "Home Farm\nUnavailable"
		_home_farm.accessibility_name = _home_farm.text.replace("\n", " ")
	_home_farm.show()


func _place_group_chips() -> void:
	if group_chips == null:
		return
	var shown: int = 0
	for chip: Button in _group_chip_buttons:
		shown += int(chip.visible)
	var chips_height: float = GROUP_CHIP_SIZE.y * shown + 4.0 * maxi(0, shown - 1)
	group_chips.size = Vector2(GROUP_CHIP_SIZE.x, chips_height)
	group_chips.position = Vector2(_chips_anchor.x, _chips_anchor.y - chips_height)
	_chips_fit = group_chips.position.y >= _chips_top_limit
	group_chips.visible = _group_chips_wanted and shown > 0 and _chips_field_visible and _chips_fit


func _on_group_chip_down(index: int) -> void:
	_group_chip_held = index
	_group_chip_consumed = false
	_group_chip_timer.start(GROUP_CHIP_HOLD_MSEC / 1000.0)


func _on_group_chip_hold() -> void:
	if _group_chip_held < 1:
		return
	_group_chip_consumed = true
	var index: int = _group_chip_held
	if int(_snapshot.get("selection_count", 0)) <= 0:
		_chip_notice("Select units, then hold %d to save them" % index)
		return
	save_group_requested.emit(index)


func _on_group_chip_pressed(index: int) -> void:
	_group_chip_timer.stop()
	if _group_chip_consumed:
		_group_chip_consumed = false
		return
	var count: int = int((_snapshot.get("groups", {}) as Dictionary).get(index, 0))
	if count <= 0:
		_chip_notice("Group %d is empty · hold it to save the selection" % index)
		return
	recall_group_requested.emit(index)


func _chip_notice(text: String) -> void:
	var hud: Node = get_parent()
	if hud != null and hud.has_method("show_notification"):
		hud.call("show_notification", text, KingdomTheme.PARCHMENT, 2.5)


func _refresh_group_chips() -> void:
	var counts: Dictionary = _snapshot.get("groups", {})
	var icons: Dictionary = _snapshot.get("group_icons", {})
	var any_group: bool = false
	for index: int in range(1, GROUP_CHIP_COUNT + 1):
		var chip: Button = _group_chip_buttons[index - 1]
		var count: int = int(counts.get(index, 0))
		any_group = any_group or count > 0
		chip.text = str(count) if count > 0 else "+"
		var icon_path: String = str(icons.get(index, ""))
		chip.icon = load(icon_path) as Texture2D if count > 0 and not icon_path.is_empty() and ResourceLoader.exists(icon_path) else null
		# Empty slots are clutter: only saved groups stand above the rail.
		# Saving stays in the Army sheet's Groups tab (and Ctrl+1-3).
		chip.visible = count > 0
		chip.tooltip_text = "Group %d · %s. Tap: select (twice: camera). Hold: save the selection." % [index, "%d units" % count if count > 0 else "empty"]
		chip.accessibility_name = chip.tooltip_text
	_group_chips_wanted = any_group
	_place_group_chips()
	_idle_count = int((_snapshot.get("workers", {}) as Dictionary).get("idle", 0))
	idle_chip.text = str(_idle_count) if _idle_count < 100 else "99+"
	idle_chip.tooltip_text = "%d idle worker%s · tap: the next one · tap again: all of them" % [_idle_count, "" if _idle_count == 1 else "s"]
	idle_chip.accessibility_name = idle_chip.tooltip_text
	idle_chip.visible = _idle_count > 0 and _chips_field_visible


## The gold action counts only villagers who can be sent right now.
func set_back_to_work_count(count: int) -> void:
	if count == _work_count:
		return
	_work_count = maxi(0, count)
	_refresh_work_chip()


func _refresh_work_chip() -> void:
	_shelter_contact = NO_SHELTER_CONTACT
	work_chip.disabled = _work_count == 0
	if _work_count > 0:
		_work_exit.stop()
		work_chip.text = "Work %d" % _work_count if _work_count < 100 else "Work 99+"
		work_chip.tooltip_text = "Back to work: send %d villager%s back to their last jobs" % [_work_count, "" if _work_count == 1 else "s"]
	elif _recovering_count > 0:
		_work_exit.stop()
		work_chip.text = "%d hiding" % _recovering_count if _recovering_count < 100 else "99+ hiding"
		work_chip.tooltip_text = "%d hiding. %s" % [_recovering_count, SHELTER_HELP]
	elif work_chip.is_visible_in_tree():
		# A tap already aimed at Work must not move a selected army into fog.
		# Use real seconds so double speed still allows a follow-up tap.
		work_chip.text = "Work —"
		work_chip.tooltip_text = "No villagers can be sent back right now."
		_work_exit.start(0.85)
	work_chip.accessibility_name = work_chip.tooltip_text
	_show_work_chip()


## A disabled chip can explain shelter, never issue an order. Only a tap
## that starts and ends on that status gets a reply in the existing lane.
func _on_shelter_contact(event: InputEvent) -> void:
	if not work_chip.disabled or _recovering_count <= 0 or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		if not Rect2(Vector2.ZERO, work_chip.size).has_point(event.position):
			_shelter_contact = NO_SHELTER_CONTACT
		return
	if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return
	var contact: int = event.index if event is InputEventScreenTouch else -1
	if event.pressed and not event.canceled:
		_shelter_contact = contact if _shelter_contact == NO_SHELTER_CONTACT else NO_SHELTER_CONTACT
		return
	if _shelter_contact != contact:
		return
	_shelter_contact = NO_SHELTER_CONTACT
	if event.canceled or not Rect2(Vector2.ZERO, work_chip.size).has_point(event.position):
		return
	if panel.visible:
		# The Workers sheet hides field messages. Preserve active receipts.
		if _farm_button.is_visible_in_tree() and _feedback_until_msec <= Time.get_ticks_msec():
			show_feedback("Inside or fleeing danger. Use All clear or gold Work.")
			_refresh_pages()
		return
	var hud := get_parent()
	if hud != null and hud.has_method("show_notification"):
		hud.call("show_notification", SHELTER_HELP, KingdomTheme.PARCHMENT, 5.0, Callable(), ToastLane.Priority.NORMAL)


func _show_work_chip() -> void:
	work_chip.visible = _chips_field_visible and (_work_count > 0 or _recovering_count > 0 or not _work_exit.is_stopped())
	if _home_farm != null and _home_farm.visible and work_chip.visible and work_chip.get_rect().intersects(_home_farm.get_rect()):
		_home_farm.hide()


func get_back_to_work_count() -> int:
	return _work_count


func get_visible_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	for receipt: Label in [_timber_receipt, _scout_receipt]:
		if receipt.is_visible_in_tree():
			bounds.append(receipt.get_global_rect())
	if rail.is_visible_in_tree():
		bounds.append(rail.get_global_rect())
	if group_chips != null and group_chips.is_visible_in_tree():
		bounds.append(group_chips.get_global_rect())
	if idle_chip != null and idle_chip.is_visible_in_tree():
		bounds.append(idle_chip.get_global_rect())
	if work_chip != null and work_chip.is_visible_in_tree():
		bounds.append(work_chip.get_global_rect())
	if _home_farm != null and _home_farm.is_visible_in_tree():
		bounds.append(_home_farm.get_global_rect())
	if _field_recruit != null and _field_recruit.is_visible_in_tree():
		bounds.append(_field_recruit.get_global_rect())
		bounds.append(_field_rally.get_global_rect())
		bounds.append_array(_levy_hold.get_visible_bounds())
		for hold: HUDHoldControl in _field_train_holds.values():
			if hold.is_gesture_active():
				bounds.append_array(hold.get_visible_bounds())
		if _field_advice.visible:
			bounds.append(_field_advice.get_global_rect())
		if _field_build.visible:
			bounds.append(_field_build.get_global_rect())
	if panel.is_visible_in_tree():
		bounds.append(panel.get_global_rect())
		if _timber_button.is_visible_in_tree():
			bounds.append(_timber_button.get_global_rect())
	return bounds


func _on_gui_contact(event: InputEvent) -> void:
	if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed):
		world_gesture_cancel_requested.emit()


func set_attention(action: String, pulse: float) -> void:
	var economy_color: Color = KingdomTheme.AMBER if (bool(_snapshot.get("food_attention_ready", false)) or bool(_snapshot.get("food_low_attention_ready", false))) and _surface != "economy" else Color.WHITE
	_economy_button.modulate = Color(1.0, pulse, 0.62) if action == "idle_button" else economy_color
	_army_button.modulate = Color(1.0, pulse, 0.62) if action == "military_button" else Color.WHITE


static func _short_blocker(blocker: String) -> String:
	## Beta 31: the tile itself says why a recruit cannot be queued.
	if blocker == "ready" or blocker.is_empty():
		return ""
	if blocker.begins_with("population"):
		var cap: int = int(GameManager.players.get(0, {}).get("population_cap", 0))
		return "Need House" if blocker.contains("build a House") or cap < GameManager.get_player_population_limit(0) else "Pop full"
	if blocker.begins_with("queue full"):
		return "Queue full"
	if blocker == "under construction":
		return "Building…"
	if blocker.begins_with("need "):
		var first: String = blocker.trim_prefix("need ").get_slice(",", 0).strip_edges()
		var amount: String = first.get_slice(" ", 0)
		var resource: String = first.get_slice(" ", 1)
		return "Need %s%s" % [amount, resource.left(1).to_upper()]
	return blocker.capitalize()


func _next_army_page_is_recruit() -> bool:
	return _army_recruit_page if _army_page_initialized else int(_snapshot.get("fighters", 0)) == 0


func _refresh_army_launcher() -> void:
	var fighters := int(_snapshot.get("fighters", 0))
	var hint := "Tap to select all fighters. Tap twice or hold for recruiting and groups." if fighters > 0 else "Tap to open recruiting and groups."
	if _army_cue.visible:
		var page := "Recruit" if _next_army_page_is_recruit() else "Groups"
		var repeat := _army_selected_msec >= 0
		_army_cue.text = page if repeat else "Hold…"
		var background := KingdomTheme.GOLD if repeat else KingdomTheme.MUTED
		if _army_cue_style.bg_color != background:
			_army_cue_style.bg_color = background
		hint = "Tap again for %s." % page if repeat else "Tap to select all fighters. Hold for %s." % page
	var description := "Army: %d fighters. %s Scouts keep their own orders." % [fighters, hint]
	if _army_button.accessibility_name == description:
		return
	_army_button.accessibility_name = description
	_army_button.tooltip_text = description
	# Leave the native badge in its corner. The caption occupies the bottom
	# of this same target, with the shield in the free space beside the count.
	_army_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if _army_cue.visible else HORIZONTAL_ALIGNMENT_CENTER
	_army_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if _army_cue.visible else VERTICAL_ALIGNMENT_CENTER
	var width := 17 if _army_cue.visible else CommandIcons.GLYPH_SIZE
	if _army_button.get_theme_constant("icon_max_width") != width:
		_army_button.add_theme_constant_override("icon_max_width", width)
	CommandIcons.set_badge(_army_button, str(fighters) if fighters > 0 else "")


func refresh_army_cue() -> void:
	if not _army_cue.visible:
		return
	var roster: Dictionary = army_roster.call()
	_snapshot["fighters"] = roster.fighters
	if roster.missing or roster.fighters == 0:
		_clear_rail_repeat()
	else:
		_refresh_army_launcher()


func _army_repeat_active(now: int) -> bool:
	return _army_selected_msec >= 0 and now - _army_selected_msec <= ARMY_REPEAT_MSEC


func _process(_delta: float) -> void:
	# Use precisely the release handler's wall clock, including at 2× speed.
	# The quieter hold reminder lasts only until the next action.
	if not _army_repeat_active(Time.get_ticks_msec()):
		set_process(false)
		_army_selected_msec = -1
		_refresh_army_launcher()


func _on_army_rail_down() -> void:
	_army_hold_consumed = false
	_army_held = true
	if _army_hold_timer == null:
		_army_hold_timer = Timer.new()
		_army_hold_timer.one_shot = true
		_army_hold_timer.ignore_time_scale = true
		_army_hold_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		_army_hold_timer.timeout.connect(func() -> void:
			# Still held: open the panel instead of selecting.
			if _army_held and _surface != "army" and _army_button.is_visible_in_tree() and not _army_button.disabled:
				_army_hold_consumed = true
				surface_requested.emit("army"))
		add_child(_army_hold_timer)
	_army_hold_timer.start(ARMY_HOLD_MSEC / 1000.0)


func _on_army_rail_pressed() -> void:
	if _army_hold_timer != null:
		_army_hold_timer.stop()
	if _army_hold_consumed:
		_army_hold_consumed = false
		_army_button.set_pressed_no_signal(_surface == "army")
		return
	if _surface == "army":
		surface_requested.emit("")
		return
	var now := Time.get_ticks_msec()
	if not army_roster.is_valid():
		surface_requested.emit("army")
		return
	var roster: Dictionary = army_roster.call()
	_snapshot["fighters"] = roster.fighters
	if roster.fighters > 0 and (not _army_repeat_active(now) or roster.missing):
		_army_button.set_pressed_no_signal(false)
		army_requested.emit()
		# Selection closes any previous sheet synchronously. Arm only after it.
		_army_selected_msec = now
		_army_cue.show()
		_refresh_army_launcher()
		set_process(true)
		set_process_input(true)
		return
	_refresh_army_launcher()
	surface_requested.emit("army")

