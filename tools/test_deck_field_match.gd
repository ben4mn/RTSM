extends "res://tools/test_deck_match.gd"
## The minimap, the notice row and the bell in a real match, through fingers.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	await _start()
	_deck = _hud.get("deck")
	_look_at(_main.get("_player_town_center").global_position)
	_test_every_touch_has_an_owner()
	await _test_minimap()
	_test_drop_on_the_minimap()
	await _test_pause_button()
	await _test_news()
	await _test_raid()
	await _test_battle_near_a_town()
	await _test_bell()
	await _test_runaways()
	await _test_loss()
	await _test_fight()
	await _test_site_wakes()
	await _test_site_lost_after_a_fight()
	await _test_looking()
	_main.free()
	_finish()


func _test_minimap() -> void:
	var map := _deck.panel(&"minimap") as FieldMinimap
	var box: Rect2 = _deck.geometry["minimap"]
	var soldier: Node2D = _spawn(UnitData.UnitType.INFANTRY, _main.get("_player_town_center").global_position + Vector2(80, 90))
	_map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	var spot: Vector2 = box.get_center() + Vector2(12, 6)
	var there: Vector2 = map.world_at(spot)
	_touch(0, spot, true)
	_touch(0, spot, false)
	_expect(_map.camera.position.distance_to(there) < 40.0, "a tap on the minimap shows %s, not %s" % [_map.camera.position, there])
	_expect(_map.selection_mgr.selected == [soldier] and soldier.current_state == UnitBase.State.IDLE, "with soldiers picked a tap only looks")
	_touch(0, spot, true)
	_drag(0, box.get_center(), box.get_center() - spot)
	_expect(_map.camera.position.distance_to(map.world_at(box.get_center())) < 40.0, "the camera does not follow a drag")
	_touch(1, _center(&"pad:train"), true)
	_touch(1, _center(&"pad:train"), false)
	_expect(_deck.bar_name == &"train", "a card is dead while a thumb rests on the minimap")
	_touch(0, box.get_center(), false)
	_deck.close_bar()
	_expect(_main.deck_orders.handlers[&"field"].world_at(spot).distance_to(there) < 0.1, "a drop on the minimap lands elsewhere")
	_expect(_map.selection_mgr.get("_active_touch_indices").is_empty(), "the minimap left a finger on the field")
	_main.call("_update_minimap")
	_expect((map.get("_dots") as Array).any(func(dot: Array) -> bool: return dot[2] == FieldMinimap.PICKED), "picked soldiers do not stand out")
	var started: int = Time.get_ticks_usec()
	for turn: int in 20:
		_main.call("_update_minimap")
	print("[METRIC] minimap update: %.2f ms" % (float(Time.get_ticks_usec() - started) / 20000.0))
	# The old square map on the same data, for comparison.
	_hud.set("deck", null)
	started = Time.get_ticks_usec()
	for turn: int in 20:
		_main.call("_update_minimap")
	print("[METRIC] old minimap update: %.2f ms" % (float(Time.get_ticks_usec() - started) / 20000.0))
	_hud.set("deck", _deck)
	_remove(soldier)


## Army dragged onto the diamond, onto its rim, and into the corner of its box, which is field.
func _test_drop_on_the_minimap() -> void:
	var soldier: Node2D = _spawn(UnitData.UnitType.INFANTRY, _main.get("_player_town_center").global_position + Vector2(80, 90))
	_main.deck_orders.refresh()
	var box: Rect2 = _deck.geometry["minimap"]
	var orders: DeckOrders = _main.deck_orders
	var heard: Array = []
	_deck.register_handler(&"army", func(_id: StringName, args: Dictionary) -> void:
		if args["kind"] in [&"drop", &"drag_cancel"]:
			heard.append([args["kind"], orders.handlers[&"army"].world_at(args["position"])]))
	var from: Vector2 = _center(&"army:all")
	for to: Vector2 in [box.get_center() + Vector2(12, 6), box.position + box.size * 0.25 - Vector2(3, 4), box.position + Vector2(5, 5)]:
		_touch(0, from, true)
		_drag(0, from.lerp(to, 0.5), (to - from) * 0.5)
		_drag(0, to, (to - from) * 0.5)
		_touch(0, to, false)
	_expect(heard.size() == 3 and heard.all(func(one: Array) -> bool: return one[0] == &"drop" and one[1].is_finite()), "a drop on the minimap is lost: %s" % [heard])
	orders.add_handler(&"army", ArmyOrders.new())
	_remove(soldier)
	orders.refresh()


func _test_pause_button() -> void:
	_tap(&"field:pause")
	_expect(GameManager.current_state == GameManager.GameState.PAUSED, "the clock does not pause")
	_main.call("_on_resume_requested")
	await _frames(3)


func _test_news() -> void:
	_look_at(_main.get("_player_town_center").global_position)
	_hud.call("show_notification", "Research complete: Loom")
	await _wait(0.5)
	var news: DeckCard = _card(&"news:first")
	_expect(news.is_visible_in_tree() and news.caption == "Loom is ready", "research is not told")
	_test_every_touch_has_an_owner()
	var soldier: Node2D = _spawn(UnitData.UnitType.INFANTRY, _main.get("_player_town_center").global_position + Vector2(80, 90))
	_map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	_look_at(_main.get("_player_town_center").global_position + Vector2(0, 200))
	_touch(0, news.get_global_rect().get_center(), true)
	_touch(0, news.get_global_rect().get_center(), false)
	await _frames(3)
	_expect(soldier.current_state != UnitBase.State.IDLE, "a tap on news must reach the map")
	_remove(soldier)
	_hud.call("show_notification", "Need 30 more wood")
	_expect(_deck.line_shown() == "Need 30 more wood", "an answer belongs to the line")


## A raid on a second town while one looks at home.
func _test_raid() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var tile: Vector2i = _map.world_to_tile(town.global_position) + Vector2i(18, -18)
	var second: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, tile)
	second.state = BuildingBase.State.ACTIVE
	second.hp = second.max_hp
	GameManager.players[1]["max_population"] = 300
	GameManager.players[1]["population_cap"] = 300
	var place: Vector2 = second.global_position + Vector2(150, 90)
	var home: Array[Node2D] = [_spawn(UnitData.UnitType.INFANTRY, town.global_position + Vector2(80, 90))]
	var there: Array[Node2D] = []
	for index: int in 2:
		there.append(_spawn(UnitData.UnitType.INFANTRY, second.global_position + Vector2(-140 - index * 20, 60)))
	var worker: Node2D = _spawn(UnitData.UnitType.VILLAGER, second.global_position + Vector2(-60, 110))
	var raiders: Array[Node2D] = []
	for index: int in 4:
		raiders.append(_main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, place + Vector2(index * 14, 0)))
	_look_at(town.global_position)
	_map.selection_mgr.select_many(home)
	await _frames(12)
	_main.home_attacked.emit(place)
	await _wait(0.75)
	var raid: DeckCard = _card(&"field:raid")
	_expect(raid.is_visible_in_tree() and raid.caption == "4 enemies at 2nd town", "the raid says: %s" % raid.caption)
	_expect(_card(&"field:bell").is_visible_in_tree() and _card(&"field:bell").caption == "Hide villagers", "no bell beside the raid")
	_test_every_touch_has_an_owner()
	_deck.open_bar(&"build")
	# The fullest screen there is: squad pad, raid, bell and both rows of Build.
	_test_every_touch_has_an_owner(0.53)
	_deck.close_bar()
	_tap(&"field:raid")
	_expect(_shows(place), "a tap on the raid does not go there")
	there = there.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	var picked: Array = _map.selection_mgr.selected
	_expect(picked.size() == there.size() and there.all(func(unit: Node2D) -> bool: return unit in picked), "the soldiers there are not picked: %s" % [picked])
	await _wait(0.6)
	_expect(not raid.is_visible_in_tree(), "a raid one looks at needs no notice")
	_look_at(town.global_position)
	_main.home_attacked.emit(place)
	await _wait(0.4)
	_expect(not raid.is_visible_in_tree(), "the same raid is told twice within 20 s")
	# Nobody there to fight: what is picked stays picked.
	for unit: Node2D in there:
		_remove(unit)
	_map.selection_mgr.select_many(home)
	(_main.deck_orders.handlers[&"field"] as FieldOrders).notices.get("_seen").clear()
	_main.home_attacked.emit(place)
	await _wait(0.75)
	_tap(&"field:raid")
	_expect(_shows(place) and _map.selection_mgr.selected == home, "a raid without soldiers changed what is picked")
	for unit: Variant in raiders + [worker] + home:
		_remove(unit)
	_main.get("_player_buildings")[0].erase(second)
	second.free()
	(_main.deck_orders.handlers[&"field"] as FieldOrders).get("_hits").clear()


## A battle 14 tiles from a town is no raid on it. A second raid is named under the first.
func _test_battle_near_a_town() -> void:
	var field: FieldOrders = _main.deck_orders.handlers[&"field"]
	var town: BuildingBase = _main.get("_player_town_center")
	var origin: Vector2i = _map.world_to_tile(town.global_position)
	field.notices = NoticeRules.new()
	_look_at(_map.tile_to_world(origin + Vector2i(40, 0)))
	_main._battlefield_feedback.report_attack("Warrior", _map.tile_to_world(origin + Vector2i(14, 0)))
	await _wait(0.5)
	var raid: DeckCard = _card(&"field:raid")
	_expect(raid.is_visible_in_tree() and raid.caption.ends_with("at your army"), "a battle far from the town says: %s" % raid.caption)
	# The same battle while one of the enemies stands on the screen.
	var place: Vector2 = _map.tile_to_world(origin + Vector2i(14, 0))
	var half: float = get_viewport().get_visible_rect().size.x * 0.5 / _map.camera.zoom.x
	var enemy: Node2D = _main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, place + Vector2(80, 0))
	var witness: Node2D = _spawn(UnitData.UnitType.SCOUT, place + Vector2(200, 0))
	_look_at(place + Vector2(half + 20.0, 0))
	await _wait(1.0)
	_expect(not raid.is_visible_in_tree(), "a battle at the edge of the screen is told as if unseen: %s" % raid.caption)
	_remove(enemy)
	_remove(witness)
	field.notices = NoticeRules.new()
	_look_at(_map.tile_to_world(origin + Vector2i(40, 0)))
	_main._battlefield_feedback.report_attack("Warrior", place)
	_main.home_attacked.emit(town.global_position + Vector2(60, 40))
	await _wait(0.9)
	_expect(raid.caption.ends_with("at home") and raid.note == "also at your army", "two attacks at once: %s, %s" % [raid.caption, raid.note])
	# A pause in the raid. It goes on before anybody looked there.
	field.get("_hits").clear()
	_main._battlefield_feedback.fronts.clear()
	await _wait(0.7)
	_main.home_attacked.emit(town.global_position + Vector2(60, 40))
	await _wait(0.9)
	_expect(raid.is_visible_in_tree() and raid.caption.ends_with("at home"), "a raid nobody looked at is hushed up")
	_tap(&"field:raid")
	_expect(_shows(town.global_position), "with two attacks the tap must go to the first")
	field.get("_hits").clear()
	_main._battlefield_feedback.fronts.clear()
	_map.selection_mgr.deselect_all()
	await _wait(0.6)


## Villagers who ran by themselves and still wait.
func _test_runaways() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	_look_at(town.global_position)
	var crew: Array[Node2D] = []
	for index: int in 2:
		var worker: Node2D = _spawn(UnitData.UnitType.VILLAGER, town.global_position + Vector2(-140 - index * 20, 60))
		worker.call("command_gather", _map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker))
		crew.append(worker)
	for worker: Node2D in crew:
		worker.call("_begin_recovery")
		worker.set("_recovery_waiting", true)
		worker.set("_recovery_damage_remaining", 60.0)
	await _wait(1.2)
	var bell: DeckCard = _card(&"field:bell")
	_expect(bell.is_visible_in_tree() and bell.caption == "Back to work" and bell.look == DeckCard.Look.GOLD, "nobody calls back the villagers who ran: %s" % bell.caption)
	_tap(&"field:bell")
	_expect(crew.all(func(worker: Node2D) -> bool: return not worker.call("is_auto_recovering")), "they do not go back to work")
	for worker: Node2D in crew:
		_remove(worker)
	await _wait(1.0)


func _test_loss() -> void:
	(_main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()
	var town: BuildingBase = _main.get("_player_town_center")
	var house: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.HOUSE, 0, _map.world_to_tile(town.global_position) + Vector2i(8, -8))
	house.call("_destroy")
	await _wait(0.5)
	_expect(_card(&"news:first").is_visible_in_tree() and _card(&"news:first").caption == "House lost", "nobody says that a building is lost")
	(_main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()
	await _wait(0.5)


func _test_bell() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	_look_at(town.global_position)
	_main.home_attacked.emit(town.global_position + Vector2(90, 60))
	await _wait(0.75)
	var bell: DeckCard = _card(&"field:bell")
	_expect(bell.is_visible_in_tree() and not _card(&"field:raid").is_visible_in_tree(), "in view only the bell is offered")
	var place: Vector2 = bell.position
	_tap(&"field:bell")
	_expect(town.bell_active, "the bell did not ring")
	(_main.deck_orders.handlers[&"field"] as FieldOrders).get("_hits").clear()
	await _wait(0.6)
	_expect(bell.is_visible_in_tree() and bell.caption == "Back to work" and bell.position == place, "then it says: %s" % bell.caption)
	_tap(&"field:bell")
	_expect(not town.bell_active, "back to work did not end the bell")
	await _wait(0.8)


func _test_fight() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var mine: Node2D = _spawn(UnitData.UnitType.INFANTRY, town.global_position + Vector2(-120, 130))
	var other: Node2D = _main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, mine.global_position + Vector2(20, 0))
	mine.command_attack(other)
	for turn: int in 40:
		_main.deck_orders.refresh()
		if _deck.snapshot["fighting"]:
			break
		await _wait(0.1)
	_expect(_deck.snapshot["fighting"], "the fight did not begin")
	GameManager.players[0]["age"] = 2
	AgeCeremony.play(_hud, 2)
	_expect(_hud.get_node_or_null(AgeCeremony.NODE_NAME) == null, "the big banner covers a fight")
	# What another fight came to waits as well.
	_hud.call("show_notification", "Fight won: 9 down, 3 lost. Best: Archer, 4.", KingdomTheme.TEAL, 6.0, _look_at.bind(town.global_position + Vector2(700, 300)))
	# Between two blows nobody attacks. The fight still goes on.
	mine.command_stop()
	_main.deck_orders.refresh()
	AgeCeremony.play(_hud, 2)
	_expect(_deck.snapshot["fighting"] and _hud.get_node_or_null(AgeCeremony.NODE_NAME) == null, "the banner comes between two blows")
	mine.command_attack(other)
	await _wait(0.5)
	_expect(not _card(&"news:first").is_visible_in_tree(), "the new age is told in the middle of a fight")
	_test_every_touch_has_an_owner()
	_remove(other)
	mine.command_stop()
	# A fight counts for some seconds after the last blow (FightReport).
	await _until_news("You reached Age II")
	_expect(NoticeLane.NEWS.any(func(id: StringName) -> bool: return _card(id).is_visible_in_tree() and _card(id).caption.begins_with("You reached Age")), "after the fight the new age is not told")
	var result: DeckCard = _card(&"news:first")
	_expect(result.is_visible_in_tree() and result.caption == "Fight won: 9 down, 3 lost" and result.note == "Best: Archer, 4", "what the fight came to is not told: %s, %s" % [result.caption, result.note])
	await _wait(0.4)
	_look_at(town.global_position)
	_tap(&"news:first")
	_expect(_map.camera.position.distance_to(town.global_position) > 400.0, "a tap on the result does not lead there")
	_remove(mine)


func _until_news(text: String) -> void:
	for turn: int in 60:
		await _wait(0.2)
		if NoticeLane.NEWS.any(func(id: StringName) -> bool: return _card(id).is_visible_in_tree() and _card(id).caption == text):
			return


func _test_site_wakes() -> void:
	var site: Node2D = _map.sacred_site
	var field: FieldOrders = _main.deck_orders.handlers[&"field"]
	field.notices = NoticeRules.new()
	GameManager.game_time = site.victory_wake_time - 61.5
	await _until_news("Sacred Site wakes in a minute")
	_expect(_card(&"news:first").caption == "Sacred Site wakes in a minute" and _card(&"news:first").is_visible_in_tree(), "nobody says that the site wakes")
	_expect(_card(&"field:sacred").is_visible_in_tree(), "no chip in the last minute")
	var before: Array = _map.selection_mgr.selected.duplicate()
	_tap(&"field:sacred")
	_expect(_shows(site.global_position) and _map.selection_mgr.selected == before, "the chip does not show the site")
	field.notices = NoticeRules.new()
	GameManager.game_time = site.victory_wake_time - 1.5
	await _until_news("Sacred Site is awake. Hold it to win.")
	_expect(_card(&"news:first").caption.begins_with("Sacred Site is awake"), "nobody says that the site is awake: %s" % _card(&"news:first").caption)


## Your men in the ring died: the site is no longer a fight, you are losing it.
func _test_site_lost_after_a_fight() -> void:
	var site: Node2D = _map.sacred_site
	var enemy: Node2D = _main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, site.global_position)
	await _wait(0.6)
	site.state = site.SiteState.CONTESTED
	site.owning_player = 0
	site.capture_progress = 1.0
	for turn: int in 15:
		await _wait(0.2)
		if _card(&"field:sacred").note == "Losing":
			break
	_expect(site.get_status()["phase"] == "contested" and _card(&"field:sacred").note == "Losing", "while they take it the site says %s" % _card(&"field:sacred").note)
	_remove(enemy)


## Two groups far apart, a second town and a raid on it out of view.
func _test_looking() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var look: LookRules = _main.deck_orders.handlers[&"pad"].look
	var second: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, _map.world_to_tile(town.global_position) + Vector2i(18, -18))
	second.state = BuildingBase.State.ACTIVE
	var small: Array[Node2D] = []
	var large: Array[Node2D] = []
	var far: Vector2 = town.global_position + Vector2(1500, 0)
	var near: Vector2 = town.global_position + Vector2(0, -900)
	for index: int in 3:
		small.append(_spawn(UnitData.UnitType.INFANTRY, near + Vector2(index * 20, 0)))
	for index: int in 6:
		large.append(_spawn(UnitData.UnitType.INFANTRY, far + Vector2(index * 40, 0)))
	_look_at(town.global_position)
	_map.selection_mgr.deselect_all()
	await _frames(3)
	_expect(look.goal()["kind"] == "army" and look.army_place().distance_to(far) < 260.0, "it does not lead to the larger group: %s" % look.goal())
	_map.selection_mgr.select_many(small)
	_expect(look.army_place().distance_to(near) < 100.0, "it does not lead to the picked group")
	look.go()
	_expect(look.goal()["kind"] == "town" and look.goal()["place"] == town.global_position, "from the army it leads home")
	_main.home_attacked.emit(second.global_position + Vector2(60, 40))
	_look_at(town.global_position)
	_expect(look.goal()["kind"] == "town" and look.goal()["place"] == second.global_position, "an attacked town out of view does not win")
	for unit: Node2D in small + large:
		_remove(unit)
	_main.get("_player_buildings")[0].erase(second)
	second.free()


func _remove(unit: Variant) -> void:
	if not is_instance_valid(unit):
		return
	_map.selection_mgr.selected.erase(unit)
	for roster: Array in _main.get("_player_units").values() if _main.get("_player_units") is Dictionary else _main.get("_player_units"):
		roster.erase(unit)
	unit.free()
