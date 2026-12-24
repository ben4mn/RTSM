extends "res://tools/deck_fixture.gd"
## One raid in a real match: four Horsemen on eight woodcutters who work about
## 20 tiles from home beside their Camp. The raider hunts whoever is nearest,
## leaves those who reached the town alone and burns the Camp when nobody is
## left. tools/bench_raid.py runs many of these and prints the table.
##   -- --mode=nothing|bell|home|sight|warriors|tower --seed=101 --out=/tmp/raid.json
## "bell" rings the town bell at the first hit (it is heard 14 tiles far),
## "home" sends the whole crew home at the first hit, "sight" does that when
## the first two riders are 9 tiles away.

const RIDERS := 4
const CREW := 8
const HOME_TILES := 20.0
const WORK_SECONDS := 14.0
const RAID_SECONDS := 75.0
const TOWN_TILES := 10.0
const HUNT_TILES := 13.0
const SIGHT_TILES := 9.0

var options: Dictionary = {"mode": "nothing", "seed": "101", "out": "", "raiders": "0"}
var crew: Array = []
var riders: Array = []
var guards: Array = []
var camp: BuildingBase


func _init() -> void:
	speed = 3.0
	for argument: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2:
			options[parts[0]] = parts[1]


func boot() -> bool:
	GameManager.selected_map_seed = int(options["seed"])
	return await super()


func run_cases() -> void:
	case_name = "bench_raid"
	for owner: int in 2:
		for unit: Variant in main._player_units[owner].duplicate():
			if is_instance_valid(unit):
				kill(unit)
	await step(0.5)
	GameManager.set_modifier(0, RaidLoot.LOOT_KEY, float(options["raiders"]))
	var town: Vector2 = _town()
	var tree: Node2D = _tree(town)
	var out: Vector2 = (tree.global_position - town).normalized()
	var place: Vector2i = map.world_to_tile(tree.global_position)
	camp = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 1, free_tile(map.world_to_tile(tree.global_position - out * 110.0)))
	camp.complete_instantly()
	for index: int in CREW:
		var worker: Villager = spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(place, index))
		worker.command_gather(tree)
		crew.append(worker)
	if options["mode"] == "warriors":
		for index: int in 4:
			guards.append(spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(map.world_to_tile(camp.global_position), index + 2)))
	elif options["mode"] == "tower":
		var tower: BuildingBase = main._spawn_building(BuildingData.BuildingType.WATCH_TOWER, 1, free_tile(map.world_to_tile(tree.global_position + out.orthogonal() * 90.0)))
		tower.complete_instantly()
	await step(WORK_SECONDS)
	for index: int in RIDERS:
		riders.append(spawn_at(UnitData.UnitType.CAVALRY, 0, free_tile(map.world_to_tile(tree.global_position + out * 480.0), index)))
	var start: float = GameManager.game_time
	var hit_at: float = -1.0
	var answered: bool = false
	var over: float = -1.0
	var next: float = 0.0
	while GameManager.game_time - start < RAID_SECONDS and over < 0.0:
		await get_tree().process_frame
		var hunted: Array = _living(crew)
		if hit_at < 0.0 and (hunted.size() < CREW or hunted.any(func(worker: UnitBase) -> bool: return worker.hp < worker.max_hp)):
			hit_at = GameManager.game_time - start
		if not answered and (hit_at >= 0.0 or options["mode"] == "sight" and _riders_near(hunted)):
			answered = true
			_answer(hunted)
		if GameManager.game_time >= next:
			next = GameManager.game_time + 1.0
			if not _hunt(hunted, town):
				over = GameManager.game_time - start
	var dead: int = CREW - _living(crew).size()
	var lost: int = RIDERS - _living(riders).size()
	var row: Dictionary = {"mode": options["mode"], "seed": int(options["seed"]), "raiders": options["raiders"], "tiles": snappedf(FieldOrders.tiles_between(tree.global_position, town), 0.1),
		"villagers_lost": dead, "riders_lost": lost, "guards_lost": guards.size() - _living(guards).size(), "loot": main.raid_loot.earned[0],
		"first_hit": snappedf(hit_at, 0.1), "seconds": snappedf(over if over >= 0.0 else RAID_SECONDS, 0.1)}
	print("[RAID] %s" % JSON.stringify(row))
	if options["out"] != "":
		FileAccess.open(options["out"], FileAccess.WRITE).store_string(JSON.stringify(row))
	expect(hit_at >= 0.0 or options["mode"] == "sight" or lost == RIDERS, "nobody was hit")


func _answer(hunted: Array) -> void:
	match options["mode"]:
		"bell":
			Garrison.ring(_town_center())
		"home", "sight":
			Garrison.order_garrison(hunted, _town_center())
		"warriors":
			for guard: UnitBase in _living(guards):
				guard.command_attack_move((_living(riders)[0] as UnitBase).global_position)


## False when there is nothing left to raid.
func _hunt(hunted: Array, town: Vector2) -> bool:
	var left: Array = _living(riders)
	if left.is_empty():
		return false
	var prey: Array = hunted.filter(func(worker: UnitBase) -> bool:
		return worker.is_inside_tree() and worker.current_state != UnitBase.State.GARRISONED and FieldOrders.tiles_between(worker.global_position, town) > TOWN_TILES)
	var busy: bool = false
	for rider: UnitBase in left:
		var near: Array = prey.filter(func(worker: UnitBase) -> bool: return FieldOrders.tiles_between(worker.global_position, rider.global_position) <= HUNT_TILES)
		near.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
			return a.global_position.distance_squared_to(rider.global_position) < b.global_position.distance_squared_to(rider.global_position))
		if not near.is_empty():
			busy = true
			if rider.attack_target != near[0]:
				rider.command_attack(near[0])
		elif is_instance_valid(camp) and camp.state == BuildingBase.State.ACTIVE:
			busy = true
			if rider.attack_building_target != camp:
				rider.command_attack_building(camp)
	return busy


func _riders_near(hunted: Array) -> bool:
	return _living(riders).filter(func(rider: UnitBase) -> bool:
		return hunted.any(func(worker: UnitBase) -> bool: return FieldOrders.tiles_between(worker.global_position, rider.global_position) <= SIGHT_TILES)).size() >= 2


func _living(units: Array) -> Array:
	return units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD)


func _town_center() -> BuildingBase:
	return main._player_buildings[1].filter(func(entry: BuildingBase) -> bool: return entry.building_type == BuildingData.BuildingType.TOWN_CENTER)[0]


func _town() -> Vector2:
	return Garrison.footprint_center(_town_center())


## The wood whose distance from home is nearest to 20 tiles, with room beyond it.
func _tree(town: Vector2) -> Node2D:
	var best: Node2D = null
	var best_miss: float = INF
	for node: Node in map.get_node("ResourcesContainer").get_children():
		if not node is Node2D or str(node.get("resource_type")) != "wood" or map.pathfinding.get_walkable_tiles_near(map.world_to_tile(node.global_position), 2, CREW).size() < CREW:
			continue
		var beyond: Vector2 = node.global_position + (node.global_position - town).normalized() * 480.0
		if map.get_navigation_world_path(town, beyond).is_empty():
			continue
		var miss: float = absf(FieldOrders.tiles_between(node.global_position, town) - HOME_TILES)
		if miss < best_miss:
			best_miss = miss
			best = node
	return best
