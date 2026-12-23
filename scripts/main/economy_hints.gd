class_name EconomyHints
extends Node
## Finds wood and gold crews whose patch runs out, and the nearest known patch
## beyond it, for the stocks of the deck. Reads the player's own workers and
## explored resources only.

const POLL_SECONDS: float = 2.0
const LOCAL_RADIUS_TILES: float = 6.0
const CAMP_NEAR_TILES: float = 5.0
## "Running out": the worked patch holds less than this per worker on it.
const RUNNING_OUT_PER_WORKER: int = 45
const RUNNING_OUT_FLOOR: int = 120
const HINT_START_SECONDS: float = 90.0

var main: Node = null
var _poll: float = 0.0
## "wood" and "gold" -> what assess() found last, for the deck.
var facts_by_resource: Dictionary = {}
var _last_local_stock: Dictionary[Vector2i, int] = {}


static func install(match_main: Node) -> void:
	var node := EconomyHints.new()
	node.name = "EconomyHints"
	node.main = match_main
	node.process_mode = Node.PROCESS_MODE_PAUSABLE
	match_main.add_child(node)


static func of(match_main: Node) -> EconomyHints:
	return match_main.get_node_or_null("EconomyHints") as EconomyHints if is_instance_valid(match_main) else null


func _process(delta: float) -> void:
	if not is_instance_valid(main) or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if NetworkSession.server_mode or main.get("hud") == null:
		return
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = POLL_SECONDS
	if GameManager.game_time < HINT_START_SECONDS:
		return
	refresh()


func _map() -> Node2D:
	return main.get("game_map") as Node2D


func _workers() -> Array[Villager]:
	var result: Array[Villager] = []
	var rosters: Variant = main.get("_player_units")
	if not rosters is Array or (rosters as Array).is_empty():
		return result
	for entry: Variant in (rosters as Array)[0]:
		if is_instance_valid(entry) and entry is Villager and (entry as Villager).player_owner == 0 and (entry as Villager).current_state != UnitBase.State.DEAD:
			result.append(entry as Villager)
	return result


func refresh() -> void:
	var workers: Array[Villager] = _workers()
	for resource: String in ["wood", "gold"]:
		facts_by_resource[resource] = assess(resource, workers)


# -----------------------------------------------------------------------------
#  Running out
# -----------------------------------------------------------------------------

func _resource_nodes(resource: String) -> Array[ResourceNode]:
	var result: Array[ResourceNode] = []
	var map: Node2D = _map()
	if map == null:
		return result
	for entry: Variant in (map.get("resource_nodes") as Dictionary).values():
		if is_instance_valid(entry) and entry is ResourceNode and (entry as ResourceNode).resource_type == resource and (entry as ResourceNode).remaining > 0:
			result.append(entry as ResourceNode)
	return result


func _known(node: ResourceNode) -> bool:
	var map: Node2D = _map()
	var fog: Node = map.get("fog_of_war") as Node
	if fog == null or not fog.has_method("is_explored"):
		return true
	return bool(fog.call("is_explored", node.tile_position))


## Idle, unselected villagers whose remembered job (TouchEconomy) was
## `resource`, with where that job was: a crew whose patch ran out.
func stranded(resource: String, workers: Array[Villager] = []) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var economy: TouchEconomy = TouchEconomy.of(main)
	if economy == null:
		return result
	if workers.is_empty():
		workers = _workers()
	for worker: Villager in workers:
		if worker.current_state != UnitBase.State.IDLE or worker.is_selected or not worker.queued_orders.is_empty() or worker.is_auto_recovering():
			continue
		var job: Dictionary = economy._jobs.get(worker.get_instance_id(), {})
		if str(job.get("resource", "")) != resource or job.get("build") is WeakRef and is_instance_valid((job["build"] as WeakRef).get_ref()):
			continue
		result.append({"worker": worker, "position": job.get("position", worker.global_position)})
	return result


## Facts for one resource: workers on it (and idle ones whose patch ran out),
## the stock left around their patches and the nearest explored patch beyond
## them (null when none is known).
func assess(resource: String, workers: Array[Villager] = []) -> Dictionary:
	if workers.is_empty():
		workers = _workers()
	var anchors: Array[Vector2] = []
	var on_it: int = 0
	var points: Array[Vector2] = []
	for worker: Villager in workers:
		if worker.get_economy_task() != resource:
			continue
		# A position-only order is still approaching remembered ground. Empty
		# terrain along the route says nothing about that unseen patch.
		var target: Variant = worker.gather_target
		if not is_instance_valid(target) and worker._has_gather_last_known_position:
			continue
		on_it += 1
		points.append((target as Node2D).global_position if is_instance_valid(target) and target is Node2D else worker.global_position)
	var idle_crew: Array[Dictionary] = stranded(resource, workers)
	for entry: Dictionary in idle_crew:
		points.append(entry.position)
	for anchor: Vector2 in points:
		var duplicate: bool = false
		for existing: Vector2 in anchors:
			if existing.distance_squared_to(anchor) < 1600.0:
				duplicate = true
				break
		if not duplicate:
			anchors.append(anchor)
	var map: Node2D = _map()
	var local: int = 0
	var next_node: ResourceNode = null
	var next_distance: float = INF
	var centre: Vector2 = Vector2.ZERO
	for anchor: Vector2 in anchors:
		centre += anchor
	if not anchors.is_empty():
		centre /= float(anchors.size())
	for node: ResourceNode in _resource_nodes(resource):
		if anchors.is_empty() or not _known(node):
			continue
		if _near_crew(node.global_position, anchors):
			if map.is_tile_visible_to_player(node.tile_position, 0):
				_last_local_stock[node.tile_position] = node.remaining
				local += node.remaining
			continue
		var distance: float = node.global_position.distance_squared_to(centre)
		if distance < next_distance:
			next_distance = distance
			next_node = node
	# Include last sightings even if the live node was depleted behind fog.
	# The last poll can be newer than FogMemory's snapshot during delivery.
	if not anchors.is_empty() and map != null and is_instance_valid(map.fog_memory):
		for seen: Dictionary in map.fog_memory.resources.values():
			var tile: Vector2i = seen.tile
			if seen.resource_type != resource or map.is_tile_visible_to_player(tile, 0) or not map.fog_of_war.is_explored(tile):
				continue
			if _near_crew(map.tile_to_world(tile), anchors):
				var amount := int(seen.remaining)
				local += mini(amount, _last_local_stock.get(tile, amount))
	var crew: int = on_it + idle_crew.size()
	var limit: int = maxi(RUNNING_OUT_FLOOR, crew * RUNNING_OUT_PER_WORKER)
	# A lone parked villager is the player's choice; two or more idle from one
	# job is a crew whose patch ran out.
	var stranded_crew: bool = idle_crew.size() >= 2
	return {"workers": on_it, "stranded": idle_crew, "local": local, "running_out": (on_it > 0 or stranded_crew) and local < limit, "ran_out": stranded_crew and local < limit, "next": next_node}


func _near_crew(point: Vector2, anchors: Array[Vector2]) -> bool:
	var radius := LOCAL_RADIUS_TILES * float(MapData.TILE_WIDTH)
	for anchor: Vector2 in anchors:
		if point.distance_squared_to(anchor) <= radius * radius:
			return true
	return false


func needs_camp_near(position: Vector2) -> bool:
	var radius: float = CAMP_NEAR_TILES * float(MapData.TILE_WIDTH)
	var rosters: Variant = main.get("_player_buildings")
	if not rosters is Array or (rosters as Array).is_empty():
		return true
	for entry: Variant in (rosters as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase:
			continue
		var building := entry as BuildingBase
		if building.player_owner != 0 or building.state == BuildingBase.State.DESTROYED:
			continue
		if building.has_method("is_drop_off_point") and (building.is_drop_off_point("gold") or building.is_drop_off_point("wood")) \
				and building.global_position.distance_to(position) <= radius:
			return false
	return true
