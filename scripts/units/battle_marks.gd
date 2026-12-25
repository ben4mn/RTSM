class_name BattleMarks
extends Node2D
## What the player needs to see of a fight and cannot read off the men: whom he
## told them to attack, how far the arrows of the other side reach, and one
## health bar where several would lie on top of each other. Presentation only.

const LOOK_SECONDS := 0.2
## So near the edge of their reach a man of yours should know about arrows.
const COMES_NEAR := 110.0
## Between two targets nobody holds the order for a moment.
const LOST_SECONDS := 1.0
const GIVEN := Color("ff7a52")
const ARROWS := Color(1.0, 0.65, 0.5, 0.55)
const DASHES := 40
const DASH_STEPS := 4
## Across a dash: how far from its middle line, and how much of the color is there.
const DASH_BANDS: Array[Vector2] = [Vector2(-2.05, 0.0), Vector2(-0.8, 1.0), Vector2(0.8, 1.0), Vector2(2.05, 0.0)]
const POINTER := 9.0
## Two bars may come this near before one of them goes, in world units.
const BAR_ROOM := Vector2(1.0, 2.0)

## One target the player gave: `target` id, `men` ids, `later` while it waits
## behind another order, `held` when somebody last had it (match time).
class Given:
	var target: int
	var men: Array[int] = []
	var later: bool = false
	var held: float = 0.0


var main: Node2D
## Places and reach of what shoots and is known to the player: [Vector2, float].
var arrows: Array[Array] = []
var _given: Array[Given] = []
var _look_left: float = 0.0
## Under the men, unlike the mark itself.
var _ground := Node2D.new()


static func install(target_main: Node2D) -> BattleMarks:
	var marks := BattleMarks.new()
	marks.name = "BattleMarks"
	marks.main = target_main
	target_main.game_map.add_child(marks)
	return marks


func _init() -> void:
	z_index = 78


func _ready() -> void:
	_ground.name = "Arrows"
	_ground.z_as_relative = false
	_ground.z_index = UnitBase.GROUND_MARK_Z
	_ground.draw.connect(_draw_arrows)
	add_child(_ground)
	main.game_map.selection_mgr.order_given.connect(note_order)
	main.game_map.selection_mgr.selection_changed.connect(func(_selected: Array[Node2D]) -> void: _look_left = 0.0)


func note_order(order: TapRules.Order, target: Node2D) -> void:
	var men: Array[int] = []
	for entry: Variant in main.game_map.selection_mgr.selected:
		if _is_soldier(entry):
			men.append(entry.get_instance_id())
	if men.is_empty() or order == TapRules.Order.NONE:
		return
	var enemy: Node2D = target if is_instance_valid(target) and (target is UnitBase or target is BuildingBase) and target.player_owner != 0 else null
	# Siege never goes for a man (UnitBattleSense.send_at): its building wears the mark.
	if enemy is UnitBase and men.all(func(id: int) -> bool: return (instance_from_id(id) as UnitBase).unit_type == UnitData.UnitType.SIEGE):
		enemy = UnitBattleSense.building_beside(enemy, instance_from_id(men[0]))
	if order == TapRules.Order.MARCH and enemy == null and main.game_map.selection_mgr.seen_name != "":
		enemy = _aimed_at(men)
	if order != TapRules.Order.NEXT:
		_take_off(men, false)
	if enemy == null or order not in [TapRules.Order.ATTACK, TapRules.Order.MARCH, TapRules.Order.NEXT]:
		_look()
		return
	var given := Given.new()
	given.target = enemy.get_instance_id()
	given.men = men
	given.later = order == TapRules.Order.NEXT
	given.held = GameManager.game_time
	_given.append(given)
	_look()


## The enemies who wear the mark now.
func given_targets() -> Array[Node2D]:
	var found: Array[Node2D] = []
	for given: Given in _given:
		var target: Node2D = _target_of(given)
		if target != null and not given.later and target not in found:
			found.append(target)
	return found


func _process(delta: float) -> void:
	_look_left -= delta / maxf(0.01, Engine.time_scale)
	if _look_left <= 0.0:
		_look()
	if not _given.is_empty():
		queue_redraw()


func _look() -> void:
	_look_left = LOOK_SECONDS
	var before: Array[Node2D] = given_targets()
	_follow_orders()
	var now: Array[Node2D] = given_targets()
	for target: Node2D in before:
		if target not in now:
			target.is_given_target = false
	for target: Node2D in now:
		target.is_given_target = true
	if not before.is_empty() or not now.is_empty():
		queue_redraw()
	var view: Rect2 = get_canvas_transform().affine_inverse() * get_viewport_rect()
	_look_for_arrows(view)
	_clear_bars(view)


# --- The target the player gave ---

func _target_of(given: Given) -> Node2D:
	var target := instance_from_id(given.target) as Node2D
	if target is UnitBase and target.current_state != UnitBase.State.DEAD or target is BuildingBase and target.state != BuildingBase.State.DESTROYED:
		return target
	return null


func _follow_orders() -> void:
	for given: Given in _given.duplicate():
		var target: Node2D = _target_of(given)
		var men: Array[int] = []
		for id: int in given.men:
			var man := instance_from_id(id) as UnitBase
			if man != null and man.current_state != UnitBase.State.DEAD and not man._told_to_run:
				men.append(id)
		given.men = men
		if target == null or men.is_empty() or target.player_owner == 0:
			_given.erase(given)
			continue
		if given.later:
			if not men.any(func(id: int) -> bool: return _waits_for(instance_from_id(id), given.target)) and GameManager.game_time - given.held > LOST_SECONDS:
				_take_off(men, true, given)
				given.later = false
				given.held = GameManager.game_time
		elif NetworkSession.is_client() or men.any(func(id: int) -> bool: return _has_order(instance_from_id(id), target)):
			# Online the server alone knows whether they still have it.
			given.held = GameManager.game_time
		elif GameManager.game_time - given.held > LOST_SECONDS:
			_given.erase(given)


## These men have another order now.
func _take_off(men: Array[int], keep_later: bool, but: Given = null) -> void:
	for given: Given in _given.duplicate():
		if given == but or (keep_later and given.later):
			continue
		given.men = given.men.filter(func(id: int) -> bool: return id not in men)
		if given.men.is_empty():
			var target: Node2D = _target_of(given)
			_given.erase(given)
			queue_redraw()  # With the last of them nobody else would wipe the mark.
			if target != null and target not in given_targets():
				target.is_given_target = false


static func _waits_for(man: UnitBase, target: int) -> bool:
	return man.queued_orders.any(func(order: Dictionary) -> bool: return order.get("target_id", 0) == target)


static func _has_order(man: UnitBase, target: Node2D) -> bool:
	var waiting: Variant = man._suspended_building_target.get_ref() if man._suspended_building_target != null else null
	return man.attack_target == target or man.attack_building_target == target or waiting == target \
		or (man._ordered_id == target.get_instance_id() and man._ordered_place.is_finite()) or _waits_for(man, target.get_instance_id())


## The remembered building they march on: see UnitBattleSense.aim.
static func _aimed_at(men: Array[int]) -> Node2D:
	for id: int in men:
		var man := instance_from_id(id) as UnitBase
		if man._ordered_place.is_finite():
			return instance_from_id(man._ordered_id) as BuildingBase
	return null


static func _is_soldier(entry: Variant) -> bool:
	return is_instance_valid(entry) and entry is UnitBase and entry.player_owner == 0 and entry.damage > 0.0 and entry.unit_type != UnitData.UnitType.VILLAGER


func _draw() -> void:
	var pixel: float = 1.0 / maxf(0.1, get_canvas_transform().get_scale().x)
	for target: Node2D in given_targets():
		if not main.game_map.is_entity_visible_to_player(target, 0):
			continue
		var foot: Vector2 = Garrison.footprint_center(target) if target is BuildingBase else target.get_visual_position()
		if target is UnitBase:
			draw_set_transform(to_local(foot), 0.0, Vector2(1.0, 0.5))
			var radius: float = target.get_visual_radius() + 5.0
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, Color(KingdomTheme.INK, 0.7), 5.0 * pixel, true)
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, GIVEN, 2.5 * pixel, true)
		# A ring round a building would be taken for the reach of its arrows.
		draw_set_transform(to_local(foot + Vector2(0.0, target.bar_top() - 3.0)), 0.0, Vector2.ONE * pixel * (1.0 if target is UnitBase else 1.6))
		var tip := PackedVector2Array([Vector2.ZERO, Vector2(-POINTER, -POINTER), Vector2(POINTER, -POINTER)])
		draw_colored_polygon(tip, GIVEN)
		draw_polyline(PackedVector2Array([tip[0], tip[1], tip[2], tip[0]]), KingdomTheme.INK, 1.5, true)
	draw_set_transform(Vector2.ZERO)


# --- Arrows ---

## While soldiers are picked all of them: then the ground matters. Else those that one
## of yours comes near, for whoever is sent leaves the hand (raider 5:20).
func _look_for_arrows(view: Rect2) -> void:
	var found: Array[Array] = []
	var picked: bool = main.game_map.selection_mgr.selected.any(_is_soldier)
	var men: Array = main._player_units[0].filter(_is_soldier)
	for shooter: Vector3 in WayOut.known_shooters(main.game_map, 0) if picked or not men.is_empty() else []:
		var place := Vector2(shooter.x, shooter.y)
		if picked or men.any(func(man: UnitBase) -> bool: return man.global_position.distance_to(place) <= shooter.z + COMES_NEAR):
			_add_arrows(found, place, shooter.z, view)
	if found != arrows:
		arrows = found
		_ground.queue_redraw()


static func _add_arrows(found: Array[Array], place: Vector2, reach: float, view: Rect2) -> void:
	if place.clamp(view.position, view.end).distance_to(place) <= reach:
		found.append([place, reach])


## All rings in one piece. The phone pays for every piece it is given, and forty
## arcs with soft edges were a hundred and twenty of them for each ring.
func _draw_arrows() -> void:
	if arrows.is_empty():
		return
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var corners := PackedInt32Array()
	for ring: Array in arrows:
		_add_ring(points, colors, corners, to_local(ring[0]), ring[1])
	RenderingServer.canvas_item_add_triangle_array(_ground.get_canvas_item(), corners, points, colors)


static func _add_ring(points: PackedVector2Array, colors: PackedColorArray, corners: PackedInt32Array, center: Vector2, radius: float) -> void:
	var bands: int = DASH_BANDS.size()
	for dash: int in DASHES:
		for step: int in DASH_STEPS + 1:
			var way := Vector2.from_angle((dash + 0.62 * step / DASH_STEPS) * TAU / DASHES)
			for band: int in bands:
				var corner: int = points.size()
				points.append(center + way * (radius + DASH_BANDS[band].x))
				colors.append(Color(ARROWS, ARROWS.a * DASH_BANDS[band].y))
				if step > 0 and band > 0:
					corners.append_array([corner - bands - 1, corner - bands, corner, corner - bands - 1, corner, corner - 1])


# --- Health bars ---

## Of bars that would cover each other the one stays that says most: the target
## the player gave, then a man of yours to be saved, then one that is there
## already, then the worst wound.
func _clear_bars(view: Rect2) -> void:
	var hurt: Array[Array] = []
	for roster: Array in main._player_units:
		for entry: Variant in roster:
			if not is_instance_valid(entry) or not entry is UnitBase or entry._health_bar == null or not entry.wants_health_bar():
				continue
			if not view.has_point(entry.global_position):
				entry.set_bar_covered(false)
				continue
			var rank: float = entry.hp / maxf(1.0, entry.max_hp) + (0.0 if entry.is_bar_covered() else -0.25)
			if entry.is_given_target or entry.is_selected and not entry.in_selected_formation:
				rank -= 10.0
			elif entry.player_owner == 0 and entry.hp <= entry.max_hp * UnitBase.RED_HEALTH_SHARE:
				rank -= 5.0
			hurt.append([rank, entry])
	hurt.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var taken: Array[Rect2] = []
	for row: Array in hurt:
		var man: UnitBase = row[1]
		var bar: Rect2 = man.bar_rect().grow_individual(BAR_ROOM.x, BAR_ROOM.y, BAR_ROOM.x, BAR_ROOM.y)
		var covered: bool = taken.any(func(other: Rect2) -> bool: return other.intersects(bar))
		man.set_bar_covered(covered)
		if not covered:
			taken.append(man.bar_rect())
