extends RefCounted
## The twelve entries of the Guide, in the pause menu and in Settings:
## [icon, title, text]. Every number comes from the rules of this match.

const FIGHTERS: Array[int] = [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]


static func entries() -> Array[Array]:
	var playing: bool = GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]
	var mode: int = GameManager.get_match_mode()
	var limit: int = GameManager.get_player_population_limit(0) if playing else GameManager.get_match_population_limit()
	var second: Dictionary = SkirmishData.get_age_up_cost(2, limit, mode)
	var third: Dictionary = SkirmishData.get_age_up_cost(3, limit, mode)
	var house: Dictionary = BuildingData.BUILDINGS[BuildingData.BuildingType.HOUSE]
	var kingdom: Dictionary = CivilizationData.get_definition(GameManager.get_player_civilization(0) if playing else GameManager.selected_civilization)
	var holds: bool = GameManager.hold_shortcuts_enabled
	return [
		["check", "Goal", "Destroy every enemy Town Center, or hold the Sacred Site for %s. Do not lose yours." % _clock(SkirmishData.get_sacred_target(mode))],
		["food", "Villagers", "Tap Food, Wood or Gold at the top to send one villager there%s. Those who stand idle go first. New villagers keep the split you set." % (", hold to send more" if holds else "")],
		["population", "Homes", "Everyone needs a place to live. A House costs %s and gives %d places, up to %d in all." % [
			DeckWords.amounts(BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, 0)), int(house["pop_provided"]), limit]],
		["army", "Soldiers", "Your Barracks stands. Tap a soldier in Train%s. Meet at says where new ones gather." % (", or hold him to get more" if holds else "")],
		["attack", "Who beats whom", _table() + "\nThe star in Train marks what beats the soldiers you saw."],
		["move", "Moving and fighting", "Tap Army, then tap the map. They march there and fight on the way. In an enemy town they take down one building after another. Tap an enemy to attack him.\nPull up a little from a place or an enemy: that comes next. Pull down: they run there and do not fight."],
		["hurt", "Save hurt", "Sends the badly hurt ones home, and they heal there. Army leaves them alone until they are well."],
		["build", "Building", "Tap a building in Build and it gets a good place near your town. Drag it to the map to choose the place. Undo gives everything back."],
		["age_up", "Ages and upgrades", "Age up brings new soldiers and buildings. Age II costs %s, Age III %s. Upgrades are behind the same button." % [DeckWords.amounts(second), DeckWords.amounts(third)]],
		["sacred", "Sacred Site and shrines", _places(mode)],
		["more", "Your kingdom", "%s. %s. %s." % [kingdom["name"], str(kingdom["strengths"]).replace(" · ", ". "), str(kingdom["signature"]).replace(" — ", ": ")]],
		["select_area", "Two thumbs", ("Hold Train or Build, slide to a card and let go. Hold a soldier to train many. " if holds else "") + "Drag Army to the map to send them. One thumb moves the map while the other gives orders."],
	]


## One line for each soldier, with whom he beats.
static func _table() -> String:
	var lines := PackedStringArray()
	for type: int in FIGHTERS:
		var beaten := PackedStringArray()
		for other: int in UnitData.COUNTER_BONUSES.get(type, {}):
			if float(UnitData.COUNTER_BONUSES[type][other]) > 1.0:
				beaten.append(DeckWords.PLAIN[other][1])
		lines.append("%s beat %s" % [DeckWords.PLAIN[type][1], " and ".join(beaten)])
	return "\n".join(lines)


static func _places(mode: int) -> String:
	var wake: float = SkirmishData.get_sacred_wake_seconds(mode)
	var rule: String = "Take the Sacred Site and its clock runs for you, even when you leave. "
	if wake > 0.0:
		rule = "Keep soldiers in the ring of the Sacred Site after minute %d and its clock runs for you. Leave and you lose time. " % roundi(wake / 60.0)
	return rule + "A shrine pays %d gold a second and, when it is full, %d wood to soldiers who hold it." % [roundi(preload("res://scripts/map/game_map.gd").SHRINE_GOLD_PER_SECOND), ShrineBonus.WOOD]


static func _clock(seconds: float) -> String:
	return "%d%s minutes" % [int(seconds) / 60, " and a half" if int(seconds) % 60 == 30 else ""]
