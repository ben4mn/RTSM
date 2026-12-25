extends "res://tools/deck_fixture.gd"
## A tap on a raid leads there, and its card back again: to the view and the
## people from before. And what became of a fight nobody watched.

const T := UnitData.UnitType

var _field: FieldOrders
var _army: ArmyOrders
var _raid_card: DeckCard
var _town: BuildingBase
var _raid_at: Vector2
var _riders: Array[Node2D] = []
var _out: Vector2
var _far: Vector2


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_way_back"
	_field = main.deck_orders.handlers[&"field"]
	_army = main.deck_orders.handlers[&"army"]
	_raid_card = card(&"field:raid")
	_town = main._spawn_building(BuildingData.BuildingType.TOWN_CENTER, 0, map.world_to_tile(tc.global_position) + Vector2i(18, -18))
	_town.complete_instantly()
	_raid_at = _town.global_position + Vector2(40, 40)
	_out = map.tile_to_world(map.world_to_tile(tc.global_position) + Vector2i(4, 6))
	_far = map.tile_to_world(map.world_to_tile(tc.global_position) + Vector2i(34, 0))
	for index: int in 3:
		_riders.append(place(T.CAVALRY, 0, _out + Vector2(index * 24, 0)))
	await _back_again()
	await _those_who_went()
	await _whom_he_has_just_picked()
	await _too_few_there()
	_who_marches_through()
	await _it_goes_by_itself()
	await _another_raid()
	await _the_raid_he_watched()
	await _a_raid_behind_the_first()
	await _who_fell_meanwhile()
	await _after_an_order_there()
	await _told_once()
	await _it_was_won()
	await _the_fight_lies_in_the_free_part()


func _back_again() -> void:
	var guard: UnitBase = place(T.INFANTRY, 0, _raid_at + Vector2(-60, 10))
	var raider: UnitBase = place(T.INFANTRY, 1, _raid_at)
	for unit: UnitBase in [guard, raider]:
		unit.damage = 0.01
	await _fly()
	expect(map.selection_mgr.selected == ([guard] as Array[Node2D]), "the soldier there is not picked")
	var there: Vector2 = map.camera.position
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption == "Back" and _raid_card.note == "to 3 soldiers" and _raid_card.look == DeckCard.Look.NORMAL, "after the flight the card says %s" % [notices()])
	# The second tap of a quick thumb, 0.4 s after the first.
	tap(&"field:raid")
	expect(map.camera.position == there, "a second quick tap leads back at once")
	await wait(0.6)
	tap(&"field:raid")
	expect(_is_home(), "Back does not lead back: %s" % map.camera.position)
	expect(map.selection_mgr.selected.size() == 3 and _riders.all(func(unit: Node2D) -> bool: return unit in map.selection_mgr.selected), "the Riders are not in the hand again")
	expect(line() == "3 picked.", "the line still speaks of the raid: %s" % line())
	expect(_army.had_order(), "back in the hand they count as just picked, and the small map sends them")
	await _quiet()
	remove([guard, raider])


## Who got another order from you in the meantime stays out of the hand. Whoever does
## something else by himself, as men in a fight do, comes back into it.
func _those_who_went() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, _out + Vector2(-40, 20))
	await _fly(_riders + ([man] as Array[Node2D]))
	_riders[0].command_move(_out + Vector2(200, 0))
	await chord(&"army:infantry", open_ground())
	expect(man.current_state == UnitBase.State.MOVING, "fixture: a thumb on Warriors and a tap send nobody")
	await wait(0.8)
	expect(_raid_card.note == "to 3 soldiers", "the card counts who went elsewhere: %s" % _raid_card.note)
	tap(&"field:raid")
	expect(_same(map.selection_mgr.selected, _riders), "%d are picked again, not the 3 Riders" % map.selection_mgr.selected.size())
	await _quiet()
	remove([man])


## Picked, and not sent anywhere yet: he wants them there. Not out of a fight.
func _whom_he_has_just_picked() -> void:
	var guard: UnitBase = place(T.INFANTRY, 0, _raid_at + Vector2(-60, 10))
	var raider: UnitBase = place(T.INFANTRY, 1, _raid_at)
	var men: Array[Node2D] = [place(T.ARCHER, 0, _far), place(T.ARCHER, 0, _far + Vector2(24, 0))]
	var foe: UnitBase = place(T.INFANTRY, 1, _far + Vector2(60, 0))
	for unit: UnitBase in [guard, raider, foe] + men:
		unit.damage = 0.01
	await _fly(_riders, false)
	expect(_same(map.selection_mgr.selected, _riders), "%d are in the hand, not the 3 he has just picked" % map.selection_mgr.selected.size())
	expect(line() == "Your 3 are far away. Tap an enemy to call them.", "it says '%s'" % line())
	await _quiet()
	# As many as he has picked stand there already: they are meant (owner 2:39).
	var more: Array[Node2D] = [guard, place(T.INFANTRY, 0, _raid_at + Vector2(-60, 30)), place(T.INFANTRY, 0, _raid_at + Vector2(-60, 50))]
	await _fly(_riders, false)
	expect(_same(map.selection_mgr.selected, more), "3 stand there, 3 are picked far away, and %d are in the hand: '%s'" % [map.selection_mgr.selected.size(), line()])
	remove(more.slice(1))
	await _quiet()
	for man: UnitBase in men:
		man.command_attack(foe)
	_field.notices.note_shown("raid:army")
	await _fly(men, false)
	expect(map.selection_mgr.selected == ([guard] as Array[Node2D]), "those who fight elsewhere stay in the hand: %d" % map.selection_mgr.selected.size())
	await _quiet()
	remove([guard, raider, foe] + men)


## Two against five: the line says how to bring the others (small 7:32).
func _too_few_there() -> void:
	var guards: Array[Node2D] = [place(T.INFANTRY, 0, _raid_at + Vector2(-60, 10)), place(T.INFANTRY, 0, _raid_at + Vector2(-60, 30))]
	var raiders: Array[Node2D] = []
	for index: int in 5:
		raiders.append(place(T.INFANTRY, 1, _raid_at + Vector2(index * 16, 0)))
	for unit: UnitBase in guards + raiders:
		unit.damage = 0.01
	await _fly()
	expect(_same(map.selection_mgr.selected, guards) and line() == "2 here. Tap Army to call 3.", "two against five, and it says '%s'" % line())
	var there: Vector2 = map.camera.position
	await wait(0.6)
	tap(&"army:all")
	expect(_riders.all(func(rider: Node2D) -> bool: return rider in map.selection_mgr.selected) and map.camera.position == there, "Army calls %d: '%s'" % [map.selection_mgr.selected.size(), line()])
	await _quiet()
	# Who stands there and does not fight yet is none of those who come.
	for unit: UnitBase in raiders + guards:
		unit.set_physics_process(false)
		unit.set_process(false)
		unit.command_stop()
	await _fly()
	expect(guards.all(func(guard: UnitBase) -> bool: return guard.current_state == UnitBase.State.IDLE), "fixture: the two there fight already")
	expect(line() == "2 here. Tap Army to call 3.", "two stand there against five, and it says '%s'" % line())
	await _quiet()
	remove(guards + raiders)


## They are on the screen when he comes to the raid, and on their way to somewhere else.
func _who_marches_through() -> void:
	var men: Array[Node2D] = []
	for index: int in 4:
		men.append(place(T.INFANTRY, 0, _raid_at + Vector2(-60, index * 20)))
	(men[2] as UnitBase).command_attack_move(_far)
	(men[3] as UnitBase).command_attack_move(_raid_at + Vector2(60, 0))
	expect(_same(FieldOrders._who_helps(men, _raid_at), [men[0], men[1], men[3]]), "who marches through is picked for the raid")
	for man: UnitBase in men:
		man.command_attack_move(_far)
	expect(FieldOrders._who_helps(men, _raid_at).size() == 4, "when all of them march nobody is picked")
	remove(men)


func _it_goes_by_itself() -> void:
	# The player has looked back himself.
	await _fly()
	await look_at_place(_out)
	await wait(1.0)
	expect(_raid_card.caption != "Back" or not _raid_card.is_visible_in_tree(), "Back stays although he is back")
	await _quiet()
	# He picks somebody else there, does one thing with him, and then wants to go back
	# (raider 3:12, veteran 3:14).
	var other: UnitBase = place(T.ARCHER, 0, _raid_at + Vector2(-90, 40))
	await _fly()
	map.selection_mgr.select_single(other)
	await wait(1.0)
	expect(_raid_card.caption == "Back" and _raid_card.note == "to 3 soldiers" and _raid_card.is_visible_in_tree(), "Back goes when somebody else is picked: %s" % [notices()])
	tap(&"field:raid")
	expect(_is_home() and _same(map.selection_mgr.selected, _riders), "Back leads to %d" % map.selection_mgr.selected.size())
	await _quiet()
	remove([other])
	# Its time is over.
	await _fly()
	_field._back["until"] = Time.get_ticks_msec()
	await wait(1.0)
	expect(_field._back.is_empty() and (_raid_card.caption != "Back" or not _raid_card.is_visible_in_tree()), "Back stays for ever")
	await _quiet()


func _another_raid() -> void:
	await _fly()
	main.home_attacked.emit(tc.global_position + Vector2(60, 40))
	await wait(0.5)
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption.ends_with("at home") and _raid_card.look == DeckCard.Look.ALARM, "a new raid does not take the card: %s" % [notices()])
	await _quiet()


## The raid he saw before he left is no news that takes the way back.
func _the_raid_he_watched() -> void:
	await look_at_place(_out)
	main.home_attacked.emit(_out)
	await wait(0.5)
	main.home_attacked.emit(_raid_at)
	await wait(0.6)
	tap(&"field:raid")
	await wait(0.6)
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption == "Back" and _raid_card.note == "also at home", "the raid he watched takes the card: %s" % [notices()])
	await _quiet()


## The first raid goes on out of sight, and home is attacked: that must be told.
func _a_raid_behind_the_first() -> void:
	await _fly()
	await look_at_place(_raid_at + Vector2(-1500, -900))
	main.home_attacked.emit(_raid_at)
	await wait(0.5)
	expect(_raid_card.caption == "Back", "the raid he has just looked at takes Back away: %s" % [notices()])
	# The battle he came from goes on as well.
	_field.notices.note_shown("raid:army")
	main._battlefield_feedback.report_attack("Warrior", _far)
	await wait(0.5)
	expect(_raid_card.caption == "Back", "the battle he has just left takes Back away: %s" % [notices()])
	main.home_attacked.emit(tc.global_position + Vector2(60, 40))
	main.home_attacked.emit(_raid_at)
	await wait(0.5)
	expect(_raid_card.look == DeckCard.Look.ALARM and " ".join(notices()).contains("at home"), "home is attacked and the card says %s" % [notices()])
	await _quiet()


func _who_fell_meanwhile() -> void:
	var men: Array[Node2D] = _riders.duplicate()
	for index: int in 2:
		# Far from the town, where a death is no raid.
		men.append(place(T.INFANTRY, 0, _far + Vector2(index * 24, 0)))
	map.selection_mgr.select_many(men)
	await _fly(men)
	_field.notices.note_shown("raid:army")  # He has just watched them fight.
	men[3].die()
	await wait(0.8)
	expect(_raid_card.note == "to 4 soldiers", "a fallen man is counted: %s" % _raid_card.note)
	tap(&"field:raid")
	expect(map.selection_mgr.selected.size() == 4 and _is_home(), "%d picked" % map.selection_mgr.selected.size())
	await _quiet()
	# Nobody is left: it still leads back, and picks nobody.
	await _fly([men[4]] as Array[Node2D])
	_field.notices.note_shown("raid:army")
	men[4].die()
	await wait(0.8)
	expect(_raid_card.caption == "Back" and _raid_card.note == "", "nobody is left, and it says %s" % [notices()])
	tap(&"field:raid")
	expect(_is_home() and map.selection_mgr.selected.is_empty(), "the way back without people")
	await _quiet()


## He sends those who are there, and Back still leads to the Riders.
func _after_an_order_there() -> void:
	var guard: UnitBase = place(T.INFANTRY, 0, _raid_at + Vector2(-60, 10))
	var raider: UnitBase = place(T.INFANTRY, 1, _raid_at)
	for unit: UnitBase in [guard, raider]:
		unit.damage = 0.01
	await _fly()
	expect(map.selection_mgr.selected == ([guard] as Array[Node2D]), "the soldier there is not picked before the order")
	await wait(0.6)
	tap_at(open_ground())
	await wait(0.4)
	expect(_raid_card.caption == "Back" and _raid_card.is_visible_in_tree(), "an order there takes Back away: %s" % [notices()])
	tap(&"field:raid")
	expect(_is_home() and map.selection_mgr.selected.size() == 3 and guard not in map.selection_mgr.selected, "after an order there Back picks %s" % [map.selection_mgr.selected])
	await _quiet()
	remove([guard, raider])


## What a tap told is not told again when the fight ends, unless more fell.
func _told_once() -> void:
	for more: bool in [false, true]:
		var at: Vector2 = tc.global_position + Vector2(2600, 0)
		for index: int in 3:
			main._fight_report._add_fallen(1, T.INFANTRY, true, at)
		expect(main._fight_report.tell_fallen(at) == "they lost 3, you none", "the fight says %s" % main._fight_report.tell_fallen(at))
		if more:
			main._fight_report._add_fallen(1, T.INFANTRY, true, at)
		main._fight_report._results.clear()
		main._fight_report._line_left = 0.0
		GameManager.game_time += 60.0
		main._fight_report.check(Rect2())
		expect((main._fight_report._line_left > 0.0) == more, "with one more fallen: %s, told at the end: %s" % [more, main._fight_report._line_left > 0.0])


## Three fell at the shrine and nobody looked.
func _it_was_won() -> void:
	var shrine: Node2D = map.shrines[0]
	var guard: UnitBase = place(T.INFANTRY, 0, shrine.global_position)
	await look_at_place(_out)
	await frames(3)
	main._battlefield_feedback.report_attack("Warrior", shrine.global_position)
	await wait(0.6)
	expect(_raid_card.is_visible_in_tree(), "the fight at the shrine is not told")
	for index: int in 3:
		main._fight_report._add_fallen(1, T.INFANTRY, true, shrine.global_position)
	tap(&"field:raid")
	var name: String = ShrineBonus.name_of(shrine, map.shrines)
	expect(line() == "%s: they lost 3, you none." % (name.left(1).to_upper() + name.substr(1)), "a won fight says: %s" % line())
	expect(main._fight_report.tell_fallen(tc.global_position) == "", "a fight elsewhere is told as this one")
	remove([guard])
	await _quiet()


# --- Helpers ---

## `ordered`: they have had an order since they were picked.
## Heads to feet, and the building they strike: on every phone, with a bar open or without.
func _the_fight_lies_in_the_free_part() -> void:
	var look: LookRules = (main.deck_orders.handlers[&"pad"] as PadOrders).look
	await _quiet()
	remove(_riders)
	_riders.clear()
	var raiders: Array[Node2D] = []
	var spot: Vector2 = Garrison.footprint_center(_town) + Vector2(0, 100)
	for index: int in 4:
		var raider: UnitBase = place(T.INFANTRY, 1, spot + Vector2(index * 26 - 40, 0))
		raider.command_attack_building(_town)
		raider.set_process(false)
		raiders.append(raider)
	for phone: Vector2i in [Vector2i(852, 393), Vector2i(874, 402), Vector2i(867, 669)]:
		await resize(phone)
		for bar: StringName in [&"", &"train"]:
			if bar == &"":
				deck.close_bar()
			else:
				deck.open_bar(bar)
			await frames(3)
			map.camera.zoom = Vector2.ONE * 0.6
			map.camera.position = _field._middle_of_fight(raiders[0])
			look.show(_field._middle_of_fight(raiders[0]))
			await frames(2)
			var free: Rect2 = look.free_part()
			for raider: UnitBase in raiders:
				var figure := Rect2(screen_of(raider.global_position) + FightView.FIGURE.position * 0.6, FightView.FIGURE.size * 0.6)
				expect(free.encloses(figure), "%s, bar '%s': a raider at %s outside of %s" % [phone, bar, figure, free])
			var roof: Vector2 = screen_of(Garrison.footprint_center(_town) - Vector2(0, FieldOrders.ROOF))
			expect(free.has_point(roof), "%s, bar '%s': what they strike lies at %s outside of %s" % [phone, bar, roof, free])
	deck.close_bar()
	remove(raiders)


func _fly(people: Array[Node2D] = _riders, ordered: bool = true) -> void:
	map.selection_mgr.select_many(people)
	_army.note_pick(ordered)
	await look_at_place(_out)
	_field.notices.get("_seen").clear()
	main.home_attacked.emit(_raid_at)
	await wait(0.75)
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption.ends_with("2nd town"), "the raid is not told: %s" % [notices()])
	tap(&"field:raid")
	expect(not _is_home(), "a tap on the raid does not go there")
	await wait(0.3)


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


func _is_home() -> bool:
	return map.camera.position.distance_to(_out) < 40.0


func _quiet() -> void:
	_field._hits.clear()
	_field._back = {}
	main._battlefield_feedback.fronts.clear()
	_field.notices = NoticeRules.new()
	map.selection_mgr.deselect_all()
	await wait(0.8)
