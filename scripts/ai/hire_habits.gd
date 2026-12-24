extends RefCounted
## When the rival hires (Medium and Hard): at once when it is attacked at home
## or has lost its army, else only with gold that nothing else waits for.

## With fewer soldiers than this it has no army.
const ARMY_LOST := 4
## The most it pays in need, and the most it pays with gold to spare.
const PRICE_IN_NEED := 180
const PRICE_TO_SPARE := 140
## Gold that stays in the bank besides what is planned.
const SPARE_GOLD := 60


static func consider(ai: AIController) -> void:
	var hire: Hire = Hire.live()
	if hire == null or ai.difficulty == AIController.Difficulty.EASY or not hire.blocked_reason(ai.player_id).is_empty():
		return
	var price: int = hire.price(ai.player_id)
	var soldiers: int = ai._get_fighting_units().size()
	var in_need: bool = ai._is_under_pressure or (soldiers < ARMY_LOST and ai._has_launched_field_attack)
	if in_need:
		if price <= PRICE_IN_NEED:
			hire.buy(ai.player_id)
		return
	if price > PRICE_TO_SPARE or soldiers >= ai._plan.soldier_cap(1000) or not ai._allows_boom_spend({"gold": price}):
		return
	if ResourceManager.get_resource(ai.player_id, "gold") - price >= ai._get_gold_bank_target() + SPARE_GOLD:
		hire.buy(ai.player_id)
