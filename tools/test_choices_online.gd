extends "res://tools/deck_fixture.gd"
## Plans, loot and Hire online: the server decides, each side sees its own and
## what is public, and a client gets nothing it may not have.

const NETWORK := preload("res://scripts/network/network_match.gd")
const B := BuildingData.BuildingType

var server: Node
var client: Node
var told: Array = []


func run_cases() -> void:
	case_name = "choices_online"
	server = NETWORK.new()
	main.add_child(server)
	server.main = main
	server.game_map = map
	server._register_server_entities()
	NetworkSession.online = true
	NetworkSession.server_mode = true
	for owner: int in 2:
		_build(B.BARRACKS, owner, Vector2i(6, 6))
	_test_plans()
	_test_hire()
	_test_loot()
	await _test_client()
	NetworkSession.online = false
	NetworkSession.server_mode = false


func _test_plans() -> void:
	var bank: Dictionary = _bank(1)
	for plan: Variant in ["pirates", "raiders_x", "2", 7, ["raiders"]]:
		expect(server.execute_command(1, {"command": "age", "plan": plan}) != "" and _bank(1) == bank, "the plan %s was accepted" % [plan])
	for id: String in ["plan_raiders", "plan_settlers"]:
		var town: BuildingBase = GameManager.get_age_up_town_center(1)
		expect(server.execute_command(1, {"command": "research", "target": NetworkSession.entity_id(town), "research": id}) != "" and _bank(1) == bank and not GameManager.has_research(1, id), "%s was sold as an upgrade" % id)
	expect(server.execute_command(1, {"command": "age", "plan": "guardians"}) != "" and _bank(1) == bank, "a plan of the third age was sold for the second")
	expect(server.execute_command(1, {"command": "age", "plan": "raiders"}) == "", "Raiders were refused")
	expect(GameManager.get_age_up_state(1)["building"].research_id == "age_2_raiders" and GameManager.get_age_up_state(0).is_empty(), "somebody else advances")
	expect(server.execute_command(1, {"command": "age", "plan": "settlers"}) != "", "a second plan on top")
	expect(_ext(0)["plans"] == [], "the other side reads a plan that is not reached")
	GameManager.get_age_up_state(1)["building"].advance_research(100.0)
	expect(_ext(0)["plans"] == ["raiders"] and _ext(1)["plans"] == [], "public after the age: %s" % _ext(0)["plans"])
	expect(server.execute_command(0, {"command": "age", "plan": "settlers"}) == "", "Settlers were refused")
	GameManager.get_age_up_state(0)["building"].advance_research(100.0)
	bank = _bank(0)
	expect(server.execute_command(0, {"command": "age", "plan": "raiders"}) != "" and _bank(0) == bank, "the third age took a plan of the second")


func _test_hire() -> void:
	ResourceManager._player_resources[1]["gold"] = 90
	expect(server.execute_command(1, {"command": "hire", "price": 100}) != "" and _bank(1)["gold"] == 90, "hired without the gold")
	ResourceManager._player_resources[1]["gold"] = 500
	for packet: Dictionary in [{"player": 0}, {"owner": 0}, {"slot": 0}]:
		expect(server.execute_command(1, packet.merged({"command": "hire", "price": 100})) != "" and _bank(1)["gold"] == 500 and main.hire.state(0)["coming"].is_empty(), "hired with %s" % packet)
	for price: Variant in [0, 99, -100, 100.5, "100"]:
		expect(server.execute_command(1, {"command": "hire", "price": price}) != "" and _bank(1)["gold"] == 500, "hired at the price %s" % [price])
	expect(server.execute_command(1, {"command": "hire", "price": 100}) == "" and _bank(1)["gold"] == 400, "the hire was refused")
	expect(server.execute_command(1, {"command": "hire", "price": 100}) == "Costs 125 gold now" and _bank(1)["gold"] == 400, "a second tap at the old price bought a dearer one")
	expect(main.hire.state(1)["coming"].size() == 1 and main.hire.state(0)["coming"].is_empty(), "he walks to the wrong side")
	var id: int = main.hire.state(1)["coming"][0]["id"]
	expect(server.execute_command(0, {"command": "hire_undo", "id": id}) != "" and _bank(1)["gold"] == 400, "the other side took him back")
	expect(server.execute_command(1, {"command": "hire", "price": 125}) == "" and _bank(1)["gold"] == 275, "the second costs %d" % (400 - _bank(1)["gold"]))
	for id_sent: Variant in [0, -1, 999]:
		expect(server.execute_command(1, {"command": "hire_undo", "id": id_sent}) != "" and _bank(1)["gold"] == 275, "Undo of %s took somebody back" % [id_sent])
	expect(server.execute_command(1, {"command": "hire_undo"}) != "" and _bank(1)["gold"] == 275, "Undo without a man took somebody back")
	expect(server.execute_command(1, {"command": "hire_undo", "id": main.hire.state(1)["coming"][1]["id"]}) == "" and _bank(1)["gold"] == 400, "Undo online")
	expect(_ext(0)["hire"] != _ext(1)["hire"], "both sides see the same hires")


## A Raider's House: the number goes to the one who earned it.
func _test_loot() -> void:
	var house: BuildingBase = _build(B.HOUSE, 0, Vector2i(10, 8))
	house.hp = 1.0
	var rider: UnitBase = spawn(UnitData.UnitType.CAVALRY, 1, Vector2i(9, 0))
	var gold: int = _bank(1)["gold"]
	Combat.deal_damage_to_building(rider, house)
	var pay: int = 3 * RaidLoot.FIRE_GOLD
	expect(_bank(1)["gold"] == gold + pay, "Raiders got %d" % (_bank(1)["gold"] - gold))
	expect(_ext(0)["loot"]["news"].is_empty() and _ext(1)["loot"]["news"].size() == 1 and _ext(1)["loot"]["news"][0].slice(3) == [0, 0, pay], "the news: %s and %s" % [_ext(0)["loot"], _ext(1)["loot"]])


## The guest (slot 1) reads what the server sent him, after JSON as on the wire.
func _test_client() -> void:
	var server_state: Dictionary = main.hire.state(1)
	var packets: Array = []
	for slot: int in 2:
		server.reset_recipient(slot)
		packets.append(JSON.parse_string(JSON.stringify(server._snapshot_for(slot))))
	NetworkSession.server_mode = false
	GameManager.plan_reached.connect(func(player: int, plan: String) -> void: told.append([player, plan]))
	var shown: Array = []
	for slot: int in [1, 0]:
		told.clear()
		main.raid_loot._shown = 0 if slot == 1 else -1
		# A page that rejoins finds both plans and is told nothing; one that saw
		# the first age hears of both, once.
		for known: Variant in [null, [[], []]]:
			GameManager.researched_upgrades = {0: [], 1: []}
			main.set_meta("known_plans", known)
			for again: int in 2:
				GameManager.researched_upgrades[0] = packets[slot]["research"]
				main.ext.apply_snapshot(packets[slot]["ext"])
			shown.append(told.duplicate(true))
			told.clear()
		if slot == 1:
			var state: Dictionary = main.hire.state()
			expect(state["price"] == server_state["price"] and state["coming"].size() == 1 and absf(state["coming"][0]["left"] - server_state["coming"][0]["left"]) < 0.3, "the client sees %s, the server %s" % [state, server_state])
			expect(main.raid_loot._shown == 1, "the number was not shown")
			expect(RaidLoot.summary(main.raid_loot.earned[0]) == "1 building, +%d" % (3 * RaidLoot.FIRE_GOLD), "his raids: %s" % main.raid_loot.earned[0])
		else:
			expect(main.hire.state()["coming"].is_empty(), "the host sees the guest's soldier")
	expect(shown == [[], [[0, "raiders"], [1, "settlers"]], [], [[0, "settlers"], [1, "raiders"]]], "each hears of his own plan and the other's once: %s" % [shown])
	var gold: int = _bank(0)["gold"]
	main.hire.order()
	expect(_bank(0)["gold"] == gold and main.hire.state()["coming"].is_empty(), "a client hires by itself")
	await frames(1)


# --- Help ---

func _ext(slot: int) -> Dictionary:
	return main.ext.build_snapshot(slot)


func _bank(owner: int) -> Dictionary:
	return ResourceManager.get_all_resources(owner).duplicate()


func _build(kind: int, owner: int, offset: Vector2i) -> BuildingBase:
	var town: BuildingBase = main._player_buildings[owner].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	var building: BuildingBase = main._spawn_building(kind, owner, free_tile(map.world_to_tile(town.global_position) + offset))
	building.complete_instantly()
	return building
