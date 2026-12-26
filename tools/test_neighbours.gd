extends "res://tools/rival_fixture.gd"
## Buildings side by side help each other, the first Range, Stable or Smithy
## brings a gift, and the gold square shows where a new building would help.

const B := BuildingData.BuildingType
const U := UnitData.UnitType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "neighbours"
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 2
	GameManager.players[1].age = 2
	give(5000)
	give(5000, 1)
	_test_reach()
	await _test_training()
	_test_farm_and_tower()
	await _test_gold_square()
	await _test_firsts()
	await _test_save()
	_test_guest()
	_test_rival_places()


func _at(type: int, owner: int, from: Vector2i, done: bool = true) -> BuildingBase:
	var building: BuildingBase = main._spawn_building(type, owner, from)
	if done:
		building.complete_instantly()
	else:
		building.start_construction()
	return building


## Free ground for a building of this kind, some way from everything of its owner.
func _far(type: int, owner: int) -> Vector2i:
	var home: Vector2i = map.world_to_tile((tc if owner == 0 else home_of(owner)).global_position)
	for ring: Vector2i in BuildSites.rings(22):
		var place := Rect2i(home + ring, BuildSites.footprint_of(type))
		if main._building_placement.revalidate_confirmation(type, map.tile_to_world(place.position), owner) \
				and GameManager.get_player_buildings(owner).all(func(other: Node2D) -> bool: return BuildSites._gap(place, Neighbours.place_of(other)) > NeighbourData.REACH + 1):
			return place.position
	expect(false, "no ground for %d" % type)
	return home


func home_of(owner: int) -> BuildingBase:
	for building: BuildingBase in main._player_buildings[owner]:
		if building.building_type == B.TOWN_CENTER:
			return building
	return null


## Beside `partner`, legal or not: the rule asks only where things stand.
func _next_to(partner: BuildingBase, type: int, gap: int = 1) -> Vector2i:
	var place: Rect2i = Neighbours.place_of(partner)
	return Vector2i(place.end.x + gap, place.position.y)


func _gone(building: BuildingBase) -> void:
	building.take_damage(1000000)


func _test_reach() -> void:
	var one := Rect2i(10, 10, 3, 3)
	for case: Array in [[Vector2i(14, 10), true], [Vector2i(15, 10), true], [Vector2i(16, 10), false], [Vector2i(15, 15), true], [Vector2i(15, 16), false], [Vector2i(6, 10), true], [Vector2i(5, 10), false]]:
		expect(Neighbours.are_beside(one, Rect2i(case[0], Vector2i(2, 2))) == case[1], "beside at %s" % case[0])
	var tiles: Array[Vector2i] = Neighbours.tiles_beside(one, Vector2i(2, 2))
	expect(not tiles.is_empty() and tiles.all(func(tile: Vector2i) -> bool: return Neighbours.are_beside(one, Rect2i(tile, Vector2i(2, 2))) and not one.grow(1).intersects(Rect2i(tile, Vector2i(2, 2)))), "the tiles beside it")


func _test_training() -> void:
	var barracks: BuildingBase = _at(B.BARRACKS, 0, _far(B.BARRACKS, 0))
	expect(is_equal_approx(Neighbours.train_speed(barracks), 1.0), "alone it is faster")
	var site: BuildingBase = _at(B.HOUSE, 0, _next_to(barracks, B.HOUSE), false)
	expect(is_equal_approx(Neighbours.train_speed(barracks), 1.0), "a House that is not built helps")
	site.complete_instantly()
	expect(is_equal_approx(Neighbours.train_speed(barracks), 1.0 + NeighbourData.TRAIN_BONUS) and Neighbours.helper_of(barracks) == site, "the House does not help")
	var queue := barracks.get_production_queue() as ProductionQueue
	expect(queue.enqueue_unit(U.INFANTRY), "no Warrior")
	queue.advance(1.0)
	expect(is_equal_approx(queue.current_progress, 1.0 + NeighbourData.TRAIN_BONUS), "a second beside a House counts %.2f" % queue.current_progress)
	queue.cancel_all()
	_gone(site)
	expect(is_equal_approx(Neighbours.train_speed(barracks), 1.0), "a fallen House helps")
	var theirs: BuildingBase = _at(B.HOUSE, 1, _next_to(barracks, B.HOUSE))
	expect(Neighbours.helper_of(barracks) == null, "his House helps")
	_gone(theirs)
	_gone(barracks)
	await step(1.5)


func _test_farm_and_tower() -> void:
	var farm: BuildingBase = _at(B.FARM, 0, _far(B.FARM, 0))
	var plain: float = ResearchEffects.gather_multiplier(0, "food", farm)
	var camp: BuildingBase = _at(B.RESOURCE_CAMP, 0, _next_to(farm, B.RESOURCE_CAMP))
	expect(is_equal_approx(ResearchEffects.gather_multiplier(0, "food", farm), plain + NeighbourData.FARM_BONUS), "the Farm beside a Camp")
	_gone(camp)
	_gone(farm)
	var tower: BuildingBase = _at(B.WATCH_TOWER, 1, _far(B.WATCH_TOWER, 1))
	var man: UnitBase = spawn_at(U.INFANTRY, 0, map.world_to_tile(tc.global_position) + Vector2i(6, 6))
	var before: float = Combat.calculate_tower_damage(tower, man)
	var smithy: BuildingBase = _at(B.BLACKSMITH, 1, _next_to(tower, B.BLACKSMITH))
	expect(is_equal_approx(Combat.calculate_tower_damage(tower, man), before + NeighbourData.ARROW_BONUS), "the Tower beside a Smithy")
	kill(man)
	_gone(tower)
	_gone(smithy)
	# That was his first one: the case of the gifts starts afresh.
	GameManager.researched_upgrades[1].erase("first_smithy")
	GameManager.set_modifier(1, "attack", 0.0)


## House goes up somewhere safe, one tap on the square puts it beside the Barracks.
func _test_gold_square() -> void:
	await look_at_place(tc.global_position)
	var barracks: BuildingBase = _at(B.BARRACKS, 0, _orders.sites.near_home(B.BARRACKS))
	GameManager.neighbour_hints_left = 1
	GameManager.move_hints_left = 0
	deck.open_bar(&"build")
	await wait(0.4)
	tap(&"build:house")
	await frames(2)
	var house: BuildingBase = main._player_buildings[0].back()
	var offer: Dictionary = _orders.fresh.offer
	expect(house.building_type == B.HOUSE and offer.get("partner") == barracks, "the offer is %s, the line says %s" % [offer, line()])
	if offer.is_empty():
		return
	expect(line() == "Tap the gold square: the Barracks trains 25% faster." and GameManager.neighbour_hints_left == 0, "the line says %s" % line())
	_orders.tick()
	expect(_orders.marks.square.size() == 4, "no square on the map")
	var bank: Dictionary = ResourceManager.get_all_resources(0)
	# A clumsy finger: one tile beside the square.
	expect(_orders.fresh.move_to(map.tile_to_world(offer["tile"] - Vector2i(1, 1))), "the tap was not taken")
	await frames(2)
	house = main._player_buildings[0].back()
	expect(map.world_to_tile(house.global_position) == offer["tile"], "it stands at %s, not %s" % [map.world_to_tile(house.global_position), offer["tile"]])
	expect(line() == "House moves. Then the Barracks trains 25% faster." and ResourceManager.get_all_resources(0)["wood"] == bank["wood"], "after the tap: %s" % line())
	_orders.tick()
	expect(_orders.fresh.offer.is_empty() and _orders.marks.square.is_empty() and _orders.marks.links.size() == 1, "the square stays, or no line: %d" % _orders.marks.links.size())
	house.complete_instantly()
	expect(Neighbours.helper_of(barracks) == house, "it does not help there")
	# The Barracks has its House now: the next one has no reason to be there.
	tap(&"build:house")
	await frames(2)
	expect(_orders.fresh.offer.is_empty(), "a second House for the same Barracks: %s" % _orders.fresh.offer)
	main._player_buildings[0].back().complete_instantly()
	deck.close_bar()
	await wait(0.4)
	_orders.tick()
	expect(_orders.marks.links.is_empty() and _orders.marks.square.is_empty(), "the marks stay with the row closed")
	map.selection_mgr.select_single(barracks)
	await frames(2)
	deck_refresh()
	expect(deck.snapshot["building"]["line"] == "House beside it: trains 25% faster", "its bar says %s" % deck.snapshot["building"]["line"])
	map.selection_mgr.deselect_all()


func deck_refresh() -> void:
	main.deck_orders.refresh()


func _test_firsts() -> void:
	var archer: Dictionary = UnitData.get_unit_cost(U.ARCHER, 0)
	var rider: Dictionary = UnitData.get_unit_cost(U.CAVALRY, 0)
	var site: BuildingBase = _at(B.STABLE, 0, _far(B.STABLE, 0), false)
	expect(Firsts.of(0).is_empty(), "a site brings the gift")
	_at(B.ARCHERY_RANGE, 0, _far(B.ARCHERY_RANGE, 0))
	expect(Firsts.of(0).get("id", "") == "first_range" and _sum(UnitData.get_unit_cost(U.ARCHER, 0)) < _sum(archer), "the first Range: %s" % UnitData.get_unit_cost(U.ARCHER, 0))
	site.complete_instantly()
	expect(Firsts.of(0)["id"] == "first_range" and UnitData.get_unit_cost(U.CAVALRY, 0) == rider, "the second one brings something too")
	expect(not GameManager.has_research(1, "first_range"), "the rival got it")
	# He builds a Smithy where nobody looks. Whoever sees it knows.
	var attack: int = int(GameManager.get_modifier(1, "attack"))
	var smithy: BuildingBase = _at(B.BLACKSMITH, 1, _far(B.BLACKSMITH, 1))
	expect(Firsts.of(1).get("id", "") == "first_smithy" and int(GameManager.get_modifier(1, "attack")) == attack + 1, "his first Smithy")
	await step(1.2)
	expect(not _firsts().known[0] and _firsts()._snapshot_for(0) == "", "known without a look")
	var scout: UnitBase = spawn_at(U.SCOUT, 0, map.world_to_tile(smithy.global_position) + Vector2i(3, 3))
	await step(1.5)
	expect(_firsts().known[0] and _firsts()._snapshot_for(0) == "first_smithy", "seen and not known")
	kill(scout)


func _firsts() -> Firsts:
	return main.get_node("Firsts")


func _sum(cost: Dictionary) -> int:
	return int(cost["food"]) + int(cost["wood"]) + int(cost["gold"])


func _test_save() -> void:
	var price: Dictionary = UnitData.get_unit_cost(U.ARCHER, 0)
	await save_and_reload()
	tc = main._player_town_center
	_orders = main.deck_orders.handlers[&"build"]
	expect(Firsts.of(0).get("id", "") == "first_range" and UnitData.get_unit_cost(U.ARCHER, 0) == price and Firsts.of(1).get("id", "") == "first_smithy" and _firsts().known[0], "after the save")
	expect(main._player_buildings[0].any(func(entry: BuildingBase) -> bool: return entry.building_type == B.BARRACKS and Neighbours.helper_of(entry) != null), "the House forgot its Barracks")
	# A save from before the rule: a Range stands, and nobody has a gift.
	GameManager.researched_upgrades[0].erase("first_range")
	_at(B.STABLE, 0, _far(B.STABLE, 0))
	expect(Firsts.of(0).is_empty(), "a second building is the first")


## A guest: what the server sends of his rival, once and only a known id.
func _test_guest() -> void:
	GameManager.researched_upgrades[1].erase("first_smithy")
	var firsts: Firsts = _firsts()
	firsts._told = null
	for wrong: Variant in ["", "forging", 7, null]:
		firsts._apply_snapshot(wrong)
	expect(Firsts.of(1).is_empty() and not GameManager.has_research(1, "forging"), "a wrong word counts")
	firsts._apply_snapshot("first_stable")
	expect(Firsts.of(1).get("id", "") == "first_stable" and firsts._told[1], "the guest does not know")


func _test_rival_places() -> void:
	take_over(AIController.Difficulty.MEDIUM, 60.0)
	ai.process_mode = Node.PROCESS_MODE_DISABLED
	var barracks: BuildingBase = null
	for ring: Vector2i in BuildSites.rings(12):
		var tile: Vector2i = map.world_to_tile(home.global_position) + ring
		if ai._is_buildable_spot(tile, Vector2i(3, 3)):
			barracks = _at(B.BARRACKS, 1, tile)
			break
	main._update_fog_of_war()
	var spot: Vector2i = ai._find_spot_beside_partner(B.HOUSE, Vector2i(2, 2))
	expect(barracks != null and spot != Vector2i(-1, -1) and not main._player_buildings[1].filter(func(entry: BuildingBase) -> bool:
		return entry.building_type in [B.BARRACKS, B.ARCHERY_RANGE, B.STABLE] and Neighbours.are_beside(Rect2i(spot, Vector2i(2, 2)), Neighbours.place_of(entry))).is_empty(), "Medium puts its House at %s" % spot)
	expect(ai._find_spot_beside_partner(B.HOUSE, Vector2i(2, 2)) != spot, "it asks for the same spot again")
	ai.difficulty = AIController.Difficulty.EASY
	expect(ai._find_spot_beside_partner(B.HOUSE, Vector2i(2, 2)) == Vector2i(-1, -1), "Easy does it too")
