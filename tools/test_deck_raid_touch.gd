extends "res://tools/deck_fixture.gd"
## A raid under the thumbs: what counts as an attack, a finger that is still
## down when the raid or the bell changes, and the Town Center's own Bell.

const T := UnitData.UnitType
const B := BuildingData.BuildingType

var _field: FieldOrders
var _army: Array[Node2D] = []
var _orders: int = 0


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_raid_touch"
	_field = main.deck_orders.handlers[&"field"]
	var selection: SelectionManager = map.selection_mgr
	selection.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: _orders += 1)
	for index: int in 3:
		_army.append(place(T.INFANTRY, 0, tc.global_position + Vector2(1500 + index * 20, 500)))
	await _test_what_is_an_attack()
	await _test_it_is_over()
	await _test_late_for_the_raid()
	await _test_held_raid()
	await _test_bell()
	await _test_bell_meaning()
	await _test_sign()
	await _test_kept_inside()
	await _test_online_bell()
	await _test_a_guest_in_a_raid()
	await _test_bar_bell()
	await _test_bar_changes_under_a_thumb()
	await _test_every_size()


## Damage by an enemy is told. Healing, a boar and the enemy's own losses are not.
func _test_what_is_an_attack() -> void:
	var town: BuildingBase = _second_town(Vector2i(18, -18))
	var house: BuildingBase = main._spawn_building(B.HOUSE, 0, free_tile(map.world_to_tile(town.global_position) + Vector2i(6, 0)))
	house.complete_instantly()
	var enemy: UnitBase = place(T.INFANTRY, 1, house.global_position + Vector2(60, 60))
	var worker: UnitBase = place(T.VILLAGER, 0, house.global_position + Vector2(-70, 60))
	enemy.set_process(false)
	worker.set_process(false)
	await look_at_place(tc.global_position)
	await _quiet()
	house.repair(10) if house.has_method("repair") else null
	house.take_damage(0)
	enemy.take_damage(5.0)
	await wait(0.6)
	expect(_field.get("_hits").all(func(hit: Dictionary) -> bool: return not hit["struck"]), "a hit on an enemy counts as one on us")
	expect(notices().any(func(text: String) -> bool: return text.contains("at 2nd town")), "an enemy in the town out of view is not told: %s" % [notices()])
	expect(not card(&"field:bell").is_visible_in_tree(), "one raider who lets the villagers be, and the bell says %s" % card(&"field:bell").caption)
	worker.take_damage(1.0)
	await wait(0.4)
	expect(card(&"field:bell").is_visible_in_tree(), "the one in sight strikes nobody, another strikes from the dark, and no bell")
	await wait(FieldOrders.STRIKES_SECONDS + 0.4)
	expect(not card(&"field:bell").is_visible_in_tree(), "nobody strikes any more and the bell stays")
	enemy.command_attack(worker)
	enemy.current_state = UnitBase.State.ATTACKING
	await wait(0.4)
	expect(card(&"field:bell").is_visible_in_tree() and card(&"field:bell").caption == "Hide villagers", "one raider strikes a villager and no bell")
	enemy.command_stop()
	house.take_damage(5.0)
	await wait(0.6)
	expect(notices().any(func(text: String) -> bool: return text.contains("at 2nd town")), "a hit House out of view is not told: %s" % [notices()])
	await _quiet()
	worker.take_damage(3.0)
	await wait(0.6)
	expect(notices().any(func(text: String) -> bool: return text.contains("at 2nd town")), "a hit Villager out of view is not told: %s" % [notices()])
	expect((card(&"field:raid").get_global_rect().size.y) >= 48.0, "the raid is too low to hit")
	remove([enemy, worker])
	await _quiet()
	_raze(house)
	_raze(town)


## The notice and the bell go with the last raider one has seen, dead or gone; without
## anybody seen the last hit counts.
func _test_it_is_over() -> void:
	var town: BuildingBase = _second_town(Vector2i(18, -18))
	var worker: UnitBase = place(T.VILLAGER, 0, town.global_position + Vector2(-60, 110))
	await look_at_place(tc.global_position)
	for way: String in ["dead", "gone", "soldiers", "unseen"]:
		await _quiet()
		var raiders: Array[UnitBase] = []
		if way != "unseen":
			for index: int in 2:
				raiders.append(place(T.INFANTRY, 1, town.global_position + Vector2(70 + index * 24, 90)))
				raiders[index].set_process(false)
				raiders[index].set_physics_process(false)
		main.home_attacked.emit(town.global_position + Vector2(60, 90))
		if way == "soldiers":
			main._battlefield_feedback.report_attack("Warrior", town.global_position + Vector2(60, 90))
		await wait(0.8)
		expect(card(&"field:raid").is_visible_in_tree() and card(&"field:bell").is_visible_in_tree(), "fixture, %s: no notice or no bell: %s" % [way, notices()])
		if way == "gone":
			for raider: UnitBase in raiders:
				raider.global_position = town.global_position + Vector2(0, -1900)
		else:
			for raider: UnitBase in raiders:
				raider.die()
		await wait(0.4)
		expect(way == "unseen" or not (_field.get("_raid") as Dictionary).is_empty(), "%s: it ends with the last blow" % way)
		await wait(1.3)
		expect((_field.get("_raid") as Dictionary).is_empty() == (way != "unseen"), "%s, 1.7 s later: %s" % [way, notices()])
		expect((_field.get("_bell") == "") == (way != "unseen"), "%s, 1.7 s later the bell says '%s'" % [way, _field.get("_bell")])
		if way == "gone":
			remove(raiders)
	# Soldiers who have won far from any town.
	await _quiet()
	var out: Vector2 = map.tile_to_world(tc_tile() + Vector2i(34, 0))
	var foe: UnitBase = place(T.INFANTRY, 1, out + Vector2(30, 0))
	foe.set_process(false)
	var man: UnitBase = place(T.INFANTRY, 0, out)
	man.set_process(false)
	await wait(0.4)
	main._battlefield_feedback.report_attack("Warrior", out)
	await wait(0.6)
	expect(not (_field.get("_raid") as Dictionary).is_empty(), "fixture: no notice of the soldiers")
	foe.die()
	await wait(1.8)
	expect((_field.get("_raid") as Dictionary).is_empty(), "their enemy is dead and the notice stays: %s" % [notices()])
	remove([man])
	await _quiet()
	remove([worker])
	_raze(town)


## The card has just turned from home to the soldiers, or the raid is over and news
## waits: a thumb on its way means what stood there. And in view already it leads to the
## other place.
func _test_late_for_the_raid() -> void:
	var town: BuildingBase = _second_town(Vector2i(18, -18))
	var out: Vector2 = map.tile_to_world(tc_tile() + Vector2i(34, 0))
	await look_at_place(tc.global_position)
	await _quiet()
	main.home_attacked.emit(town.global_position + Vector2(40, 40))
	main._battlefield_feedback.report_attack("Warrior", out)
	await wait(0.6)
	expect(card(&"field:raid").caption.ends_with("2nd town") and card(&"field:raid").note.begins_with("also at"), "fixture: the card says %s" % [notices()])
	_field.get("_hits").clear()
	for turn: int in 40:
		if not card(&"field:raid").caption.ends_with("2nd town"):
			break
		await frames(1)
	expect(not card(&"field:raid").caption.ends_with("2nd town"), "fixture: the card does not turn: %s" % [notices()])
	card(&"field:raid")._ignore_until = 0
	tap(&"field:raid")
	expect(map.camera.position.distance_to(town.global_position) < 500.0, "a tap meant for the town leads to %s, the town is at %s" % [map.camera.position, town.global_position])
	await _quiet()
	_field.set("_back", {})
	await look_at_place(town.global_position)
	var elsewhere: Dictionary = _field._name_place(out, true).merged({"enemies": 1})
	_field._go_to_raid(_field._name_place(map.camera.position, false).merged({"enemies": 1, "other": elsewhere}))
	expect(map.camera.position.distance_to(out) < 500.0, "in view already it leads to %s and not to the other place" % map.camera.position)
	_field.set("_back", {})
	await _quiet()
	# A villager they threaten stands outside the picture: you look at that raid all the same.
	var foes: Array[UnitBase] = []
	for index: int in 2:
		foes.append(place(T.INFANTRY, 1, town.global_position + Vector2(40 + index * 24, 90)))
		foes[index].set_process(false)
		foes[index].set_physics_process(false)
	var worker: UnitBase = place(T.VILLAGER, 0, foes[0].global_position + Vector2(230, 0))
	worker.set_process(false)
	worker.set_physics_process(false)
	await look_at_place(foes[0].global_position - Vector2(300, 0))
	main.home_attacked.emit(foes[0].global_position)
	await wait(0.6)
	expect(worker in _field.get("_threatened") and _field._is_shown(foes[0].global_position) and not _field._is_shown(worker.global_position), "fixture: threatened %s, he at %s, they at %s" % [worker in _field.get("_threatened"), screen_of(worker.global_position), screen_of(foes[0].global_position)])
	expect((_field.get("_raid") as Dictionary).is_empty(), "a raid in view is told for a villager beside the picture: %s" % [notices()])
	remove(foes + ([worker] as Array[UnitBase]))
	# Workers far from any town whom nobody has struck: who comes near them is in view.
	await _quiet()
	foes.clear()
	out = map.tile_to_world(tc_tile() + Vector2i(0, -34))
	for index: int in 2:
		foes.append(place(T.INFANTRY, 1, out + Vector2(index * 24, 0)))
		foes[index].set_process(false)
		foes[index].set_physics_process(false)
	# He is the only one who sees them.
	worker = place(T.VILLAGER, 0, out + Vector2(115, 0))
	for seen: bool in [true, false]:
		await look_at_place(out - Vector2(345, 0) if seen else tc.global_position)
		await wait(0.6)
		expect(worker in _field.get("_threatened") and not _field._is_shown(worker.global_position), "fixture: they do not come near him")
		expect((_field.get("_raid") as Dictionary).is_empty() == seen, "they are in view %s, and the notice says %s" % [seen, notices()])
		expect(card(&"field:bell").is_visible_in_tree(), "they are in view %s, and no bell" % seen)
	await look_at_place(out - Vector2(345, 0))
	await wait(1.8)
	worker.take_damage(1.0)
	await wait(0.6)
	expect(not (_field.get("_raid") as Dictionary).is_empty(), "he is struck outside the picture and nobody tells")
	remove(foes + ([worker] as Array[UnitBase]))
	await look_at_place(tc.global_position)
	await _quiet()
	await _raid_on(town)
	_field.get("_hits").clear()
	_field.notices.offer("Tom fell", "view", NoticeRules.FALL)
	await wait(0.9)
	expect(not card(&"news:first").is_visible_in_tree(), "news stands where the raid was a moment ago: %s" % [notices()])
	await _quiet()
	_raze(town)


## What the finger landed on is what it does, or nothing. Never an order.
func _test_held_raid() -> void:
	var town: BuildingBase = _second_town(Vector2i(18, -18))
	map.selection_mgr.select_many(_army)
	await look_at_place(tc.global_position)
	await _raid_on(town)
	var home: Vector2 = map.camera.position
	var raid: Vector2 = center(&"field:raid")
	_orders = 0
	touch(0, raid, true)
	_cancel(0, raid)
	expect(map.camera.position == home, "a raid touch the phone took away still goes there")
	touch(0, raid, true)
	move(0, raid, raid + Vector2(0, 120))
	touch(0, raid + Vector2(0, 120), false)
	expect(map.camera.position == home and _orders == 0, "a thumb that slid off the raid did something")
	# The raid ends under the thumb; it still leads where it said.
	touch(0, raid, true)
	_field.get("_hits").clear()
	await wait(0.5)
	expect(card(&"field:raid").is_visible_in_tree(), "the raid left from under a thumb")
	touch(0, raid, false)
	expect(map.camera.position.distance_to(town.global_position) < 400.0 and _orders == 0, "a held raid does not lead to its place")
	expect(_same(_army), "a raid nobody of us is at changed the pick")
	# One of two raiders has fallen as the thumb lands: shorter words, a narrower card.
	await look_at_place(town.global_position)
	await _quiet()
	_field.set("_back", {})
	var raiders: Array[Node2D] = _still_raiders(2, tc.global_position + Vector2(70, 90))
	main.home_attacked.emit(tc.global_position + Vector2(40, 40))
	await wait(0.75)
	var words: String = card(&"field:raid").caption
	var wide: float = card(&"field:raid").size.x
	raid = center(&"field:raid")
	touch(0, raid, true)
	(_field.get("_raid") as Dictionary)["count"] = "1 enemy"
	main.deck_orders.refresh()
	expect(words == "2 enemies at home" and card(&"field:raid").caption == "1 enemy at home" and card(&"field:raid").size.x < wide, "fixture: '%s' became '%s', %d and %d wide" % [words, card(&"field:raid").caption, wide, card(&"field:raid").size.x])
	touch(0, raid, false)
	expect(map.camera.position.distance_to(tc.global_position) < 400.0 and _orders == 0, "one raider less, and the tap on the raid is lost")
	remove(raiders)
	await _quiet()
	_field.set("_back", {})
	raid = center(&"field:raid")
	# A second attack elsewhere while the thumb is down does not turn it round.
	await look_at_place(tc.global_position)
	await _raid_on(town)
	touch(0, raid, true)
	main.home_attacked.emit(tc.global_position + Vector2(-1600, 300))
	_field.get("_hits").assign(_field.get("_hits").slice(1))
	await wait(0.4)
	touch(0, raid, false)
	expect(map.camera.position.distance_to(town.global_position) < 400.0, "a held raid led to the new one")
	# It just went: its place is not yet the map's.
	await look_at_place(tc.global_position)
	await _raid_on(town)
	_field.get("_hits").clear()
	for turn: int in 40:
		if (_field.get("_raid") as Dictionary).is_empty():
			break
		await wait(0.02)
	expect((_field.get("_raid") as Dictionary).is_empty(), "the raid does not end")
	home = map.camera.position
	tap_at(raid)
	expect(_orders == 0, "a tap that came just too late for the raid marched the army")
	expect(line() == FieldOrders.GONE and map.camera.position == home, "it gets no answer: '%s'" % line())
	await wait(1.2)
	expect(not deck.owns_point(raid), "an old raid still covers the map: %s %s" % [deck._left._places, notices()])
	map.selection_mgr.deselect_all()
	await _quiet()
	_raze(town)


## The bell beside the raid: one tap is one order, for the town it was offered for.
func _test_bell() -> void:
	map.selection_mgr.select_many(_army)
	await look_at_place(tc.global_position)
	var archer: UnitBase = spawn(T.ARCHER, 0, Vector2i(5, 3))
	expect(Garrison.enter(tc, archer), "an archer goes inside by hand")
	await _raid_on(tc)
	var bell: Vector2 = center(&"field:bell")
	_orders = 0
	touch(0, bell, true)
	_cancel(0, bell)
	expect(not tc.bell_active, "a cancelled touch rang the bell")
	tap(&"field:bell")
	tap_at(bell)
	expect(tc.bell_active, "a double tap on the bell sent the villagers out again")
	expect(_same(_army) and _orders == 0, "the bell touched the army")
	await wait(0.6)
	expect(card(&"field:bell").caption == "Back to work" and center(&"field:bell").distance_to(bell) < 40.0, "the way back is not under the thumb: %s" % [notices()])
	_field.get("_hits").clear()
	await wait(0.4)
	expect(card(&"field:bell").is_visible_in_tree(), "after the raid nobody can call the villagers back")
	tap(&"field:bell")
	tap_at(bell)
	await wait(0.4)
	expect(deck.owns_point(bell), "right after the bell a tap in its place reaches the map")
	await wait(1.0)
	expect(not deck.owns_point(bell), "an old bell still covers the map")
	expect(not tc.bell_active and Garrison.count(tc) == 1 and not archer.is_inside_tree(), "back to work also took the archer out, or a double tap rang again")
	Garrison.ungarrison(tc)
	remove([archer])
	map.selection_mgr.deselect_all()
	await _quiet()


## A second town is raided while a thumb is on "Back to work" of the first.
func _test_bell_meaning() -> void:
	var other: BuildingBase = _second_town(Vector2i(18, -18))
	var worker: UnitBase = place(T.VILLAGER, 0, other.global_position + Vector2(-60, 110))
	await look_at_place(tc.global_position)
	Garrison.ring(tc)
	await wait(0.8)
	expect(card(&"field:bell").caption == "Back to work", "a ringing bell offers %s" % card(&"field:bell").caption)
	var bell: Vector2 = center(&"field:bell")
	touch(0, bell, true)
	main.home_attacked.emit(other.global_position)
	await wait(0.5)
	expect(card(&"field:bell").caption == "Back to work", "under the thumb it became %s" % card(&"field:bell").caption)
	touch(0, bell, false)
	expect(not other.bell_active and not tc.bell_active, "a held Back to work rang in the other town")
	await wait(0.6)
	main.home_attacked.emit(other.global_position)
	await wait(0.4)
	expect(card(&"field:bell").caption == "Hide villagers", "the other town offers %s" % card(&"field:bell").caption)
	tap(&"field:bell")
	expect(other.bell_active and not tc.bell_active, "a fresh tap does not ring there")
	await wait(0.6)
	expect(card(&"field:bell").caption == "Back to work", "fixture: a ringing bell offers %s" % card(&"field:bell").caption)
	# They all come out while the raid goes on: in the same place the opposite. The thumb
	# was on its way to "Back to work".
	Garrison.release(other)
	main.home_attacked.emit(other.global_position)
	for turn: int in 60:
		if card(&"field:bell").caption == "Hide villagers":
			break
		await wait(0.02)
	expect(card(&"field:bell").caption == "Hide villagers" and card(&"field:bell").is_visible_in_tree(), "fixture: it goes on offering %s" % card(&"field:bell").caption)
	tap(&"field:bell")
	expect(not other.bell_active and not tc.bell_active, "a tap that was meant for Back to work hides them again")
	await wait(0.4)
	tap(&"field:bell")
	expect(not other.bell_active, "0.4 s later it still hides them again")
	await wait(0.5)
	main.home_attacked.emit(other.global_position)
	await wait(0.3)
	tap(&"field:bell")
	expect(other.bell_active, "a second later the bell does not ring")
	await wait(0.6)
	# It turns in the moment the thumb lands.
	touch(0, center(&"field:bell"), true)
	_field.set("_bell", "hide")
	Garrison.release(other)
	main.deck_orders.refresh()
	touch(0, center(&"field:bell"), false)
	expect(not other.bell_active and not tc.bell_active, "it turned under the thumb, and hides them again")
	Garrison.ring(other)
	await wait(0.8)
	# It falls silent by itself under a thumb: lifting must not ring it again.
	_field.get("_hits").clear()
	await wait(0.8)
	touch(0, center(&"field:bell"), true)
	Garrison.release(other)
	await wait(0.4)
	touch(0, center(&"field:bell"), false)
	expect(not other.bell_active and not tc.bell_active, "a bell that fell silent under a thumb rang again")
	await _quiet()
	remove([worker])
	_raze(other)


## While villagers hide, a raid elsewhere does not take "Back to work" away, and a
## tap on the bell above the Town Center calls them out, raid or not.
func _test_sign() -> void:
	var other: BuildingBase = _second_town(Vector2i(18, -18))
	var tower: BuildingBase = main._spawn_building(B.WATCH_TOWER, 0, free_tile(tc_tile() + Vector2i(-6, 4)))
	tower.complete_instantly()
	var worker: UnitBase = place(T.VILLAGER, 0, other.global_position + Vector2(-60, 110))
	await look_at_place(tc.global_position)
	await _quiet()
	map.selection_mgr.deselect_all()
	Garrison.ring(tc)
	await step_until(func() -> bool: return Garrison.count(tc) + Garrison.count(tower) >= 4, 30.0)
	for turn: int in 3:
		main.home_attacked.emit(other.global_position)
		await wait(0.3)
		expect(card(&"field:bell").caption == "Back to work", "with villagers hidden the button became %s" % card(&"field:bell").caption)
	var badge: Garrison.Badge = tc.get_meta("garrison_badge")
	expect(badge.visible, "no bell above the Town Center")
	var sign_at: Vector2 = tc.global_position + badge._anchor() * Garrison.Badge.DRAW_SCALE
	await look_at_place(sign_at)
	expect(not deck.owns_point(screen_of(sign_at)), "the sign is not on open screen: %s" % screen_of(sign_at))
	tap_at(screen_of(sign_at))
	await wait(0.2)
	expect(not tc.bell_active and not tower.bell_active and Garrison.count(tc) + Garrison.count(tower) == 0 and "back to work" in line(), "a tap on the sign leaves %d inside: '%s'" % [Garrison.count(tc), line()])
	await _quiet()
	# Sent inside by hand, and a raider before the door.
	var crew: Array = own_villagers().slice(0, 2)
	for villager: Villager in crew:
		villager.command_garrison(tc)
	await step_until(func() -> bool: return Garrison.count(tc) >= 2, 40.0)
	var raider: UnitBase = spawn(T.INFANTRY, 1, Vector2i(4, 4))
	raider.set_process(false)
	await wait(0.6)
	tap_at(screen_of(sign_at))
	expect(Garrison.count(tc) == 0, "the number above the Town Center lets nobody out: '%s'" % line())
	remove([raider, worker])
	_raze(other)
	_raze(tower)
	await _quiet()


## The bell is over by itself, but raiders hold their work, so they stay inside:
## the button still sends them out.
func _test_kept_inside() -> void:
	await look_at_place(tc.global_position)
	Garrison.ring(tc)
	await step_until(func() -> bool: return Garrison.count(tc) >= 3, 30.0)
	var raiders: Array = [spawn(T.INFANTRY, 1, Vector2i(5, 4)), spawn(T.INFANTRY, 1, Vector2i(5, 5))]
	for raider: UnitBase in raiders:
		raider.set_process(false)
	var hidden: Array[UnitBase] = Garrison._sheltering(tc)
	Garrison._stand_down(tc, hidden)
	for villager: UnitBase in hidden:
		Garrison.get_director()._kept[villager] = Garrison.KEEP_SECONDS
	main.home_attacked.emit(tc.global_position + Vector2(40, 40))
	await wait(0.8)
	var row: Array = _garrison_row()
	expect(row.size() == 5 and row[2] == 0 and row[4] >= 3, "the server does not tell who is kept: %s" % [row])
	expect(not tc.bell_active and Garrison.count(tc) >= 3 and card(&"field:bell").caption == "Back to work", "with %d kept inside the button says %s" % [Garrison.count(tc), card(&"field:bell").caption])
	tap(&"field:bell")
	await frames(2)
	expect(Garrison.count(tc) == 0, "Back to work leaves %d inside" % Garrison.count(tc))
	remove(raiders)
	Garrison.release(tc)
	await _quiet()


## Online the bell answers when the server says so, and a tap only asks.
func _test_online_bell() -> void:
	await look_at_place(tc.global_position)
	var adapter: Node = load("res://scripts/network/network_match.gd").new()
	adapter.entities[31] = tc
	NetworkSession.adapter = adapter
	NetworkSession.online = true
	Garrison.get_director()._apply_snapshot_rows([[31, 13, 1, 0]])
	await wait(0.6)
	expect(tc.bell_active and card(&"field:bell").is_visible_in_tree() and card(&"field:bell").caption == "Back to work", "a bell the server rang is not offered back: %s" % [notices()])
	tap(&"field:bell")
	expect(tc.bell_active, "a guest ended the bell without the server")
	# The bell is over there and three are kept inside.
	Garrison.get_director()._apply_snapshot_rows([[31, 3, 0, 0, 3]])
	await wait(Garrison.BELL_REPEAT_MSEC / 1000.0 + 0.4)
	expect(not tc.bell_active and card(&"field:bell").is_visible_in_tree() and card(&"field:bell").caption == "Back to work", "villagers are kept inside and a guest cannot call them")
	# An older server says nothing of them.
	Garrison.get_director()._apply_snapshot_rows([[31, 3, 0, 0]])
	await wait(0.6)
	expect(Garrison.count(tc) == 3 and not card(&"field:bell").is_visible_in_tree(), "three who were sent in by hand are offered back")
	Garrison.get_director()._apply_snapshot_rows([])
	await wait(1.2)
	expect(not tc.bell_active and not card(&"field:bell").is_visible_in_tree(), "the bell stays after the server ended it")
	NetworkSession.online = false
	NetworkSession.adapter = null
	adapter.free()


## A guest is not told whom a raider strikes, and loses the picture of one who steps into
## the dark. The bell is there all the same, and the raid goes on. It ends when they fall.
func _test_a_guest_in_a_raid() -> void:
	var town: BuildingBase = _second_town(Vector2i(18, -18))
	var worker: UnitBase = place(T.VILLAGER, 0, town.global_position + Vector2(-70, 110))
	worker.set_process(false)
	worker.set_physics_process(false)
	await look_at_place(tc.global_position)
	await _quiet()
	var adapter: Node = load("res://scripts/network/network_match.gd").new()
	NetworkSession.adapter = adapter
	NetworkSession.online = true
	var raiders: Array[Node2D] = _still_raiders(1, worker.global_position + Vector2(20, 5))
	await _guest_waits(FieldOrders.STRIKES_SECONDS + 0.5)
	expect(not card(&"field:bell").is_visible_in_tree(), "a guest: one raider who strikes nobody, and the bell is there")
	(raiders[0] as UnitBase).current_state = UnitBase.State.ATTACKING
	await _guest_waits(0.8)
	expect(card(&"field:bell").is_visible_in_tree() and card(&"field:bell").caption == "Hide villagers", "a guest: one raider strikes a villager and no bell: %s" % [notices()])
	remove(raiders)
	# From the town outward the last place that is in sight.
	var edge: Vector2 = town.global_position
	while _field._is_in_sight(edge + Vector2(64, 0)):
		edge += Vector2(16, 0)
	expect(FieldOrders.tiles_between(edge, town.global_position) < FieldOrders.TOWN_TILES, "fixture: the dark begins %.0f tiles from the town" % FieldOrders.tiles_between(edge, town.global_position))
	for falls: bool in [false, true]:
		await _quiet()
		raiders = _still_raiders(2, town.global_position + Vector2(90, 110) if falls else edge)
		main.home_attacked.emit(town.global_position + Vector2(60, 90))
		await _guest_waits(0.8)
		expect(card(&"field:raid").is_visible_in_tree() and card(&"field:bell").is_visible_in_tree(), "fixture: no notice or no bell: %s" % [notices()])
		remove(raiders)
		await _guest_waits(2.0)
		expect((_field.get("_raid") as Dictionary).is_empty() == falls, "a guest: they %s, and 2 s later: %s" % ["fall in sight" if falls else "step into the dark", notices()])
	NetworkSession.online = false
	NetworkSession.adapter = null
	adapter.free()
	remove([worker])
	_raze(town)
	await _quiet()


func _still_raiders(count: int, at: Vector2) -> Array[Node2D]:
	var raiders: Array[Node2D] = []
	for index: int in count:
		var raider: UnitBase = place(T.CAVALRY, 1, at + Vector2(0, index * 20))
		raider.set_process(false)
		raider.set_physics_process(false)
		raiders.append(raider)
	return raiders


## The clock of a guest comes with the server's news.
func _guest_waits(seconds: float) -> void:
	for part: int in int(seconds * 10.0):
		GameManager.game_time += 0.1
		await wait(0.1)


## The Town Center's own Bell keeps its place through a raid and an upgrade.
func _test_bar_bell() -> void:
	var worker: UnitBase = place(T.VILLAGER, 0, tc.global_position + Vector2(-90, 120))
	await look_at_place(tc.global_position)
	map.selection_mgr.select_single(tc)
	main.deck_orders.refresh()
	await wait(0.25)
	var places: Dictionary = _places()
	expect(places.has("building:special") and card(BuildingOrders.SPECIAL).caption == "Bell", "the Town Center has no Bell: %s" % [places.keys()])
	var gold: int = ResourceManager.get_resource(0, "gold")
	main.home_attacked.emit(tc.global_position)
	await wait(0.4)
	expect(_places() == places, "a raid moved the cards of the Town Center")
	tap(BuildingOrders.SPECIAL)
	tap(BuildingOrders.SPECIAL)
	expect(tc.bell_active, "a double tap on Bell sent the villagers straight back to work")
	await wait(0.5)
	expect(card(BuildingOrders.SPECIAL).note == "To work", "a ringing Bell says %s" % card(BuildingOrders.SPECIAL).note)
	tap(BuildingOrders.SPECIAL)
	tap(BuildingOrders.SPECIAL)
	expect(not tc.bell_active, "the second double tap rang again")
	expect(ResourceManager.get_resource(0, "gold") == gold and tc.research_id.is_empty(), "the Bell bought something")
	# A tower with a man inside offers Out and no Bell.
	var tower: BuildingBase = main._spawn_building(B.WATCH_TOWER, 0, free_tile(tc_tile() + Vector2i(9, 6)))
	tower.complete_instantly()
	var archer: UnitBase = place(T.ARCHER, 0, tower.global_position)
	expect(Garrison.enter(tower, archer), "the archer goes up")
	map.selection_mgr.select_single(tower)
	await wait(0.3)
	expect(card(BuildingOrders.SPECIAL).caption == "Out", "a manned tower offers %s" % card(BuildingOrders.SPECIAL).caption)
	tap(BuildingOrders.SPECIAL)
	expect(Garrison.count(tower) == 0 and archer.is_inside_tree(), "Out leaves him inside")
	map.selection_mgr.deselect_all()
	remove([archer, worker])
	await _quiet()
	_raze(tower)


## An upgrade is finished, a bell falls silent, the last man is trained: the
## card under the thumb now stands for something else and must do nothing.
func _test_bar_changes_under_a_thumb() -> void:
	GameManager.players[0]["age"] = 2
	var worker: UnitBase = place(T.VILLAGER, 0, tc.global_position + Vector2(-90, 120))
	var smithy: BuildingBase = main._spawn_building(B.BLACKSMITH, 0, free_tile(tc_tile() + Vector2i(9, 6)))
	smithy.complete_instantly()
	map.selection_mgr.select_single(smithy)
	main.deck_orders.refresh()
	await wait(0.25)
	var first: String = deck.snapshot["building"]["upgrades"][0]["research"]
	expect(GameManager.try_start_research(0, smithy, first), "%s does not start" % first)
	main.deck_orders.refresh()
	var gold: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	touch(0, center(&"building:up_0"), true)
	smithy.advance_research(smithy.research_duration)
	main.deck_orders.refresh()
	expect(GameManager.has_research(0, first) and deck.snapshot["building"]["upgrades"][0]["research"] != first, "the next upgrade does not move in")
	touch(0, center(&"building:up_0"), false)
	expect(smithy.research_id.is_empty() and ResourceManager.get_all_resources(0) == gold, "a finished upgrade under a thumb bought the next one: %s" % smithy.research_id)
	map.selection_mgr.select_single(tc)
	main.deck_orders.refresh()
	await wait(0.25)
	tap(BuildingOrders.SPECIAL)
	expect(tc.bell_active, "the Bell does not ring")
	await wait(0.5)
	touch(0, center(BuildingOrders.SPECIAL), true)
	Garrison.release(tc)
	main.deck_orders.refresh()
	touch(0, center(BuildingOrders.SPECIAL), false)
	expect(not tc.bell_active, "a Bell that fell silent under a thumb rang again")
	# The last man leaves the queue while a thumb is on Cancel and an upgrade runs.
	await wait(0.5)
	var next: Array = deck.snapshot["building"]["upgrades"]
	if not next.is_empty() and GameManager.try_start_research(0, tc, next[0]["research"]):
		var queue := tc.get_production_queue() as ProductionQueue
		main.deck_orders.refresh()
		tap(&"building:make_0")
		expect(queue.queue.size() == 1, "one Villager in training, not %d" % queue.queue.size())
		touch(0, center(BuildingOrders.CANCEL), true)
		var running: String = tc.research_id
		queue.queue.clear()
		main.deck_orders.refresh()
		touch(0, center(BuildingOrders.CANCEL), false)
		expect(tc.research_id == running and not running.is_empty(), "Cancel for a man who is born stopped the upgrade")
	map.selection_mgr.deselect_all()
	remove([worker])
	_raze(smithy)


## Raid, bell, squad pad and an open bar together: no card on another, all of
## them inside the safe area and large enough.
func _test_every_size() -> void:
	var town: BuildingBase = _second_town(Vector2i(18, -18))
	var worker: UnitBase = place(T.VILLAGER, 0, town.global_position + Vector2(-60, 110))
	map.selection_mgr.select_many(_army)
	await look_at_place(tc.global_position)
	await _raid_on(town)
	for size: Vector2 in [Vector2(667, 375), Vector2(844, 390), Vector2(648, 508), Vector2(594, 368), Vector2(867, 669)]:
		var safe := Rect2(44, 0, size.x - 88, size.y - 21) if size.x == 844 else Rect2(Vector2.ZERO, size)
		for bar: StringName in [&"train", &"build"]:
			deck.open_bar(bar)
			deck.apply_layout(safe)
			main.deck_orders.refresh()
			_check_cards("%s %s" % [size, bar], safe)
			deck.close_bar()
	await resize(screen)
	remove([worker])
	_raze(town)


func _check_cards(what: String, safe: Rect2) -> void:
	var shown: Array[Dictionary] = []
	shown.assign(deck.describe())
	expect(shown.any(func(row: Dictionary) -> bool: return row["id"] == "field:raid") and shown.any(func(row: Dictionary) -> bool: return row["id"] == "field:bell"), "%s: raid or bell is missing" % what)
	for index: int in shown.size():
		var one: Rect2 = card(shown[index]["id"]).get_global_rect()
		expect(safe.grow(0.6).encloses(one), "%s: %s leaves the safe area: %s in %s" % [what, shown[index]["id"], one, safe])
		expect(one.size.x >= 47.9 and one.size.y >= (43.9 if String(shown[index]["id"]).get_slice(":", 0) in ["build", "upgrades"] else 47.9), "%s: %s is only %s" % [what, shown[index]["id"], one.size])
		for other: int in range(index + 1, shown.size()):
			expect(not one.grow(-0.6).intersects(card(shown[other]["id"]).get_global_rect()), "%s: %s lies on %s" % [what, shown[index]["id"], shown[other]["id"]])


# --- Helpers ---

func _second_town(offset: Vector2i) -> BuildingBase:
	var town: BuildingBase = main._spawn_building(B.TOWN_CENTER, 0, tc_tile() + offset)
	town.complete_instantly()
	return town


func _raze(building: BuildingBase) -> void:
	main._player_buildings[0].erase(building)
	building.free()
	main.deck_orders.refresh()


## An attack on this town, and its card ready for a tap.
func _raid_on(town: BuildingBase) -> void:
	_field.notices.get("_seen").clear()
	main.home_attacked.emit(town.global_position + Vector2(40, 40))
	await wait(0.75)
	var id: StringName = &"field:bell" if town == tc else &"field:raid"
	expect(card(id).is_visible_in_tree(), "the attack on %s is not told" % town.building_name)


func _quiet() -> void:
	_field.get("_hits").clear()
	main._battlefield_feedback.fronts.clear()
	_field.notices = NoticeRules.new()
	await wait(0.8)


func _cancel(finger: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.canceled = true
	get_viewport().push_input(event, true)


func _same(units: Array) -> bool:
	var picked: Array = map.selection_mgr.selected
	return picked.size() == units.size() and units.all(func(unit: Node2D) -> bool: return unit in picked)


func _places() -> Dictionary:
	var places: Dictionary = {}
	for row: Dictionary in deck.describe():
		if str(row["id"]).begins_with("building:"):
			places[row["id"]] = row["rect"]
	return places


## What a server tells the owner of the Town Center about it.
func _garrison_row() -> Array:
	tc.set_meta("network_id", 31)
	var rows: Array = Garrison.get_director()._snapshot_rows(0)
	tc.remove_meta("network_id")
	return rows.filter(func(row: Array) -> bool: return row[0] == 31)[0] if not rows.is_empty() else []
