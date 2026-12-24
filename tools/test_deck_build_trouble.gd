extends "res://tools/deck_fixture.gd"
## What goes wrong while one builds: money spent by the other thumb, a builder
## who dies, a site that is lost, everybody inside, and Undo through all of it.

const B := BuildingData.BuildingType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_build_trouble"
	await resize(Vector2i(667, 375))
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 3
	deck.open_bar(&"build")
	await wait(0.25)
	await _just_enough()
	await _undo_down_to_nothing()
	await _money_gone_in_the_air()
	await _builder_dies()
	await _site_is_lost()
	await _picked_builder_dies()
	await _trade_post_beside_home()
	await _fresh_words()
	await _scroll_under_the_strip()
	await _markers_apart()
	await _all_inside()


func _count() -> int:
	return main._player_buildings[0].size()


func _last() -> BuildingBase:
	return main._player_buildings[0].back()


func _bank(amount: int) -> void:
	ResourceManager._player_resources[0] = {"food": amount, "wood": amount, "gold": amount}


func _wood() -> int:
	return ResourceManager.get_resource(0, "wood")


func _builders_of(site: BuildingBase) -> Array:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site)


func _undo() -> void:
	await wait(0.45)
	tap(&"undo:last")
	await frames(2)


func _just_enough() -> void:
	var price: int = int(BuildingData.get_building_cost(B.HOUSE, 0)["wood"])
	var before: int = _count()
	_bank(price)
	tap(&"build:house")
	tap(&"build:house")
	expect(_count() == before + 1 and _wood() == 0, "%d Houses for the price of one" % (_count() - before))
	expect(deck.line_shown() == "House is on its way", "the second tap says: %s" % deck.line_shown())
	await _undo()
	expect(_count() == before and _wood() == price, "Undo left %d wood" % _wood())


func _undo_down_to_nothing() -> void:
	# At four times the speed the first House would stand before its turn.
	Engine.time_scale = 1.0
	_bank(1000)
	var before: int = _count()
	var work: Array = own_villagers().map(func(worker: Villager) -> Variant: return worker.gather_target)
	for id: StringName in [&"build:house", &"build:barracks", &"build:farm", &"build:smithy"]:
		tap(id)
	expect(_count() == before + 4, "four taps made %d sites" % (_count() - before))
	for turn: int in 4:
		await _undo()
	expect(_count() == before and _wood() == 1000, "after four Undos: %d sites, %d wood" % [_count() - before, _wood()])
	expect(own_villagers().map(func(worker: Villager) -> Variant: return worker.gather_target) == work, "somebody did not go back to his work")
	Engine.time_scale = 4.0


func _money_gone_in_the_air() -> void:
	_bank(1000)
	var before: int = _count()
	await drag(center(&"build:barracks"), Vector2(330, 170))
	_bank(10)
	touch(0, Vector2(330, 170), false)
	expect(_count() == before and deck.line_shown().contains(" needs "), "with the money gone it says: %s" % deck.line_shown())
	_bank(1000)


func _builder_dies() -> void:
	tap(&"build:house")
	var site: BuildingBase = _last()
	kill(_builders_of(site)[0])
	await step(0.3)
	expect(is_instance_valid(site) and FoundationRescue.needs_builder(site), "a site without a builder must ask for one")
	_orders.send_builder(site)
	expect(_builders_of(site).size() == 1, "nobody took over: %s" % deck.line_shown())
	expect(deck.undo.size() == 1 and deck.undo.newest_label() == "House", "the second builder belongs to the House's own Undo, there are %d" % deck.undo.size())
	kill(_builders_of(site)[0])
	var before: int = _count()
	await _undo()
	expect(_count() == before - 1 and _wood() == 1000, "Undo after two dead builders: %d wood" % _wood())
	# With both alive one Undo takes back the site and the man who was sent.
	tap(&"build:house")
	site = _last()
	kill(_builders_of(site)[0])
	await step(0.3)
	_orders.send_builder(site)
	var second: Villager = _builders_of(site)[0]
	await _undo()
	expect(_count() == before - 1 and _wood() == 1000 and second.build_target == null and deck.undo.size() == 0, "one Undo leaves the site or its builder: %s" % deck.line_shown())
	for index: int in 2:
		spawn(UnitData.UnitType.VILLAGER, 0, Vector2i(6, 6), index)
	await step(0.3)


func _site_is_lost() -> void:
	_bank(1000)
	tap(&"build:house")
	var paid: int = _wood()
	_last().take_damage(100000.0)
	await frames(2)
	await _undo()
	expect(_wood() == paid and deck.line_shown() == "Too late to undo", "a lost site gave its price back: %s" % deck.line_shown())
	deck.undo.clear()
	await step(0.5)


func _picked_builder_dies() -> void:
	deck.close_bar()
	var worker: Villager = own_villagers()[0]
	map.selection_mgr.select_single(worker)
	deck.open_bar(&"build")
	kill(worker)
	await step(3.0)
	await wait(0.25)
	tap(&"build:house")
	expect(_last().building_type == B.HOUSE and _builders_of(_last()).size() == 1, "nobody builds for the dead: %s" % deck.line_shown())
	await _undo()


## No Trader earns anything there, and online nobody can take it back.
func _trade_post_beside_home() -> void:
	var before: int = _count()
	await look_at_place(tc.global_position)
	tap(&"build:trade_post")
	await wait(0.65)  # The place of the bar swallows late taps this long.
	var beside: Vector2i = tc_tile() + Vector2i(6, 1)
	expect(main._building_placement.revalidate_confirmation(B.TRADE_POST, map.tile_to_world(beside), 0), "the test needs open ground")
	tap_at(screen_of(_orders.sites.center_of(B.TRADE_POST, beside)))
	expect(_count() == before and "trade" in deck.line_shown() and _orders._lit == &"build:trade_post", "a Trade Post beside home: %s" % deck.line_shown())
	tap(&"build:trade_post")


func _fresh_words() -> void:
	tap(&"build:watch_tower")
	tap_at(screen_of(_orders.sites.center_of(B.TOWN_CENTER, tc_tile())))
	expect(deck.line_shown().begins_with("Too close"), "the Town Center is in the way: %s" % deck.line_shown())
	var free: Vector2i = _orders.sites.near_home(B.HOUSE)
	await look_at_place(_orders.sites.center_of(B.WATCH_TOWER, free))
	var before: int = _count()
	tap_at(screen_of(_orders.sites.center_of(B.WATCH_TOWER, free)))
	expect(_count() == before + 1 and not deck.line_shown().begins_with("Too close"), "it stands, and the line still says: %s" % deck.line_shown())
	await _undo()


func _scroll_under_the_strip() -> void:
	await look_at_place(tc.global_position)
	var spot: Vector2 = (deck.geometry["wood"] as Rect2).get_center()
	await drag(center(&"build:house"), Vector2(330, 170))
	await wait(0.2)
	var camera: Vector2 = map.camera.position
	expect(_orders.ghost.z_index > (map.get_node("FogLayer") as CanvasItem).z_index, "the fog hides the ghost")
	move(0, Vector2(330, 170), spot)
	await wait(0.4)
	expect(map.camera.position.y < camera.y - 20.0, "the strip keeps the map from scrolling up")
	var before: int = _count()
	touch(0, spot, false)
	await frames(2)
	expect(_count() == before and not _orders.ghost.active, "a drop on the strip built something")
	await look_at_place(tc.global_position)


func _markers_apart() -> void:
	_orders.marker._entries.clear()
	var far: Vector2 = tc.global_position - Vector2(3000, 0)
	for step_away: int in 3:
		_orders.marker.point_to(far + Vector2(0, step_away * 10), BuildBar.icon_of(B.HOUSE))
	var spots: Array[Vector2] = _orders.marker.places()
	for index: int in 3:
		for other: int in index:
			expect(spots[index].distance_to(spots[other]) >= SiteMarker.RADIUS * 2.0, "markers %d and %d lie on each other: %s" % [other, index, spots])
	_orders.marker._entries.clear()
	# Below the screen: not on the sentence above the bar.
	var below: Vector2 = _orders.marker.place_of(tc.global_position + Vector2(200, 3000))
	expect(not (deck.get_node("Line") as Control).get_global_rect().grow(SiteMarker.RADIUS - 1.0).has_point(below), "the marker lies on the line: %s" % below)


func _all_inside() -> void:
	for worker: Villager in own_villagers():
		worker.command_garrison(tc)
	expect(await step_until(func() -> bool: return own_villagers().all(func(worker: Villager) -> bool: return worker.current_state == UnitBase.State.GARRISONED), 40.0), "they do not go in")
	deck.say("", 0.0)
	main.deck_orders.refresh()
	var before: int = _count()
	expect(deck.line_shown() == "Your villagers are inside", "the bar says: %s" % deck.line_shown())
	tap(&"build:house")
	expect(_count() == before and "Call them out" in deck.line_shown(), "a tap says: %s" % deck.line_shown())
