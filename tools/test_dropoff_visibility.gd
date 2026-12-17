extends "res://tools/test_worker_raid_recovery.gd"
## Use actual deposits and the labels attached to this scene, including when
## rendering is headless. Keep the Town Center visible across the fog edge.

const WORKER_TILE := Vector2i(10, 9)


func _run() -> void:
	AudioManager.set_all_enabled(false)
	await _fixture()
	ResourceManager.initialize_player(1, {"wood": 0})
	_worker.global_position = _map.tile_to_world(WORKER_TILE)
	_check_deposit("unscouted rival", 1, MapData.FogState.UNEXPLORED, false)
	_check_deposit("scouted rival", 1, MapData.FogState.VISIBLE, true)
	_check_deposit("rival after scout leaves", 1, MapData.FogState.EXPLORED, false)
	_check_deposit("own worker", 0, MapData.FogState.UNEXPLORED, true)
	_map.free()
	for failure: String in _failures:
		push_error("[FAIL] dropoff_visibility: " + failure)
	if _failures.is_empty():
		print("[PASS] dropoff_visibility: floating income follows local sight, all four deliveries paid")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_deposit(label: String, owner: int, fog: MapData.FogState, show_label: bool) -> void:
	_case_name = label
	_worker.player_owner = owner
	_tc.player_owner = owner
	_map.fog_of_war.set_debug_tile_state(WORKER_TILE, fog)
	_worker.carried_resource_type = "wood"
	_worker.carried_amount = 20
	_worker.dropoff_target = _tc
	var bank: int = ResourceManager.get_resource(owner, "wood")
	var delivered: int = _deposits["wood"]
	var labels: int = _income_labels()
	_expect(_worker._deposit_resources(), "delivery rejected")
	_expect(ResourceManager.get_resource(owner, "wood") == bank + 20, "wrong amount banked")
	_expect(_deposits["wood"] == delivered + 20 and _worker.carried_amount == 0, "cargo or signal mismatch")
	_expect(_income_labels() == labels + int(show_label), "incorrect floating income visibility")


func _income_labels() -> int:
	var count: int = 0
	for child: Node in get_children():
		if child is Label and child.text == "+20":
			count += 1
	return count
