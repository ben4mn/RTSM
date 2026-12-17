extends Node
## Exercise public objective feedback through the live Sacred Site state machine.

var _failures: Array[String] = []
var _match_scene: Node = null
@onready var root: Window = get_tree().root


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var manager: Node = root.get_node("GameManager")
	root.get_node("AudioManager").call("set_all_enabled", false)
	manager.set("selected_map_seed", 42)
	manager.set("selected_match_mode", SkirmishData.MatchMode.STANDARD)
	_match_scene = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(_match_scene)
	get_tree().current_scene = _match_scene
	for _frame: int in 900:
		if int(manager.get("current_state")) == 2:
			break
		await get_tree().process_frame
	if int(manager.get("current_state")) != 2:
		_expect(false, "match did not reach PLAYING")
		_finish()
		return

	var map: Node2D = _match_scene.get("game_map") as Node2D
	var site: Node2D = map.get("sacred_site") as Node2D
	var hud: CanvasLayer = _match_scene.get("hud") as CanvasLayer
	var selection: SelectionManager = map.get("selection_mgr") as SelectionManager
	var label: Label = hud.get("_sacred_site_label") as Label
	var details: Label = hud.get("selection_details") as Label
	var button: Button = hud.get("_sacred_site_button") as Button
	var panel: PanelContainer = hud.get("_sacred_site_panel") as PanelContainer
	site.process_mode = Node.PROCESS_MODE_DISABLED
	_expect(site.get("victory_wake_time") == 720.0, "Standard opens at 12:00")
	site.set("victory_wake_time", 0.0)  # test_sacred_wake covers the opening transition.
	_match_scene.set_process(false)
	(_match_scene.get("ai_controller") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	# Starting units must stay grouped while the live map indexes them.
	# Seed 42 keeps them clear of the ring used by the two participants.
	_expect(site.call("_count_nearby_players") == [0, 0], "starting units are outside the capture ring")
	var friendly: Node2D = _participant(site.global_position, 0)
	var enemy: Node2D = _participant(site.global_position + Vector2(500, 0), 1)
	# HUD declutter: the chip hides while the site is quiet and its clock is
	# far from opening. With the wake moved to 0:00 the open site is relevant;
	# republish the status the disabled site would otherwise have emitted.
	hud.call("update_sacred_site_status", site.call("get_status"))
	hud.call("_queue_mobile_layout_refresh")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(panel.visible and button.size.y >= 48.0, "neutral locator is visible and at least 48px tall")
	_expect(label.text == "Neutral\nTap to view", "neutral status explains discovery")
	_expect("Scouts, villagers and fighters can capture." in button.tooltip_text, "capture instructions cover all living unit types")

	# The visual boundary and detector share one radius, including its edge.
	var radius: float = float(site.call("get_capture_radius_world"))
	_expect(is_equal_approx(radius, float(site.get("capture_radius")) * MapData.TILE_WIDTH), "boundary uses the authoritative radius")
	friendly.position = site.global_position + Vector2(radius, 0)
	_expect((site.call("_count_nearby_players") as Array)[0] == 1, "unit on capture boundary counts")
	friendly.position.x += 0.01
	_expect((site.call("_count_nearby_players") as Array)[0] == 0, "unit outside capture boundary does not count")
	friendly.position = site.global_position
	_expect(map.get_node("FogLayer").z_index > site.z_index, "capture boundary remains beneath the existing fog overlay")

	# A move is visible at the next 0.2-second ring census.
	site.call("_process", 0.2)
	_expect(label.text == "Your claim 0%\nStay in the ring", "entry exposes capture on the first census")
	selection.call("_add_to_selection", site)
	_expect(selection.selected == [site] and hud.get("_selection_kind") == "sacred", "visible site can be inspected")
	site.call("_process", 6.0)
	_expect(details.text == "You 20%\nStay in ring", "selected inspector refreshes capture progress without reselection")
	site.call("_process", 24.0)
	_expect_clock(site, 0, "holding", 0.0, false, false)
	_expect(label.text == "You need 5:00\nKeep a fighter", "newly captured site shows all five minutes still to earn")
	site.call("_process", 12.0)
	_expect_clock(site, 0, "holding", 12.0, true, false)
	_expect(label.text == "You win in 4:48\nKeep a fighter", "holding countdown follows authoritative time")
	var gold_before: int = ResourceManager.get_resource(0, "gold")
	friendly.position = site.global_position + Vector2(500, 0)
	site.call("_process", 5.0)
	_expect_clock(site, 0, "unguarded", 7.0, false, true)
	_expect(label.text == "You need 4:53\nNo guard · drain", "five unguarded seconds drain five held seconds")
	_expect(details.text == "You · no guard\nBring a fighter", "inspector explains how to restore the guard")
	_expect(int(site.get("owning_player")) == 0 and is_equal_approx(float(site.get("capture_progress")), 1.0) and ResourceManager.get_resource(0, "gold") == gold_before + 10, "leaving preserves ownership/capture and normal gold income")
	_expect("Uncontested control pays gold." in button.tooltip_text, "inspection states the unchanged income rule")
	_expect("Scoring opens at 12:00. Keep a fighter inside and enemies out for 5:00 to win. An unguarded or contested site drains progress, increasing the time needed. Losing the site resets it." in button.tooltip_text, "inspection describes the Standard clock and drain")
	friendly.position = site.global_position
	site.call("_process", 0.2)
	_expect_clock(site, 0, "holding", 7.2, true, false)
	_expect(label.text == "You win in 4:53\nKeep a fighter", "returning fighter resumes scoring on the next census")
	var hint := {"context": "sacred", "text": "Control unchanged"}
	_expect(str(_match_scene.call("_timed_hint_text", hint)) == "Destroy the enemy Town Center to win. Late on, a fighter held in the Sacred ring can also win.", "Standard guide describes guarded clock")
	# Copy-only fixture: inspect both latched rules without initializing a second match.
	var original_mode: int = GameManager.get_match_mode()
	GameManager.set("_match_mode", SkirmishData.MatchMode.QUICK_CONTROL)
	_expect(str(_match_scene.call("_timed_hint_text", hint)) == "Control unchanged", "Control guide copy remains unchanged")
	GameManager.set("_match_mode", original_mode)
	enemy.position = site.global_position + Vector2(10, 0)
	site.call("_process", 0.5)
	_expect_clock(site, 0, "contested", 7.2, false, true)
	_expect(label.text == "You need 4:53\nContested · drain", "contest immediately identifies the drain")
	_expect(selection.selected == [site] and details.text == "Contested\nClear enemies", "selected inspector follows contest without being cleared")
	# Entry changes phase. A full second spent contested then costs one second.
	site.call("_process", 1.0)
	_expect_clock(site, 0, "contested", 6.2, false, true)
	_expect(label.text == "You need 4:54\nContested · drain", "contested time runs the countdown backwards")
	enemy.position = site.global_position + Vector2(500, 0)
	site.call("_process", 0.2)  # Reclaim the uncontested ring.
	site.call("_process", 0.2)  # Complete the full claim.
	_expect_clock(site, 0, "holding", 6.2, false, false)
	site.call("_process", 5.0)
	_expect_clock(site, 0, "holding", 11.2, true, false)
	_expect(label.text == "You win in 4:49\nKeep a fighter", "same-owner recovery adds five seconds to the retained progress")

	# Opponent takeover earns its own full hold instead of inheriting the clock.
	_match_scene.set("_sacred_site_victory_notified", true)
	enemy.position = site.global_position + Vector2(10, 0)
	site.call("_process", 0.2)
	_expect_clock(site, 0, "contested", 11.2, false, true)
	friendly.position = site.global_position + Vector2(500, 0)
	site.call("_process", 30.0)
	_expect_clock(site, 1, "capturing", 0.0, false, false)
	_expect(site.get("capture_progress") == 0.0, "overturning the previous claim leaves a full capture to earn")
	site.call("_process", 30.0)
	_expect_clock(site, 1, "holding", 0.0, false, false)
	_expect(label.text == "Rival needs 5:00\nEnter to contest", "opponent ownership uses a new hold clock")
	_expect(not bool(_match_scene.get("_sacred_site_victory_notified")), "takeover clears the previous owner’s final-minute warning")
	site.call("_process", 2.0)
	_expect_clock(site, 1, "holding", 2.0, true, false)
	_expect(not bool(_match_scene.get("_sacred_site_victory_notified")), "the new owner has no premature final-minute warning")
	_expect(label.text == "Rival wins in 4:58\nEnter to contest", "rival advances only on its own guard time")
	_expect(details.text == "Enemy · 4:58\nEnter to contest", "enemy site inspection explains how to interrupt victory")
	friendly.position = site.global_position
	enemy.position = site.global_position + Vector2(500, 0)
	site.call("_process", 0.5)
	_expect_clock(site, 1, "neutralizing", 1.5, false, true)
	_expect(details.text == "Disrupted\nStay in ring", "inspector identifies the interrupted enemy hold")
	_expect(label.text == "Rival needs 4:59\nLosing site · drain", "an attacker drains the undefended rival clock")
	# After retreat, the partial claim remains but only a guard can resume scoring.
	friendly.position = site.global_position + Vector2(500, 0)
	site.call("_process", 1.0)
	_expect_clock(site, 1, "unguarded", 0.5, false, true)
	_expect(label.text == "Rival needs 5:00\nNo guard · drain", "attacker retreat leaves an unguarded rival clock draining")
	enemy.position = site.global_position
	site.call("_process", 1.0)
	_expect_clock(site, 1, "holding", 1.5, true, false)
	_expect(is_equal_approx(float(site.get("capture_progress")), 59.0 / 60.0), "guard resumes scoring without refilling the partial claim")
	_expect(label.text == "Rival wins in 4:59\nEnter to contest", "returning enemy guard resumes the remaining clock")
	enemy.position = site.global_position + Vector2(500, 0)
	friendly.position = site.global_position
	site.call("_process", 30.0)
	_expect_clock(site, -1, "neutral", 0.0, false, false)
	_expect(site.get("capture_progress") == 0.0 and label.text == "Neutral\nTap to view" and panel.visible, "neutralization clears the claim and preserves the locator")

	friendly.free()
	enemy.free()
	selection.call("_clear_selection")
	site.set("state", 2)
	site.set("owning_player", 1)
	site.set("capture_progress", 1.0)
	site.set("victory_timer", 2.0)
	_match_scene.call("_refresh_sacred_site_status")
	var fog: FogManager = map.get("fog_of_war") as FogManager
	var site_tile: Vector2i = map.call("world_to_tile", site.global_position)
	var fog_before: int = int(fog.fog_grid[site_tile.y][site_tile.x])
	_expect(fog_before == MapData.FogState.UNEXPLORED, "seeded objective starts behind fog")
	selection.call("_add_to_selection", site)
	_expect(selection.selected.is_empty(), "enemy-held site behind fog cannot be inspected")
	var worker: UnitBase = (_match_scene.get("_player_units") as Array)[0][0] as UnitBase
	selection.call("_add_to_selection", worker)
	var before_selection: Array[Node2D] = selection.selected.duplicate()
	button.emit_signal("pressed")
	_expect((map.get("camera") as Camera2D).position.distance_to(site.global_position) < 0.1, "locator focuses the objective")
	_expect(selection.selected == before_selection, "locator preserves units for a follow-up order")
	_expect(int(fog.fog_grid[site_tile.y][site_tile.x]) == fog_before, "locator does not reveal objective terrain")
	# Reveal only for command routing: tapping an enemy-owned site should move
	# troops, never issue an ineffective damage command against a neutral object.
	fog.fog_grid[site_tile.y][site_tile.x] = MapData.FogState.VISIBLE
	var moves: Array[Vector2i] = []
	var attacks: Array[Node2D] = []
	selection.move_command.connect(func(tile: Vector2i) -> void: moves.append(tile))
	selection.attack_command.connect(func(target: Node2D) -> void: attacks.append(target))
	selection.call("_handle_tap", selection.call("_world_to_screen", site.global_position), true)
	_expect(moves == [site_tile] and attacks.is_empty(), "touch on Sacred Site orders units into its ring")
	var actions: Array = selection.call("_build_touch_context_actions", site, null)
	_expect(actions.size() == 1 and int(actions[0]["id"]) == SelectionManager.TouchContextAction.MOVE, "Sacred context action offers movement instead of attack")
	selection.call("_clear_selection")
	selection.call("_handle_tap", selection.call("_world_to_screen", site.global_position), true)
	_expect(selection.selected == [site] and hud.get("_selection_kind") == "sacred", "touch without troops opens the visible site inspector")
	await _check_phone_status_layout()
	_finish()


func _expect_clock(site: Node2D, owner: int, phase: String, held: float, ticking: bool, draining: bool) -> void:
	var status: Dictionary = site.call("get_status")
	var context := "%s with %.1fs held by player %d" % [phase, held, owner]
	_expect(status.owner == owner and status.phase == phase, context + " has the expected owner and phase")
	_expect(is_equal_approx(float(site.get("victory_timer")), held), context + " has the expected earned time")
	_expect(status.total == 300.0 and is_equal_approx(status.remaining, 300.0 - held), context + " publishes the exact five-minute countdown")
	_expect(status.clock_ticking == ticking and status.draining == draining, context + " publishes the correct scoring direction")


func _participant(position: Vector2, player_id: int) -> Node2D:
	# A real armed unit supplies the Standard guard; no synthetic guard flag.
	var participant := preload("res://scenes/units/infantry.tscn").instantiate() as UnitBase
	participant.player_owner = player_id
	participant.position = position
	root.add_child(participant)
	participant.set_process(false)
	return participant


func _check_phone_status_layout() -> void:
	const UI_SCALE := 1.15
	var logical_size := Vector2(floorf(844.0 / UI_SCALE), floorf(390.0 / UI_SCALE))
	var safe_area := Rect2(Vector2(44.0 / UI_SCALE, 0), logical_size - Vector2(88.0 / UI_SCALE, 18.0 / UI_SCALE))
	var phone := SubViewport.new()
	phone.size = Vector2i(logical_size)
	root.add_child(phone)
	var hud: CanvasLayer = load("res://scenes/ui/hud.tscn").instantiate()
	phone.add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame
	for guided: bool in [false, true]:
		hud.call("set_progression_hint", "Guide · capture the site" if guided else "", false)
		for phase: String in ["neutral", "capturing", "holding", "unguarded", "contested", "neutralizing"]:
			hud.call("update_sacred_site_status", {"phase": phase, "owner": 1, "remaining": 532.1, "total": 600.0, "capture_progress": 0.42})
			hud.call("apply_mobile_layout", logical_size, safe_area)
			await get_tree().process_frame
			await get_tree().process_frame
			var button: Button = hud.get("_sacred_site_button") as Button
			var panel: PanelContainer = hud.get("_sacred_site_panel") as PanelContainer
			var label: Label = hud.get("_sacred_site_label") as Label
			_expect(button.size.y * UI_SCALE >= 48.0, "%s phone status retains a 48px touch target" % phase)
			_expect(safe_area.encloses(panel.get_global_rect()), "%s phone status stays inside notched safe bounds" % phase)
			var font: Font = label.get_theme_font("font")
			for line: String in label.text.split("\n"):
				_expect(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x <= button.size.x - 8.0, "%s phone status text fits its button" % phase)
			var notifications: Control = hud.get("_notification_container") as Control
			_expect(not panel.get_global_rect().intersects(notifications.get_global_rect(), true), "%s phone status avoids the notification lane" % phase)
	phone.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("[FAIL] sacred_site_mobile: " + message)


func _finish() -> void:
	get_tree().paused = false
	if is_instance_valid(_match_scene):
		_match_scene.free()
	get_tree().current_scene = null
	if _failures.is_empty():
		print("[PASS] sacred_site_mobile: locator, capture radius, guard and drain clocks, inspector updates, fog rules, and touch orders")
	get_tree().quit(0 if _failures.is_empty() else 1)
