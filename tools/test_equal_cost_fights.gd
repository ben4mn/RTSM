extends "res://tools/bench_fights.gd"
## The counter circle as it plays, on the bench's own field: at equal cost each
## soldier clearly beats the one it counters, without wiping it out for free,
## and Siege Engines beat nobody. The circle has three soldiers, so nobody can
## then beat two others.

## fight: [the side that must win, the most it may keep of its value]. Warriors
## have a third tier late, and Siege Engines have none at all.
const WINNER: Dictionary = {
	"w_v_a": [1, 0.55], "w_v_a_big": [1, 0.6], "w_v_a_mid": [1, 0.55], "w_v_a_late": [1, 0.55],
	"a_v_h": [1, 0.55], "a_v_h_big": [1, 0.55], "a_v_h_mid": [1, 0.55], "a_v_h_late": [1, 0.55],
	"h_v_w": [1, 0.6], "h_v_w_big": [1, 0.55], "h_v_w_mid": [1, 0.6], "h_v_w_late": [1, 0.8],
	# An upgrade is a choice: its price in plain soldiers wins with the counter.
	"maa_v_a": [1, 0.55], "maa_v_w": [0, 0.85], "maa_v_h": [0, 0.9], "x_v_h": [1, 0.7], "x_v_maa_big": [0, 0.8],
	"h_v_s": [0, 0.55], "h_v_s_late": [0, 0.92], "s_v_w": [1, 0.55],
}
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
			continue
		var winner: int = WINNER[fight][0]
		if left[winner] < left[1 - winner] + LEAD:
			failures.append("the counter does not win clearly, " + line)
		elif left[winner] > float(WINNER[fight][1]):
			failures.append("the counter wins too cheaply, " + line)
	for failure: String in failures:
		push_error("[FAIL] equal_cost_fights: " + failure)
	if failures.is_empty():
		print("[PASS] equal_cost_fights: Warriors beat Horsemen, Horsemen beat Archers, Archers beat Warriors, Siege beats none, and a better line does not beat its counter")
	get_tree().quit(0 if failures.is_empty() else 1)
