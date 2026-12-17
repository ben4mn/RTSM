extends Node
## Feed real Site status and injury/loss receipts to the optional lessons.
## The HUD owns the changing countdown. Guidance should stay still as it ticks.

const SITE := preload("res://scripts/map/sacred_site.gd")
const LESSONS := preload("res://scripts/main/match_learning.gd")
var _coach := LESSONS.new()
var _site := SITE.new()
var _failures: Array[String] = []


func _ready() -> void:
	var warrior := UnitBase.new()
	warrior.unit_type = UnitData.UnitType.INFANTRY
	var archer := UnitBase.new()
	archer.unit_type = UnitData.UnitType.ARCHER
	_coach.observe_training(warrior, 1.0)
	_coach.observe_training(archer, 2.0)
	_coach.observe_state([warrior, archer], [], [], _site, 3.0)
	_test_standard()
	_test_control_race()

	warrior.hp = warrior.max_hp * 0.5
	_coach.observe_damage(warrior, 4.0)
	var retreat := _coach.observe_state([warrior, archer], [], [], _site, 5.0)
	_expect(retreat.lesson == "retreat" and "double-tap" in retreat.text.to_lower() and "ground" in retreat.text and "hold" not in retreat.text.to_lower(), retreat.text)
	_coach.observe_loss(warrior)
	var army := _coach.observe_state([archer], [], [], _site, 6.0)
	_expect(army.lesson == "recovery" and "Army" in army.text and "Recruit" in army.text, army.text)
	var worker := UnitBase.new()
	worker.unit_type = UnitData.UnitType.VILLAGER
	_coach.observe_loss(worker)
	var recovery := _coach.observe_state([archer], [], [], _site, 7.0)
	_expect(recovery.lesson == "recovery" and recovery.unit_type == UnitData.UnitType.VILLAGER and "Home" in recovery.text and "Villager" in recovery.text, recovery.text)
	worker.free()
	warrior.free()
	archer.free()
	_site.free()
	if _failures.is_empty():
		print("[PASS] lesson_truth: site phases, stable live guidance, retreat and recovery")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_standard() -> void:
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)
	var wake := _clock(_site.victory_wake_time)
	_site.victory_hold_time = 367.0
	var neutral := _text()
	_expect(wake in neutral and "6:07" not in neutral, neutral)
	_site.owning_player = 0
	_site.state = SITE.SiteState.CAPTURING
	var claiming := _text()
	_expect("ring" in claiming and wake in claiming and "Hold for" not in claiming, claiming)
	_site.state = SITE.SiteState.CAPTURED
	var waiting := _text()
	_expect(wake in waiting and "6:07" in waiting and "gold" in waiting.to_lower(), waiting)
	_site.state = SITE.SiteState.CONTESTED
	var early := _text()
	_expect(wake in early and "drain" not in early, early)

	_site.victory_wake_time = 0.0
	_expect("drain" not in _text(), "No time has accrued yet")
	_site.victory_timer = 10.0
	_expect("drain" in _text(), "A scored Standard contest drains time")
	_site.state = SITE.SiteState.CAPTURED
	_site.garrison_paused = true
	var unguarded := _text()
	_expect("fighter" in unguarded and "drain" in unguarded, unguarded)
	_site.victory_timer = 0.0
	_expect("fighter" in _text() and "drain" not in _text(), "Empty, unguarded clock")
	_site.garrison_paused = false
	_site.clock_ticking = true
	_site.victory_timer = 1.0
	var holding := _text()
	_site.victory_timer = _site.victory_hold_time - 9.0
	_expect(_text() == holding and "fighter" in holding and ":" not in holding and holding.length() <= 42, holding)
	_site.owning_player = 1
	_expect("contest" in _text(), "Interrupt the rival's clock")


func _test_control_race() -> void:
	_site.configure_match_mode(SkirmishData.MatchMode.QUICK_CONTROL)
	_site.owning_player = 0
	_site.state = SITE.SiteState.CAPTURED
	_site.victory_hold_time = 129.0
	var race := _text()
	_expect("bank" in race.to_lower() and "2:09" in race and "fighter" not in race, race)
	_site.clock_ticking = true
	_site.victory_timer = _site.victory_hold_time - 9.0
	var live := _text()
	_expect("bank" in live and "leave" in live and ":" not in live, live)
	_site.clock_ticking = false
	_site.state = SITE.SiteState.CONTESTED
	var contested := _text()
	_expect("pause" in contested and "drain" not in contested, contested)


func _text() -> String:
	var guidance := _coach._choose_lesson([], _site.get_status())
	_expect(guidance.lesson == "objective" and guidance.unit_type == -1 and guidance.building_type == -1 and guidance.focus == "", "Objective targets changed")
	return guidance.text


func _clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds / 60.0), ceili(seconds) % 60]


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("[FAIL] lesson_truth: " + message)
