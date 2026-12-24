class_name RaidWarning
## Villagers who are about to be raided: the notice and the bell are there
## before the first hit, and the bell calls these villagers however far from
## home they work (tools/bench_raid.py: after the first hit is too late).

const TILES := 9.0
const ENEMIES := 2


## The villagers in the field with two of these enemies near them. `enemies` are
## those their side can see.
static func threatened(villagers: Array, enemies: Array) -> Array[UnitBase]:
	var found: Array[UnitBase] = []
	var soldiers: Array = enemies.filter(func(enemy: Variant) -> bool:
		return is_instance_valid(enemy) and enemy.unit_type in RallyMode.SOLDIERS and enemy.current_state != UnitBase.State.DEAD)
	if soldiers.size() < ENEMIES:
		return found
	for villager: Variant in villagers:
		if not is_instance_valid(villager) or not villager is Villager or villager.current_state in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]:
			continue
		var near: int = 0
		for soldier: UnitBase in soldiers:
			if FieldOrders.tiles_between(soldier.global_position, villager.global_position) <= TILES:
				near += 1
				if near == ENEMIES:
					found.append(villager)
					break
	return found


## Of several Town Centers the nearest one is the refuge.
static func refuge(villager: UnitBase, towns: Array) -> BuildingBase:
	var best: BuildingBase = null
	for town: BuildingBase in towns:
		if Garrison.accepts(town) and (best == null or Garrison.tile_distance(town, villager.global_position) < Garrison.tile_distance(best, villager.global_position)):
			best = town
	return best
