class_name BuildSites
extends RefCounted
## Finds good places for buildings. It only reads the match, and only what the
## player can see. A place it offers never lies on a way between a drop-off
## and trees, mines, bushes or fields, and never cuts the ground in two.

const B := BuildingData.BuildingType
const NONE := Vector2i(-1, -1)

## Free tiles between the Town Center and a building: nearest and farthest.
const HOME_GAPS: Dictionary[int, Vector2i] = {
	B.HOUSE: Vector2i(3, 14), B.FARM: Vector2i(1, 9), B.BARRACKS: Vector2i(4, 16), B.ARCHERY_RANGE: Vector2i(4, 16),
	B.STABLE: Vector2i(4, 16), B.SIEGE_WORKSHOP: Vector2i(4, 16), B.BLACKSMITH: Vector2i(4, 14),
	B.RESOURCE_CAMP: Vector2i(3, 14),
}
const MILITARY: Array[int] = [B.BARRACKS, B.ARCHERY_RANGE, B.STABLE, B.SIEGE_WORKSHOP]
## Full checks one tap may cost at most.
const MAX_CHECKS := 1500
## A place on the screen is worth this many tiles: one sees it go up.
const OUT_OF_VIEW := 2.0
## Resources this close to a drop-off keep their way to it free.
const LANE_TILES := 16
const MAX_LANES := 60
const LANE_BUCKET := 2
## The ground around a new building is searched this far for a way round it.
const DETOUR_TILES := 4
## Villagers of one crew work at most this far apart.
const CREW_TILES := 6.0
const CAMP_TILES := 6
## A Camp is worth a tap from here on, and glows from the second number on.
const CAMP_HELPS := 0.85
const CAMP_GLOWS := 0.667
## It glows only when it saves this many tiles too: a third of a short walk is little.
const CAMP_SAVES := 4.0
## The more there is of something, the less a saved step counts: half as much with
## this in the bank as with nothing.
const HALF_AS_MUCH := 100.0
## Where nobody works yet a Camp only serves what lies this far from home.
const NEW_CAMP_WALK := 8.0
## A Camp costs 80 wood: it is worth it beside more than this.
const CAMP_WORTH := 200
## Fewer villagers than this, farther than this from every town, are no reason for one.
const FAR_CREW := 3
const FAR_TILES := 16
## Shorter walks than this many tiles need no Camp.
const CAMP_MIN_WALK := 5.0
## Trees with less than this for each cutter are nearly gone.
const WOOD_LOW := 30
const GROVE_TILES := 5.0
const GROVE_TRIES := 40
## New trees must hold this much for each cutter to be worth the move, and no
## more than the second number for a big crew. One tree holds about 24.
const GROVE_WOOD := 60
const GROVE_ENOUGH := 400
const TILE_WALK := 35.8
## No way counts as longer than this, also without any drop-off.
const LONGEST_WALK := 60.0
## An idle builder may be this many tiles farther away than one who works.
const IDLE_TILES := 8.0

## Nothing chooses its own place this near to enemies one sees, or to a raid that is told.
const SAFE_TILES := 14.0
## A town under attack comes after all the others.
const LAST_CHOICE := 1000.0
## So many match seconds after a source is used up the next Camp is for that kind.
const USED_UP_SECONDS := 30.0
## Of each kind so many groups of trees, mines or bushes are looked at for a new Camp.
const NEW_TRIES := 4
## It has to save this many tiles.
const NEW_SAVES := 3.0

## So long nobody is sent by a tap where an enemy was seen, or past him.
const RISK_SECONDS := 30.0
const RISK_GRID := 3
## A raid on workers calls for a Tower this long, no farther than this from them.
const RAIDED_SECONDS := 90.0
const TOWER_TILES := 6
## A drop-off serves what lies within so many tiles of it.
const SOURCE_TILES := 5
## One that stands this near guards them already.
const TOWER_GUARDS := 9.0
const TOWER_WORDS: Dictionary[String, String] = {"gold": "at the gold mine", "wood": "at the trees", "food": "at the food"}

## What the notice row or the line has just asked a Camp for, or "".
var wish: String = ""
## The very source it was asked for, or null.
var wish_source: WeakRef
## What has just run out, or "", and when.
var used_up: String = ""
var used_up_at: float = 0.0
## Tiles of the enemies one sees and of the raid that is told now.
var threats: Array[Vector2] = []
## The last search near home passed over ground because of them.
var left_out: bool = false

var _main: Node2D
var _map: Node2D
## Online: villager -> [what, where] he was last seen gathering.
var _worked_at: Dictionary[int, Array] = {}
## Where armed enemies were seen, in squares of RISK_GRID tiles -> match time.
var _enemies_at: Dictionary[Vector2i, float] = {}
## Where workers were hit last: {"spot", "resource", "at"}, or {}.
var _raided: Dictionary = {}
var _lanes: Dictionary[Vector2i, bool] = {}
var _lanes_key: Array = []


func _init(main: Node2D) -> void:
	_main = main
	_map = main.game_map


static func footprint_of(type: int) -> Vector2i:
	return BuildingData.get_building_stats(type).get("footprint", Vector2i(2, 2))


## The middle of a footprint whose first tile is `tile`, in world units.
func center_of(type: int, tile: Vector2i) -> Vector2:
	return (_map.tile_to_world(tile) + _map.tile_to_world(tile + footprint_of(type) - Vector2i.ONE)) * 0.5


## The first tile of a footprint whose middle lies at `world`.
func tile_around(type: int, world: Vector2) -> Vector2i:
	return _map.world_to_tile(world - (center_of(type, Vector2i.ZERO) - _map.tile_to_world(Vector2i.ZERO)))


## What the player calls it: the name on its card, or the full one where the
## card has room for half of it only.
func is_legal(type: int, tile: Vector2i) -> bool:
	return _main._building_placement.revalidate_confirmation(type, _map.tile_to_world(tile), 0)


func is_seen(type: int, tile: Vector2i) -> bool:
	return _all_tiles(type, tile, func(each: Vector2i) -> bool: return _map.is_tile_visible_to_player(each))


## Seen once and dark now. Nothing is asked of the ground but its fog, so the
## answer tells nothing about what stands there today.
func is_remembered(type: int, tile: Vector2i) -> bool:
	return not is_legal(type, tile) and _main._building_placement.get_invalid_reason() == BuildingPlacement.FOG_INVALID_REASON \
		and _all_tiles(type, tile, func(each: Vector2i) -> bool: return _map.fog_of_war.is_explored(each))


static func _all_tiles(type: int, tile: Vector2i, test: Callable) -> bool:
	var size: Vector2i = footprint_of(type)
	for index: int in size.x * size.y:
		if not test.call(tile + Vector2i(index % size.x, index / size.x)):
			return false
	return true


## Why the last is_legal() said no, in the player's words.
func why_not(type: int, tile: Vector2i) -> String:
	return explain(_main._building_placement.get_invalid_reason(), type, tile)


func explain(reason: String, type: int, tile: Vector2i) -> String:
	if reason.begins_with("Limit reached"):
		return "You have %d %ss already" % [BuildingData.get_max_count(type), DeckWords.building(type)]
	match reason:
		"Move all tiles into sight":
			return "You cannot see that ground"
		"Out of bounds", "Too close to the shore":
			return "Too close to the water"
		"Animal in the way":
			return "An animal is in the way"
	var near: BuildingBase = _own_building_at(Rect2i(tile, footprint_of(type)).grow(BuildingData.BUILDING_CLEARANCE_TILES))
	if near != null:
		return "Too close to your %s" % DeckWords.building(near.building_type)
	return _what_blocks(Rect2i(tile, footprint_of(type)))


## The legal place nearest to `tile` within `reach` tiles, or NONE. After NONE
## `why_not` explains the wished place itself.
func snap(type: int, tile: Vector2i, reach: int) -> Vector2i:
	if is_legal(type, tile):
		return tile
	for ring: Vector2i in rings(reach):
		if is_legal(type, tile + ring):
			return tile + ring
	is_legal(type, tile)
	return NONE


## Every step up to `reach` tiles away, nearest first.
static func rings(reach: int) -> Array[Vector2i]:
	var steps: Array[Vector2i] = []
	for y: int in range(-reach, reach + 1):
		for x: int in range(-reach, reach + 1):
			if x != 0 or y != 0:
				steps.append(Vector2i(x, y))
	steps.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.length_squared() < b.length_squared())
	return steps


# --- One tap near home ---

## A good place near home, or NONE. `taken` are places already asked for that
## the map does not show yet (online).
func near_home(type: int, taken: Array[Rect2i] = []) -> Vector2i:
	var footprint: Vector2i = footprint_of(type)
	var ranked: Array[Array] = []
	var seen: Dictionary[Vector2i, bool] = {}
	var turn: int = 0
	left_out = false
	var canvas: Transform2D = _map.get_viewport().get_canvas_transform()
	var view: Rect2 = _map.get_viewport().get_visible_rect()
	for anchor: BuildingBase in _anchors(type):
		var home := Rect2i(_map.world_to_tile(anchor.global_position), anchor.footprint)
		var gaps: Vector2i = HOME_GAPS[type]
		var area: Rect2i = home.grow(gaps.y + maxi(footprint.x, footprint.y))
		var later: float = float(turn) * 3.0 + (LAST_CHOICE if is_threatened(home.get_center()) else 0.0)
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				var tile := Vector2i(x, y)
				var gap: int = _gap(home, Rect2i(tile, footprint))
				if gap < gaps.x or gap > gaps.y or seen.has(tile):
					continue
				if is_threatened(tile):
					left_out = true
					continue
				seen[tile] = true
				var score: float = _score(type, home, Rect2i(tile, footprint), gap) + later
				ranked.append([score if view.has_point(canvas * _map.tile_to_world(tile)) else score + OUT_OF_VIEW, tile])
		turn += 1
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	_find_lanes()
	var checks: int = 0
	for entry: Array in ranked:
		var place := Rect2i(entry[1], footprint)
		if _on_a_lane(place) or _hems_in_a_source(place) or taken.any(func(other: Rect2i) -> bool: return other.grow(1).intersects(place)):
			continue
		checks += 1
		if checks > MAX_CHECKS:
			break
		if is_legal(type, place.position) and not cuts_ground(place):
			return place.position
	return NONE


## Lower is better. Everything here is cheap; the full checks follow.
func _score(type: int, home: Rect2i, place: Rect2i, gap: int) -> float:
	var score: float = float(gap)
	if type == B.FARM:
		return score
	var out: Vector2 = Vector2(place.get_center() - home.get_center()).normalized()
	var front: float = out.dot(_toward_enemy(home))
	if type in MILITARY:
		return score * 0.5 + (1.0 - front) * 6.0
	score = absf(score - float(HOME_GAPS[type].x + 1)) + front * 2.0
	if type == B.HOUSE:
		# Houses stand together, so the open ground stays in one piece.
		var nearest: float = 8.0
		for other: BuildingBase in _own_buildings([B.HOUSE]):
			nearest = minf(nearest, Vector2(place.position - _map.world_to_tile(other.global_position)).length())
		score += nearest * 0.6
	return score


## The two starts lie opposite each other, so the middle of the map is the way
## to the enemy. This gives away nothing the player does not know.
func _toward_enemy(home: Rect2i) -> Vector2:
	return (Vector2(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) * 0.5 - Vector2(home.get_center())).normalized()


func _anchors(type: int) -> Array[BuildingBase]:
	var towns: Array[BuildingBase] = _own_buildings([B.TOWN_CENTER], true)
	if type == B.FARM:
		towns.append_array(_own_buildings([B.RESOURCE_CAMP], true))
	return towns.slice(0, 5)


## The best free place where a new building of this kind and one of yours would
## help each other: {"tile", "partner", "helped": the kind that gains}, or {}.
## The nearest to home comes first, never where enemies are near.
func beside_partner(type: int) -> Dictionary:
	var footprint: Vector2i = footprint_of(type)
	var home: Vector2i = _home_tile()
	var ranked: Array[Array] = []
	for partner: BuildingBase in _own_buildings(NeighbourData.partners_of(type)):
		var place: Rect2i = Neighbours.place_of(partner)
		if is_threatened(place.position) or not Neighbours.gains_beside(type, partner):
			continue
		for tile: Vector2i in Neighbours.tiles_beside(place, footprint):
			ranked.append([Vector2(tile - home).length(), tile, partner])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	_find_lanes()
	for entry: Array in ranked:
		var place := Rect2i(entry[1], footprint)
		if not _on_a_lane(place) and not _hems_in_a_source(place) and is_legal(type, place.position) and not cuts_ground(place):
			return {"tile": place.position, "partner": entry[2], "helped": Neighbours.helped_of(type, entry[2].building_type)}
	return {}


## The buildings that one of this kind at `tile` would help or be helped by.
func partners_at(type: int, tile: Vector2i, besides: BuildingBase = null) -> Array[BuildingBase]:
	var place := Rect2i(tile, footprint_of(type))
	return _own_buildings(NeighbourData.partners_of(type)).filter(func(other: BuildingBase) -> bool:
		return other != besides and Neighbours.are_beside(place, Neighbours.place_of(other)))


## The buildings a new one of this kind would help or be helped by, if it stood there.
func partners_for(type: int) -> Array[BuildingBase]:
	return _own_buildings(NeighbourData.partners_of(type)).filter(func(other: BuildingBase) -> bool: return Neighbours.gains_beside(type, other))


## The nearest source of each kind for which a drop-off of this kind at `tile`
## would save a way: kind -> the source.
func sources_at(type: int, tile: Vector2i, besides: BuildingBase = null) -> Dictionary[String, ResourceNode]:
	var found: Dictionary[String, ResourceNode] = {}
	if type not in [B.TOWN_CENTER, B.RESOURCE_CAMP]:
		return found
	var place := Rect2i(tile, footprint_of(type))
	var gaps: Dictionary[String, int] = {}
	var area: Rect2i = place.grow(SOURCE_TILES)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var source: Variant = _map.resource_nodes.get(Vector2i(x, y))
			if not is_instance_valid(source) or int(source.remaining) <= 0 or not BuildingData.is_drop_off_for(type, source.resource_type) or not _map.is_resource_target_visible_to_player(source, 0):
				continue
			var spot := Rect2i(x, y, 1, 1)
			var gap: int = _gap(place, spot)
			if gap < gaps.get(source.resource_type, SOURCE_TILES + 1):
				gaps[source.resource_type] = gap
				found[source.resource_type] = source
	for kind: String in found.keys():
		var spot := Rect2i(_map.world_to_tile(found[kind].global_position), Vector2i.ONE)
		if _own_buildings([B.TOWN_CENTER, B.RESOURCE_CAMP]).any(func(other: BuildingBase) -> bool:
				return other != besides and BuildingData.is_drop_off_for(other.building_type, kind) and _gap(Neighbours.place_of(other), spot) <= gaps[kind]):
			found.erase(kind)
	return found


# --- Ways that stay free ---

func _on_a_lane(place: Rect2i) -> bool:
	for y: int in range(place.position.y, place.end.y):
		for x: int in range(place.position.x, place.end.x):
			if _lanes.has(Vector2i(x, y)):
				return true
	return false


## Mines and bushes are worked from every side, so nothing touches them. A
## tree may: woods are deep and get cut back.
func _hems_in_a_source(place: Rect2i) -> bool:
	var near: Rect2i = place.grow(1)
	for y: int in range(near.position.y, near.end.y):
		for x: int in range(near.position.x, near.end.x):
			var source: Variant = _map.resource_nodes.get(Vector2i(x, y))
			if is_instance_valid(source) and source.resource_type != "wood":
				return true
	return false


## The shortest ways from the drop-offs to what the player sees around them.
func _find_lanes() -> void:
	var depots: Array[BuildingBase] = _own_buildings([B.TOWN_CENTER, B.RESOURCE_CAMP])
	var farms: Array[BuildingBase] = _own_buildings([B.FARM])
	var key: Array = [_map.pathfinding.walkability_revision, depots.size(), farms.size(), int(GameManager.game_time / 5.0)]
	if key == _lanes_key:
		return
	_lanes_key = key
	_lanes.clear()
	var goals: Array[Array] = []
	var seen: Dictionary[Vector3i, bool] = {}
	for tile: Vector2i in _map.resource_nodes:
		var source: Variant = _map.resource_nodes[tile]
		if not is_instance_valid(source) or int(source.remaining) <= 0:
			continue
		for index: int in depots.size():
			var away: int = _gap(Rect2i(_map.world_to_tile(depots[index].global_position), depots[index].footprint), Rect2i(tile, Vector2i.ONE))
			var bucket := Vector3i(tile.x / LANE_BUCKET, tile.y / LANE_BUCKET, index)
			if away <= LANE_TILES and not seen.has(bucket) and _map.is_tile_visible_to_player(tile):
				seen[bucket] = true
				goals.append([away, tile, index])
	for farm: BuildingBase in farms:
		var spot: Vector2i = _map.world_to_tile(farm.global_position)
		goals.append([0, _open_side(Rect2i(spot, farm.footprint), depots), -1])
	goals.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	for goal: Array in goals.slice(0, MAX_LANES):
		var depot: BuildingBase = depots[goal[2]] if goal[2] >= 0 else _nearest(depots, goal[1])
		if depot != null:
			for step: Vector2i in way(goal[1], depot):
				_lanes[step] = true


func _nearest(list: Array[BuildingBase], tile: Vector2i) -> BuildingBase:
	var best: BuildingBase = null
	var best_gap: int = 1 << 20
	for one: BuildingBase in list:
		var gap: int = _gap(Rect2i(_map.world_to_tile(one.global_position), one.footprint), Rect2i(tile, Vector2i.ONE))
		if gap < best_gap:
			best_gap = gap
			best = one
	return best


func _open_side(place: Rect2i, depots: Array[BuildingBase]) -> Vector2i:
	var depot: BuildingBase = _nearest(depots, place.position)
	return _doorstep(place, _map.world_to_tile(depot.global_position) if depot != null else place.position)


## The free tile beside `place` that lies nearest to `from`.
func _doorstep(place: Rect2i, from: Vector2i) -> Vector2i:
	var best: Vector2i = place.position
	var best_away: float = INF
	for tile: Vector2i in _around(place):
		if _map.pathfinding.is_walkable(tile) and Vector2(tile - from).length() < best_away:
			best_away = Vector2(tile - from).length()
			best = tile
	return best


## Tiles from `tile` to the door of `depot`, or empty when there is no way.
func way(tile: Vector2i, depot: BuildingBase) -> Array[Vector2i]:
	return _map.pathfinding.get_tile_path(tile, _doorstep(Rect2i(_map.world_to_tile(depot.global_position), depot.footprint), tile))


static func way_length(steps: Array[Vector2i]) -> float:
	var length: float = 0.0
	for index: int in range(1, steps.size()):
		length += Vector2(steps[index] - steps[index - 1]).length()
	return length


## True when the free tiles around the building would no longer hang together:
## then somebody or something would be shut in behind it.
func cuts_ground(place: Rect2i) -> bool:
	var ring: Array[Vector2i] = _around(place).filter(_map.pathfinding.is_walkable)
	if ring.size() < 2:
		return true
	var field: Rect2i = place.grow(DETOUR_TILES)
	var reached: Dictionary[Vector2i, bool] = {ring[0]: true}
	var frontier: Array[Vector2i] = [ring[0]]
	while not frontier.is_empty():
		var tile: Vector2i = frontier.pop_back()
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = tile + step
			if field.has_point(next) and not place.has_point(next) and not reached.has(next) and _map.pathfinding.is_walkable(next):
				reached[next] = true
				frontier.append(next)
	return ring.any(func(tile: Vector2i) -> bool: return not reached.has(tile))


static func _around(place: Rect2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	var outer: Rect2i = place.grow(1)
	for y: int in range(outer.position.y, outer.end.y):
		for x: int in range(outer.position.x, outer.end.x):
			if not place.has_point(Vector2i(x, y)):
				tiles.append(Vector2i(x, y))
	return tiles


# --- Towers ---

## Workers were hit there.
func note_raid(place: Vector2) -> void:
	for entry: Variant in _main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and entry.global_position == place:
			var job: Dictionary = TouchEconomy.of(_main)._jobs.get(entry.get_instance_id(), {})
			var work: Vector2 = entry.gather_target.global_position if is_instance_valid(entry.gather_target) else entry.get_work_place()
			_raided = {"spot": _map.world_to_tile(work if work != Vector2.INF else place), "resource": job.get("resource", entry.get_economy_task()), "at": GameManager.game_time}
			return


## Where a Watch Tower is needed most, {"tile", "words"}, or {}: beside the workers
## who were raided last, else beside the gold, else beside the crew farthest from
## home. Never where an enemy is in sight, nor where one stands already. With enemies
## before the town it goes there and nowhere else.
func tower_place() -> Dictionary:
	var home: Vector2i = _home_tile()
	if home == NONE:
		return {}
	if is_threatened(home):
		var near: Vector2i = _tower_beside(home, Vector2.ZERO) if not _is_guarded(home) else NONE
		return {"tile": near, "words": "at home"} if near != NONE else {}
	var crews: Array[Dictionary] = crews_at_work()
	var away: Callable = func(crew: Dictionary) -> float: return Vector2(crew["spot"] - home).length()
	crews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["resource"] == "gold" if (a["resource"] == "gold") != (b["resource"] == "gold") else away.call(a) > away.call(b))
	if not _raided.is_empty() and GameManager.game_time - float(_raided["at"]) <= RAIDED_SECONDS:
		crews.push_front(_raided)
	for crew: Dictionary in crews:
		var spot: Vector2i = crew["spot"]
		if _is_guarded(spot):
			continue
		var tile: Vector2i = _tower_beside(spot, Vector2(spot - home).normalized())
		if tile != NONE:
			return {"tile": tile, "words": TOWER_WORDS.get(crew["resource"], "at the workers")}
	return {}


## A Watch Tower stands there already.
func _is_guarded(spot: Vector2i) -> bool:
	return _own_buildings([B.WATCH_TOWER]).any(func(tower: BuildingBase) -> bool: return Vector2(_map.world_to_tile(tower.global_position) - spot).length() <= TOWER_GUARDS)


## `out`: away from home, where they come from.
func _tower_beside(spot: Vector2i, out: Vector2) -> Vector2i:
	var footprint: Vector2i = footprint_of(B.WATCH_TOWER)
	var ranked: Array[Array] = []
	for step: Vector2i in rings(TOWER_TILES):
		var place := Rect2i(spot + step - footprint / 2, footprint)
		if not place.has_point(spot) and not is_threatened(place.position) and not _is_near_site(place):
			ranked.append([Vector2(step).length() - Vector2(step).normalized().dot(out) * TOWER_TILES, place.position])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	for entry: Array in ranked:
		var place := Rect2i(entry[1], footprint)
		if not _hems_in_a_source(place) and is_legal(B.WATCH_TOWER, entry[1]) and not cuts_ground(place):
			return entry[1]
	return NONE


# --- Camps ---

## What one tap on Camp would do now, wherever the player looks:
##   {} there is no place for one    kind: "beside", "move" (the next source, in
##   sight), "walk" (one seen earlier) or "drag" (what is `wish`ed for lies only
##   where it is not safe: the player chooses)    crew: Array[Villager]    resource
##   tile: where the Camp goes, NONE for "walk"    trees: Vector2, where the
##   crew works next    source: that source or its id    old, new: tiles to walk
##   glows: it saves a third of the walk or more
## `lacking`: what orders that wait for their price still need.
## Out of sight it sends a crew only to what the player asked for, or when the wood
## runs out and too few trees are left in sight.
func camp_plan(lacking: Array[String] = []) -> Dictionary:
	var crews: Array[Dictionary] = crews_at_work().filter(func(crew: Dictionary) -> bool: return not _is_stray(crew))
	crews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["crew"] as Array).size() > (b["crew"] as Array).size())
	# First who has no work any more, or soon.
	var needs: Array[String] = _finder().by_need(0)
	var ending: Array[String] = needs.filter(_runs_out)
	var worked: Array = crews.map(func(crew: Dictionary) -> String: return crew["resource"])
	ending.sort_custom(func(a: String, b: String) -> bool:
		return a in worked if (a in worked) != (b in worked) else ResourceManager.get_resource(0, a) < ResourceManager.get_resource(0, b))
	var source: ResourceNode = wish_source.get_ref() as ResourceNode if wish_source != null else null
	if source != null and source.remaining > 0:
		var there: Dictionary = _plan_at(source)
		if not there.is_empty():
			return there
	if wish != "":
		var asked: Dictionary = _plan_asked(wish, crews)
		if not asked.is_empty():
			return asked
		if _finder().known(0, wish).any(func(place: Dictionary) -> bool: return place["what"] == "plant" and place["haul"] >= NEW_CAMP_WALK):
			return {"kind": "drag", "resource": wish, "crew": [], "tile": NONE, "glows": false}
	if used_up != "" and GameManager.game_time - used_up_at < USED_UP_SECONDS:
		var instead: Dictionary = _plan_new(used_up)
		if instead.is_empty():
			instead = _plan_move({"crew": [], "resource": used_up, "spot": _home_tile()}, true, WorkFinder.LONG_HAUL_TILES)
		if not instead.is_empty():
			return instead
	for kind: String in lacking:
		var wanted: Dictionary = _plan_for(kind, crews)
		if not wanted.is_empty():
			return wanted
	for kind: String in ending:
		var next: Dictionary = _plan_move(_crew_of(kind, crews), kind == "wood")
		if next.is_empty() and kind == "wood":
			# Not enough trees anywhere for all of them: one goes to what there is.
			next = _plan_move({"crew": [], "resource": kind, "spot": _home_tile()}, true, INF, true)
		if not next.is_empty():
			return next
	for crew: Dictionary in crews.duplicate():
		var low: int = WOOD_LOW * (crew["crew"] as Array).size()
		if crew["resource"] == "wood" and _wood_near(crew["spot"], CREW_TILES) < low:
			var move: Dictionary = _plan_move(crew, _wood_at_home(crew["spot"]) < low)
			if not move.is_empty():
				return move
			# No Camp beside trees that are nearly gone.
			crews.erase(crew)
	# Then a crew with a long walk, where it saves all of them together the most.
	# What there is least of counts most.
	var left: Dictionary = _left()
	var most: Callable = func(crew: Dictionary) -> float: return _all_walk(crew) / (HALF_AS_MUCH + maxf(0.0, left[crew["resource"]]))
	crews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return most.call(a) > most.call(b))
	var best: Dictionary = {}
	var saves: float = 0.0
	for crew: Dictionary in crews:
		if most.call(crew) <= saves:
			break
		if crew["old"] < CAMP_MIN_WALK or _is_risky(crew["spot"]) or not _is_worth_it(crew):
			continue
		var plan: Dictionary = _plan_beside(crew, crew["spot"], crew["old"])
		var saved: float = 0.0 if plan.is_empty() else (minf(plan["old"], LONGEST_WALK) - plan["new"]) * (crew["crew"] as Array).size() / (HALF_AS_MUCH + maxf(0.0, left[crew["resource"]]))
		if saved > saves:
			saves = saved
			plan["kind"] = "beside"
			best = plan
	if best.get("glows", false) and (best["crew"] as Array).size() > 1:
		return best
	# Else for what will be short, beside its crew or something new near home.
	for kind: String in _by_stock():
		var supplied: bool = _is_supplied(kind)
		for crew: Dictionary in crews:
			if crew["resource"] == kind and crew["old"] >= CAMP_MIN_WALK and not _is_risky(crew["spot"]) and _is_worth_it(crew) \
					and ((crew["crew"] as Array).size() > 1 or not supplied):
				var plan: Dictionary = _plan_beside(crew, crew["spot"], crew["old"])
				if not plan.is_empty():
					plan["kind"] = "beside"
					return plan
		var new_one: Dictionary = {} if supplied else _plan_move({"crew": [], "resource": kind, "spot": _home_tile()}, false, WorkFinder.HAUL_TILES)
		if not new_one.is_empty():
			new_one["glows"] = false
			return new_one
	# Else the best that is left: what is served already comes last.
	for supplied: bool in [false, true]:
		for kind: String in _by_stock():
			if _is_supplied(kind) == supplied:
				var any: Dictionary = _plan_new(kind)
				if not any.is_empty():
					return any
	return {}


## A Camp at the nearest source of this kind in sight near a town that has no
## drop-off and holds enough, or {}: then the way is short everywhere.
func _plan_new(kind: String) -> Dictionary:
	var served: Array[Rect2i] = _drop_offs(kind)
	var open: Array = _in_sight_near_town(kind).filter(func(place: Dictionary) -> bool:
		return not _is_served(Vector2i(place["tile"]), served, int(CAMP_MIN_WALK) - 1) and not _is_risky(Vector2i(place["tile"])))
	open.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["haul"] < b["haul"] if a["haul"] != b["haul"] else a["tile"] < b["tile"])
	var tried: Array[Vector2] = []
	for place: Dictionary in open:
		var tile: Vector2 = place["tile"]
		if tried.any(func(other: Vector2) -> bool: return other.distance_to(tile) <= GROVE_TILES):
			continue
		if tried.size() >= NEW_TRIES:
			break
		tried.append(tile)
		if open.reduce(func(sum: int, other: Dictionary) -> int: return sum + int(other["left"]) if tile.distance_to(other["tile"]) <= GROVE_TILES else sum, 0) <= CAMP_WORTH:
			continue
		var spot := Vector2i(tile)
		var old: float = _walk_to_depot(spot, kind)
		var plan: Dictionary = _plan_beside({"crew": [], "resource": kind}, spot, old) if old >= CAMP_MIN_WALK and is_finite(old) else {}
		if not plan.is_empty() and old - plan["new"] >= NEW_SAVES and not _is_risky(plan["tile"]) and not is_contested(Rect2i(plan["tile"], footprint_of(B.RESOURCE_CAMP))):
			return plan.merged({"kind": "move", "trees": _map.tile_to_world(spot), "source": place["node"], "glows": false}, true)
	return {}


## A Camp at the next source of the kind the player was told to build one for.
func _plan_asked(kind: String, crews: Array[Dictionary]) -> Dictionary:
	var plan: Dictionary = _plan_move(_crew_of(kind, crews), true)
	if plan.is_empty():
		plan = _plan_move(_crew_of(kind, crews), true, INF, true)
	# Not enough anywhere for all of them: one goes to what there is.
	return _plan_move({"crew": [], "resource": kind, "spot": _home_tile()}, true, INF, true) if plan.is_empty() else plan


## Whether the card would be a Camp for this kind if the line asked for one.
func has_camp_for(kind: String) -> bool:
	return not _plan_asked(kind, crews_at_work()).is_empty()


func _in_sight_near_town(kind: String) -> Array:
	return _finder().known(0, kind).filter(func(place: Dictionary) -> bool:
		return place["what"] == "plant" and place["own"] and is_instance_valid(place["node"]) and _is_near_town(Vector2i(place["tile"])))


## Why no Camp finds a place by itself.
func why_no_camp() -> String:
	var seen: bool = false
	var free: bool = false
	for kind: String in WorkFinder.JOBS:
		var served: Array[Rect2i] = _drop_offs(kind)
		for place: Dictionary in _in_sight_near_town(kind):
			seen = true
			if not _is_served(Vector2i(place["tile"]), served, int(CAMP_MIN_WALK) - 1):
				if _is_risky(Vector2i(place["tile"])):
					return "Enemies are too near. Tap a place."
				free = true
	if not seen:
		return "No source in sight near home. Tap a place."
	return "Nothing near needs a Camp. Tap a place." if free else "Every source has a Camp. Tap a place."


## Out there alone, or with one more: he may be on his way through.
func _is_stray(crew: Dictionary) -> bool:
	return (crew["crew"] as Array).size() < FAR_CREW and not _own_buildings([B.TOWN_CENTER], true).is_empty() and not _is_near_town(crew["spot"])


func _is_near_town(tile: Vector2i) -> bool:
	return _own_buildings([B.TOWN_CENTER], true).any(func(town: BuildingBase) -> bool:
		return _gap(Rect2i(_map.world_to_tile(town.global_position), town.footprint), Rect2i(tile, Vector2i.ONE)) <= FAR_TILES)


func _is_worth_it(crew: Dictionary) -> bool:
	return _finder().known(0, crew["resource"]).reduce(func(sum: int, place: Dictionary) -> int:
		return sum + int(place["left"]) if place["what"] == "plant" and place["tile"].distance_to(Vector2(crew["spot"])) <= GROVE_TILES else sum, 0) > CAMP_WORTH


## There is enough of it beside a drop-off, and it does not run out.
func _is_supplied(kind: String) -> bool:
	var served: Array[Rect2i] = _drop_offs(kind)
	return not _runs_out(kind) and _finder().known(0, kind).reduce(func(sum: int, place: Dictionary) -> int:
		return sum + int(place["left"]) if place["what"] == "plant" and (place["haul"] < NEW_CAMP_WALK or _is_served(Vector2i(place["tile"]), served, int(CAMP_MIN_WALK) - 1)) else sum, 0) > CAMP_WORTH


## A Camp beside this source, wherever it is: one villager builds it and stays.
func _plan_at(source: ResourceNode) -> Dictionary:
	var place: Vector2 = source.global_position
	var spot: Vector2i = _map.world_to_tile(place)
	var hands: Array = _nearest_hand(place)
	if hands.is_empty() or _is_risky(spot):
		return {}
	var plan: Dictionary = {"crew": hands, "resource": source.resource_type, "trees": place, "old": INF, "new": 0.0, "glows": false,
		"line": "Camp at the %s" % FreshSite.SOURCE_WORDS[source.kind if source is WildlifeNode else source.resource_type]}
	if not _map.is_resource_target_visible_to_player(source, 0):
		return {} if source is WildlifeNode else plan.merged({"kind": "walk", "tile": NONE, "source": source.get_instance_id()})
	var tile: Vector2i = camp_place(spot)
	return {} if tile == NONE else plan.merged({"kind": "move", "tile": tile, "source": source})


## A Camp for what an order waits for: beside its crew when they walk far, at new
## places when nobody works on it. {} when they are served, or there is nothing.
func _plan_for(kind: String, crews: Array[Dictionary]) -> Dictionary:
	var of_kind: Array = crews.filter(func(crew: Dictionary) -> bool: return crew["resource"] == kind)
	var supplied: bool = _is_supplied(kind)
	for crew: Dictionary in of_kind:
		if crew["old"] >= CAMP_MIN_WALK and not _is_risky(crew["spot"]) and _is_worth_it(crew) and ((crew["crew"] as Array).size() > 1 or not supplied):
			var plan: Dictionary = _plan_beside(crew, crew["spot"], crew["old"])
			if not plan.is_empty():
				plan["kind"] = "beside"
				return plan
	return _plan_move({"crew": [], "resource": kind, "spot": _home_tile()}, false, WorkFinder.LONG_HAUL_TILES) if of_kind.is_empty() and not supplied else {}


## True while this plan can still be carried out as it was shown.
func still_good(plan: Dictionary) -> bool:
	var kind: String = plan.get("kind", "")
	var crew: Array = plan.get("crew", [])
	if kind in ["", "drag"] or not crew.is_empty() and not crew.any(func(one: Variant) -> bool: return is_instance_valid(one)):
		return false
	if kind == "walk":
		return not _is_risky(_map.world_to_tile(plan["trees"]))
	if kind == "move" and (not is_instance_valid(plan["source"]) or int(plan["source"].remaining) <= 0):
		return false
	return not _is_risky(plan["tile"]) and is_legal(B.RESOURCE_CAMP, plan["tile"])


func note_enemies(enemies: Array[UnitBase]) -> void:
	for enemy: UnitBase in enemies:
		_enemies_at[_map.world_to_tile(enemy.global_position) / RISK_GRID] = GameManager.game_time


## Soldiers of theirs one sees are near this tile, or a raid there is told.
func is_threatened(tile: Vector2i) -> bool:
	return threats.any(func(spot: Vector2) -> bool: return spot.distance_to(tile) <= SAFE_TILES)


## A fight is likely there: near the Sacred Site, but for his own, or where armed
## enemies were seen a moment ago.
func is_contested(place: Rect2i) -> bool:
	return _is_near_site(place) or were_enemies_near(_center(place))


## Armed enemies were seen there, in tiles, a moment ago.
func were_enemies_near(spot: Vector2) -> bool:
	return _enemies_at.keys().any(func(square: Vector2i) -> bool:
		return GameManager.game_time - _enemies_at[square] <= RISK_SECONDS and _middle_of(square).distance_to(spot) < SAFE_TILES)


func _is_near_site(place: Rect2i) -> bool:
	var site: Node2D = _map.sacred_site
	return is_instance_valid(site) and site.get_player_id() != 0 and Vector2(_map.world_to_tile(site.global_position)).distance_to(_center(place)) < SAFE_TILES


static func _center(place: Rect2i) -> Vector2:
	return Vector2(place.position) + Vector2(place.size - Vector2i.ONE) * 0.5


static func _middle_of(square: Vector2i) -> Vector2:
	return (Vector2(square) + Vector2.ONE * 0.5) * RISK_GRID


## The straight way between these tiles leads through them.
func is_way_threatened(from: Vector2i, to: Vector2i) -> bool:
	return threats.any(func(spot: Vector2) -> bool: return spot.distance_to(Geometry2D.get_closest_point_to_segment(spot, from, to)) <= WorkFinder.ROUTE_TILES)


## An enemy is or was a moment ago near this tile, or near the straight way
## there `from` where they work now.
func _is_risky(tile: Vector2i, from: Vector2i = NONE) -> bool:
	if is_threatened(tile) or _finder().is_dangerous(0, tile):
		return true
	for square: Vector2i in _enemies_at.keys():
		if GameManager.game_time - _enemies_at[square] > RISK_SECONDS:
			_enemies_at.erase(square)
			continue
		var spot: Vector2 = _middle_of(square)
		if spot.distance_to(tile) <= WorkFinder.ENEMY_TILES \
				or from != NONE and spot.distance_to(Geometry2D.get_closest_point_to_segment(spot, from, tile)) <= WorkFinder.ROUTE_TILES:
			return true
	return false


## What stays in the bank once the Camp is paid. Little gold goes a long way, so
## it counts double.
func _left() -> Dictionary:
	var cost: Dictionary = BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)
	var left: Dictionary = {}
	for kind: String in WorkFinder.JOBS:
		left[kind] = float(ResourceManager.get_resource(0, kind) - int(cost.get(kind, 0))) * (2.0 if kind == "gold" else 1.0)
	return left


## The lowest stock first.
func _by_stock() -> Array[String]:
	var left: Dictionary = _left()
	var kinds: Array[String] = WorkFinder.JOBS.duplicate()
	kinds.sort_custom(func(a: String, b: String) -> bool: return left[a] < left[b])
	return kinds


func _finder() -> WorkFinder:
	return TouchEconomy.of(_main).finder


static func _all_walk(crew: Dictionary) -> float:
	return minf(crew["old"], LONGEST_WALK) * (crew["crew"] as Array).size()


func _runs_out(kind: String) -> bool:
	var hints: EconomyHints = EconomyHints.of(_main)
	return hints != null and not hints.assess(kind).is_empty()


## The largest crew on this kind, else those who stand idle.
func _crew_of(kind: String, crews: Array[Dictionary]) -> Dictionary:
	for crew: Dictionary in crews:
		if crew["resource"] == kind:
			return crew
	var idle: Array = _main._player_units[0].filter(func(one: Variant) -> bool:
		return is_instance_valid(one) and one is Villager and one.current_state == UnitBase.State.IDLE and not one.parked)
	return {"crew": idle, "resource": kind, "spot": _map.world_to_tile(idle[0].global_position) if not idle.is_empty() else _home_tile()}


func _home_tile() -> Vector2i:
	var towns: Array[BuildingBase] = _own_buildings([B.TOWN_CENTER], true)
	if towns.is_empty():
		return NONE
	var tile: Vector2i = _map.world_to_tile(towns[0].global_position)
	return _doorstep(Rect2i(tile, towns[0].footprint), tile)


## Villagers who work together: {crew, resource, spot (tile), old (walk to the
## nearest drop-off, in tiles)}. Fields and herds need no Camp.
func crews_at_work() -> Array[Dictionary]:
	var crews: Array[Dictionary] = []
	for entry: Variant in _main._player_units[0]:
		if not is_instance_valid(entry) or not entry is Villager:
			continue
		var worker := entry as Villager
		var kind: String = worker.get_economy_task()
		if kind not in ["food", "wood", "gold"]:
			continue
		var spot: Vector2i = _work_tile(worker, kind)
		if spot == NONE:
			continue
		var joined: bool = false
		for crew: Dictionary in crews:
			if crew["resource"] == kind and Vector2(crew["spot"] - spot).length() <= CREW_TILES:
				crew["crew"].append(worker)
				crew["tiles"].append(spot)
				joined = true
				break
		if not joined:
			crews.append({"crew": [worker], "resource": kind, "spot": spot, "tiles": [spot]})
	for crew: Dictionary in crews:
		crew["spot"] = _middle(crew["tiles"])
		crew["old"] = _walk_to_depot(crew["spot"], crew["resource"])
	return crews


## Where he works, also while he carries a load home. A replica does not know
## its target online: there it is the source he was last seen beside.
func _work_tile(worker: Villager, kind: String) -> Vector2i:
	if not NetworkSession.is_client():
		var target: Variant = worker.gather_target
		if is_instance_valid(target):
			return target.tile_position if target is ResourceNode and not target is WildlifeNode else NONE
		# His tree fell with this load.
		return _map.world_to_tile(worker._gather_last_known_position) if worker._has_gather_last_known_position and not worker._gather_last_known_is_building else NONE
	var here: Vector2i = _map.world_to_tile(worker.global_position)
	for step: Vector2i in [Vector2i.ZERO] + rings(1):
		var source: Variant = _map.resource_nodes.get(here + step)
		if is_instance_valid(source) and source.resource_type == kind:
			_worked_at[worker.get_instance_id()] = [kind, here + step]
			return here + step
	var last: Array = _worked_at.get(worker.get_instance_id(), [])
	return last[1] if not last.is_empty() and last[0] == kind else NONE


## The worked tile nearest to the average: always a real tree or mine.
static func _middle(tiles: Array) -> Vector2i:
	var sum := Vector2.ZERO
	for tile: Vector2i in tiles:
		sum += Vector2(tile)
	var average: Vector2 = sum / float(tiles.size())
	var best: Vector2i = tiles[0]
	for tile: Vector2i in tiles:
		if Vector2(tile).distance_squared_to(average) < Vector2(best).distance_squared_to(average):
			best = tile
	return best


func _walk_to_depot(tile: Vector2i, kind: String) -> float:
	var depots: Array[BuildingBase] = _own_buildings([B.TOWN_CENTER, B.RESOURCE_CAMP])
	depots = depots.filter(func(one: BuildingBase) -> bool: return BuildingData.is_drop_off_for(one.building_type, kind))
	depots.sort_custom(func(a: BuildingBase, b: BuildingBase) -> bool:
		return a.global_position.distance_squared_to(_map.tile_to_world(tile)) < b.global_position.distance_squared_to(_map.tile_to_world(tile)))
	var best: float = INF
	for depot: BuildingBase in depots.slice(0, 2):
		var steps: Array[Vector2i] = way(tile, depot)
		if not steps.is_empty():
			best = minf(best, way_length(steps))
	return best


func _plan_beside(crew: Dictionary, spot: Vector2i, old: float) -> Dictionary:
	var tile: Vector2i = camp_place(spot)
	if tile == NONE:
		return {}
	var steps: Array[Vector2i] = _map.pathfinding.get_tile_path(spot, _doorstep(Rect2i(tile, footprint_of(B.RESOURCE_CAMP)), spot))
	var walk: float = way_length(steps)
	if steps.is_empty() or walk > old * CAMP_HELPS:
		return {}
	return {"crew": crew["crew"], "resource": crew["resource"], "tile": tile, "old": old, "new": walk, "glows": walk <= old * CAMP_GLOWS and old - walk >= CAMP_SAVES}


## The legal place nearest to the worked tile that shuts nothing in.
func camp_place(spot: Vector2i) -> Vector2i:
	var footprint: Vector2i = footprint_of(B.RESOURCE_CAMP)
	for step: Vector2i in rings(CAMP_TILES):
		var place := Rect2i(spot + step, footprint)
		if not place.has_point(spot) and is_legal(B.RESOURCE_CAMP, place.position) and not cuts_ground(place):
			return place.position
	return NONE


# --- The next source ---

static func next_name(plan: Dictionary) -> String:
	return {"wood": "trees", "gold": "gold", "food": "berries"}[plan["resource"]]


static func next_line(plan: Dictionary) -> String:
	return plan.get("line", "Camp at the next %s" % next_name(plan))


## A Camp at the next trees, gold or berries. `crew` may be empty. With `walks`
## also where one has only seen them before. `reach`: tiles from a drop-off. With
## `crumbs` also where hardly anything is left.
func _plan_move(crew: Dictionary, walks: bool = false, reach: float = INF, crumbs: bool = false) -> Dictionary:
	var here: Vector2i = crew["spot"]
	if here == NONE:
		return {}
	var kind: String = crew["resource"]
	var need: int = clampi(GROVE_WOOD * (crew["crew"] as Array).size(), GROVE_WOOD, GROVE_ENOUGH)
	if not crumbs:
		need = maxi(need, CAMP_WORTH + 1)
	var seen: Dictionary = {}
	var remembered: Dictionary = {}
	var nobody: bool = (crew["crew"] as Array).is_empty()
	var served: Array[Rect2i] = _drop_offs(kind)
	for place: Dictionary in _finder().places(0, kind):
		var tile := Vector2i(place["tile"])
		if place["what"] != "plant" or not place["own"] or place["haul"] > reach \
				or nobody and (place["haul"] < NEW_CAMP_WALK or _is_served(tile, served, int(CAMP_MIN_WALK) - 1) or is_contested(Rect2i(tile, Vector2i.ONE))) or _is_risky(tile, here):
			continue
		if is_instance_valid(place["node"]):
			seen[tile] = place["left"]
		elif int(place["seen"]) > 0:
			remembered[tile] = place
	var grove: Vector2i = _next_grove(here, seen, need)
	if grove != NONE:
		var old: float = _walk_to_depot(grove, kind)
		var plan: Dictionary = _plan_beside(crew, grove, old) if old >= CAMP_MIN_WALK else {}
		if not plan.is_empty():
			plan.merge({"kind": "move", "trees": _map.tile_to_world(grove), "source": _map.resource_nodes[grove]})
			return plan
		if not nobody:
			# A drop-off stands beside it already.
			return {}
	if not walks:
		return {}
	var stock: Dictionary = {}
	for tile: Vector2i in remembered:
		if remembered[tile]["haul"] >= NEW_CAMP_WALK:
			stock[tile] = remembered[tile]["left"]
	grove = _next_grove(here, stock, need)
	if grove == NONE:
		return {}
	var hands: Array = crew["crew"]
	if hands.is_empty():
		hands = _nearest_hand(_map.tile_to_world(grove))
	return {} if hands.is_empty() else {"kind": "walk", "crew": hands, "resource": kind, "tile": NONE, "trees": _map.tile_to_world(grove),
		"source": int(remembered[grove]["seen"]), "old": INF, "new": 0.0, "glows": false}


## The villager who would go there when nobody works on that kind: an idle one,
## else the nearest of the largest job.
func _nearest_hand(place: Vector2) -> Array:
	var free: Array = _main._player_units[0].filter(func(one: Variant) -> bool:
		return is_instance_valid(one) and one is Villager and one.is_inside_tree() and (one.current_state == UnitBase.State.IDLE or not one.get_economy_task() in ["", "build"]))
	var on_job: Dictionary = {"": 1000}
	for one: Villager in free:
		on_job[one.get_economy_task()] = on_job.get(one.get_economy_task(), 0) + 1
	free.sort_custom(func(a: Villager, b: Villager) -> bool:
		var more: int = on_job[a.get_economy_task()] - on_job[b.get_economy_task()]
		return more > 0 if more != 0 else a.global_position.distance_squared_to(place) < b.global_position.distance_squared_to(place))
	return free.slice(0, 1)


# --- Who builds ---

## `groups` is who is idle and then the others, the first to ask in front. When
## the idle ones are much farther away than those, they wait for the next order.
func nearest_first(groups: Array[Array], place: Vector2) -> Array[Array]:
	var ordered: Array[Array] = groups.duplicate()
	var others: int = 1
	while others < groups.size() and groups[others].is_empty():
		others += 1
	if others < groups.size() and _way_of(groups[0], place) > _way_of(groups[others], place) + IDLE_TILES:
		ordered.push_front(groups[others])
	return ordered


## Tiles to the nearest of them.
static func _way_of(group: Array, place: Vector2) -> float:
	return group.reduce(func(least: float, worker: Villager) -> float: return minf(least, worker.global_position.distance_to(place) / TILE_WALK), INF)


func _trees_in_sight() -> Dictionary:
	var trees: Dictionary = {}
	for tile: Vector2i in _map.resource_nodes:
		var source: Variant = _map.resource_nodes[tile]
		if is_instance_valid(source) and source.resource_type == "wood" and int(source.remaining) > 0 and _map.is_tile_visible_to_player(tile):
			trees[tile] = int(source.remaining)
	return trees


## Trees seen before that are out of sight now, as they were then.
func _trees_remembered() -> Dictionary:
	var trees: Dictionary = {}
	for record: Dictionary in _map.fog_memory.resources.values():
		if str(record.resource_type) == "wood" and int(record.remaining) > 0 and int(record.get("source_id", 0)) > 0 and not _map.is_tile_visible_to_player(record.tile):
			trees[record.tile] = int(record.remaining)
	return trees


## In sight, near a drop-off and not where those at `besides` cut.
func _wood_at_home(besides: Vector2i) -> int:
	return _finder().known(0, "wood").reduce(func(sum: int, place: Dictionary) -> int:
		return sum + int(place["left"]) if place["node"] != null and place["haul"] <= WorkFinder.HAUL_TILES and place["tile"].distance_to(besides) > CREW_TILES else sum, 0)


func _wood_near(spot: Vector2i, reach: float) -> int:
	var sum: int = 0
	var trees: Dictionary = _trees_in_sight()
	trees.merge(_trees_remembered())
	for tile: Vector2i in trees:
		if Vector2(tile - spot).length() <= reach:
			sum += trees[tile]
	return sum


## The nearest source outside the old place with enough around it. `trees`
## holds what each tile still gives.
func _next_grove(here: Vector2i, trees: Dictionary, need: int) -> Vector2i:
	var tiles: Array = trees.keys()
	tiles.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a - here).length_squared() < (b - here).length_squared())
	var tried: int = 0
	for tile: Vector2i in tiles:
		if Vector2(tile - here).length() <= CREW_TILES:
			continue
		tried += 1
		if tried > GROVE_TRIES:
			break
		var sum: int = 0
		for other: Vector2i in tiles:
			if (other - tile).length_squared() <= GROVE_TILES * GROVE_TILES:
				sum += trees[other]
		if sum >= need and _map.pathfinding.region_of(tile) == _map.pathfinding.region_of(here):
			return tile
	return NONE


# --- Shared ---

func _own_buildings(types: Array, finished: bool = false) -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	for entry: Variant in _main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.building_type in types and not entry.is_queued_for_deletion() \
				and entry.state != BuildingBase.State.DESTROYED and (not finished or entry.state == BuildingBase.State.ACTIVE):
			found.append(entry)
	return found


func _own_building_at(area: Rect2i) -> BuildingBase:
	for one: BuildingBase in _own_buildings(BuildingData.BUILDINGS.keys()):
		if Rect2i(_map.world_to_tile(one.global_position), one.footprint).intersects(area):
			return one
	return null


func _what_blocks(place: Rect2i) -> String:
	for y: int in range(place.position.y, place.end.y):
		for x: int in range(place.position.x, place.end.x):
			var tile := Vector2i(x, y)
			var source: Variant = _map.resource_nodes.get(tile)
			if is_instance_valid(source):
				return {"wood": "Too close to a tree", "gold": "Too close to a gold mine", "food": "Too close to the berries"}.get(source.resource_type, "Too close to the rocks")
			match _map.map_generator.get_tile(tile):
				MapData.TileType.WATER:
					return "Too close to the water"
				MapData.TileType.SACRED_SITE:
					return "Too close to the Sacred Site"
				MapData.TileType.FOREST:
					return "Too close to a tree"
	return "A building is in the way"


## A drop-off of this kind stands within so many tiles, or is being built there.
func has_drop_off(spot: Vector2i, kind: String, tiles: int) -> bool:
	return _is_served(spot, _drop_offs(kind), tiles)


static func _is_served(spot: Vector2i, drop_offs: Array[Rect2i], tiles: int) -> bool:
	return drop_offs.any(func(place: Rect2i) -> bool: return _gap(place, Rect2i(spot, Vector2i.ONE)) <= tiles)


func _drop_offs(kind: String) -> Array[Rect2i]:
	var places: Array[Rect2i] = []
	for one: BuildingBase in _own_buildings([B.TOWN_CENTER, B.RESOURCE_CAMP]):
		if BuildingData.is_drop_off_for(one.building_type, kind):
			places.append(Rect2i(_map.world_to_tile(one.global_position), one.footprint))
	return places


## The drop-off of this kind with the fewest tiles between, or null.
func nearest_drop_off(spot: Vector2i, kind: String) -> BuildingBase:
	return _nearest(_own_buildings([B.TOWN_CENTER, B.RESOURCE_CAMP]).filter(func(one: BuildingBase) -> bool: return BuildingData.is_drop_off_for(one.building_type, kind)), spot)


## Free tiles between two footprints, the longer of the two directions.
static func _gap(a: Rect2i, b: Rect2i) -> int:
	return maxi(maxi(a.position.x - b.end.x, b.position.x - a.end.x), maxi(a.position.y - b.end.y, b.position.y - a.end.y))
