extends "res://scripts/ui/hud_hold_control.gd"
## Reuse the HUD's contact ownership, mouse emulation, tap fallback and
## cancellation. Movement claims the portrait instead of opening a hold menu.

const DRAG_SLOP := 16.0
const MIN_MARCH_DISTANCE := 36.0

var _selection: SelectionManager
var _field_hit: Callable
var _hint := Label.new()
var _reticle := Control.new()
var _can_send := false
var _march_plate := KingdomTheme.panel_style(KingdomTheme.INK, KingdomTheme.GOLD, 14)
var _cancel_plate := KingdomTheme.panel_style(KingdomTheme.INK, KingdomTheme.RUST, 14)


func _init(button: Button, selection: SelectionManager, revision: Callable, safe_area: Callable, field_hit: Callable) -> void:
	name = "PortraitAttackDrag"
	_button = button
	_selection = selection
	_context_provider = revision
	_safe_area_provider = safe_area
	_field_hit = field_hit
	hold_enabled = false
	move_tolerance = DRAG_SLOP
	_hint.name = "DragHint"
	_hint.text = "Drag"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	KingdomTheme.apply_eyebrow(_hint)
	_hint.hide()
	_button.add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_hint.offset_top = 28.0
	_hint.offset_bottom = 44.0
	_reticle.name = "MarchPreview"
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.z_index = 200
	_reticle.hide()
	add_child(_reticle)
	_reticle.draw.connect(_draw_preview)


func show_hint(enabled: bool) -> void:
	if _hint.visible == enabled:
		return
	_hint.visible = enabled
	_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if enabled else VERTICAL_ALIGNMENT_CENTER
	_button.add_theme_constant_override("icon_max_width", 28 if enabled else 34)


func _can_admit(point: Vector2) -> bool:
	return super._can_admit(point) and int(_context_provider.call()) >= 0 \
		and is_instance_valid(_selection) and _selection.can_drag_attack_move()


func _context_valid() -> bool:
	return super._context_valid() and is_instance_valid(_selection) and _selection.can_drag_attack_move()


func cancel_gesture(reason: String = "external") -> void:
	_reticle.hide()
	super.cancel_gesture(reason)


func _input(event: InputEvent) -> void:
	if _contact != NO_CONTACT and (event is InputEventGesture or (event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT and event.pressed)):
		cancel_gesture("other pointer gesture")
	super._input(event)


func _handle_motion(point: Vector2) -> void:
	if _canceled:
		return
	_current_position = point
	_max_displacement = maxf(_max_displacement, _press_position.distance_to(point))
	if not _consumed:
		if _max_displacement < move_tolerance:
			return
		_consumed = true
		_reset_native_button()
	if _button.get_global_rect().has_point(point):
		if _reticle.visible:
			cancel_gesture("returned to portrait")
		return
	_reticle.position = point
	_reticle.show()
	_can_send = _valid_destination(point)
	_reticle.queue_redraw()


func _process(delta: float) -> void:
	super._process(delta)
	# A live alert can cover a stationary destination.
	if not _reticle.visible:
		return
	var allowed := _valid_destination(_current_position)
	if allowed != _can_send:
		_can_send = allowed
		_reticle.queue_redraw()


func _valid_destination(point: Vector2) -> bool:
	return _press_position.distance_to(point) >= MIN_MARCH_DISTANCE and bool(_field_hit.call(point))


func _release_contact(point: Vector2, touch: bool) -> void:
	# A touch-derived mouse release can precede the real, canceled touch-up.
	# Only the contact owner reaches this method. Release it before dispatch.
	var send := _reticle.visible and not _canceled and _context_valid() and _target_visible() and _valid_destination(point)
	_reticle.hide()
	super._release_contact(point, touch)
	if send:
		_selection.drag_attack_move_to(point)


func _draw_preview() -> void:
	# Aim at the finger. Flanking marks remain visible around a thumb, and
	# the order count sits above it, or to its side near the upper rail.
	if _can_send:
		_reticle.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.58))
		for width: float in [6.0, 2.5]:
			var ink := KingdomTheme.INK if width > 3.0 else KingdomTheme.GOLD
			_reticle.draw_arc(Vector2.ZERO, 32.0, 0.0, TAU, 64, ink, width, true)
		_reticle.draw_set_transform(Vector2.ZERO)
		for side: float in [-1.0, 1.0]:
			var arrow := PackedVector2Array([Vector2(side * 47, -7), Vector2(side * 39, 0), Vector2(side * 47, 7)])
			_reticle.draw_polyline(arrow, KingdomTheme.INK, 6.0, true)
			_reticle.draw_polyline(arrow, KingdomTheme.GOLD, 2.5, true)
		_reticle.draw_circle(Vector2.ZERO, 5.0, KingdomTheme.INK, true, -1.0, true)
		_reticle.draw_circle(Vector2.ZERO, 3.0, KingdomTheme.PARCHMENT, true, -1.0, true)
	var safe := _get_safe_rect().grow(-4.0)
	var label := "March %d" % _selection.selected.size() if _can_send else "Release to cancel"
	var caption := Vector2(102 if _can_send else 132, 28)
	var origin := _current_position - Vector2(caption.x * 0.5, 66.0)
	if origin.y < safe.position.y:
		origin = _current_position + Vector2(56 if _current_position.x < safe.get_center().x else -56 - caption.x, -14)
	origin = origin.clamp(safe.position, safe.end - caption) - _current_position
	_reticle.draw_style_box(_march_plate if _can_send else _cancel_plate, Rect2(origin, caption))
	var inset := 0.0
	if _can_send:
		_reticle.draw_texture_rect(CommandIcons.get_icon("attack"), Rect2(origin + Vector2(8, 5), Vector2(18, 18)), false, KingdomTheme.GOLD)
		inset = 20.0
	_reticle.draw_string(KingdomTheme.FONT_MEDIUM, origin + Vector2(inset, 19), label, HORIZONTAL_ALIGNMENT_CENTER, caption.x - inset, 15, KingdomTheme.PARCHMENT)
