extends RefCounted
## Easy: a rival who is gentle, but alive. A few of his men visit the player's
## town, and the horn says so before they are there. After a lost battle nobody
## walks into the fight alone any more: his new men wait for each other under the
## arrows of his Town Center and come out together. How many soldiers the player
## has decides only whether he comes and with how many, never where to.
## Medium and Hard do without all of this.

## Nobody visits a player with fewer soldiers than this, or earlier.
const VISIT_FROM: float = 150.0
const STRONG_PLAYER: int = 6
const VERY_STRONG_PLAYER: int = 12
## With so many soldiers this early he is no beginner: two or three come sooner.
const EARLY_FROM: float = 85.0
const EARLY_PLAYER: int = 8
const VISITORS: int = 3
const MOST_VISITORS: int = 6
## Attacked at home he sends no more than two, or three out of so many.
const FEWEST_VISITORS: int = 2
const MEN_FOR_THREE: int = 8
## From the end of one visit to the next.
const VISIT_REST: float = 100.0
## They met an army before the horn sounded, and nobody has noticed: they try again.
const TRY_AGAIN: float = 30.0
## They have so long for the way, and so long for what they came for.
const LONGEST_WAY: float = 130.0
const STAY_SECONDS: float = 40.0
const ARRIVED: float = 260.0
const SEES: float = 320.0
## On the way they only mind who comes this near.
const MEETS: float = 230.0
## Half way they are this far beside the straight line, where armies march.
const BESIDE: Array[float] = [750.0, 550.0, 350.0]

## So many lost within so many seconds, and no more than so many left.
const LOST_MEN: int = 4
const LOST_SECONDS: float = 45.0
const FEW_LEFT: int = 2
const GATHER_LEAST: int = 5
const GATHER_MOST: int = 10
const GATHER_SECONDS: float = 45.0
const GATHER_LATE_LEAST: int = 4
## Without so many by then nobody comes out.
const GATHER_GIVES_UP: float = 80.0
const BREATHS: int = 2
const BREATH_REST: float = 60.0
## The last charge does not follow on the heels of those who came out.
const CHARGE_WAITS: float = 25.0
## They never have more than this share of the strength the player has there.
const FAIR_SHARE: float = 0.7
## Against so few that this is fewer than so many men they wait for a better moment.
const FEWEST_TOGETHER: int = 3
const TOWN: float = 620.0
const SALLY_SECONDS: float = 45.0
const SHELTER: float = 130.0
## With so little wood and so much food villagers go to the woods.
const LITTLE_WOOD: int = 150
const MUCH_FOOD: int = 250
const SPARE_WOOD: int = 180

var ai: AIController
## `ai._raid_units` are on a visit. Everybody else leaves them alone, and the save keeps them.
var visiting: bool = false
var goal: Vector2 = Vector2(-1, -1)
## A place beside the straight way, INF once they have passed it.
var way: Vector2 = Vector2.INF
var set_off_at: float = -INF
var there_since: float = INF
var visits: int = 0
var visit_over_at: float = -INF
var _horn_due: bool = false
## When his soldiers of the last seconds fell.
var losses: Array = []
## INF: nobody gathers.
var gathers_since: float = INF
var breaths: int = 0
var breath_over_at: float = -INF
## Those who came out together, and since when.
var sally: Array = []
var sally_since: float = -INF
var _next_visit_at: float = -INF


func _init(controller: AIController) -> void:
	ai = controller


func active() -> bool:
	return ai.difficulty == AIController.Difficulty.EASY and ai._last_stand.main != null and not ai._uses_compact_population_policy() and GameManager.get_match_mode() == SkirmishData.MatchMode.STANDARD


## Once per decision, after the last charge had its say. True while he gathers or
## comes out: then nobody else gives his soldiers orders.
func tick(threats: Array) -> bool:
	if not active():
		return false
	ai._raid_answer._remember_open_targets()
	_visit(threats)
	if not sally.is_empty():
		return _follow_sally(threats)
	if is_gathering():
		return _gather(threats)
	if _has_lost_a_battle():
		gathers_since = ai._game_time
		ai._clear_attack_wave()
		ai._release_objective_units()
		return _gather(threats)
	return false


func note_loss(unit: UnitBase) -> void:
	if active() and unit.damage > 0.0 and unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT]:
		losses.append(ai._game_time)


func is_gathering() -> bool:
	return is_finite(gathers_since)


func is_catching_breath() -> bool:
	return active() and (is_gathering() or not sally.is_empty())


## The last charge waits for this, and for the first time he may still do it.
func comes_again() -> bool:
	if not active() or is_catching_breath():
		return active()
	return breaths == 0 and _may_gather() or ai._game_time - breath_over_at < CHARGE_WAITS and not ai._last_stand._is_town_half_down()


## He visits a player who can take it, and then sends no other wave.
func visits_player() -> bool:
	return active() and (visiting or _player_soldiers().size() >= STRONG_PLAYER or ai._game_time < _next_visit_at)


func leads(unit: Variant) -> bool:
	return visiting and unit in ai._raid_units


func wants_wood() -> bool:
	var food: int = ResourceManager.get_resource(ai.player_id, "food")
	return active() and food >= MUCH_FOOD and ResourceManager.get_resource(ai.player_id, "wood") < maxi(LITTLE_WOOD, food / 2)


## What lies around becomes Houses, Farms and a Camp: more to see and to raid.
func add_buildings(targets: Dictionary, villagers: int) -> void:
	if not active() or ai._is_under_pressure or ResourceManager.get_resource(ai.player_id, "wood") < SPARE_WOOD:
		return
	for row: Array in [[BuildingData.BuildingType.HOUSE, villagers / 4], [BuildingData.BuildingType.FARM, villagers / 3], [BuildingData.BuildingType.RESOURCE_CAMP, 3]]:
		targets[row[0]] = maxi(int(targets.get(row[0], 0)), int(row[1]))


# --- Visits ---------------------------------------------------------------------

func _visit(threats: Array) -> void:
	if not visiting:
		if _may_visit():
			_set_off(_visitors(threats), _choose_goal())
		return
	ai._raid_units = ai._raid_units.filter(func(unit: Variant) -> bool:
		return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD and unit not in ai._objective_units)
	if ai._raid_units.is_empty():
		_end_visit()
	else:
		_lead_visit()


func _may_visit() -> bool:
	if ai._game_time < (EARLY_FROM if _player_soldiers().size() >= EARLY_PLAYER else VISIT_FROM) or ai._game_time < _next_visit_at or is_catching_breath() or ai._attack_in_progress or not ai._objective_units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.damage > 0.0).is_empty():
		return false
	var main: Node = ai._last_stand.main
	if main._guided_opening_active or _player_soldiers().size() < STRONG_PLAYER or ai._last_stand.phase == ai._last_stand.Phase.FLAG:
		return false
	ai._raid_units.clear()  # Whoever is left of the guided start.
	return true


## Who goes, [] when he cannot spare enough.
func _visitors(threats: Array) -> Array:
	var men: Array = ai._get_fighting_units().filter(func(unit: UnitBase) -> bool:
		return unit.unit_type != UnitData.UnitType.SIEGE and unit.current_state != UnitBase.State.GARRISONED and unit.hp >= unit.max_hp * 0.6)
	var most: int = mini(MOST_VISITORS, VISITORS + visits + int(_player_soldiers().size() >= VERY_STRONG_PLAYER))
	var least: int = VISITORS
	if ai._game_time < VISIT_FROM:
		most = VISITORS
		least = FEWEST_VISITORS
	if not threats.is_empty() or _foes_in_town().size() >= VISITORS:
		most = VISITORS if men.size() >= MEN_FOR_THREE else FEWEST_VISITORS
		least = FEWEST_VISITORS
	# Somebody stays at home, and nobody rides after villagers.
	var count: int = mini(most, men.size() - 1)
	if count < least:
		return []
	men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return _readiness(a) < _readiness(b))
	return men.slice(0, count)


func _readiness(unit: UnitBase) -> float:
	return unit.global_position.distance_to(ai._base_position) + (2000.0 if unit.current_state == UnitBase.State.ATTACKING else 0.0) + (4000.0 if unit.unit_type == UnitData.UnitType.CAVALRY else 0.0)


## The outermost House, Farm or Camp he has seen, every other time a shrine that
## pays the player, else the woods beside the player's town: both have the same.
func _choose_goal() -> Vector2:
	var places: Array = _known_places()
	var held: Array = ai.game_map.shrines.filter(func(shrine: Node2D) -> bool: return int(shrine.owning_player) == ai.enemy_id)
	if not held.is_empty() and visits % 2 == 1:
		places = held.map(func(shrine: Node2D) -> Vector2: return shrine.global_position)
	if places.is_empty():
		return ai._raiders.find_target()
	return _outermost(places)


func _known_places() -> Array:
	var arrows: Array[Vector2] = ai._raiders._arrows()
	return ai._raid_answer.seen_open.values().filter(func(entry: Dictionary) -> bool:
		return bool(entry.building) and _is_his_place(entry.position) and not ai._raiders._is_under(entry.position, arrows)).map(func(entry: Dictionary) -> Vector2: return entry.position)


func _player_home() -> Vector2:
	return ai._tile_to_world(ai._get_symmetric_enemy_spawn_tile())


func _is_his_place(place: Vector2) -> bool:
	return place.distance_to(_player_home()) < place.distance_to(ai._base_position)


func _outermost(places: Array) -> Vector2:
	var best: Vector2 = places[0]
	for place: Vector2 in places:
		if place.distance_squared_to(_player_home()) > best.distance_squared_to(_player_home()):
			best = place
	return best


func _set_off(men: Array, to: Vector2) -> bool:
	if men.is_empty() or to == Vector2(-1, -1):
		return false
	visiting = true
	visits += 1
	goal = to
	set_off_at = ai._game_time
	there_since = INF
	_horn_due = true
	ai._raid_units = men.duplicate()
	way = _around(goal)
	for unit: UnitBase in men:
		unit.stance = UnitBase.Stance.AGGRESSIVE
		unit.command_move(way if way.is_finite() else goal)
	ai.ai_attack_launched.emit(ai._raid_units, goal)
	ai._last_strategy_decision = "visit"
	return true


## Beside the straight line, on the side where he sees fewer of the player's men.
func _around(target: Vector2) -> Vector2:
	var middle: Vector2 = (ai._base_position + target) * 0.5
	var beside: Vector2 = (target - ai._base_position).orthogonal().normalized()
	var foes: Array = ai._get_visible_enemies()
	var left: int = foes.filter(func(foe: UnitBase) -> bool: return (foe.global_position - middle).dot(beside) > 0.0).size()
	if left * 2 > foes.size() or left * 2 == foes.size() and visits % 2 == 0:
		beside = -beside
	for distance: float in BESIDE:
		for side: float in [1.0, -1.0]:
			var place: Vector2 = middle + beside * distance * side
			if ai.game_map.is_world_point_walkable(place):
				return place
	return Vector2.INF


func _lead_visit() -> void:
	var men: Array = ai._raid_units
	var here: Vector2 = ai._average_node_position(men)
	if way.is_finite() and here.distance_to(way) <= ai._raiders.WAY_REACHED:
		way = Vector2.INF
		for unit: UnitBase in men:
			unit.command_move(goal)
	if _horn_due and ai._get_closest_wave_distance(men, goal) <= AIController.EASY_HORN_DISTANCE:
		_horn_due = false
		ai.ai_war_horn.emit(here)
	var away: bool = here.distance_to(ai._base_position) > TOWN
	var foes: Array = _soldiers_near(here, SEES if there_since < INF else MEETS) if away else []
	var against: float = ai._evaluate_units_strength(foes)
	if against > 60.0 and against > ai._evaluate_units_strength(men) * AIController.EASY_OUTMATCHED_RATIO:
		_turn_back()
		return
	if there_since == INF and here.distance_to(goal) <= ARRIVED:
		there_since = ai._game_time
	if ai._game_time - there_since > STAY_SECONDS or there_since == INF and ai._game_time - set_off_at > LONGEST_WAY:
		_turn_back()
		return
	for unit: UnitBase in men:
		_busy(unit, foes)


## A soldier who comes is fought, then something of the player's burns.
func _busy(unit: UnitBase, foes: Array) -> void:
	if unit.current_state == UnitBase.State.ATTACKING and is_instance_valid(unit.attack_target) and not unit.attack_target is Villager:
		return
	if not foes.is_empty():
		unit.command_attack_move((ai._raiders._nearest(unit, foes) as Node2D).global_position)
		return
	if there_since == INF and unit.global_position.distance_to(goal) > ARRIVED:
		if unit.current_state != UnitBase.State.MOVING:
			unit.command_move(way if way.is_finite() else goal)
		return
	if is_instance_valid(unit.attack_building_target) and not BuildingFire.is_burning(unit.attack_building_target):
		return
	var next: BuildingBase = ai._raiders._nearest(unit, ai._raiders._tinder(unit.global_position))
	if next != null:
		unit.command_attack_building(next)
	elif unit.global_position.distance_to(goal) > ai._raiders.SHRINE_RADIUS:
		if unit.current_state != UnitBase.State.MOVING:
			unit.command_move(goal)
	elif unit.current_state == UnitBase.State.ATTACKING:
		unit.command_stop()


func _turn_back() -> void:
	for unit: UnitBase in ai._raid_units:
		unit.command_move(ai._staging_point)
	ai._last_strategy_decision = "visit_over"
	_end_visit()


func _end_visit() -> void:
	visiting = false
	way = Vector2.INF
	visit_over_at = ai._game_time
	_next_visit_at = visit_over_at + (TRY_AGAIN if _horn_due else VISIT_REST)
	visits -= int(_horn_due)
	ai._last_field_attack_time = ai._game_time
	ai._raid_units.clear()


# --- A second breath ---------------------------------------------------------------

func _has_lost_a_battle() -> bool:
	losses = losses.filter(func(at: float) -> bool: return ai._game_time - at <= LOST_SECONDS)
	if not _may_gather():
		return false
	var lost: bool = losses.size() >= LOST_MEN
	return lost and _at_home().size() <= FEW_LEFT or ai._last_stand._is_beaten() and (lost or ai._last_stand._is_struck())


func _may_gather() -> bool:
	return breaths < BREATHS and ai._game_time - breath_over_at >= BREATH_REST and not ai._last_stand.charged and not ai._last_stand._is_town_half_down() and _has_somebody_to_train_men()


func _has_somebody_to_train_men() -> bool:
	return ai._my_buildings.any(func(building: Variant) -> bool:
		return is_instance_valid(building) and building.state == BuildingBase.State.ACTIVE and building.building_type in [BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE])


func _at_home() -> Array:
	return ai._get_fighting_units().filter(func(unit: UnitBase) -> bool: return not leads(unit))


func _gather(threats: Array) -> bool:
	var men: Array = _at_home()
	var since: float = ai._game_time - gathers_since
	var foes: Array = _foes_in_town()
	var ready: Array = men.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(ai._muster.home_point()) <= SHELTER * 2.0)
	var enough: int = clampi(ceili(foes.size() * 0.5), GATHER_LEAST, GATHER_MOST)
	# With nobody in his town they go visiting, but not while others are out there.
	var may_go: bool = not foes.is_empty() or not visiting
	if may_go and (ready.size() >= enough or since >= GATHER_SECONDS and ready.size() >= GATHER_LATE_LEAST):
		var party: Array = _fair_share(ready, ai._evaluate_units_strength(foes if not foes.is_empty() else _player_soldiers()))
		if party.size() >= FEWEST_TOGETHER:
			_come_out(men, party, foes)
			return true
	if since >= GATHER_GIVES_UP or not _has_somebody_to_train_men() and men.size() < GATHER_LATE_LEAST or ai._last_stand._is_town_half_down():
		_end_breath(men)
		return false
	ai._next_economy_rebalance_time = minf(ai._next_economy_rebalance_time, ai._game_time)
	if not threats.is_empty():
		ai._protect_villagers(threats, men)
	_shelter(men)
	ai._last_strategy_decision = "gather_breath"
	return true


## Under the arrows, and nobody lets himself be drawn away from there.
func _shelter(men: Array) -> void:
	var place: Vector2 = ai._muster.home_point()
	for unit: UnitBase in men:
		unit.stance = UnitBase.Stance.STAND_GROUND
		if unit.global_position.distance_to(place) > SHELTER + 40.0 and (unit.current_state != UnitBase.State.MOVING or unit.attack_move or unit.move_target.distance_to(place) > SHELTER + 40.0):
			ai._thinking.send(unit, ai._move_to_assembly_slot.bind(unit, place, SHELTER))


func _come_out(men: Array, party: Array, foes: Array) -> void:
	breaths += 1
	gathers_since = INF
	losses.clear()
	for unit: UnitBase in men:
		unit.stance = UnitBase.Stance.AGGRESSIVE
	if foes.is_empty():
		# The player has gone home, and they go after him.
		breath_over_at = ai._game_time
		_set_off(party.slice(0, MOST_VISITORS), _choose_goal())
		return
	sally = party
	sally_since = ai._game_time
	ai.ai_war_horn.emit(ai._average_node_position(sally))
	ai.ai_attack_launched.emit(sally, _middle_of_choppers(foes))
	_strike(sally, foes)


## The first men whose strength together is no more than that share.
func _fair_share(men: Array, against: float) -> Array:
	var party: Array = []
	var strength: float = 0.0
	for unit: UnitBase in men.slice(0, GATHER_MOST):
		strength += ai._evaluate_unit_combat_strength(unit)
		if strength > against * FAIR_SHARE:
			break
		party.append(unit)
	return party


func _follow_sally(threats: Array) -> bool:
	sally = sally.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD)
	var foes: Array = _foes_in_town()
	if sally.is_empty() or foes.is_empty() or ai._game_time - sally_since > SALLY_SECONDS:
		_end_breath(_at_home())
		return false
	_strike(sally.filter(func(unit: UnitBase) -> bool:
		return unit.current_state in [UnitBase.State.IDLE, UnitBase.State.MOVING] and not unit.attack_move), foes)
	if not threats.is_empty():
		ai._protect_villagers(threats, sally)
	_shelter(_at_home().filter(func(unit: UnitBase) -> bool: return unit not in sally))
	ai._last_strategy_decision = "come_out"
	return true


func _strike(men: Array, foes: Array) -> void:
	var place: Vector2 = _middle_of_choppers(foes)
	for unit: UnitBase in men:
		unit.command_attack_move(place)


func _end_breath(men: Array) -> void:
	breaths += int(is_gathering())
	gathers_since = INF
	breath_over_at = ai._game_time
	sally.clear()
	for unit: UnitBase in men:
		unit.stance = UnitBase.Stance.AGGRESSIVE


## Where one of those who strike his buildings stands, else the one nearest to his town.
func _middle_of_choppers(foes: Array) -> Vector2:
	var choppers: Array = foes.filter(func(foe: UnitBase) -> bool: return foe.current_state == UnitBase.State.ATTACKING and is_instance_valid(foe.attack_building_target))
	var best: Vector2 = Vector2.INF
	for foe: UnitBase in (choppers if not choppers.is_empty() else foes):
		if foe.global_position.distance_squared_to(ai._base_position) < best.distance_squared_to(ai._base_position):
			best = foe.global_position
	return best


# --- What he sees ----------------------------------------------------------------------

func _soldiers_near(place: Vector2, radius: float) -> Array:
	return ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.damage > 0.0 and enemy.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT] and enemy.global_position.distance_to(place) <= radius)


func _foes_in_town() -> Array:
	var foes: Array = _soldiers_near(ai._base_position, TOWN)
	for foe: UnitBase in ai._find_defense_threats():
		if foe not in foes and foe.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT]:
			foes.append(foe)
	return foes


func _player_soldiers() -> Array:
	return ai._last_stand._player_fighters()


func capture() -> Dictionary:
	return {"visiting": visiting, "goal": goal, "way": way, "set_off_at": set_off_at, "there_since": there_since, "visits": visits, "visit_over_at": visit_over_at, "next_visit_at": _next_visit_at, "horn_due": _horn_due,
		"losses": losses.duplicate(), "gathers_since": gathers_since, "breaths": breaths, "breath_over_at": breath_over_at,
		"sally": sally.filter(func(unit: Variant) -> bool: return is_instance_valid(unit)), "sally_since": sally_since}


## After the raiders, who bring the visitors.
func restore(saved: Dictionary) -> void:
	visiting = bool(saved.get("visiting", false))
	goal = saved.get("goal", Vector2(-1, -1))
	way = saved.get("way", Vector2.INF)
	set_off_at = float(saved.get("set_off_at", -INF))
	there_since = float(saved.get("there_since", INF))
	visits = int(saved.get("visits", 0))
	visit_over_at = float(saved.get("visit_over_at", -INF))
	_next_visit_at = float(saved.get("next_visit_at", -INF))
	_horn_due = bool(saved.get("horn_due", false))
	losses = saved.get("losses", [])
	gathers_since = float(saved.get("gathers_since", INF))
	breaths = int(saved.get("breaths", 0))
	breath_over_at = float(saved.get("breath_over_at", -INF))
	sally = (saved.get("sally", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	sally_since = float(saved.get("sally_since", -INF))
