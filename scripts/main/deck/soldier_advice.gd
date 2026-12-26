class_name SoldierAdvice
extends RefCounted
## What the line says by itself, when it is news: what beats the enemy army, once
## for each new main kind in it, what the arrows of a Town Center do to those
## sent there without Siege, and what brings it down.

const AGAIN_SECONDS := 90.0
const READ_SECONDS := 5.0
## So many at one Town Center are an attack on it.
const BESIEGERS := 8
## So many win under its arrows without Siege, those included who are there already.
const MANY := 20
const THERE_TILES := 12.0
const ARROWS := "Its arrows are deadly. Bring Siege, or many men."
## So many strike a Town Center in which people hide, and in so many seconds it
## loses less than this part of its health: it will not fall like that.
const STRIKERS := 4
const WATCH_SECONDS := 6.0
const LITTLE := 0.05
const INSIDE_TIMES := 2
const INSIDE_AGAIN_SECONDS := 60.0
const SECTION := "arrows_told"

var _main: Node2D
var _deck: ControlDeck
## The kind of enemy it spoke of last, and when (match time).
var _against: int = -1
var _told_at: float = -AGAIN_SECONDS
var _siege_told: bool = false
var _arrows_told: bool = false
## {town: BuildingBase id, hp, at}: the one they strike, or {}.
var _struck: Dictionary = {}
var _inside_told: int = 0
var _inside_at: float = -INSIDE_AGAIN_SECONDS


func _init(main: Node2D, deck: ControlDeck) -> void:
	_main = main
	_deck = deck
	BattleMarks.install(main)
	main.game_map.selection_mgr.order_given.connect(_on_order_given)
	if main.ext != null:
		main.ext.register_save(SECTION, func(_codec: RefCounted) -> Dictionary: return {"told": _arrows_told, "inside": _inside_told},
			func(_saved: Dictionary, _codec: RefCounted) -> void: pass, func(saved: Dictionary, _codec: RefCounted) -> void:
				_arrows_told = bool(saved.get("told", false))
				_inside_told = int(saved.get("inside", 0)))


## Once in a match. The order stands: it only says what waits for them.
func _on_order_given(order: TapRules.Order, target: Node2D) -> void:
	if _arrows_told or order not in [TapRules.Order.ATTACK, TapRules.Order.MARCH, TapRules.Order.STORM, TapRules.Order.NEXT]:
		return
	var town := target as BuildingBase
	var is_town: bool = town != null and town.player_owner != 0 and town.building_type == BuildingData.BuildingType.TOWN_CENTER and UnitBattleSense.shoots(town) and not FallingTown.is_falling(town)
	var seen: String = _main.game_map.selection_mgr.seen_name
	if not is_town and seen != str(BuildingData.get_building_stats(BuildingData.BuildingType.TOWN_CENTER)["name"]):
		return
	var sent: Array = _main.game_map.selection_mgr.selected.filter(_main._is_live_owned_fighter)
	var place: Vector2 = town.global_position if is_town else _main.game_map.selection_mgr.order_place
	var men: Array = _main._player_units[0].filter(func(entry: Variant) -> bool:
		return _main._is_live_owned_fighter(entry) and (entry in sent or FieldOrders.tiles_between(entry.global_position, place) <= THERE_TILES))
	if sent.is_empty() or men.size() >= MANY or men.any(func(man: UnitBase) -> bool: return man.unit_type == UnitData.UnitType.SIEGE):
		return
	_arrows_told = true
	_deck.say(ARROWS, READ_SECONDS)


## About once a second. `answer`: see EnemySightings.best_answer.
func tick(answer: Dictionary) -> void:
	var in_vain: bool = _is_struck_in_vain()
	# It never talks over an answer to something the player did, nor over a building's
	# question where it should stand.
	if _deck.is_saying() or _deck.snapshot.get("build", {}).get("asks", false):
		return
	if not _siege_told and _is_siege_wanted():
		_siege_told = true
		_deck.say(siege_line(), READ_SECONDS)
	elif in_vain and _inside_told < INSIDE_TIMES and GameManager.game_time - _inside_at >= INSIDE_AGAIN_SECONDS:
		_inside_told += 1
		_inside_at = GameManager.game_time
		_deck.say(inside_line(), READ_SECONDS)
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


## How many Warriors one is worth, by the numbers of both.
static func siege_line() -> String:
	var line: String = "One Siege breaks a Town Center as fast as %d Warriors." % roundi(_razes(UnitData.UnitType.SIEGE) / _razes(UnitData.UnitType.INFANTRY))
	var age: int = TrainOffers.age_needed(UnitData.UnitType.SIEGE)
	return line + (" It comes with %s." % DeckWords.AGES[age] if GameManager.get_player_age(0) < age else "")


static func inside_line() -> String:
	var age: int = TrainOffers.age_needed(UnitData.UnitType.SIEGE)
	return "Villagers inside shoot. " + ("Siege comes with %s." % DeckWords.AGES[age] if GameManager.get_player_age(0) < age else "Bring Siege.")


## They strike a Town Center in which villagers hide, without Siege, and it hardly
## loses health.
func _is_struck_in_vain() -> bool:
	var men: Array = _main._player_units[0].filter(_main._is_live_owned_fighter)
	var strikers: Dictionary[BuildingBase, int] = {}
	for man: UnitBase in men:
		var target := man.attack_building_target as BuildingBase if is_instance_valid(man.attack_building_target) else null
		if man.current_state == UnitBase.State.ATTACKING and target != null and target.building_type == BuildingData.BuildingType.TOWN_CENTER:
			strikers[target] = strikers.get(target, 0) + 1
	for town: BuildingBase in strikers:
		if strikers[town] < STRIKERS or not Garrison.garrisoned_units(town).any(func(unit: UnitBase) -> bool: return unit is Villager) \
				or men.any(func(man: UnitBase) -> bool: return man.unit_type == UnitData.UnitType.SIEGE and FieldOrders.tiles_between(man.global_position, town.global_position) <= THERE_TILES):
			continue
		if _struck.get("town", 0) != town.get_instance_id():
			_struck = {"town": town.get_instance_id(), "hp": town.hp, "at": GameManager.game_time}
		if GameManager.game_time - float(_struck["at"]) < WATCH_SECONDS:
			return false
		var lost: float = float(_struck["hp"]) - town.hp
		_struck = {}
		return lost < town.max_hp * LITTLE
	_struck = {}
	return false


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
