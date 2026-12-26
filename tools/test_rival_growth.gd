extends "res://tools/rival_fixture.gd"
## A named rival grows like a good player: villagers and the next age go on while
## it is attacked, a lost army comes before the third age, Farms come before the
## food near home ends. The neutral rival keeps its old rules.

const PLAN := preload("res://scripts/ai/rival_plan.gd")

var trained: Array[int] = []
var ages: int = 0


func run_cases() -> void:
	case_name = "rival_growth"
	take_over(AIController.Difficulty.HARD, 0.0)
	ai.ai_wants_to_train.connect(func(_building: Node, unit_type: int) -> void: trained.append(unit_type))
	ai.ai_wants_to_age_up.connect(func() -> void: ages += 1)
	ai._plan.id = PLAN.Id.WOLF
	_check_saving()
	await _check_attacked()
	await _check_lost_army()
	_check_measured_pace()
	await _check_farms()


func _bank(food: int, wood: int, gold: int) -> void:
	ResourceManager._player_resources[1].merge({"food": food, "wood": wood, "gold": gold}, true)


## The price of an age is put aside little by little: soldiers go on beside it.
func _check_saving() -> void:
	var due: float = ai._get_age_up_target_time(2)
	var last: int = -1
	for before: float in [45.0, 30.0, 0.0]:
		ai._game_time = due - before
		ai._update_age_up_reserve()
		var kept: int = int(ai._growth.reserve().get("food", 0))
		expect(kept > last, "%d s before the second age it keeps %d food, before that %d" % [int(before), kept, last])
		last = kept
	expect(last == int(GameManager.get_age_up_cost(1, 2).food), "when the age is due its whole price is kept, not %d" % last)
	expect(int(ai._growth.reserve().get("gold", 0)) == int(GameManager.get_age_up_cost(1, 2).gold), "the gold of the second age is kept too: %s" % ai._growth.reserve())
	expect(int(SkirmishData.STARTING_RESOURCES.gold) < int(GameManager.get_age_up_cost(0, 2).gold), "the second age asks for more gold than a town starts with")
	_bank(last + 40, 0, 0)
	expect(not ai._respects_age_reserve({"food": 50}) and ai._respects_age_reserve({"food": 40}), "only what is left over may be spent")


func _check_attacked() -> void:
	var town: Vector2i = map.world_to_tile(home.global_position)
	var attackers: Array[UnitBase] = []
	for index: int in 6:
		var man: UnitBase = spawn_at(UnitData.UnitType.INFANTRY, 0, free_tile(town + Vector2i(3, 3), index))
		man.process_mode = Node.PROCESS_MODE_DISABLED
		attackers.append(man)
	await step(0.3)
	ai._game_time = ai._get_age_up_target_time(2) + 25.0
	_bank(1000, 0, 1000)
	ages = 0
	trained.clear()
	var calm: int = ai._get_target_villager_count()
	ai._cleanup_references()
	ai._update_pressure_state()
	ai._update_age_up_reserve()
	expect(ai._is_under_pressure, "six Warriors in its town are a danger")
	expect(ai._get_target_villager_count() == calm, "attacked, it wants as many villagers as before")
	ai._check_villager_production()
	expect(UnitData.UnitType.VILLAGER in trained, "and trains them")
	ai._check_age_up()
	expect(ages == 1, "it takes the age it has saved for, attacked and with a lost army")
	ai._plan.id = PLAN.Id.NONE
	ai._is_under_pressure = true
	expect(ai._get_target_villager_count() < ai._plan.NUMBERS[PLAN.Id.WOLF][AIController.Difficulty.HARD].villagers_dark, "the neutral rival keeps its own rules")
	ai._plan.id = PLAN.Id.WOLF
	for man: UnitBase in attackers:
		kill(man)
	await step(0.3)
	ai._game_time += 60.0
	ai._update_pressure_state()
	expect(not ai._is_under_pressure, "it calms down when they are gone")


func _check_lost_army() -> void:
	GameManager.cancel_age_up(1)
	GameManager.players[1].age = 2
	ai._game_time = ai._get_age_up_target_time(3)
	var kinds: Array = []
	kinds.resize(16)
	kinds.fill(UnitData.UnitType.INFANTRY)
	var army: Array[UnitBase] = rival_units(kinds)
	ai._update_pressure_state()
	ai._update_age_up_reserve()
	expect(not ai._growth.is_army_lost() and int(ai._growth.reserve().get("gold", 0)) > 0, "with an army it saves for the third age")
	for man: UnitBase in army.slice(0, 13):
		kill(man)
	await step(0.3)
	ai._cleanup_references()
	ai._update_pressure_state()
	expect(ai._growth.is_army_lost() and ai._growth.reserve().is_empty(), "after a lost army everything goes to soldiers")
	var now: float = ai._game_time
	ai._game_time = ai._get_age_up_target_time(3) + 35.0
	expect(ai._growth.reserve() == GameManager.get_age_up_cost(1, 3), "but the third age does not wait for ever: %s" % ai._growth.reserve())
	ai._game_time = now
	var again: RefCounted = ai._growth.get_script().new(ai)
	again.restore(bytes_to_var(var_to_bytes(ai._growth.capture())))
	expect(again.is_army_lost() and again._largest_army == ai._growth._largest_army, "a save forgets the lost army")
	army.append_array(rival_units(kinds))
	ai._update_pressure_state()
	expect(not ai._growth.is_army_lost() and not ai._growth.reserve().is_empty(), "until it has one again")
	for man: UnitBase in army:
		if is_instance_valid(man):
			kill(man)
	await step(0.3)


func _check_measured_pace() -> void:
	ai._game_time = 240.0
	_bank(100, 100, 0)
	ai.difficulty = AIController.Difficulty.MEDIUM
	expect(ai._plan.soldier_cap(0) >= 1000, "after an attack it trains as many as it can pay")
	ai._growth._war_until = -INF
	ai.difficulty = AIController.Difficulty.HARD
	var hard: int = ai._plan.soldier_cap(0)
	ai.difficulty = AIController.Difficulty.MEDIUM
	var medium: int = ai._plan.soldier_cap(0)
	expect(medium < hard, "unharmed, Medium has fewer soldiers at 4:00: %d and %d" % [medium, hard])
	_bank(1500, 1500, 0)
	expect(ai._plan.soldier_cap(0) > medium, "but never lets a full bank lie idle")
	ai.difficulty = AIController.Difficulty.HARD


func _check_farms() -> void:
	var worker: UnitBase = ai._get_villagers()[0]
	var food: ResourceNode = null
	for node: Node in get_tree().get_nodes_in_group("resources"):
		if node is ResourceNode and node.resource_type == "food" and node.remaining > 0:
			food = node
			break
	expect(food != null, "there is food on the map")
	if food == null:
		return
	for villager: UnitBase in ai._get_villagers():
		villager.gather_target = null
	worker.gather_target = food
	var stock: int = food.remaining
	food.remaining = 5
	expect(ai._growth.farms_wanted(0) == 1, "a flock that ends calls for a Farm")
	ai._farm_count = 1
	expect(ai._growth.farms_wanted(0) == 0, "but not for a second one while the first stands empty")
	ai._farm_count = 0
	food.remaining = stock
	await step(0.1)
