class_name SelectionManager
extends Node2D
## Finds what a finger touches on the map. What the tap then means is one table
## in TapRules; PullRules tells a tap, a pull and a look round apart. Holding the
## ground and dragging draws a box round people.

## Emitted when the selection set changes.
signal selection_changed(selected_units: Array[Node2D])
## Emitted when a move command is issued to a tile.
signal move_command(target_tile: Vector2i)
## What the picked do after what they do now. `target` is an enemy, or null for
## a place.
signal queue_order_command(world_position: Vector2, target: Node2D)
## One of the taps on an enemy, a resource or the Sacred Site that picks nothing.
signal told(node: Node2D)
## An order went out. `target` is null for a place on the ground.
signal order_given(order: TapRules.Order, target: Node2D)
## Soldiers left the hand with their order.
signal sent_off
## A Scout left it with his, and so many who were picked before him are back in it.
signal scout_sent(again: int)
## A tap on bare ground with nobody picked.
signal found_nothing(place: Vector2)
## While a finger pulls: the order it gives if it lifts now, NONE when that
## would be none. `place` is where it began, in the world.
signal pulling(order: TapRules.Order, place: Vector2)
## A hasty stroke down in a fight has only moved the picture.
signal looked_away
## Emitted when an attack command is issued against a target.
signal attack_command(target: Node2D)
## Emitted when a gather command is issued on a resource node.
signal gather_command(resource_node: Node2D)
## Emitted when a build command is issued on a construction site.
signal build_command(building: Node2D)
signal trade_command(building: Node2D)
## Round 2 D1: selected units should shelter in this own Town Center / Watch
## Tower. Consumed by scripts/buildings/garrison.gd.
signal garrison_command(building: Node2D)
## H: villagers tapped onto an own drop-off with cargo deliver it now and go
## back to work; villagers fighting a boar run to the Town Center (the lure).
signal dropoff_command(building: Node2D)
signal lure_command(building: Node2D)

## Currently selected units/buildings.
var selected: Array[Node2D] = []
var _emitting_selection_cleanup: bool = false
var _selection_batch_depth: int = 0
var _selection_batch_changed: bool = false
var _selection_batch_cleared: bool = false
var _emitting_selection_replacement: bool = false
## Main mirrors the Patrol key here so a world tap cannot
## be reinterpreted as gather, construction, attack, or building reselection.
var unit_command_armed: bool = false

## Reference to the game_map node (set externally by GameMap).
var game_map: Node2D = null

## --- Drag-box state ---
var _is_dragging := false
var _drag_start := Vector2.ZERO
var _drag_end := Vector2.ZERO
var _mouse_drag_threshold := 10.0  # Desktop mouse threshold.
## Only an admitted world press can release into a desktop action. Tokens keep
## deferred GUI-release cleanup from retiring a newer physical contact.
var _mouse_contact_tokens: Dictionary = {}
var _mouse_contact_sequence: int = 0
var _left_mouse_max_displacement := 0.0
var _right_mouse_start := Vector2.ZERO
var _right_mouse_max_displacement := 0.0

## Set only while `move_command` is emitted for a touch: "attack" sends
## soldiers to march and fight, "storm" to attack whatever is on their way, "" is a plain walk.
var ground_tap_order: String = ""
## While `order_given` runs: the enemy building out of sight that was meant, or "",
## and where the order leads.
var seen_name: String = ""
var order_place: Vector2 = Vector2.ZERO

## Visual drag-box rectangle.
var _drag_rect: Rect2 = Rect2()

## --- Holding the ground ---
var _touch_hold_active := false
var _touch_hold_elapsed := 0.0
var _touch_hold_started_at_msec: int = 0
var _touch_hold_canceled := false
var _touch_max_displacement_px := 0.0
## Held long enough: moving now draws a box, lifting in place is still a tap.
var _hold_gesture_armed := false
@export var long_press_threshold: float = 0.3
@export var touch_tap_slop_px: float = 12.0
@export var touch_pan_threshold: float = 12.0
@export var touch_unit_hit_radius_px: float = 24.0
## While one of the picked fights this near to the finger, an enemy this near is meant.
const MELEE_PX := 60.0
const MELEE_HIT_PX := 44.0
## There whoever strikes counts as hit when the finger lands this near to him, and a
## villager beside him so much farther away than he is.
const BESIDE_PX := 8.0
const HARMLESS_PX := 12.0
## An enemy this near is meant anywhere else: he walks, and a thumb hides him.
const ENEMY_HIT_PX := 36.0
## And a soldier of theirs this near before the building behind him.
const ROOF_HIT_PX := 28.0
## He fell, or was gone, this short a time before the finger came down: it still
## means a man and not the building behind him.
const FALLEN_MSEC := 700
## Whom the building hides is meant instead of it when his outline is hit, or this near.
const HIDDEN_HIT_PX := 10.0
## An animal this near to the finger is meant before your man who only passes it.
const PREY_HIT_PX := 14.0
## One of your men is picked from this near. Who is picked already must be hit
## himself: the ground beside him is where the others are to go.
const OWN_HIT_PX := 14.0
const PICKED_HIT_PX := 6.0
## He is by himself this far from every armed enemy and this far from your other
## soldiers, in tiles.
const SAFE_TILES := 10.0
const ALONE_TILES := 3.0
const SECOND_TAP_MSEC := 450
const SECOND_TAP_PX := 28.0
## After a letting go by hand taps mean nobody new for this long.
const LET_GO_MSEC := 700
## A Scout rides alone and is on his way: he is picked from farther.
const SCOUT_HIT_PX := 24.0
## A stroke that begins this near to one of the picked began on them. In a fight
## nobody aims at a man to pull him out.
const ON_THEM_PX := 36.0
const BY_THEM_PX := 80.0
## Selection targets stay the same size after selecting another unit. Explicit
## Move/A-Move still owns any destination, including one beside a friendly unit.
@export var touch_unit_reselect_radius_px: float = 24.0
@export var touch_building_hit_radius_px: float = 34.0
## Discovery and reselection use the same target; visible facades also count.
@export var touch_building_reselect_radius_px: float = 34.0
@export var touch_resource_hit_radius_px: float = 28.0
@export var touch_input_diagnostics: Dictionary = {}
var _touch_pan_gesture := false
var _active_touch_indices: Dictionary = {}
var _released_world_touch_indices: Dictionary = {}
## Browser contact identifiers need not start at zero or be reused. The first
## unhandled world press owns this gesture until every admitted contact lifts.
var _primary_touch_index: int = -1
## A second finger beside one that has rested on the map this long may tap: a
## thumb that lies there must not swallow the orders of the other one. Two
## fingers that land together are a pinch.
const REST_MSEC: int = 250
## A finger that rests this long on a place means "there next".
## From the first moment on a ring fills round it.
const REST_FOR_NEXT_MSEC: int = 420
const REST_SHOWS_MSEC: int = 150
const REST_RING_PX := 42.0
const HAPTICS := preload("res://scripts/ui/haptics.gd")
var _second_touch_index: int = -1
var _second_touch_start := Vector2.ZERO
var _primary_touch_msec: int = 0
## Keep the unit actually touched while it moves beneath a stationary finger.
## This never owns a pan, a hold, or an explicit command destination.
var _touch_press_unit: WeakRef = null
## The stroke of the primary finger, and what lay under it when it landed.
var _stroke := PullRules.new()
var _pressed_world: Vector2 = Vector2.ZERO
## A button has moved the picture: a finger that lands before `_jump_ends` was on its
## way to what lay there in the picture before.
var _before_jump := Transform2D.IDENTITY
var _jump_ends: int = 0
var _pressed_on: WeakRef = null
var _pull_shown: TapRules.Order = TapRules.Order.NONE
## The stroke began on the picked soldiers or on the enemy they fight: 1 or 0,
## -1 while nobody asked.
var _at_them: int = -1
## The same question: they were in a fight then.
var _in_fight: int = -1
## With nobody picked: who runs when this stroke goes down, null while nobody asked.
var _beset: Variant = null
## The same for a finger that rests: it lies on something of your own.
var _on_own: int = -1
## A button that is still down was asked to pick, once for each finger.
var _rest_asked: bool = false
var _ring_shown: bool = false
## A tap took a Scout in hand: the next one sends him, and then those who were
## picked before him are in hand again.
var _borrowed_scout: bool = false
var _before_scout: Array[Node2D] = []
## While people come back to the hand, or leave it with their order: nobody picked
## or put down anybody.
var gives_back: bool = false
var _last_touch_input_msec: int = 0
var _last_world_touch_msec: int = -1
var _building_facade_art_bounds: Dictionary = {}  # texture instance id -> opaque art bounds
## Observational records are separate from gesture ownership. They never admit
## a contact or change a target; production reports retain the route and result.
var _playtest_contacts: Dictionary = {}
var _playtest_contact_sequence: int = 0
var _playtest_pointer_source: String = "unknown"
const PLAYTEST_MOTION_SAMPLE_MS: int = 200
const PLAYTEST_MAX_CONTACTS: int = 16

const DESKTOP_UNIT_HIT_RADIUS_WORLD := 20.0
const DESKTOP_BUILDING_HIT_RADIUS_WORLD := 36.0
const DESKTOP_RESOURCE_HIT_RADIUS_WORLD := 28.0
const MIN_TOUCH_HIT_RADIUS_WORLD := 8.0
const MOUSE_AFTER_TOUCH_IGNORE_MS: int = 1500
## Real seconds of a walking unit's drawn path that still count as the unit
## for a tap (eye-to-finger lag), capped in screen pixels so a fast rider at
## 3x does not sweep a long lane through a crowd.
const TAP_TRAIL_SECONDS := 0.3
const TAP_TRAIL_MAX_PX := 48.0
## Dev A/B switch (PocketDev cmd('probe', {legacy_pick: true})): the pre-G1
## picking against the current drawn position only. Never set in play.
static var legacy_picking: bool = false
## (point) -> bool: a touch there belongs to the deck. It is no part of what
## another finger is doing on the map.
var deck_owns_point: Callable = Callable()
## (world position) -> Array[Node2D]: the picked soldiers whom it leads out of
## the fight they are in.
var leads_away: Callable = Callable()
## Who runs on the order that is being given; the others who are picked march.
## Empty: whatever the order says goes for all.
var runners: Array[Node2D] = []
## (soldiers) fall back. It says so and reports the order.
var fall_back: Callable = Callable()
## (place in the world, reach in it) -> Array: your men around the one who is there and
## has a fight to leave, [] without one. For a pull down with nobody picked.
var beset_at: Callable = Callable()
## (soldier) -> Array[Node2D]: his kind around him, he among them.
var kind_around: Callable = Callable()
## Called before a tap is read: a button that is still down may pick first.
var before_tap: Callable = Callable()
## (what _find_under says, place in the world) -> bool: a tap with nobody picked
## was a job for somebody, see MapJobs.
var bare_tap: Callable = Callable()
## (place in the world) -> bool: the same with soldiers picked, in peace.
var job_tap: Callable = Callable()
## (place in the world, msec since the first tap was done) -> bool: a second tap where
## the first one has done a job. True: it has done one more.
var again_tap: Callable = Callable()
## () -> bool: nobody who is picked fights and no enemy soldier is in view. Only
## then people are let go by a tap or a box, and your own people take taps.
var in_peace: Callable = Callable()
## () -> bool: an enemy who can hurt them is beside those picked.
var in_fight: Callable = Callable()
## () -> bool: where those picked fight, the enemies are as many as they are, or more.
var is_losing: Callable = Callable()
## () -> bool: one of those picked fights, or an enemy soldier is not far from him.
var in_danger: Callable = Callable()
## (order, place they were sent to, what they were sent at or null) -> bool: no fight
## you watch needs a hand for them, so they leave it with their order.
var leaves_hand: Callable = Callable()
## Set while `order_given` runs for people who leave the hand with this order.
var sends_off: bool = false
## The man the last tap picked, where and when. A second tap there takes his kind
## around him, whoever stands nearer to the finger by then.
var _tapped_man: WeakRef = null
## Whom a finger on him has picked last.
var _touched: WeakRef = null
var _tapped_spot := Vector2.INF
var _tapped_msec: int = 0
## Who has just been sent and left the hand. For SENT_MSEC a pull up means them.
var _sent: Array[Node2D] = []
var _sent_msec: int = 0
const SENT_MSEC := 5000
## The last tap here did all it was meant to do: one more in a hurry does nothing.
var _done_spot := Vector2.INF
var _done_msec: int = 0
## Counts every new pick and letting go, and where it stood when that was done.
var _picks: int = 0
var _done_picks: int = -1
var _let_go_msec: int = -LET_GO_MSEC
## Enemy soldiers who are there no more: [when, feet, middle of the body].
var _gone: Array[Array] = []
## Set while a lit card waits for a place: the next tap on the map goes there
## (Callable(screen_point)) and selects or orders nothing.
var deck_tap: Callable = Callable()


func set_unit_command_armed(armed: bool) -> void:
	unit_command_armed = armed
	_touch_press_unit = null


## A modal world interaction owns any fingers already down. Cancel its prior
## gesture so a delayed long press cannot issue an order during placement.
func cancel_touch_gesture() -> void:
	_playtest_cancel_contacts("context_or_selection_change")
	_disarm_hold_gesture()
	_touch_hold_active = false
	_touch_hold_elapsed = 0.0
	_touch_hold_started_at_msec = 0
	_touch_hold_canceled = false
	_touch_max_displacement_px = 0.0
	_touch_pan_gesture = false
	_active_touch_indices.clear()
	_released_world_touch_indices.clear()
	_primary_touch_index = -1
	_second_touch_index = -1
	_touch_press_unit = null
	_stroke.spoil()
	_show_pull()
	_is_dragging = false
	_mouse_contact_tokens.clear()
	_left_mouse_max_displacement = 0.0
	_right_mouse_max_displacement = 0.0
	queue_redraw()


## An order from a button came while a finger lay on the map: its lifting is no
## tap any more, or it would send the same men somewhere else at once.
func outrank_map_finger() -> void:
	if _active_touch_indices.is_empty():
		return
	_disarm_hold_gesture()
	_cancel_pending_touch_hold()
	_touch_pan_gesture = true
	_stroke.spoil()
	_show_pull()


func _ready() -> void:
	set_process_unhandled_input(true)
	set_process(true)
	touch_tap_slop_px = maxf(4.0, touch_tap_slop_px)
	# A single boundary partitions tap and pan; no movement range is discarded.
	# Keep the exported diagnostic names compatible with saved playtest reports.
	touch_pan_threshold = touch_tap_slop_px
	touch_unit_reselect_radius_px = touch_unit_hit_radius_px
	touch_building_reselect_radius_px = touch_building_hit_radius_px
	get_viewport().size_changed.connect(cancel_touch_gesture)


func _notification(what: int) -> void:
	if is_node_ready() and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED):
		_playtest_cancel_contacts("application_focus_or_pause")
		cancel_touch_gesture()


func _process(_delta: float) -> void:
	# Selected world objects can disappear independently of input (death,
	# destruction, depletion, or queue_free). Prune them before any per-frame
	# selection consumer can observe a stale Object reference.
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	_prune_stale_selection()
	if PerfProbe.on: PerfProbe.add(&"selection.prune", _pp)
	if _pull_shown != TapRules.Order.NONE or _hold_gesture_armed:
		_ask_button()
		_show_pull()
	var ring: bool = _rests_for_next()
	if ring or _ring_shown:
		queue_redraw()
	_ring_shown = ring
	var now_msec: int = Time.get_ticks_msec()
	if not _holds_allowed() or not _touch_hold_active:
		return
	_record_touch_displacement(_drag_end)
	if _touch_hold_canceled:
		return
	# Gesture time is real time, independent of the skirmish simulation speed.
	_touch_hold_elapsed = maxf(0.0, float(now_msec - _touch_hold_started_at_msec) / 1000.0)
	if _touch_hold_has_elapsed(now_msec):
		_playtest_classify_contact(_primary_touch_index, "hold", "real_time_threshold")
		_touch_hold_active = false
		_touch_hold_started_at_msec = 0
		_is_dragging = false
		_arm_hold_gesture()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	_playtest_observe_input(event)
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed and mouse.device != InputEvent.DEVICE_ID_EMULATION:
			call_deferred("_finish_mouse_release", mouse.button_index, int(_mouse_contact_tokens.get(mouse.button_index, 0)))
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		var new_touch := event as InputEventScreenTouch
		# This only cancels existing world intent. It never admits a GUI finger
		# into world selection or camera ownership.
		if not _active_touch_indices.is_empty() and not _active_touch_indices.has(new_touch.index) and not (deck_owns_point.is_valid() and deck_owns_point.call(new_touch.position)):
			_touch_pan_gesture = true
			_stroke.spoil()
			_cancel_pending_touch_hold()
	# HUD controls can consume a finger release before unhandled input. Keep
	# only gesture bookkeeping here so that release never selects the world,
	# leaves a stale pinch finger, or triggers a delayed long press.
	if event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
		var touch := event as InputEventScreenTouch
		if _active_touch_indices.has(touch.index):
			_released_world_touch_indices[touch.index] = true
		else:
			_released_world_touch_indices.erase(touch.index)
		_active_touch_indices.erase(touch.index)
		_last_touch_input_msec = Time.get_ticks_msec()
		if touch.index == _primary_touch_index:
			_touch_hold_active = false
		# GUI may consume this release before _unhandled_input. Defer cleanup
		# until that dispatch ends so world ownership remains available there.
		call_deferred("_finish_released_touch", touch.index)


func _finish_mouse_release(button: int, token: int) -> void:
	if token == 0 or int(_mouse_contact_tokens.get(button, 0)) != token:
		return
	_mouse_contact_tokens.erase(button)
	if button == MOUSE_BUTTON_LEFT:
		_is_dragging = false
		queue_redraw()


## The generic mouse-suppression clock also includes GUI releases and drags.
func get_last_world_touch_msec() -> int:
	return _last_world_touch_msec


func get_touch_pan_threshold() -> float:
	return touch_tap_slop_px


func _finish_released_touch(index: int) -> void:
	# A synchronous input producer may already have reused this identity for
	# a new press before the deferred callback. Never cancel that new contact.
	if _active_touch_indices.has(index):
		return
	_released_world_touch_indices.erase(index)
	if _active_touch_indices.is_empty():
		_primary_touch_index = -1
		_second_touch_index = -1
		_touch_press_unit = null
		_touch_hold_active = false
		_touch_hold_elapsed = 0.0
		_touch_hold_started_at_msec = 0
		_touch_hold_canceled = false
		_touch_max_displacement_px = 0.0
		_touch_pan_gesture = false
		_stroke.spoil()
		_show_pull()
		_is_dragging = false
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_handle_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		_handle_drag(event as InputEventScreenDrag)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and (_is_dragging or _mouse_contact_tokens.has(MOUSE_BUTTON_RIGHT)):
		_handle_mouse_motion(event as InputEventMouseMotion)


## --- Touch input (mobile) ---

func _handle_touch(event: InputEventScreenTouch) -> void:
	_last_touch_input_msec = Time.get_ticks_msec()
	if event.pressed:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_last_world_touch_msec = _last_touch_input_msec
		_playtest_admit_contact(event.index)
		_released_world_touch_indices.erase(event.index)
		if _active_touch_indices.is_empty():
			_primary_touch_index = event.index
			_primary_touch_msec = _last_touch_input_msec
			_second_touch_index = -1
			_touch_press_unit = null
			_touch_pan_gesture = false
			_touch_max_displacement_px = 0.0
		_active_touch_indices[event.index] = true
		if _active_touch_indices.size() > 1:
			_playtest_classify_contacts("pinch", "additional_world_contact")
			_touch_pan_gesture = true
			_stroke.spoil()
			_cancel_pending_touch_hold()
			_is_dragging = false
		if event.index != _primary_touch_index:
			var rests: bool = _active_touch_indices.has(_primary_touch_index) and _active_touch_indices.size() == 2 \
				and _touch_max_displacement_px < touch_tap_slop_px and _last_touch_input_msec - _primary_touch_msec >= REST_MSEC
			_second_touch_index = event.index if rests else -1
			_second_touch_start = event.position
			if rests:
				_begin_stroke(event.position)
			return
		_drag_start = event.position
		_drag_end = event.position
		# Once a second contact arrives, camera ownership stays latched even
		# if one finger lifts or its release is consumed by a GUI control.
		_touch_pan_gesture = _touch_pan_gesture or _active_touch_indices.size() > 1
		_is_dragging = false
		_touch_hold_active = _holds_allowed() and not _touch_pan_gesture
		_touch_hold_elapsed = 0.0
		_touch_hold_started_at_msec = Time.get_ticks_msec()
		_touch_hold_canceled = _touch_pan_gesture
		_touch_max_displacement_px = 0.0
		_pressed_world = _meant(event.position)
		_pressed_on = null
		if not _touch_pan_gesture:
			_begin_stroke(event.position)
			_touch_press_unit = _pressed_on
	else:
		# A GUI-owned press or an OS-canceled contact is never a world tap.
		# _input may already have removed the contact before GUI routing.
		var owned_world_press: bool = _active_touch_indices.has(event.index) or bool(_released_world_touch_indices.get(event.index, false))
		_released_world_touch_indices.erase(event.index)
		_active_touch_indices.erase(event.index)
		if event.canceled or not owned_world_press:
			_playtest_classify_contact(event.index, "cancel" if event.canceled else "suppressed", "os_canceled" if event.canceled else "no_world_press")
			if event.index == _primary_touch_index:
				_touch_hold_active = false
				_touch_hold_started_at_msec = 0
				_disarm_hold_gesture()
			if event.index in [_primary_touch_index, _second_touch_index]:
				_drop_second_finger()
			if _active_touch_indices.is_empty():
				_finish_released_touch(event.index)
			return
		if event.index != _primary_touch_index:
			var beside: bool = event.index == _second_touch_index and _active_touch_indices.has(_primary_touch_index)
			_second_touch_index = -1
			if beside and _finish_second_finger(event):
				return
			_playtest_classify_contact(event.index, "pinch", "secondary_contact_release")
			if _active_touch_indices.is_empty():
				_finish_released_touch(event.index)
			return
		_drop_second_finger()
		_touch_hold_active = false
		if _hold_gesture_armed:
			_playtest_classify_contact(event.index, "hold", "hold_gesture_release")
			_touch_hold_started_at_msec = 0
			_finish_hold_gesture(event.position)
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			queue_redraw()
			return
		_record_touch_displacement(event.position)
		var held_long_enough: bool = _touch_hold_has_elapsed(Time.get_ticks_msec())
		_touch_hold_started_at_msec = 0
		if _active_touch_indices.is_empty() and not _touch_pan_gesture and not _touch_hold_canceled and held_long_enough and _holds_allowed():
			_playtest_classify_contact(event.index, "hold", "release_threshold")
			_arm_hold_gesture()
			_finish_hold_gesture(event.position)
			queue_redraw()
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			return
		if _active_touch_indices.is_empty() and not _touch_pan_gesture and _touch_max_displacement_px < touch_tap_slop_px:
			_playtest_classify_contact(event.index, "tap", "below_tap_slop")
			_handle_tap(_world_to_screen(_pressed_world), true, _pressed_unit())
		elif _active_touch_indices.is_empty() and _finish_stroke(event):
			pass
		elif _touch_pan_gesture:
			_playtest_classify_contact(event.index, "pan" if _active_touch_indices.is_empty() else "pinch", "camera_owned_movement" if _stroke.is_spoiled() else _stroke.why_not(Time.get_ticks_msec(), _screen_height()))
		else:
			_playtest_classify_contact(event.index, "cancel", "contact_no_longer_actionable")
		if _active_touch_indices.is_empty():
			_finish_released_touch(event.index)
		queue_redraw()


func _handle_drag(event: InputEventScreenDrag) -> void:
	_last_touch_input_msec = Time.get_ticks_msec()
	if not _active_touch_indices.has(event.index):
		# A GUI-owned or unknown contact cannot enter a world gesture by dragging.
		_playtest_note_suppressed_drag(event.index, "gui_or_unknown_contact")
		return
	if event.index != _primary_touch_index:
		if event.index == _second_touch_index:
			_stroke.move(event.position, _last_touch_input_msec)
			if not _is_second_finger_pulling():
				_drop_second_finger()
			_show_pull()
		_touch_pan_gesture = true
		_cancel_pending_touch_hold()
		return
	_drag_end = event.position
	if _second_touch_index < 0:
		_stroke.move(event.position, _last_touch_input_msec)
	elif _drag_start.distance_to(event.position) >= touch_tap_slop_px:
		_drop_second_finger()
	_show_pull()
	if _active_touch_indices.size() > 1:
		_touch_max_displacement_px = maxf(_touch_max_displacement_px, _drag_start.distance_to(_drag_end))
	if _hold_gesture_armed:
		get_viewport().set_input_as_handled()
		queue_redraw()
		return
	if _active_touch_indices.size() > 1:
		_touch_pan_gesture = true
		_cancel_pending_touch_hold()
		queue_redraw()
		return
	var drag_distance := _drag_start.distance_to(_drag_end)
	if drag_distance >= get_touch_pan_threshold():
		_playtest_classify_contact(event.index, "pan", "pan_threshold_crossed")
		_touch_pan_gesture = true
	_record_touch_displacement(_drag_end)
	queue_redraw()


## --- Pulling up or down from a place ---

func _screen_height() -> float:
	return get_viewport().get_visible_rect().size.y


## UP, DOWN, or LOOK for anything that is no pull. A box with people in it is a
## box, and so is a stroke down after a rest when there is nothing to run from.
func _read_pull() -> PullRules.Stroke:
	if deck_tap.is_valid() or unit_command_armed:
		return PullRules.Stroke.LOOK
	if _stroke.is_rough_down() and picked_kind() == TapRules.Picked.SOLDIERS and _began_at_them() and _began_in_fight() and is_picked_in_view():
		_stroke.flees = true
	var stroke: PullRules.Stroke = _stroke.read(Time.get_ticks_msec(), _screen_height(), _hold_gesture_armed)
	if stroke == PullRules.Stroke.TAP or (_hold_gesture_armed and not _people_in_box().is_empty()) \
			or (_hold_gesture_armed and stroke == PullRules.Stroke.DOWN and is_peace()):
		return PullRules.Stroke.LOOK
	return stroke


## What a stroke that lands here may mean when it lifts.
func _begin_stroke(at: Vector2) -> void:
	_stroke.press(at, Time.get_ticks_msec())
	_pressed_world = _meant(at)
	_at_them = -1
	_in_fight = -1
	_beset = null
	_on_own = -1
	_rest_asked = false
	var unit: UnitBase = null if unit_command_armed else _unit_pressed(_world_to_screen(_pressed_world))
	_pressed_on = weakref(unit) if unit != null else null


## `before`: the canvas transform the player has aimed in.
func picture_jumped(before: Transform2D, msec: int) -> void:
	_before_jump = before
	_jump_ends = Time.get_ticks_msec() + msec


## The place of the map a finger means that lands here.
func _meant(at: Vector2) -> Vector2:
	return _before_jump.affine_inverse() * at if Time.get_ticks_msec() < _jump_ends else _screen_to_world(at)


## A thumb pulls beside one that rests. The camera waits until it is clear that
## it does not.
func _is_second_finger_pulling() -> bool:
	if _second_touch_index < 0:
		return false
	var now: int = Time.get_ticks_msec()
	return _stroke.read(now, _screen_height()) != PullRules.Stroke.LOOK or _stroke.why_not(now, _screen_height()) == "short"


func _drop_second_finger() -> void:
	if _second_touch_index >= 0:
		_second_touch_index = -1
		_stroke.spoil()
		_show_pull()


## True if the finger beside a resting one gave an order.
func _finish_second_finger(event: InputEventScreenTouch) -> bool:
	_stroke.move(event.position, Time.get_ticks_msec())
	var ordered: bool = false
	if _touch_max_displacement_px < touch_tap_slop_px:
		if _stroke.read(Time.get_ticks_msec(), _screen_height()) == PullRules.Stroke.TAP:
			_playtest_classify_contact(event.index, "tap", "secondary_contact_release")
			_handle_tap(_world_to_screen(_pressed_world), true, _node_pressed_on())
			ordered = true
		else:
			ordered = _finish_pull(event.index)
	_stroke.spoil()
	_show_pull()
	return ordered


func _began_at_them() -> bool:
	if _at_them < 0:
		_at_them = int(_is_at_them(_pressed_world, _node_pressed_on()))
	return _at_them == 1


## With an enemy only in sight a long stroke is a look round, however hasty.
func _began_in_fight() -> bool:
	if _in_fight < 0:
		_in_fight = int(in_fight.is_valid() and bool(in_fight.call()))
	return _in_fight == 1


## On one of the picked soldiers, or on an enemy near enough to fight them.
func _is_at_them(world_pos: Vector2, pressed: Node2D) -> bool:
	var men: Array = selected.filter(func(entry: Variant) -> bool: return _is_current_selection_entry(entry) and entry is UnitBase)
	var enemy: Node2D = pressed if _is_enemy(pressed) else _enemy_near(world_pos)
	if enemy != null and men.any(func(unit: UnitBase) -> bool:
			return FieldOrders.tiles_between(unit.global_position, enemy.global_position) <= PullBack.NEAR_TILES):
		return true
	var on: float = _screen_px_to_world_radius(ON_THEM_PX if is_peace() else BY_THEM_PX)
	return men.any(func(unit: UnitBase) -> bool: return _unit_figure_distance(unit, world_pos) <= on)


func _pull_order(stroke: PullRules.Stroke) -> TapRules.Order:
	var picked: TapRules.Picked = picked_kind()
	if stroke == PullRules.Stroke.UP and picked == TapRules.Picked.NOTHING:
		picked = _kind_of(just_sent())
	if stroke == PullRules.Stroke.DOWN and picked == TapRules.Picked.NOTHING and not _who_is_beset().is_empty():
		return TapRules.Order.BACK
	if stroke == PullRules.Stroke.UP and picked == TapRules.Picked.SOLDIERS and boar_pulled_on(_pressed_world) != null:
		return TapRules.Order.NEXT  # A boar is hunted, not fought on the way.
	return TapRules.pull(picked, stroke, stroke == PullRules.Stroke.DOWN and picked == TapRules.Picked.SOLDIERS and _began_at_them())


## Nobody is picked and the stroke began on one of yours who fights: he and those
## around him. After a rest a stroke down draws a box.
func _who_is_beset() -> Array:
	if _hold_gesture_armed or not beset_at.is_valid():
		return []
	if _beset == null:
		_beset = beset_at.call(_pressed_world, _screen_px_to_world_radius(ON_THEM_PX))
	return _beset.filter(func(entry: Variant) -> bool: return _is_current_selection_entry(entry))


## NEXT once a finger has rested in its place long enough, for those in the hand or
## those who have just left it. On something of your own it stays a slow tap.
func _rest_order() -> TapRules.Order:
	if not _hold_gesture_armed or _is_box(_drag_end) or Time.get_ticks_msec() - _primary_touch_msec < REST_FOR_NEXT_MSEC:
		return TapRules.Order.NONE
	return TapRules.Order.NEXT if _can_be_next() else TapRules.Order.NONE


## Resting here gives those who are picked, or have just been sent, a next order. With
## nobody in the hand a slow tap on a job stays that job.
func _can_be_next() -> bool:
	if unit_command_armed:
		return false
	var picked: TapRules.Picked = picked_kind()
	var left: bool = picked == TapRules.Picked.NOTHING
	if left:
		picked = _kind_of(just_sent())
	if TapRules.pull(picked, PullRules.Stroke.UP) == TapRules.Order.NONE:
		return false
	if _on_own < 0:
		var under: TapRules.Under = _find_under(_pressed_world, true, picked, _node_pressed_on())["under"]
		_on_own = int(_is_second_tap(_world_to_screen(_pressed_world)) or under in [TapRules.Under.OWN_UNIT, TapRules.Under.OWN_BUILDING]
			or left and (under == TapRules.Under.RESOURCE or _get_resource_at(_pressed_world, true) != null))
	return _on_own == 0


## The finger lies still, not yet long enough, and the ring round it fills.
func _rests_for_next() -> bool:
	return (_touch_hold_active and not _touch_hold_canceled and _holds_allowed() or _hold_gesture_armed) and not _is_box(_drag_end) \
		and Time.get_ticks_msec() - _primary_touch_msec >= REST_SHOWS_MSEC and _can_be_next()


## The other thumb lies on Army: who it means is picked as soon as this finger
## has rested, so that one sees what lifting it does.
func _ask_button() -> void:
	if _hold_gesture_armed and not _rest_asked and not _is_box(_drag_end) and Time.get_ticks_msec() - _primary_touch_msec >= REST_FOR_NEXT_MSEC:
		_rest_asked = true
		if before_tap.is_valid():
			before_tap.call()


func _show_pull() -> void:
	var order: TapRules.Order = _pull_order(_read_pull())
	if order == TapRules.Order.NONE:
		order = _rest_order()
	if order != _pull_shown:
		if order == TapRules.Order.NEXT and _hold_gesture_armed and not _is_box(_drag_end):
			# Safari has no buzz, so there is a sound too.
			AudioManager.play_ui("button_click")
			HAPTICS.tap()
		_pull_shown = order
		pulling.emit(order, _pressed_world)
		queue_redraw()


## A finger that moved and lifted: true if it was a tap or an order all the
## same. The view then goes back to where the finger found it.
func _finish_stroke(event: InputEventScreenTouch) -> bool:
	_stroke.move(event.position, Time.get_ticks_msec())
	if _stroke.read(Time.get_ticks_msec(), _screen_height()) == PullRules.Stroke.TAP:
		_playtest_classify_contact(event.index, "tap", "slipped")
		_take_back_pan()
		_handle_tap(_world_to_screen(_pressed_world), true, _node_pressed_on())
		return true
	return _finish_pull(event.index)


func _finish_pull(index: int) -> bool:
	# Read it first: a new pick forgets the finger.
	var stroke: PullRules.Stroke = _read_pull()
	if stroke != PullRules.Stroke.LOOK and before_tap.is_valid():
		before_tap.call()
	_prune_stale_selection()
	var order: TapRules.Order = _pull_order(stroke)
	if order == TapRules.Order.NONE:
		if _stroke.is_hasty_down(Time.get_ticks_msec()) and picked_kind() == TapRules.Picked.SOLDIERS and _began_in_fight() and is_picked_in_view():
			looked_away.emit()
		return false
	_playtest_classify_contact(index, "pull_up" if stroke == PullRules.Stroke.UP else "pull_down", "held" if _hold_gesture_armed else "quick")
	_carry_out_from_start(order)
	return true


## An order of a finger that pulled or rested, for the place where it landed.
func _carry_out_from_start(order: TapRules.Order) -> void:
	_playtest_pointer_source = "touch"
	_take_back_pan()
	runners.clear()
	if order == TapRules.Order.BACK and selected.is_empty():
		fall_back.call(_who_is_beset())
		get_viewport().set_input_as_handled()
		return
	if order in [TapRules.Order.NEXT, TapRules.Order.STORM] and selected.is_empty():
		_take_back_sent()
	var node: Node2D = null
	var seen: Dictionary = {}
	if order in [TapRules.Order.NEXT, TapRules.Order.STORM] and picked_kind() == TapRules.Picked.SOLDIERS:
		var found: Dictionary = _find_under(_pressed_world, true, TapRules.Picked.SOLDIERS, _node_pressed_on())
		seen = found.get("seen", {})
		if found["under"] in [TapRules.Under.ENEMY, TapRules.Under.SITE]:
			node = found["node"]
	_carry_out(order, node, _world_to_screen(_pressed_world), seen)
	get_viewport().set_input_as_handled()


func _node_pressed_on() -> Node2D:
	return _pressed_on.get_ref() as Node2D if _pressed_on != null else null


## What a stroke on the small map would do now with those in hand, or with those who
## have just been sent, who only take a pull up. `soldiers`: a button that is held
## picks some first. In peace nobody runs: a stroke down looks round like any other.
func small_pull(stroke: PullRules.Stroke, soldiers: bool = false) -> TapRules.Order:
	if deck_tap.is_valid() or unit_command_armed or stroke == PullRules.Stroke.DOWN and not soldiers and not (in_danger.is_valid() and bool(in_danger.call())):
		return TapRules.Order.NONE
	var picked: TapRules.Picked = TapRules.Picked.SOLDIERS if soldiers else picked_kind()
	if stroke == PullRules.Stroke.UP and picked == TapRules.Picked.NOTHING:
		picked = _kind_of(just_sent())
	return TapRules.pull(picked, stroke)


## A stroke on the small map, for a place that need not be on the screen. `site`: the
## shrine or Sacred Site there, `seen`: the building of theirs, see building_seen_at.
## `soldiers`: a held button has picked them for it.
func pull_far(stroke: PullRules.Stroke, place: Vector2, site: Node2D, seen: Dictionary, soldiers: bool = false) -> void:
	_prune_stale_selection()
	var order: TapRules.Order = small_pull(stroke, soldiers)
	if order == TapRules.Order.NONE:
		return
	_playtest_pointer_source = "touch"
	runners.clear()
	var aims: bool = order in [TapRules.Order.NEXT, TapRules.Order.STORM]
	if aims and selected.is_empty():
		_take_back_sent()
	aims = aims and picked_kind() == TapRules.Picked.SOLDIERS
	_carry_out(order, site if aims else null, _world_to_screen(place), seen if aims else {})


## For one more order those who have just been sent are in the hand once more.
func _take_back_sent() -> void:
	gives_back = true
	select_many(just_sent())
	gives_back = false


func _take_back_pan() -> void:
	if game_map != null and game_map.has_method("take_back_pan"):
		game_map.take_back_pan()


func _holds_allowed() -> bool:
	return GameManager.hold_shortcuts_enabled and not deck_tap.is_valid()


func _touch_hold_has_elapsed(now_msec: int) -> bool:
	return not _touch_hold_canceled and _touch_hold_started_at_msec > 0 \
		and now_msec - _touch_hold_started_at_msec >= int(round(long_press_threshold * 1000.0))


func _cancel_pending_touch_hold() -> void:
	_touch_press_unit = null
	_touch_hold_active = false
	_touch_hold_canceled = true
	_touch_hold_started_at_msec = 0
	_disarm_hold_gesture()


func _record_touch_displacement(screen_pos: Vector2) -> void:
	if _hold_gesture_armed:
		return
	_touch_max_displacement_px = maxf(_touch_max_displacement_px, _drag_start.distance_to(screen_pos))
	if _touch_max_displacement_px >= get_touch_pan_threshold():
		_touch_pan_gesture = true
		_cancel_pending_touch_hold()


## --- Mouse input (desktop / testing) ---

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	# Mouse→touch emulation stamps the touch timer on a physical left click.
	# A subsequent physical right click is a distinct desktop command, while
	# synthesized mouse events must not duplicate the touch interaction.
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
	elif _should_ignore_mouse_input():
		return
	_prune_stale_selection()
	if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	if event.pressed:
		_mouse_contact_sequence += 1
		_mouse_contact_tokens[event.button_index] = _mouse_contact_sequence
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_right_mouse_start = event.position
			_right_mouse_max_displacement = 0.0
			return
		_drag_start = event.position
		_drag_end = event.position
		_left_mouse_max_displacement = 0.0
		_is_dragging = true
		return
	var owned_world_press: bool = _mouse_contact_tokens.has(event.button_index)
	_mouse_contact_tokens.erase(event.button_index)
	if event.button_index == MOUSE_BUTTON_RIGHT:
		_right_mouse_max_displacement = maxf(_right_mouse_max_displacement, _right_mouse_start.distance_to(event.position))
		if owned_world_press and not event.canceled and _right_mouse_max_displacement < _mouse_drag_threshold and not selected.is_empty():
			_handle_right_click(event.position)
		return
	_is_dragging = false
	if owned_world_press and not event.canceled:
		var drag_distance := maxf(_left_mouse_max_displacement, _drag_start.distance_to(event.position))
		if drag_distance < _mouse_drag_threshold:
			_handle_tap(event.position, false)
		else:
			_drag_end = event.position
			_finish_drag_select()
	queue_redraw()


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if _mouse_contact_tokens.has(MOUSE_BUTTON_RIGHT) and event.device != InputEvent.DEVICE_ID_EMULATION:
		_right_mouse_max_displacement = maxf(_right_mouse_max_displacement, _right_mouse_start.distance_to(event.position))
	if _should_ignore_mouse_input():
		return
	if _is_dragging:
		_drag_end = event.position
		_left_mouse_max_displacement = maxf(_left_mouse_max_displacement, _drag_start.distance_to(event.position))
		queue_redraw()


## --- Tap / click logic ---

func _handle_tap(screen_pos: Vector2, is_touch_input: bool, pressed_unit: Node2D = null) -> void:
	if deck_tap.is_valid():
		deck_tap.call(screen_pos)
		return
	_playtest_pointer_source = "touch" if is_touch_input else "mouse"
	_prune_stale_selection()
	if is_touch_input and before_tap.is_valid():
		before_tap.call()
	if is_touch_input and (_takes_kind(screen_pos) or _is_done_here(screen_pos)):
		if again_tap.is_valid() and _is_done_here(screen_pos) and again_tap.call(_screen_to_world(screen_pos), _landed_after(_done_msec)):
			_note_done(screen_pos)
		get_viewport().set_input_as_handled()
		return
	var world_pos := _screen_to_world(screen_pos)
	# A one-shot command from the keyboard owns the next tap, whatever lies
	# under it.
	if unit_command_armed and _has_selected_units():
		_record_touch_input(screen_pos, world_pos, "armed_command", null, null, _world_to_tile(world_pos))
		move_command.emit(_world_to_tile(world_pos))
	else:
		var picked: TapRules.Picked = picked_kind()
		if is_touch_input and picked == TapRules.Picked.SOLDIERS and job_tap.is_valid() and is_peace() and _enemy_near(world_pos) == null and job_tap.call(world_pos):
			_note_done(screen_pos)
			get_viewport().set_input_as_handled()
			return
		var found: Dictionary = _find_under(world_pos, is_touch_input, picked, pressed_unit)
		var seen: Dictionary = found.get("seen", {})
		var place: Vector2 = found["node"].global_position if found["node"] != null else world_pos
		if picked == TapRules.Picked.NOTHING and bare_tap.is_valid() and bare_tap.call(found, world_pos):
			_note_done(screen_pos)
			get_viewport().set_input_as_handled()
			return
		_carry_out(TapRules.order(picked, found["under"], seen.is_empty() and _leads_away(picked, place)), found["node"], screen_pos, seen, is_touch_input)
	if is_touch_input:
		get_viewport().set_input_as_handled()


func _takes_kind(screen_pos: Vector2) -> bool:
	var again: bool = _is_second_tap(screen_pos)
	var man: UnitBase = _tapped_man.get_ref() as UnitBase if _tapped_man != null else null
	_tapped_man = null
	if again:
		select_many(kind_around.call(man))
		_tapped_msec = Time.get_ticks_msec()
	return again


## This finger landed quickly on the man the tap before has picked, however long
## it stays there.
func _is_second_tap(screen_pos: Vector2) -> bool:
	var man: UnitBase = _tapped_man.get_ref() as UnitBase if _tapped_man != null else null
	return man != null and selected.size() == 1 and selected[0] == man and kind_around.is_valid() \
		and _landed_after(_tapped_msec) <= SECOND_TAP_MSEC and screen_pos.distance_to(_tapped_spot) <= SECOND_TAP_PX


## How long after `msec` the finger of this tap landed.
func _landed_after(msec: int) -> int:
	return (_primary_touch_msec if _primary_touch_msec > msec else Time.get_ticks_msec()) - msec


## The tap before has done something here, and nobody was picked or let go since:
## one more in the same hurry means nothing.
func _is_done_here(screen_pos: Vector2) -> bool:
	return _picks == _done_picks and _done_spot.is_finite() and _landed_after(_done_msec) <= LET_GO_MSEC \
		and screen_pos.distance_to(_world_to_screen(_done_spot)) <= SECOND_TAP_PX


## `at`: where the finger is, which stays without a meaning for a moment.
func _let_go_by_hand(at: Vector2 = Vector2.INF) -> void:
	_let_go_msec = Time.get_ticks_msec()
	_clear_selection()
	_note_done(at)


func _note_done(at: Vector2) -> void:
	_done_spot = _screen_to_world(at) if at.is_finite() else Vector2.INF
	_done_msec = Time.get_ticks_msec()
	_done_picks = _picks


## A finger on the map has let people go a moment ago. What it does now belongs
## to that and is no job for anybody.
func let_go_recently() -> bool:
	return Time.get_ticks_msec() - _let_go_msec < LET_GO_MSEC


func is_peace() -> bool:
	return not in_peace.is_valid() or bool(in_peace.call())


func _leads_away(picked: TapRules.Picked, place: Vector2) -> bool:
	runners.clear()
	if picked == TapRules.Picked.SOLDIERS and leads_away.is_valid():
		runners = leads_away.call(place)
	return not runners.is_empty()


func picked_kind() -> TapRules.Picked:
	var people: TapRules.Picked = _kind_of(selected)
	if people != TapRules.Picked.NOTHING or selected.is_empty():
		return people
	if _has_selected_villager_producer():
		return TapRules.Picked.TOWN
	return TapRules.Picked.HERD if _has_selected_herd() else TapRules.Picked.BUILDING


## NOTHING without any of your people among them.
func _kind_of(entries: Array[Node2D]) -> TapRules.Picked:
	var soldiers: int = 0
	var walkers: int = 0
	var villagers: int = 0
	for entry: Variant in entries:
		if not _is_current_selection_entry(entry) or not entry is UnitBase or entry.player_owner != 0:
			continue
		if entry is Villager:
			villagers += 1
		elif entry.damage > 0.0 and entry.unit_type != UnitData.UnitType.SCOUT:
			soldiers += 1
		else:
			walkers += 1
	return TapRules.who(soldiers, walkers, villagers)


## One of the picked people is on the screen, from the hips up at least.
func is_picked_in_view() -> bool:
	var screen: Rect2 = get_viewport().get_visible_rect()
	return selected.any(func(entry: Variant) -> bool:
		if not _is_current_selection_entry(entry) or not entry is UnitBase:
			return false
		var feet: Vector2 = _drawn_position(entry)
		return screen.has_point(_world_to_screen(feet)) or screen.has_point(_world_to_screen(feet + ArmyPicker.BODY)))


## {"under": TapRules.Under, "node": what was touched, or null for the ground,
## "seen": see building_seen_at, for soldiers}.
func _find_under(world_pos: Vector2, touch: bool, picked: TapRules.Picked, pressed_unit: Node2D) -> Dictionary:
	var pressed: Node2D = pressed_unit if _is_current_selection_entry(pressed_unit) else null
	if picked == TapRules.Picked.SOLDIERS:
		var enemy: Node2D = _enemy_near(world_pos)
		if enemy == null and _is_enemy(pressed):
			enemy = pressed
		var another: UnitBase = _another_man_at(world_pos, enemy, pressed)
		if another != null:
			return {"under": TapRules.Under.OWN_UNIT, "node": another}
		if enemy != null:
			return {"under": TapRules.Under.ENEMY, "node": enemy}
		var site: Node2D = _site_near(world_pos)
		if site != null:
			return {"under": TapRules.Under.SITE, "node": site}
		var own: Node2D = _own_before_order(world_pos, pressed, touch)
		if own != null:
			return {"under": TapRules.Under.OWN_UNIT if own is UnitBase else TapRules.Under.OWN_BUILDING, "node": own}
		return {"under": TapRules.Under.GROUND, "node": null, "seen": building_seen_at(world_pos)}
	if picked == TapRules.Picked.WALKERS:
		var post: BuildingBase = _own_building_near(world_pos)
		var trades: bool = post != null and post.building_type == BuildingData.BuildingType.TRADE_POST \
			and selected.any(func(unit: Node2D) -> bool: return unit is Trader)
		if trades:
			return {"under": TapRules.Under.TRADE_POST, "node": post}
		var other: UnitBase = _own_man_at(world_pos, pressed)
		if other != null and other.is_selected and not is_peace():
			other = null
		return {"under": TapRules.Under.OWN_UNIT if other != null else TapRules.Under.GROUND, "node": other}
	var resource: Node2D = _get_resource_at(world_pos, touch)
	var node: Node2D = pressed if pressed != null else _get_node_at(world_pos, touch)
	if pressed == null and picked == TapRules.Picked.NOTHING and _is_only_passed(node, resource, world_pos):
		node = null
	if node != null and _is_enemy(node) and not node.is_in_group("sacred_sites"):
		return {"under": TapRules.Under.ENEMY, "node": node}
	# Beside the picture of a house the finger means the berries that grow there.
	if picked == TapRules.Picked.NOTHING and node is BuildingBase and resource != null and not _is_touch_on_building_facade(node, world_pos) \
			and (resource is WildlifeNode or resource.resource_type != "wood"):
		return {"under": TapRules.Under.RESOURCE, "node": resource}
	var gathers: bool = picked in [TapRules.Picked.VILLAGERS, TapRules.Picked.TOWN]
	# A worker standing on the bush does not hide the bush from other workers.
	if gathers and resource != null and (node == null or node == resource or node is Villager):
		return {"under": TapRules.Under.RESOURCE, "node": resource}
	if node is BuildingBase:
		var building := node as BuildingBase
		if picked == TapRules.Picked.VILLAGERS:
			if resource != null and not _is_touch_on_building_facade(building, world_pos):
				return {"under": TapRules.Under.RESOURCE, "node": resource}
			if _is_under_construction(building):
				return {"under": TapRules.Under.WORK, "node": building}
			if _home_building_order(building) != "":
				return {"under": TapRules.Under.SHELTER, "node": building}
		return {"under": TapRules.Under.OWN_BUILDING, "node": building}
	if node is UnitBase:
		return {"under": TapRules.Under.OWN_UNIT, "node": node}
	if resource != null:
		var own_sheep: bool = resource is WildlifeNode and (resource as WildlifeNode).is_herdable_by(0)
		return {"under": TapRules.Under.OWN_UNIT if own_sheep else TapRules.Under.RESOURCE, "node": resource}
	if node != null and node.is_in_group("sacred_sites"):
		return {"under": TapRules.Under.SITE, "node": node}
	return {"under": TapRules.Under.GROUND, "node": null}


func _carry_out(order: TapRules.Order, node: Node2D, screen_pos: Vector2, seen: Dictionary = {}, by_touch: bool = true) -> void:
	var world_pos := _screen_to_world(screen_pos)
	var tile: Vector2i = _world_to_tile(world_pos)
	if order in [TapRules.Order.MARCH, TapRules.Order.STORM] and node != null:
		tile = _world_to_tile(node.global_position)
	elif not seen.is_empty():
		tile = seen["tile"]
		world_pos = game_map.tile_to_world(tile)
	seen_name = str(seen.get("name", ""))
	order_place = node.global_position if node != null else world_pos
	_record_touch_input(screen_pos, world_pos, String(TapRules.Order.find_key(order)).to_lower(), node, null, tile)
	match order:
		TapRules.Order.MARCH, TapRules.Order.STORM, TapRules.Order.RUN, TapRules.Order.WALK:
			ground_tap_order = "attack" if order == TapRules.Order.MARCH else "storm" if order == TapRules.Order.STORM else "run" if order == TapRules.Order.RUN and not runners.is_empty() else ""
			move_command.emit(tile)
			ground_tap_order = ""
		TapRules.Order.NEXT:
			var enemy: Node2D = node if node != null and _is_enemy(node) and not is_site(node) else null
			queue_order_command.emit(node.global_position if node != null else world_pos, enemy)
		TapRules.Order.ATTACK:
			attack_command.emit(node)
		TapRules.Order.GATHER, TapRules.Order.GATHER_POINT:
			gather_command.emit(node)
		TapRules.Order.WORK:
			build_command.emit(node)
		TapRules.Order.SHELTER:
			match _home_building_order(node):
				"garrison": garrison_command.emit(node)
				"lure": lure_command.emit(node)
				_: dropoff_command.emit(node)
		TapRules.Order.TRADE:
			_try_trade_target(node)
		TapRules.Order.PICK:
			if node in selected:
				if _landed_after(_tapped_msec) > SECOND_TAP_MSEC:
					MatchDiary.note("let go: tap on one")
					_let_go_by_hand(screen_pos)
				elif kind_around.is_valid() and node is UnitBase and selected.size() == 1:
					select_many(kind_around.call(node))
				return
			if node is UnitBase and (node as UnitBase).unit_type == UnitData.UnitType.SCOUT:
				take_scout(node)
			else:
				select_single(node)
				_tapped_man = weakref(node)
				_touched = _tapped_man
			_tapped_spot = screen_pos
			_tapped_msec = Time.get_ticks_msec()
			return
		TapRules.Order.LET_GO:
			_clear_selection()
			return
		TapRules.Order.TELL:
			if told.has_connections():
				told.emit(node)
			else:
				select_single(node)
			return
		TapRules.Order.BACK:
			fall_back.call(selected.duplicate())
			return
		TapRules.Order.NONE:
			found_nothing.emit(world_pos)
			return
	if order_out(order, node, screen_pos, by_touch):
		return
	if order in [TapRules.Order.WALK, TapRules.Order.NEXT] and is_scout_in_hand():
		_give_back(order == TapRules.Order.WALK)
		_note_done(screen_pos)
	elif order in [TapRules.Order.GATHER, TapRules.Order.WORK, TapRules.Order.SHELTER, TapRules.Order.WALK, TapRules.Order.TRADE] \
			and picked_kind() in [TapRules.Picked.VILLAGERS, TapRules.Picked.WALKERS] and not _was_refused(node):
		_clear_selection()
		_note_done(screen_pos)


## An order for the picked is out: everybody hears of it. Soldiers sent to
## `order_place` leave the hand with it where no fight you watch needs one: true.
func order_out(order: TapRules.Order, node: Node2D, at: Vector2 = Vector2.INF, by_touch: bool = true) -> bool:
	sends_off = by_touch and picked_kind() == TapRules.Picked.SOLDIERS and leaves_hand.is_valid() and leaves_hand.call(order, order_place, node)
	order_given.emit(order, node)
	var gone: bool = sends_off
	sends_off = false
	if gone:
		_send_off(at)
	return gone


## Nobody has to put them down, and the next tap means somebody else.
func _send_off(at: Vector2) -> void:
	var men: Array[Node2D] = selected.duplicate()
	for man: Node2D in men:
		if man is UnitBase:
			(man as UnitBase).fade_ring()
	MatchDiary.note("let go: sent")
	gives_back = true
	_clear_selection()
	gives_back = false
	keep_sent(men)
	_note_done(at)
	_let_go_msec = Time.get_ticks_msec()
	sent_off.emit()


func keep_sent(people: Array[Node2D]) -> void:
	_sent = people
	_sent_msec = Time.get_ticks_msec()


## Those who left the hand with their order a moment ago, while nobody else was
## picked since.
func just_sent() -> Array[Node2D]:
	var people: Array[Node2D] = []
	if selected.is_empty() and Time.get_ticks_msec() - _sent_msec <= SENT_MSEC:
		people.assign(_sent.filter(func(entry: Variant) -> bool: return _is_current_selection_entry(entry)))
	return people


## Somebody explains the pull up: they are not forgotten meanwhile.
func wait_for_next() -> void:
	_sent_msec = Time.get_ticks_msec()


## Whoever was picked waits until the next tap has sent the Scout.
func take_scout(scout: UnitBase) -> void:
	if not is_scout_in_hand():
		_before_scout.assign(selected if picked_kind() == TapRules.Picked.SOLDIERS else [])
	_borrowed_scout = true
	select_many([scout] as Array[Node2D])


func is_scout_in_hand() -> bool:
	return not selected.is_empty() and selected.all(func(entry: Variant) -> bool:
		return _is_current_selection_entry(entry) and entry is UnitBase and entry.unit_type == UnitData.UnitType.SCOUT)


## A tap on the small map while a Scout is in hand.
func send_scout(place: Vector2) -> void:
	order_place = place
	ground_tap_order = ""
	move_command.emit(_world_to_tile(place))
	order_given.emit(TapRules.Order.WALK, null)
	_give_back()


## The Scout leaves the hand. Those who were picked before him come back to it only
## when a fight needs them. `tells`: the line says so.
func _give_back(tells: bool = true) -> void:
	if not is_scout_in_hand():
		return
	var scouts: Array[Node2D] = selected.duplicate()
	var again: Array[Node2D] = []
	if _borrowed_scout:
		again.assign(_before_scout.filter(func(entry: Variant) -> bool: return _is_current_selection_entry(entry)))
		if is_peace() and not is_in_fight(again):
			again.clear()
	_borrowed_scout = false
	_before_scout.clear()
	gives_back = true
	select_many(again)
	gives_back = false
	if again.is_empty():
		keep_sent(scouts)
	if tells:
		scout_sent.emit(again.size())


## One of them strikes somebody who can hurt him, or was hit a moment ago.
static func is_in_fight(people: Array) -> bool:
	return people.any(func(entry: Variant) -> bool:
		if not is_instance_valid(entry) or not entry is UnitBase:
			return false
		if entry.get_seconds_since_hit() <= PullBack.HIT_SECONDS:
			return true
		return entry.current_state == UnitBase.State.ATTACKING and [entry.attack_target, entry.attack_building_target].any(func(target: Variant) -> bool:
			return is_instance_valid(target) and PullBack._can_hurt(target)))


## A Farm that has its worker takes nobody else: they stay picked for a better one.
func _was_refused(node: Node2D) -> bool:
	return node is BuildingBase and (node as BuildingBase).provides_food and (node as BuildingBase).state == BuildingBase.State.ACTIVE \
		and not NetworkSession.is_client() \
		and not selected.any(func(unit: Node2D) -> bool: return unit is Villager and (unit as Villager).gather_target == node)


## The finger lies on an animal, and your man who is found there only stands beside it.
func _is_only_passed(man: Node2D, prey: Node2D, world_pos: Vector2) -> bool:
	return man is UnitBase and prey is WildlifeNode and not _is_enemy(man) and not _is_touch_on_unit_body(man, world_pos) and not _is_touch_on_unit_echo(man, world_pos) \
		and (prey.global_position.distance_to(world_pos) <= _screen_px_to_world_radius(PREY_HIT_PX) or bool(prey.is_sprite_body_hit(world_pos)))


## The enemy building one remembers here and cannot see now, or {}: see FogMemory.building_at.
func building_seen_at(world_pos: Vector2) -> Dictionary:
	var memory: Node2D = game_map.fog_memory if game_map != null and "fog_memory" in game_map else null
	return memory.building_at(world_pos) if is_instance_valid(memory) else {}


## The unit under a finger that just landed. It stays the target when it walks
## on while the finger is still down.
func _unit_pressed(screen_pos: Vector2) -> UnitBase:
	match picked_kind():
		TapRules.Picked.SOLDIERS:
			var spot: Vector2 = _screen_to_world(screen_pos)
			var enemy: Node2D = enemy_at(screen_pos)
			var another: UnitBase = _another_man_at(spot, enemy, null)
			if another != null:
				return another
			return (enemy if enemy != null else _own_before_order(spot, null, true)) as UnitBase
		TapRules.Picked.WALKERS: return _own_man_at(_screen_to_world(screen_pos), null)
		TapRules.Picked.NOTHING:
			var place: Vector2 = _screen_to_world(screen_pos)
			var man := _get_node_at(place, true) as UnitBase
			return null if _is_only_passed(man, _get_resource_at(place, true), place) else man
	return _get_node_at(_screen_to_world(screen_pos), true) as UnitBase


func _pressed_unit() -> Node2D:
	return _touch_press_unit.get_ref() as Node2D if _touch_press_unit != null else null


## A visible enemy within a thumb's reach of this point of the screen.
func enemy_at(screen_pos: Vector2) -> Node2D:
	return _enemy_near(_screen_to_world(screen_pos))


func site_at(screen_pos: Vector2) -> Node2D:
	return _site_near(_screen_to_world(screen_pos))


func own_building_at(screen_pos: Vector2) -> BuildingBase:
	return _own_building_near(_screen_to_world(screen_pos))


## Your own soldier or Scout under the finger.
## Not a villager, whom one marches to so that he is guarded, and nobody where
## the picked fight: there a tap is an order.
## `standing`: with others in the hand he must be hit himself, and who only walks past
## there does not count, unless he is picked or a Scout.
func _own_man_at(world_pos: Vector2, pressed: Node2D, standing: bool = false) -> UnitBase:
	if _is_melee_at(world_pos):
		return null
	if _is_own_man(pressed):
		return pressed
	var best: UnitBase = null
	var nearest: float = INF
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if not _is_own_man(entry):
			continue
		var man := entry as UnitBase
		if standing and man.current_state == UnitBase.State.MOVING and not man.is_selected and man.unit_type != UnitData.UnitType.SCOUT:
			continue
		var held: bool = man.is_selected
		var away: float = _unit_figure_distance(man, world_pos, not held)
		var scout: bool = man.unit_type == UnitData.UnitType.SCOUT
		var reach: float = _screen_px_to_world_radius(SCOUT_HIT_PX if scout else (PICKED_HIT_PX if held or standing else OWN_HIT_PX))
		if away < nearest and (away <= reach or _is_touch_on_unit_echo(man, world_pos) or (scout and _is_touch_on_unit_body(man, world_pos))):
			nearest = away
			best = man
	return best


func _is_own_man(entry: Node) -> bool:
	return entry is UnitBase and (entry.damage > 0.0 or entry.unit_type == UnitData.UnitType.SCOUT) and not entry is Villager \
		and _is_current_selection_entry(entry) and not _is_enemy(entry)


## What of your own a tap means before it is an order for the soldiers in your
## hand. In peace one of your people right under the finger, never a building: they
## are called there. With enemies in view, too, the Scout, who rides by himself, unless
## they fight before your eyes, and a soldier who is by himself. In a fight else nothing,
## but while it goes on out of view, a tap at home means your town and does not call them
## out of it.
func _own_before_order(world_pos: Vector2, pressed: Node2D, touch: bool) -> Node2D:
	var man: UnitBase = _own_man_at(world_pos, pressed, true)
	if is_peace():
		return man if man != null else _own_villager_at(world_pos, pressed)
	var fights: bool = is_in_fight(selected)
	if man != null and man.unit_type == UnitData.UnitType.SCOUT and not man.is_selected and not (fights and is_picked_in_view()):
		return man
	man = _man_by_himself(world_pos, pressed)
	if man != null:
		return man
	if is_picked_in_view() or not fights:
		return null
	var own: Node2D = pressed if pressed != null else _get_node_at(world_pos, touch)
	return own if (own is UnitBase or own is BuildingBase) and not _is_enemy(own) else null


## Your soldier under the finger who stands or walks far from any enemy and from the others:
## he has no part in the fight, and nobody runs to him from it. While those in the hand are
## losing theirs every tap leads them out.
func _man_by_himself(world_pos: Vector2, pressed: Node2D) -> UnitBase:
	var man: UnitBase = _own_man_at(world_pos, pressed)
	if man == null or man.is_selected or man.unit_type == UnitData.UnitType.SCOUT or is_losing.is_valid() and bool(is_losing.call()):
		return null
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if entry == man or not _is_current_selection_entry(entry) or not entry is UnitBase or entry.unit_type == UnitData.UnitType.SCOUT:
			continue
		var away: float = FieldOrders.tiles_between(entry.global_position, man.global_position)
		if away <= SAFE_TILES and _is_enemy(entry) and _is_armed(entry) or away <= ALONE_TILES and _is_own_man(entry):
			return null
	return man


## He has touched one man, who is alone in the hand, and now touches another soldier of
## his: that one is meant, also in the middle of a fight, unless an enemy or the first
## one is nearer to the finger.
func _another_man_at(world_pos: Vector2, enemy: Node2D, pressed: Node2D) -> UnitBase:
	if selected.size() != 1 or _touched == null or selected[0] != _touched.get_ref():
		return null
	if _is_own_man(pressed) and not pressed.is_selected and pressed.unit_type != UnitData.UnitType.SCOUT:
		return pressed
	var best: UnitBase = null
	var nearest: float = _screen_px_to_world_radius(OWN_HIT_PX if enemy == null or enemy is UnitBase else PICKED_HIT_PX)
	if enemy is UnitBase:
		nearest = minf(nearest, _unit_figure_distance(enemy, world_pos))
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if not _is_own_man(entry) or entry.unit_type == UnitData.UnitType.SCOUT:
			continue
		var away: float = _unit_figure_distance(entry, world_pos)
		if away < nearest:
			nearest = away
			best = entry
	return best if best != null and not best.is_selected else null


## Your villager under the finger himself, who stands there. Beside him is ground: one
## marches there to guard him.
func _own_villager_at(world_pos: Vector2, pressed: Node2D) -> Villager:
	if pressed is Villager and not _is_enemy(pressed):
		return pressed
	var best: Villager = null
	var nearest: float = INF
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if not entry is Villager or not _is_current_selection_entry(entry) or _is_enemy(entry) or _only_passes(entry):
			continue
		var away: float = _unit_figure_distance(entry, world_pos)
		if away < nearest and (away <= _screen_px_to_world_radius(PICKED_HIT_PX) or _is_touch_on_unit_body(entry, world_pos) or _is_touch_on_unit_echo(entry, world_pos)):
			nearest = away
			best = entry
	return best


## On her way somewhere, to her work or home with a load.
static func _only_passes(worker: Villager) -> bool:
	return worker.current_state == UnitBase.State.MOVING or not NetworkSession.is_client() and not worker._presentation_working \
		and worker.current_state in [UnitBase.State.GATHERING, UnitBase.State.BUILDING]


## One of the picked soldiers fights beside the finger.
func _is_melee_at(world_pos: Vector2) -> bool:
	var reach: float = _screen_px_to_world_radius(MELEE_PX)
	return selected.any(func(entry: Variant) -> bool:
		return _is_current_selection_entry(entry) and entry is UnitBase and entry.current_state == UnitBase.State.ATTACKING \
			and _unit_figure_distance(entry, world_pos) <= reach)


## Men come before the Scout who rides among them: first whoever is drawn here,
## then the nearest within reach. In a melee he is found from farther away, and one who
## strikes comes before a villager whom the finger hits as well as him. A
## building is meant on its picture, nowhere beside it: there only an armed enemy
## near the finger comes before it, since he moves and it does not; whom it hides must
## be nearly hit. Over a Farm he does so from as far as anywhere else. An unarmed one
## must be under the finger, while nobody of the picked is at this building; his outline
## always counts. Where one has just fallen the next one is meant, and without any the
## ground: they go on fighting there.
func _enemy_near(world_pos: Vector2) -> Node2D:
	var melee: bool = _is_melee_at(world_pos)
	var reach: float = _screen_px_to_world_radius(MELEE_HIT_PX if melee else ENEMY_HIT_PX)
	var roof: BuildingBase = _enemy_building_under(world_pos)
	var fell: bool = roof != null and _fell_at(world_pos)
	var open: bool = fell or roof != null and roof.provides_food
	var roof_reach: float = reach if open else _screen_px_to_world_radius(ROOF_HIT_PX)
	var hidden_reach: float = reach if open else _screen_px_to_world_radius(HIDDEN_HIT_PX)
	var best: Node2D = null
	var best_score: Array = []
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(entry) or not _is_enemy(entry):
			continue
		var man := entry as Node2D
		var on_outline: bool = _is_touch_on_unit_echo(man, world_pos)
		var on_him: bool = on_outline or _is_touch_on_unit_body(man, world_pos) and not (roof != null and _is_outline(man))
		var away: float = _unit_figure_distance(man, world_pos)
		if roof != null and (not on_him and away > (hidden_reach if _is_outline(man) else roof_reach) or not on_outline and not _is_armed(man) and (not on_him or _is_attacked(roof))):
			continue
		if not on_him and away > reach and not (_is_touch_on_unit_art(man, world_pos) and not _unit_art_covered(man, world_pos)):
			continue
		# In a melee whoever strikes comes before a villager beside him.
		var harmless: bool = melee and not _is_armed(man)
		if harmless and not on_him:
			away += _screen_px_to_world_radius(HARMLESS_PX)
		var score: Array = [int(man is UnitBase and man.unit_type == UnitData.UnitType.SCOUT), int(not on_him and not (melee and not harmless and away <= _screen_px_to_world_radius(BESIDE_PX))), int(harmless), away]
		if best == null or score < best_score:
			best = man
			best_score = score
	return best if best != null or fell else roof


## An enemy soldier fell here or walked out of sight.
func note_gone(man: UnitBase) -> void:
	if man.damage <= 0.0 or man is Villager or not _is_enemy_owner_unchecked(man) or not _is_visible_to_local_player(man):
		return
	var sprite: Sprite2D = man.get_node_or_null("UnitSprite") as Sprite2D
	var feet: Vector2 = _drawn_position(man)
	var body: Vector2 = Vector2.ZERO if sprite == null or sprite.texture == null else sprite.to_global(_unit_touch_body_rect(sprite).get_center()) - man.global_position
	_gone = _gone.filter(func(entry: Array) -> bool: return Time.get_ticks_msec() - entry[0] < FALLEN_MSEC * 2)
	_gone.append([Time.get_ticks_msec(), feet, feet + body])


func _fell_at(world_pos: Vector2) -> bool:
	var reach: float = _screen_px_to_world_radius(ROOF_HIT_PX)
	return _gone.any(func(entry: Array) -> bool:
		return _landed_after(entry[0]) < FALLEN_MSEC and Geometry2D.get_closest_point_to_segment(world_pos, entry[1], entry[2]).distance_to(world_pos) <= reach)


static func _is_armed(man: Node2D) -> bool:
	return man is UnitBase and man.damage > 0.0 and (not man is Villager or man.current_state == UnitBase.State.ATTACKING)


## One of the picked is at this building, or was sent at it.
func _is_attacked(building: BuildingBase) -> bool:
	return selected.any(func(entry: Variant) -> bool:
		return _is_current_selection_entry(entry) and entry is UnitBase and (entry.attack_building_target == building \
			or UnitBattleSense.holds_building_order(entry) and entry._ordered_id == building.get_instance_id()))


static func _is_outline(unit: Node2D) -> bool:
	var echo := unit.get_node_or_null("OccludedUnitEcho") as Sprite2D
	return echo != null and echo.is_visible_in_tree()


## The enemy whose drawn body or wall is exactly here.
func _enemy_under(world_pos: Vector2) -> Node2D:
	var hit: Node2D = null
	var distance: float = INF
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(entry) or not _is_enemy(entry):
			continue
		var away: float = _drawn_position(entry).distance_squared_to(world_pos)
		if away < distance and (_is_touch_on_unit_body(entry, world_pos) or _is_touch_on_unit_echo(entry, world_pos)):
			distance = away
			hit = entry
	return hit if hit != null else _enemy_building_under(world_pos)


func _enemy_building_under(world_pos: Vector2) -> BuildingBase:
	var hit: BuildingBase = null
	var distance: float = INF
	for entry: Node in get_tree().get_nodes_in_group("buildings"):
		if not entry is BuildingBase or not _is_current_selection_entry(entry) or not _is_enemy(entry):
			continue
		var away: float = entry.global_position.distance_squared_to(world_pos)
		if away < distance and _is_touch_on_building_facade(entry, world_pos):
			distance = away
			hit = entry
	return hit


func _own_building_near(world_pos: Vector2) -> BuildingBase:
	var nearest: BuildingBase = null
	var distance: float = _screen_px_to_world_radius(touch_building_hit_radius_px)
	for entry: Node in get_tree().get_nodes_in_group("buildings"):
		if not entry is BuildingBase or not _is_current_selection_entry(entry) or _is_enemy(entry):
			continue
		if _is_touch_on_building_facade(entry, world_pos):
			return entry
		var away: float = entry.global_position.distance_to(world_pos)
		if away < distance:
			distance = away
			nearest = entry
	return nearest


## The stone at the middle of the Sacred Site or of a shrine, not its whole ring. It
## stays where one has once seen it, and comes before whoever stands on it.
func _site_near(world_pos: Vector2) -> Node2D:
	var best: Node2D = null
	var nearest: float = _screen_px_to_world_radius(touch_building_hit_radius_px)
	for site: Node in get_tree().get_nodes_in_group("sacred_sites") + get_tree().get_nodes_in_group("shrines"):
		var away: float = (site as Node2D).global_position.distance_to(world_pos)
		if away <= nearest and (_is_visible_to_local_player(site) or game_map.fog_of_war != null and game_map.fog_of_war.is_explored(_world_to_tile(site.global_position))):
			nearest = away
			best = site
	return best


static func is_site(node: Node2D) -> bool:
	return node != null and (node.is_in_group("sacred_sites") or node.is_in_group("shrines"))


## --- Drag-box selection ---

## The finger that moves now has nothing to do with the camera.
func is_hold_gesture_active() -> bool:
	return _hold_gesture_armed or _is_second_finger_pulling()


func _arm_hold_gesture() -> void:
	_hold_gesture_armed = true
	_playtest_record("hold_gesture_armed", {"screen": [_drag_start.x, _drag_start.y]})
	queue_redraw()


func _disarm_hold_gesture() -> void:
	if _hold_gesture_armed:
		_hold_gesture_armed = false
		queue_redraw()


## A slow finger never loses its order: only one that moved more than a thumb
## slips drew a box.
func _is_box(release_pos: Vector2) -> bool:
	return _drag_start.distance_to(release_pos) >= PullRules.SLIP


func _finish_hold_gesture(release_pos: Vector2) -> void:
	_drag_end = release_pos
	_stroke.move(release_pos, Time.get_ticks_msec())
	var box: bool = _is_box(release_pos)
	var pulled: bool = box and _finish_pull(_primary_touch_index)
	if not box and before_tap.is_valid():
		before_tap.call()
	if not box and _rest_order() != TapRules.Order.NONE:
		_playtest_classify_contact(_primary_touch_index, "rest", "held")
		_carry_out_from_start(_rest_order())
		pulled = true
	_disarm_hold_gesture()
	if pulled:
		return
	if box:
		_finish_drag_select()
	else:
		_handle_tap(_world_to_screen(_pressed_world), true, _pressed_unit())


## Soldiers if there are any in the box, else villagers, whoever was picked
## before. A box round nobody lets everybody go, but not out of a fight.
func _finish_drag_select() -> void:
	var people: Array[Node2D] = _people_in_box()
	if not people.is_empty():
		select_many(people)
	elif not selected.is_empty() and is_peace():
		MatchDiary.note("let go: box")
		_let_go_by_hand()
	_playtest_record("selection_area_result", {
		"screen_start": [_drag_start.x, _drag_start.y],
		"screen_end": [_drag_end.x, _drag_end.y],
		"selected_count": selected.size(),
	})
	_drag_rect = Rect2()


func _people_in_box() -> Array[Node2D]:
	_drag_rect = Rect2(_drag_start, _drag_end - _drag_start).abs()
	var soldiers: Array[Node2D] = []
	var villagers: Array[Node2D] = []
	var walkers: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(node) or _is_enemy(node) or not _drag_rect.has_point(_world_to_screen(_drawn_position(node as Node2D))):
			continue
		if node is Villager:
			villagers.append(node)
		elif node is UnitBase and (node as UnitBase).damage > 0.0 and (node as UnitBase).unit_type != UnitData.UnitType.SCOUT:
			soldiers.append(node)
		else:
			walkers.append(node)
	return TapRules.box(soldiers, villagers, walkers)


## --- Selection management ---

## Only meaningful during selection_changed dispatch. Stale world objects can
## disappear without the player choosing to leave a management surface.
func is_selection_cleanup() -> bool:
	return _emitting_selection_cleanup


## A replacement retains the old clear-selection command reset, while observers
## see the completed army once instead of every intermediate one-unit addition.
## A pick made on the deck while a finger is on the map: that finger's tap is
## an order for the new pick, so only the unit it began on is forgotten.
## False when no finger is there.
func keep_touch_for_new_pick() -> bool:
	if _active_touch_indices.is_empty():
		return false
	_touch_press_unit = null
	_pressed_on = null
	_at_them = -1
	_in_fight = -1
	_beset = null
	_on_own = -1
	return true


func is_selection_replacement() -> bool:
	return _emitting_selection_replacement

func _begin_selection_batch() -> void:
	_selection_batch_depth += 1

func _end_selection_batch() -> void:
	_selection_batch_depth -= 1
	if _selection_batch_depth > 0 or not _selection_batch_changed: return
	var previous_replacement: bool = _emitting_selection_replacement
	_emitting_selection_replacement = _selection_batch_cleared
	_selection_batch_changed = false
	_selection_batch_cleared = false
	_emit_selection_changed()
	_emitting_selection_replacement = previous_replacement

func _emit_selection_changed(automatic_cleanup: bool = false) -> void:
	if _selection_batch_depth > 0:
		_selection_batch_changed = true
		return
	if not automatic_cleanup:
		_sent.clear()
		_picks += 1
	_borrowed_scout = _borrowed_scout and is_scout_in_hand()
	var previous_cleanup: bool = _emitting_selection_cleanup
	_emitting_selection_cleanup = automatic_cleanup
	selection_changed.emit(selected)
	_emitting_selection_cleanup = previous_cleanup


func _clear_selection() -> void:
	var changed := not selected.is_empty()
	if changed and _selection_batch_depth > 0: _selection_batch_cleared = true
	# A typed Object array may retain a Variant that points to an already-freed
	# instance. Iterate by index in reverse and validate before dereferencing.
	for index in range(selected.size() - 1, -1, -1):
		var entry: Variant = selected[index]
		_deselect_entry_if_valid(entry)
		selected.remove_at(index)
	if changed:
		_emit_selection_changed()


func _add_to_selection(node: Node2D) -> void:
	if _selection_batch_depth == 0: _prune_stale_selection()
	if not _is_current_selection_entry(node):
		return
	if node not in selected:
		selected.append(node)
		if node.has_method("select"):
			node.select()
	_emit_selection_changed()


## Somebody who was picked went inside. Like a death it is no new pick: a finger
## that is giving the others an order goes on.
func let_go_of(node: Node2D) -> void:
	_prune_stale_selection()
	if is_instance_valid(node) and node in selected:
		selected.erase(node)
		if node.has_method("deselect"):
			node.deselect()
		_emit_selection_changed(true)


func select_all_own_units() -> void:
	_begin_selection_batch()
	_clear_selection()
	for node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(node):
			continue
		if not _is_enemy(node as Node2D):
			_add_to_selection(node as Node2D)
	_end_selection_batch()


func select_single(node: Node2D) -> void:
	if not _is_current_selection_entry(node):
		return
	_clear_selection()
	_add_to_selection(node)


func select_many(nodes: Array[Node2D]) -> void:
	_begin_selection_batch()
	_clear_selection()
	for node in nodes:
		if not _is_current_selection_entry(node):
			continue
		_add_to_selection(node)
	_end_selection_batch()


func deselect_all() -> void:
	_clear_selection()


## Remove selected objects that are no longer actionable. All stale entries are
## removed as one transaction so one cleanup pass emits selection_changed once.
func _prune_stale_selection() -> bool:
	var changed := false
	for index in range(selected.size() - 1, -1, -1):
		var entry: Variant = selected[index]
		if _is_current_selection_entry(entry):
			continue
		_deselect_entry_if_valid(entry)
		selected.remove_at(index)
		changed = true
	if changed:
		_emit_selection_changed(true)
	return changed


## Variant-safe validity check for entries retained by the typed selection array.
func _is_current_selection_entry(entry: Variant) -> bool:
	if not is_instance_valid(entry) or not entry is Node2D:
		return false
	var node := entry as Node2D
	var is_neutral_resource: bool = node is ResourceNode
	var is_enemy_object: bool = _is_enemy_owner_unchecked(node)
	# Visibility precedes every mutable live-state read for neutral resources and
	# enemies. Hidden deletion, health/state, and remaining stock are never used
	# to decide a player-facing selection result.
	if (is_neutral_resource or is_enemy_object) and not _is_visible_to_local_player(node):
		return false
	if node.is_queued_for_deletion():
		return false
	if node is UnitBase and (node as UnitBase).current_state == UnitBase.State.DEAD:
		return false
	if node is BuildingBase and (node as BuildingBase).state == BuildingBase.State.DESTROYED:
		return false
	if node is ResourceNode:
		if (node as ResourceNode).remaining <= 0:
			return false
	# Enemy objects cease to be selectable, clickable, or commandable on the
	# same fog update that hides them. Friendly objects remain actionable.
	return true


func _deselect_entry_if_valid(entry: Variant) -> void:
	if not is_instance_valid(entry) or not entry is Node2D:
		return
	var node := entry as Node2D
	if node.has_method("deselect"):
		node.call("deselect")


## --- Coordinate helpers ---

func _screen_to_world(screen_pos: Vector2) -> Vector2:
	var canvas_transform: Transform2D = get_viewport().get_canvas_transform()
	return canvas_transform.affine_inverse() * screen_pos


func _world_to_screen(world_pos: Vector2) -> Vector2:
	var canvas_transform: Transform2D = get_viewport().get_canvas_transform()
	return canvas_transform * world_pos


func _world_to_tile(world_pos: Vector2) -> Vector2i:
	if game_map != null and game_map.has_method("world_to_tile"):
		return game_map.world_to_tile(world_pos)
	# Convert world position to isometric tile coordinates.
	# Standard isometric formula: tile_x = (world_x / (TILE_WIDTH/2) + world_y / (TILE_HEIGHT/2)) / 2
	var half_w := float(MapData.TILE_WIDTH) / 2.0
	var half_h := float(MapData.TILE_HEIGHT) / 2.0
	var tile_x := int((world_pos.x / half_w + world_pos.y / half_h) / 2.0)
	var tile_y := int((world_pos.y / half_h - world_pos.x / half_w) / 2.0)
	return Vector2i(tile_x, tile_y)


## Prefer deliberate hits on people and building facades over discovery rings.
func _get_node_at(world_pos: Vector2, use_touch_radius: bool = false) -> Node2D:
	# When issuing orders, visible enemy ink wins over overlapping friendly
	# discovery rings. Discovery without a selection retains normal hit order.
	if _has_selected_units() and not unit_command_armed:
		var enemy_hit: Node2D = _enemy_under(world_pos)
		if enemy_hit != null:
			return enemy_hit
	# Check units first with a tight radius so clicking near units registers ground clicks.
	var best_unit: Node2D = null
	var best_unit_dist := DESKTOP_UNIT_HIT_RADIUS_WORLD
	var best_body_hit: Node2D = null
	var best_body_distance: float = INF
	var best_echo_hit: Node2D = null
	var best_echo_distance: float = INF
	if use_touch_radius:
		best_unit_dist = _screen_px_to_world_radius(touch_unit_hit_radius_px)
	for node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(node):
			continue
		var dist := _unit_figure_distance(node as Node2D, world_pos)
		# The revealed silhouette is drawn above roofs, trees and other units.
		# Its actual opaque pixels must win the same tap, including heads outside
		# the broad feet/body discovery regions. Echoes remain noninteractive;
		# canonical visibility is checked here again before selecting the actor.
		var echo: Sprite2D = (node as Node2D).get_node_or_null("OccludedUnitEcho") as Sprite2D
		if _is_touch_on_unit_echo(node as Node2D, world_pos):
			var echo_distance: float = echo.to_global(echo.get_rect().get_center()).distance_to(world_pos)
			if echo_distance < best_echo_distance:
				best_echo_distance = echo_distance
				best_echo_hit = node as Node2D
		if _is_touch_on_unit_body(node as Node2D, world_pos):
			# A visible body wins over another unit's broad feet discovery ring.
			# This matters in compact armies at overview zoom: tapping a head
			# must not select the soldier standing just above that person.
			var sprite: Sprite2D = (node as Node2D).get_node("UnitSprite") as Sprite2D
			var body_anchor: Vector2 = sprite.to_global(_unit_touch_body_rect(sprite).get_center()) - (node as Node2D).global_position
			var body_center: Vector2 = body_anchor + _pick_position(node as Node2D, world_pos, body_anchor)
			var body_distance: float = body_center.distance_to(world_pos)
			if body_distance < best_body_distance:
				best_body_distance = body_distance
				best_body_hit = node as Node2D
		if dist < best_unit_dist:
			best_unit_dist = dist
			best_unit = node as Node2D
	# The exact ground marker belongs to its unit even when a taller neighbor's
	# body overlaps it. Keep this deliberate disk much tighter than discovery.
	if best_echo_hit != null:
		return best_echo_hit
	var figure_hit: Node2D = best_body_hit
	if best_unit != null and best_unit_dist <= 6.0:
		figure_hit = best_unit
	elif figure_hit == null and use_touch_radius and not legacy_picking and best_unit != null \
			and best_unit_dist <= _screen_px_to_world_radius(touch_unit_hit_radius_px * 0.5):
		figure_hit = best_unit
	# On a fresh touch, a Villager's movement trail can cross a doorway
	# after the worker has left it. Resolve that overlap against the art.
	var check_trail: bool = use_touch_radius and not legacy_picking and selected.is_empty() \
		and figure_hit is Villager and figure_hit.player_owner == 0 \
		and not figure_hit.get_drawn_velocity().is_zero_approx()
	if figure_hit != null and not check_trail:
		return figure_hit

	# The central visible wall is a deliberate building target. A nearby unit's
	# broad feet ring must not steal production buildings from the player.
	var best_building: Node2D = null
	var best_building_dist := DESKTOP_BUILDING_HIT_RADIUS_WORLD
	var best_facade_hit: Node2D = null
	var best_facade_distance: float = INF
	if use_touch_radius:
		best_building_dist = _screen_px_to_world_radius(touch_building_hit_radius_px)
	for node in get_tree().get_nodes_in_group("buildings"):
		if not _is_current_selection_entry(node):
			continue
		if _is_touch_on_building_facade(node as Node2D, world_pos):
			var sprite: Sprite2D = (node as Node2D).get_node("BuildingSprite") as Sprite2D
			var facade_center: Vector2 = sprite.to_global(_building_touch_facade_rect(sprite).get_center())
			var facade_distance: float = facade_center.distance_to(world_pos)
			if facade_distance < best_facade_distance:
				best_facade_distance = facade_distance
				best_facade_hit = node as Node2D
		var dist := (node as Node2D).global_position.distance_to(world_pos)
		if dist < best_building_dist:
			best_building_dist = dist
			best_building = node as Node2D
	if figure_hit != null:
		if not best_facade_hit is BuildingBase or best_facade_hit.player_owner != 0:
			return figure_hit
		var sprite := figure_hit.get_node_or_null("UnitSprite") as Sprite2D
		var drawn_point := world_pos - _drawn_position(figure_hit) + figure_hit.global_position
		if sprite != null and sprite.is_pixel_opaque(sprite.to_local(drawn_point)):
			return figure_hit
	if best_facade_hit != null:
		return best_facade_hit
	if best_unit != null:
		return best_unit
	return best_building


## Find a resource node at a world position (checks "resources" group).
func _get_resource_at(world_pos: Vector2, use_touch_radius: bool = false) -> Node2D:
	var best_node: Node2D = null
	var body_node: Node2D = null
	var body_distance: float = INF
	var best_dist := DESKTOP_RESOURCE_HIT_RADIUS_WORLD
	if use_touch_radius:
		best_dist = _screen_px_to_world_radius(touch_resource_hit_radius_px)
	for node in get_tree().get_nodes_in_group("resources"):
		if not _is_current_selection_entry(node):
			continue
		if not _is_resource_target_valid_for_local_player(node as Node2D):
			continue
		var dist := (node as Node2D).global_position.distance_to(world_pos)
		if dist < best_dist:
			best_dist = dist
			best_node = node as Node2D
		elif dist < body_distance and node.has_method("is_sprite_body_hit") and bool(node.call("is_sprite_body_hit", world_pos)):
			body_distance = dist
			body_node = node as Node2D
	# Direct ground/resource taps retain priority when artwork overlaps them.
	return best_node if best_node != null else body_node


## The living boar under the finger that pulled or rested at `place`, or null. A stroke on
## the small map is too coarse for one.
func boar_pulled_on(place: Vector2) -> WildlifeNode:
	if place.distance_to(_pressed_world) > 1.0:
		return null
	var animal := _get_resource_at(place, true) as WildlifeNode
	return animal if animal != null and animal.is_fighting() else null


func _is_resource_target_valid_for_local_player(entry: Variant) -> bool:
	if not _is_current_selection_entry(entry):
		return false
	var node := entry as Node2D
	if game_map != null and game_map.has_method("is_resource_target_valid"):
		return bool(game_map.call("is_resource_target_valid", node, "", 0))
	if node.has_method("is_harvestable_by"):
		return bool(node.call("is_harvestable_by", 0))
	return node.has_method("get_resource_type") and node.has_method("harvest")


## Check if a unit belongs to the enemy (not our player).
func _is_enemy(entry: Variant) -> bool:
	if not _is_current_selection_entry(entry):
		return false
	var node := entry as Node2D
	return _is_enemy_owner_unchecked(node)


func _is_enemy_owner_unchecked(node: Node2D) -> bool:
	if node.has_method("get_player_id"):
		return int(node.call("get_player_id")) != 0  # Local player = 0.
	if node.has_method("get_player_owner"):
		return int(node.call("get_player_owner")) != 0
	if node.has_meta("player_id"):
		return int(node.get_meta("player_id")) != 0
	return false


func _is_visible_to_local_player(node: Node2D) -> bool:
	if game_map != null and game_map.has_method("is_entity_visible_to_player"):
		return bool(game_map.call("is_entity_visible_to_player", node, 0))
	return node.visible


## Check if a node2D is visible on the current screen.
func _is_on_screen(node: Node2D) -> bool:
	var screen_pos := _world_to_screen(node.global_position)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	return screen_pos.x >= 0 and screen_pos.x <= viewport_size.x \
		and screen_pos.y >= 0 and screen_pos.y <= viewport_size.y


## --- Right-click command ---

func _handle_right_click(screen_pos: Vector2) -> void:
	_playtest_pointer_source = "mouse_right"
	_prune_stale_selection()
	if selected.is_empty():
		return
	var world_pos := _screen_to_world(screen_pos)

	# Check for enemy target → attack
	var tapped_node: Node2D = _get_node_at(world_pos, false)
	if tapped_node != null and tapped_node.is_in_group("sacred_sites"):
		_right_click_ground(screen_pos, tapped_node.global_position, tapped_node)
		return
	if tapped_node != null and _is_enemy(tapped_node):
		_record_touch_input(screen_pos, world_pos, "attack", tapped_node, null)
		attack_command.emit(tapped_node)
		return

	if _try_trade_target(tapped_node):
		return

	# Check for construction site + villagers → build command
	if tapped_node != null and _has_selected_villagers() and _is_under_construction(tapped_node):
		_record_touch_input(screen_pos, world_pos, "build", tapped_node, null)
		build_command.emit(tapped_node)
		return

	# Round 2 D1: right-clicking an own Town Center / Watch Tower garrisons soldiers.
	if _can_offer_garrison(tapped_node):
		_record_touch_input(screen_pos, world_pos, "garrison", tapped_node, null)
		garrison_command.emit(tapped_node)
		return

	# Check for resource node → gather command
	var resource_node: Node2D = _get_resource_at(world_pos, false)
	if resource_node != null:
		_record_touch_input(screen_pos, world_pos, "gather", tapped_node, resource_node)
		gather_command.emit(resource_node)
		return

	_right_click_ground(screen_pos, world_pos, null)


## Soldiers march there and fight on the way, or run, as after a tap. Others
## walk, and a building that trains sets its meeting place.
func _right_click_ground(screen_pos: Vector2, place: Vector2, site: Node2D) -> void:
	if picked_kind() == TapRules.Picked.SOLDIERS:
		_carry_out(TapRules.order(TapRules.Picked.SOLDIERS, TapRules.Under.GROUND, _leads_away(TapRules.Picked.SOLDIERS, place)), site, screen_pos, {}, false)
		return
	_record_touch_input(screen_pos, place, "move", site, null, _world_to_tile(place))
	move_command.emit(_world_to_tile(place))


## --- Selection helpers ---

func _try_trade_target(target: Node2D) -> bool:
	if not is_instance_valid(target) or not target is BuildingBase or target.player_owner != 0 or target.building_type != BuildingData.BuildingType.TRADE_POST:
		return false
	for unit: Node2D in selected:
		if unit is Trader and unit.player_owner == 0:
			trade_command.emit(target)
			return true
	return false


func _has_selected_villagers() -> bool:
	for index in range(selected.size() - 1, -1, -1):
		var entry: Variant = selected[index]
		if _is_current_selection_entry(entry) and entry is Villager:
			return true
	return false


func _has_selected_villager_producer() -> bool:
	if selected.size() != 1 or not selected[0] is BuildingBase:
		return false
	var producer: BuildingBase = selected[0] as BuildingBase
	return producer.player_owner == 0 and UnitData.UnitType.VILLAGER in producer.trainable_units


## Wildlife (workstream A): own live sheep can be herded with a ground tap.
func _has_selected_herd() -> bool:
	for entry: Variant in selected:
		if _is_current_selection_entry(entry) and entry is WildlifeNode and (entry as WildlifeNode).is_herdable_by(0):
			return true
	return false


func _has_selected_units() -> bool:
	for index in range(selected.size() - 1, -1, -1):
		var entry: Variant = selected[index]
		if _is_current_selection_entry(entry) and entry is UnitBase:
			return true
	return false


func _is_under_construction(entry: Variant) -> bool:
	if _is_current_selection_entry(entry) and entry is BuildingBase:
		var building := entry as BuildingBase
		# Round 2 D1: a damaged own building takes the same villager order (repair).
		return (building.state == BuildingBase.State.CONSTRUCTING or Garrison.needs_repair(building)) and not _is_enemy(building)
	return false


## A right click on an own shelter sends the picked people inside.
func _can_offer_garrison(target: Variant) -> bool:
	if not _is_current_selection_entry(target) or not target is BuildingBase or _is_enemy(target) or not Garrison.accepts(target):
		return false
	var soldier_selected: bool = false
	var villager_selected: bool = false
	for entry: Variant in selected:
		if not _is_current_selection_entry(entry) or not Garrison.can_garrison_unit(entry, target as BuildingBase):
			continue
		if entry is Villager:
			villager_selected = true
		else:
			soldier_selected = true
	return soldier_selected or (villager_selected and not (target as BuildingBase).is_in_group("dropoff_buildings"))


## H (AoE2-like): what a tap on an own building means for the selected
## villagers instead of selecting it. "garrison" while its bell rings,
## "lure" when one of them is fighting a boar and the building is a Town
## Center, "dropoff" when one carries cargo the building takes; else "".
func _home_building_order(building: Variant) -> String:
	if not building is BuildingBase or _is_enemy(building) or (building as BuildingBase).state != BuildingBase.State.ACTIVE:
		return ""
	var home := building as BuildingBase
	if home.bell_active and Garrison.accepts(home):
		for entry: Node2D in selected:
			if entry is Villager and _is_current_selection_entry(entry) and Garrison.can_garrison_unit(entry, home):
				return "garrison"
	var carries: bool = false
	for entry: Node2D in selected:
		if not entry is Villager or not _is_current_selection_entry(entry):
			continue
		var villager := entry as Villager
		if home.building_type == BuildingData.BuildingType.TOWN_CENTER and villager.gather_target is WildlifeNode \
				and is_instance_valid(villager.gather_target) and (villager.gather_target as WildlifeNode).kind == "boar" \
				and (villager.gather_target as WildlifeNode).phase == WildlifeNode.Phase.ALIVE:
			return "lure"
		if villager.carried_amount > 0 and home.is_in_group("dropoff_buildings"):
			var accepts: bool = true
			for resource: String in villager.get_carried_resources():
				if not home.has_method("is_drop_off_point") or not bool(home.call("is_drop_off_point", resource)):
					accepts = false
			carries = carries or accepts
	return "dropoff" if carries else ""


func _is_touch_on_building_facade(building: Node2D, world_pos: Vector2) -> bool:
	var sprite: Sprite2D = building.get_node_or_null("BuildingSprite") as Sprite2D
	if sprite == null or sprite.texture == null:
		return false
	# A phone player aims at the visible roof as naturally as the doorway.
	# Test the authored silhouette, so transparent padding remains usable
	# ground. Direct unit bodies still take priority in _get_node_at().
	return sprite.is_pixel_opaque(sprite.to_local(world_pos))


func _building_touch_facade_rect(sprite: Sprite2D) -> Rect2:
	var texture_id: int = sprite.texture.get_instance_id()
	if not _building_facade_art_bounds.has(texture_id):
		var art_bounds: Rect2 = Rect2(Vector2.ZERO, sprite.texture.get_size())
		var texture_image: Image = sprite.texture.get_image()
		if texture_image != null:
			var opaque_bounds: Rect2i = texture_image.get_used_rect()
			if opaque_bounds.has_area():
				art_bounds = Rect2(opaque_bounds)
		_building_facade_art_bounds[texture_id] = art_bounds
	var art_rect: Rect2 = _building_facade_art_bounds[texture_id]
	art_rect.position += sprite.get_rect().position
	# Asset margins differ greatly (the Town Center art occupies its lower
	# half). A narrow central/lower wall column excludes those margins and
	# leaves nearby terrain available as a movement destination.
	var facade_rect := Rect2(
		art_rect.position + art_rect.size * Vector2(0.28, 0.30),
		art_rect.size * Vector2(0.44, 0.60)
	)
	return facade_rect


func _is_touch_on_unit_echo(unit: Node2D, world_pos: Vector2) -> bool:
	var echo: Sprite2D = unit.get_node_or_null("OccludedUnitEcho") as Sprite2D
	return echo != null and echo.is_visible_in_tree() and _is_visible_to_local_player(unit) and echo.is_pixel_opaque(echo.to_local(world_pos - _drawn_position(unit) + unit.global_position))


func _is_touch_on_unit_art(unit: Node2D, world_pos: Vector2) -> bool:
	var sprite := unit.get_node_or_null("UnitSprite") as Sprite2D
	if sprite == null or sprite.texture == null or not sprite.is_visible_in_tree():
		return false
	var local := sprite.to_local(world_pos - _drawn_position(unit) + unit.global_position)
	return sprite.get_rect().has_point(local) and sprite.is_pixel_opaque(local)


## Only for painted edges outside the usual body/echo. Mirror the depth anchors
## of UnitOcclusionOverlay so a hidden horse cannot steal a roof or worker tap.
## _is_current_selection_entry gates enemies and natural resources on live fog
## before their depth or art can affect which target wins.
func _unit_art_covered(unit: Node2D, world_pos: Vector2) -> bool:
	var depth := _drawn_position(unit).y
	for other: Node in get_tree().get_nodes_in_group("units"):
		if other == unit or not _is_current_selection_entry(other):
			continue
		if _is_touch_on_unit_echo(other, world_pos) or (_drawn_position(other).y >= depth and _is_touch_on_unit_art(other, world_pos)):
			return true
	for other: Node in get_tree().get_nodes_in_group("buildings"):
		if not other is BuildingBase or not _is_current_selection_entry(other):
			continue
		var facade := other.get_node_or_null("BuildingSprite") as Sprite2D
		if facade != null and facade.is_visible_in_tree() and facade.global_position.y >= depth and _is_touch_on_building_facade(other, world_pos):
			return true
	for other: Node in get_tree().get_nodes_in_group("resources"):
		if other is ResourceNode and other.is_visible_in_tree() and _is_current_selection_entry(other) \
				and other.global_position.y >= depth and other.is_sprite_body_hit(world_pos):
			return true
	return false


func _is_touch_on_unit_body(unit: Node2D, world_pos: Vector2) -> bool:
	var sprite: Sprite2D = unit.get_node_or_null("UnitSprite") as Sprite2D
	if sprite == null or sprite.texture == null:
		return false
	# Taps hit where the unit is drawn (interpolated between simulation steps),
	# or where it was drawn a reaction time ago while it walks.
	var body_rect: Rect2 = _unit_touch_body_rect(sprite)
	var anchor: Vector2 = sprite.to_global(body_rect.get_center()) - unit.global_position
	return body_rect.has_point(sprite.to_local(world_pos - _pick_position(unit, world_pos, anchor) + unit.global_position))


## Distance from a tap to the unit's drawn figure: the line from its feet up
## to the middle of its body (a capsule with the touch radius), so a thumb on
## the torso or head counts as much as one on the feet. Uses the recent drawn
## path while walking. Legacy picking measures to the feet only.
## Without `trailing` only where he is drawn now counts.
func _unit_figure_distance(node: Node2D, world_pos: Vector2, trailing: bool = true) -> float:
	var anchor: Vector2 = Vector2.ZERO
	var sprite: Sprite2D = node.get_node_or_null("UnitSprite") as Sprite2D
	if not legacy_picking and node is UnitBase and sprite != null and sprite.texture != null:
		anchor = sprite.to_global(_unit_touch_body_rect(sprite).get_center()) - node.global_position
	var feet: Vector2 = _pick_position(node, world_pos, anchor * 0.5) if trailing else _drawn_position(node)
	if anchor == Vector2.ZERO:
		return feet.distance_to(world_pos)
	return Geometry2D.get_closest_point_to_segment(world_pos, feet, feet + anchor).distance_to(world_pos)


func _drawn_position(node: Node2D) -> Vector2:
	return (node as UnitBase).get_visual_position() if node is UnitBase else node.global_position


## Where a walking unit counts as being for a tap at `world_pos`: the point on
## its recent drawn path (the last TAP_TRAIL_SECONDS of real time, capped on
## screen) that best matches the tap. A finger lands where the eye last saw
## the figure; at 2x-3x speed a walker crosses its own width in that time.
## `anchor` is the part of the figure being matched (feet = zero, body
## centre = its offset from the feet). Standing units use the drawn position.
func _pick_position(node: Node2D, world_pos: Vector2, anchor: Vector2 = Vector2.ZERO) -> Vector2:
	var drawn: Vector2 = _drawn_position(node)
	if legacy_picking or not node is UnitBase:
		return drawn
	var trail: Vector2 = (node as UnitBase).get_drawn_velocity() * Engine.time_scale * TAP_TRAIL_SECONDS
	if trail.is_zero_approx():
		return drawn
	trail = trail.limit_length(TAP_TRAIL_MAX_PX / _get_camera_zoom_scalar())
	# Slide the figure back along its path toward the tap, at most `trail`.
	var back: float = clampf((drawn + anchor - world_pos).dot(trail) / trail.length_squared(), 0.0, 1.0)
	return drawn - trail * back


func _unit_touch_body_rect(sprite: Sprite2D) -> Rect2:
	# Ignore the transparent margin around the art: the central body column is
	# a deliberate target, while nearby terrain retains its movement meaning.
	var body_rect: Rect2 = sprite.get_rect()
	body_rect.position += body_rect.size * Vector2(0.26, 0.12)
	body_rect.size *= Vector2(0.48, 0.64)
	return body_rect


func _record_touch_input(
	screen_pos: Vector2,
	world_pos: Vector2,
	action: String,
	tapped_node: Node2D,
	resource_node: Node2D,
	target_tile: Vector2i = Vector2i.ZERO,
) -> void:
	if action != "pending" and _playtest_store() != null:
		_playtest_record("selection_tap_result", {
			"action": action,
			"pointer_source": _playtest_pointer_source,
			"screen": [screen_pos.x, screen_pos.y],
			"world": [world_pos.x, world_pos.y],
			"selected_count": selected.size(),
			"command_armed": unit_command_armed,
			"target": _playtest_target_summary(tapped_node, screen_pos),
			"resource": _playtest_target_summary(resource_node, screen_pos),
			"empty_hit": tapped_node == null and resource_node == null,
			"nearest_visible": _playtest_nearest_visible_target(screen_pos),
			"camera_zoom": _get_camera_zoom_scalar(),
			"target_tile": [target_tile.x, target_tile.y],
		})
	if OS.has_feature("production"):
		return
	var tapped_node_distance: float = -1.0
	if tapped_node != null:
		tapped_node_distance = tapped_node.global_position.distance_to(world_pos)
	var resource_node_distance: float = -1.0
	if resource_node != null:
		resource_node_distance = resource_node.global_position.distance_to(world_pos)
	var camera_zoom: float = _get_camera_zoom_scalar()
	touch_input_diagnostics = {
		"timestamp_ms": Time.get_ticks_msec(),
		"action": action,
		"screen_x": screen_pos.x,
		"screen_y": screen_pos.y,
		"world_x": world_pos.x,
		"world_y": world_pos.y,
		"selected_count": selected.size(),
		"has_selected_units": _has_selected_units(),
		"has_selected_villagers": _has_selected_villagers(),
		"tapped_node_path": str(tapped_node.get_path()) if tapped_node != null else "",
		"tapped_node_distance_world": tapped_node_distance,
		"resource_node_path": str(resource_node.get_path()) if resource_node != null else "",
		"resource_node_distance_world": resource_node_distance,
		"unit_hit_radius_world": _screen_px_to_world_radius(touch_unit_hit_radius_px),
		"building_hit_radius_world": _screen_px_to_world_radius(touch_building_hit_radius_px),
		"resource_hit_radius_world": _screen_px_to_world_radius(touch_resource_hit_radius_px),
		"camera_zoom": camera_zoom,
		"target_tile_x": target_tile.x,
		"target_tile_y": target_tile.y,
	}


func _screen_px_to_world_radius(radius_px: float) -> float:
	var zoom: float = _get_camera_zoom_scalar()
	return maxf(MIN_TOUCH_HIT_RADIUS_WORLD, radius_px / zoom)


func _should_ignore_mouse_input() -> bool:
	if _last_touch_input_msec <= 0:
		return false
	return (Time.get_ticks_msec() - _last_touch_input_msec) <= MOUSE_AFTER_TOUCH_IGNORE_MS


func _get_camera_zoom_scalar() -> float:
	if game_map != null:
		var camera_node: Node = game_map.get_node_or_null("Camera2D")
		if camera_node is Camera2D:
			return maxf(0.25, (camera_node as Camera2D).zoom.x)
	return 1.0


## The optional recorder also works in production. Keep all history outside
## the recognizer so a missing/disabled recorder cannot affect input behavior.
func _playtest_store() -> Node:
	if not is_inside_tree():
		return null
	var recorder: Node = get_node_or_null("/root/PlaytestDiagnostics")
	return recorder if recorder != null and recorder.has_method("record_event") else null


func _playtest_record(kind: String, fields: Dictionary = {}) -> void:
	var recorder: Node = _playtest_store()
	if recorder != null:
		recorder.call("record_event", kind, fields)


func _playtest_observe_input(event: InputEvent) -> void:
	if _playtest_store() == null:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		var now: int = Time.get_ticks_msec()
		if touch.pressed:
			if _playtest_contacts.has(touch.index):
				var previous: Dictionary = _playtest_contacts[touch.index]
				if not bool(previous.get("released", false)):
					_playtest_classify_contact(touch.index, "cancel", "contact_identity_reused")
				_playtest_finish_contact(touch.index, int(previous.get("token", 0)))
			if _playtest_contacts.size() >= PLAYTEST_MAX_CONTACTS:
				var oldest_index: int = int(_playtest_contacts.keys()[0])
				var oldest: Dictionary = _playtest_contacts[oldest_index]
				_playtest_classify_contact(oldest_index, "cancel", "diagnostic_contact_limit")
				_playtest_finish_contact(oldest_index, int(oldest.get("token", 0)))
			_playtest_contact_sequence += 1
			var world: Vector2 = _screen_to_world(touch.position)
			var hovered: Control = get_viewport().gui_get_hovered_control()
			var fields: Dictionary = {
				"finger_id": touch.index,
				"token": _playtest_contact_sequence,
				"started_ms": now,
				"screen_start": [touch.position.x, touch.position.y],
				"screen_last": [touch.position.x, touch.position.y],
				"world_start": [world.x, world.y],
				"max_distance_px": 0.0,
				"last_motion_ms": now,
				"admitted": false,
				"released": false,
				"classification": "unrouted",
				"reason": "",
				"camera_zoom": _get_camera_zoom_scalar(),
				"selected_count_at_press": selected.size(),
				"hovered_gui_control": String(hovered.name) if hovered != null else "",
			}
			_playtest_contacts[touch.index] = fields
			_playtest_record("selection_contact_start", {
				"finger_id": touch.index,
				"contact_sequence": _playtest_contact_sequence,
				"screen": fields["screen_start"],
				"world": fields["world_start"],
				"camera_zoom": fields["camera_zoom"],
				"selected_count": selected.size(),
				"tap_slop_px": touch_tap_slop_px,
				"pan_threshold_px": touch_pan_threshold,
				"hold_threshold_ms": int(round(long_press_threshold * 1000.0)),
				"hovered_gui_control": fields["hovered_gui_control"],
			})
			call_deferred("_playtest_finish_press_route", touch.index, _playtest_contact_sequence)
		elif _playtest_contacts.has(touch.index):
			_playtest_update_contact_position(touch.index, touch.position)
			var fields: Dictionary = _playtest_contacts[touch.index]
			fields["released"] = true
			fields["released_ms"] = now
			fields["os_canceled"] = touch.canceled
			call_deferred("_playtest_finish_contact", touch.index, int(fields.get("token", 0)))
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_playtest_update_contact_position(drag.index, drag.position)


func _playtest_update_contact_position(index: int, position: Vector2) -> void:
	if not _playtest_contacts.has(index):
		return
	var contact: Dictionary = _playtest_contacts[index]
	var start: Array = contact.get("screen_start", [position.x, position.y])
	var displacement: float = Vector2(float(start[0]), float(start[1])).distance_to(position)
	contact["max_distance_px"] = maxf(float(contact.get("max_distance_px", 0.0)), displacement)
	contact["screen_last"] = [position.x, position.y]
	var now: int = Time.get_ticks_msec()
	if now - int(contact.get("last_motion_ms", now)) >= PLAYTEST_MOTION_SAMPLE_MS:
		contact["last_motion_ms"] = now
		_playtest_record("selection_contact_motion", {
			"finger_id": index,
			"contact_sequence": int(contact.get("token", 0)),
			"screen": contact["screen_last"],
			"max_distance_px": contact["max_distance_px"],
			"world_admitted": bool(contact.get("admitted", false)),
			"classification": String(contact.get("classification", "unrouted")),
		})


func _playtest_admit_contact(index: int) -> void:
	if not _playtest_contacts.has(index):
		return
	var contact: Dictionary = _playtest_contacts[index]
	contact["admitted"] = true
	contact["classification"] = "pending"
	contact["reason"] = "unhandled_world_press"
	for active_index: int in _playtest_contacts:
		var active: Dictionary = _playtest_contacts[active_index]
		if bool(active.get("admitted", false)) and not bool(active.get("released", false)):
			active["peak_world_contacts"] = maxi(int(active.get("peak_world_contacts", 1)), _active_touch_indices.size() + 1)
	_playtest_record("selection_contact_route", {
		"finger_id": index,
		"contact_sequence": int(contact.get("token", 0)),
		"route": "world",
		"reason": "unhandled_world_press",
		"other_world_contacts": _active_touch_indices.size(),
		"command_armed": unit_command_armed,
	})


func _playtest_finish_press_route(index: int, token: int) -> void:
	if not _playtest_contacts.has(index):
		return
	var contact: Dictionary = _playtest_contacts[index]
	if int(contact.get("token", 0)) != token or bool(contact.get("admitted", false)):
		return
	contact["classification"] = "gui_or_modal"
	contact["reason"] = "press_consumed_before_world"
	_playtest_record("selection_contact_route", {
		"finger_id": index,
		"contact_sequence": token,
		"route": "gui_or_modal",
		"reason": "press_consumed_before_world",
		"hovered_gui_control": String(contact.get("hovered_gui_control", "")),
	})


func _playtest_classify_contact(index: int, classification: String, reason: String) -> void:
	if not _playtest_contacts.has(index):
		return
	var contact: Dictionary = _playtest_contacts[index]
	# The release of a deliberately canceled world finger remains a cancellation
	# even though the recognizer correctly rejects its now-unowned contact.
	if String(contact.get("classification", "")) != "cancel" or classification == "cancel":
		contact["classification"] = classification
		contact["reason"] = reason
	contact["world_release_seen"] = bool(contact.get("released", false))


func _playtest_classify_contacts(classification: String, reason: String) -> void:
	for index: int in _active_touch_indices:
		_playtest_classify_contact(index, classification, reason)


func _playtest_cancel_contacts(reason: String) -> void:
	for index: int in _playtest_contacts:
		var contact: Dictionary = _playtest_contacts[index]
		if bool(contact.get("released", false)) or not bool(contact.get("admitted", false)):
			continue
		if String(contact.get("classification", "")) == "cancel":
			continue
		_playtest_classify_contact(index, "cancel", reason)
		_playtest_record("selection_gesture_cancel", {
			"finger_id": index,
			"contact_sequence": int(contact.get("token", 0)),
			"reason": reason,
			"duration_ms": Time.get_ticks_msec() - int(contact.get("started_ms", Time.get_ticks_msec())),
		})


func _playtest_note_suppressed_drag(index: int, reason: String) -> void:
	if not _playtest_contacts.has(index):
		return
	var contact: Dictionary = _playtest_contacts[index]
	if String(contact.get("suppressed_reason", "")) == reason:
		return
	contact["suppressed_reason"] = reason
	_playtest_record("selection_drag_suppressed", {"finger_id": index, "reason": reason})


func _playtest_finish_contact(index: int, token: int) -> void:
	if not _playtest_contacts.has(index):
		return
	var contact: Dictionary = _playtest_contacts[index]
	if int(contact.get("token", 0)) != token:
		return
	var classification: String = String(contact.get("classification", "unrouted"))
	var reason: String = String(contact.get("reason", ""))
	if bool(contact.get("os_canceled", false)):
		classification = "cancel"
		reason = "os_canceled"
	elif bool(contact.get("admitted", false)) and not bool(contact.get("world_release_seen", false)) and classification != "cancel":
		classification = "suppressed"
		reason = "release_consumed_before_world"
	elif not bool(contact.get("admitted", false)) and classification == "unrouted":
		classification = "gui_or_modal"
		reason = "press_consumed_before_world"
	if int(contact.get("peak_world_contacts", 1)) > 1 and classification == "pan":
		classification = "pinch"
	_playtest_record("selection_contact_end", {
		"finger_id": index,
		"contact_sequence": token,
		"screen_start": contact.get("screen_start", []),
		"screen_end": contact.get("screen_last", []),
		"world_start": contact.get("world_start", []),
		"duration_ms": int(contact.get("released_ms", Time.get_ticks_msec())) - int(contact.get("started_ms", Time.get_ticks_msec())),
		"max_distance_px": float(contact.get("max_distance_px", 0.0)),
		"classification": classification,
		"reason": reason,
		"world_admitted": bool(contact.get("admitted", false)),
		"peak_world_contacts": int(contact.get("peak_world_contacts", 0)),
		"tap_slop_px": touch_tap_slop_px,
		"pan_threshold_px": touch_pan_threshold,
		"hold_threshold_ms": int(round(long_press_threshold * 1000.0)),
		"selected_count": selected.size(),
	})
	_playtest_contacts.erase(index)


func _playtest_target_summary(entry: Variant, screen_pos: Vector2) -> Dictionary:
	if not _is_current_selection_entry(entry):
		return {}
	var node: Node2D = entry as Node2D
	if not _is_visible_to_local_player(node):
		return {}
	var center: Vector2 = _world_to_screen(node.global_position)
	var world_pos: Vector2 = _screen_to_world(screen_pos)
	var summary: Dictionary = {
		"screen_center": [center.x, center.y],
		"distance_px": center.distance_to(screen_pos),
		"distance_world": node.global_position.distance_to(world_pos),
		"kind": "objective",
	}
	if node.is_in_group("units"):
		summary["kind"] = "unit"
		summary["hit_radius_px"] = touch_unit_hit_radius_px
		summary["hit_radius_world"] = _screen_px_to_world_radius(touch_unit_hit_radius_px)
		summary["reselect_radius_px"] = touch_unit_reselect_radius_px
		summary["body_hit"] = _is_touch_on_unit_body(node, world_pos)
		if node is UnitBase:
			summary["type_id"] = (node as UnitBase).unit_type
			summary["owner"] = (node as UnitBase).player_owner
	elif node.is_in_group("buildings"):
		summary["kind"] = "building"
		summary["hit_radius_px"] = touch_building_hit_radius_px
		summary["hit_radius_world"] = _screen_px_to_world_radius(touch_building_hit_radius_px)
		summary["reselect_radius_px"] = touch_building_reselect_radius_px
		summary["facade_hit"] = _is_touch_on_building_facade(node, world_pos)
		if node is BuildingBase:
			summary["type_id"] = (node as BuildingBase).building_type
			summary["owner"] = (node as BuildingBase).player_owner
	elif node.is_in_group("resources"):
		summary["kind"] = "resource"
		summary["hit_radius_px"] = touch_resource_hit_radius_px
		summary["hit_radius_world"] = _screen_px_to_world_radius(touch_resource_hit_radius_px)
		if node is ResourceNode:
			summary["resource_type"] = (node as ResourceNode).resource_type
	return summary


func _playtest_nearest_visible_target(screen_pos: Vector2) -> Dictionary:
	var best: Node2D = null
	var best_distance: float = INF
	for group: String in ["units", "buildings", "resources"]:
		for entry: Node in get_tree().get_nodes_in_group(group):
			if not _is_current_selection_entry(entry):
				continue
			var node: Node2D = entry as Node2D
			if not _is_visible_to_local_player(node) or not _is_on_screen(node):
				continue
			if group == "resources" and not _is_resource_target_valid_for_local_player(node):
				continue
			var distance: float = _world_to_screen(node.global_position).distance_to(screen_pos)
			if distance < best_distance:
				best = node
				best_distance = distance
	return _playtest_target_summary(best, screen_pos)


## --- Draw drag-box ---

func _draw() -> void:
	if _hold_gesture_armed:
		_draw_hold_gesture()
	if _rests_for_next():
		_draw_rest_ring(inverse_lerp(REST_SHOWS_MSEC, REST_FOR_NEXT_MSEC, Time.get_ticks_msec() - _primary_touch_msec))
	if _is_dragging:
		var rect := Rect2(_drag_start, _drag_end - _drag_start).abs()
		# Convert screen rect to local coords for drawing.
		var canvas_inv: Transform2D = get_viewport().get_canvas_transform().affine_inverse()
		var local_start := canvas_inv * rect.position
		var local_end := canvas_inv * rect.end
		var local_rect := Rect2(local_start, local_end - local_start)
		draw_rect(local_rect, Color(0.3, 0.7, 1.0, 0.25), true)
		draw_rect(local_rect, Color(0.3, 0.7, 1.0, 0.8), false, 1.5)


func _draw_hold_gesture() -> void:
	var canvas_inv: Transform2D = get_viewport().get_canvas_transform().affine_inverse()
	var origin: Vector2 = canvas_inv * _drag_start
	var pixel: float = 1.0 / maxf(0.01, get_viewport().get_canvas_transform().get_scale().x)
	if _pull_shown != TapRules.Order.NONE:
		return
	if _is_box(_drag_end):
		var rect := Rect2(origin, canvas_inv * _drag_end - origin).abs()
		draw_rect(rect, Color(0.3, 0.7, 1.0, 0.25), true)
		draw_rect(rect, Color(0.3, 0.7, 1.0, 0.8), false, 1.5 * pixel)
	elif not _rests_for_next():
		draw_arc(origin, 34.0 * pixel, 0.0, TAU, 32, Color(0.3, 0.7, 1.0, 0.8), 2.0 * pixel)


## Round the finger: how far it is on the way to "Next".
func _draw_rest_ring(full: float) -> void:
	var screen: Transform2D = get_viewport().get_canvas_transform()
	var origin: Vector2 = screen.affine_inverse() * _drag_start
	var pixel: float = 1.0 / maxf(0.01, screen.get_scale().x)
	draw_arc(origin, REST_RING_PX * pixel, 0.0, TAU, 40, Color(KingdomTheme.INK, 0.55), 8.0 * pixel, true)
	draw_arc(origin, REST_RING_PX * pixel, -PI * 0.5, -PI * 0.5 + TAU * clampf(full, 0.02, 1.0), 40, OrderMarks.MARCH, 5.0 * pixel, true)
