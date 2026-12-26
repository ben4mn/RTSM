class_name TrainOffers
extends RefCounted
## What each unit card may do now. One pass over the buildings answers for all
## types, so the bar and a tap always agree.
##
## An offer: type, kind (its building), state, producer (free first), wait,
## queued, progress (of the next one, -1 without), cost, missing, site.

## In the order they are checked. AGE: not yet possible. NO_TOWN: a Villager without a
## Town Center. BUILD: its building is missing. COMING: that is on its way.
## FULL: the queue takes no more. ROOM: build a House. PRICE: too dear.
enum State { AGE, NO_TOWN, BUILD, COMING, FULL, ROOM, PRICE, READY }

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const HOMES: Dictionary[int, int] = {U.VILLAGER: B.TOWN_CENTER, U.INFANTRY: B.BARRACKS, U.ARCHER: B.ARCHERY_RANGE,
	U.CAVALRY: B.STABLE, U.SIEGE: B.SIEGE_WORKSHOP}


## Offers for the five cards of the Train bar. `asked` holds the kinds whose
## building was ordered and has not appeared yet (online).
static func survey(main: Node2D, asked: Array = []) -> Dictionary[int, Dictionary]:
	var offers: Dictionary[int, Dictionary] = {}
	for type: int in HOMES:
		offers[type] = _blank(type, HOMES[type])
	var times: Dictionary[int, float] = {}
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase or entry.is_queued_for_deletion():
			continue
		for type: int in HOMES:
			if entry.building_type == HOMES[type]:
				_count(offers[type], entry, times)
	for type: int in offers:
		_judge(offers[type], asked)
	return offers


## How many of each type stand in the queues.
static func in_queues(main: Node2D) -> Dictionary[int, int]:
	var many: Dictionary[int, int] = {}
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or not entry is BuildingBase or entry.state != BuildingBase.State.ACTIVE or entry.is_queued_for_deletion():
			continue
		var queue := entry.get_production_queue() as ProductionQueue
		if queue != null:
			for type: int in queue.queue:
				many[type] = many.get(type, 0) + 1
	return many


## One building's own offer, for its bar.
static func at(building: BuildingBase, type: int) -> Dictionary:
	var offer: Dictionary = _blank(type, building.building_type)
	_count(offer, building, {})
	_judge(offer, [])
	return offer


## The age that brings the building of this unit.
static func age_needed(type: int) -> int:
	return int(BuildingData.get_building_stats(HOMES.get(type, B.TOWN_CENTER)).get("age_required", 1))


## Seconds until a unit bought here now would start.
static func wait_time(queue: ProductionQueue, times: Dictionary[int, float]) -> float:
	var wait: float = 0.0
	for index: int in queue.queue.size():
		var type: int = queue.queue[index]
		if not times.has(type):
			times[type] = float(UnitData.get_unit_stats(type, 0).get("build_time", 15.0))
		wait += maxf(0.0, queue.current_train_time - queue.current_progress) if index == 0 and queue.is_training else times[type]
	return wait / Neighbours.train_speed(queue.get_producing_building())


## The cheapest step to anything at all: {"type", "missing", "state"}, or {}.
static func nearest(offers: Dictionary[int, Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var least: int = 0
	for offer: Dictionary in offers.values():
		if offer["state"] not in [State.PRICE, State.BUILD]:
			continue
		var lack: int = 0
		for amount: int in offer["missing"].values():
			lack += amount
		if best.is_empty() or lack < least:
			best = offer
			least = lack
	return best


static func can_buy(offer: Dictionary) -> bool:
	return offer["state"] == State.READY or (offer["state"] == State.BUILD and offer["missing"].is_empty())


static func _blank(type: int, kind: int) -> Dictionary:
	return {"type": type, "kind": kind, "state": State.READY, "producer": null, "wait": INF, "queued": 0, "progress": -1.0,
		"cost": {}, "missing": {}, "site": null, "stands": false}


static func _count(offer: Dictionary, building: BuildingBase, times: Dictionary[int, float]) -> void:
	if building.state == BuildingBase.State.CONSTRUCTING:
		if offer["site"] == null or building.build_progress > offer["site"].build_progress:
			offer["site"] = building
		return
	var queue := building.get_production_queue() as ProductionQueue
	if building.state != BuildingBase.State.ACTIVE or queue == null:
		return
	offer["stands"] = true
	var type: int = offer["type"]
	offer["queued"] += queue.queue.count(type)
	if not queue.queue.is_empty() and queue.queue[0] == type:
		offer["progress"] = maxf(offer["progress"], queue.get_current_progress())
	if queue.get_queue_size() < ProductionQueue.MAX_QUEUE_SIZE:
		var wait: float = wait_time(queue, times)
		if wait < offer["wait"]:
			offer["wait"] = wait
			offer["producer"] = building


static func _judge(offer: Dictionary, asked: Array) -> void:
	var type: int = offer["type"]
	if not offer["stands"]:
		if offer["site"] != null or offer["kind"] in asked:
			offer["state"] = State.COMING
		elif offer["kind"] == B.TOWN_CENTER:
			offer["state"] = State.NO_TOWN
		elif GameManager.get_player_age(0) < age_needed(type):
			offer["state"] = State.AGE
		else:
			offer["state"] = State.BUILD
			offer["cost"] = BuildingData.get_building_cost(offer["kind"], 0)
			offer["missing"] = ResourceManager.get_missing_resources(0, offer["cost"])
		return
	offer["cost"] = UnitData.get_unit_cost(type, 0)
	if offer["producer"] == null:
		offer["state"] = State.FULL
	elif not GameManager.can_reserve_population(0, int(UnitData.UNITS[type].get("pop_cost", 1))):
		offer["state"] = State.ROOM
	else:
		offer["missing"] = ResourceManager.get_missing_resources(0, offer["cost"])
		if not offer["missing"].is_empty():
			offer["state"] = State.PRICE
