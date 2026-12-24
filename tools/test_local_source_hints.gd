extends "res://tools/garrison_fixture.gd"
## What the stocks of the deck know about a patch that runs out: only what
## the player saw himself, and never a place he has not found yet.

var _hints: EconomyHints


func run_cases() -> void:
	case_name = "local_source_hints"
	await step(0.3)
	_hints = EconomyHints.of(main)
	var economy := TouchEconomy.of(main)
	var fog: FogManager = map.fog_of_war
	fog.reveal_all()
	map.selection_mgr.deselect_all()
	var workers := own_villagers()
	for worker: Villager in workers:
		worker.command_stop()
	economy._jobs.clear()
	var bank := ResourceManager.get_all_resources(0)
	var mine := map.get_nearest_resource_node("gold", tc.global_position, 0, workers[0]) as ResourceNode
	expect(mine != null, "local mine exists")
	if mine == null:
		return
	var local: Array[ResourceNode] = _around(mine, "gold")
	for node: ResourceNode in local:
		node.remaining = 400
	map.update_resource_visibility_for_player(0)
	for i: int in 3:
		expect(workers[i].command_gather(mine), "start miner %d" % i)
	economy._remember_jobs()
	expect(not _hints.assess("gold").running_out, "a rich mine runs out")
	for node: ResourceNode in local:
		node.remaining = 10 if node == mine else 1
	var facts: Dictionary = _hints.assess("gold")
	expect(facts.running_out and not facts.ran_out and facts.workers == 3, "three miners on a poor mine: %s" % facts)
	expect(facts.next is ResourceNode and facts.next not in local, "the next mine is one of the old ones")
	expect(_hints.needs_camp_near(facts.next.global_position), "a far mine needs no Camp")
	# Idle miners count until they are picked by hand.
	for i: int in 2:
		workers[i].command_stop()
	facts = _hints.assess("gold")
	expect(facts.ran_out and facts.stranded.size() == 2, "two stranded miners: %s" % [facts.stranded])
	map.selection_mgr.select_single(workers[0])
	facts = _hints.assess("gold")
	expect(facts.stranded.size() == 1 and facts.stranded[0].worker == workers[1], "the picked miner still counts as stranded")

	var observed := int(facts.local)
	fog.set_debug_tile_state(mine.tile_position, MapData.FogState.EXPLORED)
	mine.remaining = 0
	expect(_hints.assess("gold").local == observed, "hidden depletion changes what the player knows")
	fog.set_debug_tile_state(mine.tile_position, MapData.FogState.VISIBLE)
	expect(_hints.assess("gold").local == observed - 10, "current sight does not reveal depletion")
	# A mine seen once and dark again is still a place to go, an unknown one is not.
	var next: ResourceNode = _hints.assess("gold").next
	fog.set_debug_tile_state(next.tile_position, MapData.FogState.EXPLORED)
	expect(_hints.assess("gold").next == next, "a remembered mine is forgotten")
	for node: ResourceNode in _hints._resource_nodes("gold"):
		if node not in local:
			fog.set_debug_tile_state(node.tile_position, MapData.FogState.UNEXPLORED)
	expect(_hints.assess("gold").next == null, "a mine nobody has found is offered")
	expect(ResourceManager.get_all_resources(0) == bank, "looking spends something")


func _around(center: ResourceNode, kind: String) -> Array[ResourceNode]:
	return _hints._resource_nodes(kind).filter(func(node: ResourceNode) -> bool:
		return node.global_position.distance_to(center.global_position) <= EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH)
