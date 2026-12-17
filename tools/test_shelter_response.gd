extends "res://tools/garrison_fixture.gd"
## Real match and GUI contacts. Hold the simulation still for exact gesture races.

var _feedback: Control
var _plate: Button
var _army: UnitBase


func run_cases() -> void:
	case_name = "shelter_response"
	Input.emulate_mouse_from_touch = true
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_size = get_window().size
	await step(0.5)
	_feedback = main._battlefield_feedback
	_army = spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(4, 0))
	map.selection_mgr.select_single(_army)
	var archer := spawn(UnitData.UnitType.ARCHER, 0, Vector2i(5, 3))
	expect(Garrison.enter(tc, archer), "one hand-garrisoned archer")
	for index: int in 12 - own_villagers().size():
		spawn(UnitData.UnitType.VILLAGER, 0, Vector2i(5, 3), index)
	_feedback.report_attack("Town Center", tc.global_position)
	_feedback.report_attack("Warrior", tc.global_position + Vector2(800, 0))
	await step(0.5)
	_plate = _feedback.get_node_or_null("Response_town_bell") as Button
	expect(is_instance_valid(_plate) and _plate.is_visible_in_tree() and _plate.text == "Ring bell", "two live fronts offer Ring bell")
	if not is_instance_valid(_plate):
		return
	Engine.time_scale = 0.0
	await _tap()
	expect(tc.bell_active and map.selection_mgr.selected == [_army], "tap rings the bell with army selected")
	expect(_plate.is_visible_in_tree() and "All clear" in _plate.text, "release is discoverable immediately after ringing")
	if "All clear" not in _plate.text:
		return
	await _tap()
	expect(tc.bell_active, "second tap cannot release villagers")
	for worker: Villager in own_villagers():
		expect(Garrison.enter(tc, worker), "fixture villager takes shelter")
	_refresh()
	expect("12 inside" in _plate.text and Garrison.count(tc) == 13, "only the twelve sheltered villagers count toward All clear")
	_check_size(100)
	_feedback.fronts.pop_back()
	_feedback._refresh()
	await _frames()
	_check_size(48)
	_feedback.fronts.clear()
	_feedback._refresh()
	await _frames()
	expect(_plate.is_visible_in_tree() and _plate.get_global_rect() in _feedback.get_visible_bounds(), "All clear stays reachable after the last alert expires")
	_check_size(48)
	await get_tree().create_timer(0.8, true, false, true).timeout
	_refresh()
	await _tap(true)
	expect(tc.bell_active, "canceled release keeps villagers inside")
	_refresh()
	await _tap()
	expect(not tc.bell_active and Garrison.count(tc) == 1 and not archer.is_inside_tree(), "manual release leaves the archer in place")
	expect(map.selection_mgr.selected == [_army] and not _plate.visible, "army stays selected and plate retires")
	await _check_stale_contacts()
	await _check_context_release()
	_check_replica_release()
	Engine.time_scale = 4.0


func _check_replica_release() -> void:
	# Client updates announce the bell directly rather than running local orders.
	var adapter: Node = load("res://scripts/network/network_match.gd").new()
	adapter.entities[31] = tc
	NetworkSession.adapter = adapter
	NetworkSession.online = true
	Garrison.get_director()._apply_snapshot_rows([[31, 13, 1, 0]])
	expect(_plate.visible and "13 inside" in _plate.text and "includes soldiers" in _plate.accessibility_name, "owner replica immediately shows the known total")
	Garrison.get_director()._apply_snapshot_rows([])
	expect(not _plate.visible and not main.hud._battlefield_alerts_active, "replicated release immediately retires All clear")
	NetworkSession.online = false
	NetworkSession.adapter = null
	adapter.free()


func _check_context_release() -> void:
	# No director tick between the ordinary Town Center action and expiry.
	_feedback.fronts.clear()
	_feedback.report_attack("House", tc.global_position)
	_refresh()
	expect(tc.perform_context_action(0, Garrison.ACTION_BELL) == "" and tc.bell_active, "Town Center rings directly")
	expect(_plate.visible and "All clear" in _plate.text, "direct ring updates the plate immediately")
	await _expire_front()
	expect(_plate.visible and "All clear" in _plate.text and main.hud._battlefield_alerts_active, "last alert expires with an active bell")
	expect(tc.perform_context_action(0, Garrison.ACTION_BELL) == "" and not tc.bell_active, "Town Center releases directly")
	expect(not _plate.visible and not main.hud._battlefield_alerts_active, "direct release immediately retires the standalone response")
	_feedback.report_attack("House", tc.global_position)
	await _expire_front()
	expect(not _plate.visible and not main.hud._battlefield_alerts_active, "expiry after direct release leaves no stale All clear")

	_feedback.report_attack("House", tc.global_position)
	_refresh()
	expect(_plate.visible and _plate.text == "Ring bell", "a fresh raid offers a new ring")
	await _expire_front()
	expect(not _plate.visible and not main.hud._battlefield_alerts_active, "an expired raid retires Ring bell")


func _expire_front() -> void:
	_feedback.fronts[0].last_hit = GameManager.game_time - _feedback.FRONT_LIFETIME - 1.0
	await _frames()
	expect(_feedback.fronts.is_empty(), "the last card expired between director ticks")


func _check_stale_contacts() -> void:
	var other: BuildingBase = main._spawn_building(BuildingData.BuildingType.TOWN_CENTER, 0, free_tile(tc_tile() + Vector2i(20, 0)))
	other.complete_instantly()
	Garrison.ring(tc)
	_refresh()
	await get_tree().create_timer(0.8, true, false, true).timeout
	_refresh()
	var point := _plate.get_global_rect().get_center()
	await _contact(point, true)
	_feedback.report_attack("Town Center", other.global_position)
	_refresh()
	expect(_plate.text == "Ring bell", "a second threatened Town Center takes priority")
	await _contact(point, false)
	expect(tc.bell_active and not other.bell_active, "changing from release to ring under a finger does neither")
	_refresh()
	await _tap()
	expect(tc.bell_active and other.bell_active, "a fresh tap rings the other bell")
	_feedback.fronts.clear()
	_refresh()
	await get_tree().create_timer(0.8, true, false, true).timeout
	_refresh()
	point = _plate.get_global_rect().get_center()
	await _contact(point, true)
	Garrison.release(tc)
	_refresh()
	await _contact(point, false)
	expect(not tc.bell_active and other.bell_active, "a held All clear cannot be redirected to another bell")
	_feedback.report_attack("Town Center", other.global_position)
	_refresh()
	await _tap()
	expect(not other.bell_active and map.selection_mgr.selected == [_army], "fresh release reaches the remaining bell")
	expect(_plate.text == "Ring bell", "a continuing raid offers shelter again")
	await _tap()
	expect(not other.bell_active, "a second tap cannot ring the bell again")


func _refresh() -> void:
	Garrison.get_director()._offer_raid_prompt()


func _check_size(height: int) -> void:
	var required := _plate.get_combined_minimum_size()
	expect(_plate.size.x == 58 and _plate.size.y <= height and required.x <= 58 and required.y <= 48, "two lines fit the existing plate %s / %s" % [_plate.size, required])
	for card: Button in _feedback._buttons:
		expect(not card.visible or not card.get_global_rect().intersects(_plate.get_global_rect()), "response clears alert card")


func _tap(canceled: bool = false) -> void:
	var point := _plate.get_global_rect().get_center()
	await _contact(point, true)
	expect(_plate.is_pressed(), "GUI received contact on " + _plate.text)
	await _contact(point, false, canceled)


func _contact(point: Vector2, down: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = get_viewport().get_final_transform() * point
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)
	await _frames()


func _frames() -> void:
	for frame: int in 3:
		await get_tree().process_frame
