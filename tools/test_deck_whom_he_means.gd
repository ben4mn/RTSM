extends "res://tools/test_deck_main_army.gd"
## What the tenth round of test players proved: whom a button, an alarm or a finger
## means when several could be meant, and that a tap that comes late does nothing.


func run_cases() -> void:
	case_name = "deck_whom_he_means"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_army = main.deck_orders.handlers[&"army"]
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type != T.VILLAGER))
	_field = _open_field()
	_home = tc.global_position + Vector2(-120, 130)
	await _a_small_party_fights()
	await _he_does_what_the_line_says()
	await _first_he_sees_them()
	await _a_group_beside_the_picture()
	await _hurt_men_in_the_hand()
	await _the_scout_in_between()
	await _one_man_he_has_touched()
	await _a_man_by_himself()
	await _the_place_of_the_x()
	await _a_long_pull_down()
	await _riders_at_the_first_town()


## Four Archers and a Warrior fight in view, the main army stands elsewhere: Archers
## are the four, and the nine others stay where they are.
func _a_small_party_fights() -> void:
	var there: Vector2 = _far_from_both()
	var bows: Array[Node2D] = _squad(T.ARCHER, 4, there)
	var party: Array[Node2D] = bows + _squad(T.INFANTRY, 1, there + Vector2(0, 40))
	var army: Array[Node2D] = _squad(T.ARCHER, 9, _field) + _squad(T.INFANTRY, 5, _field + Vector2(0, 50))
	var foe: UnitBase = _foe(there + Vector2(60, 20))
	await _nobody_picked(there)
	for man: UnitBase in party:
		man.command_attack(foe)
	await frames(4)
	main.deck_orders.refresh()
	tap(&"army:archer")
	expect(_same(_sel.selected, bows), "Archers takes %d, not the 4 who fight here: '%s'" % [_sel.selected.size(), line()])
	remove(party + army + [foe])


## "Tap Army again to see the others." He sends these first and taps Army twice: it leads
## to the others, not to the same seven once more (veteran 3:05).
func _he_does_what_the_line_says() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 7, _field)
	var others: Array[Node2D] = _squad(T.ARCHER, 4, _far_from_both())
	_army._sees_told = 0
	await _nobody_picked(_field)
	tap(&"army:all")
	await wait(0.2)
	tap(&"army:all")
	expect(_same(_sel.selected, men) and line() == "Tap Army again to see the others.", "after two quick taps it says '%s'" % line())
	await wait(0.6)
	tap_at(screen_of(_field + Vector2(150, 60)))
	expect(_sel.selected.is_empty(), "fixture: the order leaves %d in the hand" % _sel.selected.size())
	await wait(0.6)
	tap(&"army:all")
	expect(_same(_sel.selected, men), "Army takes %d, not the 7 in view" % _sel.selected.size())
	await wait(0.8)
	tap(&"army:all")
	expect(_same(_sel.selected, others) and _is_seen(others), "one more tap takes %d, not the 4 others: '%s'" % [_sel.selected.size(), line()])
	remove(men + others)


## His two Riders fight, and he looks somewhere else. Riders leads to them before it
## brings more of them (owner 2, 2:44).
func _first_he_sees_them() -> void:
	var there: Vector2 = _far_from_both()
	var riders: Array[Node2D] = _squad(T.CAVALRY, 2, there)
	var others: Array[Node2D] = _squad(T.CAVALRY, 1, _home)
	var foe: UnitBase = _foe(there + Vector2(50, 10))
	await _nobody_picked(there)
	for man: UnitBase in riders:
		man.command_attack(foe)
	await frames(4)
	main.deck_orders.refresh()
	tap(&"army:cavalry")
	expect(_same(_sel.selected, riders), "fixture: %d picked" % _sel.selected.size())
	await look_at_place(_field)
	await wait(0.8)
	tap(&"army:cavalry")
	expect(_same(_sel.selected, riders) and _is_seen(riders), "Riders takes %d, and one sees them %s: '%s'" % [_sel.selected.size(), _is_seen(riders), line()])
	remove(riders + others + [foe])


## None of them in view: those a little outside are meant, unless there are twice as
## many elsewhere.
func _a_group_beside_the_picture() -> void:
	var far: Vector2 = tc.global_position + Vector2(0, 140)
	for many: bool in [false, true]:
		await _nobody_picked(_field)
		var view: Rect2 = _army.picker.get_view()
		var beside: Array[Node2D] = _squad(T.CAVALRY, 3, Vector2(view.position.x - view.size.x * 0.12, view.get_center().y))
		var others: Array[Node2D] = _squad(T.CAVALRY, 7 if many else 5, far)
		await frames(2)
		main.deck_orders.refresh()
		expect(not _is_seen(beside), "fixture: they are in view")
		expect(not view.grow(view.size.x * 0.3).has_point(far), "fixture: the others are beside it as well")
		tap(&"army:cavalry")
		expect(_same(_sel.selected, others if many else beside), "3 beside the picture, %d far away: Riders takes %d" % [others.size(), _sel.selected.size()])
		await _nobody_picked(_field)
		tap(&"army:all")
		expect(_same(_sel.selected, others), "Army is the larger group, not %d" % _sel.selected.size())
		remove(beside + others)


## Save hurt means those in his hand too, wherever they are, and lights up for them.
func _hurt_men_in_the_hand() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _far_from_both())
	for man: UnitBase in men.slice(0, 2):
		man.hp = man.max_hp * 0.2
	# Below 60 % he runs only when nobody is red.
	(men[2] as UnitBase).hp = men[2].max_hp * 0.5
	await _nobody_picked(_field)
	expect(card(&"army:hurt").look == DeckCard.Look.GREY or not card(&"army:hurt").is_visible_in_tree(), "fixture: Save hurt is lit for nobody here")
	_sel.select_many(men)
	await frames(2)
	main.deck_orders.refresh()
	expect(card(&"army:hurt").is_visible_in_tree() and card(&"army:hurt").look != DeckCard.Look.GREY, "two hurt men in the hand, and Save hurt is not lit")
	tap(&"army:hurt")
	expect((men[0] as UnitBase).is_resting and (men[1] as UnitBase).is_resting and not (men[2] as UnitBase).is_resting, "they do not run home: '%s'" % line())
	expect(_same(_sel.selected, men.slice(2)), "%d stay in the hand" % _sel.selected.size())
	remove(men)


## Freshly picked people wait while the Scout gets his order: the small map still sends
## them afterwards.
func _the_scout_in_between() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _field)
	var scout: UnitBase = place(T.SCOUT, 0, _field + Vector2(-90, 40))
	var foe: UnitBase = _foe(_field + Vector2(90, 0))
	for ordered: bool in [false, true]:
		await _nobody_picked(_field)
		for man: UnitBase in men:
			man.command_attack(foe)
		await frames(4)
		main.deck_orders.refresh()
		tap(&"army:all")
		if ordered:
			await wait(0.6)
			tap_at(screen_of(foe.get_visual_position() + Vector2(0, -10)))
		expect(_same(_sel.selected, men) and _army.can_send() != ordered, "fixture: %d picked, the small map sends them %s" % [_sel.selected.size(), _army.can_send()])
		_sel.take_scout(scout)
		await frames(2)
		_sel.send_scout(_home)
		await frames(2)
		expect(_same(_sel.selected, men) and _army.can_send() != ordered, "ordered %s, the Scout is gone: %d picked, the small map sends them %s" % [ordered, _sel.selected.size(), _army.can_send()])
	remove(men + [scout, foe])


## In a fight he touches one man, then the next: he looks for somebody. With more people
## in the hand, or picked by a button, such a tap is an order.
func _one_man_he_has_touched() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field + Vector2(-90, 0)), place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(90, 0))]
	var foes: Array[Node2D] = []
	for man: UnitBase in men:
		foes.append(_foe(man.global_position + Vector2(30, 0)))
	await _nobody_picked(_field)
	for index: int in men.size():
		(men[index] as UnitBase).command_attack(foes[index])
	await wait(0.4)
	var body := Vector2(-4, -8)
	tap_at(screen_of(men[0].get_visual_position() + body))
	expect(_same(_sel.selected, [men[0]]), "fixture: a tap on him picks %d" % _sel.selected.size())
	await wait(0.8)
	tap_at(screen_of(men[2].get_visual_position() + body))
	expect(_same(_sel.selected, [men[2]]), "a tap on the next man picks %s: '%s'" % [_sel.selected, line()])
	# An enemy nearer to the finger is an order for him.
	await wait(0.8)
	tap_at(screen_of(foes[1].get_visual_position() + Vector2(4, -8)))
	expect((men[2] as UnitBase).attack_target == foes[1] and men[1] not in _sel.selected, "a tap on an enemy beside another man is no attack: '%s'" % line())
	# From far away a finger covers both.
	map.camera.zoom = Vector2.ONE * 0.42
	await look_at_place(_field)
	await wait(0.8)
	tap_at(screen_of(foes[0].get_visual_position() + Vector2(-2, -8)))
	expect((men[2] as UnitBase).attack_target == foes[0] and men[0] not in _sel.selected, "from far away a tap on an enemy beside another man is no attack: '%s'" % line())
	map.camera.zoom = Vector2.ONE
	await look_at_place(_field)
	await wait(0.8)
	_sel.select_many([men[0], men[1]] as Array[Node2D])
	await wait(0.1)
	var orders: int = (men[0] as UnitBase).orders_given
	tap_at(screen_of(men[2].get_visual_position() + body))
	expect((men[0] as UnitBase).orders_given > orders and men[2] not in _sel.selected, "with two in the hand a tap on a third is no order: '%s'" % line())
	remove(men + foes)


## Six fight and win, and one of his men stands or walks far from that by himself: the
## finger on him picks him, and nobody runs. While they lose, or with somebody beside him,
## it is an order (owner, round 12, 5:30: 26 ran).
func _a_man_by_himself() -> void:
	map.camera.zoom = Vector2.ONE * 0.6
	for way: String in ["stands", "walks", "they lose", "two of them", "an enemy near"]:
		var men: Array[Node2D] = _squad(T.INFANTRY, 2 if way == "they lose" else 6, _field + Vector2(300, 0))
		var foes: Array[Node2D] = [_foe(_field + Vector2(340, 10)), _foe(_field + Vector2(340, 40))]
		var one: UnitBase = place(T.ARCHER, 0, _field + Vector2(-260, 0))
		one.command_stop()
		var beside: Array[Node2D] = []
		if way == "two of them":
			beside.append(place(T.ARCHER, 0, one.global_position + Vector2(70, 0)))
			(beside[0] as UnitBase).command_stop()
		elif way == "an enemy near":
			beside.append(_foe(one.global_position + Vector2(-230, 0)))
		for man: UnitBase in men:
			man.command_attack(foes[0])
		await _nobody_picked(_field)
		if way == "an enemy near":
			one.command_stop()
		elif way == "walks":
			one.command_move(one.global_position + Vector2(0, 300))
		await frames(3)
		_sel.select_many(men)
		main.deck_orders.refresh()
		await wait(0.6)
		expect(SelectionManager.is_in_fight(men) and _sel.is_picked_in_view(), "fixture, %s: they do not fight in view" % way)
		var orders: int = (men[0] as UnitBase).orders_given
		tap_at(screen_of(one.get_visual_position() + Vector2(0, -8)))
		var picks: bool = way in ["stands", "walks"]
		expect(_same(_sel.selected, [one]) == picks, "%s: a tap on him picks %d: '%s'" % [way, _sel.selected.size(), line()])
		expect(((men[0] as UnitBase).orders_given == orders) == picks, "%s: the tap is an order for the others %s: '%s'" % [way, (men[0] as UnitBase).orders_given > orders, line()])
		remove(men + foes + beside + [one])
	map.camera.zoom = Vector2.ONE


## The X has let them go, and a tap where it stood comes a little late: it picks nobody
## and says nothing. After a while the place is a place on the map again.
func _the_place_of_the_x() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	await _nobody_picked(_field)
	tap(&"army:all")
	await wait(0.3)
	var spot: Vector2 = center(&"pad:back")
	var man: UnitBase = place(T.ARCHER, 0, world_of(spot))
	man.command_stop()
	tap(&"pad:back")
	expect(_sel.selected.is_empty(), "fixture: X leaves %d in the hand" % _sel.selected.size())
	await wait(1.4)
	tap_at(screen_of(man.get_visual_position() + Vector2(0, -6)))
	expect(_sel.selected.is_empty(), "a late tap on X picks %d: '%s'" % [_sel.selected.size(), line()])
	await wait(1.6)
	tap_at(screen_of(man.get_visual_position() + Vector2(0, -6)))
	expect(_same(_sel.selected, [man]), "the place of X stays deaf: '%s'" % line())
	remove(men + [man])


## A long and hasty pull down beside his men moves the picture, and the line says how
## they fall back. Not in peace.
func _a_long_pull_down() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field + Vector2(-190, -40))
	var way := Vector2(6, 150)
	_army._flights_told = 0
	await _nobody_picked(_field)
	_sel.select_many(men)
	deck.say("")
	pull(screen_of(_field + Vector2(60, -60)), way)
	expect(line() == "", "in peace it says '%s'" % line())
	var foe: UnitBase = _foe(_field + Vector2(-164, -40))
	await _nobody_picked(_field)
	for man: UnitBase in men:
		man.command_attack(foe)
	await frames(4)
	_sel.select_many(men)
	var view: Vector2 = map.camera.position
	pull(screen_of(_field + Vector2(60, -60)), way)
	expect(line() == "Pull Army down: they fall back." and map.camera.position != view, "it says '%s'" % line())
	expect(not men.any(_army.is_falling_back) and _same(_sel.selected, men), "a look round is an order")
	remove(men + [foe])


## With a second town far away: raiders are at the first, his Riders fight them, and a tap
## behind the raiders goes on with that. It is no way out of a fight.
func _riders_at_the_first_town() -> void:
	var second: BuildingBase = main._spawn_building(BuildingData.BuildingType.TOWN_CENTER, 0, map.world_to_tile(_far_from_both()))
	second.complete_instantly()
	var at: Vector2 = tc.global_position + Vector2(-170, 90)
	var riders: Array[Node2D] = _squad(T.CAVALRY, 4, at)
	var foes: Array[Node2D] = [_foe(at + Vector2(-34, 0)), _foe(at + Vector2(-34, 20)), _foe(at + Vector2(-50, 10))]
	await _nobody_picked(at)
	for man: UnitBase in riders:
		man.command_attack(foes[0])
	await frames(4)
	_sel.select_many(riders)
	await frames(2)
	tap_at(screen_of(at + Vector2(-190, 10)))
	await frames(3)
	expect(not riders.any(func(man: UnitBase) -> bool: return man.current_state == S.MOVING and not man.attack_move), "his Riders run from three raiders at home: '%s'" % line())
	remove(riders + foes)
