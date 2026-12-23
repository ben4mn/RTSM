extends Node
## One true line for every unit and upgrade, built from the rules.
## Run via tools/run_focused_tests.py --only test_matchup_lines.

var _failures: Array[String] = []


func _ready() -> void:
	GameManager.initialize_game(2)
	GameManager.players[0]["civilization"] = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.players[1]["civilization"] = CivilizationData.Civilization.SUNSTRIDE_CLANS
	for unit_type: int in UnitData.UNITS:
		var line: String = UnitData.get_matchup_line(unit_type, 0)
		_expect(line.ends_with(".") and line.length() <= 60, "unit %d: %s" % [unit_type, line])
		for other: int in UnitData.UNITS:
			if float(UnitData.COUNTER_BONUSES.get(unit_type, {}).get(other, 1.0)) > 1.0:
				_expect(UnitData.get_unit_name(other, 1) + "s" in line.get_slice("Loses", 0) or UnitData.get_unit_name(other, 1) == "Horseman", "%s hides a bonus" % line)
	_expect_line(UnitData.get_matchup_line(UnitData.UnitType.INFANTRY, 0), "Beats Outriders. Loses to Archers.")
	_expect_line(UnitData.get_matchup_line(UnitData.UnitType.INFANTRY, 1), "Beats Horsemen. Loses to Longbows.")
	_expect_line(UnitData.get_matchup_line(UnitData.UnitType.ARCHER), "Beats Warriors. Loses to Horsemen.")
	_expect_line(UnitData.get_matchup_line(UnitData.UnitType.SIEGE, 0), "Breaks buildings. Loses to Outriders.")
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		var line: String = TechData.get_effect_line(definition["id"])
		_expect(line.ends_with(".") and "%" not in line.replace("% ", ""), "%s: %s" % [definition["id"], line])
		for key: String in definition.get("effects", {}):
			_expect(TechData.EFFECT_LINES.any(func(group: Array) -> bool: return key in group) or key == "speed_mult_4", "no words for " + key)
	_expect_line(TechData.get_effect_line("double_bit_axe"), "Villagers chop wood 20% faster.")
	_expect_line(TechData.get_effect_line("wheelbarrow"), "Villagers carry 35% more and walk 10% faster.")
	_expect_line(TechData.get_effect_line("stone_keep"), "Watch Towers have 300 more health and deal 3 more damage.")
	_expect_line(TechData.get_effect_line("man_at_arms"), "Warriors hit 20% harder, have 25% more health and 1 more armor.")
	# The second step is told against the first, not against the plain unit.
	_expect_line(TechData.get_effect_line("champion"), "Warriors hit 21% harder and have 27% more health.")
	# The names of the kingdom that buys it.
	_expect(TechData.get_effect_line("crossbowman", 1).begins_with("Archers ") and TechData.get_effect_line("crossbowman").begins_with("Archers "), "plain archers lost their name")
	for id: String in ["man_at_arms", "champion", "crossbowman", "knight"]:
		var tier: Dictionary = TechData.get_research_definition(id)["tier"]
		for owner_id: int in [0, 1]:
			var line: String = TechData.get_effect_line(id, owner_id)
			_expect(line.begins_with(UnitData.get_line_plural(tier.unit_type, owner_id) + " "), "another kingdom's name: " + line)
			var armor: int = UnitData.get_unit_stats(tier.unit_type, owner_id, tier.tier).armor - UnitData.get_unit_stats(tier.unit_type, owner_id, tier.tier - 1).armor
			_expect(line.ends_with(" and %d more armor." % armor) if armor > 0 else "armor" not in line, "armor of %d: %s" % [armor, line])
	_expect_line(TechData.get_effect_line("yam"), "Outriders and Scouts ride 10% faster. Pillage pays 100% more gold.")
	_expect_line(TechData.get_effect_line("age_2"), "Opens the Feudal Age: new buildings, units and upgrades.")
	for failure: String in _failures:
		push_error("[FAIL] matchup_lines: " + failure)
	if _failures.is_empty():
		print("[PASS] matchup_lines: every unit and upgrade says what it does, with the numbers of the rules")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _expect_line(actual: String, wanted: String) -> void:
	_expect(actual == wanted, "'%s' instead of '%s'" % [actual, wanted])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
