extends "res://tools/test_field_counter.gd"
## Frozen, funded skirmish with three woodcutters and three miners at home.

const FARM := BuildingData.BuildingType.FARM


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		_map.set("_touch_input_detected", true)
		if phone.x == 844:
			GameManager.ui_scale = 1.15
			get_window().content_scale_factor = GameManager.ui_scale
			_synthetic_notch = true
		_prepare_crew()
		await _frames(6)
		await _check_burst()
		await _tear_down_match()
	_finish("farm_burst_receipt")


func _prepare_crew() -> void:
	_selection.deselect_all()
	_map.fog_of_war.reveal_all()
	var workers: Array[Villager] = _controller.call("_own_workers")
	while workers.size() < 6:
		workers.append(_troop(UnitData.UnitType.VILLAGER, 0, workers[0].global_position) as Villager)
	var wood: Node2D = _map.get_nearest_resource_node("wood", workers[0].global_position, 0)
	var gold: Node2D = _map.get_nearest_resource_node("gold", workers[0].global_position, 0)
	for index: int in workers.size():
		var worker := workers[index]
		worker.command_stop()
		_expect(worker.command_gather(wood if index < 3 else gold), "worker takes the intended job")
	_controller.call("_refresh")


func _check_burst() -> void:
	await _button(_overview._economy_button)
	var farm := _overview._farm_button
	var target := farm.get_global_rect()
	var feedback := _overview._feedback
	var before := ResourceManager.get_resource(0, "wood")
	var cost: int = BuildingData.get_building_cost(FARM, 0).wood
	await _contact(target.get_center(), true)
	await _contact(target.get_center(), false, true)
	_expect(_farm_count() == 0 and ResourceManager.get_resource(0, "wood") == before and feedback.text.is_empty(), "canceled Farm never pays or counts")
	for count: int in range(1, 5):
		await _tap(target.get_center())
		_expect(_farm_count() == count and ResourceManager.get_resource(0, "wood") == before - count * cost, "one paid foundation per tap %d" % count)
		_expect(farm.is_visible_in_tree() and farm.get_global_rect() == target, "Farm stays under the finger")
		if count == 1:
			_expect(feedback.text.ends_with("worker building a Farm at home"), "first order names its source")
		else:
			_expect(feedback.text.begins_with("+%d Farms" % count), "feedback counts each foundation")
	_expect(feedback.text == "+4 Farms · 2 woodcutters, 2 miners · Undo last only", "both transfers and the scope of Undo are visible")
	_expect(feedback.is_visible_in_tree() and _overview._scroll.get_global_rect().encloses(feedback.get_global_rect()), "receipt fits without scrolling")
	var width := feedback.get_theme_font("font").get_string_size(feedback.text, HORIZONTAL_ALIGNMENT_LEFT, -1, feedback.get_theme_font_size("font_size")).x
	_expect(width <= feedback.size.x, "full burst receipt fits on one line")
	var last: WeakRef = weakref(_main.get("_player_buildings")[0].back())
	await _button(_overview._economy_button)
	await _button(_hud.get("_worker_undo_button"))
	_expect(last.get_ref() == null and _farm_count() == 3 and ResourceManager.get_resource(0, "wood") == before - 3 * cost, "Undo refunds only the fourth Farm")
	await _button(_overview._economy_button)
	await _button(farm)
	_expect(_farm_count() == 4 and feedback.text.ends_with("worker building a Farm at home"), "a new visit starts a new count")
	await get_tree().create_timer(StrategyOverview.FARM_BURST_MSEC / 1000.0 + 0.1, true, false, true).timeout
	await _button(farm)
	_expect(_farm_count() == 5 and feedback.text.ends_with("worker building a Farm at home"), "a pause ends the burst without blocking another placement")
	# Presentation only. The online authority may reject either request.
	for index: int in 2:
		_overview.show_farm_receipt("wood", true)
	_expect(feedback.text == "Wood worker requested for a Farm at home" and _farm_count() == 5, "requests never count as placements")


func _farm_count() -> int:
	return _main.call("_count_player_buildings_of_type", 0, FARM)
