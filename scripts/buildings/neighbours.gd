class_name Neighbours
extends RefCounted
## Buildings that stand side by side help each other (NeighbourData). Read from
## the map whenever somebody asks, so nothing is saved or sent: a helper that
## falls stops helping at once.

const B := BuildingData.BuildingType

## Building -> its helper or null, as long as no building has changed.
static var _known: Dictionary[int, WeakRef] = {}
static var _known_at: int = -1


## The finished building that helps this one now, or null.
static func helper_of(building: BuildingBase) -> BuildingBase:
	if not NeighbourData.HELPER.has(building.building_type) or building.state != BuildingBase.State.ACTIVE:
		return null
	if _known_at != BuildingBase.vision_revision:
		_known.clear()
		_known_at = BuildingBase.vision_revision
	var id: int = building.get_instance_id()
	if not _known.has(id):
		var found: BuildingBase = null
		for other: BuildingBase in beside(building, NeighbourData.HELPER[building.building_type]):
			if other.state == BuildingBase.State.ACTIVE:
				found = other
				break
		_known[id] = weakref(found) if found != null else null
	return _known[id].get_ref() as BuildingBase if _known[id] != null else null


## Every building of this kind and owner beside it, sites too.
static func beside(building: BuildingBase, type: int) -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	var place: Rect2i = place_of(building)
	if place.has_area():
		for other: Node2D in GameManager.get_player_buildings(building.player_owner):
			if other != building and other.building_type == type and are_beside(place, place_of(other)):
				found.append(other)
	return found


## Empty for a building that stands on no map.
static func place_of(building: BuildingBase) -> Rect2i:
	var holder: Node = building.get_parent()
	var map: Node = holder.get_parent() if holder != null else null
	return Rect2i(map.world_to_tile(building.global_position), building.footprint) if map != null and map.has_method("world_to_tile") else Rect2i()


static func are_beside(one: Rect2i, other: Rect2i) -> bool:
	return BuildSites._gap(one, other) <= NeighbourData.REACH


## Every first tile from which a building of this size would stand beside `place`.
static func tiles_beside(place: Rect2i, footprint: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	var reach: int = NeighbourData.REACH
	for y: int in range(place.position.y - footprint.y - reach, place.end.y + reach + 1):
		for x: int in range(place.position.x - footprint.x - reach, place.end.x + reach + 1):
			var gap: int = BuildSites._gap(place, Rect2i(Vector2i(x, y), footprint))
			if gap >= BuildingData.BUILDING_CLEARANCE_TILES and gap <= reach:
				tiles.append(Vector2i(x, y))
	return tiles


## Would a new building of this kind give or get something beside `other`? One
## that has a helper, or gets one that is being built, needs no second.
static func gains_beside(type: int, other: BuildingBase) -> bool:
	if NeighbourData.HELPER.get(type, -1) == other.building_type:
		return true
	return NeighbourData.HELPER.get(other.building_type, -1) == type and beside(other, type).is_empty()


## Which of the two is helped.
static func helped_of(one: int, other: int) -> int:
	return one if NeighbourData.HELPER.get(one, -1) == other else other


# --- What it is worth ---

static func train_speed(building: BuildingBase) -> float:
	return 1.0 + NeighbourData.TRAIN_BONUS if building != null and building.building_type != B.FARM and building.building_type != B.WATCH_TOWER and helper_of(building) != null else 1.0


static func farm_bonus(target: Node) -> float:
	return NeighbourData.FARM_BONUS if target is BuildingBase and target.building_type == B.FARM and helper_of(target) != null else 0.0


static func arrow_bonus(building: BuildingBase) -> int:
	return NeighbourData.ARROW_BONUS if building.building_type == B.WATCH_TOWER and helper_of(building) != null else 0
