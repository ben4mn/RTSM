class_name Opening
extends RefCounted
## How both sides start: a town that can fight from the first second. Every
## place is an offset from the start tile of the lower left town. The other town
## gets the reflection across the map diagonal, like terrain and wildlife.
## Nothing stands on the home pasture, the deposits or the ways to the shrines.

const HOUSE: Vector2i = Vector2i(-6, 0)
const BARRACKS: Vector2i = Vector2i(4, -6)
## Three men stand on the way to the nearest shrine: there is one up the map and one along it.
const GUARDS_UP: Array[Vector2i] = [Vector2i(0, -6), Vector2i(1, -7), Vector2i(2, -6)]
const GUARDS_ALONG: Array[Vector2i] = [Vector2i(9, 0), Vector2i(10, 1), Vector2i(9, 2)]
## Two ways to the shrines that differ by less than this are equally long.
const SAME_WAY: float = 96.0

static func set_up(main: Node, player_id: int, spawn: Vector2i) -> void:
	var town_center: BuildingBase = _build(main, BuildingData.BuildingType.TOWN_CENTER, player_id, spawn)
	if player_id == 0:
		main._player_town_center = town_center
	if not SkirmishData.town_only:
		_build(main, BuildingData.BuildingType.HOUSE, player_id, spawn + turned(HOUSE, spawn))
		_build(main, BuildingData.BuildingType.BARRACKS, player_id, spawn + turned(BARRACKS, spawn))
	var taken: Array[Vector2i] = []
	var villagers: Array = []
	for offset: Vector2i in main.game_map.map_generator.get_starting_villager_offsets(player_id).slice(0, UnitData.get_starting_villager_count()):
		villagers.append(_place(main, UnitData.UnitType.VILLAGER, player_id, spawn + offset, taken))
	var shrine: Node2D = null if SkirmishData.town_only else nearest_shrine(main.game_map)
	if shrine != null:
		var way: Vector2i = turned(main.game_map.world_to_tile(shrine.global_position) - spawn, spawn)
		for offset: Vector2i in GUARDS_UP if absi(way.y) > absi(way.x) else GUARDS_ALONG:
			_place(main, UnitData.UnitType.INFANTRY, player_id, spawn + turned(offset, spawn), taken)
	var scout_start: Dictionary = main._resolve_production_egress(town_center, taken)
	if bool(scout_start.get("valid", false)):
		main._spawn_unit(UnitData.UnitType.SCOUT, player_id, scout_start.world_position)
	else:
		push_error("Starting town has no connected Scout egress for player %d" % player_id)
	# The deposits and the flock appear later in this frame.
	_send_to_work.call_deferred(main, villagers.filter(func(unit: Variant) -> bool: return unit != null))


## The shrine both sides want first. The map is a reflection, so it is equally
## far from both towns; between two equal ways the seed decides.
static func nearest_shrine(game_map: Node2D) -> Node2D:
	var spawn: Vector2i = game_map.map_generator.spawn_positions[0]
	var from: Vector2 = game_map.tile_to_world(spawn + Vector2i(5, -2))
	var best: Node2D = null
	var best_way: float = INF
	for shrine: Node2D in game_map.shrines:
		var way: float = 0.0
		var route: PackedVector2Array = game_map.get_navigation_world_path(from, shrine.global_position, 40.0)
		for index: int in range(1, route.size()):
			way += route[index].distance_to(route[index - 1])
		if best == null or way < best_way - SAME_WAY or (way < best_way + SAME_WAY and posmod(int(game_map.map_seed), 2) == 1):
			best = shrine
			best_way = way
	return best


## The offset as the town at `spawn` sees it.
static func turned(offset: Vector2i, spawn: Vector2i) -> Vector2i:
	return Vector2i(offset.y, offset.x) if spawn.x > spawn.y else offset


static func _build(main: Node, building_type: int, player_id: int, tile: Vector2i) -> BuildingBase:
	var building: BuildingBase = main._spawn_building(building_type, player_id, tile)
	building.complete_instantly()
	return building


static func _place(main: Node, unit_type: int, player_id: int, tile: Vector2i, taken: Array[Vector2i]) -> UnitBase:
	taken.append(tile)
	return main._spawn_unit(unit_type, player_id, main.game_map.tile_to_world(tile))


static func _send_to_work(main: Node, villagers: Array) -> void:
	if not is_instance_valid(main):
		return
	villagers = villagers.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	var shepherds: Array = villagers if SkirmishData.town_only else villagers.slice(0, maxi(1, villagers.size() - SkirmishData.STARTING_WOODCUTTERS))
	var herded: bool = WildlifeDirector.assign_opening_villagers(main, shepherds)
	for villager: Villager in villagers:
		if herded and villager in shepherds:
			continue
		var node: Node2D = main.game_map.get_nearest_resource_node("food" if villager in shepherds else "wood", villager.global_position, villager.player_owner, villager)
		if node != null:
			villager.command_gather(node)
