extends "res://tools/garrison_fixture.gd"
## A bell can stow a living target between release and impact. Resolve both
## types of committed hits before the next frame so timing is deterministic.

class ImpactLog extends Logger:
	var errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if function == "get_tree" or "data.tree" in code or "data.tree" in rationale:
			errors.append("%s at %s:%d %s %s" % [function, file, line, code, rationale])


var _losses: Array[float] = []


func _on_hit(_attacker: UnitBase, _defender: UnitBase, loss: float, _bonus: float) -> void:
	_losses.append(loss)


func run_cases() -> void:
	case_name = "bell_lifetime"
	await step(0.1)
	var worker := own_villagers()[0]
	var archer := spawn(UnitData.UnitType.ARCHER, 1, Vector2i(5, 1))
	var fighter := spawn(UnitData.UnitType.INFANTRY, 1, Vector2i(5, 2))
	archer.attack_landed.connect(_on_hit)
	fighter.attack_landed.connect(_on_hit)
	var hp := worker.hp

	Combat.launch_ranged_attack(archer, worker)
	var arrow := archer.get_parent().get_child(-1) as Combat.RangedProjectile
	Combat.queue_melee_attack(fighter, worker)
	var blow := fighter.get_parent().get_child(-1) as Combat.CommittedMeleeHit
	expect(arrow != null and blow != null, "arrow and melee hit committed")
	if arrow == null or blow == null:
		return
	arrow.advance_projectile(arrow.flight_seconds * 0.5)
	expect(Garrison.ring(tc) and worker._garrison_target == tc, "bell calls worker")
	# Complete the walk synchronously while the arrow is still in flight.
	expect(Garrison.enter(tc, worker) and not worker.is_inside_tree(), "worker enters shelter")
	var capture := ImpactLog.new()
	OS.add_logger(capture)
	arrow.advance_projectile(arrow.flight_seconds)
	blow.advance_committed_hit()
	OS.remove_logger(capture)
	expect(capture.errors.is_empty(), "no scene tree lookup on sheltered target: " + str(capture.errors))
	expect(worker.hp == hp and worker.current_state == UnitBase.State.GARRISONED, "shelter blocks both hits")
	expect(_losses == [0.0, 0.0], "committed hits still report zero damage")
	Garrison.release(tc)
	expect(worker.is_inside_tree(), "All Clear puts the same worker back on the field")
	Combat.deal_damage(fighter, worker)
	expect(worker.hp < hp and _losses.size() == 3 and _losses[2] > 0.0, "exposed worker takes damage again")
