extends Node
## Trade Posts and Traders are not for sale. Those in an old save load and work
## until they die.
const STATE = preload("res://scripts/main/solo_match_state.gd")
const NETWORK = preload("res://scripts/network/network_match.gd")
var checks: int = 0
var failures: Array[String] = []
var main: Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures.append(label)

func _wait_main() -> bool:
	main = null
	for frame: int in 900:
		await get_tree().process_frame
		var scene: Node = get_tree().current_scene
		if scene != null and scene.get("_building_placement") != null:
			main = scene
			main.process_mode = Node.PROCESS_MODE_DISABLED
			return true
	check(false, "Main initialized within bounded frames")
	return false

func _post() -> BuildingBase:
	for building: BuildingBase in main._player_buildings[0]:
		if building.building_type == BuildingData.BuildingType.TRADE_POST: return building
	return null

func _traders() -> Array[Trader]:
	var result: Array[Trader] = []
	for unit: UnitBase in main._player_units[0]:
		if unit is Trader: result.append(unit)
	return result

func _run() -> void:
	# Keep the fixture alive while the real scene lifecycle replaces Main.
	get_tree().current_scene = null
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	SoloSave.discard_save("old_trade_post")
	GameManager.selected_map_seed = 424242
	GameManager.selected_map_archetype = 0
	GameManager.selected_population_limit = 100
	GameManager.guided_opening_enabled = false
	get_tree().change_scene_to_file("res://scenes/main/main.tscn")
	if not await _wait_main():
		await _finish()
		return
	check(not NetworkSession.is_network_match(), "fixture uses the real solo runtime")
	await _nobody_buys_one()
	var post: BuildingBase = _give_the_town_of_an_old_save()
	var queue: ProductionQueue = post.get_production_queue()
	var bank: Dictionary = ResourceManager.get_all_resources(0)
	check(SoloSave.save_current("old_trade_post") and SoloSave.resume_match(), "the save is written and resumed")
	if not await _wait_main():
		await _finish()
		return
	post = _post()
	check(post != null and post.state == BuildingBase.State.ACTIVE, "the Trade Post stands")
	check(_traders().size() == 1 and ResourceManager.get_all_resources(0) == bank, "its Trader and the bank are unchanged")
	if post == null or _traders().is_empty():
		await _finish()
		return
	queue = post.get_production_queue()
	check(queue.queue == [UnitData.UnitType.TRADER] and is_equal_approx(queue.current_progress, 7.0), "the Trader that was paid for is still on his way")
	_nobody_trains_one(post)
	queue.cancel_unit(0)
	bank.wood += 60
	bank.gold += 40
	check(ResourceManager.get_all_resources(0) == bank, "a paid Trader taken back pays all of it")
	_trader_earns(_traders()[0], post)
	# A save from before the post had a queue at all.
	var legacy: Dictionary = STATE.new().capture(main)
	for record: Dictionary in legacy.actors:
		if record.kind == "building" and int(record.type) == BuildingData.BuildingType.TRADE_POST: record.erase("queue")
	check(STATE.validate(legacy).is_empty(), "a Trade Post without a queue is a valid save")
	_traders()[0].take_damage(1000)
	post.take_damage(post.max_hp + 1)
	check(post.state == BuildingBase.State.DESTROYED and _traders().all(func(unit: Trader) -> bool: return unit.current_state == UnitBase.State.DEAD), "both can be lost")
	await _finish()


func _nobody_buys_one() -> void:
	const POST := BuildingData.BuildingType.TRADE_POST
	ResourceManager.initialize_player(0, {"food": 2000, "wood": 2000, "gold": 2000})
	check(GameManager.try_advance_age(0), "the second age")
	check(not BuildingData.is_for_sale(POST) and POST not in BuildingData.get_buildings_for_age(3), "the list of buildings leaves it out")
	check(BuildBar.CARDS.all(func(line: Array) -> bool: return line.all(func(entry: Array) -> bool: return entry[2] != POST)), "no Build card sells it")
	for type: int in BuildingData.BUILDINGS:
		check(UnitData.UnitType.TRADER not in BuildingData.BUILDINGS[type]["can_train"], "nobody trains Traders: %d" % type)
	var center: Vector2i = main.game_map.map_generator.get_expansion_pocket_centers()[0]
	var place: Vector2 = main.game_map.tile_to_world(center)
	check(not main._building_placement.revalidate_confirmation(POST, place, 0), "no ground takes one")
	var bank: Dictionary = ResourceManager.get_all_resources(0)
	var count: int = main._player_buildings[0].size()
	var server: Node = _authority()
	var reason: String = server.execute_command(0, {"command": "place", "type": POST, "position": [place.x, place.y], "ids": []})
	check(reason == "Trade Posts can no longer be built", "an online order says why not: " + reason)
	check(main._player_buildings[0].size() == count and ResourceManager.get_all_resources(0) == bank, "and nothing is built or paid")
	_end_authority(server)


## What an old save holds: a post that lists Traders, one on the road and one paid for.
func _give_the_town_of_an_old_save() -> BuildingBase:
	var center: Vector2i = main.game_map.map_generator.get_expansion_pocket_centers()[0]
	var post: BuildingBase = main._spawn_building(BuildingData.BuildingType.TRADE_POST, 0, center)
	post.complete_instantly()
	main._spawn_building(BuildingData.BuildingType.HOUSE, 0, center + Vector2i(0, 6)).complete_instantly()
	post.trainable_units = [UnitData.UnitType.TRADER]
	var trader: Trader = main._spawn_unit(UnitData.UnitType.TRADER, 0, main.game_map.tile_to_world(center + Vector2i(-1, 1)))
	check(trader.command_trade(post), "the Trader has a road")
	check(post.get_production_queue().enqueue_unit(UnitData.UnitType.TRADER), "a second one is paid for")
	main._advance_production_queues(7.0)
	return post


func _nobody_trains_one(post: BuildingBase) -> void:
	var bank: Dictionary = ResourceManager.get_all_resources(0)
	var queue: ProductionQueue = post.get_production_queue()
	check(post.trainable_units.is_empty() and not queue.enqueue_unit(UnitData.UnitType.TRADER), "the old post trains nobody new")
	var server: Node = _authority()
	server._register_server_entities()
	var order: Dictionary = {"command": "train", "target": NetworkSession.entity_id(post), "type": UnitData.UnitType.TRADER}
	check(not server.execute_command(0, order).is_empty(), "nor for an online order")
	_end_authority(server)
	check(queue.queue.size() == 1 and ResourceManager.get_all_resources(0) == bank, "nothing was added or paid")


func _trader_earns(trader: Trader, post: BuildingBase) -> void:
	var gold: int = ResourceManager.get_resource(0, "gold")
	check(trader.trade_route_active and trader.trade_post == post, "he knows his road")
	for tick: int in 4800:
		trader._process(0.05)
		if trader.delivered_gold > 0: break
	check(trader.delivered_gold > 0 and ResourceManager.get_resource(0, "gold") == gold + trader.delivered_gold, "he brings gold home")


func _authority() -> Node:
	GameManager.current_state = GameManager.GameState.PLAYING
	NetworkSession.set_process(false)
	NetworkSession.set_physics_process(false)
	NetworkSession.online = true
	NetworkSession.server_mode = true
	var server: Node = NETWORK.new()
	main.add_child(server)
	server.main = main
	server.game_map = main.game_map
	server.set_process(false)
	return server


func _end_authority(server: Node) -> void:
	server.free()
	NetworkSession.online = false
	NetworkSession.server_mode = false


func _finish() -> void:
	print(JSON.stringify({"test": "old_trade_post", "checks": checks, "failures": failures, "scope": "real Main scenes and native save/resume, authority commands without sockets"}))
	if is_instance_valid(main): main.queue_free()
	get_tree().paused = false
	await get_tree().process_frame
	get_tree().quit(0 if failures.is_empty() else 1)
