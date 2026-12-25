extends "res://tools/deck_fixture.gd"
## Who Army and a type button mean: the main army and not a few recruits, never the
## three who hold the Site, everybody who fights before your eyes. What a second tap
## adds. Who is hit in a melee, and which way soldiers fall back.

const T := UnitData.UnitType
const S := UnitBase.State

var _sel: SelectionManager
var _army: ArmyOrders
var _field: Vector2
var _home: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_main_army"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_army = main.deck_orders.handlers[&"army"]
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type != T.VILLAGER))
	_field = _open_field()
	_home = tc.global_position + Vector2(-120, 130)
	await _a_few_at_home()
	await _a_man_fights_before_your_eyes()
	await _the_others_of_this_kind()
	await _a_type_of_the_main_army()
	await _one_who_stands_alone()
	await _a_fight_elsewhere()
	await _three_hold_the_site()
	await _a_few_take_it_early()
	await _guards_in_the_picture()
	await _a_type_leaves_its_guard()
	await _one_strikes_at_the_site()
	await _one_is_sent_from_the_army()
	_on_the_same_march()
	await _armed_men_first()
	await _back_around_them()


## Recruits in view and the army elsewhere: Army means the army, and one more tap the
## recruits. Half as many as the army are one themselves.
func _a_few_at_home() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 8, _field)
	var few: Array[Node2D] = _squad(T.ARCHER, 3, _home)
	await _nobody_picked(tc.global_position)
	tap(&"army:all")
	expect(_same(_sel.selected, men) and _is_seen(men), "Army takes %d, the main army are 8, and leads there %s: '%s'" % [_sel.selected.size(), _is_seen(men), line()])
	for more: int in 2:
		await wait(0.8)
		tap(&"army:all")
	expect(_same(_sel.selected, few) and _is_seen(few), "one more tap takes %d, not the 3 at home: '%s'" % [_sel.selected.size(), line()])
	# The button of their kind takes them at once.
	await _nobody_picked(tc.global_position)
	tap(&"army:archer")
	expect(_same(_sel.selected, few), "Archers takes %d, not the 3 in view" % _sel.selected.size())
	few.append_array(_squad(T.ARCHER, 1, _home + Vector2(0, 40)))
	await _nobody_picked(tc.global_position)
	tap(&"army:all")
	expect(_same(_sel.selected, few), "half as many in view are no army: %d picked, '%s'" % [_sel.selected.size(), line()])
	remove(men + few)


func _a_man_fights_before_your_eyes() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 6, _field)
	var one: Array[Node2D] = _squad(T.INFANTRY, 1, _home)
	var foe: UnitBase = _foe(_home + Vector2(20, 0))
	await _nobody_picked(tc.global_position)
	(one[0] as UnitBase).command_attack(foe)
	await frames(3)
	var view: Vector2 = map.camera.position
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, men + one) and map.camera.position == view, "a man fights in view and Army takes %d of 7: '%s'" % [_sel.selected.size(), line()])
	expect(line() == "7 picked. 6 are elsewhere.", "it says '%s'" % line())
	# Three who fight somewhere else are not the main army.
	var raid: Array[Node2D] = _squad(T.CAVALRY, 3, _far_from_both())
	var other: UnitBase = _foe(raid[0].global_position + Vector2(24, 20))
	for man: UnitBase in raid:
		man.command_attack(other)
	await _nobody_picked(tc.global_position)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, men + one), "one fights in view, three elsewhere, six stand: Army takes %d of 7, %d of the raid: '%s'" % [_sel.selected.size(), raid.filter(func(man: Node2D) -> bool: return man in _sel.selected).size(), line()])
	remove(men + one + raid + [foe, other])


## In a fight a second tap on a type button brings the others of that kind.
func _the_others_of_this_kind() -> void:
	var here: Array[Node2D] = _squad(T.CAVALRY, 3, _field)
	var bows: Array[Node2D] = _squad(T.ARCHER, 3, _field + Vector2(-60, 0))
	var others: Array[Node2D] = _squad(T.CAVALRY, 5, _home)
	var foe: UnitBase = _foe(_field + Vector2(70, 10))
	await _nobody_picked(_field)
	for man: UnitBase in here + bows:
		man.command_attack(foe)
	await frames(3)
	main.deck_orders.refresh()
	var view: Vector2 = map.camera.position
	tap(&"army:cavalry")
	expect(_same(_sel.selected, here), "Riders takes %d, not the 3 who fight here" % _sel.selected.size())
	await wait(0.8)
	tap(&"army:cavalry")
	expect(_same(_sel.selected, here + others) and map.camera.position == view, "one more tap takes %d of all 8, the view stays %s: '%s'" % [_sel.selected.size(), map.camera.position == view, line()])
	expect(line() == "5 more Riders picked.", "it says '%s'" % line())
	# In a hurry, or after an order, a second tap only makes sure of those here.
	for hurried: bool in [true, false]:
		_sel.deselect_all()
		await wait(0.8)
		main.deck_orders.refresh()
		tap(&"army:cavalry")
		if not hurried:
			await wait(0.8)
			tap_at(screen_of(foe.get_visual_position() + Vector2(0, -10)))
			await wait(0.8)
		tap(&"army:cavalry")
		expect(_same(_sel.selected, here), "hurried %s: the second tap takes %d, not the 3 here: '%s'" % [hurried, _sel.selected.size(), line()])
	remove(here + bows + others + [foe])


## One of each in view, away from home, and the main army elsewhere: Archers means those
## who are with it, as Army does (raider 2:56). A party of Archers alone is one of its own.
func _a_type_of_the_main_army() -> void:
	var there: Vector2 = _far_from_both()
	var men: Array[Node2D] = _squad(T.INFANTRY, 5, _field)
	var bows: Array[Node2D] = _squad(T.ARCHER, 5, _field + Vector2(0, 50))
	var party: Array[Node2D] = _squad(T.ARCHER, 1, there)
	var others: Array[Node2D] = _squad(T.INFANTRY, 1, there + Vector2(20, 0))
	await _nobody_picked(there)
	tap(&"army:archer")
	expect(_same(_sel.selected, bows), "1 in view, 5 with the army: Archers takes %d: '%s'" % [_sel.selected.size(), line()])
	# He fights: he and those of the main army.
	var foe: UnitBase = _foe(there + Vector2(-20, 0))
	await _nobody_picked(there)
	(party[0] as UnitBase).command_attack(foe)
	await frames(3)
	main.deck_orders.refresh()
	tap(&"army:archer")
	expect(_same(_sel.selected, party + bows) and line() == "6 Archers picked. 5 are elsewhere.", "one fights in view: Archers takes %d, '%s'" % [_sel.selected.size(), line()])
	remove(others)
	for fights: bool in [true, false]:
		await _nobody_picked(there)
		if fights:
			(party[0] as UnitBase).command_attack(foe)
		else:
			remove([foe])
			(party[0] as UnitBase).command_stop()
		await frames(3)
		main.deck_orders.refresh()
		tap(&"army:archer")
		expect(_same(_sel.selected, party), "only Archers in view, in a fight %s: the button takes %d of them: '%s'" % [fights, _sel.selected.size(), line()])
	remove(men + bows + party)


## While several fight in view, one who stands by himself is not called away (veteran 4:37).
func _one_who_stands_alone() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _field)
	var one: Array[Node2D] = _squad(T.INFANTRY, 1, _field + Vector2(0, -330))
	var foe: UnitBase = _foe(_field + Vector2(-20, 0))
	for id: StringName in [&"army:all", &"army:infantry"]:
		await _nobody_picked(_field)
		for man: UnitBase in men:
			man.command_attack(foe)
		await frames(3)
		main.deck_orders.refresh()
		expect(_army.picker.is_on_screen(one[0]), "fixture: he is not on the screen")
		tap(id)
		expect(_same(_sel.selected, men), "%s takes %d, not the 4 who fight: '%s'" % [id, _sel.selected.size(), line()])
	# In peace everybody in view is meant.
	remove([foe])
	for man: UnitBase in men:
		man.command_stop()
	await _nobody_picked(_field)
	tap(&"army:all")
	expect(_sel.selected.size() == 5, "in peace Army takes %d of 5 in view" % _sel.selected.size())
	remove(men + one)


## Those in view stand about, others fight far away: a double tap leads to them.
func _a_fight_elsewhere() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _home)
	var others: Array[Node2D] = _squad(T.INFANTRY, 5, _field)
	var foe: UnitBase = _foe(_field + Vector2(30, 40))
	for man: UnitBase in others:
		man.command_attack(foe)
	await _nobody_picked(tc.global_position)
	tap(&"army:all")
	expect(_same(_sel.selected, men), "Army takes %d, not the 4 in view" % _sel.selected.size())
	await frames(2)
	tap(&"army:all")
	expect(_same(_sel.selected, others) and _is_seen(others), "a double tap takes %d of the 5 who fight elsewhere: '%s'" % [_sel.selected.size(), line()])
	remove(men + others + [foe])


## Three stay at the Site while many are there. Of a few everybody goes.
func _three_hold_the_site() -> void:
	var site: Node2D = map.sacred_site
	var began: float = GameManager.game_time
	GameManager.game_time = maxf(began, site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS + 5.0)
	for count: int in [5, 7, 12]:
		var men: Array[Node2D] = _squad(T.INFANTRY, count, site.global_position + Vector2(-27, -16), 3)
		await _nobody_picked(site.global_position)
		var held: int = _army.picker.census()["guards"].size()
		expect(held == 3, "%d stand there and %d hold it" % [count, held])
		tap(&"army:all")
		var taken: int = count if count < 9 else count - 3
		expect(_sel.selected.size() == taken, "of %d at the Site Army takes %d: '%s'" % [count, _sel.selected.size(), line()])
		expect(count < 9 or line() == "9 picked. 3 stay at the Site.", "it says '%s'" % line())
		# From elsewhere it is the same, also with two somewhere else.
		var two: Array[Node2D] = _squad(T.INFANTRY, 2, _far_from_both()) if count > 5 else ([] as Array[Node2D])
		await _nobody_picked(tc.global_position)
		tap(&"army:all")
		expect(_sel.selected.size() == taken, "from home Army takes %d of %d: '%s'" % [_sel.selected.size(), count, line()])
		remove(two)
		if count == 12:
			# In two groups: the line still tells who stays behind.
			var far: Array[Node2D] = _squad(T.INFANTRY, 6, _far_from_both())
			await _nobody_picked(site.global_position)
			for said: Dictionary in [_army.picker.army(true), _army.picker.of_type(T.INFANTRY, true)]:
				expect(said["units"].size() == 15 and said["line"] == "9 here, 6 elsewhere. 3 stay at the Site.", "held it takes %d and says '%s'" % [said["units"].size(), said["line"]])
			remove(far)
		# Pulled down, everybody leaves.
		await _nobody_picked(site.global_position)
		pull(center(&"army:all"), Vector2(0, 40))
		expect(men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING and not man.attack_move), "Army pulled down leaves %d of %d there" % [men.filter(func(man: UnitBase) -> bool: return man.current_state != S.MOVING).size(), count])
		remove(men)
	GameManager.game_time = began


## Long before it opens a few go and take it, as they do a shrine: the next tap on Army
## does not call them back (veteran 1:41).
func _a_few_take_it_early() -> void:
	var site: Node2D = map.sacred_site
	var began: float = GameManager.game_time
	GameManager.game_time = minf(began, site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS - 60.0)
	var men: Array[Node2D] = _squad(T.INFANTRY, 4, _field)
	var few: Array[Node2D] = _squad(T.INFANTRY, 3, _field + Vector2(0, 60))
	await _nobody_picked(_field)
	for man: UnitBase in few:
		man.command_attack_move(site.global_position)
	await frames(2)
	main.deck_orders.refresh()
	expect(_same(_army.picker.census()["guards"], few), "on their way there %d are counted as its guards" % _army.picker.census()["guards"].size())
	tap(&"army:all")
	expect(_same(_sel.selected, men), "Army takes %d, not the 4 who stay: '%s'" % [_sel.selected.size(), line()])
	for man: UnitBase in few:
		man.global_position = site.global_position + Vector2(few.find(man) * 16 - 16, 0)
		man.command_stop()
	await _nobody_picked(_field)
	expect(_same(_army.picker.census()["guards"], few), "in its ring %d are counted as its guards" % _army.picker.census()["guards"].size())
	remove(men + few)
	GameManager.game_time = began


## Three hold a shrine at the edge of his picture, and an enemy or a fight is in it too:
## Army took the three along each time (owner 3:55; Medium 2:47, 3:03). Two others are no
## army: then all go.
func _guards_in_the_picture() -> void:
	var shrine: Node2D = _open_shrine()
	var beside: Vector2 = shrine.global_position + (_field - shrine.global_position).normalized() * 520.0
	map.camera.zoom = Vector2.ONE * 0.42
	var guards: Array[Node2D] = _squad(T.INFANTRY, 3, shrine.global_position)
	for count: int in [2, 3, 9]:
		for fights: bool in [false, true]:
			var men: Array[Node2D] = _squad(T.INFANTRY, count, beside)
			var foe: UnitBase = _foe(beside + Vector2(30, 0))
			await _nobody_picked((shrine.global_position + beside) * 0.5)
			if fights:
				for man: UnitBase in men:
					man.command_attack(foe)
			await frames(2)
			main.deck_orders.refresh()
			expect(_same(_army.picker.census()["guards"], guards), "fixture: %d guards" % _army.picker.census()["guards"].size())
			tap(&"army:all")
			var name: String = "%d %s and 3 at the shrine" % [count, "fight" if fights else "stand there"]
			expect(_same(_sel.selected, men if count > 2 else men + guards), "%s: Army takes %d, '%s'" % [name, _sel.selected.size(), line()])
			if count > 2:
				_stop(men)
				await _nobody_picked((shrine.global_position + beside) * 0.5)
				pull(center(&"army:all"), Vector2(0, 40))
				expect(guards.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING), "%s: pulled down, Army leaves the guards there" % name)
				for man: UnitBase in guards:
					man.global_position = shrine.global_position + Vector2(guards.find(man) * 16 - 16, 0)
				_stop(guards)
			remove(men + [foe])
	# The army is elsewhere: two who fight before his eyes come along with it, two who
	# only stand there are not meant, and the three stay in both cases.
	var army: Array[Node2D] = _squad(T.INFANTRY, 8, _home)
	for fights: bool in [true, false]:
		var few: Array[Node2D] = _squad(T.INFANTRY, 2, beside)
		var foe: UnitBase = _foe(beside + Vector2(30, 0) if fights else _far_from_both())
		await _nobody_picked((shrine.global_position + beside) * 0.5)
		if fights:
			for man: UnitBase in few:
				man.command_attack(foe)
		await frames(2)
		main.deck_orders.refresh()
		expect(army.all(func(man: UnitBase) -> bool: return not _army.picker.is_on_screen(man)), "fixture: the army is in view")
		tap(&"army:all")
		expect(_same(_sel.selected, few + army if fights else army), "two %s, 8 are elsewhere, 3 hold the shrine: Army takes %d, '%s'" % [
			"fight" if fights else "stand there", _sel.selected.size(), line()])
		remove(few + [foe])
	# An enemy near the three alone: they look after themselves, the army is meant.
	var near: UnitBase = _foe(shrine.global_position + Vector2(140, 0))
	await _nobody_picked(shrine.global_position)
	expect(_army.picker.is_on_screen(near) and _army.picker._is_threatened(guards), "fixture: no enemy near the shrine")
	tap(&"army:all")
	expect(_same(_sel.selected, army), "an enemy near the shrine and Army takes %d: '%s'" % [_sel.selected.size(), line()])
	remove([near])
	# Four elsewhere are more than three guards; two are not.
	for count: int in [4, 2]:
		remove(army)
		army = _squad(T.INFANTRY, count, _home)
		await _nobody_picked(shrine.global_position)
		tap(&"army:all")
		expect(_same(_sel.selected, army if count > 3 else guards), "three guards alone in view, %d elsewhere: Army takes %d, '%s'" % [count, _sel.selected.size(), line()])
	remove(army + guards)
	map.camera.zoom = Vector2.ONE


## One Archer holds the shrine, two more and nine Warriors stand beside it: the Archers
## button leaves him there. With only two others of any type it takes everybody.
func _a_type_leaves_its_guard() -> void:
	var shrine: Node2D = _open_shrine()
	var beside: Vector2 = shrine.global_position + (_field - shrine.global_position).normalized() * 520.0
	map.camera.zoom = Vector2.ONE * 0.42
	var guard: Array[Node2D] = _squad(T.ARCHER, 1, shrine.global_position)
	var bows: Array[Node2D] = _squad(T.ARCHER, 2, beside + Vector2(0, 40))
	var men: Array[Node2D] = _squad(T.INFANTRY, 9, beside)
	for crowd: bool in [true, false]:
		if not crowd:
			remove(men)
		await _nobody_picked((shrine.global_position + beside) * 0.5)
		expect(_same(_army.picker.census()["guards"], guard), "fixture: %d guards" % _army.picker.census()["guards"].size())
		tap(&"army:archer")
		expect(_same(_sel.selected, bows if crowd else bows + guard), "with 9 Warriors there %s: Archers takes %d, '%s'" % [crowd, _sel.selected.size(), line()])
		expect(not crowd or line() == "2 Archers picked. 1 stays at the shrine.", "it says '%s'" % line())
	remove(guard + bows)
	map.camera.zoom = Vector2.ONE


## One of twelve at the Site strikes somebody: three stay all the same, seen from there and
## from home. When half of them fight for it, all are the army.
func _one_strikes_at_the_site() -> void:
	var site: Node2D = map.sacred_site
	var began: float = GameManager.game_time
	GameManager.game_time = maxf(began, site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS + 5.0)
	var men: Array[Node2D] = _squad(T.INFANTRY, 12, site.global_position + Vector2(-27, -16), 3)
	for place: Vector2 in [site.global_position, tc.global_position]:
		for count: int in [1, 6]:
			_stop(men)
			await _nobody_picked(place)
			# Those farthest from the middle, who do not hold it.
			var by_far: Array = men.duplicate()
			by_far.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.global_position.distance_to(site.global_position) > b.global_position.distance_to(site.global_position))
			var foe: UnitBase = _foe((by_far[0] as Node2D).global_position + Vector2(20, 0))
			for index: int in count:
				(by_far[index] as UnitBase).attack_target = foe
				(by_far[index] as UnitBase).current_state = S.ATTACKING
			main.deck_orders.refresh()
			var guards: int = _army.picker.census()["guards"].size()
			tap(&"army:all")
			expect(_sel.selected.size() == (9 if count == 1 else 12), "%d of 12 fight at the Site, %d hold it, from %s Army takes %d: '%s'" % [count, guards, "there" if place == site.global_position else "home", _sel.selected.size(), line()])
			remove([foe])
	remove(men)
	GameManager.game_time = began


## He sends one Rider to the shrine beside which his army stands: Army leaves him to it
## (veteran 2:24).
func _one_is_sent_from_the_army() -> void:
	var shrine: Node2D = _open_shrine()
	var men: Array[Node2D] = _squad(T.INFANTRY, 8, shrine.global_position + Vector2(signf(_field.x - shrine.global_position.x) * 260.0, 0))
	expect(men.all(func(man: UnitBase) -> bool: return _army.picker._belongs_to(man, shrine) and not _army.picker._is_at_post(man, shrine)), "fixture: they do not stand beside the shrine")
	var rider: UnitBase = place(T.CAVALRY, 0, men[0].global_position + Vector2(0, 30))
	await _nobody_picked(men[0].global_position)
	rider.command_attack_move(shrine.global_position)
	await frames(2)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, men), "Army takes %d of 9, with the one who is sent: '%s'" % [_sel.selected.size(), line()])
	rider.global_position = shrine.global_position + Vector2(20, 0)
	await step_until(func() -> bool: return rider.current_state == S.IDLE, 20.0)
	await _nobody_picked(men[0].global_position)
	tap(&"army:all")
	expect(_same(_sel.selected, men), "once he is there Army takes %d of 9: '%s'" % [_sel.selected.size(), line()])
	# Of five who are sent there three meet an enemy: the other two are no guards.
	remove([rider])
	var foe: UnitBase = _foe(men[0].global_position + Vector2(-26, 0))
	for index: int in men.size():
		if index < 5:
			(men[index] as UnitBase).command_attack_move(shrine.global_position)
		if index < 3:
			men[index].attack_target = foe
			men[index].current_state = S.ATTACKING
	expect(_army.picker.census()["guards"].is_empty(), "five go there, three of them fight, and %d count as its guards" % _army.picker.census()["guards"].size())
	remove(men + [foe])


## The one that lies farthest from every building.
func _open_shrine() -> Node2D:
	var best: Node2D = null
	var farthest: float = -INF
	for shrine: Node2D in map.shrines:
		var clear: float = INF
		for building: Node2D in main._player_buildings[0] + main._player_buildings[1]:
			clear = minf(clear, FieldOrders.tiles_between(building.global_position, shrine.global_position))
		if clear > farthest:
			farthest = clear
			best = shrine
	return best


func _stop(men: Array) -> void:
	for man: UnitBase in men:
		man.command_stop()


## Who is still on the march the others were on when they met the enemy is with them.
## Who was sent away is not.
func _on_the_same_march() -> void:
	var goal: Vector2 = _field + Vector2(-700, 350)
	var first: Array[Node2D] = _squad(T.INFANTRY, 5, _field)
	var rest: Array[Node2D] = _squad(T.INFANTRY, 4, _field + Vector2(60, 0))
	for man: UnitBase in rest:
		man.command_attack_move(goal)
	expect(_same(ArmyPicker.passing(first + rest), rest), "4 of 9 who march away are counted in: %d" % ArmyPicker.passing(first + rest).size())
	var foe: UnitBase = _foe(_field + Vector2(-20, 0))
	for man: UnitBase in first:
		man.command_attack_move(goal)
		man.attack_target = foe
		man.current_state = S.ATTACKING
	expect(ArmyPicker.passing(first + rest).is_empty(), "%d who come behind on the same march are left out" % ArmyPicker.passing(first + rest).size())
	remove(first + rest + [foe])


## A villager and a soldier side by side: the tap means the soldier, on a villager alone
## it means him.
func _armed_men_first() -> void:
	var men: Array[Node2D] = _squad(T.INFANTRY, 3, _field)
	var soldier: UnitBase = _foe(_field + Vector2(40, 0))
	var villager: UnitBase = place(T.VILLAGER, 1, _field + Vector2(54, 0))
	villager.command_stop()
	villager.set_process(false)
	await _nobody_picked(_field)
	for man: UnitBase in men:
		man.command_attack(soldier)
	_sel.select_many(men)
	await frames(3)
	var point: Vector2 = screen_of(villager.get_visual_position().lerp(soldier.get_visual_position(), 0.35) + Vector2(0, -8))
	expect(_sel.enemy_at(point) == soldier, "between both the tap means %s" % _sel.enemy_at(point))
	remove([soldier])
	await frames(2)
	expect(_sel.enemy_at(point) == villager, "alone the villager is not hit")
	remove(men + [villager])


## Enemies stand between them and home: they go around, and come nearer to none.
func _back_around_them() -> void:
	var from: Vector2i = map.world_to_tile(_field)
	var town: Vector2i = map.world_to_tile(_home)
	var way: Array[Vector2i] = map.get_movement_path(from, town)
	var foes: Array[UnitBase] = []
	for aside: int in 3:
		foes.append(_foe(map.tile_to_world(way[4]) + Vector2(aside * 18 - 18, aside * 9 - 9)))
	var circles: Array[Vector3] = FallBack.dangers(map, foes, [])
	var began: int = Time.get_ticks_usec()
	var place_there: Vector2i = FallBack.stop(map, from, town, circles)
	print("fall back: stop %.2f ms" % [(Time.get_ticks_usec() - began) / 1000.0])
	var nearest: Callable = func(tile: Vector2i) -> float:
		return foes.reduce(func(least: float, foe: UnitBase) -> float: return minf(least, map.world_to_tile_float(foe.global_position).distance_to(tile)), INF)
	expect(nearest.call(place_there) > nearest.call(from) + 3.0, "they fall back to %.1f tiles from the enemies, and stood at %.1f" % [nearest.call(place_there), nearest.call(from)])
	# With nobody there it is the way home.
	expect(way.has(FallBack.stop(map, from, town, [] as Array[Vector3])), "a way around nobody")
	remove(foes)


# --- Helpers ---

func _squad(type: int, count: int, at: Vector2, across: int = 4) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		@warning_ignore("integer_division")
		men.append(place(type, 0, at + Vector2(index % across * 18, index / across * 16)))
	for man: UnitBase in men:
		man.command_stop()
	return men


## An enemy who does nothing and does not fall.
func _foe(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	foe.set_process(false)
	return foe


func _nobody_picked(at: Vector2) -> void:
	await look_at_place(at)
	_sel.deselect_all()
	await wait(0.8)
	main.deck_orders.refresh()


func _is_seen(men: Array) -> bool:
	return men.any(func(man: UnitBase) -> bool: return _army.picker.is_on_screen(man))


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


func _far_from_both() -> Vector2:
	for x: int in range(8, MapData.MAP_WIDTH - 8, 3):
		for y: int in range(8, MapData.MAP_HEIGHT - 8, 3):
			var at: Vector2 = map.tile_to_world(Vector2i(x, y))
			if FieldOrders.tiles_between(at, _field) > 24.0 and FieldOrders.tiles_between(at, _home) > 24.0 and FieldOrders.tiles_between(at, map.sacred_site.global_position) > 14.0 \
					and range(-2, 3).all(func(step: int) -> bool: return map.is_tile_walkable(Vector2i(x + step, y)) and map.is_tile_walkable(Vector2i(x, y + step))) \
					and main._player_buildings[1].all(func(entry: Variant) -> bool: return not is_instance_valid(entry) or FieldOrders.tiles_between(at, entry.global_position) > 16.0):
				return at
	expect(false, "no third place")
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
