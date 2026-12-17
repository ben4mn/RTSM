class_name PlacementGhostCard
extends Control
## Build and Cancel stay on a safe edge while a touch preview moves.
## The optional +1 offer alone follows the new foundation.

signal confirm_requested()
signal cancel_requested()
signal repeat_requested(building_type: int, anchor: Node2D)

const BUILD_MENU := preload("res://scripts/ui/build_menu.gd")
const BUILD_WIDTH: float = 132.0
const BUTTON_HEIGHT: float = 48.0
const CANCEL_SIZE: float = 48.0
## Cancel sits beside Build, so keep a clear thumb gap between them.
const GAP: float = 16.0
const GHOST_GAP: float = 10.0
const EDGE_MARGIN: float = 8.0
const REPEAT_SECONDS: float = 6.0
## Buildings people usually place several of in a row.
const REPEATABLE: Array[int] = [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.WATCH_TOWER]

var _hud: Node = null
var _placement: BuildingPlacement = null
var _dock: PanelContainer
var _dock_style := KingdomTheme.panel_style()
var _repeat_style := StyleBoxEmpty.new()
var build_button: Button = null
var cancel_button: Button = null
var _uses_touch: bool = true
var _valid: bool = false
var _reason: String = ""
var _building_type: int = -1
var _build_held: bool = false
var _pressed_site := Vector2.INF
## Post-placement "+1" state.
var _repeat_type: int = -1
var _repeat_anchor: WeakRef = null
var _repeat_until_msec: int = 0


func _init(hud: Node = null) -> void:
	_hud = hud


func _ready() -> void:
	name = "PlacementGhostCard"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dock = PanelContainer.new()
	_dock.name = "PlacementActions"
	# A miss between the two buttons must never go through to the world.
	_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dock)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", int(GAP))
	_dock.add_child(row)
	build_button = Button.new()
	build_button.name = "GhostBuildButton"
	build_button.focus_mode = Control.FOCUS_NONE
	build_button.custom_minimum_size = Vector2(112.0, BUTTON_HEIGHT)
	build_button.add_theme_font_size_override("font_size", 16)
	build_button.button_down.connect(_on_build_down)
	build_button.button_up.connect(_on_build_up)
	build_button.gui_input.connect(_on_build_input)
	build_button.pressed.connect(_on_build_pressed)
	cancel_button = Button.new()
	cancel_button.name = "GhostCancelButton"
	cancel_button.focus_mode = Control.FOCUS_NONE
	cancel_button.custom_minimum_size = Vector2(CANCEL_SIZE, CANCEL_SIZE)
	cancel_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	KingdomTheme.apply_secondary(cancel_button)
	CommandIcons.apply(cancel_button, "close", "Cancel placement [Esc]")
	cancel_button.pressed.connect(_on_cancel_pressed)
	# Keep the paid target inward, away from the minimap that returns
	# immediately after purchase. A repeated tap should not move the camera.
	row.add_child(cancel_button)
	row.add_child(build_button)
	_dock.visible = false
	set_process(true)


func set_placement_source(placement: BuildingPlacement) -> void:
	if is_instance_valid(_placement):
		_placement.preview_changed.disconnect(_invalidate_build_site.unbind(2))
	_placement = placement
	_invalidate_build_site()
	if _placement != null:
		# A move or restart can return to the same valid tile between frames.
		_placement.preview_changed.connect(_invalidate_build_site.unbind(2))


## Placement started or ended. `building_type` < 0 ends it.
func set_placement(building_type: int) -> void:
	_building_type = building_type
	_pressed_site = Vector2.INF
	if building_type >= 0:
		if _dock != null:
			_dock.hide()
		_clear_repeat()
	_refresh_build_button()
	_update_layout()


func set_input_mode(uses_touch: bool) -> void:
	_uses_touch = uses_touch
	_update_layout()


func set_preview(valid: bool, reason: String) -> void:
	if valid == _valid and reason == _reason:
		return
	_valid = valid
	if not valid:
		_pressed_site = Vector2.INF
	_reason = reason
	_refresh_build_button()


func is_build_visible() -> bool:
	return _dock != null and _dock.visible and _building_type >= 0


func is_cancel_visible() -> bool:
	return is_build_visible() and cancel_button.visible


func is_repeat_visible() -> bool:
	return _dock != null and _dock.visible and _repeat_type >= 0


## Offer "+1 <building>" on a foundation the player just placed.
func offer_repeat(building_type: int, anchor: Node2D) -> void:
	if building_type not in REPEATABLE or not is_instance_valid(anchor):
		return
	_repeat_type = building_type
	_repeat_anchor = weakref(anchor)
	_repeat_until_msec = Time.get_ticks_msec() + int(REPEAT_SECONDS * 1000.0)
	_refresh_build_button()
	_update_layout()


func dismiss_repeat() -> void:
	if _repeat_type < 0:
		return
	_clear_repeat()
	_refresh_build_button()
	_update_layout()


func _clear_repeat() -> void:
	_repeat_type = -1
	_repeat_anchor = null


func _refresh_build_button() -> void:
	if build_button == null:
		return
	if _building_type >= 0:
		var cost: Dictionary = BuildingData.get_building_cost(_building_type, 0)
		var name_text: String = BuildingData.get_building_name(_building_type)
		_style(_valid)
		_dock.add_theme_stylebox_override("panel", _dock_style)
		# Repeat the card name where the player spends. A French Farm and a
		# House both say 40W. Reserve both lines through obstacles and shortages.
		var price := _cost_text(cost)
		var caption := "Build %s\n%s" % [BUILD_MENU.tile_caption(name_text), price]
		CommandIcons.apply(build_button, "check", "Build %s here (%s)" % [name_text, price], caption)
		build_button.custom_minimum_size = Vector2(BUILD_WIDTH, BUTTON_HEIGHT).max(build_button.get_minimum_size())
		if not _valid and _placement != null and _placement.is_valid_placement and not _placement.budget_shortfall.is_empty():
			var missing := ResourceManager.get_missing_resources(0, cost)
			CommandIcons.apply(build_button, "", "%s. %s. Keep this site or cancel." % [name_text, _reason], "Need " + _cost_text(missing))
		elif not _valid:
			var why: String = _reason if not _reason.is_empty() else "Choose clear ground"
			CommandIcons.apply(build_button, "", "%s cannot go here: %s. Drag it or tap clear ground." % [name_text, why], _short_reason(why))
		cancel_button.tooltip_text = "Cancel %s" % name_text
		cancel_button.accessibility_name = cancel_button.tooltip_text
	elif _repeat_type >= 0:
		_dock.add_theme_stylebox_override("panel", _repeat_style)
		build_button.custom_minimum_size = Vector2(112.0, BUTTON_HEIGHT)
		var repeat_name: String = BuildingData.get_building_name(_repeat_type)
		var affordable: bool = ResourceManager.can_afford(0, BuildingData.get_building_cost(_repeat_type, 0))
		_style(false)
		CommandIcons.apply(build_button, "repeat", "Place another %s next to this one" % repeat_name, "+1 %s" % repeat_name)
		build_button.disabled = not affordable
		cancel_button.visible = false
		return
	build_button.disabled = false


func _style(primary: bool) -> void:
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		build_button.remove_theme_color_override(state)
	if primary:
		KingdomTheme.apply_primary(build_button)
	else:
		KingdomTheme.apply_secondary(build_button)


func _cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: String in ["food", "wood", "gold"]:
		var amount: int = int(cost.get(key, 0))
		if amount > 0:
			parts.append("%d%s" % [amount, key.substr(0, 1).to_upper()])
	return " ".join(parts)


func _short_reason(reason: String) -> String:
	# The button is a thumb target, not a paragraph.
	match reason:
		BuildingPlacement.CLEARANCE_INVALID_REASON:
			return "Keep a gap"
		BuildingPlacement.FOG_INVALID_REASON:
			return "Not in sight"
		BuildingPlacement.SHORE_INVALID_REASON:
			return "Near shore"
		BuildingPlacement.GENERIC_INVALID_REASON:
			return "Blocked"
		"Animal in the way":
			return "Animal nearby"
		"Overlaps building", "Blocked terrain":
			return "Blocked"
	if reason.begins_with("Limit reached"):
		return "Limit reached"
	return reason if reason.length() <= 14 else "Choose a site"


func _invalidate_build_site() -> void:
	_pressed_site = Vector2.INF


func _on_build_down() -> void:
	_build_held = true
	_pressed_site = _placement.ghost_position if _building_type >= 0 and _valid and _placement.can_confirm_preview() else Vector2.INF


func _on_build_input(event: InputEvent) -> void:
	# A canceled touch can still produce an emulated mouse release.
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.canceled:
		_invalidate_build_site()


func _on_build_up() -> void:
	_build_held = false


func _on_build_pressed() -> void:
	if _building_type >= 0:
		if not _placement.active or _placement.current_building_type != _building_type:
			return
		# A standalone activation uses the current preview. A held button
		# must still refer to the valid site shown when contact began.
		if not _valid or not _placement.can_confirm_preview():
			_placement.explain_invalid_preview()
		elif not _build_held or _pressed_site == _placement.ghost_position:
			confirm_requested.emit()
		return
	if _repeat_type >= 0:
		var anchor: Node2D = _repeat_anchor.get_ref() as Node2D if _repeat_anchor != null else null
		var building_type: int = _repeat_type
		_clear_repeat()
		_dock.visible = false
		repeat_requested.emit(building_type, anchor)


func _on_cancel_pressed() -> void:
	cancel_requested.emit()


func _process(_delta: float) -> void:
	# The ghost is the source of truth; the card only mirrors it.
	var placing: bool = _placement != null and is_instance_valid(_placement) and _placement.active
	var building_type: int = _placement.current_building_type if placing else -1
	if building_type != _building_type:
		set_placement(building_type)
	if placing:
		_uses_touch = _placement.uses_touch_input()
		set_preview(_placement.can_confirm_preview(), _placement.get_preview_hint())
	if _repeat_type >= 0:
		var anchor: Node2D = _repeat_anchor.get_ref() as Node2D if _repeat_anchor != null else null
		if Time.get_ticks_msec() > _repeat_until_msec or anchor == null or not anchor.is_inside_tree():
			dismiss_repeat()
			return
		var affordable: bool = ResourceManager.can_afford(0, BuildingData.get_building_cost(_repeat_type, 0))
		if build_button.disabled == affordable:
			build_button.disabled = not affordable
	_update_layout()


func _update_layout() -> void:
	if _dock == null:
		return
	var placing := _building_type >= 0 and _uses_touch and is_instance_valid(_placement) and _placement.active
	if not placing and _repeat_type < 0:
		_dock.hide()
		return
	# A mouse placement can switch to touch with its bottom Cancel still
	# visible. On entry, ask the HUD before exposing our own copy.
	if placing and not _dock.visible:
		cancel_button.visible = not (_hud != null and _hud.has_method("is_placement_cancel_visible") and _hud.call("is_placement_cancel_visible"))
	# Camera easing must not pull a held +1 out from under the finger.
	if _dock.visible and (build_button.is_pressed() or cancel_button.is_pressed()):
		return
	_dock.show()
	_dock.reset_size()
	var slot := _choose_position(_dock.size)
	if not slot.is_finite():
		_dock.hide()
		return
	_dock.position = slot
	# Panning or dragging behind the controls must never chase the finger
	# with a paid action. Let the preview show through instead.
	_dock.modulate.a = 0.65 if placing and _dock.get_global_rect().intersects(_placement.get_ghost_screen_rect()) else 1.0


func _foundation_screen_rect(anchor: Node2D) -> Rect2:
	var building := anchor as BuildingBase
	var map: Node = _placement.get_parent() if _placement != null and is_instance_valid(_placement) else null
	if building == null or map == null or not map.has_method("tile_to_world"):
		return Rect2()
	var canvas: Transform2D = anchor.get_canvas_transform()
	var origin: Vector2i = map.call("world_to_tile", anchor.global_position)
	var center: Vector2 = map.call("tile_to_world", origin)
	var axis_x: Vector2 = (map.call("tile_to_world", origin + Vector2i(1, 0)) as Vector2) - center
	var axis_y: Vector2 = (map.call("tile_to_world", origin + Vector2i(0, 1)) as Vector2) - center
	var first: Vector2 = center - (axis_x + axis_y) * 0.5
	var rect := Rect2(canvas * first, Vector2.ZERO)
	for point: Vector2 in [first + axis_x * building.footprint.x, first + axis_x * building.footprint.x + axis_y * building.footprint.y, first + axis_y * building.footprint.y]:
		rect = rect.expand(canvas * point)
	return rect


func _choose_position(row_size: Vector2) -> Vector2:
	var safe: Rect2 = get_viewport_rect()
	var obstacles: Array[Rect2] = []
	if _hud != null:
		if _building_type >= 0 and _hud.has_method("get_placement_card_safe_rect"):
			safe = _hud.call("get_placement_card_safe_rect")
		elif _hud.has_method("get_hold_safe_rect"):
			safe = _hud.call("get_hold_safe_rect")
		if _hud.has_method("get_world_occlusion_rects"):
			for rect: Rect2 in _hud.call("get_world_occlusion_rects"):
				obstacles.append(rect)
	safe = safe.grow(-EDGE_MARGIN)
	if _building_type >= 0:
		# The lower right is reserved for the dimmed strategy rail. Work
		# upwards along each edge if another HUD surface occupies the corner.
		for x: float in [safe.position.x, safe.end.x - row_size.x]:
			var corner := Vector2(x, safe.end.y - row_size.y)
			while safe.encloses(Rect2(corner, row_size)):
				var obstacle := _first_overlap(Rect2(corner, row_size), obstacles)
				if not obstacle.has_area():
					return corner
				corner.y = obstacle.position.y - EDGE_MARGIN - row_size.y
		return Vector2.INF

	var anchor: Node2D = _repeat_anchor.get_ref() as Node2D if _repeat_anchor != null else null
	var footprint_rect := _foundation_screen_rect(anchor)
	if not footprint_rect.has_area():
		return Vector2.INF
	var center_x: float = footprint_rect.get_center().x - row_size.x * 0.5
	# The walls rise about two footprint-heights above the ground.
	var roof: float = footprint_rect.position.y - footprint_rect.size.y * 2.0
	var candidates: Array[Vector2] = [
		Vector2(center_x, footprint_rect.end.y + GHOST_GAP),
		Vector2(center_x, roof - GHOST_GAP - row_size.y - 18.0),
		Vector2(footprint_rect.end.x + GHOST_GAP, footprint_rect.get_center().y - row_size.y * 0.5),
		Vector2(footprint_rect.position.x - GHOST_GAP - row_size.x, footprint_rect.get_center().y - row_size.y * 0.5),
	]
	# A remotely ordered Farm or House can be well outside the camera.
	# Try its nearest screen edge too, subject to the same HUD exclusions.
	for index: int in candidates.size():
		candidates.append(candidates[index].clamp(safe.position, safe.end - row_size))
	for candidate: Vector2 in candidates:
		var rect := Rect2(candidate, row_size)
		if safe.encloses(rect) and not _first_overlap(rect, obstacles).has_area():
			return candidate
	return Vector2.INF


func _first_overlap(rect: Rect2, obstacles: Array[Rect2]) -> Rect2:
	for obstacle: Rect2 in obstacles:
		if obstacle.has_area() and obstacle.intersects(rect.grow(2.0)):
			return obstacle
	return Rect2()


func get_build_button_rect() -> Rect2:
	return build_button.get_global_rect() if build_button != null and _dock.visible else Rect2()


func get_cancel_button_rect() -> Rect2:
	return cancel_button.get_global_rect() if cancel_button != null and _dock.visible and cancel_button.visible else Rect2()
