extends "res://tools/test_timber_phone.gd"
## Repeat the same physical target with a marching fighter selected.

var _world_presses: Array[Vector2] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	await _replay_sacred_trade()
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		_map.set("_touch_input_detected", true)
		_world_presses.clear()
		_selection.world_gesture_started.connect(func(_id: int, point: Vector2) -> void: _world_presses.append(point))
		_bag = _overview.rail.get_node("EconomyButton")
		_buy = _overview.panel.find_child("BuyTimber", true, false)
		if phone.x == 667:
			GameManager.ui_scale = 1.15
			get_window().content_scale_factor = GameManager.ui_scale
			_synthetic_notch = true
		var fighter := _troop(WARRIOR, 0, _main.get("_player_town_center").global_position)
		_selection.select_single(fighter)
		fighter.command_move(fighter.global_position + Vector2(100, 0))
		_fund(10, 600)
		await _frames(6)
		await _trade_and_repeat(fighter)
		await _tear_down_match()
	_finish("timber_receipt")


func _replay_sacred_trade() -> void:
	var phone := Vector2i(667, 375)
	await _prepare(phone)
	get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(844, 390), 1.0)
	_map.set("_touch_input_detected", true)
	var army: Array[Node2D] = []
	var site: Vector2 = _map.sacred_site.global_position
	for index: int in 8:
		var fighter := _troop(WARRIOR, 0, _barracks.global_position + Vector2(100 + index * 4, 0))
		fighter.command_attack_move(site)
		army.append(fighter)
	_selection.select_many(army)
	_fund(10, 600)
	await _frames(6)
	await _button(_hud.get("_unit_recruit_button"))
	await _button(_overview._economy_button)
	var target := get_viewport().get_final_transform().affine_inverse() * Vector2(519, 103)
	var bounds := _overview._timber_button.get_global_rect()
	_expect(bounds.has_point(target), "recorded contact lies on Buy wood at phone scale")
	var speed := GameManager.game_speed
	GameManager.game_speed = 1.5
	var repeat_at := Time.get_ticks_msec() + 445
	await _tap(target)
	while Time.get_ticks_msec() < repeat_at:
		await get_tree().process_frame
	_check_receipt(bounds)
	await _tap(target)
	GameManager.game_speed = speed
	_expect(_orders == 0 and _selection.selected == army, "the second tap leaves all eight selected without a field order")
	for fighter: UnitBase in army:
		_expect(fighter.attack_move and fighter.move_target == site, "each fighter keeps marching to Sacred")
	_expect(ResourceManager.get_resource(0, "wood") == 90 and ResourceManager.get_resource(0, "gold") == 400, "one trade from Recruit")
	await _tear_down_match()


func _trade_and_repeat(fighter: UnitBase) -> void:
	await _button(_bag)
	var receipt := _overview._timber_receipt
	var bounds := _buy.get_global_rect()
	var point := bounds.get_center()
	var camera: Vector2 = _map.camera.position
	var revision: int = _map.get_camera_interaction_revision()
	var destination := fighter.move_target
	var before := ResourceManager.get_all_resources(0)
	await _contact(point, true)
	await _contact(point, false, true)
	_expect(not receipt.visible and _overview.panel.visible and ResourceManager.get_all_resources(0) == before, "cancellation leaves the trade open and unpaid")
	await _tap(point)
	var paid := ResourceManager.get_all_resources(0)
	_expect(paid == {"food": before.food, "wood": 90, "gold": 400}, "one ordinary trade")
	_expect(_hud.get_secondary_surface_name() == "none" and _lane.is_showing("Bought 80 wood for 200 gold"), "field confirmation remains visible")
	_expect(receipt.text == "Paid 200 gold\n+80 wood", "paid receipt names both amounts")
	_check_receipt(bounds)
	await _tap(point)
	await _tap(bounds.position + Vector2(4, 4))
	await _contact(point, true)
	await _contact(point + Vector2(0, 70), false, true)
	await _contact(point, true)
	await get_tree().create_timer(StrategyOverview.TIMBER_RECEIPT_SECONDS + 0.1, true, false, true).timeout
	await _contact(point, false)
	_expect(not receipt.visible and not _overview.get_visible_bounds().has(bounds), "receipt and its blocker expire together")
	_expect(_world_presses.is_empty() and _orders == 0, "repeats and release after expiry never reach world orders")
	_expect(_selection.selected == [fighter] and fighter.move_target == destination, "marching order and selection survive")
	_expect(_map.camera.position.is_equal_approx(camera) and revision == _map.get_camera_interaction_revision(), "no camera gestures")
	_expect(ResourceManager.get_all_resources(0) == paid, "no duplicate payment")
	await _contact(point, true)
	_expect(_world_presses.size() == 1, "the same location accepts a fresh field gesture after expiry")
	await _contact(point, false, true)
	await _button(_bag)
	await _button(_buy)
	_expect(ResourceManager.get_resource(0, "wood") == 170 and ResourceManager.get_resource(0, "gold") == 200, "fresh purchase works")
	await _button(_bag)
	_expect(not receipt.visible and _buy.is_visible_in_tree(), "reopening Workers retires the old receipt")
	# Exercise request presentation alone without a socket or a fake approval.
	bounds = _buy.get_global_rect()
	_overview.show_timber_receipt(true)
	_hud.close_secondary_surface()
	await _frames(4)
	_expect(receipt.text == "Requested\n80 wood\nfor 200 gold", "pending request makes no payment claim")
	_check_receipt(bounds)
	await _tap(bounds.get_center())
	_expect(_world_presses.size() == 1 and ResourceManager.get_resource(0, "gold") == 200, "request receipt is inert")
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	await _frames(4)
	_expect(not receipt.visible, "pause clears the receipt")
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)


func _check_receipt(bounds: Rect2) -> void:
	var receipt := _overview._timber_receipt
	_expect(receipt.is_visible_in_tree() and receipt.get_global_rect() == bounds, "receipt fills the old price target")
	_expect(_hud.get_world_safe_rect().encloses(bounds) and _hud.get_world_occlusion_rects().has(bounds), "receipt owns only visible safe bounds")
	_expect(receipt.get_line_count() == receipt.get_visible_line_count(), "full receipt fits")
