extends "res://tools/test_building_facade_selection.gd"
## Reproduce a Villager crossing the English Town Center as the player taps
## its entrance. Use real viewport touch press/release with staged motion.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.selected_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	var world := FakeGameMap.new()
	add_child(world)
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	world.add_child(camera)
	var selection := SelectionManager.new()
	selection.touch_context_enabled = false
	selection.game_map = world
	world.add_child(selection)
	var town := preload("res://scenes/buildings/town_center.tscn").instantiate() as BuildingBase
	town.player_owner = 0
	world.add_child(town)
	town.complete_instantly()
	town.set_process(false)
	var worker := _spawn_unit(world, "villager", 0) as Villager
	await get_tree().process_frame

	var door := town.global_position + Vector2(0, -10)
	var sprite := worker.get_node("UnitSprite") as Sprite2D
	_expect(selection._is_touch_on_building_facade(town, door), "fixture missed opaque entry")
	for zoom: float in [0.62, 1.19, 2.2]:
		camera.zoom = Vector2.ONE * zoom
		camera.force_update_scroll()
		# A recent step at 60 world pixels/s puts the door on the worker's
		# 250 ms trail, first at the feet, then the torso and just below.
		for offset: Vector2 in [Vector2(-15, 0), Vector2(-15, 20), Vector2(-15, -8)]:
			_walk_left(worker, door + offset)
			_expect(not sprite.is_pixel_opaque(sprite.to_local(door)), "fixture tapped worker ink")
			selection.deselect_all()
			_push_tap(selection, selection._world_to_screen(door), true)
			_expect(selection.selected == [town], "worker trail stole entrance at zoom %s, offset %s" % [zoom, offset])
		# The same motion should still be forgiving on open terrain.
		var ground := door + Vector2(150, 0)
		_walk_left(worker, ground + Vector2(-15, 0))
		selection.deselect_all()
		_push_tap(selection, selection._world_to_screen(ground), true)
		_expect(selection.selected == [worker], "lost walker trail on open ground")
		# A thumb actually on the person should still select that person.
		_walk_left(worker, door + Vector2(0, 20))
		_expect(sprite.is_pixel_opaque(sprite.to_local(door)), "fixture missed worker ink")
		selection.deselect_all()
		_push_tap(selection, selection._world_to_screen(door), true)
		_expect(selection.selected == [worker], "door stole direct worker tap")
		worker.global_position = door
		worker._trail_p1 = worker._trail_p2
		selection.deselect_all()
		_push_tap(selection, selection._world_to_screen(door), true)
		_expect(selection.selected == [worker], "door stole standing worker's foot marker")
	world.free()
	for failure: String in _failures:
		push_error("[FAIL] doorway_touch: " + failure)
	if _failures.is_empty():
		print("[PASS] doorway_touch: facade, moving worker and ground trail at three zooms")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _walk_left(worker: Villager, pos: Vector2) -> void:
	worker.global_position = pos
	worker._trail_p1 = pos + Vector2(3, 0)
	worker._trail_p2 = pos
	worker._trail_t1 = 1.0
	worker._trail_t2 = 1.05
