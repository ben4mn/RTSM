extends Node
## What each fight on the field came to, told once when it is over. It also
## knows whether you are watching a fight, so that hints can wait.
## The fallen of the rival count only when you saw them fall.

const FIGHT_RADIUS := 480.0
## No blow near there for this long: the fight is over.
const QUIET_SECONDS := 6.0
const MIN_FALLEN := 3
const CHECK_SECONDS := 0.25
const LINE_SECONDS := 6.0
## How fast the middle of a fight follows the blows.
const DRIFT := 0.1
const STORY := preload("res://scripts/main/match_story.gd")

var main: Node
## True while a fight of yours goes on in view, pauses between blows included.
## Everything that waits for the end of a fight asks this.
var watching: bool = false
## Each: place, last, down, lost, workers, down_value, lost_value and
## best {soldier id: {name, kills}}.
var _fights: Array[Dictionary] = []
var _next_check: float = 0.0
## Online: rivals that left the last snapshot. Its kill count says how many died.
var _vanished: Array[Dictionary] = []


static func install(target_main: Node) -> Node:
	var report: Node = load("res://scripts/main/fight_report.gd").new()
	report.name = "FightReport"
	report.main = target_main
	target_main.add_child(report)
	return report


func _process(_delta: float) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or absf(GameManager.game_time - _next_check) < CHECK_SECONDS:
		return
	_next_check = GameManager.game_time
	var view: Transform2D = get_viewport().get_canvas_transform()
	check(view.affine_inverse() * get_viewport().get_visible_rect())


## `view` is the part of the world on the screen.
func check(view: Rect2) -> void:
	for index: int in range(_fights.size() - 1, -1, -1):
		var fight: Dictionary = _fights[index]
		if GameManager.game_time - float(fight.last) >= QUIET_SECONDS:
			_fights.remove_at(index)
			var line: String = describe(fight)
			if not line.is_empty():
				main.hud.show_notification(line, KingdomTheme.TEAL if line.begins_with("Fight won") else KingdomTheme.PARCHMENT, LINE_SECONDS, main._on_minimap_clicked.bind(fight.place))
				main._battlefield_feedback.settle_battle(fight.place)
	watching = _is_watching(view)
	main.hud.set_watching_fight(watching)


func _is_watching(view: Rect2) -> bool:
	for fight: Dictionary in _fights:
		if view.has_point(fight.place) and _has_fighter_near(0, fight.place):
			return true
	return false


## A unit lost health. Blows you cannot see stay unknown.
func note_hit(unit: UnitBase) -> void:
	if unit.get("wildlife_hit") != true and _is_seen(unit):
		_fight_at(unit.global_position)


## Main calls this after the unit has left its owner's list.
func note_death(unit: UnitBase) -> void:
	if unit.get("wildlife_hit") == true or not _is_seen(unit):
		return
	_add_fallen(unit.player_owner, unit.unit_type, STORY.is_fighter(unit), unit.global_position)


## One of your soldiers struck the last blow.
func note_kill(attacker: UnitBase, defender: UnitBase) -> void:
	if attacker.player_owner != 0 or not STORY.is_fighter(defender) or not _is_seen(defender):
		return
	var best: Dictionary = _fight_at(defender.global_position).best
	var entry: Dictionary = best.get_or_add(attacker.get_instance_id(), {"name": UnitData.get_unit_name(attacker.unit_type, 0), "kills": 0})
	entry.kills += 1


## Online: a replica left the snapshot. Your own units only leave by dying. A
## rival's may have walked out of sight, so wait for the kill count.
func note_vanished(unit: UnitBase) -> void:
	if unit.player_owner == 0:
		note_death(unit)
	elif _is_seen(unit):
		_vanished.append({"type": unit.unit_type, "fighter": STORY.is_fighter(unit), "place": unit.global_position, "health": unit.hp / maxf(1.0, unit.max_hp)})


func settle_vanished(kills: int) -> void:
	_vanished.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.health < b.health)
	for rival: Dictionary in _vanished.slice(0, maxi(0, kills)):
		_add_fallen(1, rival.type, rival.fighter, rival.place)
	_vanished.clear()


## The line for a fight that is over, or "" when it was too small to tell.
func describe(fight: Dictionary) -> String:
	if int(fight.down) + int(fight.lost) < MIN_FALLEN:
		return ""
	var tally: String = "%d down, %d lost" % [fight.down, fight.lost]
	if int(fight.workers) > 0:
		tally += " and %d Villager%s" % [fight.workers, "" if int(fight.workers) == 1 else "s"]
	if int(fight.down) == 0 or fight.down_value < fight.lost_value or not _is_ground_seen(fight.place) or _has_fighter_near(1, fight.place):
		return tally
	var best: Dictionary = {}
	for entry: Dictionary in fight.best.values():
		if int(entry.kills) > int(best.get("kills", 1)):
			best = entry
	return "Fight won: %s.%s" % [tally, " Best: %s, %d." % [best.name, best.kills] if not best.is_empty() else ""]


func _add_fallen(owner_id: int, unit_type: int, fighter: bool, place: Vector2) -> void:
	var fight: Dictionary = _fight_at(place)
	var value: int = 0
	for amount: int in UnitData.get_unit_cost(unit_type, owner_id).values():
		value += amount
	if owner_id == 0:
		fight.lost_value += value
		if fighter:
			fight.lost += 1
		elif unit_type == UnitData.UnitType.VILLAGER:
			fight.workers += 1
	elif fighter:
		fight.down += 1
		fight.down_value += value


## The fight going on around this place, or a new one.
func _fight_at(place: Vector2) -> Dictionary:
	var nearest: Dictionary = {}
	for fight: Dictionary in _fights:
		if GameManager.game_time - float(fight.last) < QUIET_SECONDS and place.distance_to(fight.place) <= FIGHT_RADIUS \
				and (nearest.is_empty() or place.distance_to(fight.place) < place.distance_to(nearest.place)):
			nearest = fight
	if nearest.is_empty():
		nearest = {"place": place, "down": 0, "lost": 0, "workers": 0, "down_value": 0, "lost_value": 0, "best": {}}
		_fights.append(nearest)
	nearest.place = (nearest.place as Vector2).lerp(place, DRIFT)
	nearest.last = GameManager.game_time
	return nearest


func _has_fighter_near(owner_id: int, place: Vector2) -> bool:
	for unit: Variant in main._player_units[owner_id]:
		if is_instance_valid(unit) and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] and unit.global_position.distance_to(place) <= FIGHT_RADIUS and STORY.is_fighter(unit) and _is_seen(unit):
			return true
	return false


func _is_seen(unit: UnitBase) -> bool:
	return main.game_map.is_entity_visible_to_player(unit, 0)


func _is_ground_seen(place: Vector2) -> bool:
	return main.game_map.is_tile_visible_to_player(main.game_map.world_to_tile(place), 0)
