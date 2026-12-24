extends Node
## Synthetic actors in real Main, actual authority snapshots and remapped
## replicas: who marches as a group is told to its owner only. No socket.

const NETWORK := preload("res://scripts/network/network_match.gd")
var checks: int = 0
var failures: Array[String] = []
var main: Node
var map: Node2D
var own: Array[UnitBase] = []
var opposing: Array[UnitBase] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	NetworkSession.online = false
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.selected_civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.CROWNLANDS
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_expect(main.get("_building_placement") != null, "real Main initialized")
	get_tree().paused = true
	main.set_process(false)
	main.get_node("AIController").process_mode = Node.PROCESS_MODE_DISABLED
	main.get_node("StrategyController").set_process(false)
	map = main.get("game_map")
	map.set_process(false)
	var generator := MapGenerator.new(101)
	generator.call("_init_grid")
	map.set("pathfinding", Pathfinding.new(generator))
	var server: Node = NETWORK.new()
	main.add_child(server)
	server.main = main
	server.game_map = map
	server.set_process(false)
	for owner: int in [0, 1]:
		var group: Array[UnitBase] = []
		for index: int in 2:
			var unit: UnitBase = main.call("_spawn_unit", UnitData.UnitType.INFANTRY if index == 0 else UnitData.UnitType.CAVALRY, owner, map.tile_to_world(Vector2i(20 + index, 20 + owner * 2)))
			unit.set_process(false)
			group.append(unit)
		if owner == 0:
			own = group
		else:
			opposing = group
	server.call("_register_server_entities")
	for group: Array[UnitBase] in [own, opposing]:
		var goal: Vector2 = map.tile_to_world(Vector2i(30, 20 + group[0].player_owner * 2))
		var result: String = server.execute_command(group[0].player_owner, {"command": "attack_move", "ids": [NetworkSession.entity_id(group[0]), NetworkSession.entity_id(group[1])], "position": [goal.x, goal.y]})
		_expect(result.is_empty() and group[0].is_attack_marching() and group[1].is_attack_marching(), "accepted authority attack move sets active status for owner%d" % group[0].player_owner)
	main.call("_update_fog_of_war")
	var token: RefCounted = own[0].get_attack_march()
	var before_scans: int = int(token.get("member_scans"))
	for iteration: int in 20:
		own[0].is_attack_marching()
		own[1].is_attack_marching()
		server.call("_snapshot_for", 0)
	_expect(int(token.get("member_scans")) == before_scans, "status and snapshot reads never scan or mutate the token")
	var active_packets: Array[Dictionary] = []
	for slot: int in 2:
		var packet: Dictionary = server.call("_snapshot_for", slot)
		packet.actors = _only_fixture_actors(packet.actors)
		var own_seen: int = 0
		var enemies_seen: int = 0
		for actor: Dictionary in packet.actors:
			if int(actor.owner) == slot:
				own_seen += 1
				_expect(typeof(actor.get("marching")) == TYPE_BOOL and actor.marching == true, "own authority actor explicitly reports true")
			else:
				enemies_seen += 1
				_expect(not actor.has("marching"), "visible enemy actor contains no march status")
		_expect(own_seen == 2 and enemies_seen == 2, "actual fog admits both visible opposing actors without private status")
		active_packets.append(packet)
	_check_direct_free_status()
	own[0].take_damage(1.0)
	_expect(own[1].get_attack_march() != null and not own[1].is_attack_marching(), "retained released token cannot leave visible status true")
	var released: Dictionary = server.call("_snapshot_for", 0)
	for actor: Dictionary in _only_fixture_actors(released.actors):
		if int(actor.owner) == 0:
			_expect(actor.get("marching") == false, "actual damage clears the next own authority snapshot")
	_expect(own[1].speed == 110.0 and opposing[1].speed == 95.0, "base civilization speeds remain unchanged")
	await _check_replicas(active_packets)
	NetworkSession.online = false
	NetworkSession.player_slot = 0
	get_tree().paused = false
	main.free()
	for failure: String in failures:
		push_error("[FAIL] attack_march_status: " + failure)
	print("ATTACK_MARCH_STATUS checks=%d failures=%s" % [checks, failures])
	get_tree().quit(0 if failures.is_empty() else 1)


func _only_fixture_actors(actors: Array) -> Array:
	var ids: Array[int] = []
	for unit: UnitBase in own + opposing:
		ids.append(NetworkSession.entity_id(unit))
	return actors.filter(func(actor: Dictionary) -> bool: return int(actor.id) in ids)


func _check_direct_free_status() -> void:
	# This deliberately bypasses normal death. Keep its synthetic actors out of
	# Main/server registries, whose normal death callbacks would remove them.
	var first: UnitBase = load("res://scenes/units/infantry.tscn").instantiate()
	var second: UnitBase = load("res://scenes/units/cavalry.tscn").instantiate()
	first.position = Vector2.ZERO
	second.position = Vector2(0, 48)
	add_child(first)
	add_child(second)
	first.set_process(false)
	second.set_process(false)
	var orders: Array[Dictionary] = []
	for unit: UnitBase in [first, second]:
		var route := PackedVector2Array([unit.position, unit.position + Vector2(600, 0)])
		unit.command_attack_move_path(route)
		orders.append({"unit": unit, "path": route, "destination": route[1]})
	var token: RefCounted = load("res://scripts/main/attack_march_cohesion.gd").attach_orders(orders)
	_expect(token != null and second.is_attack_marching(), "direct-free pair begins active while simulation is paused")
	var scans: int = int(token.get("member_scans")) if token != null else -1
	first.free()
	_expect(not second.is_attack_marching(), "tree exit immediately clears the surviving member without a movement frame")
	_expect(token != null and int(token.get("member_scans")) == scans, "tree-exit clearing keeps status observation scan-free")
	second.free()


func _check_replicas(packets: Array[Dictionary]) -> void:
	NetworkSession.online = true
	for slot: int in 2:
		NetworkSession.player_slot = slot
		var client: Node = NETWORK.new()
		main.add_child(client)
		client.main = main
		client.game_map = map
		client.set_process(false)
		var packet: Dictionary = packets[slot].duplicate(true)
		client.apply_snapshot(packet)
		var own_actor: Dictionary = {}
		var enemy_actor: Dictionary = {}
		for actor: Dictionary in packet.actors:
			if int(actor.owner) == slot:
				own_actor = actor
			else:
				enemy_actor = actor
		var replica: UnitBase = client.entities[int(own_actor.id)]
		var enemy: UnitBase = client.entities[int(enemy_actor.id)]
		_expect(replica.player_owner == 0 and enemy.player_owner == 1, "actual replica remapping for slot%d" % slot)
		_expect(replica.process_mode == Node.PROCESS_MODE_DISABLED and replica.get_attack_march() == null and replica.is_attack_marching(), "own inert replica displays authority boolean without a local token")
		_expect(not enemy.is_attack_marching(), "opponent replica never infers march")
		enemy_actor["marching"] = true
		enemy_actor["attack_move"] = true
		client.apply_snapshot(packet)
		_expect(not enemy.is_attack_marching() and enemy.get_meta("network_attack_march", false) == false, "injected enemy flag ignored by recipient adapter")
		for invalid: Variant in [1, "true", {}, null]:
			own_actor["marching"] = invalid
			client.apply_snapshot(packet)
			_expect(not replica.is_attack_marching(), "non-boolean flag clears earlier own status")
		own_actor["marching"] = true
		client.apply_snapshot(packet)
		_expect(replica.is_attack_marching(), "later explicit own true can restore status")
		own_actor.erase("marching")
		client.apply_snapshot(packet)
		_expect(not replica.is_attack_marching(), "missing field clears stale status")
		own_actor["marching"] = false
		client.apply_snapshot(packet)
		_expect(not replica.is_attack_marching(), "explicit authority false clears status")
		own_actor["marching"] = true
		own_actor["state"] = UnitBase.State.IDLE
		client.apply_snapshot(packet)
		_expect(not replica.is_attack_marching(), "idle state cannot display active march even with contradictory flag")
		own_actor["state"] = UnitBase.State.MOVING
		own_actor["owner"] = 1 - slot
		client.apply_snapshot(packet)
		_expect(not replica.is_attack_marching(), "changed actor ownership cannot retain previous own flag")
		own_actor["owner"] = slot
		client.apply_snapshot(packet)
		client.apply_snapshot({"actors": []})
		_expect(not replica.is_attack_marching() and replica.get_meta("network_attack_march", false) == false, "removed actor clears status before queued deletion")
		await get_tree().process_frame
		client.free()


func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
