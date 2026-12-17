extends Button
## The locator remains a separate target. Only a fresh contact on this
## companion may order the selection, even with mouse emulation enabled.

signal contact_started()
signal march_requested()

const NO_CONTACT := -2
var slot_available := false
var _contact := NO_CONTACT
var _destination := Vector2.ZERO
var _count := 0


func _ready() -> void:
	name = "SacredMarch"
	focus_mode = Control.FOCUS_NONE
	toggle_mode = true
	clip_text = true  # A prior wide caption must not enlarge a new compact slot.
	KingdomTheme.apply_primary(self)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var plate := KingdomTheme.button_style("primary", state)
		plate.set_content_margin_all(3.0)
		plate.set_corner_radius_all(12)
		add_theme_stylebox_override(state, plate)
	add_theme_font_size_override("font_size", 13)
	add_theme_color_override("font_disabled_color", KingdomTheme.TEAL)
	gui_input.connect(_on_contact)
	retire()


func place(bounds: Rect2) -> void:
	# The rail owns availability. A hidden Button can retain its previous
	# rectangle or be clamped to a theme minimum even with no slot allocated.
	slot_available = bounds.size.x >= 48.0 and bounds.size.y >= 48.0
	if not slot_available:
		retire()
		return
	if get_rect().is_equal_approx(bounds):
		return
	# A finger resting on the old layout cannot own the new destination.
	if _contact != NO_CONTACT:
		retire()
	position = bounds.position
	size = bounds.size
	if visible:
		_refresh_caption()


func offer(destination: Vector2, count: int) -> void:
	if not slot_available:
		return
	_destination = destination
	disabled = false
	show()
	update_count(count)
	set_process(true)
	set_process_input(true)
	queue_redraw()


func update_count(count: int) -> void:
	if not visible or disabled:
		return
	_count = count
	_refresh_caption()
	var army := "the selected fighter" if count == 1 else "%d selected fighters" % count
	tooltip_text = "Attack-move %s to the Sacred Site. Fight along the way." % army
	accessibility_name = tooltip_text


func report(count: int) -> void:
	# A fixed, inert receipt catches repeat taps. A fresh view lets the player
	# deliberately send another order after a failed request or a change of plan.
	disabled = true
	_count = count
	_refresh_caption()
	tooltip_text = "Sacred attack-move sent for %d." % count if count > 0 else "Order not sent. Tap the clock to try again."
	accessibility_name = tooltip_text
	queue_redraw()


func _refresh_caption() -> void:
	var verb := "Sent" if disabled else "March"
	if _count == 0:
		text = "Not\nsent"
	elif size.x >= 66.0:
		text = "%s %d\nto Sacred" % [verb, _count]
	else:
		text = "%s\n×%d" % [verb, _count]


func retire() -> void:
	_contact = NO_CONTACT
	set_pressed_no_signal(false)
	hide()
	set_process(false)
	set_process_input(false)


func _input(event: InputEvent) -> void:
	# Observe outside presses without claiming them. The next map tap, minimap
	# pan or dock gesture keeps exactly its normal meaning.
	if event is InputEventKey and event.pressed and not event.echo:
		retire()
	elif (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		if not get_global_rect().has_point(event.position):
			retire()


func _on_contact(event: InputEvent) -> void:
	accept_event()
	if disabled or not visible or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		if _contact != NO_CONTACT and not Rect2(Vector2.ZERO, size).has_point(event.position):
			_contact = NO_CONTACT
			set_pressed_no_signal(false)
		return
	if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return
	var id: int = event.index if event is InputEventScreenTouch else -1
	if event.pressed and not event.canceled:
		if _contact != NO_CONTACT:
			retire()
			return
		_contact = id
		set_pressed_no_signal(true)
		contact_started.emit()
	elif _contact == id:
		_contact = NO_CONTACT
		set_pressed_no_signal(false)
		if not event.canceled and Rect2(Vector2.ZERO, size).has_point(event.position):
			march_requested.emit()


func _process(_delta: float) -> void:
	# Keyboard centering and other camera jumps also end a preview.
	var target := get_viewport().get_canvas_transform() * _destination
	if target.distance_to(get_viewport_rect().get_center()) > 32.0:
		retire()


func _draw() -> void:
	if disabled:
		return
	# Flank the public objective badge without obscuring units in its center.
	# Drawing outside this button adds no GUI target over the battlefield.
	var center := get_viewport().get_canvas_transform() * _destination - global_position
	for side: float in [-1.0, 1.0]:
		var arrow := PackedVector2Array([center + Vector2(side * 39, -7), center + Vector2(side * 30, 0), center + Vector2(side * 39, 7)])
		draw_polyline(arrow, KingdomTheme.INK, 6.0, true)
		draw_polyline(arrow, KingdomTheme.GOLD, 3.0, true)
