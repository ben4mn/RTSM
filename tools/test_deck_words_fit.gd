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
		await _undo(phone[0])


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
				one.queue_redraw()
				if one.layout != DeckCard.Layout.TALL:
					row[one.position.y] = true
		await frames(2)
		for one: DeckCard in deck.panel(bar).cards.values():
			expect(one.cut.is_empty(), "%s: %s cuts %s" % [what, one.id, one.cut])
		expect(row.size() <= 1, "%s: %s has %d rows" % [what, bar, row.size()])


func _undo(phone: String) -> void:
	var labels: Array = TechData.RESEARCH_DEFS.map(func(each: Dictionary) -> String: return UpgradeText.title(each["id"]))
	for type: int in DeckWords.PLAIN:
		labels.append(DeckWords.unit(type))
	for type: int in BuildingData.BUILDINGS:
		labels.append(DeckWords.building(type))
	for age: int in TechData.AGE_PLANS:
		labels.append_array(Plans.choices(age).map(func(plan: Dictionary) -> String: return plan["name"]))
	for label: String in labels:
		deck.undo.clear()
		deck.undo.push(label + KeptTap.WAITS, INF, func() -> void: pass)
		await frames(2)
		expect(card(&"undo:last").cut.is_empty(), "%s: Undo cuts %s" % [phone, card(&"undo:last").cut])
	deck.undo.clear()
