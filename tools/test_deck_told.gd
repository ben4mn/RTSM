extends "res://tools/deck_fixture.gd"
## What the match tells at the moment it matters: the goal, a raid for as long
## as it lasts, a dead Scout, a taken Sacred Site, and a tap beside a mark on
## the small map.

const T := UnitData.UnitType

var _field: FieldOrders


func _init() -> void:
	case_name = "deck_told"


func run_cases() -> void:
	_field = main.deck_orders.handlers[&"field"]
	await wait(0.3)
	expect(line() == _field.goal() and "Town Center" in line() and "Sacred Site" in line(), "the match begins without its goal: '%s'" % line())
	await _test_raid_lasts()
	await _test_scout()
	await _test_small_map()
	await _test_site()
	_test_spoken()


func _test_raid_lasts() -> void:
	var raiders: Array[Node2D] = []
	for index: int in 3:
		raiders.append(place(T.INFANTRY, 1, tc.global_position + Vector2(150 + index * 30, 90)))
		raiders[index].max_hp = 9000
		raiders[index].hp = 9000
	await frames(12)
	for raider: Node2D in raiders:
		raider.process_mode = Node.PROCESS_MODE_DISABLED
	await look_at_place(tc.global_position + Vector2(3000, 0))
	await wait(0.8)
	var raid: DeckCard = card(&"field:raid")
	expect(raid.is_visible_in_tree() and raid.caption == "3 enemies at home", "enemies walk into the town and nobody says so: %s" % [notices()])
	await step(FieldOrders.RAID_SECONDS * 2.0)
	expect(raid.is_visible_in_tree(), "the notice leaves while they are still there")
	tap(&"field:raid")
	await wait(1.0)
	expect(raid.is_visible_in_tree() and raid.caption == "Back", "a raid one looks at is told again, or nothing leads back: %s" % raid.caption)
	await look_at_place(tc.global_position + Vector2(3000, 0))
	await wait(0.6)
	expect(raid.is_visible_in_tree(), "one look and the raid is never told again")
	# On the screen, but behind the Build button.
	await look_at_place(tc.global_position)
	await wait(1.0)
	var way: Vector2 = world_of(center(&"pad:build")) - raiders[1].global_position
	for raider: Node2D in raiders:
		raider.global_position += way
	await wait(1.0)
	expect(raid.is_visible_in_tree(), "enemies behind a button are not told")
	remove(raiders)
	await step(FieldOrders.RAID_SECONDS + 1.0)
	await wait(0.4)
	expect(not raid.is_visible_in_tree(), "the raid is over and the notice stays")


func _test_scout() -> void:
	await look_at_place(tc.global_position + Vector2(0, 200))
	var scout: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(-100, 260))
	var enemy: UnitBase = place(T.INFANTRY, 1, tc.global_position + Vector2(200, 260))
	enemy.damage = 0.0
	await frames(12)
	map.selection_mgr.select_single(scout)
	tap_at(open_ground())
	expect(line() != "Scouts do not fight.", "a Scout on his way is told about fights")
	map.selection_mgr.select_single(scout)
	tap_at(screen_of(enemy.global_position + Vector2(0, -10)))
	expect(line() == "Scouts do not fight.", "a Scout sent at an enemy: '%s'" % line())
	remove([enemy])
	kill(scout)
	await wait(0.6)
	expect(notices().any(func(text: String) -> bool: return text.begins_with("Your Scout fell")), "a dead Scout is not told: %s" % [notices()])


func _test_small_map() -> void:
	var small := deck.panel(&"minimap") as FieldMinimap
	main._update_minimap()
	var places: Array[Vector2] = [map.sacred_site.global_position, tc.global_position]
	for shrine: Node2D in map.shrines:
		places.append(shrine.global_position)
	for place_there: Vector2 in places:
		await look_at_place(tc.global_position + Vector2(900, 900))
		tap_at(small.global_position + small.spot_of(place_there) + Vector2(5, -5))
		await wait(0.3)
		expect(main.deck_orders.is_in_view(place_there) and map.camera.position.distance_to(place_there) < 330.0, "a tap beside the mark at %s looks at %s" % [place_there, map.camera.position])
	# A drag leads the camera freely, also past a mark.
	var from: Vector2 = small.global_position + small.spot_of(map.sacred_site.global_position)
	await drag(from, from + Vector2(14, 0))
	touch(0, from + Vector2(14, 0), false)
	await wait(0.3)
	expect(map.camera.position.x > map.sacred_site.global_position.x + 300.0, "a drag sticks to the mark")


func _test_site() -> void:
	var site: Node2D = map.sacred_site
	var man: UnitBase = place(T.INFANTRY, 0, site.global_position)
	await look_at_place(tc.global_position)
	# It lets an answer to a tap be read first.
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	expect(await step_until(field._is_held, 90.0), "fixture: he does not take it")
	field._held = false
	deck.say("Tower at the gold mine. Tap the map to move it.", 2.0)
	await wait(1.0)
	expect(field._held and line().begins_with("Tower at"), "it talks over an answer: '%s'" % line())
	expect(await step_until(func() -> bool: return line().begins_with("It is yours"), 12.0), "the ring is full and nobody says what comes next: '%s'" % line())
	expect("%s to win" % SacredChip.clock(site.get_status()["remaining"]) in line() and SacredChip.clock(site.victory_wake_remaining()).left(3) in line(), "when does it win: '%s'" % line())
	remove([man])


func _test_spoken() -> void:
	var one := DeckCard.new(&"train:infantry")
	one.apply({"caption": "Warrior", "accessibility_name": "Warrior", "cost": {"food": 50, "wood": 20}, "badge": "2", "progress": 0.4})
	expect(SpokenCard.describe(one) == "50 food, 20 wood, 2 in training, 40 percent done", "a reader hears '%s'" % SpokenCard.describe(one))
	one.apply({"missing": {"wood": 5}, "badge": "", "progress": -1.0})
	expect(SpokenCard.describe(one) == "50 food, 20 wood, not enough wood", "too little wood: '%s'" % SpokenCard.describe(one))
	one.free()
