class_name Plans
extends RefCounted
## What a kingdom chooses with an age: Raiders or Settlers with the second,
## Besiegers or Guardians with the third.
##
## The plan travels in the id of the running research (`age_2_raiders`) and is a
## finished research once the age is reached (TechData.PLAN_DEFS). This file has
## what the screen asks, what the other side may know, who comes with a plan,
## and what was paid. `GameManager.plan_reached(player, plan)` tells the moment.
## A save from before the plans of the third age has none for it: the old rules.

const SECTION := "plans"


## What can be chosen for this age, [{"plan", "name", "short", "line"}]: [] for
## an age without a choice.
static func choices(target_age: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for plan: String in TechData.AGE_PLANS.get(target_age, []):
		rows.append(describe(plan))
	return rows


## The plan a side chose with an age, public once it has reached it: the same
## row with "player", or {} while there is nothing to know.
static func of(player_id: int, age: int = 2) -> Dictionary:
	for plan: String in TechData.AGE_PLANS[age]:
		if GameManager.has_research(player_id, TechData.PLAN_PREFIX + plan):
			return describe(plan).merged({"player": player_id})
	return {}


## The plans a side has, the older first: ["raiders", "guardians"].
static func all_of(player_id: int) -> Array:
	var plans: Array = []
	for age: int in TechData.AGE_PLANS:
		if not of(player_id, age).is_empty():
			plans.append(of(player_id, age)["plan"])
	return plans


## "Raiders, Guardians"
static func names(player_id: int) -> String:
	return ", ".join(all_of(player_id).map(func(plan: String) -> String: return describe(plan)["name"]))


static func is_guardian(player_id: int) -> bool:
	return GameManager.has_research(player_id, "plan_guardians")


static func describe(plan: String) -> Dictionary:
	var definition: Dictionary = TechData.get_research_definition(TechData.PLAN_PREFIX + plan)
	return {"plan": plan, "name": definition["name"], "short": definition["short"], "line": definition["line"]}


## What was paid for a building, for the refunds.
static func paid_cost(building: BuildingBase) -> Dictionary:
	if building.building_type != BuildingData.BuildingType.TOWN_CENTER:
		return BuildingData.get_building_cost(building.building_type, building.player_owner)
	var cost: Dictionary = BuildingData.BUILDINGS[building.building_type]["cost"].duplicate()
	if building.half_price:
		BuildingData.halve(cost)
	return cost


## Demolished: half of what was paid, less for a building that is damaged. So
## nobody takes a burning House down to keep the raider's pay.
static func pay_back_half(building: BuildingBase) -> void:
	var share: float = 0.5
	if building.state == BuildingBase.State.ACTIVE:
		share *= clampf(float(building.hp) / float(building.max_hp), 0.0, 1.0)
	var paid: Dictionary = paid_cost(building)
	for kind: String in paid:
		ResourceManager.add_resource(building.player_owner, kind, int(paid[kind] * share))


## "Raiders: triple loot", for a notice.
static func words(plan: Dictionary) -> String:
	return "%s: %s" % [plan["name"], in_a_sentence(plan["short"])]


static func in_a_sentence(text: String) -> String:
	return text.left(1).to_lower() + text.substr(1)


# --- Match ---

## Authority only: what a plan brings with the age itself.
static func on_age_reached(main: Node, player_id: int, new_age: int) -> void:
	if NetworkSession.is_client() or not TechData.AGE_PLANS.has(new_age):
		return
	var plan: String = of(player_id, new_age).get("plan", "")
	if TechData.PLAN_MEN.has(plan):
		main.hire.bring(player_id, TechData.PLAN_MEN[plan]["kind"], TechData.PLAN_MEN[plan]["count"])
	if plan == "guardians" and main.game_map.sacred_site != null:
		main.game_map.sacred_site.shorten_hold(player_id)


static func install(main: Node) -> void:
	main.ext.register_snapshot(SECTION, func(slot: int) -> Array: return all_of(1 - slot), _apply_snapshot.bind(main))
	main.ext.register_save(SECTION, _capture.bind(main), _restore.bind(main), _finalize.bind(main))


## The offer of Settlers ends with the first Town Center that is finished beside another.
static func note_finished(main: Node, building: BuildingBase) -> void:
	if building.building_type == BuildingData.BuildingType.TOWN_CENTER and _towns(main, building.player_owner).size() > 1:
		GameManager.set_modifier(building.player_owner, TechData.SECOND_TOWN_KEY, 1.0)


static func _towns(main: Node, player_id: int) -> Array:
	return main._player_buildings[player_id].filter(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.building_type == BuildingData.BuildingType.TOWN_CENTER and entry.state != BuildingBase.State.DESTROYED)


## Client: the other side is local player 1. Its own plan came with its research.
## What the first snapshot of a page brings is old news.
static func _apply_snapshot(data: Variant, main: Node) -> void:
	for plan: Variant in data if data is Array else []:
		if plan is String and TechData.AGE_PLANS.values().any(func(offered: Array) -> bool: return plan in offered):
			GameManager.complete_research(1, TechData.PLAN_PREFIX + plan)
	var plans: Array = [all_of(0), all_of(1)]
	var known: Array = main.get_meta("known_plans", plans)
	main.set_meta("known_plans", plans)
	for player_id: int in 2:
		for plan: String in plans[player_id]:
			if plan not in known[player_id]:
				GameManager.plan_reached.emit(player_id, plan)


static func _capture(codec: RefCounted, main: Node) -> Dictionary:
	var half: Array = []
	for player_id: int in 2:
		for town: BuildingBase in _towns(main, player_id):
			if town.half_price:
				half.append(town)
	var site: Node2D = main.game_map.sacred_site
	return {"half": codec.encode(half), "hold": site.full_hold_time if site != null else 0.0}


static func _restore(saved: Dictionary, codec: RefCounted, main: Node) -> void:
	var half: Array = codec.decode(saved["half"])
	for player_id: int in 2:
		for town: BuildingBase in _towns(main, player_id):
			town.half_price = town in half


## The site is restored by now, with the hold of whoever has it. A save without
## this number has the full one there.
static func _finalize(saved: Dictionary, _codec: RefCounted, main: Node) -> void:
	if float(saved.get("hold", 0.0)) > 0.0 and main.game_map.sacred_site != null:
		main.game_map.sacred_site.full_hold_time = float(saved["hold"])
