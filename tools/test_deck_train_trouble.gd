extends "res://tools/test_deck_train_match.gd"
## What goes wrong around the bars: buildings that fall, armies that die, orders
## that were already taken back, fingers that only pass by.


func run_cases() -> void:
	case_name = "deck_train_trouble"
	give(5000)
	_room(200)
	for worker: Node2D in main._player_units[0]:
		worker.process_mode = Node.PROCESS_MODE_DISABLED
	await _test_passing_finger()
	await _test_old_undo()
	await _test_burning()
	await _test_demolish_pays_the_queue()
	await _test_site()
	await _test_lost_army()
	await _test_flag_on_the_minimap()
	await _test_special_orders()


## A drag across the whole bar, from the map and from a card, buys nothing.
func _test_passing_finger() -> void:
	await _open_train()
	var food: int = _food()
	var last: Vector2 = center(&"train:siege")
	for from: Vector2 in [Vector2(150, 200), center(&"train:villager")]:
		touch(0, from, true)
		for step: int in 12:
			move(0, from.lerp(last, (step + 1) / 12.0) - ((last - from) / 12.0), from.lerp(last, (step + 1) / 12.0))
			await get_tree().process_frame
		await wait(0.6)
		touch(0, last, false)
		await frames(2)
	expect(_food() == food and _queue(tc).is_empty() and _own(B.BARRACKS).is_empty(), "a finger that passed over the bar bought something")


## Undo offers nothing that is no longer in a queue.
func _test_old_undo() -> void:
	deck.undo.clear()
	tap(&"train:villager")
	tap(&"train:villager")
	expect(deck.undo.size() == 2, "two orders, %d to undo" % deck.undo.size())
	var queue := tc.get_production_queue() as ProductionQueue
	queue.cancel_last()
	await wait(0.5)
	expect(deck.undo.size() == 1, "one was cancelled, %d still to undo" % deck.undo.size())
	queue.current_progress = queue.current_train_time - 0.01
	await wait(0.6)
	expect(deck.undo.size() == 0, "the Villager is born, yet Undo offers %s" % deck.undo.newest_label())
	_clear_queues()


## The bar goes with its building, also under a finger that holds a card.
func _test_burning() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	map.selection_mgr.select_single(barracks)
	await wait(0.45)
	var food: int = _food()
	var spot: Vector2 = center(&"building:make_0")
	touch(0, spot, true)
	await wait(0.8)
	var bought: int = _queue(barracks).size()
	expect(bought > 0, "the held card bought nothing")
	barracks.take_damage(barracks.max_hp + 1)
	await wait(0.5)
	expect(deck.bar_name == &"", "the bar of a fallen building stays open")
	expect(deck.undo.size() == 0, "a fallen building leaves %d to undo" % deck.undo.size())
	expect("Barracks" in deck.line_shown(), "nobody says that the Barracks fell: %s" % deck.line_shown())
	touch(0, spot, false)
	expect(food - _food() == bought * int(UnitData.get_unit_cost(U.INFANTRY, 0)["food"]), "it went on buying after the building fell")
	# From the Train bar the same finger must not go on, and the card asks for a new Barracks.
	barracks = _building(B.BARRACKS, Vector2i(-9, 6))
	await _open_train()
	spot = center(&"train:infantry")
	touch(0, spot, true)
	await wait(0.6)
	barracks.take_damage(barracks.max_hp + 1)
	await wait(0.8)
	expect(_own(B.BARRACKS).is_empty(), "holding Warrior built a new Barracks when the old one fell")
	touch(0, spot, false)
	await frames(2)
	expect(_own(B.BARRACKS).is_empty() and deck.card(&"train:infantry").plus, "lifting the finger built a Barracks")


func _test_demolish_pays_the_queue() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	map.selection_mgr.select_single(barracks)
	await wait(0.45)
	var food: int = _food()
	tap(&"building:make_0")
	tap(&"building:make_0")
	deck.card(&"building:demolish").press(&"confirm")
	await wait(0.4)
	expect(_own(B.BARRACKS).is_empty() and _food() == food, "two paid Warriors were lost with it: %d food" % (food - _food()))
	expect(deck.bar_name == &"", "its bar stays open")


## A site: a builder can be sent, and Undo of the order closes its bar.
func _test_site() -> void:
	deck.undo.clear()
	await _open_train()
	tap(&"train:infantry")
	var site: BuildingBase = _own(B.BARRACKS)[0]
	map.selection_mgr.select_single(site)
	await wait(0.45)
	expect(deck.card(&"building:cancel").visible and not deck.card(&"building:make_0").visible, "a site offers the wrong cards")
	for worker: Node2D in main._player_units[0]:
		if worker is Villager:
			(worker as Villager).command_stop()
	await wait(0.3)
	expect(deck.card(&"building:special").visible and deck.card(&"building:special").note == "Send", "a site without a builder must offer one")
	tap(&"building:special")
	await frames(2)
	expect(main._player_units[0].any(func(unit: Node2D) -> bool: return unit is Villager and (unit as Villager).build_target == site), "Send builder sent nobody")
	# One Undo takes back the builder and the site. The pill is deaf for a
	# moment when it comes to stand for something else.
	await wait(0.45)
	tap(&"undo:last")
	await wait(0.5)
	expect(_own(B.BARRACKS).is_empty(), "Undo left the site: %s" % deck.undo.newest_label())
	expect(deck.bar_name == &"", "the bar of a site that is gone stays open")


## Nobody walks alone to a lost battle.
func _test_lost_army() -> void:
	var meet: RallyMode = main.rally_mode
	var barracks: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	var army: Array[Node2D] = []
	for index: int in 3:
		army.append(_spawn(U.INFANTRY, _open_place(FAR) + Vector2(index * 30, 0)))
	await frames(3)
	await _open_train()
	tap(&"train:meet")
	var recruit: UnitBase = await _born(barracks, U.INFANTRY)
	if recruit == null:
		return
	# Nobody else comes: he goes alone after twelve seconds.
	expect(main.new_soldiers.is_waiting(recruit), "he does not wait for others")
	GameManager.game_time += NewSoldiers.WAIT_SECONDS
	await wait(0.6)
	expect(recruit.move_target.distance_to(army[0].global_position) < 400.0, "the recruit does not run to the army")
	# It moves on: he follows.
	var ahead: Vector2 = _open_place(FAR + Vector2(-100, 600))
	for unit: Node2D in army:
		unit.global_position = tc.global_position + ahead
	await wait(0.7)
	expect(recruit.move_target.distance_to(army[0].global_position) < 400.0, "the army moved on and the recruit runs to where it was")
	for unit: Node2D in army:
		(unit as UnitBase).take_damage(100000.0)
	await wait(0.8)
	expect(meet.mode == RallyMode.Mode.TOWN, "the army is dead and Meet still says %s" % deck.card(&"train:meet").note)
	expect(recruit.move_target.distance_to(tc.global_position) < RallyMode.HOME_REACH + 200.0, "the recruit walks on alone")
	await _test_waiting_at_home(barracks)


## What ends the waiting: an army that is near, and a hand. Enemies at home are
## fought by those who wait. A save keeps them waiting.
func _test_waiting_at_home(barracks: BuildingBase) -> void:
	var meet: RallyMode = main.rally_mode
	var soldiers: NewSoldiers = main.new_soldiers
	var army: Array[Node2D] = []
	for index: int in 3:
		army.append(_spawn(U.INFANTRY, _open_place(FAR) + Vector2(index * 30, 0)))
	await frames(3)
	meet.mode = RallyMode.Mode.ARMY
	var man: UnitBase = await _born(barracks, U.INFANTRY)
	expect(soldiers.is_waiting(man), "he does not wait")
	var saved: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
	expect(str(saved["ext"]).contains("new_soldiers") and (saved["ext"]["new_soldiers"]["rows"] as Array).size() == 1, "the save forgets who waits")
	var raider: UnitBase = main._spawn_unit(U.INFANTRY, 1, man.global_position + Vector2(230, 0))
	raider.damage = 1.0
	man.command_stop()
	var again: UnitBase = await _born(barracks, U.INFANTRY)
	expect(not soldiers.is_waiting(man) and soldiers.is_waiting(again), "a man who got an order still waits")
	GameManager.game_time += NewSoldiers.WAIT_SECONDS
	await wait(3.0)
	expect(again.current_state == UnitBase.State.ATTACKING or again.attack_move, "he leaves or stands while enemies are at home: %d" % again.current_state)
	expect(again.move_target.distance_to(army[0].global_position) > 400.0, "he walks out through the enemies at home")
	main._player_units[1].erase(raider)
	raider.free()
	for unit: Node2D in army:
		unit.global_position = barracks.global_position + Vector2(150, 100)
	await wait(0.6)
	var third: UnitBase = await _born(barracks, U.INFANTRY)
	expect(not soldiers.is_waiting(third), "he waits though the army stands beside him")
	for unit: Node2D in army:
		(unit as UnitBase).take_damage(100000.0)
	await wait(0.8)
	meet.mode = RallyMode.Mode.TOWN


## The flag can also be dropped on the minimap; on another card it changes nothing.
func _test_flag_on_the_minimap() -> void:
	var meet: RallyMode = main.rally_mode
	await _open_train()
	var from: Vector2 = center(&"train:meet")
	var box: Rect2 = deck.geometry["minimap"]
	for target: Vector2 in [center(&"pad:train"), box.get_center()]:
		touch(0, from, true)
		move(0, from.lerp(target, 0.5) - ((target - from) * 0.5), from.lerp(target, 0.5))
		move(0, target - ((target - from) * 0.5), target)
		await frames(2)
		touch(0, target, false)
		await frames(2)
		if target != box.get_center():
			expect(meet.mode == RallyMode.Mode.TOWN, "a flag dropped on a button moved the meeting place")
	var world: Vector2 = main.hud.get_minimap_world(box.get_center())
	expect(world.is_finite() and meet.mode == RallyMode.Mode.HERE and meet.spot.distance_to(world) < 400.0, "the minimap set %s, wanted %s" % [meet.spot, world])


## Out of a tower.
func _test_special_orders() -> void:
	var tower: BuildingBase = _building(B.WATCH_TOWER, Vector2i(6, -9))
	var guard: UnitBase = _spawn(U.ARCHER, Vector2(200, 200))
	expect(Garrison.enter(tower, guard), "the Archer cannot go inside")
	await _pick(tower)
	expect(deck.card(&"building:special").caption == "Out" and deck.card(&"building:special").note == "1 inside", "the tower offers %s" % deck.card(&"building:special").caption)
	tap(&"building:special")
	await frames(3)
	expect(Garrison.count(tower) == 0 and guard.is_inside_tree(), "Out let nobody out")


func _pick(building: BuildingBase) -> void:
	map.selection_mgr.select_single(building)
	await wait(0.45)
