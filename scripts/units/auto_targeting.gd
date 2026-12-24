class_name UnitAutoTargeting
extends RefCounted
## Current-vision acquisition shared by idle, patrol and attack-move orders.
## Explicit target orders keep their authority in UnitBase.

const FOOTPRINT_REACH_PER_TILE: float = float(maxi(MapData.TILE_WIDTH, MapData.TILE_HEIGHT)) * 0.5
## Soldiers that fit around one opponent within arm's reach.
const MELEE_RING: int = 5


static func find_target(attacker: UnitBase, unit_radius: float, building_radius: float, buildings_first: bool, accept: Callable = Callable(), accept_wall: Callable = Callable()) -> Node2D:
	if buildings_first:
		var building: BuildingBase = nearest_building(attacker, building_radius, accept_wall)
		if building != null:
			return building
	var unit: UnitBase = best_unit(attacker, unit_radius, false, accept)
	if unit != null:
		return unit
	if not buildings_first:
		return nearest_building(attacker, building_radius, accept_wall)
	return null


## The enemy worth fighting within `radius`: first those attacking our side,
## then those this unit counters, then the nearest. Workers and soldiers
## running away come last. A melee opponent already
## ringed by friends, or a Warrior for a rider in mid Charge, is taken only when
## there is nobody else. `accept` (enemy)
## -> bool leaves out more of them.
static func best_unit(attacker: UnitBase, radius: float, skip_doomed: bool = false, accept: Callable = Callable()) -> UnitBase:
	# Most scans find nobody: armies wait at home and march through empty land.
	if attacker._index_listed and not attacker._live_unit_index.other_owner_near(attacker.global_position, radius, attacker.player_owner):
		return null
	var enemies: Array[UnitBase] = []
	var ringed_by: Dictionary = {}
	for candidate: Node in attacker.get_nearby_units(radius):
		if not is_instance_valid(candidate) or not candidate is UnitBase or candidate == attacker:
			continue
		var unit: UnitBase = candidate as UnitBase
		if unit.player_owner != attacker.player_owner:
			if not RunDown.is_spared(attacker, unit):
				enemies.append(unit)
		elif not unit.is_ranged and unit.current_state == UnitBase.State.ATTACKING and is_instance_valid(unit.attack_target) and unit.global_position.distance_to(unit.attack_target.global_position) <= unit.strike_reach(unit.attack_target):
			ringed_by[unit.attack_target] = int(ringed_by.get(unit.attack_target, 0)) + 1
	var charging: bool = UnitAbilities.is_charging(attacker)
	var best: UnitBase = null
	var best_distance: float = radius
	var best_rank: int = -1
	for unit: UnitBase in enemies:
		var distance: float = attacker.global_position.distance_to(unit.global_position)
		if distance > radius:
			continue
		var rank: int = _unit_priority(attacker, unit) * 2 + int(Combat.get_counter_bonus(attacker.unit_type, unit.unit_type) > 1.0)
		if not attacker.is_ranged and int(ringed_by.get(unit, 0)) >= MELEE_RING and distance > attacker.strike_reach(unit):
			rank = 0
		if charging and UnitAbilities.stops_charge(unit):
			rank = 0
		if rank < best_rank or (rank == best_rank and distance >= best_distance) or (skip_doomed and unit._pledged_damage >= unit.hp):
			continue
		# The live fog query may inspect every vision source: ask it last.
		if not attacker._is_valid_target(unit) or attacker._is_auto_target_temporarily_ignored(unit) or (accept.is_valid() and not accept.call(unit)):
			continue
		best_rank = rank
		best_distance = distance
		best = unit
	return best


static func find_nearby_threat(attacker: UnitBase, radius: float, accept: Callable = Callable()) -> UnitBase:
	var target := best_unit(attacker, radius, false, accept)
	return target if target != null and _unit_priority(attacker, target) >= 2 else null


static func _unit_priority(attacker: UnitBase, target: UnitBase) -> int:
	if is_instance_valid(target.attack_target) and target.attack_target.player_owner == attacker.player_owner:
		return 3
	if is_instance_valid(target.attack_building_target) and target.attack_building_target.player_owner == attacker.player_owner:
		return 3
	if target.is_running_from(attacker):
		return 1
	if target.damage > 0.0 and target.unit_type != UnitData.UnitType.VILLAGER:
		return 2
	return 1


## `accept` (building) -> bool leaves some out.
static func nearest_building(attacker: UnitBase, radius: float, accept: Callable = Callable()) -> BuildingBase:
	var nearest: BuildingBase = null
	var nearest_distance: float = radius
	for candidate: Node in attacker.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(candidate) or not candidate is BuildingBase:
			continue
		var building: BuildingBase = candidate as BuildingBase
		if building.player_owner == attacker.player_owner:
			continue
		# The work distance is measured to footprint tiles, none of which is
		# farther from the anchor than this reach; a building that cannot beat
		# the current best skips the per-tile measurement.
		if attacker.global_position.distance_to(building.global_position) - float(building.footprint.x + building.footprint.y + 1) * FOOTPRINT_REACH_PER_TILE - 1.0 >= nearest_distance:
			continue
		var distance: float = attacker._get_building_attack_distance(building)
		if distance < nearest_distance:
			if not attacker._is_valid_building_target(building) or attacker._is_auto_target_temporarily_ignored(building) or (accept.is_valid() and not accept.call(building)):
				continue
			nearest_distance = distance
			nearest = building
	return nearest
