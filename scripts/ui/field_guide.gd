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
	var civilization: int = GameManager.get_player_civilization(0) if playing else GameManager.selected_civilization
	var kingdom: Dictionary = CivilizationData.get_definition(civilization)
	var holds: bool = GameManager.hold_shortcuts_enabled
	return [
		["check", "Goal", "Destroy every enemy Town Center, or hold the Sacred Site for %s. Do not lose yours. A beaten rival makes a last charge, then gives up. Accept, or play on: his buildings fall fast." % _clock(_hold(mode, playing))],
		["food", "Villagers", "Tap Food, Wood or Gold at the top: everybody idle goes there. With nobody idle, one comes from what you have most of%s. New villagers keep your split.\nOr tap the gold, berries or Farm itself." % (", hold to send more" if holds else "")],
		["build", "Homes and buildings", "A House costs %s and gives %d places, up to %d.\nTap a building, then the gold square or the map: it moves.\nGood pairs: House and Barracks, Camp and Farm.\nThe first Range, Stable or Smithy brings a gift" % [
			DeckWords.amounts(BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, 0)), int(house["pop_provided"]), limit]],
		["army", "Soldiers", "%s Or pull Archers up: one more.\nMeet says where new ones gather.\nFrom %s on, Hire brings one for gold alone in %d seconds. Each makes the next dearer for a while." % [
			"Hold Train, tap soldiers, let go: it closes." if holds else "Tap Train, then a soldier.", DeckWords.AGES[Hire.AGE], roundi(Hire.ARRIVAL_SECONDS)]],
		["attack", "Who beats whom", _table() + "\nThe star in Train marks what beats the soldiers you saw."],
		["move", "Moving and fighting", "Tap Army for those in view, hold it for all. Tap a place, an enemy or the small map: they go. Again on the small map: tap twice.\nPull up on a place: they attack everything on the way, buildings too. Pull down: they run there and do not fight. Rest a finger on it: there next." + _charge(civilization)],
		["hurt", "Falling back", "Pull down on your soldiers or on Army: they fall back a few steps toward home and turn. Near home they run into town.\nSave hurt sends the badly hurt home to heal. With Meet at army they return by themselves."],
		["view", "Scout", "With nobody picked, tap the dark: he rides there and waits. Sheep he finds walk home. He does not fight.\nNobody picked? Tap a job and the right people go.\nSoldiers march faster while no enemy is in sight."],
		["age_up", "Ages and upgrades", "Age II costs %s, Age III %s. Each asks how you want to win.\nUpgrades are behind the same button and never stop training. At a busy building the next one waits its turn." % [DeckWords.amounts(second), DeckWords.amounts(third)]],
		["gold", "Raids and plans", _raids()],
		["sacred", "Sacred Site and shrines", _places(mode)],
		["more", "Your kingdom", "%s. %s. %s %s" % [kingdom["name"], kingdom["signature"], kingdom["weakness"], kingdom["strengths"]]],
	]


## A match from an older save keeps the hold it was started with.
static func _hold(mode: int, playing: bool) -> float:
	var site: Node = (Engine.get_main_loop() as SceneTree).get_first_node_in_group("sacred_sites") if playing else null
	return site.hold_time_of(0) if site != null else SkirmishData.get_sacred_target(mode)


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


static func _charge(civilization: int) -> String:
	if CivilizationData.get_unit_ability(civilization, UnitData.UnitType.CAVALRY) != "charge":
		return ""
	return " %s charge at an enemy you tap, then rest." % DeckWords.PLAIN[UnitData.UnitType.CAVALRY][1]


static func _raids() -> String:
	var names: Array = RaidLoot.PAYING_BUILDINGS.map(func(type: int) -> String: return DeckWords.building(type))
	var last: String = names.pop_back()
	return "Burn a %s or %s for %d gold, slay a villager for %d and his load.\n%s." % [
		", ".join(names), last, RaidLoot.FIRE_GOLD, RaidLoot.VILLAGER_GOLD,
		"\n".join(TechData.AGE_PLANS.keys().map(func(age: int) -> String: return ". ".join(Plans.choices(age).map(Plans.words))))]


static func _places(mode: int) -> String:
	var wake: float = SkirmishData.get_sacred_wake_seconds(mode)
	var rule: String = "Take the Sacred Site and its clock runs for you, even when you leave. "
	if wake > 0.0:
		rule = "Keep soldiers in the ring of the Site after minute %d and its clock runs for you. Leave and you lose time. " % roundi(wake / 60.0)
	return rule + "A shrine pays %d gold a second, and %d of what you have least each time it is full." % [roundi(preload("res://scripts/map/game_map.gd").SHRINE_GOLD_PER_SECOND), ShrineBonus.GIFT]


static func _clock(seconds: float) -> String:
	return "%d%s minutes" % [int(seconds) / 60, " and a half" if int(seconds) % 60 == 30 else ""]
