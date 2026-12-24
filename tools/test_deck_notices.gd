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
	await _test_next_news()
	await _test_under_a_pause()
	await _test_horn()


func _test_one_tap() -> void:
	await _tell("Fight won: 4 down, 1 lost. Best: Archer, 2.")
	tap(RESULT)
	expect(_seen == 1, "one tap on the result acted %d times" % _seen)
	expect(_orders == 0 and map.selection_mgr.selected.size() == 3, "the tap reached the map")


func _test_let_go() -> void:
	await _tell("Fight won: 5 down, 1 lost. Best: Archer, 3.")
	await drag_card(RESULT, center(RESULT) + Vector2(0, 90))
	expect(_seen == 0 and _orders == 0, "a finger that slid off acted: seen %d, orders %d" % [_seen, _orders])
	var event := InputEventScreenTouch.new()
	event.position = center(RESULT)
	touch(0, event.position, true)
	event.canceled = true
	get_viewport().push_input(event, true)
	await frames(2)
	expect(_seen == 0 and _orders == 0, "a touch taken by the system acted")


## It leaves under the finger, or just before the finger lands.
func _test_late() -> void:
	await _tell("Fight won: 6 down, 1 lost. Best: Archer, 4.")
	var spot: Vector2 = center(RESULT)
	touch(0, spot, true)
	await _gone()
	touch(0, spot, false)
	expect(_seen == 0 and _orders == 0, "lifting from a result that has left acted: seen %d, orders %d" % [_seen, _orders])
	await wait(0.6)
	await _tell("Fight won: 7 down, 1 lost. Best: Archer, 5.")
	await _gone()
	tap_at(spot)
	await frames(2)
	expect(_seen == 0 and _orders == 0, "a tap just too late sent the soldiers: seen %d, orders %d" % [_seen, _orders])
	await wait(0.7)
	tap_at(spot)
	await frames(2)
	expect(_orders == 1, "the place of the result never becomes map again")
	_orders = 0
	map.selection_mgr.select_many(_men)


func _test_next_news() -> void:
	await _tell("Fight won: 8 down, 1 lost. Best: Archer, 6.")
	var spot: Vector2 = center(RESULT)
	_rules().offer("Loom is ready", "research", NoticeRules.OTHER)
	await _gone()
	expect(card(RESULT).caption == "Loom is ready", "the next news is %s" % card(RESULT).caption)
	tap_at(spot)
	await frames(2)
	expect(_seen == 0 and _orders == 0, "a tap on the result that has just become other news: seen %d, orders %d" % [_seen, _orders])
	await wait(0.7)
	tap_at(spot)
	await frames(2)
	expect(_orders == 0, "a tap on news became an order for the ground behind it")
	_orders = 0


func _test_under_a_pause() -> void:
	await _tell("Fight won: 9 down, 1 lost. Best: Archer, 7.")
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
	for entry: Dictionary in _rules()._news.filter(func(entry: Dictionary) -> bool: return entry["rank"] == NoticeRules.FIGHT):
		entry["shown"] = NoticeRules.SHOW_MSEC
	for frame: int in 200:
		await get_tree().process_frame
		if not _rules()._on_screen.any(func(entry: Dictionary) -> bool: return entry["rank"] == NoticeRules.FIGHT):
			break
	main.deck_orders.refresh()
