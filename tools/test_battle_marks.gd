extends "res://tools/deck_fixture.gd"
## What the player reads off a fight: the target he gave, the reach of arrows,
## one word before a Town Center, bars that do not cover each other, and hints
## that end with the deed.

const T := UnitData.UnitType
const B := BuildingData.BuildingType

var _men: Array = []


func _init() -> void:
	case_name = "battle_marks"


func run_cases() -> void:
	await wait(0.4)
	var ground: Vector2 = world_of(open_ground())
	for index: int in 4:
		_men.append(place(T.INFANTRY, 0, ground + Vector2(-90, index * 30 - 45)))
	await _given_target(ground)
	await _bars(ground)
	await _arrows()
	await _learned()


func marks() -> BattleMarks:
	return map.get_node("BattleMarks")


func pick_men() -> void:
	var chosen: Array[Node2D] = []
	chosen.assign(_men)
	map.selection_mgr.select_many(chosen)


func strong(unit: UnitBase) -> UnitBase:
	unit.max_hp = 100000.0
	unit.hp = unit.max_hp
	return unit


func _given_target(ground: Vector2) -> void:
	var foes: Array = [strong(place(T.INFANTRY, 1, ground + Vector2(60, -40))), strong(place(T.INFANTRY, 1, ground + Vector2(60, 50)))]
	for foe: UnitBase in foes:
		foe.damage = 0.0
	await look_at_place(ground)
	await wait(0.5)
	expect(marks().given_targets().is_empty(), "nobody was told anything, and somebody wears the mark")
	pick_men()
	await wait(0.3)
	tap_at(screen_of(foes[0].get_visual_position()))
	await wait(0.5)
	expect(marks().given_targets() == [foes[0]] and foes[0].is_given_target and not foes[1].is_given_target, "the mark is on %s" % [marks().given_targets()])
	expect(foes[0].wants_health_bar(), "his health is not shown")
	tap_at(screen_of(foes[1].get_visual_position()))
	await wait(0.5)
	expect(marks().given_targets() == [foes[1]] and not foes[0].is_given_target, "a new order leaves the old mark")
	foes[1].take_damage(1000000.0)
	await wait(0.6)
	expect(marks().given_targets().is_empty(), "he fell and is still marked")
	await wait(0.6)
	expect(not foes[0].is_given_target, "whom they pick themselves is marked")
	remove([foes[0]])
	# They run from their last target: its mark is wiped from the ground.
	var last: UnitBase = strong(place(T.INFANTRY, 1, ground + Vector2(60, 50)))
	last.damage = 0.0
	pick_men()
	await wait(0.8)
	tap_at(screen_of(last.get_visual_position()))
	await wait(0.5)
	expect(marks().given_targets() == [last], "the last target is not marked")
	var drawn: Array[int] = [0]
	var count: Callable = func() -> void: drawn[0] += 1 if marks().given_targets().is_empty() else 0
	marks().draw.connect(count)
	main._dispatch_unit_movement(_men, map.world_to_tile(ground + Vector2(-200, 0)), false, false, false)
	marks().note_order(TapRules.Order.RUN, null)
	await frames(3)
	expect(marks().given_targets().is_empty() and drawn[0] > 0, "nobody goes for him, and the mark stays on the map")
	marks().draw.disconnect(count)
	remove([last])


func _bars(ground: Vector2) -> void:
	var crowd: Array = []
	for index: int in 5:
		var foe: UnitBase = strong(place(T.INFANTRY, 1, ground + Vector2(200 + index * 4, index * 2)))
		foe.hp *= 0.4 + 0.1 * index
		foe.damage = 0.0
		crowd.append(foe)
	marks()._look()
	var shown: Array = crowd.filter(func(foe: UnitBase) -> bool: return foe._health_bar_shown())
	expect(shown.size() >= 1 and shown.size() < crowd.size(), "%d of 5 bars in one place" % shown.size())
	for one: UnitBase in shown:
		for other: UnitBase in shown:
			expect(one == other or not one.bar_rect().intersects(other.bar_rect()), "two bars cover each other")
	expect(UnitBase.health_color(0, 1.0) != UnitBase.health_color(1, 1.0) and UnitBase.health_color(0, 0.1) != UnitBase.health_color(1, 0.1), "one cannot see whose bar it is")
	# From far away: bad wounds only, and yours to be saved before theirs.
	var zoom: float = UnitBase.marker_inverse_zoom
	var mine: UnitBase = strong(place(T.INFANTRY, 0, ground + Vector2(202, 1)))
	mine.damage = 0.0
	mine.hp = mine.max_hp * 0.3
	crowd[0].hp = crowd[0].max_hp * 0.05
	UnitBase.marker_inverse_zoom = 2.0
	expect(not crowd[4].wants_health_bar() and crowd[0].wants_health_bar() and mine.wants_health_bar(), "a scratch has a bar from far away, or a bad wound none")
	marks()._look()
	expect(mine._health_bar_shown(), "an enemy's bar covers the man to be saved")
	UnitBase.marker_inverse_zoom = zoom
	remove(crowd + [mine])


func _arrows() -> void:
	var town: BuildingBase = main._player_buildings[1].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	var edge: Vector2 = town.global_position + Vector2(-town.tower_attack_range - BattleMarks.COMES_NEAR - 30.0, 0)
	for man: UnitBase in _men:
		strong(man).position = edge + Vector2(0, 30 * _men.find(man))
		man.command_stop()
	await look_at_place(town.global_position)
	map.selection_mgr.deselect_all()
	await wait(0.5)
	expect(marks().arrows.is_empty(), "rings without soldiers picked, and nobody near")
	_men[0].position = town.global_position + Vector2(-town.tower_attack_range - BattleMarks.COMES_NEAR + 20.0, 0)
	_men[0].command_stop()
	await wait(0.5)
	expect(marks().arrows.size() == 1, "one comes near, and nothing shows how far the arrows reach")
	_men[0].position = edge
	_men[0].command_stop()
	pick_men()
	await wait(0.5)
	expect(marks().arrows.any(func(ring: Array) -> bool: return ring[0] == town.global_position and is_equal_approx(ring[1], town.tower_attack_range)), "the reach of the Town Center is not drawn: %s" % [marks().arrows])
	tap_at(screen_of(Garrison.footprint_center(town)))
	await frames(3)
	expect(line() == SoldierAdvice.ARROWS, "the line says %s" % line())
	expect(_men.all(func(man: UnitBase) -> bool: return man.attack_building_target == town), "the order does not stand")
	expect(marks().given_targets() == [town], "the Town Center is not marked")
	deck.say("", 0.0)
	tap_at(screen_of(Garrison.footprint_center(town)))
	await frames(3)
	expect(line() != SoldierAdvice.ARROWS, "it is said twice")


## What he does by himself is not taught afterwards.
func _learned() -> void:
	GameManager.lessons_left.assign(GuidedStart.MOMENTS)
	map.selection_mgr.order_given.emit(TapRules.Order.BACK, null)
	expect(GameManager.lessons_left == [GuidedStart.HURT, GuidedStart.STORM], "he pulled down, and it is still to come: %s" % [GameManager.lessons_left])
	map.selection_mgr.order_given.emit(TapRules.Order.STORM, null)
	expect(GameManager.lessons_left == [GuidedStart.HURT], "he attacked all the way: %s" % [GameManager.lessons_left])
