extends "res://tools/deck_fixture.gd"
## What the row placed by itself moves with the next tap on the map.

const B := BuildingData.BuildingType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "build_there"
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 3
	GameManager.move_hints_left = 2
	await _house_moves()
	await _undo_takes_all()
	await _other_orders_end_it()
	await _next_house_moves()
	await _by_the_small_map()
	await _a_job_ends_it()
	await _camp_to_a_source()
	await _tower()
	await _town()


func _count() -> int:
	return main._player_buildings[0].size()


func _last() -> BuildingBase:
	return main._player_buildings[0].back()


func _tile(site: BuildingBase) -> Vector2i:
	return map.world_to_tile(site.global_position)


func _builders(site: BuildingBase) -> Array:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site)


func _open() -> void:
	await look_at_place(tc.global_position)
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.4)


func _finish() -> void:
	for building: BuildingBase in main._player_buildings[0]:
		if building.state == BuildingBase.State.CONSTRUCTING:
			building.complete_instantly()
	deck.undo.clear()
	await step(0.5)


## Free ground some way from `from`, on the screen, where this type fits.
func _spot(type: int, from: Vector2i, least: int = 4) -> Vector2:
	# The gold square takes taps beside it (test_neighbours). Here every place is plain ground.
	_orders.fresh.offer = {}
	for y: int in range(130, 280, 12):
		for x: int in range(200, 640, 12):
			var world: Vector2 = world_of(Vector2(x, y))
			var tile: Vector2i = _orders.sites.tile_around(type, world)
			if not deck.owns_point(Vector2(x, y)) and Vector2(tile - from).length() >= least and _orders.sites.is_legal(type, tile) \
					and map.selection_mgr._get_node_at(world, true) == null and map.selection_mgr._get_resource_at(world, true) == null:
				return Vector2(x, y)
	expect(false, "no open ground for %s beside %s, the view is at %s" % [DeckWords.building(type), from, map.world_to_tile(map.camera.position)])
	return Vector2.ZERO


func _house_moves() -> void:
	await _open()
	var before: int = _count()
	tap(&"build:house")
	await frames(2)
	expect(line() == "House placed. Tap the map to move it.", "the line says: %s" % line())
	expect(map.get_children().any(func(node: Node) -> bool: return node is FreshSite.SiteMark), "no mark over the new site")
	var first: BuildingBase = _last()
	var old: Vector2i = _tile(first)
	var crew: Array = _builders(first)
	var wood: int = ResourceManager.get_resource(0, "wood")
	await look_at_place(tc.global_position)
	await wait(0.8)
	tap_at(screen_of(_orders.sites.center_of(B.HOUSE, old)))
	await frames(2)
	expect(map.selection_mgr.selected.is_empty() and _last() == first, "a tap on the fresh site itself does something")
	await wait(0.8)
	var spot: Vector2 = _spot(B.HOUSE, old)
	var wished: Vector2i = _orders.sites.tile_around(B.HOUSE, world_of(spot))
	tap_at(spot)
	await frames(2)
	expect(_count() == before + 1 and _last() != first, "%d sites instead of one" % (_count() - before))
	expect(_last().building_type == B.HOUSE and _tile(_last()) == wished, "the House stands at %s, not at %s: %s" % [_tile(_last()), wished, line()])
	expect(_builders(_last()) == crew and crew.size() == 1, "others build the new one")
	expect(ResourceManager.get_resource(0, "wood") >= wood, "the move cost %d wood" % (wood - ResourceManager.get_resource(0, "wood")))
	expect(map.pathfinding.is_walkable(old), "the old ground is still blocked")
	expect(line() == "House moves there.", "the move says: %s" % line())
	expect(GameManager.move_hints_left == 0, "whoever has done it is still told how")
	expect(deck.undo.size() == 1, "%d can be undone" % deck.undo.size())


func _undo_takes_all() -> void:
	var before: int = _count()
	var worker: Villager = _builders(_last())[0]
	await wait(0.45)
	tap(&"undo:last")
	await frames(2)
	expect(_count() == before - 1 and worker.build_target == null and worker.has_active_gather_order(), "one Undo must take back the whole House")
	expect(line() == "Undone: House", "Undo says: %s" % line())
	await wait(0.8)
	tap_at(_spot(B.HOUSE, Vector2i.ZERO))
	await frames(2)
	expect(_count() == before - 1, "a tap after Undo builds again")


func _other_orders_end_it() -> void:
	await _open()
	tap(&"build:barracks")
	await frames(2)
	expect(line() == "Barracks is on its way", "later the short line: %s" % line())
	var site: BuildingBase = _last()
	deck.open_bar(&"train")
	await wait(0.4)
	tap(&"train:villager")
	await wait(0.8)
	tap_at(_spot(B.BARRACKS, _tile(site)))
	await frames(2)
	expect(_last() == site, "after another order the Barracks must stay")
	await _finish()
	await _open()
	tap(&"build:house")
	await wait(0.8)
	site = _last()
	deck.close_bar(true)
	await wait(0.8)
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site and not _orders.fresh.is_open(), "with the row closed a tap still moves the House")
	await _open()
	await wait(0.4)
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site, "with the row open again it moves once more")
	await _finish()
	await _open()
	tap(&"build:farm")
	await wait(0.8)
	site = _last()
	site.build_progress = TouchEconomy.MOVES_UNTIL
	tap_at(_spot(B.FARM, _tile(site)))
	await frames(2)
	expect(_last() == site, "a Farm this far built moves")
	await _finish()
	# Placed without the row: nothing to move, and the line does not offer it.
	deck.close_bar(true)
	GameManager.move_hints_left = 2
	_orders.build_near_home(B.FARM)
	expect(not _orders.fresh.is_open() and "Tap the map" not in line(), "without the row it says: %s" % line())
	GameManager.move_hints_left = 0
	await _finish()
	# With soldiers in hand a tap is their order.
	await _open()
	tap(&"build:house")
	await wait(0.8)
	site = _last()
	var man: UnitBase = spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(6, 6))
	map.selection_mgr.select_single(man)
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site, "soldiers in hand: the House moved")
	map.selection_mgr.deselect_all()
	remove([man])
	await _finish()


## A look at the small map, and the Barracks stand at the front.
func _by_the_small_map() -> void:
	var front: Vector2i = free_tile(tc_tile() + Vector2i(24, -24))
	var man: UnitBase = spawn_at(UnitData.UnitType.INFANTRY, 0, front)
	await step(1.0)
	await _open()
	tap(&"build:barracks")
	await wait(0.4)
	var first: BuildingBase = _last()
	deck.routed.emit(FieldMinimap.LOOK, {"kind": &"down", "position": Vector2.ZERO})
	expect(_orders.fresh.is_it(first), "a look at the small map ends the move")
	await look_at_place(map.tile_to_world(front))
	await wait(0.8)
	tap_at(_spot(B.BARRACKS, _tile(first)))
	await frames(2)
	expect(_last() != first and _last().building_type == B.BARRACKS and Vector2(_tile(_last()) - front).length() < 14.0, "the Barracks are not at the front: %s" % line())
	remove([man])
	await _finish()


## Whoever sends people to a job after it is done with the building.
func _a_job_ends_it() -> void:
	await _open()
	tap(&"build:house")
	await wait(0.8)
	var site: BuildingBase = _last()
	var jobs: MapJobs = main.deck_orders.handlers[&"jobs"]
	var tree: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == "wood" and node.remaining > 0 and (tree == null or node.global_position.distance_to(tc.global_position) < tree.global_position.distance_to(tc.global_position)):
			tree = node
	expect(jobs._work_at(tree), "nobody goes to the tree: %s" % line())
	tap_at(_spot(B.HOUSE, _tile(site)))
	await frames(2)
	expect(_last() == site, "after a job the House still moves")
	await _finish()


## The second House waits for the same builder: it moves too, and he still comes.
func _next_house_moves() -> void:
	await _open()
	tap(&"build:house")
	await frames(2)
	var worker: Villager = _builders(_last())[0]
	tap(&"build:house")
	await wait(0.8)
	var second: BuildingBase = _last()
	expect(_orders._is_waiting(second), "the second House does not wait")
	tap_at(_spot(B.HOUSE, _tile(second)))
	await frames(2)
	expect(_last() != second and _orders._is_waiting(_last()), "the waiting House did not move: %s" % line())
	worker.build_target.complete_instantly()
	await step(2.0)
	expect(worker.build_target == _last(), "nobody builds the House that moved")
	await _finish()


## The Tower stands by itself at the gold, away from home, but beside workers who
## were raided first. While the row is open the next tap moves it.
func _tower() -> void:
	await _finish()
	give(3000)
	_orders.sites._raided = {}
	var kinds: Dictionary = {}
	var workers: Array[Villager] = own_villagers()
	for worker: Villager in workers:
		worker.command_stop()
	for kind: String in ["gold", "wood"]:
		kinds[kind] = map.get_nearest_reachable_resource_node(kind, tc.global_position, 0, {}, workers[0])
		for worker: Villager in [workers.pop_back(), workers.pop_back()]:
			worker.command_gather(kinds[kind])
	await _open()
	tap(&"build:watch_tower")
	await frames(2)
	var tower: BuildingBase = _last()
	expect(tower.building_type == B.WATCH_TOWER and line() == "Tower at the gold mine. Tap the map to move it.", "one tap on Tower: %s" % line())
	if tower.building_type != B.WATCH_TOWER:
		return
	var from_gold: Vector2 = Vector2(_tile(tower) - kinds["gold"].tile_position)
	expect(from_gold.length() <= 8.0 and from_gold.dot(Vector2(kinds["gold"].tile_position - tc_tile())) > 0.0, "the Tower stands %s from the gold" % from_gold)
	await wait(0.8)
	_orders.fresh._placed -= 60000
	tap_at(_spot(B.WATCH_TOWER, _tile(tower)))
	await frames(2)
	expect(_last() != tower and _last().building_type == B.WATCH_TOWER, "a tap does not move the Tower: %s" % line())
	deck.undo.clear()
	# The row closed to see the map: one tap on open ground still moves it.
	tower = _last()
	await wait(0.6)
	deck.close_bar()
	await wait(0.6)
	tap_at(_spot(B.WATCH_TOWER, _tile(tower)))
	await frames(2)
	expect(_last() != tower and _last().building_type == B.WATCH_TOWER, "with the row closed a tap does not move the Tower: %s" % line())
	tower = _last()
	await wait(0.6)
	# Far from it the finger means something else: a raid, his army.
	for tiles: int in [10, 16]:
		var there: Vector2 = tower.global_position + (tc.global_position - tower.global_position).normalized() * tiles * 45.0
		var far: float = FieldOrders.tiles_between(_orders.sites.center_of(B.WATCH_TOWER, _tile(tower)), there)
		expect((far > FreshSite.TOWER_TILES) == (tiles == 16), "fixture: it is %.1f tiles away" % far)
	expect(not _orders.fresh.move_tower(tower.global_position + (tc.global_position - tower.global_position).normalized() * 720.0) and _last() == tower, "a tap 16 tiles away takes the Tower there")
	_orders.fresh._tower["until"] = Time.get_ticks_msec()
	tap_at(_spot(B.WATCH_TOWER, _tile(tower)))
	await frames(2)
	expect(_last() == tower, "20 seconds later a tap still moves the Tower")
	# Whoever picks somebody has turned to him.
	await _open()
	_orders.fresh.begin(B.WATCH_TOWER, _tile(tower), tower, _builders(tower))
	deck.close_bar()
	expect(not _orders.fresh._tower.is_empty(), "the closed row forgets the Tower")
	_orders.on_selection([own_villagers()[0]] as Array[Node2D])
	expect(not _orders.fresh.move_tower(world_of(_spot(B.WATCH_TOWER, _tile(tower)))), "after somebody was picked a tap moves the Tower")
	map.selection_mgr.deselect_all()
	# Built too far.
	await _open()
	_orders.fresh.begin(B.WATCH_TOWER, _tile(tower), tower, _builders(tower))
	deck.close_bar()
	tower.build_progress = TouchEconomy.MOVES_UNTIL
	tap_at(_spot(B.WATCH_TOWER, _tile(tower)))
	await frames(2)
	expect(_last() == tower, "a Tower built to 60 % moves")
	# Only the Tower: a Farm stays where it is once the row is closed.
	await _open()
	tap(&"build:farm")
	await wait(0.8)
	var farm: BuildingBase = _last()
	expect(farm.building_type == B.FARM, "no Farm: %s" % line())
	deck.close_bar()
	await look_at_place(tc.global_position)
	await wait(0.6)
	tap_at(open_ground())
	await frames(2)
	expect(_last() == farm, "with the row closed a tap moves the Farm")
	await _finish()
	main._player_buildings[0].erase(farm)
	farm.free()
	for old: BuildingBase in main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.WATCH_TOWER):
		main._player_buildings[0].erase(old)
		old.free()
	# Cutters are hit.
	var cutter: Villager = own_villagers().filter(func(worker: Villager) -> bool: return worker.gather_target == kinds["wood"])[0]
	main.home_attacked.emit(cutter.global_position)
	var place: Dictionary = _orders.sites.tower_place()
	expect(place.get("words", "") == "at the trees" and Vector2(place["tile"] - kinds["wood"].tile_position).length() <= 8.0, "after a raid on the cutters: %s" % place)
	_orders.sites._raided["at"] -= BuildSites.RAIDED_SECONDS + 1.0
	expect(_orders.sites.tower_place().get("words", "") == "at the gold mine", "an old raid: %s" % _orders.sites.tower_place())
	# Enemies in sight there.
	_orders.sites.threats = [Vector2(kinds["gold"].tile_position)] as Array[Vector2]
	place = _orders.sites.tower_place()
	expect(place.is_empty() or Vector2(place["tile"] - kinds["gold"].tile_position).length() > BuildSites.SAFE_TILES, "it goes up beside enemies: %s" % place)
	# Enemies before the town: the Tower goes there, never to workers far away.
	for steps: int in [11, 2]:
		_orders.sites.threats = [Vector2(tc_tile() + Vector2i(steps, 0))] as Array[Vector2]
		place = _orders.sites.tower_place()
		if steps == 2:
			expect(place.is_empty(), "with enemies in the town it goes up %s" % place)
		else:
			expect(place.get("words", "") == "at home" and Vector2(place["tile"] - tc_tile()).length() <= 9.0 and not _orders.sites.is_threatened(place["tile"]), "with enemies %d tiles from the town it goes up %s" % [steps, place])
	# One is enough at home.
	var guard: BuildingBase = main._spawn_building(B.WATCH_TOWER, 0, tc_tile() + Vector2i(-5, 0))
	guard.complete_instantly()
	_orders.sites.threats = [Vector2(tc_tile() + Vector2i(11, 0))] as Array[Vector2]
	place = _orders.sites.tower_place()
	expect(place.is_empty(), "with a Tower at home a second one goes up %s" % place)
	guard._destroy()
	await frames(3)
	_orders.sites.threats = []
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	field._hits.clear()
	field._raid = {}
	# Nobody works: the player chooses.
	for worker: Villager in own_villagers():
		worker.command_stop()
	await _open()
	tap(&"build:watch_tower")
	await frames(2)
	expect(card(&"build:watch_tower").look == DeckCard.Look.LIT and line() == "Tap where the Watch Tower should stand.", "without a place it says: %s" % line())
	deck.close_bar()
	# One that waited for its price asks for no place: the next tap is for somebody else.
	await _open()
	var before: int = _count()
	var stock: Dictionary = ResourceManager._player_resources[0].duplicate()
	ResourceManager._player_resources[0]["wood"] = 0
	tap(&"build:watch_tower")
	expect(main.deck_orders.is_kept(&"build:watch_tower"), "the Tower does not wait for its price: %s" % line())
	deck.close_bar()
	ResourceManager._player_resources[0] = stock
	await wait(0.6)
	expect(not main.deck_orders.is_kept(&"build:watch_tower") and _orders._lit == &"" and line().begins_with("No safe place for the Tower."), "with the row closed it says: %s" % line())
	tap_at(_spot(B.WATCH_TOWER, Vector2i.ZERO))
	await frames(2)
	expect(_count() == before, "a tap on the map builds the Tower that waited")
	await _finish()


func _source_far_from_home(kind: String) -> ResourceNode:
	var best: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == kind and node.remaining > 0 and not _orders.sites.has_drop_off(node.tile_position, kind, 9) \
				and (best == null or node.global_position.distance_to(tc.global_position) < best.global_position.distance_to(tc.global_position)):
			best = node
	return best


func _camp_to_a_source() -> void:
	await _open()
	var gold: ResourceNode = _source_far_from_home("gold")
	spawn_at(UnitData.UnitType.SCOUT, 0, free_tile(gold.tile_position + Vector2i(5, 5)))
	await step(1.0)
	tap(&"build:camp")
	await frames(2)
	var first: BuildingBase = _last()
	expect(first.building_type == B.RESOURCE_CAMP and first.state == BuildingBase.State.CONSTRUCTING, "no Camp: %s" % line())
	await look_at_place(gold.global_position)
	await wait(0.8)
	var served: bool = BuildSites._gap(Rect2i(_tile(first), first.footprint), Rect2i(gold.tile_position, Vector2i.ONE)) <= 6
	expect(not served, "the test needs gold away from the first Camp")
	tap_at(screen_of(gold.global_position))
	await frames(2)
	var camp: BuildingBase = _last()
	expect(camp != first and BuildSites._gap(Rect2i(_tile(camp), camp.footprint), Rect2i(gold.tile_position, Vector2i.ONE)) <= 6, "the Camp is not beside the gold: %s" % line())
	expect(line() == "Camp moves to the gold.", "the line says: %s" % line())
	await wait(0.8)
	# The site itself is a drop-off now: the gold is a job again.
	tap_at(screen_of(gold.global_position))
	await frames(2)
	expect(_last() == camp, "a tap on served gold moved the Camp")


## One tap finds a place beside free gold, a tap on the map moves it, and
## without a good place it waits and says so when it is put back.
func _town() -> void:
	await _finish()
	give(3000)
	var towns: Callable = func() -> Array: return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.TOWN_CENTER)
	var gold: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == "gold" and node.remaining > 0:
			var away: float = Vector2(node.tile_position - tc_tile()).length()
			if away > 22.0 and away < 32.0 and _orders.sites._finder().is_own_half(0, Vector2(node.tile_position)) and not _orders.sites.has_drop_off(node.tile_position, "gold", 9):
				gold = node
	expect(gold != null, "no gold for a second town")
	if gold == null:
		return
	for offset: Vector2i in [Vector2i(6, 0), Vector2i(-6, 0), Vector2i(0, 6), Vector2i(0, -6)]:
		spawn_at(UnitData.UnitType.SCOUT, 0, free_tile(gold.tile_position + offset))
	await step(1.5)
	# Where enemies were seen half a minute ago, or beside a Sacred Site that is not his, none is founded.
	var sites: BuildSites = _orders.sites
	var free: Vector2i = TownPlaces.find(sites)
	sites._enemies_at[(free + Vector2i(12, 0)) / BuildSites.RISK_GRID] = GameManager.game_time
	var other: Vector2i = TownPlaces.find(sites)
	expect(free != BuildSites.NONE and (other == BuildSites.NONE or Vector2(other - free - Vector2i(12, 0)).length() > 11.0), "with enemies seen 12 tiles from %s it goes to %s" % [free, other])
	sites._enemies_at.clear()
	var ring: Node2D = map.sacred_site
	var ring_at: Vector2 = ring.global_position
	ring.global_position = map.tile_to_world(free + Vector2i(9, 0))
	other = TownPlaces.find(sites)
	expect(other == BuildSites.NONE or Vector2(other - free - Vector2i(9, 0)).length() > 11.0, "with the Sacred Site 9 tiles from %s it goes to %s" % [free, other])
	var holder: int = ring.owning_player
	ring.owning_player = 0
	expect(TownPlaces.find(sites) == free, "his own Sacred Site keeps his town away")
	ring.owning_player = holder
	ring.global_position = ring_at
	await _open()
	tap(&"build:town_center")
	await frames(2)
	var town: BuildingBase = _last()
	expect(towns.call().size() == 2 and _builders(town).size() == 1, "one tap built no Town Center: %s" % line())
	if towns.call().size() != 2:
		return
	var gap: int = BuildSites._gap(Rect2i(tc_tile(), tc.footprint), Rect2i(_tile(town), town.footprint))
	expect(gap >= TownPlaces.APART, "it stands %d tiles beside the first" % gap)
	expect(map.resource_nodes.values().any(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == "gold" and Vector2(node.tile_position - _tile(town)).length() <= 10.0), "no gold beside the new town")
	await look_at_place(town.global_position)
	await wait(0.8)
	tap_at(_spot(B.TOWN_CENTER, _tile(town)))
	await frames(2)
	expect(towns.call().size() == 2 and _last() != town and _builders(_last()).size() == 1, "the Town Center did not move: %s" % line())
	await wait(0.45)
	tap(&"undo:last")
	await frames(2)
	expect(towns.call().size() == 1, "one Undo must take back the Town Center")
	# Without the money its place waits, and moves too.
	var bank: Dictionary = ResourceManager.get_all_resources(0)
	ResourceManager._player_resources[0]["gold"] = 0
	await _open()
	tap(&"build:town_center")
	await frames(2)
	var places: Array = main.deck_orders.waiting_places()
	expect(places.size() == 1 and towns.call().size() == 1, "its place does not wait: %s" % line())
	await look_at_place(map.tile_to_world(places[0][1]))
	await wait(0.8)
	tap_at(_spot(B.TOWN_CENTER, places[0][1]))
	await frames(2)
	var later: Array = main.deck_orders.waiting_places()
	expect(later.size() == 1 and later != places, "the place that waits did not move: %s" % line())
	deck.undo.clear()
	ResourceManager._player_resources[0] = bank
	# Enemies there: no good place.
	for square: int in 900:
		_orders.sites._enemies_at[Vector2i(square % 30, square / 30)] = GameManager.game_time + 60.0
	await _open()
	tap(&"build:town_center")
	expect(_orders._lit == &"build:town_center", "without a good place the card must wait for a tap: %s" % line())
	await wait(0.4)
	deck.close_bar()
	expect(line() == "Town Center not placed.", "the row closes and says: %s" % line())
