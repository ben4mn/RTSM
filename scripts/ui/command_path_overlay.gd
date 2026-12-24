extends Node2D
## The way of one villager or Scout you sent by hand, for a moment, and the
## numbered points of a route. A group shows no lines: the ring where you
## tapped is its mark (VFX.OrderMarker, OrderMarks).

const MAX_ROUTE_GROUPS: int = 3
const PREVIEW_SECONDS: float = 1.4
const FADE_SECONDS: float = 0.6
const FORMATION_GOAL_RADIUS: float = 96.0
const MOVE_COLOR := Color("8cdecf")
const WORK_COLOR := Color("f1d18a")

## The order whose line is showing: {"unit": id, "goal": Vector2, "started": seconds}.
var _shown_order: Dictionary = {}

@onready var selection_manager: SelectionManager = get_parent().get_node("SelectionManager") as SelectionManager


func _process(_delta: float) -> void:
	if not selection_manager.selected.is_empty():
		queue_redraw()


func _ready() -> void:
	selection_manager.selection_changed.connect(func(selection: Array[Node2D]) -> void:
		_update_formation_marks(selection)
		_shown_order.clear()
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


## {"points", "work", "opacity"} in world space, or empty.
func get_display_route() -> Dictionary:
	if selection_manager.selected.size() != 1 or not is_instance_valid(selection_manager.selected[0]):
		return {}
	var unit := selection_manager.selected[0] as UnitBase
	if unit == null or unit.player_owner != 0 or not unit.is_visible_in_tree() \
			or unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT]:
		return {}
	if unit.current_state in [UnitBase.State.IDLE, UnitBase.State.DEAD] or unit.path_index >= unit.path.size():
		return {}
	# A new path to the same goal does not start the line again.
	var now: float = Time.get_ticks_msec() / 1000.0
	var same: bool = _shown_order.get("unit") == unit.get_instance_id() and _shown_order["goal"] == unit.move_target
	var elapsed: float = now - float(_shown_order["started"]) if same else 0.0
	if elapsed >= PREVIEW_SECONDS + FADE_SECONDS:
		return {}
	var points: PackedVector2Array = unit.get_remaining_navigation_path()
	if points.size() < 2:
		return {}
	if not same:
		_shown_order = {"unit": unit.get_instance_id(), "goal": unit.move_target, "started": now}
	# Start at the drawn figure, not the next 20 Hz simulation step.
	points[0] = unit.get_visual_position()
	var work: bool = unit is Villager and (unit as Villager).get_work_status() not in ["Idle", "Moving"]
	return {"points": points, "work": work, "opacity": clampf((PREVIEW_SECONDS + FADE_SECONDS - elapsed) / FADE_SECONDS, 0.0, 1.0)}


func _draw() -> void:
	if selection_manager == null:
		return
	var zoom: float = maxf(0.1, get_canvas_transform().x.length())
	_draw_queued_destinations(zoom)
	var route: Dictionary = get_display_route()
	if not route.is_empty():
		draw_polyline(global_transform.affine_inverse() * (route["points"] as PackedVector2Array),
			Color(WORK_COLOR if route["work"] else MOVE_COLOR, 0.55 * route["opacity"]), 1.25 / zoom, true)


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
