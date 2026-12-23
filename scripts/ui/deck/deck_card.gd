class_name DeckCard
extends Control
## One button of the deck. It follows its own finger, so any number of cards
## and the map can be touched at once. It only reports; it never decides.

## args: {"kind": StringName, "position": Vector2 (viewport), "count": int}
## kind is one of
##   tap          lifted on the card, or a short press on a CONFIRM card
##   hold         held 0.45 s (Hold.ONCE)
##   repeat       every 0.3 s after that (Hold.REPEAT), count is 1, 2, 3...
##   confirm      the ring filled (Hold.CONFIRM)
##   drag_start, drag_move, drop, drag_cancel      (draggable)
signal acted(id: StringName, args: Dictionary)

enum Hold { NONE, ONCE, REPEAT, CONFIRM }
## CARD: name, art, price. PAD: icon over a name. WIDE: icon beside two lines.
enum Layout { CARD, PAD, WIDE }
## LIT: open or picked. GOLD: do this now. GREY: named, but not possible yet.
enum Look { NORMAL, LIT, GOLD, GREY }

const HAPTICS := preload("res://scripts/ui/haptics.gd")
const FACE: FontFile = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const HOLD_MSEC := 450
const REPEAT_MSEC := 300
const CONFIRM_MSEC := 250
const SECOND_TAP_MSEC := 1000
const TAP_SLOP := 12.0
const TEXT_SIZE := 14
const TEXT_MIN := 13
const LACK := Color("ff9d8a")
const NO_FINGER := -1

var id: StringName
var hold: Hold = Hold.NONE
var draggable: bool = false
## Asked before each repeat; false waits (online, until the queue has grown).
var repeat_gate: Callable = Callable()

var layout: Layout = Layout.CARD: set = _set_layout
var look: Look = Look.NORMAL: set = _set_look
var caption: String = "": set = _set_caption
## A second line. On a CARD it stands in the place of the price.
var note: String = "": set = _set_note
var icon: Texture2D: set = _set_icon
## {"food": 50, "gold": 20}; amounts named in `missing` turn light red.
var cost: Dictionary = {}: set = _set_cost
var missing: Dictionary = {}: set = _set_missing
var badge: String = "": set = _set_badge
var star: bool = false: set = _set_star
## 0 to 1 along the lower edge; below 0 draws nothing.
var progress: float = -1.0: set = _set_progress
## 0 to 1 around the icon; below 0 draws nothing.
var ring: float = -1.0: set = _set_ring
## The guided start points here.
var pointed: bool = false: set = _set_pointed
## Drawn, swallows touches, does nothing.
var inert: bool = false: set = _set_inert

var _finger: int = NO_FINGER
var _pressed_at: int = 0
var _origin: Vector2
var _position: Vector2
var _moved: bool = false
var _spent: bool = false
var _dragging: bool = false
var _repeats: int = 0
var _next_repeat: int = 0
var _ignore_until: int = 0
var _tapped_at: int = -SECOND_TAP_MSEC
var _fill: float = 0.0


func _init(card_id: StringName = &"") -> void:
	id = card_id
	name = node_name(card_id)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func _ready() -> void:
	set_process(false)


static func node_name(card_id: StringName) -> String:
	return String(card_id).replace(":", "_")


## Sets any of the fields above by name; unknown names are an error.
func apply(state: Dictionary) -> void:
	for key: String in state:
		assert(key in self, "DeckCard has no field %s" % key)
		set(key, state[key])


## For the keyboard, tests and dev tools.
func press(kind: StringName = &"tap", at: Vector2 = Vector2.INF) -> void:
	if is_visible_in_tree() and not inert:
		_report(kind, at if at.is_finite() else get_global_rect().get_center(), 1)


func is_held() -> bool:
	return _finger != NO_FINGER


## The finger stays, but lifting it is no longer a tap and no hold will fire.
## For a second finger that gave the order while this card was held.
func consume_press() -> void:
	_spent = true
	_fill = 0.0
	queue_redraw()


func cancel_press() -> void:
	if _finger == NO_FINGER:
		return
	if _dragging:
		_report(&"drag_cancel", _position)
	_end()


## A bar that opens under a finger must not take the tail of the same tap.
func ignore_presses(msec: int) -> void:
	_ignore_until = Time.get_ticks_msec() + msec


## `rect` is in viewport units. A card that moves drops its press.
func place(rect: Rect2) -> void:
	var local := Rect2(rect.position - (get_parent() as Control).global_position, rect.size)
	if not local.is_equal_approx(Rect2(position, size)):
		cancel_press()
		position = local.position
		size = local.size
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	# The first finger also arrives as an emulated mouse; only touches count.
	accept_event()
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_begin(touch.index, touch.position)
		elif touch.index == _finger:
			if touch.canceled:
				cancel_press()
			else:
				_move(touch.position)
				_lift()
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index == _finger:
		_move((event as InputEventScreenDrag).position)


func _begin(finger: int, point: Vector2) -> void:
	if _finger != NO_FINGER or inert or Time.get_ticks_msec() < _ignore_until:
		return
	_finger = finger
	_pressed_at = Time.get_ticks_msec()
	_next_repeat = _pressed_at + HOLD_MSEC
	_origin = point
	_position = get_global_transform() * point
	set_process(hold != Hold.NONE and GameManager.hold_shortcuts_enabled)
	queue_redraw()


func _move(point: Vector2) -> void:
	var before: Vector2 = _position
	_position = get_global_transform() * point
	if _origin.distance_to(point) > TAP_SLOP:
		_moved = true
	if _dragging:
		if _position != before:
			_report(&"drag_move", _position)
	elif not Rect2(Vector2.ZERO, size).has_point(point):
		if draggable and not _spent:
			_dragging = true
			set_process(false)
			_report(&"drag_start", _position)
		else:
			_moved = true
			consume_press()


func _lift() -> void:
	var kind: StringName = &""
	if _dragging:
		kind = &"drop"
	elif not _spent and not _moved and _repeats == 0:
		kind = &"tap"
		if hold == Hold.CONFIRM and not GameManager.hold_shortcuts_enabled:
			if Time.get_ticks_msec() - _tapped_at <= SECOND_TAP_MSEC:
				kind = &"confirm"
				_tapped_at = -SECOND_TAP_MSEC
			else:
				_tapped_at = Time.get_ticks_msec()
	var at: Vector2 = _position
	_end()
	if kind != &"":
		_report(kind, at)


func _end() -> void:
	_finger = NO_FINGER
	_moved = false
	_spent = false
	_dragging = false
	_repeats = 0
	_fill = 0.0
	set_process(false)
	queue_redraw()


func _process(_delta: float) -> void:
	if _spent or (_moved and _repeats == 0):
		return
	var now: int = Time.get_ticks_msec()
	match hold:
		Hold.CONFIRM:
			_fill = clampf(float(now - _pressed_at) / float(CONFIRM_MSEC), 0.0, 1.0)
			queue_redraw()
			if _fill >= 1.0:
				consume_press()
				_report(&"confirm", _position)
		Hold.ONCE:
			if _repeats == 0 and now >= _next_repeat:
				_repeats = 1
				_report(&"hold", _position)
		Hold.REPEAT:
			if now >= _next_repeat and (not repeat_gate.is_valid() or bool(repeat_gate.call())):
				_repeats += 1
				_next_repeat = now + REPEAT_MSEC
				_report(&"repeat", _position, _repeats)


func _report(kind: StringName, at: Vector2, count: int = 1) -> void:
	if kind in [&"tap", &"hold", &"repeat", &"confirm", &"drop"]:
		AudioManager.play_ui("button_click")
		HAPTICS.tap()
	acted.emit(id, {"kind": kind, "position": at, "count": count})


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_VISIBILITY_CHANGED:
			if not is_visible_in_tree():
				cancel_press()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			cancel_press()


# --- Fields: each redraws only when it really changed ---

func _set_layout(value: Layout) -> void:
	if value != layout:
		layout = value
		queue_redraw()


func _set_look(value: Look) -> void:
	if value != look:
		look = value
		queue_redraw()


func _set_caption(value: String) -> void:
	if value != caption:
		caption = value
		if accessibility_name.is_empty():
			accessibility_name = value
		queue_redraw()


func _set_note(value: String) -> void:
	if value != note:
		note = value
		queue_redraw()


func _set_icon(value: Texture2D) -> void:
	if value != icon:
		icon = value
		queue_redraw()


func _set_cost(value: Dictionary) -> void:
	if value != cost:
		cost = value.duplicate()
		queue_redraw()


func _set_missing(value: Dictionary) -> void:
	if value != missing:
		missing = value.duplicate()
		queue_redraw()


func _set_badge(value: String) -> void:
	if value != badge:
		badge = value
		queue_redraw()


func _set_star(value: bool) -> void:
	if value != star:
		star = value
		queue_redraw()


func _set_progress(value: float) -> void:
	if not is_equal_approx(value, progress):
		progress = value
		queue_redraw()


func _set_ring(value: float) -> void:
	if not is_equal_approx(value, ring):
		ring = value
		queue_redraw()


func _set_pointed(value: bool) -> void:
	if value != pointed:
		pointed = value
		queue_redraw()


func _set_inert(value: bool) -> void:
	if value != inert:
		inert = value
		if inert:
			cancel_press()
		queue_redraw()


# --- Drawing ---

func _draw() -> void:
	var fill := Color(KingdomTheme.INK_PANEL, 0.96)
	var ink: Color = KingdomTheme.PARCHMENT
	var edge: Color = KingdomTheme.BORDER
	match look:
		Look.LIT:
			fill = KingdomTheme.PARCHMENT
			ink = KingdomTheme.PAPER_INK
			edge = KingdomTheme.PARCHMENT
		Look.GOLD:
			fill = KingdomTheme.GOLD
			ink = KingdomTheme.INK
			edge = KingdomTheme.GOLD
		Look.GREY:
			ink = KingdomTheme.MUTED
	var faded: bool = look == Look.GREY or inert
	if is_held():
		fill = fill.lightened(0.14) if look == Look.NORMAL else fill.darkened(0.12)
	var plate := StyleBoxFlat.new()
	plate.bg_color = fill
	plate.border_color = KingdomTheme.GOLD if pointed else edge
	plate.set_border_width_all(3 if pointed else 1)
	plate.set_corner_radius_all(9)
	var box := Rect2(Vector2.ZERO, size)
	draw_style_box(plate, box)
	var art_tint := Color(1, 1, 1, 0.42 if faded else 1.0)
	match layout:
		Layout.CARD:
			_draw_text(caption, Rect2(3, 1, size.x - 6, 16), ink)
			_draw_icon(Rect2(4, 16, size.x - 8, size.y - 33), art_tint)
			if cost.is_empty() or not note.is_empty():
				_draw_text(note, Rect2(3, size.y - 18, size.x - 6, 16), ink)
			else:
				_draw_cost(Rect2(3, size.y - 18, size.x - 6, 16), ink)
		Layout.PAD:
			_draw_icon(Rect2(4, 5, size.x - 8, size.y - 24), art_tint if look == Look.NORMAL or faded else Color(ink, art_tint.a))
			_draw_text(caption, Rect2(3, size.y - 19, size.x - 6, 16), ink)
		Layout.WIDE:
			var side: float = minf(22.0, size.y - 12.0)
			var art := Rect2(6, (size.y - side) * 0.5, side, side)
			_draw_icon(art, art_tint)
			if ring >= 0.0:
				draw_arc(art.get_center(), side * 0.5 + 3.0, 0, TAU, 32, KingdomTheme.BORDER, 2.0, true)
				draw_arc(art.get_center(), side * 0.5 + 3.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(ring, 0, 1), 32, ink if look == Look.GOLD else KingdomTheme.TEAL, 3.0, true)
			var left: float = art.end.x + 5.0 if icon != null else 5.0
			var column := Rect2(left, 0, size.x - left - 4, size.y)
			if note.is_empty():
				_draw_text(caption, column, ink, 17)
			else:
				_draw_text(caption, Rect2(column.position + Vector2(0, 5), Vector2(column.size.x, 20)), ink, 17)
				_draw_text(note, Rect2(column.position + Vector2(0, 26), Vector2(column.size.x, 16)), ink if look != Look.NORMAL else KingdomTheme.MUTED)
	if progress >= 0.0:
		draw_rect(Rect2(6, size.y - 3, size.x - 12, 2), Color(ink, 0.25))
		draw_rect(Rect2(6, size.y - 3, (size.x - 12) * clampf(progress, 0, 1), 2), KingdomTheme.TEAL if look == Look.NORMAL else ink)
	if star:
		_draw_star(Vector2(9, 21))
	if not badge.is_empty():
		var width: float = maxf(16.0, FACE.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_MIN).x + 8.0)
		var pill := StyleBoxFlat.new()
		pill.bg_color = KingdomTheme.INK if look != Look.NORMAL else KingdomTheme.PARCHMENT
		pill.set_corner_radius_all(8)
		var place := Rect2(size.x - width - 2, 17 if layout == Layout.CARD else 2, width, 16)
		draw_style_box(pill, place)
		_draw_text(badge, place, KingdomTheme.PARCHMENT if look != Look.NORMAL else KingdomTheme.PAPER_INK, TEXT_MIN)
	if _fill > 0.0:
		draw_arc(size * 0.5, minf(size.x, size.y) * 0.5 - 4.0, -PI * 0.5, -PI * 0.5 + TAU * _fill, 40, KingdomTheme.PARCHMENT, 5.0, true)


func _draw_icon(area: Rect2, tint: Color) -> void:
	if icon == null:
		return
	var source: Vector2 = icon.get_size()
	var drawn: Vector2 = source * minf(area.size.x / source.x, area.size.y / source.y)
	draw_texture_rect(icon, Rect2(area.get_center() - drawn * 0.5, drawn), false, tint)


## Centred; a long name is squeezed a little before it is cut.
func _draw_text(text: String, area: Rect2, color: Color, text_size: int = TEXT_SIZE) -> void:
	if text.is_empty():
		return
	var width: float = FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
	while width > area.size.x and text_size > TEXT_MIN:
		text_size -= 1
		width = FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
	var squeeze: float = clampf(area.size.x / maxf(1.0, width), 0.8, 1.0)
	var baseline: float = area.get_center().y + (FACE.get_ascent(text_size) - FACE.get_descent(text_size)) * 0.5
	draw_set_transform(Vector2(area.position.x, baseline), 0.0, Vector2(squeeze, 1.0))
	draw_string(FACE, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x / squeeze, text_size, color)
	draw_set_transform(Vector2.ZERO)


func _draw_cost(area: Rect2, ink: Color) -> void:
	const ICON := 11.0
	var width: float = 0.0
	var parts: Array[Array] = []
	for kind: String in ["food", "wood", "gold"]:
		if int(cost.get(kind, 0)) > 0:
			var text: String = str(int(cost[kind]))
			var text_width: float = FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x
			parts.append([kind, text, text_width])
			width += ICON + 1.0 + text_width + (4.0 if parts.size() > 1 else 0.0)
	var squeeze: float = minf(1.0, area.size.x / maxf(1.0, width))
	draw_set_transform(Vector2(area.get_center().x - width * squeeze * 0.5, area.position.y), 0.0, Vector2(squeeze, 1.0))
	var baseline: float = area.size.y * 0.5 + (FACE.get_ascent(TEXT_SIZE) - FACE.get_descent(TEXT_SIZE)) * 0.5
	var x: float = 0.0
	for part: Array in parts:
		var lacking: bool = missing.has(part[0])
		var color: Color = LACK if lacking and look != Look.LIT else (KingdomTheme.RUST if lacking else ink)
		draw_texture_rect(CommandIcons.get_icon(part[0]), Rect2(x, (area.size.y - ICON) * 0.5, ICON, ICON), false, Color(1, 1, 1, 0.5 if look == Look.GREY else 1.0))
		x += ICON + 1.0
		draw_string(FACE, Vector2(x, baseline), part[1], HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, color)
		if lacking:
			draw_line(Vector2(x, baseline + 2.0), Vector2(x + float(part[2]), baseline + 2.0), color, 1.5)
		x += float(part[2]) + 4.0
	draw_set_transform(Vector2.ZERO)


func _draw_star(center: Vector2) -> void:
	var points := PackedVector2Array()
	for index: int in 10:
		points.append(center + Vector2.from_angle(-PI * 0.5 + TAU * float(index) / 10.0) * (7.0 if index % 2 == 0 else 3.0))
	draw_colored_polygon(points, KingdomTheme.GOLD)
	points.append(points[0])
	draw_polyline(points, KingdomTheme.INK, 1.0, true)
