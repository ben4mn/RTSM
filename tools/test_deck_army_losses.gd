extends "res://tools/deck_fixture.gd"
## Soldiers die, go inside or vanish while a button is held. The order
## reaches those who are left, once, and never a Villager or a new pick. The
## buttons stay where they are and their numbers stay readable.

const T := UnitData.UnitType

var _selection: SelectionManager
var _spot: Vector2
var _marks: OrderMarks


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_army_losses"
	_selection = map.selection_mgr
	_marks = map.get_node("OrderMarks")
	await look_at_place(tc.global_position)
	await wait(0.4)
	_spot = open_ground()
	for how: String in ["dies", "goes inside", "is gone"]:
		await _test_two_thumbs(how)
		await _test_drag(how)
		await _test_home(how)
	await _test_last_soldier()
	await _test_places()
	_test_numbers()
	await _test_one_signal_one_mark()
	await _test_endpoints()


## The other thumb is on Archers when one of them is lost.
func _test_two_thumbs(how: String) -> void:
	var men: Array[Node2D] = _squad({T.ARCHER: 3, T.INFANTRY: 2})
	tap(&"army:all")
	await wait(0.2)
	touch(0, center(&"army:archer"), true)
	await wait(0.4)
	var lost: UnitBase = men[0]
	_lose(lost, how)
	tap_at(_spot, 1)
	touch(0, center(&"army:archer"), false)
	expect(_goes(men[1]) and _goes(men[2]) and men[1].attack_move, "Two thumbs: one %s and the other Archers stay" % how)
	expect(not _goes(men[3]) and not _goes(men[4]), "Two thumbs: one %s and the Warriors went too" % how)
	expect(not is_instance_valid(lost) or not lost in _selection.selected, "Two thumbs: he who %s is still picked" % how)
	_away(men)


func _test_drag(how: String) -> void:
	var men: Array[Node2D] = _squad({T.CAVALRY: 3, T.INFANTRY: 1})
	tap(&"army:all")
	await wait(0.2)
	await drag(center(&"army:cavalry"), _spot)
	expect(_marks.is_aiming(), "a dragged button draws no line")
	var lost: UnitBase = men[0]
	_lose(lost, how)
	await frames(2)
	touch(0, _spot, false)
	expect(_goes(men[1]) and _goes(men[2]) and men[1].attack_move and not _goes(men[3]), "drag: one %s and the order went wrong" % how)
	expect(not is_instance_valid(lost) or not lost in _selection.selected, "drag: he who %s is still picked" % how)
	expect(not _marks.is_aiming(), "drag: the line stays")
	_away(men)


func _test_home(how: String) -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, Vector2(700, 300))
	_selection.select_many(men)
	main.deck_orders.refresh()
	await wait(0.2)
	touch(0, center(&"army:home"), true)
	await wait(0.1)
	_lose(men[0], how)
	await wait(0.25)
	touch(0, center(&"army:home"), false)
	expect(_goes(men[1]) and _goes(men[2]) and not men[1].attack_move, "Run home: one %s and the others stay" % how)
	_away(men)


## The last soldier of a mixed pick dies under the thumb: his order dies too.
func _test_last_soldier() -> void:
	var worker: Villager = own_villagers()[0]
	for id: StringName in [&"army:infantry", &"army:home", &"army:all"]:
		var men: Array[Node2D] = _squad({T.INFANTRY: 1})
		worker.command_stop()
		_selection.select_many([men[0], worker] as Array[Node2D])
		main.deck_orders.refresh()
		await wait(0.2)
		touch(0, center(id), true)
		await wait(0.1)
		kill(men[0])
		await wait(0.35)
		if id == &"army:infantry":
			tap_at(_spot, 1)
			# Who is left is a Villager, and a tap on the map is his walk.
			expect(not worker.attack_move, "a Villager took the order of a dead Warrior")
		else:
			expect(not _goes(worker), "%s of a dead Warrior moved the Villager" % id)
		touch(0, center(id), false)
		expect(not _goes(worker) or id == &"army:infantry", "lifting %s moved the Villager" % id)
		worker.command_stop()
		_away(men)
	# A new pick by key while Run home is filling: it still means who is picked,
	# and a Villager never runs home by it.
	var men: Array[Node2D] = _squad({T.INFANTRY: 2}, Vector2(700, 300))
	_selection.select_many(men)
	main.deck_orders.refresh()
	await wait(0.2)
	touch(0, center(&"army:home"), true)
	await wait(0.1)
	_selection.select_single(worker)
	await wait(0.3)
	touch(0, center(&"army:home"), false)
	expect(not _goes(worker) and not _goes(men[0]), "Run home went on after another pick")
	_away(men)


## Every type has its place, whoever is the largest group or the only one.
func _test_places() -> void:
	var men: Array[Node2D] = _squad({T.ARCHER: 1, T.CAVALRY: 4, T.INFANTRY: 2})
	tap(&"army:all")
	await wait(0.2)
	var places: Dictionary = {}
	for id: StringName in ArmyOrders.TYPE_OF:
		places[id] = card(id).get_global_rect()
	expect(card(&"army:cavalry").badge == "4", "4 Horsemen read %s" % card(&"army:cavalry").badge)
	for index: int in [1, 2, 3]:
		kill(men[index])
	await wait(0.3)
	main.deck_orders.refresh()
	expect(card(&"army:cavalry").badge == "1", "after three deaths it reads %s" % card(&"army:cavalry").badge)
	kill(men[0])
	await wait(0.3)
	main.deck_orders.refresh()
	for id: StringName in places:
		expect(card(id).get_global_rect() == places[id], "%s moved" % id)
	# A finger that lands where the Archers were does nothing to the map or the pick.
	var picked: Array = _selection.selected.duplicate()
	tap_at((places[&"army:archer"] as Rect2).get_center())
	expect(_selection.selected == picked and picked.all(func(unit: UnitBase) -> bool: return not _goes(unit)), "the empty place of the Archers gave an order")
	_away(men)


## Up to a full army of one type on the smallest phone.
func _test_numbers() -> void:
	for size: Vector2 in [Vector2(667, 375), Vector2(594, 368), Vector2(844, 390)]:
		deck.apply_layout(Rect2(Vector2.ZERO, size))
		for id: StringName in ArmyOrders.TYPE_OF:
			var pad: DeckCard = card(id)
			for count: int in [9, 20, 99, 188]:
				var width: float = DeckCard.FACE.get_string_size(str(count), HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x
				expect(width <= pad.size.x * 0.44, "%s: %d does not fit on %s" % [size, count, id])


func _test_one_signal_one_mark() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3, T.ARCHER: 3})
	await wait(0.2)
	var heard: Array[int] = [0]
	var count: Callable = func(_units: Array[Node2D]) -> void: heard[0] += 1
	_selection.selection_changed.connect(count)
	tap(&"army:all")
	expect(heard[0] == 1, "Army told %d new picks" % heard[0])
	await wait(0.2)
	tap(&"army:archer")
	expect(heard[0] == 2, "Archers told %d new picks" % (heard[0] - 1))
	tap(&"army:archer")
	expect(heard[0] == 2, "the same pick again was told")
	_selection.selection_changed.disconnect(count)
	# One ring where the order went answers it, not a tap that ordered nothing.
	VFX.mark_headless = true
	await wait(0.6)
	expect(_order_rings() == 0, "the ring of an old order stays")
	tap_at(_spot)
	expect(_order_rings() == 1 and _marks.get("_left") <= 0.0, "an order has %d rings" % _order_rings())
	await wait(0.6)
	_selection.deselect_all()
	tap_at(_spot)
	expect(_order_rings() == 0 and _marks.get("_left") <= 0.0, "a tap with nobody picked draws a ring")
	VFX.mark_headless = false
	_away(men)


func _order_rings() -> int:
	return get_tree().current_scene.get_children().filter(func(node: Node) -> bool: return node is VFX.OrderMarker and not node.is_queued_for_deletion()).size()


## Twelve men sent to one place stand on twelve places, all of them to be reached.
func _test_endpoints() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 8, T.CAVALRY: 4})
	tap(&"army:all")
	tap_at(_spot)
	var ends: Dictionary[Vector2i, bool] = {}
	for unit: UnitBase in men:
		var tile: Vector2i = map.world_to_tile(unit.move_target)
		expect(map.is_tile_walkable(tile), "a soldier is sent into a wall at %s" % tile)
		expect(Vector2(tile).distance_to(Vector2(map.world_to_tile(world_of(_spot)))) <= 5.0, "a soldier is sent far from the finger")
		ends[Vector2i(unit.move_target)] = true
	expect(ends.size() == men.size(), "%d men share %d places" % [men.size(), ends.size()])
	_away(men)


# --- Helpers ---

func _squad(kinds: Dictionary, offset: Vector2 = Vector2(60, 110)) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for type: int in kinds:
		for index: int in kinds[type]:
			var unit: UnitBase = place(type, 0, tc.global_position + offset + Vector2(men.size() % 4 * 26, floori(men.size() / 4.0) * 22))
			unit.set_process(false)
			men.append(unit)
	main.deck_orders.refresh()
	return men


func _lose(unit: UnitBase, how: String) -> void:
	match how:
		"dies": kill(unit)
		"goes inside": Garrison.enter(tc, unit)
		"is gone":
			main._player_units[0].erase(unit)
			unit.free()


func _goes(unit: UnitBase) -> bool:
	return unit.current_state == UnitBase.State.MOVING


func _away(men: Array[Node2D]) -> void:
	Garrison.ungarrison(tc)
	var left: Array = []
	for unit: Variant in men:
		if is_instance_valid(unit):
			left.append(unit)
	remove(left)
	main.deck_orders.refresh()
