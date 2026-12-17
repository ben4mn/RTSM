extends "res://tools/test_field_counter.gd"
## Frozen, funded battle. Real ScreenTouch dispatch and wall-clock hold timing.

var _requests: Array[int] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		await _check_repeat()
		await _tear_down_match()
	_finish("field_repeat")


func _wait_msec(duration: int) -> void:
	var end := Time.get_ticks_msec() + duration
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _check_repeat() -> void:
	var queues: Array[ProductionQueue] = []
	for index: int in 2:
		var stable: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.STABLE, 0, _map.world_to_tile(_barracks_position()))
		stable.complete_instantly()
		queues.append(stable.get_production_queue())
	for resource: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(0, resource, 1000)
	var fighter := _troop(WARRIOR, 0, _barracks_position())
	var worker: UnitBase = _main.get("_player_units")[0][0]
	_selection.select_many([worker, fighter])
	_controller.call("_refresh", true)
	var launcher: Button = _hud.get("_unit_recruit_button")
	await _button(launcher)
	var tile: Button = _overview._field_tiles[CAVALRY]
	var point := tile.get_global_rect().get_center()
	var camera: Vector2 = _map.camera.position
	var bank := ResourceManager.get_all_resources(0)
	var reserved := GameManager.get_reserved_population(0)
	_requests.clear()
	_overview.training_requested.connect(func(_producer: Node2D, role: int) -> void: _requests.append(role))
	await _contact(point, true)
	worker.take_damage(10000)
	await _wait_msec(1850)
	var count := _requests.size()
	print("FIELD_REPEAT ", _profile, " before release=", count, " queues=", queues[0].queue.size(), "/", queues[1].queue.size())
	_expect(count >= 3 and count <= 7, "1850 ms contact adds multiple paced orders before release")
	await _contact(point, false)
	await _wait_msec(300)
	print("FIELD_REPEAT ", _profile, " after release=", _requests.size())
	_expect(_requests.size() == count and _requests.count(CAVALRY) == count, "no release purchase or role change")
	_expect(queues[0].queue.count(CAVALRY) == ceili(count / 2.0) and queues[1].queue.count(CAVALRY) == floori(count / 2.0), "each order follows the shortest live queue")
	var cost := UnitData.get_unit_cost(CAVALRY, 0)
	for resource: String in cost:
		_expect(ResourceManager.get_resource(0, resource) == int(bank[resource]) - count * int(cost[resource]), "exact " + resource + " spend")
	_expect(GameManager.get_reserved_population(0) == reserved + count, "one reservation per paid order")
	_expect(_selection.selected == [fighter] and _map.camera.position == camera, "worker loss keeps fighter and camera")
	for queue: ProductionQueue in queues:
		queue.cancel_all()
	_controller.call("_refresh", true)
	_requests.clear()
	await _tap(point)
	_expect(_requests == [CAVALRY] and queues[0].queue == [CAVALRY], "short tap buys once")
	GameManager.hold_shortcuts_enabled = false
	await _contact(point, true)
	await _wait_msec(800)
	_expect(_requests.size() == 1, "shortcuts off waits for release")
	await _contact(point, false)
	_expect(_requests.size() == 2 and queues[1].queue == [CAVALRY], "shortcuts off buys once")
	GameManager.hold_shortcuts_enabled = true
	await _check_interruptions(point, launcher)
	point = tile.get_global_rect().get_center()
	await _check_limits(point, tile, cost)
	await _check_client(point)
	await _check_full_queue()
	await _contact(point, true)
	await _wait_msec(600)
	var paid := _requests.size()
	_selection.select_single(_main.get("_player_units")[0][0])
	await _wait_msec(350)
	await _contact(point, false)
	_expect(paid > 0 and _requests.size() == paid and not _overview._field_recruit.visible, "manual selection stops active repeat")
	_requests.clear()
	_selection.select_single(fighter)
	await _button(launcher)
	point = tile.get_global_rect().get_center()
	await _contact(point, true)
	for queue: ProductionQueue in queues:
		(queue.get_parent() as BuildingBase).take_damage(10000)
	_controller.call("_refresh", true)
	await _wait_msec(550)
	await _contact(point, false)
	_expect(_requests.is_empty() and not _overview._field_build.visible and tile.get_node("PlanProducer").visible, "lost producer cannot turn the press into a build")
	await _tap(point)
	_expect(_overview._field_build.visible and not _main.get("_building_placement").active, "fresh contact still previews Stable")


func _check_interruptions(point: Vector2, launcher: Button) -> void:
	_requests.clear()
	var bank := ResourceManager.get_all_resources(0)
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	var drag := InputEventScreenDrag.new()
	drag.index = _contact_id
	var levy := _overview._field_levy.get_global_rect().get_center()
	drag.position = get_viewport().get_final_transform() * levy
	drag.relative = get_viewport().get_final_transform().basis_xform(levy - point)
	Input.parse_input_event(drag)
	await _wait_msec(550)
	await _contact(levy, false)
	await _contact(point, true)
	get_window().focus_exited.emit()
	await _wait_msec(550)
	await _contact(point, false)
	await _contact(point, true)
	_hud.call("close_secondary_surface")
	await _wait_msec(550)
	await _contact(point, false)
	_expect(_requests.is_empty() and ResourceManager.get_all_resources(0) == bank, "cancel, drag to Levy, focus loss and tray close spend nothing")
	await _button(launcher)


func _check_limits(point: Vector2, tile: Button, cost: Dictionary) -> void:
	var slots := int(GameManager.players[0].population_cap) - GameManager.get_committed_population(0)
	_expect(GameManager.add_population(0, slots), "fill population")
	_controller.call("_refresh", true)
	_expect(tile.disabled, "no free slots")
	await _contact(point, true)
	GameManager.remove_population(0, slots)
	_controller.call("_refresh", true)
	await _wait_msec(800)
	await _contact(point, false)
	_expect(not tile.disabled and _requests.is_empty(), "a disabled press cannot arm when housing opens")
	var saved := ResourceManager.get_resource(0, "food") - int(cost.food)
	ResourceManager.try_spend(0, {"food": saved})
	_controller.call("_refresh", true)
	await _contact(point, true)
	await _wait_msec(850)
	_expect(tile.disabled and _requests == [CAVALRY], "one remaining payment stops repeat")
	ResourceManager.add_resource(0, "food", saved)
	_controller.call("_refresh", true)
	await _wait_msec(350)
	await _contact(point, false)
	_expect(_requests == [CAVALRY], "new income cannot restart an exhausted hold")
	_requests.clear()


func _check_full_queue() -> void:
	GameManager.increase_population_cap(0, 40)
	ResourceManager.add_resource(0, "food", 3000)
	ResourceManager.add_resource(0, "wood", 1500)
	var queue := _barracks.get_production_queue() as ProductionQueue
	for index: int in ProductionQueue.MAX_QUEUE_SIZE - 1:
		_expect(queue.enqueue_unit(WARRIOR), "funded queue setup")
	_controller.call("_refresh", true)
	var warrior: Button = _overview._field_tiles[WARRIOR]
	var target := warrior.get_global_rect().get_center()
	await _contact(target, true)
	await _wait_msec(850)
	await _contact(target, false)
	_expect(_requests == [WARRIOR] and queue.queue.size() == ProductionQueue.MAX_QUEUE_SIZE and warrior.disabled, "final queue slot stops repeat")
	_requests.clear()


func _check_client(point: Vector2) -> void:
	# No socket. A request is not a receipt and cannot drive more requests.
	var bank := ResourceManager.get_all_resources(0)
	NetworkSession.online = true
	_controller.call("_refresh", true)
	await _contact(point, true)
	await _wait_msec(900)
	_expect(_requests.is_empty(), "client waits for release")
	await _contact(point, false)
	_expect(_requests == [CAVALRY] and ResourceManager.get_all_resources(0) == bank, "single unconfirmed request, no local debit")
	NetworkSession.online = false
	_controller.call("_refresh", true)
	_requests.clear()
