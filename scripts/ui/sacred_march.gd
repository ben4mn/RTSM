extends Button
## The locator remains a separate target. Only a fresh contact on this
## companion may order the selection, even with mouse emulation enabled.

signal contact_started()
signal march_requested()

const NO_CONTACT := -2
const ARMY_VIEW_MSEC := 4000
var _army_bounds := Rect2()
var _army_contact := NO_CONTACT
var _army_until := 0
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


## Only the very next tap may carry a deliberate View through Army selection.
## While hidden this observes input, without owning a GUI target on the map.
func remember_view(destination: Vector2, army_bounds: Rect2) -> void:
	_destination = destination
	_army_bounds = army_bounds
	_army_until = Time.get_ticks_msec() + ARMY_VIEW_MSEC
	set_process(true)
	set_process_input(true)


func invalidate_army_view() -> void:
	# A layout pass can change the safe rect as a receipt settles. Drop the
	# old Army bounds, but leave the inert receipt to absorb a repeat tap.
	_army_bounds = Rect2()
	if not visible or _contact != NO_CONTACT or _army_contact != NO_CONTACT:
		retire()


func take_army_view() -> bool:
	# Only a hidden View expires. A visible March is still being offered,
	# even if the player waited for reinforcements before tapping Army.
	var available := not disabled if visible else Time.get_ticks_msec() <= _army_until
	var fresh := _army_contact != NO_CONTACT and available and _centered()
	retire()
	return fresh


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
	_army_bounds = Rect2()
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
	_army_bounds = Rect2()
	_army_contact = NO_CONTACT
	_contact = NO_CONTACT
	set_pressed_no_signal(false)
	hide()
	set_process(false)
	set_process_input(false)


func _input(event: InputEvent) -> void:
	# Observe outside presses without claiming them. The next map tap, minimap
	# pan or dock gesture keeps exactly its normal meaning.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventGesture or ((event is InputEventKey or event is InputEventAction) and event.is_pressed() and not event.is_echo()):
		retire()
		return
	if event is InputEventScreenDrag or (event is InputEventMouseMotion and event.button_mask != 0):
		# A drag out and back may still activate a normal Button on release.
		if _contact == NO_CONTACT and (_army_contact == NO_CONTACT or not _army_bounds.has_point(event.position)):
			retire()
		return
	if not (event is InputEventScreenTouch or event is InputEventMouseButton):
		return
	if event.pressed:
		if visible and get_global_rect().has_point(event.position):
			return
		if _contact == NO_CONTACT and _army_contact == NO_CONTACT and _army_bounds.has_point(event.position) \
				and (event is InputEventScreenTouch or event.button_index == MOUSE_BUTTON_LEFT):
			_army_contact = event.index if event is InputEventScreenTouch else -1
		else:
			retire()
	elif _army_contact != NO_CONTACT:
		var id: int = event.index if event is InputEventScreenTouch else -1
		if id != _army_contact or event.canceled or not _army_bounds.has_point(event.position):
			retire()
		else:
			# The real Army button must emit its selection on this same release.
			_expire_army_contact.call_deferred()


func _expire_army_contact() -> void:
	if _army_contact != NO_CONTACT:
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
		# The slot stays on screen during Army. A second finger cannot
		# order either roster while the selection is changing.
		if _contact != NO_CONTACT or _army_contact != NO_CONTACT:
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
	if not _centered() or (not visible and Time.get_ticks_msec() > _army_until):
		retire()


func _centered() -> bool:
	var target := get_viewport().get_canvas_transform() * _destination
	return target.distance_to(get_viewport_rect().get_center()) <= 32.0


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
