extends "res://tools/test_field_counter.gd"
## Replay the 08:33 wood shortage in a funded, frozen Main scene. Selection,
## GUI contacts, orders, reservations, receipts and refunds are live.
var _queue: ProductionQueue
var _requests := 0


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.hold_shortcuts_enabled = true
	Input.emulate_mouse_from_touch = true
	for profile: Array in [[Vector2i(667, 375), true], [Vector2i(667, 375), false], [Vector2i(844, 390), true]]:
		var phone: Vector2i = profile[0]
		var physical: bool = profile[1]
		for scale: float in [1.0, 1.15]:
			await _prepare(phone)
			_synthetic_notch = scale > 1.0
			GameManager.ui_scale = scale
			get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(get_window().content_scale_size), scale) if physical else scale
			_profile += " scale %.2f %s" % [scale, "physical" if physical else "authored"]
			_queue = _barracks.get_production_queue()
			_queue.set_process(false)
			_requests = 0
			_hud.building_action_requested.connect(func(_b: Node2D, action: String) -> void:
				if action == EmergencyLevy.ACTION:
					_requests += 1)
			await _check_field_levy(scale == 1.0)
			await _check_barracks(physical and phone.x == 667 and scale == 1.0)
			await _tear_down_match()
	_finish("levy_ui")


func _check_field_levy(with_advice: bool) -> void:
	var troop := _troop(WARRIOR, 0, _barracks.global_position + Vector2(130, 0))
	_selection.select_single(troop)
	await _frames(4)
	_lane.clear()
	ResourceManager.initialize_player(0, {"food": 210, "wood": 5, "gold": 334})
	GameManager.game_time = 513.0
	var home: Vector2 = _main.get("_player_town_center").global_position
	_main._show_under_attack_alert("Town Center", home)
	_main._show_under_attack_alert("Villager", home + Vector2(800, 0))
	_hud.show_notification("Under attack", Color.WHITE, 8.0)
	_controller.call("_refresh", true)
	_expect(_lane.current_text() == "Under attack", "attack messages undisturbed")
	_lane.clear()
	for index: int in 3:
		_controller.call("_refresh", true)
	_expect(_lane.current_text().is_empty(), "no unsolicited field offer")
	var camera: Vector2 = _map.camera.position
	var bank := ResourceManager.get_all_resources(0)
	var reserved := GameManager.get_reserved_population(0)
	await _button(_hud.get("_unit_recruit_button"))
	await _frames(4)
	var levy := _overview._field_levy
	var normal: Button = _overview._field_tiles[WARRIOR]
	var targets := _field_targets(_overview._field_tiles)
	var target := levy.get_global_rect()
	var point := target.get_center()
	_check_geometry(_overview._field_recruit, _overview._field_tiles)
	var transform := get_viewport().get_final_transform()
	var tray := _overview._field_recruit.get_global_rect()
	var centers := {}
	var index := 0
	for role: int in targets:
		# beta.14 used four 76px tiles with 4px gaps, starting at x + 4.
		var prior := tray.position + Vector2(42 + 80 * index, 32)
		_expect(targets[role].has_point(prior), "old center still belongs to " + UnitData.get_unit_name(role, 0))
		centers[UnitData.get_unit_name(role, 0)] = (transform * targets[role].get_center()).round()
		index += 1
	centers["Levy"] = (transform * point).round()
	centers["Close"] = (transform * _overview._field_recruit.find_child("CloseFieldRecruit", true, false).get_global_rect().get_center()).round()
	print("LEVY_TARGETS ", _profile, " levy=", transform * target, " centers=", centers)
	_expect(levy.is_visible_in_tree() and not levy.disabled and target.size.x >= 48 and target.size.y >= 48, "ready field Levy")
	_expect(_overview._field_recruit.get_global_rect().encloses(target) and _hud.get_world_safe_rect().encloses(target), "levy inside tray and safe area")
	_expect(levy.get_node("TileName").text == "Levy" and levy.get_node("TileCosts/food/Amount").text == "200" and levy.get_node("TileCosts").is_visible_in_tree(), "readable field Levy price")
	for button: Button in _overview._field_recruit.find_children("*", "Button", true, false):
		_expect(button == levy or not button.get_global_rect().intersects(target), "separate from " + button.name)
		var label := button.get_node_or_null("TileStatus") as Label
		if label != null and label.is_visible_in_tree():
			var font := label.get_theme_font("font")
			_expect(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x <= button.size.x, "unclipped " + label.text)
	if with_advice:
		# A late join at 08:33 establishes a baseline. Only subsequent
		# increases in the private summary count as fresh witnessed losses.
		_summary([[CAVALRY, WARRIOR, 5]])
		await _frames(4)
		_expect(not _overview._field_advice.is_visible_in_tree() and _history.get_summary(0).losses_by_matchup == [[CAVALRY, WARRIOR, 5]], "late join keeps totals without stale advice")
		_summary([[CAVALRY, WARRIOR, 7]])
		await _frames(4)
		_expect(not _overview._field_advice.is_visible_in_tree(), "two fresh counter losses stay quiet")
		_summary([[CAVALRY, WARRIOR, 8]])
		await _frames(4)
		_expect(_overview._field_advice.is_visible_in_tree() and not _overview._field_advice.get_global_rect().intersects(target), "counter advice alongside levy")
		_expect(_overview._field_advice.text == "Warriors beat 8 Chevaliers · Try Archers", "fresh advice shows the exact match total")
	_lane.clear()
	_expect(normal.disabled and normal.is_visible_in_tree(), "normal field price remains blocked")
	await _tap(normal.get_global_rect().get_center())
	await _tap(tray.position + Vector2(42, 32))
	_expect(_requests == 0 and _queue.queue.is_empty(), "normal Warrior never buys a levy")
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, 70), false)
	await _inspect_levy(levy)
	await _contact(point, true)
	_hud.close_secondary_surface()
	_hud.call("_set_secondary_surface", _hud.SecondarySurface.RECRUIT)
	await _frames(4)
	await _contact(point, false)
	_expect(_requests == 0 and ResourceManager.get_all_resources(0) == bank, "canceled, outside and held contacts never buy")
	await _contact(point, true)
	ResourceManager.add_resource(0, "wood", 75)
	await _contact(point, false)
	_expect(_requests == 0 and _queue.queue.is_empty(), "release checks live wood before the next survey")
	_controller.call("_refresh", true)
	await _frames(4)
	_expect(levy.disabled and levy.get_global_rect() == target and _field_targets(_overview._field_tiles) == targets, "wood return never moves prices")
	_expect(not normal.disabled and normal.get_node("TileCosts").is_visible_in_tree(), "normal Warrior available at catalog price")
	await _tap(point)
	_expect(_requests == 0 and _queue.queue.is_empty() and _orders == 0 and _overview._field_recruit.visible, "late tap on disabled Levy cannot buy, dismiss or issue a world order")
	await _contact(point, true)
	ResourceManager.initialize_player(0, bank)
	_controller.call("_refresh", true)
	await _contact(point, false)
	_expect(_requests == 0 and _queue.queue.is_empty(), "press while disabled cannot turn into purchase")
	await _contact(point, true)
	_expect(_requests == 0 and ResourceManager.get_all_resources(0) == bank, "no spending on press")
	await _contact(point, false)
	_controller.call("_refresh")
	await _frames(3)
	_expect(_requests == 1 and _queue.queue == [WARRIOR] and _queue.get_paid_cost(0) == EmergencyLevy.COST, "matching release issues one ordinary Warrior at the advertised price")
	_expect(ResourceManager.get_all_resources(0) == {"food": 10, "wood": 5, "gold": 334} and GameManager.get_reserved_population(0) == reserved + 1, "one 200-food debit and one reservation")
	_expect(_lane.current_text().contains("queued for 200 food"), "confirmed field receipt")
	_expect(_selection.selected == [troop] and _map.camera.position == camera and _overview._field_recruit.visible, "selection, camera and field tray preserved")
	_expect(levy.disabled and levy.get_global_rect() == target and _field_targets(_overview._field_tiles) == targets, "busy field tile stays put")
	_hud.close_secondary_surface()
	await _frames(4)
	var army: Button = _overview.rail.get_node("ArmyButton")
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected == [troop], "first Army tap stays on the field with the sole fighter")
	await _button(army)
	_expect(_overview.panel.visible and _selection.selected == [troop], "second Army tap opens the sheet without changing selection")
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


func _inspect_levy(button: Button) -> void:
	var hold := button.get_meta("hud_hold_control") as HUDHoldControl
	var point := button.get_global_rect().get_center()
	await _contact(point, true)
	await get_tree().create_timer(0.55).timeout
	_expect(hold.has_node("HoldInfo") and "200 food" in hold.get_info().body and "20 wood" in hold.get_info().body, "hold shows price and wood limit")
	await _contact(point, false)
	await _frames(4)


func _check_barracks(replay_shortage: bool) -> void:
	if replay_shortage:
		# The 03:29 phone capture had five live fighters and upgraded infantry.
		for index: int in 4:
			_troop(WARRIOR, 0, _barracks.global_position + Vector2(130, index * 20))
		GameManager.set_modifier(0, UnitData.tier_modifier_key(WARRIOR), 2.0)
		ResourceManager.initialize_player(0, {"food": 730, "wood": 15, "gold": 60})
		_controller.call("_refresh", true)
		_expect(_overview._snapshot.fighters == 5 and UnitData.get_unit_name(WARRIOR, 0) == "Man-at-Arms", "upgraded phone replay with five fighters")
	_selection.select_single(_barracks)
	_lane.clear()
	await _frames(5)
	var row: Control = _hud.get("_train_buttons_container")
	var levy: Button = row.get_node_or_null(_hud._context_action_button_name(EmergencyLevy.ACTION))
	var normal: Button = row.get_node("TrainButton_%d" % WARRIOR)
	_expect(levy != null and levy.is_visible_in_tree() and not levy.disabled, "separate Barracks action")
	if levy == null or not levy.is_visible_in_tree():
		return
	var target := levy.get_global_rect()
	var transform := get_viewport().get_final_transform()
	print("LEVY_BARRACKS ", _profile, " levy=", transform * target, " center=", (transform * target.get_center()).round(), " warrior=", (transform * normal.get_global_rect().get_center()).round())
	var scroll: Control = _hud.get("command_scroll")
	for other: Button in row.find_children("*", "Button", true, false):
		if other.is_visible_in_tree() and other != levy:
			_expect(not other.get_global_rect().intersects(target) and scroll.get_global_rect().encloses(other.get_global_rect()), "Barracks tile clear of " + other.name)
	_expect(scroll.get_global_rect().encloses(target) and _hud.get_world_safe_rect().encloses(target) and not target.intersects(normal.get_global_rect()), "distinct unclipped Barracks tile")
	_expect(levy.get_node("TileName").text == "Levy" and levy.get_node("TileCosts/food/Amount").text == "200" and levy.get_node("TileCosts").is_visible_in_tree(), "readable Levy and price")
	await _tap(normal.get_global_rect().get_center())
	_expect(_requests == 1 and _queue.queue.is_empty(), "Barracks Warrior keeps its catalog price")
	await _inspect_levy(levy)
	_expect(_requests == 1 and _queue.queue.is_empty(), "Barracks hold only inspects")
	await _button(levy)
	_expect(_requests == 2 and _queue.get_paid_cost(0) == EmergencyLevy.COST, "Barracks order uses same price")
	_expect(levy.disabled and levy.get_global_rect() == target, "busy tile stays put")
	if replay_shortage:
		_expect(ResourceManager.get_all_resources(0) == {"food": 530, "wood": 15, "gold": 60}, "phone replay debits food only")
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
	await _check_refund_transition()


func _check_refund_transition() -> void:
	await _button(_hud.get("_queue_navigation_button"))
	await _frames(4)
	var undo: Button = _hud.get("queue_container").get_node("QueueClearLastButton")
	var point := undo.get_global_rect().get_center()
	var bank := ResourceManager.get_all_resources(0)
	await _contact(point, true)
	_expect(_queue.cancel_last() and _queue.enqueue_unit(WARRIOR), "same type and price replacement setup")
	await _contact(point, false)
	_expect(_queue.queue.size() == 2 and ResourceManager.get_all_resources(0) == bank, "held Undo cannot refund a replacement order")
	# A replica advances before the next half-second selection refresh. Model
	# that window with the still-rendered two-entry row and one live receipt.
	var rendered := _queue.get_queue_info()
	_queue.advance(_queue.current_train_time)
	_hud._update_queue_display(rendered)
	await _frames(4)
	var grouped: Button = _hud.get("queue_container").get_node("QueueUnit_%d" % WARRIOR)
	_expect(_queue.queue == [WARRIOR] and _queue.is_training and _hud._last_queue_items.size() == 2, "levy completed before row refresh")
	_expect(not "Refund:" in _hud._refund_information(WARRIOR).body, "stale waiting tile quotes no refund")
	await _button(grouped)
	_expect(_queue.queue == [WARRIOR] and ResourceManager.get_all_resources(0) == bank, "grouped refund cannot cancel active unit or fall through to Clear")
	_expect("Refund: 50 food · 20 wood" in _hud._refund_information(-1).body, "live Undo quote after levy completes")
	await _button(undo)
	_expect(_queue.queue.is_empty() and GameManager.get_reserved_population(0) == 0, "Undo resolves index zero after the levy finishes")
	_expect(ResourceManager.get_resource(0, "food") == int(bank.food) + 50 and ResourceManager.get_resource(0, "wood") == int(bank.wood) + 20, "actual refund matches ordinary quote")
	await _frames(4)  # Allow the two-frame Queue scroll restoration to finish before teardown.
