extends RefCounted
## The two named rivals of Medium and Hard. A plan replaces the standard clocks
## and sizes of the controller, so that each rival can be read and punished: the
## Wolf strikes early with fewer villagers, the Mason builds first and ends huge.
## NONE keeps the standard numbers: Easy, small populations and older saves.

enum Id { NONE, WOLF, MASON }

const NAMES: Dictionary = {Id.WOLF: "The Wolf", Id.MASON: "The Mason"}
const TRAITS: Dictionary = {Id.WOLF: "Strikes early, strikes often.", Id.MASON: "Starts slow, ends huge."}
const OPENINGS: Dictionary = {Id.WOLF: "feudal_pressure", Id.MASON: "two_tc_boom"}

## On Medium an army that nobody harms is no larger than this: at the first
## number of seconds so many men, and so many more every minute.
const SLOW_GROWTH: Array = [180.0, 18, 9.0]

## Times are game seconds of the click or launch, sizes are soldiers.
const NUMBERS: Dictionary = {
	Id.WOLF: {
		AIController.Difficulty.MEDIUM: {
			"villagers_dark": 18, "villagers_feudal": 25, "villagers_castle": 4,
			"feudal_at": 82.0, "castle_at": 275.0, "age_villagers": {2: 11, 3: 15},
			"dark_barracks": 2, "dark_soldiers": 11, "soldiers": 40, "soldiers_at": SLOW_GROWTH, "home_guard": 0,
			"raid_from": 50.0, "raid_every": 70.0, "raid_size": [2, 3, 5],
			"first_attack_at": 120.0, "first_wave": 6, "first_wave_most": 8, "later_wave": 9, "castle_wave": 16, "stall_seconds": 35.0,
			"second_tc_delay": -1.0,
		},
		AIController.Difficulty.HARD: {
			"villagers_dark": 19, "villagers_feudal": 26, "villagers_castle": 4,
			"feudal_at": 54.0, "castle_at": 245.0, "age_villagers": {2: 10, 3: 17},
			"dark_barracks": 2, "dark_soldiers": 13, "soldiers": 46, "home_guard": 0,
			"raid_from": 25.0, "raid_every": 60.0, "raid_size": [3, 5, 6],
			"first_attack_at": 95.0, "first_wave": 8, "first_wave_most": 12, "later_wave": 11, "castle_wave": 18, "stall_seconds": 30.0,
			"second_tc_delay": -1.0,
		},
	},
	Id.MASON: {
		AIController.Difficulty.MEDIUM: {
			"villagers_dark": 20, "villagers_feudal": 27, "villagers_castle": 5,
			"feudal_at": 84.0, "castle_at": 275.0, "age_villagers": {2: 11, 3: 18}, "age_soldiers": {2: 2, 3: 2},
			"soldiers": 52, "soldiers_at": SLOW_GROWTH, "army_from": 210.0, "guard_soldiers": 12, "late_guard": 20, "late_guard_from": 120.0, "strikes_from": 480.0,
			"raid_from": 100.0, "raid_every": 100.0, "raid_size": [2, 3, 4],
			"first_attack_at": 290.0, "centre_from": 270.0, "first_wave": 18, "first_wave_most": 24, "later_wave": 24, "castle_wave": 30,
			"second_tc_delay": 0.0, "towers": 2, "towers_from": 170.0, "siege": 4, "gold_more": 0.08,
		},
		AIController.Difficulty.HARD: {
			"villagers_dark": 20, "villagers_feudal": 30, "villagers_castle": 6,
			"feudal_at": 56.0, "castle_at": 245.0, "age_villagers": {2: 10, 3: 20}, "age_soldiers": {2: 2, 3: 2},
			"army_from": 190.0, "guard_soldiers": 13, "late_guard": 26, "late_guard_from": 110.0, "strikes_from": 420.0,
			"raid_from": 100.0, "raid_every": 100.0, "raid_size": [2, 3, 4],
			"first_attack_at": 265.0, "centre_from": 245.0, "first_wave": 20, "first_wave_most": 24, "later_wave": 28, "castle_wave": 34,
			"second_tc_delay": 0.0, "towers": 2, "towers_from": 170.0, "siege": 6, "gold_more": 0.08,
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


## Where its first three men walk: the Wolf to the shrine the player wants too,
## the Mason to the other one.
func first_shrine() -> Node2D:
	var wanted: Node2D = Opening.nearest_shrine(ai.game_map)
	if id == Id.MASON:
		for shrine: Node2D in ai.game_map.shrines:
			if shrine != wanted:
				return shrine
	return wanted


## Soldiers and scouts wanted at home while nobody threatens it.
func soldier_cap(dark_standard: int) -> int:
	if is_active() and ai._growth.is_at_war():
		return 1000
	if ai._game_time < float(value("army_from", 0.0)):
		return int(value("late_guard" if ai._game_time >= float(value("late_guard_from", 0.0)) else "guard_soldiers", 0))
	return mini(_cap_by_time(), int(value("dark_soldiers", dark_standard) if GameManager.get_player_age(ai.player_id) <= 1 else value("soldiers", 1000)))


func _cap_by_time() -> int:
	var slow: Array = value("soldiers_at", [])
	return 1000 if slow.is_empty() or ai._growth.is_rich() else int(slow[1]) + maxi(0, int((ai._game_time - float(slow[0])) / 60.0 * float(slow[2])))


## The first big attack is never larger than a careful player could have built.
## Whoever is left over comes with the next one.
func trim_first_wave(army: Array) -> Array:
	return army if ai._has_launched_field_attack else army.slice(0, int(value("first_wave_most", army.size())))


## One in the second age, not before `towers_from`: men come first.
func towers_wanted() -> int:
	if GameManager.get_player_age(ai.player_id) >= 3:
		return int(value("towers", 0))
	return mini(1, int(value("towers", 0))) if ai._game_time >= float(value("towers_from", 0.0)) else 0


## A tower comes after the second Town Center, the others in the third age
## while nobody attacks.
func arrange(order: Array) -> Array:
	var due: bool = towers_wanted() > ai._get_building_count(BuildingData.BuildingType.WATCH_TOWER) and GameManager.get_player_age(ai.player_id) == 2 or ai._get_building_count(BuildingData.BuildingType.BLACKSMITH) > 0 and not ai._growth.is_at_war() and GameManager.get_player_age(ai.player_id) >= 3
	if due and int(value("towers", 0)) > 0 and not ai._is_under_pressure and ai._town_center_count >= 2:
		order.erase(BuildingData.BuildingType.WATCH_TOWER)
		order.insert(1, BuildingData.BuildingType.WATCH_TOWER)
	if is_active() and ai._growth.wants_smithy():
		order.erase(BuildingData.BuildingType.BLACKSMITH)
		order.insert(1, BuildingData.BuildingType.BLACKSMITH)
	return order


## "Harder rival" after a won match: one step up, another character, kingdom and
## map than `played` (the settings of that match).
static func harder_than(played: Dictionary) -> Dictionary:
	var next: Dictionary = played.duplicate()
	var map_seed: int = int(played.selected_map_seed)
	next.selected_difficulty = mini(int(played.selected_difficulty) + 1, AIController.Difficulty.HARD)
	next.selected_map_seed = -1
	next.selected_rival = Id.WOLF if int(played.selected_rival) == Id.MASON else Id.MASON if int(played.selected_rival) == Id.WOLF else 1 + posmod(map_seed, NAMES.size())
	var kingdoms: Array = CivilizationData.ORDERED_IDS.filter(func(kingdom: int) -> bool: return kingdom != int(played.selected_opponent_civilization))
	next.selected_opponent_civilization = kingdoms[posmod(map_seed, kingdoms.size())]
	next.selected_map_archetype = posmod(int(played.selected_map_archetype) + 1, MapData.MapArchetype.size())
	return next


## "the Mason, English", or only the kingdom where the match has no characters.
static func describe(settings: Dictionary) -> String:
	var kingdom: String = CivilizationData.get_civilization_name(int(settings.selected_opponent_civilization))
	var named: bool = int(settings.selected_population_limit) >= 80 and int(settings.selected_match_mode) == SkirmishData.MatchMode.STANDARD
	return "%s, %s" % [str(NAMES[int(settings.selected_rival)]).replace("The", "the"), kingdom] if named else "the %s" % kingdom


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
