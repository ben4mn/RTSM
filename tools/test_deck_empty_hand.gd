extends "res://tools/deck_fixture.gd"
## Nobody stays in the hand whom you did not mean to keep there: a thumb on a button
## and a tap on the small map, a look at the town, men out of sight. Strokes on the
## small map. And who is meant where several stand.

const T := UnitData.UnitType
const S := UnitBase.State
const B := BuildingData.BuildingType
const UP := Vector2(1, -30)
const DOWN := Vector2(-1, 30)

var _sel: SelectionManager
var _army: ArmyOrders
var _small: FieldMinimap
var _field: Vector2
## A place out of sight of the field, clear of every mark on the small map.
var _far: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_empty_hand"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_army = main.deck_orders.handlers[&"army"]
	_small = deck.panel(&"minimap") as FieldMinimap
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type != T.VILLAGER))
	_field = _open_field()
	_far = _away_from_marks()
	main.call("_update_minimap")
	await _a_button_and_the_small_map()
	await _a_button_in_a_fight()
	await _strokes_on_the_small_map()
	await _how_to_look()
	await _a_look_on_the_small_map()
	await _beside_a_town()
	await _a_building_waits_for_its_place()
	await _see_town()
	await _after_their_first_order()
	await _a_second_tap_sends()
	await _a_thumb_beside_a_shrine()
	await _the_next_flag_stays()
	await _out_of_sight()
	await _an_enemy_far_from_them()
	await _the_few_who_ride_elsewhere()
	await _pull_on_a_man_in_a_fight()
	await _who_is_under_the_finger()
	await _a_short_way_out()
	await _out_of_a_lost_fight()
	await _home_to_other_enemies()


# --- Two thumbs ---

func _a_button_and_the_small_map() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var bows: Array[Node2D] = _squad(T.ARCHER, 2, _field + Vector2(0, 40))
	await _nobody_picked()
	var view: Vector2 = map.camera.position
	await chord(&"army:all", _dot(_far))
	expect((men + bows).all(_goes_to.bind(_far)), "Army held and a tap on the small map send %d: '%s'" % [(men + bows).filter(_goes_to.bind(_far)).size(), line()])
	expect(_sel.selected.is_empty() and map.camera.position == view, "%d stay in the hand, or it looks there" % _sel.selected.size())
	# One type, twice: with every tap it is taken anew.
	_stop(men + bows)
	await _nobody_picked()
	touch(0, center(&"army:archer"), true)
	await frames(2)
	tap_at(_dot(_far), 1)
	expect(bows.all(_goes_to.bind(_far)) and not men.any(_goes_to.bind(_far)) and _sel.selected.is_empty(), "Archers held: %s picked, '%s'" % [_sel.selected.size(), line()])
	await wait(0.75)
	var other: Vector2 = _field + Vector2(0, -260)
	tap_at(screen_of(other), 1)
	expect(bows.all(_goes_to.bind(other)) and _sel.selected.is_empty(), "the second tap with the same thumb sends nobody: '%s'" % line())
	touch(0, center(&"army:archer"), false)
	await frames(2)
	expect(_sel.selected.is_empty(), "the lifted thumb picks %d" % _sel.selected.size())
	# Held so long that it took everybody.
	_stop(men + bows)
	await _nobody_picked()
	touch(0, center(&"army:all"), true)
	await wait(0.6)
	expect(_sel.selected.size() == 5, "a held Army takes %d" % _sel.selected.size())
	tap_at(_dot(_far), 1)
	expect((men + bows).all(_goes_to.bind(_far)) and _sel.selected.is_empty(), "after a hold %d stay" % _sel.selected.size())
	await wait(0.75)
	tap_at(screen_of(other), 1)
	expect((men + bows).all(_goes_to.bind(other)) and _sel.selected.is_empty(), "after a hold the second tap sends %d" % (men + bows).filter(_goes_to.bind(other)).size())
	touch(0, center(&"army:all"), false)
	await frames(2)
	expect(_sel.selected.is_empty(), "the thumb of a hold picks %d" % _sel.selected.size())
	# While the other finger lies on a map, the button takes nobody more by itself.
	_stop(men + bows)
	var aside: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(-60, 160))
	aside.command_stop()
	await _nobody_picked()
	touch(1, _dot(_far), true)
	touch(0, center(&"army:infantry"), true)
	await wait(0.9)
	expect(_same(_sel.selected, men), "with a finger on the small map a held button takes %d" % _sel.selected.size())
	touch(1, _dot(_far), false)
	touch(0, center(&"army:infantry"), false)
	# The map first, the button late: the view has gone there, and the order counts too.
	_stop(men + bows)
	await _nobody_picked()
	touch(1, _dot(_far), true)
	await wait(0.4)
	touch(0, center(&"army:infantry"), true)
	await wait(0.1)
	touch(1, _dot(_far), false)
	touch(0, center(&"army:infantry"), false)
	await frames(2)
	expect(men.all(_goes_to.bind(_far)) and _sel.selected.is_empty(), "the map first, the button late: %d go, %d in the hand" % [men.filter(_goes_to.bind(_far)).size(), _sel.selected.size()])
	remove(men + bows + [aside])


func _a_button_in_a_fight() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var foe: UnitBase = _foe(_field + Vector2(-30, 0))
	var other: UnitBase = _foe(_field + Vector2(-30, -20))
	await _nobody_picked()
	await chord(&"army:infantry", screen_of(_field + Vector2(10, 130)))
	expect(_sel.selected.is_empty() and men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING), "in a fight a chord keeps %d" % _sel.selected.size())
	# Picked by a tap and sent there they stay: he watches them.
	_stop(men)
	_sel.select_many(men)
	await wait(0.75)
	tap_at(screen_of(_field + Vector2(60, 100)))
	expect(_same(_sel.selected, men), "in a fight one watches they leave the hand")
	remove(men + [foe, other])


# --- The small map ---

func _strokes_on_the_small_map() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	await _in_hand(men)
	var view: Vector2 = map.camera.position
	tap_at(_dot(_far))
	expect(_sel.selected.is_empty() and men.all(_goes_to.bind(_far)), "a tap on the small map: '%s'" % line())
	# Up, a moment later: those who have just left attack all the way there instead.
	var next: Vector2 = tc.global_position + Vector2(0, 220)
	var spot: Vector2 = _dot(next)
	await wait(0.3)
	touch(0, spot, true)
	move(0, spot, spot + UP * 0.6)
	move(0, spot + UP * 0.6, spot + UP)
	expect(_small.plate_shown() == "Attack", "the plate says '%s'" % _small.plate_shown())
	touch(0, spot + UP, false)
	expect(men.all(func(man: UnitBase) -> bool: return man._storms and man.queued_orders.is_empty() and _goes_to(man, next)), "a stroke up is no attack there: %s, '%s'" % [men[0].queued_orders, line()])
	expect(_sel.selected.is_empty() and map.camera.position == view and _small.plate_shown() == "", "after the stroke %d are picked, or it looked" % _sel.selected.size())
	# Down in peace is a look round.
	_stop(men)
	await _in_hand(men)
	pull(spot, DOWN)
	expect(_same(_sel.selected, men) and men.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE) and map.camera.position.distance_to(view) > 200.0, "in peace a stroke down is an order: '%s'" % line())
	# With an enemy near: run there.
	var foe: UnitBase = _foe(_field + Vector2(-130, 0))
	await wait(0.4)
	await _in_hand(men)
	pull(spot, DOWN)
	expect(men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING and not man.attack_move and FieldOrders.tiles_between(man.move_target, next) < 8.0) and _sel.selected.is_empty(),
		"a stroke down does not run there: %s, '%s'" % [men[0].move_target, line()])
	# With a thumb on the button it is for those.
	_stop(men)
	await _nobody_picked()
	touch(0, center(&"army:infantry"), true)
	await frames(2)
	pull(spot, DOWN, 1)
	touch(0, center(&"army:infantry"), false)
	await frames(2)
	expect(men.all(_is_running) and _sel.selected.is_empty(), "a button held and a stroke down: %d run, %d picked" % [men.filter(_is_running).size(), _sel.selected.size()])
	remove(men + [foe])


## The first two taps there that send somebody say how to look instead.
func _how_to_look() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	field._looks_told = 0
	field._aside = []
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	for turn: int in 3:
		_stop(men)
		await _in_hand(men)
		tap_at(_dot(_far))
		expect(line().begins_with("3 march there."), "the answer to the tap is '%s'" % line())
		expect((field._aside.size() == 2 and field._aside[0] == "Drag the small map to look.") == (turn < 2), "tap %d: %s waits to be said" % [turn + 1, field._aside])
		field._aside = []
	remove(men)


## Slow, long or aside it looks, and so it does with nobody in hand.
func _a_look_on_the_small_map() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	for way: Array in [["slow", Vector2(0, -30), 0.5], ["short and slow", Vector2(0, -9), 0.8], ["aside", Vector2(28, -10), 0.0], ["long", Vector2(0, -98), 0.0]]:
		await _in_hand(men)
		var view: Vector2 = map.camera.position
		var from: Vector2 = _dot(_far) + Vector2(0, 40 if way[0] == "long" else 0)
		touch(0, from, true)
		move(0, from, from + way[1] * 0.5)
		await wait(way[2])
		move(0, from + way[1] * 0.5, from + way[1])
		expect(map.camera.position.distance_to(view) > 200.0, "%s: it does not look while the finger moves" % way[0])
		touch(0, from + way[1], false)
		expect(_same(_sel.selected, men) and men.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE), "%s: it is an order: '%s'" % [way[0], line()])
	# A thumb that slips a little sends.
	await _in_hand(men)
	pull(_dot(_far), Vector2(5, 7))
	expect(men.all(_goes_to.bind(_far)), "a slipping thumb sends nobody: '%s'" % line())
	_stop(men)
	await _nobody_picked()
	await wait(5.2)
	var before: Vector2 = map.camera.position
	pull(_dot(_far), UP)
	expect(map.camera.position.distance_to(before) > 200.0 and men.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE), "with nobody in hand a stroke does not look")
	remove(men)


## Whoever has had an order stays in the hand in a fight, and the next tap on the small
## map was a look (nine times in round 9): it sends whom you have just picked. Home it
## always calls them.
## They have had their order and lose: the first tap on the small map already sends them
## out of it (veteran 2:07, small 1:41). Out of a fight they win he only looks
## (small 7:14), and through the enemies as well.
func _out_of_a_lost_fight() -> void:
	var away: Vector2 = (_field - _far).normalized()
	for case: Array in [[1, true, false], [2, true, false], [5, true, true], [5, false, false]]:
		var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
		var foes: Array[Node2D] = []
		for index: int in case[0]:
			foes.append(_foe(_field + away * (40.0 if case[1] else -40.0) + away.orthogonal() * (index - case[0] * 0.5) * 16.0))
		await _in_hand(men)
		_army._had_order = true
		for man: UnitBase in men:
			man.command_attack(foes[0])
		await frames(2)
		main.deck_orders.refresh()
		var name: String = "3 against %d, the way %s" % [case[0], "back" if case[1] else "through them"]
		expect(not _army.can_send(), "%s: the small map wears the frame that says a tap sends them" % name)
		var view: Vector2 = map.camera.position
		tap_at(_dot(_far))
		await frames(2)
		expect(men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING and FieldOrders.tiles_between(man.move_target, _far) < 8.0) == case[2], "%s: '%s'" % [name, line()])
		expect((map.camera.position == view) == case[2], "%s: the view %s" % [name, "stays" if map.camera.position == view else "goes there"])
		remove(men + foes)
		await wait(0.8)


## Raiders at home and a fight they lose out there: a tap that brings them home is a
## flight, although enemies wait where it leads (owner 4:19 in round 13: "7 march and
## fight.", and all seven fell). Not from a fight they win, not to any other side, and not
## when it is only a few steps back.
func _home_to_other_enemies() -> void:
	var away: Vector2 = (_field - tc.global_position).normalized()
	var home: Vector2 = FieldOrders.on_ground(tc.global_position - _field).normalized()
	var side: Vector2 = (home.orthogonal() - home * 0.2).normalized()
	# Enemies in the fight, how many tiles they are sent to which side, how far the others stand there, do they run?
	for case: Array in [[5, 15.0, home, 15.0, true], [3, 15.0, home, 15.0, true], [2, 15.0, home, 15.0, false], [5, 15.0, -home, 15.0, false],
			[5, 12.0, side, 12.0, false], [5, 3.0, home, 3.0, false], [5, 7.0, home, 12.5, false]]:
		var goal: Vector2 = _field + _on_screen(case[2] * case[1])
		var there: Vector2 = _field + _on_screen(case[2] * case[3])
		var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
		var foes: Array[Node2D] = []
		for index: int in case[0]:
			foes.append(_foe(_field + away * 40.0 + away.orthogonal() * (index - case[0] * 0.5) * 16.0))
		var raiders: Array[Node2D] = [_foe(there), _foe(there + Vector2(40, 0))]
		# Somebody has to see them.
		var worker: UnitBase = place(T.VILLAGER, 0, there + Vector2(-60, 60))
		worker.set_process(false)
		await wait(0.4)
		await _in_hand(men)
		for man: UnitBase in men:
			man.command_attack(foes[0])
		await frames(2)
		main.deck_orders.refresh()
		var armed: int = (main.deck_orders.handlers[&"field"] as FieldOrders).armed_enemies().size()
		expect(armed == foes.size() + raiders.size(), "fixture: %d of %d enemies are seen" % [armed, foes.size() + raiders.size()])
		expect(_army._runners(goal).size() == (3 if case[4] else 0), "3 against %d, sent %.0f tiles %s, two others at %.1f: %d run" % [case[0], case[1],
			"home" if case[2] == home else "sideways" if case[2] == side else "farther on", case[3], _army._runners(goal).size()])
		remove(men + foes + raiders + [worker])
		await wait(0.3)


## A way on the ground, in tiles, as it lies on the screen.
func _on_screen(ground: Vector2) -> Vector2:
	return Vector2(32.0 * (ground.x - ground.y), 16.0 * (ground.x + ground.y))


func _after_their_first_order() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var foe: UnitBase = _foe(_field + _field.direction_to(_far) * 45.0)
	await _in_hand(men)
	expect(snap()["field"]["sends"], "fixture: just picked, and the small map does not send them")
	tap_at(screen_of(foe.get_visual_position()))
	expect(_same(_sel.selected, men), "fixture: sent at a man they are gone")
	await wait(0.8)
	expect(not snap()["field"]["sends"], "after their order the small map still offers to send them")
	var view: Vector2 = map.camera.position
	tap_at(_dot(_far))
	expect(map.camera.position.distance_to(view) > 200.0 and men.all(func(man: UnitBase) -> bool: return man.attack_target == foe) and _same(_sel.selected, men),
		"a look on the small map sends %d: '%s'" % [men.filter(_goes_to.bind(_far)).size(), line()])
	await look_at_place(_field)
	await wait(0.8)
	tap_at(_dot(tc.global_position))
	expect(men.all(_is_running) and _sel.selected.is_empty(), "their own town does not call them home: '%s'" % line())
	# Picked again, by the button or by a box around the same men, it sends them.
	for by_button: bool in [true, false]:
		_stop(men)
		await _in_hand(men)
		tap_at(screen_of(foe.get_visual_position()))
		await wait(0.8)
		if by_button:
			tap(&"army:all")
		else:
			_sel.select_many(men)
		expect(_same(_sel.selected, men) and snap()["field"]["sends"], "picked again by %s the small map does not send them" % ("the button" if by_button else "a box"))
		tap_at(_dot(_far))
		expect(men.all(_goes_to.bind(_far)), "picked again by %s %d go: '%s'" % ["the button" if by_button else "a box", men.filter(_goes_to.bind(_far)).size(), line()])
		await wait(0.8)
	# Nobody was picked: nobody is afterwards.
	_stop(men)
	var other: UnitBase = _foe(_field + Vector2(70, 40))
	await _nobody_picked()
	tap_at(screen_of(foe.get_visual_position()))
	expect(men.all(func(man: UnitBase) -> bool: return man.attack_target == foe) and _sel.selected.is_empty(), "a tap on an enemy leaves %d in the hand: '%s'" % [_sel.selected.size(), line()])
	# At once another: he counts, too.
	await wait(0.2)
	tap_at(screen_of(other.get_visual_position()))
	expect(men.all(func(man: UnitBase) -> bool: return man.attack_target == other), "a quick tap on the next enemy means nothing: '%s'" % line())
	remove(men + [foe, other])
	# The fight he looked away from is told no longer.
	main._battlefield_feedback.fronts.clear()
	(main.deck_orders.handlers[&"field"] as FieldOrders)._hits.clear()
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()


## The first tap after an order looks and says so, the second on the same place sends.
func _a_second_tap_sends() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var foe: UnitBase = _foe(_field + _field.direction_to(_far) * 45.0)
	var goes: Callable = func() -> bool: return men.all(_goes_to.bind(_far))
	var used: Callable = func() -> void:
		_stop(men)
		await _in_hand(men)
		tap_at(screen_of(foe.get_visual_position()))
		await wait(0.8)
		tap_at(_dot(_far))
	await used.call()
	expect(line() == "Tap there again: 3 go." and not goes.call() and _same(_sel.selected, men), "the first tap says '%s'" % line())
	var view: Vector2 = map.camera.position
	await wait(0.4)
	tap_at(_dot(_far) + Vector2(5, 3))
	expect(goes.call() and _sel.selected.is_empty() and line().begins_with("3 march"), "the second tap sends %d, %d in the hand: '%s'" % [men.filter(_goes_to.bind(_far)).size(), _sel.selected.size(), line()])
	expect(map.camera.position == view, "the second tap moves the picture")
	expect(_small.is_flag_shown(), "no flag on the small map where they go")
	await wait(FieldMinimap.FLAG_SECONDS + 0.2)
	expect(not _small.is_flag_shown() and not _small._flag.is_finite(), "the flag stays for ever")
	# A twitch of the same thumb, another place, others in the hand, a pan of the
	# small map in between: none of them sends.
	var other: Vector2 = _dot(_far) + Vector2(0, 30 if _small.spot_of(_far).y < 45.0 else -30)
	for case: String in ["at once", "elsewhere", "more in hand", "a pan", "late"]:
		await used.call()
		await wait(0.0 if case == "at once" else 0.4)
		if case == "elsewhere":
			tap_at(other)
			await wait(0.4)
		elif case == "more in hand":
			men.append(place(T.INFANTRY, 0, _field))
			men[-1].command_stop()
			_sel.selected.append(men[-1])
		elif case == "a pan":
			pull(_dot(_far), Vector2(40, 0))
			await wait(0.4)
		elif case == "late":
			(main.deck_orders.handlers[&"field"] as FieldOrders)._looked["msec"] -= FieldOrders.AGAIN_ENDS_MSEC
		tap_at(_dot(_far))
		expect(not goes.call(), "%s: the tap sends them: '%s'" % [case, line()])
		if case == "elsewhere":
			await wait(0.4)
			tap_at(_dot(_far))
			expect(goes.call(), "the third tap, on the place of the second, sends nobody: '%s'" % line())
	# Whoever has to look first has the time for it: they wait longer than after an order.
	await used.call()
	await wait(ArmyOrders.USED_SECONDS + 1.2)
	expect(_same(_sel.selected, men), "%d of them wait for the second tap" % _sel.selected.size())
	tap_at(_dot(_far))
	expect(goes.call(), "a slow second tap sends nobody: '%s'" % line())
	# The first tap has shown the shrine; the second, just out of its reach, means it still.
	var shrine: Vector2 = map.shrines[0].global_position
	var beside: Vector2 = _dot(shrine) + Vector2(14, 0)
	_stop(men)
	await _in_hand(men)
	tap_at(screen_of(foe.get_visual_position()))
	await wait(0.8)
	tap_at(beside)
	await wait(0.4)
	tap_at(beside + Vector2(13, 0))
	expect(men.all(_goes_to.bind(shrine)), "beside the shrine the first tap showed the second sends them elsewhere: '%s'" % line())
	# The mark of a fight moves with every hit.
	_stop(men)
	await _in_hand(men)
	tap_at(screen_of(foe.get_visual_position()))
	await wait(0.8)
	for shift: float in [0.0, 150.0]:
		main._battlefield_feedback.fronts.assign([{"position": _far + Vector2(shift, 0), "target": "Infantry", "last_hit": GameManager.game_time, "last_sound": GameManager.game_time}])
		main.deck_orders.refresh()
		await wait(0.3)
		tap_at(_dot(_far) + Vector2(6, 0))
	expect(goes.call(), "the fight there has moved a little, and the second tap sends nobody: '%s'" % line())
	main._battlefield_feedback.fronts.clear()
	main.deck_orders.refresh()
	# Whoever falls in between changes nothing.
	await used.call()
	await wait(0.4)
	(men.pop_back() as UnitBase).take_damage(9999.0)
	await frames(3)
	tap_at(_dot(_far))
	expect(goes.call(), "after a loss the second tap sends nobody: '%s'" % line())
	remove(men + [foe])
	main._battlefield_feedback.fronts.clear()
	(main.deck_orders.handlers[&"field"] as FieldOrders)._hits.clear()
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()


## Soldiers who are sent: the shrine catches the thumb from 24 px, the sleeping Site only
## on its mark. A minute before it opens the Site catches as before.
func _a_thumb_beside_a_shrine() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var scout: UnitBase = place(T.SCOUT, 0, _field + Vector2(0, 60))
	scout.command_stop()
	await _in_hand(men)
	var shrine: Vector2 = _small.spot_of(map.shrines[0].global_position)
	var site: Vector2 = _small.spot_of(map.sacred_site.global_position)
	var away: Vector2 = Vector2(0, signf(shrine.y - site.y))
	var between: Vector2 = site + away * 9.0
	_small._sleeps = true
	expect(_small._goal_near(shrine + away * 5.0 + Vector2(-21, 0)) == shrine, "a thumb 21 px beside the shrine misses it")
	expect(_small._goal_near(shrine + away * 5.0 + Vector2(-27, 0)) != shrine, "the shrine catches from 27 px")
	expect(_small._goal_near(between) != site, "the sleeping Site catches from 9 px")
	expect(_small._goal_near(site) == site, "a tap on the sleeping Site is not the Site")
	expect(_small._mark_near(between) == site, "a look beside the Site misses it")
	_small._sleeps = false
	expect(_small._goal_near(between) == site, "the Site that matters misses the thumb 9 px beside it")
	_sel.select_many([scout] as Array[Node2D])
	expect(_small._goal_near(shrine + away * 5.0 + Vector2(-21, 0)) != shrine, "the Scout is drawn to a shrine 21 px away")
	for left: float in [SacredChip.NEAR_SECONDS + 5.0, SacredChip.NEAR_SECONDS - 5.0]:
		var seen: Dictionary = snap().duplicate(true)
		seen["field"]["sacred"]["wake_remaining"] = left
		_small.refresh(seen)
		expect(_small._sleeps == (left > SacredChip.NEAR_SECONDS), "with %d s to go the Site sleeps: %s" % [left, _small._sleeps])
	remove(men + [scout])


## The hand is empty after a "next", and its flag is still seen for a moment.
func _the_next_flag_stays() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	await _in_hand(men)
	tap_at(_dot(_far))
	await _in_hand(men)
	await rest(open_ground())
	var overlay: Node = map.get_node("CommandPaths")
	expect(_sel.selected.is_empty() and men.all(func(man: UnitBase) -> bool: return not man.queued_orders.is_empty()), "fixture: no next order: '%s'" % line())
	await wait(1.5)
	expect(overlay.get_queued_destination_markers().size() == 1, "nobody is picked, and the flag of the next order is gone")
	await wait(1.3)
	expect(overlay.get_queued_destination_markers().is_empty(), "the flag of the next order stays for ever")
	remove(men)


## For people who are sent a place beside a town is that place, for a look the town.
func _beside_a_town() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	await _in_hand(men)
	var home: Vector2 = _small.spot_of(tc.global_position)
	var beside: Vector2 = home + Vector2(9, -9)
	expect(_small._mark_near(beside) == home, "a look beside the town misses it")
	expect(_small._goal_near(beside) == beside, "sent beside the town they go into it")
	expect(_small._goal_near(home + Vector2(5, 4)) == home, "a tap on the town is not the town")
	var shrine: Vector2 = _small.spot_of(map.shrines[0].global_position)
	expect(_small._goal_near(shrine + Vector2(9, 8)) == shrine, "a tap beside a shrine misses it")
	# Where they stand already they are not sent again.
	for man: UnitBase in men:
		man.global_position = map.shrines[0].global_position + Vector2(10 * men.find(man), 0)
	expect(_small._goal_near(shrine + Vector2(9, 8)) == shrine + Vector2(9, 8) and _small._goal_near(shrine + Vector2(2, 3)) == shrine, "a shrine they hold draws the tap beside it")
	remove(men)


func _a_building_waits_for_its_place() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	await _in_hand(men)
	expect(snap()["field"]["sends"], "fixture: a tap on the small map does not send them")
	_sel.deck_tap = func(_place: Vector2) -> bool: return true
	expect(not snap()["field"]["sends"], "with a building in hand the small map still sends")
	var view: Vector2 = map.camera.position
	tap_at(_dot(_far))
	_sel.deck_tap = Callable()
	expect(map.camera.position.distance_to(view) > 200.0 and men.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE), "it does not look for the place of the building")
	remove(men)


# --- Out of sight, out of the hand ---

func _see_town() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	await _in_hand(men)
	tap(&"pad:look")
	expect(_sel.selected.is_empty() and map.camera.position.distance_to(tc.global_position) < 300.0, "See town keeps %d in the hand" % _sel.selected.size())
	# What comes next is a job, at once.
	expect(not _army.went_just_now(), "for two seconds no tap is a job")
	var scout: UnitBase = place(T.SCOUT, 0, _field)
	await look_at_place(_field)
	_sel.take_scout(scout)
	await wait(0.5)
	tap(&"pad:look")
	expect(_sel.selected == [scout], "See town lets the Scout go")
	expect(not card(&"field:raid").is_visible_in_tree(), "in peace a card leads back")
	# Out of a fight (a thumb beside an enemy, small 7:19) the card leads back to it.
	var foe: UnitBase = _foe(_field + Vector2(-30, 0))
	await _in_hand(men)
	var there: Vector2 = map.camera.position
	tap(&"pad:look")
	expect(_sel.selected.is_empty() and map.camera.position.distance_to(there) > 300.0, "See town stays with the fight")
	await wait(0.9)
	var raid: DeckCard = card(&"field:raid")
	expect(raid.is_visible_in_tree() and raid.caption == "Back" and raid.note == "to 3 soldiers", "nothing leads back to the fight: '%s' '%s'" % [raid.caption, raid.note])
	tap(&"field:raid")
	expect(map.camera.position.distance_to(there) < 60.0 and _same(_sel.selected, men), "back in the fight with %d in the hand" % _sel.selected.size())
	# Two thumbs hold nobody in the hand, and want to come back too.
	for man: UnitBase in men:
		man.command_attack(foe)
	await _nobody_picked()
	await wait(0.5)
	main.deck_orders.refresh()
	tap(&"pad:look")
	await wait(0.9)
	expect(raid.is_visible_in_tree() and raid.caption == "Back", "with nobody in the hand nothing leads back to the fight")
	tap(&"field:raid")
	expect(map.camera.position.distance_to(there) < 60.0 and _sel.selected.is_empty(), "back in the fight with %d in the hand, not nobody" % _sel.selected.size())
	remove(men + [scout, foe])


func _out_of_sight() -> void:
	# Nobody of them is on the screen, and there is a fight where they stand.
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var foe: UnitBase = _foe(_field + Vector2(-30, 0))
	await _in_hand(men)
	await look_at_place(_far)
	tap_at(_dot(tc.global_position + Vector2(0, 260)))
	expect(_sel.selected.is_empty(), "sent from out of sight they stay in the hand")
	# Out of a fight and out of the picture.
	_stop(men)
	await _in_hand(men)
	tap_at(_dot(tc.global_position))
	expect(_sel.selected.is_empty() and men.all(_is_running), "who runs home stays in the hand: %d, '%s'" % [_sel.selected.size(), line()])
	# He looks away from a fight and goes on looking round: it is no longer his.
	_stop(men)
	await _in_hand(men)
	tap_at(screen_of(foe.get_visual_position()))
	await wait(1.0)
	expect(_same(_sel.selected, men), "fixture: sent at a man they are gone")
	await look_at_place(_far)
	for turn: int in 11:
		await _look_round()
		await wait(0.4)
	expect(_sel.selected.is_empty(), "as long as he looks round they stay in the hand")
	# Picked for the place he looks for they stay.
	_stop(men)
	await _in_hand(men)
	await look_at_place(_far)
	for turn: int in 18:
		await _look_round()
		await wait(0.4)
	expect(_same(_sel.selected, men), "while he looks for their place they go")
	remove(men + [foe])


## Everybody on a phone sees some enemy at the farthest zoom.
func _an_enemy_far_from_them() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	map.camera.zoom = Vector2.ONE * 0.7
	var foe: UnitBase = _foe(_field + Vector2(-540, 0))
	# Somebody has to see him there.
	var eyes: UnitBase = place(T.VILLAGER, 0, foe.global_position + Vector2(20, 60))
	eyes.command_stop()
	await wait(0.3)
	await _in_hand(men)
	expect(FieldOrders.tiles_between(foe.global_position, men[0].global_position) > ArmyOrders.ENEMY_TILES and not _army.is_peace(), "fixture: he is too near, or out of view")
	tap_at(screen_of(_field + Vector2(120, 60)))
	expect(_sel.selected.is_empty() and men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING), "an enemy far from them keeps them: %d" % _sel.selected.size())
	# Nor when they are sent to where he stands, or at him: that is far away.
	for goal: Vector2 in [foe.global_position + Vector2(60, 60), foe.get_visual_position() + Vector2(0, -8)]:
		_stop(men)
		await _in_hand(men)
		tap_at(screen_of(goal))
		expect(_sel.selected.is_empty() and men.all(func(man: UnitBase) -> bool: return man.current_state != S.IDLE) and line() != "", "sent to an enemy far away %d stay: '%s'" % [_sel.selected.size(), line()])
	# He comes near: whoever is picked then stays, sent at him or past him.
	foe.global_position = _field + Vector2(-140, 0)
	foe.set("_visual_position", foe.global_position)
	await wait(0.4)
	for goal: Vector2 in [_field + Vector2(60, 90), foe.global_position + Vector2(0, -8)]:
		_stop(men)
		await _in_hand(men)
		tap_at(screen_of(goal))
		expect(_same(_sel.selected, men), "beside an enemy they leave the hand with an order: '%s'" % line())
	# But not when the order leads out of the picture.
	_stop(men)
	await _in_hand(men)
	tap_at(_dot(_far))
	expect(_sel.selected.is_empty(), "sent away over the small map %d stay: '%s'" % [_sel.selected.size(), line()])
	foe.global_position = _field + Vector2(-540, 0)
	foe.set("_visual_position", foe.global_position)
	# In your hand and used: four seconds. Never used: seven.
	_stop(men)
	_sel.deselect_all()
	await _in_hand(men)
	await wait(5.0)
	expect(_same(_sel.selected, men), "never sent, they are gone after five seconds")
	await wait(3.0)
	expect(_sel.selected.is_empty(), "eight seconds later they are still there")
	remove(men + [foe, eyes])
	map.camera.zoom = Vector2.ONE


# --- Who is meant ---

func _the_few_who_ride_elsewhere() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 5, _field)
	var riders: Array[Node2D] = _squad(T.CAVALRY, 2, _field + Vector2(60, 40))
	await _nobody_picked()
	for rider: UnitBase in riders:
		rider.command_attack_move(_far)
	await frames(2)
	main.deck_orders.refresh()
	expect(snap()["army"]["would"] == 5, "the button counts %d" % snap()["army"]["would"])
	tap(&"army:all")
	expect(_same(_sel.selected, men) and line() == "5 picked. 2 march on.", "Army takes %d: '%s'" % [_sel.selected.size(), line()])
	# Their own button takes them, and so does a hold.
	_sel.deselect_all()
	await wait(0.7)
	main.deck_orders.refresh()
	tap(&"army:cavalry")
	expect(_same(_sel.selected, riders), "Riders takes %d" % _sel.selected.size())
	_sel.deselect_all()
	await wait(0.7)
	main.deck_orders.refresh()
	await hold(&"army:all", 0.6)
	expect(_sel.selected.size() == 7, "a hold takes %d" % _sel.selected.size())
	# Who marches to them belongs to them.
	_sel.deselect_all()
	for rider: UnitBase in riders:
		rider.command_stop()
		rider.command_attack_move(_field + Vector2(-20, 20))
	await wait(0.7)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_sel.selected.size() == 7, "who marches to them is left out: %d" % _sel.selected.size())
	remove(men + riders)


## Nobody picked: down on a man who fights.
func _pull_on_a_man_in_a_fight() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var others: Array[Node2D] = _squad(T.ARCHER, 2, _field + Vector2(420, 200))
	var down := Vector2(3, 50)
	await _nobody_picked()
	var spot: Vector2 = screen_of(men[1].get_visual_position())
	pull(spot, down)
	expect((men + others).all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE), "in peace a stroke down with nobody picked is an order: '%s'" % line())
	var foe: UnitBase = _foe(_field + Vector2(-24, 0))
	await _nobody_picked()
	for man: UnitBase in men:
		man.command_attack(foe)
	await frames(3)
	spot = screen_of(men[1].get_visual_position())
	touch(0, spot, true)
	move(0, spot, spot + down)
	expect(_army.marks.plate_shown() == "Fall back", "the plate says '%s'" % _army.marks.plate_shown())
	touch(0, spot + down, false)
	expect(men.all(_army.is_falling_back) and line().begins_with("3 "), "they do not fall back: '%s'" % line())
	expect(_sel.selected.is_empty() and others.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE), "%d are in the hand, or the others run" % _sel.selected.size())
	# Beside them it is nothing.
	for man: UnitBase in men:
		man.command_attack(foe)
	await wait(0.6)
	pull(screen_of(_field + Vector2(150, 90)), down)
	expect(not men.any(_army.is_falling_back), "a stroke beside them is an order")
	remove(men + others + [foe])


func _who_is_under_the_finger() -> void:
	# An animal under the finger, and a man who only walks by.
	var deer: Node2D = null
	for entry: Node in get_tree().get_nodes_in_group("resources"):
		if entry is WildlifeNode and is_instance_valid(entry) and entry.kind == "deer":
			deer = entry
			break
	expect(deer != null, "fixture: no animal")
	if deer != null:
		await look_at_place(deer.global_position)
		var man: UnitBase = place(T.INFANTRY, 0, deer.global_position + Vector2(22, 6))
		man.command_stop()
		await _none_in_hand()
		expect(_sel._get_node_at(deer.global_position, true) == man, "fixture: he does not stand near enough")
		var found: Dictionary = _sel._find_under(deer.global_position, true, TapRules.Picked.NOTHING, null)
		expect(found["node"] is WildlifeNode, "the finger is on the animal and means %s" % found["node"])
		found = _sel._find_under(man.get_visual_position() + Vector2(0, -10), true, TapRules.Picked.NOTHING, null)
		expect(found["node"] == man, "the finger is on him and means %s" % found["node"])
		remove([man])
	# In peace who only walks past takes no order away.
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var passer: UnitBase = place(T.ARCHER, 0, _field + Vector2(130, 60))
	await _in_hand(men)
	passer.command_move(_field + Vector2(130, 400))
	await frames(2)
	tap_at(screen_of(passer.get_visual_position()))
	expect(_sel.selected.is_empty() and men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING), "a man who walks by takes the tap: %s" % [_sel.selected])
	_stop(men)
	passer.command_stop()
	await _in_hand(men)
	tap_at(screen_of(passer.get_visual_position()))
	expect(_sel.selected == [passer], "a man who stands there does not take the tap: %s" % [_sel.selected])
	remove(men + [passer])
	# Behind a building of his: only right on what one sees of him.
	var house: BuildingBase = main._spawn_building(B.BARRACKS, 1, map.world_to_tile(_field))
	house.complete_instantly()
	men = _squad(T.INFANTRY, 3, _field + Vector2(60, 130))
	await _in_hand(men)
	await wait(0.4)
	var wall: Vector2 = Garrison.footprint_center(house) + Vector2(0, -30)
	expect(_sel._enemy_building_under(wall) == house, "fixture: no wall")
	var foe: UnitBase = _foe(wall)
	for away: float in [6.0, 20.0]:
		var figure: Vector2 = foe.get_visual_position() + Vector2(0, -10)
		foe.global_position += wall + Vector2(away + 8.0, 0) - figure
		foe.set("_visual_position", foe.global_position)
		await frames(2)
		var there: float = _sel._unit_figure_distance(foe, wall)
		for hidden: bool in [false, true]:
			if hidden:
				var echo := Sprite2D.new()
				echo.name = "OccludedUnitEcho"
				foe.add_child(echo)
			var meant: Node2D = _sel._enemy_near(wall)
			expect(_sel._is_outline(foe) == hidden, "fixture: no outline")
			expect(meant == (foe if there <= (SelectionManager.HIDDEN_HIT_PX if hidden else SelectionManager.ROOF_HIT_PX) else house),
				"%s, %.0f beside him: the finger means %s" % ["hidden" if hidden else "before it", there, "him" if meant == foe else "the building"])
			if hidden:
				foe.get_node("OccludedUnitEcho").free()
	# The finger on his very outline means him, with whatever he does; beside it the wall.
	var worker: UnitBase = place(T.VILLAGER, 1, wall)
	worker.command_stop()
	worker.set_process(false)
	foe.global_position += Vector2(900, 0)
	foe.set("_visual_position", foe.global_position)
	var overlay: Node = map.get_node("UnitOcclusionOverlay")
	overlay.allow_headless_fixture = true
	overlay.set_process(false)
	worker.global_position = house.get("_sprite").global_position + Vector2(0, -8)
	worker.set("_visual_position", worker.global_position)
	await look_at_place(worker.global_position)
	overlay._process(0.11)
	var on_line: Vector2 = Vector2.INF
	for x: int in range(-30, 31, 2):
		for y: int in range(-60, 10, 2):
			var at: Vector2 = worker.global_position + Vector2(x, y)
			if not on_line.is_finite() and _sel._is_touch_on_unit_echo(worker, at) and _sel._enemy_building_under(at) == house:
				on_line = at
	expect(on_line.is_finite(), "fixture: no outline behind the house")
	for attacked: bool in [false, true]:
		for man: UnitBase in men:
			if attacked:
				man.command_attack_building(house)
		expect(_sel._enemy_near(on_line) == worker, "%s: the finger on his outline means the building" % ("attacked" if attacked else "quiet"))
		expect(_sel._enemy_near(on_line + Vector2(45, 0)) != worker, "beside his outline it means him")
	_stop(men)
	await _none_in_hand()
	expect(_sel._get_node_at(on_line) == worker, "with nobody picked the finger on his outline means the building")
	main._player_buildings[1].erase(house)
	house.free()
	remove(men + [foe, worker])


## Men with blades run from three tiles, Archers shoot from there.
func _a_short_way_out() -> void:
	var enemies: Array[UnitBase] = [_foe(_field + Vector2(-30, 0))]
	var none: Array[Vector2] = []
	var back: Vector2 = _field + Vector2(155, 0)
	for type: int in [T.INFANTRY, T.CAVALRY, T.ARCHER]:
		var men: Array[Node2D] = _squad(type, 2, _field)
		for man: UnitBase in men:
			man.command_attack(enemies[0])
		await frames(2)
		var far: float = FieldOrders.tiles_between(PullBack.middle(men), back)
		expect(far > PullBack.BLADES_STEP_TILES and far < PullBack.STEP_TILES, "fixture: %.1f tiles" % far)
		var run: int = PullBack.runners(men, enemies, [], Vector2.INF, none, back).size()
		expect(run == (0 if type == T.ARCHER else 2), "%s: %d of 2 run" % [T.find_key(type), run])
		remove(men)
	remove(enemies)


# --- Helpers ---

func _dot(world: Vector2) -> Vector2:
	return _small.global_position + _small.spot_of(world)


func _squad(type: int, count: int, at: Vector2) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		men.append(place(type, 0, at + Vector2(index % 4 * 18, index / 4 * 16)))
	_stop(men)
	return men


## An enemy who does nothing and does not fall.
func _foe(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	foe.set_process(false)
	return foe


## A finger that draws the map a little to one side and back.
func _look_round() -> void:
	var from: Vector2 = open_ground()
	touch(0, from, true)
	for step_of: int in 4:
		move(0, from + Vector2(step_of * 12, 0), from + Vector2((step_of + 1) * 12, 0))
		await frames(1)
	touch(0, from + Vector2(48, 0), false)


func _none_in_hand() -> void:
	_sel.deselect_all()
	await wait(0.75)
	main.deck_orders.refresh()


func _nobody_picked() -> void:
	await look_at_place(_field)
	await _none_in_hand()


func _in_hand(men: Array[Node2D]) -> void:
	await _nobody_picked()
	_sel.select_many(men)
	await frames(3)
	main.deck_orders.refresh()


func _goes_to(man: UnitBase, goal: Vector2) -> bool:
	return man.current_state == S.MOVING and man.attack_move and FieldOrders.tiles_between(man.move_target, goal) < 8.0


func _is_running(man: UnitBase) -> bool:
	return man.current_state == S.MOVING and not man.attack_move


func _stop(men: Array) -> void:
	for man: UnitBase in men:
		man.command_stop()


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


## A walkable place far from the field, not on the way home, whose dot lies clear of every mark.
func _away_from_marks() -> Vector2:
	var marks: Array = map.shrines.map(func(shrine: Node2D) -> Vector2: return shrine.global_position) + [tc.global_position, map.sacred_site.global_position]
	for entry: Variant in main._player_buildings[1]:
		if is_instance_valid(entry):
			marks.append(entry.global_position)
	for x: int in range(6, MapData.MAP_WIDTH - 6, 3):
		for y: int in range(6, MapData.MAP_HEIGHT - 6, 3):
			var at: Vector2 = map.tile_to_world(Vector2i(x, y))
			if map.is_tile_walkable(Vector2i(x, y)) and FieldOrders.tiles_between(at, _field) > 24.0 \
					and FieldOrders.tiles_between(at, tc.global_position) > FieldOrders.tiles_between(_field, tc.global_position) \
					and marks.all(func(mark: Vector2) -> bool: return _small.spot_of(mark).distance_to(_small.spot_of(at)) > FieldMinimap.SHRINE_REACH + 4.0):
				return at
	expect(false, "no free place on the small map")
	return _field


func _open_field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-7, 8):
				for y: int in range(-4, 5):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position
