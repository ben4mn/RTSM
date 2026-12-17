extends Node
## Follow the paid opening with both a starting Scout and a lost one.

var _failures: Array[String] = []


func _ready() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.selected_map_seed = 1611
	GameManager.guided_opening_enabled = true
	for lost_scout: bool in [false, true]:
		await _opening(lost_scout)
	for failure: String in _failures:
		push_error("[FAIL] opening_steps: " + failure)
	if _failures.is_empty():
		print("[PASS] opening_steps: four cues, paid House and Scout recovery, recommendation contrast and reset")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _opening(lost_scout: bool) -> void:
	var main: Node = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		await get_tree().process_frame
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
	var selection: Node = main.get_node("GameMap").selection_mgr
	var town: BuildingBase = main.get("_player_town_center")
	var banner: Label = main.get_node("HUD").get("_progression_hint_label")
	var menu: PanelContainer = main.get("_build_menu")
	var scout: UnitBase
	for unit: UnitBase in main.get("_player_units")[0]:
		if unit.unit_type == UnitData.UnitType.SCOUT:
			scout = unit
	selection.select_single(town)
	_expect(banner.text.begins_with("1 / 4"), "recruiting a Villager is step one")
	main.call("_on_train_unit_requested", town, UnitData.UnitType.VILLAGER)
	_expect(banner.text.begins_with("2 / 4"), "paid Villager advances to the House")
	_check_card(menu)
	selection.deselect_all()
	main.call("_on_building_selected_for_placement", BuildingData.BuildingType.HOUSE)
	main.call("_on_confirm_placement")
	_expect(main.get("_opening_house_complete"), "accepted House placement")
	_expect(banner.text.begins_with("3 / 4") and banner.text.contains("Scout"), "selecting the starting Scout is step three")
	_expect(not banner.text.contains("recruit") and selection.selected.is_empty(), "no second purchase or automatic selection")
	if lost_scout:
		scout.die()
		main.call("_update_progression_hint")
		await get_tree().process_frame
		_expect(banner.text.begins_with("3 / 4") and banner.text.contains("Recruit"), "lost Scout returns to recruitment")
		main.call("_on_train_unit_requested", town, UnitData.UnitType.SCOUT)
		_expect(banner.text.contains("training"), "Scout behind a queued Villager is not ready to move")
		var queue: ProductionQueue = town.get_production_queue()
		queue._complete_current_unit()
		queue._complete_current_unit()
		_expect(selection.selected.size() == 1 and selection.selected[0].unit_type == UnitData.UnitType.SCOUT, "replacement selected on completion")
	else:
		selection.select_single(scout)
		selection.deselect_all()
		_expect(banner.text.begins_with("3 / 4"), "clearing selection restores the Scout cue")
		selection.select_single(scout)
	_expect(banner.text.begins_with("4 / 4") and banner.text.contains("ground"), "selected Scout is ready for a destination")
	main.call("_on_move_command", Vector2i(22, 68))
	await get_tree().process_frame
	_expect(not main.get("_guided_opening_active") and banner.text.is_empty(), "movement completes the opening")
	_expect(main.get("first_session_diagnostics").opening_loop_complete, "completed opening is recorded for either Scout")
	main.free()
	GameManager.set_state(GameManager.GameState.MENU)
	await get_tree().process_frame


func _check_card(menu: PanelContainer) -> void:
	var house: Button = menu.get("_button_map")[BuildingData.BuildingType.HOUSE]
	var name_label: Label = house.get_node("TileName")
	var costs: Control = house.get_node("TileCosts")
	var amount: Label = costs.get_node("wood/Amount")
	var normal: StyleBoxFlat = house.get_theme_stylebox("normal")
	_expect(normal.bg_color == KingdomTheme.GOLD, "recommended House uses gold")
	var gold: float = normal.bg_color.srgb_to_linear().get_luminance()
	for color: Color in [name_label.get_theme_color("font_color") * name_label.modulate, amount.get_theme_color("font_color") * costs.modulate, costs.modulate]:
		_expect((gold + 0.05) / (color.srgb_to_linear().get_luminance() + 0.05) >= 4.5, "House, price and resource glyph need dark ink on gold")
	_expect(house.get_node("TilePortrait").modulate == Color.WHITE, "portrait keeps its colors")
	menu.call("update_resources", {"wood": 0, "food": 0, "gold": 0})
	_expect(house.disabled and costs.modulate == Color.WHITE and name_label.modulate == Color.WHITE, "disabled card restores light labels")
	menu.call("update_resources", ResourceManager.get_all_resources(0))
	_expect(not house.disabled and costs.modulate != Color.WHITE, "funded recommendation restores ink")
	menu.call("set_recommended_building", -1)
	_expect(costs.modulate == Color.WHITE and name_label.modulate == Color.WHITE, "clearing recommendation restores cloth labels")


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
