extends "res://tools/test_recruit_stability.gd"
## A paid sub-group reinforcement journey with a second foundation and the
## normal starting bank, followed by a separate funded midgame casualty test.

const WARRIOR := UnitData.UnitType.INFANTRY
const CAVALRY := UnitData.UnitType.CAVALRY


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		await _check_field()
		await _tear_down_match()
		await _set_up_match(phone)
		await _check_reserved_space_info()
		await _check_losses(7 if phone.x == 667 else 13)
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


## Fill all but two slots and buy both. The next order is blocked, but
## the two Warriors already training do not need to be refunded.
func _check_reserved_space_info() -> void:
	var extra := int(GameManager.players[0].population_cap) - GameManager.get_committed_population(0) - 2
	_expect(GameManager.add_population(0, extra), "reserve room for two orders")
	var queue := _barracks.get_production_queue() as ProductionQueue
	for index: int in 2:
		_main.call("_on_train_unit_requested", _barracks, WARRIOR)
	_controller.call("_refresh")
	var army: Button = _overview.rail.get_node("ArmyButton")
	await _button(army)
	await _button(_overview._info_button)
	var detail := _visible_detail_text(_overview)
	_expect(detail.contains("Next order: Full · queued units reserve space") and not detail.contains("refund"), "Info explains reserved space without telling the player to refund")
	_expect(queue.queue == [WARRIOR, WARRIOR] and detail.contains("Warrior ×2"), "Info keeps both paid Warriors in view")
	await _button(army)
	GameManager.remove_population(0, extra)


## Stage a funded midgame fight. Every tap still pays the normal queue price.
func _check_losses(count: int) -> void:
	GameManager.increase_population_cap(0, 40)
	for resource: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(0, resource, 1000)
	var stable: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.STABLE, 0, _map.world_to_tile(_barracks_position()))
	stable.complete_instantly()
	var queue := stable.get_production_queue() as ProductionQueue
	var troops: Array[Node2D] = []
	for index: int in count:
		var unit: UnitBase = _main.call("_spawn_unit", UnitData.UnitType.ARCHER if index == 0 else WARRIOR, 0, _barracks_position())
		unit.set_process(false)
		troops.append(unit)
	_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_selection.select_many(troops)
	_controller.call("_refresh", true)
	var launcher: Button = _hud.get("_unit_recruit_button")
	await _button(launcher)
	await _frames(4)
	var tray: PanelContainer = _overview.get("_field_recruit")
	var tiles: Dictionary = _overview.get("_field_tiles")
	if tray == null:
		_expect(false, "field tray opens for battle")
		return
	var targets := _field_targets(tiles)
	var point: Vector2 = targets[CAVALRY].get_center()
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var cost := UnitData.get_unit_cost(CAVALRY, 0)
	var reserved := GameManager.get_reserved_population(0)
	# Losing the only Archer removes the roster. Replay the original physical
	# target, never the button's new position after a layout pass.
	troops.pop_front().take_damage(10000)
	await _frames(5)
	_expect(_selection.selected == troops and troops.size() == count - 1, "casualty pruned by live selection manager")
	_expect(tray.is_visible_in_tree() and _field_targets(tiles) == targets, "stable tray after %d to %d fighters" % [count, count - 1])
	for index: int in 4:
		await _tap(point)
	_expect(queue.queue.count(CAVALRY) == 4 and _orders == 0, "four paid cavalry contacts after casualty, world orders=%d" % _orders)
	# Another death while the fifth finger is down, then a sixth order.
	await _touch_during_loss(point, troops.pop_back())
	await _tap(point)
	_expect(queue.queue.count(CAVALRY) == 6 and GameManager.get_reserved_population(0) == reserved + 6, "six exact cavalry reservations across two losses")
	for resource: String in cost:
		_expect(ResourceManager.get_resource(0, resource) == int(bank[resource]) - 6 * int(cost[resource]), "exact six cavalry payments in " + resource)
	_expect(_selection.selected == troops and _orders == 0, "surviving army receives no world orders")
	var worker: UnitBase = _main.get("_player_units")[0][0]
	await _tap(_empty_ground(worker))
	_expect(not tray.is_visible_in_tree() and _orders == 1, "first deliberate outside tap still commands survivors")
	_orders = 0

	# Losing a worker hides Build and shifts the dock. Losing the last
	# fighter retires the whole dock. Neither can move the purchase row.
	if count == 13:
		GameManager.ui_scale = 1.15
		get_window().content_scale_factor = GameManager.ui_scale
		await _frames(5)
	_selection.select_many([worker, troops[0]])
	await _button(launcher)
	await _frames(4)
	_check_geometry(tray, tiles)
	_expect(_overview.field_recruit_raised == (count == 13), "exercise both raised and bottom-row trays")
	targets = _field_targets(tiles)
	point = targets[CAVALRY].get_center()
	worker.take_damage(10000)
	await _frames(5)
	_expect(tray.is_visible_in_tree() and _field_targets(tiles) == targets, "worker loss keeps all four purchase positions")
	await _tap(point)
	_expect(queue.queue.count(CAVALRY) == 7 and _orders == 0, "same tap after Build disappears buys cavalry")
	await _touch_during_loss(point, troops.pop_front())
	_expect(_selection.selected.is_empty() and not launcher.is_visible_in_tree() and not _hud.get("_unit_commands_authorized"), "last casualty retires unit commands")
	_expect(tray.is_visible_in_tree() and _field_targets(tiles) == targets, "last casualty retains purchase positions without a selection")
	await _tap(point)
	_expect(queue.queue.count(CAVALRY) == 9 and _orders == 0 and _selection.selected.is_empty(), "finish order with no surviving selection")
	var close := tray.find_child("CloseFieldRecruit", true, false) as Button
	_expect(close != null and tray.get_global_rect().encloses(close.get_global_rect()), "tray owns its exit")
	await _button(close)
	_expect(not tray.is_visible_in_tree() and not launcher.is_visible_in_tree(), "standalone close dismisses without restoring fighter controls")

	var survivor: UnitBase = _main.get("_player_units")[0][0]
	_selection.select_many([troops[0], survivor])
	await _button(launcher)
	await _frames(4)
	targets = _field_targets(tiles)
	troops.pop_front().take_damage(10000)
	await _frames(5)
	_expect(_selection.selected == [survivor] and not launcher.is_visible_in_tree(), "worker alone cannot launch Recruit")
	_expect(tray.is_visible_in_tree() and _field_targets(tiles) == targets, "worker survivor keeps open purchase targets")
	stable.take_damage(10000)
	bank = ResourceManager.get_all_resources(0).duplicate()
	await _tap(targets[CAVALRY].get_center())
	_expect(tiles[CAVALRY].disabled and ResourceManager.get_all_resources(0) == bank and _orders == 0, "destroyed Stable cannot charge or leak a move")
	await _button(_hud.get("_unit_clear_button"))
	_expect(_selection.selected.is_empty() and not tray.is_visible_in_tree(), "explicit Clear retires the surviving tray")
	_selection.select_many(troops)
	await _button(launcher)
	# Exercise the HUD callbacks directly to avoid saving/erasing a real match.
	_expect(tray.is_visible_in_tree(), "reopen before pause")
	_hud.call("_on_game_state_changed", GameManager.GameState.PAUSED)
	_expect(not tray.is_visible_in_tree(), "pause closes Recruit")
	_hud.call("_on_game_state_changed", GameManager.GameState.PLAYING)
	await _button(launcher)
	_expect(tray.is_visible_in_tree(), "reopen before game over")
	_hud.call("_on_game_state_changed", GameManager.GameState.GAME_OVER)
	_expect(not tray.is_visible_in_tree(), "match end closes Recruit")


func _field_targets(tiles: Dictionary) -> Dictionary:
	var targets := {}
	for role: int in tiles:
		targets[role] = tiles[role].get_global_rect()
	return targets


func _touch_during_loss(point: Vector2, casualty: UnitBase) -> void:
	_contact_id += 1
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.position = get_viewport().get_final_transform() * point
	event.pressed = true
	Input.parse_input_event(event)
	await _frames(2)
	casualty.take_damage(10000)
	await _frames(5)
	event.pressed = false
	Input.parse_input_event(event)
	await _frames(3)
