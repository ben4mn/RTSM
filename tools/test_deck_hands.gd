extends "res://tools/deck_fixture.gd"
## Sloppy thumbs: strokes that begin on the men or on their button, taps that
## slip slowly, a finger in a melee, a Scout in the way, a near miss of X.

const T := UnitData.UnitType
const S := UnitBase.State
const DOWN := Vector2(6, 58)

var _sel: SelectionManager
var _field: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_hands"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	map.camera.zoom = Vector2.ONE * 1.35
	_field = _open_field()
	await _pull_on_the_men()
	await _frightened_thumb()
	await _pull_on_a_button()
	await _slow_slips()
	await _finger_in_a_melee()
	await _scout_in_the_way()
	await _the_hand_stays()
	await _beside_x()
	await _save_hurt_only_saves()
	await _raid_at_home()
	await _pull_beside_a_resting_thumb()
	await _what_the_line_says()


func _pull_on_the_men() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(90, 0)), place(T.ARCHER, 0, _field + Vector2(45, 80))]
	await _ready_with(men)
	# On one of them.
	var spot: Vector2 = men[0].get_visual_position()
	touch(0, screen_of(spot), true)
	move(0, screen_of(spot), screen_of(spot) + DOWN)
	expect(_marks().plate_shown() == "Fall back", "the plate says '%s'" % _marks().plate_shown())
	touch(0, screen_of(spot) + DOWN, false)
	expect(men.all(_falls_back), "they run to %s" % men[0].move_target)
	expect(line().begins_with("3 fall back."), "the line says '%s'" % line())
	await wait(0.35)
	# Between them, where nobody stands, it is that place.
	_stop(men)
	for index: int in men.size():
		men[index].global_position = _field + [Vector2.ZERO, Vector2(90, 0), Vector2(45, 80)][index]
	await wait(0.4)  # A finger also meets where they stood a moment ago.
	await _ready_with(men)
	var beside: Vector2 = _field + Vector2(42, 14)
	pull(screen_of(beside), DOWN)
	expect(men.all(func(unit: UnitBase) -> bool: return _runs(unit) and unit.move_target.distance_to(beside) < 100.0), "free ground: they run to %s" % men[0].move_target)
	# On the enemy they fight.
	_stop(men)
	for index: int in men.size():
		men[index].global_position = _field + [Vector2.ZERO, Vector2(90, 0), Vector2(45, 80)][index]
	var foe: UnitBase = _dummy(_field + Vector2(-50, -60))
	await _ready_with(men)
	pull(screen_of(foe.get_visual_position()), DOWN)
	expect(men.all(_falls_back), "a pull down on the enemy sends them to %s" % men[0].move_target)
	# Up on the men stays "there next".
	_stop(men)
	await wait(0.35)
	pull(screen_of(men[1].get_visual_position()), Vector2(2, -50))
	expect(not men.any(_runs), "a pull up falls back")
	remove(men + ([foe] as Array[Node2D]))


## In a fight nobody aims: two strokes of a player who lost men by them began
## beside his men and leaned to the side. In peace the same is a look round.
func _frightened_thumb() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(26, 0)), place(T.ARCHER, 0, _field + Vector2(13, 20))]
	var beside := Vector2(-47, -70)
	for case: Array in [[Vector2(-85, 122), false], [Vector2(-70, 104), false], [Vector2(6, 185), false]]:
		await _ready_with(men)
		pull(screen_of(men[0].global_position) + beside, case[0])
		expect(not men.any(_runs), "in peace a stroke of %s is an order" % case[0])
		await wait(0.2)
	var foe: UnitBase = _dummy(_field + Vector2(-60, -30))
	foe.damage = 0.1
	# In sight, but nobody fights yet: a quick look round sent them all home.
	foe.global_position = _field + Vector2(-190, -30)
	await _ready_with(men)
	expect(not _sel.is_peace(), "fixture: he is not in sight")
	for stroke: Vector2 in [Vector2(-85, 122), Vector2(6, 185)]:
		await _ready_with(men)
		pull(screen_of(men[0].global_position) + beside, stroke)
		expect(not men.any(_runs), "with an enemy only in sight a stroke of %s is a retreat" % stroke)
		await wait(0.2)
	foe.global_position = _field + Vector2(-60, -30)
	for case: Array in [[Vector2(-85, 122), true], [Vector2(-70, 104), true], [Vector2(6, 185), true], [Vector2(-120, 80), false], [Vector2(70, -90), false], [Vector2(6, 260), false]]:
		_stop(men)
		await wait(0.5)
		await _ready_with(men)
		var camera: Vector2 = map.camera.position
		pull(screen_of(men[0].global_position) + beside, case[0])
		expect(men.all(_falls_back) == case[1], "in a fight a stroke of %s: they go to %s" % [case[0], men[0].move_target])
		if case[1]:
			await wait(0.35)
			expect(map.camera.position.distance_to(camera) < 30.0, "the view went along by %s" % (map.camera.position - camera))
	remove(men + ([foe] as Array[Node2D]))


func _pull_on_a_button() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(30, 0)), place(T.ARCHER, 0, _field + Vector2(60, 20))]
	await _ready_with(men)
	await wait(0.2)
	var height: float = get_viewport().get_visible_rect().size.y
	# Army lies above Build, so the stroke ends there.
	var build: Vector2 = Vector2(center(&"army:all").x + 8, center(&"pad:build").y)
	for case: Array in [[&"army:all", build, 3], [&"army:archer", center(&"army:archer") + Vector2(-9, 44), 1],
			[&"army:infantry", Vector2(center(&"army:infantry").x + 4, height), 2]]:
		_stop(men)
		_sel.select_many(men)
		await _stroke(case[0], case[1], 0.18, "Fall back")
		expect(deck.bar_name == &"", "%s: the button below opened a bar" % case[0])
		expect(men.filter(_falls_back).size() == case[2], "%s: %d fall back, %s" % [case[0], men.filter(_falls_back).size(), men.map(func(unit: UnitBase) -> Vector2: return unit.move_target)])
		expect(_sel.selected.is_empty(), "%s: in peace %d stay in the hand" % [case[0], _sel.selected.size()])
	# A slip, a slow stroke, one that comes back, one that leans too far: they are only picked.
	for case: Array in [["a slip", Vector2(4, 20), 0.1], ["a slow stroke", Vector2(2, 50), 0.75], ["a slanted one", Vector2(50, 50), 0.1]]:
		_stop(men)
		await _stroke(&"army:archer", center(&"army:archer") + case[1], case[2])
		expect(_sel.selected == [men[2]] and not _runs(men[2]) and not men[2].attack_move, "%s on Archers is an order" % case[0])
	_stop(men)
	_sel.deselect_all()
	await _stroke(&"army:all", center(&"army:all") + Vector2(3, 27), 0.1)
	expect(_sel.selected.size() == 3 and not men.any(_runs), "a slip on Army must pick them and no more")
	await wait(0.15)
	touch(0, center(&"army:infantry"), true)
	move(0, center(&"army:infantry"), center(&"army:infantry") + Vector2(0, 45))
	expect((_marks()).card_plate_shown(), "no plate over the button")
	move(0, center(&"army:infantry") + Vector2(0, 45), center(&"army:infantry") + Vector2(0, 5))
	expect(not (_marks()).card_plate_shown(), "the plate stays when he comes back")
	touch(0, center(&"army:infantry") + Vector2(0, 5), false)
	expect(not men.any(_runs), "a stroke that was called off is an order")
	# Over the edge below the pad: no march to the bottom of the screen.
	await _stroke(&"army:infantry", Vector2(center(&"army:infantry").x + 40, height - 1.0), 0.8)
	expect(not men.any(func(unit: UnitBase) -> bool: return unit.current_state == S.MOVING), "a slow slip off the pad marches")
	# A drag onto the map still sends them there.
	var goal: Vector2 = open_ground()
	var there: Vector2 = world_of(goal)
	await drag_card(&"army:archer", goal)
	expect(men[2].attack_move and men[2].move_target.distance_to(there) < 90.0, "a drag onto the map no longer sends them")
	# A pause: nothing happens.
	_stop(men)
	touch(0, center(&"army:all"), true)
	move(0, center(&"army:all"), center(&"army:all") + Vector2(0, 45))
	main._on_pause_requested()
	touch(0, center(&"army:all") + Vector2(0, 45), false)
	main._on_resume_requested()
	expect(not men.any(_runs) and not _marks().card_plate_shown(), "a pull went on under the pause")
	remove(men)


## A thumb of somebody who holds the phone in two hands.
func _slow_slips() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, _field)
	await _ready_with([man])
	var spot: Vector2 = screen_of(_field + Vector2(-140, 50))
	for case: Array in [["14 units in 0.3 s", [[0.14, Vector2(5, 7)], [0.1, Vector2(7, 12)], [0.06, Vector2(7, 12)]], true],
			["13 units in 0.23 s", [[0.12, Vector2(7, 2)], [0.07, Vector2(13, 3)], [0.04, Vector2(13, 3)]], true],
			["19 units in 0.5 s", [[0.2, Vector2(12, 4)], [0.2, Vector2(18, 6)], [0.1, Vector2(18, 6)]], true],
			["a slip after it rested", [[0.38, Vector2(2, 1)], [0.08, Vector2(12, 9)]], true],
			["19 units in 0.9 s", [[0.2, Vector2(12, 4)], [0.7, Vector2(18, 6)]], false]]:
		man.command_stop()
		_sel.select_single(man)
		await wait(0.4)
		var goal: Vector2 = world_of(spot)
		var at: Vector2 = spot
		touch(0, at, true)
		for part: Array in case[1]:
			await wait(part[0])
			move(0, at, spot + part[1])
			at = spot + part[1]
		touch(0, at, false)
		expect(man.attack_move == case[2] and _sel.selected.is_empty() == case[2], "%s: %s" % [case[0], "no order" if case[2] else "an order"])
		if case[2]:
			expect(man.move_target.distance_to(goal) < 60.0, "%s: he goes to another place" % case[0])
	remove([man])


func _finger_in_a_melee() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(-20, 20))]
	var foe: UnitBase = _dummy(_field + Vector2(30, 0))
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 1, map.world_to_tile(_field + Vector2(150, 0)))
	house.complete_instantly()
	await _ready_with(men)
	var beside: Vector2 = foe.get_visual_position() + Vector2(0, 28)
	# They only stand there: 38 units on the screen beside him is the ground.
	_stop(men)
	tap_at(screen_of(beside))
	expect(men[0].attack_move, "without a fight 38 units beside an enemy is not the ground")
	_stop(men)
	_sel.select_many(men)
	men[0].command_attack(foe, false, false)
	tap_at(screen_of(beside))
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_target == foe), "in the melee a tap 38 units beside the enemy misses him")
	# Far from the fight nothing changes, and a building with nobody near is the building.
	tap_at(screen_of(house.global_position + Vector2(0, -12)))
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_building_target == house), "a tap on a building is something else")
	# An enemy under the roof's edge, fought by a man beside him.
	foe.global_position = house.global_position + Vector2(-10, -30)
	men[0].global_position = house.global_position + Vector2(-60, 20)
	foe.damage = 1.0
	await wait(0.4)
	_sel.select_many(men)
	men[0].command_attack(foe, false, false)
	await frames(2)
	tap_at(screen_of(foe.get_visual_position() + Vector2(0, -14)))
	expect(men[1].attack_target == foe, "a tap on a soldier before the roof hits the building")
	main._player_buildings[1].erase(house)
	house.free()
	remove(men + ([foe] as Array[Node2D]))


func _scout_in_the_way() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(20, 20))]
	var scout: UnitBase = place(T.SCOUT, 0, _field + Vector2(-150, 30))
	scout.command_stop()
	scout.set_process(false)
	await _ready_with(men)
	var body: Vector2 = scout.get_visual_position() + Vector2(4, -14)
	tap_at(screen_of(body))
	expect(_sel.selected == [scout] and not men[0].attack_move, "a tap on the Scout sends the army there: %s" % [_sel.selected])
	_sel.select_many(men)
	tap_at(screen_of(scout.get_visual_position() + Vector2(50, 20)))
	expect(_sel.selected.is_empty() and men[0].attack_move, "the ground beside the Scout picks him")
	# He rides on under a slow finger.
	_stop(men)
	_sel.select_many(men)
	touch(0, screen_of(body), true)
	scout.global_position += Vector2(90, 0)
	await frames(2)
	touch(0, screen_of(body), false)
	expect(_sel.selected == [scout], "he rode on and the army marches after him")
	# One Scout is in your hand, the other one is tapped.
	var other: UnitBase = place(T.SCOUT, 0, _field + Vector2(-100, -90))
	other.command_stop()
	await frames(3)
	tap_at(screen_of(other.get_visual_position() + Vector2(0, -12)))
	expect(_sel.selected == [other], "the second Scout cannot be picked")
	# An enemy under the finger comes first.
	var foe: UnitBase = _dummy(other.global_position + Vector2(8, 4))
	await frames(3)
	_sel.select_many(men)
	tap_at(screen_of(foe.get_visual_position() + Vector2(0, -10)))
	expect(_sel.selected == men and men[0].attack_target == foe, "the Scout hides an enemy")
	remove(men + ([scout, other, foe] as Array[Node2D]))


## Whoever comes up to them stays out of your hand, and Army says so.
func _the_hand_stays() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.ARCHER, 0, _field + Vector2(30, 0))]
	await _ready_with([])
	tap(&"army:all")
	expect(_same(_sel.selected, men), "Army picks %d" % _sel.selected.size())
	snap()
	expect(card(&"army:all").look == DeckCard.Look.PICKED, "with all of them in hand Army is not framed")
	var new: Array[Node2D] = [place(T.INFANTRY, 0, _field + Vector2(0, 60)), place(T.ARCHER, 0, _field + Vector2(-40, 0))]
	await wait(0.6)
	expect(_same(_sel.selected, men), "new men changed the hand: %d" % _sel.selected.size())
	expect(card(&"army:all").badge == "4" and card(&"army:all").look != DeckCard.Look.PICKED, "Army says %s and is framed" % card(&"army:all").badge)
	tap(&"army:all")
	expect(_same(_sel.selected, men + new), "one more tap picks %d of 4" % _sel.selected.size())
	await wait(0.15)
	tap(&"army:archer")
	new.append(place(T.ARCHER, 0, _field + Vector2(20, 50)))
	await wait(0.6)
	expect(_same(_sel.selected, [men[1], new[1]]) and card(&"army:archer").badge == "3" and card(&"army:archer").look != DeckCard.Look.PICKED, "Archers: %d in hand, the card says %s" % [_sel.selected.size(), card(&"army:archer").badge])
	(men[1] as UnitBase).take_damage(9999.0)
	await frames(4)
	expect(_sel.selected == [new[1]], "who dies stays in the hand")
	remove([men[0]] + new)


## X is exactly its cell: beside it the finger means the map.
func _beside_x() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(20, 20))]
	await _ready_with(men)
	await wait(0.3)
	var x: Rect2 = card(&"pad:back").get_global_rect()
	# On its left Save hurt may still stand after the fight before.
	tap_at(Vector2(x.end.x + 12, x.get_center().y))
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "a tap 12 beside X is neither X nor an order")
	_stop(men)
	await _ready_with(men)
	await wait(0.3)
	# A thumb is never quite still.
	var edge := Vector2(x.position.x + 3, x.get_center().y)
	touch(0, edge, true)
	move(0, edge, edge + Vector2(-4, -3))
	touch(0, edge + Vector2(-4, -3), false)
	expect(_sel.selected.is_empty(), "a tap just inside X that slips a little does nothing")
	# With nobody picked and no bar its place is the map's, a moment after it went.
	snap()
	expect(deck.owns_point(x.get_center()), "a late tap on X falls through to the map")
	await wait(0.8)
	expect(not deck.owns_point(x.get_center()), "X takes touches when it is not there")
	remove(men)


## It sends the hurt home and changes nothing else.
func _save_hurt_only_saves() -> void:
	var meet: RallyMode = main.rally_mode
	var men: Array[Node2D] = []
	for index: int in 5:
		men.append(place(T.INFANTRY, 0, _field + Vector2(index * 24, 0)))
	await _ready_with(men)
	meet.set_mode(RallyMode.Mode.ARMY)
	for index: int in 3:
		men[index].hp = men[index].max_hp * 0.2
	snap()
	await wait(0.15)
	tap(&"army:hurt")
	expect(line() == "3 hurt run home to heal", "the line says '%s'" % line())
	await wait(0.9)
	expect(meet.mode == RallyMode.Mode.ARMY and line() != TrainOrders.RUNS_HOME, "Save hurt changes Meet: '%s'" % line())
	expect(meet.place_now().distance_to(_field) < 200.0, "new soldiers go to the hurt men")
	# The rest fall back, step by step into the town: Meet stays.
	tap(&"army:all")
	await wait(0.1)
	for step: int in 8:
		_sel.select_single(men[4])
		pull(screen_of(men[4].get_visual_position()), DOWN)
		await wait(0.5)
	expect(_runs_home(men[4]), "again and again they do not reach the town: %s" % men[4].move_target)
	expect(meet.mode == RallyMode.Mode.ARMY, "falling back changed Meet")
	remove(men)
	# Enemies are at home.
	var hurt: UnitBase = place(T.INFANTRY, 0, _field)
	hurt.hp = hurt.max_hp * 0.2
	var raider: UnitBase = _dummy(tc.global_position + Vector2(130, 60))
	raider.damage = 5.0
	await _ready_with([hurt])
	await wait(0.15)
	tap(&"army:hurt")
	expect(line() == "1 hurt runs home. Enemies are there.", "with raiders at home it says '%s'" % line())
	remove([hurt, raider])


## In a fight a tap towards the town means run, but not into raiders.
func _raid_at_home() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(0, 24))]
	var foe: UnitBase = _dummy(_field + Vector2(60, 0))
	foe.damage = 1.0
	await _ready_with(men)
	var army: ArmyOrders = main.deck_orders.handlers[&"army"]
	var home: Vector2 = tc.global_position + Vector2(100, 60)
	expect(not army._runners(home).is_empty(), "home does not lead away from the fight")
	var raiders: Array[Node2D] = [_dummy(home + Vector2(60, 20)), _dummy(home + Vector2(90, 0))]
	for raider: UnitBase in raiders:
		raider.damage = 1.0
	await frames(2)
	expect(army._runners(home).is_empty(), "they would run into the raiders without fighting")
	# More of the enemies they fight stand behind the first: back is still back.
	raiders[0].global_position = _field + Vector2(330, 0)
	raiders[1].global_position = _field + Vector2(360, 30)
	await frames(2)
	expect(not army._runners(_field + Vector2(-190, 20)).is_empty(), "with more enemies ahead a step back is no longer a run")
	remove(men + raiders + ([foe] as Array[Node2D]))


func _pull_beside_a_resting_thumb() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, _field)
	await _ready_with([man])
	var zoom: float = map.camera.zoom.x
	var camera: Vector2 = map.camera.position
	var goal: Vector2 = _field + Vector2(150, 60)
	touch(0, screen_of(_field + Vector2(-200, 90)), true)
	await wait(0.4)
	var from: Vector2 = screen_of(goal)
	touch(1, from, true)
	move(1, from, from + DOWN * 0.5)
	move(1, from + DOWN * 0.5, from + DOWN)
	expect(_marks().plate_shown() == "Run", "the second thumb gets no plate")
	touch(1, from + DOWN, false)
	expect(_runs(man) and man.move_target.distance_to(goal) < 70.0, "a pull beside a resting thumb is lost")
	expect(is_equal_approx(map.camera.zoom.x, zoom) and map.camera.position == camera, "the view moved")
	# A slipped tap is a tap there too, a pinch is still a pinch.
	man.command_stop()
	_sel.select_single(man)
	pull(from, Vector2(15, 6), 1)
	expect(man.attack_move, "a slipped tap beside a resting thumb is lost")
	man.command_stop()
	touch(1, from, true)
	for part: int in 6:
		move(1, from + Vector2(part * 15, 0), from + Vector2(part * 15 + 15, 0))
	touch(1, from + Vector2(90, 0), false)
	touch(0, screen_of(_field + Vector2(-200, 90)), false)
	expect(man.current_state == S.IDLE and not is_equal_approx(map.camera.zoom.x, zoom), "a pinch is an order or does not zoom")
	map.reset_zoom()
	remove([man])


func _what_the_line_says() -> void:
	var riders: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(0, 24))]
	var foe: UnitBase = _dummy(_field + Vector2(50, 0))
	foe.damage = 1.0
	await _ready_with(riders)
	tap_at(screen_of(_field + Vector2(170, 110)))
	expect(line() == "2 march and fight.", "Warriors sent past a melee: '%s'" % line())
	await look_at_place(tc.global_position)
	_stop(riders)
	remove([foe])
	_sel.select_many(riders)
	tap_at(open_ground())
	expect(line() == "2 march there.", "nobody of them is on the screen and the line says '%s'" % line())
	remove(riders)


# --- Helpers ---

func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


func _all(units: Array, check: Callable) -> bool:
	return not units.is_empty() and units.all(check)


func _marks() -> OrderMarks:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders).marks


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == S.MOVING and not unit.attack_move


## About ten tiles nearer to the town, not all the way.
func _falls_back(unit: UnitBase) -> bool:
	var nearer: float = FieldOrders.tiles_between(unit.global_position, tc.global_position) - FieldOrders.tiles_between(unit.move_target, tc.global_position)
	return _runs(unit) and nearer > 4.0 and nearer < 15.0 and not _runs_home(unit)


func _runs_home(unit: UnitBase) -> bool:
	return _runs(unit) and unit.move_target.distance_to(tc.global_position) < 330.0


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


## An enemy who does nothing and does not fall.
func _dummy(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.damage = 0.0
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	return foe


func _ready_with(men: Array) -> void:
	var nodes: Array[Node2D] = []
	nodes.assign(men)
	await look_at_place(_field)
	_sel.select_many(nodes)
	await frames(4)
	main.deck_orders.refresh()


## From the middle of a card to a point in so many real seconds.
func _stroke(id: StringName, to: Vector2, seconds: float, plate: String = "") -> void:
	await wait(0.1)
	var from: Vector2 = center(id)
	touch(0, from, true)
	for part: int in 6:
		await wait(seconds / 6.0)
		move(0, from.lerp(to, part / 6.0), from.lerp(to, (part + 1) / 6.0))
	if plate != "":
		expect(_marks().card_plate_shown(), "%s: no plate over the button" % id)
	touch(0, to, false)
	await frames(2)


## Open ground far from both towns, with room around it.
func _open_field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-7, 8):
				for y: int in range(-3, 4):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position
