extends Node
## One scripted opening of seat 0 against a rival who does nothing, for
## tools/bench_openings.py. The script plays like a quick player: it pays for
## everything, trains and builds without a pause, sends newcomers to the job that
## is furthest behind its split and spends what is left on Warriors. So two runs
## differ only by the choice that was made.

const STEP_SECONDS: float = 0.5
const SAMPLE_SECONDS: float = 15.0
const BARRACKS := BuildingData.BuildingType.BARRACKS
const CAMP := BuildingData.BuildingType.RESOURCE_CAMP
const FARM := BuildingData.BuildingType.FARM
const HOUSE := BuildingData.BuildingType.HOUSE
const TOWN := BuildingData.BuildingType.TOWN_CENTER

## start: villagers on food, wood, gold in the first second ([] leaves the usual
## five and three). split: the shares from then on. villagers: where training them
## stops. pause: [from, to] without training any. camp_at, age_at: second from
## which it is saved for, -1 never. farms, farms_at: so many Farms from that second on,
## although other food is left. army_from: villagers before the first Warrior.
var options: Dictionary = {"seed": 1610, "map": 0, "civ": 0, "seconds": 300.0, "output": "", "start": [], "split": [0.6, 0.4, 0.0],
	"villagers": 24, "pause": [0.0, 0.0], "camp_at": 20.0, "camps": 2, "age_at": -1.0, "age_first": false, "army_from": 0, "army_until": 999, "barracks": 2, "town_at": -1.0, "farms_at": -1.0, "farms": 0}
var main: Node
var bot: AIController
var rows: Array = []
var age_time: float = -1.0
## What came home, by kind, and whose deliveries are counted.
var gathered: Dictionary = {"food": 0, "wood": 0, "gold": 0}
var counted: Dictionary = {}
## Source -> [seconds of work with all walks, what it brought], and the source each villager works at.
var yields: Dictionary = {}
var at_source: Dictionary = {}
var camps: int = 0
var trained: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--options="):
			options.merge(JSON.parse_string(argument.trim_prefix("--options=")), true)
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_civilization = int(options.civ)
	GameManager.selected_opponent_civilization = 1 if int(options.civ) != 1 else 0
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_difficulty = 1
	GameManager.selected_population_limit = SkirmishData.DEFAULT_POPULATION_LIMIT
	GameManager.selected_map_seed = int(options.seed)
	GameManager.selected_map_archetype = MapData.normalize_archetype(int(options.map))
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in range(900):
		if main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	bot = AIController.new()
	bot.player_id = 0
	bot.enemy_id = 1
	bot.difficulty = 1
	bot.game_map = main.game_map
	bot.map_generator = main.game_map.map_generator
	bot.pathfinding = main.game_map.pathfinding
	main.add_child(bot)
	main.attach_seat_ai(bot)
	# Only its helpers are used: neither side decides anything by itself.
	bot._base_tile = main.game_map.map_generator.spawn_positions[0]
	bot._base_position = main.game_map.tile_to_world(bot._base_tile)
	bot._decision_timer.stop()
	main.ai_controller._decision_timer.stop()
	await get_tree().process_frame
	_start_split()
	var next_step: float = 0.0
	var next_sample: float = SAMPLE_SECONDS
	while GameManager.game_time < float(options.seconds) + 1.0 and GameManager.current_state == GameManager.GameState.PLAYING:
		if GameManager.game_time >= next_step:
			next_step += STEP_SECONDS
			_step()
		if GameManager.game_time >= next_sample:
			next_sample += SAMPLE_SECONDS
			_sample()
		await get_tree().process_frame
	var file: FileAccess = FileAccess.open(str(options.output), FileAccess.WRITE)
	file.store_string(JSON.stringify({"options": options, "rows": rows, "age_time": age_time, "yields": yields}))
	file.close()
	main.free()
	get_tree().quit()


func _start_split() -> void:
	if (options.start as Array).is_empty():
		return
	var crew: Array = bot._get_villagers()
	var at: int = 0
	for index: int in 3:
		for _one: int in int(options.start[index]):
			if at < crew.size():
				_send(crew[at], ["food", "wood", "gold"][index])
				at += 1


func _step() -> void:
	bot._update_building_counts()
	var now: float = GameManager.game_time
	var men: Array = bot._get_villagers()
	var counts: Dictionary = {"food": 0, "wood": 0, "gold": 0}
	var idle: Array = []
	for villager: Villager in men:
		if not counted.has(villager.get_instance_id()):
			counted[villager.get_instance_id()] = true
			villager.resource_deposited.connect(_note_delivery.bind(villager.get_instance_id()))
		if is_instance_valid(villager.gather_target) and villager.get_economy_task() in counts:
			at_source[villager.get_instance_id()] = _name_of(villager.gather_target)
		if at_source.has(villager.get_instance_id()) and villager.get_economy_task() in counts:
			(yields.get_or_add(at_source[villager.get_instance_id()], [0.0, 0]) as Array)[0] += STEP_SECONDS
		var task: String = villager.get_economy_task()
		if counts.has(task):
			counts[task] += 1
		elif villager.current_state == UnitBase.State.IDLE:
			idle.append(villager)
	for villager: Villager in idle:
		var order: Array = ["food", "wood", "gold"]
		order.sort_custom(func(a: String, b: String) -> bool: return _gap(a, counts, men.size()) > _gap(b, counts, men.size()))
		for kind: String in order:
			if _share(kind) > 0.0 and _send(villager, kind):
				counts[kind] += 1
				break
	# A Farm that stands empty takes a villager from the farthest food.
	for farm: Variant in bot._get_buildings_of_type(FARM):
		if farm.state == BuildingBase.State.ACTIVE and not men.any(func(one: Villager) -> bool: return one.gather_target == farm):
			var far: Array = men.filter(func(one: Villager) -> bool: return one.get_economy_task() == "food" and not one.gather_target is BuildingBase)
			far.sort_custom(func(a: Villager, b: Villager) -> bool: return a.global_position.distance_squared_to(bot._base_position) > b.global_position.distance_squared_to(bot._base_position))
			if not far.is_empty():
				bot._assign_villager_to_resource(far[0], farm)
			break
	# One hand on the strip: a single villager changes sides when the split is off.
	if int(now * 2.0) % 6 == 0:
		_even_out(men, counts)
	var age: int = GameManager.get_player_age(0)
	if age >= 2 and age_time < 0.0:
		age_time = now
	var hold: Dictionary = {}
	# A House first, then villagers, the Camp, the age, a Farm, and Warriors.
	var room: int = int(GameManager.players[0].population_cap) - GameManager.get_committed_population(0)
	if room <= 5 and int(GameManager.players[0].population_cap) < GameManager.get_player_population_limit(0) and not bot._has_building_under_construction(HOUSE):
		if not _build(HOUSE):
			hold["wood"] = 50
	var paused: bool = now >= float(options.pause[0]) and now < float(options.pause[1])
	# "age_first": villagers wait as well while the price of the age is put aside.
	var saves: bool = bool(options.age_first) and float(options.age_at) >= 0.0 and now >= float(options.age_at) and age < 2 and GameManager.get_age_up_state(0).is_empty()
	if not paused and not saves:
		for town: Variant in bot._get_buildings_of_type(TOWN):
			if town.state == BuildingBase.State.ACTIVE and men.size() + bot._count_queued_unit(UnitData.UnitType.VILLAGER) < int(options.villagers) and int(town.get_production_queue().get_queue_size()) < 2 and room > 0:
				main._on_ai_wants_to_train(town, UnitData.UnitType.VILLAGER)
	if float(options.camp_at) >= 0.0 and now >= float(options.camp_at) + 60.0 * camps and camps < int(options.camps):
		if _pays(BuildingData.get_building_cost(CAMP, 0), hold):
			if _build(CAMP):
				camps += 1
		else:
			hold["wood"] = int(hold.get("wood", 0)) + int(BuildingData.get_building_cost(CAMP, 0).wood)
	var food_gone: bool = counts.food > 0 and bot._find_nearest_resource_node("food", bot._base_position) == null
	var hungry: bool = idle.any(func(villager: Villager) -> bool: return villager.get_economy_task() == "")
	var wants_farm: bool = float(options.farms_at) >= 0.0 and now >= float(options.farms_at) and bot._farm_count < int(options.farms)
	if (food_gone or hungry or wants_farm) and not bot._has_building_under_construction(FARM) and _pays(BuildingData.get_building_cost(FARM, 0), hold):
		_build(FARM)
	if float(options.age_at) >= 0.0 and now >= float(options.age_at) and age < 2 and GameManager.get_age_up_state(0).is_empty():
		var price: Dictionary = GameManager.get_age_up_cost(0, 2)
		if ResourceManager.can_afford(0, price):
			GameManager.try_start_age_up(0, "settlers")
		else:
			hold.merge(price, true)
	if float(options.town_at) >= 0.0 and age >= 2 and bot._town_center_count < 2:
		var town_price: Dictionary = BuildingData.get_building_cost(TOWN, 0)
		if not _pays(town_price, {}) or not _build(TOWN):
			hold.merge(town_price, true)
	if men.size() < int(options.army_from):
		return
	if bot._barracks_count < int(options.barracks) and ResourceManager.get_resource(0, "food") > 150 and _all_busy() and not bot._has_building_under_construction(BARRACKS) and _pays(BuildingData.get_building_cost(BARRACKS, 0), hold):
		_build(BARRACKS)
	for barracks: Variant in bot._get_buildings_of_type(BARRACKS):
		if barracks.state == BuildingBase.State.ACTIVE and int(barracks.get_production_queue().get_queue_size()) < 2 and room > 1 and _pays(UnitData.get_unit_cost(UnitData.UnitType.INFANTRY, 0), hold) and trained < int(options.army_until):
			main._on_ai_wants_to_train(barracks, UnitData.UnitType.INFANTRY)
			trained += 1


func _note_delivery(kind: String, amount: int, villager_id: int) -> void:
	gathered[kind] += amount
	(yields.get_or_add(at_source.get(villager_id, kind), [0.0, 0]) as Array)[1] += amount


func _name_of(source: Node2D) -> String:
	return "farm" if source is BuildingBase else str(source.kind) if source is WildlifeNode else "berries" if source.resource_type == "food" else str(source.resource_type)


## Another Barracks only when none of the others could take one more man.
func _all_busy() -> bool:
	return bot._get_buildings_of_type(BARRACKS).all(func(one: Variant) -> bool: return one.state == BuildingBase.State.ACTIVE and int(one.get_production_queue().get_queue_size()) >= 2)


func _share(kind: String) -> float:
	return float(options.split[["food", "wood", "gold"].find(kind)])


func _gap(kind: String, counts: Dictionary, all: int) -> float:
	return _share(kind) * all - int(counts[kind])


func _even_out(men: Array, counts: Dictionary) -> void:
	var order: Array = ["food", "wood", "gold"]
	order.sort_custom(func(a: String, b: String) -> bool: return _gap(a, counts, men.size()) > _gap(b, counts, men.size()))
	if _gap(order[0], counts, men.size()) < 1.0 or _gap(order[2], counts, men.size()) > -1.0:
		return
	for villager: Villager in men:
		if villager.get_economy_task() == order[2] and villager.carried_amount < 8 and _send(villager, order[0]):
			return


func _send(villager: Villager, kind: String) -> bool:
	var source: Node2D = bot._find_resource_for_villager(kind, villager)
	return source != null and bot._assign_villager_to_resource(villager, source)


func _pays(cost: Dictionary, hold: Dictionary) -> bool:
	return cost.keys().all(func(kind: String) -> bool: return int(cost[kind]) == 0 or ResourceManager.get_resource(0, kind) - int(cost[kind]) >= int(hold.get(kind, 0)))


func _build(kind: int) -> bool:
	if not ResourceManager.can_afford(0, BuildingData.get_building_cost(kind, 0)):
		return false
	var before: int = main._player_buildings[0].size()
	var place: Vector2i
	if kind == CAMP:
		place = bot._find_build_near_resource(MapData.TileType.FOREST if camps == 0 else MapData.TileType.GOLD_MINE if _share("gold") > 0.0 else MapData.TileType.BERRY_BUSH, Vector2i(2, 2))
	else:
		place = bot._find_build_location(kind)
	if place != Vector2i(-1, -1):
		main._on_ai_wants_to_build(kind, place, false, bot)
	return main._player_buildings[0].size() > before


func _sample() -> void:
	bot._update_building_counts()
	var work: Dictionary = {}
	for villager: Villager in bot._get_villagers():
		var task: String = villager.get_economy_task()
		work[task] = int(work.get(task, 0)) + 1
	rows.append({"t": roundi(GameManager.game_time), "villagers": bot._get_villagers().size(), "soldiers": bot._get_fighting_units().size(),
		"bank": ResourceManager.get_all_resources(0), "gathered": gathered.duplicate(), "farms": bot._farm_count, "barracks": bot._barracks_count, "houses": bot._house_count, "work": work})
