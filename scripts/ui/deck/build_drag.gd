class_name BuildDrag
extends BuildingPlacement
## The building under a dragged card: it floats above the finger, green where
## it fits and red where not, and scrolls the map at the edge of the screen.
## It draws and measures only. BuildOrders moves it and decides.

## How far above the finger the middle of the building floats.
const LIFT := 56.0
## The ghost moves this many tiles by itself to find a place that fits.
const SNAP_TILES := 1
## Within this distance of the edge the map scrolls, faster nearer the edge.
const EDGE := 40.0
## At the top it reaches below the town strip, which hides the edge itself.
const TOP_EDGE := 64.0
## Above the fog, so a red ghost is seen over dark ground too.
const LAYER := 16
const SCROLL_SPEED := 620.0
## A red ghost after a tap that found no place stays this long.
const FLASH_SECONDS := 1.4

var sites: BuildSites
## The tile the ghost shows, and whether it can be built there.
var tile: Vector2i = BuildSites.NONE
var fits: bool = false
var reason: String = ""

var _finger: Vector2
## The edges the finger has been away from: a drag that starts on a card at
## the bottom does not scroll the map before it has once left that edge.
var _armed_edges: Dictionary[Vector2, bool] = {}
var _following: bool = false
var _flash_left: float = 0.0


func _init(for_sites: BuildSites = null) -> void:
	name = "BuildDrag"
	sites = for_sites


func show_type(type: int) -> void:
	hide_ghost()
	start_placement(type, 0)
	z_index = LAYER
	_armed_edges.clear()


func hide_ghost() -> void:
	_following = false
	_flash_left = 0.0
	tile = BuildSites.NONE
	fits = false
	reason = ""
	if active:
		_end_preview()


## A faint picture of a building at its place, on its ground.
static func shadow(type: int, at: Vector2i, map: Node2D) -> Node2D:
	var footprint: Vector2i = BuildSites.footprint_of(type)
	var place := Node2D.new()
	place.position = map.tile_to_world(at)
	var ground := Line2D.new()
	var half_x: Vector2 = (map.tile_to_world(at + Vector2i.RIGHT) - place.position) * 0.5
	var half_y: Vector2 = (map.tile_to_world(at + Vector2i.DOWN) - place.position) * 0.5
	var first: Vector2 = -half_x - half_y
	ground.points = [first, first + half_x * 2.0 * footprint.x, first + half_x * 2.0 * footprint.x + half_y * 2.0 * footprint.y, first + half_y * 2.0 * footprint.y]
	ground.closed = true
	ground.width = 2.0
	ground.default_color = FOOTPRINT_VALID
	place.add_child(ground)
	var art := Sprite2D.new()
	art.texture = load(BuildingBase.get_sprite_texture_path(type, 0))
	if KingdomArt.is_kingdom_texture(art.texture):
		art.material = OwnerPennant.material_of(0)
	BuildingBase.configure_art_sprite(art, type, footprint)
	art.position = BuildingBase.get_footprint_center_offset(footprint, map)
	art.modulate.a = 0.55
	place.add_child(art)
	return place


## The finger moved to `point` (viewport units).
func follow(point: Vector2) -> void:
	_finger = point
	_following = true
	for edge: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		if _depth(edge) <= 0.0:
			_armed_edges[edge] = true
	visible = true
	aim(point - Vector2(0, LIFT), SNAP_TILES)


## Hidden while the finger is over the deck: letting go there builds nothing.
## The strip along the top still scrolls the map.
func rest(point: Vector2) -> void:
	_finger = point
	_following = false
	visible = false
	fits = false


## Puts the ghost where its middle is nearest to `point`, moving it up to
## `reach` tiles to a place that fits.
func aim(point: Vector2, reach: int) -> void:
	var wished: Vector2i = sites.tile_around(current_building_type, get_canvas_transform().affine_inverse() * point)
	var place: Vector2i = sites.snap(current_building_type, wished, reach)
	tile = place if place != BuildSites.NONE else wished
	update_preview_at_world(_tile_to_world(tile))


## Shows in red where the last tap wanted to build.
func flash(type: int, point: Vector2, reach: int) -> void:
	show_type(type)
	aim(point, reach)
	_flash_left = FLASH_SECONDS


func _refresh_preview_state() -> void:
	super()
	if not is_valid_placement and current_building_type == BuildingData.BuildingType.TOWN_CENTER and sites.is_remembered(current_building_type, tile):
		# A builder goes there and looks.
		is_valid_placement = true
		_invalid_tiles.clear()
		_ghost_sprite.modulate = PREVIEW_VALID_TINT
		fits = true
		reason = ""
		return
	fits = is_valid_placement
	reason = "" if fits else sites.explain(get_invalid_reason(), current_building_type, tile)
	# The limit on Town Centers is no matter of ground.
	if fits and not sites.is_legal(current_building_type, tile):
		fits = false
		is_valid_placement = false
		reason = sites.why_not(current_building_type, tile)


func _process(delta: float) -> void:
	super(delta)
	var seconds: float = delta / maxf(0.01, Engine.time_scale)
	if _flash_left > 0.0:
		_flash_left -= seconds
		if _flash_left <= 0.0:
			hide_ghost()
		return
	if active:
		_scroll(seconds)


func _scroll(seconds: float) -> void:
	var push := Vector2.ZERO
	for edge: Vector2 in _armed_edges:
		if _following or edge == Vector2.UP:
			push += edge * maxf(0.0, _depth(edge))
	if push == Vector2.ZERO:
		return
	var map: Node2D = get_parent()
	map.note_camera_interaction()
	var before: Vector2 = map.camera.position
	map.camera.position += push * SCROLL_SPEED * seconds / map.camera.zoom.x
	map._clamp_camera()
	if map.camera.position != before:
		map.camera.reset_smoothing()
		map.camera.force_update_scroll()
		if _following:
			aim(_finger - Vector2(0, LIFT), SNAP_TILES)


## 0 outside the scrolling strip of this edge, 1 at the edge itself.
func _depth(edge: Vector2) -> float:
	var view: Rect2 = get_viewport().get_visible_rect()
	var away: float = 0.0
	match edge:
		Vector2.LEFT:
			away = _finger.x - view.position.x
		Vector2.RIGHT:
			away = view.end.x - _finger.x
		Vector2.UP:
			away = _finger.y - view.position.y
		Vector2.DOWN:
			away = view.end.y - _finger.y
	var reach: float = TOP_EDGE if edge == Vector2.UP else EDGE
	return clampf((reach - away) / reach, 0.0, 1.0)
