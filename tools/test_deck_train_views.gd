extends Node
## The Train bar and a building's bar on six phones: every state of a card,
## nothing overlaps, no name is cut, every target is large enough.

const SIZES: Array[Vector2] = [Vector2(633, 357), Vector2(728, 409), Vector2(740, 508), Vector2(750, 369), Vector2(844, 390), Vector2(844, 594)]
const U := UnitData.UnitType
const S := TrainOffers.State

var _failures: Array[String] = []
var _deck: ControlDeck


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	for civilization: int in CivilizationData.ORDERED_IDS:
		GameManager.selected_civilization = civilization
		for size: Vector2 in SIZES:
			get_window().size = Vector2i(size)
			_deck = ControlDeck.new()
			add_child(_deck)
			_deck.apply_layout(Rect2(Vector2.ZERO, size))
			_test_train(size)
			_test_buildings(size)
			_deck.free()
			await get_tree().process_frame
	if _failures.is_empty():
		print("[PASS] deck_train_views")
	for failure: String in _failures:
		push_error("[FAIL] deck_train_views: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_train(size: Vector2) -> void:
	var offers: Dictionary[int, Dictionary] = {
		U.VILLAGER: _offer(U.VILLAGER, S.READY, {"queued": 2, "progress": 0.5}), U.INFANTRY: _offer(U.INFANTRY, S.PRICE, {"missing": {"wood": 20}}),
		U.ARCHER: _offer(U.ARCHER, S.ROOM), U.CAVALRY: _offer(U.CAVALRY, S.BUILD, {"cost": {"wood": 120}, "missing": {}}),
		U.SIEGE: _offer(U.SIEGE, S.AGE)}
	_deck.refresh({"train": {"offers": offers, "answer": {"type": U.ARCHER}, "line": "They have 8 Warriors. Archers beat them.", "meet": "army"}})
	_deck.open_bar(&"train")
	_check_cards(size, "Train")
	_expect(_deck.card(&"train:villager").badge == "2" and _deck.card(&"train:villager").progress == 0.5, "queue and progress")
	_expect(_deck.card(&"train:infantry").missing.has("wood") and _deck.card(&"train:infantry").note.is_empty(), "a dear card keeps its price")
	_expect(_deck.card(&"train:archer").note == "No room" and _deck.card(&"train:archer").star, "no room, and the star")
	_expect(_deck.card(&"train:cavalry").caption == "Stable" and _deck.card(&"train:cavalry").plus and _deck.card(&"train:cavalry").leads_to != null, "the missing building")
	_expect(_deck.card(&"train:siege").look == DeckCard.Look.EMPTY and _deck.owns_point(_deck.card(&"train:siege").get_global_rect().get_center()), "the place of a later one")
	_expect(_deck.card(&"train:meet").note == "At army", "Meet says %s" % _deck.card(&"train:meet").note)
	_expect(_deck.line_shown().begins_with("They have 8"), "the line says %s" % _deck.line_shown())
	var meet: Rect2 = _deck.card(&"train:meet").get_global_rect()
	offers[U.CAVALRY] = _offer(U.CAVALRY, S.COMING, {"kind": TrainOffers.HOMES[U.CAVALRY]})
	_deck.refresh({"train": {"offers": offers, "answer": {}, "line": "", "meet": ""}})
	_expect(_deck.card(&"train:cavalry").note == "Coming" and not _deck.card(&"train:cavalry").plus and not _deck.card(&"train:archer").star, "on its way")
	_expect(_deck.card(&"train:meet").look == DeckCard.Look.EMPTY, "no Meet before the first soldier building")
	for index: int in [U.VILLAGER, U.INFANTRY, U.ARCHER, U.CAVALRY, U.SIEGE]:
		offers[index] = _offer(index, S.READY, {"queued": 12, "progress": 0.1})
	_deck.refresh({"train": {"offers": offers, "answer": {}, "line": "", "meet": "town"}})
	_expect(_deck.card(&"train:meet").get_global_rect() == meet, "Meet moved")
	_check_cards(size, "Train, all busy")
	_deck.close_bar()


func _test_buildings(size: Vector2) -> void:
	var upgrades: Array = []
	for id: String in ["forging", "scale_mail", "iron_casting", "chain_mail"]:
		upgrades.append(_action("research:" + id, {"research": id, "cost": {"food": 100, "gold": 50}}))
	_show({"upgrades": upgrades, "demolish": true})
	_check_cards(size, "Smithy")
	_expect(_visible() == [&"building:demolish", &"building:up_0", &"building:up_1", &"building:up_2", &"building:up_3"], "Smithy: %s" % [_visible()])
	_show({"makes": [_offer(U.VILLAGER, S.READY, {"queued": 3}), _offer(U.SCOUT, S.READY)], "upgrades": upgrades.slice(0, 2),
		"specials": [_action(Garrison.ACTION_BELL, {"active": false})], "cancel": {"what": "unit", "type": U.VILLAGER, "count": 3}})
	_check_cards(size, "Town Center")
	_expect(_visible().size() == 6 and not _deck.card(&"building:demolish").visible, "Town Center: %s" % [_visible()])
	_show({"cancel": {"what": "site"}, "specials": [_action(FoundationRescue.ACTION, {})]})
	_check_cards(size, "Site")
	_expect(_deck.card(&"building:cancel").hold == DeckCard.Hold.CONFIRM, "giving up a site needs a hold")
	_show({"makes": [_offer(U.INFANTRY, S.READY)], "demolish": true,
		"cancel": {"what": "unit", "type": U.INFANTRY, "count": 1}})
	_check_cards(size, "Barracks")
	_expect(_deck.card(&"building:cancel").hold == DeckCard.Hold.REPEAT, "Cancel last repeats")
	# A later one says when, and the next keeps its place.
	_show({"upgrades": upgrades})
	var third: Rect2 = _deck.card(&"building:up_2").get_global_rect()
	upgrades[1].merge({"block": "age", "age": 3}, true)
	_show({"upgrades": upgrades})
	_expect(_deck.card(&"building:up_1").look == DeckCard.Look.EMPTY and _deck.card(&"building:up_2").get_global_rect() == third, "an upgrade of a later age")
	for id: String in TechData.RESEARCH_DEFS.map(func(each: Dictionary) -> String: return each["id"]):
		_show({"upgrades": [_action("research:" + id, {"research": id, "cost": {"food": 100, "gold": 50}})]})
		_check_cards(size, id)


func _show(data: Dictionary) -> void:
	var full: Dictionary = {"name": "Barracks", "hp": 700, "max_hp": 1000, "makes": [], "upgrades": [], "specials": [], "cancel": {}, "demolish": false, "repair": {}, "line": ""}
	full.merge(data, true)
	_deck.refresh({"building": full})
	_deck.open_bar(&"building")


func _check_cards(size: Vector2, what: String) -> void:
	var seen: Array[Rect2] = []
	for id: StringName in _deck.panel(_deck.bar_name).cards:
		var card: DeckCard = _deck.card(id)
		if not card.visible:
			continue
		var rect: Rect2 = card.get_global_rect()
		_expect(rect.size.x >= 48.0 and rect.size.y >= 48.0, "%s %s: %s is only %s" % [what, size, id, rect.size])
		_expect(Rect2(Vector2.ZERO, size).encloses(rect), "%s %s: %s leaves the screen" % [what, size, id])
		for other: Rect2 in seen:
			_expect(not other.intersects(rect), "%s %s: %s lies on another card" % [what, size, id])
		seen.append(rect)
		# The room the card itself gives its name.
		var room: float = rect.size.x - (12.0 if card.plus else (14.0 if card.star else 3.0)) - (12.0 if not card.badge.is_empty() else 3.0)
		_expect(_text_fits(card.caption, room), "%s %s: %s is cut on %s" % [what, size, card.caption, id])
		_expect(_text_fits(card.note, rect.size.x - 6.0), "%s %s: %s is cut on %s" % [what, size, card.note, id])


## The card squeezes a line to 80% at most before it cuts it.
func _text_fits(text: String, room: float) -> bool:
	return DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x * 0.8 <= room + 0.5


func _visible() -> Array:
	return _deck.panel(&"building").cards.keys().filter(func(id: StringName) -> bool: return _deck.card(id).visible)


func _offer(type: int, state: int, more: Dictionary = {}) -> Dictionary:
	var offer: Dictionary = TrainOffers._blank(type, TrainOffers.HOMES.get(type, BuildingData.BuildingType.TOWN_CENTER))
	offer.merge({"state": state, "cost": UnitData.get_unit_cost(type, 0)}, true)
	offer.merge(more, true)
	return offer


func _action(id: String, more: Dictionary) -> Dictionary:
	var action: Dictionary = {"id": id, "cost": {}, "progress": -1.0, "icon": "", "missing": {}, "block": "", "about": "", "title": ""}
	action.merge(more, true)
	return action


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
