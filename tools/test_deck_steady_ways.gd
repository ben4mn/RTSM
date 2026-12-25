extends "res://tools/deck_fixture.gd"
## Nobody turns round or stops for something he was not sent to: recruits on
## their way to a group, a Scout at a shrine, a man who runs through a ring.

const T := UnitData.UnitType
const S := UnitBase.State


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_steady_ways"
	map.fog_of_war.reveal_all()
	await _recruits_go_on()
	await _the_scout_stays()
	await _a_ring_on_the_way()
	await _the_next_is_a_man()


## The army splits up: a few stay at the front, most ride back. Who was sent to
## the front goes there; who sets out now goes to the army.
func _recruits_go_on() -> void:
	var meet: RallyMode = main.rally_mode
	for man: Variant in main._player_units[0].duplicate():
		if main._is_live_owned_fighter(man):
			remove([man])
	var home: Vector2i = map.world_to_tile(tc.global_position)
	var front: Vector2 = _free_near(home + Vector2i(34, -34))
	var back: Vector2 = _free_near(home + Vector2i(12, -12))
	var stay: Array[Node2D] = []
	for index: int in 3:
		stay.append(place(T.INFANTRY, 0, front + Vector2(index * 24, 0)))
	var ride: Array[Node2D] = []
	for index: int in 6:
		ride.append(place(T.CAVALRY, 0, front + Vector2(index * 24, 30)))
	meet.set_mode(RallyMode.Mode.ARMY)
	var recruit: UnitBase = place(T.INFANTRY, 0, map.tile_to_world(home + Vector2i(18, -18)))
	await frames(2)
	expect(meet.join(recruit, meet.place_now(recruit)), "he does not set out")
	expect(recruit.move_target.distance_to(front) < 300.0, "he does not go to the front")
	for index: int in ride.size():
		ride[index].global_position = back + Vector2(index * 24, 0)
	await frames(2)
	expect(meet.place_now().distance_to(back) < 300.0 or meet.place_now().distance_to(front) < 300.0, "the army is nowhere")
	var foe: UnitBase = _foe(back + Vector2(0, 40))
	await wait(0.6)
	ride[0].command_attack(foe)
	expect(meet.place_now().distance_to(back) < 300.0, "the six who fight are not the army")
	meet._next_tick = 0
	meet.tick()
	expect(recruit.move_target.distance_to(front) < 300.0, "he turns round on his way to the front")
	# The men at the front fall: now he goes to the others.
	remove(stay)
	meet._next_tick = 0
	meet.tick()
	expect(recruit.move_target.distance_to(back) < 300.0, "he goes on to nobody")
	meet.set_mode(RallyMode.Mode.TOWN)
	remove(ride + ([recruit, foe] as Array[Node2D]))


## A Scout takes a shrine too, and his next order waits for it.
func _the_scout_stays() -> void:
	var shrine: Node2D = _free_shrine()
	var scout: UnitBase = place(T.SCOUT, 0, shrine.global_position + Vector2(10, 10))
	await wait(1.5)
	expect(shrine.capture_progress > 0.0, "a Scout alone takes no shrine: this test and the words are wrong")
	expect(scout.enqueue_order({"kind": "move", "position": shrine.global_position + Vector2(0, 300)}), "his next order is refused")
	await wait(1.0)
	expect(scout.current_state == S.IDLE and scout.queued_orders.size() == 1, "he leaves the shrine half taken")
	expect(await step_until(func() -> bool: return scout.queued_orders.is_empty(), 60.0), "he never goes on")
	expect(shrine.owning_player == 0 and shrine.capture_progress >= 1.0, "he left at %.2f" % shrine.capture_progress)
	remove([scout])


## He was sent at an enemy beyond the ring: he takes nothing on the way.
func _a_ring_on_the_way() -> void:
	var shrine: Node2D = _free_shrine()
	var man: UnitBase = place(T.INFANTRY, 0, shrine.global_position)
	var foe: UnitBase = _foe(shrine.global_position + Vector2(shrine.get_capture_radius_world() + 60.0, 0))
	var spotter: UnitBase = place(T.SCOUT, 0, foe.global_position + Vector2(60, 0))
	await wait(0.8)
	expect(NextOrders.site_in_hand(man) == shrine, "who stands in the ring takes it")
	man.command_attack(foe)
	expect(NextOrders.site_in_hand(man) == null, "who runs through the ring at an enemy takes it")
	# Nor does who runs for his life, or has run there: the next order is for now (small 6:28).
	for flag: String in ["_told_to_run", "_ran_here"]:
		man.command_stop()
		expect(NextOrders.site_in_hand(man) == shrine, "fixture: he does not take it")
		man.set(flag, true)
		expect(NextOrders.site_in_hand(man) == null, "%s, and he stays to take the shrine" % flag)
	remove([man, foe, spotter])


## Two at a shrine and the next order is a man: he would be gone. A building waits.
func _the_next_is_a_man() -> void:
	var shrine: Node2D = _free_shrine()
	var men: Array[Node2D] = [place(T.INFANTRY, 0, shrine.global_position), place(T.INFANTRY, 0, shrine.global_position + Vector2(20, 0))]
	var foe: UnitBase = _foe(shrine.global_position + Vector2(shrine.get_capture_radius_world() + 60.0, 0))
	await wait(0.6)
	NextOrders.give(men, foe.global_position, foe)
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.attack_target == foe), 3.0), "they let him go for the shrine")
	remove(men + ([foe] as Array[Node2D]))


# --- Helpers ---

func _free_shrine() -> Node2D:
	var shrine: Node2D = map.shrines[0]
	shrine.owning_player = -1
	shrine.capture_progress = 0.0
	shrine.state = shrine.SiteState.NEUTRAL
	return shrine


func _foe(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.damage = 0.0
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	return foe


func _free_near(tile: Vector2i) -> Vector2:
	for ring: int in 8:
		for y: int in range(-ring, ring + 1):
			for x: int in range(-ring, ring + 1):
				if map.is_tile_walkable(tile + Vector2i(x, y)):
					return map.tile_to_world(tile + Vector2i(x, y))
	return map.tile_to_world(tile)
