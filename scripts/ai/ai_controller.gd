class_name AIController
extends Node
## Main AI brain for a computer-controlled player.
##
## Runs a decision loop on a timer that mirrors the same systems a human
## player uses: ResourceManager for spending, GameManager for population
## and age-up, unit commands for movement/attack, and BuildingData costs
## for construction. NO cheating — the AI has the same resources, vision,
## and unit stats as a human player.

const GROUP_ORDER_PLANNER := preload("res://scripts/main/group_order_planner.gd")
const PENDING_ATTACK_MARCH := preload("res://scripts/main/pending_attack_march.gd")

signal ai_wants_to_build(building_type: int, tile_pos: Vector2i, is_rebuild: bool)
signal ai_wants_to_train(building: Node, unit_type: int)
signal ai_wants_to_age_up()
signal ai_attack_launched(units: Array, target_pos: Vector2)

# ── Difficulty ───────────────────────────────────────────────────────────
enum Difficulty { EASY, MEDIUM, HARD }
enum AIState { EARLY_GAME, MID_GAME, LATE_GAME }
enum ObjectiveMode { NONE, SCOUT, CAPTURE, CONTEST, DEFEND }

@export var difficulty: Difficulty = Difficulty.MEDIUM
@export var player_id: int = 1  # AI is player 1 by default
@export var enemy_id: int = 0   # Human is player 0

# ── Decision timer ───────────────────────────────────────────────────────
var _decision_timer: Timer
var _decision_interval: float = 1.5

# ── Game phase ───────────────────────────────────────────────────────────
var _ai_state: AIState = AIState.EARLY_GAME

# ── References set from main scene ───────────────────────────────────────
var map_generator: MapGenerator = null
var pathfinding: Pathfinding = null
var game_map: Node2D = null

# ── Tracking ─────────────────────────────────────────────────────────────
var _my_buildings: Array = []  # BuildingBase references
var _my_units: Array = []      # UnitBase references
var _military_role_last_fielded: Dictionary = {}  # own completed roles, never enemy knowledge
var _base_position: Vector2 = Vector2.ZERO  # Town Center world position
var _base_tile: Vector2i = Vector2i.ZERO    # TC tile coord

# Army staging
var _staging_point: Vector2 = Vector2.ZERO
var _attack_in_progress: bool = false
var _has_launched_field_attack: bool = false
var _attack_wave_units: Array = []
## A small detachment that takes flank shrines for their gold.
var _shrine_units: Array = []
const SHRINE_START_SECONDS: Dictionary = {Difficulty.EASY: 600.0, Difficulty.MEDIUM: 180.0, Difficulty.HARD: 120.0}
const SHRINE_SQUAD_SIZE: Dictionary = {Difficulty.EASY: 2, Difficulty.MEDIUM: 3, Difficulty.HARD: 3}
var _attack_wave_target_position: Vector2 = Vector2(-1, -1)
var _attack_wave_target_ref: WeakRef = null
var _attack_wave_best_distance: float = INF
var _attack_wave_best_target_hp: float = INF
var _attack_wave_last_progress_time: float = 0.0
var _retreat_threshold: float = 0.3  # Pull back if army drops below 30%
var _game_time: float = 0.0  # Track elapsed time for timed aggression
var _last_harass_time: float = 0.0  # Cooldown for harassment raids
var _last_field_attack_time: float = -INF
var _easy_regroup_until: float = -INF
var _scout_waypoints: Array[Vector2] = []
var _next_scout_waypoint_index: int = 0
var _objective_scout_sent: bool = false

# Strategic memory and task ownership. Objective units are excluded from
# ordinary raids while they capture or guard the Sacred Site.
var _objective_mode: ObjectiveMode = ObjectiveMode.NONE
var _objective_units: Array = []
var _sacred_armed_guard: UnitBase = null
var _objective_order_time: float = -INF
var _enemy_memory: Dictionary = {}  # instance_id -> last fair sighting
var _rebuild_requests: Dictionary = {}  # building_type -> replacements owed
var _last_defense_threat_position: Vector2 = Vector2.ZERO
var _last_defense_threat_time: float = -INF
var _last_strategy_decision: String = "opening"

# Fair economy recovery. Resource memory stores only positions observed while
# the resource was in current vision; it never retains a live node reference.
# The deterministic waypoint sweep is generated from public map dimensions and
# coordinate conversion only, so hidden terrain/resources do not influence it.
var _resource_memory: Dictionary = {
	"food": [],
	"wood": [],
	"gold": [],
}
var _economy_exploration_waypoints: Array[Vector2] = []
var _next_economy_exploration_waypoint: int = 0
var _economy_exploration_revealed: Dictionary = {}  # waypoint index -> true
var _economy_exploration_workers: Dictionary = {}  # waypoint index -> own worker and accepted endpoint
var _economy_exploration_retry_after: Dictionary = {}  # worker instance ID -> simulation time
var _economy_exploration_route_checks: int = 0
var _economy_exploration_orders_issued: int = 0
var _economy_memory_revisit_orders_issued: int = 0
var _economy_wood_search_orders_issued: int = 0
var _economy_wood_search_worker: WeakRef = null
var _economy_resource_assignments: int = 0
var _economy_rebalance_orders_issued: int = 0
var _next_economy_rebalance_time: float = 0.0
var _pending_economy_rebalance_type: String = ""
var _pending_economy_rebalance_from_type: String = ""
var _pending_economy_rebalance_deadline: float = -INF
var _economy_rebalance_deferred_scheduled: bool = false
var _last_economy_action: String = "none"
var _build_site_search_cursors: Dictionary = {}  # building_type -> bounded scalar cursor
var _next_trade_decision: float = 0.0
var _trade_site_cursor: int = 0
# Recomputed from fair observations; losing this short-lived plan on resume
# cannot lose resources or duplicate a purchase.
var _trade_capital: Dictionary = {}
var _trade_capital_until: float = 0.0

# Build-order tracking (what we have built so far)
var _town_center_count: int = 0
var _house_count: int = 0
var _barracks_count: int = 0
var _archery_range_count: int = 0
var _stable_count: int = 0
var _resource_camp_count: int = 0
var _farm_count: int = 0
var _feudal_paid_farm_foundations: int = 0
var _feudal_paid_farm_foundation_ids: Dictionary = {}
var _siege_workshop_count: int = 0
var _blacksmith_count: int = 0
var _watch_tower_count: int = 0
var _is_under_pressure: bool = false
var _pressure_memory: float = 0.0
var _saving_for_age_up: bool = false
var _timed_age_up_reserve_active: bool = false
# Round 2 E state.
var _feudal_reached_at: float = -1.0
var _healing_ids: Dictionary = {}  # instance id -> true while walking home to heal
var _boar_target_ref: WeakRef = null
var _boar_hunter_ids: Array = []
var _boar_lure_id: int = 0
var _boar_lure_returning: bool = false
var _boar_shelter: Vector2 = Vector2.ZERO
var _boar_party_assembling: bool = false
const BOAR_MUSTER_DISTANCE: float = 110.0
var _boar_started_at: float = -INF
var _boars_handled: int = 0
var _raid_units: Array = []
var _last_raid_time: float = -INF
var _prefer_town_centers: bool = false  # recomputed every decision
var _mass_peak: int = 0  # E2: largest massing army since the last launch
var _mass_peak_time: float = 0.0
var _enemy_town_centers: Dictionary = {}  # E2: instance id -> last seen position
var _enemy_start_cleared: bool = false
static var _TRACE: bool = OS.get_environment("AOEM_AI_TRACE") == "1"  # telemetry debugging only
var _trace_bucket: int = -1
var _last_scout_order_time: float = -INF
const SCOUT_REPLACEMENT_SECONDS: float = 120.0
## L1 herding: the Scout looks for stray sheep this long into the match, this
## many tiles from home (strays are placed 15-19 tiles out).
const SHEEP_SWEEP_SECONDS: float = 300.0
const SHEEP_SWEEP_RADIUS_TILES: float = 24.0
var _sheep_sweep_target: WeakRef = null

# ── Difficulty tuning tables ─────────────────────────────────────────────
const DECISION_INTERVALS: Dictionary = {
	Difficulty.EASY: 2.0,
	Difficulty.MEDIUM: 1.5,
	Difficulty.HARD: 1.0,
}

## Round 2 E (AoE2 scale). Dark Age villager target; the mature target applies
## from Feudal, and Castle adds CASTLE_VILLAGER_BONUS (never above
## MAX_VILLAGER_SHARE of the population limit).
## Feel pass: sized for the 80-body default with stronger workers (Medium
## about 24 villagers and 50+ soldiers in Castle). Easy stays visibly smaller.
const VILLAGER_TARGETS: Dictionary = {
	Difficulty.EASY: 8,
	Difficulty.MEDIUM: 12,
	Difficulty.HARD: 13,
}
const MATURE_VILLAGER_TARGETS: Dictionary = {
	Difficulty.EASY: 12,
	Difficulty.MEDIUM: 20,
	Difficulty.HARD: 22,
}
const CASTLE_VILLAGER_BONUS: Dictionary = {
	Difficulty.EASY: 2,
	Difficulty.MEDIUM: 4,
	Difficulty.HARD: 4,
}
const MAX_VILLAGER_SHARE: float = 0.5

## First wave size (a Feudal raid on the economy); later Feudal waves wait for
## LATER_WAVE_THRESHOLDS fighters, Castle waves for CASTLE_WAVE_THRESHOLDS
## (Round 2 E2: mass a real army, then break the enemy).
const ARMY_ATTACK_THRESHOLDS: Dictionary = {
	Difficulty.EASY: 5,
	Difficulty.MEDIUM: 10,
	Difficulty.HARD: 10,
}
const LATER_WAVE_THRESHOLDS: Dictionary = {
	Difficulty.EASY: 6,
	Difficulty.MEDIUM: 16,
	Difficulty.HARD: 18,
}
const CASTLE_WAVE_THRESHOLDS: Dictionary = {
	Difficulty.EASY: 8,
	Difficulty.MEDIUM: 28,
	Difficulty.HARD: 30,
}
## A massing army that has not grown for this long launches at 70% of its
## threshold (housing, income or losses can stall it below the full size).
const MASS_STALL_SECONDS: float = 75.0
## Waves never aim at (and soldiers stop hitting) a Town Center before this game
## time, so Medium cannot end a passive player's match in the opening.
const TC_ASSAULT_START_SECONDS: Dictionary = {
	Difficulty.EASY: 1500.0,
	Difficulty.MEDIUM: 630.0,
	Difficulty.HARD: 420.0,
}
## Easy rests this long after every wave before the next can leave home
## (plus one more minute: a wave leaves at most every 5:00).
const EASY_WAVE_REST_SECONDS: float = 240.0
## Easy never fields more than this many soldiers outside a home defense.
const EASY_ARMY_CAP: int = 10
## Feel pass: Easy sends no wave or raid at the player before 8:00 (shrine 10:00).
const EASY_FIRST_ATTACK_SECONDS: float = 480.0
## K: Easy's first wave is this small and grows by one soldier every
## EASY_WAVE_GROWTH_SECONDS of game time after EASY_FIRST_ATTACK_SECONDS.
const EASY_FIRST_WAVE_SIZE: int = 5
const EASY_WAVE_GROWTH_SECONDS: float = 300.0
## K: an Easy wave turns home once it is down to this share of its wave size
## or visibly outmatched by this ratio.
const EASY_RETREAT_SHARE: float = 0.6
const EASY_OUTMATCHED_RATIO: float = 0.8
## After a failed challenge, let the defenders hold the ground while Easy
## rebuilds. This uses the same saved regroup deadline as compact Easy.
const EASY_SITE_REGROUP_SECONDS: float = 75.0
## Seconds after reaching Feudal before the second Town Center (-1 = never).
const SECOND_TC_DELAYS: Dictionary = {
	Difficulty.EASY: -1.0,
	Difficulty.MEDIUM: 60.0,
	Difficulty.HARD: 0.0,
}
## A fallow Farm is reseeded once the bank holds this much wood.
const FARM_RESEED_WOOD: int = 100
const TIMBER_TRADE_START_SECONDS := 600.0
## Units below this HP share walk home to heal and rejoin above HEAL_RESUME_RATIO.
const HEAL_RETREAT_RATIO: float = 0.35
const HEAL_RESUME_RATIO: float = 0.85
## Round 2 E2: a launching wave takes home-healing soldiers above this share.
const HEAL_JOIN_RATIO: float = 0.6
## Boar handling: Hard lures to the Town Center, Medium sends a hunting party.
const BOAR_HUNT_RADIUS_TILES: float = 16.0
const BOAR_PARTY_SIZE: int = 4
const BOAR_HUNT_START_SECONDS: float = 45.0
## Outrider raids (Mongols, Medium/Hard).
const RAID_PARTY_SIZE: int = 6
const RAID_COOLDOWN_SECONDS: float = 75.0

const SCOUT_TARGETS: Dictionary = {
	Difficulty.EASY: 1,
	Difficulty.MEDIUM: 1,
	Difficulty.HARD: 2,
}

const SACRED_SITE_START_TIMES: Dictionary = {
	Difficulty.EASY: 270.0,
	Difficulty.MEDIUM: 150.0,
	Difficulty.HARD: 90.0,
}

## Seconds relative to the Standard Sacred clock opening (Round 2 E2: the site
## is a late tiebreaker, so armies only turn to it around 12:00).
const SCALE_SACRED_START_TIMES: Dictionary = {
	Difficulty.EASY: 180.0,
	Difficulty.MEDIUM: -45.0,
	Difficulty.HARD: -75.0,
}

const SACRED_CAPTURE_FORCES: Dictionary = {
	Difficulty.EASY: 2,
	Difficulty.MEDIUM: 3,
	Difficulty.HARD: 4,
}

const SACRED_CONTEST_FORCES: Dictionary = {
	Difficulty.EASY: 3,
	Difficulty.MEDIUM: 5,
	Difficulty.HARD: 7,
}

const SACRED_DEFENDER_FORCES: Dictionary = {
	Difficulty.EASY: 1,
	Difficulty.MEDIUM: 2,
	Difficulty.HARD: 3,
}

const BASE_DEFENSE_RESERVES: Dictionary = {
	Difficulty.EASY: 1,
	Difficulty.MEDIUM: 2,
	Difficulty.HARD: 2,
}

const ENEMY_MEMORY_SECONDS: Dictionary = {
	Difficulty.EASY: 20.0,
	Difficulty.MEDIUM: 45.0,
	Difficulty.HARD: 75.0,
}

const REBUILD_PRIORITY: Array[int] = [
	BuildingData.BuildingType.TOWN_CENTER,
	BuildingData.BuildingType.HOUSE,
	BuildingData.BuildingType.BARRACKS,
	BuildingData.BuildingType.WATCH_TOWER,
	BuildingData.BuildingType.ARCHERY_RANGE,
	BuildingData.BuildingType.STABLE,
	BuildingData.BuildingType.RESOURCE_CAMP,
	BuildingData.BuildingType.BLACKSMITH,
	BuildingData.BuildingType.FARM,
	BuildingData.BuildingType.SIEGE_WORKSHOP,
]

const PRESSURE_MEMORY_SECONDS: float = 8.0
const DEFENSE_MEMORY_SECONDS: float = 12.0
const BASE_DEFENSE_RADIUS: float = 220.0
const SACRED_SITE_THREAT_RADIUS: float = 240.0
const SACRED_SITE_HOLD_RADIUS: float = 112.0
const SACRED_SITE_ORDER_REFRESH: float = 8.0
const SACRED_RECON_MARGIN: float = float(MapData.TILE_WIDTH) * 2.0
const SACRED_RECON_ROUTE_CLEARANCE: float = float(MapData.TILE_WIDTH) * 0.5
const SACRED_RECON_TARGET_TOLERANCE: float = float(MapData.TILE_WIDTH) * 0.75
const ATTACK_WAVE_ARRIVAL_RADIUS: float = 72.0
const ATTACK_WAVE_PROGRESS_EPSILON: float = 6.0
const ATTACK_WAVE_NO_PROGRESS_TIMEOUT: float = 24.0
const ECONOMY_EXPLORATION_GRID_STEP: int = 5
const ECONOMY_EXPLORATION_GRID_MARGIN: int = 2
const ECONOMY_EXPLORATION_ROUTE_CHECKS_PER_WORKER: int = 2
const ECONOMY_EXPLORATION_RETRY_SECONDS: float = 15.0
const RESOURCE_MEMORY_LIMIT_PER_TYPE: int = 8
const ECONOMY_REBALANCE_INTERVALS: Dictionary = {
	Difficulty.EASY: 32.0,
	Difficulty.MEDIUM: 20.0,
	Difficulty.HARD: 16.0,
}
const ECONOMY_REBALANCE_RETRY_SECONDS: float = 18.0
const ECONOMY_INVESTMENT_START_SECONDS: float = 240.0
const EXPANSION_CAMP_HAUL_DISTANCE: float = 300.0
const EXPANSION_CAMP_CLUSTER_RADIUS: float = 160.0
const EXPANSION_CAMP_MIN_RESOURCE: int = 400
const EXPANSION_CAMP_WOOD_RESERVE: int = 75
# Permanent farms sustain food after finite berries. Together with the opening bank and
# legally gathered natural food, that funds the 12-villager/3-military liveness
# floor plus the age-up transaction without a bonus or hidden lookup.
# Destroyed farms remain subject to the normal paid rebuild path.
const FEUDAL_FARM_CAPACITY_TARGET: int = 3
# The opening still needs to earn 225 wood after its first Farm and House:
# 75 for the Farm bank plus 150 for two more Farms. With TC-length
# drop-off routes, a quarter of the early workforce cannot complete those real
# transactions by the liveness horizon. This temporary half-workforce floor is
# released as soon as all four foundations are registered.
const FEUDAL_FARM_WOOD_WORKER_RATIO: float = 0.50

## Feudal click times (feel pass, cheaper ages): 4:30 / 2:30 / 2:10.
const AGE_UP_TARGET_TIMES: Dictionary = {
	Difficulty.EASY: 270.0,
	Difficulty.MEDIUM: 150.0,
	Difficulty.HARD: 130.0,
}
## Castle click times: 10:00 / 6:20 / 5:40.
const CASTLE_TARGET_TIMES: Dictionary = {
	Difficulty.EASY: 600.0,
	Difficulty.MEDIUM: 380.0,
	Difficulty.HARD: 340.0,
}

const AGE_UP_RESERVE_THRESHOLDS: Dictionary = {
	Difficulty.EASY: 0.72,
	Difficulty.MEDIUM: 0.62,
	Difficulty.HARD: 0.52,
}

const AGE_UP_SAVING_LEAD_TIMES: Dictionary = {
	Difficulty.EASY: 100.0,
	Difficulty.MEDIUM: 170.0,
	Difficulty.HARD: 85.0,
}

## Round 2 E runways (seconds before the click time when saving starts).
const AGE_UP_SAVING_LEAD_TIMES_E: Dictionary = {
	Difficulty.EASY: 60.0,
	Difficulty.MEDIUM: 60.0,
	Difficulty.HARD: 50.0,
}
const CASTLE_SAVING_LEAD_TIMES: Dictionary = {
	Difficulty.EASY: 120.0,
	Difficulty.MEDIUM: 110.0,
	Difficulty.HARD: 100.0,
}

## Feel pass: a stronger worker means a smaller, quicker economy.
const AGE_UP_MIN_VILLAGERS: Dictionary = {
	Difficulty.EASY: {2: 8, 3: 12},
	Difficulty.MEDIUM: {2: 10, 3: 16},
	Difficulty.HARD: {2: 11, 3: 18},
}

const AGE_UP_MIN_MILITARY: Dictionary = {
	Difficulty.EASY: {2: 1, 3: 4},
	Difficulty.MEDIUM: {2: 2, 3: 6},
	Difficulty.HARD: {2: 2, 3: 6},
}


func _ready() -> void:
	_setup_timer()
	_apply_difficulty_profile()


func _process(delta: float) -> void:
	if GameManager.current_state == GameManager.GameState.PLAYING:
		_game_time += delta


func _setup_timer() -> void:
	_decision_timer = Timer.new()
	_decision_timer.wait_time = _decision_interval
	_decision_timer.one_shot = false
	_decision_timer.timeout.connect(_on_decision_tick)
	add_child(_decision_timer)


func _apply_difficulty_profile() -> void:
	# The scene node becomes ready before Main assigns the menu selection, so the
	# cadence must be reapplied at match start rather than only in _ready().
	_decision_interval = float(DECISION_INTERVALS.get(difficulty, 1.5))
	if _decision_timer != null:
		_decision_timer.wait_time = _decision_interval


## Call this once the game scene is ready and the TC is placed.
func start_ai(base_tile: Vector2i, base_world_pos: Vector2) -> void:
	_apply_difficulty_profile()
	_clear_attack_wave()
	_release_objective_units()
	_enemy_memory.clear()
	_rebuild_requests.clear()
	_game_time = 0.0
	_military_role_last_fielded.clear()
	for unit: UnitBase in _get_fighting_units():
		_military_role_last_fielded[unit.unit_type] = 0.0
	_last_harass_time = 0.0
	_last_field_attack_time = -INF
	_has_launched_field_attack = false
	_last_defense_threat_time = -INF
	_easy_regroup_until = -INF
	_objective_scout_sent = false
	_saving_for_age_up = false
	_timed_age_up_reserve_active = false
	_feudal_reached_at = -1.0
	_healing_ids.clear()
	_boar_target_ref = null
	_boar_hunter_ids.clear()
	_boar_lure_id = 0
	_boar_lure_returning = false
	_boar_started_at = -INF
	_boars_handled = 0
	_boar_party_assembling = false
	_raid_units.clear()
	_last_raid_time = -INF
	_feudal_paid_farm_foundations = 0
	_feudal_paid_farm_foundation_ids.clear()
	_build_site_search_cursors.clear()
	_next_trade_decision = 0.0
	_trade_site_cursor = 0
	_base_tile = base_tile
	_base_position = base_world_pos
	_reset_economy_recovery()
	# Staging point is a short distance in front of our base toward map center
	var center: Vector2 = _tile_to_world(Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2))
	_staging_point = _base_position.lerp(center, 0.25)
	_build_scout_waypoints(center)
	_decision_timer.start()


## Register a building the AI owns, including a foundation under construction.
func register_building(building: Node) -> void:
	if building not in _my_buildings:
		_my_buildings.append(building)
		_update_building_counts()
	_track_paid_feudal_farm_foundation(building)
	if building.has_signal("building_destroyed"):
		var callback := Callable(self, "_on_ai_building_destroyed")
		if not building.is_connected("building_destroyed", callback):
			building.connect("building_destroyed", callback)
	if building.has_signal("health_changed"):
		var damage_callback := Callable(self, "_on_ai_building_damaged").bind(building)
		if not building.is_connected("health_changed", damage_callback):
			building.connect("health_changed", damage_callback)
	if building.has_signal("construction_complete"):
		var completion_callback := Callable(self, "_on_ai_building_construction_complete")
		if not building.is_connected("construction_complete", completion_callback):
			building.connect("construction_complete", completion_callback)


## Remove a foundation that Main cancelled before it became a real loss.
## This intentionally does not create a rebuild request.
func unregister_building(building: Node) -> void:
	_untrack_cancelled_feudal_farm_foundation(building)
	_my_buildings.erase(building)
	_update_building_counts()


func _untrack_cancelled_feudal_farm_foundation(building: Node) -> void:
	## unregister_building() is Main's pre-commit cancellation/refund path, not the
	## destruction path. Undo a provisional Farm registration so failed builder
	## acceptance cannot masquerade as paid food capacity.
	if building == null or not is_instance_valid(building):
		return
	var foundation_id: int = building.get_instance_id()
	if not _feudal_paid_farm_foundation_ids.has(foundation_id):
		return
	_feudal_paid_farm_foundation_ids.erase(foundation_id)
	_feudal_paid_farm_foundations = maxi(0, _feudal_paid_farm_foundations - 1)


func restore_rebuild_request(building_type: int) -> void:
	## A rebuild request is consumed immediately before signal dispatch. Main
	## restores it through this hook if no safe builder transaction can start.
	_rebuild_requests[building_type] = int(_rebuild_requests.get(building_type, 0)) + 1


## Register a unit the AI owns (called when a unit is spawned for this player).
func register_unit(unit: Node) -> void:
	if unit not in _my_units:
		_my_units.append(unit)
		if unit is UnitBase and unit.unit_type in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]:
			_military_role_last_fielded[unit.unit_type] = _game_time
		if unit.has_signal("unit_died"):
			unit.unit_died.connect(_on_unit_died)
		if unit.has_signal("resource_deposited"):
			var deposit_callback := Callable(self, "_on_ai_villager_resource_deposited")
			if not unit.is_connected("resource_deposited", deposit_callback):
				unit.connect("resource_deposited", deposit_callback)


func _on_unit_died(unit: UnitBase) -> void:
	# A field casualty is something this AI actually knows about. Easy backs
	# off once per engagement; further deaths during the retreat cannot keep
	# extending the interval. Home defense is handled before this pacing gate.
	if (
		_uses_easy_learning_policy()
		and _game_time >= _easy_regroup_until
		and unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT]
		and (unit in _attack_wave_units or unit in _objective_units)
	):
		_easy_regroup_until = _game_time + SkirmishData.EASY_REGROUP_SECONDS
	elif (
		_uses_easy_site_squads() and _game_time >= _easy_regroup_until
		and _objective_mode == ObjectiveMode.CONTEST and unit in _objective_units
		and unit.unit_type != UnitData.UnitType.SCOUT
	):
		var site := _get_sacred_site()
		if site != null and int(site.get("owning_player")) == enemy_id:
			_easy_regroup_until = _game_time + EASY_SITE_REGROUP_SECONDS
	_my_units.erase(unit)
	_attack_wave_units.erase(unit)
	_objective_units.erase(unit)
	_raid_units.erase(unit)
	_healing_ids.erase(unit.get_instance_id())


func _on_ai_villager_resource_deposited(resource_type: String, _amount: int) -> void:
	## Villager emits immediately before clearing carried_amount and resuming its
	## gather order. Defer once so the existing zero-cargo safety gate observes
	## the completed transaction rather than converting or discarding its cargo.
	if (
		_pending_economy_rebalance_type == ""
		or resource_type != _pending_economy_rebalance_from_type
		or _economy_rebalance_deferred_scheduled
	):
		return
	_economy_rebalance_deferred_scheduled = true
	call_deferred("_service_pending_economy_rebalance_after_deposit")


func _service_pending_economy_rebalance_after_deposit() -> void:
	_economy_rebalance_deferred_scheduled = false
	_service_pending_economy_rebalance()


func _on_ai_building_destroyed(building: BuildingBase) -> void:
	if not is_instance_valid(building):
		return
	var building_type: int = building.building_type
	_my_buildings.erase(building)
	_update_building_counts()
	_rebuild_requests[building_type] = int(_rebuild_requests.get(building_type, 0)) + 1


func _on_ai_building_damaged(_current_hp: int, _maximum_hp: int, building: BuildingBase) -> void:
	if not is_instance_valid(building) or building.state == BuildingBase.State.DESTROYED:
		return
	_last_defense_threat_position = building.global_position
	_last_defense_threat_time = _game_time
	_pressure_memory = PRESSURE_MEMORY_SECONDS
	_is_under_pressure = true


func _on_ai_building_construction_complete(building: BuildingBase) -> void:
	if (
		not is_instance_valid(building)
		or building.player_owner != player_id
		or building.building_type != BuildingData.BuildingType.FARM
	):
		return
	# Completion fires inside the builder's update, before it resumes its saved
	# job. Defer until that state transition finishes, while preserving the exact
	# paid Farm identity instead of redirecting its worker to nearer natural food.
	call_deferred("_assign_safe_worker_to_completed_farm", building)


func _track_paid_feudal_farm_foundation(building: Node) -> void:
	## Foundations are registered only after Main has completed the normal paid
	## construction transaction. Count each pre-Feudal Farm once even if it
	## is destroyed and leaves _my_buildings: purchased Farm capacity
	## already contributed real food and must not keep the opening wood latch active.
	if GameManager.get_player_age(player_id) > 1:
		return
	if int(building.get("building_type")) != BuildingData.BuildingType.FARM:
		return
	var foundation_id: int = building.get_instance_id()
	if _feudal_paid_farm_foundation_ids.has(foundation_id):
		return
	_feudal_paid_farm_foundation_ids[foundation_id] = true
	_feudal_paid_farm_foundations += 1


func _assign_safe_worker_to_completed_farm(farm_node: Node) -> void:
	if (
		farm_node == null
		or not is_instance_valid(farm_node)
		or not farm_node is BuildingBase
		or farm_node not in _my_buildings
	):
		return
	var farm: BuildingBase = farm_node as BuildingBase
	if (
		farm.player_owner != player_id
		or farm.building_type != BuildingData.BuildingType.FARM
		or farm.state != BuildingBase.State.ACTIVE
		or not farm.is_harvestable_by(player_id)
		or not farm.is_available_to_worker()
	):
		return
	if _is_worker_position_exposed(farm.global_position, _get_visible_worker_threats()):
		return
	var candidates: Array = []
	for villager in _get_villagers():
		if _is_worker_retreating(villager):
			continue
		var state: int = int(villager.get("current_state"))
		# Even an IDLE worker may be holding cargo after an interrupted drop-off.
		# Keep it on the explicit return path. A GATHERING worker may be loaded because
		# Villager's cargo manifest preserves its old resources during the Farm order.
		if state == UnitBase.State.IDLE:
			if int(villager.get("carried_amount")) == 0:
				candidates.append(villager)
			continue
		if (
			state == UnitBase.State.GATHERING
			and str(villager.get("carried_resource_type")) != "food"
		):
			candidates.append(villager)
	# Prefer idle workers, then surplus gold before the wood that is funding the
	# remaining farm capacity. Instance id makes ties deterministic.
	candidates.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		var a_score: int = _completed_farm_worker_score(a)
		var b_score: int = _completed_farm_worker_score(b)
		if a_score != b_score:
			return a_score < b_score
		var a_cargo: int = int(a.get("carried_amount"))
		var b_cargo: int = int(b.get("carried_amount"))
		if a_cargo != b_cargo:
			return a_cargo < b_cargo
		return a.get_instance_id() < b.get_instance_id()
	)
	for candidate_variant: Variant in candidates:
		var candidate: UnitBase = candidate_variant as UnitBase
		if not _is_specific_resource_reachable(candidate, farm, Villager.BUILD_APPROACH_DISTANCE):
			continue
		if not _assign_villager_to_resource(candidate, farm):
			continue
		_remember_resource_sighting("food", farm.global_position)
		_economy_resource_assignments += 1
		_last_economy_action = "farm_recovery_food"
		return


func _is_specific_resource_reachable(
	villager: UnitBase,
	resource_node: Node2D,
	interaction_radius: float
) -> bool:
	if game_map == null:
		return true
	if (
		game_map.has_method("is_entity_visible_to_player")
		and not bool(game_map.call("is_entity_visible_to_player", resource_node, player_id))
	):
		return false
	if resource_node is BuildingBase and game_map.has_method("get_building_work_world_path"):
		# Building anchors are blocked cells. The canonical footprint route ends
		# at a legal work edge, which can be farther than a center-point radius.
		var work_route: PackedVector2Array = game_map.call("get_building_work_world_path", villager.global_position, resource_node.global_position, (resource_node as BuildingBase).footprint, interaction_radius) as PackedVector2Array
		return not work_route.is_empty()
	if not game_map.has_method("get_navigation_world_path"):
		return true
	var route: PackedVector2Array = game_map.call(
		"get_navigation_world_path",
		villager.global_position,
		resource_node.global_position,
		interaction_radius
	) as PackedVector2Array
	return (
		not route.is_empty()
		and route[route.size() - 1].distance_to(resource_node.global_position)
		<= interaction_radius
	)


func _completed_farm_worker_score(villager: UnitBase) -> int:
	if int(villager.get("current_state")) == UnitBase.State.IDLE:
		return 0
	if str(villager.get("carried_resource_type")) == "gold":
		return 1
	return 2


# ═════════════════════════════════════════════════════════════════════════
#  MAIN DECISION LOOP
# ═════════════════════════════════════════════════════════════════════════

func _on_decision_tick() -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if not GameManager.players.has(player_id):
		return
	if GameManager.players[player_id].get("is_defeated", false):
		_decision_timer.stop()
		return

	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	# Clean stale references
	_cleanup_references()
	_update_enemy_memory()

	# Update game phase
	_update_ai_state()
	_update_pressure_state()
	_update_age_up_reserve()
	if _feudal_reached_at < 0.0 and GameManager.get_player_age(player_id) >= 2:
		_feudal_reached_at = _game_time
	_prefer_town_centers = _compute_prefers_town_center_targets()

	# Run decision tree in priority order
	_check_villager_production()
	_check_age_up()
	var rebuilding: bool = _check_rebuilding()
	if not rebuilding:
		_check_house_need()
		_check_trade_economy()
		_check_building_construction()
	_check_farm_reseeds()  # Round 2 E: finite Farms
	_check_boar_hunt()  # Round 2 E: Hard lures, Medium hunts with four, Easy skips
	# Construction transactions need an IDLE/GATHERING builder at synchronous
	# Main preflight. Only after those intents are dispatched may recovery move
	# idle workers or rebalance their current gather jobs.
	_rebalance_gathering_villagers()
	_assign_idle_villagers()
	_check_repairs()  # Round 2 D1 (garrison.gd)
	_check_military_production()
	_check_research()
	_check_scouting()
	_micro_damaged_units()
	_check_outrider_raid()  # Round 2 E: Mongol signature pressure
	_check_attack_or_defend()
	_hold_off_town_centers()  # Round 2 E2: no early Town Center kills below Hard
	if _TRACE and int(_game_time) / 20 != _trace_bucket:
		_trace_bucket = int(_game_time) / 20
		var work: Dictionary = _get_economy_work_counts()
		print("[AI_TRACE] t=%d p%d %s mil=%d field=%d obj=%d mode=%s thr=%d wave=%s prefTC=%s work=%s want=%s bank=%s camps=%d farms=%d" % [int(_game_time), player_id, _last_strategy_decision, _get_military_units().size(), _get_field_military(_get_base_reserve_units(_get_military_units())).size(), _objective_units.size(), _objective_mode_name(), _get_attack_threshold(), _attack_in_progress, _prefer_town_centers, str(work), str(_get_economy_worker_targets(int(work.get("food", 0)) + int(work.get("wood", 0)) + int(work.get("gold", 0)), ResourceManager.get_all_resources(player_id))), str(ResourceManager.get_all_resources(player_id)), _resource_camp_count, _farm_count])
	if PerfProbe.on: PerfProbe.add(&"ai.tick", _pp)


func _build_scout_waypoints(map_center: Vector2) -> void:
	_scout_waypoints.clear()
	var sacred_recon: Vector2 = map_center
	var sacred_site: Node2D = _get_sacred_site()
	if sacred_site != null:
		sacred_recon = _get_sacred_recon_position(sacred_site)
	var enemy_spawn_world: Vector2 = map_center
	if map_generator:
		enemy_spawn_world = _tile_to_world(_get_symmetric_enemy_spawn_tile())
	var flank_a: Vector2 = enemy_spawn_world.lerp(map_center, 0.38) + Vector2(-160.0, 90.0)
	var flank_b: Vector2 = enemy_spawn_world.lerp(map_center, 0.38) + Vector2(160.0, -90.0)
	_scout_waypoints = [
		sacred_recon,
		flank_a,
		enemy_spawn_world,
		flank_b,
		map_center.lerp(_base_position, 0.45),
	]
	_next_scout_waypoint_index = 0


# ═════════════════════════════════════════════════════════════════════════
#  PHASE MANAGEMENT
# ═════════════════════════════════════════════════════════════════════════

func _update_ai_state() -> void:
	var age: int = GameManager.get_player_age(player_id)
	var military_count: int = _get_military_units().size()

	if age >= 3 or military_count >= 10:
		_ai_state = AIState.LATE_GAME
	elif age >= 2 or military_count >= 3:
		_ai_state = AIState.MID_GAME
	else:
		_ai_state = AIState.EARLY_GAME


func _update_pressure_state() -> void:
	var enemy_pressure_strength: float = 0.0
	var threats: Array = _find_defense_threats()
	for enemy in threats:
		if enemy is UnitBase:
			enemy_pressure_strength += _evaluate_unit_combat_strength(enemy as UnitBase)
	if not threats.is_empty():
		_last_defense_threat_position = _average_node_position(threats)
		_last_defense_threat_time = _game_time

	var own_strength: float = maxf(1.0, _evaluate_army_strength())
	var pressure_now: bool = threats.size() >= 2 or enemy_pressure_strength > own_strength * 0.65
	if pressure_now:
		_pressure_memory = PRESSURE_MEMORY_SECONDS
	else:
		_pressure_memory = maxf(0.0, _pressure_memory - _decision_interval)
	_is_under_pressure = _pressure_memory > 0.0


func _update_age_up_reserve() -> void:
	_timed_age_up_reserve_active = false
	# An economy hit is recovered with normal paid workers before optional ages.
	if _needs_compact_worker_recovery():
		_saving_for_age_up = false
		return
	var age: int = GameManager.get_player_age(player_id)
	if age >= 2 and _get_compact_missing_role_building() >= 0:
		_saving_for_age_up = false
		return
	if age >= GameManager.MAX_AGE:
		_saving_for_age_up = false
		return

	var target_age: int = age + 1
	var cost: Dictionary = GameManager.get_age_up_cost(player_id, target_age)
	if cost.is_empty():
		_saving_for_age_up = false
		return

	var resources: Dictionary = ResourceManager.get_all_resources(player_id)
	var completion: float = _resource_completion_ratio(resources, cost)
	var reserve_threshold: float = AGE_UP_RESERVE_THRESHOLDS.get(difficulty, 0.62)
	if target_age == 3 and _uses_strategy_opening() and not _is_under_pressure:
		match get_opening_strategy():
			"castle_priority": reserve_threshold = 0.48
			"feudal_pressure": reserve_threshold = 0.85
			"two_tc_boom": reserve_threshold = 0.80 if _town_center_count < 2 else 0.60
	var target_time: float = _get_age_up_target_time(target_age)
	if target_age == 2 and _game_time >= target_time - 45.0:
		reserve_threshold = maxf(0.45, reserve_threshold - 0.18)
	if _is_under_pressure:
		reserve_threshold += 0.08

	var military_count: int = _get_military_units().size()
	var military_gate: int = _get_min_military_for_age_up(target_age)
	if _is_under_pressure:
		military_gate += 1
	if target_age == 3 and _uses_strategy_opening() and get_opening_strategy() == "castle_priority" and not _is_under_pressure:
		military_gate = mini(military_gate, 3)
	if target_age == 2 and _game_time >= target_time:
		military_gate = maxi(0, military_gate - 1)
	var saving_lead: float = float(AGE_UP_SAVING_LEAD_TIMES.get(difficulty, 95.0))
	if _uses_compact_population_policy():
		# A small economy must establish a fighting force before an early reserve
		# freezes production; its reduced age transaction needs a shorter runway.
		saving_lead = minf(saving_lead, 75.0)
	if not _uses_compact_population_policy():
		# Round 2 E: a short runway before each click time (Castle included).
		saving_lead = float((AGE_UP_SAVING_LEAD_TIMES_E if target_age == 2 else CASTLE_SAVING_LEAD_TIMES).get(difficulty, 60.0))
	var timed_reserve: bool = (
		(target_age == 2 or not _uses_compact_population_policy())
		and not _is_under_pressure
		and _game_time >= target_time - saving_lead
	)
	if timed_reserve and _uses_compact_population_policy():
		# At least one real attack packet must exist before age saving freezes
		# military production. The recon Scout occupies its own population slot.
		timed_reserve = military_count + _count_queued_military_units() >= _get_attack_threshold() + 1
	if timed_reserve:
		# The target time is a real policy boundary, not a resource bonus. Start
		# preserving earned food/gold early enough that production cannot spend each
		# deposit before the completion-ratio latch ever activates.
		_saving_for_age_up = true
		_timed_age_up_reserve_active = true
		return
	_saving_for_age_up = completion >= reserve_threshold and military_count >= military_gate


# ═════════════════════════════════════════════════════════════════════════
#  VILLAGER PRODUCTION
# ═════════════════════════════════════════════════════════════════════════

func _check_villager_production() -> void:
	var villagers: Array = _get_villagers()
	var target: int = _get_target_villager_count()
	var queued_villagers: int = _count_queued_unit(UnitData.UnitType.VILLAGER)
	for unit: Variant in _my_units:
		# Sheltering villagers still count toward the workforce target.
		if is_instance_valid(unit) and unit is Villager and (unit as UnitBase).current_state == UnitBase.State.GARRISONED:
			queued_villagers += 1
	if _should_pause_villager_production_for_age_up(villagers.size(), queued_villagers):
		return

	if villagers.size() + queued_villagers >= target:
		return

	var villager_pop_cost: int = int(UnitData.UNITS[UnitData.UnitType.VILLAGER].get("pop_cost", 1))
	var cost: Dictionary = UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, player_id)
	if _uses_compact_population_policy():
		# Check pop room
		if not GameManager.can_reserve_population(player_id, villager_pop_cost):
			return  # Need houses first
		# Find the least busy Town Center to train from.
		var tc: Node = _find_trainable_building_of_type(BuildingData.BuildingType.TOWN_CENTER)
		if tc == null:
			return
		if ResourceManager.can_afford(player_id, cost):
			ai_wants_to_train.emit(tc, UnitData.UnitType.VILLAGER)
		return
	# Round 2 E: continuous production. Every active Town Center keeps one
	# Villager training and at most one waiting, so none sits idle between
	# decisions and the bank is not tied up in long queues.
	var missing: int = target - villagers.size() - queued_villagers
	for entry: Variant in _get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER):
		if missing <= 0:
			return
		var town_center: BuildingBase = entry as BuildingBase
		if not is_instance_valid(town_center) or town_center.state != BuildingBase.State.ACTIVE:
			continue
		var queue: Node = town_center.get_production_queue()
		if queue == null or int(queue.get_queue_size()) >= 2:
			continue
		if not GameManager.can_reserve_population(player_id, villager_pop_cost):
			return  # Need houses first
		if not ResourceManager.can_afford(player_id, cost):
			return
		ai_wants_to_train.emit(town_center, UnitData.UnitType.VILLAGER)
		missing -= 1


func _should_pause_villager_production_for_age_up(
	villager_count: int,
	queued_villagers: int
) -> bool:
	var current_age: int = GameManager.get_player_age(player_id)
	if not _saving_for_age_up or current_age >= GameManager.MAX_AGE:
		return false
	var minimum_for_next_age: int = _get_min_villagers_for_age_up(current_age + 1)
	if _is_under_pressure:
		minimum_for_next_age += 1
	if not _uses_compact_population_policy():
		# Round 2 E: villagers keep coming while the age is saved for; only an
		# overdue click that is short of food pauses the Town Centers.
		if _game_time < _get_age_up_target_time(current_age + 1):
			return false
		var age_food: int = int(GameManager.get_age_up_cost(player_id, current_age + 1).get("food", 0))
		if ResourceManager.get_resource(player_id, "food") >= age_food:
			return false
	return villager_count + queued_villagers >= minimum_for_next_age


# ═════════════════════════════════════════════════════════════════════════
#  HOUSE CHECK — build if population is close to cap
# ═════════════════════════════════════════════════════════════════════════

func _check_house_need() -> void:
	var player_data: Dictionary = GameManager.players.get(player_id, {})
	var pop: int = GameManager.get_committed_population(player_id)
	var cap: int = player_data.get("population_cap", 5)
	if cap >= GameManager.get_player_population_limit(player_id):
		return
	if (
		_uses_compact_population_policy()
		and _timed_age_up_reserve_active
		and not _is_under_pressure
		and GameManager.get_player_age(player_id) <= 1
		and _needs_feudal_wood_infrastructure()
	):
		var feudal_floor_capacity: int = (
			_get_min_villagers_for_age_up(2)
			+ _get_min_military_for_age_up(2)
		)
		# The opening House provides exactly enough room for the declared Medium
		# floor. Suppress the proactive two-slot buffer while critical paid Farms or
		# Barracks still need wood; a genuinely insufficient cap still builds now.
		if cap >= feudal_floor_capacity and pop <= feudal_floor_capacity:
			return

	if not _uses_compact_population_policy():
		# Round 2 E: several Town Centers and barracks fill a 10-body House in
		# well under a minute. Look ahead by the production that can start before
		# a House finishes, and let a big economy raise two at once.
		var producers: int = 0
		for entry: Variant in _my_buildings:
			if is_instance_valid(entry) and entry is BuildingBase and (entry as BuildingBase).state == BuildingBase.State.ACTIVE and not (entry as BuildingBase).trainable_units.is_empty():
				producers += 1
		var lookahead: int = 3 + 2 * producers
		if pop < cap - lookahead:
			return
		var building_houses: int = 0
		for entry: Variant in _get_buildings_of_type(BuildingData.BuildingType.HOUSE):
			if is_instance_valid(entry) and (entry as BuildingBase).state == BuildingBase.State.CONSTRUCTING:
				building_houses += 1
		if building_houses >= (1 if producers <= 2 else 2):
			return
	else:
		# Build a house when within 2 pop of cap
		if pop < cap - 2:
			return
		if _house_count >= 12:
			return
		# Population capacity is not granted until construction completes. Without
		# this pending-state gate, the corrected real-time construction duration
		# causes a new House request every decision tick until the first one finishes.
		if _has_building_under_construction(BuildingData.BuildingType.HOUSE):
			return

	var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, player_id)
	if ResourceManager.can_afford(player_id, cost):
		var pos: Vector2i = _find_build_location(BuildingData.BuildingType.HOUSE)
		if pos != Vector2i(-1, -1):
			ai_wants_to_build.emit(BuildingData.BuildingType.HOUSE, pos, false)


# ═════════════════════════════════════════════════════════════════════════
#  IDLE VILLAGER ASSIGNMENT
# ═════════════════════════════════════════════════════════════════════════

func _assign_idle_villagers() -> void:
	_refresh_economy_exploration()
	# Release invalid search ownership at the policy boundary. Snapshot queries
	# only observe the reference and cannot change the next allocation decision.
	if _get_active_wood_search_worker() == null:
		_economy_wood_search_worker = null
	var idle: Array = _get_idle_villagers()
	if idle.is_empty():
		return

	# Figure out current resource ratios vs desired.
	var resources: Dictionary = ResourceManager.get_all_resources(player_id)
	var counts: Dictionary = _get_economy_work_counts()
	# One worker may look for missing Wood while the rest retain productive jobs.
	# Count that moving worker as committed labor so an idle batch cannot turn
	# every spare worker into an explorer for the same deficit.
	if _get_active_wood_search_worker() != null:
		counts["wood"] = int(counts["wood"]) + 1
	var assignable_workers: int = int(counts["food"]) + int(counts["wood"]) + int(counts["gold"])
	for villager in idle:
		if not _is_worker_retreating(villager) and int(villager.get("carried_amount")) == 0:
			assignable_workers += 1
	var targets: Dictionary = _get_economy_worker_targets(assignable_workers, resources)

	# Assign each idle villager to the most needed currently visible resource.
	# If vision contains no valid target, revisit a position-only fair sighting or
	# advance a finite deterministic search sweep instead of idling at the base.
	for villager in idle:
		if _is_worker_retreating(villager):
			continue
		# Recompute labor gaps after every accepted assignment. A batch of idle
		# survivors must not all take the same bank-priority job and starve wood.
		var priority: Array = _get_economy_resource_priority(resources)
		var bank_priority: Array = priority.duplicate()
		priority.sort_custom(func(a: String, b: String) -> bool:
			var a_gap: int = int(targets.get(a, 0)) - int(counts.get(a, 0))
			var b_gap: int = int(targets.get(b, 0)) - int(counts.get(b, 0))
			return a_gap > b_gap if a_gap != b_gap else bank_priority.find(a) < bank_priority.find(b)
		)
		# IDLE is not synonymous with empty-handed: canceled construction and a
		# failed route can leave a partial load. Return that exact cargo before any
		# cross-resource gather or geometry-only exploration command can supersede it.
		if int(villager.get("carried_amount")) > 0:
			if (
				villager.has_method("command_return_resources")
				and bool(villager.call("command_return_resources"))
			):
				_last_economy_action = "return_%s" % str(
					villager.get("carried_resource_type")
				)
			continue
		var assigned: bool = false
		for res_type in priority:
			if res_type == "gold" and int(targets.gold) == 0:
				continue
			var resource_node: Node2D = _find_resource_for_villager(res_type, villager)
			if resource_node != null and _assign_villager_to_resource(villager, resource_node):
				_remember_resource_sighting(res_type, resource_node.global_position)
				_economy_resource_assignments += 1
				_last_economy_action = "gather_%s" % res_type
				counts[res_type] = int(counts.get(res_type, 0)) + 1
				assigned = true
				break
			if (
				res_type == "wood"
				and int(counts["wood"]) < int(targets.get("wood", 0))
				and _get_active_wood_search_worker() == null
				and _try_order_economy_search(villager, ["wood"])
			):
				_economy_wood_search_worker = weakref(villager)
				_economy_wood_search_orders_issued += 1
				counts["wood"] = int(counts["wood"]) + 1
				assigned = true
				break
		if assigned:
			continue

		if _try_order_economy_search(villager, priority):
			continue

		# With no available lead or while this worker waits for a bounded route
		# retry, keep it safe at home. Unrevealed leads remain available to others.
		villager.command_move(_base_position)
		_last_economy_action = "sweep_complete" if _economy_exploration_revealed.size() >= _economy_exploration_waypoints.size() else "search_wait"


func _get_active_wood_search_worker() -> UnitBase:
	if _economy_wood_search_worker == null:
		return null
	var worker: UnitBase = _economy_wood_search_worker.get_ref() as UnitBase
	if (
		worker == null
		or worker.current_state != UnitBase.State.MOVING
		or int(worker.get("carried_amount")) > 0
		or _is_worker_retreating(worker)
	):
		return null
	return worker


func _try_order_economy_search(villager: UnitBase, priority: Array) -> bool:
	if (
		villager.current_state != UnitBase.State.IDLE
		or int(villager.get("carried_amount")) > 0
		or _is_worker_retreating(villager)
	):
		return false
	var threats: Array = _get_visible_worker_threats()
	var memory_target: Dictionary = _find_resource_memory_target(priority, villager.global_position)
	if not memory_target.is_empty():
		var remembered_position: Vector2 = memory_target.get("position", _base_position) as Vector2
		if not _is_worker_position_exposed(remembered_position, threats):
			villager.command_move(remembered_position)
			if villager.current_state != UnitBase.State.MOVING:
				return false
			# One accepted attempt consumes this position-only lead. Route failure
			# need not reveal the hidden tile, so visibility alone cannot retire it.
			# Another legal resource sighting may remember the position again.
			var resource_type: String = str(memory_target["resource_type"])
			var tile: Vector2i = memory_target["tile"] as Vector2i
			var memories: Array = _resource_memory.get(resource_type, []) as Array
			for index: int in range(memories.size() - 1, -1, -1):
				if ((memories[index] as Dictionary).get("tile", Vector2i(-1, -1)) as Vector2i) == tile:
					memories.remove_at(index)
			_economy_memory_revisit_orders_issued += 1
			_last_economy_action = "revisit_%s" % resource_type
			return true
	# A trapped worker must not consume the shared search plan. Check a bounded
	# number of normal movement routes and reserve only accepted orders; current
	# vision, never issuing an order, is what completes a geometry waypoint.
	var worker_id: int = villager.get_instance_id()
	if _game_time < float(_economy_exploration_retry_after.get(worker_id, -INF)):
		return false
	for _attempt: int in range(ECONOMY_EXPLORATION_ROUTE_CHECKS_PER_WORKER):
		var exploration_target: Dictionary = _take_next_economy_exploration_target()
		if exploration_target.is_empty():
			break
		var position: Vector2 = exploration_target["position"] as Vector2
		if _is_worker_position_exposed(position, threats):
			continue
		var route := PackedVector2Array([position])
		if game_map != null and game_map.has_method("get_navigation_world_path"):
			_economy_exploration_route_checks += 1
			route = game_map.call("get_navigation_world_path", villager.global_position, position) as PackedVector2Array
		if route.is_empty():
			continue
		villager.command_move_path(route)
		if villager.current_state != UnitBase.State.MOVING:
			continue
		_economy_exploration_workers[int(exploration_target["index"])] = {
			"worker": weakref(villager), "endpoint": route[route.size() - 1],
		}
		_economy_exploration_orders_issued += 1
		_last_economy_action = "explore"
		return true
	_economy_exploration_retry_after[worker_id] = _game_time + ECONOMY_EXPLORATION_RETRY_SECONDS
	return false


func _get_economy_resource_priority(resources: Dictionary) -> Array:
	var priority: Array = ["food", "wood", "gold"]
	if _needs_compact_worker_recovery():
		return ["food", "wood", "gold"]
	var scores: Dictionary = {}
	var age: int = GameManager.get_player_age(player_id)
	if _saving_for_age_up and age == 1:
		# During the timed Feudal reserve, direct labor toward the two resources
		# the real transaction consumes. Wood remains a fallback after both gaps.
		for resource_type in ["food", "gold"]:
			var needed: float = float(GameManager.get_age_up_cost(player_id, 2).get(resource_type, 0))
			var current: float = float(resources.get(resource_type, 0))
			scores[resource_type] = maxf(0.0, needed - current) / maxf(1.0, needed)
		# Until all paid Feudal farm transactions are funded, visible wood is the
		# only feasible route back to food when natural nodes are exhausted. Keep
		# this priority aligned with _get_economy_worker_targets().
		scores["wood"] = (
			2.0
			if _timed_age_up_reserve_active and _needs_feudal_wood_infrastructure()
			else -1.0
		)
	else:
		var total: float = float(
			resources.get("food", 0)
			+ resources.get("wood", 0)
			+ resources.get("gold", 0)
		)
		total = maxf(1.0, total)
		var target_ratio: Dictionary = _get_target_resource_ratio()
		for resource_type in priority:
			var current_ratio: float = float(resources.get(resource_type, 0)) / total
			scores[resource_type] = float(target_ratio.get(resource_type, 0.0)) - current_ratio
		if not _uses_compact_population_policy() and age >= 2 and int(resources.get("gold", 0)) >= _get_gold_bank_target():
			scores.gold = -1.0
	priority.sort_custom(func(a: String, b: String) -> bool:
		var a_score: float = float(scores.get(a, 0.0))
		var b_score: float = float(scores.get(b, 0.0))
		if not is_equal_approx(a_score, b_score):
			return a_score > b_score
		return ["food", "gold", "wood"].find(a) < ["food", "gold", "wood"].find(b)
	)
	return priority


func _rebalance_gathering_villagers() -> void:
	## Rebalancing is deliberately rate-limited to one gatherer. Loaded donors
	## retask immediately while preserving their cargo; unavailable destinations
	## remain pending until a reachable visible source can be assigned.
	_service_pending_economy_rebalance()
	if _pending_economy_rebalance_type != "":
		return
	var rapid_feudal_correction: bool = (
		_timed_age_up_reserve_active
		and not _is_under_pressure
		and GameManager.get_player_age(player_id) <= 1
	)
	var rapid_role_correction: bool = _get_compact_missing_role_building() >= 0
	var rapid_recovery_correction: bool = _needs_compact_worker_recovery()
	var rapid_correction: bool = rapid_feudal_correction or rapid_role_correction or rapid_recovery_correction
	if not rapid_correction and _game_time < _next_economy_rebalance_time:
		return
	if not rapid_correction:
		# Round 2 E: one donor per interval cannot steer forty workers; the
		# interval shrinks as the workforce grows (never below 3 s).
		var workforce_scale: float = maxf(1.0, float(_get_villagers().size()) / 8.0)
		_next_economy_rebalance_time = _game_time + maxf(3.0, float(
			ECONOMY_REBALANCE_INTERVALS.get(difficulty, 28.0)
		) / workforce_scale)
	# A parked or temporarily unassignable idle worker cannot fill this deficit.
	# Do not let it block the existing one-donor, visible-target correction for
	# the productive workforce (for example 14 Food / 1 Wood late in a match).

	var counts: Dictionary = _get_economy_work_counts()
	var active_economy_workers: int = int(counts["food"]) + int(counts["wood"]) + int(counts["gold"])
	if active_economy_workers < 2:
		return

	var resources: Dictionary = ResourceManager.get_all_resources(player_id)
	var priority: Array = _get_economy_resource_priority(resources)
	var worker_targets: Dictionary = _get_economy_worker_targets(active_economy_workers, resources)
	var preferred_type: String = ""
	for resource_type_variant: Variant in priority:
		var resource_type: String = str(resource_type_variant)
		if int(counts.get(resource_type, 0)) < int(worker_targets.get(resource_type, 0)):
			preferred_type = resource_type
			break
	if preferred_type == "":
		return

	var donor_type: String = ""
	var donor_overage: int = 0
	for resource_type in ["food", "wood", "gold"]:
		if resource_type == preferred_type:
			continue
		var overage: int = (
			int(counts.get(resource_type, 0))
			- int(worker_targets.get(resource_type, 0))
		)
		if overage > donor_overage:
			donor_overage = overage
			donor_type = resource_type
	if donor_type == "":
		return

	_pending_economy_rebalance_type = preferred_type
	_pending_economy_rebalance_from_type = donor_type
	_pending_economy_rebalance_deadline = _game_time + ECONOMY_REBALANCE_RETRY_SECONDS
	_service_pending_economy_rebalance()


func _get_economy_worker_targets(worker_count: int, resources: Dictionary) -> Dictionary:
	if worker_count <= 0:
		return {"food": 0, "wood": 0, "gold": 0}
	if _needs_compact_worker_recovery():
		# One scarce food deposit must grow the workforce rather than get spent by
		# repeated low-food Archer queues. Existing gold can fund the recovery.
		var recovery_wood: int = 1 if worker_count >= 3 else 0
		return {"food": worker_count - recovery_wood, "wood": recovery_wood, "gold": 0}
	var age: int = GameManager.get_player_age(player_id)
	# Round 2 E2: at the large scale the Castle save uses the ordinary ratios and
	# bank rebalancing; the proportional split put 21 of 30 workers on gold for
	# a 53-gold shortfall and starved the army (telemetry trace, Mongols).
	if _saving_for_age_up and (age == 1 or _uses_compact_population_policy() or (_uses_strategy_opening() and age == 1)):
		var age_cost: Dictionary = GameManager.get_age_up_cost(player_id, age + 1)
		# Keep one worker on wood for houses/dropoff infrastructure, then allocate
		# every other worker in proportion to the *remaining* real Feudal cost.
		# Once gold reaches 200 its target becomes zero, preventing the observed
		# 598-gold overshoot while food remained just short of 400.
		var wood_target: int = 1 if worker_count >= 3 else 0
		if not _uses_compact_population_policy():
			# Round 2 E: Houses, Farms and camps keep needing wood while saving.
			wood_target = maxi(wood_target, roundi(float(worker_count) * 0.3))
		if _timed_age_up_reserve_active and _needs_feudal_wood_infrastructure():
			# The opening farm is a normal paid building, but finite natural food can
			# still run out. Preserve enough wood labor until all three paid Farms and
			# the first Barracks foundation exist, then release it to the age resources.
			wood_target = mini(
				worker_count,
				maxi(2, ceili(float(worker_count) * FEUDAL_FARM_WOOD_WORKER_RATIO))
			)
		var reserve_workers: int = worker_count - wood_target
		var food_remaining: int = maxi(
			0,
			int(age_cost.get("food", 0)) - int(resources.get("food", 0))
		)
		var gold_remaining: int = maxi(
			0,
			int(age_cost.get("gold", 0)) - int(resources.get("gold", 0))
		)
		var total_remaining: int = food_remaining + gold_remaining
		if total_remaining > 0:
			var food_target: int = roundi(
				float(reserve_workers) * float(food_remaining) / float(total_remaining)
			)
			if food_remaining > 0:
				food_target = maxi(1, food_target)
			if gold_remaining > 0 and reserve_workers > 1:
				food_target = mini(reserve_workers - 1, food_target)
			food_target = clampi(food_target, 0, reserve_workers)
			return {
				"food": food_target,
				"wood": wood_target,
				"gold": reserve_workers - food_target,
			}
		# If the bank already covers the age transaction but a workforce/force gate
		# is still completing, extra food funds those fair unit queues while the
		# reserved gold remains untouched in the bank.
		return {
			"food": reserve_workers,
			"wood": wood_target,
			"gold": 0,
		}

	if _uses_compact_population_policy():
		# Paid worker/army queues spend food constantly. Keep a modest gold bank
		# for replacements, then move its labor back to food instead of floating
		# hundreds of gold while a ten-worker army waits for every food deposit.
		var wood_workers: int = maxi(1, roundi(float(worker_count) * 0.30))
		if age >= 2 and _get_compact_missing_role_building() >= 0:
			wood_workers = maxi(wood_workers, ceili(float(worker_count) * 0.45))
		if int(resources.get("wood", 0)) >= 250:
			wood_workers = 1
		var gold_workers: int = maxi(1, roundi(float(worker_count) * 0.15))
		var gold_bank_target: int = GameManager.get_player_population_limit(player_id) * 4
		if _needs_compact_siege_purchase():
			# A 20-pop gold buffer of 80 cannot fund the shared 100-gold siege
			# cost. Bank the workshop plus one engine, then return labor to food.
			gold_bank_target = maxi(gold_bank_target, 100 + (100 if _siege_workshop_count == 0 else 0))
		if int(resources.get("gold", 0)) >= gold_bank_target:
			gold_workers = 0
		return {"food": maxi(0, worker_count - wood_workers - gold_workers), "wood": wood_workers, "gold": gold_workers}
	var ratios: Dictionary = _get_target_resource_ratio()
	var food_target: int = roundi(float(worker_count) * float(ratios.get("food", 0.0)))
	var wood_target: int = roundi(float(worker_count) * float(ratios.get("wood", 0.0)))
	food_target = clampi(food_target, 0, worker_count)
	wood_target = clampi(wood_target, 0, worker_count - food_target)
	var gold_target: int = worker_count - food_target - wood_target
	if age >= 2 and int(resources.get("gold", 0)) >= _get_gold_bank_target():
		# Mature armies spend food and wood; a percentage-based gold workforce
		# previously hoarded thousands while every military queue waited for wood.
		if int(resources.get("wood", 0)) < 350:
			wood_target += gold_target
		else:
			food_target += gold_target
		gold_target = 0
	if not _uses_compact_population_policy():
		# Round 2 E: shift labor from a resource piling up in the bank to one
		# that is running dry (food floods while wood starves at this scale).
		var targets: Dictionary = {"food": food_target, "wood": wood_target, "gold": gold_target}
		var rich: String = ""
		var poor: String = ""
		for resource_type: String in ["food", "wood", "gold"]:
			var banked: int = int(resources.get(resource_type, 0))
			# Round 2 E2: earlier and firmer (telemetry: food and gold banked in the
			# thousands while wood sat at zero and blocked siege and production).
			if banked >= 400 and (rich == "" or banked > int(resources.get(rich, 0))):
				rich = resource_type
			if banked < 200 and (poor == "" or banked < int(resources.get(poor, 0))):
				poor = resource_type
		if rich != "" and poor != "" and rich != poor:
			var share: float = 0.5 if int(resources.get(rich, 0)) >= 900 else 0.3
			var moved: int = mini(int(targets[rich]) - 1, maxi(1, roundi(float(targets[rich]) * share)))
			if moved > 0:
				targets[rich] = int(targets[rich]) - moved
				targets[poor] = int(targets[poor]) + moved
		return targets
	return {
		"food": food_target,
		"wood": wood_target,
		"gold": gold_target,
	}


func _get_gold_bank_target() -> int:
	# Upcoming paid progression plus a small, explicit replacement reserve.
	var age: int = GameManager.get_player_age(player_id)
	var target: int = int(SCOUT_TARGETS.get(difficulty, 1)) * int(UnitData.get_unit_cost(UnitData.UnitType.SCOUT, player_id).gold) * 2
	if age < GameManager.MAX_AGE:
		target += int(GameManager.get_age_up_cost(player_id, age + 1).get("gold", 0))
	if age >= 3:
		target += int(UnitData.get_unit_cost(UnitData.UnitType.SIEGE, player_id).gold) * 2
		if _siege_workshop_count == 0: target += int(BuildingData.get_building_cost(BuildingData.BuildingType.SIEGE_WORKSHOP, player_id).gold)
	for research: String in ["forging", "scale_mail"]:
		if not GameManager.has_research(player_id, research): target += int(TechData.get_research_definition(research).cost.get("gold", 0))
	# A recurring mixed force now spends gold, unlike the old all-wood army.
	if age >= 2:
		target += 2 * int(UnitData.get_unit_cost(UnitData.UnitType.ARCHER, player_id).get("gold", 0)) + int(UnitData.get_unit_cost(UnitData.UnitType.CAVALRY, player_id).get("gold", 0))
	return target


func _needs_feudal_wood_infrastructure() -> bool:
	return (
		_feudal_paid_farm_foundations < _get_feudal_farm_capacity_target()
		or _barracks_count < 1
	)


func _needs_compact_worker_recovery() -> bool:
	if not _uses_compact_population_policy() or _game_time < 90.0:
		return false
	var recovery_floor: int = maxi(2, ceili(float(_get_target_villager_count()) * 0.60))
	# Paid pending workers cannot gather or defend themselves yet. Preserve the
	# recovery policy until real completions restore this live workforce floor.
	return _get_villagers().size() < recovery_floor


func _is_worker_retreating(villager: UnitBase) -> bool:
	return villager.has_method("is_retreating") and bool(villager.call("is_retreating"))


func _get_economy_work_counts() -> Dictionary:
	var counts: Dictionary = {"food": 0, "wood": 0, "gold": 0}
	for villager: UnitBase in _get_villagers():
		if _is_worker_retreating(villager):
			continue
		if villager.has_method("get_economy_task"):
			var task: String = str(villager.call("get_economy_task"))
			if counts.has(task):
				counts[task] = int(counts[task]) + 1
			continue
		var state: int = int(villager.get("current_state"))
		if state == UnitBase.State.BUILDING:
			continue
		var active_gather: bool = villager.has_method("has_active_gather_order") and bool(villager.call("has_active_gather_order"))
		var returning: bool = villager.has_method("is_returning_resources") and bool(villager.call("is_returning_resources"))
		if state != UnitBase.State.GATHERING and not active_gather and not returning:
			continue
		var resource_type: String = str(villager.get("carried_resource_type"))
		var pending_type: String = str(villager.get("_pending_gather_resource_type"))
		if counts.has(pending_type):
			resource_type = pending_type
		if counts.has(resource_type):
			counts[resource_type] = int(counts[resource_type]) + 1
	return counts


func _get_compact_missing_role_building() -> int:
	if not _uses_compact_population_policy() or GameManager.get_player_age(player_id) < 2:
		return -1
	# An observed ranged army makes the Stable the urgent unlock. Hidden enemy
	# composition never enters this choice, just as it never enters unit ranking.
	if _stable_count == 0:
		for enemy in _get_visible_enemies():
			if enemy.unit_type == UnitData.UnitType.ARCHER:
				return BuildingData.BuildingType.STABLE
	if _archery_range_count == 0:
		return BuildingData.BuildingType.ARCHERY_RANGE
	if _stable_count == 0:
		return BuildingData.BuildingType.STABLE
	return -1


func _service_pending_economy_rebalance() -> void:
	if _pending_economy_rebalance_type == "":
		return
	if _game_time > _pending_economy_rebalance_deadline:
		_clear_pending_economy_rebalance()
		return
	var candidates: Array = []
	for villager in _get_villagers():
		if _is_worker_retreating(villager):
			continue
		# BUILDING workers and MOVING dropoff workers are never interrupted. A loaded
		# GATHERING donor is safe because command_gather preserves its old cargo
		# independently while activating the requested resource type.
		if int(villager.get("current_state")) != UnitBase.State.GATHERING:
			continue
		if str(villager.get("carried_resource_type")) != _pending_economy_rebalance_from_type:
			continue
		candidates.append(villager)
	if candidates.is_empty():
		return
	candidates.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		var a_cargo: int = int(a.get("carried_amount"))
		var b_cargo: int = int(b.get("carried_amount"))
		if a_cargo != b_cargo:
			return a_cargo < b_cargo
		return a.get_instance_id() < b.get_instance_id()
	)
	var preferred_type: String = _pending_economy_rebalance_type
	for candidate_variant: Variant in candidates:
		var chosen: UnitBase = candidate_variant as UnitBase
		# Only a direct current-visible, route-checked target may retask a loaded
		# donor. With no such target the request remains pending; memory/exploration
		# movement would strand or overwrite cargo and is intentionally forbidden.
		var resource_node: Node2D = _find_resource_for_villager(preferred_type, chosen)
		if resource_node == null or not _assign_villager_to_resource(chosen, resource_node):
			continue
		_remember_resource_sighting(preferred_type, resource_node.global_position)
		_economy_resource_assignments += 1
		_economy_rebalance_orders_issued += 1
		_last_economy_action = "rebalance_%s" % preferred_type
		_clear_pending_economy_rebalance()
		return


func _clear_pending_economy_rebalance() -> void:
	_pending_economy_rebalance_type = ""
	_pending_economy_rebalance_from_type = ""
	_pending_economy_rebalance_deadline = -INF


# ═════════════════════════════════════════════════════════════════════════
#  BUILDING CONSTRUCTION
# ═════════════════════════════════════════════════════════════════════════

func _check_building_construction() -> void:
	var age: int = GameManager.get_player_age(player_id)
	# One paid Farm secures food continuity, but the first Barracks is the hard
	# prerequisite for the declared military liveness floor. Before that force
	# floor is committed, do not let Farm 2 (or a cheaper support building) spend
	# the 120-wood Barracks bank.
	# Foundations are registered immediately, so _barracks_count also closes this
	# gate while the first Barracks is still under construction.
	var committed_military: int = _get_military_units().size() + _count_queued_military_units()
	var timed_force_floor_met: bool = (
		_timed_age_up_reserve_active
		and committed_military >= _get_min_military_for_age_up(2)
	)
	if (
		age <= 1
		and _farm_count >= 1
		and _barracks_count == 0
		and not timed_force_floor_met
	):
		if int(_rebuild_requests.get(BuildingData.BuildingType.BARRACKS, 0)) > 0:
			return
		var barracks_cost: Dictionary = BuildingData.get_building_cost(
			BuildingData.BuildingType.BARRACKS, player_id
		)
		if not ResourceManager.can_afford(player_id, barracks_cost):
			return
		var barracks_position: Vector2i = _find_build_location(
			BuildingData.BuildingType.BARRACKS
		)
		if barracks_position != Vector2i(-1, -1):
			ai_wants_to_build.emit(
				BuildingData.BuildingType.BARRACKS,
				barracks_position,
				false
			)
		return
	var target_counts: Dictionary = _get_target_building_counts(age)
	var build_order: Array = _get_build_order(age)

	for b_type in build_order:
		if _needs_compact_worker_recovery() and not _is_recovery_building(b_type):
			continue
		var b_stats: Dictionary = BuildingData.get_building_stats(b_type)
		var req_age: int = b_stats.get("age_required", 0)
		if age < req_age:
			continue

		var max_count: int = target_counts.get(b_type, 0)
		if max_count <= 0:
			continue

		var current_count: int = _get_building_count(b_type)
		if current_count >= max_count:
			continue
		# A loss already owned by the rebuild ledger must not also be satisfied by
		# the normal target loop while its replacement foundation is constructing.
		if int(_rebuild_requests.get(b_type, 0)) > 0:
			continue

		if _saving_for_age_up and not _is_essential_building_while_saving(b_type) and not _respects_age_reserve(BuildingData.get_building_cost(b_type, player_id)):
			continue

		var cost: Dictionary = BuildingData.get_building_cost(b_type, player_id)
		if b_type not in [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.RESOURCE_CAMP] and not _allows_trade_capital_spend(cost):
			continue
		if not ResourceManager.can_afford(player_id, cost):
			if b_type == BuildingData.BuildingType.TOWN_CENTER and (not _get_boom_reserve_cost().is_empty() or not _uses_compact_population_policy()): return
			if not _uses_compact_population_policy() and age >= 2 and _farm_count >= 3 and current_count == 0 and b_type in [BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.SIEGE_WORKSHOP]:
				return  # Round 2 E2: bank wood for the missing line before more Farms.
			if b_type == _get_compact_missing_role_building() and _farm_count > 0:
				# Preserve the second troop-role unlock. An active paid Farm keeps
				# food flowing while wood banks; if the last Farm is destroyed, its normal
				# paid replacement is still allowed below instead of starving workers.
				return
			# After the first paid Farm, preserve wood for the one Age-I military
			# production unlock. Otherwise an affordable camp later in the order
			# can repeatedly consume the 120-wood Barracks reserve.
			if (
				age <= 1
				and b_type == BuildingData.BuildingType.BARRACKS
				and current_count == 0
				and _farm_count > 0
			):
				return
			continue

		var pos: Vector2i = _find_build_location(b_type)
		if pos == Vector2i(-1, -1):
			continue

		ai_wants_to_build.emit(b_type, pos, false)
		return  # Only build one thing per tick to stay responsive


func _check_trade_economy() -> void:
	# Invest before the bank is empty. Normal Main transactions still pay every
	# foundation and recruit; this policy never grants income or reveals terrain.
	# Round 2 E: the bigger economy has ample gold; caravans are a late option.
	var earliest: float = 0.0 if _uses_strategy_opening() and _uses_compact_population_policy() else 600.0
	if _game_time < maxf(earliest, _next_trade_decision) or GameManager.get_player_age(player_id) < 2:
		return
	_next_trade_decision = _game_time + 20.0
	_trade_capital.clear()
	_trade_capital_until = 0.0
	if _is_under_pressure or _needs_compact_worker_recovery() or game_map == null:
		return
	if _get_villagers().size() < 5: return
	if not game_map.has_method("get_building_dropoff_world_path"): return
	var gold: int = ResourceManager.get_resource(player_id, "gold")
	if gold >= maxi(80, floori(float(_get_gold_bank_target()) * 0.75)):
		return
	var tc: BuildingBase = _find_building_of_type(BuildingData.BuildingType.TOWN_CENTER) as BuildingBase
	if tc == null or tc.state != BuildingBase.State.ACTIVE:
		return
	if not GameManager.can_reserve_population(player_id, 2): return
	var threats: Array = _get_visible_worker_threats()
	var traders: Array[Trader] = []
	var committed: int = _count_queued_unit(UnitData.UnitType.TRADER)
	var delivered: int = 0
	for unit: Node in _my_units:
		if is_instance_valid(unit) and unit is Trader and unit.current_state != UnitBase.State.DEAD:
			traders.append(unit)
			delivered += unit.delivered_gold
			committed += 1
	# Let the first caravan prove its income before expanding. Two is enough
	# for replacement siege; scarce wood must not fund three speculative units.
	var target_traders: int = 2 if delivered > 0 and gold < 60 else 1
	if committed >= target_traders: return
	var posts: Array = _get_buildings_of_type(BuildingData.BuildingType.TRADE_POST)
	if posts.is_empty():
		if _has_productive_known_gold(tc): return
		var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.TRADE_POST, player_id)
		var footprint := Vector2i(2, 2)
		var directions: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
		# Eight candidates per interval; later intervals rotate around the base.
		for attempt: int in 8:
			var index: int = _trade_site_cursor % 32
			_trade_site_cursor += 1
			var anchor: Vector2i = _base_tile + directions[index % 8] * (16 + 4 * (index / 8))
			var tile: Vector2i = _find_build_location_near_tile(anchor, footprint, 1, 3)
			if tile == Vector2i(-1, -1): continue
			var position: Vector2 = _tile_to_world(tile)
			if position.distance_to(tc.global_position) < Trader.MIN_ROUTE_DISTANCE or _is_worker_position_exposed(position, threats): continue
			var route: PackedVector2Array = _get_prospective_trade_route(position)
			if not _trade_route_is_safe(route, threats): continue
			_trade_capital = {"wood": int(cost.wood) + int(UnitData.get_unit_cost(UnitData.UnitType.TRADER, player_id).wood), "gold": int(UnitData.get_unit_cost(UnitData.UnitType.TRADER, player_id).gold)}
			# A depleted gold bank cannot bootstrap trade. Protect incoming gold,
			# but do not strand usable army wood behind an unfunded caravan.
			if gold < int(_trade_capital.gold): _trade_capital.wood = 0
			_trade_capital_until = _game_time + 22.0
			if ResourceManager.can_afford(player_id, _trade_capital):
				ai_wants_to_build.emit(BuildingData.BuildingType.TRADE_POST, tile, false)
				if not _get_buildings_of_type(BuildingData.BuildingType.TRADE_POST).is_empty(): _trade_capital.wood = int(UnitData.get_unit_cost(UnitData.UnitType.TRADER, player_id).wood)
			return
		return
	var post: BuildingBase = posts[0] as BuildingBase
	if post.state == BuildingBase.State.DESTROYED or post.global_position.distance_to(tc.global_position) < Trader.MIN_ROUTE_DISTANCE:
		return
	var return_route: PackedVector2Array = _get_prospective_trade_route(post.global_position)
	if not _trade_route_is_safe(return_route, threats): return
	_trade_capital = UnitData.get_unit_cost(UnitData.UnitType.TRADER, player_id)
	if gold < int(_trade_capital.gold): _trade_capital.wood = 0
	_trade_capital_until = _game_time + 22.0
	if post.state != BuildingBase.State.ACTIVE: return
	for trader: Trader in traders:
		if not trader.trade_route_active: trader.command_trade(post)
	if ResourceManager.can_afford(player_id, _trade_capital):
		ai_wants_to_train.emit(post, UnitData.UnitType.TRADER)
		_trade_capital.clear()


func _allows_trade_capital_spend(cost: Dictionary) -> bool:
	if _trade_capital.is_empty() or _game_time >= _trade_capital_until or _is_under_pressure or _needs_compact_worker_recovery(): return true
	for resource: String in ["wood", "gold"]:
		if int(cost.get(resource, 0)) > 0 and ResourceManager.get_resource(player_id, resource) - int(cost.get(resource, 0)) < int(_trade_capital.get(resource, 0)):
			return false
	return true


func _trade_route_is_safe(route: PackedVector2Array, threats: Array) -> bool:
	if route.is_empty(): return false
	for threat: Node2D in threats:
		if not is_instance_valid(threat): continue
		for index: int in route.size():
			var nearest: Vector2 = route[index] if index == 0 else Geometry2D.get_closest_point_to_segment(threat.global_position, route[index - 1], route[index])
			if _is_worker_position_exposed(nearest, [threat]): return false
	return true


func _get_prospective_trade_route(position: Vector2) -> PackedVector2Array:
	# Match Trader's farthest reachable owned Town Center, including expansions.
	var best := PackedVector2Array()
	var longest: float = Trader.MIN_ROUTE_DISTANCE
	for building: Node in _get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER):
		if building.player_owner != player_id or building.state != BuildingBase.State.ACTIVE: continue
		var distance: float = position.distance_to(building.global_position)
		if distance < longest: continue
		var route: PackedVector2Array = game_map.get_building_dropoff_world_path(position, building.global_position, building.footprint, 36.0)
		if not route.is_empty():
			longest = distance
			best = route
	return best


func _has_productive_known_gold(tc: BuildingBase) -> bool:
	# Normal fog-aware lookup only. Hidden stock is neither enumerated nor read.
	var workers: Array = _get_villagers()
	for index: int in mini(3, workers.size()):
		var source: Node2D = _find_resource_for_villager("gold", workers[index])
		if not source is ResourceNode: continue
		if game_map.has_method("is_entity_visible_to_player") and not game_map.is_entity_visible_to_player(source, player_id): continue
		var haul: float = source.global_position.distance_to(tc.global_position)
		for building: Node in _my_buildings:
			if is_instance_valid(building) and building is BuildingBase and building.player_owner == player_id and building.state == BuildingBase.State.ACTIVE and building.is_drop_off_point("gold"):
				haul = minf(haul, source.global_position.distance_to(building.global_position))
		# About a minute of three miners' raw work leaves time to construct the
		# post, train and complete a first exposed trip before this pocket ends.
		var runway: int = 360 if _uses_strategy_opening() else 150
		if haul <= 600.0 and _visible_expansion_resources(source) >= runway:
			return true
	return false


func _check_rebuilding() -> bool:
	## Replaces infrastructure that was actually lost, even when the normal
	## phase target has since changed. Requests persist through low resources,
	## blocked placement, and construction of an earlier replacement.
	if _rebuild_requests.is_empty() or _get_villagers().is_empty():
		return false

	var age: int = GameManager.get_player_age(player_id)
	for building_type in REBUILD_PRIORITY:
		if _needs_compact_worker_recovery() and not _is_recovery_building(building_type):
			continue
		var replacements_owed: int = int(_rebuild_requests.get(building_type, 0))
		if replacements_owed <= 0:
			continue
		var stats: Dictionary = BuildingData.get_building_stats(building_type)
		if age < int(stats.get("age_required", 0)):
			continue
		if _has_building_under_construction(building_type):
			continue
		var cost: Dictionary = BuildingData.get_building_cost(building_type, player_id)
		if not ResourceManager.can_afford(player_id, cost):
			continue
		var build_position: Vector2i = _find_build_location(building_type)
		if build_position == Vector2i(-1, -1):
			continue

		# Consume before synchronous signal dispatch so Main can restore the
		# request if preflight, spending, spawning, or assignment fails.
		if replacements_owed <= 1:
			_rebuild_requests.erase(building_type)
		else:
			_rebuild_requests[building_type] = replacements_owed - 1
		ai_wants_to_build.emit(building_type, build_position, true)
		_last_strategy_decision = "rebuild_%s" % BuildingData.get_building_name(building_type).to_snake_case()
		return true
	return false


# ═════════════════════════════════════════════════════════════════════════
#  MILITARY PRODUCTION
# ═════════════════════════════════════════════════════════════════════════

func _check_military_production() -> void:
	var military_count: int = _get_military_units().size()
	var queued_military_count: int = _count_queued_military_units()
	if _needs_compact_worker_recovery():
		# The Town Center worker transaction runs first in this same decision.
		# Preserve one earned worker cost while food is below it; do not let a
		# cheaper troop repeatedly consume the bank before replacement is possible.
		var worker_cost: Dictionary = UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, player_id)
		if _find_building_of_type(BuildingData.BuildingType.TOWN_CENTER) != null and not ResourceManager.can_afford(player_id, worker_cost):
			return
	if _timed_age_up_reserve_active and not _is_under_pressure and _uses_compact_population_policy():
		var target_age: int = GameManager.get_player_age(player_id) + 1
		# Once the declared safety gate is met, military (including replacement
		# Scouts) must not consume every earned food deposit ahead of the age-up.
		# Queued units have already spent their resources and reserved population,
		# so they count toward the floor exactly like completed units.
		if military_count + queued_military_count >= _get_min_military_for_age_up(target_age):
			return
	elif _saving_for_age_up and not _is_under_pressure and military_count >= 2 and _uses_compact_population_policy():
		return

	# Scouts are maintained as a real production choice. Hard fields a second
	# scout for wider memory coverage; a lost scout can be replaced instead of
	# leaving the AI permanently blind behind a one-shot boolean latch.
	var scout_target: int = int(SCOUT_TARGETS.get(difficulty, 1))
	if _uses_compact_population_policy() and GameManager.get_player_population_limit(player_id) <= 30:
		scout_target = 1
	var living_scouts: int = _get_scouts().size()
	var queued_scouts: int = _count_queued_unit(UnitData.UnitType.SCOUT)
	if not _uses_compact_population_policy() and _game_time - _last_scout_order_time < SCOUT_REPLACEMENT_SECONDS:
		scout_target = 0  # Round 2 E: a lost scout is not replaced in a loop.
	if living_scouts + queued_scouts < scout_target:
		var tc: Node = _find_trainable_building_of_type(BuildingData.BuildingType.TOWN_CENTER)
		if tc:
			var scout_cost: Dictionary = UnitData.get_unit_cost(UnitData.UnitType.SCOUT, player_id)
			var scout_pop_cost: int = int(UnitData.UNITS[UnitData.UnitType.SCOUT].get("pop_cost", 1))
			if GameManager.can_reserve_population(player_id, scout_pop_cost) and ResourceManager.can_afford(player_id, scout_cost) and _allows_trade_capital_spend(scout_cost):
				ai_wants_to_train.emit(tc, UnitData.UnitType.SCOUT)
				_last_scout_order_time = _game_time
				return

	if not _has_easy_compact_fighter_room() and not _needs_compact_siege_purchase():
		return

	if _uses_compact_population_policy() and GameManager.get_player_age(player_id) <= 1 and not _is_under_pressure:
		if military_count + queued_military_count >= _get_attack_threshold() + 1:
			return
	if difficulty == Difficulty.EASY and not _uses_compact_population_policy() and not _is_under_pressure and military_count + queued_military_count >= EASY_ARMY_CAP:
		return  # Round 2 E: Easy stays beatable for a new player.
	var early_cap: int = 4 if difficulty == Difficulty.HARD and not _uses_compact_population_policy() else 3
	if GameManager.get_player_age(player_id) <= 1 and not _is_under_pressure and military_count >= early_cap:
		return  # In the Dark Age, cap military production

	var resources: Dictionary = ResourceManager.get_all_resources(player_id)
	var training_plan: Array = _get_military_training_plan(resources)
	var trains_allowed: int = 2 if _is_under_pressure else 1
	if not _uses_compact_population_policy():
		# Round 2 E: every production building may start a unit each decision.
		var producers: int = 0
		for building_type: int in [BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.SIEGE_WORKSHOP]:
			producers += _get_building_count(building_type)
		trains_allowed = maxi(trains_allowed, producers)
	var trains_done: int = 0

	for unit_type in training_plan:
		var building_type: int = _get_training_building_type_for_unit(unit_type)
		if building_type < 0:
			continue
		if (_uses_compact_population_policy() and (_get_fighting_units().size() >= 2 or not _is_under_pressure)) or (_uses_strategy_opening() and not _is_under_pressure and _get_fighting_units().size() >= 2):
			# A cheaper fallback must not spend each first 20 wood while the ranked
			# Archer needs 45, or every first 50 food while the Horseman needs 90.
			# Wait only for an unlocked, available queue; missing structures never
			# block the opening, and a wiped army under current home pressure can
			# still buy an emergency defender. Safe rebuilding can bank the real cost.
			if _find_trainable_building_of_type(building_type) != null and not ResourceManager.can_afford(player_id, UnitData.get_unit_cost(unit_type, player_id)):
				if _uses_strategy_opening() and ResourceManager.get_resource(player_id, "gold") < int(UnitData.get_unit_cost(unit_type, player_id).get("gold", 0)):
					continue  # No-gold Warrior remains a useful exhausted-mine fallback.
				# Only the ranked recruit may break this wait, with one paid trade.
				if _game_time >= TIMBER_TRADE_START_SECONDS:
					_try_train_from_building(building_type, unit_type)
				return
		if _try_train_from_building(building_type, unit_type):
			trains_done += 1
			if trains_done >= trains_allowed:
				break

	if trains_done == 0 and _is_under_pressure and int(resources.wood) < EmergencyLevy.wood_limit(player_id):
		_try_defensive_levy()


func _try_defensive_levy() -> void:
	# Only as a last defence. Keep one replacement worker's food and never
	# displace planned age advances or spend through the Easy fighter limit.
	if _saving_for_age_up or _timed_age_up_reserve_active or _needs_compact_worker_recovery() or not _has_easy_compact_fighter_room():
		return
	var worker_cost := UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, player_id)
	if ResourceManager.get_resource(player_id, "food") < EmergencyLevy.FOOD_COST + int(worker_cost.food):
		return
	if _get_fighting_units().size() >= 2 or _count_queued_military_units() > _count_queued_unit(UnitData.UnitType.SCOUT):
		return
	for barracks: BuildingBase in _get_buildings_of_type(BuildingData.BuildingType.BARRACKS):
		if EmergencyLevy.blocked_reason(barracks, player_id).is_empty():
			barracks.perform_context_action(player_id, EmergencyLevy.ACTION)
			return


func _try_train_from_building(building_type: int, unit_type: int) -> bool:
	if unit_type not in [UnitData.UnitType.SCOUT, UnitData.UnitType.SIEGE] and not _has_easy_compact_fighter_room():
		return false
	# Round 2 E: short queues (one training, one waiting) keep the bank liquid.
	var building: Node = _find_trainable_building_of_type(building_type, 5 if _uses_compact_population_policy() else 2)
	if building == null:
		return false

	# Check pop room
	var pop_cost: int = UnitData.UNITS.get(unit_type, {}).get("pop_cost", 1)
	if not GameManager.can_reserve_population(player_id, pop_cost):
		return false

	var cost: Dictionary = UnitData.get_unit_cost(unit_type, player_id)
	if not _allows_trade_capital_spend(cost): return false
	if not _allows_boom_spend(cost): return false
	if not _uses_compact_population_policy() and not _is_under_pressure and not _respects_age_reserve(cost):
		return false  # Round 2 E: the age-up's food and gold stay banked.
	# Round 2 E2: at the large scale only a standing Workshop's engine is banked
	# for; reserving the Workshop itself froze whole armies when wood ran short.
	if unit_type != UnitData.UnitType.SIEGE and _needs_compact_siege_purchase() and (_uses_compact_population_policy() or _siege_workshop_count > 0):
		var available_slots: int = int(GameManager.players[player_id]["population_cap"]) - GameManager.get_committed_population(player_id)
		if available_slots - pop_cost < int(UnitData.UNITS[UnitData.UnitType.SIEGE]["pop_cost"]):
			return false
		# Keep paid escorts, but stop optional replacements from spending every
		# wood deposit before the Castle finishing tool can be purchased.
		var reserve_cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.SIEGE_WORKSHOP, player_id) if _siege_workshop_count == 0 else UnitData.get_unit_cost(UnitData.UnitType.SIEGE, player_id)
		for resource_type: String in ["wood", "gold"]:
			if int(cost.get(resource_type, 0)) > 0 and ResourceManager.get_resource(player_id, resource_type) - int(cost.get(resource_type, 0)) < int(reserve_cost.get(resource_type, 0)):
				return false
	var role_unlock: int = _get_compact_missing_role_building()
	var committed_fighters: int = _get_fighting_units().size() + _count_queued_military_units() - _count_queued_unit(UnitData.UnitType.SCOUT)
	if role_unlock >= 0 and committed_fighters >= _get_attack_threshold():
		var unlock_wood: int = int(BuildingData.get_building_cost(role_unlock, player_id).get("wood", 0))
		if int(cost.get("wood", 0)) > 0 and ResourceManager.get_resource(player_id, "wood") - int(cost.get("wood", 0)) < unlock_wood:
			return false
	if ResourceManager.can_afford(player_id, cost) or _try_timber_for_recruit(building, cost):
		ai_wants_to_train.emit(building, unit_type)
		return true
	return false


func _try_timber_for_recruit(building: Node, cost: Dictionary) -> bool:
	# Only rescue an idle line when no wood is coming and one lot pays the
	# whole shortfall. Keep the existing age, siege and replacement reserves.
	if _game_time < TIMBER_TRADE_START_SECONDS or _is_under_pressure or _saving_for_age_up or _timed_age_up_reserve_active:
		return false
	var wood := ResourceManager.get_resource(player_id, "wood")
	if wood >= mini(20, int(cost.wood)) or wood + ResourceManager.TIMBER_WOOD < int(cost.wood):
		return false
	if ResourceManager.get_resource(player_id, "food") < int(cost.food):
		return false
	var gold_left := ResourceManager.get_resource(player_id, "gold") - ResourceManager.TIMBER_GOLD_COST - int(cost.gold)
	if gold_left < maxi(200, _get_gold_bank_target()) or _needs_compact_worker_recovery():
		return false
	if not building is BuildingBase or building.is_researching() or int(_get_economy_work_counts().wood) > 0:
		return false
	var queue: ProductionQueue = building.get_production_queue()
	if queue == null or not queue.queue.is_empty():
		return false
	return ResourceManager.try_buy_timber(player_id).is_empty()


# ═════════════════════════════════════════════════════════════════════════
#  AGE UP
# ═════════════════════════════════════════════════════════════════════════

func _check_age_up() -> void:
	if _needs_compact_worker_recovery():
		return
	if _get_compact_missing_role_building() >= 0:
		return
	var age: int = GameManager.get_player_age(player_id)
	if age >= GameManager.MAX_AGE:
		_saving_for_age_up = false
		return

	var target_age: int = age + 1
	var cost: Dictionary = GameManager.get_age_up_cost(player_id, target_age)
	if cost.is_empty():
		_saving_for_age_up = false
		return
	# Round 2 B: the age-up is timed (already running: nothing to decide) and
	# needs its prerequisite buildings, which the normal build order supplies.
	if not GameManager.get_age_up_state(player_id).is_empty() or not GameManager.is_age_requirement_met(player_id, target_age):
		_saving_for_age_up = false
		return

	var resources: Dictionary = ResourceManager.get_all_resources(player_id)
	var completion: float = _resource_completion_ratio(resources, cost)
	var timing_target: float = _get_age_up_target_time(target_age)
	var min_villagers_to_age: int = _get_min_villagers_for_age_up(target_age)
	var min_military: int = _get_min_military_for_age_up(target_age)
	if _is_under_pressure:
		min_villagers_to_age += 1
		min_military += 1

	if (target_age == 2 or not _uses_compact_population_policy()) and _game_time >= timing_target:
		min_villagers_to_age = maxi(4, min_villagers_to_age - 1)
		min_military = maxi(0, min_military - 1)
	if not _uses_compact_population_policy() and _game_time < timing_target - 20.0:
		return  # Round 2 E: difficulty sets the click time.

	if _get_villagers().size() < min_villagers_to_age:
		return

	var military_count: int = _get_military_units().size()
	if military_count < min_military:
		var allow_feudal_fallback: bool = (
			target_age == 2
			and completion >= 0.95
			and _game_time >= timing_target - 20.0
		)
		if not allow_feudal_fallback:
			return
	if target_age == 3 and not _get_boom_reserve_cost().is_empty(): return

	if ResourceManager.can_afford(player_id, cost) and _allows_trade_capital_spend(cost):
		_saving_for_age_up = false
		ai_wants_to_age_up.emit()


func _get_age_up_target_time(target_age: int) -> float:
	if target_age == 3 and not _uses_compact_population_policy():
		return CASTLE_TARGET_TIMES.get(difficulty, 470.0)
	if target_age != 2:
		return INF
	return AGE_UP_TARGET_TIMES.get(difficulty, 180.0)


func _get_min_villagers_for_age_up(target_age: int) -> int:
	var by_age: Dictionary = AGE_UP_MIN_VILLAGERS.get(difficulty, {})
	var fallback: int = 5 if target_age == 2 else 8
	var minimum: int = int(by_age.get(target_age, fallback))
	if _uses_compact_population_policy():
		var economy_target: int = _get_compact_economy_target()
		minimum = mini(minimum, economy_target - (2 if target_age == 2 else 1))
	return maxi(2, minimum)


func _get_min_military_for_age_up(target_age: int) -> int:
	var by_age: Dictionary = AGE_UP_MIN_MILITARY.get(difficulty, {})
	var fallback: int = 1 if target_age == 2 else 5
	var minimum: int = int(by_age.get(target_age, fallback))
	if target_age == 3 and _uses_strategy_opening() and get_opening_strategy() == "castle_priority" and not _is_under_pressure:
		minimum = mini(minimum, 3)
	if _uses_compact_population_policy():
		var limit: int = GameManager.get_player_population_limit(player_id)
		var compact_gate: int = maxi(2, int(limit / 10)) if target_age == 2 else clampi(int(limit / 8), 3, 5)
		minimum = mini(minimum, compact_gate)
	return minimum


func _resource_completion_ratio(resources: Dictionary, cost: Dictionary) -> float:
	var total: float = 0.0
	var achieved: float = 0.0
	for res_type in cost:
		var needed: float = float(cost[res_type])
		if needed <= 0.0:
			continue
		total += needed
		achieved += minf(needed, float(resources.get(res_type, 0)))
	if total <= 0.0:
		return 1.0
	return achieved / total


func _uses_compact_population_policy() -> bool:
	# Larger legacy scenarios keep their established opening and strategy gates.
	return GameManager.get_player_population_limit(player_id) < 80


func _uses_strategy_opening() -> bool:
	return not _uses_compact_population_policy() and difficulty != Difficulty.EASY


func get_opening_strategy() -> String:
	if not _uses_strategy_opening(): return "adaptive"
	var match_seed: int = GameManager.selected_map_seed
	if is_instance_valid(game_map) and "map_seed" in game_map: match_seed = int(game_map.get("map_seed"))
	var identity: int = match_seed ^ (player_id * 104729) ^ (GameManager.get_player_civilization(player_id) * 13007)
	return ["two_tc_boom", "feudal_pressure", "castle_priority"][posmod(identity, 3)]


func _get_boom_reserve_cost() -> Dictionary:
	if not _uses_strategy_opening() or get_opening_strategy() != "two_tc_boom" or _is_under_pressure: return {}
	if GameManager.get_player_age(player_id) < 2 or _town_center_count >= 2 or _get_villagers().size() < 8 or _get_fighting_units().size() < 2: return {}
	return BuildingData.get_building_cost(BuildingData.BuildingType.TOWN_CENTER, player_id)


func _allows_boom_spend(cost: Dictionary) -> bool:
	var reserve: Dictionary = _get_boom_reserve_cost()
	for kind: String in reserve:
		if int(cost.get(kind, 0)) > 0 and ResourceManager.get_resource(player_id, kind) - int(cost[kind]) < int(reserve[kind]): return false
	return true


func _uses_large_army_objective_policy() -> bool:
	# Only tactical assignment changes for larger Medium/Hard armies. Keep the
	# legacy economy, opening gates and Easy commitment separate from this rule.
	return GameManager.get_player_population_limit(player_id) >= 80 and difficulty in [Difficulty.MEDIUM, Difficulty.HARD]


func _get_compact_economy_target() -> int:
	var limit: int = GameManager.get_player_population_limit(player_id)
	if difficulty == Difficulty.EASY:
		return SkirmishData.get_easy_economy_target(limit)
	return SkirmishData.get_economy_target(limit)


func _has_easy_compact_fighter_room() -> bool:
	if not _uses_compact_population_policy() or difficulty != Difficulty.EASY:
		return true
	var committed_fighters: int = _get_fighting_units().size() + _count_queued_military_units() - _count_queued_unit(UnitData.UnitType.SCOUT)
	return committed_fighters < SkirmishData.get_easy_fighter_target(GameManager.get_player_population_limit(player_id))


func _get_feudal_farm_capacity_target() -> int:
	if not _uses_compact_population_policy():
		return FEUDAL_FARM_CAPACITY_TARGET
	return clampi(ceili(float(GameManager.get_player_population_limit(player_id)) / 20.0), 1, 3)


func _get_attack_threshold() -> int:
	var threshold: int = int(ARMY_ATTACK_THRESHOLDS.get(difficulty, 8))
	if _uses_compact_population_policy():
		threshold = mini(threshold, clampi(int(GameManager.get_player_population_limit(player_id) / 16), 2, 3))
		if _uses_easy_learning_policy():
			threshold = mini(threshold, SkirmishData.get_easy_pressure_squad_size(_game_time))
	elif _has_launched_field_attack:
		# Round 2 E: after the first wave, wait for a real army; in Castle the
		# army masses to CASTLE_WAVE_THRESHOLDS (E2), never above the room the
		# villager target leaves under the population limit.
		threshold = int(LATER_WAVE_THRESHOLDS.get(difficulty, 20))
		if GameManager.get_player_age(player_id) >= 3:
			threshold = int(CASTLE_WAVE_THRESHOLDS.get(difficulty, 28))
		var room: int = GameManager.get_player_population_limit(player_id) - _get_target_villager_count() - 4
		threshold = mini(threshold, maxi(4, room))
	return threshold


func _get_target_villager_count() -> int:
	if _uses_compact_population_policy():
		var economy_target: int = _get_compact_economy_target()
		var current_age: int = GameManager.get_player_age(player_id)
		# A home defender can reach Feudal without ever dispatching a field wave.
		# Its paid workforce must still grow; otherwise repeated defense casualties
		# leave the economy permanently at the opening target with no unlock bank.
		var economy_ready: bool = current_age >= 2
		var target: int = economy_target if economy_ready else maxi(3, ceili(float(economy_target) * 0.70))
		if current_age <= 2 and (current_age == 1 or _has_launched_field_attack):
			var progression_floor: int = _get_min_villagers_for_age_up(current_age + 1)
			if _is_under_pressure:
				progression_floor += 1
			target = maxi(target, progression_floor)
		return mini(economy_target, target)
	# Round 2 E: Dark Age target, then the mature target from Feudal, plus a
	# Castle bonus; never more than MAX_VILLAGER_SHARE of the population limit.
	var base_target: int = VILLAGER_TARGETS.get(difficulty, 16)
	var age: int = GameManager.get_player_age(player_id)
	if age >= 2:
		base_target = int(MATURE_VILLAGER_TARGETS.get(difficulty, 32))
	if age >= 3:
		base_target += int(CASTLE_VILLAGER_BONUS.get(difficulty, 0))
	var limit: int = GameManager.get_player_population_limit(player_id)
	base_target = mini(base_target, maxi(10, int(float(limit) * MAX_VILLAGER_SHARE)))
	if _is_under_pressure:
		base_target = maxi(5, base_target - 2)
	var next_age: int = age + 1
	if not GameManager.get_age_up_cost(player_id, next_age).is_empty():
		# Difficulty population targets must never make their own next-age gate
		# unreachable. Pressure asks for one additional survivor rather than letting
		# the generic target reduction deadlock progression below that gate.
		var progression_floor: int = _get_min_villagers_for_age_up(next_age)
		if _is_under_pressure:
			progression_floor += 1
		base_target = maxi(base_target, progression_floor)
	return base_target


func _get_target_resource_ratio() -> Dictionary:
	var age: int = GameManager.get_player_age(player_id)
	if _is_under_pressure:
		return {"food": 0.45, "wood": 0.35, "gold": 0.20}
	if _saving_for_age_up and age == 1:
		match difficulty:
			Difficulty.EASY:
				return {"food": 0.62, "wood": 0.22, "gold": 0.16}
			Difficulty.MEDIUM:
				return {"food": 0.58, "wood": 0.20, "gold": 0.22}
			Difficulty.HARD:
				return {"food": 0.54, "wood": 0.18, "gold": 0.28}
	if _saving_for_age_up and age == 2:
		if not _uses_compact_population_policy():
			return {"food": 0.44, "wood": 0.36, "gold": 0.20}  # E2: keep the army and Farms in wood
		return {"food": 0.56, "wood": 0.14, "gold": 0.30}
	if not _uses_compact_population_policy():
		# Round 2 E: Farms, reseeds, Houses and every line unit cost wood; wood
		# was the bottleneck while food and gold piled up.
		if age <= 1:
			return {"food": 0.52, "wood": 0.38, "gold": 0.10}
		if age == 2:
			return {"food": 0.40, "wood": 0.46, "gold": 0.14}
		return {"food": 0.36, "wood": 0.46, "gold": 0.18}  # E2: siege and production need wood
	if age <= 1:
		return {"food": 0.5, "wood": 0.35, "gold": 0.15}
	if age == 2:
		return {"food": 0.4, "wood": 0.3, "gold": 0.3}
	return {"food": 0.35, "wood": 0.3, "gold": 0.35}


func _get_target_building_counts(age: int) -> Dictionary:
	var villagers: int = _get_villagers().size()
	var farm_target: int = clampi(villagers / 4, 2, 12)
	if age <= 1:
		farm_target = clampi(villagers / 6, 1, 4)
	if _saving_for_age_up and age <= 1:
		farm_target = clampi(villagers / 8, 0, 2)
	if _timed_age_up_reserve_active and age <= 1:
		farm_target = maxi(farm_target, _get_feudal_farm_capacity_target())

	if _is_under_pressure:
		farm_target = maxi(1, farm_target)
	if _get_compact_missing_role_building() >= 0:
		farm_target = mini(farm_target, 1)
	elif villagers > 0 and _farm_count > 0 and _find_nearest_resource_node("food", _base_position) == null:
		# Each Farm now sustains one farmer. Once current-visible food has no
		# free work slot, buy capacity for the existing food-labor target through
		# the ordinary paid construction path. Hidden resources are not consulted.
		var worker_targets: Dictionary = _get_economy_worker_targets(villagers, ResourceManager.get_all_resources(player_id))
		farm_target = maxi(farm_target, clampi(int(worker_targets.get("food", 1)), 1, 12 if _uses_compact_population_policy() else 22))

	var targets: Dictionary = {
		# Houses are exclusively demand-driven by _check_house_need().
		BuildingData.BuildingType.HOUSE: 0,
		BuildingData.BuildingType.RESOURCE_CAMP: 1 if age <= 1 else 2,
		BuildingData.BuildingType.FARM: farm_target,
		BuildingData.BuildingType.BARRACKS: 1 if age <= 1 else 2,
		BuildingData.BuildingType.ARCHERY_RANGE: 0 if age < 2 else 1,
		BuildingData.BuildingType.STABLE: 0 if age < 2 else 1,
		BuildingData.BuildingType.BLACKSMITH: 1 if age >= 2 else 0,
		BuildingData.BuildingType.WATCH_TOWER: 0 if age < 2 else 1,
		BuildingData.BuildingType.SIEGE_WORKSHOP: 0 if age < 3 else 1,
		BuildingData.BuildingType.TOWN_CENTER: 1,
	}

	if age >= 3 and villagers >= 9 and not _is_under_pressure:
		targets[BuildingData.BuildingType.TOWN_CENTER] = 2
	if not _get_boom_reserve_cost().is_empty(): targets[BuildingData.BuildingType.TOWN_CENTER] = 2
	if difficulty == Difficulty.HARD and age >= 3:
		targets[BuildingData.BuildingType.ARCHERY_RANGE] = maxi(targets[BuildingData.BuildingType.ARCHERY_RANGE], 2)
		targets[BuildingData.BuildingType.STABLE] = maxi(targets[BuildingData.BuildingType.STABLE], 2)
	if _is_under_pressure:
		targets[BuildingData.BuildingType.BARRACKS] = maxi(targets[BuildingData.BuildingType.BARRACKS], 2)
		if age >= 2:
			targets[BuildingData.BuildingType.WATCH_TOWER] = 2
			targets[BuildingData.BuildingType.ARCHERY_RANGE] = maxi(targets[BuildingData.BuildingType.ARCHERY_RANGE], 1)
		targets[BuildingData.BuildingType.TOWN_CENTER] = 1
	if not _uses_compact_population_policy():
		_apply_scale_building_targets(targets, age, villagers)
	if _uses_compact_population_policy():
		# A second TC/production duplicate cannot earn its cost back with a ten
		# to twenty worker economy and small replacement queues. Spend on troops.
		for building_type in [BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.RESOURCE_CAMP]:
			targets[building_type] = mini(int(targets[building_type]), 1)
		# A second drop-off is useful only where our own paid workers are already
		# making long trips. It is an earned expansion, not another home duplicate.
		if _get_expansion_camp_anchor() != Vector2i(-1, -1):
			targets[BuildingData.BuildingType.RESOURCE_CAMP] = 2
		targets[BuildingData.BuildingType.SIEGE_WORKSHOP] = 1 if age >= 3 and _get_fighting_units().size() >= _get_attack_threshold() and not _needs_compact_worker_recovery() else 0
	return targets


func _apply_scale_building_targets(targets: Dictionary, age: int, villagers: int) -> void:
	## Round 2 E: Town Centers, production buildings and camps grow with the
	## economy so dozens of villagers have somewhere to spend.
	var town_centers: int = 1
	var delay: float = float(SECOND_TC_DELAYS.get(difficulty, -1.0))
	if delay >= 0.0 and _feudal_reached_at >= 0.0 and _game_time >= _feudal_reached_at + delay:
		town_centers = 2
	if age >= 3 and difficulty == Difficulty.HARD and villagers >= 28:
		town_centers = 3
	if not _get_boom_reserve_cost().is_empty():
		town_centers = maxi(town_centers, 2)
	if _is_under_pressure:
		town_centers = clampi(_town_center_count, 1, town_centers)
	targets[BuildingData.BuildingType.TOWN_CENTER] = mini(town_centers, BuildingData.get_max_count(BuildingData.BuildingType.TOWN_CENTER))
	if age >= 2:
		# Round 2 E2: enough production to spend a 35-40 villager income on a
		# massing army (two of each line by about 20 villagers, three in Castle).
		var lines: int = 1
		if villagers >= 20:
			lines = 2
		if age >= 3 and villagers >= 30 and difficulty != Difficulty.EASY:
			lines = 3
		if difficulty == Difficulty.EASY:
			lines = 1
		for building_type: int in [BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE]:
			targets[building_type] = maxi(int(targets.get(building_type, 0)), lines)
	var camps: int = 1 if villagers < 10 else 2
	if _get_expansion_camp_anchor() != Vector2i(-1, -1):
		camps = maxi(camps, _resource_camp_count + 1)
	targets[BuildingData.BuildingType.RESOURCE_CAMP] = mini(5, maxi(int(targets.get(BuildingData.BuildingType.RESOURCE_CAMP, 1)), camps))


func _get_build_order(age: int) -> Array:
	if not _get_boom_reserve_cost().is_empty():
		return [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.RESOURCE_CAMP, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.BLACKSMITH]
	if _uses_compact_population_policy() and age >= 2:
		# Real drop-offs earn the unlock bank; both combat roles precede optional
		# support. Under attack, currently visible Archers can put Stable first.
		var ranged_role: int = BuildingData.BuildingType.ARCHERY_RANGE
		var mounted_role: int = BuildingData.BuildingType.STABLE
		var first_role: int = mounted_role if _get_compact_missing_role_building() == mounted_role else ranged_role
		var second_role: int = ranged_role if first_role == mounted_role else mounted_role
		var order: Array = [BuildingData.BuildingType.FARM, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.RESOURCE_CAMP, first_role, second_role]
		if GameManager.get_match_mode() == SkirmishData.MatchMode.QUICK_CONTROL:
			# One Farm, camp and TC sustain the short opening.
			order = [BuildingData.BuildingType.FARM, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.RESOURCE_CAMP, first_role, second_role]
		if age >= 3:
			order.append(BuildingData.BuildingType.SIEGE_WORKSHOP)
		order.append_array([BuildingData.BuildingType.WATCH_TOWER, BuildingData.BuildingType.BLACKSMITH])
		return order
	if _is_under_pressure:
		return [
			BuildingData.BuildingType.HOUSE,
			BuildingData.BuildingType.FARM,
			BuildingData.BuildingType.BARRACKS,
			BuildingData.BuildingType.WATCH_TOWER,
			BuildingData.BuildingType.RESOURCE_CAMP,
			BuildingData.BuildingType.ARCHERY_RANGE,
			BuildingData.BuildingType.STABLE,
			BuildingData.BuildingType.BLACKSMITH,
			BuildingData.BuildingType.SIEGE_WORKSHOP,
			BuildingData.BuildingType.TOWN_CENTER,
		]
	if age >= 3 and not _uses_compact_population_policy() and _siege_workshop_count == 0:
		# Round 2 E2: the Siege Workshop is the Castle Age's finishing tool.
		return [
			BuildingData.BuildingType.HOUSE,
			BuildingData.BuildingType.SIEGE_WORKSHOP,
			BuildingData.BuildingType.RESOURCE_CAMP,
			BuildingData.BuildingType.FARM,
			BuildingData.BuildingType.BARRACKS,
			BuildingData.BuildingType.ARCHERY_RANGE,
			BuildingData.BuildingType.STABLE,
			BuildingData.BuildingType.TOWN_CENTER,
			BuildingData.BuildingType.BLACKSMITH,
		]
	if age >= 3:
		return [
			BuildingData.BuildingType.HOUSE,
			BuildingData.BuildingType.RESOURCE_CAMP,
			BuildingData.BuildingType.FARM,
			BuildingData.BuildingType.SIEGE_WORKSHOP,
			BuildingData.BuildingType.BARRACKS,
			BuildingData.BuildingType.ARCHERY_RANGE,
			BuildingData.BuildingType.STABLE,
			BuildingData.BuildingType.TOWN_CENTER,
			BuildingData.BuildingType.BLACKSMITH,
			BuildingData.BuildingType.WATCH_TOWER,
		]
	if age >= 2 and not _uses_compact_population_policy() and not _missing_production_lines().is_empty():
		# Round 2 E2: one building of every line (the kingdom's signature line
		# first) comes before more Farms, so the wood is never all planted.
		var order: Array = [BuildingData.BuildingType.HOUSE]
		order.append_array(_missing_production_lines())
		if age >= 3:
			order.append(BuildingData.BuildingType.SIEGE_WORKSHOP)
		order.append_array([BuildingData.BuildingType.FARM, BuildingData.BuildingType.RESOURCE_CAMP, BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.BLACKSMITH])
		return order
	if age == 2 and not _uses_compact_population_policy():
		# Round 2 E: the second Town Center and both counter lines come before
		# the Blacksmith (which the Castle Age needs).
		return [
			BuildingData.BuildingType.HOUSE,
			BuildingData.BuildingType.FARM,
			BuildingData.BuildingType.RESOURCE_CAMP,
			BuildingData.BuildingType.BARRACKS,
			BuildingData.BuildingType.ARCHERY_RANGE,
			BuildingData.BuildingType.STABLE,
			BuildingData.BuildingType.TOWN_CENTER,
			BuildingData.BuildingType.BLACKSMITH,
			BuildingData.BuildingType.WATCH_TOWER,
		]
	return [
		BuildingData.BuildingType.HOUSE,
		BuildingData.BuildingType.FARM,
		BuildingData.BuildingType.BARRACKS,
		BuildingData.BuildingType.RESOURCE_CAMP,
		BuildingData.BuildingType.BLACKSMITH,
		BuildingData.BuildingType.ARCHERY_RANGE,
		BuildingData.BuildingType.STABLE,
		BuildingData.BuildingType.WATCH_TOWER,
	]


func _missing_production_lines() -> Array:
	## Round 2 E2: Feudal lines with no building yet, the signature line first.
	var lines: Array = [BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE]
	match GameManager.get_player_civilization(player_id):
		CivilizationData.Civilization.SUNSTRIDE_CLANS, CivilizationData.Civilization.CROWNLANDS:
			lines = [BuildingData.BuildingType.STABLE, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE]
		CivilizationData.Civilization.VERDANT_LEAGUE:
			lines = [BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.STABLE]
	return lines.filter(func(building_type: int) -> bool: return _get_building_count(building_type) == 0)


func _is_essential_building_while_saving(building_type: int) -> bool:
	if building_type == _get_compact_missing_role_building():
		return true
	if building_type == BuildingData.BuildingType.HOUSE:
		return true
	if building_type == BuildingData.BuildingType.TOWN_CENTER and not _get_boom_reserve_cost().is_empty(): return true
	# Round 2 B: a building the next age requires is never deferred by saving.
	var next_age: int = GameManager.get_player_age(player_id) + 1
	if not GameManager.is_age_requirement_met(player_id, next_age) and building_type in TechData.AGE_UP_REQUIREMENTS.get(next_age, {}).get("types", []):
		return true
	# Unlock one real military production queue before reserving the economy for
	# an age-up. This costs the same 120 wood as it does for the human player;
	# it only prevents the fair opening from starving its own liveness.
	if building_type == BuildingData.BuildingType.BARRACKS:
		return _barracks_count == 0
	if building_type == BuildingData.BuildingType.RESOURCE_CAMP:
		return true
	if building_type == BuildingData.BuildingType.FARM:
		return true
	return _is_under_pressure and building_type == BuildingData.BuildingType.WATCH_TOWER


func _get_military_training_plan(resources: Dictionary) -> Array:
	var plan: Array = []
	if _is_under_pressure:
		plan = [
			UnitData.UnitType.INFANTRY,
			UnitData.UnitType.INFANTRY,
			UnitData.UnitType.ARCHER,
			UnitData.UnitType.CAVALRY,
		]
	elif _ai_state == AIState.EARLY_GAME:
		plan = [UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY]
	elif _ai_state == AIState.MID_GAME:
		plan = [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]
	else:
		plan = [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.SIEGE]

	if not _uses_compact_population_policy():
		return _get_scale_training_plan(plan)
	var filtered: Array = []
	for unit_type in plan:
		if _uses_compact_population_policy() and unit_type == UnitData.UnitType.SIEGE:
			continue
		if _uses_compact_population_policy() or _uses_strategy_opening():
			filtered.append(unit_type)
			continue
		var cost: Dictionary = UnitData.get_unit_cost(unit_type, player_id)
		var affordable: bool = true
		for resource_type in cost:
			if int(resources.get(resource_type, 0)) < int(cost[resource_type]):
				affordable = false
				break
		if not affordable:
			continue
		filtered.append(unit_type)
	if not _uses_compact_population_policy() and _ai_state == AIState.LATE_GAME and int(resources.get("wood", 0)) >= 220 and int(resources.get("gold", 0)) >= 130:
		filtered.append(UnitData.UnitType.SIEGE)
	if _uses_compact_population_policy() or _uses_strategy_opening():
		filtered = _rank_compact_military_plan(filtered)
	if _needs_compact_siege_purchase() and _find_trainable_building_of_type(BuildingData.BuildingType.SIEGE_WORKSHOP) != null and GameManager.can_reserve_population(player_id, 3):
		filtered.erase(UnitData.UnitType.SIEGE)
		filtered.push_front(UnitData.UnitType.SIEGE)
	return filtered


## No unit line may hold more than this share of the committed army.
const MAX_LINE_SHARE: float = 0.5


func _get_scale_training_plan(plan: Array) -> Array:
	## Round 2 E: mixed armies. Lines are ranked by their committed share
	## (observed counters and the kingdom's signature unit raise a line's
	## weight, _rank_compact_military_plan); a line already above MAX_LINE_SHARE
	## waits while another can be trained. Siege comes in small numbers.
	var lines: Array = []
	for unit_type: Variant in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]:
		if unit_type in plan:
			lines.append(unit_type)
	var ranked: Array = _rank_compact_military_plan(lines)
	var counts: Dictionary = {}
	var total: int = 0
	for unit_type: Variant in lines:
		counts[unit_type] = _count_queued_unit(int(unit_type))
		total += int(counts[unit_type])
	var siege: int = _count_queued_unit(UnitData.UnitType.SIEGE)
	for unit: UnitBase in _get_fighting_units():
		if counts.has(unit.unit_type):
			counts[unit.unit_type] = int(counts[unit.unit_type]) + 1
			total += 1
		elif unit.unit_type == UnitData.UnitType.SIEGE:
			siege += 1
	if total >= 6 and ranked.size() > 1:
		var open_lines: Array = ranked.filter(func(unit_type: Variant) -> bool:
			return float(counts.get(unit_type, 0)) / float(total) < MAX_LINE_SHARE and _find_building_of_type(_get_training_building_type_for_unit(int(unit_type))) != null)
		if not open_lines.is_empty():
			ranked = open_lines
	var wanted_siege: int = 0
	if GameManager.get_player_age(player_id) >= 3:
		if total >= 10:
			wanted_siege = 2
		if total >= 24:
			wanted_siege = 4
	if siege < wanted_siege:
		ranked.push_front(UnitData.UnitType.SIEGE)
	return ranked


func _needs_compact_siege_purchase() -> bool:
	if GameManager.get_player_age(player_id) < 3:
		return false
	if _is_under_pressure or _needs_compact_worker_recovery() or _get_compact_missing_role_building() >= 0:
		return false
	# Round 2 E2: a massing Castle army banks its first siege from 12 soldiers.
	if _get_fighting_units().size() < (_get_attack_threshold() if _uses_compact_population_policy() else mini(12, _get_attack_threshold())):
		return false
	if _count_queued_unit(UnitData.UnitType.SIEGE) > 0:
		return false
	for unit: UnitBase in _get_fighting_units():
		if unit.unit_type == UnitData.UnitType.SIEGE:
			return false
	return true


func _rank_compact_military_plan(plan: Array) -> Array:
	var counts: Dictionary = {}
	for unit_type in plan:
		counts[unit_type] = _count_queued_unit(unit_type)
	for unit in _get_military_units():
		if counts.has(unit.unit_type):
			counts[unit.unit_type] = int(counts[unit.unit_type]) + 1
	var visible_counters: Dictionary = {}
	var observed_fighters: int = 0
	for enemy in _get_visible_enemies():
		if not (enemy is UnitBase) or enemy.damage <= 0.0 or enemy.unit_type == UnitData.UnitType.VILLAGER:
			continue
		observed_fighters += 1
		for unit_type in counts:
			if Combat.get_counter_bonus(unit_type, enemy.unit_type) > 1.0:
				visible_counters[unit_type] = int(visible_counters.get(unit_type, 0)) + 1
	var unique_plan: Array = []
	for unit_type in plan:
		if unit_type not in unique_plan:
			unique_plan.append(unit_type)
	unique_plan.sort_custom(func(a: int, b: int) -> bool:
		# Keep a mixed army while giving the observed counter a larger share.
		# A capped additive bonus stopped adapting once an army exceeded six units.
		# Relative committed population also includes the already-paid queue, so
		# repeated decisions cannot order five copies before the first completes.
		var a_pop: int = int(UnitData.UNITS[a].get("pop_cost", 1))
		var b_pop: int = int(UnitData.UNITS[b].get("pop_cost", 1))
		var a_weight: float = 1.0 + 2.0 * float(visible_counters.get(a, 0)) / maxf(1.0, float(observed_fighters))
		var b_weight: float = 1.0 + 2.0 * float(visible_counters.get(b, 0)) / maxf(1.0, float(observed_fighters))
		# Civilization identity nudges the mix; an observed hard counter still
		# outweighs that preference. Queued units remain part of the same budget.
		var civilization: int = GameManager.get_player_civilization(player_id)
		a_weight *= CivilizationData.get_ai_unit_weight(civilization, a)
		b_weight *= CivilizationData.get_ai_unit_weight(civilization, b)
		var a_score: float = float(int(counts[a]) * a_pop + 1) / a_weight
		var b_score: float = float(int(counts[b]) * b_pop + 1) / b_weight
		if is_equal_approx(a_score, b_score):
			# After a wipe, equal zero living counts must not restart the same cheap
			# Warrior indefinitely. Own completed-role history rotates the tie toward
			# the role that has been absent longest; current visible counters win first.
			var a_last: float = float(_military_role_last_fielded.get(a, -INF))
			var b_last: float = float(_military_role_last_fielded.get(b, -INF))
			return a < b if a_last == b_last else a_last < b_last
		return a_score < b_score
	)
	return unique_plan


func _is_recovery_building(building_type: int) -> bool:
	if building_type in [BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM]:
		return true
	return building_type == BuildingData.BuildingType.BARRACKS and _barracks_count == 0


func _get_training_building_type_for_unit(unit_type: int) -> int:
	match unit_type:
		UnitData.UnitType.INFANTRY:
			return BuildingData.BuildingType.BARRACKS
		UnitData.UnitType.ARCHER:
			return BuildingData.BuildingType.ARCHERY_RANGE
		UnitData.UnitType.CAVALRY:
			return BuildingData.BuildingType.STABLE
		UnitData.UnitType.SIEGE:
			return BuildingData.BuildingType.SIEGE_WORKSHOP
	return -1


# ═════════════════════════════════════════════════════════════════════════
#  RESEARCH (Blacksmith upgrades)
# ═════════════════════════════════════════════════════════════════════════

func _check_research() -> void:
	if _needs_compact_worker_recovery():
		return
	if _saving_for_age_up and not _is_under_pressure and _uses_compact_population_policy():
		return

	# Round 2 B (minimal port): research is timed and occupies one building's
	# slot, so walk TechData.AI_PRIORITY over this player's own idle, completed
	# buildings. The human and opponent share legality, payment and effects
	# (GameManager.try_start_research). Easy and Medium keep one research
	# running at a time; Hard may use several buildings at once.
	var idle_by_type: Dictionary = {}
	for building: Variant in _my_buildings:
		if not is_instance_valid(building) or not building is BuildingBase or building.state != BuildingBase.State.ACTIVE:
			continue
		if building.is_researching():
			if TechData.is_age_research(building.research_id):
				continue
			if difficulty == Difficulty.EASY or _uses_compact_population_policy():
				return
			continue
		if not idle_by_type.has(building.building_type):
			idle_by_type[building.building_type] = building
	if idle_by_type.is_empty():
		return
	var villager_count: int = _get_villagers().size()
	var economy_ready: bool = _can_invest_in_economy() and villager_count >= 5
	for research_id: String in TechData.AI_PRIORITY:
		if difficulty == Difficulty.EASY and research_id not in TechData.AI_EASY_IDS:
			continue
		if GameManager.has_research(player_id, research_id):
			continue
		var definition: Dictionary = TechData.get_research_definition(research_id)
		if not TechData.is_available_to(definition, GameManager.get_player_civilization(player_id)):
			continue  # Another kingdom's unique technology.
		var building: Node2D = idle_by_type.get(int(definition.get("building_type", -1))) as Node2D
		if building == null:
			continue
		var cost: Dictionary = definition.get("cost", {})
		if research_id == "loom":
			# Protect workers during a real home threat, or once the village is up.
			if not _is_under_pressure and villager_count < 4:
				continue
		elif (definition.get("tier", {}) as Dictionary).is_empty() and int(definition["building_type"]) in [BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.RESOURCE_CAMP]:
			# Throughput techs wait for a safe, mature economy and never spend
			# the next worker's or Archer's bank.
			if not economy_ready:
				continue
			if ResourceManager.get_resource(player_id, "food") < int(cost.get("food", 0)) + 50 or ResourceManager.get_resource(player_id, "wood") < int(cost.get("wood", 0)) + 45:
				continue
		if not _allows_trade_capital_spend(cost): continue
		if not _allows_boom_spend(cost): continue
		if not _uses_compact_population_policy() and not _respects_age_reserve(cost): continue
		if GameManager.try_start_research(player_id, building, research_id):
			return  # One paid research per decision.


func _can_invest_in_economy() -> bool:
	if _game_time < ECONOMY_INVESTMENT_START_SECONDS or GameManager.get_player_age(player_id) < 2:
		return false
	if _is_under_pressure or _saving_for_age_up or _needs_compact_worker_recovery():
		return false
	if _get_villagers().size() < 4 or _get_fighting_units().size() < (_get_attack_threshold() if _uses_compact_population_policy() else mini(4, _get_attack_threshold())):
		return false
	if _get_compact_missing_role_building() >= 0:
		return false
	var site: Node2D = _get_sacred_site()
	if site != null and int(site.get("owning_player")) == enemy_id and int(site.get("state")) == 2:
		# Ownership and its clock are public; do not inspect hidden defenders.
		if float(site.get("victory_hold_time")) - float(site.get("victory_timer")) <= 120.0:
			return false
	return true


func _get_expansion_camp_anchor() -> Vector2i:
	if _uses_compact_population_policy():
		if _resource_camp_count != 1 or not _can_invest_in_economy():
			return Vector2i(-1, -1)
	elif _resource_camp_count < 1 or _resource_camp_count >= 5 or _game_time < 90.0 or _is_under_pressure:
		# Round 2 E: a camp beside every worked deer herd, wood line or mine.
		return Vector2i(-1, -1)
	if _find_trainable_building_of_type(BuildingData.BuildingType.RESOURCE_CAMP) == null:
		return Vector2i(-1, -1)
	var camp_cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.RESOURCE_CAMP, player_id)
	if ResourceManager.get_resource(player_id, "wood") < int(camp_cost.get("wood", 0)) + EXPANSION_CAMP_WOOD_RESERVE:
		return Vector2i(-1, -1)
	var worked_sources: Array[ResourceNode] = []
	for worker: UnitBase in _get_villagers():
		if not (worker is Villager) or _is_worker_retreating(worker):
			continue
		if not (worker as Villager).has_active_gather_order():
			continue
		var source: Node2D = (worker as Villager).gather_target
		if not is_instance_valid(source) or not (source is ResourceNode):
			continue
		# Own orders may outlive vision. Check visibility before reading a node's
		# type, remaining amount or position as a prospective expansion resource.
		if not _is_tile_currently_visible((source as ResourceNode).tile_position):
			continue
		worked_sources.append(source as ResourceNode)
	var best_anchor := Vector2i(-1, -1)
	var best_score: float = 0.0
	var seen: Dictionary = {}
	var enemies: Array = _get_visible_enemies()
	for source: ResourceNode in worked_sources:
		if seen.has(source.get_instance_id()) or source.remaining <= 0:
			continue
		seen[source.get_instance_id()] = true
		var haul: float = INF
		for building: Node in _my_buildings:
			if not is_instance_valid(building) or not (building is BuildingBase):
				continue
			var dropoff := building as BuildingBase
			if dropoff.player_owner == player_id and dropoff.state != BuildingBase.State.DESTROYED and dropoff.is_drop_off_point(source.resource_type):
				haul = minf(haul, source.global_position.distance_to(dropoff.global_position))
		if is_inf(haul) or haul < EXPANSION_CAMP_HAUL_DISTANCE:
			continue
		var threatened: bool = false
		for enemy: UnitBase in enemies:
			if enemy.damage > 0.0 and enemy.global_position.distance_to(source.global_position) <= BASE_DEFENSE_RADIUS:
				threatened = true
				break
		if threatened:
			continue
		var workers_nearby: int = 0
		for worked: ResourceNode in worked_sources:
			if source.global_position.distance_to(worked.global_position) <= EXPANSION_CAMP_CLUSTER_RADIUS:
				workers_nearby += 1
		if workers_nearby >= 2 and haul * float(workers_nearby) > best_score and _visible_expansion_resources(source) >= EXPANSION_CAMP_MIN_RESOURCE:
			best_score = haul * float(workers_nearby)
			best_anchor = source.tile_position
	return best_anchor


func _visible_expansion_resources(anchor: ResourceNode) -> int:
	# Two workers need several harvest trips to repay a camp and builder time.
	# Inspect only a bounded, currently visible neighborhood; one nearly-spent
	# tree cannot justify the investment merely because two workers share it.
	var stock: int = anchor.remaining
	if game_map == null or not game_map.has_method("get_resource_node_at"):
		return stock
	var nearby_tiles: Array[Vector2i] = []
	for y: int in range(-4, 5):
		for x: int in range(-4, 5):
			var tile: Vector2i = anchor.tile_position + Vector2i(x, y)
			if tile == anchor.tile_position:
				continue
			if _tile_to_world(tile).distance_to(anchor.global_position) > EXPANSION_CAMP_CLUSTER_RADIUS:
				continue
			nearby_tiles.append(tile)
	var visible_tiles: Dictionary = {}
	if game_map.has_method("get_visible_tiles_for_player"):
		visible_tiles = game_map.call("get_visible_tiles_for_player", nearby_tiles, player_id)
	else:
		for tile: Vector2i in nearby_tiles:
			if _is_tile_currently_visible(tile):
				visible_tiles[tile] = true
	for tile: Vector2i in nearby_tiles:
		if not visible_tiles.has(tile):
			continue
		var candidate: Node2D = game_map.call("get_resource_node_at", tile)
		if candidate is ResourceNode and (candidate as ResourceNode).resource_type == anchor.resource_type:
			stock += maxi(0, (candidate as ResourceNode).remaining)
	return stock


# ═════════════════════════════════════════════════════════════════════════
#  SCOUTING
# ═════════════════════════════════════════════════════════════════════════

func _check_scouting() -> void:
	# Before the configured objective time, scouts take one validated route to a
	# base-side lookout and hold there. They must not cycle to an enemy-side
	# waypoint because the connecting chord can cross the Sacred capture disk.
	if _scout_waypoints.is_empty():
		var center: Vector2 = _tile_to_world(Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2))
		_build_scout_waypoints(center)
	var sacred_site: Node2D = _get_sacred_site()
	var hold_before_objective: bool = sacred_site != null and _should_hold_sacred_recon(sacred_site)
	var scouts: Array = _get_scouts()
	if hold_before_objective:
		# Task ownership keeps recon Scouts out of generic staging and raids. Live
		# base defense still releases this list and recalls every military unit.
		_objective_units = scouts.duplicate()
	for unit in scouts:
		# L1 herding: early on the Scout first rounds up stray sheep it can see
		# near home and leads them back (the flock follows it in by itself).
		if _herd_sheep_with_scout(unit as UnitBase):
			continue
		if hold_before_objective:
			_objective_scout_sent = true
			_objective_mode = ObjectiveMode.SCOUT
			_last_strategy_decision = "scout_sacred_site"
			_maintain_safe_sacred_recon(unit as UnitBase, sacred_site)
			continue
		if unit in _objective_units:
			continue
		# Once the timer opens (or an enemy preempts it), the objective policy later
		# in this tick owns the Scout's next order.
		# K: an Easy Scout looks but does not chase the player's villagers
		# before Easy's first attack time.
		var easy_quiet: bool = difficulty == Difficulty.EASY and _game_time < EASY_FIRST_ATTACK_SECONDS
		unit.stance = UnitBase.Stance.STAND_GROUND if easy_quiet else UnitBase.Stance.AGGRESSIVE
		if sacred_site != null:
			continue
		if unit.current_state != UnitBase.State.IDLE:
			continue
		if not _objective_scout_sent:
			_objective_scout_sent = true
			_objective_mode = ObjectiveMode.SCOUT
			_last_strategy_decision = "scout_sacred_site"
			unit.command_move(_scout_waypoints[0])
			continue
		var target: Vector2 = _scout_waypoints[_next_scout_waypoint_index % _scout_waypoints.size()]
		_next_scout_waypoint_index = (_next_scout_waypoint_index + 1) % _scout_waypoints.size()
		unit.command_move(target)


## Returns true while the Scout is busy herding. It walks to the nearest stray
## sheep it can currently see on its own half (claiming makes it follow), and
## with a flock in tow rides home until the director hands the flock over at
## the Town Center. Searching stops after SHEEP_SWEEP_SECONDS or under
## pressure; a flock already in tow is always brought home.
func _herd_sheep_with_scout(scout: UnitBase) -> bool:
	if scout == null or not is_instance_valid(scout) or scout.current_state == UnitBase.State.DEAD or game_map == null:
		return false
	var director: WildlifeDirector = WildlifeDirector.of(game_map)
	if director == null or _base_position == Vector2.ZERO:
		return false
	if director.count_followers(scout) > 0:
		if _is_under_pressure:
			return false
		if WildlifeData.tile_distance(scout.global_position, _base_position) > float(WildlifeData.FOLLOW_DELIVER_RADIUS_TILES):
			if scout.current_state == UnitBase.State.IDLE or scout.move_target.distance_to(_base_position) > 96.0:
				scout.command_move(_base_position)
			return true
		_sheep_sweep_target = null
		return false
	if _game_time > SHEEP_SWEEP_SECONDS or _is_under_pressure:
		return false
	var target: WildlifeNode = _sheep_sweep_target.get_ref() as WildlifeNode if _sheep_sweep_target != null else null
	if target == null or not is_instance_valid(target) or target.owner_id >= 0 or not target.is_alive():
		target = _find_sweep_sheep(director, scout)
		_sheep_sweep_target = weakref(target) if target != null else null
	if target == null:
		return false
	if scout.current_state == UnitBase.State.IDLE or scout.move_target.distance_to(target.global_position) > 48.0:
		scout.command_move(target.global_position)
	return true


func _find_sweep_sheep(director: WildlifeDirector, scout: UnitBase) -> WildlifeNode:
	var enemy_base: Vector2 = _tile_to_world(_get_symmetric_enemy_spawn_tile()) if map_generator else Vector2(INF, INF)
	var best: WildlifeNode = null
	var best_distance: float = INF
	for node: WildlifeNode in director.get_nodes(WildlifeData.SHEEP):
		if node.owner_id >= 0 or not node.is_alive() or not game_map.is_resource_target_visible_to_player(node, player_id):
			continue
		var from_home: float = WildlifeData.tile_distance(node.global_position, _base_position)
		# Only our own side of the map: never a race into the rival's pasture.
		if from_home > SHEEP_SWEEP_RADIUS_TILES or node.global_position.distance_to(enemy_base) < node.global_position.distance_to(_base_position):
			continue
		var distance: float = scout.global_position.distance_to(node.global_position)
		if distance < best_distance:
			best_distance = distance
			best = node
	return best


func _is_sacred_timing_ready() -> bool:
	if _uses_easy_learning_policy():
		return _game_time >= SkirmishData.EASY_SACRED_INITIATIVE_SECONDS and _game_time >= _easy_regroup_until
	if _uses_compact_population_policy() and not _has_launched_field_attack:
		return false
	if not _uses_compact_population_policy():
		# Round 2 E: the site wakes at 9:00; the first claim comes with Feudal
		# armies instead of a Dark Age scout race.
		return _game_time >= SkirmishData.get_sacred_wake_seconds(GameManager.get_match_mode()) + float(SCALE_SACRED_START_TIMES.get(difficulty, 0.0))
	return _game_time >= float(SACRED_SITE_START_TIMES.get(difficulty, 150.0))


func _uses_easy_site_squads() -> bool:
	return (
		difficulty == Difficulty.EASY and not _uses_compact_population_policy()
		and GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD
		and _game_time >= SkirmishData.SACRED_VICTORY_WAKE_SECONDS
	)


func _waiting_for_easy_site_squad() -> bool:
	if not _uses_easy_site_squads():
		return false
	var site := _get_sacred_site()
	if site == null or int(site.get("owning_player")) != enemy_id:
		return false
	# A fresh public claim still calls for immediate interception. A real loss
	# takes priority even if the site briefly returns to CAPTURING after combat.
	if _game_time < _easy_regroup_until:
		return true
	const SITE_CAPTURING: int = 1
	if int(site.get("state")) == SITE_CAPTURING:
		return false
	return _get_fighting_units().size() < int(SACRED_CONTEST_FORCES[Difficulty.EASY])


func _is_easy_sacred_response_delayed() -> bool:
	if _waiting_for_easy_site_squad():
		return true
	# Recon and fighter orders must agree about when an opponent's claim can
	# be challenged. Base raids and uncontested initiative have later gates.
	return _uses_easy_learning_policy() and (
		_game_time < SkirmishData.EASY_SACRED_RESPONSE_SECONDS
		or _game_time < _easy_regroup_until
	)


func _should_hold_sacred_recon(sacred_site: Node2D) -> bool:
	if _is_easy_sacred_response_delayed():
		return true
	if _is_sacred_timing_ready():
		return false
	const SITE_CAPTURING: int = 1
	const SITE_CAPTURED: int = 2
	const SITE_CONTESTED: int = 3
	var site_state: int = int(sacred_site.get("state"))
	var owner: int = int(sacred_site.get("owning_player"))
	if owner == enemy_id and site_state in [SITE_CAPTURING, SITE_CAPTURED, SITE_CONTESTED]:
		return false
	if _uses_easy_site_squads() and owner == player_id and site_state == SITE_CAPTURED:
		return false  # Recon must not replace an established guard before neutral initiative.
	if site_state == SITE_CONTESTED or not _get_visible_site_threats(sacred_site).is_empty():
		return false
	return true


func _maintain_safe_sacred_recon(unit: UnitBase, sacred_site: Node2D) -> void:
	unit.stance = UnitBase.Stance.STAND_GROUND
	var recon_position: Vector2 = _get_sacred_recon_position(sacred_site)
	if (
		((_uses_easy_learning_policy() and _game_time < _easy_regroup_until) or _waiting_for_easy_site_squad())
		and unit.global_position.distance_to(sacred_site.global_position) <= _get_sacred_capture_world_radius(sacred_site) + SACRED_RECON_ROUTE_CLEARANCE
	):
		# Regroup can begin after the Scout has already captured the site. That
		# inside-to-outside transition is separate from the normal recon guard,
		# which correctly rejects every route starting inside the capture disk.
		var escape_route: PackedVector2Array = _get_sacred_recon_route(unit.global_position, recon_position)
		if _is_outbound_sacred_recon_route(unit.global_position, escape_route, sacred_site):
			unit.command_move_path(escape_route)
		else:
			unit.command_stop()
		return
	if (
		unit.current_state == UnitBase.State.IDLE
		and unit.global_position.distance_to(recon_position) <= SACRED_RECON_TARGET_TOLERANCE
	):
		return

	var remaining_route := PackedVector2Array()
	if unit.current_state == UnitBase.State.MOVING and unit.move_target.distance_to(recon_position) <= SACRED_RECON_TARGET_TOLERANCE:
		for route_index in range(unit.path_index, unit.path.size()):
			remaining_route.append(unit.path[route_index])
		if not remaining_route.is_empty() and _is_route_outside_sacred_capture(unit.global_position, remaining_route, sacred_site):
			return

	# Stop any stale/unsafe scouting leg before calculating a replacement. This
	# also prevents aggressive auto-targeting from pulling recon through the site.
	if unit.current_state != UnitBase.State.IDLE:
		unit.command_stop()
	var route: PackedVector2Array = _get_sacred_recon_route(unit.global_position, recon_position)
	if route.is_empty() or not _is_route_outside_sacred_capture(unit.global_position, route, sacred_site):
		return
	unit.command_move_path(route)


func _get_sacred_recon_position(sacred_site: Node2D) -> Vector2:
	var outward: Vector2 = (_base_position - sacred_site.global_position).normalized()
	if outward == Vector2.ZERO:
		outward = Vector2.UP
	return sacred_site.global_position + outward * (_get_sacred_capture_world_radius(sacred_site) + SACRED_RECON_MARGIN)


func _get_sacred_recon_route(from_position: Vector2, recon_position: Vector2) -> PackedVector2Array:
	if game_map != null and game_map.has_method("get_navigation_world_path"):
		return game_map.call("get_navigation_world_path", from_position, recon_position, 4.0) as PackedVector2Array
	return PackedVector2Array([recon_position])


func _is_route_outside_sacred_capture(
	from_position: Vector2,
	route: PackedVector2Array,
	sacred_site: Node2D
) -> bool:
	if route.is_empty():
		return false
	var minimum_distance: float = _get_sacred_capture_world_radius(sacred_site) + SACRED_RECON_ROUTE_CLEARANCE
	var previous: Vector2 = from_position
	if previous.distance_to(sacred_site.global_position) <= minimum_distance:
		return false
	for waypoint in route:
		if waypoint.distance_to(sacred_site.global_position) <= minimum_distance:
			return false
		if _distance_from_point_to_segment(sacred_site.global_position, previous, waypoint) <= minimum_distance:
			return false
		previous = waypoint
	return true


func _is_outbound_sacred_recon_route(from_position: Vector2, route: PackedVector2Array, sacred_site: Node2D) -> bool:
	var clearance: float = _get_sacred_capture_world_radius(sacred_site) + SACRED_RECON_ROUTE_CLEARANCE
	if route.is_empty() or from_position.distance_to(sacred_site.global_position) > clearance:
		return false
	var cleared: bool = false
	var previous: Vector2 = from_position
	for waypoint: Vector2 in route:
		if cleared and _distance_from_point_to_segment(sacred_site.global_position, previous, waypoint) < clearance:
			return false
		if waypoint.distance_to(sacred_site.global_position) >= clearance:
			cleared = true
		previous = waypoint
	return cleared


func _distance_from_point_to_segment(point: Vector2, segment_start: Vector2, segment_end: Vector2) -> float:
	var segment: Vector2 = segment_end - segment_start
	var length_squared: float = segment.length_squared()
	if length_squared <= 0.0001:
		return point.distance_to(segment_start)
	var interpolation: float = clampf((point - segment_start).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_to(segment_start + segment * interpolation)


func _get_sacred_capture_world_radius(sacred_site: Node2D) -> float:
	var radius_tiles: float = float(sacred_site.get("capture_radius")) if sacred_site.get("capture_radius") != null else 3.0
	return radius_tiles * float(MapData.TILE_WIDTH)


func _check_sacred_site_strategy() -> bool:
	## Returns true when an active contest is important enough to suppress the
	## ordinary raid/attack plan for this decision tick.
	var sacred_site: Node2D = _get_sacred_site()
	if sacred_site == null:
		_release_objective_units()
		return false
	if _is_easy_sacred_response_delayed():
		return false

	const SITE_NEUTRAL: int = 0
	const SITE_CAPTURING: int = 1
	const SITE_CAPTURED: int = 2
	const SITE_CONTESTED: int = 3
	var site_state: int = int(sacred_site.get("state"))
	var owner: int = int(sacred_site.get("owning_player"))
	var site_threats: Array = _get_visible_site_threats(sacred_site)
	var enemy_claiming: bool = owner == enemy_id and site_state in [SITE_CAPTURING, SITE_CAPTURED, SITE_CONTESTED]
	var own_claim: bool = owner == player_id and site_state in [SITE_CAPTURING, SITE_CAPTURED, SITE_CONTESTED]
	var active_contest: bool = site_state == SITE_CONTESTED or not site_threats.is_empty()
	if not _uses_compact_population_policy() and sacred_site.has_method("victory_wake_remaining") and float(sacred_site.call("victory_wake_remaining")) > 120.0:
		# Round 2 E2: before the clock nears its opening the site only pays a
		# little gold. The army masses for the real fight instead of trickling
		# squads into the centre; a later claim is answered in force.
		if _objective_mode != ObjectiveMode.SCOUT:
			_release_objective_units()
		return false
	var policy_ready: bool = (
		_is_sacred_timing_ready()
		or enemy_claiming
		or active_contest
		or (own_claim and site_state == SITE_CAPTURED and GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD)
	)

	if not policy_ready:
		if _objective_mode != ObjectiveMode.SCOUT:
			_release_objective_units()
		return false

	var new_mode: ObjectiveMode = ObjectiveMode.CAPTURE
	var desired_force: int = int(SACRED_CAPTURE_FORCES.get(difficulty, 3))
	var blocks_offense: bool = false
	var urgent: bool = false
	if enemy_claiming or active_contest:
		new_mode = ObjectiveMode.CONTEST
		desired_force = int(SACRED_CONTEST_FORCES.get(difficulty, 5))
		blocks_offense = true
		urgent = true
		if owner == enemy_id and site_state == SITE_CAPTURED:
			var hold_time: float = float(sacred_site.get("victory_hold_time"))
			var held_time: float = float(sacred_site.get("victory_timer"))
			if hold_time - held_time <= 75.0:
				desired_force += 2
	elif owner == player_id and site_state == SITE_CAPTURED:
		new_mode = ObjectiveMode.DEFEND
		desired_force = int(SACRED_DEFENDER_FORCES.get(difficulty, 2))
	elif own_claim:
		new_mode = ObjectiveMode.CAPTURE

	if _uses_compact_population_policy():
		var limit: int = GameManager.get_player_population_limit(player_id)
		# One Scout can secure an uncontested site. Keep combat units available
		# for actual pressure instead of parking most of a small army as guards.
		if new_mode == ObjectiveMode.CAPTURE:
			desired_force = 1
		elif new_mode == ObjectiveMode.DEFEND:
			desired_force = 1 if limit <= 30 else 2
		else:
			# A mature compact army must commit to the contested battlefield rather
			# than lose three replacements at a time while the rest wait at home.
			# The last two minutes of a hostile hold justify the full combat force.
			var fighters: int = _get_fighting_units().size()
			desired_force = maxi(_get_attack_threshold(), ceili(float(fighters) * 0.75))
			if owner == enemy_id and site_state == SITE_CAPTURED:
				var remaining_hold: float = float(sacred_site.get("victory_hold_time")) - float(sacred_site.get("victory_timer"))
				if remaining_hold <= 120.0:
					desired_force = maxi(desired_force, fighters)
		if _uses_easy_learning_policy():
			# A contested/near-expiry clock must not silently turn Easy into the
			# Medium all-army response. A Scout can still capture an empty site.
			desired_force = mini(desired_force, SkirmishData.get_easy_pressure_squad_size(_game_time))
	elif _uses_easy_site_squads() and new_mode == ObjectiveMode.DEFEND:
		# Keep the small contest squad nearby instead of dispersing it after
		# each skirmish. One stays inside the ring even when the others engage.
		desired_force = int(SACRED_CONTEST_FORCES[Difficulty.EASY])
	elif _uses_large_army_objective_policy() and new_mode == ObjectiveMode.CONTEST:
		var fighters: int = _get_fighting_units().size()
		desired_force = maxi(_get_attack_threshold(), ceili(float(fighters) * 0.75))
		# A contest needs a real army, but does not own every spare fighter until
		# the hostile victory clock becomes urgent. The existing field-wave seam
		# can use only the surplus left after objective and home-reserve assignment.
		urgent = enemy_claiming and float(sacred_site.get("victory_hold_time")) - float(sacred_site.get("victory_timer")) <= 120.0
		blocks_offense = urgent
		if urgent:
			desired_force = maxi(desired_force, fighters)
		# Round 2 E: an army that owns the site and clearly outguns the raiders
		# answers them with a matched force and keeps attacking with the rest; a
		# side that is clearly outgunned at the site masses at home instead of
		# feeding soldiers in one at a time, until the hostile clock is urgent.
		var threat_strength: float = _evaluate_units_strength(site_threats)
		var own_strength: float = _evaluate_units_strength(_get_fighting_units())
		if own_claim and threat_strength > 0.0 and own_strength > threat_strength * 2.0:
			desired_force = clampi(ceili(float(fighters) * minf(1.0, 1.6 * threat_strength / own_strength)), 4, fighters)
			blocks_offense = false
		elif enemy_claiming and not urgent and own_strength < threat_strength * 0.9:
			_release_objective_units()
			_objective_mode = ObjectiveMode.NONE
			_last_strategy_decision = "mass_before_contest"
			return false
	var mode_changed: bool = new_mode != _objective_mode
	_objective_mode = new_mode
	_assign_objective_force(sacred_site, desired_force, urgent, mode_changed, site_threats)
	match _objective_mode:
		ObjectiveMode.CAPTURE:
			_last_strategy_decision = "capture_sacred_site"
		ObjectiveMode.CONTEST:
			_last_strategy_decision = "contest_sacred_site"
		ObjectiveMode.DEFEND:
			_last_strategy_decision = "defend_sacred_site"
		_:
			pass
	return blocks_offense


func _assign_objective_force(
	sacred_site: Node2D,
	desired_force: int,
	urgent: bool,
	mode_changed: bool,
	site_threats: Array
) -> void:
	var all_military: Array = _get_military_units()
	var reserve: Array = _get_base_reserve_units(all_military)
	var share_large_contest: bool = _uses_large_army_objective_policy() and _objective_mode == ObjectiveMode.CONTEST and not urgent
	var candidates: Array = []
	for unit in all_military:
		if not is_instance_valid(unit):
			continue
		var hp_ratio: float = unit.hp / maxf(1.0, unit.max_hp)
		# There is no healing system in this iteration. Permanently excluding
		# wounded units from an urgent contest can immobilize a full-pop army and
		# prevent both fighting and paid replacements for the rest of the match.
		if hp_ratio <= 0.4 and not urgent and not share_large_contest:
			continue
		if _objective_mode == ObjectiveMode.CONTEST and unit.unit_type == UnitData.UnitType.SCOUT and not _get_fighting_units().is_empty():
			continue
		if unit in reserve:
			continue
		if not urgent and unit in _attack_wave_units and not share_large_contest:
			continue
		candidates.append(unit)

	# A required contest force can borrow the nominal reserve when necessary.
	# Otherwise a two-fighter opening would reserve both and send nobody. Real
	# home danger still preempts this entire objective seam before assignment.
	if (urgent or share_large_contest) and candidates.size() < desired_force:
		for unit in reserve:
			if unit not in candidates:
				candidates.append(unit)
			if share_large_contest and candidates.size() >= desired_force:
				break

	candidates.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		return _objective_candidate_score(a, sacred_site.global_position) > _objective_candidate_score(b, sacred_site.global_position)
	)
	var selected_count: int = mini(desired_force, candidates.size())
	var selected: Array = candidates.slice(0, selected_count)
	if (
		_uses_easy_site_squads() and _objective_mode == ObjectiveMode.CONTEST
		and int(sacred_site.get("owning_player")) == enemy_id and int(sacred_site.get("state")) == 2
		and is_finite(_easy_regroup_until) and _game_time >= _easy_regroup_until
	):
		# The saved -INF deadline means Easy has never lost a challenge. Leave
		# that first response alone. Only choose a new column at departure.
		if mode_changed:
			selected = _choose_easy_relief_squad(sacred_site, candidates, selected)
		elif _objective_units.size() == selected_count and _objective_units.all(func(unit: Variant) -> bool: return unit in candidates):
			# Retain the same soldiers and slots on the way in. A new recruit
			# closer to the site must not split a squad already marching.
			selected = _objective_units.duplicate()
	if _uses_easy_learning_policy() and not urgent:
		# Nonurgent capture/guard duties share the same fighter budget as an
		# active raid. A harmless Scout does not consume a combat squad slot.
		var fighter_room: int = maxi(0, SkirmishData.get_easy_pressure_squad_size(_game_time) - _get_attack_wave_survivors().size())
		selected.clear()
		for candidate: UnitBase in candidates:
			if selected.size() >= desired_force:
				break
			if candidate.unit_type != UnitData.UnitType.SCOUT and fighter_room <= 0:
				continue
			selected.append(candidate)
			if candidate.unit_type != UnitData.UnitType.SCOUT:
				fighter_room -= 1
	selected = _ensure_standard_sacred_guard(selected, all_military, reserve, sacred_site, desired_force)
	_objective_units = selected
	var easy_guard := _uses_easy_site_squads() and int(sacred_site.get("owning_player")) == player_id
	if easy_guard and _objective_mode == ObjectiveMode.CONTEST:
		for candidate in selected:
			if _is_armed_sacred_guard(candidate):
				_sacred_armed_guard = candidate
				break
	for unit in _objective_units:
		if is_instance_valid(unit) and unit is UnitBase:
			if easy_guard and unit == _sacred_armed_guard:
				if unit.stance != UnitBase.Stance.STAND_GROUND:
					unit.command_stop()  # Cancel any forced chase inherited from the fight.
					unit.stance = UnitBase.Stance.STAND_GROUND
			else:
				(unit as UnitBase).stance = UnitBase.Stance.AGGRESSIVE

	if urgent and _attack_in_progress:
		_clear_attack_wave()
	elif share_large_contest and _attack_in_progress:
		# Recall only the center's assigned members. Leave the surviving wave's
		# commands and lifecycle intact instead of resetting all offense each tick.
		var previous_wave_size: int = _attack_wave_units.size()
		for unit in _objective_units:
			_attack_wave_units.erase(unit)
		if _attack_wave_units.is_empty():
			_clear_attack_wave()
		elif _attack_wave_units.size() < previous_wave_size:
			# The recalled front unit may own the old closest-distance record.
			# Measure the survivors from here so normal forward travel is not
			# mistaken for a stalled wave. Unchanged assignments retain the timer.
			_attack_wave_best_distance = _get_closest_wave_distance(_attack_wave_units, _attack_wave_target_position)
			_attack_wave_last_progress_time = _game_time
	if _uses_easy_learning_policy():
		# A redirect must recall the old wave, not leave it attacking alongside
		# a newly selected objective squad after its tracking array is cleared.
		_recall_easy_unassigned_units(_objective_units + _attack_wave_units)
	_issue_objective_orders(sacred_site, urgent, mode_changed, site_threats)


func _choose_easy_relief_squad(site: Node2D, candidates: Array, usual: Array) -> Array:
	# A lone rider can die and trigger the next retreat before the foot
	# soldiers reach the ring. Estimate travel from our own positions and
	# speeds only. Do not wait for production or peek at routes through fog.
	if usual.size() < 3 or candidates.size() <= usual.size():
		return usual
	var radius := _get_sacred_capture_world_radius(site)
	var arrival: Dictionary = {}
	for unit: UnitBase in candidates:
		if unit.speed <= 0.0:
			return usual
		arrival[unit] = (unit.global_position.distance_to(site.global_position) - radius) / unit.speed
	var earlier := func(a: UnitBase, b: UnitBase) -> bool: return arrival[a] < arrival[b]
	var original := usual.duplicate()
	original.sort_custom(earlier)
	var lead: float = arrival[original[0]]
	# Preserve imminent contact and a vanguard already arriving together.
	if lead <= _decision_interval or arrival[original[1]] - lead <= _decision_interval:
		return usual
	var ready := candidates.filter(func(unit: UnitBase) -> bool:
		return not _healing_ids.has(unit.get_instance_id()) and unit.current_state != UnitBase.State.ATTACKING
	)
	ready.sort_custom(earlier)
	var remaining := float(site.get("victory_hold_time")) - float(site.get("victory_timer"))
	for start in range(ready.size() - usual.size() + 1):
		var last: float = arrival[ready[start + usual.size() - 1]]
		if last >= remaining:
			break
		if last - arrival[ready[start]] <= _decision_interval:
			return ready.slice(start, start + usual.size())
	return usual


func _ensure_standard_sacred_guard(selected: Array, military: Array, reserve: Array, site: Node2D, desired_force: int) -> Array:
	_sacred_armed_guard = null
	if GameManager.get_match_mode() != SkirmishData.MatchMode.STANDARD or _objective_mode != ObjectiveMode.DEFEND:
		return selected
	if int(site.get("owning_player")) != player_id or int(site.get("state")) != 2:
		return selected
	# Home danger has priority even when this helper is called outside the normal
	# defense-first decision seam. Never borrow a current home reserve.
	if _has_recent_defense_threat() or not _find_defense_threats().is_empty():
		return selected
	var room: int = 64
	if _uses_easy_learning_policy():
		room = maxi(0, SkirmishData.get_easy_pressure_squad_size(_game_time) - _get_attack_wave_survivors().size())
	var guard: UnitBase = null
	if room > 0:
		for candidate in selected:
			if _is_armed_sacred_guard(candidate):
				guard = candidate as UnitBase
				break
		if guard == null:
			var healthy: Array = []
			var wounded: Array = []
			for candidate in military:
				if not _is_armed_sacred_guard(candidate) or candidate in reserve or candidate in _attack_wave_units:
					continue
				if candidate.hp / maxf(1.0, candidate.max_hp) > 0.4:
					healthy.append(candidate)
				else:
					wounded.append(candidate)
			var available: Array = healthy if not healthy.is_empty() else wounded
			available.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
				return _objective_candidate_score(a, site.global_position) > _objective_candidate_score(b, site.global_position)
			)
			if not available.is_empty():
				guard = available[0] as UnitBase
	# A full army cannot train its way out of a Scout-only guard while every
	# fighter is tracked by a raid. Recall at most one nearest eligible raider.
	if guard == null and not GameManager.can_reserve_population(player_id, 1):
		var raiders: Array = []
		for candidate in _attack_wave_units:
			if _is_armed_sacred_guard(candidate) and candidate not in reserve:
				raiders.append(candidate)
		raiders.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
			return a.global_position.distance_squared_to(site.global_position) < b.global_position.distance_squared_to(site.global_position)
		)
		if not raiders.is_empty():
			guard = raiders[0] as UnitBase
			_attack_wave_units.erase(guard)
			if _attack_wave_units.is_empty():
				_clear_attack_wave()
	if guard == null:
		return selected
	_sacred_armed_guard = guard
	selected.erase(guard)
	selected.push_front(guard)
	selected = selected.slice(0, desired_force)
	if _uses_easy_learning_policy():
		room = maxi(0, SkirmishData.get_easy_pressure_squad_size(_game_time) - _get_attack_wave_survivors().size())
		var bounded: Array = []
		for candidate in selected:
			if _is_armed_sacred_guard(candidate):
				if room <= 0:
					continue
				room -= 1
			bounded.append(candidate)
		selected = bounded
	return selected


func _is_armed_sacred_guard(unit: Variant) -> bool:
	return is_instance_valid(unit) and unit is UnitBase and unit.player_owner == player_id and unit.current_state != UnitBase.State.DEAD and unit.hp > 0.0 and unit.damage > 0.0 and unit.unit_type not in [UnitData.UnitType.SCOUT, UnitData.UnitType.VILLAGER]


func _may_keep_wounded_sacred_guard(unit: UnitBase) -> bool:
	if unit != _sacred_armed_guard or unit not in _objective_units or _objective_mode != ObjectiveMode.DEFEND:
		return false
	if GameManager.get_match_mode() != SkirmishData.MatchMode.STANDARD:
		return false
	var site: Node2D = _get_sacred_site()
	return site != null and int(site.get("owning_player")) == player_id and int(site.get("state")) == 2 and _get_visible_site_threats(site).is_empty() and not _has_recent_defense_threat() and _find_defense_threats().is_empty()


func _objective_candidate_score(unit: UnitBase, site_position: Vector2) -> float:
	var score: float = -unit.global_position.distance_to(site_position)
	if unit in _objective_units:
		score += 800.0
	if unit.unit_type == UnitData.UnitType.SCOUT:
		score += 320.0 if _objective_mode != ObjectiveMode.CONTEST else -160.0
	else:
		score += _evaluate_unit_combat_strength(unit) * 0.02
	return score


func _issue_objective_orders(
	sacred_site: Node2D,
	urgent: bool,
	mode_changed: bool,
	site_threats: Array
) -> void:
	var refresh_orders: bool = _game_time - _objective_order_time >= SACRED_SITE_ORDER_REFRESH
	var issued_order: bool = false
	var target_allocations: Dictionary = {}
	for index in _objective_units.size():
		var unit: UnitBase = _objective_units[index] as UnitBase
		if not is_instance_valid(unit):
			continue
		var angle: float = TAU * float(index) / float(maxi(1, _objective_units.size()))
		var slot_position: Vector2 = sacred_site.global_position + Vector2.from_angle(angle) * 38.0
		if unit == _sacred_armed_guard and _uses_easy_site_squads():
			var returning := unit.current_state == UnitBase.State.MOVING and unit.move_target.distance_to(sacred_site.global_position) <= SACRED_SITE_HOLD_RADIUS
			if not returning and unit.global_position.distance_to(sacred_site.global_position) > SACRED_SITE_HOLD_RADIUS:
				unit.command_move(slot_position)
			continue
		# A Sacred contest authorizes fighting around the site, not chasing a
		# retreating defender into its home during the opening raid grace period.
		var current_target: Node2D = unit.attack_target if is_instance_valid(unit.attack_target) else unit.attack_building_target
		if is_instance_valid(current_target) and (
			not _is_enemy_currently_visible(current_target)
			or current_target.global_position.distance_to(sacred_site.global_position) > SACRED_SITE_THREAT_RADIUS
		):
			unit.command_attack_move(slot_position)
			issued_order = true
			continue
		if _objective_mode == ObjectiveMode.CONTEST and not site_threats.is_empty() and unit.damage > 0.0:
			var threat: UnitBase = _choose_counter_target(unit, site_threats, target_allocations)
			if threat == null:
				continue
			var already_fighting_threat: bool = unit.current_state == UnitBase.State.ATTACKING and unit.attack_target == threat
			if is_instance_valid(threat) and not already_fighting_threat and (urgent or mode_changed or refresh_orders or unit.current_state == UnitBase.State.IDLE):
				unit.command_attack(threat)
				issued_order = true
			continue

		var outside_hold_area: bool = unit.global_position.distance_to(sacred_site.global_position) > SACRED_SITE_HOLD_RADIUS
		var heading_elsewhere: bool = (
			unit.current_state == UnitBase.State.MOVING
			and unit.move_target.distance_to(sacred_site.global_position) > SACRED_SITE_HOLD_RADIUS
		)
		var already_heading_to_site: bool = unit.current_state == UnitBase.State.MOVING and not heading_elsewhere
		var needs_urgent_advance: bool = urgent and outside_hold_area and not already_heading_to_site and unit.current_state != UnitBase.State.ATTACKING
		if mode_changed or heading_elsewhere or needs_urgent_advance or (outside_hold_area and (refresh_orders or unit.current_state == UnitBase.State.IDLE)):
			unit.command_attack_move(slot_position)
			issued_order = true
	if issued_order:
		_objective_order_time = _game_time


func _get_visible_site_threats(sacred_site: Node2D) -> Array:
	var threats: Array = []
	for enemy in _get_visible_enemies():
		if enemy.global_position.distance_to(sacred_site.global_position) <= SACRED_SITE_THREAT_RADIUS:
			threats.append(enemy)
	return threats


func _get_sacred_site() -> Node2D:
	if game_map == null:
		return null
	var candidate: Variant = game_map.get("sacred_site")
	if candidate is Node2D and is_instance_valid(candidate):
		return candidate as Node2D
	return null


func _release_objective_units() -> void:
	_objective_units.clear()
	_sacred_armed_guard = null
	_objective_mode = ObjectiveMode.NONE
	_objective_order_time = -INF


func _micro_damaged_units() -> void:
	var fallback_point: Vector2 = _base_position.lerp(_staging_point, 0.55)
	var heals_at_home: bool = not _uses_compact_population_policy()
	if heals_at_home:
		# Round 2 E: wounded soldiers walk to their Town Center, where calm units
		# regenerate (Garrison.HOME_HEAL_RADIUS_TILES), and rejoin when whole.
		var outward: Vector2 = _staging_point - _base_position
		fallback_point = _base_position + (outward.normalized() if outward.length() > 1.0 else Vector2.DOWN) * float(MapData.TILE_WIDTH) * 2.5
	for unit in _get_military_units():
		if not is_instance_valid(unit):
			continue
		if unit.unit_type in [UnitData.UnitType.SIEGE, UnitData.UnitType.SCOUT]:
			continue
		var unit_id: int = unit.get_instance_id()
		var hp_ratio: float = unit.hp / maxf(1.0, unit.max_hp)
		if _healing_ids.has(unit_id):
			if hp_ratio >= HEAL_RESUME_RATIO:
				_healing_ids.erase(unit_id)
			elif unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(fallback_point) > 64.0:
				unit.command_move(fallback_point)
			continue
		if (_uses_compact_population_policy() or _uses_large_army_objective_policy()) and _objective_mode == ObjectiveMode.CONTEST and unit in _objective_units:
			continue  # Urgent committed forces must not have every attack canceled by micro.
		if hp_ratio > HEAL_RETREAT_RATIO:
			continue
		if _may_keep_wounded_sacred_guard(unit):
			continue  # A safe guard must not retreat forever.
		if heals_at_home:
			_healing_ids[unit_id] = true
			_attack_wave_units.erase(unit)
			_raid_units.erase(unit)
			_objective_units.erase(unit)
		if unit.global_position.distance_to(fallback_point) < 48.0:
			continue
		unit.command_move(fallback_point)


# ═════════════════════════════════════════════════════════════════════════
#  ROUND 2 E: FARMS, BOAR, RAIDS
# ═════════════════════════════════════════════════════════════════════════

func _respects_age_reserve(cost: Dictionary) -> bool:
	## Round 2 E: while saving for an age, a purchase may go ahead if it leaves
	## the age-up's food and gold untouched (most buildings and many units are
	## paid in wood). The compact policy keeps its strict freeze (false).
	if _uses_compact_population_policy():
		return false
	if not _saving_for_age_up:
		return true
	var age_cost: Dictionary = GameManager.get_age_up_cost(player_id, GameManager.get_player_age(player_id) + 1)
	for resource: String in age_cost:
		var spend: int = int(cost.get(resource, 0))
		if spend > 0 and ResourceManager.get_resource(player_id, resource) - spend < int(age_cost[resource]):
			return false
	return true


func _prefers_town_center_targets() -> bool:
	return _prefer_town_centers


func _compute_prefers_town_center_targets() -> bool:
	## An AI that is clearly ahead (siege in the field, or a full later wave
	## stronger than what it can see) aims its waves at Town Centers.
	if _uses_compact_population_policy():
		return false
	if not _may_assault_town_centers():
		return false
	var fighters: Array = _get_fighting_units()
	for unit: UnitBase in fighters:
		if unit.unit_type == UnitData.UnitType.SIEGE:
			return true
	return fighters.size() >= 14 and _evaluate_units_strength(fighters) > 1.5 * _evaluate_enemy_visible_strength()


func _may_assault_town_centers() -> bool:
	## Round 2 E2: no difficulty below Hard razes a Town Center in the opening.
	if _uses_compact_population_policy():
		return true
	return _game_time >= float(TC_ASSAULT_START_SECONDS.get(difficulty, 630.0))


func _hold_off_town_centers() -> void:
	## Before _may_assault_town_centers(), soldiers that auto-acquired an enemy
	## Town Center turn to the nearest other visible enemy building, or regroup.
	if _may_assault_town_centers():
		return
	var others: Array = []
	for building: BuildingBase in _get_visible_enemy_buildings():
		if building.building_type != BuildingData.BuildingType.TOWN_CENTER and building.state != BuildingBase.State.DESTROYED:
			others.append(building)
	for unit: UnitBase in _get_fighting_units():
		var target: Variant = unit.get("attack_building_target")
		if not (target is BuildingBase) or not is_instance_valid(target) or (target as BuildingBase).building_type != BuildingData.BuildingType.TOWN_CENTER or (target as BuildingBase).player_owner == player_id:
			continue
		var best: BuildingBase = null
		var best_distance: float = INF
		for building: BuildingBase in others:
			var distance: float = building.global_position.distance_to(unit.global_position)
			if distance < best_distance:
				best_distance = distance
				best = building
		if best != null and best_distance < 520.0:
			unit.command_attack_building(best)
		else:
			_attack_wave_units.erase(unit)
			unit.command_move(_staging_point)


func _check_farm_reseeds() -> void:
	## Finite Farms: replant one fallow Farm per decision once the bank holds
	## FARM_RESEED_WOOD. Its idle farmer is recalled by FarmPlots.reseed.
	if ResourceManager.get_resource(player_id, "wood") < FARM_RESEED_WOOD:
		return
	for entry: Variant in _get_buildings_of_type(BuildingData.BuildingType.FARM):
		var farm: BuildingBase = entry as BuildingBase
		if not is_instance_valid(farm) or farm.state != BuildingBase.State.ACTIVE or not farm.farm_fallow:
			continue
		if FarmPlots.reseed(farm).is_empty():
			_last_economy_action = "reseed_farm"
			return


func _get_boar_target() -> WildlifeNode:
	if _boar_target_ref == null:
		return null
	var boar: WildlifeNode = _boar_target_ref.get_ref() as WildlifeNode
	return boar if is_instance_valid(boar) and boar.is_inside_tree() else null


func _check_boar_hunt() -> void:
	## Hard lures a boar under the Town Center with one villager; Medium sends a
	## party of BOAR_PARTY_SIZE; Easy leaves boars alone (as a new player might).
	if difficulty == Difficulty.EASY or _uses_compact_population_policy() or game_map == null:
		return
	var boar: WildlifeNode = _get_boar_target()
	if boar != null:
		_manage_boar_hunt(boar)
		return
	_boar_target_ref = null
	if _game_time < BOAR_HUNT_START_SECONDS or _is_under_pressure or _boars_handled >= WildlifeData.BOAR_COUNT:
		return
	if _get_villagers().size() < BOAR_PARTY_SIZE + 3:
		return
	var director: WildlifeDirector = WildlifeDirector.of(game_map)
	if director == null:
		return
	var best: WildlifeNode = null
	var best_distance: float = float(MapData.TILE_WIDTH) * BOAR_HUNT_RADIUS_TILES
	for node: WildlifeNode in director.get_nodes(WildlifeData.BOAR):
		if not node.is_fighting() or node.mood == WildlifeNode.Mood.ENRAGED:
			continue
		if not bool(game_map.call("is_entity_visible_to_player", node, player_id)):
			continue
		var distance: float = node.global_position.distance_to(_base_position)
		if distance < best_distance:
			best_distance = distance
			best = node
	if best == null:
		return
	var hunters: Array = _pick_boar_hunters(best, 1 if difficulty != Difficulty.EASY else BOAR_PARTY_SIZE)
	if hunters.is_empty():
		return
	_boar_target_ref = weakref(best)
	_boar_started_at = _game_time
	_boar_hunter_ids.clear()
	_boar_lure_returning = false
	_boar_lure_id = (hunters[0] as UnitBase).get_instance_id() if difficulty != Difficulty.EASY else 0
	# H: a party walks up together and strikes together. Ordered straight onto
	# the boar, the first to arrive fought alone and often died (live wildlife
	# telemetry: ~2 AI villagers per match).
	_boar_party_assembling = _boar_lure_id == 0
	var muster: Vector2 = best.global_position + (_base_position - best.global_position).normalized() * BOAR_MUSTER_DISTANCE
	for hunter: Variant in hunters:
		_boar_hunter_ids.append((hunter as UnitBase).get_instance_id())
		if _boar_party_assembling:
			(hunter as Villager).command_move(muster)
		else:
			(hunter as Villager).command_gather(best)
	_last_economy_action = "boar_lure" if _boar_lure_id != 0 else "boar_hunt"


func _pick_boar_hunters(boar: WildlifeNode, count: int) -> Array:
	var candidates: Array = []
	for entry: Variant in _get_villagers():
		var villager: Villager = entry as Villager
		if villager == null or _is_worker_retreating(villager) or villager.carried_amount > 0:
			continue
		if villager.current_state not in [UnitBase.State.IDLE, UnitBase.State.GATHERING]:
			continue
		candidates.append(villager)
	candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
		var a_food: int = 0 if str(a.carried_resource_type) == "food" else 1
		var b_food: int = 0 if str(b.carried_resource_type) == "food" else 1
		if a_food != b_food:
			return a_food < b_food
		return a.global_position.distance_squared_to(boar.global_position) < b.global_position.distance_squared_to(boar.global_position))
	return candidates.slice(0, mini(count, candidates.size()))


func _boar_villager(instance_id: int) -> Villager:
	var unit: Villager = instance_from_id(instance_id) as Villager if instance_id != 0 and is_instance_id_valid(instance_id) else null
	return unit if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD else null


func _manage_boar_hunt(boar: WildlifeNode) -> void:
	if not boar.is_fighting():
		# Felled: a few food workers butcher the carcass, then the hunt is over.
		var butchers: int = 0
		for hunter_id: Variant in _boar_hunter_ids:
			var hunter: Villager = _boar_villager(int(hunter_id))
			if hunter != null and hunter.gather_target == boar:
				butchers += 1
		for extra: Variant in _pick_boar_hunters(boar, maxi(0, 3 - butchers)):
			(extra as Villager).command_gather(boar)
		_boar_target_ref = null
		_boar_hunter_ids.clear()
		_boar_lure_id = 0
		_boars_handled += 1
		return
	if _game_time - _boar_started_at > 75.0:
		# Something went wrong (blocked path, lost lurer): give it up for now.
		_boar_target_ref = null
		_boar_hunter_ids.clear()
		_boar_lure_id = 0
		_boars_handled += 1
		return
	if _boar_lure_id == 0:
		if _boar_party_assembling:
			# Medium: strike once every hunter has mustered (or the boar woke).
			var party: Array[Villager] = []
			var waiting: bool = false
			for hunter_id: Variant in _boar_hunter_ids:
				var hunter: Villager = _boar_villager(int(hunter_id))
				if hunter == null:
					continue
				party.append(hunter)
				if hunter.current_state == UnitBase.State.MOVING:
					waiting = true
			if not waiting or boar.mood == WildlifeNode.Mood.ENRAGED or _game_time - _boar_started_at > 25.0:
				_boar_party_assembling = false
				for hunter: Villager in party:
					hunter.command_gather(boar)
		return  # Medium: the party fights it where it stands.
	var lurer: Villager = _boar_villager(_boar_lure_id)
	if lurer == null:
		# The lurer fell: finish it with a party instead.
		_boar_lure_id = 0
		for hunter: Variant in _pick_boar_hunters(boar, BOAR_PARTY_SIZE):
			_boar_hunter_ids.append((hunter as UnitBase).get_instance_id())
			(hunter as Villager).command_gather(boar)
		return
	var town_center: Node2D = _find_nearest_own_town_center(boar.global_position)
	if town_center == null:
		return
	if boar.mood == WildlifeNode.Mood.ENRAGED and boar.get_target() == lurer:
		# I2: run to the Town Center's own doorstep on the boar's side (the
		# player's lure path). A point 1.8 tiles from the footprint's anchor
		# corner stood ~140 px off the far walls for seat 0's spawn side, out
		# of arrow range, and that lurer died fighting alone (~1 villager a
		# match, always seat 0: part of the seat-0 deficit in mirror matches).
		if not _boar_lure_returning:
			_boar_shelter = Garrison._pick_exit(town_center as BuildingBase, game_map, boar.global_position, {}) if town_center is BuildingBase else town_center.global_position
		var shelter: Vector2 = _boar_shelter
		if not _boar_lure_returning or (lurer.current_state != UnitBase.State.MOVING and lurer.global_position.distance_to(shelter) > 40.0):
			_boar_lure_returning = true
			lurer.command_move(shelter)
		elif lurer.global_position.distance_to(shelter) <= 40.0 and lurer.current_state == UnitBase.State.IDLE:
			lurer.command_gather(boar)  # Under the arrows: fight back.


func _find_nearest_own_town_center(position: Vector2) -> Node2D:
	var best: Node2D = null
	var best_distance: float = INF
	for entry: Variant in _get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER):
		var town_center: BuildingBase = entry as BuildingBase
		if not is_instance_valid(town_center) or town_center.state != BuildingBase.State.ACTIVE:
			continue
		var distance: float = town_center.global_position.distance_to(position)
		if distance < best_distance:
			best_distance = distance
			best = town_center
	return best


func _check_outrider_raid() -> void:
	## Mongols (Medium/Hard) send a pack of Outriders at enemy villagers from
	## Feudal on; Pillage turns every kill into gold.
	if difficulty == Difficulty.EASY or _uses_compact_population_policy():
		return
	if GameManager.get_player_civilization(player_id) != CivilizationData.Civilization.SUNSTRIDE_CLANS:
		return
	_raid_units = _raid_units.filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD and not _healing_ids.has((unit as UnitBase).get_instance_id()))
	if not _raid_units.is_empty():
		# Round 2 E2: a raid that meets a real defence, or has been worn down,
		# rides home to heal instead of bleeding riders one by one.
		var raid_strength: float = _evaluate_units_strength(_raid_units)
		var raid_center: Vector2 = _average_node_position(_raid_units)
		var defenders: Array = _get_visible_enemies().filter(func(enemy: Variant) -> bool:
			return (enemy as UnitBase).damage > 0.0 and (enemy as UnitBase).unit_type != UnitData.UnitType.VILLAGER and (enemy as Node2D).global_position.distance_to(raid_center) <= 320.0)
		var raid_hp: float = 0.0
		var raid_max_hp: float = 0.0
		for unit: Variant in _raid_units:
			raid_hp += (unit as UnitBase).hp
			raid_max_hp += (unit as UnitBase).max_hp
		if _raid_units.size() < 3 or raid_hp < raid_max_hp * 0.55 or _evaluate_units_strength(defenders) > raid_strength * 0.8:
			for unit: Variant in _raid_units:
				(unit as UnitBase).command_move(_staging_point)
			_raid_units.clear()
			_last_raid_time = _game_time
			_last_strategy_decision = "raid_retreat"
			return
		var idle: int = 0
		for unit: Variant in _raid_units:
			if (unit as UnitBase).current_state == UnitBase.State.IDLE:
				idle += 1
		if idle * 2 >= _raid_units.size() and _game_time - _last_raid_time > 20.0:
			var target: Vector2 = _find_raid_target()
			if target != Vector2(-1, -1) and _raid_units.size() >= 3 and _game_time - _last_raid_time < 60.0:
				_issue_attack_orders(_raid_units, target)
			else:
				_raid_units.clear()  # Back to the army.
		return
	if GameManager.get_player_age(player_id) < 2 or _is_under_pressure or _game_time - _last_raid_time < RAID_COOLDOWN_SECONDS:
		return
	# Round 2 E2: riders raid only from a surplus; the main army keeps its size
	# (an early raid used to leave the Mongol army short for the first battle).
	if _get_fighting_units().size() < _get_attack_threshold() + RAID_PARTY_SIZE or _has_recent_defense_threat():
		return
	var riders: Array = []
	for unit: Variant in _get_field_military([]):
		if (unit as UnitBase).unit_type == UnitData.UnitType.CAVALRY and (unit as UnitBase).current_state == UnitBase.State.IDLE and unit not in _attack_wave_units and (unit as UnitBase).hp >= (unit as UnitBase).max_hp * 0.8:
			riders.append(unit)  # E2: only healthy riders go raiding.
	if riders.size() < RAID_PARTY_SIZE:
		return
	var raid_target: Vector2 = _find_raid_target()
	if raid_target == Vector2(-1, -1):
		return
	_raid_units = riders.slice(0, RAID_PARTY_SIZE)
	_issue_attack_orders(_raid_units, raid_target)
	_last_raid_time = _game_time
	ai_attack_launched.emit(_raid_units, raid_target)
	_last_strategy_decision = "outrider_raid"


func _find_raid_target() -> Vector2:
	## The best remembered enemy villager, else the known enemy start.
	var best: Vector2 = Vector2(-1, -1)
	var best_score: float = -INF
	# Round 2 E2: prefer workers away from Town Center and tower arrows.
	var guarded: Array[Vector2] = []
	if map_generator:
		guarded.append(_tile_to_world(_get_symmetric_enemy_spawn_tile()))
	for building: BuildingBase in _get_visible_enemy_buildings():
		if building.tower_attack_damage > 0 and building.state == BuildingBase.State.ACTIVE:
			guarded.append(building.global_position)
	for enemy: Variant in _get_visible_enemies():
		if (enemy as UnitBase).unit_type == UnitData.UnitType.VILLAGER:
			var score: float = -enemy.global_position.distance_to(_base_position)
			for anchor: Vector2 in guarded:
				if enemy.global_position.distance_to(anchor) < float(MapData.TILE_WIDTH) * 7.0:
					score -= 2000.0
			if score > best_score:
				best_score = score
				best = enemy.global_position
	if best != Vector2(-1, -1):
		return best
	var memory: Dictionary = _find_best_enemy_memory()
	if not memory.is_empty():
		return memory.get("position", Vector2(-1, -1))
	return _tile_to_world(_get_symmetric_enemy_spawn_tile()) if map_generator else Vector2(-1, -1)


# ═════════════════════════════════════════════════════════════════════════
#  ATTACK / DEFENSE
# ═════════════════════════════════════════════════════════════════════════

func _check_attack_or_defend() -> void:
	# A current or very recent threat to any critical home structure overrides
	# map objectives and offense. This prevents armies from marching away while
	# production, population, or drop-off infrastructure is being dismantled.
	var defense_threats: Array = _find_defense_threats()
	# Round 2 E2: a raid that the soldiers already at home can answer does not
	# recall a field army (a lone rider used to pull 30 soldiers back home).
	var home_defenders: Array = []
	if not _uses_compact_population_policy() and (_attack_in_progress or not _objective_units.is_empty()):
		home_defenders = _get_fighting_units().filter(func(unit: Variant) -> bool: return unit not in _attack_wave_units and unit not in _objective_units)
	var local_defense: bool = not home_defenders.is_empty() and _evaluate_units_strength(home_defenders) >= 1.5 * _evaluate_units_strength(defense_threats)
	if not defense_threats.is_empty():
		if local_defense:
			_rally_defense(defense_threats, home_defenders)
			_last_strategy_decision = "local_defense"
		else:
			_clear_attack_wave()
			_release_objective_units()
			_rally_defense(defense_threats)
			_last_strategy_decision = "base_defense"
			return
	elif _has_recent_defense_threat():
		if local_defense or (not _uses_compact_population_policy() and _attack_in_progress):
			_rally_defense([], home_defenders)
		else:
			_rally_defense([])
			_last_strategy_decision = "search_last_base_threat"
			return
	if _waiting_for_easy_site_squad():
		# A normal field wave would immediately reacquire the very same fight.
		# Keep any live home defence orders ahead of this retreat.
		if defense_threats.is_empty() and not _has_recent_defense_threat():
			_clear_attack_wave()
			_release_objective_units()
			_recall_easy_unassigned_units([])
			_last_strategy_decision = "regroup_for_site"
		return
	if _uses_easy_learning_policy() and _game_time < _easy_regroup_until:
		_clear_attack_wave()
		_release_objective_units()
		_recall_easy_unassigned_units([])
		_last_strategy_decision = "learning_regroup"
		return

	if _check_sacred_site_strategy():
		return

	# Objective guards and a small home reserve are deliberately omitted from
	# ordinary raids. Difficulty changes cadence and commitment, not resources.
	var reserve: Array = _get_base_reserve_units(_get_military_units())
	_rally_base_reserve(reserve)
	var military: Array = _get_field_military(reserve)
	military = _check_shrine_strategy(military)
	if _uses_easy_learning_policy():
		# Keep the already assigned squad coherent. Reserves must not join merely
		# because the battlefield or a retreating defender came into sight.
		var pressure_room: int = maxi(0, SkirmishData.get_easy_pressure_squad_size(_game_time) - _count_easy_objective_fighters())
		military = _get_attack_wave_survivors().slice(0, pressure_room) if _attack_in_progress else military.slice(0, pressure_room)
		if _attack_in_progress:
			_attack_wave_units = military.duplicate()
		_recall_easy_unassigned_units(_attack_wave_units + _objective_units)
	var threshold: int = _get_attack_threshold()
	var own_strength: float = maxf(1.0, _evaluate_units_strength(military))
	var visible_enemy_strength: float = _evaluate_enemy_visible_strength()

	if _attack_in_progress:
		if not _refresh_attack_wave_lifecycle():
			# Ended waves get one decision interval to settle before the same
			# survivors (or a replacement army) can launch again.
			return
		# Check if we should retreat
		var outmatched: bool = visible_enemy_strength > own_strength * 1.2 and visible_enemy_strength > 180.0
		var retreat_floor: int = maxi(2, int(threshold * _retreat_threshold))
		if difficulty == Difficulty.EASY and not _uses_compact_population_policy():
			# K: Easy judges the wave it sent (not soldiers left at home) and
			# turns back early, so a new player's defence feels like a win.
			var wave: Array = _get_attack_wave_survivors()
			military = wave
			outmatched = visible_enemy_strength > maxf(1.0, _evaluate_units_strength(wave)) * EASY_OUTMATCHED_RATIO and visible_enemy_strength > 60.0
			retreat_floor = maxi(2, ceili(float(_get_easy_wave_size()) * EASY_RETREAT_SHARE))
		if military.size() < retreat_floor or outmatched:
			_retreat_army()
			_clear_attack_wave()
			_last_strategy_decision = "retreat"
		return

	# Gather idle military at staging point
	var idle_military: Array = _get_idle_units_from(military)
	for unit in idle_military:
		_move_to_assembly_slot(unit, _staging_point)

	# Easy/Medium give mobile players time to build a paid economy and defenders.
	# Visible home defense and eligible Sacred contests were handled above, so
	# this pacing gate only delays ordinary raids while production/recon continue.
	if _uses_compact_population_policy():
		var raid_start: float = float(SkirmishData.AI_RAID_START_SECONDS.get(difficulty, 240.0))
		if _game_time < raid_start:
			_last_strategy_decision = "opening_staging"
			return
		var raid_cooldown: float = float(SkirmishData.AI_RAID_COOLDOWN_SECONDS.get(difficulty, 75.0))
		if raid_cooldown > 0.0 and _game_time - _last_field_attack_time < raid_cooldown:
			_last_strategy_decision = "regrouping"
			return

	# Difficulty-specific timed aggression can launch even with a small army.
	var force_attack_time: float = 180.0
	match difficulty:
		Difficulty.EASY: force_attack_time = 300.0
		Difficulty.MEDIUM: force_attack_time = 180.0
		Difficulty.HARD: force_attack_time = 120.0

	var force_attack: bool = _game_time >= force_attack_time and military.size() >= 3
	if not _uses_compact_population_policy():
		# Round 2 E: first fights at about 4-6 minutes, with a real squad.
		match difficulty:
			Difficulty.EASY: force_attack_time = 420.0
			Difficulty.MEDIUM: force_attack_time = 300.0
			Difficulty.HARD: force_attack_time = 255.0
		match difficulty:
			Difficulty.EASY: force_attack_time = EASY_FIRST_ATTACK_SECONDS  # K: Easy's first push waits for 14:00.
		# Round 2 E2: the threshold measures the whole army (guards, healers and
		# shrine pickets included); the free field army then marches. Healing
		# soldiers above HEAL_JOIN_RATIO rejoin for the push.
		var army_size: int = _get_fighting_units().size()
		force_attack = _game_time >= force_attack_time and military.size() >= maxi(4, ceili(float(threshold) * 0.75)) and not _has_launched_field_attack
		# An army that stopped growing below its threshold (housing, income or
		# losses) goes anyway once it holds 70% of it.
		if army_size > _mass_peak:
			_mass_peak = army_size
			_mass_peak_time = _game_time
		if _has_launched_field_attack and army_size >= maxi(6, ceili(float(threshold) * 0.7)) and _game_time - _mass_peak_time >= MASS_STALL_SECONDS:
			force_attack = true
		if army_size >= threshold:
			force_attack = true
		if not _has_launched_field_attack and _game_time < force_attack_time:
			_last_strategy_decision = "opening_staging"
			return  # E2: no field wave before the difficulty's first-fight time (Easy 14:00).
		if difficulty == Difficulty.EASY and _game_time - _last_field_attack_time < EASY_WAVE_REST_SECONDS + 60.0:
			_last_strategy_decision = "learning_rest"
			return  # E2: long, visible gaps between Easy's waves.
		if difficulty == Difficulty.EASY and army_size >= _get_easy_wave_size():
			force_attack = true  # K: Easy's wave size, not its whole army, sets the launch.
		if force_attack:
			for unit: UnitBase in _get_military_units():
				if _healing_ids.has(unit.get_instance_id()) and unit.hp >= unit.max_hp * HEAL_JOIN_RATIO:
					_healing_ids.erase(unit.get_instance_id())
					military.append(unit)
			military = military.filter(func(unit: Variant) -> bool: return unit not in _shrine_units)
			if difficulty == Difficulty.EASY:
				# K: small waves that grow slowly; the rest of the army stays home.
				military = military.slice(0, _get_easy_wave_size())
			if military.size() < 4:
				force_attack = false

	# Launch full attack if army is strong enough or timed threshold reached
	if military.size() >= threshold or force_attack:
		_mass_peak = 0
		_mass_peak_time = _game_time
		var target_selection: Dictionary = _find_enemy_target_selection()
		if not target_selection.is_empty():
			var target: Vector2 = target_selection.get("position", Vector2(-1, -1))
			var target_node: Node = target_selection.get("node") as Node
			_send_attack(military, target)
			_begin_attack_wave(military, target, target_node)
			_last_strategy_decision = "full_attack"
		return

	# Harassment raids: send small groups to pressure the enemy
	var harass_cooldown: float = 60.0 if difficulty == Difficulty.HARD else 90.0
	if not _uses_compact_population_policy():
		return  # Round 2 E2: no three-unit trickles; the army masses (Mongol raids aside).
	if military.size() >= 3 and _game_time - _last_harass_time > harass_cooldown:
		# Keep even harassment together as a three-fighter packet.
		var raid_size: int = mini(3, military.size())
		var raiders: Array = idle_military.slice(0, raid_size)
		if raiders.size() >= 3:
			var target: Vector2 = _find_enemy_target()
			if target != Vector2(-1, -1):
				for unit in raiders:
					if unit.has_method("command_attack_move"):
						unit.command_attack_move(target)
				_last_harass_time = _game_time
				_last_field_attack_time = _game_time
				ai_attack_launched.emit(raiders, target)
				_last_strategy_decision = "harass"


## K: legacy Easy wave size (5 at 14:00, one more every 5:00, capped).
func _get_easy_wave_size() -> int:
	var grown: int = int(maxf(0.0, _game_time - EASY_FIRST_ATTACK_SECONDS) / EASY_WAVE_GROWTH_SECONDS)
	return mini(EASY_FIRST_WAVE_SIZE + grown, EASY_ARMY_CAP)


func _uses_easy_learning_policy() -> bool:
	return difficulty == Difficulty.EASY and _uses_compact_population_policy()


func _count_easy_objective_fighters() -> int:
	var count: int = 0
	for unit in _objective_units:
		if is_instance_valid(unit) and unit.unit_type != UnitData.UnitType.SCOUT:
			count += 1
	return count


func _recall_easy_unassigned_units(assigned: Array) -> void:
	for unit: UnitBase in _get_fighting_units():
		if unit in assigned or (_uses_easy_site_squads() and _healing_ids.has(unit.get_instance_id())):
			continue
		# Local in-range self-defense is allowed; a held reserve cannot pursue
		# a distant sighting and become an untracked extra pressure squad.
		unit.stance = UnitBase.Stance.STAND_GROUND
		_move_to_assembly_slot(unit, _staging_point)


func _move_to_assembly_slot(unit: UnitBase, anchor: Vector2, hold_radius: float = 64.0, engage_on_route: bool = false) -> bool:
	# Assembly belongs to the AI order, not idle-unit physics. Human Move,
	# Stand Ground, worker service positions and combat targets stay untouched.
	if not is_instance_valid(unit) or unit.player_owner != player_id or unit.unit_type == UnitData.UnitType.VILLAGER or unit.current_state == UnitBase.State.DEAD:
		return false
	var map_pathfinder: Variant = game_map.get("pathfinding") if game_map != null else null
	if game_map == null or not game_map.has_method("tile_to_world") or not game_map.has_method("world_to_tile") or not game_map.has_method("is_tile_walkable") or not is_instance_valid(map_pathfinder) or not map_pathfinder.has_method("get_tile_path_to_any"):
		# Unit-only strategy fixtures have no terrain planner. The live match
		# always uses the canonical GameMap branch below.
		if unit.global_position.distance_to(anchor) > hold_radius or unit.current_state != UnitBase.State.IDLE:
			if engage_on_route:
				unit.command_attack_move(anchor)
			else:
				unit.command_move(anchor)
			return true
		return false
	# Live destinations reserve slots without a second reservation lifetime.
	# Death/retasking releases them immediately through the shared planner.
	if unit.current_state == UnitBase.State.MOVING and unit.attack_move == engage_on_route and unit.move_target.distance_to(anchor) <= hold_radius and game_map.call("is_tile_walkable", _world_to_tile(unit.move_target)):
		# Investigation may inherit a shared attack-move goal from an earlier
		# combat order. Retain only destinations the other defenders do not own.
		if not engage_on_route or not GROUP_ORDER_PLANNER._is_occupied_by_other_friendly(unit.move_target, _my_units, {unit.get_instance_id(): true}, player_id):
			return false
	if unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(anchor) <= hold_radius and game_map.call("is_tile_walkable", _world_to_tile(unit.global_position)):
		# Arrival can stop up to four pixels before each allocated center. Keep
		# that normal tolerance instead of repeatedly packing settled soldiers.
		var settled_clearance: float = GROUP_ORDER_PLANNER.FRIENDLY_CLEARANCE_WORLD - UnitBase.NAVIGATION_POINT_TOLERANCE * 2.0
		var crowded: bool = false
		for entry: Variant in _my_units:
			if is_instance_valid(entry) and entry is UnitBase and entry != unit and entry.player_owner == player_id and entry.current_state != UnitBase.State.DEAD and not entry.is_queued_for_deletion() and entry.global_position.distance_to(unit.global_position) < settled_clearance:
				crowded = true
				break
		if not crowded:
			return false
	var selected: Array[UnitBase] = [unit]
	var in_hold_area := func(destination: Vector2) -> bool:
		return destination.distance_to(anchor) <= hold_radius - UnitBase.NAVIGATION_POINT_TOLERANCE
	var orders: Array[Dictionary] = GROUP_ORDER_PLANNER.plan(game_map, selected, _world_to_tile(anchor), _my_units, player_id, in_hold_area)
	for order: Dictionary in orders:
		var route: PackedVector2Array = order.get("path", PackedVector2Array())
		# The human planner may expand six tiles. AI assembly must stay inside
		# its existing strategic hold area, including normal arrival tolerance.
		if not route.is_empty():
			if engage_on_route:
				unit.command_attack_move_path(route)
			else:
				unit.command_move_path(route)
			return true
	# A full/sealed hold area cannot collapse back to a shared endpoint or
	# leave an obsolete attack-move active during an Easy reserve recall.
	if unit.current_state != UnitBase.State.IDLE:
		unit.command_stop()
	return false


func _begin_attack_wave(units: Array, target_position: Vector2, target_node: Node = null) -> void:
	_attack_in_progress = true
	_last_field_attack_time = _game_time
	_has_launched_field_attack = true
	_attack_wave_units.clear()
	for candidate in units:
		# Keep the loop variable untyped until validity has been checked. A freed
		# Object remains in an Array as a placeholder that cannot be converted to
		# Node for a typed filter predicate.
		if not _is_live_tree_node(candidate) or not (candidate is UnitBase):
			continue
		var unit: UnitBase = candidate as UnitBase
		if unit.current_state != UnitBase.State.DEAD:
			_attack_wave_units.append(unit)
	_attack_wave_target_position = target_position
	var can_track_target: bool = is_instance_valid(target_node) and _is_enemy_currently_visible(target_node)
	_attack_wave_target_ref = weakref(target_node) if can_track_target else null
	_attack_wave_best_distance = _get_closest_wave_distance(_attack_wave_units, target_position)
	_attack_wave_best_target_hp = _get_attack_target_hp(target_node) if can_track_target else INF
	_attack_wave_last_progress_time = _game_time


func _refresh_attack_wave_lifecycle() -> bool:
	var survivors: Array = _get_attack_wave_survivors()
	_attack_wave_units = survivors
	if survivors.is_empty():
		_clear_attack_wave()
		return false

	if _prefer_town_centers and not _uses_compact_population_policy() and _may_assault_town_centers():
		# Round 2 E2: a winning wave that comes in sight of a Town Center makes
		# it the target (Houses and Farms on the way are not the objective).
		var current: Node = _get_attack_wave_target_node()
		if not (current is BuildingBase and (current as BuildingBase).building_type == BuildingData.BuildingType.TOWN_CENTER):
			var wave_center: Vector2 = _average_node_position(survivors)
			for building: BuildingBase in _get_visible_enemy_buildings():
				if building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.global_position.distance_to(wave_center) <= 700.0:
					_attack_wave_target_ref = weakref(building)
					_attack_wave_target_position = building.global_position
					_attack_wave_best_target_hp = float(building.hp)
					_attack_wave_last_progress_time = _game_time
					break
	var target_node: Node = _get_attack_wave_target_node()
	# Losing sight turns a live target into a position-only attack-move. Preserve
	# the last visible position/HP and discard the weak reference before reading
	# any current hidden state. An unresolved previously-live WeakRef is treated
	# identically: queue_free while hidden must not become a retarget oracle.
	if _attack_wave_target_ref != null and target_node == null:
		_attack_wave_target_ref = null
	elif target_node != null and not _is_enemy_currently_visible(target_node):
		_attack_wave_target_ref = null
		target_node = null
	if not _is_attack_wave_target_valid(target_node):
		if _retarget_attack_wave(survivors):
			return true
		_clear_attack_wave()
		return false

	if target_node != null:
		_attack_wave_target_position = target_node.global_position
		_focus_town_center(target_node, survivors)

	if _has_attack_wave_arrived_or_idled(survivors):
		# Round 2 E2: a healthy wave that reached its target keeps breaking the
		# enemy (next visible or remembered target) instead of walking home.
		if not _uses_compact_population_policy() and difficulty != Difficulty.EASY and survivors.size() >= maxi(4, int(float(_get_attack_threshold()) * 0.4)):
			var previous_target: Vector2 = _attack_wave_target_position
			var next: Dictionary = _find_enemy_target_selection()
			var next_position: Vector2 = next.get("position", Vector2(-1, -1))
			if not next.is_empty() and next_position.distance_to(previous_target) > ATTACK_WAVE_ARRIVAL_RADIUS and _retarget_attack_wave(survivors):
				return true
		_clear_attack_wave()
		return false

	var made_progress: bool = false
	var closest_distance: float = _get_closest_wave_distance(survivors, _attack_wave_target_position)
	if closest_distance + ATTACK_WAVE_PROGRESS_EPSILON < _attack_wave_best_distance:
		_attack_wave_best_distance = closest_distance
		made_progress = true

	var target_hp: float = _get_attack_target_hp(target_node)
	if target_hp + 0.5 < _attack_wave_best_target_hp:
		_attack_wave_best_target_hp = target_hp
		made_progress = true

	if made_progress:
		_attack_wave_last_progress_time = _game_time
	elif _game_time - _attack_wave_last_progress_time >= ATTACK_WAVE_NO_PROGRESS_TIMEOUT:
		_clear_attack_wave()
		return false
	return true


func _focus_town_center(target_node: Node, survivors: Array) -> void:
	## Round 2 E2: a wave that is ahead and can see its Town Center target hits
	## the Town Center itself instead of grinding through Houses and Farms on
	## attack-move. Soldiers already fighting an enemy unit finish that fight.
	if _uses_compact_population_policy() or not _prefer_town_centers or not (target_node is BuildingBase):
		return
	var town_center: BuildingBase = target_node as BuildingBase
	if town_center.building_type != BuildingData.BuildingType.TOWN_CENTER or not _may_assault_town_centers():
		return
	for entry: Variant in survivors:
		var unit: UnitBase = entry as UnitBase
		if unit == null or unit.attack_building_target == town_center:
			continue
		if is_instance_valid(unit.attack_target) and unit.attack_target.current_state != UnitBase.State.DEAD:
			continue
		if unit.global_position.distance_to(town_center.global_position) <= 640.0:
			unit.command_attack_building(town_center)


func _get_attack_wave_survivors() -> Array:
	var survivors: Array = []
	for unit in _attack_wave_units:
		if not is_instance_valid(unit) or not unit.is_inside_tree():
			continue
		if not (unit is UnitBase) or unit.current_state == UnitBase.State.DEAD:
			continue
		survivors.append(unit)
	return survivors


func _has_attack_wave_arrived_or_idled(survivors: Array) -> bool:
	for unit in survivors:
		if unit.current_state == UnitBase.State.ATTACKING:
			return false
		if unit.current_state == UnitBase.State.IDLE:
			continue
		if unit.global_position.distance_to(_attack_wave_target_position) <= ATTACK_WAVE_ARRIVAL_RADIUS:
			continue
		return false
	return true


func _retarget_attack_wave(survivors: Array) -> bool:
	var target_selection: Dictionary = _find_enemy_target_selection()
	if target_selection.is_empty():
		return false
	var target_position: Vector2 = target_selection.get("position", Vector2(-1, -1))
	var target_node: Node = target_selection.get("node") as Node
	_issue_attack_orders(survivors, target_position)
	_attack_wave_target_position = target_position
	var can_track_target: bool = is_instance_valid(target_node) and _is_enemy_currently_visible(target_node)
	_attack_wave_target_ref = weakref(target_node) if can_track_target else null
	_attack_wave_best_distance = _get_closest_wave_distance(survivors, target_position)
	_attack_wave_best_target_hp = _get_attack_target_hp(target_node) if can_track_target else INF
	_attack_wave_last_progress_time = _game_time
	return true


func _get_attack_wave_target_node() -> Node:
	if _attack_wave_target_ref == null:
		return null
	var target: Variant = _attack_wave_target_ref.get_ref()
	return target as Node if target is Node else null


func _is_attack_wave_target_valid(target_node: Node) -> bool:
	# A null weak reference means this wave is advancing on the known enemy
	# spawn rather than a currently visible object.
	if _attack_wave_target_ref == null:
		return true
	# Check visibility first so validity itself never reads hidden target state.
	return _is_enemy_currently_visible(target_node) and _is_attack_wave_target_alive(target_node)


func _is_attack_wave_target_alive(target_node: Node) -> bool:
	if not is_instance_valid(target_node) or not target_node.is_inside_tree():
		return false
	if target_node is UnitBase:
		return target_node.current_state != UnitBase.State.DEAD
	if target_node is BuildingBase:
		return target_node.state != BuildingBase.State.DESTROYED
	return true


func _get_attack_target_hp(target_node: Node) -> float:
	if target_node is UnitBase:
		return float(target_node.hp)
	if target_node is BuildingBase:
		return float(target_node.hp)
	return INF


func _get_closest_wave_distance(units: Array, target_position: Vector2) -> float:
	var closest_distance: float = INF
	for unit in units:
		if is_instance_valid(unit):
			closest_distance = minf(closest_distance, unit.global_position.distance_to(target_position))
	return closest_distance


func _clear_attack_wave() -> void:
	_attack_in_progress = false
	_attack_wave_units.clear()
	_attack_wave_target_position = Vector2(-1, -1)
	_attack_wave_target_ref = null
	_attack_wave_best_distance = INF
	_attack_wave_best_target_hp = INF
	_attack_wave_last_progress_time = _game_time


func _is_base_under_attack() -> bool:
	return not _find_defense_threats().is_empty()


func _find_defense_threats() -> Array:
	var anchors: Array[Vector2] = [_base_position]
	for building in _my_buildings:
		if not is_instance_valid(building) or not (building is BuildingBase):
			continue
		if building.state == BuildingBase.State.DESTROYED:
			continue
		# Farms are permanent but destructible map economy. Everything else is infrastructure
		# worth reacting to, including a House whose loss may population-block us.
		if building.building_type != BuildingData.BuildingType.FARM:
			anchors.append(building.global_position)

	var threats: Array = []
	for enemy in _get_visible_enemies():
		if enemy.damage <= 0.0:
			continue
		for anchor in anchors:
			if enemy.global_position.distance_to(anchor) <= BASE_DEFENSE_RADIUS:
				threats.append(enemy)
				break
	threats.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		return _score_defense_threat(a, anchors) > _score_defense_threat(b, anchors)
	)
	return threats


func _score_defense_threat(enemy: UnitBase, anchors: Array[Vector2]) -> float:
	var nearest_anchor: float = INF
	for anchor in anchors:
		nearest_anchor = minf(nearest_anchor, enemy.global_position.distance_to(anchor))
	var score: float = BASE_DEFENSE_RADIUS - nearest_anchor
	if enemy.unit_type == UnitData.UnitType.SIEGE:
		score += 500.0
	elif enemy.unit_type == UnitData.UnitType.CAVALRY:
		score += 180.0
	elif enemy.unit_type == UnitData.UnitType.ARCHER:
		score += 120.0
	return score


func _has_recent_defense_threat() -> bool:
	return _game_time - _last_defense_threat_time <= DEFENSE_MEMORY_SECONDS


func _rally_defense(threats: Array = [], defenders: Variant = null) -> void:
	## `defenders` (Round 2 E2): only these soldiers answer; null = every fighter.
	var military: Array = _get_fighting_units() if defenders == null else (defenders as Array)
	if _uses_easy_learning_policy() or _uses_easy_site_squads():
		for unit: UnitBase in military:
			unit.stance = UnitBase.Stance.AGGRESSIVE
	if threats.is_empty():
		for unit: UnitBase in military:
			if unit.current_state != UnitBase.State.ATTACKING:
				# Search around the remembered threat while retaining attack-move
				# acquisition. A shared exact endpoint stacks every idle defender.
				_move_to_assembly_slot(unit, _last_defense_threat_position, 64.0, true)
		return

	# Assign the visible matchup before distributing spare defenders. Cavalry
	# should reach Archers while spear infantry meet cavalry, rather than all roles
	# cycling through the same list without regard to their paid counter purpose.
	var target_allocations: Dictionary = {}
	for i in military.size():
		var unit: UnitBase = military[i]
		var target_enemy: UnitBase = _choose_counter_target(unit, threats, target_allocations)
		if is_instance_valid(target_enemy) and not (unit.current_state == UnitBase.State.ATTACKING and unit.attack_target == target_enemy):
			unit.command_attack(target_enemy)
	_ring_bell_if_outmatched(threats, military)  # Round 2 D1 (garrison.gd)

	# Evacuate villagers actually exposed to the remembered threat, including
	# gatherers; limiting this by proximity avoids idling the whole economy.
	var threat_center: Vector2 = _average_node_position(threats)
	var escape_direction: Vector2 = (_base_position - threat_center).normalized()
	if escape_direction == Vector2.ZERO:
		escape_direction = (_base_position - _staging_point).normalized()
	if escape_direction == Vector2.ZERO:
		escape_direction = Vector2.LEFT
	var danger_range: float = 0.0
	for threat: UnitBase in threats:
		danger_range = maxf(danger_range, threat.attack_range)
	var safe_position: Vector2 = threat_center + escape_direction * maxf(128.0, danger_range + 112.0)
	# Public map bounds are enough to clamp an escape point. No hidden terrain,
	# resource locations or enemy positions are consulted to choose it.
	var escape_tile: Vector2i = _world_to_tile(safe_position)
	escape_tile.x = clampi(escape_tile.x, 1, MapData.MAP_WIDTH - 2)
	escape_tile.y = clampi(escape_tile.y, 1, MapData.MAP_HEIGHT - 2)
	safe_position = _tile_to_world(escape_tile)
	for villager in _get_villagers():
		if _is_worker_retreating(villager):
			continue
		# Infrastructure defense and actual worker exposure have different radii.
		# Reissuing a blanket 220px evacuation at a 96px refuge canceled every
		# cargo return on the next decision and froze the entire damaged economy.
		if not _is_worker_position_exposed(villager.global_position, threats):
			continue
		if villager.current_state == UnitBase.State.MOVING and villager.move_target.distance_to(safe_position) <= 16.0:
			continue
		if villager.has_method("command_retreat"):
			villager.call("command_retreat", safe_position)
		else:
			villager.command_move(safe_position)
	for scout in _get_scouts():
		if _is_worker_position_exposed(scout.global_position, threats):
			scout.command_move(safe_position)


# --- Round 2 D1 additions (town bell and repair; rules in scripts/buildings/garrison.gd) ---

func _ring_bell_if_outmatched(threats: Array, defenders: Array) -> void:
	## A visible raid worth more than 1.2x the defenders sends villagers into
	## the Town Center. Garrison stands the bell down by itself.
	var threat_strength: float = _evaluate_units_strength(threats)
	if threat_strength <= 0.0 or threat_strength <= 1.2 * _evaluate_units_strength(defenders):
		return
	for entry: Variant in _get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER):
		var town_center: BuildingBase = entry as BuildingBase
		if not is_instance_valid(town_center) or town_center.bell_active or town_center.state != BuildingBase.State.ACTIVE:
			continue
		for threat: Variant in threats:
			if threat is UnitBase and Garrison.tile_distance(town_center, (threat as UnitBase).global_position) <= Garrison.BELL_RADIUS_TILES:
				Garrison.ring(town_center)
				break


func _check_repairs() -> void:
	## One villager (two below half health) mends the worst-damaged building
	## while home is quiet and there is wood to pay for it.
	if _is_under_pressure or ResourceManager.get_resource(player_id, "wood") < 60:
		return
	var worst: BuildingBase = null
	var worst_ratio: float = 0.9
	for entry: Variant in _my_buildings:
		if not is_instance_valid(entry) or not entry is BuildingBase or not Garrison.needs_repair(entry):
			continue
		var ratio: float = float((entry as BuildingBase).hp) / float(maxi(1, (entry as BuildingBase).max_hp))
		if ratio < worst_ratio:
			worst_ratio = ratio
			worst = entry as BuildingBase
	if worst == null:
		return
	var wanted: int = 2 if worst_ratio < 0.5 else 1
	var candidates: Array = []
	for entry: Variant in _get_villagers():
		var villager: Villager = entry as Villager
		if villager == null or _is_worker_retreating(villager):
			continue
		if villager.current_state == UnitBase.State.BUILDING and villager.build_target == worst:
			wanted -= 1
		elif villager.current_state in [UnitBase.State.IDLE, UnitBase.State.GATHERING]:
			candidates.append(villager)
	if wanted <= 0 or candidates.is_empty():
		return
	candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
		return a.global_position.distance_squared_to(worst.global_position) < b.global_position.distance_squared_to(worst.global_position)
	)
	Garrison.order_repair(candidates.slice(0, wanted), worst)


func _choose_counter_target(unit: UnitBase, threats: Array, allocations: Dictionary) -> UnitBase:
	var best: UnitBase = null
	var best_score: float = -INF
	for threat: UnitBase in threats:
		if not is_instance_valid(threat) or threat.current_state == UnitBase.State.DEAD:
			continue
		var score: float = Combat.get_counter_bonus(unit.unit_type, threat.unit_type) * 120.0
		score -= minf(500.0, unit.global_position.distance_to(threat.global_position)) * 0.1
		score -= float(allocations.get(threat.get_instance_id(), 0)) * 80.0
		if unit.attack_target == threat:
			score += 12.0
		if score > best_score:
			best_score = score
			best = threat
	if best != null:
		allocations[best.get_instance_id()] = int(allocations.get(best.get_instance_id(), 0)) + 1
	return best


func _is_worker_position_exposed(position: Vector2, threats: Array) -> bool:
	for threat: Node2D in threats:
		if not is_instance_valid(threat):
			continue
		var attack_damage: float = 0.0
		var attack_range: float = 0.0
		if threat is UnitBase:
			attack_damage = (threat as UnitBase).damage
			attack_range = (threat as UnitBase).attack_range
		elif threat is BuildingBase and (threat as BuildingBase).state == BuildingBase.State.ACTIVE:
			attack_damage = float((threat as BuildingBase).tower_attack_damage)
			attack_range = (threat as BuildingBase).tower_attack_range
		if attack_damage > 0.0 and position.distance_to(threat.global_position) <= maxf(80.0, attack_range + 48.0):
			return true
	return false


func _get_visible_worker_threats() -> Array:
	var threats: Array = _get_visible_enemies()
	for building: BuildingBase in _get_visible_enemy_buildings():
		if building.state == BuildingBase.State.ACTIVE and building.tower_attack_damage > 0:
			threats.append(building)
	return threats


func _average_node_position(nodes: Array) -> Vector2:
	if nodes.is_empty():
		return _base_position
	var total := Vector2.ZERO
	var count: int = 0
	for node in nodes:
		if is_instance_valid(node) and node is Node2D:
			total += node.global_position
			count += 1
	return total / float(count) if count > 0 else _base_position


func _get_base_reserve_units(military: Array) -> Array:
	if _town_center_count <= 0:
		return []
	var candidates: Array = []
	for unit in military:
		if not is_instance_valid(unit) or unit in _objective_units:
			continue
		if _uses_large_army_objective_policy() and unit in _attack_wave_units:
			continue
		# Scouts remain available for reconnaissance/objective capture. A current
		# home threat still recalls every unit through _rally_defense(), so this
		# role distinction does not make the base undefended in combat.
		if unit.damage <= 0.0 or unit.unit_type in [UnitData.UnitType.SCOUT, UnitData.UnitType.SIEGE]:
			continue
		candidates.append(unit)
	candidates.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		return a.global_position.distance_to(_base_position) < b.global_position.distance_to(_base_position)
	)
	var reserve_count: int = int(BASE_DEFENSE_RESERVES.get(difficulty, 2))
	if _uses_compact_population_policy():
		# Keep the first three field fighters together. A permanent home guard is
		# useful once the force can still launch its normal packet without it.
		reserve_count = 1 if military.size() >= _get_attack_threshold() + 2 else 0
	return candidates.slice(0, mini(reserve_count, candidates.size()))


func _rally_base_reserve(reserve: Array) -> void:
	var guard_position: Vector2 = _base_position.lerp(_staging_point, 0.28)
	for unit in reserve:
		if unit.current_state == UnitBase.State.IDLE:
			_move_to_assembly_slot(unit, guard_position, 56.0)


func _get_field_military(reserve: Array) -> Array:
	var field_units: Array = []
	for unit in _get_military_units():
		if unit.unit_type == UnitData.UnitType.SCOUT or unit.damage <= 0.0:
			continue
		if unit in _objective_units or unit in reserve:
			continue
		if _healing_ids.has(unit.get_instance_id()) or unit in _raid_units:
			continue  # Round 2 E: healing at home, or away raiding.
		field_units.append(unit)
	return field_units


func _retreat_army() -> void:
	var military: Array = _get_attack_wave_survivors()
	if military.is_empty():
		military = _get_field_military(_get_base_reserve_units(_get_military_units()))
	for unit in military:
		_move_to_assembly_slot(unit, _staging_point)


func _send_attack(units: Array, target: Vector2) -> void:
	_issue_attack_orders(units, target)
	# Only a fresh wave may cohere, after lazy navigation accepts its routes.
	# Retarget/objective refreshes do not pass this seam or re-form a token.
	PENDING_ATTACK_MARCH.watch_compact_waves(units, target, player_id)
	ai_attack_launched.emit(units, target)


## Keeps up to SHRINE_SQUAD_SIZE idle field soldiers on the nearest shrine the
## AI does not own (the rival's first). Returns the field army without them.
func _check_shrine_strategy(military: Array) -> Array:
	_shrine_units = _shrine_units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit in military)
	var target: Node2D = _pick_shrine_target()
	if target == null or _game_time < float(SHRINE_START_SECONDS.get(difficulty, 180.0)):
		_shrine_units.clear()
		return military
	var wanted: int = int(SHRINE_SQUAD_SIZE.get(difficulty, 3))
	for unit: Variant in _get_idle_units_from(military):
		if _shrine_units.size() >= wanted:
			break
		if unit not in _shrine_units and unit not in _attack_wave_units:
			_shrine_units.append(unit)
	var destination: Vector2 = target.global_position
	var to_send: Array = _shrine_units.filter(func(unit: Variant) -> bool:
		return (unit as UnitBase).current_state == UnitBase.State.IDLE and (unit as Node2D).global_position.distance_to(destination) > 40.0)
	if not to_send.is_empty():
		_issue_attack_orders(to_send, destination)
		_last_strategy_decision = "shrine"
	return military.filter(func(unit: Variant) -> bool: return unit not in _shrine_units)


func _pick_shrine_target() -> Node2D:
	if game_map == null or not ("shrines" in game_map):
		return null
	var best: Node2D = null
	var best_score: float = INF
	for shrine: Node2D in game_map.shrines:
		if not is_instance_valid(shrine) or int(shrine.get("owning_player")) == player_id:
			continue
		# The rival's shrine pays them; taking it back outranks a neutral one.
		var score: float = shrine.global_position.distance_to(_base_position)
		if int(shrine.get("owning_player")) >= 0:
			score *= 0.6
		if score < best_score:
			best_score = score
			best = shrine
	return best


func _issue_attack_orders(units: Array, target: Vector2) -> void:
	for unit in units:
		if not is_instance_valid(unit):
			continue
		if _uses_easy_learning_policy() or _uses_easy_site_squads():
			unit.stance = UnitBase.Stance.AGGRESSIVE
		if unit.has_method("command_attack_move"):
			unit.command_attack_move(target)
		else:
			unit.command_move(target)


func _find_enemy_target() -> Vector2:
	var target_selection: Dictionary = _find_enemy_target_selection()
	return target_selection.get("position", Vector2(-1, -1))


func _find_enemy_target_selection() -> Dictionary:
	var enemies: Array = _get_visible_enemies()
	var visible_enemy_buildings: Array = _get_visible_enemy_buildings()
	var best_score: float = -INF
	var best_target_node: Node = null

	for enemy in enemies:
		var score: float = _score_enemy_node(enemy)
		if score > best_score:
			best_score = score
			best_target_node = enemy

	for building in visible_enemy_buildings:
		var score: float = _score_enemy_node(building)
		if score > best_score:
			best_score = score
			best_target_node = building

	if best_target_node != null:
		return {
			"position": best_target_node.global_position,
			"node": best_target_node,
			"source": "visible",
		}

	# Round 2 E2: an army that is ahead marches on the enemy Town Center it has
	# seen (or the public start), fighting whatever it meets on the way.
	if _prefers_town_center_targets() and not _uses_compact_population_policy():
		var known_tc: Vector2 = _nearest_known_enemy_town_center()
		if known_tc != Vector2(-1, -1):
			return {"position": known_tc, "node": null, "source": "town_center_memory"}

	var memory_target: Dictionary = _find_best_enemy_memory()
	if not memory_target.is_empty():
		return memory_target

	# This duel has public, fixed symmetric spawns. Derive the search destination
	# from our own starting tile and dimensions rather than reading enemy data.
	if map_generator:
		var spawn: Vector2i = _get_symmetric_enemy_spawn_tile()
		return {
			"position": _tile_to_world(spawn),
			"node": null,
			"source": "known_spawn",
		}

	return {}


func _get_symmetric_enemy_spawn_tile() -> Vector2i:
	return Vector2i(MapData.MAP_WIDTH - 1 - _base_tile.x, MapData.MAP_HEIGHT - 1 - _base_tile.y)


func _score_enemy_node(node: Node) -> float:
	if node == null or not is_instance_valid(node):
		return -INF
	var dist_to_base: float = _base_position.distance_to(node.global_position)
	var score: float = 2000.0 - dist_to_base
	if node is UnitBase:
		var unit: UnitBase = node as UnitBase
		if unit.unit_type == UnitData.UnitType.VILLAGER:
			score += 500.0
		elif unit.unit_type == UnitData.UnitType.SIEGE:
			score += 420.0
		elif unit.unit_type == UnitData.UnitType.ARCHER:
			score += 240.0
		elif unit.unit_type == UnitData.UnitType.CAVALRY:
			score += 220.0
		score += (1.0 - (unit.hp / maxf(1.0, unit.max_hp))) * 180.0
	elif node is BuildingBase:
		var building: BuildingBase = node as BuildingBase
		match building.building_type:
			BuildingData.BuildingType.SIEGE_WORKSHOP:
				score += 420.0
			BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.BARRACKS:
				score += 360.0
			BuildingData.BuildingType.BLACKSMITH, BuildingData.BuildingType.WATCH_TOWER:
				score += 240.0
			BuildingData.BuildingType.TOWN_CENTER:
				score += 180.0
				if _prefers_town_center_targets():
					score += 900.0  # Round 2 E: an army that is ahead goes for the win.
				elif not _may_assault_town_centers():
					score -= 900.0  # Round 2 E2: too early to raze a Town Center.
	var sacred_site: Node2D = _get_sacred_site()
	if sacred_site != null and node.global_position.distance_to(sacred_site.global_position) <= SACRED_SITE_THREAT_RADIUS:
		score += 520.0
	return score


func _update_enemy_memory() -> void:
	for enemy in _get_visible_enemies():
		_remember_enemy(enemy)
	var visible_buildings: Array = _get_visible_enemy_buildings()
	for building in visible_buildings:
		_remember_enemy(building)
		if (building as BuildingBase).building_type == BuildingData.BuildingType.TOWN_CENTER:
			_enemy_town_centers[building.get_instance_id()] = building.global_position
	# A remembered Town Center is forgotten once its ground is seen without it.
	for key: Variant in _enemy_town_centers.keys():
		var position: Vector2 = _enemy_town_centers[key]
		var node: Object = instance_from_id(int(key))
		var gone: bool = node == null or not is_instance_valid(node) or (node is BuildingBase and (node as BuildingBase).state == BuildingBase.State.DESTROYED)
		if gone and _is_tile_currently_visible(_world_to_tile(position)):
			_enemy_town_centers.erase(key)
	_prune_enemy_memory()


func _nearest_known_enemy_town_center() -> Vector2:
	## Round 2 E2: remembered enemy Town Centers, else the public enemy start.
	var best: Vector2 = Vector2(-1, -1)
	var best_distance: float = INF
	for position: Vector2 in _enemy_town_centers.values():
		var distance: float = position.distance_to(_base_position)
		if distance < best_distance:
			best_distance = distance
			best = position
	if best == Vector2(-1, -1) and map_generator and not _enemy_start_cleared:
		best = _tile_to_world(_get_symmetric_enemy_spawn_tile())
		if _is_tile_currently_visible(_get_symmetric_enemy_spawn_tile()):
			# Seen empty: the start Town Center fell or never stood there.
			var standing: bool = false
			for building: BuildingBase in _get_visible_enemy_buildings():
				if building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.global_position.distance_to(best) < 160.0:
					standing = true
			if not standing:
				_enemy_start_cleared = true
				return Vector2(-1, -1)
	return best


func _remember_enemy(enemy: Node2D) -> void:
	if not is_instance_valid(enemy):
		return
	_enemy_memory[enemy.get_instance_id()] = {
		"position": enemy.global_position,
		"last_seen": _game_time,
		"score": _score_enemy_node(enemy),
		"kind": "building" if enemy is BuildingBase else "unit",
	}


func _prune_enemy_memory() -> void:
	var lifetime: float = float(ENEMY_MEMORY_SECONDS.get(difficulty, 45.0))
	for memory_id in _enemy_memory.keys():
		var memory: Dictionary = _enemy_memory[memory_id]
		if _game_time - float(memory.get("last_seen", -INF)) > lifetime:
			_enemy_memory.erase(memory_id)


func _find_best_enemy_memory() -> Dictionary:
	_prune_enemy_memory()
	var best_memory: Dictionary = {}
	var best_score: float = -INF
	for memory in _enemy_memory.values():
		var sighting: Dictionary = memory as Dictionary
		var age: float = maxf(0.0, _game_time - float(sighting.get("last_seen", 0.0)))
		var score: float = float(sighting.get("score", 0.0)) - age * 4.0
		if score > best_score:
			best_score = score
			best_memory = sighting
	if best_memory.is_empty():
		return {}
	return {
		"position": best_memory.get("position", Vector2(-1, -1)),
		# Memory is intentionally position-only. A hidden enemy never remains a
		# live command target; units investigate its last legal sighting.
		"node": null,
		"source": "memory",
		"last_seen": best_memory.get("last_seen", 0.0),
	}


func get_strategy_snapshot() -> Dictionary:
	## Stable diagnostics for balance harnesses and focused regressions.
	return {
		"difficulty": difficulty,
		"opening_strategy": get_opening_strategy(),
		"population_limit": GameManager.get_player_population_limit(player_id),
		"target_villagers": _get_target_villager_count(),
		"worker_recovery_active": _needs_compact_worker_recovery(),
		"fighting_units": _get_fighting_units().size(),
		"pending_role_building": _get_compact_missing_role_building(),
		"attack_threshold": _get_attack_threshold(),
		"has_launched_field_attack": _has_launched_field_attack,
		"raid_start_seconds": float(SkirmishData.AI_RAID_START_SECONDS.get(difficulty, 240.0)) if _uses_compact_population_policy() else 0.0,
		"raid_cooldown_seconds": float(SkirmishData.AI_RAID_COOLDOWN_SECONDS.get(difficulty, 75.0)) if _uses_compact_population_policy() else 0.0,
		"last_field_attack_time": _last_field_attack_time if is_finite(_last_field_attack_time) else -1.0,
		"decision_interval": _decision_interval,
		"economic_modifiers": {
			"starting_food": 0,
			"starting_wood": 0,
			"starting_gold": 0,
			"passive_food_per_second": 0.0,
			"passive_wood_per_second": 0.0,
			"passive_gold_per_second": 0.0,
		},
		"objective_mode": _objective_mode_name(),
		"objective_unit_count": _objective_units.size(),
		"enemy_memory_count": _enemy_memory.size(),
		"resource_memory_count": _get_resource_memory_count(),
		"economy_exploration_waypoint_count": _economy_exploration_waypoints.size(),
		"economy_exploration_waypoints_remaining": maxi(
			0,
			_economy_exploration_waypoints.size() - _economy_exploration_revealed.size()
		),
		"economy_exploration_orders": _economy_exploration_orders_issued,
		"economy_exploration_route_checks": _economy_exploration_route_checks,
		"economy_exploration_active_workers": _economy_exploration_workers.size(),
		"economy_memory_revisit_orders": _economy_memory_revisit_orders_issued,
		"economy_wood_search_orders": _economy_wood_search_orders_issued,
		"economy_wood_search_active": _get_active_wood_search_worker() != null,
		"economy_resource_assignments": _economy_resource_assignments,
		"economy_rebalance_orders": _economy_rebalance_orders_issued,
		"economy_rebalance_pending": _pending_economy_rebalance_type,
		"farm_count": _farm_count,
		"feudal_paid_farm_foundations": _feudal_paid_farm_foundations,
		"feudal_paid_farm_foundations_remaining": maxi(
			0,
			_get_feudal_farm_capacity_target() - _feudal_paid_farm_foundations
		),
		"feudal_farm_capacity_target": _get_feudal_farm_capacity_target(),
		"queued_military_count": _count_queued_military_units(),
		"last_economy_action": _last_economy_action,
		"rebuild_requests": _rebuild_requests.duplicate(),
		"under_pressure": _is_under_pressure,
		"timed_age_up_reserve_active": _timed_age_up_reserve_active,
		"last_decision": _last_strategy_decision,
	}


func _objective_mode_name() -> String:
	match _objective_mode:
		ObjectiveMode.SCOUT:
			return "scout"
		ObjectiveMode.CAPTURE:
			return "capture"
		ObjectiveMode.CONTEST:
			return "contest"
		ObjectiveMode.DEFEND:
			return "defend"
	return "none"


# ═════════════════════════════════════════════════════════════════════════
#  HELPER FUNCTIONS
# ═════════════════════════════════════════════════════════════════════════

func _tile_to_world(tile: Vector2i) -> Vector2:
	if game_map != null and game_map.has_method("tile_to_world"):
		return game_map.call("tile_to_world", tile)
	push_error("AIController requires GameMap.tile_to_world() before starting")
	return _base_position

func _cleanup_references() -> void:
	# Round 2 E: a garrisoned unit leaves the scene tree but is still ours; it
	# must stay registered or the AI never commands it again (and overtrains).
	for index in range(_my_units.size() - 1, -1, -1):
		var entry: Variant = _my_units[index]
		if typeof(entry) == TYPE_OBJECT and is_instance_valid(entry) and entry is UnitBase and (entry as UnitBase).current_state == UnitBase.State.GARRISONED:
			continue
		if not _is_live_tree_node(entry):
			_my_units.remove_at(index)
	_remove_invalid_node_references(_my_buildings)
	_remove_invalid_node_references(_attack_wave_units)
	_remove_invalid_node_references(_objective_units)
	_update_building_counts()


func _remove_invalid_node_references(nodes: Array) -> void:
	# Iterate in reverse so invalid freed-Object placeholders can be erased
	# without first coercing them through a typed callback parameter.
	for index in range(nodes.size() - 1, -1, -1):
		if not _is_live_tree_node(nodes[index]):
			nodes.remove_at(index)


func _is_live_tree_node(candidate: Variant) -> bool:
	if typeof(candidate) != TYPE_OBJECT or not is_instance_valid(candidate):
		return false
	if not (candidate is Node):
		return false
	return (candidate as Node).is_inside_tree()


func _update_building_counts() -> void:
	_town_center_count = 0
	_house_count = 0
	_barracks_count = 0
	_archery_range_count = 0
	_stable_count = 0
	_resource_camp_count = 0
	_farm_count = 0
	_siege_workshop_count = 0
	_blacksmith_count = 0
	_watch_tower_count = 0

	for b in _my_buildings:
		if not is_instance_valid(b):
			continue
		if not b.has_method("get_building_type") and not ("building_type" in b):
			continue
		var btype: int = b.building_type if "building_type" in b else -1
		match btype:
			BuildingData.BuildingType.TOWN_CENTER: _town_center_count += 1
			BuildingData.BuildingType.HOUSE: _house_count += 1
			BuildingData.BuildingType.BARRACKS: _barracks_count += 1
			BuildingData.BuildingType.ARCHERY_RANGE: _archery_range_count += 1
			BuildingData.BuildingType.STABLE: _stable_count += 1
			BuildingData.BuildingType.RESOURCE_CAMP: _resource_camp_count += 1
			BuildingData.BuildingType.FARM: _farm_count += 1
			BuildingData.BuildingType.SIEGE_WORKSHOP: _siege_workshop_count += 1
			BuildingData.BuildingType.BLACKSMITH: _blacksmith_count += 1
			BuildingData.BuildingType.WATCH_TOWER: _watch_tower_count += 1


func _get_building_count(building_type: int) -> int:
	match building_type:
		BuildingData.BuildingType.TOWN_CENTER: return _town_center_count
		BuildingData.BuildingType.HOUSE: return _house_count
		BuildingData.BuildingType.BARRACKS: return _barracks_count
		BuildingData.BuildingType.ARCHERY_RANGE: return _archery_range_count
		BuildingData.BuildingType.STABLE: return _stable_count
		BuildingData.BuildingType.RESOURCE_CAMP: return _resource_camp_count
		BuildingData.BuildingType.FARM: return _farm_count
		BuildingData.BuildingType.SIEGE_WORKSHOP: return _siege_workshop_count
		BuildingData.BuildingType.BLACKSMITH: return _blacksmith_count
		BuildingData.BuildingType.WATCH_TOWER: return _watch_tower_count
	return 0


func _count_queued_unit(unit_type: int) -> int:
	var count: int = 0
	for building in _my_buildings:
		if not is_instance_valid(building) or not building.has_method("get_production_queue"):
			continue
		var queue: Node = building.get_production_queue()
		if queue == null or not queue.has_method("get_queue_info"):
			continue
		for entry in queue.get_queue_info():
			if int(entry.get("unit_type", -1)) == unit_type:
				count += 1
	return count


func _count_queued_military_units() -> int:
	var count: int = 0
	for building in _my_buildings:
		if not is_instance_valid(building) or not building.has_method("get_production_queue"):
			continue
		var queue: Node = building.get_production_queue()
		if queue == null or not queue.has_method("get_queue_info"):
			continue
		for entry_variant: Variant in queue.get_queue_info():
			var entry: Dictionary = entry_variant as Dictionary
			var unit_type: int = int(entry.get("unit_type", -1))
			if unit_type >= 0 and unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.TRADER]:
				count += 1
	return count


func _get_villagers() -> Array:
	var result: Array = []
	for unit in _my_units:
		if is_instance_valid(unit) and unit is UnitBase and unit.is_inside_tree():
			if unit.unit_type == UnitData.UnitType.VILLAGER and unit.current_state != UnitBase.State.DEAD:
				result.append(unit)
	return result


func _get_scouts() -> Array:
	var result: Array = []
	for unit in _my_units:
		if not is_instance_valid(unit) or not (unit is UnitBase):
			continue
		if unit.current_state == UnitBase.State.DEAD:
			continue
		if unit.unit_type == UnitData.UnitType.SCOUT:
			result.append(unit)
	return result


func _get_idle_villagers() -> Array:
	var result: Array = []
	for unit in _get_villagers():
		if unit.current_state == UnitBase.State.IDLE:
			result.append(unit)
	return result


func _get_military_units() -> Array:
	var result: Array = []
	for unit in _my_units:
		if not is_instance_valid(unit):
			continue
		if not (unit is UnitBase) or not unit.is_inside_tree():
			continue
		if unit.current_state == UnitBase.State.DEAD:
			continue
		if unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.TRADER]:
			result.append(unit)
	return result


func _get_fighting_units() -> Array:
	var result: Array = []
	for unit in _get_military_units():
		if unit.unit_type != UnitData.UnitType.SCOUT and unit.damage > 0.0:
			result.append(unit)
	return result


func _get_idle_military() -> Array:
	return _get_idle_units_from(_get_military_units())


func _get_idle_units_from(units: Array) -> Array:
	var result: Array = []
	for unit in units:
		if unit.current_state == UnitBase.State.IDLE:
			result.append(unit)
	return result


func _get_visible_enemies() -> Array:
	## Returns enemy units admitted by the map's canonical current-vision API.
	var result: Array = []
	var all_units: Array = get_tree().get_nodes_in_group("units")
	for unit in all_units:
		if not (unit is UnitBase):
			continue
		if unit.player_owner == player_id:
			continue
		if not _is_enemy_currently_visible(unit):
			continue
		if unit.current_state == UnitBase.State.DEAD:
			continue
		result.append(unit)
	return result


func _get_visible_enemy_buildings() -> Array:
	var result: Array = []
	var all_buildings: Array = get_tree().get_nodes_in_group("buildings")
	for building in all_buildings:
		if not (building is BuildingBase):
			continue
		if building.player_owner == player_id:
			continue
		if not _is_enemy_currently_visible(building):
			continue
		if building.state == BuildingBase.State.DESTROYED:
			continue
		result.append(building)
	return result


func _is_enemy_currently_visible(enemy: Node) -> bool:
	if not is_instance_valid(enemy) or not (enemy is Node2D):
		return false
	if game_map == null or not game_map.has_method("is_entity_visible_to_player"):
		return false
	return bool(game_map.call("is_entity_visible_to_player", enemy, player_id))


func _evaluate_army_strength() -> float:
	## Returns a simple strength score using the same live stats as Combat.
	return _evaluate_units_strength(_get_military_units())


func _evaluate_units_strength(units: Array) -> float:
	var strength: float = 0.0
	for unit in units:
		if unit is UnitBase:
			strength += _evaluate_unit_combat_strength(unit as UnitBase)
	return strength


func _evaluate_enemy_visible_strength() -> float:
	var strength: float = 0.0
	for unit in _get_visible_enemies():
		if unit is UnitBase:
			strength += _evaluate_unit_combat_strength(unit as UnitBase)
	return strength


func _evaluate_unit_combat_strength(unit: UnitBase) -> float:
	## Current HP times live attack plus armor. Combat owns upgrade resolution,
	## so this score cannot miss or double-apply researched bonuses.
	if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
		return 0.0
	if unit.unit_type == UnitData.UnitType.SCOUT or unit.damage <= 0.0:
		return 0.0
	var effective_attack: float = Combat.get_effective_attack(unit)
	var effective_armor: float = Combat.get_effective_armor(unit)
	return unit.hp * maxf(1.0, effective_attack + effective_armor)


func _get_buildings_of_type(building_type: int) -> Array:
	var result: Array = []
	for b in _my_buildings:
		if not is_instance_valid(b):
			continue
		if "building_type" in b and b.building_type == building_type:
			result.append(b)
	return result


func _has_building_under_construction(building_type: int) -> bool:
	for building in _my_buildings:
		if not is_instance_valid(building) or not building.is_inside_tree():
			continue
		if not (building is BuildingBase):
			continue
		var typed_building: BuildingBase = building as BuildingBase
		if (
			typed_building.building_type == building_type
			and typed_building.state == BuildingBase.State.CONSTRUCTING
		):
			return true
	return false


func _find_building_of_type(building_type: int) -> Node:
	var buildings: Array = _get_buildings_of_type(building_type)
	if buildings.is_empty():
		return null
	return buildings[0]


func _find_trainable_building_of_type(building_type: int, max_queue: int = 5) -> Node:
	var buildings: Array = _get_buildings_of_type(building_type)
	if buildings.is_empty():
		return null

	var best: Node = null
	var best_queue: int = 999
	for b in buildings:
		if not is_instance_valid(b):
			continue
		if "state" in b and b.state != BuildingBase.State.ACTIVE:
			continue
		var q_size: int = 0
		if b.has_method("get_production_queue"):
			var pq: Node = b.get_production_queue()
			if pq and pq.has_method("get_queue_size"):
				q_size = int(pq.get_queue_size())
		if q_size >= max_queue:
			continue
		if q_size < best_queue:
			best_queue = q_size
			best = b
	return best


func _find_nearest_resource_node(resource_type: String, from_pos: Vector2, worker: UnitBase = null) -> Node2D:
	## Finds the nearest resource node of the given type using the game_map lookup.
	if game_map and game_map.has_method("get_nearest_resource_node"):
		if game_map.has_method("is_resource_target_available_to_worker"):
			return game_map.call("get_nearest_resource_node", resource_type, from_pos, player_id, worker) as Node2D
		return game_map.get_nearest_resource_node(resource_type, from_pos, player_id)
	return null


func _find_resource_for_villager(resource_type: String, villager: UnitBase) -> Node2D:
	## Honor the villager's bounded unreachable-target cache so an AI decision
	## tick cannot immediately undo autonomous path recovery and recreate a loop.
	if game_map != null and game_map.has_method("get_nearest_reachable_resource_node"):
		var excluded_instance_ids: Dictionary = {}
		if villager is Villager:
			var unreachable_ids: Dictionary = (
				(villager as Villager).get("_unreachable_resource_ids_until") as Dictionary
			)
			for target_id: Variant in unreachable_ids:
				excluded_instance_ids[target_id] = unreachable_ids[target_id]
		var visible_threats: Array = _get_visible_worker_threats()
		# Query only current-visible, reachable candidates. Excluding an exposed
		# endpoint avoids immediately sending a recovered worker back into a raid.
		for _candidate_index: int in range(8):
			var arguments: Array = [resource_type, villager.global_position, player_id, excluded_instance_ids]
			if game_map.has_method("is_resource_target_available_to_worker"):
				arguments.append(villager)
			var candidate: Node2D = game_map.callv("get_nearest_reachable_resource_node", arguments) as Node2D
			if candidate == null:
				return null
			if not _is_worker_position_exposed(candidate.global_position, visible_threats):
				return candidate
			if excluded_instance_ids.has(candidate.get_instance_id()):
				return null
			excluded_instance_ids[candidate.get_instance_id()] = true
		return null
	var nearest: Node2D = _find_nearest_resource_node(resource_type, villager.global_position, villager)
	if nearest != null and _is_worker_position_exposed(nearest.global_position, _get_visible_worker_threats()):
		return null
	return nearest


func _assign_villager_to_resource(villager: UnitBase, resource_node: Node2D) -> bool:
	## Sends a villager to gather from a resource node.
	if villager.has_method("command_gather"):
		return bool(villager.call("command_gather", resource_node))
	villager.command_move(resource_node.global_position)
	return true


func _reset_economy_recovery() -> void:
	_resource_memory = {
		"food": [],
		"wood": [],
		"gold": [],
	}
	_economy_exploration_waypoints.clear()
	_next_economy_exploration_waypoint = 0
	_economy_exploration_revealed.clear()
	_economy_exploration_workers.clear()
	_economy_exploration_retry_after.clear()
	_economy_exploration_route_checks = 0
	_economy_exploration_orders_issued = 0
	_economy_memory_revisit_orders_issued = 0
	_economy_wood_search_orders_issued = 0
	_economy_wood_search_worker = null
	_economy_resource_assignments = 0
	_economy_rebalance_orders_issued = 0
	_next_economy_rebalance_time = float(ECONOMY_REBALANCE_INTERVALS.get(difficulty, 28.0))
	_economy_rebalance_deferred_scheduled = false
	_clear_pending_economy_rebalance()
	_last_economy_action = "none"
	_build_economy_exploration_waypoints()


func _build_economy_exploration_waypoints() -> void:
	## A five-tile lattice covers the map with a villager's four-tile
	## vision. Sorting by distance makes expansion local-first without looking at
	## generated terrain, navigation cost, fog contents, or resource registries.
	var waypoint_tiles: Array[Vector2i] = []
	var maximum_x: int = MapData.MAP_WIDTH - 1 - ECONOMY_EXPLORATION_GRID_MARGIN
	var maximum_y: int = MapData.MAP_HEIGHT - 1 - ECONOMY_EXPLORATION_GRID_MARGIN
	for y in range(
		ECONOMY_EXPLORATION_GRID_MARGIN,
		maximum_y + 1,
		ECONOMY_EXPLORATION_GRID_STEP
	):
		for x in range(
			ECONOMY_EXPLORATION_GRID_MARGIN,
			maximum_x + 1,
			ECONOMY_EXPLORATION_GRID_STEP
		):
			waypoint_tiles.append(Vector2i(x, y))
	waypoint_tiles.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var a_distance: int = (a - _base_tile).length_squared()
		var b_distance: int = (b - _base_tile).length_squared()
		if a_distance != b_distance:
			return a_distance < b_distance
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x
	)
	for tile: Vector2i in waypoint_tiles:
		_economy_exploration_waypoints.append(_tile_to_world(tile))


func _remember_resource_sighting(resource_type: String, position: Vector2) -> void:
	if not _resource_memory.has(resource_type):
		return
	var tile: Vector2i = _world_to_tile(position)
	var memories: Array = _resource_memory.get(resource_type, []) as Array
	for memory_variant: Variant in memories:
		var memory: Dictionary = memory_variant as Dictionary
		if (memory.get("tile", Vector2i(-1, -1)) as Vector2i) == tile:
			memory["position"] = position
			memory["last_seen"] = _game_time
			return
	memories.append({
		"tile": tile,
		"position": position,
		"last_seen": _game_time,
	})
	while memories.size() > RESOURCE_MEMORY_LIMIT_PER_TYPE:
		memories.pop_front()
	_resource_memory[resource_type] = memories


func _find_resource_memory_target(priority: Array, from_position: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_priority: int = 999
	var best_distance: float = INF
	for priority_index in range(priority.size()):
		var resource_type: String = str(priority[priority_index])
		var memories: Array = _resource_memory.get(resource_type, []) as Array
		var retained: Array = []
		for memory_variant: Variant in memories:
			var memory: Dictionary = memory_variant as Dictionary
			var tile: Vector2i = memory.get("tile", Vector2i(-1, -1)) as Vector2i
			# Every currently visible lookup already failed before memory recovery.
			# Therefore a visible remembered tile is stale and can be forgotten using
			# only fog state; no hidden/live resource object is consulted.
			if _is_tile_currently_visible(tile):
				continue
			retained.append(memory)
			var position: Vector2 = memory.get("position", _base_position) as Vector2
			var distance: float = from_position.distance_squared_to(position)
			if priority_index < best_priority or (
				priority_index == best_priority and distance < best_distance
			):
				best_priority = priority_index
				best_distance = distance
				best = {
					"resource_type": resource_type,
					"tile": tile,
					"position": position,
				}
		_resource_memory[resource_type] = retained
	return best


func _refresh_economy_exploration() -> void:
	for index: int in _economy_exploration_workers.keys():
		# Only an active search trip is completed here. Other transient military
		# vision must not retire destinations before economy search examines them.
		if index < _economy_exploration_waypoints.size() and _is_tile_currently_visible(_world_to_tile(_economy_exploration_waypoints[index])):
			_economy_exploration_revealed[index] = true
		var reservation: Dictionary = _economy_exploration_workers[index] as Dictionary
		var worker: UnitBase = (reservation["worker"] as WeakRef).get_ref() as UnitBase
		if _economy_exploration_revealed.has(index):
			_economy_exploration_workers.erase(index)
		elif (
			worker == null
			or worker.current_state != UnitBase.State.MOVING
			or _is_worker_retreating(worker)
			or int(worker.get("carried_amount")) > 0
			or worker.move_target.distance_to(reservation["endpoint"] as Vector2) > 0.5
		):
			# An interrupted or failed trip is still unexplored. Another worker can
			# try it now; the original worker retries only after a short cooldown.
			_economy_exploration_workers.erase(index)
			if worker != null:
				_economy_exploration_retry_after[worker.get_instance_id()] = _game_time + ECONOMY_EXPLORATION_RETRY_SECONDS
	for worker_id: int in _economy_exploration_retry_after.keys():
		if _game_time >= float(_economy_exploration_retry_after[worker_id]):
			_economy_exploration_retry_after.erase(worker_id)


func _take_next_economy_exploration_target() -> Dictionary:
	# Circular ordering preserves local-first geometry while keeping failed or
	# interrupted trips eligible. At most one finite map-sized pass runs here.
	for _checked: int in range(_economy_exploration_waypoints.size()):
		var index: int = _next_economy_exploration_waypoint % _economy_exploration_waypoints.size()
		_next_economy_exploration_waypoint = (index + 1) % _economy_exploration_waypoints.size()
		var position: Vector2 = _economy_exploration_waypoints[index]
		var tile: Vector2i = _world_to_tile(position)
		if _is_tile_currently_visible(tile):
			_economy_exploration_revealed[index] = true
		if _economy_exploration_revealed.has(index) or _economy_exploration_workers.has(index):
			continue
		return {"position": position, "tile": tile, "index": index}
	return {}


func _get_resource_memory_count() -> int:
	var count: int = 0
	for memories_variant: Variant in _resource_memory.values():
		count += (memories_variant as Array).size()
	return count


func _world_to_tile(position: Vector2) -> Vector2i:
	if game_map != null and game_map.has_method("world_to_tile"):
		return game_map.call("world_to_tile", position) as Vector2i
	return _base_tile


func _find_build_location(building_type: int) -> Vector2i:
	## Finds a valid build location near the base.
	## Searches in expanding rings around the Town Center tile. Main may
	## synchronously reject a fully visible/buildable tile when no eligible builder
	## can reach it, so a per-type scalar cursor advances across the complete stable
	## candidate order. No rolling subset can cycle before a later site is tried.
	var stats: Dictionary = BuildingData.get_building_stats(building_type)
	var footprint: Vector2i = stats.get("footprint", Vector2i(2, 2))
	var search_cursor: int = maxi(0, int(_build_site_search_cursors.get(building_type, 0)))
	var selected: Vector2i = _find_build_location_candidate(
		building_type,
		footprint,
		search_cursor
	)
	if selected == Vector2i(-1, -1) and search_cursor > 0:
		# The complete currently valid domain was exhausted or shrank. Restart once
		# from its deterministic beginning; each invocation still performs two finite
		# scans at most and stores only one bounded integer per building type.
		search_cursor = 0
		selected = _find_build_location_candidate(building_type, footprint, search_cursor)
	if selected != Vector2i(-1, -1):
		_build_site_search_cursors[building_type] = search_cursor + 1
	return selected


func _find_build_location_candidate(
	building_type: int,
	footprint: Vector2i,
	search_cursor: int
) -> Vector2i:
	if building_type == BuildingData.BuildingType.WATCH_TOWER:
		var sacred_site: Node2D = _get_sacred_site()
		if sacred_site != null and int(sacred_site.get("owning_player")) == player_id and game_map.has_method("world_to_tile"):
			var sacred_tile: Vector2i = game_map.call("world_to_tile", sacred_site.global_position)
			# Concatenate objective and base candidates under one cursor. Passing the
			# same offset into two independent scans would permanently skip the first
			# base candidates whenever the sacred-site prefix was exhausted.
			var tower_candidates: Array[Vector2i] = _collect_build_locations_near_tile(
				sacred_tile,
				footprint,
				3,
				7
			)
			for base_candidate: Vector2i in _collect_build_locations_near_tile(
				_base_tile,
				footprint,
				3,
				15
			):
				if base_candidate not in tower_candidates:
					tower_candidates.append(base_candidate)
			if search_cursor >= 0 and search_cursor < tower_candidates.size():
				return tower_candidates[search_cursor]
			return Vector2i(-1, -1)

	# Special placement for resource-gathering buildings
	if building_type == BuildingData.BuildingType.RESOURCE_CAMP:
		var expansion_anchor: Vector2i = _get_expansion_camp_anchor()
		if expansion_anchor != Vector2i(-1, -1):
			return _find_build_location_near_tile(expansion_anchor, footprint, 1, 5, search_cursor)
		return _find_build_near_resource(MapData.TileType.FOREST, footprint, search_cursor)

	return _find_build_location_near_tile(_base_tile, footprint, 3, 15, search_cursor)


func _find_build_location_near_tile(
	anchor_tile: Vector2i,
	footprint: Vector2i,
	minimum_ring: int,
	maximum_ring: int,
	search_cursor: int = 0
) -> Vector2i:
	if search_cursor < 0:
		return Vector2i(-1, -1)
	# Only candidates[search_cursor] is read: stop the ring scan once it exists.
	var candidates: Array[Vector2i] = _collect_build_locations_near_tile(
		anchor_tile,
		footprint,
		minimum_ring,
		maximum_ring,
		search_cursor + 1
	)
	if search_cursor >= candidates.size():
		return Vector2i(-1, -1)
	return candidates[search_cursor]


func _collect_build_locations_near_tile(
	anchor_tile: Vector2i,
	footprint: Vector2i,
	minimum_ring: int,
	maximum_ring: int,
	limit: int = -1
) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for ring in range(minimum_ring, maximum_ring):
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if abs(dx) != ring and abs(dy) != ring:
					continue  # Only check ring perimeter
				var tile := Vector2i(anchor_tile.x + dx, anchor_tile.y + dy)
				if _is_valid_build_spot(tile, footprint):
					candidates.append(tile)
					if limit >= 0 and candidates.size() >= limit:
						return candidates
	return candidates


func _find_build_near_resource(
	resource_tile: MapData.TileType,
	footprint: Vector2i,
	search_cursor: int = 0
) -> Vector2i:
	## Place a gathering building adjacent to a resource cluster.
	if map_generator == null:
		return Vector2i(-1, -1)

	var candidates: Array[Dictionary] = []
	var seen_candidates: Dictionary = {}

	for y in range(MapData.MAP_HEIGHT):
		for x in range(MapData.MAP_WIDTH):
			var resource_position := Vector2i(x, y)
			# Vision is checked before reading the generated terrain type so this
			# search cannot use the map grid as an unexplored-resource oracle.
			if not _is_tile_currently_visible(resource_position):
				continue
			if map_generator.grid[y][x] != resource_tile:
				continue
			# Try spots adjacent to this resource
			for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var candidate: Vector2i = resource_position + offset
				if seen_candidates.has(candidate):
					continue
				if _is_valid_build_spot(candidate, footprint):
					seen_candidates[candidate] = true
					candidates.append({
						"tile": candidate,
						"distance": _base_tile.distance_squared_to(candidate),
					})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_distance: int = int(a.get("distance", 0))
		var b_distance: int = int(b.get("distance", 0))
		if a_distance != b_distance:
			return a_distance < b_distance
		var a_tile: Vector2i = a.get("tile", Vector2i.ZERO) as Vector2i
		var b_tile: Vector2i = b.get("tile", Vector2i.ZERO) as Vector2i
		if a_tile.y != b_tile.y:
			return a_tile.y < b_tile.y
		return a_tile.x < b_tile.x
	)
	if search_cursor < 0 or search_cursor >= candidates.size():
		return Vector2i(-1, -1)
	return candidates[search_cursor].get("tile", Vector2i(-1, -1)) as Vector2i


func _is_valid_build_spot(origin: Vector2i, footprint: Vector2i) -> bool:
	## Check bounds and current vision before reading terrain/pathfinding. Only a
	## fully visible footprint may disclose whether its tiles are buildable.
	for dy in range(footprint.y):
		for dx in range(footprint.x):
			var tx: int = origin.x + dx
			var ty: int = origin.y + dy
			if tx < 0 or tx >= MapData.MAP_WIDTH or ty < 0 or ty >= MapData.MAP_HEIGHT:
				return false
			if not _is_tile_currently_visible(Vector2i(tx, ty)):
				return false
	for dy in range(footprint.y):
		for dx in range(footprint.x):
			var tx: int = origin.x + dx
			var ty: int = origin.y + dy
			if game_map != null and game_map.has_method("is_tile_buildable"):
				if not bool(game_map.call("is_tile_buildable", Vector2i(tx, ty))):
					return false
			elif map_generator and not MapData.is_grass(map_generator.grid[ty][tx] as MapData.TileType):
				return false
			elif pathfinding and not pathfinding.is_walkable(Vector2i(tx, ty)):
				return false
	return _has_automatic_building_clearance(origin, footprint)


func _has_automatic_building_clearance(origin: Vector2i, footprint: Vector2i) -> bool:
	# Keep an open tile between automatically placed structures. Dense growth
	# otherwise seals occupied courtyards even though each foundation is legal.
	# Only owned footprints are consulted, matching the player placement rule.
	var candidate := Rect2i(origin, footprint)
	for building: Node in _my_buildings:
		if not is_instance_valid(building) or not (building is BuildingBase):
			continue
		var own_building := building as BuildingBase
		if own_building.player_owner != player_id or own_building.state == BuildingBase.State.DESTROYED:
			continue
		var occupied := Rect2i(_world_to_tile(own_building.global_position), own_building.footprint)
		if candidate.intersects(occupied.grow(BuildingData.BUILDING_CLEARANCE_TILES)):
			return false
	return true


func _is_tile_currently_visible(tile: Vector2i) -> bool:
	if game_map == null or not game_map.has_method("is_tile_visible_to_player"):
		return false
	return bool(game_map.call("is_tile_visible_to_player", tile, player_id))
