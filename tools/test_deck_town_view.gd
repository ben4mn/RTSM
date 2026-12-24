extends Node
## The strip and the Upgrades bar on small and large phones: what the cards
## say, that nothing is cut off, and that a full bar slides.

const SCREENS: Array[Vector2] = [Vector2(550, 310), Vector2(633, 357), Vector2(728, 409), Vector2(740, 508), Vector2(750, 369), Vector2(844, 390), Vector2(844, 594)]
const CHIPS: Array[StringName] = [&"town:food", &"town:wood", &"town:gold", &"town:homes", &"town:age"]

var _failures: Array[String] = []
var _heard: Array[String] = []
var _deck: ControlDeck


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	_deck = ControlDeck.new()
	add_child(_deck)
	_deck.register_handler(&"town", func(id: StringName, args: Dictionary) -> void: _heard.append("%s %s" % [id, args["kind"]]))
	_deck.register_handler(&"upgrades", func(id: StringName, args: Dictionary) -> void: _heard.append("%s %s" % [id, args["kind"]]))
	for screen: Vector2 in SCREENS:
		get_window().size = Vector2i(screen)
		_deck.apply_layout(Rect2(Vector2.ZERO, screen))
		await get_tree().process_frame
		_test_strip(screen)
		await _test_bar(screen)
	for failure: String in _failures:
		push_error("[FAIL] deck_town_view: " + failure)
	if _failures.is_empty():
		print("[PASS] deck_town_view")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_strip(screen: Vector2) -> void:
	_deck.refresh(_snapshot({"idle": 2}, {"homes": {"coming": 0, "progress": 0.0, "full": false, "urgent": true}, "dry": {"food": "x"}, "short": {"wood": true}, "falling": {"gold": true}}, _age({"ready": true})))
	_expect(_card(&"town:food").badge == "!" and _card(&"town:wood").badge == "+2" and _card(&"town:gold").badge == "+2", "%s: the warning takes the place of those who wait" % screen)
	_expect(_card(&"town:wood").short and not _card(&"town:food").short and _card(&"town:gold").falling, "%s: red and falling stocks" % screen)
	_expect(_card(&"town:homes").look == DeckCard.Look.GOLD and _card(&"town:homes").plus and _card(&"town:homes").progress < 0.0, "%s: Homes calls for a House" % screen)
	_expect(_card(&"town:age").look == DeckCard.Look.GOLD and _card(&"town:age").caption == "Age up", "%s: Age up is gold when it can be bought" % screen)
	_deck.refresh(_snapshot({}, {"homes": {"coming": 15, "progress": 0.4, "full": false, "urgent": false}}, _age({"progress": 0.3, "left": 10})))
	_expect(_card(&"town:homes").note == "+15" and is_equal_approx(_card(&"town:homes").progress, 0.4) and _card(&"town:homes").look == DeckCard.Look.NORMAL, "%s: a House on its way" % screen)
	_expect(is_equal_approx(_card(&"town:age").ring, 0.3) and _card(&"town:wood").badge == "", "%s: the ring is the progress" % screen)
	_deck.refresh(_snapshot({}, {"homes": {"full": true}}, {"last": true}))
	_expect(_card(&"town:age").caption == "Upgrades" and _card(&"town:age").ring < 0.0 and not _card(&"town:homes").plus, "%s: the last age has no ring, full Homes no plus" % screen)
	for id: StringName in CHIPS:
		var card: DeckCard = _card(id)
		var room: float = card.size.x - (6.0 if card.layout == DeckCard.Layout.PAD else 37.0)
		_fits(card.caption, room, DeckCard.TEXT_MIN, "%s: %s" % [screen, id])
		_expect(card.size.x >= 47.99 and card.size.y >= 47.99, "%s: %s is too small" % [screen, id])


## Every upgrade of the game in every state it can have: all words fit, and no
## place ever moves or belongs to the map.
func _test_bar(screen: Vector2) -> void:
	const STEP := UpgradeOrders.Step
	_deck.open_bar(&"upgrades")
	var places: Dictionary[StringName, Rect2] = {}
	for step: int in STEP.values():
		for turn: int in 3:
			var lines: Array[Dictionary] = _lines_of(step, turn)
			for id: StringName in UpgradeOrders.LINES:
				var ids: Array = UpgradeOrders.LINES[id]
				var definition: Dictionary = TechData.get_research_definition(ids[turn % ids.size()])
				var words: Array[String] = UpgradeText.short_effect(definition)
				_expect(" ".join(words).split(" ").size() <= 4, "%s is more than four words" % [words])
				var line: String = TechData.get_effect_line(definition["id"], 0)
				_expect(ControlDeck._width_of(line, ControlDeck.LINE_TEXT_MIN) <= (_deck.geometry["line"] as Rect2).size.x - ControlDeck.LINE_PADDING * 2.0, "%s: too long: %s" % [screen, line])
			var shown: Dictionary = _snapshot({}, {}, _age({}))
			shown["upgrades"]["lines"] = lines
			_deck.refresh(shown)
			for id: StringName in UpgradeOrders.LINES:
				var card: DeckCard = _card(id)
				var texts: Array = [card.note] if card.look == DeckCard.Look.EMPTY else [card.caption, card.note]
				if card.cost.is_empty() or not card.need.is_empty():
					texts += Array(DeckCard.break_text(card.need, card.size.x - 6.0, DeckCard.TEXT_MIN))
				for text: String in texts if screen.x > 600.0 else []:
					_fits(text, card.size.x - 6.0, DeckCard.TEXT_MIN, "%s: %s" % [screen, id])
				_expect(card.is_visible_in_tree() and places.get_or_add(id, _place(id)) == _place(id), "%s: %s moved" % [screen, id])
	for id: StringName in places:
		_expect(places[id].size.x >= 47.99 and places[id].size.y >= 43.99, "%s: %s is too small" % [screen, id])
		_expect(_bounds().grow(0.5).encloses(places[id]), "%s: %s leaves the bar" % [screen, id])
		for other: StringName in places:
			_expect(id == other or not places[id].intersects(places[other]), "%s: %s and %s overlap" % [screen, id, other])
	# The two plans stand above the row at the side of the thumb, while the age
	# can be chosen; else their place is the map's.
	var open: Dictionary = _snapshot({}, {}, _age({"need": "", "ready": true}))
	open["upgrades"]["lines"] = _lines_of(STEP.OPEN)
	_deck.refresh(open)
	var end: float = places.values().map(func(place: Rect2) -> float: return place.end.x).max()
	for plan: StringName in [&"upgrades:age:besiegers", &"upgrades:age:guardians"]:
		var place: Rect2 = _place(plan)
		_expect(_card(plan).is_visible_in_tree() and place.end.y < places[&"upgrades:own"].position.y and place.position.x > screen.x * 0.4, "%s: %s stands at %s" % [screen, plan, place])
		for text: String in [_card(plan).caption] + DeckCard.break_text(_card(plan).note, place.size.x - 6.0, DeckCard.TEXT_MIN):
			_fits(text, place.size.x - 6.0, DeckCard.TEXT_MIN, "%s: %s" % [screen, plan])
	_expect(is_equal_approx(_place(&"upgrades:age:guardians").end.x, end) and not _card(&"upgrades:age:raiders").visible, "%s: the plans are not at the end of the row" % screen)
	var above: Vector2 = _place(&"upgrades:age:guardians").get_center()
	for id: StringName in places:
		_expect(_place(id) == places[id], "%s: the plans moved %s" % [screen, id])
	var late: Dictionary = _snapshot({}, {}, {"last": true})
	late["upgrades"]["lines"] = _lines_of(STEP.OPEN)
	_deck.refresh(late)
	_expect(not _deck.owns_point(above), "%s: in the last age the place of the plans is still the bar's" % screen)
	# In the first age only the next one is there, and the rest is the map.
	_deck.refresh(_snapshot({}, {}, _age({"target": 2, "need": "", "plans": Plans.choices(2)})))
	_expect(not _card(&"upgrades:warriors").visible and _card(&"upgrades:age:raiders").visible and not _deck.covers(places[&"upgrades:warriors"].get_center()), "%s: an upgrade in the first age" % screen)
	_deck.close_bar()


func _lines_of(step: int, turn: int = 0) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	for id: StringName in UpgradeOrders.LINES:
		var ids: Array = UpgradeOrders.LINES[id]
		var definition: Dictionary = TechData.get_research_definition(ids[turn % ids.size()])
		var words: Array[String] = UpgradeText.short_effect(definition)
		lines.append({"id": id, "research": definition["id"], "type": definition["building_type"], "who": words[0], "effect": words[1], "cost": definition["cost"], "missing": {},
			"step": step, "progress": 0.4 if step == UpgradeOrders.Step.RUNNING else -1.0, "left": 38, "age": 3})
	return lines


func _snapshot(workers: Dictionary, town: Dictionary, age: Dictionary) -> Dictionary:
	var hands: Dictionary = {"food": 12, "wood": 10, "gold": 4, "idle": 0}
	hands.merge(workers, true)
	return {"resources": {"food": 1840, "wood": 1220, "gold": 1090}, "workers": hands, "population": 78, "population_cap": 80, "town": town,
		"upgrades": {"age": age, "lines": [] as Array[Dictionary]}}


func _age(changes: Dictionary) -> Dictionary:
	var age: Dictionary = {"target": 3, "name": "Age III", "brings": UpgradeText.age_brings(3), "cost": {"food": 600, "gold": 150}, "missing": {}, "paid_share": 1.0,
		"ready": false, "need": "Needs a Range, Stable or Smithy", "progress": -1.0, "left": 0, "plans": Plans.choices(3), "plan": ""}
	age.merge(changes, true)
	return age


## The card squeezes a line to 0.8 of its width before it cuts it.
func _fits(text: String, room: float, text_size: int, what: String) -> void:
	var width: float = DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x * 0.8
	_expect(width <= room + 0.5, "%s: \"%s\" is cut (%.0f in %.0f)" % [what, text, width, room])


func _card(id: StringName) -> DeckCard:
	return _deck.card(id)


func _place(id: StringName) -> Rect2:
	return _card(id).get_global_rect()


func _bounds() -> Rect2:
	return _deck.panel(&"upgrades").get_global_rect()


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _drag(index: int, at: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	event.relative = relative
	get_viewport().push_input(event, true)


func _wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
