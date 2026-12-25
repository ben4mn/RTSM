extends "res://tools/deck_fixture.gd"
## The Scout in two taps: one on him and one on the place, in the field or on the
## small map, and the hand is free. The small map sends whoever is picked, and with
## nobody it looks. And who holds the Sacred Site stays when Army calls the others.

const T := UnitData.UnitType
const S := UnitBase.State

var _sel: SelectionManager
var _field: Vector2
var _men: Array[Node2D] = []
var _scout: UnitBase


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_scout_two_taps"
	_sel = map.selection_mgr
	for unit: UnitBase in main._player_units[0].duplicate():
		if unit.unit_type == T.SCOUT:
			remove([unit])
	_field = _open_field()
	_men = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(24, 10)), place(T.ARCHER, 0, _field + Vector2(-20, 20))]
	_scout = place(T.SCOUT, 0, _field + Vector2(-170, 40))
	_scout.command_stop()
	await _in_the_field()
	await _on_the_small_map()
	await _a_look_stays_a_look()
	remove(_men + ([_scout] as Array[Node2D]))
	await _the_site_is_held()


func _army_in_hand() -> void:
	await look_at_place(_field)
	_sel.deselect_all()
	main.deck_orders.refresh()
	await wait(0.4)
	tap(&"army:all")
	await wait(0.2)
	expect(_sel.selected.size() == 3, "fixture: %d picked" % _sel.selected.size())


func _in_the_field() -> void:
	await _army_in_hand()
	# Twenty units beside him is still him.
	tap_at(screen_of(_scout.get_visual_position()) + Vector2(-20, 4))
	expect(_sel.selected == [_scout], "a tap beside the Scout picks %s" % [_sel.selected])
	await wait(0.2)
	var goal: Vector2 = _field + Vector2(-60, -110)
	tap_at(screen_of(goal))
	expect(_scout.current_state == S.MOVING and _scout.move_target.distance_to(goal) < 70.0, "he does not ride there")
	expect(_sel.selected.is_empty(), "after that %s is in hand" % [_sel.selected])
	expect(not _men.any(func(man: UnitBase) -> bool: return man.current_state == S.MOVING), "the army goes with him")
	# One more tap there in the same hurry is not for them.
	await wait(0.1)
	tap_at(screen_of(goal) + Vector2(5, 3))
	expect(_sel.selected.is_empty() and not _men.any(func(man: UnitBase) -> bool: return man.current_state == S.MOVING), "a double tap for the Scout sends the army along")
	# In a fight whoever was picked before him comes back.
	await _army_in_hand()
	_sel.take_scout(_scout)
	var foe: UnitBase = place(T.INFANTRY, 1, _field + Vector2(60, 0))
	foe.set_process(false)
	await frames(3)
	tap_at(screen_of(goal))
	expect(_same(_sel.selected, _men) and line() == "The Scout is on his way. 3 picked again.", "in a fight they do not come back: %s, '%s'" % [_sel.selected, line()])
	remove([foe] as Array[Node2D])
	remove(_men)
	_men = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(24, 10)), place(T.ARCHER, 0, _field + Vector2(-20, 20))]
	# Nobody was in hand before: nobody is after.
	_sel.deselect_all()
	_scout.command_stop()
	await wait(0.4)
	tap_at(screen_of(_scout.get_visual_position()))
	await wait(0.2)
	tap_at(screen_of(goal + Vector2(0, 120)))
	expect(_sel.selected.is_empty() and _scout.current_state == S.MOVING, "he stays in hand: %s" % [_sel.selected])
	_scout.command_stop()


func _on_the_small_map() -> void:
	_scout.global_position = _away_from_marks()
	await _army_in_hand()
	main.call("_update_minimap")
	var small := deck.panel(&"minimap") as FieldMinimap
	# Soldiers in hand are sent from there, and the view stays.
	var camera: Vector2 = map.camera.position
	var there: Vector2 = _scout.global_position
	tap_at(small.global_position + small.spot_of(there))
	expect(_men.all(func(man: UnitBase) -> bool: return man.attack_move and FieldOrders.tiles_between(man.move_target, there) < 8.0), "a tap on the small map does not send them: %s" % _men[0].move_target)
	expect(_sel.selected.is_empty() and map.camera.position.distance_to(camera) < 1.0, "they stay in the hand or the view moved")
	expect(line().begins_with("3 march there."), "the line says '%s'" % line())
	# A shrine is meant from beside its mark.
	await _army_in_hand()
	var shrine: Node2D = map.shrines[0]
	tap_at(small.global_position + small.spot_of(shrine.global_position) + Vector2(5, 4))
	expect(_men.all(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.move_target, shrine.global_position) < 4.0) and line().begins_with("3 to the shrine."), "beside a shrine they go to %s: '%s'" % [_men[0].move_target, line()])
	for man: UnitBase in _men:
		man.command_stop()
	# With nobody in hand it looks.
	await look_at_place(_field)
	main.deck_orders.refresh()
	tap_at(small.global_position + small.spot_of(there))
	expect(FieldOrders.tiles_between(map.camera.position, there) < 8.0 and _sel.selected.is_empty(), "a tap on his dot picks %s or looks elsewhere: %s" % [_sel.selected, map.camera.position])
	# In hand he is sent from there.
	_sel.take_scout(_scout)
	main.deck_orders.refresh()
	await wait(0.2)
	camera = map.camera.position
	var goal: Vector2 = _field
	tap_at(small.global_position + small.spot_of(goal))
	expect(_scout.current_state == S.MOVING and FieldOrders.tiles_between(_scout.move_target, goal) < 8.0, "a tap on the small map does not send him: %s" % _scout.move_target)
	expect(_sel.selected.is_empty() and map.camera.position.distance_to(camera) < 1.0, "he stays in the hand or the view moved")
	_scout.command_stop()


func _a_look_stays_a_look() -> void:
	_scout.global_position = _away_from_marks()
	await _army_in_hand()
	main.call("_update_minimap")
	var small := deck.panel(&"minimap") as FieldMinimap
	var camera: Vector2 = map.camera.position
	# In a fight it means the same: behind it they run home. You do not see them there,
	# so they leave the hand.
	var foe: UnitBase = place(T.INFANTRY, 1, _field + Vector2(60, 0))
	foe.set_process(false)
	await frames(3)
	main.deck_orders.refresh()
	expect(small._sends, "in a fight the edge of the small map is not bright")
	tap_at(small.global_position + small.spot_of(tc.global_position))
	expect(map.camera.position.distance_to(camera) < 1.0 and _sel.selected.is_empty(), "in a fight a tap there looks, or keeps them: %s" % [_sel.selected])
	expect(_men.all(func(man: UnitBase) -> bool: return man.current_state == S.MOVING and not man.attack_move and FieldOrders.tiles_between(man.move_target, tc.global_position) < 10.0), "they do not run home: %s, '%s'" % [_men.map(func(man: UnitBase) -> Array: return [man.current_state, man.attack_move, man.move_target]), line()])
	remove([foe] as Array[Node2D])
	await _army_in_hand()
	# A drag that begins on him looks, and picks nobody.
	await look_at_place(_field)
	camera = map.camera.position
	var from: Vector2 = small.global_position + small.spot_of(_scout.global_position)
	await drag(from, from + Vector2(24, 4))
	touch(0, from + Vector2(24, 4), false)
	expect(map.camera.position.distance_to(camera) > 100.0 and _same(_sel.selected, _men), "a drag from his dot does not look")


## Four at the Site, two at home, a raid: Army calls the two.
func _the_site_is_held() -> void:
	var site: Node2D = map.sacred_site
	var ring: float = site.get_capture_radius_world()
	var holders: Array[Node2D] = []
	for index: int in 4:
		holders.append(place(T.INFANTRY, 0, site.global_position + Vector2(ring * 0.5, index * 14 - 20)))
	var foe: UnitBase = place(T.INFANTRY, 1, site.global_position + Vector2(ring * 0.5 + 24, 0))
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.damage = 0.0
	var others: Array[Node2D] = [place(T.INFANTRY, 0, tc.global_position + Vector2(-120, 130)), place(T.INFANTRY, 0, tc.global_position + Vector2(-100, 150))]
	await look_at_place(_field)
	_sel.deselect_all()
	# It opens soon: from then on whoever stands there guards it.
	GameManager.game_time = maxf(GameManager.game_time, site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS + 5.0)
	await frames(3)
	# They were sent at him by hand and fight on the Site.
	for man: UnitBase in holders:
		man.command_attack(foe)
	await frames(3)
	(main.deck_orders.handlers[&"army"] as ArmyOrders).expect_call()
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, others), "Army calls %d, among them %d of the Site" % [_sel.selected.size(), _sel.selected.filter(func(man: Node2D) -> bool: return man in holders).size()])
	remove(holders + others + ([foe] as Array[Node2D]))


# --- Helpers ---

func _same(units: Array, wanted: Array) -> bool:
	return units.size() == wanted.size() and wanted.all(func(unit: Node2D) -> bool: return unit in units)


## A walkable place whose dot lies clear of every town, shrine and the Site.
func _away_from_marks() -> Vector2:
	var small := deck.panel(&"minimap") as FieldMinimap
	var marks: Array = map.shrines.map(func(shrine: Node2D) -> Vector2: return shrine.global_position) + [tc.global_position, map.sacred_site.global_position]
	for entry: Variant in main._player_buildings[1]:
		if is_instance_valid(entry):
			marks.append(entry.global_position)
	for x: int in range(6, MapData.MAP_WIDTH - 6, 3):
		for y: int in range(6, MapData.MAP_HEIGHT - 6, 3):
			var at: Vector2 = map.tile_to_world(Vector2i(x, y))
			if map.is_tile_walkable(Vector2i(x, y)) and marks.all(func(mark: Vector2) -> bool: return small.spot_of(mark).distance_to(small.spot_of(at)) > FieldMinimap.SHRINE_REACH + 4.0):
				return at
	expect(false, "no free place on the small map")
	return _field


func _open_field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-7, 8):
				for y: int in range(-3, 4):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position
