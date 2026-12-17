extends "res://tools/test_worker_raid_recovery.gd"
## Compare the original comparison-time scoring with production route attempts.
## Count work directly so the assertion is independent of CPU speed and load.

class CountingWorker extends Villager:
	var radius_reads: int = 0
	var visibility_scans: int = 0
	var reject_first: int = 0
	var attempts: Array[Vector2] = []

	func _recovery_threat_distance(threat: Node2D) -> float:
		radius_reads += 1
		return super._recovery_threat_distance(threat)

	func _get_visible_recovery_threats() -> Array[Node2D]:
		visibility_scans += 1
		return super._get_visible_recovery_threats()

	func _get_navigation_route(target_position: Vector2, arrival_radius: float) -> PackedVector2Array:
		attempts.append(target_position)
		if attempts.size() <= reject_first:
			return PackedVector2Array()
		return super._get_navigation_route(target_position, arrival_radius)


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_tree().current_scene = null
	await _fixture()
	_worker.free()
	var worker := CountingWorker.new()
	var shape := CollisionShape2D.new()
	shape.name = "CollisionShape2D"
	worker.add_child(shape)
	worker.global_position = _map.tile_to_world(Vector2i(18, 18))
	_map.get_node("UnitsContainer").add_child(worker)
	worker.set_process(false)
	_worker = worker
	var threats: Array[Node2D] = []
	_check_route("symmetric ties", worker, threats, 8)
	for i: int in 49:
		var enemy := _enemy(Vector2i(14 + i % 7, 14 + floori(i / 7.0)))
		enemy.attack_range = 112.0000001 if i % 2 == 0 else 10.0
		threats.append(enemy)
	_check_route("siege", worker, threats, 0)
	_check_route("two blocked goals", worker, threats, 2)
	_check_route("no reachable goal", worker, threats, 8)
	# Move and upgrade the same nodes without advancing the frame.
	for threat: Node2D in threats:
		threat.global_position = _map.tile_to_world(Vector2i(8, 10))
		(threat as UnitBase).attack_range = 180.0
	threats.append(_tc)
	_check_route("fresh positions, ranges and a building", worker, threats, 1)
	_case_name = "waiting in danger"
	threats[0].global_position = worker.global_position
	worker.attempts.clear()
	worker.reject_first = 0
	worker._begin_recovery()
	worker._recovery_waiting = true
	worker._process_recovery(0.05)
	_expect(worker.visibility_scans == 1, "rescanned visibility before fleeing")
	_expect(worker._recovery_refuge == _tc and not worker._recovery_waiting, "failed to seek shelter")
	_map.free()
	for failure: String in _failures:
		push_error("[FAIL] refuge_cost: " + failure)
	if _failures.is_empty():
		print("[PASS] refuge_cost: exact route order, one radius read per threat per sort, one immediate danger scan")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_route(label: String, worker: CountingWorker, threats: Array[Node2D], blocked: int) -> void:
	_case_name = label
	var goals: Array[Vector2] = []
	var origin: Vector2i = _map.world_to_tile(_tc.global_position)
	for dy: int in range(-1, _tc.footprint.y + 1):
		for dx: int in range(-1, _tc.footprint.x + 1):
			var tile := origin + Vector2i(dx, dy)
			if not _map.is_tile_walkable(tile):
				continue
			var point: Vector2 = _map.tile_to_world(tile)
			if _map.get_building_work_distance(point, _tc.global_position, _tc.footprint) <= Villager.BUILD_APPROACH_DISTANCE \
					and point.distance_to(_tc.global_position) <= _tc.tower_attack_range:
				goals.append(point)
	_expect(goals.size() > Villager.MAX_RECOVERY_PATH_CHECKS, "fixture lacks competing goals")
	goals.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return _original_score(a, threats) < _original_score(b, threats)
	)
	worker.attempts.clear()
	worker.radius_reads = 0
	worker.reject_first = blocked
	var route := worker._get_refuge_world_path(_tc, threats)
	var expected_attempts := mini(blocked + 1, Villager.MAX_RECOVERY_PATH_CHECKS)
	_expect(worker.attempts == goals.slice(0, expected_attempts), "goal order or attempt limit changed")
	_expect(worker.radius_reads <= threats.size(), "read %d radii for %d threats" % [worker.radius_reads, threats.size()])
	if blocked >= Villager.MAX_RECOVERY_PATH_CHECKS:
		_expect(route.is_empty(), "used a rejected route")
	else:
		var expected: PackedVector2Array = _map.get_navigation_world_path(worker.global_position, goals[blocked], UnitBase.NAVIGATION_POINT_TOLERANCE)
		_expect(not expected.is_empty() and route == expected, "accepted path differs from original choice")


func _original_score(point: Vector2, threats: Array[Node2D]) -> float:
	var score: float = _worker.global_position.distance_to(point)
	for threat: Node2D in threats:
		score += maxf(0.0, _worker._recovery_threat_distance(threat) - point.distance_to(threat.global_position)) * 4.0
	return score
