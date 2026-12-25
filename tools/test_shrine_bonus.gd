extends Node
## A full flank shrine pays what is lowest to the side that holds it alone with a
## soldier, whichever seat that is, and fills again. A save keeps how full it
## is, and a client only shows and announces it. The Charge order also goes through the real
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
	_check_filling()
	_check_lowest()
	_check_who_is_told(main.game_map.shrines[0])
	_check_prize_stays(main.game_map.shrines[0])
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
		print("[PASS] shrine_bonus: fills, pays either seat, stops while contested, saved, shown to clients, Charge order online")
	get_tree().quit(0 if _failures.is_empty() else 1)


## Runs the shrine's own rules for `seconds`.
func _run_shrine(shrine: Node2D, seconds: float) -> void:
	for step: int in ceili(seconds / 0.25):
		shrine._process(0.25)


func _stand(shrine: Node2D, player: int, type: int = UnitData.UnitType.INFANTRY) -> UnitBase:
	var unit: UnitBase = main._spawn_unit(type, player, shrine.global_position + Vector2(12 if player == 0 else -12, 0))
	unit.current_state = UnitBase.State.IDLE
	return unit


func _leave(units: Array) -> void:
	for unit: UnitBase in units:
		unit.global_position = main._player_units[0][0].global_position


## Wood is what both sides have least of.
func _wood_is_short() -> void:
	for player: int in 2:
		ResourceManager._player_resources[player] = {"food": 5000, "wood": 0, "gold": 5000}


func _check_lowest() -> void:
	var shrine: Node2D = main.game_map.shrines[0]
	var soldier: UnitBase = _stand(shrine, 0)
	for kind: String in ShrineBonus.KINDS:
		for each: String in ShrineBonus.KINDS:
			ResourceManager._player_resources[0][each] = 300 if each == kind else 400
		_expect(ShrineBonus.kind_for(0) == kind, "%s is short and it shows %s" % [kind, ShrineBonus.kind_for(0)])
		shrine.fill = 1.0
		shrine.prize = ["", ""] as Array[String]
		_run_shrine(shrine, 40.0 if shrine.owning_player != 0 else 0.5)
		_expect(ResourceManager.get_resource(0, kind) == 300 + ShrineBonus.GIFT, "%s is short and not paid: %s" % [kind, ResourceManager.get_all_resources(0)])
		_expect(_notice().contains("+%d %s" % [ShrineBonus.GIFT, kind]), "the notice names %s" % kind)
	_leave([soldier])


func _check_filling() -> void:
	_wood_is_short()
	var fill: float = ShrineBonus.FILL_SECONDS
	for player: int in 2:
		var other: int = 1 - player
		var shrine: Node2D = main.game_map.shrines[player]
		var wood: Array[int] = [_wood(0), _wood(1)]
		_expect(is_equal_approx(shrine.fill, 1.0), "a match starts with full shrines")
		var scout: UnitBase = _stand(shrine, player, UnitData.UnitType.SCOUT)
		_run_shrine(shrine, 40.0)
		_expect(shrine.owning_player == player and _wood(player) == wood[player], "seat %d: a Scout holds it but takes no wood" % player)
		_notice()
		var soldier: UnitBase = _stand(shrine, player)
		_run_shrine(shrine, 0.5)
		_expect(_wood(player) == wood[player] + ShrineBonus.GIFT and shrine.fill < 0.1, "seat %d: a soldier takes the wood at once" % player)
		_expect(_notice().contains("+%d wood" % ShrineBonus.GIFT) == (player == 0), "only the player's own wood is told")
		_run_shrine(shrine, fill - 5.0)
		_expect(_wood(player) == wood[player] + ShrineBonus.GIFT, "seat %d: nothing before it is full" % player)
		var foe: UnitBase = _stand(shrine, other)
		_run_shrine(shrine, 15.0)
		_expect(is_equal_approx(shrine.fill, 1.0) and _wood(0) + _wood(1) == wood[0] + wood[1] + ShrineBonus.GIFT, "with both sides in the ring it fills but nobody is paid")
		_expect(_notice().contains("shrine full"), "and the player hears that it is full")
		_leave([soldier, scout])
		_run_shrine(shrine, 45.0)
		_expect(shrine.owning_player == other and _wood(other) == wood[other] + ShrineBonus.GIFT, "seat %d: whoever drives them off takes it" % other)
		_leave([foe])
		_run_shrine(shrine, fill + 5.0)
		_expect(is_equal_approx(shrine.fill, 1.0) and _wood(other) == wood[other] + ShrineBonus.GIFT, "a shrine left alone waits full")
		_notice()
	_expect(is_equal_approx(main.game_map.sacred_site.fill, 1.0) and main.game_map.sacred_site.payments == 0, "the Sacred Site has no wood")


## Chosen when it is full, for each side its own, and paid like that later.
func _check_prize_stays(shrine: Node2D) -> void:
	shrine.owning_player = -1
	shrine.state = shrine.SiteState.NEUTRAL
	shrine.fill = 0.99
	shrine.prize = ["", ""] as Array[String]
	ResourceManager._player_resources[0] = {"food": 0, "wood": 500, "gold": 500}
	ResourceManager._player_resources[1] = {"food": 500, "wood": 500, "gold": 0}
	_run_shrine(shrine, 2.0)
	ResourceManager._player_resources[0] = {"food": 500, "wood": 0, "gold": 500}
	_expect(ShrineBonus.prize_of(shrine, 0) == "food" and ShrineBonus.prize_of(shrine, 1) == "gold", "the prize changes while it waits: %s" % [shrine.prize])
	_expect(main.ext.build_snapshot(0).shrine_bonus.prize[0] == 0 and main.ext.build_snapshot(1).shrine_bonus.prize[0] == 2, "each side is sent its own prize")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(main.ext.capture_saves(SOLO_STATE.new())))
	shrine.prize = ["", ""] as Array[String]
	main.ext.restore_saves(saved, SOLO_STATE.new())
	_expect(ShrineBonus.prize_of(shrine, 0) == "food", "a save forgets the prize")
	var soldier: UnitBase = _stand(shrine, 0)
	_run_shrine(shrine, 40.0)
	_expect(ResourceManager.get_resource(0, "food") == 500 + ShrineBonus.GIFT, "it pays something else than it showed: %s" % [ResourceManager.get_all_resources(0)])
	_expect(shrine.prize == ["", ""], "a paid prize stays")
	_leave([soldier])
	_notice()
	_wood_is_short()


func _check_save() -> void:
	var shrines: Array = main.game_map.shrines
	shrines[0].fill = 0.4
	shrines[1].fill = 1.0
	var saved: Dictionary = JSON.parse_string(JSON.stringify(main.ext.capture_saves(SOLO_STATE.new())))
	shrines[0].fill = 1.0
	shrines[1].fill = 0.0
	main.ext.restore_saves(saved, SOLO_STATE.new())
	_expect(is_equal_approx(shrines[0].fill, 0.4) and is_equal_approx(shrines[1].fill, 1.0), "a save keeps how full they are")
	main.ext.restore_saves({"shrine_bonus": {"fill": ["x", null]}}, SOLO_STATE.new())
	_expect(is_equal_approx(shrines[0].fill, 0.4), "a broken save changes nothing")
	main.ext.restore_saves({"shrine_bonus": {"taken": [false, true]}}, SOLO_STATE.new())
	_expect(is_equal_approx(shrines[0].fill, 1.0) and is_zero_approx(shrines[1].fill), "an older save: a shrine once taken starts empty")
	var codec: RefCounted = SOLO_STATE.new()
	var old_save: Dictionary = codec.capture(main)
	old_save.ext.erase("shrine_bonus")
	codec.restore_context(main, old_save)
	_expect(shrines.size() == 2, "a save from before the wood still loads")


func _check_client() -> void:
	_wood_is_short()
	var shrines: Array = main.game_map.shrines
	shrines[0].fill = 0.5
	shrines[1].fill = 1.0
	shrines[0].payments = 3
	var sent: Dictionary = JSON.parse_string(JSON.stringify(main.ext.build_snapshot(0)))
	var other: Dictionary = JSON.parse_string(JSON.stringify(main.ext.build_snapshot(1)))
	_expect(sent.shrine_bonus.fill == other.shrine_bonus.fill and sent.shrine_bonus.paid == other.shrine_bonus.paid, "both sides are sent how full they are")
	for shrine: Node2D in shrines:
		shrine.fill = 1.0
		shrine.payments = 0
		shrine.last_holder = -1
	shrines[0].state = 2
	shrines[0].owning_player = 0
	_notice()
	var wood: int = _wood(0)
	main.ext.apply_snapshot(sent)
	_expect(is_equal_approx(shrines[0].fill, 0.5) and _notice() == "", "joining a running match announces nothing")
	main.ext.apply_snapshot({"shrine_bonus": {"fill": [1.0, 1.0], "paid": [3, shrines[1].payments]}})
	_expect(_notice() == "%s full. Send a soldier: %d wood" % [ShrineBonus.name_of(shrines[0], shrines).capitalize().replace("Shrine", "shrine"), ShrineBonus.GIFT], "a client hears that a shrine is full")
	var paid: Dictionary = {"shrine_bonus": {"fill": [0.0, 1.0], "paid": [4, shrines[1].payments], "kind": [2, 0]}}
	main.ext.apply_snapshot(paid)
	_expect(_notice() == "Shrine: +%d gold" % ShrineBonus.GIFT, "and what it paid")
	main.ext.apply_snapshot(paid)
	_expect(_notice() == "" and _wood(0) == wood, "once, and a client never pays")
	shrines[0].owning_player = 1
	main.ext.apply_snapshot(paid)
	_expect(_notice() == "Rival took a shrine", "and that the rival took it")
	main.ext.apply_snapshot({"shrine_bonus": "x"})
	main.ext.apply_snapshot({"shrine_bonus": {"fill": 3, "paid": ["x"]}})
	_expect(is_zero_approx(shrines[0].fill), "a broken packet changes nothing")


## A shrine pays the lowest stock: its kind would tell the opponent which that is.
func _check_who_is_told(shrine: Node2D) -> void:
	for player: int in 2:
		ResourceManager._player_resources[player] = {"food": 5000, "wood": 5000, "gold": 0}
		GameManager.increase_population_cap(player, 5)
		shrine.fill = 1.0
		var soldier: UnitBase = _stand(shrine, player)
		_run_shrine(shrine, 45.0)
		_expect(shrine.owning_player == player and shrine.fill < 1.0, "fixture: seat %d is paid" % player)
		_leave([soldier])
		var kinds: Array = [0, 1].map(func(slot: int) -> int: return main.ext.build_snapshot(slot).shrine_bonus.kind[0])
		_expect(kinds[player] == ShrineBonus.KINDS.find("gold") and kinds[1 - player] == -1, "seat %d is paid and the seats are told %s" % [player, kinds])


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
