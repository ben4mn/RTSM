extends "res://tools/test_attack_drag.gd"
## Real Main and viewport contacts. Stage a crowded cavalry roster, then
## repeat with guest-side replicas and no network connection.

var _profiles: Array[String] = []
var _scout_presses := 0


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		_synthetic_notch = false
		await _set_up_match(phone)
		_map.set("_touch_input_detected", true)
		get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(844, 390), 1.0)
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		await _scout_journey()
		await _tear_down_match()
	_expect(_profiles == ["667x375", "844x390"], "both Scout journeys completed")
	_finish("scout_team")


func _scout_journey() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var scouts: Array[Node2D] = [_main.get("_player_units")[0].back()]
	_expect(scouts.front().unit_type == UnitData.UnitType.SCOUT, "opening Scout")
	GameManager.increase_population_cap(0, 8)
	for index: int in 4:
		var scout: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, town.global_position + Vector2(75 + index * 8, 14))
		scout.set_process(false)
		scouts.append(scout)
	var routes: Array[Vector2] = []
	for scout: UnitBase in scouts:
		routes.append(_map.sacred_site.global_position + Vector2(16 * routes.size(), 0))
		scout.command_move(routes.back())
	_selection.select_single(town)
	_controller._refresh(true)
	var army: Button = _overview.rail.get_node("ArmyButton")
	await _button(army)
	await _button(_overview._groups_tab)
	var button := _overview.find_child("SelectScouts", true, false) as Button
	await _capture("groups")
	_expect(button != null and button.is_visible_in_tree(), "separate Scouts action on Groups")
	if not is_instance_valid(button):
		return
	button.button_down.connect(func() -> void: _scout_presses += 1)
	_check_row(button)
	_expect(_overview._select_army_button.disabled and _overview._focus_army_button.disabled, "unarmed roster keeps battle shortcuts disabled")
	_expect(not button.disabled and "5" in button.text and "5 unarmed Scouts" in button.accessibility_name, "five live Scouts")
	var bounds := button.get_global_rect()
	var point := bounds.get_center()
	var camera: Vector2 = _map.camera.position
	var bank := ResourceManager.get_all_resources(0)
	var groups: Array = _main.get("_control_groups").duplicate(true)
	await _contact_drag(point, _overview._group_rows[1].save.get_global_rect().get_center())
	_expect(_selection.selected == [town] and _overview.panel.visible and _main.get("_control_groups") == groups, "sliding onto Save neither saves nor selects")
	_expect(button.get_global_rect() == bounds, "canceled slide keeps button still: %s -> %s" % [bounds, button.get_global_rect()])
	_tap_now(point)
	var receipt := _overview.find_child("ScoutReceipt", true, false) as Label
	_expect(not _overview.panel.visible and _selection.selected == scouts, "one tap switches from town to all five")
	_expect(receipt.visible and receipt.get_global_rect() == bounds and _overview.get_visible_bounds().has(bounds), "confirmation covers exactly the old slot: wanted %s, visible=%s, actual=%s" % [bounds, receipt.visible, receipt.get_global_rect()])
	_tap_now(point)
	_expect(_orders == 0 and _selection.selected == scouts and _map.camera.position.is_equal_approx(camera), "double tap preserves Scouts and camera")
	_expect(_main.get("_control_groups") == groups and ResourceManager.get_all_resources(0) == bank, "no accidental Save or purchase")
	_check_routes(scouts, routes)
	# Capture the first presented frame before the short confirmation
	# expires, even on a machine that draws fewer than five frames a second.
	var folder := OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if DisplayServer.get_name() != "headless" and not folder.is_empty():
		await RenderingServer.frame_post_draw
		_expect(get_viewport().get_texture().get_image().save_png(folder.path_join(_profile + "-selected.png")) == OK, "selected frame saved")
	await get_tree().create_timer(0.65, true, false, true).timeout
	_expect(not receipt.visible and not _overview.get_visible_bounds().has(bounds), "confirmation clears")
	await _contact(point, true)
	_expect(not _selection._active_touch_indices.is_empty(), "same spot returns to terrain")
	await _contact(point, false, true)
	var fighter: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 0, _barracks.global_position)
	fighter.set_process(false)
	_controller._refresh()
	# Each helper that waits six rendered frames can exceed the real-time
	# repeat window. Deliver both complete contacts before yielding instead.
	await _frames(3)
	var army_point := _army_target(army)
	_tap_now(army_point)
	_expect(_selection.selected == [fighter], "ordinary Army still selects just the fighter")
	_check_routes(scouts, routes)
	_tap_now(_army_target(army))
	await _frames(3)
	_expect(_overview.panel.visible and not _overview._select_army_button.disabled and not _overview._focus_army_button.disabled, "all three controls with fighters")
	_synthetic_notch = true
	get_window().content_scale_factor = 1.15
	GameManager.ui_scale = 1.15
	await _frames(6)
	_check_row(button)
	_check_caption_fit(_overview._select_army_button)
	await _capture("notched")
	# The renderer can return from capture after the HUD has reapplied the
	# physical safe area. Start from the synthetic cutout for the whole press.
	_apply_profile_layout()
	point = button.get_global_rect().get_center()
	_begin_roster_contact(button, point)
	scouts[1].current_state = UnitBase.State.GARRISONED
	scouts[2].current_state = UnitBase.State.DEAD
	scouts[3].hp = 0
	scouts[4].player_owner = 1
	_roster_contact_now(point, false)
	# Exercise the HP guard independently of DEAD, then finish the lethal
	# transition before yielding, as UnitBase.take_damage does. The Town
	# Center's healing director still runs when unit processing is frozen.
	_expect(scouts[3].hp == 0 and scouts[3].current_state == UnitBase.State.MOVING and _selection.selected == [scouts.front()], "zero HP alone excludes a moving Scout on release")
	scouts[3].current_state = UnitBase.State.DEAD
	await _frames(3)
	_trace_roster("four gone", army, button)
	_expect(_selection.selected == [scouts.front()] and "1" in button.text, "held selection rechecks garrison, death, health and ownership")
	# Selection feedback re-reads the platform safe area. Stop alternating
	# two different layouts between successive taps on the same Army rail.
	_synthetic_notch = false
	_hud.call("_apply_mobile_layout_for_current_viewport")
	scouts[4].player_owner = 0
	scouts[4].current_state = UnitBase.State.DEAD
	_controller._refresh()
	await _frames(3)
	_tap_now(_army_target(army))
	_trace_roster("back to fighters", army, button)
	_expect(_selection.selected == [fighter] and not _overview.panel.visible, "Army switches from last Scout to fighter")
	_tap_now(_army_target(army))
	await _frames(3)
	_trace_roster("second Groups", army, button)
	_expect(_overview.panel.visible and button.is_visible_in_tree() and not button.disabled and button.text == "Scouts 1", "Army repeat opens Groups with one Scout")
	point = button.get_global_rect().get_center()
	_begin_roster_contact(button, point)
	scouts[0].current_state = UnitBase.State.DEAD
	_roster_contact_now(point, false)
	await _frames(3)
	_trace_roster("none left", army, button)
	_expect(button.disabled and _overview.panel.visible and _selection.selected == [fighter], "no target keeps previous selection")
	await _tap(point)
	_expect(_selection.selected == [fighter] and _main.get("_control_groups") == groups and _orders == 0, "empty control inert")
	await _check_guest(button)
	_profiles.append(_profile)


func _begin_roster_contact(button: Button, point: Vector2) -> void:
	var before := _scout_presses
	_contact_id += 1
	_roster_contact_now(point, true)
	_expect(_scout_presses == before + 1 and not _selection._active_touch_indices.has(_contact_id), "Scout button owns touch before roster changes: %s at %s" % [button.get_global_rect(), point])


# Inject a roster change strictly between dispatched down and up, without
# a second snapshot or a synthetic safe-area change midway through the tap.
func _roster_contact_now(point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.position = get_viewport().get_final_transform() * point
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _trace_roster(stage: String, army: Button, button: Button) -> void:
	print("SCOUT_TEAM ", _profile, " ", stage, " surface=", _hud.get_secondary_surface_name(),
		" selected=", _selection.selected, " orders=", _orders, " army=", army.get_global_rect(),
		" repeat=", _overview._army_selected_msec, " now=", Time.get_ticks_msec(),
		" Scouts=", button.text, " visible=", button.is_visible_in_tree(), " disabled=", button.disabled,
		" bounds=", button.get_global_rect())


func _army_target(army: Button) -> Vector2:
	_expect(army.is_visible_in_tree() and not army.disabled, "Army shortcut reachable")
	_expect(army.size.x >= 48 and army.size.y >= 48, "Army target remains 48px")
	return army.get_global_rect().get_center()


func _check_row(button: Button) -> void:
	var safe: Rect2 = _hud.get_world_safe_rect()
	var scroll: ScrollContainer = _overview._scroll
	var actions: Array[Button] = [_overview._select_army_button, _overview._focus_army_button, button]
	_expect(safe.encloses(_overview.panel.get_global_rect()), "panel within safe area")
	for action: Button in actions:
		var bounds := action.get_global_rect()
		_expect(action.is_visible_in_tree() and scroll.get_global_rect().encloses(bounds), "row fits %s: scroll=%s button=%s" % [action.name, scroll.get_global_rect(), bounds])
		_expect(bounds.size.y == _overview._select_army_button.size.y, "aligned row " + action.name)
		_expect(bounds.size.x >= 48 and bounds.size.y >= 48, "48px target " + action.name)
		for other: Button in actions:
			_expect(other == action or not bounds.intersects(other.get_global_rect()), "actions stay separate")
	for row: Dictionary in _overview._group_rows.values():
		for control: Button in [row.save, row.recall]:
			_expect(not button.get_global_rect().intersects(control.get_global_rect()), "Save and Recall separate")
			_expect(scroll.get_global_rect().encloses(control.get_global_rect()), "group controls fit " + control.name)


func _check_routes(scouts: Array[Node2D], routes: Array[Vector2]) -> void:
	for index: int in scouts.size():
		var scout := scouts[index] as UnitBase
		_expect(scout.current_state == UnitBase.State.MOVING and scout.move_target == routes[index] and scout._force_move_active, "Scout keeps its own route")


func _check_guest(button: Button) -> void:
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.player_slot = 1
	NetworkSession.state = "playing"
	var adapter := preload("res://scripts/network/network_match.gd").new()
	_main.add_child(adapter)
	adapter.main = _main
	adapter.game_map = _map
	adapter.set_process(false)
	var actors: Array = []
	for pair: Array in [[8001, 1], [8002, 0], [8003, 1]]:
		var location: Vector2 = _barracks.global_position + Vector2(40 * actors.size(), 20)
		actors.append({"id": pair[0], "kind": "unit", "type": UnitData.UnitType.SCOUT, "owner": pair[1], "x": location.x, "y": location.y, "hp": 30, "max_hp": 45, "state": UnitBase.State.MOVING, "stance": UnitBase.Stance.AGGRESSIVE})
	adapter.apply_snapshot({"actors": actors, "bank": ResourceManager.get_all_resources(0), "civilizations": [0, 0]})
	_controller._refresh()
	await _frames(4)
	_expect("2 unarmed Scouts" in button.accessibility_name, "guest count excludes host and unregistered units")
	await _button(button)
	_expect(NetworkSession.selection_ids(_selection.selected) == [8001, 8003] and _selection.selected.size() == 2, "only guest's inert replicas")
	NetworkSession.online = false
	NetworkSession.player_slot = 0
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
