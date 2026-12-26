extends "res://scripts/ai/rival_plan.gd"
## Four ways to open for a seat of tools/probe_joy_match.gd (`--open0=boom`): the
## same computer with the same skill, only the first three minutes differ. From the
## third minute on every one of them wants the same town and the same army.

const MATURE: Dictionary = {"villagers_feudal": 26, "villagers_castle": 4, "castle_at": 260.0, "soldiers": 1000, "soldiers_at": [], "home_guard": 0,
	"raid_every": 75.0, "raid_size": [3, 4, 5], "later_wave": 11, "castle_wave": 18, "second_tc_delay": -1.0}
const OPENINGS_BY_NAME: Dictionary = {
	# Villagers first, three to six men at home, Age II late.
	"boom": {"villagers_dark": 26, "feudal_at": 100.0, "age_villagers": {2: 18, 3: 20}, "dark_barracks": 1, "dark_soldiers": 5, "raid_from": 170.0, "first_attack_at": 190.0, "first_wave": 10},
	# Two Barracks, ten villagers, at the other side's town with six men at 0:50.
	"rush": {"villagers_dark": 11, "feudal_at": 150.0, "age_villagers": {2: 11, 3: 16}, "dark_barracks": 2, "dark_soldiers": 1000, "raid_from": 30.0, "first_attack_at": 50.0, "first_wave": 6},
	# Age II as soon as it can be paid.
	"age": {"villagers_dark": 16, "feudal_at": 30.0, "age_villagers": {2: 8, 3: 17}, "dark_barracks": 1, "dark_soldiers": 5, "raid_from": 80.0, "first_attack_at": 130.0, "first_wave": 7},
	# A little of everything.
	"even": {"villagers_dark": 18, "feudal_at": 82.0, "age_villagers": {2: 11, 3: 16}, "dark_barracks": 1, "dark_soldiers": 10, "raid_from": 60.0, "first_attack_at": 120.0, "first_wave": 7},
}

var numbers: Dictionary = {}


static func install(bot: AIController, opening: String) -> void:
	var plan: RefCounted = new(bot)
	plan.id = Id.WOLF
	plan.numbers = MATURE.merged(OPENINGS_BY_NAME[opening])
	bot._plan = plan


func value(key: String, standard: Variant) -> Variant:
	return numbers.get(key, super(key, standard))
