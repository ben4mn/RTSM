extends "res://tools/test_field_counter.gd"
## Replay the 08:33 wood shortage in a funded, frozen Main scene. Selection,
## GUI contacts, orders, reservations, receipts and refunds are live.
const OFFER := "Levy Warrior · 200 food · Tap to train"
var _queue: ProductionQueue
var _requests := 0


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for scale: float in [1.0, 1.15]:
			await _prepare(phone)
			_synthetic_notch = scale > 1.0
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			_profile += " scale %.2f" % scale
			_queue = _barracks.get_production_queue()
			_queue.set_process(false)
			_requests = 0
			_hud.building_action_requested.connect(func(_b: Node2D, action: String) -> void:
				if action == EmergencyLevy.ACTION:
					_requests += 1)
			await _check_field_offer(scale == 1.0)
			await _check_barracks()
			await _tear_down_match()
	_finish("levy_ui")


func _check_field_offer(open_tray: bool) -> void:
	var troops: Array[Node2D] = []
	if open_tray:
		troops.append(_troop(WARRIOR, 0, _barracks.global_position + Vector2(130, 0)))
		_selection.select_many(troops)
		await _frames(4)
		await _button(_hud.get("_unit_recruit_button"))
	else:
		_selection.deselect_all()
	_lane.clear()
	ResourceManager.initialize_player(0, {"food": 210, "wood": 5, "gold": 334})
	GameManager.game_time = 513.0
	var home: Vector2 = _main.get("_player_town_center").global_position
	_main._show_under_attack_alert("Town Center", home)
	_main._show_under_attack_alert("Villager", home + Vector2(800, 0))
	_hud.show_notification("Under attack", Color.WHITE, 8.0)
	_controller.call("_refresh", true)
	_expect(_lane.current_text() == "Under attack", "offer yields to active messages")
	if open_tray:
		_summary([[CAVALRY, WARRIOR, 8]])
		_expect(_overview._field_advice.is_visible_in_tree(), "counter advice active beside the raid controls")
	var camera: Vector2 = _map.camera.position
	var bank := ResourceManager.get_all_resources(0)
	var reserved := GameManager.get_reserved_population(0)
	_lane.dismiss("Under attack")
	_controller.call("_refresh", true)
	await _frames(3)
	var pill := _counter_pill(OFFER, true)
	if pill == null:
		return
	var point := pill.get_global_rect().get_center()
	print("LEVY_OFFER ", _profile, " safe=", _hud.get_world_safe_rect(), " button=", pill.get_global_rect(), " tray=", open_tray)
	await _contact(point, true)
	await get_tree().create_timer(0.6).timeout
	await _contact(point, false)
	_expect(_requests == 0 and ResourceManager.get_all_resources(0) == bank, "press during arrival stays inert after settling")
	await get_tree().create_timer(0.4).timeout
	_controller.call("_refresh", true)
	await _frames(4)
	await get_tree().create_timer(0.55).timeout
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, 70), false)
	_expect(_requests == 0 and _lane.current_text() == OFFER, "cancelled and outside releases keep the offer")
	if open_tray:
		var normal: Button = _overview._field_tiles[WARRIOR]
		_expect(normal.disabled and normal.is_visible_in_tree(), "normal field price remains blocked")
		await _tap(normal.get_global_rect().get_center())
		_expect(_requests == 0 and _queue.queue.is_empty(), "normal Warrior never buys a levy")
	await _contact(point, true)
	ResourceManager.add_resource(0, "wood", 5)
	await _contact(point, false)
	_expect(_requests == 0 and _queue.queue.is_empty(), "release checks live wood before the next survey")
	ResourceManager.initialize_player(0, bank)
	_controller.call("_refresh", true)
	await _frames(4)
	await get_tree().create_timer(0.55).timeout
	await _contact(point, true)
	_expect(_requests == 0 and ResourceManager.get_all_resources(0) == bank, "no spending on press")
	await _contact(point, false)
	_controller.call("_refresh")
	await _frames(3)
	_expect(_requests == 1 and _queue.queue == [WARRIOR] and _queue.get_paid_cost(0) == EmergencyLevy.COST, "matching release issues one ordinary Warrior at the advertised price")
	_expect(ResourceManager.get_all_resources(0) == {"food": 10, "wood": 5, "gold": 334} and GameManager.get_reserved_population(0) == reserved + 1, "one 200-food debit and one reservation")
	_expect(_lane.current_text().contains("queued for 200 food"), "confirmed field receipt")
	_expect(_selection.selected == troops and _map.camera.position == camera and (_overview._field_recruit != null and _overview._field_recruit.visible) == open_tray, "selection, camera and field tray preserved")
	_hud.close_secondary_surface()
	await _frames(4)
	await _button(_overview.rail.get_node("ArmyButton"))
	if not _overview._army_recruit_page:
		await _button(_overview._recruit_tab)
	await _frames(4)
	var row: Dictionary = _overview._producer_rows[_barracks.get_instance_id()]
	_expect(row.paid.is_visible_in_tree() and "Paid 200 food" in row.paid.text, "Army shows the actual levy receipt")
	await _button(row.queue_toggle)
	await _button(row.undo)
	_expect(_queue.queue.is_empty() and ResourceManager.get_all_resources(0) == bank and GameManager.get_reserved_population(0) == reserved, "refund releases exactly the amount paid")
	_expect(row.paid.text == "Refunded 200 food", "no catalog-cost refund shown")
	_hud.close_secondary_surface()
	await _frames(4)


func _check_barracks() -> void:
	_selection.select_single(_barracks)
	_lane.clear()
	await _frames(5)
	var row: Control = _hud.get("_train_buttons_container")
	var levy: Button = row.get_node_or_null(_hud._context_action_button_name(EmergencyLevy.ACTION))
	var normal: Button = row.get_node("TrainButton_%d" % WARRIOR)
	_expect(levy != null and levy.is_visible_in_tree() and not levy.disabled, "separate Barracks action")
	if levy == null:
		return
	var target := levy.get_global_rect()
	var scroll: Control = _hud.get("command_scroll")
	_expect(scroll.get_global_rect().encloses(target) and _hud.get_world_safe_rect().encloses(target) and not target.intersects(normal.get_global_rect()), "distinct unclipped Barracks tile")
	_expect(levy.get_node("TileName").text == "Levy" and levy.get_node("TileCosts/food/Amount").text == "200" and levy.get_node("TileCosts").is_visible_in_tree(), "readable Levy and price")
	await _tap(normal.get_global_rect().get_center())
	_expect(_requests == 1 and _queue.queue.is_empty(), "Barracks Warrior keeps its catalog price")
	await _button(levy)
	_expect(_requests == 2 and _queue.get_paid_cost(0) == EmergencyLevy.COST, "Barracks order uses same price")
	_expect(levy.disabled and levy.get_global_rect() == target, "busy tile stays put")
	_expect("Refund: 200 food" in _hud._refund_information(-1).body, "Undo quotes the levy")
	ResourceManager.add_resource(0, "food", 50)
	ResourceManager.add_resource(0, "wood", 20)
	_main._on_selection_changed(_selection.selected)
	await _frames(4)
	await _button(normal)
	_expect(_queue.queue == [WARRIOR, WARRIOR], "ordinary Warrior can queue after a levy")
	for choice: int in [-1, WARRIOR]:
		_expect("Refund: 50 food · 20 wood" in _hud._refund_information(choice).body, "waiting slot uses its ordinary receipt")
	_expect("Refund: 250 food · 20 wood" in _hud._refund_information(-2).body, "Clear sums the two different receipts")
	_controller.call("_refresh", true)
	_expect(_overview._snapshot.economy_facts.refund_food == 250, "worker recovery counts actual refundable food")
