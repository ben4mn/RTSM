extends SceneTree
## Focused headless regression for the match-summary presentation contract.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed: PackedScene = load("res://scenes/ui/game_over_screen.tscn")
	var screen: CanvasLayer = packed.instantiate()
	root.add_child(screen)
	await process_frame

	var stats: Dictionary = {
		"victory_reason": "Sacred Site held for 3:00",
		"game_time": "12:34",
		"player_age": 2,
		"ai_age": 3,
		"player_feudal_seconds": 245.0,
		"ai_feudal_seconds": 318.0,
		"score": 320,
		"ai_score": 280,
		"army_trained": 12,
		"ai_army_trained": 9,
		"units_killed": 8,
		"ai_units_killed": 5,
		"units_lost": 4,
		"ai_units_lost": 7,
		"buildings_lost": 1,
		"ai_buildings_lost": 3,
		"resources_gathered": 2400,
		"ai_resources_gathered": 2100,
		"sacred_control_seconds": 180,
		"ai_sacred_control_seconds": 42,
	}
	screen.show_victory(stats)
	screen.call("_fit_panel_to_size", Vector2(844, 390))
	await process_frame

	var failures: Array[String] = []
	var time_label: Label = screen.get_node("GameOverPanel/Margin/VBox/TimeLabel")
	if "Sacred Site held for 3:00" not in time_label.text:
		failures.append("summary omits victory reason")
	if "12:34" not in time_label.text:
		failures.append("summary omits match duration")
	if "You: Age II at 4:05" not in time_label.text or "Rival: Age III" not in time_label.text:
		failures.append("summary omits Feudal timing comparison: " + time_label.text)
	var diagnostics: Dictionary = screen.get("summary_diagnostics")
	for required_key in ["victory_reason", "army_trained", "buildings_lost", "resources_gathered", "player_feudal_seconds", "sacred_control_seconds"]:
		if not diagnostics.has(required_key):
			failures.append("diagnostics omit %s" % required_key)
	var stats_container: VBoxContainer = screen.get_node("GameOverPanel/Margin/VBox/StatsContainer")
	var row_names: Array[String] = []
	for row in stats_container.get_children():
		if row.get_child_count() >= 2:
			row_names.append(str(row.get_child(1).text))
	for required_row in ["Army Produced", "Units Lost", "Buildings Lost", "Resources Gathered", "Sacred Control"]:
		if required_row not in row_names:
			failures.append("summary omits row %s" % required_row)
	for button_name in ["PlayAgainButton", "MainMenuButton"]:
		var button: Button = screen.get_node("GameOverPanel/Margin/VBox/ButtonRow/%s" % button_name)
		if button.size.y < 48.0:
			failures.append("%s is below 48px touch target" % button_name)
	var panel: PanelContainer = screen.get_node("GameOverPanel")
	# Container layout may land a few subpixels above its exact target size.
	# Treat less than half a pixel as rendering noise, not a safe-bounds failure.
	if panel.size.x > 828.5 or panel.size.y > 374.5:
		failures.append("game-over panel exceeds 844x390 safe bounds: %s" % panel.size)
	paused = false
	failures.append_array(await _check_scaled_notched_layout(packed, stats))
	failures.append_array(await _check_longest_words(packed, stats))

	if failures.is_empty():
		print("[PASS] game_over_summary_contract: reason, duration, comparison rows, diagnostics, and touch targets")
		quit(0)
		return
	for failure in failures:
		push_error("[FAIL] game_over_summary_contract: %s" % failure)
	quit(1)


## Two plans each and the longest names, beside or under the browser's own buttons: the
## table stays on the screen (it did not on an opened Duo, round 13).
func _check_longest_words(packed: PackedScene, stats: Dictionary) -> Array[String]:
	var failures: Array[String] = []
	var full: Dictionary = stats.duplicate()
	full.merge({"player_civilization": 1, "opponent_civilization": 2, "rival": "Mason", "plan": "Raiders, Besiegers", "ai_plan": "Settlers, Guardians",
		"raids": {"buildings": 3, "villagers": 28, "food": 868, "wood": 300, "gold": 200}, "ai_raids": {"buildings": 12, "villagers": 11, "food": 1414}}, true)
	for shape: Array in [["opened Duo", Vector2(844, 651), Rect2(0, 0, 844, 630), 58.0], ["iPhone 17", Vector2(847, 390), Rect2(60, 0, 727, 370), 58.0],
			["iPhone 15", Vector2(844, 390), Rect2(63, 0, 718, 369), 58.0], ["iPhone 15, installed", Vector2(844, 390), Rect2(63, 0, 718, 369), 0.0]]:
		var view := SubViewport.new()
		view.size = Vector2i(shape[1])
		view.process_mode = Node.PROCESS_MODE_ALWAYS
		root.add_child(view)
		var screen: CanvasLayer = packed.instantiate()
		view.add_child(screen)
		await process_frame
		screen.show_victory(full)
		screen._show_details(true)
		screen.call("_fit_panel_to_size", shape[1], shape[2], shape[3])
		for frame: int in 3:
			await process_frame
		var card: Rect2 = (screen.get_node("GameOverPanel") as Control).get_global_rect()
		var tools := Rect2(shape[1].x - screen.WEB_TOOLS_WIDTH, 0, screen.WEB_TOOLS_WIDTH, shape[3])
		print("%s: %s" % [shape[0], card])
		if not (shape[2] as Rect2).grow(0.5).encloses(card):
			failures.append("%s: the statistics leave the screen: %s" % [shape[0], card])
		if absf(card.get_center().x - (shape[2] as Rect2).get_center().x) > 1.0:
			failures.append("%s: with room below the buttons the statistics stand beside them: %s" % [shape[0], card])
		if shape[3] > 0.0 and card.intersects(tools):
			failures.append("%s: the statistics lie under the browser's buttons: %s" % [shape[0], card])
		var words: Array = screen.stats_container.get_children().map(func(row: Node) -> String: return "%s|%s|%s" % [row.get_child(0).text, row.get_child(1).text, row.get_child(2).text])
		if "Raiders, Besiegers|Chose|Settlers, Guardians" not in words:
			failures.append("%s: the table does not name the plans: %s" % [shape[0], words])
		paused = false
		screen.free()
		view.free()
		await process_frame
	return failures


func _check_scaled_notched_layout(packed: PackedScene, stats: Dictionary) -> Array[String]:
	var failures: Array[String] = []
	const PHYSICAL_SIZE := Vector2(844, 390)
	const UI_SCALE := 1.15
	var logical_size := Vector2(floorf(PHYSICAL_SIZE.x / UI_SCALE), floorf(PHYSICAL_SIZE.y / UI_SCALE))
	var side_inset: float = 44.0 / UI_SCALE
	var bottom_inset: float = 18.0 / UI_SCALE
	var safe_area := Rect2(
		Vector2(side_inset, 0.0),
		Vector2(logical_size.x - side_inset * 2.0, logical_size.y - bottom_inset)
	)
	var phone_viewport := SubViewport.new()
	phone_viewport.size = Vector2i(logical_size)
	phone_viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(phone_viewport)
	var screen: CanvasLayer = packed.instantiate()
	phone_viewport.add_child(screen)
	await process_frame
	screen.show_victory(stats)
	screen.call("_fit_panel_to_size", logical_size, safe_area)
	await process_frame
	await process_frame
	var fitted_panel: PanelContainer = screen.get_node("GameOverPanel") as PanelContainer
	var fitted_rect: Rect2 = fitted_panel.get_global_rect()
	if fitted_rect.position.x < safe_area.position.x - 0.5:
		failures.append("Large/notched game-over panel enters left safe inset: %s" % fitted_rect)
	if fitted_rect.position.y < safe_area.position.y - 0.5:
		failures.append("Large/notched game-over panel enters top safe inset: %s" % fitted_rect)
	if fitted_rect.end.x > safe_area.end.x + 0.5:
		failures.append("Large/notched game-over panel enters right safe inset: %s" % fitted_rect)
	if fitted_rect.end.y > safe_area.end.y + 0.5:
		failures.append("Large/notched game-over panel enters bottom safe inset: %s" % fitted_rect)
	for button_name: String in ["PlayAgainButton", "MainMenuButton"]:
		var button: Button = screen.get_node("GameOverPanel/Margin/VBox/ButtonRow/%s" % button_name) as Button
		if button.size.y * UI_SCALE < 48.0:
			failures.append("Large/notched %s is below 48 physical px" % button_name)
	paused = false
	screen.free()
	phone_viewport.free()
	await process_frame
	return failures
