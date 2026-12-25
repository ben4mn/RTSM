class_name LookRules
extends RefCounted
## Where the view goes when a button leads somewhere: which town, which of the
## picked, and how a place comes to stand in the free part of the screen.
## It moves the camera and nothing else.

## How long after a hit a town still counts as attacked.
const HIT_SECONDS := 10.0
## A hit farther away than this is no attack on a town, in tiles.
const TOWN_TILES := FieldOrders.TOWN_TILES
## A group of soldiers fits into two by two of these squares.
const GROUP_CELL := 240.0
## Soldiers this near to where the view goes are the ones it goes along with.
const SAME_GROUP_TILES := 10.0
## Of the height of the screen: men this near to the middle stand in it. The
## view stays, and a finger on its way to the map meets what it saw.
const MIDDLE_SHARE := 0.2
## A place this close to the edge of the free part is not yet seen well.
const EDGE := 16.0
## The view leaves up to this share of the free part more room on one side of them: where
## enemies this near stand, in tiles, else where they go. From there comes what one has
## to see, and it is mostly the side of the small map.
const AHEAD_SHARE := 0.15
const AHEAD_TILES := 16.0

var main: Node2D
var deck: ControlDeck
## Town Center instance id -> when something near it was last hit.
var _hit_at: Dictionary[int, float] = {}
## What moved the view last: a button, or the player himself, and when.
var _led: int = 0
var _moves: int = 0
var _by_hand_at: int = -100000


func setup(for_main: Node2D, for_deck: ControlDeck) -> void:
	main = for_main
	deck = for_deck


## The town See town leads to: an attacked one you do not see, else the next one
## while you look at a town, else the capital. Null without any.
func town_to_show() -> BuildingBase:
	var towns: Array[BuildingBase] = towns()
	if towns.is_empty():
		return null
	var attacked: BuildingBase = _attacked_out_of_view(towns)
	if attacked != null:
		return attacked
	var looked_at: int = -1
	for index: int in towns.size():
		if is_seen(towns[index].global_position) and (looked_at < 0 or _from_focus(towns[index]) < _from_focus(towns[looked_at])):
			looked_at = index
	return towns[(looked_at + 1) % towns.size()]


func _from_focus(town: BuildingBase) -> float:
	return town.global_position.distance_squared_to(focus())


## To the picked soldiers, and along with them.
func show_soldiers(units: Array[UnitBase]) -> void:
	if units.is_empty():
		return
	var place: Vector2 = thickest(units)
	var spot: Vector2 = main.get_viewport().get_canvas_transform() * place
	var free: Rect2 = free_part()
	if not free.has_point(spot) or spot.distance_to(free.get_center()) > main.get_viewport().get_visible_rect().size.y * MIDDLE_SHARE:
		show(place + ahead_of(units, place))
	go_along(units.filter(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, place) <= SAME_GROUP_TILES))


func go_along(units: Array[UnitBase]) -> void:
	main.game_map.follow(units, _aside() if units.is_empty() else _aside() - ahead_of(units, thickest(units)))


## How far the middle of the view lies ahead of soldiers who stand at `place`.
func ahead_of(units: Array[UnitBase], place: Vector2) -> Vector2:
	var goals := PackedVector2Array()
	for enemy: UnitBase in main.game_map.get_visible_enemy_units_for_player(0):
		if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.damage > 0.0 and not enemy is Villager \
				and FieldOrders.tiles_between(enemy.global_position, place) <= AHEAD_TILES:
			goals.append(enemy.global_position)
	if goals.is_empty():
		for unit: UnitBase in units:
			if unit.current_state == UnitBase.State.MOVING:
				goals.append(unit.move_target)
	if goals.is_empty():
		return Vector2.ZERO
	var middle := Vector2.ZERO
	for goal: Vector2 in goals:
		middle += goal / goals.size()
	var most: Vector2 = free_part().size * AHEAD_SHARE / main.game_map.camera.zoom.x
	return ((middle - place) * 0.5).clamp(-most, most)


## Every jump of the view goes through here: `place` comes to stand in the
## middle of what the buttons leave free. `by_hand`: the player chose the place.
func show(place: Vector2, by_hand: bool = false) -> void:
	var map: Node2D = main.game_map
	note_moves()
	map.note_camera_interaction()
	if not by_hand:
		_led = map.get_camera_interaction_revision()
	note_moves()
	map.camera.position = place - _aside()
	map._clamp_camera()
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()


## Called often: whether a finger has moved the view since the last time.
func note_moves() -> void:
	var moves: int = main.game_map.get_camera_interaction_revision()
	if moves != _moves and moves != _led:
		_by_hand_at = Time.get_ticks_msec()
	_moves = moves


## The player has moved the view here himself, this short a time ago.
func came_by_hand(msec: int) -> bool:
	note_moves()
	return _moves != _led and Time.get_ticks_msec() - _by_hand_at < msec


func is_at_home(place: Vector2) -> bool:
	return towns().any(func(town: BuildingBase) -> bool: return FieldOrders.tiles_between(town.global_position, place) <= FieldOrders.TOWN_FIGHT_TILES)


## The place in the middle of the free part now.
func focus() -> Vector2:
	return main.game_map.camera.position + _aside()


## From the middle of the screen to the middle of the free part, in the world.
func _aside() -> Vector2:
	return (free_part().get_center() - main.get_viewport().get_visible_rect().get_center()) / main.game_map.camera.zoom.x


## The largest part of the screen between the pads, below the notices and above
## the line, on which nothing of an open bar stands.
func free_part() -> Rect2:
	var free: Rect2 = _between_pads()
	var plans: Rect2 = _above_bar()
	if not plans.has_area() or not plans.intersects(free):
		return free
	var beside := Rect2(free.position, Vector2(maxf(1.0, plans.position.x - free.position.x), free.size.y))
	var over := Rect2(free.position, Vector2(free.size.x, maxf(1.0, plans.position.y - free.position.y)))
	return beside if beside.get_area() >= over.get_area() else over


## The plans of the next age stand above the upgrades, beside the line.
func _above_bar() -> Rect2:
	return Rect2() if deck.bar_name == &"" else (deck.panel(deck.bar_name) as DeckBar).above


## The left pad counts while it is empty too.
func _between_pads() -> Rect2:
	var geo: Dictionary = deck.geometry
	if geo.is_empty():
		return main.get_viewport().get_visible_rect()
	var left: float = (geo["squad"] as Rect2).end.x
	var right: float = minf((geo["pad"] as Rect2).position.x, (geo["minimap"] as Rect2).position.x)
	var top: float = (geo["notices"] as Rect2).end.y
	var line: Rect2 = geo["line"] if deck.bar_name == &"" else (deck.panel(deck.bar_name) as DeckBar).line_rect
	return Rect2(left, top, right - left, maxf(1.0, line.position.y - top))


## What the buttons leave of the screen: this without `covers()`. More than the
## free part, which lies between the pads from top to bottom.
func field() -> Rect2:
	var geo: Dictionary = deck.geometry
	var free: Rect2 = _between_pads()
	if geo.is_empty():
		return free
	var safe: Rect2 = geo["safe"]
	return Rect2(safe.position.x, free.position.y, safe.size.x, free.size.y)


## The pads, the small map and what stands above an open bar.
func covers() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for name: String in ["squad", "pad", "minimap"]:
		if deck.geometry.has(name):
			rects.append(deck.geometry[name])
	if _above_bar().has_area():
		rects.append(_above_bar())
	return rects


static func is_clear(point: Vector2, inside: Rect2, covered: Array[Rect2]) -> bool:
	return inside.has_point(point) and not covered.any(func(rect: Rect2) -> bool: return rect.has_point(point))


## The shortest way for `rect` to a place inside `inside` that is not `covered`,
## or nothing when there is none.
static func shortest_way_out(rect: Rect2, inside: Rect2, covered: Array[Rect2]) -> Vector2:
	var least: Vector2 = inside.position - rect.position
	var most: Vector2 = inside.end - rect.end
	if least.x > most.x or least.y > most.y:
		return Vector2.ZERO
	var across: Array[float] = [clampf(0.0, least.x, most.x)]
	var along: Array[float] = [clampf(0.0, least.y, most.y)]
	for cover: Rect2 in covered:
		across.append_array([cover.position.x - rect.end.x, cover.end.x - rect.position.x])
		along.append_array([cover.position.y - rect.end.y, cover.end.y - rect.position.y])
	var best := Vector2.INF
	for x: float in across:
		for y: float in along:
			var way := Vector2(x, y)
			if x >= least.x and x <= most.x and y >= least.y and y <= most.y and way.length_squared() < best.length_squared() \
					and not covered.any(func(cover: Rect2) -> bool: return Rect2(rect.position + way, rect.size).grow(-0.01).intersects(cover)):
				best = way
	return best if best.is_finite() else Vector2.ZERO


func is_seen(place: Vector2) -> bool:
	return free_part().grow(-EDGE).has_point(main.get_viewport().get_canvas_transform() * place)


func note_attack(place: Vector2) -> void:
	var nearest: BuildingBase = null
	for town: BuildingBase in towns():
		if nearest == null or town.global_position.distance_squared_to(place) < nearest.global_position.distance_squared_to(place):
			nearest = town
	if nearest != null and FieldOrders.tiles_between(nearest.global_position, place) <= TOWN_TILES:
		_hit_at[nearest.get_instance_id()] = GameManager.game_time


## The middle of the fullest part of the field, so that two armies far apart
## never lead to the empty ground between them. Every two by two squares are
## tried, so a group is never cut at the edge of one.
static func thickest(units: Array[UnitBase]) -> Vector2:
	var blocks: Dictionary[Vector2i, Array] = {}
	var best: Array = [0, Vector2.ZERO]
	for unit: UnitBase in units:
		var cell := Vector2i((unit.global_position / GROUP_CELL).floor())
		for corner: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i.ONE]:
			var block: Array = blocks.get_or_add(cell - corner, [0, Vector2.ZERO])
			block[0] += 1
			block[1] += unit.global_position
			if block[0] > best[0]:
				best = block
	return best[1] / float(best[0])


## The capital first, then in the order they were built.
func towns() -> Array[BuildingBase]:
	var towns: Array[BuildingBase] = []
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and entry.state != BuildingBase.State.DESTROYED:
			towns.append(entry)
	return towns


func _attacked_out_of_view(towns: Array[BuildingBase]) -> BuildingBase:
	var found: BuildingBase = null
	var latest: float = GameManager.game_time - HIT_SECONDS
	for town: BuildingBase in towns:
		var hit: float = _hit_at.get(town.get_instance_id(), -INF)
		if hit > latest and not is_seen(town.global_position):
			latest = hit
			found = town
	return found
