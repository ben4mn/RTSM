extends "res://tools/deck_fixture.gd"
## A soldier with enough kills has a name until he falls: who earns one, what is
## said and when, the results, saves, and both seats of an online match.

const HEROES := preload("res://scripts/main/heroes.gd")
const NETWORK := preload("res://scripts/network/network_match.gd")
const WARRIOR := UnitData.UnitType.INFANTRY
const ARCHER := UnitData.UnitType.ARCHER

var _here: Vector2
var _unseen: Vector2


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "heroes"
	# Lines come when a test asks for them.
	main._heroes.set_process(false)
	_find_places()
	_test_names()
	await _test_five_kills()
	_test_who_never()
	await _test_three_at_most()
	await _test_lines()
	await _test_unseen_rival()
	await _test_sheltered_rival()
	await _test_old_lines()
	await _test_picked()
	await _test_one_card()
	await _test_in_a_fight()
	_test_results()
	await _test_save()
	await _test_old_save()
	await _test_online(0)
	await _test_online(1)


func _test_names() -> void:
	for kingdom: int in CivilizationData.Civilization.values():
		var names: Array = HEROES.NAMES[kingdom]
		var once: Dictionary = {}
		for word: String in names:
			once[word] = true
			expect(word.length() <= 7 and RegEx.create_from_string("^[A-Z][a-z]+$").search(word) != null, "%s is not a short plain name" % word)
		expect(names.size() == 24 and once.size() == 24, "kingdom %d has %d names, %d different" % [kingdom, names.size(), once.size()])
	var first: Array = main._heroes.names_for(0)
	expect(first == main._heroes.names_for(0), "one match has two orders")
	var seed_now: int = map.map_seed
	map.map_seed = seed_now + 1
	expect(first != main._heroes.names_for(0), "every match has the same order")
	map.map_seed = seed_now
	var theirs: int = GameManager.players[1]["civilization"]
	GameManager.players[1]["civilization"] = GameManager.players[0]["civilization"]
	expect(first[0] != main._heroes.names_for(1)[0], "two sides of one kingdom begin with the same name")
	GameManager.players[1]["civilization"] = theirs


func _test_five_kills() -> void:
	var man: UnitBase = _man(ARCHER, 0)
	var numbers: Array = [man.max_hp, man.damage, man.armor, man.speed]
	man.hp = 3.0
	_kills(man, 4)
	expect(man.hero_name == "" and man.hp == 3.0 and not _star_shows(man, true), "four kills are enough")
	# The fifth is a villager.
	_strike(man, _man(UnitData.UnitType.VILLAGER, 1))
	expect(man.hero_name == main._heroes.names_for(0)[0], "five kills earn '%s'" % man.hero_name)
	expect(man.hp == man.max_hp and [man.max_hp, man.damage, man.armor, man.speed] == numbers, "he heals and nothing else changes")
	man._health_feedback_remaining = 0.0
	expect(_star_shows(man, false), "a healthy man with a name shows no star")
	var name_before: String = man.hero_name
	_kills(man, 6)
	expect(man.hero_name == name_before, "eleven kills earned another name")
	for type: int in [WARRIOR, UnitData.UnitType.CAVALRY]:
		var near: UnitBase = _man(type, 0)
		_kills(near, 2)
		expect(near.hero_name == "", "two kills are enough hand to hand")
		_kills(near, 1)
		expect(near.hero_name != "", "three kills hand to hand earn nothing")
	await _clear()


func _test_who_never() -> void:
	for type: int in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT, UnitData.UnitType.SIEGE]:
		var man: UnitBase = _man(type, 0)
		_kills(man, 6)
		expect(man.hero_name == "", "%s earned a name" % UnitData.get_unit_name(type, 0))
	# An arrow that lands after its archer has fallen.
	var late: UnitBase = _man(ARCHER, 0)
	_kills(late, 4)
	var foe: UnitBase = _man(WARRIOR, 1)
	kill(late)
	_strike(late, foe)
	expect(late.hero_name == "", "a dead man earned a name")


func _test_three_at_most() -> void:
	var men: Array[UnitBase] = []
	for index: int in 4:
		men.append(_man(WARRIOR, 0))
		_kills(men[index], 5 + index)
	var names: Dictionary = {}
	for man: UnitBase in men:
		names[man.hero_name] = true
	expect(names.size() == 4 and men[3].hero_name == "", "names of four: %s" % [names.keys()])
	var rival: UnitBase = _man(WARRIOR, 1)
	_kills(rival, 5)
	expect(rival.hero_name != "", "your three keep the rival from a name")
	men[3].hp = 5.0
	kill(men[1])
	expect(men[3].hero_name != "" and not names.has(men[3].hero_name) and men[3].hp == men[3].max_hp, "the fourth got '%s' when one fell" % men[3].hero_name)
	# Until a list is used up, nobody is called like somebody before him.
	var all: Dictionary = {}
	for index: int in 30:
		var man: UnitBase = _man(WARRIOR, 1)
		_kills(man, 5)
		if man.hero_name != "":
			expect(not all.has(man.hero_name), "%s twice" % man.hero_name)
			all[man.hero_name] = true
		kill(man)
	expect(all.size() > 15 and all.size() <= 24, "%d names for one side" % all.size())
	await _clear()
	main._heroes._given.assign([0, 0])


func _test_lines() -> void:
	var man: UnitBase = _man(WARRIOR, 0)
	_kills(man, 5)
	var called: String = man.hero_name
	await _say()
	expect(_row() == ["%s has 5 kills" % called], "a name: %s" % [notices()])
	# A tap looks at him where he is now.
	man.global_position += Vector2(300, 0)
	map.camera.position = _unseen
	await wait(0.4)
	_tap_the_news()
	expect(map.camera.position.distance_to(man.global_position) < 60.0, "a tap looks %.0f beside him" % map.camera.position.distance_to(man.global_position))
	# Another name and two falls within ten seconds: one line, the most important.
	var other: UnitBase = _man(WARRIOR, 0)
	var foe: UnitBase = _man(ARCHER, 1)
	_kills(foe, 7)
	var foe_name: String = foe.hero_name
	expect(foe_name != "", "the rival's archer has no name")
	_strike(man, foe)
	_kills(other, 5)
	main._heroes.advance(9.0)
	expect(main._heroes._told == "%s has 5 kills" % called, "a second line after nine seconds: %s" % main._heroes._told)
	await _say()
	expect(_row() == ["You beat %s / He had 7 kills" % foe_name], "the row says %s" % [notices()])
	# Yours over theirs, whichever came first.
	foe = _man(ARCHER, 1)
	_kills(foe, 5)
	var fell_at: Vector2 = man.global_position
	kill(man)
	kill(foe)
	await _say()
	expect(_row() == ["%s fell / 6 kills" % called], "your fall: %s" % [notices()])
	map.camera.position = _unseen
	await wait(0.4)
	_tap_the_news()
	expect(map.camera.position.distance_to(fell_at) < 60.0, "a tap does not look where he fell")
	await _say()
	expect(main._heroes._told == "%s fell. 6 kills." % called, "the rival's fall is told afterwards: %s" % main._heroes._told)
	# A name of theirs.
	foe = _man(ARCHER, 1)
	_kills(foe, 5)
	await _say()
	expect(_row() == ["%s, one of theirs, has 5 kills" % foe.hero_name], "their name: %s" % [notices()])
	await _clear()


func _test_unseen_rival() -> void:
	var foe: UnitBase = _man(ARCHER, 1, _unseen)
	expect(not map.is_entity_visible_to_player(foe, 0), "the rival's archer is in sight")
	_kills(foe, 5)
	expect(foe.hero_name != "" and main._heroes._waiting.is_empty(), "you hear of a man you do not see: %s" % main._heroes._waiting)
	kill(foe)
	expect(main._heroes._waiting.is_empty(), "you hear of a fall you do not see: %s" % main._heroes._waiting)
	await _clear()


## His last arrow lands while he is inside a building you can see.
func _test_sheltered_rival() -> void:
	var guard: UnitBase = _man(WARRIOR, 0)
	var foe: UnitBase = _man(ARCHER, 1)
	_kills(foe, 4)
	_shelter(foe)
	expect(map.is_entity_visible_to_player(foe, 0) and is_instance_valid(guard), "the building is out of sight")
	_kills(foe, 1)
	expect(foe.hero_name != "" and main._heroes._waiting.is_empty(), "you hear of a man inside: %s" % main._heroes._waiting)
	# Named in sight, then inside: a tap does not find him.
	expect(main._heroes._find({"news": HEROES.News.THEIR_NAME, "name": foe.hero_name}) == null, "a line finds a man inside")
	await _clear()


func _test_old_lines() -> void:
	# Named in sight, fallen out of sight.
	var guard: UnitBase = _man(WARRIOR, 0)
	var foe: UnitBase = _man(ARCHER, 1)
	_kills(foe, 5)
	expect(not main._heroes._waiting.is_empty() and is_instance_valid(guard), "a name in sight is no news")
	foe.global_position = _unseen
	kill(foe)
	main._heroes.advance(1.0)
	expect(main._heroes._told == "" and main._heroes._waiting.is_empty() and main._heroes._quiet_left == 0.0, "told of a man who is gone: %s" % main._heroes._told)
	# A fight that goes on and on.
	main._fight_report.watching = true
	_kills(guard, 3)
	main._heroes.advance(29.0)
	expect(not main._heroes._waiting.is_empty(), "a line waits less than 30 s")
	main._heroes.advance(2.0)
	expect(main._heroes._waiting.is_empty(), "a line waits for ever")
	main._fight_report.watching = false
	await _clear()


func _test_picked() -> void:
	var man: UnitBase = _man(ARCHER, 0)
	var other: UnitBase = _man(ARCHER, 0)
	_kills(man, 6)
	var picks: Array[Node2D] = [man]
	map.selection_mgr.select_many(picks)
	expect(deck.line_shown() == "%s picked. 6 kills." % man.hero_name, "picking him says '%s'" % deck.line_shown())
	picks = [man, other]
	map.selection_mgr.select_many(picks)
	expect(deck.line_shown().begins_with("2 Archers picked"), "picking two says '%s'" % deck.line_shown())
	map.selection_mgr.deselect_all()
	await _clear()


## News that moves from the second place to the first is there once.
func _test_one_card() -> void:
	await _say()
	var rules: NoticeRules = main.deck_orders.handlers[&"field"].notices
	rules.offer("You lost 3, they lost 9", "army", NoticeRules.FIGHT)
	rules.offer("You beat Batu", "view", NoticeRules.AGE)
	await wait(0.3)
	main.deck_orders.refresh()
	expect(card(&"news:second").is_visible_in_tree() and card(&"news:second").caption == "You beat Batu", "two news: %s" % [notices()])
	rules._news.remove_at(0)
	main.deck_orders.handlers[&"field"].tick()
	main.deck_orders.refresh()
	expect(notices().count("You beat Batu") == 1, "one piece of news twice: %s" % [notices()])
	await _clear()


func _test_in_a_fight() -> void:
	var man: UnitBase = _man(WARRIOR, 0)
	main._fight_report.watching = true
	_kills(man, 5)
	main._heroes._quiet_left = 0.0
	main._heroes.advance(1.0)
	expect(not main._heroes._waiting.is_empty(), "a line in the middle of a fight you watch")
	_kills(man, 2)
	main._fight_report.watching = false
	main._heroes.advance(1.0)
	expect(main._heroes._told == "%s has 7 kills" % man.hero_name, "the count is old: %s" % main._heroes._told)
	# Your own fall is told in the middle of it, right after another line. The
	# next one waits its ten seconds.
	var second: UnitBase = _man(WARRIOR, 0)
	_kills(second, 3)
	var names: Array[String] = [man.hero_name, second.hero_name]
	main._fight_report.watching = true
	kill(man)
	main._heroes.advance(0.1)
	expect(main._heroes._told == "%s fell. 7 kills." % names[0], "your fall waits for the end of the fight: %s" % main._heroes._told)
	kill(second)
	main._heroes.advance(5.0)
	expect(main._heroes._told == "%s fell. 7 kills." % names[0], "two falls in five seconds")
	main._heroes.advance(5.0)
	expect(main._heroes._told == "%s fell. 3 kills." % names[1], "the second fall: %s" % main._heroes._told)
	var rules := NoticeRules.new()
	for line: String in ["Etienne fell. 7 kills.", "Etienne has 7 kills"]:
		var said: Dictionary = NoticeRules.sort(line)
		rules.offer(said["text"], said["icon"], said["rank"], said["note"])
	var shown: Array[Dictionary] = rules.advance(100, true, [0, 1])
	expect(shown.size() == 1 and shown[0]["text"] == "Etienne fell", "in a fight the row shows %s" % [shown])
	main._fight_report.watching = false
	await _clear()


func _test_results() -> void:
	var man: UnitBase = _man(ARCHER, 0)
	_kills(man, 11)
	var kind: String = UnitData.get_unit_name(ARCHER, 0)
	var best: Dictionary = main._match_story.summary().best_unit
	expect(best.name == "%s, %s" % [man.hero_name, kind] and int(best.kills) == 11, "the best soldier is %s" % best)
	var fight: Dictionary = main._fight_report.get_open_fights().back()
	expect(fight.best[man.get_instance_id()].name == man.hero_name, "the fight knows him as %s" % fight.best)


func _test_save() -> void:
	var man: UnitBase = _alive(0)
	var called: String = man.hero_name
	var foe: UnitBase = _man(WARRIOR, 1)
	_kills(foe, 6)
	var foe_name: String = foe.hero_name
	expect(called != "" and foe_name != "", "nobody to save")
	await save_and_reload()
	expect(_alive(0) != null and _alive(0).hero_name == called and _alive(0).kills == 11, "%s is gone after a reload" % called)
	expect(_alive(1) != null and _alive(1).hero_name == foe_name, "their %s is gone after a reload" % foe_name)
	var next: UnitBase = _man(WARRIOR, 0)
	_kills(next, 5)
	expect(next.hero_name not in ["", called], "after a reload the next is called '%s'" % next.hero_name)
	await _clear()


func _test_old_save() -> void:
	var man: UnitBase = _man(WARRIOR, 0)
	_kills(man, 8)
	var data: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
	data.ext.erase(HEROES.SECTION)
	expect(SAVE.validate(data) == "", "a save without names is refused")
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	rich = false
	expect(await boot(), "a save without names does not start")
	expect(_alive(0) == null, "an old save has names")
	for unit: UnitBase in main._player_units[0]:
		if unit.kills == 8:
			man = unit
	_kills(man, 1)
	expect(man.hero_name != "" and man.kills == 9, "nine kills and no name")
	main._heroes._restore({"given": 3, "named": [4, [1], ["x", "Nobody"]]}, SAVE.new())
	await _clear()


## The server's packets for one seat, then the same match as that player sees it.
func _test_online(seat: int) -> void:
	main.free()
	await get_tree().process_frame
	expect(await boot(), "the match does not start")
	_find_places()
	NetworkSession.online = true
	NetworkSession.server_mode = true
	var server: Node = NETWORK.new()
	main.add_child(server)
	server.set_process(false)
	server.main = main
	server.game_map = map
	var mine: UnitBase = _man(WARRIOR, seat)
	var seen: UnitBase = _man(WARRIOR, 1 - seat)
	var hidden: UnitBase = _man(WARRIOR, 1 - seat, _unseen if seat == 0 else tc.global_position + Vector2(0, 200))
	var packets: Array[Dictionary] = [_packet(server, seat)]
	expect("name" not in JSON.stringify(packets[0].actors), "names before anybody has one")
	_kills(hidden, 5)
	expect(hidden.hero_name != "" and hidden.hero_name not in JSON.stringify(_packet(server, seat)), "seat %d learns of a man it does not see" % seat)
	var inside: UnitBase = _man(ARCHER, 1 - seat)
	_kills(inside, 4)
	_shelter(inside)
	_kills(inside, 1)
	expect(inside.hero_name != "" and inside.hero_name not in JSON.stringify(_packet(server, seat)), "seat %d learns of a man inside a building" % seat)
	_kills(seen, 5)
	_kills(mine, 5)
	packets.append(_packet(server, seat))
	var names: Array[String] = [mine.hero_name, seen.hero_name]
	var rows: Array = packets[1].actors.filter(func(actor: Dictionary) -> bool: return actor.has("name"))
	expect(rows.size() == 2 and rows.all(func(actor: Dictionary) -> bool: return actor.name in names and int(actor.kills) == 5), "seat %d gets %s" % [seat, rows])
	kill(hidden)
	expect(hidden.hero_name not in JSON.stringify(_packet(server, seat)), "seat %d learns of a fall it does not see" % seat)
	_strike(mine, seen)
	packets.append(_packet(server, seat))
	packets.append(_packet(server, seat))
	NetworkSession.server_mode = false
	NetworkSession.player_slot = seat
	server.free()
	for units: Array in main._player_units:
		remove(units.duplicate())
	var client: Node = NETWORK.new()
	main.add_child(client)
	client.set_process(false)
	client.main = main
	client.game_map = map
	main._heroes._waiting = {}
	main._heroes._quiet_left = 0.0
	client.apply_snapshot(packets[0])
	main._update_fog_of_war()
	main._update_fog_entity_visibility()
	expect(_alive(0) == null and main._heroes._waiting.is_empty(), "a client begins with names")
	client.apply_snapshot(packets[1])
	expect(_alive(0) != null and _alive(0).hero_name == names[0] and _alive(0).kills == 5 and _star_shows(_alive(0), false), "seat %d does not see its own star" % seat)
	expect(_alive(1) != null and _alive(1).hero_name == names[1], "seat %d does not see the rival's star" % seat)
	main._heroes.advance(1.0)
	expect(main._heroes._told == "%s has 5 kills" % names[0], "seat %d reads %s" % [seat, main._heroes._told])
	client.apply_snapshot(packets[2])
	client.apply_snapshot(packets[3])
	main._heroes.advance(20.0)
	expect(main._heroes._told == "You beat %s. He had 5 kills." % names[1], "seat %d reads %s" % [seat, main._heroes._told])
	expect(main._heroes._waiting.is_empty(), "news is told twice")
	# Back in the match a minute later.
	main._heroes._heard = 0
	packets[3].time = float(packets[3].time) + 60.0
	client.apply_snapshot(packets[3])
	expect(main._heroes._waiting.is_empty(), "old news after coming back")
	NetworkSession.online = false
	NetworkSession.player_slot = 0


# --- Help ---

func _find_places() -> void:
	# Between the towns: a fight near one is a raid, and that has the row.
	_here = map.tile_to_world(free_tile((tc_tile() + map.world_to_tile(main._player_buildings[1][0].global_position)) / 2 + Vector2i(6, -6)))
	_unseen = main._player_buildings[1][0].global_position + Vector2(0, 260)


## A soldier who stands still and does nothing by himself.
func _man(type: int, owner: int, at: Vector2 = Vector2.INF) -> UnitBase:
	var man: UnitBase = place(type, owner, at if at.is_finite() else _here)
	man.set_process(false)
	if owner == 0:
		main._update_fog_of_war()
	return man


## Inside a building since long ago.
func _shelter(man: UnitBase) -> void:
	man.set_meta("garrisoned_at", -100.0)
	man.current_state = UnitBase.State.GARRISONED


func _strike(man: UnitBase, victim: UnitBase) -> void:
	Combat.resolve_unit_hit(man, victim, 9999.0, 1.0)


func _kills(man: UnitBase, count: int) -> void:
	for index: int in count:
		_strike(man, _man(WARRIOR, 1 - man.player_owner))


## The first of this side with a name.
func _alive(owner: int) -> UnitBase:
	for unit: UnitBase in main._player_units[owner]:
		if unit.hero_name != "":
			return unit
	return null


func _star_shows(man: UnitBase, hurt: bool) -> bool:
	return man._health_bar.visible and man._health_bar_shown() == hurt if not man.hero_name.is_empty() else false


## The next line at once, and no other news in the row.
func _say() -> void:
	main._fight_report._fights.clear()
	main._fight_report._results.clear()
	main._fight_report.watching = false
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	field._hits.clear()
	field.notices._news.clear()
	field.notices._on_screen.clear()
	main._heroes.advance(20.0)
	await wait(0.7)
	main.deck_orders.refresh()


func _packet(server: Node, seat: int) -> Dictionary:
	server._register_server_entities()
	server._snapshot_number += 1
	var packet: Dictionary = JSON.parse_string(JSON.stringify(server._snapshot_for(seat)))
	packet.actors = packet.actors.filter(func(actor: Dictionary) -> bool: return actor.kind == "unit")
	return packet


func _clear() -> void:
	for owner: int in 2:
		remove(main._player_units[owner].filter(func(unit: UnitBase) -> bool: return unit.kills > 0 or not unit.is_processing()))
	main._heroes._waiting = {}
	main._heroes._quiet_left = 0.0
	main._heroes._told = ""
	main._heroes._told_my_fall = false
	main._fight_report._fights.clear()
	await frames(2)


## The news, without the attack on your army that these kills make.
func _row() -> Array:
	return notices().filter(func(text: String) -> bool: return not text.begins_with("Attack at"))


func _tap_the_news() -> void:
	tap(&"news:first" if card(&"news:first").is_visible_in_tree() else &"news:second")
