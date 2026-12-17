extends "res://tools/test_field_counter.gd"
## Isolate the real-time double-tap window from machine speed. Only the time
## since the first payment is controlled. All confirmations use touch input.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		await _check_switch()
		await _tear_down_match()
	_finish("placement_confirm_switch")


func _check_switch() -> void:
	var placement: BuildingPlacement = _main.get("_building_placement")
	var card: PlacementGhostCard = _hud.get_placement_ghost_card()
	var home: Vector2 = _main.get("_player_town_center").global_position
	await _tap(_hud.minimap_bg.get_global_rect().get_center())
	_main.call("_on_minimap_clicked", home)
	var buildings: int = _main.get("_player_buildings")[0].size()
	var bank := ResourceManager.get_all_resources(0).duplicate()
	_controller.call("plan_building", BuildingData.BuildingType.HOUSE)
	await _button(card.build_button)
	bank.wood -= BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, 0).wood
	_expect(card.is_repeat_visible() and _main.get("_player_buildings")[0].size() == buildings + 1 and ResourceManager.get_all_resources(0) == bank, "first House paid once")
	await _button(card.build_button)
	await _frames(4)
	_expect(placement.active and placement.current_building_type == BuildingData.BuildingType.HOUSE and placement.is_valid_placement, "+1 opens a legal second House")
	await _rapid_confirm(placement, card)
	_expect(placement.active and _main.get("_player_buildings")[0].size() == buildings + 1 and ResourceManager.get_all_resources(0) == bank, "a second contact cannot double-buy the same kind")
	await _button(card.cancel_button)
	_controller.call("plan_building", BuildingData.BuildingType.FARM)
	await _frames(4)
	_expect(placement.active and placement.current_building_type == BuildingData.BuildingType.FARM and placement.is_valid_placement, "fresh Farm preview")
	var site := placement.ghost_position
	await _rapid_confirm(placement, card)
	bank.wood -= BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0).wood
	var last: BuildingBase = _main.get("_player_buildings")[0].back()
	_expect(not placement.active and last.building_type == BuildingData.BuildingType.FARM and last.global_position == site, "a different choice accepts its first Build tap")
	_expect(_main.get("_player_buildings")[0].size() == buildings + 2 and ResourceManager.get_all_resources(0) == bank, "one House and one Farm charged")


func _rapid_confirm(placement: BuildingPlacement, card: PlacementGhostCard) -> void:
	var point := card.get_build_button_rect().get_center()
	await _contact(point, true)
	placement.set("_last_confirm_msec", Time.get_ticks_msec())
	await _contact(point, false)
