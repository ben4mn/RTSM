extends "res://tools/deck_fixture.gd"
## Whose finger is it, and what is left of it? A finger pans, taps, draws a box
## or belongs to a card. One that the phone, a pause or a resize took away
## gives no order later.

const T := UnitData.UnitType

var _selection: SelectionManager
var _men: Array[Node2D] = []
var _spot: Vector2
## Browsers hand out identities like this one.
var _finger: int = 1700
var _orders: int = 0


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_touch_ownership"
	_selection = map.selection_mgr
	_selection.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: _orders += 1)
	for index: int in 3:
		_men.append(place(T.INFANTRY, 0, tc.global_position + Vector2(60 + index * 26, 110)))
		_men[index].set_process(false)
	await look_at_place(tc.global_position)
	await wait(0.4)
	await _test_tap_or_pan()
	await _test_lost_fingers()
	await _test_pinch()
	await _test_box()
	await _test_pause_and_end()
	await _test_mouse()
	await _test_reach_at_every_zoom()


func _test_tap_or_pan() -> void:
	# A quick tap may slip 22 units: the view follows it and springs back.
	for distance: float in [0.0, 11.0, 12.0, 21.0, 24.0]:
		await _fresh()
		var from: Vector2 = map.camera.position
		var to: Vector2 = _spot + Vector2(distance, 0)
		touch(_finger, _spot, true)
		if distance > 0.0:
			move(_finger, _spot, to)
		touch(_finger, to, false)
		await wait(0.3)
		var pans: bool = distance >= 22.0
		expect(_orders == (0 if pans else 1), "a finger that moved %d gave %d orders" % [distance, _orders])
		expect((map.camera.position != from) == pans, "a finger that moved %d and the camera disagree" % distance)
		_clean("moved %d" % distance)
	await _fresh()
	touch(_finger, _spot, true)
	move(_finger, _spot, _spot + Vector2(30, 0))
	move(_finger, _spot + Vector2(30, 0), _spot)
	touch(_finger, _spot, false)
	expect(_orders == 0, "a finger that went out and came back gave an order")
	# On a slow phone the way of a finger arrives only with its release.
	await _fresh()
	touch(_finger, _spot, true)
	touch(_finger, _spot + Vector2(40, 0), false)
	expect(_orders == 0, "a swipe told only by its release gave an order")
	expect(_picked(_men), "panning changed the pick")


func _test_lost_fingers() -> void:
	await _fresh()
	touch(_finger, _spot, true)
	_cancel(_finger, _spot)
	expect(_orders == 0, "a touch the phone took away gave an order")
	_clean("a cancelled touch")
	touch(_finger + 1, _spot, false)
	move(_finger + 2, _spot, _spot + Vector2(60, 0))
	touch(_finger + 2, _spot, false)
	expect(_orders == 0, "a finger that never landed gave an order")
	_clean("an unknown finger")
	# From a card to the map: the card's finger, wherever it goes.
	var from: Vector2 = map.camera.position
	touch(_finger, center(&"pad:train"), true)
	move(_finger, center(&"pad:train"), _spot)
	touch(_finger, _spot, false)
	expect(_orders == 0 and deck.bar_name == &"" and map.camera.position == from, "a finger from a card ordered, opened or panned")
	# The same identity lands again before the last lift was tidied up.
	touch(_finger, _spot, true)
	touch(_finger, _spot, false)
	_selection.select_many(_men)  # The first order let go of them.
	touch(_finger, _spot + Vector2(40, 0), true)
	await frames(2)
	touch(_finger, _spot + Vector2(40, 0), false)
	expect(_orders == 2, "two quick taps of one identity gave %d orders" % _orders)
	for what: String in ["the app went to the back", "the screen changed"]:
		await _fresh()
		touch(_finger, _spot, true)
		if what == "the app went to the back":
			main.get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
		else:
			await resize(Vector2i(667, 375))
			await resize(screen)
		touch(_finger, _spot, false)
		expect(_orders == 0, "%s: the old finger gave an order" % what)
		_clean(what)
		main.get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
		await frames(3)
		if GameManager.current_state == GameManager.GameState.PAUSED:
			main._on_resume_requested()
			await frames(3)
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "the match does not go on")
	# A key replaces the pick while the finger is down: the new one gets no order.
	await _fresh()
	touch(_finger, _spot, true)
	_selection.select_single(own_villagers()[0])
	touch(_finger, _spot, false)
	expect(_orders == 0 and own_villagers()[0].current_state != UnitBase.State.MOVING, "a finger of the old pick ordered the new one")


## The first two fingers zoom. A third neither moves nor stops them, and none
## of them is a tap.
func _test_pinch() -> void:
	await _fresh()
	var ids: Array[int] = [_finger, _finger + 40, _finger + 80]
	var places: Array[Vector2] = [_spot, _spot + Vector2(80, 0), _spot + Vector2(40, 60)]
	touch(ids[0], places[0], true)
	touch(ids[1], places[1], true)
	var zoom: float = map.camera.zoom.x
	move(ids[1], places[1], places[1] + Vector2(40, 0))
	await frames(2)
	expect(map.camera.zoom.x > zoom, "two fingers apart do not zoom in")
	touch(ids[2], places[2], true)
	zoom = map.camera.zoom.x
	var from: Vector2 = map.camera.position
	move(ids[2], places[2], places[2] + Vector2(50, 50))
	expect(map.camera.zoom.x == zoom and map.camera.position == from, "a third finger moved the map")
	move(ids[1], places[1] + Vector2(40, 0), places[1])
	expect(map.camera.zoom.x < zoom, "a third finger froze the other two")
	from = map.camera.position
	touch(ids[0], places[0], false)
	expect(map.camera.position == from, "lifting one finger made the map jump")
	touch(ids[2], places[2] + Vector2(50, 50), false)
	touch(ids[1], places[1], false)
	expect(_orders == 0 and _picked(_men), "a pinch gave an order or changed the pick")
	_clean("a pinch")
	map.reset_zoom()
	await wait(0.4)
	await look_at_place(tc.global_position)


## The box is timed in real seconds, whatever the match does.
func _test_box() -> void:
	for match_speed: float in [0.75, 2.0]:
		Engine.time_scale = match_speed
		await _fresh()
		touch(_finger, _spot, true)
		await wait(0.15)
		expect(not _selection.is_hold_gesture_active(), "speed %s: the box is there after 0.15 s" % match_speed)
		await wait(0.25)
		expect(_selection.is_hold_gesture_active(), "speed %s: no box after 0.4 s" % match_speed)
		touch(_finger, _spot, false)
		expect(_orders == 1, "speed %s: a slow finger gave %d orders" % [match_speed, _orders])
	Engine.time_scale = 1.0
	var middle: Vector2 = screen_of(_men[1].global_position)
	for what: String in ["a second finger", "the phone", "a card"]:
		await _fresh()
		_selection.deselect_all()
		var from: Vector2 = middle - Vector2(110, 80)
		var to: Vector2 = middle + Vector2(110, 60)
		touch(_finger, from, true)
		await wait(0.4)
		move(_finger, from, to)
		match what:
			"a second finger":
				touch(_finger + 1, _spot, true)
				touch(_finger, to, false)
				touch(_finger + 1, _spot, false)
				expect(_selection.selected.is_empty(), "a box with a second finger still picked")
			"the phone":
				_cancel(_finger, to)
				expect(_selection.selected.is_empty(), "a box the phone took away still picked")
			"a card":
				touch(_finger + 1, center(&"pad:train"), true)
				touch(_finger, to, false)
				touch(_finger + 1, center(&"pad:train"), false)
				expect(not _selection.selected.is_empty(), "a card tapped beside it ended the box")
				expect(deck.bar_name == &"train", "the card beside a box did not answer")
				deck.close_bar()
		expect(_orders == 0, "%s during a box gave an order" % what)
		_clean("a box and " + what)


func _test_pause_and_end() -> void:
	for state: int in [GameManager.GameState.PAUSED, GameManager.GameState.GAME_OVER]:
		await _fresh()
		touch(_finger, _spot, true)
		expect(map._touch_points.has(_finger), "the map did not take the finger")
		if state == GameManager.GameState.PAUSED:
			main._on_pause_requested()
		else:
			GameManager.set_state(state)
		await frames(1)
		_clean("state %d" % state)
		if state == GameManager.GameState.PAUSED:
			main._on_resume_requested()
		else:
			GameManager.set_state(GameManager.GameState.PLAYING)
		await frames(2)
		var from: Vector2 = map.camera.position
		move(_finger, _spot, _spot + Vector2(80, 0))
		touch(_finger, _spot + Vector2(80, 0), false)
		expect(map.camera.position == from and _orders == 0, "state %d: the old finger still moves the map or orders" % state)


## Desktop: a right click straight after a left one orders once, a mouse the
## browser makes from a touch never does.
func _test_mouse() -> void:
	var emulated: bool = Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = false
	await _fresh()
	touch(_finger, _spot + Vector2(300, 0), true)
	_cancel(_finger, _spot)
	_men[0].command_stop()
	_mouse(MOUSE_BUTTON_RIGHT, true)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	expect(_goes(), "a right click straight after a touch was lost")
	_men[0].command_stop()
	_mouse(MOUSE_BUTTON_RIGHT, true, InputEvent.DEVICE_ID_EMULATION)
	_mouse(MOUSE_BUTTON_RIGHT, false, InputEvent.DEVICE_ID_EMULATION)
	expect(not _goes(), "a mouse made from a touch gave an order of its own")
	_mouse(MOUSE_BUTTON_RIGHT, false)
	expect(not _goes(), "a right button that was never pressed gave an order")
	_mouse(MOUSE_BUTTON_RIGHT, true)
	_selection.cancel_touch_gesture()
	_mouse(MOUSE_BUTTON_RIGHT, false)
	expect(not _goes(), "a cancelled right click gave an order")
	_selection.set("_last_touch_input_msec", 0)
	_mouse(MOUSE_BUTTON_LEFT, false)
	expect(_picked(_men) and not _goes(), "a left button that was never pressed did something")
	Input.emulate_touch_from_mouse = emulated


## A thumb is as wide on the screen at every zoom.
func _test_reach_at_every_zoom() -> void:
	var lone: UnitBase = place(T.ARCHER, 0, tc.global_position + Vector2(900, 300))
	lone.set_process(false)
	for zoom: float in [0.42, 0.8, 2.2]:
		map.camera.zoom = Vector2.ONE * zoom
		await look_at_place(lone.global_position + Vector2(-60, 0) / zoom)
		_selection.deselect_all()
		tap_at(screen_of(lone.global_position) + Vector2(21, 0))
		expect(_picked([lone]), "zoom %s: a thumb 21 beside a soldier misses him" % zoom)
		_selection.deselect_all()
		tap_at(screen_of(lone.global_position) + Vector2(75, 0))
		expect(not lone in _selection.selected, "zoom %s: a thumb 75 beside a soldier picks him" % zoom)
	map.reset_zoom()


# --- Helpers ---

func _fresh() -> void:
	_finger += 7
	_selection.cancel_touch_gesture()
	map.cancel_camera_touch_gesture()
	_selection.select_many(_men)
	await look_at_place(tc.global_position)
	_spot = open_ground()
	_orders = 0


func _picked(units: Array) -> bool:
	var picked: Array = _selection.selected
	return picked.size() == units.size() and units.all(func(unit: Node2D) -> bool: return unit in picked)


func _goes() -> bool:
	return _men[0].current_state != UnitBase.State.IDLE


func _clean(what: String) -> void:
	expect(_selection._active_touch_indices.is_empty() and not _selection.is_hold_gesture_active() and map._touch_points.is_empty(), "%s left a finger behind" % what)


func _cancel(finger: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.canceled = true
	get_viewport().push_input(event, true)


func _mouse(button: MouseButton, pressed: bool, device: int = 0) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = _spot
	event.device = device
	get_viewport().push_input(event, true)
