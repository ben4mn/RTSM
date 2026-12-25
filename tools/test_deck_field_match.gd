extends "res://tools/test_deck_match.gd"
## The minimap, the notice row and the bell in a real match, through fingers.


func run_cases() -> void:
	case_name = "deck_field_match"
	_hud = main.hud
	_look_at(main.get("_player_town_center").global_position)
	_test_every_touch_has_an_owner()
	await _test_minimap()
	_test_drop_on_the_minimap()
	await _test_pause_button()
	await _test_news()
	await _test_raid()
	await _test_battle_near_a_town()
	await _test_where_it_is()
	await _test_scout_is_no_alarm()
	await _test_bell()
	await _test_runaways()
	await _test_loss()
	await _test_fight()
	await _test_site_asleep()
	await _test_site_wakes()
	await _test_site_lost_after_a_fight()
	await _test_going_along()


func _test_minimap() -> void:
	var diamond := deck.panel(&"minimap") as FieldMinimap
	var box: Rect2 = deck.geometry["minimap"]
	var soldier: Node2D = place(UnitData.UnitType.INFANTRY, 0, main.get("_player_town_center").global_position + Vector2(80, 90))
	map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	var spot: Vector2 = box.get_center() + Vector2(30, 14)  # Away from the marks, which draw a tap to them.
	var there: Vector2 = diamond.world_at(spot)
	touch(0, spot, true)
	touch(0, spot, false)
	expect(soldier.current_state == UnitBase.State.MOVING and soldier.move_target.distance_to(there) < 200.0, "with a soldier in the hand a tap sends him to %s, not %s" % [soldier.move_target, there])
	expect(map.selection_mgr.selected.is_empty() and map.camera.position.distance_to(there) > 40.0, "he stays in the hand, or the view goes along")
	await wait(0.8)
	soldier.command_stop()
	touch(0, spot, true)
	touch(0, spot, false)
	expect(map.camera.position.distance_to(there) < 40.0, "a tap on the minimap shows %s, not %s" % [map.camera.position, there])
	expect(soldier.current_state == UnitBase.State.IDLE, "with nobody picked a tap only looks")
	map.selection_mgr.select_single(soldier)
	touch(0, spot, true)
	move(0, box.get_center() - (box.get_center() - spot), box.get_center())
	expect(map.camera.position.distance_to(diamond.world_at(box.get_center())) < 40.0, "the camera does not follow a drag")
	touch(1, center(&"pad:train"), true)
	touch(1, center(&"pad:train"), false)
	expect(deck.bar_name == &"train", "a card is dead while a thumb rests on the minimap")
	touch(0, box.get_center(), false)
	deck.close_bar()
	expect(main.deck_orders.handlers[&"field"].world_at(spot).distance_to(there) < 0.1, "a drop on the minimap lands elsewhere")
	expect(map.selection_mgr.get("_active_touch_indices").is_empty(), "the minimap left a finger on the field")
	main.call("_update_minimap")
	expect((diamond.get("_dots") as Array).any(func(dot: Array) -> bool: return dot[2] == FieldMinimap.PICKED), "picked soldiers do not stand out")
	var started: int = Time.get_ticks_usec()
	for turn: int in 20:
		main.call("_update_minimap")
	print("[METRIC] minimap update: %.2f ms" % (float(Time.get_ticks_usec() - started) / 20000.0))
	remove([soldier])


## Army dragged onto the diamond, onto its rim, and into the corner of its box, which is field.
func _test_drop_on_the_minimap() -> void:
	var soldier: Node2D = place(UnitData.UnitType.INFANTRY, 0, main.get("_player_town_center").global_position + Vector2(80, 90))
	main.deck_orders.refresh()
	var box: Rect2 = deck.geometry["minimap"]
	var orders: DeckOrders = main.deck_orders
	var heard: Array = []
	deck.register_handler(&"army", func(_id: StringName, args: Dictionary) -> void:
		if args["kind"] in [&"drop", &"drag_cancel"]:
			heard.append([args["kind"], orders.handlers[&"army"].world_at(args["position"])]))
	var from: Vector2 = center(&"army:all")
	for to: Vector2 in [box.get_center() + Vector2(12, 6), box.position + box.size * 0.25 - Vector2(3, 4), box.position + Vector2(5, 5)]:
		touch(0, from, true)
		move(0, from.lerp(to, 0.5) - ((to - from) * 0.5), from.lerp(to, 0.5))
		move(0, to - ((to - from) * 0.5), to)
		touch(0, to, false)
	expect(heard.size() == 3 and heard.all(func(one: Array) -> bool: return one[0] == &"drop" and one[1].is_finite()), "a drop on the minimap is lost: %s" % [heard])
	orders.add_handler(&"army", ArmyOrders.new())
	remove([soldier])
	orders.refresh()


func _test_pause_button() -> void:
	tap(&"field:pause")
	expect(GameManager.current_state == GameManager.GameState.PAUSED, "the clock does not pause")
	main.call("_on_resume_requested")
	await frames(3)


func _test_news() -> void:
	_look_at(main.get("_player_town_center").global_position)
	_hud.call("show_notification", "Research complete: Forging")
	await wait(0.5)
	var news: DeckCard = card(&"news:first")
	expect(news.is_visible_in_tree() and news.caption == "Forging is ready", "research is not told")
	_test_every_touch_has_an_owner()
	var soldier: Node2D = place(UnitData.UnitType.INFANTRY, 0, main.get("_player_town_center").global_position + Vector2(80, 90))
	map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	_look_at(main.get("_player_town_center").global_position + Vector2(0, 200))
	touch(0, news.get_global_rect().get_center(), true)
	touch(0, news.get_global_rect().get_center(), false)
	await frames(3)
	expect(soldier.current_state == UnitBase.State.IDLE, "a tap on news became an order for the ground behind it")
	remove([soldier])
	_hud.call("show_notification", "Need 30 more wood")
	expect(deck.line_shown() == "Need 30 more wood", "an answer belongs to the line")


## A raid on a second town while one looks at home.
func _test_raid() -> void:
	var town: BuildingBase = main.get("_player_town_center")
	var tile: Vector2i = map.world_to_tile(town.global_position) + Vector2i(18, -18)
	var second: BuildingBase = main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, tile)
	second.state = BuildingBase.State.ACTIVE
	second.hp = second.max_hp
	GameManager.players[1]["max_population"] = 300
	GameManager.players[1]["population_cap"] = 300
	var at: Vector2 = second.global_position + Vector2(150, 90)
	var home: Array[Node2D] = [place(UnitData.UnitType.INFANTRY, 0, town.global_position + Vector2(80, 90))]
	var there: Array[Node2D] = []
	for index: int in 2:
		there.append(place(UnitData.UnitType.INFANTRY, 0, second.global_position + Vector2(-140 - index * 20, 60)))
	var worker: Node2D = place(UnitData.UnitType.VILLAGER, 0, second.global_position + Vector2(-60, 110))
	var raiders: Array[Node2D] = []
	for index: int in 4:
		raiders.append(main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, at + Vector2(index * 14, 0)))
	_look_at(town.global_position)
	map.selection_mgr.select_many(home)
	(main.deck_orders.handlers[&"army"] as ArmyOrders).note_pick(true)
	await frames(12)
	main.home_attacked.emit(at)
	await wait(0.75)
	var raid: DeckCard = card(&"field:raid")
	expect(raid.is_visible_in_tree() and raid.caption == "4 enemies at 2nd town", "the raid says: %s" % raid.caption)
	expect(card(&"field:bell").is_visible_in_tree() and card(&"field:bell").caption == "Hide villagers", "no bell beside the raid")
	_test_every_touch_has_an_owner()
	deck.open_bar(&"build")
	# The fullest screen there is: squad pad, raid, bell and both rows of Build.
	_test_every_touch_has_an_owner(0.53)
	deck.close_bar()
	tap(&"field:raid")
	expect(_shows(at), "a tap on the raid does not go there")
	there = there.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	var picked: Array = map.selection_mgr.selected
	expect(picked.size() == there.size() and there.all(func(unit: Node2D) -> bool: return unit in picked), "the soldiers there are not picked: %s" % [picked])
	await wait(0.6)
	expect(raid.is_visible_in_tree() and raid.caption == "Back", "a raid one looks at is told again, or nothing leads back: %s" % raid.caption)
	_look_at(town.global_position)
	main.home_attacked.emit(at)
	await wait(0.4)
	expect(raid.is_visible_in_tree(), "the raid is hushed up while the enemies are still in the town")
	# Nobody there to fight: what is picked stays picked.
	for unit: Node2D in there:
		remove([unit])
	map.selection_mgr.select_many(home)
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices.get("_seen").clear()
	main.home_attacked.emit(at)
	await wait(0.75)
	tap(&"field:raid")
	expect(_shows(at) and map.selection_mgr.selected == home, "a raid without soldiers changed what is picked")
	for unit: Variant in raiders + [worker] + home:
		remove([unit])
	main.get("_player_buildings")[0].erase(second)
	second.free()
	(main.deck_orders.handlers[&"field"] as FieldOrders).get("_hits").clear()


## A battle 13 tiles from a town is a raid on it, one 18 tiles away is not. A second raid is named under the first.
func _test_battle_near_a_town() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	var town: BuildingBase = main.get("_player_town_center")
	var origin: Vector2i = map.world_to_tile(town.global_position)
	field.notices = NoticeRules.new()
	_look_at(map.tile_to_world(origin + Vector2i(40, 0)))
	main._battlefield_feedback.report_attack("Warrior", map.tile_to_world(origin + Vector2i(13, 0)))
	await wait(0.5)
	var raid: DeckCard = card(&"field:raid")
	expect(raid.is_visible_in_tree() and raid.caption.ends_with("at home"), "a battle beside the town says: %s" % raid.caption)
	main._battlefield_feedback.fronts.clear()
	await wait(0.4)
	field.notices = NoticeRules.new()
	# The same battle while one of the enemies stands on the screen.
	var at: Vector2 = map.tile_to_world(origin + Vector2i(18, 0))
	main._battlefield_feedback.report_attack("Warrior", at)
	await wait(0.5)
	expect(raid.is_visible_in_tree() and raid.caption.ends_with("at your soldiers"), "a battle far from the town says: %s" % raid.caption)
	var half: float = get_viewport().get_visible_rect().size.x * 0.5 / map.camera.zoom.x
	var enemy: Node2D = main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, at + Vector2(80, 0))
	var witness: Node2D = place(UnitData.UnitType.SCOUT, 0, at + Vector2(200, 0))
	_look_at(at + Vector2(half + 20.0, 0))
	await wait(1.0)
	expect(not raid.is_visible_in_tree(), "a battle at the edge of the screen is told as if unseen: %s" % raid.caption)
	remove([enemy])
	remove([witness])
	field.notices = NoticeRules.new()
	_look_at(map.tile_to_world(origin + Vector2i(40, 0)))
	main._battlefield_feedback.report_attack("Warrior", at)
	main.home_attacked.emit(town.global_position + Vector2(60, 40))
	await wait(0.9)
	expect(raid.caption.ends_with("at home") and raid.note == "also at your soldiers", "two attacks at once: %s, %s" % [raid.caption, raid.note])
	# A pause in the raid. It goes on before anybody looked there.
	field.get("_hits").clear()
	main._battlefield_feedback.fronts.clear()
	await wait(0.7)
	main.home_attacked.emit(town.global_position + Vector2(60, 40))
	await wait(0.9)
	expect(raid.is_visible_in_tree() and raid.caption.ends_with("at home"), "a raid nobody looked at is hushed up")
	tap(&"field:raid")
	expect(_shows(town.global_position), "with two attacks the tap must go to the first")
	field._back = {}
	field.get("_hits").clear()
	main._battlefield_feedback.fronts.clear()
	map.selection_mgr.deselect_all()
	await wait(0.6)


## Each fight away from the town is told with its place.
func _test_where_it_is() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	var town: BuildingBase = main.get("_player_town_center")
	var out: Vector2 = map.tile_to_world(map.world_to_tile(town.global_position) + Vector2i(18, 0))
	var shrine: Node2D = map.shrines[0]
	expect(field._name_place(shrine.global_position, true).where == "at the " + ShrineBonus.name_of(shrine, map.shrines), "a fight at a shrine: %s" % field._name_place(shrine.global_position, true).where)
	expect(field._name_place(map.sacred_site.global_position, true).where == "at the Sacred Site", "a fight at the Sacred Site")
	var riders: Array[Node2D] = [place(UnitData.UnitType.CAVALRY, 0, out), place(UnitData.UnitType.CAVALRY, 0, out + Vector2(20, 0))]
	var riders_there: String = field._name_place(out, true).where
	expect(riders_there == "at your 2 " + UnitData.get_unit_name(UnitData.UnitType.CAVALRY, 0) + "s", "two Riders fight: %s" % riders_there)
	var barracks: BuildingBase = main.call("_spawn_building", BuildingData.BuildingType.BARRACKS, 0, map.world_to_tile(out) + Vector2i(1, 1))
	barracks.state = BuildingBase.State.ACTIVE
	expect(field._name_place(out, true).where == "at your Barracks", "a fight at the Barracks: %s" % field._name_place(out, true).where)
	remove(riders)
	main.get("_player_buildings")[0].erase(barracks)
	barracks.free()


func _test_scout_is_no_alarm() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	var town: BuildingBase = main.get("_player_town_center")
	field.notices = NoticeRules.new()
	main._battlefield_feedback.fronts.clear()
	_look_at(town.global_position)
	var scout: Node2D = place(UnitData.UnitType.SCOUT, 0, map.tile_to_world(map.world_to_tile(town.global_position) + Vector2i(18, 0)))
	for blow: int in 3:
		main._on_player_unit_damaged(scout, 5.0)
	await _until_news("Enemies at your Scout")
	expect(not card(&"field:raid").is_visible_in_tree() and main._battlefield_feedback.fronts.is_empty(), "a blow at the Scout is a red alarm")
	await wait(1.0)
	for id: StringName in NoticeLane.NEWS:
		if card(id).caption == "Enemies at your Scout" and card(id).is_visible_in_tree():
			tap(id)
	expect(_shows(scout.global_position), "a tap on it does not show the Scout")
	remove([scout])
	field.notices = NoticeRules.new()
	await wait(0.4)


## Villagers who ran by themselves and still wait.
func _test_runaways() -> void:
	var town: BuildingBase = main.get("_player_town_center")
	_look_at(town.global_position)
	var crew: Array[Node2D] = []
	for index: int in 2:
		var worker: Node2D = place(UnitData.UnitType.VILLAGER, 0, town.global_position + Vector2(-140 - index * 20, 60))
		worker.call("command_gather", map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker))
		crew.append(worker)
	for worker: Node2D in crew:
		worker.call("_begin_recovery")
		worker.set("_recovery_waiting", true)
		worker.set("_recovery_damage_remaining", 2.0)
	await wait(1.2)
	expect(not card(&"field:bell").is_visible_in_tree() or card(&"field:bell").caption != "Back to work", "who ran is called back by hand")
	await step(Villager.TOWN_QUIET_SECONDS + 3.0)
	expect(crew.all(func(worker: Node2D) -> bool: return not worker.call("is_auto_recovering") and worker.call("has_active_gather_order")), "with the town quiet they do not go back to work")
	for worker: Node2D in crew:
		remove([worker])
	await wait(1.0)


func _test_loss() -> void:
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()
	var town: BuildingBase = main.get("_player_town_center")
	var house: BuildingBase = main.call("_spawn_building", BuildingData.BuildingType.HOUSE, 0, map.world_to_tile(town.global_position) + Vector2i(8, -8))
	house.call("_destroy")
	await wait(0.5)
	expect(card(&"news:first").is_visible_in_tree() and card(&"news:first").caption == "House lost", "nobody says that a building is lost")
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()
	await wait(0.5)


func _test_bell() -> void:
	var town: BuildingBase = main.get("_player_town_center")
	_look_at(town.global_position)
	main.home_attacked.emit(town.global_position + Vector2(90, 60))
	await wait(0.75)
	var bell: DeckCard = card(&"field:bell")
	expect(bell.is_visible_in_tree() and not card(&"field:raid").is_visible_in_tree(), "in view only the bell is offered")
	var at: Vector2 = bell.position
	tap(&"field:bell")
	expect(town.bell_active, "the bell did not ring")
	(main.deck_orders.handlers[&"field"] as FieldOrders).get("_hits").clear()
	# It turns after a moment, and is deaf for 0.7 s then.
	await wait(1.1)
	expect(bell.is_visible_in_tree() and bell.caption == "Back to work" and bell.position == at, "then it says: %s" % bell.caption)
	tap(&"field:bell")
	expect(not town.bell_active, "back to work did not end the bell")
	await wait(0.8)


func _test_fight() -> void:
	var town: BuildingBase = main.get("_player_town_center")
	var mine: Node2D = place(UnitData.UnitType.INFANTRY, 0, town.global_position + Vector2(-120, 130))
	var other: Node2D = main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, mine.global_position + Vector2(20, 0))
	mine.command_attack(other)
	for turn: int in 40:
		main.deck_orders.refresh()
		if deck.snapshot["fighting"]:
			break
		await wait(0.1)
	expect(deck.snapshot["fighting"], "the fight did not begin")
	GameManager.players[0]["age"] = 2
	# What another fight came to waits as well.
	_hud.call("show_notification", "You lost 3, they lost 9. Fight won. Best: Archer, 4 kills.", KingdomTheme.TEAL, 6.0, _look_at.bind(town.global_position + Vector2(700, 300)))
	# Between two blows nobody attacks. The fight still goes on.
	mine.command_stop()
	main.deck_orders.refresh()
	expect(deck.snapshot["fighting"], "between two blows the fight is over")
	mine.command_attack(other)
	await wait(0.5)
	expect(card(&"news:first").is_visible_in_tree() and card(&"news:first").caption == "You reached Age II" and not card(&"news:second").is_visible_in_tree(), "the new age waits, or more than it is told in the middle of a fight")
	_test_every_touch_has_an_owner()
	remove([other])
	mine.command_stop()
	# A fight counts for some seconds after the last blow (FightReport).
	await _until_news("You lost 3, they lost 9")
	var first: bool = card(&"news:first").caption == "You lost 3, they lost 9"
	var result: DeckCard = card(&"news:first" if first else &"news:second")
	expect(result.is_visible_in_tree() and result.caption == "You lost 3, they lost 9" and result.note == "Fight won. Best: Archer, 4 kills", "what the fight came to is not told: %s, %s" % [result.caption, result.note])
	await wait(0.4)
	_look_at(town.global_position)
	tap(&"news:first" if first else &"news:second")
	expect(map.camera.position.distance_to(town.global_position) > 400.0, "a tap on the result does not lead there")
	remove([mine])


func _until_news(text: String) -> void:
	for turn: int in 60:
		await wait(0.2)
		if NoticeLane.NEWS.any(func(id: StringName) -> bool: return card(id).is_visible_in_tree() and card(id).caption == text):
			return


func _test_site_wakes() -> void:
	var site: Node2D = map.sacred_site
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	field.notices = NoticeRules.new()
	await wait(NoticeLane.RAID_KEEPS_MSEC / 1000.0)
	GameManager.game_time = site.victory_wake_time - 61.5
	await _until_news("Sacred Site opens in 1:00")
	expect(card(&"news:first").caption == "Sacred Site opens in 1:00" and card(&"news:first").note == "Hold it to win" and card(&"news:first").is_visible_in_tree(), "nobody says that the site opens")
	expect(card(&"field:sacred").is_visible_in_tree(), "no chip in the last minute")
	var before: Array = map.selection_mgr.selected.duplicate()
	tap(&"field:sacred")
	expect(_shows(site.global_position) and map.selection_mgr.selected == before, "the chip does not show the site")
	field.notices = NoticeRules.new()
	GameManager.game_time = site.victory_wake_time - 1.5
	await wait(2.5)
	expect(field.notices._news.is_empty() and field.notices._on_screen.is_empty(), "it was said once, and is said again when it opens")


## Long before it opens nobody hears of the site, whoever stands there.
func _test_site_asleep() -> void:
	var site: Node2D = map.sacred_site
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	var time: float = GameManager.game_time
	var owner: int = site.owning_player
	GameManager.game_time = site.victory_wake_time - 300.0
	map.fog_of_war.reveal_all()
	site.owning_player = 1
	await wait(0.5)
	field.notices = NoticeRules.new()
	for text: String in ["Enemy claimed Sacred. Enter the ring to contest.", "Sacred Site lost. Nobody holds it.", "You hold the Sacred Site"]:
		field.tell(text)
	await wait(0.4)
	expect(field.notices._news.is_empty() and not notices().any(func(told: String) -> bool: return "Sacred" in told), "news of a site that sleeps: %s" % [notices()])
	expect(not card(&"field:sacred").is_visible_in_tree(), "a chip for a site that sleeps")
	site.owning_player = owner
	GameManager.game_time = time


## Your men in the ring died: the site is no longer a fight, you are losing it.
func _test_site_lost_after_a_fight() -> void:
	var site: Node2D = map.sacred_site
	var enemy: Node2D = main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 1, site.global_position)
	await wait(0.6)
	site.state = site.SiteState.CONTESTED
	site.owning_player = 0
	site.capture_progress = 1.0
	for turn: int in 15:
		await wait(0.2)
		if card(&"field:sacred").note == "Enemy":
			break
	expect(site.get_status()["phase"] == "contested" and card(&"field:sacred").note == "Enemy", "while they take it the site says %s" % card(&"field:sacred").note)
	remove([enemy])
	# Half made, and nobody of yours stands there any more.
	site.state = site.SiteState.CAPTURING
	site.owning_player = 0
	site.capture_progress = 0.9
	for turn: int in 10:
		await wait(0.1)
		if card(&"field:sacred").note == "Empty":
			break
	expect(site.get_status()["phase"] == "capturing" and card(&"field:sacred").note == "Empty", "with nobody there the site says %s" % card(&"field:sacred").note)


## The view goes along with a march, rests while they fight and ends with the first touch.
func _test_going_along() -> void:
	var town: Vector2 = main.get("_player_town_center").global_position
	var start: Vector2 = town + Vector2(700, 0)
	var men: Array[Node2D] = []
	for index: int in 3:
		men.append(place(UnitData.UnitType.INFANTRY, 0, start + Vector2(index * 24, 0)))
	_look_at(town)
	var far: Vector2 = start + Vector2(900, 0)
	for unit: UnitBase in men:
		unit.command_move(far)
	await frames(3)
	# Nobody in view: the tap that picks them goes there.
	tap(&"army:all")
	expect(line().begins_with("3 picked."), "men out of view: '%s'" % line())
	expect(map.camera.position.distance_to(start) < 300.0, "the tap does not lead to the only men")
	await wait(4.0)
	var middle: Vector2 = men.reduce(func(sum: Vector2, unit: UnitBase) -> Vector2: return sum + unit.global_position, Vector2.ZERO) / men.size()
	expect(middle.distance_to(start) > 150.0, "the men did not march")
	var focus: Vector2 = main.deck_orders.handlers[&"pad"].look.focus()
	expect(focus.distance_to(middle) < 70.0, "the view stays behind: %s, the men at %s" % [focus, middle])
	var spot: Vector2 = main.get_viewport().get_visible_rect().size * Vector2(0.3, 0.45)
	touch(0, spot, true)
	touch(0, spot, false)
	var kept: Vector2 = map.camera.position
	await wait(1.0)
	expect(map.camera.position.distance_to(kept) < 1.0, "a touch on the map does not end it")
	for unit: Node2D in men:
		remove([unit])
