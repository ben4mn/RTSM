class_name TownPlaces
extends RefCounted
## Where one more Town Center is worth its price: beside gold nobody has a
## drop-off for, with wood or food around it, on the own side of the map and
## away from the other towns, from enemies and from the fight for the Sacred Site.

const TC := BuildingData.BuildingType.TOWN_CENTER
## Free tiles to the nearest other town, least and most.
const APART := 14
const FARTHEST := 28
## From the gold to the first tile of the new one.
const GOLD_TILES := 6
## What lies this near counts, of each kind no more than the second number.
const AROUND := 9.0
const ENOUGH := 1200
const LEAST_GOLD := 300
## A tile more to walk is worth this much of what lies around.
const TILE_COSTS := 40.0
const MAX_CHECKS := 200


## Its first tile, or BuildSites.NONE. Ground in sight first, else ground that
## was seen once: then the builder has to look at it before anything is paid.
static func find(sites: BuildSites) -> Vector2i:
	var ranked: Array[Array] = _rank(sites)
	for entry: Array in ranked.slice(0, MAX_CHECKS):
		var tile: Vector2i = entry[1]
		if sites.is_legal(TC, tile) and not sites.cuts_ground(Rect2i(tile, BuildSites.footprint_of(TC))):
			return tile
	for entry: Array in ranked.slice(0, MAX_CHECKS):
		if sites.is_remembered(TC, entry[1]) and _is_free(sites, entry[1]):
			return entry[1]
	return BuildSites.NONE


static func _rank(sites: BuildSites) -> Array[Array]:
	var free: Dictionary[String, Array] = {}
	for kind: String in WorkFinder.JOBS:
		free[kind] = sites._finder().places(0, kind).filter(func(place: Dictionary) -> bool:
			return place["what"] == "plant" and place["own"] and place["haul"] >= BuildSites.NEW_CAMP_WALK)
	var towns: Array[Rect2i] = []
	for town: BuildingBase in sites._own_buildings([TC]):
		towns.append(Rect2i(sites._map.world_to_tile(town.global_position), town.footprint))
	var size: Vector2i = BuildSites.footprint_of(TC)
	var ranked: Array[Array] = []
	var seen: Dictionary[Vector2i, bool] = {}
	var mines: Array[Vector2] = []
	for gold: Dictionary in free["gold"]:
		# Tiles of one mine lead to the same places.
		if mines.any(func(mine: Vector2) -> bool: return mine.distance_to(gold["tile"]) < 3.0):
			continue
		mines.append(gold["tile"])
		for step: Vector2i in BuildSites.rings(GOLD_TILES):
			var tile: Vector2i = Vector2i(gold["tile"]) + step
			if seen.has(tile):
				continue
			seen[tile] = true
			var nearest: int = towns.reduce(func(least: int, town: Rect2i) -> int: return mini(least, BuildSites._gap(town, Rect2i(tile, size))), 1 << 20)
			if nearest < APART or not towns.is_empty() and nearest > FARTHEST or sites._is_risky(tile) or sites.is_contested(Rect2i(tile, size)):
				continue
			var middle: Vector2 = Vector2(tile) + Vector2(size) * 0.5
			var gold_there: int = _sum(free["gold"], middle)
			if gold_there < LEAST_GOLD:
				continue
			var rest: float = _sum(free["wood"], middle) * 0.5 + _sum(free["food"], middle)
			if rest > 0.0:
				ranked.append([(0.0 if towns.is_empty() else nearest * TILE_COSTS) - gold_there - rest, tile])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	return ranked


static func _sum(places: Array, middle: Vector2) -> int:
	var sum: int = 0
	for place: Dictionary in places:
		if middle.distance_squared_to(place["tile"]) <= AROUND * AROUND:
			sum += int(place["left"])
			if sum >= ENOUGH:
				return ENOUGH
	return sum


## As far as he remembers it: open grass, nothing of his too near.
static func _is_free(sites: BuildSites, tile: Vector2i) -> bool:
	var place := Rect2i(tile, BuildSites.footprint_of(TC))
	return sites._own_building_at(place.grow(BuildingData.BUILDING_CLEARANCE_TILES)) == null and BuildSites._all_tiles(TC, tile, func(each: Vector2i) -> bool:
		return MapData.is_grass(sites._map.map_generator.get_tile(each)))
