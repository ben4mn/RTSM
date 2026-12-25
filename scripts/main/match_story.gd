extends Node
## A few facts about this match for the results card: the worst moment, the
## biggest fight (as fight_report.gd saw it) and the best soldier. Read only after
## the match has ended.

const SECTION := "story"
const SAMPLE_SECONDS := 1.0

var main: Node
## Where each side's Town Center stood when it was last known.
var town_center_places: Array[Vector2] = [Vector2.INF, Vector2.INF]
var _behind: Dictionary = {}
var _best_fight: Dictionary = {}
var _best_unit: Dictionary = {}
var _most_villagers: int = 0
var _next_sample: float = 0.0


static func install(target_main: Node) -> Node:
	var story: Node = load("res://scripts/main/match_story.gd").new()
	story.name = "MatchStory"
	story.main = target_main
	target_main.add_child(story)
	target_main.ext.register_save(SECTION, story._capture, story._restore)
	return story


func _process(_delta: float) -> void:
	if GameManager.current_state == GameManager.GameState.PLAYING and GameManager.game_time >= _next_sample:
		_next_sample = GameManager.game_time + SAMPLE_SECONDS
		sample()


func sample() -> void:
	for owner_id: int in [0, 1]:
		var center: BuildingBase = find_town_center(owner_id)
		if center != null:
			town_center_places[owner_id] = center.global_position
	_most_villagers = maxi(_most_villagers, _villager_count())
	# A client never knows the rival's army.
	if not NetworkSession.is_client():
		var mine: int = _army_size(0)
		var rival: int = _army_size(1)
		if rival - mine >= 6 and rival * 2 >= mine * 3 and rival - mine > int(_behind.get("rival", 0)) - int(_behind.get("mine", 0)):
			_behind = {"mine": mine, "rival": rival, "at": GameManager.game_time}


## The report hands over every fight once it is over. The one with the most
## fallen on both sides counts, if he won it or it turned the match.
func consider_fight(fight: Dictionary) -> void:
	var down: int = int(fight.down)
	var lost: int = int(fight.lost)
	var told: Dictionary = {"at": fight.at, "down": down, "lost": lost}
	if fight.has("lead_before"):
		told.lead_before = fight.lead_before
		told.lead_after = army_lead()
	if down < 5 or down <= lost and not _turned(told) or down + lost <= int(_best_fight.get("down", 0)) + int(_best_fight.get("lost", 0)):
		return
	_best_fight = told


## Before it the armies were about even or worse, after it yours was ahead.
static func _turned(fight: Dictionary) -> bool:
	return fight.has("lead_before") and int(fight.lead_before) <= 2 and int(fight.lead_after) >= 5


## How many more soldiers you have than the rival.
func army_lead() -> int:
	return _army_size(0) - _army_size(1)


func summary() -> Dictionary:
	if main._fight_report != null:
		for fight: Dictionary in main._fight_report.get_open_fights():
			consider_fight(fight)
	if not NetworkSession.is_client():
		for unit: Variant in main._player_units[0]:
			if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD:
				consider_best_unit(unit)
	return {"villagers_left": _villager_count(), "most_villagers": _most_villagers, "behind": _behind.duplicate(), "best_fight": _best_fight.duplicate(), "best_unit": _best_unit.duplicate()}


func find_town_center(owner_id: int) -> BuildingBase:
	for building: Variant in main._player_buildings[owner_id]:
		if is_instance_valid(building) and building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.state == BuildingBase.State.ACTIVE:
			return building
	return null


static func is_fighter(unit: UnitBase) -> bool:
	return unit.damage > 0.0 and not unit is Villager and unit.unit_type != UnitData.UnitType.SCOUT


## The most striking true line about a win. Stronger facts carry more weight.
static func win_line(stats: Dictionary) -> String:
	var facts: Dictionary = stats.get("facts", {})
	var kills: int = int(stats.get("units_killed", 0))
	var best_weight: int = 0
	var best_line: String = ""
	var lines: Array[Array] = []
	var behind: Dictionary = facts.get("behind", {})
	if not behind.is_empty():
		var mine: int = int(behind.mine)
		lines.append([40 + (int(behind.rival) - mine) * 3, "At %s you had %s against %d. You came back." % [
			clock(behind.at), "no soldiers" if mine == 0 else "1 soldier" if mine == 1 else "%d soldiers" % mine, behind.rival]])
	var fight: Dictionary = facts.get("best_fight", {})
	if not fight.is_empty():
		var down: int = int(fight.down)
		var lost: int = int(fight.lost)
		var turned: bool = _turned(fight)
		@warning_ignore("integer_division")
		lines.append([30 + (down + lost) * 3 / 2 + (15 if turned else 0), ("The fight at %s decided it: you lost %d, they lost %d." if turned else "Your biggest fight came at %s: you lost %d, they lost %d.") % [clock(fight.at), lost, down]])
	if kills >= 5 and int(stats.get("units_lost", -1)) == 0:
		lines.append([90, "You did not lose a single unit."])
	var villagers: int = int(facts.get("villagers_left", -1))
	if villagers >= 0 and villagers <= 9 and int(facts.get("most_villagers", 0)) - villagers >= 3:
		lines.append([76 - villagers * 4, "Won with no villagers left." if villagers == 0 else "Won with 1 villager left." if villagers == 1 else "Won with %d villagers left." % villagers])
	if "Sacred" in str(stats.get("victory_reason", "")):
		lines.append([36, "You held the Sacred Site to the end."])
	if int(stats.get("buildings_lost", -1)) == 0:
		lines.append([20, "Not one of your buildings fell."])
	for entry: Array in lines:
		if int(entry[0]) > best_weight:
			best_weight = entry[0]
			best_line = entry[1]
	return best_line


static func clock(seconds: Variant) -> String:
	var total: int = maxi(0, int(seconds))
	@warning_ignore("integer_division")
	return "%d:%02d" % [total / 60, total % 60]


func _villager_count() -> int:
	var count: int = 0
	for unit: Variant in main._player_units[0]:
		if is_instance_valid(unit) and unit is Villager and unit.current_state != UnitBase.State.DEAD:
			count += 1
	return count


func _army_size(owner_id: int) -> int:
	var count: int = 0
	for unit: Variant in main._player_units[owner_id]:
		if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and is_fighter(unit):
			count += 1
	return count


## Asked when one of your units falls, and for the living at the end.
func consider_best_unit(unit: UnitBase) -> void:
	if unit.kills > int(_best_unit.get("kills", 0)):
		var kind: String = UnitData.get_unit_name(unit.unit_type, unit.player_owner)
		_best_unit = {"name": kind if unit.hero_name.is_empty() else "%s, %s" % [unit.hero_name, kind], "kills": unit.kills}


func _capture(_codec: RefCounted) -> Dictionary:
	return {"behind": _behind, "best_fight": _best_fight, "best_unit": _best_unit, "most_villagers": _most_villagers}.duplicate(true)


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_behind = _restored(saved, "behind", ["mine", "rival", "at"])
	_best_fight = _restored(saved, "best_fight", ["down", "lost", "at"])
	_most_villagers = int(saved.get("most_villagers", 0))
	_best_unit = _restored(saved, "best_unit", ["name", "kills"])


static func _restored(saved: Dictionary, key: String, needed: Array) -> Dictionary:
	var value: Variant = saved.get(key)
	return value.duplicate() if value is Dictionary and value.has_all(needed) else {}
