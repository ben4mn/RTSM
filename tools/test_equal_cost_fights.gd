extends "res://tools/bench_fights.gd"
## The counter circle as it plays, on the bench's own field: at equal cost each
## soldier clearly beats the one it counters and Siege Engines beat nobody. The
## circle has three soldiers, so nobody can then beat two others.

## fight: the side that must win.
const WINNER: Dictionary = {"w_v_a": 1, "a_v_h": 1, "h_v_w": 1, "h_v_s": 0, "s_v_w": 1}
## Archers against Siege Engines may go either way, but not clearly to Siege.
const LEAD: float = 0.15
const SEEDS: int = 6


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.set_process(false)
	get_tree().current_scene = null
	UnitBase.presentation_enabled = false
	await _build_field()
	var failures: Array[String] = []
	for pair: Array in [[W, [H]], [A, [W]], [H, [A, S]]]:
		if (UnitData.COUNTER_BONUSES[pair[0]] as Dictionary).keys() != pair[1]:
			failures.append("%s has another counter than the fights below" % UnitData.UNITS[pair[0]].name)
	for fight: String in WINNER.keys() + ["a_v_s"]:
		var left: Array[float] = [0.0, 0.0]
		for seed_value: int in range(1, SEEDS + 1):
			var row: Dictionary = await _fight(fight, "walk", seed_value)
			for side: int in 2:
				left[side] += float(row.left[side]) / float(row.start[side]) / SEEDS
		var line: String = "%s: %d%% against %d%% left" % [fight, roundi(left[0] * 100.0), roundi(left[1] * 100.0)]
		print("[FIGHT] " + line)
		if fight == "a_v_s":
			if left[1] > left[0] + LEAD:
				failures.append("Siege beats a second unit, " + line)
		elif left[WINNER[fight]] < left[1 - WINNER[fight]] + LEAD:
			failures.append("the counter does not win clearly, " + line)
	for failure: String in failures:
		push_error("[FAIL] equal_cost_fights: " + failure)
	if failures.is_empty():
		print("[PASS] equal_cost_fights: Warriors beat Horsemen, Horsemen beat Archers, Archers beat Warriors, Siege beats none")
	get_tree().quit(0 if failures.is_empty() else 1)
