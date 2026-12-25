extends "res://tools/deck_fixture.gd"
## Picking, sending and looking as a thumb does it: whom a tap means, where a
## jump of the view ends, who falls back which way and what a rest means.

const T := UnitData.UnitType
const S := UnitBase.State
const UP := Vector2(3, -56)
const DOWN := Vector2(4, 58)

var _sel: SelectionManager
var _field: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 2.0


func run_cases() -> void:
	case_name = "deck_reach"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_field = _open_field()
	await _own_men()
	await _enemies()
	await _where_a_jump_ends()
	await _the_type_with_the_eye()
	await _after_save_hurt()
	await _two_thumbs_fall_back()
	await _the_view_and_the_fight()
	await _around_the_enemy()
	await _a_resting_finger()
	await _the_shrine_first()
	await _the_ground_beside_the_buttons()
	await _marks_of_the_small_map()


func _own_men() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(70, 10)), place(T.ARCHER, 0, _field + Vector2(-90, 30)),
		place(T.INFANTRY, 0, _field + Vector2(900, 0))]
	await _ready_with([men[2]])
	# Another one is picked: a tap on him picks him, and nobody marches.
	tap_at(_body(men[0]))
	expect(_sel.selected == [men[0]] and men[2].current_state == S.IDLE, "a tap on my own man: %s" % [_sel.selected])
	# The second tap takes his kind around him.
	await wait(0.15)
	tap_at(_body(men[0]))
	expect(_sel.selected.size() == 2 and men[1] in _sel.selected, "a second tap picks %s" % [_sel.selected])
	# The ground beside one of the picked is ground.
	tap_at(screen_of(men[1].get_visual_position()) + Vector2(30, 18))
	expect(_sel.selected.is_empty() and men[0].attack_move, "30 units beside a picked man is no longer the ground")
	_stop(men)
	# An enemy under the finger, or a fight right there: that is an order.
	var foe: UnitBase = _dummy(men[2].global_position + Vector2(8, 6))
	await _ready_with([men[0], men[1]])
	tap_at(_body(foe))
	expect(men[0].attack_target == foe, "my own man hides the enemy")
	remove(men + ([foe] as Array[Node2D]))


func _enemies() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, _field + Vector2(-120, 40))
	var foe: UnitBase = _dummy(_field)
	var scout: UnitBase = place(T.SCOUT, 1, _field + Vector2(14, 0))
	scout.command_stop()
	scout.set_process(false)
	await _ready_with([man])
	tap_at(screen_of(scout.get_visual_position()) + Vector2(2, -8))
	expect(man.attack_target == foe, "the Scout beside him takes the tap: %s" % man.attack_target)
	man.command_stop()
	tap_at(screen_of(foe.get_visual_position()) + Vector2(-31, 6))
	expect(man.attack_target == foe, "31 units beside him misses")
	man.command_stop()
	tap_at(screen_of(foe.get_visual_position()) + Vector2(60, 30))
	expect(man.attack_target == null and man.attack_move, "60 units beside him is still he")
	# A building is its picture; a man before it comes first.
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 1, map.world_to_tile(_field + Vector2(90, 90)))
	house.complete_instantly()
	await _ready_with([man])
	tap_at(screen_of(house.global_position + Vector2(0, -14)))
	expect(man.attack_building_target == house, "a tap on the house misses it")
	man.command_stop()
	_sel.select_single(man)
	var beside := Vector2.INF
	for off: int in range(20, 90):
		var at: Vector2 = house.global_position + Vector2(0, off)
		if not _sel._is_touch_on_building_facade(house, at):
			beside = at + Vector2(0, 8)
			break
	tap_at(screen_of(beside))
	expect(man.attack_building_target == null and man.attack_move, "the ground below the house is the house")
	man.command_stop()
	foe.global_position = beside + Vector2(0, 14)
	man.global_position = beside + Vector2(-90, 20)
	await wait(0.3)
	man.command_stop()
	_sel.select_single(man)
	tap_at(screen_of(beside + Vector2(0, -12)))
	expect(man.attack_target == foe, "the man before the house does not come first: %s, %s" % [man.attack_target, man.attack_building_target])
	main._player_buildings[1].erase(house)
	house.free()
	remove([man, foe, scout])


func _where_a_jump_ends() -> void:
	var look: LookRules = main.deck_orders.handlers[&"pad"].look
	for bar: StringName in [&"", &"train"]:
		if bar != &"":
			deck.open_bar(bar)
		for at: Vector2 in [tc.global_position, _field]:
			main._on_minimap_clicked(at)
			map.camera.force_update_scroll()
			var spot: Vector2 = screen_of(at)
			expect(spot.distance_to(look.free_part().get_center()) < 3.0 and not deck.owns_point(spot), "with '%s' open the view ends at %s, the free part is %s" % [bar, spot, look.free_part()])
	deck.close_bar()


func _the_type_with_the_eye() -> void:
	var men: Array[Node2D] = [place(T.ARCHER, 0, _field), place(T.ARCHER, 0, _field + Vector2(30, 0)), place(T.INFANTRY, 0, tc.global_position + Vector2(140, 130))]
	await look_at_place(tc.global_position)
	_sel.deselect_all()
<<<<<<< HEAD
	await wait(0.3)
	expect(card(&"army:archer").is_visible_in_tree(), "with nobody picked the types are not there")
=======
	# Save hurt goes a moment after the fight before.
	await wait(SquadPad.HURT_LINGERS_MSEC / 1000.0 + 0.5)
	expect(card(&"army:archer").is_visible_in_tree() and not card(&"army:hurt").visible, "with nobody picked the types are not there")
>>>>>>> r6-hand
	var camera: Vector2 = map.camera.position
	# A drag from it sends them and leaves the view where it is.
	var goal: Vector2 = open_ground()
	await drag_card(&"army:archer", goal)
	expect(_sel.selected.is_empty() and men[0].attack_move and map.camera.position == camera, "a drag from the button moved the view")
	_stop(men)
	await wait(0.3)
	# Two thumbs: Archers is down, the map tap lifts. The view must stay.
	touch(0, center(&"army:archer"), true)
	tap_at(goal, 1)
	touch(0, center(&"army:archer"), false)
	expect(men[0].attack_move and map.camera.position == camera, "two thumbs: the view moved or nobody marches")
	_stop(men)
	_sel.deselect_all()
	await wait(0.3)
	touch(0, center(&"army:archer"), true)
	expect(_sel.selected.size() == 2 and map.camera.position == camera, "Archers does not pick when the finger lands, or moves the view under it")
	touch(0, center(&"army:archer"), false)
	expect(map.camera.position != camera and _sel.selected.size() == 2 and _sel.is_picked_in_view(), "nobody in view: the tap does not go there")
	remove(men)


## One thumb rests on the map, the other pulls on Army: lifting the first must
## not send them somewhere else.
func _two_thumbs_fall_back() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(24, 0))]
	await _ready_with(men)
	touch(1, open_ground(), true)
	await _stroke(&"army:all")
	var stop: Vector2 = men[0].move_target
	expect(men.all(_runs), "with a thumb on the map they do not fall back")
	touch(1, open_ground(), false)
	expect(men[0].move_target == stop and men.all(_runs), "the resting thumb sent them elsewhere")
	remove(men)


## The view comes after a fight that leaves the middle.
func _the_view_and_the_fight() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(24, 0))]
	await _ready_with(men)
	var look: LookRules = main.deck_orders.handlers[&"pad"].look
	look.show(_field + Vector2(260, 0))
	look.go_along(_units(men))
	var foe: UnitBase = _dummy(_field + Vector2(20, 24))
	expect(await step_until(func() -> bool: return screen_of(men[0].global_position).distance_to(look.free_part().get_center()) < 180.0, 4.0), "the fight stays at the edge")
	remove(men + ([foe] as Array[Node2D]))


func _units(men: Array[Node2D]) -> Array[UnitBase]:
	var units: Array[UnitBase] = []
	units.assign(men)
	return units


func _after_save_hurt() -> void:
	var men: Array[Node2D] = []
	for index: int in 5:
		men.append(place(T.INFANTRY, 0, _field + Vector2(index * 24, 0)))
	await look_at_place(tc.global_position)
	_sel.deselect_all()
	tap(&"army:all")
	await wait(0.2)
	tap(&"army:all")
	await wait(0.2)
	men[0].hp = men[0].max_hp * 0.2
	men[1].hp = men[1].max_hp * 0.2
	await wait(0.3)
	var camera: Vector2 = map.camera.position
	tap(&"army:hurt")
	await wait(2.0)
	expect(men[0].global_position.distance_to(_field) > 60.0, "the hurt do not run")
	expect(map.camera.position.distance_to(camera) < 20.0, "the view goes with the hurt")
	remove(men)


func _around_the_enemy() -> void:
	# He stands on the way home, close by.
	var home: Vector2 = tc.global_position
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(24, 0))]
	var foe: UnitBase = _dummy(_field + (home - _field).normalized() * 220.0)
	foe.damage = 1.0
	await _ready_with(men)
	pull(_body(men[0]), DOWN)
	expect(men.all(_runs), "they do not run")
	var first: Vector2 = men[0].move_target
	expect(FieldOrders.tiles_between(first, foe.global_position) >= FallBack.ENEMY_TILES - 1.5, "they fall back into the enemy: %.1f tiles" % FieldOrders.tiles_between(first, foe.global_position))
	expect(FieldOrders.tiles_between(first, _field) < 15.0, "that is no short step: %.1f tiles" % FieldOrders.tiles_between(first, _field))
	# Again: from there on, and on Army the same.
	await wait(0.3)
	await _stroke(&"army:all")
	expect(FieldOrders.tiles_between(men[0].move_target, home) < FieldOrders.tiles_between(first, home) - 3.0, "again leads no farther")
	# He arrives and fights who follows.
	remove([foe])
	expect(await step_until(func() -> bool: return men[0].current_state == S.IDLE, 25.0), "they never stop")
	var chaser: UnitBase = _dummy(men[0].global_position + Vector2(50, 10))
	expect(await step_until(func() -> bool: return men[0].attack_target == chaser, 4.0), "they do not fight who follows")
	remove(men + ([chaser] as Array[Node2D]))


func _a_resting_finger() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(24, 0))]
	await _ready_with(men)
	var first: Vector2 = _field + Vector2(170, 60)
	var second: Vector2 = _field + Vector2(-170, 60)
	tap_at(screen_of(first))
	var goal: Vector2 = men[0].move_target
	await wait(0.2)
	_sel.select_many(men)
	var spot: Vector2 = screen_of(second)
	touch(0, spot, true)
	await wait(0.25)
	expect(_marks().plate_shown() == "" and _sel._rests_for_next(), "after 0.25 s the plate says '%s', ring %s" % [_marks().plate_shown(), _sel._rests_for_next()])
	await wait(0.25)
	expect(_marks().plate_shown() == "Next", "after 0.5 s the plate says '%s'" % _marks().plate_shown())
	touch(0, spot, false)
	expect(men[0].move_target == goal and men[0].queued_orders.size() == 1 , "a rest is not Next: %s" % [men[0].queued_orders])
	await wait(1.0)
	expect(_marks().plate_shown() == "", "the plate stays")
	# It moves after the rest: a box.
	_stop(men)
	_sel.select_single(men[0])
	var corner: Vector2 = screen_of(men[0].global_position + Vector2(-70, -70))
	touch(0, corner, true)
	await wait(0.8)
	for part: int in 5:
		move(0, corner + Vector2(part * 40, part * 32), corner + Vector2(part * 40 + 40, part * 32 + 32))
	touch(0, corner + Vector2(200, 160), false)
	expect(_sel.selected.size() == 2 and men[0].queued_orders.is_empty() and men[0].current_state == S.IDLE, "hold and drag is no longer the box: %s, %s" % [_sel.selected, men.map(func(unit: UnitBase) -> Vector2: return screen_of(unit.global_position) - corner)])
	# On my own man it stays a slow tap.
	_sel.select_single(men[0])
	await wait(0.2)
	touch(0, _body(men[1]), true)
	await wait(0.8)
	expect(_marks().plate_shown() == "", "over my own man the plate says '%s'" % _marks().plate_shown())
	touch(0, _body(men[1]), false)
	expect(_sel.selected == [men[1]], "a slow tap on my own man: %s" % [_sel.selected])
	remove(men)


func _the_shrine_first() -> void:
	var shrine: Node2D = map.shrines[0]
	var at: Vector2 = shrine.global_position
	var men: Array[Node2D] = [place(T.INFANTRY, 0, at + Vector2(20, 10)), place(T.INFANTRY, 0, at + Vector2(-20, 14))]
	await look_at_place(at)
	_sel.select_many(men)
	# On a slow machine they have taken it by now.
	shrine.owning_player = -1
	shrine.capture_progress = 0.0
	await wait(0.2)
	pull(open_ground(), UP)
	expect(line() == "Next, after the shrine.", "the line says '%s'" % line())
	await step(1.5)
	expect(men[0].current_state == S.IDLE and men[0].queued_orders.size() == 1, "he leaves before it is taken")
	expect(await step_until(func() -> bool: return men[0].queued_orders.is_empty(), 60.0), "he never goes on")
	expect(shrine.owning_player == 0 and shrine.capture_progress >= 1.0, "he left at %.2f" % shrine.capture_progress)
	remove(men)


## Close under the strip and beside the small map nothing is drawn: there a tap
## is an order.
func _the_ground_beside_the_buttons() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, _field + Vector2(0, 90))
	await _ready_with([man])
	await wait(0.6)
	var strip: Rect2 = deck.geometry["strip"]
	var small: Rect2 = deck.geometry["minimap"]
	for at: Vector2 in [Vector2(strip.get_center().x, strip.end.y + 8), small.position + Vector2(8, 10), Vector2(small.position.x + 8, small.end.y - 10), Vector2(small.end.x - 8, small.end.y - 10),
			Vector2(small.position.x + small.size.x * 0.25 - 6, small.position.y + small.size.y * 0.75 + 6)]:
		man.command_stop()
		_sel.select_single(man)
		await wait(0.35)
		tap_at(at)
		expect(man.attack_move, "the ground at %s takes no order, the small map is %s" % [at, small])
	remove([man])


func _marks_of_the_small_map() -> void:
	main.call("_update_minimap")
	var small := deck.panel(&"minimap") as FieldMinimap
	var look: LookRules = main.deck_orders.handlers[&"pad"].look
	var shrine: Vector2 = map.shrines[0].global_position
	tap_at(small.global_position + small.spot_of(shrine) + Vector2(9, 8))
	expect(look.focus().distance_to(shrine) < 40.0, "a tap beside the shrine ends %.0f away" % look.focus().distance_to(shrine))
	# A fight of my soldiers far from everything else.
	main._battlefield_feedback.report_attack("Warrior", _field)
	main.deck_orders.refresh()
	tap_at(small.global_position + small.spot_of(_field) + Vector2(-8, 8))
	expect(look.focus().distance_to(_field) < 40.0, "a tap beside a fight ends %.0f away" % look.focus().distance_to(_field))


# --- Helpers ---

func _marks() -> OrderMarks:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders).marks


func _body(unit: UnitBase) -> Vector2:
	return screen_of(unit.get_visual_position() + Vector2(0, -10))


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == S.MOVING and not unit.attack_move


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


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
	await wait(0.35)
	main.deck_orders.refresh()


## A short stroke down from a button.
func _stroke(id: StringName) -> void:
	var from: Vector2 = center(id)
	touch(0, from, true)
	for part: int in 4:
		await wait(0.03)
		move(0, from + DOWN * (part / 4.0), from + DOWN * ((part + 1) / 4.0))
	touch(0, from + DOWN, false)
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
