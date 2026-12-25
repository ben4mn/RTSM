extends "res://tools/deck_fixture.gd"
## Whom a button picks when the army is in several places, and that a fight
## never stays under the buttons. The places come from the testers' matches.

const T := UnitData.UnitType
const S := UnitBase.State

var _sel: SelectionManager
var _view: FightView
var _look: LookRules


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_view"
	_sel = map.selection_mgr
	_view = map.get_node("FightView")
	_look = (main.deck_orders.handlers[&"pad"] as PadOrders).look
	_test_way_out()
	_test_no_bubbles()
	await _test_minimap_marks()
	await _test_a_few_at_the_edge()
	await _test_under_the_buttons()
	await _test_types()
	await _test_far_from_together()
	await _test_last_two()
	await _test_other_group()
	await _test_named_man()
	await _test_resting_second_tap()
	await _test_a_tap_after_a_jump()
	await _test_call()
	await _test_glide()
	await _test_make_room()
	await _test_most_stand_free()
	await _test_nothing_slides_away()
	await _test_room_ahead()
	await _test_see_through_map()
	await _test_bar_lifts()
	await _test_plans_above_the_bar()
	await _test_undo()


func _test_way_out() -> void:
	var inside := Rect2(0, 100, 800, 250)
	var covered: Array[Rect2] = [Rect2(0, 200, 120, 200), Rect2(680, 200, 120, 200)]
	expect(LookRules.shortest_way_out(Rect2(300, 200, 50, 50), inside, covered) == Vector2.ZERO, "who stands free is moved")
	expect(LookRules.shortest_way_out(Rect2(650, 250, 50, 50), inside, covered) == Vector2(-20, 0), "not straight out from under the pad")
	expect(LookRules.shortest_way_out(Rect2(750, 190, 50, 20), inside, covered) == Vector2(0, -10), "above the pad is free too")
	expect(LookRules.shortest_way_out(Rect2(300, 340, 50, 50), inside, covered) == Vector2(0, -40), "not above the line")


## An opened iPhone Duo may call itself a Mac: a card that was touched shows no
## bubble. A click with a mouse is no touch.
func _test_no_bubbles() -> void:
	var army: DeckCard = card(&"army:all")
	army.tooltip_text = "Army"
	DeckCard.touched = false
	var click := InputEventScreenTouch.new()
	click.device = InputEvent.DEVICE_ID_EMULATION
	click.pressed = true
	click.position = Vector2(2, 2)
	get_viewport().push_input(click, true)
	expect(army._get_tooltip(Vector2.ZERO) == "Army", "a mouse has no bubbles any more")
	touch(0, Vector2(2, 2), true)
	touch(0, Vector2(2, 2), false)
	expect(army._get_tooltip(Vector2.ZERO) == "", "a bubble after a real touch")


## Sixteen men, three of them on the screen at its edge (small, 3:32).
func _test_a_few_at_the_edge() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, world_of(Vector2(20, 180)), 4.0)
	men.append_array(_squad(T.INFANTRY, 13, world_of(Vector2(-160, 180)), 14.0))
	await _fresh()
	tap(&"army:all")
	expect(_same(_sel.selected, men), "took %d of 16" % _sel.selected.size())
	expect(_stands_free(LookRules.thickest(_units(men))), "the view did not go to them")
	remove(men)
	# Strays in view, the army at the Sacred Site out of it (small, 5:00).
	await look_at_place(field)
	men = _squad(T.INFANTRY, 12, map.sacred_site.global_position, 12.0)
	var strays: Array[Node2D] = _squad(T.INFANTRY, 2, field, 20.0)
	_stop(men)
	await _fresh()
	tap(&"army:all")
	expect(_same(_sel.selected, men), "two strays in view and Army takes %d of the 12 at the Site" % _sel.selected.size())
	remove(men + strays)


## The whole army stands under the right pad (small 3:07, raider 3:11).
func _test_under_the_buttons() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var under: Vector2 = (deck.geometry["pad"] as Rect2).get_center()
	var men: Array[Node2D] = _squad(T.INFANTRY, 6, world_of(under), 5.0)
	await _fresh()
	tap(&"army:all")
	expect(_same(_sel.selected, men) and _stands_free(LookRules.thickest(_units(men))), "Army leaves them under its own buttons")
	# Picked and pushed under them again: one tap shows them.
	await look_at_place(field)
	await _fresh()
	tap(&"army:all")
	expect(_sel.selected.size() == 6 and _stands_free(LookRules.thickest(_units(men))), "a second tap leaves them there")
	# Already in the middle: the view stays, and the map takes the next finger.
	var camera: Vector2 = map.camera.position
	await _fresh()
	tap(&"army:all")
	tap_at(open_ground())
	expect(map.camera.position == camera and men[0].current_state == S.MOVING, "Army, then the ground, in a hurry: no order")
	remove(men)


## Three Riders of yours at a shrine, others at home on the screen (raider 2:29).
func _test_types() -> void:
	var away: Array[Node2D] = _squad(T.CAVALRY, 3, _open_field(), 20.0)
	var home: Array[Node2D] = _squad(T.CAVALRY, 2, tc.global_position + Vector2(60, 110), 20.0)
	home.append(place(T.INFANTRY, 0, tc.global_position + Vector2(120, 110)))
	await look_at_place(tc.global_position)
	_sel.select_many(away)
	await _fresh()
	var camera: Vector2 = map.camera.position
	tap(&"army:cavalry")
	expect(_same(_sel.selected, home.slice(0, 2)) and map.camera.position == camera, "Riders takes %d and moves the view by %s" % [_sel.selected.size(), map.camera.position - camera])
	await hold(&"army:cavalry", 0.45)
	expect(_same(_sel.selected, away + home.slice(0, 2)) and map.camera.position == camera, "a held Riders takes %d of 5" % _sel.selected.size())
	remove(home)
	await _fresh()
	tap(&"army:cavalry")
	expect(_same(_sel.selected, away) and _stands_free(away[0].global_position), "with none in view it does not go to the others")
	remove(away)


## "17 ready" hid that ten were still walking (veteran 3:42).
func _test_far_from_together() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var men: Array[Node2D] = _squad(T.INFANTRY, 7, field, 14.0)
	var late: Array[Node2D] = _squad(T.INFANTRY, 5, field - Vector2(1100, 0), 14.0)
	for unit: UnitBase in late:
		unit.command_move(field)
	await _fresh()
	await hold(&"army:all", 0.45)
	expect(line() == "7 here, 5 on the way.", "with five far behind it says '%s'" % line())
	_stop(late)
	await wait(0.2)
	await hold(&"army:all", 0.45)
	expect(line() == "7 here, 5 elsewhere.", "with five who wait elsewhere it says '%s'" % line())
	remove(late.slice(1))
	await _fresh()
	await hold(&"army:all", 0.45)
	expect(line().begins_with("8 picked."), "one straggler of eight: '%s'" % line())
	remove(men + [late[0]])


## Two are left in the fight on the screen, three wait at home: the button
## counts those in your hand and does not lead away from them.
func _test_last_two() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _open_field(), 16.0)
	var home: Array[Node2D] = _squad(T.INFANTRY, 3, tc.global_position + Vector2(60, 110), 16.0)
	await look_at_place(men[0].global_position)
	await _fresh()
	tap(&"army:all")
	(men.pop_back() as UnitBase).take_damage(9999.0)
	await _fresh()
	var camera: Vector2 = map.camera.position
	expect(card(&"army:all").badge == "2" and card(&"army:all").look == DeckCard.Look.PICKED, "with two in hand Army says %s" % card(&"army:all").badge)
	tap(&"army:all")
	expect(_same(_sel.selected, men) and map.camera.position == camera, "Army leaves the last two of a fight")
	remove(men + home)


func _test_other_group() -> void:
	var field: Vector2 = _open_field()
	var first: Array[Node2D] = _squad(T.INFANTRY, 5, field, 16.0)
	var second: Array[Node2D] = _squad(T.INFANTRY, 4, tc.global_position + Vector2(60, 110), 16.0)
	await look_at_place(field + Vector2(120, 0))
	await _fresh()
	for turn: int in 4:
		tap(&"army:all")
		expect(_same(_sel.selected, first), "quick tap %d on Army left the men" % (turn + 1))
		await wait(0.2)
	await wait(0.6)
	tap(&"army:all")
	expect(_same(_sel.selected, second) and _stands_free(second[0].global_position), "one more tap does not go to the others: %d" % _sel.selected.size())
	await wait(0.7)
	tap(&"army:all")
	expect(_same(_sel.selected, first) and _stands_free(first[0].global_position), "and not round to the first")
	# In a fight it only shows the fight.
	var foe: UnitBase = place(T.INFANTRY, 1, first[4].global_position + Vector2(20, 0))
	foe.max_hp = 99999.0
	foe.hp = 99999.0
	for unit: UnitBase in first:
		unit.command_attack(foe)
	for turn: int in 2:
		await wait(0.7)
		tap(&"army:all")
	expect(_same(_sel.selected, first), "Army leads away from their fight")
	remove(first + second + [foe])


## The second tap lands nearer to his neighbour (raider 2:12).
func _test_named_man() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var men: Array[Node2D] = [place(T.CAVALRY, 0, field), place(T.CAVALRY, 0, field + Vector2(22, -10))]
	men[0].hero_name = "Ganbold"
	men[0].kills = 3
	_stop(men)
	await wait(0.5)
	for at: Vector2 in [Vector2(2, -14), Vector2(10, -16), Vector2(14, -18)]:
		_sel.deselect_all()
		var point: Vector2 = screen_of(field) + at
		tap_at(point)
		expect(_sel.selected.size() == 1, "fixture: the first tap picks one, not %d" % _sel.selected.size())
		await wait(0.1)
		tap_at(point + Vector2(2, 1))
		expect(_same(_sel.selected, men), "a double tap at %s takes %d of 2" % [at, _sel.selected.size()])
		await wait(0.5)
	remove(men)


## The second tap lands a little beside him and stays until the ring would ask for
## Next: it is still the second tap.
func _test_resting_second_tap() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var men: Array[Node2D] = [place(T.CAVALRY, 0, field), place(T.CAVALRY, 0, field + Vector2(60, 0))]
	_stop(men)
	_sel.deselect_all()
	await wait(0.6)
	var point: Vector2 = screen_of(field) + Vector2(0, -14)
	tap_at(point)
	expect(_sel.selected.size() == 1, "fixture: the first tap picks one, not %d" % _sel.selected.size())
	await wait(0.2)
	var orders: int = (men[0] as UnitBase).get_command_generation()
	var beside: Vector2 = point + Vector2(-26, 8)
	touch(0, beside, true)
	await wait(0.6)
	touch(0, beside, false)
	await frames(2)
	expect(_same(_sel.selected, men), "a second tap that rests takes %d of 2" % _sel.selected.size())
	expect((men[0] as UnitBase).get_command_generation() == orders, "a second tap that rests is an order")
	remove(men)


## A finger that lands right after Army has moved the picture was on its way to a place
## in the picture before: they go there. A moment later it means the new one.
func _test_a_tap_after_a_jump() -> void:
	var field: Vector2 = _open_field()
	for after: float in [0.1, 0.4, 0.65]:
		var late: bool = after > 0.5
		await look_at_place(field)
		var men: Array[Node2D] = _squad(T.INFANTRY, 3, field, 16.0)
		_stop(men)
		await look_at_place(tc.global_position)
		await _fresh()
		var at: Vector2 = open_ground()
		var meant: Vector2 = world_of(at)
		tap(&"army:all")
		expect(_same(_sel.selected, men) and _stands_free(men[0].global_position), "fixture: Army did not jump to them")
		await wait(after)
		if late:
			at = open_ground()
			meant = world_of(at)
		tap_at(at)
		expect(_units(men).all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING and FieldOrders.tiles_between(man.move_target, meant) < 6.0),
			"a tap %.2f s after the jump sends them %.0f tiles beside the place it meant" % [after, FieldOrders.tiles_between((men[0] as UnitBase).move_target, meant)])
		remove(men)


## Nobody at the raid: Army brings those who are free, not the three who hold the Site,
## and the view stays with the raid.
func _test_call() -> void:
	var began: float = GameManager.game_time
	GameManager.game_time = maxf(GameManager.game_time, map.sacred_site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS + 5.0)
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _open_field(), 16.0)
	var guards: Array[Node2D] = _squad(T.INFANTRY, ArmyPicker.SITE_GUARDS, map.sacred_site.global_position, 12.0)
	_stop(guards)
	await look_at_place(tc.global_position)
	await _fresh()
	var army: ArmyOrders = main.deck_orders.handlers[&"army"]
	expect(main.deck_orders.handlers[&"field"]._who_could_come() == "No soldiers here. Tap Army to call 4.", "it promises somebody else")
	army.expect_call()
	var camera: Vector2 = map.camera.position
	tap(&"army:all")
	expect(_same(_sel.selected, men) and map.camera.position == camera, "Army calls %d and the view moved by %s" % [_sel.selected.size(), map.camera.position - camera])
	GameManager.game_time = began
	remove(men + guards)


func _test_glide() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var under: Vector2 = (deck.geometry["pad"] as Rect2).position + Vector2(50, 60)
	var fight: Array[Node2D] = _duel(world_of(under))
	_sel.select_many([fight[0]] as Array[Node2D])
	var camera: Vector2 = map.camera.position
	await wait(2.0)
	expect(map.camera.position == camera, "the view moves %.0f within 3 s after the player moved it" % map.camera.position.distance_to(camera))
	await wait(1.6)
	var before: Vector2 = map.camera.position
	expect(before != camera, "the fight stays under the pad")
	await wait(0.5)
	expect(map.camera.position.distance_to(before) * map.camera.zoom.x < 60.0, "it moves too fast")
	# A finger stops it at once.
	touch(3, open_ground(), true)
	before = map.camera.position
	await wait(0.4)
	expect(map.camera.position == before, "it moves under a finger")
	touch(3, open_ground(), false)
	for unit: UnitBase in [fight[0]]:
		unit.command_attack(fight[1])
	expect(await _until(func() -> bool: return _is_clear(fight[0]) and _is_clear(fight[1]), 6.0), "the fight never comes out: %s" % screen_of(fight[0].global_position))
	await wait(2.5)
	before = map.camera.position
	await wait(1.0)
	expect(map.camera.position == before, "it goes on although they stand free")
	expect(map.camera.position.distance_to(camera) * map.camera.zoom.x < 160.0, "it went %.0f, farther than needed" % (map.camera.position.distance_to(camera) * map.camera.zoom.x))
	# Whoever is sent leaves the hand: with nobody picked it is still a fight one watches.
	_sel.deselect_all()
	await look_at_place(field)
	expect(await _until(func() -> bool: return _is_clear(fight[0]) and _is_clear(fight[1]), 10.0), "with nobody picked the fight stays under the pad: %s" % screen_of(fight[0].global_position))
	# But not for one that is not on the screen.
	_sel.select_many([fight[0]] as Array[Node2D])
	await look_at_place(field + Vector2(1500, 0))
	camera = map.camera.position
	await wait(3.8)
	expect(map.camera.position == camera, "it leaves for a fight elsewhere")
	remove(fight)


## A button picks men who fight, some of them under the buttons: the picture makes room
## at once, as far as it must.
func _test_make_room() -> void:
	var field: Vector2 = _open_field()
	for id: StringName in [&"army:all", &"army:infantry"]:
		await look_at_place(field)
		var pad: Rect2 = deck.geometry["pad"]
		var fight: Array[Node2D] = _duel(world_of(pad.position + Vector2(50, 60))) + _duel(world_of(pad.position + Vector2(40, 110))) + _duel(world_of(pad.position + Vector2(-80, 40)))
		var men: Array[Node2D] = [fight[0], fight[2], fight[4]]
		await _fresh()
		var camera: Vector2 = map.camera.position
		var foe: UnitBase = place(T.INFANTRY, 1, world_of(pad.position + Vector2(-140, -60)))
		foe.command_stop()
		await frames(3)
		var aimed: Vector2 = screen_of(foe.get_visual_position())
		tap(id)
		await wait(0.05)
		tap_at(aimed)
		expect(_units(men).all(func(man: UnitBase) -> bool: return man.attack_target == foe), "%s, and a quick tap on an enemy where he stood before the picture moved is lost" % id)
		remove([foe])
		for index: int in [0, 2, 4]:
			(fight[index] as UnitBase).command_attack(fight[index + 1])
		await _fresh()
		await look_at_place(field)
		tap(id)
		expect(await _until(func() -> bool: return fight.all(_is_clear), 0.6), "%s leaves the fight under the pad: %s" % [id, screen_of(fight[0].global_position)])
		await wait(0.3)
		expect(_same(_sel.selected, men) and map.camera.position.distance_to(camera) * map.camera.zoom.x < 160.0, "%s: %d picked, the view went %.0f" % [id, _sel.selected.size(), map.camera.position.distance_to(camera) * map.camera.zoom.x])
		# In the free part it stays where it is.
		_sel.deselect_all()
		await _fresh()
		camera = map.camera.position
		tap(id)
		await wait(0.4)
		expect(map.camera.position == camera, "%s moves the view although they stand free" % id)
		remove(fight)


## Only a few of them stand under a button: he sees most of them, and has aimed in this
## picture (veteran 4:45). It makes room later, slowly.
func _test_most_stand_free() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var pad: Rect2 = deck.geometry["pad"]
	var fight: Array[Node2D] = _duel(world_of(pad.position + Vector2(50, 60))) + _duel(world_of(pad.position + Vector2(-80, 40)))
	await _fresh()
	var camera: Vector2 = map.camera.position
	tap(&"army:all")
	await wait(0.6)
	expect(_same(_sel.selected, [fight[0], fight[2]]) and map.camera.position == camera, "with half of them free the picture slides %.0f under the next tap" % (map.camera.position.distance_to(camera) * map.camera.zoom.x))
	expect(await _until(func() -> bool: return fight.all(_is_clear), 8.0), "they stay under the pad")
	# Eight more come from elsewhere: it is those he sees who count.
	_sel.deselect_all()
	var far: Array[Node2D] = _squad(T.INFANTRY, 8, tc.global_position + Vector2(-120, 130), 18.0)
	await look_at_place(field)
	await _fresh()
	camera = map.camera.position
	tap(&"army:all")
	await wait(0.4)
	expect(_sel.selected.size() == 10 and map.camera.position == camera, "%d picked, 8 of them elsewhere, and the picture slides %.0f" % [_sel.selected.size(), map.camera.position.distance_to(camera) * map.camera.zoom.x])
	remove(far)
	remove(fight)


## Not while his fingers are busy on the buttons, nor while he works in a row with nobody
## in the hand.
func _test_nothing_slides_away() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var fight: Array[Node2D] = _duel(world_of((deck.geometry["pad"] as Rect2).position + Vector2(50, 60)))
	_sel.select_many([fight[0]] as Array[Node2D])
	var camera: Vector2 = map.camera.position
	for turn: int in 5:
		await wait(1.0)
		for pressed: bool in [true, false]:
			var event := InputEventScreenTouch.new()
			event.index = 7
			event.position = center(&"pad:train")
			event.pressed = pressed
			_view._input(event)
	expect(map.camera.position == camera, "the view slides away while a thumb is on the buttons")
	expect(await _until(func() -> bool: return map.camera.position != camera, 4.0), "and it stays there for ever")
	_sel.deselect_all()
	deck.open_bar(&"train")
	await wait(0.6)
	camera = map.camera.position
	await wait(5.0)
	expect(map.camera.position == camera, "with a row open and nobody picked the view slides away")
	deck.close_bar()
	remove(fight)


## Enemies come from the right, where the small map and four buttons are: when the view
## goes to soldiers it leaves more room on that side (first 3:38, small 5:00).
func _test_room_ahead() -> void:
	var field: Vector2 = _open_field()
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, field, 14.0)
	await look_at_place(field)
	expect(_look.ahead_of(_units(men), field) == Vector2.ZERO, "who only stands there does not stand in the middle")
	var foes: Array[Node2D] = []
	for index: int in 3:
		var foe: UnitBase = place(T.INFANTRY, 1, field + Vector2(170, index * 16))
		foe.set_process(false)
		foes.append(foe)
	await frames(12)
	await look_at_place(field - Vector2(1500, 0))
	await _fresh()
	tap(&"army:all")
	var at: Vector2 = screen_of(LookRules.thickest(_units(men)))
	var middle: Vector2 = _look.free_part().get_center()
	expect(at.x < middle.x - 40.0 and _look.free_part().has_point(at), "they stand at %s, the middle is %s" % [at, middle])
	remove(foes)
	# On the way somewhere: one sees more of what lies there.
	for man: UnitBase in men:
		man.command_move(field - Vector2(700, 0))
	await frames(2)
	expect(_look.ahead_of(_units(men), field).x < -40.0, "no room where they go: %s" % _look.ahead_of(_units(men), field))
	remove(men)


## While they fight behind the small map its ground is hardly there, and the dots stay.
func _test_see_through_map() -> void:
	var small_map := deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var behind: Vector2 = world_of(small_map.global_position + small_map.size * 0.5 + Vector2(0, 16))
	var man: UnitBase = place(T.INFANTRY, 0, behind)
	await wait(0.6)
	expect(is_equal_approx(small_map._ground, 1.0), "it goes for a man who only stands there")
	remove([man])
	var fight: Array[Node2D] = _duel(behind)
	await wait(0.8)
	expect(is_equal_approx(small_map._ground, FieldMinimap.VEIL), "a fight behind the small map stays hidden: %.2f" % small_map._ground)
	remove(fight)
	await wait(2.0)
	expect(is_equal_approx(small_map._ground, 1.0), "it does not come back after the fight: %.2f" % small_map._ground)


func _test_bar_lifts() -> void:
	var field: Vector2 = _open_field()
	await look_at_place(field)
	var fight: Array[Node2D] = _duel(world_of(Vector2(420, 320)))
	_sel.select_many([fight[0]] as Array[Node2D])
	await frames(10)
	var camera: Vector2 = map.camera.position
	deck.open_bar(&"train")
	await wait(0.4)
	expect(_is_clear(fight[0]), "the bar lies on the fight: he stands at %s, the bar begins at %.0f" % [screen_of(fight[0].global_position), _look.field().end.y])
	expect(is_equal_approx(map.camera.position.x, camera.x), "the picture went aside")
	deck.close_bar()
	await wait(0.4)
	expect(map.camera.position.distance_to(camera) < 1.0, "closed, the picture is %.0f from where it was" % map.camera.position.distance_to(camera))
	# He has looked elsewhere in between: the view is his.
	deck.open_bar(&"train")
	await wait(0.4)
	await look_at_place(field + Vector2(300, 0))
	await frames(2)
	camera = map.camera.position
	deck.close_bar()
	await wait(0.4)
	expect(map.camera.position == camera, "closing a bar takes back his own look")
	remove(fight)


## The plans of the next age stand higher than the cards: a fight under them is
## lifted clear of them, and a jump goes beside or above them.
func _test_plans_above_the_bar() -> void:
	var field: Vector2 = _open_field()
	var age: int = GameManager.players[0]["age"]
	for now: int in [1, 2]:
		GameManager.players[0]["age"] = now
		if now == 2:
			_stand(BuildingData.BuildingType.ARCHERY_RANGE)
		deck.close_bar()
		deck.open_bar(&"upgrades")
		await wait(0.3)
		var plans: Rect2 = (deck.panel(&"upgrades") as DeckBar).above
		expect(plans.has_area(), "Age %d: fixture, no plans" % now)
		expect(not _look.free_part().intersects(plans) and _look.free_part().get_area() > 20000.0, "Age %d: the free part %s runs under the plans %s" % [now, _look.free_part(), plans])
		deck.close_bar()
		await look_at_place(field)
		var fight: Array[Node2D] = _duel(world_of(plans.get_center() + Vector2(-20, 10)))
		_sel.select_many([fight[0]] as Array[Node2D])
		await frames(10)
		deck.open_bar(&"upgrades")
		await wait(0.5)
		expect(not plans.has_point(screen_of(fight[0].global_position)) and _is_clear(fight[0]), "Age %d: the plans %s lie on the fight at %s" % [now, plans, screen_of(fight[0].global_position)])
		deck.close_bar()
		await wait(0.4)
		remove(fight)
	expect(_look.covers().size() == 3, "closed, the plans still cover something")
	GameManager.players[0]["age"] = age


func _test_undo() -> void:
	var undo: DeckCard = card(&"undo:last")
	var undone: Array[String] = []
	deck.set_process(true)
	deck.undo.push("House", 30.0, func() -> void: undone.append("House"))
	var whole: Rect2 = undo.get_global_rect()
	main.deck_orders.set_process(false)
	deck.snapshot["fighting"] = true
	await wait(2.5)
	expect(undo.size.x > 100.0, "it shrinks before one can read it")
	await wait(0.8)
	expect(undo.size.x < 60.0 and undo.size.x >= 48.0 and undo.size.y >= 48.0, "in a fight it stays %s" % undo.size)
	expect(undo.get_global_rect().end == whole.end, "it moved")
	# A thumb that was on its way to the words gives no order.
	expect(deck.owns_point(whole.end - Vector2(10, 10)), "the rest of its place is the map's at once")
	deck.undo.push("Farm", 30.0, func() -> void: undone.append("Farm"))
	expect(undo.size.x > 100.0, "a new purchase does not show its words")
	await wait(3.4)
	tap(&"undo:last")
	expect(undone.is_empty() and undo.size.x > 100.0, "the bare arrow undid %s, %d wide" % [undone, undo.size.x])
	await wait(0.4)
	tap(&"undo:last")
	expect(undone == ["Farm"], "with its words back it undid %s" % [undone])
	main.deck_orders.set_process(true)
	deck.undo.clear()


## A thumb 15 units beside a shrine means the shrine; between two the nearer.
func _test_minimap_marks() -> void:
	var small := deck.panel(&"minimap") as FieldMinimap
	main.call("_update_minimap")
	var shrine: Vector2 = small.global_position + small.spot_of(map.shrines[0].global_position)
	var site: Vector2 = small.global_position + small.spot_of(map.sacred_site.global_position)
	var aside: Vector2 = (site - shrine).normalized().rotated(2.0) * 15.0
	tap_at(shrine + aside)
	expect(_look.focus().distance_to(map.shrines[0].global_position) < 30.0, "15 units beside a shrine misses it")
	tap_at(shrine.lerp(site, 0.4))
	expect(_look.focus().distance_to(map.shrines[0].global_position) < 30.0, "nearer to the shrine than to the Site, and it shows something else")
	await frames(1)


# --- Helpers ---

func _fresh() -> void:
	deck._left.clear()
	await wait(0.65)
	main.deck_orders.refresh()


func _squad(type: int, count: int, at: Vector2, gap: float) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		men.append(place(type, 0, at + Vector2(index % 4 * gap, index / 4 * gap * 0.7)))
	return men


## One of yours and one of theirs who fight for ever.
func _duel(at: Vector2) -> Array[Node2D]:
	var mine: UnitBase = place(T.INFANTRY, 0, at)
	var theirs: UnitBase = place(T.INFANTRY, 1, at + Vector2(20, 0))
	for unit: UnitBase in [mine, theirs]:
		unit.max_hp = 99999.0
		unit.hp = 99999.0
	mine.command_attack(theirs)
	theirs.command_attack(mine)
	return [mine, theirs]


func _stand(type: int) -> void:
	for x: int in range(-14, 15):
		var building: BuildingBase = main._spawn_building(type, 0, tc_tile() + Vector2i(x, 9))
		if building != null:
			building.complete_instantly()
			return
	expect(false, "no room for building %d" % type)


func _open_field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-6, 7):
				for y: int in range(-3, 4):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position


func _units(nodes: Array) -> Array[UnitBase]:
	var units: Array[UnitBase] = []
	units.assign(nodes)
	return units


func _stands_free(place_of: Vector2) -> bool:
	return _look.free_part().has_point(screen_of(place_of))


func _is_clear(unit: UnitBase) -> bool:
	return LookRules.is_clear(screen_of(unit.global_position), _look.field(), _look.covers())


func _until(check: Callable, seconds: float) -> bool:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if check.call():
			return true
		await get_tree().process_frame
	return false


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)
