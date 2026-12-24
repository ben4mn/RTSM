extends RefCounted
## Whether the cards tell the truth about the match, for tests that go from
## match to match. Load it at run time: it uses the autoloads by name.


## What is wrong with the cards in this age, one sentence each.
static func problems(main: Node, age: int) -> Array[String]:
	var wrong: Array[String] = []
	var deck: ControlDeck = main.hud.deck
	main.deck_orders.refresh()
	if GameManager.get_player_age(0) != age:
		wrong.append("the player is in age %d, not %d" % [GameManager.get_player_age(0), age])
	for kind: String in ["food", "wood", "gold"]:
		var stock: int = ResourceManager.get_resource(0, kind)
		if deck.card(StringName("town:" + kind)).caption != str(stock):
			wrong.append("%s shows %s, there is %d" % [kind, deck.card(StringName("town:" + kind)).caption, stock])
	var homes: String = "%d/%d" % [GameManager.get_committed_population(0), GameManager.players[0]["population_cap"]]
	if deck.card(&"town:homes").caption != homes:
		wrong.append("Homes shows %s, not %s" % [deck.card(&"town:homes").caption, homes])
	var clock: String = SacredChip.clock(GameManager.game_time)
	if deck.card(&"field:pause").caption != clock:
		wrong.append("the clock shows %s, not %s" % [deck.card(&"field:pause").caption, clock])
	deck.open_bar(&"upgrades")
	main.deck_orders.refresh()
	var bar: UpgradesBar = deck.panel(&"upgrades")
	var heading: UpgradesBar.Heading = bar._heading
	if GameManager.is_age_requirement_met(0, age + 1):
		if heading._title != DeckWords.AGES[age + 1] or heading._cost != GameManager.get_age_up_cost(0, age + 1):
			wrong.append("the next age shows %s for %s" % [heading._title, heading._cost])
	elif heading._title != "":
		wrong.append("%s can be chosen before its building stands" % DeckWords.AGES[age + 1])
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	var early: bool = deck.card(&"build:range").note == DeckWords.AGES[2]
	if early != (age < 2):
		wrong.append("in age %d the Range says %s" % [age, deck.card(&"build:range").note])
	deck.close_bar()
	return wrong


## Unit types the Town Center's own bar offers after a tap on it.
static func town_makes(main: Node) -> Array[int]:
	var types: Array[int] = []
	main.game_map.selection_mgr.select_single(main._player_town_center)
	main.deck_orders.refresh()
	for offer: Dictionary in main.hud.deck.snapshot["building"]["makes"]:
		types.append(offer["type"])
	main.game_map.selection_mgr.deselect_all()
	return types
