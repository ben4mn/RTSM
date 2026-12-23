extends Node2D
## Main game scene controller.
## Wires together the map, units, buildings, HUD, build menu, fog of war, and AI.

## A building or villager of the local player was hit there.
signal home_attacked(place: Vector2)

const WEB_SHELL_BRIDGE := preload("res://scripts/ui/web_shell_bridge.gd")
const GROUP_ORDER_PLANNER := preload("res://scripts/main/group_order_planner.gd")
const ATTACK_MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const MATCH_BACKGROUND_GUARD := preload("res://scripts/main/match_background_guard.gd")
var _match_background_guard: Node = null
const WORKER_ORDER_UNDO := preload("res://scripts/main/worker_order_undo.gd")
const HAPTICS := preload("res://scripts/ui/haptics.gd")
const DEV_HOOKS := preload("res://scripts/managers/dev_hooks.gd")
var _worker_order_undo: RefCounted = WORKER_ORDER_UNDO.new()
## Round 2 extension registries (network commands, snapshot and save sections).
## See docs/round2_contracts.md; streams register in _register_match_extensions().
const MATCH_EXTENSIONS := preload("res://scripts/main/match_extensions.gd")
var ext: RefCounted = MATCH_EXTENSIONS.new()
## Carries out what the touch deck asks; null while the deck is off.
var deck_orders: DeckOrders = null
var _network_worker_undo: Dictionary = {}
var _network_worker_undo_until: int = 0
var _last_network_worker_undo_result: int = 0
var _requested_network_worker_undo_id: int = 0

# --- Unit scenes ---
var _unit_scenes: Dictionary = {
	UnitData.UnitType.VILLAGER: preload("res://scenes/units/villager.tscn"),
	UnitData.UnitType.INFANTRY: preload("res://scenes/units/infantry.tscn"),
	UnitData.UnitType.ARCHER: preload("res://scenes/units/archer.tscn"),
	UnitData.UnitType.CAVALRY: preload("res://scenes/units/cavalry.tscn"),
	UnitData.UnitType.SCOUT: preload("res://scenes/units/scout.tscn"),
	UnitData.UnitType.SIEGE: preload("res://scenes/units/siege.tscn"),
	UnitData.UnitType.TRADER: preload("res://scenes/units/trader.tscn"),
}

# --- Building scenes ---
var _building_scenes: Dictionary = {
	BuildingData.BuildingType.TOWN_CENTER: preload("res://scenes/buildings/town_center.tscn"),
	BuildingData.BuildingType.HOUSE: preload("res://scenes/buildings/house.tscn"),
	BuildingData.BuildingType.BARRACKS: preload("res://scenes/buildings/barracks.tscn"),
	BuildingData.BuildingType.ARCHERY_RANGE: preload("res://scenes/buildings/archery_range.tscn"),
	BuildingData.BuildingType.STABLE: preload("res://scenes/buildings/stable.tscn"),
	BuildingData.BuildingType.FARM: preload("res://scenes/buildings/farm.tscn"),
	BuildingData.BuildingType.RESOURCE_CAMP: preload("res://scenes/buildings/resource_camp.tscn"),
	BuildingData.BuildingType.SIEGE_WORKSHOP: preload("res://scenes/buildings/siege_workshop.tscn"),
	BuildingData.BuildingType.BLACKSMITH: preload("res://scenes/buildings/blacksmith.tscn"),
	BuildingData.BuildingType.WATCH_TOWER: preload("res://scenes/buildings/watch_tower.tscn"),
	BuildingData.BuildingType.TRADE_POST: preload("res://scenes/buildings/trade_post.tscn"),
}

# --- Team colors ---
const TEAM_COLORS: Array[Color] = [
	Color("88b7ad"),  # Player 0 — mineral teal
	Color("d69477"),  # Player 1 — clay
]

# --- Node references ---
@onready var game_map: Node2D = $GameMap
@onready var hud: CanvasLayer = $HUD
@onready var ai_controller: AIController = $AIController

# --- Build menu / placement state ---
var _build_menu: Node = null
var _building_placement: Node = null
var _placement_active: bool = false
var _placement_type: int = -1

# --- Player buildings/units tracking ---
var _player_buildings: Array[Array] = [[], []]  # [player_0_buildings, player_1_buildings]
var _player_units: Array[Array] = [[], []]
var _player_town_center: BuildingBase = null

# --- Idle villager cycling ---
var _idle_villager_index: int = 0
## The worker the last Find idle selected (see _on_idle_villager_pressed).
var _idle_find_last: WeakRef = null
var _patrol_command_armed: bool = false
var _move_command_armed: bool = false
var _attack_move_command_armed: bool = false
var _selection_context_key: String = ""
var _army_refresh_slots: Array[int] = []
var _selection_context_revision: int = 0
var _selection_has_fighters: bool = false
var _last_playtest_sample_msec: int = 0

# --- Under-attack notification cooldown ---
var _under_attack_cooldown: float = 0.0
var _battlefield_feedback: Control = null
const UNDER_ATTACK_COOLDOWN_TIME: float = 10.0
const PRODUCTION_EGRESS_MAX_RING_TILES: int = 3
const PRODUCTION_EGRESS_MAX_CANDIDATES: int = 48
const PRODUCTION_RALLY_ARRIVAL_RADIUS: float = 4.0
const PRODUCTION_RALLY_SLOT_RADIUS_TILES: int = 2
const PRODUCTION_RALLY_SLOT_CLEARANCE_WORLD: float = 30.0
const AI_CONSTRUCTION_APPROACH_RADIUS: float = 40.0
const AI_CONSTRUCTION_RECOVERY_INTERVAL: float = 0.5
const AI_CONSTRUCTION_MAX_ROUTE_CANDIDATES: int = 12
const AI_CONSTRUCTION_MAX_FAILED_RECOVERY_TICKS: int = 4
const AI_CONSTRUCTION_MAX_REASSIGNMENTS: int = 3
var _ai_construction_jobs: Dictionary = {}
var _ai_construction_recovery_elapsed: float = 0.0

# --- Game stats (indexed by player_id) ---
var _stats: Array[Dictionary] = [
	{"units_trained": 0, "army_trained": 0, "units_killed": 0, "units_lost": 0, "buildings_built": 0, "buildings_lost": 0, "resources_gathered": 0},
	{"units_trained": 0, "army_trained": 0, "units_killed": 0, "units_lost": 0, "buildings_built": 0, "buildings_lost": 0, "resources_gathered": 0},
]

# --- Match conclusion evidence ---
var _victory_reason: String = "Landmark destroyed"
var _game_over_shown: bool = false
const MATCH_ENDING := preload("res://scripts/main/match_ending.gd")
const MATCH_STORY := preload("res://scripts/main/match_story.gd")
const SOLO_RECORDS := preload("res://scripts/managers/solo_records.gd")
var _match_story: Node = null
const FIGHT_REPORT := preload("res://scripts/main/fight_report.gd")
## Null on a match server, which has nobody to tell.
var _fight_report: Node = null
var _fallen_town_center: BuildingBase = null
# Set only on the fresh Main instance created from a solo result.
var _rematch_settings: Dictionary = {}
var _next_game_settings: Dictionary = {}
var _age_reached_at: Array[Dictionary] = [{1: 0.0}, {1: 0.0}]
var _sacred_control_seconds: Array[float] = [0.0, 0.0]
var _sacred_control_owner: int = -1
var _sacred_last_remaining: float = -1.0
@export var match_summary_diagnostics: Dictionary = {}

# --- Control groups (Ctrl+1-9 save, 1-9 recall) ---
var _control_groups: Array = [[], [], [], [], [], [], [], [], [], []]
var _last_group_tap: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const GROUP_DOUBLE_TAP_TIME: float = 0.35

# --- Sacred site victory tracking ---
var _sacred_site_victory_notified: bool = false
var _sacred_march_roster: Dictionary = {}

# --- Early game hints ---
enum GuidedOpeningStage {
	GATHER_FOOD,
	BUILD_HOUSE,
	TRAIN_SCOUT,
	MOVE_MILITARY,
	FREE_PLAY,
}

var _hint_timer: float = 0.0
var _hints_shown: int = 0
var _guided_opening_active: bool = true
var _guided_stage: GuidedOpeningStage = GuidedOpeningStage.GATHER_FOOD
const HINTS: Array = [
	{"time": 42.0, "text": "Drag to pan. Tap the minimap to jump.", "color": Color(0.7, 0.8, 1.0)},
	{"time": 105.0, "context": "scout", "text": "Train a Scout to explore fast.", "color": Color(0.7, 0.8, 1.0)},
	{"time": 122.0, "context": "sheep", "text": "Sheep follow the Scout that finds them. Lead them home.", "color": Color(0.80, 0.92, 0.70)},
	{"time": 150.0, "context": "research", "text": "Every building has research. Try Loom at the Town Center.", "color": Color(0.5, 0.8, 1.0)},
	{"time": 180.0, "context": "sacred", "text": "Hold the central Sacred Site to win, or raze their Town Center.", "color": Color(0.85, 0.7, 1.0)},
	{"time": 215.0, "context": "bell", "text": "Raided? Ring the town bell at the Town Center.", "color": Color(0.95, 0.86, 0.56)},
	{"time": 250.0, "context": "repair", "text": "Villagers repair: select them, tap a damaged building.", "color": Color(0.7, 0.8, 1.0)},
]
var _milestone_first_house: bool = false
var _milestone_first_military_building: bool = false
var _milestone_first_age_up: bool = false
var _opening_gather_complete: bool = false
var _opening_house_complete: bool = false
var _opening_scout_queued: bool = false
var _opening_military_move_complete: bool = false
var _guidance_dismissed_in_match: bool = false
var _pause_open_count: int = 0
var _last_invalid_placement_reason: String = ""
var _invalid_placement_count: int = 0
var _first_session_hint_text: String = ""
var _first_session_focus_target: String = ""
var _first_session_hint_emphasis: bool = false
var _production_tick_counter: int = 0
var _production_active_queue_count: int = 0
var _production_latest_progress: float = 0.0
var _last_train_request_result: String = "none"
var _last_train_request_unit_type: int = -1
var _last_train_feedback: String = ""
var _last_placement_feedback: String = ""
var _navigation_feedback_available_msec: int = 0
var _military_shortcut_invocation_count: int = 0
var _military_shortcut_last_timestamp_ms: int = 0
var _military_shortcut_selected_count: int = 0
var _military_shortcut_selected_paths: Array[String] = []

const MATCH_LEARNING_SCRIPT := preload("res://scripts/main/match_learning.gd")
const BATTLE_RECEIPTS_SCRIPT := preload("res://scripts/main/battle_receipts.gd")
var _match_learning: RefCounted = MATCH_LEARNING_SCRIPT.new()
var _battle_receipts: RefCounted = BATTLE_RECEIPTS_SCRIPT.new()
@export var match_learning_diagnostics: Dictionary = {}

# --- First-session telemetry (read via MCP node.get_properties on /root/Main) ---
@export var first_session_diagnostics: Dictionary = {}

# --- Balance telemetry (read via MCP node.get_properties on /root/Main) ---
@export var balance_ai_difficulty: int = 1
@export var balance_elapsed_seconds: float = 0.0
@export var balance_ai_age: int = 1
@export var balance_ai_feudal_time: float = -1.0
@export var balance_ai_castle_time: float = -1.0
@export var balance_ai_imperial_time: float = -1.0
@export var balance_ai_food: int = 0
@export var balance_ai_wood: int = 0
@export var balance_ai_gold: int = 0
@export var balance_ai_population: int = 0
@export var balance_ai_population_cap: int = 0
@export var balance_ai_villagers: int = 0
@export var balance_ai_military: int = 0
@export var balance_ai_buildings: int = 0
@export var balance_ai_town_centers: int = 0
@export var balance_ai_barracks: int = 0
@export var balance_ai_archery_ranges: int = 0
@export var balance_ai_stables: int = 0
@export var balance_ai_siege_workshops: int = 0
@export var balance_ai_under_pressure: bool = false
@export var balance_ai_saving_for_age_up: bool = false
@export var balance_ai_state: int = -1
@export var balance_ai_idle_villagers: int = 0
@export var balance_ai_idle_production_buildings: int = 0
@export var balance_ai_resource_float: int = 0
@export var balance_ai_resources_gathered: int = 0
@export var balance_ai_peak_military: int = 0
@export var balance_ai_peak_villagers: int = 0
@export var balance_ai_attack_count: int = 0
@export var balance_ai_first_attack_time: float = -1.0
@export var balance_ai_objective_mode: String = "none"
@export var balance_ai_objective_unit_count: int = 0
@export var balance_ai_enemy_memory_count: int = 0
@export var balance_ai_rebuild_request_count: int = 0
@export var balance_ai_last_decision: String = ""
@export var balance_ai_economic_bonus_active: bool = false
@export var balance_ai_sacred_control_seconds: float = 0.0
var _balance_snapshot_timer: float = 0.0
const BALANCE_SNAPSHOT_INTERVAL: float = 1.0


func _enter_tree() -> void:
	# GameMap resolves its seed in its own _ready, before Main._ready. Scope
	# the replay settings to startup, just as Continue does for a checkpoint.
	if _rematch_settings.is_empty():
		return
	for field: String in _rematch_settings:
		_next_game_settings[field] = GameManager.get(field)
		GameManager.set(field, _rematch_settings[field])
	_rematch_settings.clear()
	tree_exiting.connect(_restore_next_game_settings, CONNECT_ONE_SHOT)


func _restore_next_game_settings() -> void:
	for field: String in _next_game_settings:
		GameManager.set(field, _next_game_settings[field])
	_next_game_settings.clear()


func _ready() -> void:
	# The match root is the process boundary for every gameplay descendant.
	# HUD and GameOverScreen opt into ALWAYS independently so their paused-state
	# controls remain actionable while units, buildings, AI, and the map freeze.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	WEB_SHELL_BRIDGE.set_update_safe(false)
	WEB_SHELL_BRIDGE.set_controls_visible(false)
	GameManager.game_state_changed.connect(_on_game_state_changed)
	# Wait for map generation to finish.
	game_map.map_ready.connect(_on_map_ready)
	_match_background_guard = MATCH_BACKGROUND_GUARD.new()
	_match_background_guard.background_changed.connect(_on_match_background_changed)
	add_child(_match_background_guard)


func _on_game_state_changed(state: int) -> void:
	if state == GameManager.GameState.PLAYING:
		# set_state emits before it updates SceneTree.paused. A nested pause
		# here would otherwise be overwritten by the outer PLAYING transition.
		_pause_offline_if_backgrounded.call_deferred()
	var is_modal: bool = state == GameManager.GameState.PAUSED or state == GameManager.GameState.GAME_OVER or state == GameManager.GameState.MENU
	# The browser's Updates / Full screen buttons stay hidden while paused in a
	# match: the pause card is the only surface (updates are unsafe mid-match).
	# After a match they wait for the results card.
	WEB_SHELL_BRIDGE.set_controls_visible(state == GameManager.GameState.MENU)
	if state == GameManager.GameState.PAUSED:
		SoloSave.save_current("pause")
	elif state == GameManager.GameState.GAME_OVER and not NetworkSession.is_network_match():
		SoloSave.discard_save("match_finished")
	if is_modal:
		if is_instance_valid(game_map.selection_mgr) and game_map.selection_mgr.has_method("cancel_building_rally"):
			game_map.selection_mgr.cancel_building_rally()
		game_map.cancel_camera_touch_gesture()
		if game_map.selection_mgr != null:
			game_map.selection_mgr.cancel_touch_gesture()
		if _building_placement != null:
			_building_placement.cancel_touch_gesture()


func _on_match_background_changed(backgrounded: bool) -> void:
	if backgrounded:
		_pause_offline_if_backgrounded()


func _pause_offline_if_backgrounded() -> void:
	if not is_instance_valid(_match_background_guard) or not _match_background_guard.backgrounded:
		return
	if NetworkSession.is_network_match() or NetworkSession.server_mode:
		return
	if GameManager.current_state != GameManager.GameState.PLAYING or _building_placement == null:
		return
	_on_pause_requested()


func _resolve_ai_difficulty() -> int:
	if not OS.has_feature("production"):
		var env_override: String = OS.get_environment("AOEM_AI_DIFFICULTY").strip_edges()
		if env_override != "" and env_override.is_valid_int():
			return clampi(int(env_override), AIController.Difficulty.EASY, AIController.Difficulty.HARD)
	return clampi(GameManager.selected_difficulty, AIController.Difficulty.EASY, AIController.Difficulty.HARD)


func _reset_balance_snapshot() -> void:
	balance_elapsed_seconds = 0.0
	balance_ai_age = 1
	balance_ai_feudal_time = -1.0
	balance_ai_castle_time = -1.0
	balance_ai_imperial_time = -1.0
	balance_ai_food = 0
	balance_ai_wood = 0
	balance_ai_gold = 0
	balance_ai_population = 0
	balance_ai_population_cap = 0
	balance_ai_villagers = 0
	balance_ai_military = 0
	balance_ai_buildings = 0
	balance_ai_town_centers = 0
	balance_ai_barracks = 0
	balance_ai_archery_ranges = 0
	balance_ai_stables = 0
	balance_ai_siege_workshops = 0
	balance_ai_under_pressure = false
	balance_ai_saving_for_age_up = false
	balance_ai_state = -1
	balance_ai_idle_villagers = 0
	balance_ai_idle_production_buildings = 0
	balance_ai_resource_float = 0
	balance_ai_resources_gathered = 0
	balance_ai_peak_military = 0
	balance_ai_peak_villagers = 0
	balance_ai_attack_count = 0
	balance_ai_first_attack_time = -1.0
	balance_ai_objective_mode = "none"
	balance_ai_objective_unit_count = 0
	balance_ai_enemy_memory_count = 0
	balance_ai_rebuild_request_count = 0
	balance_ai_last_decision = ""
	balance_ai_economic_bonus_active = false
	balance_ai_sacred_control_seconds = 0.0
	_balance_snapshot_timer = 0.0


func _update_balance_snapshot() -> void:
	var ai_id: int = ai_controller.player_id
	balance_elapsed_seconds = GameManager.game_time
	balance_ai_difficulty = ai_controller.difficulty
	balance_ai_age = GameManager.get_player_age(ai_id)
	if balance_ai_age >= 2 and balance_ai_feudal_time < 0.0:
		balance_ai_feudal_time = balance_elapsed_seconds
	if balance_ai_age >= 3 and balance_ai_castle_time < 0.0:
		balance_ai_castle_time = balance_elapsed_seconds
	if balance_ai_age >= 4 and balance_ai_imperial_time < 0.0:
		balance_ai_imperial_time = balance_elapsed_seconds

	var ai_resources: Dictionary = ResourceManager.get_all_resources(ai_id)
	balance_ai_food = ai_resources.get("food", 0)
	balance_ai_wood = ai_resources.get("wood", 0)
	balance_ai_gold = ai_resources.get("gold", 0)
	balance_ai_resource_float = balance_ai_food + balance_ai_wood + balance_ai_gold
	balance_ai_resources_gathered = int(_stats[ai_id].get("resources_gathered", 0))

	var ai_player: Dictionary = GameManager.players.get(ai_id, {})
	balance_ai_population = ai_player.get("population", 0)
	balance_ai_population_cap = ai_player.get("population_cap", 0)

	balance_ai_villagers = 0
	balance_ai_military = 0
	balance_ai_idle_villagers = 0
	for unit in _player_units[ai_id]:
		if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
			continue
		if unit is Villager:
			balance_ai_villagers += 1
			if unit.current_state == UnitBase.State.IDLE:
				balance_ai_idle_villagers += 1
		else:
			balance_ai_military += 1
	balance_ai_peak_villagers = maxi(balance_ai_peak_villagers, balance_ai_villagers)
	balance_ai_peak_military = maxi(balance_ai_peak_military, balance_ai_military)

	balance_ai_buildings = 0
	balance_ai_town_centers = 0
	balance_ai_barracks = 0
	balance_ai_archery_ranges = 0
	balance_ai_stables = 0
	balance_ai_siege_workshops = 0
	balance_ai_idle_production_buildings = 0
	for building in _player_buildings[ai_id]:
		if not is_instance_valid(building) or building.state == BuildingBase.State.DESTROYED:
			continue
		balance_ai_buildings += 1
		if building.trainable_units.size() > 0 and building.state == BuildingBase.State.ACTIVE:
			var pq: Node = building.get_production_queue()
			if pq and pq.has_method("get_queue_size") and int(pq.get_queue_size()) == 0:
				balance_ai_idle_production_buildings += 1
		match building.building_type:
			BuildingData.BuildingType.TOWN_CENTER:
				balance_ai_town_centers += 1
			BuildingData.BuildingType.BARRACKS:
				balance_ai_barracks += 1
			BuildingData.BuildingType.ARCHERY_RANGE:
				balance_ai_archery_ranges += 1
			BuildingData.BuildingType.STABLE:
				balance_ai_stables += 1
			BuildingData.BuildingType.SIEGE_WORKSHOP:
				balance_ai_siege_workshops += 1

	balance_ai_under_pressure = bool(ai_controller.get("_is_under_pressure"))
	balance_ai_saving_for_age_up = bool(ai_controller.get("_saving_for_age_up"))
	balance_ai_state = int(ai_controller.get("_ai_state"))
	var strategy: Dictionary = ai_controller.get_strategy_snapshot()
	balance_ai_objective_mode = str(strategy.get("objective_mode", "none"))
	balance_ai_objective_unit_count = int(strategy.get("objective_unit_count", 0))
	balance_ai_enemy_memory_count = int(strategy.get("enemy_memory_count", 0))
	balance_ai_rebuild_request_count = strategy.get("rebuild_requests", []).size()
	balance_ai_last_decision = str(strategy.get("last_decision", ""))
	var economic_modifiers: Dictionary = strategy.get("economic_modifiers", {})
	balance_ai_economic_bonus_active = economic_modifiers.values().any(func(value: Variant) -> bool:
		return not is_zero_approx(float(value))
	)
	balance_ai_sacred_control_seconds = _sacred_control_seconds[ai_id]


func _guided_stage_name(stage: int = -1) -> String:
	var stage_value: int = _guided_stage if stage < 0 else stage
	match stage_value:
		GuidedOpeningStage.GATHER_FOOD:
			return "gather_food"
		GuidedOpeningStage.BUILD_HOUSE:
			return "build_house"
		GuidedOpeningStage.TRAIN_SCOUT:
			return "train_scout"
		GuidedOpeningStage.MOVE_MILITARY:
			return "move_military"
		GuidedOpeningStage.FREE_PLAY:
			return "free_play"
	return "unknown"


func _apply_primary_guidance(
	text: String,
	focus_target: String = "",
	unit_type: int = -1,
	building_type: int = -1,
	emphasis: bool = true
) -> void:
	_first_session_hint_text = text.strip_edges()
	_first_session_focus_target = focus_target
	_first_session_hint_emphasis = emphasis
	hud.set_primary_action(text, focus_target, unit_type, building_type, emphasis)
	_refresh_first_session_diagnostics()


func _apply_progression_guidance(text: String, emphasis: bool = false) -> void:
	_first_session_hint_text = text.strip_edges()
	_first_session_focus_target = ""
	_first_session_hint_emphasis = emphasis
	hud.clear_primary_action()
	hud.set_progression_hint(text, emphasis)
	_refresh_first_session_diagnostics()


func _clear_guidance_state() -> void:
	_first_session_hint_text = ""
	_first_session_focus_target = ""
	_first_session_hint_emphasis = false
	hud.clear_primary_action()
	hud.set_progression_hint("")
	if _build_menu and _build_menu.has_method("set_recommended_building"):
		_build_menu.call("set_recommended_building", -1)
	_refresh_first_session_diagnostics()


func _refresh_first_session_diagnostics() -> void:
	# MCP/editor evidence only. Keep the production build's hot paths free of
	# diagnostic collection and path-string allocation.
	if OS.has_feature("production"):
		return
	var military_count: int = 0
	var fighter_count: int = 0
	for unit in _player_units[0]:
		if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
			continue
		if _is_live_owned_fighter(unit):
			fighter_count += 1
		if unit.unit_type != UnitData.UnitType.VILLAGER:
			military_count += 1
	first_session_diagnostics = {
		"guided_opening_enabled": bool(GameManager.guided_opening_enabled),
		"guided_opening_active": _guided_opening_active,
		"guided_stage": _guided_stage,
		"guided_stage_name": _guided_stage_name(),
		"gather_complete": _opening_gather_complete,
		"house_complete": _opening_house_complete,
		"scout_queued": _opening_scout_queued,
		"military_move_complete": _opening_military_move_complete,
		# Moving the starting Scout completes the guide without a recruitment.
		"opening_loop_complete": _opening_gather_complete and _opening_house_complete and _opening_military_move_complete,
		"guidance_dismissed": _guidance_dismissed_in_match,
		"military_count": military_count,
		"fighter_count": fighter_count,
		"pause_open_count": _pause_open_count,
		"placement_active": _placement_active,
		"placement_type": _placement_type,
		"build_menu_open": hud != null and hud.is_build_menu_open(),
		"placement_cancel_visible": hud != null and hud.is_placement_cancel_visible(),
		"last_invalid_placement_reason": _last_invalid_placement_reason,
		"invalid_placement_count": _invalid_placement_count,
		"guidance_hint_text": _first_session_hint_text,
		"guidance_focus_target": _first_session_focus_target,
		"guidance_emphasis": _first_session_hint_emphasis,
		"production_tick_counter": _production_tick_counter,
		"production_active_queue_count": _production_active_queue_count,
		"production_latest_progress": _production_latest_progress,
		"player_building_count": _player_buildings[0].size(),
		"last_train_request_result": _last_train_request_result,
		"last_train_request_unit_type": _last_train_request_unit_type,
		"last_train_feedback": _last_train_feedback,
		"last_placement_feedback": _last_placement_feedback,
		"military_shortcut_invocation_count": _military_shortcut_invocation_count,
		"military_shortcut_last_timestamp_ms": _military_shortcut_last_timestamp_ms,
		"military_shortcut_selected_count": _military_shortcut_selected_count,
		"military_shortcut_selected_paths": _military_shortcut_selected_paths.duplicate(),
	}


func _on_map_ready(map_gen: MapGenerator) -> void:
	# Initialize game state for 2 players.
	Engine.time_scale = 1.0
	if not OS.has_feature("production"):
		var simulation_speed: String = OS.get_environment("AOEM_SIM_TIME_SCALE").strip_edges()
		if simulation_speed.is_valid_float():
			Engine.time_scale = clampf(float(simulation_speed), 1.0, 3.0)
	GameManager.initialize_game(2)
	ResourceManager.initialize_player(0)
	ResourceManager.initialize_player(1)
	_register_match_extensions()
	var playtest: Node = get_node_or_null("/root/PlaytestDiagnostics")
	if playtest != null:
		playtest.call("start_match", {
			"ui_scale": GameManager.ui_scale,
			"map_seed": str(map_gen.get("_rng").seed),
			"difficulty": _resolve_ai_difficulty(),
			"population_cap": GameManager.get_match_population_limit(),
			"match_mode": GameManager.get_match_mode(),
			"match_mode_name": SkirmishData.get_mode_name(GameManager.get_match_mode()),
			"game_speed": Engine.time_scale,
		})
	if not GameManager.age_advanced.is_connected(_on_age_advanced_for_summary):
		GameManager.age_advanced.connect(_on_age_advanced_for_summary)
	if not GameManager.research_completed.is_connected(_on_research_completed):
		GameManager.research_completed.connect(_on_research_completed)
	_age_reached_at = [{1: 0.0}, {1: 0.0}]
	_sacred_control_seconds = [0.0, 0.0]
	_sacred_control_owner = -1
	_sacred_last_remaining = -1.0
	_match_learning = MATCH_LEARNING_SCRIPT.new()
	_battle_receipts = BATTLE_RECEIPTS_SCRIPT.new()
	match_learning_diagnostics = {}
	_guided_opening_active = bool(GameManager.guided_opening_enabled) and not NetworkSession.is_network_match()
	_guided_stage = GuidedOpeningStage.GATHER_FOOD
	_opening_gather_complete = false
	_opening_house_complete = false
	_opening_scout_queued = false
	_opening_military_move_complete = false
	_pause_open_count = 0
	_last_invalid_placement_reason = ""
	_invalid_placement_count = 0
	_first_session_hint_text = ""
	_first_session_focus_target = ""
	_first_session_hint_emphasis = false
	_production_tick_counter = 0
	_production_active_queue_count = 0
	_production_latest_progress = 0.0
	_navigation_feedback_available_msec = 0

	# Connect resource changes to HUD.
	ResourceManager.resources_changed.connect(_on_resource_changed)

	# Place both starting towns, two workers and one Scout. Online clients
	# receive these actors from authority; they never create a second starter.
	var restoring_solo: bool = SoloSave.is_restoring()
	if restoring_solo:
		if not SoloSave.restore_world(self):
			SoloSave.abort_restore("Could not restore this battlefield. Your saved match is still available.")
			return
	elif not NetworkSession.is_client():
		_setup_player_start(0, map_gen.spawn_positions[0])
		_setup_player_start(1, map_gen.spawn_positions[1])
	# Establish real current vision before camera framing and deferred economy
	# assignment query fog-aware resource discovery for the first time.
	if game_map.fog_of_war != null:
		# Main owns the update order during a match: sources, fog grid, then entity
		# visibility in one frame, without a one-frame hidden-state exposure.
		game_map.fog_of_war.set_process(false)
	_update_fog_of_war()
	_update_fog_entity_visibility()

	# Connect selection manager signals.
	var selection_mgr: Node = game_map.selection_mgr
	selection_mgr.move_command.connect(_on_move_command)
	selection_mgr.type_move_command.connect(_on_type_move_command)
	selection_mgr.attack_move_command.connect(_on_touch_attack_move_command)
	selection_mgr.queue_order_command.connect(_on_queue_order_command)
	selection_mgr.cancel_queue_command.connect(_on_cancel_queue_command)
	selection_mgr.queue_gather_command.connect(_on_queue_gather_command)
	selection_mgr.queue_attack_command.connect(_on_queue_attack_command)
	selection_mgr.train_from_selection_command.connect(_on_train_from_selection)
	selection_mgr.two_finger_tap_clear_requested.connect(_on_two_finger_tap_clear)
	selection_mgr.attack_command.connect(_on_attack_command)
	selection_mgr.gather_command.connect(_on_gather_command)
	selection_mgr.build_command.connect(_on_build_command)
	selection_mgr.trade_command.connect(_on_trade_command)
	selection_mgr.selection_changed.connect(_on_selection_changed)
	selection_mgr.world_gesture_started.connect(_on_world_gesture_started)
	selection_mgr.touch_context_opened.connect(_on_world_context_opened)
	selection_mgr.touch_context_closed.connect(hud.end_world_context)
	hud.world_context_close_requested.connect(selection_mgr.close_touch_context)

	# Connect sacred site signals.
	if game_map.sacred_site:
		# The economy must have time to turn into armies and reinforcements.
		# Keep the small standalone site fixture independent of match pacing.
		game_map.sacred_site.configure_match_mode(GameManager.get_match_mode())
		game_map.sacred_site.captured.connect(_on_sacred_site_captured)
		game_map.sacred_site.neutralized.connect(_on_sacred_site_neutralized)
		game_map.sacred_site.victory_timer_tick.connect(_on_sacred_site_timer_tick)
		game_map.sacred_site.status_changed.connect(_refresh_sacred_site_status)
		_refresh_sacred_site_status()
	for shrine: Node2D in game_map.shrines:
		shrine.captured.connect(ShrineBonus.on_captured.bind(shrine, self))

	# Wire up HUD.
	_setup_hud()
	_battlefield_feedback = preload("res://scripts/ui/battlefield_feedback.gd").new()
	hud.get_node("Root").add_child(_battlefield_feedback)
	hud.get_node("Root").move_child(_battlefield_feedback, 0)
	_battlefield_feedback.call("setup", hud, game_map, _on_minimap_clicked)

	# Wire up AI.
	if not NetworkSession.is_network_match():
		_setup_ai(map_gen)
		_restore_next_game_settings()
	else:
		ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	if not OS.has_feature("production"):
		_reset_balance_snapshot()
		_update_balance_snapshot()

	# Center camera on player's starting base.
	var player_spawn: Vector2 = game_map.tile_to_world(map_gen.spawn_positions[0])
	game_map.camera.position = _get_initial_camera_focus(player_spawn)
	game_map._clamp_camera()

	# Update initial HUD state.
	hud.refresh_match_state()
	_refresh_hud_resources(0)
	_update_population_display()
	_milestone_first_house = false
	_milestone_first_military_building = false
	_milestone_first_age_up = false
	_refresh_first_session_diagnostics()
	if not restoring_solo: _bootstrap_opening_guidance()
	NetworkSession.attach_match(self)
	SoloSave.attach_match(self)
	DEV_HOOKS.attach(self)  # Inert outside localhost ?dev=1 sessions.
	if restoring_solo: return
	# A bound signal automatically disconnects when this match is freed; no
	# coroutine survives scene teardown. Run after the next frame's HUD layout.
	get_tree().process_frame.connect(
		_frame_starting_economy.bind(player_spawn, game_map.get_camera_interaction_revision()),
		CONNECT_ONE_SHOT | CONNECT_DEFERRED
	)


func _frame_starting_economy(player_spawn: Vector2, camera_revision: int) -> void:
	if (
		not is_inside_tree()
		or is_queued_for_deletion()
		or not is_instance_valid(game_map)
		or bool(game_map.get("_user_zoom_override"))
		or game_map.get_camera_interaction_revision() != camera_revision
	):
		return
	game_map.camera.position = _get_initial_camera_focus(player_spawn)
	game_map._clamp_camera()
	game_map.camera.reset_smoothing()
	game_map.camera.force_update_scroll()


func _bootstrap_opening_guidance() -> void:
	hud.set_early_game_ui_state(_guided_opening_active)
	hud.set_guided_military_shortcuts_visible(false)
	hud.set_pending_military_shortcut(false)
	if _guided_opening_active:
		call_deferred("_update_progression_hint")
	else:
		_clear_guidance_state()
		_update_progression_hint()


func _set_guided_stage(new_stage: GuidedOpeningStage) -> void:
	if _guided_stage == new_stage:
		return
	_guided_stage = new_stage
	hud.set_guided_military_shortcuts_visible(new_stage == GuidedOpeningStage.MOVE_MILITARY)
	hud.set_pending_military_shortcut(false)
	match new_stage:
		GuidedOpeningStage.BUILD_HOUSE:
			_show_guided_toast("Gathering · next, a House")
		GuidedOpeningStage.TRAIN_SCOUT:
			_show_guided_toast("House placed · next, a Scout")
			call_deferred("_select_town_center")
		GuidedOpeningStage.MOVE_MILITARY:
			_show_guided_toast("Scout ready · send it out" if _has_living_scout(0) else "Objective complete: Scout queued. Next: move it onto the map.")
		GuidedOpeningStage.FREE_PLAY:
			_guided_opening_active = false
			hud.set_early_game_ui_state(false)
			hud.set_guided_military_shortcuts_visible(false)
			hud.set_pending_military_shortcut(false)
			_clear_guidance_state()
			hud.show_hint(
				"Opening complete. Tap for optional army, counter, recovery and Sacred lessons. Also available in Pause.",
				Color(0.68, 0.86, 1.0),
				12.0,
				_start_match_learning
			)
	_refresh_first_session_diagnostics()
	_update_progression_hint()


## A guided-step toast says what the lesson banner already says; show it only
## when that banner is not on screen, so one instruction appears at a time.
func _show_guided_toast(text: String) -> void:
	if hud.is_guidance_on_screen():
		return
	hud.show_notification(text, Color(0.95, 0.86, 0.42))


func _on_age_advanced_for_summary(player_id: int, new_age: int) -> void:
	if player_id < 0 or player_id >= _age_reached_at.size():
		return
	ResearchEffects.on_age_advanced(self, player_id, new_age)
	_announce_age_reached(player_id, new_age)
	if not _age_reached_at[player_id].has(new_age):
		_age_reached_at[player_id][new_age] = GameManager.game_time


func _has_player_building_started(player_id: int, building_type: int) -> bool:
	for building in _player_buildings[player_id]:
		if not is_instance_valid(building):
			continue
		if building.state == BuildingBase.State.DESTROYED:
			continue
		if building.building_type == building_type:
			return true
	return false


func _has_queued_unit(building_type: int, unit_type: int) -> bool:
	for building in _player_buildings[0]:
		if not is_instance_valid(building):
			continue
		if building.building_type != building_type:
			continue
		var pq: Node = building.get_production_queue()
		if pq == null or not pq.has_method("get_queue_info"):
			continue
		for item in pq.get_queue_info():
			if item is Dictionary and int(item.get("unit_type", -1)) == unit_type:
				return true
	return false


func _refresh_guided_opening_stage() -> void:
	if not _guided_opening_active:
		if not OS.has_feature("production"):
			_refresh_first_session_diagnostics()
		return
	match _guided_stage:
		GuidedOpeningStage.GATHER_FOOD:
			# Starting workers already herd the flock, so the first lesson is
			# growing the economy: a queued Villager (or a food order) completes it.
			if _opening_gather_complete or _has_queued_unit(BuildingData.BuildingType.TOWN_CENTER, UnitData.UnitType.VILLAGER):
				_opening_gather_complete = true
				_set_guided_stage(GuidedOpeningStage.BUILD_HOUSE)
		GuidedOpeningStage.BUILD_HOUSE:
			if _opening_house_complete or _has_player_building_started(0, BuildingData.BuildingType.HOUSE):
				_opening_house_complete = true
				_set_guided_stage(GuidedOpeningStage.MOVE_MILITARY if _has_living_scout(0) else GuidedOpeningStage.TRAIN_SCOUT)
		GuidedOpeningStage.TRAIN_SCOUT:
			if _has_living_scout(0) or _opening_scout_queued or _has_queued_unit(BuildingData.BuildingType.TOWN_CENTER, UnitData.UnitType.SCOUT):
				_opening_scout_queued = true
				_set_guided_stage(GuidedOpeningStage.MOVE_MILITARY)
		GuidedOpeningStage.MOVE_MILITARY:
			if _opening_military_move_complete:
				_set_guided_stage(GuidedOpeningStage.FREE_PLAY)
			elif not _has_living_scout(0) and not _has_queued_unit(BuildingData.BuildingType.TOWN_CENTER, UnitData.UnitType.SCOUT):
				_opening_scout_queued = false
				_set_guided_stage(GuidedOpeningStage.TRAIN_SCOUT)
	_refresh_first_session_diagnostics()


func _has_living_scout(player_id: int) -> bool:
	for unit: UnitBase in _player_units[player_id]:
		if is_instance_valid(unit) and not unit.is_queued_for_deletion() and unit.unit_type == UnitData.UnitType.SCOUT and unit.current_state != UnitBase.State.DEAD and unit.hp > 0.0:
			return true
	return false


# =========================================================================
#  SACRED SITE
# =========================================================================

func _on_sacred_site_captured(player_id: int) -> void:
	_match_learning.observe_capture(player_id)
	if _sacred_control_owner != player_id:
		_sacred_site_victory_notified = false
	_sacred_control_owner = player_id
	# A same-owner recapture after a contested interval resumes the site's
	# existing victory timer.  Use that authoritative timer as the telemetry
	# baseline so elapsed control time recorded before the contest is not counted
	# again on the next tick.
	if game_map.sacred_site:
		var hold_time: float = float(game_map.sacred_site.victory_hold_time)
		var elapsed_time: float = float(game_map.sacred_site.victory_timer)
		_sacred_last_remaining = clampf(hold_time - elapsed_time, 0.0, hold_time)
	else:
		_sacred_last_remaining = -1.0
	_refresh_sacred_site_status()
	var standard := GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD
	var early: bool = game_map.sacred_site.victory_wake_remaining() > 0.0
	if player_id == 0:
		# The lesson and accessible clock already cover income and scoring,
		# including reclaims after a brief contest.
		if standard and _match_learning.active and not NetworkSession.is_network_match():
			return
		var claim := "Sacred claimed. Keep a fighter in the ring · %s to win." if standard else "Sacred Site secured! Hold %s more to win."
		if early:
			claim = "Sacred claimed. Earn gold while the clock is closed."
		hud.show_sacred_notice(claim, Color(0.9, 0.8, 0.2))
	else:
		var claim := "Enemy claimed Sacred. Enter the ring to contest." if standard else "Enemy holds Sacred Site. Enter its ring to pause victory. Tap to view."
		if early:
			claim = "Enemy claimed Sacred for gold. Enter the ring to contest."
		hud.show_sacred_notice(claim, Color(1.0, 0.4, 0.2), _on_sacred_site_pressed)


func _on_sacred_site_neutralized() -> void:
	_sacred_control_owner = -1
	_sacred_last_remaining = -1.0
	_sacred_site_victory_notified = false
	_refresh_sacred_site_status()
	hud.show_sacred_notice("Sacred Site neutralized", Color(0.7, 0.7, 0.7))


func _on_sacred_site_timer_tick(player_id: int, remaining: float, total: float) -> void:
	if player_id == _sacred_control_owner and _sacred_last_remaining >= remaining:
		_sacred_control_seconds[player_id] += _sacred_last_remaining - remaining
	_sacred_control_owner = player_id
	_sacred_last_remaining = remaining
	# Check for victory
	if remaining <= 0.0:
		var victory_rule: String = "Sacred control banked for %s" if GameManager.get_match_mode() != SkirmishData.MatchMode.STANDARD else "Sacred Site held for %s"
		_conclude_match(player_id, victory_rule % _format_duration_seconds(total))
	elif remaining > 90.0:
		_sacred_site_victory_notified = false  # Round 2 E2: a drained clock warns again.
	# Draining also emits timer ticks. Only warn while approaching victory.
	elif remaining <= 60.0 and not _sacred_site_victory_notified and game_map.sacred_site.clock_ticking:
		_sacred_site_victory_notified = true
		_refresh_sacred_site_status()
		var standard := GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD
		if player_id == 0:
			var warning := "Sacred victory is close. Keep a fighter in the ring." if standard else "Sacred victory is close. Hold the site."
			if standard and _match_learning.active and not NetworkSession.is_network_match():
				warning = "Sacred victory · Final minute"
			hud.show_sacred_notice(warning, Color(0.9, 0.8, 0.2))
		else:
			hud.show_sacred_notice("Enemy near Sacred victory. Enter the ring to contest.", Color(1.0, 0.3, 0.2), _on_sacred_site_pressed)


func _refresh_sacred_site_status() -> void:
	if hud != null and is_instance_valid(game_map.sacred_site):
		hud.update_sacred_site_status(game_map.sacred_site.get_status())


func _on_sacred_site_pressed() -> void:
	if not is_instance_valid(game_map.sacred_site):
		return
	# Locating the public objective preserves an army selection for the next
	# move order. Inspection by tapping the site itself still follows fog rules.
	_on_minimap_clicked(game_map.sacred_site.global_position)
	hud.remember_sacred_view(game_map.sacred_site.global_position)
	_offer_sacred_march()


func _offer_sacred_march() -> void:
	_sacred_march_roster.clear()
	for unit: Variant in game_map.selection_mgr.selected:
		if not _is_live_owned_fighter(unit) or unit.current_state == UnitBase.State.GARRISONED:
			return
		_sacred_march_roster[unit.get_instance_id()] = true
	if not _sacred_march_roster.is_empty():
		hud.offer_sacred_march(game_map.sacred_site.global_position)


func _on_sacred_march_requested() -> void:
	hud.report_sacred_march(_dispatch_sacred_march())
	_sacred_march_roster.clear()


func _dispatch_sacred_march() -> int:
	var selection: SelectionManager = game_map.selection_mgr
	if GameManager.current_state != GameManager.GameState.PLAYING or _placement_active or not is_instance_valid(game_map.sacred_site) \
			or selection.unit_command_armed or selection.touch_area_selection_armed or _current_unit_command_mode() != "smart":
		return 0
	# Release may precede this frame's casualty cleanup. Only the original
	# selection's living fighters can receive this ordinary attack-move.
	selection._prune_stale_selection()
	if selection.selected.is_empty():
		return 0
	for unit: Variant in selection.selected:
		if not _is_live_owned_fighter(unit) or unit.current_state == UnitBase.State.GARRISONED \
				or not _sacred_march_roster.has(unit.get_instance_id()):
			return 0
	if NetworkSession.is_client() and NetworkSession.selection_ids(selection.selected).size() != selection.selected.size():
		return 0
	return _on_touch_attack_move_command(game_map.world_to_tile(game_map.sacred_site.global_position))


func _on_select_half_requested(revision: int) -> void:
	var selection: SelectionManager = game_map.selection_mgr
	if GameManager.current_state != GameManager.GameState.PLAYING or _placement_active \
			or selection.unit_command_armed or selection.touch_area_selection_armed or _current_unit_command_mode() != "smart" \
			or revision != _selection_context_revision or selection.selected.size() < 2:
		return
	var total := selection.selected.size()
	var wing := _balanced_half(selection.selected)
	if wing.is_empty():
		return
	selection.select_many(wing)
	hud.report_selected_half(wing.size(), total - wing.size())


func _balanced_half(roster: Array[Node2D]) -> Array[Node2D]:
	var ranked: Array[UnitBase] = []
	var counts: Dictionary = {}
	var inside: Dictionary = {}
	var site: Node2D = game_map.sacred_site
	var radius: float = site.get_capture_radius_world() if is_instance_valid(site) else 0.0
	for unit: Variant in roster:
		# A casualty can arrive before SelectionManager's next cleanup. Wait
		# for a fresh tap on the updated count instead of silently substituting.
		if not _is_live_owned_fighter(unit) or unit.unit_type == UnitData.UnitType.VILLAGER or unit.current_state == UnitBase.State.GARRISONED:
			return []
		ranked.append(unit)
		counts[unit.unit_type] = int(counts.get(unit.unit_type, 0)) + 1
		if radius > 0.0 and unit.global_position.distance_to(site.global_position) <= radius:
			inside[unit] = true
	ranked.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		if inside.has(a) != inside.has(b):
			return not inside.has(a)
		var health_a := a.hp / a.max_hp
		var health_b := b.hp / b.max_hp
		return health_a > health_b if health_a != health_b else a.get_instance_id() < b.get_instance_id())
	# Take one per pair of each type. Fill remaining places from odd roles
	# in the same priority order, leaving the extra fighter behind.
	var wing: Array[Node2D] = []
	var extras: Array[Node2D] = []
	for unit: UnitBase in ranked:
		var left: int = counts[unit.unit_type]
		if left >= 2:
			wing.append(unit)
		elif left == 1:
			extras.append(unit)
		counts[unit.unit_type] = maxi(0, left - 2)
	wing.append_array(extras.slice(0, floori(roster.size() * 0.5) - wing.size()))
	return wing


func _fall_back_home() -> BuildingBase:
	# Starting town first, then the oldest surviving expansion. Training,
	# research and custom rallies never change which town the order means.
	for building: Variant in _player_buildings[0]:
		if is_instance_valid(building) and building is BuildingBase and building.player_owner == 0 \
				and building.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and building.is_inside_tree() and not building.is_queued_for_deletion() \
				and building.state == BuildingBase.State.ACTIVE and building.hp > 0:
			return building
	return null


func _on_unit_fall_back_requested(home_id: int) -> void:
	hud.report_fall_back(_dispatch_fall_back(home_id))


func _dispatch_fall_back(home_id: int) -> int:
	var selection: SelectionManager = game_map.selection_mgr
	if GameManager.current_state != GameManager.GameState.PLAYING or _placement_active \
			or selection.unit_command_armed or selection.touch_area_selection_armed or _current_unit_command_mode() != "smart":
		return 0
	selection._prune_stale_selection()
	var home := _fall_back_home()
	if not home or home.get_instance_id() != home_id or selection.selected.is_empty():
		return 0
	for unit: Variant in selection.selected:
		if not _is_live_owned_fighter(unit) or unit.unit_type == UnitData.UnitType.VILLAGER or unit.current_state == UnitBase.State.GARRISONED:
			return 0
	if NetworkSession.is_client() and NetworkSession.selection_ids(selection.selected).size() != selection.selected.size():
		return 0
	# Aim just outside the footprint on the connected side. The same Move
	# command as a tap handles formation, navigation and the client request.
	var exit_tile := _resolve_production_egress(home)
	if not exit_tile.valid:
		return 0
	_move_command_armed = true
	var sent := _on_move_command(exit_tile.tile)
	if sent > 0 and _match_learning.active and GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD and not NetworkSession.is_network_match():
		# Move also acknowledges fighters already settled in their town slots.
		for fighter: UnitBase in selection.selected:
			if fighter.global_position.distance_to(fighter.move_target) > GROUP_ORDER_PLANNER.SETTLED_SLOT_RADIUS_WORLD:
				_match_learning.observe_fall_back()
				_update_progression_hint()
				break
	return sent


# =========================================================================
#  KEYBOARD INPUT
# =========================================================================

func _unhandled_input(event: InputEvent) -> void:
	# Handle input-action-based gameplay shortcuts
	if not event.is_pressed() or event.is_echo():
		return
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return

	if event.is_action("cancel"):
		_handle_escape()
		get_viewport().set_input_as_handled()
	elif event.is_action("center_selection"):
		_center_camera_on_selection()
		get_viewport().set_input_as_handled()
	elif event.is_action("idle_villager"):
		_on_idle_villager_pressed()
		get_viewport().set_input_as_handled()
	elif event.is_action("train_unit"):
		_handle_production_hotkey()
		get_viewport().set_input_as_handled()
	elif event.is_action("toggle_build_menu"):
		_on_build_menu_pressed_hotkey()
		get_viewport().set_input_as_handled()
	elif event.is_action("select_tc"):
		_select_town_center()
		get_viewport().set_input_as_handled()
	elif event.is_action("select_all_military"):
		_select_all_military()
		get_viewport().set_input_as_handled()
	elif event.is_action("find_army"):
		_find_army()
		get_viewport().set_input_as_handled()
	elif event.is_action("toggle_stance"):
		_toggle_stance()
		get_viewport().set_input_as_handled()
	elif event.is_action("patrol_command"):
		_arm_patrol_command()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		# Ctrl+A: select all own units
		if key_event.keycode == KEY_A and key_event.ctrl_pressed:
			game_map.selection_mgr.select_all_own_units()
			get_viewport().set_input_as_handled()
		# +/= key: increase game speed
		elif key_event.keycode == KEY_EQUAL or key_event.keycode == KEY_KP_ADD:
			_cycle_game_speed(1)
			get_viewport().set_input_as_handled()
		# - key: decrease game speed
		elif key_event.keycode == KEY_MINUS or key_event.keycode == KEY_KP_SUBTRACT:
			_cycle_game_speed(-1)
			get_viewport().set_input_as_handled()
		# T key: stop selected units
		elif key_event.keycode == KEY_T:
			_stop_selected_units()
			get_viewport().set_input_as_handled()
		# Delete key: destroy own selected building
		elif key_event.keycode == KEY_DELETE:
			_delete_selected_building()
			get_viewport().set_input_as_handled()
		# Control groups: Ctrl+0-9 save, 0-9 recall
		elif key_event.keycode >= KEY_0 and key_event.keycode <= KEY_9:
			var group_idx: int = key_event.keycode - KEY_0
			if key_event.ctrl_pressed:
				_save_control_group(group_idx)
			else:
				_recall_control_group(group_idx)
			get_viewport().set_input_as_handled()


const GAME_SPEEDS: Array[float] = [0.5, 1.0, 2.0, 3.0]

func _cycle_game_speed(direction: int) -> void:
	if NetworkSession.is_network_match():
		return
	var current_speed: float = Engine.time_scale
	var current_idx: int = 1  # default to 1x
	for i in GAME_SPEEDS.size():
		if absf(GAME_SPEEDS[i] - current_speed) < 0.01:
			current_idx = i
			break
	var new_idx: int = clampi(current_idx + direction, 0, GAME_SPEEDS.size() - 1)
	Engine.time_scale = GAME_SPEEDS[new_idx]
	hud.sync_speed_display(GAME_SPEEDS[new_idx])
	hud.show_notification("Speed: %.1fx" % GAME_SPEEDS[new_idx], Color(0.8, 0.8, 0.8))


func _handle_escape() -> void:
	if hud.close_secondary_surface():
		return
	if _placement_active:
		_cancel_placement()
		return
	if hud.is_build_menu_open():
		hud.close_build_menu()
		return
	if _patrol_command_armed:
		_clear_armed_unit_commands()
		hud.show_notification("Command mode canceled", Color(0.75, 0.7, 0.55))
		return
	if _move_command_armed or _attack_move_command_armed:
		_clear_armed_unit_commands()
		hud.show_notification("Command mode canceled", Color(0.75, 0.7, 0.55))
		return
	if game_map.selection_mgr.touch_area_selection_armed:
		game_map.selection_mgr.set_touch_area_selection_armed(false)
		return
	if deck_orders != null and deck_orders.back():
		return
	if not game_map.selection_mgr.selected.is_empty():
		game_map.selection_mgr.deselect_all()
		return
	# Back removes one layer at a time. Once the field has no active context,
	# the same key reaches the match menu; HUD owns Back while the tree is paused.
	_on_pause_requested()


func _center_camera_on_selection() -> void:
	var selected: Array = game_map.selection_mgr.selected
	var subjects: Array[Rect2] = []
	for node: Node2D in selected:
		if is_instance_valid(node) and node.is_visible_in_tree():
			subjects.append(_get_camera_subject_bounds(node))
	if subjects.is_empty():
		return
	game_map.frame_world_bounds(subjects, hud.get_world_safe_rect(), hud.get_world_occlusion_rects())


func _on_build_menu_pressed_hotkey() -> void:
	hud._on_build_menu_pressed()


func _on_pause_requested() -> void:
	if GameManager.current_state == GameManager.GameState.PAUSED:
		return
	if hud.is_build_menu_open():
		hud.close_build_menu()
	_cancel_placement()
	_pause_open_count += 1
	GameManager.set_paused(true)
	_sync_hud_modal_state()
	_refresh_first_session_diagnostics()


func _on_resume_requested() -> void:
	if GameManager.current_state != GameManager.GameState.PAUSED:
		return
	if not NetworkSession.is_network_match() and is_instance_valid(_match_background_guard) and _match_background_guard.backgrounded:
		return
	GameManager.set_paused(false)
	_sync_hud_modal_state()
	if _match_learning.active:
		_update_progression_hint()
	_refresh_first_session_diagnostics()


func _on_problem_report_requested() -> void:
	var playtest: Node = get_node_or_null("/root/PlaytestDiagnostics")
	if playtest == null:
		return
	playtest.call("record_event", "report_context", {
		"entry_point": "result" if _game_over_shown else "pause",
		"match_mode": GameManager.get_match_mode(),
		"match_mode_name": SkirmishData.get_mode_name(GameManager.get_match_mode()),
		"game_seconds": GameManager.game_time,
		"game_speed": Engine.time_scale,
		"ui_scale": GameManager.ui_scale,
		"selection_count": game_map.selection_mgr.selected.size(),
		"secondary_surface": hud.get_secondary_surface_name(),
		"armed_move": _move_command_armed,
		"armed_attack": _attack_move_command_armed,
		"armed_patrol": _patrol_command_armed,
	})
	if _game_over_shown:
		playtest.call("record_event", "match_result", {
			"match_mode": GameManager.get_match_mode(),
			"match_mode_name": SkirmishData.get_mode_name(GameManager.get_match_mode()),
			"winner_id": int(match_summary_diagnostics.get("winner_id", -1)),
			"is_victory": bool(match_summary_diagnostics.get("is_victory", false)),
			"victory_reason": _victory_reason,
			"game_seconds": GameManager.game_time,
			"army_trained": int(match_summary_diagnostics.get("army_trained", 0)),
			"units_lost": int(match_summary_diagnostics.get("units_lost", 0)),
			"resources_gathered": int(match_summary_diagnostics.get("resources_gathered", 0)),
			"sacred_control_seconds": int(match_summary_diagnostics.get("sacred_control_seconds", 0)),
			"learning": match_summary_diagnostics.get("learning", {}),
		})
	var report: Dictionary = playtest.call("mark_report")
	if OS.has_feature("web"):
		return  # The Web bridge shows its report card while the match stays paused.
	var dialog := AcceptDialog.new()
	dialog.name = "PlaytestReportDialog"
	dialog.theme = KingdomTheme.create_theme()
	dialog.title = "Playtest log saved"
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	dialog.dialog_text = "Report code: %s\n\nRecent game inputs were saved on this device.\nAttach playtest-diagnostics.json when reporting the problem." % str(report.get("problem", {}).get("id", ""))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	hud.add_child(dialog)
	dialog.dialog_autowrap = true
	KingdomTheme.apply_primary(dialog.get_ok_button())
	var report_size: Vector2 = get_viewport().get_visible_rect().size - Vector2(32, 64)
	dialog.popup_centered(Vector2i(minf(460, report_size.x), minf(230, report_size.y)))


func _on_surrender_requested() -> void:
	if NetworkSession.is_client():
		# The server ends the match for both, like any other result.
		if not NetworkSession.send_command("surrender"):
			hud.show_notification("Not sent · check connection", KingdomTheme.AMBER)
		_on_resume_requested()
		return
	if GameManager.current_state not in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]:
		return
	_on_resume_requested()
	_conclude_match(1, "Surrender")


func _on_quit_to_menu_requested() -> void:
	if not NetworkSession.is_network_match() and GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]:
		if not await SoloSave.save_and_wait("exit"):
			return
	if NetworkSession.is_client():
		NetworkSession.leave_match()
	Engine.time_scale = 1.0
	GameManager.set_paused(false)
	GameManager.set_state(GameManager.GameState.MENU)
	# Touch Buttons finish release dispatch after their pressed signal returns.
	# Keep the current scene alive until that dispatch has fully unwound.
	get_tree().call_deferred("change_scene_to_file", "res://scenes/ui/main_menu.tscn")


func _is_live_owned_fighter(entry: Variant) -> bool:
	# Ownership precedes mutable reads; inert online replicas use the same
	# public armed-unit facts. Scout movement and saved groups stay separate.
	return is_instance_valid(entry) and entry is UnitBase and entry.player_owner == 0 and entry.is_inside_tree() and not entry.is_queued_for_deletion() and entry.current_state != UnitBase.State.DEAD and entry.hp > 0.0 and not entry is Villager and entry.unit_type != UnitData.UnitType.SCOUT and entry.damage > 0.0


func _select_all_military(from_hud: bool = false) -> void:
	# Consume the view before select_many retires the old selection's contacts.
	var preview: bool = from_hud and hud.take_sacred_view_for_army()
	var fighters: Array[Node2D] = []
	for entry: Variant in _player_units[0]:
		if _is_live_owned_fighter(entry):
			fighters.append(entry as Node2D)
	if not fighters.is_empty():
		# Only carry layout through this synchronous replacement. The old
		# buttons and all their pending contacts still retire normally.
		_army_refresh_slots = hud.get_army_chip_slots()
		game_map.selection_mgr.select_many(fighters)
		_army_refresh_slots.clear()
		if preview and is_instance_valid(game_map.sacred_site):
			_offer_sacred_march()
	else:
		hud.show_notification("No fighters yet. Recruit Warriors from a Barracks.", KingdomTheme.AMBER)
	_military_shortcut_invocation_count += 1
	_military_shortcut_last_timestamp_ms = maxi(
		Time.get_ticks_msec(),
		_military_shortcut_last_timestamp_ms + 1
	)
	_military_shortcut_selected_count = fighters.size()
	_military_shortcut_selected_paths.clear()
	for unit: Node2D in fighters:
		_military_shortcut_selected_paths.append(str(unit.get_path()))
	_refresh_first_session_diagnostics()


func _find_army() -> void:
	var center := Vector2.ZERO
	var count: int = 0
	for entry: Variant in _player_units[0]:
		if _is_live_owned_fighter(entry):
			center += (entry as UnitBase).global_position
			count += 1
	if count > 0:
		game_map.note_camera_interaction()
		game_map.camera.position = center / float(count)
		game_map._clamp_camera()
	else:
		hud.show_notification("No fighters yet. Recruit Warriors from a Barracks.", KingdomTheme.AMBER)


# =========================================================================
#  CONTROL GROUPS
# =========================================================================

func _save_control_group(index: int) -> void:
	var owned: Array[Node2D] = []
	for entry: Variant in game_map.selection_mgr.selected:
		if not _is_own_control_group_entry(entry):
			continue
		var node := entry as Node2D
		if not bool(game_map.selection_mgr.call("_is_current_selection_entry", node)):
			continue
		owned.append(node)
	_control_groups[index] = owned
	if owned.size() > 0:
		hud.show_notification("Group %d: %d units" % [index, owned.size()], Color(0.7, 0.8, 0.7))


func _recall_control_group(index: int) -> void:
	var group: Array = _control_groups[index]
	# Control groups are ownership-only. Reject enemy/neutral entries before any
	# mutable state or position read so a stale or injected group cannot become a
	# live fog-of-war tracker.
	var valid: Array[Node2D] = []
	for entry: Variant in group:
		if not _is_own_control_group_entry(entry):
			continue
		var node := entry as Node2D
		if not bool(game_map.selection_mgr.call("_is_current_selection_entry", node)):
			continue
		valid.append(node)

	# SelectionManager performs the final canonical validation. Persist and use
	# only what it actually accepted, rather than the pre-validation candidates.
	game_map.selection_mgr.select_many(valid)
	var recalled: Array[Node2D] = game_map.selection_mgr.selected.duplicate()
	_control_groups[index] = recalled

	if recalled.is_empty():
		return

	# Double-tap detection: center camera on group
	var now: float = Time.get_ticks_msec() / 1000.0
	var is_double: bool = (
		_last_group_tap[index] > 0.0
		and now - _last_group_tap[index] < GROUP_DOUBLE_TAP_TIME
	)
	_last_group_tap[index] = now

	# Center camera on double-tap
	if is_double:
		var center := Vector2.ZERO
		for node in recalled:
			center += node.global_position
		center /= float(recalled.size())
		game_map.note_camera_interaction()
		game_map.camera.position = center
		game_map._clamp_camera()


func _is_own_control_group_entry(entry: Variant) -> bool:
	if not is_instance_valid(entry) or not entry is Node2D:
		return false
	if entry is UnitBase:
		return (entry as UnitBase).player_owner == 0
	if entry is BuildingBase:
		return (entry as BuildingBase).player_owner == 0
	return false


func _stop_selected_units() -> void:
	if _send_network_selection("stop"):
		_clear_armed_unit_commands()
		return
	_clear_armed_unit_commands(false)
	var selected: Array = game_map.selection_mgr.selected
	_worker_order_undo.supersede(0, selected)
	_refresh_worker_undo_hud()
	var stopped: int = 0
	for node in selected:
		if node is UnitBase and node.player_owner == 0:
			node.command_stop()
			stopped += 1
	if stopped > 0:
		hud.show_notification("Units stopped", Color(0.7, 0.7, 0.7))
	_refresh_unit_command_hud()


## The rested Chevaliers in the selection charge (UnitAbilities.order_charge).
func request_charge() -> void:
	if _send_network_selection("charge"):
		return
	var riders: Array = game_map.selection_mgr.selected.filter(_is_own_control_group_entry)
	var refusal: String = UnitAbilities.order_charge(riders)
	if not refusal.is_empty():
		hud.show_notification(refusal, Color(0.7, 0.7, 0.7))


func _delete_selected_building() -> void:
	if NetworkSession.is_client():
		var selection: Array = game_map.selection_mgr.selected
		if selection.size() == 1:
			NetworkSession.send_command("delete", {"target": NetworkSession.entity_id(selection[0])})
		return
	var selected: Array = game_map.selection_mgr.selected
	if selected.size() != 1:
		return
	var first: Node2D = selected[0]
	if not (first is BuildingBase):
		return
	var b: BuildingBase = first as BuildingBase
	if b.player_owner != 0:
		return
	# Don't allow deleting the Town Center
	if b.building_type == BuildingData.BuildingType.TOWN_CENTER:
		hud.show_notification("Cannot delete Town Center!", Color(1.0, 0.4, 0.3))
		return
	# Refund 50% of building cost
	var cost: Dictionary = BuildingData.get_building_cost(b.building_type, 0)
	for res_type in cost:
		ResourceManager.add_resource(0, res_type, int(cost[res_type] * 0.5))
	hud.show_notification("Building demolished (50%% refund)", Color(0.8, 0.7, 0.5))
	game_map.selection_mgr.deselect_all()
	b.take_damage(b.max_hp + 1)  # Destroy it


func _toggle_stance() -> void:
	if _send_network_selection("stance"):
		return
	var selected: Array = game_map.selection_mgr.selected
	if selected.is_empty():
		return
	_worker_order_undo.supersede(0, selected)
	_refresh_worker_undo_hud()
	var toggled: int = 0
	for node in selected:
		if node is UnitBase and node.player_owner == 0:
			var u: UnitBase = node as UnitBase
			if u.stance == UnitBase.Stance.AGGRESSIVE:
				u.stance = UnitBase.Stance.STAND_GROUND
			else:
				u.stance = UnitBase.Stance.AGGRESSIVE
			u.queue_redraw()
			toggled += 1
	if toggled > 0:
		var first_unit: UnitBase = null
		for node in selected:
			if node is UnitBase:
				first_unit = node as UnitBase
				break
		if first_unit:
			var stance_name: String = "Stand Ground" if first_unit.stance == UnitBase.Stance.STAND_GROUND else "Aggressive"
			hud.show_notification("Stance: %s" % stance_name, Color(0.8, 0.7, 0.5))
	_refresh_unit_command_hud()


func _arm_move_command() -> void:
	if not _has_selected_owned_units():
		hud.show_notification("Select your units first", Color(1.0, 0.55, 0.35))
		return
	if _move_command_armed:
		_clear_armed_unit_commands()
		return
	_move_command_armed = true
	_attack_move_command_armed = false
	_patrol_command_armed = false
	_sync_selection_command_mode()
	_refresh_unit_command_hud()


func _arm_attack_move_command() -> void:
	if not _has_selected_owned_units():
		hud.show_notification("Select your units first", Color(1.0, 0.55, 0.35))
		return
	if _attack_move_command_armed:
		_clear_armed_unit_commands()
		return
	_move_command_armed = false
	_attack_move_command_armed = true
	_patrol_command_armed = false
	_sync_selection_command_mode()
	_refresh_unit_command_hud()


func _has_selected_owned_units() -> bool:
	for node in game_map.selection_mgr.selected:
		if is_instance_valid(node) and node is UnitBase and (node as UnitBase).player_owner == 0:
			return true
	return false


func _clear_armed_unit_commands(refresh_hud: bool = true) -> void:
	_move_command_armed = false
	_attack_move_command_armed = false
	_patrol_command_armed = false
	_sync_selection_command_mode()
	if refresh_hud:
		_refresh_unit_command_hud()


func _sync_selection_command_mode() -> void:
	if game_map == null or game_map.selection_mgr == null:
		return
	game_map.selection_mgr.set_unit_command_armed(
		_move_command_armed or _attack_move_command_armed or _patrol_command_armed
	)


func _current_unit_command_mode() -> String:
	if _move_command_armed:
		return "move"
	if _attack_move_command_armed:
		return "attack_move"
	if _patrol_command_armed:
		return "patrol"
	return "smart"


func _refresh_unit_command_hud() -> void:
	if hud == null or game_map == null or game_map.selection_mgr == null:
		return
	var authorized: bool = false
	var has_military: bool = false
	var stance_name: String = "Aggressive"
	var stance_set: bool = false
	for node in game_map.selection_mgr.selected:
		if not is_instance_valid(node) or not node is UnitBase:
			continue
		var unit := node as UnitBase
		if unit.player_owner != 0:
			continue
		authorized = true
		if unit.unit_type != UnitData.UnitType.VILLAGER:
			has_military = true
		if not stance_set:
			stance_name = "Stand Ground" if unit.stance == UnitBase.Stance.STAND_GROUND else "Aggressive"
			stance_set = true
	hud.configure_unit_commands(authorized, has_military, stance_name, _current_unit_command_mode())


func _deselect_from_hud() -> void:
	_clear_armed_unit_commands(false)
	game_map.selection_mgr.cancel_touch_gesture()
	game_map.selection_mgr.deselect_all()


func _arm_patrol_command() -> void:
	var selected: Array = game_map.selection_mgr.selected
	if selected.is_empty():
		return
	var has_military: bool = false
	for node in selected:
		if node is UnitBase and node.player_owner == 0 and node.unit_type != UnitData.UnitType.VILLAGER:
			has_military = true
			break
	if not has_military:
		hud.show_notification("Patrol requires military units", Color(1.0, 0.55, 0.35))
		return
	_move_command_armed = false
	_attack_move_command_armed = false
	_patrol_command_armed = true
	_sync_selection_command_mode()
	_refresh_unit_command_hud()


func _select_town_center() -> void:
	if is_instance_valid(_player_town_center):
		game_map.note_camera_interaction()
		game_map.selection_mgr.select_single(_player_town_center)
		game_map.camera.position = _get_initial_camera_focus(_player_town_center.global_position)
		game_map._clamp_camera()
		_update_progression_hint()
		return
	for building in _player_buildings[0]:
		if is_instance_valid(building) and building.building_type == BuildingData.BuildingType.TOWN_CENTER:
			_player_town_center = building
			game_map.note_camera_interaction()
			game_map.selection_mgr.select_single(building)
			game_map.camera.position = _get_initial_camera_focus(building.global_position)
			game_map._clamp_camera()
			_update_progression_hint()
			return


func _handle_production_hotkey() -> void:
	var selected: Array = game_map.selection_mgr.selected
	if selected.is_empty():
		return
	var first: Node2D = selected[0]
	if not (first is BuildingBase):
		return
	var building: BuildingBase = first as BuildingBase
	if not building.can_train():
		return
	if building.trainable_units.size() > 0:
		_on_train_unit_requested(building, building.trainable_units[0])


# =========================================================================
#  IDLE VILLAGER CYCLING
# =========================================================================

func _on_idle_villager_pressed() -> void:
	var idle_villagers: Array = []
	for unit in _player_units[0]:
		if is_instance_valid(unit) and unit is Villager and unit.current_state == UnitBase.State.IDLE:
			idle_villagers.append(unit)
	if idle_villagers.is_empty():
		return
	# G1: pressing Find idle again while the worker it found is still selected
	# and still idle (no order given) gathers every idle worker, so a crew left
	# idle by a finished berry patch or a raid takes one order instead of one
	# per worker. Giving the found worker an order keeps one-by-one cycling.
	var found: Node = _idle_find_last.get_ref() as Node if _idle_find_last != null else null
	var again: bool = idle_villagers.size() > 1 and found != null and found in idle_villagers \
		and game_map.selection_mgr.selected.size() == 1 and game_map.selection_mgr.selected[0] == found
	_idle_find_last = null
	if again:
		var crew: Array[Node2D] = []
		for unit: Variant in idle_villagers:
			crew.append(unit as Node2D)
		game_map.selection_mgr.select_many(crew)
		hud.show_notification("All %d idle workers selected. Tap a resource or a foundation." % crew.size(), KingdomTheme.PARCHMENT, 3.0)
		return
	_idle_villager_index = _idle_villager_index % idle_villagers.size()
	var target: UnitBase = idle_villagers[_idle_villager_index]
	_idle_villager_index = (_idle_villager_index + 1) % idle_villagers.size()
	game_map.selection_mgr.deselect_all()
	game_map.selection_mgr._add_to_selection(target)
	_idle_find_last = weakref(target)
	game_map.note_camera_interaction()
	game_map.camera.position = target.global_position


func _update_idle_villager_count() -> void:
	var idle_count: int = 0
	var military_count: int = 0
	var vill_food: int = 0
	var vill_wood: int = 0
	var vill_gold: int = 0
	var vill_build: int = 0
	for unit in _player_units[0]:
		if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
			continue
		if unit is Villager:
			var v: Villager = unit as Villager
			if v.current_state == UnitBase.State.IDLE:
				idle_count += 1
			# A carried resource type is cargo, not evidence of an active job.
			match v.get_economy_task():
				"food": vill_food += 1
				"wood": vill_wood += 1
				"gold": vill_gold += 1
				"build": vill_build += 1
		elif _is_live_owned_fighter(unit):
			military_count += 1
	hud.update_idle_villager_count(idle_count)
	hud.update_military_count(military_count)
	hud.update_villager_tasks(vill_food, vill_wood, vill_gold, vill_build)


# =========================================================================
#  PLAYER START SETUP
# =========================================================================

func _setup_player_start(player_id: int, spawn_tile: Vector2i) -> void:
	# Place Town Center.
	var tc := _spawn_building(BuildingData.BuildingType.TOWN_CENTER, player_id, spawn_tile)
	tc.complete_instantly()
	if player_id == 0:
		_player_town_center = tc
	# Note: pop cap is already handled by _on_building_constructed via complete_instantly()

	# Note: TC production queue is already connected in _spawn_building().

	# Every starting worker uses the same per-civilization rates as a paid recruit.
	var offsets: Array[Vector2i] = game_map.map_generator.get_starting_villager_offsets(player_id).slice(0, UnitData.get_starting_villager_count())
	var villagers: Array[UnitBase] = []
	for offset in offsets:
		var vill_tile: Vector2i = spawn_tile + offset
		var vill_pos: Vector2 = game_map.tile_to_world(vill_tile)
		var v := _spawn_unit(UnitData.UnitType.VILLAGER, player_id, vill_pos)
		if v:
			villagers.append(v)

	# A free initial Scout uses ordinary population accounting and the same
	# connected egress as paid recruits, without overlapping a starting worker.
	var occupied_tiles: Array[Vector2i] = []
	for villager: UnitBase in villagers:
		occupied_tiles.append(game_map.world_to_tile(villager.global_position))
	var scout_start: Dictionary = _resolve_production_egress(tc, occupied_tiles)
	if bool(scout_start.get("valid", false)):
		_spawn_unit(UnitData.UnitType.SCOUT, player_id, scout_start.world_position)
	else:
		push_error("Starting town has no connected Scout egress for player %d" % player_id)

	# Initial workers gather food and wood; new workers open the gold assignment.
	# Use call_deferred so resource nodes are spawned first.
	call_deferred("_auto_assign_starting_villagers", villagers)


func _auto_assign_starting_villagers(villagers: Array) -> void:
	# Workstream A: the opening is the home flock, so every starting villager
	# begins on one sheep. Maps without wildlife keep the old split below.
	if WildlifeDirector.assign_opening_villagers(self, villagers):
		return
	var assignments: Array[String] = ["food", "wood", "gold", "food"]
	for i in villagers.size():
		var v: UnitBase = villagers[i] as UnitBase
		if not is_instance_valid(v):
			continue
		var res_type: String = assignments[i] if i < assignments.size() else "food"
		var resource_node: Node2D = game_map.get_nearest_resource_node(res_type, v.global_position, v.player_owner, v)
		if resource_node and v.has_method("command_gather"):
			v.command_gather(resource_node)


# =========================================================================
#  UNIT SPAWNING
# =========================================================================

func _spawn_unit(
	unit_type: int,
	player_id: int,
	world_pos: Vector2,
	source_queue: ProductionQueue = null,
	restore_population: bool = false
) -> UnitBase:
	var pop_cost: int = int(UnitData.UNITS.get(unit_type, {}).get("pop_cost", 1))
	var scene: PackedScene = _unit_scenes.get(unit_type)
	if scene == null:
		push_warning("No scene for unit type %d" % unit_type)
		return null

	var instance: Node = scene.instantiate()
	if instance == null or not instance is UnitBase:
		if instance != null:
			instance.free()
		push_warning("Unit scene for type %d did not instantiate UnitBase" % unit_type)
		return null
	var unit: UnitBase = instance as UnitBase
	var population_committed: bool = false
	if source_queue == null and not restore_population:
		if not GameManager.add_population(player_id, pop_cost):
			unit.free()
			push_warning("No population room to spawn unit type %d for player %d" % [unit_type, player_id])
			return null
		population_committed = true
	var units_container: Node = game_map.get_node_or_null("UnitsContainer") if game_map != null else null
	if units_container == null:
		if population_committed:
			GameManager.remove_population(player_id, pop_cost)
		unit.free()
		push_warning("Cannot spawn unit type %d without UnitsContainer" % unit_type)
		return null
	if source_queue != null:
		if not source_queue.consume_completed_population_reservation():
			unit.free()
			push_warning("Cannot spawn unit type %d without its population reservation" % unit_type)
			return null
	unit.player_owner = player_id
	unit.unit_type = unit_type
	unit.global_position = world_pos
	unit.set_team_color(TEAM_COLORS[player_id])

	units_container.add_child(unit)
	_player_units[player_id].append(unit)

	# Researched bonuses reach a new unit as it loads its stats
	# (ResearchEffects.apply_unit_bonuses); gathering, attack and armor are
	# read from the modifier registry when used.

	# Track unit death.
	unit.unit_died.connect(_on_unit_died.bind(player_id))
	unit.attack_landed.connect(_on_unit_attack_landed)
	unit.damage_received.connect(_on_unit_damaged)

	# Under-attack detection for player units.
	if player_id == 0:
		unit.damage_received.connect(_on_player_unit_damaged)
		unit.navigation_failed.connect(_on_player_unit_navigation_failed)

	# Track resource deposits for stats.
	if unit.has_signal("resource_deposited"):
		unit.resource_deposited.connect(_on_resource_deposited.bind(player_id))

	# Register with AI if it's the AI's unit.
	var unit_ai: AIController = _ai_for(player_id)
	if unit_ai != null and not NetworkSession.is_network_match():
		unit_ai.register_unit(unit)

	return unit


func _on_unit_damaged(unit: UnitBase, _hp_loss: float) -> void:
	if _fight_report != null:
		_fight_report.note_hit(unit)


func _on_unit_attack_landed(attacker: UnitBase, defender: UnitBase, hp_loss: float, _counter_bonus: float) -> void:
	# Only real lethal impacts observed by the victim's side become a lesson.
	# A final score or a hidden enemy never supplies a guessed killer.
	if NetworkSession.is_client() or not is_instance_valid(attacker) or not is_instance_valid(defender):
		return
	if hp_loss <= 0.0 or defender.hp > 0.0 or attacker.player_owner == defender.player_owner:
		return
	if attacker.player_owner not in [0, 1] or defender.player_owner not in [0, 1]:
		return
	if _fight_report != null:
		_fight_report.note_kill(attacker, defender)
	if attacker.unit_type not in BATTLE_RECEIPTS_SCRIPT.CORE_TYPES or defender.unit_type not in BATTLE_RECEIPTS_SCRIPT.CORE_TYPES:
		return
	var observed: bool = is_instance_valid(game_map) and game_map.is_entity_visible_to_player(attacker, defender.player_owner)
	_battle_receipts.record_loss(defender.player_owner, defender.unit_type, attacker.unit_type, observed)


func _on_unit_trained(unit_type: int, player_id: int, source_queue: ProductionQueue) -> void:
	var producer: BuildingBase = source_queue.get_producing_building()
	var spawn_result: Dictionary = _resolve_production_egress(producer)
	if not bool(spawn_result.get("valid", false)):
		source_queue.reject_completed_unit()
		_update_population_display()
		push_warning("Training completed but no bounded walkable egress exists for unit type %d (player %d)" % [unit_type, player_id])
		return
	var spawn_pos: Vector2 = spawn_result.get("world_position", Vector2.ZERO)
	var unit: UnitBase = _spawn_unit(unit_type, player_id, spawn_pos, source_queue)
	if unit == null:
		source_queue.reject_completed_unit()
		_update_population_display()
		push_warning("Training completed but unit type %d could not spawn for player %d" % [unit_type, player_id])
		return
	_update_population_display()
	if player_id == 0:
		_match_learning.observe_training(unit, GameManager.game_time)
	_stats[player_id]["units_trained"] += 1
	if unit_type != UnitData.UnitType.VILLAGER:
		_stats[player_id]["army_trained"] += 1
	var use_default_villager_assignment: bool = (
		(player_id == 0 or NetworkSession.server_mode)
		and unit is Villager
		and not producer.has_custom_rally_point()
		and not _seat_ai.has(player_id)
	)
	if unit is Trader:
		(unit as Trader).command_trade(producer)
	elif not use_default_villager_assignment:
		_issue_production_rally(unit, producer.rally_point, producer)
	elif player_id != 0 and unit is Villager:
		_auto_assign_new_villager(unit)
	if player_id == 0:
		_update_idle_villager_count()
		_on_selection_changed(game_map.selection_mgr.selected)
		AudioManager.play_sfx("unit_trained")
		if (
			unit != null
			and unit_type == UnitData.UnitType.SCOUT
			and _guided_opening_active
			and _guided_stage == GuidedOpeningStage.MOVE_MILITARY
		):
			game_map.selection_mgr.select_single(unit)
			game_map.note_camera_interaction()
			game_map.camera.position = unit.global_position
			game_map.camera.reset_smoothing()
			_show_guided_toast("Scout ready · tap ground to explore")
			_update_progression_hint()
		# Auto-assign new villagers to gather the most needed resource
		if unit and unit_type == UnitData.UnitType.VILLAGER and use_default_villager_assignment:
			_auto_assign_new_villager(unit)
		# Warn when population is near cap
		var player_data: Dictionary = GameManager.players.get(0, {})
		var pop: int = player_data.get("population", 0)
		var cap: int = player_data.get("population_cap", 5)
		# H: housing below the limit is TouchEconomy's one tappable House toast
		# (it used to be a fresh pill on every birth near the cap).
		if pop >= cap and cap >= GameManager.get_player_population_limit(0):
			hud.show_notification("Maximum population reached (%d). Workers and troops share this limit." % cap, Color(1.0, 0.5, 0.2))


func _resolve_production_egress(producer: BuildingBase, excluded_tiles: Array[Vector2i] = []) -> Dictionary:
	## Choose the connected battlefield side within the three-ring spawn bound.
	## A walkable tile can be a tiny pocket sealed off by the producer itself;
	## spawning there permanently trapped paid units beside boundary buildings.
	if not is_instance_valid(producer) or game_map == null:
		return {"valid": false}
	var origin: Vector2i = game_map.world_to_tile(producer.global_position)
	var components: Array[Dictionary] = []
	var best: Dictionary = {"valid": false}
	var best_component_size: int = -1
	for ring: int in range(1, PRODUCTION_EGRESS_MAX_RING_TILES + 1):
		var candidates: Array[Vector2i] = []
		var min_x: int = origin.x - ring
		var max_x: int = origin.x + producer.footprint.x - 1 + ring
		var min_y: int = origin.y - ring
		var max_y: int = origin.y + producer.footprint.y - 1 + ring
		for y: int in range(min_y, max_y + 1):
			for x: int in range(min_x, max_x + 1):
				if x != min_x and x != max_x and y != min_y and y != max_y:
					continue
				var tile := Vector2i(x, y)
				if tile not in excluded_tiles and game_map.is_tile_walkable(tile):
					candidates.append(tile)
		if candidates.is_empty():
			continue
		candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			var a_world: Vector2 = game_map.tile_to_world(a)
			var b_world: Vector2 = game_map.tile_to_world(b)
			var a_rally_distance: float = a_world.distance_squared_to(producer.rally_point)
			var b_rally_distance: float = b_world.distance_squared_to(producer.rally_point)
			if not is_equal_approx(a_rally_distance, b_rally_distance):
				return a_rally_distance < b_rally_distance
			if a.y != b.y:
				return a.y < b.y
			return a.x < b.x
		)
		if candidates.size() > PRODUCTION_EGRESS_MAX_CANDIDATES:
			candidates.resize(PRODUCTION_EGRESS_MAX_CANDIDATES)
		for candidate: Vector2i in candidates:
			var component_size: int = -1
			for component: Dictionary in components:
				if component.has(candidate):
					component_size = component.size()
					break
			if component_size < 0:
				var connected: Dictionary = GROUP_ORDER_PLANNER._collect_connected_tiles(game_map, candidate)
				components.append(connected)
				component_size = connected.size()
			# For the same region, earlier rings and their rally-distance ordering
			# win. Connectivity is computed once per region for this transaction.
			if component_size <= best_component_size:
				continue
			best_component_size = component_size
			best = {"valid": true, "tile": candidate, "world_position": game_map.tile_to_world(candidate), "ring": ring}
	return best


func _issue_production_rally(unit: UnitBase, requested_rally: Vector2, producer: BuildingBase = null) -> bool:
	if not is_instance_valid(unit) or game_map == null:
		return false
	# A newborn walking to its rally shows that route once, like a direct order.
	_note_player_orders.call_deferred(unit.player_owner, [unit])
	if is_instance_valid(producer) and not producer.rally_orders.is_empty():
		for order: Dictionary in producer.rally_orders:
			var inherited: Dictionary = order.duplicate()
			if unit.unit_type != UnitData.UnitType.VILLAGER and str(order.get("kind", "")) == "move":
				var queued_route: PackedVector2Array = game_map.get_navigation_world_path(unit.global_position, order.position, PRODUCTION_RALLY_ARRIVAL_RADIUS)
				if not queued_route.is_empty():
					queued_route = _get_unoccupied_production_rally_path(unit, queued_route)
					inherited["position"] = queued_route[-1]
			unit.enqueue_order(inherited)
		return true
	if unit is Villager and is_instance_valid(producer) and producer.rally_resource_instance_id > 0:
		var worker: Villager = unit as Villager
		var accepted: bool = worker.command_gather_last_observed(
			producer.rally_resource_type, requested_rally,
			producer.rally_resource_instance_id, producer.rally_resource_is_building
		)
		# The rallied bush, tree or mine runs out long before the player stops
		# training, and an occupied Farm cannot take a second farmer. Either way
		# the newborn takes the nearest reachable resource of the same kind,
		# searched from the rally point so it keeps working where it was sent.
		if accepted and worker.current_state == UnitBase.State.IDLE:
			var origin: Vector2 = requested_rally if not producer.rally_resource_is_building else worker.global_position
			var alternative: Node2D = game_map.get_nearest_reachable_resource_node(producer.rally_resource_type, origin, worker.player_owner, {}, worker)
			if alternative != null:
				return worker.command_gather(alternative)
			# I2: none in sight (a mined-out gold rally): the nearest one seen.
			if worker.player_owner == 0 and worker._try_remembered_resource(game_map, producer.rally_resource_type):
				return true
		return accepted
	var route: PackedVector2Array = game_map.get_navigation_world_path(
		unit.global_position,
		requested_rally,
		PRODUCTION_RALLY_ARRIVAL_RADIUS
	)
	if route.is_empty():
		return false
	if unit.unit_type != UnitData.UnitType.VILLAGER:
		route = _get_unoccupied_production_rally_path(unit, route)
	var valid_destination: Vector2 = route[route.size() - 1]
	if unit.global_position.distance_to(valid_destination) <= PRODUCTION_RALLY_ARRIVAL_RADIUS:
		return false
	if unit.unit_type == UnitData.UnitType.VILLAGER or unit.damage <= 0.0:
		unit.command_move_path(route)
	else:
		# Reinforcements should defend themselves and resume this rally after
		# nearby combat, using attack-move for their production rally journey.
		unit.command_attack_move_path(route)
	return true


func _get_unoccupied_production_rally_path(unit: UnitBase, original_route: PackedVector2Array) -> PackedVector2Array:
	# Repeated births must not finish on the same idle sprite. Keep the public
	# marker intact and spread only military arrivals over a bounded nearby area.
	var rally_tile: Vector2i = game_map.world_to_tile(original_route[original_route.size() - 1])
	var candidates: Array[Vector2i] = []
	for dy: int in range(-PRODUCTION_RALLY_SLOT_RADIUS_TILES, PRODUCTION_RALLY_SLOT_RADIUS_TILES + 1):
		for dx: int in range(-PRODUCTION_RALLY_SLOT_RADIUS_TILES, PRODUCTION_RALLY_SLOT_RADIUS_TILES + 1):
			var tile := rally_tile + Vector2i(dx, dy)
			if game_map.is_tile_walkable(tile):
				candidates.append(tile)
	var rally_world: Vector2 = game_map.tile_to_world(rally_tile)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var a_distance: float = game_map.tile_to_world(a).distance_squared_to(rally_world)
		var b_distance: float = game_map.tile_to_world(b).distance_squared_to(rally_world)
		if not is_equal_approx(a_distance, b_distance):
			return a_distance < b_distance
		return a.y < b.y if a.y != b.y else a.x < b.x
	)
	for candidate: Vector2i in candidates:
		var destination: Vector2 = game_map.tile_to_world(candidate)
		if not _is_production_rally_slot_free(unit, destination):
			continue
		var route: PackedVector2Array = original_route
		if destination.distance_to(original_route[original_route.size() - 1]) > PRODUCTION_RALLY_ARRIVAL_RADIUS:
			route = game_map.get_navigation_world_path(unit.global_position, destination, PRODUCTION_RALLY_ARRIVAL_RADIUS)
		if not route.is_empty() and route[route.size() - 1].distance_to(destination) <= PRODUCTION_RALLY_ARRIVAL_RADIUS:
			return route
	# A crowded or sealed local area must not reject an already paid birth.
	return original_route


func _is_production_rally_slot_free(unit: UnitBase, destination: Vector2) -> bool:
	# Own positions and own issued movement destinations are public knowledge.
	# Hostile units, fog state, and hostile orders never influence slot choice.
	for entry: Variant in _player_units[unit.player_owner]:
		if not is_instance_valid(entry) or not entry is UnitBase or entry == unit:
			continue
		var other := entry as UnitBase
		if other.current_state == UnitBase.State.DEAD:
			continue
		if other.global_position.distance_to(destination) < PRODUCTION_RALLY_SLOT_CLEARANCE_WORLD:
			return false
		if other.current_state == UnitBase.State.MOVING and other.move_target.distance_to(destination) < PRODUCTION_RALLY_SLOT_CLEARANCE_WORLD:
			return false
		for queued: Dictionary in other.queued_orders:
			if queued.get("kind", "") == "move" and (queued.position as Vector2).distance_to(destination) < PRODUCTION_RALLY_SLOT_CLEARANCE_WORLD:
				return false
	return true


func _on_unit_died(unit: UnitBase, player_id: int) -> void:
	if player_id == 0:
		_match_learning.observe_loss(unit)
	_player_units[player_id].erase(unit)
	var pop_cost: int = UnitData.UNITS.get(unit.unit_type, {}).get("pop_cost", 1)
	GameManager.remove_population(player_id, pop_cost)
	_update_population_display()
	_stats[player_id]["units_lost"] += 1
	# The opposing player gets a kill credit
	var enemy_id: int = 1 if player_id == 0 else 0
	_stats[enemy_id]["units_killed"] += 1
	_match_story.record_death(unit, player_id)
	if _fight_report != null:
		_fight_report.note_death(unit)
	if player_id == 0:
		if unit.get("wildlife_hit") == true:
			if hud != null:
				hud.show_notification("A boar killed a Villager", KingdomTheme.RUST, 4.0)
		elif is_instance_valid(_battlefield_feedback):
			_battlefield_feedback.call("report_loss", UnitData.get_unit_name(unit.unit_type, unit.player_owner), unit.global_position)


func _on_resource_deposited(_resource_type: String, amount: int, player_id: int = 0) -> void:
	_stats[player_id]["resources_gathered"] += amount
	if player_id == 0:
		_match_learning.observe_deposit(_resource_type, amount)


func _auto_assign_new_villager(villager: UnitBase) -> void:
	# A purchase can empty the wood bank without changing long-term labor
	# needs. Assign only the newborn; preserve every existing player order.
	var counts: Dictionary = {"food": 0, "wood": 0, "gold": 0}
	var total_workers: int = 1
	for unit: Node in _player_units[villager.player_owner]:
		if not is_instance_valid(unit) or not unit is Villager or unit == villager or unit.current_state == UnitBase.State.DEAD:
			continue
		total_workers += 1
		match (unit as Villager).gather_type:
			Villager.GatherType.FOOD: counts["food"] += 1
			Villager.GatherType.WOOD: counts["wood"] += 1
			Villager.GatherType.GOLD: counts["gold"] += 1
	var weights: Dictionary = SkirmishData.get_new_worker_weights(GameManager.get_player_age(villager.player_owner))
	var priority: Array[String] = ["food", "wood", "gold"]
	var ranks: Dictionary = {"food": 0, "wood": 1, "gold": 2}
	priority.sort_custom(func(a: String, b: String) -> bool:
		var deficit_a: float = float(weights[a]) * total_workers - int(counts[a])
		var deficit_b: float = float(weights[b]) * total_workers - int(counts[b])
		return int(ranks[a]) < int(ranks[b]) if is_equal_approx(deficit_a, deficit_b) else deficit_a > deficit_b
	)
	for res_type in priority:
		var node: Node2D = game_map.get_nearest_reachable_resource_node(res_type, villager.global_position, villager.player_owner, {}, villager)
		if node != null and bool(villager.call("command_gather", node)):
			return


func _on_player_unit_damaged(unit: UnitBase, _hp_loss: float) -> void:
	if unit.get("wildlife_hit") == true:
		return  # A boar bite is not a raid; WildlifeDirector warns about the boar.
	_match_learning.observe_damage(unit, GameManager.game_time)
	_show_under_attack_alert(UnitData.get_unit_name(unit.unit_type, unit.player_owner), unit.global_position)
	if unit is Villager:
		home_attacked.emit(unit.global_position)


func _on_player_unit_navigation_failed(unit: UnitBase, _target_position: Vector2) -> void:
	if (
		GameManager.current_state != GameManager.GameState.PLAYING
		or not is_instance_valid(unit)
		or unit.player_owner != 0
		or unit.current_state == UnitBase.State.DEAD
		or not unit.is_selected
		or game_map == null
		or unit not in game_map.selection_mgr.selected
		or hud == null
	):
		return
	var now: int = Time.get_ticks_msec()
	if now < _navigation_feedback_available_msec:
		return
	_navigation_feedback_available_msec = now + 3000
	# Explain the failed order without disclosing unseen terrain or blockers.
	hud.show_notification("Route blocked. Try another spot.", KingdomTheme.RUST)


func _on_player_building_damaged(building: BuildingBase, _hp_loss: int) -> void:
	_show_under_attack_alert(building.building_name, building.global_position)
	home_attacked.emit(building.global_position)


func _show_under_attack_alert(target_name: String, world_position: Vector2) -> void:
	if is_instance_valid(_battlefield_feedback):
		if bool(_battlefield_feedback.call("report_attack", target_name, world_position)):
			AudioManager.play_sfx("under_attack")



# =========================================================================
#  BUILDING SPAWNING
# =========================================================================

func _spawn_building(building_type: int, player_id: int, tile_pos: Vector2i) -> BuildingBase:
	var scene: PackedScene = _building_scenes.get(building_type)
	if scene == null:
		push_warning("No scene for building type %d" % building_type)
		return null

	var building: BuildingBase = scene.instantiate()
	building.player_owner = player_id
	building.building_type = building_type
	building.global_position = game_map.tile_to_world(tile_pos)

	game_map.get_node("BuildingsContainer").add_child(building)
	_player_buildings[player_id].append(building)
	if building.provides_food:
		game_map.register_harvestable(building)

	# Mark pathfinding obstacle.
	game_map.place_building_obstacle(tile_pos, building.footprint)

	# Connect building signals.
	building.construction_complete.connect(_on_building_constructed.bind(player_id))
	building.building_destroyed.connect(_on_building_destroyed.bind(player_id, tile_pos))
	if player_id == 0:
		building.damage_received.connect(_on_player_building_damaged)

	# Connect production queue if it has one.
	var pq: Node = building.get_production_queue()
	if pq == null:
		pq = building.get_node_or_null("ProductionQueue")
		if pq != null:
			building.set_production_queue(pq)
	if pq:
		var unit_trained_callback := Callable(self, "_on_unit_trained").bind(player_id, pq)
		if not pq.is_connected("unit_trained", unit_trained_callback):
			pq.connect("unit_trained", unit_trained_callback)
		if player_id == 0 and not pq.is_connected("queue_changed", _update_population_display):
			pq.connect("queue_changed", _update_population_display)

	# Register with AI.
	var building_ai: AIController = _ai_for(player_id)
	if building_ai != null and not NetworkSession.is_network_match():
		building_ai.register_building(building)

	return building


func _on_building_constructed(building: BuildingBase, player_id: int) -> void:
	if _ai_for(player_id) != null:
		_ai_construction_jobs.erase(building.get_instance_id())
	if building.pop_provided > 0:
		GameManager.grant_population_cap(player_id, building.get_instance_id(), building.pop_provided)
		_update_population_display()
	_stats[player_id]["buildings_built"] += 1
	if player_id == 0:
		AudioManager.play_sfx("building_complete")
		# Routine completions are told by the sound and the building itself; no
		# toast. The first House milestone yields to the guided banner, which
		# already narrates that step.
		if building.building_type == BuildingData.BuildingType.HOUSE and not _milestone_first_house:
			_milestone_first_house = true
			if not hud.is_guidance_on_screen():
				hud.show_hint("Milestone: First House complete.")
		if building.building_type in [
			BuildingData.BuildingType.BARRACKS,
			BuildingData.BuildingType.ARCHERY_RANGE,
			BuildingData.BuildingType.STABLE,
		] and not _milestone_first_military_building:
			_milestone_first_military_building = true
		_refresh_guided_opening_stage()
		_update_progression_hint()


func _on_building_destroyed(building: BuildingBase, player_id: int, tile_pos: Vector2i) -> void:
	if _ai_for(player_id) != null:
		# Combat destruction is a real loss (and AIController records a rebuild),
		# so stop recovery without refunding this construction transaction.
		_ai_construction_jobs.erase(building.get_instance_id())
	_player_buildings[player_id].erase(building)
	if building.provides_food:
		game_map.unregister_harvestable(building)
	_stats[player_id]["buildings_lost"] += 1
	game_map.remove_building_obstacle(tile_pos, building.footprint)
	if player_id == 0 and is_instance_valid(_battlefield_feedback):
		_battlefield_feedback.call("report_loss", building.building_name, building.global_position)

	if building.pop_provided > 0:
		# Existing units and reservations survive an over-cap state. The cap ledger
		# removes this provider's nominal contribution and rebalances every survivor.
		GameManager.revoke_population_cap(building.get_instance_id())
		_update_population_display()

	# Check win condition: Town Center destroyed.
	if building.building_type == BuildingData.BuildingType.TOWN_CENTER:
		var has_tc := false
		for b in _player_buildings[player_id]:
			# Round 2 E2: an unfinished foundation does not keep a broken kingdom alive.
			if is_instance_valid(b) and b.building_type == BuildingData.BuildingType.TOWN_CENTER and b.state == BuildingBase.State.ACTIVE:
				has_tc = true
				break
		if not has_tc:
			_fallen_town_center = building
			var winner_id: int = 1 if player_id == 0 else 0
			_conclude_match(winner_id, "%s destroyed" % building.building_name)


# =========================================================================
#  SELECTION + COMMANDS
# =========================================================================

func _on_world_gesture_started(_contact_id: int, _screen_position: Vector2) -> void:
	hud.notify_world_gesture_started()


func _on_world_context_opened() -> void:
	if hud.begin_world_context():
		hud.set_world_context_rect(game_map.selection_mgr.get_touch_context_rect())
	else:
		game_map.selection_mgr.close_touch_context()


## Tapping a type chip of a mixed selection keeps only that unit type.
func _on_selection_type_requested(unit_type: int) -> void:
	var kept: Array[Node2D] = []
	for node: Node2D in game_map.selection_mgr.selected:
		if is_instance_valid(node) and node is UnitBase and (node as UnitBase).player_owner == 0 and (node as UnitBase).unit_type == unit_type and (node as UnitBase).current_state != UnitBase.State.DEAD:
			kept.append(node)
	if kept.size() == game_map.selection_mgr.selected.size() and not kept.is_empty():
		# Already only this type (the second tap of a double tap on its chip):
		# take every one of them on the map.
		kept.clear()
		for unit: Variant in _player_units[0]:
			if is_instance_valid(unit) and unit is UnitBase and (unit as UnitBase).unit_type == unit_type and (unit as UnitBase).is_inside_tree() \
					and (unit as UnitBase).current_state != UnitBase.State.DEAD and (unit as UnitBase).current_state != UnitBase.State.GARRISONED:
				kept.append(unit)
	if not kept.is_empty():
		game_map.selection_mgr.select_many(kept)


func _on_selection_changed(selected_units: Array[Node2D]) -> void:
	if game_map.selection_mgr.is_selection_replacement():
		_clear_armed_unit_commands(false)
		hud.cancel_unit_order_contact()
	# Identity and authority change independently of the half-second status refresh.
	var identities: PackedStringArray = []
	var selected_fighters: int = 0
	var marching_fighters: int = 0
	for node: Node2D in selected_units:
		if not is_instance_valid(node):
			continue
		identities.append("%d:%s" % [node.get_instance_id(), str(node.get("player_owner"))])
		if _is_live_owned_fighter(node) and node.unit_type != UnitData.UnitType.VILLAGER and node.current_state != UnitBase.State.GARRISONED:
			selected_fighters += 1
			if node.is_attack_marching():
				marching_fighters += 1
	identities.sort()
	var context_key: String = "|".join(identities)
	if context_key != _selection_context_key:
		_selection_context_key = context_key
		_selection_context_revision += 1
		# An order for a fighting group cannot silently become a worker order
		# when the final fighter falls, including during a destination contact.
		var cleanup: bool = game_map.selection_mgr.is_selection_cleanup()
		var lost_last_fighter: bool = cleanup and _selection_has_fighters and selected_fighters == 0
		_selection_has_fighters = selected_fighters > 0
		if lost_last_fighter:
			_clear_armed_unit_commands(false)
		var from_deck: bool = deck_orders != null and deck_orders.is_ordering()
		if (not cleanup or lost_last_fighter) and not (from_deck and game_map.selection_mgr.keep_touch_for_new_pick()):
			game_map.selection_mgr.cancel_touch_gesture(true)
		hud.set_selection_context_revision(_selection_context_revision, cleanup, _selection_has_fighters)
	if selected_units.is_empty():
		_clear_armed_unit_commands(false)
		hud.clear_selection()
		_update_progression_hint()
		return

	var first: Node2D = selected_units[0]
	if first.is_in_group("sacred_sites"):
		_clear_armed_unit_commands(false)
		hud.show_sacred_site_selection(first.get_status())
		_update_progression_hint()
		return
	if first is WildlifeNode:  # Workstream A: animals describe themselves.
		_clear_armed_unit_commands(false)
		WildlifeDirector.show_selection(hud, first as WildlifeNode)
		_update_progression_hint()
		return
	if first is ResourceNode:
		_clear_armed_unit_commands(false)
		var r: ResourceNode = first as ResourceNode
		var type_name: String = r.resource_type.capitalize()
		var pct: int = int(float(r.remaining) / float(r.total_amount) * 100.0)
		hud.show_resource_info(type_name, r.remaining, r.total_amount, pct)
		_update_progression_hint()
		return
	if first is UnitBase:
		var u: UnitBase = first as UnitBase
		var action_text: String = u.get_trade_status() if u is Trader else UnitBase.State.keys()[u.current_state]
		# The worker owns its work intent; cargo never substitutes for status.
		if u is Villager:
			var v: Villager = u as Villager
			action_text = v.get_work_status()
		# Count selected units of same type
		var count: int = 0
		var total_hp: int = 0
		var total_max_hp: int = 0
		for node in selected_units:
			if node is UnitBase and (node as UnitBase).unit_type == u.unit_type:
				count += 1
				total_hp += int((node as UnitBase).hp)
				total_max_hp += int((node as UnitBase).max_hp)
		# A mixed army must describe the whole selection rather than claiming
		# every soldier has the first unit's type, damage and armor.
		var mixed_selection: bool = count < selected_units.size()
		var selection_title: String = UnitData.get_unit_name(u.unit_type, u.player_owner)
		if mixed_selection:
			count = selected_units.size()
			total_hp = 0
			total_max_hp = 0
			var includes_workers: bool = false
			for node in selected_units:
				if node is UnitBase:
					total_hp += int((node as UnitBase).hp)
					total_max_hp += int((node as UnitBase).max_hp)
					includes_workers = includes_workers or node is Villager
			selection_title = "Units" if includes_workers else "Army"
			action_text = "Mixed (%d units)" % count
		var stats: Dictionary = {"unit_type": u.unit_type, "player_owner": u.player_owner}
		if not mixed_selection and u is Villager:
			var worker_statuses: Dictionary = {}
			var cargo_types: Dictionary = {}
			var cargo_amount: int = 0
			var cargo_capacity: int = 0
			for node in selected_units:
				if node is Villager:
					var worker: Villager = node as Villager
					var status: String = worker.get_work_status()
					worker_statuses[status] = int(worker_statuses.get(status, 0)) + 1
					cargo_amount += worker.carried_amount
					cargo_capacity += worker.carry_capacity
					if worker.carried_amount > 0:
						for resource: String in worker.get_carried_resources():
							cargo_types[resource] = true
			if worker_statuses.size() > 1:
				action_text = "Mixed tasks"
			stats["cargo_amount"] = cargo_amount
			stats["cargo_capacity"] = cargo_capacity
			stats["cargo_resource"] = str(cargo_types.keys()[0]) if cargo_types.size() == 1 else "mixed"
		if mixed_selection:
			var role_counts: Dictionary = {}
			for node in selected_units:
				if node is UnitBase:
					var role_type: int = (node as UnitBase).unit_type
					role_counts[role_type] = int(role_counts.get(role_type, 0)) + 1
			stats["role_counts"] = role_counts
			stats["army_slots"] = _army_refresh_slots
		if not mixed_selection and not (u is Villager):
			# Enemy research is deliberately absent from client snapshots. Do not
			# present locally absent (or stale) enemy bonuses as observed stats.
			var stats_are_base: bool = NetworkSession.is_client() and u.player_owner != 0
			stats = {
				"unit_type": u.unit_type,
				"player_owner": u.player_owner,
				"damage": int(u.damage if stats_are_base else Combat.get_effective_attack(u)),
				"armor": int(u.armor if stats_are_base else Combat.get_effective_armor(u)),
				"range": int(round(MapData.world_to_range_tiles(u.attack_range))),
				"stats_are_base": stats_are_base,
			}
			var stance_name: String = "Stand Ground" if u.stance == UnitBase.Stance.STAND_GROUND else "Aggressive"
			stats["stance"] = stance_name
		stats["selected_fighters"] = selected_fighters
		stats["marching_fighters"] = marching_fighters
		if selected_fighters > 0 and selected_fighters == selected_units.size():
			var home := _fall_back_home()
			if home:
				stats["fall_back_home_id"] = home.get_instance_id()
		hud.show_unit_selection(selection_title, total_hp, total_max_hp, action_text, count, stats)
		_refresh_unit_command_hud()
	elif first is BuildingBase:
		_clear_armed_unit_commands(false)
		var b: BuildingBase = first as BuildingBase
		var queue_info: Array = []
		var trainable_units: Array = []
		# Enemy structures remain inspectable, but their production state and
		# command surface are private to their owner.
		if b.player_owner == 0:
			var pq: Node = b.get_production_queue()
			if pq:
				queue_info = pq.get_queue_info()
			trainable_units = b.trainable_units
		hud.show_building_selection(b.building_name, b.hp, b.max_hp, queue_info, trainable_units, b)
	_update_progression_hint()


func _set_production_rally(building: BuildingBase, target_tile: Vector2i, show_feedback: bool = true) -> bool:
	# Field recruitment gives the whole group one marker and one receipt.
	if NetworkSession.is_client():
		var world: Vector2 = game_map.tile_to_world(target_tile)
		var sent := NetworkSession.send_command("rally", {"target": NetworkSession.entity_id(building), "position": [world.x, world.y]})
		if sent and show_feedback:
			VFX.rally_indicator(get_tree(), world)
		return sent
	if GameManager.current_state != GameManager.GameState.PLAYING or not is_instance_valid(building) or building.player_owner != 0 or building.state != BuildingBase.State.ACTIVE or building.trainable_units.is_empty():
		return false
	var in_bounds: bool = target_tile.x >= 0 and target_tile.y >= 0 and target_tile.x < MapData.MAP_WIDTH and target_tile.y < MapData.MAP_HEIGHT
	# Hidden terrain never changes acceptance. The normal paid birth and rally
	# path later resolve its legal endpoint without exposing unseen blockers.
	if not in_bounds or (game_map.is_tile_visible_to_player(target_tile, 0) and not game_map.is_tile_walkable(target_tile)):
		if show_feedback:
			hud.show_notification("Can't rally there", Color(1.0, 0.62, 0.32))
		return false
	var world: Vector2 = game_map.tile_to_world(target_tile)
	building.set_rally_point(world)
	if show_feedback:
		VFX.rally_indicator(get_tree(), world)
		hud.show_notification("Rally point set: %s" % building.building_name, Color(0.58, 0.82, 1.0))
	return true


func _on_touch_attack_move_command(target_tile: Vector2i) -> int:
	_attack_move_command_armed = true
	_move_command_armed = false
	_patrol_command_armed = false
	return _on_move_command(target_tile)


func _on_cancel_queue_command() -> void:
	var selected: Array = game_map.selection_mgr.selected
	if NetworkSession.is_client():
		if selected.size() == 1 and selected[0] is BuildingBase:
			NetworkSession.send_command("cancel_orders", {"target": NetworkSession.entity_id(selected[0])})
		else:
			_send_network_selection("cancel_orders")
		return
	for entry: Node2D in selected:
		if entry is UnitBase and entry.player_owner == 0:
			entry.cancel_queued_orders()
		elif entry is BuildingBase and entry.player_owner == 0:
			entry.cancel_rally_orders()
	hud.show_notification("Queued destinations cleared.")


func _on_queue_order_command(world_position: Vector2, target: Node2D) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if NetworkSession.is_client():
		var payload: Dictionary = {"position": [world_position.x, world_position.y]}
		var selected: Array = game_map.selection_mgr.selected
		var sent: bool
		if selected.size() == 1 and selected[0] is BuildingBase:
			payload["target"] = NetworkSession.entity_id(selected[0])
			sent = NetworkSession.send_command("queue_rally", payload)
		else:
			if is_instance_valid(target) and target is BuildingBase:
				payload["target"] = NetworkSession.entity_id(target)
			sent = _dispatch_network_selection("queue_dropoff" if payload.has("target") else "queue_move", payload)
		if sent:
			VFX.move_indicator(get_tree(), world_position)
			HAPTICS.tap()
		return
	var tile: Vector2i = game_map.world_to_tile(world_position)
	if tile.x < 0 or tile.y < 0 or tile.x >= MapData.MAP_WIDTH or tile.y >= MapData.MAP_HEIGHT:
		return
	var dropoff: bool = is_instance_valid(target) and target is BuildingBase and target.player_owner == 0 and target.is_in_group("dropoff_buildings")
	if not dropoff and game_map.is_tile_visible_to_player(tile, 0) and not game_map.is_tile_walkable(tile):
		hud.show_notification("Destination unavailable. Choose another location.")
		return
	var order: Dictionary = {"kind": "dropoff", "target_id": target.get_instance_id(), "position": target.global_position} if dropoff else {"kind": "move", "position": game_map.tile_to_world(tile)}
	var accepted: int = 0
	var moveable: Array[UnitBase] = []
	if not dropoff:
		for entry: Node2D in game_map.selection_mgr.selected:
			if entry is UnitBase and entry.player_owner == 0 and entry.current_state != UnitBase.State.DEAD:
				moveable.append(entry)
		if moveable.size() > 1:
			accepted = _queue_movement_orders(moveable, tile, 0)
	for selected: Node2D in game_map.selection_mgr.selected:
		if not is_instance_valid(selected) or not (selected is UnitBase or selected is BuildingBase) or selected.player_owner != 0:
			continue
		if selected is UnitBase and (not dropoff or selected is Villager):
			if moveable.size() > 1:
				continue
			if selected.enqueue_order(order): accepted += 1
		elif selected is BuildingBase and selected.can_train() and not dropoff:
			if selected.enqueue_rally_order(order): accepted += 1
	if accepted > 0:
		VFX.move_indicator(get_tree(), world_position)
		HAPTICS.tap()
		hud.show_notification("Waypoint added")
	else:
		HAPTICS.refuse()


## A held resource while workers walk a route: gather it after their waypoints.
func _on_queue_gather_command(resource_node: Node2D) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or not is_instance_valid(resource_node):
		return
	if NetworkSession.is_client():
		if _dispatch_network_selection("queue_gather", NetworkSession.target_payload(resource_node)):
			VFX.gather_indicator(get_tree(), resource_node.global_position)
			HAPTICS.tap()
		return
	if not game_map.is_resource_target_visible_to_player(resource_node, 0) or not game_map.is_resource_target_valid(resource_node, "", 0):
		return
	if queue_gather_for_units(game_map.selection_mgr.selected, resource_node, 0) > 0:
		VFX.gather_indicator(get_tree(), resource_node.global_position)
		HAPTICS.tap()
		hud.show_notification("Gather queued")
	else:
		HAPTICS.refuse()


## Shared by local play and the match authority. Workers already walking a
## route (or holding waypoints) append the gather; the others start it now.
func queue_gather_for_units(units: Array, resource_node: Node2D, owner: int) -> int:
	var accepted: int = 0
	var order: Dictionary = {"kind": "gather", "target_id": resource_node.get_instance_id(), "position": resource_node.global_position}
	for entry: Variant in units:
		if not is_instance_valid(entry) or not entry is Villager or (entry as Villager).player_owner != owner:
			continue
		var worker := entry as Villager
		if worker.current_state == UnitBase.State.MOVING or not worker.queued_orders.is_empty():
			if worker.enqueue_order(order): accepted += 1
		elif worker.command_gather(resource_node):
			accepted += 1
	return accepted


## A held enemy while units walk a route: attack it after their waypoints.
func _on_queue_attack_command(target: Node2D) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or not is_instance_valid(target):
		return
	_clear_armed_unit_commands(false)
	if NetworkSession.is_client():
		if _dispatch_network_selection("queue_attack", NetworkSession.target_payload(target)):
			VFX.attack_move_indicator(get_tree(), target.global_position)
			HAPTICS.tap()
		return
	if target.player_owner == 0 or not game_map.is_entity_visible_to_player(target, 0):
		return
	if queue_attack_for_units(game_map.selection_mgr.selected, target, 0) > 0:
		VFX.attack_move_indicator(get_tree(), target.global_position)
		HAPTICS.tap()
		hud.show_notification("Attack queued")
	else:
		HAPTICS.refuse()
	_refresh_unit_command_hud()


## Shared by local play and the match authority. Units already walking a route
## (or holding waypoints) append the attack; the others attack it now.
func queue_attack_for_units(units: Array, target: Node2D, owner: int) -> int:
	if not (target is UnitBase or target is BuildingBase) or target.player_owner == owner:
		return 0
	var accepted: int = 0
	var order: Dictionary = {"kind": "attack", "target_id": target.get_instance_id(), "position": target.global_position}
	for entry: Variant in units:
		if not is_instance_valid(entry) or not entry is UnitBase or (entry as UnitBase).player_owner != owner or (entry as UnitBase).damage <= 0.0:
			continue
		var unit := entry as UnitBase
		if unit.current_state == UnitBase.State.MOVING or not unit.queued_orders.is_empty():
			if unit.enqueue_order(order): accepted += 1
		elif target is UnitBase:
			unit.command_attack(target as UnitBase)
			if unit.current_state == UnitBase.State.ATTACKING: accepted += 1
		else:
			unit.command_attack_building(target as BuildingBase)
			if unit.current_state == UnitBase.State.ATTACKING: accepted += 1
	return accepted


## Selected troops tapped onto their producer (or workers onto a Town Center):
## the same paid, pop-capped path as the recruit tile, online included.
func _on_train_from_selection(building: Node2D, unit_type: int) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_on_train_unit_requested(building, unit_type)
	if _last_train_request_result in ["queued", "requested", "fast_track_completed"]:
		HAPTICS.tap()
		hud.show_notification("+1 %s" % UnitData.get_unit_name(unit_type, 0), KingdomTheme.TEAL, 1.2)
	else:
		HAPTICS.refuse()


## Two-finger tap in the world: the gesture that always clears the selection.
func _on_two_finger_tap_clear() -> void:
	if _placement_active or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_deselect_from_hud()


func _queue_movement_orders(units: Array[UnitBase], target_tile: Vector2i, owner: int) -> int:
	var accepted: int = 0
	var orders: Array[Dictionary] = GROUP_ORDER_PLANNER.plan(game_map, units, target_tile, _player_units[owner], owner)
	for order: Dictionary in orders:
		if order.unit.enqueue_order({"kind": "move", "position": order.destination}):
			accepted += 1
	return accepted


func _on_move_command(target_tile: Vector2i) -> int:
	target_tile = game_map.clamp_tile_to_map(target_tile)  # L1: a tap past the edge goes to the rim.
	if WildlifeDirector.try_herd_selection(self, target_tile):  # Workstream A: herd selected sheep.
		return 0
	var selected: Array = game_map.selection_mgr.selected
	var issue_patrol: bool = _patrol_command_armed
	var issue_attack_move: bool = _attack_move_command_armed
	# H: a plain touch ground tap sends soldiers as an attack-move (villagers
	# still walk); tapping the same spot again is a plain move to fall back.
	var ground_order: String = str(game_map.selection_mgr.get("ground_tap_order"))
	var soldiers_attack_move: bool = ground_order == "attack" and not _move_command_armed and not issue_attack_move and not issue_patrol
	if ground_order == "retreat" and _guided_opening_active == false:
		hud.show_notification("Fall back", Color(0.62, 0.86, 0.6), 1.2)
	_clear_armed_unit_commands(false)

	# Check if a production building is selected — set rally point
	if selected.size() == 1 and selected[0] is BuildingBase:
		var b: BuildingBase = selected[0] as BuildingBase
		if b.player_owner == 0 and b.trainable_units.size() > 0:
			_set_production_rally(b, target_tile)
			return 0

	return _dispatch_unit_movement(selected, target_tile, issue_patrol, issue_attack_move, soldiers_attack_move)


## A type drag is an explicit Move, independent of Smart tap and retreat history.
func _on_type_move_command(target_tile: Vector2i, units: Array[UnitBase]) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or _placement_active or _current_unit_command_mode() != "smart" or units.is_empty():
		return
	_dispatch_unit_movement(units, game_map.clamp_tile_to_map(target_tile), false, false, false)


func _dispatch_unit_movement(selected: Array, target_tile: Vector2i, issue_patrol: bool, issue_attack_move: bool, soldiers_attack_move: bool) -> int:
	var issue_force_move: bool = not issue_attack_move and not issue_patrol
	if NetworkSession.is_client():
		var world: Vector2 = game_map.tile_to_world(target_tile)
		if soldiers_attack_move:
			# One order per packet: an all-soldier selection attack-moves.
			var only_soldiers: bool = true
			for node: Variant in selected:
				if is_instance_valid(node) and node is Villager:
					only_soldiers = false
			issue_attack_move = only_soldiers
		var operation: String = "patrol" if issue_patrol else ("attack_move" if issue_attack_move else "move")
		var sent := _dispatch_network_units(operation, {"position": [world.x, world.y]}, selected)
		if sent:
			if issue_attack_move:
				VFX.attack_move_indicator(get_tree(), world)
			else:
				VFX.move_indicator(get_tree(), world)
		_refresh_unit_command_hud()
		return selected.size() if sent else 0

	# Collect moveable units
	var moveable: Array[UnitBase] = []
	var has_military: bool = false
	for node in selected:
		if is_instance_valid(node) and node is UnitBase and node.player_owner == 0 and not node.is_queued_for_deletion() and node.current_state != UnitBase.State.DEAD:
			var unit: UnitBase = node as UnitBase
			moveable.append(unit)
			if unit.unit_type != UnitData.UnitType.VILLAGER:
				has_military = true
	if moveable.is_empty():
		return 0
	if issue_patrol and not has_military:
		issue_patrol = false
	if has_military and _guided_opening_active and _guided_stage == GuidedOpeningStage.MOVE_MILITARY:
		_opening_military_move_complete = true
		call_deferred("_refresh_guided_opening_stage")

	var worker_before: Array[Dictionary] = []
	if issue_force_move: worker_before = _worker_order_undo.capture(0, moveable)
	var orders: Array[Dictionary] = GROUP_ORDER_PLANNER.plan(game_map, moveable, target_tile, _player_units[0])
	for order: Dictionary in orders:
		var unit: UnitBase = order["unit"]
		var world_pos: Vector2 = order["destination"]
		var world_path: PackedVector2Array = order["path"]
		if issue_force_move:
			_match_learning.observe_retreat_order(unit, world_pos, GameManager.game_time, _get_visible_learning_enemies())
		# A ground tap travels without acquiring enemies. Holding ground or the
		# Attack button explicitly requests engagement along the route.
		var is_military: bool = unit.unit_type != UnitData.UnitType.VILLAGER
		if soldiers_attack_move and is_military and unit.damage > 0.0:
			if world_path.size() > 1:
				unit.command_attack_move_path(world_path)
			else:
				unit.command_attack_move(world_pos)
			continue
		if world_path.size() > 1:
			if issue_patrol and is_military:
				unit.command_patrol(world_pos)
			elif issue_force_move:
				unit.command_move_path(world_path)
			elif issue_attack_move:
				unit.command_attack_move_path(world_path)
			else:
				unit.command_move_path(world_path)
		else:
			if issue_patrol and is_military:
				unit.command_patrol(world_pos)
			elif issue_force_move:
				unit.command_move(world_pos)
			elif issue_attack_move:
				unit.command_attack_move(world_pos)
			else:
				unit.command_move(world_pos)

	var ordered_units: Array = orders.map(func(order: Dictionary) -> UnitBase: return order.unit)
	_worker_order_undo.remember(0, worker_before, ordered_units)
	_refresh_worker_undo_hud()
	if soldiers_attack_move and has_military:
		var soldier_orders: Array[Dictionary] = []
		for order: Dictionary in orders:
			if (order.unit as UnitBase).unit_type != UnitData.UnitType.VILLAGER:
				soldier_orders.append(order)
		ATTACK_MARCH.attach_compact_orders(soldier_orders)
		issue_force_move = false
		issue_attack_move = true
	elif issue_attack_move and not issue_patrol:
		ATTACK_MARCH.attach_compact_orders(orders)
	# An accepted blind order may still need navigation recovery. Its path
	# must not decide whether the player's input gets acknowledged.
	if not orders.is_empty():
		var attack := not issue_force_move and not issue_patrol and issue_attack_move
		if attack:
			VFX.attack_move_indicator(get_tree(), game_map.tile_to_world(target_tile))
		else:
			VFX.move_indicator(get_tree(), game_map.tile_to_world(target_tile))
		if issue_patrol:
			hud.show_notification("Patrol route set", Color(0.95, 0.8, 0.4))
		AudioManager.play_ui("command_attack" if attack else "command_move")
	_refresh_unit_command_hud()
	return orders.size()


func _on_attack_command(target: Node2D) -> void:
	if _route_armed_unit_command_to_target(target):
		return
	_clear_armed_unit_commands(false)
	var selected: Array = game_map.selection_mgr.selected
	var own_units: int = 0
	var armed_units: int = 0
	for node in selected:
		if node is UnitBase and node.player_owner == 0:
			own_units += 1
			if node.damage > 0.0:
				armed_units += 1
	if own_units > 0 and armed_units == 0:
		hud.show_notification("Scouts are unarmed · send them exploring", KingdomTheme.RUST)
		_refresh_unit_command_hud()
		return
	if NetworkSession.is_client():
		if _dispatch_network_selection("attack", NetworkSession.target_payload(target)):
			VFX.attack_move_indicator(get_tree(), target.global_position)
		return
	var accepted: bool = false
	_worker_order_undo.supersede(0, selected)
	_refresh_worker_undo_hud()
	for node in selected:
		if node is UnitBase and node.player_owner == 0:
			if target is UnitBase:
				node.command_attack(target as UnitBase)
				accepted = accepted or (node.current_state == UnitBase.State.ATTACKING and node.attack_target == target and node.damage > 0.0 and target.hp > 0.0)
			elif target is BuildingBase:
				node.command_attack_building(target as BuildingBase)
				accepted = accepted or (node.current_state == UnitBase.State.ATTACKING and node.attack_building_target == target and node.damage > 0.0 and target.hp > 0)
	if accepted:
		AudioManager.play_ui("command_attack")
	_refresh_unit_command_hud()

func _on_gather_command(resource_node: Node2D) -> void:
	if _route_armed_unit_command_to_target(resource_node):
		return
	_clear_armed_unit_commands(false)
	if not FarmPlots.prepare_player_gather(self, resource_node):  # Round 2 E: the order reseeds a fallow Farm.
		return
	if NetworkSession.is_client():
		if WildlifeDirector.send_network_gather(self, resource_node):  # Workstream A: `hunt` ext command.
			return
		var selection: Array = game_map.selection_mgr.selected
		if selection.size() == 1 and selection[0] is BuildingBase:
			var payload: Dictionary = NetworkSession.target_payload(selection[0])
			payload["position"] = [resource_node.global_position.x, resource_node.global_position.y]
			if NetworkSession.send_command("rally", payload):
				VFX.rally_indicator(get_tree(), resource_node.global_position)
			return
		if _dispatch_network_selection("gather", NetworkSession.target_payload(resource_node)):
			VFX.gather_indicator(get_tree(), resource_node.global_position)
		return
	if not game_map.is_resource_target_visible_to_player(resource_node, 0):
		return
	if not game_map.is_resource_target_valid(resource_node, "", 0):
		return
	var selected: Array = game_map.selection_mgr.selected
	if selected.size() == 1 and selected[0] is BuildingBase:
		var producer: BuildingBase = selected[0] as BuildingBase
		if producer.player_owner == 0 and UnitData.UnitType.VILLAGER in producer.trainable_units:
			producer.set_resource_rally(resource_node)
			VFX.rally_indicator(get_tree(), resource_node.global_position)
			hud.show_notification("Villager rally: gather %s" % resource_node.get_resource_type(), Color(0.58, 0.82, 1.0))
			_on_selection_changed(game_map.selection_mgr.selected)
		return
	var worker_before: Array[Dictionary] = _worker_order_undo.capture(0, selected)
	var assigned_workers: Array = []
	var assigned_any: bool = false
	var occupied_farm_rejections: int = 0
	for node in selected:
		if node is UnitBase and node.player_owner == 0 and node.has_method("command_gather"):
			var accepted: bool = bool(node.call("command_gather", resource_node))
			assigned_any = accepted or assigned_any
			if accepted: assigned_workers.append(node)
			if not accepted and resource_node is BuildingBase and resource_node.provides_food and not resource_node.is_available_to_worker(node):
				occupied_farm_rejections += 1
	_worker_order_undo.remember(0, worker_before, assigned_workers)
	_refresh_worker_undo_hud()
	if assigned_any:
		VFX.gather_indicator(get_tree(), resource_node.global_position)
	if occupied_farm_rejections > 0:
		hud.show_notification("One worker per Farm. Other workers keep their orders." if assigned_any else "Farm occupied. Choose an empty Farm or another food source.", KingdomTheme.RUST)
	if assigned_any:
		_on_player_gather_accepted(resource_node.get_resource_type())
	_refresh_unit_command_hud()


func _on_player_gather_accepted(resource_type: String) -> void:
	# Only confirmed player orders reach this hook. Automatic starting/newborn
	# assignments and unacknowledged online requests do not complete a lesson.
	if resource_type == "food":
		_opening_gather_complete = true
	_refresh_guided_opening_stage()


func _on_trade_command(post: Node2D) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if NetworkSession.is_client():
		_send_network_selection("trade", NetworkSession.target_payload(post))
		return
	var accepted: bool = false
	for unit: Node2D in game_map.selection_mgr.selected:
		if unit is Trader and unit.player_owner == 0:
			accepted = unit.command_trade(post) or accepted
	hud.show_notification("Trade route started." if accepted else "Trade Post too close or blocked")


func _on_build_command(building: Node2D) -> void:
	if _route_armed_unit_command_to_target(building):
		return
	_clear_armed_unit_commands(false)
	if NetworkSession.is_client():
		_send_network_selection("build", NetworkSession.target_payload(building))
		return
	var selected: Array = game_map.selection_mgr.selected
	var worker_before: Array[Dictionary] = _worker_order_undo.capture(0, selected)
	var assigned_workers: Array = []
	for node in selected:
		if node is Villager and node.player_owner == 0:
			node.command_build(building)
			if node.has_active_build_order() and node.build_target == building: assigned_workers.append(node)
	_worker_order_undo.remember(0, worker_before, assigned_workers)
	_refresh_worker_undo_hud()
	_refresh_unit_command_hud()


func _route_armed_unit_command_to_target(target: Node2D) -> bool:
	if not (_move_command_armed or _attack_move_command_armed or _patrol_command_armed):
		return false
	if target == null or not is_instance_valid(target):
		_clear_armed_unit_commands()
		return true
	_on_move_command(game_map.world_to_tile(target.global_position))
	return true


func _on_train_unit_requested(building: Node2D, unit_type: int) -> void:
	if NetworkSession.is_client():
		var sent: bool = NetworkSession.send_command("train", {"target": NetworkSession.entity_id(building), "type": unit_type})
		_last_train_request_unit_type = unit_type
		_last_train_request_result = "requested" if sent else "connection_unavailable"
		_last_train_feedback = "Training requested: " + UnitData.get_unit_name(unit_type, 0) if sent else "Connection unavailable. Try again."
		return
	_last_train_request_unit_type = unit_type
	_last_train_feedback = ""
	if not is_instance_valid(building) or not (building is BuildingBase):
		_last_train_request_result = "invalid_building"
		_last_train_feedback = "Select a production building before training a unit."
		hud.show_notification(_last_train_feedback, Color(1.0, 0.4, 0.3))
		_refresh_first_session_diagnostics()
		return
	var b: BuildingBase = building as BuildingBase
	if b.player_owner != 0:
		_last_train_request_result = "not_owned"
		_last_train_feedback = "Enemy buildings can only be inspected."
		hud.show_notification(_last_train_feedback, Color(1.0, 0.55, 0.35))
		_refresh_first_session_diagnostics()
		return
	if not b.can_train():
		if b.state != BuildingBase.State.ACTIVE:
			_last_train_request_result = "building_inactive"
			_last_train_feedback = "%s must finish construction before it can train units." % b.building_name
		else:
			_last_train_request_result = "unit_unavailable"
			_last_train_feedback = "%s cannot train %s. Select a compatible production building." % [b.building_name, UnitData.get_unit_name(unit_type, 0)]
		hud.show_notification(_last_train_feedback, Color(1.0, 0.4, 0.3))
		_refresh_first_session_diagnostics()
		return
	if unit_type not in b.trainable_units:
		_last_train_request_result = "unit_unavailable"
		_last_train_feedback = "%s cannot train %s. Select a compatible production building." % [b.building_name, UnitData.get_unit_name(unit_type, 0)]
		hud.show_notification(_last_train_feedback, Color(1.0, 0.4, 0.3))
		_refresh_first_session_diagnostics()
		return
	# Check population room
	var pop_cost: int = UnitData.UNITS.get(unit_type, {}).get("pop_cost", 1)
	var player_data: Dictionary = GameManager.players.get(0, {})
	var pop: int = GameManager.get_committed_population(0)
	var cap: int = player_data.get("population_cap", 5)
	if pop + pop_cost > cap:
		_last_train_request_result = "population_blocked"
		if cap >= GameManager.get_player_population_limit(0):
			_last_train_feedback = "Not enough population space (%d/%d). %s needs %d population." % [pop, cap, UnitData.get_unit_name(unit_type, 0), pop_cost]
		else:
			if _house_under_construction(0):
				_last_train_feedback = "Population full (%d/%d). Your House is going up; train when it is done." % [pop, cap]
			else:
				_last_train_feedback = "Population full (%d/%d). Build a House before training %s." % [pop, cap, UnitData.get_unit_name(unit_type, 0)]
				# H: the blocked tap offers the House itself (placed beside the others).
				var economy: TouchEconomy = TouchEconomy.of(self)
				if economy != null and ResourceManager.can_afford(0, BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, 0)):
					# Same words as TouchEconomy's own warning, so the lane shows one pill.
					hud.show_notification("Housed · tap: House", KingdomTheme.AMBER, 9.0, economy.request_auto_house, 2)
					_refresh_first_session_diagnostics()
					return
		hud.show_notification(_last_train_feedback, Color(1.0, 0.6, 0.2))
		_refresh_first_session_diagnostics()
		return
	var pq: Node = b.get_production_queue()
	if pq:
		if pq is ProductionQueue and (pq as ProductionQueue).get_queue_size() >= ProductionQueue.MAX_QUEUE_SIZE:
			_last_train_request_result = "queue_full"
			_last_train_feedback = "%s queue full (%d/%d). Wait or cancel a queued unit." % [b.building_name, (pq as ProductionQueue).get_queue_size(), ProductionQueue.MAX_QUEUE_SIZE]
			hud.show_notification(_last_train_feedback, Color(1.0, 0.6, 0.2))
			_refresh_first_session_diagnostics()
			return
		var cost: Dictionary = UnitData.get_unit_cost(unit_type, 0)
		var missing: Dictionary = ResourceManager.get_missing_resources(0, cost)
		if not missing.is_empty():
			_last_train_request_result = "resources_missing"
			_last_train_feedback = "Need %s to train %s." % [_format_missing_resources(missing), UnitData.get_unit_name(unit_type, 0)]
			hud.show_notification(_last_train_feedback, Color(1.0, 0.4, 0.3))
			_refresh_first_session_diagnostics()
			return
		var success: bool = pq.enqueue_unit(unit_type)
		if not success:
			_last_train_request_result = "queue_rejected"
			_last_train_feedback = "%s cannot train %s right now. Check its construction and available units." % [b.building_name, UnitData.get_unit_name(unit_type, 0)]
			hud.show_notification(_last_train_feedback, Color(1.0, 0.4, 0.3))
		else:
			_last_train_request_result = "queued"
			var guided_scout_fast_track: bool = (
				b.player_owner == 0
				and unit_type == UnitData.UnitType.SCOUT
				and _guided_opening_active
				and _guided_stage == GuidedOpeningStage.TRAIN_SCOUT
			)
			# The tile's queue badge confirms the tap; no toast for it.
			if unit_type == UnitData.UnitType.SCOUT:
				_opening_scout_queued = true
			_refresh_guided_opening_stage()
			# Guided fast-track is a best-effort onboarding convenience. A unit was
			# still queued successfully when another item is already at the head, so
			# retain the truthful `queued` result unless this Scout completes now.
			if guided_scout_fast_track and pq is ProductionQueue:
				var scout_queue: ProductionQueue = pq as ProductionQueue
				if (
					scout_queue.is_training
					and not scout_queue.queue.is_empty()
					and int(scout_queue.queue[0]) == unit_type
				):
					scout_queue._complete_current_unit()
					_last_train_request_result = "fast_track_completed"
		# Refresh selection display to show updated queue
		_on_selection_changed(game_map.selection_mgr.selected)
		_update_progression_hint()
		_refresh_first_session_diagnostics()
	else:
		_last_train_request_result = "missing_queue"
		_last_train_feedback = "%s has no production queue. Select another production building." % b.building_name
		hud.show_notification(_last_train_feedback, Color(1.0, 0.4, 0.3))
		_refresh_first_session_diagnostics()


func _format_missing_resources(missing: Dictionary) -> String:
	var parts: Array[String] = []
	for resource_type in ResourceManager.RESOURCE_NAMES:
		var amount: int = int(missing.get(resource_type, 0))
		if amount > 0:
			parts.append("%d more %s" % [amount, resource_type])
	return " and ".join(parts)


func _on_minimap_clicked(world_pos: Vector2) -> void:
	game_map.note_camera_interaction()
	var target_tile: Vector2i = game_map.world_to_tile(world_pos)
	var snapped_world: Vector2 = game_map.tile_to_world(target_tile)
	var was_smoothing_enabled: bool = game_map.camera.position_smoothing_enabled
	if was_smoothing_enabled:
		game_map.camera.position_smoothing_enabled = false
	game_map.camera.position = snapped_world
	game_map._clamp_camera()
	game_map.camera.reset_smoothing()
	if was_smoothing_enabled:
		game_map.camera.position_smoothing_enabled = true


func _get_initial_camera_focus(player_spawn: Vector2, safe_area: Rect2 = Rect2()) -> Vector2:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	if game_map._is_mobile_camera_profile(viewport_size):
		if not safe_area.has_area():
			safe_area = hud._get_safe_area_rect(viewport_size)
		var field_top: float = maxf(safe_area.position.y + 16.0, hud.top_bar.get_global_rect().end.y + 8.0)
		var field := Rect2(Vector2(safe_area.position.x + 16.0, field_top), Vector2(safe_area.size.x - 32.0, safe_area.end.y - 88.0 - field_top))
		var subjects := Rect2(player_spawn - Vector2(14.0, 14.0), Vector2(28.0, 28.0))
		var landmarks: Array[Node2D] = []
		if is_instance_valid(_player_town_center):
			subjects = subjects.merge(_get_camera_subject_bounds(_player_town_center))
			landmarks.append(_player_town_center)
		var food: Node2D = game_map.get_nearest_resource_node("food", player_spawn, 0)
		# After berries deplete, a remote owned Farm can be the only known food.
		# Home should still locate the base rather than span the explored map.
		if food != null and player_spawn.distance_to(food.global_position) <= 512.0:
			subjects = subjects.merge(_get_camera_subject_bounds(food))
			landmarks.append(food)
		var nearest_worker: Villager = null
		var local_workers: Array[Node2D] = []
		var nearest_distance: float = 256.0
		for candidate: Node in _player_units[0]:
			if not is_instance_valid(candidate) or not candidate is Villager or candidate.current_state == UnitBase.State.DEAD:
				continue
			var distance: float = player_spawn.distance_to(candidate.global_position)
			if distance <= 256.0 and local_workers.size() < 4:
				local_workers.append(candidate as Node2D)
			if distance < nearest_distance:
				nearest_distance = distance
				nearest_worker = candidate as Villager
		var base_subjects: Rect2 = subjects
		var base_landmarks: Array[Node2D] = landmarks.duplicate()
		if nearest_worker != null:
			subjects = subjects.merge(_get_camera_subject_bounds(nearest_worker))
			landmarks.append(nearest_worker)
		var obstacles: Array[Rect2] = []
		for obstacle: Rect2 in hud.get_world_occlusion_rects():
			obstacles.append(obstacle.grow(6.0))
		var guidance_panel: Control = hud.get("_progression_hint_panel") as Control
		# The first instruction is populated after initial framing. Reserve its
		# actual card without pretending the integrated objective moves below it.
		if _guided_opening_active and guidance_panel != null and not guidance_panel.is_visible_in_tree() and guidance_panel.size.x > 0.0:
			obstacles.append(guidance_panel.get_global_rect().grow(6.0))
		if not bool(game_map.get("_user_zoom_override")):
			# A seed can put berries far above the landmark. Fit the opening only
			# until the player deliberately chooses a zoom; keep the configured
			# close default whenever these essential subjects already fit.
			var fitting_zoom: float = minf(field.size.x / maxf(1.0, subjects.size.x), field.size.y / maxf(1.0, subjects.size.y))
			game_map.fit_opening_zoom(fitting_zoom)
		# A center-top objective can obscure the roof or berries even when both
		# fit the field. First pan into available space at the same zoom.
		# Fit farther out only if no such pan can keep all the opening context.
		for attempt: int in 25:
			var zoom: Vector2 = game_map.camera.zoom
			var focus: Vector2 = game_map.get_clamped_camera_focus(subjects.get_center() + (viewport_size * 0.5 - field.get_center()) / zoom)
			var pan: Vector2 = _get_opening_camera_pan(subjects, landmarks, field, obstacles, focus, viewport_size, zoom)
			if pan.is_finite():
				return focus - pan / zoom
			# Four local workers can stand on different sides of the landmark.
			# Keep one accessible at this zoom before considering a wider view.
			for worker: Node2D in local_workers:
				if worker == nearest_worker:
					continue
				var alternative_subjects: Rect2 = base_subjects.merge(_get_camera_subject_bounds(worker))
				var alternative_landmarks: Array[Node2D] = base_landmarks.duplicate()
				alternative_landmarks.append(worker)
				var alternative_focus: Vector2 = game_map.get_clamped_camera_focus(alternative_subjects.get_center() + (viewport_size * 0.5 - field.get_center()) / zoom)
				var alternative_pan: Vector2 = _get_opening_camera_pan(alternative_subjects, alternative_landmarks, field, obstacles, alternative_focus, viewport_size, zoom)
				if alternative_pan.is_finite():
					return alternative_focus - alternative_pan / zoom
			if bool(game_map.get("_user_zoom_override")):
				return _get_town_center_camera_focus(player_spawn, field, obstacles, viewport_size)
			game_map.fit_opening_zoom(zoom.x * 0.97)
			if is_equal_approx(game_map.camera.zoom.x, zoom.x):
				return _get_town_center_camera_focus(player_spawn, field, obstacles, viewport_size)
		return _get_town_center_camera_focus(player_spawn, field, obstacles, viewport_size)

	var samples: Array[Vector2] = [player_spawn]
	for resource_type in ["food", "wood", "gold"]:
		var node: Node2D = game_map.get_nearest_resource_node(resource_type, player_spawn, 0)
		if node != null:
			samples.append(node.global_position)
	var weighted_center := Vector2.ZERO
	for sample in samples:
		weighted_center += sample
	weighted_center /= float(maxi(1, samples.size()))
	return player_spawn.lerp(weighted_center, 0.28)


func _get_town_center_camera_focus(player_spawn: Vector2, field: Rect2, obstacles: Array[Rect2], viewport_size: Vector2) -> Vector2:
	# At a deliberate close zoom, the complete architecture can be taller than
	# the field. Keep the central facade and its ground accessible at that zoom.
	var body := Rect2(player_spawn - Vector2(14.0, 14.0), Vector2(28.0, 28.0))
	var landmarks: Array[Node2D] = []
	if is_instance_valid(_player_town_center):
		body = _get_camera_subject_bounds(_player_town_center, false, false)
		landmarks.append(_player_town_center)
	var zoom: Vector2 = game_map.camera.zoom
	if is_instance_valid(_player_town_center) and body.size.y * zoom.y > field.size.y:
		var ground: Vector2 = _player_town_center.global_position + BuildingBase.get_footprint_center_offset(_player_town_center.footprint, game_map)
		# This covers the hall entrance, porch and central platform. Roof/flag
		# clipping is expected here; automatic opening still fits the full art.
		body = Rect2(ground + Vector2(-64.0, -56.0), Vector2(128.0, 88.0))
	var focus: Vector2 = game_map.get_clamped_camera_focus(body.get_center() + (viewport_size * 0.5 - field.get_center()) / zoom)
	var pan: Vector2 = _get_opening_camera_pan(body, landmarks, field, obstacles, focus, viewport_size, zoom, false, true)
	return focus - pan / zoom if pan.is_finite() else focus


func _get_opening_camera_pan(subjects: Rect2, landmarks: Array[Node2D], field: Rect2, obstacles: Array[Rect2], focus: Vector2, viewport_size: Vector2, zoom: Vector2, include_flag: bool = true, allow_partial: bool = false) -> Vector2:
	var projection := Transform2D(0.0, zoom, 0.0, viewport_size * 0.5 - focus * zoom)
	var projected: Rect2 = projection * subjects
	var horizontal: Array[float] = [0.0, field.position.x - projected.position.x, field.end.x - projected.end.x]
	var vertical: Array[float] = [0.0, field.position.y - projected.position.y, field.end.y - projected.end.y]
	if allow_partial:
		for obstacle: Rect2 in obstacles:
			horizontal.append(obstacle.position.x - projected.end.x)
			horizontal.append(obstacle.end.x - projected.position.x)
			vertical.append(obstacle.position.y - projected.end.y)
			vertical.append(obstacle.end.y - projected.position.y)
	var art_bounds: Array[Rect2] = []
	for landmark: Node2D in landmarks:
		# Ground selection diamonds may extend behind a small top overlay; the
		# visible building, flag, unit and resource target must stay unobscured.
		var art: Rect2 = projection * _get_camera_subject_bounds(landmark, false, include_flag)
		art_bounds.append(art)
		for obstacle: Rect2 in obstacles:
			horizontal.append(obstacle.position.x - art.end.x)
			horizontal.append(obstacle.end.x - art.position.x)
			vertical.append(obstacle.position.y - art.end.y)
			vertical.append(obstacle.end.y - art.position.y)
	var candidates: Array[Vector2] = []
	for horizontal_pan: float in horizontal:
		for vertical_pan: float in vertical:
			candidates.append(Vector2(horizontal_pan, vertical_pan))
	candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length_squared() < b.length_squared())
	var least_overlap: float = INF
	var best_partial := Vector2(INF, INF)
	for pan: Vector2 in candidates:
		var proposed_focus: Vector2 = focus - pan / zoom
		if game_map.get_clamped_camera_focus(proposed_focus).distance_to(proposed_focus) > 0.1:
			continue
		var shifted := Rect2(projected.position + pan, projected.size)
		if not field.grow(0.1).encloses(shifted):
			continue
		if allow_partial and obstacles.any(func(obstacle: Rect2) -> bool: return shifted.intersects(obstacle)):
			continue
		var clear: bool = true
		var overlap: float = 0.0
		for art: Rect2 in art_bounds:
			var shifted_art := Rect2(art.position + pan, art.size)
			for obstacle: Rect2 in obstacles:
				if shifted_art.intersects(obstacle):
					clear = false
					overlap += shifted_art.intersection(obstacle).get_area()
		if clear:
			return pan
		if allow_partial and overlap < least_overlap:
			least_overlap = overlap
			best_partial = pan
	if allow_partial:
		# A wide Guide card and maximum manual detail can leave no corridor
		# for the complete roof. Keep the facade clear, with least roof overlap.
		return best_partial
	return Vector2(INF, INF)


func _get_camera_subject_bounds(subject: Node2D, include_ground: bool = true, _include_flag: bool = true) -> Rect2:
	if subject is UnitBase and subject.has_method("get_visual_bounds"):
		# Unit bounds include the entire gait excursion as well as the ring.
		return subject.call("get_visual_bounds") as Rect2
	if subject is BuildingBase:
		# Architecture, its footprint outline and overhead feedback share the
		# same presentation bounds as placement. Ownership flags are in the art.
		return (subject as BuildingBase).get_visual_bounds(include_ground)
	var bounds := Rect2(subject.global_position - Vector2(14.0, 14.0), Vector2(28.0, 28.0))
	if subject is ResourceNode:
		# Include the resource's visible badge above the sprite and its ground ring.
		bounds = bounds.merge(Rect2(subject.global_position + Vector2(-20.0, -34.0), Vector2(40.0, 54.0)))
	for child: Node in subject.get_children():
		if not child is Sprite2D:
			continue
		var sprite: Sprite2D = child as Sprite2D
		if sprite.texture == null:
			continue
		var image: Image = sprite.texture.get_image()
		if image == null:
			continue
		var art: Rect2i = image.get_used_rect()
		var local_bounds := Rect2(sprite.get_rect().position + Vector2(art.position), Vector2(art.size))
		bounds = bounds.merge(sprite.get_global_transform() * local_bounds)
	return bounds


func _on_cancel_queue_requested(building: Node2D, index: int) -> void:
	if not is_instance_valid(building) or not (building is BuildingBase):
		return
	var b: BuildingBase = building as BuildingBase
	if b.player_owner != 0:
		return
	var pq := b.get_production_queue() as ProductionQueue
	if pq:
		if NetworkSession.is_client():
			NetworkSession.send_command("cancel", {"target": NetworkSession.entity_id(building), "index": index, "queue_revision": pq.order_revision})
			return
		if index == ProductionQueue.CANCEL_ALL_INDEX:
			pq.cancel_all()
		else:
			pq.cancel_unit(index)
		_on_selection_changed(game_map.selection_mgr.selected)


func _register_match_extensions() -> void:
	## Round 2 seam. Runs before a solo save is restored and before the network
	## adapter exists. Each stream adds ONE line here that hands `self` to its
	## own file, which then calls ext.register_command / register_snapshot /
	## register_save and BuildingBase.register_context_provider.
	ext.install(self)
	ResearchEffects.install(self)
	WildlifeDirector.install(self)  # Workstream A: sheep, deer, boar.
	Garrison.install(self)  # D1: town bell, garrison, repair, healing at home
	UnitAbilities.install(self)
	UnitBattleSense.install(self)
	ShrineBonus.install(self)
	ResearchPips.install(self)  # HUD pass: world progress ring over researching buildings
	FarmPlots.install(self)  # Round 2 E: finite Farms, reseed, auto-reseed
	EmergencyLevy.install(self)
	FoundationRescue.install(self)
	_match_story = MATCH_STORY.install(self)
	if not NetworkSession.server_mode:
		_fight_report = FIGHT_REPORT.install(self)
	TouchEconomy.install(self)  # H: back to work, housing warning, TC idle mark, farm ring
	preload("res://scripts/ai/rival_state.gd").install(self)
	preload("res://scripts/ui/war_horn.gd").install(self)
	preload("res://scripts/ui/white_flag.gd").install(self)


func _on_building_action_requested(building: Node2D, action_id: String) -> void:
	## Every HUD context-row button (BuildingBase.get_context_actions) lands here.
	if NetworkSession.is_client():
		var sent := NetworkSession.send_command("building_action", {"target": NetworkSession.entity_id(building), "action": action_id})
		if FoundationRescue.is_action(action_id):
			hud.show_notification("Builder requested" if sent else "Order not sent · check connection", KingdomTheme.TEAL if sent else KingdomTheme.AMBER)
		elif action_id == EmergencyLevy.ACTION:
			hud.show_notification("Levy requested" if sent else "Levy not sent · check connection", KingdomTheme.TEAL if sent else KingdomTheme.AMBER)
		return
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if not is_instance_valid(building) or not building is BuildingBase or building.player_owner != 0:
		return
	var reason: String = (building as BuildingBase).perform_context_action(0, action_id)
	if not reason.is_empty():
		hud.show_notification(reason, Color(1.0, 0.4, 0.3))
	elif FoundationRescue.is_action(action_id):
		hud.show_notification("Builder sent", KingdomTheme.TEAL)
	elif action_id == EmergencyLevy.ACTION:
		var queue := (building as BuildingBase).get_production_queue() as ProductionQueue
		if queue != null and queue.get_paid_cost(0) == EmergencyLevy.COST:
			hud.show_notification("Levy · %s queued for %d food" % [UnitData.get_unit_name(UnitData.UnitType.INFANTRY, 0), EmergencyLevy.FOOD_COST], KingdomTheme.TEAL)
	_on_selection_changed(game_map.selection_mgr.selected)


func _on_research_requested(building: Node2D, research_id: String) -> void:
	if NetworkSession.is_client():
		NetworkSession.send_command("research", {"target": NetworkSession.entity_id(building), "research": research_id})
		return
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if not is_instance_valid(building) or not building is BuildingBase or building.player_owner != 0:
		return
	var reason: String = (building as BuildingBase).perform_context_action(0, BuildingBase.RESEARCH_ACTION_PREFIX + research_id)
	if not reason.is_empty():
		hud.show_notification(reason, Color(1.0, 0.4, 0.3))
	_on_selection_changed(game_map.selection_mgr.selected)


func _on_research_completed(player_id: int, research_id: String) -> void:
	ResearchEffects.on_research_completed(self, player_id, research_id)
	UnitAbilities.on_research_completed(self, player_id, research_id)
	_on_selection_changed(game_map.selection_mgr.selected)


# =========================================================================
#  HUD + BUILD MENU WIRING
# =========================================================================

func _setup_hud() -> void:
	hud.install_deck()
	hud.set_match_population_limit(GameManager.get_player_population_limit(0))
	# Find the build menu inside the HUD (if nested) or create reference.
	_build_menu = hud.get_node_or_null("BuildMenu")
	if _build_menu == null:
		# Build menu might be a separate scene - instantiate it.
		var build_menu_scene := preload("res://scenes/ui/build_menu.tscn")
		_build_menu = build_menu_scene.instantiate()
		hud.add_child(_build_menu)

	hud.build_menu_toggled.connect(_on_build_menu_toggled)
	hud.quick_build_requested.connect(_on_quick_build_requested)
	if not _worker_order_undo.player_orders_issued.is_connected(_note_player_orders):
		_worker_order_undo.player_orders_issued.connect(_note_player_orders)
	hud.age_up_requested.connect(_on_age_up_requested)
	hud.idle_villager_pressed.connect(_on_idle_villager_pressed)
	hud.train_unit_requested.connect(_on_train_unit_requested)
	hud.minimap_clicked.connect(_on_minimap_clicked)
	hud.sacred_site_pressed.connect(_on_sacred_site_pressed)
	hud.sacred_march_requested.connect(_on_sacred_march_requested)
	# Wait for the selection or gesture that changed the March offer to settle.
	hud.sacred_lesson_changed.connect(_update_progression_hint, CONNECT_DEFERRED)
	hud.cancel_queue_requested.connect(_on_cancel_queue_requested)
	hud.select_all_military_pressed.connect(_select_all_military.bind(true))
	hud.find_army_pressed.connect(_find_army)
	hud.unit_move_requested.connect(_arm_move_command)
	hud.unit_fall_back_requested.connect(_on_unit_fall_back_requested)
	hud.select_half_requested.connect(_on_select_half_requested)
	hud.unit_attack_move_requested.connect(_arm_attack_move_command)
	hud.unit_patrol_requested.connect(_arm_patrol_command)
	hud.unit_stop_requested.connect(_stop_selected_units)
	hud.worker_order_undo_requested.connect(_on_worker_order_undo)
	hud.unit_stance_requested.connect(_toggle_stance)
	hud.deselect_requested.connect(_deselect_from_hud)
	hud.selection_type_requested.connect(_on_selection_type_requested)
	game_map.selection_mgr.touch_area_selection_changed.connect(hud.set_area_selection_armed)
	# Research buttons are context actions too; the HUD's legacy
	# research_requested signal is a mirror for older listeners, not connected.
	hud.building_action_requested.connect(_on_building_action_requested)
	hud.placement_cancel_requested.connect(_on_cancel_placement)
	hud.placement_confirm_requested.connect(_on_confirm_placement)
	hud.placement_find_space_requested.connect(_on_find_placement_space)
	hud.town_center_pressed.connect(_select_town_center)
	hud.center_selection_requested.connect(_center_camera_on_selection)
	game_map.zoom_changed.connect(hud.update_camera_zoom)
	var zoom_state: Dictionary = game_map.get_zoom_state()
	hud.update_camera_zoom(float(zoom_state["zoom"]), float(zoom_state["min"]), float(zoom_state["max"]))
	hud.pause_requested.connect(_on_pause_requested)
	hud.resume_requested.connect(_on_resume_requested)
	hud.quit_to_menu_requested.connect(_on_quit_to_menu_requested)
	hud.surrender_requested.connect(_on_surrender_requested)
	if hud.has_signal("save_and_exit_requested"):
		hud.save_and_exit_requested.connect(_on_quit_to_menu_requested)
	if hud.has_method("set_save_status"):
		SoloSave.status_changed.connect(hud.set_save_status)
		hud.set_save_status(SoloSave.get_status())
	if hud.has_signal("building_rally_requested") and game_map.selection_mgr.has_method("arm_building_rally"):
		hud.building_rally_requested.connect(game_map.selection_mgr.arm_building_rally)
		game_map.selection_mgr.building_rally_armed_changed.connect(hud.set_rally_armed)
	hud.guidance_dismissed.connect(_on_guidance_dismissed)
	hud.match_learning_requested.connect(_toggle_match_learning)
	hud.problem_report_requested.connect(_on_problem_report_requested)
	hud.world_gesture_cancel_requested.connect(func() -> void:
		game_map.selection_mgr.cancel_touch_gesture()
		game_map.cancel_camera_touch_gesture())
	_build_menu.hold_component_created.connect(hud.register_hold_component)
	_build_menu.information_requested.connect(hud.show_card_information)
	for component: Node in _build_menu.get("_hold_components"):
		hud.register_hold_component(component)
	_build_menu.building_selected.connect(_on_building_selected_for_placement)
	_build_menu.cancel_placement.connect(_on_cancel_placement)
	if _build_menu.has_signal("close_requested"):
		_build_menu.close_requested.connect(_on_build_menu_close_requested)

	# Set up building placement ghost.
	_building_placement = BuildingPlacement.new()
	game_map.add_child(_building_placement)
	_building_placement.placement_requested.connect(_on_placement_confirmed)
	_building_placement.placement_cancelled.connect(_on_cancel_placement)
	_building_placement.placement_invalid.connect(_on_placement_invalid)
	_building_placement.preview_changed.connect(_on_placement_preview_changed)
	_building_placement.input_mode_changed.connect(_on_placement_input_mode_changed)
	_building_placement.assisted_preview_changed.connect(hud.set_placement_assisted_preview)
	hud.set_placement_ghost_source(_building_placement)
	hud.placement_repeat_requested.connect(_on_placement_repeat_requested)
	_sync_hud_modal_state()
	var strategy := preload("res://scripts/managers/strategy_controller.gd").new()
	strategy.name = "StrategyController"
	add_child(strategy)
	strategy.worker_allocation_accepted.connect(_on_player_gather_accepted)
	strategy.setup(self, hud, game_map)
	if hud.deck != null:
		deck_orders = DeckOrders.new()
		add_child(deck_orders)
		deck_orders.setup(self, hud.deck)


func _get_visible_learning_enemies() -> Array:
	var visible: Array = []
	for unit in _player_units[1]:
		if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and game_map.is_tile_visible_to_player(game_map.world_to_tile(unit.global_position), 0):
			visible.append(unit)
	return visible


func _refresh_match_learning() -> Dictionary:
	var controls: Dictionary = hud.get_sacred_lesson_controls() if _match_learning.active else {}
	var guidance: Dictionary = _match_learning.observe_state(_player_units[0], _get_visible_learning_enemies(), _player_buildings[0], game_map.sacred_site, GameManager.game_time, controls)
	if not OS.has_feature("production"):
		match_learning_diagnostics = _match_learning.get_summary()
	return guidance


func _start_match_learning() -> void:
	if _game_over_shown or GameManager.current_state == GameManager.GameState.GAME_OVER:
		return
	_guided_opening_active = false
	_guided_stage = GuidedOpeningStage.FREE_PLAY
	hud.set_early_game_ui_state(false)
	hud.set_guided_military_shortcuts_visible(false)
	hud.set_pending_military_shortcut(false)
	_match_learning.start()
	hud.set_match_learning_active(true)
	if GameManager.current_state == GameManager.GameState.PAUSED:
		_on_resume_requested()
	_update_progression_hint()


func _toggle_match_learning() -> void:
	if _match_learning.active:
		_on_guidance_dismissed()
	else:
		_start_match_learning()


func _on_guidance_dismissed() -> void:
	if _match_learning.active:
		_match_learning.stop()
		hud.set_match_learning_active(false)
		_clear_guidance_state()
		_refresh_match_learning()
		return
	if not _guided_opening_active:
		return
	_guided_opening_active = false
	_guidance_dismissed_in_match = true
	GameManager.guided_opening_enabled = false
	GameManager.save_preferences()
	hud.set_early_game_ui_state(false)
	hud.set_guided_military_shortcuts_visible(false)
	hud.set_pending_military_shortcut(false)
	_clear_guidance_state()
	hud.show_notification("Guide off · everything unlocked", Color(0.68, 0.86, 1.0))
	_refresh_first_session_diagnostics()
	_update_progression_hint()

func _on_build_menu_toggled(is_open: bool) -> void:
	if GameManager.current_state == GameManager.GameState.PAUSED:
		if is_open:
			hud.close_build_menu()
		else:
			_build_menu.close_menu()
			_cancel_placement()
		_sync_hud_modal_state()
		_update_progression_hint()
		return
	if is_open:
		# Reopening Build while a ghost is active is an explicit mode switch:
		# cancel the ghost first so the freshly opened menu is fully interactive.
		if _placement_active:
			_cancel_placement()
		_release_non_builder_selection()
		_build_menu.open_menu()
	else:
		_build_menu.close_menu()
		_cancel_placement()
	_sync_hud_modal_state()
	_update_progression_hint()


## Build opened over a building (or other non-worker) selection: drop it, so
## the nearest free worker builds, as the Economy sheet's Build tile does.
func _release_non_builder_selection() -> void:
	var sm: Node = game_map.selection_mgr if is_instance_valid(game_map) else null
	if not is_instance_valid(sm) or (sm.selected as Array).is_empty():
		return
	for entry: Variant in sm.selected:
		if is_instance_valid(entry) and entry is Villager and (entry as Villager).player_owner == 0:
			return
	sm.deselect_all()


func _on_build_menu_close_requested() -> void:
	if hud.is_build_menu_open():
		hud.close_build_menu()
	else:
		_build_menu.close_menu()
		_sync_hud_modal_state()
	_update_progression_hint()


func _on_building_selected_for_placement(building_type: int, anchor: Node2D = null) -> void:
	if is_instance_valid(game_map.selection_mgr) and game_map.selection_mgr.has_method("cancel_building_rally"):
		game_map.selection_mgr.cancel_building_rally()
	_placement_active = true
	_placement_type = building_type
	_last_invalid_placement_reason = ""
	_building_placement.start_placement(building_type, 0)
	# The build grid is modal and covers most of a phone viewport.  Move to a
	# world-placement UI state without taking the normal close path, which would
	# immediately cancel the placement we just started.
	_build_menu.close_for_world_placement()
	hud.dismiss_build_menu_for_placement()
	hud.set_placement_input_mode(_building_placement.uses_touch_input())
	hud.set_placement_mode(true, BuildingData.get_building_name(building_type))
	_sync_hud_modal_state()
	# L2: the ghost opens on a good spot, so the common case is one more tap.
	_snap_placement_to_best_spot(building_type, anchor)
	_refresh_placement_budget()
	_on_placement_preview_changed(_building_placement.can_confirm_preview(), _building_placement.get_preview_hint())
	if _guided_opening_active and _guided_stage == GuidedOpeningStage.BUILD_HOUSE and building_type == BuildingData.BuildingType.HOUSE:
		_show_guided_toast("Tap Build to place it · drag to move")
	_refresh_first_session_diagnostics()
	_update_progression_hint()


func _on_quick_build_requested(building_type: int) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or _placement_active:
		return
	if not ResourceManager.can_afford(0, BuildingData.get_building_cost(building_type, 0)):
		return
	_on_building_selected_for_placement(building_type)


func _on_cancel_placement() -> void:
	_cancel_placement()


func _on_find_placement_space() -> void:
	if not _placement_active or _building_placement == null or hud == null:
		return
	if GameManager.current_state != GameManager.GameState.PLAYING or get_tree().paused:
		return
	if not _building_placement.find_visible_space(hud.get_placement_search_safe_rect(), hud.get_world_occlusion_rects()):
		# H: nothing fits on screen; look beside your own buildings and show it.
		var economy: TouchEconomy = TouchEconomy.of(self)
		var site: Variant = economy.find_site(_placement_type, 0) if economy != null else null
		if site == null:
			# K: a crowded base can defeat the tidy search; walk out from the
			# Town Center before saying there is no room.
			site = _building_placement.find_owned_space()
		var no_space: String = "No open ground for a %s nearby · pan or scout" % BuildingData.get_building_name(_placement_type)
		if site == null:
			hud.show_notification(no_space, Color(1.0, 0.75, 0.3))
			return
		# K: the found spot is shown through the same check Place uses and held
		# as an assisted preview (it used to be a plain pointer preview, so a
		# mouse heading for Place dragged it onto whatever lay underneath).
		if not _building_placement.show_found_space(site as Vector2i):
			hud.show_notification(no_space, Color(1.0, 0.75, 0.3))
			return
		game_map.note_camera_interaction()
		game_map.camera.position = game_map.tile_to_world(site as Vector2i)
		game_map._clamp_camera()
		# L2: centre the whole ghost (and so its Build button) in the free band.
		game_map.camera.force_update_scroll()
		_frame_placement_ghost()


func _on_confirm_placement() -> void:
	if _placement_active and _building_placement != null:
		_building_placement.confirm_preview()


## L2: put a freshly picked ghost where the player most likely wants it:
## beside `anchor` (the "+1" foundation), at the resource or food drop-off the
## camera is looking at for Camps and Farms, else the nearest clear spot in
## view; failing that, beside your own buildings (the camera follows).
func _snap_placement_to_best_spot(building_type: int, anchor: Node2D = null) -> void:
	if not _placement_active or _building_placement == null or hud == null:
		return
	# A next-patch hint already chose the resource. Search from that spot
	# using current vision. Never switch to another visible resource or pan
	# back to town when the remembered patch is still under fog.
	if building_type == BuildingData.BuildingType.RESOURCE_CAMP and is_instance_valid(anchor) and anchor is ResourceNode:
		var reach: float = EconomyHints.CAMP_NEAR_TILES * float(MapData.TILE_WIDTH)
		_building_placement.update_preview_at_world(anchor.global_position)
		if _building_placement.find_visible_space(hud.get_placement_search_safe_rect(), hud.get_world_occlusion_rects()) \
				and anchor.global_position.distance_to(_building_placement.ghost_position) > reach:
			_building_placement.update_preview_at_world(anchor.global_position)
		return
	var economy: TouchEconomy = TouchEconomy.of(self)
	var anchors: Array = []
	if is_instance_valid(anchor):
		anchors.append(anchor)
	else:
		anchors = _placement_resource_anchors(building_type)
	if economy != null and not anchors.is_empty():
		var site: Variant = economy.find_site(building_type, 0, anchors)
		if site != null and _building_placement.show_found_space(site as Vector2i):
			_frame_placement_ghost()
			return
	if _building_placement.find_visible_space(hud.get_placement_search_safe_rect(), hud.get_world_occlusion_rects()):
		return
	_on_find_placement_space()


## Keeps a ghost that was found off to one side fully in view.
func _frame_placement_ghost() -> void:
	var ghost_rect: Rect2 = _building_placement.get_ghost_screen_rect()
	# Below the top bar and above the bottom placement band.
	var safe: Rect2 = hud.get_placement_search_safe_rect().intersection(hud.get_hold_safe_rect())
	if not ghost_rect.has_area() or safe.grow(-6.0).encloses(ghost_rect):
		return
	var offset_screen: Vector2 = ghost_rect.get_center() - safe.get_center()
	if ghost_rect.size.y > safe.size.y - 8.0:
		# Too tall to frame whole (zoomed right in): keep the ground it takes
		# and the Build button under it in view; the roof may be cut.
		offset_screen.y = ghost_rect.end.y - (safe.end.y - 64.0)
	game_map.note_camera_interaction()
	game_map.camera.position += offset_screen / game_map.camera.zoom
	game_map._clamp_camera()


## What a Camp or Farm belongs next to, judged from what the camera shows:
## a Farm rings the food drop-off nearest the view; a Camp goes by the wood
## or gold you are looking at (preferring one no drop-off serves yet). Only
## things on screen count, so picking a building never yanks the camera.
func _placement_resource_anchors(building_type: int) -> Array:
	var anchors: Array = []
	var view: Rect2 = hud.get_placement_search_safe_rect()
	var canvas: Transform2D = _building_placement.get_canvas_transform()
	var view_center: Vector2 = canvas.affine_inverse() * view.get_center()
	var reach: Rect2 = view.grow(view.size.x * 0.15)
	if building_type == BuildingData.BuildingType.FARM:
		var drop_offs: Array = []
		for node: Variant in _player_buildings[0]:
			if is_instance_valid(node) and node is BuildingBase and (node as BuildingBase).state == BuildingBase.State.ACTIVE \
					and BuildingData.is_drop_off_for((node as BuildingBase).building_type, "food") \
					and reach.has_point(canvas * (node as Node2D).global_position):
				drop_offs.append(node)
		drop_offs.sort_custom(func(a: Node2D, b: Node2D) -> bool:
			return a.global_position.distance_squared_to(view_center) < b.global_position.distance_squared_to(view_center))
		anchors = drop_offs.slice(0, 2)
	elif building_type == BuildingData.BuildingType.RESOURCE_CAMP:
		var best: Node2D = null
		var best_score: float = INF
		for resource_type: String in ["wood", "gold"]:
			var node: Node2D = game_map.get_nearest_resource_node(resource_type, view_center, 0)
			if node == null or not reach.has_point(canvas * node.global_position):
				continue
			var score: float = node.global_position.distance_to(view_center)
			# A resource already beside a drop-off needs no new Camp.
			if _nearest_drop_off_distance(node.global_position, resource_type) < 5.0 * float(MapData.TILE_WIDTH):
				score += 4000.0
			if score < best_score:
				best_score = score
				best = node
		if best != null:
			anchors.append(best)
	else:
		# Houses beside Houses, Barracks beside Barracks: a tidy town, as long
		# as one of them is in view.
		for node: Variant in _player_buildings[0]:
			if is_instance_valid(node) and node is BuildingBase and (node as BuildingBase).building_type == building_type \
					and (node as BuildingBase).state != BuildingBase.State.DESTROYED and view.has_point(canvas * (node as Node2D).global_position):
				anchors.append(node)
		anchors.sort_custom(func(a: Node2D, b: Node2D) -> bool:
			return a.global_position.distance_squared_to(view_center) < b.global_position.distance_squared_to(view_center))
		anchors = anchors.slice(0, 3)
	return anchors


func _nearest_drop_off_distance(world: Vector2, resource_type: String) -> float:
	var best: float = INF
	for node: Variant in _player_buildings[0]:
		if is_instance_valid(node) and node is BuildingBase and (node as BuildingBase).state != BuildingBase.State.DESTROYED \
				and BuildingData.is_drop_off_for((node as BuildingBase).building_type, resource_type):
			best = minf(best, (node as Node2D).global_position.distance_to(world))
	return best


## "+1 House" on a just-placed foundation: the next ghost opens beside it.
func _on_placement_repeat_requested(building_type: int, anchor: Node2D) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or _placement_active:
		return
	if not ResourceManager.can_afford(0, BuildingData.get_building_cost(building_type, 0)):
		hud.show_notification("Need %s" % _format_missing_resources(ResourceManager.get_missing_resources(0, BuildingData.get_building_cost(building_type, 0))), Color(1.0, 0.45, 0.35))
		return
	_on_building_selected_for_placement(building_type, anchor)


func _refresh_placement_budget() -> void:
	if not _placement_active or not _building_placement.active:
		return
	var cost := BuildingData.get_building_cost(_placement_type, 0)
	var missing := ResourceManager.get_missing_resources(0, cost)
	_building_placement.set_budget_shortfall("" if missing.is_empty() else "Need " + _format_missing_resources(missing))


func _on_placement_preview_changed(valid: bool, reason: String) -> void:
	if hud != null:
		hud.update_placement_preview(valid, reason)


func _on_placement_input_mode_changed(uses_touch: bool) -> void:
	# Finish routing the current event before exposing a newly visible Place
	# button. A first touch cannot confirm an action invisible at touch-down.
	if hud != null:
		hud.call_deferred("set_placement_input_mode", uses_touch)
	call_deferred("_update_progression_hint")


func _house_placement_instruction() -> String:
	if _building_placement != null and _building_placement.uses_touch_input():
		return "2 / 4 · Drag the House to move it. Tap Build to place it."
	return "2 / 4 · Click clear ground to place your House."


func _cancel_placement() -> void:
	_placement_active = false
	_placement_type = -1
	_last_invalid_placement_reason = ""
	if _building_placement.active:
		_building_placement.cancel_placement()
	if _build_menu:
		_build_menu.set_placement_mode(false)
	hud.set_placement_mode(false)
	_refresh_first_session_diagnostics()
	_update_progression_hint()


func _sync_hud_modal_state() -> void:
	if hud == null:
		return
	if GameManager.current_state == GameManager.GameState.PAUSED:
		hud.set_ui_modal_state(hud.UIModalState.PAUSE_MENU)
	elif hud.is_build_menu_open():
		game_map.cancel_camera_touch_gesture()
		if game_map.selection_mgr != null:
			game_map.selection_mgr.cancel_touch_gesture()
		hud.set_ui_modal_state(hud.UIModalState.BUILD_MENU)
	else:
		hud.set_ui_modal_state(hud.UIModalState.NONE)


func _on_placement_invalid(reason: String) -> void:
	_last_invalid_placement_reason = reason
	_invalid_placement_count += 1
	var message: String = "Cannot place here: %s." % reason
	if _guided_opening_active and _guided_stage == GuidedOpeningStage.BUILD_HOUSE:
		message += " Try open ground near your Town Center, or choose Cancel."
	elif _placement_active:
		message += " Try open ground, or choose Cancel."
	_last_placement_feedback = message
	hud.show_notification(message, Color(1.0, 0.45, 0.35))
	_refresh_first_session_diagnostics()
	_update_progression_hint()


func _on_age_up_requested() -> void:
	# Round 2 B: the age-up is a timed research in a Town Center. A second tap
	# while it runs jumps to that Town Center (cancel there, with full refund).
	var running: Dictionary = GameManager.get_age_up_state(0)
	if not running.is_empty():
		_focus_age_up_town_center(running.get("building") as Node2D)
		return
	if NetworkSession.is_client():
		NetworkSession.send_command("age")
		return
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var age: int = GameManager.get_player_age(0)
	var cost: Dictionary = GameManager.get_age_up_cost(0, age + 1)
	if cost.is_empty():
		return

	if GameManager.try_start_age_up(0):
		hud.show_notification("Advancing to %s… %d s" % [GameManager.get_age_name(age + 1), ceili(TechData.get_research_time(TechData.age_research_id(age + 1)))], Color(1.0, 0.85, 0.2), 3.0)
	else:
		var reason: String = GameManager.get_age_up_failure_reason(0)
		var copy: String = GameManager.describe_age_up_failure(0)
		if reason == "unaffordable":
			var missing: Dictionary = ResourceManager.get_missing_resources(0, cost)
			copy = _age_up_shortfall_copy(missing)
		elif reason == "building_busy":
			copy = "Town Center is researching. Wait or cancel it first."
		elif reason == "needs_building":
			copy += " to advance."
		hud.show_notification(copy, Color(1.0, 0.5, 0.35))
	hud.refresh_age_display()
	_update_progression_hint()


## "Need +150 food to age up.": only the resources actually short are named.
static func _age_up_shortfall_copy(missing: Dictionary) -> String:
	var parts: Array[String] = []
	for resource: String in ["food", "wood", "gold", "stone"]:
		var amount: int = int(missing.get(resource, 0))
		if amount > 0:
			parts.append("+%d %s" % [amount, resource])
	if parts.is_empty():
		return "Not enough resources to age up."
	return "Need %s to age up." % " and ".join(parts)


func _focus_age_up_town_center(town_center: Node2D) -> void:
	if not is_instance_valid(town_center):
		return
	game_map.note_camera_interaction()
	game_map.selection_mgr.select_single(town_center)
	game_map.camera.position = _get_initial_camera_focus(town_center.global_position)
	game_map._clamp_camera()


func _announce_age_reached(player_id: int, new_age: int) -> void:
	## Fired from age_advanced (authority) when a timed age-up completes.
	var age_name: String = GameManager.get_age_name(new_age)
	if player_id != 0:
		hud.show_notification("Enemy reached the %s!" % age_name, Color(1.0, 0.4, 0.2))
		return
	_update_population_display()
	if new_age == GameManager.MAX_AGE:
		var final_age_copy: String = "%s is the final age. Siege breaks bases. Guard Sacred with a fighter to win." if GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD else "%s is the final age. Siege breaks bases. Holding Sacred wins."
		hud.show_hint(final_age_copy % age_name, Color(1.0, 0.85, 0.2), 8.0)
	if new_age >= 2 and not _milestone_first_age_up:
		_milestone_first_age_up = true
		# The age ceremony banner already marks this moment; a milestone toast
		# would only repeat it.
		if hud.get_node_or_null(ResearchEffects.AGE_CEREMONY_SCRIPT.NODE_NAME) == null and not hud.is_guidance_on_screen():
			hud.show_hint("Milestone: First Age Up reached.", Color(1.0, 0.9, 0.45))
	_update_progression_hint()


# =========================================================================
#  BUILDING PLACEMENT (PLAYER)
# =========================================================================

func _on_placement_confirmed(building_type: int, world_pos: Vector2) -> void:
	if NetworkSession.is_client():
		_send_network_selection("place", {"type": building_type, "position": [world_pos.x, world_pos.y]})
		# Dispatch ends the local preview. Only the server can approve the order.
		_building_placement.finish_confirmation(false)
		_cancel_placement()
		return
	var tile_pos: Vector2i = game_map.world_to_tile(world_pos)
	var cost: Dictionary = BuildingData.get_building_cost(building_type, 0)
	# The preview owns the first confirmation check, but fog/occupancy can change
	# before this synchronous gameplay transaction begins. Revalidate against the
	# authoritative map immediately before spending or spawning.
	if not _building_placement.revalidate_confirmation(building_type, world_pos, 0):
		var invalid_reason: String = _building_placement.get_invalid_reason()
		_cancel_placement()
		_on_placement_invalid(invalid_reason)
		return
	if not ResourceManager.try_spend(0, cost):
		var missing: Dictionary = ResourceManager.get_missing_resources(0, cost)
		_last_placement_feedback = "Need %s to place %s." % [_format_missing_resources(missing), BuildingData.get_building_name(building_type)]
		if _placement_active:
			_refresh_placement_budget()
			_building_placement.explain_invalid_preview()
		else:
			hud.show_notification(_last_placement_feedback, Color(1.0, 0.4, 0.3))
		_refresh_first_session_diagnostics()
		return

	var building := _spawn_building(building_type, 0, tile_pos)
	building.start_construction()
	hud.set_last_built_type(building_type)
	_last_placement_feedback = ""
	if building_type == BuildingData.BuildingType.HOUSE:
		_opening_house_complete = true
	_last_invalid_placement_reason = ""
	_refresh_guided_opening_stage()

	var economy: TouchEconomy = TouchEconomy.of(self)
	if _send_villager_to_build(building):
		# L2: the same few seconds of "tap to undo" as the one-tap offers.
		if economy != null:
			economy.offer_placement_undo(building, tile_pos, cost)
		else:
			hud.show_notification("Placed: %s" % BuildingData.get_building_name(building_type), Color(0.48, 0.86, 0.52))
	else:
		var command_action: String = "tap" if _building_placement.uses_touch_input() else "right-click"
		_last_placement_feedback = "Placed %s. Select a free villager, then %s the foundation to build it." % [BuildingData.get_building_name(building_type), command_action]
		hud.show_notification(_last_placement_feedback, Color(1.0, 0.75, 0.3))
	var keep_placing: bool = _building_placement.consume_keep_placing() and not _building_placement.uses_touch_input()
	_building_placement.finish_confirmation()
	_cancel_placement()
	if keep_placing and ResourceManager.can_afford(0, BuildingData.get_building_cost(building_type, 0)):
		# Shift+click (desktop): the same building stays in hand.
		_on_building_selected_for_placement(building_type, building)
	else:
		hud.offer_placement_repeat(building_type, building)
	_update_progression_hint()


func _send_villager_to_build(building: BuildingBase) -> bool:
	# The villagers the player selected before choosing the building are the
	# builders, whatever they were doing. Only with none selected (the farm
	# shortcut, the workers panel) does the nearest free villager go.
	var selected_builders: Array[Villager] = []
	var selection: Array = game_map.selection_mgr.selected.duplicate() if game_map != null and game_map.selection_mgr != null else []
	for node: Variant in selection:
		if not is_instance_valid(node) or not (node is Villager) or (node as Villager).player_owner != 0:
			continue
		var chosen: Villager = node as Villager
		if chosen.is_auto_recovering() or not _can_ai_builder_reach(chosen, building.global_position, building.footprint):
			continue
		chosen.command_build(building)
		if chosen.current_state == UnitBase.State.BUILDING and chosen.build_target == building:
			selected_builders.append(chosen)
	if not selected_builders.is_empty():
		_worker_order_undo.supersede(0, selected_builders)
		_refresh_worker_undo_hud()
		return true
	# Opening workers often all walk to resources at once. Prefer idle labor,
	# then gathering labor, then a walking worker rather than leaving a paid
	# foundation unstaffed. Existing construction orders keep their workers.
	var idle_candidates: Array[Villager] = []
	var gathering_candidates: Array[Villager] = []
	var moving_candidates: Array[Villager] = []
	for unit in _player_units[0]:
		if not is_instance_valid(unit) or not (unit is Villager):
			continue
		var villager: Villager = unit as Villager
		if villager.is_auto_recovering():
			continue
		if is_instance_valid(villager.build_target) and villager._is_build_target_valid(villager.build_target):
			continue
		match villager.current_state:
			UnitBase.State.IDLE:
				idle_candidates.append(villager)
			UnitBase.State.GATHERING:
				gathering_candidates.append(villager)
			UnitBase.State.MOVING:
				moving_candidates.append(villager)
	for candidates: Array[Villager] in [idle_candidates, gathering_candidates, moving_candidates]:
		candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
			return a.global_position.distance_squared_to(building.global_position) < b.global_position.distance_squared_to(building.global_position)
		)
		for candidate: Villager in candidates:
			# The same construction-distance route check used by AI transactions
			# applies after the human foundation becomes an obstacle too.
			if not _can_ai_builder_reach(candidate, building.global_position, building.footprint):
				continue
			candidate.command_build(building)
			if candidate.current_state == UnitBase.State.BUILDING and candidate.build_target == building:
				_worker_order_undo.supersede(0, [candidate])
				_refresh_worker_undo_hud()
				return true
	return false


func _note_player_orders(owner: int, units: Array) -> void:
	if owner != 0 or game_map == null:
		return
	var overlay: Node = game_map.get_node_or_null("CommandPaths")
	if overlay != null and overlay.has_method("note_ordered"):
		overlay.call("note_ordered", units)


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	var canvas_transform: Transform2D = get_viewport().get_canvas_transform()
	return canvas_transform.affine_inverse() * screen_pos


# =========================================================================
#  AI WIRING
# =========================================================================

func _setup_ai(map_gen: MapGenerator) -> void:
	ai_controller.difficulty = _resolve_ai_difficulty()
	GameManager.selected_difficulty = ai_controller.difficulty
	ai_controller.map_generator = map_gen
	ai_controller.pathfinding = game_map.pathfinding
	ai_controller.game_map = game_map
	if not SoloSave.is_restoring():
		ai_controller._plan.choose(GameManager.selected_rival, game_map.map_seed)

	# Connect AI signals.
	ai_controller.ai_wants_to_build.connect(_on_ai_wants_to_build.bind(ai_controller))
	ai_controller.ai_wants_to_train.connect(_on_ai_wants_to_train)
	ai_controller.ai_wants_to_age_up.connect(_on_ai_wants_to_age_up.bind(ai_controller))
	ai_controller.ai_attack_launched.connect(_on_ai_attack_launched)

	# Start AI with its base position.
	var ai_spawn: Vector2i = map_gen.spawn_positions[1]
	var ai_world_pos: Vector2 = game_map.tile_to_world(ai_spawn)
	ai_controller.start_ai(ai_spawn, ai_world_pos)


## Seats driven by an AIController (player id -> controller). A solo match has
## the one opponent; AI-vs-AI telemetry (tools/probe_joy_match.gd) attaches a
## second controller here so both seats pay through exactly the same code.
var _seat_ai: Dictionary = {}


func attach_seat_ai(controller: AIController) -> void:
	_seat_ai[controller.player_id] = controller
	controller.ai_wants_to_build.connect(_on_ai_wants_to_build.bind(controller))
	controller.ai_wants_to_train.connect(_on_ai_wants_to_train)
	controller.ai_wants_to_age_up.connect(_on_ai_wants_to_age_up.bind(controller))
	for unit: Node in _player_units[controller.player_id]:
		if is_instance_valid(unit):
			controller.register_unit(unit)
	for building: Node in _player_buildings[controller.player_id]:
		if is_instance_valid(building):
			controller.register_building(building)


func _ai_for(player_id: int) -> AIController:
	var seat: Variant = _seat_ai.get(player_id)
	if is_instance_valid(seat):
		return seat as AIController
	return ai_controller if player_id == ai_controller.player_id else null


func _on_ai_wants_to_build(building_type: int, tile_pos: Vector2i, is_rebuild: bool, controller: AIController = null) -> void:
	var ai_player: int = controller.player_id if is_instance_valid(controller) else ai_controller.player_id
	var cost: Dictionary = BuildingData.get_building_cost(building_type, ai_player)
	# Revalidate the AI's proposal at the transaction boundary. Bounds and the
	# complete current-vision footprint are checked before walkability, keeping
	# stale or synthetic signals from probing hidden terrain or spending.
	if not _is_ai_build_site_currently_valid(building_type, tile_pos, ai_player):
		_restore_ai_rebuild_request(building_type, is_rebuild, ai_player)
		return
	var build_position: Vector2 = game_map.tile_to_world(tile_pos)
	var footprint: Vector2i = BuildingData.get_building_stats(building_type).get("footprint", Vector2i.ONE)
	# Preflight before spending or spawning. This is repeated after the
	# foundation becomes a pathfinding obstacle so an optimistic route through
	# the future footprint cannot silently consume resources.
	if _find_available_ai_builder(build_position, {}, footprint, ai_player) == null:
		_restore_ai_rebuild_request(building_type, is_rebuild, ai_player)
		return
	if not ResourceManager.try_spend(ai_player, cost):
		_restore_ai_rebuild_request(building_type, is_rebuild, ai_player)
		return
	var building: BuildingBase = _spawn_building(building_type, ai_player, tile_pos)
	if building == null:
		ResourceManager.refund(ai_player, cost)
		_restore_ai_rebuild_request(building_type, is_rebuild, ai_player)
		return
	building.start_construction()

	var builder: Villager = _find_available_ai_builder(building.global_position, {}, building.footprint, ai_player)
	if builder == null:
		_cancel_ai_foundation(building, tile_pos, cost, building_type, is_rebuild, ai_player)
		return
	builder.command_build(building)
	if not _is_ai_builder_working_on(builder, building):
		_cancel_ai_foundation(building, tile_pos, cost, building_type, is_rebuild, ai_player)
		return

	_ai_construction_jobs[building.get_instance_id()] = {
		"building_ref": weakref(building),
		"builder_ref": weakref(builder),
		"tile_pos": tile_pos,
		"cost": cost.duplicate(),
		"building_type": building_type,
		"is_rebuild": is_rebuild,
		"failed_builder_ids": {},
		"failed_recovery_ticks": 0,
		"reassignments": 0,
		"player_id": ai_player,
	}


func _is_ai_build_site_currently_valid(building_type: int, tile_pos: Vector2i, ai_player: int = -1) -> bool:
	if ai_player < 0:
		ai_player = ai_controller.player_id
	if game_map == null or not game_map.has_method("is_tile_visible_to_player"):
		return false
	var stats: Dictionary = BuildingData.get_building_stats(building_type)
	if stats.is_empty():
		return false
	var footprint: Vector2i = stats.get("footprint", Vector2i(2, 2))
	for dy in range(footprint.y):
		for dx in range(footprint.x):
			var check_tile := tile_pos + Vector2i(dx, dy)
			if (
				check_tile.x < 0
				or check_tile.x >= MapData.MAP_WIDTH
				or check_tile.y < 0
				or check_tile.y >= MapData.MAP_HEIGHT
			):
				return false
			if not bool(game_map.call("is_tile_visible_to_player", check_tile, ai_player)):
				return false
	if not game_map.has_method("is_tile_buildable"):
		return false
	for dy in range(footprint.y):
		for dx in range(footprint.x):
			if not bool(game_map.call("is_tile_buildable", tile_pos + Vector2i(dx, dy))):
				return false
	return true


func _find_available_ai_builder(build_position: Vector2, excluded_ids: Dictionary = {}, footprint: Vector2i = Vector2i.ONE, ai_player: int = -1) -> Villager:
	var idle_candidates: Array[Villager] = []
	var gathering_candidates: Array[Villager] = []
	for unit in _player_units[ai_player if ai_player >= 0 else ai_controller.player_id]:
		if not is_instance_valid(unit) or not (unit is Villager):
			continue
		var villager := unit as Villager
		if villager.current_state == UnitBase.State.DEAD:
			continue
		if excluded_ids.has(villager.get_instance_id()) or _is_ai_builder_reserved(villager):
			continue
		if villager.current_state == UnitBase.State.IDLE:
			idle_candidates.append(villager)
		elif villager.current_state == UnitBase.State.GATHERING:
			gathering_candidates.append(villager)

	for candidates: Array[Villager] in [idle_candidates, gathering_candidates]:
		candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
			return a.global_position.distance_squared_to(build_position) < b.global_position.distance_squared_to(build_position)
		)
		var checked: int = 0
		for candidate: Villager in candidates:
			if checked >= AI_CONSTRUCTION_MAX_ROUTE_CANDIDATES:
				break
			checked += 1
			if _can_ai_builder_reach(candidate, build_position, footprint):
				return candidate
	return null


func _can_ai_builder_reach(builder: Villager, build_position: Vector2, footprint: Vector2i = Vector2i.ONE) -> bool:
	if not is_instance_valid(builder) or game_map == null:
		return false
	if game_map.has_method("get_building_work_world_path"):
		if float(game_map.call("get_building_work_distance", builder.global_position, build_position, footprint)) <= AI_CONSTRUCTION_APPROACH_RADIUS:
			return true
		var work_route: PackedVector2Array = game_map.call(
			"get_building_work_world_path", builder.global_position, build_position, footprint, AI_CONSTRUCTION_APPROACH_RADIUS
		)
		return not work_route.is_empty()
	if builder.global_position.distance_to(build_position) <= AI_CONSTRUCTION_APPROACH_RADIUS:
		return true
	if not game_map.has_method("get_navigation_world_path"):
		return false
	var route: PackedVector2Array = game_map.call(
		"get_navigation_world_path",
		builder.global_position,
		build_position,
		AI_CONSTRUCTION_APPROACH_RADIUS
	)
	if route.is_empty():
		return false
	# GameMap may expose a nearby fallback endpoint outside the interaction
	# radius. Such a path is useful for movement, but cannot start construction.
	return route[route.size() - 1].distance_to(build_position) <= AI_CONSTRUCTION_APPROACH_RADIUS + 0.5


func _is_ai_builder_reserved(builder: Villager) -> bool:
	for job_value in _ai_construction_jobs.values():
		var job: Dictionary = job_value
		var builder_ref: WeakRef = job.get("builder_ref")
		if builder_ref != null and builder_ref.get_ref() == builder:
			return true
	return false


func _is_ai_builder_working_on(builder: Villager, building: BuildingBase) -> bool:
	return (
		is_instance_valid(builder)
		and is_instance_valid(building)
		and builder.has_active_build_order()
		and builder.build_target == building
	)


func _restore_ai_rebuild_request(building_type: int, is_rebuild: bool, ai_player: int = -1) -> void:
	var controller: AIController = _ai_for(ai_player) if ai_player >= 0 else ai_controller
	if is_rebuild and is_instance_valid(controller):
		controller.restore_rebuild_request(building_type)


func _cancel_ai_foundation(
	building: BuildingBase,
	tile_pos: Vector2i,
	cost: Dictionary,
	building_type: int,
	is_rebuild: bool,
	ai_player: int = -1
) -> void:
	if ai_player < 0:
		ai_player = ai_controller.player_id
	var controller: AIController = _ai_for(ai_player)
	if is_instance_valid(building):
		_ai_construction_jobs.erase(building.get_instance_id())
		for unit in _player_units[ai_player]:
			if not is_instance_valid(unit) or not (unit is Villager):
				continue
			var builder := unit as Villager
			if builder.build_target != building:
				continue
			builder.build_target = null
			if builder.current_state == UnitBase.State.BUILDING:
				builder.command_stop()
		_player_buildings[ai_player].erase(building)
		if building.provides_food:
			game_map.unregister_harvestable(building)
		game_map.remove_building_obstacle(tile_pos, building.footprint)
		if is_instance_valid(controller):
			controller.unregister_building(building)
		building.queue_free()
	ResourceManager.refund(ai_player, cost)
	_restore_ai_rebuild_request(building_type, is_rebuild, ai_player)


func _process_ai_construction_recovery(delta: float) -> void:
	_ai_construction_recovery_elapsed += delta
	if _ai_construction_recovery_elapsed < AI_CONSTRUCTION_RECOVERY_INTERVAL:
		return
	_ai_construction_recovery_elapsed = 0.0
	for job_key in _ai_construction_jobs.keys():
		var job_id: int = int(job_key)
		if not _ai_construction_jobs.has(job_id):
			continue
		var job: Dictionary = _ai_construction_jobs[job_id]
		var job_player: int = int(job.get("player_id", ai_controller.player_id))
		var building_ref: WeakRef = job.get("building_ref")
		var building: BuildingBase = building_ref.get_ref() as BuildingBase if building_ref != null else null
		if building == null:
			_ai_construction_jobs.erase(job_id)
			ResourceManager.refund(job_player, job.get("cost", {}))
			_restore_ai_rebuild_request(int(job.get("building_type", -1)), bool(job.get("is_rebuild", false)), job_player)
			continue
		if building.state == BuildingBase.State.ACTIVE or building.state == BuildingBase.State.DESTROYED:
			_ai_construction_jobs.erase(job_id)
			continue
		if building.state != BuildingBase.State.CONSTRUCTING:
			_cancel_ai_foundation(
				building,
				job.get("tile_pos", Vector2i.ZERO),
				job.get("cost", {}),
				int(job.get("building_type", -1)),
				bool(job.get("is_rebuild", false)),
				job_player
			)
			continue

		var builder_ref: WeakRef = job.get("builder_ref")
		var builder: Villager = builder_ref.get_ref() as Villager if builder_ref != null else null
		if _is_ai_builder_working_on(builder, building):
			job["failed_recovery_ticks"] = 0
			_ai_construction_jobs[job_id] = job
			continue

		var failed_builder_ids: Dictionary = job.get("failed_builder_ids", {})
		if builder != null and is_instance_valid(builder):
			failed_builder_ids[builder.get_instance_id()] = true
		job["failed_builder_ids"] = failed_builder_ids
		if int(job.get("reassignments", 0)) >= AI_CONSTRUCTION_MAX_REASSIGNMENTS:
			_cancel_ai_foundation(
				building,
				job.get("tile_pos", Vector2i.ZERO),
				job.get("cost", {}),
				int(job.get("building_type", -1)),
				bool(job.get("is_rebuild", false)),
				job_player
			)
			continue

		var replacement: Villager = _find_available_ai_builder(building.global_position, failed_builder_ids, building.footprint, job_player)
		if replacement != null:
			replacement.command_build(building)
			if _is_ai_builder_working_on(replacement, building):
				job["builder_ref"] = weakref(replacement)
				job["failed_recovery_ticks"] = 0
				job["reassignments"] = int(job.get("reassignments", 0)) + 1
				_ai_construction_jobs[job_id] = job
				continue

		job["failed_recovery_ticks"] = int(job.get("failed_recovery_ticks", 0)) + 1
		if int(job["failed_recovery_ticks"]) >= AI_CONSTRUCTION_MAX_FAILED_RECOVERY_TICKS:
			_cancel_ai_foundation(
				building,
				job.get("tile_pos", Vector2i.ZERO),
				job.get("cost", {}),
				int(job.get("building_type", -1)),
				bool(job.get("is_rebuild", false)),
				job_player
			)
		else:
			_ai_construction_jobs[job_id] = job


func _on_ai_wants_to_train(building: Node, unit_type: int) -> void:
	if not is_instance_valid(building):
		return
	var pq: ProductionQueue = building.get_production_queue()
	if pq:
		pq.enqueue_unit(unit_type)


func _on_ai_wants_to_age_up(controller: AIController = null) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var ai_player: int = controller.player_id if is_instance_valid(controller) else ai_controller.player_id
	var age: int = GameManager.get_player_age(ai_player)
	var cost: Dictionary = GameManager.get_age_up_cost(ai_player, age + 1)
	if cost.is_empty():
		return
	# Timed since Round 2 B; `_announce_age_reached` reports the completion.
	GameManager.try_start_age_up(ai_player)


func _on_ai_attack_launched(_units: Array, _target_pos: Vector2) -> void:
	if OS.has_feature("production"):
		return
	balance_ai_attack_count += 1
	if balance_ai_first_attack_time < 0.0:
		balance_ai_first_attack_time = GameManager.game_time


# =========================================================================
#  FOG OF WAR UPDATE
# =========================================================================

var _minimap_timer: float = 0.0
var _selection_refresh_timer: float = 0.0

func _update_timed_hints(delta: float) -> void:
	if _hints_shown >= HINTS.size():
		return
	# Feel pass: a player who turned the guide off has asked for quiet.
	if _guidance_dismissed_in_match or not GameManager.guided_opening_enabled:
		return
	_hint_timer += delta
	while _hints_shown < HINTS.size() and _hint_timer >= HINTS[_hints_shown]["time"]:
		var hint: Dictionary = HINTS[_hints_shown]
		if _is_timed_hint_relevant(hint):
			# Contextual tips wait behind the guided step and any live message.
			hud.show_hint(_timed_hint_text(hint), hint["color"])
		_hints_shown += 1


func _timed_hint_text(hint: Dictionary) -> String:
	if str(hint.get("context", "")) == "sacred" and GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD:
		return "Destroy the enemy Town Center to win. Late on, a fighter held in the Sacred ring can also win."
	return str(hint.get("text", ""))


func _is_timed_hint_relevant(hint: Dictionary) -> bool:
	match str(hint.get("context", "")):
		"scout":
			if _opening_scout_queued or _has_queued_unit(BuildingData.BuildingType.TOWN_CENTER, UnitData.UnitType.SCOUT):
				return false
			for unit: UnitBase in _player_units[0]:
				if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and unit.unit_type == UnitData.UnitType.SCOUT:
					return false
		"sheep":
			# Only while there are sheep left to find.
			if game_map == null or not game_map.has_method("get_wildlife_nodes"):
				return false
			for sheep: Variant in game_map.get_wildlife_nodes("sheep"):
				if is_instance_valid(sheep) and int(sheep.get("owner_id")) < 0:
					return true
			return false
		"research":
			return (GameManager.researched_upgrades.get(0, []) as Array).is_empty()
		"bell":
			return GameManager.get_age_up_town_center(0) != null
	return true


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _last_playtest_sample_msec >= 2000:
		_last_playtest_sample_msec = now_msec
		var playtest: Node = get_node_or_null("/root/PlaytestDiagnostics")
		if playtest != null:
			playtest.call("record_event", "game_sample", {
				"game_seconds": GameManager.game_time,
				"frames_per_second": Engine.get_frames_per_second(),
				"game_speed": Engine.time_scale,
				"ui_scale": GameManager.ui_scale,
				"selection_count": game_map.selection_mgr.selected.size(),
				"secondary_surface": hud.get_secondary_surface_name(),
			})
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	if not NetworkSession.is_client():
		_advance_production_queues(delta)
		_process_ai_construction_recovery(delta)
	if PerfProbe.on: _pp = PerfProbe.add(&"main.production", _pp)
	# F3: sight follows the units' fixed simulation step (they move only when
	# they think), plus at once when either roster changes size.
	_fog_step_left -= delta
	var fog_roster: Vector4i = Vector4i(_player_units[0].size(), _player_buildings[0].size(), _player_units[1].size(), _player_buildings[1].size())
	if _fog_step_left <= 0.0 or fog_roster != _fog_roster:
		_fog_step_left = UnitBase.sim_step
		_fog_roster = fog_roster
		_update_fog_of_war()
		if PerfProbe.on: _pp = PerfProbe.add(&"main.fog_sources", _pp)
		_update_fog_entity_visibility()
		if PerfProbe.on: _pp = PerfProbe.add(&"main.fog_entities", _pp)
	# Main refreshes fog before the child SelectionManager processes. Prune now
	# so the later HUD refresh cannot read a just-hidden enemy or resource.
	game_map.selection_mgr.call("_prune_stale_selection")
	if PerfProbe.on: _pp = PerfProbe.add(&"main.prune_selection", _pp)
	# Tick under-attack cooldown
	if _under_attack_cooldown > 0.0:
		_under_attack_cooldown -= delta
	_update_timed_hints(delta)
	# Update minimap, idle count, and score once per second
	_minimap_timer += delta
	if _minimap_timer >= 1.0:
		_minimap_timer = 0.0
		_update_minimap()
		_refresh_match_learning()
		_update_idle_villager_count()
		hud.update_score(_calculate_score(0), _calculate_score(1))
		_update_progression_hint()
		if not OS.has_feature("production") and not NetworkSession.server_mode:
			_refresh_first_session_diagnostics()
	if PerfProbe.on: _pp = PerfProbe.add(&"main.second_tick", _pp)
	# Keep editor-only balance telemetry fresh for MCP polling without making
	# the production Web build scan AI collections every second.
	if not OS.has_feature("production") and not NetworkSession.server_mode:
		_balance_snapshot_timer += delta
		if _balance_snapshot_timer >= BALANCE_SNAPSHOT_INTERVAL:
			_balance_snapshot_timer = 0.0
			_update_balance_snapshot()
	# Refresh selection display every 0.5s to keep gather progress / queue current
	_selection_refresh_timer += delta
	if _selection_refresh_timer >= 0.5:
		_selection_refresh_timer = 0.0
		_refresh_worker_undo_hud()
		if not game_map.selection_mgr.selected.is_empty():
			_on_selection_changed(game_map.selection_mgr.selected)
	if PerfProbe.on: PerfProbe.add(&"main.selection_refresh", _pp)


func _advance_production_queues(delta: float) -> void:
	_production_active_queue_count = 0
	_production_latest_progress = 0.0
	for player_buildings in _player_buildings:
		for building in player_buildings:
			if not is_instance_valid(building):
				continue
			if building.state != BuildingBase.State.ACTIVE:
				continue
			# Round 2 B: one research slot per building; its unit queue waits.
			# Feel pass: an age advance is the exception, so a Town Center keeps
			# training Villagers while its kingdom moves up an age.
			if building.is_researching():
				var aging: bool = TechData.is_age_research(building.research_id)
				building.advance_research(delta)
				if not aging:
					continue
			var pq: ProductionQueue = building.get_production_queue() as ProductionQueue
			if pq == null:
				pq = building.get_node_or_null("ProductionQueue") as ProductionQueue
				if pq != null:
					building.set_production_queue(pq)
			if pq == null:
				continue
			pq.retry_auto_queue(delta)
			if not pq.is_training or pq.queue.is_empty():
				continue
			_production_active_queue_count += 1
			pq.current_progress += delta
			_production_tick_counter += 1
			_production_latest_progress = pq.current_progress
			var progress_ratio: float = pq.current_progress / pq.current_train_time if pq.current_train_time > 0.0 else 1.0
			pq.unit_training_progress.emit(pq.queue[0], clampf(progress_ratio, 0.0, 1.0))
			if pq.current_progress >= pq.current_train_time:
				pq._complete_current_unit()


var _fog_source_key: Array = []
var _fog_step_left: float = 0.0
var _fog_roster: Vector4i = Vector4i(-1, -1, -1, -1)

func _update_fog_of_war() -> void:
	var fog: FogManager = game_map.fog_of_war
	if fog == null:
		return
	# The source list is a function of unit tiles/radii/deaths (the unit index's
	# vision revision), building sources and the two rosters. When none moved,
	# the list registered last frame is still exact and FogManager's own
	# per-frame refresh keeps answering from it.
	var source_key: Array = [fog.get_instance_id(), game_map.get_own_unit_vision_revision(0), BuildingBase.vision_revision, _player_units[0].size(), _player_buildings[0].size(), fog.get_vision_source_count()]
	if source_key == _fog_source_key:
		return

	fog.clear_vision_sources()

	# Register all player 0 units as vision sources.
	for unit in _player_units[0]:
		if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
			continue
		var tile_pos: Vector2i = game_map.world_to_tile(unit.global_position)
		var vision_tiles: int = int(round(MapData.world_to_range_tiles(unit.vision_radius)))
		var is_scout: bool = unit.unit_type == UnitData.UnitType.SCOUT
		fog.register_vision_source(tile_pos, vision_tiles, is_scout)

	# Also register buildings as vision sources.
	for building in _player_buildings[0]:
		if not is_instance_valid(building) or building.state == BuildingBase.State.DESTROYED:
			continue
		var tile_pos: Vector2i = game_map.world_to_tile(building.global_position)
		var vision_radius: int = BuildingData.get_vision_radius(building.building_type)
		fog.register_vision_source(tile_pos, vision_radius, false)

	# Visibility consumers below must observe the sources from this same frame.
	fog.refresh_visibility_now()
	source_key[5] = fog.get_vision_source_count()
	_fog_source_key = source_key


func _update_fog_entity_visibility() -> void:
	var fog: FogManager = game_map.fog_of_war
	if fog == null:
		return
	game_map.update_resource_visibility_for_player(0)

	# Hide/show enemy units based on fog visibility.
	for unit in _player_units[1]:
		if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
			continue
		var tile_pos: Vector2i = game_map.world_to_tile(unit.global_position)
		unit.visible = fog.is_tile_visible(tile_pos)

	# Hide/show enemy buildings — visible if ANY tile in footprint is visible.
	for building in _player_buildings[1]:
		if not is_instance_valid(building):
			continue
		var origin_tile: Vector2i = game_map.world_to_tile(building.global_position)
		var any_visible := false
		for dy in range(building.footprint.y):
			for dx in range(building.footprint.x):
				if fog.is_tile_visible(origin_tile + Vector2i(dx, dy)):
					any_visible = true
					break
			if any_visible:
				break
		building.visible = any_visible


## Beta 30: the housing warning says so when a House is already being built.
func _house_under_construction(owner: int) -> bool:
	for building: Node in _player_buildings[owner]:
		if is_instance_valid(building) and building is BuildingBase and (building as BuildingBase).building_type == BuildingData.BuildingType.HOUSE and (building as BuildingBase).state == BuildingBase.State.CONSTRUCTING:
			return true
	return false


func _update_minimap() -> void:
	if game_map.map_generator == null:
		return
	# Calculate camera viewport rect in world space
	var cam_pos: Vector2 = game_map.camera.position
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size / game_map.camera.zoom
	var cam_rect := Rect2(cam_pos - viewport_size * 0.5, viewport_size)
	var minimap_grid: Array = game_map.map_generator.grid
	if game_map.has_method("get_minimap_grid_for_player"):
		minimap_grid = game_map.call("get_minimap_grid_for_player", 0) as Array
	hud.update_minimap(minimap_grid, _player_units[0], _player_units[1], _player_buildings[0], _player_buildings[1], cam_rect, game_map.fog_of_war, game_map.shrines)


# =========================================================================
#  HUD HELPERS
# =========================================================================

func _on_resource_changed(player_id: int, _resource_type: String, _new_amount: int) -> void:
	if player_id == 0:
		_refresh_hud_resources(player_id)
		# Paying for this very preview also publishes a bank change.
		if _placement_active and not _building_placement.confirmation_pending:
			_refresh_placement_budget()


func _refresh_hud_resources(player_id: int) -> void:
	var resources: Dictionary = ResourceManager.get_all_resources(player_id)
	# The HUD listens to the same signal; skip the second identical refresh.
	if resources != hud._resource_values:
		hud._update_resource_display(resources)
	if _build_menu:
		_build_menu.update_resources(resources)


func _update_population_display() -> void:
	if not GameManager.players.has(0):
		return
	var pop: int = GameManager.get_committed_population(0)
	var cap: int = GameManager.players[0].get("population_cap", 5)
	hud.update_population(pop, cap)
	if is_instance_valid(_build_menu):
		_build_menu.refresh_housing_capacity()


func _count_player_buildings_of_type(player_id: int, building_type: int) -> int:
	var count: int = 0
	for building in _player_buildings[player_id]:
		if not is_instance_valid(building):
			continue
		if building.state == BuildingBase.State.DESTROYED:
			continue
		if building.building_type == building_type:
			count += 1
	return count


func _has_player_building_of_types(player_id: int, building_types: Array[int]) -> bool:
	for building in _player_buildings[player_id]:
		if not is_instance_valid(building):
			continue
		if building.state == BuildingBase.State.DESTROYED:
			continue
		if building.building_type in building_types:
			return true
	return false


func _update_progression_hint() -> void:
	if hud == null:
		return
	if GameManager.current_state != GameManager.GameState.PLAYING:
		_clear_guidance_state()
		return
	_refresh_guided_opening_stage()

	var has_tc_selected: bool = false
	var has_villager_selected: bool = false
	var has_selected_military: bool = false
	var has_selected_scout: bool = false
	var selected: Array = game_map.selection_mgr.selected
	if selected.size() == 1 and selected[0] is BuildingBase:
		var selected_building: BuildingBase = selected[0] as BuildingBase
		has_tc_selected = selected_building.player_owner == 0 and selected_building.building_type == BuildingData.BuildingType.TOWN_CENTER
	for node in selected:
		if not is_instance_valid(node):
			continue
		if node is Villager and node.player_owner == 0:
			has_villager_selected = true
		elif node is UnitBase and node.player_owner == 0 and node.unit_type != UnitData.UnitType.VILLAGER:
			has_selected_military = true
			if node.unit_type == UnitData.UnitType.SCOUT:
				has_selected_scout = true

	if _guided_opening_active:
		match _guided_stage:
			GuidedOpeningStage.GATHER_FOOD:
				if _build_menu and _build_menu.has_method("set_recommended_building"):
					_build_menu.call("set_recommended_building", -1)
				if has_tc_selected:
					_apply_primary_guidance(
						"1 / 4 · Recruit a Villager. Your workers already tend the sheep.",
						"train_unit",
						UnitData.UnitType.VILLAGER
					)
				elif has_villager_selected:
					_apply_primary_guidance(
						"1 / 4 · Workers gather on their own. Recruit more at the Town Center.",
						"",
						UnitData.UnitType.VILLAGER
					)
				else:
					_apply_primary_guidance(
						"1 / 4 · Tap the Town Center, then Villager.",
						"",
						UnitData.UnitType.VILLAGER
					)
				return
			GuidedOpeningStage.BUILD_HOUSE:
				if _build_menu and _build_menu.has_method("set_recommended_building"):
					_build_menu.call("set_recommended_building", BuildingData.BuildingType.HOUSE)
				if _placement_active and _placement_type == BuildingData.BuildingType.HOUSE and _building_placement != null and bool(_building_placement.get("is_valid_placement")):
					_last_invalid_placement_reason = ""
				if _placement_active and _placement_type == BuildingData.BuildingType.HOUSE:
					if _last_invalid_placement_reason != "":
						_apply_primary_guidance(
							"2 / 4 · Move the House onto clear ground.",
							"placement_cancel",
							-1,
							BuildingData.BuildingType.HOUSE,
							true
						)
					else:
						_apply_primary_guidance(
							_house_placement_instruction(),
							"",
							-1,
							BuildingData.BuildingType.HOUSE
						)
				elif hud.is_build_menu_open():
					_apply_primary_guidance("2 / 4 · Choose the House in Economy.", "", -1, BuildingData.BuildingType.HOUSE)
				else:
					_apply_primary_guidance("2 / 4 · Build a House for room to grow.", "build_button", -1, BuildingData.BuildingType.HOUSE)
				return
			GuidedOpeningStage.TRAIN_SCOUT:
				if _build_menu and _build_menu.has_method("set_recommended_building"):
					_build_menu.call("set_recommended_building", -1)
				if has_tc_selected:
					_apply_primary_guidance(
						"3 / 4 · Recruit a Scout to explore.",
						"train_unit",
						UnitData.UnitType.SCOUT
					)
				else:
					_apply_primary_guidance(
						"3 / 4 · Tap Base, then recruit a Scout.",
						"",
						UnitData.UnitType.SCOUT
					)
				return
			GuidedOpeningStage.MOVE_MILITARY:
				if _build_menu and _build_menu.has_method("set_recommended_building"):
					_build_menu.call("set_recommended_building", -1)
				if has_selected_scout:
					_apply_primary_guidance("4 / 4 · Tap open ground to explore. Scouts claim sheep.", "", -1)
				elif has_selected_military:
					_apply_primary_guidance("4 / 4 · Tap open ground to send your troops.", "", -1)
				elif _has_living_scout(0):
					_apply_primary_guidance("3 / 4 · Tap your Scout on horseback.", "", -1)
				else:
					_apply_primary_guidance("3 / 4 · Your Scout is training…", "", -1)
				return
			GuidedOpeningStage.FREE_PLAY:
				pass

	if _match_learning.active:
		var guidance: Dictionary = _refresh_match_learning()
		_apply_primary_guidance(guidance["text"], guidance["focus"], guidance["unit_type"], guidance["building_type"], false)
		if _build_menu and _build_menu.has_method("set_recommended_building"):
			_build_menu.call("set_recommended_building", guidance["building_type"])
		return
	_clear_guidance_state()
	if _build_menu and _build_menu.has_method("set_recommended_building"):
		_build_menu.call("set_recommended_building", -1)

	# Opening help ends with the optional tutorial. Persistent economy/age
	# reminders used to cover the battle and repeat after every casualty.
	# Training and construction already report actionable shortages locally.


# =========================================================================
#  GAME OVER
# =========================================================================

func _conclude_match(winner_id: int, reason: String) -> void:
	if NetworkSession.server_mode:
		_victory_reason = reason
	if _game_over_shown or not GameManager.players.has(winner_id):
		return
	var loser_id: int = 1 if winner_id == 0 else 0
	if not GameManager.players.has(loser_id):
		return
	_victory_reason = reason
	if not bool(GameManager.players[loser_id].get("is_defeated", false)):
		GameManager.defeat_player(loser_id)
	_show_game_over()

func _show_game_over() -> void:
	if _game_over_shown:
		return
	_game_over_shown = true
	_match_learning.stop()
	hud.set_match_learning_active(false)
	_clear_guidance_state()
	var winner_id: int = -1
	for pid in GameManager.players:
		if not GameManager.players[pid]["is_defeated"]:
			winner_id = pid
			break

	var is_victory: bool = winner_id == 0
	var stats: Dictionary = {
		"match_mode": GameManager.get_match_mode(),
		"match_mode_name": SkirmishData.get_mode_name(GameManager.get_match_mode()),
		"victory_reason": _victory_reason,
		"is_victory": is_victory,
		"winner_id": winner_id,
		"game_time": GameManager.get_formatted_time(),
		"units_killed": _stats[0]["units_killed"],
		"units_lost": _stats[0]["units_lost"],
		"units_trained": _stats[0]["units_trained"],
		"army_trained": _stats[0]["army_trained"],
		"buildings_built": _stats[0]["buildings_built"],
		"buildings_lost": _stats[0]["buildings_lost"],
		"resources_gathered": _stats[0]["resources_gathered"],
		"score": _calculate_score(0),
		"ai_score": _calculate_score(1),
		"ai_units_killed": _stats[1]["units_killed"],
		"ai_units_lost": _stats[1]["units_lost"],
		"ai_units_trained": _stats[1]["units_trained"],
		"ai_army_trained": _stats[1]["army_trained"],
		"ai_buildings_built": _stats[1]["buildings_built"],
		"ai_buildings_lost": _stats[1]["buildings_lost"],
		"ai_resources_gathered": _stats[1]["resources_gathered"],
		"player_age": GameManager.get_player_age(0),
		"ai_age": GameManager.get_player_age(1),
		"player_feudal_seconds": float(_age_reached_at[0].get(2, -1.0)),
		"ai_feudal_seconds": float(_age_reached_at[1].get(2, -1.0)),
		"player_castle_seconds": float(_age_reached_at[0].get(3, -1.0)),
		"ai_castle_seconds": float(_age_reached_at[1].get(3, -1.0)),
		"sacred_control_seconds": int(round(_sacred_control_seconds[0])),
		"ai_sacred_control_seconds": int(round(_sacred_control_seconds[1])),
		"learning": _match_learning.get_summary(),
		"battle": _battle_receipts.get_summary(0),
		"player_civilization": GameManager.get_player_civilization(0),
		"opponent_civilization": GameManager.get_player_civilization(1),
		"facts": _match_story.summary(),
	}
	var rematch: Dictionary = _solo_rematch_settings()
	if not rematch.is_empty():
		stats["difficulty"] = int(rematch.selected_difficulty)
		stats["record"] = SOLO_RECORDS.finish(is_victory, GameManager.game_time, int(rematch.selected_difficulty), GameManager.get_match_mode())
	match_summary_diagnostics = stats.duplicate(true)
	get_tree().paused = true
	if winner_id < 0 or NetworkSession.server_mode:
		_show_result_card(stats, rematch)
		return
	var ending: CanvasLayer = MATCH_ENDING.new()
	ending.name = "MatchEnding"
	add_child(ending)
	ending.finished.connect(func() -> void: _show_result_card(stats, rematch, ending.skipped), CONNECT_ONE_SHOT)
	ending.play(self, _ending_scene(winner_id))


func _show_result_card(stats: Dictionary, rematch: Dictionary, after_tap: bool = false) -> void:
	var game_over: CanvasLayer = preload("res://scenes/ui/game_over_screen.tscn").instantiate()
	add_child(game_over)
	WEB_SHELL_BRIDGE.set_controls_visible(true)
	game_over.restart_requested.connect(_on_restart)
	game_over.main_menu_requested.connect(_on_main_menu)
	game_over.problem_report_requested.connect(_on_problem_report_requested)
	if not rematch.is_empty():
		SOLO_RECORDS.mark_seen()
		# Do not replace the scene until the releasing contact has unwound.
		game_over.rematch_requested.connect(_start_solo_rematch.bind(game_over, rematch), CONNECT_DEFERRED)
		game_over.harder_requested.connect(func() -> void: _start_solo_rematch(game_over, rematch, true), CONNECT_DEFERRED)
	game_over.opened_by_tap = after_tap
	if bool(stats.is_victory):
		game_over.show_victory(stats)
	else:
		game_over.show_defeat(stats)


## What the last seconds show, and where.
func _ending_scene(winner_id: int) -> Dictionary:
	var victory: bool = winner_id == 0
	var rival: String = CivilizationData.get_civilization_name(GameManager.get_player_civilization(1))
	var scene: Dictionary = {"victory": victory, "winner_id": winner_id, "title": "Victory" if victory else "Defeat", "line": _victory_reason, "place": Vector2.INF, "fallen": null, "sacred": false}
	if "Sacred" in _victory_reason and is_instance_valid(game_map.sacred_site):
		scene.sacred = true
		scene.place = game_map.sacred_site.global_position
		scene.line = "The Sacred Site is yours" if victory else "The %s hold the Sacred Site" % rival
	elif "Town Center" in _victory_reason:
		var loser_id: int = 1 - winner_id
		# Online, the replica may still stand when the result arrives.
		scene.fallen = _fallen_town_center if is_instance_valid(_fallen_town_center) else _match_story.find_town_center(loser_id)
		scene.place = scene.fallen.global_position if scene.fallen != null else _match_story.town_center_places[loser_id]
		scene.line = "The %s Town Center has fallen" % rival.trim_suffix("s") if victory else "Your Town Center has fallen"
	elif _victory_reason == "Surrender":
		scene.line = "The %s surrendered" % rival if victory else "You surrendered"
	return scene


func _format_duration_seconds(duration: float) -> String:
	var total_seconds: int = maxi(0, int(round(duration)))
	@warning_ignore("integer_division")
	var minutes: int = total_seconds / 60
	var seconds: int = total_seconds % 60
	return "%d:%02d" % [minutes, seconds]


func _calculate_score(player_id: int = 0) -> int:
	var score: int = 0
	# Military score: 10 per living military unit
	for unit in _player_units[player_id]:
		if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD:
			if not (unit is Villager):
				score += 10
	score += _stats[player_id]["units_killed"] * 20
	@warning_ignore("integer_division")
	score += _stats[player_id]["resources_gathered"] / 10
	# Economy: 5 per living villager
	for unit in _player_units[player_id]:
		if is_instance_valid(unit) and unit is Villager and unit.current_state != UnitBase.State.DEAD:
			score += 5
	# Buildings: 15 per standing building
	for b in _player_buildings[player_id]:
		if is_instance_valid(b) and b.state == BuildingBase.State.ACTIVE:
			score += 15
	# Technology: 25 per age beyond Dark Age, 20 per research
	var age: int = GameManager.get_player_age(player_id)
	score += (age - 1) * 25
	var researched: Array = GameManager.researched_upgrades.get(player_id, [])
	score += researched.size() * 20
	return score


func _solo_rematch_settings() -> Dictionary:
	if NetworkSession.is_network_match() or NetworkSession.server_mode or SoloSave.is_restoring():
		return {}
	if GameManager.current_state != GameManager.GameState.GAME_OVER or not _game_over_shown:
		return {}
	if not GameManager.players.has(0) or not GameManager.players.has(1) or GameManager.players[0].is_defeated == GameManager.players[1].is_defeated:
		return {}
	if game_map.map_seed < 0 or not is_instance_valid(ai_controller) or GameManager.has_meta("auto_solo_opponent"):
		return {}
	# Use the generated seed and latched participants, never the next setup
	# draft. A resumed game may have completely different menu preferences.
	return {
		"selected_map_seed": game_map.map_seed,
		"selected_map_archetype": game_map.map_archetype,
		"selected_difficulty": ai_controller.difficulty,
		"selected_population_limit": GameManager.get_match_population_limit(),
		"selected_match_mode": GameManager.get_match_mode(),
		"selected_civilization": GameManager.get_player_civilization(0),
		"selected_opponent_civilization": GameManager.get_player_civilization(1),
		"selected_rival": ai_controller._plan.id,
	}


func _start_solo_rematch(result: CanvasLayer, settings: Dictionary, harder: bool = false) -> void:
	if settings != _solo_rematch_settings() or SoloSave.has_save() or SoloSave.has_outdated_save():
		result.rematch_unavailable()
		return
	if harder:
		settings = settings.duplicate()
		settings.selected_difficulty = mini(int(settings.selected_difficulty) + 1, 2)
		settings.selected_map_seed = -1
	var scene: PackedScene = load("res://scenes/main/main.tscn")
	var fresh: Node = scene.instantiate() if scene != null else null
	if fresh != null:
		fresh._rematch_settings = settings
		# Let the old HUD and audio director receive LOADING while still
		# in the tree. The new map_ready starts both players from scratch.
		GameManager.set_state(GameManager.GameState.LOADING)
		if get_tree().change_scene_to_node(fresh) == OK:
			Engine.time_scale = 1.0
			return
		fresh.free()
		GameManager.set_state(GameManager.GameState.GAME_OVER)
		get_tree().paused = true
	# The current scene is still present if a replacement could not load.
	result.rematch_unavailable()


func _on_restart() -> void:
	var new_game_mode: String = "multiplayer" if NetworkSession.is_client() else "solo"
	if NetworkSession.is_client():
		NetworkSession.leave_match()
	Engine.time_scale = 1.0
	GameManager.set_state(GameManager.GameState.MENU)
	GameManager.set_meta("open_new_game", new_game_mode)
	get_tree().call_deferred("change_scene_to_file", "res://scenes/ui/main_menu.tscn")


func _on_main_menu() -> void:
	if NetworkSession.is_client():
		NetworkSession.leave_match()
	Engine.time_scale = 1.0
	GameManager.set_state(GameManager.GameState.MENU)
	get_tree().call_deferred("change_scene_to_file", "res://scenes/ui/main_menu.tscn")


func _send_network_selection(operation: String, payload: Dictionary = {}) -> bool:
	if not NetworkSession.is_client():
		return false
	_dispatch_network_selection(operation, payload)
	return true


## Existing input handlers use _send_network_selection to decide if the
## client owns dispatch. A receipt also needs to know if the send succeeded.
func _dispatch_network_selection(operation: String, payload: Dictionary) -> bool:
	return _dispatch_network_units(operation, payload, game_map.selection_mgr.selected)


func _dispatch_network_units(operation: String, payload: Dictionary, units: Array) -> bool:
	payload["ids"] = NetworkSession.selection_ids(units)
	# Keep dispatch unchanged. A packet with no surviving recipients cannot
	# warrant a visual receipt even when the socket accepted it.
	return NetworkSession.send_command(operation, payload) and not payload["ids"].is_empty()


func _apply_network_worker_undo(status: Dictionary, result: Dictionary = {}) -> void:
	if int(result.get("id", 0)) > _last_network_worker_undo_result:
		_last_network_worker_undo_result = int(result.id)
		hud.show_notification(_worker_undo_result_message(result))
	_network_worker_undo = status.duplicate() if int(status.get("id", 0)) != _requested_network_worker_undo_id else {}
	_network_worker_undo_until = Time.get_ticks_msec() + clampi(int(status.get("remaining_ms", 0)), 0, WORKER_ORDER_UNDO.LIFETIME_MS)
	_refresh_worker_undo_hud()


func _refresh_worker_undo_hud() -> void:
	var status: Dictionary = _worker_order_undo.status(0)
	if NetworkSession.is_client():
		status = _network_worker_undo.duplicate()
		status["remaining_ms"] = maxi(0, _network_worker_undo_until - Time.get_ticks_msec())
	if is_instance_valid(hud): hud.set_worker_order_undo(status)


func _on_worker_order_undo(record_id: int) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING: return
	_clear_armed_unit_commands()
	if NetworkSession.is_client():
		if NetworkSession.send_command("undo_workers", {"undo_id": record_id}):
			_requested_network_worker_undo_id = record_id
			_network_worker_undo.clear()
			_refresh_worker_undo_hud()
		return
	var result: Dictionary = _worker_order_undo.restore(0, record_id, game_map)
	_refresh_worker_undo_hud()
	if not game_map.selection_mgr.selected.is_empty() and game_map.selection_mgr.selected.front() is BuildingBase:
		_on_selection_changed(game_map.selection_mgr.selected)
	else:
		_refresh_unit_command_hud()
	hud.show_notification(_worker_undo_result_message(result))


func _worker_undo_result_message(result: Dictionary) -> String:
	var message: String = str(result.get("error", ""))
	if message.is_empty():
		message = "Restored %d worker orders" % int(result.get("restored", 0))
		if int(result.get("stopped", 0)) > 0: message += "; %d stopped because their old work is unavailable" % int(result.stopped)
	return message


func _supersede_worker_orders(owner: int, units: Array) -> void:
	_worker_order_undo.supersede(owner, units)
	_refresh_worker_undo_hud()
