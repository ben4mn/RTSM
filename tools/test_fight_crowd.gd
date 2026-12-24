extends "res://tools/bench_fights.gd"
## In a crowd everybody can be seen: men step to places of their own round the
## man they strike, and stay within reach of him.

## fight: the most of its men, over the whole fight, who may be [hidden by more
## than half, sharing a friend's place].
const CROWDS: Dictionary = {
	"crowd14": [0.07, 0.07], "riders": [0.07, 0.07], "a_v_h": [0.14, 0.10], "yard14": [0.15, 0.17],
}
const SEEDS: int = 6


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.set_process(false)
	get_tree().current_scene = null
	UnitBase.presentation_enabled = false
	await _build_field()
	var failures: Array[String] = []
	for fight: String in CROWDS:
		var hidden: float = 0.0
		var stacked: float = 0.0
		for seed_value: int in range(1, SEEDS + 1):
			var row: Dictionary = await _fight(fight, "walk", seed_value)
			hidden += float(row.hidden) / SEEDS
			stacked += float(row.stacked) / SEEDS
		var line: String = "%s: %.0f%% hidden, %.0f%% share a place" % [fight, hidden * 100.0, stacked * 100.0]
		print("[CROWD] " + line)
		if hidden > CROWDS[fight][0] or stacked > CROWDS[fight][1]:
			failures.append(line)
	failures.append_array(_ring())
	for failure: String in failures:
		push_error("[FAIL] fight_crowd: " + failure)
	if failures.is_empty():
		print("[PASS] fight_crowd: men stand beside each other in a fight, in reach of whom they strike")
	get_tree().quit(0 if failures.is_empty() else 1)


## Five Horsemen come up to one Archer from the same side.
func _ring() -> Array[String]:
	var failures: Array[String] = []
	_fight_name = "riders"
	_units.clear()
	_spawn_army(0, [0, 0, 5, 0], -1.0)
	_spawn_army(1, [0, 1, 0, 0], 1.0)
	var bow: UnitBase = _alive(1)[0]
	bow.position = _center
	bow.max_hp = 100000.0
	bow.hp = bow.max_hp
	bow.damage = 0.0
	var riders: Array[UnitBase] = _alive(0)
	for index: int in riders.size():
		riders[index].position = _center + Vector2(-60.0 - 3.0 * index, 0.0)
		riders[index].command_attack(bow)
	for tick: int in 100:
		for rider: UnitBase in riders:
			rider._process(TICK * THINK_TICKS)
	for rider: UnitBase in riders:
		if rider.global_position.distance_to(bow.global_position) > rider.strike_reach(bow) + 0.01:
			failures.append("a rider made room out of reach")
		if rider.global_position.distance_to(_nearest(rider.global_position, riders.filter(func(other: UnitBase) -> bool: return other != rider), INF).global_position) < 24.0:
			failures.append("two riders at one archer share a place")
	return failures
