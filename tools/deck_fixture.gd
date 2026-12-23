extends "res://tools/garrison_fixture.gd"
## garrison_fixture with fingers: real touch events on the deck and the map.

var deck: ControlDeck


func boot() -> bool:
	if not await super():
		return false
	deck = main.hud.deck
	return deck != null


func resize(size: Vector2i) -> void:
	get_window().size = size
	main.hud.apply_mobile_layout(Vector2(size), Rect2(Vector2.ZERO, size))
	await frames(3)


func card(id: StringName) -> DeckCard:
	return deck.card(id)


func center(id: StringName) -> Vector2:
	return card(id).get_global_rect().get_center()


func tap(id: StringName) -> void:
	expect(card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	tap_at(center(id))


func tap_at(point: Vector2, index: int = 0) -> void:
	touch(index, point, true)
	touch(index, point, false)


func touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func move(index: int, from: Vector2, to: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = to
	event.relative = to - from
	get_viewport().push_input(event, true)


## Down on `from`, eight steps to `to`; the finger stays down.
func drag(from: Vector2, to: Vector2, index: int = 0) -> void:
	touch(index, from, true)
	for step: int in 8:
		move(index, from.lerp(to, step / 8.0), from.lerp(to, (step + 1) / 8.0))
		await get_tree().process_frame


func screen_of(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func look_at_place(world: Vector2) -> void:
	map.camera.position = world
	map._clamp_camera()
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	await frames(2)


func frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
