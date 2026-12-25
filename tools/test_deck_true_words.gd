extends "res://tools/deck_fixture.gd"
## What the lines promise is what happens: the count on Army with men at the
## Sacred Site, a raid nobody is near, an army out of view, a new age.

const U := UnitData.UnitType
const FAR := Vector2(1500, 0)


func run_cases() -> void:
	case_name = "deck_true_words"
	map.fog_of_war.reveal_all()
	await step(1.0)
	await _men_at_the_site()
	await _raid_far_away()
	await _hidden_army()
	await _gold()
	await _target_leaves_sight()
	await _healed_men_help_again()
	await _new_age()
	await _one_listener()
	await _old_save()


func _squad(count: int, at: Vector2) -> Array[UnitBase]:
	var squad: Array[UnitBase] = []
	for index: int in count:
		var unit: UnitBase = place(U.INFANTRY, 0, at + Vector2(index % 4 * 22, index / 4 * 22))
		unit.command_stop()
		squad.append(unit)
	return squad


func _picker() -> ArmyPicker:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders).picker


func _men_at_the_site() -> void:
	var site: Vector2 = map.sacred_site.global_position
	var began: float = GameManager.game_time
	# Shortly before it opens. Earlier nobody has to stand there.
	GameManager.game_time = maxf(GameManager.game_time, map.sacred_site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS + 5.0)
	var guards: Array[UnitBase] = _squad(4, site + Vector2(-30, -30))
	var others: Array[UnitBase] = _squad(3, tc.global_position + Vector2(90, 120))
	await step(0.5)
	await look_at_place(site)
	map.selection_mgr.deselect_all()
	var tapped: Dictionary = _picker().army(false)
	expect(tapped["units"].size() == 4 and str(tapped["line"]).begins_with("4 here. Hold Army for 7."), "Army at the Site: %s" % tapped["line"])
	var held: Dictionary = _picker().army(true, tapped["units"])
	expect(held["units"].size() == 7, "Hold picks %d of 7" % held["units"].size())
	expect(guards.all(func(unit: UnitBase) -> bool: return unit in held["units"]), "Hold lets go of the men in view")
	var everybody: Array[Node2D] = []
	everybody.assign(held["units"])
	map.selection_mgr.select_many(everybody)
	main.deck_orders.refresh()
	expect(card(&"army:all").badge == "7", "all 7 are in your hand and Army says %s" % card(&"army:all").badge)
	map.selection_mgr.deselect_all()
	main.deck_orders.refresh()
	expect(card(&"army:all").badge == "4", "a tap takes the 4 in view and Army says %s" % card(&"army:all").badge)
	map.selection_mgr.deselect_all()
	await look_at_place(tc.global_position)
	held = _picker().army(true)
	tapped = _picker().army(false)
	# Three hold the Site, the fourth is free.
	expect(tapped["units"].size() == 3 and str(tapped["line"]) == "3 here. Hold Army for 4.", "from home a tap takes %d: %s" % [tapped["units"].size(), tapped["line"]])
	expect(held["units"].size() == 4 and str(held["line"]) == "4 picked. 3 stay at the Site.", "from home Hold takes %d: %s" % [held["units"].size(), held["line"]])
	held = _picker().army(true, held["units"])
	expect(held["units"].size() == 7, "once more it takes %d of 7" % held["units"].size())
	main.deck_orders.refresh()
	expect(card(&"army:all").badge == "3", "a tap takes the 3 at home, and Army says %s" % card(&"army:all").badge)
	# A fight there changes nothing. An order does, before he leaves the ring.
	var enemy: UnitBase = place(U.INFANTRY, 1, guards[0].global_position + Vector2(30, 0))
	guards[0].command_attack(enemy, false, false)  # As he does by himself.
	expect(guards[0].current_state == UnitBase.State.ATTACKING and _picker().census()["guards"].size() == 3, "who fights there no longer holds it")
	remove([enemy])
	guards[0].command_stop()
	_picker().census()
	guards[1].command_move(tc.global_position)
	expect(guards[1] in _picker().census()["free"], "a guard sent home still counts as one")
	# Passing through the ring is not holding it.
	others[0].global_position = site
	others[0].command_move(tc.global_position)
	expect(others[0] in _picker().census()["free"], "a man on his way counts as a guard")
	# Long before it opens a few keep it as they do a shrine, and a crowd is an army.
	GameManager.game_time = began
	expect(_picker().census()["guards"].size() == ArmyPicker.SHRINE_GUARDS, "long before it opens %d guard it" % _picker().census()["guards"].size())
	var crowd: Array[UnitBase] = _squad(2, site)
	expect(crowd.all(func(man: UnitBase) -> bool: return man in _picker().census()["free"]), "long before it opens a crowd guards it")
	remove(guards + others + crowd)


func _raid_far_away() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	await look_at_place(tc.global_position)
	map.selection_mgr.deselect_all()
	expect(field._who_could_come() == "No soldiers to send. Train some or hide the villagers.", "without soldiers: %s" % field._who_could_come())
	var squad: Array[UnitBase] = _squad(5, tc.global_position + FAR)
	var nodes: Array[Node2D] = []
	nodes.assign(squad)
	main.deck_orders.refresh()
	expect(field._who_could_come() == "No soldiers here. Tap Army to call 5.", "far away: %s" % field._who_could_come())
	map.selection_mgr.select_many(nodes)
	main.deck_orders.refresh()
	expect(field._who_could_come() == "Your 5 are far away. Tap an enemy to call them.", "picked: %s" % field._who_could_come())
	remove(squad)


## The button that picked men you do not see leads to them.
func _hidden_army() -> void:
	var near: Array[UnitBase] = _squad(6, tc.global_position + Vector2(60, 90))
	var far: Array[UnitBase] = _squad(3, tc.global_position + FAR)
	await look_at_place(tc.global_position)
	map.selection_mgr.deselect_all()
	expect(&"army:all" not in snap()["army"]["eyes"], "with nobody picked there is an eye")
	map.selection_mgr.select_single(near[0])
	expect(&"army:all" not in snap()["army"]["eyes"], "with the picked in view there is an eye")
	map.selection_mgr.select_single(far[0])
	expect(&"army:all" not in snap()["army"]["eyes"], "with others in view Army leads to one who is far away: %s" % [snap()["army"]["eyes"]])
	await hold(&"army:all", 0.45)
	expect(map.selection_mgr.selected.size() == 9, "a held Army takes %d of 9" % map.selection_mgr.selected.size())
	remove(near)
	near.clear()
	map.selection_mgr.select_many(Array(far, TYPE_OBJECT, &"Node2D", null))
	expect(&"army:all" in snap()["army"]["eyes"], "Army does not lead to those in your hand: %s" % [snap()["army"]["eyes"]])
	tap(&"army:all")
	await frames(2)
	expect(map.selection_mgr.selected.size() == 3 and map.selection_mgr.is_picked_in_view(), "Army picked anew or did not go there")
	expect(&"army:all" not in snap()["army"]["eyes"], "the eye stays while you see them")
	remove(far)
	remove(near)


## A bell or a raid leaves no other gold on the screen.
func _gold() -> void:
	await look_at_place(tc.global_position)
	main.deck_orders.refresh()
	var data: Dictionary = deck.snapshot.duplicate(true)
	data["field"]["bell"] = "hide"
	data["field"]["bell_now"] = true
	deck.refresh(data)
	for id: StringName in [&"pad:train", &"pad:build", &"army:all"]:
		if card(id) != null and card(id).is_visible_in_tree():
			expect(card(id).look != DeckCard.Look.GOLD or card(id).hushed, "%s shines beside the bell" % id)
	expect(card(&"field:bell").loud and card(&"field:bell").look == DeckCard.Look.GOLD, "the bell does not shine")
	main.deck_orders.refresh()


## The enemy goes into the fog just after the order: the squad still marches to
## where he was, and fights whoever it meets there.
func _target_leaves_sight() -> void:
	var at: Vector2 = tc.global_position + Vector2(100, 130)
	var squad: Array[UnitBase] = _squad(6, at)
	var nodes: Array[Node2D] = []
	nodes.assign(squad)
	var spotter: UnitBase = place(U.SCOUT, 0, at + Vector2(760, 60))
	var target: UnitBase = place(U.INFANTRY, 1, at + Vector2(800, 60))
	target.max_hp = 5000.0
	target.hp = 5000.0
	target.damage = 0.0
	target.command_stop()
	map.fog_of_war.refresh_visibility_now()
	await step(0.2)
	var last_seen: Vector2 = target.global_position
	map.selection_mgr.select_many(nodes)
	main._on_attack_command(target)
	expect(squad.all(func(unit: UnitBase) -> bool: return unit.attack_target == target), "the order did not reach them")
	remove([spotter])
	await step(0.5)
	expect(not map.is_entity_visible_to_player(target, 0), "the enemy is still in sight")
	expect(squad.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and unit.move_target.distance_to(last_seen) < 60.0), "they stand still when the enemy leaves their sight")
	expect(await step_until(func() -> bool: return target.hp < 5000.0, 60.0), "the squad does not fight whom it meets")
	remove(squad + [target])


func _healed_men_help_again() -> void:
	var soldier: UnitBase = _squad(1, tc.global_position + Vector2(90, 120))[0]
	soldier.hp = soldier.max_hp * 0.3
	soldier._told_to_run = true
	soldier.heal(soldier.max_hp * 0.3)
	expect(soldier._told_to_run, "half healed he fights again")
	soldier.heal(soldier.max_hp * 0.35)
	expect(not soldier._told_to_run, "healed he never helps his friends again")
	remove([soldier])


## The age and the plan with its men on one card, Age III like Age II.
func _new_age() -> void:
	var before: int = GameManager.get_player_age(0)
	for step_of: Array in [[2, "raiders", "Raiders: 2 Riders, triple loot"], [3, "guardians", "Guardians: 3 Warriors, Site in 2:00"]]:
		var opens: String = "You reached %s / " % DeckWords.AGES[step_of[0]]
		main.deck_orders.refresh()
		GameManager.advance_age(0, step_of[1])
		var told: Array = []
		for turn: int in 40:
			await wait(0.2)
			main.deck_orders.refresh()
			told = notices().filter(func(text: String) -> bool: return text.begins_with(opens))
			if not told.is_empty():
				break
		expect(told.size() == 1 and told[0].ends_with(step_of[2]), "a new age is told as %s" % [notices()])
	GameManager.players[0]["age"] = before


## Each match left a listener behind on the bank.
func _one_listener() -> void:
	var before: int = ResourceManager.resources_insufficient.get_connections().size()
	await save_and_reload()
	var after: int = ResourceManager.resources_insufficient.get_connections().size()
	expect(after == before, "after a second match %d listeners, not %d" % [after, before])


## A save from before Meet: the flag of a Barracks may not outlive it.
func _old_save() -> void:
	var barracks: BuildingBase = main._spawn_building(BuildingData.BuildingType.BARRACKS, 0, map.world_to_tile(tc.global_position) + Vector2i(8, 4))
	barracks.complete_instantly()
	barracks.rally_point = tc.global_position + Vector2(600, 0)
	barracks.rally_point_is_custom = true
	var data: Dictionary = SAVE.new().capture(main)
	(data["ext"] as Dictionary).erase(RallyMode.SECTION)
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = bytes_to_var(var_to_bytes(data))
	expect(await boot(), "the old save does not start")
	for building: BuildingBase in main.rally_mode.producers():
		expect(not building.has_custom_rally_point(), "an old flag stays although Meet says At town")
