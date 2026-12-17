extends Node
## Bridges the selection-independent overview to existing paid, fog-legal orders.

signal worker_allocation_accepted(resource_type: String)

const ECONOMY_ASSESSMENT = preload("res://scripts/managers/economy_assessment.gd")
const BATTLE_RECEIPTS = preload("res://scripts/main/battle_receipts.gd")

const FIELD_PRODUCERS := {
	UnitData.UnitType.INFANTRY: BuildingData.BuildingType.BARRACKS,
	UnitData.UnitType.ARCHER: BuildingData.BuildingType.ARCHERY_RANGE,
	UnitData.UnitType.CAVALRY: BuildingData.BuildingType.STABLE,
	UnitData.UnitType.SIEGE: BuildingData.BuildingType.SIEGE_WORKSHOP,
}

var _main: Node
var _hud: CanvasLayer
var _map: Node2D
var _overview: StrategyOverview
var _field_return_camera: Vector2
var _field_return_selection: Array[Node2D] = []
var _field_build_source: Rect2
var _field_guard_until: int = 0
var _elapsed: float = 0.0
var _food_survey: Dictionary = {}
var _food_survey_msec: int = 0
const FOOD_SURVEY_SECONDS: float = 1.4
var _last_found_trader_id: int = 0
var _food_gap_started: float = -1.0
var _food_low_started: float = -1.0
const FOOD_ALERT_STARTUP_GRACE := 12.0
const FOOD_ALERT_GAP_GRACE := 6.0
const FOOD_LOW_GRACE := 3.0
const FOOD_NEARBY_RADIUS_WORLD: float = 192.0
# Limit automatic recruitment to the home settlement. Distant crews can
# still build through manual placement or an explicit +Food assignment.
const FARM_CREW_RADIUS_TILES := 2 * TouchEconomy.SITE_SEARCH_RADIUS
const FORAGE_PER_WORKER := 40
var _forage_low_since := -1.0
var _forage_threshold := 0


func setup(main: Node, hud: CanvasLayer, map: Node2D) -> void:
	_main = main
	_hud = hud
	_map = map
	_overview = hud.call("setup_strategy_overview") as StrategyOverview
	_overview.army_roster = _army_roster
	_map.selection_mgr.selection_changed.connect(_overview.refresh_army_cue.unbind(1))
	_map.get_node("UnitsContainer").child_entered_tree.connect(func(unit: Node) -> void:
		# Main and the guest append the new unit to their rosters after add_child.
		if unit is UnitBase and unit.player_owner == 0 and is_instance_valid(_overview):
			_overview.refresh_army_cue.call_deferred())
	_overview.scouts_requested.connect(_select_scouts)
	_overview.allocation_requested.connect(_allocate_worker)
	_overview.repeat_requested.connect(_set_repeat)
	_overview.rally_requested.connect(_rally_to_army)
	_overview.sacred_rally_requested.connect(_rally_to_sacred)
	_overview.field_rally_requested.connect(_rally_field_recruits)
	_overview.recruit_rally = _recruit_rally
	_overview.rally_destinations = _rally_destinations
	_overview.field_build_offer = _field_build_offer
	_overview.field_build_requested.connect(_plan_field_producer)
	set_process_input(false)
	_overview.field_roster_width = func() -> float:
		var roster := _hud.get("_selection_type_chips") as Control
		return roster.get_combined_minimum_size().x if is_instance_valid(roster) and roster.is_visible_in_tree() else 0.0
	_overview.farm_requested.connect(_plan_farm)
	_overview.home_farm_requested.connect(_send_forager_home)
	_overview.trader_requested.connect(_find_trader)
	_overview.timber_requested.connect(_buy_timber)
	_overview.barracks_requested.connect(_plan_barracks)
	_overview.build_requested.connect(_build_from_economy)
	_overview.back_to_work_requested.connect(_back_to_work)
	_overview.save_group_requested.connect(_save_group)
	_overview.recall_group_requested.connect(_recall_group)
	_overview.training_requested.connect(_train)
	_overview.cancellation_requested.connect(_cancel)
	_refresh()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 0.35:
		_elapsed = 0.0
		var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
		_refresh(true)
		if PerfProbe.on: PerfProbe.add(&"strategy.refresh", _pp)


func _playing() -> bool:
	return is_instance_valid(_main) and GameManager.current_state == GameManager.GameState.PLAYING


func _army_roster() -> Dictionary:
	# Use the same eligibility as Select fighters. The badge snapshot can be
	# 350 ms old, long enough to miss both taps of a quick change of target.
	var selected: Array = _map.selection_mgr.selected
	var fighters := 0
	var missing := false
	for entry: Variant in (_main.get("_player_units") as Array)[0]:
		if _main.call("_is_live_owned_fighter", entry):
			fighters += 1
			if entry not in selected:
				missing = true
	return {"fighters": fighters, "missing": missing}


func _commandable_scout(entry: Variant) -> bool:
	return is_instance_valid(entry) and entry is UnitBase and entry.player_owner == 0 \
		and entry.unit_type == UnitData.UnitType.SCOUT and entry.is_inside_tree() and not entry.is_queued_for_deletion() \
		and entry.hp > 0.0 and entry.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] \
		and (not NetworkSession.is_client() or (NetworkSession.state == "playing" and NetworkSession.entity_id(entry) > 0))


func _select_scouts() -> void:
	if not _playing():
		return
	# Recheck on release. A loss since the last badge update must not
	# clear the player's existing selection or overwrite a saved group.
	var scouts: Array[Node2D] = []
	for entry: Variant in (_main.get("_player_units") as Array)[0]:
		if _commandable_scout(entry):
			scouts.append(entry as Node2D)
	_overview.set_scout_count(scouts.size())
	if scouts.is_empty():
		return
	_overview.show_scout_selection(scouts.size())
	_hud.call("close_secondary_surface")
	_map.selection_mgr.select_many(scouts)


func _own_workers(owner: int = 0) -> Array[Villager]:
	var workers: Array[Villager] = []
	for entry: Variant in (_main.get("_player_units") as Array)[owner]:
		if is_instance_valid(entry) and entry is Villager and entry.player_owner == owner and entry.current_state != UnitBase.State.DEAD:
			workers.append(entry as Villager)
	return workers


func _worker_source(worker: Villager) -> String:
	if bool(worker.get_meta("network_recovering", worker.is_auto_recovering())):
		return "recovering"
	if bool(worker.get_meta("network_building", worker.has_active_build_order())):
		return "build"
	var task: String = worker.get_economy_task()
	if task in ["food", "wood", "gold"]:
		return task
	return "idle" if worker.current_state == UnitBase.State.IDLE else "moving"


func _own_traders() -> Array[Trader]:
	var result: Array[Trader] = []
	for entry: Variant in (_main.get("_player_units") as Array)[0]:
		if is_instance_valid(entry) and entry is Trader and entry.player_owner == 0 and entry.hp > 0 and entry.current_state != UnitBase.State.DEAD and entry.is_inside_tree() and not entry.is_queued_for_deletion():
			result.append(entry as Trader)
	return result


func _trader_needs_attention(trader: Trader) -> bool:
	# This is cached route state (or authority metadata), never a UI path query.
	return trader.needs_trade_attention()


func _find_trader() -> void:
	if not _playing(): return
	var traders: Array[Trader] = _own_traders()
	if traders.is_empty(): return
	traders.sort_custom(func(a: Trader, b: Trader) -> bool:
		var a_waiting: bool = _trader_needs_attention(a)
		var b_waiting: bool = _trader_needs_attention(b)
		return a_waiting if a_waiting != b_waiting else a.get_instance_id() < b.get_instance_id())
	var next: int = 0
	for index: int in traders.size():
		if traders[index].get_instance_id() == _last_found_trader_id:
			next = (index + 1) % traders.size()
			break
	var target: Trader = traders[next]
	_last_found_trader_id = target.get_instance_id()
	_hud.call("close_secondary_surface")
	_map.selection_mgr.select_single(target)
	_map.note_camera_interaction()
	_map.camera.position = target.global_position


func _can_plan_with_worker(worker: Villager) -> bool:
	# Match the states Main can automatically assign when placement is paid.
	# An explicitly fighting villager must not be presented as a free builder.
	return _worker_source(worker) not in ["recovering", "build"] and worker.current_state in [UnitBase.State.IDLE, UnitBase.State.GATHERING, UnitBase.State.MOVING]


## `periodic` (the 0.35 s timer): the visible-food survey (a walk over every
## resource node, ~5 ms in the web build) is reused for up to
## FOOD_SURVEY_SECONDS. Direct calls (setup, orders, fixtures) redo it.
func _refresh(periodic: bool = false) -> void:
	if not is_instance_valid(_main) or not is_instance_valid(_overview):
		return
	var workers: Dictionary = {"food": 0, "wood": 0, "gold": 0, "idle": 0, "recovering": 0, "build": 0, "moving": 0}
	var own_workers: Array[Villager] = _own_workers()
	var available_builders: int = 0
	for worker: Villager in own_workers:
		var source: String = _worker_source(worker)
		workers[source] = int(workers.get(source, 0)) + 1
		if _can_plan_with_worker(worker):
			available_builders += 1
	var military: int = 0
	var fighters: int = 0
	var scouts: int = 0
	var traders: Array[Trader] = _own_traders()
	var waiting_traders: int = 0
	for trader: Trader in traders:
		if _trader_needs_attention(trader): waiting_traders += 1
	var has_trade: bool = not traders.is_empty()
	for entry: Variant in (_main.get("_player_units") as Array)[0]:
		if is_instance_valid(entry) and entry is UnitBase and not entry is Villager and entry.player_owner == 0 and entry.current_state != UnitBase.State.DEAD:
			military += 1
			if entry.unit_type == UnitData.UnitType.SCOUT and _commandable_scout(entry):
				scouts += 1
			if entry.damage > 0.0 and entry.unit_type != UnitData.UnitType.SCOUT and entry.hp > 0.0 and entry.is_inside_tree() and not entry.is_queued_for_deletion():
				fighters += 1
	_overview.set_scout_count(scouts)
	var producers: Array[Dictionary] = []
	var idle_producers: int = 0
	var queued_workers: int = 0
	var refund_food: int = 0
	var active_worker_producer: bool = false
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase or entry.player_owner != 0 or entry.state == BuildingBase.State.DESTROYED:
			continue
		var building := entry as BuildingBase
		if building.building_type == BuildingData.BuildingType.TRADE_POST: has_trade = true
		var queue := building.get_production_queue() as ProductionQueue
		if queue == null or building.trainable_units.is_empty():
			continue
		var paid: Array[String] = []
		for index: int in queue.queue.size():
			var unit_type: int = queue.queue[index]
			var receipt := queue.get_paid_cost(index)
			var name_text := UnitData.get_unit_name(unit_type, 0)
			if unit_type == UnitData.UnitType.INFANTRY and receipt == EmergencyLevy.COST:
				name_text = "Levy · %dF" % int(receipt.food)
			paid.append(name_text)
			refund_food += int(receipt.get("food", 0))
			if unit_type == UnitData.UnitType.VILLAGER and building.state == BuildingBase.State.ACTIVE:
				queued_workers += 1
		if UnitData.UnitType.VILLAGER in building.trainable_units and building.state == BuildingBase.State.ACTIVE:
			active_worker_producer = true
		# queue[0] is the paid unit already training, so include it in this total.
		var status: String = "%s · %d in queue" % [building.building_name, queue.queue.size()]
		if building.state != BuildingBase.State.ACTIVE:
			status += " · under construction"
		elif queue.queue.is_empty():
			if queue.auto_queue_enabled:
				status += " · repeat waiting: " + _training_blocker(building, queue.auto_queue_unit_type)
			else:
				status += " · IDLE"
				idle_producers += 1
		else:
			status += " · Training: %s %d%%" % [UnitData.get_unit_name(queue.queue[0], 0), floori(queue.get_current_progress() * 100.0)]
		var unit_status: Dictionary = {}
		var military_producer: bool = false
		for unit_type: int in building.trainable_units:
			unit_status[unit_type] = _training_blocker(building, unit_type)
			if unit_type != UnitData.UnitType.VILLAGER and float(UnitData.get_unit_stats(unit_type, 0).get("damage", 0.0)) > 0.0:
				military_producer = true
		producers.append({"building": building, "military": military_producer, "status": status, "active": building.state == BuildingBase.State.ACTIVE, "queue": paid, "trainable": building.trainable_units.duplicate(), "repeat_type": queue.auto_queue_unit_type, "repeat_enabled": queue.auto_queue_enabled, "unit_status": unit_status, "rally_status": _rally_status(building), "sacred_available": is_instance_valid(_map.get("sacred_site"))})
	var data: Dictionary = GameManager.players.get(0, {})
	var committed: int = GameManager.get_committed_population(0)
	var cap: int = int(data.get("population_cap", 5))
	var pop: int = int(data.get("population", 0))
	var population_text: String = "Population %d/%d + %d paid slots · %d idle producers" % [pop, cap, maxi(0, committed - pop), idle_producers]
	if committed >= cap:
		var can_add_housing: bool = cap < GameManager.get_player_population_limit(0) and pop < GameManager.get_player_population_limit(0) and not own_workers.is_empty()
		if pop < cap:
			population_text += "\nPopulation blocked — refund paid slots" + (" or build a House." if can_add_housing else ".")
		elif can_add_housing:
			population_text += "\nLiving units fill available housing — build a House. Refunds alone cannot open a slot."
		else:
			population_text += "\nLiving units fill available population; a slot must open before training."
	var groups: Dictionary = {}
	var group_has_buildings: Dictionary = {}
	var group_icons: Dictionary = {}
	for index: int in [1, 2, 3]:
		groups[index] = 0
		group_has_buildings[index] = false
		var type_counts: Dictionary = {}
		for entry: Variant in (_main.get("_control_groups") as Array)[index]:
			if _valid_group_entry(entry):
				groups[index] += 1
				if entry is BuildingBase:
					group_has_buildings[index] = true
				elif entry is UnitBase:
					var unit_type: int = (entry as UnitBase).unit_type
					type_counts[unit_type] = int(type_counts.get(unit_type, 0)) + 1
		var top_type: int = -1
		for unit_type: int in type_counts:
			if top_type < 0 or int(type_counts[unit_type]) > int(type_counts[top_type]):
				top_type = unit_type
		group_icons[index] = UnitData.get_unit_icon_path(top_type, 0) if top_type >= 0 else ""
	var selection_count: int = 0
	var selected_military: int = 0
	var selected_fighters: int = 0
	for entry: Variant in _map.selection_mgr.selected:
		if _valid_group_entry(entry):
			selection_count += 1
			if entry is UnitBase and not entry is Villager:
				selected_military += 1
				if (entry as UnitBase).damage > 0.0 and (entry as UnitBase).unit_type != UnitData.UnitType.SCOUT:
					selected_fighters += 1
	var _pf: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var now_msec: int = Time.get_ticks_msec()
	if not periodic or _food_survey.is_empty() or now_msec - _food_survey_msec >= int(FOOD_SURVEY_SECONDS * 1000.0):
		_food_survey = _observed_food_stock(own_workers)
		_food_survey_msec = now_msec
	var economy_facts: Dictionary = _food_survey.duplicate(true)
	if PerfProbe.on: PerfProbe.add(&"strategy.food_stock", _pf)
	economy_facts.merge({"workers": own_workers.size(), "recovering": int(workers.recovering), "food_workers": int(workers.food), "queued_workers": queued_workers, "refund_food": refund_food, "active_worker_producer": active_worker_producer, "food": ResourceManager.get_resource(0, "food"), "free_population": maxi(0, cap - committed), "reserved_population": maxi(0, committed - pop), "population_room_after_refunds": maxi(0, cap - pop)}, true)
	var economy: Dictionary = ECONOMY_ASSESSMENT.describe(economy_facts)
	var farm_missing: Dictionary = ResourceManager.get_missing_resources(0, BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0))
	var farm_blocker: String = "Needs a free worker; builders and recovering workers keep their orders." if available_builders == 0 else ("Need %d more wood to build a Farm." % int(farm_missing.get("wood", 0)) if not farm_missing.is_empty() else "Builder starts farming when finished. One worker per Farm.")
	var barracks_missing: Dictionary = ResourceManager.get_missing_resources(0, BuildingData.get_building_cost(BuildingData.BuildingType.BARRACKS, 0))
	var barracks_blocker: String = "Needs a free worker. Builders and recovering workers keep their orders." if available_builders == 0 else ("Need %d more wood to build a Barracks." % int(barracks_missing.get("wood", 0)) if not barracks_missing.is_empty() else "Choose a location, then confirm to pay. Train Warriors when construction finishes.")
	# This history contains only locally witnessed lethal hits, or the server's
	# private recipient summary. It never asks the map for current enemy units.
	var receipts: RefCounted = _main.get("_battle_receipts")
	var battle_lesson: Dictionary = BATTLE_RECEIPTS.get_counter_lesson(receipts.call("get_field_summary", 0), GameManager.get_player_civilization(0), GameManager.get_player_civilization(1)) if receipts != null else {}
	var _pq: int = Time.get_ticks_usec() if PerfProbe.on else 0
	var snapshot: Dictionary = {"traders": traders.size(), "waiting_traders": waiting_traders, "has_trade": has_trade, "workers": workers, "military": military, "fighters": fighters, "producers": producers, "population_text": population_text, "groups": groups, "group_icons": group_icons, "group_has_buildings": group_has_buildings, "selection_count": selection_count, "selected_military": selected_military, "selected_fighters": selected_fighters, "economy": economy, "economy_facts": economy_facts, "battle_lesson": battle_lesson, "food_attention_ready": _update_food_attention(own_workers.size(), int(workers.food), int(workers.recovering)), "food_low_attention_ready": _update_food_low_attention(economy, int(workers.recovering)), "can_plan_farm": available_builders > 0 and farm_missing.is_empty(), "farm_blocker": farm_blocker, "can_plan_barracks": available_builders > 0 and barracks_missing.is_empty(), "barracks_blocker": barracks_blocker}
	snapshot["home_farm_price"] = _home_farm_price(economy_facts)
	_overview.update_snapshot(snapshot, periodic)  # periodic + closed sheet: rail badges only (E2 perf)
	if is_instance_valid(_hud) and _hud.has_method("update_battle_lesson"):
		_hud.call("update_battle_lesson", battle_lesson)
	if PerfProbe.on: PerfProbe.add(&"strategy.update_snapshot", _pq)


func _update_food_attention(workers: int, food_workers: int, recovering: int) -> bool:
	# Gameplay time excludes pause/loading. Brief travel, startup auto-allocation,
	# and sheltering workers must not flash an urgent income warning.
	if not _playing() or workers <= 0 or food_workers > 0 or recovering > 0:
		_food_gap_started = -1.0
		return false
	if _food_gap_started < 0.0 or GameManager.game_time < _food_gap_started:
		_food_gap_started = GameManager.game_time
	return GameManager.game_time >= FOOD_ALERT_STARTUP_GRACE and GameManager.game_time - _food_gap_started >= FOOD_ALERT_GAP_GRACE


func _update_food_low_attention(economy: Dictionary, recovering: int) -> bool:
	# Reuse the assessment of visible supply around current food work. A healthy
	# nearby patch, staffed Farm, loss of food work or recovery clears the grace.
	if not _playing() or recovering > 0 or str(economy.get("attention", "")) != "Food low!":
		_food_low_started = -1.0
		return false
	if _food_low_started < 0.0 or GameManager.game_time < _food_low_started:
		_food_low_started = GameManager.game_time
	return GameManager.game_time >= FOOD_ALERT_STARTUP_GRACE and GameManager.game_time - _food_low_started >= FOOD_LOW_GRACE


func _observed_food_stock(workers: Array[Villager]) -> Dictionary:
	# Check visibility before inspecting a neutral node's stock or type. Own
	# fields are known through the ownership registry; enemy fields are excluded.
	var berries: int = 0
	var farms: int = 0
	var permanent_worked: bool = false
	var known: Dictionary = {}
	var known_berry_positions: Dictionary = {}
	for entry: Variant in (_map.get("resource_nodes") as Dictionary).values():
		if not is_instance_valid(entry) or not entry is ResourceNode:
			continue
		var node := entry as ResourceNode
		if not _map.is_resource_target_visible_to_player(node, 0):
			continue
		if not _map.is_resource_target_valid(node, "food", 0):
			continue
		berries += node.remaining
		known[node.get_instance_id()] = node.remaining
		known_berry_positions[node.get_instance_id()] = node.global_position
	# Wildlife (workstream A): visible sheep the player owns, deer and carcasses
	# are finite food exactly like berries. A live boar is not counted.
	if _map.has_method("get_wildlife_nodes"):
		for animal: Node2D in _map.call("get_wildlife_nodes"):
			var wildlife := animal as WildlifeNode
			if wildlife == null or wildlife.is_fighting() or not _map.is_resource_target_visible_to_player(wildlife, 0) or not _map.is_resource_target_valid(wildlife, "food", 0):
				continue
			berries += wildlife.remaining
			known[wildlife.get_instance_id()] = wildlife.remaining
			known_berry_positions[wildlife.get_instance_id()] = wildlife.global_position
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase:
			continue
		var building := entry as BuildingBase
		if building.player_owner == 0 and building.provides_food and building.is_harvestable_by(0):
			farms += 1
			known[building.get_instance_id()] = -1
	var worked_ids: Dictionary = {}
	var worked: int = 0
	var worked_berry_positions: Array[Vector2] = []
	for worker: Villager in workers:
		if _worker_source(worker) != "food" or not is_instance_valid(worker.gather_target):
			continue
		var id: int = worker.gather_target.get_instance_id()
		if known.has(id) and not worked_ids.has(id):
			if int(known[id]) < 0:
				permanent_worked = true
			else:
				worked += int(known[id])
				worked_berry_positions.append(known_berry_positions[id])
			worked_ids[id] = true
	# This is a bounded visibility hint, not a promise that terrain admits a
	# route. Reuse only the filtered snapshot and anchor it to worked berries,
	# so hauling workers and overlapping patches cannot inflate or flicker it.
	var nearby: int = 0
	var radius_squared: float = FOOD_NEARBY_RADIUS_WORLD * FOOD_NEARBY_RADIUS_WORLD
	for id: int in known_berry_positions:
		var position: Vector2 = known_berry_positions[id]
		for anchor: Vector2 in worked_berry_positions:
			if position.distance_squared_to(anchor) <= radius_squared:
				nearby += int(known[id])
				break
	# A scout revealing a grove across the map must not hide a shortage at
	# home. Only reuse the finite sources that passed the visibility checks.
	var home_sources := {}
	var home_stock := 0
	var economy := TouchEconomy.of(_main)
	var center := economy.home_town_center(0) if economy != null and not NetworkSession.is_client() else null
	if center != null:
		var home := Rect2i(_map.world_to_tile(center.global_position), center.footprint).get_center()
		for id: int in known_berry_positions:
			if home.distance_squared_to(_map.world_to_tile(known_berry_positions[id])) <= FARM_CREW_RADIUS_TILES * FARM_CREW_RADIUS_TILES:
				home_sources[id] = true
				home_stock += int(known[id])
	return {"berry_food": berries, "permanent_farms": farms, "visible_food": berries + farms, "worked_food": worked, "nearby_food": nearby, "permanent_food_worked": permanent_worked, "home_sources": home_sources, "home_stock": home_stock}


# A local cohort gets one warning while it consumes its last two loads per
# worker. Keep the original threshold through a burst of paid Farm orders.
# No network replica knows both the source and any queued orders.
func _home_farm_price(facts: Dictionary) -> int:
	var sources: Dictionary = facts.get("home_sources", {})
	var stock := int(facts.get("home_stock", 0))
	var count := 0
	if _playing() and not NetworkSession.is_client() and stock > 0 and stock <= 240:
		for worker: Villager in _own_workers():
			if _is_home_forager(worker, sources):
				count += 1
	var threshold := maxi(_forage_threshold, mini(240, count * FORAGE_PER_WORKER))
	if count == 0 or stock > threshold or GameManager.game_time < _forage_low_since:
		_forage_low_since = -1.0
		_forage_threshold = 0
		return 0
	if _forage_low_since < 0.0:
		_forage_low_since = GameManager.game_time
	_forage_threshold = threshold
	if GameManager.game_time < FOOD_ALERT_STARTUP_GRACE or GameManager.game_time - _forage_low_since < FOOD_LOW_GRACE:
		return 0
	var cost := BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0)
	if not ResourceManager.can_afford(0, cost) or Garrison.is_base_threatened(_main, 0):
		return 0
	var economy := TouchEconomy.of(_main)
	if economy == null or _free_farmer(economy.home_town_center(0), sources) == null:
		return 0
	return int(cost.wood)


func _is_home_forager(worker: Villager, sources: Dictionary) -> bool:
	return worker.has_active_gather_order() and _worker_source(worker) == "food" \
		and is_instance_valid(worker.gather_target) and sources.has(worker.gather_target.get_instance_id())


func _send_forager_home(price: int) -> void:
	# Check the live source, crew and bank on release. A closed ring never
	# falls back to a ghost, changes selection or recruits a different job.
	if not _playing() or price <= 0 or NetworkSession.is_client() or _main.get("_placement_active") \
			or _hud.call("get_secondary_surface_name") != "none" or _map.selection_mgr.unit_command_armed:
		return
	var facts := _observed_food_stock(_own_workers())
	if _home_farm_price(facts) == price:
		var economy := TouchEconomy.of(_main)
		var worker := _free_farmer(economy.home_town_center(0), facts.home_sources)
		if worker != null and economy.place_farm_for(worker, true):
			_overview.home_farm_built()
		else:
			_hud.call("show_notification", "No safe Farm site at home", KingdomTheme.AMBER, 3.0)
	_refresh()


func _rally_status(building: BuildingBase) -> String:
	if not building.has_custom_rally_point():
		return "Rally: beside this building."
	var tile: Vector2i = _map.world_to_tile(building.rally_point)
	var destination: String = "a fixed map location"
	var site: Node2D = _map.get("sacred_site") as Node2D
	if is_instance_valid(site) and tile == _map.world_to_tile(site.global_position):
		destination = "Sacred Site"
	if building.rally_resource_instance_id > 0:
		destination = "gather %s at %s" % [building.rally_resource_type, destination]
	return "Rally: %s · fixed until changed.%s" % [destination, " Includes new Villagers." if UnitData.UnitType.VILLAGER in building.trainable_units else ""]


func _valid_group_entry(entry: Variant) -> bool:
	if not is_instance_valid(entry) or not entry is Node2D:
		return false
	if entry is UnitBase:
		return entry.player_owner == 0 and entry.current_state != UnitBase.State.DEAD
	if entry is BuildingBase:
		return entry.player_owner == 0 and entry.state != BuildingBase.State.DESTROYED
	return false


func _training_blocker(building: BuildingBase, unit_type: int) -> String:
	if building.state != BuildingBase.State.ACTIVE:
		return "under construction"
	if unit_type < 0 or unit_type not in building.trainable_units:
		return "train a unit first"
	var queue := building.get_production_queue() as ProductionQueue
	if queue != null and queue.get_queue_size() >= ProductionQueue.MAX_QUEUE_SIZE:
		return "queue full (%d/%d) — wait or undo" % [queue.get_queue_size(), ProductionQueue.MAX_QUEUE_SIZE]
	var pop_cost: int = int(UnitData.UNITS.get(unit_type, {}).get("pop_cost", 1))
	var cap: int = int(GameManager.players.get(0, {}).get("population_cap", 5))
	if GameManager.get_committed_population(0) + pop_cost > cap:
		var population: int = int(GameManager.players.get(0, {}).get("population", 0))
		if population + pop_cost <= cap:
			return "population blocked — refund paid slots"
		if cap < GameManager.get_player_population_limit(0) and population + pop_cost <= GameManager.get_player_population_limit(0) and not _own_workers().is_empty():
			return "population blocked — build a House; refunds alone cannot help"
		return "population blocked — living units must free a slot"
	var missing: Dictionary = ResourceManager.get_missing_resources(0, UnitData.get_unit_cost(unit_type, 0))
	var parts: PackedStringArray = []
	for resource: String in ["food", "wood", "gold"]:
		if int(missing.get(resource, 0)) > 0:
			parts.append("%d %s" % [int(missing[resource]), resource])
	return "need " + ", ".join(parts) if not parts.is_empty() else "ready"


func _buy_timber() -> void:
	if not _playing() or _hud.call("get_secondary_surface_name") != "economy":
		return
	var reason := ResourceManager.timber_blocker(0)
	var online := NetworkSession.is_client()
	if reason.is_empty():
		if online:
			if not NetworkSession.send_command("buy_timber"):
				reason = "Connection unavailable. Try again."
		else:
			reason = ResourceManager.try_buy_timber(0)
	if not reason.is_empty():
		_overview.show_feedback(reason, false)
		_refresh()
		return
	# Capture the target before closing Workers. Only the authority confirms
	# payment online, through the existing field notification lane.
	_overview.show_timber_receipt(online)
	_hud.call("close_secondary_surface")
	if not online:
		_hud.call("show_notification", "Bought %d wood for %d gold" % [ResourceManager.TIMBER_WOOD, ResourceManager.TIMBER_GOLD_COST], KingdomTheme.TEAL)
		_refresh()


func _plan_farm() -> void:
	# Offer manual placement if the home ring is full or under attack.
	if _playing() and ResourceManager.can_afford(0, BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0)):
		var economy: TouchEconomy = TouchEconomy.of(_main)
		var farmer: Villager = _free_farmer(economy.home_town_center(0)) if economy != null else null
		var source := _worker_source(farmer) if farmer != null else ""
		if farmer != null and economy.place_farm_for(farmer, true):
			_overview.show_farm_receipt(source, NetworkSession.is_client())
			_refresh()
			return
	_plan_building(BuildingData.BuildingType.FARM)


func _free_farmer(center: BuildingBase, forage_sources: Dictionary = {}) -> Villager:
	if not is_instance_valid(center):
		return null
	# A Farm keeps its worker even on the walk to the drop-off. The worker's
	# current gather target alone is not proof that the plot is vacant.
	var reserved := {}
	var has_farms := false
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not FarmPlots.is_farm(entry) or not entry.is_harvestable_by(0):
			continue
		has_farms = true
		var farmer: UnitBase = entry.get_assigned_worker()
		if farmer != null:
			reserved[farmer] = true

	var online := NetworkSession.is_client()
	var candidates := {}
	var crew := {"wood": 0, "gold": 0}
	for worker: Villager in _own_workers():
		if not _field_unit_available(worker) or not _can_plan_with_worker(worker) or reserved.has(worker):
			continue
		if not forage_sources.is_empty() and not _is_home_forager(worker, forage_sources):
			continue
		if worker.attack_move or not worker.queued_orders.is_empty() or (online and NetworkSession.entity_id(worker) <= 0):
			continue
		var source := _worker_source(worker)
		if source not in StrategyOverview.SOURCES:
			continue  # Leave explicit movement alone.
		if source == "food" and FarmPlots.is_farm(worker.gather_target):
			continue
		if online:
			# The pose updates more often than the job, and replicas lack
			# reservation IDs. Protect ambiguous food trips once Farms exist.
			var action := int(worker.get_work_presentation().x)
			if action == UnitActionPresentation.Action.FARM or (has_farms and source == "food" and action != UnitActionPresentation.Action.FORAGE):
				continue
		if crew.has(source):
			crew[source] += 1
		candidates[worker] = source

	var home := Rect2i(_map.world_to_tile(center.global_position), center.footprint).get_center()
	var best: Villager = null
	var best_rank := 4
	var best_distance := INF
	for worker: Villager in candidates:
		var distance := home.distance_squared_to(_map.world_to_tile(worker.global_position))
		if distance > FARM_CREW_RADIUS_TILES * FARM_CREW_RADIUS_TILES:
			continue
		var source: String = candidates[worker]
		var rank := 0 if source == "idle" else 1
		if crew.has(source):
			rank = 2 if crew[source] > 1 else 3
		# Within a job tier, minimize travel, then cargo. Equal choices
		# retain roster order, including consecutive taps in the same frame.
		if rank > best_rank or (rank == best_rank and distance > best_distance):
			continue
		if rank == best_rank and distance == best_distance and worker.carried_amount >= best.carried_amount:
			continue
		best = worker
		best_rank = rank
		best_distance = distance
	return best


func _plan_barracks() -> void:
	_plan_building(BuildingData.BuildingType.BARRACKS)


## I2: Economy's build row. Whatever is selected, building is two taps away:
## a selection without villagers (a Town Center, soldiers) steps aside so the
## nearest free worker builds; selected villagers stay the builders.
func _build_from_economy(building_type: int) -> void:
	if not _playing():
		return
	var keeps_builders: bool = false
	for entry: Variant in _map.selection_mgr.selected:
		if is_instance_valid(entry) and entry is Villager and (entry as Villager).player_owner == 0:
			keeps_builders = true
			break
	if not keeps_builders and not (_map.selection_mgr.selected as Array).is_empty():
		_map.selection_mgr.deselect_all()
	if building_type >= 0:
		_plan_building(building_type)
		return
	_hud.call("close_secondary_surface")
	_hud.call("open_build_menu")


## I2 (EconomyHints): the Economy sheet's own paths, callable from a toast.
func plan_building(building_type: int, anchor: ResourceNode = null) -> void:
	_plan_building(building_type, anchor)


func allocate_workers(source: String, destination: String, count: int) -> int:
	var before: int = 0
	for worker: Villager in _own_workers():
		if _worker_source(worker) == destination:
			before += 1
	for _index: int in count:
		_allocate_worker(source, destination)
	var after: int = 0
	for worker: Villager in _own_workers():
		if _worker_source(worker) == destination:
			after += 1
	return maxi(0, after - before) if not NetworkSession.is_client() else count


func _back_to_work() -> void:
	var economy: Node = TouchEconomy.of(_main)
	if economy != null:
		economy.call("request_back_to_work")


func _plan_building(building_type: int, anchor: ResourceNode = null) -> void:
	if not _playing():
		return
	var available: bool = false
	for worker: Villager in _own_workers():
		if _can_plan_with_worker(worker):
			available = true
			break
	if not available or not ResourceManager.can_afford(0, BuildingData.get_building_cost(building_type, 0)):
		_overview.show_feedback("A %s needs %d wood and a free worker. Builders and recovering workers keep their orders." % [BuildingData.get_building_name(building_type), int(BuildingData.get_building_cost(building_type, 0).get("wood", 0))], false)
		_refresh()
		return
	# Enter the same placement flow as the Build palette. Planning spends
	# nothing: Main's confirmation still validates terrain, workers and payment.
	_hud.call("close_secondary_surface")
	if is_instance_valid(anchor) and building_type == BuildingData.BuildingType.RESOURCE_CAMP:
		_main.call("_on_building_selected_for_placement", building_type, anchor)
		return
	var menu: Node = _main.get("_build_menu") as Node
	if is_instance_valid(menu):
		menu.emit_signal("building_selected", building_type)


func _allocate_worker(source: String, destination: String) -> void:
	if not _playing() or source not in StrategyOverview.SOURCES or destination not in StrategyOverview.RESOURCES or source == destination:
		return
	if NetworkSession.is_client():
		var sent: bool = NetworkSession.send_command("allocate", {"source": source, "destination": destination})
		_overview.show_feedback("Requested one worker: %s to %s." % [source, destination] if sent else "Connection unavailable. Try again.", sent)
		return
	var result: Dictionary = try_allocate_worker(0, source, destination)
	if result.has("worker"):
		var worker: Villager = result.worker
		worker_allocation_accepted.emit(destination)
		if bool(result.get("remembered", false)):
			_overview.show_feedback("None in sight. Sent one to %s you've seen." % destination)
		else:
			_overview.show_feedback("Moved one worker from %s to %s.%s" % [source, destination, " Cargo kept." if worker.carried_amount > 0 and worker.carried_resource_type != destination else ""])
		var diagnostics: Node = get_node_or_null("/root/PlaytestDiagnostics")
		if diagnostics:
			diagnostics.call("record_event", "economy_reallocation", {"source": source, "destination": destination, "worker": str(worker.get_path()), "cargo": worker.carried_amount})
		_refresh()
	elif destination == "food" and bool(result.get("no_work", false)) and ResourceManager.can_afford(0, BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0)):
		# Keep the requested source. If home is blocked, go straight to the
		# ghost instead of retrying with a worker from another job.
		var farmer: Villager = _first_worker_from(source)
		var economy: TouchEconomy = TouchEconomy.of(_main)
		if farmer != null and economy != null and economy.place_farm_for(farmer):
			_overview.show_feedback("No free food · Farm placed by the Town Center.")
			_refresh()
		else:
			_overview.show_feedback("No free food. Tap ground for a Farm.")
			_plan_building(BuildingData.BuildingType.FARM)
	else:
		_overview.show_feedback(str(result.error), false)


func _first_worker_from(source: String) -> Villager:
	var candidates: Array[Villager] = []
	for worker: Villager in _own_workers():
		if _worker_source(worker) == source and _can_plan_with_worker(worker):
			candidates.append(worker)
	candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
		return a.get_instance_id() < b.get_instance_id() if a.carried_amount == b.carried_amount else a.carried_amount < b.carried_amount)
	return candidates[0] if not candidates.is_empty() else null


func try_allocate_worker(owner: int, source: String, destination: String) -> Dictionary:
	# Resolve the job and eligible worker on the simulation authority. Replica
	# snapshots can be stale and must never steal a builder or recovering worker.
	if not _playing() or owner not in [0, 1] or source not in StrategyOverview.SOURCES or destination not in StrategyOverview.RESOURCES or source == destination:
		return {"error": "Invalid worker assignment"}
	var candidates: Array[Villager] = []
	for worker: Villager in _own_workers(owner):
		if _worker_source(worker) == source:
			candidates.append(worker)
	# Stable least-cargo choice minimizes interruption without stealing builders
	# or recovering workers. Destination discovery is visible and path-aware.
	candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
		return a.get_instance_id() < b.get_instance_id() if a.carried_amount == b.carried_amount else a.carried_amount < b.carried_amount)
	for worker: Villager in candidates:
		var target: Node2D = _map.get_nearest_reachable_resource_node(destination, worker.global_position, owner, {}, worker)
		if target != null and worker.command_gather(target):
			if _main.has_method("_supersede_worker_orders"):
				_main.call("_supersede_worker_orders", owner, [worker])
			return {"worker": worker}
	# Beta 31: nothing in sight, but the player has explored more of it. Send
	# the worker to the nearest remembered one (fog-safe, position only).
	if not candidates.is_empty() and candidates[0].call("_try_remembered_resource", _map, destination):
		if _main.has_method("_supersede_worker_orders"):
			_main.call("_supersede_worker_orders", owner, [candidates[0]])
		return {"worker": candidates[0], "remembered": true}
	# Short enough for the workers panel's one feedback line (beta 30: the old
	# sentence was cut off mid-word on phones).
	if candidates.is_empty():
		return {"error": "No %s worker is free." % source}
	return {"error": "No free food. Build a Farm." if destination == "food" else "No %s seen yet. Scout for more." % destination, "no_work": true}


func _owned_producer(building: Node2D) -> ProductionQueue:
	if not _playing() or not is_instance_valid(building) or not building is BuildingBase or building.player_owner != 0 or building.state != BuildingBase.State.ACTIVE:
		return null
	return building.get_production_queue() as ProductionQueue


func _train(building: Node2D, unit_type: int) -> void:
	if _owned_producer(building) == null:
		return
	_hud.emit_signal("train_unit_requested", building, unit_type)
	if NetworkSession.is_client():
		var requested: bool = str(_main.get("_last_train_request_result")) == "requested"
		var message: String = str(_main.get("_last_train_feedback"))
		if _hud.call("get_secondary_surface_name") == "recruit":
			# A sent request is not a paid unit. The badge waits for the server.
			_hud.call("show_notification", message, KingdomTheme.TEAL if requested else KingdomTheme.AMBER)
		else:
			_overview.show_feedback(message, requested)
		return
	var queued: bool = str(_main.get("_last_train_request_result")) == "queued"
	_overview.show_feedback("Paid training: " + UnitData.get_unit_name(unit_type, 0) if queued else str(_main.get("_last_train_feedback")), queued)
	_refresh()


func _cancel(building: Node2D, index: int) -> void:
	var queue: ProductionQueue = _owned_producer(building)
	if queue == null:
		return
	# Resolve Undo against the current queue, not a stale rendered snapshot.
	var current_index: int = ProductionQueue.CANCEL_ALL_INDEX if index == ProductionQueue.CANCEL_ALL_INDEX else queue.queue.size() - 1
	if current_index == ProductionQueue.CANCEL_ALL_INDEX and index != ProductionQueue.CANCEL_ALL_INDEX:
		return
	var before_count := queue.get_queue_size()
	var before_bank := ResourceManager.get_all_resources(0)
	_hud.emit_signal("cancel_queue_requested", building, current_index)
	# Use actual credits, including orders paid at older prices. A client
	# request alone is not evidence that any resources have returned.
	var returned := PackedStringArray()
	if not NetworkSession.is_client() and queue.get_queue_size() < before_count:
		for resource: String in ResourceManager.RESOURCE_NAMES:
			var amount := ResourceManager.get_resource(0, resource) - int(before_bank[resource])
			if amount > 0:
				returned.append("%d %s" % [amount, resource])
	_overview.show_queue_refund(returned)
	_refresh()


func _set_repeat(_building: Node2D, _enabled: bool) -> void:
	_overview.show_feedback("Hold a unit card to add to its finite queue.", false)


func _save_group(index: int) -> void:
	if _playing() and index in [1, 2, 3]:
		_main.call("_save_control_group", index)
		_refresh()


func _recall_group(index: int) -> void:
	if _playing() and index in [1, 2, 3]:
		_main.call("_recall_control_group", index)
		_hud.call("close_secondary_surface")
		_refresh()


## Always read live ownership here. A new foundation or a finished producer
## can arrive between a press and its release, before the next tray refresh.
func _field_build_offer(unit_type: int) -> Dictionary:
	if not _playing() or not FIELD_PRODUCERS.has(unit_type):
		return {}
	var kind: int = FIELD_PRODUCERS[unit_type]
	var home: BuildingBase
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase or entry.player_owner != 0:
			continue
		if not entry.is_inside_tree() or entry.is_queued_for_deletion() or entry.state == BuildingBase.State.DESTROYED:
			continue
		if entry.building_type == kind:
			return {}
		if home == null and entry.building_type == BuildingData.BuildingType.TOWN_CENTER and entry.state == BuildingBase.State.ACTIVE and entry.hp > 0:
			home = entry
	var cost := BuildingData.get_building_cost(kind, 0)
	var price: PackedStringArray = []
	for resource: String in cost:
		if cost[resource] > 0:
			price.append("%d %s" % [cost[resource], resource])
	var age := int(BuildingData.get_building_stats(kind).age_required)
	var missing := ResourceManager.get_missing_resources(0, cost)
	var blocker := ""
	var suggest_timber := false
	if home == null:
		blocker = "No Town Center · use Build"
	elif GameManager.get_player_age(0) < age:
		blocker = "Advance to the " + GameManager.get_age_name(age)
	elif not missing.is_empty():
		suggest_timber = missing.size() == 1 and missing.has("wood") and ResourceManager.timber_blocker(0).is_empty()
		if suggest_timber:
			blocker = "%d more wood · Buy in Workers" % int(missing.wood)
		else:
			blocker = "Gather " + str(_main.call("_format_missing_resources", missing))
	elif not _own_workers().any(func(worker: Villager) -> bool: return _field_unit_available(worker) and _can_plan_with_worker(worker)):
		blocker = "Free or train a Villager"
	return {"kind": kind, "home": home, "price": " · ".join(price), "blocker": blocker, "suggest_timber": suggest_timber}


func _plan_field_producer(unit_type: int, source: Rect2) -> void:
	if not _playing() or _main.get("_placement_active") or _hud.call("get_secondary_surface_name") != "recruit":
		return
	var offer := _field_build_offer(unit_type)
	if offer.is_empty() or not offer.blocker.is_empty():
		_refresh(true)
		return
	# Check the home anchor before moving the camera. Main's ordinary fallback
	# can search other settlements when the chosen Town Center is boxed in.
	var economy := TouchEconomy.of(_main)
	var site: Variant = economy.find_site(offer.kind, 0, [offer.home]) if economy != null else null
	if site == null:
		_hud.call("show_notification", "No room at home · scout or use Build", KingdomTheme.AMBER)
		return
	_field_return_camera = _map.camera.position
	_hud.call("close_secondary_surface")
	# Main treats every selected Villager as an explicit construction order.
	# Leave only the army selected so paid placement uses its free-worker path.
	var selected: Array[Node2D] = _map.selection_mgr.selected.duplicate()
	var troops := selected.filter(func(unit: Variant) -> bool: return _field_unit_available(unit) and not unit is Villager)
	if troops.size() != selected.size():
		_field_return_selection = selected
		_map.selection_mgr.select_many(troops)
	_main.call("_on_minimap_clicked", _map.tile_to_world(site))
	_map.camera.force_update_scroll()
	_main.call("_on_building_selected_for_placement", offer.kind, offer.home)
	var placement := _main.get("_building_placement") as BuildingPlacement
	placement.placement_cancelled.connect(_finish_field_placement)
	placement.placement_confirmed.connect(_finish_field_placement)
	_field_build_source = source.grow(6.0)
	_field_guard_until = Time.get_ticks_msec() + BuildingPlacement.CONFIRM_DEBOUNCE_MSEC
	set_process_input(true)


func _input(event: InputEvent) -> void:
	# A second tap where the offer just was may now hit the ghost, its Build
	# button or open ground. Swallow repeats there until the thumb has paused.
	if Time.get_ticks_msec() >= _field_guard_until:
		set_process_input(false)
		return
	if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return
	if event.pressed and _field_build_source.has_point(event.position):
		_field_guard_until = Time.get_ticks_msec() + BuildingPlacement.CONFIRM_DEBOUNCE_MSEC
		get_viewport().set_input_as_handled()


func _finish_field_placement(kind: int = -1, _position: Vector2 = Vector2.ZERO) -> void:
	set_process_input(false)
	var placement := _main.get("_building_placement") as BuildingPlacement
	placement.placement_cancelled.disconnect(_finish_field_placement)
	placement.placement_confirmed.disconnect(_finish_field_placement)
	if kind < 0 and _playing():
		_map.note_camera_interaction()
		_map.camera.position = _field_return_camera
		_map._clamp_camera()
		_map.camera.reset_smoothing()
	if not _field_return_selection.is_empty():
		# A sheltered unit can be detached locally or still in-tree online.
		# select_many rejects dead units but accepts both kinds of shelter.
		var roster: Array = _main.get("_player_units")[0]
		var survivors: Array[Node2D] = []
		for entry: Variant in _field_return_selection:
			if _field_unit_available(entry) and entry in roster:
				survivors.append(entry)
		_field_return_selection.clear()
		_map.selection_mgr.select_many(survivors)


func _field_unit_available(entry: Variant) -> bool:
	return is_instance_valid(entry) and entry is UnitBase and entry.player_owner == 0 \
		and entry.is_inside_tree() and not entry.is_queued_for_deletion() and entry.hp > 0 \
		and entry.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]


# Both the marker and the order use this live roster. The periodic economy
# snapshot can predate a new producer, a loss or an incoming replica.
func _rally_buildings() -> Dictionary:
	var producers: Array[BuildingBase] = []
	var home: BuildingBase
	for entry: Variant in (_main.get("_player_buildings") as Array)[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase or entry.player_owner != 0:
			continue
		var building := entry as BuildingBase
		if building.state != BuildingBase.State.ACTIVE or building.hp <= 0 or not building.is_inside_tree() or building.is_queued_for_deletion():
			continue
		if building.building_type == BuildingData.BuildingType.TOWN_CENTER:
			if home == null:
				home = building
			continue
		if building.trainable_units.is_empty() or building.get_production_queue() == null:
			continue
		# A building with even one civilian or Scout option is never eligible.
		if building.trainable_units.all(func(role: int) -> bool: return role in StrategyOverview.FIELD_ROLES):
			producers.append(building)
	return {"producers": producers, "home": home}


func _recruit_rally(producer_id: int) -> Dictionary:
	# Zero asks for the whole field tray. The full card names one producer
	# and shows how many share its orders when the army has split rallies.
	var roster := _rally_buildings()
	var producers: Array[BuildingBase] = roster.producers
	var current: BuildingBase
	for building: BuildingBase in producers:
		if producer_id == 0 or producer_id == building.get_instance_id():
			current = building
			break
	if current == null:
		return {}
	var matches := 0
	for building: BuildingBase in producers:
		# Different default exits are the same policy. Two custom tiles
		# (even within Home) and different waypoint routes are distinct.
		if building.rally_orders != current.rally_orders or building.has_custom_rally_point() != current.has_custom_rally_point():
			continue
		if current.has_custom_rally_point() and building.rally_point != current.rally_point:
			continue
		matches += 1
	if producer_id == 0 and matches != producers.size():
		return {"short": "Mixed", "detail": "View each building’s rally point."}
	var result := _rally_description(current, roster.home)
	if matches != producers.size():
		result["share"] = "%d of %d buildings" % [matches, producers.size()]
	return result


func _rally_destinations() -> Array[Dictionary]:
	var roster := _rally_buildings()
	var counts := {}
	for building: BuildingBase in roster.producers:
		counts[building.building_type] = int(counts.get(building.building_type, 0)) + 1
	var rows: Array[Dictionary] = []
	for building: BuildingBase in roster.producers:
		var row := _rally_description(building, roster.home)
		var source := building.building_name
		if counts[building.building_type] > 1:
			var tile: Vector2i = _map.world_to_tile(building.global_position)
			source += " %d,%d" % [tile.x, tile.y]
		row["source"] = source
		rows.append(row)
	return rows


func _rally_description(current: BuildingBase, home: BuildingBase) -> Dictionary:
	var title := "Local"
	var detail := "Beside building"
	if current.has_custom_rally_point():
		var endpoint := current.rally_point
		var route := not current.rally_orders.is_empty()
		if route:
			endpoint = current.rally_orders.back().get("position", endpoint)
		var tile: Vector2i = _map.world_to_tile(endpoint)
		var site: Node2D = _map.get("sacred_site")
		title = "Fixed"
		if is_instance_valid(site) and site.is_inside_tree() and not site.is_queued_for_deletion() and tile == _map.world_to_tile(site.global_position):
			title = "Sacred"
		elif home != null:
			# Home is a place, never the last button pressed. Use the Home
			# search ring without testing visibility, pathing or resources.
			var footprint := Rect2i(_map.world_to_tile(home.global_position), home.footprint)
			if footprint.grow(2).has_point(tile) and not footprint.has_point(tile):
				title = "Home"
		detail = title if title != "Fixed" else "Fixed %d,%d" % [tile.x, tile.y]
		if route:
			detail = "Route to " + (title if title != "Fixed" else "%d,%d" % [tile.x, tile.y])
			title = "Route"
	return {"short": title, "detail": detail}


func _rally_field_recruits(destination: String) -> void:
	if not _playing() or _hud.call("get_secondary_surface_name") != "recruit":
		return
	var roster := _rally_buildings()
	var producers: Array[BuildingBase] = roster.producers
	var home: BuildingBase = roster.home
	if producers.is_empty():
		_overview.show_field_rally_result("Build a\nBarracks")
		return
	var target: Vector2i
	match destination:
		"Home":
			if home == null:
				_overview.show_field_rally_result("No Town\nCenter")
				return
			target = _nearby_rally_ground(Rect2i(_map.world_to_tile(home.global_position), home.footprint))
			if target == Vector2i(-1, -1):
				_overview.show_field_rally_result("Home\nblocked")
				return
		"Army spot":
			var center := Vector2.ZERO
			var count := 0
			for unit: Variant in _map.selection_mgr.selected:
				if _main.call("_is_live_owned_fighter", unit):
					center += unit.global_position
					count += 1
			if count == 0:
				_overview.show_field_rally_result("Select\nfighters")
				return
			target = _map.world_to_tile(center / float(count))
			if _map.is_tile_visible_to_player(target, 0) and not _clear_rally_ground(target):
				target = _nearby_rally_ground(Rect2i(target, Vector2i.ONE))
		"Sacred":
			var site: Variant = _map.get("sacred_site")
			if not is_instance_valid(site) or site.is_queued_for_deletion() or not site.is_inside_tree():
				_overview.show_field_rally_result("No Sacred\nSite")
				return
			target = _map.world_to_tile(site.global_position)
		_:
			return
	# Online requests use the same visible-ground rule as the local setter.
	# Never inspect walkability in fog, even for the public Sacred marker.
	var in_bounds := Rect2i(0, 0, MapData.MAP_WIDTH, MapData.MAP_HEIGHT).has_point(target)
	if not in_bounds or (_map.is_tile_visible_to_player(target, 0) and not _clear_rally_ground(target)):
		_overview.show_field_rally_result(destination + "\nblocked")
		return
	var online := NetworkSession.is_client()
	var accepted := 0
	for building: BuildingBase in producers:
		if online and NetworkSession.entity_id(building) <= 0:
			continue
		if _main.call("_set_production_rally", building, target, false):
			accepted += 1
	if accepted == 0:
		_overview.show_field_rally_result("Not sent\nTry again" if online else "Rally\nfailed")
		return
	VFX.rally_indicator(get_tree(), _map.tile_to_world(target))
	var result := "sent" if online else "set"
	if accepted < producers.size():
		_overview.show_field_rally_result("%d/%d\n%s" % [accepted, producers.size(), result])
	else:
		_overview.show_field_rally_result("%s\n%d %s" % [destination, accepted, result], true)


func _clear_rally_ground(tile: Vector2i) -> bool:
	# Call only on visible tiles. Even a walkable forest can turn a network
	# rally into a resource order, which this ground-only action must avoid.
	return _map.is_tile_walkable(tile) and _map.get_resource_node_at(tile) == null


func _nearby_rally_ground(footprint: Rect2i) -> Vector2i:
	# Search visible ground only. A path query could expose hidden blockers.
	var nearby := footprint.grow(2)
	var best := Vector2i(-1, -1)
	var best_distance := INF
	for y: int in range(nearby.position.y, nearby.end.y):
		for x: int in range(nearby.position.x, nearby.end.x):
			var tile := Vector2i(x, y)
			if footprint.has_point(tile) or not _map.is_tile_visible_to_player(tile, 0) or not _clear_rally_ground(tile):
				continue
			var distance := tile.distance_squared_to(footprint.get_center())
			if distance < best_distance:
				best = tile
				best_distance = distance
	return best


func _rally_to_army(building: Node2D) -> void:
	if _owned_producer(building) == null:
		return
	if building.building_type == BuildingData.BuildingType.TRADE_POST: return
	var center := Vector2.ZERO
	var count: int = 0
	for entry: Variant in _map.selection_mgr.selected:
		if _valid_group_entry(entry) and entry is UnitBase and not entry is Villager:
			center += entry.global_position
			count += 1
	if count <= 0:
		return
	var target: Vector2i = _map.world_to_tile(center / float(count))
	var accepted: bool = bool(_main.call("_set_production_rally", building, target))
	if NetworkSession.is_client():
		_overview.show_feedback("Army spot request sent." if accepted else "Rally request failed.", accepted)
	else:
		_overview.show_feedback("Rally set at this army’s current position." if accepted else "Army center is blocked. Move the group onto clear ground and try again.", accepted)
	_refresh()


func _rally_to_sacred(building: Node2D) -> void:
	if _owned_producer(building) == null:
		return
	if building.building_type == BuildingData.BuildingType.TRADE_POST: return
	var site: Node2D = _map.get("sacred_site") as Node2D
	if not is_instance_valid(site):
		return
	# Sacred's public location is known even through fog. The canonical setter
	# handles bounds and visible blockers without inspecting hidden terrain.
	var accepted: bool = bool(_main.call("_set_production_rally", building, _map.world_to_tile(site.global_position)))
	if NetworkSession.is_client():
		_overview.show_feedback("Sacred request sent." if accepted else "Rally request failed.", accepted)
	else:
		_overview.show_feedback("Rally set at Sacred for future recruits." if accepted else "Sacred rally is blocked. Choose another rally point on the map.", accepted)
	_refresh()
