extends Node2D
## Main map controller. Generates the map, builds the tilemap, sets up
## pathfinding, fog of war, camera, and selection manager.

## Emitted when map generation is complete.
signal map_ready(map_gen: MapGenerator)
## HUD controls can track current zoom and enable only available directions.
signal zoom_changed(current: float, minimum: float, maximum: float)

## The map generator instance with the generated grid.
var map_generator: MapGenerator
## Pathfinding helper.
var pathfinding: Pathfinding

## Child node references (assigned in _ready).
@onready var terrain_layer: TileMapLayer = $TerrainLayer
@onready var fog_of_war: FogManager = $FogOfWar
@onready var selection_mgr: SelectionManager = $SelectionManager
@onready var camera: Camera2D = $Camera2D

## Seed for deterministic map generation (-1 = random).
@export var map_seed: int = -1
@export var map_archetype: int = MapData.MapArchetype.OPEN_PLAINS

## Mobile-first camera tuning.
@export var mobile_default_zoom: float = 1.25
@export var mobile_zoom_min: float = 0.42
@export var mobile_zoom_max: float = 2.2
## On a screen as high as an opened Duo's.
@export var tablet_default_zoom: float = 0.7
@export var desktop_default_zoom: float = 1.35
@export var mobile_disable_camera_smoothing: bool = true

## Camera drag/zoom state.
var _camera_drag_active := false
var _camera_drag_start := Vector2.ZERO
var _camera_origin := Vector2.ZERO
var _touch_points: Dictionary = {}  # index -> position
var _touch_start_points: Dictionary = {}  # index -> initial press position
var _touch_pan_active: Dictionary = {}  # index -> bool
var _touch_input_detected: bool = false

## Camera zoom limits.
const DESKTOP_ZOOM_MIN := 0.4
const DESKTOP_ZOOM_MAX := 2.5
const ZOOM_STEP_FACTOR := 1.12
const ZOOM_TRANSITION_SECONDS := 0.18
const CAMERA_FRAME_ZOOM_STEPS := 32
const NO_ZOOM_ANCHOR := Vector2(-1.0, -1.0)
## The camera focus may sit this many tiles past the outermost tile centres:
## enough to frame a unit on the very rim clear of the HUD cards, never so
## far that the view centres on open sea.
const CAMERA_EDGE_MARGIN_TILES := 3.0
## Game seconds of interpolation delay change per game second (see _process).
const INTERPOLATION_DELAY_SLEW := 0.35
const CAMERA_PAN_SPEED := 400.0
## How fast the view springs back after a pull: nearly there in 0.12 seconds.
const PAN_BACK_SPEED := 26.0
const EDGE_SCROLL_MARGIN := 8.0  # Pixels from screen edge to trigger scroll
const TOUCH_PAN_DEADZONE := 12.0  # Fallback; SelectionManager owns the shared boundary.
const MOBILE_SHORT_SIDE_REFERENCE := 430.0
const MOBILE_SHORT_SIDE_MIN_SCALE := 0.90
const MOBILE_SHORT_SIDE_MAX_SCALE := 1.08
const MOBILE_SHORT_SIDE_PROFILE_MAX := 460.0  # Landscape phone short side cap.
const MOBILE_SHORT_SIDE_MIN := 360.0
const MOBILE_SHORT_SIDE_MAX := 520.0
## An opened Duo and tablets keep a zoom of their own, apart from phones.
const TABLET_SHORT_SIDE := 480.0

var _camera_zoom_min: float = DESKTOP_ZOOM_MIN
var _camera_zoom_max: float = DESKTOP_ZOOM_MAX
var _camera_world_bounds: Rect2 = Rect2()
var _mobile_profile_active: bool = false
var _user_zoom_override: bool = false
var _camera_interaction_revision: int = 0
## Only discrete wheel/button steps ease. Pinch/magnify follow the fingers
## directly; a new pan, focus, modal or resize retires any pending step.
var _zoom_transition_active: bool = false
var _zoom_transition_start: float = 1.0
var _zoom_transition_target: float = 1.0
var _zoom_transition_elapsed: float = 0.0
var _zoom_transition_anchor: Vector2 = Vector2.ZERO
var _zoom_transition_world: Vector2 = Vector2.ZERO
## The view when the first finger landed, and where the spring last put it
## (INF while it rests). Anything else that moves the view ends the spring.
var _pan_found: Vector2 = Vector2.INF
var _pan_back: Vector2 = Vector2.INF
## The zoom when the second finger came down.
var _pinch_from: float = 0.0
## The men the view goes along with, where it last was with them, and for how
## long none of them has walked or fought.
const FOLLOW_SPEED: float = 3.0
const FOLLOW_TILES: float = 12.0
const FOLLOW_REST_SECONDS: float = 2.0
## A fight this far from the middle, as a share of the height, is left alone.
const FIGHT_SHARE: float = 0.2
var _followed: Array = []
var _follow_at: Vector2 = Vector2.INF
## They stand this far from the middle of the screen, where no button lies.
var _follow_aside := Vector2.ZERO
var _follow_touches: int = 0
var _follow_rest: float = 0.0
## Recording state never participates in camera/contact ownership.
var _playtest_camera_contacts: Dictionary = {}
var _playtest_last_zoom_sample_ms: int = -200
var _playtest_last_unknown_drag_ms: int = -200
var _playtest_continuous_pan: Dictionary = {}
const PLAYTEST_CAMERA_SAMPLE_MS: int = 200


## Preloaded scenes.
var _sacred_site_scene: PackedScene = preload("res://scenes/map/sacred_site.tscn")
var _resource_node_scene: PackedScene = preload("res://scenes/map/resource_node.tscn")

## Maps tile position (Vector2i) to the ResourceNode at that tile.
var resource_nodes: Dictionary = {}
## Player-built harvestables (currently farms), registered by match orchestration.
## Keeping these separate preserves tile-addressed natural-resource lookup.
var _additional_resource_nodes: Array[Node2D] = []
## Depleted terrain changes are simulation-live immediately, but their rendered
## tile and minimap terrain wait for current human vision so explored fog
## preserves honest memory. Values are the last-seen TileType.
var _pending_depleted_terrain_tiles: Dictionary = {}

const FOG_MEMORY := preload("res://scripts/map/fog_memory.gd")
var fog_memory: Node2D = null

## Painted ground, batched props, the soft fog veil and ambient life. Purely
## presentational, derived from the finished map; absent on a dedicated server.
const WORLD_DRESSING := preload("res://scripts/map/world_dressing.gd")
var world_dressing: Node2D = null

## Reference to the spawned sacred site instance.
var sacred_site: Node2D = null
## Flank shrines: capture rings that pay gold while held and never win a match.
var shrines: Array[Node2D] = []
const SHRINE_GOLD_PER_SECOND: float = 1.0
const SHRINE_CAPTURE_RADIUS: int = 2
## One soldier takes a free shrine in this time, three in half of it.
const SHRINE_CAPTURE_SECONDS: float = 15.0

const NAVIGATION_ENDPOINT_MARGIN_WORLD := 8.0
const NAVIGATION_MAX_GOAL_RADIUS_TILES := 6
const NAVIGATION_MAX_GOAL_CANDIDATES := 32
const NAVIGATION_MAX_PATH_CHECKS := 32


func _ready() -> void:
	# Node-owned connection disconnects with this map; the index is RefCounted.
	get_tree().tree_changed.connect(_on_unit_tree_changed)
	# Share depth sorting across all world entities so a person can walk
	# behind a building or tree rather than floating over its roof.
	y_sort_enabled = true
	terrain_layer.z_index = -10
	terrain_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for container_name: String in ["ResourcesContainer", "SacredSiteContainer", "UnitsContainer", "BuildingsContainer"]:
		var container: Node2D = get_node_or_null(NodePath(container_name)) as Node2D
		if container != null:
			container.y_sort_enabled = true
	# Generate map.
	var resolved_seed: int = map_seed
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm and gm.get("selected_map_seed") != null:
		resolved_seed = int(gm.get("selected_map_seed"))
	if gm and gm.get("selected_map_archetype") != null:
		map_archetype = MapData.normalize_archetype(int(gm.get("selected_map_archetype")))
	if NetworkSession.is_network_match():
		resolved_seed = NetworkSession.match_seed
		map_archetype = NetworkSession.match_map_archetype
	elif resolved_seed < 0:
		resolved_seed = int(randi() % 2147483646) + 1
	map_generator = MapGenerator.new(resolved_seed, map_archetype)
	# Keep the actual randomized seed for replay and the automatic solo rival.
	# The saved Random preference remains -1 for the next new match.
	map_seed = map_generator._rng.seed
	if gm != null and not NetworkSession.is_network_match() and gm.get_meta("auto_solo_opponent", false) == true:
		gm.remove_meta("auto_solo_opponent")
		gm.set("selected_opponent_civilization", CivilizationData.choose_solo_opponent(int(gm.get("selected_civilization")), map_seed))
	map_generator.generate()

	# Create and assign procedural tilesets.
	terrain_layer.tile_set = TilesetBuilder.build_terrain_tileset()
	$FogLayer.tile_set = TilesetBuilder.build_fog_tileset()

	# Build visual tilemap.
	_build_terrain()

	# Set up pathfinding.
	pathfinding = Pathfinding.new(map_generator)

	# Configure fog of war. FogLayer no longer holds per-tile fog cells: it
	# hosts the FogVeil quad, so hiding or showing it still toggles all fog.
	fog_of_war.owning_player = 0

	# Configure selection manager.
	selection_mgr.game_map = self

	# Spawn sacred site at map center.
	_spawn_sacred_site()

	# Spawn harvestable resource nodes on resource tiles.
	_spawn_resource_nodes()
	_spawn_shrines()

	# Set up camera bounds.
	_configure_camera()
	get_viewport().size_changed.connect(_on_camera_viewport_size_changed)
	if not NetworkSession.server_mode:
		world_dressing = WORLD_DRESSING.new()
		world_dressing.name = "WorldDressing"
		add_child(world_dressing)
		world_dressing.setup(self)
	var unit_echoes: Node = preload("res://scripts/ui/unit_occlusion_overlay.gd").new()
	unit_echoes.name = "UnitOcclusionOverlay"
	add_child(unit_echoes)
	add_child(BattleFX.new()) # Pooled combat presentation + BattleFX.shake().

	# Notify others (deferred so parent nodes have connected signals in _ready).
	call_deferred("_emit_map_ready")


func _emit_map_ready() -> void:
	map_ready.emit(map_generator)


## Build the terrain TileMapLayer from the generated grid.
func _build_terrain() -> void:
	if terrain_layer == null:
		return

	for y in range(MapData.MAP_HEIGHT):
		for x in range(MapData.MAP_WIDTH):
			var tile_type: MapData.TileType = map_generator.grid[y][x] as MapData.TileType
			var atlas_coords := _tile_type_to_atlas(tile_type, Vector2i(x, y))
			terrain_layer.set_cell(Vector2i(x, y), 0, atlas_coords)


## Shoreline choice is presentation-only and is made once during map build.
## Resource depletion stays land, so it never changes a neighboring water mask.
func _tile_type_to_atlas(tile_type: MapData.TileType, tile_position: Vector2i = Vector2i(-1, -1)) -> Vector2i:
	var shore_mask: int = 0
	if tile_type == MapData.TileType.WATER and map_generator != null and tile_position != Vector2i(-1, -1):
		var directions: Array[Vector2i] = [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN]
		for edge: int in directions.size():
			var neighbor: Vector2i = tile_position + directions[edge]
			if neighbor.x >= 0 and neighbor.y >= 0 and neighbor.x < MapData.MAP_WIDTH and neighbor.y < MapData.MAP_HEIGHT:
				if map_generator.grid[neighbor.y][neighbor.x] != MapData.TileType.WATER:
					shore_mask |= 1 << edge
	return TilesetBuilder.get_terrain_atlas_coords(tile_type, shore_mask)


## Keep the map rectangle as legal camera focus positions. Physical Camera2D
## limits also include half the current view so edge units can be centered.
func _configure_camera() -> void:
	if camera == null:
		return
	# Isometric map pixel bounds (approximate).
	var map_pixel_width: float = float(MapData.MAP_WIDTH + MapData.MAP_HEIGHT) * float(MapData.TILE_WIDTH) * 0.5
	var map_pixel_height: float = float(MapData.MAP_WIDTH + MapData.MAP_HEIGHT) * float(MapData.TILE_HEIGHT) * 0.5
	var left_bound: float = -map_pixel_width * 0.5
	var right_bound: float = map_pixel_width * 0.5
	var top_bound: float = 0.0
	var bottom_bound: float = map_pixel_height
	_camera_world_bounds = Rect2(
		Vector2(left_bound, top_bound),
		Vector2(right_bound - left_bound, bottom_bound - top_bound)
	)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_apply_camera_profile(viewport_size, false)

	# Start camera at center.
	camera.position = Vector2(0.0, map_pixel_height * 0.5)
	_clamp_camera()


func _notification(what: int) -> void:
	if is_node_ready() and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED):
		cancel_camera_touch_gesture()


func _on_camera_viewport_size_changed() -> void:
	# A finger that was down while the phone folded or turned may never lift.
	cancel_camera_touch_gesture()
	if camera == null:
		return
	var previous_focus: Vector2 = camera.position
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_apply_camera_profile(viewport_size, true)
	# Resize and interface scaling change the logical view without a zoom
	# gesture. Preserve the existing focus instead of anchoring to old canvas
	# coordinates while the viewport is resizing.
	camera.position = previous_focus
	_clamp_camera()
	camera.reset_smoothing()
	camera.force_update_scroll()


func _is_mobile_camera_profile(viewport_size: Vector2) -> bool:
	if DisplayServer.is_touchscreen_available() or OS.has_feature("mobile"):
		return true
	var short_side: float = minf(viewport_size.x, viewport_size.y)
	return short_side <= MOBILE_SHORT_SIDE_PROFILE_MAX


func _get_mobile_short_side_scale(viewport_size: Vector2) -> float:
	var short_side: float = maxf(1.0, minf(viewport_size.x, viewport_size.y))
	var normalized: float = clampf(inverse_lerp(MOBILE_SHORT_SIDE_MIN, MOBILE_SHORT_SIDE_MAX, short_side), 0.0, 1.0)
	var ratio: float = lerpf(MOBILE_SHORT_SIDE_MIN_SCALE, MOBILE_SHORT_SIDE_MAX_SCALE, normalized)
	ratio = minf(ratio, short_side / MOBILE_SHORT_SIDE_REFERENCE * 1.03)
	return clampf(ratio, MOBILE_SHORT_SIDE_MIN_SCALE, MOBILE_SHORT_SIDE_MAX_SCALE)


func _apply_camera_profile(viewport_size: Vector2, preserve_existing_zoom: bool) -> void:
	_zoom_transition_active = false
	_mobile_profile_active = _is_mobile_camera_profile(viewport_size)
	if _mobile_profile_active:
		_camera_zoom_min = maxf(0.1, mobile_zoom_min)
		_camera_zoom_max = maxf(_camera_zoom_min + 0.01, mobile_zoom_max)
		if mobile_disable_camera_smoothing:
			camera.position_smoothing_enabled = false
	else:
		_camera_zoom_min = DESKTOP_ZOOM_MIN
		_camera_zoom_max = DESKTOP_ZOOM_MAX
		camera.position_smoothing_enabled = true
	# A resize must retain the opening's fitted view as well as deliberate zoom.
	# Explicit profile application still chooses the configured default; neither
	# path changes whether the player has chosen their own zoom.
	var desired_zoom: float = camera.zoom.x if preserve_existing_zoom else (_liked_zoom() if _liked_zoom() > 0.0 else _get_default_zoom())
	_set_zoom_anchored(desired_zoom, NO_ZOOM_ANCHOR, NO_ZOOM_ANCHOR, false)


func _get_camera_half_view_world() -> Vector2:
	if camera == null:
		return Vector2.ZERO
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var zoom: float = maxf(0.001, camera.zoom.x)
	return Vector2(viewport_size.x * 0.5 / zoom, viewport_size.y * 0.5 / zoom)


var _frame_game_seconds: float = 0.0
## Buildings have their flags; they are built before the kingdoms are known.
var _side_marks: bool = true


func _process(delta: float) -> void:
	# F3: units think on a fixed game-time step (UnitBase._sim_frame). Faster
	# game speeds widen the step instead of thinking more often per frame;
	# 0.5x narrows it so thinks stay ~20 per real second.
	if PerfProbe.on: PerfProbe.count(&"map.frames")
	UnitBase.sim_step = UnitBase.sim_base_step * clampf(Engine.time_scale, 0.5, 2.0)
	if camera != null and UnitBase.presentation_enabled:
		UnitBase.view_rect = (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(96.0)
		UnitBase.set_marker_view(1.0 / maxf(0.5, camera.zoom.x), GameManager.clearer_player_markers)
		if UnitBase.shows_side_marks() != _side_marks:
			_side_marks = not _side_marks
			for building: Node2D in get_tree().get_nodes_in_group("buildings"):
				if building is BuildingBase:
					(building as BuildingBase).refresh_pennant()
		UnitBase.crowd_on_screen = UnitBase._seen_counting
		UnitBase._seen_counting = 0
	# Drawn units trail the simulation by one step plus a (smoothed) frame.
	if delta > 0.0:
		_frame_game_seconds = lerpf(_frame_game_seconds, minf(delta, 0.25), 0.05) if _frame_game_seconds > 0.0 else delta
	# A game-speed change resizes the step at once. Moving the delay at once
	# made every walking figure hop back (or ahead) by a step's travel in one
	# frame; easing it lets the drawn clock run slightly slow or fast instead.
	var delay_target: float = maxf(UnitBase.sim_step * 1.5, UnitBase.sim_step + _frame_game_seconds * 1.15)
	if UnitBase.interpolation_delay <= 0.0 or delta <= 0.0:
		UnitBase.interpolation_delay = delay_target
	else:
		UnitBase.interpolation_delay = move_toward(UnitBase.interpolation_delay, delay_target, delta * INTERPOLATION_DELAY_SLEW)
	_update_camera_pan(delta)
	_update_camera_zoom(delta / maxf(0.001, Engine.time_scale))
	_update_pan_back(delta / maxf(0.001, Engine.time_scale))
	_update_follow(delta / maxf(0.001, Engine.time_scale))


func _update_camera_pan(delta: float) -> void:
	if camera == null:
		return
	var pan := Vector2.ZERO
	var camera_before: Vector2 = camera.position
	if Input.is_action_pressed("camera_up"):
		pan.y -= 1.0
	if Input.is_action_pressed("camera_down"):
		pan.y += 1.0
	if Input.is_action_pressed("camera_left"):
		pan.x -= 1.0
	if Input.is_action_pressed("camera_right"):
		pan.x += 1.0
	if pan != Vector2.ZERO:
		note_camera_interaction()
	var pan_source: String = "keyboard" if pan != Vector2.ZERO else "edge"

	# Edge scrolling should only run on pointer-based desktop controls.
	if not DisplayServer.is_touchscreen_available() and not _touch_input_detected:
		var viewport_size: Vector2 = get_viewport().get_visible_rect().size
		var mouse_pos: Vector2 = get_viewport().get_mouse_position()
		if mouse_pos.x < EDGE_SCROLL_MARGIN:
			pan.x -= 1.0
		elif mouse_pos.x > viewport_size.x - EDGE_SCROLL_MARGIN:
			pan.x += 1.0
		if mouse_pos.y < EDGE_SCROLL_MARGIN:
			pan.y -= 1.0
		elif mouse_pos.y > viewport_size.y - EDGE_SCROLL_MARGIN:
			pan.y += 1.0

	if pan != Vector2.ZERO:
		_zoom_transition_active = false
		var camera_speed_scale: float = 1.0
		var game_manager: Node = get_node_or_null("/root/GameManager")
		if game_manager != null:
			camera_speed_scale = clampf(float(game_manager.get("camera_speed_scale")), 0.75, 1.25)
		camera.position += pan.normalized() * CAMERA_PAN_SPEED * camera_speed_scale * delta / camera.zoom.x
		_clamp_camera()
	_playtest_record_continuous_pan(pan, pan_source, camera_before)


## The finger that moved the view gave an order after all.
func take_back_pan() -> void:
	if camera != null and _pan_found.is_finite():
		_pan_back = camera.position


func _update_pan_back(delta: float) -> void:
	if not _pan_back.is_finite():
		return
	if camera.position != _pan_back:
		_pan_back = Vector2.INF
		return
	var arrived: bool = GameManager.reduced_motion or _pan_back.distance_to(_pan_found) < 1.0
	camera.position = _pan_found if arrived else _pan_back.lerp(_pan_found, 1.0 - exp(-delta * PAN_BACK_SPEED))
	_pan_back = Vector2.INF if arrived else camera.position


## The view goes along with these men on the march, rests while they fight near
## the middle and comes after a fight that leaves it,
## until they have arrived, a finger touches the map or something else moves it.
func follow(units: Array[UnitBase], aside: Vector2 = Vector2.ZERO) -> void:
	_follow_aside = aside
	_followed = [] if GameManager.reduced_motion else units
	_follow_at = camera.position
	_follow_touches = _camera_interaction_revision
	_follow_rest = 0.0


## The view goes along with the others only.
func stop_following(units: Array) -> void:
	_followed = _followed.filter(func(unit: Variant) -> bool: return unit not in units)


func _update_follow(delta: float) -> void:
	if _followed.is_empty():
		return
	_follow_rest += delta
	if camera.position != _follow_at or _camera_interaction_revision != _follow_touches or _follow_rest > FOLLOW_REST_SECONDS:
		_followed = []
		return
	var here: Vector2 = world_to_tile_float(_follow_at + _follow_aside)
	_followed = _followed.filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and unit.is_inside_tree() and world_to_tile_float(unit.global_position).distance_to(here) <= FOLLOW_TILES)
	var marching: Array = _followed.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING)
	var fighting: Array = _followed.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING)
	var ahead: Array = marching if fighting.is_empty() else fighting
	if not ahead.is_empty():
		_follow_rest = 0.0
		var middle: Vector2 = ahead.reduce(func(sum: Vector2, unit: UnitBase) -> Vector2: return sum + unit.get_visual_position(), Vector2.ZERO) / ahead.size()
		if not fighting.is_empty() and middle.distance_to(_follow_at + _follow_aside) * camera.zoom.x < get_viewport().get_visible_rect().size.y * FIGHT_SHARE:
			return
		camera.position = get_clamped_camera_focus(camera.position.lerp(middle - _follow_aside, 1.0 - exp(-delta * FOLLOW_SPEED)))
		_follow_at = camera.position


func _clamp_camera() -> void:
	if camera == null:
		return
	_refresh_camera_limits()
	camera.position = get_clamped_camera_focus(camera.position)


func _refresh_camera_limits() -> void:
	if camera == null or not _camera_world_bounds.has_area():
		return
	var half_view: Vector2 = _get_camera_half_view_world()
	var bounds_pos: Vector2 = _camera_world_bounds.position - half_view
	var bounds_end: Vector2 = _camera_world_bounds.end + half_view
	camera.limit_left = int(floor(bounds_pos.x))
	camera.limit_top = int(floor(bounds_pos.y))
	camera.limit_right = int(ceil(bounds_end.x))
	camera.limit_bottom = int(ceil(bounds_end.y))


func get_clamped_camera_focus(focus: Vector2) -> Vector2:
	if not _camera_world_bounds.has_area():
		return focus
	var bounds_pos: Vector2 = _camera_world_bounds.position
	var bounds_end: Vector2 = _camera_world_bounds.position + _camera_world_bounds.size
	focus.x = clampf(focus.x, bounds_pos.x, bounds_end.x)
	focus.y = clampf(focus.y, bounds_pos.y, bounds_end.y)
	# The field is a diamond inside that rectangle. Keep the focus over the
	# field (or its bank) so the rim and sea show at the edge of the view but
	# the camera never centres on empty water off a corner.
	var tile: Vector2 = world_to_tile_float(focus)
	var low: float = -CAMERA_EDGE_MARGIN_TILES
	var high_x: float = float(MapData.MAP_WIDTH - 1) + CAMERA_EDGE_MARGIN_TILES
	var high_y: float = float(MapData.MAP_HEIGHT - 1) + CAMERA_EDGE_MARGIN_TILES
	if tile.x < low or tile.y < low or tile.x > high_x or tile.y > high_y:
		focus = tile_to_world_float(Vector2(clampf(tile.x, low, high_x), clampf(tile.y, low, high_y)))
	return focus


## Fractional tile coordinates of a world point (tile centres are integers).
func world_to_tile_float(world_pos: Vector2) -> Vector2:
	var rel: Vector2 = world_pos - tile_to_world(Vector2i.ZERO)
	var half_w: float = float(MapData.TILE_WIDTH) * 0.5
	var half_h: float = float(MapData.TILE_HEIGHT) * 0.5
	return Vector2((rel.x / half_w + rel.y / half_h) * 0.5, (rel.y / half_h - rel.x / half_w) * 0.5)


func tile_to_world_float(tile: Vector2) -> Vector2:
	var half_w: float = float(MapData.TILE_WIDTH) * 0.5
	var half_h: float = float(MapData.TILE_HEIGHT) * 0.5
	return tile_to_world(Vector2i.ZERO) + Vector2((tile.x - tile.y) * half_w, (tile.x + tile.y) * half_h)


## The nearest tile inside the field. Orders aimed past the edge (the sea, the
## dark beyond it) go to the rim instead of being dropped.
func clamp_tile_to_map(tile: Vector2i) -> Vector2i:
	return Vector2i(clampi(tile.x, 0, MapData.MAP_WIDTH - 1), clampi(tile.y, 0, MapData.MAP_HEIGHT - 1))


func _input(event: InputEvent) -> void:
	# A finger may end over a HUD button, which consumes its release before
	# unhandled input. Clean up without consuming the event or leaving a stale
	# second finger that would turn later drags into unexpected pinch gestures.
	if event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
		var touch := event as InputEventScreenTouch
		_playtest_finish_camera_contact(touch.index, touch.position, "os_canceled" if touch.canceled else "released")
		_release_camera_touch(touch.index)


func _release_camera_touch(index: int) -> void:
	if not _touch_points.has(index):
		return
	if _touch_points.size() == 2:
		_playtest_camera_record("camera_pinch_end", {"released_finger_id": index, "zoom": camera.zoom.x})
		# Two thumbs that tap at the same time have chosen nothing.
		if absf(camera.zoom.x - _pinch_from) > 0.01:
			_like_zoom()
	_touch_points.erase(index)
	_touch_start_points.erase(index)
	_touch_pan_active.erase(index)
	if _touch_points.size() < 2:
		_camera_drag_active = false
	if _touch_points.size() == 1:
		var remaining_index: int = int(_touch_points.keys()[0])
		_touch_start_points[remaining_index] = _touch_points[remaining_index]
		_touch_pan_active[remaining_index] = false


## A modal menu, a call or a folding phone may swallow the release of a finger.
## Forget the old gesture so resuming cannot adopt those fingers or jump view.
func cancel_camera_touch_gesture() -> void:
	_zoom_transition_active = false
	if not _touch_points.is_empty() or _camera_drag_active:
		_playtest_camera_record("camera_gesture_cancel", {
			"reason": "modal_or_context_change",
			"world_contact_count": _touch_points.size(),
			"mouse_drag_active": _camera_drag_active,
		})
	for index: int in _playtest_camera_contacts.keys():
		var contact: Dictionary = _playtest_camera_contacts[index]
		var last: Array = contact.get("screen_last", [0.0, 0.0])
		_playtest_finish_camera_contact(index, Vector2(float(last[0]), float(last[1])), "modal_or_context_change")
	_touch_points.clear()
	_touch_start_points.clear()
	_touch_pan_active.clear()
	_camera_drag_active = false


## Handle camera pan and anchored pinch/wheel zoom.
func _unhandled_input(event: InputEvent) -> void:
	# A world hold that turned into a gesture (box, rally line, attack-move pull)
	# owns its finger's movement; the release still reaches the camera below.
	if selection_mgr != null and selection_mgr.is_hold_gesture_active() and event is InputEventScreenDrag:
		return
	# --- Multi-touch pinch zoom (mobile) ---
	if event is InputEventScreenTouch:
		_touch_input_detected = true
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_playtest_start_camera_contact(touch.index, touch.position)
			note_camera_interaction()
			_touch_points[touch.index] = touch.position
			_touch_start_points[touch.index] = touch.position
			_touch_pan_active[touch.index] = false
			if _touch_points.size() == 1:
				_pan_found = camera.position
				_pan_back = Vector2.INF
			if _touch_points.size() == 2:
				_pinch_from = camera.zoom.x
				_playtest_camera_record("camera_pinch_begin", {"finger_ids": _touch_points.keys(), "zoom": camera.zoom.x})
				for index: int in _playtest_camera_contacts:
					(_playtest_camera_contacts[index] as Dictionary)["mode"] = "pinch"
		else:
			_playtest_finish_camera_contact(touch.index, touch.position, "os_canceled" if touch.canceled else "released")
			_release_camera_touch(touch.index)

	elif event is InputEventScreenDrag:
		_touch_input_detected = true
		var drag := event as InputEventScreenDrag
		if not _touch_points.has(drag.index):
			# A finger that started on GUI belongs to GUI until it lifts.
			_playtest_unknown_camera_drag(drag.index, "gui_or_unknown_contact")
			return
		_playtest_update_camera_contact(drag.index, drag.position)
		var old_pos: Vector2 = _touch_points.get(drag.index, drag.position)
		_touch_points[drag.index] = drag.position

		if _touch_points.size() >= 2:
			# Pinch zoom.
			var keys: Array = _touch_points.keys()
			# Keep the first two world fingers in control if a third contact is
			# added. An extra finger must neither freeze nor shift their gesture.
			if drag.index != int(keys[0]) and drag.index != int(keys[1]):
				_playtest_unknown_camera_drag(drag.index, "extra_pinch_contact")
				return
			var p0_new: Vector2 = _touch_points[keys[0]]
			var p1_new: Vector2 = _touch_points[keys[1]]
			var new_dist := p0_new.distance_to(p1_new)

			# Compute old distance using previous position for the moved finger.
			var p0_old: Vector2 = p0_new if drag.index != keys[0] else old_pos
			var p1_old: Vector2 = p1_new if drag.index != keys[1] else old_pos
			var old_dist := p0_old.distance_to(p1_old)

			if old_dist > 10.0 and new_dist > 10.0:
				var zoom_factor := pow(new_dist / old_dist, _zoom_sensitivity())
				var old_midpoint: Vector2 = (p0_old + p1_old) * 0.5
				var new_midpoint: Vector2 = (p0_new + p1_new) * 0.5
				_set_zoom_anchored(camera.zoom.x * zoom_factor, old_midpoint, new_midpoint, true)
		elif _touch_points.size() == 1:
			# Single-finger pan starts only after crossing a drag deadzone.
			var start_pos: Vector2 = _touch_start_points.get(drag.index, drag.position)
			var moved_distance: float = start_pos.distance_to(drag.position)
			var pan_active: bool = _touch_pan_active.get(drag.index, false)
			var pan_threshold: float = selection_mgr.get_touch_pan_threshold() if selection_mgr != null else TOUCH_PAN_DEADZONE
			if not pan_active and moved_distance >= pan_threshold:
				_playtest_camera_record("camera_pan_begin", {
					"finger_id": drag.index,
					"screen_start": [start_pos.x, start_pos.y],
					"screen": [drag.position.x, drag.position.y],
					"distance_px": moved_distance,
					"deadzone_px": selection_mgr.get_touch_pan_threshold() if selection_mgr != null else TOUCH_PAN_DEADZONE,
					"zoom": camera.zoom.x,
				})
				if _playtest_camera_contacts.has(drag.index):
					(_playtest_camera_contacts[drag.index] as Dictionary)["mode"] = "pan"
				pan_active = true
				_touch_pan_active[drag.index] = true
			if pan_active:
				var before: Vector2 = camera.position
				camera.position -= drag.relative * _pan_sensitivity() / camera.zoom
				_clamp_camera()
				_playtest_camera_motion_sample(drag.index, "camera_pan_sample", {
					"screen": [drag.position.x, drag.position.y],
					"relative_px": [drag.relative.x, drag.relative.y],
					"camera_delta": [camera.position.x - before.x, camera.position.y - before.y],
					"clamped": not camera.position.is_equal_approx(before - drag.relative * _pan_sensitivity() / camera.zoom),
				})

	elif event is InputEventMagnifyGesture:
		var magnify := event as InputEventMagnifyGesture
		_apply_zoom(magnify.factor, true, magnify.position)
		_like_zoom()
		get_viewport().set_input_as_handled()

	# --- Mouse wheel zoom (desktop) ---
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_queue_zoom_step(1.0, mb.position, mb.factor)
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_queue_zoom_step(-1.0, mb.position, mb.factor)
			get_viewport().set_input_as_handled()
		# Middle-mouse drag for pan.
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_playtest_camera_record("camera_mouse_pan_begin" if mb.pressed else "camera_mouse_pan_end", {
				"screen": [mb.position.x, mb.position.y],
				"camera": [camera.position.x, camera.position.y],
				"zoom": camera.zoom.x,
			})
			if mb.pressed:
				note_camera_interaction()
			_camera_drag_active = mb.pressed
			_camera_drag_start = mb.position
			_camera_origin = camera.position

	elif event is InputEventMouseMotion and _camera_drag_active:
		note_camera_interaction()
		var motion := event as InputEventMouseMotion
		camera.position -= motion.relative * _pan_sensitivity() / camera.zoom
		_clamp_camera()


func _pan_sensitivity() -> float:
	return clampf(float(GameManager.camera_speed_scale), 0.75, 1.25)


func _zoom_sensitivity() -> float:
	var preference: Variant = GameManager.get("zoom_sensitivity_scale")
	return clampf(float(preference), 0.75, 1.25) if preference != null else 1.0


func _apply_zoom(factor: float, from_user: bool = false, anchor_screen: Vector2 = NO_ZOOM_ANCHOR) -> void:
	if camera == null or factor <= 0.0 or not is_finite(factor):
		return
	_set_zoom_anchored(camera.zoom.x * pow(factor, _zoom_sensitivity() if from_user else 1.0), anchor_screen, anchor_screen, from_user)


func _queue_zoom_step(direction: float, anchor_screen: Vector2, factor: float = 1.0) -> void:
	if camera == null or not is_finite(factor):
		return
	# Some wheel drivers omit factor (zero); fractional trackpad values must
	# retain their smaller steps instead of becoming full mouse-wheel notches.
	# Browser pixel-wheel deltas can report several notches in one event. Cap
	# that event at one step while preserving precision scrolling below it.
	var amount: float = minf(absf(factor), 1.0) if factor != 0.0 else 1.0
	var base_zoom: float = _zoom_transition_target if _zoom_transition_active else camera.zoom.x
	var target: float = clampf(base_zoom * pow(ZOOM_STEP_FACTOR, direction * amount * _zoom_sensitivity()), _camera_zoom_min, _camera_zoom_max)
	if bool(GameManager.reduced_motion):
		_set_zoom_anchored(target, anchor_screen, anchor_screen, true)
		return
	var center: Vector2 = get_viewport().get_visible_rect().size * 0.5
	var anchor: Vector2 = center if anchor_screen == NO_ZOOM_ANCHOR else anchor_screen
	var rendered_view: Transform2D = get_viewport().get_canvas_transform().affine_inverse()
	note_camera_interaction()
	_user_zoom_override = true
	_zoom_transition_start = camera.zoom.x
	_zoom_transition_target = target
	_zoom_transition_elapsed = 0.0
	_zoom_transition_anchor = anchor
	_zoom_transition_world = rendered_view * anchor
	_zoom_transition_active = not is_equal_approx(target, camera.zoom.x)
	# Retire any pending desktop pan smoothing without moving the rendered
	# view. Otherwise it could shift the terrain before the first eased frame.
	camera.position = rendered_view * center
	_clamp_camera()
	camera.reset_smoothing()
	camera.force_update_scroll()
	_playtest_camera_record("camera_zoom_step", {
		"previous_zoom": camera.zoom.x,
		"target_zoom": target,
		"wheel_factor": amount,
		"anchor": [anchor.x, anchor.y],
		"duration_seconds": ZOOM_TRANSITION_SECONDS,
	})


func _update_camera_zoom(delta: float) -> void:
	if not _zoom_transition_active or camera == null:
		return
	_zoom_transition_elapsed += maxf(0.0, delta)
	var progress: float = minf(1.0, _zoom_transition_elapsed / ZOOM_TRANSITION_SECONDS)
	if bool(GameManager.reduced_motion):
		progress = 1.0
	var eased: float = 1.0 - pow(1.0 - progress, 3.0)
	var next_zoom: float = exp(lerpf(log(_zoom_transition_start), log(_zoom_transition_target), eased))
	if progress >= 1.0:
		next_zoom = _zoom_transition_target
		_zoom_transition_active = false
	var center: Vector2 = get_viewport().get_visible_rect().size * 0.5
	camera.zoom = Vector2(next_zoom, next_zoom)
	camera.position = _zoom_transition_world + (center - _zoom_transition_anchor) / next_zoom
	_clamp_camera()
	camera.reset_smoothing()
	camera.force_update_scroll()
	zoom_changed.emit(next_zoom, _camera_zoom_min, _camera_zoom_max)
	if progress >= 1.0:
		_playtest_camera_record("camera_zoom", {
			"mode": "eased_wheel_or_control",
			"previous_zoom": _zoom_transition_start,
			"requested_zoom": _zoom_transition_target,
			"zoom": next_zoom,
			"minimum": _camera_zoom_min,
			"maximum": _camera_zoom_max,
			"anchor_before": [_zoom_transition_anchor.x, _zoom_transition_anchor.y],
			"anchor_after": [_zoom_transition_anchor.x, _zoom_transition_anchor.y],
		})


func _set_zoom_anchored(level: float, previous_anchor: Vector2, next_anchor: Vector2, from_user: bool) -> void:
	if camera == null or not is_finite(level):
		return
	_zoom_transition_active = false
	var viewport_center: Vector2 = get_viewport().get_visible_rect().size * 0.5
	var previous_zoom: float = camera.zoom.x
	var previous_position: Vector2 = camera.position
	var before: Vector2 = viewport_center if previous_anchor == NO_ZOOM_ANCHOR else previous_anchor
	var after: Vector2 = viewport_center if next_anchor == NO_ZOOM_ANCHOR else next_anchor
	# Read the rendered view rather than the camera's smoothing target. This
	# makes zoom during a pan preserve the exact terrain under the pointer.
	var anchor_world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * before
	var next_zoom: float = clampf(level, _camera_zoom_min, _camera_zoom_max)
	camera.zoom = Vector2(next_zoom, next_zoom)
	camera.position = anchor_world + (viewport_center - after) / next_zoom
	if from_user:
		_user_zoom_override = true
		note_camera_interaction()
	_clamp_camera()
	# A zoom is immediate; smoothing remains enabled for ordinary desktop pan.
	camera.reset_smoothing()
	camera.force_update_scroll()
	zoom_changed.emit(camera.zoom.x, _camera_zoom_min, _camera_zoom_max)
	if from_user and Time.get_ticks_msec() - _playtest_last_zoom_sample_ms >= PLAYTEST_CAMERA_SAMPLE_MS:
		_playtest_last_zoom_sample_ms = Time.get_ticks_msec()
		_playtest_camera_record("camera_zoom", {
			"mode": "pinch" if _touch_points.size() >= 2 else "wheel_or_control",
			"previous_zoom": previous_zoom,
			"requested_zoom": level,
			"zoom": camera.zoom.x,
			"minimum": _camera_zoom_min,
			"maximum": _camera_zoom_max,
			"anchor_before": [before.x, before.y],
			"anchor_after": [after.x, after.y],
			"camera_delta": [camera.position.x - previous_position.x, camera.position.y - previous_position.y],
		})


func _get_default_zoom() -> float:
	var default_level: float = desktop_default_zoom
	if _mobile_profile_active:
		default_level = tablet_default_zoom if _screen_kind() == "tablet" else mobile_default_zoom * _get_mobile_short_side_scale(get_viewport().get_visible_rect().size)
	return clampf(default_level, _camera_zoom_min, _camera_zoom_max)


func _screen_kind() -> String:
	var view: Vector2 = get_viewport().get_visible_rect().size
	return "tablet" if minf(view.x, view.y) >= TABLET_SHORT_SIDE else "phone"


## The zoom he last chose with his fingers on this kind of screen, or 0.
func _liked_zoom() -> float:
	return float(GameManager.liked_zooms.get(_screen_kind(), 0.0))


## Every match starts with it.
func _like_zoom() -> void:
	if absf(_liked_zoom() - camera.zoom.x) > 0.01:
		GameManager.liked_zooms[_screen_kind()] = snappedf(camera.zoom.x, 0.001)
		GameManager.save_preferences()


func zoom_in(anchor_screen: Vector2 = NO_ZOOM_ANCHOR) -> void:
	_queue_zoom_step(1.0, anchor_screen)


func zoom_out(anchor_screen: Vector2 = NO_ZOOM_ANCHOR) -> void:
	_queue_zoom_step(-1.0, anchor_screen)


func reset_zoom(anchor_screen: Vector2 = NO_ZOOM_ANCHOR) -> void:
	_set_zoom_anchored(_get_default_zoom(), anchor_screen, anchor_screen, true)


func fit_opening_zoom(maximum: float) -> void:
	if _user_zoom_override or _liked_zoom() > 0.0:
		return
	_set_zoom_anchored(minf(_get_default_zoom(), maximum), NO_ZOOM_ANCHOR, NO_ZOOM_ANCHOR, false)


func note_camera_interaction() -> void:
	_zoom_transition_active = false
	_camera_interaction_revision += 1


func get_camera_interaction_revision() -> int:
	return _camera_interaction_revision


func show_overview() -> void:
	_set_zoom_anchored(_camera_zoom_min, NO_ZOOM_ANCHOR, NO_ZOOM_ANCHOR, true)


func get_zoom_state() -> Dictionary:
	var current_zoom: float = camera.zoom.x if camera != null else _get_default_zoom()
	var default_zoom: float = _get_default_zoom()
	return {
		"zoom": current_zoom,
		"min": _camera_zoom_min,
		"max": _camera_zoom_max,
		"default": default_zoom,
		"ratio": current_zoom / maxf(0.001, default_zoom),
	}


func _playtest_camera_store() -> Node:
	if not is_inside_tree():
		return null
	var recorder: Node = get_node_or_null("/root/PlaytestDiagnostics")
	return recorder if recorder != null and recorder.has_method("record_event") else null


func _playtest_camera_record(kind: String, fields: Dictionary = {}) -> void:
	var recorder: Node = _playtest_camera_store()
	if recorder != null:
		recorder.call("record_event", kind, fields)


func _playtest_start_camera_contact(index: int, position: Vector2) -> void:
	if _playtest_camera_store() == null or camera == null:
		return
	if _playtest_camera_contacts.has(index):
		_playtest_finish_camera_contact(index, position, "contact_identity_reused")
	var now: int = Time.get_ticks_msec()
	_playtest_camera_contacts[index] = {
		"started_ms": now,
		"last_sample_ms": now,
		"screen_start": [position.x, position.y],
		"screen_last": [position.x, position.y],
		"camera_start": [camera.position.x, camera.position.y],
		"zoom_start": camera.zoom.x,
		"max_distance_px": 0.0,
		"mode": "pending",
	}
	_playtest_camera_record("camera_contact_start", {
		"finger_id": index,
		"screen": [position.x, position.y],
		"camera": [camera.position.x, camera.position.y],
		"zoom": camera.zoom.x,
		"other_world_contacts": _touch_points.size(),
		"deadzone_px": selection_mgr.get_touch_pan_threshold() if selection_mgr != null else TOUCH_PAN_DEADZONE,
	})


func _playtest_update_camera_contact(index: int, position: Vector2) -> void:
	if not _playtest_camera_contacts.has(index):
		return
	var contact: Dictionary = _playtest_camera_contacts[index]
	var start: Array = contact.get("screen_start", [position.x, position.y])
	contact["screen_last"] = [position.x, position.y]
	contact["max_distance_px"] = maxf(float(contact.get("max_distance_px", 0.0)), Vector2(float(start[0]), float(start[1])).distance_to(position))


func _playtest_camera_motion_sample(index: int, kind: String, fields: Dictionary) -> void:
	if not _playtest_camera_contacts.has(index):
		return
	var contact: Dictionary = _playtest_camera_contacts[index]
	var now: int = Time.get_ticks_msec()
	if now - int(contact.get("last_sample_ms", now)) < PLAYTEST_CAMERA_SAMPLE_MS:
		return
	contact["last_sample_ms"] = now
	fields["finger_id"] = index
	fields["zoom"] = camera.zoom.x
	fields["camera"] = [camera.position.x, camera.position.y]
	fields["max_distance_px"] = contact.get("max_distance_px", 0.0)
	_playtest_camera_record(kind, fields)


func _playtest_finish_camera_contact(index: int, position: Vector2, reason: String) -> void:
	if not _playtest_camera_contacts.has(index) or camera == null:
		return
	_playtest_update_camera_contact(index, position)
	var contact: Dictionary = _playtest_camera_contacts[index]
	var start_camera: Array = contact.get("camera_start", [camera.position.x, camera.position.y])
	var mode: String = String(contact.get("mode", "pending"))
	_playtest_camera_record("camera_pan_end" if mode == "pan" else "camera_contact_end", {
		"finger_id": index,
		"mode": mode,
		"reason": reason,
		"screen_start": contact.get("screen_start", []),
		"screen_end": contact.get("screen_last", []),
		"duration_ms": Time.get_ticks_msec() - int(contact.get("started_ms", Time.get_ticks_msec())),
		"max_distance_px": contact.get("max_distance_px", 0.0),
		"camera_start": start_camera,
		"camera_end": [camera.position.x, camera.position.y],
		"camera_delta": [camera.position.x - float(start_camera[0]), camera.position.y - float(start_camera[1])],
		"zoom_start": contact.get("zoom_start", camera.zoom.x),
		"zoom_end": camera.zoom.x,
		"deadzone_px": selection_mgr.get_touch_pan_threshold() if selection_mgr != null else TOUCH_PAN_DEADZONE,
	})
	_playtest_camera_contacts.erase(index)


func _playtest_unknown_camera_drag(index: int, reason: String) -> void:
	var now: int = Time.get_ticks_msec()
	if now - _playtest_last_unknown_drag_ms < PLAYTEST_CAMERA_SAMPLE_MS:
		return
	_playtest_last_unknown_drag_ms = now
	_playtest_camera_record("camera_drag_suppressed", {"finger_id": index, "reason": reason})


func _playtest_record_continuous_pan(direction: Vector2, source: String, before: Vector2) -> void:
	if _playtest_camera_store() == null or camera == null:
		return
	var now: int = Time.get_ticks_msec()
	if direction == Vector2.ZERO:
		if not _playtest_continuous_pan.is_empty():
			var start: Array = _playtest_continuous_pan.get("camera_start", [camera.position.x, camera.position.y])
			_playtest_camera_record("camera_continuous_pan_end", {
				"mode": String(_playtest_continuous_pan.get("mode", "unknown")),
				"duration_ms": now - int(_playtest_continuous_pan.get("started_ms", now)),
				"camera_delta": [camera.position.x - float(start[0]), camera.position.y - float(start[1])],
				"zoom": camera.zoom.x,
			})
			_playtest_continuous_pan.clear()
		return
	if _playtest_continuous_pan.is_empty():
		_playtest_continuous_pan = {"mode": source, "started_ms": now, "last_sample_ms": now, "camera_start": [before.x, before.y]}
		_playtest_camera_record("camera_continuous_pan_begin", {"mode": source, "camera": [before.x, before.y], "zoom": camera.zoom.x})
	elif now - int(_playtest_continuous_pan.get("last_sample_ms", now)) >= PLAYTEST_CAMERA_SAMPLE_MS:
		_playtest_continuous_pan["last_sample_ms"] = now
		_playtest_camera_record("camera_continuous_pan_sample", {
			"mode": source,
			"direction": [direction.x, direction.y],
			"camera": [camera.position.x, camera.position.y],
			"zoom": camera.zoom.x,
		})


## Center the complete selected silhouettes in visible terrain. Screen-space
## exclusions come from the current HUD layout, including its open disclosures.
## A deliberate zoom survives whenever a translation can fit every subject.
func frame_world_bounds(subjects: Array[Rect2], safe_area: Rect2, obstacles: Array[Rect2]) -> Dictionary:
	if camera == null or subjects.is_empty():
		return {"fit": false, "zoom_changed": false}
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var field: Rect2 = safe_area.intersection(Rect2(Vector2.ZERO, viewport_size)).grow(-8.0)
	if not field.has_area():
		field = Rect2(Vector2.ZERO, viewport_size).grow(-8.0)
	var exclusions: Array[Rect2] = []
	for obstacle: Rect2 in obstacles:
		if obstacle.has_area():
			exclusions.append(obstacle.grow(6.0))
	var previous_zoom: float = camera.zoom.x
	var chosen_zoom: float = previous_zoom
	var focus: Vector2 = _find_unoccluded_focus(subjects, field, exclusions, chosen_zoom)
	var fitted: bool = focus.is_finite()
	if not fitted:
		# Center is also a useful way to recover a spread army. Reduce detail
		# only as much as needed. At a map edge the widest view can fail even
		# when an intermediate view fits: legal camera focus bounds limit how
		# far a subject can move around a HUD card as zoom decreases. Find the
		# first feasible bracket rather than assuming the minimum always fits.
		chosen_zoom = _camera_zoom_min
		var lower: float = _camera_zoom_min
		var upper: float = previous_zoom
		for step: int in range(1, CAMERA_FRAME_ZOOM_STEPS + 1):
			var trial_zoom: float = lerpf(previous_zoom, _camera_zoom_min, float(step) / float(CAMERA_FRAME_ZOOM_STEPS))
			var trial_focus: Vector2 = _find_unoccluded_focus(subjects, field, exclusions, trial_zoom)
			if trial_focus.is_finite():
				lower = trial_zoom
				focus = trial_focus
				fitted = true
				break
			upper = trial_zoom
		if fitted:
			for step: int in range(12):
				var trial_zoom: float = (lower + upper) * 0.5
				var trial_focus: Vector2 = _find_unoccluded_focus(subjects, field, exclusions, trial_zoom)
				if trial_focus.is_finite():
					lower = trial_zoom
					focus = trial_focus
				else:
					upper = trial_zoom
			chosen_zoom = lower
		else:
			# If none of the sampled views fits, center the full extent at
			# overview without claiming that every member will be visible.
			var envelope: Rect2 = subjects[0]
			for subject: Rect2 in subjects:
				envelope = envelope.merge(subject)
			focus = get_clamped_camera_focus(envelope.get_center() + (viewport_size * 0.5 - field.get_center()) / chosen_zoom)
	note_camera_interaction()
	var changed_zoom: bool = not is_equal_approx(previous_zoom, chosen_zoom)
	if changed_zoom:
		camera.zoom = Vector2(chosen_zoom, chosen_zoom)
		_user_zoom_override = true
		zoom_changed.emit(chosen_zoom, _camera_zoom_min, _camera_zoom_max)
	camera.position = focus
	_clamp_camera()
	camera.reset_smoothing()
	camera.force_update_scroll()
	return {"fit": fitted, "zoom_changed": changed_zoom, "zoom": chosen_zoom, "focus": camera.position}


func _find_unoccluded_focus(subjects: Array[Rect2], field: Rect2, obstacles: Array[Rect2], zoom: float) -> Vector2:
	var envelope: Rect2 = subjects[0]
	for subject: Rect2 in subjects:
		envelope = envelope.merge(subject)
	var viewport_center: Vector2 = get_viewport().get_visible_rect().size * 0.5
	var origin: Vector2 = envelope.get_center() + (viewport_center - field.get_center()) / zoom
	var projection := Transform2D(0.0, Vector2(zoom, zoom), 0.0, viewport_center - origin * zoom)
	var projected: Rect2 = projection * envelope
	var minimum: Vector2 = field.position - projected.position
	var maximum: Vector2 = field.end - projected.end
	# A screen translation moves the camera in the opposite direction.
	if _camera_world_bounds.has_area():
		minimum = minimum.max((origin - _camera_world_bounds.end) * zoom)
		maximum = maximum.min((origin - _camera_world_bounds.position) * zoom)
	if minimum.x > maximum.x or minimum.y > maximum.y:
		return Vector2(INF, INF)
	var projected_subjects: Array[Rect2] = []
	var horizontal: Array[float] = [clampf(0.0, minimum.x, maximum.x), minimum.x, maximum.x]
	for subject: Rect2 in subjects:
		var art: Rect2 = projection * subject
		projected_subjects.append(art)
		for obstacle: Rect2 in obstacles:
			for boundary: float in [obstacle.position.x - art.end.x, obstacle.end.x - art.position.x]:
				if boundary >= minimum.x and boundary <= maximum.x:
					horizontal.append(boundary)
	horizontal.sort()
	var best_pan := Vector2(INF, INF)
	var best_distance: float = INF
	var previous_horizontal: float = INF
	for pan_x: float in horizontal:
		if absf(pan_x - previous_horizontal) < 0.001:
			continue
		previous_horizontal = pan_x
		if pan_x * pan_x > best_distance:
			continue
		# Sweep forbidden vertical intervals at each relevant horizontal edge.
		# This avoids a Cartesian search through every unit/overlay boundary.
		var intervals: Array[Vector2] = []
		for art: Rect2 in projected_subjects:
			for obstacle: Rect2 in obstacles:
				if art.position.x + pan_x < obstacle.end.x - 0.001 and art.end.x + pan_x > obstacle.position.x + 0.001:
					intervals.append(Vector2(obstacle.position.y - art.end.y, obstacle.end.y - art.position.y))
		intervals.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var cursor: float = minimum.y
		var pan_y: float = INF
		for interval: Vector2 in intervals:
			if interval.y <= cursor:
				continue
			if interval.x > maximum.y:
				break
			if interval.x >= cursor:
				var candidate_y: float = clampf(0.0, cursor, minf(interval.x, maximum.y))
				if absf(candidate_y) < absf(pan_y):
					pan_y = candidate_y
			cursor = maxf(cursor, interval.y)
			if cursor > maximum.y:
				break
		if cursor <= maximum.y:
			var candidate_y: float = clampf(0.0, cursor, maximum.y)
			if absf(candidate_y) < absf(pan_y):
				pan_y = candidate_y
		if not is_finite(pan_y):
			continue
		var pan := Vector2(pan_x, pan_y)
		if pan.length_squared() < best_distance:
			best_distance = pan.length_squared()
			best_pan = pan
	return origin - best_pan / zoom if best_pan.is_finite() else Vector2(INF, INF)


## Live broad-phase index. Exact predicates remain with their existing callers.
var _live_unit_index: RefCounted = preload("res://scripts/map/live_unit_index.gd").new(self)

func _on_unit_tree_changed() -> void:
	_live_unit_index.invalidate_order()

func register_spatial_unit(unit: UnitBase) -> RefCounted:
	_live_unit_index.update(unit)
	return _live_unit_index

func get_units_near(position: Vector2, radius: float) -> Array[UnitBase]:
	return _live_unit_index.near(position, radius)

## As above, ignoring other owners' units crossing tiles (their sight is not
## `owner`'s sight).
func get_own_unit_vision_revision(owner: int) -> int:
	return _live_unit_index.own_vision_revision(owner)

## How many units the index holds; equal to the "units" group size when every
## unit in the tree belongs to this map (callers use that to trust the index).
func get_spatial_unit_count() -> int:
	return _live_unit_index.size()


## --- Public API ---

## Convert a tile coordinate to world (pixel) position.
func tile_to_world(tile_pos: Vector2i) -> Vector2:
	if terrain_layer:
		return terrain_layer.map_to_local(tile_pos)
	# Fallback isometric formula.
	@warning_ignore("integer_division")
	var wx := (tile_pos.x - tile_pos.y) * MapData.TILE_WIDTH / 2
	@warning_ignore("integer_division")
	var wy := (tile_pos.x + tile_pos.y) * MapData.TILE_HEIGHT / 2
	return Vector2(wx, wy)


## Convert a world (pixel) position to the nearest tile coordinate.
func world_to_tile(world_pos: Vector2) -> Vector2i:
	if terrain_layer:
		return terrain_layer.local_to_map(world_pos)
	# Fallback isometric formula.
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	var tile_x := int((world_pos.x / half_w + world_pos.y / half_h) / 2.0)
	var tile_y := int((world_pos.y / half_h - world_pos.x / half_w) / 2.0)
	return Vector2i(tile_x, tile_y)


## Get the tile type at a world position.
func get_tile_at_world(world_pos: Vector2) -> MapData.TileType:
	var tile_pos := world_to_tile(world_pos)
	return map_generator.get_tile(tile_pos)


## Get a movement path between two tile positions.
func get_movement_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	return pathfinding.get_tile_path(from, to)


## Build a bounded world-space route toward a gameplay target. Candidate goal
## tiles are ordered by actual isometric world distance, then passed to the
## bounded A* helper. A small endpoint margin lets units stop on the nearest
## tile beside solid building footprints without walking through the building.
func get_navigation_world_path(
	from_world: Vector2,
	target_world: Vector2,
	arrival_radius_world: float = 4.0,
	max_goal_radius_tiles: int = NAVIGATION_MAX_GOAL_RADIUS_TILES
) -> PackedVector2Array:
	if pathfinding == null:
		return PackedVector2Array()
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var from_tile: Vector2i = world_to_tile(from_world)
	# A goal past the edge searches from the nearest rim tile, so the unit walks
	# to the coast and stops there instead of standing still.
	var target_tile: Vector2i = clamp_tile_to_map(world_to_tile(target_world))
	var radius_from_range: int = int(ceil(
		(arrival_radius_world + NAVIGATION_ENDPOINT_MARGIN_WORLD) / maxf(1.0, float(MapData.TILE_HEIGHT))
	)) + 1
	var search_radius: int = clampi(
		maxi(1, radius_from_range),
		1,
		maxi(1, max_goal_radius_tiles)
	)
	var candidates: Array[Vector2i] = pathfinding.get_walkable_tiles_near(
		target_tile,
		search_radius,
		NAVIGATION_MAX_GOAL_CANDIDATES
	)
	# Prefer candidates that satisfy the requested interaction radius. Remaining
	# nearby candidates are still useful as a recoverable endpoint for ground
	# movement and as evidence that an interaction target is unreachable.
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var a_world: Vector2 = tile_to_world(a)
		var b_world: Vector2 = tile_to_world(b)
		var a_distance: float = a_world.distance_to(target_world)
		var b_distance: float = b_world.distance_to(target_world)
		var acceptable_distance: float = arrival_radius_world + NAVIGATION_ENDPOINT_MARGIN_WORLD
		var a_acceptable: bool = a_distance <= acceptable_distance
		var b_acceptable: bool = b_distance <= acceptable_distance
		if a_acceptable != b_acceptable:
			return a_acceptable
		if not is_equal_approx(a_distance, b_distance):
			return a_distance < b_distance
		return a_world.distance_squared_to(from_world) < b_world.distance_squared_to(from_world)
	)
	var tile_path: Array[Vector2i] = pathfinding.get_tile_path_to_any(
		from_tile,
		candidates,
		NAVIGATION_MAX_PATH_CHECKS
	)
	var world_path := PackedVector2Array()
	for tile: Vector2i in tile_path:
		world_path.append(tile_to_world(tile))
	if PerfProbe.on: PerfProbe.add(&"path.nav", _pp)
	return world_path


## Building work uses the full footprint. The anchor is one corner of the
## obstacle, so its nearest edge may be sealed while another edge is reachable.
func get_building_work_distance(from_world: Vector2, anchor_world: Vector2, footprint: Vector2i) -> float:
	var origin: Vector2i = world_to_tile(anchor_world)
	var closest: float = INF
	for dy: int in range(maxi(1, footprint.y)):
		for dx: int in range(maxi(1, footprint.x)):
			closest = minf(closest, from_world.distance_to(tile_to_world(origin + Vector2i(dx, dy))))
	return closest


## Only real walkable perimeter tiles inside the work distance are goals.
## There is no out-of-range fallback endpoint for construction or harvesting.
func get_building_work_world_path(
	from_world: Vector2,
	anchor_world: Vector2,
	footprint: Vector2i,
	action_radius_world: float,
	prefer_shortest_route: bool = false
) -> PackedVector2Array:
	if pathfinding == null:
		return PackedVector2Array()
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var origin: Vector2i = world_to_tile(anchor_world)
	var size := Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))
	var candidates: Array[Vector2i] = []
	for dy: int in range(-1, size.y + 1):
		for dx: int in range(-1, size.x + 1):
			if dx >= 0 and dx < size.x and dy >= 0 and dy < size.y:
				continue
			var tile: Vector2i = origin + Vector2i(dx, dy)
			if not pathfinding.is_walkable(tile):
				continue
			if get_building_work_distance(tile_to_world(tile), anchor_world, size) <= action_radius_world:
				candidates.append(tile)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return from_world.distance_squared_to(tile_to_world(a)) < from_world.distance_squared_to(tile_to_world(b))
	)
	var tile_path: Array[Vector2i] = []
	if prefer_shortest_route:
		var shortest_distance: float = INF
		for destination: Vector2i in candidates:
			# Euclidean distance is a lower bound on any route to this endpoint.
			# Sorted candidates beyond our best route cannot improve it.
			if from_world.distance_to(tile_to_world(destination)) > shortest_distance:
				break
			var route: Array[Vector2i] = pathfinding.get_tile_path_to_any(
				world_to_tile(from_world), [destination], NAVIGATION_MAX_PATH_CHECKS
			)
			if route.is_empty():
				continue
			var route_distance: float = 0.0
			var previous: Vector2 = from_world
			for tile: Vector2i in route:
				var waypoint: Vector2 = tile_to_world(tile)
				route_distance += previous.distance_to(waypoint)
				previous = waypoint
			if route_distance < shortest_distance:
				shortest_distance = route_distance
				tile_path = route
	else:
		tile_path = pathfinding.get_tile_path_to_any(
			world_to_tile(from_world), candidates, NAVIGATION_MAX_PATH_CHECKS
		)
	var world_path := PackedVector2Array()
	for tile: Vector2i in tile_path:
		world_path.append(tile_to_world(tile))
	if PerfProbe.on: PerfProbe.add(&"path.work", _pp)
	return world_path


## Delivery compares actual route length across every legal building edge.
func get_building_dropoff_world_path(from_world: Vector2, anchor_world: Vector2, footprint: Vector2i, action_radius_world: float) -> PackedVector2Array:
	return get_building_work_world_path(from_world, anchor_world, footprint, action_radius_world, true)


## Canonical current-visibility query for every simulated player. Player 0 uses
## the rendered FogManager grid; players without a FogManager derive the same
## tile-circle result from their live units and non-destroyed buildings.
func is_entity_visible_to_player(entity: Node2D, viewer_player_id: int = 0) -> bool:
	if entity == null or not is_instance_valid(entity):
		return false
	var entity_owner: int = -1
	if entity is UnitBase:
		var unit := entity as UnitBase
		if unit.player_owner == viewer_player_id:
			return true
		# Same answer as below from the tile the unit index recorded at this
		# unit's last move (the guard covers a moved container or another map).
		if unit._index_listed and unit._live_unit_index == _live_unit_index and unit._index_position == unit.global_position:
			var seen_tile: Vector2i = unit._index_tile
			if fog_of_war != null and viewer_player_id == fog_of_war.owning_player:
				return fog_of_war.is_tile_visible(seen_tile)
			if is_inside_tree() and seen_tile.x >= 0 and seen_tile.y >= 0 and seen_tile.x < MapData.MAP_WIDTH and seen_tile.y < MapData.MAP_HEIGHT:
				return _live_unit_index.units_reveal(seen_tile, viewer_player_id) or _building_vision_grid(viewer_player_id)[seen_tile.y * MapData.MAP_WIDTH + seen_tile.x] != 0
		entity_owner = unit.player_owner
	elif entity is BuildingBase:
		entity_owner = (entity as BuildingBase).player_owner
	elif entity.has_method("get_player_id"):
		entity_owner = int(entity.call("get_player_id"))
	elif entity.has_method("get_player_owner"):
		entity_owner = int(entity.call("get_player_owner"))
	if entity_owner == viewer_player_id:
		return true

	var origin_tile: Vector2i = world_to_tile(entity.global_position)
	# A unit/resource has one visibility tile; avoid constructing an array for
	# every battlefield visibility probe. Buildings retain footprint semantics.
	if not entity is BuildingBase and fog_of_war != null and viewer_player_id == fog_of_war.owning_player:
		return fog_of_war.is_tile_visible(origin_tile)
	# Same single-tile answer as the generic path below, without the array.
	if not entity is BuildingBase and is_inside_tree() and origin_tile.x >= 0 and origin_tile.y >= 0 and origin_tile.x < MapData.MAP_WIDTH and origin_tile.y < MapData.MAP_HEIGHT:
		return _live_unit_index.units_reveal(origin_tile, viewer_player_id) or _building_vision_grid(viewer_player_id)[origin_tile.y * MapData.MAP_WIDTH + origin_tile.x] != 0
	var target_tiles: Array[Vector2i] = []
	if entity is BuildingBase:
		var building := entity as BuildingBase
		for dy in range(building.footprint.y):
			for dx in range(building.footprint.x):
				target_tiles.append(origin_tile + Vector2i(dx, dy))
	else:
		target_tiles.append(origin_tile)

	if fog_of_war != null and viewer_player_id == fog_of_war.owning_player:
		for tile: Vector2i in target_tiles:
			if fog_of_war.is_tile_visible(tile):
				return true
		return false
	return _are_tiles_visible_from_live_sources(target_tiles, viewer_player_id)


## Fog-aware tile visibility used by player-issued world interactions and by
## non-local simulation systems that need the same current-vision rule.
func is_tile_visible_to_player(tile_pos: Vector2i, viewer_player_id: int = 0) -> bool:
	if (
		tile_pos.x < 0
		or tile_pos.x >= MapData.MAP_WIDTH
		or tile_pos.y < 0
		or tile_pos.y >= MapData.MAP_HEIGHT
	):
		return false
	if fog_of_war != null and viewer_player_id == fog_of_war.owning_player:
		return fog_of_war.is_tile_visible(tile_pos)
	return _are_tiles_visible_from_live_sources([tile_pos], viewer_player_id)


## Fresh batch for snapshot serialization. It lives only for this synchronous
## call; movement, creation, deletion and vision changes cannot leave stale fog.
## Single gameplay queries retain their existing live-source contract below.
func get_visible_tiles_for_player(tile_positions: Array[Vector2i], viewer_player_id: int = 0) -> Dictionary:
	var visible: Dictionary = {}
	if fog_of_war != null and viewer_player_id == fog_of_war.owning_player:
		for tile: Vector2i in tile_positions:
			if fog_of_war.is_tile_visible(tile): visible[tile] = true
		return visible
	if not is_inside_tree():
		return visible
	# Same per-tile answer as _are_tiles_visible_from_live_sources([tile]).
	var building_grid: PackedByteArray = _building_vision_grid(viewer_player_id)
	for tile: Vector2i in tile_positions:
		if tile.x >= 0 and tile.y >= 0 and tile.x < MapData.MAP_WIDTH and tile.y < MapData.MAP_HEIGHT and (building_grid[tile.y * MapData.MAP_WIDTH + tile.x] != 0 or _live_unit_index.units_reveal(tile, viewer_player_id)):
			visible[tile] = true
	return visible


var _visible_enemy_rosters: Dictionary = {}

## Borrowed ordered roster; callers must not mutate it. Visibility is shared
## across workers of one owner, while combat state/damage stay live at callers.
## No frame timer: movement, fog, ownership and lifetime revisions are exact.
func get_visible_enemy_units_for_player(viewer_player_id: int) -> Array[UnitBase]:
	if not is_inside_tree(): return []
	_live_unit_index._refresh_parent_transforms()
	var building_sources: Array[Vector3i] = []
	var local_fog: bool = is_instance_valid(fog_of_war) and fog_of_war.owning_player == viewer_player_id
	if not local_fog:
		for node: Node in get_tree().get_nodes_in_group("buildings"):
			if not node is BuildingBase or not is_ancestor_of(node): continue
			var building := node as BuildingBase
			if building.player_owner != viewer_player_id or building.state == BuildingBase.State.DESTROYED: continue
			var tile: Vector2i = world_to_tile(building.global_position)
			building_sources.append(Vector3i(tile.x, tile.y, BuildingData.get_vision_radius(building.building_type)))
	var unit_revision: int = _live_unit_index.enemy_position_revision(viewer_player_id) if local_fog else _live_unit_index.vision_revision
	var signature: Array = [unit_revision, _live_unit_index.order_revision, fog_of_war.get_instance_id() if is_instance_valid(fog_of_war) else 0, fog_of_war.owning_player if is_instance_valid(fog_of_war) else -1, fog_of_war.visibility_revision if local_fog else -1, building_sources]
	var cached: Dictionary = _visible_enemy_rosters.get(viewer_player_id, {})
	if cached.get("signature") == signature and not cached.get("foreign_targets", false):
		return cached.units
	var visible: Array[UnitBase] = []
	var foreign_targets: bool = false
	# Common case: every unit in the group belongs to this map, so the index's
	# tree-ordered list is the same sequence without a group copy or an
	# ancestor walk per unit. Same per-unit rule either way.
	var ordered: Array[UnitBase] = _live_unit_index.ordered_units()
	if ordered.size() == get_tree().get_node_count_in_group("units"):
		_live_unit_index.collect_visible_enemies(viewer_player_id, fog_of_war if local_fog else null, _building_vision_grid(viewer_player_id), visible)
		_visible_enemy_rosters[viewer_player_id] = {"signature": signature, "units": visible, "foreign_targets": false}
		return visible
	for node: Node in get_tree().get_nodes_in_group("units"):
		if not node is UnitBase: continue
		var unit := node as UnitBase
		# The original worker query visits the global group. Foreign-map targets
		# are rare diagnostic setups and have another index's movement epoch.
		if not is_ancestor_of(unit): foreign_targets = true
		if unit.player_owner != viewer_player_id and unit.current_state != UnitBase.State.DEAD and is_entity_visible_to_player(unit, viewer_player_id):
			visible.append(unit)
	_visible_enemy_rosters[viewer_player_id] = {"signature": signature, "units": visible, "foreign_targets": foreign_targets}
	return visible


func _are_tiles_visible_from_live_sources(
	target_tiles: Array[Vector2i],
	viewer_player_id: int
) -> bool:
	if target_tiles.is_empty() or not is_inside_tree():
		return false

	for target_tile: Vector2i in target_tiles:
		if _live_unit_index.units_reveal(target_tile, viewer_player_id): return true

	# Building sources change rarely: answer from a per-player tile grid that is
	# rebuilt only when BuildingBase.vision_revision moves. Off-map probes keep
	# the exact per-building circle test below.
	var grid: PackedByteArray = _building_vision_grid(viewer_player_id)
	var all_on_map: bool = true
	for target_tile: Vector2i in target_tiles:
		if target_tile.x < 0 or target_tile.y < 0 or target_tile.x >= MapData.MAP_WIDTH or target_tile.y >= MapData.MAP_HEIGHT:
			all_on_map = false
		elif grid[target_tile.y * MapData.MAP_WIDTH + target_tile.x] != 0:
			return true
	if all_on_map:
		return false

	for node: Node in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(node) or not is_ancestor_of(node) or not (node is BuildingBase):
			continue
		var building := node as BuildingBase
		if (
			building.player_owner != viewer_player_id
			or building.state == BuildingBase.State.DESTROYED
		):
			continue
		var building_tile: Vector2i = world_to_tile(building.global_position)
		var building_vision: int = BuildingData.get_vision_radius(building.building_type)
		if _vision_circle_contains_any(building_tile, building_vision, target_tiles):
			return true
	return false


var _building_vision_grids: Dictionary = {}
var _building_vision_grid_revision: int = -1

## Tiles inside any living building's vision circle, per owner. Same sources and
## circle rule as the loop above; one byte per map tile.
func _building_vision_grid(viewer_player_id: int) -> PackedByteArray:
	if _building_vision_grid_revision != BuildingBase.vision_revision:
		_building_vision_grid_revision = BuildingBase.vision_revision
		_building_vision_grids.clear()
	if _building_vision_grids.has(viewer_player_id):
		return _building_vision_grids[viewer_player_id]
	var grid := PackedByteArray()
	grid.resize(MapData.MAP_WIDTH * MapData.MAP_HEIGHT)
	for node: Node in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(node) or not is_ancestor_of(node) or not (node is BuildingBase):
			continue
		var building := node as BuildingBase
		if building.player_owner != viewer_player_id or building.state == BuildingBase.State.DESTROYED:
			continue
		var centre: Vector2i = world_to_tile(building.global_position)
		var radius: int = maxi(0, BuildingData.get_vision_radius(building.building_type))
		var radius_squared: int = radius * radius
		for y: int in range(maxi(0, centre.y - radius), mini(MapData.MAP_HEIGHT - 1, centre.y + radius) + 1):
			var dy: int = y - centre.y
			var row: int = y * MapData.MAP_WIDTH
			for x: int in range(maxi(0, centre.x - radius), mini(MapData.MAP_WIDTH - 1, centre.x + radius) + 1):
				var dx: int = x - centre.x
				if dx * dx + dy * dy <= radius_squared:
					grid[row + x] = 1
	_building_vision_grids[viewer_player_id] = grid
	return grid


func _vision_circle_contains_any(
	source_tile: Vector2i,
	radius: int,
	target_tiles: Array[Vector2i]
) -> bool:
	var radius_squared: int = maxi(0, radius) * maxi(0, radius)
	for target_tile: Vector2i in target_tiles:
		var delta: Vector2i = target_tile - source_tile
		if delta.x * delta.x + delta.y * delta.y <= radius_squared:
			return true
	return false


## Check if a tile is walkable.
func is_tile_walkable(tile_pos: Vector2i) -> bool:
	return pathfinding.is_walkable(tile_pos)


func is_world_point_walkable(world_pos: Vector2) -> bool:
	return pathfinding.is_walkable(world_to_tile(world_pos))


## UnitBase._is_navigation_segment_clear, with typed map access: one call per
## movement check instead of a dynamic call per sampled tile. Same rule.
func is_navigation_segment_clear(from_position: Vector2, to_position: Vector2, sample_distance: float) -> bool:
	var previous_tile: Vector2i = world_to_tile(from_position)
	if not pathfinding.is_walkable(previous_tile):
		return true
	var target_tile: Vector2i = world_to_tile(to_position)
	if not pathfinding.is_walkable(target_tile):
		return false
	var tile_delta: Vector2i = (target_tile - previous_tile).abs()
	if tile_delta.x <= 1 and tile_delta.y <= 1:
		if tile_delta.x == 0 or tile_delta.y == 0:
			return true
		return pathfinding.is_walkable(Vector2i(target_tile.x, previous_tile.y)) and pathfinding.is_walkable(Vector2i(previous_tile.x, target_tile.y))
	var samples: int = maxi(1, int(ceil(from_position.distance_to(to_position) / sample_distance)))
	for sample: int in range(1, samples + 1):
		var tile: Vector2i = world_to_tile(from_position.lerp(to_position, float(sample) / samples))
		if tile == previous_tile:
			continue
		if not pathfinding.is_walkable(tile):
			return false
		if tile.x != previous_tile.x and tile.y != previous_tile.y:
			if not pathfinding.is_walkable(Vector2i(tile.x, previous_tile.y)) or not pathfinding.is_walkable(Vector2i(previous_tile.x, tile.y)):
				return false
		previous_tile = tile
	return true


## Canonical structure-placement terrain contract. Movement permits forests and
## resource terrain, but foundations require open grass with no live natural
## resource occupying the tile.
func is_tile_buildable(tile_pos: Vector2i) -> bool:
	if (
		tile_pos.x < 0
		or tile_pos.x >= MapData.MAP_WIDTH
		or tile_pos.y < 0
		or tile_pos.y >= MapData.MAP_HEIGHT
		or map_generator == null
		or pathfinding == null
	):
		return false
	if not MapData.is_grass(map_generator.grid[tile_pos.y][tile_pos.x] as MapData.TileType):
		return false
	var natural_resource: Node2D = resource_nodes.get(tile_pos, null) as Node2D
	if natural_resource != null and is_instance_valid(natural_resource):
		return false
	return pathfinding.is_walkable(tile_pos)


## Mark a building footprint as solid in pathfinding.
func place_building_obstacle(origin: Vector2i, size: Vector2i) -> void:
	pathfinding.set_area_solid(origin, size, true)


## Remove a building footprint from pathfinding.
func remove_building_obstacle(origin: Vector2i, size: Vector2i) -> void:
	pathfinding.set_area_solid(origin, size, false)


## Spawn ResourceNode instances on every resource tile.
func _spawn_resource_nodes() -> void:
	var type_map: Dictionary = {
		MapData.TileType.BERRY_BUSH: { "type": "food", "amount": 200 },
		MapData.TileType.FOREST: { "type": "wood", "amount": 250 },
		MapData.TileType.GOLD_MINE: { "type": "gold", "amount": 400 },
		# Stone is intentionally excluded until a usable stone economy is implemented.
	}
	for y in range(MapData.MAP_HEIGHT):
		for x in range(MapData.MAP_WIDTH):
			var tile_type: MapData.TileType = map_generator.grid[y][x] as MapData.TileType
			if not type_map.has(tile_type):
				continue
			var info: Dictionary = type_map[tile_type]
			var node = _resource_node_scene.instantiate()
			node.resource_type = info["type"]
			node.total_amount = map_generator.get_resource_amount(Vector2i(x, y))
			var tile_pos := Vector2i(x, y)
			node.tile_position = tile_pos
			node.global_position = tile_to_world(tile_pos)
			$ResourcesContainer.add_child(node)
			resource_nodes[tile_pos] = node
			node.depleted.connect(_on_resource_depleted.bind(tile_pos))


func _on_resource_depleted(node: Node2D, tile_pos: Vector2i) -> void:
	if resource_nodes.get(tile_pos, null) == node:
		resource_nodes.erase(tile_pos)
	if (
		map_generator == null
		or pathfinding == null
		or tile_pos.x < 0
		or tile_pos.x >= MapData.MAP_WIDTH
		or tile_pos.y < 0
		or tile_pos.y >= MapData.MAP_HEIGHT
	):
		return
	var prior_type: MapData.TileType = map_generator.grid[tile_pos.y][tile_pos.x] as MapData.TileType
	if prior_type not in [
		MapData.TileType.FOREST,
		MapData.TileType.GOLD_MINE,
		MapData.TileType.BERRY_BUSH,
	]:
		return
	map_generator.grid[tile_pos.y][tile_pos.x] = MapData.TileType.GRASS
	pathfinding.update_tile(tile_pos, MapData.TileType.GRASS)
	_pending_depleted_terrain_tiles[tile_pos] = prior_type
	if is_tile_visible_to_player(tile_pos, 0):
		_apply_depleted_terrain_visual(tile_pos)


## Live entities require current sight. Separate inert art retains last sightings.
func _ensure_fog_memory() -> Node2D:
	if not is_instance_valid(fog_memory):
		fog_memory = FOG_MEMORY.new()
		fog_memory.name = "FogMemory"
		fog_memory.game_map = self
		fog_memory.y_sort_enabled = true
		add_child(fog_memory)
	return fog_memory


func remember_visible_building(building: BuildingBase) -> void:
	_ensure_fog_memory().observe_building(building)


func remember_visible_resource(resource: ResourceNode) -> void:
	_ensure_fog_memory().observe_resource(resource)


func forget_scouted_buildings(ids: Array) -> void:
	_ensure_fog_memory().forget_buildings(ids)


## Live resource visibility remains the targetability boundary. Memories never
## replace registered resources and do not participate in navigation or orders.
var _resource_visibility_key: Array = []

func update_resource_visibility_for_player(viewer_player_id: int = 0) -> void:
	# Called every frame for the local player. Everything below is a function of
	# the fog grid, the resource set, building sources and the remembered
	# records; when none of them moved since the last pass there is nothing to do.
	var keyed: bool = is_instance_valid(fog_of_war) and fog_of_war.owning_player == viewer_player_id
	if keyed and _resource_visibility_key == _resource_visibility_signature(viewer_player_id):
		return
	_update_resource_visibility_now(viewer_player_id)
	_resource_visibility_key = _resource_visibility_signature(viewer_player_id) if keyed else []


func _resource_visibility_signature(viewer_player_id: int) -> Array:
	return [viewer_player_id, fog_of_war.get_instance_id(), fog_of_war.visibility_revision, resource_nodes.size(), ResourceNode.spawn_revision, _pending_depleted_terrain_tiles.size(), BuildingBase.vision_revision, fog_memory.revision if is_instance_valid(fog_memory) else -1, NetworkSession.server_mode, NetworkSession.is_client()]


func _update_resource_visibility_now(viewer_player_id: int) -> void:
	if not NetworkSession.server_mode:
		_ensure_fog_memory().refresh(viewer_player_id)
	for tile_pos: Vector2i in resource_nodes:
		var resource: Node2D = resource_nodes[tile_pos] as Node2D
		if resource == null or not is_instance_valid(resource):
			continue
		resource.visible = is_tile_visible_to_player(tile_pos, viewer_player_id)
	var revealed_depletions: Array[Vector2i] = []
	for tile_variant: Variant in _pending_depleted_terrain_tiles.keys():
		var tile_pos: Vector2i = tile_variant as Vector2i
		if is_tile_visible_to_player(tile_pos, viewer_player_id):
			revealed_depletions.append(tile_pos)
	for tile_pos: Vector2i in revealed_depletions:
		_apply_depleted_terrain_visual(tile_pos)


func _apply_depleted_terrain_visual(tile_pos: Vector2i) -> void:
	if terrain_layer != null:
		terrain_layer.set_cell(tile_pos, 0, _tile_type_to_atlas(MapData.TileType.GRASS))
	if world_dressing != null:
		world_dressing.clear_forest_tile(tile_pos)
	_pending_depleted_terrain_tiles.erase(tile_pos)


## Return a fog-honest terrain snapshot for the local minimap. Simulation and
## navigation use the current grid immediately, while explored-only tiles keep
## the terrain type last observed by the player until the tile is revealed.
func get_minimap_grid_for_player(viewer_player_id: int = 0) -> Array:
	if map_generator == null:
		return []
	var minimap_grid: Array = []
	for row: Array in map_generator.grid:
		minimap_grid.append(row.duplicate())
	for tile_variant: Variant in _pending_depleted_terrain_tiles.keys():
		var tile_pos: Vector2i = tile_variant as Vector2i
		if is_tile_visible_to_player(tile_pos, viewer_player_id):
			continue
		minimap_grid[tile_pos.y][tile_pos.x] = _pending_depleted_terrain_tiles[tile_pos]
	return minimap_grid


## Spawn the sacred site at the center of the map.
func _spawn_sacred_site() -> void:
	sacred_site = _sacred_site_scene.instantiate()
	@warning_ignore("integer_division")
	var center := Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2)
	sacred_site.tile_position = center
	sacred_site.global_position = tile_to_world(center)
	$SacredSiteContainer.add_child(sacred_site)


func _spawn_shrines() -> void:
	shrines.clear()
	if map_generator == null or not map_generator.has_method("get_shrine_tiles"):
		return
	for crossing: Vector2i in map_generator.get_shrine_tiles():
		var tile: Vector2i = _open_shrine_tile(crossing)
		var shrine: Node2D = _sacred_site_scene.instantiate()
		shrine.set("victory_enabled", false)
		shrine.set("gold_per_second", SHRINE_GOLD_PER_SECOND)
		shrine.set("capture_radius", SHRINE_CAPTURE_RADIUS)
		shrine.set("capture_time", SHRINE_CAPTURE_SECONDS)
		shrine.name = "Shrine%d" % shrines.size()
		shrine.set("tile_position", tile)
		shrine.global_position = tile_to_world(tile)
		shrine.scale = Vector2(0.75, 0.75)
		$SacredSiteContainer.add_child(shrine)
		shrines.append(shrine)


## Stay on the free-corner diagonal so a shrine remains equally far from both
## starts; only if that diagonal is blocked nearby may it step off it.
func _open_shrine_tile(crossing: Vector2i) -> Vector2i:
	for step: int in [0, 1, -1, 2, -2, 3, -3]:
		var candidate: Vector2i = crossing + Vector2i(step, step)
		if is_tile_buildable(candidate):
			return candidate
	for radius: int in range(1, 5):
		for dy: int in range(-radius, radius + 1):
			for dx: int in range(-radius, radius + 1):
				if is_tile_buildable(crossing + Vector2i(dx, dy)):
					return crossing + Vector2i(dx, dy)
	return crossing


## Get the resource node at a specific tile, or null.
func get_resource_node_at(tile: Vector2i) -> Node2D:
	return resource_nodes.get(tile, null)


## Register a player-built harvestable without changing natural tile lookup.
func register_harvestable(node: Node2D) -> void:
	if node != null and is_instance_valid(node) and node not in _additional_resource_nodes:
		_additional_resource_nodes.append(node)


func unregister_harvestable(node: Node2D) -> void:
	_additional_resource_nodes.erase(node)


## Shared validity contract used by nearest-resource lookup and player input.
## A negative player id means ownership is irrelevant (useful for neutral discovery).
func is_resource_target_valid(node: Node2D, type: String = "", player_id: int = -1) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not node.has_method("get_resource_type") or not node.has_method("harvest"):
		return false
	var node_type: String = String(node.call("get_resource_type"))
	if node_type == "" or (type != "" and node_type != type):
		return false
	if node.has_method("is_harvestable_by"):
		return bool(node.call("is_harvestable_by", player_id))
	return true


## Input may still target an occupied Farm to explain rejection. Autonomous
## discovery needs an available work slot, including the requester's own slot.
func is_resource_target_available_to_worker(node: Node2D, type: String = "", player_id: int = -1, worker: Node2D = null) -> bool:
	if not is_resource_target_valid(node, type, player_id):
		return false
	# Wildlife: autonomous discovery never walks a worker into a live boar.
	if node is WildlifeNode and not (node as WildlifeNode).is_auto_gather_target():
		return false
	return not node is BuildingBase or (node as BuildingBase).is_available_to_worker(worker)


## --- Wildlife (workstream A) ---------------------------------------------------
## Sheep, deer and boar are WildlifeNode harvestables owned by the
## WildlifeDirector child (scripts/main/wildlife_director.gd). These queries
## are the stable surface for the AI and HUD; all return live nodes only.

func get_wildlife_director() -> Node:
	return get_node_or_null("WildlifeDirector")


## Every animal or carcass with food left; `kind` is "sheep", "deer", "boar" or "".
func get_wildlife_nodes(kind: String = "") -> Array[Node2D]:
	var director: Node = get_wildlife_director()
	var result: Array[Node2D] = []
	if director != null:
		result.assign(director.call("get_nodes", kind))
	return result


## Sheep (alive or opened) that `player_id` owns and may butcher.
func get_wildlife_for_player(player_id: int) -> Array[Node2D]:
	var director: Node = get_wildlife_director()
	var result: Array[Node2D] = []
	if director != null:
		result.assign(director.call("get_owned_nodes", player_id))
	return result


## Nearest-food ordering: owned sheep and open carcasses count as much closer.
func _resource_discovery_distance(node: Node2D, from: Vector2, player_id: int) -> float:
	var distance: float = from.distance_to(node.global_position)
	return (node as WildlifeNode).discovery_distance(distance, player_id) if node is WildlifeNode else distance


## Resource discovery is fog-aware whenever a concrete player is supplied.
## A negative player id remains the explicit omniscient/debug discovery mode.
func is_resource_target_visible_to_player(node: Node2D, player_id: int = -1) -> bool:
	if player_id < 0:
		return true
	return is_entity_visible_to_player(node, player_id)


## Find the nearest resource node of a given type ("food", "wood", "gold") from a world position.
## When player_id is supplied, candidates must be currently visible and enemy-owned farms are excluded.
func get_nearest_resource_node(type: String, from: Vector2, player_id: int = -1, worker: Node2D = null) -> Node2D:
	var best_node: Node2D = null
	var best_dist: float = INF
	var candidates: Array[Node2D] = []
	for tile_pos: Vector2i in resource_nodes:
		var natural_node: Node2D = resource_nodes[tile_pos] as Node2D
		if natural_node != null:
			candidates.append(natural_node)
	for additional_node: Node2D in _additional_resource_nodes:
		if additional_node != null and additional_node not in candidates:
			candidates.append(additional_node)
	for node: Node2D in candidates:
		if not is_resource_target_visible_to_player(node, player_id):
			continue
		if not is_resource_target_available_to_worker(node, type, player_id, worker):
			continue
		var dist: float = _resource_discovery_distance(node, from, player_id)
		if dist < best_dist:
			best_dist = dist
			best_node = node
	# Compact stale references opportunistically after lookup.
	for index in range(_additional_resource_nodes.size() - 1, -1, -1):
		var candidate: Node2D = _additional_resource_nodes[index]
		if candidate == null or not is_instance_valid(candidate):
			_additional_resource_nodes.remove_at(index)
	return best_node


## Local continuation after felling a tree. Only inspect visible neighboring
## cells, in stable tile order. The worker checks one route before committing.
func get_adjacent_wood(origin: Vector2i, from: Vector2, player_id: int, exclusions: Dictionary) -> ResourceNode:
	var best: ResourceNode = null
	var distance: float = INF
	for y: int in range(origin.y - 1, origin.y + 2):
		for x: int in range(origin.x - 1, origin.x + 2):
			var tile := Vector2i(x, y)
			if tile == origin or not is_tile_visible_to_player(tile, player_id):
				continue
			var tree := resource_nodes.get(tile) as ResourceNode
			if tree == null or exclusions.has(tree.get_instance_id()) or not is_resource_target_valid(tree, "wood", player_id):
				continue
			var cost := from.distance_squared_to(tree.global_position)
			if cost < distance:
				best = tree
				distance = cost
	return best


## Path-aware resource recovery for autonomous villagers. At most twelve
## candidates are probed, and every route probe is itself bounded.
func get_nearest_reachable_resource_node(
	type: String,
	from: Vector2,
	player_id: int = -1,
	excluded_instance_ids: Dictionary = {},
	worker: Node2D = null
) -> Node2D:
	var candidates: Array[Node2D] = []
	for tile_pos: Vector2i in resource_nodes:
		var natural_node: Node2D = resource_nodes[tile_pos] as Node2D
		if (
			natural_node != null
			and is_resource_target_visible_to_player(natural_node, player_id)
			and is_resource_target_available_to_worker(natural_node, type, player_id, worker)
		):
			candidates.append(natural_node)
	for additional_node: Node2D in _additional_resource_nodes:
		if (
			additional_node != null
			and additional_node not in candidates
			and is_resource_target_visible_to_player(additional_node, player_id)
			and is_resource_target_available_to_worker(additional_node, type, player_id, worker)
		):
			candidates.append(additional_node)
	candidates.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return _resource_discovery_distance(a, from, player_id) < _resource_discovery_distance(b, from, player_id)
	)
	var checked: int = 0
	for candidate: Node2D in candidates:
		if checked >= 12:
			break
		if excluded_instance_ids.has(candidate.get_instance_id()):
			continue
		checked += 1
		if can_reach_resource(from, candidate):
			return candidate
	return null


## True when a villager at `from` finds a way to work on `node`.
func can_reach_resource(from: Vector2, node: Node2D) -> bool:
	if node is BuildingBase and (node as BuildingBase).provides_food:
		return not get_building_work_world_path(from, node.global_position, (node as BuildingBase).footprint, Villager.BUILD_APPROACH_DISTANCE).is_empty()
	var route: PackedVector2Array = get_navigation_world_path(from, node.global_position, MapData.RESOURCE_GATHER_INTERACTION_RADIUS_WORLD)
	return not route.is_empty() and route[route.size() - 1].distance_to(node.global_position) <= MapData.RESOURCE_GATHER_INTERACTION_RADIUS_WORLD
