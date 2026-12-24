extends Node
## Manual steps on real forest terrain, depletion, Villager motion and deposits.
## Times below measure simulated journeys, not engine throughput.

class HaulMap extends "res://scripts/map/game_map.gd":
	var hidden_tiles: Array[Vector2i] = []
	var blocked := Vector2.INF
	var probes := 0
	var whole_map_lookups := 0
	var watched := Vector2.INF
	var approaches := 0
	var edge_routes := 0
	var long_edges := false
	var reject_new_routes := false

	func get_navigation_world_path(start: Vector2, target: Vector2, radius: float = 4.0, limit: int = NAVIGATION_MAX_GOAL_RADIUS_TILES) -> PackedVector2Array:
		if watched.is_finite() and target.distance_to(watched) <= MapData.TILE_WIDTH:
			if radius == Villager.GATHER_APPROACH_DISTANCE and target == watched:
				approaches += 1
			elif radius == UnitBase.NAVIGATION_POINT_TOLERANCE:
				edge_routes += 1
				if long_edges:
					return PackedVector2Array([start, start + Vector2(160, 0), target])
			if reject_new_routes:
				return PackedVector2Array()
		if target == blocked:
			probes += 1
			# An ordinary move can return a fallback endpoint out of work range.
			return PackedVector2Array([start])
		return super.get_navigation_world_path(start, target, radius, limit)

	func get_nearest_reachable_resource_node(kind: String, start: Vector2, owner: int = -1, excluded: Dictionary = {}, worker: Node2D = null) -> Node2D:
		whole_map_lookups += 1
		return super.get_nearest_reachable_resource_node(kind, start, owner, excluded, worker)

	func _ready() -> void:
		terrain_layer.tile_set = TilesetBuilder.build_terrain_tileset()
		set_process(false)
	func is_entity_visible_to_player(entity: Node2D, owner: int = 0) -> bool:
		return is_tile_visible_to_player(world_to_tile(entity.global_position), owner)
	func is_tile_visible_to_player(tile: Vector2i, _owner: int = 0) -> bool:
		return tile not in hidden_tiles

class CheckedSource extends ResourceNode:
	var inspected := 0
	func is_harvestable_by(owner: int = -1) -> bool:
		inspected += 1
		return super.is_harvestable_by(owner)


const FIRST := Vector2i(40, 28)
const STEP := 1.0 / 30.0
var _world: HaulMap
var _failures: Array[String] = []
var _loads: Array[int] = []
var _time: float = 0.0
var _times: Array[float] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	var generated := MapGenerator.new(1613, MapData.MapArchetype.WOODLAND_FLANKS)
	generated.generate()
	var stock: Dictionary = {}
	for tile: Vector2i in generated._resource_amounts:
		if generated.get_tile(tile) == MapData.TileType.FOREST:
			var amount := generated.get_resource_amount(tile)
			stock[amount] = int(stock.get(amount, 0)) + 1
	print("Woodland Flanks 1613 trees by stock ", stock)
	_long_haul(0)
	_long_haul(1)
	for mode: String in ["camp", "hidden", "unreachable", "mixed", "queued", "distant", "opening", "gold", "food", "danger"]:
		_first_trip(mode)
	for mode: String in ["reuse", "occupied", "detour"]:
		_handoff(mode)
	_competing_workers()
	_urgent_dropoff()
	_interrupt()
	for failure: String in _failures:
		push_error("[FAIL] wood_haul " + failure)
	if _failures.is_empty():
		print("[PASS] wood_haul")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _long_haul(owner: int) -> void:
	_start(owner)
	var worker := _worker(owner)
	for i: int in 7:
		_source(FIRST + Vector2i.RIGHT * i, 3)
	_check(worker.command_gather(_world.resource_nodes[FIRST]), "start gathering")
	var first_cut := -1.0
	for tick: int in 6000:
		_step(worker)
		if first_cut < 0.0 and worker.carried_amount > 0:
			first_cut = _time
		if worker.current_state == UnitBase.State.IDLE:
			break
	print("haul p%d first cut %.2f loads %s deposits %s" % [owner, first_cut, _loads, _times])
	_check(first_cut > 0.7 and first_cut < 1.0, "unchanged first harvest interval")
	_check(_times.size() == 2 and _times.back() < 70.0, "two short deliveries beat seven distant returns")
	_check(_world.whole_map_lookups <= 1, "chaining skips global resource scans")
	_check(_loads == [20, 1], "distant crew fills its bag before returning, then delivers the last log")
	_check(_world.resource_nodes.is_empty() and worker.carried_amount == 0 and worker.current_state == UnitBase.State.IDLE, "final tree exhausted and worker idle")
	_check(ResourceManager.get_resource(owner, "wood") == 21, "only harvested wood credited")
	_world.free()


func _first_trip(mode: String) -> void:
	_start()
	var worker := _worker()
	var kind := mode if mode in ["food", "gold"] else "wood"
	var first := _source(FIRST, 75 if mode == "opening" else 3, kind)
	var other := _source(FIRST + Vector2i.RIGHT * (4 if mode == "distant" else 1), 3, kind)
	if mode == "camp":
		_depot(BuildingData.BuildingType.RESOURCE_CAMP, FIRST + Vector2i(-4, -1), 0)
	elif mode == "hidden":
		_world.hidden_tiles.append(other.tile_position)
	elif mode == "unreachable":
		_world.blocked = other.position
	elif mode == "mixed":
		var berry := _source(FIRST + Vector2i.LEFT * 2, 25, "food")
		_check(worker.command_gather(berry), "first gather real food")
		for tick: int in 90:
			_step(worker)
			if worker.carried_amount > 0:
				break
		_check(worker.carried_amount == 1, "partial food acquired")
	elif mode == "opening":
		first.harvest(72) # Other workers have left a small remainder of a large tree.
	elif mode == "danger":
		_depot(BuildingData.BuildingType.WATCH_TOWER, FIRST + Vector2i(3, 0), 1)
	_check(worker.command_gather(first), mode + " accepts job")
	if mode == "queued":
		_check(worker.enqueue_order({"kind": "move", "position": _world.tile_to_world(FIRST + Vector2i(0, 6))}), "queue a manual move")
	var probes_before_delivery := 0
	for tick: int in 750:
		_step(worker)
		if worker.is_returning_resources():
			probes_before_delivery = _world.probes
		if ResourceManager.get_resource(0, kind) > 0 or (mode == "queued" and worker.current_state == UnitBase.State.IDLE):
			break
	if mode == "queued":
		_check(worker.carried_amount == 3 and worker.queued_orders.is_empty() and worker.current_state == UnitBase.State.IDLE, "queued move precedes automatic work with cargo intact")
	else:
		_check(ResourceManager.get_resource(0, kind) == 3, mode + " returns first partial load")
	_check(other.remaining == 3, mode + " never harvested second target before returning")
	if mode == "camp":
		_check(_time < 6.0, "nearby camp receives the short haul promptly")
	elif mode == "hidden":
		_check(other.inspected == 0, "no hidden stock probe")
	elif mode == "unreachable":
		_check(probes_before_delivery == 1, "one local preflight, no retry loop")
	elif mode == "mixed":
		_check(ResourceManager.get_resource(0, "food") == 1, "mixed load deposits both earned types")
	_world.free()


func _handoff(mode: String) -> void:
	_start()
	var worker := _worker()
	var first := _source(FIRST, 3)
	var other := _source(FIRST + Vector2i.RIGHT, 75)
	_world.watched = other.position
	if mode != "reuse":
		var neighbor := _worker()
		neighbor.position = other.position
		_world.long_edges = mode == "detour"
	_check(worker.command_gather(first), mode + " starts work")
	for tick: int in 150:
		_step(worker)
		if first.remaining == 0:
			break
	var prior_edges := _world.edge_routes
	if mode == "detour":
		_check(prior_edges > 0 and worker.gather_target != other, "long detour to an unoccupied edge rejected before handoff")
	else:
		_check(worker.gather_target == other and worker._service_target_id == other.get_instance_id(), mode + " reserves the inspected work point at handoff")
		_check(not worker.path.is_empty() and worker.path[-1] == worker._service_destination, mode + " installs the actual route")
		if mode == "occupied":
			_check(prior_edges > 0 and worker._service_destination.distance_to(other.position) >= StandingPlaces.SPACING, "crowded tree uses an available edge")
		# Any duplicate lookup would fail. The reserved route must suffice.
		_world.reject_new_routes = true
	for tick: int in 1200:
		_step(worker)
		if worker.is_returning_resources():
			break
	_check(worker.is_returning_resources() and _world.whole_map_lookups == 0, mode + " delivers without a global retarget")
	_check(_world.approaches == 1 and _world.edge_routes == prior_edges, mode + " does not plan the same leg twice")
	_world.reject_new_routes = false
	for tick: int in 600:
		_step(worker)
		if not _loads.is_empty():
			break
	var expected := 3 if mode == "detour" else 20
	_check(_loads == [expected] and other.remaining == 78 - expected, mode + " only delivered stock was removed")
	print("Handoff ", mode, " 3 to 75, first load ", _loads, " at ", _times, " edge probes ", prior_edges)
	_world.free()


func _competing_workers() -> void:
	_start()
	for i: int in 12:
		_source(FIRST + Vector2i(i % 4, i / 4), 3)
	var crew: Array[Villager] = []
	for i: int in 4:
		var worker := _worker()
		_check(worker.command_gather(_world.resource_nodes[FIRST]), "shared wood order")
		crew.append(worker)
	for tick: int in 5400:
		_time += STEP
		var done := true
		for worker: Villager in crew:
			worker._process(STEP)
			if worker.current_state != UnitBase.State.IDLE:
				done = false
		if done:
			break
	print("Shared grove loads ", _loads, " deposits ", _times)
	_check(_time < 180.0 and _world.resource_nodes.is_empty() and ResourceManager.get_resource(0, "wood") == 36, "shared forest terminates with exactly its finite stock")
	for worker: Villager in crew:
		_check(worker.carried_amount == 0 and worker.current_state == UnitBase.State.IDLE, "no worker chases a depleted tree")
	_world.free()


func _urgent_dropoff() -> void:
	_start()
	var worker := _worker()
	var first := _source(FIRST, 3)
	var other := _source(FIRST + Vector2i.RIGHT, 75)
	_check(worker.command_gather(first), "start a distant low-bank trip")
	for tick: int in 150:
		_step(worker)
		if worker.gather_target == other:
			break
	var tc := get_tree().get_first_node_in_group("dropoff_buildings") as BuildingBase
	_check(worker.gather_target == other and worker.command_dropoff(tc), "direct depot order interrupts a chain")
	for tick: int in 600:
		_step(worker)
		if not _loads.is_empty():
			break
	_check(_loads == [3] and _time < 10.0 and other.remaining == 75, "urgent credit is never held for a full bag")
	_check(worker.gather_target == other and worker.has_active_gather_order(), "urgent drop-off resumes the chosen work")
	print("Direct TC order, first load ", _loads, " at ", _times)
	_world.free()


func _interrupt() -> void:
	_start()
	var worker := _worker()
	var first := _source(FIRST, 3)
	var other := _source(FIRST + Vector2i.RIGHT, 3)
	_check(worker.command_gather(first), "interruptible trip")
	for tick: int in 120:
		_step(worker)
		if worker.gather_target == other:
			break
	_check(worker.gather_target == other and worker.carried_amount == 3, "adjacent job accepted")
	worker.command_stop()
	for tick: int in 90:
		_step(worker)
	_check(worker.current_state == UnitBase.State.IDLE and worker.carried_amount == 3 and other.remaining == 3, "Stop cancels next cut and preserves cargo")
	_check(worker.command_return_resources(), "explicit return takes priority")
	for tick: int in 600:
		_step(worker)
	_check(_loads == [3] and other.remaining == 3, "manual delivery never resumes cancelled job")
	_world.free()


func _start(owner: int = 0) -> void:
	_loads.clear()
	_times.clear()
	_time = 0.0
	ResourceManager.reset()
	ResourceManager.initialize_player(owner, {"food": 0, "wood": 0, "gold": 0})
	var scene: Node2D = load("res://scenes/map/game_map.tscn").instantiate()
	scene.set_script(HaulMap)
	_world = scene as HaulMap
	_world.map_generator = MapGenerator.new(1613)
	_world.map_generator._init_grid()
	_world.pathfinding = Pathfinding.new(_world.map_generator)
	add_child(_world)
	_depot(BuildingData.BuildingType.TOWN_CENTER, Vector2i(23, 26), owner)


func _depot(kind: int, tile: Vector2i, owner: int) -> BuildingBase:
	var depot := BuildingBase.new()
	depot.building_type = kind
	depot.player_owner = owner
	depot.position = _world.tile_to_world(tile)
	_world.add_child(depot)
	depot.complete_instantly()
	depot.set_process(false)
	_world.place_building_obstacle(tile, depot.footprint)
	return depot


func _source(tile: Vector2i, amount: int, kind: String = "wood") -> CheckedSource:
	var source := CheckedSource.new()
	source.resource_type = kind
	source.total_amount = amount
	source.tile_position = tile
	source.position = _world.tile_to_world(tile)
	_world.add_child(source)
	_world.resource_nodes[tile] = source
	var terrain: MapData.TileType = {"wood": MapData.TileType.FOREST, "food": MapData.TileType.BERRY_BUSH, "gold": MapData.TileType.GOLD_MINE}[kind]
	_world.map_generator.grid[tile.y][tile.x] = terrain
	_world.pathfinding.update_tile(tile, terrain)
	source.depleted.connect(_world._on_resource_depleted.bind(tile))
	return source


func _worker(owner: int = 0) -> Villager:
	var worker: Villager = load("res://scenes/units/villager.tscn").instantiate()
	worker.player_owner = owner
	worker.position = _world.tile_to_world(FIRST + Vector2i.LEFT)
	_world.add_child(worker)
	worker.set_process(false)
	worker.resource_deposited.connect(func(kind: String, amount: int) -> void:
		if kind == "wood":
			_loads.append(amount)
			_times.append(snappedf(_time, 0.01))
	)
	worker.carry_capacity = 20  # The trees below are counted for a bag of twenty.
	return worker


func _step(worker: Villager) -> void:
	_time += STEP
	worker._process(STEP)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
