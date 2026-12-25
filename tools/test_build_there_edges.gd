extends "res://tools/deck_fixture.gd"
## A tap that moves a fresh building neither pays nor earns anything, and it
## swallows no other meaning of a tap.

const B := BuildingData.BuildingType
const T := UnitData.UnitType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "build_there_edges"
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 3
	GameManager.move_hints_left = 0
	GameManager.players[0]["max_population"] = 300
	await _bank_stays()
	await _half_a_town()
	await _no_farm_in_between()
	await _an_order_ends_it()
	await _other_things()
	await _builder_dies()
	await _finished_in_time()
	await _from_the_card()
	await _camp_far_away()
	await _over_a_save()


func _last() -> BuildingBase:
	return main._player_buildings[0].back()


func _count() -> int:
	return main._player_buildings[0].size()


func _tile(site: BuildingBase) -> Vector2i:
	return map.world_to_tile(site.global_position)


func _builders(site: BuildingBase) -> Array:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site)


func _bank() -> Dictionary:
	return ResourceManager.get_all_resources(0).duplicate()


## Between two steps time stands still, so nobody brings anything in between.
func step(seconds: float) -> void:
	Engine.time_scale = speed
	await super(seconds)
	Engine.time_scale = 0.0001


func _open(type_card: StringName) -> BuildingBase:
	await look_at_place(tc.global_position)
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.4)
	if type_card == &"build:camp":
		# Where a crew wants it is another matter.
		_orders._by_itself(_orders._build(B.RESOURCE_CAMP, _orders.sites.near_home(B.RESOURCE_CAMP, [] as Array[Rect2i])))
	else:
		tap(type_card)
	await wait(0.8)
	return _last()


func _finish() -> void:
	for building: BuildingBase in main._player_buildings[0]:
		if building.state == BuildingBase.State.CONSTRUCTING:
			building.complete_instantly()
	deck.undo.clear()
	map.selection_mgr.deselect_all()
	await step(0.5)


func _spot(type: int, from: Vector2i, least: int = 4) -> Vector2:
	for y: int in range(130, 280, 12):
		for x: int in range(200, 640, 12):
			var world: Vector2 = world_of(Vector2(x, y))
			var tile: Vector2i = _orders.sites.tile_around(type, world)
			if not deck.owns_point(Vector2(x, y)) and Vector2(tile - from).length() >= least and _orders.sites.is_legal(type, tile) \
					and map.selection_mgr._get_node_at(world, true) == null and map.selection_mgr._get_resource_at(world, true) == null:
				return Vector2(x, y)
	expect(false, "no open ground")
	return Vector2.ZERO


func _bank_stays() -> void:
	for id: StringName in [&"build:house", &"build:farm", &"build:barracks", &"build:camp"] as Array[StringName]:
		var type: int = BuildBar.type_of(id)
		await _open(id)
		deck.undo.pop()
		await frames(2)
		await _finish()
		var start: Dictionary = _bank()
		var site: BuildingBase = await _open(id)
		var paid: Dictionary = _bank()
		expect(site.building_type == type and paid != start, "%s: nothing was placed: %s" % [id, line()])
		# Nothing left but what it has cost.
		for kind: String in paid:
			ResourceManager._player_resources[0][kind] = 0
		for turn: int in 3:
			tap_at(_spot(type, _tile(_last())))
			await wait(0.8)
			expect(_last() != site and _last().building_type == type, "%s did not move with an empty bank: %s" % [id, line()])
			expect(_bank().values().all(func(left: int) -> bool: return left == 0), "%s: move %d leaves %s" % [id, turn + 1, _bank()])
			site = _last()
		ResourceManager._player_resources[0] = paid.duplicate()
		deck.undo.pop()
		await frames(2)
		expect(_bank() == start, "%s: Undo after the moves gives %s, it was %s" % [id, _bank(), start])
		await _finish()
		ResourceManager._player_resources[0] = {"food": 5000, "wood": 5000, "gold": 5000}


## Settlers pay half for the second Town Center.
func _half_a_town() -> void:
	GameManager.complete_research(0, "plan_settlers")
	await look_at_place(tc.global_position)
	var ground: Vector2i = _orders.sites.snap(B.TOWN_CENTER, tc_tile() + Vector2i(7, 7), 12)
	expect(ground != BuildSites.NONE, "no ground for a second town")
	var start: Dictionary = _bank()
	_orders._by_itself(_orders.place_town(ground))
	var paid: Dictionary = _bank()
	expect(_last().building_type == B.TOWN_CENTER and _last().half_price, "no town at half its price: %s" % line())
	var site: BuildingBase = _last()
	await look_at_place(site.global_position)
	await wait(0.8)
	tap_at(_spot(B.TOWN_CENTER, _tile(site)))
	await frames(2)
	expect(_last() != site and _last().half_price, "the town did not move: %s" % line())
	expect(_bank() == paid, "moving the town at half its price: %s became %s" % [paid, _bank()])
	# The same on the server.
	site = _last()
	var there: Vector2i = _orders.sites.snap(B.TOWN_CENTER, _tile(site) + Vector2i(3, 0), 6)
	var from: Vector2i = _tile(site)
	var at: Vector2 = map.tile_to_world(there)
	var answer: String = main.ext.run_command("move_site", 0, {"type": B.TOWN_CENTER, "from": [from.x, from.y], "position": [at.x, at.y], "ids": []}, _builders(site), null, at)
	expect(answer == "" and _bank() == paid, "the server: '%s', %s became %s" % [answer, paid, _bank()])
	TouchEconomy.of(main)._undo_placement(weakref(_last()), _tile(_last()), Plans.paid_cost(_last()))
	expect(_bank() == start, "the town back: %s, it was %s" % [_bank(), start])
	GameManager.players[0].research.erase("plan_settlers") if GameManager.players[0].get("research") is Dictionary or GameManager.players[0].get("research") is Array else null
	await _finish()


## The builder came from Food and there is none left: while his House moves he
## starts no Farm with its price.
func _no_farm_in_between() -> void:
	var stock: Dictionary = {}
	var site: BuildingBase = await _open(&"build:house")
	var worker: Villager = _builders(site)[0]
	TouchEconomy.of(main)._jobs[worker.get_instance_id()] = {"resource": "food"}
	ResourceManager._player_resources[0] = {"food": 0, "wood": 200, "gold": 0}
	for node: Variant in map.resource_nodes.values() + map.get_wildlife_nodes():
		if is_instance_valid(node) and node.resource_type == "food":
			stock[node] = node.remaining
			node.remaining = 0
	var before: int = _count()
	var farms: int = main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.FARM).size()
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_count() == before and main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.FARM).size() == farms, "a Farm started while the House moved: %s" % line())
	expect(ResourceManager.get_resource(0, "wood") == 200 and _last().building_type == B.HOUSE, "%s wood instead of 200" % ResourceManager.get_resource(0, "wood"))
	for node: Node in stock:
		node.remaining = stock[node]
	ResourceManager._player_resources[0] = {"food": 5000, "wood": 5000, "gold": 5000}
	await _finish()


## A tap that sent somebody is an order: the next one on the ground is no move.
func _an_order_ends_it() -> void:
	var tree: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == "wood" and map.is_tile_visible_to_player(node.tile_position) \
				and (tree == null or node.global_position.distance_to(tc.global_position) < tree.global_position.distance_to(tc.global_position)):
			tree = node
	var site: BuildingBase = await _open(&"build:house")
	await look_at_place(tree.global_position)
	tap_at(screen_of(tree.global_position))
	await wait(0.8)
	expect(_last() == site and line().contains("ood"), "the trees are no job any more: %s" % line())
	expect(not _orders.fresh.is_open(), "after a job the House can still move")
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site, "a tap after a job moved the House")
	await _finish()
	# Into the dark.
	var scout: UnitBase = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT).front() if main._player_units[0].any(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT) else spawn(T.SCOUT, 0, Vector2i(5, 5))
	site = await _open(&"build:house")
	var dark: Vector2i = BuildSites.NONE
	for index: int in MapData.MAP_WIDTH * MapData.MAP_HEIGHT:
		var tile := Vector2i(index % MapData.MAP_WIDTH, index / MapData.MAP_WIDTH)
		if not map.fog_of_war.is_explored(tile) and tile.x > 12 and tile.y > 12 and tile.x < MapData.MAP_WIDTH - 12 and tile.y < MapData.MAP_HEIGHT - 12 and Vector2(tile - map.world_to_tile(map.sacred_site.global_position)).length() > 8.0:
			dark = tile
			break
	await look_at_place(map.tile_to_world(dark))
	tap_at(screen_of(map.tile_to_world(dark)))
	await frames(2)
	expect(_last() == site and line() == "The Scout is on his way." and scout != null, "a tap in the dark: %s" % line())
	expect(not _orders.fresh.is_open(), "after the Scout went the House can still move")
	await _finish()


## Own people and buildings, an enemy, a shrine and the Sacred Site.
func _other_things() -> void:
	var man: UnitBase = spawn(T.INFANTRY, 0, Vector2i(7, 2))
	var foe: UnitBase = spawn(T.VILLAGER, 1, Vector2i(-7, 6))
	var shrine: Node2D = map.shrines[0]
	var lights: Array = [spawn_at(T.SCOUT, 0, free_tile(map.world_to_tile(shrine.global_position) + Vector2i(4, 4))), spawn_at(T.SCOUT, 0, free_tile(map.world_to_tile(map.sacred_site.global_position) + Vector2i(5, 5)))]
	await step(1.0)
	for thing: Node2D in [man, tc, foe, shrine, map.sacred_site]:
		var site: BuildingBase = await _open(&"build:house")
		var place: Vector2 = Garrison.footprint_center(tc) if thing == tc else thing.global_position
		await look_at_place(place)
		tap_at(screen_of(place))
		await frames(2)
		expect(_last() == site, "a tap on %s moved the House: %s" % [thing.name, line()])
		expect(thing != man or map.selection_mgr.selected == [man], "the tap on the soldier did not pick him")
		expect(thing != tc or map.selection_mgr.selected == [tc], "the tap on the Town Center did not open it")
		await _finish()
	remove([man, foe] + lights)


func _builder_dies() -> void:
	spawn(T.VILLAGER, 0, Vector2i(3, 7))
	await step(0.3)
	var site: BuildingBase = await _open(&"build:house")
	var bank: Dictionary = _bank()
	var worker: Villager = _builders(site)[0]
	worker.take_damage(1000.0)
	await frames(2)
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() != site and _builders(_last()).size() == 1 and _bank() == bank, "its builder is dead: %s, %d builders" % [line(), _builders(_last()).size()])
	await _finish()


func _finished_in_time() -> void:
	var site: BuildingBase = await _open(&"build:house")
	site.complete_instantly()
	var bank: Dictionary = _bank()
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site and _bank() == bank, "a finished House moved")
	await _finish()


## What was dragged there stands where he put it.
func _from_the_card() -> void:
	await look_at_place(tc.global_position)
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.4)
	var before: int = _count()
	# The shadow hangs a little above the finger.
	for least: int in [0, 6, 9, 12]:
		if _count() == before:
			await drag_card(&"build:house", _spot(B.HOUSE, tc_tile(), least) + Vector2(0, 40))
			await wait(0.8)
	expect(_count() == before + 1, "the drag placed nothing: %s" % line())
	var site: BuildingBase = _last()
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site, "a House placed by hand moved")
	await _finish()


## Trees beside a fresh Camp far from home are a job, not "build a Camp there".
func _camp_far_away() -> void:
	var gold: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == "gold" and node.remaining > 0 and FieldOrders.tiles_between(node.global_position, tc.global_position) > 20.0 \
				and _orders.sites._finder().is_own_half(0, Vector2(node.tile_position)) and not _orders.sites.has_drop_off(node.tile_position, "gold", 14):
			gold = node
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(gold.tile_position + Vector2i(5, 5)))
	await step(1.0)
	await look_at_place(gold.global_position)
	tap_at(screen_of(gold.global_position))
	await wait(0.8)
	expect(line().begins_with("Too far"), "far gold: %s" % line())
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.4)
	main.deck_orders.refresh()
	tap(&"build:camp")
	await wait(0.8)
	var camp: BuildingBase = _last()
	expect(camp.building_type == B.RESOURCE_CAMP, "no Camp there: %s" % line())
	await look_at_place(camp.global_position)
	var jobs: MapJobs = main.deck_orders.handlers[&"jobs"]
	var beside: Array = map.resource_nodes.values().filter(func(node: Variant) -> bool:
		return is_instance_valid(node) and node.remaining > 0 and _orders.fresh._gap_to(node.tile_position) <= FreshSite.SERVED_TILES and not jobs.is_near_home(node.global_position) \
			and map.is_tile_visible_to_player(node.tile_position) and map.selection_mgr._find_under(node.global_position, true, TapRules.Picked.NOTHING, null)["node"] == node)
	expect(not beside.is_empty(), "nothing to tap beside the new Camp")
	deck.close_bar(true)
	await wait(0.8)
	if not beside.is_empty():
		tap_at(screen_of(beside[0].global_position))
		await frames(2)
		expect(_last() == camp and own_villagers().any(func(worker: Villager) -> bool: return worker.gather_target == beside[0]), "%s beside the new Camp: %s" % [beside[0].resource_type, line()])
	remove([scout])
	await _finish()


func _over_a_save() -> void:
	await _open(&"build:house")
	var before: int = _count()
	var bank: Dictionary = _bank()
	await save_and_reload()
	_orders = main.deck_orders.handlers[&"build"]
	Engine.time_scale = 0.0001
	expect(_count() == before and absi(int(_bank()["wood"]) - int(bank["wood"])) < 40 and not _orders.fresh.is_open(), "after the load %d buildings, %s" % [_count(), _bank()])
