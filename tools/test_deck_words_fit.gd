extends "res://tools/deck_fixture.gd"
## Every word and price in the rows and on Undo can be read on the phones that
## count: nothing cut off, one row, 13 units and more.

const B := BuildingData.BuildingType
const U := UnitData.UnitType
## Window, and what the phone keeps left, top, right and below (units).
const PHONES: Array = [["Duo", Vector2i(844, 651), Vector4(0, 0, 0, 33)], ["iPhone 17", Vector2i(848, 390), Vector4(60, 0, 60, 20)],
	["iPhone 15", Vector2i(846, 390), Vector4(59, 0, 59, 21)], ["iPhone 17e", Vector2i(844, 390), Vector4(47, 0, 47, 21)]]


func run_cases() -> void:
	case_name = "deck_words_fit"
	map.fog_of_war.reveal_all()
	expect(DeckCard.TEXT_MIN >= 13, "the smallest letters are %d" % DeckCard.TEXT_MIN)
	await _it_is_noticed()
	for phone: Array in PHONES:
		get_window().size = phone[1]
		await frames(6)
		var view: Vector2 = get_viewport().get_visible_rect().size
		var inset: Vector4 = phone[2]
		main.hud.apply_mobile_layout(view, Rect2(inset.x, inset.y, view.x - inset.x - inset.z, view.y - inset.y - inset.w))
		for civ: int in CivilizationData.Civilization.values():
			GameManager.players[0]["civilization"] = civ
			for age: int in [1, 2, 3]:
				GameManager.players[0]["age"] = age
				for waits: bool in [false, true]:
					await _rows("%s, kingdom %d, Age %d%s" % [phone[0], civ, age, ", waiting" if waits else ""], waits)
		await _camp_names(phone[0])
		await _undo(phone[0])
		await _notices(phone[0])


## Cards are drawn here too, and a word that is too long is seen.
func _it_is_noticed() -> void:
	deck.undo.push("Something with a very long name indeed", INF, func() -> void: pass)
	await frames(2)
	expect(not card(&"undo:last").cut.is_empty(), "a word that is too long goes unnoticed")
	deck.undo.clear()


func _rows(what: String, waits: bool) -> void:
	for bar: StringName in [&"train", &"build", &"upgrades"]:
		deck.close_bar()
		deck.open_by_button(bar, true)
		main.deck_orders.refresh()
		var row: Dictionary[float, bool] = {}
		for id: StringName in deck.panel(bar).cards:
			var one: DeckCard = deck.panel(bar).cards[id]
			if one.is_visible_in_tree():
				one.waits = int(waits)
				one.star = one.star or bar == &"upgrades"
				one.queue_redraw()
				if one.layout != DeckCard.Layout.TALL:
					row[one.position.y] = true
		await frames(2)
		for one: DeckCard in deck.panel(bar).cards.values():
			expect(one.cut.is_empty(), "%s: %s cuts %s" % [what, one.id, one.cut])
		expect(row.size() <= 1, "%s: %s has %d rows" % [what, bar, row.size()])


## Whatever the Camp is for, also with one on its way in the corner.
func _camp_names(phone: String) -> void:
	deck.close_bar()
	deck.open_by_button(&"build", true)
	main.deck_orders.set_process(false)
	var camp: DeckCard = card(&"build:camp")
	for kind: String in ["wood", "gold", "food", ""]:
		for coming: int in [0, 2]:
			(deck.panel(&"build") as BuildBar).camps_coming = coming
			camp.apply({"caption": BuildBar.camp_name(kind), "note": "", "look": DeckCard.Look.NORMAL})
			camp.queue_redraw()
			await frames(2)
			expect(camp.cut.is_empty(), "%s: the Camp cuts %s with %d on their way" % [phone, camp.cut, coming])
	main.deck_orders.set_process(true)


func _undo(phone: String) -> void:
	var labels: Array = TechData.RESEARCH_DEFS.map(func(each: Dictionary) -> String: return UpgradeText.title(each["id"]))
	for type: int in DeckWords.PLAIN:
		labels.append(DeckWords.unit(type))
	for type: int in BuildingData.BUILDINGS:
		labels.append(DeckWords.building(type))
	for kind: String in ["wood", "gold", "food"]:
		labels.append(BuildBar.camp_name(kind))
	for age: int in TechData.AGE_PLANS:
		labels.append_array(Plans.choices(age).map(func(plan: Dictionary) -> String: return plan["name"]))
	for label: String in labels:
		deck.undo.clear()
		deck.undo.push(label + KeptTap.WAITS, INF, func() -> void: pass)
		await frames(2)
		expect(card(&"undo:last").cut.is_empty(), "%s: Undo cuts %s" % [phone, card(&"undo:last").cut])
	deck.undo.clear()


## Alone, and beside each other: a raid, the bell and what is new.
func _notices(phone: String) -> void:
	var lane := deck.panel(&"notices") as NoticeLane
	main.deck_orders.set_process(false)
	lane.refresh({})
	await wait(1.0)
	lane.refresh({})
	var places: Array[String] = ["home", "2nd town", "your workers", "the Sacred Site", "the north shrine", "your 12 Warriors", "your 12 soldiers"]
	for type: int in BuildingData.BUILDINGS:
		places.append("your " + DeckWords.building(type))
	var news: Array[Dictionary] = []
	for text: String in ["The Mason marches. To the Sacred Site", "The Mongols march. To the Sacred Site", "War horn from the southeast", "The Mason's last charge. Everything he has",
			"Sacred claimed for gold", "Enemy claimed Sacred for gold", "Sacred claimed", "Enemy claimed Sacred", "Sacred Site neutralized", "Enemy near Sacred victory",
			"Sacred Site opens in 1:00. Hold it to win.", "South shrine full. Send a soldier: 100 wood", "Shrine: +100 wood", "Rival took a shrine", "Your Scout fell. Tap for a new one", "Enemies at your Scout",
			"A boar killed a Villager", "Sheep stolen", "Lost: Resource Camp", "You lost 12 of 34. They lost 28",
			"Raid: +1420 gold. 17 villagers. You lost 16, they lost 13", "Raid: 17 villagers. You lost 16, they lost 13"]:
		news.append(NoticeRules.sort(text))
		news.back().erase("place")  # In a shown notice that is where it stands.
	for one: Dictionary in news:
		await _shown(lane, phone, {"news": [one]}, [&"news:first"])
		await _shown(lane, phone, {"news": [one, news[0]]}, [&"news:first", &"news:second"])
		await _shown(lane, phone, {"news": [news[0], one]}, [&"news:first", &"news:second"])
	for place: String in places:
		for bell: String in ["", "hide", "work"]:
			await _shown(lane, phone, {"raid": {"count": "12 enemies", "where": "at " + place, "also": "and at your workers"}, "bell": bell, "news": []}, [&"field:raid"])
	lane.refresh({"field": {"raid": {"count": "12 enemies", "where": "at home"}}})
	await wait(1.0)
	for one: Dictionary in news:
		await _shown(lane, phone, {"raid": {"count": "12 enemies", "where": "at home"}, "bell": "", "news": [one]}, [&"field:raid", &"news:second"])
	lane.refresh({})
	await wait(1.0)
	lane.refresh({})
	main.deck_orders.set_process(true)


func _shown(lane: NoticeLane, phone: String, field: Dictionary, wanted: Array[StringName]) -> void:
	lane.refresh({"field": field})
	await frames(1)
	for id: StringName in wanted:
		var one: DeckCard = lane.cards[id]
		expect(one.is_visible_in_tree(), "%s: %s is not there with %s" % [phone, id, field])
		expect(one.cut.is_empty(), "%s: '%s' '%s' is cut at %s" % [phone, one.caption, one.note, one.cut])
