extends "res://tools/deck_fixture.gd"
## Buttons are pictures: what stands for the words, and that the line keeps quiet
## about what one sees.

const T := UnitData.UnitType


func run_cases() -> void:
	case_name = "deck_pictures"
	_every_card_has_a_picture()
	_undo_shows_what_goes()
	_raids_show_the_place()
	await _the_line_is_quiet()
	await _a_lesson_shows_the_button()
	_the_guide_names_them()


func _every_card_has_a_picture() -> void:
	for age: int in [1, 2, 3]:
		GameManager.players[0]["age"] = age
		for bar: StringName in [&"train", &"build", &"upgrades"]:
			deck.close_bar()
			deck.open_by_button(bar, true)
			main.deck_orders.refresh()
			for one: DeckCard in deck.panel(bar).cards.values():
				if one.visible:
					expect(one.icon != null, "Age %d: %s has no picture" % [age, one.id])
					expect(one.note.is_empty() or one.sign != null or one.layout != DeckCard.Layout.CARD, "Age %d: %s writes '%s'" % [age, one.id, one.note])
					expect(not one.accessibility_name.is_empty(), "%s has no name for a screen reader" % one.id)
	deck.close_bar()
	GameManager.players[0]["age"] = 1
	for id: StringName in [&"pad:look", &"army:all", &"pad:train", &"pad:build", &"town:age"]:
		expect(not card(id).named and not card(id).accessibility_name.is_empty(), "%s is written out, or has no name" % id)
	for age: int in TechData.AGE_PLANS:
		for plan: String in TechData.AGE_PLANS[age]:
			expect(CardPictures.plan(plan)["gain"] != "", "the plan %s has no picture" % plan)


func _undo_shows_what_goes() -> void:
	var labels: Array[String] = ["Gold camp", "2 to Wood", "3 moved", "Repair", "Hire", "Scout", "1 to sheep", "2 to shrine", "3 to Site", "2 to berries", "Age II", "Raiders"]
	for type: int in DeckWords.PLAIN:
		labels.append(DeckWords.unit(type))
	for type: int in BuildingData.BUILDINGS:
		labels.append(DeckWords.building(type))
	for each: Dictionary in TechData.RESEARCH_DEFS:
		labels.append(UpgradeText.title(each["id"]))
	for label: String in labels:
		# Whatever has none is written out.
		if CardPictures.undo(label)["sign"] == null:
			expect(label in ["1 to sheep", "2 to berries"], "Undo has no picture for %s" % label)
	expect(CardPictures.undo("2 to Wood") == {"sign": CommandIcons.get_icon("wood"), "brief": "2"}, "two to the wood: %s" % CardPictures.undo("2 to Wood"))
	expect(CardPictures.undo("Gold camp")["sign"] == CommandIcons.get_icon("gold"), "a gold camp shows no gold")
	expect(CardPictures.undo("Barracks")["sign"] == BuildBar.icon_of(BuildingData.BuildingType.BARRACKS), "a Barracks is another building")


func _raids_show_the_place() -> void:
	for place: String in ["at home", "at 2nd town", "at your workers", "at the Sacred Site", "at the north shrine", "at your 7 soldiers", "at your Barracks", "at your Scout", "at your 3 Archers"]:
		expect(CardPictures.of_words(place) != null, "no picture for %s" % place)
	expect(CardPictures.of_words("at your Barracks") == BuildBar.icon_of(BuildingData.BuildingType.BARRACKS), "another building than the Barracks")
	expect(NoticeLane._number_in("5 enemies") == "5" and NoticeLane._number_in("home") == "", "the number is lost")


func _the_line_is_quiet() -> void:
	place(T.INFANTRY, 0, tc.global_position + Vector2(60, 120))
	await look_at_place(tc.global_position)
	main.deck_orders.refresh()
	deck.say("", 0.0)
	tap(&"army:all")
	expect("picked" in line() and deck.line_drawn() == "" and not deck._line.visible, "who is picked is written out: '%s'" % deck.line_drawn())
	tap_at(open_ground())
	expect("march" in line() and deck.line_drawn() == "", "the march is written out: '%s'" % deck.line_drawn())
	deck.say("No room")
	expect(deck.line_drawn() == "No room" and deck._line.visible, "a refusal is not drawn")
	deck.note("House placed")
	expect(deck.line_drawn() == "", "what one sees is drawn: '%s'" % deck.line_drawn())
	deck.say("", 0.0)


func _a_lesson_shows_the_button() -> void:
	var plate: LessonPlate = deck.panel(ControlDeck.LESSON_AREA)
	main.deck_orders.set_process(false)
	for lesson: Array in [[&"army:all", 1], [&"build:camp", 2], [&"", 0]]:
		deck.refresh(deck.snapshot.merged({"start": {"text": "A lesson.", "target": lesson[0], "button": "Skip"}}, true))
		var shown: Array = plate._pictures.filter(func(picture: TextureRect) -> bool: return picture.texture != null)
		expect(shown.size() == lesson[1], "%s: %d pictures" % [lesson[0], shown.size()])
		expect(shown.is_empty() or shown[-1].texture == card(lesson[0]).icon, "%s: another button" % lesson[0])
		expect(plate._words.position.x + plate._words.size.x <= plate.cards[LessonPlate.BUTTON].position.x and plate._words.size.x > 40.0, "%s: the words have no room" % lesson[0])
	main.deck_orders.set_process(true)
	main.deck_orders.refresh()


func _the_guide_names_them() -> void:
	for row: Array in ButtonLegend.rows():
		expect(row[0] != null and row[1] != "", "the Guide has no picture of %s" % row[1])
	main.hud._toggle_hotkey_panel()
	expect(main.hud._hotkey_panel.find_child("ButtonLegend", true, false) != null, "the Guide does not name the buttons")
	main.hud.close_secondary_surface()
