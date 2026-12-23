extends Node
## Fixture Farms isolate an emptied field and Main's cleanup/loss ledger.
## Harvest is real; this does not simulate a paid match.

var _failures: Array[String] = []
var _match: Node


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 424242
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_size = Vector2i(844, 390)
	_match = load("res://scenes/main/main.tscn").instantiate()
	add_child(_match)
	for frame: int in range(900):
		if GameManager.current_state == GameManager.GameState.PLAYING and _match.get("_building_placement") != null: break
		await get_tree().process_frame
	_match.set_process(false)
	_match.get("ai_controller").get("_decision_timer").stop()
	var map: Node2D = _match.get("game_map") as Node2D
	var tile: Vector2i = map.map_generator.spawn_positions[0] + Vector2i(8, 0)
	var farm: BuildingBase = _match.call("_spawn_building", BuildingData.BuildingType.FARM, 0, tile) as BuildingBase
	farm.complete_instantly()
	var losses_before: int = (_match.get("_stats") as Array)[0]["buildings_lost"]
	var destroyed_signals: Array[int] = []
	farm.building_destroyed.connect(func(_building: BuildingBase) -> void: destroyed_signals.append(1))
	var taken: int = 0
	for _harvest: int in 1000:
		taken += farm.harvest(15)
	_expect(taken >= 200, "a Farm yields only %d food" % taken)
	_expect(farm.state == BuildingBase.State.ACTIVE, "an empty Farm still stands")
	_expect(int((_match.get("_stats") as Array)[0]["buildings_lost"]) == losses_before, "harvest does not claim a building loss")
	_expect(farm in (_match.get("_player_buildings") as Array)[0], "harvest preserves the ownership registry")
	_expect(farm in map.get("_additional_resource_nodes"), "harvest preserves its harvestable registry entry")
	_expect(destroyed_signals.is_empty(), "an empty Farm is not a destroyed one")
	var damaged_farm: BuildingBase = _match.call("_spawn_building", BuildingData.BuildingType.FARM, 0, tile) as BuildingBase
	damaged_farm.complete_instantly()
	damaged_farm.take_damage(damaged_farm.hp)
	_expect(damaged_farm.state == BuildingBase.State.DESTROYED, "combat destruction retains its true cause")
	_expect(int((_match.get("_stats") as Array)[0]["buildings_lost"]) == losses_before + 1, "combat destruction still counts exactly one building loss")
	var fronts: Array = _match.get("_battlefield_feedback").get("fronts")
	_expect(not fronts.is_empty() and int(fronts.back().get("losses", 0)) == 1 and str(fronts.back().get("last_loss", "")) == "Farm", "combat destruction remains in persistent loss warning")
	_finish()


func _expect(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _finish() -> void:
	if is_instance_valid(_match): _match.free()
	if _failures.is_empty():
		print("[PASS] farm_depletion_feedback: an emptied Farm stays, destruction and accurate loss ledger")
		get_tree().quit(0)
	else:
		for failure: String in _failures: push_error("[FAIL] farm_depletion_feedback: " + failure)
		get_tree().quit(1)
