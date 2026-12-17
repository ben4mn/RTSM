extends "res://tools/test_recruit_stability.gd"
## Reuse the physical +Food contacts after closing Train with two paid
## Villagers. A hidden refund must never receive either tap.

const VILLAGER := UnitData.UnitType.VILLAGER


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		GameManager.ui_scale = 1.15 if phone.x == 667 else 1.0
		get_window().content_scale_factor = GameManager.ui_scale
		await _frames(5)
		await _check_bag()
		await _tear_down_match()
	_finish("workers_return")


func _check_bag() -> void:
	var tc: BuildingBase = _main.get("_player_town_center")
	tc.set_process(false)
	var queue := tc.get_production_queue() as ProductionQueue
	var bag := _overview._economy_button
	var close := _overview.panel.find_child("CloseStrategyButton", true, false) as Button
	var food: Button = _overview._destination_buttons.food
	var workers: Array[Villager] = _controller.call("_own_workers")
	workers[0].command_stop()
	workers[1].command_stop()
	_controller.call("_refresh")
	await _button(bag)
	var point := food.get_global_rect().get_center()
	_expect(food.is_visible_in_tree() and not food.disabled, "idle workers can gather food")
	await _button(_overview._production_tab)
	var row: Dictionary = _overview._producer_rows[tc.get_instance_id()]
	var train: Button = row.train[VILLAGER]
	var before := ResourceManager.get_all_resources(0)
	for order: int in 2:
		await _button(train)
	_controller.call("_refresh", true)
	await _frames(3)
	var bank := ResourceManager.get_all_resources(0)
	var reserved := GameManager.get_reserved_population(0)
	var revision := queue.order_revision
	_expect(queue.queue == [VILLAGER, VILLAGER] and int(bank.food) == int(before.food) - 2 * int(UnitData.get_unit_cost(VILLAGER, 0).food), "two normally paid Villagers")
	_expect(train.is_visible_in_tree() and not food.is_visible_in_tree(), "Train stays open across a live update")
	# Cover both the collapsed and expanded queue. On the narrow phone a
	# remembered Train page exposes refund actions in the job grid's place.
	await _button(row.queue_toggle)
	_expect(row.undo.is_visible_in_tree(), "queue refunds are exposed before closing Train")
	await _button(close)
	await _button(bag)
	_expect(food.is_visible_in_tree() and _overview._workers_tab.button_pressed and not row.undo.is_visible_in_tree(), "X then bag returns to Workers")
	var food_count := int(_overview._snapshot.workers.food)
	for contact: int in 2:
		await _tap(point)
	_expect(int(_overview._snapshot.workers.food) == food_count + 2, "the same two +Food touches assign two idle workers")
	_expect(queue.order_revision == revision and queue.queue == [VILLAGER, VILLAGER] and GameManager.get_reserved_population(0) == reserved and ResourceManager.get_all_resources(0) == bank, "both orders, reservations and the paid balance survive")
	await _button(_overview._production_tab)
	await _button(row.queue_toggle)
	await _button(bag)
	await _button(bag)
	_expect(food.is_visible_in_tree() and not train.is_visible_in_tree(), "bag toggle returns to Workers")
	await _button(_overview._production_tab)
	await _tap(_hud.get_world_safe_rect().position + Vector2(16, 108))
	_expect(not _overview.panel.visible, "outside dismissal closes the sheet")
	await _button(bag)
	_expect(food.is_visible_in_tree(), "dismissal does not preserve Train")
	await _button(_overview._production_tab)
	await _button(_overview._army_button)
	await _button(bag)
	_expect(food.is_visible_in_tree(), "switching sheets returns to Workers")
	await _button(_overview._production_tab)
	_overview.tuck()
	await get_tree().create_timer(0.25).timeout
	await _button(bag)
	_expect(train.is_visible_in_tree() and not food.is_visible_in_tree(), "intentional tuck can restore Train")
	_overview.tuck()
	await get_tree().create_timer(0.25).timeout
	await _tap(_hud.minimap_rect.get_global_rect().get_center())
	await _button(bag)
	_expect(food.is_visible_in_tree(), "intervening minimap navigation cancels a tucked Train return")
	await _button(_overview._production_tab)
	_overview.tuck()
	await get_tree().create_timer(0.25).timeout
	await _button(_overview.rail.get_node("BaseButton"))
	await _button(bag)
	_expect(food.is_visible_in_tree(), "intervening Home cancels a tucked Train return")
	_expect(queue.order_revision == revision and ResourceManager.get_all_resources(0) == bank, "navigation spends and refunds nothing")
	print("WORKERS_RETURN ", _profile, " paid=", queue.queue.size(), " reserved=", GameManager.get_reserved_population(0),
		" bank_food=", ResourceManager.get_resource(0, "food"), " new_food_workers=", int(_overview._snapshot.workers.food) - food_count,
		" target=", get_viewport().get_final_transform() * point)
