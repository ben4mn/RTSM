class_name FieldMinimap
extends DeckPanel
## The whole field, small, turned like the field itself: up here is up on the
## screen. A tap looks there, or at the mark beside it, a drag takes the camera
## along. Terrain and dots
## are drawn once a second from what the match hands over; only the camera's
## outline and the flash of an attack are drawn in between.

const LOOK := &"field:look"
## The kind of a LOOK that means the Scout whose dot was tapped.
const SCOUT := &"scout"
const TILES := Vector2(MapData.MAP_WIDTH, MapData.MAP_HEIGHT)
## The ground beside the diamond is the field's, so it reaches hardly past itself.
const REACH := 2.0
## What is dragged and let go this near to it lands on its edge.
const DROP_REACH := 6.0
## Touches go to the diamond, cut into bands this high.
const BAND := 4.0
## Half the height of what lies between its right corner and the edge of the screen.
const CORNER := 14.0
const NO_FINGER := -1
## A tap this near to a town, a shrine, the Sacred Site, an attack or a fight means it.
const MARK_REACH := 16.0
## The Scout is meant from this near, unless a mark is nearer or right under the finger.
const SCOUT_REACH := 13.0
const MARK_HIT := 9.0
## A finger that moves less still taps.
const DRAG_START := 6.0
const MINE := Color("7be0ff")
const PICKED := Color.WHITE
const ENEMY := Color("ff6a4d")
const FLASH_MSEC := 80
const PALETTE := preload("res://scripts/ui/minimap_palette.gd")

## Where tile (0, 0) lies in the world.
var origin := Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT) * 0.5

var _finger: int = NO_FINGER
var _down_at := Vector2.ZERO
var _dragging: bool = false
var _bands: Array[Rect2] = []
var _colors := PackedInt32Array()
var _texture: ImageTexture
## [place on the field, radius, color, square] in drawing order.
var _dots: Array[Array] = []
## [place on the field, how full] of each shrine.
var _fills: Array[Array] = []
var _overlay: Control
var _view: Rect2
var _alarms: Array = []
var _fights: Array = []
## Places on the field that a tap beside them means.
var _marks: Array[Vector2] = []
var _scouts: Array[Vector2] = []
## A Scout is in hand: a tap sends him there instead of looking.
var _sends: bool = false
## What lifting the finger where it landed does, &"" when it has looked already.
var _on_lift: StringName = &""
var _next_flash: int = 0


func build() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	accessibility_name = "Map of the field"
	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)


func layout(geo: Dictionary) -> void:
	place(geo["minimap"])
	_overlay.size = size
	_bands.clear()
	var y: float = -REACH
	# REACH counts straight out from the slanted edge, so sideways it is more.
	var aside: float = REACH * size.length() / size.y
	while y < size.y + REACH:
		var middle: float = clampf(y + BAND * 0.5, 0.0, size.y)
		var half: float = minf(size.x * 0.5 * (1.0 - absf(middle / size.y * 2.0 - 1.0)) + aside, size.x * 0.5 + REACH)
		_bands.append(Rect2(size.x * 0.5 - half, y, half * 2.0, BAND))
		y += BAND
	# From its corner to the edge of the screen: the enemy's town lies there.
	var corner := Vector2(size.x, size.y * 0.5)
	_bands.append(Rect2(corner.x, corner.y - CORNER, (geo["screen"] as Rect2).end.x - (geo["minimap"] as Rect2).end.x, CORNER * 2.0))
	queue_redraw()
	_overlay.queue_redraw()


func refresh(snapshot: Dictionary) -> void:
	_alarms = (snapshot.get("field", {}) as Dictionary).get("alarms", [])
	_fights = (snapshot.get("field", {}) as Dictionary).get("fights", [])
	_sends = (snapshot.get("field", {}) as Dictionary).get("scout", false)


## True where the map takes a drop: the diamond and a little around it.
func is_inside(screen_pos: Vector2) -> bool:
	var half: Vector2 = size * 0.5
	var from: Vector2 = (screen_pos - global_position - half).abs()
	var outside: float = (from.x / half.x + from.y / half.y - 1.0) * half.x * half.y / half.length()
	return is_visible_in_tree() and outside <= DROP_REACH and from.x <= half.x + DROP_REACH and from.y <= half.y + DROP_REACH


## The place on the field under a point of the screen, for a drop. Just beside
## the diamond it is the nearest edge, farther away INF.
func world_at(screen_pos: Vector2) -> Vector2:
	return _world(screen_pos) if is_inside(screen_pos) else Vector2.INF


## Where a place on the field lies in the box.
func spot_of(world: Vector2) -> Vector2:
	var rel: Vector2 = world - origin
	return Vector2(rel.x / (TILES.x * MapData.TILE_WIDTH) + 0.5, (rel.y + MapData.TILE_HEIGHT * 0.5) / (TILES.y * MapData.TILE_HEIGHT)) * size


func _world(screen_pos: Vector2) -> Vector2:
	var part: Vector2 = _onto_diamond(screen_pos - global_position) / size
	return origin + Vector2((part.x - 0.5) * TILES.x * MapData.TILE_WIDTH, part.y * TILES.y * MapData.TILE_HEIGHT - MapData.TILE_HEIGHT * 0.5)


func _onto_diamond(point: Vector2) -> Vector2:
	var from_middle: Vector2 = point / size - Vector2(0.5, 0.5)
	return (from_middle * minf(1.0, 0.49 / maxf(0.001, absf(from_middle.x) + absf(from_middle.y))) + Vector2(0.5, 0.5)) * size


func _has_point(point: Vector2) -> bool:
	return _bands.any(func(band: Rect2) -> bool: return band.has_point(point))


func get_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	if is_visible_in_tree():
		for band: Rect2 in _bands:
			bounds.append(Rect2(band.position + global_position, band.size))
	return bounds


# --- Fingers ---

func _gui_input(event: InputEvent) -> void:
	accept_event()
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _finger == NO_FINGER:
			_finger = touch.index
			_down_at = touch.position
			_dragging = false
			_on_lift = &"tap" if _sends else SCOUT if _is_scout_near(touch.position) else &""
			if _on_lift == &"":
				_look(&"down", _mark_near(touch.position))
		elif not touch.pressed and touch.index == _finger:
			_finger = NO_FINGER
			if not _dragging and _on_lift != &"":
				_look(_on_lift, _mark_near(_down_at) if _on_lift == &"tap" else _down_at)
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index == _finger:
		var point: Vector2 = (event as InputEventScreenDrag).position
		_dragging = _dragging or point.distance_to(_down_at) >= DRAG_START
		if _dragging:
			_look(&"drag_move", point)


func cancel_presses() -> void:
	super()
	_finger = NO_FINGER


## The nearest mark, or the point itself where there is none.
func _mark_near(point: Vector2) -> Vector2:
	var best: Vector2 = point
	var distance: float = MARK_REACH
	for place: Vector2 in _marks + _alarms + _fights:
		var spot: Vector2 = spot_of(place)
		if spot.distance_to(point) <= distance:
			distance = spot.distance_to(point)
			best = spot
	return best


func _is_scout_near(point: Vector2) -> bool:
	var nearest: float = _scouts.reduce(func(least: float, place: Vector2) -> float: return minf(least, spot_of(place).distance_to(point)), INF)
	return nearest <= SCOUT_REACH and (_marks + _alarms + _fights).all(func(place: Vector2) -> bool: return spot_of(place).distance_to(point) >= maxf(nearest, MARK_HIT))


## A finger that slides off the diamond keeps leading the camera along its edge.
func _look(kind: StringName, point: Vector2) -> void:
	order.emit(LOOK, {"kind": kind, "position": global_position + _onto_diamond(point), "count": 1})


# --- Drawing ---

## `grid` holds the terrain you know, `fog` the fog of each tile (or nothing).
## Enemies show only on ground you see now.
func show_field(grid: Array, fog: Array, units: Array, enemies: Array, buildings: Array, enemy_buildings: Array, shrines: Array, site_color: Color) -> void:
	if grid.is_empty():
		return
	_paint_terrain(grid, fog)
	_dots.clear()
	_marks.clear()
	_scouts.clear()
	_fills.clear()
	for building: Variant in buildings:
		if is_instance_valid(building):
			_dot(building.global_position, 2.5, MINE, true)
			_mark_town(building)
	for building: Variant in enemy_buildings:
		if is_instance_valid(building) and _sees(fog, building.global_position):
			_dot(building.global_position, 2.5, ENEMY, true)
			_mark_town(building)
	for shrine: Variant in shrines:
		if is_instance_valid(shrine):
			_dot(shrine.global_position, 3.0, _owner_color(shrine), false)
			_marks.append(shrine.global_position)
			_fills.append([shrine.global_position, shrine.fill])
	_dot(origin + Vector2(0, float(MapData.MAP_HEIGHT * MapData.TILE_HEIGHT) * 0.5), 5.0, PALETTE.SACRED_RING, false)
	_dots.append([_dots[-1][0], 2.5, site_color, false])
	_marks.append(_dots[-1][0])
	var picked: Array[Vector2] = []
	for unit: Variant in units:
		if is_instance_valid(unit):
			if unit.unit_type == UnitData.UnitType.SCOUT:
				_scouts.append(unit.global_position)
			if unit.is_selected:
				picked.append(unit.global_position)
			elif unit.unit_type == UnitData.UnitType.SCOUT:
				# He rides about by himself: easy to follow, and no soldier.
				_dot(unit.global_position, 2.0, PICKED, false)
			else:
				_dot(unit.global_position, 1.5, MINE, true)
	for unit: Variant in enemies:
		if is_instance_valid(unit) and _sees(fog, unit.global_position):
			_dot(unit.global_position, 1.5, ENEMY, true)
	for place: Vector2 in picked:
		_dot(place, 2.0, PICKED, true)
	queue_redraw()


func _mark_town(building: BuildingBase) -> void:
	if building.building_type == BuildingData.BuildingType.TOWN_CENTER:
		_marks.append(building.global_position)


static func _owner_color(shrine: Object) -> Color:
	if int(shrine.get("state")) != 2:
		return KingdomTheme.PARCHMENT
	match int(shrine.get("owning_player")):
		0: return MINE
		1: return ENEMY
	return KingdomTheme.PARCHMENT


func _sees(fog: Array, world: Vector2) -> bool:
	if fog.is_empty():
		return true
	var rel: Vector2 = (world - origin) / Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT)
	var tile := Vector2i(roundi(rel.x + rel.y), roundi(rel.y - rel.x))
	return Rect2i(0, 0, MapData.MAP_WIDTH, MapData.MAP_HEIGHT).has_point(tile) and fog[tile.y][tile.x] == MapData.FogState.VISIBLE


func _dot(world: Vector2, radius: float, color: Color, square: bool) -> void:
	_dots.append([world, radius, color, square])


## One table look-up a tile: every color is mixed once.
func _paint_terrain(grid: Array, fog: Array) -> void:
	const KINDS := 16
	if _colors.is_empty():
		_colors.resize(KINDS * 12)
		for index: int in _colors.size():
			var step: int = index / KINDS
			var at := Vector2i(0, step % 2) if step / 2 % 2 == 1 else Vector2i(2, 2 + step % 2)
			_colors[index] = PALETTE.terrain(index % KINDS, step / 4, at.x, at.y).to_abgr32()
	var wide: int = MapData.MAP_WIDTH
	var high: int = MapData.MAP_HEIGHT
	var pixels := PackedInt32Array()
	pixels.resize(wide * high)
	var next: int = 0
	for y: int in high:
		var kinds: Array = grid[y]
		var fogs: Array = fog[y] if not fog.is_empty() else []
		var edge: bool = y == 0 or y == high - 1
		for x: int in wide:
			var state: int = fogs[x] if not fogs.is_empty() else MapData.FogState.VISIBLE
			var rim: int = 1 if edge or x == 0 or x == wide - 1 else 0
			pixels[next] = _colors[(state * 4 + rim * 2 + (x + y) % 2) * KINDS + int(kinds[x])]
			next += 1
	var image := Image.create_from_data(wide, high, false, Image.FORMAT_RGBA8, pixels.to_byte_array())
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
	else:
		_texture.update(image)


func _draw() -> void:
	var corners := PackedVector2Array([Vector2(size.x * 0.5, 0), Vector2(size.x, size.y * 0.5), Vector2(size.x * 0.5, size.y), Vector2(0, size.y * 0.5)])
	if _texture == null:
		draw_colored_polygon(corners, KingdomTheme.INK_PANEL)
	else:
		var across := Vector2(size.x / TILES.x, size.y / TILES.y) * 0.5
		draw_set_transform_matrix(Transform2D(across, Vector2(-across.x, across.y), Vector2(size.x * 0.5, 0)))
		draw_texture(_texture, Vector2.ZERO)
		draw_set_transform_matrix(Transform2D.IDENTITY)
	corners.append(corners[0])
	draw_polyline(corners, KingdomTheme.INK, 4.0, true)
	draw_polyline(corners, Color(KingdomTheme.PARCHMENT, 0.45), 1.0, true)
	for dot: Array in _dots:
		var place: Vector2 = spot_of(dot[0])
		var radius: float = dot[1]
		if dot[3]:
			draw_rect(Rect2(place - Vector2.ONE * (radius + 0.75), Vector2.ONE * (radius + 0.75) * 2.0), KingdomTheme.INK)
			draw_rect(Rect2(place - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), dot[2])
		else:
			draw_circle(place, radius + 1.0, KingdomTheme.INK)
			draw_circle(place, radius, dot[2])
	for entry: Array in _fills:
		draw_arc(spot_of(entry[0]), 5.0, 0.0, TAU, 24, KingdomTheme.INK, 3.5, true)
		draw_arc(spot_of(entry[0]), 5.0, -PI * 0.5, -PI * 0.5 + TAU * float(entry[1]), 24, KingdomTheme.GOLD, 2.0, true)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var viewport: Viewport = get_viewport()
	var seen: Rect2 = viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
	var view := Rect2(spot_of(seen.position), Vector2.ZERO).expand(spot_of(seen.end)).intersection(Rect2(Vector2.ZERO, size))
	var now: int = Time.get_ticks_msec()
	var lively: bool = not _alarms.is_empty() or _fills.any(_is_full)
	if not view.is_equal_approx(_view) or (now >= _next_flash and (lively or _next_flash > 0)):
		_view = view
		_next_flash = now + FLASH_MSEC if lively else 0
		_overlay.queue_redraw()


static func _is_full(entry: Array) -> bool:
	return entry[1] >= 1.0


func _draw_overlay() -> void:
	if _view.has_area():
		_overlay.draw_rect(_view, KingdomTheme.INK, false, 3.0)
		_overlay.draw_rect(_view, KingdomTheme.PARCHMENT, false, 1.5)
	var beat: float = 0.6 if GameManager.reduced_flashes or GameManager.reduced_motion else fposmod(float(Time.get_ticks_msec()) / 800.0, 1.0)
	var swell: float = 0.5 if GameManager.reduced_motion else fposmod(float(Time.get_ticks_msec()) / 1600.0, 1.0)
	for entry: Array in _fills.filter(_is_full):
		_overlay.draw_arc(spot_of(entry[0]), 6.0 + 5.0 * swell, 0.0, TAU, 24, Color(KingdomTheme.GOLD, 1.0 - swell), 1.5, true)
	for place: Vector2 in _alarms:
		var spot: Vector2 = spot_of(place)
		_overlay.draw_circle(spot, 2.0, ENEMY)
		_overlay.draw_arc(spot, 3.0 + 6.0 * beat, 0.0, TAU, 20, Color(ENEMY, 1.0 - beat * 0.7), 1.5, true)
