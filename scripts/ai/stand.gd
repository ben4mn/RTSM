extends RefCounted
## How the Mason stands when somebody comes for him. As soon as he sees more
## soldiers on their way than he has (Hard), or is hit (Medium too), he calls
## his men home, lets every Barracks work without a pause and saves for nothing.
## They stand close to the Town Center and go out together. His villagers do not
## sit inside for minutes: they work where no raider is, first of all for what
## the next soldier costs. Afterwards a Watch Tower stands where he was hit, and
## while the raiders are still at his place a few men ride round them to theirs.

## Soldiers seen this lately and this near to his town are on their way to it.
const SEEN_SECONDS: float = 12.0
const COMING_WAY: float = 2700.0
## More than this share of his own strength alarms him, and for so long after.
const ALARM_SHARE: float = 0.6
const ALARM_SECONDS: float = 20.0
## He is calm again with this much more than he knows of.
const CALM_SHARE: float = 1.3
const PRESSED_SHARE: float = 0.6
## Close around the Town Center, within its arrows.
const CLOSE_RADIUS: float = 125.0
const CLOSE_PER_MAN: float = 2.0
## A Town Center with nobody inside is worth so many Warriors, and each arrow more.
const TOWN_WARRIORS: float = 1.0
const ARROW_WARRIORS: float = 0.4
## So near to the Town Center raiders are under its arrows, or soon will be:
## then enough hands stay inside for a full volley.
const AT_TOWN: float = 260.0
## A villager who has hidden this long looks for other work, no nearer to a raider than SAFE_WAY.
const HIDE_SECONDS: float = 4.0
const SAFE_WAY: float = 270.0
## Under the arrows of the Town Center, on the side where nobody stands, less is enough.
const SAFE_UNDER_ARROWS: float = 170.0
const ARROWS_WAY: float = 180.0
const FARTHEST_WORK: float = 1500.0
const SENT_PER_DECISION: int = 3
## Directions in which he looks for it, away from the raiders first.
const TURNS: Array[float] = [0.0, 0.9, -0.9, 1.8, -1.8, 2.7]
const LOOK_WAYS: Array[float] = [160.0, 420.0, 800.0]
## What stays for soldiers of each kind of resource, and what is plenty.
const FOR_SOLDIERS: Dictionary = {"food": 100, "wood": 60}
const PLENTY: int = 250
## The second age is bought in an alarm when the Barracks have work, or so long after it was due.
const AGE_WAITS_SECONDS: float = 45.0
const AGE_IN_REACH: int = 100
const UPGRADES: Array[String] = ["man_at_arms", "crossbowman"]
const UPGRADE_MISSING: int = 150
## A Watch Tower goes up this near to the last hit, while that is this fresh.
const TOWER_SECONDS: float = 120.0
const TOWER_FREE_WAY: float = 330.0
## Round the raiders to their place: not before so long an alarm, and not again so soon.
const RIDE_AFTER: float = 20.0
const RIDE_EVERY: float = 60.0
const RIDERS: int = 4
const STRONG_RIDERS: int = 5
const STRONG_SHARE: float = 2.5
const RIDE_LEAST: int = 3
## Not before this, and only while he is the stronger. On Hard a few ride once
## also when nobody came: then their army may be at home. Far beside the middle,
## where their new men walk.
const RIDE_FROM: float = 150.0
const RIDE_ALONG: float = 0.5
const RIDE_BESIDE: Array[float] = [900.0, 600.0]
## Beyond his arrows he fights only with this much more than he saw there.
const OPEN_FIELD_SHARE: float = 1.0
## With so many villagers in hiding waiting costs more than a fight.
const HUNGRY: int = 6
const HUNGRY_SHARE: float = 0.8
## After a raid he goes for no Site with fewer men.
const REST_SECONDS: float = 60.0
const FEWEST_FOR_SITE: int = 12
## One worker changes his work so often, from what is plenty to what is short.
const SHIFT_EVERY: float = 3.0
const SHIFT_SECONDS: float = 120.0
const SHORT: int = 60
const KEEP_HOME: int = 5
const RIDE_TURNS_SHARE: float = 0.7

var ai: AIController
var alarmed_at: float = -INF
var alarm_until: float = -INF
var rode_at: float = -INF
var hit_place: Vector2 = Vector2.INF
var hit_at: float = -INF
## Villagers inside or in flight: instance id -> since when.
var hiding: Dictionary = {}
var _shifted_at: float = -INF


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return ai._plan.is_active() and ai._plan.id == ai._plan.Id.MASON and ai._war.enabled()


func is_alarmed() -> bool:
	return enabled() and ai._game_time < alarm_until


## Once per decision, before anything is spent.
func tick(threats: Array) -> void:
	if not enabled():
		return
	var now: float = ai._game_time
	var hit: bool = now - ai._raid_answer.last_hit < ai._raid_answer.HIT_MEMORY_SECONDS
	if hit and not ai._raid_answer.hit_spots.is_empty():
		hit_place = ai._raid_answer.hit_spots[-1].position
		hit_at = now
	var own: float = own_strength()
	var coming: float = strength_coming()
	var at_home: float = ai._evaluate_units_strength(threats)
	var sees: bool = ai.difficulty == AIController.Difficulty.HARD and coming > own * ALARM_SHARE
	if sees or at_home > own * ALARM_SHARE or hit and at_home > 0.0:
		if now >= alarm_until:
			alarmed_at = now
		alarm_until = now + ALARM_SECONDS
	elif is_alarmed() and at_home <= 0.0 and own > ai._war.known_strength() * CALM_SHARE:
		alarm_until = now
	_note_hiding()


## All his soldiers, wherever they are.
func own_strength() -> float:
	return ai._evaluate_units_strength(ai._get_fighting_units())


## What he lately saw on his side of the map.
func strength_coming() -> float:
	return ai._war.known_near(ai._base_position, COMING_WAY, SEEN_SECONDS)


func is_outnumbered() -> bool:
	return own_strength() < maxf(strength_coming(), ai._war.known_near(ai._base_position, COMING_WAY, ALARM_SECONDS))


# --- What he spends on -------------------------------------------------------------

## Soldiers before villagers while they are too few.
func wants_soldiers_first() -> bool:
	return is_alarmed() and is_outnumbered() and not is_age_in_reach()


## The next age is close, and everything but soldiers waits for it.
func is_age_in_reach() -> bool:
	return is_alarmed() and GameManager.get_player_age(ai.player_id) == 1 and ai._game_time >= ai._get_age_up_target_time(2) \
		and ResourceManager.get_resource(ai.player_id, "food") >= int(GameManager.get_age_up_cost(ai.player_id, 2).get("food", 0)) - AGE_IN_REACH and _has_work()


func may_age_up() -> bool:
	return not is_alarmed() or not is_outnumbered() or _has_work() or ai._game_time >= ai._get_age_up_target_time(GameManager.get_player_age(ai.player_id) + 1) + AGE_WAITS_SECONDS


## Every Barracks trains somebody, or cannot for want of wood.
func _has_work() -> bool:
	if ResourceManager.get_resource(ai.player_id, "wood") < int(UnitData.get_unit_cost(UnitData.UnitType.INFANTRY, ai.player_id).get("wood", 0)):
		return true
	return ai._get_buildings_of_type(BuildingData.BuildingType.BARRACKS).all(func(barracks: BuildingBase) -> bool:
		return barracks.state != BuildingBase.State.ACTIVE or barracks.get_production_queue() == null or barracks.get_production_queue().get_queue_size() > 0)


## A building may be paid for when enough is left for the next soldiers. A House
## only counts as needed when nobody else fits in.
func may_build(building_type: int) -> bool:
	if building_type == BuildingData.BuildingType.TOWN_CENTER and is_pressed():
		return false
	if not is_alarmed():
		return true
	if building_type == BuildingData.BuildingType.HOUSE:
		return not GameManager.can_reserve_population(ai.player_id, 2)
	var left: int = ResourceManager.get_resource(ai.player_id, "wood") - int(BuildingData.get_building_cost(building_type, ai.player_id).get("wood", 0))
	return left >= (0 if building_type in [BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.WATCH_TOWER] and not is_short() else int(FOR_SOLDIERS.wood))


## On Hard: an army stands against him. Then soldiers without a limit, and no
## second Town Center until he has clearly more than they.
func is_pressed() -> bool:
	return enabled() and ai.difficulty == AIController.Difficulty.HARD and ai._war.known_strength() > own_strength() * PRESSED_SHARE


## He could not pay the next soldier.
func is_short() -> bool:
	return FOR_SOLDIERS.keys().any(func(kind: String) -> bool: return ResourceManager.get_resource(ai.player_id, kind) < int(FOR_SOLDIERS[kind]) / 2)


## Gold that lies there while men are needed: he pays more than usual.
func may_hire_at(price: int) -> bool:
	return is_alarmed() and is_outnumbered() and ResourceManager.get_resource(ai.player_id, "gold") >= price


## On Hard, in calm: the better kind of soldier is nearly paid for and helps
## more than the next men would. They wait a few seconds for it.
func waits_for_upgrade() -> bool:
	if not enabled() or ai.difficulty != AIController.Difficulty.HARD or is_alarmed() or GameManager.get_player_age(ai.player_id) < 2:
		return false
	for id: String in UPGRADES:
		var definition: Dictionary = TechData.get_research_definition(id)
		if GameManager.has_research(ai.player_id, id) or ai._growth._upgrade_worth(id, definition) < 1.0 or ai._saving_for_age_up and not ai._growth.is_bargain(id, definition):
			continue
		if not ai._get_buildings_of_type(int(definition.building_type)).any(func(building: BuildingBase) -> bool: return building.state == BuildingBase.State.ACTIVE and not building.is_researching()):
			continue
		var missing: int = 0
		for kind: String in definition.cost:
			missing += maxi(0, int(definition.cost[kind]) - ResourceManager.get_resource(ai.player_id, kind))
		if missing <= UPGRADE_MISSING:
			return true
	return false


# --- Villagers ---------------------------------------------------------------------

func _note_hiding() -> void:
	var now: float = ai._game_time
	var inside: Dictionary = {}
	for unit: Variant in ai._my_units:
		if is_instance_valid(unit) and unit is Villager and (unit.current_state == UnitBase.State.GARRISONED or unit.is_auto_recovering()):
			inside[unit.get_instance_id()] = hiding.get(unit.get_instance_id(), now)
	hiding = inside


## The bell only when they come for the Town Center itself.
func may_ring(threats: Array) -> bool:
	return not enabled() or threats.any(func(foe: Node2D) -> bool: return foe.global_position.distance_to(ai._base_position) <= AT_TOWN)


## Those who have hidden long enough go to work somewhere else.
func send_to_work() -> void:
	if not enabled() or hiding.is_empty():
		return
	var foes: Array[Vector2] = _foes_near_home()
	if foes.is_empty() and not ai._get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER).any(func(town: BuildingBase) -> bool: return town.bell_active):
		return  # They go back by themselves.
	var stay: int = Garrison.MAX_BONUS_ARROWS if foes.any(func(foe: Vector2) -> bool: return foe.distance_to(ai._base_position) <= AT_TOWN) else 0
	var waiting: Array = hiding.keys().filter(func(id: int) -> bool: return ai._game_time - float(hiding[id]) >= HIDE_SECONDS)
	var places: Dictionary = {}
	for index: int in mini(SENT_PER_DECISION, waiting.size() - stay):
		var villager: Villager = instance_from_id(waiting[index]) as Villager
		if villager == null or villager.current_state == UnitBase.State.DEAD:
			continue
		ai._thinking.send(villager, _send_one.bind(villager, _needs()[index % 2], foes))
		hiding[waiting[index]] = ai._game_time


## While a raid is fresh: one worker from what lies there to what soldiers want for.
func shift_worker() -> void:
	var now: float = ai._game_time
	if not enabled() or now - _shifted_at < SHIFT_EVERY or not is_alarmed() and now - hit_at > SHIFT_SECONDS:
		return
	var short: String = ""
	var plenty: String = ""
	for kind: String in ["wood", "food"]:
		if ResourceManager.get_resource(ai.player_id, kind) < SHORT and short == "":
			short = kind
	for kind: String in ["gold", "food", "wood"]:
		if ResourceManager.get_resource(ai.player_id, kind) >= PLENTY:
			plenty = kind
	if short == "" or plenty == "" or int(ai._get_economy_work_counts()[plenty]) <= 3:
		return
	_shifted_at = now
	for villager: UnitBase in ai._get_villagers():
		if villager is Villager and villager.get_economy_task() == plenty and not hiding.has(villager.get_instance_id()):
			ai._thinking.send(villager, _send_one.bind(villager, short, _foes_near_home()))
			return


## What the next soldiers want for most, then the other.
func _needs() -> Array[String]:
	var food: int = ResourceManager.get_resource(ai.player_id, "food")
	var wood: int = ResourceManager.get_resource(ai.player_id, "wood")
	if wood >= PLENTY and food >= PLENTY:
		return ["gold", "food"]
	var first: String = "wood" if wood * 2 < food else "food"
	var other: String = "food" if first == "wood" else "wood"
	return [first, other if ResourceManager.get_resource(ai.player_id, other) < PLENTY else first]


## One look at the map in each step (Thinking): around the town, on the far side
## and near home first, then for the next kind of work.
func _send_one(villager: Villager, kind: String, foes: Array[Vector2], look: int = 0) -> void:
	var kinds: Array = [kind] + ["wood", "food", "gold"].filter(func(what: String) -> bool: return what != kind)
	var looks: int = LOOK_WAYS.size() * TURNS.size()
	if look >= looks * kinds.size():
		return
	var part: int = look % looks
	var from: Vector2 = ai._base_position + _away_from(foes).rotated(TURNS[part % TURNS.size()]) * LOOK_WAYS[part / TURNS.size()]
	var place: Node2D = ai.game_map.get_nearest_resource_node(kinds[look / looks], from, ai.player_id, villager) as Node2D
	if place != null and _is_work_safe(place.global_position, foes):
		villager.command_gather(place)
		return
	ai._thinking.send(villager, _send_one.bind(villager, kind, foes, look + 1 if place != null else (look / looks + 1) * looks))


func _away_from(foes: Array[Vector2]) -> Vector2:
	if foes.is_empty():
		return Vector2.DOWN
	var middle: Vector2 = Vector2.ZERO
	for foe: Vector2 in foes:
		middle += foe
	return (ai._base_position - middle / foes.size()).normalized()


func _is_work_safe(place: Vector2, foes: Array[Vector2]) -> bool:
	var way: float = place.distance_to(ai._base_position)
	return way <= FARTHEST_WORK and is_safe(place, foes, SAFE_UNDER_ARROWS if way <= ARROWS_WAY else SAFE_WAY)


func _foes_near_home() -> Array[Vector2]:
	var places: Array[Vector2] = []
	for entry: Array in ai._war.known.values():
		if ai._game_time - float(entry[2]) <= 5.0 and (entry[1] as Vector2).distance_to(ai._base_position) <= FARTHEST_WORK:
			places.append(entry[1])
	return places


static func is_safe(place: Vector2, foes: Array[Vector2], way: float = SAFE_WAY) -> bool:
	return foes.all(func(foe: Vector2) -> bool: return foe.distance_to(place) > way)


# --- Soldiers ----------------------------------------------------------------------

## Where they stand, and how close.
func shelter() -> Vector2:
	return ai._base_position


func shelter_radius(men: int) -> float:
	return CLOSE_RADIUS + CLOSE_PER_MAN * men


## Warriors a building with so many arrows is worth.
static func arrows_worth(building: BuildingBase) -> float:
	return TOWN_WARRIORS + ARROW_WARRIORS * Garrison.bonus_arrows(building)


## Who goes out beyond the arrows: all of them, and only as the stronger.
func may_go_out(men: Array, place: Vector2, against: float) -> bool:
	if not is_alarmed() or ai._game_time - ai._war.fought_at < 3.0:
		return true
	return ai._evaluate_units_strength(men.filter(ai._war._is_in_shelter)) >= (OPEN_FIELD_SHARE if hiding.size() < HUNGRY else HUNGRY_SHARE) * maxf(against, ai._war.known_near(place, ai._war.COMING_RADIUS, ai._war.COMING_SECONDS))


## A raid has just cost him his men.
func is_resting() -> bool:
	return enabled() and (is_alarmed() or ai._game_time - hit_at < REST_SECONDS) and ai._get_fighting_units().size() < FEWEST_FOR_SITE


## A few men round the raiders to where they come from.
func try_ride(threats: Array) -> bool:
	var now: float = ai._game_time
	var answers: bool = is_alarmed() and not threats.is_empty() and now - alarmed_at >= RIDE_AFTER
	if not enabled() or now < RIDE_FROM or is_outnumbered() or not answers and (ai.difficulty != AIController.Difficulty.HARD or is_finite(rode_at)) or now - rode_at < RIDE_EVERY or not ai._raid_units.is_empty() or ai._war._is_site_near() or ai._war._is_site_held():
		return false
	if ai._get_fighting_units().size() < KEEP_HOME + RIDE_LEAST:
		return false
	var men: Array = ai._war._at_home().filter(func(unit: UnitBase) -> bool:
		return unit.unit_type != UnitData.UnitType.SIEGE and unit.hp >= unit.max_hp * ai._raiders.FIT and unit.current_state != UnitBase.State.ATTACKING and not ai._healing_ids.has(unit.get_instance_id()))
	men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.speed > b.speed)
	var many: int = RIDE_LEAST if not answers else STRONG_RIDERS if own_strength() > STRONG_SHARE * ai._war.known_strength() else RIDERS
	men = men.slice(0, mini(many, ai._get_fighting_units().size() - KEEP_HOME))
	if men.size() < RIDE_LEAST or not ai._raiders.send(men):
		return false
	rode_at = now
	return true


## This party is his: it turns round before it is caught.
func is_riding() -> bool:
	return enabled() and is_finite(rode_at) and ai._last_raid_time == rode_at


## The point this party rides by, INF when only the usual way is open.
func way_round(line: Vector2, side: float) -> Vector2:
	for far: float in RIDE_BESIDE:
		for turn: float in [side, -side]:
			var place: Vector2 = ai._base_position + line * RIDE_ALONG + line.orthogonal().normalized() * turn * far
			if ai.game_map.is_world_point_walkable(place):
				return place
	return Vector2.INF


# --- The Watch Tower ------------------------------------------------------------------

## Where he was hit a tower goes up, once nobody stands there.
func wants_tower() -> bool:
	return enabled() and hit_place.is_finite() and ai._game_time - hit_at <= TOWER_SECONDS and GameManager.get_player_age(ai.player_id) >= 2 and is_safe_to_build(hit_place)


func is_safe_to_build(place: Vector2) -> bool:
	return ai._war.known.values().all(func(entry: Array) -> bool: return ai._game_time - float(entry[2]) > 4.0 or (entry[1] as Vector2).distance_to(place) > TOWER_FREE_WAY)


## Between the hit and the Town Center, near the Camp that was raided.
func tower_tile() -> Vector2i:
	var near: Vector2 = hit_place
	for camp: BuildingBase in ai._get_buildings_of_type(BuildingData.BuildingType.RESOURCE_CAMP):
		if camp.global_position.distance_to(hit_place) < 300.0:
			near = camp.global_position
	return ai._world_to_tile(near.move_toward(ai._base_position, 60.0))


func capture() -> Dictionary:
	return {"alarmed_at": alarmed_at, "alarm_until": alarm_until, "rode_at": rode_at, "hit_place": hit_place, "hit_at": hit_at}


func restore(saved: Dictionary) -> void:
	alarmed_at = float(saved.get("alarmed_at", -INF))
	alarm_until = float(saved.get("alarm_until", -INF))
	rode_at = float(saved.get("rode_at", -INF))
	hit_place = saved.get("hit_place", Vector2.INF)
	hit_at = float(saved.get("hit_at", -INF))
