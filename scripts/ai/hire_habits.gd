extends RefCounted
## When the rival hires (Medium and Hard): at once when it has lost its army or is
## attacked at home by more than it has, else only with gold that nothing else
## waits for, the next age first of all.

## With fewer soldiers than this it has no army.
const ARMY_LOST := 4
## The most it pays in need, and the most it pays with gold to spare.
const PRICE_IN_NEED := Hire.BASE_PRICE + 3 * Hire.PRICE_STEP
const PRICE_TO_SPARE := Hire.BASE_PRICE + Hire.PRICE_STEP
## Gold that stays in the bank besides what is planned.
const SPARE_GOLD := 60


static func consider(ai: AIController) -> void:
	var hire: Hire = Hire.live()
	if hire == null or ai.difficulty == AIController.Difficulty.EASY or not hire.blocked_reason(ai.player_id).is_empty():
		return
	var price: int = hire.price(ai.player_id)
	var soldiers: int = ai._get_fighting_units().size()
	if ai._stand.may_hire_at(price) or soldiers < ARMY_LOST and (ai._is_under_pressure or ai._has_launched_field_attack) or _is_outmatched(ai) or ai._growth.active() and ai._growth.is_army_lost():
		if price <= PRICE_IN_NEED or ai._stand.may_hire_at(price):
			hire.buy(ai.player_id)
		return
	if ai._growth.active():
		if price <= PRICE_TO_SPARE and soldiers < ai._plan.soldier_cap(1000) and ai._allows_boom_spend({"gold": price}) and ai._growth.has_gold_to_spare(price):
			hire.buy(ai.player_id)
		return
	if price > PRICE_TO_SPARE or soldiers >= ai._plan.soldier_cap(1000) or not ai._allows_boom_spend({"gold": price}):
		return
	if ResourceManager.get_resource(ai.player_id, "gold") - price >= ai._get_gold_bank_target() + SPARE_GOLD:
		hire.buy(ai.player_id)


static func _is_outmatched(ai: AIController) -> bool:
	return ai._is_under_pressure and ai._evaluate_units_strength(ai._find_defense_threats()) > ai._evaluate_units_strength(ai._get_fighting_units())
