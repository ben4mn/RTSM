extends "res://tools/test_field_counter.gd"
## On a notched phone at XL, the previous width of the second raid card
## reaches into Recruit +. Its stale map guard must leave live GUI taps alone.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	var phone := Vector2i(667, 375)
	await _prepare(phone)
	_synthetic_notch = true
	GameManager.ui_scale = 1.15
	get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(get_window().content_scale_size), 1.15)
	var troop := _troop(WARRIOR, 0, _barracks.global_position + Vector2(130, 0))
	_selection.select_single(troop)
	await _frames(4)
	var bank := {"food": 210, "wood": 5, "gold": 334}
	ResourceManager.initialize_player(0, bank)
	var queue := _barracks.get_production_queue() as ProductionQueue
	queue.set_process(false)
	var home: Vector2 = _main.get("_player_town_center").global_position
	_main._show_under_attack_alert("Town Center", home)
	_main._show_under_attack_alert("Villager", home + Vector2(800, 0))
	_controller.call("_refresh", true)
	var feedback: Control = _main.get("_battlefield_feedback")
	var camera: Vector2 = _map.camera.position
	await _button(_hud.get("_unit_recruit_button"))
	await _frames(4)
	var levy := _overview._field_levy
	var point := levy.get_global_rect().get_center()
	_expect(levy.is_visible_in_tree() and not levy.disabled, "Levy ready under two alerts")
	await _contact(point, true)
	_hud.close_secondary_surface()
	_hud.call("_set_secondary_surface", _hud.SecondarySurface.RECRUIT)
	await _frames(4)
	await _contact(point, false)
	_expect(queue.queue.is_empty() and ResourceManager.get_all_resources(0) == bank, "tray replacement cancels the old press")
	# Recreate the raid after the canceled contact. Let both cards lay out at
	# full width before the bell takes its slot, independent of director ticks.
	var director := Garrison.get_director()
	director.set_process(false)
	for front: Dictionary in feedback.fronts:
		front.last_hit = GameManager.game_time - feedback.FRONT_LIFETIME - 1.0
	feedback._process(0.0)
	_main._show_under_attack_alert("Town Center", home)
	_main._show_under_attack_alert("Villager", home + Vector2(800, 0))
	await _frames(4)
	# The bell shifts the cards before their shorter labels finish resizing.
	# Refresh on the first frame that clears Levy, then press without waiting
	# out any of the real 300 ms protection for the previous card bounds.
	var card: Button = feedback._buttons[1]
	director._offer_raid_prompt()
	var wide := card.get_global_rect()
	for frame: int in 4:
		await _frames(1)
		if not card.get_global_rect().has_point(point):
			break
	feedback._refresh()
	var narrow := card.get_global_rect()
	_expect(feedback.has_response(Garrison.RESPONSE_BELL) and narrow.size.x < wide.size.x, "the bell narrows the second alert")
	_expect(wide.has_point(point) and not narrow.has_point(point), "second alert clears Levy at %s from %s to %s" % [point, wide, narrow])
	_expect(feedback._is_retired_target(point) and levy.get_global_rect().has_point(point), "the live Levy center lies under the previous alert width")
	await _contact(point, true)
	_expect(queue.queue.is_empty() and not feedback._blocked_contacts.has(-1), "fresh press reaches the live control without spending")
	await _contact(point, false)
	_expect(queue.queue == [WARRIOR] and queue.get_paid_cost(0) == EmergencyLevy.COST, "matching release buys exactly one Levy")
	_expect(ResourceManager.get_all_resources(0) == {"food": 10, "wood": 5, "gold": 334}, "one 200-food debit")
	_expect(_selection.selected == [troop] and _map.camera.position == camera and _overview._field_recruit.visible, "no alert jump or dismissal")
	await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] raid_recruit_contacts: " + failure)
	if _failures.is_empty():
		print("[PASS] raid_recruit_contacts: a retired alert leaves the live Levy tappable at 667x375 XL")
	get_tree().quit(0 if _failures.is_empty() else 1)
