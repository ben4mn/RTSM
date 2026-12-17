extends "res://tools/test_placement_anchor.gd"
## Replay the missed Economy tab after choosing a Tower. Use actual screen
## contacts in a frozen, funded match, including the equal-price French pair.

const TOWER := BuildingData.BuildingType.WATCH_TOWER


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for scale: float in [1.0, 1.15]:
			await _prepare(phone)
			if phone.x == 667:
				GameManager.players[0].civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
			_synthetic_notch = scale > 1.0
			GameManager.ui_scale = scale
			get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(get_window().content_scale_size), scale)
			_profile += "-large" if _synthetic_notch else "-plain"
			await _frames(6)
			await _choose_farm(phone.x == 667 and not _synthetic_notch)
			await _tear_down_match()
	_expect(_completed_profiles.size() == 4, "all four phone journeys finished")
	_finish("build_choice")


func _choose_farm(recorded: bool) -> void:
	var card: PlacementGhostCard = _hud.get_placement_ghost_card()
	var menu: Control = _main.get("_build_menu")
	var tabs: Dictionary = menu.get("_category_buttons")
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var buildings: int = _main.get("_player_buildings")[0].size()
	await _button(_hud.build_menu_button)
	var anchors: Dictionary = {}
	for action: Button in [tabs.Economy, tabs.Army, tabs.Defence, menu.get("_info_button"), menu.get("cancel_button")]:
		anchors[action] = action.get_global_rect()
	var house: Button = menu.get("_button_map")[HOUSE]
	var farm: Button = menu.get("_button_map")[FARM]
	var first := house.get_global_rect()
	var farm_slot := farm.get_global_rect()
	_expect(house.is_visible_in_tree() and farm.is_visible_in_tree(), "Economy row available")
	await _button(house)
	_check_price(HOUSE, "House", card)
	await _capture("house")
	await _button(card.cancel_button)
	await _button(_hud.build_menu_button)
	var again: Button = menu.get("_repeat_button")
	anchors[again] = again.get_global_rect()
	_check_tabs(menu, anchors, "Economy")
	await _button(tabs.Army)
	_check_tabs(menu, anchors, "Army")
	await _button(tabs.Defence)
	_check_tabs(menu, anchors, "Defence")
	var tower: Button = menu.get("_button_map")[TOWER]
	_expect(tower.get_global_rect().position.is_equal_approx(first.position), "Tower shares the first card origin")
	var tip := tower.get_node_or_null("TowerTip") as Control
	_expect(tip != null and tip.is_visible_in_tree() and menu.get("scroll_container").get_global_rect().encloses(tip.get_global_rect()) and not tower.get_global_rect().intersects(tip.get_global_rect()), "Tower tip fits beside the card")
	if tip != null:
		await _tap(tip.get_global_rect().get_center())
		_expect(menu.is_visible_in_tree() and not card.is_build_visible(), "Tower tip does not start a preview")
	await _button(tower)
	_check_price(TOWER, "Tower", card)
	await _capture("tower")
	await _button(card.cancel_button)
	await _button(_hud.build_menu_button)
	_check_tabs(menu, anchors, "Defence")
	await _capture("defence")
	var to_view := get_viewport().get_final_transform().affine_inverse()
	var economy_point: Vector2 = to_view * Vector2(138, 265) if recorded else anchors[tabs.Economy].get_center()
	var farm_point := to_view * Vector2(233, 322) if recorded else farm_slot.get_center()
	await _tap(economy_point)
	_check_tabs(menu, anchors, "Economy")
	farm = menu.get("_button_map")[FARM]
	_expect(farm.is_visible_in_tree() and farm.get_global_rect().is_equal_approx(farm_slot) and farm_slot.has_point(farm_point), "next contact still lands on Farm")
	await _capture("economy")
	await _tap(farm_point)
	_check_price(FARM, "Farm", card)
	_expect(ResourceManager.get_all_resources(0) == bank and _main.get("_player_buildings")[0].size() == buildings, "all previews and cancels are free")
	if not card.is_build_visible():
		return
	await _capture("farm")
	await _button(card.build_button)
	var last: BuildingBase = _main.get("_player_buildings")[0].back()
	bank.wood -= BuildingData.get_building_cost(FARM, 0).wood
	_expect(last.building_type == FARM and _main.get("_player_buildings")[0].size() == buildings + 1, "exactly one Farm")
	_expect(ResourceManager.get_all_resources(0) == bank, "only the displayed Farm price paid")
	_completed_profiles.append(_profile)


func _check_tabs(menu: Control, anchors: Dictionary, expected: String) -> void:
	_expect(menu.is_visible_in_tree() and menu.get("_active_category") == expected, "opened " + expected)
	for button: Button in anchors:
		_expect(button.is_visible_in_tree() and button.get_global_rect().is_equal_approx(anchors[button]), "%s stays fixed in %s" % [button.name, expected])


func _check_price(kind: int, caption: String, card: PlacementGhostCard) -> void:
	var placement: BuildingPlacement = _main.get("_building_placement")
	_expect(placement.current_building_type == kind and placement.can_confirm_preview(), "legal " + caption)
	var button := card.build_button
	_expect(card.is_build_visible() and button.text.contains("Build " + caption), "paid button names " + caption)
	_expect(button.accessibility_name.contains(BuildingData.get_building_name(kind)), "full accessible name")
	var cost := BuildingData.get_building_cost(kind, 0)
	for resource: String in cost:
		if cost[resource] > 0:
			_expect(button.text.contains("%d%s" % [cost[resource], resource.left(1).to_upper()]), "visible " + resource + " price")
	var safe: Rect2 = _hud.get_placement_card_safe_rect()
	_expect(safe.encloses(card.get_build_button_rect().merge(card.get_cancel_button_rect())), "both controls in safe field")
	_expect(button.size.x >= button.get_minimum_size().x and button.size.y >= button.get_minimum_size().y, "full label fits")
