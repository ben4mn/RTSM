extends "res://tools/rival_fixture.gd"
## What a raid pays: who gets it, for what, how much, once. And the
## warning before a raid.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const NOTHING := {"food": 0, "wood": 0, "gold": 0}
const FIRE := {"food": 0, "wood": 0, "gold": RaidLoot.FIRE_GOLD}

var loot: RaidLoot


func run_cases() -> void:
	case_name = "raid_loot"
	loot = main.raid_loot
	await clear_soldiers_of_both()
	_test_buildings()
	_test_who_is_not_paid()
	_test_villagers()
	_test_raiders()
	await _test_a_real_fire()
	await _test_warning()
	_test_words()
	await _test_save()


func clear_soldiers_of_both() -> void:
	for owner: int in 2:
		for unit: Variant in main._player_units[owner].duplicate():
			if is_instance_valid(unit) and not unit is Villager:
				kill(unit)
	await step(0.5)


## The moment it burns, once, until it was repaired to full. One blow from above
## a third to nothing pays too.
func _test_buildings() -> void:
	for kind: int in [B.HOUSE, B.FARM, B.RESOURCE_CAMP]:
		for attacker: int in 2:
			expect(_burn(kind, 1 - attacker, attacker) == FIRE, "side %d burned %s and got something else" % [attacker, B.keys()[kind]])
	var house: BuildingBase = _build(B.HOUSE, 1)
	var rider: UnitBase = _rider(0)
	var burned: int = loot.earned[0]["buildings"]
	var bank: Dictionary = _bank(0)
	house.hp = ceili(house.max_hp / 3.0) + 20
	Combat.deal_damage_to_building(rider, house)
	expect(_gain(0, bank) == NOTHING, "it pays before it burns")
	house.hp = ceili(house.max_hp / 3.0) + 1
	Combat.deal_damage_to_building(rider, house)
	expect(BuildingFire.is_burning(house) and _gain(0, bank) == FIRE and loot.earned[0]["buildings"] == burned + 1, "the fire paid %s" % _gain(0, bank))
	house.hp = house.max_hp - 1
	main.get_node("BuildingFire")._look_after(house)
	house.hp = 100
	Combat.deal_damage_to_building(rider, house)
	expect(_gain(0, bank) == FIRE, "half repaired it pays again")
	house.hp = house.max_hp
	main.get_node("BuildingFire")._look_after(house)
	house.hp = 100
	Combat.deal_damage_to_building(rider, house)
	expect(_gain(0, bank)["gold"] == 2 * RaidLoot.FIRE_GOLD, "repaired to full it does not pay again")
	house.hp = 1
	Combat.deal_damage_to_building(rider, house)
	expect(house.state == BuildingBase.State.DESTROYED and _gain(0, bank)["gold"] == 2 * RaidLoot.FIRE_GOLD, "it pays when it falls")
	kill(rider)


func _test_who_is_not_paid() -> void:
	expect(_burn(B.BARRACKS, 1, 0) == NOTHING, "a Barracks pays")
	expect(_burn(B.HOUSE, 1, 0, U.VILLAGER) == NOTHING, "a villager burns for pay")
	expect(_burn(B.HOUSE, 1, 0, U.CAVALRY, false) == NOTHING, "a site that was not finished pays")
	var house: BuildingBase = _build(B.HOUSE, 1)
	var bank: Dictionary = _bank(0)
	house.take_damage(100000.0)
	expect(_bank(0) == bank, "a House nobody struck pays")
	# Two blows on one House in the same moment pay once.
	house = _build(B.HOUSE, 1)
	house.hp = 1.0
	var rider: UnitBase = _rider(0)
	bank = _bank(0)
	Combat.deal_damage_to_building(rider, house)
	var once: Dictionary = _bank(0)
	Combat.deal_damage_to_building(rider, house)
	expect(_bank(0) == once and once != bank, "one House paid twice")
	# When the match is over nothing is paid any more.
	house = _build(B.HOUSE, 1)
	house.hp = 1.0
	bank = _bank(0)
	GameManager.current_state = GameManager.GameState.GAME_OVER
	Combat.deal_damage_to_building(rider, house)
	GameManager.current_state = GameManager.GameState.PLAYING
	expect(_bank(0) == bank, "a House that fell after the end pays")
	# A slain soldier pays nothing.
	var soldier: UnitBase = spawn(U.INFANTRY, 1, Vector2i(9, 3))
	soldier.hp = 1.0
	bank = _bank(0)
	Combat.deal_damage(rider, soldier)
	expect(_bank(0) == bank and soldier.current_state == UnitBase.State.DEAD, "a soldier pays")
	kill(rider)
	# The town of a beaten rival falls faster than a raid burns, and pays nothing.
	FallingTown.set_falling(1, true)
	expect(_burn(B.HOUSE, 1, 0) == NOTHING and _slay({"wood": 7}) == NOTHING, "a falling town pays")
	house = _build(B.HOUSE, 1)
	rider = _rider(0)
	var whole: float = house.hp
	Combat.deal_damage_to_building(rider, house)
	expect(is_equal_approx(whole - house.hp, roundf(Combat.calculate_building_damage(rider) * FallingTown.BLOW)), "one blow at a House of a falling town took %s" % (whole - house.hp))
	FallingTown.set_falling(1, false)
	house.take_damage(100000.0)
	kill(rider)


func _test_villagers() -> void:
	expect(_slay({"wood": 7}) == {"food": 0, "wood": 7, "gold": RaidLoot.VILLAGER_GOLD}, "seven wood carried")
	expect(_slay({}) == {"food": 0, "wood": 0, "gold": RaidLoot.VILLAGER_GOLD}, "empty hands")
	var victim: Villager = _loaded({"gold": 5})
	var bank: Dictionary = _bank(0)
	victim.take_damage(1000.0)
	expect(_bank(0) == bank, "a villager that no soldier struck pays")


func _test_raiders() -> void:
	GameManager.set_modifier(0, RaidLoot.LOOT_KEY, 2.0)
	expect(_burn(B.HOUSE, 1, 0)["gold"] == 3 * RaidLoot.FIRE_GOLD, "Raiders do not get triple for a House")
	expect(_slay({"food": 6}) == {"food": 18, "wood": 0, "gold": 3 * RaidLoot.VILLAGER_GOLD}, "Raiders do not get triple for a villager")
	expect(_burn(B.HOUSE, 0, 1) == FIRE, "the other side gets triple too")
	GameManager.set_modifier(0, RaidLoot.LOOT_KEY, 0.0)
	# What pays falls fast to every soldier, a Barracks does not, and nothing to a villager.
	for entry: Array in [[B.FARM, U.CAVALRY, true], [B.BARRACKS, U.CAVALRY, false], [B.FARM, U.VILLAGER, false]]:
		var target: BuildingBase = _build(entry[0], 1)
		var unit: UnitBase = spawn(entry[1], 0, Vector2i(9, 0))
		var hp: float = target.hp
		Combat.deal_damage_to_building(unit, target)
		var hit: float = Combat.calculate_building_damage(unit) * (RaidLoot.BLOW if entry[2] else 1.0)
		expect(is_equal_approx(hp - target.hp, hit), "one blow at %s took %s, not %s" % [B.keys()[entry[0]], hp - target.hp, hit])
		kill(unit)
		target.take_damage(100000.0)


## Horsemen sent at a House by an ordinary order; the number and the sum agree.
func _test_a_real_fire() -> void:
	var house: BuildingBase = _build(B.HOUSE, 1)
	house.hp = int(house.max_hp * 0.4)
	var riders: Array[UnitBase] = []
	for index: int in 2:
		riders.append(spawn_at(U.CAVALRY, 0, free_tile(map.world_to_tile(house.global_position) + Vector2i(2, 2), index)))
		riders[index].command_attack_building(house)
	var bank: Dictionary = _bank(0)
	var burned: int = loot.earned[0]["buildings"]
	expect(await step_until(func() -> bool: return not is_instance_valid(house) or house.state == BuildingBase.State.DESTROYED, 20.0), "the House still stands")
	expect(_gain(0, bank)["gold"] == RaidLoot.FIRE_GOLD and loot.earned[0]["buildings"] == burned + 1, "the fire paid %s" % _gain(0, bank))
	for rider: UnitBase in riders:
		kill(rider)


## Two riders in sight of a crew far from home: notice and bell before the
## first hit, the crew runs, and the bell rings on while it is hunted.
func _test_warning() -> void:
	await step(FieldOrders.RAID_SECONDS + 1.0)  # What burned before is over.
	var far: Vector2i = tc_tile() + Vector2i(20, 6)
	var crew: Array[UnitBase] = []
	for index: int in 3:
		crew.append(spawn_at(U.VILLAGER, 0, free_tile(far, index)))
	var place: Vector2 = crew[0].global_position
	expect(Garrison.tile_distance(tc, place) > Garrison.BELL_RADIUS_TILES + 2.0, "the crew is too near home")
	var riders: Array[UnitBase] = [_still(U.CAVALRY, far + Vector2i(3, 0))]
	await step(2.0)
	expect(_field()["bell"] == "" and _field()["raid"].is_empty(), "one rider lights %s" % _field())
	riders.append(_still(U.SCOUT, far + Vector2i(0, 3)))
	await step(2.0)
	expect(_field()["bell"] == "", "a Scout lights the bell")
	riders.append(_still(U.CAVALRY, far + Vector2i(3, 2)))
	await step(2.0)
	expect(_field()["bell"] == "hide" and _field()["raid"].get("rank", -1) >= 0, "two riders: bell '%s', notice %s" % [_field()["bell"], _field()["raid"]])
	expect(crew.all(func(worker: UnitBase) -> bool: return worker.hp == worker.max_hp), "that was after the first hit")
	Garrison.request_bell(main, tc)
	expect(crew.all(func(worker: UnitBase) -> bool: return worker._garrison_target == tc), "the crew does not hear the bell")
	# They never arrive: the bell ends for the town, they are still called, but not for good.
	for worker: UnitBase in crew:
		worker.process_mode = Node.PROCESS_MODE_DISABLED
	await step(Garrison.ALL_CLEAR_SECONDS + 2.0)
	expect(not tc.bell_active and Garrison.count(tc) == 0, "one crew that cannot come home locks the town")
	expect(crew.all(func(worker: UnitBase) -> bool: return worker._garrison_target == tc), "riders behind them and they are sent back to work")
	expect(_field()["bell"] == "work", "still called, and no button sends them back: bell '%s'" % _field()["bell"])
	await step(Garrison.KEEP_SECONDS)
	expect(crew.all(func(worker: UnitBase) -> bool: return worker._garrison_target == null) and _field()["bell"] == "hide", "they are kept for good, bell '%s'" % _field()["bell"])
	# Villagers with more soldiers beside them than enemies need no warning.
	var guards: Array[UnitBase] = []
	for index: int in 3:
		guards.append(spawn_at(U.INFANTRY, 0, free_tile(far + Vector2i(-2, -2), index)))
		guards[index].process_mode = Node.PROCESS_MODE_DISABLED
	await step(1.0)
	main.deck_orders.refresh()
	expect(_field()["bell"] == "" and _field()["raid"].is_empty(), "three guards against two riders: bell '%s', notice %s" % [_field()["bell"], _field()["raid"]])
	kill(guards.pop_back())
	await step(1.0)
	expect(_field()["bell"] == "hide", "two guards against two riders and no bell")
	for unit: UnitBase in riders + crew + guards:
		kill(unit)
	await step(0.5)
	_test_warning_cost()


## Five times a second on a phone: far apart it costs next to nothing.
func _test_warning_cost() -> void:
	var crew: Array[UnitBase] = []
	var enemies: Array[UnitBase] = []
	for index: int in 60:
		crew.append(spawn_at(U.VILLAGER, 0, free_tile(tc_tile() + Vector2i(6, 6), index % 25)))
		enemies.append(spawn_at(U.INFANTRY, 1, free_tile(tc_tile() + Vector2i(30, 6), index % 25)))
	var from: int = Time.get_ticks_usec()
	for turn: int in 20:
		RaidWarning.threatened(crew, enemies, crew)
	var cost: float = (Time.get_ticks_usec() - from) / 20000.0
	print("[COST] threatened, 60 villagers and 60 soldiers: %.2f ms" % cost)
	expect(cost < 1.0, "the warning costs %.2f ms" % cost)
	for unit: UnitBase in crew + enemies:
		kill(unit)


func _still(type: int, tile: Vector2i) -> UnitBase:
	var unit: UnitBase = spawn_at(type, 1, free_tile(tile))
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	return unit


func _field() -> Dictionary:
	return deck.snapshot["field"]


func _test_words() -> void:
	expect(RaidLoot.text_of({"wood": 40}) == "+40 wood" and RaidLoot.text_of({"gold": 3, "food": 2}) == "+5 loot" and RaidLoot.text_of({}) == "", "the number reads %s" % RaidLoot.text_of({"gold": 3, "food": 2}))


func _test_save() -> void:
	var house: BuildingBase = _build(B.HOUSE, 1)
	house.hp = 100
	var rider: UnitBase = _rider(0)
	Combat.deal_damage_to_building(rider, house)
	kill(rider)
	loot._paid = {house.get_instance_id(): true}
	var before: Dictionary = loot.earned[0].duplicate()
	await save_and_reload()
	loot = main.raid_loot
	expect(loot.earned[0] == before and before["gold"] > 0, "after the save %s, before it %s" % [loot.earned[0], before])
	expect(loot._paid.size() == 1 and BuildingFire.is_burning(instance_from_id(loot._paid.keys()[0])), "the save forgot which House has paid")


# --- Help ---

func _burn(kind: int, owner: int, attacker: int, by: int = U.CAVALRY, finished: bool = true) -> Dictionary:
	var building: BuildingBase = _build(kind, owner, finished)
	building.hp = 1.0
	var unit: UnitBase = spawn(by, attacker, Vector2i(9, 0))
	var bank: Dictionary = _bank(attacker)
	Combat.deal_damage_to_building(unit, building)
	expect(building.state == BuildingBase.State.DESTROYED, "%s did not fall" % B.keys()[kind])
	kill(unit)
	return _gain(attacker, bank)


func _slay(cargo: Dictionary) -> Dictionary:
	var victim: Villager = _loaded(cargo)
	victim.hp = 1.0
	var rider: UnitBase = _rider(0)
	var bank: Dictionary = _bank(0)
	Combat.deal_damage(rider, victim)
	expect(victim.current_state == UnitBase.State.DEAD, "he lives")
	kill(rider)
	return _gain(0, bank)


func _loaded(cargo: Dictionary) -> Villager:
	var victim: Villager = spawn(U.VILLAGER, 1, Vector2i(9, 3))
	for kind: String in cargo:
		victim.carried_resource_type = kind
		victim.carried_amount = cargo[kind]
	return victim


func _rider(owner: int) -> UnitBase:
	return spawn(U.CAVALRY, owner, Vector2i(9, 1))


func _build(kind: int, owner: int, finished: bool = true) -> BuildingBase:
	var tile: Vector2i = free_tile(tc_tile() + Vector2i(10, 8))
	var building: BuildingBase = main._spawn_building(kind, owner, tile)
	if finished:
		building.complete_instantly()
	else:
		building.start_construction()
	return building


func _bank(owner: int) -> Dictionary:
	return ResourceManager.get_all_resources(owner).duplicate()


func _gain(owner: int, before: Dictionary) -> Dictionary:
	var gain: Dictionary = {}
	for kind: String in NOTHING:
		gain[kind] = ResourceManager.get_resource(owner, kind) - int(before[kind])
	return gain


func _sum(amounts: Dictionary) -> int:
	return amounts.values().reduce(func(sum: int, value: int) -> int: return sum + value, 0)
