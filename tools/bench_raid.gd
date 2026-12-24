extends "res://tools/deck_fixture.gd"
## One raid in a real match: four Horsemen on eight woodcutters who work about
## 20 tiles from home beside their Camp. The raider hunts whoever is nearest,
## leaves those who reached the town alone and burns the Camp when nobody is
## left. tools/bench_raid.py runs many of these and prints the table.
##   -- --mode=alone|warriors|tower --bell=no|hit|sight --seed=101 --out=/tmp/raid.json
## The bell rings at the first hit, or as soon as the deck lights it.

const RIDERS := 4
const CREW := 8
const HOME_TILES := 20.0
const WORK_SECONDS := 14.0
const RAID_SECONDS := 75.0
const TOWN_TILES := 10.0
const HUNT_TILES := 9.0

var options: Dictionary = {"mode": "alone", "bell": "no", "seed": "101", "out": "", "raiders": "0"}
var crew: Array = []
var riders: Array = []
var guards: Array = []
var camp: BuildingBase
var _arrived: bool = false
var _lit: float = -1.0


func _init() -> void:
	speed = 1.0  # tools/bench_raid.py runs with a fixed frame time, as fast as it goes.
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
	GameManager.set_modifier(1, RaidLoot.LOOT_KEY, float(options["raiders"]))
	var town: Vector2 = _town()
	var tree: Node2D = _tree(town)
	var wood: Vector2 = tree.global_position
	var out: Vector2 = (wood - town).normalized()
	var place: Vector2i = map.world_to_tile(wood)
	camp = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 0, free_tile(map.world_to_tile(wood - out * 110.0)))
	camp.complete_instantly()
	for index: int in CREW:
		var worker: Villager = spawn_at(UnitData.UnitType.VILLAGER, 0, free_tile(place, index))
		crew.append(worker)
	await step(1.0)  # They have to see the wood first.
	for worker: Villager in crew:
		expect(worker.command_gather(tree), "a worker does not work")
	if options["mode"] == "warriors":
		for index: int in 4:
			guards.append(spawn_at(UnitData.UnitType.INFANTRY, 0, free_tile(map.world_to_tile(camp.global_position), index + 2)))
	elif options["mode"] == "tower":
		var tower: BuildingBase = main._spawn_building(BuildingData.BuildingType.WATCH_TOWER, 0, free_tile(map.world_to_tile(wood + out.orthogonal() * 90.0)))
		tower.complete_instantly()
	await step(WORK_SECONDS)
	for index: int in RIDERS:
		riders.append(spawn_at(UnitData.UnitType.CAVALRY, 1, free_tile(map.world_to_tile(wood + out * 480.0), index)))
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
		if _lit < 0.0 and deck.snapshot.get("field", {}).get("bell", "") == "hide":
			_lit = GameManager.game_time - start
		if not answered and _is_time(hit_at):
			answered = true
			Garrison.request_bell(main, _town_center())
		if GameManager.game_time >= next:
			next = GameManager.game_time + 1.0
			if hit_at >= 0.0:
				_defend()
			if options.has("trace"):
				print("[T] %.0f alive %d inside %s bell %s dist %s riders %s" % [GameManager.game_time - start, hunted.size(), main._player_buildings[0].filter(func(b: BuildingBase) -> bool: return Garrison.capacity_of(b) > 0).map(func(b: BuildingBase) -> int: return Garrison.count(b)), _town_center().bell_active,
					hunted.filter(func(w: UnitBase) -> bool: return w.is_inside_tree()).map(func(w: UnitBase) -> int: return int(FieldOrders.tiles_between(w.global_position, town))),
					_living(riders).map(func(w: UnitBase) -> int: return int(FieldOrders.tiles_between(w.global_position, town)))])
			if not _hunt(hunted, town):
				over = GameManager.game_time - start
	var dead: int = CREW - _living(crew).size()
	var lost: int = RIDERS - _living(riders).size()
	var row: Dictionary = {"mode": "%s, bell %s" % [options["mode"], options["bell"]], "seed": int(options["seed"]), "raiders": options["raiders"], "tiles": snappedf(FieldOrders.tiles_between(wood, town), 0.1),
		"villagers_lost": dead, "riders_lost": lost, "guards_lost": guards.size() - _living(guards).size(), "loot": main.raid_loot.earned[1],
		"lit": snappedf(_lit, 0.1), "first_hit": snappedf(hit_at, 0.1), "seconds": snappedf(over if over >= 0.0 else RAID_SECONDS, 0.1)}
	print("[RAID] %s" % JSON.stringify(row))
	if options["out"] != "":
		FileAccess.open(options["out"], FileAccess.WRITE).store_string(JSON.stringify(row))
	expect(hit_at >= 0.0 or options["bell"] == "sight" or lost == RIDERS, "nobody was hit")


## When the defender rings: never, at the first hit, or when the deck lights the bell.
func _is_time(hit_at: float) -> bool:
	match options["bell"]:
		"hit":
			return hit_at >= 0.0
		"sight":
			return _lit >= 0.0
	return false


func _defend() -> void:
	var left: Array = _living(riders)
	for guard: UnitBase in _living(guards):
		if not is_instance_valid(guard.attack_target) and not left.is_empty():
			left.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(guard.global_position) < b.global_position.distance_squared_to(guard.global_position))
			guard.command_attack_move(left[0].global_position)


## False when there is nothing left to raid.
func _hunt(hunted: Array, town: Vector2) -> bool:
	var left: Array = _living(riders)
	if left.is_empty():
		return false
	var prey: Array = hunted.filter(func(worker: UnitBase) -> bool:
		return worker.is_inside_tree() and worker.current_state != UnitBase.State.GARRISONED and FieldOrders.tiles_between(worker.global_position, town) > TOWN_TILES)
	var busy: bool = false
	var group: Vector2 = left.reduce(func(sum: Vector2, rider: UnitBase) -> Vector2: return sum + rider.global_position, Vector2.ZERO) / left.size()
	if not _arrived:
		_arrived = hunted.any(func(worker: UnitBase) -> bool: return FieldOrders.tiles_between(worker.global_position, group) <= HUNT_TILES * 0.7) or FieldOrders.tiles_between(group, camp.global_position) < 5.0
		if not _arrived:
			for rider: UnitBase in left:
				rider.command_attack_move(camp.global_position)
			return true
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


func _living(units: Array) -> Array:
	return units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD)


func _town_center() -> BuildingBase:
	return main._player_buildings[0].filter(func(entry: BuildingBase) -> bool: return entry.building_type == BuildingData.BuildingType.TOWN_CENTER)[0]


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
