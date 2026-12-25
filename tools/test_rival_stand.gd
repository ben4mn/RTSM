extends "res://tools/rival_fixture.gd"
## The Mason stands when he is raided: he calls his men home as soon as he sees
## more coming than he has, buys soldiers first, sends his villagers to work
## where no raider is, rides round with a few men, builds a Watch Tower where he
## was hit and no second Town Center against an army. Easy knows none of it.

const INF_ := UnitData.UnitType.INFANTRY
const CAV := UnitData.UnitType.CAVALRY
const B := BuildingData.BuildingType

var stand: RefCounted


func run_cases() -> void:
	case_name = "rival_stand"
	take_over(AIController.Difficulty.HARD, 70.0)
	stand = ai._stand
	ai._plan.id = ai.RIVAL_PLAN.Id.MASON
	for villager: Villager in ai._get_villagers():
		ai._raid_answer.watch(villager)
	_check_who_stands()
	await _check_sees_them_coming()
	await _check_work_elsewhere()
	await _check_ride()
	await _check_tower_and_town()
	await _check_guard_at_home()
	_check_save()


func reset(at: float) -> void:
	await clear_soldiers()
	ai._game_time = at
	ai._war.restore({})
	ai._war.known.clear()
	stand.restore({})
	ai._raid_units.clear()
	ai._shrine.units.clear()


func town() -> Vector2i:
	return map.world_to_tile(home.global_position)


func foes(count: int, tile: Vector2i) -> Array[UnitBase]:
	var result: Array[UnitBase] = []
	for index: int in count:
		var foe: UnitBase = spawn_at(CAV, 0, free_tile(tile, index))
		foe.process_mode = Node.PROCESS_MODE_DISABLED
		result.append(foe)
	return result


func knows(units: Array[UnitBase]) -> void:
	for foe: UnitBase in units:
		ai._war.known[foe.get_instance_id()] = [ai._evaluate_unit_combat_strength(foe), foe.global_position, ai._game_time]


func _check_who_stands() -> void:
	expect(stand.enabled(), "the Mason on Hard stands")
	ai._plan.id = ai.RIVAL_PLAN.Id.WOLF
	expect(not stand.enabled(), "the Wolf does not")
	ai._plan.id = ai.RIVAL_PLAN.Id.MASON
	ai.difficulty = AIController.Difficulty.EASY
	expect(not stand.enabled(), "nobody does on Easy")
	ai.difficulty = AIController.Difficulty.HARD


func _check_sees_them_coming() -> void:
	await reset(70.0)
	rival_units([INF_, INF_, INF_])
	await step(0.2)
	stand.tick([])
	expect(not stand.is_alarmed(), "with nobody in sight he is calm")
	knows(foes(6, town() + Vector2i(-26, 26)))
	ai.difficulty = AIController.Difficulty.MEDIUM
	stand.tick([])
	expect(not stand.is_alarmed(), "on Medium only a raid alarms him")
	ai.difficulty = AIController.Difficulty.HARD
	stand.tick([])
	expect(stand.is_alarmed() and stand.wants_soldiers_first(), "six on their way against three: soldiers first")
	expect(ai._growth.reserve().is_empty() and ai._plan.soldier_cap(5) >= 1000, "he saves for nothing and trains without a limit")
	expect(not stand.may_go_out(ai._get_fighting_units(), ai._base_position + Vector2(900, 0), 3300.0), "three do not go out against six")
	expect(not stand.may_build(B.FARM) or ResourceManager.get_resource(1, "wood") >= 120, "a Farm leaves the wood for the next soldiers")
	ai._game_time += 60.0
	ai._war.known.clear()
	stand.tick([])
	expect(not stand.is_alarmed(), "later he is calm again")


## With riders at one side of the town villagers do not wait inside: they find
## work with no rider near.
func _check_work_elsewhere() -> void:
	await reset(120.0)
	knows(foes(5, town() + Vector2i(-9, 0)))
	var villagers: Array = ai._get_villagers().slice(0, 4)
	Garrison.ring(home)
	await step(6.0)
	stand.tick([])
	expect(not stand.hiding.is_empty(), "villagers hide from the bell")
	for round: int in 4:
		knows(foes(1, town() + Vector2i(-9, 0)))
		ai._game_time += 5.0
		stand.tick([])
		stand.send_to_work()
	await step(0.2)
	var at_work: Array = villagers.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.GATHERING)
	expect(at_work.size() >= 2, "and are back at work while the riders are still there (%d of %d)" % [at_work.size(), villagers.size()])
	var near: Array[Vector2] = stand._foes_near_home()
	expect(at_work.all(func(unit: Villager) -> bool: return stand.is_safe(unit.get_work_place() if unit.get_work_place() != Vector2.INF else unit.gather_target.global_position, near, stand.SAFE_UNDER_ARROWS)), "no rider stands beside their work")
	Garrison.release(home)


func _check_ride() -> void:
	await reset(100.0)
	rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, CAV, CAV, CAV, CAV])
	await step(0.2)
	expect(not stand.try_ride([]), "early everybody stays at home")
	ai._game_time = stand.RIDE_FROM + 5.0
	var many: Array[UnitBase] = foes(14, town() + Vector2i(-26, 26))
	knows(many)
	expect(not stand.try_ride([]), "nor does anybody ride while he is the weaker")
	ai._war.known.clear()
	expect(stand.try_ride([]), "as the stronger he sends a few men to their place")
	expect(ai._raid_units.size() == 3 and ai._raid_units.filter(func(unit: UnitBase) -> bool: return unit.unit_type == CAV).size() >= 3, "three, the fastest first (%d)" % ai._raid_units.size())
	expect(launches.size() == 1 and (launches[0].target as Vector2).distance_to(home.global_position) > 1000.0, "they go to the other side")
	expect(not stand.try_ride([]), "one party at a time")
	ai._raid_units.clear()
	ai._game_time += stand.RIDE_EVERY + 1.0
	expect(not stand.try_ride([]), "with nobody at his place one ride is enough")
	stand.alarmed_at = ai._game_time - stand.RIDE_AFTER - 1.0
	stand.alarm_until = ai._game_time + 10.0
	expect(stand.try_ride(foes(1, town() + Vector2i(-9, 0))) and ai._raid_units.size() >= 3, "while raiders are there others ride")


func _check_tower_and_town() -> void:
	await reset(170.0)
	rival_units([INF_, INF_, INF_, INF_])
	GameManager.players[1]["age"] = 2
	expect(not stand.wants_tower(), "without a raid no early tower")
	stand.hit_place = map.tile_to_world(town() + Vector2i(-10, 4))
	stand.hit_at = ai._game_time
	expect(stand.wants_tower() and ai._plan.towers_wanted() == 1, "a tower where he was hit")
	expect(ai._plan.arrange([B.HOUSE, B.FARM, B.WATCH_TOWER])[0] == B.WATCH_TOWER, "before anything else")
	expect(ai._tile_to_world(stand.tower_tile()).distance_to(stand.hit_place) < 330.0, "beside that place")
	knows(foes(1, town() + Vector2i(-10, 5)))
	expect(not stand.wants_tower(), "not while a raider stands there")
	expect(stand.may_build(B.TOWN_CENTER), "one raider does not stop the second Town Center")
	knows(foes(6, town() + Vector2i(-28, 28)))
	expect(stand.is_pressed() and not stand.may_build(B.TOWN_CENTER), "an army does")


## His way to win is the Site: one rider at his door keeps a detachment, not the army.
func _check_guard_at_home() -> void:
	await reset(500.0)
	GameManager.game_time = maxf(GameManager.game_time, 500.0)
	var men: Array = rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_])
	var rider: Array[UnitBase] = foes(1, town() + Vector2i(-9, 0))
	await step(0.2)
	var site: Node2D = ai._get_sacred_site()
	var owner_before: int = site.owning_player
	site.owning_player = -1
	expect(ai._war._guard_against(rider, men).is_empty(), "whoever does not win by the Site stays at home")
	site.owning_player = 1
	var guard: Array = ai._war._guard_against(rider, men)
	expect(guard.size() >= 2 and guard.size() <= 5, "the owner leaves a few men against one rider (%d)" % guard.size())
	expect(ai._war._guard_against(foes(6, town() + Vector2i(-9, 2)), men).is_empty(), "and everybody against six")
	site.owning_player = owner_before


func _check_save() -> void:
	stand.alarm_until = 123.0
	stand.hit_place = Vector2(5, 6)
	var saved: Dictionary = stand.capture()
	stand.restore({})
	expect(not stand.hit_place.is_finite() and stand.alarm_until < 0.0, "an older save has no alarm")
	stand.restore(saved)
	expect(stand.alarm_until == 123.0 and stand.hit_place == Vector2(5, 6), "the alarm is in the save")
