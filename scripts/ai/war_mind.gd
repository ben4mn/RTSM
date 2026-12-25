extends RefCounted
## How the rival leads his soldiers (Medium and Hard, full-size armies): as one
## army. Whoever is new waits in the shelter of the Town Center and joins in a
## group. The army goes out when it is stronger than what he knows of the player,
## when the player's army is far from what he wants, and to the Sacred Site when
## its clock opens. It leaves a fight that turns against it early and together,
## to its arrows, and follows nobody far from where a fight began.
## Raids (Raiders, CounterRaid), shrines (ShrineSquad) and the last charge (LastStand) have
## their own men. The army that is out is `ai._attack_wave_units`: the muster
## (ArmyMuster) gathers it, sets it off and blows the horn.

enum Task { HOME, STRIKE, SITE }

## A soldier he saw counts for this long, and where he saw him for this long.
const MEMORY_SECONDS: float = 150.0
const PLACE_SECONDS: float = 12.0
## Who stands this near is in the same fight (world units).
const FIGHT_RADIUS: float = 480.0
## He goes out with this much more than he knows of, with fewer men than his
## plan wants only with GREAT_SHARE.
const STRONG_SHARE: float = 1.25
const GREAT_SHARE: float = 1.8
const FEWEST: int = 6
## The answer to a raid (RaidAnswer) is a small party.
const STRIKE_LEAST: int = 3
## He leaves a fight against this much more, and takes one at home against this
## much more: there the wounded heal and new men come.
const LEAVE_SHARE: float = 1.1
## Once they are at grips, turning the back costs men: then only against this much more.
const BREAK_SHARE: float = 1.6
const AT_GRIPS: float = 200.0
const HOME_SHARE: float = 1.05
## Under his own arrows he fights against far more: there is nowhere else to go.
const ARROWS_SHARE: float = 1.4
const IN_IT_SHARE: float = 1.35
## A Town Center and a Tower count as so many Warriors.
const TOWN_WARRIORS: float = 4.0
const TOWER_WARRIORS: float = 2.5
const WARRIOR_STRENGTH: float = 550.0
## Against a few he sends this much more than they are, not everybody.
const DETACHMENT_SHARE: float = 2.0
## Whoever wins by the Site goes there although somebody stands at his door, when
## he has this much more. A detachment stays.
const GUARD_SHARE: float = 4.0
## Nobody follows farther from where the fight began, in tiles on the ground.
const LEASH_TILES: float = 8.0
## Lured twice within LURE_SECONDS he stays at home for STAY_SECONDS.
const LURE_SECONDS: float = 60.0
const STAY_SECONDS: float = 60.0
const FIGHT_OVER_SECONDS: float = 10.0
## At home around the shelter, more room for more men.
const SHELTER_RADIUS: float = 130.0
const SHELTER_PER_MAN: float = 5.0
## So much of the army stands together before it goes out.
const TOGETHER_SHARE: float = 0.8
## Whole again: the health of the army before it goes out.
const WHOLE_SHARE: float = 0.8
const HURT_SHARE: float = 0.35
## New men follow the army in groups of this size.
const FOLLOW_GROUP: int = 5
## So many go behind the back of an army that is far away.
const SNEAK_LEAST: int = 8
const NEAR_HOME: float = 1000.0
## The player's army is far away when it needs this long to come back (world units).
const FAR_AWAY: float = 1500.0
## He sets off for the Sacred Site this long before its clock opens, unless he
## has less than this share of what he knows of.
const SITE_LEAD_SECONDS: float = 50.0
const SITE_SHARE: float = 0.85
## Later he goes there only as strong as they are.
const SITE_LATER_SHARE: float = 1.1
## Whom he saw this near and this lately comes into the fight too.
const COMING_RADIUS: float = 900.0
const COMING_SECONDS: float = 6.0
const SITE_RADIUS: float = 112.0
## While the player's clock runs he goes for the Site as strong as they are, and
## the less time is left the weaker: down to this share at the last call.
const SITE_HELD_SHARE: float = 0.6
## With so many men and nothing to fear he goes there too.
const SITE_CROWD: int = 25
const SITE_CROWD_SHARE: float = 0.9
## With so little left on the player's clock everybody goes, whatever waits
## there. A handful gathers until the last moment.
const LAST_CALL_SECONDS: float = 100.0
const LAST_MOMENT_SECONDS: float = 50.0
const LAST_CALL_MEN: int = 12
## After a lost fight nobody runs back to the same place at once.
const REST_SHARE: float = 0.7
const BREATH_SECONDS: float = 40.0
const LOST_PLACE_RADIUS: float = 600.0
const LOST_SECONDS: float = 150.0
## An army burns what stands this near before it goes on.
const RAZE_RADIUS: float = 420.0
## Enemies this near to one of his villagers are after them: no bait.
const PREY_RADIUS: float = 260.0
## An army this near to them turns round.
const TURN_RADIUS: float = 1300.0
const STRIKE_SECONDS: float = 120.0

var ai: AIController
var task: Task = Task.HOME
var goal: Vector2 = Vector2.INF
## Nobody turns back: the player's clock is running out.
var all_in: bool = false
var set_off_at: float = -INF
## The horn has sounded for this hold of the player.
var called: bool = false
## Where the present fight began. INF: no fight.
var origin: Vector2 = Vector2.INF
var fought_at: float = -INF
var lures: Array = []
var stay_until: float = -INF
var lost_place: Vector2 = Vector2.INF
var lost_at: float = -INF
var fights_lost: int = 0
## On their way from home to the army.
var followers: Array = []
## Soldiers of the player he saw: instance id -> [strength, place, when].
var known: Dictionary = {}
## Of this decision.
var _foes: Array = []


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return ai._muster.enabled() and not ai._uses_compact_population_policy()


## The army that sets off now goes to the Sacred Site.
func is_for_site() -> bool:
	return enabled() and task == Task.SITE


## Once per decision, in place of every other order for the army.
func tick() -> void:
	_learn()
	if ai._game_time - fought_at > FIGHT_OVER_SECONDS:
		origin = Vector2.INF
	followers = followers.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD)
	if _is_site_near():
		ai._shrine.units.clear()  # Everybody is wanted there.
	else:
		ai._shrine.tick()
	if ai._objective_mode not in [AIController.ObjectiveMode.NONE, AIController.ObjectiveMode.SCOUT]:
		ai._release_objective_units()  # A squad at the Sacred Site, from a save of before.
	var threats: Array = ai._find_defense_threats()
	if task == Task.HOME and ai._attack_in_progress:
		# From a save of before, or sent by somebody else.
		task = Task.STRIKE
		goal = ai._attack_wave_target_position
		set_off_at = ai._game_time
	if not _is_last_call():
		called = false
		# The fight for the Site is decided: he uses his head again.
		var site: Node2D = ai._get_sacred_site()
		if all_in and site != null and site.state == site.SiteState.CAPTURED:
			all_in = false
	elif not all_in:
		_call_all()
	if task != Task.HOME:
		_lead(threats)
	_keep_home(threats)
	if task == Task.HOME:
		_consider(threats)


# --- What he knows ---------------------------------------------------------------

func _learn() -> void:
	var now: float = ai._game_time
	_foes = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.damage > 0.0 and enemy.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT])
	for foe: UnitBase in _foes:
		known[foe.get_instance_id()] = [ai._evaluate_unit_combat_strength(foe), foe.global_position, now]
	for id: int in known.keys():
		var foe: UnitBase = instance_from_id(id) as UnitBase if is_instance_id_valid(id) else null
		if foe == null or foe.current_state == UnitBase.State.DEAD or now - float(known[id][2]) > MEMORY_SECONDS:
			known.erase(id)


## The strength of every soldier of the player he has seen and not seen fall.
func known_strength() -> float:
	var total: float = 0.0
	for entry: Array in known.values():
		total += float(entry[0])
	return total


## What he lately saw near this place.
func known_near(place: Vector2, radius: float = FIGHT_RADIUS, seconds: float = PLACE_SECONDS) -> float:
	var total: float = 0.0
	for entry: Array in known.values():
		if ai._game_time - float(entry[2]) <= seconds and (entry[1] as Vector2).distance_to(place) <= radius:
			total += float(entry[0])
	return total


## Most of the player's army is in sight, neither near this place nor near home.
func _is_army_far_from(place: Vector2) -> bool:
	var seen: float = 0.0
	var far: float = 0.0
	for entry: Array in known.values():
		if ai._game_time - float(entry[2]) > PLACE_SECONDS:
			continue
		seen += float(entry[0])
		if (entry[1] as Vector2).distance_to(place) > FAR_AWAY and (entry[1] as Vector2).distance_to(ai._base_position) > NEAR_HOME:
			far += float(entry[0])
	return seen > 0.0 and far >= known_strength() * 0.6 and far >= seen * 0.8


func _foes_near(place: Vector2, radius: float = FIGHT_RADIUS) -> Array:
	return _foes.filter(func(foe: UnitBase) -> bool: return foe.global_position.distance_to(place) <= radius)


## What the arrows of the buildings of `mine` (his own or the player's) are worth here.
func _arrows_at(place: Vector2, mine: bool) -> float:
	var total: float = 0.0
	for building: Variant in ai._my_buildings if mine else ai._get_visible_enemy_buildings():
		if is_instance_valid(building) and building is BuildingBase and building.tower_attack_damage > 0 and building.state == BuildingBase.State.ACTIVE and building.global_position.distance_to(place) <= building.tower_attack_range + 48.0:
			total += WARRIOR_STRENGTH * ai._stand.arrows_worth(building) if mine and ai._stand.enabled() else WARRIOR_STRENGTH * (TOWN_WARRIORS if building.building_type == BuildingData.BuildingType.TOWN_CENTER else TOWER_WARRIORS)
	return total


# --- The army that is out ----------------------------------------------------------

func _lead(threats: Array) -> void:
	var men: Array = ai._get_attack_wave_survivors()
	ai._attack_wave_units = men
	if men.is_empty():
		_come_home([])
		return
	var here: Vector2 = _heart(men)
	_join_followers(here)
	var foes: Array = _foes_near(here)
	if not foes.is_empty():
		var near: Array = men.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(here) <= FIGHT_RADIUS)
		var against: float = maxf(ai._evaluate_units_strength(foes), known_near(here, COMING_RADIUS, COMING_SECONDS)) + _arrows_at(_middle(foes), false)
		var share: float = BREAK_SHARE if near.any(func(unit: UnitBase) -> bool: return foes.any(func(foe: UnitBase) -> bool: return foe.global_position.distance_to(unit.global_position) <= AT_GRIPS)) else LEAVE_SHARE
		if not all_in and against > ai._evaluate_units_strength(near) * share:
			_give_up(men, here, against)
			return
		if _fight(men, foes):
			ai._muster.release()
			return
	if _turn_for(men, here, threats):
		return
	if (ai._muster.phase != ai._muster.Phase.NONE or not ai._muster.front.is_empty()) and ai._muster.tick():
		ai._last_strategy_decision = "gather_army"
		return
	if task == Task.HOME:
		return  # The muster gave it up.
	if not ai._muster.leave_at.is_empty():
		return
	var ahead: float = known_near(here, FAR_AWAY, 30.0)
	if not all_in and (men.size() < _fewest() or _is_needed_at_home(threats) or ahead > ai._evaluate_units_strength(men) * LEAVE_SHARE and not foes.is_empty()):
		ai._last_strategy_decision = "back_for_home"
		_come_home(men)
		return
	_send_hurt_home()
	_follow_up()
	if task == Task.SITE and _goes_on_to_town(men):
		var town: Dictionary = ai._momentum.town_center()
		_set_off(men, town.position, town.node, Task.STRIKE)
	elif task == Task.SITE:
		_stand_at_site()
	elif ai._game_time - set_off_at > STRIKE_SECONDS and not _storms_town(men):
		_come_home(men)
	else:
		_raze(ai._attack_wave_units)


## With fewer men an army turns back, unless no more set out: those who stood
## beside the place already went without the others.
func _fewest() -> int:
	var set_out: int = ai._muster.departed_size
	return STRIKE_LEAST if ai._raid_answer.striking else mini(FEWEST, set_out) if set_out > 0 else FEWEST


func _are_after_villagers(foes: Array) -> bool:
	return ai._get_villagers().any(func(villager: Variant) -> bool:
		return is_instance_valid(villager) and foes.any(func(foe: UnitBase) -> bool: return foe.global_position.distance_to((villager as Node2D).global_position) <= PREY_RADIUS))


## Raiders among his villagers, and the army is near: it turns round for them.
func _turn_for(men: Array, here: Vector2, threats: Array) -> bool:
	if all_in or threats.is_empty() or ai._momentum.is_finishing() or not _are_after_villagers(threats):
		return false
	var place: Vector2 = _middle(threats)
	var against: float = ai._evaluate_units_strength(threats)
	if here.distance_to(place) > TURN_RADIUS or against > ai._evaluate_units_strength(men) * LEAVE_SHARE:
		return false
	ai._muster.release()
	for unit: UnitBase in men:
		if unit.unit_type != UnitData.UnitType.SIEGE and unit.current_state != UnitBase.State.ATTACKING and (unit.current_state != UnitBase.State.MOVING or unit.move_target.distance_to(place) > FIGHT_RADIUS):
			unit.command_attack_move((ai._raiders._nearest(unit, threats) as Node2D).global_position)
	ai._last_strategy_decision = "base_defense"
	return true


func _give_up(men: Array, here: Vector2, against: float) -> void:
	lost_place = here
	lost_at = ai._game_time
	fights_lost += 1
	_come_home(men)
	# Only a lost army has the first call on every resource, not one that went
	# home in time.
	if ai._evaluate_units_strength(ai._get_fighting_units()) < against * REST_SHARE:
		ai._momentum.rest(against)
	ai._last_strategy_decision = "retreat"


## Everybody at once, without a look back.
func _come_home(men: Array) -> void:
	men = men.duplicate()  # It may be the very array that is cleared below.
	task = Task.HOME
	all_in = false
	origin = Vector2.INF
	ai._clear_attack_wave()
	ai._release_objective_units()
	men.append_array(followers)
	followers.clear()
	if not men.is_empty():
		ai._muster.walk_home(men)


func _is_needed_at_home(threats: Array) -> bool:
	if threats.is_empty() or ai._momentum.is_finishing():
		return false
	var place: Vector2 = _middle(threats)
	var against: float = ai._evaluate_units_strength(_foes_near(place))
	return against > 2.0 * WARRIOR_STRENGTH and against > ai._evaluate_units_strength(_at_home()) + _arrows_at(place, true)


func _send_hurt_home() -> void:
	if all_in:
		return
	for unit: UnitBase in ai._attack_wave_units.duplicate():
		if unit.hp <= unit.max_hp * HURT_SHARE and unit.unit_type != UnitData.UnitType.SIEGE and unit.current_state != UnitBase.State.ATTACKING:
			ai._attack_wave_units.erase(unit)
			unit.command_move(ai._muster.home_point())


## Fresh men go after the army as a group.
func _follow_up() -> void:
	if ai._attack_wave_units.is_empty() or not followers.is_empty():
		return
	var fresh: Array = _at_home().filter(func(unit: UnitBase) -> bool: return not ai._counter_raid.keeps(unit) and unit.hp >= unit.max_hp * WHOLE_SHARE and _is_in_shelter(unit))
	if fresh.size() < FOLLOW_GROUP:
		return
	followers = fresh
	ai._issue_attack_orders(fresh, _heart(ai._attack_wave_units))


## Who has caught up is one of them. The others go on to where the army is now.
func _join_followers(here: Vector2) -> void:
	for unit: UnitBase in followers.duplicate():
		if unit.global_position.distance_to(here) <= FIGHT_RADIUS:
			followers.erase(unit)
			ai._attack_wave_units.append(unit)
		elif unit.current_state == UnitBase.State.IDLE:
			unit.command_attack_move(here)


# --- Fighting ----------------------------------------------------------------------

## Orders for a fight. False when there is nobody left whom he may follow.
func _fight(men: Array, foes: Array) -> bool:
	if not origin.is_finite():
		origin = _middle(foes)
	var near: Array = foes.filter(func(foe: UnitBase) -> bool:
		return UnitBattleSense.tiles_on_ground(foe.global_position - origin) <= LEASH_TILES)
	if near.is_empty():
		_note_lure(men)
		return false
	fought_at = ai._game_time
	# Whom each of them strikes he finds himself, and better than from here:
	# orders in the middle of a fight only cost blows.
	var free: Array = men.filter(func(unit: UnitBase) -> bool:
		return unit.current_state == UnitBase.State.IDLE or unit.current_state == UnitBase.State.MOVING and (not unit.attack_move or unit.move_target.distance_to(origin) > FIGHT_RADIUS) \
			or unit.current_state == UnitBase.State.ATTACKING and is_instance_valid(unit.attack_target) and UnitBattleSense.tiles_on_ground(unit.attack_target.global_position - origin) > LEASH_TILES)
	if free.is_empty():
		return true
	for unit: UnitBase in free:
		unit.command_attack_move((ai._raiders._nearest(unit, near) as Node2D).global_position)
	return true


## They ran and he let them go. Twice in a minute, and he stays where he is.
func _note_lure(men: Array) -> void:
	for unit: UnitBase in men:
		if unit.current_state == UnitBase.State.ATTACKING and is_instance_valid(unit.attack_target):
			unit.command_stop()
	if not lures.is_empty() and ai._game_time - float(lures[-1]) < FIGHT_OVER_SECONDS or ai._game_time - fought_at > FIGHT_OVER_SECONDS:
		return
	lures = lures.filter(func(at: float) -> bool: return ai._game_time - at <= LURE_SECONDS)
	lures.append(ai._game_time)
	if lures.size() >= 2:
		stay_until = ai._game_time + STAY_SECONDS


# --- At home -------------------------------------------------------------------------

## Soldiers who belong to no party.
func _at_home() -> Array:
	return ai._get_fighting_units().filter(func(unit: UnitBase) -> bool:
		return unit not in ai._attack_wave_units and unit not in followers and unit not in ai._muster.front and unit not in ai._raid_units and unit not in ai._shrine.units and unit.current_state != UnitBase.State.GARRISONED)


func _shelter_place() -> Vector2:
	return ai._stand.shelter() if ai._stand.is_alarmed() else ai._muster.home_point()


func _shelter_radius() -> float:
	if ai._stand.is_alarmed():
		return ai._stand.shelter_radius(ai._get_fighting_units().size())
	return SHELTER_RADIUS + SHELTER_PER_MAN * ai._get_fighting_units().size()


func _is_in_shelter(unit: UnitBase) -> bool:
	return unit.global_position.distance_to(_shelter_place()) <= _shelter_radius() + 40.0


func _keep_home(threats: Array) -> void:
	var men: Array = _at_home()
	if not threats.is_empty():
		var place: Vector2 = _middle(threats)
		var foes: Array = threats.duplicate()
		for foe: UnitBase in _foes_near(place):
			if foe not in foes:
				foes.append(foe)
		ai._protect_villagers(threats, men)
		var fighters: Array = _who_answers(men, foes, place)
		if not fighters.is_empty() and _fight(fighters, foes):
			men = men.filter(func(unit: UnitBase) -> bool: return unit not in fighters)
		ai._last_strategy_decision = "base_defense" if not fighters.is_empty() else "hold_home"
	var shelter: Vector2 = _shelter_place()
	var radius: float = _shelter_radius()
	for unit: UnitBase in men:
		if not _is_in_shelter(unit) and (unit.current_state != UnitBase.State.MOVING or unit.move_target.distance_to(shelter) > radius + 40.0):
			ai._thinking.send(unit, ai._move_to_assembly_slot.bind(unit, shelter, radius))


## Who goes against the enemies at `place`. Nobody while they are too many, or
## while they only want him to come: then he waits under his arrows.
func _who_answers(men: Array, foes: Array, place: Vector2) -> Array:
	var against: float = ai._evaluate_units_strength(foes)
	var own: float = ai._evaluate_units_strength(men)
	var arrows: float = _arrows_at(place, true)
	# Whoever is in the fight already stays a little longer: going out and in
	# again costs the most.
	if against > (own + arrows) * (ARROWS_SHARE if arrows > 0.0 else HOME_SHARE) * (IN_IT_SHARE if ai._game_time - fought_at < 3.0 else 1.0):
		return []
	if ai._game_time < stay_until and arrows <= 0.0 and not _are_after_villagers(foes):
		return []
	if arrows <= 0.0 and not ai._stand.may_go_out(men, place, against):
		return []
	return men if own <= against * DETACHMENT_SHARE else _nearest_party(men, place, against * DETACHMENT_SHARE)


## The first of them at `place` who together have this strength.
func _nearest_party(men: Array, place: Vector2, strength: float) -> Array:
	var party: Array = men.duplicate()
	party.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		return a.global_position.distance_squared_to(place) / (a.speed * a.speed) < b.global_position.distance_squared_to(place) / (b.speed * b.speed))
	var sent: float = 0.0
	for index: int in party.size():
		sent += ai._evaluate_unit_combat_strength(party[index])
		if sent >= strength:
			return party.slice(0, index + 1)
	return party


# --- Setting off -----------------------------------------------------------------------

func _consider(threats: Array) -> void:
	var held: bool = _is_site_held() and not ai._momentum.is_finishing()
	# Half healed is good enough when the player's clock runs.
	var men: Array = _at_home().filter(func(unit: UnitBase) -> bool: return not ai._healing_ids.has(unit.get_instance_id()) or held and unit.hp >= unit.max_hp * ai.HEAL_JOIN_RATIO)
	if not _is_site_near() and not held and known_strength() < ai._evaluate_units_strength(men) * GREAT_SHARE and ai._raid_answer.try_strike(threats):
		task = Task.STRIKE
		goal = ai._attack_wave_target_position
		set_off_at = ai._game_time
		return
	var guard: Array = _guard_against(threats, men)
	men = men.filter(func(unit: UnitBase) -> bool: return unit not in guard and not ai._counter_raid.keeps(unit))
	if not threats.is_empty() and guard.is_empty() or men.size() < FEWEST or ai._stand.is_resting() and not held:
		return
	var health: float = 0.0
	for unit: UnitBase in men:
		health += unit.hp / maxf(1.0, unit.max_hp)
	var own: float = ai._evaluate_units_strength(men)
	var theirs: float = known_strength()
	if _is_site_due() and (_is_site_near() and own >= theirs * float(ai._plan.value("site_share", SITE_SHARE)) or held and own >= theirs * _held_share()) and ai._game_time - lost_at > BREATH_SECONDS:
		_set_off(men, ai._get_sacred_site().global_position, null, Task.SITE)
		return
	if health < men.size() * WHOLE_SHARE or men.filter(_is_in_shelter).size() < men.size() * TOGETHER_SHARE:
		return
	if _is_site_due() and own >= theirs * (SITE_CROWD_SHARE if men.size() >= SITE_CROWD else SITE_LATER_SHARE) and not ai._momentum.is_finishing():
		_set_off(men, ai._get_sacred_site().global_position, null, Task.SITE)
		return
	if held or not guard.is_empty():
		return  # Nothing else is worth a man now.
	if ai._game_time < float(ai._plan.value("first_attack_at", 160.0)):
		return
	var strong: bool = own >= theirs * (STRONG_SHARE if men.size() >= ai._get_attack_threshold() else GREAT_SHARE) and (men.size() >= ai._get_attack_threshold() or ai._has_launched_field_attack)
	var target: Dictionary = _choose(own, men)
	if target.is_empty():
		return
	if strong or men.size() >= SNEAK_LEAST and _is_army_far_from(target.position) and own >= 1.3 * known_near(target.position):
		_set_off(men, target.position, target.node, Task.STRIKE)


## Who stays at home against `threats` while the others go to the Site. Nobody:
## the threat keeps them all, or the Site is not his way to win.
func _guard_against(threats: Array, men: Array) -> Array:
	var site: Node2D = ai._get_sacred_site()
	if threats.is_empty() or site == null or not _is_site_due() or int(site.owning_player) != ai.player_id and not GameManager.has_research(ai.player_id, "plan_guardians"):
		return []
	var place: Vector2 = _middle(threats)
	var against: float = maxf(ai._evaluate_units_strength(threats), known_near(place, COMING_RADIUS, COMING_SECONDS))
	if ai._evaluate_units_strength(men) < GUARD_SHARE * against:
		return []
	return _nearest_party(men, place, against * DETACHMENT_SHARE)


## Whoever can fight, wherever he is, in one body, and the horn says so. Later
## others follow only as a group.
func _call_all() -> void:
	var site: Node2D = ai._get_sacred_site()
	var late: bool = float(site.victory_hold_time) - float(site.victory_timer) <= LAST_MOMENT_SECONDS
	if ai._get_fighting_units().size() < (FOLLOW_GROUP if called else 1 if late else LAST_CALL_MEN):
		return
	if not ai._counter_raid.is_on():
		ai._raid_units.clear()
	ai._shrine.units.clear()
	ai._healing_ids.clear()
	followers.clear()
	ai._clear_attack_wave()
	var men: Array = _at_home()
	if men.is_empty():
		return
	all_in = true  # The muster has no horn of its own for this.
	_set_off(men, ai._get_sacred_site().global_position, null, Task.SITE)
	if not called:
		called = true
		ai.ai_war_horn.emit(_middle(men))


func _set_off(men: Array, place: Vector2, node: Node, what: Task) -> void:
	for unit: UnitBase in men:
		ai._healing_ids.erase(unit.get_instance_id())
	if not ai._muster.begin(men, place, node):
		ai._send_attack(men, place)
		ai._begin_attack_wave(men, place, node)
	task = what
	goal = place
	set_off_at = ai._game_time
	origin = Vector2.INF
	ai._last_strategy_decision = "march_to_site" if what == Task.SITE else "full_attack"


## The player's hold runs out: everybody, now.
func _is_last_call() -> bool:
	var site: Node2D = ai._get_sacred_site()
	return _is_site_held() and float(site.victory_hold_time) - float(site.victory_timer) <= LAST_CALL_SECONDS


## The Sacred Site is the player's and his clock runs, or is about to.
func _is_site_held() -> bool:
	var site: Node2D = ai._get_sacred_site()
	return site != null and int(site.owning_player) == ai.enemy_id and site.victory_wake_remaining() <= 0.0


func _held_share() -> float:
	var site: Node2D = ai._get_sacred_site()
	return lerpf(1.0, SITE_HELD_SHARE, clampf(float(site.victory_timer) / maxf(1.0, float(site.victory_hold_time) - LAST_CALL_SECONDS), 0.0, 1.0))


## He goes for the Town Center: with the end in sight, or with a Siege engine
## that breaks its walls while the others keep the player's men off it.
func _storms_town(men: Array) -> bool:
	return ai._momentum.is_finishing() or ai._may_assault_town_centers() and (_is_winning(men) \
		or men.size() >= ai._get_attack_threshold() and men.any(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.SIEGE))


## A large army, and twice what he knows of.
func _is_winning(men: Array) -> bool:
	return men.size() >= SITE_CROWD and ai._evaluate_units_strength(men) >= known_strength() * ai._momentum.FINISH_RATIO


## Nobody can stop him: he does not wait at the Sacred Site for its clock but
## goes for the Town Center. Guardians stay, and so does everybody for the end.
func _goes_on_to_town(men: Array) -> bool:
	var site: Node2D = ai._get_sacred_site()
	return not GameManager.has_research(ai.player_id, "plan_guardians") and ai._may_assault_town_centers() and _is_winning(men) \
		and (site == null or int(site.owning_player) == ai.player_id and float(site.victory_hold_time) - float(site.victory_timer) > LAST_CALL_SECONDS) and not ai._momentum.town_center().is_empty()


## Shortly before and after the clock of the Sacred Site opens nobody goes elsewhere.
func _is_site_near() -> bool:
	var since: float = ai._game_time - SkirmishData.SACRED_VICTORY_WAKE_SECONDS
	return ai._get_sacred_site() != null and since >= -SITE_LEAD_SECONDS - 15.0 and since < 45.0


func _is_site_due() -> bool:
	var site: Node2D = ai._get_sacred_site()
	return site != null and site.victory_wake_remaining() <= SITE_LEAD_SECONDS


## What the army goes for: the Town Center when he can end it, else what pays,
## away from the player's soldiers, his arrows, and the place of the last defeat.
func _choose(own: float, men: Array) -> Dictionary:
	if _storms_town(men):
		var town: Dictionary = ai._momentum.town_center()
		if not town.is_empty():
			return town
	var arrows: Array[Vector2] = ai._raiders._arrows()
	var best: Dictionary = {}
	var best_score: float = -INF
	var places: Array = ai._raid_answer.seen_open.values()
	for entry: Dictionary in ai._enemy_memory.values():
		if entry.get("kind") == "building":
			places.append({"position": entry.position, "value": 450.0})
	for camp: BuildingBase in ai._get_buildings_of_type(BuildingData.BuildingType.RESOURCE_CAMP):
		var tile: Vector2i = ai._world_to_tile(camp.global_position)
		places.append({"position": ai._tile_to_world(Vector2i(tile.y, tile.x)), "value": 300.0})
	for entry: Dictionary in places:
		var place: Vector2 = entry.position
		var score: float = float(entry.value) - place.distance_to(ai._base_position) * 0.05
		score -= 600.0 * minf(2.0, known_near(place, FIGHT_RADIUS, 40.0) / maxf(1.0, own))
		if ai._raiders._is_under(place, arrows):
			score -= 400.0
		if lost_place.is_finite() and ai._game_time - lost_at < LOST_SECONDS and place.distance_to(lost_place) < LOST_PLACE_RADIUS:
			score -= 500.0
		if place.distance_to(ai._base_position) < 900.0:
			score -= 1000.0
		if score > best_score:
			best_score = score
			best = {"position": place, "node": null}
	return best if not best.is_empty() else ai._find_enemy_target_selection()


# --- At the goal -------------------------------------------------------------------------

func _stand_at_site() -> void:
	var site: Node2D = ai._get_sacred_site()
	if site == null:
		_come_home(ai._attack_wave_units.duplicate())
		return
	ai._last_strategy_decision = "defend_sacred_site" if int(site.owning_player) == ai.player_id else "capture_sacred_site"
	for unit: UnitBase in ai._attack_wave_units:
		if unit.current_state != UnitBase.State.ATTACKING and unit.global_position.distance_to(site.global_position) > SITE_RADIUS + 40.0:
			ai._thinking.send(unit, ai._move_to_assembly_slot.bind(unit, site.global_position, SITE_RADIUS, true))


## In the player's town with no soldier near: villagers first, then what burns.
## With the end in sight the Town Center.
func _raze(men: Array) -> void:
	ai._last_strategy_decision = "full_attack"
	var here: Vector2 = _middle(men)
	if _storms_town(men):
		var town: Dictionary = ai._momentum.town_center()
		var center: BuildingBase = town.get("node") as BuildingBase
		if not town.is_empty():
			goal = town.position
			ai._attack_wave_target_position = goal
			for unit: UnitBase in men:
				if center != null and unit.global_position.distance_to(goal) <= 640.0:
					if unit.attack_building_target != center and not is_instance_valid(unit.attack_target):
						unit.command_attack_building(center)
				elif unit.current_state == UnitBase.State.IDLE:
					unit.command_attack_move(goal)
			return
	var arrows: Array[Vector2] = ai._raiders._arrows()
	var prey: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy is Villager and enemy.global_position.distance_to(here) <= RAZE_RADIUS and not ai._raiders._is_under(enemy.global_position, arrows))
	var walls: Array = ai._get_visible_enemy_buildings().filter(func(building: BuildingBase) -> bool:
		return building.global_position.distance_to(here) <= RAZE_RADIUS and building.tower_attack_damage <= 0 and not ai._raiders._is_under(building.global_position, arrows))
	if here.distance_to(goal) > FIGHT_RADIUS and prey.is_empty():
		for unit: UnitBase in men:
			if unit.current_state == UnitBase.State.IDLE:
				unit.command_attack_move(goal)
		return
	if prey.is_empty() and walls.is_empty():
		var next: Dictionary = _choose(ai._evaluate_units_strength(men), men)
		if next.is_empty() or (next.position as Vector2).distance_to(goal) < ai.ATTACK_WAVE_ARRIVAL_RADIUS:
			_come_home(men)
			return
		goal = next.position
		ai._attack_wave_target_position = goal
		ai._issue_attack_orders(men, goal)
		return
	for index: int in men.size():
		var unit: UnitBase = men[index]
		if is_instance_valid(unit.attack_target):
			continue
		var next: Node2D = ai._raiders._nearest(unit, prey) if unit.unit_type == UnitData.UnitType.CAVALRY or index < prey.size() * 2 else null
		if next != null:
			unit.command_attack(next, false)
		elif not is_instance_valid(unit.attack_building_target) and not walls.is_empty():
			unit.command_attack_building(ai._raiders._nearest(unit, walls))


## The middle of most of them: a few who are far away do not move it.
static func _heart(units: Array) -> Vector2:
	var x: Array = units.map(func(unit: Node2D) -> float: return unit.global_position.x)
	var y: Array = units.map(func(unit: Node2D) -> float: return unit.global_position.y)
	x.sort()
	y.sort()
	return Vector2(x[x.size() / 2], y[y.size() / 2])


static func _middle(units: Array) -> Vector2:
	var total: Vector2 = Vector2.ZERO
	for unit: Node2D in units:
		total += unit.global_position
	return total / maxf(1.0, units.size())


## For the trace (AOEM_AI_TRACE).
func describe() -> String:
	var site: Node2D = ai._get_sacred_site()
	return "war=%s out=%d home=%d follow=%d raid=%d shrine=%d heal=%d own=%d known=%d all_in=%s gather=%s lost=%d charge=%d site=%s %d/%d" % [Task.keys()[task], ai._attack_wave_units.size(), _at_home().size(), followers.size(), ai._raid_units.size(), ai._shrine.units.size(), ai._healing_ids.size(),
		ai._evaluate_units_strength(_at_home()), known_strength(), all_in, ai._muster.phase, fights_lost, ai._last_stand.phase, site.owning_player if site != null else -9, site.victory_timer if site != null else 0, site.victory_hold_time if site != null else 0]


func capture() -> Dictionary:
	return {"task": task, "goal": goal, "all_in": all_in, "called": called, "set_off_at": set_off_at, "origin": origin, "fought_at": fought_at, "lures": lures.duplicate(), "stay_until": stay_until,
		"known": known.duplicate(true), "lost_place": lost_place, "lost_at": lost_at, "fights_lost": fights_lost, "followers": followers.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))}


## A save from before has an army out, and no word of what it wants.
func restore(saved: Dictionary) -> void:
	task = int(saved.get("task", Task.HOME)) as Task
	goal = saved.get("goal", Vector2.INF)
	all_in = bool(saved.get("all_in", false))
	called = bool(saved.get("called", false))
	set_off_at = float(saved.get("set_off_at", -INF))
	origin = saved.get("origin", Vector2.INF)
	fought_at = float(saved.get("fought_at", -INF))
	lures = saved.get("lures", [])
	stay_until = float(saved.get("stay_until", -INF))
	known = saved.get("known", {})
	lost_place = saved.get("lost_place", Vector2.INF)
	lost_at = float(saved.get("lost_at", -INF))
	followers = (saved.get("followers", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	fights_lost = int(saved.get("fights_lost", 0))
