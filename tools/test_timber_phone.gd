extends "res://tools/test_field_counter.gd"
## Engine ScreenTouch dispatch over a frozen, funded skirmish. No socket or
## real server is used for the disconnected-client check.

var _buy: Button
var _bag: Button


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		# GUI contacts never reach GameMap's first world touch. Disable
		# desktop edge scrolling while the headless pointer is parked.
		_map.set("_touch_input_detected", true)
		_buy = _overview.panel.find_child("BuyTimber", true, false)
		_bag = _overview.rail.get_node("EconomyButton")
		var fighter := _troop(WARRIOR, 0, _main.get("_player_town_center").global_position)
		_selection.select_single(fighter)
		_fund(10, 826)
		await _frames(4)
		await _check_shortage()
		await _check_layout_and_blockers()
		if phone.x == 667:
			# Exercise the narrower logical design size as well as the standard
			# 844-wide, expanded design rendered to the small phone.
			get_window().content_scale_size = phone
			await _frames(6)
			var tile := _buy.get_global_rect()
			_expect(_hud.get_world_safe_rect().encloses(tile) and not _overview.work_chip.get_global_rect().intersects(tile), "narrow logical safe area at 1.15x")
		# The live HUD recomputes the platform safe area after feedback.
		# Stop injecting the synthetic notch before the live payment journey.
		_synthetic_notch = false
		_hud.call("_apply_mobile_layout_for_current_viewport")
		await _frames(6)
		var camera: Vector2 = _map.camera.position
		var revision: int = _map.get_camera_interaction_revision()
		await _check_contacts()
		await _check_trade()
		_expect(_selection.selected == [fighter], "contacts preserve selection")
		_expect(camera.is_equal_approx(_map.camera.position) and revision == _map.get_camera_interaction_revision(), "camera changed from %s to %s" % [camera, _map.camera.position])
		_expect(_barracks.get_production_queue().queue.is_empty(), "no recruit leaked through Workers")
		await _tear_down_match()
	_finish("timber_phone")


func _fund(wood: int, gold: int) -> void:
	for key: String in ["wood", "gold"]:
		var target := wood if key == "wood" else gold
		ResourceManager.add_resource(0, key, target - ResourceManager.get_resource(0, key))
	_controller.call("_refresh", true)


func _check_shortage() -> void:
	var before := ResourceManager.get_all_resources(0)
	_expect(_bag.text == "Buy wood" and _bag.icon == CommandIcons.get_icon("economy"), "low wood keeps the bag with a cue")
	_expect(_bag.size == Vector2(48, 48), "cue does not enlarge the rail")
	await _button(_hud.get("_unit_recruit_button"))
	await _tap(_overview._field_tiles[UnitData.UnitType.SIEGE].get_global_rect().get_center())
	var offer := _overview._field_build
	_expect(offer.is_visible_in_tree() and offer.disabled and offer.text.contains("190 more wood · Buy in Workers"), "Workshop shortage points to Workers")
	_expect(_hud.get_world_safe_rect().encloses(offer.get_global_rect()), "shortage fits in the safe area")
	await _button(_bag)
	_expect(_buy.is_visible_in_tree() and _buy.icon != null, "one contact opens the exchange from the field")
	await _button(_overview._production_tab)
	_expect(not _buy.is_visible_in_tree(), "no purchase on Train")
	await _button(_bag)
	_expect(ResourceManager.get_all_resources(0) == before, "browsing prices makes no purchase")
	_fund(120, 945)
	await _button(_hud.get("_unit_recruit_button"))
	await _tap(_overview._field_tiles[UnitData.UnitType.SIEGE].get_global_rect().get_center())
	_expect(offer.text.contains("80 more wood · Buy in Workers") and _bag.text == "Buy wood", "Workshop shortage also works above 80 wood")
	await _button(_bag)
	_expect(_buy.is_visible_in_tree() and ResourceManager.get_resource(0, "wood") == 120, "cue goes directly to Workers even after Train")
	_fund(10, 826)


func _check_layout_and_blockers() -> void:
	for scale: float in [1.0, 1.075, 1.15]:
		for notch: bool in [false, true]:
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			_synthetic_notch = notch
			await _frames(6)
			var bounds := _buy.get_global_rect()
			var targets := _worker_rects()
			_expect(_overview.get_visible_bounds().has(bounds), "trade owns its HUD bounds")
			_expect(_hud.get_world_safe_rect().encloses(bounds) and bounds.size == Vector2(96, 66), "safe fixed price target " + str(bounds))
			for obstacle: Rect2 in _hud.get_world_occlusion_rects():
				_expect(obstacle.is_equal_approx(bounds) or not obstacle.intersects(bounds), "exchange overlaps " + str(obstacle))
			# Saved groups, Work and idle chips can reappear at any time.
			for chip: Control in [_overview.work_chip, _overview.idle_chip]:
				_expect(not bounds.intersects(chip.get_global_rect()), "reserved chip slot overlaps the exchange")
			var snapshot := _overview._snapshot.duplicate(true)
			snapshot.groups = {1: 1, 2: 1, 3: 1}
			snapshot.has_trade = true
			_overview.update_snapshot(snapshot)
			await _frames(3)
			_expect(_buy.get_global_rect() == bounds and not _overview.group_chips.get_global_rect().intersects(bounds), "Trade and groups have separate slots")
			_expect(_buy.text.contains("Buy 80 wood") and _buy.text.contains("200 gold"), "quantity and cost stay visible")
			GameManager.players[0].age = 1
			_controller.call("_refresh", true)
			await _frames(2)
			_expect(_buy.get_global_rect() == bounds and _buy.disabled and _buy.text.contains("Feudal") and _buy.accessibility_name.contains("Need Feudal Age"), "visible age lock")
			await _tap(bounds.get_center())
			GameManager.players[0].age = 2
			_fund(10, 199)
			await _frames(2)
			_expect(_buy.get_global_rect() == bounds and _buy.disabled and _buy.text.contains("1 gold short") and _buy.text.contains("200 gold"), "exact gold shortfall and price")
			await _tap(bounds.get_center())
			_expect(ResourceManager.get_resource(0, "wood") == 10 and _overview.panel.visible, "blocked contacts stay on the sheet")
			_fund(10, 826)
			await _frames(3)
			_expect(not _buy.disabled and _worker_rects() == targets, "live eligibility never moves a target")
			print("TIMBER_PHONE ", _profile, " scale=", scale, " notch=", notch, " exchange=", bounds, " sheet=", _overview.panel.get_global_rect())


func _worker_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for button: Button in [_buy, _bag, _overview._workers_tab, _overview._production_tab, _overview._farm_button,
			_overview._source_buttons.wood, _overview._destination_buttons.wood, _overview._build_camp_button, _overview._research_button]:
		result.append(button.get_global_rect())
	return result


func _check_contacts() -> void:
	var point := _buy.get_global_rect().get_center()
	var before := ResourceManager.get_all_resources(0)
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, 58), false)
	await _contact(point, true)
	await get_tree().create_timer(0.6).timeout
	await _contact(point, false)
	_expect(ResourceManager.get_all_resources(0) == before and _overview.panel.visible, "cancel, drag and hold spend nothing")
	await _contact(point, true)
	var first := _contact_id
	await _contact(_overview._production_tab.get_global_rect().get_center(), true)
	await _contact(_overview._production_tab.get_global_rect().get_center(), false)
	_contact_id = first
	await _contact(point, false)
	_expect(ResourceManager.get_all_resources(0) == before and _buy.is_visible_in_tree(), "second finger cancels both contacts")
	await _contact(point, true)
	ResourceManager.try_spend(0, {"gold": 627})
	await _contact(point, false)
	_expect(ResourceManager.get_resource(0, "gold") == 199 and ResourceManager.get_resource(0, "wood") == 10, "live preflight before the next snapshot")
	_fund(10, 826)
	await _contact(point, true)
	_overview._set_production_page(true)
	_overview._set_production_page(false)
	await _contact(point, false)
	await _contact(point, true)
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	await _contact(point, false)
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	_expect(ResourceManager.get_all_resources(0) == before and not _buy.is_visible_in_tree(), "switching page or pausing invalidates a touch")
	await _button(_bag)
	NetworkSession.online = true
	NetworkSession.player_slot = 1
	NetworkSession.state = "playing"
	await _button(_buy)
	_expect(_overview.panel.visible and _overview._feedback.text.contains("Connection unavailable"), "failed send gives feedback on the open sheet")
	_expect(ResourceManager.get_all_resources(0) == before and not _lane.is_showing("Bought 80 wood for 200 gold"), "seat one cannot spend or confirm locally")
	NetworkSession.online = false
	NetworkSession.player_slot = 0
	NetworkSession.state = "idle"
	await _button(_bag)


func _check_trade() -> void:
	var before := ResourceManager.get_all_resources(0)
	var other := ResourceManager.get_all_resources(1)
	await _button(_bag)
	_expect(ResourceManager.get_all_resources(0) == before and _buy.is_visible_in_tree(), "first tap is free")
	var point := _buy.get_global_rect().get_center()
	await _contact(point, true)
	_expect(ResourceManager.get_all_resources(0) == before, "do not pay on press")
	await _contact(point, false)
	await _contact(point, false)
	_expect(ResourceManager.get_all_resources(0) == {"food": before.food, "wood": 90, "gold": 626}, "one receipt per contact, including duplicate release")
	_expect(ResourceManager.get_all_resources(1) == other, "opponent unchanged")
	_expect(_hud.get_secondary_surface_name() == "none" and _lane.is_showing("Bought 80 wood for 200 gold"), "close Workers to show confirmation")
	_expect(_bag.text.is_empty() and _bag.icon == CommandIcons.get_icon("economy"), "supply restored clears the cue")
