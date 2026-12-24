extends Node
## What the villagers of a player do whom he forgets, as JSON for
## tools/villagers_at_work.py. A short opening is played through the deck
## (villagers, Homes, two to Gold), then nobody touches anything any more.
## Options: --seed --map --difficulty --civ --opening --max-seconds --output

const B := BuildingData.BuildingType
const LOOK_SECONDS := 0.5

var options: Dictionary = {"seed": "100", "map": "0", "difficulty": "0", "civ": "0", "opening": "150", "max-seconds": "420", "output": ""}
var main: Node
var map: Node2D
var result: Dictionary = {"all": 0.0, "idle": 0.0, "hiding": 0.0, "deaths": 0, "gathered": {"food": 0, "wood": 0, "gold": 0}, "minutes": [], "farms": 0, "near_enemies": 0.0}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2 and options.has(parts[0]):
			options[parts[0]] = parts[1]
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_civilization = int(options["civ"])
	GameManager.selected_opponent_civilization = (int(options["civ"]) + 1) % 3
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_difficulty = int(options["difficulty"])
	GameManager.selected_population_limit = 100
	GameManager.selected_map_seed = int(options["seed"])
	GameManager.selected_map_archetype = int(options["map"])
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	while main.get("_building_placement") == null or GameManager.current_state != GameManager.GameState.PLAYING:
		await get_tree().process_frame
	map = main.game_map
	ResourceManager.resources_changed.connect(_on_stock)
	_last = ResourceManager.get_all_resources(0).duplicate()
	var next: float = 0.0
	var opening: float = float(options["opening"])
	var miners: int = 0
	while GameManager.game_time < float(options["max-seconds"]) and GameManager.current_state == GameManager.GameState.PLAYING:
		await get_tree().process_frame
		if GameManager.game_time < next:
			continue
		next += LOOK_SECONDS
		if GameManager.game_time < opening:
			_play_opening()
			if GameManager.game_time > 60.0 and miners < 2:
				miners += 1
				main.deck_orders.handlers[&"town"].moves.send("gold")
		else:
			_look()
	result["end"] = GameManager.game_time
	result["options"] = options
	result["villagers"] = _villagers().size()
	result["stock"] = ResourceManager.get_all_resources(0)
	result["farms"] = main._player_buildings[0].filter(func(one: Variant) -> bool: return is_instance_valid(one) and one.building_type == B.FARM).size()
	var file := FileAccess.open(str(options["output"]), FileAccess.WRITE)
	file.store_string(JSON.stringify(result))
	file.close()
	get_tree().quit()


var _last: Dictionary = {}

func _on_stock(player_id: int, kind: String, amount: int) -> void:
	if player_id == 0 and _last.has(kind):
		if amount > int(_last[kind]) and GameManager.game_time >= float(options["opening"]):
			result["gathered"][kind] = int(result["gathered"].get(kind, 0)) + amount - int(_last[kind])
		_last[kind] = amount


func _villagers() -> Array:
	return main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit is Villager and unit.current_state != UnitBase.State.DEAD)


func _play_opening() -> void:
	var town: BuildingBase = main._player_town_center
	if not is_instance_valid(town):
		return
	if town.get_production_queue().get_queue_size() < 2 and _villagers().size() < 14:
		town.get_production_queue().enqueue_unit(UnitData.UnitType.VILLAGER)
	var player: Dictionary = GameManager.players[0]
	var coming: bool = main._player_buildings[0].any(func(one: Variant) -> bool: return is_instance_valid(one) and one.building_type == B.HOUSE and one.state == BuildingBase.State.CONSTRUCTING)
	if not coming and int(player["population_cap"]) - GameManager.get_committed_population(0) <= 3 and ResourceManager.can_afford(0, BuildingData.get_building_cost(B.HOUSE, 0)):
		main.deck_orders.handlers[&"build"].build_near_home(B.HOUSE)


var _count: int = -1

func _look() -> void:
	var now: int = int(GameManager.game_time / 60.0)
	while result["minutes"].size() <= now:
		result["minutes"].append({"all": 0.0, "idle": 0.0, "food": 0, "wood": 0, "gold": 0})
	var minute: Dictionary = result["minutes"][now]
	var workers: Array = _villagers()
	if _count > workers.size():
		result["deaths"] += _count - workers.size()
	_count = workers.size()
	var enemies: Array = map.get_visible_enemy_units_for_player(0).filter(func(enemy: Variant) -> bool: return is_instance_valid(enemy) and enemy.damage > 0.0 and not enemy is Villager)
	for worker: Villager in workers:
		result["all"] += LOOK_SECONDS
		minute["all"] += LOOK_SECONDS
		var job: String = worker.get_economy_task()
		if minute.has(job):
			minute[job] += 1
		if worker.current_state == UnitBase.State.IDLE:
			result["idle"] += LOOK_SECONDS
			minute["idle"] += LOOK_SECONDS
		elif worker.current_state == UnitBase.State.GARRISONED or worker.is_auto_recovering():
			result["hiding"] += LOOK_SECONDS
		if enemies.any(func(enemy: UnitBase) -> bool: return enemy.global_position.distance_to(worker.global_position) < 200.0):
			result["near_enemies"] += LOOK_SECONDS
