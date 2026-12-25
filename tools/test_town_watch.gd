extends "res://tools/deck_fixture.gd"
## Soldiers who stand idle in their town go out to raiders on its other side,
## and come back.

const T := UnitData.UnitType
const S := UnitBase.State
const B := BuildingData.BuildingType

var _house: BuildingBase
var _yard: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)


func run_cases() -> void:
	case_name = "town_watch"
	map.fog_of_war.reveal_all()
	_yard = tc.global_position + Vector2(-330, 20)
	_house = _building(B.HOUSE, tc.global_position + Vector2(330, 40))
	expect(UnitBattleSense.tiles_on_ground(_house.global_position - _yard) > 14.0, "fixture: the House stands too near")
	await _a_raid()
	await _an_army()
	await _who_stays()
	await _too_far()
	await _who_ran_home()
	await _who_holds_a_ring()


func _a_raid() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 12, 0, _yard)
	await wait(1.0)
	var posts: Array = men.map(func(man: UnitBase) -> Vector2: return man.global_position)
	var raiders: Array[Node2D] = _strike(3, _house)
	expect(await step_until(func() -> bool: return raiders.all(_hits), 12.0), "fixture: they do not strike")
	expect(men.all(_is_idle), "they go before their player had time")
	expect(await step_until(func() -> bool: return _gone(men).size() > 0, TownWatch.AFTER_SECONDS + 2.0), "nobody goes to the raiders")
	await wait(1.2)
	expect(_gone(men).size() in range(6, 10), "%d go to three raiders" % _gone(men).size())
	expect(await step_until(func() -> bool: return raiders.all(func(raider: Variant) -> bool: return not is_instance_valid(raider) or raider.current_state == S.DEAD), 40.0), "they do not get there")
	expect(await step_until(func() -> bool: return _alive(men).all(_is_idle), 40.0), "they do not come to rest")
	for index: int in men.size():
		if is_instance_valid(men[index]) and men[index].current_state != S.DEAD:
			expect(men[index].global_position.distance_to(posts[index]) < 70.0, "one does not go back to his place: %.0f off" % men[index].global_position.distance_to(posts[index]))
	remove(_alive(men))


## A shrine or the Sacred Site beside a town: who stands in its ring holds it.
func _who_holds_a_ring() -> void:
	var shrine: Node2D = map.shrines[0]
	var before: Array = [shrine.global_position, shrine.state, shrine.owning_player]
	shrine.global_position = _yard
	shrine.state = shrine.SiteState.CAPTURED
	shrine.owning_player = 0
	var guards: Array[Node2D] = _squad(T.INFANTRY, 3, 0, _yard)
	var others: Array[Node2D] = _squad(T.INFANTRY, 3, 0, _yard + Vector2(40, 190))
	expect(others.all(func(man: Node2D) -> bool: return man.global_position.distance_to(_yard) > shrine.get_capture_radius_world()), "fixture: the others stand in the ring")
	var raiders: Array[Node2D] = _strike(1, _house)
	expect(await step_until(func() -> bool: return _gone(others).size() == 3, 15.0), "%d of three free men go to the raider" % _gone(others).size())
	expect(_gone(guards).is_empty(), "%d leave the ring they hold" % _gone(guards).size())
	remove(_alive(guards + others + raiders))
	shrine.global_position = before[0]
	shrine.state = before[1]
	shrine.owning_player = before[2]


## Too many for a raid, or more than there are men: the player decides.
func _an_army() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 12, 0, _yard)
	var raiders: Array[Node2D] = _strike(TownWatch.MOST_RAIDERS + 1, _house)
	expect(await step_until(func() -> bool: return raiders.filter(_hits).size() > TownWatch.MOST_RAIDERS, 15.0), "fixture: they do not strike")
	await wait(TownWatch.AFTER_SECONDS + 2.0)
	expect(men.all(_is_idle), "they run into an army")
	remove(raiders.slice(4))
	remove(men.slice(3))
	await wait(TownWatch.AFTER_SECONDS + 2.0)
	expect(men.slice(0, 3).all(_is_idle), "three go to five")
	remove(men.slice(0, 3) + raiders.slice(0, 4))


func _who_stays() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, 0, _yard)
	var ram: UnitBase = place(T.SIEGE, 0, _yard + Vector2(0, 90))
	men[0].is_resting = true
	men[1].stance = UnitBase.Stance.STAND_GROUND
	UnitBattleSense.run(men[2])
	men[2]._ran_here = true
	var raiders: Array[Node2D] = _strike(1, _house)
	expect(await step_until(func() -> bool: return men[3].current_state != S.IDLE, 18.0), "the one who can go stays")
	expect(_gone(men.slice(0, 3)).is_empty() and _is_idle(ram), "one goes who should not")
	remove(men + raiders + [ram])


func _too_far() -> void:
	var out: BuildingBase = _building(B.HOUSE, tc.global_position + Vector2(0, -500))
	expect(UnitBattleSense.tiles_on_ground(out.global_position - tc.global_position) > TownWatch.TOWN_TILES + 2.0, "fixture: it stands in the town")
	var men: Array[Node2D] = _squad(T.INFANTRY, 6, 0, _yard)
	var raiders: Array[Node2D] = _strike(2, out)
	expect(await step_until(func() -> bool: return raiders.all(_hits), 12.0), "fixture: they do not strike out there")
	await wait(TownWatch.AFTER_SECONDS + 2.0)
	expect(men.all(_is_idle), "they leave the town")
	remove(men + raiders)


## Pulled back into the town: after a while in peace they watch it again.
func _who_ran_home() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 6, 0, _yard)
	var out: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(0, -900))
	await wait(0.5)
	for man: UnitBase in men + [out]:
		man._post = man.global_position
		man._ran_here = true
	await step(TownWatch.RESTED_SECONDS * 0.6)
	expect(men.all(func(man: UnitBase) -> bool: return man._ran_here), "they forget at once that they ran")
	await step(TownWatch.RESTED_SECONDS * 0.8)
	expect(not men.any(func(man: UnitBase) -> bool: return man._ran_here), "in peace at home they never forget it")
	expect(out._ran_here, "out in the field he forgets it")
	var raiders: Array[Node2D] = _strike(2, _house)
	expect(await step_until(func() -> bool: return _gone(men).size() > 0, 18.0), "who ran home once never goes to raiders again")
	remove(men + raiders + [out])


# --- Helpers ---

func _strike(count: int, building: BuildingBase) -> Array[Node2D]:
	var raiders: Array[Node2D] = []
	for index: int in count:
		raiders.append(place(T.INFANTRY, 1, building.global_position + Vector2(70 + 12 * (index % 3), -30 + 12 * index)))
		raiders[-1].command_attack_building(building)
	return raiders


func _squad(type: int, count: int, owner: int, at: Vector2) -> Array[Node2D]:
	var units: Array[Node2D] = []
	for index: int in count:
		units.append(place(type, owner, at + Vector2((index % 4) * 22, (index / 4) * 22)))
	return units


func _hits(unit: UnitBase) -> bool:
	return unit.current_state == S.ATTACKING and UnitBattleSense._strikes(unit, 0)


func _is_idle(unit: UnitBase) -> bool:
	return unit.current_state == S.IDLE


func _gone(units: Array) -> Array:
	return units.filter(func(unit: UnitBase) -> bool: return unit.current_state != S.IDLE)


func _alive(units: Array) -> Array:
	return units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != S.DEAD)


func _building(type: int, at: Vector2) -> BuildingBase:
	var building: BuildingBase = main._spawn_building(type, 0, map.world_to_tile(at))
	expect(building != null, "no room for building %d" % type)
	building.complete_instantly()
	building.max_hp = 99999
	building.hp = 99999
	return building


func step_until(check: Callable, seconds: float) -> bool:
	var left: float = seconds
	while left > 0.0 and not check.call():
		await wait(0.1)
		left -= 0.1
	return check.call()
