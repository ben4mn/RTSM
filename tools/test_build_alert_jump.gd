extends Node
## Real touch dispatch through the Build shield, attack cards and camera.

const BATTLE := Vector2i(75, 13)
const HOME := Vector2i(15, 72)
const TAP := Vector2(101, 83)
const OUTSIDE := Vector2(405, 111)
const SHIELD := preload("res://scripts/ui/modal_dismiss_shield.gd")

class WorldProbe extends Node:
	var events := 0

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton:
			events += 1


var _probe := WorldProbe.new()
var _main: Node
var _hud: CanvasLayer
var _map: Node2D
var _menu: Control
var _feedback: Control
var _visits: Array[Vector2] = []
var _failures: Array[String] = []
var _checks := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	add_child(_probe)
	_main.get_node("AIController").process_mode = Node.PROCESS_MODE_DISABLED
	_hud = _main.get_node("HUD")
	_map = _main.get_node("GameMap")
	_menu = _main.get("_build_menu")
	_feedback = _main.get("_battlefield_feedback")
	var focus: Callable = _feedback._focus
	_feedback._focus = func(point: Vector2) -> void:
		_visits.append(point)
		focus.call(point)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		get_window().size = phone
		get_window().content_scale_size = phone
		await _frames()
		await _check_visit_and_expiry()
		await _check_multitouch()
		await _check_replaced_surface()
		await _check_drag_and_reorder()
		await _check_emulation()
		await _check_menu_priority()
		await _check_standalone_response()
		await _check_response_expiry()
		_expect(_probe.events == 0, "no press, drag or release passed through to world input: %d" % _probe.events)
	_main.free()
	for failure: String in _failures:
		push_error("[FAIL] build_alert_jump " + failure)
	if _failures.is_empty():
		print("[PASS] build_alert_jump: %d checks through Build at 667x375 and 844x390" % _checks)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _open() -> void:
	_hud.close_build_menu()
	_feedback.fronts.clear()
	_feedback._refresh()
	_visits.clear()
	_main._on_minimap_clicked(_map.tile_to_world(HOME))
	_hud.open_build_menu()
	await _frames()
	_feedback.report_attack("Man-at-Arms", _map.tile_to_world(BATTLE))
	await _frames()
	_expect(_menu.visible and _feedback._buttons[0].get_global_rect().has_point(TAP) and not _menu.get_global_rect().has_point(TAP), "fixture exposes the fight above Build")


func _check_visit_and_expiry() -> void:
	await _open()
	await _touch(TAP, true)
	_expect(_menu.visible and _visits.is_empty() and _camera_tile() == HOME, "waits for release")
	_feedback.report_attack("Man-at-Arms", _map.tile_to_world(BATTLE + Vector2i(2, 0)))
	await _touch(TAP, false)
	_expect(not _hud.is_build_menu_open() and not _menu.visible, "one tap closes Build")
	_expect(_visits == [_map.tile_to_world(BATTLE)] and _camera_tile() == BATTLE, "first tap visits original fight once, got %s" % _camera_tile())

	await _open()
	await _touch(TAP, true)
	await _touch(TAP, false, 7, true)
	_expect(_visits.is_empty() and _menu.visible, "canceled card contact has no action")
	await _touch(TAP, true)
	_feedback.fronts[0].last_hit -= 21.0
	await _frames()
	await _touch(TAP, false)
	_expect(_visits.is_empty() and _menu.visible, "expired card never jumps or dismisses")
	await _touch(TAP, true)
	_expect(not _menu.visible and SHIELD.has_owned_contact(), "old card area is an ordinary outside dismissal")
	await _touch(OUTSIDE, true, 11)
	await _touch(TAP, false)
	await _touch(OUTSIDE, false, 11)
	_expect(_visits.is_empty() and not SHIELD.has_owned_contact(), "outside dismissal retires both fingers")


func _check_multitouch() -> void:
	await _open()
	await _touch(OUTSIDE, true)
	await _touch(TAP, true, 11)
	await _touch(OUTSIDE, false)
	await _touch(TAP, false, 11)
	_expect(not _menu.visible and _visits.is_empty() and not SHIELD.has_owned_contact(), "a second finger cannot jump during dismissal")
	await _open()
	await _touch(TAP, true)
	await _touch(OUTSIDE, true, 11)
	await _touch(TAP, false)
	await _touch(OUTSIDE, false, 11)
	_expect(_visits.is_empty() and _menu.visible and _feedback._held_fronts.is_empty() and not SHIELD.has_owned_contact(), "no stuck or duplicate actions after two fingers")
	await _open()
	await _touch(TAP, true)
	var card: Button = _menu._button_map[BuildingData.BuildingType.HOUSE]
	var house := card.get_global_rect().get_center()
	await _touch(house, true, 11)
	await _touch(house, false, 11)
	await _touch(TAP, false)
	_expect(_visits.is_empty() and _menu.visible and not _main.get("_placement_active") and not SHIELD.has_owned_contact(), "second finger cannot select a building")


func _check_replaced_surface() -> void:
	await _open()
	await _touch(TAP, true)
	_hud.show_card_information({"title": "House", "body": "Build"})
	await _frames()
	await _touch(TAP, false)
	_expect(_visits.is_empty() and _menu.visible and _hud.get_secondary_surface_name() == "info", "held alert cannot close new Info")
	_hud.close_secondary_surface()
	await _open()
	_hud.show_card_information({"title": "House", "body": "Build"})
	await _frames()
	await _touch(TAP, true)
	await _touch(TAP, false)
	_expect(_visits.is_empty() and _menu.visible and _hud.get_secondary_surface_name() == "info", "alert under Info cannot dismiss both sheets")
	_hud.close_secondary_surface()
	await _open()
	await _touch(TAP, true)
	_hud.close_build_menu()
	_hud.open_build_menu()
	await _frames()
	await _touch(TAP, false)
	_expect(_menu.visible and _visits.is_empty() and not SHIELD.has_owned_contact(), "old contact cannot close a reopened Build")


func _check_drag_and_reorder() -> void:
	await _open()
	await _touch(TAP, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 7
	drag.position = get_viewport().get_final_transform() * OUTSIDE
	drag.relative = OUTSIDE - TAP
	Input.parse_input_event(drag)
	await _frames()
	await _touch(OUTSIDE, false)
	_expect(_menu.visible and _visits.is_empty() and not SHIELD.has_owned_contact(), "drag-off does not jump")
	_feedback.fronts[0].last_hit -= 4.0
	var east: Vector2 = _map.tile_to_world(Vector2i(53, 61))
	_feedback.report_attack("Villager", east)
	await _frames()
	var second: Vector2 = _feedback._buttons[1].get_global_rect().get_center()
	await _touch(second, true)
	_feedback.report_attack("House", _map.tile_to_world(Vector2i(21, 20)))
	await _touch(second, false)
	_expect(_visits == [east] and not _menu.visible, "third hit cannot redirect a held second card")


func _check_emulation() -> void:
	for emulate: bool in [true, false]:
		await _open()
		Input.emulate_touch_from_mouse = emulate
		await _mouse(true)
		_expect(_menu.visible and _visits.is_empty(), "mouse waits for release")
		await _mouse(false)
		_expect(not _menu.visible and _visits == [_map.tile_to_world(BATTLE)] and not SHIELD.has_owned_contact(), "one mouse visit with touch emulation %s" % emulate)
	Input.emulate_touch_from_mouse = true
	Input.emulate_mouse_from_touch = false
	await _open()
	await _touch(TAP, true)
	await _touch(TAP, false)
	_expect(not _menu.visible and _visits == [_map.tile_to_world(BATTLE)], "native touch without mouse emulation visits the fight")
	Input.emulate_mouse_from_touch = true


func _check_menu_priority() -> void:
	await _open()
	# Force a visible alert below a sheet control. The real topmost control wins.
	var info: Vector2 = _menu._info_button.get_global_rect().get_center()
	_feedback.position = info - TAP
	await _frames()
	_expect(_feedback._buttons[0].get_global_rect().has_point(info), "overlap fixture")
	await _touch(info, true)
	await _touch(info, false)
	_expect(_menu.visible and _menu._info_mode and _visits.is_empty(), "Build control covers the alert")
	_feedback.position = Vector2.ZERO
	_hud.close_build_menu()
	_expect(not _main.get("_placement_active") and _map._touch_points.is_empty() and _map.selection_mgr._active_touch_indices.is_empty(), "no world or placement contacts")


func _check_standalone_response() -> void:
	var calls: Array[String] = []
	var recall := func() -> void: calls.append("recall")
	var ring := func() -> void: calls.append("ring")
	var label := "All clear\n12 inside"
	_feedback.offer_response("test", label, null, recall, "Recall workers", true)
	_hud.show_action_undo("Build", 30.0, func() -> void: pass)
	await _frames()
	var plate: Button = _feedback.get_node("Response_test")
	var bounds := plate.get_global_rect()
	_expect(plate.is_visible_in_tree() and bounds.size == Vector2(58, 48), "two-line response fits beside a live card: %s" % bounds)
	_feedback.fronts[0].last_hit -= 21.0
	await _frames()
	_expect(_feedback.fronts.is_empty() and _feedback.get_visible_bounds() == [bounds], "standalone plate keeps its slot after expiry")
	_expect(_hud._worker_undo_button.visible and not bounds.intersects(_hud._worker_undo_button.get_global_rect()), "standalone plate clear of Undo")
	for obstacle: Rect2 in _hud.get_world_occlusion_rects():
		_expect(obstacle == bounds or not bounds.intersects(obstacle), "standalone action clear of %s" % obstacle)
	_hud.clear_action_undo()
	_feedback.offer_response("test", "Bell", null, ring)
	_expect(not plate.visible, "ordinary response disappears without a card")
	_feedback.offer_response("test", label, null, recall, "", true)
	await _frames()
	var target := bounds.get_center()
	await _touch(target, true)
	await _touch(target, false, 7, true)
	_expect(calls.is_empty() and plate.visible, "cancel keeps the response available")
	await _touch(target, true)
	_feedback.offer_response("test", "Changed", null, ring, "", true)
	await _touch(target, false)
	_expect(calls == ["recall"] and not plate.visible, "one tap uses the original action and dismisses the plate")
	_feedback.offer_response("test", label, null, recall, "", true)
	await _touch(target, true)
	_feedback.withdraw_response("test")
	await _touch(target, false)
	_expect(calls == ["recall"] and _feedback.get_visible_bounds().is_empty(), "withdrawal prevents a stale release")


func _check_response_expiry() -> void:
	var speed := Engine.time_scale
	Engine.time_scale = 0.0
	var tc: Node2D = _main.get("_player_town_center")
	_feedback.report_attack("House", tc.global_position)
	_feedback.offer_response("bell", "Ring bell", null, func() -> void: pass)
	_expect(_feedback.has_response("bell"), "ordinary response available for the original raid")
	_feedback.fronts[0].last_hit = GameManager.game_time - _feedback.FRONT_LIFETIME - 1.0
	await _frames()
	_expect(_feedback.fronts.is_empty() and not _feedback.has_response("bell"), "raid expiry removes the response")
	_feedback.report_attack("Warrior", _map.tile_to_world(BATTLE))
	_expect(not _feedback.has_response("bell"), "an unrelated battle cannot revive the old raid response")
	_feedback.withdraw_response("bell")
	Engine.time_scale = speed


func _touch(point: Vector2, down: bool, index: int = 7, canceled: bool = false) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = get_viewport().get_final_transform() * point
	touch.index = index
	touch.pressed = down
	touch.canceled = canceled
	Input.parse_input_event(touch)
	await _frames()
	_expect(_map._touch_points.is_empty() and _map.selection_mgr._active_touch_indices.is_empty(), "no contact reaches the world")


func _mouse(down: bool) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	mouse.position = get_viewport().get_final_transform() * TAP
	mouse.global_position = mouse.position
	mouse.pressed = down
	Input.parse_input_event(mouse)
	await _frames()


func _camera_tile() -> Vector2i:
	return _map.world_to_tile(_map.camera.position)


func _frames() -> void:
	for frame: int in 3:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures.append("%s %s" % [get_window().size, message])
