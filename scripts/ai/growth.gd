extends RefCounted
## How a named rival (RivalPlan: Medium and Hard) spends what it earns. Villagers
## come first and never pause. The next age is saved for little by little, so that
## soldiers keep coming beside it, and an attack only slows the saving down. What
## lies idle turns into another soldiers' building, an upgrade or other work.
## The neutral rival keeps the rules of the controller.

const DANGER_SECONDS: float = 4.0
## Attacked at home by more than this share of its own strength it is in danger.
const DANGER_SHARE: float = 0.75
## In danger only this share of the next age stays banked, until it is this late.
const SAVED_IN_DANGER: float = 0.5
const LATE_SECONDS: float = 20.0
## Without this many soldiers nothing is saved while it is in danger.
const FEWEST_SOLDIERS: int = 4
## From the second age on an army this small comes before the third age.
const SMALL_ARMY: int = 14
## Seconds before the click in which the price of an age is put aside.
const SAVING_SECONDS: Dictionary = {2: 50.0, 3: 60.0}
## The price of a second town waits no longer than this after the third age is due.
const TOWN_WAIT_SECONDS: float = 30.0
## So much of one resource is idle: something is bought with it.
const IDLE_STOCK: int = 200
## Of food and wood together: one more building for soldiers.
const IDLE_FOR_BUILDING: int = 450
const MOST_BUILDINGS: int = 4
## Seconds between two villagers who change their work, while something is idle.
const QUICK_REBALANCE: float = 2.0
## Upgrades for the economy wait for this many villagers.
const VILLAGERS_FOR_TOOLS: int = 18

var ai: AIController
var _danger_until: float = -INF


func _init(controller: AIController) -> void:
	ai = controller


func active() -> bool:
	return ai._plan.is_active()


## Once per decision: is home attacked by a serious number of men?
func look_for_danger(threats: Array) -> void:
	if ai._evaluate_units_strength(threats) > ai._evaluate_units_strength(ai._get_fighting_units()) * DANGER_SHARE and not threats.is_empty():
		_danger_until = ai._game_time + DANGER_SECONDS


func in_danger() -> bool:
	return ai._game_time < _danger_until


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
	if ai._game_time < due or ai._get_villagers().size() < ai._get_min_villagers_for_age_up(target) or not GameManager.is_age_requirement_met(ai.player_id, target):
		return
	if target == 3 and ai._game_time < due + TOWN_WAIT_SECONDS and not ai._get_boom_reserve_cost().is_empty():
		return
	if ResourceManager.can_afford(ai.player_id, GameManager.get_age_up_cost(ai.player_id, target)):
		ai._saving_for_age_up = false
		ai.ai_wants_to_age_up.emit()


## What soldiers, buildings and upgrades have to leave in the bank now.
func reserve() -> Dictionary:
	var target: int = _next_age()
	if target == 0 or not ai._saving_for_age_up:
		return {}
	var due: float = ai._get_age_up_target_time(target)
	if target == 3 and is_army_lost():
		return {}
	var share: float = clampf(1.0 - (due - ai._game_time) / float(SAVING_SECONDS[target]), 0.0, 1.0)
	if in_danger():
		if ai._get_fighting_units().size() < FEWEST_SOLDIERS:
			return {}
		if ai._game_time < due + LATE_SECONDS:
			share *= SAVED_IN_DANGER
	var kept: Dictionary = {}
	var price: Dictionary = GameManager.get_age_up_cost(ai.player_id, target)
	for kind: String in price:
		kept[kind] = int(price[kind] * share)
	return kept


## It has fought and has hardly anybody left: soldiers before the third age.
func is_army_lost() -> bool:
	return GameManager.get_player_age(ai.player_id) >= 2 and ai._has_launched_field_attack and ai._get_fighting_units().size() < SMALL_ARMY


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
	if age < 2 or minf(idle("food"), idle("wood")) < 100 or idle("food") + idle("wood") < IDLE_FOR_BUILDING:
		return standard
	return mini(MOST_BUILDINGS, standard + 1)


func rebalance_seconds(standard: float) -> float:
	return QUICK_REBALANCE if ["food", "wood", "gold"].any(func(kind: String) -> bool: return idle(kind) >= IDLE_STOCK) else standard


func can_invest() -> bool:
	return not in_danger() and GameManager.get_player_age(ai.player_id) >= 2 and ai._get_villagers().size() >= VILLAGERS_FOR_TOOLS
