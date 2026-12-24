class_name SoldierAdvice
extends RefCounted
## Two things the line says by itself, when they are news: what beats the enemy
## army, once for each new main kind in it, and what brings a Town Center down.

const AGAIN_SECONDS := 90.0
const READ_SECONDS := 5.0
## So many at one Town Center are an attack on it.
const BESIEGERS := 8
const NUMBERS: Array[String] = ["", "", "twice", "three times", "four times", "five times", "six times", "seven times", "eight times", "nine times", "ten times"]

var _main: Node2D
var _deck: ControlDeck
## The kind of enemy it spoke of last, and when (match time).
var _against: int = -1
var _told_at: float = -AGAIN_SECONDS
var _siege_told: bool = false


func _init(main: Node2D, deck: ControlDeck) -> void:
	_main = main
	_deck = deck


## About once a second. `answer`: see EnemySightings.best_answer.
func tick(answer: Dictionary) -> void:
	# It never talks over an answer to something the player did.
	if _deck.is_saying():
		return
	if not _siege_told and _is_siege_wanted():
		_siege_told = true
		_deck.say(siege_line(), READ_SECONDS)
	elif not answer.is_empty() and answer["against"] != _against and GameManager.game_time - _told_at >= AGAIN_SECONDS and not _is_hard():
		_against = answer["against"]
		_told_at = GameManager.game_time
		_deck.say(counter_line(answer), READ_SECONDS)


static func counter_line(answer: Dictionary) -> String:
	var enemies: String = DeckWords.units(answer["against"])
	var ours: String = DeckWords.units(answer["type"])
	if answer["count"] == 0:
		return "Their %s hurt you. %s beat them." % [enemies, ours]
	return "They have %d %s. %s beat them." % [answer["count"], enemies if answer["count"] > 1 else DeckWords.unit(answer["against"]), ours]


## Against a Warrior, by the numbers of both.
static func siege_line() -> String:
	var line: String = "Siege breaks a Town Center %s as fast." % NUMBERS[clampi(roundi(_razes(UnitData.UnitType.SIEGE) / _razes(UnitData.UnitType.INFANTRY)), 2, NUMBERS.size() - 1)]
	var age: int = TrainOffers.age_needed(UnitData.UnitType.SIEGE)
	return line + (" It comes with %s." % DeckWords.AGES[age] if GameManager.get_player_age(0) < age else "")


static func _razes(type: int) -> float:
	var stats: Dictionary = UnitData.get_unit_stats(type, 0)
	return float(stats["damage"]) * float(stats.get("bonus_vs_buildings", 1.0)) / maxf(0.1, float(stats.get("attack_interval", 1.0)))


func _is_siege_wanted() -> bool:
	var at: Dictionary[BuildingBase, int] = {}
	for entry: Variant in _main._player_units[0]:
		if not _main._is_live_owned_fighter(entry):
			continue
		if entry.unit_type == UnitData.UnitType.SIEGE:
			return false
		var target: Variant = entry.attack_building_target
		if entry.current_state == UnitBase.State.ATTACKING and is_instance_valid(target) and target.building_type == BuildingData.BuildingType.TOWN_CENTER:
			at[target] = at.get(target, 0) + 1
	return not at.is_empty() and at.values().max() >= BESIEGERS


func _is_hard() -> bool:
	return not NetworkSession.is_network_match() and is_instance_valid(_main.ai_controller) and _main.ai_controller.difficulty == AIController.Difficulty.HARD
