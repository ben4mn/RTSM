extends Node2D
## Selected friendly orders: live navigation routes and destination markers.
## A leader represents nearby formation destinations to keep phone views clear.

const MAX_ROUTE_GROUPS: int = 3
const PREVIEW_SECONDS: float = 1.4
const FADE_SECONDS: float = 0.6
const FORMATION_GOAL_RADIUS: float = 96.0
const MOVE_COLOR := Color("8cdecf")
const ATTACK_COLOR := Color("ff9d85")
const WORK_COLOR := Color("f1d18a")
const SELECTION_CUE_INK := Color("293235")
const SELECTION_CUE_BONE := Color("e8e5db")
# Two hollow foot brackets, in screen pixels. Pairs are separate line segments.
const SELECTION_CUE_SEGMENTS: Array[Vector2] = [
	Vector2(-6, -2), Vector2(-6, 4), Vector2(-6, 4), Vector2(-3, 4),
	Vector2(6, -2), Vector2(6, 4), Vector2(6, 4), Vector2(3, 4),
]

# One shared texture for both marks. Cells are in logical screen pixels,
# including transparent gutters. The source texture is twice that size.
const FOOT_CELL := Rect2(0, 0, 20, 16)
const TARGET_CELL := Rect2(20, 0, 30, 20)
const CUE_DENSITY := 2
const FOOT_REGION := Rect2(FOOT_CELL.position * CUE_DENSITY, FOOT_CELL.size * CUE_DENSITY)
const TARGET_REGION := Rect2(TARGET_CELL.position * CUE_DENSITY, TARGET_CELL.size * CUE_DENSITY)
static var _cue_texture: ImageTexture

var _observed_orders: Dictionary = {}

@onready var selection_manager: SelectionManager = get_parent().get_node("SelectionManager") as SelectionManager


## Units the player just ordered without selecting them (workers panel, rally
## births, farm shortcut). Their route previews like a selected unit's once.
var _noted_orders: Dictionary = {}  # instance id -> {"unit": WeakRef, "time": seconds}


func note_ordered(units: Array) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	for node: Variant in units:
		if node is UnitBase and is_instance_valid(node) and (node as UnitBase).player_owner == 0:
			_noted_orders[(node as UnitBase).get_instance_id()] = {"unit": weakref(node), "time": now}
	queue_redraw()


func _process(_delta: float) -> void:
	if _noted_orders.is_empty():
		if not selection_manager.selected.is_empty():
			queue_redraw()
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	for id: Variant in _noted_orders.keys():
		if now - float(_noted_orders[id]["time"]) > PREVIEW_SECONDS + FADE_SECONDS + 1.0 or (_noted_orders[id]["unit"] as WeakRef).get_ref() == null:
			_noted_orders.erase(id)
	# Clear the last preview too if its unselected unit just disappeared.
	queue_redraw()


func _ready() -> void:
	selection_manager.selection_changed.connect(func(selection: Array[Node2D]) -> void:
		_update_formation_marks(selection)
		# Changing or clearing the selection ends every preview, noted ones too.
		_observed_orders.clear()
		_noted_orders.clear()
		queue_redraw())


## The selection manager emits once per replacement or casualty batch.
## Removed units clear their own formation state on deselection.
func _update_formation_marks(selection: Array[Node2D]) -> void:
	var fighters: Array[UnitBase] = []
	for entry: Variant in selection:
		if not is_instance_valid(entry) or not entry is UnitBase:
			continue
		var unit := entry as UnitBase
		if unit.player_owner == 0 and unit.is_selected and unit.unit_type != UnitData.UnitType.VILLAGER and unit.damage > 0.0:
			fighters.append(unit)
	for unit: UnitBase in fighters:
		unit.in_selected_formation = fighters.size() >= 3


## Public for render fixtures and regressions; every route is world-space.
func get_display_routes() -> Array[Dictionary]:
	var routes: Array[Dictionary] = []
	var candidates: Array = selection_manager.selected
	if not _noted_orders.is_empty():
		candidates = candidates.duplicate()
		for entry: Dictionary in _noted_orders.values():
			var noted: Variant = (entry["unit"] as WeakRef).get_ref()
			if noted != null and noted not in candidates:
				candidates.append(noted)
	var now: float = Time.get_ticks_msec() / 1000.0
	for selected_node: Variant in candidates:
		if not is_instance_valid(selected_node) or not (selected_node is UnitBase):
			continue
		var unit := selected_node as UnitBase
		if unit.player_owner != 0 or not unit.is_visible_in_tree():
			continue
		var resuming_attack_move: bool = unit.attack_move and unit.current_state == UnitBase.State.ATTACKING
		if unit.current_state == UnitBase.State.IDLE or unit.current_state == UnitBase.State.DEAD:
			continue
		if not resuming_attack_move and unit.path_index >= unit.path.size():
			continue
		var mode: String = "move"
		if unit.attack_move or unit.current_state == UnitBase.State.ATTACKING:
			mode = "attack"
		elif unit.current_state in [UnitBase.State.GATHERING, UnitBase.State.BUILDING] or (unit is Villager and (unit as Villager).get_work_status() not in ["Idle", "Moving"]):
			mode = "work"
		# Check intent before copying any live waypoints. Repaths and shuttles
		# with unchanged intent must not restart the two-second preview.
		var id: int = unit.get_instance_id()
		var observed: Dictionary = _observed_orders.get(id, {})
		var same_order: bool = not observed.is_empty() and observed.mode == mode and observed.goal == unit.move_target
		var elapsed: float = now - float(observed.started) if same_order else 0.0
		if elapsed >= PREVIEW_SECONDS + FADE_SECONDS:
			continue
		var points: PackedVector2Array = unit.get_remaining_navigation_path()
		if points.is_empty() and not resuming_attack_move:
			continue
		# Only start the clock when a route or retained attack goal can show.
		if not same_order:
			_observed_orders[id] = {"mode": mode, "goal": unit.move_target, "started": now}
		var opacity: float = clampf((PREVIEW_SECONDS + FADE_SECONDS - elapsed) / FADE_SECONDS, 0.0, 1.0)
		var destination: Vector2 = points[-1] if not points.is_empty() else unit.move_target
		var order_destination: Vector2 = unit.move_target if resuming_attack_move else destination
		var represented: bool = false
		for route: Dictionary in routes:
			if route["mode"] == mode and (route["order_destination"] as Vector2).distance_to(order_destination) <= FORMATION_GOAL_RADIUS:
				represented = true
				break
		if represented:
			continue
		if not points.is_empty():
			# Start at the drawn figure, not the next 20 Hz simulation step.
			points[0] = unit.get_visual_position()
		routes.append({"points": points, "destination": destination, "order_destination": order_destination, "mode": mode, "opacity": opacity})
		if routes.size() >= MAX_ROUTE_GROUPS:
			break
	return routes


## At overview zoom full brackets can cover the next rank. Ease into smaller
## marks as the group grows so a casualty never switches the whole army at once.
static func _foot_scale(count: int, zoom: float) -> float:
	var crowd := smoothstep(2.0, 14.0, float(count))
	var overview := 1.0 - smoothstep(0.50, 0.90, zoom)
	return lerpf(1.0, 0.58, crowd * overview)


## Geometry for render fixtures. The renderer only needs one anchor per unit.
func get_selected_unit_cue_points() -> PackedVector2Array:
	var points := PackedVector2Array()
	var zoom: float = maxf(0.1, get_canvas_transform().x.length())
	var feet := _selected_unit_anchors()
	var scale_per_pixel := _foot_scale(feet.size(), zoom) / zoom
	for anchor: Vector2 in feet:
		for offset: Vector2 in SELECTION_CUE_SEGMENTS:
			points.append(anchor + offset * scale_per_pixel)
	return points


func _selected_unit_anchors() -> PackedVector2Array:
	var points := PackedVector2Array()
	if selection_manager == null or not GameManager.clearer_player_markers:
		return points
	var map: Node2D = selection_manager.game_map
	if not is_instance_valid(map):
		return points
	for entry: Variant in selection_manager.selected:
		if not is_instance_valid(entry) or not entry is UnitBase:
			continue
		var unit := entry as UnitBase
		if unit.player_owner != 0 or not unit.is_selected or unit.is_queued_for_deletion():
			continue
		if unit.current_state == UnitBase.State.DEAD or unit.hp <= 0.0 or not unit.is_visible_in_tree():
			continue
		var tile: Vector2i = map.call("world_to_tile", unit.global_position)
		if not bool(map.call("is_tile_visible_to_player", tile, 0)):
			continue
		points.append(to_local(unit.get_visual_position()))
	return points


## Current visible attack targets, capped like route groups. This is a target
## cue, never a projected path or an enemy-discovery query.
func get_combat_target_cues() -> Array[Vector2]:
	var targets: Array[Vector2] = []
	var seen: Dictionary = {}
	for entry: Node2D in selection_manager.selected:
		if not is_instance_valid(entry) or not entry is UnitBase or entry.player_owner != 0:
			continue
		var unit := entry as UnitBase
		if unit.current_state != UnitBase.State.ATTACKING or not unit.is_visible_in_tree():
			continue
		var target: Node2D = null
		if is_instance_valid(unit.attack_target) and unit._is_valid_target(unit.attack_target):
			target = unit.attack_target
		elif is_instance_valid(unit.attack_building_target) and unit._is_valid_building_target(unit.attack_building_target):
			target = unit.attack_building_target
		if target == null or not target.is_visible_in_tree() or seen.has(target.get_instance_id()):
			continue
		seen[target.get_instance_id()] = true
		targets.append((target as UnitBase).get_visual_position() if target is UnitBase else target.global_position)
		if targets.size() >= MAX_ROUTE_GROUPS:
			break
	return targets


func _draw() -> void:
	if selection_manager == null:
		return
	# Keep strokes and targets readable at both overview and detail zoom.
	var zoom: float = maxf(0.1, get_canvas_transform().x.length())
	_draw_queued_destinations(zoom)
	for route: Dictionary in get_display_routes():
		var world_points: PackedVector2Array = route["points"]
		var points := PackedVector2Array()
		for point: Vector2 in world_points:
			points.append(to_local(point))
		var attack: bool = route["mode"] == "attack"
		var opacity: float = route["opacity"]
		var color: Color = VFX.MARCH_COLOR if attack else (WORK_COLOR if route["mode"] == "work" else MOVE_COLOR)
		color.a = 0.55 * opacity
		# One continuous stroke avoids restarting a dash at every tiny A*
		# segment, which made the same route look jagged at different zooms.
		if points.size() >= 2:
			draw_polyline(points, color, 1.25 / zoom, true)
		var destination := to_local(route["destination"])
		if attack:
			VFX.draw_march_marker(self, destination, 0.75 / zoom, opacity)
		else:
			_draw_destination(destination, color, zoom)
		# Engagement temporarily replaces the live route with a chase. Keep the
		# attack-move goal marked so the player knows where troops will resume.
		if (route["order_destination"] as Vector2).distance_to(route["destination"]) > 8.0:
			VFX.draw_march_marker(self, to_local(route["order_destination"]), 0.75 / zoom, opacity)
		# A direction arrow near the next waypoint distinguishes the start from
		# the destination without covering the selected unit's feet.
		if points.size() < 2:
			continue
		var next: Vector2 = points[1]
		var direction: Vector2 = (next - points[0]).normalized()
		var arrow: Vector2 = points[0].lerp(next, 0.65)
		if points[0].distance_to(next) * zoom > 20.0:
			var side := direction.orthogonal()
			draw_polyline(PackedVector2Array([
				arrow - direction * 5.0 / zoom + side * 4.0 / zoom,
				arrow,
				arrow - direction * 5.0 / zoom - side * 4.0 / zoom,
			]), color, 2.0 / zoom, true)
	# Adjacent texture regions batch together. Only the friendly foot marks
	# compact at overview. Targets keep their full size and original order.
	var targets := get_combat_target_cues()
	var feet := _selected_unit_anchors()
	if feet.is_empty() and targets.is_empty():
		return
	if _cue_texture == null:
		_cue_texture = ImageTexture.create_from_image(_bake_cues())
	var size := TARGET_CELL.size / zoom
	for target: Vector2 in targets:
		draw_texture_rect_region(_cue_texture, Rect2(to_local(target) - size * 0.5, size), TARGET_REGION)
	size = FOOT_CELL.size / zoom * _foot_scale(feet.size(), zoom)
	for foot: Vector2 in feet:
		draw_texture_rect_region(_cue_texture, Rect2(foot - size * 0.5, size), FOOT_REGION)


## Bake at 4x so the original 3 and 1.5 pixel strokes have exact boundaries.
## Downsample once for antialiasing. Transparent texels keep ink RGB so
## filtering at fractional screen positions does not introduce a black halo.
static func _bake_cues() -> Image:
	var size := Vector2i(TARGET_CELL.end) * CUE_DENSITY
	var image := Image.create(size.x * 2, size.y * 2, false, Image.FORMAT_RGBA8)
	image.fill(Color(SELECTION_CUE_INK, 0.0))
	for width: float in [3.0, 1.5]:
		var half := width * 0.5
		var bone := SELECTION_CUE_INK if width == 3.0 else SELECTION_CUE_BONE
		var attack := SELECTION_CUE_INK if width == 3.0 else ATTACK_COLOR
		for i: int in range(0, SELECTION_CUE_SEGMENTS.size(), 2):
			var a := FOOT_CELL.get_center() + SELECTION_CUE_SEGMENTS[i]
			var b := FOOT_CELL.get_center() + SELECTION_CUE_SEGMENTS[i + 1]
			var pad := Vector2(half, 0) if a.x == b.x else Vector2(0, half)
			_fill_stroke(image, a.min(b) - pad, a.max(b) + pad, bone)
		for side: float in [-1.0, 1.0]:
			var center := TARGET_CELL.get_center()
			var x := center.x + side * 11.0
			_fill_stroke(image, Vector2(x - half, center.y - 6 - half), Vector2(x + half, center.y + 4 + half), attack)
			for dy: float in [-6.0, 4.0]:
				var y := center.y + dy
				_fill_stroke(image, Vector2(x, y - half), Vector2(center.x + side * 8, y + half), attack)
	image.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	return image


static func _fill_stroke(image: Image, a: Vector2, b: Vector2, color: Color) -> void:
	var scale := CUE_DENSITY * 2
	image.fill_rect(Rect2i(a * scale, (b - a) * scale).abs(), color)


func get_queued_destination_markers() -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	for entry: Node2D in selection_manager.selected:
		if not is_instance_valid(entry) or not (entry is UnitBase or entry is BuildingBase) or entry.player_owner != 0:
			continue
		var orders: Array[Dictionary] = entry.queued_orders if entry is UnitBase else entry.rally_orders
		if orders.is_empty():
			continue
		var points := PackedVector2Array()
		for order: Dictionary in orders:
			if order.has("position"):
				points.append(order.position)
		if not points.is_empty():
			# Formation members share a route even though their reserved tiles differ.
			# Show one numbered sequence instead of stacking labels on tiny screens.
			var represented: bool = false
			for group: Dictionary in groups:
				var existing: PackedVector2Array = group.points
				if existing.size() != points.size():
					continue
				var same_route: bool = true
				for index: int in points.size():
					if existing[index].distance_to(points[index]) > FORMATION_GOAL_RADIUS:
						same_route = false
						break
				if same_route:
					represented = true
					break
			if represented:
				continue
			var origin: Vector2 = entry.move_target if entry is UnitBase and entry.current_state == UnitBase.State.MOVING else entry.global_position
			groups.append({"origin": origin, "points": points})
		if groups.size() >= MAX_ROUTE_GROUPS:
			break
	return groups


func _draw_queued_destinations(zoom: float) -> void:
	# A queued destination has no accepted navigation route until that leg
	# starts. Number the goals without a misleading line through obstacles.
	var font: Font = ThemeDB.fallback_font
	for group: Dictionary in get_queued_destination_markers():
		var index: int = 0
		for world: Vector2 in group.points:
			index += 1
			var point: Vector2 = to_local(world)
			draw_circle(point, 9.0 / zoom, Color("293235"))
			draw_arc(point, 9.0 / zoom, 0, TAU, 24, MOVE_COLOR, 1.5 / zoom, true)
			draw_set_transform(point, 0.0, Vector2.ONE / zoom)
			draw_string(font, Vector2(-4, 5), str(index), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MOVE_COLOR)
			draw_set_transform(Vector2.ZERO)


func _draw_destination(destination: Vector2, color: Color, zoom: float) -> void:
	draw_circle(destination, 9.0 / zoom, Color(0.04, 0.10, 0.12, color.a * 0.7))
	draw_arc(destination, 7.0 / zoom, 0.0, TAU, 24, color, 2.0 / zoom, true)
	draw_circle(destination, 2.5 / zoom, color)
