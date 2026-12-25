extends Node
## Facts, best times and the last result that outlives a reload.
## Run via tools/run_focused_tests.py --only test_match_story.

const RECORDS := preload("res://scripts/managers/solo_records.gd")
const STORY := preload("res://scripts/main/match_story.gd")
var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_lines()
	_tracking()
	_records()
	for failure: String in _failures:
		push_error("[FAIL] match_story: " + failure)
	if _failures.is_empty():
		print("[PASS] match_story: true lines only, fights, comebacks, best soldier, records, corrupt files and an unseen result")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _lines() -> void:
	_expect(STORY.win_line({}).is_empty(), "a match without facts tells a story")
	var plain := {"units_killed": 12, "units_lost": 9, "buildings_lost": 2, "facts": {"villagers_left": 5, "most_villagers": 6}}
	_expect(STORY.win_line(plain).is_empty(), "a few villagers from the start are not a story")
	plain.facts.most_villagers = 22
	_expect(STORY.win_line(plain) == "Won with 5 villagers left.", STORY.win_line(plain))
	plain.facts.behind = {"mine": 4, "rival": 15, "at": 372.0}
	_expect(STORY.win_line(plain) == "At 6:12 you had 4 soldiers against 15. You came back.", STORY.win_line(plain))
	plain.facts.best_fight = {"at": 540.0, "down": 20, "lost": 2, "lead_before": -3, "lead_after": 14}
	_expect(STORY.win_line(plain) == "The fight at 9:00 decided it: you lost 2, they lost 20.", STORY.win_line(plain))
	_expect(STORY.win_line({"facts": {"best_fight": {"at": 271.0, "down": 15, "lost": 13}}}) == "Your biggest fight came at 4:31: you lost 13, they lost 15.", "the biggest fight reads differently")
	_expect(STORY.win_line({"units_killed": 9, "units_lost": 0}) == "You did not lose a single unit.", "a perfect army is not told")


func _tracking() -> void:
	var main := FakeMain.new()
	var story: Node = STORY.new()
	story.main = main
	var foes: Array[UnitBase] = []
	for index: int in 8:
		foes.append(_unit(UnitData.UnitType.INFANTRY, 1))
	main._player_units[1].append_array(foes)
	var hero: UnitBase = _unit(UnitData.UnitType.ARCHER, 0)
	main._player_units[0].append(hero)
	GameManager.game_time = 100.0
	story.sample()
	var fight: Dictionary = {"at": 100.0, "down": 0, "lost": 0, "lead_before": story.army_lead()}
	main._fight_report.fights.append(fight)
	for foe: UnitBase in foes:
		main._player_units[1].erase(foe)
		GameManager.game_time += 2.0
		fight.down += 1
		hero.kills += 1
	GameManager.game_time += 30.0
	story.sample()
	_expect(int(story.summary().best_fight.get("down", 0)) == 8, "a fight still going on at the end is forgotten")
	main._fight_report.fights.clear()
	story.consider_fight(fight)
	story.consider_fight({"at": 150.0, "down": 6, "lost": 0})
	story.consider_fight({"at": 155.0, "down": 14, "lost": 16})
	_expect(int(story.summary().best_fight.down) == 8, "a lost fight is honoured: %s" % story.summary().best_fight)
	story.consider_fight({"at": 160.0, "down": 14, "lost": 9})
	story.consider_fight({"at": 170.0, "down": 9, "lost": 1})
	# The best soldier still counts after falling.
	main._player_units[0].erase(hero)
	story.consider_best_unit(hero)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(story._capture(null)))
	var resumed: Node = STORY.new()
	resumed.main = main
	resumed._restore(saved, null)
	for told: Dictionary in [resumed.summary(), story.summary()]:
		_expect(int(told.behind.get("mine", -1)) == 1 and int(told.behind.get("rival", -1)) == 8, "worst moment: %s" % told.behind)
		_expect(int(told.best_fight.get("down", 0)) == 14 and int(told.best_fight.get("lost", -1)) == 9, "best fight: %s" % told.best_fight)
		_expect(int(told.best_unit.get("kills", 0)) == 8, "best soldier: %s" % told.best_unit)
	resumed._restore({"behind": 4, "best_fight": {"down": 3}}, null)
	_expect(resumed.summary().behind.is_empty() and resumed.summary().best_fight.is_empty(), "a damaged save invents facts")
	for unit: UnitBase in foes + ([hero] as Array[UnitBase]):
		unit.free()
	story.free()
	resumed.free()
	main.free()


func _records() -> void:
	var path: String = RECORDS.file_path()
	_expect(not path.is_empty() and path.get_base_dir() == SoloSave.SLOTS[0].get_base_dir(), "records are not beside the save: " + path)
	if FileAccess.file_exists(path):
		_expect(false, "Use an empty test profile. An existing file was left alone.")
		return
	_expect(RECORDS.take_unseen().is_empty(), "a new profile has a last match")
	_expect(RECORDS.best_line(0, 0) == "" and RECORDS.best_line(1, 0) == "", "somebody who never won has a best time")
	var first: Dictionary = RECORDS.finish(true, 600.0, 1, 0)
	_expect(first.is_new and first.previous < 0.0, "the first win is a record")
	_expect(not RECORDS.finish(true, 700.0, 1, 0).is_new and is_equal_approx(RECORDS.finish(true, 700.0, 1, 0).best, 600.0), "a slower win replaced the best")
	_expect(RECORDS.finish(true, 900.0, 2, 0).is_new and RECORDS.finish(true, 900.0, 1, 1).is_new, "difficulty and rules keep their own times")
	_expect(is_equal_approx(RECORDS.finish(true, 552.0, 1, 0).previous, 600.0), "the old best is unknown")
	_expect(RECORDS.best_line(1, 0) == "Your best: 9:12." and RECORDS.best_line(0, 0) == "", "the best time: '%s', '%s'" % [RECORDS.best_line(1, 0), RECORDS.best_line(0, 0)])
	_expect(RECORDS.best_line(2, 1) == "Not beaten yet." and RECORDS.best_line(0, 1) == "", "the next level: '%s'" % RECORDS.best_line(2, 1))
	_expect(not RECORDS.finish(false, 60.0, 1, 0).is_new, "a defeat set a record")
	# A page closed during the ending: told once in the menu, never replayed.
	var missed: Dictionary = RECORDS.take_unseen()
	_expect(missed.get("won") == false and RECORDS.take_unseen().is_empty(), "an unseen result was lost or repeated")
	RECORDS.finish(true, 800.0, 1, 0)
	RECORDS.mark_seen()
	_expect(RECORDS.take_unseen().is_empty(), "a seen card is told again")
	for damage: String in ["{\"best\": {\"0:1\":", "[]", "{\"best\": 4}", ""]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(damage)
		file.close()
		var after: Dictionary = RECORDS.finish(true, 999.0, 1, 0)
		_expect(is_equal_approx(after.best, 552.0), "a damaged file lost the best time: %s -> %s" % [damage, after])
	for suffix: String in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)


func _unit(type: UnitData.UnitType, owner_id: int) -> UnitBase:
	var unit := UnitBase.new()
	unit.unit_type = type
	unit.player_owner = owner_id
	unit.damage = 5.0
	return unit


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)


class FakeReport extends RefCounted:
	var fights: Array[Dictionary] = []
	func get_open_fights() -> Array[Dictionary]:
		return fights


class FakeMain extends Node:
	var _fight_report := FakeReport.new()
	var _stats: Array[Dictionary] = [{}, {}]
	var _player_units: Array[Array] = [[], []]
	var _player_buildings: Array[Array] = [[], []]
