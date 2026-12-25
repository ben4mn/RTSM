extends RefCounted
## How a named rival (RivalPlan: Medium and Hard) spends what it earns. Villagers
## come first and never pause. The next age is saved for little by little, so that
## soldiers keep coming beside it, and an attack only slows the saving down. What
## lies idle turns into another soldiers' building, an upgrade or other work.
## The neutral rival keeps the rules of the controller.

const DANGER_SECONDS: float = 4.0
## Attacked at home by more than this share of its own strength it is in danger.
const DANGER_SHARE: float = 0.75
## So long after an attack he still builds his army as fast as he can.
const THREAT_SECONDS: float = 90.0
## An attack by this share of his strength ends the measured pace for so long.
const WAR_SHARE: float = 0.2
const WAR_SECONDS: float = 240.0
## Threatened, only this share of the next age stays banked, until it is this late.
const SAVED_IN_DANGER: float = 0.5
const LATE_SECONDS: float = 20.0
## The third age waits no longer than this for a lost army. From then on its price
## is put aside within so many seconds.
const THIRD_WAITS: float = 5.0
const THIRD_SECONDS: float = 25.0
## Without this many soldiers nothing is saved while it is in danger.
const FEWEST_SOLDIERS: int = 4
## An army that fell below this share of its largest, and below so many men, is
## lost: until it has them again soldiers come before the third age and upgrades.
const LOST_SHARE: float = 0.6
const SMALL_ARMY: int = 14
## Seconds before the click in which the price of an age is put aside.
const SAVING_SECONDS: Dictionary = {2: 50.0, 3: 60.0}
## The second age is cheap and pays at once: its price is together early.
const SAVING_SPEED: Dictionary = {2: 1.8, 3: 1.0}
## The price of a second town waits no longer than this after the third age is due.
const TOWN_WAIT_SECONDS: float = 30.0
## So much of one resource is idle: something is bought with it.
const IDLE_STOCK: int = 200
## Of food and wood together: one more building for soldiers.
const IDLE_FOR_BUILDING: int = 450
const MOST_BUILDINGS: int = 4
## More than these only with idle stock: they cost men.
const ENOUGH_BUILDINGS: int = 2
## Food farther than this from the next drop-off, in tiles, or a source with less
## than this left, soon needs a Farm instead.
const FAR_TILES: float = 10.0
const LAST_FOOD: int = 60
const MOST_FARMS: int = 22
## Seconds between two villagers who change their work, while something is idle.
const QUICK_REBALANCE: float = 2.0
## The Smithy and its upgrades pay from this many soldiers on.
const SOLDIERS_FOR_SMITHY: int = 10
## An upgrade makes this much more of every soldier it is for. Everything else
## the Smithy sells: SMITHY_GAIN of all of them, towers nothing.
const LINE_GAIN: Dictionary = {"man_at_arms": 0.7, "champion": 0.3, "crossbowman": 0.9, "knight": 0.7}
const SMITHY_GAIN: float = 0.11
## Food, wood and gold of one soldier.
const SOLDIER_PRICE: float = 75.0
const BARGAIN: float = 2.0
## With so much left after it he need not count.
const UPGRADE_LEAVES: int = 150
## Upgrades for the economy wait for this many villagers.
const VILLAGERS_FOR_TOOLS: int = 18

var ai: AIController
var _danger_until: float = -INF
var _threat_until: float = -INF
var _war_until: float = -INF
var _largest_army: int = 0
var _army_lost: bool = false


func _init(controller: AIController) -> void:
	ai = controller


func active() -> bool:
	return ai._plan.is_active()


## Once per decision: is home attacked by a serious number of men, is the army gone?
func look_around(threats: Array) -> void:
	var soldiers: int = ai._get_fighting_units().size()
	_largest_army = maxi(_largest_army, soldiers)
	if soldiers >= SMALL_ARMY:
		_army_lost = false
	elif soldiers < _largest_army * LOST_SHARE:
		_army_lost = true
		_largest_army = soldiers
	if threats.is_empty():
		return
	var share: float = ai._evaluate_units_strength(threats) / maxf(1.0, ai._evaluate_units_strength(ai._get_fighting_units()))
	if share > WAR_SHARE:
		_war_until = ai._game_time + WAR_SECONDS
	if share > DANGER_SHARE:
		_danger_until = ai._game_time + DANGER_SECONDS
		_threat_until = ai._game_time + THREAT_SECONDS


func in_danger() -> bool:
	return ai._game_time < _danger_until


## Somebody makes war on him: he trains as many as he can pay.
func is_at_war() -> bool:
	return ai._stand.is_alarmed() or ai._game_time < _war_until or _army_lost


## Seriously attacked a while ago, or without an army: men first.
func is_threatened() -> bool:
	return ai._game_time < _threat_until or _army_lost


# --- Ages ---

func update_saving() -> void:
	ai._timed_age_up_reserve_active = false
	var target: int = _next_age()
	ai._saving_for_age_up = target > 0 and ai._game_time >= ai._get_age_up_target_time(target) - float(SAVING_SECONDS[target])


func check_age_up() -> void:
	var target: int = _next_age()
	if target == 0:
		ai._saving_for_age_up = false
		return
	var due: float = ai._get_age_up_target_time(target)
	var few: bool = ai._get_villagers().size() < ai._get_min_villagers_for_age_up(target) and ai._game_time < due + LATE_SECONDS
	if ai._game_time < due or few or not GameManager.is_age_requirement_met(ai.player_id, target):
		return
	if target == 3 and ai._game_time < due + TOWN_WAIT_SECONDS and not ai._get_boom_reserve_cost().is_empty():
		return
	if ai._stand.may_age_up() and ResourceManager.can_afford(ai.player_id, GameManager.get_age_up_cost(ai.player_id, target)):
		ai._saving_for_age_up = false
		ai.ai_wants_to_age_up.emit()


## What soldiers, buildings and upgrades have to leave in the bank now.
func reserve() -> Dictionary:
	var target: int = _next_age()
	if target == 0 or not ai._saving_for_age_up:
		return {}
	var due: float = ai._get_age_up_target_time(target)
	if in_danger() and ai._get_fighting_units().size() < FEWEST_SOLDIERS:
		return {}
	var share: float = clampf((1.0 - (due - ai._game_time) / float(SAVING_SECONDS[target])) * float(SAVING_SPEED[target]), 0.0, 1.0)
	if target == 3 and _army_lost or ai._stand.is_alarmed() and ai._stand.is_outnumbered() and not ai._stand.is_age_in_reach():
		if target != 3 or ai._game_time < due + THIRD_WAITS:
			return {}
		share = clampf((ai._game_time - due - THIRD_WAITS) / THIRD_SECONDS, 0.0, 1.0)
	elif is_threatened() and ai._game_time < due + LATE_SECONDS:
		share *= SAVED_IN_DANGER
	var kept: Dictionary = {}
	var price: Dictionary = GameManager.get_age_up_cost(ai.player_id, target)
	for kind: String in price:
		kept[kind] = int(price[kind] * share)
	return kept


func is_army_lost() -> bool:
	return _army_lost


func leaves_reserve(cost: Dictionary) -> bool:
	var kept: Dictionary = reserve()
	return kept.keys().all(func(kind: String) -> bool:
		return int(cost.get(kind, 0)) == 0 or ResourceManager.get_resource(ai.player_id, kind) - int(cost[kind]) >= int(kept[kind]))


## The age that can be bought next, 0 while one is on its way or none is left.
func _next_age() -> int:
	var age: int = GameManager.get_player_age(ai.player_id)
	return 0 if age >= GameManager.MAX_AGE or not GameManager.get_age_up_state(ai.player_id).is_empty() else age + 1


# --- Nothing lies idle ---

func idle(kind: String) -> int:
	return ResourceManager.get_resource(ai.player_id, kind) - int(reserve().get(kind, 0))


## The kind it wants most cannot be paid. With enough of something else in the
## bank it trains another kind instead of waiting.
func trains_another() -> bool:
	return idle("food") >= IDLE_STOCK or idle("wood") >= IDLE_STOCK


## Soldiers' buildings of one kind, given what the standard rules want.
func buildings_wanted(standard: int) -> int:
	var age: int = GameManager.get_player_age(ai.player_id)
	if is_threatened() and not ai._stand.is_alarmed() and idle("food") + idle("wood") < IDLE_FOR_BUILDING:
		return 1  # Men first.
	if age < 2 or minf(idle("food"), idle("wood")) < 100 or idle("food") + idle("wood") < IDLE_FOR_BUILDING:
		return mini(standard, ENOUGH_BUILDINGS)
	return mini(MOST_BUILDINGS, standard + 1)


func rebalance_seconds(standard: float) -> float:
	return QUICK_REBALANCE if ["food", "wood", "gold"].any(func(kind: String) -> bool: return idle(kind) >= IDLE_STOCK) else standard


func can_invest() -> bool:
	return not is_threatened() and GameManager.get_player_age(ai.player_id) >= 2 and ai._get_villagers().size() >= VILLAGERS_FOR_TOOLS


## The Smithy comes as soon as there is an army whose blades it can sharpen.
func wants_smithy() -> bool:
	return GameManager.get_player_age(ai.player_id) >= 2 and ai._get_building_count(BuildingData.BuildingType.BLACKSMITH) == 0 and ai._get_fighting_units().size() >= SOLDIERS_FOR_SMITHY and ai._get_building_count(BuildingData.BuildingType.ARCHERY_RANGE) + ai._get_building_count(BuildingData.BuildingType.STABLE) > 0


## With an army, what helps every soldier comes before the tools of villagers.
func research_order() -> Array[String]:
	if ai._get_fighting_units().size() < SOLDIERS_FOR_SMITHY:
		return TechData.AI_PRIORITY
	var tools: Array[String] = TechData.AI_PRIORITY.filter(func(id: String) -> bool:
		return int(TechData.get_research_definition(id).building_type) in [BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.RESOURCE_CAMP])
	return TechData.AI_PRIORITY.filter(func(id: String) -> bool: return id not in tools) + tools


## A better kind of soldier for a long line is worth more than the next age now.
func is_bargain(id: String, definition: Dictionary) -> bool:
	return definition.has("tier") and _upgrade_worth(id, definition) >= BARGAIN


## The price of an upgrade in new men would add less than the upgrade does.
func does_upgrade_pay(id: String, definition: Dictionary) -> bool:
	var cost: Dictionary = definition.get("cost", {})
	if cost.keys().all(func(kind: String) -> bool: return idle(kind) >= int(cost[kind]) + UPGRADE_LEAVES):
		return true
	if int(definition.building_type) == BuildingData.BuildingType.WATCH_TOWER:
		return false
	return _upgrade_worth(id, definition) >= 1.0


## What it adds to the men he has, in soldiers, for each soldier it costs.
func _upgrade_worth(id: String, definition: Dictionary) -> float:
	var men: Array = ai._get_fighting_units()
	if definition.has("tier"):
		men = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type == int(definition.tier.unit_type))
	var price: int = (definition.get("cost", {}) as Dictionary).values().reduce(func(sum: int, one: int) -> int: return sum + one, 0)
	return men.size() * float(LINE_GAIN.get(id, SMITHY_GAIN)) * SOLDIER_PRICE / maxf(1.0, price)


## Farms before the flock, the deer and the berries near home are eaten.
func farms_wanted(standard: int) -> int:
	if GameManager.get_player_age(ai.player_id) < 2:
		return standard
	var farmers: int = 0
	var soon: int = 0
	for villager: UnitBase in ai._get_villagers():
		if not is_instance_valid(villager.gather_target):
			continue
		if villager.gather_target is BuildingBase and villager.gather_target.building_type == BuildingData.BuildingType.FARM:
			farmers += 1
		elif soon == 0 and needs_farm(villager):
			soon = 1
	if ai._farm_count > farmers:
		return mini(standard, ai._farm_count)  # One stands empty or is being built.
	return maxi(standard, mini(MOST_FARMS, farmers + soon))


func needs_farm(villager: UnitBase) -> bool:
	var source: ResourceNode = villager.gather_target as ResourceNode if is_instance_valid(villager.gather_target) else null
	if source == null or source.resource_type != "food":
		return false
	if source.remaining < LAST_FOOD:
		return true
	for building: Variant in ai._my_buildings:
		if is_instance_valid(building) and building.is_drop_off_point("food") and WildlifeData.tile_distance(building.global_position, source.global_position) <= FAR_TILES:
			return false
	return true


## With so much of everything in the bank nobody trains at a measured pace.
func is_rich() -> bool:
	return minf(idle("food"), idle("wood")) >= IDLE_STOCK


## Gold nobody needs hires a soldier.
func has_gold_to_spare(price: int) -> bool:
	return idle("gold") - price >= IDLE_STOCK / 2 and leaves_reserve({"gold": price})


func capture() -> Dictionary:
	return {"danger_until": _danger_until, "threat_until": _threat_until, "war_until": _war_until, "largest_army": _largest_army, "army_lost": _army_lost}


func restore(saved: Dictionary) -> void:
	_danger_until = float(saved.get("danger_until", -INF))
	_threat_until = float(saved.get("threat_until", -INF))
	_war_until = float(saved.get("war_until", -INF))
	_largest_army = int(saved.get("largest_army", 0))
	_army_lost = bool(saved.get("army_lost", false))
