class_name OrderMarks
extends Node2D
## Drawn on the map: the line from a dragged group to the finger, and for a
## moment after every order a ring round everyone who got it and round the target.
## It costs nothing while no order is fresh.

const CONFIRM_SECONDS := 0.45
const MARCH := Color("f1d18a")
const ATTACK := Color("f07a5a")
const INSIDE := Color("8cdecf")
const MAX_RINGS := 80
## Wide enough to be seen round a thumb.
const FINGER_RADIUS := 30.0
const PIN_RADIUS := 22.0

var _units: Array[Node2D] = []
var _target: Node2D
var _left: float = 0.0
var _aiming: bool = false
var _finger: Vector2
var _kind: StringName = &""
## The ring under a finger on the minimap, which lies above the map.
var _pin := Control.new()


func _init() -> void:
	name = "OrderMarks"
	z_index = 79


func _ready() -> void:
	set_process(false)


## `deck` lies above the minimap and carries the ring there.
func setup(deck: Control) -> void:
	_pin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pin.draw.connect(func() -> void: _pin.draw_arc(Vector2.ZERO, PIN_RADIUS, 0.0, TAU, 32, MARCH, 3.0, true))
	_pin.hide()
	deck.add_child(_pin)


## `kind`: march, attack, inside, or "" where letting go does nothing.
## `finger` is in viewport units.
func aim(units: Array[Node2D], finger: Vector2, kind: StringName, target: Node2D, on_minimap: bool) -> void:
	_pin.visible = on_minimap
	_pin.global_position = finger
	_aiming = true
	_units = units
	_finger = finger
	_kind = kind
	_target = target
	_wake()


func stop_aiming() -> void:
	_aiming = false
	_pin.hide()
	_target = null
	queue_redraw()


func is_aiming() -> bool:
	return _aiming


## Shown in the same frame as the tap, before any answer from a server.
func confirm(units: Array[Node2D], target: Node2D) -> void:
	_aiming = false
	_units = units.slice(0, MAX_RINGS)
	_target = target
	_left = CONFIRM_SECONDS
	_wake()


func is_marking(target: Node2D) -> bool:
	return _left > 0.0 and _target == target


func _wake() -> void:
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_left -= delta / maxf(0.01, Engine.time_scale)
	if not _aiming and _left <= 0.0:
		_units = []
		_target = null
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if not _aiming and _left <= 0.0:
		return
	var pixel: float = 1.0 / maxf(0.1, get_canvas_transform().get_scale().x)
	if _aiming:
		_draw_aim(pixel)
		return
	var fade: float = clampf(_left / CONFIRM_SECONDS, 0.0, 1.0)
	for unit: Variant in _units:
		if is_instance_valid(unit) and unit is UnitBase and unit.is_inside_tree():
			_ring(to_local(unit.get_visual_position()), unit.get_visual_radius() + (4.0 + 6.0 * fade) * pixel, Color(KingdomTheme.PARCHMENT, fade), 1.5 * pixel)
	if is_instance_valid(_target) and _target.is_inside_tree():
		var enemy: bool = _target.has_method("get_player_id") and _target.get_player_id() > 0 or _target.get("player_owner") == 1
		_target_ring(ATTACK if enemy else INSIDE, fade, pixel)


func _draw_aim(pixel: float) -> void:
	var finger: Vector2 = to_local(get_canvas_transform().affine_inverse() * _finger)
	var color: Color = {&"attack": ATTACK, &"inside": INSIDE, &"march": MARCH}.get(_kind, Color(KingdomTheme.MUTED, 0.5))
	var middle := Vector2.ZERO
	var living: int = 0
	for unit: Variant in _units:
		if is_instance_valid(unit) and unit is UnitBase and unit.is_inside_tree():
			middle += unit.get_visual_position()
			living += 1
			_ring(to_local(unit.get_visual_position()), unit.get_visual_radius() + 4.0 * pixel, color, 1.5 * pixel)
	if living == 0:
		return
	middle = to_local(middle / float(living))
	draw_line(middle, finger, Color(KingdomTheme.INK, 0.6), 6.0 * pixel, true)
	draw_line(middle, finger, color, 3.0 * pixel, true)
	if is_instance_valid(_target) and _target.is_inside_tree():
		_target_ring(color, 1.0, pixel)
	elif _kind == &"march" and not _pin.visible:
		draw_arc(finger, FINGER_RADIUS * pixel, 0.0, TAU, 40, color, 3.0 * pixel, true)


func _target_ring(color: Color, fade: float, pixel: float) -> void:
	var place: Vector2 = _target.get_visual_position() if _target is UnitBase else _target.global_position
	var radius: float = 14.0
	if _target is UnitBase:
		radius = _target.get_visual_radius() + 6.0
	elif _target is BuildingBase:
		place = Garrison.footprint_center(_target)
		radius = float(maxi(_target.footprint.x, _target.footprint.y) * MapData.TILE_WIDTH) * 0.55
	_ring(to_local(place), radius + 8.0 * (1.0 - fade) * pixel, Color(color, 0.35 + 0.65 * fade), 3.0 * pixel)


## Flat on the ground, like the field itself.
func _ring(center: Vector2, radius: float, color: Color, width: float) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, 0.5))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 28, color, width, true)
	draw_set_transform(Vector2.ZERO)
