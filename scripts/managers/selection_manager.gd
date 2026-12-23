class_name SelectionManager
extends Node2D
## Finds what a finger touches on the map. What the tap then means is one table
## in TapRules. Holding the ground and dragging draws a box round people.

## Emitted when the selection set changes.
signal selection_changed(selected_units: Array[Node2D])
## Emitted when a move command is issued to a tile.
signal move_command(target_tile: Vector2i)
## A chip drag keeps the full selection and sends only these recipients.
signal type_move_command(target_tile: Vector2i, units: Array[UnitBase])
## Hold ground is the deliberate fighting journey; tap ground is passive.
signal attack_move_command(target_tile: Vector2i)
signal queue_order_command(world_position: Vector2, target: Node2D)
## One of the taps on an enemy, a resource or the Sacred Site that picks nothing.
signal told(node: Node2D)
## An order went out. `target` is null for a place on the ground.
signal order_given(order: TapRules.Order, target: Node2D)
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
signal building_rally_armed_changed(armed: bool)
## A phone box gesture is explicit and ends after one selection or cancellation.
signal touch_area_selection_changed(armed: bool)
## Emitted only after a fresh contact is admitted by the world dispatcher.
## Physical left mouse presses use index -1; GUI bookkeeping never emits this.
signal world_gesture_started(index: int, screen_position: Vector2)
enum PortraitOrder { NONE, MOVE, ATTACK_MOVE }

## Currently selected units/buildings.
var selected: Array[Node2D] = []
var _emitting_selection_cleanup: bool = false
var _selection_batch_depth: int = 0
var _selection_batch_changed: bool = false
var _selection_batch_cleared: bool = false
var _emitting_selection_replacement: bool = false
## Main mirrors its one-shot Move/A-Move/Patrol state here so a world tap cannot
## be reinterpreted as gather, construction, attack, or building reselection.
var unit_command_armed: bool = false
var _rally_producer: WeakRef = null
var touch_area_selection_armed: bool = false
var _touch_area_gesture: bool = false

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
## soldiers to march and fight, "" is a plain walk.
var ground_tap_order: String = ""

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
## Selection targets stay the same size after selecting another unit. Explicit
## Move/A-Move still owns any destination, including one beside a friendly unit.
@export var touch_unit_reselect_radius_px: float = 24.0
@export var touch_building_hit_radius_px: float = 34.0
## Discovery and reselection use the same target; visible facades also count.
@export var touch_building_reselect_radius_px: float = 34.0
@export var touch_resource_hit_radius_px: float = 28.0
@export var touch_input_diagnostics: Dictionary = {}
@export var touch_target_diagnostics: Dictionary = {}
var _touch_pan_gesture := false
var _active_touch_indices: Dictionary = {}
var _released_world_touch_indices: Dictionary = {}
## Browser contact identifiers need not start at zero or be reused. The first
## unhandled world press owns this gesture until every admitted contact lifts.
var _primary_touch_index: int = -1
## Keep the unit actually touched while it moves beneath a stationary finger.
## This never owns a pan, a hold, or an explicit command destination.
var _touch_press_unit: WeakRef = null
var _last_touch_input_msec: int = 0
var _last_world_touch_msec: int = -1
var _next_touch_target_refresh_msec: int = 0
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
const TAP_TRAIL_SECONDS := 0.25
const TAP_TRAIL_MAX_PX := 48.0
## Dev A/B switch (PocketDev cmd('probe', {legacy_pick: true})): the pre-G1
## picking against the current drawn position only. Never set in play.
static var legacy_picking: bool = false
## (point) -> bool: a touch there belongs to the deck. It is no part of what
## another finger is doing on the map.
var deck_owns_point: Callable = Callable()
## (world position) -> bool: it leads the picked soldiers out of their fight.
var leads_away: Callable = Callable()
## Called before a tap is read: a button that is still down may pick first.
var before_tap: Callable = Callable()
## Set while a lit card waits for a place: the next tap on the map goes there
## (Callable(screen_point)) and selects or orders nothing.
var deck_tap: Callable = Callable()


func arm_building_rally(building: BuildingBase) -> bool:
	if _rally_producer != null and _rally_producer.get_ref() == building:
		cancel_building_rally()
		return false
	cancel_building_rally()
	if GameManager.current_state != GameManager.GameState.PLAYING or not is_instance_valid(building) or building.player_owner != 0 or building.state != BuildingBase.State.ACTIVE or building.trainable_units.is_empty():
		return false
	if selected.size() != 1 or selected[0] != building:
		return false
	cancel_touch_gesture()
	unit_command_armed = false
	_rally_producer = weakref(building)
	building_rally_armed_changed.emit(true)
	return true


func cancel_building_rally() -> void:
	if _rally_producer == null:
		return
	_rally_producer = null
	building_rally_armed_changed.emit(false)


func is_building_rally_armed() -> bool:
	if _rally_producer == null:
		return false
	var producer: Variant = _rally_producer.get_ref()
	if not is_instance_valid(producer) or producer.state != BuildingBase.State.ACTIVE or selected.size() != 1 or selected[0] != producer:
		cancel_building_rally()
		return false
	return true


func set_unit_command_armed(armed: bool) -> void:
	if armed: cancel_building_rally()
	unit_command_armed = armed
	_touch_press_unit = null
	if armed:
		set_touch_area_selection_armed(false)


func set_touch_area_selection_armed(armed: bool) -> void:
	if touch_area_selection_armed == armed:
		return
	cancel_touch_gesture()
	if armed:
		touch_area_selection_armed = true
		touch_area_selection_changed.emit(true)
	queue_redraw()


## A modal world interaction owns any fingers already down. Cancel its prior
## gesture so a delayed long press cannot issue an order during placement.
func cancel_touch_gesture() -> void:
	_playtest_cancel_contacts("context_or_selection_change")
	if touch_area_selection_armed:
		touch_area_selection_armed = false
		touch_area_selection_changed.emit(false)
	_touch_area_gesture = false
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
	_touch_press_unit = null
	_is_dragging = false
	_mouse_contact_tokens.clear()
	_left_mouse_max_displacement = 0.0
	_right_mouse_max_displacement = 0.0
	queue_redraw()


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
	var now_msec: int = Time.get_ticks_msec()
	if not OS.has_feature("production") and not NetworkSession.server_mode and now_msec >= _next_touch_target_refresh_msec:
		_next_touch_target_refresh_msec = now_msec + 250
		_refresh_touch_target_diagnostics()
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
		# A release consumed by GUI cancels the box instead of leaving a mode
		# or rectangle attached to a finger that is no longer down.
		if _touch_area_gesture and touch_area_selection_armed:
			touch_area_selection_armed = false
			touch_area_selection_changed.emit(false)
		_touch_area_gesture = false
		_primary_touch_index = -1
		_touch_press_unit = null
		_touch_hold_active = false
		_touch_hold_elapsed = 0.0
		_touch_hold_started_at_msec = 0
		_touch_hold_canceled = false
		_touch_max_displacement_px = 0.0
		_touch_pan_gesture = false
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
			world_gesture_started.emit(event.index, event.position)
			_primary_touch_index = event.index
			_touch_press_unit = null
			_touch_pan_gesture = false
		_active_touch_indices[event.index] = true
		if _active_touch_indices.size() > 1:
			_playtest_classify_contacts("pinch", "additional_world_contact")
			_touch_pan_gesture = true
			_cancel_pending_touch_hold()
			_is_dragging = false
			if touch_area_selection_armed:
				# Pinch intent cancels selection. Keep both contact identities
				# admitted until release so neither can become a stray command.
				touch_area_selection_armed = false
				touch_area_selection_changed.emit(false)
				get_viewport().set_input_as_handled()
				queue_redraw()
		if event.index != _primary_touch_index:
			return
		_drag_start = event.position
		_drag_end = event.position
		# Once a second contact arrives, camera ownership stays latched even
		# if one finger lifts or its release is consumed by a GUI control.
		_touch_pan_gesture = _touch_pan_gesture or _active_touch_indices.size() > 1
		_touch_area_gesture = touch_area_selection_armed and not _touch_pan_gesture
		_is_dragging = _touch_area_gesture
		_touch_hold_active = _holds_allowed() and not _touch_pan_gesture and not _touch_area_gesture
		_touch_hold_elapsed = 0.0
		_touch_hold_started_at_msec = Time.get_ticks_msec()
		_touch_hold_canceled = _touch_pan_gesture or _touch_area_gesture
		_touch_max_displacement_px = 0.0
		if not unit_command_armed and not _touch_pan_gesture and not _touch_area_gesture:
			var unit: UnitBase = _unit_pressed(event.position)
			_touch_press_unit = weakref(unit) if unit != null else null
		if _touch_area_gesture:
			get_viewport().set_input_as_handled()
			queue_redraw()
	else:
		# A GUI-owned press or an OS-canceled contact is never a world tap.
		# _input may already have removed the contact before GUI routing.
		var owned_world_press: bool = _active_touch_indices.has(event.index) or bool(_released_world_touch_indices.get(event.index, false))
		_released_world_touch_indices.erase(event.index)
		_active_touch_indices.erase(event.index)
		if event.canceled or not owned_world_press:
			_playtest_classify_contact(event.index, "cancel" if event.canceled else "suppressed", "os_canceled" if event.canceled else "no_world_press")
			if _touch_area_gesture and touch_area_selection_armed:
				touch_area_selection_armed = false
				touch_area_selection_changed.emit(false)
			if event.index == _primary_touch_index:
				_touch_hold_active = false
				_touch_hold_started_at_msec = 0
				_disarm_hold_gesture()
			if _active_touch_indices.is_empty():
				_finish_released_touch(event.index)
			return
		if event.index != _primary_touch_index:
			_playtest_classify_contact(event.index, "pinch", "secondary_contact_release")
			if _active_touch_indices.is_empty():
				_finish_released_touch(event.index)
			return
		_touch_hold_active = false
		if _touch_area_gesture and touch_area_selection_armed:
			_playtest_classify_contact(event.index, "area_select", "explicit_selection_mode")
			_drag_end = event.position
			_is_dragging = false
			_touch_area_gesture = false
			touch_area_selection_armed = false
			touch_area_selection_changed.emit(false)
			if _drag_start.distance_to(_drag_end) >= touch_tap_slop_px:
				_finish_drag_select()
			else:
				# Select-mode taps never gather, build, move, or attack.
				var node: Node2D = _get_node_at(_screen_to_world(event.position), true)
				_clear_selection()
				if node != null and node.is_in_group("units") and not _is_enemy(node):
					_add_to_selection(node)
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			queue_redraw()
			return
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
			_handle_tap(event.position, true, _pressed_unit())
		elif _touch_pan_gesture:
			_playtest_classify_contact(event.index, "pan" if _active_touch_indices.is_empty() else "pinch", "camera_owned_movement")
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
		_touch_pan_gesture = true
		_cancel_pending_touch_hold()
		return
	_drag_end = event.position
	if _hold_gesture_armed:
		get_viewport().set_input_as_handled()
		queue_redraw()
		return
	if _touch_area_gesture and touch_area_selection_armed:
		# The visible box owns this one-finger drag; camera pan and the
		# long-press action must not interpret the same movement.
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
		world_gesture_started.emit(-1, event.position)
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
	var world_pos := _screen_to_world(screen_pos)
	# A building's armed flag and a one-shot command from the keyboard own the
	# next tap, whatever lies under it.
	if is_building_rally_armed():
		cancel_building_rally()
		var rally_node: Node2D = _get_resource_at(world_pos, is_touch_input)
		if rally_node != null and _has_selected_villager_producer():
			gather_command.emit(rally_node)
		else:
			move_command.emit(_world_to_tile(world_pos))
	elif unit_command_armed and _has_selected_units():
		_record_touch_input(screen_pos, world_pos, "armed_command", null, null, _world_to_tile(world_pos))
		move_command.emit(_world_to_tile(world_pos))
	else:
		var picked: TapRules.Picked = picked_kind()
		var found: Dictionary = _find_under(world_pos, is_touch_input, picked, pressed_unit)
		var place: Vector2 = found["node"].global_position if found["node"] != null else world_pos
		var away: bool = picked == TapRules.Picked.SOLDIERS and leads_away.is_valid() and bool(leads_away.call(place))
		_carry_out(TapRules.order(picked, found["under"], away), found["node"], screen_pos)
	if is_touch_input:
		get_viewport().set_input_as_handled()


func picked_kind() -> TapRules.Picked:
	var soldiers: int = 0
	var walkers: int = 0
	var villagers: int = 0
	for entry: Variant in selected:
		if not _is_current_selection_entry(entry) or not entry is UnitBase or entry.player_owner != 0:
			continue
		if entry is Villager:
			villagers += 1
		elif entry.damage > 0.0 and entry.unit_type != UnitData.UnitType.SCOUT:
			soldiers += 1
		else:
			walkers += 1
	if soldiers + walkers + villagers > 0:
		return TapRules.who(soldiers, walkers, villagers)
	if selected.is_empty():
		return TapRules.Picked.NOTHING
	if _has_selected_villager_producer():
		return TapRules.Picked.TOWN
	return TapRules.Picked.HERD if _has_selected_herd() else TapRules.Picked.BUILDING


## One of the picked people is on the screen, from the hips up at least.
func _is_picked_in_view() -> bool:
	var screen: Rect2 = get_viewport().get_visible_rect()
	return selected.any(func(entry: Variant) -> bool:
		if not _is_current_selection_entry(entry) or not entry is UnitBase:
			return false
		var feet: Vector2 = _drawn_position(entry)
		return screen.has_point(_world_to_screen(feet)) or screen.has_point(_world_to_screen(feet + ArmyPicker.BODY)))


## {"under": TapRules.Under, "node": what was touched, or null for the ground}.
func _find_under(world_pos: Vector2, touch: bool, picked: TapRules.Picked, pressed_unit: Node2D) -> Dictionary:
	var pressed: Node2D = pressed_unit if _is_current_selection_entry(pressed_unit) else null
	if picked == TapRules.Picked.SOLDIERS:
		var enemy: Node2D = _enemy_near(world_pos)
		if enemy == null and _is_enemy(pressed):
			enemy = pressed
		if enemy != null:
			return {"under": TapRules.Under.ENEMY, "node": enemy}
		if not _is_picked_in_view():
			var own: Node2D = pressed if pressed != null else _get_node_at(world_pos, touch)
			if own is UnitBase or own is BuildingBase:
				return {"under": TapRules.Under.OWN_UNIT if own is UnitBase else TapRules.Under.OWN_BUILDING, "node": own}
		var site: Node2D = _site_near(world_pos)
		return {"under": TapRules.Under.SITE if site != null else TapRules.Under.GROUND, "node": site}
	if picked == TapRules.Picked.WALKERS:
		var post: BuildingBase = _own_building_near(world_pos)
		var trades: bool = post != null and post.building_type == BuildingData.BuildingType.TRADE_POST \
			and selected.any(func(unit: Node2D) -> bool: return unit is Trader)
		return {"under": TapRules.Under.TRADE_POST if trades else TapRules.Under.GROUND, "node": post if trades else null}
	var node: Node2D = pressed if pressed != null else _get_node_at(world_pos, touch)
	var resource: Node2D = _get_resource_at(world_pos, touch)
	if node != null and _is_enemy(node) and not node.is_in_group("sacred_sites"):
		return {"under": TapRules.Under.ENEMY, "node": node}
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


func _carry_out(order: TapRules.Order, node: Node2D, screen_pos: Vector2) -> void:
	var world_pos := _screen_to_world(screen_pos)
	var tile: Vector2i = _world_to_tile(world_pos)
	if order == TapRules.Order.MARCH and node != null:
		tile = _world_to_tile(node.global_position)
	_record_touch_input(screen_pos, world_pos, String(TapRules.Order.find_key(order)).to_lower(), node, null, tile)
	match order:
		TapRules.Order.MARCH, TapRules.Order.RUN, TapRules.Order.WALK:
			ground_tap_order = "attack" if order == TapRules.Order.MARCH else ""
			move_command.emit(tile)
			ground_tap_order = ""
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
			if selected.size() != 1 or selected[0] != node:
				select_single(node)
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
		TapRules.Order.NONE:
			return
	order_given.emit(order, node)
	if order in [TapRules.Order.GATHER, TapRules.Order.WORK, TapRules.Order.SHELTER] and not _was_refused(node):
		_clear_selection()


## A Farm that has its worker takes nobody else: they stay picked for a better one.
func _was_refused(node: Node2D) -> bool:
	return node is BuildingBase and (node as BuildingBase).provides_food and (node as BuildingBase).state == BuildingBase.State.ACTIVE \
		and not NetworkSession.is_client() \
		and not selected.any(func(unit: Node2D) -> bool: return unit is Villager and (unit as Villager).gather_target == node)


## The unit under a finger that just landed. It stays the target when it walks
## on while the finger is still down.
func _unit_pressed(screen_pos: Vector2) -> UnitBase:
	match picked_kind():
		TapRules.Picked.SOLDIERS:
			var enemy: Node2D = enemy_at(screen_pos)
			if enemy != null or _is_picked_in_view():
				return enemy as UnitBase
		TapRules.Picked.WALKERS: return null
	return _get_node_at(_screen_to_world(screen_pos), true) as UnitBase


func _pressed_unit() -> Node2D:
	return _touch_press_unit.get_ref() as Node2D if _touch_press_unit != null else null


## A visible enemy within a thumb's reach of this point of the screen.
func enemy_at(screen_pos: Vector2) -> Node2D:
	return _enemy_near(_screen_to_world(screen_pos))


func own_building_at(screen_pos: Vector2) -> BuildingBase:
	return _own_building_near(_screen_to_world(screen_pos))


## Drawn bodies first, then whoever is nearest within the radius, then buildings.
func _enemy_near(world_pos: Vector2) -> Node2D:
	var direct: Node2D = _enemy_under(world_pos)
	if direct is UnitBase:
		return direct
	var radius: float = _screen_px_to_world_radius(touch_unit_hit_radius_px)
	var nearest: Node2D = null
	var painted: Node2D = null
	var distance: float = radius
	for entry: Node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(entry) or not _is_enemy(entry):
			continue
		var away: float = _unit_figure_distance(entry as Node2D, world_pos)
		if away <= distance:
			distance = away
			nearest = entry
		elif nearest == null and _is_touch_on_unit_art(entry, world_pos):
			painted = entry
	if nearest == null and painted != null and not _unit_art_covered(painted, world_pos):
		nearest = painted
	if nearest != null or direct != null:
		return nearest if nearest != null else direct
	for entry: Node in get_tree().get_nodes_in_group("buildings"):
		if not entry is BuildingBase or not _is_current_selection_entry(entry) or not _is_enemy(entry):
			continue
		for step: int in 16:
			if _is_touch_on_building_facade(entry, world_pos + Vector2.from_angle(TAU * float(step) / 8.0) * radius * (0.5 if step < 8 else 1.0)):
				return entry
	return null


## The enemy whose drawn body or wall is exactly here.
func _enemy_under(world_pos: Vector2) -> Node2D:
	for group: String in ["units", "buildings"]:
		var hit: Node2D = null
		var distance: float = INF
		for entry: Node in get_tree().get_nodes_in_group(group):
			if not _is_current_selection_entry(entry) or not _is_enemy(entry):
				continue
			var enemy := entry as Node2D
			var touched: bool = _is_touch_on_unit_body(enemy, world_pos) or _is_touch_on_unit_echo(enemy, world_pos) if group == "units" else _is_touch_on_building_facade(enemy, world_pos)
			var away: float = _drawn_position(enemy).distance_squared_to(world_pos)
			if touched and away < distance:
				distance = away
				hit = enemy
		if hit != null:
			return hit
	return null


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


## The stone at the middle of the Sacred Site, not its whole ring.
func _site_near(world_pos: Vector2) -> Node2D:
	var site := get_tree().get_first_node_in_group("sacred_sites") as Node2D
	if site == null or not _is_visible_to_local_player(site) \
			or site.global_position.distance_to(world_pos) > _screen_px_to_world_radius(touch_building_hit_radius_px):
		return null
	return site


## --- Drag-box selection ---

func is_hold_gesture_active() -> bool:
	return _hold_gesture_armed


func _arm_hold_gesture() -> void:
	_hold_gesture_armed = true
	_playtest_record("hold_gesture_armed", {"screen": [_drag_start.x, _drag_start.y]})
	queue_redraw()


func _disarm_hold_gesture() -> void:
	if _hold_gesture_armed:
		_hold_gesture_armed = false
		queue_redraw()


## A slow finger never loses its order: only one that moved drew a box.
func _is_box(release_pos: Vector2) -> bool:
	return _drag_start.distance_to(release_pos) >= touch_tap_slop_px


func _finish_hold_gesture(release_pos: Vector2) -> void:
	_disarm_hold_gesture()
	if _is_box(release_pos):
		_drag_end = release_pos
		_finish_drag_select()
	elif picked_kind() == TapRules.Picked.WALKERS and selected.all(func(unit: Node2D) -> bool: return unit is UnitBase and (unit as UnitBase).unit_type == UnitData.UnitType.SCOUT):
		queue_order_command.emit(_screen_to_world(_drag_start), null)
	else:
		_handle_tap(_drag_start, true, _pressed_unit())


## Soldiers if there are any in the box, else villagers. An empty box changes
## nothing.
func _finish_drag_select() -> void:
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
	var people: Array[Node2D] = TapRules.box(soldiers, villagers, walkers)
	if not people.is_empty():
		select_many(people)
	_playtest_record("selection_area_result", {
		"screen_start": [_drag_start.x, _drag_start.y],
		"screen_end": [_drag_end.x, _drag_end.y],
		"selected_count": selected.size(),
	})
	_drag_rect = Rect2()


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
	var previous_cleanup: bool = _emitting_selection_cleanup
	_emitting_selection_cleanup = automatic_cleanup
	selection_changed.emit(selected)
	_emitting_selection_cleanup = previous_cleanup


func _clear_selection() -> void:
	cancel_building_rally()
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


func _remove_from_selection(node: Node2D) -> void:
	_prune_stale_selection()
	if node == null or not is_instance_valid(node):
		return
	if node in selected:
		selected.erase(node)
		if node.has_method("deselect"):
			node.deselect()
		_emit_selection_changed()


func select_all_own_units() -> void:
	set_touch_area_selection_armed(false)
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
	set_touch_area_selection_armed(false)
	_clear_selection()
	_add_to_selection(node)


func select_many(nodes: Array[Node2D]) -> void:
	set_touch_area_selection_armed(false)
	_begin_selection_batch()
	_clear_selection()
	for node in nodes:
		if not _is_current_selection_entry(node):
			continue
		_add_to_selection(node)
	_end_selection_batch()


func deselect_all() -> void:
	set_touch_area_selection_armed(false)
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


## Never adopt a field contact or change an in-progress Move into an attack.
func _can_aim_portrait() -> bool:
	return not selected.is_empty() and is_instance_valid(game_map) and can_process() and is_processing_unhandled_input() \
		and not unit_command_armed and not touch_area_selection_armed and _active_touch_indices.is_empty() and _mouse_contact_tokens.is_empty()


func _valid_order_unit(entry: Variant) -> bool:
	return is_instance_valid(entry) and entry is UnitBase and entry.player_owner == 0 \
		and entry.is_inside_tree() and not entry.is_queued_for_deletion() and entry.hp > 0.0 \
		and entry.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]


## The second-tap grace chip on a uniform selection is never a drag source.
## Never rebuild a wing from the map roster or silently drop an invalid actor.
func type_move_units(role: int) -> Array[UnitBase]:
	var units: Array[UnitBase] = []
	if not _can_aim_portrait() or selected.size() < 2:
		return []
	for entry: Variant in selected:
		if not _valid_order_unit(entry):
			return []
		if entry.unit_type != role:
			continue
		if role == UnitData.UnitType.VILLAGER or (role != UnitData.UnitType.SCOUT and entry.damage <= 0.0):
			return []
		units.append(entry)
	if units.size() == selected.size():
		return []
	if NetworkSession.is_client() and (NetworkSession.state != "playing" or NetworkSession.selection_ids(units).size() != units.size()):
		return []
	return units


func drag_type_to(screen_pos: Vector2, role: int, original: Array[UnitBase]) -> void:
	if not original.is_empty() and original == type_move_units(role):
		type_move_command.emit(_world_to_tile(_screen_to_world(screen_pos)), original)


func get_portrait_order() -> PortraitOrder:
	if not _can_aim_portrait():
		return PortraitOrder.NONE
	var order := PortraitOrder.NONE
	for entry: Variant in selected:
		if not _valid_order_unit(entry):
			return PortraitOrder.NONE
		if entry.unit_type == UnitData.UnitType.SCOUT:
			if order == PortraitOrder.ATTACK_MOVE:
				return PortraitOrder.NONE
			order = PortraitOrder.MOVE
		else:
			if order == PortraitOrder.MOVE or entry.unit_type == UnitData.UnitType.VILLAGER or entry.damage <= 0.0:
				return PortraitOrder.NONE
			order = PortraitOrder.ATTACK_MOVE
	if NetworkSession.is_client() and (NetworkSession.state != "playing" or NetworkSession.selection_ids(selected).size() != selected.size()):
		return PortraitOrder.NONE
	return order


func drag_portrait_to(screen_pos: Vector2, order: PortraitOrder) -> void:
	if order == PortraitOrder.NONE or order != get_portrait_order():
		return
	# Both commands aim through units and buildings at the tile under the finger.
	var tile := _world_to_tile(_screen_to_world(screen_pos))
	if order == PortraitOrder.MOVE:
		move_command.emit(tile)
	else:
		attack_move_command.emit(tile)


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
		and not touch_area_selection_armed and figure_hit is Villager and figure_hit.player_owner == 0 \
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
	cancel_building_rally()
	_playtest_pointer_source = "mouse_right"
	_prune_stale_selection()
	if selected.is_empty():
		return
	var world_pos := _screen_to_world(screen_pos)

	# Check for enemy target → attack
	var tapped_node: Node2D = _get_node_at(world_pos, false)
	if tapped_node != null and tapped_node.is_in_group("sacred_sites"):
		_record_touch_input(screen_pos, world_pos, "move", tapped_node, null, _world_to_tile(tapped_node.global_position))
		move_command.emit(_world_to_tile(tapped_node.global_position))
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

	# Empty ground → move command
	var tile_pos := _world_to_tile(world_pos)
	_record_touch_input(screen_pos, world_pos, "move", tapped_node, resource_node, tile_pos)
	move_command.emit(tile_pos)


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
func _unit_figure_distance(node: Node2D, world_pos: Vector2) -> float:
	var anchor: Vector2 = Vector2.ZERO
	var sprite: Sprite2D = node.get_node_or_null("UnitSprite") as Sprite2D
	if not legacy_picking and node is UnitBase and sprite != null and sprite.texture != null:
		anchor = sprite.to_global(_unit_touch_body_rect(sprite).get_center()) - node.global_position
	var feet: Vector2 = _pick_position(node, world_pos, anchor * 0.5)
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


func _refresh_touch_target_diagnostics() -> void:
	if OS.has_feature("production"):
		return
	touch_target_diagnostics = {
		"units": _collect_touch_targets("units"),
		"buildings": _collect_touch_targets("buildings"),
		"resources": _collect_touch_targets("resources"),
	}


func _collect_touch_targets(group_name: String) -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	for node in get_tree().get_nodes_in_group(group_name):
		if not _is_current_selection_entry(node):
			continue
		var node_2d: Node2D = node as Node2D
		if group_name == "resources" and not _is_resource_target_valid_for_local_player(node_2d):
			continue
		var screen_pos: Vector2 = _world_to_screen(node_2d.global_position)
		if screen_pos.x < -64.0 or screen_pos.x > viewport_size.x + 64.0:
			continue
		if screen_pos.y < -64.0 or screen_pos.y > viewport_size.y + 64.0:
			continue
		var target: Dictionary = {
			"path": str(node_2d.get_path()),
			"screen_x": screen_pos.x,
			"screen_y": screen_pos.y,
			"world_x": node_2d.global_position.x,
			"world_y": node_2d.global_position.y,
		}
		if node_2d is UnitBase:
			var unit: UnitBase = node_2d as UnitBase
			target["player_owner"] = unit.player_owner
			target["unit_type"] = unit.unit_type
		elif node_2d is BuildingBase:
			var building: BuildingBase = node_2d as BuildingBase
			target["player_owner"] = building.player_owner
		elif node_2d is ResourceNode:
			var resource: ResourceNode = node_2d as ResourceNode
			target["resource_type"] = resource.resource_type
		targets.append(target)
	return targets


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
		"area_selection_armed": touch_area_selection_armed,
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
	if _is_box(_drag_end):
		var rect := Rect2(origin, canvas_inv * _drag_end - origin).abs()
		draw_rect(rect, Color(0.3, 0.7, 1.0, 0.25), true)
		draw_rect(rect, Color(0.3, 0.7, 1.0, 0.8), false, 1.5 * pixel)
	else:
		draw_arc(origin, 34.0 * pixel, 0.0, TAU, 32, Color(0.3, 0.7, 1.0, 0.8), 2.0 * pixel)
