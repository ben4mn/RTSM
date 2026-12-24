extends Node
## The first side to take each flank shrine gets 100 wood, once per match: not
## for a second capture, not for the other side, not again after a reload, and
## a client only announces it. The Charge order also goes through the real
## command rules here, and so does one order for 90 soldiers, because they need
## the same server fixture.

const NETWORK := preload("res://scripts/network/network_match.gd")
const SOLO_STATE := preload("res://scripts/main/solo_match_state.gd")
var _failures: Array[String] = []
var main: Node
var _said: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.selected_population_limit = SkirmishData.MAX_POPULATION
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	main.process_mode = Node.PROCESS_MODE_DISABLED
	main.hud.notice_router = func(text: String, _action: Callable, _while_it_applies: bool) -> void: _said.append(text)
	_check_payment()
	_check_save()
	_check_client()
	_check_charge_command()
	NetworkSession.online = false
	NetworkSession.server_mode = false
	main.free()
	GameManager.set_state(GameManager.GameState.MENU)
	for failure: String in _failures:
		push_error("[FAIL] shrine_bonus: " + failure)
	if _failures.is_empty():
		print("[PASS] shrine_bonus: paid once per shrine, saved, announced to clients, Charge order online")
	get_tree().quit(0 if _failures.is_empty() else 1)


## Takes a neutral shrine through its own rules and returns the wood it paid.
func _take(shrine: Node2D, player: int) -> int:
	shrine.state = 0
	shrine.owning_player = -1
	var before: int = _wood(player)
	shrine._handle_neutral(int(player == 0), int(player == 1), 0.1)
	for step: int in 400:
		if shrine.state == 1:
			shrine._handle_capturing(int(player == 0), int(player == 1), 0.1)
	_expect(shrine.state == 2 and shrine.owning_player == player, "fixture: the shrine is taken")
	return _wood(player) - before


func _check_payment() -> void:
	var shrines: Array = main.game_map.shrines
	_expect(_take(shrines[0], 0) == 100, "the first side gets 100 wood")
	_expect(_notice().contains("+100 wood"), "one line says so")
	_expect(_take(shrines[0], 1) == 0 and _take(shrines[0], 0) == 0, "nobody is paid for that shrine again")
	_expect(not _notice().contains("wood"), "a later capture does not promise wood")


func _check_save() -> void:
	var shrines: Array = main.game_map.shrines
	var saved: Dictionary = main.ext.capture_saves(SOLO_STATE.new())
	saved = JSON.parse_string(JSON.stringify(saved))
	shrines[0].first_taken = false
	main.ext.restore_saves(saved, SOLO_STATE.new())
	_expect(shrines[0].first_taken and not shrines[1].first_taken, "the marks survive a save")
	_expect(_take(shrines[0], 0) == 0, "a reload does not pay twice")
	shrines[0].first_taken = false
	main.ext.restore_saves({}, SOLO_STATE.new())
	main.ext.restore_saves({"shrine_bonus": {"taken": "x"}}, SOLO_STATE.new())
	_expect(not shrines[0].first_taken, "a save without the marks still loads")
	var codec: RefCounted = SOLO_STATE.new()
	var old_save: Dictionary = codec.capture(main)
	old_save.ext.erase("shrine_bonus")
	codec.restore_context(main, old_save)
	_expect(shrines[0].first_taken and not shrines[1].first_taken, "a shrine already held in an older save counts as taken")
	_expect(_take(shrines[1], 1) == 100, "the second shrine pays the rival who takes it first")
	_expect(_notice().contains("Rival took a shrine first"), "and the player hears of it")


func _check_client() -> void:
	var shrines: Array = main.game_map.shrines
	var sent: Dictionary = main.ext.build_snapshot(0)
	_expect(sent.get("shrine_bonus") == [true, true], "the marks are in the snapshot")
	shrines[0].first_taken = false
	shrines[1].first_taken = false
	_notice()
	var wood: int = _wood(0)
	main.ext.apply_snapshot({"shrine_bonus": [true, false]})
	_expect(shrines[0].first_taken and _notice() == "", "joining a running match announces nothing")
	shrines[1].owning_player = 0
	main.ext.apply_snapshot({"shrine_bonus": [true, true]})
	_expect(_notice().contains("+100 wood"), "a shrine taken while playing is announced")
	_notice()
	main.ext.apply_snapshot({"shrine_bonus": [true, true]})
	_expect(_notice() == "" and _wood(0) == wood, "once, and a client never pays")


func _check_charge_command() -> void:
	for slot: int in 2:
		GameManager.players[slot]["civilization"] = CivilizationData.Civilization.CROWNLANDS
		GameManager.increase_population_cap(slot, 20)
	var spot: Vector2 = main._player_units[0][0].global_position
	var riders: Array[UnitBase] = []
	for slot: int in 2:
		riders.append(main._spawn_unit(UnitData.UnitType.CAVALRY, slot, spot + Vector2(60 + 40 * slot, 0)))
	var server: Node = NETWORK.new()
	main.add_child(server)
	server.main = main
	server.game_map = main.game_map
	server.set_process(false)
	server._register_server_entities()
	NetworkSession.online = true
	NetworkSession.server_mode = true
	for rider: UnitBase in riders:
		_expect(rider._ability_kind == UnitAbilities.Kind.CHARGE, "fixture: a Chevalier")
		UnitAbilities.tick(rider, UnitAbilities.CHARGE_RECHARGE_SECONDS)
	var archer: UnitBase = main._spawn_unit(UnitData.UnitType.ARCHER, 0, riders[1].global_position + Vector2(60, 0))
	server._register_server_entities()
	main._update_fog_of_war()
	var order: Dictionary = {"command": "attack", "ids": [NetworkSession.entity_id(riders[1])], "target": NetworkSession.entity_id(archer)}
	riders[1].command_attack(archer, false)
	UnitAbilities.tick(riders[1], 0.05)
	_expect(not UnitAbilities.is_charging(riders[1]), "online nobody charges at whom he meets")
	_expect(not server.execute_command(0, order).is_empty() and not UnitAbilities.is_charging(riders[1]), "the other side cannot give it")
	_expect(server.execute_command(1, order).is_empty(), "its owner can")
	UnitAbilities.tick(riders[1], 0.05)
	_expect(UnitAbilities.is_charging(riders[1]), "an attack by hand is a charge")
	UnitAbilities._end_charge(riders[1])
	UnitAbilities.tick(riders[1], 5.0)
	server.execute_command(1, order)
	_expect(not UnitAbilities.is_charging(riders[1]), "a resting rider does not gallop")
	var own: Dictionary = _actor(server, 1, riders[1])
	_expect(is_equal_approx(float(own.get("rest", 0.0)), 5.0), "its owner sees the rest: %s" % str(own.get("rest")))
	_expect(not _actor(server, 0, riders[1]).has("rest"), "the opponent does not")
	_check_big_army(server, spot)


func _check_big_army(server: Node, spot: Vector2) -> void:
	GameManager.increase_population_cap(1, SkirmishData.MAX_POPULATION)
	var army: Array[UnitBase] = []
	for index: int in 90:
		army.append(main._spawn_unit(UnitData.UnitType.CAVALRY, 1, spot + Vector2(index % 10, index / 10) * 6.0))
		UnitAbilities.tick(army[index], UnitAbilities.CHARGE_RECHARGE_SECONDS)
	server._register_server_entities()
	var ids: Array = army.map(func(unit: UnitBase) -> int: return NetworkSession.entity_id(unit))
	var goal: Vector2 = spot + Vector2(0, 160)
	for operation: String in ["attack_move", "move"]:
		var packet: Dictionary = JSON.parse_string(JSON.stringify({"command": operation, "ids": ids, "position": [goal.x, goal.y]}))
		_expect(server.execute_command(1, packet).is_empty() and army.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and unit.attack_move == (operation == "attack_move")), "one %s order moves all 90 soldiers" % operation)
	ids.resize(SkirmishData.MAX_POPULATION + 1)
	ids.fill(1)
	_expect(server.execute_command(1, {"command": "move", "ids": ids, "position": [goal.x, goal.y]}) == "Invalid order", "more than a full population is refused")


func _actor(server: Node, slot: int, unit: UnitBase) -> Dictionary:
	for actor: Dictionary in server._snapshot_for(slot).actors:
		if int(actor.id) == NetworkSession.entity_id(unit):
			return actor
	return {}


func _wood(player: int) -> int:
	return int(ResourceManager.get_resource(player, "wood"))


func _notice() -> String:
	## What the match said since the last look.
	var text: String = " / ".join(_said)
	_said.clear()
	return text


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
