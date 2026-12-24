extends Node
## What a town shows of its age: it follows the age, reaches a finished
## building, a save and the memory of an enemy town, and is built only once.
const STATE := preload("res://scripts/main/solo_match_state.gd")
var failures: Array[String] = []
var checks: int = 0
var main: Node
var map: Node2D


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 424242
	GameManager.selected_map_archetype = 0
	GameManager.reduced_motion = true
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null: break
		await get_tree().process_frame
	main.process_mode = Node.PROCESS_MODE_DISABLED
	GameManager.set_process(false)
	map = main.game_map
	await _own_town()
	_enemy_town()
	_hidden_people()
	await _wave()
	main.queue_free()
	await get_tree().process_frame
	for failure: String in failures: push_error("[FAIL] age_dressing: " + failure)
	print("age_dressing: %d checks, %d failures" % [checks, failures.size()])
	get_tree().quit(0 if failures.is_empty() else 1)


func _own_town() -> void:
	var town: BuildingBase = main._player_town_center
	var site: BuildingBase = _place(BuildingData.BuildingType.HOUSE, 0, Vector2i(24, 60))
	site.start_construction()
	_expect(_look(town) == null, "Age I adds nothing")
	var size: Vector2i = town.footprint
	var bounds: Rect2 = town.get_visual_bounds()
	GameManager.advance_age(0)
	var pieces: int = _look(town).get_child_count()
	_expect(pieces > 1 and _look(town)._shown.back() == 2, "the Town Center shows Age II")
	_expect(_look(site) == null, "a building site shows nothing yet")
	site.add_build_progress(site.build_time)
	_expect(site.state == BuildingBase.State.ACTIVE and _look(site) != null and _look(site)._shown.back() == 2, "the finished House comes with its owner's age")
	var late: BuildingBase = _place(BuildingData.BuildingType.BARRACKS, 0, Vector2i(30, 60))
	late.complete_instantly()
	await get_tree().process_frame
	_expect(_look(late) != null and _look(late)._shown.back() == 2, "so does one placed after the age-up")
	GameManager.advance_age(0)
	_expect(_look(town)._shown.back() == 3 and _look(town).get_child_count() > pieces, "Age III adds to Age II")
	_expect(_glows() == 0 and _look(town).get_children().all(func(piece: Node2D) -> bool: return piece.scale.x > 0.0), "with reduced motion it is simply there")
	_expect(town.footprint == size and town.get_visual_bounds() == bounds, "footprint and touch bounds stay")
	var builds: int = _look(town).builds
	town.take_damage(5)
	ResearchEffects.refresh_presentation(main)
	town.select()
	town.deselect()
	_expect(_look(town).builds == builds, "hits, selection and refreshes build nothing again")


## Whoever stands behind a banner, a tree or a fire keeps his white outline.
func _hidden_people() -> void:
	var overlay: Node = map.get_node("UnitOcclusionOverlay")
	overlay.set("allow_headless_fixture", true)
	var town: BuildingBase = main._player_town_center
	var man: UnitBase = main._player_units[0][0]
	var home: Vector2 = man.position
	map.set("_user_zoom_override", true)
	map.camera.position = town.global_position
	map.camera.zoom = Vector2.ONE
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	var pieces: Array[Sprite2D] = AgeDressing.standing(town)
	_expect(pieces.size() == 4, "a Town Center in Age III has a banner, something by the side and two fires")
	for piece: Sprite2D in pieces:
		var alone: bool = true
		for behind: bool in [true, false]:
			man.global_position = piece.global_position + Vector2(0, -4 if behind else 4)
			overlay._begin_scan()
			# Only this piece, not the Town Center behind it.
			for cell: Vector2i in overlay._bins:
				overlay._bins[cell] = overlay._bins[cell].filter(func(item: Dictionary) -> bool: return item.sprite == piece)
			overlay._scan_units(overlay._pending.size())
			var entry: Dictionary = overlay._entries.get(man.get_instance_id(), {})
			alone = alone and bool(entry.get("occluded", false)) == behind
		_expect(alone, "%s: outlined behind it, not in front of it" % piece.name)
	man.position = home
	overlay._begin_scan()
	overlay.set("allow_headless_fixture", false)
	var stable: BuildingBase = _place(BuildingData.BuildingType.STABLE, 0, Vector2i(36, 60))
	stable.complete_instantly()
	stable.set_age_dressing(3)
	_expect(AgeDressing.standing(stable).size() == 2, "a Stable has a prop and a banner")
	stable._destroy()
	_expect(AgeDressing.standing(stable).all(func(piece: Sprite2D) -> bool: return not piece.visible) and (_look(stable).get_node("Ground") as Node2D).visible, "when it falls only the ground fades with it")


func _enemy_town() -> void:
	var tile := Vector2i(60, 30)
	var barracks: BuildingBase = _place(BuildingData.BuildingType.BARRACKS, 1, tile)
	barracks.complete_instantly()
	map.fog_of_war._init_fog_grid()
	_sight(tile, MapData.FogState.VISIBLE)
	_sight(tile, MapData.FogState.EXPLORED)
	var record: Dictionary = map.fog_memory.buildings[barracks.get_instance_id()]
	_expect(record.visual.visible and not barracks.visible and record.visual.get_node_or_null("AgeDressing") == null, "an enemy building seen in Age I is remembered so")
	GameManager.advance_age(1)
	main._update_fog_entity_visibility()
	_expect(int(record.age) == 1 and record.visual.get_node_or_null("AgeDressing") == null and not barracks.is_visible_in_tree(), "his age-up in the fog shows nothing")
	_sight(tile, MapData.FogState.VISIBLE)
	_expect(barracks.visible and _look(barracks)._shown.back() == 2, "seen again it shows his age")
	_expect(ResearchEffects._snapshot_for(0, main).get("enemy_age") == 2, "online any finished building in sight tells his age")
	barracks.state = BuildingBase.State.CONSTRUCTING
	_expect(not ResearchEffects._snapshot_for(0, main).has("enemy_age"), "a building site does not")
	barracks.state = BuildingBase.State.ACTIVE
	_sight(tile, MapData.FogState.EXPLORED)
	_expect(not ResearchEffects._snapshot_for(0, main).has("enemy_age"), "nor does one in the fog")
	GameManager.advance_age(1)
	main._update_fog_entity_visibility()
	_expect((record.visual.get_node("AgeDressing") as AgeDressing)._shown.back() == 2, "the memory keeps the look of the last sight")
	# The server's records say nothing about the age: what the client saw stays.
	var plain: Dictionary = {"id": record.id, "owner": 1, "type": record.type, "state": record.state, "progress": record.progress, "hp": 9, "x": record.x, "y": record.y}
	map.fog_memory.remember_building(plain)
	_expect(int(record.age) == 2, "a record without an age leaves it alone")
	# A save: ages, dressing and the memory come back.
	var state: RefCounted = STATE.new()
	var data: Dictionary = bytes_to_var(var_to_bytes(state.capture(main)))
	_expect(STATE.validate(data).is_empty(), "the capture is valid: " + STATE.validate(data))
	var remembered: Array = data.memories.buildings.filter(func(entry: Dictionary) -> bool: return int(entry.id) == int(record.id))
	_expect(remembered.size() == 1 and int(remembered[0].age) == 2, "the save keeps how he looked")
	map.fog_memory.forget_buildings([record.id])
	remembered[0].erase("age")
	map.fog_memory.remember_building(remembered[0])
	_expect(int(map.fog_memory.buildings[int(record.id)].age) == 1, "an old save without it still loads")
	main._player_town_center.set_age_dressing(1)
	_expect(_look(main._player_town_center).get_child_count() == 0, "Age I again takes everything off")
	ResearchEffects._finalize_restore({}, null, main)
	_expect(_look(main._player_town_center)._shown.back() == 3, "a restored match dresses the town for its age")


func _wave() -> void:
	GameManager.reduced_motion = false
	main.process_mode = Node.PROCESS_MODE_INHERIT
	get_tree().paused = false
	var town: BuildingBase = main._player_town_center
	for building: BuildingBase in main._player_buildings[0]: building.set_age_dressing(2)
	ResearchEffects.on_age_advanced(main, 0, 3)
	ResearchEffects.refresh_presentation(main) # As an online client does right after.
	var far: BuildingBase = town
	for building: BuildingBase in main._player_buildings[0]:
		if building.global_position.distance_to(town.global_position) > far.global_position.distance_to(town.global_position): far = building
	var near_first: bool = false
	var glowed: bool = false
	var kept: bool = true
	for frame: int in 600:
		await get_tree().process_frame
		glowed = glowed or _glows() > 0
		if _look(town)._shown.back() == 3 and _look(far)._shown.back() == 2: near_first = true
		if _look(town)._shown.back() == 3:
			var prop: Node2D = _look(town).get_node("Prop")
			kept = kept and is_equal_approx(prop.scale.x, AgeDressing.PROP_SCALE / AgeDressing.ATLAS_SCALE) and (_look(town).get_node("Ground") as Node2D).scale == Vector2.ONE
		if _look(far)._shown.back() == 3: break
	_expect(glowed and AgeDressing.WAVE_SECONDS + AgeDressing.POP_SECONDS <= 1.5, "it glows, and is over within a second and a half")
	_expect(kept, "what stood there in Age II does not shrink again")
	_expect(near_first and _look(far)._shown.back() == 3, "the new age runs outward from the Town Center")
	await get_tree().create_timer(0.7).timeout
	_expect(_look(far).get_children().all(func(piece: Node2D) -> bool: return piece.scale.x > 0.0 and piece.scale.x == piece.scale.y), "and every piece ends at its size")
	GameManager.reduced_flashes = true
	town.set_age_dressing(2)
	town.set_age_dressing(3, true)
	glowed = false
	for frame: int in 20:
		await get_tree().process_frame
		glowed = glowed or _glows() > 0
	_expect(not glowed and _look(town)._shown.back() == 3, "with reduced flashes nothing lights up")
	GameManager.reduced_flashes = false


func _glows() -> int:
	return main.find_children("AgeGlow*", "Sprite2D", true, false).size()


func _look(building: BuildingBase) -> AgeDressing:
	return building.get_node_or_null("AgeDressing") as AgeDressing


func _place(type: int, owner: int, tile: Vector2i) -> BuildingBase:
	return main._spawn_building(type, owner, tile)


func _sight(center: Vector2i, state: int) -> void:
	for y: int in range(center.y - 8, center.y + 9):
		for x: int in range(center.x - 8, center.x + 9): map.fog_of_war.set_debug_tile_state(Vector2i(x, y), state)
	map.fog_of_war._apply_fog_delta()
	main._update_fog_entity_visibility()


func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition: failures.append(message)
