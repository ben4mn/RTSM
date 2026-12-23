extends RefCounted
## The two named rivals of Medium and Hard. A plan replaces the standard clocks
## and sizes of the controller, so that each rival can be read and punished: the
## Wolf comes early and stays poor, the Mason builds first and ends huge.
## NONE keeps the standard numbers: Easy, small populations and older saves.

enum Id { NONE, WOLF, MASON }

const NAMES: Dictionary = {Id.WOLF: "The Wolf", Id.MASON: "The Mason"}
const TRAITS: Dictionary = {Id.WOLF: "Strikes early, lives poor.", Id.MASON: "Starts slow, ends huge."}
const OPENINGS: Dictionary = {Id.WOLF: "feudal_pressure", Id.MASON: "two_tc_boom"}

## Times are game seconds of the click or launch, sizes are soldiers.
const NUMBERS: Dictionary = {
	Id.WOLF: {
		AIController.Difficulty.MEDIUM: {
			"villagers_dark": 10, "villagers_feudal": 13, "villagers_castle": 3,
			"feudal_at": 240.0, "castle_at": 600.0, "age_villagers": {2: 8, 3: 11},
			"dark_soldiers": 9, "soldiers": 24, "home_guard": 0,
			"first_attack_at": 148.0, "first_wave": 6, "later_wave": 9, "castle_wave": 16, "stall_seconds": 40.0,
			"second_tc_delay": -1.0,
		},
		AIController.Difficulty.HARD: {
			"villagers_dark": 11, "villagers_feudal": 15, "villagers_castle": 3,
			"feudal_at": 215.0, "castle_at": 540.0, "age_villagers": {2: 9, 3: 13},
			"dark_soldiers": 11, "soldiers": 30, "home_guard": 0,
			"first_attack_at": 165.0, "first_wave": 7, "later_wave": 11, "castle_wave": 18, "stall_seconds": 35.0,
			"second_tc_delay": -1.0,
		},
	},
	Id.MASON: {
		AIController.Difficulty.MEDIUM: {
			"villagers_dark": 14, "villagers_feudal": 25, "villagers_castle": 7,
			"castle_at": 480.0, "age_villagers": {2: 11, 3: 18}, "age_soldiers": {2: 2, 3: 2},
			"army_from": 330.0, "guard_soldiers": 7, "late_guard": 13, "late_guard_from": 235.0, "strikes_from": 900.0,
			"first_attack_at": 540.0, "first_wave": 26, "first_wave_most": 24, "later_wave": 30, "castle_wave": 34,
			"second_tc_delay": 0.0, "towers": 2, "siege": 4,
		},
		AIController.Difficulty.HARD: {
			"villagers_dark": 15, "villagers_feudal": 28, "villagers_castle": 8,
			"castle_at": 440.0, "age_villagers": {2: 12, 3: 20}, "age_soldiers": {2: 2, 3: 2},
			"army_from": 300.0, "guard_soldiers": 8, "late_guard": 14, "late_guard_from": 195.0, "strikes_from": 900.0,
			"first_attack_at": 480.0, "first_wave": 28, "later_wave": 32, "castle_wave": 38,
			"second_tc_delay": 0.0, "towers": 3, "siege": 6,
		},
	},
}

var id: Id = Id.NONE
var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


## `choice` is the match setup: a named rival, or NONE for one picked by the map seed.
func choose(choice: int, map_seed: int) -> void:
	id = Id.NONE
	if ai._uses_strategy_opening():
		id = (choice if NAMES.has(choice) else 1 + posmod(map_seed, NAMES.size())) as Id


func is_active() -> bool:
	return id != Id.NONE and ai._uses_strategy_opening()


## This rival's own number, or the standard one.
func value(key: String, standard: Variant) -> Variant:
	return NUMBERS[id][ai.difficulty].get(key, standard) if is_active() else standard


## Soldiers and scouts wanted at home while nobody threatens it.
func soldier_cap(dark_standard: int) -> int:
	if ai._game_time < float(value("army_from", 0.0)):
		return int(value("late_guard" if ai._game_time >= float(value("late_guard_from", 0.0)) else "guard_soldiers", 0))
	return int(value("dark_soldiers", dark_standard) if GameManager.get_player_age(ai.player_id) <= 1 else value("soldiers", 1000))


## The first big attack is never larger than a careful player could have built.
## Whoever is left over comes with the next one.
func trim_first_wave(army: Array) -> Array:
	return army if ai._has_launched_field_attack else army.slice(0, int(value("first_wave_most", army.size())))


## True while the few soldiers are the plan and not a defeat.
func is_still_building() -> bool:
	return ai._game_time < float(value("army_from", 0.0)) and ai._get_villagers().size() > int(value("villagers_dark", 0)) / 2


## Towers come right after the second Town Center.
func arrange(order: Array) -> Array:
	if int(value("towers", 0)) > 0 and not ai._is_under_pressure and ai._town_center_count >= 2:
		order.erase(BuildingData.BuildingType.WATCH_TOWER)
		order.insert(1, BuildingData.BuildingType.WATCH_TOWER)
	return order


## Who surrenders, attacks or is announced: the plan's name, else the kingdom.
func rival_name() -> String:
	return NAMES.get(id, "The %s" % CivilizationData.get_civilization_name(GameManager.get_player_civilization(ai.player_id)))


## One line for the start of the match, empty without a plan.
func introduction() -> String:
	return "Rival: %s. %s" % [str(NAMES[id]).replace("The", "the"), TRAITS[id]] if is_active() else ""


func capture() -> Dictionary:
	return {"id": id}


func restore(saved: Dictionary) -> void:
	var stored: int = int(saved.get("id", Id.NONE))
	id = (stored if NAMES.has(stored) else Id.NONE) as Id
