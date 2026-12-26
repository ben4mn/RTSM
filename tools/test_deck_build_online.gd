extends "res://tools/deck_fixture.gd"
## Building online: the packets the deck sends through a real socket are run
## by the server's own code. The map shows a new site only after that.

const NETWORK := preload("res://scripts/network/network_match.gd")
const B := BuildingData.BuildingType

var _orders: BuildOrders
var _server: Node
var _far: WebSocketPeer
var _answers: Array[String] = []


func run_cases() -> void:
	case_name = "deck_build_online"
	await resize(Vector2i(844, 390))
	await step(1.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 3
	_server = NETWORK.new()
	main.add_child(_server)
	_server.set_process(false)
	_server.set_physics_process(false)
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.server_mode = true
	_server.setup(main)
	_server._register_server_entities()
	NetworkSession.server_mode = false
	NetworkSession.state = "playing"
	await _connect()
	expect(NetworkSession._socket.get_ready_state() == WebSocketPeer.STATE_OPEN, "no connection for the test")
	await _taps()
	await _there_instead()
	await _camp_to_served_trees()
	await _boar()
	await _by_hand()
	await _camp()
	await _upgrade()
	await _one_more()
	NetworkSession._socket.close()
	NetworkSession._socket = null
	NetworkSession.state = "offline"
	NetworkSession.online = false


## Only the server's units move, so time runs with the network off.
func step(seconds: float) -> void:
	var was: bool = NetworkSession.online
	NetworkSession.online = false
	await super(seconds)
	NetworkSession.online = was


func _connect() -> void:
	var listener := TCPServer.new()
	var port: int = 0
	for candidate: int in range(47211, 47311):
		if listener.listen(candidate, "127.0.0.1") == OK:
			port = candidate
			break
	var near := WebSocketPeer.new()
	near.connect_to_url("ws://127.0.0.1:%d" % port)
	NetworkSession._socket = near
	for turn: int in 600:
		near.poll()
		if _far == null and listener.is_connection_available():
			_far = WebSocketPeer.new()
			_far.accept_stream(listener.take_connection())
		if _far != null:
			_far.poll()
		if near.get_ready_state() == WebSocketPeer.STATE_OPEN:
			break
		await get_tree().process_frame
	listener.stop()


## Runs what arrived as the server would; the number of packets. Buildings that
## get ready send their meeting place too: those are not counted.
func _serve() -> int:
	for turn: int in 6:
		NetworkSession._socket.poll()
		_far.poll()
		await get_tree().process_frame
	var count: int = 0
	NetworkSession.server_mode = true
	while _far.get_available_packet_count() > 0:
		var packet: Dictionary = JSON.parse_string(_far.get_packet().get_string_from_utf8())
		var answer: String = _server.execute_command(0, packet)
		if not str(packet.get("type", packet.get("command", ""))).contains("rally"):
			count += 1
			_answers.append(answer)
	_server._register_server_entities()
	NetworkSession.server_mode = false
	return count


func _count() -> int:
	return main._player_buildings[0].size()


func _all_accepted(what: String) -> void:
	expect(_answers.all(func(answer: String) -> bool: return answer.is_empty()), "%s: the server says %s" % [what, _answers])
	_answers.clear()


func _taps() -> void:
	deck.open_bar(&"build")
	await wait(0.25)
	var before: int = _count()
	# Two Houses before the server has answered must not ask for one place.
	tap(&"build:house")
	tap(&"build:house")
	tap(&"build:barracks")
	expect(_count() == before, "a client may not build by itself")
	expect(await _serve() == 3, "three taps did not send three orders")
	_all_accepted("three taps")
	expect(_count() == before + 3, "%d of 3 sites" % (_count() - before))
	expect(deck.undo.size() == 0, "the server cannot take a site back, so Undo must not show")
	var builders: Dictionary = {}
	for worker: Villager in own_villagers():
		if worker.build_target != null:
			builders[worker.build_target] = true
	expect(builders.size() == 3, "%d sites have a builder" % builders.size())
	for building: BuildingBase in main._player_buildings[0]:
		if building.state == BuildingBase.State.CONSTRUCTING:
			building.complete_instantly()
	await step(0.5)


## The next tap moves it, before the map shows the site and after.
func _there_instead() -> void:
	await wait(0.8)
	await look_at_place(tc.global_position)
	var before: int = _count()
	var wood: int = ResourceManager.get_resource(0, "wood")
	tap(&"build:house")
	await wait(0.1)
	_orders.fresh.offer = {}  # The gold square takes taps beside it, see test_neighbours.
	for shown: bool in [false, true]:
		var spot: Vector2 = _house_ground()
		var wished: Vector2i = _orders.sites.tile_around(B.HOUSE, world_of(spot))
		tap_at(spot)
		expect(line() == "House moves there.", "online the move says: %s" % line())
		expect(await _serve() == (1 if shown else 2), "the move was not sent once")
		_all_accepted("a House that moves")
		var site: BuildingBase = main._player_buildings[0].back()
		expect(_count() == before + 1 and site.building_type == B.HOUSE and map.world_to_tile(site.global_position) == wished, "%d Houses, the last at %s, not at %s" % [_count() - before, map.world_to_tile(site.global_position), wished])
		expect(own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site).size() == 1, "nobody builds the House that moved")
		await wait(0.8)
	expect(wood - ResourceManager.get_resource(0, "wood") <= int(BuildingData.get_building_cost(B.HOUSE, 0)["wood"]), "the House was paid more than once")
	# Somebody else's site, or none, moves nothing.
	expect(_server.execute_command(1, {"command": "move_site", "type": B.HOUSE, "from": [1, 1], "position": [0.0, 0.0], "ids": []}) != "", "the server moves what is not there")
	main._player_buildings[0].back().complete_instantly()
	await step(0.5)


## With soldiers in the hand, and with the row open: they are let go, and a tap on
## trees the Town Center serves moves the Camp, before the map shows it and after.
func _camp_to_served_trees() -> void:
	give(2000)
	var men: Array[Node2D] = []
	for index: int in 3:
		men.append(spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(6, 6), index))
	map.selection_mgr.select_many(men)
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.8)
	var before: int = _count()
	_orders._plan_until = 0
	main.deck_orders.refresh()
	expect(_orders._plan.get("kind") == "move" and _orders._plan["crew"].is_empty(), "the test needs a Camp nobody works at yet: %s" % _orders._plan)
	tap(&"build:camp")
	expect("camp placed" in line(), "online the card does nothing: %s" % line())
	expect(map.selection_mgr.selected.is_empty(), "%d are still in the hand" % map.selection_mgr.selected.size())
	var trees: Array = []
	for shown: bool in [false, true]:
		trees = map.resource_nodes.values().filter(func(node: Variant) -> bool:
			if not is_instance_valid(node) or node.resource_type != ("wood" if not shown else "gold") or not map.is_tile_visible_to_player(node.tile_position):
				return false
			var spot: Vector2i = _orders.sites.camp_place(node.tile_position)
			return spot != BuildSites.NONE and _orders.fresh._gap(spot, node.tile_position) < _orders.fresh._gap_to(node.tile_position) \
				and _orders.fresh._gap(spot, node.tile_position) < BuildSites._gap(Rect2i(tc_tile(), tc.footprint), Rect2i(node.tile_position, Vector2i.ONE)) \
				and map.selection_mgr._find_under(node.global_position, true, TapRules.Picked.NOTHING, null)["node"] == node)
		expect(not trees.is_empty(), "nothing to tap")
		if trees.is_empty():
			break
		await look_at_place(trees[0].global_position)
		await wait(0.8)
		tap_at(screen_of(trees[0].global_position))
		expect(line().begins_with("Camp moves to the "), "online the Camp stays: %s" % line())
		await _serve()
		_all_accepted("a Camp that moves")
		var site: BuildingBase = main._player_buildings[0].back()
		expect(_count() == before + 1 and site.building_type == B.RESOURCE_CAMP and BuildSites._gap(Rect2i(map.world_to_tile(site.global_position), site.footprint), Rect2i(trees[0].tile_position, Vector2i.ONE)) <= 3, "%d Camps, the last at %s" % [_count() - before, map.world_to_tile(site.global_position)])
	remove(men)
	main._player_buildings[0].back().complete_instantly()
	await step(0.5)
	await look_at_place(tc.global_position)


## Three soldiers go, once: another tap sends nobody after them.
func _boar() -> void:
	var wild: WildlifeDirector = WildlifeDirector.of(map)
	for node: WildlifeNode in wild.get_nodes():
		if node.kind == WildlifeData.BOAR:
			wild._remove(node)
			node.free()
	deck.close_bar()
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return main._is_live_owned_fighter(unit)))
	var boar: WildlifeNode = wild.spawn(900, WildlifeData.BOAR, map.tile_to_world(free_tile(tc_tile() + Vector2i(10, -3))))
	var men: Array = []
	for index: int in 6:
		men.append(spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(6, 4), index))
	await step(0.5)
	await _serve()
	await look_at_place(boar.global_position)
	await wait(0.8)
	tap_at(screen_of(boar.global_position))
	expect(line() == "3 Warriors hunt the boar." and await _serve() == 1, "online: %s" % line())
	_all_accepted("the hunt")
	expect(wild.hunt.after(boar, 0) == 3, "%d hunt" % wild.hunt.after(boar, 0))
	# The guest does not know who hunts.
	var hunters: Array[Dictionary] = wild.hunt._hunters
	wild.hunt._hunters = [] as Array[Dictionary]
	await wait(0.8)
	tap_at(screen_of(boar.global_position))
	expect(line() == "Your soldiers hunt it already." and await _serve() == 0, "a second tap: %s" % line())
	wild.hunt._hunters = hunters
	await step(15.0)
	expect(not boar.is_fighting(), "they do not fell it")
	remove(men)
	deck.open_bar(&"build")
	await wait(0.4)


func _house_ground() -> Vector2:
	var found: Array[Vector2] = []
	for y: int in range(130, 280, 12):
		for x: int in range(200, 640, 12):
			var world: Vector2 = world_of(Vector2(x, y))
			if not deck.owns_point(Vector2(x, y)) and _orders.sites.is_legal(B.HOUSE, _orders.sites.tile_around(B.HOUSE, world)) \
					and map.selection_mgr._get_node_at(world, true) == null and map.selection_mgr._get_resource_at(world, true) == null:
				found.append(Vector2(x, y))
	expect(not found.is_empty(), "no ground for a House")
	return found[_count() * 7 % found.size()] if not found.is_empty() else Vector2.ZERO


func _by_hand() -> void:
	var before: int = _count()
	await wait(BuildOrders.PENDING_MSEC / 1000.0)
	await look_at_place(tc.global_position)
	tap(&"build:watch_tower")
	expect(await _serve() == 1 and _count() == before + 1, "a Tower by itself: %s" % deck.line_shown())
	before = _count()
	deck.undo.clear()
	await wait(BuildOrders.PENDING_MSEC / 1000.0)
	_orders.fresh.forget()
	_orders._light(&"build:watch_tower")  # As when it knows no place itself.
	var spot := Vector2.INF
	for y: int in range(140, 300, 14):
		for x: int in range(160, 600, 14):
			var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * Vector2(x, y)
			if spot == Vector2.INF and _orders.sites.is_legal(B.WATCH_TOWER, _orders.sites.tile_around(B.WATCH_TOWER, world)):
				spot = Vector2(x, y)
	tap_at(spot)
	expect(await _serve() == 1, "the Tower was not sent: %s" % deck.line_shown())
	_all_accepted("a Tower")
	expect(_count() == before + 1, "no Tower")


func _camp() -> void:
	# On the server the crew cuts far from home; its replica looks the same.
	var tree: ResourceNode = null
	for spot: Vector2i in map.resource_nodes:
		var source: ResourceNode = map.resource_nodes[spot] as ResourceNode
		if source != null and source.resource_type == "wood" and (tree == null or (spot - tc_tile() - Vector2i(2, -18)).length_squared() < (tree.tile_position - tc_tile() - Vector2i(2, -18)).length_squared()):
			tree = source
	for worker: Villager in own_villagers():
		worker.command_stop()
		worker.global_position = map.tile_to_world(tree.tile_position + Vector2i(0, 1))
	await step(1.0)
	for worker: Villager in own_villagers():
		worker.command_gather(tree)
	await step(0.5)
	_orders._plan_until = 0
	main.deck_orders.refresh()
	expect(_orders._plan.get("kind") == "beside", "no Camp for the far crew online: %s" % _orders._plan)
	var before: int = _count()
	tap(&"build:camp")
	expect(await _serve() >= 1, "the Camp was not sent: %s" % deck.line_shown())
	_all_accepted("a Camp")
	expect(_count() == before + 1 and main._player_buildings[0].back().building_type == B.RESOURCE_CAMP, "no Camp")
	# Trees out of sight: online the player drags.
	_orders._plan = {"kind": "walk", "crew": own_villagers(), "resource": "wood", "glows": false}
	_orders._held = {}
	_orders._plan_until = Time.get_ticks_msec() + 5000
	deck.say("", 0.0)
	main.deck_orders.refresh()
	expect(deck.line_shown() == "Drag the Camp to the next trees", "online the Camp says: %s" % deck.line_shown())


## Two quick taps are one upgrade: the server neither stops it nor starts two.
## Undo comes when it runs, and really stops it.
func _upgrade() -> void:
	give(2000)
	GameManager.players[0].age = 2
	deck.undo.clear()
	var upgrades: UpgradeOrders = main.deck_orders.handlers[&"upgrades"]
	var smithy: BuildingBase = main._spawn_building(BuildingData.BuildingType.BLACKSMITH, 0, free_tile(tc_tile() + Vector2i(-8, 5)))
	smithy.complete_instantly()
	_server._register_server_entities()
	var food: int = ResourceManager.get_resource(0, "food")
	upgrades.research("forging")
	expect(deck.undo.size() == 0, "Undo shows before the server has answered")
	upgrades.research("forging")
	main._on_research_requested(smithy, "forging")  # Even a second order that arrives.
	await _serve()
	expect(smithy.research_id == "forging", "two taps started and stopped the upgrade: %s" % [_answers])
	_answers.clear()
	upgrades.tick()
	expect(deck.undo.size() == 1, "%d Undo for one upgrade" % deck.undo.size())
	deck.undo.pop()
	await _serve()
	expect(smithy.research_id.is_empty(), "Undo did not stop the upgrade")
	expect(absi(ResourceManager.get_resource(0, "food") - food) < 5, "Undo did not give the food back")
	_answers.clear()
	# Without a connection it says so.
	var socket: WebSocketPeer = NetworkSession._socket
	NetworkSession._socket = null
	upgrades.research("forging")
	NetworkSession._socket = socket
	expect(line() == DeckWords.NOT_SENT, "without a connection it says: %s" % line())
	upgrades.tick()
	expect(deck.undo.size() == 0, "Undo for an order that never left")


## Two taps on a tree before the server has answered are two villagers.
func _one_more() -> void:
	deck.close_bar()
	map.selection_mgr.deselect_all()
	var near: Callable = func(kind: String) -> ResourceNode:
		var all: Array = map.resource_nodes.values().filter(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == kind and node.remaining > 0 and map.is_tile_visible_to_player(node.tile_position))
		all.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_squared_to(tc.global_position) < b.global_position.distance_squared_to(tc.global_position))
		return all[0]
	var tree: ResourceNode = near.call("wood")
	NetworkSession.online = false
	while own_villagers().size() < 5:
		spawn(UnitData.UnitType.VILLAGER, 0, Vector2i(3, 7))
	for worker: Villager in own_villagers():
		worker.command_gather(near.call("food"))
	own_villagers()[0].command_stop()
	NetworkSession.online = true
	await look_at_place(tree.global_position)
	await wait(1.6)
	_answers.clear()
	for turn: int in 2:
		tap_at(screen_of(tree.global_position))
		await wait(0.25)
	await _serve()
	var there: int = own_villagers().filter(func(worker: Villager) -> bool: return worker.gather_target == tree).size()
	expect(there == 2, "two taps send %d to the tree: %s, %s" % [there, line(), _answers])
