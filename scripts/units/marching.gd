class_name Marching
extends RefCounted
## Through empty land soldiers march faster than they walk. The moment an enemy
## who fights is in sight of one of them, the whole group walks: fights are
## fought at `UnitBase.speed`. Siege keeps up with men on foot until then.

const PACE: Dictionary = {
	UnitData.UnitType.INFANTRY: 1.4,
	UnitData.UnitType.ARCHER: 1.4,
	UnitData.UnitType.CAVALRY: 1.2,
	UnitData.UnitType.SIEGE: 1.83,
}
## In sight: seen by his side and this near to him, in tiles on the ground.
const SIGHT_TILES: float = 8.0
## A building that shoots counts this far beyond its range, in world units.
const RANGE_MARGIN: float = 64.0
const LOOK_SECONDS: float = 0.25
## Out of sight this long, and they march again.
const CALM_SECONDS: float = 1.0


## 1.0 for whoever walks: he is not on the way, or an enemy is in sight.
static func factor(unit: UnitBase) -> float:
	if unit.current_state != UnitBase.State.MOVING or not PACE.has(unit.unit_type):
		return 1.0
	var now: float = unit._simulation_elapsed_seconds
	if now >= unit._march_look_at:
		unit._march_look_at = now + LOOK_SECONDS
		if sees_enemy(unit):
			unit._march_from = now + CALM_SECONDS
			if unit.get_attack_march() != null:
				unit.get_attack_march().call("enemy_seen", CALM_SECONDS)
	if now < unit._march_from:
		return 1.0
	return float(PACE[unit.unit_type])


## His pace on a way where he meets nobody.
static func speed_of(unit: UnitBase) -> float:
	return unit.speed * float(PACE.get(unit.unit_type, 1.0))


static func sees_enemy(unit: UnitBase) -> bool:
	var map: Node2D = unit._get_navigation_map()
	if map == null or not unit._navigation_map_typed:
		return false
	var reach: float = SIGHT_TILES * MapData.TILE_WIDTH / sqrt(2.0)
	if not unit._index_listed or unit._live_unit_index.other_owner_near(unit.global_position, reach, unit.player_owner):
		for node: Node in unit.get_nearby_units(reach):
			var enemy := node as UnitBase
			if enemy != null and is_threat(enemy, unit.player_owner) and UnitBattleSense.tiles_on_ground(enemy.global_position - unit.global_position) <= SIGHT_TILES and unit._can_track_entity(enemy):
				return true
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner != unit.player_owner and building.tower_attack_damage > 0 and building.state == BuildingBase.State.ACTIVE \
				and building.global_position.distance_to(unit.global_position) <= building.tower_attack_range + RANGE_MARGIN and unit._can_track_entity(building):
			return true
	return false


## An enemy of `owner` who fights.
static func is_threat(enemy: UnitBase, owner: int) -> bool:
	return enemy.player_owner != owner and enemy.damage > 0.0 and enemy.unit_type != UnitData.UnitType.VILLAGER \
		and enemy.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]
