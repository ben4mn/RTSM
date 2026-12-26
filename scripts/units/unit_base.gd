class_name UnitBase
extends Area2D
## Base class for all units in AOEM. Handles movement, selection,
## health, state machine, auto-attack behavior, and sprite-based rendering.

signal unit_died(unit: UnitBase)
signal unit_selected(unit: UnitBase)
signal unit_deselected(unit: UnitBase)
signal health_changed(unit: UnitBase, new_hp: float, max_hp: float)
signal damage_received(unit: UnitBase, hp_loss: float)
signal attack_landed(attacker: UnitBase, defender: UnitBase, hp_loss: float, counter_bonus: float)
signal state_changed(unit: UnitBase, new_state: int)
signal arrived_at_destination(unit: UnitBase)
signal navigation_failed(unit: UnitBase, target_position: Vector2)
## The man he was sent after fled under the arrows of `building`.
signal stopped_at_arrows(unit: UnitBase, building: BuildingBase)

enum State { IDLE, MOVING, ATTACKING, GATHERING, BUILDING, DEAD, GARRISONED }  # append only: saved as ints
enum Stance { AGGRESSIVE, STAND_GROUND }
enum NavigationResult { MOVING, ARRIVED, UNREACHABLE }

## False on a headless authority (match server, scale benchmark): unit pose
## animation is then skipped entirely. Never read by the simulation.
static var presentation_enabled: bool = true

# --- Stats (overridden per unit type) ---
@export var unit_type: int = UnitData.UnitType.VILLAGER
@export var player_owner: int = 0:
	set(value):
		var owner_changed: bool = player_owner != value
		player_owner = value
		if owner_changed and _live_unit_index != null: _live_unit_index.invalidate_vision(self)
@export var max_hp: float = 25.0
@export var hp: float = 25.0
@export var damage: float = 3.0  # Base stat; Combat adds the owner's live upgrade.
@export var armor: float = 0.0  # Base stat; Combat adds the owner's live upgrade.
@export var speed: float = 60.0
@export var attack_range: float = 10.0
@export var vision_radius: float = 4.0:
	set(value):
		vision_radius = value
		if _live_unit_index != null and is_inside_tree(): _live_unit_index.update(self)
@export var attack_speed: float = 1.0  # attacks per second
@export var is_ranged: bool = false

# --- Runtime state ---
var current_state: int = State.IDLE:
	set(value):
		var life_changed: bool = (current_state == State.DEAD) != (value == State.DEAD)
		current_state = value
		if life_changed and _live_unit_index != null: _live_unit_index.invalidate_vision(self)
var stance: int = Stance.AGGRESSIVE:
	set(value):
		if stance != value:
			stance = value
			queue_redraw()
var move_target: Vector2 = Vector2.ZERO
var attack_target: UnitBase = null
var attack_building_target: BuildingBase = null
var is_selected: bool = false:
	set(value):
		if is_selected != value:
			is_selected = value
			if not value:
				in_selected_formation = false
			if _ground_shadow != null:
				_ground_shadow.queue_redraw()
			queue_redraw()
## What is left of the ring of somebody who was let go of, 1 to 0.
var _ring_fades: float = 0.0
var attack_cooldown: float = 0.0
var path: PackedVector2Array = PackedVector2Array()
var path_index: int = 0
var team_color: Color = Color.BLUE
var attack_move: bool = false
var _attack_march: RefCounted = null
var _command_generation: int = 0
## Grows with every order from outside, also one for later. The next leg of a
## queued route does not count, and neither does an answer to an attack.
var orders_given: int = 0
var queued_orders: Array[Dictionary] = []
var _executing_queued_order: bool = false
var _preserve_order_intent: bool = false
var _suspended_building_target: WeakRef = null
var _suspended_building_forced: bool = false
var _retaliation_ready_at: float = 0.0
const MAX_QUEUED_ORDERS: int = 16
var kills: int = 0
## Set by Heroes. Whoever has a name wears a star.
var hero_name: String = "":
	set(value):
		if hero_name != value:
			hero_name = value
			_refresh_health_bar()
## 0 when he has just earned it, 1 when the star has reached its place.
var star_rise: float = 1.0:
	set(value):
		star_rise = value
		_refresh_health_bar()
var _auto_attack_timer: float = 0.0  # Throttles enemy scanning (seconds until next scan)
var _stuck_timer: float = 0.0        # Detects stuck units during movement
var _last_move_pos: Vector2 = Vector2.ZERO
var _forced_attack: bool = false      # True when explicit player/AI attack command should override stance chase limits.
var _ordered_id: int = 0                    # The enemy tapped by hand (UnitBattleSense.send_at),
var _ordered_place: Vector2 = Vector2.INF   # where he was last seen,
var _may_enter_arrows: bool = false         # one of them stood under arrows when he was sent, or many go,
var _arrows_look_at: float = 0.0
var _sent_at_building: bool = false         # whether it is a building (that order holds until it falls),
var _ordered_offset: Vector2 = Vector2.ZERO  # and this soldier's place beside the others sent at him.
var _force_move_active: bool = false  # Explicit Move ignores enemies until arrival, failure, or another command.
var _auto_engagement_origin: Vector2 = Vector2.ZERO
var _auto_chase_elapsed: float = 0.0
var _patrol_active: bool = false
var _patrol_point_a: Vector2 = Vector2.ZERO
var _patrol_point_b: Vector2 = Vector2.ZERO
var _patrol_to_b: bool = true
var _separation_timer: float = 0.0
var _separation_vector: Vector2 = Vector2.ZERO
var _navigation_neighbors: Array[UnitBase] = []
var _fight_place: Vector2 = Vector2.INF  # Where he steps to in a fight (FightPlaces),
var _place_look_at: float = 0.0          # and when he looks for room again.
var _reached_id: int = 0                 # The man he has come up to (strike_reach).
var _navigation_active: bool = false
var _navigation_goal: Vector2 = Vector2.ZERO
var _navigation_target_snapshot: Vector2 = Vector2.ZERO
var _navigation_repath_cooldown: float = 0.0
var _navigation_failed_repaths: int = 0
var _navigation_stall_repaths: int = 0
var _navigation_map: Node2D = null
var _ignored_auto_targets_until: Dictionary = {}
var _simulation_elapsed_seconds: float = 0.0
var _attack_windup_remaining: float = -1.0
var _attack_windup_target: Node2D = null
var _attack_windup_building: bool = false
var _attack_windup_pledge: float = 0.0
## Damage already on its way to this unit: started swings and flying arrows.
var _pledged_damage: float = 0.0
## On the way out of a fight. A person's soldier runs by order and until he is
## there; the computer's until its next order (UnitBattleSense).
var _told_to_run: bool = false
## Where the last order of a person's soldier ended: he guards this place and
## comes back to it. Vector2.INF while he carries an order out or takes a town down.
var _post: Vector2 = Vector2.INF
## He ran to his post. Then he follows nobody far from it.
var _ran_here: bool = false
## Sent to attack everything on his way (UnitBattleSense.is_storming).
var _storms: bool = false
## Running, and held by enemies so that he stands and hits back (WayOut).
var _cornered: bool = false
var _held_seconds: float = 0.0
var _way_look_at: float = 0.0
var _way_begins: bool = false       # He has not looked yet for what shoots on his way (WayOut).
var _shooters: Array[Vector3] = []  # What shoots near his way as he runs (WayOut.begin).
## Marching: when he looks round next, and from when on he may march.
var _march_look_at: float = 0.0
var _march_from: float = 0.0
## Sent home to heal and left out of everything until then. `Resting` sets it
## for the player on this device, `UnitBattleSense.run` on a match server.
var is_resting: bool = false:
	set(value):
		if is_resting != value:
			is_resting = value
			if not hero_name.is_empty():
				_refresh_health_bar()
var _helping_friend: bool = false     # Joined a friend's fight: may walk farther from its post.
var _hit_at: float = -INF             # Last time somebody hurt him.
var _hit_wall_at: float = -INF        # Last blow at a building, and when to look for another
var _wall_look_at: float = 0.0        # (UnitBattleSense.next_wall); simulation seconds.
var _approach_best: float = INF       # Closest it has come to its target on this approach.
var _approach_stalled: float = 0.0    # Seconds without coming closer.
var _chased_from: Vector2 = Vector2.INF  # Where he began to run after a villager, or last hit him.
var _before_chase: WeakRef = null     # The building he hit before he was sent at a man.
var _wall_place_target_id: int = 0    # Building whose wall this soldier has a place at.
var _wall_place: Vector2 = Vector2.ZERO
var _wall_walk_seconds: float = 0.0
var _attack_animation_remaining: float = 0.0
var _attack_animation_duration: float = 0.3
var _attack_animation_direction: Vector2 = Vector2.RIGHT
var _animation_clock: float = 0.0
var _gait_phase: float = 0.0
var _last_visual_position: Vector2 = Vector2.ZERO
var _health_feedback_remaining: float = 0.0
## The player sent his men at this one; BattleMarks draws the mark.
var is_given_target: bool = false:
	set(value):
		if value != is_given_target:
			is_given_target = value
			_refresh_health_bar()
var _bar_covered: bool = false
# Round 2 C: kingdom unit ability (scripts/units/unit_abilities.gd). The kind
# comes from data; timer and ready are saved (UNIT_FIELDS) and `ready` is the
# visible flag (pennon / stakes / loot sack) sent to clients. The timer runs
# below zero while a Chevalier charges.
var _ability_kind: int = 0
var _ability_timer: float = 0.0
var _ability_ready: bool = false
var _ability_anchor: Vector2 = Vector2.INF

# --- Node references ---
@onready var collision_shape: CollisionShape2D = $CollisionShape2D


# --- Sizes per unit type ---
const UNIT_SIZES: Dictionary = {
	UnitData.UnitType.VILLAGER: 12.0,
	UnitData.UnitType.INFANTRY: 14.0,
	UnitData.UnitType.ARCHER: 13.0,
	UnitData.UnitType.CAVALRY: 16.0,
	UnitData.UnitType.SCOUT: 12.0,
	UnitData.UnitType.SIEGE: 18.0,
}

# World scales share a grounded size system; HUD portraits retain their size.
const UNIT_SPRITE_SCALES: Dictionary = UnitData.WORLD_SPRITE_SCALES

var _live_unit_index: RefCounted = null
var _presentation_delta: float = -1.0

# --- Fixed-rate simulation, per-frame presentation (workstream F3) -----------
## The engine no longer runs `_process` (one simulation think) on every rendered
## frame. NOTIFICATION_INTERNAL_PROCESS runs `_sim_frame` each frame instead: it
## thinks about every `sim_step` game seconds with the elapsed time (so timers,
## speeds and intervals stay exact in game time), on a per-unit phase so a
## crowd's thinks are spread evenly over the frames in between, and it eases
## the drawn position from the previous simulated position to the current one.
## `unit._process(delta)` called directly is still one immediate think, and
## `set_process(false)` still freezes a unit, so fixtures drive units as before.
const SIM_STEP: float = 0.05
## Game seconds between thinks. GameMap widens it with game speed (2x/3x think
## as often per rendered frame as 1x, with a larger step).
static var sim_step: float = SIM_STEP
## The 1x step (benchmarks may override it; GameMap scales it with speed).
static var sim_base_step: float = SIM_STEP
## World rectangle (already padded) in which unit poses are animated and
## positions interpolated. GameMap refreshes it from the camera every frame.
static var view_rect: Rect2 = Rect2(-1e7, -1e7, 2e7, 2e7)
## Units inside view_rect on the previous frame (GameMap rolls the counter).
static var crowd_on_screen: int = 0
## Dev A/B switch (PocketDev cmd('motion', {legacy: true})): the F3 ease that
## paused on think frames. Never set in play.
static var legacy_interpolation_hold: bool = false
static var _seen_counting: int = 0
const CROWD_POSE_UNITS: int = 60
static var _sim_phase_serial: int = 0
var _sim_clock: float = 0.0
var _sim_next_think: float = 0.0
var _sim_last_think: float = 0.0
var _sim_slots: int = 1
var _sim_engine_frame: int = -1
var _sim_driven: bool = false
## Game seconds since the last think (0 while a fixture drives `_process`).
var _think_pending: float = 0.0
var _present_pending: float = 0.0
## Drawn position minus simulated position (see `_ease_drawn_position`).
var _visual_offset: Vector2 = Vector2.ZERO
var _visual_offset_start: Vector2 = Vector2.ZERO
var _visual_elapsed: float = 0.0
var _visual_span: float = SIM_STEP
const VISUAL_SNAP_DISTANCE_SQUARED: float = 48.0 * 48.0
## The last three simulated positions and the unit clock at which each was
## reached (index 2 newest). The drawn position replays this path a fixed
## `interpolation_delay` behind the unit clock, so it moves at the simulated
## speed on every frame however the 20 Hz thinks fall between frames.
var _trail_p0: Vector2 = Vector2.ZERO
var _trail_p1: Vector2 = Vector2.ZERO
var _trail_p2: Vector2 = Vector2.ZERO
var _trail_t0: float = 0.0
var _trail_t1: float = 0.0
var _trail_t2: float = 0.0
## Game seconds the drawn position trails the simulation by: one step plus a
## frame, so there are always two simulated positions to blend between.
## GameMap keeps it from the step and a smoothed frame time.
static var interpolation_delay: float = SIM_STEP * 1.5
## Written by LiveUnitIndex only (its record for this unit, kept on the unit).
var _index_position: Vector2 = Vector2.ZERO
var _index_rank: int = 0
var _index_listed: bool = false
var _index_tile: Vector2i = Vector2i.ZERO
var _index_cell: Vector2i = Vector2i.ZERO
var _index_vision: float = -1.0
## The real GameMap answers whole movement checks in one typed call; fixture
## maps without those helpers keep the per-tile duck-typed path.
var _navigation_map_typed: bool = false
var _sprite: Sprite2D = null
var _sprite_team_modulate: Color = Color.WHITE
var _damage_flash_tween: Tween = null
var _sprite_opaque_rect: Rect2 = Rect2()
var _sprite_rest_scale: Vector2 = Vector2.ONE
var _action_presentation: UnitActionPresentation
var _art_civilization: int = 0
var _network_work_pose: Vector3 = Vector3.ZERO
var _uses_network_work_pose: bool = false
var _health_bar_y: float = -43.0
var _puppet: UnitPuppet = null
static var _sprite_opaque_rect_cache: Dictionary = {}
## Shadow, selection ring and owner marker share a layer above the terrain
## and under the y-sorted world. Health bars sit above echoes (5), below fog (10).
const GROUND_MARK_Z: int = -1
const RING_FADE_SECONDS := 0.5
const HEALTH_BAR_Z: int = 6
const HEALTH_BAR_HEIGHT: float = 3.0
## From this far away only bad wounds have a bar, and it is thicker there.
const FAR_INVERSE_ZOOM: float = 1.6
## At or below this share the health bar is gold, and Save hurt sends him home.
const RED_HEALTH_SHARE: float = 0.35
## Middle to point, in screen units unless the map is very far away.
const STAR_REACH: float = 8.0
static var marks_revision: int = 0
static var marker_inverse_zoom: float = 1.0
static var markers_clearer: bool = false
var _marks_revision: int = -1
var _ground_shadow: Node2D = null
var _owner_marker: Node2D = null
var _health_bar: Node2D = null
## Presentation only. CommandPaths updates this on selection changes, so
## quiet ranks never have to count their neighbours on a redraw.
var in_selected_formation: bool = false:
	set(value):
		if in_selected_formation != value:
			in_selected_formation = value
			queue_redraw()

# Artwork shares a y104 foot baseline in a 128px canvas. Movement/attack
# excursion is included in framing, so a moving miniature stays in the field.
const UNIT_FOOT_OFFSET: Vector2 = Vector2(0.0, -40.0)
const UNIT_VISUAL_GAIT_MARGIN: float = 6.0
const UNIT_VISUAL_ATTACK_MARGIN: float = 16.0
## Visual follow-through after the release. The release itself stays at the
## data-defined windup, so damage timing is untouched.
const ATTACK_RECOVERY_SECONDS: float = 0.16

const FRIENDLY_SEPARATION_RADIUS: float = 34.0
const FRIENDLY_SEPARATION_WEIGHT: float = 1.15
const FRIENDLY_SEPARATION_MAX_STEER: float = 0.75
const FRIENDLY_SEPARATION_REFRESH: float = 0.06
## Men who fight keep this much more between them than men who walk, and a blade
## strikes this much farther, so that both sides can be told apart.
const COMBAT_ROOM: float = 24.0
## A horse is long: so much more for each one, and the same for both who fight.
const HORSE_ROOM: float = 10.0
const STEP_BACK: float = 20.0
const COMBAT_VIEW := Vector2(1.0, 0.75)
## Beyond its range a weapon still reaches this far.
const REACH_MARGIN: float = 8.0
const NAVIGATION_POINT_TOLERANCE: float = 4.0
const NAVIGATION_CROWDED_WAYPOINT_RADIUS: float = 24.0
const NAVIGATION_OCCUPIED_WAYPOINT_RADIUS: float = 12.0
const NAVIGATION_SEGMENT_SAMPLE_DISTANCE: float = 4.0
const NAVIGATION_REPATH_INTERVAL: float = 0.45
const NAVIGATION_DYNAMIC_REPATH_INTERVAL: float = 0.65
const NAVIGATION_DYNAMIC_REPATH_DISTANCE: float = 20.0
const NAVIGATION_STUCK_TIMEOUT: float = 1.25
const NAVIGATION_MAX_FAILED_REPATHS: int = 4
const NAVIGATION_MAX_STALL_REPATHS: int = 3
const AUTO_TARGET_IGNORE_SECONDS: float = 3.0
const AUTO_CHASE_MAX_SECONDS: float = 6.0
const AUTO_CHASE_MIN_DISTANCE: float = 128.0
## A soldier held up this long on the way to its target hits whoever is in
## reach meanwhile, and after the longer time takes on someone else.
const APPROACH_BLOCKED_SECONDS: float = 0.25
const APPROACH_GIVE_UP_SECONDS: float = 1.0
## A bow this far short of its target shoots at others while it walks.
const SHOT_ON_THE_WAY_DISTANCE: float = 16.0
## A wall is struck from this much farther than a man, in world units.
const WALL_REACH: float = 24.0
## Soldiers pick their place at a wall this close to it: short routes, and an
## army arriving one by one spreads the work by itself.
const WALL_PLACE_DISTANCE: float = 96.0
const WALL_WALK_MAX_SECONDS: float = 4.0
## Nobody walks back to the place he guards for less than this.
const POST_SLACK: float = 24.0


func _ready() -> void:
	# A direct removal while paused must release peers without a movement scan.
	if not tree_exiting.is_connected(detach_attack_march):
		tree_exiting.connect(detach_attack_march)
	_setup_collision()
	_load_stats_from_data()
	_setup_sprite()
	add_to_group("units")
	add_to_group("player_%d" % player_owner)
	_register_live_unit_index()
	_sim_phase_serial += 1
	_sim_next_think = sim_base_step * fposmod(float(_sim_phase_serial) * 0.6180339887, 1.0)
	set_process_internal(true)
	queue_redraw()


func _register_live_unit_index() -> void:
	var map: Node2D = _get_navigation_map()
	if map != null and map.has_method("register_spatial_unit"):
		_live_unit_index = map.register_spatial_unit(self)
		set_notify_local_transform(true)
		if not tree_exiting.is_connected(_remove_live_unit_index): tree_exiting.connect(_remove_live_unit_index)

func _notification(what: int) -> void:
	if what == NOTIFICATION_INTERNAL_PROCESS:
		var _ps: int = Time.get_ticks_usec() if PerfProbe.on else 0
		_sim_frame(get_process_delta_time())
		if PerfProbe.on: PerfProbe.add(&"unit.sim_frame", _ps)
	elif what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED and _live_unit_index != null and is_inside_tree():
		var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
		_live_unit_index.update(self)
		if PerfProbe.on: PerfProbe.add(&"unit.index_update", _pp)
	elif what == NOTIFICATION_ENTER_TREE and is_node_ready():
		_navigation_map = null
		_register_live_unit_index()

func _remove_live_unit_index() -> void:
	if _live_unit_index != null: _live_unit_index.remove(self)
	_live_unit_index = null

func get_nearby_units(radius: float) -> Array:
	var map: Node2D = _get_navigation_map()
	if _navigation_map_typed:
		return map.get_units_near(global_position, radius)
	return map.get_units_near(global_position, radius) if map != null and map.has_method("get_units_near") else get_tree().get_nodes_in_group("units")


func _setup_collision() -> void:
	var shape := CircleShape2D.new()
	shape.radius = UNIT_SIZES.get(unit_type, 10.0)
	collision_shape.shape = shape
	# Nothing reads Area2D overlaps (spacing and targeting use the live unit
	# index). Left on, the physics server pairs every unit with every neighbour
	# in a crowd on each step.
	monitoring = false
	monitorable = false


func _load_stats_from_data() -> void:
	var stats: Dictionary = UnitData.get_unit_stats(unit_type, player_owner)
	if stats.is_empty():
		return
	max_hp = float(stats.get("hp", max_hp))
	hp = max_hp
	damage = float(stats.get("damage", damage))
	armor = float(stats.get("armor", armor))
	speed = float(stats.get("speed", speed))
	# Data files use canonical range tiles; runtime movement/combat uses world units.
	attack_range = MapData.range_tiles_to_world(float(stats.get("attack_range", attack_range)))
	vision_radius = MapData.range_tiles_to_world(float(stats.get("vision_radius", vision_radius)))
	is_ranged = stats.get("attack_range", 1) > 1
	attack_speed = 1.0 / maxf(0.1, float(stats.get("attack_interval", 1.0)))
	ResearchEffects.apply_unit_bonuses(self)  # Round 2 B: researched bonuses + tier chevron.
	UnitAbilities.setup(self)  # Round 2 C: kingdom unit ability.


func _setup_sprite() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = "UnitSprite"
	var tex_path: String = UnitData.get_unit_icon_path(unit_type, player_owner)
	if player_owner != 0:
		var alternate: String = tex_path.replace(".svg", "_enemy.svg")
		if ResourceLoader.exists(alternate):
			tex_path = alternate
	if tex_path != "" and ResourceLoader.exists(tex_path):
		_sprite.texture = load(tex_path)
	_sprite.scale = UNIT_SPRITE_SCALES.get(unit_type, Vector2(0.20, 0.20))
	_sprite.offset = UNIT_FOOT_OFFSET
	if KingdomArt.is_kingdom_texture(_sprite.texture):
		KingdomArt.configure_unit(_sprite, unit_type)
	add_child(_sprite)
	if _sprite.texture != null:
		if not _sprite_opaque_rect_cache.has(tex_path):
			var image: Image = _sprite.texture.get_image()
			_sprite_opaque_rect_cache[tex_path] = Rect2(image.get_used_rect()) if image != null else Rect2(Vector2.ZERO, _sprite.texture.get_size())
		_sprite_opaque_rect = _sprite_opaque_rect_cache[tex_path]
		_health_bar_y = floorf(_sprite.scale.y * (_sprite_opaque_rect.position.y - _sprite.texture.get_height() * 0.5 + _sprite.offset.y) - 6.0)
	# Team cloth has its own palette; neutral metal, skin and mounts retain
	# their material colors instead of receiving a full-sprite red wash.
	_sprite.modulate = Color.WHITE
	_sprite_team_modulate = _sprite.modulate
	_sprite_rest_scale = _sprite.scale
	_art_civilization = CivilizationData.for_player(player_owner)
	_action_presentation = UnitActionPresentation.new()
	_action_presentation.name = "ActionPresentation"
	_action_presentation.visible = false
	add_child(_action_presentation)
	_setup_ground_marks()
	_puppet = UnitPuppet.new()
	_last_visual_position = global_position


func get_visual_bounds() -> Rect2:
	## World bounds of visible artwork and markers, including the maximum
	## small pose excursion. Opaque texture bounds are cached at sprite setup.
	var size: float = get_visual_radius()
	var local_bounds := Rect2(-size - 2.5, 3.0 - size * 0.48 - 1.5, (size + 2.5) * 2.0, size * 0.96 + 3.0)
	if _sprite != null and _sprite.texture != null:
		var sprite_rect := Rect2(_sprite_opaque_rect.position - _sprite.texture.get_size() * 0.5 + _sprite.offset, _sprite_opaque_rect.size)
		if _sprite.flip_h:
			sprite_rect.position.x = -sprite_rect.end.x
		# Walking/work retain a compact four-unit pose envelope. Attacking needs
		# the five-unit lunge plus up to four units of head movement from its
		# foot-pivot rotation; current-pose-only padding could miss that stroke.
		var resting_sprite_rect := Rect2(sprite_rect.position * _sprite.scale, sprite_rect.size * _sprite.scale)
		var pose_margin: float = UNIT_VISUAL_ATTACK_MARGIN if current_state == State.ATTACKING or _attack_animation_remaining > 0.0 else UNIT_VISUAL_GAIT_MARGIN
		local_bounds = local_bounds.merge(resting_sprite_rect.grow(pose_margin))
		local_bounds = local_bounds.merge((_sprite.transform * sprite_rect).grow(0.1))
	if is_selected or hp < max_hp:
		local_bounds = local_bounds.merge(Rect2(-size * 1.25, _health_bar_y, size * 2.5, 3.0))
	if stance == Stance.STAND_GROUND:
		local_bounds = local_bounds.merge(Rect2(size, -6.5, 8.0, 9.0))
	if _action_presentation != null and _action_presentation.visible:
		local_bounds = local_bounds.merge(Rect2(Vector2(-24.0, -43.0) * UnitData.WORLD_VISUAL_SCALE, Vector2(48.0, 49.0) * UnitData.WORLD_VISUAL_SCALE))
	return global_transform.translated(_visual_offset) * local_bounds


## Where the unit is drawn this frame (the simulated position, eased).
func get_visual_position() -> Vector2:
	return global_position + _visual_offset


## World pixels per game second along the newest simulated step (zero when
## standing). Touch picking uses it to accept a tap where the figure was drawn
## a moment ago. Read-only presentation data; never feeds the simulation.
func get_drawn_velocity() -> Vector2:
	var span: float = _trail_t2 - _trail_t1
	if span <= 0.000001 or _trail_p1 == _trail_p2 or current_state == State.DEAD:
		return Vector2.ZERO
	return (_trail_p2 - _trail_p1) / span


## Presentation radius of the ground ring. Collision and separation keep the
## canonical UNIT_SIZES value.
func get_visual_radius() -> float:
	return float(UNIT_SIZES.get(unit_type, 10.0)) * UnitData.WORLD_VISUAL_SCALE


func get_health_bar_y() -> float:
	return _health_bar_y


## Where a bow or throwing arm releases, for sim and cosmetic projectiles.
func get_projectile_origin(toward: Vector2) -> Vector2:
	var direction: Vector2 = (toward - global_position).normalized()
	var height: float = 26.0 if unit_type == UnitData.UnitType.SIEGE else 18.0
	return global_position + (direction * 14.0 + Vector2(0.0, -height)) * UnitData.WORLD_VISUAL_SCALE


## Visible reaction to lost HP: flash and flinch. Shared by
## simulated units and inert network replicas; never changes any state the
## simulation reads.
func present_hit() -> void:
	_health_feedback_remaining = 2.0
	if _puppet != null:
		_puppet.hit(not GameManager.reduced_flashes)


func present_recoil(direction: Vector2) -> void:
	if _puppet != null:
		_puppet.recoil(direction)


func get_seconds_since_hit() -> float:
	return _puppet.seconds_since_hit() if _puppet != null else 99.0


## The same in the time of the match, also on a server that draws nobody.
func is_hit_within(seconds: float) -> bool:
	return _simulation_elapsed_seconds - _hit_at <= seconds


func get_last_hit_direction() -> Vector2:
	return _puppet.last_hit_direction() if _puppet != null else Vector2.ZERO


const PERF_STATE_KEYS: Array[StringName] = [&"unit.state.m_idle", &"unit.state.m_moving", &"unit.state.m_attacking", &"unit.state.m_gathering", &"unit.state.m_building", &"unit.state.m_dead", &"unit.state.m_garrisoned", &"unit.state.v_idle", &"unit.state.v_moving", &"unit.state.v_attacking", &"unit.state.v_gathering", &"unit.state.v_building", &"unit.state.v_dead", &"unit.state.v_garrisoned"]


## Game seconds until this unit's next think. Villagers at steady work stretch it.
func _think_interval() -> float:
	return sim_step


## True exactly once per frame, for the engine's own `_process` call that
## follows `_sim_frame`. Every `_process` override returns at once when it is.
func _is_engine_tick() -> bool:
	if _sim_engine_frame != Engine.get_process_frames():
		return false
	_sim_engine_frame = -1
	return true


func _sim_frame(delta: float) -> void:
	if not is_processing():
		return  # Frozen by a fixture: only direct `_process` calls think.
	if current_state == State.DEAD:
		_sim_engine_frame = Engine.get_process_frames()
		return
	_sim_clock += delta
	_present_pending += delta
	var seen: bool = presentation_enabled and visible and view_rect.has_point(global_position)
	# A steady worker given an order (or hit) returns to the ordinary cadence.
	if _sim_slots > 1 and _sim_clock < _sim_next_think and _think_interval() <= sim_step:
		_sim_next_think -= sim_step * floorf((_sim_next_think - _sim_clock) / sim_step)
		_sim_slots = 1
		_sim_last_think = maxf(_sim_last_think, _sim_clock - sim_step)
	if _sim_clock + 0.000001 >= _sim_next_think:
		var step: float = _sim_clock - _sim_last_think
		_sim_last_think = _sim_clock
		var drawn: Vector2 = global_position + _visual_offset
		_sim_engine_frame = -1
		_sim_driven = true
		var _pt: int = Time.get_ticks_usec() if PerfProbe.on else 0
		_process(step)
		if PerfProbe.on: PerfProbe.add(&"unit.think", _pt)
		_sim_driven = false
		# Keep the per-unit phase: skip whole steps after a long frame.
		_sim_slots = maxi(1, ceili(_think_interval() / sim_step - 0.01))
		_sim_next_think += sim_step * maxf(float(_sim_slots), floorf((_sim_clock - _sim_next_think) / sim_step) + 1.0)
		_think_pending = 0.0
		if legacy_interpolation_hold:
			# Pre-F4 ease, kept for A/B measurement only: the drawn position
			# held still on every think frame (a 20 Hz judder).
			var offset: Vector2 = drawn - global_position
			if seen and delta > 0.0 and not offset.is_zero_approx() and offset.length_squared() < VISUAL_SNAP_DISTANCE_SQUARED:
				_visual_offset_start = offset
				_visual_elapsed = 0.0
				_visual_span = ceilf((_sim_next_think - _sim_clock - 0.000001) / delta) * delta
				_visual_offset = offset
				_apply_visual_offset()
			elif _visual_offset != Vector2.ZERO:
				_visual_offset = Vector2.ZERO
				_apply_visual_offset()
		else:
			_record_trail()
			_ease_drawn_position(seen, true)
		if current_state == State.DEAD:
			_sim_engine_frame = Engine.get_process_frames()
			return
		_update_sprite_motion(_present_pending)
		_present_pending = 0.0
	else:
		_think_pending = _sim_clock - _sim_last_think
		if legacy_interpolation_hold:
			if _visual_offset != Vector2.ZERO:
				_visual_elapsed += delta
				_visual_offset = _visual_offset_start * (1.0 - _visual_elapsed / _visual_span) if _visual_elapsed + 0.000001 < _visual_span else Vector2.ZERO
				_apply_visual_offset()
		else:
			_ease_drawn_position(seen, false)
		# Unseen units settle their presentation clocks at think time only.
		# In a crowd, a figure doing nothing but breathing is posed at its
		# thinks (20 per real second); anything that moves, strikes, flinches
		# or gestures is posed every frame.
		if seen and not (crowd_on_screen > CROWD_POSE_UNITS and _visual_offset == Vector2.ZERO and _attack_animation_remaining <= 0.0 and _puppet != null and _puppet.is_resting()):
			_update_sprite_motion(_present_pending)
			_present_pending = 0.0
	if seen:
		_seen_counting += 1
	_sim_engine_frame = Engine.get_process_frames()


## After a think: the position just simulated joins the trail. A jump (spawn,
## garrison exit, a fixture or replica placing the node) restarts it there.
func _record_trail() -> void:
	var now: Vector2 = global_position
	if now.distance_squared_to(_trail_p2) > VISUAL_SNAP_DISTANCE_SQUARED:
		_trail_p0 = now
		_trail_p1 = now
		_trail_t0 = _sim_clock - sim_step * 2.0
		_trail_t1 = _sim_clock - sim_step
	else:
		_trail_p0 = _trail_p1
		_trail_t0 = _trail_t1
		_trail_p1 = _trail_p2
		_trail_t1 = _trail_t2
	_trail_p2 = now
	_trail_t2 = _sim_clock


## Every frame for a seen unit: draw where the trail was `interpolation_delay`
## ago. Unseen units draw at the simulated position.
func _ease_drawn_position(seen: bool, moved: bool) -> void:
	var offset := Vector2.ZERO
	if seen and global_position == _trail_p2 and not (_trail_p0 == _trail_p2 and _trail_p1 == _trail_p2):
		var at: float = _sim_clock - interpolation_delay
		var drawn: Vector2 = _trail_p2
		if at < _trail_t1:
			drawn = _trail_p0.lerp(_trail_p1, clampf((at - _trail_t0) / maxf(0.000001, _trail_t1 - _trail_t0), 0.0, 1.0))
		elif at < _trail_t2:
			drawn = _trail_p1.lerp(_trail_p2, (at - _trail_t1) / maxf(0.000001, _trail_t2 - _trail_t1))
		offset = drawn - _trail_p2
	if offset != _visual_offset or (moved and offset != Vector2.ZERO):
		_visual_offset = offset
		_apply_visual_offset()


## The node keeps the simulated position (targeting, spacing, fog and saves read
## it); only the drawn canvas item, and so its children and y-sort, is shifted.
func _apply_visual_offset() -> void:
	var drawn: Transform2D = transform
	drawn.origin += _visual_offset
	RenderingServer.canvas_item_set_transform(get_canvas_item(), drawn)


func _process(delta: float) -> void:
	if _is_engine_tick():
		return
	if current_state == State.DEAD:
		return
	# Exclusion retries use the same elapsed simulation as movement/combat.
	# The explicit guard also keeps manually stepped units frozen while paused.
	if not is_inside_tree() or not get_tree().paused:
		_simulation_elapsed_seconds += maxf(0.0, delta)

	attack_cooldown = maxf(0.0, attack_cooldown - delta)
	_auto_attack_timer = maxf(0.0, _auto_attack_timer - delta)
	_separation_timer = maxf(0.0, _separation_timer - delta)
	_navigation_repath_cooldown = maxf(0.0, _navigation_repath_cooldown - delta)
	_advance_attack_windup(delta)
	if _ability_kind != 0:
		UnitAbilities.tick(self, delta)

	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var _pp_state: int = current_state
	match current_state:
		State.IDLE:
			_process_idle(delta)
		State.MOVING:
			_process_moving(delta)
		State.ATTACKING:
			_process_attacking(delta)
		State.GATHERING:
			_process_gathering(delta)
		State.BUILDING:
			_process_building(delta)
	if PerfProbe.on:
		PerfProbe.add(PERF_STATE_KEYS[_pp_state + (7 if unit_type == UnitData.UnitType.VILLAGER else 0)], _pp)
		_pp = PerfProbe.add(&"unit.state", _pp)
	# A subclass that banks several frames into one think (Villager) still
	# animates with this frame's time only. `_sim_frame` animates by itself.
	if not _sim_driven:
		_update_sprite_motion(delta if _presentation_delta < 0.0 else _presentation_delta)
	_presentation_delta = -1.0
	if PerfProbe.on: PerfProbe.add(&"unit.sprite", _pp)

	# A selected worker's cargo gauge follows its load. Fighter marks are
	# static in local space and travel with the unit's canvas transform.
	if is_selected and unit_type == UnitData.UnitType.VILLAGER:
		queue_redraw()


## Selection, damage, healing and stance changes invalidate this item.
func _draw() -> void:
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var size: float = get_visual_radius()
	_refresh_health_bar()

	# A custom scene without the shared ground layer still needs a ring.
	if is_selected and _ground_shadow == null:
		var ground_ring := PackedVector2Array()
		for i in range(33):
			var angle: float = float(i) / 32.0 * TAU
			ground_ring.append(Vector2(cos(angle) * (size + 1.0), sin(angle) * size * 0.48 + 3.0))
		draw_polyline(ground_ring, Color("293235", 0.55), 3.4, true)
		draw_polyline(ground_ring, Color("e8e5db"), 1.8, true)

	# Stance indicator: shield icon for Stand Ground
	if stance == Stance.STAND_GROUND:
		var sx := size + 4.0
		var sy := -2.0
		var shield_pts := PackedVector2Array([
			Vector2(sx - 3, sy - 4),
			Vector2(sx + 3, sy - 4),
			Vector2(sx + 3, sy + 1),
			Vector2(sx, sy + 4),
			Vector2(sx - 3, sy + 1),
		])
		draw_colored_polygon(shield_pts, Color("293235"))
		draw_polyline(shield_pts, Color("b7c4ba"), 1.0)
	if PerfProbe.on: PerfProbe.add(&"unit.draw", _pp)


## A formation's rings show membership. The space over helmets is for wounds.
## Singles and pairs retain full detail.
func wants_health_bar() -> bool:
	if current_state == State.DEAD:
		return false
	var wounded: bool = hp <= max_hp * RED_HEALTH_SHARE if marker_inverse_zoom > FAR_INVERSE_ZOOM else hp < max_hp
	return wounded or is_given_target or (is_selected and not in_selected_formation)


## As thick on the screen as from near.
static func bar_height() -> float:
	return HEALTH_BAR_HEIGHT * marker_inverse_zoom if marker_inverse_zoom > 1.0 else HEALTH_BAR_HEIGHT


func _health_bar_shown() -> bool:
	return wants_health_bar() and not _bar_covered


## Another bar has the place (BattleMarks).
func set_bar_covered(covered: bool) -> void:
	if covered != _bar_covered:
		_bar_covered = covered
		_refresh_health_bar()


func is_bar_covered() -> bool:
	return _bar_covered


## In the world, where the bar is or would be.
func bar_rect() -> Rect2:
	var width: float = float(UNIT_SIZES.get(unit_type, 10.0)) * 2.3
	return Rect2(get_visual_position() + Vector2(-width * 0.5, _health_bar_y + HEALTH_BAR_HEIGHT - bar_height()), Vector2(width, bar_height()))


## The top of the bar, from the figure's feet.
func bar_top() -> float:
	return _health_bar_y + HEALTH_BAR_HEIGHT - bar_height() - 1.0


func _refresh_health_bar() -> void:
	if _health_bar == null:
		return
	var shown: bool = _health_bar_shown() or (not hero_name.is_empty() and current_state != State.DEAD)
	if _health_bar.visible != shown:
		_health_bar.visible = shown
	if shown:
		_health_bar.queue_redraw()


## The color says whose it is, on men and buildings alike. Your own turns
## to gold when Save hurt would send him home.
static func health_color(owner_id: int, share: float) -> Color:
	if owner_id != 0:
		return Color("f0563c")
	return Color("86d66e") if share > RED_HEALTH_SHARE else Color("ffd257")


func _draw_health_bar() -> void:
	if not hero_name.is_empty():
		_draw_star()
	if not _health_bar_shown():
		return
	var hp_ratio: float = hp / max_hp if max_hp > 0 else 0.0
	# A wound that is no longer fresh dims.
	var bar_width: float = float(UNIT_SIZES.get(unit_type, 10.0)) * 2.3
	var height: float = bar_height()
	var bar_y: float = bar_top() + 1.0
	var bar_alpha: float = 1.0
	if not is_selected and not is_given_target and hp_ratio > RED_HEALTH_SHARE:
		bar_alpha = lerpf(0.75, 1.0, clampf(_health_feedback_remaining / 0.5, 0.0, 1.0))
	_health_bar.draw_rect(Rect2(-bar_width / 2.0 - 1.0, bar_y - 1.0, bar_width + 2.0, height + 2.0), Color("293235", bar_alpha))
	var hp_color: Color = health_color(player_owner, hp_ratio)
	_health_bar.draw_rect(Rect2(-bar_width / 2.0, bar_y, bar_width * hp_ratio, height), Color(hp_color, bar_alpha))


## In the middle above his head: over the health bar, or in its place. Beside
## the mark of a man sent home to heal. It rises from his chest when he earns it.
func _draw_star() -> void:
	var reach: float = STAR_REACH * marker_inverse_zoom
	var place := Vector2(reach + Resting.MARK_SIZE * 0.5 if is_resting and player_owner == 0 else 0.0, _health_bar_y + (-2.0 if _health_bar_shown() else 3.0) - reach * 0.81)
	place = Vector2(0.0, _health_bar_y * 0.4).lerp(place, star_rise)
	reach *= lerpf(2.0, 1.0, star_rise)
	UnitGroundMarks.draw_star(_health_bar, place, reach, player_owner == 0)


func _draw_ground_shadow() -> void:
	UnitGroundMarks.draw_cell(_ground_shadow, UnitGroundMarks.SHADOW_RECT if player_owner == 0 else UnitGroundMarks.FOE_SHADOW_RECT)
	if is_selected or _ring_fades > 0.0:
		UnitGroundMarks.draw_cell(_ground_shadow, UnitGroundMarks.RING_RECT, 1.0 if is_selected else _ring_fades)


## He is let go of without a finger: his ring goes slowly.
func fade_ring() -> void:
	create_tween().tween_method(func(left: float) -> void:
		_ring_fades = left
		_ground_shadow.queue_redraw(), 1.0, 0.0, RING_FADE_SECONDS)


func _setup_ground_marks() -> void:
	var size: float = get_visual_radius()
	# Plain canvas items drawing one textured rect each (drawn once; not
	# Sprite2D, so code that frames a unit by its Sprite2D children still
	# sees only the figure).
	_ground_shadow = Node2D.new()
	_ground_shadow.name = "GroundShadow"
	_ground_shadow.draw.connect(_draw_ground_shadow)
	_ground_shadow.position = UnitGroundMarks.shadow_offset()
	_ground_shadow.scale = UnitGroundMarks.shadow_scale(size)
	_ground_shadow.z_as_relative = false
	_ground_shadow.z_index = GROUND_MARK_Z
	add_child(_ground_shadow)
	_owner_marker = Node2D.new()
	_owner_marker.name = "OwnerMarker"
	_owner_marker.draw.connect(UnitGroundMarks.draw_cell.bind(_owner_marker, UnitGroundMarks.MARKER_BAR_RECT if player_owner == 0 else UnitGroundMarks.MARKER_CHEVRON_RECT))
	_owner_marker.position = Vector2(0.0, 6.5)
	_owner_marker.z_as_relative = false
	_owner_marker.z_index = GROUND_MARK_Z
	add_child(_owner_marker)
	_health_bar = Node2D.new()
	_health_bar.name = "HealthBar"
	_health_bar.z_as_relative = false
	_health_bar.z_index = HEALTH_BAR_Z
	_health_bar.visible = false
	_health_bar.draw.connect(_draw_health_bar)
	add_child(_health_bar)
	_refresh_owner_marker()


## Each kingdom has its own cloth, so the figures tell the sides apart. Two of
## the same kingdom look alike: then, and with the setting for people who cannot
## tell the colors, your men have a small bar under the feet and theirs a chevron.
func _refresh_owner_marker() -> void:
	_marks_revision = marks_revision
	_refresh_health_bar()
	if _owner_marker == null:
		return
	_owner_marker.visible = shows_side_marks()
	_owner_marker.scale = Vector2.ONE * (marker_inverse_zoom / UnitGroundMarks.MARKER_DENSITY)


## The art follows the kingdom, so two armies of one kingdom need marks.
static func shows_side_marks() -> bool:
	return markers_clearer or CivilizationData.for_player(0) == CivilizationData.for_player(1)


## GameMap reports the camera zoom and marker setting; units re-read it lazily.
static func set_marker_view(inverse_zoom: float, clearer: bool) -> void:
	if is_equal_approx(inverse_zoom, marker_inverse_zoom) and clearer == markers_clearer:
		return
	marker_inverse_zoom = inverse_zoom
	markers_clearer = clearer
	marks_revision += 1


# --- State Machine ---

func set_state(new_state: int) -> void:
	if current_state == State.DEAD:
		return
	# Force-move is movement intent, not a stance. Any non-moving task must
	# discard it even when the state itself does not change.
	if new_state != State.MOVING:
		_force_move_active = false
		detach_attack_march()
	if current_state == new_state:
		return
	current_state = new_state
	# Reset stuck detection when entering MOVING state
	if new_state == State.MOVING:
		_stuck_timer = 0.0
		_last_move_pos = global_position
	state_changed.emit(self, new_state)
	queue_redraw()


func _process_idle(_delta: float) -> void:
	if UnitBattleSense.keeps_post(self):
		UnitBattleSense.settle(self)
	if _advance_queued_order():
		return
	# Look for nearby enemies to auto-attack (stand ground uses shorter range)
	_try_auto_attack()


func _process_moving(delta: float) -> void:
	if _told_to_run and WayOut.step(self, delta):
		return
	if _attack_march != null and _attack_march.call("holds", self):
		Marching.factor(self)  # An enemy he sees sends everybody on.
		_seek_on_the_way()
		return
	var navigation_result: int = _navigate_toward(
		move_target,
		NAVIGATION_POINT_TOLERANCE,
		delta,
		false,
		true
	)
	if navigation_result == NavigationResult.ARRIVED:
		_on_reached_destination()
		return
	if navigation_result == NavigationResult.UNREACHABLE:
		_on_navigation_unreachable(move_target)
		return
	_seek_on_the_way()


## A-Move and Patrol always scan. Other movement respects stance, while an
## explicit Move is gated by its no-engagement intent.
func _seek_on_the_way() -> void:
	if not _force_move_active and attack_target == null and (attack_move or stance == Stance.AGGRESSIVE):
		_try_auto_attack()


func _on_reached_destination() -> void:
	_reset_navigation()
	_force_move_active = false
	if _patrol_active and _patrol_point_a.distance_to(_patrol_point_b) > 8.0:
		_patrol_to_b = not _patrol_to_b
		move_target = _patrol_point_b if _patrol_to_b else _patrol_point_a
		set_state(State.MOVING)
		return
	if UnitBattleSense.returns_to_building(self):
		return
	if queued_orders.is_empty():
		var room: Vector2 = UnitBattleSense.room_beside(self)
		if room.is_finite():
			move_target = room
			return
		# Sent out from the place he guards, and nobody is left to fight.
		if attack_move and _post.is_finite() and move_target.distance_to(_post) > POST_SLACK and _go_back():
			return
	# He is as near as he gets, and the others show him the building he was sent at.
	if attack_move and UnitBattleSense.holds_building_order(self) and _is_valid_building_target(UnitBattleSense._ordered_building(self)) and UnitBattleSense.back_to_building(self):
		return
	if UnitBattleSense.holds_building_order(self) and global_position.distance_to(_ordered_place) > vision_radius:
		UnitBattleSense.give_up_building(self)
	attack_move = false
	set_state(State.IDLE)
	if _told_to_run and UnitBattleSense.keeps_post(self):
		UnitBattleSense.settle(self)
	arrived_at_destination.emit(self)
	if current_state == State.IDLE:
		_advance_queued_order()


## Advance along a bounded A* route. `accept_nearest_endpoint` is only for
## ground/flee orders; interactions must actually enter their action radius.
func _navigate_toward(
	target_position: Vector2,
	arrival_radius: float,
	delta: float,
	dynamic_target: bool = false,
	accept_nearest_endpoint: bool = false
) -> int:
	if global_position.distance_to(target_position) <= arrival_radius:
		return NavigationResult.ARRIVED

	var had_existing_path: bool = not path.is_empty() and path_index < path.size()
	if not _navigation_active or (not dynamic_target and _navigation_goal.distance_to(target_position) > 2.0):
		_navigation_active = true
		_navigation_goal = target_position
		_navigation_target_snapshot = target_position
		_navigation_failed_repaths = 0
		_navigation_stall_repaths = 0
		_navigation_repath_cooldown = NAVIGATION_REPATH_INTERVAL if had_existing_path else 0.0
		_stuck_timer = 0.0
		_last_move_pos = global_position
	elif dynamic_target:
		_navigation_goal = target_position

	var game_map := _get_navigation_map()
	if game_map == null:
		# Unit-only fixtures and editor previews do not have a GameMap. The real
		# match always does; retain deterministic direct motion only for that case.
		_move_in_direction(target_position - global_position, delta, null)
		return NavigationResult.MOVING

	var target_moved: bool = _navigation_target_snapshot.distance_to(target_position) >= NAVIGATION_DYNAMIC_REPATH_DISTANCE
	if dynamic_target and target_moved and _navigation_repath_cooldown <= 0.0:
		path = PackedVector2Array()
		path_index = 0

	if not path.is_empty() and path_index < path.size():
		var waypoint_blocked: bool = false
		if _navigation_map_typed:
			waypoint_blocked = not game_map.is_world_point_walkable(path[path_index])
		elif game_map.has_method("world_to_tile") and game_map.has_method("is_tile_walkable"):
			waypoint_blocked = not bool(game_map.call("is_tile_walkable", game_map.call("world_to_tile", path[path_index])))
		if waypoint_blocked:
			path = PackedVector2Array()
			path_index = 0
			_navigation_repath_cooldown = 0.0

	if path.is_empty() or path_index >= path.size():
		if _navigation_repath_cooldown > 0.0:
			return NavigationResult.MOVING
		if not _request_navigation_path(game_map, target_position, arrival_radius, dynamic_target):
			return _navigation_failure_result()

	_skip_redundant_start_waypoint(game_map)
	while path_index < path.size() and (global_position.distance_to(path[path_index]) <= NAVIGATION_POINT_TOLERANCE or _can_pass_occupied_waypoint(game_map)):
		path_index += 1
	if path_index >= path.size():
		if global_position.distance_to(target_position) <= arrival_radius:
			return NavigationResult.ARRIVED
		if accept_nearest_endpoint:
			return NavigationResult.ARRIVED
		path = PackedVector2Array()
		path_index = 0
		# Reaching an old pursuit waypoint is progress, not an unreachable
		# target. A fresh stationary-failure delay here lets a slower runner
		# repeatedly escape before its pursuer can enter weapon range.
		if dynamic_target and _navigation_target_snapshot.distance_to(target_position) > NAVIGATION_POINT_TOLERANCE:
			_navigation_repath_cooldown = 0.0
			return NavigationResult.MOVING
		_navigation_repath_cooldown = NAVIGATION_REPATH_INTERVAL
		_navigation_failed_repaths += 1
		return _navigation_failure_result()

	var direction: Vector2 = path[path_index] - global_position
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	_move_in_direction(direction, delta, game_map)
	if PerfProbe.on: PerfProbe.add(&"unit.state.step", _pp)

	if global_position.distance_to(_last_move_pos) > 2.0:
		_stuck_timer = 0.0
		_last_move_pos = global_position
		_navigation_failed_repaths = 0
		_navigation_stall_repaths = 0
	else:
		_stuck_timer += delta
		if _stuck_timer >= NAVIGATION_STUCK_TIMEOUT:
			_stuck_timer = 0.0
			_navigation_stall_repaths += 1
			path = PackedVector2Array()
			path_index = 0
			_navigation_repath_cooldown = 0.0
			if _navigation_stall_repaths >= NAVIGATION_MAX_STALL_REPATHS:
				return NavigationResult.UNREACHABLE
	return NavigationResult.MOVING


func _request_navigation_path(
	game_map: Node2D,
	target_position: Vector2,
	arrival_radius: float,
	dynamic_target: bool
) -> bool:
	if not game_map.has_method("get_navigation_world_path"):
		return false
	var route: PackedVector2Array = game_map.call(
		"get_navigation_world_path",
		global_position,
		target_position,
		arrival_radius
	)
	_navigation_target_snapshot = target_position
	_navigation_repath_cooldown = NAVIGATION_DYNAMIC_REPATH_INTERVAL if dynamic_target else NAVIGATION_REPATH_INTERVAL
	if route.is_empty():
		_navigation_failed_repaths += 1
		return false
	path = route
	path_index = 0
	return true


## A* includes the center of its starting tile. Retargeting mid-stride should
## continue to the next waypoint when clear, rather than backtrack to that
## center. Keep recovered starts and every later turn/endpoint intact.
func _skip_redundant_start_waypoint(game_map: Node2D) -> void:
	if path_index != 0 or path.size() < 2 or not game_map.has_method("world_to_tile") or not game_map.has_method("is_tile_walkable"):
		return
	var current_tile: Vector2i = game_map.call("world_to_tile", global_position)
	if not bool(game_map.call("is_tile_walkable", current_tile)) or current_tile != game_map.call("world_to_tile", path[0]):
		return
	if _is_navigation_segment_clear(global_position, path[1], game_map):
		path_index = 1


func _navigation_failure_result() -> int:
	if _navigation_failed_repaths >= NAVIGATION_MAX_FAILED_REPATHS:
		return NavigationResult.UNREACHABLE
	return NavigationResult.MOVING


func _can_pass_occupied_waypoint(game_map: Node2D) -> bool:
	# Intermediate tile centers describe a route, not places every traveller
	# must occupy. Keep final service/Move arrival semantics, but let a unit
	# pass an occupied center when the following segment is still walkable.
	if (current_state != State.MOVING and current_state != State.GATHERING and current_state != State.BUILDING) or path_index >= path.size() - 1:
		return false
	var waypoint: Vector2 = path[path_index]
	if global_position.distance_to(waypoint) > NAVIGATION_CROWDED_WAYPOINT_RADIUS:
		return false
	var occupied: bool = false
	var occupied_radius_squared: float = NAVIGATION_OCCUPIED_WAYPOINT_RADIUS * NAVIGATION_OCCUPIED_WAYPOINT_RADIUS
	for other: UnitBase in _navigation_neighbors:
		if is_instance_valid(other) and other.player_owner == player_owner and other.current_state != State.DEAD and waypoint.distance_squared_to(other.global_position) < occupied_radius_squared:
			occupied = true
			break
	return occupied and _is_navigation_segment_clear(global_position, path[path_index + 1], game_map)


func _is_navigation_segment_clear(from_position: Vector2, to_position: Vector2, game_map: Node2D) -> bool:
	if _navigation_map_typed and game_map == _navigation_map:
		return game_map.is_navigation_segment_clear(from_position, to_position, NAVIGATION_SEGMENT_SAMPLE_DISTANCE)
	if game_map == null or not game_map.has_method("world_to_tile") or not game_map.has_method("is_tile_walkable"):
		return true
	var previous_tile: Vector2i = game_map.call("world_to_tile", from_position)
	# Existing displacement/recovery can begin inside a newly blocked tile.
	# Preserve its escape behavior; ordinary movement starts on walkable ground.
	if not bool(game_map.call("is_tile_walkable", previous_tile)):
		return true
	var target_tile: Vector2i = game_map.call("world_to_tile", to_position)
	if not bool(game_map.call("is_tile_walkable", target_tile)):
		return false
	var tile_delta: Vector2i = (target_tile - previous_tile).abs()
	if tile_delta.x <= 1 and tile_delta.y <= 1:
		# A cell, two adjacent cells, or a fully open 2x2 block is convex.
		# These cover ordinary frame steps without a per-pixel map walk.
		if tile_delta.x == 0 or tile_delta.y == 0:
			return true
		return bool(game_map.call("is_tile_walkable", Vector2i(target_tile.x, previous_tile.y))) and bool(game_map.call("is_tile_walkable", Vector2i(previous_tile.x, target_tile.y)))
	var samples: int = maxi(1, int(ceil(from_position.distance_to(to_position) / NAVIGATION_SEGMENT_SAMPLE_DISTANCE)))
	for sample: int in range(1, samples + 1):
		var tile: Vector2i = game_map.call("world_to_tile", from_position.lerp(to_position, float(sample) / samples))
		if tile == previous_tile:
			continue
		if not bool(game_map.call("is_tile_walkable", tile)):
			return false
		if tile.x != previous_tile.x and tile.y != previous_tile.y:
			if not bool(game_map.call("is_tile_walkable", Vector2i(tile.x, previous_tile.y))) or not bool(game_map.call("is_tile_walkable", Vector2i(previous_tile.x, tile.y))):
				return false
		previous_tile = tile
	return true


func _move_in_direction(direction: Vector2, delta: float, game_map: Node2D) -> void:
	if direction.length() < 0.001:
		return
	var desired_dir: Vector2 = direction.normalized()
	_update_friendly_separation(desired_dir)
	var move_dir: Vector2 = desired_dir
	var intermediate_waypoint: bool = (current_state == State.MOVING or current_state == State.GATHERING or current_state == State.BUILDING) and path_index < path.size() - 1
	if (intermediate_waypoint or direction.length() > 10.0) and _separation_vector.length() > 0.0:
		move_dir = (desired_dir + _separation_vector).normalized()
	var separation_drag: float = clampf(_separation_vector.length() * 0.16, 0.0, 0.18)
	var step_distance: float = minf(get_movement_speed() * (1.0 - separation_drag) * delta, direction.length())
	var proposed_position: Vector2 = global_position + move_dir * step_distance
	# Passing must keep the next route point reachable as well. Otherwise a
	# later sideways step can tuck behind a solid corner after a safe shortcut.
	var keeps_route_visible: bool = not intermediate_waypoint or move_dir.is_equal_approx(desired_dir) or _is_navigation_segment_clear(proposed_position, global_position + direction, game_map)
	if not keeps_route_visible or not _is_step_clear(proposed_position, game_map):
		# Check the entire actual steered step, including solid corners. A clear
		# lookahead segment alone cannot make a later sideways step safe.
		proposed_position = global_position + desired_dir * step_distance
		if not _is_step_clear(proposed_position, game_map):
			return
	global_position = proposed_position


## _is_navigation_segment_clear(global_position, to_position). A step that ends
## in the tile this unit already stands on is clear by that rule whether or not
## the tile is walkable, and the unit index recorded that tile at the last move.
func _is_step_clear(to_position: Vector2, game_map: Node2D) -> bool:
	if _index_listed and _navigation_map_typed and game_map == _navigation_map and _index_position == global_position and game_map.world_to_tile(to_position) == _index_tile:
		return true
	return _is_navigation_segment_clear(global_position, to_position, game_map)


func _get_navigation_map() -> Node2D:
	if _navigation_map != null and is_instance_valid(_navigation_map):
		return _navigation_map
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor is Node2D and ancestor.has_method("get_navigation_world_path"):
			_navigation_map = ancestor as Node2D
			_navigation_map_typed = ancestor.has_method("is_navigation_segment_clear") and ancestor.has_method("is_world_point_walkable") and ancestor.has_method("is_entity_visible_to_player") and ancestor.has_method("get_units_near")
			return _navigation_map
		ancestor = ancestor.get_parent()
	return null


func _get_navigation_route(target_position: Vector2, arrival_radius: float) -> PackedVector2Array:
	var game_map := _get_navigation_map()
	if game_map == null or not game_map.has_method("get_navigation_world_path"):
		return PackedVector2Array([target_position])
	return game_map.call("get_navigation_world_path", global_position, target_position, arrival_radius)


func _reset_navigation(clear_path: bool = true) -> void:
	_navigation_active = false
	_navigation_goal = Vector2.ZERO
	_navigation_target_snapshot = Vector2.ZERO
	_navigation_repath_cooldown = 0.0
	_navigation_failed_repaths = 0
	_navigation_stall_repaths = 0
	_stuck_timer = 0.0
	_last_move_pos = global_position
	if clear_path:
		path = PackedVector2Array()
		path_index = 0


func _on_navigation_unreachable(target_position: Vector2) -> void:
	_reset_navigation()
	_clear_patrol()
	attack_move = false
	_forced_attack = false
	_force_move_active = false
	if UnitBattleSense.returns_to_building(self):
		return
	if _post.is_finite():
		_post = global_position  # No way back: he guards the place he is at.
	navigation_failed.emit(self, target_position)
	_ordered_place = Vector2.INF
	set_state(State.IDLE)
	if _told_to_run and UnitBattleSense.keeps_post(self):
		UnitBattleSense.settle(self)
	_advance_queued_order()


## Subclasses use this to invalidate task-specific callbacks whenever a fresh
## player/AI command supersedes the old intent.
func _before_new_command() -> void:
	# Round 2 D1: an order brings a garrisoned unit out; any other order drops
	# a pending walk to shelter (scripts/buildings/garrison.gd).
	if current_state == State.GARRISONED:
		Garrison.release_unit(self)
	elif not _preserve_order_intent:
		_garrison_target = null
	_command_generation += 1
	_cornered = false
	_held_seconds = 0.0
	_way_look_at = 0.0
	_way_begins = false
	detach_attack_march()
	_release_wall_place()
	if not _preserve_order_intent:
		_suspended_building_target = null
		_post = Vector2.INF
		_ran_here = false
		_storms = false
		if NetworkSession.server_mode:
			is_resting = false
		if not _executing_queued_order:
			orders_given += 1
			_ordered_place = Vector2.INF
			_before_chase = null
			queued_orders.clear()
			_told_to_run = false


## Append intent, not a stale route. Navigation resolves each leg when started.
func enqueue_order(order: Dictionary) -> bool:
	if current_state == State.DEAD or queued_orders.size() >= MAX_QUEUED_ORDERS:
		return false
	var kind: String = str(order.get("kind", ""))
	if kind == "move":
		if not order.get("position", Vector2.INF) is Vector2 or not (order["position"] as Vector2).is_finite():
			return false
	elif kind == "gather":
		if not has_method("command_gather") or int(order.get("target_id", 0)) <= 0:
			return false
	elif kind == "attack":
		if damage <= 0.0 or int(order.get("target_id", 0)) <= 0:
			return false
	elif kind != "dropoff" or not has_method("command_dropoff") or int(order.get("target_id", 0)) <= 0:
		return false
	queued_orders.append(order.duplicate())
	orders_given += 1
	if current_state == State.IDLE:
		return _advance_queued_order() or not queued_orders.is_empty()
	return true


func cancel_queued_orders() -> void:
	queued_orders.clear()


func _advance_queued_order() -> bool:
	while not queued_orders.is_empty() and current_state != State.DEAD:
		if NextOrders.waits(self):
			return NextOrders.start(self)
		if NextOrders.keeps_scout(self):
			return false
		var order: Dictionary = queued_orders.pop_front()
		_executing_queued_order = true
		var order_kind: String = str(order.get("kind", ""))
		if order_kind == "move":
			command_move(order["position"])
		elif order_kind == "gather":
			# A depleted or lost resource is skipped like a stale depot.
			var resource: Object = instance_from_id(int(order.get("target_id", 0)))
			if is_instance_valid(resource) and resource is Node2D and not (resource as Node2D).is_queued_for_deletion():
				call("command_gather", resource)
		elif order_kind == "attack":
			_told_to_run = false
			# A dead or vanished target is skipped; the route continues.
			var foe: Object = instance_from_id(int(order.get("target_id", 0)))
			if is_instance_valid(foe) and foe is Node2D and not (foe as Node2D).is_queued_for_deletion():
				if foe is UnitBase:
					command_attack(foe as UnitBase)
				elif foe is BuildingBase:
					command_attack_building(foe as BuildingBase)
		elif has_method("command_dropoff"):
			var target: Object = instance_from_id(int(order.get("target_id", 0)))
			if is_instance_valid(target) and target is Node2D:
				call("command_dropoff", target)
		_executing_queued_order = false
		if current_state != State.IDLE:
			return true
	return false


func set_attack_march(march: RefCounted) -> void:
	_attack_march = march


func get_attack_march() -> RefCounted:
	return _attack_march


func detach_attack_march() -> void:
	if _attack_march != null:
		_attack_march.call("detach", self)
		_attack_march = null


func _release_attack_march_for_combat() -> void:
	if _attack_march != null:
		_attack_march.call("release")
		_attack_march = null


func get_command_generation() -> int:
	return _command_generation


func get_movement_speed() -> float:
	var pace: float = speed * Marching.factor(self)
	# Whoever was sent together walks together; everything else keeps its speed.
	if _attack_march != null and current_state == State.MOVING:
		var cap: float = float(_attack_march.call("get_speed_cap", self))
		if cap > 0.0:
			return minf(pace, cap)
		_attack_march = null
	return speed * UnitAbilities.CHARGE_SPEED if current_state == State.ATTACKING and UnitAbilities.is_charging(self) else pace * RunDown.speed_of(self)


func _process_attacking(delta: float) -> void:
	_consider_nearby_threat()
	var building_fight: bool = attack_building_target != null
	# A swing already started at someone else is finished on the spot.
	if _attack_windup_remaining >= 0.0 and (_attack_windup_building != building_fight or _attack_windup_target != (attack_building_target if building_fight else attack_target)):
		return
	if building_fight:
		_process_attacking_building(delta)
		return
	if not _is_valid_target(attack_target):
		_leave_target()
		return
	if _ordered_place.is_finite() and attack_target.get_instance_id() == _ordered_id:
		_ordered_place = attack_target.global_position

	var dist: float = global_position.distance_to(attack_target.global_position)
	if dist > strike_reach(attack_target):
		if _should_abandon_auto_chase(attack_target, delta):
			_abandon_auto_chase()
			return
		if _is_held_up(dist, delta):
			return
		if UnitBattleSense.is_hopeless(self, attack_target) or UnitBattleSense.stops_at_arrows(self, attack_target):
			UnitBattleSense.give_up_chase(self)
			return
		if RunDown.is_at_heels(self, dist):
			_reset_navigation()
			_move_in_direction(attack_target.global_position - global_position, delta, _get_navigation_map())
			return
		var unit_result: int = _navigate_toward(
			attack_target.global_position,
			strike_reach(attack_target),
			delta,
			true,
			false
		)
		if unit_result == NavigationResult.UNREACHABLE:
			_temporarily_ignore_auto_target(attack_target)
			_leave_target()
	else:
		_auto_chase_elapsed = 0.0
		_approach_best = INF
		_reached_id = attack_target.get_instance_id()
		# Keep the accepted pursuit route while briefly inside weapon range.
		# A moving opponent can leave it again next frame; discarding the route
		# here would ask A* for the same short approach on every other frame.
		FightPlaces.step(self, delta)
		# In range, attack
		if attack_cooldown <= 0.0:
			_perform_attack()


func _process_attacking_building(delta: float) -> void:
	if not _is_valid_building_target(attack_building_target):
		_leave_target()
		return
	if UnitBattleSense.defends_group(self):
		return
	var reach: float = attack_range + WALL_REACH
	var dist: float = _get_building_attack_distance(attack_building_target)
	if dist > reach and _should_abandon_auto_chase(attack_building_target, delta):
		_abandon_auto_chase()
		return
	var result: int = _walk_to_wall_place(attack_building_target, dist, reach, delta)
	if result == NavigationResult.UNREACHABLE:
		_temporarily_ignore_auto_target(attack_building_target)
		UnitBattleSense.give_up_building(self)
		_leave_target()
	elif dist <= reach:
		_auto_chase_elapsed = 0.0
		if not UnitBattleSense.holds_building_order(self):
			_ordered_place = Vector2.INF
		if result == NavigationResult.ARRIVED:
			_reset_navigation()
			FightPlaces.step(self, delta)
		if attack_cooldown <= 0.0:
			_perform_building_attack()


## The target is dead, hidden, inside or out of reach. Turn to the next enemy
## in this same think, then to interrupted orders, then on to where the enemy
## the player tapped was last seen, and only then stand idle.
func _leave_target() -> void:
	if UnitBattleSense.looks_for_him(self):
		return
	attack_target = null
	attack_building_target = null
	_forced_attack = false
	_reset_navigation()
	_release_wall_place()
	if _before_chase != null:
		UnitBattleSense.recall_building(self)
	if UnitBattleSense.back_to_building(self):
		return
	if _suspended_building_target == null and (queued_orders.is_empty() or NextOrders.waits(self)):
		if not attack_move and not _post.is_finite() and UnitBattleSense.keeps_post(self):
			_post = global_position  # The order ends here.
		# A fresh engagement, measured from here or from the place it guards.
		_auto_engagement_origin = _post if _post.is_finite() else global_position
		_auto_chase_elapsed = 0.0
		_auto_attack_timer = 0.0
		_try_auto_attack()
		if attack_target != null or attack_building_target != null:
			return
	if _resume_post_combat_movement():
		return
	if queued_orders.is_empty() and (UnitBattleSense.go_on(self) or _go_back()):
		return
	set_state(State.IDLE)


## Back to the place it guards, fighting whom it meets on the way.
func _go_back() -> bool:
	if not _post.is_finite() or global_position.distance_to(_post) <= POST_SLACK:
		return false
	_reset_navigation()
	move_target = _post
	attack_move = true
	_forced_attack = false
	set_state(State.MOVING)
	return true


## On the way to a target it cannot reach yet: strike whoever is in reach
## without dropping the order (bows at once, others when the crowd holds
## them up), and take on someone else when there is no room left at the target.
## True while the unit should not walk on this think.
func _is_held_up(distance: float, delta: float) -> bool:
	if distance < _approach_best - 1.0:
		_approach_best = distance
		_approach_stalled = 0.0
	else:
		_approach_stalled += delta
	if attack_cooldown <= 0.0 and (_approach_stalled >= APPROACH_BLOCKED_SECONDS or (is_ranged and distance > strike_reach(attack_target) + SHOT_ON_THE_WAY_DISTANCE)):
		var near: UnitBase = UnitBattleSense.enemy_in_reach(self)
		if near != null:
			_strike(near)
			return true
	if not _forced_attack or _auto_attack_timer > 0.0:
		return false
	_auto_attack_timer = 0.3
	if _approach_stalled < APPROACH_GIVE_UP_SECONDS and UnitBattleSense.has_room(self, attack_target):
		return false
	var other: UnitBase = UnitAutoTargeting.best_unit(self, _get_auto_unit_acquisition_radius(maxf(vision_radius, strike_reach())), false, _who_to_follow())
	if other == null or other == attack_target:
		return false
	command_attack(other, false, false)
	return true


## `target` can be hit from this near. Two blades fight at arm's length; a bow has
## to be reached, or Warriors would beat Archers, and so has a villager. Whoever has
## reached one who stands still steps back to arm's length, so that others find room
## beside him. Null: how
## far he reaches a man on foot.
func strike_reach(target: UnitBase = null) -> float:
	var at_arms_length: bool = not is_ranged and unit_type != UnitData.UnitType.VILLAGER and (target == null or not (target.is_ranged or target.unit_type == UnitData.UnitType.VILLAGER))
	if not at_arms_length:
		return attack_range + REACH_MARGIN + (STEP_BACK if not is_ranged and target != null and target.get_instance_id() == _reached_id and target.current_state != State.MOVING else 0.0)
	return attack_range + REACH_MARGIN + COMBAT_ROOM + (HORSE_ROOM if unit_type == UnitData.UnitType.CAVALRY else 0.0) + (HORSE_ROOM if target != null and target.unit_type == UnitData.UnitType.CAVALRY else 0.0)


func _is_standable(point: Vector2) -> bool:
	var game_map: Node2D = _get_navigation_map()
	if _navigation_map_typed:
		return game_map.is_world_point_walkable(point)
	if game_map != null and game_map.has_method("is_tile_walkable") and game_map.has_method("world_to_tile"):
		return bool(game_map.call("is_tile_walkable", game_map.call("world_to_tile", point)))
	return true


func _get_building_attack_distance(building: BuildingBase) -> float:
	return _wall_distance_from(global_position, building)


func _wall_distance_from(point: Vector2, building: BuildingBase) -> float:
	var game_map := _get_navigation_map()
	if game_map != null and game_map.has_method("get_building_work_distance"):
		return float(game_map.call("get_building_work_distance", point, building.global_position, building.footprint))
	return point.distance_to(building.global_position)


## Melee soldiers each take their own place around the walls; they strike on
## the way there as soon as they are in reach. Bows and siege stop in range.
func _walk_to_wall_place(building: BuildingBase, distance: float, reach: float, delta: float) -> int:
	var game_map: Node2D = _get_navigation_map()
	var takes_place: bool = not is_ranged and _navigation_map_typed and (stance != Stance.STAND_GROUND or _forced_attack or attack_move)
	if not takes_place or distance > reach + WALL_PLACE_DISTANCE:
		return NavigationResult.ARRIVED if distance <= reach else _navigate_toward_building_target(building, delta)
	if _attack_windup_remaining >= 0.0:
		return NavigationResult.MOVING
	if _wall_place_target_id != building.get_instance_id() or not _is_standable(_wall_place):
		_release_wall_place()
		var route := PackedVector2Array([global_position])
		if distance > reach or StandingPlaces.pressure(global_position, StandingPlaces.occupied(self)) > 0.0:
			route = game_map.get_building_work_world_path(global_position, building.global_position, building.footprint, reach)
			route = StandingPlaces.spread_route(self, building, route, reach)
		if route.is_empty():
			return _navigate_toward_building_target(building, delta)
		_reset_navigation()
		_wall_place_target_id = building.get_instance_id()
		_wall_place = route[-1]
		StandingPlaces.claim(self, building, _wall_place)
		path = route
	_wall_walk_seconds += delta
	if distance <= reach and _wall_walk_seconds >= WALL_WALK_MAX_SECONDS:
		return NavigationResult.ARRIVED
	var result: int = _navigate_toward(_wall_place, NAVIGATION_POINT_TOLERANCE, delta, false, true)
	if result == NavigationResult.ARRIVED:
		_wall_walk_seconds = WALL_WALK_MAX_SECONDS
	return NavigationResult.ARRIVED if result == NavigationResult.UNREACHABLE and distance <= reach else result


func _release_wall_place() -> void:
	if _wall_place_target_id == 0:
		return
	_wall_place_target_id = 0
	_wall_walk_seconds = 0.0
	StandingPlaces.release(self)


func _navigate_toward_building_target(building: BuildingBase, delta: float) -> int:
	var game_map := _get_navigation_map()
	if game_map == null or not game_map.has_method("get_building_work_world_path"):
		return _navigate_toward(building.global_position, attack_range + WALL_REACH, delta, true, false)
	# The building anchor is a corner of the solid footprint. As with workers,
	# military approach a reachable perimeter, including the opposite edge.
	if not path.is_empty() and path_index < path.size():
		var waypoint: Vector2i = game_map.call("world_to_tile", path[path_index])
		if not bool(game_map.call("is_tile_walkable", waypoint)):
			_reset_navigation()
	if not _navigation_active:
		if _navigation_repath_cooldown > 0.0:
			return NavigationResult.MOVING
		var route: PackedVector2Array = game_map.call("get_building_work_world_path", global_position, building.global_position, building.footprint, attack_range + WALL_REACH)
		_navigation_repath_cooldown = NAVIGATION_REPATH_INTERVAL
		if route.is_empty():
			_navigation_failed_repaths += 1
			return _navigation_failure_result()
		path = route
		path_index = 0
		_navigation_goal = route[route.size() - 1]
	return _navigate_toward(_navigation_goal, NAVIGATION_POINT_TOLERANCE, delta, false, false)


func _process_gathering(_delta: float) -> void:
	# Overridden in villager.gd
	pass


func _process_building(_delta: float) -> void:
	# Overridden in villager.gd
	pass


# --- Combat ---

func _try_auto_attack() -> void:
	if _force_move_active:
		return
	if damage <= 0.0:
		return  # Non-combat units (scouts with 0 damage)
	if _auto_attack_timer > 0.0:
		return  # Throttle: only scan every 0.3s to reduce O(n²) group queries
	_auto_attack_timer = 0.3
	# A spotter may reveal a target beyond this unit's own sight. Acquisition
	# must include usable weapon reach; the canonical visibility check still
	# rejects hidden targets. Stand ground retains its bounded engagement.
	var search_radius: float = attack_range + 16.0 if stance == Stance.STAND_GROUND else maxf(vision_radius, strike_reach())
	search_radius = _get_auto_unit_acquisition_radius(search_radius)
	# On a march, or with a next order, a person's soldiers fight people and walk
	# past walls, Siege too. Neither does who ran here look for one.
	# Who storms takes down every wall he comes to.
	var passes_walls: bool = not UnitBattleSense.is_storming(self) and (NextOrders.waits(self) or _ran_here or (attack_move and UnitBattleSense.keeps_post(self)))
	var building_radius: float = 0.0 if passes_walls else maxf(search_radius * 0.5, attack_range + WALL_REACH)
	var buildings_first: bool = bool(UnitData.UNITS.get(unit_type, {}).get("auto_target_buildings_first", false))
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var target: Node2D = UnitAutoTargeting.find_target(self, search_radius, building_radius, buildings_first, _who_to_follow(), UnitBattleSense.may_raze.bind(self) if UnitBattleSense.keeps_post(self) else Callable())
	if PerfProbe.on: PerfProbe.add(&"unit.state.autotarget", _pp)
	var aimed: BuildingBase = UnitBattleSense.aimed_at(self, search_radius) if not target is UnitBase else null
	if target is UnitBase:
		command_attack(target as UnitBase, false, false)
	elif aimed != null:
		_preserve_order_intent = true
		command_attack_building(aimed)
		_preserve_order_intent = false
	elif target is BuildingBase:
		_take_down(target as BuildingBase)
	elif current_state != State.MOVING and not attack_move:
		var enemy: UnitBase = UnitBattleSense.enemy_of_friend(self)
		if enemy != null:
			command_attack(enemy, false, false)
			_helping_friend = true
			return
		var wall: BuildingBase = UnitBattleSense.next_wall(self)
		if wall != null:
			_take_down(wall)
		else:
			TownWatch.calls(self)


## In an enemy town nobody guards a place: they go on from wall to wall.
func _take_down(building: BuildingBase) -> void:
	_post = Vector2.INF
	command_attack_building(building, false, false)


## Leaves out the enemies too far from the place it guards, and on the way to a
## building those who strike nobody.
func _who_to_follow() -> Callable:
	if UnitBattleSense.holds_building_order(self):
		return UnitBattleSense.may_turn_on.bind(self)
	return UnitBattleSense.may_follow.bind(self) if _post.is_finite() or UnitBattleSense.keeps_post(self) else Callable()


func _get_auto_unit_acquisition_radius(default_radius: float) -> float:
	# Both idle acquisition and threat switches must fit a stationary guard's
	# engagement reach. Otherwise it immediately abandons/ignores that target,
	# even if the enemy then moves into reach. Advancing orders keep their scan.
	if stance == Stance.STAND_GROUND and not attack_move:
		return strike_reach()
	return default_radius


func can_auto_retaliate() -> bool:
	## Unit roles can opt out without disabling explicit attack commands.
	return damage > 0.0 and not _force_move_active


func respond_to_attacker(attacker: UnitBase) -> void:
	if not can_auto_retaliate() or not _is_valid_target(attacker):
		return
	# Explicit unit duels stay committed. A building assault can briefly defend
	# itself, retaining its original target and a cooldown against target churn.
	var defending_assault: bool = _is_valid_building_target(attack_building_target)
	if (_forced_attack and not defending_assault) or _simulation_elapsed_seconds < _retaliation_ready_at:
		return
	if attacker.player_owner == player_owner or _is_valid_target(attack_target):
		return
	if stance == Stance.STAND_GROUND and not attack_move and global_position.distance_to(attacker.global_position) > strike_reach(attacker):
		return
	if global_position.distance_to(attacker.global_position) > strike_reach(attacker) and not UnitBattleSense.may_follow(attacker, self):
		return
	var saved_building: WeakRef = weakref(attack_building_target) if defending_assault else null
	var saved_forced: bool = _forced_attack
	_preserve_order_intent = true
	command_attack(attacker, false, false)
	_preserve_order_intent = false
	if defending_assault:
		_suspended_building_target = saved_building
		_suspended_building_forced = saved_forced


func _consider_nearby_threat() -> void:
	# Stay committed to a target in weapon range, unless it runs away while
	# others are still fighting. A normal fighter chasing a
	# distant target or hitting a building can help an immediate nearby fight;
	# siege retains its deliberate building role and explicit orders always win.
	# A gallop goes on to the one it was aimed at.
	if UnitAbilities.is_charging(self) and _is_valid_target(attack_target) and not UnitAbilities.stops_charge(attack_target):
		return
	if _forced_attack or _suspended_building_target != null or _auto_attack_timer > 0.0 or _attack_windup_remaining >= 0.0:
		return
	if _is_valid_target(attack_target) and not attack_target.is_running_from(self) and global_position.distance_to(attack_target.global_position) <= strike_reach(attack_target):
		return
	if attack_building_target != null and bool(UnitData.UNITS.get(unit_type, {}).get("auto_target_buildings_first", false)):
		return
	_auto_attack_timer = 0.3
	var threat_radius: float = _get_auto_unit_acquisition_radius(maxf(vision_radius, strike_reach()))
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	# A person's soldiers leave a wall they chose themselves for anybody at all.
	var threat: UnitBase = UnitAutoTargeting.best_unit(self, threat_radius, false, _who_to_follow()) if attack_building_target != null and UnitBattleSense.is_led_by_hand(self) else UnitAutoTargeting.find_nearby_threat(self, threat_radius, _who_to_follow())
	if PerfProbe.on: PerfProbe.add(&"unit.state.autotarget", _pp)
	if threat != null and threat != attack_target:
		command_attack(threat, false, false)


## Told to run, still on the way, and getting away from this enemy.
func is_running_from(enemy: UnitBase) -> bool:
	return _told_to_run and not _cornered and current_state == State.MOVING and (move_target - global_position).dot(global_position - enemy.global_position) > 0.0


func _should_abandon_auto_chase(target: Node2D, delta: float) -> bool:
	if _forced_attack or UnitAbilities.is_charging(self):
		return false
	if stance == Stance.STAND_GROUND and not attack_move:
		return true
	_auto_chase_elapsed += delta
	if _auto_chase_elapsed >= AUTO_CHASE_MAX_SECONDS:
		return true
	if target is UnitBase and not UnitBattleSense.may_follow(target, self):
		return true
	if target is UnitBase and _post.is_finite():
		return false
	return (not target is BuildingBase and _auto_engagement_origin.distance_to(target.global_position) > _get_auto_chase_leash())


func _get_auto_chase_leash() -> float:
	return maxf(AUTO_CHASE_MIN_DISTANCE, maxf(vision_radius * 2.0, attack_range + 64.0)) + (UnitBattleSense.HELP_RADIUS if _helping_friend else 0.0)


func _abandon_auto_chase() -> void:
	_temporarily_ignore_auto_target(attack_target if is_instance_valid(attack_target) else attack_building_target)
	attack_target = null
	attack_building_target = null
	_cancel_attack_windup()
	_reset_navigation()
	_release_wall_place()
	if UnitBattleSense.back_to_building(self) or _resume_post_combat_movement():
		return
	# Somebody else may be fighting within the ground it guards.
	var other: UnitBase = UnitAutoTargeting.best_unit(self, _get_auto_unit_acquisition_radius(maxf(vision_radius, strike_reach())), false, _who_to_follow())
	if other != null and _auto_engagement_origin.distance_to(other.global_position) <= _get_auto_chase_leash():
		_auto_chase_elapsed = 0.0
		command_attack(other, false, false)
		return
	# An idle defender returns to the place it was guarding. A fleeing enemy
	# cannot pull it farther away again on each acquisition cooldown.
	if UnitBattleSense.keeps_post(self):
		if not _post.is_finite():
			_post = _auto_engagement_origin
		if not _go_back():
			set_state(State.IDLE)
		return
	if global_position.distance_to(_auto_engagement_origin) > NAVIGATION_POINT_TOLERANCE:
		move_target = _auto_engagement_origin
		_force_move_active = true
		set_state(State.MOVING)
	else:
		set_state(State.IDLE)


func _perform_attack() -> void:
	if damage <= 0.0 or not _is_valid_target(attack_target) or _attack_windup_remaining >= 0.0:
		return
	var target: UnitBase = UnitBattleSense.strike_target(self, attack_target)
	if target != null:
		_strike(target)


func _strike(target: UnitBase) -> void:
	attack_cooldown = 1.0 / attack_speed
	_begin_attack_windup(target, false)
	_attack_windup_pledge = Combat.calculate_unit_damage(self, target) + UnitAbilities.pending_charge_damage(self, target)
	target.pledge_damage(_attack_windup_pledge)


func pledge_damage(amount: float) -> void:
	_pledged_damage = maxf(0.0, _pledged_damage + amount)


func _perform_building_attack() -> void:
	if damage <= 0.0 or not _is_valid_building_target(attack_building_target) or _attack_windup_remaining >= 0.0:
		return
	attack_cooldown = 1.0 / attack_speed
	_hit_wall_at = _simulation_elapsed_seconds
	_begin_attack_windup(attack_building_target, true)


func _begin_attack_windup(target: Node2D, building_target: bool) -> void:
	var stats: Dictionary = UnitData.UNITS.get(unit_type, {})
	_attack_windup_remaining = maxf(0.0, float(stats.get("attack_windup", 0.12)))
	_attack_windup_target = target
	_attack_windup_building = building_target
	_attack_animation_duration = _attack_windup_remaining + ATTACK_RECOVERY_SECONDS
	_attack_animation_remaining = _attack_animation_duration
	_attack_animation_direction = (target.global_position - global_position).normalized()
	if _sprite != null and absf(_attack_animation_direction.x) > 0.01:
		_sprite.flip_h = _attack_animation_direction.x < 0.0


func _advance_attack_windup(delta: float) -> void:
	if _attack_windup_remaining < 0.0:
		return
	_attack_windup_remaining -= delta
	if _attack_windup_remaining > 0.0:
		return
	var target: Variant = _attack_windup_target
	var building_target: bool = _attack_windup_building
	if (current_state != State.ATTACKING and not _cornered) or not (_is_valid_building_target(target) if building_target else _is_valid_target(target)):
		_cancel_attack_windup()
		return
	_end_attack_windup()
	if building_target:
		var building := target as BuildingBase
		if _get_building_attack_distance(building) > attack_range + WALL_REACH + 4.0:
			return
		Combat.deal_damage_to_building(self, building)
		if BattleFX.get_fx() != null:
			BattleFX.building_struck(self, building)
		elif get_tree().current_scene != null:
			VFX.hit_burst(get_tree(), building.global_position, Color(1.0, 0.7, 0.3))
	else:
		var unit := target as UnitBase
		if global_position.distance_to(unit.global_position) > strike_reach(unit) + 4.0 + RunDown.step_of(unit):
			return
		if is_ranged:
			Combat.launch_ranged_attack(self, unit)
		else:
			Combat.queue_melee_attack(self, unit)


## A swing that is called off before the blow costs nothing.
func _cancel_attack_windup() -> void:
	if _attack_windup_remaining >= 0.0:
		attack_cooldown = 0.0
	_end_attack_windup()


func _end_attack_windup() -> void:
	if _attack_windup_pledge > 0.0 and is_instance_valid(_attack_windup_target):
		_attack_windup_target.call("pledge_damage", -_attack_windup_pledge)
	_attack_windup_pledge = 0.0
	_attack_windup_remaining = -1.0
	_attack_windup_target = null
	_attack_windup_building = false


func _update_sprite_motion(delta: float) -> void:
	if _sprite == null:
		return
	if _health_feedback_remaining > 0.0:
		_health_feedback_remaining = maxf(0.0, _health_feedback_remaining - delta)
		if _health_feedback_remaining <= 0.5:
			queue_redraw()
	_animation_clock += delta
	_attack_animation_remaining = maxf(0.0, _attack_animation_remaining - delta)
	if _uses_network_work_pose and _network_work_pose.x > 0.0:
		_network_work_pose.y = fposmod(_network_work_pose.y + maxf(0.0, delta) / _network_work_pose.z, 1.0)
	var drawn_position: Vector2 = global_position + _visual_offset
	var displacement: Vector2 = drawn_position - _last_visual_position
	_last_visual_position = drawn_position
	# The pose itself (gait, idle, strike, flinch) lives in UnitPuppet. It is
	# skipped where nobody can see it; the next visible frame blends back in.
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	if presentation_enabled and visible and view_rect.has_point(global_position):
		if _marks_revision != marks_revision:
			_refresh_owner_marker()
		_puppet.update(self, delta, displacement)
		if PerfProbe.on: PerfProbe.add(&"unit.puppet", _pp)
	else:
		_puppet.tick_unseen(self, delta, displacement)
		if PerfProbe.on: PerfProbe.add(&"unit.puppet_unseen", _pp)


func get_work_presentation() -> Vector3:
	return _network_work_pose if _uses_network_work_pose else Vector3.ZERO


func apply_work_presentation(value: Variant) -> void:
	## Visible action only; never carry a target, cargo or hidden economic order.
	_uses_network_work_pose = true
	_network_work_pose = Vector3.ZERO
	if not value is Array or value.size() != 3:
		return
	for component: Variant in value:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return
		if not is_finite(float(component)):
			return
	var kind: int = int(value[0])
	if not UnitActionPresentation.is_work_action(kind) or float(kind) != float(value[0]):
		return
	if float(value[1]) < 0.0 or float(value[1]) > 1.0 or float(value[2]) < 0.2 or float(value[2]) > 4.0:
		return
	_network_work_pose = Vector3(kind, float(value[1]), float(value[2]))


func _attack_pose_strength(elapsed: float, windup: float) -> float:
	## Anticipate, strike at the existing release, then recover in 160 ms.
	var preparation: float = windup * 0.4
	if elapsed < preparation:
		return -sin(maxf(0.0, elapsed) / preparation * PI) * 0.2
	if elapsed < windup:
		return sin((elapsed - preparation) / (windup - preparation) * PI * 0.5)
	return cos(clampf((elapsed - windup) / 0.16, 0.0, 1.0) * PI * 0.5)


# Freed Object handles fail typed Object parameters before the body can run.
# Keep this lifetime boundary as Variant, then narrow only after validation.
func _is_valid_target(target: Variant) -> bool:
	if not is_instance_valid(target) or not target is UnitBase:
		return false
	var unit := target as UnitBase
	if not _can_track_entity(unit):
		return false
	return unit.current_state != State.DEAD and unit.current_state != State.GARRISONED


func _is_valid_building_target(target: Variant) -> bool:
	if not is_instance_valid(target) or not target is BuildingBase:
		return false
	var building := target as BuildingBase
	if not _can_track_entity(building):
		return false
	return building.state != BuildingBase.State.DESTROYED


func _can_track_entity(entity: Node2D) -> bool:
	var game_map := _get_navigation_map()
	if _navigation_map_typed:
		return game_map.is_entity_visible_to_player(entity, player_owner)
	if game_map != null and game_map.has_method("is_entity_visible_to_player"):
		return bool(game_map.call("is_entity_visible_to_player", entity, player_owner))
	return true


func _temporarily_ignore_auto_target(target: Node2D) -> void:
	if target == null or not is_instance_valid(target):
		return
	_ignored_auto_targets_until[target.get_instance_id()] = _simulation_elapsed_seconds + AUTO_TARGET_IGNORE_SECONDS


func _is_auto_target_temporarily_ignored(target: Node2D) -> bool:
	if target == null or not is_instance_valid(target):
		return true
	var instance_id: int = target.get_instance_id()
	if not _ignored_auto_targets_until.has(instance_id):
		return false
	var expires_at: float = float(_ignored_auto_targets_until[instance_id])
	if _simulation_elapsed_seconds >= expires_at:
		_ignored_auto_targets_until.erase(instance_id)
		return false
	return true


# --- Commands (called by selection/AI systems) ---

## Read-only route feedback follows navigation's live waypoints, including
## repaths and combat detours. Never invent a straight route through blockers.
func get_remaining_navigation_path() -> PackedVector2Array:
	var remaining := PackedVector2Array()
	if current_state in [State.IDLE, State.DEAD] or path_index >= path.size():
		return remaining
	# A reusable chase route is internal while the fighter is already in
	# reach. Hide it until movement actually resumes, including target loss.
	if current_state == State.ATTACKING and attack_target != null:
		if not _is_valid_target(attack_target) or global_position.distance_to(attack_target.global_position) <= strike_reach(attack_target):
			return remaining
	remaining.append(global_position)
	for index: int in range(maxi(0, path_index), path.size()):
		if remaining[remaining.size() - 1].distance_squared_to(path[index]) > 1.0:
			remaining.append(path[index])
	if remaining.size() < 2:
		remaining.clear()
	return remaining


func command_move(target_pos: Vector2) -> void:
	if current_state == State.DEAD:
		return
	var leaving_fight: bool = UnitBattleSense.is_leaving_fight(self, target_pos)
	_before_new_command()
	_told_to_run = _told_to_run or leaving_fight
	_cancel_attack_windup()
	_attack_animation_remaining = 0.0
	_clear_patrol()
	move_target = target_pos
	attack_target = null
	attack_building_target = null
	attack_move = false
	_forced_attack = false
	_force_move_active = true
	_reset_navigation()
	set_state(State.MOVING)


func command_move_path(nav_path: PackedVector2Array) -> void:
	if current_state == State.DEAD:
		return
	if nav_path.is_empty():
		return
	var leaving_fight: bool = UnitBattleSense.is_leaving_fight(self, nav_path[nav_path.size() - 1])
	_before_new_command()
	_told_to_run = _told_to_run or leaving_fight
	_cancel_attack_windup()
	_attack_animation_remaining = 0.0
	_clear_patrol()
	_reset_navigation()
	path = nav_path
	path_index = 0
	move_target = nav_path[nav_path.size() - 1]
	attack_target = null
	attack_building_target = null
	attack_move = false
	_forced_attack = false
	_force_move_active = true
	set_state(State.MOVING)


func command_attack(target: UnitBase, force_chase: bool = true, clear_patrol: bool = true) -> void:
	if current_state == State.DEAD or damage <= 0.0:
		return
	if not _is_valid_target(target):
		return
	if target.player_owner != player_owner:
		_release_attack_march_for_combat()
	var same_target: bool = current_state == State.ATTACKING and attack_target == target
	if current_state != State.ATTACKING or _forced_attack or force_chase:
		_auto_engagement_origin = _post if _post.is_finite() else global_position
		_auto_chase_elapsed = 0.0
		_helping_friend = false
	var preserve_intent: bool = _preserve_order_intent
	_preserve_order_intent = preserve_intent or not force_chase
	_before_new_command()
	_preserve_order_intent = preserve_intent
	# A strike already winding up is always finished first. Reconfirming the
	# same opponent also keeps the route to a moving target.
	if not same_target:
		_chased_from = Vector2.INF
		_approach_best = INF
		_approach_stalled = 0.0
		_reset_navigation()
	if clear_patrol:
		_clear_patrol()
	if force_chase:
		# A fresh explicit attack replaces a previous attack-move destination;
		# auto-acquisition keeps that destination so movement resumes after combat.
		attack_move = false
	attack_target = target
	attack_building_target = null
	_forced_attack = force_chase
	_force_move_active = false
	set_state(State.ATTACKING)


func command_attack_building(target: BuildingBase, force_chase: bool = true, clear_patrol: bool = true) -> void:
	if current_state == State.DEAD or damage <= 0.0:
		return
	if not _is_valid_building_target(target):
		return
	if target.player_owner != player_owner:
		_release_attack_march_for_combat()
	var same_target: bool = current_state == State.ATTACKING and attack_building_target == target
	if current_state != State.ATTACKING or _forced_attack or force_chase:
		_auto_engagement_origin = _post if _post.is_finite() else global_position
		_auto_chase_elapsed = 0.0
		_helping_friend = false
	var preserve_intent: bool = _preserve_order_intent
	_preserve_order_intent = preserve_intent or not force_chase
	_before_new_command()
	_preserve_order_intent = preserve_intent
	if not same_target:
		_reset_navigation()
	if clear_patrol:
		_clear_patrol()
	if force_chase:
		attack_move = false
	attack_building_target = target
	attack_target = null
	_forced_attack = force_chase
	_force_move_active = false
	set_state(State.ATTACKING)


func command_attack_move(target_pos: Vector2) -> void:
	if current_state == State.DEAD:
		return
	_before_new_command()
	_cancel_attack_windup()
	_attack_animation_remaining = 0.0
	_clear_patrol()
	attack_move = true
	_forced_attack = false
	_force_move_active = false
	move_target = target_pos
	attack_target = null
	attack_building_target = null
	_reset_navigation()
	set_state(State.MOVING)


func command_attack_move_path(nav_path: PackedVector2Array) -> void:
	if current_state == State.DEAD:
		return
	if nav_path.is_empty():
		return
	_before_new_command()
	_cancel_attack_windup()
	_attack_animation_remaining = 0.0
	_clear_patrol()
	_reset_navigation()
	attack_move = true
	_forced_attack = false
	_force_move_active = false
	path = nav_path
	path_index = 0
	move_target = nav_path[nav_path.size() - 1]
	attack_target = null
	attack_building_target = null
	set_state(State.MOVING)


func command_patrol(target_pos: Vector2) -> void:
	if current_state == State.DEAD:
		return
	var distance: float = global_position.distance_to(target_pos)
	if distance < 8.0:
		return
	_before_new_command()
	_cancel_attack_windup()
	_attack_animation_remaining = 0.0
	_patrol_active = true
	_patrol_point_a = global_position
	_patrol_point_b = target_pos
	_patrol_to_b = true
	attack_move = true
	_forced_attack = false
	_force_move_active = false
	move_target = target_pos
	attack_target = null
	attack_building_target = null
	_reset_navigation()
	set_state(State.MOVING)


func command_stop() -> void:
	if current_state == State.DEAD:
		return
	_before_new_command()
	_cancel_attack_windup()
	_attack_animation_remaining = 0.0
	_clear_patrol()
	attack_target = null
	attack_building_target = null
	attack_move = false
	_forced_attack = false
	_force_move_active = false
	# Allow the issued Stop to settle visibly before idle stance scanning.
	_auto_attack_timer = maxf(_auto_attack_timer, 0.35)
	_reset_navigation()
	set_state(State.IDLE)


func _clear_patrol() -> void:
	_patrol_active = false
	_patrol_point_a = Vector2.ZERO
	_patrol_point_b = Vector2.ZERO
	_patrol_to_b = true


func _resume_post_combat_movement() -> bool:
	if _suspended_building_target != null:
		var building: Variant = _suspended_building_target.get_ref()
		_suspended_building_target = null
		if _is_valid_building_target(building) and building.player_owner != player_owner:
			attack_target = null
			attack_building_target = building
			_forced_attack = _suspended_building_forced
			_retaliation_ready_at = _simulation_elapsed_seconds + 1.0
			_reset_navigation()
			set_state(State.ATTACKING)
			return true
	if _patrol_active:
		var patrol_target: Vector2 = _patrol_point_b if _patrol_to_b else _patrol_point_a
		if global_position.distance_to(patrol_target) > 5.0:
			move_target = patrol_target
			_reset_navigation()
			set_state(State.MOVING)
			return true
	if attack_move and not path.is_empty() and path_index < path.size():
		set_state(State.MOVING)
		return true
	if attack_move and global_position.distance_to(move_target) > 5.0:
		_reset_navigation()
		set_state(State.MOVING)
		return true
	if not queued_orders.is_empty():
		set_state(State.IDLE)
		return _advance_queued_order()
	return false


func _update_friendly_separation(movement_direction: Vector2 = Vector2.ZERO) -> void:
	if _separation_timer > 0.0:
		return
	_separation_timer = FRIENDLY_SEPARATION_REFRESH
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var repel := Vector2.ZERO
	# Workers use GATHERING/BUILDING even while following a work route. The
	# supplied direction distinguishes actual travel from standing work/combat.
	var navigating: bool = (current_state == State.MOVING or current_state == State.GATHERING or current_state == State.BUILDING) and not movement_direction.is_zero_approx()
	_navigation_neighbors.clear()
	# Only travelling units consume the wider crowded-waypoint neighborhood.
	# 18 is the largest current role radius (Siege); exact role checks follow.
	var own_size: float = UNIT_SIZES.get(unit_type, 12.0)
	var own_position: Vector2 = global_position
	var fights: bool = current_state == State.ATTACKING and attack_building_target == null and unit_type != UnitData.UnitType.VILLAGER
	# Whoever is still on his way to his man passes close by his friends. Else the
	# right soldiers reach the enemies they beat too late.
	var has_come_up: bool = fights and is_instance_valid(attack_target) and attack_target.get_instance_id() == _reached_id
	var room: float = 8.0 + (COMBAT_ROOM if has_come_up else 0.0)
	var neighborhood: float = maxf(FRIENDLY_SEPARATION_RADIUS, own_size + 18.0 + room)
	if navigating: neighborhood += NAVIGATION_CROWDED_WAYPOINT_RADIUS
	for node in get_nearby_units(neighborhood):
		if node == self or not (node is UnitBase):
			continue
		var other: UnitBase = node as UnitBase
		if not is_instance_valid(other) or other.current_state == State.DEAD:
			continue
		var offset: Vector2 = own_position - other.global_position
		# Figures are taller than wide: one behind the other hides more of him.
		var dist: float = (offset * COMBAT_VIEW).length() if fights and other.player_owner == player_owner else offset.length()
		var desired_spacing: float = own_size + UNIT_SIZES.get(other.unit_type, 12.0) + room
		var separation_radius: float = maxf(FRIENDLY_SEPARATION_RADIUS, desired_spacing)
		# Reuse the throttled neighborhood scan for crowded waypoint handling.
		# The extra margin includes allies beside the upcoming route center.
		if navigating and other.player_owner == player_owner and dist <= separation_radius + NAVIGATION_CROWDED_WAYPOINT_RADIUS:
			_navigation_neighbors.append(other)
		if dist > separation_radius:
			continue
		if other.player_owner != player_owner:
			continue
		var opposite_movement: bool = false
		if navigating:
			var other_direction: Vector2 = Vector2.ZERO
			if other.current_state in [State.MOVING, State.GATHERING, State.BUILDING] and other.path_index < other.path.size():
				other_direction = other.path[other.path_index] - other.global_position
			elif other.current_state == State.MOVING:
				other_direction = other.move_target - other.global_position
			opposite_movement = movement_direction.dot(other_direction.normalized()) < -0.5
		if dist <= 0.001:
			# Exact shared endpoints otherwise have no direction and never recover.
			# A stable opposite direction for each pair breaks the tie without RNG.
			var tie_direction: Vector2 = Vector2.RIGHT
			if navigating:
				tie_direction = movement_direction.orthogonal()
			if current_state == State.ATTACKING and is_instance_valid(attack_target):
				var toward_target: Vector2 = attack_target.global_position - global_position
				if not toward_target.is_zero_approx():
					tie_direction = toward_target.orthogonal().normalized()
			# Opposing movers each keep the same passing side relative to their
			# route, producing opposite world-space offsets. Same-heading exact
			# overlaps use the stable pair ordering to split to opposite sides.
			offset = tie_direction if opposite_movement else (-tie_direction if get_instance_id() < other.get_instance_id() else tie_direction)
		var strength: float = (separation_radius - dist) / separation_radius
		var moving_bias: float = 1.0
		if other.current_state == State.MOVING:
			moving_bias = 1.2
		repel += offset.normalized() * strength * moving_bias
		if navigating and dist > 0.001 and movement_direction.dot(-offset.normalized()) > 0.5:
			# Collinear repulsion only slows opposing/overtaking units or a
			# mover meeting a settled ally. Add a passing side before coincidence.
			# The existing steering cap and movement solid-tile guard still own
			# speed/progress and reject any sideways step into a building.
			repel += movement_direction.orthogonal() * strength
	if repel.length() > 0.0:
		# Preserve the overlap-derived magnitude: normalizing here made even an
		# epsilon overlap a full-strength shove. Keep steering strictly below the
		# unit direction's magnitude so separation can bend, but never reverse,
		# forward progress along a valid route.
		_separation_vector = (repel * FRIENDLY_SEPARATION_WEIGHT).limit_length(
			FRIENDLY_SEPARATION_MAX_STEER
		)
	else:
		_separation_vector = Vector2.ZERO
	if PerfProbe.on: PerfProbe.add(&"unit.state.separation", _pp)


# --- Health ---

## True only while a boar bite is being applied, so listeners of the ordinary
## damage and death signals can tell an animal from a raid (no RAID card, no
## under-attack sting, no battle music).
var wildlife_hit: bool = false


func take_wildlife_damage(amount: float) -> void:
	wildlife_hit = true
	take_damage(amount)
	wildlife_hit = false


func take_damage(amount: float) -> void:
	## `amount` is final HP loss. Armor and upgrades are resolved once by Combat.
	if current_state == State.DEAD or current_state == State.GARRISONED:
		return
	var actual_damage: float = maxf(1.0, amount)
	var previous_hp: float = hp
	hp = maxf(0.0, hp - actual_damage)
	health_changed.emit(self, hp, max_hp)
	if hp < previous_hp:
		_hit_at = _simulation_elapsed_seconds
		_release_attack_march_for_combat()
		damage_received.emit(self, previous_hp - hp)
		present_hit()
	_flash_damage()
	AudioManager.play_world("attack_hit", self)
	queue_redraw()
	if hp <= 0.0:
		die()


func _flash_damage() -> void:
	if _sprite == null or GameManager.reduced_flashes:
		return
	# Bursts may land while the previous flash is still white. Always restore
	# the stable team tint and replace the old tween instead of capturing its
	# transient color, which permanently bleached enemies after focus fire.
	if _damage_flash_tween != null and _damage_flash_tween.is_valid():
		_damage_flash_tween.kill()
	_sprite.modulate = Color(1.16, 1.12, 1.04)
	_damage_flash_tween = create_tween()
	_damage_flash_tween.tween_property(_sprite, "modulate", _sprite_team_modulate, 0.15)


func heal(amount: float) -> void:
	if current_state == State.DEAD:
		return
	var was_wounded: bool = hp < max_hp
	hp = minf(max_hp, hp + amount)
	if NetworkSession.server_mode and hp >= max_hp * UnitBattleSense.HEALED_SHARE:
		is_resting = false
	# The computer's soldiers: a person's run ended where they arrived.
	if _told_to_run and was_wounded and current_state != State.MOVING and hp >= max_hp * UnitBattleSense.HEALED_SHARE:
		_told_to_run = false
	if was_wounded and hp >= max_hp:
		_health_feedback_remaining = maxf(_health_feedback_remaining, 0.5)
	health_changed.emit(self, hp, max_hp)
	queue_redraw()


func die() -> void:
	_cancel_attack_windup()
	set_state(State.DEAD)
	unit_died.emit(self)
	# Death puff particles
	if get_tree() and get_tree().current_scene and AudioManager.is_source_visible(self):
		VFX.death_puff(get_tree(), global_position)
	AudioManager.play_world("unit_death", self)
	# The fall and the lingering body are drawn by BattleFX from a copy of this
	# artwork; this node keeps its existing 0.3 s lifetime.
	BattleFX.unit_death(self)
	# Brief delay before removal for death animation opportunity
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.3)
	tween.tween_callback(queue_free)


# --- Selection ---

func select() -> void:
	is_selected = true
	unit_selected.emit(self)
	AudioManager.play_sfx("select_unit")


func deselect() -> void:
	is_selected = false
	unit_deselected.emit(self)


# --- Team Color ---

func set_team_color(color: Color) -> void:
	team_color = color
	queue_redraw()


func get_player_id() -> int:
	return player_owner


func get_unit_type() -> String:
	return UnitData.get_unit_name(unit_type, player_owner)


# =========================================================================
#  GARRISON (Round 2 D1 — logic lives in scripts/buildings/garrison.gd)
# =========================================================================
## The shelter this unit is walking to, or is inside while GARRISONED.
var _garrison_target: BuildingBase = null
