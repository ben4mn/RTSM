extends CanvasLayer
## Main HUD overlay. Shows resources, selection info, minimap, and build toggle.
##
## Connects to GameManager and ResourceManager autoloads for live data.

signal build_menu_toggled(is_open: bool)
## Hold Build, slide to a building, release: placement starts without the menu.
signal quick_build_requested(building_type: int)
signal age_up_requested()
signal idle_villager_pressed()
signal train_unit_requested(building: Node2D, unit_type: int)
signal building_rally_requested(building: Node2D)
signal save_and_exit_requested()
signal minimap_clicked(world_pos: Vector2)
signal sacred_site_pressed()
signal sacred_march_requested()
signal sacred_lesson_changed()
signal cancel_queue_requested(building: Node2D, index: int)
signal select_all_military_pressed()
signal find_army_pressed()
signal town_center_pressed()
signal unit_move_requested()
signal unit_fall_back_requested(home_id: int)
signal select_half_requested(revision: int)
signal select_wounded_requested(revision: int, wounded_ids: PackedInt64Array)
signal unit_attack_move_requested()
signal unit_patrol_requested()
signal unit_stop_requested()
signal worker_order_undo_requested(record_id: int)
signal unit_stance_requested()
signal deselect_requested()
## A type chip of a mixed own selection was tapped: keep only that unit type.
signal selection_type_requested(unit_type: int)
signal center_selection_requested()
## Any building context-action card was tapped (BuildingBase.get_context_actions).
signal building_action_requested(building: Node2D, action_id: String)
## Legacy mirror of building_action_requested for "research:<id>" actions.
signal research_requested(building: Node2D, research_id: String)
signal placement_cancel_requested()
signal placement_confirm_requested()
signal placement_find_space_requested()
signal placement_repeat_requested(building_type: int, anchor: Node2D)
signal pause_requested()
signal resume_requested()
signal quit_to_menu_requested()
signal guidance_dismissed()
signal match_learning_requested()
signal problem_report_requested()
signal world_context_close_requested()
signal secondary_surface_changed(surface: String)
signal world_gesture_cancel_requested()

const RESOURCE_COLORS: Dictionary = {
	"food": Color("bd8067"),
	"wood": Color("88a58b"),
	"gold": Color("c4af77"),
}

## One short, one-time line on the first unit selection; the other gestures
## (attack pull, box drag) are discoverable and live in the Field Guide.
const MOVEMENT_CONTROLS_HINT: String = "Tap: move · Hold: waypoint"
const GAME_SPEEDS: Array[float] = [0.5, 1.0, 2.0, 3.0]
const SPEED_LABELS: Array[String] = ["0.5x", "1x", "2x", "3x"]
const MOBILE_ACTION_BUTTON_HEIGHT := 48.0
const MOBILE_ACTION_MIN_BUTTON_WIDTH := 104.0
const MOBILE_ACTION_MAX_BUTTON_WIDTH := 116.0
const MOBILE_ACTION_GAP := 6.0
const PLACEMENT_BUTTON_WIDTHS: Array[float] = [112.0, 100.0, 56.0]
const PAUSE_MENU_WIDTH := 248.0
const PAUSE_PILL_SIZE := Vector2(92, 48)
const MOBILE_ACTION_MARGIN := 8.0
const MOBILE_ACTION_INNER_PADDING := 4.0
const MOBILE_ACTION_VERTICAL_PADDING := 0.0
const MOBILE_MINIMAP_MIN_SIZE := 100.0
const MOBILE_MINIMAP_MAX_SIZE := 120.0
const MOBILE_MINIMAP_SHORT_SIDE_RATIO := 0.27
const MOBILE_TOP_BAR_COMPACT_SHORT_SIDE := 520.0
const MOBILE_TOP_BAR_COMPACT_WIDTH := 780.0
const MOBILE_SELECTION_COMMAND_WIDTH := 520.0
## Beta 29: 60 (was 68), the same as the unit dock. Production tiles are 54
## tall and upgrade tiles 56 so both keep a little cloth around them.
const MOBILE_SELECTION_HEIGHT := 60.0
const MOBILE_UNIT_SELECTION_HEIGHT := 60.0
const MOBILE_DOCK_CAPTION_HEIGHT := 24.0
const MOBILE_TOP_RAIL_HEIGHT := 48.0
const MOBILE_UNIT_COMMAND_WIDTH := 48.0
const MOBILE_GUIDANCE_WIDTH := 360.0
const LESSON_GUIDANCE_WIDTH := 444.0
const MOBILE_GUIDANCE_HEIGHT := 54.0
const PHONE_LAYOUT_KEYS: PackedStringArray = ["844x390", "932x430"]

enum UIModalState {
	NONE,
	BUILD_MENU,
	PAUSE_MENU,
	AGE_UP,
}

enum SecondarySurface { NONE, MORE, QUEUE, INFO, HELP, WORLD_CONTEXT, ECONOMY, ARMY, RECRUIT }
var _strategy_overview: StrategyOverview = null
const HUD_HOLD_SCRIPT := preload("res://scripts/ui/hud_hold_control.gd")
const DISMISS_SHIELD_SCRIPT := preload("res://scripts/ui/modal_dismiss_shield.gd")

var _secondary_surface: SecondarySurface = SecondarySurface.NONE
var _selection_context_revision: int = 0
var _world_context_rect := Rect2()
var _hold_components: Array[Node] = []
var _active_hold_component: Node = null
var _hold_hints_shown: Dictionary = {}
var _hold_chooser_active: bool = false
const ACTION_TILE := preload("res://scripts/ui/compact_action_tile.gd")
const DOUBLE_TAP := preload("res://scripts/ui/double_tap_gesture.gd")
var _dock_collapsed: bool = false
## Width the removed dock chevron (48px + the row's 8px gap) used to take.
const DOCK_CHEVRON_ALLOWANCE := 56.0
var _dock_gesture: RefCounted = null
var _building_rally_button: Button
var _rally_armed: bool = false
var _selection_portrait: Texture2D
var _selection_badge: String = ""  # Group count or unfinished construction.
var _save_status: Dictionary = {}
var _save_status_label: Label
var _save_exit_button: Button
var _selection_info_button: Button = null
const ATTACK_DRAG := preload("res://scripts/ui/portrait_attack_drag.gd")
var _portrait_drag: ATTACK_DRAG
const PORTRAIT_DOUBLE_TAP_MSEC: int = 400
var _portrait_last_tap_msec: int = 0
var _selection_name_header: HBoxContainer = null
var _selection_meter_label: Label = null
var _selection_meter_information: String = ""
var _info_panel: PanelContainer = null
var _info_title: Label = null
var _info_body: Label = null
var _info_actions: HBoxContainer = null
var _info_from_build_menu: bool = false
var _secondary_dismissal_shield: Control = null

@onready var food_label: Label = %FoodLabel
@onready var wood_label: Label = %WoodLabel
@onready var gold_label: Label = %GoldLabel
@onready var pop_label: Label = %PopLabel
@onready var age_label: Label = %AgeLabel
@onready var game_time_label: Label = %GameTimeLabel
@onready var top_bar_hbox: HBoxContainer = $Root/TopBar/TopBarMargin/HBox
@onready var top_bar: PanelContainer = $Root/TopBar
@onready var minimap_bg: ColorRect = $Root/MinimapBG

@onready var selection_panel: PanelContainer = %SelectionPanel
@onready var selection_name: Label = %SelectionName
@onready var selection_hp_bar: ProgressBar = %SelectionHPBar
@onready var selection_details: Label = %SelectionDetails
@onready var selection_info_column: VBoxContainer = $Root/SelectionPanel/SelectionMargin/VBox/InfoColumn
@onready var queue_container: HBoxContainer = %QueueContainer
@onready var selection_separator: VSeparator = $Root/SelectionPanel/SelectionMargin/VBox/SelectionSeparator
@onready var command_scroll: ScrollContainer = $Root/SelectionPanel/SelectionMargin/VBox/CommandScroll

@onready var build_menu_button: Button = %BuildMenuButton
@onready var age_up_button: Button = %AgeUpButton

@onready var minimap_rect: TextureRect = %MinimapRect

var _build_menu_open: bool = false
var _ui_modal_state: UIModalState = UIModalState.NONE
var _minimap_image: Image = null
var _minimap_texture: ImageTexture = null
var _minimap_timer: float = 0.0
const MINIMAP_UPDATE_INTERVAL: float = 1.0

# Pause / speed controls
var _pause_button: Button = null
var _speed_button: Button = null
var _area_selection_armed: bool = false
var _movement_controls_hint_shown: bool = false
var _selection_kind: String = "none"
var _selection_is_worker: bool = false
var _selection_is_scout: bool = false
var _camera_zoom_current: float = 1.0
var _camera_zoom_min: float = 0.5
var _camera_zoom_max: float = 2.5
var _match_population_label: Label = null
var _match_population_limit: int = SkirmishData.DEFAULT_POPULATION_LIMIT
var _mobile_notification_limit: int = MAX_NOTIFICATIONS
var _game_speed_index: int = 1  # 0=0.5x, 1=1x, 2=2x

# Idle villager button
var _idle_villager_button: Button = null
var _villager_task_hbox: HBoxContainer = null

# Mobile action strip
var _mobile_action_panel: PanelContainer = null
var _mobile_action_strip: GridContainer = null
var _placement_cancel_button: Button = null
var _placement_confirm_button: Button = null
var _placement_find_space_button: Button = null
var _placement_assisted_preview: bool = false
var _placement_ghost_card: PlacementGhostCard = null
var _placement_status_panel: PanelContainer = null
var _placement_status_label: Label = null
var _placement_preview_valid: bool = false
var _placement_building_name: String = ""
var _placement_uses_touch: bool = false
var _placement_preview_reason: String = ""
var _mobile_compact_labels: bool = false
var _last_idle_villager_count: int = 0
var _last_military_count: int = 0
var _top_bar_compact: bool = false
var _resource_labels_abbreviated: bool = false
var _top_bar_safe_width: float = 844.0
var _narrow_resource_grid: GridContainer = null
var _resource_grid_compact: bool = false
var _selection_full_name: String = ""
var _selection_action_text: String = ""
var _selection_marching_fighters: int = 0
var _selection_selected_fighters: int = 0
var _selection_cargo_text: String = ""
var _selection_role_text: String = ""
var _selection_unit_information: String = ""
var _selection_roster: Array[int] = []
var _selection_role_counts: Dictionary = {}

# Train buttons
var _train_buttons_container: HBoxContainer = null
var _selected_building_ref: Node2D = null
var _next_bell_tap_msec: Dictionary[int, int] = {}
var _auto_queue_button: Button = null
var _train_relayout_pending: bool = false
var _train_tap_streak: int = 0
var _train_tap_msec: int = -10000
var _train_hold_hint_shown: bool = false
var _production_width_correction: float = 0.0
var _queue_page_spacer: Control = null
var _queue_navigation_button: Button = null
var _queue_view_requested: bool = false
var _queue_navigation_intent: int = -1  # -1: no native press; -2: canceled native press.
var _queue_view_offset: int = 0
var _queue_navigation_revision: int = 0

# Notification feed
var _notification_container: ToastLane = null
const COUNTER_WAIT_MSEC := 5000
var _counter_loss_peak: int = -1
var _counter_roles_seen: Array[int] = []
var _counter_offer: Dictionary = {}
var _worker_undo_button: Button = null
var _compact_undo := false
var _worker_undo_id: int = 0
var _worker_undo_count: int = 0
var _worker_undo_until: int = 0
var _battlefield_alerts_active: bool = false
const MAX_NOTIFICATIONS: int = 3
const NOTIFICATION_DURATION: float = 3.5
const MOBILE_NOTIFICATION_MAX_WIDTH := 224.0

# Military buttons
var _select_military_button: Button = null
var _find_army_button: Button = null
var _town_center_button: Button = null

# The everyday commands stay in the selection shelf. More opens advanced
# orders above it without turning every selection into a command dashboard.
var _unit_command_container: HBoxContainer = null
var _unit_move_button: Button = null
var _unit_attack_move_button: Button = null
var _unit_patrol_button: Button = null
var _unit_stop_button: Button = null
var _unit_stance_button: Button = null
var _unit_clear_button: Button = null
var _unit_more_button: Button = null
var _more_hold: HUDHoldControl
var _select_half_button: Button
var _select_wounded_button: Button
var _wounded_ids := PackedInt64Array()
var _wounded_selection_confirmed := false
var _wounded_retry := false
var _retreat_review_until := 0
var _unit_fall_back_button: Button
var _fall_back_hold: HUDHoldControl
var _fall_back_home_id: int = 0
var _fighter_receipt_until: int = 0
var _more_context_revision: int = 0
var _more_reserves_build_space: bool = false
var _unit_recruit_button: Button = null
var _advanced_command_panel: PanelContainer = null
var _advanced_command_container: HBoxContainer = null
var _scout_orders_hint: Label
var _advanced_commands_open: bool = false
var _unit_commands_authorized: bool = false
var _unit_commands_have_military: bool = false
var _unit_command_mode: String = "smart"

# Idle villager flash tween
var _idle_flash_tween: Tween = null

# Research buttons
var _research_container: HBoxContainer = null

# Hotkey reference panel
var _hotkey_panel: PanelContainer = null

# Sacred site timer label
var _sacred_site_label: Label = null
var _sacred_site_panel: PanelContainer = null
var _sacred_site_button: Button = null
var _sacred_site_status: Dictionary = {}
const SacredMarch := preload("res://scripts/ui/sacred_march.gd")
var _sacred_march: SacredMarch
var _sacred_army_count := 0
var _sacred_claim_falling: bool = false
var _sacred_notice_format := ""

# Score label
var _score_label: Label = null

# Pause menu overlay
var _pause_overlay: ColorRect = null
var _resource_node_legend: HBoxContainer = null
var _progression_hint_panel: PanelContainer = null
var _progression_hint_label: Label = null
var _guidance_dismiss_button: Button = null
var _minimap_hint_label: Label = null
var _minimap_touch_index: int = -1
var _resource_chips: Dictionary = {}
var _resource_values: Dictionary = {"food": 0, "wood": 0, "gold": 0}
var _population_current: int = 0
var _population_cap: int = 5
var _last_queue_items: Array = []
var _queue_counts_by_unit: Dictionary = {}
var _primary_action_focus: String = ""
var _primary_action_unit_type: int = -1
var _primary_action_building_type: int = -1
var _early_game_ui_active: bool = false
var _guided_military_shortcuts_visible: bool = false
var _match_learning_active: bool = false
var _match_learning_button: Button = null
var _pending_military_shortcut: bool = false
var _focus_pulse_time: float = 0.0
var _next_touch_diagnostics_refresh_msec: int = 0
var _safe_area_diagnostics: Dictionary = {}
var _mobile_layout_refresh_queued: bool = false
var _placement_mode_active: bool = false
var _selection_context_active: bool = false
var _minimap_frame: Panel = null
var _command_dock: Panel = null
var _worker_idle_button: Button = null
var _world_safe_rect := Rect2()

# MCP-readable diagnostics for phone layout checks.
@export var mobile_layout_diagnostics: Dictionary = {}
@export var mobile_layout_profiles: Dictionary = {}
@export var touch_target_diagnostics: Dictionary = {}
@export var train_action_diagnostics: Dictionary = {}


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	selection_panel.visible = false

	build_menu_button.pressed.connect(_on_build_menu_pressed)
	build_menu_button.tooltip_text = "Toggle Build Menu [B]"
	age_up_button.pressed.connect(_on_age_up_pressed)
	age_up_button.visible = true
	age_up_button.tooltip_text = "Advance to next age"
	_style_age_chip()

	# Apply custom theme
	_apply_game_theme()
	_create_resource_node_legend()

	# Create new UI elements
	_create_game_control_buttons()
	_create_match_population_label()
	_ensure_mobile_action_strip()
	_create_command_dock()
	_create_idle_villager_button()
	_create_military_buttons()
	_create_unit_command_buttons()
	_create_notification_feed()
	_create_secondary_surface_controls()
	_create_compact_dock_controls()
	_create_sacred_site_label()
	_create_score_label()
	_create_progression_hint()
	_create_minimap_hint()
	_configure_mobile_visuals()
	_create_resource_chips()
	_refresh_command_icons()

	# Connect to autoloads if available
	if Engine.has_singleton("GameManager") or has_node("/root/GameManager"):
		var gm: Node = _get_game_manager()
		if gm:
			gm.age_advanced.connect(_on_age_advanced)
			gm.game_state_changed.connect(_on_game_state_changed)

	if has_node("/root/ResourceManager"):
		var rm: Node = _get_resource_manager()
		if rm and rm.has_signal("resources_changed"):
			rm.resources_changed.connect(_on_resources_changed)

	# Connect minimap click
	minimap_rect.gui_input.connect(_on_minimap_input)
	minimap_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	minimap_bg.gui_input.connect(_on_minimap_input)
	minimap_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	minimap_bg.color = KingdomTheme.INK_PANEL
	var viewport: Viewport = get_viewport()
	if not viewport.size_changed.is_connected(_queue_mobile_layout_refresh):
		viewport.size_changed.connect(_queue_mobile_layout_refresh)
	preload("res://scripts/ui/web_shell_bridge.gd").watch_safe_area(self, _on_web_safe_area_changed)

	refresh_match_state()
	_apply_mobile_layout_for_current_viewport()
	_refresh_touch_target_diagnostics()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_SIZE_CHANGED and is_node_ready():
		_sacred_march.retire()
		_retire_counter_offer()
		close_secondary_surface()
		_cancel_hud_holds("resize")
		_queue_mobile_layout_refresh()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_sacred_march.retire()
		_retire_counter_offer()
		close_secondary_surface()
		_cancel_hud_holds("focus loss")
		_refresh_dismissal_shield()


func _on_web_safe_area_changed() -> void:
	_sacred_march.retire()
	# Reversing landscape can move the cutout without resizing the canvas.
	_retire_counter_offer()
	close_secondary_surface()
	_cancel_hud_holds("safe area changed")
	_queue_mobile_layout_refresh()


func _queue_mobile_layout_refresh() -> void:
	if not is_node_ready() or _mobile_layout_refresh_queued:
		return
	_mobile_layout_refresh_queued = true
	call_deferred("_apply_mobile_layout_for_current_viewport")


func _apply_mobile_layout_for_current_viewport() -> void:
	_mobile_layout_refresh_queued = false
	if not is_inside_tree():
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))


func _get_safe_area_rect(viewport_size: Vector2) -> Rect2:
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		_safe_area_diagnostics = {"source": "invalid_viewport"}
		return viewport_rect
	# The full canvas renders beneath cutouts; only controls use CSS safe bounds.
	if OS.has_feature("web"):
		var web_safe: Rect2 = preload("res://scripts/ui/web_shell_bridge.gd").get_safe_area_rect(viewport_size)
		_safe_area_diagnostics = {"source": "web_css_safe_area", "normalized": web_safe}
		return web_safe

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
		_safe_area_diagnostics = {"source": "desktop_viewport", "normalized": viewport_rect}
		return viewport_rect

	var safe_rect_i: Rect2i = DisplayServer.get_display_safe_area()
	if safe_rect_i.size.x <= 0 or safe_rect_i.size.y <= 0:
		_safe_area_diagnostics = {"source": "missing_display_safe_area", "normalized": viewport_rect}
		return viewport_rect

	var screen_id: int = DisplayServer.SCREEN_OF_MAIN_WINDOW
	var display_rect := Rect2(
		Vector2(DisplayServer.screen_get_position(screen_id)),
		Vector2(DisplayServer.screen_get_size(screen_id))
	)
	var raw_safe_area := Rect2(Vector2(safe_rect_i.position), Vector2(safe_rect_i.size))
	var normalized := map_display_safe_area_to_viewport(raw_safe_area, display_rect, viewport_size)
	_safe_area_diagnostics = {
		"source": "display_mapped",
		"raw": raw_safe_area,
		"display": display_rect,
		"normalized": normalized,
		"scale_x": viewport_size.x / display_rect.size.x if display_rect.size.x > 0.0 else 1.0,
		"scale_y": viewport_size.y / display_rect.size.y if display_rect.size.y > 0.0 else 1.0,
	}
	return normalized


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


func _create_resource_node_legend() -> void:
	if _resource_node_legend != null:
		return
	_resource_node_legend = HBoxContainer.new()
	_resource_node_legend.add_theme_constant_override("separation", 6)

	var title := Label.new()
	title.text = "Nodes:"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(0.88, 0.85, 0.78))
	_resource_node_legend.add_child(title)

	for item in [
		{"label": "F", "name": "Food", "color": RESOURCE_COLORS["food"]},
		{"label": "W", "name": "Wood", "color": RESOURCE_COLORS["wood"]},
		{"label": "G", "name": "Gold", "color": RESOURCE_COLORS["gold"]},
	]:
		var chip := Label.new()
		chip.text = item["label"]
		chip.tooltip_text = "%s node marker" % item["name"]
		chip.add_theme_font_size_override("font_size", 12)
		chip.add_theme_color_override("font_color", item["color"])
		_resource_node_legend.add_child(chip)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(8, 1)
	_resource_node_legend.add_child(spacer)
	top_bar_hbox.add_child(_resource_node_legend)
	var top_spacer: Node = top_bar_hbox.get_node_or_null("Spacer")
	if top_spacer != null:
		var spacer_index: int = top_spacer.get_index()
		top_bar_hbox.move_child(_resource_node_legend, spacer_index)


func _process(_delta: float) -> void:
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	_process_hud(_delta)
	if PerfProbe.on: PerfProbe.add(&"hud.process", _pp)


func _process_hud(_delta: float) -> void:
	var gm: Node = _get_game_manager()
	if gm and gm.current_state == gm.GameState.PLAYING:
		game_time_label.text = gm.get_formatted_time()
	_update_worker_undo_button()
	if _selection_type_chips != null and _selection_roster.is_empty() and Time.get_ticks_msec() >= _selection_chip_grace_until:
		_reset_selection_type_chips()
	_focus_pulse_time += _delta
	_refresh_primary_action_visuals()
	_age_refresh_elapsed += _delta
	if _age_refresh_elapsed >= 0.25:
		_age_refresh_elapsed = 0.0
		if gm and (not _age_up_was_idle or not gm.get_age_up_state(0).is_empty()):
			_update_age_display()
	var now_msec: int = Time.get_ticks_msec()
	if _retreat_review_until > 0 and now_msec >= _retreat_review_until:
		_retreat_review_until = 0
		_layout_fighter_commands()
	if _fighter_receipt_until > 0 and now_msec >= _fighter_receipt_until:
		_fighter_receipt_until = 0
		_unit_fall_back_button.hide()
		_select_half_button.hide()
	if not OS.has_feature("production") and now_msec >= _next_touch_diagnostics_refresh_msec:
		_next_touch_diagnostics_refresh_msec = now_msec + 250
		_refresh_touch_target_diagnostics()


func _input(event: InputEvent) -> void:
	# Portrait double-tap: Info may already cover the portrait (small
	# landscape) and its shield owns outside taps, so claim the second press
	# here, before GUI routing.
	if _portrait_last_tap_msec <= 0 or not is_instance_valid(_selection_info_button):
		return
	var press: bool = (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed) \
		or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT)
	if not press:
		return
	# Only the Info card that the first tap opened arms the second tap.
	if Time.get_ticks_msec() - _portrait_last_tap_msec > PORTRAIT_DOUBLE_TAP_MSEC or _secondary_surface != SecondarySurface.INFO \
			or not _selection_context_active or not _selection_info_button.is_visible_in_tree():
		_portrait_last_tap_msec = 0
		return
	var local: InputEvent = _selection_info_button.make_input_local(event)
	var point: Vector2 = (local as InputEventScreenTouch).position if local is InputEventScreenTouch else (local as InputEventMouseButton).position
	if not Rect2(Vector2.ZERO, _selection_info_button.size).has_point(point):
		_portrait_last_tap_msec = 0
		return
	get_viewport().set_input_as_handled()
	# Godot sends the emulated press first. Center on the original press so
	# its paired event cannot start a new portrait gesture after Info closes.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	_portrait_last_tap_msec = 0
	close_secondary_surface()
	center_selection_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var gm: Node = _get_game_manager()
	if gm == null or gm.current_state not in [gm.GameState.PLAYING, gm.GameState.PAUSED]:
		return
	if event.is_action("cancel") and _secondary_surface == SecondarySurface.HELP:
		close_secondary_surface()
		get_viewport().set_input_as_handled()
		return
	# Main is pausable and cannot receive Escape while the match menu is open.
	# Settings consumes its own Back in _input, leaving this as the next layer.
	var menu_back: bool = event.is_action("cancel") and gm.current_state == gm.GameState.PAUSED
	if event.is_action("pause") or menu_back:
		if is_instance_valid(_pause_overlay) and _pause_overlay.has_node("SettingsPanel"):
			get_viewport().set_input_as_handled()
			return
		_on_pause_pressed()
		get_viewport().set_input_as_handled()
	elif gm.current_state == gm.GameState.PLAYING and event is InputEventKey and event.keycode == KEY_F2:
		_toggle_hotkey_panel()
		get_viewport().set_input_as_handled()


# --- Pause / Speed controls ---

func _create_game_control_buttons() -> void:
	var root_ctrl: Control = $Root
	var hbox := HBoxContainer.new()
	hbox.name = "GameControlButtons"
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 4)
	hbox.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hbox.offset_left = -112
	hbox.offset_right = -8
	hbox.offset_top = 2
	hbox.offset_bottom = 50
	hbox.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	# One compact pill: the match clock rides inside the Pause button, so the
	# whole pill is one tap target. Game speed lives on the pause card.
	_pause_button = Button.new()
	_pause_button.name = "PauseButton"
	_pause_button.text = ""
	_pause_button.add_theme_font_size_override("font_size", 11)
	_pause_button.custom_minimum_size = PAUSE_PILL_SIZE
	_pause_button.pressed.connect(_on_pause_pressed)
	_pause_button.tooltip_text = "Pause/Resume [P]"
	hbox.add_child(_pause_button)
	game_time_label.reparent(_pause_button)
	game_time_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	game_time_label.offset_left = 30.0
	game_time_label.offset_right = -6.0
	game_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_time_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	game_time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_time_label.add_theme_font_size_override("font_size", 13)
	root_ctrl.add_child(hbox)


## No camera tray: on touch, pinch zooms, hold-drag box-selects, the minimap
## pans, a two-finger tap or the dock's Clear deselects and a double-tap on the
## selection portrait centers the camera on the selection (Space on desktop).
func set_area_selection_armed(armed: bool) -> void:
	_area_selection_armed = armed
	if armed:
		_sacred_march.retire()
	set_progression_hint("Drag to select" if armed else "")
	_queue_mobile_layout_refresh()


func update_camera_zoom(current: float, minimum: float, maximum: float) -> void:
	_camera_zoom_current = current
	_camera_zoom_min = minimum
	_camera_zoom_max = maximum
	_refresh_touch_target_diagnostics()


func _create_match_population_label() -> void:
	_match_population_label = Label.new()
	_match_population_label.name = "MatchPopulationLimitLabel"
	_match_population_label.add_theme_font_size_override("font_size", 13)
	_match_population_label.add_theme_color_override("font_color", KingdomTheme.MUTED)
	_match_population_label.tooltip_text = "Match population limit per player, including workers"
	top_bar_hbox.add_child(_match_population_label)
	top_bar_hbox.move_child(_match_population_label, pop_label.get_index() + 1)
	pop_label.tooltip_text = "Current population / housing capacity. Build Houses for more room, up to the match limit."
	var gm: Node = _get_game_manager()
	set_match_population_limit(int(gm.call("get_match_population_limit")) if gm and gm.has_method("get_match_population_limit") else SkirmishData.DEFAULT_POPULATION_LIMIT)


func set_match_population_limit(limit: int) -> void:
	_match_population_limit = limit
	if _match_population_label:
		_match_population_label.text = ""
		_match_population_label.hide()


func _configure_mobile_visuals() -> void:
	# Reuse the game's own readable silhouettes so the primary controls scan as
	# game actions rather than anonymous text slabs.
	_set_button_icon(build_menu_button, BuildingBase.get_sprite_texture_path(BuildingData.BuildingType.HOUSE, 0), 26)
	_set_button_icon(_idle_villager_button, UnitData.get_unit_icon_path(UnitData.UnitType.VILLAGER, 0), 24)
	_set_button_icon(_select_military_button, UnitData.get_unit_icon_path(UnitData.UnitType.SCOUT, 0), 24)
	_set_button_icon(_find_army_button, UnitData.get_unit_icon_path(UnitData.UnitType.SCOUT, 0), 22)
	_set_button_icon(_town_center_button, BuildingBase.get_sprite_texture_path(BuildingData.BuildingType.TOWN_CENTER, 0), 24)
	for button in [build_menu_button, _idle_villager_button, _select_military_button, _find_army_button]:
		if button:
			button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ColorRect cannot draw a border. A mouse-transparent frame gives the small
	# minimap a crisp edge without stealing drag/tap input from its TextureRect.
	if _minimap_frame == null:
		_minimap_frame = Panel.new()
		_minimap_frame.name = "MinimapFrame"
		_minimap_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
		_minimap_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_minimap_frame.z_index = 2
		var frame_style := StyleBoxFlat.new()
		frame_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		frame_style.border_color = KingdomTheme.BORDER
		frame_style.set_border_width_all(2)
		frame_style.set_corner_radius_all(2)
		_minimap_frame.add_theme_stylebox_override("panel", frame_style)
		minimap_bg.add_child(_minimap_frame)


func _create_resource_chips() -> void:
	var labels: Array[Label] = [food_label, wood_label, gold_label, pop_label]
	var keys: PackedStringArray = ["food", "wood", "gold", "population"]
	for index: int in labels.size():
		var label: Label = labels[index]
		var original_index: int = label.get_index()
		var chip := HBoxContainer.new()
		chip.name = keys[index].capitalize() + "Chip"
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_constant_override("separation", 4)
		top_bar_hbox.add_child(chip)
		top_bar_hbox.move_child(chip, original_index)
		var token := TextureRect.new()
		token.name = "ResourceIcon"
		token.texture = CommandIcons.get_icon(keys[index])
		token.custom_minimum_size = Vector2(22, 22)
		token.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		token.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		token.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		token.mouse_filter = Control.MOUSE_FILTER_IGNORE
		token.modulate = RESOURCE_COLORS.get(keys[index], KingdomTheme.PARCHMENT)
		chip.add_child(token)
		label.reparent(chip)
		_resource_chips[keys[index]] = chip
	_narrow_resource_grid = GridContainer.new()
	_narrow_resource_grid.name = "CompactResourceGrid"
	_narrow_resource_grid.columns = 2
	_narrow_resource_grid.add_theme_constant_override("h_separation", 8)
	_narrow_resource_grid.add_theme_constant_override("v_separation", 0)
	_narrow_resource_grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_narrow_resource_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_narrow_resource_grid.visible = false
	top_bar_hbox.add_child(_narrow_resource_grid)
	top_bar_hbox.move_child(_narrow_resource_grid, 0)


func _layout_resource_chips(narrow: bool) -> void:
	if _narrow_resource_grid == null or narrow == _resource_grid_compact:
		return
	_resource_grid_compact = narrow
	var index: int = 0
	for key: String in ["food", "wood", "gold", "population"]:
		var chip: Control = _resource_chips[key]
		chip.reparent(_narrow_resource_grid if narrow else top_bar_hbox)
		if not narrow:
			top_bar_hbox.move_child(chip, index)
		index += 1
	_narrow_resource_grid.visible = narrow


func _refresh_command_icons() -> void:
	if _unit_stance_button == null:
		return
	# Existing buttons keep their identity, input ownership and exclusive menus.
	# Closed launchers are compact; their expanded choices retain short captions.
	var definitions: Array = [
		[_pause_button, "resume" if _ui_modal_state == UIModalState.PAUSE_MENU else "pause", "Resume" if _ui_modal_state == UIModalState.PAUSE_MENU else "Pause"],
		[_unit_more_button, "back" if _advanced_commands_open else "more", "Close orders" if _advanced_commands_open else "More orders"],
		[_unit_clear_button, "close", "Clear selection"],
		[build_menu_button, "close" if _build_menu_open else "build", "Close building menu" if _build_menu_open else "Build"],
	]
	for entry: Array in definitions:
		var button: Button = entry[0]
		if is_instance_valid(button):
			# Familiar field glyphs can be learned through the tap-access Guide.
			# Only the ambiguous overflow action needs a permanent caption here.
			var caption: String = ""
			if _command_decoration_changed(button, entry[1], caption):
				if entry[1] == "more":
					CommandIcons.apply(button, entry[1], entry[2])
				else:
					CommandIcons.apply(button, entry[1], entry[2])
				FieldStyle.soften(button, 24 if entry[1] in ["clear", "back", "close", "more"] else 12, button != build_menu_button)
			button.text = caption
			button.tooltip_text = entry[2]
			button.accessibility_name = entry[2]
			button.custom_minimum_size = PAUSE_PILL_SIZE if button == _pause_button else Vector2(48.0, 48.0)
			button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if is_instance_valid(_pause_button):
		_pause_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	CommandIcons.set_badge(_unit_more_button, "•" if _unit_command_mode in ["patrol", "move", "attack_move"] else "")
	var expanded: Array = [
		[_unit_move_button, "move", "Move: tap here, then a destination", "Move"],
		[_unit_attack_move_button, "attack", "Attack-move: armed units fight on the way", "Attack"],
		[_unit_stop_button, "stop", "Stop selected units", ""],
		[_unit_patrol_button, "patrol", "Patrol between two points", "Patrol"],
		[_unit_stance_button, "stance", _unit_stance_button.tooltip_text.trim_suffix(" [G]"), "Guard" if _unit_stance_button.button_pressed else "Aggro"],
		[_worker_idle_button, "idle", "Find idle worker", "Idle"],
	]
	for entry: Array in expanded:
		var button: Button = entry[0]
		if is_instance_valid(button):
			if _command_decoration_changed(button, entry[1], entry[3]):
				CommandIcons.apply(button, entry[1], entry[2], entry[3])
				button.add_theme_constant_override("icon_max_width", 24 if String(entry[3]).is_empty() else 20)
				button.add_theme_font_size_override("font_size", 11)
				FieldStyle.soften(button, 24 if String(entry[3]).is_empty() else 12, true)
			button.text = entry[3]
			button.tooltip_text = entry[2]
			button.accessibility_name = entry[2]
			button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if String(entry[3]).is_empty() else HORIZONTAL_ALIGNMENT_LEFT
			button.alignment = HORIZONTAL_ALIGNMENT_CENTER if String(entry[3]).is_empty() else HORIZONTAL_ALIGNMENT_LEFT
			button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	CommandIcons.set_badge(_worker_idle_button, str(_last_idle_villager_count) if _last_idle_villager_count > 0 else "")
	if _unit_move_button:
		_unit_move_button.tooltip_text = "Move armed: tap a destination; tap again or Esc to cancel" if _unit_command_mode == "move" else "Move: tap here, then a destination"
		_unit_move_button.accessibility_name = _unit_move_button.tooltip_text
	if _unit_attack_move_button:
		_unit_attack_move_button.tooltip_text = "Attack-move armed: tap a destination; tap again or Esc to cancel" if _unit_command_mode == "attack_move" else "Attack-move: armed units fight on the way. Tap here, then a destination."
		_unit_attack_move_button.accessibility_name = _unit_attack_move_button.tooltip_text
	# Icon refresh replaces tooltip_text. Append hints here so layout and state
	# refreshes cannot erase them; retain concise accessibility action names.
	var shortcuts: Dictionary = {
		_pause_button: "[P / Esc]" if _ui_modal_state == UIModalState.PAUSE_MENU else "[P]",
		_unit_clear_button: "[Esc]",
		build_menu_button: "[B]",
		_unit_stop_button: "[T]",
		_unit_patrol_button: "[R]",
		_unit_stance_button: "[G]",
		_worker_idle_button: "[.]",
	}
	for button: Button in shortcuts:
		if is_instance_valid(button):
			var suffix: String = " " + str(shortcuts[button])
			button.tooltip_text = button.tooltip_text.trim_suffix(suffix) + suffix


func _command_decoration_changed(button: Button, key: String, caption: String) -> bool:
	# Selection/status/layout refreshes run often. Replacing six identical style
	# resources each time emits theme/minimum-size changes through the whole HUD.
	# Dynamic labels, badges and pressed state still refresh on every call above.
	var signature: String = key + ":" + caption
	if button.get_meta("field_command_decoration", "") == signature and button.icon == CommandIcons.get_icon(key):
		return false
	button.set_meta("field_command_decoration", signature)
	return true


func _set_button_icon(button: Button, texture_path: String, max_width: int) -> void:
	if button == null or texture_path == "" or not ResourceLoader.exists(texture_path):
		return
	button.icon = load(texture_path)
	button.expand_icon = false
	button.add_theme_constant_override("icon_max_width", max_width)


func _on_pause_pressed() -> void:
	AudioManager.play_ui("button_click")
	var gm: Node = _get_game_manager()
	if gm and gm.current_state == gm.GameState.PAUSED:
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


func set_pause_display(is_paused: bool) -> void:
	set_ui_modal_state(UIModalState.PAUSE_MENU if is_paused else UIModalState.NONE)


func _toggle_pause_overlay(show: bool) -> void:
	if show:
		if _pause_overlay == null:
			_create_pause_overlay()
	if _pause_overlay != null:
		_pause_overlay.visible = show
		_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP if show else Control.MOUSE_FILTER_IGNORE
		var help := _pause_overlay.get_node_or_null("PauseMenu/PauseHelpLabel") as Label
		if show and help != null and not NetworkSession.is_client():
			var clock: String = game_time_label.text.strip_edges() if game_time_label != null else ""
			help.text = ("%s · Esc or P to resume" % clock) if not clock.is_empty() else "Esc or P to resume"
		if show:
			var viewport_size: Vector2 = get_viewport().get_visible_rect().size
			_layout_pause_menu(viewport_size, _get_safe_area_rect(viewport_size))
	_refresh_touch_target_diagnostics()
	if show:
		call_deferred("_refresh_touch_target_diagnostics")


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
	vbox.add_theme_constant_override("separation", 6)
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
	pause_help.text = "Still running · leaving forfeits" if online else "Esc or P to resume"
	pause_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_help.custom_minimum_size = Vector2(PAUSE_MENU_WIDTH, 16)
	pause_help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pause_help.clip_text = true
	pause_help.add_theme_font_size_override("font_size", 12)
	pause_help.add_theme_color_override("font_color", KingdomTheme.AMBER)
	vbox.add_child(pause_help)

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
	var guide_btn := _pause_tool("FieldGuideButton", "info", "Field guide: learn icons, orders and resource costs", "Guide")
	guide_btn.pressed.connect(func() -> void: _set_secondary_surface(SecondarySurface.HELP))
	utility_row.add_child(guide_btn)
	var report_btn := _pause_tool("ReportProblemButton", "queue", "Report a problem", "Report")
	report_btn.pressed.connect(func() -> void: problem_report_requested.emit())
	utility_row.add_child(report_btn)
	# Lessons is the fourth round tool rather than a lone row of its own; its
	# pressed (lit) state says lessons are on.
	_match_learning_button = _pause_tool("MatchLearningButton", "age_up", "Battle lessons", "Lessons")
	_match_learning_button.toggle_mode = true
	_match_learning_button.set_pressed_no_signal(_match_learning_active)
	_match_learning_button.pressed.connect(func() -> void: match_learning_requested.emit())
	utility_row.add_child(_match_learning_button)
	_match_learning_button.visible = not online
	_refresh_match_learning_button()
	if online:
		# Online, Lessons give way to the one way out of the match.
		var departure_row := HBoxContainer.new()
		departure_row.name = "DepartureRow"
		departure_row.alignment = BoxContainer.ALIGNMENT_CENTER
		departure_row.add_theme_constant_override("separation", 8)
		utility_row.add_sibling(departure_row)
		var quit_btn := Button.new()
		quit_btn.name = "QuitButton"
		quit_btn.text = "Leave match"
		quit_btn.custom_minimum_size = Vector2(144, 48)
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
		var current_size: Vector2 = get_viewport().get_visible_rect().size
		_layout_pause_menu(current_size, _get_safe_area_rect(current_size))
	, CONNECT_DEFERRED)
	get_node("Root").add_child(_pause_overlay)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_layout_pause_menu(viewport_size, _get_safe_area_rect(viewport_size))
	_refresh_touch_target_diagnostics()
	call_deferred("_refresh_touch_target_diagnostics")


func _hide_web_tools_while_paused() -> void:
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		preload("res://scripts/ui/web_shell_bridge.gd").set_controls_visible(false)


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


func _refresh_match_learning_button() -> void:
	if not is_instance_valid(_match_learning_button):
		return
	_match_learning_button.set_pressed_no_signal(_match_learning_active)
	_match_learning_button.text = "Lessons on" if _match_learning_active else "Lessons"
	_match_learning_button.tooltip_text = "Stop battle lessons" if _match_learning_active else "Learn full match: tips through the whole battle"
	_match_learning_button.accessibility_name = _match_learning_button.tooltip_text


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
	var desired_size: Vector2 = pause_menu.get_combined_minimum_size()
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
	pause_menu.position = Vector2(card_left + (art_width + 24.0 if show_art else 0.0), safe_bounds.position.y + (safe_bounds.size.y - desired_size.y) * 0.5)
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


func _set_gameplay_ui_interactable(interactable: bool) -> void:
	var allow_mouse: int = Control.MOUSE_FILTER_STOP if interactable else Control.MOUSE_FILTER_IGNORE
	selection_panel.mouse_filter = allow_mouse
	minimap_bg.mouse_filter = allow_mouse
	minimap_rect.mouse_filter = allow_mouse
	if is_instance_valid(_speed_button):
		_speed_button.disabled = NetworkSession.is_network_match()
	update_camera_zoom(_camera_zoom_current, _camera_zoom_min, _camera_zoom_max)
	age_up_button.disabled = not interactable
	build_menu_button.disabled = not interactable
	if _idle_villager_button:
		_idle_villager_button.disabled = not interactable or _last_idle_villager_count <= 0
	if _select_military_button:
		_select_military_button.disabled = not interactable or _last_military_count <= 0
	if _find_army_button:
		_find_army_button.disabled = not interactable or _last_military_count <= 0
	if _town_center_button:
		_town_center_button.disabled = not interactable
	if _placement_cancel_button:
		_placement_cancel_button.disabled = not interactable
	if _placement_find_space_button:
		_placement_find_space_button.disabled = not interactable
	if _placement_confirm_button:
		_placement_confirm_button.disabled = not interactable or not _placement_preview_valid
	if _advanced_command_panel:
		_advanced_command_panel.visible = interactable and _advanced_commands_open and _unit_commands_authorized
	if _unit_command_container:
		for child in _unit_command_container.get_children():
			if child is BaseButton:
				var command_button := child as BaseButton
				command_button.disabled = not interactable or not _unit_commands_authorized
		for button in [_unit_stop_button, _unit_patrol_button, _unit_stance_button]:
			button.disabled = not interactable or not _unit_commands_authorized
		if _unit_patrol_button:
			_unit_patrol_button.disabled = not interactable or not _unit_commands_authorized or not _unit_commands_have_military
	if _train_buttons_container:
		_train_buttons_container.mouse_filter = allow_mouse
		for child in _train_buttons_container.get_children():
			if child is BaseButton:
				(child as BaseButton).disabled = not interactable
	if _research_container:
		_research_container.mouse_filter = allow_mouse
		for child in _research_container.get_children():
			if child is BaseButton:
				(child as BaseButton).disabled = not interactable
	for child in queue_container.get_children():
		if child is BaseButton:
			(child as BaseButton).disabled = not interactable


func set_ui_modal_state(state: int) -> void:
	var clamped_state: UIModalState = UIModalState.NONE
	if state >= UIModalState.NONE and state <= UIModalState.AGE_UP:
		clamped_state = state
	if clamped_state == _ui_modal_state:
		return
	_ui_modal_state = clamped_state
	_sacred_march.retire()
	close_secondary_surface()
	_cancel_hud_holds("modal transition")
	var paused: bool = _ui_modal_state == UIModalState.PAUSE_MENU
	if paused and _build_menu_open:
		_build_menu_open = false
		build_menu_button.text = "Build"
		build_menu_toggled.emit(false)
	_toggle_pause_overlay(paused)
	_set_gameplay_ui_interactable(not paused)
	if not paused:
		_update_age_display()
		update_idle_villager_count(_last_idle_villager_count)
		update_military_count(_last_military_count)

	if _ui_modal_state == UIModalState.BUILD_MENU:
		queue_container.visible = false
		if _train_buttons_container:
			_train_buttons_container.visible = false
		if _research_container:
			_research_container.visible = false
	elif _selected_building_ref and is_instance_valid(_selected_building_ref):
		if _is_human_owned_building(_selected_building_ref):
			_update_queue_display(_last_queue_items)
			var trainable: Array = []
			if _selected_building_ref.has_method("get_trainable_units"):
				trainable = _selected_building_ref.get_trainable_units()
			elif _selected_building_ref is BuildingBase:
				var building_ref: BuildingBase = _selected_building_ref as BuildingBase
				var stats: Dictionary = BuildingData.BUILDINGS.get(building_ref.building_type, {})
				if building_ref.state == BuildingBase.State.ACTIVE:
					trainable = stats.get("can_train", [])
			_update_train_buttons(trainable)
			_update_research_buttons(_selected_building_ref)
		else:
			_last_queue_items = []
			_update_queue_display([])
			_update_train_buttons([])
			_update_research_buttons(null)
	# The Build palette is the only bottom sheet on the phone. Hide the HUD
	# controls beneath it so the palette never collides with the minimap, context
	# shelf, or thumb rail, then restore them when the sheet closes.
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))
	_refresh_touch_target_diagnostics()


# --- Idle villager button ---

func _create_command_dock() -> void:
	_command_dock = Panel.new()
	_command_dock.name = "CommandDock"
	_command_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_command_dock.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var dock_style := FieldStyle.surface(16)
	dock_style.border_width_top = 1
	_command_dock.add_theme_stylebox_override("panel", dock_style)
	$Root.add_child(_command_dock)
	$Root.move_child(_command_dock, 0)
	selection_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	build_menu_button.icon = null
	KingdomTheme.apply_primary(build_menu_button)


func get_world_safe_rect() -> Rect2:
	return _world_safe_rect if _world_safe_rect.has_area() else get_viewport().get_visible_rect()


func get_hold_safe_rect() -> Rect2:
	var safe: Rect2 = get_world_safe_rect()
	var card_top: float = safe.position.y
	if is_instance_valid(top_bar) and top_bar.is_visible_in_tree():
		card_top = maxf(card_top, top_bar.get_global_rect().end.y + 8.0)
	card_top = minf(card_top, safe.end.y)
	return Rect2(Vector2(safe.position.x, card_top), Vector2(safe.size.x, safe.end.y - card_top))


func _guidance_width(safe_width: float, lessons: bool) -> float:
	return minf(LESSON_GUIDANCE_WIDTH if lessons else MOBILE_GUIDANCE_WIDTH, safe_width - 140.0)


func get_response_column_width(safe_width: float) -> float:
	# Keep the bell out of the widest lesson even as guidance hides or returns.
	# Two edge insets and the gap between the two columns each take eight pixels.
	var available := safe_width - _guidance_width(safe_width, true) - 24.0
	# Match the widest management page, including its shift to clear the rail.
	# Reserve only the width. The empty column never blocks the battlefield.
	var sheet_left := minf((safe_width - StrategyOverview.RESEARCH_SHEET_WIDTH) * 0.5,
		safe_width - StrategyOverview.RAIL_WIDTH - 16.0 - StrategyOverview.RESEARCH_SHEET_WIDTH)
	return minf(MOBILE_NOTIFICATION_MAX_WIDTH, minf(available, sheet_left - 12.0))


func get_world_occlusion_rects() -> Array[Rect2]:
	# Camera framing consumes actual rendered cards, never transparent containers.
	var obstacles: Array[Rect2] = []
	_prune_hold_components()
	var build_menu_panel: Control = get_node_or_null("BuildMenu") as Control
	for control: Control in [top_bar, minimap_bg, _command_dock,
		_progression_hint_panel, _sacred_site_panel, _sacred_march, _advanced_command_panel, _unit_fall_back_button, _select_half_button, _select_wounded_button, _placement_status_panel,
		_hotkey_panel, _info_panel, _worker_undo_button, build_menu_panel]:
		if control != null and control.is_visible_in_tree() and control.size.x > 0.0 and control.size.y > 0.0:
			obstacles.append(control.get_global_rect())
	if _placement_mode_active and _mobile_action_panel.is_visible_in_tree():
		obstacles.append(_mobile_action_panel.get_global_rect())
	if _notification_container != null:
		for child: Control in _notification_container.get_children():
			if child.is_visible_in_tree() and not child.is_queued_for_deletion():
				obstacles.append(child.get_global_rect())
	for component: Node in _hold_components:
		if is_instance_valid(component):
			for bounds: Rect2 in component.call("get_visible_bounds"):
				if bounds.has_area() and not obstacles.has(bounds):
					obstacles.append(bounds)
	if _secondary_surface == SecondarySurface.WORLD_CONTEXT and _world_context_rect.has_area():
		obstacles.append(_world_context_rect)
	if build_menu_panel != null and build_menu_panel.has_method("get_hold_occlusion_rects"):
		for bounds: Rect2 in build_menu_panel.call("get_hold_occlusion_rects"):
			if bounds.has_area() and not obstacles.has(bounds):
				obstacles.append(bounds)
	if _strategy_overview:
		obstacles.append_array(_strategy_overview.get_visible_bounds())
	var battlefield: Node = get_node_or_null("Root/BattlefieldFeedback")
	if battlefield and battlefield.has_method("get_visible_bounds"):
		obstacles.append_array(battlefield.call("get_visible_bounds"))
	return obstacles


func _ensure_mobile_action_strip() -> void:
	if _mobile_action_strip != null:
		return

	var root_ctrl: Control = $Root
	_mobile_action_panel = PanelContainer.new()
	_mobile_action_panel.name = "MobileActionPanel"
	_mobile_action_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_mobile_action_panel.offset_left = -300
	_mobile_action_panel.offset_right = 300
	_mobile_action_panel.offset_top = -74
	_mobile_action_panel.offset_bottom = -8
	_mobile_action_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_mobile_action_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mobile_action_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", int(MOBILE_ACTION_INNER_PADDING))
	margin.add_theme_constant_override("margin_right", int(MOBILE_ACTION_INNER_PADDING))
	margin.add_theme_constant_override("margin_top", int(MOBILE_ACTION_VERTICAL_PADDING))
	margin.add_theme_constant_override("margin_bottom", int(MOBILE_ACTION_VERTICAL_PADDING))
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mobile_action_panel.add_child(margin)

	_mobile_action_strip = GridContainer.new()
	_mobile_action_strip.name = "MobileActionStrip"
	_mobile_action_strip.columns = 1
	_mobile_action_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mobile_action_strip.add_theme_constant_override("h_separation", int(MOBILE_ACTION_GAP))
	_mobile_action_strip.add_theme_constant_override("v_separation", int(MOBILE_ACTION_GAP))
	_mobile_action_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_mobile_action_strip)

	_placement_confirm_button = Button.new()
	_placement_confirm_button.name = "PlacementConfirmButton"
	_placement_confirm_button.custom_minimum_size = Vector2(PLACEMENT_BUTTON_WIDTHS[0], MOBILE_ACTION_BUTTON_HEIGHT)
	_placement_confirm_button.disabled = true
	_placement_confirm_button.visible = false
	_placement_confirm_button.pressed.connect(func(): placement_confirm_requested.emit())
	KingdomTheme.apply_primary(_placement_confirm_button)
	_placement_confirm_button.theme = root_ctrl.theme
	CommandIcons.apply(_placement_confirm_button, "check", "Place building", "Place")
	_mobile_action_strip.add_child(_placement_confirm_button)

	_placement_find_space_button = Button.new()
	_placement_find_space_button.name = "PlacementFindSpaceButton"
	_placement_find_space_button.theme = root_ctrl.theme
	CommandIcons.apply(_placement_find_space_button, "find", "Find visible space for this building", "Find")
	_placement_find_space_button.tooltip_text = "Preview nearby clear ground in sight. No building is purchased."
	_placement_find_space_button.custom_minimum_size = Vector2(PLACEMENT_BUTTON_WIDTHS[1], MOBILE_ACTION_BUTTON_HEIGHT)
	_placement_find_space_button.visible = false
	_placement_find_space_button.pressed.connect(func(): placement_find_space_requested.emit())
	_mobile_action_strip.add_child(_placement_find_space_button)

	_placement_status_panel = PanelContainer.new()
	_placement_status_panel.name = "PlacementStatusPanel"
	_placement_status_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_placement_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placement_status_panel.visible = false
	_placement_status_panel.add_theme_stylebox_override("panel", KingdomTheme.panel_style())
	_placement_status_label = Label.new()
	_placement_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placement_status_label.add_theme_font_size_override("font_size", 14)
	_placement_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_placement_status_panel.add_child(_placement_status_label)
	root_ctrl.add_child(_placement_status_panel)

	_placement_cancel_button = Button.new()
	_placement_cancel_button.name = "PlacementCancelButton"
	_placement_cancel_button.theme = root_ctrl.theme
	CommandIcons.apply(_placement_cancel_button, "close", "Cancel current building placement [Esc]")
	_placement_cancel_button.custom_minimum_size = Vector2(PLACEMENT_BUTTON_WIDTHS[2], MOBILE_ACTION_BUTTON_HEIGHT)
	_placement_cancel_button.pressed.connect(func(): placement_cancel_requested.emit())
	_placement_cancel_button.visible = false
	_mobile_action_strip.add_child(_placement_cancel_button)

	root_ctrl.add_child(_mobile_action_panel)

	# L2: on touch, Build and Cancel ride on the ghost itself.
	_placement_ghost_card = PlacementGhostCard.new(self)
	_placement_ghost_card.theme = root_ctrl.theme
	_placement_ghost_card.confirm_requested.connect(func(): placement_confirm_requested.emit())
	_placement_ghost_card.cancel_requested.connect(func(): placement_cancel_requested.emit())
	_placement_ghost_card.repeat_requested.connect(func(building_type: int, anchor: Node2D): placement_repeat_requested.emit(building_type, anchor))
	root_ctrl.add_child(_placement_ghost_card)


func set_placement_ghost_source(placement: BuildingPlacement) -> void:
	if _placement_ghost_card != null:
		_placement_ghost_card.set_placement_source(placement)


## "+1 House" on a foundation the player just placed (see PlacementGhostCard).
func offer_placement_repeat(building_type: int, anchor: Node2D) -> void:
	if _placement_ghost_card != null:
		_placement_ghost_card.offer_repeat(building_type, anchor)


func get_placement_ghost_card() -> PlacementGhostCard:
	return _placement_ghost_card


func _create_idle_villager_button() -> void:
	_ensure_mobile_action_strip()

	_idle_villager_button = Button.new()
	_idle_villager_button.name = "IdleVillagerButton"
	_idle_villager_button.text = "Idle: 0 [.]"
	_idle_villager_button.custom_minimum_size = Vector2(MOBILE_ACTION_MIN_BUTTON_WIDTH, MOBILE_ACTION_BUTTON_HEIGHT)
	_idle_villager_button.pressed.connect(_on_idle_villager_pressed)
	_idle_villager_button.tooltip_text = "Cycle idle villagers [.]"
	_idle_villager_button.disabled = true
	_mobile_action_strip.add_child(_idle_villager_button)

	# Villager task breakdown — use HBox with colored labels per resource
	var bottom_right: BoxContainer = %BottomRight
	_villager_task_hbox = HBoxContainer.new()
	_villager_task_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_villager_task_hbox.add_theme_constant_override("separation", 6)
	# Keep contextual worker counts readable over grass without adding layout or input area.
	var task_backplate := KingdomTheme.panel_style(Color.TRANSPARENT, Color.TRANSPARENT, 4)
	task_backplate.set_content_margin_all(0.0)
	task_backplate.set_border_width_all(0)
	_villager_task_hbox.draw.connect(func():
		_villager_task_hbox.draw_style_box(task_backplate, Rect2(Vector2.ZERO, _villager_task_hbox.size)))
	_villager_task_hbox.resized.connect(_villager_task_hbox.queue_redraw)
	bottom_right.add_child(_villager_task_hbox)
	bottom_right.move_child(_villager_task_hbox, 0)


func _on_idle_villager_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	idle_villager_pressed.emit()


func _emit_select_all_military_pressed() -> void:
	select_all_military_pressed.emit()


func _emit_find_army_pressed() -> void:
	find_army_pressed.emit()


func _create_military_buttons() -> void:
	_ensure_mobile_action_strip()
	_town_center_button = Button.new()
	_town_center_button.name = "HomeButton"
	_town_center_button.text = "Home"
	_town_center_button.custom_minimum_size = Vector2(MOBILE_ACTION_MIN_BUTTON_WIDTH, MOBILE_ACTION_BUTTON_HEIGHT)
	_town_center_button.tooltip_text = "Return to your Town Center and recruit villagers [H]"
	_town_center_button.pressed.connect(func(): town_center_pressed.emit())
	_mobile_action_strip.add_child(_town_center_button)

	_select_military_button = Button.new()
	_select_military_button.name = "SelectMilitaryButton"
	_select_military_button.text = "Fighters: 0 [M]"
	_select_military_button.custom_minimum_size = Vector2(MOBILE_ACTION_MIN_BUTTON_WIDTH, MOBILE_ACTION_BUTTON_HEIGHT)
	_select_military_button.pressed.connect(_emit_select_all_military_pressed)
	_select_military_button.tooltip_text = "Select fighters [M]. Scouts keep their own orders."
	_select_military_button.disabled = true
	_mobile_action_strip.add_child(_select_military_button)

	_find_army_button = Button.new()
	_find_army_button.name = "FindArmyButton"
	_find_army_button.text = "Find Army: 0 [F]"
	_find_army_button.custom_minimum_size = Vector2(MOBILE_ACTION_MIN_BUTTON_WIDTH, MOBILE_ACTION_BUTTON_HEIGHT)
	_find_army_button.pressed.connect(_emit_find_army_pressed)
	_find_army_button.tooltip_text = "View your fighters [F]. Scouts do not affect this view."
	_find_army_button.disabled = true
	_mobile_action_strip.add_child(_find_army_button)


func _create_unit_command_buttons() -> void:
	if _unit_command_container != null:
		return
	var commands_row: HBoxContainer = $Root/SelectionPanel/SelectionMargin/VBox/CommandScroll/CommandsRow
	commands_row.add_theme_constant_override("separation", 6)
	_unit_command_container = HBoxContainer.new()
	_unit_command_container.name = "UnitCommandContainer"
	_unit_command_container.add_theme_constant_override("separation", 6)
	_unit_command_container.visible = false
	commands_row.add_child(_unit_command_container)
	commands_row.move_child(_unit_command_container, 0)

	_unit_move_button = _make_unit_command_button("UnitMoveButton", "Move", "Move; then tap a destination")
	_unit_move_button.toggle_mode = true
	_unit_move_button.pressed.connect(_on_unit_move_pressed)
	_unit_attack_move_button = _make_unit_command_button("UnitAttackMoveButton", "Attack", "Attack-move: tap a destination; armed units fight on the way")
	_unit_attack_move_button.toggle_mode = true
	_unit_attack_move_button.pressed.connect(_on_unit_attack_move_pressed)
	_unit_recruit_button = _make_unit_command_button("UnitRecruitButton", "", "Recruit reinforcements without changing selection or rally")
	_unit_recruit_button.toggle_mode = true
	_unit_recruit_button.visible = false
	_unit_recruit_button.disabled = true
	_unit_recruit_button.custom_minimum_size.x = 56.0
	_unit_recruit_button.button_down.connect(func() -> void: world_gesture_cancel_requested.emit())
	_unit_recruit_button.pressed.connect(func() -> void:
		_set_secondary_surface(SecondarySurface.NONE if _secondary_surface == SecondarySurface.RECRUIT else SecondarySurface.RECRUIT))
	$Root.add_child(_unit_recruit_button)
	CommandIcons.apply_labeled(_unit_recruit_button, "army", _unit_recruit_button.tooltip_text, "Recruit +")
	FieldStyle.soften(_unit_recruit_button, 12, true)
	_unit_more_button = _make_unit_command_button("UnitMoreButton", "More", "More orders")
	_unit_more_button.toggle_mode = true
	_unit_more_button.focus_mode = Control.FOCUS_ALL
	_unit_more_button.pressed.connect(_on_unit_more_pressed)
	_unit_command_container.add_child(_unit_more_button)
	_unit_clear_button = _make_unit_command_button("UnitClearButton", "Clear", "Clear the current selection")
	_unit_clear_button.pressed.connect(_on_unit_clear_pressed)
	_unit_command_container.add_child(_unit_clear_button)

	_advanced_command_panel = PanelContainer.new()
	_advanced_command_panel.name = "AdvancedCommandsPanel"
	_advanced_command_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_advanced_command_panel.visible = false
	_advanced_command_panel.add_theme_stylebox_override("panel", FieldStyle.surface())
	$Root.add_child(_advanced_command_panel)
	var orders := HBoxContainer.new()
	orders.add_theme_constant_override("separation", 6)
	_advanced_command_panel.add_child(orders)
	_scout_orders_hint = Label.new()
	_scout_orders_hint.name = "ScoutOrdersHint"
	_scout_orders_hint.text = "Scouts are unarmed\nExplore or claim sites"
	_scout_orders_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scout_orders_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	KingdomTheme.apply_eyebrow(_scout_orders_hint)
	_scout_orders_hint.add_theme_font_size_override("font_size", 13)
	_scout_orders_hint.hide()
	orders.add_child(_scout_orders_hint)
	_advanced_command_container = HBoxContainer.new()
	_advanced_command_container.add_theme_constant_override("separation", 6)
	orders.add_child(_advanced_command_container)
	# On touch a ground tap already moves (soldiers attack-move) and a held
	# pull-down attack-moves. Armed orders stay under More, leaving space for
	# quick recruitment alongside an owned fighter selection.
	_advanced_command_container.add_child(_unit_move_button)
	_advanced_command_container.add_child(_unit_attack_move_button)
	_unit_stop_button = _make_unit_command_button("UnitStopButton", "Stop", "Stop the selected units")
	_unit_stop_button.pressed.connect(_on_unit_stop_pressed)
	_advanced_command_container.add_child(_unit_stop_button)
	_unit_patrol_button = _make_unit_command_button("UnitPatrolButton", "Patrol", "Patrol between here and a destination")
	_unit_patrol_button.toggle_mode = true
	_unit_patrol_button.pressed.connect(_on_unit_patrol_pressed)
	_advanced_command_container.add_child(_unit_patrol_button)
	_unit_stance_button = _make_unit_command_button("UnitStanceButton", "Stance", "Toggle Aggressive / Stand Ground")
	_unit_stance_button.toggle_mode = true
	_unit_stance_button.pressed.connect(_on_unit_stance_pressed)
	_advanced_command_container.add_child(_unit_stance_button)
	_worker_idle_button = _make_unit_command_button("WorkerIdleButton", "Idle workers", "Cycle idle workers")
	_worker_idle_button.pressed.connect(_on_idle_villager_pressed)
	_advanced_command_container.add_child(_worker_idle_button)
	_worker_idle_button.visible = false
	_unit_fall_back_button = _make_unit_command_button("UnitFallBackButton", "Fall back\nto town", "")
	_unit_fall_back_button.pressed.connect(_on_unit_fall_back_pressed)
	KingdomTheme.apply_primary(_unit_fall_back_button)
	_select_half_button = _make_unit_command_button("SelectHalfButton", "", "")
	_select_half_button.focus_mode = Control.FOCUS_ALL
	_select_half_button.pressed.connect(_on_select_half_pressed)
	_select_wounded_button = _make_unit_command_button("SelectWoundedButton", "", "")
	_select_wounded_button.focus_mode = Control.FOCUS_ALL
	_select_wounded_button.pressed.connect(_on_select_wounded_pressed)
	_select_wounded_button.draw.connect(_draw_wounded_gauge.bind(_select_wounded_button))
	_unit_more_button.draw.connect(_draw_wounded_gauge.bind(_unit_more_button))
	for button: Button in [_unit_fall_back_button, _select_half_button, _select_wounded_button]:
		button.hide()
		$Root.add_child(button)
		for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
			var style := KingdomTheme.button_style("primary" if button == _unit_fall_back_button else "secondary", state)
			style.set_content_margin_all(4.0)
			if button == _select_wounded_button:
				style.content_margin_top = 2.0
				style.content_margin_bottom = 9.0
				if state == "normal":
					style.bg_color = KingdomTheme.INK_PANEL
					style.border_color = KingdomTheme.RUST
			button.add_theme_stylebox_override(state, style)
		button.add_theme_color_override("font_disabled_color", KingdomTheme.TEAL)
	_unit_more_button.focus_next = _unit_more_button.get_path_to(_select_half_button)
	_select_half_button.focus_next = _select_half_button.get_path_to(_select_wounded_button)
	_select_wounded_button.custom_minimum_size = Vector2(100, 48)
	_select_wounded_button.add_theme_constant_override("line_spacing", 0)
	_select_wounded_button.add_theme_font_size_override("font_size", 13)


func _draw_wounded_gauge(button: Button) -> void:
	# Echo the world bars on More and on its matching filter. Keep all of
	# the ink inside existing targets and leave the armed-order badge alone.
	var hint := button == _unit_more_button
	if hint and (_advanced_commands_open or _unit_command_mode != "smart" or _wounded_ids.is_empty() or _wounded_ids.size() >= _sacred_army_count):
		return
	var length := 24.0 if hint else 52.0
	var origin := Vector2(floorf((button.size.x - length) * 0.5), button.size.y - 9.0)
	var alpha := 0.5 if _wounded_ids.is_empty() else 1.0
	button.draw_rect(Rect2(origin - Vector2.ONE, Vector2(length + 2, 6)), KingdomTheme.INK)
	button.draw_rect(Rect2(origin, Vector2(roundf(length * 0.6), 4)), Color("e6cf7a", alpha))
	button.draw_rect(Rect2(origin, Vector2(roundf(length * 0.35), 4)), Color("e5846a", alpha))


func update_wounded_selection(ids: PackedInt64Array) -> void:
	if ids == _wounded_ids:
		return
	_wounded_ids = ids
	_unit_more_button.queue_redraw()
	_select_wounded_button.queue_redraw()
	if _advanced_commands_open:
		_layout_fighter_commands()


# Arm on contact, including a disabled slot. A casualty can cancel the
# button before pressed fires. Only a successful filter (which replaces
# the selection) or an explicit review can restore the full retreat.
func _begin_wounded_filter() -> void:
	if not _advanced_commands_open or not _select_wounded_button.is_visible_in_tree():
		return
	if _wounded_selection_confirmed and _wounded_ids.size() == _sacred_army_count:
		return  # A repeat on the receipt is inert.
	_wounded_retry = true
	_retreat_review_until = 0


func _refresh_wounded_retry() -> void:
	if _wounded_retry and _advanced_commands_open:
		_layout_fighter_commands()


func _on_select_wounded_pressed() -> void:
	if not _advanced_commands_open or not _select_wounded_button.is_visible_in_tree() or _select_wounded_button.disabled:
		return
	_begin_wounded_filter()  # Keyboard activation has no pointer contact.
	select_wounded_requested.emit(_selection_context_revision, _wounded_ids)
	_refresh_wounded_retry()


func report_selected_wounded() -> void:
	# select_many retires all old contacts and closes More. Reopen on the
	# new selection so Fall back and Move are each just one deliberate tap.
	_set_secondary_surface(SecondarySurface.MORE)
	AudioManager.play_ui("button_click")
	_wounded_selection_confirmed = true
	_layout_fighter_commands()


func _on_select_half_pressed() -> void:
	if not _advanced_commands_open or not _select_half_button.is_visible_in_tree() or _select_half_button.disabled:
		return
	var revision := _selection_context_revision
	close_secondary_surface()
	select_half_requested.emit(revision)


func report_selected_half(selected: int, remaining: int) -> void:
	_show_fighter_receipt(_select_half_button, "%d selected\n%d left out" % [selected, remaining])


func _on_unit_fall_back_pressed() -> void:
	if not _advanced_commands_open or not _unit_fall_back_button.is_visible_in_tree() or _unit_fall_back_button.disabled:
		return
	if _wounded_retry:
		# The selection never narrowed. Keep More open so a new Wounded
		# tap can still rescue the group. Swallow a rapid repeat as well.
		_wounded_retry = false
		_retreat_review_until = Time.get_ticks_msec() + 450
		_layout_fighter_commands()
		return
	var home_id := _fall_back_home_id
	close_secondary_surface()
	unit_fall_back_requested.emit(home_id)


func report_fall_back(count: int) -> void:
	_show_fighter_receipt(_unit_fall_back_button, "Sent %d\nto town" % count if count > 0 else "Order\nnot sent")


func _show_fighter_receipt(button: Button, message: String) -> void:
	# Keep a quick second tap on this inert target, off the ground below.
	_fighter_receipt_until = Time.get_ticks_msec() + 1400
	button.disabled = true
	button.text = message
	button.tooltip_text = message.replace("\n", " · ")
	button.accessibility_name = button.tooltip_text
	button.show()


func _layout_fighter_commands() -> void:
	# Keep the original slots fixed even if a casualty or losing town removes one.
	var right := selection_panel.position.x - 8.0
	var room := right - minimap_bg.get_rect().end.x - 4.0
	var available := _unit_commands_authorized and _unit_command_mode == "smart" \
		and not _area_selection_armed and not _placement_mode_active and _ui_modal_state == UIModalState.NONE
	if not available or room < 84.0:
		_unit_fall_back_button.hide()
		_select_half_button.hide()
		_select_wounded_button.hide()
		_fighter_receipt_until = 0
		return
	if _fighter_receipt_until > 0:
		return
	var width := minf(84.0, floorf((room - 6.0) * 0.5))
	var back := _unit_fall_back_button
	var half := _select_half_button
	var wounded := _select_wounded_button
	wounded.visible = _advanced_command_panel.visible and _sacred_army_count > 0 and room >= wounded.custom_minimum_size.x \
		and (_sacred_army_count >= 2 or _wounded_selection_confirmed)
	if wounded.visible:
		var n := _wounded_ids.size()
		var all_wounded := n == _sacred_army_count
		wounded.disabled = n == 0 or all_wounded
		wounded.text = "Wounded · %d\n≤60%% HP" % n
		wounded.tooltip_text = "Select only fighters at 60%% health or less (%d). Orders stay unchanged." % n
		if _wounded_retry and not wounded.disabled:
			wounded.text = "Wounded · %d\nTap again" % n
			wounded.tooltip_text = "Selection unchanged. Tap again to select %d fighters at 60%% health or less." % n
		if all_wounded:
			if _wounded_selection_confirmed:
				wounded.text = "%d selected\nWounded" % n
			wounded.tooltip_text = "All selected fighters are at 60% health or less. Choose Move or Fall back to retreat."
		wounded.accessibility_name = wounded.tooltip_text
		wounded.reset_size()
		var edge := right - 2.0 * (width + 6.0)
		var center_y := selection_panel.get_rect().get_center().y
		if room < 2.0 * (width + 6.0) + wounded.size.x:
			# At large interface scales the orders tray sits above the rail.
			# Use the free row below it without shrinking either existing action.
			edge = right - (2.0 * width + 6.0 - wounded.size.x) * 0.5
			center_y = selection_panel.position.y - 4.0 - wounded.size.y * 0.5
		wounded.position = Vector2(edge - wounded.size.x, center_y - wounded.size.y * 0.5)
	back.visible = _advanced_command_panel.visible and _fall_back_home_id != 0
	# The Sacred march count is nonzero only for an entirely armed selection.
	half.visible = _advanced_command_panel.visible and _sacred_army_count >= 2 and width >= 54.0
	if back.visible:
		var total := _sacred_army_count
		back.text = "Fall back\n%d to town" % total if width >= 76.0 else "Fall back\n(%d)" % total
		back.tooltip_text = "Move %d selected fighters to your Town Center without attacking on the way." % total
		if _wounded_retry:
			back.text = "Review\nall %d" % total
			back.tooltip_text = "Selection unchanged. Review all %d before sending them to town, or retry Wounded." % total
		elif _retreat_review_until > 0:
			back.text = "Still %d\nselected" % total
			back.tooltip_text = "All %d still selected. No retreat sent." % total
	if half.visible:
		var count := floori(_sacred_army_count * 0.5)
		half.text = ("Select half\n(%d)" if width >= 76.0 else "Select\nhalf (%d)") % count
		half.tooltip_text = "Select half (%d fighters) by type. All orders stay unchanged." % count
	for button: Button in [back, half]:
		if not button.visible:
			continue
		button.disabled = button == back and _retreat_review_until > 0
		button.accessibility_name = button.tooltip_text
		button.add_theme_font_size_override("font_size", 12 if width < 68.0 else 14)
		button.custom_minimum_size = Vector2(width if width >= 54.0 else 84.0, 48)
		button.reset_size()
		var edge := right if button == back else right - width - 6.0
		button.position = Vector2(edge - button.size.x, selection_panel.get_rect().get_center().y - button.size.y * 0.5)


## Explicitly reselecting the same group keeps its identity but retires orders.
func cancel_unit_order_contact() -> void:
	_portrait_drag.cancel_gesture("selection replaced")
	_sacred_march.retire()
	_reset_selection_type_chips()
	if _advanced_commands_open and not _is_build_hold(_active_hold_component):
		close_secondary_surface()
	elif _more_hold.is_gesture_active():
		_more_hold.cancel_gesture("selection replaced")


func _on_unit_more_pressed() -> void:
	_set_secondary_surface(SecondarySurface.NONE if _secondary_surface == SecondarySurface.MORE else SecondarySurface.MORE)


func _close_advanced_commands() -> void:
	if _secondary_surface == SecondarySurface.MORE:
		_set_secondary_surface(SecondarySurface.NONE)
	_advanced_commands_open = false
	if _unit_more_button:
		_unit_more_button.set_pressed_no_signal(false)
	if _advanced_command_panel:
		_advanced_command_panel.visible = false


func _make_unit_command_button(button_name: String, label: String, tooltip: String) -> Button:
	var button := Button.new()
	button.name = button_name
	button.text = label
	button.custom_minimum_size = Vector2(MOBILE_UNIT_COMMAND_WIDTH, MOBILE_ACTION_BUTTON_HEIGHT)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 14)
	var compact_style: StyleBox = KingdomTheme.button_style()
	compact_style.set_content_margin(SIDE_LEFT, 8.0)
	compact_style.set_content_margin(SIDE_RIGHT, 8.0)
	button.add_theme_stylebox_override("normal", compact_style)
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	return button


func _on_unit_move_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	unit_move_requested.emit()


func _on_unit_attack_move_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	unit_attack_move_requested.emit()


func _on_unit_patrol_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	unit_patrol_requested.emit()


func _on_unit_stop_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	unit_stop_requested.emit()


func _on_unit_stance_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	unit_stance_requested.emit()


func _on_unit_clear_pressed() -> void:
	close_secondary_surface()
	AudioManager.play_ui("button_click")
	deselect_requested.emit()


func configure_unit_commands(
	authorized: bool,
	has_military: bool = false,
	stance_name: String = "Aggressive",
	armed_mode: String = "smart"
) -> void:
	if _unit_command_container == null:
		return
	if authorized and not _movement_controls_hint_shown:
		_movement_controls_hint_shown = true
		show_hint(MOVEMENT_CONTROLS_HINT, KingdomTheme.MUTED, 4.0)
	_unit_commands_authorized = authorized
	_unit_commands_have_military = has_military
	_unit_command_mode = armed_mode
	if not authorized or armed_mode != "smart":
		_sacred_march.retire()
	_refresh_unit_selection_details()
	_unit_command_container.visible = (
		authorized
		and not _placement_mode_active
		and _ui_modal_state == UIModalState.NONE
	)
	for button in [_unit_move_button, _unit_attack_move_button, _unit_stop_button, _unit_stance_button, _unit_clear_button, _unit_more_button]:
		if button:
			button.disabled = not authorized
	_set_recruit_available(authorized and _strategy_overview != null and _selection_selected_fighters > 0)
	if _unit_patrol_button:
		_unit_patrol_button.disabled = not authorized or not has_military
	if _unit_move_button:
		_unit_move_button.set_pressed_no_signal(armed_mode == "move")
	if _unit_attack_move_button:
		_unit_attack_move_button.set_pressed_no_signal(armed_mode == "attack_move")
	if _unit_patrol_button:
		_unit_patrol_button.set_pressed_no_signal(armed_mode == "patrol")
	if _unit_stance_button:
		_unit_stance_button.set_pressed_no_signal(stance_name == "Stand Ground")
		_unit_stance_button.tooltip_text = "Current stance: %s. Tap to toggle." % stance_name
	if _worker_idle_button:
		_worker_idle_button.visible = not has_military and _selection_is_worker
		_worker_idle_button.disabled = _last_idle_villager_count <= 0
	_unit_patrol_button.visible = has_military
	# A Scout can patrol or contest a site, but cannot engage an enemy.
	# Mixed selections still expose the orders of their armed members.
	_scout_orders_hint.visible = authorized and _selection_is_scout
	_unit_attack_move_button.visible = not _selection_is_scout
	_unit_stance_button.visible = authorized and not _selection_is_scout
	if _advanced_command_panel:
		_advanced_command_panel.visible = _advanced_commands_open and not _hold_chooser_active and _unit_command_container.visible
	_refresh_command_icons()
	_queue_mobile_layout_refresh()
	_refresh_touch_target_diagnostics()


func _set_recruit_available(available: bool) -> void:
	if _unit_recruit_button == null or _unit_recruit_button.visible == available:
		return
	# Keep the ordinary two-button rail intact for workers and Scouts. Reuse
	# one owned button so changing selection never accumulates callbacks.
	if available:
		_unit_recruit_button.reparent(_unit_command_container, false)
		_unit_command_container.move_child(_unit_recruit_button, 0)
		_unit_recruit_button.disabled = false
		_unit_recruit_button.show()
	else:
		# Losing the last fighter revokes the launcher, but the open tray
		# still orders from owned producers and has its own close button.
		_unit_recruit_button.disabled = true
		_unit_recruit_button.hide()
		_unit_recruit_button.reparent($Root, false)


func _hide_unit_commands() -> void:
	_set_sacred_army_count(0)
	_set_recruit_available(false)
	_unit_commands_authorized = false
	_unit_commands_have_military = false
	_unit_command_mode = "smart"
	if _unit_command_container:
		_unit_command_container.visible = false
	if _advanced_command_panel:
		_advanced_command_panel.visible = false


func update_idle_villager_count(count: int) -> void:
	_last_idle_villager_count = count
	var layout_changed: bool = false
	if _idle_villager_button:
		var was_visible: bool = _idle_villager_button.visible
		_idle_villager_button.visible = _strategy_overview == null and count > 0 and not _placement_mode_active and (not _is_phone_context() or not _selection_context_active or (_selection_kind == "unit" and _selection_is_worker and not _unit_commands_have_military))
		layout_changed = was_visible != _idle_villager_button.visible
		if _mobile_compact_labels:
			_idle_villager_button.text = "Idle %d" % count
		else:
			_idle_villager_button.text = "Idle: %d [.]" % count
		_idle_villager_button.disabled = count <= 0
		if count > 0 and not bool(GameManager.get("reduced_motion")) and not bool(GameManager.get("reduced_flashes")):
			if _idle_flash_tween == null or not _idle_flash_tween.is_valid():
				_idle_flash_tween = create_tween().set_loops()
				_idle_flash_tween.tween_property(_idle_villager_button, "modulate", Color(1.0, 0.85, 0.2), 0.5)
				_idle_flash_tween.tween_property(_idle_villager_button, "modulate", Color.WHITE, 0.5)
		else:
			if _idle_flash_tween and _idle_flash_tween.is_valid():
				_idle_flash_tween.kill()
				_idle_flash_tween = null
			_idle_villager_button.modulate = Color.WHITE
	if layout_changed:
		var viewport_size: Vector2 = get_viewport().get_visible_rect().size
		apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))
	_refresh_touch_target_diagnostics()


func set_placement_mode(active: bool, building_name: String = "") -> void:
	if _placement_cancel_button == null:
		return
	var was_active: bool = _placement_mode_active
	if active and not was_active:
		_sacred_march.retire()
		close_secondary_surface()
		_cancel_hud_holds("placement")
	_placement_mode_active = active
	if not active:
		_placement_assisted_preview = false
	_sync_placement_bar_buttons()
	_refresh_notification_visibility()
	_placement_status_panel.visible = active
	if _town_center_button:
		_town_center_button.visible = not active
	_placement_building_name = building_name
	if active and not was_active:
		_placement_preview_valid = false
		update_placement_preview(false, "Choose clear ground")
	_close_advanced_commands()
	var bottom_right: Control = get_node_or_null("Root/BottomRight")
	if bottom_right:
		bottom_right.visible = not active
	minimap_bg.visible = not active
	if active:
		# Placement is a direct-manipulation mode: leave the world, ghost, top
		# resources, and input-appropriate placement actions while hiding the prior
		# selection/building chrome over the placement surface.
		selection_panel.visible = false
	elif was_active:
		# Placement temporarily hides the context shelf; completing or cancelling
		# must restore the still-current selection without requiring another tap.
		selection_panel.visible = _selection_context_active
	if _unit_command_container:
		_unit_command_container.visible = (
			_unit_commands_authorized
			and not active
			and _ui_modal_state == UIModalState.NONE
		)
	_placement_cancel_button.tooltip_text = ("Cancel %s placement" % building_name) if active and building_name != "" else "Cancel current building placement [Esc]"
	_placement_cancel_button.accessibility_name = _placement_cancel_button.tooltip_text
	update_idle_villager_count(_last_idle_villager_count)
	update_military_count(_last_military_count)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))


func update_placement_preview(valid: bool, reason: String = "") -> void:
	_placement_preview_valid = valid
	_placement_preview_reason = reason
	if _placement_confirm_button:
		_placement_confirm_button.disabled = not valid or _ui_modal_state == UIModalState.PAUSE_MENU
		# The building name lives in the status line; the button stays one word.
		_placement_confirm_button.tooltip_text = "Place %s" % _placement_building_name if _placement_building_name != "" else "Place building"
		_placement_confirm_button.accessibility_name = _placement_confirm_button.tooltip_text
	if _placement_status_label:
		# Loop 5: the line only explains a red footprint (or a trade estimate).
		# A fitting ghost says "Fits" and carries its own Build button, and the
		# ghost card already names the building, so no instruction is repeated.
		var previous_status: String = _placement_status_label.text
		_placement_status_label.text = reason if not reason.is_empty() else ("" if valid else "Choose clear ground")
		_placement_status_label.tooltip_text = _placement_status_label.text
		_placement_status_label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT if valid else Color(1.0, 0.75, 0.55))
		if _placement_mode_active and previous_status != _placement_status_label.text:
			_queue_mobile_layout_refresh()
	_refresh_placement_status_visibility()
	_refresh_touch_target_diagnostics()


## The ghost says "Fits" and builds on a tap or click while the ground fits;
## the line shows only to explain a red footprint (or a trade yield).
func _refresh_placement_status_visibility() -> void:
	if _placement_status_panel == null:
		return
	var valid: bool = _placement_preview_valid
	var reason: String = _placement_preview_reason
	var wanted: bool = _placement_mode_active and (not valid or not reason.is_empty())
	if _placement_status_panel.visible != wanted:
		_placement_status_panel.visible = wanted
		if _placement_mode_active:
			_queue_mobile_layout_refresh()


## L2: the bottom bar no longer carries Place (green check) or Find: the ghost
## opens on a good spot and its own Build button confirms. A mouse, whose
## ghost follows the cursor, keeps a bottom Cancel; touch cancels on the ghost.
func _sync_placement_bar_buttons() -> void:
	if _placement_confirm_button:
		_placement_confirm_button.visible = false
	if _placement_find_space_button:
		_placement_find_space_button.visible = false
	if _placement_cancel_button:
		var wanted: bool = _placement_mode_active and not _placement_uses_touch
		# A finger that switches a mouse placement to touch may be pressing this
		# very Cancel: never pull it out from under the press mid-placement.
		if wanted or not (_placement_mode_active and _placement_cancel_button.visible):
			_placement_cancel_button.visible = wanted


func set_placement_assisted_preview(active: bool) -> void:
	_placement_assisted_preview = active
	_sync_placement_bar_buttons()
	update_placement_preview(_placement_preview_valid, _placement_preview_reason)
	if _placement_mode_active:
		var viewport_size: Vector2 = get_viewport().get_visible_rect().size
		apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))


## A passing scout can reveal and hide the same footprint. Leave space for
## the hint even when it is hidden so Build and Cancel stay under the thumb.
func get_placement_card_safe_rect() -> Rect2:
	var field := get_hold_safe_rect()
	if _placement_mode_active and _placement_status_panel != null:
		field.end.y = minf(field.end.y, _placement_status_panel.get_global_rect().position.y)
	return field


func get_placement_search_safe_rect() -> Rect2:
	var field: Rect2 = get_world_safe_rect()
	# Reserve the entire bottom action band. A successful mouse search exposes
	# Place beside Find space, so the preview must not occupy that future width.
	for control: Control in [_placement_status_panel, _mobile_action_panel]:
		if control != null and control.is_visible_in_tree():
			field.end.y = minf(field.end.y, control.get_global_rect().position.y - 6.0)
	return field


func set_placement_input_mode(uses_touch: bool) -> void:
	_placement_uses_touch = uses_touch
	_sync_placement_bar_buttons()
	update_placement_preview(_placement_preview_valid, _placement_preview_reason)
	if _placement_mode_active:
		var viewport_size: Vector2 = get_viewport().get_visible_rect().size
		apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))


func apply_mobile_layout(viewport_size: Vector2, safe_area: Rect2) -> void:
	if _mobile_action_panel == null:
		return

	if _sacred_march and not _world_safe_rect.is_equal_approx(safe_area):
		_sacred_march.invalidate_army_view()
	var safe_pos: Vector2 = safe_area.position
	_world_safe_rect = safe_area
	_refresh_progression_hint_visibility()
	_refresh_notification_visibility()
	_apply_context_actions(viewport_size)
	if _train_buttons_container != null and _train_buttons_container.visible and _row_capacity_planned >= 0.0 and _production_row_capacity() < _row_capacity_planned - 0.5:
		# The row was planned for a wider shelf (a cutout or UI scale arrived).
		# It only ever tightens while one building stays selected, so layout
		# passes with different safe areas cannot flip it back and forth.
		_arrange_production_row(_context_actions_for(_selected_building_ref))
	_refresh_command_icons()
	var action_count: int = _count_visible_mobile_action_buttons()
	var metrics: Dictionary = _calculate_mobile_layout_metrics(viewport_size, safe_area, action_count)
	var build_sheet_open: bool = _ui_modal_state == UIModalState.BUILD_MENU
	var standard_field_chrome_visible: bool = not _placement_mode_active and not build_sheet_open
	var build_menu: Node = get_node_or_null("BuildMenu")
	if build_menu and build_menu.has_method("set_safe_area_rect"):
		build_menu.call("set_safe_area_rect", safe_area)
	_layout_pause_menu(viewport_size, safe_area)
	_mobile_action_panel.visible = action_count > 0 and not build_sheet_open

	_mobile_action_panel.anchor_left = 0.0
	_mobile_action_panel.anchor_right = 1.0
	_mobile_action_panel.anchor_top = 1.0
	_mobile_action_panel.anchor_bottom = 1.0
	_mobile_action_panel.offset_left = metrics["action_left"]
	_mobile_action_panel.offset_right = metrics["action_right"]
	_mobile_action_panel.offset_bottom = metrics["action_bottom"]
	_mobile_action_panel.offset_top = metrics["action_top"]

	_mobile_action_strip.columns = metrics["action_columns"]
	var button_width: float = metrics["button_width"]
	for button in [_placement_confirm_button, _placement_find_space_button, _placement_cancel_button, _town_center_button, _idle_villager_button, _select_military_button, _find_army_button]:
		if button:
			button.custom_minimum_size = Vector2(_placement_button_width(button) if _placement_mode_active else button_width, MOBILE_ACTION_BUTTON_HEIGHT)
	if _unit_command_container:
		for child in _unit_command_container.get_children():
			if child is Button:
				var width: float = MOBILE_UNIT_COMMAND_WIDTH if child in [_unit_move_button, _unit_attack_move_button] else 48.0
				(child as Button).custom_minimum_size = Vector2(56.0 if child == _unit_recruit_button else width, MOBILE_ACTION_BUTTON_HEIGHT)

	var compact_labels: bool = metrics["compact_labels"]
	if compact_labels != _mobile_compact_labels:
		_mobile_compact_labels = compact_labels
		update_idle_villager_count(_last_idle_villager_count)
		update_military_count(_last_military_count)

	_top_bar_safe_width = safe_area.size.x
	_layout_resource_chips(safe_area.size.x < 650.0)
	var abbreviated_resources: bool = safe_area.size.x < 620.0
	if _resource_labels_abbreviated != abbreviated_resources:
		_resource_labels_abbreviated = abbreviated_resources
		_update_resource_display(_resource_values)
		update_population(_population_current, _population_cap)
	_apply_top_bar_compact(metrics["top_bar_compact"])
	_update_resource_display(_resource_values)
	if _villager_task_hbox:
		var task_parent: Node = _command_dock
		if _villager_task_hbox.get_parent() != task_parent:
			_villager_task_hbox.reparent(task_parent)
		# Exact job counts live in Economy; a second strip makes the field dock
		# grow into the management rail when workers are selected.
		_villager_task_hbox.visible = false
	var safe_top: float = metrics["safe_top"]
	var safe_left: float = metrics["safe_left"]
	var safe_right: float = metrics["safe_right"]
	top_bar.anchor_right = 0.0
	top_bar.grow_horizontal = Control.GROW_DIRECTION_END
	top_bar.offset_left = safe_left + 8.0
	var resource_width: float = _narrow_resource_grid.get_combined_minimum_size().x if _resource_grid_compact else 0.0
	if not _resource_grid_compact:
		for chip: Control in _resource_chips.values():
			resource_width += chip.get_combined_minimum_size().x + 8.0
		if age_label.visible: resource_width += age_label.get_combined_minimum_size().x + 8.0
	if age_up_button.visible: resource_width += age_up_button.get_combined_minimum_size().x + 8.0
	top_bar.offset_right = top_bar.offset_left + maxf(resource_width + 20.0, top_bar.get_combined_minimum_size().x)
	top_bar.offset_top = safe_top + 4.0
	top_bar.offset_bottom = safe_top + 52.0
	top_bar_hbox.get_node("Spacer").hide()
	_layout_secondary_cards()
	if _strategy_overview:
		_strategy_overview.apply_layout(safe_area, standard_field_chrome_visible and _ui_modal_state == UIModalState.NONE, get_hold_safe_rect(), float(metrics["selection_height"]), _placement_mode_active and not build_sheet_open)
		if _secondary_surface == SecondarySurface.RECRUIT:
			_strategy_overview.layout_field_recruit(metrics)
	var top_bar_margin: MarginContainer = top_bar.get_node_or_null("TopBarMargin")
	if top_bar_margin:
		top_bar_margin.add_theme_constant_override("margin_left", 10)
		# Reserve the top-right utility buttons instead of rendering the timer
		# underneath them at narrow phone widths.
		top_bar_margin.add_theme_constant_override("margin_right", 10)

	var game_controls: Control = get_node_or_null("Root/GameControlButtons")
	if game_controls:
		game_controls.offset_right = -safe_right - 8.0
		game_controls.offset_left = game_controls.offset_right - PAUSE_PILL_SIZE.x
		game_controls.offset_top = safe_top + 4.0
		game_controls.offset_bottom = safe_top + 52.0
	if _score_label:
		_refresh_score_visibility(viewport_size)
		_score_label.offset_left = -safe_right - 290.0
		_score_label.offset_right = -safe_right - 122.0
		_score_label.offset_top = safe_top + 8.0
		_score_label.offset_bottom = safe_top + 28.0

	if minimap_bg:
		minimap_bg.visible = standard_field_chrome_visible
		minimap_bg.offset_left = metrics["minimap_left"]
		minimap_bg.offset_bottom = metrics["minimap_bottom"]
		minimap_bg.offset_top = metrics["minimap_top"]
		minimap_bg.offset_right = metrics["minimap_right"]

	var bottom_right: Control = get_node_or_null("Root/BottomRight")
	if bottom_right:
		bottom_right.visible = standard_field_chrome_visible and build_menu_button.visible
		bottom_right.offset_left = metrics["bottom_right_left"]
		bottom_right.offset_right = metrics["bottom_right_right"]
		bottom_right.offset_bottom = metrics["bottom_right_bottom"]
		bottom_right.offset_top = metrics["bottom_right_top"]

	selection_panel.offset_left = metrics["selection_left"] - viewport_size.x * 0.5
	selection_panel.offset_right = metrics["selection_right"] - viewport_size.x * 0.5
	selection_panel.offset_bottom = metrics["selection_bottom"]
	selection_panel.offset_top = metrics["selection_top"]
	selection_panel.custom_minimum_size = Vector2(metrics["selection_width"], metrics["selection_height"])
	selection_info_column.custom_minimum_size.x = metrics["selection_info_width"]
	if float(metrics["selection_info_width"]) < 80.0 and _selection_kind == "building":
		for item: Dictionary in _last_queue_items:
			if bool(item.get("is_training", false)):
				selection_details.text = "%d%%\n%d waiting" % [int(float(item.get("progress", 0.0)) * 100.0), maxi(0, _last_queue_items.size() - 1)]
				break
	var compact_tc_info: bool = _is_town_center_production_context()
	selection_name.add_theme_font_size_override("font_size", 13 if compact_tc_info else 15)
	selection_details.add_theme_font_size_override("font_size", 11 if compact_tc_info else 12)
	if compact_tc_info:
		selection_details.add_theme_constant_override("line_spacing", 0)
	else:
		selection_details.remove_theme_constant_override("line_spacing")
	# The value sits inside the meter so health, stock and progress remain
	# explicit without adding another row to the compact identity column.
	selection_hp_bar.custom_minimum_size.y = 4.0
	_refresh_selection_avatar()
	selection_info_column.add_theme_constant_override("separation", 2 if compact_tc_info else 3)
	_update_selection_name_layout(float(metrics["selection_info_width"]) - 26.0)
	# Minimum/font changes may coalesce back to the last recorded minimum while
	# Control retains a larger actual rectangle. Reconcile both axes after them.
	selection_panel.size = Vector2(metrics["selection_width"], metrics["selection_height"])
	selection_panel.position = Vector2(metrics["selection_left"], viewport_size.y + metrics["selection_top"])
	if _selection_info_button:
		_selection_info_button.visible = _selection_context_active and standard_field_chrome_visible
		_selection_info_button.accessibility_name = _selection_info_button.tooltip_text
		_selection_info_button.position = selection_info_column.get_global_rect().position
		_selection_info_button.size = Vector2(float(metrics["selection_info_width"]), maxf(48.0, selection_info_column.size.y))
		call_deferred("_layout_summary_info_target")
	selection_panel.visible = _selection_context_active and standard_field_chrome_visible
	if _command_dock:
		var caption_height: float = 0.0
		if _villager_task_hbox: _villager_task_hbox.hide()
		var dock_left: float = metrics["selection_left"] if _selection_context_active else metrics["action_left"]
		if not _selection_context_active and action_count == 0:
			dock_left = viewport_size.x + metrics["bottom_right_left"]
		var dock_right: float = maxf(metrics["selection_right"] if _selection_context_active else viewport_size.x + metrics["action_right"], viewport_size.x + metrics["bottom_right_right"] if bottom_right.visible else 0.0)
		_command_dock.position = Vector2(dock_left - 4.0, viewport_size.y + metrics["selection_top"] - caption_height)
		_command_dock.size = Vector2(dock_right - dock_left + 8.0, float(metrics["selection_height"]) + caption_height)
		_command_dock.visible = standard_field_chrome_visible and (_selection_context_active or action_count > 0 or bottom_right.visible)
	if _villager_task_hbox and _villager_task_hbox.get_parent() == _command_dock:
		_villager_task_hbox.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_villager_task_hbox.offset_left = 12.0
		_villager_task_hbox.offset_right = minf(_command_dock.size.x - 12.0, 320.0)
		_villager_task_hbox.offset_top = 3.0
		_villager_task_hbox.offset_bottom = 21.0
	var selection_has_commands: bool = _selection_has_commands()
	selection_separator.visible = selection_has_commands and not (bool(metrics["top_bar_compact"]) and _is_town_center_production_context())
	command_scroll.visible = selection_has_commands
	# Queue switches complete pages. Disable drag scrolling while retaining
	# the programmatic offset used by that explicit pager.
	command_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	command_scroll.scroll_deadzone = 1000000
	_layout_queue_page()
	if _advanced_command_panel:
		# The tray shares the rail's row, between the minimap and the rail. When
		# that gap is short on a narrow screen its icon-only
		# buttons slim to 48px; only if that is still not enough does it stand
		# above the rail instead of covering either neighbour.
		var advanced_right: float = _strategy_overview.rail.position.x - 8.0 if _strategy_overview else metrics["selection_right"]
		var advanced_bottom: float = metrics["selection_top"] - 4.0
		var advanced_room: float = advanced_right - (float(metrics["minimap_right"]) + 8.0)
		var advanced_separation: float = float(_advanced_command_container.get_theme_constant("separation"))
		# Decide compactness before assigning any minimums. Widening Stop
		# to 80 and shrinking it back to 48 in one status refresh can leave
		# the HBox reserving 80, pushing Patrol and Stance off the right edge.
		var advanced_width := 8.0 - advanced_separation
		if _scout_orders_hint.visible:
			advanced_width += _scout_orders_hint.get_combined_minimum_size().x + advanced_separation
		var tray_buttons := _advanced_command_container.get_children()
		for button: Button in tray_buttons:
			if button.visible:
				advanced_width += 80.0 + advanced_separation
		var slim := _strategy_overview != null and advanced_width > advanced_room
		for button: Button in tray_buttons:
			var width := 48.0 if slim and button.text.is_empty() else 80.0
			if button.custom_minimum_size.x != width:
				button.custom_minimum_size = Vector2(width, MOBILE_ACTION_BUTTON_HEIGHT)
				_advanced_command_container.queue_sort()
			if button.visible:
				advanced_width -= 80.0 - width
		if _strategy_overview and advanced_width > advanced_room:
			advanced_right = _strategy_overview.rail.position.x + _strategy_overview.rail.size.x
			advanced_bottom = _strategy_overview.rail.position.y - 6.0 - viewport_size.y
		_advanced_command_panel.offset_left = advanced_right - advanced_width - viewport_size.x * 0.5
		_advanced_command_panel.offset_right = _advanced_command_panel.offset_left + advanced_width
		_advanced_command_panel.offset_bottom = advanced_bottom
		_advanced_command_panel.offset_top = _advanced_command_panel.offset_bottom - 56.0
		_advanced_command_panel.visible = _advanced_commands_open and not _hold_chooser_active and _unit_command_container.visible and standard_field_chrome_visible
		_layout_fighter_commands()
	if _placement_status_panel:
		# The hint hugs its words, never narrower than the actions below it.
		var status_font: Font = _placement_status_label.get_theme_font("font")
		var status_text_width: float = status_font.get_string_size(_placement_status_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _placement_status_label.get_theme_font_size("font_size")).x
		var status_width: float = minf(minf(420.0, safe_area.size.x - 16.0), maxf(float(metrics["action_right"]) - float(metrics["action_left"]), status_text_width + 40.0))
		_placement_status_panel.offset_left = safe_pos.x + (safe_area.size.x - status_width) * 0.5 - viewport_size.x * 0.5
		_placement_status_panel.offset_right = _placement_status_panel.offset_left + status_width
		# Touch has no bottom actions. Use that space for the hint itself.
		_placement_status_panel.offset_bottom = metrics["action_top"] - 8.0 if _mobile_action_panel.visible else metrics["action_bottom"]
		_placement_status_panel.offset_top = _placement_status_panel.offset_bottom - 32.0
	var side_button_size := Vector2(metrics["side_button_width"], metrics["side_button_height"])
	build_menu_button.custom_minimum_size = side_button_size

	if _progression_hint_panel:
		var hint_width: float = _guidance_width(safe_area.size.x, _match_learning_active)
		var hint_left: float = safe_area.end.x - 8.0 - hint_width
		var hint_right: float = hint_left + hint_width
		_progression_hint_panel.offset_left = hint_left - viewport_size.x * 0.5
		_progression_hint_panel.offset_right = hint_right - viewport_size.x * 0.5
		_progression_hint_panel.offset_top = metrics["safe_top"] + MOBILE_TOP_RAIL_HEIGHT + 8.0
		_progression_hint_panel.offset_bottom = _progression_hint_panel.offset_top + MOBILE_GUIDANCE_HEIGHT
		metrics["guidance_left"] = hint_left
		metrics["guidance_right"] = hint_right
		metrics["guidance_top"] = _progression_hint_panel.offset_top
		metrics["guidance_bottom"] = _progression_hint_panel.offset_bottom
		if _notification_container:
			# Alerts own the left column (Undo, RAID cards, the bell shortcut);
			# toasts have their own centred lane, clear of it and of the guide.
			var alert_left: float = safe_pos.x + 8.0
			var alert_right: float = alert_left + minf(MOBILE_NOTIFICATION_MAX_WIDTH, safe_area.size.x * 0.34)
			var toast_left: float = alert_right + 8.0
			if _worker_undo_button:
				# Undo normally heads the alert column. While raid cards hold that
				# spot it steps beside them, and toasts start after it.
				# BattlefieldFeedback pulses a new fight to 108%. On its first
				# frame the card's pivot can still be near the left edge, so
				# reserve the full growth without sliding Undo during the pulse.
				var pulse_room := ceilf((alert_right - alert_left) * 0.08)
				var undo_left: float = alert_right + pulse_room + 8.0 if _battlefield_alerts_active else alert_left
				# The guide owns the entire upper right. A toast also reserves at
				# least 200px. Keep a narrow two-line refund below both when
				# battle cards occupy the left side on a small phone.
				var crowded := _battlefield_alerts_active and safe_area.end.x - undo_left < 390.0
				var compact := crowded or (_progression_hint_panel.visible and hint_left - undo_left < 186.0)
				if compact != _compact_undo:
					_compact_undo = compact
					_worker_undo_button.icon = null if compact else CommandIcons.get_icon("undo")
					_worker_undo_button.custom_minimum_size.x = 100.0 if compact else 128.0
					_update_worker_undo_button()
				var undo_top: float = _progression_hint_panel.offset_top
				if compact and _battlefield_alerts_active:
					undo_top = _progression_hint_panel.offset_bottom + 6.0
				_worker_undo_button.position = Vector2(undo_left, undo_top)
				_worker_undo_button.size = _worker_undo_button.custom_minimum_size
				if _battlefield_alerts_active and _worker_undo_button.visible:
					# Named refunds can make Undo wider than its 128px minimum.
					toast_left = undo_left + _worker_undo_button.size.x + 8.0
			var guidance_rect := Rect2(Vector2(hint_left, _progression_hint_panel.offset_top), Vector2(hint_width, MOBILE_GUIDANCE_HEIGHT)) if _progression_hint_panel.visible else Rect2()
			_notification_container.place(safe_area, metrics["safe_top"] + MOBILE_TOP_RAIL_HEIGHT + 8.0, toast_left, guidance_rect)
			var toast_rect := Rect2(_notification_container.position, Vector2(_notification_container.size.x, ToastLane.ACTION_HEIGHT + 4.0))
			metrics["notification_left"] = toast_rect.position.x
			metrics["notification_right"] = toast_rect.end.x
			metrics["notification_top"] = toast_rect.position.y
			metrics["notification_bottom"] = toast_rect.end.y
			metrics["notification_guidance_gap"] = hint_left - toast_rect.end.x
			metrics["notification_guidance_overlap"] = guidance_rect.has_area() and toast_rect.intersects(guidance_rect, true)

	if _sacred_site_panel:
		_sacred_site_panel.visible = _sacred_chip_relevant() and standard_field_chrome_visible
		# Reserve the actual pause pill. The old speed button is no longer on
		# this rail, and reserving it pushed the clock over the age button.
		var sacred_left: float = top_bar.offset_right + 8.0
		var sacred_right := safe_area.end.x - PAUSE_PILL_SIZE.x - 16.0
		# Reserve the same space beside Pause before and after selecting
		# fighters. The location a player was aiming at must still be View.
		var wide := safe_area.size.x >= (550.0 if _resource_grid_compact else 710.0)
		var width := 76.0 if wide else 48.0
		if not wide:
			sacred_right += 4.0
		var march_bounds := Rect2()
		if sacred_right - sacred_left >= width + 6.0 + 96.0:
			march_bounds = Rect2(sacred_right - width, metrics["safe_top"] + 4.0, width, MOBILE_ACTION_BUTTON_HEIGHT)
			sacred_right -= width + 6.0
		# The reserved slot must be ready synchronously on an Army release.
		var had_slot := _sacred_march.slot_available
		_sacred_march.place(march_bounds)
		if had_slot != _sacred_march.slot_available and not _sacred_site_status.is_empty():
			_refresh_sacred_locator()
			if _match_learning_active:
				sacred_lesson_changed.emit()
		var sacred_width := minf(148.0, sacred_right - sacred_left)
		sacred_left = sacred_right - sacred_width
		var show_icon: bool = sacred_width >= 140.0
		var tight := sacred_width < 108.0
		_sacred_site_label.add_theme_font_size_override("font_size", 12 if tight else 13)
		_sacred_site_label.offset_right = -2.0 if tight else -4.0
		_sacred_site_button.icon = CommandIcons.get_icon("sacred") if show_icon else null
		_sacred_site_label.offset_left = 34.0 if show_icon else (2.0 if tight else 4.0)
		_sacred_site_panel.offset_left = sacred_left - viewport_size.x * 0.5
		_sacred_site_panel.offset_right = _sacred_site_panel.offset_left + sacred_width
		_sacred_site_panel.offset_top = metrics["safe_top"] + 4.0
		_sacred_site_panel.offset_bottom = _sacred_site_panel.offset_top + MOBILE_ACTION_BUTTON_HEIGHT
		_sacred_site_button.disabled = _ui_modal_state == UIModalState.PAUSE_MENU
		metrics["sacred_top"] = _sacred_site_panel.offset_top
		metrics["sacred_bottom"] = _sacred_site_panel.offset_bottom

	_refresh_selection_type_chips()
	if not OS.has_feature("production"):
		metrics["safe_area_source"] = _safe_area_diagnostics.duplicate(true)
		mobile_layout_diagnostics = metrics
		_refresh_mobile_layout_profiles()
	_refresh_touch_target_diagnostics()


func _placement_button_width(button: Button) -> float:
	# Icon plus one word: Place and Find are short pills, Cancel is a round cross.
	if button == _placement_confirm_button: return PLACEMENT_BUTTON_WIDTHS[0]
	if button == _placement_find_space_button: return PLACEMENT_BUTTON_WIDTHS[1]
	if button == _placement_cancel_button: return PLACEMENT_BUTTON_WIDTHS[2]
	return MOBILE_ACTION_MIN_BUTTON_WIDTH


func _count_visible_mobile_action_buttons() -> int:
	var count: int = 0
	for button in [_placement_confirm_button, _placement_find_space_button, _placement_cancel_button, _town_center_button, _idle_villager_button, _select_military_button, _find_army_button]:
		if button and button.visible:
			count += 1
	return count


func _is_phone_context() -> bool:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	return minf(viewport_size.x, viewport_size.y) <= 520.0


func _apply_context_actions(viewport_size: Vector2) -> void:
	var phone: bool = minf(viewport_size.x, viewport_size.y) <= 520.0
	var field_mode: bool = not _placement_mode_active and _ui_modal_state != UIModalState.BUILD_MENU
	var unselected: bool = not _selection_context_active
	var worker: bool = _selection_kind == "unit" and _selection_is_worker and _unit_commands_authorized and not _unit_commands_have_military
	# I2: a mixed selection that holds villagers can build too (they are the builders).
	var mixed_workers: bool = _selection_kind == "unit" and _unit_commands_authorized and _selection_unit_owner == 0 \
		and int(_selection_role_counts.get(UnitData.UnitType.VILLAGER, 0)) > 0
	# An own building selected (e.g. the Town Center) keeps Build in reach, so
	# one tap opens the menu instead of first falling through to the world.
	var own_building: bool = _selection_kind == "building" and is_instance_valid(_selected_building_ref) \
		and _selected_building_ref is BuildingBase and (_selected_building_ref as BuildingBase).player_owner == 0
	build_menu_button.visible = field_mode and (unselected or worker or mixed_workers or own_building)
	var gm: Node = _get_game_manager()
	# The age chip lives in the top bar for every selection: one tap advances
	# (or says what is missing); a running age-up shows its ring there.
	age_up_button.visible = gm != null
	_town_center_button.visible = _strategy_overview == null and field_mode and unselected
	_idle_villager_button.visible = _strategy_overview == null and field_mode and _last_idle_villager_count > 0 and unselected
	var military_allowed: bool = not _early_game_ui_active or _guided_military_shortcuts_visible
	_select_military_button.visible = _strategy_overview == null and field_mode and military_allowed and (_last_military_count > 0 or _pending_military_shortcut) and unselected
	_find_army_button.visible = _strategy_overview == null and field_mode and not phone and military_allowed and _last_military_count > 0 and unselected


func _calculate_mobile_layout_metrics(viewport_size: Vector2, safe_area: Rect2, action_button_count: int) -> Dictionary:
	var safe_pos: Vector2 = safe_area.position
	var safe_end: Vector2 = safe_area.end
	var right_inset: float = maxf(0.0, viewport_size.x - safe_end.x)
	var bottom_inset: float = maxf(0.0, viewport_size.y - safe_end.y)
	var short_side: float = minf(safe_area.size.x, safe_area.size.y)
	var phone: bool = short_side <= MOBILE_TOP_BAR_COMPACT_SHORT_SIDE
	var side_button_width: float = 48.0
	var side_count: int = int(build_menu_button.visible or _more_reserves_build_space)
	var side_width: float = side_button_width * float(side_count) + 6.0 * float(maxi(0, side_count - 1))
	var bottom_right_right: float = -right_inset - MOBILE_ACTION_MARGIN
	var bottom_right_left: float = bottom_right_right - side_width
	# Cargo/counter detail gets its own line. Keep the smaller dock for simple
	# selections, but allow the same readable height as recruitment when needed.
	var detailed_selection: bool = selection_details.text.contains("\n")
	var dock_height: float = MOBILE_SELECTION_HEIGHT if _selection_kind == "building" and _selection_has_commands() else MOBILE_UNIT_SELECTION_HEIGHT
	var bottom_right_bottom: float = -bottom_inset - MOBILE_ACTION_MARGIN - (dock_height - MOBILE_ACTION_BUTTON_HEIGHT) * 0.5
	var bottom_right_top: float = bottom_right_bottom - MOBILE_ACTION_BUTTON_HEIGHT
	var action_columns: int = maxi(1, action_button_count)
	var button_width: float = 104.0
	var action_width: float = MOBILE_ACTION_INNER_PADDING * 2.0 + button_width * float(action_button_count) + MOBILE_ACTION_GAP * float(maxi(0, action_button_count - 1))
	var action_right: float = bottom_right_left - (8.0 if side_count > 0 else 0.0)
	var action_left: float = viewport_size.x + action_right - action_width
	var action_bottom: float = bottom_right_bottom
	var action_top: float = action_bottom - MOBILE_ACTION_BUTTON_HEIGHT
	if _placement_mode_active:
		action_width = MOBILE_ACTION_INNER_PADDING * 2.0 + MOBILE_ACTION_GAP * float(maxi(0, action_button_count - 1))
		for placement_button: Button in [_placement_confirm_button, _placement_find_space_button, _placement_cancel_button, _town_center_button, _idle_villager_button, _select_military_button, _find_army_button]:
			if placement_button != null and placement_button.visible:
				action_width += _placement_button_width(placement_button)
		action_left = safe_pos.x + (safe_area.size.x - action_width) * 0.5
		action_right = action_left + action_width - viewport_size.x
		action_bottom = -bottom_inset - MOBILE_ACTION_MARGIN
		action_top = action_bottom - MOBILE_ACTION_BUTTON_HEIGHT
	var minimap_size: float = clampf(minf(safe_area.size.y * 0.26, safe_area.size.x * 0.15), MOBILE_MINIMAP_MIN_SIZE, MOBILE_MINIMAP_MAX_SIZE)
	var minimap_left: float = safe_pos.x + MOBILE_ACTION_MARGIN
	var minimap_bottom: float = -bottom_inset - MOBILE_ACTION_MARGIN
	var minimap_top: float = minimap_bottom - minimap_size
	var minimap_right: float = minimap_left + minimap_size
	var selection_has_commands: bool = _selection_has_commands()
	var unit_commands_visible: bool = _unit_command_container != null and _unit_command_container.visible
	var selection_zone_left: float = minimap_right + 12.0
	var selection_zone_right: float = viewport_size.x + bottom_right_left - (8.0 if side_count > 0 else 0.0)
	var selection_zone_width: float = maxf(220.0, selection_zone_right - selection_zone_left)
	var info_width: float = 48.0
	var selection_width: float = 124.0
	if selection_has_commands:
		selection_width = minf(selection_zone_width, MOBILE_SELECTION_COMMAND_WIDTH)
	if not _dock_collapsed and _train_buttons_container != null and _train_buttons_container.visible:
		# Both pages use the same viewport width, so opening or refreshing the
		# queue cannot clamp its scroll position while the shelf changes size.
		var page_width: float = _stable_production_page_width() + _production_width_correction
		info_width = 48.0
		var production_chrome: float = 48.0 + (16.0 if phone and _is_town_center_production_context() else 28.0) + 18.0
		info_width = clampf(selection_zone_width - page_width - production_chrome, 48.0, info_width)
		selection_width = minf(selection_zone_width, ceilf(info_width + page_width + 48.0 + (96.0 if phone else 112.0) - (DOCK_CHEVRON_ALLOWANCE if _is_town_center_production_context() else 0.0)))
	elif not _dock_collapsed and _research_container != null and _research_container.visible:
		selection_width = minf(selection_zone_width, 148.0 - DOCK_CHEVRON_ALLOWANCE + _production_row_width(_research_container))
	elif not _dock_collapsed and unit_commands_visible:
		var command_width: float = _production_row_width(_unit_command_container)
		# Keep every frequent action fully visible at scroll0, including Clear.
		# The identity column gives up spare width before any touch target does.
		info_width = 48.0
		selection_width = minf(selection_zone_width, ceilf(info_width + command_width + 100.0 - DOCK_CHEVRON_ALLOWANCE - 8.0))
	var selection_right: float = selection_zone_right
	var selection_left: float = selection_right - selection_width
	if _selection_kind == "building" and not _dock_collapsed and selection_has_commands:
		# A building's bar is anchored at its left edge (beside the minimap) and
		# grows rightward toward the rail: research tiles that appear or leave
		# (an age arrives, a tech completes) never move the portrait or the
		# recruitment tiles from under a repeating thumb.
		selection_left = selection_zone_left
		selection_right = selection_left + selection_width
	var selection_bottom: float = -bottom_inset - MOBILE_ACTION_MARGIN
	var selection_top: float = selection_bottom - dock_height
	var selection_rect := Rect2(Vector2(selection_left, viewport_size.y + selection_top), Vector2(selection_width, dock_height))
	var minimap_calc := Rect2(Vector2(minimap_left, viewport_size.y + minimap_top), Vector2(minimap_size, minimap_size))
	var action_rect := Rect2(Vector2(action_left, viewport_size.y + action_top), Vector2(action_width, MOBILE_ACTION_BUTTON_HEIGHT))
	var side_rect := Rect2(Vector2(viewport_size.x + bottom_right_left, viewport_size.y + bottom_right_top), Vector2(side_width, MOBILE_ACTION_BUTTON_HEIGHT))
	var action_visible: bool = action_button_count > 0
	var selection_visible: bool = _selection_context_active and not _placement_mode_active
	var minimap_action_overlap: bool = action_visible and not _placement_mode_active and minimap_calc.intersects(action_rect, true)
	var selection_action_overlap: bool = selection_visible and action_visible and selection_rect.intersects(action_rect, true)
	var selection_minimap_overlap: bool = selection_visible and minimap_calc.intersects(selection_rect, true)
	var selection_side_overlap: bool = selection_visible and side_count > 0 and side_rect.intersects(selection_rect, true)
	var side_action_overlap: bool = action_visible and side_count > 0 and not _placement_mode_active and side_rect.intersects(action_rect, true)
	return {
		"viewport_width": viewport_size.x, "viewport_height": viewport_size.y,
		"safe_top": safe_pos.y, "safe_left": safe_pos.x, "safe_right": right_inset, "safe_bottom": bottom_inset,
		"safe_width": safe_area.size.x, "safe_height": safe_area.size.y,
		"action_columns": action_columns, "action_rows": 1 if action_visible else 0,
		"button_width": button_width, "button_height": MOBILE_ACTION_BUTTON_HEIGHT,
		"action_left": action_left, "action_right": action_right, "action_top": action_top, "action_bottom": action_bottom,
		"minimap_left": minimap_left, "minimap_right": minimap_right, "minimap_top": minimap_top, "minimap_bottom": minimap_bottom,
		"selection_width": selection_width, "selection_height": dock_height, "selection_info_width": info_width,
		"selection_left": selection_left, "selection_right": selection_right, "selection_top": selection_top, "selection_bottom": selection_bottom,
		"side_button_width": side_button_width, "side_button_height": MOBILE_ACTION_BUTTON_HEIGHT,
		"bottom_right_top": bottom_right_top, "bottom_right_bottom": bottom_right_bottom, "bottom_right_left": bottom_right_left, "bottom_right_right": bottom_right_right,
		"central_world_left": selection_zone_left, "central_world_right": safe_end.x - 8.0,
		"central_world_top": safe_pos.y + MOBILE_TOP_RAIL_HEIGHT,
		"central_world_bottom": viewport_size.y + selection_top - 8.0,
		"central_world_width": safe_end.x - selection_zone_left - 8.0,
		"central_world_height": viewport_size.y + selection_top - 8.0 - safe_pos.y - MOBILE_TOP_RAIL_HEIGHT,
		"compact_labels": phone, "top_bar_compact": phone,
		"minimap_action_overlap": minimap_action_overlap, "selection_action_overlap": selection_action_overlap,
		"selection_minimap_overlap": selection_minimap_overlap, "selection_bottom_right_overlap": selection_side_overlap,
		"bottom_right_action_overlap": side_action_overlap, "action_game_controls_overlap": false,
		"layout_pass": _layout_metrics_pass(button_width, minimap_action_overlap, selection_action_overlap, side_action_overlap, selection_minimap_overlap, selection_side_overlap, false),
	}


func _selection_has_commands() -> bool:
	if _dock_collapsed: return false
	if _unit_command_container != null and _unit_command_container.visible and _unit_command_container.get_child_count() > 0:
		return true
	if queue_container != null and queue_container.visible and queue_container.get_child_count() > 0:
		return true
	if _train_buttons_container != null and _train_buttons_container.visible and _train_buttons_container.get_child_count() > 0:
		return true
	return _research_container != null and _research_container.visible and _research_container.get_child_count() > 0


func _production_row_width(row: HBoxContainer) -> float:
	if row == null:
		return 0.0
	var width: float = 0.0
	var count: int = 0
	for child: Control in row.get_children():
		if child.visible and not child.is_queued_for_deletion():
			# A card can render wider than its minimum (icon tiles grow to fit
			# their art); measuring only minimums clipped the row's last button.
			width += maxf(child.get_combined_minimum_size().x, child.size.x)
			count += 1
	return width + float(maxi(0, count - 1)) * float(row.get_theme_constant("separation"))


func _layout_metrics_pass(
	button_width: float,
	minimap_action_overlap: bool,
	selection_action_overlap: bool,
	bottom_right_action_overlap: bool,
	selection_minimap_overlap: bool,
	selection_bottom_right_overlap: bool,
	action_game_controls_overlap: bool
) -> bool:
	if button_width < MOBILE_ACTION_MIN_BUTTON_WIDTH:
		return false
	if MOBILE_ACTION_BUTTON_HEIGHT < 48.0:
		return false
	return (
		not minimap_action_overlap
		and not selection_action_overlap
		and not bottom_right_action_overlap
		and not selection_minimap_overlap
		and not selection_bottom_right_overlap
		and not action_game_controls_overlap
	)


func _refresh_mobile_layout_profiles() -> void:
	if OS.has_feature("production"):
		return
	mobile_layout_profiles.clear()
	for key in PHONE_LAYOUT_KEYS:
		var parts: PackedStringArray = key.split("x")
		if parts.size() != 2:
			continue
		var width: float = float(parts[0].to_int())
		var height: float = float(parts[1].to_int())
		var profile_metrics: Dictionary = _calculate_mobile_layout_metrics(
			Vector2(width, height),
			Rect2(Vector2.ZERO, Vector2(width, height)),
			4
		)
		mobile_layout_profiles[key] = profile_metrics


func _control_screen_position(control: Control) -> Vector2:
	var screen_pos := Vector2.ZERO
	var current: Node = control
	while current != null and current != self:
		if current is Control:
			screen_pos += (current as Control).position
		current = current.get_parent()
	return screen_pos


func _control_touch_diag(control: Control, role: String = "") -> Dictionary:
	if control == null or not control.is_inside_tree():
		return {}
	if control.is_queued_for_deletion():
		return {}
	var disabled: bool = false
	if control is BaseButton:
		disabled = (control as BaseButton).disabled
	var size: Vector2 = control.size
	var screen_pos: Vector2 = _control_screen_position(control)
	var render_transform: Transform2D = control.get_viewport().get_final_transform() * control.get_global_transform_with_canvas()
	var rendered_size: Vector2 = Vector2(render_transform.x.length() * size.x, render_transform.y.length() * size.y)
	var aspect_ratio: float = 0.0
	if size.y > 0.0:
		aspect_ratio = size.x / size.y
	return {
		"role": role,
		"path": String(control.get_path()),
		"name": control.name,
		"text": control.text if control is Button else "",
		"visible": control.is_visible_in_tree(),
		"disabled": disabled,
		"width": size.x,
		"height": size.y,
		"render_surface_width": rendered_size.x,
		"render_surface_height": rendered_size.y,
		"render_surface_position": render_transform.origin,
		"coordinate_space": "width/height are logical; render_surface fields include the viewport's actual final transform and still require native density or browser CSS mapping",
		"aspect_ratio": aspect_ratio,
		"x": screen_pos.x,
		"y": screen_pos.y,
		"min_width": control.custom_minimum_size.x,
		"min_height": control.custom_minimum_size.y,
	}


func _collect_button_diags(container: Control, role_prefix: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if container == null:
		return entries
	var index: int = 0
	for child in container.get_children():
		if child is Node and (child as Node).is_queued_for_deletion():
			continue
		if child is BaseButton:
			var entry: Dictionary = _control_touch_diag(child as Control, "%s_%d" % [role_prefix, index])
			if not entry.is_empty():
				entry["index"] = index
				entries.append(entry)
				index += 1
	return entries


func _refresh_touch_target_diagnostics() -> void:
	if OS.has_feature("production"):
		return
	# Layout refreshes are commonly deferred. A scene transition can win that
	# race, so do not inspect controls after this CanvasLayer leaves the tree.
	if not is_inside_tree():
		return
	var diag: Dictionary = {}
	diag["timestamp_ms"] = Time.get_ticks_msec()
	diag["build_menu_open"] = _build_menu_open
	diag["ui_modal_state"] = _ui_modal_state
	diag["build_button"] = _control_touch_diag(build_menu_button, "build_button")
	diag["age_up_button"] = _control_touch_diag(age_up_button, "age_up_button")
	diag["pause_button"] = _control_touch_diag(_pause_button, "pause_button")
	diag["speed_button"] = _control_touch_diag(_speed_button if is_instance_valid(_speed_button) else null, "speed_button")
	diag["guidance_dismiss_button"] = _control_touch_diag(_guidance_dismiss_button, "guidance_dismiss")
	diag["mobile_action_panel"] = _control_touch_diag(_mobile_action_panel, "mobile_action_panel")
	diag["placement_confirm_button"] = _control_touch_diag(_placement_confirm_button, "placement_confirm_button")
	diag["placement_find_space_button"] = _control_touch_diag(_placement_find_space_button, "placement_find_space_button")
	diag["placement_assisted_preview"] = _placement_assisted_preview
	diag["placement_preview_valid"] = _placement_preview_valid
	diag["placement_input_mode"] = "touch" if _placement_uses_touch else "mouse"
	diag["home_button"] = _control_touch_diag(get_base_navigation_button(), "home_button")
	if _strategy_overview:
		diag["strategy_rail"] = _collect_button_diags(_strategy_overview.rail, "strategy_rail")
		diag["strategy_surface"] = get_secondary_surface_name()
	diag["selection_context"] = _selection_kind
	diag["camera_zoom"] = _camera_zoom_current
	diag["match_population_limit"] = _match_population_limit
	diag["match_population_label"] = _match_population_label.text if _match_population_label else ""
	diag["advanced_command_buttons"] = _collect_button_diags(_advanced_command_container, "advanced_command")
	diag["placement_cancel_button"] = _control_touch_diag(_placement_cancel_button, "placement_cancel_button")
	if _placement_ghost_card != null and _placement_ghost_card.build_button != null:
		diag["placement_ghost_build_button"] = _control_touch_diag(_placement_ghost_card.build_button, "placement_ghost_build_button")
		diag["placement_ghost_cancel_button"] = _control_touch_diag(_placement_ghost_card.cancel_button, "placement_ghost_cancel_button")
	diag["mobile_action_buttons"] = _collect_button_diags(_mobile_action_strip, "mobile_action")
	diag["unit_command_buttons"] = _collect_button_diags(_unit_command_container, "unit_command")
	diag["queue_cancel_buttons"] = _collect_button_diags(queue_container, "queue_cancel")
	diag["queue_navigation"] = _control_touch_diag(_queue_navigation_button, "queue_navigation")
	diag["train_buttons"] = _collect_button_diags(_train_buttons_container, "train")
	diag["repeat_training_button"] = _control_touch_diag(_auto_queue_button, "repeat_training")
	diag["repeat_training_enabled"] = _auto_queue_button.button_pressed if _auto_queue_button else false
	diag["sacred_site_button"] = _control_touch_diag(_sacred_site_button, "sacred_site")
	diag["sacred_march"] = _control_touch_diag(_sacred_march, "sacred_march")
	diag["sacred_site_status"] = _sacred_site_label.text if _sacred_site_label else ""
	diag["research_buttons"] = _collect_button_diags(_research_container, "research")
	diag["minimap_bg"] = _control_touch_diag(minimap_bg, "minimap_bg")
	diag["minimap_rect"] = _control_touch_diag(minimap_rect, "minimap_rect")
	if _pause_overlay != null:
		var pause_menu: Control = _pause_overlay.get_node_or_null("PauseMenu")
		diag["pause_menu"] = _control_touch_diag(pause_menu, "pause_menu")
		var resume_btn: Control = _pause_overlay.get_node_or_null("PauseMenu/ResumeButton")
		var quit_btn: Control = _pause_overlay.get_node_or_null("PauseMenu/DepartureRow/QuitButton")
		diag["pause_menu_resume"] = _control_touch_diag(resume_btn, "pause_menu_resume")
		diag["pause_menu_quit"] = _control_touch_diag(quit_btn, "pause_menu_quit")
		diag["pause_menu_learning"] = _control_touch_diag(_match_learning_button, "pause_menu_learning")
	touch_target_diagnostics = diag


func _apply_top_bar_compact(compact: bool) -> void:
	if _match_population_label:
		_match_population_label.visible = false
	if _resource_node_legend:
		_resource_node_legend.visible = false
	top_bar.custom_minimum_size = Vector2(0, MOBILE_TOP_RAIL_HEIGHT)
	if compact == _top_bar_compact:
		return
	_top_bar_compact = compact
	top_bar_hbox.add_theme_constant_override("separation", 8 if compact else 14)
	age_label.visible = not compact
	var font_size: int = 14 if compact else 16
	for label in [food_label, wood_label, gold_label, pop_label, age_label, game_time_label]:
		label.add_theme_font_size_override("font_size", font_size)
	pop_label.add_theme_color_override("font_color", Color(0.97, 0.95, 0.9))
	age_label.add_theme_color_override("font_color", Color(0.97, 0.95, 0.9))
	game_time_label.add_theme_color_override("font_color", Color(0.97, 0.95, 0.9))
	_update_resource_display(_resource_values)
	update_population(_population_current, _population_cap)
	_update_age_display()


func set_primary_action(text: String, focus_target: String = "", unit_type: int = -1, building_type: int = -1, emphasis: bool = true) -> void:
	_primary_action_focus = focus_target
	_primary_action_unit_type = unit_type
	_primary_action_building_type = building_type
	set_progression_hint(text, emphasis)
	_refresh_primary_action_visuals()


func clear_primary_action() -> void:
	_primary_action_focus = ""
	_primary_action_unit_type = -1
	_primary_action_building_type = -1
	_refresh_primary_action_visuals()


func set_early_game_ui_state(active: bool) -> void:
	_early_game_ui_active = active
	_apply_context_actions(get_viewport().get_visible_rect().size)
	_refresh_score_visibility(get_viewport().get_visible_rect().size)
	if _guidance_dismiss_button:
		_guidance_dismiss_button.visible = active or _match_learning_active
	update_idle_villager_count(_last_idle_villager_count)
	update_military_count(_last_military_count)
	_refresh_primary_action_visuals()
	_refresh_touch_target_diagnostics()
	_queue_mobile_layout_refresh()


func set_match_learning_active(active: bool) -> void:
	_match_learning_active = active
	if _guidance_dismiss_button:
		_guidance_dismiss_button.visible = active or _early_game_ui_active
		_guidance_dismiss_button.tooltip_text = "Stop battle lessons" if active else "End guided opener"
	_refresh_match_learning_button()
	_queue_mobile_layout_refresh()


func set_guided_military_shortcuts_visible(visible: bool) -> void:
	_guided_military_shortcuts_visible = visible
	update_military_count(_last_military_count)
	_refresh_primary_action_visuals()
	_refresh_touch_target_diagnostics()


func set_pending_military_shortcut(pending: bool) -> void:
	_pending_military_shortcut = pending
	update_military_count(_last_military_count)
	_refresh_primary_action_visuals()
	_refresh_touch_target_diagnostics()


func set_progression_hint(text: String, emphasis: bool = false) -> void:
	if _progression_hint_label == null or _progression_hint_panel == null:
		return
	var trimmed: String = "Drag to select · Tap the selection icon to cancel" if _area_selection_armed else text.strip_edges()
	_progression_hint_label.text = trimmed
	_refresh_progression_hint_visibility()
	var color: Color = KingdomTheme.PARCHMENT
	if emphasis:
		color = KingdomTheme.TEAL
	_progression_hint_label.add_theme_color_override("font_color", color)
	var style: StyleBoxFlat = KingdomTheme.panel_style()
	style.border_color = KingdomTheme.AMBER if emphasis else KingdomTheme.BORDER
	style.set_border_width_all(2 if emphasis else 1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(3)
	_progression_hint_panel.add_theme_stylebox_override("panel", style)


func _refresh_progression_hint_visibility() -> void:
	if _progression_hint_panel == null or _progression_hint_label == null:
		return
	# Keep the current lesson while management owns the screen. Closing a card
	# restores the latest instruction without advancing or dismissing the guide.
	var show_hint: bool = not _progression_hint_label.text.is_empty() and _ui_modal_state == UIModalState.NONE and _secondary_surface == SecondarySurface.NONE
	if _progression_hint_panel.visible != show_hint:
		_progression_hint_panel.visible = show_hint
		_queue_mobile_layout_refresh()
		_refresh_placement_status_visibility()
	_refresh_advisory_hold()


func set_minimap_hint(text: String) -> void:
	if _minimap_hint_label == null:
		return
	_minimap_hint_label.text = text
	_minimap_hint_label.visible = text.strip_edges() != ""


func _refresh_primary_action_visuals() -> void:
	var pulse: float = 1.0 if bool(GameManager.get("reduced_motion")) or bool(GameManager.get("reduced_flashes")) else 0.88 + 0.12 * (0.5 + 0.5 * sin(_focus_pulse_time * 4.0))
	build_menu_button.modulate = Color.WHITE
	age_up_button.modulate = Color.WHITE
	if _pause_button:
		_pause_button.modulate = Color.WHITE
	if _idle_villager_button:
		_idle_villager_button.modulate = Color.WHITE
	if _select_military_button:
		_select_military_button.modulate = Color.WHITE
	if _find_army_button:
		_find_army_button.modulate = Color.WHITE
	if _placement_cancel_button:
		_placement_cancel_button.modulate = Color.WHITE
	if _placement_ghost_card != null and _placement_ghost_card.cancel_button != null:
		_placement_ghost_card.cancel_button.modulate = Color.WHITE
	if _minimap_hint_label:
		_minimap_hint_label.modulate = Color(1.0, 1.0, 1.0, 1.0 if bool(GameManager.get("reduced_motion")) or bool(GameManager.get("reduced_flashes")) else 0.82 + 0.18 * sin(_focus_pulse_time * 4.0))
	minimap_bg.color = KingdomTheme.INK_PANEL
	if _strategy_overview:
		_strategy_overview.set_attention(_primary_action_focus, pulse)

	if _primary_action_focus == "build_button":
		build_menu_button.modulate = Color(1.0, pulse, 0.62, 1.0)
	elif _primary_action_focus == "age_button":
		age_up_button.modulate = Color(1.0, pulse, 0.62, 1.0)
	elif _primary_action_focus == "pause_button" and _pause_button:
		_pause_button.modulate = Color(1.0, pulse, 0.62, 1.0)
	elif _primary_action_focus == "idle_button" and _idle_villager_button:
		_idle_villager_button.modulate = Color(1.0, pulse, 0.62, 1.0)
	elif _primary_action_focus == "military_button":
		if _select_military_button:
			_select_military_button.modulate = Color(1.0, pulse, 0.62, 1.0)
		if _find_army_button:
			_find_army_button.modulate = Color(1.0, pulse, 0.62, 1.0)
	elif _primary_action_focus == "placement_cancel" and _placement_cancel_button:
		_placement_cancel_button.modulate = Color(1.0, pulse, 0.62, 1.0)
		if _placement_ghost_card != null and _placement_ghost_card.cancel_button != null:
			_placement_ghost_card.cancel_button.modulate = Color(1.0, pulse, 0.62, 1.0)
	elif _primary_action_focus == "minimap":
		minimap_bg.color = Color(0.16, 0.13, 0.055, 0.92)

	if _train_buttons_container:
		for child in _train_buttons_container.get_children():
			if child is BaseButton:
				var btn: BaseButton = child as BaseButton
				btn.modulate = Color.WHITE
				if _primary_action_focus == "train_unit" and int(btn.get_meta("unit_type", -1)) == _primary_action_unit_type:
					btn.modulate = Color(1.0, pulse, 0.62, 1.0)


# --- Build menu ---

func is_build_menu_open() -> bool:
	return _build_menu_open


func is_placement_cancel_visible() -> bool:
	if _placement_ghost_card != null and _placement_ghost_card.is_cancel_visible():
		return true
	return _placement_cancel_button != null and _placement_cancel_button.is_visible_in_tree()


func close_build_menu() -> void:
	if _build_menu_open:
		_on_build_menu_pressed()


## I2: the Economy sheet's Build tile opens the same menu as the Build button.
func open_build_menu() -> void:
	if not _build_menu_open:
		_on_build_menu_pressed()


func dismiss_build_menu_for_placement() -> void:
	# Choosing a building changes from a modal menu to world placement.  This
	# must not emit build_menu_toggled(false), because the normal close path also
	# cancels placement in Main.  Keep the Build button ready to reopen the menu
	# while the dedicated bottom-bar Cancel button represents placement state.
	_build_menu_open = false
	build_menu_button.text = "Build"
	if _ui_modal_state == UIModalState.BUILD_MENU:
		set_ui_modal_state(UIModalState.NONE)
	_refresh_touch_target_diagnostics()


# --- Resource display ---

func _on_resources_changed(player_id: int, _resource_type: String, _new_amount: int) -> void:
	if player_id != 0:
		return
	var rm: Node = _get_resource_manager()
	if rm:
		var resources: Dictionary = rm.get_all_resources(player_id)
		# Main also refreshes the bar on the same signal; one update per change.
		if resources != _resource_values:
			_update_resource_display(resources)


func _update_resource_display(resources: Dictionary) -> void:
	_resource_values = resources.duplicate(true)
	var food: int = int(resources.get("food", 0))
	var wood: int = int(resources.get("wood", 0))
	var gold: int = int(resources.get("gold", 0))
	var names: PackedStringArray = ["Food", "Wood", "Gold"]
	var values: Array[int] = [food, wood, gold]
	var labels: Array[Label] = [food_label, wood_label, gold_label]
	for index: int in 3:
		labels[index].text = _compact_resource_amount(values[index])
		labels[index].tooltip_text = "%s: %d" % [names[index], values[index]]
		labels[index].accessibility_name = labels[index].tooltip_text
	_resource_labels_abbreviated = true
	update_population(_population_current, _population_cap)
	_update_age_display()


func _compact_resource_amount(value: int) -> String:
	if not _top_bar_compact or value < 10000:
		return str(value)
	if value >= 1000000:
		return "%.1fM" % (float(value) / 1000000.0)
	if value >= 100000:
		return "%dk" % (value / 1000)
	return "%.1fk" % (float(value) / 1000.0)


func update_population(current: int, cap: int) -> void:
	_population_current = current
	_population_cap = cap
	pop_label.text = "%d/%d" % [current, cap]
	pop_label.tooltip_text = str(_population_information().get("body", ""))
	pop_label.accessibility_name = pop_label.tooltip_text
	var population_color: Color = KingdomTheme.RUST if current >= cap else (KingdomTheme.AMBER if cap - current <= 2 else KingdomTheme.PARCHMENT)
	pop_label.add_theme_color_override("font_color", population_color)
	var population_chip: Control = _resource_chips.get("population")
	if population_chip != null:
		(population_chip.get_node("ResourceIcon") as TextureRect).modulate = population_color
	# The age lives on the top bar's age chip (its numeral, ring and hold info),
	# so the population chip carries only housing.
	if _top_bar_compact:
		pop_label.add_theme_font_size_override("font_size", 12 if _resource_grid_compact else 14)


func _population_information() -> Dictionary:
	var gm: Node = _get_game_manager()
	var player: Dictionary = gm.players.get(0, {}) if gm != null else {}
	var living: int = int(player.get("population", _population_current))
	var reserved: int = maxi(0, _population_current - living)
	var limit: int = gm.get_player_population_limit(0) if gm != null else _match_population_limit
	var lines: PackedStringArray = ["Population: %d of %d housing" % [_population_current, _population_cap], "%d living · %d paid in queues" % [living, reserved], "Match maximum: %d per player" % limit]
	if _population_current >= _population_cap:
		if _population_cap < limit:
			lines.append("Housing full. Build a House to add room.")
		else:
			lines.append("Match population limit reached. More Houses cannot raise this limit.")
			if limit < SkirmishData.POPULATION_OPTIONS.max():
				lines.append("For a larger next match, choose More options in game setup.")
		if living < _population_cap:
			lines.append("Cancel a paid unit in Queue to free its reserved room.")
		elif _population_cap >= limit:
			lines.append("A living unit must leave before another can train.")
	else:
		lines.append("%d room available. Queued units reserve room immediately." % (_population_cap - _population_current))
	return {"title": "Population & housing", "body": "\n".join(lines)}


# --- Age display ---

func refresh_match_state() -> void:
	# Children become ready before Main resets the previous match's players.
	# Main calls this again after initialization and starting population setup.
	# A solo restore installs its receipts after strategy setup. Baseline the
	# next sample here so loading that history never announces a new casualty.
	_counter_loss_peak = -1
	_retire_counter_offer()
	_update_age_display()
	var gm: Node = _get_game_manager()
	if gm:
		set_match_population_limit(gm.get_player_population_limit(0))
		var player: Dictionary = gm.players.get(0, {})
		update_population(gm.get_committed_population(0), int(player.get("population_cap", 0)))
		game_time_label.text = gm.get_formatted_time()
	var rm: Node = _get_resource_manager()
	if rm:
		_update_resource_display(rm.get_all_resources(0))
	_queue_mobile_layout_refresh()


func _on_age_advanced(_player_id: int, _new_age: int) -> void:
	_update_age_display()
	update_population(_population_current, _population_cap)


const AGE_CHIP_RING := preload("res://scripts/ui/age_chip_ring.gd")
const AGE_NUMERALS: Array[String] = ["I", "II", "III", "IV"]
const AGE_CHIP_SIZE := Vector2(48, 48)


func _age_numeral(age: int) -> String:
	return AGE_NUMERALS[clampi(age, 1, AGE_NUMERALS.size()) - 1]


func _style_age_chip() -> void:
	## The top bar's age chip: the next age's numeral inside a ring that fills
	## as its cost is banked (gold once a tap would start it), then tracks the
	## running age-up. Tap advances or says what is missing; hold explains.
	age_up_button.custom_minimum_size = AGE_CHIP_SIZE
	age_up_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	age_up_button.focus_mode = Control.FOCUS_NONE
	age_up_button.icon = null
	age_up_button.clip_text = false
	age_up_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	age_up_button.add_theme_font_override("font", KingdomTheme.FONT_HEADING)
	age_up_button.add_theme_font_size_override("font_size", 15)
	var clear := StyleBoxEmpty.new()
	for state: String in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		age_up_button.add_theme_stylebox_override(state, clear)
	if age_up_button.get_node_or_null("AgeRing") == null:
		var ring: Control = AGE_CHIP_RING.new()
		age_up_button.add_child(ring)
		ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _paint_age_chip(numeral: String, progress: float, ring_color: Color, text_color: Color) -> void:
	age_up_button.text = numeral
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		age_up_button.add_theme_color_override(key, text_color)
	var ring: Control = age_up_button.get_node_or_null("AgeRing") as Control
	if ring != null:
		ring.set("progress", progress)
		ring.set("color", ring_color)
		ring.set("fill", Color(KingdomTheme.GOLD, 0.22) if ring_color == KingdomTheme.GOLD and progress >= 1.0 else Color(KingdomTheme.INK, 0.94))


func _update_age_display() -> void:
	var gm: Node = _get_game_manager()
	if gm == null:
		age_label.text = "Dark Age"
		return
	var age: int = gm.get_player_age(0)
	age_label.text = gm.get_age_name(age)
	var cost: Dictionary = gm.get_age_up_cost(0, age + 1)
	var advancing: Dictionary = gm.get_age_up_state(0)
	if advancing.is_empty() != _age_up_was_idle:
		_age_up_was_idle = advancing.is_empty()
		_queue_mobile_layout_refresh()
	# Never disabled for a shortfall: a tap explains what is missing instead.
	age_up_button.disabled = _ui_modal_state != UIModalState.NONE
	age_up_button.set_meta("age_chip_ready", false)
	age_up_button.set_meta("age_chip_affordable", false)
	if not advancing.is_empty():
		# Timed age-up in progress: the ring is the research meter and a tap
		# jumps to the Town Center (cancel there, full refund).
		var seconds_left: int = ceili(float(advancing["duration"]) * (1.0 - float(advancing["progress"])))
		_paint_age_chip(_age_numeral(int(advancing["target_age"])), float(advancing["progress"]), KingdomTheme.TEAL, KingdomTheme.TEAL)
		age_up_button.tooltip_text = "Advancing to %s: %d s left.\nTap to view the Town Center. Tap its age card to cancel for a full refund." % [gm.get_age_name(int(advancing["target_age"])), seconds_left]
	elif not cost.is_empty():
		var rm: Node = _get_resource_manager()
		var stock: Dictionary = rm.get_all_resources(0) if rm else {}
		var readiness: float = 1.0
		for resource: String in cost:
			if float(cost[resource]) > 0:
				readiness = minf(readiness, float(stock.get(resource, 0)) / float(cost[resource]))
		var ready: bool = str(gm.get_age_up_failure_reason(0)) == ""
		age_up_button.set_meta("age_chip_ready", ready)
		age_up_button.set_meta("age_chip_affordable", rm != null and rm.can_afford(0, cost))
		_paint_age_chip(_age_numeral(age + 1), clampf(readiness, 0.0, 1.0), KingdomTheme.GOLD if ready else Color(KingdomTheme.GOLD, 0.55), KingdomTheme.GOLD if ready else KingdomTheme.PARCHMENT)
		age_up_button.tooltip_text = "%s\nNow: %s" % [_get_age_up_preview(age + 1), gm.get_age_name(age)]
	else:
		_paint_age_chip(_age_numeral(age), 1.0, KingdomTheme.BORDER, KingdomTheme.MUTED)
		age_up_button.tooltip_text = "%s: the final age" % gm.get_age_name(age)
		age_up_button.disabled = true
	age_up_button.accessibility_name = age_up_button.tooltip_text


var _age_up_was_idle: bool = true
var _age_refresh_elapsed: float = 0.0


func refresh_age_display() -> void:
	_update_age_display()


func _get_age_up_preview(next_age: int) -> String:
	var gm: Node = _get_game_manager()
	var age_name: String = gm.get_age_name(next_age) if gm else "Age %d" % next_age
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Advance to %s" % age_name)
	if gm:
		var cost: Dictionary = gm.get_age_up_cost(0, next_age)
		lines.append("%d food · %d gold" % [int(cost.get("food", 0)), int(cost.get("gold", 0))])
		var rm: Node = _get_resource_manager()
		if rm:
			var missing: Dictionary = rm.get_missing_resources(0, cost)
			if missing.is_empty():
				lines.append("Ready to advance")
			else:
				lines.append("Need +%d food · +%d gold" % [int(missing.get("food", 0)), int(missing.get("gold", 0))])
	lines.append("")
	if gm:
		var requirement: String = TechData.describe_age_requirement(next_age)
		if not requirement.is_empty():
			lines.append("%s (%s)" % [requirement, "ready" if gm.is_age_requirement_met(0, next_age) else "missing"])
	lines.append("Takes %d seconds in your Town Center. Villager training continues. Cancel there for a full refund. Unlocks buildings, recruitment and research." % ceili(TechData.get_research_time(TechData.age_research_id(next_age))))
	# Find buildings that unlock at this age
	var new_buildings: PackedStringArray = PackedStringArray()
	for key in BuildingData.BUILDINGS:
		var data: Dictionary = BuildingData.BUILDINGS[key]
		if data["age_required"] == next_age:
			new_buildings.append(data["name"])
	if new_buildings.size() > 0:
		lines.append("Unlocks buildings:")
		for b_name in new_buildings:
			lines.append("  + %s" % b_name)
	# The starting Town Center already recruits Villagers and Scouts. Feudal
	# unlocks extra Town Centers, not those opening units a second time.
	var available_units: Array = []
	for key in BuildingData.BUILDINGS:
		var data: Dictionary = BuildingData.BUILDINGS[key]
		if int(data["age_required"]) < next_age or key == BuildingData.BuildingType.TOWN_CENTER:
			for unit_type: int in data["can_train"]:
				if unit_type not in available_units:
					available_units.append(unit_type)
	# Find units that become available via new buildings.
	var new_units: PackedStringArray = PackedStringArray()
	for key in BuildingData.BUILDINGS:
		var data: Dictionary = BuildingData.BUILDINGS[key]
		if data["age_required"] == next_age:
			for ut in data["can_train"]:
				var u_name: String = UnitData.get_unit_name(ut, 0)
				if ut not in available_units and u_name not in new_units:
					new_units.append(u_name)
	if new_units.size() > 0:
		lines.append("New recruitment (build its producer first):")
		for u_name in new_units:
			lines.append("  + %s" % u_name)
	return "\n".join(lines)


func _age_up_information() -> Dictionary:
	var gm: Node = _get_game_manager()
	if gm == null or gm.get_player_age(0) >= gm.MAX_AGE:
		return {"title": "Age Up", "body": "You have reached the highest age."}
	return {"title": "Age Up", "body": _get_age_up_preview(gm.get_player_age(0) + 1) + "\nThe ring fills as you bank the cost and turns gold when one tap would start it; while it runs, it shows research progress and a tap jumps to the Town Center. Hold for costs and unlocks."}


func _on_game_state_changed(new_state: int) -> void:
	var gm: Node = _get_game_manager()
	if gm and new_state in [gm.GameState.GAME_OVER, gm.GameState.MENU]:
		_sacred_march.retire()
		_retire_counter_offer()
		close_secondary_surface()
		_cancel_hud_holds("match ended")
		return
	if gm and new_state == gm.GameState.PAUSED:
		set_ui_modal_state(UIModalState.PAUSE_MENU)
	elif _ui_modal_state == UIModalState.PAUSE_MENU:
		set_ui_modal_state(UIModalState.NONE)


# --- Selection panel ---

var _selection_unit_owner: int = 0


func show_unit_selection(unit_name: String, current_hp: int, max_hp: int, action_text: String, count: int = 1, unit_stats: Dictionary = {}) -> void:
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		return
	# Main refreshes selected units every 0.5 seconds. Keep the existing
	# command row alive during a unit refresh so a held GUI tap can release.
	# configure_unit_commands() applies the current selection's authority.
	if _selection_kind != "unit":
		_hide_unit_commands()
	_selection_context_active = true
	_selection_kind = "unit"
	_selection_badge = str(count) if count > 1 else ""
	selection_panel.visible = not _placement_mode_active and _ui_modal_state != UIModalState.BUILD_MENU
	if count > 1 and unit_name in ["Army", "Units"]:
		selection_name.text = "%s · %d" % [unit_name, count]
	elif count > 1:
		selection_name.text = "%dx %s" % [count, unit_name]
	else:
		selection_name.text = unit_name
	_selection_full_name = selection_name.text
	if count > 1:
		var health_percent: int = roundi(float(current_hp) / maxf(1.0, float(max_hp)) * 100.0)
		_set_selection_meter(current_hp, max_hp, "HP %d%%" % health_percent, "Combined health %d / %d across %d selected units" % [current_hp, max_hp, count])
	else:
		_set_selection_meter(current_hp, max_hp, "HP %d / %d" % [current_hp, max_hp], "Health %d / %d" % [current_hp, max_hp])
	_update_hp_bar_color(current_hp, max_hp)
	_selection_action_text = action_text.capitalize()
	_selection_cargo_text = ""
	if int(unit_stats.get("cargo_amount", 0)) > 0:
		_selection_cargo_text = "%s %d/%d" % [str(unit_stats.get("cargo_resource", "mixed")).capitalize(), int(unit_stats["cargo_amount"]), int(unit_stats.get("cargo_capacity", 0))]
	_selection_role_text = ""
	_selection_unit_owner = int(unit_stats.get("player_owner", 0))
	_selection_selected_fighters = maxi(0, int(unit_stats.get("selected_fighters", 0))) if _selection_unit_owner == 0 else 0
	_fall_back_home_id = int(unit_stats.get("fall_back_home_id", 0)) if _selection_selected_fighters == count else 0
	_set_sacred_army_count(count if _selection_selected_fighters == count else 0)
	update_wounded_selection(unit_stats.get("wounded_ids", PackedInt64Array()))
	_selection_marching_fighters = clampi(int(unit_stats.get("marching_fighters", 0)), 0, _selection_selected_fighters)
	_selection_role_counts = unit_stats.get("role_counts", {}).duplicate()
	_selection_roster.clear()
	for role_type: int in _selection_role_counts:
		if UnitData.UNITS.has(role_type) and int(_selection_role_counts[role_type]) > 0:
			_selection_roster.append(role_type)
	# Rank the summary by count. Buttons keep the initial rank until reselection.
	_selection_roster.sort_custom(func(a: int, b: int) -> bool:
		var a_count: int = int(_selection_role_counts[a])
		var b_count: int = int(_selection_role_counts[b])
		return a_count > b_count if a_count != b_count else a < b)
	var selected_type: int = int(unit_stats.get("unit_type", -1))
	if selected_type < 0:
		for candidate_type: int in UnitData.UNITS:
			if UnitData.get_unit_name(candidate_type, _selection_unit_owner) == unit_name:
				selected_type = candidate_type
				break
	if unit_stats.has("role_counts"):
		selected_type = -1
	_selection_uniform_type = selected_type
	_selection_portrait = load(UnitData.get_unit_icon_path(selected_type, _selection_unit_owner)) if selected_type >= 0 else CommandIcons.get_icon("army")
	_selection_is_worker = selected_type == UnitData.UnitType.VILLAGER
	_selection_is_scout = selected_type == UnitData.UnitType.SCOUT
	if selected_type >= 0:
		var counter: String = UnitData.get_unit_counter_name(selected_type, _selection_unit_owner)
		_selection_role_text = "Bonus: " + counter if not counter.is_empty() else ""
		if _selection_is_scout:
			_selection_role_text = "Unarmed scout"
	_selection_unit_information = _unit_selection_information(selected_type, unit_stats, count)
	selection_name.tooltip_text = _selection_full_name + "\n" + _selection_unit_information
	selection_details.tooltip_text = _selection_unit_information
	_refresh_unit_selection_details()
	_sync_selection_type_chips(count, unit_stats.get("army_slots", []))
	queue_container.visible = false
	_last_queue_items = []
	_queue_counts_by_unit.clear()
	_selected_building_ref = null
	if _train_buttons_container:
		_train_buttons_container.visible = false
	if _research_container:
		_research_container.visible = false
	_queue_mobile_layout_refresh()


func show_building_selection(building_name: String, current_hp: int, max_hp: int, queue_items: Array, trainable_units: Array = [], building_ref: Node2D = null) -> void:
	var restore_queue_view: bool = _selected_building_ref == building_ref and command_scroll.scroll_horizontal > maxi(1, int(queue_container.position.x * 0.5))
	var queue_view_offset: int = maxi(0, command_scroll.scroll_horizontal - int(queue_container.position.x))
	_queue_view_requested = restore_queue_view
	_queue_view_offset = queue_view_offset if restore_queue_view else 0
	_close_advanced_commands()
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		return
	_hide_unit_commands()
	_selection_context_active = true
	_selection_kind = "building"
	_selection_badge = ""
	_selection_is_worker = false
	selection_panel.visible = not _placement_mode_active and _ui_modal_state != UIModalState.BUILD_MENU
	selection_name.text = building_name
	_selection_full_name = building_name
	_selection_portrait = load(BuildingBase.get_sprite_texture_path(building_ref.building_type, building_ref.player_owner)) if is_instance_valid(building_ref) else CommandIcons.get_icon("base")
	_set_selection_meter(current_hp, max_hp, "HP %d / %d" % [current_hp, max_hp], "Health %d / %d" % [current_hp, max_hp])
	_update_hp_bar_color(current_hp, max_hp)
	if is_instance_valid(building_ref) and building_ref is BuildingBase and (building_ref as BuildingBase).state == BuildingBase.State.CONSTRUCTING:
		var foundation := building_ref as BuildingBase
		var progress: int = clampi(int(foundation.build_progress * 100.0), 0, 100)
		if foundation.player_owner == 0:
			_selection_badge = "%d%%" % progress
		_set_selection_meter(progress, 100, "Build %d%%" % progress, "Construction %d%%\nHealth %d / %d" % [progress, current_hp, max_hp])
		_set_selection_meter_color(KingdomTheme.GOLD)
	# Show building details
	var detail_parts: PackedStringArray = PackedStringArray()
	if building_ref and is_instance_valid(building_ref) and building_ref is BuildingBase:
		var b: BuildingBase = building_ref as BuildingBase
		var stats: Dictionary = BuildingData.BUILDINGS.get(b.building_type, {})
		if stats.get("pop_provided", 0) > 0:
			detail_parts.append("+%d pop" % stats["pop_provided"])
		var drop_off: Array = stats.get("drop_off", [])
		if drop_off.size() > 0:
			detail_parts.append("Drop-off: %s" % ", ".join(PackedStringArray(drop_off)))
		if stats.get("attack_damage", 0) > 0:
			detail_parts.append("Atk:%d Rng:%d" % [stats["attack_damage"], stats.get("attack_range", 0)])
		if b.state == BuildingBase.State.CONSTRUCTING:
			detail_parts.append("Under construction...")
		if b.provides_food:
			detail_parts.append("Unlimited food · 1 worker")
		if b.rally_resource_instance_id > 0:
			detail_parts.append("Villager rally: gather %s" % b.rally_resource_type)
	selection_name.tooltip_text = "%s\n%s" % [building_name, " | ".join(detail_parts)]
	selection_details.tooltip_text = " | ".join(detail_parts)
	selection_details.text = _building_purpose(building_ref)
	# A new producer always starts at recruitment. Live updates of the same
	# producer preserve the player's queue inspection position.
	if _selected_building_ref != building_ref:
		_row_page = 0
		_row_capacity_planned = -1.0
		CommandRow.disarm_cancel()
		_queue_view_requested = false
		_queue_view_offset = 0
		_queue_navigation_revision += 1
		command_scroll.scroll_horizontal = 0
	_selected_building_ref = building_ref
	var has_command_authority: bool = _is_human_owned_building(building_ref)
	var visible_queue: Array = queue_items if has_command_authority else []
	var visible_trainable: Array = trainable_units if has_command_authority else []
	_last_queue_items = visible_queue.duplicate(true)
	if _is_human_owned_building(building_ref):
		for item: Dictionary in visible_queue:
			if bool(item.get("is_training", false)):
				# Production owns the existing two-line summary while active. Appending
				# a third line to a building description hid it on small phones.
				var progress: float = float(item.get("progress", 0.0))
				var unit_type: int = int(item.get("unit_type", -1))
				var remaining: int = ceili(float(UnitData.get_unit_stats(unit_type, 0).get("build_time", 15.0)) * (1.0 - progress))
				selection_details.text = "%s %d%%\n%ds · %d waiting" % [str(item.get("name", "Training")), int(progress * 100.0), remaining, maxi(0, visible_queue.size() - 1)]
				break
	_update_queue_display(visible_queue)
	_update_train_buttons(visible_trainable)
	_update_research_buttons(building_ref if has_command_authority else null)
	_queue_mobile_layout_refresh()
	if restore_queue_view:
		call_deferred("_restore_producer_queue_view", building_ref, queue_view_offset, _queue_navigation_revision)


func _is_human_owned_building(building_ref: Node2D) -> bool:
	return (
		building_ref != null
		and is_instance_valid(building_ref)
		and building_ref is BuildingBase
		and (building_ref as BuildingBase).player_owner == 0
	)


func show_resource_info(type_name: String, remaining: int, total: int, pct: int) -> void:
	_close_advanced_commands()
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		return
	_hide_unit_commands()
	_selection_context_active = true
	_selection_kind = "resource"
	_selection_badge = ""
	_selection_portrait = CommandIcons.get_icon(type_name.to_lower())
	_selection_is_worker = false
	selection_panel.visible = not _placement_mode_active and _ui_modal_state != UIModalState.BUILD_MENU
	selection_name.text = "%s Resource" % type_name
	_selection_full_name = selection_name.text
	_set_selection_meter(remaining, total, "Stock %d%%" % pct, "%s stock: %d / %d (%d%% remaining)" % [type_name, remaining, total, pct])
	_set_selection_meter_color(RESOURCE_COLORS.get(type_name.to_lower(), KingdomTheme.TEAL))
	selection_details.text = "%d / %d\n%d%% remaining" % [remaining, total, pct]
	queue_container.visible = false
	_last_queue_items = []
	_queue_counts_by_unit.clear()
	_selected_building_ref = null
	if _train_buttons_container:
		_train_buttons_container.visible = false
	if _research_container:
		_research_container.visible = false
	_queue_mobile_layout_refresh()


func _update_selection_name_layout(available_width: float) -> void:
	if _selection_full_name.is_empty():
		return
	selection_name.text = _selection_full_name
	if _selection_info_button != null:
		# Full names remain available through the labeled summary Info target.
		return
	var font: Font = selection_name.get_theme_font("font")
	var font_size: int = selection_name.get_theme_font_size("font_size")
	if font.get_string_size(selection_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > available_width:
		var split_index: int = _selection_full_name.rfind(" ")
		if split_index > 0:
			selection_name.text = _selection_full_name.left(split_index) + "\n" + _selection_full_name.substr(split_index + 1)


func _refresh_unit_selection_details() -> void:
	if _selection_kind != "unit":
		return
	var action: String = _selection_action_text
	if _unit_command_mode == "move":
		action = "Tap to move"
	elif _unit_command_mode == "attack_move":
		action = "Tap attack-move"
	elif _unit_command_mode == "patrol":
		action = "Tap to patrol"
	if _selection_marching_fighters > 0 and _unit_command_mode not in ["move", "attack_move", "patrol"]:
		# The existing two lines must fit even the96px identity column. Full
		# explanation and composition stay available through the Info control.
		selection_details.text = "Marching\ntogether" if _selection_selected_fighters == 1 else "Group march\n%d/%d fighters" % [_selection_marching_fighters, _selection_selected_fighters]
		return
	if not _selection_roster.is_empty():
		# Main supplies a composition, not a shared order/stat, for mixed units.
		# Use the two existing lines; the Info target keeps every role accessible.
		if _unit_command_mode in ["move", "attack_move", "patrol"]:
			selection_details.text = action + "\n%d types · Info" % _selection_roster.size()
		else:
			var first: int = _selection_roster[0]
			var first_line: String = _compact_roster_entry(first)
			var second_line: String = ""
			if _selection_roster.size() == 2:
				second_line = _compact_roster_entry(_selection_roster[1])
			elif _selection_roster.size() > 2:
				second_line = "+%d other types" % (_selection_roster.size() - 1)
			selection_details.text = first_line + ("\n" + second_line if not second_line.is_empty() else "")
		return
	# Cargo is useful worker information, but fits its own complete line.
	var cargo_start: int = action.find(" (")
	if not _selection_cargo_text.is_empty() and _selection_is_worker:
		selection_details.text = action + "\nCargo " + _selection_cargo_text
	elif cargo_start >= 0 and _selection_role_text.is_empty():
		selection_details.text = action.left(cargo_start) + "\nCargo " + action.substr(cargo_start + 2).trim_suffix(")")
	else:
		selection_details.text = action + ("\n" + _selection_role_text if not _selection_role_text.is_empty() else "")


# --- Selection type chips (workstream F) ---------------------------------
# A mixed own selection is summarised by type, never one card per unit: one
# chip per unit type with its count, sitting just above the selection panel.
# Tapping a chip narrows the selection to that type; the chip then stays under
# the finger for two seconds, and a second tap selects that type map-wide.
const SELECTION_TYPE_CHIP_SIZE := Vector2(60.0, 48.0)
const SELECTION_TYPE_CHIP_GAP := 4.0
const SELECTION_TYPE_CHIP_GRACE_MSEC := 2000
var _selection_type_chips: Control = null
var _selection_chip_roles: Array[int] = []
var _selection_chip_drags: Dictionary[int, ATTACK_DRAG] = {}
var _selection_chip_narrowing := false
var _selection_chip_grace_type: int = -1
var _selection_chip_grace_until: int = 0
var _selection_uniform_type: int = -1


func _reset_selection_type_chips() -> void:
	# A chip tap synchronously replaces the selection through Main. That one
	# replacement keeps its original targets for the follow-up tap.
	if _selection_chip_narrowing:
		return
	_selection_chip_grace_type = -1
	_selection_chip_roles.clear()
	for drag: ATTACK_DRAG in _selection_chip_drags.values():
		_hold_components.erase(drag)
		drag.detach()
	_selection_chip_drags.clear()
	if _selection_type_chips != null:
		_selection_type_chips.hide()
		_selection_type_chips.get_parent().remove_child(_selection_type_chips)
		_selection_type_chips.queue_free()
		_selection_type_chips = null


func get_army_chip_slots() -> Array[int]:
	if _sacred_army_count <= 0 or _selection_roster.size() < 2:
		return []
	return _selection_chip_roles.duplicate()


func _build_selection_type_chips(army_slots: Array) -> void:
	# The row is right-aligned. Prepend new types in rank order and keep
	# every old slot, including gaps from losses, at its distance from the right.
	_selection_chip_roles.clear()
	for role: int in _selection_roster:
		if role not in army_slots:
			_selection_chip_roles.append(role)
	_selection_chip_roles.append_array(army_slots)
	_selection_type_chips = Control.new()
	_selection_type_chips.name = "SelectionTypeChips"
	_selection_type_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_panel.get_parent().add_child(_selection_type_chips)
	var stride := SELECTION_TYPE_CHIP_SIZE.x + SELECTION_TYPE_CHIP_GAP
	_selection_type_chips.custom_minimum_size = Vector2(stride * _selection_chip_roles.size() - SELECTION_TYPE_CHIP_GAP, SELECTION_TYPE_CHIP_SIZE.y)
	_selection_type_chips.reset_size()
	for role_type: int in _selection_chip_roles:
		var chip := Button.new()
		chip.name = "TypeChip%d" % role_type
		chip.custom_minimum_size = SELECTION_TYPE_CHIP_SIZE
		chip.focus_mode = Control.FOCUS_NONE
		chip.icon = load(UnitData.get_unit_icon_path(role_type, _selection_unit_owner))
		chip.expand_icon = true
		chip.clip_text = true
		chip.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
		chip.add_theme_constant_override("h_separation", 2)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var style: StyleBox = KingdomTheme.button_style("secondary", state)
			style.set_content_margin(SIDE_LEFT, 4.0)
			style.set_content_margin(SIDE_RIGHT, 4.0)
			chip.add_theme_stylebox_override(state, style)
		chip.position.x = _selection_type_chips.get_child_count() * stride
		_selection_type_chips.add_child(chip)
		if role_type not in _selection_roster:
			continue
		chip.pressed.connect(_on_selection_type_chip_pressed.bind(role_type))
		chip.button_down.connect(func() -> void: world_gesture_cancel_requested.emit())
		if role_type == UnitData.UnitType.SCOUT or (role_type != UnitData.UnitType.VILLAGER and UnitData.UNITS[role_type].damage > 0):
			var selection := get_node_or_null("../GameMap/SelectionManager") as SelectionManager
			var drag := ATTACK_DRAG.new(chip, selection, _unit_drag_revision, get_hold_safe_rect, _portrait_drop_allowed, role_type)
			_selection_chip_drags[role_type] = drag
			add_child(drag)
			register_hold_component(drag)


func _sync_selection_type_chips(count: int, army_slots: Array) -> void:
	if _selection_unit_owner != 0:
		_reset_selection_type_chips()
		return
	if _selection_roster.size() >= 2:
		if _selection_type_chips == null:
			_build_selection_type_chips(army_slots)
	elif _selection_uniform_type != _selection_chip_grace_type or _selection_type_chips == null:
		_reset_selection_type_chips()
		return
	for index: int in _selection_chip_roles.size():
		var role: int = _selection_chip_roles[index]
		var chip := _selection_type_chips.get_child(index) as Button
		var amount := count if role == _selection_uniform_type else int(_selection_role_counts.get(role, 0))
		chip.disabled = amount == 0
		chip.visible = amount > 0
		var draggable := _selection_chip_drags.has(role) and _selection_roster.size() >= 2
		if amount == 0 or (chip.text == "×%d" % amount and chip.get_meta("draggable", false) == draggable):
			continue
		chip.set_meta("draggable", draggable)
		chip.text = "×%d" % amount
		# Reserve every digit first. Only the artwork gives up space when a
		# count grows, so the same finger still lands on the same group.
		var font_size := 13 if amount >= 100 else 14
		chip.add_theme_font_size_override("font_size", font_size)
		var text_width := chip.get_theme_font("font").get_string_size(chip.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var usable := SELECTION_TYPE_CHIP_SIZE.x - chip.get_theme_stylebox("normal").get_minimum_size().x
		var icon_room := floori(usable - chip.get_theme_constant("h_separation") - text_width) - 2
		chip.add_theme_constant_override("icon_max_width", clampi(icon_room, 1, 26))
		var unit_name := UnitData.get_unit_name(role, _selection_unit_owner)
		chip.tooltip_text = "Select only the %d %s. Double-tap for every %s on the map." % [amount, unit_name, unit_name]
		if draggable:
			chip.tooltip_text += " Drag onto the field to move only this group."
		chip.accessibility_name = chip.tooltip_text
	_refresh_selection_type_chips()


func _refresh_selection_type_chips() -> void:
	if _selection_type_chips == null:
		return
	var available := _selection_kind == "unit" and selection_panel.visible and _ui_modal_state == UIModalState.NONE \
		and _unit_command_mode not in ["move", "attack_move", "patrol"] and _secondary_surface in [SecondarySurface.NONE, SecondarySurface.RECRUIT]
	if not available or (_secondary_surface == SecondarySurface.RECRUIT and _strategy_overview.field_recruit_raised):
		_selection_type_chips.hide()
		return
	var safe := get_world_safe_rect()
	var right := safe.end.x - 4.0
	if _strategy_overview != null and _strategy_overview.rail.is_visible_in_tree():
		right = minf(right, _strategy_overview.rail.global_position.x - 6.0)
	var origin := Vector2(right, selection_panel.global_position.y - 4.0) - _selection_type_chips.size
	if origin.x < safe.position.x:
		origin.x = safe.position.x + 4.0
		if _strategy_overview != null:
			origin.y = minf(origin.y, _strategy_overview.rail.global_position.y - _selection_type_chips.size.y - 4.0)
	if minimap_bg.is_visible_in_tree() and origin.x < minimap_bg.get_global_rect().end.x:
		origin.y = minf(origin.y, minimap_bg.global_position.y - _selection_type_chips.size.y - 4.0)
	_selection_type_chips.global_position = origin
	var show_arrows := _selection_roster.size() >= 2 and _unit_drag_revision() >= 0
	for drag: ATTACK_DRAG in _selection_chip_drags.values():
		drag.show_chip_hint(show_arrows)
	_selection_type_chips.show()


func _on_selection_type_chip_pressed(unit_type: int) -> void:
	if _selection_type_chips == null or not _selection_type_chips.is_visible_in_tree():
		return
	if unit_type in _selection_roster:
		# Input can precede SelectionManager's casualty cleanup for this frame.
		# Resolve after processing, only if the original mixed row survived.
		var row := _selection_type_chips
		await get_tree().create_timer(0.0).timeout
		if not is_instance_valid(row) or row != _selection_type_chips or not row.is_visible_in_tree():
			return
	if unit_type not in _selection_roster and (unit_type != _selection_chip_grace_type or Time.get_ticks_msec() >= _selection_chip_grace_until):
		return
	AudioManager.play_ui("button_click")
	_selection_chip_grace_type = unit_type
	_selection_chip_grace_until = Time.get_ticks_msec() + SELECTION_TYPE_CHIP_GRACE_MSEC
	_selection_chip_narrowing = true
	selection_type_requested.emit(unit_type)
	_selection_chip_narrowing = false


func _compact_roster_entry(unit_type: int) -> String:
	# The full name is in Info. Siege's two-word name otherwise consumes the
	# entire 96px minimum identity column before its count can be read.
	var unit_name: String = "Siege" if unit_type == UnitData.UnitType.SIEGE else UnitData.get_unit_name(unit_type, _selection_unit_owner)
	return "%s ×%d" % [unit_name, int(_selection_role_counts[unit_type])]


func _unit_selection_information(selected_type: int, unit_stats: Dictionary, count: int) -> String:
	var lines: PackedStringArray = []
	if _selection_marching_fighters > 0:
		lines.append("Marching together" if _selection_selected_fighters == 1 else "Group march · %d/%d fighters" % [_selection_marching_fighters, _selection_selected_fighters])
		lines.append("Keeps pace with its attack group until contact. Move travels at normal speed.")
	if not _selection_roster.is_empty():
		lines.append("Selection composition")
		for role_type: int in _selection_roster:
			lines.append("%s ×%d — %s" % [UnitData.get_unit_name(role_type, _selection_unit_owner), int(_selection_role_counts[role_type]), _unit_role_information(role_type)])
		lines.append("Select one type to inspect its attack, armor and current order. Scouts cannot attack.")
	else:
		var role: String = _unit_role_information(selected_type)
		if not role.is_empty():
			lines.append(role)
		# Use only the current selection payload. No roster-wide scan, hidden
		# target lookup or inferred technology bonuses are needed by inspection.
		var stats: PackedStringArray = []
		var stats_are_base: bool = bool(unit_stats.get("stats_are_base", false))
		if unit_stats.has("damage"):
			stats.append(("Base attack %d" if stats_are_base else "Attack %d") % int(unit_stats.damage))
		if unit_stats.has("armor"):
			stats.append(("Base armor %d" if stats_are_base else "Armor %d") % int(unit_stats.armor))
		if _selection_is_scout:
			stats.append("Wide vision")
		elif unit_stats.has("range"):
			var attack_range: int = int(unit_stats.range)
			stats.append("Range %d %s" % [attack_range, "tile" if attack_range == 1 else "tiles"])
		if not stats.is_empty():
			lines.append(" · ".join(stats))
		if stats_are_base:
			lines.append("Enemy research is not shown online.")
		if not _selection_is_scout and unit_stats.has("stance"):
			lines.append(("First unit stance: " if count > 1 else "Stance: ") + str(unit_stats.stance))
		lines.append(("First unit order: " if count > 1 and not _selection_is_worker else "Current order: ") + _selection_action_text)
		if not _selection_cargo_text.is_empty():
			lines.append("Cargo: " + _selection_cargo_text)
	return "\n".join(lines)


func _unit_role_information(unit_type: int) -> String:
	if unit_type == UnitData.UnitType.VILLAGER:
		return "Worker · gathers and builds"
	if unit_type == UnitData.UnitType.SCOUT:
		return "Reconnaissance · unarmed"
	var role: String = UnitData.get_unit_role_description(unit_type, _selection_unit_owner)
	var counter: String = UnitData.get_unit_counter_name(unit_type, _selection_unit_owner)
	var ability: String = UnitAbilities.card_line(unit_type, _selection_unit_owner)  # Round 2 C
	return role + (" · damage bonus against " + counter if not counter.is_empty() else "") + ("\n" + ability if not ability.is_empty() else "")


func _building_purpose(building_ref: Node2D) -> String:
	if not building_ref is BuildingBase:
		return ""
	var building: BuildingBase = building_ref as BuildingBase
	if building.state == BuildingBase.State.CONSTRUCTING:
		if building.player_owner == 0 and FoundationRescue.needs_builder(building):
			return "Needs builder"
		return "Building %d%%" % int(building.build_progress * 100.0)
	match building.building_type:
		BuildingData.BuildingType.TOWN_CENTER:
			if building.player_owner != 0:
				return "Arrows + depot" if building.tower_attack_damage > 0 else "All drop-off"
			if building.rally_resource_instance_id > 0:
				return "Rally: %s" % building.rally_resource_type.capitalize()
			if building.has_custom_rally_point():
				return "Ground rally"
			return "Tap resource\nfor rally"
		BuildingData.BuildingType.HOUSE: return "+%d housing" % int(BuildingData.BUILDINGS[building.building_type].get("pop_provided", 0))
		BuildingData.BuildingType.RESOURCE_CAMP: return "Food · wood · gold drop-off"
		BuildingData.BuildingType.TRADE_POST: return "Automatic trade\nDistant town route"
		BuildingData.BuildingType.FARM:
			# Replicas do not include farmer reservations. Missing local data must
			# never imply availability, nor disclose an opponent's assignment.
			if building.player_owner == 0 and building.farm_fallow:
				return "Fallow\nReseed: %d wood" % int(FarmPlots.reseed_cost(building).get("wood", 0))
			if building.player_owner == 0 and not NetworkSession.is_network_match():
				return FarmPlots.summary(building, true) + ("\nWorker assigned" if is_instance_valid(building.get_assigned_worker()) else "\nNeeds 1 worker")
			return FarmPlots.summary(building, building.player_owner == 0) + "\n1 worker capacity"
		BuildingData.BuildingType.BARRACKS: return "Trains Warriors"
		BuildingData.BuildingType.ARCHERY_RANGE: return "Trains %ss" % UnitData.get_unit_name(UnitData.UnitType.ARCHER, building.player_owner)
		BuildingData.BuildingType.STABLE:
			var unit_name: String = UnitData.get_unit_name(UnitData.UnitType.CAVALRY, building.player_owner)
			return "Trains %s" % ("Horsemen" if unit_name == "Horseman" else unit_name + "s")
		BuildingData.BuildingType.BLACKSMITH: return "Unit + worker\nupgrades"
		BuildingData.BuildingType.WATCH_TOWER: return "Base defence"
	return ""


func _update_hp_bar_color(current: int, maximum: int) -> void:
	if maximum <= 0:
		return
	var pct: float = float(current) / float(maximum)
	if pct > 0.6:
		_set_selection_meter_color(KingdomTheme.TEAL)
	elif pct > 0.3:
		_set_selection_meter_color(Color("cfbd85"))
	else:
		_set_selection_meter_color(KingdomTheme.RUST)


func _set_selection_meter(current: float, maximum: float, caption: String, information: String) -> void:
	selection_hp_bar.max_value = maxf(1.0, maximum)
	selection_hp_bar.value = current
	selection_hp_bar.tooltip_text = information
	selection_hp_bar.accessibility_name = information
	_selection_meter_information = information
	if _selection_meter_label == null:
		_selection_meter_label = Label.new()
		_selection_meter_label.name = "SelectionMeterValue"
		_selection_meter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_selection_meter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_selection_meter_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_selection_meter_label.add_theme_font_size_override("font_size", 11)
		_selection_meter_label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
		_selection_meter_label.add_theme_color_override("font_outline_color", KingdomTheme.INK)
		_selection_meter_label.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
		_selection_meter_label.add_theme_constant_override("outline_size", 1)
		selection_hp_bar.add_child(_selection_meter_label)
		_selection_meter_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_selection_meter_label.text = caption
	_selection_meter_label.hide()


func _set_selection_meter_color(color: Color) -> void:
	var fill_style: StyleBoxFlat = selection_hp_bar.get_theme_stylebox("fill").duplicate() as StyleBoxFlat
	# Parchment values need contrast even across a completely filled meter.
	# Keep the resource/health hue, with enough darkness for the small caption.
	fill_style.bg_color = color.darkened(0.50)
	selection_hp_bar.add_theme_stylebox_override("fill", fill_style)


func clear_selection() -> void:
	_reset_selection_type_chips()
	_close_advanced_commands()
	_selection_context_active = false
	_selection_kind = "none"
	_selection_is_worker = false
	_hide_unit_commands()
	selection_panel.visible = false
	_refresh_selection_type_chips()
	_selected_building_ref = null
	_last_queue_items = []
	_queue_counts_by_unit.clear()
	if _train_buttons_container:
		_train_buttons_container.visible = false
	if _research_container:
		_research_container.visible = false
	_queue_mobile_layout_refresh()


func _update_queue_display(queue_items: Array) -> void:
	_last_queue_items = queue_items.duplicate(true)
	_queue_counts_by_unit.clear()
	var training_label: String = ""
	for i in range(queue_items.size()):
		var item = queue_items[i]
		if not (item is Dictionary):
			continue
		var unit_type: int = int(item.get("unit_type", -1))
		var name_str: String = String(item.get("name", UnitData.get_unit_name(unit_type, 0)))
		if bool(item.get("is_training", false)):
			var progress: float = float(item.get("progress", 0.0))
			var pct: int = int(progress * 100.0)
			var train_time: float = UnitData.get_unit_stats(unit_type, 0).get("build_time", 15.0)
			var remaining: float = maxf(0.0, train_time * (1.0 - progress))
			training_label = "%s %d%%  %ds" % [name_str, pct, int(remaining)]
		else:
			var prev_count: int = int(_queue_counts_by_unit.get(unit_type, 0))
			_queue_counts_by_unit[unit_type] = prev_count + 1

	var queue_units: Array[int] = []
	for raw_unit_type: Variant in _queue_counts_by_unit.keys():
		queue_units.append(int(raw_unit_type))
	queue_units.sort()
	var desired_names: Dictionary = {}
	var compact_training: bool = _is_town_center_production_context() or minf(get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y) <= 520.0
	queue_container.add_theme_constant_override("separation", 2 if compact_training else 6)
	if training_label != "" and not compact_training:
		desired_names["QueueTrainingChip"] = true
	for unit_type: int in queue_units:
		desired_names["QueueUnit_%s" % str(unit_type)] = true
	var repeat_waiting: bool = false
	if _is_human_owned_building(_selected_building_ref):
		var producer_queue: Node = _selected_building_ref.get_production_queue()
		repeat_waiting = producer_queue != null and bool(producer_queue.get("auto_queue_enabled")) and queue_items.is_empty()
	if repeat_waiting:
		desired_names["QueueWaitingLabel"] = true
	if not queue_items.is_empty() or repeat_waiting:
		desired_names["QueueClearLastButton"] = true
		desired_names["QueueClearAllButton"] = true
	# Keep matching controls alive across Main's 0.5-second selection refresh.
	# Besides preserving an in-progress tap, stable grouped-unit handlers resolve
	# their current queue index at release instead of retaining a stale index.
	for child: Node in queue_container.get_children():
		if child.is_queued_for_deletion():
			continue
		if not desired_names.has(String(child.name)):
			_retire_dynamic_control(child)

	if queue_items.is_empty() and not repeat_waiting:
		if _secondary_surface == SecondarySurface.QUEUE:
			_set_secondary_surface(SecondarySurface.NONE)
		queue_container.visible = false
		_queue_view_requested = false
		command_scroll.scroll_horizontal = 0
		_refresh_touch_target_diagnostics()
		return

	queue_container.visible = true
	var child_index := 0
	if repeat_waiting:
		var waiting_label: Label = queue_container.get_node_or_null("QueueWaitingLabel") as Label
		if waiting_label == null:
			waiting_label = Label.new()
			waiting_label.name = "QueueWaitingLabel"
			waiting_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			waiting_label.custom_minimum_size = Vector2(148, 48)
			waiting_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			waiting_label.add_theme_font_size_override("font_size", 12)
			queue_container.add_child(waiting_label)
		waiting_label.text = "Repeat waiting\n%s" % _get_repeat_wait_reason()
		queue_container.move_child(waiting_label, child_index)
		child_index += 1

	if training_label != "" and not compact_training:
		var training_chip: Label = queue_container.get_node_or_null("QueueTrainingChip") as Label
		if training_chip == null:
			training_chip = Label.new()
			training_chip.name = "QueueTrainingChip"
			queue_container.add_child(training_chip)
		training_chip.visible = true
		training_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		training_chip.text = "TRAIN\n%s" % training_label
		training_chip.add_theme_font_size_override("font_size", 12)
		training_chip.add_theme_color_override("font_color", Color(0.95, 0.88, 0.66))
		training_chip.custom_minimum_size = Vector2(132, 48)
		training_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		queue_container.move_child(training_chip, child_index)
		child_index += 1

	for unit_type: int in queue_units:
		var queue_count: int = int(_queue_counts_by_unit.get(unit_type, 0))
		if queue_count <= 0:
			continue
		var button_name := "QueueUnit_%s" % str(unit_type)
		var btn: Button = queue_container.get_node_or_null(NodePath(button_name)) as Button
		if btn == null:
			btn = Button.new()
			btn.name = button_name
			btn.set_meta("unit_type", unit_type)
			btn.pressed.connect(_on_cancel_queued_unit_pressed.bind(unit_type))
			queue_container.add_child(btn)
		_attach_hud_hold(btn, _refund_information.bind(unit_type))
		btn.visible = true
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		# Phones: name over count, so "×24" never widens the card past Clear.
		btn.text = ("%s\n×%d" if compact_training else "%s ×%d\nCancel one") % [UnitData.get_unit_name(unit_type, 0), queue_count]
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.tooltip_text = "Cancel one queued %s and get its cost back" % UnitData.get_unit_name(unit_type, 0)
		btn.add_theme_font_size_override("font_size", 11 if compact_training else 12)
		btn.custom_minimum_size = Vector2(62 if compact_training else 104, 48)
		for style_name: String in ["normal", "hover", "pressed", "disabled"]:
			var queue_style: StyleBox = btn.get_theme_stylebox(style_name).duplicate()
			queue_style.set_content_margin(SIDE_LEFT, 4.0 if compact_training else 12.0)
			queue_style.set_content_margin(SIDE_RIGHT, 4.0 if compact_training else 12.0)
			btn.add_theme_stylebox_override(style_name, queue_style)
		queue_container.move_child(btn, child_index)
		child_index += 1

	var clear_last: Button = queue_container.get_node_or_null("QueueClearLastButton") as Button
	if clear_last == null:
		clear_last = Button.new()
		clear_last.name = "QueueClearLastButton"
		clear_last.pressed.connect(_on_clear_last_queue_pressed)
		queue_container.add_child(clear_last)
	clear_last.visible = not queue_items.is_empty()
	_attach_hud_hold(clear_last, _refund_information.bind(-1))
	clear_last.mouse_filter = Control.MOUSE_FILTER_STOP
	clear_last.text = "Undo"
	clear_last.tooltip_text = "Cancel last queued unit; keep the Repeat setting"
	clear_last.custom_minimum_size = Vector2(48 if compact_training else 64, 48)
	clear_last.add_theme_font_size_override("font_size", 13 if compact_training else 16)
	_apply_queue_cancel_padding(clear_last, compact_training)
	queue_container.move_child(clear_last, child_index)
	child_index += 1

	var clear_all: Button = queue_container.get_node_or_null("QueueClearAllButton") as Button
	if clear_all == null:
		clear_all = Button.new()
		clear_all.name = "QueueClearAllButton"
		clear_all.pressed.connect(_on_clear_all_queue_pressed)
		queue_container.add_child(clear_all)
	clear_all.visible = true
	_attach_hud_hold(clear_all, _refund_information.bind(-2))
	clear_all.mouse_filter = Control.MOUSE_FILTER_STOP
	clear_all.text = "Clear"
	clear_all.clip_text = true
	clear_all.tooltip_text = "Stop repeat training and cancel all queued units"
	clear_all.custom_minimum_size = Vector2(48 if compact_training else 64, 48)
	clear_all.add_theme_font_size_override("font_size", 13 if compact_training else 16)
	_apply_queue_cancel_padding(clear_all, compact_training)
	queue_container.move_child(clear_all, child_index)

	if _ui_modal_state == UIModalState.BUILD_MENU:
		queue_container.visible = false
	_refresh_touch_target_diagnostics()


func _apply_queue_cancel_padding(button: Button, compact: bool) -> void:
	for style_name: String in ["normal", "hover", "pressed", "disabled"]:
		var style: StyleBox = button.get_theme_stylebox(style_name).duplicate()
		style.set_content_margin(SIDE_LEFT, 4.0 if compact else 12.0)
		style.set_content_margin(SIDE_RIGHT, 4.0 if compact else 12.0)
		button.add_theme_stylebox_override(style_name, style)


func _on_cancel_queue_pressed(index: int) -> void:
	if _is_human_owned_building(_selected_building_ref):
		cancel_queue_requested.emit(_selected_building_ref, index)


func _selected_production_queue() -> ProductionQueue:
	if not _is_human_owned_building(_selected_building_ref):
		return null
	return (_selected_building_ref as BuildingBase).get_production_queue() as ProductionQueue


# Hold quotes and short taps resolve against the same live queue. Undo may
# refund the active order, but a grouped tile may only refund waiting units.
func _refund_index(queue: ProductionQueue, unit_type: int) -> int:
	if unit_type == -1:
		return queue.get_queue_size() - 1
	return queue.queue.find(unit_type, 1 if queue.is_training else 0)


func _on_cancel_queued_unit_pressed(unit_type: int) -> void:
	var queue := _selected_production_queue()
	if queue != null:
		var index := _refund_index(queue, unit_type)
		if index >= 0:  # -1 sent to a producer means Clear, never "not found".
			_on_cancel_queue_pressed(index)


func _on_clear_last_queue_pressed() -> void:
	_on_cancel_queued_unit_pressed(-1)


func _on_clear_all_queue_pressed() -> void:
	# One request lets the producer stop Repeat before any cancellation refunds.
	# Do not depend on the HUD snapshot: repeat may now be waiting on an empty queue.
	_on_cancel_queue_pressed(ProductionQueue.CANCEL_ALL_INDEX)


func _is_town_center_production_context() -> bool:
	return (
		is_instance_valid(_selected_building_ref)
		and _is_human_owned_building(_selected_building_ref)
		and _selected_building_ref is BuildingBase
		and (_selected_building_ref as BuildingBase).building_type == BuildingData.BuildingType.TOWN_CENTER
	)


func _update_train_buttons(trainable_units: Array) -> void:
	# Create container on first use
	if _train_buttons_container == null:
		_train_buttons_container = HBoxContainer.new()
		_train_buttons_container.name = "TrainButtons"
		_train_buttons_container.add_theme_constant_override("separation", 8)
		# Add it after queue_container in the selection panel's VBox
		var parent_vbox: Control = queue_container.get_parent()
		if parent_vbox:
			parent_vbox.add_child(_train_buttons_container)
			if parent_vbox is Container:
				(parent_vbox as Container).sort_children.connect(_on_production_pages_sorted)
			# Recruiting stays at the start of the shelf as the queue grows.
			parent_vbox.move_child(_train_buttons_container, 0)
			_queue_page_spacer = Control.new()
			_queue_page_spacer.name = "QueuePageSpacer"
			_queue_page_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			parent_vbox.add_child(_queue_page_spacer)
			parent_vbox.move_child(_queue_page_spacer, 1)
			_queue_navigation_button = Button.new()
			_queue_navigation_button.name = "QueueNavigationButton"
			_queue_navigation_button.custom_minimum_size = Vector2(48, 48)
			_queue_navigation_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_queue_navigation_button.focus_mode = Control.FOCUS_NONE
			_queue_navigation_button.add_theme_font_size_override("font_size", 11)
			KingdomTheme.apply_secondary(_queue_navigation_button)
			_queue_navigation_button.button_down.connect(_on_queue_navigation_button_down)
			_queue_navigation_button.pressed.connect(_on_queue_navigation_pressed)
			selection_info_column.get_parent().add_child(_queue_navigation_button)
			command_scroll.get_h_scroll_bar().value_changed.connect(_refresh_queue_navigation)
			command_scroll.get_h_scroll_bar().changed.connect(_on_production_pages_sorted)

	# Reconcile by stable names instead of rebuilding the row on every selection
	# refresh. Main refreshes a selected production building every 0.5 seconds;
	# replacing a Button between touch-down and touch-up cancels that tap.
	var desired_unit_types: Array[int] = []
	for raw_unit_type: Variant in trainable_units:
		var unit_type := int(raw_unit_type)
		if unit_type not in desired_unit_types:
			desired_unit_types.append(unit_type)
	var production_queue: Node = null
	if _is_human_owned_building(_selected_building_ref) and _selected_building_ref.has_method("get_production_queue"):
		production_queue = _selected_building_ref.get_production_queue()
	var desired_names: Dictionary = {}
	for unit_type: int in desired_unit_types:
		desired_names["TrainButton_%s" % str(unit_type)] = true
	if production_queue != null:
		desired_names["AutoQueueButton"] = true
	desired_names["BuildingRallyButton"] = true
	for child: Node in _train_buttons_container.get_children():
		if child.is_queued_for_deletion():
			continue
		if child.has_meta("action_id") or child.has_meta("row_nav"):
			continue  # Context tiles and page buttons belong to _update_research_buttons.
		if not desired_names.has(String(child.name)):
			if child == _auto_queue_button:
				_auto_queue_button = null
			_retire_dynamic_control(child)

	if desired_unit_types.is_empty():
		_train_buttons_container.visible = false
		var viewport_size_empty: Vector2 = get_viewport().get_visible_rect().size
		apply_mobile_layout(viewport_size_empty, _get_safe_area_rect(viewport_size_empty))
		_refresh_touch_target_diagnostics()
		return

	_train_buttons_container.visible = true
	var viewport_size_for_cards: Vector2 = get_viewport().get_visible_rect().size
	var compact_producer: bool = _is_town_center_production_context() or minf(viewport_size_for_cards.x, viewport_size_for_cards.y) <= 520.0
	var compact_town_center: bool = _is_town_center_production_context() and compact_producer
	# Keep both infantry prices beside Tech even on the narrowest phone.
	var compact_barracks := compact_producer and _selected_building_ref is BuildingBase and (_selected_building_ref as BuildingBase).building_type == BuildingData.BuildingType.BARRACKS
	_train_buttons_container.add_theme_constant_override("separation", 2 if compact_town_center or compact_barracks else 8)
	var child_index := 0
	for ut: int in desired_unit_types:
		var unit_name: String = UnitData.get_unit_name(ut, 0)
		var cost: Dictionary = UnitData.get_unit_cost(ut, 0)
		var availability: Dictionary = _training_availability(ut)
		var blocked: bool = bool(availability.get("blocked", false))
		var cost_parts: PackedStringArray = []
		for resource: String in ["food", "wood", "gold"]:
			if int(cost.get(resource, 0)) > 0:
				cost_parts.append("%d%s" % [int(cost[resource]), resource.left(1).to_upper()] if compact_producer else "%d %s" % [int(cost[resource]), resource])
		var cost_str: String = " · ".join(cost_parts)
		var queue_badge: String = ""
		var queue_count: int = int(_queue_counts_by_unit.get(ut, 0))
		if queue_count > 0:
			queue_badge = " x%d" % queue_count
		var button_name := "TrainButton_%s" % str(ut)
		var btn: Button = _train_buttons_container.get_node_or_null(NodePath(button_name)) as Button
		if btn == null:
			btn = Button.new()
			btn.name = button_name
			btn.set_meta("unit_type", ut)
			btn.pressed.connect(_on_train_button_pressed.bind(ut))
			_train_buttons_container.add_child(btn)
		_attach_hud_hold(btn, _train_information.bind(ut))
		if btn.has_meta("hud_hold_control"):
			(btn.get_meta("hud_hold_control") as HUDHoldControl).repeat_action = _repeat_train.bind(ut)
		# On the Tech page of a paged row the unit cards stay tucked away.
		btn.visible = not _row_paged or _row_page == 0
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		var role_text: String = UnitData.get_unit_counter_description(ut, 0) if ut != UnitData.UnitType.VILLAGER else ""
		if compact_town_center and ut == UnitData.UnitType.SCOUT:
			role_text = "Unarmed"
		var status_text: String = str(availability.get("short", ""))
		btn.text = "%s\n%s" % [unit_name, status_text if blocked else cost_str] if compact_producer else "%s%s\n%s\n%s" % [unit_name, queue_badge, cost_str, status_text if blocked else role_text]
		btn.custom_minimum_size = Vector2(76 if compact_town_center else 90, 66) if compact_producer else Vector2(130, 48)
		# Content cannot grow a preceding card under a resting finger. Costs,
		# availability, queue counts and civilization names all change live.
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var population_cost: Label = btn.get_node_or_null("PopulationCost") as Label
		if population_cost == null:
			population_cost = Label.new()
			population_cost.name = "PopulationCost"
			population_cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
			population_cost.position = Vector2(5, 2)
			population_cost.add_theme_font_size_override("font_size", 9)
			population_cost.add_theme_color_override("font_color", KingdomTheme.MUTED)
			btn.add_child(population_cost)
		population_cost.visible = compact_producer
		population_cost.text = "%dp" % int(UnitData.UNITS.get(ut, {}).get("pop_cost", 1))
		population_cost.tooltip_text = "Population used by one unit"
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER if compact_producer else HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 11 if compact_producer else 14)
		# Unavailable cards stay tappable so the existing command path explains
		# failed purchases. Their visible status and Info describe the same state.
		btn.add_theme_color_override("font_color", KingdomTheme.RUST if blocked else KingdomTheme.PARCHMENT)
		var information: Dictionary = _train_information(ut)
		btn.accessibility_name = "Train %s. %s" % [unit_name, str(information.get("body", "")).replace("\n", ". ")]
		CommandIcons.set_badge(btn, str(queue_count) if queue_count > 0 else "")
		for style_name: String in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			btn.remove_theme_stylebox_override(style_name)
			if compact_producer or not role_text.is_empty():
				var style: StyleBox = btn.get_theme_stylebox(style_name).duplicate()
				style.set_content_margin(SIDE_LEFT, 4.0)
				style.set_content_margin(SIDE_RIGHT, 4.0)
				style.set_content_margin(SIDE_TOP, 1.0 if compact_producer else 4.0)
				style.set_content_margin(SIDE_BOTTOM, 1.0 if compact_producer else 4.0)
				btn.add_theme_stylebox_override(style_name, style)
		var icon_path: String = UnitData.get_unit_icon_path(ut, 0)
		if icon_path != "" and ResourceLoader.exists(icon_path):
			btn.icon = load(icon_path)
			# Portraits have different aspect ratios. Fit both axes inside the
			# fixed card so a tall villager cannot grow the entire dock offscreen.
			btn.expand_icon = true
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if compact_producer else HORIZONTAL_ALIGNMENT_LEFT
			btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if compact_producer else VERTICAL_ALIGNMENT_CENTER
			btn.add_theme_constant_override("icon_max_width", 24 if compact_producer else 26)
		btn.tooltip_text = "%s\n%s" % [information.get("title", unit_name), information.get("body", "")]
		FieldStyle.soften(btn, 10, true)
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			btn.add_theme_color_override("icon_%s_color" % state, Color.WHITE)
		# The authoritative queue supplies progress. Keep waiting units unfilled
		# and retain the numeric queue badge for count rather than conflating it.
		var training_progress: float = -1.0
		for queued: Dictionary in _last_queue_items:
			if bool(queued.get("is_training", false)) and int(queued.get("unit_type", -1)) == ut:
				training_progress = float(queued.get("progress", 0.0))
				break
		# Beta 29: a 54px tile keeps 3px of cloth above and below in the 60px dock.
		var scout_caption := "Unarmed" if ut == UnitData.UnitType.SCOUT else ""
		ACTION_TILE.apply(btn, load(icon_path) if not icon_path.is_empty() else null, cost, Vector2(76, 54), scout_caption)
		if not scout_caption.is_empty():
			# Stack role and price below the rider. Keep the upper right free
			# for up to two queued digits and the bottom seam for training.
			var rider: TextureRect = btn.get_node("TilePortrait")
			rider.offset_top = 1
			rider.offset_bottom = -32
			var caption: Label = btn.get_node("TileName")
			caption.offset_top = 21
			caption.offset_bottom = 36
			KingdomTheme.apply_eyebrow(caption)
			(btn.get_node("CommandIconBadge") as Label).offset_left = -24
		population_cost.hide()
		btn.get_node("TilePortrait").modulate = Color(0.65, 0.65, 0.65) if blocked else Color.WHITE
		btn.get_node("TileCosts").modulate = KingdomTheme.RUST if blocked else Color.WHITE
		# Beta 31: a blocked card says why where its costs were. Before, a full
		# house only greyed the portrait and extra taps seemed to vanish.
		ACTION_TILE.set_status(btn, status_text if blocked else "")
		FieldStyle.production_meter(btn, training_progress)
		_train_buttons_container.move_child(btn, child_index)
		child_index += 1

	# No rally-flag tile: with a producer selected, a ground or resource tap
	# (or a drag from the building) already sets its rally.
	# No automatic production (owner, beta 22): queue as many as you can afford.
	if is_instance_valid(_auto_queue_button):
		_auto_queue_button.hide()
	if _ui_modal_state == UIModalState.BUILD_MENU:
		_train_buttons_container.visible = false
	_refresh_primary_action_visuals()
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))
	# Tiles settle their real width during the next container sort; lay the dock
	# out once more after it so the last button (Repeat) is never clipped.
	if not _train_relayout_pending and is_inside_tree():
		_train_relayout_pending = true
		get_tree().process_frame.connect(func() -> void:
			_train_relayout_pending = false
			if not is_inside_tree() or not _train_buttons_container.visible:
				return
			# Measure what the panel's fixed chrome estimate left out and widen
			# the dock by exactly that, so the last button is always reachable.
			var shortfall: float = _stable_production_page_width() - command_scroll.size.x
			var correction: float = clampf(_production_width_correction + shortfall, 0.0, 48.0)
			if absf(correction - _production_width_correction) > 0.5:
				_production_width_correction = correction
				_apply_mobile_layout_for_current_viewport(), CONNECT_ONE_SHOT)
	call_deferred("_refresh_touch_target_diagnostics")


func _repeat_train(unit_type: int) -> bool:
	_train_hold_hint_shown = true  # H: they found the hold; no tip needed.
	if bool(_training_availability(unit_type).get("blocked", true)):
		# Holding to queue stops here. Send the one blocked request so Main
		# says why (its usual "Population full ... Build a House"), instead
		# of the hold ending silently.
		if _is_human_owned_building(_selected_building_ref):
			train_unit_requested.emit(_selected_building_ref, unit_type)
		return false
	_on_train_button_pressed(unit_type)
	return true


func _layout_queue_page() -> void:
	if _queue_page_spacer == null:
		return
	var has_queue_page: bool = _train_buttons_container.visible and queue_container.visible and selection_panel.visible
	_queue_page_spacer.visible = has_queue_page
	_queue_navigation_button.visible = _train_buttons_container.visible and selection_panel.visible and has_queue_page
	_queue_navigation_button.disabled = not has_queue_page or _ui_modal_state != UIModalState.NONE
	queue_container.custom_minimum_size.x = command_scroll.size.x if has_queue_page else 0.0
	if has_queue_page:
		# The queue begins on the next scroll page, so the initial shelf never
		# displays half a TRAIN label or half a cancellation button.
		var gap_width: float = maxf(0.0, command_scroll.size.x - _train_buttons_container.get_combined_minimum_size().x - 12.0)
		_queue_page_spacer.custom_minimum_size.x = gap_width
		if _queue_view_requested:
			call_deferred("_restore_producer_queue_view", _selected_building_ref, _queue_view_offset, _queue_navigation_revision)
	_refresh_queue_navigation()


func _stable_production_page_width() -> float:
	# Recruitment stays stable as the finite backlog changes. Its separate
	# cancellation page already scrolls; it must not reserve empty dock space.
	# A paged row (Train | Tech) keeps the width of its widest page, so turning
	# the page never resizes the dock under the thumb.
	return maxf(_production_row_width(_train_buttons_container), _row_page_width if _row_paged else 0.0)


func _on_production_pages_sorted() -> void:
	# Container resizing can clamp the scrollbar after the selection refresh
	# has restored it. Align the owned page after the final child layout.
	if _secondary_surface == SecondarySurface.QUEUE:
		_align_queue_page_after_sort.call_deferred(_queue_navigation_revision)


func _align_queue_page_after_sort(revision: int) -> void:
	if revision == _queue_navigation_revision and _secondary_surface == SecondarySurface.QUEUE and queue_container.visible and selection_panel.visible:
		command_scroll.scroll_horizontal = int(queue_container.position.x) + _queue_view_offset


func _refresh_queue_navigation(_value: float = 0.0) -> void:
	if _queue_navigation_button == null:
		return
	var queue_in_view: bool = queue_container.visible and command_scroll.scroll_horizontal > maxi(1, int(queue_container.position.x * 0.5))
	if queue_in_view and _secondary_surface != SecondarySurface.QUEUE and _ui_modal_state == UIModalState.NONE:
		_set_secondary_surface(SecondarySurface.QUEUE, true)
	elif not queue_in_view and _secondary_surface == SecondarySurface.QUEUE and not _queue_view_requested:
		# A deliberate return to recruitment must retire Queue ownership too.
		# A pending reconciliation can briefly clamp its scrollbar; keep that
		# requested page alive until its deferred restoration has completed.
		_set_secondary_surface(SecondarySurface.NONE)
	CommandIcons.apply(_queue_navigation_button, "back" if queue_in_view else "queue", "Return to recruitment" if queue_in_view else "Inspect production and cancel queued units")
	CommandIcons.set_badge(_queue_navigation_button, "" if queue_in_view else str(_last_queue_items.size()))


func _restore_producer_queue_view(building_ref: Node2D, offset: int, revision: int) -> void:
	# Control reconciliation briefly changes content minima; restore after the
	# containers have sorted so their transient scrollbar clamp cannot hide work.
	await get_tree().process_frame
	await get_tree().process_frame
	# Several container passes can finish for the same refresh. Reconcile the
	# still-owned Queue page on each pass; a deliberate Train return changes
	# the revision and therefore cannot be overwritten by this callback.
	if revision == _queue_navigation_revision and (_queue_view_requested or _secondary_surface == SecondarySurface.QUEUE) and _selected_building_ref == building_ref and queue_container.visible and selection_panel.visible:
		command_scroll.scroll_horizontal = int(queue_container.position.x) + offset
		_queue_view_requested = false


func _on_queue_navigation_button_down() -> void:
	var queue_in_view: bool = queue_container.visible and command_scroll.scroll_horizontal > maxi(1, int(queue_container.position.x * 0.5))
	_queue_navigation_intent = SecondarySurface.NONE if queue_in_view else SecondarySurface.QUEUE
	# A delayed reconciliation must not change the page chosen by this press.
	_queue_navigation_revision += 1
	_queue_view_requested = false


func _cancel_queue_navigation_press() -> void:
	if _queue_navigation_intent >= 0:
		_queue_navigation_intent = -2


func _on_queue_navigation_pressed() -> void:
	var intended_surface: int = _queue_navigation_intent
	_queue_navigation_intent = -1
	if intended_surface == -2 or not queue_container.visible:
		return
	var queue_in_view: bool = command_scroll.scroll_horizontal > maxi(1, int(queue_container.position.x * 0.5))
	if intended_surface < 0:
		intended_surface = SecondarySurface.NONE if queue_in_view else SecondarySurface.QUEUE
	_set_secondary_surface(intended_surface as SecondarySurface)


func _on_train_button_pressed(unit_type: int) -> void:
	AudioManager.play_ui("button_click")
	if not OS.has_feature("production"):
		train_action_diagnostics = {
			"timestamp_ms": Time.get_ticks_msec(),
			"unit_type": unit_type,
			"building_path": str(_selected_building_ref.get_path()) if _selected_building_ref and is_instance_valid(_selected_building_ref) else "",
			"request_emitted": false,
		}
	if _is_human_owned_building(_selected_building_ref):
		if not OS.has_feature("production"):
			train_action_diagnostics["request_emitted"] = true
		train_unit_requested.emit(_selected_building_ref, unit_type)
		# H: the third quick tap teaches the hold (once per match): holding a
		# card keeps queueing until released, so 10 recruits is one gesture.
		var now_msec: int = Time.get_ticks_msec()
		_train_tap_streak = _train_tap_streak + 1 if now_msec - _train_tap_msec < 900 else 1
		_train_tap_msec = now_msec
		if _train_tap_streak >= 3 and not _train_hold_hint_shown:
			_train_hold_hint_shown = true
			show_hint("Tip: hold the card to queue many", KingdomTheme.PARCHMENT, 3.5)


func _refresh_auto_queue_button(production_queue: Node) -> void:
	if _auto_queue_button == null or production_queue == null:
		return
	var compact_repeat: bool = _is_phone_context() or _is_town_center_production_context()
	_auto_queue_button.add_theme_font_size_override("font_size", 11 if compact_repeat else 14)
	var unit_type: int = int(production_queue.get("auto_queue_unit_type"))
	var enabled: bool = bool(production_queue.get("auto_queue_enabled"))
	_auto_queue_button.set_pressed_no_signal(enabled)
	_auto_queue_button.set_meta("repeat_unit_type", unit_type)
	_auto_queue_button.disabled = unit_type < 0 or _ui_modal_state == UIModalState.PAUSE_MENU
	if unit_type < 0:
		_auto_queue_button.text = "Train first\nOFF"
		_auto_queue_button.tooltip_text = "Queue a unit first, then turn on repeat training for that unit."
		_auto_queue_button.icon = null
	else:
		var unit_name: String = UnitData.get_unit_name(unit_type, 0)
		_auto_queue_button.text = "%s\n%s" % [unit_name, "ON" if enabled else "OFF"]
		_auto_queue_button.tooltip_text = "Keep training %s after each completion while resources and population room allow. The last unit you queue is the one repeated." % unit_name
		_auto_queue_button.icon = null
		if enabled and int(production_queue.call("get_queue_size")) == 0:
			_auto_queue_button.text = "%s · ON\n%s" % [unit_name, _get_repeat_wait_reason()]
			_auto_queue_button.add_theme_font_size_override("font_size", 11)
	if enabled:
		KingdomTheme.apply_primary(_auto_queue_button)
	else:
		KingdomTheme.apply_secondary(_auto_queue_button)
		_auto_queue_button.add_theme_color_override("font_hover_color", KingdomTheme.PARCHMENT)
		_auto_queue_button.add_theme_color_override("font_focus_color", KingdomTheme.PARCHMENT)
	CommandIcons.apply(_auto_queue_button, "repeat", _auto_queue_button.tooltip_text, _auto_queue_button.text)
	_auto_queue_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_auto_queue_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	_auto_queue_button.add_theme_constant_override("icon_max_width", 20)
	_auto_queue_button.add_theme_font_size_override("font_size", 10 if compact_repeat else 12)
	_auto_queue_button.accessibility_name = "Repeat training: " + _auto_queue_button.text.replace("\n", ". ")
	if compact_repeat:
		# Phones: an icon-only 48px toggle beside the rally flag. ON/OFF reads
		# from its highlight; the unit and any wait reason live in the tooltip
		# and the hold explanation, so the dock never clips.
		_auto_queue_button.tooltip_text = "%s · %s" % [_auto_queue_button.text.replace("\n", " "), _auto_queue_button.tooltip_text]
		_auto_queue_button.text = ""
		_auto_queue_button.custom_minimum_size = Vector2(48, 48)
		_auto_queue_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
		_auto_queue_button.add_theme_constant_override("icon_max_width", 24)
	if compact_repeat:
		# Native stacked icons reserve more height than their visible artwork.
		# Keep the full icon/text inside the72px production dock.
		for state: String in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			var style: StyleBox = _auto_queue_button.get_theme_stylebox(state).duplicate()
			style.set_content_margin(SIDE_TOP, 1.0)
			style.set_content_margin(SIDE_BOTTOM, 1.0)
			_auto_queue_button.add_theme_stylebox_override(state, style)
	_refresh_touch_target_diagnostics()


func _get_repeat_wait_reason() -> String:
	if not _is_human_owned_building(_selected_building_ref):
		return "Unavailable"
	var building := _selected_building_ref as BuildingBase
	if building.state != BuildingBase.State.ACTIVE:
		return "Building…" if building.state == BuildingBase.State.CONSTRUCTING else "Unavailable"
	var producer: Node = building.get_production_queue()
	var unit_type: int = int(producer.get("auto_queue_unit_type")) if producer != null else -1
	if unit_type < 0 or unit_type not in building.trainable_units:
		return "Train first"
	var gm: Node = _get_game_manager()
	if gm:
		var committed: int = gm.get_committed_population(building.player_owner)
		var cap: int = int(gm.players.get(building.player_owner, {}).get("population_cap", 0))
		var unit_pop: int = int(UnitData.UNITS.get(unit_type, {}).get("pop_cost", 1))
		if committed + unit_pop > cap:
			return "Pop %d/%d" % [committed, cap]
	var rm: Node = _get_resource_manager()
	if rm:
		var missing: Dictionary = rm.get_missing_resources(building.player_owner, UnitData.get_unit_cost(unit_type, building.player_owner))
		var shortages: PackedStringArray = []
		for resource: String in ["food", "wood", "gold"]:
			if int(missing.get(resource, 0)) > 0:
				shortages.append("%d%s" % [int(missing[resource]), resource.left(1).to_upper()])
		if not shortages.is_empty():
			return "Need " + " · ".join(shortages)
	return "Resuming…"


func _on_auto_queue_toggled(pressed: bool) -> void:
	var session: Node = get_node_or_null("/root/NetworkSession")
	if session != null and bool(session.call("is_client")):
		if _is_human_owned_building(_selected_building_ref):
			var repeat_queue: Node = _selected_building_ref.get_production_queue() if _selected_building_ref.has_method("get_production_queue") else null
			session.call("send_command", "repeat", {"target": session.call("entity_id", _selected_building_ref), "enabled": pressed, "type": int(repeat_queue.get("auto_queue_unit_type")) if repeat_queue != null else -1})
		return
	if _is_human_owned_building(_selected_building_ref):
		var pq: Node = _selected_building_ref.get_production_queue() if _selected_building_ref.has_method("get_production_queue") else null
		if pq:
			pq.auto_queue_enabled = pressed
			_refresh_auto_queue_button(pq)
			_update_queue_display(pq.get_queue_info())
			_layout_queue_page()
			var unit_type: int = int(pq.get("auto_queue_unit_type"))
			var unit_name: String = UnitData.get_unit_name(unit_type, 0) if unit_type >= 0 else "unit"
			show_notification(
				"Repeat %s %s" % [unit_name, "ON" if pressed else "OFF"],
				KingdomTheme.AMBER if pressed else KingdomTheme.MUTED
			)


func _retire_dynamic_control(child: Node) -> void:
	# A Button can synchronously trigger a HUD refresh from its pressed signal.
	# Keep it inside the SceneTree until the input dispatch has unwound; removing
	# it immediately makes BaseButton call can_process() on an orphaned node.
	if child == null or child.is_queued_for_deletion():
		return
	if child.has_meta("hud_hold_control"):
		var hold_component: Node = child.get_meta("hud_hold_control") as Node
		if is_instance_valid(hold_component):
			hold_component.call("detach")
	if child is Control:
		(child as Control).visible = false
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Move the old name out of the reconciliation namespace so a second refresh
	# in this frame can safely create a replacement before queue_free runs.
	child.name = "RetiredControl_%d" % child.get_instance_id()
	child.queue_free()


# --- Building context actions (research and anything else a building offers) ---
# The row renders BuildingBase.get_context_actions(); see docs/round2_contracts.md.
# Research actions keep their historical "ResearchButton_<id>" node names.

const RESEARCH_DEFS: Array = TechData.RESEARCH_DEFS
const CONTEXT_ACTION_SHORT_LABELS: Dictionary = {"research:forging": "Forge", "research:scale_mail": "Mail"}
const CONTEXT_ACTION_SHORT_EFFECTS: Dictionary = {"research:loom": "+10 worker HP"}


func _context_actions_for(building_ref: Node2D) -> Array[Dictionary]:
	if building_ref == null or not is_instance_valid(building_ref) or not building_ref is BuildingBase:
		return []
	var building: BuildingBase = building_ref as BuildingBase
	if building.player_owner != 0 or building.is_queued_for_deletion():
		return []
	var actions: Array[Dictionary] = []
	for action: Dictionary in building.get_context_actions(0):
		# The top bar's age chip starts the age-up; its card joins the row only
		# while it runs, as the meter that cancels it.
		if str(action.get("id", "")).begins_with(BuildingBase.RESEARCH_ACTION_PREFIX + TechData.AGE_RESEARCH_PREFIX) and float(action.get("progress", -1.0)) < 0.0:
			continue
		if not _earns_command_bar_place(action):
			continue
		actions.append(action)
	return actions


## Settings-like toggles live on the selection's Info card, not the command bar.
const INFO_CARD_ACTION_IDS: PackedStringArray = [WildlifeDirector.ACTION_WALK_HOME]


## CommandRow pins the Bell whenever the building offers it. An alert
## appearing or expiring must never move paid research into that slot.
func _earns_command_bar_place(action: Dictionary) -> bool:
	var id: String = str(action.get("id", ""))
	if id in INFO_CARD_ACTION_IDS:
		return false
	if str(action.get("reason", "")) == "age_required" and float(action.get("progress", -1.0)) < 0.0:
		return false
	return true


func _info_card_actions_for(building_ref: Node2D) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if not _is_human_owned_building(building_ref):
		return actions
	for action: Dictionary in (building_ref as BuildingBase).get_context_actions(0):
		if str(action.get("id", "")) in INFO_CARD_ACTION_IDS:
			actions.append(action)
	return actions


func _refresh_info_card_actions() -> void:
	if _info_actions == null:
		return
	for child: Node in _info_actions.get_children():
		_info_actions.remove_child(child)
		child.queue_free()
	var actions: Array[Dictionary] = _info_card_actions_for(_selected_building_ref) if _secondary_surface == SecondarySurface.INFO and _selection_context_active else []
	for action: Dictionary in actions:
		var button := Button.new()
		var action_id: String = str(action.get("id", ""))
		button.name = _context_action_button_name(action_id)
		button.theme = _info_panel.theme
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0, 48)
		button.text = "%s · %s" % [str(action.get("label", "")), str(action.get("desc", ""))] if not str(action.get("desc", "")).is_empty() else str(action.get("label", ""))
		button.tooltip_text = str(action.get("details", button.text))
		button.accessibility_name = button.tooltip_text
		var icon_path: String = str(action.get("icon", ""))
		if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
			button.icon = load(icon_path)
			button.add_theme_constant_override("icon_max_width", 24)
		KingdomTheme.apply_secondary(button)
		button.pressed.connect(func() -> void:
			_on_context_action_pressed(action_id)
			_refresh_info_card_actions.call_deferred())
		_info_actions.add_child(button)
	_info_actions.visible = not actions.is_empty()


static func _context_action_button_name(action_id: String) -> String:
	if action_id.begins_with(BuildingBase.RESEARCH_ACTION_PREFIX):
		return "ResearchButton_%s" % action_id.trim_prefix(BuildingBase.RESEARCH_ACTION_PREFIX)
	return "ActionButton_%s" % action_id.validate_node_name()


func _update_research_buttons(building_ref: Node2D) -> void:
	# Create container on first use
	if _research_container == null:
		_research_container = HBoxContainer.new()
		_research_container.name = "ResearchButtons"
		_research_container.add_theme_constant_override("separation", 4)
		var parent_vbox: Control = queue_container.get_parent()
		if parent_vbox:
			parent_vbox.add_child(_research_container)

	var actions: Array[Dictionary] = _context_actions_for(building_ref)
	# A building that trains units shows its actions as tiles in that same row
	# (planned by CommandRow: one row when it fits, Train | Tech pages when it
	# does not); a pure research building keeps its own row of three-line cards.
	var in_train_row: bool = not actions.is_empty() and _train_buttons_container != null and _train_buttons_container.visible
	var host: HBoxContainer = _train_buttons_container if in_train_row else _research_container
	var desired_names: Dictionary = {}
	for action: Dictionary in actions:
		desired_names[_context_action_button_name(str(action["id"]))] = true
	for container: HBoxContainer in [_research_container, _train_buttons_container]:
		if container == null:
			continue
		for child: Node in container.get_children():
			if child.is_queued_for_deletion() or not child.has_meta("action_id"):
				continue
			if container != host or not desired_names.has(String(child.name)):
				_retire_dynamic_control(child)

	_research_container.visible = not actions.is_empty() and not in_train_row
	if actions.is_empty():
		_arrange_production_row(actions)
		_refresh_touch_target_diagnostics()
		return
	var research_running: String = (building_ref as BuildingBase).research_id if building_ref is BuildingBase else ""

	var child_index := 0
	for action: Dictionary in actions:
		var action_id: String = str(action["id"])
		var button_name: String = _context_action_button_name(action_id)
		var btn: Button = host.get_node_or_null(NodePath(button_name)) as Button
		if btn == null:
			btn = Button.new()
			btn.name = button_name
			btn.set_meta("action_id", action_id)
			if action_id.begins_with(BuildingBase.RESEARCH_ACTION_PREFIX):
				btn.set_meta("research_id", action_id.trim_prefix(BuildingBase.RESEARCH_ACTION_PREFIX))
			btn.pressed.connect(_on_context_action_pressed.bind(action_id))
			host.add_child(btn)
		_attach_hud_hold(btn, _context_action_information.bind(action_id))
		btn.visible = true
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		var costs: PackedStringArray = []
		var action_cost: Dictionary = action.get("cost", {})
		for resource: String in ["food", "wood", "gold"]:
			var amount: int = int(action_cost.get(resource, 0))
			if amount > 0:
				costs.append("%d%s" % [amount, resource.left(1).to_upper()])
		# The cards share the fixed command shelf. Separate name, effect and
		# cost so each remains readable without widening an unreachable scroll row.
		var done: bool = bool(action.get("done", false))
		var progress: float = float(action.get("progress", -1.0))
		var blocked_reason: String = str(action.get("disabled_reason", ""))
		# Card-sized reason: "Need Feudal", "Need 50G +", "Busy".
		var blocked_short: String = "Busy" if str(action.get("reason", "")) == "building_busy" else blocked_reason.trim_suffix(" Age")
		if action_id == EmergencyLevy.ACTION:
			blocked_short = EmergencyLevy.short_reason(blocked_reason)
		var status_line: String = " · ".join(costs)
		# Cancelling takes two separate taps: the first arms the card.
		var cancel_armed: bool = progress >= 0.0 and bool(action.get("cancel", false)) and not research_running.is_empty() and CommandRow.is_cancel_armed(CommandRow.cancel_key(building_ref, research_running))
		if done:
			status_line = "Complete"
		elif progress >= 0.0:
			# The seam under the card is the meter; an armed card asks to confirm.
			status_line = "Cancel?" if cancel_armed else "%d%%" % int(clampf(progress, 0.0, 1.0) * 100.0)
		elif not blocked_reason.is_empty():
			# Beta 31 voice: a blocked card says why where its cost was.
			status_line = blocked_short
		var information: Dictionary = _context_action_information(action_id)
		btn.tooltip_text = "%s\n%s" % [information.get("title", "Research"), information.get("body", "")]
		btn.accessibility_name = btn.tooltip_text.replace("\n", ". ")
		btn.disabled = done or (not blocked_reason.is_empty() and progress < 0.0)
		if in_train_row or FoundationRescue.is_action(action_id):
			# Same tile as the unit cards beside it: icon, name, cost or reason.
			var tile_icon_path: String = str(action.get("icon", ""))
			var tile_status: String = ""
			if done:
				tile_status = "Done"
			elif progress >= 0.0:
				tile_status = "Cancel?" if cancel_armed else "%d%%" % int(clampf(progress, 0.0, 1.0) * 100.0)
			elif not blocked_reason.is_empty():
				tile_status = blocked_short
			var tile_icon: Texture2D = load(tile_icon_path) as Texture2D if not tile_icon_path.is_empty() and ResourceLoader.exists(tile_icon_path) else null
			var tile_caption: String = str(action.get("short", action.get("label", action_id)))
			if CommandRow.is_pinned(action_id) and tile_caption.is_empty():
				# The bell: a 48px icon tile beside the unit cards, lit while ringing.
				ACTION_TILE.apply(btn, tile_icon, {}, CommandRow.PINNED_SIZE)
				CommandRow.center_tile_icon(btn, str(action.get("icon", "")) == Garrison.ICON_BELL_CLEAR)
			else:
				var extent := CommandRow.PINNED_SIZE if CommandRow.is_pinned(action_id) else CommandRow.TILE_SIZE
				ACTION_TILE.apply(btn, tile_icon, action_cost, extent, tile_caption)
			var tile_note: String = str(action.get("desc", "")) if tile_status.is_empty() and action_cost.is_empty() and not tile_caption.is_empty() else ""
			if tile_note.is_empty():
				CommandRow.set_note(btn, "")
				ACTION_TILE.set_status(btn, tile_status)
			else:
				# A free toggle says its state where a cost would be ("Home: On").
				CommandRow.set_note(btn, tile_note)
			(btn.get_node("TilePortrait") as CanvasItem).modulate = Color.WHITE if blocked_reason.is_empty() or done or progress >= 0.0 else Color(0.6, 0.6, 0.6)
			FieldStyle.production_meter(btn, progress if not done else -1.0)
			child_index += 1
			continue
		FieldStyle.production_meter(btn, progress if not done else -1.0)
		var lines: PackedStringArray = []
		for line: String in [
			str(CONTEXT_ACTION_SHORT_LABELS.get(action_id, action.get("short", action.get("label", action_id)))),
			str(CONTEXT_ACTION_SHORT_EFFECTS.get(action_id, action.get("desc", ""))),
			status_line,
		]:
			if not line.is_empty():
				lines.append(line)
		btn.text = "\n".join(lines)
		btn.custom_minimum_size = Vector2(80, 56)
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.add_theme_font_size_override("font_size", 11)
		btn.add_theme_color_override("font_disabled_color", KingdomTheme.MUTED if done else KingdomTheme.RUST.lerp(KingdomTheme.MUTED, 0.45))
		for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
			var style: StyleBox = KingdomTheme.button_style("secondary", state)
			style.set_content_margin(SIDE_LEFT, 4.0)
			style.set_content_margin(SIDE_RIGHT, 4.0)
			style.set_content_margin(SIDE_TOP, 3.0)
			style.set_content_margin(SIDE_BOTTOM, 3.0)
			btn.add_theme_stylebox_override(state, style)
		# The three text lines need the card's full width, so the glyph is a
		# small corner mark rather than an inline icon that would squeeze them.
		btn.icon = null
		var icon_path: String = str(action.get("icon", ""))
		var glyph := btn.get_node_or_null("CardGlyph") as TextureRect
		if icon_path.is_empty() or not ResourceLoader.exists(icon_path):
			if glyph != null:
				glyph.visible = false
		else:
			if glyph == null:
				glyph = TextureRect.new()
				glyph.name = "CardGlyph"
				glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
				glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				btn.add_child(glyph)
				glyph.position = Vector2(7.0, 5.0)
				glyph.size = Vector2(13.0, 13.0)
			glyph.texture = load(icon_path) as Texture2D
			glyph.visible = true
			glyph.modulate = Color(1.0, 1.0, 1.0, 0.45 if btn.disabled else 0.9)
		_research_container.move_child(btn, child_index)
		child_index += 1
	var row_actions: Array[Dictionary] = []
	if in_train_row:
		row_actions = actions
	_arrange_production_row(row_actions)
	_queue_mobile_layout_refresh()
	_refresh_touch_target_diagnostics()


# --- Production row pages (see scripts/ui/command_row.gd) ---
var _row_page: int = 0  # 0 = Train; 1.. = Tech pages (only while the row is paged).
var _row_paged: bool = false
var _row_page_width: float = 0.0
var _row_page_count: int = 1
var _row_capacity_planned: float = -1.0


func _production_row_capacity() -> float:
	## Width the row may use before anything would sit under the age button.
	# The safe area of the last layout pass (a rotation or a cutout re-plans).
	var safe: Rect2 = get_world_safe_rect()
	var minimap: float = clampf(minf(safe.size.y * 0.26, safe.size.x * 0.15), MOBILE_MINIMAP_MIN_SIZE, MOBILE_MINIMAP_MAX_SIZE)
	var side: float = 56.0 if build_menu_button.visible else 0.0
	return safe.size.x - MOBILE_ACTION_MARGIN * 2.0 - minimap - 12.0 - side - CommandRow.CHROME_WIDTH


func _row_nav_button(button_name: String) -> Button:
	var button: Button = _train_buttons_container.get_node_or_null(NodePath(button_name)) as Button
	if button == null:
		button = Button.new()
		button.name = button_name
		button.theme = ($Root as Control).theme
		button.set_meta("row_nav", true)
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		KingdomTheme.apply_secondary(button)
		_train_buttons_container.add_child(button)
		FieldStyle.soften(button, 14, true)
		button.pressed.connect(_on_row_nav_pressed.bind(button_name))
	return button


func _on_row_nav_pressed(button_name: String) -> void:
	AudioManager.play_ui("button_click")
	match button_name:
		CommandRow.MORE_BUTTON_NAME:
			_row_page = 1
		CommandRow.NEXT_BUTTON_NAME:
			_row_page = _row_page + 1 if _row_page + 1 < _row_page_count else 1
		_:
			_row_page = 0
	_arrange_production_row(_context_actions_for(_selected_building_ref))
	_queue_mobile_layout_refresh()
	_refresh_touch_target_diagnostics()


func _arrange_production_row(actions: Array[Dictionary]) -> void:
	## Order, size and page the unit cards, pinned actions, rally flag and tiles
	## as CommandRow.plan decides.
	var row: HBoxContainer = _train_buttons_container
	if row == null:
		return
	var gap: float = float(row.get_theme_constant("separation"))
	var controls: Dictionary = {}  # item key -> Control
	var unit_widths: Array = []
	for child: Node in row.get_children():
		if child.is_queued_for_deletion() or not child is Control:
			continue
		if child.has_meta("action_id"):
			controls[str(child.get_meta("action_id"))] = child
		elif String(child.name).begins_with("TrainButton_"):
			controls[CommandRow.unit_key(unit_widths.size())] = child
			unit_widths.append((child as Control).custom_minimum_size.x)
	var rally_wanted: bool = is_instance_valid(_building_rally_button) and _building_rally_button.get_parent() == row and _selected_building_ref is BuildingBase and (_selected_building_ref as BuildingBase).building_type != BuildingData.BuildingType.TRADE_POST
	if rally_wanted:
		controls[CommandRow.RALLY_KEY] = _building_rally_button
	var pinned: Array = []
	var tail: Array = []
	for action: Dictionary in actions:
		var id: String = str(action.get("id", ""))
		if not controls.has(id):
			continue
		var entry: Dictionary = {"id": id, "width": (controls[id] as Control).custom_minimum_size.x}
		if CommandRow.is_pinned(id):
			pinned.append(entry)
		else:
			tail.append(entry)
	var layout: Dictionary = {"paged": false, "train": [], "pages": [], "hidden": [], "unit_width": 0.0, "tile_width": CommandRow.TILE_SIZE.x, "width": 0.0}
	var row_capacity: float = _production_row_capacity()
	_row_capacity_planned = row_capacity if _row_capacity_planned < 0.0 else minf(_row_capacity_planned, row_capacity)
	if not unit_widths.is_empty():
		layout = CommandRow.plan(unit_widths, pinned, _building_rally_button.custom_minimum_size.x if rally_wanted else 0.0, tail, _row_capacity_planned, gap)
	var pages: Array = layout.pages
	_row_paged = bool(layout.paged)
	_row_page_width = float(layout.width)
	_row_page_count = pages.size() + 1 if _row_paged else 1
	_row_page = clampi(_row_page, 0, _row_page_count - 1) if _row_paged else 0
	var on_train: bool = _row_page == 0
	for index: int in unit_widths.size():
		(controls[CommandRow.unit_key(index)] as Control).custom_minimum_size.x = float(layout.unit_width)
	for entry: Dictionary in tail:
		(controls[str(entry.id)] as Control).custom_minimum_size.x = minf(float(entry.width), float(layout.tile_width))
	# This page, in order: [units] [pinned] [rally] [tiles] [Tech]  or
	# [Back] [pinned] [tiles] [Next].
	var shown: Array[Control] = []
	if on_train:
		for key: String in layout.train:
			if controls.has(key):
				shown.append(controls[key])
		if _row_paged:
			var more: Button = _row_nav_button(CommandRow.MORE_BUTTON_NAME)
			CommandRow.style_more_button(more, CommandRow.summarize_tail(actions))
			shown.append(more)
	else:
		var back: Button = _row_nav_button(CommandRow.BACK_BUTTON_NAME)
		CommandRow.style_back_button(back)
		shown.append(back)
		if bool(layout.get("pinned_on_tech", true)):
			for entry: Dictionary in pinned:
				shown.append(controls[str(entry.id)])
		for key: String in pages[_row_page - 1]:
			if controls.has(key):
				shown.append(controls[key])
		if _row_page_count > 2:
			var next: Button = _row_nav_button(CommandRow.NEXT_BUTTON_NAME)
			CommandRow.style_next_button(next)
			shown.append(next)
	for child: Node in row.get_children():
		if child is Control and not child.is_queued_for_deletion() and (controls.values().has(child) or child.has_meta("row_nav") or child == _building_rally_button):
			(child as Control).visible = shown.has(child)
	for index: int in shown.size():
		row.move_child(shown[index], index)


func _on_context_action_pressed(action_id: String) -> void:
	if not _is_human_owned_building(_selected_building_ref):
		return
	# Ring and All Clear occupy the same tile. Match the raid shortcut's
	# real-time guard without delaying a first tap at another Town Center.
	if action_id == Garrison.ACTION_BELL:
		var gm := _get_game_manager()
		if gm == null or gm.current_state != gm.GameState.PLAYING or _ui_modal_state != UIModalState.NONE or _placement_mode_active:
			return
		var town_id := _selected_building_ref.get_instance_id()
		var now := Time.get_ticks_msec()
		if now < _next_bell_tap_msec.get(town_id, 0):
			return
		_next_bell_tap_msec[town_id] = now + Garrison.BELL_REPEAT_MSEC
	var running: String = (_selected_building_ref as BuildingBase).research_id
	if not running.is_empty() and action_id == BuildingBase.RESEARCH_ACTION_PREFIX + running:
		# A running research is cancelled by a second, separate tap ("Cancel?").
		if not CommandRow.tap_cancel(CommandRow.cancel_key(_selected_building_ref, running)):
			_update_research_buttons(_selected_building_ref)
			return
	building_action_requested.emit(_selected_building_ref, action_id)
	if action_id.begins_with(BuildingBase.RESEARCH_ACTION_PREFIX):
		# Legacy mirror for listeners that predate context actions.
		research_requested.emit(_selected_building_ref, action_id.trim_prefix(BuildingBase.RESEARCH_ACTION_PREFIX))


func _on_research_pressed(research_id: String) -> void:
	_on_context_action_pressed(BuildingBase.RESEARCH_ACTION_PREFIX + research_id)


func _context_action_information(action_id: String) -> Dictionary:
	if action_id.begins_with(BuildingBase.RESEARCH_ACTION_PREFIX):
		return _research_information(action_id.trim_prefix(BuildingBase.RESEARCH_ACTION_PREFIX))
	for action: Dictionary in _context_actions_for(_selected_building_ref):
		if str(action.get("id", "")) != action_id:
			continue
		var lines: PackedStringArray = []
		for line: String in [str(action.get("desc", "")), str(action.get("details", ""))]:
			if not line.is_empty():
				lines.append(line)
		var cost: Dictionary = action.get("cost", {})
		if not _full_cost_text(cost).is_empty():
			lines.append("Cost: " + _full_cost_text(cost))
		if float(action.get("time", 0.0)) > 0.0:
			lines.append("Takes %d seconds." % ceili(float(action["time"])))
		var blocked: String = str(action.get("disabled_reason", ""))
		if bool(action.get("done", false)):
			lines.append("Complete.")
		elif float(action.get("progress", -1.0)) >= 0.0:
			lines.append("In progress: %d%%." % int(clampf(float(action["progress"]), 0.0, 1.0) * 100.0))
		elif not blocked.is_empty():
			lines.append(blocked)
		lines.append("Tap to use. Holding only inspects.")
		return {"title": str(action.get("label", "Action")), "body": "\n".join(lines)}
	return {"title": "Action", "body": "Unavailable in this context."}


# --- Build menu toggle ---

func _on_build_menu_pressed() -> void:
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		return
	AudioManager.play_ui("button_click")
	_build_menu_open = !_build_menu_open
	build_menu_toggled.emit(_build_menu_open)
	build_menu_button.text = "X" if _build_menu_open else "Build"


# --- Age up ---

func _on_age_up_pressed() -> void:
	age_up_requested.emit()


func show_age_up_button(is_shown: bool) -> void:
	age_up_button.visible = is_shown


# --- Minimap ---

const MINIMAP_PALETTE := preload("res://scripts/ui/minimap_palette.gd")

func update_minimap(grid: Array, player_units: Array, enemy_units: Array, player_buildings: Array = [], enemy_buildings: Array = [], camera_rect: Rect2 = Rect2(), fog: Node = null, shrines: Array = []) -> void:
	if grid.is_empty():
		return

	var map_h: int = grid.size()
	var map_w: int = grid[0].size() if map_h > 0 else 0
	if map_w == 0:
		return

	# Get fog grid if available
	var fog_grid: Array = []
	if fog and fog.has_method("is_tile_visible"):
		fog_grid = fog.fog_grid

	# Create image on first call
	if _minimap_image == null or _minimap_image.get_width() != map_w:
		_minimap_image = Image.create(map_w, map_h, false, Image.FORMAT_RGB8)
		_minimap_texture = ImageTexture.create_from_image(_minimap_image)

	# Draw terrain with fog awareness
	for y in range(map_h):
		for x in range(map_w):
			var fog_state: int = fog_grid[y][x] if fog_grid.size() > 0 else MapData.FogState.VISIBLE
			_minimap_image.set_pixel(x, y, MINIMAP_PALETTE.terrain(grid[y][x], fog_state, x, y))

	# Draw player units (teal dots) — always visible (own units)
	for unit in player_units:
		if not is_instance_valid(unit):
			continue
		var tile_pos: Vector2i = _world_to_tile_minimap(unit.global_position)
		if tile_pos.x >= 0 and tile_pos.x < map_w and tile_pos.y >= 0 and tile_pos.y < map_h:
			_draw_minimap_marker(tile_pos, KingdomTheme.TEAL, 0)

	# Draw player buildings with a dark edge so teal survives grass terrain.
	for building in player_buildings:
		if is_instance_valid(building):
			_draw_minimap_marker(_world_to_tile_minimap(building.global_position), KingdomTheme.TEAL, 1)

	# Draw enemy buildings (clay squares) — only if tile is visible
	for building in enemy_buildings:
		if not is_instance_valid(building):
			continue
		var tile_pos: Vector2i = _world_to_tile_minimap(building.global_position)
		var show: bool = fog_grid.is_empty()  # Show all if no fog
		if not show and tile_pos.y >= 0 and tile_pos.y < map_h and tile_pos.x >= 0 and tile_pos.x < map_w:
			show = fog_grid[tile_pos.y][tile_pos.x] == MapData.FogState.VISIBLE
		if show:
			_draw_minimap_marker(tile_pos, KingdomTheme.RUST, 1)

	# Draw enemy units (clay dots) — only if tile is visible
	for unit in enemy_units:
		if not is_instance_valid(unit):
			continue
		var tile_pos: Vector2i = _world_to_tile_minimap(unit.global_position)
		if tile_pos.x >= 0 and tile_pos.x < map_w and tile_pos.y >= 0 and tile_pos.y < map_h:
			var show: bool = fog_grid.is_empty()
			if not show:
				show = fog_grid[tile_pos.y][tile_pos.x] == MapData.FogState.VISIBLE
			if show:
				_draw_minimap_marker(tile_pos, KingdomTheme.RUST, 0)

	# Project all four world corners. A world rectangle is a quadrilateral in
	# the tile grid; projecting only its diagonal collapses it into a stripe.
	if camera_rect.size.x > 0 and camera_rect.size.y > 0:
		var corners: Array[Vector2] = [camera_rect.position, Vector2(camera_rect.end.x, camera_rect.position.y), camera_rect.end, Vector2(camera_rect.position.x, camera_rect.end.y)]
		for index: int in 4:
			_draw_minimap_camera_edge(_world_to_minimap_point(corners[index]), _world_to_minimap_point(corners[(index + 1) % 4]), map_w, map_h)

	# Draw sacred site (bone objective at map center, always visible)
	@warning_ignore("integer_division")
	var sacred_x: int = map_w / 2
	@warning_ignore("integer_division")
	var sacred_y: int = map_h / 2
	var sacred_color := KingdomTheme.PARCHMENT
	var sacred_phase: String = str(_sacred_site_status.get("phase", "neutral"))
	if sacred_phase in ["contested", "neutralizing"]:
		sacred_color = KingdomTheme.RUST
	elif int(_sacred_site_status.get("owner", -1)) == 0:
		sacred_color = KingdomTheme.TEAL
	elif int(_sacred_site_status.get("owner", -1)) == 1:
		sacred_color = KingdomTheme.RUST
	# Objective location is public; terrain and enemies remain fogged. A gold
	# ring sets it apart from every building square and shrine diamond.
	_draw_minimap_marker(Vector2i(sacred_x, sacred_y), MINIMAP_PALETTE.SACRED_RING, 2)
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			_minimap_image.set_pixel(sacred_x + dx, sacred_y + dy, sacred_color)

	# Flank shrines are public too (like the Sacred Site), drawn as small
	# diamonds so they never read as a building square. Online clients get
	# owning_player from snapshots already mapped to the local seat.
	for shrine in shrines:
		if is_instance_valid(shrine) and shrine is Node2D:
			_draw_minimap_diamond(_world_to_tile_minimap((shrine as Node2D).global_position), minimap_shrine_color(shrine))

	_minimap_texture.update(_minimap_image)
	minimap_rect.texture = _minimap_texture


func _draw_minimap_marker(point: Vector2i, color: Color, radius: int) -> void:
	# At one or three map pixels wide, hue alone cannot distinguish a token
	# from terrain. A one-pixel ink edge preserves its silhouette at phone size.
	for dy: int in range(-radius - 1, radius + 2):
		for dx: int in range(-radius - 1, radius + 2):
			var pixel: Vector2i = point + Vector2i(dx, dy)
			if pixel.x < 0 or pixel.y < 0 or pixel.x >= _minimap_image.get_width() or pixel.y >= _minimap_image.get_height():
				continue
			var border: bool = absi(dx) > radius or absi(dy) > radius
			_minimap_image.set_pixelv(pixel, KingdomTheme.INK if border else color)


## Owner colour for a flank shrine marker: TEAL yours, RUST the rival's,
## PARCHMENT while nobody holds it.
static func minimap_shrine_color(shrine: Object) -> Color:
	var owner_id: int = int(shrine.get("owning_player")) if shrine.get("owning_player") != null else -1
	var held: bool = int(shrine.get("state")) == 2 if shrine.get("state") != null else owner_id >= 0
	if not held:
		return KingdomTheme.PARCHMENT
	if owner_id == 0:
		return KingdomTheme.TEAL
	if owner_id == 1:
		return KingdomTheme.RUST
	return KingdomTheme.PARCHMENT


func _draw_minimap_diamond(point: Vector2i, color: Color) -> void:
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			var reach: int = absi(dx) + absi(dy)
			if reach > 2:
				continue
			var pixel: Vector2i = point + Vector2i(dx, dy)
			if pixel.x < 0 or pixel.y < 0 or pixel.x >= _minimap_image.get_width() or pixel.y >= _minimap_image.get_height():
				continue
			_minimap_image.set_pixelv(pixel, KingdomTheme.INK if reach == 2 else color)


func _world_to_minimap_point(world_pos: Vector2) -> Vector2:
	var game_map: Node = get_node_or_null("../GameMap")
	if game_map and game_map.has_method("world_to_tile"):
		return Vector2(game_map.call("world_to_tile", world_pos))
	return Vector2(_world_to_tile_minimap(world_pos))


func _draw_minimap_camera_edge(start: Vector2, end: Vector2, map_width: int, map_height: int) -> void:
	var steps: int = maxi(1, ceili(maxf(absf(end.x - start.x), absf(end.y - start.y))))
	for step: int in range(steps + 1):
		var point: Vector2i = Vector2i(start.lerp(end, float(step) / float(steps)).round())
		if point.x >= 0 and point.x < map_width and point.y >= 0 and point.y < map_height:
			_minimap_image.set_pixel(point.x, point.y, Color(0.92, 0.96, 1.0))


func _on_minimap_input(event: InputEvent) -> void:
	var handled: bool = false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_minimap_click(event.position)
		handled = true
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_handle_minimap_click(event.position)
		handled = true
	elif event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed:
			_minimap_touch_index = touch.index
			_handle_minimap_click(_screen_to_minimap_local(touch.position))
			handled = true
		elif touch.index == _minimap_touch_index:
			_minimap_touch_index = -1
			handled = true
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == _minimap_touch_index:
			_handle_minimap_click(_screen_to_minimap_local(drag.position))
			handled = true
	if handled:
		get_viewport().set_input_as_handled()


func _screen_to_minimap_local(screen_pos: Vector2) -> Vector2:
	var xform: Transform2D = minimap_rect.get_global_transform_with_canvas().affine_inverse()
	var local_from_global: Vector2 = xform * screen_pos
	if local_from_global.x >= 0.0 and local_from_global.y >= 0.0 and local_from_global.x <= minimap_rect.size.x and local_from_global.y <= minimap_rect.size.y:
		return local_from_global
	if screen_pos.x >= 0.0 and screen_pos.y >= 0.0 and screen_pos.x <= minimap_rect.size.x and screen_pos.y <= minimap_rect.size.y:
		return screen_pos
	return local_from_global


func _handle_minimap_click(local_pos: Vector2) -> void:
	var rect_size: Vector2 = minimap_rect.size
	if rect_size.x <= 0 or rect_size.y <= 0:
		return
	# Normalize click position to 0-1 range
	var nx: float = clampf(local_pos.x / rect_size.x, 0.0, 1.0)
	var ny: float = clampf(local_pos.y / rect_size.y, 0.0, 1.0)
	# Convert to tile coordinates
	var tile_x: int = clampi(int(nx * MapData.MAP_WIDTH), 0, MapData.MAP_WIDTH - 1)
	var tile_y: int = clampi(int(ny * MapData.MAP_HEIGHT), 0, MapData.MAP_HEIGHT - 1)
	var game_map: Node = get_node_or_null("../GameMap")
	if game_map and game_map.has_method("tile_to_world"):
		minimap_clicked.emit(game_map.call("tile_to_world", Vector2i(tile_x, tile_y)))
		return
	# Convert tile to world using isometric formula
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	var wx: float = (tile_x - tile_y) * half_w
	var wy: float = (tile_x + tile_y) * half_h
	minimap_clicked.emit(Vector2(wx, wy))


func _world_to_tile_minimap(world_pos: Vector2) -> Vector2i:
	var game_map: Node = get_node_or_null("../GameMap")
	if game_map and game_map.has_method("world_to_tile"):
		return game_map.call("world_to_tile", world_pos)
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	var tile_x := int((world_pos.x / half_w + world_pos.y / half_h) / 2.0)
	var tile_y := int((world_pos.y / half_h - world_pos.x / half_w) / 2.0)
	return Vector2i(tile_x, tile_y)


# --- Notification feed ---

func _create_notification_feed() -> void:
	var root_ctrl: Control = $Root
	# Placement, priority and the two-pill limit live in scripts/ui/toast_lane.gd.
	_notification_container = ToastLane.new()
	root_ctrl.add_child(_notification_container)
	_worker_undo_button = Button.new()
	_worker_undo_button.name = "WorkerOrderUndoButton"
	_worker_undo_button.custom_minimum_size = Vector2(128, 48)
	_worker_undo_button.focus_mode = Control.FOCUS_NONE
	_worker_undo_button.add_theme_font_size_override("font_size", 14)
	root_ctrl.add_child(_worker_undo_button)
	KingdomTheme.apply_primary(_worker_undo_button)
	CommandIcons.apply(_worker_undo_button, "undo", "Undo the last group worker order", "Undo")
	_worker_undo_button.pressed.connect(_on_undo_button_pressed)
	_worker_undo_button.minimum_size_changed.connect(func() -> void:
		if _battlefield_alerts_active and _worker_undo_button.visible:
			_queue_mobile_layout_refresh())
	_worker_undo_button.hide()


func show_notification(text: String, color: Color = Color.WHITE, duration: float = NOTIFICATION_DURATION, action: Callable = Callable(), priority: int = -1, keep_while: Callable = Callable()) -> void:
	## `priority` is a ToastLane.Priority; -1 infers it (tappable or long-lived
	## messages are HIGH). The lane shows at most two and queues the rest.
	## I2: `keep_while` (optional) keeps the toast after `duration` for as long
	## as it returns true (bounded by ToastLane.KEEP_MAX_SECONDS).
	if _notification_container == null:
		return
	_notification_container.push(text, color, duration, action, priority, keep_while)
	_refresh_notification_visibility()


## A contextual hint (a tip or an offer): the lowest rung of the one advisory
## channel. It shows only while the guided step is not on screen and no other
## message holds the lane, and otherwise waits for as long as it applies
## (`keep_while`) or ToastLane.HINT_WAIT_MSEC. Offers pushed through
## show_notification with a `keep_while` are treated the same way.
func show_hint(text: String, color: Color = KingdomTheme.PARCHMENT, duration: float = 6.0, action: Callable = Callable(), keep_while: Callable = Callable()) -> void:
	if _notification_container == null:
		return
	_notification_container.push(text, color, duration, action, -1, keep_while, true)
	_refresh_notification_visibility()


func dismiss_notification(text: String) -> void:
	## Retire a toast early (an offer that was taken or no longer applies).
	if _notification_container != null:
		_notification_container.dismiss(text)


## Only the strongest witnessed matchup reaches the field. A change of leader
## at the same count can expose old losses, so require a new high and offer
## each counter at most once. Keep waiting offers out of the lane's long queue.
func update_battle_lesson(lesson: Dictionary) -> void:
	var count: int = int(lesson.get("count", 0))
	var role: int = int(lesson.get("unit_type", -1))
	var previous: int = _counter_loss_peak
	_counter_loss_peak = maxi(count, previous)
	if not _counter_offer.is_empty() and (role != _counter_offer.role or count < previous):
		_retire_counter_offer()
	if role < 0 or _strategy_overview == null:
		return
	var now := Time.get_ticks_msec()
	if count > previous and role not in _counter_roles_seen:
		if previous < 0:
			_counter_roles_seen.append(role)
			return
		# New evidence renews the brief wait while the player is busy. Only
		# a hint actually seen consumes this role's opportunity.
		_counter_offer = {"role": role, "until": now + COUNTER_WAIT_MSEC, "text": "", "recruit": false}
	if _counter_offer.is_empty():
		return
	if not _counter_offer.text.is_empty():
		if not _notification_container.is_showing(_counter_offer.text) or (_counter_offer.recruit and not _strategy_overview.has_field_producer(role)):
			_retire_counter_offer()
		return
	if now > _counter_offer.until:
		_retire_counter_offer()
		return
	if not _counter_field_available() or _notification_container.visible_count() > 0:
		return
	# Keep the exact civilization names and count from the private field note.
	var text: String = str(lesson.field_text).trim_prefix("Enemy ").replace(" finished ", " beat ").replace(". Add ", ".\nTry ")
	var action := Callable()
	var started := Callable()
	var has_producer := _strategy_overview.has_field_producer(role)
	_counter_offer.recruit = has_producer and _secondary_surface != SecondarySurface.RECRUIT
	if _counter_offer.recruit:
		text += "  Tap for Recruit +"
		action = _set_secondary_surface.bind(SecondarySurface.RECRUIT, false, false, role)
		started = func() -> void: world_gesture_cancel_requested.emit()
	elif not has_producer:
		text = text.trim_suffix(".") + " from the %s." % StrategyOverview.FIELD_ROLES[role]
	_counter_roles_seen.append(role)
	_counter_offer.text = text
	_notification_container.push(text, KingdomTheme.AMBER, 6.0, action, -1, Callable(), true, started)


func _counter_field_available() -> bool:
	return GameManager.current_state == GameManager.GameState.PLAYING and not _placement_mode_active \
		and _ui_modal_state == UIModalState.NONE and _secondary_surface in [SecondarySurface.NONE, SecondarySurface.RECRUIT] \
		and _notification_container.is_visible_in_tree() and not _notification_container.are_hints_held()


func _retire_counter_offer() -> void:
	if _counter_offer.is_empty():
		return
	if not _counter_offer.text.is_empty():
		dismiss_notification(_counter_offer.text)
	_counter_offer.clear()


func set_battlefield_alerts_active(active: bool) -> void:
	if active != _battlefield_alerts_active and _worker_undo_button != null and _worker_undo_button.visible:
		_queue_mobile_layout_refresh()
	_battlefield_alerts_active = active
	_refresh_notification_visibility()


func _refresh_notification_visibility() -> void:
	if _notification_container == null:
		return
	# A sheet owns the reading space. Keep existing message lifetimes, so only
	# still-current feedback returns on close; raid cards retain their own lane.
	# Compact View/More/Queue controls keep their contextual gesture feedback.
	var sheet_open: bool = _secondary_surface in [SecondarySurface.ECONOMY, SecondarySurface.ARMY, SecondarySurface.INFO, SecondarySurface.HELP, SecondarySurface.WORLD_CONTEXT]
	# Raid cards live in the alert column; toasts have their own lane beside it.
	# L2: placing a building owns the field too. Toasts sat right over the ghost
	# beside the Town Center; a red footprint explains itself on the ghost and
	# the status line, and the lane returns (lifetimes kept) once it is placed.
	_notification_container.visible = not sheet_open and _ui_modal_state == UIModalState.NONE and not _placement_mode_active
	_refresh_advisory_hold()
	if not _counter_offer.is_empty() and not _counter_offer.text.is_empty():
		if not _counter_field_available() or (_counter_offer.recruit and _secondary_surface == SecondarySurface.RECRUIT):
			_retire_counter_offer()


## True while the guided lesson banner is showing its instruction.
func is_guidance_on_screen() -> bool:
	return _progression_hint_panel != null and _progression_hint_panel.is_visible_in_tree()


## One advisory at a time: the guided step outranks contextual hints, and a
## hidden lane holds them too, so they wait rather than expire unseen.
func _refresh_advisory_hold() -> void:
	if _notification_container == null:
		return
	var guidance_showing: bool = _progression_hint_panel != null and _progression_hint_panel.visible
	_notification_container.set_hints_held(guidance_showing or not _notification_container.visible)


# --- Hotkey Reference Panel ---

func _create_hotkey_panel() -> void:
	_hotkey_panel = PanelContainer.new()
	_hotkey_panel.theme = ($Root as Control).theme
	_hotkey_panel.add_theme_stylebox_override("panel", FieldStyle.surface(16))
	_hotkey_panel.set_anchors_preset(Control.PRESET_CENTER)
	_hotkey_panel.offset_left = -180
	_hotkey_panel.offset_right = 180
	_hotkey_panel.offset_top = -200
	_hotkey_panel.offset_bottom = 200
	_hotkey_panel.visible = false
	_hotkey_panel.process_mode = Node.PROCESS_MODE_ALWAYS

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)

	var title := Label.new()
	title.text = "Field guide"
	KingdomTheme.apply_heading(title, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(title)
	# Ordinary tap-access rows teach symbols without a hover or long press.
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
		var explanation := Label.new()
		explanation.text = "%s — %s" % [entry[1], entry[2]]
		explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		explanation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		explanation.add_theme_font_size_override("font_size", 13)
		row.add_child(explanation)
		vbox.add_child(row)
	var keyboard_heading := Label.new()
	keyboard_heading.text = "Keyboard shortcuts [F2]"
	KingdomTheme.apply_eyebrow(keyboard_heading)
	vbox.add_child(keyboard_heading)

	var hotkeys: Array = [
		["Q", "Train unit (from selected building)"],
		["B", "Toggle build menu"],
		["H", "Select Town Center"],
		["M", "Select fighters"],
		["F", "Find/center on fighters"],
		[".", "Cycle idle villagers"],
		["R", "Arm patrol command"],
		["G", "Toggle stance (Aggr/Stand)"],
		["T", "Stop selected units"],
		["Del", "Demolish selected building"],
		["Ctrl+A", "Select all own units"],
		["Ctrl+1-9", "Save control group"],
		["1-9", "Recall control group"],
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
		vbox.add_child(hbox)

	var outer := VBoxContainer.new()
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
	var hold_help := Label.new()
	hold_help.text = "Hold recruitment to queue; release to stop. Hold Age Up for requirements.\nHold More, slide to preview, release to choose.\nReturn to the center or outside to cancel.\nInfo opens these explanations by tapping.\nDisable hold shortcuts in Settings."
	hold_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hold_help.add_theme_font_size_override("font_size", 12)
	vbox.add_child(hold_help)
	scroll.add_child(vbox)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hotkey_panel.add_child(outer)
	add_child(_hotkey_panel)


func _toggle_hotkey_panel() -> void:
	_set_secondary_surface(SecondarySurface.NONE if _secondary_surface == SecondarySurface.HELP else SecondarySurface.HELP)


# --- Sacred Site Timer ---

func _create_sacred_site_label() -> void:
	var root_ctrl: Control = $Root
	_sacred_site_panel = PanelContainer.new()
	_sacred_site_panel.name = "SacredSiteChip"
	_sacred_site_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_sacred_site_panel.offset_top = 110
	_sacred_site_panel.offset_bottom = 158
	_sacred_site_panel.offset_left = -118
	_sacred_site_panel.offset_right = 118
	_sacred_site_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	_sacred_site_panel.visible = false
	var chip_style := StyleBoxFlat.new()
	chip_style.bg_color = KingdomTheme.INK
	chip_style.border_color = KingdomTheme.BORDER
	chip_style.set_border_width_all(1)
	chip_style.set_corner_radius_all(12)
	chip_style.set_content_margin_all(0)
	_sacred_site_panel.add_theme_stylebox_override("panel", chip_style)
	_sacred_site_button = Button.new()
	_sacred_site_button.name = "SacredSiteButton"
	_sacred_site_button.flat = true
	_sacred_site_button.focus_mode = Control.FOCUS_NONE
	_sacred_site_button.custom_minimum_size = Vector2(0.0, MOBILE_ACTION_BUTTON_HEIGHT)
	_sacred_site_button.pressed.connect(func() -> void: sacred_site_pressed.emit())
	_sacred_site_panel.add_child(_sacred_site_button)
	_sacred_site_label = Label.new()
	_sacred_site_label.name = "SacredSiteLabel"
	_sacred_site_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sacred_site_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sacred_site_label.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	_sacred_site_label.add_theme_font_size_override("font_size", 13)
	_sacred_site_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sacred_site_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sacred_site_label.offset_right = -4.0
	_sacred_site_button.add_child(_sacred_site_label)
	root_ctrl.add_child(_sacred_site_panel)
	CommandIcons.apply(_sacred_site_button, "sacred", "Sacred Site")
	_sacred_site_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_sacred_march = SacredMarch.new()
	root_ctrl.add_child(_sacred_march)
	_sacred_march.visibility_changed.connect(func() -> void:
		if _match_learning_active and is_inside_tree():
			sacred_lesson_changed.emit())
	_sacred_march.contact_started.connect(func() -> void: world_gesture_cancel_requested.emit())
	_sacred_march.march_requested.connect(func() -> void:
		if _can_march_to_sacred():
			sacred_march_requested.emit()
		else:
			_sacred_march.retire())


func _set_sacred_army_count(count: int) -> void:
	if _sacred_army_count == count:
		return
	_sacred_army_count = count
	_unit_more_button.queue_redraw()
	if count > 0:
		_sacred_march.update_count(count)
	else:
		_sacred_march.retire()
	if not _sacred_site_status.is_empty():
		_refresh_sacred_locator()


func _sacred_view_available() -> bool:
	return GameManager.current_state == GameManager.GameState.PLAYING and _sacred_march.slot_available \
		and _unit_command_mode == "smart" \
		and _sacred_site_panel.is_visible_in_tree() and _ui_modal_state == UIModalState.NONE \
		and _secondary_surface == SecondarySurface.NONE and not _placement_mode_active \
		and not _area_selection_armed and not _hold_chooser_active and _active_hold_component == null


func remember_sacred_view(destination: Vector2) -> void:
	if _sacred_view_available() and _strategy_overview:
		var army := _strategy_overview.rail.get_node("ArmyButton") as Button
		if army.is_visible_in_tree() and not army.disabled:
			_sacred_march.remember_view(destination, army.get_global_rect())


func take_sacred_view_for_army() -> bool:
	return _sacred_view_available() and _sacred_march.take_army_view()


func _can_march_to_sacred() -> bool:
	return _sacred_view_available() and _sacred_army_count > 0 and _unit_commands_authorized


func offer_sacred_march(destination: Vector2) -> void:
	if _can_march_to_sacred():
		# Army selection retires the old roster and its rail bounds. The
		# refreshed offer must also follow a later reinforcement tap.
		remember_sacred_view(destination)
		_sacred_march.offer(destination, _sacred_army_count)


func report_sacred_march(count: int) -> void:
	_sacred_march.report(count)
	if _match_learning_active:
		sacred_lesson_changed.emit()


func get_sacred_lesson_controls() -> Dictionary:
	return {
		"selected": _sacred_army_count > 0,
		"slot": _sacred_march.slot_available,
		"offered": _sacred_march.visible and not _sacred_march.disabled and _can_march_to_sacred(),
		"blocked": _placement_mode_active or _unit_command_mode != "smart",
	}


func _refresh_sacred_locator() -> void:
	var clock_text := _sacred_site_status_line(_sacred_site_status, _sacred_army_count > 0)
	var cue := "Tap to view."
	if _sacred_army_count > 0 and _sacred_march.slot_available:
		cue += " Then tap March to send your selected fighters."
	_sacred_site_label.text = clock_text
	_sacred_site_button.accessibility_name = "Sacred Site. " + clock_text.replace("\n", ". ") + ". " + cue
	_sacred_site_button.tooltip_text = _sacred_site_instructions(_sacred_site_status)
	if _sacred_army_count > 0:
		_sacred_site_button.tooltip_text += "\n" + cue


func update_sacred_site_timer(player_id: int, remaining: float, total: float) -> void:
	# HUD-only previews simulate a live clock. Gameplay publishes its actual
	# clock and phase independently, including the first frame after capture.
	update_sacred_site_status({
		"phase": "holding" if player_id >= 0 else "neutral",
		"clock_ticking": player_id >= 0,
		"owner": player_id,
		"remaining": remaining,
		"total": total,
		"capture_progress": 1.0 if player_id >= 0 else 0.0,
	})


## A notice belongs to one phase and owner. Use the same public status as
## the chip, including on replicas where no local capture signal fires.
func show_sacred_notice(message: String, color: Color, action: Callable = Callable()) -> void:
	if not _sacred_notice_format.is_empty():
		dismiss_notification(_sacred_notice_text(_sacred_site_status))
	_sacred_notice_format = message
	show_notification(_sacred_notice_text(_sacred_site_status), color, 8.0 if action.is_valid() else NOTIFICATION_DURATION, action)


func _sacred_notice_text(status: Dictionary) -> String:
	return _sacred_notice_format.replace("%s", _sacred_clock(float(status.get("remaining", 0.0))))


func _refresh_sacred_notice(status: Dictionary) -> void:
	if _sacred_notice_format.is_empty():
		return
	var previous := _sacred_notice_text(_sacred_site_status)
	if status.get("phase") != _sacred_site_status.get("phase") or status.get("owner") != _sacred_site_status.get("owner") \
			or status.get("match_mode") != _sacred_site_status.get("match_mode") or float(status.get("remaining", 0.0)) <= 0.0:
		dismiss_notification(previous)
		_sacred_notice_format = ""
		return
	var current := _sacred_notice_text(status)
	if current != previous and not _notification_container.update_text(previous, current):
		_sacred_notice_format = ""


func update_sacred_site_status(status: Dictionary) -> void:
	if _sacred_site_label == null:
		return
	var was_relevant: bool = _sacred_chip_relevant()
	var phase: String = str(status.get("phase", "neutral"))
	var owner: int = int(status.get("owner", -1))
	# Capture and its decay share one public phase. Compare only consecutive
	# readings for the same claimant, never units hidden in the fog.
	if phase != "capturing" or _sacred_site_status.get("phase") != phase or _sacred_site_status.get("owner") != owner:
		_sacred_claim_falling = false
	elif status.get("capture_progress") != _sacred_site_status.get("capture_progress"):
		_sacred_claim_falling = float(status.get("capture_progress", 0.0)) < float(_sacred_site_status.get("capture_progress", 0.0))
	# The lesson also refreshes once a second. Match the public clock's
	# direction immediately, without refreshing on every percentage or tick.
	var lesson_changed: bool = _match_learning_active and (
		phase != _sacred_site_status.get("phase") or owner != _sacred_site_status.get("owner")
		or status.get("draining") != _sacred_site_status.get("draining")
		or status.get("clock_ticking") != _sacred_site_status.get("clock_ticking")
		or (float(status.get("wake_remaining", 0.0)) > 0.0) != (float(_sacred_site_status.get("wake_remaining", 0.0)) > 0.0)
	)
	_refresh_sacred_notice(status)
	_sacred_site_status = status.duplicate()
	_refresh_sacred_locator()
	var color := KingdomTheme.PARCHMENT
	if phase in ["contested", "neutralizing", "unguarded"]:
		color = KingdomTheme.AMBER
	elif owner == 0:
		color = KingdomTheme.TEAL
	elif owner == 1:
		color = KingdomTheme.RUST.lightened(0.36)
	_sacred_site_label.add_theme_color_override("font_color", color)
	if _selection_kind == "sacred":
		show_sacred_site_selection(status)
	if was_relevant != _sacred_chip_relevant():
		_queue_mobile_layout_refresh()
	if lesson_changed:
		sacred_lesson_changed.emit()


## The Sacred chip earns its place only when the site matters: someone owns
## or is taking it, a fight is on, or its victory clock opens within two
## minutes (or already has). Selecting fighters also makes a quiet early
## site locatable. Its ring and minimap marker are public in either mode.
const SACRED_CHIP_LEAD_SECONDS := 120.0

func _sacred_chip_relevant() -> bool:
	if _sacred_site_status.is_empty():
		return false
	if _sacred_army_count > 0 or int(_sacred_site_status.get("owner", -1)) >= 0:
		return true
	if str(_sacred_site_status.get("phase", "neutral")) != "neutral":
		return true
	return float(_sacred_site_status.get("wake_remaining", 0.0)) <= SACRED_CHIP_LEAD_SECONDS


## The owner can also be a claimant. A capture percentage, a countdown to
## opening and a countdown to victory describe three different things.
func _sacred_site_status_line(status: Dictionary, army_locator: bool = false) -> String:
	var owner: int = int(status.get("owner", -1))
	var side := "You" if owner == 0 else "Rival"
	var race: bool = int(status.get("match_mode", SkirmishData.MatchMode.STANDARD)) == SkirmishData.MatchMode.QUICK_CONTROL
	var phase: String = str(status.get("phase", "neutral"))
	var percent := clampi(floori(float(status.get("capture_progress", 0.0)) * 100.0), 0, 100)
	var title := "Neutral"
	var action := "Tap to view"
	match phase:
		"capturing":
			title = "%s claim %d%%" % ["Your" if owner == 0 else "Rival", percent]
			action = "Stay in the ring" if owner == 0 else "Enter to contest"
			if _sacred_claim_falling:
				title = "%s · %d%% left" % [side, percent]
				action = "Return to ring" if owner == 0 else "Take the site"
		"contested":
			title = side + " · contested" if owner >= 0 else "Contested"
			action = "Clear the ring"
		"neutralizing":
			title = side + " · losing site"
			action = "%d%% left" % percent
		"unguarded":
			title = side + " · no guard"
			action = "Bring a fighter" if owner == 0 else "Take the site"
		"waiting", "holding":
			title = "You hold" if owner == 0 else "Rival holds"
			action = "Clock paused"
	var wake: float = float(status.get("wake_remaining", 0.0))
	if army_locator and phase == "neutral":
		title = "View Sacred" if wake > 0.0 else "Sacred Site"
	var remaining: float = float(status.get("remaining", 0.0))
	if not race and wake > 0.0:
		if phase == "waiting":
			title = "You earn gold" if owner == 0 else "Rival earns gold"
		action = "Scoring in " + _sacred_clock(wake)
	elif phase == "holding" and owner >= 0 and bool(status.get("clock_ticking", false)):
		title = ("You win in " if owner == 0 else "Rival wins in ") + _sacred_clock(remaining)
		action = "Keep a fighter" if owner == 0 else "Enter to contest"
	elif not race and owner >= 0 and (bool(status.get("draining", false)) or phase == "holding"):
		# Keep the same time to victory on the first frame of a claim and
		# when the countdown reverses. Neither state is scoring yet.
		title = ("You need " if owner == 0 else "Rival needs ") + _sacred_clock(remaining)
		match phase:
			"contested": action = "Contested · drain"
			"unguarded": action = "No guard · drain"
			"neutralizing": action = "Losing site · drain"
			_: action = "Keep a fighter" if owner == 0 else "Enter to contest"
	if race and owner in [0, 1] and phase in ["holding", "contested", "neutralizing"]:
		var banks: Array = status.get("control_banks", [0.0, 0.0])
		action = _sacred_clock(floorf(float(banks[owner]))) + " banked"
	return title + "\n" + action


func _sacred_clock(seconds: float) -> String:
	var whole_seconds: int = maxi(0, ceili(seconds))
	return "%d:%02d" % [int(whole_seconds / 60.0), whole_seconds % 60]


func _sacred_bank_summary(status: Dictionary) -> String:
	var banks: Array = status.get("control_banks", [0.0, 0.0])
	return "You %s · Enemy %s" % [_sacred_clock(floorf(float(banks[0]))), _sacred_clock(floorf(float(banks[1])))]


func _sacred_site_instructions(status: Dictionary) -> String:
	var mode: int = int(status.get("match_mode", SkirmishData.MatchMode.STANDARD))
	var total := _sacred_clock(float(status.get("total", SkirmishData.get_sacred_target(mode))))
	var headline := _sacred_site_status_line(status).replace("\n", " · ")
	if mode == SkirmishData.MatchMode.QUICK_CONTROL:
		return "%s\nBanked time · %s\n\nBank %s to win. Any unit can capture. Control keeps scoring even if you leave. Contests and takeovers pause scoring. Both sides keep their bank when the site changes hands." % [headline, _sacred_bank_summary(status), total]
	return "%s\n\nScouts, villagers and fighters can capture. Uncontested control pays gold. Scoring opens at %s. Keep a fighter inside and enemies out for %s to win. An unguarded or contested site drains progress, increasing the time needed. Losing the site resets it." % [headline, _sacred_clock(SkirmishData.SACRED_VICTORY_WAKE_SECONDS), total]


func show_sacred_site_selection(status: Dictionary) -> void:
	if _ui_modal_state == UIModalState.PAUSE_MENU:
		return
	var first_selection: bool = _selection_kind != "sacred"
	if first_selection:
		clear_selection()
		_selection_context_active = true
		_selection_kind = "sacred"
		_selection_portrait = CommandIcons.get_icon("sacred")
		_selection_full_name = "Sacred Site"
		selection_name.text = _selection_full_name
	selection_name.tooltip_text = _sacred_site_instructions(status)
	var capture_percent: int = clampi(floori(float(status.get("capture_progress", 0.0)) * 100.0), 0, 100)
	_set_selection_meter(capture_percent, 100.0, "Capture %d%%" % capture_percent, "Capture progress: %d%%" % capture_percent)
	var phase: String = str(status.get("phase", "neutral"))
	_set_selection_meter_color(KingdomTheme.RUST if int(status.get("owner", -1)) == 1 else KingdomTheme.TEAL)
	var owner_name: String = "You" if int(status.get("owner", -1)) == 0 else "Enemy"
	var mode: int = int(status.get("match_mode", SkirmishData.MatchMode.STANDARD))
	if mode == SkirmishData.MatchMode.QUICK_CONTROL:
		var target := _sacred_clock(float(status.get("total", SkirmishData.get_sacred_target(mode))))
		selection_details.text = "%s\nBank %s · %s" % [_sacred_bank_summary(status), target, phase.capitalize()]
	elif float(status.get("wake_remaining", 0.0)) > 0.0 or _sacred_claim_falling:
		selection_details.text = _sacred_site_status_line(status)
	else:
		match phase:
			"capturing": selection_details.text = "%s %d%%\n%s" % [owner_name, capture_percent, "Stay in ring" if int(status.get("owner", -1)) == 0 else "Enter to contest"]
			"holding":
				if bool(status.get("clock_ticking", false)):
					var clock := _sacred_clock(float(status.get("remaining", 0.0)))
					selection_details.text = "%s · %s\n%s" % [owner_name, clock, "Keep a fighter" if int(status.get("owner", -1)) == 0 else "Enter to contest"]
				else:
					selection_details.text = _sacred_site_status_line(status)
			"unguarded": selection_details.text = "%s · no guard\n%s" % [owner_name, "Bring a fighter" if int(status.get("owner", -1)) == 0 else "Take the site"]
			"contested": selection_details.text = "Contested\nClear enemies"
			"neutralizing": selection_details.text = "Disrupted\nStay in ring"
			"neutral": selection_details.text = "Neutral\nEnter ring"
			_: selection_details.text = _sacred_site_status_line(status)
	selection_details.tooltip_text = selection_name.tooltip_text
	if _secondary_surface == SecondarySurface.INFO and _info_title.text == _selection_full_name:
		_info_body.text = selection_details.tooltip_text
	if first_selection:
		_queue_mobile_layout_refresh()


# --- Score Display ---

func _create_score_label() -> void:
	var root_ctrl: Control = $Root
	_score_label = Label.new()
	_score_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_score_label.offset_left = -280
	_score_label.offset_right = -170
	_score_label.offset_top = 8
	_score_label.offset_bottom = 28
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_label.add_theme_font_size_override("font_size", 13)
	_score_label.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	_score_label.text = "Score: 0"
	_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(_score_label)


func _refresh_score_visibility(_viewport_size: Vector2) -> void:
	if _score_label == null:
		return
	# The rail prioritizes economy, objective and clock. Comparative scores
	# belong in the results ledger, keeping this space clear at every size.
	_score_label.visible = false


func _create_minimap_hint() -> void:
	if _minimap_hint_label != null:
		return
	_minimap_hint_label = Label.new()
	_minimap_hint_label.name = "MinimapHintLabel"
	_minimap_hint_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_minimap_hint_label.offset_left = 0
	_minimap_hint_label.offset_right = 0
	_minimap_hint_label.offset_top = 2
	_minimap_hint_label.offset_bottom = 18
	_minimap_hint_label.anchor_top = 0.0
	_minimap_hint_label.anchor_bottom = 0.0
	_minimap_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_minimap_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_minimap_hint_label.add_theme_font_size_override("font_size", 11)
	_minimap_hint_label.add_theme_color_override("font_color", Color(0.98, 0.94, 0.8))
	# No standing caption: the minimap reads as a map, and a tap moves the
	# camera there. set_minimap_hint() can still raise a transient line.
	_minimap_hint_label.text = ""
	_minimap_hint_label.visible = false
	_minimap_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap_bg.add_child(_minimap_hint_label)


func _create_progression_hint() -> void:
	if _progression_hint_panel != null:
		return
	_progression_hint_panel = PanelContainer.new()
	_progression_hint_panel.name = "ProgressionHintPanel"
	_progression_hint_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_progression_hint_panel.offset_left = -180
	_progression_hint_panel.offset_right = 180
	_progression_hint_panel.offset_top = 48
	_progression_hint_panel.offset_bottom = 102
	_progression_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progression_hint_panel.visible = false
	var hint_style: StyleBoxFlat = KingdomTheme.panel_style()
	hint_style.set_content_margin_all(3)
	_progression_hint_panel.add_theme_stylebox_override("panel", hint_style)
	var row := HBoxContainer.new()
	row.name = "GuidanceRow"
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progression_hint_panel.add_child(row)
	_progression_hint_label = Label.new()
	_progression_hint_label.name = "ProgressionHintLabel"
	_progression_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progression_hint_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_progression_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progression_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_progression_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progression_hint_label.max_lines_visible = 2
	_progression_hint_label.clip_text = true
	_progression_hint_label.add_theme_font_size_override("font_size", 14)
	_progression_hint_label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	_progression_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_progression_hint_label)
	_guidance_dismiss_button = Button.new()
	_guidance_dismiss_button.name = "DismissGuidanceButton"
	_guidance_dismiss_button.text = "Skip"
	_guidance_dismiss_button.custom_minimum_size = Vector2(52, 48)
	_guidance_dismiss_button.tooltip_text = "End guided opener"
	_guidance_dismiss_button.visible = false
	_guidance_dismiss_button.pressed.connect(_on_guidance_dismiss_pressed)
	row.add_child(_guidance_dismiss_button)
	$Root.add_child(_progression_hint_panel)


func _on_guidance_dismiss_pressed() -> void:
	AudioManager.play_ui("button_click")
	guidance_dismissed.emit()


func update_score(score: int, enemy_score: int = 0) -> void:
	if _score_label:
		_score_label.text = "Score: %d / %d" % [score, enemy_score]


# --- Military Count ---

func update_military_count(count: int) -> void:
	_last_military_count = count
	var can_show_guided_shortcuts: bool = not _early_game_ui_active or _guided_military_shortcuts_visible
	var show_shortcuts: bool = (
		can_show_guided_shortcuts
		and _strategy_overview == null
		and not _placement_mode_active
		and (count > 0 or _pending_military_shortcut)
		and (not _is_phone_context() or not _selection_context_active)
	)
	var layout_changed: bool = false
	if _select_military_button:
		var was_visible: bool = _select_military_button.visible
		_select_military_button.visible = show_shortcuts
		layout_changed = layout_changed or was_visible != _select_military_button.visible
		if _mobile_compact_labels:
			_select_military_button.text = "Fighters %d" % count if count > 0 else "Fighters"
		else:
			_select_military_button.text = "Fighters: %d [M]" % count if count > 0 else "Fighters [M]"
		_select_military_button.disabled = count <= 0
		_select_military_button.accessibility_name = "Select %d fighters. Scouts keep their own orders." % count
	if _find_army_button:
		var was_find_visible: bool = _find_army_button.visible
		_find_army_button.visible = show_shortcuts and count > 0 and not _mobile_compact_labels
		layout_changed = layout_changed or was_find_visible != _find_army_button.visible
		if _mobile_compact_labels:
			_find_army_button.text = "Find %d" % count
		else:
			_find_army_button.text = "Find Army: %d [F]" % count
		_find_army_button.disabled = count <= 0
		_find_army_button.accessibility_name = "Find army: view %d fighters without moving units or including Scouts." % count
	if layout_changed:
		var viewport_size: Vector2 = get_viewport().get_visible_rect().size
		apply_mobile_layout(viewport_size, _get_safe_area_rect(viewport_size))
	_refresh_touch_target_diagnostics()


func update_villager_tasks(food: int, wood: int, gold: int, building: int) -> void:
	if _villager_task_hbox == null:
		return
	var phone: bool = _is_phone_context()
	var entries: Array = [
		["Workers", "Workers", KingdomTheme.MUTED, 1 if phone else 0],
		["Food", "Food %d" % food if phone else "F:%d" % food, Color(0.95, 0.40, 0.30), 1 if phone else food],
		["Wood", "Wood %d" % wood if phone else "W:%d" % wood, Color(0.50, 0.78, 0.35), 1 if phone else wood],
		["Gold", "Gold %d" % gold if phone else "G:%d" % gold, Color(0.98, 0.88, 0.25), 1 if phone else gold],
		["Build", "Build %d" % building if phone else "B:%d" % building, Color(0.70, 0.70, 0.85), building],
	]
	for entry in entries:
		var lbl: Label = _villager_task_hbox.get_node_or_null(str(entry[0])) as Label
		if lbl == null:
			lbl = Label.new()
			lbl.name = str(entry[0])
			lbl.add_theme_font_size_override("font_size", 13)
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_villager_task_hbox.add_child(lbl)
		lbl.text = str(entry[1])
		lbl.visible = int(entry[3]) > 0
		lbl.add_theme_color_override("font_color", entry[2])
	_queue_mobile_layout_refresh()


# --- Secondary disclosure and HUD hold coordination ---

func get_secondary_surface_name() -> String:
	return SecondarySurface.keys()[_secondary_surface].to_lower()


func close_secondary_surface() -> bool:
	_prune_hold_components()
	var had_surface: bool = _secondary_surface != SecondarySurface.NONE or _queue_navigation_intent >= 0
	_cancel_queue_navigation_press()
	for component: Node in _hold_components:
		if is_instance_valid(component) and bool(component.call("is_gesture_active")):
			had_surface = true
	_set_secondary_surface(SecondarySurface.NONE)
	_cancel_hud_holds("surface dismissed")
	return had_surface


func set_selection_context_revision(revision: int, automatic_cleanup: bool = false, fighters_remain: bool = false) -> void:
	if revision == _selection_context_revision:
		return
	_selection_context_revision = revision
	if _select_half_button.has_focus():
		_select_half_button.release_focus()
	if _select_wounded_button.has_focus():
		_select_wounded_button.release_focus()
	if not automatic_cleanup or not fighters_remain:
		_sacred_march.retire()
	if not automatic_cleanup:
		_reset_selection_type_chips()
	# Only the orders for surviving fighters share a contact across revisions.
	# Preserve their receipt too, so a repeat after another loss stays on it.
	# Quick Build also uses MORE for its chooser and must still be canceled.
	if automatic_cleanup and fighters_remain and _unit_commands_authorized and not _is_build_hold(_active_hold_component) \
			and (_secondary_surface == SecondarySurface.MORE or _more_hold.is_gesture_active() or _fighter_receipt_until > 0):
		_cancel_queue_navigation_press()
		_cancel_hud_holds("selection changed", _fall_back_hold if _fall_back_hold.is_gesture_active() else _more_hold)
		return
	_more_context_revision = revision
	if automatic_cleanup and _secondary_surface == SecondarySurface.NONE:
		for drag: ATTACK_DRAG in _selection_chip_drags.values():
			if drag.keep_chip_tap_after_loss():
				_cancel_hud_holds("selection changed", drag)
				return
	# Management orders belong to the player. Casualties must not remove a
	# paid target from under a finger or reset the production scroll.
	if automatic_cleanup and _secondary_surface in [SecondarySurface.ECONOMY, SecondarySurface.ARMY, SecondarySurface.RECRUIT]:
		_cancel_queue_navigation_press()
	else:
		close_secondary_surface()
		# A collapsed dock is a choice about one selection: a fresh selection
		# opens with its orders showing (casualty cleanup keeps the choice).
		set_dock_collapsed(false)
	_cancel_hud_holds("selection changed")


func notify_world_gesture_started() -> bool:
	_cancel_queue_navigation_press()
	# Called only after actual world admission; GUI contacts cannot collapse a
	# reading surface. Blocking outside contacts belong to the dismissal shield.
	if _secondary_surface in [SecondarySurface.MORE, SecondarySurface.QUEUE, SecondarySurface.RECRUIT]:
		close_secondary_surface()
	return false


func begin_world_context() -> bool:
	if _ui_modal_state != UIModalState.NONE or _placement_mode_active:
		world_context_close_requested.emit()
		return false
	_set_secondary_surface(SecondarySurface.WORLD_CONTEXT)
	return true


func end_world_context() -> void:
	_world_context_rect = Rect2()
	if _secondary_surface == SecondarySurface.WORLD_CONTEXT:
		_set_secondary_surface(SecondarySurface.NONE)


func set_world_context_rect(bounds: Rect2) -> void:
	_world_context_rect = bounds


func _set_secondary_surface(surface: SecondarySurface, preserve_queue_scroll: bool = false, keep_hold: bool = false, counter_role: int = -1) -> void:
	var modal_inspection: bool = (surface == SecondarySurface.INFO and (_active_hold_component != null or _info_from_build_menu) and _ui_modal_state == UIModalState.BUILD_MENU) or (surface == SecondarySurface.HELP and _ui_modal_state == UIModalState.PAUSE_MENU)
	if surface != SecondarySurface.NONE and (_placement_mode_active or (_ui_modal_state != UIModalState.NONE and not modal_inspection)):
		return
	if surface == SecondarySurface.MORE and not _unit_commands_authorized and not _is_build_hold(_active_hold_component):
		return
	if surface == SecondarySurface.RECRUIT:
		# A witnessed counter can outlive the last selected fighter. Only its
		# still-visible offer may open the tray without the ordinary launcher.
		if counter_role >= 0:
			if not _counter_field_available() or _counter_offer.get("role", -1) != counter_role \
					or not _counter_offer.recruit or not _notification_container.is_showing(_counter_offer.text) \
					or not _strategy_overview.has_field_producer(counter_role):
				return
		elif not _unit_commands_authorized or _selection_selected_fighters <= 0 or not _unit_recruit_button.is_visible_in_tree():
			return
	if surface == SecondarySurface.QUEUE and (not queue_container.visible or not is_instance_valid(_selected_building_ref)):
		return
	var previous: SecondarySurface = _secondary_surface
	if surface in [SecondarySurface.MORE, SecondarySurface.INFO, SecondarySurface.HELP, SecondarySurface.WORLD_CONTEXT]:
		_cancel_queue_navigation_press()
	_secondary_surface = surface
	_fighter_receipt_until = 0
	_unit_fall_back_button.hide()
	_select_half_button.hide()
	_select_wounded_button.hide()
	_wounded_selection_confirmed = false
	_wounded_retry = false
	_retreat_review_until = 0
	if surface != SecondarySurface.NONE:
		_sacred_march.retire()
	_refresh_progression_hint_visibility()
	_refresh_notification_visibility()
	if surface != SecondarySurface.INFO:
		_info_from_build_menu = false
	if not keep_hold:
		_cancel_hud_holds("replacement surface")
	# Assign first: synchronous popup-close callbacks must not replace the next
	# requested surface with NONE while the old presentation is being retired.
	if previous == SecondarySurface.WORLD_CONTEXT and surface != previous:
		_world_context_rect = Rect2()
		world_context_close_requested.emit()
	if surface != SecondarySurface.QUEUE:
		_queue_navigation_revision += 1
		_queue_view_requested = false
		_queue_view_offset = 0
		if previous == SecondarySurface.QUEUE:
			command_scroll.scroll_horizontal = 0
	elif previous != SecondarySurface.QUEUE or not preserve_queue_scroll:
		_queue_navigation_revision += 1
		_queue_view_requested = true
		_queue_view_offset = maxi(0, command_scroll.scroll_horizontal - int(queue_container.position.x)) if preserve_queue_scroll else 0
		if not preserve_queue_scroll:
			command_scroll.scroll_horizontal = int(queue_container.position.x)
	_advanced_commands_open = surface == SecondarySurface.MORE
	if _unit_more_button:
		_unit_more_button.set_pressed_no_signal(_advanced_commands_open)
	if _unit_recruit_button:
		_unit_recruit_button.set_pressed_no_signal(surface == SecondarySurface.RECRUIT)
	if previous != surface:
		_refresh_selection_type_chips()
	if _advanced_command_panel:
		_advanced_command_panel.visible = _advanced_commands_open and not _hold_chooser_active and _unit_commands_authorized
	if surface == SecondarySurface.HELP:
		# The HUD enters the tree before the match rules are initialized.
		if not _hotkey_panel:
			_create_hotkey_panel()
			_layout_secondary_cards()
		# Hit testing follows tree order. Other sheets can raise the shield
		# after startup, so put the Guide above it on every open.
		move_child(_hotkey_panel, -1)
	if _hotkey_panel:
		_hotkey_panel.visible = surface == SecondarySurface.HELP
		_hotkey_panel.z_index = 120 if _ui_modal_state == UIModalState.PAUSE_MENU else 60
	if _info_panel:
		_info_panel.visible = surface == SecondarySurface.INFO and _active_hold_component == null
	if _strategy_overview:
		_strategy_overview.set_surface(get_secondary_surface_name())
	if surface != SecondarySurface.MORE:
		_hold_chooser_active = false
	_refresh_dismissal_shield()
	_queue_mobile_layout_refresh()
	if previous != surface:
		secondary_surface_changed.emit(get_secondary_surface_name())


func _create_secondary_surface_controls() -> void:
	_secondary_dismissal_shield = DISMISS_SHIELD_SCRIPT.new()
	_secondary_dismissal_shield.name = "SecondaryDismissalShield"
	_secondary_dismissal_shield.z_index = 50
	add_child(_secondary_dismissal_shield)
	_secondary_dismissal_shield.connect("dismiss_requested", close_secondary_surface)
	_info_panel = PanelContainer.new()
	_info_panel.name = "SelectionInfoPanel"
	_info_panel.theme = ($Root as Control).theme
	_info_panel.z_index = 60
	_info_panel.visible = false
	_info_panel.add_theme_stylebox_override("panel", KingdomTheme.panel_style())
	add_child(_info_panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	_info_panel.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	_info_title = Label.new()
	_info_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_title.add_theme_font_size_override("font_size", 16)
	_info_title.clip_text = true
	header.add_child(_info_title)
	var close_button := Button.new()
	close_button.name = "InfoCloseButton"
	close_button.theme = _info_panel.theme
	CommandIcons.apply(close_button, "close", "Close information")
	close_button.custom_minimum_size = Vector2(48, 48)
	close_button.pressed.connect(close_secondary_surface)
	header.add_child(close_button)
	_info_actions = HBoxContainer.new()
	_info_actions.name = "InfoActions"
	_info_actions.add_theme_constant_override("separation", 8)
	_info_actions.visible = false
	content.add_child(_info_actions)
	var scroll := ScrollContainer.new()
	scroll.name = "InfoScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_info_body = Label.new()
	_info_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_body.add_theme_font_size_override("font_size", 13)
	scroll.add_child(_info_body)
	# The whole existing summary is the 48px Info target, with a small visible
	# header handle. It consumes no additional command-row width or dock height.
	_selection_name_header = HBoxContainer.new()
	_selection_name_header.name = "SelectionNameHeader"
	_selection_name_header.add_theme_constant_override("separation", 6)
	selection_info_column.add_child(_selection_name_header)
	selection_info_column.move_child(_selection_name_header, 0)
	selection_name.reparent(_selection_name_header)
	selection_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var info_handle := TextureRect.new()
	info_handle.texture = CommandIcons.get_icon("info")
	info_handle.custom_minimum_size = Vector2(20, 20)
	info_handle.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	info_handle.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	info_handle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_handle.modulate = KingdomTheme.AMBER
	_selection_name_header.add_child(info_handle)
	_selection_info_button = Button.new()
	_selection_info_button.name = "SelectionInfoButton"
	_selection_info_button.flat = true
	_selection_info_button.focus_mode = Control.FOCUS_NONE
	_selection_info_button.z_index = 1
	_selection_info_button.tooltip_text = "Info: names, costs, roles and current orders"
	for style_name: String in ["normal", "hover", "pressed", "focus"]:
		_selection_info_button.add_theme_stylebox_override(style_name, StyleBoxEmpty.new())
	_selection_info_button.pressed.connect(_show_selection_information)
	$Root.add_child(_selection_info_button)
	_attach_hud_hold(_unit_more_button, _selection_information, _more_hold_choices)
	_more_hold = _unit_more_button.get_meta("hud_hold_control")
	_attach_hud_hold(_select_half_button, Callable())
	(_select_half_button.get_meta("hud_hold_control") as HUDHoldControl).hold_enabled = false
	_attach_hud_hold(_select_wounded_button, Callable())
	var wounded_hold := _select_wounded_button.get_meta("hud_hold_control") as HUDHoldControl
	wounded_hold.hold_enabled = false
	wounded_hold.ownership_started.connect(_begin_wounded_filter.unbind(1))
	# Mouse and touch releases can fire in either order. Allow the ordinary
	# pressed signal to apply a valid selection before showing the retry.
	wounded_hold.ownership_finished.connect(_refresh_wounded_retry.unbind(1), CONNECT_DEFERRED)
	_attach_hud_hold(_unit_fall_back_button, Callable())
	_fall_back_hold = _unit_fall_back_button.get_meta("hud_hold_control")
	_fall_back_hold.hold_enabled = false
	# The last worker can die between More down and up. Hide Build immediately
	# but wait until release to move the dock into its old slot.
	_more_hold.ownership_started.connect(func(_id: int) -> void: _more_reserves_build_space = build_menu_button.visible)
	_more_hold.ownership_finished.connect(func(_id: int) -> void:
		_more_reserves_build_space = false
		_queue_mobile_layout_refresh())
	_attach_hud_hold(age_up_button, _age_up_information)
	_attach_hud_hold(build_menu_button, _quick_build_information, _quick_build_choices)


func _create_compact_dock_controls() -> void:
	# No chevron button: tapping the selected building again deselects it, and
	# a double-tap on the dock background still tucks it into a pill.
	# Double-tap the dock's own background to tuck it into a pill; a tap on the
	# pill brings the orders back. Buttons keep their own taps.
	_dock_gesture = DOUBLE_TAP.attach([selection_panel, command_scroll, selection_info_column],
		func() -> void: set_dock_collapsed(not _dock_collapsed),
		func() -> void:
			if _dock_collapsed:
				set_dock_collapsed(false))
	var portrait_space := Control.new()
	portrait_space.name = "PortraitSpace"
	portrait_space.custom_minimum_size = Vector2(48, 42)
	portrait_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_info_column.add_child(portrait_space)
	selection_info_column.move_child(portrait_space, 0)
	_selection_info_button.expand_icon = true
	_selection_info_button.add_theme_constant_override("icon_max_width", 34)
	_selection_info_button.tooltip_text = "Tap portrait for details"
	var selection := get_node_or_null("../GameMap/SelectionManager") as SelectionManager
	_portrait_drag = ATTACK_DRAG.new(_selection_info_button, selection, _portrait_order_revision, get_hold_safe_rect, _portrait_drop_allowed)
	add_child(_portrait_drag)
	register_hold_component(_portrait_drag)


func _portrait_order_revision() -> int:
	return _unit_drag_revision() if _sacred_army_count > 0 or _selection_is_scout else -1


func _unit_drag_revision() -> int:
	if GameManager.current_state != GameManager.GameState.PLAYING or not _selection_context_active or _selection_kind != "unit" \
			or not _unit_commands_authorized or _unit_command_mode != "smart" \
			or _ui_modal_state != UIModalState.NONE or _secondary_surface != SecondarySurface.NONE \
			or _placement_mode_active or _area_selection_armed or _rally_armed or _dock_collapsed:
		return -1
	return _selection_context_revision


func _portrait_drop_allowed(point: Vector2) -> bool:
	if not get_hold_safe_rect().has_point(point):
		return false
	if is_instance_valid(_selection_type_chips) and _selection_type_chips.is_visible_in_tree() and _selection_type_chips.get_global_rect().has_point(point):
		return false
	for bounds: Rect2 in get_world_occlusion_rects():
		if bounds.has_point(point):
			return false
	return true


func set_dock_collapsed(collapsed: bool) -> void:
	if collapsed == _dock_collapsed:
		return
	_cancel_hud_holds("dock collapse")
	_dock_collapsed = collapsed
	if _dock_gesture != null:
		_dock_gesture.call("reset")
	close_secondary_surface()
	_queue_mobile_layout_refresh()


func is_dock_collapsed() -> bool:
	return _dock_collapsed


func _refresh_selection_avatar() -> void:
	if _selection_name_header: _selection_name_header.hide()
	selection_details.hide()
	selection_name.hide()
	if _selection_meter_label: _selection_meter_label.hide()
	if _selection_info_button:
		_selection_info_button.icon = _selection_portrait if _selection_portrait != null else CommandIcons.get_icon("info")
		var can_aim := _portrait_order_revision() >= 0
		_portrait_drag.show_hint(can_aim, _selection_is_scout)
		var gesture := " · drag to move" if _selection_is_scout else " · drag to attack-move"
		_selection_info_button.tooltip_text = _selection_full_name + " · tap for details" + (gesture if can_aim else "")
		CommandIcons.set_badge(_selection_info_button, _selection_badge)


func set_rally_armed(armed: bool) -> void:
	_rally_armed = armed
	if is_instance_valid(_building_rally_button): _building_rally_button.set_pressed_no_signal(armed)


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


func _layout_summary_info_target() -> void:
	if _selection_info_button == null:
		return
	_selection_info_button.accessibility_name = _selection_info_button.tooltip_text
	_selection_info_button.position = selection_info_column.get_global_rect().position
	_selection_info_button.size = Vector2(selection_info_column.size.x, maxf(48.0, selection_info_column.size.y))


func _layout_secondary_cards() -> void:
	var card_area: Rect2 = get_hold_safe_rect()
	var card_size := Vector2(minf(440.0, card_area.size.x - 24.0), minf(300.0, card_area.size.y - 16.0))
	var card_position: Vector2 = card_area.position + (card_area.size - card_size) * 0.5
	if _info_panel:
		_info_panel.position = card_position
		_info_panel.size = card_size
	if _hotkey_panel:
		_hotkey_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_hotkey_panel.position = card_position
		_hotkey_panel.size = card_size


func _refresh_dismissal_shield() -> void:
	if _secondary_dismissal_shield:
		var protected: Array[Rect2] = []
		if is_instance_valid(_pause_button) and _pause_button.is_visible_in_tree() and not _pause_button.disabled:
			protected.append(_pause_button.get_global_rect())
		if _strategy_overview and _strategy_overview.rail.is_visible_in_tree():
			protected.append(_strategy_overview.rail.get_global_rect())
		var battlefield: Node = get_node_or_null("Root/BattlefieldFeedback")
		if battlefield and battlefield.has_method("get_visible_bounds"):
			protected.append_array(battlefield.call("get_visible_bounds"))
		_secondary_dismissal_shield.set("protected_rects", protected)
		_secondary_dismissal_shield.call("set_active", _secondary_surface in [SecondarySurface.HELP, SecondarySurface.WORLD_CONTEXT, SecondarySurface.ECONOMY, SecondarySurface.ARMY] or (_secondary_surface == SecondarySurface.INFO and _active_hold_component == null))


## Tap the selection portrait for Info. A quick second tap on the portrait
## closes it and centers the camera on the selection instead (the touch form
## of Space); see _input, which sees that tap before the Info card or shield.
func _show_selection_information() -> void:
	if not _selection_context_active:
		return
	_portrait_last_tap_msec = Time.get_ticks_msec()
	show_card_information(_selection_information())
	_refresh_info_card_actions()


func show_card_information(info: Dictionary) -> void:
	# Build's tap-inspection mode uses the same persistent card while retaining
	# its modal palette. The shield owns an outside dismissal through release.
	if _placement_mode_active or _ui_modal_state not in [UIModalState.NONE, UIModalState.BUILD_MENU]:
		return
	_cancel_hud_holds("tap information")
	_info_from_build_menu = _ui_modal_state == UIModalState.BUILD_MENU
	_info_title.text = str(info.get("title", "Info"))
	_info_body.text = str(info.get("body", ""))
	if _info_actions != null:
		_info_actions.visible = false
	(_info_panel.find_child("InfoScroll", true, false) as ScrollContainer).scroll_vertical = 0
	# Native GUI hit testing traverses sibling order. Build is added after HUD
	# ready, so raise both direct CanvasLayer children whenever Info is opened.
	move_child(_secondary_dismissal_shield, get_child_count() - 1)
	move_child(_info_panel, get_child_count() - 1)
	_set_secondary_surface(SecondarySurface.INFO)


func _selection_information() -> Dictionary:
	if _selection_kind == "sacred":
		return {"title": _selection_full_name, "body": selection_details.tooltip_text}
	var lines: PackedStringArray = []
	if not _selection_meter_information.is_empty():
		lines.append(_selection_meter_information)
	if _selection_kind == "unit" and not _selection_unit_information.is_empty():
		lines.append(_selection_unit_information)
	elif not selection_details.text.is_empty():
		lines.append(selection_details.text)
	if _selection_kind == "unit":
		if _selection_is_scout:
			lines.append("Scouts are unarmed and cannot attack. They can capture or contest the Sacred Site but cannot fight back. A fighter must guard it to score.")
			if _unit_commands_authorized:
				lines.append("Drag this portrait onto the field to move. Slide back to cancel. Tap the three dots for Move, Patrol or Stop.")
			return {"title": _selection_full_name, "body": "\n\n".join(lines)}
		if _sacred_army_count > 0:
			lines.append("Drag this portrait onto the field to attack-move. Slide back to cancel.")
			if _sacred_army_count >= 2:
				lines.append("More → Wounded selects fighters at 60% health or less. Tap Fall back to send them to town, or Move to choose a safe spot.")
		if _selection_is_worker:
			lines.append("Hold a friendly Town Center or Resource Camp to queue a delivery. When no later destinations remain, a gathering worker returns to its previous resource. A fresh Move or Stop cancels that return.")
		lines.append("Arrow: Move to a destination. Sword: Attack-move; armed units fight on the way. A highlighted icon means the command is armed; tap it again to cancel.")
		lines.append("Up chevron: expand Stop, Stance and %s. Hold the chevron, slide to preview, release to choose; return to the center to cancel." % ("Patrol" if _unit_commands_have_military else "Idle workers"))
	elif is_instance_valid(_selected_building_ref):
		if _selected_building_ref is BuildingBase and (_selected_building_ref as BuildingBase).provides_food:
			_append_information(lines, _farm_information(_selected_building_ref as BuildingBase))
		if _selected_building_ref is BuildingBase and (_selected_building_ref as BuildingBase).building_type == BuildingData.BuildingType.TRADE_POST:
			lines.append("New traders automatically use a distant reachable Town Center. Gold is delivered on return. Economy's trader icon finds your traders; select one and tap your Trade Post to resume after Move or Stop.")
		if _is_human_owned_building(_selected_building_ref) and ((_selected_building_ref as BuildingBase).can_train() or (_selected_building_ref as BuildingBase).building_type == BuildingData.BuildingType.HOUSE):
			_append_information(lines, _population_information())
		if _is_human_owned_building(_selected_building_ref) and (_selected_building_ref as BuildingBase).building_type == BuildingData.BuildingType.TOWN_CENTER:
			# A tap-only route to the same age cost/effects, including when the
			# Age Up button is unaffordable or hold shortcuts are disabled.
			_append_information(lines, _age_up_information())
		for container: Control in [_train_buttons_container, _research_container, queue_container]:
			if container:
				for child: Node in container.get_children():
					if child is Button and child.has_meta("hud_hold_control"):
						var component: Node = child.get_meta("hud_hold_control") as Node
						if is_instance_valid(component):
							_append_information(lines, component.call("get_info"))
		# Empty producers still explain refunds; Farms and research buildings
		# have no training queue to cancel.
		if _last_queue_items.is_empty() and _is_human_owned_building(_selected_building_ref) and (_selected_building_ref as BuildingBase).can_train():
			_append_information(lines, _refund_information(-1))
			_append_information(lines, _refund_information(-2))
	lines.append("Costs: F food, W wood, G gold. Top counters use apple, log, ingot and population icons.\nHold recruitment or queue actions to inspect. Short taps keep their normal action. Hold shortcuts can be disabled in Settings.")
	return {"title": _selection_full_name, "body": "\n\n".join(lines)}


func _farm_information(farm: BuildingBase) -> Dictionary:
	var body: String = FarmPlots.information(farm)
	if farm.state == BuildingBase.State.CONSTRUCTING:
		body += "\nFinish construction before assigning a worker."
	elif farm.state == BuildingBase.State.ACTIVE and farm.player_owner == 0 and not NetworkSession.is_network_match():
		# Online replicas do not carry farmer reservations. Never label them
		# available from missing local data, or disclose an enemy assignment.
		body += "\nWorker assigned (including travel and drop-off)." if is_instance_valid(farm.get_assigned_worker()) else "\nAvailable: assign one Villager to gather."
	return {"title": "Farm capacity", "body": body}


func _append_information(lines: PackedStringArray, info: Dictionary) -> void:
	var title: String = str(info.get("title", ""))
	var body: String = str(info.get("body", ""))
	if not body.is_empty():
		lines.append((title + "\n" if not title.is_empty() else "") + body)


func _more_hold_choices() -> Array[Dictionary]:
	var choices: Array[Dictionary] = [
		{"id": "stop", "label": "Stop", "description": "Stop the selected units.", "enabled": _unit_commands_authorized},
	]
	if _unit_commands_have_military:
		choices.append({"id": "patrol", "label": "Patrol", "description": "Arm Patrol, then tap a world destination.", "enabled": true})
	if not _selection_is_scout:
		choices.append({"id": "stance", "label": "Stance", "description": _unit_stance_button.tooltip_text, "enabled": _unit_commands_authorized})
	if _selection_is_worker and not _unit_commands_have_military:
		choices.append({"id": "idle", "label": "Idle workers", "description": "Select the next idle worker.", "enabled": _last_idle_villager_count > 0})
	return choices


func _attach_hud_hold(button: Button, info_provider: Callable, choices_provider: Callable = Callable()) -> void:
	if button == null or button.has_meta("hud_hold_control"):
		return
	var component: Node = HUD_HOLD_SCRIPT.attach_to(button, self, info_provider, _hud_hold_context.bind(button), get_hold_safe_rect, choices_provider)
	component.set("admission_provider", func() -> bool:
		var gm: Node = _get_game_manager()
		return (gm == null or gm.current_state == gm.GameState.PLAYING) and _ui_modal_state == UIModalState.NONE and not _placement_mode_active and _secondary_surface not in [SecondarySurface.INFO, SecondarySurface.HELP, SecondarySurface.WORLD_CONTEXT]
	)
	register_hold_component(component)


func register_hold_component(component: Node) -> void:
	_prune_hold_components()
	if component == null or _hold_components.has(component):
		return
	_hold_components.append(component)
	if component.has_signal("ownership_started"):
		component.connect("ownership_started", func(_contact_id: int) -> void: world_gesture_cancel_requested.emit())
	component.connect("surface_opened", _on_hold_surface_opened.bind(component))
	component.connect("surface_closed", _on_hold_surface_closed.bind(component))
	component.connect("choice_selected", _on_hold_choice_selected)


## The Build button's chooser needs no selection: its choices place buildings.
func _is_build_hold(component: Node) -> bool:
	return component != null and is_instance_valid(component) and build_menu_button != null \
		and build_menu_button.has_meta("hud_hold_control") and build_menu_button.get_meta("hud_hold_control") == component


func _on_hold_surface_opened(kind: String, component: Node) -> void:
	_cancel_hud_holds("replacement hold", component)
	_active_hold_component = component
	_hold_chooser_active = kind == "chooser"
	_set_secondary_surface(SecondarySurface.MORE if _hold_chooser_active else SecondarySurface.INFO, false, true)
	if _secondary_surface not in [SecondarySurface.MORE, SecondarySurface.INFO]:
		_cancel_hud_holds("modal priority")
	elif not _hold_hints_shown.has(kind):
		_hold_hints_shown[kind] = true
		show_notification("Slide to choose, release to pick · release outside to cancel" if kind == "chooser" else "Holding only inspects. Release to close.", KingdomTheme.MUTED, 2.5)


func _on_hold_surface_closed(component: Node) -> void:
	if _active_hold_component != component:
		return
	_active_hold_component = null
	_hold_chooser_active = false
	if _secondary_surface in [SecondarySurface.MORE, SecondarySurface.INFO]:
		_set_secondary_surface(SecondarySurface.NONE)


var _last_quick_build_type: int = -1


func set_last_built_type(building_type: int) -> void:
	_last_quick_build_type = building_type


func _quick_build_information() -> Dictionary:
	return {"title": "Build", "body": "Tap to open every building. Hold, slide to a building and release to place it straight away; then tap the ground."}


## Four quick choices in a fixed order so the same slide always picks the same
## building: House, Farm, Barracks, then the last other building placed
## (Archery Range until there is one). Beta 30: the last building used to lead,
## which swapped House and Farm under a player's thumb.
func _quick_build_choices() -> Array[Dictionary]:
	var types: Array[int] = [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.BARRACKS]
	types.append(_last_quick_build_type if _last_quick_build_type >= 0 and _last_quick_build_type not in types else BuildingData.BuildingType.ARCHERY_RANGE)
	var choices: Array[Dictionary] = []
	var gm: Node = _get_game_manager()
	var age: int = int(gm.call("get_player_age", 0)) if gm != null else 1
	for building_type: int in types.slice(0, 4):
		var stats: Dictionary = BuildingData.get_building_stats(building_type, 0)
		var cost: Dictionary = BuildingData.get_building_cost(building_type, 0)
		var resource_manager: Node = _get_resource_manager()
		var affordable: bool = resource_manager == null or bool(resource_manager.call("can_afford", 0, cost))
		var unlocked: bool = age >= int(stats.get("age_required", 0))
		var cost_parts: PackedStringArray = []
		for resource: String in ["food", "wood", "gold"]:
			if int(cost.get(resource, 0)) > 0:
				cost_parts.append("%d %s" % [int(cost[resource]), resource])
		var art_path: String = BuildingBase.get_sprite_texture_path(building_type, 0)
		choices.append({"id": "build:%d" % building_type, "label": str(stats.get("name", "Build")), "icon": load(art_path) if not art_path.is_empty() and ResourceLoader.exists(art_path) else null, "description": " · ".join(cost_parts) if unlocked else "Needs a later age", "enabled": affordable and unlocked})
	return choices


func _on_hold_choice_selected(action_id: Variant) -> void:
	if str(action_id).begins_with("build:"):
		close_secondary_surface()
		quick_build_requested.emit(int(str(action_id).trim_prefix("build:")))
		return
	match str(action_id):
		"stop": _on_unit_stop_pressed()
		"patrol": _on_unit_patrol_pressed()
		"stance": _on_unit_stance_pressed()
		"idle":
			close_secondary_surface()
			_on_idle_villager_pressed()


func _cancel_hud_holds(reason: String, except_component: Node = null) -> void:
	_prune_hold_components()
	if _active_hold_component != except_component:
		_active_hold_component = null
		_hold_chooser_active = false
	for component: Node in _hold_components:
		if is_instance_valid(component) and component != except_component:
			component.call("cancel_gesture", reason)


func _prune_hold_components() -> void:
	for index: int in range(_hold_components.size() - 1, -1, -1):
		if not is_instance_valid(_hold_components[index]):
			_hold_components.remove_at(index)


func _hud_hold_context(button: Button) -> Dictionary:
	if button == _select_wounded_button:
		return {"revision": _selection_context_revision, "wounded": _wounded_ids, "bounds": button.get_global_rect(), "disabled": button.disabled}
	if button == _select_half_button:
		return {"revision": _selection_context_revision, "bounds": button.get_global_rect(), "disabled": button.disabled}
	if button == _unit_fall_back_button:
		return {"revision": _more_context_revision, "home": _fall_back_home_id, "bounds": button.get_global_rect(), "disabled": button.disabled}
	var context: Dictionary = {"revision": _more_context_revision if button == _unit_more_button else _selection_context_revision}
	if not is_instance_valid(button):
		return context
	# A repeat that straddles the deadline loses its press context, so its
	# release cannot toggle the Bell even with hold shortcuts turned off.
	if button.get_meta("action_id", "") == Garrison.ACTION_BELL and is_instance_valid(_selected_building_ref):
		context["bell_ready"] = Time.get_ticks_msec() >= _next_bell_tap_msec.get(_selected_building_ref.get_instance_id(), 0)
	if FoundationRescue.is_action(button.get_meta("action_id", "")):
		# A finger resting on a blocked tile cannot dispatch a villager
		# when the next selection refresh or authority snapshot enables it.
		context["builder_disabled"] = button.disabled
	if String(button.name).begins_with("Queue"):
		var queue := _selected_production_queue()
		if queue != null:
			context["order_revision"] = queue.order_revision
		if button.has_meta("unit_type"):
			var unit_type: int = int(button.get_meta("unit_type"))
			context["waiting_count"] = int(_queue_counts_by_unit.get(unit_type, 0))
		else:
			context["size"] = _last_queue_items.size()
			if String(button.name) == "QueueClearLastButton" and not _last_queue_items.is_empty():
				context["last_type"] = int((_last_queue_items.back() as Dictionary).get("unit_type", -1))
	return context


func _full_cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for resource: String in ["food", "wood", "gold"]:
		if int(cost.get(resource, 0)) > 0:
			parts.append("%d %s" % [int(cost[resource]), resource])
	return " · ".join(parts)


func _train_information(unit_type: int) -> Dictionary:
	var player_id: int = (_selected_building_ref as BuildingBase).player_owner if _is_human_owned_building(_selected_building_ref) else 0
	var stats: Dictionary = Combat.get_effective_unit_type_stats(unit_type, player_id)
	var availability: Dictionary = _training_availability(unit_type)
	var body: String = "%s\nCost: %s\nPopulation: %d · Training: %ds\nHP %d · Attack %d · Armor %d" % [availability.get("body", ""), _full_cost_text(UnitData.get_unit_cost(unit_type, 0)), int(stats.get("pop_cost", 1)), int(stats.get("build_time", 15)), int(stats.get("hp", 0)), int(stats.get("damage", 0)), int(stats.get("armor", 0))]
	body += "\nSpeed %d" % int(stats.get("speed", 50))
	if int(stats.get("attack_range", 1)) > 1:
		body += " · Range %d" % int(stats.get("attack_range", 1))
	var role: String = UnitData.get_unit_counter_description(unit_type, player_id)
	if not role.is_empty():
		body += "\n" + role
	var ability: String = UnitAbilities.card_line(unit_type, player_id)  # Round 2 C
	if not ability.is_empty():
		body += "\n" + ability
	if unit_type == UnitData.UnitType.SCOUT:
		body += "\nReveals ground and contests the Sacred Site.\nCannot attack or fight back; retreat from enemies."
	var shortcut: String = ""
	if _is_human_owned_building(_selected_building_ref):
		var trainable: Array = (_selected_building_ref as BuildingBase).trainable_units
		if not trainable.is_empty() and int(trainable[0]) == unit_type:
			shortcut = " Shortcut: Q."
	body += "\nTap to train one.%s Hold to keep queuing while you can afford it; release to stop." % shortcut
	return {"title": UnitData.get_unit_name(unit_type, 0), "body": body}


func _training_availability(unit_type: int) -> Dictionary:
	# Read live state for both hover and touch Info; queued units already reserve
	# population, including those in other producers. Never simulate a purchase.
	if not _is_human_owned_building(_selected_building_ref):
		return {"blocked": true, "short": "Select producer", "body": "Select your production building to train this unit."}
	var building := _selected_building_ref as BuildingBase
	if building.state != BuildingBase.State.ACTIVE:
		return {"blocked": true, "short": "Building…" if building.state == BuildingBase.State.CONSTRUCTING else "Unavailable", "body": "Finish construction before training." if building.state == BuildingBase.State.CONSTRUCTING else "This producer is unavailable."}
	if unit_type not in building.trainable_units:
		return {"blocked": true, "short": "Unavailable", "body": "This building cannot train %s." % UnitData.get_unit_name(unit_type, 0)}
	var gm: Node = _get_game_manager()
	if gm != null:
		var player: Dictionary = gm.players.get(building.player_owner, {})
		var committed: int = gm.get_committed_population(building.player_owner)
		var cap: int = int(player.get("population_cap", 0))
		var unit_pop: int = int(UnitData.UNITS.get(unit_type, {}).get("pop_cost", 1))
		if committed + unit_pop > cap:
			var living: int = int(player.get("population", 0))
			var limit: int = gm.get_player_population_limit(building.player_owner)
			var recovery: String = "Living units must free %d population before training." % maxi(1, living + unit_pop - cap)
			if living + unit_pop <= cap:
				recovery = "Use Queue to cancel paid units and free population."
			elif cap < limit and living + unit_pop <= limit:
				recovery = "Build a House to add room.\nCanceling queued units alone cannot open a slot."
			else:
				recovery = "Match population limit reached.\n" + recovery
			# A House is the fix whenever the match limit is still above the cap,
			# even when canceling paid units would also open a slot.
			var short_pop: String = "Need House" if cap < limit else "Pop %d/%d" % [committed, cap]
			return {"blocked": true, "short": short_pop, "body": "Population blocked (%d/%d; this unit needs %d).\nIncluding %d paid slots.\n%s" % [committed, cap, unit_pop, maxi(0, committed - living), recovery]}
	var queue: Node = building.get_production_queue()
	var queue_size: int = int(queue.call("get_queue_size")) if queue != null else 0
	if queue_size >= ProductionQueue.MAX_QUEUE_SIZE:
		return {"blocked": true, "short": "Queue full", "body": "Queue full (%d/%d).\nWait for training or use Queue to cancel a unit." % [queue_size, ProductionQueue.MAX_QUEUE_SIZE]}
	var rm: Node = _get_resource_manager()
	if rm != null:
		var missing: Dictionary = rm.get_missing_resources(building.player_owner, UnitData.get_unit_cost(unit_type, building.player_owner))
		var short_parts: PackedStringArray = []
		for resource: String in ["food", "wood", "gold"]:
			if int(missing.get(resource, 0)) > 0:
				short_parts.append("%d%s" % [int(missing[resource]), resource.left(1).to_upper()])
		if not short_parts.is_empty():
			# A compact first shortage keeps the phone shelf's targets in place;
			# the plus sign directs players to the full list in hover or Info.
			var short_text: String = "Need " + short_parts[0] + (" +" if short_parts.size() > 1 else "")
			return {"blocked": true, "short": short_text, "body": "Need %s more to train." % _full_cost_text(missing)}
	return {"blocked": false, "short": "Ready", "body": "Ready to train. %d queued." % queue_size}


func _repeat_information() -> Dictionary:
	var unit_type: int = -1
	var enabled := false
	if _is_human_owned_building(_selected_building_ref):
		var queue: Node = _selected_building_ref.get_production_queue()
		if queue:
			unit_type = int(queue.get("auto_queue_unit_type"))
			enabled = bool(queue.get("auto_queue_enabled"))
	var unit_name: String = UnitData.get_unit_name(unit_type, 0) if unit_type >= 0 else "the last unit trained"
	var body: String = "Repeat is %s.\nRepeats %s through the normal paid training queue.\nEach unit costs %s.\nWaits for resources or population space.\nTurning Repeat OFF leaves paid units queued. Clear & stop refunds them.\nCurrent status: %s\nTap to toggle. Holding only inspects." % ["ON" if enabled else "OFF", unit_name, _full_cost_text(UnitData.get_unit_cost(unit_type, 0)) if unit_type >= 0 else "its normal resource cost", _get_repeat_wait_reason()]
	return {"title": "Repeat training", "body": body}


func _research_information(research_id: String) -> Dictionary:
	var gm: Node = _get_game_manager()
	var research: Dictionary = gm.get_research_definition(0, research_id) if gm != null else TechData.get_research_definition(research_id)
	if research.is_empty():
		return {"title": "Research", "body": "Unavailable in this context."}
	var building_name: String = BuildingData.get_building_name(int(research.get("building_type", -1)))
	var status: String = "Requires your active %s." % building_name
	var running: bool = is_instance_valid(_selected_building_ref) and _selected_building_ref is BuildingBase and (_selected_building_ref as BuildingBase).research_id == research_id
	if running:
		status = "In progress: %d%%. Tap to cancel for a full refund." % int((_selected_building_ref as BuildingBase).get_research_ratio() * 100.0)
	elif gm != null:
		var reason: String = str(gm.get_research_failure_reason(0, _selected_building_ref, research_id))
		match reason:
			"": status = "Ready to research."
			"already_researched": status = "Researched. This upgrade can be purchased only once."
			"unaffordable":
				var rm: Node = _get_resource_manager()
				if rm != null:
					status = "Need %s more." % _full_cost_text(rm.get_missing_resources(0, research.get("cost", {})))
			"age_required": status = "Requires %s." % gm.get_age_name(int(research.get("age_required", 1)))
			"requires_research": status = "Requires %s first." % TechData.get_research_name(str(research.get("requires", "")))
			"needs_building": status = "%s." % TechData.describe_age_requirement(int(research.get("target_age", 0)))
			"building_busy": status = "This %s is already researching. One research at a time per building." % building_name
			"in_progress": status = "Already being researched in another %s." % building_name
			"building_incomplete": status = "Finish your %s before researching." % building_name
			"purchase_in_progress": status = "Another purchase is being processed."
			"match_inactive": status = "Return to the match to research."
	return {"title": research.get("name", "Research"), "body": "%s\nCost: %s · %d seconds\n%s\nThe building trains no units while it researches.\n%s\nTap to research. Holding only inspects." % [research.get("desc", ""), _full_cost_text(research.get("cost", {})), ceili(float(research.get("time", 0.0))), research.get("details", "Completed research cannot be bought again."), status]}


## A Levy and ordinary training have the same unit type. Use the receipt
## for the actual cancellation target. A missing receipt has no quoted sum.
func _queue_refund_amount(unit_type: int) -> Dictionary:
	var queue := _selected_production_queue()
	if queue == null or queue.queue.is_empty():
		return {}
	if unit_type != -2:
		return queue.get_paid_cost(_refund_index(queue, unit_type))
	var total := {}
	for index: int in queue.queue.size():
		var paid := queue.get_paid_cost(index)
		if paid.is_empty():
			return {}
		for resource: String in paid:
			total[resource] = int(total.get(resource, 0)) + int(paid[resource])
	return total


func _refund_information(unit_type: int) -> Dictionary:
	var title: String = "Cancel queued %s" % UnitData.get_unit_name(unit_type, 0) if unit_type >= 0 else ("Clear production" if unit_type == -2 else "Undo last queued unit")
	var body: String = "Refunds the full paid resource cost and releases reserved population.\n"
	if unit_type == -2:
		body += "Stops Repeat and cancels all current and queued training. Even the active unit receives its full cost."
	elif unit_type == -1:
		body += "Cancels the last queue item. Repeat stays at its current setting."
	else:
		body += "Cancels the first waiting unit of this type; current training continues. Repeat stays at its current setting."
	var paid := _queue_refund_amount(unit_type)
	if not paid.is_empty():
		body += "\nRefund: " + _full_cost_text(paid)
	body += "\nTap to cancel. Holding only inspects and refunds nothing."
	return {"title": title, "body": body}


# --- Helpers ---

func _get_game_manager() -> Node:
	return get_node_or_null("/root/GameManager")


func _get_resource_manager() -> Node:
	return get_node_or_null("/root/ResourceManager")


func _apply_game_theme() -> void:
	var root_ctrl: Control = $Root
	root_ctrl.theme = KingdomTheme.create_theme()
	var bar_style: StyleBoxFlat = FieldStyle.surface(12)
	bar_style.bg_color.a = 0.97
	bar_style.set_content_margin_all(0)
	bar_style.set_border_width_all(0)
	bar_style.set_border_width_all(1)
	bar_style.border_color = KingdomTheme.BORDER
	top_bar.add_theme_stylebox_override("panel", bar_style)
	var selection_style: StyleBoxFlat = KingdomTheme.panel_style(KingdomTheme.INK_PANEL, KingdomTheme.BORDER, 2)
	selection_style.border_width_top = 2
	selection_style.border_color = KingdomTheme.GOLD
	selection_style.set_content_margin_all(0.0)
	selection_panel.add_theme_stylebox_override("panel", selection_style)
	selection_name.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
	selection_name.add_theme_color_override("font_color", KingdomTheme.GOLD)
	selection_details.add_theme_color_override("font_color", KingdomTheme.MUTED)
	KingdomTheme.apply_primary(build_menu_button)
	for label: Label in [food_label, wood_label, gold_label, pop_label, age_label, game_time_label]:
		label.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
		label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)


func setup_strategy_overview() -> StrategyOverview:
	if _strategy_overview:
		return _strategy_overview
	_strategy_overview = preload("res://scripts/ui/strategy_overview.gd").new()
	_strategy_overview.name = "StrategyOverview"
	add_child(_strategy_overview)
	_strategy_overview.surface_requested.connect(_on_strategy_surface_requested)
	_strategy_overview.world_gesture_cancel_requested.connect(func() -> void: world_gesture_cancel_requested.emit())
	_strategy_overview.base_requested.connect(func() -> void:
		close_secondary_surface()
		town_center_pressed.emit())
	_strategy_overview.army_requested.connect(func() -> void:
		close_secondary_surface()
		select_all_military_pressed.emit())
	_strategy_overview.army_focus_requested.connect(func() -> void:
		close_secondary_surface()
		find_army_pressed.emit())
	_strategy_overview.idle_requested.connect(_on_idle_villager_pressed)
	_strategy_overview.levy_requested.connect(func(building: BuildingBase) -> void:
		building_action_requested.emit(building, EmergencyLevy.ACTION))
	# Round 2 B: the Research page starts techs through the same context-action
	# route as a building's own card (solo and online).
	_strategy_overview.research_requested.connect(func(building: Node2D, research_id: String) -> void:
		building_action_requested.emit(building, BuildingBase.RESEARCH_ACTION_PREFIX + research_id))
	_queue_mobile_layout_refresh()
	return _strategy_overview


func _on_strategy_surface_requested(surface: String) -> void:
	# Native GUI uses sibling order as well as z-index. Raise the shield then
	# the sheet so later BuildMenu children cannot receive management contacts.
	move_child(_secondary_dismissal_shield, get_child_count() - 1)
	move_child(_strategy_overview, get_child_count() - 1)
	_set_secondary_surface(SecondarySurface.ECONOMY if surface == "economy" else (SecondarySurface.ARMY if surface == "army" else SecondarySurface.NONE))


func get_strategy_overview_bounds() -> Array[Rect2]:
	return _strategy_overview.get_visible_bounds() if _strategy_overview else []


func get_base_navigation_button() -> Button:
	return _strategy_overview.rail.get_node("BaseButton") as Button if _strategy_overview else _town_center_button


## L2: one Undo button for the latest undoable thing. A placement (House
## placed) and a group worker order share the same top-left pill; the newer
## one wins.
var _action_undo: Callable = Callable()
var _action_undo_label: String = ""
var _action_undo_until: int = 0


func show_action_undo(label: String, seconds: float, callback: Callable) -> void:
	_action_undo = callback
	_action_undo_label = label
	_action_undo_until = Time.get_ticks_msec() + int(seconds * 1000.0)
	_update_worker_undo_button()


func has_action_undo() -> bool:
	return _action_undo.is_valid() and Time.get_ticks_msec() < _action_undo_until


func clear_action_undo() -> void:
	_action_undo = Callable()
	_action_undo_until = 0
	_update_worker_undo_button()


func _on_undo_button_pressed() -> void:
	if has_action_undo():
		var callback: Callable = _action_undo
		clear_action_undo()
		callback.call()
		return
	if Time.get_ticks_msec() < _worker_undo_until and _worker_undo_id > 0:
		worker_order_undo_requested.emit(_worker_undo_id)


func set_worker_order_undo(status: Dictionary) -> void:
	var new_id: int = int(status.get("id", 0))
	if new_id > 0 and new_id != _worker_undo_id:
		# A newer worker order replaces a placement's Undo.
		_action_undo = Callable()
		_action_undo_until = 0
	_worker_undo_id = int(status.get("id", 0))
	_worker_undo_count = maxi(0, int(status.get("count", 0)))
	_worker_undo_until = Time.get_ticks_msec() + clampi(int(status.get("remaining_ms", 0)), 0, 10000)
	_update_worker_undo_button()


func _update_worker_undo_button() -> void:
	if _worker_undo_button == null: return
	var surfaces_clear: bool = _ui_modal_state == UIModalState.NONE and _secondary_surface == SecondarySurface.NONE
	if has_action_undo():
		var action_seconds: int = ceili(float(_action_undo_until - Time.get_ticks_msec()) / 1000.0)
		if _worker_undo_button.visible != surfaces_clear:
			_worker_undo_button.visible = surfaces_clear
			_queue_mobile_layout_refresh()
		var action_text: String = "Undo %s · %ds" % [_action_undo_label, action_seconds]
		if _compact_undo:
			action_text = "Undo %s\n%ds" % [_action_undo_label, action_seconds] if _action_undo_label.length() <= 7 else "Undo · %ds" % action_seconds
		if _worker_undo_button.text != action_text:
			_worker_undo_button.text = action_text
			_worker_undo_button.tooltip_text = "Undo: %s, full refund (%ds left)" % [_action_undo_label, action_seconds]
			_worker_undo_button.accessibility_name = _worker_undo_button.tooltip_text
		return
	elif _action_undo.is_valid():
		_action_undo = Callable()
	var seconds: int = ceili(float(_worker_undo_until - Time.get_ticks_msec()) / 1000.0)
	var available: bool = seconds > 0 and _worker_undo_id > 0 and _worker_undo_count > 0 and surfaces_clear
	if _worker_undo_button.visible != available:
		_worker_undo_button.visible = available
		_queue_mobile_layout_refresh()
	if available:
		_worker_undo_button.text = ("Undo %d\n%ds" if _compact_undo else "Undo %d · %ds") % [_worker_undo_count, seconds]
		_worker_undo_button.tooltip_text = "Restore %d workers' previous orders (%ds left). Current cargo is kept. Unavailable old jobs stop safely." % [_worker_undo_count, seconds]
		_worker_undo_button.accessibility_name = _worker_undo_button.tooltip_text
