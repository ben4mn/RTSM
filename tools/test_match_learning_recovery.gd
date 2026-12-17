extends Node
## Replay a costly retreat with synthetic queues and birth/loss receipts.
## test_match_learning covers real production and payment in the main scene.

const LESSONS := preload("res://scripts/main/match_learning.gd")
const DRAINING := {"phase": "contested", "owner": 0, "draining": true}
var _coach := LESSONS.new()
var _failed := false


func _ready() -> void:
	var town := _producer(BuildingData.BuildingType.TOWN_CENTER)
	var barracks := _producer(BuildingData.BuildingType.BARRACKS)
	var buildings := [town, barracks]
	var recruits := barracks.get_production_queue() as ProductionQueue
	var workers := town.get_production_queue() as ProductionQueue
	var archer := _unit(UnitData.UnitType.ARCHER)
	var warrior := _unit(UnitData.UnitType.INFANTRY)
	var enemy := _unit(UnitData.UnitType.CAVALRY)
	enemy.player_owner = 1
	enemy.position = Vector2(50, 0)
	_coach.start()
	_coach.observe_training(archer, 90.0)
	_coach.observe_training(warrior, 100.0)
	archer.hp = archer.max_hp * 0.5
	_coach.observe_damage(archer, 500.0)
	var retreat := _coach.observe_state([archer, warrior], [enemy], buildings, null, 501.0)
	_expect(retreat.lesson == "retreat" and "More" in retreat.text and "Fall back to town" in retreat.text, retreat.text)
	town.state = BuildingBase.State.DESTROYED
	var alternate := _coach._choose_lesson(buildings, {})
	_expect("Fall back to town" not in alternate.text and "double-tap" in alternate.text.to_lower(), alternate.text)
	town.state = BuildingBase.State.ACTIVE
	_coach.observe_retreat_order(archer, Vector2(-100, 0), 502.0, [enemy])
	archer.position = Vector2(-100, 0)
	_coach.observe_state([archer, warrior], [enemy], buildings, null, 507.0)
	_expect(_coach.retreats_completed == 1 and _coach.lesson == "objective", "Survivor completes retreat")

	_coach.observe_loss(warrior)
	_lose(UnitData.UnitType.CAVALRY)
	workers.queue.append(UnitData.UnitType.SCOUT)
	var prompt := _coach._choose_lesson(buildings, DRAINING)
	_expect(prompt.lesson == "recovery" and "one fighter" in prompt.text, prompt.text)
	recruits.queue.append(UnitData.UnitType.INFANTRY)
	var pending := _coach._choose_lesson(buildings, DRAINING)
	_expect("queued" in pending.text and "Recruit" not in pending.text and _coach.army_replacements == 0, pending.text)
	recruits.queue.clear()
	_expect(_coach._choose_lesson(buildings, DRAINING) == prompt, "Cancel restores the first prompt")
	_train(UnitData.UnitType.INFANTRY, 530.0)
	_expect_objective(buildings)
	_lose(UnitData.UnitType.ARCHER)
	_coach.stop()
	_coach.start()
	_expect_objective(buildings)

	_lose(UnitData.UnitType.VILLAGER)
	_lose(UnitData.UnitType.VILLAGER)
	var economy := _coach._choose_lesson(buildings, DRAINING)
	_expect(economy.unit_type == UnitData.UnitType.VILLAGER and "Home" in economy.text, economy.text)
	workers.queue.append(UnitData.UnitType.VILLAGER)
	var queued := _coach._choose_lesson(buildings, DRAINING)
	_expect("queued" in queued.text and queued.unit_type == -1 and _coach.worker_replacements == 0, queued.text)
	workers.queue.clear()
	_train(UnitData.UnitType.VILLAGER, 560.0)
	_expect_objective(buildings)
	_lose(UnitData.UnitType.VILLAGER)
	_train(UnitData.UnitType.VILLAGER, 580.0)
	_train(UnitData.UnitType.ARCHER, 590.0)
	_expect_objective(buildings)
	var summary := _coach.get_summary()
	_expect(summary.army_losses == 3 and summary.army_replacements == 2, "Full army totals survive lesson completion")
	_expect(summary.worker_losses == 3 and summary.worker_replacements == 2, "Full worker totals survive lesson completion")
	for node in [archer, warrior, enemy, town, barracks]:
		node.free()
	if not _failed:
		print("[PASS] match_learning_recovery: retreat, queue feedback, one recovery per role and live Sacred guidance")
	get_tree().quit(1 if _failed else 0)


func _producer(type: int) -> BuildingBase:
	var building := BuildingBase.new()
	building.building_type = type
	building.state = BuildingBase.State.ACTIVE
	building.hp = building.max_hp
	var production := ProductionQueue.new()
	building.add_child(production)
	building.set_production_queue(production)
	return building


func _unit(role: int) -> UnitBase:
	var unit := UnitBase.new()
	unit.unit_type = role
	return unit


func _lose(role: int) -> void:
	var unit := _unit(role)
	_coach.observe_loss(unit)
	unit.free()


func _train(role: int, elapsed: float) -> void:
	var unit := _unit(role)
	_coach.observe_training(unit, elapsed)
	unit.free()


func _expect_objective(buildings: Array) -> void:
	var tip := _coach._choose_lesson(buildings, DRAINING)
	_expect(tip.lesson == "objective" and "draining" in tip.text, tip.text)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error("[FAIL] match_learning_recovery: " + message)
