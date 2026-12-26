class_name FieldMinimap
extends DeckPanel
## The whole field, small, turned like the field itself: up here is up on the
## screen. A tap looks there, or at the mark beside it. With the Scout or soldiers you
## have just picked in hand it means what a tap at that place means: they go there, and
## the edge is bright. A short stroke up or down is for them, too: attack, or run
## there. Any other drag takes the camera along. Nobody is picked here. Terrain and dots
## are drawn once a second from what the match hands over; only the camera's outline and
## the flash of an attack are drawn in between.

const LOOK := &"field:look"
const TILES := Vector2(MapData.MAP_WIDTH, MapData.MAP_HEIGHT)
## The ground beside the diamond is the field's, so it reaches hardly past itself. But a
## thumb that slips off its edge still means it, unless it lands on an enemy.
const REACH := 2.0
const SLIP_REACH := 10.0
## Touches go to the diamond, cut into bands this high.
const BAND := 4.0
## Half the height of what lies between its right corner and the edge of the screen.
const CORNER := 14.0
const NO_FINGER := -1
## A tap this near to a town, a shrine, the Sacred Site, an attack or a fight means it.
const MARK_REACH := 16.0
## Sent soldiers mean a shrine from farther away: it lies close to the Sacred Site, and a
## thumb hides both. Until the Site matters, that must be hit itself.
const SHRINE_REACH := 24.0
## A tap that sends people means a town, or a Camp of theirs, only from this near: a place
## beside it is one to stand at. And only right on it a mark where they are already, in
## tiles.
const TOWN_REACH := 8.0
const ON_MARK := 5.0
const THERE_TILES := 8.0
## A finger that moves less still taps.
const DRAG_START := 6.0
## With nobody in hand a finger that rests so long only looks. Until then a button for the
## other thumb may still come, or a stroke for those who have just been sent.
const REST_MSEC := 250
## A second tap this near to the one before is on the same place.
const SAME_PLACE := 20.0
## Where somebody was sent a small flag stands so long.
const FLAG_SECONDS := 2.5
const MINE := Color("7be0ff")
const PICKED := Color.WHITE
const ENEMY := Color("ff6a4d")
const FLASH_MSEC := 80
## While they fight behind it, or enemies come, the ground on it is hardly there and the
## dots stay. It comes back when nobody has been there for so long.
const VEIL := 0.3
const VEIL_SECONDS := 0.25
const VEIL_KEEP_MSEC := 1200
const PALETTE := preload("res://scripts/ui/minimap_palette.gd")

## Where tile (0, 0) lies in the world.
var origin := Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT) * 0.5
## (stroke) -> TapRules.Order: what this stroke would do with the people in hand.
var pulled_by: Callable = Callable()
## () -> Vector2: where most of the picked soldiers stand, INF without any.
var hand_at: Callable = Callable()
## () -> bool: the Scout alone is in hand, who also rides to places beside a shrine.
var sends_scout: Callable = Callable()
## (point of the screen) -> bool: an enemy who can be hit is there.
var enemy_at: Callable = Callable()

var _finger: int = NO_FINGER
var _down_at := Vector2.ZERO
var _point := Vector2.ZERO
var _dragging: bool = false
var _stroke := PullRules.new()
## This finger may still turn out to be a stroke: until then the view waits.
var _may_pull: bool = false
## Nobody knows yet that it came down.
var _is_late: bool = false
var _pressed_msec: int = 0
## What it does if it lifts now: the plate beside the map says so.
var _pulled: TapRules.Order = TapRules.Order.NONE
var _bands: Array[Rect2] = []
## The same with SLIP_REACH.
var _wide_bands: Array[Rect2] = []
var _colors := PackedInt32Array()
var _texture: ImageTexture
## [place on the field, radius, color, square] in drawing order.
var _dots: Array[Array] = []
## [place on the field, how full] of each shrine.
var _fills: Array[Vector2] = []
var _overlay: Control
var _view: Rect2
var _alarms: Array = []
var _fights: Array = []
## Their Town Centers and their Camps one has seen.
var _towns: Array = []
var _camps: Array = []
## Places on the field that a tap beside them means, and the Town Centers one sees.
var _marks: Array[Vector2] = []
var _homes: Array[Vector2] = []
## The shrines and the Sacred Site among the marks. It `_sleeps` until a minute before it opens.
var _shrines: Array[Vector2] = []
var _site := Vector2.INF
var _sleeps: bool = false
## Where people were sent last, and until when the flag stands there.
var _flag := Vector2.INF
var _flag_until: int = 0
## A tap sends the people in hand there instead of looking.
var _sends: bool = false
var _next_flash: int = 0
## How much of the ground is drawn, and until when there is a fight behind it.
var _ground: float = 1.0
var _veiled_until: int = 0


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
	_bands = _cut(REACH)
	_wide_bands = _cut(SLIP_REACH)
	# Its right corner is thin, and the enemy's town lies there: from where it is as high
	# as this band to the edge of the screen.
	var corner := Vector2(size.x * (1.0 - CORNER / size.y), size.y * 0.5)
	_bands.append(Rect2(corner.x, corner.y - CORNER, (geo["screen"] as Rect2).end.x - (geo["minimap"] as Rect2).position.x - corner.x, CORNER * 2.0))
	queue_redraw()
	_overlay.queue_redraw()


## The diamond in bands, with `reach` around it.
func _cut(reach: float) -> Array[Rect2]:
	var bands: Array[Rect2] = []
	var y: float = -reach
	# It counts straight out from the slanted edge, so sideways it is more.
	var aside: float = reach * size.length() / size.y
	while y < size.y + reach:
		var middle: float = clampf(y + BAND * 0.5, 0.0, size.y)
		var half: float = minf(size.x * 0.5 * (1.0 - absf(middle / size.y * 2.0 - 1.0)) + aside, size.x * 0.5 + reach)
		bands.append(Rect2(size.x * 0.5 - half, y, half * 2.0, BAND))
		y += BAND
	return bands


func refresh(snapshot: Dictionary) -> void:
	var field: Dictionary = snapshot.get("field", {})
	_alarms = field.get("alarms", [])
	_fights = field.get("fights", [])
	_towns = field.get("towns", [])
	_camps = field.get("camps", [])
	_sleeps = float(field.get("sacred", {}).get("wake_remaining", 0.0)) > SacredChip.NEAR_SECONDS
	if field.get("behind_map", false):
		_veiled_until = Time.get_ticks_msec() + VEIL_KEEP_MSEC
	if _sends != field.get("sends", false):
		_sends = not _sends
		queue_redraw()


## True where the map takes a drop: the diamond and, with no enemy there, a little
## around it. That lands on its edge.
func is_inside(screen_pos: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	var half: Vector2 = size * 0.5
	var from: Vector2 = (screen_pos - global_position - half).abs()
	var outside: float = maxf((from.x / half.x + from.y / half.y - 1.0) * half.x * half.y / half.length(), maxf(from.x - half.x, from.y - half.y))
	return outside <= REACH or outside <= SLIP_REACH and not _is_enemy_at(screen_pos)


## A man whose middle is at this point of the screen stands behind the diamond.
func hides(screen_pos: Vector2) -> bool:
	return is_visible_in_tree() and _is_in(_wide_bands, screen_pos - global_position)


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
	return _is_in(_bands, point) or _is_in(_wide_bands, point) and not _is_enemy_at(global_position + point)


func _is_enemy_at(screen_pos: Vector2) -> bool:
	return enemy_at.is_valid() and bool(enemy_at.call(screen_pos))


static func _is_in(bands: Array[Rect2], point: Vector2) -> bool:
	return bands.any(func(band: Rect2) -> bool: return band.has_point(point))


func takes(point: Vector2) -> bool:
	return is_visible_in_tree() and _has_point(point - global_position)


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
			_point = touch.position
			_dragging = false
			_pressed_msec = Time.get_ticks_msec()
			_stroke.press(touch.position, _pressed_msec)
			_is_late = true
			_may_pull = [PullRules.Stroke.DOWN, PullRules.Stroke.UP].any(func(stroke: PullRules.Stroke) -> bool: return _pull_of(stroke) != TapRules.Order.NONE)
		elif not touch.pressed and touch.index == _finger:
			if touch.canceled:
				cancel_presses()
				return
			if touch.position != _point and touch.position.distance_to(_down_at) >= DRAG_START:
				_move(touch.position)
			_lift()
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index == _finger:
		_move((event as InputEventScreenDrag).position)


func _move(point: Vector2) -> void:
	_point = point
	_stroke.move(point, Time.get_ticks_msec())
	_read()
	if _dragging:
		_look(&"drag_move", point)


## A stroke that is too slow, too long or goes aside looks round after all.
func _read() -> void:
	var stroke: PullRules.Stroke = _stroke.read_small(Time.get_ticks_msec()) if _may_pull else PullRules.Stroke.LOOK
	var pulled: TapRules.Order = _pull_of(stroke)
	_may_pull = stroke == PullRules.Stroke.TAP or pulled != TapRules.Order.NONE
	_dragging = _dragging or not _may_pull and _point.distance_to(_down_at) >= DRAG_START
	_is_late = _is_late and not _dragging
	if pulled != _pulled:
		_pulled = pulled
		_overlay.queue_redraw()


func _lift() -> void:
	_finger = NO_FINGER
	var pulled: TapRules.Order = _pulled
	_pulled = TapRules.Order.NONE
	_overlay.queue_redraw()
	if pulled != TapRules.Order.NONE:
		_tell(&"pull_up" if pulled in [TapRules.Order.NEXT, TapRules.Order.STORM] else &"pull_down")
	elif not _dragging:
		_press_late()
		_tell(&"tap")


func _press_late() -> void:
	if _is_late:
		_is_late = false
		_tell(&"down")


func _pull_of(stroke: PullRules.Stroke) -> TapRules.Order:
	return pulled_by.call(stroke) if pulled_by.is_valid() and stroke in [PullRules.Stroke.UP, PullRules.Stroke.DOWN] else TapRules.Order.NONE


func cancel_presses() -> void:
	super()
	_finger = NO_FINGER
	_dragging = false
	if _pulled != TapRules.Order.NONE:
		_pulled = TapRules.Order.NONE
		_overlay.queue_redraw()


## A finger lies on it.
func is_touched() -> bool:
	return _finger != NO_FINGER


## The word on the plate beside the map, "" without one.
func plate_shown() -> String:
	return OrderMarks.PLATE_WORDS.get(_pulled, "")


## The nearest mark, or the point itself where there is none.
func _mark_near(point: Vector2) -> Vector2:
	return _nearest(point, _marks + _homes + _towns + _alarms + _fights, func(_place: Vector2) -> float: return MARK_REACH)


## The same for people who are sent there.
func _goal_near(point: Vector2) -> Vector2:
	var hand: Vector2 = hand_at.call() if hand_at.is_valid() else Vector2.INF
	var towns: Array = _homes + _towns + _camps
	var soldiers: bool = not (sends_scout.is_valid() and bool(sends_scout.call()))
	return _nearest(point, _marks + towns + _alarms + _fights, func(place: Vector2) -> float:
		if hand.is_finite() and FieldOrders.tiles_between(place, hand) <= THERE_TILES:
			return ON_MARK
		if soldiers and place in _shrines:
			return SHRINE_REACH
		if soldiers and _sleeps and place == _site:
			return ON_MARK
		return TOWN_REACH if place in towns and place not in _alarms and place not in _fights else MARK_REACH)


## `reach`: (place) -> from how far a point means it.
func _nearest(point: Vector2, places: Array, reach: Callable) -> Vector2:
	var best: Vector2 = point
	var distance: float = INF
	for place: Vector2 in places:
		var spot: Vector2 = spot_of(place)
		var away: float = spot.distance_to(point)
		if away < distance and away <= float(reach.call(place)):
			distance = away
			best = spot
	return best


## What the finger did where it landed, "at", and when, "pressed": "position" is where that
## looks, "goal" where it sends somebody, "marked" when that is a mark.
func _tell(kind: StringName) -> void:
	var goal: Vector2 = _goal_near(_down_at)
	order.emit(LOOK, {"kind": kind, "position": global_position + _onto_diamond(_mark_near(_down_at)), "goal": global_position + _onto_diamond(goal),
		"at": _down_at, "marked": goal != _down_at, "pressed": _pressed_msec, "count": 1})


## People were sent to this place on the field.
func plant_flag(world: Vector2) -> void:
	_flag = world
	_flag_until = Time.get_ticks_msec() + roundi(FLAG_SECONDS * 1000.0)
	_overlay.queue_redraw()


func is_flag_shown() -> bool:
	return Time.get_ticks_msec() < _flag_until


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
	_homes.clear()
	_shrines.clear()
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
			_shrines.append(shrine.global_position)
			if shrine.fill >= 1.0:
				_fills.append(shrine.global_position)
	_dot(origin + Vector2(0, float(MapData.MAP_HEIGHT * MapData.TILE_HEIGHT) * 0.5), 5.0, PALETTE.SACRED_RING, false)
	_dots.append([_dots[-1][0], 2.5, site_color, false])
	_site = _dots[-1][0]
	_marks.append(_site)
	var picked: Array[Vector2] = []
	for unit: Variant in units:
		if is_instance_valid(unit):
			if unit.is_selected:
				picked.append(unit.global_position)
			elif unit.unit_type == UnitData.UnitType.SCOUT:
				# He rides alone: easy to follow, and no soldier.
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
		_homes.append(building.global_position)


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
		draw_texture(_texture, Vector2.ZERO, Color(1.0, 1.0, 1.0, _ground))
		draw_set_transform_matrix(Transform2D.IDENTITY)
	corners.append(corners[0])
	draw_polyline(corners, KingdomTheme.INK, 4.0, true)
	draw_polyline(corners, OrderMarks.MARCH if _sends else Color(KingdomTheme.PARCHMENT, 0.45), 2.0 if _sends else 1.0, true)
	for dot: Array in _dots:
		var place: Vector2 = spot_of(dot[0])
		var radius: float = dot[1]
		if dot[3]:
			draw_rect(Rect2(place - Vector2.ONE * (radius + 0.75), Vector2.ONE * (radius + 0.75) * 2.0), KingdomTheme.INK)
			draw_rect(Rect2(place - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), dot[2])
		else:
			draw_circle(place, radius + 1.0, KingdomTheme.INK)
			draw_circle(place, radius, dot[2])
	for place: Vector2 in _fills:
		draw_arc(spot_of(place), 5.0, 0.0, TAU, 24, KingdomTheme.INK, 3.5, true)
		draw_arc(spot_of(place), 5.0, 0.0, TAU, 24, KingdomTheme.GOLD, 2.0, true)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var ground: float = VEIL if Time.get_ticks_msec() < _veiled_until and _finger == NO_FINGER else 1.0
	if _ground != ground:
		_ground = ground if GameManager.reduced_motion else move_toward(_ground, ground, delta / maxf(0.01, Engine.time_scale) / VEIL_SECONDS)
		queue_redraw()
	if _may_pull and _finger != NO_FINGER and _point != _down_at:
		_read()
		if _dragging:
			_look(&"drag_move", _point)
	if _finger != NO_FINGER and _point == _down_at and Time.get_ticks_msec() - _pressed_msec >= REST_MSEC:
		_press_late()
	var viewport: Viewport = get_viewport()
	var seen: Rect2 = viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
	var view := Rect2(spot_of(seen.position), Vector2.ZERO).expand(spot_of(seen.end)).intersection(Rect2(Vector2.ZERO, size))
	var now: int = Time.get_ticks_msec()
	var lively: bool = not _alarms.is_empty() or not _fills.is_empty()
	if not view.is_equal_approx(_view) or (now >= _next_flash and (lively or _next_flash > 0)):
		_view = view
		_next_flash = now + FLASH_MSEC if lively else 0
		_overlay.queue_redraw()
	if _flag.is_finite() and now >= _flag_until:
		_flag = Vector2.INF
		_overlay.queue_redraw()


func _draw_overlay() -> void:
	if _view.has_area():
		_overlay.draw_rect(_view, KingdomTheme.INK, false, 3.0)
		_overlay.draw_rect(_view, KingdomTheme.PARCHMENT, false, 1.5)
	var beat: float = 0.6 if GameManager.reduced_flashes or GameManager.reduced_motion else fposmod(float(Time.get_ticks_msec()) / 800.0, 1.0)
	var swell: float = 0.5 if GameManager.reduced_motion else fposmod(float(Time.get_ticks_msec()) / 1600.0, 1.0)
	for full: Vector2 in _fills:
		_overlay.draw_arc(spot_of(full), 6.0 + 5.0 * swell, 0.0, TAU, 24, Color(KingdomTheme.GOLD, 1.0 - swell), 1.5, true)
	for place: Vector2 in _alarms:
		var spot: Vector2 = spot_of(place)
		_overlay.draw_circle(spot, 2.0, ENEMY)
		_overlay.draw_arc(spot, 3.0 + 6.0 * beat, 0.0, TAU, 20, Color(ENEMY, 1.0 - beat * 0.7), 1.5, true)
	if _flag.is_finite():
		_draw_flag(spot_of(_flag))
	if _pulled != TapRules.Order.NONE:
		# In the free corner below: the hand comes from the other side.
		_overlay.draw_set_transform(Vector2(size.x * 0.1, size.y))
		OrderMarks.draw_plate(_overlay, _pulled, 1.0)
		_overlay.draw_set_transform(Vector2.ZERO)


## Its foot stands on the place.
func _draw_flag(foot: Vector2) -> void:
	var cloth := PackedVector2Array([foot + Vector2(0, -17), foot + Vector2(12, -13), foot + Vector2(0, -9)])
	_overlay.draw_line(foot, foot + Vector2(0, -17), KingdomTheme.INK, 4.0)
	_overlay.draw_polyline(PackedVector2Array([cloth[0], cloth[1], cloth[2]]), KingdomTheme.INK, 3.0, true)
	_overlay.draw_colored_polygon(cloth, MINE)
	_overlay.draw_line(foot, foot + Vector2(0, -17), PICKED, 1.5)
