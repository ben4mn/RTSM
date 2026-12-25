class_name BuildingPlacement
extends Node2D
## Whether a building may stand somewhere, and the drawing of one that is about
## to: its art, its ground tile by tile, and what is in the way. BuildDrag
## moves the drawing; every order asks revalidate_confirmation.

var active: bool = false
var current_building_type: int = -1
var current_footprint: Vector2i = Vector2i(2, 2)
var ghost_position: Vector2 = Vector2.ZERO
var is_valid_placement: bool = false
var _invalid_reason: String = ""
var _invalid_tiles: Array[Vector2i] = []
var _clearance_tiles: Array[Vector2i] = []
var _player_owner: int = 0
var _ghost_sprite: Sprite2D = null
var _ghost_art_rect: Rect2 = Rect2()
var _terrain_layer: TileMapLayer = null
var _preview_refresh_elapsed: float = 0.0
var _placement_grid: PlacementGrid = null
var _grid_canvas_transform: Transform2D = Transform2D.IDENTITY
var _grid_world_transform: Transform2D = Transform2D.IDENTITY
var _grid_view_rect: Rect2 = Rect2()
var _grid_tile_bounds: Rect2i = Rect2i()
var _grid_cache_valid: bool = false
var _grid_preview_tile := Vector2i(-1000, -1000)


const GENERIC_INVALID_REASON := "Invalid placement"
const FOG_INVALID_REASON := "Move all tiles into sight"
const SHORE_INVALID_REASON := "Too close to the shore"
const CLEARANCE_INVALID_REASON := "Leave a 1-tile path"
const PLACEMENT_GRID_COLOR := Color(0.90, 0.92, 0.83, 0.18)
const PLACEMENT_GRID_WIDTH_PX := 0.9
const PLACEMENT_GRID_MARGIN_TILES: int = 1
const FOOTPRINT_INK := Color("f4eddd")
const FOOTPRINT_GOLD := Color("e8bf77")
const FOOTPRINT_BLOCKED := Color("df947f")
## L2: valid ground reads green at a glance (red stays "no").
const FOOTPRINT_VALID := Color("b4dc8c")
const PREVIEW_VALID_TINT := Color(1.0, 1.0, 1.0, 0.78)
const PREVIEW_INVALID_TINT := Color(1.0, 0.80, 0.75, 0.72)
const PREVIEW_LAYER: int = 8


class PlacementGrid extends Node2D:
	var segments := PackedVector2Array()
	var line_width: float = 1.0

	func _draw() -> void:
		if not segments.is_empty():
			draw_multiline(segments, PLACEMENT_GRID_COLOR, line_width, true)


func _ready() -> void:
	# A preview is a planning overlay, not a world actor. Canopies must not hide
	# its reserved cells or blocked marks; the actual fog layer remains above it.
	z_as_relative = false
	z_index = PREVIEW_LAYER
	set_process(false)
	visible = false
	_try_find_terrain_layer()


func _try_find_terrain_layer() -> void:
	if _terrain_layer != null:
		return
	var parent := get_parent()
	if parent and parent.has_node("TerrainLayer"):
		_terrain_layer = parent.get_node("TerrainLayer") as TileMapLayer


func start_placement(building_type: int, player_owner: int = 0) -> void:
	_try_find_terrain_layer()
	var stats: Dictionary = BuildingData.get_building_stats(building_type)
	if stats.is_empty():
		return
	current_building_type = building_type
	current_footprint = stats.get("footprint", Vector2i(2, 2))
	_player_owner = player_owner
	active = true
	visible = true
	set_process(true)
	_ensure_placement_grid()
	_setup_ghost_sprite()
	_preview_refresh_elapsed = 0.0
	# In the current view, never where the last building stood.
	var view_center: Vector2 = get_viewport().get_visible_rect().size * 0.5
	update_preview_at_world(get_canvas_transform().affine_inverse() * view_center)


func _ensure_placement_grid() -> void:
	if _placement_grid == null:
		_placement_grid = PlacementGrid.new()
		_placement_grid.name = "PlacementGrid"
		# Terrain is -10. World objects use 0 and fog uses 10, so neither the
		# grid nor its color can reveal hidden resources/building occupancy.
		_placement_grid.z_as_relative = false
		_placement_grid.z_index = -5
		add_child(_placement_grid)
	_placement_grid.visible = true
	_grid_cache_valid = false


func _hide_placement_grid() -> void:
	if _placement_grid != null:
		_placement_grid.visible = false
		_placement_grid.segments.clear()
		_placement_grid.queue_redraw()
	_grid_tile_bounds = Rect2i()
	_grid_cache_valid = false


func _refresh_placement_grid(force: bool = false) -> void:
	if not active or _placement_grid == null:
		return
	var canvas: Transform2D = get_canvas_transform()
	var world_transform: Transform2D = _placement_grid.global_transform
	var view_rect: Rect2 = get_viewport().get_visible_rect()
	var preview_tile: Vector2i = _get_ghost_tile()
	if not force and _grid_cache_valid and canvas == _grid_canvas_transform and world_transform == _grid_world_transform and view_rect == _grid_view_rect and preview_tile == _grid_preview_tile:
		return
	_grid_preview_tile = preview_tile
	_grid_canvas_transform = canvas
	_grid_world_transform = world_transform
	_grid_view_rect = view_rect
	_grid_cache_valid = true
	_placement_grid.line_width = PLACEMENT_GRID_WIDTH_PX / maxf(0.01, canvas.x.length())
	var minimum := Vector2i(MapData.MAP_WIDTH, MapData.MAP_HEIGHT)
	var maximum := Vector2i(-1, -1)
	var inverse_canvas: Transform2D = canvas.affine_inverse()
	for corner: Vector2 in [view_rect.position, view_rect.position + Vector2(view_rect.size.x, 0.0), view_rect.end, view_rect.position + Vector2(0.0, view_rect.size.y)]:
		var tile: Vector2i = _world_to_tile(inverse_canvas * corner)
		minimum = minimum.min(tile - Vector2i.ONE)
		maximum = maximum.max(tile + Vector2i.ONE)
	# Keep only a one-tile placement guide around the candidate. The rest of
	# the battlefield remains unobscured at every screen size and zoom.
	minimum = minimum.max(preview_tile - Vector2i.ONE * PLACEMENT_GRID_MARGIN_TILES).max(Vector2i.ZERO)
	maximum = maximum.min(preview_tile + current_footprint - Vector2i.ONE + Vector2i.ONE * PLACEMENT_GRID_MARGIN_TILES).min(Vector2i(MapData.MAP_WIDTH - 1, MapData.MAP_HEIGHT - 1))
	var segments := PackedVector2Array()
	_grid_tile_bounds = Rect2i()
	if minimum.x <= maximum.x and minimum.y <= maximum.y:
		_grid_tile_bounds = Rect2i(minimum, maximum - minimum + Vector2i.ONE)
		# Half-cell corners come from the actual terrain projection. No
		# terrain/resource queries are needed for this uniform geometric grid.
		var origin: Vector2 = _tile_to_world(Vector2i.ZERO)
		var half_x: Vector2 = (_tile_to_world(Vector2i(1, 0)) - origin) * 0.5
		var half_y: Vector2 = (_tile_to_world(Vector2i(0, 1)) - origin) * 0.5
		var end: Vector2i = maximum + Vector2i.ONE
		for x: int in range(minimum.x, end.x + 1):
			segments.append(_placement_grid.to_local(_tile_to_world(Vector2i(x, minimum.y)) - half_x - half_y))
			segments.append(_placement_grid.to_local(_tile_to_world(Vector2i(x, end.y)) - half_x - half_y))
		for y: int in range(minimum.y, end.y + 1):
			segments.append(_placement_grid.to_local(_tile_to_world(Vector2i(minimum.x, y)) - half_x - half_y))
			segments.append(_placement_grid.to_local(_tile_to_world(Vector2i(end.x, y)) - half_x - half_y))
	_placement_grid.segments = segments
	_placement_grid.queue_redraw()


func _setup_ghost_sprite() -> void:
	# Remove old ghost sprite if any
	if _ghost_sprite != null:
		_ghost_sprite.queue_free()
		_ghost_sprite = null

	_ghost_sprite = Sprite2D.new()
	var tex_path: String = BuildingBase.get_sprite_texture_path(current_building_type, _player_owner)
	if tex_path != "" and ResourceLoader.exists(tex_path):
		_ghost_sprite.texture = load(tex_path)
		if KingdomArt.is_kingdom_texture(_ghost_sprite.texture):
			_ghost_sprite.material = OwnerPennant.material_of(_player_owner)
	BuildingBase.configure_art_sprite(_ghost_sprite, current_building_type, current_footprint)
	_ghost_sprite.position = BuildingBase.get_footprint_center_offset(current_footprint, get_parent())
	_ghost_art_rect = _ghost_sprite.get_rect()
	if _ghost_sprite.texture != null:
		var ink: Rect2 = KingdomArt.ink_rect(_ghost_sprite.texture)
		_ghost_art_rect = Rect2(_ghost_sprite.get_rect().position + Vector2(ink.position), Vector2(ink.size))
	_ghost_sprite.modulate = PREVIEW_VALID_TINT
	# Keep the exact cell edges and blocked marks readable over the translucent art.
	_ghost_sprite.show_behind_parent = true
	add_child(_ghost_sprite)


func _end_preview() -> void:
	active = false
	_hide_placement_grid()
	visible = false
	current_building_type = -1
	set_process(false)
	if _ghost_sprite != null:
		_ghost_sprite.queue_free()
		_ghost_sprite = null
	queue_redraw()


func _process(delta: float) -> void:
	if not active:
		return
	_refresh_placement_grid()
	_preview_refresh_elapsed += delta
	if _preview_refresh_elapsed >= 0.12:
		_preview_refresh_elapsed = 0.0
		_refresh_preview_state()


func update_preview_at_world(world_pos: Vector2) -> void:
	if not active:
		return
	# Snap to tile grid
	ghost_position = _snap_to_grid(world_pos)
	# Past the coast the ghost stays on the last ring that can be built on.
	var tile: Vector2i = _world_to_tile(ghost_position)
	var lowest := Vector2i.ONE
	var highest := Vector2i(MapData.MAP_WIDTH - 1, MapData.MAP_HEIGHT - 1) - current_footprint
	var on_real_map: bool = get_parent() != null and get_parent().has_method("tile_to_world")
	if on_real_map and highest.x >= lowest.x and highest.y >= lowest.y and tile != tile.clamp(lowest, highest):
		ghost_position = _tile_to_world(tile.clamp(lowest, highest))
	global_position = ghost_position
	_refresh_preview_state()


func _refresh_preview_state() -> void:
	_refresh_placement_grid()
	is_valid_placement = _check_validity()
	if _ghost_sprite != null:
		_ghost_sprite.modulate = PREVIEW_VALID_TINT if is_valid_placement else PREVIEW_INVALID_TINT
	queue_redraw()


func _snap_to_grid(world_pos: Vector2) -> Vector2:
	var game_map := get_parent()
	if game_map != null and game_map.has_method("world_to_tile") and game_map.has_method("tile_to_world"):
		return game_map.call("tile_to_world", game_map.call("world_to_tile", world_pos))
	# Use TileMapLayer's isometric conversion for correct snapping
	if _terrain_layer:
		var tile_coords := _terrain_layer.local_to_map(world_pos)
		return _terrain_layer.map_to_local(tile_coords)
	# Fallback: isometric formula
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	var tile_x := roundi((world_pos.x / half_w + world_pos.y / half_h) / 2.0)
	var tile_y := roundi((world_pos.y / half_h - world_pos.x / half_w) / 2.0)
	return Vector2((tile_x - tile_y) * half_w, (tile_x + tile_y) * half_h)


func _get_ghost_tile() -> Vector2i:
	return _world_to_tile(ghost_position)


func _world_to_tile(world_pos: Vector2) -> Vector2i:
	var game_map := get_parent()
	if game_map != null and game_map.has_method("world_to_tile"):
		return game_map.call("world_to_tile", world_pos)
	if _terrain_layer:
		return _terrain_layer.local_to_map(world_pos)
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	var tx := int((world_pos.x / half_w + world_pos.y / half_h) / 2.0)
	var ty := int((world_pos.y / half_h - world_pos.x / half_w) / 2.0)
	return Vector2i(tx, ty)


func _check_validity() -> bool:
	return _check_footprint_validity(_get_ghost_tile(), current_footprint, _player_owner)


## Perform the final authoritative placement check. The gameplay coordinator
## calls this immediately before spending resources and spawning the building,
## closing the gap between a green preview and confirmation.
func revalidate_confirmation(building_type: int, world_pos: Vector2, player_owner: int = 0) -> bool:
	_try_find_terrain_layer()
	var stats: Dictionary = BuildingData.get_building_stats(building_type)
	if stats.is_empty() or not BuildingData.is_for_sale(building_type):
		_invalid_reason = GENERIC_INVALID_REASON
		_invalid_tiles.clear()
		_clearance_tiles.clear()
		return false
	# Round 2 E: a kingdom holds a limited number of some buildings (three
	# Town Centers). Foundations count; ruins do not.
	var max_count: int = BuildingData.get_max_count(building_type)
	if max_count > 0:
		var owned: int = 0
		for building: Node in get_tree().get_nodes_in_group("player_%d_buildings" % player_owner):
			if building is BuildingBase and (building as BuildingBase).building_type == building_type and (building as BuildingBase).state != BuildingBase.State.DESTROYED:
				owned += 1
		if owned >= max_count:
			_invalid_reason = "Limit reached: %d %ss" % [max_count, str(stats.get("name", "building"))]
			_invalid_tiles.clear()
			_clearance_tiles.clear()
			return false
	var footprint: Vector2i = stats.get("footprint", Vector2i(2, 2))
	return _check_footprint_validity(_world_to_tile(world_pos), footprint, player_owner)


func get_invalid_reason() -> String:
	return _invalid_reason if _invalid_reason != "" else GENERIC_INVALID_REASON


func _check_footprint_validity(
	tile_origin: Vector2i,
	footprint: Vector2i,
	player_owner: int
) -> bool:
	_invalid_reason = ""
	_invalid_tiles.clear()
	_clearance_tiles.clear()
	var has_buildable_check: bool = false
	var has_walkable_check: bool = false
	var game_map := get_parent()
	if game_map:
		has_buildable_check = game_map.has_method("is_tile_buildable")
		has_walkable_check = game_map.has_method("is_tile_walkable")

	# Bounds and visibility are checked in separate passes before terrain or
	# occupancy. If any part of the footprint is outside current vision, return a
	# single visibility-only result and never query hidden walkability/buildings. This
	# prevents the preview or feedback text from becoming an information oracle.
	for dx in footprint.x:
		for dy in footprint.y:
			var cx := tile_origin.x + dx
			var cy := tile_origin.y + dy
			var check_tile := Vector2i(cx, cy)
			if cx < 0 or cx >= MapData.MAP_WIDTH or cy < 0 or cy >= MapData.MAP_HEIGHT:
				if _invalid_reason == "":
					_invalid_reason = "Out of bounds"
				_invalid_tiles.append(check_tile)
	if not _invalid_tiles.is_empty():
		return false
	# L2 (after L1's coast rim): the sandy bank is drawn over the outermost
	# tile ring, so a building there would sit half in the sea. The map edge
	# is public, so this reads nothing hidden.
	for dx in footprint.x:
		for dy in footprint.y:
			var edge_tile := tile_origin + Vector2i(dx, dy)
			if edge_tile.x == 0 or edge_tile.y == 0 or edge_tile.x == MapData.MAP_WIDTH - 1 or edge_tile.y == MapData.MAP_HEIGHT - 1:
				if _invalid_reason == "":
					_invalid_reason = SHORE_INVALID_REASON
				_invalid_tiles.append(edge_tile)
	if not _invalid_tiles.is_empty():
		return false

	var visibility_api_available: bool = game_map != null and game_map.has_method("is_tile_visible_to_player")
	if player_owner == 0 and not visibility_api_available:
		_invalid_reason = GENERIC_INVALID_REASON
		for dx in footprint.x:
			for dy in footprint.y:
				_invalid_tiles.append(tile_origin + Vector2i(dx, dy))
		return false
	if visibility_api_available:
		var has_hidden_tile := false
		for dx in footprint.x:
			for dy in footprint.y:
				var check_tile := tile_origin + Vector2i(dx, dy)
				if not bool(game_map.call("is_tile_visible_to_player", check_tile, player_owner)):
					has_hidden_tile = true
		if has_hidden_tile:
			_invalid_reason = FOG_INVALID_REASON
			for dx in footprint.x:
				for dy in footprint.y:
					_invalid_tiles.append(tile_origin + Vector2i(dx, dy))
			return false

	# The whole footprint is visible, so detailed terrain/occupancy feedback no
	# longer reveals hidden state.
	for dx in footprint.x:
		for dy in footprint.y:
			var check_tile := tile_origin + Vector2i(dx, dy)
			var tile_invalid := false
			if has_buildable_check:
				if not bool(game_map.call("is_tile_buildable", check_tile)):
					if _invalid_reason == "":
						_invalid_reason = "Blocked terrain"
					tile_invalid = true
			elif has_walkable_check and not game_map.is_tile_walkable(check_tile):
				if _invalid_reason == "":
					_invalid_reason = "Blocked terrain"
				tile_invalid = true
			elif _has_building_at_tile(check_tile):
				if _invalid_reason == "":
					_invalid_reason = "Overlaps building"
				tile_invalid = true
			if tile_invalid:
				_invalid_tiles.append(check_tile)

	_mark_wildlife_conflicts(tile_origin, footprint)
	_mark_owned_clearance_conflicts(tile_origin, footprint, player_owner)
	return _invalid_tiles.is_empty()


## G1: a footprint over an animal or carcass with food left would bury it (and
## any villager working it) inside the walls. The footprint is fully visible
## here, so this reads nothing hidden.
func _mark_wildlife_conflicts(origin: Vector2i, footprint: Vector2i) -> void:
	var game_map: Node = get_parent()
	if game_map == null or not game_map.has_method("get_wildlife_nodes"):
		return
	var area := Rect2i(origin, footprint)
	for animal: Node2D in game_map.call("get_wildlife_nodes", ""):
		if not is_instance_valid(animal):
			continue
		var tile: Vector2i = _world_to_tile(animal.global_position)
		if not area.has_point(tile):
			continue
		if _invalid_reason == "":
			_invalid_reason = "Animal in the way"
		if tile not in _invalid_tiles:
			_invalid_tiles.append(tile)


func _mark_owned_clearance_conflicts(origin: Vector2i, footprint: Vector2i, owner: int) -> void:
	var map_node: Node = get_parent()
	if map_node == null or not is_inside_tree():
		return
	var candidate := Rect2i(origin, footprint)
	for node: Node in get_tree().get_nodes_in_group("buildings"):
		if not (node is BuildingBase) or not map_node.is_ancestor_of(node):
			continue
		var building := node as BuildingBase
		if building.player_owner != owner or building.state == BuildingBase.State.DESTROYED:
			continue
		# Owned locations are already known. No enemy or hidden terrain is read.
		var occupied := Rect2i(_world_to_tile(building.global_position), building.footprint)
		var protected_ground := occupied.grow(BuildingData.BUILDING_CLEARANCE_TILES)
		if not candidate.intersects(protected_ground):
			continue
		if _invalid_reason == "":
			_invalid_reason = CLEARANCE_INVALID_REASON
		for dx: int in footprint.x:
			for dy: int in footprint.y:
				var tile: Vector2i = origin + Vector2i(dx, dy)
				if protected_ground.has_point(tile) and tile not in _invalid_tiles:
					_invalid_tiles.append(tile)
					if not occupied.has_point(tile):
						_clearance_tiles.append(tile)


func _has_building_at_tile(tile_pos: Vector2i) -> bool:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space == null:
		return false
	var query := PhysicsPointQueryParameters2D.new()
	query.position = _tile_to_world(tile_pos)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.collision_mask = 0xFFFFFFFF
	var results: Array[Dictionary] = space.intersect_point(query, 8)
	for result in results:
		var collider: Variant = result.get("collider")
		if collider is BuildingBase and collider != self:
			return true
	return false


func _tile_to_world(tile_pos: Vector2i) -> Vector2:
	var game_map := get_parent()
	if game_map != null and game_map.has_method("tile_to_world"):
		return game_map.call("tile_to_world", tile_pos)
	if _terrain_layer:
		return _terrain_layer.map_to_local(tile_pos)
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	return Vector2((tile_pos.x - tile_pos.y) * half_w, (tile_pos.x + tile_pos.y) * half_h)


func _footprint_world_polygon(origin: Vector2i, footprint: Vector2i) -> PackedVector2Array:
	# Derive all corners from the terrain's real basis, including its layout and
	# half-cell origin. The same polygon serves drawing and assisted-placement bounds.
	var center: Vector2 = _tile_to_world(origin)
	var axis_x: Vector2 = _tile_to_world(origin + Vector2i(1, 0)) - center
	var axis_y: Vector2 = _tile_to_world(origin + Vector2i(0, 1)) - center
	var first: Vector2 = center - (axis_x + axis_y) * 0.5
	return PackedVector2Array([first, first + axis_x * footprint.x, first + axis_x * footprint.x + axis_y * footprint.y, first + axis_y * footprint.y])


func _footprint_local_polygon(origin: Vector2i, footprint: Vector2i) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point: Vector2 in _footprint_world_polygon(origin, footprint):
		points.append(to_local(point))
	return points


func _draw_polygon_edges(points: PackedVector2Array, color: Color, width: float, dashed: bool = false) -> void:
	for i: int in points.size():
		if dashed:
			draw_dashed_line(points[i], points[(i + 1) % points.size()], color, width, width * 3.0)
		else:
			draw_line(points[i], points[(i + 1) % points.size()], color, width, true)


func _draw() -> void:
	if not active:
		return
	var origin_tile: Vector2i = _get_ghost_tile()
	var pixel: float = 1.0 / maxf(0.01, get_global_transform_with_canvas().x.length())
	# Mark collision cells within the proposed footprint only. Drawing entire
	# neighboring clearance rings made the candidate boundary ambiguous.
	for dx: int in current_footprint.x:
		for dy: int in current_footprint.y:
			var tile: Vector2i = origin_tile + Vector2i(dx, dy)
			var points: PackedVector2Array = _footprint_local_polygon(tile, Vector2i.ONE)
			var invalid: bool = tile in _invalid_tiles
			var clearance: bool = tile in _clearance_tiles
			var color: Color = FOOTPRINT_VALID if not invalid else (FOOTPRINT_GOLD if clearance else FOOTPRINT_BLOCKED)
			draw_colored_polygon(points, Color(color, 0.18 if invalid else (0.20 if is_valid_placement else 0.08)))
			_draw_polygon_edges(points, Color(color, 0.88 if invalid else 0.50), (1.4 if invalid else 0.75) * pixel, clearance)
			if invalid:
				var center: Vector2 = to_local(_tile_to_world(tile))
				# A double bar means reserved path spacing; an X means blocked
				# ground. Both remain readable without interpreting tint alone.
				if clearance:
					for y: float in [-2.5, 2.5]:
						draw_line(center + Vector2(-5.0, y) * pixel, center + Vector2(5.0, y) * pixel, FOOTPRINT_INK, 2.0 * pixel, true)
				else:
					draw_line(center + Vector2(-5, -5) * pixel, center + Vector2(5, 5) * pixel, FOOTPRINT_INK, 2.0 * pixel, true)
					draw_line(center + Vector2(-5, 5) * pixel, center + Vector2(5, -5) * pixel, FOOTPRINT_INK, 2.0 * pixel, true)
	var boundary: PackedVector2Array = _footprint_local_polygon(origin_tile, current_footprint)
	_draw_polygon_edges(boundary, FOOTPRINT_VALID if is_valid_placement else FOOTPRINT_BLOCKED, 2.2 * pixel)
	var bounds := Rect2(boundary[0], Vector2.ZERO)
	for point: Vector2 in boundary:
		bounds = bounds.expand(point)
	var center: Vector2 = bounds.get_center()
	var font: Font = KingdomTheme.FONT_MEDIUM
	var font_size: int = maxi(1, roundi(14.0 * pixel))
	var name_text: String = BuildingData.get_building_name(current_building_type)
	var label_y: float = bounds.position.y - 10.0 * pixel
	if _ghost_sprite != null:
		label_y = minf(label_y, (_ghost_sprite.transform * _ghost_art_rect).position.y - 10.0 * pixel)
	_draw_preview_label(font, font_size, name_text, Vector2(center.x, label_y), FOOTPRINT_INK, pixel)


func _draw_preview_label(font: Font, font_size: int, text: String, anchor: Vector2, color: Color, pixel: float) -> void:
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var position: Vector2 = anchor - Vector2(text_size.x * 0.5, 0.0)
	draw_string_outline(font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, maxi(1, roundi(3.0 * pixel)), Color("1d302c"))
	draw_string(font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
