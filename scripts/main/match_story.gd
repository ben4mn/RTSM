extends Node
## A few facts about this match for the results card: the worst moment, the
## best fight and the best soldier. Read only after the match has ended.

const SECTION := "story"
const SAMPLE_SECONDS := 1.0
## Deaths this close together belong to one fight.
const FIGHT_GAP_SECONDS := 10.0
## A longer silence (a reconnect) restarts the online counters.
const MAX_SAMPLE_GAP_SECONDS := 5.0

var main: Node
## Where each side's Town Center stood when it was last known.
var town_center_places: Array[Vector2] = [Vector2.INF, Vector2.INF]
var _behind: Dictionary = {}
var _best_fight: Dictionary = {}
var _fight: Dictionary = {}
var _best_unit: Dictionary = {}
var _most_villagers: int = 0
var _next_sample: float = 0.0
var _own_losses: int = -1
var _own_kills: int = -1
var _sampled_at: float = 0.0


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
	var now: float = GameManager.game_time
	for owner_id: int in [0, 1]:
		var center: BuildingBase = find_town_center(owner_id)
		if center != null:
			town_center_places[owner_id] = center.global_position
	_most_villagers = maxi(_most_villagers, _villager_count())
	if NetworkSession.is_client():
		# A client knows its own totals, never the rival's army.
		var kills: int = int(main._stats[0].units_killed)
		var losses: int = int(main._stats[0].units_lost)
		if _own_kills >= 0 and now - _sampled_at <= MAX_SAMPLE_GAP_SECONDS and (kills > _own_kills or losses > _own_losses):
			_add_to_fight(maxi(0, kills - _own_kills), maxi(0, losses - _own_losses), 0)
		_own_kills = kills
		_own_losses = losses
		_sampled_at = now
	else:
		var mine: int = _army_size(0)
		var rival: int = _army_size(1)
		if rival - mine >= 6 and rival * 2 >= mine * 3 and rival - mine > int(_behind.get("rival", 0)) - int(_behind.get("mine", 0)):
			_behind = {"mine": mine, "rival": rival, "at": now}
	if not _fight.is_empty() and now - float(_fight.last) > FIGHT_GAP_SECONDS:
		_close_fight()


## Main calls this after the unit has left its owner's list.
func record_death(unit: UnitBase, owner_id: int) -> void:
	if owner_id == 0:
		_consider_best_unit(unit)
	if is_fighter(unit):
		_add_to_fight(1 if owner_id == 1 else 0, 1 if owner_id == 0 else 0, 1 if owner_id == 0 else -1)


func summary() -> Dictionary:
	if not _fight.is_empty():
		_close_fight()
	if not NetworkSession.is_client():
		for unit: Variant in main._player_units[0]:
			if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD:
				_consider_best_unit(unit)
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
		var turned: bool = fight.has("lead_before") and int(fight.lead_before) <= 2 and int(fight.lead_after) >= 5
		lines.append([30 + (down - lost) * 2 + (15 if turned else 0), ("The fight at %s decided it: %d down, %d lost." if turned else "Your best fight came at %s: %d down, %d lost.") % [clock(fight.at), down, lost]])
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


func _add_to_fight(down: int, lost: int, lead_correction: int) -> void:
	var now: float = GameManager.game_time
	if not _fight.is_empty() and now - float(_fight.last) > FIGHT_GAP_SECONDS:
		_close_fight()
	if _fight.is_empty():
		_fight = {"at": now, "down": 0, "lost": 0}
		if not NetworkSession.is_client():
			_fight.lead_before = _army_size(0) - _army_size(1) + lead_correction
	_fight.down += down
	_fight.lost += lost
	_fight.last = now


func _close_fight() -> void:
	var down: int = int(_fight.down)
	var lost: int = int(_fight.lost)
	if down >= 5 and down >= lost * 2 and down - lost > int(_best_fight.get("down", 0)) - int(_best_fight.get("lost", 0)):
		_best_fight = _fight.duplicate()
		if _fight.has("lead_before"):
			_best_fight.lead_after = _army_size(0) - _army_size(1)
	_fight = {}


func _consider_best_unit(unit: UnitBase) -> void:
	if unit.kills > int(_best_unit.get("kills", 0)):
		_best_unit = {"name": UnitData.get_unit_name(unit.unit_type, unit.player_owner), "kills": unit.kills}


func _capture(_codec: RefCounted) -> Dictionary:
	return {"behind": _behind, "best_fight": _best_fight, "fight": _fight, "best_unit": _best_unit, "most_villagers": _most_villagers}.duplicate(true)


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_behind = _restored(saved, "behind", ["mine", "rival", "at"])
	_best_fight = _restored(saved, "best_fight", ["down", "lost", "at"])
	_fight = _restored(saved, "fight", ["down", "lost", "at", "last"])
	_most_villagers = int(saved.get("most_villagers", 0))
	_best_unit = _restored(saved, "best_unit", ["name", "kills"])


static func _restored(saved: Dictionary, key: String, needed: Array) -> Dictionary:
	var value: Variant = saved.get(key)
	return value.duplicate() if value is Dictionary and value.has_all(needed) else {}
