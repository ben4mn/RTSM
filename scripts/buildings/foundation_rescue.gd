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


static func install(main: Node) -> void:
	_main_ref = weakref(main)
	_replica_offers.clear()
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


static func _available(worker: Villager) -> bool:
	return available(worker)


## Use only for an implicit builder choice. Explicit player orders still win.
static func available(worker: Villager) -> bool:
	if not worker.is_inside_tree() or worker.hp <= 0 or worker.is_queued_for_deletion() or worker.is_auto_recovering() \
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


static func _offer(site: BuildingBase, owner: int) -> Dictionary:
	var main := _match()
	if main == null or owner not in [0, 1] or site.player_owner != owner or site.state != BuildingBase.State.CONSTRUCTING \
			or site.hp <= 0 or site.is_queued_for_deletion() or not site.is_inside_tree() or site not in main._player_buildings[owner] \
			or not needs_builder(site):
		return {}
	if NetworkSession.is_client():
		return {"status": int(_replica_offers[str(NetworkSession.entity_id(site))])}
	for town: Variant in main._player_buildings[owner]:
		if is_instance_valid(town) and town.bell_active:
			return {"status": Offer.BELL}
	var idle: Array[Villager] = []
	var gathering: Array[Villager] = []
	for unit: Variant in main._player_units[owner]:
		if is_instance_valid(unit) and unit is Villager and unit.player_owner == owner and _available(unit):
			if unit.current_state == UnitBase.State.IDLE:
				idle.append(unit)
			else:
				gathering.append(unit)
	for pool: Array[Villager] in [idle, gathering]:
		pool.sort_custom(func(a: Villager, b: Villager) -> bool:
			return a.global_position.distance_squared_to(site.global_position) < b.global_position.distance_squared_to(site.global_position))
		for worker: Villager in pool:
			if main._can_ai_builder_reach(worker, site.global_position, site.footprint):
				return {"status": Offer.IDLE if worker.current_state == UnitBase.State.IDLE else Offer.GATHERER, "worker": worker}
	return {"status": Offer.BUSY if idle.is_empty() and gathering.is_empty() else Offer.BLOCKED}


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
	# A complete replacement each tick, including empty after a dispatch.
	# No worker IDs, locations, routes or enemy assignments cross the wire.
	var offers := {}
	for site: Variant in _match()._player_buildings[owner]:
		if not is_instance_valid(site) or site.state != BuildingBase.State.CONSTRUCTING:
			continue
		var id := NetworkSession.entity_id(site)
		if id > 0:
			var offer := _offer(site, owner)
			if not offer.is_empty():
				offers[str(id)] = offer.status
	return offers


static func _apply_snapshot(data: Variant) -> void:
	_replica_offers = data.duplicate() if data is Dictionary else {}
