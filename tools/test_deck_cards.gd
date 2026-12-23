extends Node
## Every kind of press on a DeckCard, and several fingers at once, sent through
## the viewport the way a phone sends them.

const HOLD := 0.45
const REPEAT := 0.3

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
	_card(&"t:down", 390, {"on_down": true, "draggable": true, "hold": DeckCard.Hold.ONCE, "hold_msec": 300, "held_caption": "Run",
		"drag_from": Rect2(100, 100, 400, 100)})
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
	_move(0, tap + Vector2(33, 0))
	_touch(0, tap + Vector2(33, 0), false)
	_heard_only(["t:tap tap 1"], "a thumb that slides on the card, or just off its edge, still taps")
	_touch(0, tap, true)
	_move(0, field)
	_move(0, tap)
	_touch(0, tap, false)
	_heard_only([], "leaving the card cancels, also after coming back")
	_touch(0, Vector2(175, 130), true)
	_touch(0, Vector2(175, 130), false)
	_heard_only([], "a gap does nothing")
	_expect(_map_touches.is_empty(), "a touch on the panel reached the map: %s" % [_map_touches])
	_touch(0, Vector2(470, 130), true)
	_touch(0, Vector2(470, 130), false)
	_expect(_map_touches == [0], "a place without a card belongs to the map: %s" % [_map_touches])
	_map_touches.clear()
	_panel.cards[&"t:tap"].hide()
	_touch(0, tap, true)
	_touch(0, tap, false)
	_expect(_map_touches == [0], "the place of an absent card belongs to the map: %s" % [_map_touches])
	_map_touches.clear()
	_panel.cards[&"t:tap"].show()
	_heard_only([], "touches beside the cards")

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
	# Two fingers drum on one card: every landing counts once.
	_touch(0, tap, true)
	_touch(1, tap, true)
	_heard_only(["t:tap tap 1"], "the first finger has tapped when the next one lands")
	_touch(0, tap, false)
	_expect(_heard.is_empty() and _panel.cards[&"t:tap"].is_held(), "the card follows the second finger")
	_touch(1, tap, false)
	_heard_only(["t:tap tap 1"], "and the second taps when it lifts")
	_touch(0, repeat, true)
	await _wait(HOLD)
	_touch(1, repeat, true)
	_touch(1, repeat, false)
	_touch(0, repeat, false)
	_heard_only(["t:repeat repeat 1"], "a second finger does not disturb a hold that has begun")
	_touch(0, confirm, true)
	_touch(1, confirm, true)
	_touch(1, confirm, false)
	_expect(_panel.cards[&"t:confirm"].is_held(), "a second finger does not disturb a ring")
	_touch(0, confirm, false)
	_heard_only(["t:confirm tap 1"], "one ring, one finger")

	await _test_down(field)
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
	_test_spoken_name()
	_test_taken_touch()
	_test_own_panel()
	await _test_undo_pill()
	if _failures.is_empty():
		print("[PASS] deck_cards")
	for failure: String in _failures:
		push_error("[FAIL] deck_cards: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


## A soldier type: picks when the finger lands, runs while it stays, marches
## when it is pulled off the whole pad.
func _test_down(field: Vector2) -> void:
	var type := Vector2(420, 130)
	var card: DeckCard = _panel.cards[&"t:down"]
	_touch(0, type, true)
	_expect(_heard == ["t:down down 1"], "it must act when the finger lands: %s" % [_heard])
	_touch(0, type, false)
	_heard_only(["t:down down 1"], "and not again when it lifts")
	_touch(0, type, true)
	await _wait(0.15)
	_expect(not card.is_armed(), "too early to run")
	await _wait(0.2)
	_expect(card.is_armed(), "held 0.3 s it must be armed")
	_map_touches.clear()
	_touch(1, field, true)
	_touch(1, field, false)
	_expect(_map_touches == [1] and card.is_armed(), "the other thumb taps the map while it stays armed")
	_touch(0, type, false)
	_expect(not card.is_armed(), "lifting ends it")
	_heard_only(["t:down down 1", "t:down hold 1"], "hold on a type")
	_touch(0, type, true)
	_move(0, Vector2(140, 150))
	_touch(0, Vector2(140, 150), false)
	_heard_only(["t:down down 1"], "a slide over the pad starts no drag")
	_touch(0, type, true)
	_move(0, Vector2(140, 150))
	_move(0, field)
	_touch(0, field, false)
	_heard_only(["t:down down 1", "t:down drag_start 1", "t:down drop 1"], "off the pad it is a drag")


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


func _test_spoken_name() -> void:
	var card := DeckCard.new(&"t:name")
	card.caption = "Warrior"
	card.caption = "Barracks"
	_expect(card.accessibility_name == "Barracks", "the spoken name must follow the caption, says %s" % card.accessibility_name)
	card.accessibility_name = "Build a Barracks"
	card.caption = "Coming"
	_expect(card.accessibility_name == "Build a Barracks", "a name of its own must stay")
	card.free()


## The browser reports a touch that was taken away as a lift; the page knows.
func _test_taken_touch() -> void:
	var taken: Array[int] = [7]
	var guard: RefCounted = preload("res://scripts/managers/touch_cancel.gd").new()
	guard.take_cancelled = func(index: int) -> bool:
		var found: bool = index in taken
		taken.erase(index)
		return found
	var heard: Array[bool] = []
	for step: Array in [["mouse", true], [7, true], [3, true], [3, false], ["mouse", false], [7, false], ["mouse", true], [7, true], ["mouse", false], [7, false]]:
		var event: InputEvent
		if step[0] is String:
			event = InputEventMouseButton.new()
			event.device = InputEvent.DEVICE_ID_EMULATION
		else:
			event = InputEventScreenTouch.new()
			event.index = step[0]
		event.pressed = step[1]
		guard.mark(event)
		if not step[1]:
			heard.append(event.canceled)
	_expect(heard == [false, true, true, false, false], "only the lift that was none is marked, with its mouse: %s" % [heard])


func _test_undo_pill() -> void:
	var deck := ControlDeck.new()
	add_child(deck)
	deck.apply_layout(Rect2(0, 0, 844, 390))
	var undone: Array[String] = []
	var push: Callable = func(label: String, key: StringName = &"") -> void:
		deck.undo.push(label, 8.0, func() -> void: undone.append(label), key)
	var pill: DeckCard = deck.card(&"undo:last")
	var at: Vector2 = pill.get_global_rect().get_center()
	push.call("House")
	await _wait(0.45)
	_touch(0, at, true)
	push.call("Farm")
	_touch(0, at, false)
	_expect(undone.is_empty(), "a finger that landed on Undo House must not undo the Farm: %s" % [undone])
	await _wait(0.45)
	for turn: int in 2:
		_touch(0, at, true)
		_touch(0, at, false)
	_expect(undone == ["Farm"], "a double tap undoes one action: %s" % [undone])
	push.call("1 to Wood", &"wood")
	await _wait(0.45)
	push.call("2 to Wood", &"wood")
	_touch(0, at, true)
	_touch(0, at, false)
	_expect(undone.back() == "2 to Wood", "an action that only grew can be undone at once: %s" % [undone])
	deck.undo.clear()
	for callback: Callable in [Callable(), func() -> bool: return false]:
		deck.undo.push("Dead", 8.0, callback)
		pill.press()
		_expect(deck.line_shown() == "Too late to undo", "it must not claim an undo: %s" % deck.line_shown())
	# A new safe area moves the whole deck: a drag does not go on over it.
	var heard: Array[String] = []
	deck.register_handler(&"army", func(_id: StringName, args: Dictionary) -> void: heard.append(String(args["kind"])))
	deck.refresh({"fighters": 3})
	_touch(0, deck.card(&"army:all").get_global_rect().get_center(), true)
	_move(0, Vector2(400, 100))
	deck.apply_layout(Rect2(0, 0, 844, 390))
	_expect(deck.held_ids().size() == 1, "the same layout again must not end a drag")
	deck.apply_layout(Rect2(40, 0, 760, 390))
	_expect(heard.back() == "drag_cancel" and deck.held_ids().is_empty(), "a new safe area must end the drag: %s" % [heard])
	_touch(0, Vector2(400, 100), false)
	deck.free()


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
	deck.refresh({"fighting": true})
	_expect(deck.card(&"bell:ring").hushed, "gold must wait while a fight is on the screen")
	deck.open_bar(&"build")
	var bar: DeckBar = deck.panel(&"build") as DeckBar
	var barracks: Rect2 = deck.card(&"build:barracks").get_global_rect()
	_expect(deck.owns_point(barracks.get_center()) and deck.owns_point(Vector2(barracks.end.x + 3.0, barracks.get_center().y)), "a bar takes its cards and the gaps between them")
	deck.card(&"build:workshop").hide()
	_expect(not deck.owns_point(deck.card(&"build:workshop").get_global_rect().get_center()), "the place of a card that is not there is the map's")
	bar.alone = &"build:barracks"
	var camp: Vector2 = deck.card(&"build:camp").get_global_rect().get_center()
	_expect(not deck.owns_point(camp) and deck.owns_point(deck.card(&"build:barracks").get_global_rect().get_center()), "only the card in hand may cover the map")
	deck.close_bar()
	deck.open_bar(&"build")
	_expect(bar.alone == &"" and deck.owns_point(camp), "a bar opens whole again")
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
