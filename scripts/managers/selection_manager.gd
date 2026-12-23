class_name SelectionManager
extends Node2D
## Handles unit and building selection via tap, drag-box, and double-tap.
## Issues move/attack commands based on what is tapped while units are selected.

## Emitted when the selection set changes.
signal selection_changed(selected_units: Array[Node2D])
## Emitted when a move command is issued to a tile.
signal move_command(target_tile: Vector2i)
## A chip drag keeps the full selection and sends only these recipients.
signal type_move_command(target_tile: Vector2i, units: Array[UnitBase])
## Hold ground is the deliberate fighting journey; tap ground is passive.
signal attack_move_command(target_tile: Vector2i)
signal queue_order_command(world_position: Vector2, target: Node2D)
signal cancel_queue_command()
## Hold on a resource with villagers: gather after their current waypoints.
signal queue_gather_command(resource_node: Node2D)
## Hold on a visible enemy while units walk a route: attack after the waypoints.
signal queue_attack_command(target: Node2D)
## Selected troops tapped onto an own producer that trains their type (or
## workers onto their Town Center): recruit one more of `unit_type` there.
signal train_from_selection_command(building: Node2D, unit_type: int)
## A quick two-finger tap in the world: put the current selection away.
signal two_finger_tap_clear_requested()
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
signal touch_context_opened()
signal touch_context_closed()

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

## --- Double-tap detection ---
var _last_tap_time := 0.0
var _last_tap_position := Vector2.ZERO
var _last_tap_was_ground_move := false
var _last_tap_canvas_transform := Transform2D.IDENTITY
var _double_tap_interval := 0.35  # seconds
var _double_tap_radius := 30.0  # pixels
## H: a plain ground tap sends soldiers as an attack-move; a second tap on the
## same spot right after turns that order into a plain move (fall back, ignore
## enemies on the way). Set only while `move_command` is emitted for a plain
## touch ground tap: "attack", "retreat" or "" (plain move).
var ground_tap_order: String = ""
## H: soldiers' default ground order. Main reads it; tests and settings may
## turn it off to restore the older plain-move tap.
var ground_tap_attack_move: bool = true

## Visual drag-box rectangle.
var _drag_rect: Rect2 = Rect2()

## --- Touch long-press context ---
enum TouchContextAction { MOVE = 100, ATTACK = 101, GATHER = 102, BUILD = 103, SELECT = 104, CLEAR = 105, ATTACK_MOVE = 106, QUEUE = 107, CANCEL_QUEUE = 108, GARRISON = 109 }
var _touch_hold_active := false
var _touch_hold_elapsed := 0.0
var _touch_hold_started_at_msec: int = 0
var _touch_long_press_consumed := false
var _touch_hold_canceled := false
var _touch_max_displacement_px := 0.0
# A hold that has passed the threshold waits for the finger to lift. Lifting in
# place runs the hold action (queue, gather, ...); dragging first turns the hold
# into a gesture: a rally line from a producer, a pull-down attack-move, or a box.
var _hold_gesture_armed := false
var _hold_gesture_origin := Vector2.ZERO
var _hold_gesture_node: WeakRef = null
@export var hold_gesture_slop_px: float = 18.0
@export var hold_pull_down_min_px: float = 48.0
@export var touch_context_enabled: bool = true
@export var long_press_threshold: float = 0.35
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
@export var touch_context_diagnostics: Dictionary = {}
@export var touch_input_diagnostics: Dictionary = {}
@export var touch_target_diagnostics: Dictionary = {}
var _touch_pan_gesture := false
## Two-finger tap (both contacts down and up quickly, barely moving, no real
## pinch) clears the selection: the one gesture that never means "move here".
const TWO_FINGER_TAP_LAND_MSEC: int = 180
const TWO_FINGER_TAP_MAX_MSEC: int = 400
const TWO_FINGER_TAP_SLOP_PX: float = 24.0
const TWO_FINGER_TAP_MAX_ZOOM_CHANGE: float = 0.04
var _two_finger_tap_starts: Dictionary = {}  # contact index -> press position
var _two_finger_tap_max_px: float = 0.0
var _two_finger_tap_started_msec: int = 0
var _two_finger_tap_zoom: float = 1.0
var _two_finger_tap_valid: bool = false
var _touch_context_open := false
var _touch_context_menu: PopupMenu = null
var _context_world_pos := Vector2.ZERO
var _context_target: Node2D = null
var _context_resource: Node2D = null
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
var _last_tap_target_id: int = 0
var _next_touch_target_refresh_msec: int = 0
var _last_touch_context_action: String = ""
var _last_touch_context_action_id: int = -1
var _last_touch_context_timestamp_ms: int = 0
var _touch_context_execution_count: int = 0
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
	_last_tap_time = 0.0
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
		# The destination tap starts a new one-shot gesture; it must not combine
		# with the selection tap that preceded the HUD button press.
		_last_tap_time = 0.0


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
func cancel_touch_gesture(preserve_completed_tap: bool = false) -> void:
	_playtest_cancel_contacts("context_or_selection_change")
	# Selection signals can run synchronously inside a successful tap release.
	# Keep that completed tap available for double-tap selection while still
	# discarding history whenever a live contact or another cancellation owns it.
	var keep_completed_tap: bool = (
		preserve_completed_tap
		and _active_touch_indices.is_empty()
		and _released_world_touch_indices.is_empty()
		and not _touch_hold_active
		and _touch_hold_started_at_msec == 0
		and not _is_dragging
	)
	if touch_area_selection_armed:
		touch_area_selection_armed = false
		touch_area_selection_changed.emit(false)
	_touch_area_gesture = false
	_disarm_hold_gesture()
	_touch_hold_active = false
	_touch_hold_elapsed = 0.0
	_touch_hold_started_at_msec = 0
	_touch_long_press_consumed = false
	_touch_hold_canceled = false
	_touch_max_displacement_px = 0.0
	_touch_pan_gesture = false
	_reset_two_finger_tap()
	_active_touch_indices.clear()
	_released_world_touch_indices.clear()
	_primary_touch_index = -1
	_touch_press_unit = null
	_is_dragging = false
	_mouse_contact_tokens.clear()
	_left_mouse_max_displacement = 0.0
	_right_mouse_max_displacement = 0.0
	if not keep_completed_tap:
		_last_tap_time = 0.0
	_hide_touch_context()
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
	if touch_context_enabled:
		_ensure_touch_context_menu()
	_refresh_touch_context_diagnostics()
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
		_arm_hold_gesture(_drag_end)
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	_playtest_observe_input(event)
	# Two-finger tap travel is tracked here: GUI can consume a drag or release.
	if event is InputEventScreenDrag and _two_finger_tap_starts.has((event as InputEventScreenDrag).index):
		_note_two_finger_tap_position((event as InputEventScreenDrag).index, (event as InputEventScreenDrag).position)
	elif event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed and _two_finger_tap_starts.has((event as InputEventScreenTouch).index):
		_note_two_finger_tap_position((event as InputEventScreenTouch).index, (event as InputEventScreenTouch).position)
		if (event as InputEventScreenTouch).canceled:
			_two_finger_tap_valid = false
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
		_touch_long_press_consumed = false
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
			_reset_two_finger_tap()
			_two_finger_tap_starts[event.index] = event.position
			_two_finger_tap_started_msec = Time.get_ticks_msec()
			_two_finger_tap_zoom = _get_camera_zoom_scalar()
		_active_touch_indices[event.index] = true
		if _active_touch_indices.size() == 2 and event.index != _primary_touch_index and _two_finger_tap_starts.size() == 1:
			_two_finger_tap_starts[event.index] = event.position
			_two_finger_tap_valid = (
				Time.get_ticks_msec() - _two_finger_tap_started_msec <= TWO_FINGER_TAP_LAND_MSEC
				and _two_finger_tap_max_px < TWO_FINGER_TAP_SLOP_PX
				and not _hold_gesture_armed
				and not touch_area_selection_armed
				and not _touch_context_open
			)
		elif _active_touch_indices.size() > 2:
			_two_finger_tap_valid = false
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
		_hide_touch_context()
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
		_touch_long_press_consumed = false
		_touch_hold_canceled = _touch_pan_gesture or _touch_area_gesture
		_touch_max_displacement_px = 0.0
		if not unit_command_armed and not _touch_pan_gesture and not _touch_area_gesture:
			var point := _screen_to_world(event.position)
			var army_tap := _has_selected_fighter()
			var pressed_node := _get_node_at(point, true, army_tap)
			if pressed_node is UnitBase and _keep_pressed_unit(pressed_node, event.position, army_tap):
				_touch_press_unit = weakref(pressed_node)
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
			_two_finger_tap_valid = false
		elif _two_finger_tap_starts.has(event.index):
			_note_two_finger_tap_position(event.index, event.position)
			if _active_touch_indices.is_empty() and _finish_two_finger_tap():
				_playtest_classify_contact(event.index, "two_finger_tap", "clear_selection")
				get_viewport().set_input_as_handled()
				_finish_released_touch(event.index)
				queue_redraw()
				return
		if event.canceled or not owned_world_press:
			_playtest_classify_contact(event.index, "cancel" if event.canceled else "suppressed", "os_canceled" if event.canceled else "no_world_press")
			if _touch_area_gesture and touch_area_selection_armed:
				touch_area_selection_armed = false
				touch_area_selection_changed.emit(false)
			if event.index == _primary_touch_index:
				_touch_hold_active = false
				_touch_hold_started_at_msec = 0
				_touch_long_press_consumed = false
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
			_last_tap_time = 0.0
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			queue_redraw()
			return
		if _hold_gesture_armed:
			_playtest_classify_contact(event.index, "hold", "hold_gesture_release")
			_touch_hold_started_at_msec = 0
			_touch_long_press_consumed = false
			_finish_hold_gesture(event.position)
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			queue_redraw()
			return
		if _touch_context_open:
			_playtest_classify_contact(event.index, "hold", "context_menu_open")
			_touch_hold_started_at_msec = 0
			_touch_long_press_consumed = false
			_is_dragging = false
			queue_redraw()
			_finish_released_touch(event.index)
			return
		if _touch_long_press_consumed:
			_playtest_classify_contact(event.index, "hold", "context_already_executed")
			# The threshold callback already opened the context action. A
			# single-action menu executes immediately, so its release must not
			# run the long-press fallback (or the normal tap path) a second time.
			_touch_hold_started_at_msec = 0
			_touch_long_press_consumed = false
			_is_dragging = false
			queue_redraw()
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			return
		_record_touch_displacement(event.position)
		var held_long_enough: bool = _touch_hold_has_elapsed(Time.get_ticks_msec())
		_touch_hold_started_at_msec = 0
		if _active_touch_indices.is_empty() and not _touch_pan_gesture and not _touch_hold_canceled and held_long_enough and _holds_allowed():
			_playtest_classify_contact(event.index, "hold", "release_threshold")
			_touch_long_press_consumed = true
			_open_touch_context(event.position)
			_touch_long_press_consumed = false
			queue_redraw()
			get_viewport().set_input_as_handled()
			_finish_released_touch(event.index)
			return
		if _active_touch_indices.is_empty() and not _touch_pan_gesture and _touch_max_displacement_px < touch_tap_slop_px:
			_playtest_classify_contact(event.index, "tap", "below_tap_slop")
			var pressed_unit: Node2D = _touch_press_unit.get_ref() as Node2D if _touch_press_unit != null else null
			_handle_tap(event.position, true, pressed_unit)
		elif _touch_pan_gesture:
			_playtest_classify_contact(event.index, "pan" if _active_touch_indices.is_empty() else "pinch", "camera_owned_movement")
		else:
			_playtest_classify_contact(event.index, "cancel", "contact_no_longer_actionable")
		if _active_touch_indices.is_empty():
			_finish_released_touch(event.index)
		queue_redraw()


func _reset_two_finger_tap() -> void:
	_two_finger_tap_starts.clear()
	_two_finger_tap_max_px = 0.0
	_two_finger_tap_started_msec = 0
	_two_finger_tap_valid = false


func _note_two_finger_tap_position(index: int, position: Vector2) -> void:
	var start: Vector2 = _two_finger_tap_starts.get(index, position)
	_two_finger_tap_max_px = maxf(_two_finger_tap_max_px, start.distance_to(position))
	if _two_finger_tap_max_px >= TWO_FINGER_TAP_SLOP_PX:
		_two_finger_tap_valid = false


## Called when the last world contact lifts. True when both fingers formed a
## quick, still tap with no meaningful zoom; requests a selection clear.
func _finish_two_finger_tap() -> bool:
	var valid: bool = (
		_two_finger_tap_valid
		and _two_finger_tap_starts.size() == 2
		and Time.get_ticks_msec() - _two_finger_tap_started_msec <= TWO_FINGER_TAP_MAX_MSEC
		and _two_finger_tap_max_px < TWO_FINGER_TAP_SLOP_PX
		and absf(_get_camera_zoom_scalar() / maxf(0.001, _two_finger_tap_zoom) - 1.0) <= TWO_FINGER_TAP_MAX_ZOOM_CHANGE
	)
	_reset_two_finger_tap()
	if not valid or (selected.is_empty() and not unit_command_armed and _rally_producer == null):
		return false
	_last_tap_time = 0.0
	_playtest_record("two_finger_tap_clear", {"selected_count": selected.size()})
	two_finger_tap_clear_requested.emit()
	return true


func _handle_drag(event: InputEventScreenDrag) -> void:
	_last_touch_input_msec = Time.get_ticks_msec()
	if not _active_touch_indices.has(event.index):
		# A GUI-owned or unknown contact cannot enter a world gesture by dragging.
		_playtest_note_suppressed_drag(event.index, "gui_or_unknown_contact")
		return
	if _touch_context_open:
		_playtest_note_suppressed_drag(event.index, "world_context_menu_open")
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
	return touch_context_enabled and GameManager.hold_shortcuts_enabled and not deck_tap.is_valid()


func _touch_hold_has_elapsed(now_msec: int) -> bool:
	return not _touch_hold_canceled and _touch_hold_started_at_msec > 0 \
		and now_msec - _touch_hold_started_at_msec >= int(round(long_press_threshold * 1000.0))


func _cancel_pending_touch_hold() -> void:
	# A pan/pinch separates taps even if the next tap uses the same screen
	# coordinates. Its destination belongs to the newly rendered map view.
	_last_tap_time = 0.0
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
		_hide_touch_context()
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
	var consumed: bool = false
	var world_pos := _screen_to_world(screen_pos)
	var army_tap := is_touch_input and not unit_command_armed and _has_selected_fighter()
	var tapped_node := _get_node_at(world_pos, is_touch_input, army_tap)
	var retained_unit: bool = is_touch_input and not unit_command_armed and pressed_unit is UnitBase and _is_current_selection_entry(pressed_unit) and _is_visible_to_local_player(pressed_unit)
	if retained_unit:
		tapped_node = pressed_unit
	var resource_node: Node2D = _get_resource_at(world_pos, is_touch_input)
	# H (G1): with a group selected, a tap that lands on one of its own members
	# (a crowd, a walker crossing the spot) is an order to that spot, not a
	# request to shrink the army to that one soldier. Type chips and double
	# tap still narrow the selection on purpose.
	if is_touch_input and not unit_command_armed and selected.size() >= 2 and tapped_node is UnitBase \
			and selected.has(tapped_node) and not _is_enemy(tapped_node) and not (tapped_node is Villager and resource_node != null):
		var group_soldiers: int = 0
		for entry: Node2D in selected:
			if entry is UnitBase and not entry is Villager:
				group_soldiers += 1
		if group_soldiers >= 2:
			tapped_node = null
			retained_unit = false
	# The explicit flag owns one destination, even if a friendly worker stands
	# on the resource. Existing gather/move handlers retain authority and costs.
	if is_building_rally_armed():
		cancel_building_rally()
		_last_tap_time = 0.0
		if resource_node != null and _has_selected_villager_producer():
			gather_command.emit(resource_node)
		else:
			move_command.emit(_world_to_tile(world_pos))
		get_viewport().set_input_as_handled()
		return
	# Selected workers keep their resource intent even when another worker's
	# body or discovery ring sits over the node. Hold > Select remains an
	# explicit way to inspect that worker; a plain worker away from a resource
	# still selects normally. Resolve before double-tap so repeat gathers
	# never turn into an accidental select-all.
	if is_touch_input and not unit_command_armed and _has_selected_villagers() \
			and resource_node != null and tapped_node is Villager and not _is_enemy(tapped_node):
		_record_touch_input(screen_pos, world_pos, "gather", tapped_node, resource_node)
		gather_command.emit(resource_node)
		_last_tap_time = 0.0
		get_viewport().set_input_as_handled()
		return
	var tap_target_id: int = tapped_node.get_instance_id() if tapped_node != null else 0
	# Camera movement between contacts starts a new intent even when it came
	# from a minimap, keyboard, or zoom rather than a world pan gesture.
	if is_touch_input and not _last_tap_canvas_transform.is_equal_approx(get_viewport().get_canvas_transform()):
		_last_tap_time = 0.0
	# Check double-tap.
	var now := Time.get_ticks_msec() / 1000.0
	# Repeated destinations remain orders. Double-tap grouping belongs only
	# to friendly units; a second enemy tap must never replace the army.
	if not unit_command_armed and tapped_node is UnitBase and not _is_enemy(tapped_node) and tap_target_id != 0 and tap_target_id == _last_tap_target_id \
			and _last_tap_time > 0.0 \
			and now - _last_tap_time < _double_tap_interval \
			and screen_pos.distance_to(_last_tap_position) < _double_tap_radius:
		_handle_double_tap(screen_pos, is_touch_input, tapped_node)
		_last_tap_time = 0.0
		if is_touch_input:
			get_viewport().set_input_as_handled()
		return
	var repeated_ground_tap: bool = (
		_last_tap_was_ground_move and tapped_node == null and _last_tap_time > 0.0
		and now - _last_tap_time < _double_tap_interval * 1.4
		and screen_pos.distance_to(_last_tap_position) < _double_tap_radius
	)
	_last_tap_time = now
	_last_tap_position = screen_pos
	_last_tap_canvas_transform = get_viewport().get_canvas_transform()
	_last_tap_target_id = tap_target_id
	_last_tap_was_ground_move = false

	var shift_held: bool = Input.is_key_pressed(KEY_SHIFT)
	var has_selected_villagers: bool = _has_selected_villagers()
	var has_selected_units: bool = _has_selected_units()
	_record_touch_input(screen_pos, world_pos, "pending", tapped_node, resource_node)

	if unit_command_armed and has_selected_units:
		# An explicit command mode owns the next world tap regardless of what is
		# underneath it. Main applies the armed Move/A-Move/Patrol semantics after
		# receiving this common destination signal.
		var armed_tile_pos := _world_to_tile(world_pos)
		_record_touch_input(
			screen_pos,
			world_pos,
			"armed_command",
			tapped_node,
			resource_node,
			armed_tile_pos
		)
		# This completes an explicit one-shot gesture. A quick following tap
		# may select a production building rather than double-select a unit type.
		_last_tap_time = 0.0
		move_command.emit(armed_tile_pos)
		if is_touch_input:
			get_viewport().set_input_as_handled()
		return

	# H: with a Town Center selected, a resource tap is its rally even when a
	# worker stands on the sheep or bush (that worker can be held > Select).
	if is_touch_input and resource_node != null and _has_selected_villager_producer() \
			and (tapped_node == null or tapped_node == resource_node or (tapped_node is Villager and not _is_enemy(tapped_node))):
		_record_touch_input(screen_pos, world_pos, "resource_rally", tapped_node, resource_node)
		gather_command.emit(resource_node)
		_last_tap_time = 0.0
		get_viewport().set_input_as_handled()
		return

	if _try_trade_target(tapped_node):
		get_viewport().set_input_as_handled()
		return

	if is_touch_input and has_selected_units and ((retained_unit and not _is_enemy(tapped_node)) or _is_direct_friendly_unit_reselection(tapped_node, screen_pos)):
		if selected.has(tapped_node):
			# One rule for every selection outside the G1 soldier-crowd order
			# above: tapping a unit that is already selected drops just that
			# unit (the sole unit -> empty selection, like a building). It never
			# silently shrinks a group to one member. The tap stays armed, so a
			# quick second tap is the usual double-tap "every one of this type";
			# a later tap on the dropped unit selects it alone.
			_record_touch_input(screen_pos, world_pos, "deselect", tapped_node, resource_node)
			if selected.size() == 1:
				_clear_selection()
			else:
				_remove_from_selection(tapped_node)
			get_viewport().set_input_as_handled()
			return
		_clear_selection()
		_add_to_selection(tapped_node)
		_record_touch_input(screen_pos, world_pos, "select_unit", tapped_node, resource_node)
		get_viewport().set_input_as_handled()
		return

	# Selected troops tapped onto their own producer recruit one more of their
	# kind; workers tapped onto a Town Center with no home order recruit a
	# worker. The unit selection stays, so repeated taps queue more.
	if is_touch_input and has_selected_units and tapped_node != resource_node \
			and _is_direct_friendly_building_reselection(tapped_node, screen_pos) \
			and not (has_selected_villagers and (_is_under_construction(tapped_node) or _home_building_order(tapped_node) != "")):
		var train_type: int = _selection_train_type(tapped_node)
		if train_type >= 0:
			_record_touch_input(screen_pos, world_pos, "train", tapped_node, resource_node)
			_last_tap_time = 0.0
			train_from_selection_command.emit(tapped_node, train_type)
			get_viewport().set_input_as_handled()
			return

	if is_touch_input and has_selected_units \
			and _is_direct_friendly_building_reselection(tapped_node, screen_pos) \
			and _is_touch_on_building_facade(tapped_node, world_pos) \
			and tapped_node != resource_node:
		# A visible wall is deliberate production/construction intent, even
		# when an adjacent resource has a generous overview discovery ring.
		# A Farm that is itself the resource keeps its normal gather meaning.
		var home_order: String = _home_building_order(tapped_node) if has_selected_villagers and not _is_under_construction(tapped_node) else ""
		if has_selected_villagers and _is_under_construction(tapped_node):
			_record_touch_input(screen_pos, world_pos, "build", tapped_node, resource_node)
			build_command.emit(tapped_node)
		elif home_order == "garrison":
			_record_touch_input(screen_pos, world_pos, "garrison", tapped_node, resource_node)
			garrison_command.emit(tapped_node)
		elif home_order == "dropoff":
			_record_touch_input(screen_pos, world_pos, "dropoff", tapped_node, resource_node)
			dropoff_command.emit(tapped_node)
		elif home_order == "lure":
			_record_touch_input(screen_pos, world_pos, "lure", tapped_node, resource_node)
			lure_command.emit(tapped_node)
		else:
			_clear_selection()
			_add_to_selection(tapped_node)
			_record_touch_input(screen_pos, world_pos, "select_building", tapped_node, resource_node)
		get_viewport().set_input_as_handled()
		return

	if is_touch_input and has_selected_villagers and resource_node != null \
			and (tapped_node == null or not _is_enemy(tapped_node)):
		# On touch, resource intent should win over nearby friendly-unit hitboxes.
		_record_touch_input(screen_pos, world_pos, "gather", tapped_node, resource_node)
		gather_command.emit(resource_node)
		get_viewport().set_input_as_handled()
		return

	if tapped_node != null and tapped_node.is_in_group("sacred_sites"):
		# The objective cannot take attack damage. A troop tap means enter its
		# capture ring; other selections can inspect the visible site normally.
		if is_touch_input and has_selected_units:
			var sacred_tile: Vector2i = _world_to_tile(tapped_node.global_position)
			_record_touch_input(screen_pos, world_pos, "move", tapped_node, resource_node, sacred_tile)
			move_command.emit(sacred_tile)
		else:
			_clear_selection()
			_add_to_selection(tapped_node)
			_record_touch_input(screen_pos, world_pos, "select", tapped_node, resource_node)
		_last_tap_time = 0.0
		if is_touch_input:
			get_viewport().set_input_as_handled()
		return

	if tapped_node != null:
		if is_touch_input and tapped_node is BuildingBase and selected.size() == 1 and selected[0] == tapped_node:
			# H: tapping the selected building again puts it away. On a phone a
			# ground tap with a producer selected sets its rally, so this is the
			# one-tap way back to the Build button.
			_record_touch_input(screen_pos, world_pos, "deselect", tapped_node, resource_node)
			_clear_selection()
			get_viewport().set_input_as_handled()
			return
		if selected.size() > 0 and _is_enemy(tapped_node):
			# Attack command.
			_record_touch_input(screen_pos, world_pos, "attack", tapped_node, resource_node)
			attack_command.emit(tapped_node)
			consumed = true
		elif has_selected_villagers and _is_under_construction(tapped_node):
			# Send selected villagers to build.
			_record_touch_input(screen_pos, world_pos, "build", tapped_node, resource_node)
			build_command.emit(tapped_node)
			consumed = true
		elif is_touch_input and has_selected_villagers and _home_building_order(tapped_node) != "":
			var order: String = _home_building_order(tapped_node)
			_record_touch_input(screen_pos, world_pos, order, tapped_node, resource_node)
			if order == "garrison":
				garrison_command.emit(tapped_node)
			elif order == "lure":
				lure_command.emit(tapped_node)
			else:
				dropoff_command.emit(tapped_node)
			consumed = true
		elif is_touch_input and has_selected_units and _is_direct_friendly_building_reselection(tapped_node, screen_pos):
			# A deliberate tap near the center of an owned building changes context
			# immediately with the same target as initial discovery.
			_clear_selection()
			_add_to_selection(tapped_node)
			_record_touch_input(screen_pos, world_pos, "select_building", tapped_node, resource_node)
			consumed = true
		elif is_touch_input and has_selected_units:
			# Neutral/unselectable objects keep their ground destination meaning.
			var touched_tile_pos := _world_to_tile(world_pos)
			_record_touch_input(screen_pos, world_pos, "move", tapped_node, resource_node, touched_tile_pos)
			move_command.emit(touched_tile_pos)
			consumed = true
		elif shift_held and not _is_enemy(tapped_node):
			# Shift+click: add/remove from selection
			if tapped_node in selected:
				_remove_from_selection(tapped_node)
			else:
				_add_to_selection(tapped_node)
			_record_touch_input(screen_pos, world_pos, "multi_select", tapped_node, resource_node)
			consumed = true
		else:
			# Select the tapped unit/building.
			_clear_selection()
			_add_to_selection(tapped_node)
			_record_touch_input(screen_pos, world_pos, "select", tapped_node, resource_node)
			consumed = true
		if consumed and is_touch_input:
			get_viewport().set_input_as_handled()
		return

	if resource_node != null:
		if has_selected_villagers:
			# Touch parity: villagers can gather by tapping a resource target.
			_record_touch_input(screen_pos, world_pos, "gather", tapped_node, resource_node)
			gather_command.emit(resource_node)
			consumed = true
		elif is_touch_input and has_selected_units:
			# When units are already selected, a touch on a resource should still issue
			# a ground command instead of becoming a no-op.
			var resource_tile_pos := _world_to_tile(world_pos)
			_record_touch_input(screen_pos, world_pos, "move", tapped_node, resource_node, resource_tile_pos)
			move_command.emit(resource_tile_pos)
			consumed = true
		elif selected.is_empty() or _has_selected_wildlife():
			# Wildlife: tapping from one inspected animal to the next reselects.
			_clear_selection()
			_add_to_selection(resource_node)
			_record_touch_input(screen_pos, world_pos, "select_resource", tapped_node, resource_node)
			consumed = true
		if consumed and is_touch_input:
			get_viewport().set_input_as_handled()
		return

	if is_touch_input and has_selected_units:
		# Touch parity: tapping empty ground while selected issues a move command.
		# Soldiers attack-move; tapping the same spot again falls back instead.
		_last_tap_was_ground_move = not repeated_ground_tap
		var tile_pos := _world_to_tile(world_pos)
		_record_touch_input(screen_pos, world_pos, "retreat" if repeated_ground_tap else "move", tapped_node, resource_node, tile_pos)
		ground_tap_order = "retreat" if repeated_ground_tap else ("attack" if ground_tap_attack_move else "")
		move_command.emit(tile_pos)
		ground_tap_order = ""
		consumed = true
	elif _has_selected_herd():
		# Wildlife: a ground tap with own sheep selected herds them there. Main
		# turns this destination into the `herd` order; nothing else listens.
		var herd_tile := _world_to_tile(world_pos)
		_record_touch_input(screen_pos, world_pos, "herd", tapped_node, resource_node, herd_tile)
		move_command.emit(herd_tile)
		consumed = true
	elif not shift_held:
		# An inspected building, resource, or objective needs no ground order.
		# Tapping away dismisses its card on phones as well as on desktop.
		_record_touch_input(screen_pos, world_pos, "clear", tapped_node, resource_node)
		_clear_selection()
		consumed = true
	if not consumed:
		_record_touch_input(screen_pos, world_pos, "ignored", tapped_node, resource_node)
	if consumed and is_touch_input:
		get_viewport().set_input_as_handled()


func _handle_double_tap(screen_pos: Vector2, is_touch_input: bool, preferred_target: Node2D = null) -> void:
	var world_pos := _screen_to_world(screen_pos)
	var tapped_node: Node2D = preferred_target if preferred_target != null else _get_node_at(world_pos, is_touch_input)
	if tapped_node == null:
		return

	# Select all own units of the same type that are visible on screen.
	var unit_type: String = ""
	if tapped_node.has_method("get_unit_type"):
		unit_type = tapped_node.get_unit_type()
	elif tapped_node.has_meta("unit_type"):
		unit_type = tapped_node.get_meta("unit_type")
	else:
		return

	_begin_selection_batch()
	_clear_selection()

	for node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(node):
			continue
		if _is_enemy(node as Node2D):
			continue
		var n_type := ""
		if node.has_method("get_unit_type"):
			n_type = node.get_unit_type()
		elif node.has_meta("unit_type"):
			n_type = node.get_meta("unit_type")
		if n_type == unit_type and _is_on_screen(node as Node2D):
			_add_to_selection(node as Node2D)
	_end_selection_batch()
	_record_touch_input(screen_pos, world_pos, "double_tap_select_type", tapped_node, null)


## --- Drag-box selection ---

func is_hold_gesture_active() -> bool:
	return _hold_gesture_armed


func _arm_hold_gesture(screen_pos: Vector2) -> void:
	_hold_gesture_armed = true
	_hold_gesture_origin = screen_pos
	var node: Node2D = _get_node_at(_screen_to_world(screen_pos), true)
	_hold_gesture_node = weakref(node) if node != null else null
	_playtest_record("hold_gesture_armed", {"screen": [screen_pos.x, screen_pos.y]})
	queue_redraw()


func _disarm_hold_gesture() -> void:
	if not _hold_gesture_armed:
		return
	_hold_gesture_armed = false
	_hold_gesture_node = null
	queue_redraw()


## What a held finger would do if it lifted at `screen_pos`:
## "context" (lift in place), "rally", "attack_move" or "box".
func hold_gesture_kind(screen_pos: Vector2) -> String:
	var delta: Vector2 = screen_pos - _hold_gesture_origin
	if delta.length() < hold_gesture_slop_px:
		return "context"
	var held: Variant = _hold_gesture_node.get_ref() if _hold_gesture_node != null else null
	if _is_rally_producer(held):
		return "rally"
	if _has_selected_units() and delta.y >= hold_pull_down_min_px and delta.y >= absf(delta.x) * 1.5:
		return "attack_move"
	return "box"


func _is_rally_producer(node: Variant) -> bool:
	return node is BuildingBase and is_instance_valid(node) and (node as BuildingBase).player_owner == 0 \
		and (node as BuildingBase).state == BuildingBase.State.ACTIVE and not (node as BuildingBase).trainable_units.is_empty()


func _finish_hold_gesture(release_pos: Vector2) -> void:
	var kind: String = hold_gesture_kind(release_pos)
	var origin: Vector2 = _hold_gesture_origin
	var held: Variant = _hold_gesture_node.get_ref() if _hold_gesture_node != null else null
	_disarm_hold_gesture()
	_last_tap_time = 0.0
	_playtest_record("hold_gesture_finished", {"kind": kind, "start": [origin.x, origin.y], "end": [release_pos.x, release_pos.y]})
	match kind:
		"context":
			_touch_long_press_consumed = true
			_open_touch_context(origin)
			_touch_long_press_consumed = false
		"rally":
			var producer := held as BuildingBase
			if selected.size() != 1 or selected[0] != producer:
				_begin_selection_batch()
				_clear_selection()
				_add_to_selection(producer)
				_end_selection_batch()
			var world_pos := _screen_to_world(release_pos)
			var resource_node: Node2D = _get_resource_at(world_pos, true)
			if resource_node != null and _has_selected_villager_producer():
				gather_command.emit(resource_node)
			else:
				move_command.emit(_world_to_tile(world_pos))
		"attack_move":
			attack_move_command.emit(_world_to_tile(_screen_to_world(origin)))
		_:
			_drag_start = origin
			_drag_end = release_pos
			_finish_drag_select()


func _finish_drag_select() -> void:
	_drag_rect = Rect2(_drag_start, _drag_end - _drag_start).abs()
	_begin_selection_batch()
	_clear_selection()

	for node in get_tree().get_nodes_in_group("units"):
		if not _is_current_selection_entry(node):
			continue
		var screen_pos := _world_to_screen(_drawn_position(node as Node2D))
		if _drag_rect.has_point(screen_pos):
			# Only select own units during drag.
			if not _is_enemy(node as Node2D):
				_add_to_selection(node as Node2D)
	_end_selection_batch()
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
		_refresh_touch_context_diagnostics()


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
	_last_tap_time = 0.0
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
	_last_tap_time = 0.0
	_clear_selection()
	_add_to_selection(node)


func select_many(nodes: Array[Node2D]) -> void:
	set_touch_area_selection_armed(false)
	_last_tap_time = 0.0
	_begin_selection_batch()
	_clear_selection()
	for node in nodes:
		if not _is_current_selection_entry(node):
			continue
		_add_to_selection(node)
	_end_selection_batch()


func deselect_all() -> void:
	set_touch_area_selection_armed(false)
	_last_tap_time = 0.0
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
		_refresh_touch_context_diagnostics()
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
		and not unit_command_armed and not touch_area_selection_armed and _active_touch_indices.is_empty() and _mouse_contact_tokens.is_empty() and not _touch_context_open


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


func _has_selected_fighter() -> bool:
	for entry: Variant in selected:
		if _is_current_selection_entry(entry) and entry is UnitBase and entry.player_owner == 0 \
				and not entry is Villager and entry.hp > 0.0 and entry.damage > 0.0 and entry.current_state != UnitBase.State.GARRISONED:
			return true
	return false


## Prefer deliberate hits on people and building facades over discovery rings.
## Only ordinary army touches opt in, never desktop, hold or selection gestures.
func _get_node_at(world_pos: Vector2, use_touch_radius: bool = false, army_tap: bool = false) -> Node2D:
	# When issuing orders, visible enemy ink wins over overlapping friendly
	# discovery rings. Discovery without a selection retains normal hit order.
	if _has_selected_units() and not unit_command_armed:
		var enemy_hit: Node2D = null
		var enemy_distance: float = INF
		var painted_enemy: Node2D = null
		for group: String in ["units", "buildings"]:
			for entry: Node in get_tree().get_nodes_in_group(group):
				if not _is_current_selection_entry(entry) or not _is_enemy(entry):
					continue
				var enemy: Node2D = entry as Node2D
				var direct_hit: bool = _is_touch_on_unit_body(enemy, world_pos) or _is_touch_on_unit_echo(enemy, world_pos) if group == "units" else _is_touch_on_building_facade(enemy, world_pos)
				if direct_hit and _drawn_position(enemy).distance_squared_to(world_pos) < enemy_distance:
					enemy_distance = _drawn_position(enemy).distance_squared_to(world_pos)
					enemy_hit = enemy
				elif army_tap and group == "units" and enemy_hit == null and _is_touch_on_unit_art(enemy, world_pos):
					if painted_enemy == null or _drawn_position(enemy).y > _drawn_position(painted_enemy).y:
						painted_enemy = enemy
			if enemy_hit != null:
				return enemy_hit
		if painted_enemy != null and not _unit_art_covered(painted_enemy, world_pos):
			return painted_enemy
		# Sacred uses a polygon, not a BuildingSprite. Reserve only the small
		# center emblem for marching through a friendly crowd, never the ring.
		if army_tap:
			var site := get_tree().get_first_node_in_group("sacred_sites") as Node2D
			if _is_current_selection_entry(site) and _is_visible_to_local_player(site):
				var icon := site.get_node_or_null("Sprite/Icon") as Polygon2D
				if icon != null and icon.is_visible_in_tree() and Geometry2D.is_point_in_polygon(icon.to_local(world_pos), icon.polygon):
					return site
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


## The unit type a tap on `building` would recruit for the current unit
## selection, or -1. Troops: their most common kind, if the building is a
## military producer that trains it (never the Town Center, and never Scouts:
## a scout or soldier tapping the Town Center selects it instead).
## Workers only (or troops it cannot train): a villager at a producer of them.
func _selection_train_type(building: Variant) -> int:
	if not _is_current_selection_entry(building) or not building is BuildingBase:
		return -1
	var producer := building as BuildingBase
	if producer.player_owner != 0 or producer.state != BuildingBase.State.ACTIVE or producer.trainable_units.is_empty():
		return -1
	var counts: Dictionary = {}
	var has_villager: bool = false
	for entry: Variant in selected:
		if not _is_current_selection_entry(entry) or not entry is UnitBase or (entry as UnitBase).player_owner != 0:
			continue
		var kind: int = (entry as UnitBase).unit_type
		if kind == UnitData.UnitType.VILLAGER:
			has_villager = true
			continue
		if kind == UnitData.UnitType.SCOUT:
			continue
		counts[kind] = int(counts.get(kind, 0)) + 1
	var best: int = -1
	for kind: int in counts:
		if best < 0 or int(counts[kind]) > int(counts[best]) or (int(counts[kind]) == int(counts[best]) and kind < best):
			best = kind
	if best >= 0 and best in producer.trainable_units \
			and producer.building_type != BuildingData.BuildingType.TOWN_CENTER:
		return best
	if has_villager and UnitData.UnitType.VILLAGER in producer.trainable_units:
		return UnitData.UnitType.VILLAGER
	return -1


## True when a selected worker is walking somewhere or has queued waypoints,
## so a held resource becomes the next leg instead of replacing the route.
func _selected_villagers_have_waypoints() -> bool:
	for entry: Variant in selected:
		if _is_current_selection_entry(entry) and entry is Villager and (entry as Villager).player_owner == 0 \
				and ((entry as Villager).current_state == UnitBase.State.MOVING or not (entry as Villager).queued_orders.is_empty()):
			return true
	return false


## True when a selected own unit is walking somewhere or has queued orders,
## so a held enemy becomes the next leg instead of replacing the route.
func _selected_units_have_waypoints() -> bool:
	for entry: Variant in selected:
		if _is_current_selection_entry(entry) and entry is UnitBase and (entry as UnitBase).player_owner == 0 \
				and ((entry as UnitBase).current_state == UnitBase.State.MOVING or not (entry as UnitBase).queued_orders.is_empty()):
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


func _has_selected_wildlife() -> bool:
	return selected.size() == 1 and _is_current_selection_entry(selected[0]) and selected[0] is WildlifeNode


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


## Round 2 D1: holding an own Town Center / Watch Tower offers "Garrison" to
## selected soldiers. A villagers-only hold on a drop-off keeps its one-step
## "Queue drop-off"; the town bell is how villagers take shelter there.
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


func _is_direct_friendly_building_reselection(entry: Variant, screen_pos: Vector2) -> bool:
	if not _is_current_selection_entry(entry) or not entry is BuildingBase:
		return false
	var building := entry as BuildingBase
	if _is_enemy(building) or building.state == BuildingBase.State.DESTROYED:
		return false
	var building_screen_pos: Vector2 = _world_to_screen(building.global_position)
	return (
		building_screen_pos.distance_to(screen_pos) <= maxf(12.0, touch_building_hit_radius_px)
		or _is_touch_on_building_facade(building, _screen_to_world(screen_pos))
	)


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


## A worker's discovery radius alone must not lock out an army's direct
## target on release. Keep actual moving figures under the finger as before.
func _keep_pressed_unit(unit: UnitBase, screen_pos: Vector2, army_tap: bool) -> bool:
	if not _has_selected_units() or _is_enemy(unit):
		return true
	if not army_tap:
		return _is_direct_friendly_unit_reselection(unit, screen_pos)
	var point := _screen_to_world(screen_pos)
	return _is_touch_on_unit_body(unit, point) or _is_touch_on_unit_echo(unit, point) or _is_touch_on_unit_art(unit, point)


func _is_direct_friendly_unit_reselection(entry: Variant, screen_pos: Vector2) -> bool:
	if not _is_current_selection_entry(entry) or not entry is UnitBase:
		return false
	var unit := entry as UnitBase
	if _is_enemy(unit):
		return false
	return (
		_unit_figure_distance(unit, _screen_to_world(screen_pos)) <= _screen_px_to_world_radius(maxf(12.0, touch_unit_hit_radius_px))
		or _is_touch_on_unit_body(unit, _screen_to_world(screen_pos))
		or _is_touch_on_unit_echo(unit, _screen_to_world(screen_pos))
	)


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


## --- Touch context menu ---

func _ensure_touch_context_menu() -> void:
	if _touch_context_menu != null:
		return
	_touch_context_menu = PopupMenu.new()
	_touch_context_menu.name = "TouchContextMenu"
	_touch_context_menu.hide_on_item_selection = true
	_touch_context_menu.add_theme_constant_override("v_separation", 26)
	_touch_context_menu.add_theme_font_size_override("font_size", 18)
	_touch_context_menu.id_pressed.connect(_on_touch_context_pressed)
	_touch_context_menu.popup_hide.connect(_on_touch_context_hidden)
	add_child(_touch_context_menu)


func _open_touch_context(screen_pos: Vector2) -> void:
	_prune_stale_selection()
	_ensure_touch_context_menu()
	var world_pos := _screen_to_world(screen_pos)
	var tapped_node: Node2D = _get_node_at(world_pos, true)
	var resource_node: Node2D = _get_resource_at(world_pos, true)
	var actions := _build_touch_context_actions(tapped_node, resource_node)
	var action_labels: Array[String] = []
	for action: Dictionary in actions:
		action_labels.append(String(action.get("label", "")))
	_playtest_record("selection_context_open", {
		"screen": [screen_pos.x, screen_pos.y],
		"world": [world_pos.x, world_pos.y],
		"actions": action_labels,
		"presentation": "automatic_single_action" if actions.size() <= 1 else "menu",
		"selected_count": selected.size(),
	})
	if actions.size() <= 1:
		_refresh_touch_context_diagnostics(actions, false, screen_pos)
		if actions.size() == 1:
			_context_world_pos = world_pos
			_context_target = tapped_node
			_context_resource = resource_node
			_execute_touch_context_action(actions[0]["id"])
		return

	_touch_context_menu.clear()
	for action in actions:
		_touch_context_menu.add_item(action["label"], action["id"])

	_context_world_pos = world_pos
	_context_target = tapped_node
	_context_resource = resource_node

	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var popup_pos := screen_pos + Vector2(12, 8)
	popup_pos.x = clampf(popup_pos.x, 8.0, maxf(8.0, viewport_size.x - 180.0))
	popup_pos.y = clampf(popup_pos.y, 8.0, maxf(8.0, viewport_size.y - 160.0))

	_touch_context_menu.popup(Rect2i(Vector2i(popup_pos), Vector2i(180, 1)))
	_touch_context_open = true
	_refresh_touch_context_diagnostics(actions, true, popup_pos)
	touch_context_opened.emit()


func _build_touch_context_actions(tapped_node: Node2D, resource_node: Node2D) -> Array[Dictionary]:
	_prune_stale_selection()
	var actions: Array[Dictionary] = []
	var has_selection: bool = selected.size() > 0
	if unit_command_armed and _has_selected_units():
		# Main owns the armed Move/A-Move/Patrol meaning, just as for a short tap.
		# Do not offer Gather/Build labels whose execution would be rerouted there.
		actions.append({"id": TouchContextAction.MOVE, "label": "Command destination"})
		return actions

	if has_selection:
		var selected_producer: bool = selected.size() == 1 and selected[0] is BuildingBase and selected[0].player_owner == 0 and selected[0].can_train()
		var dropoff: bool = _has_selected_villagers() and tapped_node is BuildingBase and not _is_enemy(tapped_node) and tapped_node.is_in_group("dropoff_buildings")
		if (tapped_node == null and resource_node == null and (_has_selected_units() or selected_producer)) or dropoff:
			actions.append({"id": TouchContextAction.QUEUE, "label": "Queue drop-off" if dropoff else ("Queue rally point" if selected_producer else "Queue move")})
			if dropoff and _can_offer_garrison(tapped_node):
				actions.append({"id": TouchContextAction.GARRISON, "label": "Garrison"})
			return actions
		if tapped_node != null and tapped_node.is_in_group("sacred_sites"):
			if _has_selected_units():
				actions.append({"id": TouchContextAction.MOVE, "label": "Move to Sacred Site"})
			else:
				actions.append({"id": TouchContextAction.SELECT, "label": "Inspect Sacred Site"})
			return actions
		if tapped_node != null and _is_enemy(tapped_node):
			actions.append({"id": TouchContextAction.ATTACK, "label": "Attack"})
		if resource_node != null and tapped_node is Villager and not _is_enemy(tapped_node) and _has_selected_villagers():
			actions.append({"id": TouchContextAction.SELECT, "label": "Select worker"})
		if resource_node != null and (_has_selected_villagers() or _has_selected_villager_producer()):
			var gather_label: String = "Rally to gather" if _has_selected_villager_producer() else "Gather"
			actions.append({"id": TouchContextAction.GATHER, "label": gather_label})
		if tapped_node != null and _has_selected_villagers() and _is_under_construction(tapped_node):
			actions.append({"id": TouchContextAction.BUILD, "label": "Repair" if Garrison.needs_repair(tapped_node) else "Build"})
		if _can_offer_garrison(tapped_node):
			actions.append({"id": TouchContextAction.GARRISON, "label": "Garrison"})
		if tapped_node == null and resource_node == null and _has_selected_units():
			actions.append({"id": TouchContextAction.ATTACK_MOVE, "label": "Attack-move"})
			return actions
		if tapped_node == null:
			var ground_action: String = "Move"
			if selected.size() == 1 and selected[0] is BuildingBase:
				var producer := selected[0] as BuildingBase
				if producer.player_owner == 0 and producer.can_train():
					ground_action = "Set rally point"
			actions.append({"id": TouchContextAction.MOVE, "label": ground_action})
		elif not _is_enemy(tapped_node):
			actions.append({"id": TouchContextAction.SELECT, "label": "Select"})
			for entry: Node2D in selected:
				if (entry is UnitBase and not entry.queued_orders.is_empty()) or (entry is BuildingBase and not entry.rally_orders.is_empty()):
					actions.append({"id": TouchContextAction.CANCEL_QUEUE, "label": "Clear queued destinations"})
					break
		return actions

	if tapped_node != null or resource_node != null:
		actions.append({"id": TouchContextAction.SELECT, "label": "Select"})
	else:
		actions.append({"id": TouchContextAction.CLEAR, "label": "Clear Selection"})
	return actions


func _on_touch_context_pressed(action_id: int) -> void:
	_set_touch_context_closed()
	_execute_touch_context_action(action_id)


func _on_touch_context_hidden() -> void:
	_set_touch_context_closed()
	_refresh_touch_context_diagnostics()


func _execute_touch_context_action(action_id: int) -> void:
	_prune_stale_selection()
	var executed_action: String = ""
	match action_id:
		TouchContextAction.CANCEL_QUEUE:
			cancel_queue_command.emit()
			executed_action = "Clear queued destinations"
		TouchContextAction.QUEUE:
			queue_order_command.emit(_context_world_pos, _context_target if is_instance_valid(_context_target) else null)
			executed_action = "Queue destination"
		TouchContextAction.ATTACK:
			if _is_current_selection_entry(_context_target) and _is_enemy(_context_target):
				if _selected_units_have_waypoints():
					# A hold appends: units walking a route attack after it.
					queue_attack_command.emit(_context_target)
					executed_action = "Queue attack"
				else:
					attack_command.emit(_context_target)
					executed_action = "Attack"
		TouchContextAction.GATHER:
			if (
				_context_resource != null
				and (_has_selected_villagers() or _has_selected_villager_producer())
				and _is_resource_target_valid_for_local_player(_context_resource)
			):
				if not _has_selected_villager_producer() and _selected_villagers_have_waypoints():
					# A hold appends: workers walking a route gather after it.
					queue_gather_command.emit(_context_resource)
					executed_action = "Queue gather"
				else:
					gather_command.emit(_context_resource)
					executed_action = "Gather"
		TouchContextAction.BUILD:
			if _is_current_selection_entry(_context_target) and _has_selected_villagers() and _is_under_construction(_context_target):
				build_command.emit(_context_target)
				executed_action = "Build"
		TouchContextAction.GARRISON:
			if _can_offer_garrison(_context_target):
				garrison_command.emit(_context_target)
				executed_action = "Garrison"
		TouchContextAction.ATTACK_MOVE:
			if _has_selected_units():
				attack_move_command.emit(_world_to_tile(_context_world_pos))
				executed_action = "Attack-move"
		TouchContextAction.MOVE:
			if not selected.is_empty():
				var tile_pos := _world_to_tile(_context_world_pos)
				move_command.emit(tile_pos)
				executed_action = "Move"
		TouchContextAction.SELECT:
			if _is_current_selection_entry(_context_target):
				_clear_selection()
				_add_to_selection(_context_target)
				executed_action = "Select"
			elif _is_resource_target_valid_for_local_player(_context_resource):
				_clear_selection()
				_add_to_selection(_context_resource)
				executed_action = "Select"
		TouchContextAction.CLEAR:
			_clear_selection()
			executed_action = "Clear Selection"
	if not executed_action.is_empty():
		_last_touch_context_action = executed_action
		_last_touch_context_action_id = action_id
		_last_touch_context_timestamp_ms = Time.get_ticks_msec()
		_touch_context_execution_count += 1
	_playtest_record("selection_context_action", {
		"action_id": action_id,
		"action": executed_action,
		"outcome": "emitted" if not executed_action.is_empty() else "no_longer_actionable",
		"selected_count": selected.size(),
		"world": [_context_world_pos.x, _context_world_pos.y],
	})
	get_viewport().set_input_as_handled()
	_refresh_touch_context_diagnostics()


func _hide_touch_context() -> void:
	if _touch_context_menu != null and _touch_context_menu.visible:
		_touch_context_menu.hide()
	_set_touch_context_closed()
	_refresh_touch_context_diagnostics()


func _set_touch_context_closed() -> void:
	if not _touch_context_open:
		return
	_touch_context_open = false
	_playtest_record("selection_context_close")
	touch_context_closed.emit()


func close_touch_context() -> void:
	_hide_touch_context()


func is_touch_context_open() -> bool:
	return _touch_context_open


func get_touch_context_rect() -> Rect2:
	if not _touch_context_open or _touch_context_menu == null or not _touch_context_menu.visible:
		return Rect2()
	return Rect2(Vector2(_touch_context_menu.position), Vector2(_touch_context_menu.size))


func _refresh_touch_context_diagnostics(actions: Array[Dictionary] = [], visible_override: bool = false, popup_pos: Vector2 = Vector2.ZERO) -> void:
	if OS.has_feature("production"):
		return
	var labels: PackedStringArray = PackedStringArray()
	var ids: Array[int] = []
	for action in actions:
		labels.append(String(action.get("label", "")))
		ids.append(int(action.get("id", -1)))
	touch_context_diagnostics = {
		"visible": visible_override,
		"actions": labels,
		"action_ids": ids,
		"selection_count": selected.size(),
		"popup_x": popup_pos.x,
		"popup_y": popup_pos.y,
		"last_executed_action": _last_touch_context_action,
		"last_executed_action_id": _last_touch_context_action_id,
		"last_executed_timestamp_ms": _last_touch_context_timestamp_ms,
		"execution_count": _touch_context_execution_count,
	}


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
	var origin: Vector2 = canvas_inv * _hold_gesture_origin
	var finger: Vector2 = canvas_inv * _drag_end
	var scale_px: float = 1.0 / maxf(0.01, get_viewport().get_canvas_transform().get_scale().x)
	var kind: String = hold_gesture_kind(_drag_end)
	var gold := Color(0.95, 0.78, 0.36, 0.95)
	draw_arc(origin, 22.0 * scale_px, 0.0, TAU, 32, gold, 2.5 * scale_px)
	match kind:
		"rally":
			draw_line(origin, finger, Color(0.55, 0.85, 1.0, 0.9), 3.0 * scale_px)
			draw_circle(finger, 6.0 * scale_px, Color(0.55, 0.85, 1.0, 0.9))
		"attack_move":
			var red := Color(0.95, 0.35, 0.3, 0.95)
			draw_line(origin, Vector2(origin.x, finger.y), red, 3.0 * scale_px)
			draw_arc(origin, 30.0 * scale_px, 0.0, TAU, 32, red, 3.0 * scale_px)
		"box":
			var rect := Rect2(origin, finger - origin).abs()
			draw_rect(rect, Color(0.3, 0.7, 1.0, 0.25), true)
			draw_rect(rect, Color(0.3, 0.7, 1.0, 0.8), false, 1.5 * scale_px)
