class_name OrderMarks
extends Node2D
## Drawn on the map: the line from a dragged group to the finger, and for a
## moment a ring that closes round the enemy, tree or building you tapped. An
## order to a place on the ground gets the same ring from VFX.OrderMarker.
## A finger that pulls or rests sees on a small plate what it does if it lifts.
## It costs nothing while no order is fresh.

const CONFIRM_SECONDS := VFX.MARK_SECONDS
const MARCH := Color("f1d18a")
const ATTACK := Color("f07a5a")
const INSIDE := Color("8cdecf")
## Wide enough to be seen round a thumb.
const FINGER_RADIUS := 30.0
const PIN_RADIUS := 22.0
## The plate stands this high over the place, clear of the thumb, and stays so
## long after the order.
const PLATE := Vector2(66, 28)
const PLATE_WIDE := Vector2(104, 28)
const PLATE_STORM := Vector2(88, 28)
const PLATE_TEXT := 17
const PLATE_UP := 74.0
## Over a button that is pulled up it stands clear of the thumb's way.
const PLATE_UP_CARD := 76.0
const PLATE_SECONDS := 0.7
## "9 run" stands where they run to a little longer.
const RUN_SECONDS := 1.2
const PLATE_WORDS: Dictionary[TapRules.Order, String] = {TapRules.Order.NEXT: "Next", TapRules.Order.RUN: "Run", TapRules.Order.WALK: "Go",
	TapRules.Order.BACK: "Fall back", TapRules.Order.STORM: "Attack"}

var _units: Array[Node2D] = []
var _target: Node2D
var _left: float = 0.0
var _aiming: bool = false
var _finger: Vector2
var _kind: StringName = &""
## The ring under a finger on the minimap, which lies above the map.
var _pin := Control.new()
var _pulled: TapRules.Order = TapRules.Order.NONE
var _plate: TapRules.Order = TapRules.Order.NONE
var _plate_at: Vector2
var _plate_left: float = 0.0
## Who runs, for the plate at the place they run to.
var _runners: int = 0
## The same plate over a button that is pulled, above the deck. `_card_words` is
## what a pull up brings, "" on the way down.
var _card_plate := Control.new()
var _card_words: String = ""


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
	_card_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_plate.draw.connect(func() -> void: draw_plate(_card_plate, TapRules.Order.BACK if _card_words == "" else TapRules.Order.NEXT, 1.0, _card_words))
	_card_plate.hide()
	deck.add_child(_card_plate)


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


## What lifting the finger now does with the soldiers, NONE for nothing.
func pull(order: TapRules.Order, place: Vector2) -> void:
	_pulled = order
	if order != TapRules.Order.NONE:
		_plate = order
		_plate_at = place
		_plate_left = 0.0
		_runners = 0
	_wake()


## An order to run went out: a plate with two arrows at the place says so. A
## march has none, only the ring.
func run(count: int, place: Vector2) -> void:
	_plate = TapRules.Order.RUN
	_plate_at = place
	_plate_left = RUN_SECONDS
	_runners = count
	_wake()


## This button is pulled down: "Fall back" stands over it until the finger lifts.
## With `brings` it is pulled up: "+1 Archer".
func pull_card(button: Rect2, brings: String = "") -> void:
	_card_words = brings
	var half: float = maxf(PLATE_WIDE.x, _width_for(brings)) * 0.5 + 4.0
	_card_plate.global_position = Vector2(clampf(button.get_center().x, half, _card_plate.get_viewport_rect().size.x - half),
		button.position.y - (PLATE_WIDE.y if brings == "" else PLATE_UP_CARD + PLATE.y * 0.5))
	_card_plate.queue_redraw()
	_card_plate.show()


## It covers the button above, so it is gone with the finger.
func end_card_pull() -> void:
	_card_plate.hide()


func card_plate_shown() -> bool:
	return _card_plate.visible


## What it says, "" without one.
func card_plate_text() -> String:
	return "" if not _card_plate.visible else (_card_words if _card_words != "" else PLATE_WORDS[TapRules.Order.BACK])


static func _width_for(text: String) -> float:
	return DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_TEXT).x + 34.0


func plate_shown() -> String:
	return _plate_text() if _pulled != TapRules.Order.NONE or _plate_left > 0.0 else ""


func _plate_text() -> String:
	return "%d run" % _runners if _runners > 0 and _plate == TapRules.Order.RUN else PLATE_WORDS.get(_plate, "")


## Shown in the same frame as the tap, before any answer from a server.
## `target` is null for a place on the ground.
func confirm(target: Node2D) -> void:
	_aiming = false
	_units = []
	_target = target
	_plate_left = PLATE_SECONDS if _pulled != TapRules.Order.NONE else 0.0
	_runners = 0
	_left = CONFIRM_SECONDS if target != null else 0.0
	if target != null:
		VFX.clear_order_mark()
	_wake()


func is_marking(target: Node2D) -> bool:
	return _left > 0.0 and _target == target


func _wake() -> void:
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_left -= delta / maxf(0.01, Engine.time_scale)
	_plate_left -= delta / maxf(0.01, Engine.time_scale)
	if not _aiming and _left <= 0.0:
		_units = []
		_target = null
		if plate_shown() == "":
			set_process(false)
	queue_redraw()


func _draw() -> void:
	var pixel: float = 1.0 / maxf(0.1, get_canvas_transform().get_scale().x)
	if plate_shown() != "":
		_draw_plate(pixel)
	if not _aiming and _left <= 0.0:
		return
	if _aiming:
		_draw_aim(pixel)
		return
	var fade: float = clampf(_left / CONFIRM_SECONDS, 0.0, 1.0)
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
			if not unit.is_selected: # Who is picked wears his ring already.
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


func _draw_plate(pixel: float) -> void:
	var fade: float = 1.0 if _pulled != TapRules.Order.NONE else clampf(_plate_left / PLATE_SECONDS * 2.0, 0.0, 1.0)
	draw_set_transform(to_local(_plate_at) + Vector2(0, -PLATE_UP) * pixel, 0.0, Vector2.ONE * pixel)
	draw_plate(self, _plate, fade, _plate_text())
	draw_set_transform(Vector2.ZERO)


## Around the origin of `on`, in viewport units.
static func draw_plate(on: CanvasItem, order: TapRules.Order, fade: float, text: String = "") -> void:
	var size: Vector2 = PLATE_WIDE if order == TapRules.Order.BACK else PLATE_STORM if order == TapRules.Order.STORM else PLATE
	if text != "" and text != PLATE_WORDS[order]:
		size.x = maxf(size.x + 20.0, _width_for(text))
	var color: Color = INSIDE if order in [TapRules.Order.RUN, TapRules.Order.BACK] else ATTACK if order == TapRules.Order.STORM else MARCH
	var box := StyleBoxFlat.new()
	box.bg_color = Color(KingdomTheme.INK, 0.9 * fade)
	box.border_color = Color(color, fade)
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	on.draw_style_box(box, Rect2(-size * 0.5, size))
	on.draw_string(DeckCard.FACE, Vector2(-size.x * 0.5 + 24.0, 6.0), PLATE_WORDS[order] if text == "" else text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 30.0, PLATE_TEXT, Color(KingdomTheme.PARCHMENT, fade))
	var tip: float = -1.0 if order in [TapRules.Order.NEXT, TapRules.Order.STORM] else 1.0
	var arrow := Vector2(-size.x * 0.5 + 15.0, 0.0)
	# Who flees gets two arrows, so that it is no other word for a march.
	for up: float in ([-3.5, 3.5] if order in [TapRules.Order.RUN, TapRules.Order.BACK] else [0.0]):
		var at: Vector2 = arrow + Vector2(0, up)
		on.draw_polyline(PackedVector2Array([at + Vector2(-5, -2.5 * tip), at + Vector2(0, 2.5 * tip), at + Vector2(5, -2.5 * tip)]), Color(color, fade), 2.5, true)


func _target_ring(color: Color, fade: float, pixel: float) -> void:
	var place: Vector2 = _target.get_visual_position() if _target is UnitBase else _target.global_position
	var radius: float = 14.0
	if _target is UnitBase:
		radius = _target.get_visual_radius() + 6.0
	elif _target is BuildingBase:
		place = Garrison.footprint_center(_target)
		radius = float(maxi(_target.footprint.x, _target.footprint.y) * MapData.TILE_WIDTH) * 0.55
	VFX.draw_order_ring(self, to_local(place), radius, 14.0 * pixel, fade, color, pixel)


## Flat on the ground, like the field itself.
func _ring(center: Vector2, radius: float, color: Color, width: float) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, 0.5))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 28, color, width, true)
	draw_set_transform(Vector2.ZERO)
