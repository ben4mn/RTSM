extends "res://tools/test_deck_train_match.gd"
## What goes wrong around the bars: buildings that fall, armies that die, orders
## that were already taken back, fingers that only pass by.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	await _start()
	_main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(10)
	_give(5000)
	_room(200)
	for worker: Node2D in _main._player_units[0]:
		worker.process_mode = Node.PROCESS_MODE_DISABLED
	await _test_passing_finger()
	await _test_old_undo()
	await _test_burning()
	await _test_demolish_pays_the_queue()
	await _test_site()
	await _test_lost_army()
	await _test_flag_on_the_minimap()
	await _test_special_orders()
	_main.free()
	if _failures.is_empty():
		print("[PASS] deck_train_trouble")
	for failure: String in _failures:
		push_error("[FAIL] deck_train_trouble: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


## A drag across the whole bar, from the map and from a card, buys nothing.
func _test_passing_finger() -> void:
	await _open_train()
	var food: int = _food()
	var last: Vector2 = _center(&"train:siege")
	for from: Vector2 in [Vector2(150, 200), _center(&"train:villager")]:
		_touch(0, from, true)
		for step: int in 12:
			_drag(0, from.lerp(last, (step + 1) / 12.0), (last - from) / 12.0)
			await get_tree().process_frame
		await _wait(0.6)
		_touch(0, last, false)
		await _frames(2)
	_expect(_food() == food and _queue(_town).is_empty() and _own(B.BARRACKS).is_empty(), "a finger that passed over the bar bought something")


## Undo offers nothing that is no longer in a queue.
func _test_old_undo() -> void:
	_deck.undo.clear()
	_tap(&"train:villager")
	_tap(&"train:villager")
	_expect(_deck.undo.size() == 2, "two orders, %d to undo" % _deck.undo.size())
	var queue := _town.get_production_queue() as ProductionQueue
	queue.cancel_last()
	await _wait(0.5)
	_expect(_deck.undo.size() == 1, "one was cancelled, %d still to undo" % _deck.undo.size())
	queue.current_progress = queue.current_train_time - 0.01
	await _wait(0.6)
	_expect(_deck.undo.size() == 0, "the Villager is born, yet Undo offers %s" % _deck.undo.newest_label())
	_clear_queues()


## The bar goes with its building, also under a finger that holds a card.
func _test_burning() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	_map.selection_mgr.select_single(barracks)
	await _wait(0.45)
	var food: int = _food()
	var spot: Vector2 = _center(&"building:make_0")
	_touch(0, spot, true)
	await _wait(0.8)
	var bought: int = _queue(barracks).size()
	_expect(bought > 0, "the held card bought nothing")
	barracks.take_damage(barracks.max_hp + 1)
	await _wait(0.5)
	_expect(_deck.bar_name == &"", "the bar of a fallen building stays open")
	_expect(_deck.undo.size() == 0, "a fallen building leaves %d to undo" % _deck.undo.size())
	_expect("Barracks" in _deck.line_shown(), "nobody says that the Barracks fell: %s" % _deck.line_shown())
	_touch(0, spot, false)
	_expect(food - _food() == bought * int(UnitData.get_unit_cost(U.INFANTRY, 0)["food"]), "it went on buying after the building fell")
	# From the Train bar the same finger must not go on, and the card asks for a new Barracks.
	barracks = _building(B.BARRACKS, Vector2i(-9, 6))
	await _open_train()
	spot = _center(&"train:infantry")
	_touch(0, spot, true)
	await _wait(0.6)
	barracks.take_damage(barracks.max_hp + 1)
	await _wait(0.8)
	_expect(_own(B.BARRACKS).is_empty(), "holding Warrior built a new Barracks when the old one fell")
	_touch(0, spot, false)
	await _frames(2)
	_expect(_own(B.BARRACKS).is_empty() and _deck.card(&"train:infantry").plus, "lifting the finger built a Barracks")


func _test_demolish_pays_the_queue() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	_map.selection_mgr.select_single(barracks)
	await _wait(0.45)
	var food: int = _food()
	_tap(&"building:make_0")
	_tap(&"building:make_0")
	_deck.card(&"building:demolish").press(&"confirm")
	await _wait(0.4)
	_expect(_own(B.BARRACKS).is_empty() and _food() == food, "two paid Warriors were lost with it: %d food" % (food - _food()))
	_expect(_deck.bar_name == &"", "its bar stays open")


## A site: a builder can be sent, and Undo of the order closes its bar.
func _test_site() -> void:
	_deck.undo.clear()
	await _open_train()
	_tap(&"train:infantry")
	var site: BuildingBase = _own(B.BARRACKS)[0]
	_map.selection_mgr.select_single(site)
	await _wait(0.45)
	_expect(_deck.card(&"building:cancel").visible and not _deck.card(&"building:make_0").visible, "a site offers the wrong cards")
	for worker: Node2D in _main._player_units[0]:
		if worker is Villager:
			(worker as Villager).command_stop()
	await _wait(0.3)
	_expect(_deck.card(&"building:special").visible and _deck.card(&"building:special").note == "Send", "a site without a builder must offer one")
	_tap(&"building:special")
	await _frames(2)
	_expect(_main._player_units[0].any(func(unit: Node2D) -> bool: return unit is Villager and (unit as Villager).build_target == site), "Send builder sent nobody")
	# First the builder's order is taken back, then the site itself. The pill is
	# deaf for a moment when it comes to stand for something else.
	await _wait(0.45)
	_tap(&"undo:last")
	await _wait(0.45)
	_tap(&"undo:last")
	await _wait(0.5)
	_expect(_own(B.BARRACKS).is_empty(), "Undo left the site: %s" % _deck.undo.newest_label())
	_expect(_deck.bar_name == &"", "the bar of a site that is gone stays open")


## Nobody walks alone to a lost battle.
func _test_lost_army() -> void:
	var meet: RallyMode = _main.rally_mode
	var barracks: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	var army: Array[Node2D] = []
	for index: int in 3:
		army.append(_spawn(U.INFANTRY, _open_place(FAR) + Vector2(index * 30, 0)))
	await _frames(3)
	await _open_train()
	_tap(&"train:meet")
	var recruit: UnitBase = await _born(barracks, U.INFANTRY)
	if recruit == null:
		return
	_expect(recruit.move_target.distance_to(army[0].global_position) < 400.0, "the recruit does not run to the army")
	# It moves on: he follows.
	var ahead: Vector2 = _open_place(FAR + Vector2(-100, 600))
	for unit: Node2D in army:
		unit.global_position = _town.global_position + ahead
	await _wait(0.7)
	_expect(recruit.move_target.distance_to(army[0].global_position) < 400.0, "the army moved on and the recruit runs to where it was")
	for unit: Node2D in army:
		(unit as UnitBase).take_damage(100000.0)
	await _wait(0.8)
	_expect(meet.mode == RallyMode.Mode.TOWN, "the army is dead and Meet still says %s" % _deck.card(&"train:meet").note)
	_expect(recruit.move_target.distance_to(_town.global_position) < RallyMode.HOME_REACH + 200.0, "the recruit walks on alone")


## The flag can also be dropped on the minimap; on another card it changes nothing.
func _test_flag_on_the_minimap() -> void:
	var meet: RallyMode = _main.rally_mode
	await _open_train()
	var from: Vector2 = _center(&"train:meet")
	var box: Rect2 = _deck.geometry["minimap"]
	for target: Vector2 in [_center(&"pad:train"), box.get_center()]:
		_touch(0, from, true)
		_drag(0, from.lerp(target, 0.5), (target - from) * 0.5)
		_drag(0, target, (target - from) * 0.5)
		await _frames(2)
		_touch(0, target, false)
		await _frames(2)
		if target != box.get_center():
			_expect(meet.mode == RallyMode.Mode.TOWN, "a flag dropped on a button moved the meeting place")
	var world: Vector2 = _main.hud.get_minimap_world(box.get_center())
	_expect(world.is_finite() and meet.mode == RallyMode.Mode.HERE and meet.spot.distance_to(world) < 400.0, "the minimap set %s, wanted %s" % [meet.spot, world])


## Out of a tower, a fallow farm, and the Levy of a poor kingdom.
func _test_special_orders() -> void:
	var tower: BuildingBase = _building(B.WATCH_TOWER, Vector2i(6, -9))
	var guard: UnitBase = _spawn(U.ARCHER, Vector2(200, 200))
	_expect(Garrison.enter(tower, guard), "the Archer cannot go inside")
	await _pick(tower)
	_expect(_deck.card(&"building:special").caption == "Out" and _deck.card(&"building:special").note == "1 inside", "the tower offers %s" % _deck.card(&"building:special").caption)
	_tap(&"building:special")
	await _frames(3)
	_expect(Garrison.count(tower) == 0 and guard.is_inside_tree(), "Out let nobody out")
	var farm: BuildingBase = _building(B.FARM, Vector2i(-10, -9))
	# People start with farms that replant themselves as soon as there is wood.
	FarmPlots.set_auto_reseed(0, false)
	farm.farm_fallow = true
	await _pick(farm)
	_expect(_deck.card(&"building:special").caption == "Reseed", "a fallow farm offers %s" % _deck.card(&"building:special").caption)
	_tap(&"building:special")
	await _frames(2)
	_expect(not farm.farm_fallow, "Reseed did nothing")
	while GameManager.get_player_age(0) < 2:
		GameManager.advance_age(0)
	for unit: Variant in _main._player_units[0].duplicate():
		if is_instance_valid(unit) and unit is UnitBase and not unit is Villager:
			_remove([unit] as Array[Node2D])
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	await _pick(barracks)
	_tap(&"building:special")
	_expect(_queue(barracks).is_empty() and "wood" in _deck.line_shown(), "a rich kingdom hears: %s" % _deck.line_shown())
	ResourceManager._player_resources[0] = {"food": 250, "wood": 0, "gold": 0}
	await _wait(0.3)
	_tap(&"building:special")
	_expect(_queue(barracks) == [U.INFANTRY] and _food() == 50, "the Levy did not come: %s" % _deck.line_shown())
	_expect(_deck.undo.newest_label() == "Levy", "the Levy cannot be undone")


func _pick(building: BuildingBase) -> void:
	_map.selection_mgr.select_single(building)
	await _wait(0.45)
