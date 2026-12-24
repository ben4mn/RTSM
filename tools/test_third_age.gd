extends "res://tools/rival_fixture.gd"
## Besiegers or Guardians with the third age: who comes, what gets cheaper, how
## long the Sacred Site has to be held and by whom, and what an old save keeps.

const B := BuildingData.BuildingType
const U := UnitData.UnitType
const FULL_HOLD := SkirmishData.SACRED_VICTORY_HOLD_SECONDS
const SHORT_HOLD := SkirmishData.GUARDIANS_HOLD_SECONDS

var site: Node2D


func run_cases() -> void:
	case_name = "third_age"
	site = map.sacred_site
	for owner: int in 2:
		GameManager.advance_age(owner)
	await _test_guardians()
	await _test_no_gift()
	await _test_besiegers()
	_test_news()
	_test_rival()
	await _test_save()
	await _test_old_save()


func _test_guardians() -> void:
	expect(is_equal_approx(site.get_status()["total"], FULL_HOLD), "before the choice the Site asks for %s" % site.get_status()["total"])
	var before: int = _count(U.INFANTRY, 0)
	var room: int = GameManager.players[0]["population"]
	# No Barracks: they come out of the Town Center.
	for entry: BuildingBase in main._player_buildings[0].duplicate():
		if not entry.trainable_units.is_empty() and entry.building_type != B.TOWN_CENTER:
			entry.take_damage(1000000.0)
	await step(0.5)
	GameManager.advance_age(0, "guardians")
	await step(0.3)
	expect(_count(U.INFANTRY, 0) == before + 3 and GameManager.players[0]["population"] >= room + 3, "%d Warriors came" % (_count(U.INFANTRY, 0) - before))
	expect(Plans.of(0, 3)["plan"] == "guardians" and Plans.of(0)["plan"] == "settlers" and Plans.all_of(0) == ["settlers", "guardians"], "he has %s" % [Plans.all_of(0)])
	expect(is_equal_approx(site.get_status()["total"], SHORT_HOLD), "to win he would need %s" % site.get_status()["total"])
	expect(site.hold_time_of(1) == FULL_HOLD, "the other side needs %s" % site.hold_time_of(1))
	_claim(1, 0.0)
	await step(0.3)
	expect(is_equal_approx(site.victory_hold_time, FULL_HOLD) and is_equal_approx(site.get_status()["total"], FULL_HOLD), "in his hands the clock runs for %s" % site.victory_hold_time)
	_claim(0, 0.0)
	await step(0.3)
	expect(is_equal_approx(site.victory_hold_time, SHORT_HOLD), "in ours it runs for %s" % site.victory_hold_time)
	expect(site.hold_time_of(1) == FULL_HOLD, "our short clock made his short")


## Nobody wins in the very moment of the age, however long he has held it.
func _test_no_gift() -> void:
	_claim(1, FULL_HOLD * 0.9)
	await step(0.1)
	GameManager.advance_age(1, "guardians")
	expect(absf(site.get_status()["remaining"] - SHORT_HOLD * 0.1) < 2.0 and GameManager.current_state == GameManager.GameState.PLAYING, "after 9 tenths of the hold %s are left" % site.get_status()["remaining"])
	_claim(-1, 0.0)
	await step(0.3)
	_forget(0)
	_forget(1)


func _test_besiegers() -> void:
	var workshop: Dictionary = BuildingData.get_building_cost(B.SIEGE_WORKSHOP, 0)
	var engine: Dictionary = UnitData.get_unit_cost(U.SIEGE, 0)
	GameManager.advance_age(0, "besiegers")
	await step(0.3)
	expect(_count(U.SIEGE, 0) == 1, "%d Siege came" % _count(U.SIEGE, 0))
	_is_half(BuildingData.get_building_cost(B.SIEGE_WORKSHOP, 0), workshop)
	_is_half(UnitData.get_unit_cost(U.SIEGE, 0), engine)
	expect(BuildingData.get_building_cost(B.SIEGE_WORKSHOP, 1) == workshop and UnitData.get_unit_cost(U.SIEGE, 1) == engine, "the other side pays half as well")
	expect(BuildingData.get_building_cost(B.BARRACKS, 0) == BuildingData.get_building_cost(B.BARRACKS, 1) and UnitData.get_unit_cost(U.INFANTRY, 0) == UnitData.get_unit_cost(U.INFANTRY, 1), "something else got cheaper")
	expect(site.hold_time_of(0) == FULL_HOLD, "Besiegers hold for %s" % site.hold_time_of(0))


func _is_half(now: Dictionary, before: Dictionary) -> void:
	for kind: String in before:
		expect(absf(now[kind] * 2.0 - before[kind]) <= 5.0, "%s is not half of %s" % [now, before])


## His choice is news, and says what it means.
func _test_news() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	for plan: String in ["besiegers", "guardians"]:
		field.notices = NoticeRules.new()
		field.tell_plan(1, plan)
		var said: String = str(field.notices._news)
		expect(Plans.describe(plan)["name"] in said, "nothing is told of his %s: %s" % [plan, said])


func _test_rival() -> void:
	take_over(AIController.Difficulty.MEDIUM, 600.0)
	for entry: Array in [[ai.RIVAL_PLAN.Id.WOLF, "besiegers"], [ai.RIVAL_PLAN.Id.MASON, "guardians"]]:
		_forget(1)
		ai._plan.id = entry[0]
		expect(ai.PLAN_HABITS.choice(ai) == entry[1], "rival %d chooses %s" % [entry[0], ai.PLAN_HABITS.choice(ai)])


## The full hold and the short one, each with whom it belongs to, after a save.
func _test_save() -> void:
	_forget(0)
	_forget(1)
	GameManager.advance_age(0, "guardians")
	_claim(0, 40.0)
	await step(0.2)
	await save_and_reload()
	site = map.sacred_site
	expect(site.victory_hold_time == SHORT_HOLD and site.victory_timer >= 40.0 and site.hold_time_of(1) == FULL_HOLD, "after the save %s and %s for the rival" % [site.victory_hold_time, site.hold_time_of(1)])
	expect(Plans.of(0, 3)["plan"] == "guardians", "the plan was not saved")


## Whoever was in the third age before there was a choice has none.
func _test_old_save() -> void:
	_forget(0)
	GameManager.players[0]["age"] = 3
	_claim(0, 40.0)
	await step(0.2)
	await save_and_reload()
	site = map.sacred_site
	expect(Plans.of(0, 3).is_empty() and Plans.names(0) == "Settlers", "he got %s" % Plans.names(0))
	expect(site.victory_hold_time == FULL_HOLD and UnitData.get_unit_cost(U.SIEGE, 0) == UnitData.get_unit_cost(U.SIEGE), "his rules changed")


func _claim(owner: int, held: float) -> void:
	site.owning_player = owner
	site.capture_progress = 1.0 if owner >= 0 else 0.0
	site.state = 2 if owner >= 0 else 0
	site.victory_timer = held


func _forget(player: int) -> void:
	GameManager.players[player]["age"] = 2
	for plan: String in TechData.AGE_PLANS[3]:
		GameManager.researched_upgrades[player].erase("plan_" + plan)


func _count(type: int, player: int) -> int:
	return main._player_units[player].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == type).size()
