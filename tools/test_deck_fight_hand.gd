extends "res://tools/deck_fixture.gd"
## What the hand does in a fight: who runs, what a finger on a building means,
## where Army and the cards lead, and that every order is answered.

const T := UnitData.UnitType
const S := UnitBase.State
const B := BuildingData.BuildingType

var _sel: SelectionManager
var _look: LookRules
var _field: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)


func run_cases() -> void:
	case_name = "deck_fight_hand"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_look = (main.deck_orders.handlers[&"pad"] as PadOrders).look
	_field = _open_field()
	await _each_man_for_himself()
	await _an_advance_is_no_way_out()
	await _a_house_is_no_fight()
	await _the_edge_of_the_arrows()
	await _the_building_under_the_finger()
	await _siege_keeps_to_buildings()
	await _no_hopeless_chase()
	await _army_leads_to_the_fight()
	await _a_goal_keeps_the_view()
	await _the_raid_shows_the_enemies()
	await _around_the_arrows()
	await _who_goes_where()
	await _a_job_is_a_job()


## Two Riders fight in front, the others wait behind them: a tap back.
func _each_man_for_himself() -> void:
	var riders: Array[Node2D] = [place(T.CAVALRY, 0, _field), place(T.CAVALRY, 0, _field + Vector2(0, 20))]
	var foes: Array[Node2D] = [_foe(_field + Vector2(26, 0)), _foe(_field + Vector2(30, 20))]
	var others: Array[Node2D] = []
	for index: int in 4:
		others.append(place(T.INFANTRY, 0, _field + Vector2(-520, index * 20)))
	await _ready_with(riders + others)
	await look_at_place(_field + Vector2(-200, 0))
	_tap(_field + Vector2(-400, -60))
	expect(riders.all(_runs), "the two who fight do not run")
	expect(others.all(func(unit: UnitBase) -> bool: return unit.attack_move and not unit._told_to_run), "those who do not fight run too")
	expect(line() == "2 run, 4 march.", "it says '%s'" % line())
	# A pull down makes everybody run.
	_stop(riders + others)
	pull(screen_of(_field + Vector2(-400, -60)), Vector2(0, 60))
	expect((riders + others).all(_runs), "after a mixed order a pull down is mixed too")
	remove(riders + others + foes)


func _an_advance_is_no_way_out() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(0, 20))]
	var foe: UnitBase = _foe(_field + Vector2(26, 0))
	await _ready_with(men)
	var army: ArmyOrders = main.deck_orders.handlers[&"army"]
	var armed: Array[UnitBase] = [foe]
	var home: Vector2 = tc.global_position
	var aside: Vector2 = _field + Vector2(0, -330)
	var none: Array[Vector2] = []
	var town: Array[Vector2] = [_field + Vector2(0, -700)]
	expect(PullBack.runners(men, armed, [], home, none, aside).size() == 2, "far to the side is no way out")
	expect(PullBack.runners(men, armed, [], home, town, aside).is_empty(), "towards their town is a way out")
	expect(PullBack.runners(men, armed, [], home, none, _field + Vector2(500, 0)).is_empty(), "through the enemies is a way out")
	expect(army._runners(_field + Vector2(-40, 0)).is_empty(), "one step back is a way out")
	# Where others of them stand, or a building one knows, he comes to fight.
	var other: UnitBase = _foe(aside + Vector2(0, -170))
	armed.append(other)
	expect(PullBack.runners(men, armed, [], home, none, aside).is_empty(), "to other enemies is a way out")
	var known: Array[Vector2] = [aside + Vector2(0, -170)]
	expect(PullBack.runners(men, [foe] as Array[UnitBase], [], home, none, aside, known).is_empty(), "to a building of theirs is a way out")
	known = [aside + Vector2(0, -400)]
	expect(PullBack.runners(men, [foe] as Array[UnitBase], [], home, none, aside, known).size() == 2, "a building far from there keeps them in the fight")
	remove(men + [foe, other])


## They burn a House, and nobody is there to stop them.
func _a_house_is_no_fight() -> void:
	var house: BuildingBase = _building(B.HOUSE, _field + Vector2(60, 0))
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(0, 20))]
	await _ready_with(men)
	for man: UnitBase in men:
		man.command_attack_building(house)
	var home: Vector2 = tc.global_position
	var none: Array[Vector2] = []
	var far: Vector2 = _field + Vector2(-500, 0)
	expect(PullBack.fights(men, [], [house]).is_empty() and PullBack.runners(men, [], [house], home, none, far).is_empty(), "who burns a House is in a fight")
	house.tower_attack_damage = 5
	expect(PullBack.runners(men, [], [house], home, none, far).size() == 2, "who storms a tower is in no fight")
	house.tower_attack_damage = 0
	map.fog_memory.observe_building(house)
	await look_at_place(_field + Vector2(-160, 0))
	_tap(far)
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_move and not unit._told_to_run), "a tap away from a burning House makes them run")
	map.fog_memory._erase(map.fog_memory.buildings, house.get_instance_id())
	remove(men)
	_raze(house)


## Riders sent at a man who flees under the arrows of a Town Center.
func _the_edge_of_the_arrows() -> void:
	var town: BuildingBase = _building(B.TOWN_CENTER, _field)
	var reach: float = town.tower_attack_range
	# From how far they come decides where a look finds them.
	for start: Vector2i in [Vector2i(2, 190), Vector2i(2, 170), Vector2i(2, 155), Vector2i(2, 140), Vector2i(UnitBattleSense.MANY_UNDER_ARROWS, 190)]:
		var count: int = start.x
		var prey: UnitBase = _foe(_field + Vector2(reach + 80, 0))
		prey.speed = 70.0
		var riders: Array[Node2D] = _squad(T.CAVALRY, count, _field + Vector2(reach + start.y, -10))
		await frames(3)
		deck.say("")
		UnitBattleSense.send_at(riders, prey)
		prey.command_move(town.global_position + Vector2(-80, 40))
		var nearest: Array[float] = [INF]
		await step_until(func() -> bool:
			for rider: UnitBase in riders:
				rider.hp = rider.max_hp
				nearest[0] = minf(nearest[0], rider.global_position.distance_to(town.global_position))
			return nearest[0] < reach - 20.0, 12.0)
		if count == 2:
			expect(nearest[0] > reach - 6.0, "two Riders follow him under the arrows: %.0f of %.0f, from %d" % [nearest[0], reach, start.y])
			expect(line() == "Too few to go under the arrows of the Town Center.", "it says '%s'" % line())
			# Sent at him where he stands now, they go.
			prey.global_position = town.global_position + Vector2(90, 50)
			prey.command_stop()
			await step_until(func() -> bool: return map.is_entity_visible_to_player(prey, 0), 3.0)
			UnitBattleSense.send_at(riders, prey)
			expect(await step_until(func() -> bool: return riders.any(func(rider: UnitBase) -> bool: return rider.global_position.distance_to(prey.global_position) <= rider.strike_reach(prey)), 12.0), "an order under the arrows is refused")
		else:
			expect(nearest[0] < reach - 20.0, "eight stop at the edge: %.0f of %.0f" % [nearest[0], reach])
		remove(riders + [prey])
	_raze(town)


func _the_building_under_the_finger() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, _field + Vector2(60, 0))
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field + Vector2(-60, 60)), place(T.INFANTRY, 0, _field + Vector2(-60, 80))]
	await _ready_with(men)
	var wall: Vector2 = _wall_of(barracks)
	var worker: UnitBase = place(T.VILLAGER, 1, wall + Vector2(0, 14))
	worker.command_stop()
	await wait(0.4)
	_stop(men)
	expect(_sel._enemy_near(wall) == worker, "fixture: he does not stand under the finger")
	_sel.attack_command.emit(barracks)
	_tap(wall)
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_building_target == barracks), "a villager in front of their target draws them away")
	# A soldier right there is meant, one beside the finger is not.
	worker.global_position = wall + Vector2(300, 300)
	var guard: UnitBase = _foe(wall + Vector2(0, 14))
	guard.stance = UnitBase.Stance.STAND_GROUND  # Else he walks at the men.
	await frames(3)
	expect(_sel._enemy_near(wall) == guard, "a soldier right under the finger is not meant")
	# He walks and it does not: near the finger he is meant, farther away it is.
	guard.global_position = wall + Vector2(30, 14)
	await wait(0.5)
	expect(_sel._enemy_near(wall) == guard, "a soldier near the finger is missed")
	guard.global_position = wall + Vector2(56, 14)
	await wait(0.5)
	expect(_sel._enemy_near(wall) == barracks, "a soldier beside the finger hides the building")
	remove(men + [worker, guard])
	_raze(barracks)


func _siege_keeps_to_buildings() -> void:
	var barracks: BuildingBase = _building(B.BARRACKS, _field + Vector2(60, 0))
	var ram: UnitBase = place(T.SIEGE, 0, _field + Vector2(-100, 0))
	var man: UnitBase = place(T.INFANTRY, 0, _field + Vector2(-100, 40))
	var foe: UnitBase = _foe(_field + Vector2(-20, 90))
	await _ready_with([ram, man])
	_sel.attack_command.emit(barracks)
	_tap(foe.get_visual_position() + Vector2(0, -10))
	expect(man.attack_target == foe and ram.attack_building_target == barracks, "Siege leaves its building for a man")
	# A march to a place near it leaves it there, one farther away takes it along.
	ram.global_position = barracks.global_position + Vector2(-90, 45)
	await step_until(func() -> bool: return ram.current_state == S.ATTACKING, 3.0)
	# Online the server knows it: a client does not see what its Siege hits.
	var server: Node = load("res://scripts/network/network_match.gd").new()
	add_child(server)
	server.main = main
	server.game_map = map
	server._register_server_entities()
	var beside: Vector2 = ram.global_position + Vector2(-60, 40)
	var answer: String = server.execute_command(0, {"command": "attack_move", "ids": [NetworkSession.entity_id(ram), NetworkSession.entity_id(man)], "position": [beside.x, beside.y]})
	expect(answer == "" and man.current_state == S.MOVING and ram.attack_building_target == barracks, "online Siege leaves its building: '%s'" % answer)
	# The next building calls it away. One he has only seen before gets a march, no attack.
	var next: BuildingBase = _building(B.HOUSE, _field + Vector2(-60, -130))
	expect(UnitBattleSense.tiles_on_ground(next.global_position - ram.global_position) < UnitBattleSense.SIEGE_STAYS_TILES, "fixture: the next building is too far away")
	server.execute_command(0, {"command": "attack_move", "ids": [NetworkSession.entity_id(ram), NetworkSession.entity_id(man)], "position": [next.global_position.x, next.global_position.y]})
	expect(ram.attack_building_target != barracks and ram._ordered_id == next.get_instance_id(), "online Siege stays at its building when the next one is meant")
	server.free()
	_sel.attack_command.emit(barracks)
	await step_until(func() -> bool: return ram.current_state == S.ATTACKING, 4.0)
	await _ready_with([ram, man])
	main._on_touch_attack_move_command(map.world_to_tile(next.global_position))
	expect(ram.attack_building_target != barracks and ram._ordered_id == next.get_instance_id(), "Siege stays at its building when the next one is meant")
	_raze(next)
	await _ready_with([ram, man])
	_sel.attack_command.emit(barracks)
	ram.global_position = barracks.global_position + Vector2(-90, 45)
	await step_until(func() -> bool: return ram.current_state == S.ATTACKING, 3.0)
	# The line counts who goes.
	await wait(0.7)
	await _ready_with([ram, man])
	_tap(ram.global_position + Vector2(-60, 40))
	expect(line().begins_with("1 march") and line().ends_with(" 1 Siege stays.") and ram.attack_building_target == barracks, "with Siege at its building it says '%s'" % line())
	for near: bool in [true, false]:
		await wait(0.7)
		await _ready_with([ram, man])
		main._on_touch_attack_move_command(map.world_to_tile(ram.global_position + Vector2(-60 if near else -560, 40)))
		expect(man.current_state == S.MOVING and (ram.attack_building_target == barracks) == near, "Siege %s its building for a march to a place %s" % ["leaves" if near else "stays at", "near it" if near else "far away"])
	_sel.attack_command.emit(barracks)
	await _ready_with([ram])
	main._on_touch_attack_move_command(map.world_to_tile(ram.global_position + Vector2(-60, 40)))
	expect(ram.current_state == S.MOVING, "Siege alone in the hand does not go where it is sent")
	ram.global_position = _field + Vector2(-100, 0)
	await _ready_with([ram, man])
	# Alone and sent at a man it takes the building beside him.
	ram.command_stop()
	remove([man])
	var eyes: UnitBase = place(T.SCOUT, 0, _field + Vector2(-100, 90))
	await wait(0.7)
	await _ready_with([ram])
	_tap(foe.get_visual_position() + Vector2(0, -10))
	expect(ram.attack_building_target == barracks and line() == "Siege takes the Barracks.", "alone it does something else: '%s'" % line())
	expect(_marked() == [barracks], "the mark stands on %s" % [_marked()])
	_raze(barracks)
	await _ready_with([ram])
	ram.command_stop()
	_tap(foe.get_visual_position() + Vector2(0, -10))
	expect(ram.current_state == S.MOVING and line() == "Siege is for buildings. It goes there.", "without a building it says '%s'" % line())
	expect(_marked().is_empty(), "the man wears the mark although Siege does not hit him")
	remove([ram, foe, eyes])


func _no_hopeless_chase() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, _field + Vector2(-400, 0))
	var prey: UnitBase = place(T.INFANTRY, 1, _field + Vector2(-330, 0))
	await frames(4)
	UnitBattleSense.send_at([man], prey)
	expect(man.attack_target == prey, "fixture: he does not run after him")
	prey.command_move(_field + Vector2(1200, 0))
	expect(await step_until(func() -> bool: return man.current_state != S.ATTACKING, 14.0), "he runs after him for ever")
	expect(FieldOrders.tiles_between(man.global_position, _field + Vector2(-400, 0)) < 20.0, "he gives up late")
	remove([man, prey])
	# From a building at somebody who gets away, and back to it.
	var barracks: BuildingBase = _building(B.BARRACKS, _field + Vector2(60, 0))
	man = place(T.INFANTRY, 0, _field + Vector2(-60, 0))
	prey = place(T.INFANTRY, 1, _field + Vector2(-130, 60))
	await step_until(func() -> bool: return map.is_entity_visible_to_player(barracks, 0) and map.is_entity_visible_to_player(prey, 0), 3.0)
	UnitBattleSense.send_at([man], barracks)
	expect(man.attack_building_target == barracks, "fixture: he does not hit the building")
	UnitBattleSense.send_at([man], prey)
	expect(man.attack_target == prey, "fixture: he does not go")
	prey.command_move(_field + Vector2(-1200, 60))
	expect(await step_until(func() -> bool: return man.attack_building_target == barracks, 25.0), "he does not go back to the building")
	remove([man, prey])
	_raze(barracks)


## Army takes whom one sees. With nobody in view it leads to those who fight.
func _army_leads_to_the_fight() -> void:
	var front: Array[Node2D] = _squad(T.INFANTRY, 6, _field)
	var foe: UnitBase = _foe(_field + Vector2(-26, 0))
	var home: Array[Node2D] = _squad(T.INFANTRY, 8, tc.global_position + Vector2(-60, 120))
	await wait(0.4)
	for unit: UnitBase in front:
		unit.command_attack(foe)
	_sel.deselect_all()
	await look_at_place(tc.global_position + Vector2(0, 60))
	snap()
	expect(&"army:all" not in deck.snapshot["army"]["eyes"], "an eye although eight stand here")
	tap(&"army:all")
	expect(_same(_sel.selected, home) and line() == "8 here. Hold Army for 14.", "Army picks %d and not the 8 in view: '%s'" % [_sel.selected.size(), line()])
	for index: int in home.size():
		home[index].global_position = _field + Vector2(900 + index % 4 * 16, 600 + index / 4 * 14)
	_sel.deselect_all()
	await wait(0.8)
	await look_at_place(tc.global_position + Vector2(0, 60))
	snap()
	expect(&"army:all" in deck.snapshot["army"]["eyes"], "no eye although the tap leads away")
	tap(&"army:all")
	expect(_same(_sel.selected, front), "Army picks %d and not the 6 who fight" % _sel.selected.size())
	expect(_look.is_seen(front[0].global_position), "the view does not go to the fight")
	snap()
	expect(&"army:all" not in deck.snapshot["army"]["eyes"], "an eye although one sees them")
	remove(front + home + [foe])


## He looks at the front and wants the Riders there (owner 1:16).
func _a_goal_keeps_the_view() -> void:
	var riders: Array[Node2D] = _squad(T.CAVALRY, 3, tc.global_position + Vector2(-60, 120))
	var house: BuildingBase = _building(B.HOUSE, _field)
	_sel.deselect_all()
	await look_at_place(_field)
	var camera: Vector2 = map.camera.position
	map.fog_memory.observe_building(house)
	await wait(0.65)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, riders) and map.camera.position == camera, "with a House of theirs in view it leads away")
	await wait(0.65)
	tap(&"army:all")
	expect(_look.is_seen(riders[0].global_position), "one more tap does not lead to them")
	# Nothing there: it goes to them, unless he has just come here himself.
	map.fog_memory._erase(map.fog_memory.buildings, house.get_instance_id())
	_raze(house)
	_sel.deselect_all()
	await look_at_place(_field)
	await wait(0.65)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(map.camera.position != camera, "empty grass keeps the view")
	_sel.deselect_all()
	await look_at_place(_field)
	_look.show(_field, true)
	camera = map.camera.position
	await wait(0.65)
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, riders) and map.camera.position == camera, "he has just come here and the view leaves")
	remove(riders)


## The box leads to them, wherever their victim or the town is (small 2, 2:14).
func _the_raid_shows_the_enemies() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	await look_at_place(_field)
	var at: Vector2 = tc.global_position + Vector2(210, 150)
	var raiders: Array[Node2D] = [_foe(at), _foe(at + Vector2(20, 0))]
	main.home_attacked.emit(at + Vector2(-60, 0))
	await wait(0.8)
	expect(card(&"field:raid").is_visible_in_tree(), "fixture: no box")
	tap(&"field:raid")
	var spots: Array = raiders.map(func(raider: UnitBase) -> Vector2: return screen_of(FieldOrders._picture_of(raider).get_center()))
	expect(spots.any(func(spot: Vector2) -> bool: return spot.distance_to(_look.free_part().get_center()) < 12.0), "they stand at %s, the free part is %s" % [spots, _look.free_part()])
	remove(raiders)
	field._hits.clear()
	await wait(0.8)
	field._raid = {}
	field._go_to_raid({})
	expect(line() == FieldOrders.GONE, "they are gone and it says '%s'" % line())


## Home lies behind a town of theirs.
func _around_the_arrows() -> void:
	var tower: BuildingBase = _building(B.TOWN_CENTER, _field)
	var reach: float = tower.tower_attack_range
	expect(reach > 0.0, "fixture: it does not shoot")
	var goal: Vector2 = _field + Vector2(-reach - 220, 0)
	var man: UnitBase = place(T.CAVALRY, 0, _field + Vector2(reach + 120, 0))
	await frames(3)
	var nearest: float = await _nearest_on_the_way(man, goal, tower)
	expect(nearest >= reach - 4.0, "he runs under the arrows: %.0f of %.0f" % [nearest, reach])
	expect(man.global_position.distance_to(goal) < 90.0, "he does not get there: %.0f away" % man.global_position.distance_to(goal))
	remove([man])
	# Under them already: straight out, not through.
	goal = _field + Vector2(0, reach + 180)
	man = place(T.CAVALRY, 0, _field + Vector2(0, -reach * 0.7))
	await frames(3)
	var from: float = man.global_position.distance_to(tower.global_position)
	nearest = await _nearest_on_the_way(man, goal, tower)
	expect(nearest >= from - 24.0, "he comes nearer to it: %.0f, he began at %.0f" % [nearest, from])
	remove([man])
	_raze(tower)


func _nearest_on_the_way(man: UnitBase, goal: Vector2, tower: BuildingBase) -> float:
	var nearest: Array[float] = [INF]
	main._dispatch_unit_movement([man], map.world_to_tile(goal), false, false, false)
	await step_until(func() -> bool:
		man.hp = man.max_hp
		nearest[0] = minf(nearest[0], man.global_position.distance_to(tower.global_position))
		return man.current_state != S.MOVING, 20.0)
	return nearest[0]


func _who_goes_where() -> void:
	var riders: Array[Node2D] = _squad(T.CAVALRY, 3, _field)
	_sel.select_many(riders)
	await look_at_place(map.sacred_site.global_position + Vector2(0, 40))
	_tap(map.sacred_site.global_position)
	expect(riders.all(func(unit: UnitBase) -> bool: return unit.attack_move), "they do not march to the Site")
	expect(line().begins_with("3 to the Sacred Site."), "it says '%s'" % line())
	remove(riders)


func _a_job_is_a_job() -> void:
	await look_at_place(tc.global_position)
	var men: Array[Node2D] = _squad(T.INFANTRY, 2, tc.global_position + Vector2(-60, 130))
	var worker: UnitBase = place(T.VILLAGER, 0, tc.global_position + Vector2(90, 120))
	var bush: Node2D = map.get_nearest_reachable_resource_node("gold", tc.global_position, 0, {}, worker)
	worker.global_position = bush.global_position + Vector2(-20, 130)
	worker.command_stop()
	await look_at_place(bush.global_position)
	_sel.select_many(men)
	await frames(3)
	_tap(bush.global_position)
	expect(worker.gather_target == bush, "nobody gathers: '%s'" % line())
	expect(_sel.selected == men and men.all(func(unit: UnitBase) -> bool: return unit.current_state == S.IDLE), "the soldiers went or were let go")
	tap_at(screen_of(bush.global_position) + Vector2(4, 0))
	expect(_sel.selected == men and men.all(func(unit: UnitBase) -> bool: return unit.current_state == S.IDLE), "a second quick tap on it sends the soldiers")
	# Nobody is idle: one leaves the job with the most hands for it.
	var miners: int = _at_work("gold")
	_tap(bush.global_position)
	expect(_at_work("gold") == miners + 1 and line().begins_with("Gold: 1 from ") and undo_label() != "", "without an idle villager nobody comes: '%s'" % line())
	expect(_sel.selected == men, "the soldiers were let go for it")
	# So far from home it is no job for anybody, and they march there.
	var town: Vector2 = tc.global_position
	for building: Variant in main._player_buildings[0]:
		building.global_position += Vector2(0, 3000)
	_tap(bush.global_position)
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_move) and _at_work("gold") == miners + 1, "far from home the tap is a job: '%s'" % line())
	for building: Variant in main._player_buildings[0]:
		building.global_position -= Vector2(0, 3000)
	expect(tc.global_position == town, "fixture: the town stands elsewhere")
	_stop(men)
	_sel.select_many(men)
	worker.command_stop()
	var foe: UnitBase = _foe(bush.global_position + Vector2(130, 0))
	await frames(3)
	_tap(bush.global_position)
	expect(worker.current_state == S.IDLE, "with an enemy in view a villager is sent")
	remove(men + [worker, foe])


# --- Helpers ---

func _at_work(job: String) -> int:
	return main._player_units[0].filter(func(unit: Variant) -> bool: return unit is Villager and unit.has_active_gather_order() and unit.gather_target != null and unit.gather_target.get_resource_type() == job).size()


func _marked() -> Array:
	return map.get_node("BattleMarks").given_targets()


func _tap(place_of: Vector2) -> void:
	_sel._done_spot = Vector2.INF
	tap_at(screen_of(place_of))


func _ready_with(men: Array) -> void:
	await look_at_place(_field)
	_sel.select_many(Array(men, TYPE_OBJECT, &"Node2D", null))
	await frames(3)
	snap()


func _squad(type: int, count: int, at: Vector2) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		men.append(place(type, 0, at + Vector2(index % 4 * 16, index / 4 * 14)))
	_stop(men)
	return men


## An enemy who does nothing and does not fall.
func _foe(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.damage = 1.0
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	return foe


func _building(type: int, at: Vector2) -> BuildingBase:
	var building: BuildingBase = main._spawn_building(type, 1, map.world_to_tile(at))
	expect(building != null, "no room for building %d" % type)
	building.complete_instantly()
	building.max_hp = 99999
	building.hp = 99999
	return building


func _raze(building: BuildingBase) -> void:
	_sel.deselect_all()
	main._player_buildings[building.player_owner].erase(building)
	building.free()


## A point low on its picture, where somebody can stand in front of it.
func _wall_of(building: BuildingBase) -> Vector2:
	var middle: Vector2 = Garrison.footprint_center(building)
	for down: int in range(60, -80, -4):
		if _sel._is_touch_on_building_facade(building, middle + Vector2(0, down)):
			return middle + Vector2(0, down - 12)
	expect(false, "no wall")
	return middle


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == S.MOVING and unit._told_to_run


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


func _open_field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(20, 44, 2):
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
