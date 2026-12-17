extends Node
## Hammer opens on a usable House in a crunch, without replacing the player's tab.

const TYPE := BuildingData.BuildingType
const FUNDED := {"food": 1000, "wood": 1000, "gold": 1000}
var _menu: PanelContainer
var _orders: Array[int] = []
var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_factor = 1.0
	GameManager.selected_population_limit = 80
	GameManager.initialize_game(2)
	GameManager.advance_age(0)
	GameManager.increase_population_cap(0, 5)
	GameManager.add_population(0, 7)
	_menu = load("res://scenes/ui/build_menu.tscn").instantiate()
	add_child(_menu)
	_menu.building_selected.connect(func(kind: int) -> void: _orders.append(kind))
	_menu.close_requested.connect(_menu.close_menu)
	_menu.update_resources(FUNDED)
	_menu.open_menu()
	_menu._category_buttons.Army.pressed.emit()
	_menu._button_map[TYPE.BARRACKS].pressed.emit()
	_menu.close_for_world_placement()
	_reopen(TYPE.BARRACKS, "three slots left keeps Army")

	# Queued units bring the displayed count from 7 to 9. The open row stays put.
	var reservation := GameManager.reserve_population(0, 2)
	var barracks: Button = _menu._button_map[TYPE.BARRACKS]
	_menu.refresh_housing_capacity()
	_expect(barracks.is_visible_in_tree(), "population refresh moved Army during an order")
	_reopen(TYPE.HOUSE, "9/10 after Barracks")
	await get_tree().process_frame
	await get_tree().process_frame
	var house: Button = _menu._button_map[TYPE.HOUSE]
	_expect(_menu.scroll_container.get_global_rect().encloses(house.get_global_rect()), "House is clipped on reopen")
	_expect(_orders == [TYPE.BARRACKS], "opening the sheet issued an order")
	_menu._repeat_button.pressed.emit()
	_expect(_orders == [TYPE.BARRACKS, TYPE.BARRACKS], "Again lost the last order")
	_menu.close_for_world_placement()
	GameManager.release_population_reservation(reservation)
	_reopen(TYPE.BARRACKS, "clearing pressure restores the previous tab")

	GameManager.add_population(0, 3)
	_reopen(TYPE.HOUSE, "full at 10/10")
	_menu._category_buttons.Army.pressed.emit()
	# SceneTree timers run before tweens. A slow frame can expire a timer
	# before the tuck callback has had its turn. Step only the new animation.
	var previous := get_tree().get_processed_tweens()
	_menu.tuck()
	_expect(_menu.is_tucking() and _menu.visible, "tuck did not start")
	for tween: Tween in get_tree().get_processed_tweens():
		if tween not in previous:
			tween.custom_step(0.10)
			_expect(_menu.is_tucking() and _menu.visible and _menu.scale.x < 1.0, "sheet did not animate while tucking")
			tween.custom_step(0.15)
	_expect(not _menu.visible, "sheet did not tuck")
	_expect(not _menu.is_tucking() and _menu.scale == Vector2.ONE and _menu.modulate.a == 1.0 and _menu.mouse_filter == Control.MOUSE_FILTER_STOP, "tuck did not restore input and appearance within 0.25s")
	_menu.open_menu()
	_expect(_menu._button_map[TYPE.BARRACKS].visible, "tuck lost Army")
	_menu.set_recommended_building(TYPE.STABLE)
	_reopen(TYPE.BARRACKS, "specific Army guidance wins")
	_menu.set_recommended_building(-1)
	_menu.update_resources({"wood": 0})
	_reopen(TYPE.BARRACKS, "unaffordable House keeps Army")
	_menu.update_resources(FUNDED)
	_expect(_menu._button_map[TYPE.BARRACKS].visible, "income moved Army under a finger")

	for kind: int in [TYPE.HOUSE, TYPE.TOWN_CENTER]:
		var site := _foundation(kind, 0)
		_reopen(TYPE.BARRACKS, "incoming housing from %s" % BuildingData.get_building_name(kind))
		site.free()
	var enemy := _foundation(TYPE.HOUSE, 1)
	var military := _foundation(TYPE.BARRACKS, 0)
	_reopen(TYPE.HOUSE, "enemy housing and own military sites provide no room")
	enemy.free()
	military.free()
	_menu._category_buttons.Army.pressed.emit()
	GameManager.increase_population_cap(0, 15)
	await get_tree().process_frame
	await get_tree().process_frame
	var target: Vector2 = _menu._button_map[TYPE.STABLE].get_global_rect().get_center()
	await _touch(target, true)
	GameManager.add_population(0, 13)
	_menu.refresh_housing_capacity()
	await _touch(target, false)
	_expect(_orders.back() == TYPE.STABLE, "a housing change interrupted the Stable tap")
	_menu.close_for_world_placement()
	_reopen(TYPE.HOUSE, "23/25 after Stable")
	await get_tree().process_frame
	await get_tree().process_frame
	var first_tile: Vector2 = _menu.scroll_container.get_global_rect().position + Vector2(40, 38)
	await _touch(first_tile, true)
	await _touch(first_tile, false)
	_expect(_orders.slice(-2) == [TYPE.STABLE, TYPE.HOUSE], "House did not request normal placement")
	_menu.close_for_world_placement()
	_menu.open_menu()
	_menu._category_buttons.Defence.pressed.emit()
	GameManager.increase_population_cap(0, 55)
	GameManager.add_population(0, 57)
	_reopen(TYPE.WATCH_TOWER, "at the match maximum a House cannot help")

	_menu.free()
	for failure: String in _failures:
		push_error(failure)
	if _failures.is_empty():
		print("[PASS] House first at 9/10, 10/10 and 23/25; queue, tabs, tuck, Again, guidance, bank, foundations and limit respected")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _touch(point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.pressed = pressed
	Input.parse_input_event(event)
	await get_tree().process_frame
	await get_tree().process_frame


func _foundation(kind: int, player: int) -> BuildingBase:
	var site := BuildingBase.new()
	site.building_type = kind
	site.player_owner = player
	site.state = BuildingBase.State.CONSTRUCTING
	add_child(site)
	return site


func _reopen(expected_first: int, context: String) -> void:
	_menu.close_menu()
	_menu.open_menu()
	for button: Button in _menu.grid.get_children():
		if button.is_visible_in_tree():
			_expect(button == _menu._button_map[expected_first], "%s: first tile was %s" % [context, button.name])
			if expected_first == TYPE.HOUSE:
				_expect(not button.disabled, "%s: House must be usable" % context)
			return
	_failures.append("%s: empty sheet" % context)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
