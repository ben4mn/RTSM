extends "res://tools/test_deck_fight_hand.gd"
## What the third round of test players stumbled over in a fight: where Save hurt
## stands, which tap leads out of his town, who Army means and when the view stays,
## how long the attackers stay in the hand, and a man who falls or slips away.

var _army: ArmyOrders
var _pad: SquadPad


func run_cases() -> void:
	case_name = "deck_fight_habits"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_look = (main.deck_orders.handlers[&"pad"] as PadOrders).look
	_army = main.deck_orders.handlers[&"army"]
	_pad = deck.panel(&"squad")
	_field = _open_field()
	await _save_hurt_stands_through_a_fight()
	await _the_saved_stay_away()
	await _out_of_his_town()
	await _out_of_the_arrows()
	await _winners_go_on()
	await _one_beside_the_way_out()
	await _an_assault_goes_on()
	await _who_is_there_goes_on()
	await _the_view_stays_on_the_fight()
	await _men_under_a_button()
	await _few_on_their_way_to_a_shrine()
	await _let_go_after_the_fight()
	await _one_tap_is_one_order()
	await _he_has_just_fallen()
	await _he_steps_into_the_dark()
	await _many_are_there_already()


func _save_hurt_stands_through_a_fight() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var foe: UnitBase = _foe(_field + Vector2(-26, 0))
	await _ready_with(men)
	expect(not _pad.cards[&"army:hurt"].is_visible_in_tree(), "fixture: Save hurt is there before the fight")
	foe.command_attack(men[0])
	await step_until(func() -> bool: return men[0].hp < men[0].max_hp, 6.0)
	await wait(0.8)
	expect(_pad.cards[&"army:hurt"].is_visible_in_tree() and _pad.cards[&"army:hurt"].look == DeckCard.Look.GREY, "no Save hurt in a fight, before somebody is badly hurt")
	var orders: Array = men.map(func(unit: UnitBase) -> int: return unit.orders_given)
	tap(&"army:hurt")
	expect(men.map(func(unit: UnitBase) -> int: return unit.orders_given) == orders and line() == "Nobody here is badly hurt.", "a tap too early says '%s'" % line())
	# Nobody is red yet, but one has lost half his health: the press means him (first 4:12).
	# Siege has no health bar to save: it is slow, and it stays (owner 5:26).
	var ram: UnitBase = place(T.SIEGE, 0, _field + Vector2(-50, 40))
	ram.hp = ram.max_hp * 0.2
	men[1].hp = men[1].max_hp * 0.5
	await wait(0.7)
	expect(_pad.cards[&"army:hurt"].look == DeckCard.Look.GREY, "fixture: half his health is badly hurt")
	tap(&"army:hurt")
	expect(line().begins_with("1 hurt runs home") and men[1].is_resting and not ram.is_resting and men[1] not in _sel.selected, "pressed a little early it says '%s'" % line())
	remove([ram])
	_sel.deselect_all()
	await wait(1.0)
	expect(_pad.cards[&"army:hurt"].is_visible_in_tree(), "with nobody picked it goes in the middle of the fight")
	remove(men + [foe])


## He was saved, enemies came near the town, and Army took him back into the fight,
## where he fell (small 2, 2:42).
func _the_saved_stay_away() -> void:
	var resting: Resting = main.get_node("Resting")
	var saved: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(40, 90))
	var others: Array[Node2D] = _squad(T.INFANTRY, 3, tc.global_position + Vector2(-70, 120))
	var foe: UnitBase = _foe(tc.global_position + Vector2(110, 110))
	saved.hp = saved.max_hp * 0.3
	await look_at_place(tc.global_position + Vector2(0, 60))
	resting.rest([saved], tc)
	await frames(12)
	resting.step(0.25)
	expect(resting.is_resting(saved), "an enemy near the town wakes a man who is badly hurt")
	await wait(0.65)
	tap(&"army:all")
	expect(saved not in _sel.selected and _sel.selected.size() == 3, "Army takes the saved one: %d" % _sel.selected.size())
	saved.hp = saved.max_hp * 0.6
	resting.step(0.25)
	expect(not resting.is_resting(saved), "half healed he does not help against an enemy at home")
	remove(others + [saved, foe])


## A tap behind a raid in the middle of his buildings (raider 3:01).
func _out_of_his_town() -> void:
	var men: Array[Node2D] = [place(T.CAVALRY, 0, _field), place(T.CAVALRY, 0, _field + Vector2(0, 20))]
	var foe: UnitBase = _foe(_field + Vector2(26, 0))
	await _ready_with(men)
	var armed: Array[UnitBase] = [foe]
	var home: Vector2 = tc.global_position
	var none: Array[Vector2] = []
	var camp: Vector2 = _field + Vector2(60, 20)
	var known: Array[Vector2] = [camp]
	var back: Vector2 = _field + Vector2(-190, 30)
	expect(FieldOrders.tiles_between(back, camp) < PullBack.CLEAR_TILES, "fixture: too far from the Camp")
	expect(PullBack.runners(men, armed, [], home, none, back, known).size() == 2, "a tap behind a raid is no way out")
	known.append(_field + Vector2(-230, 60))
	expect(PullBack.runners(men, armed, [], home, none, back, known).size() == 2, "Riders do not get past his next building")
	remove(men)
	# Men on foot: on the way home a House of his is not in the way, what shoots is.
	men = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(0, 20))]
	await _ready_with(men)
	expect(PullBack.runners(men, armed, [], home, none, back, known).size() == 2, "a House of his on the way home holds them (small 5:00)")
	expect(PullBack.runners(men, armed, [], home, none, back, known, known).is_empty(), "to a tower of his is a way out")
	# Farther into his land who is sent beside his next building is sent at it.
	foe.global_position = _field + Vector2(-110, 10)
	var on: Vector2 = _field + Vector2(190, -30)
	expect(PullBack.runners(men, armed, [], home, none, on).size() == 2, "fixture: no way out on that side")
	known = [_field + Vector2(230, -60)]
	expect(PullBack.runners(men, armed, [], home, none, on, known).is_empty(), "to his next building is a way out")
	remove(men)
	# At home Riders defend it like everybody else: past the enemy is no way out.
	var town_side: Vector2 = tc.global_position + Vector2(-160, 170)
	men = [place(T.CAVALRY, 0, town_side), place(T.CAVALRY, 0, town_side + Vector2(0, 20))]
	foe.global_position = town_side + Vector2(30, 10)
	expect(PullBack.runners(men, armed, [], home, none, town_side + Vector2(200, 10)).is_empty(), "two Riders at home run past the raider instead of fighting him")
	remove(men + [foe])


func _out_of_the_arrows() -> void:
	var town: BuildingBase = _building(B.TOWN_CENTER, _field)
	var reach: float = town.tower_attack_range
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field + Vector2(-reach * 0.8, 0)), place(T.INFANTRY, 0, _field + Vector2(-reach * 0.8, 20))]
	await _ready_with(men)
	for man: UnitBase in men:
		man.command_attack_building(town)
	var none: Array[UnitBase] = []
	var home: Vector2 = tc.global_position
	var house: Vector2 = _field + Vector2(-reach - 260, 60)
	var known: Array[Vector2] = [town.global_position, house]
	var towns: Array[Vector2] = [town.global_position]
	var out: Vector2 = _field + Vector2(-reach - 200, 0)
	expect(PullBack.runners(men, none, [town], home, towns, out, known).size() == 2, "out of the arrows, beside a House, is no way out")
	expect(PullBack.runners(men, none, [town], home, towns, _field + Vector2(-reach * 0.8, 60), known, towns).is_empty(), "under the arrows is a way out")
	# On the far side of his town the finger beside a House means that House.
	for man: UnitBase in men:
		man.global_position.x = _field.x + reach * 0.8
	expect(home.x < _field.x, "fixture: home lies on the other side")
	known = [town.global_position, _field + Vector2(reach + 260, 60)]
	expect(PullBack.runners(men, none, [town], home, towns, _field + Vector2(reach + 200, 0), known).is_empty(), "beside his next House, farther into his land, they run")
	remove(men)
	_raze(town)


## Three against one, and a tap on the next place: "3 run and do not fight." (first 0:43).
## Whoever is three times as strong as all who are there goes on and fights. Home from
## out there they run all the same, and out of arrows.
func _winners_go_on() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var armed: Array[UnitBase] = [_foe(_field + Vector2(26, 0))]
	await _ready_with(men)
	var home: Vector2 = tc.global_position
	var none: Array[Vector2] = []
	var towns: Array[Vector2] = [home]
	var back: Vector2 = _field + Vector2(-500, 60)
	expect(FieldOrders.tiles_between(back, home) > FieldOrders.TOWN_FIGHT_TILES and FieldOrders.tiles_between(_field, home) > FieldOrders.TOWN_FIGHT_TILES, "fixture: too near to home")
	expect(PullBack.runners(men, armed, [], home, none, back, none, none, towns).is_empty(), "three against one run away")
	expect(PullBack.runners(men, armed, [], home, none, home + Vector2(60, 90), none, none, towns).size() == 3, "called home they fight on")
	expect(not PullBack.is_losing(men, armed, []), "three against one lose")
	# One more of them comes along.
	armed.append(_foe(_field + Vector2(300, 0)))
	expect(PullBack.runners(men, armed, [], home, none, back, none, none, towns).size() == 3, "three against two fight on")
	armed.append(_foe(_field + Vector2(300, 20)))
	expect(PullBack.is_losing(men, armed, []), "three against three do not lose")
	remove([armed.pop_back(), armed.pop_back()])
	# In the town they defend the others go on, too.
	var at_home: Array[Vector2] = [_field + Vector2(-100, 0)]
	expect(PullBack.runners(men, armed, [], at_home[0], none, _field + Vector2(-200, 0), none, none, at_home).is_empty(), "at home three run from one")
	var tower: BuildingBase = _building(B.WATCH_TOWER, _field + Vector2(120, 0))
	for man: UnitBase in men:
		man.command_attack_building(tower)
	await frames(2)
	expect(PullBack.runners(men, armed, [tower], home, none, back, none, none, towns).size() == 3, "out of the arrows of a tower nobody runs")
	# However many they are: with arrows on them nobody has won.
	men.append_array(_squad(T.INFANTRY, 15, _field + Vector2(20, 0)))
	remove(armed)
	armed.clear()
	for man: UnitBase in men:
		man.command_attack_building(tower)
	await frames(2)
	expect(PullBack.runners(men, armed, [tower], home, none, back, none, none, towns).size() == men.size(), "eighteen stay under the arrows of a tower")
	remove(men)
	_raze(tower)


## One of them stands beside the way back, not on it: that is a way out. On it he is not.
func _one_beside_the_way_out() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var armed: Array[UnitBase] = [_foe(_field + Vector2(-60, -110)), _foe(_field + Vector2(70, 0)), _foe(_field + Vector2(74, 16)), _foe(_field + Vector2(74, -16)), _foe(_field + Vector2(80, 8))]
	await _ready_with(men)
	var none: Array[Vector2] = []
	var back: Vector2 = _field + Vector2(-300, 0)
	expect(PullBack.runners(men, armed, [], Vector2.INF, none, back).size() == 3, "one who stands beside the way holds them")
	armed[0].global_position = _field + Vector2(-110, -10)
	expect(PullBack.runners(men, armed, [], Vector2.INF, none, back).is_empty(), "they run past one who stands on their way")
	remove(men + armed)


## Most of them fight at the edge or elsewhere, and one more tap moved the view away
## from those one watches (small 2, 2:38; raider 3:54).
## Twenty men at his Town Center: a tap beyond the town made them all run, deeper into
## his land. Three raiders may leave to any side.
func _an_assault_goes_on() -> void:
	var town: BuildingBase = _building(B.TOWN_CENTER, _field)
	var men: Array[Node2D] = _squad(T.INFANTRY, UnitBattleSense.MANY_UNDER_ARROWS, _field + Vector2(-100, -20))
	var foes: Array[UnitBase] = [_foe(_field + Vector2(-20, -10)), _foe(_field + Vector2(-20, 10)), _foe(_field + Vector2(-20, 30))]
	await frames(3)
	var home: Vector2 = tc.global_position
	var towns: Array[Vector2] = [town.global_position]
	var beyond: Vector2 = _field + Vector2(300, -420)
	var back: Vector2 = _field + Vector2(-700, 0)
	expect(home.x < _field.x and FieldOrders.tiles_between(beyond, _field) > PullBack.CLEAR_TILES, "fixture: home lies on the left, the place beyond his town")
	expect(PullBack.runners(men, foes, [town], home, towns, beyond, towns).is_empty(), "a tap beyond his town makes the attackers run")
	expect(PullBack.runners(men, foes, [town], home, towns, back, towns).size() == men.size(), "the way home is no way out")
	expect(PullBack.runners(men.slice(0, 3), foes, [town], home, towns, beyond, towns).size() == 3, "raiders cannot leave to the side")
	var far_away: Array[Vector2] = [town.global_position + Vector2(1600, 0)]
	expect(PullBack.runners(men, foes, [], home, far_away, beyond, []).size() == men.size(), "far from his towns the side is no way out")
	remove(men + foes)
	_raze(town)


## The hand is empty at every next House (three of three times for a reviewer): the
## tap sends those who are there, and never calls the army across the map.
func _who_is_there_goes_on() -> void:
	var first: BuildingBase = _building(B.HOUSE, _field + Vector2(-60, 0))
	var next: BuildingBase = _building(B.HOUSE, _field + Vector2(90, 60))
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _field + Vector2(-60, 70))
	var away: Array[Node2D] = _squad(T.INFANTRY, 3, tc.global_position + Vector2(0, 160))
	await look_at_place(_field)
	_sel.deselect_all()
	await step(0.2)
	UnitBattleSense.send_at(men, first)
	await wait(0.9)
	_tap(_wall_of(next))
	var goes: Callable = func(unit: UnitBase) -> bool:
		return unit.attack_building_target == next or unit.attack_move and FieldOrders.tiles_between(unit.move_target, next.global_position) < 4.0
	expect(men.all(goes), "those at the first House do not take the next one: '%s'" % line())
	expect(line() in ["4 attack the House.", "4 to the House."] and _sel.selected.is_empty(), "%d picked, '%s'" % [_sel.selected.size(), line()])
	expect(not away.any(func(unit: UnitBase) -> bool: return unit.current_state != S.IDLE), "the men at home go too")
	# On their way to it counts, wherever they are now.
	_stop(men)
	for unit: UnitBase in men:
		unit.global_position = _field + Vector2(-900, 500)
		unit.command_move(first.global_position + Vector2(0, 90))
	await wait(0.9)
	_tap(_wall_of(next))
	expect(line() == "4 to the House." and men.all(goes), "who is on his way there does not go to the next House: '%s'" % line())
	# Nobody there: it says how.
	remove(men)
	MapJobs._enemies_told = 0
	await wait(0.9)
	_tap(_wall_of(next))
	expect(line() in ["Enemy House. Tap Army, then tap it.", "Nobody picked. Tap Army."] and not away.any(func(unit: UnitBase) -> bool: return unit.current_state != S.IDLE), "with nobody there it says '%s'" % line())
	# An enemy beside them, too. Nobody was in the hand, and nobody is afterwards.
	men = _squad(T.INFANTRY, 4, _field + Vector2(-60, 70))
	var foe: UnitBase = _foe(_field + Vector2(40, 110))
	await wait(0.9)
	_sel.deselect_all()
	await wait(0.9)
	# They have walked round the House meanwhile, and see no farther than two tiles.
	(men[0] as UnitBase).command_stop()
	men[0].global_position = foe.global_position + Vector2(-50, -10)
	expect(await step_until(func() -> bool: return map.is_entity_visible_to_player(foe, 0), 3.0), "fixture: they do not see him")
	_tap(foe.get_visual_position() + Vector2(0, -10))
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_target == foe) and _sel.selected.is_empty(), "an enemy beside them: %d picked, '%s'" % [_sel.selected.size(), line()])
	remove(men + away + [foe])
	_raze(first)
	_raze(next)


func _the_view_stays_on_the_fight() -> void:
	var front: Array[Node2D] = _squad(T.INFANTRY, 2, _field)
	var others: Array[Node2D] = _squad(T.INFANTRY, 7, _field + Vector2(900, 600))
	var foe: UnitBase = _foe(_field + Vector2(-26, 0))
	await wait(0.4)
	for unit: UnitBase in front:
		unit.command_attack(foe)
	_sel.select_many(front + others)
	await look_at_place(_field + Vector2(70, 30))
	snap()
	expect(&"army:all" not in deck.snapshot["army"]["eyes"], "an eye although the fight is in view")
	var camera: Vector2 = map.camera.position
	await wait(0.65)
	tap(&"army:all")
	await wait(0.6)
	expect(map.camera.position.distance_to(camera) < 1.0, "the view leaves the fight: %s" % (map.camera.position - camera))
	remove(front + others + [foe])


## Two at home stood under "See town", and Army flew to three far away (small 2, 0:29).
func _men_under_a_button() -> void:
	var at_home: Array[Node2D] = _squad(T.INFANTRY, 2, tc.global_position + Vector2(-60, 120))
	var away: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	_sel.deselect_all()
	await look_at_place(tc.global_position)
	var button: Vector2 = card(&"pad:look").get_global_rect().get_center()
	for index: int in 2:
		at_home[index].global_position = world_of(button + Vector2(index * 6, 16))
	await wait(0.65)
	main.deck_orders.refresh()
	var who: Dictionary = _army.who()
	expect(who["groups"].all(func(group: Dictionary) -> bool: return group["seen"].is_empty()), "fixture: one sees them beside the button")
	tap(&"army:all")
	expect(_same(_sel.selected, at_home), "Army takes %d elsewhere, not the two under the button" % _sel.selected.size())
	expect(at_home.any(func(unit: UnitBase) -> bool: return _look.is_seen(unit.global_position)), "they stay under the button")
	remove(at_home + away)


func _few_on_their_way_to_a_shrine() -> void:
	var shrine: Node2D = Opening.nearest_shrine(map)
	var few: Array[Node2D] = _squad(T.INFANTRY, 3, tc.global_position + Vector2(-60, 120))
	var others: Array[Node2D] = _squad(T.INFANTRY, 2, _field)
	_sel.deselect_all()
	await frames(3)
	for unit: UnitBase in few:
		unit.command_attack_move(shrine.global_position)
	await look_at_place(_field + Vector2(1200, 0))
	await wait(0.65)
	main.deck_orders.refresh()
	expect(_army.who()["guards"].size() == 3, "three on their way to a shrine are no guards: %d" % _army.who()["guards"].size())
	tap(&"army:all")
	expect(_same(_sel.selected, others), "Army calls them back from their way: %d" % _sel.selected.size())
	remove(others)
	_sel.deselect_all()
	await wait(0.65)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, few), "with nobody else Army does not take them: %d" % _sel.selected.size())
	# Stopped on their way by an enemy they are no guards but the group that fights.
	others = _squad(T.INFANTRY, 5, tc.global_position + Vector2(200, 160))
	for index: int in few.size():
		few[index].global_position = _field + Vector2(index * 16, 0)
		few[index].command_attack_move(shrine.global_position)
	_sel.deselect_all()
	main.deck_orders.refresh()
	var foe: UnitBase = _foe(few[0].global_position + Vector2(20, 0))
	expect(await step_until(func() -> bool: return few.all(func(unit: UnitBase) -> bool: return unit.current_state == S.ATTACKING), 6.0), "fixture: nobody stops them")
	await look_at_place(_field + Vector2(1500, 0))
	await wait(0.65)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, few), "Army leaves those alone who fight on their way: '%s'" % line())
	remove(few + others + [foe])


func _let_go_after_the_fight() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var foe: UnitBase = _foe(_field + Vector2(-26, 0))
	await _ready_with(men)
	await wait(5.0)
	expect(_sel.selected.size() == 3, "let go while they fight")
	remove([foe])
	_stop(men)
	await wait(ArmyOrders.USED_SECONDS + PullBack.HIT_SECONDS + 0.8)
	expect(_sel.selected.is_empty(), "still picked %d s after the fight" % roundi(ArmyOrders.USED_SECONDS + PullBack.HIT_SECONDS))
	remove(men)


## A rider at an Archer kept him and went for the tapped one "next".
func _one_tap_is_one_order() -> void:
	var rider: UnitBase = place(T.CAVALRY, 0, _field)
	var man: UnitBase = place(T.INFANTRY, 0, _field + Vector2(0, 30))
	var bow: UnitBase = place(T.ARCHER, 1, _field + Vector2(24, 0))
	var foe: UnitBase = _foe(_field + Vector2(90, 0))
	bow.command_stop()
	await _ready_with([rider, man])
	rider.command_attack(bow, false, false)
	_tap(foe.get_visual_position() + Vector2(0, -10))
	expect(rider.attack_target == foe and man.attack_target == foe and rider.queued_orders.is_empty(), "a tap on an enemy is not for everybody now: '%s'" % line())
	remove([rider, man, bow, foe])


## The finger was on its way to a man before a building, and he fell (raider 1:40).
func _he_has_just_fallen() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, _field + Vector2(60, 0))
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field + Vector2(-60, 60)), place(T.INFANTRY, 0, _field + Vector2(-60, 80))]
	await _ready_with(men)
	var wall: Vector2 = _wall_of(barracks)
	var guard: UnitBase = _foe(wall + Vector2(0, 14))
	var next: UnitBase = _foe(wall + Vector2(46, 14))
	await wait(0.4)
	expect(_sel._enemy_near(wall) == guard, "fixture: he does not stand under the finger")
	guard.die()
	expect(_sel._enemy_near(wall) != barracks, "the finger on a man who has just fallen means the building")
	men[0].command_attack(next)
	men[0].global_position = wall + Vector2(20, 20)
	expect(_sel._enemy_near(wall) == next, "nor does it mean the next one")
	await wait(0.9)
	next.global_position = wall + Vector2(400, 200)
	await frames(3)
	expect(_sel._enemy_near(wall) == barracks, "later it does not mean the building again")
	remove(men + [next])
	_raze(barracks)


## Four riders at a House, sent at an Archer who stands at the edge of the light:
## they turned back to the House at once (raider 2:45).
func _he_steps_into_the_dark() -> void:
	var house: BuildingBase = _building(B.BARRACKS, _field + Vector2(60, 0))
	var riders: Array[Node2D] = _squad(T.CAVALRY, 3, _field + Vector2(-40, 0))
	var bow: UnitBase = place(T.ARCHER, 1, _field + Vector2(-170, 40))
	bow.damage = 0.0
	bow.command_stop()
	await step_until(func() -> bool: return map.is_entity_visible_to_player(house, 0) and map.is_entity_visible_to_player(bow, 0), 3.0)
	UnitBattleSense.send_at(riders, house)
	await step(0.3)
	expect(riders.all(func(rider: UnitBase) -> bool: return rider.attack_building_target == house), "fixture: they do not hit it")
	UnitBattleSense.send_at(riders, bow)
	expect(riders.all(func(rider: UnitBase) -> bool: return rider.attack_target == bow), "fixture: they do not take the order")
	var last_seen: Vector2 = bow.global_position
	# He is gone from one moment to the next, far away in the dark.
	bow.global_position = _field + Vector2(-1500, 900)
	await step_until(func() -> bool: return riders.all(func(rider: UnitBase) -> bool: return rider.attack_target == null), 2.0)
	expect(riders.all(func(rider: UnitBase) -> bool: return rider.current_state == S.MOVING and rider.attack_move and rider.move_target.distance_to(last_seen) < 90.0), "they do not go to where he was last seen: %s" % [riders.map(func(rider: UnitBase) -> int: return rider.current_state)])
	expect(await step_until(func() -> bool: return riders.any(func(rider: UnitBase) -> bool: return rider.global_position.distance_to(last_seen) < 100.0), 12.0), "they do not get there")
	expect(await step_until(func() -> bool: return riders.all(func(rider: UnitBase) -> bool: return rider.attack_building_target == house), 20.0), "with nobody there they do not go back to the building")
	# What was to come after him does not wait for the building.
	bow.global_position = _field + Vector2(-170, 40)
	bow.command_stop()
	await step_until(func() -> bool: return riders.all(func(rider: UnitBase) -> bool: return rider._is_valid_target(bow)), 3.0)
	UnitBattleSense.send_at(riders, bow)
	var next: Vector2 = _field + Vector2(-100, 380)
	NextOrders.give(riders, next, null)
	bow.global_position = _field + Vector2(-1500, 900)
	expect(await step_until(func() -> bool: return riders.all(func(rider: UnitBase) -> bool: return rider.global_position.distance_to(next) < 100.0), 25.0), "they lost him, and the next place waits until the building falls")
	remove(riders + [bow])
	_raze(house)


## Two riders sent after a man under the arrows, where eight fight already.
func _many_are_there_already() -> void:
	var town: BuildingBase = _building(B.TOWN_CENTER, _field)
	var reach: float = town.tower_attack_range
	var there: Array[Node2D] = _squad(T.INFANTRY, UnitBattleSense.MANY_UNDER_ARROWS, _field + Vector2(reach * 0.6, -20))
	var prey: UnitBase = _foe(_field + Vector2(reach + 80, 0))
	prey.speed = 70.0
	var riders: Array[Node2D] = _squad(T.CAVALRY, 2, _field + Vector2(reach + 190, -10))
	await frames(3)
	UnitBattleSense.send_at(there, town)
	UnitBattleSense.send_at(riders, prey)
	prey.command_move(town.global_position + Vector2(-80, 40))
	var nearest: Array[float] = [INF]
	await step_until(func() -> bool:
		for unit: UnitBase in riders + there + [prey]:
			unit.hp = unit.max_hp
		for rider: UnitBase in riders:
			nearest[0] = minf(nearest[0], rider.global_position.distance_to(town.global_position))
		return nearest[0] < reach - 10.0, 12.0)
	expect(nearest[0] < reach - 10.0, "two stop at the edge although eight fight there: %.0f of %.0f" % [nearest[0], reach])
	remove(riders + there + [prey])
	_raze(town)
