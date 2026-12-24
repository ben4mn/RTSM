extends RefCounted
## Looks at every fight away from home (Medium and Hard, full-size armies) and
## leaves the ones that are being lost: early, everybody who is there together,
## to the Town Center. It counts only what the rival sees.

## Soldiers this near to each other fight the same fight.
const PARTY_RADIUS: float = 420.0
## So much stronger, the enemy wins it clearly.
const LOSING: float = 1.25
## At home the arrows help, and there is nowhere to go.
const HOME_RADIUS: float = 520.0
## A party of this share of the army is the army: after it nobody goes out again
## until there is a new one.
const ARMY_SHARE: float = 0.4
## Chased no further than this beyond the reach of the weapon.
const CHASE: float = 70.0
const HURT_SHARE: float = 0.5
## With so little left of the player's hold on the Sacred Site there is no
## other day.
const LAST_CHANCE_SECONDS: float = 110.0

var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


## Once per decision, before the army gets its orders.
func tick() -> void:
	_let_the_hurt_go()
	if ai._war.enabled() or not ai._muster.enabled() or ai._uses_compact_population_policy() or ai._momentum.is_finishing() or is_last_chance():
		return
	var out: Array = ai._get_fighting_units().filter(func(unit: UnitBase) -> bool:
		return unit not in ai._raid_units and unit.current_state != UnitBase.State.GARRISONED and not _is_at_home(unit.global_position))
	while not out.is_empty():
		var party: Array = _party_of(out)
		out = out.filter(func(unit: UnitBase) -> bool: return unit not in party)
		_judge(party)


func is_last_chance() -> bool:
	var site: Node2D = ai._get_sacred_site()
	return site != null and int(site.owning_player) == ai.enemy_id and float(site.victory_hold_time) - float(site.victory_timer) <= LAST_CHANCE_SECONDS


func _is_at_home(place: Vector2) -> bool:
	return ai._get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER).any(func(town: BuildingBase) -> bool: return town.global_position.distance_to(place) <= HOME_RADIUS)


func _party_of(units: Array) -> Array:
	var first: UnitBase = units[0]
	var near: Array = units.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(first.global_position) <= PARTY_RADIUS)
	var center: Vector2 = ai._average_node_position(near)
	return units.filter(func(unit: UnitBase) -> bool: return unit == first or unit.global_position.distance_to(center) <= PARTY_RADIUS)


func _judge(party: Array) -> void:
	# Whoever already runs home does so to the end.
	var men: Array = party.filter(func(unit: UnitBase) -> bool: return not (unit.current_state == UnitBase.State.MOVING and not unit.attack_move))
	if men.is_empty():
		return
	var place: Vector2 = ai._average_node_position(men)
	var foes: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.damage > 0.0 and enemy.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT] and enemy.global_position.distance_to(place) <= PARTY_RADIUS)
	var theirs: float = ai._evaluate_units_strength(foes)
	var own: float = ai._evaluate_units_strength(party)
	if theirs <= own * LOSING:
		return
	for unit: UnitBase in party:
		ai._attack_wave_units.erase(unit)
		ai._objective_units.erase(unit)
		ai._muster.front.erase(unit)
		ai._shrine.units.erase(unit)
	if ai._attack_in_progress and ai._attack_wave_units.is_empty():
		ai._clear_attack_wave()
	ai._muster.walk_home(party)
	if party.size() >= ai._get_fighting_units().size() * ARMY_SHARE:
		ai._momentum.rest(theirs)
	ai._last_strategy_decision = "retreat"


## Nobody on foot runs after a badly hurt man who is on his way home.
func _let_the_hurt_go() -> void:
	for unit: UnitBase in ai._get_fighting_units():
		if unit.unit_type == UnitData.UnitType.CAVALRY or unit.current_state != UnitBase.State.ATTACKING or not is_instance_valid(unit.attack_target):
			continue
		if is_let_go(unit, unit.attack_target) and unit.global_position.distance_to(unit.attack_target.global_position) > unit.attack_range + CHASE:
			unit.command_attack_move(ai._attack_wave_target_position if unit in ai._attack_wave_units else unit.global_position)


static func is_let_go(unit: UnitBase, target: UnitBase) -> bool:
	return unit.unit_type != UnitData.UnitType.CAVALRY and target.hp <= target.max_hp * HURT_SHARE and target.is_running_from(unit)
