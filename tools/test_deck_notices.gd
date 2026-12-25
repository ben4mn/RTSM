extends "res://tools/deck_fixture.gd"
## The result of a fight is a button that comes and goes over the map. A thumb
## that is late for it, or slides off, must never send the picked soldiers.

const RESULT := &"news:first"

var _men: Array[Node2D] = []
var _seen: int = 0
var _orders: int = 0


func run_cases() -> void:
	case_name = "deck_notices"
	map.selection_mgr.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: _orders += 1)
	for index: int in 3:
		_men.append(place(UnitData.UnitType.INFANTRY, 0, tc.global_position + Vector2(150 + index * 25, 260)))
	map.selection_mgr.select_many(_men)
	await look_at_place(tc.global_position + Vector2(0, 200))
	await _test_one_tap()
	await _test_let_go()
	await _test_late()
	await _test_its_place()
	await _test_next_news()
	await _test_a_second_beside_it()
	await _test_under_a_pause()
	await _test_horn()
	await _test_aside()


func _test_one_tap() -> void:
	await _tell("You lost 1, they lost 4. Fight won. Best: Archer, 2 kills.")
	tap(RESULT)
	expect(_seen == 1, "one tap on the result acted %d times" % _seen)
	expect(_orders == 0 and map.selection_mgr.selected.size() == 3, "the tap reached the map")


func _test_let_go() -> void:
	await _tell("You lost 1, they lost 5. Fight won. Best: Archer, 3 kills.")
	await drag_card(RESULT, center(RESULT) + Vector2(0, 90))
	expect(_seen == 0 and _orders == 0, "a finger that slid off acted: seen %d, orders %d" % [_seen, _orders])
	var event := InputEventScreenTouch.new()
	event.position = center(RESULT)
	touch(0, event.position, true)
	event.canceled = true
	get_viewport().push_input(event, true)
	await frames(2)
	expect(_seen == 0 and _orders == 0, "a touch taken by the system acted")


## It leaves under the finger, or just before the finger lands: half a second long
## it still answers as what the finger saw.
func _test_late() -> void:
	await _tell("You lost 1, they lost 6. Fight won. Best: Archer, 4 kills.")
	var spot: Vector2 = center(RESULT)
	touch(0, spot, true)
	await _gone()
	touch(0, spot, false)
	expect(_seen == 1 and _orders == 0, "lifting from a result that has just left: seen %d, orders %d" % [_seen, _orders])
	await wait(0.6)
	await _tell("You lost 1, they lost 7. Fight won. Best: Archer, 5 kills.")
	await _gone()
	tap_at(spot)
	await frames(2)
	expect(_seen == 1 and _orders == 0, "a tap just too late: seen %d, orders %d" % [_seen, _orders])
	await wait(1.3)
	tap_at(spot)
	await frames(2)
	expect(_orders == 1, "the place of the result never becomes map again")
	_orders = 0
	map.selection_mgr.select_many(_men)


## It has answered for half a second after its time: soon after that its place is map again.
func _test_its_place() -> void:
	await wait(0.6)
	await _tell("You lost 1, they lost 7. Fight won. Best: Archer, 5 kills.")
	var spot: Vector2 = center(RESULT)
	await _gone()
	for frame: int in 120:
		if not card(RESULT).is_visible_in_tree():
			break
		await get_tree().process_frame
	expect(not card(RESULT).is_visible_in_tree() and deck.owns_point(spot), "the result goes, and at once its place is the map's")
	await wait(0.5)
	expect(not deck.owns_point(spot), "half a second after it has gone its place is still deaf")


func _test_next_news() -> void:
	await _tell("You lost 1, they lost 8. Fight won. Best: Archer, 6 kills.")
	var spot: Vector2 = center(RESULT)
	_rules().offer("Loom is ready", "research", NoticeRules.OTHER)
	await _gone()
	expect(card(RESULT).caption == "Loom is ready", "the next news is %s" % card(RESULT).caption)
	tap_at(spot)
	await frames(2)
	expect(_seen == 1 and _orders == 0, "a tap on the result that has just become other news: seen %d, orders %d" % [_seen, _orders])
	await wait(0.7)
	tap_at(spot)
	await frames(2)
	expect(_orders == 0, "a tap on news became an order for the ground behind it")
	expect(_seen == 1, "half a second later the new news still answers as the old")
	_orders = 0


## Other news makes a wide result narrower: the thumb on its way to the right part of it
## does not set off what has come up there.
func _test_a_second_beside_it() -> void:
	await _tell("You lost 10 Warriors, they lost 14. Fight won. Best: Archer, 7 kills.")
	var lane: NoticeLane = card(RESULT).get_parent() as NoticeLane
	var spot: Vector2 = lane._second.position + Vector2(14, lane._second.size.y * 0.5)
	expect(card(RESULT).get_global_rect().has_point(spot), "fixture: the result ends at %s, before %s" % [card(RESULT).get_global_rect().end, spot])
	var led: Array[int] = [0]
	_rules().offer("They took a shrine", "gold", NoticeRules.OTHER, "", func() -> void: led[0] += 1)
	for frame: int in 300:
		await get_tree().process_frame
		if card(&"news:second").is_visible_in_tree():
			break
	expect(card(&"news:second").get_global_rect().has_point(spot), "fixture: no second news there: %s" % [notices()])
	tap_at(spot)
	await frames(2)
	expect(led[0] == 0 and _orders == 0, "a tap on the wide result set off its new neighbour %d times, orders %d" % [led[0], _orders])
	await wait(0.6)
	tap_at(spot)
	await frames(2)
	expect(led[0] == 1, "half a second later the second news does not answer")


func _test_under_a_pause() -> void:
	await _tell("You lost 1, they lost 9. Fight won. Best: Archer, 7 kills.")
	main._on_pause_requested()
	await frames(3)
	tap_at(center(RESULT))
	expect(_seen == 0 and _orders == 0, "a notice answers under the pause menu")
	main._on_resume_requested()


## The horn and three smaller things in the same second: it comes first, and
## for as long as the army needs to get here nothing takes its place.
func _test_horn() -> void:
	await _gone()
	await wait(0.7)
	for text: String in ["A rival scout stole a sheep", "Shrine taken +100 wood", "Research complete: Bow Saw!"]:
		main.hud.show_notification(text, Color.WHITE, 6.0)
	deck.panel(ControlDeck.MINIMAP_AREA).get_node("WarHorn").sound(tc.global_position + Vector2(3000, 0))
	await wait(0.7)
	expect(card(RESULT).caption == "War horn from the east", "the row says %s" % [notices()])
	expect(deck.panel(ControlDeck.MINIMAP_AREA).get_node("WarHorn").visible, "the minimap has no arrow")
	await wait(5.6)
	expect(card(RESULT).is_visible_in_tree() and card(RESULT).caption == "War horn from the east", "after six seconds the row says %s" % [notices()])


## Small news nobody asked for never wipes the answer to a touch.
func _test_aside() -> void:
	deck.say("Settlers chosen.")
	main.hud.show_notification("1 sheep walks home.")
	main.hud.show_notification("Boar felled · 400 food")
	expect(line() == "Settlers chosen.", "small news wipes an answer: '%s'" % line())
	var after: Array[String] = []
	for part: int in 20:
		await wait(0.2)
		if line() != "Settlers chosen." and line() not in after:
			after.append(line())
	expect("Boar felled. 400 food." in after and not "1 sheep walks home." in after, "after the answer, the newest small news: %s" % [after])
	deck.say("", 0.0)
	# Too old by the time the line is free: it is gone.
	deck.say("Settlers chosen.", FieldOrders.ASIDE_MSEC / 1000.0 + 0.6)
	main.hud.show_notification("1 sheep walks home.")
	await wait(FieldOrders.ASIDE_MSEC / 1000.0 + 1.2)
	expect(not deck.is_saying(), "old small news still comes: '%s'" % line())
	main.hud.show_notification("2 sheep walk home.")
	expect(line() == "2 sheep walk home.", "with a free line it says '%s'" % line())
	deck.say("", 0.0)
	main.hud.show_notification("Boar felled · 400 food")
	expect(line() == "Boar felled. 400 food.", "with a free line it says '%s'" % line())


# --- Help ---

func _rules() -> NoticeRules:
	return main.deck_orders.handlers[&"field"].notices


func _tell(text: String) -> void:
	_seen = 0
	_orders = 0
	await _gone()
	main.hud.show_notification(text, Color.WHITE, 6.0, func() -> void: _seen += 1)
	await wait(0.7)
	expect(card(RESULT).is_visible_in_tree() and card(RESULT).caption == text.get_slice(". ", 0), "the row says %s" % [notices()])


## The result's time is over.
func _gone() -> void:
	# Alone in the row a result stands first.
	_rules()._news.assign(_rules()._news.filter(func(entry: Dictionary) -> bool: return entry["rank"] == NoticeRules.FIGHT or entry not in _rules()._on_screen))
	for entry: Dictionary in _rules()._news.filter(func(entry: Dictionary) -> bool: return entry["rank"] == NoticeRules.FIGHT):
		entry["shown"] = NoticeRules.SHOW_MSEC
	for frame: int in 200:
		await get_tree().process_frame
		if not _rules()._on_screen.any(func(entry: Dictionary) -> bool: return entry["rank"] == NoticeRules.FIGHT):
			break
	main.deck_orders.refresh()
