extends "res://tools/rival_fixture.gd"
## Raiders or Settlers with the second age: bought, paid back, saved, known to
## the other side, and what each of them does. And what a rival chooses.

const B := BuildingData.BuildingType
const FULL := {"food": 0, "wood": 300, "gold": 100}
const HALF := {"food": 0, "wood": 150, "gold": 50}

var told: Array = []


func run_cases() -> void:
	case_name = "plans"
	GameManager.plan_reached.connect(func(player: int, plan: String) -> void: told.append([player, plan, GameManager.get_player_age(player), GameManager.has_research(player, "plan_" + plan)]))
	_test_ids()
	_build(B.BARRACKS, 0, Vector2i(8, 6))
	_test_buying()
	await _test_reached()
	await _test_card_tap()
	await _test_second_town()
	await _test_demolish()
	await _test_save()
	_test_old_ways()
	_test_rival_choice()
	await _test_raid_targets()


func _test_ids() -> void:
	expect(TechData.age_research_id(2, "raiders") == "age_2_raiders" and TechData.age_research_id(3) == "age_3", "the ids")
	for id: String in ["age_2", "age_3", "age_2_raiders", "age_2_settlers"]:
		expect(TechData.is_age_research(id) and TechData.age_research_target(id) == int(id.substr(4, 1)), "%s is no age" % id)
	for id: String in ["age_3_raiders", "age_2_pirates", "age_", "age_x", "age_2_raiders_x", "plan_raiders"]:
		expect(not TechData.is_age_research(id), "%s is an age" % id)
	expect(TechData.age_research_plan("age_2_raiders") == "raiders" and TechData.age_research_plan("age_2") == "", "the plan in the id")
	expect(Plans.choices(2).map(func(row: Dictionary) -> String: return row["name"] + ": " + row["short"]) == ["Raiders: 2 Riders, triple loot", "Settlers: 2nd Town half price"] and Plans.choices(3).size() == 2, "the choices")
	expect(not TechData.is_for_sale("plan_raiders") and TechData.get_effect_line("plan_raiders") != "" and TechData.get_effect_line("plan_settlers") != "", "a plan has a line and no price")


## Price, time and what it needs stay; one Undo pays everything back; one at a time.
func _test_buying() -> void:
	var bank: Dictionary = _bank()
	expect(not GameManager.try_start_age_up(0, "pirates") and not GameManager.try_start_age_up(0, "raid") and _bank() == bank, "a plan that does not exist was sold")
	expect(GameManager.try_start_age_up(0, "raiders"), GameManager.describe_age_up_failure(0))
	var cost: Dictionary = GameManager.get_age_up_cost(0, 2)
	expect(tc.research_id == "age_2_raiders" and _spent(bank) == cost and is_equal_approx(tc.research_duration, TechData.AGE_UP_TIMES[2]), "%s for %s in %.0f s" % [tc.research_id, _spent(bank), tc.research_duration])
	expect(not GameManager.try_start_age_up(0, "settlers") and _spent(bank) == cost, "two plans at once")
	expect(Plans.of(0).is_empty() and not GameManager.has_research(0, "plan_raiders"), "the plan counts before the age")
	expect(GameManager.find_researching_building(0, "age_2") == tc and tc.get_research_actions(0)[0]["progress"] >= 0.0, "the age does not look as if it were under way")
	expect(GameManager.cancel_age_up(0) and _bank() == bank, "cancel pays back %s" % _spent(bank))


func _test_reached() -> void:
	expect(GameManager.try_start_age_up(0, "raiders"), "again")
	expect(_riders(0).is_empty(), "Riders before the age")
	# Every home is full: they come all the same.
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0)
	var people: int = GameManager.players[0]["population"]
	await step(TechData.AGE_UP_TIMES[2] + 1.0)
	var room: int = int(TechData.PLAN_MEN["raiders"]["count"]) * int(UnitData.UNITS[UnitData.UnitType.CAVALRY]["pop_cost"])
	expect(_riders(0).size() == int(TechData.PLAN_MEN["raiders"]["count"]) and GameManager.players[0]["population"] == people + room, "%d Riders came, %d people more" % [_riders(0).size(), GameManager.players[0]["population"] - people])
	expect(main.hire.hired == ([0, 0] as Array[int]) and main.hire.state()["coming"].is_empty(), "they count as hired")
	expect(told == [[0, "raiders", 2, true]], "the moment: %s" % [told])
	expect(Plans.of(0) == {"player": 0, "plan": "raiders", "name": "Raiders", "short": "2 Riders, triple loot", "line": TechData.get_research_definition("plan_raiders")["line"]}, "Plans.of: %s" % Plans.of(0))
	expect(is_equal_approx(GameManager.get_modifier_multiplier(0, RaidLoot.LOOT_KEY), 3.0) and Plans.of(1).is_empty(), "Raiders do not get three times the pay")
	expect(BuildingData.get_building_cost(B.TOWN_CENTER, 0) == FULL, "Raiders build for half")


func _riders(player_id: int) -> Array:
	return main._player_units[player_id].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.CAVALRY)


## The deck buys with the plan in the card's id.
func _test_card_tap() -> void:
	_to_age_one(0)
	var upgrades: UpgradeOrders = main.deck_orders.handlers[&"upgrades"]
	expect(upgrades._describe_age()["plans"].size() == 2, "the deck has no plans to show")
	upgrades.handle(&"upgrades:age:settlers", {"kind": &"tap"})
	expect(tc.research_id == "age_2_settlers" and upgrades._describe_age()["plan"] == "settlers", "the card bought %s" % tc.research_id)
	await step(TechData.AGE_UP_TIMES[2] + 1.0)
	expect(Plans.of(0).get("plan", "") == "settlers" and told.size() == 2, "Settlers: %s" % Plans.of(0))
	expect(_riders(0).size() == int(TechData.PLAN_MEN["raiders"]["count"]), "Riders came with Settlers")
	expect(upgrades._describe_age()["plans"].map(func(row: Dictionary) -> String: return row["plan"]) == ["besiegers", "guardians"], "the third age offers %s" % [upgrades._describe_age()["plans"]])


## Half for the second, once, beside the first; paid back as it was paid.
func _test_second_town() -> void:
	give(5000)
	expect(BuildingData.get_building_cost(B.TOWN_CENTER, 0) == HALF and BuildingData.get_building_cost(B.TOWN_CENTER, 1) == FULL, "the price is %s" % BuildingData.get_building_cost(B.TOWN_CENTER, 0))
	var site: BuildingBase = _build(B.TOWN_CENTER, 0, Vector2i(14, 10), false)
	expect(site.half_price and Plans.paid_cost(site) == HALF and BuildingData.get_building_cost(B.TOWN_CENTER, 0) == FULL, "a third at the same time costs half")
	for villager: Villager in own_villagers():
		villager.process_mode = Node.PROCESS_MODE_DISABLED  # Nobody brings anything home now.
	var bank: Dictionary = _bank()
	map.selection_mgr.deselect_all()
	map.selection_mgr.select_single(site)
	main._delete_selected_building()
	await step(0.5)
	for villager: Villager in own_villagers():
		villager.process_mode = Node.PROCESS_MODE_INHERIT
	expect(_spent(bank) == {"wood": -75, "gold": -25}, "the site paid back %s" % _spent(bank))
	expect(BuildingData.get_building_cost(B.TOWN_CENTER, 0) == HALF, "the offer went with the site")
	bank = _bank()
	map.selection_mgr.select_single(tc)
	main._delete_selected_building()
	expect(is_instance_valid(tc) and tc.state == BuildingBase.State.ACTIVE and _bank() == bank, "a finished Town Center was taken down")
	var second: BuildingBase = _build(B.TOWN_CENTER, 0, Vector2i(14, 10))
	expect(BuildingData.get_building_cost(B.TOWN_CENTER, 0) == FULL, "a third costs half")
	second.take_damage(1000000.0)
	await step(0.5)
	expect(BuildingData.get_building_cost(B.TOWN_CENTER, 0) == FULL, "one that replaces a lost one costs half")


## A burning House taken down pays back what is left of it, not half.
func _test_demolish() -> void:
	for health: float in [1.0, 0.25]:
		var house: BuildingBase = _build(B.HOUSE, 0, Vector2i(10, 8))
		house.hp = roundi(house.max_hp * health)
		var bank: Dictionary = _bank()
		map.selection_mgr.deselect_all()
		map.selection_mgr.select_single(house)
		main._delete_selected_building()
		await step(0.3)
		expect(-_spent(bank).get("wood", 0) == int(BuildingData.get_building_cost(B.HOUSE, 0)["wood"] * 0.5 * health), "at %.2f health it paid back %s" % [health, _spent(bank)])


## A running plan and a half paid site come back.
func _test_save() -> void:
	GameManager.set_modifier(0, TechData.SECOND_TOWN_KEY, 0.0)
	_build(B.TOWN_CENTER, 0, Vector2i(14, 10), false)
	_build(B.BARRACKS, 1, Vector2i(6, 6))
	expect(GameManager.try_start_age_up(1, "raiders"), "the rival: %s" % GameManager.describe_age_up_failure(1))
	var own: int = _riders(0).size()
	await save_and_reload()
	tc = main._player_town_center
	var sites: Array = main._player_buildings[0].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER and entry != tc)
	expect(sites.size() == 1 and sites[0].half_price and not tc.half_price and Plans.paid_cost(sites[0]) == HALF, "the site forgot its price")
	expect(Plans.of(0).get("plan", "") == "settlers" and GameManager.get_age_up_state(1)["building"].research_id == "age_2_raiders", "the plans after the save")
	sites[0].take_damage(1000000.0)
	told.clear()
	await step(TechData.AGE_UP_TIMES[2] + 1.0)
	expect(told == [[1, "raiders", 2, true]] and Plans.of(1)["player"] == 1, "the saved age ended as %s" % [told])
	expect(_riders(1).size() == int(TechData.PLAN_MEN["raiders"]["count"]) and _riders(0).size() == own, "Riders after the save: %d for the rival, %d of ours were %d" % [_riders(1).size(), _riders(0).size(), own])


## Bought without a plan, and an age that was on its way in an old save.
func _test_old_ways() -> void:
	_to_age_one(0)
	expect(GameManager.try_start_age_up(0) and tc.research_id == "age_2", "the age without a plan")
	tc.advance_research(100.0)
	expect(Plans.of(0).get("plan", "") == "settlers", "it ended as %s" % Plans.of(0))
	_to_age_one(0)
	give(5000)
	expect(GameManager.try_advance_age(0) and Plans.of(0).get("plan", "") == "settlers", "the instant age")
	give(5000)
	expect(not GameManager.try_start_age_up(0, "raiders"), "the third age takes a plan of the second")


func _test_rival_choice() -> void:
	take_over(AIController.Difficulty.MEDIUM, 300.0)
	_to_age_one(1)
	for entry: Array in [[ai.RIVAL_PLAN.Id.WOLF, "raiders"], [ai.RIVAL_PLAN.Id.MASON, "settlers"]]:
		ai._plan.id = entry[0]
		expect(ai.PLAN_HABITS.choice(ai) == entry[1], "rival %d chooses %s" % [entry[0], ai.PLAN_HABITS.choice(ai)])
	ai._plan.id = ai.RIVAL_PLAN.Id.NONE
	var seen: Dictionary = {}
	for seed_value: int in range(101, 121):
		map.map_seed = seed_value
		seen[ai.get_opening_strategy()] = ai.PLAN_HABITS.choice(ai)
	expect(seen == {"two_tc_boom": "settlers", "feudal_pressure": "raiders", "castle_priority": "raiders"}, "by opening: %s" % seen)
	ai.difficulty = AIController.Difficulty.EASY
	expect(ai.PLAN_HABITS.choice(ai) in ["raiders", "settlers"], "Easy does not choose")
	ai.difficulty = AIController.Difficulty.MEDIUM
	ai._plan.id = ai.RIVAL_PLAN.Id.WOLF
	ResourceManager._player_resources[1] = {"food": 5000, "wood": 5000, "gold": 5000}
	main._on_ai_wants_to_age_up(ai)
	expect(GameManager.get_age_up_state(1)["building"].research_id == "age_2_raiders", "the Wolf bought %s" % GameManager.get_age_up_state(1))
	GameManager.cancel_age_up(1)


## A House in the open is worth a ride, but not worth a counter-strike.
func _test_raid_targets() -> void:
	for unit: Variant in main._player_units[0].duplicate():
		kill(unit)
	await step(0.5)
	var spot: Vector2i = map.world_to_tile(tc.global_position.lerp(home.global_position, 0.5))
	var house: BuildingBase = main._spawn_building(B.HOUSE, 0, free_tile(spot))
	house.complete_instantly()
	var scout: UnitBase = spawn_at(UnitData.UnitType.CAVALRY, 1, free_tile(spot + Vector2i(2, 2)))
	scout.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.5)
	ai._raid_answer.seen_open.clear()
	ai._raid_answer._remember_open_targets()
	expect(ai._raid_answer.find_open_target().get("node") != house, "the counter-strike goes for a House")
	expect(ai._raiders.choose().get("node") == house, "without Raiders they ride to %s" % ai._raiders.choose())
	GameManager.advance_age(1, "raiders")
	ai._raid_answer._remember_open_targets()
	var goal: Dictionary = ai._raiders.choose()
	expect(goal.get("node") == house, "Raiders ride to %s" % goal)
	ai._raiders.ride([scout], goal)
	expect(scout.attack_building_target == house, "he does not attack the House")
	# What burns falls by itself: they ride on.
	house.hp = int(house.max_hp * 0.3)
	ai._raid_answer.seen_open.clear()
	ai._raid_answer._remember_open_targets()
	expect(not ai._raid_answer.seen_open.has(house.get_instance_id()), "they stay at a House that burns")
	# Nothing open: the squad stays with the army and does not ride at the Town Center.
	house.take_damage(1000000.0)
	ai._raid_answer.seen_open.clear()
	var beside: BuildingBase = _build(B.HOUSE, 0, Vector2i(3, 3))
	ai._raid_answer.seen_open[beside.get_instance_id()] = {"position": beside.global_position, "time": ai._game_time, "value": 550.0, "building": true}
	expect(ai._raiders.choose().is_empty(), "a guarded House is raided: %s" % ai._raiders.choose())
	expect(not ai._raid_answer.find_open_target().is_empty(), "the counter-strike has nowhere to go")
	kill(scout)


# --- Help ---

func _to_age_one(player: int) -> void:
	GameManager.players[player]["age"] = 1
	for plan: String in ["raiders", "settlers"]:
		GameManager.researched_upgrades[player].erase("plan_" + plan)
	GameManager.set_modifier(player, RaidLoot.LOOT_KEY, 0.0)


func _build(kind: int, owner: int, offset: Vector2i, finished: bool = true) -> BuildingBase:
	var town: BuildingBase = main._player_buildings[owner].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	var building: BuildingBase = main._spawn_building(kind, owner, free_tile(map.world_to_tile(town.global_position) + offset))
	if finished:
		building.complete_instantly()
	else:
		building.start_construction()
	return building


func _bank() -> Dictionary:
	return ResourceManager.get_all_resources(0).duplicate()


func _spent(before: Dictionary) -> Dictionary:
	var spent: Dictionary = {}
	for kind: String in before:
		if int(before[kind]) != ResourceManager.get_resource(0, kind):
			spent[kind] = int(before[kind]) - ResourceManager.get_resource(0, kind)
	return spent
