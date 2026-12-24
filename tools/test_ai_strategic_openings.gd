extends "res://tools/test_ai_economic_investment.gd"
## Bounded policy/paid transaction checks; full-match results are separate.
var checks: int = 0
var gold_map: GoldMap

class GoldMap extends InvestmentMap:
	var mine: ResourceNode
	func get_nearest_reachable_resource_node(kind: String, _from: Vector2, _owner: int, excluded: Dictionary) -> Node2D:
		return mine if kind == "gold" and is_instance_valid(mine) and enemy_visible and not excluded.has(mine.get_instance_id()) else null

func _expect(ok: bool, label: String) -> void:
	checks += 1
	super._expect(ok, label)

func _reset() -> void:
	_setup()
	GameManager.players[1].max_population = 100
	GameManager.players[1].population_cap = 100
	GameManager.players[1].age = 3
	ai._game_time = 900.0
	gold_map = GoldMap.new()
	fixture.add_child(gold_map)
	ai.game_map = gold_map
	ResourceManager.initialize_player(1, {"food": 1000, "wood": 500, "gold": 120})

## A low bank with little gold left in sight once bought a Trade Post here.
func _test_low_gold_plan() -> void:
	_reset()
	var rich := {"food": 1000, "wood": 100, "gold": 1500}
	var targets: Dictionary = ai._get_economy_worker_targets(10, rich)
	_expect(targets.gold == 0 and targets.food + targets.wood == 10 and targets.wood > 3, "spare gold sends its workers to scarce wood")
	_expect(ai._get_economy_worker_targets(10, {"food": 1000, "wood": 100, "gold": 0}).gold > 0, "no gold sends workers to the mine")
	ResourceManager.initialize_player(1, {"food": 1000, "wood": 500, "gold": 300})
	while ai._get_fighting_units().size() < ai._get_attack_threshold(): ai._my_units.append(_unit("infantry", 1))
	var workshop: BuildingBase = _building("siege_workshop", Vector2i(20, 14))
	ai._update_building_counts()
	var plan: Array = ai._get_military_training_plan(ResourceManager.get_all_resources(1))
	_expect(ai._needs_compact_siege_purchase() and plan[0] == UnitData.UnitType.SIEGE, "an army of full size buys a Siege Engine first")
	_expect(workshop.get_production_queue().enqueue_unit(UnitData.UnitType.SIEGE) and not ai._needs_compact_siege_purchase(), "and only one")
	_reset()
	for age: int in [1, 2, 3]:
		_expect(ai._get_target_building_counts(age).keys().all(func(type: int) -> bool: return BuildingData.is_for_sale(type)), "a plan of age %d waits for something nobody can build" % age)
	var asked: Array[int] = []
	ai.ai_wants_to_build.connect(func(kind: int, _tile: Vector2i, _rebuild: bool) -> void: asked.append(kind))
	for turn: int in 40:
		ai._game_time += 20.0
		ai._check_building_construction()
	_expect(not asked.is_empty() and asked.all(func(type: int) -> bool: return BuildingData.is_for_sale(type)), "low on gold it asked for %s" % [asked])

func _profile(name: String) -> void:
	for seed_value: int in range(1, 10):
		GameManager.selected_map_seed = seed_value
		if ai.get_opening_strategy() == name: return
	_expect(false, "requested deterministic profile exists: " + name)

func _run() -> void:
	AudioManager.set_all_enabled(false)
	_reset()
	GameManager.players[1].age = 2
	var seen: Dictionary = {}
	for civ: int in [0, 1, 2]:
		GameManager.players[1].civilization = civ
		for seed_value: int in range(1, 7):
			GameManager.selected_map_seed = seed_value
			var chosen: String = ai.get_opening_strategy()
			seen[chosen] = true
			_expect(chosen == ai.get_opening_strategy(), "opening is stable for seed/player/civilization")
	_expect(seen.size() == 3, "seeds expose three bounded strategies")
	GameManager.players[1].civilization = 0
	_profile("two_tc_boom")
	ai._update_building_counts()
	var base_workers: int = ai._get_target_villager_count()
	_expect(not ai._get_boom_reserve_cost().is_empty(), "safe established boom banks a real second TC")
	_expect(ai._get_target_building_counts(2)[BuildingData.BuildingType.TOWN_CENTER] == 2, "boom can request its second TC in Feudal")
	var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.TOWN_CENTER)
	ResourceManager.initialize_player(1, {"food": 1000, "wood": int(cost.wood), "gold": int(cost.gold)})
	_expect(not ai._allows_boom_spend({"wood": 40}), "optional troops preserve the actual TC investment")
	ai._is_under_pressure = true
	_expect(ai._get_boom_reserve_cost().is_empty() and ai._allows_boom_spend({"wood": 40}), "home pressure releases boom capital immediately")
	ai._is_under_pressure = false
	var second: BuildingBase = _building("town_center", Vector2i(22, 8))
	second.state = BuildingBase.State.CONSTRUCTING
	ai._update_building_counts()
	_expect(ai._get_target_villager_count() == base_workers, "foundation grants no extra economy target")
	second.state = BuildingBase.State.ACTIVE
	# Round 2 E removed per-TC worker targets (difficulty villager targets by age); the dead assertion was dropped.
	_expect(ai._get_target_villager_count() >= base_workers, "completed second TC never lowers the economy target")
	second.player_owner = 0
	_expect(ai._get_target_villager_count() == base_workers, "foreign TC never grants an economy target")
	second.free()
	ai._update_building_counts()
	ResourceManager.initialize_player(1, {"food": 400, "wood": 500, "gold": 300})
	_profile("castle_priority")
	ai._update_age_up_reserve()

	var target: Dictionary = ai._get_economy_worker_targets(10, ResourceManager.get_all_resources(1))
	# Round 2 E: the timed age-up reserve (AGE_UP_TARGET_TIMES) replaced the bank-ratio profiles; dropped the two profile-saving assertions.
	_expect(int(target.food) + int(target.wood) + int(target.gold) == 10, "worker targets still place every worker")
	_profile("feudal_pressure")
	ai._update_age_up_reserve()

	ai._ai_state = AIController.AIState.MID_GAME
	ResourceManager.initialize_player(1, {"food": 1000, "wood": 1000, "gold": 1000})
	GameManager.players[1].civilization = 1
	var plan: Array = ai._get_military_training_plan(ResourceManager.get_all_resources(1))
	_expect(plan[0] == UnitData.UnitType.ARCHER, "100-pop English plan favors its actual Longbow identity")
	GameManager.players[1].civilization = 2
	plan = ai._get_military_training_plan(ResourceManager.get_all_resources(1))
	_expect(plan[0] == UnitData.UnitType.CAVALRY, "100-pop Mongol plan favors its actual Outrider identity")
	GameManager.players[1].civilization = 1
	var enemy: UnitBase = _unit("archer", 0)
	plan = ai._get_military_training_plan(ResourceManager.get_all_resources(1))
	_expect(plan[0] == UnitData.UnitType.CAVALRY, "visible counter overrides civilization preference at100pop")
	gold_map.enemy_visible = false
	plan = ai._get_military_training_plan(ResourceManager.get_all_resources(1))
	_expect(plan[0] == UnitData.UnitType.ARCHER, "hidden enemy cannot alter composition")
	enemy.free()
	_reset()
	GameManager.players[1].age = 2
	_profile("feudal_pressure")
	var mine := ResourceNode.new()
	mine.resource_type = "gold"
	mine.total_amount = 200
	mine.tile_position = Vector2i(10, 8)
	mine.position = map.tile_to_world(mine.tile_position)
	fixture.add_child(mine)
	gold_map.mine = mine
	_expect(mine.remaining == 200 and ResourceManager.get_resource(1, "gold") == 120, "planning reads visible stock without harvesting or granting income")
	var target_gold: int = ai._get_gold_bank_target()
	var recurring: int = 2 * int(UnitData.get_unit_cost(UnitData.UnitType.ARCHER).gold) + int(UnitData.get_unit_cost(UnitData.UnitType.CAVALRY).gold)
	_expect(target_gold >= int(GameManager.get_age_up_cost(1, 3).gold) + recurring, "gold labor budget includes recurring mixed-army costs")
	_test_low_gold_plan()
	fixture.free()
	print(JSON.stringify({"test": "ai_strategic_openings", "checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)
