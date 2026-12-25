extends "res://tools/deck_fixture.gd"
## What lies under a finger where things overlap: a rider before a roof, a man
## behind a wall, an enemy who dies, hides or walks on while the finger is down.

const T := UnitData.UnitType
const B := BuildingData.BuildingType

var _selection: SelectionManager
var _men: Array[Node2D] = []
var _enemy: UnitBase
var _attacks: Array[Node2D] = []
var _marches: int = 0


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_map_picking"
	_selection = map.selection_mgr
	_selection.attack_command.connect(func(target: Node2D) -> void: _attacks.append(target))
	_selection.move_command.connect(func(_tile: Vector2i) -> void: _marches += 1)
	map.fog_of_war.set_process(false)
	map.fog_of_war.reveal_all()
	main.set_process(false)
	var middle: Vector2 = map.sacred_site.global_position + Vector2(96, 0)
	for index: int in 2:
		_men.append(place(T.INFANTRY, 0, middle + Vector2(180 + index * 40, 0)))
	_enemy = place(T.CAVALRY, 1, middle)
	for unit: UnitBase in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
		unit.command_stop()
		unit._visual_offset = Vector2.ZERO # frozen in mid-step, he would be drawn beside where he stands
	for zoom: float in [0.42, 1.25, 2.2]:
		map.camera.zoom = Vector2.ONE * zoom
		await _test_rider_before_a_wall(middle, zoom)
		await _test_target_lost_under_the_finger(middle, zoom)
		await _test_site_center(zoom)
	map.reset_zoom()
	await _test_man_behind_a_wall()
	await _test_pan_between_orders()
	await _test_soldiers_do_no_work()
	await _test_enemy_building()


func _test_rider_before_a_wall(at: Vector2, zoom: float) -> void:
	var flank: Vector2 = _flank()
	var tower: BuildingBase = main._spawn_building(B.WATCH_TOWER, 0, map.world_to_tile(at))
	tower.complete_instantly()
	tower.set_process(false)
	var worker: UnitBase = own_villagers()[0]
	_enemy.global_position = at - flank
	await look_at_place(at)
	tower.global_position += at - _opaque(tower.get_node("BuildingSprite"), Vector2(0.73, 0.83))
	worker.global_position = at
	_ready_men()
	tap_at(screen_of(at))
	expect(_attacks == [_enemy] and _marches == 0 and _same(), "zoom %s: a rider before a tower and a Villager is not attacked" % zoom)
	_enemy.global_position += Vector2(300, 0)
	_ready_men()
	tap_at(screen_of(at))
	expect(_attacks.is_empty() and _marches == 1 and _same(), "zoom %s: the own tower and Villager are not ground for soldiers" % zoom)
	worker.global_position = tc.global_position + Vector2(0, 120)
	main._player_buildings[0].erase(tower)
	tower.free()


func _test_target_lost_under_the_finger(at: Vector2, zoom: float) -> void:
	_enemy.global_position = at
	await look_at_place(at)
	var finger: Vector2 = screen_of(_enemy.get_visual_position())
	var tile: Vector2i = map.world_to_tile(at)
	_ready_men()
	touch(0, finger, true)
	map.fog_of_war.fog_grid[tile.y][tile.x] = MapData.FogState.EXPLORED
	touch(0, finger, false)
	# Whether they also leave the hand depends on when the visible enemies were last counted.
	expect(_attacks.is_empty() and _marches == 1, "zoom %s: an enemy who went into the fog is attacked" % zoom)
	_ready_men()
	tap_at(finger)
	expect(_attacks.is_empty() and _marches == 1, "zoom %s: a tap tells of an enemy in the fog" % zoom)
	map.fog_of_war.fog_grid[tile.y][tile.x] = MapData.FogState.VISIBLE
	_ready_men()
	touch(0, finger, true)
	var state: UnitBase.State = _enemy.current_state
	_enemy.current_state = UnitBase.State.DEAD
	touch(0, finger, false)
	_enemy.current_state = state
	expect(_attacks.is_empty() and _marches == 1, "zoom %s: an enemy who died under the finger is attacked" % zoom)
	expect(map.selection_mgr.selected.is_empty(), "zoom %s: with the last enemy dead they march as in peace" % zoom)


## The middle of the site is the place to stand, whoever stands there already.
func _test_site_center(zoom: float) -> void:
	var site: Node2D = map.sacred_site
	var scout: UnitBase = place(T.SCOUT, 0, site.global_position)
	scout.set_process(false)
	_enemy.global_position = site.global_position + Vector2(500, 0)
	await look_at_place(site.global_position)
	var goal: Array[Vector2i] = []
	var note: Callable = func(tile: Vector2i) -> void: goal.append(tile)
	_selection.move_command.connect(note)
	_ready_men()
	tap_at(screen_of(site.global_position))
	# At the nearest zoom they stand outside the picture, and leave the hand.
	expect(goal == [site.tile_position] and (_same() if zoom < 2.0 else _selection.selected.is_empty()), "zoom %s: a tap on the site sends the army to %s" % [zoom, goal])
	_selection.move_command.disconnect(note)
	_selection.deselect_all()
	await wait(0.8)
	tap_at(screen_of(site.global_position))
	expect(_selection.selected == [scout], "zoom %s: with nobody picked the Scout on the site is not found" % zoom)
	remove([scout])


## The outline of a man behind a building or a tree can be touched.
func _test_man_behind_a_wall() -> void:
	var overlay: Node = map.get_node("UnitOcclusionOverlay")
	overlay.allow_headless_fixture = true
	overlay.set_process(false)
	var worker: UnitBase = own_villagers()[0]
	var tree: Node2D = null
	for node: ResourceNode in map.resource_nodes.values():
		if node.resource_type == "wood" and (tree == null or node.global_position.distance_to(tc.global_position) < tree.global_position.distance_to(tc.global_position)):
			tree = node
	for behind: String in ["Town Center", "tree"]:
		worker.global_position = tc.get("_sprite").global_position + Vector2(0, -8) if behind == "Town Center" else tree.global_position + Vector2(0, -5)
		await look_at_place(worker.global_position)
		overlay._process(0.11)
		_selection.deselect_all()
		tap_at(screen_of(_opaque(worker.get("_sprite"), Vector2(0.12, 0.35))))
		expect(_selection.selected == [worker], "the Villager behind the %s is not found, but %s" % [behind, _selection.selected])
	_enemy.global_position = tc.get("_sprite").global_position + Vector2(0, -8)
	worker.global_position = tc.global_position + Vector2(300, 0)
	await look_at_place(_enemy.global_position)
	overlay._process(0.11)
	_ready_men()
	tap_at(screen_of(_opaque(_enemy.get("_sprite"), Vector2(0.12, 0.35))))
	expect(_attacks == [_enemy], "an enemy seen behind the Town Center is not attacked")


## March, pan, march again: the pan keeps the pick and the first order.
func _test_pan_between_orders() -> void:
	_men[0].global_position = tc.global_position + Vector2(60, 110)
	_enemy.global_position = _men[0].global_position + Vector2(-300, 0)
	await look_at_place(tc.global_position)
	var spot: Vector2 = open_ground()
	_ready_men()
	tap_at(spot)
	var goal: Vector2 = _men[0].move_target
	var from: Vector2 = map.camera.position
	await drag(spot, spot + Vector2(-60, 0))
	touch(0, spot + Vector2(-60, 0), false)
	expect(map.camera.position != from and _same() and _men[0].move_target == goal and _marches == 1, "a pan changed the pick or the order")
	await frames(2)
	spot = open_ground() + Vector2(0, 40)
	tap_at(spot)
	expect(_marches == 2 and _men[0].move_target != goal, "a tap right after a pan gave no new order")
	_enemy.global_position = map.sacred_site.global_position + Vector2(500, 0)


## A tree or a building site under the finger is ground for soldiers.
func _test_soldiers_do_no_work() -> void:
	var site: BuildingBase = main._spawn_building(B.HOUSE, 0, map.world_to_tile(world_of(open_ground())))
	site.start_construction()
	site.set_process(false)
	var tree: ResourceNode = null
	for node: ResourceNode in map.resource_nodes.values():
		if node.resource_type == "wood" and (tree == null or node.global_position.distance_to(tc.global_position) < tree.global_position.distance_to(tc.global_position)):
			tree = node
	var gathers: Array[int] = [0]
	_selection.gather_command.connect(func(_node: Node2D) -> void: gathers[0] += 1)
	_selection.build_command.connect(func(_building: Node2D) -> void: gathers[0] += 1)
	for target: Node2D in [site, tree]:
		# In view: only soldiers on the screen take the own building site for ground.
		_men[0].global_position = target.global_position + Vector2(0, 90)
		await look_at_place(target.global_position)
		_ready_men()
		tap_at(screen_of(target.global_position))
		expect(_marches == 1 and gathers[0] == 0 and _men[0].attack_move, "soldiers sent to %s work there" % target.name)
	expect(site.state == BuildingBase.State.CONSTRUCTING and site.build_progress == 0.0, "soldiers worked on the building site")
	main._player_buildings[0].erase(site)
	site.free()


## With nobody picked it is told about; its owner's orders are never offered.
func _test_enemy_building() -> void:
	var theirs: BuildingBase = main._player_buildings[1][0]
	theirs.get_production_queue().enqueue_unit(T.VILLAGER)
	_selection.deselect_all()
	await look_at_place(theirs.global_position)
	var food: int = ResourceManager.get_resource(0, "food")
	tap_at(screen_of(theirs.global_position + Vector2(0, -20)))
	main.deck_orders.refresh()
	await frames(2)
	expect(_selection.selected.is_empty() and line().begins_with("Enemy Town Center."), "a tap on the enemy's Town Center: %s '%s'" % [_selection.selected, line()])
	for row: Dictionary in deck.describe():
		expect(not str(row["id"]).begins_with("building:"), "the enemy's building offers %s" % row["id"])
	expect(theirs.get_production_queue().queue.size() == 1 and ResourceManager.get_resource(0, "food") == food, "a look at an enemy building changed a queue or a bank")
	_ready_men()
	tap_at(screen_of(theirs.global_position + Vector2(0, -20)))
	expect(_attacks == [theirs], "soldiers do not attack the building under the finger")


# --- Helpers ---

func _ready_men() -> void:
	_selection.select_many(_men)
	_attacks.clear()
	_marches = 0


func _same() -> bool:
	return _selection.selected == _men


## Where the rider is drawn but his body is not: the horse's tail or head.
func _flank() -> Vector2:
	var sprite: Sprite2D = _enemy.get_node("UnitSprite")
	var ink: Rect2 = KingdomArt.ink_rect(sprite.texture)
	ink.position += sprite.get_rect().position
	for x: int in 25:
		for side: float in [-1.0, 1.0]:
			for y: int in range(20, 78):
				var local: Vector2 = ink.get_center() + ink.size * Vector2(side * (0.49 - x * 0.01), y * 0.01 - 0.5)
				if sprite.is_pixel_opaque(local) and not _selection._is_touch_on_unit_body(_enemy, sprite.to_global(local)):
					return sprite.to_global(local) - _enemy.global_position
	expect(false, "the rider has no flank")
	return Vector2.ZERO


func _opaque(sprite: Sprite2D, band: Vector2) -> Vector2:
	var ink: Rect2 = KingdomArt.ink_rect(sprite.texture)
	ink.position += sprite.get_rect().position
	for y: int in 12:
		for x: float in [0.5, 0.45, 0.55, 0.35, 0.65]:
			var point: Vector2 = ink.position + ink.size * Vector2(x, lerpf(band.x, band.y, y / 11.0))
			if sprite.is_pixel_opaque(point):
				return sprite.to_global(point)
	expect(false, "nothing is drawn there")
	return sprite.global_position
