extends Node
## What the line after a fight says, and when. Rules only, no match.
## Run via tools/run_focused_tests.py --only test_fight_report.

const REPORT := preload("res://scripts/main/fight_report.gd")
const STORY := preload("res://scripts/main/match_story.gd")
const HERE := Vector2(1000, 1000)
const VIEW := Rect2(500, 500, 1000, 1000)
const W := UnitData.UnitType.INFANTRY
const A := UnitData.UnitType.ARCHER
var _failures: Array[String] = []
var _main: FakeMain
var _report: Node


func _ready() -> void:
	GameManager.initialize_game(2)
	_start()
	var hero: UnitBase = _unit(A, 0)
	for index: int in 5:
		_kill(_unit(W, 1), hero)
	_kill(_unit(W, 0))
	_expect(_report.watching, "a fight with your soldiers on the screen is not watched")
	_wait(5.5)
	_expect(_main.hud.lines.is_empty() and _report.watching, "told before the fight was over")
	_report.note_hit(hero)
	_wait(5.5)
	_expect(_main.hud.lines.is_empty(), "a blow does not keep the fight going")
	_wait(1.0)
	_expect_line("You lost 1, they lost 5. Fight won. Best: Archer, 5 kills.")
	_expect(not _report.watching, "the quiet outlasts the fight")
	_expect(_main.hud.action.is_valid(), "the line leads nowhere")
	_main.hud.action.call()
	_expect(_main.visited.distance_to(HERE) < 1.0, "a tap looks at %s" % _main.visited)
	_wait(20.0)
	_expect(_main.hud.lines.is_empty(), "told twice")

	# An enemy fighter still stands there.
	_start()
	hero = _unit(A, 0)
	var foe: UnitBase = _unit(W, 1)
	for index: int in 4:
		_kill(_unit(W, 1), hero)
	_wait(7.0)
	_expect_line("You lost 0, they lost 4")
	# Out of sight is not a reason to doubt a win, a fight you left is.
	_start()
	foe = _unit(W, 1)
	hero = _unit(A, 0)
	for index: int in 4:
		_kill(_unit(W, 1), hero)
	_main.game_map.hidden.append(foe)
	_wait(7.0)
	_expect_line("You lost 0, they lost 4. Fight won. Best: Archer, 4 kills.")
	_start()
	for index: int in 4:
		_kill(_unit(W, 1))
	_main.game_map.ground_seen = false
	_wait(7.0)
	_expect_line("You lost 0, they lost 4")
	# Value decides, not heads: three Warriors for three Horsemen is no win.
	_start()
	for index: int in 3:
		_kill(_unit(W, 1))
		_kill(_unit(UnitData.UnitType.CAVALRY, 0))
	_wait(7.0)
	_expect_line("You lost 3, they lost 3")
	# Too small, unseen, or a villager hunt.
	_start()
	_kill(_unit(W, 1))
	_kill(_unit(W, 0))
	_wait(7.0)
	_expect(_main.hud.lines.is_empty(), "a scuffle is told: %s" % [_main.hud.lines])
	for index: int in 4:
		foe = _unit(W, 1)
		_main.game_map.hidden.append(foe)
		_kill(foe)
	for index: int in 2:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
	_wait(7.0)
	_expect(_main.hud.lines.is_empty(), "unseen deaths or two villagers make a fight: %s" % [_main.hud.lines])
	# A raid tells the villagers and the gold, also gold from a House just before,
	# but not what was paid elsewhere.
	_start()
	_report.note_loot({"gold": 40}, HERE)
	_report.note_loot({"gold": 500}, HERE + Vector2(3000, 0))
	for index: int in 10:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
		_report.note_loot({"gold": 20, "food": 7}, HERE)
	for index: int in 4:
		_kill(_unit(W, 0))
	_report._restore(JSON.parse_string(JSON.stringify(_report._capture(null))), null)
	_wait(7.0)
	_expect_line("Raid: +240 gold. 10 villagers. You lost 4")
	_start()
	for index: int in 3:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
		_kill(_unit(W, 1))
	_kill(_unit(UnitData.UnitType.VILLAGER, 1))
	_kill(_unit(W, 0))
	_wait(7.0)
	_expect_line("Raid: 4 villagers. You lost 1, they lost 3")
	# Where more soldiers fell it was a fight.
	_start()
	for index: int in 3:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
	for index: int in 4:
		_kill(_unit(W, 1))
	_kill(_unit(W, 0))
	_wait(7.0)
	_expect_line("You lost 1, they lost 4. Fight won.")
	# Told in the middle, it is told again when villagers fell since.
	_start()
	for index: int in 2:
		_kill(_unit(W, 0))
	_expect(_report.tell_fallen(HERE) == "they lost none, you 2", "the fallen: '%s'" % _report.tell_fallen(HERE))
	for index: int in 5:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
	_wait(7.0)
	_expect_line("Raid: 5 villagers. You lost 2")
	# A blow far away does not lose what a House paid here.
	_start()
	_report.note_loot({"gold": 40}, HERE)
	var far: UnitBase = _unit(W, 0)
	far.global_position = HERE + Vector2(3000, 0)
	_report.note_hit(far)
	for index: int in 3:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
	_wait(7.0)
	_expect_line("Raid: +40 gold. 3 villagers")
	_start()
	for index: int in 3:
		_kill(_unit(UnitData.UnitType.VILLAGER, 1))
	_wait(7.0)
	_expect_line("Raid: 3 villagers")
	_expect(NoticeRules.TABLE.any(func(row: Array) -> bool: return "Raid: 3 villagers".begins_with(row[0]) and row[1] == NoticeRules.To.LANE), "the lane does not know a raid")
	_start()
	# Your own villagers are not kept quiet.
	for index: int in 3:
		_kill(_unit(W, 1))
	for index: int in 5:
		_kill(_unit(UnitData.UnitType.VILLAGER, 0))
	_wait(7.0)
	_expect_line("You lost 5 Villagers, they lost 3")
	# Two places, two fights. Neither is on the screen.
	_start()
	for index: int in 3:
		_kill(_unit(W, 1, HERE + Vector2(3000, 0)))
		_kill(_unit(W, 0, HERE + Vector2(0, 3000)))
	_unit(A, 0, HERE + Vector2(3000, 0))
	_report.check(VIEW)
	_expect(not _report.watching, "a fight elsewhere silences the hints")
	_wait(7.0)
	_expect(_main.hud.lines.size() == 1, "the second result pushes the first away: %s" % [_main.hud.lines])
	_report.tell(5.5)
	_expect(_main.hud.lines.size() == 1, "the first result was cut short")
	_report.tell(1.0)
	_expect(_main.hud.lines.size() == 2 and "You lost 0, they lost 3. Fight won." in _main.hud.lines and "You lost 3, they lost 0" in _main.hud.lines, "two fights: %s" % [_main.hud.lines])
	# The card at the end tells the same fights, not a sum of both places.
	_start()
	for index: int in 7:
		if index < 6:
			_kill(_unit(W, 1))
		_kill(_unit(W, 1, HERE + Vector2(3000, 0)))
	_wait(7.0)
	var best: Dictionary = _main._match_story.summary().best_fight
	_expect(int(best.get("down", 0)) == 7 and int(best.get("lost", -1)) == 0, "two fights became one: %s" % best)
	# A tapped line makes room for the next.
	_main.hud.action.call()
	_report.tell(0.6)
	_expect(_main.hud.lines.size() == 2, "the next result waits for a line that is gone")
	# A fight goes on after a reload, without a best soldier from half a count.
	_start()
	hero = _unit(A, 0)
	for index: int in 3:
		_kill(_unit(W, 1), hero)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(_report._capture(null)))
	_report._restore(saved, null)
	for index: int in 2:
		_kill(_unit(W, 1), hero)
	_wait(7.0)
	_expect_line("You lost 0, they lost 5. Fight won.")
	_report._restore({"open": [4, {"down": 3}]}, null)
	_expect(_report.get_open_fights().is_empty(), "a damaged save invents a fight")
	# Online: the kill count tells the dead from those who walked away.
	_start()
	var leaving: Array[UnitBase] = []
	for index: int in 5:
		leaving.append(_unit(W, 1))
		leaving[index].hp = 10.0 if index < 3 else 60.0
	for unit: UnitBase in leaving:
		_report.note_hit(unit)
		_main._player_units[1].erase(unit)
		_report.note_vanished(unit)
	_report.settle_vanished(3)
	_wait(7.0)
	_expect_line("You lost 0, they lost 3. Fight won.")
	for unit: UnitBase in leaving:
		unit.free()
	_stop()
	for failure: String in _failures:
		push_error("[FAIL] fight_report: " + failure)
	if _failures.is_empty():
		print("[PASS] fight_report: honest wins, seen deaths only, value, places, small fights, online replicas")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _start() -> void:
	_stop()
	GameManager.game_time = 100.0
	_main = FakeMain.new()
	_report = REPORT.new()
	_report.main = _main
	_main._fight_report = _report
	_main._match_story = STORY.new()
	_main._match_story.main = _main


func _stop() -> void:
	if _main == null:
		return
	for units: Array in _main._player_units:
		for unit: UnitBase in units:
			unit.free()
	_report.free()
	_main._match_story.free()
	_main.hud.free()
	_main.game_map.free()
	_main.free()


func _kill(unit: UnitBase, killer: UnitBase = null) -> void:
	_report.note_hit(unit)
	_main._player_units[unit.player_owner].erase(unit)
	_report.note_death(unit)
	if killer != null:
		_report.note_kill(killer, unit)
	_report.check(VIEW)
	unit.free()


func _wait(seconds: float) -> void:
	GameManager.game_time += seconds
	_report.check(VIEW)


func _unit(type: int, owner_id: int, place: Vector2 = HERE) -> UnitBase:
	var unit: UnitBase = Villager.new() if type == UnitData.UnitType.VILLAGER else UnitBase.new()
	unit.unit_type = type
	unit.player_owner = owner_id
	unit.position = place
	unit.damage = 5.0
	unit.hp = 60.0
	unit.max_hp = 60.0
	_main._player_units[owner_id].append(unit)
	return unit


func _expect_line(wanted: String) -> void:
	_expect(_main.hud.lines == [wanted], "'%s' instead of '%s'" % [_main.hud.lines, wanted])
	_main.hud.lines.clear()


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)


class FakeMain extends Node:
	var _player_units: Array[Array] = [[], []]
	var _fight_report: Node
	var _match_story: Node
	var hud := FakeHud.new()
	var _battlefield_feedback := FakeCards.new()
	var game_map := FakeMap.new()
	var visited := Vector2.INF
	func _on_minimap_clicked(place: Vector2) -> void:
		visited = place


class FakeCards extends RefCounted:
	func settle_battle(_place: Vector2) -> void:
		pass


class FakeHud extends Node:
	var lines: Array[String] = []
	var action: Callable
	var watching: bool = false
	func show_notification(text: String, _color: Color, _duration: float, tapped: Callable) -> void:
		lines.append(text)
		action = tapped
	func set_watching_fight(value: bool) -> void:
		watching = value


class FakeMap extends Node:
	var hidden: Array[UnitBase] = []
	var ground_seen: bool = true
	func is_entity_visible_to_player(unit: UnitBase, _viewer: int) -> bool:
		return unit not in hidden
	func world_to_tile(place: Vector2) -> Vector2i:
		return Vector2i(place)
	func is_tile_visible_to_player(_tile: Vector2i, _viewer: int) -> bool:
		return ground_seen
