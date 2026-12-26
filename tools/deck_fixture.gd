extends "res://tools/garrison_fixture.gd"
## One match with fingers, for every test of the controls. It starts the match
## without the menu (seed 101, 844x390, the rival's thinking off) and sends real
## viewport events, so a test meets what a thumb meets.
##
##   extends "res://tools/deck_fixture.gd"
##   func run_cases() -> void:
##       case_name = "my_test"
##       give(1000)
##       tap(&"pad:train")
##       expect(line() == "...", "what is wrong, with the values: %s" % line())
##
## In `_init()` you may set `speed` (4 match seconds in one real one), `rich`
## (5000 of everything) and `screen`.
##
## Fingers, `id` is a card such as &"army:all". Points are viewport units, which
## are larger than pixels on a small phone (667x375 shows 728x409 of them):
##   rest(point)  a finger that lies there until its ring is full: "Next"
##   tap(id)  tap_at(point)  hold(id, seconds)  drag_card(id, to)
##   tap_tile(tile)  drag_to_tile(id, tile)  chord(held_id, other)
##   touch(finger, at, pressed)  move(finger, from, to)  for anything else
## What the player reads:
##   card(id)  line()  notices()  undo_label()  snap()
## The match:
##   spawn(type, owner, tiles from the Town Center)  place(type, owner, world)
##   remove(units)  give(amount)  look_at_place(world)  open_ground()
##   save_and_reload()  resize(size)
## Time: step(match seconds)  step_until(check, seconds)  wait(real seconds)
##   frames(count). A card is deaf for a moment when it appears or changes its
##   meaning: `await wait(0.25)` after a bar opens.

const SAVE := preload("res://scripts/main/solo_match_state.gd")

var deck: ControlDeck
var screen := Vector2i(844, 390)


func boot() -> bool:
	get_window().size = screen
	if not await super():
		return false
	deck = main.hud.deck
	await frames(10)
	return deck != null


# --- Fingers ---

func tap(id: StringName, finger: int = 0) -> void:
	expect(card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	tap_at(center(id), finger)


func tap_at(point: Vector2, finger: int = 0) -> void:
	touch(finger, point, true)
	touch(finger, point, false)


## Look at the place first: a tile outside the screen cannot be tapped.
func tap_tile(tile: Vector2i, finger: int = 0) -> void:
	tap_at(screen_of(map.tile_to_world(tile)), finger)


func hold(id: StringName, seconds: float, finger: int = 0) -> void:
	touch(finger, center(id), true)
	await wait(seconds)
	touch(finger, center(id), false)


## Down on `from`, eight steps to `to`; the finger stays down.
func drag(from: Vector2, to: Vector2, finger: int = 0) -> void:
	touch(finger, from, true)
	for part: int in 8:
		move(finger, from.lerp(to, part / 8.0), from.lerp(to, (part + 1) / 8.0))
		await get_tree().process_frame


## The quick stroke that says what comes next (up) or run (down).
func pull(from: Vector2, way: Vector2, finger: int = 0) -> void:
	touch(finger, from, true)
	for part: int in 3:
		move(finger, from + way * (part / 3.0), from + way * ((part + 1) / 3.0))
	touch(finger, from + way, false)


## From a card to a point of the screen, and up.
func rest(at: Vector2, finger: int = 0) -> void:
	# The match hardly moves meanwhile.
	var pace: float = Engine.time_scale
	Engine.time_scale = 0.2
	touch(finger, at, true)
	await wait(0.55)
	touch(finger, at, false)
	Engine.time_scale = pace


func drag_card(id: StringName, to: Vector2, finger: int = 0) -> void:
	await drag(center(id), to, finger)
	touch(finger, to, false)


func drag_to_tile(id: StringName, tile: Vector2i, finger: int = 0) -> void:
	await drag_card(id, screen_of(map.tile_to_world(tile)), finger)


## One thumb rests on a card while the other taps: a card (its id) or a point.
func chord(held: StringName, other: Variant) -> void:
	touch(0, center(held), true)
	await frames(2)
	if other is Vector2:
		tap_at(other, 1)
	else:
		tap(other, 1)
	await frames(2)
	touch(0, center(held), false)


func touch(finger: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func move(finger: int, from: Vector2, to: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = finger
	event.position = to
	event.relative = to - from
	get_viewport().push_input(event, true)


# --- What the player reads ---

func card(id: StringName) -> DeckCard:
	return deck.card(id)


## Of a card the player has seen for a moment: one that has only just come lets
## the finger through to the map. `card(id).get_global_rect()` does not wait.
func center(id: StringName) -> Vector2:
	card(id)._here_from = 0
	return card(id).get_global_rect().get_center()


func line() -> String:
	return deck.line_shown()


## The notices on the screen from left to right, "caption" or "caption / note".
func notices() -> Array[String]:
	var texts: Array[String] = []
	for id: StringName in [&"field:raid", &"field:bell", &"news:first", &"news:second"]:
		if card(id).is_visible_in_tree():
			texts.append(card(id).caption + (" / " + card(id).note if card(id).note != "" else ""))
	return texts


## What Undo would take back, "" without the pill.
func undo_label() -> String:
	return deck.undo.newest_label() if card(&"undo:last").is_visible_in_tree() else ""


## The numbers every card is drawn from, fresh.
func snap() -> Dictionary:
	main.deck_orders.refresh()
	return deck.snapshot


# --- The match ---

## A soldier or villager at a place in the world; Houses do not limit it.
func place(type: int, owner: int, world: Vector2) -> UnitBase:
	GameManager.players[owner]["max_population"] = 300
	GameManager.players[owner]["population_cap"] = 300
	var unit: UnitBase = main._spawn_unit(type, owner, world)
	expect(unit != null, "a unit was not spawned")
	return unit


## Takes units out of the match without a death.
func remove(units: Array) -> void:
	map.selection_mgr.deselect_all()
	for unit: Variant in units:
		if not is_instance_valid(unit):
			continue
		main._player_units[unit.player_owner].erase(unit)
		GameManager.remove_population(unit.player_owner, int(UnitData.UNITS[unit.unit_type].get("pop_cost", 1)))
		unit.free()


## Adds that much food, wood and gold.
func give(amount: int, owner: int = 0) -> void:
	for kind: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(owner, kind, amount)


## Saves as the game does, ends the match and starts it again from the save.
## `main`, `map`, `tc` and `deck` are new afterwards, and so is every unit.
func save_and_reload() -> void:
	var data: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
	expect(SAVE.validate(data) == "", "the save is refused: %s" % SAVE.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	var was_rich: bool = rich
	rich = false
	expect(await boot(), "the saved match does not start")
	rich = was_rich


func resize(size: Vector2i) -> void:
	get_window().size = size
	main.hud.apply_mobile_layout(Vector2(size), Rect2(Vector2.ZERO, size))
	await frames(3)


func screen_of(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func world_of(point: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * point


func look_at_place(world: Vector2) -> void:
	map.camera.position = world
	map._clamp_camera()
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	# A place where a button was a moment ago would be deaf, and this jump is not
	# the player's.
	deck._left.clear()
	map.selection_mgr._jump_ends = 0
	(main.deck_orders.handlers[&"pad"] as PadOrders).look._by_hand_at = -100000
	main.deck_orders.refresh()
	await frames(2)


## A point of the screen with free ground and nothing to pick around it.
func open_ground() -> Vector2:
	var size: Vector2 = get_viewport().get_visible_rect().size
	for y: int in range(130, int(size.y * 0.75), 15):
		for x: int in range(200, int(size.x * 0.75), 20):
			var point := Vector2(x, y)
			if [Vector2.ZERO, Vector2(45, 0), Vector2(-45, 0), Vector2(0, 45), Vector2(0, -45)].all(func(offset: Vector2) -> bool:
					var world: Vector2 = world_of(point + offset)
					return not deck.owns_point(point + offset) and map.is_tile_walkable(map.world_to_tile(world)) \
						and map.selection_mgr._get_node_at(world, true) == null and map.selection_mgr._get_resource_at(world, true) == null):
				return point
	expect(false, "no open ground on the screen")
	return Vector2.ZERO


# --- Time ---

func frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


## Real seconds: cards measure a hold in these.
func wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
