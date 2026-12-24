extends "res://tools/deck_fixture.gd"
## A thumb that lands between a button and the edge of the screen means that
## button: it never sends the army there. Under the pads lies the home bar,
## beside them the notch.

const T := UnitData.UnitType
## Window, and what the phone keeps left, top, right and below (units).
const PHONES: Array = [["Duo", Vector2i(867, 669), Vector4(0, 0, 0, 33)], ["iPhone 17", Vector2i(874, 402), Vector4(60, 0, 60, 20)]]

var _men: Array[Node2D] = []
var _heard: Array[StringName] = []


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_edges"
	map.fog_of_war.reveal_all()
	for index: int in 6:
		_men.append(place([T.INFANTRY, T.ARCHER, T.CAVALRY][index % 3], 0, tc.global_position + Vector2(260 + index * 30, 260)))
	_men[0].hp = 5.0
	for phone: Array in PHONES:
		await _turn_to(phone[1], phone[2])
		await _train_from_below(phone[0])
		await _under_the_cards(phone[0])
		await _every_button(phone[0])


func _turn_to(size: Vector2i, inset: Vector4) -> void:
	get_window().size = size
	await frames(6)
	var view: Vector2 = get_viewport().get_visible_rect().size
	main.hud.apply_mobile_layout(view, Rect2(inset.x, inset.y, view.x - inset.x - inset.z, view.y - inset.y - inset.w))
	await _pick()


func _pick() -> void:
	map.selection_mgr.deselect_all()
	map.selection_mgr.select_many(_men)
	await look_at_place(_men[0].global_position)
	snap()
	await wait(0.8)


## With everything that follows: the bar opens and stays, the next tap closes it.
func _train_from_below(phone: String) -> void:
	var below := Vector2(center(&"pad:train").x, get_viewport().get_visible_rect().size.y - 2.0)
	tap_at(below)
	expect(deck.bar_name == &"train", "%s: below Train opens '%s'" % [phone, deck.bar_name])
	await wait(0.8)
	expect(deck.bar_name == &"train", "%s: the bar does not stay" % phone)
	var before: int = tc.get_production_queue().queue.size()
	give(500)
	snap()
	tap_at(Vector2(center(&"train:villager").x, below.y))
	expect(tc.get_production_queue().queue.size() == before + 1, "%s: below Villager trains nobody" % phone)
	tap_at(below)
	expect(deck.bar_name == &"", "%s: below Train does not close it" % phone)
	expect(_at_rest(), "%s: somebody marches" % phone)
	await wait(0.8)


## Under the lowest row the ground is the bar's down to the edge, and a moment
## longer than the bar is open.
func _under_the_cards(phone: String) -> void:
	await _pick()
	for bar: StringName in [&"train", &"build", &"upgrades"]:
		var points: Array[Vector2] = []
		deck.open_by_button(bar, false)
		await wait(0.3)
		var low: float = 0.0
		for one: DeckCard in deck.panel(bar).cards.values():
			low = maxf(low, one.get_global_rect().end.y if one.is_visible_in_tree() else 0.0)
		for one: DeckCard in deck.panel(bar).cards.values():
			if one.is_visible_in_tree() and one.get_global_rect().end.y > low - 1.0:
				points.append(Vector2(one.get_global_rect().get_center().x, (low + get_viewport().get_visible_rect().size.y) * 0.5))
		expect(not points.is_empty() and points.all(deck.owns_point), "%s: under %s lies the map" % [phone, bar])
		deck.close_bar()
		await wait(0.1)
		for point: Vector2 in points:
			tap_at(point)
		await frames(2)
		expect(_at_rest(), "%s: a tap under %s, just closed, sends the army" % [phone, bar])
		await wait(0.8)


## Each button at an edge hears a tap out there, and nobody marches.
func _every_button(phone: String) -> void:
	for each: DeckPanel in deck._all():
		each.order.disconnect(deck._route)
	var tried: Dictionary[StringName, bool] = {}
	for bar: StringName in [&"", &"train", &"build", &"upgrades"]:
		if bar != &"":
			deck.open_by_button(bar, false)
		await wait(0.8)
		for each: DeckPanel in deck._all():
			for id: StringName in each.cards:
				var one: DeckCard = each.cards[id]
				if one.is_visible_in_tree() and not one.inert and one.beyond != Vector4.ZERO:
					tried[id] = true
					for point: Vector2 in _beside(one):
						_tap_and_listen("%s '%s' %s" % [phone, bar, id], one, point)
		deck.close_bar()
	for id: StringName in [&"town:food", &"town:age", &"field:pause", &"army:hurt", &"army:archer", &"army:infantry", &"pad:back", &"army:all",
			&"pad:train", &"pad:build", &"train:infantry", &"build:barracks", &"upgrades:age:raiders"]:
		expect(tried.has(id), "%s: %s stands at no edge" % [phone, id])
	expect(not tried.has(&"pad:look") and not tried.has(&"army:cavalry") and not tried.has(&"build:house"), "%s: a button inside its pad reaches out" % phone)
	expect(_at_rest(), "%s: somebody marches" % phone)
	for each: DeckPanel in deck._all():
		each.order.connect(deck._route)


## Halfway out and at the very edge, on each side that is one, and in the corner.
func _beside(one: DeckCard) -> Array[Vector2]:
	var points: Array[Vector2] = []
	var place_of: Rect2 = one.get_global_rect()
	var middle: Vector2 = place_of.get_center()
	var out := Vector2(-one.beyond.x if one.beyond.x > 0.0 else one.beyond.z, -one.beyond.y if one.beyond.y > 0.0 else one.beyond.w)
	var rim := Vector2(place_of.position.x if out.x < 0.0 else place_of.end.x, place_of.position.y if out.y < 0.0 else place_of.end.y)
	for part: float in [0.5, 0.95]:
		if out.x != 0.0:
			points.append(Vector2(rim.x + out.x * part, middle.y))
		if out.y != 0.0:
			points.append(Vector2(middle.x, rim.y + out.y * part))
		if out.x != 0.0 and out.y != 0.0:
			points.append(rim + out * part)
	return points


func _tap_and_listen(what: String, one: DeckCard, point: Vector2) -> void:
	expect(get_viewport().get_visible_rect().has_point(point), "%s: %s is no point of the screen" % [what, point])
	expect(deck.owns_point(point), "%s: %s belongs to the map" % [what, point])
	_heard.clear()
	var listen: Callable = func(_id: StringName, args: Dictionary) -> void: _heard.append(args["kind"])
	one.acted.connect(listen)
	tap_at(point)
	one.acted.disconnect(listen)
	expect(_heard.any(func(kind: StringName) -> bool: return kind in [&"tap", &"down"]), "%s: a tap at %s says %s" % [what, point, _heard])


func _at_rest() -> bool:
	return _men.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE and not unit.attack_move)
