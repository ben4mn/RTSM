class_name FoundationRescue
extends RefCounted
## One explicit order for an abandoned, already paid foundation. Authority
## chooses the worker. The owner sees only the availability of the action.

# The action bound to a press includes the source the player saw. A new
# source retires the old button. The authority accepts only its current offer.
const ACTION := "foundation:send_builder"
const GATHER_ACTION := "foundation:send_gatherer"
const SECTION := "foundations"
enum Offer { IDLE, GATHERER, BUSY, BELL, BLOCKED }

static var _main_ref: WeakRef
static var _replica_offers: Dictionary = {}
static var _dispatching := false
# Exact-position egress results only for workers standing on a solid tile.
static var _egress: Array[Dictionary] = [{}, {}]


static func install(main: Node) -> void:
	_main_ref = weakref(main)
	_replica_offers.clear()
	_egress = [{}, {}]
	BuildingBase.register_context_provider("foundation", _actions, _perform)
	main.ext.register_snapshot(SECTION, _snapshot, _apply_snapshot)


static func _match() -> Node:
	return _main_ref.get_ref() if _main_ref != null else null


static func is_action(action: String) -> bool:
	return action == ACTION or action == GATHER_ACTION


static func needs_builder(site: BuildingBase) -> bool:
	if NetworkSession.is_client():
		# Absence is not evidence of an abandoned job on an inert replica.
		return site.player_owner == 0 and _replica_offers.has(str(NetworkSession.entity_id(site)))
	var main := _match()
	if main == null or site.player_owner not in [0, 1]:
		return false
	# The roster retains sheltered builders outside the tree. A canceled
	# order can leave build_target behind, while a retreat preserves the job.
	for unit: Variant in main._player_units[site.player_owner]:
		if is_instance_valid(unit) and unit is Villager and unit.player_owner == site.player_owner \
				and unit.hp > 0 and not unit.is_queued_for_deletion() and unit.build_target == site and unit.has_active_build_order():
			return false
	return true


## Use only for an implicit builder choice. Explicit player orders still win.
static func available(worker: Villager) -> bool:
	if not is_instance_valid(worker) or not worker.is_inside_tree() or worker.hp <= 0 \
			or worker.is_queued_for_deletion() or worker.is_auto_recovering() \
			or is_instance_valid(worker._garrison_target) or not worker.queued_orders.is_empty() or worker.attack_move or worker._patrol_active:
		return false
	if worker.current_state == UnitBase.State.IDLE:
		return true
	# Keep deliveries, reserved Farm plots and boar fights intact. The
	# opening flock is ordinary food work, just like berries.
	if worker.current_state != UnitBase.State.GATHERING or not worker.has_active_gather_order() \
			or worker.carried_amount >= worker.carry_capacity or not worker._is_gather_order_position_visible() \
			or not worker._is_new_gather_target_currently_visible(worker.gather_target):
		return false
	var target := worker.gather_target as ResourceNode
	return target != null and not (target is WildlifeNode and target.is_fighting())


static func _eligible_pools(main: Node, owner: int) -> Array[Array]:
	var idle: Array[Villager] = []
	var gathering: Array[Villager] = []
	for unit: Variant in main._player_units[owner]:
		if is_instance_valid(unit) and unit is Villager and unit.player_owner == owner and available(unit):
			if unit.current_state == UnitBase.State.IDLE:
				idle.append(unit)
			else:
				gathering.append(unit)
	return [idle, gathering]


static func _bell_active(main: Node, owner: int) -> bool:
	for town: Variant in main._player_buildings[owner]:
		if is_instance_valid(town) and town.bell_active:
			return true
	return false


static func _foundation(site: BuildingBase, owner: int) -> bool:
	return site.player_owner == owner and site.state == BuildingBase.State.CONSTRUCTING \
			and site.hp > 0 and not site.is_queued_for_deletion() and site.is_inside_tree()


static func _offer(site: BuildingBase, owner: int) -> Dictionary:
	var main := _match()
	if main == null or owner not in [0, 1] or not _foundation(site, owner) \
			or site not in main._player_buildings[owner] or not needs_builder(site):
		return {}
	if NetworkSession.is_client():
		return {"status": int(_replica_offers[str(NetworkSession.entity_id(site))])}
	if _bell_active(main, owner):
		return {"status": Offer.BELL}
	var pools := _eligible_pools(main, owner)
	for pool: Array in pools:
		pool.sort_custom(func(a: Villager, b: Villager) -> bool:
			return a.global_position.distance_squared_to(site.global_position) < b.global_position.distance_squared_to(site.global_position))
		for worker: Villager in pool:
			if main._can_ai_builder_reach(worker, site.global_position, site.footprint):
				return {"status": Offer.IDLE if worker.current_state == UnitBase.State.IDLE else Offer.GATHERER, "worker": worker}
	return {"status": Offer.BUSY if pools[Offer.IDLE].is_empty() and pools[Offer.GATHERER].is_empty() else Offer.BLOCKED}


static func _actions(site: BuildingBase, owner: int) -> Array:
	var offer := _offer(site, owner)
	if offer.is_empty():
		return []
	var reason := ""
	var source := ""
	match int(offer.status):
		Offer.IDLE: source = "Idle worker"
		Offer.GATHERER: source = "Gatherer"
		Offer.BUSY: reason = "No worker"
		Offer.BELL: reason = "Bell active"
		Offer.BLOCKED: reason = "No route"
		_: return []
	return [{
		"id": GATHER_ACTION if int(offer.status) == Offer.GATHERER else ACTION,
		"label": "Send builder", "icon": "res://assets/ui/icons/build.svg",
		"cost": {}, "time": 0.0, "progress": -1.0, "disabled_reason": reason, "desc": source,
		"details": "Send the nearest idle villager who can reach this site, or a gatherer if needed. Construction is already paid for.",
	}]


static func _perform(site: BuildingBase, owner: int, action: String) -> String:
	if NetworkSession.is_client() or GameManager.current_state != GameManager.GameState.PLAYING or _dispatching:
		return "Order unavailable"
	var offer := _offer(site, owner)
	var worker: Villager = offer.get("worker")
	if worker == null:
		return "No builder available"
	if action != (GATHER_ACTION if int(offer.status) == Offer.GATHERER else ACTION):
		return "Builder changed · try again"
	var main := _match()
	var before: Array[Dictionary] = main._worker_order_undo.capture(owner, [worker])
	# command_build emits building_started before entering BUILDING.
	_dispatching = true
	worker.command_build(site)
	_dispatching = false
	if not worker.has_active_build_order() or worker.build_target != site:
		return "Order unavailable"
	main._worker_order_undo.remember(owner, before, [worker])
	if not NetworkSession.server_mode:
		main._refresh_worker_undo_hud()
	return ""


static func _snapshot(owner: int) -> Dictionary:
	# Full replacement including empty after dispatch. No worker IDs, routes
	# or enemy assignments cross the wire. Do no navigation for staffed sites.
	var main := _match()
	var sites: Array[BuildingBase] = []
	for site: Variant in main._player_buildings[owner]:
		if is_instance_valid(site) and _foundation(site, owner) and NetworkSession.entity_id(site) > 0 and needs_builder(site):
			sites.append(site)
	var previous := _egress[owner]
	var displaced := {}
	_egress[owner] = displaced
	if sites.is_empty():
		return {}
	var offers := {}
	var bell := _bell_active(main, owner)
	var pools := _eligible_pools(main, owner) if not bell else []
	# Region IDs are valid only for the current terrain. Group this seat's
	# eligible workers once and discard the grouping after this snapshot.
	var map: Node2D = main.game_map
	var grid: Pathfinding = map.pathfinding
	var regions := {}
	for source: int in pools.size():
		for worker: Villager in pools[source]:
			var region := grid.region_of(map.world_to_tile(worker.global_position))
			if region == 0:
				var position := worker.global_position
				var cached: Dictionary = previous.get(position, {})
				if cached.get("revision", -1) != grid.walkability_revision:
					cached = {"revision": grid.walkability_revision}
				displaced[position] = cached
			elif not regions.has(region):
				regions[region] = source
	for site: BuildingBase in sites:
		offers[str(NetworkSession.entity_id(site))] = Offer.BELL if bell else _preview(main, site, pools, regions, displaced)
	return offers


static func _preview(main: Node, site: BuildingBase, pools: Array, regions: Dictionary, displaced: Dictionary) -> int:
	if pools[Offer.IDLE].is_empty() and pools[Offer.GATHERER].is_empty():
		return Offer.BUSY
	# The same work perimeter as GameMap.get_building_work_world_path.
	# Two walkable tiles are reachable iff they share a pathfinding region.
	var map: Node2D = main.game_map
	var grid: Pathfinding = map.pathfinding
	var anchor := site.global_position
	var origin: Vector2i = map.world_to_tile(anchor)
	var size := site.footprint
	var best := Offer.BLOCKED
	for y: int in range(-1, size.y + 1):
		for x: int in range(-1, size.x + 1):
			if x >= 0 and x < size.x and y >= 0 and y < size.y: continue
			var tile := origin + Vector2i(x, y)
			var source := int(regions.get(grid.region_of(tile), Offer.BLOCKED))
			if source < best and map.get_building_work_distance(map.tile_to_world(tile), anchor, size) <= Villager.BUILD_APPROACH_DISTANCE:
				best = source
				if best == Offer.IDLE: return best
	# A worker already in range can work without a route. Only a worker
	# standing on a newly solid tile needs the map's bounded egress search.
	var nearby := size.length() * MapData.TILE_WIDTH + Villager.BUILD_APPROACH_DISTANCE
	for source: int in pools.size():
		if source >= best: break
		for worker: Villager in pools[source]:
			if worker.global_position.distance_squared_to(anchor) <= nearby * nearby \
					and map.get_building_work_distance(worker.global_position, anchor, size) <= Villager.BUILD_APPROACH_DISTANCE:
				return source
			if displaced.has(worker.global_position):
				var cache: Dictionary = displaced[worker.global_position]
				var id := site.get_instance_id()
				if not cache.has(id):
					cache[id] = main._can_ai_builder_reach(worker, anchor, size)
				if cache[id]:
					return source
	return best


static func _apply_snapshot(data: Variant) -> void:
	_replica_offers = data.duplicate() if data is Dictionary else {}
