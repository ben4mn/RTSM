extends "res://tools/garrison_fixture.gd"
## Site shortages with a healthy bank, changing idle crews and stale taps.

var _hints: EconomyHints
var _lane: ToastLane


func boot() -> bool:
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_size = get_window().size
	return await super.boot()


## These notices belong to the old interface; the deck marks the stock itself.
func boot() -> bool:
	ProjectSettings.set_setting(HudDeck.SETTING, false)
	return await super()


func run_cases() -> void:
	case_name = "local_source_hints"
	await step(0.3)
	_hints = EconomyHints.of(main)
	_lane = main.hud._notification_container
	var economy := TouchEconomy.of(main)
	var fog: FogManager = map.fog_of_war
	fog.reveal_all()
	map.selection_mgr.deselect_all()
	var workers := own_villagers()
	for worker: Villager in workers:
		worker.command_stop()
	economy._jobs.clear()
	ResourceManager._player_resources[0] = {"gold": 152, "wood": 605, "food": 400}
	var bank := ResourceManager.get_all_resources(0)
	_lane.clear()
	_lane.set_hints_held(false)
	var mine := map.get_nearest_resource_node("gold", tc.global_position, 0, workers[0]) as ResourceNode
	expect(mine != null, "local mine exists")
	if mine == null:
		return
	var local: Array[ResourceNode] = []
	for node: ResourceNode in _hints._resource_nodes("gold"):
		if node.global_position.distance_to(mine.global_position) <= EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH:
			local.append(node)
			node.remaining = 10 if node == mine else 1
	map.update_resource_visibility_for_player(0)
	for i: int in 3:
		expect(workers[i].command_gather(mine), "start miner %d" % i)
	economy._remember_jobs()
	_hints.refresh()
	_check_line("Gold mine low · Tap to view next mine")
	if _lane.visible_count() == 0:
		return
	var view: Callable = _lane._live_pills()[0].get_meta("toast_entry").action
	expect(view.is_valid(), "the view offer is actionable")
	if not view.is_valid():
		return
	for i: int in 2:
		workers[i].command_stop()
	_hints.refresh()
	_check_line("Gold mine low · Send 2 idle to next mine")
	expect(not view.call() and not main._placement_active, "the old view offer cannot send a crew")
	_lane.set_hints_held(true)
	map.selection_mgr.select_single(workers[0])
	_hints.refresh()
	expect(_lane.is_hint_waiting("Gold mine low · Send 1 idle to next mine"), "exclude the selected miner while the offer waits")
	# Selecting our first unit also queues the one-time movement tutorial.
	# Retire just that hint so the replacement must survive the held lane.
	_lane.dismiss(main.hud.MOVEMENT_CONTROLS_HINT)
	_lane.set_hints_held(false)
	_check_line("Gold mine low · Send 1 idle to next mine")
	if _lane.visible_count() == 0:
		return
	var send: Callable = _lane._live_pills()[0].get_meta("toast_entry").action
	expect(send.is_valid(), "the send offer is actionable")
	if not send.is_valid():
		return
	map.selection_mgr.select_single(workers[1])
	expect(not send.call(), "a different idle worker cannot inherit an old tap")
	expect(workers[0].current_state == UnitBase.State.IDLE and workers[1].current_state == UnitBase.State.IDLE, "a stale tap gives no orders")
	expect(ResourceManager.get_all_resources(0) == bank, "warnings never spend the bank")

	var observed := int(_hints.assess("gold").local)
	fog.set_debug_tile_state(mine.tile_position, MapData.FogState.EXPLORED)
	mine.remaining = 0
	expect(_hints.assess("gold").local == observed, "hidden depletion does not change the observed local supply")
	fog.set_debug_tile_state(mine.tile_position, MapData.FogState.VISIBLE)
	expect(_hints.assess("gold").local == observed - 10, "current sight reveals depletion")
	for node: ResourceNode in _hints._resource_nodes("gold"):
		if node in local:
			node.remaining = 0
		else:
			fog.set_debug_tile_state(node.tile_position, MapData.FogState.UNEXPLORED)
	_lane.clear()
	_hints._running_out_msec.clear()
	_hints.refresh()
	_check_line("Gold mine empty · 1 idle · Scout for gold")
	expect(_hints.assess("gold").next == null, "undiscovered mines never become destinations")

	for worker: Villager in workers:
		worker.command_stop()
	economy._jobs.clear()
	map.selection_mgr.deselect_all()
	var tree := map.get_nearest_resource_node("wood", tc.global_position, 0, workers[0]) as ResourceNode
	expect(tree != null and workers[0].command_gather(tree), "start a woodcutter")
	if tree == null:
		return
	for node: ResourceNode in _hints._resource_nodes("wood"):
		if node.global_position.distance_to(tree.global_position) <= EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH:
			node.remaining = 1
	_hints.refresh()
	_check_line("Few trees left · Tap to view next grove")
	expect(ResourceManager.get_all_resources(0) == bank, "the bank still holds 605 wood")


func _check_line(expected: String) -> void:
	expect(_lane.is_showing(expected), "expected %s, saw %s" % [expected, _lane.current_text()])
	if _lane.visible_count() > 0:
		var label := _lane._live_pills()[0].get_child(0) as Label
		expect(label.autowrap_mode == TextServer.AUTOWRAP_OFF, "one line at 667px: " + expected)
