extends "res://tools/deck_fixture.gd"
## The Build bar at every size: cards big enough to hit, nothing on top of
## anything else, no text cut off, and every sentence fits its line.

const SIZES: Array[Vector2i] = [Vector2i(633, 357), Vector2i(728, 409), Vector2i(740, 508), Vector2i(750, 369), Vector2i(844, 390), Vector2i(844, 594)]
## A card may squeeze a long name this much before it cuts it.
const SQUEEZE := 0.8
const B := BuildingData.BuildingType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_build_view"
	await step(1.0)
	_orders = main.deck_orders.handlers[&"build"]
	for size: Vector2i in SIZES:
		deck.apply_layout(Rect2(Vector2.ZERO, size))
		_check(size)
	_outline()
	_ages()


func _check(size: Vector2i) -> void:
	deck.open_bar(&"build")
	var bar: BuildBar = deck.panel(&"build")
	expect(bar.rows.size() == 2 and bar.rows[0] == [&"build:house", &"build:farm", &"build:camp", &"build:town_center", BuildBar.WOOD] and bar.rows[1].size() == 6, "five above six, Buy wood last")
	for column: int in bar.rows[0].size():
		expect(is_equal_approx(bar.cards[bar.rows[0][column]].position.x, bar.cards[bar.rows[1][column]].position.x), "%s: column %d is crooked" % [size, column])
	for age: int in [1, 3]:
		for rich: bool in [true, false]:
			GameManager.players[0].age = age
			ResourceManager._player_resources[0] = {"food": 5000, "wood": 5000, "gold": 5000} if rich else {"food": 0, "wood": 0, "gold": 0}
			main.deck_orders.refresh()
			for id: StringName in bar.cards:
				var one: DeckCard = bar.cards[id]
				var rect: Rect2 = one.get_global_rect()
				expect(minf(rect.size.x, rect.size.y) >= 48.0, "%s: %s is %s" % [size, id, rect.size])
				expect(Rect2(Vector2.ZERO, size).encloses(rect), "%s: %s leaves the screen" % [size, id])
				expect(one._text_width(one.caption, DeckCard.TEXT_MIN) * SQUEEZE <= rect.size.x - (15.0 if not one.badge.is_empty() else 6.0), "%s: the name %s is cut off (%.0f in %.0f)" % [size, one.caption, one._text_width(one.caption, DeckCard.TEXT_MIN), rect.size.x])
				expect(one._text_width(one.note, DeckCard.TEXT_MIN) * SQUEEZE <= rect.size.x - 6.0, "%s: %s is cut off" % [size, one.note])
				for other: StringName in bar.cards:
					expect(other == id or not rect.intersects(bar.cards[other].get_global_rect()), "%s: %s lies on %s" % [size, id, other])
				for name: String in ["pad", "minimap", "undo", "strip"]:
					expect(not rect.intersects(deck.geometry[name]), "%s: %s lies on the %s" % [size, id, name])
	for text: String in _sentences():
		var width: float = DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		expect(width <= bar.line_rect.size.x and text.length() <= 60, "%s: too long, %.0f of %.0f: %s" % [size, width, bar.line_rect.size.x, text])
	deck.close_bar()


func _sentences() -> Array[String]:
	var texts: Array[String] = ["No free villager. Stop one or train one.", "No room near home. Drag it onto the map.", "A crew is on its way to new trees already",
		"No room for a Camp there. You got the wood back.", "Camp called off. You got the wood back.", "The Town Bell rings. Call them out first.",
		"Camp and 12 villagers to the next trees", "Drag the Camp to the next trees", "A Camp saves 12 villagers a long walk", "You have 3 Town Centers already",
		"Too close to the Sacred Site", "The Camp goes up at the new trees", DeckWords.NOT_SENT]
	ResourceManager._player_resources[0] = {"food": 0, "wood": 0, "gold": 0}
	for age: int in [1, 3]:
		GameManager.players[0].age = age
		for type: int in [B.HOUSE, B.FARM, B.RESOURCE_CAMP, B.TOWN_CENTER, B.BARRACKS, B.ARCHERY_RANGE, B.STABLE, B.SIEGE_WORKSHOP, B.BLACKSMITH, B.WATCH_TOWER]:
			texts.append(_orders._refusal(type))
			texts.append("Too close to your %s" % DeckWords.building(type))
			texts.append("%s: now tap the map" % DeckWords.building(type))
	return texts


func _outline() -> void:
	var bar: BuildBar = deck.panel(&"build")
	bar.outline([B.BARRACKS, B.BLACKSMITH])
	deck.highlight(&"build:house")
	deck.open_bar(&"build")
	expect(bar.cards[&"build:barracks"].pointed and bar.cards[&"build:smithy"].pointed and bar.cards[&"build:house"].pointed and not bar.cards[&"build:farm"].pointed, "the marks of the next age are wrong")
	deck.highlight(&"")
	bar.outline([])
	expect(not bar.cards.values().any(func(one: DeckCard) -> bool: return one.pointed), "marks were left behind")


## A card of a later age is not there, and its place says when. No card moves.
func _ages() -> void:
	var bar: BuildBar = deck.panel(&"build")
	expect(bar.rows[1] == [&"build:barracks", &"build:smithy", &"build:range", &"build:stable", &"build:watch_tower", &"build:workshop"], "the lower row is %s" % [bar.rows[1]])
	for size: Vector2i in SIZES:
		deck.apply_layout(Rect2(Vector2.ZERO, size))
		deck.open_bar(&"build")
		var places: Dictionary = {}
		for age: int in [3, 2, 1]:
			GameManager.players[0].age = age
			main.deck_orders.refresh()
			for id: StringName in bar.cards:
				var one: DeckCard = bar.cards[id]
				if age == 3:
					places[id] = one.get_global_rect()
				var needs: int = BuildOrders._ages()[id]
				expect((one.look != DeckCard.Look.EMPTY) == (needs <= age), "%s: %s in age %d" % [size, id, age])
				expect(one.get_global_rect() == places[id], "%s: %s moved in age %d" % [size, id, age])
				expect(deck.owns_point(places[id].get_center()), "%s: the place of %s in age %d is the map's" % [size, id, age])
		expect(bar.cards.values().filter(func(one: DeckCard) -> bool: return one.look != DeckCard.Look.EMPTY).size() == 4, "four cards in the first age")
		var last: Rect2 = places[&"build:barracks"]
		expect(deck.owns_point(Vector2(last.get_center().x, size.y - 1.0)), "%s: a thumb below the Barracks card orders on the map" % size)
	deck.close_bar()
	GameManager.players[0].age = 3
