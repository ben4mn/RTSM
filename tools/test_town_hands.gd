extends "res://tools/deck_fixture.gd"
## Who is taken from his work and where a Camp goes: a builder comes from the
## largest job and goes back to it, a Camp serves the lowest stock, an enemy
## who runs away stops nobody, and the shrines lie on known ground.

const B := BuildingData.BuildingType
const T := UnitData.UnitType


func _init() -> void:
	case_name = "town_hands"


func run_cases() -> void:
	_known_shrines()
	await _builder()
	_running_enemy()
	_camp()


func _known_shrines() -> void:
	for shrine: Node2D in map.shrines:
		var hidden: int = 0
		for x: int in range(-420, 421, 60):
			for y: int in range(-320, 321, 40):
				var tile: Vector2i = map.world_to_tile(shrine.global_position + Vector2(x, y))
				if Rect2i(0, 0, MapData.MAP_WIDTH, MapData.MAP_HEIGHT).has_point(tile) and not map.fog_of_war.is_explored(tile):
					hidden += 1
		expect(hidden == 0, "%d places around a shrine are dark" % hidden)
		expect(not map.is_tile_visible_to_player(map.world_to_tile(shrine.global_position)), "one sees what happens there")
	expect(NoticeRules.sort("Shrine: +100 gold")["icon"] == "gold" and NoticeRules.sort("South shrine full. Send a soldier: 100 food")["icon"] == "food", "the notice shows another stock than it names")


func _work(kind: String, workers: Array) -> void:
	for worker: Villager in workers:
		expect(worker.command_gather(map.get_nearest_reachable_resource_node(kind, worker.global_position, 0, {}, worker)), "no %s" % kind)


func _builder() -> void:
	TouchEconomy.of(main).set_process(false)
	while own_villagers().size() < 9:
		spawn(T.VILLAGER, 0, Vector2i(5, 5))
	await look_at_place(tc.global_position)
	var all: Array = own_villagers()
	_work("gold", all.slice(0, 2))
	_work("wood", all.slice(2, 4))
	_work("food", all.slice(4))
	await step(0.5)
	var orders: BuildOrders = main.deck_orders.handlers[&"build"]
	var tile: Vector2i = orders.sites.near_home(B.BARRACKS)
	# Who digs gold stands at the very place.
	for worker: Villager in all.slice(0, 2):
		worker.global_position = map.tile_to_world(tile) + Vector2(0, 40)
	expect(orders.build_near_home(B.BARRACKS), "no Barracks: %s" % line())
	var builders: Array = all.filter(func(worker: Villager) -> bool: return worker.has_active_build_order())
	expect(builders.size() == 1 and all.find(builders[0]) >= 4, "the builder comes from the largest job: %s" % [builders.map(func(worker: Villager) -> int: return all.find(worker))])
	if builders.is_empty():
		return
	var site: BuildingBase = builders[0].build_target
	expect(await step_until(func() -> bool: return builders[0].global_position.distance_to(site.global_position) < 200.0, 60.0), "he never gets there")
	site.complete_instantly()
	await step(2.0)
	expect(builders[0].get_economy_task() == "food", "he goes back to his old job, not to '%s'" % builders[0].get_economy_task())
	# He comes home with a full load, and his sheep is eaten meanwhile.
	var gone := Node2D.new()
	builders[0].gather_target = gone
	builders[0].carried_amount = builders[0].carry_capacity
	gone.free()
	expect(orders._free_villagers().any(func(group: Array) -> bool: return builders[0] in group), "a villager whose sheep is gone counts no more")


func _running_enemy() -> void:
	var finder: WorkFinder = TouchEconomy.of(main).finder
	var tile := Vector2(tc_tile() + Vector2i(4, 4))
	var enemy: UnitBase = place(T.INFANTRY, 1, map.tile_to_world(Vector2i(tile)))
	enemy.set_process(false)
	main._update_fog_of_war()
	var scares := func() -> bool:
		finder.dangers(0, true)
		return finder.is_dangerous(0, tile)
	expect(scares.call() and Garrison.is_base_threatened(main, 0), "a Warrior beside the food is a danger")
	enemy.command_move(map.tile_to_world(tc_tile() + Vector2i(30, 0)))
	expect(scares.call(), "on the march he is one too")
	enemy.hp = 3.0
	expect(not scares.call() and not Garrison.is_base_threatened(main, 0), "nearly dead and on his way out he stops nobody")
	enemy.command_attack_move(tc.global_position)
	expect(scares.call(), "one who comes to fight is a danger, however weak")
	remove([enemy])


func _camp() -> void:
	var sites: BuildSites = (main.deck_orders.handlers[&"build"] as BuildOrders).sites
	for worker: Villager in own_villagers():
		worker.command_stop()
	var finder: WorkFinder = TouchEconomy.of(main).finder
	# Wood is the lowest, but the Town Center serves all trees in sight, and the
	# nearest berries too as long as there are any.
	for stocks: Array in [["gold", {"food": 200, "wood": 150, "gold": 300}], ["gold", {"food": 900, "wood": 900, "gold": 0}], ["food", {"food": 200, "wood": 150, "gold": 300}]]:
		if stocks[0] == "food":
			for place: Dictionary in finder.known(0, "food"):
				if place["what"] == "plant" and place["haul"] < BuildSites.NEW_CAMP_WALK:
					map.resource_nodes[Vector2i(place["tile"])].remaining = 0
			finder.forget()
		ResourceManager._player_resources[0] = stocks[1].duplicate()
		var plan: Dictionary = sites.camp_plan()
		expect(plan.get("resource", "") == stocks[0], "with %s a Camp is for %s, not %s" % [stocks[1], stocks[0], plan.get("resource", "")])
