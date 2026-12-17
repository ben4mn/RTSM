extends Node
## Replay Godot Web's pointermove + touchmove ordering. A ScreenDrag alone
## produces only the tagged mouse event and misses the browser's first event.

var _failures: Array[String] = []
var _placement: BuildingPlacement
var _mouse_switches: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().content_scale_factor = 1.0
	GameManager.selected_map_seed = 1610
	GameManager.selected_map_archetype = MapData.MapArchetype.OPEN_PLAINS
	GameManager.zoom_sensitivity_scale = 1.0
	var world: Node2D = load("res://scenes/map/game_map.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	world.set_process(false)
	var camera: Camera2D = world.get("camera")
	var fog: FogManager = world.get("fog_of_war")
	var home := Vector2i(15, 74)
	fog.register_vision_source(home, 14, false)
	fog.refresh_visibility_now()
	camera.position_smoothing_enabled = false
	camera.position = world.tile_to_world(home)
	camera.zoom = Vector2.ONE * 1.1
	camera.force_update_scroll()
	_placement = BuildingPlacement.new()
	world.add_child(_placement)
	_placement.start_placement(BuildingData.BuildingType.BARRACKS)
	_placement.find_visible_space(get_viewport().get_visible_rect(), [])
	_expect(_placement.is_valid_placement, "fixture needs a legal Barracks")
	var site := _placement.ghost_position
	camera.position = site - Vector2(150, 0)
	camera.force_update_scroll()
	_placement.input_mode_changed.connect(func(touch: bool) -> void:
		if not touch:
			_mouse_switches += 1
	)

	var left := Vector2(166, 181)
	var right := Vector2(520, 181)
	var near_left := Vector2(294, 185)
	var near_right := Vector2(371, 186)
	_touch(0, left, true)
	_touch(1, right, true)
	_web_drag(0, left, near_left)
	_web_drag(1, right, near_right)
	_expect(camera.zoom.x < 0.5, "pinch must still reach overview zoom")
	_expect(_placement.ghost_position == site, "pinch moved the preview")
	_touch(0, near_left, false)
	_web_drag(1, near_right, right)
	_touch(1, right, false)
	_expect(_placement.ghost_position == site, "remaining finger or release moved the preview")

	var before := camera.position
	_expect(not _placement.is_screen_point_on_ghost(left), "pan must start off the ghost")
	_touch(9, left, true)
	_web_drag(9, left, near_left)
	_touch(9, near_left, false)
	_expect(camera.position != before and _placement.ghost_position == site, "one-finger pan must move only the camera")
	camera.force_update_scroll()

	# A GUI press does not own world input, even if the control then disappears.
	var layer := CanvasLayer.new()
	add_child(layer)
	var guard := Control.new()
	layer.add_child(guard)
	guard.position = left - Vector2(20, 20)
	guard.size = Vector2(40, 40)
	before = camera.position
	_touch(42, left, true)
	guard.hide()
	_web_drag(42, left, near_left)
	_touch(42, near_left, false)
	_expect(camera.position == before and _placement.ghost_position == site, "GUI drag reached the world")
	layer.free()

	var center := _placement.get_ghost_footprint_screen_rect().get_center()
	var target := center - Vector2(60, 0)
	_touch(51, center, true)
	_web_drag(51, center, target)
	_touch(51, target, false)
	_expect(_placement.ghost_position != site and camera.position == before, "fresh ghost drag must move only the preview")
	_expect(_placement.active and _placement.uses_touch_input() and _mouse_switches == 0, "touch movement switched controls or confirmed")
	var dragged := _placement.ghost_position
	_mouse_move(left, Vector2.ONE, 0)
	_expect(_mouse_switches == 1 and not _placement.uses_touch_input() and _placement.ghost_position != dragged, "mouse must take control immediately after release")
	world.free()
	for failure: String in _failures:
		push_error("[FAIL] placement_web_pointer: " + failure)
	if _failures.is_empty():
		print("[PASS] placement_web_pointer: pinch, pan, HUD ownership, ghost drag and immediate mouse handoff")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _web_drag(index: int, from: Vector2, to: Vector2) -> void:
	_mouse_move(to, to - from, 0)
	_mouse_move(to, to - from, InputEvent.DEVICE_ID_EMULATION)
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = to
	event.relative = to - from
	get_viewport().push_input(event, true)


func _mouse_move(point: Vector2, delta: Vector2, device: int) -> void:
	var event := InputEventMouseMotion.new()
	event.device = device
	event.position = point
	event.global_position = point
	event.relative = delta
	get_viewport().push_input(event, true)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
