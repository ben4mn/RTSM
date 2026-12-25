extends "res://scripts/ai/war_mind.gd"
## Seat 0 of a computer match plays like a player who raids early (for
## tools/probe_joy_match.gd, `--rusher0=1`): the second age as soon as it is paid,
## Riders, and from RAID_AT on everybody he has at the other side's wood line, new
## men in small groups after them. He goes for villagers, takes a fight that he
## can win, steps back from one that he cannot, sends the hurt home and stays out
## of the arrows of the Town Center until he is far stronger. He sees no more than
## anybody else and pays for everything.

const PLAN := preload("res://scripts/ai/rival_plan.gd")
const RAIDERS := preload("res://scripts/ai/raiders.gd")
const SHRINES := preload("res://scripts/ai/shrine_squad.gd")

## The numbers of the Wolf on Hard, but the second age sooner and no pause.
const PLAN_NUMBERS: Dictionary = {"feudal_at": 42.0, "age_villagers": {2: 9, 3: 17}, "castle_at": 200.0, "dark_barracks": 1, "dark_soldiers": 1000, "soldiers": 1000, "villagers_feudal": 20}
## He sets off so early, waits out of sight, and comes in together.
const MARCH_AT: float = 48.0
const RAID_AT: float = 76.0
## Warriors before the second age, and from then on so many soldiers for each villager.
const OPENING_MEN: int = 6
const MEN_PER_HAND: float = 1.2
const WAIT_WAY: float = 620.0
const GROUP: int = 3
const BACK_SECONDS: float = 7.0
## Farther than any arrow of a Town Center or a Tower with villagers inside.
const ARROWS_WAY: float = 200.0
const HUNT_WAY: float = 620.0
const STORM_AT: float = 235.0
const STORM_SHARE: float = 2.0
const STORM_MEN: int = 18

## Who has gone to the front, by instance id.
var gone: Dictionary = {}
## Of the men on foot and of the Riders: until when they stay back, and on which side they come again.
var back_until: Array = [-INF, -INF]
var side: Array = [0.5, -0.5]


class Plan extends PLAN:
	func value(key: String, standard: Variant) -> Variant:
		return PLAN_NUMBERS.get(key, super(key, standard))


class NoRaids extends RAIDERS:
	func tick() -> void:
		ai._raid_units.clear()


## Soldiers before the next villager, as a player does who wants to strike early.
class Recruits extends SHRINES:
	func recruit_first_pair() -> void:
		var kind: int = UnitData.UnitType.INFANTRY
		var men: int = ai._get_fighting_units().size() + ai._count_queued_military_units()
		if GameManager.get_player_age(ai.player_id) >= 2:
			if men >= ai._get_villagers().size() * MEN_PER_HAND:
				return
			var stable: Node = ai._find_trainable_building_of_type(BuildingData.BuildingType.STABLE, 2)
			if stable != null and _pay(stable, UnitData.UnitType.CAVALRY):
				return
		elif men >= OPENING_MEN:
			return
		var barracks: Node = ai._find_trainable_building_of_type(BuildingData.BuildingType.BARRACKS, 2)
		if barracks != null:
			_pay(barracks, kind)

	func _pay(building: Node, kind: int) -> bool:
		if not GameManager.can_reserve_population(ai.player_id, 1) or not ResourceManager.can_afford(ai.player_id, UnitData.get_unit_cost(kind, ai.player_id)):
			return false
		ai.ai_wants_to_train.emit(building, kind)
		return true


static func install(bot: AIController) -> void:
	bot._plan = Plan.new(bot)
	bot._plan.id = PLAN.Id.WOLF
	bot._raiders = NoRaids.new(bot)
	bot._shrine = Recruits.new(bot)
	bot._war = new(bot)


func tick() -> void:
	_learn()
	var all: Array = ai._get_fighting_units().filter(func(unit: UnitBase) -> bool: return not ai._healing_ids.has(unit.get_instance_id()))
	var threats: Array = ai._find_defense_threats()
	var fresh: Array = all.filter(func(unit: UnitBase) -> bool: return not gone.has(unit.get_instance_id()))
	var men: Array = all.filter(func(unit: UnitBase) -> bool: return gone.has(unit.get_instance_id()))
	if ai._game_time < MARCH_AT:
		return
	if not threats.is_empty() and not fresh.is_empty():
		_strike(fresh, threats)
	elif fresh.size() >= GROUP:
		for unit: UnitBase in fresh:
			gone[unit.get_instance_id()] = true
			unit.command_attack_move(_wait_place())
	if ai._game_time < RAID_AT:
		return
	# Riders go their own way: where the soldiers of the other side are not.
	var riders: Array = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.CAVALRY)
	var walkers: Array = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type != UnitData.UnitType.CAVALRY)
	if riders.size() < GROUP or walkers.size() < GROUP:
		riders = []
		walkers = men
	if _storm(men):
		return
	_lead_group(0, walkers)
	_lead_group(1, riders)


## The Town Center, once he is far stronger.
func _storm(men: Array) -> bool:
	var town: Dictionary = ai._momentum.town_center()
	if ai._game_time < STORM_AT or men.size() < STORM_MEN or town.is_empty() or ai._evaluate_units_strength(men) < maxf(known_strength(), 1.0) * STORM_SHARE:
		return false
	for unit: UnitBase in men:
		if is_instance_valid(unit.attack_target) or is_instance_valid(unit.attack_building_target):
			continue
		if town.node is BuildingBase:
			unit.command_attack_building(town.node)
		else:
			unit.command_attack_move(town.position)
	return true


func _lead_group(which: int, men: Array) -> void:
	if men.is_empty():
		return
	var here: Vector2 = _heart(men)
	var near: Array = men.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(here) <= FIGHT_RADIUS)
	var foes: Array = _foes.filter(func(foe: UnitBase) -> bool: return foe.global_position.distance_to(here) <= FIGHT_RADIUS)
	# Friends beside them fight with them.
	var own: float = ai._evaluate_units_strength(ai._get_fighting_units().filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(here) <= FIGHT_RADIUS))
	var open: Array = foes.filter(func(foe: UnitBase) -> bool: return not _is_covered(foe.global_position))
	if ai._game_time < float(back_until[which]) or not foes.is_empty() and ai._evaluate_units_strength(foes) > own * LEAVE_SHARE:
		if ai._game_time >= float(back_until[which]):
			back_until[which] = ai._game_time + BACK_SECONDS
			side[which] = -float(side[which])
		for unit: UnitBase in men:
			unit.command_move(_wait_place(side[which]))
		return
	var prey: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy is Villager and enemy.global_position.distance_to(here) <= HUNT_WAY and not _is_covered(enemy.global_position))
	for unit: UnitBase in men:
		if _is_covered(unit.global_position):
			unit.command_move(_way_out(unit.global_position))
		elif is_instance_valid(unit.attack_target) and not _is_covered(unit.attack_target.global_position):
			continue
		elif not open.is_empty() and (prey.is_empty() or which == 0 and unit.global_position.distance_to((ai._raiders._nearest(unit, open) as Node2D).global_position) < 220.0):
			unit.command_attack_move((ai._raiders._nearest(unit, open) as Node2D).global_position)
		elif not prey.is_empty():
			unit.command_attack(ai._raiders._nearest(unit, prey))
		elif unit.current_state == UnitBase.State.IDLE or is_instance_valid(unit.attack_target) or near.size() < men.size() and unit not in near:
			unit.command_attack_move(_goal(here))


func _strike(men: Array, foes: Array) -> void:
	for unit: UnitBase in men:
		if not is_instance_valid(unit.attack_target):
			unit.command_attack_move((ai._raiders._nearest(unit, foes) as Node2D).global_position)


func _is_covered(place: Vector2) -> bool:
	return ai._raiders._arrows().any(func(from: Vector2) -> bool: return from.distance_to(place) < ARROWS_WAY)


func _way_out(place: Vector2) -> Vector2:
	for from: Vector2 in ai._raiders._arrows():
		if from.distance_to(place) < ARROWS_WAY:
			var away: Vector2 = (place - from).normalized() if place.distance_to(from) > 1.0 else (ai._base_position - from).normalized()
			return ai._tile_to_world(ai._world_to_tile(from + away * (ARROWS_WAY + 90.0)))
	return ai._base_position


## The open place he knows of, else round the other side's woods.
func _goal(here: Vector2) -> Vector2:
	var open: Dictionary = ai._raid_answer.find_open_target(true)
	if not open.is_empty() and (open.position as Vector2).distance_to(here) > 160.0:
		return open.position
	var woods: Vector2 = _woods()
	return woods if woods.distance_to(here) > 160.0 else _way_out(ai._raiders._arrows()[0] + (here - ai._raiders._arrows()[0]).rotated(0.9))


func _woods() -> Vector2:
	var place: Vector2 = ai._raiders.find_target()
	return _way_out(place) if _is_covered(place) else place


## Out of sight, a little to one side or the other.
func _wait_place(turn: float = 0.0) -> Vector2:
	var woods: Vector2 = _woods()
	return ai._tile_to_world(ai._world_to_tile(woods + (ai._base_position - woods).normalized().rotated(turn) * WAIT_WAY))
