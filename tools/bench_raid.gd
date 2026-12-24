extends "res://tools/deck_fixture.gd"
## One raid in a real match: soldiers on eight woodcutters who work so many
## tiles from home beside their Camp. The raider hunts whoever is nearest,
## leaves those who reached the town alone and sets the Camp on fire when nobody
## is left near. tools/bench_raid.py runs many of these and prints the table.
##   -- --force=riders4|warriors5|archers4 --mode=alone|warriors|tower --tiles=10 --bell=no|hit|sight|SECONDS --seed=101 --out=/tmp/raid.json
## The bell rings at the first hit, as soon as the deck lights it, or so many
## seconds later. The defenders go as soon as it is lit.

const CREW := 8
const WORK_SECONDS := 14.0
const RAID_SECONDS := 75.0
## Hunted down to the door, but nobody waits there for those inside.
const TOWN_TILES := 2.0
const HUNT_TILES := 9.0
const CONTACT_TILES := 4.0
const RIDE := 480.0
## What a raid is judged by: so long after it reached the crew.
const JUDGED_SECONDS := 20.0
const FORCES: Dictionary = {"riders": UnitData.UnitType.CAVALRY, "warriors": UnitData.UnitType.INFANTRY, "archers": UnitData.UnitType.ARCHER}

var options: Dictionary = {"mode": "alone", "bell": "no", "seed": "101", "out": "", "raiders": "0", "force": "riders4", "tiles": "10"}
var crew: Array = []
var riders: Array = []
var guards: Array = []
var camp: BuildingBase
var _arrived: bool = false
var _lit: float = -1.0
var _arrived_at: float = -1.0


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
		var tower: BuildingBase = main._spawn_building(BuildingData.BuildingType.WATCH_TOWER, 0, free_tile(map.world_to_tile(wood - out * 55.0)))
		tower.complete_instantly()
	await step(WORK_SECONDS)
	var from: Vector2i = map.world_to_tile(_way_in(wood, out))
	var size: int = int(options["force"].right(1))
	for index: int in size:
		riders.append(spawn_at(FORCES[options["force"].left(-1)], 1, free_tile(from, index)))
	var start: float = GameManager.game_time
	var hit_at: float = -1.0
	var answered: bool = false
	var over: float = -1.0
	var next: float = 0.0
	var judged: Dictionary = {}
	while GameManager.game_time - start < RAID_SECONDS and over < 0.0:
		await get_tree().process_frame
		var hunted: Array = _living(crew)
		if hit_at < 0.0 and (hunted.size() < CREW or hunted.any(func(worker: UnitBase) -> bool: return worker.hp < worker.max_hp)):
			hit_at = GameManager.game_time - start
		if _lit < 0.0 and deck.snapshot.get("field", {}).get("bell", "") == "hide":
			_lit = GameManager.game_time - start
		if _arrived and _arrived_at < 0.0:
			_arrived_at = GameManager.game_time - start
		if judged.is_empty() and _arrived_at >= 0.0 and GameManager.game_time - start >= _arrived_at + JUDGED_SECONDS:
			judged = _toll(size)
		if not answered and _is_time(hit_at, GameManager.game_time - start):
			answered = true
			Garrison.request_bell(main, _town_center())
		if GameManager.game_time >= next:
			next = GameManager.game_time + 1.0
			if hit_at >= 0.0 or _lit >= 0.0:
				_defend()
			if options.has("trace"):
				print("[T] %.0f alive %d inside %s bell %s dist %s guards %s camp %d riders %s" % [GameManager.game_time - start, hunted.size(), main._player_buildings[0].filter(func(b: BuildingBase) -> bool: return Garrison.capacity_of(b) > 0).map(func(b: BuildingBase) -> int: return Garrison.count(b)), _town_center().bell_active,
					hunted.filter(func(w: UnitBase) -> bool: return w.is_inside_tree()).map(func(w: UnitBase) -> String: return "%d%s" % [int(FieldOrders.tiles_between(w.global_position, town)), "r" if w.is_retreating() else ""]),
					_living(guards).map(func(w: UnitBase) -> String: return "%d:%d" % [int(FieldOrders.tiles_between(w.global_position, town)), w.current_state]), camp.hp if is_instance_valid(camp) else 0,
					_living(riders).map(func(w: UnitBase) -> int: return int(FieldOrders.tiles_between(w.global_position, town)))])
			if not _hunt(hunted, town):
				over = GameManager.game_time - start
	var lost: int = size - _living(riders).size()
	if judged.is_empty():
		judged = _toll(size)
	var row: Dictionary = {"mode": "%s, %s, bell %s" % [options["force"], options["mode"], options["bell"]], "judged": judged, "seed": int(options["seed"]), "raiders": options["raiders"], "tiles": snappedf(FieldOrders.tiles_between(wood, town), 0.1),
		"villagers_lost": CREW - _living(crew).size(), "raiders_lost": lost, "guards_lost": guards.size() - _living(guards).size(), "loot": main.raid_loot.earned[1],
		"lit": snappedf(_lit, 0.1), "first_hit": snappedf(hit_at, 0.1), "seconds": snappedf(over if over >= 0.0 else RAID_SECONDS, 0.1)}
	print("[RAID] %s" % JSON.stringify(row))
	if options["out"] != "":
		FileAccess.open(options["out"], FileAccess.WRITE).store_string(JSON.stringify(row))


## What the raid has done by now.
func _toll(size: int) -> Dictionary:
	return {"villagers": CREW - _living(crew).size(), "raiders": size - _living(riders).size(), "fires": int(main.raid_loot.earned[1]["buildings"])}


## When the defender rings: never, at the first hit, when the deck lights the
## bell, or a number of seconds after that.
func _is_time(hit_at: float, now: float) -> bool:
	if options["bell"].is_valid_float():
		return _lit >= 0.0 and now >= _lit + float(options["bell"])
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
		_arrived = hunted.any(func(worker: UnitBase) -> bool: return FieldOrders.tiles_between(worker.global_position, group) <= CONTACT_TILES) or FieldOrders.tiles_between(group, camp.global_position) < CONTACT_TILES
		if not _arrived:
			for rider: UnitBase in left:
				rider.command_attack_move(camp.global_position)
			return true
	for rider: UnitBase in left:
		var near: Array = prey.filter(func(worker: UnitBase) -> bool: return FieldOrders.tiles_between(worker.global_position, rider.global_position) <= HUNT_TILES)
		near.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
			return a.global_position.distance_squared_to(rider.global_position) < b.global_position.distance_squared_to(rider.global_position))
		# Men on foot share the work: two hunt, the others see to the Camp.
		if options["force"].begins_with("warriors") and left.find(rider) >= 2 and is_instance_valid(camp) and camp.state == BuildingBase.State.ACTIVE and not BuildingFire.is_burning(camp):
			near = []
		if not near.is_empty():
			busy = true
			if rider.attack_target != near[0]:
				rider.command_attack(near[0])
		elif is_instance_valid(camp) and camp.state == BuildingBase.State.ACTIVE and not BuildingFire.is_burning(camp):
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


## Open ground RIDE away from the wood, as straight out from home as can be, from
## where the way to it is not much longer. INF without any.
func _way_in(wood: Vector2, out: Vector2) -> Vector2:
	for degrees: int in [0, 20, -20, 40, -40, 60, -60]:
		var place: Vector2 = wood + out.rotated(deg_to_rad(degrees)) * RIDE
		if not map.is_tile_walkable(map.world_to_tile(place)):
			continue
		var route: PackedVector2Array = map.get_navigation_world_path(place, wood, 90.0)
		var length: float = 0.0
		for index: int in range(1, route.size()):
			length += route[index - 1].distance_to(route[index])
		if length > 0.0 and length < RIDE * 1.4:
			return place
	return Vector2.INF


## The wood whose distance from home is nearest to `--tiles`, with room beyond it.
func _tree(town: Vector2) -> Node2D:
	var best: Node2D = null
	var best_miss: float = INF
	for node: Node in map.get_node("ResourcesContainer").get_children():
		if not node is Node2D or str(node.get("resource_type")) != "wood" or map.pathfinding.get_walkable_tiles_near(map.world_to_tile(node.global_position), 2, CREW).size() < CREW:
			continue
		if not _way_in(node.global_position, (node.global_position - town).normalized()).is_finite():
			continue
		var miss: float = absf(FieldOrders.tiles_between(node.global_position, town) - float(options["tiles"]))
		if miss < best_miss:
			best_miss = miss
			best = node
	return best
