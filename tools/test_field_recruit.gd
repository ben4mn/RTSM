extends "res://tools/test_recruit_stability.gd"
## A paid sub-group reinforcement journey. A second foundation is injected to
## test same-type routing with the otherwise unchanged starting bank.

const WARRIOR := UnitData.UnitType.INFANTRY


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		await _check_field()
		await _tear_down_match()
	_finish("field_recruit")


func _check_field() -> void:
	var launcher: Button = _hud.get("_unit_recruit_button")
	_expect(launcher != null, "fighter dock must offer Recruit")
	if launcher == null:
		return
	var worker: UnitBase = _main.get("_player_units")[0][0]
	_selection.select_single(worker)
	await _frames(4)
	_expect(not launcher.is_visible_in_tree(), "worker has no Recruit shortcut")
	var first := _barracks.get_production_queue() as ProductionQueue
	for index: int in 2:
		_main.call("_on_train_unit_requested", _barracks, WARRIOR)
		_expect(first.queue == [WARRIOR], "paid field fighter setup")
		first.advance(first.current_train_time)
		_main.get("_player_units")[0].back().set_process(false)
	var fighter: UnitBase = _main.get("_player_units")[0].back()
	var spare: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.BARRACKS, 0, _map.world_to_tile(_barracks_position()))
	spare.start_construction()
	var second := spare.get_production_queue() as ProductionQueue
	_selection.select_single(fighter)
	_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	fighter.command_move(fighter.global_position + Vector2(100, 0))
	var destination: Vector2 = fighter.move_target
	_controller.call("_refresh", true)
	await _frames(5)
	var camera: Vector2 = _map.get("camera").position
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var population: int = GameManager.get_committed_population(0)
	await _button(launcher)
	await _frames(4)
	var tray: PanelContainer = _overview.get("_field_recruit")
	var tiles: Dictionary = _overview.get("_field_tiles")
	_expect(tray != null and tray.is_visible_in_tree() and not _overview.panel.visible and tiles.size() == 4, "open compact four-slot tray")
	if tray == null or tiles.size() != 4:
		return
	var warrior: Button = tiles[WARRIOR]
	var archer: Button = tiles[UnitData.UnitType.ARCHER]
	_expect(archer.disabled and archer.get_node("TileStatus").visible, "unbuilt range explained in place")
	_expect(warrior.get_node("TileCosts/food/Amount").text == "50" and warrior.get_node("TileCosts/wood/Amount").text == "20", "actual Warrior prices")
	_check_geometry(tray, tiles)
	var target := warrior.get_global_rect()
	await _button(warrior)
	_expect(first.queue == [WARRIOR] and second.queue.is_empty(), "one extra paid Warrior in the active building")
	_expect(ResourceManager.get_resource(0, "food") == int(bank.food) - 50 and ResourceManager.get_resource(0, "wood") == int(bank.wood) - 20 and GameManager.get_committed_population(0) == population + 1, "exact spend and population reservation")
	var badge: Label = warrior.get_node("CommandIconBadge")
	_expect(badge.is_visible_in_tree() and badge.text == "1" and target.encloses(badge.get_global_rect()), "paid count visible immediately")
	spare.complete_instantly()
	_controller.call("_refresh", true)
	await _frames(4)
	_expect(warrior.get_global_rect() == target, "second producer leaves targets fixed")
	await _tap(target.get_center())
	_expect(first.queue == [WARRIOR] and second.queue == [WARRIOR], "shortest active queue gets the next order")
	_expect(badge.is_visible_in_tree() and badge.text == "2" and warrior.get_node("TileStatus").visible, "both paid and now blocked")
	var spent := ResourceManager.get_all_resources(0).duplicate()
	await _tap(target.get_center())
	await _tap(archer.get_global_rect().get_center())
	_expect(ResourceManager.get_all_resources(0) == spent and first.queue.size() + second.queue.size() == 2, "blocked and unavailable contacts never spend")
	first.cancel_last()
	second.cancel_last()
	_controller.call("_refresh", true)
	await _frames(4)
	_expect(not warrior.disabled and warrior.get_node("TileCosts").visible, "refunded slots become available")
	await _tap(target.get_center())
	_expect(first.queue == [WARRIOR] and second.queue.is_empty(), "stable first producer on equal queue lengths")
	_expect(_selection.selected == [fighter] and fighter.move_target == destination and _map.get("camera").position == camera, "subgroup, marching order and camera untouched")
	_expect(not _barracks.has_custom_rally_point() and not spare.has_custom_rally_point(), "no automatic rally")
	_expect(_orders == 0, "no world order during any purchase")
	await _button(_hud.get("_unit_more_button"))
	_expect(not tray.is_visible_in_tree() and _hud.call("get_secondary_surface_name") == "more", "More replaces Recruit")
	await _button(launcher)
	_expect(tray.is_visible_in_tree() and not _hud.get("_advanced_command_panel").visible, "Recruit replaces More")
	var ground: Vector2 = _empty_ground(worker)
	_expect(ground != Vector2.ZERO, "walkable target")
	await _tap(ground)
	_expect(not tray.is_visible_in_tree() and _orders == 1, "first admitted ground tap still orders the army")
	_orders = 0
	_selection.select_single(fighter)
	await _frames(3)
	await _button(launcher)
	_selection.select_many([fighter, worker])
	await _frames(5)
	var roster: Control = _hud.get("_selection_type_chips")
	_expect(roster != null and roster.is_visible_in_tree(), "mixed-group roster visible")
	await _button(launcher)
	await _frames(4)
	_expect(roster != null and roster.is_visible_in_tree() and not roster.get_global_rect().intersects(tray.get_global_rect()), "roster available beside the field tray")
	_check_geometry(tray, tiles)
	target = warrior.get_global_rect()
	_barracks.take_damage(10000)
	spare.take_damage(10000)
	var after_loss := ResourceManager.get_all_resources(0).duplicate()
	await _tap(target.get_center())
	_expect(ResourceManager.get_all_resources(0) == after_loss and warrior.disabled, "stale tap cannot train at a destroyed producer")
	_controller.call("_refresh", true)
	await _frames(4)
	_expect(warrior.get_global_rect() == target and warrior.get_node("TileStatus").text.contains("Barracks"), "lost producers leave a stable rebuild hint")
	_selection.select_single(worker)
	await _frames(3)
	_expect(not tray.is_visible_in_tree() and not launcher.is_visible_in_tree(), "selection change closes tray and revokes shortcut")
	await _check_scout_switch(fighter, launcher, tray)


func _check_scout_switch(fighter: UnitBase, launcher: Button, tray: PanelContainer) -> void:
	var tc: BuildingBase = _main.get("_player_buildings")[0][0]
	var queue := tc.get_production_queue() as ProductionQueue
	_main.call("_on_train_unit_requested", tc, UnitData.UnitType.SCOUT)
	_expect(queue.queue == [UnitData.UnitType.SCOUT], "switch fixture uses a paid Scout")
	queue.advance(queue.current_train_time)
	var scout: UnitBase = _main.get("_player_units")[0].back()
	scout.set_process(false)
	var commands: HBoxContainer = _hud.get("_unit_command_container")
	var more: Button = _hud.get("_unit_more_button")
	var clear: Button = _hud.get("_unit_clear_button")
	_selection.select_single(fighter)
	await _frames(6)
	var more_rect := more.get_global_rect()
	var clear_rect := clear.get_global_rect()
	_contact_id += 1
	var contact := InputEventScreenTouch.new()
	contact.index = _contact_id
	contact.position = get_viewport().get_final_transform() * launcher.get_global_rect().get_center()
	contact.pressed = true
	Input.parse_input_event(contact)
	await _frames(2)
	_selection.select_single(scout)
	await _frames(6)
	_expect(commands.get_children() == [more, clear], "Scout rail has only More and Clear")
	_expect(not launcher.is_visible_in_tree() and launcher.is_inside_tree() and launcher.disabled, "unavailable shortcut remains safely owned")
	_expect(more.get_global_rect() == more_rect and clear.get_global_rect() == clear_rect, "More and Clear stay put on Scout")
	_selection.select_single(fighter)
	await _frames(6)
	contact.pressed = false
	Input.parse_input_event(contact)
	await _frames(4)
	_expect(not tray.is_visible_in_tree(), "a press interrupted by a selection change cannot open Recruit on release")
	_expect(commands.get_children() == [launcher, more, clear] and launcher.is_visible_in_tree(), "fighter restores the same shortcut once")
	_expect(more.get_global_rect() == more_rect and clear.get_global_rect() == clear_rect, "More and Clear stay put on fighter")
	await _button(launcher)
	_expect(tray.is_visible_in_tree(), "first tap reopens the tray after selection switch")
	await _button(launcher)
	_expect(not tray.is_visible_in_tree(), "one toggle callback per tap")


func _check_geometry(tray: PanelContainer, tiles: Dictionary) -> void:
	var bounds := tray.get_global_rect()
	var safe: Rect2 = _hud.call("get_world_safe_rect")
	_expect(safe.encloses(bounds), "tray within safe area")
	for control: Control in [_hud.get("selection_panel"), _hud.get("minimap_bg"), _overview.rail]:
		_expect(not bounds.intersects(control.get_global_rect()), "tray clear of " + str(control.name))
	var previous := Rect2()
	for button: Button in tiles.values():
		var target := button.get_global_rect()
		_expect(bounds.encloses(target) and not target.intersects(previous) and target.size.x >= 48 and target.size.y >= 48, "safe distinct unit targets")
		_expect(button.get_node("TileCosts").get_combined_minimum_size().x <= target.size.x, "costs fit")
		previous = target
	print("FIELD_RECRUIT_GEOMETRY ", _profile, " tray=", bounds, " dock=", _hud.get("selection_panel").get_global_rect())
