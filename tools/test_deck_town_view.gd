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


## The cards stand still while the bar is open and settle when it opens again.
func _reopen(snapshot: Dictionary) -> void:
	_deck.close_bar()
	_deck.refresh(snapshot)
	_deck.open_bar(&"upgrades")


func _test_bar(screen: Vector2) -> void:
	var rows: Array[Dictionary] = []
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		var words: Array[String] = UpgradeText.short_effect(definition)
		_expect(" ".join(words).split(" ").size() <= 3, "%s is more than three words" % [words])
		var line: String = TechData.get_effect_line(definition["id"], 0)
		_expect(DeckCard.FACE.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, ControlDeck.LINE_TEXT_MIN).x <= (_deck.geometry["line"] as Rect2).size.x, "%s: too long: %s" % [screen, line])
		rows.append({"id": definition["id"], "who": words[0], "effect": words[1], "cost": definition["cost"], "missing": {}, "progress": -1.0})
	var first := StringName("upgrades:" + rows[0]["id"])
	var few: Dictionary = _snapshot({}, {}, _age({}))
	var fitting: int = (int(_deck.geometry["columns"]) - 2) * 2
	few["upgrades"]["rows"] = rows.slice(0, fitting)
	_deck.open_bar(&"upgrades")
	_deck.refresh(few)
	var places: Array[Rect2] = [_place(&"upgrades:age")]
	for row: Dictionary in rows.slice(0, fitting):
		places.append(_place(StringName("upgrades:" + row["id"])))
	for index: int in places.size():
		_expect(places[index].size.x >= 47.99 and places[index].size.y >= 47.99, "%s: card %d is too small" % [screen, index])
		_expect(_bounds().encloses(places[index]), "%s: card %d leaves the bar" % [screen, index])
		for other: int in index:
			_expect(not places[index].intersects(places[other]), "%s: cards %d and %d overlap" % [screen, index, other])
	_expect(places[0].size.x > places[1].size.x * 1.9 and places[0].size.y > places[1].size.y * 1.9, "%s: the next age is two places wide and both rows high" % screen)
	for age: int in [2, 3]:
		for text: String in DeckCard.break_text(UpgradeText.age_brings(age), places[0].size.x - 6.0, 15):
			_fits(text, places[0].size.x - 6.0, 15, "%s: age %d" % [screen, age])
	for index: int in fitting:
		var card: DeckCard = _card(StringName("upgrades:" + rows[index]["id"]))
		for text: String in [card.caption, card.note] + DeckCard.break_text(card.need, card.size.x - 6.0, DeckCard.TEXT_MIN):
			_fits(text, card.size.x - 6.0, DeckCard.TEXT_MIN, "%s: %s" % [screen, card.id])
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		_expect(definition["building_type"] in UpgradesBar.SITES + [BuildingData.BuildingType.TOWN_CENTER], "%s has no card for its building" % definition["id"])
	# The card of a missing building: all its words fit.
	few["upgrades"]["rows"] = rows.slice(0, 1)
	few["upgrades"]["sites"] = []
	for type: int in [BuildingData.BuildingType.BLACKSMITH, BuildingData.BuildingType.RESOURCE_CAMP, BuildingData.BuildingType.ARCHERY_RANGE]:
		few["upgrades"]["sites"].append({"type": type, "count": 8, "cost": {"wood": 120}, "missing": {}, "progress": -1.0})
	_reopen(few)
	for site: Dictionary in few["upgrades"]["sites"]:
		var needed: DeckCard = _card(StringName(UpgradesBar.SITE + str(site["type"])))
		_expect(needed.visible and needed.plus and needed.need == "8 upgrades", "%s: %s says %s" % [screen, needed.id, needed.need])
		_fits(needed.caption, needed.size.x - 15.0, DeckCard.TEXT_MIN, "%s: %s" % [screen, needed.id])
		_fits(needed.need, needed.size.x - 6.0, DeckCard.TEXT_MIN, "%s: %s" % [screen, needed.id])
	few["upgrades"].erase("sites")
	# With one upgrade the rest of the row belongs to the map.
	few["upgrades"]["rows"] = rows.slice(0, 1)
	_reopen(few)
	_expect(_bounds().encloses(_place(first)) and not _bounds().intersects(places[3]), "%s: empty places take touches" % screen)
	# More than fit: the last one is cut, and a finger slides to the rest.
	few["upgrades"]["rows"] = rows
	_reopen(few)
	await _wait(0.25)
	var window: Rect2 = (_deck.panel(&"upgrades").get_node("Window") as Control).get_global_rect()
	_expect(rows.any(func(row: Dictionary) -> bool: return _visible(row) and _place(StringName("upgrades:" + row["id"])).end.x > window.end.x + 8.0), "%s: nothing tells that there is more" % screen)
	_expect(not _visible(rows.back()), "%s: the last one cannot be in view yet" % screen)
	_heard.clear()
	var from: Vector2 = _place(first).get_center()
	for slide: int in 8:
		_touch(0, window.get_center(), true)
		for step: int in 10:
			_drag(0, window.get_center() - Vector2(12.0 * (step + 1), 0), Vector2(-12, 0))
		_touch(0, window.get_center() - Vector2(120, 0), false)
	_expect(_heard.is_empty(), "%s: sliding bought something: %s" % [screen, _heard])
	_expect(_visible(rows.back()) and _place(StringName("upgrades:" + rows.back()["id"])).end.x <= window.end.x + 0.5, "%s: the last one never came into view" % screen)
	_expect(_place(first).get_center().x < from.x - 40.0 and not _card(first).visible, "%s: the first one did not leave" % screen)
	var last := StringName("upgrades:" + rows.back()["id"])
	_touch(0, _place(last).get_center(), true)
	_touch(0, _place(last).get_center(), false)
	_expect(_heard == ["%s tap" % last], "%s: a tap after sliding: %s" % [screen, _heard])
	# In the last age its card is gone and the others use its places.
	var late: Dictionary = _snapshot({}, {}, {"last": true})
	late["upgrades"]["rows"] = rows.slice(0, 4)
	_reopen(late)
	_expect(not _card(&"upgrades:age").visible and _place(first).position.is_equal_approx(places[0].position), "%s: the last age leaves a hole" % screen)
	_deck.close_bar()


func _snapshot(workers: Dictionary, town: Dictionary, age: Dictionary) -> Dictionary:
	var hands: Dictionary = {"food": 12, "wood": 10, "gold": 4, "idle": 0}
	hands.merge(workers, true)
	return {"resources": {"food": 1840, "wood": 1220, "gold": 1090}, "workers": hands, "population": 78, "population_cap": 80, "town": town,
		"upgrades": {"age": age, "rows": []}}


func _age(changes: Dictionary) -> Dictionary:
	var age: Dictionary = {"target": 3, "name": "Age III", "brings": UpgradeText.age_brings(3), "cost": {"food": 600, "gold": 150}, "missing": {}, "paid_share": 1.0,
		"ready": false, "need": "Needs a Range, Stable or Smithy", "progress": -1.0, "left": 0}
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


func _visible(row: Dictionary) -> bool:
	return _card(StringName("upgrades:" + row["id"])).visible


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
