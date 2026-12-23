extends Node
## Every kind of press on a DeckCard, and several fingers at once, sent through
## the viewport the way a phone sends them.

const HOLD := 0.52
const REPEAT := 0.34

var _failures: Array[String] = []
var _heard: Array[String] = []
var _places: Array[Vector2] = []
var _map_touches: Array[int] = []
var _panel: DeckPanel


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.hold_shortcuts_enabled = true
	_panel = DeckPanel.new()
	add_child(_panel)
	_panel.place(Rect2(100, 100, 400, 100))
	_panel.order.connect(func(id: StringName, args: Dictionary) -> void:
		_heard.append("%s %s %d" % [id, args["kind"], args["count"]])
		_places.append(args["position"]))
	_card(&"t:tap", 110, {})
	_card(&"t:repeat", 180, {"hold": DeckCard.Hold.REPEAT})
	_card(&"t:confirm", 250, {"hold": DeckCard.Hold.CONFIRM})
	_card(&"t:drag", 320, {"draggable": true, "hold": DeckCard.Hold.ONCE})
	await get_tree().process_frame
	var tap := Vector2(140, 130)
	var repeat := Vector2(210, 130)
	var confirm := Vector2(280, 130)
	var drag := Vector2(350, 130)
	var field := Vector2(600, 300)

	_touch(0, tap, true)
	_move(0, tap + Vector2(6, 0))
	_touch(0, tap + Vector2(6, 0), false)
	_heard_only(["t:tap tap 1"], "a tap with a small wobble")
	_touch(0, tap, true)
	_move(0, tap + Vector2(14, 0))
	_touch(0, tap + Vector2(14, 0), false)
	_heard_only([], "a slide of more than 12 is no tap")
	_touch(0, tap, true)
	_move(0, field)
	_move(0, tap)
	_touch(0, tap, false)
	_heard_only([], "leaving the card cancels, also after coming back")
	_touch(0, Vector2(175, 130), true)
	_touch(0, Vector2(175, 130), false)
	_heard_only([], "a gap does nothing")
	_expect(_map_touches.is_empty(), "a touch on the panel reached the map: %s" % [_map_touches])

	_touch(0, repeat, true)
	await _wait(HOLD + REPEAT)
	_touch(0, repeat, false)
	_heard_only(["t:repeat repeat 1", "t:repeat repeat 2"], "holding repeats, lifting adds no tap")
	var gate: Array[bool] = [false]
	_panel.cards[&"t:repeat"].repeat_gate = func() -> bool: return gate[0]
	_touch(0, repeat, true)
	await _wait(HOLD)
	_expect(_heard.is_empty(), "a closed gate must hold the repeat back")
	gate[0] = true
	await _wait(0.05)
	_touch(0, repeat, false)
	_heard_only(["t:repeat repeat 1"], "the repeat follows when the gate opens")
	_panel.cards[&"t:repeat"].repeat_gate = Callable()

	_touch(0, confirm, true)
	await _wait(0.1)
	_touch(0, confirm, false)
	_heard_only(["t:confirm tap 1"], "letting go before the ring is full")
	_touch(0, confirm, true)
	await _wait(0.33)
	_expect(_heard == ["t:confirm confirm 1"], "a full ring confirms while still held: %s" % [_heard])
	_touch(0, confirm, false)
	_heard_only(["t:confirm confirm 1"], "lifting after the ring adds nothing")

	_touch(0, drag, true)
	_move(0, drag + Vector2(0, 100))
	_move(0, field)
	_touch(0, field, false)
	_expect(_places.back() == field, "a drop says where: %s" % _places.back())
	_heard_only(["t:drag drag_start 1", "t:drag drag_move 1", "t:drag drop 1"], "drag out and drop")
	_touch(0, drag, true)
	_move(0, field)
	_touch(0, field, false, true)
	_heard_only(["t:drag drag_start 1", "t:drag drag_cancel 1"], "the system takes the finger away")
	_touch(0, drag, true)
	await _wait(HOLD)
	_move(0, field)
	_touch(0, field, false)
	_heard_only(["t:drag hold 1", "t:drag drag_start 1", "t:drag drop 1"], "hold, then drag out")

	# Two fingers on two cards, each its own press.
	_touch(0, repeat, true)
	_touch(1, tap, true)
	_touch(1, tap, false)
	_expect(_panel.cards[&"t:repeat"].is_held(), "the first card must stay held")
	await _wait(HOLD)
	_touch(0, repeat, false)
	_heard_only(["t:tap tap 1", "t:repeat repeat 1"], "a tap beside a held card")
	# One finger holds a card, the other taps the map, twice.
	_map_touches.clear()
	_touch(0, drag, true)
	_touch(1, field, true)
	_touch(1, field, false)
	_touch(1, field, true)
	_touch(1, field, false)
	_expect(_map_touches == [1, 1], "the map must get the second finger and only that: %s" % [_map_touches])
	_panel.cards[&"t:drag"].consume_press()
	_touch(0, drag, false)
	_heard_only([], "a held card that gave the map its order is no tap")
	# The second finger lands on a card that is already held: ignored.
	_touch(0, tap, true)
	_touch(1, tap, true)
	_touch(1, tap, false)
	_touch(0, tap, false)
	_heard_only(["t:tap tap 1"], "one card, one finger")

	_touch(0, drag, true)
	_move(0, field)
	_panel.hide()
	_touch(0, field, false)
	_heard_only(["t:drag drag_start 1", "t:drag drag_cancel 1"], "a hidden card lets go")
	_panel.show()
	_panel.ignore_presses(200)
	_touch(0, tap, true)
	_touch(0, tap, false)
	_heard_only([], "a card is deaf just after its bar opened")
	await _wait(0.22)
	_panel.cards[&"t:tap"].inert = true
	_touch(0, tap, true)
	_touch(0, tap, false)
	_heard_only([], "an inert card")
	_panel.cards[&"t:tap"].inert = false

	GameManager.hold_shortcuts_enabled = false
	_touch(0, repeat, true)
	await _wait(HOLD)
	_touch(0, repeat, false)
	_heard_only(["t:repeat tap 1"], "holds off: a long press is a tap")
	for turn: int in 2:
		_touch(0, confirm, true)
		_touch(0, confirm, false)
	_heard_only(["t:confirm tap 1", "t:confirm confirm 1"], "holds off: the second tap confirms")
	GameManager.hold_shortcuts_enabled = true

	_test_undo()
	_test_own_panel()
	if _failures.is_empty():
		print("[PASS] deck_cards")
	for failure: String in _failures:
		push_error("[FAIL] deck_cards: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_undo() -> void:
	var stack := UndoStack.new()
	var undone: Array[int] = []
	for index: int in 6:
		stack.push("n%d" % index, UndoStack.SECONDS, func() -> void: undone.append(index))
	_expect(stack.size() == UndoStack.LIMIT, "the oldest must go at %d" % UndoStack.LIMIT)
	_expect(stack.pop() == "n5" and undone == [5], "the newest is undone first")
	stack.push("a", 8.0, func() -> void: undone.append(10), &"workers")
	stack.push("b", 8.0, func() -> void: undone.append(11), &"workers")
	_expect(stack.size() == 5 and stack.pop() == "b" and stack.newest_label() == "n4", "a key keeps one entry")
	stack.tick(8.1)
	_expect(stack.size() == 0 and stack.pop() == "", "time runs out")


## What every builder does: a panel and an area of their own, without a match.
func _test_own_panel() -> void:
	var deck := ControlDeck.new()
	add_child(deck)
	deck.apply_layout(Rect2(0, 0, 844, 390))
	var bell := DeckPanel.new()
	deck.add_panel(&"bell", bell)
	bell.add_card(&"bell:ring", {"hold": DeckCard.Hold.CONFIRM, "look": DeckCard.Look.GOLD})
	bell.place(deck.geometry["charge"])
	bell.cards[&"bell:ring"].place(deck.geometry["charge"])
	var heard: Array = []
	deck.register_handler(&"bell", func(id: StringName, args: Dictionary) -> void: heard.append([id, args["kind"]]))
	deck.refresh({})
	deck.card(&"bell:ring").press(&"confirm")
	_expect(heard == [[&"bell:ring", &"confirm"]], "the handler of a new area heard %s" % [heard])
	_expect(deck.owns_point((deck.geometry["charge"] as Rect2).get_center()), "a new panel must own its place")
	var rows: Array = deck.describe().filter(func(row: Dictionary) -> bool: return row["id"] == "bell:ring")
	_expect(rows.size() == 1 and rows[0]["state"]["look"] == "gold", "the card list must have the new card: %s" % [rows])
	deck.open_bar(&"train")
	deck.say("Hello")
	_expect(deck.line_shown() == "Hello" and deck.back() and deck.bar_name == &"" and not deck.back(), "a bar, a sentence and back")
	deck.free()


func _card(id: StringName, left: float, state: Dictionary) -> void:
	_panel.add_card(id, state).place(Rect2(left, 105, 60, 58))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_map_touches.append(event.index)


func _touch(index: int, at: Vector2, pressed: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	event.canceled = canceled
	get_viewport().push_input(event, true)


func _move(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	get_viewport().push_input(event, true)


func _wait(seconds: float) -> void:
	# By the clock: the first frame's delta counts the loading time.
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _heard_only(wanted: Array, what: String) -> void:
	_expect(Array(_heard) == wanted, "%s: heard %s, wanted %s" % [what, _heard, wanted])
	_heard.clear()
	_places.clear()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
