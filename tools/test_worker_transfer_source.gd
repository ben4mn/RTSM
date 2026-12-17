extends Node
## Worker defaults should save a tap without ever issuing an order or changing
## which workers a held button is moving.

var _failures: Array[String] = []
var _orders: Array[String] = []
var _overview: StrategyOverview


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_overview = StrategyOverview.new()
	add_child(_overview)
	_overview.allocation_requested.connect(func(source: String, destination: String) -> void:
		_orders.append(source + ">" + destination))
	var wood: Button = _overview._destination_buttons.wood
	var hold: HUDHoldControl = wood.get_meta("hud_hold_control")
	_enter({"food": 5})
	_expect_source("food", "opening flock")
	_expect(not wood.disabled and _orders.is_empty(), "first +Wood must be available without an automatic order")
	if not wood.disabled:
		wood.pressed.emit()
	_expect(_orders == ["food>wood"], "+Wood must request exactly one transfer")
	_overview.show_feedback("Moved one worker.")
	_overview.update_snapshot({"workers": {"food": 1, "wood": 4, "idle": 1}})
	_overview.set_surface("economy")
	_expect_source("food", "live snapshot with newly idle worker")
	_expect(_overview._feedback.text == "Moved one worker.", "same surface must preserve feedback")
	_expect(hold.repeat_action.call(), "held +Wood can continue from food")
	_overview.update_snapshot({"workers": {"wood": 5, "idle": 1}})
	_expect_source("food", "source exhausted during hold")
	_expect(wood.disabled and not hold.repeat_action.call(), "exhaustion stops the hold")
	_expect(_orders == ["food>wood", "food>wood"], "hold must never take another group's worker")
	_orders.clear()

	_enter({"gold": 3, "wood": 3, "build": 6})
	_expect_source("wood", "stable tie, ignoring builders")
	_enter({"gold": 4, "wood": 3})
	_expect_source("gold", "automatic suggestion recalculated on entry")
	(_overview._source_buttons.wood as Button).pressed.emit()
	_enter({"gold": 4, "wood": 1})
	_expect_source("wood", "remember a staffed manual choice")
	_enter({"gold": 4, "wood": 1, "idle": 1})
	_expect_source("idle", "idle takes priority on entry")
	_overview._production_tab.pressed.emit()
	_enter({"gold": 4, "food": 2})
	_expect(_overview._production_page and not wood.is_visible_in_tree(), "Train stays on Train")
	_overview._workers_tab.pressed.emit()
	_expect_source("gold", "return from Train with empty preferred source")
	_overview.open_research()
	_overview.update_snapshot({"workers": {"food": 3, "idle": 1}})
	_overview._workers_tab.pressed.emit()
	_expect_source("idle", "return from Research")
	_enter({"build": 2, "moving": 1, "recovering": 3})
	_expect_source("idle", "no transferable workers")
	for button: Button in _overview._destination_buttons.values():
		_expect(button.disabled, "no worker available for " + button.name)
	_expect(_orders.is_empty(), "choosing sources, pages and reopening never assigns a job")
	_overview.free()
	for failure: String in _failures:
		push_error("[FAIL] worker_transfer_source: " + failure)
	if _failures.is_empty():
		print("[PASS] worker_transfer_source: entry choice, first transfer, idle priority, hold exhaustion, page changes")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _enter(workers: Dictionary) -> void:
	_overview.set_surface("")
	_overview.update_snapshot({"workers": workers}, true)
	_overview.set_surface("economy")


func _expect_source(expected: String, context: String) -> void:
	_expect(_overview._source == expected and (_overview._source_buttons[expected] as Button).button_pressed,
		"%s: expected %s selected, got %s" % [context, expected, _overview._source])


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
