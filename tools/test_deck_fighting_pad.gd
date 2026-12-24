extends Node
## The squad pad by itself, at three screens: places, touches, looks, reports,
## and what stands there while nobody is picked.

const SIZES: Array[Vector2] = [Vector2(633, 357), Vector2(740, 508), Vector2(844, 390)]
const T := UnitData.UnitType

var _failures: Array[String] = []
var _heard: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	for size: Vector2 in SIZES:
		get_window().size = Vector2i(size)
		var deck := ControlDeck.new()
		add_child(deck)
		deck.apply_layout(Rect2(Vector2.ZERO, size))
		deck.register_handler(&"army", func(id: StringName, args: Dictionary) -> void: _heard.append([id, args["kind"]]))
		await _check_pad(deck, "%dx%d" % [size.x, size.y])
		deck.free()
	if _failures.is_empty():
		print("[PASS] deck_fighting_pad")
	for failure: String in _failures:
		push_error("[FAIL] deck_fighting_pad: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_pad(deck: ControlDeck, at: String) -> void:
	var pad: SquadPad = deck.panel(&"squad")
	deck.refresh(_snapshot(0, {}))
	_expect(not pad.visible and pad.get_bounds().is_empty(), "%s: the pad shows with nobody picked" % at)
	# One kind and nobody picked: only Save hurt, and only for the hurt.
	deck.refresh(_snapshot(0, {T.ARCHER: [2, 0, 2]}))
	_expect(not pad.visible, "%s: one kind of soldiers already brings the pad" % at)
	deck.refresh(_snapshot(0, {T.ARCHER: [2, 0, 2]}, 1))
	_expect(pad.cards[&"army:hurt"].is_visible_in_tree() and not pad.cards[&"army:archer"].visible, "%s: Save hurt alone" % at)
	deck.refresh(_snapshot(0, {T.ARCHER: [2, 0, 2]}))
	_expect(pad.cards[&"army:hurt"].is_visible_in_tree() and pad.cards[&"army:hurt"].look == DeckCard.Look.GREY, "%s: Save hurt goes under the thumb" % at)
	await _wait(2.1)
	deck.refresh(_snapshot(0, {T.ARCHER: [2, 0, 2]}))
	await _wait(0.25)
	_expect(not pad.visible, "%s: Save hurt never goes" % at)
	deck.refresh(_snapshot(5, {T.ARCHER: [2, 2, 2], T.INFANTRY: [3, 3, 3]}, 2))
	_expect(pad.is_visible_in_tree(), "%s: the pad is missing" % at)
	# Deaf while it appears, then it answers.
	_heard.clear()
	_press(deck, &"army:archer")
	_expect(_heard.is_empty(), "%s: the pad answered while it appeared: %s" % [at, _heard])
	await _wait(0.15)
	_press(deck, &"army:archer")
	_expect(_heard == [[&"army:archer", &"down"]], "%s: a type acts when the finger lands: %s" % [at, _heard])
	# Types one does not have leave their place to the map.
	_expect(not pad.cards[&"army:siege"].visible and not deck.owns_point((deck.geometry["squad_siege"] as Rect2).get_center()), "%s: Siege covers the map" % at)
	_expect(pad.cards[&"army:archer"].look == DeckCard.Look.PICKED and pad.cards[&"army:hurt"].badge == "2", "%s: looks" % at)
	# A type that dies out stays as a grey tile that takes the touch and says why.
	deck.refresh(_snapshot(3, {T.ARCHER: [0, 0, 0], T.INFANTRY: [3, 0, 3]}, 0))
	var archers: DeckCard = pad.cards[&"army:archer"]
	_heard.clear()
	_press(deck, &"army:archer")
	_expect(archers.visible and archers.look == DeckCard.Look.GREY and archers.badge == "" and _heard.size() == 1, "%s: a dead type must stay and answer" % at)
	_heard.clear()
	# A bar may have turned red since the last refresh, so Save hurt still answers.
	_press(deck, &"army:hurt")
	_expect(_heard == [[&"army:hurt", &"tap"]] and pad.cards[&"army:hurt"].badge.is_empty(), "%s: Save hurt does not answer" % at)
	_expect(pad.cards[&"army:infantry"].look == DeckCard.Look.UNPICKED and pad.cards[&"army:infantry"].badge == "3", "%s: a type that is not picked says how many a tap takes" % at)
	_expect(deck.owns_point((deck.geometry["squad_hurt"] as Rect2).get_center()), "%s: a double tap on Save hurt reaches the map" % at)
	await _wait(0.65)
	deck.refresh(_snapshot(3, {T.ARCHER: [0, 0, 0], T.INFANTRY: [3, 3, 3]}, 0))
	_expect(deck.owns_point((deck.geometry["squad_hurt"] as Rect2).get_center()) and pad.cards[&"army:hurt"].look == DeckCard.Look.GREY, "%s: Save hurt goes away while the pad is up" % at)
	# All shown at once: no overlap, nothing under 48, no caption cut.
	var full: Dictionary = _snapshot(9, {T.ARCHER: [2, 2, 2], T.INFANTRY: [3, 3, 3], T.CAVALRY: [12, 12, 12], T.SIEGE: [2, 2, 2]}, 12)
	full["army"]["charge"] = 0.4
	deck.refresh(full)
	var shown: Array = pad.cards.values()
	for card: DeckCard in shown:
		_expect(card.is_visible_in_tree() and card.size.x >= 48 and card.size.y >= 48, "%s: %s is %s" % [at, card.name, card.size])
		_expect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(card.get_global_rect()), "%s: %s leaves the screen" % [at, card.name])
		var width: float = DeckCard.FACE.get_string_size(card.caption, HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x
		_expect(width * 0.8 <= card.size.x - 6.0, "%s: '%s' does not fit" % [at, card.caption])
		for other: DeckCard in deck.panel(&"pad").cards.values() + shown:
			_expect(other == card or not other.is_visible_in_tree() or not other.get_global_rect().intersects(card.get_global_rect()), "%s: %s covers %s" % [at, other.name, card.name])
	# The ring on the Riders fills while Chevaliers rest from a charge, and only then.
	var riders: DeckCard = pad.cards[&"army:cavalry"]
	for row: Array in [[-1.0, -1.0], [0.4, 0.4], [1.0, -1.0]]:
		var state: Dictionary = _snapshot(3, {T.CAVALRY: [3, 3, 3]})
		state["army"]["charge"] = row[0]
		deck.refresh(state)
		_expect(riders.visible and is_equal_approx(riders.ring, row[1]) and riders.look != DeckCard.Look.GREY, "%s: Riders rested %s show a ring of %s" % [at, row[0], riders.ring])
	# Two kinds were there: the types stay with nobody picked and with nobody left.
	var none: Dictionary = _snapshot(0, {T.ARCHER: [6, 0, 2]})
	deck.refresh(none)
	await _wait(2.1)
	deck.refresh(none)
	_expect(pad.is_visible_in_tree() and pad.cards[&"army:archer"].visible and pad.cards[&"army:infantry"].visible and not pad.cards[&"army:hurt"].visible, "%s: the types went" % at)
	_expect(pad.cards[&"army:archer"].badge == "2/6", "%s: 2 of 6 in view says %s" % [at, pad.cards[&"army:archer"].badge])
	# With the eye it acts when the finger lifts, and says how many you hold.
	var away: Dictionary = _snapshot(4, {T.ARCHER: [6, 4, 2]})
	away["army"]["eye"] = &"army:archer"
	deck.refresh(away)
	_heard.clear()
	_press(deck, &"army:archer")
	_expect(_heard == [[&"army:archer", &"tap"]] and pad.cards[&"army:archer"].badge == "4/6", "%s: with the eye: %s, %s" % [at, _heard, pad.cards[&"army:archer"].badge])


func _snapshot(fighters: int, types: Dictionary, hurt: int = 0) -> Dictionary:
	var all: Dictionary = {}
	for type: int in ArmyPicker.TYPES:
		var row: Array = types.get(type, [0, 0, 0])
		all[type] = {"have": row[0], "picked": row[1], "would": row[2]}
	return {"fighters": fighters, "selection": {"kind": "units", "count": fighters, "fighters": fighters},
		"army": {"free": fighters, "hurt": hurt, "whole": true, "types": all}}


func _press(deck: ControlDeck, id: StringName) -> void:
	var at: Vector2 = deck.card(id).get_global_rect().get_center()
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = at
		event.pressed = down
		get_viewport().push_input(event, true)


func _wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
