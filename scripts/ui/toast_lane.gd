class_name ToastLane
extends VBoxContainer
## One-line HUD messages in one consistent, unobstructed place: the right-hand
## column just under the top rail (below the guidance card while that shows),
## clear of the field centre where the camera frames the selection. It never
## shares the alert column on the left (RAID cards, Undo, the bell shortcut),
## the command dock or the minimap.
##
## One advisory channel: a single pill shows at a time. A new message of equal
## or higher priority replaces it at once; a less important one waits for the
## slot (only the latest such message is kept, briefly). Repeating a visible
## message only restarts its timer.
##
## Contextual hints (offers with a `keep_while`, or pushed with `hint = true`)
## wait behind the guided step, feedback and alerts. They show only
## while the lane is empty and not held (the HUD holds it while the guidance
## card shows), and otherwise wait for as long as they still apply. A plain tip
## that has appeared once is not brought back after being pushed aside.
## Once a tappable hint is fully visible, routine feedback waits briefly so
## the player has time to read it and reach the target. Urgent alerts still win.
## While the player watches a fight (`hold_for_fight`) every hint waits, except
## one pushed with `in_fight`. That wait does not count against its lifetime.
##
## Children are PanelContainers whose first child is the message Label.

enum Priority { LOW, NORMAL, HIGH }

const MAX_VISIBLE: int = 1
const MAX_WIDTH: float = 340.0
## A plain contextual hint waits this long for the channel before it is dropped.
const HINT_WAIT_MSEC: int = 20000
## An untappable message stays at least this long before newer, less
## important feedback may take its slot.
const MIN_READ_MSEC: int = 1500
const PENDING_LIFETIME_MSEC: int = 5000
const FADE_SECONDS: float = 0.4
const ACTION_HEIGHT: float = 48.0
const ACTION_READ_SECONDS: float = 6.0
const RETIRED_TARGET_MSEC: int = 300
const FONT_SIZE: int = 13
const KEEP_CHECK_SECONDS: float = 0.5
const KEEP_MAX_SECONDS: float = 90.0

var _pending: Array[Dictionary] = []
## Contextual hints waiting for the channel, oldest first.
var _waiting_hints: Array[Dictionary] = []
var _hints_held: bool = false
## When the fight on the screen began to hold hints back, or -1.
var _fight_since: int = -1
var _lane_width: float = MAX_WIDTH
var _retired_targets: Dictionary[Rect2, int] = {}


func _init() -> void:
	name = "ToastLane"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", 4)


## `priority` < 0 infers it: tappable or long-lived messages are HIGH.
## I2: `keep_while` (optional): once `duration` has passed the pill stays for as
## long as it returns true (checked every KEEP_CHECK_SECONDS, at most
## KEEP_MAX_SECONDS in all), so an offer that still applies does not vanish
## before a slow thumb reaches it.
## `hint` (or a valid `keep_while`) marks a contextual hint: see the class note.
## Providing `tap_started` reserves the contact on press and runs `action` only
## on a matching, uncanceled release inside the pill. Other offers act on press.
func push(text: String, color: Color = Color.WHITE, duration: float = 3.5, action: Callable = Callable(), priority: int = -1, keep_while: Callable = Callable(), hint: bool = false, tap_started: Callable = Callable(), in_fight: bool = false) -> void:
	if text.is_empty():
		return
	if priority < 0:
		priority = Priority.HIGH if action.is_valid() or duration > 3.75 else Priority.NORMAL
	var entry: Dictionary = {"text": text, "color": color, "duration": maxf(0.05, duration), "action": action, "priority": priority, "queued_msec": Time.get_ticks_msec(), "keep_while": keep_while, "hint": hint or keep_while.is_valid(), "tap_started": tap_started, "in_fight": in_fight}
	for pill: PanelContainer in _live_pills():
		if str(pill.get_meta("toast_text", "")) == text:
			_restart(pill, entry)
			return
	for waiting: Dictionary in _pending:
		if str(waiting.text) == text:
			return
	var live: Array[PanelContainer] = _live_pills()
	if bool(entry.hint):
		for index: int in range(_waiting_hints.size() - 1, -1, -1):
			if str(_waiting_hints[index].text) == text:
				_waiting_hints.remove_at(index)
		if _is_held(entry) or not live.is_empty():
			_waiting_hints.append(entry)
			return
		_show(entry)
		return
	if live.size() < MAX_VISIBLE:
		_show(entry)
		return
	var victim: PanelContainer = _victim_for(live, priority)
	if victim != null:
		_park_hint(victim)
		_retire(victim)
		_show(entry)
		return
	if priority == Priority.LOW:
		return
	# Less important than everything showing: keep only the newest such message.
	_pending.clear()
	_pending.append(entry)


func clear() -> void:
	_pending.clear()
	_waiting_hints.clear()
	for pill: PanelContainer in _live_pills():
		_retire(pill)


func dismiss(text: String) -> void:
	for index: int in range(_pending.size() - 1, -1, -1):
		if str(_pending[index].text) == text:
			_pending.remove_at(index)
	for index: int in range(_waiting_hints.size() - 1, -1, -1):
		if str(_waiting_hints[index].text) == text:
			_waiting_hints.remove_at(index)
	for pill: PanelContainer in _live_pills():
		if str(pill.get_meta("toast_text", "")) == text:
			_expire(pill)


## Refresh an existing message without restarting its lifetime, changing its
## priority or reviving it after expiry. A higher-priority alert may be ahead.
func update_text(previous: String, text: String) -> bool:
	for entry: Dictionary in _pending:
		if entry.text == previous:
			entry.text = text
			return true
	for pill: PanelContainer in _live_pills():
		if pill.get_meta("toast_text") == previous:
			var entry: Dictionary = pill.get_meta("toast_entry")
			entry.text = text
			pill.set_meta("toast_text", text)
			(pill.get_child(0) as Label).text = text
			_fit(pill)
			return true
	return false


## A visible offer that just resolved can briefly become a camera shortcut.
## Keep its hit area and input ownership, but never revive a hidden, parked
## or answered offer. The replacement has no keep-alive or second turn.
func finish_offer(previous: String, text: String, action: Callable, duration: float) -> bool:
	if not is_visible_in_tree() or not action.is_valid():
		return false
	for pill: PanelContainer in _live_pills():
		if pill.get_meta("toast_text") != previous or bool(pill.get_meta("toast_answered", false)):
			continue
		var entry: Dictionary = pill.get_meta("toast_entry")
		if not entry.keep_while.is_valid() or not entry.action.is_valid() or entry.tap_started.is_valid():
			return false
		pill.custom_minimum_size = pill.size
		entry.action = action
		entry.keep_while = Callable()
		pill.set_meta("toast_keep_while", Callable())
		update_text(previous, text)
		pill.modulate.a = 1.0
		pill.set_meta("toast_reading", true)
		_finish_offer_at(pill, Time.get_ticks_msec() + ceili(duration * 1000.0))
		return true
	return false


## An unscaled tween can inherit the entire frame in which it was created,
## including time spent loading before the shortcut appeared. Recheck the
## original wall-clock deadline before yielding the target to the field.
func _finish_offer_at(pill: PanelContainer, deadline: int) -> void:
	var remaining := deadline - Time.get_ticks_msec()
	if remaining > 0:
		var tween := _new_tween(pill)
		tween.tween_interval(float(remaining) / 1000.0)
		tween.tween_callback(_finish_offer_at.bind(pill, deadline))
		return
	_end_reading(pill)
	_hold_or_fade(pill)


func visible_count() -> int:
	return _live_pills().size()


## The HUD holds contextual hints while a higher channel (the guided step)
## shows. A hint already on screen steps back and waits; release lets the
## next one that still applies through.
func set_hints_held(held: bool) -> void:
	if held == _hints_held:
		return
	_hints_held = held
	if held:
		for pill: PanelContainer in _live_pills():
			if bool(pill.get_meta("toast_hint", false)):
				_park_hint(pill)
				_retire(pill)
	else:
		_promote()


func are_hints_held() -> bool:
	return _hints_held or _fight_since >= 0


func hold_for_fight(held: bool) -> void:
	var now: int = Time.get_ticks_msec()
	if held == (_fight_since >= 0):
		return
	if held:
		_fight_since = now
		for pill: PanelContainer in _live_pills():
			if bool(pill.get_meta("toast_hint", false)) and not bool((pill.get_meta("toast_entry") as Dictionary).in_fight):
				# A tip nobody had time to read gets its turn after the fight.
				_park_hint(pill, now - int(pill.get_meta("toast_shown_msec")) < MIN_READ_MSEC)
				_retire(pill)
		return
	for entry: Dictionary in _waiting_hints:
		entry.queued_msec += now - maxi(_fight_since, int(entry.queued_msec))
	_fight_since = -1
	_promote()


func _is_held(entry: Dictionary) -> bool:
	return _hints_held or (_fight_since >= 0 and not bool(entry.in_fight))


## Whether a contextual hint with this text is waiting for the channel.
func is_hint_waiting(text: String) -> bool:
	for entry: Dictionary in _waiting_hints:
		if str(entry.text) == text:
			return true
	return false


## The single advisory on screen (empty when none), for tests and diagnostics.
func current_text() -> String:
	var live: Array[PanelContainer] = _live_pills()
	return str(live[0].get_meta("toast_text", "")) if not live.is_empty() else ""


## Place the lane. `left_limit` is the right edge of the alert column,
## `guidance` the guidance card's rectangle (no area when hidden). Coordinates
## are the HUD root's.
func place(safe: Rect2, top: float, left_limit: float, guidance: Rect2) -> void:
	var right_limit: float = safe.end.x - 8.0
	# Right-aligned with the guidance card: every advisory reads from the same
	# corner, and the field centre (where the camera frames the selection)
	# stays clear. Narrow screens give up width before crossing the alerts.
	var width: float = minf(MAX_WIDTH, safe.size.x - 16.0)
	if right_limit - width < left_limit:
		width = maxf(minf(width, 200.0), right_limit - left_limit)
	var left: float = clampf(right_limit - width, safe.position.x + 8.0, maxf(safe.position.x + 8.0, right_limit - width))
	var lane_top: float = top
	if guidance.has_area() and guidance.intersects(Rect2(left, top, width, ACTION_HEIGHT + 4.0)):
		lane_top = guidance.end.y + 6.0
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(left, lane_top)
	size = Vector2(width, 0.0)
	if not is_equal_approx(width, _lane_width):
		_lane_width = width
		for pill: PanelContainer in _live_pills():
			_fit(pill)


func _live_pills() -> Array[PanelContainer]:
	var pills: Array[PanelContainer] = []
	for child: Node in get_children():
		if child is PanelContainer and not child.is_queued_for_deletion() and not bool(child.get_meta("toast_retired", false)):
			pills.append(child as PanelContainer)
	return pills


func _victim_for(live: Array[PanelContainer], priority: int) -> PanelContainer:
	## The oldest of the least important pills, if the newcomer matters as much.
	var victim: PanelContainer = null
	for pill: PanelContainer in live:
		if victim == null or _rank(pill) < _rank(victim):
			victim = pill
	if victim != null and _rank(victim) <= priority:
		return victim
	# With a single slot, a message that answers the player's latest action
	# also wins over an older plain (untappable) one already read for a moment.
	if victim != null and not bool(victim.get_meta("toast_tappable", false)) \
			and Time.get_ticks_msec() - int(victim.get_meta("toast_shown_msec", 0)) >= MIN_READ_MSEC:
		return victim
	return null


func _rank(pill: PanelContainer) -> int:
	if bool(pill.get_meta("toast_hint", false)):
		if not bool(pill.get_meta("toast_reading", false)) or bool(pill.get_meta("toast_answered", false)):
			return -1
	return int(pill.get_meta("toast_priority", 0))


func _completed_tap(panel: PanelContainer, event: InputEvent, started: Callable) -> bool:
	panel.accept_event()
	if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return false
	var contact: int = event.index if event is InputEventScreenTouch else -1
	if event.pressed and not event.canceled:
		if not panel.has_meta("toast_contact"):
			panel.set_meta("toast_contact", contact)
			started.call()
		return false
	if int(panel.get_meta("toast_contact", -2)) != contact:
		return false
	panel.remove_meta("toast_contact")
	return not event.canceled and Rect2(Vector2.ZERO, panel.size).has_point(event.position)


func _show(entry: Dictionary) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var action: Callable = entry.action
	var tap_started: Callable = entry.tap_started
	if action.is_valid():
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.custom_minimum_size.y = ACTION_HEIGHT
		panel.gui_input.connect(func(event: InputEvent) -> void:
			# Godot may deliver the same contact again as an emulated pointer.
			if event.device == InputEvent.DEVICE_ID_EMULATION:
				panel.accept_event()
				return
			var activate: bool = (event is InputEventScreenTouch and event.pressed and not event.canceled) or (
				event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.canceled
			)
			if tap_started.is_valid():
				activate = _completed_tap(panel, event, tap_started)
			if activate:
				panel.accept_event()
				if bool(panel.get_meta("toast_answered", false)):
					return
				# H: a tapped offer has been answered: it fades and leaves once
				# the finger has lifted (the pill keeps owning that release so it
				# cannot fall through to the map as a ground tap).
				panel.set_meta("toast_answered", true)
				panel.modulate.a = 0.45
				# The action may replace and free this pill before the timer fires.
				var answered: WeakRef = weakref(panel)
				get_tree().create_timer(0.35, true, false, true).timeout.connect(func() -> void:
					var pill := answered.get_ref() as PanelContainer
					if pill != null and pill.get_parent() == self:
						_expire(pill))
				# A resolved offer can change its action in place.
				var current: Callable = entry.action
				if current.is_valid():
					current.call()
			elif (event is InputEventScreenTouch or event is InputEventMouseButton) and not event.pressed:
				panel.accept_event()
		)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(KingdomTheme.INK, 0.94)
	style.border_color = entry.color
	style.border_width_left = 3
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.set_corner_radius_all(8)
	style.shadow_color = Color(0.04, 0.08, 0.07, 0.25)
	style.shadow_size = 2
	style.shadow_offset = Vector2(0, 1)
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = entry.text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	label.clip_text = false
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	label.add_theme_font_override("font", KingdomTheme.FONT_BODY)
	label.add_theme_constant_override("line_spacing", 0)
	label.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	panel.set_meta("toast_text", entry.text)
	panel.set_meta("toast_priority", int(entry.priority))
	panel.set_meta("toast_shown_msec", Time.get_ticks_msec())
	panel.set_meta("toast_shown_frame", Engine.get_process_frames())
	panel.set_meta("toast_tappable", action.is_valid())
	panel.set_meta("toast_keep_while", entry.get("keep_while", Callable()))
	panel.set_meta("toast_hint", bool(entry.get("hint", false)))
	panel.set_meta("toast_entry", entry)
	add_child(panel)
	# H: tappable offers sit above plain messages, so an expiring note never
	# slides an offer up from under the finger that is about to tap it.
	if action.is_valid():
		var slot: int = 0
		for child: Node in get_children():
			if child != panel and bool(child.get_meta("toast_tappable", false)) and not bool(child.get_meta("toast_retired", false)):
				slot = maxi(slot, child.get_index() + 1)
		move_child(panel, mini(slot, get_child_count() - 1))
	_fit(panel)
	if not GameManager.reduced_motion:
		panel.modulate.a = 0.0
	_schedule(panel, float(entry.duration), not GameManager.reduced_motion)


func _restart(pill: PanelContainer, entry: Dictionary) -> void:
	pill.set_meta("toast_priority", maxi(int(pill.get_meta("toast_priority", 0)), int(entry.priority)))
	var keep: Callable = entry.get("keep_while", Callable())
	if keep.is_valid():
		pill.set_meta("toast_keep_while", keep)
	_schedule(pill, float(entry.duration), false)


func _new_tween(pill: PanelContainer) -> Tween:
	var previous: Variant = pill.get_meta("toast_tween") if pill.has_meta("toast_tween") else null
	if previous is Tween and (previous as Tween).is_valid():
		(previous as Tween).kill()
	var tween := pill.create_tween().set_ignore_time_scale(bool(pill.get_meta("toast_tappable")))
	pill.set_meta("toast_tween", tween)
	return tween


func _schedule(pill: PanelContainer, duration: float, fade_in: bool) -> void:
	var tappable: bool = pill.get_meta("toast_tappable")
	var tween := _new_tween(pill)
	if fade_in:
		tween.tween_property(pill, "modulate:a", 1.0, 0.12)
	else:
		pill.modulate.a = 1.0
	if tappable and bool(pill.get_meta("toast_hint")):
		# Same-frame feedback still wins before the offer has appeared.
		var reading := minf(duration, ACTION_READ_SECONDS)
		tween.tween_callback(pill.set_meta.bind("toast_reading", true))
		tween.tween_interval(reading)
		tween.tween_callback(_end_reading.bind(pill))
		duration -= reading
	tween.tween_interval(duration)
	tween.tween_callback(_hold_or_fade.bind(pill))


func _end_reading(pill: PanelContainer) -> void:
	pill.remove_meta("toast_reading")
	if _pending.is_empty():
		return
	if Time.get_ticks_msec() - int(_pending[0].queued_msec) > PENDING_LIFETIME_MSEC:
		_pending.clear()
		return
	_park_hint(pill)
	_expire(pill)


## I2: a pill whose `keep_while` still holds waits on; otherwise it fades out.
func _hold_or_fade(pill: PanelContainer) -> void:
	if not is_instance_valid(pill) or bool(pill.get_meta("toast_retired", false)):
		return
	var keep: Variant = pill.get_meta("toast_keep_while", Callable())
	var age: float = float(Time.get_ticks_msec() - int(pill.get_meta("toast_shown_msec", 0))) / 1000.0
	var tween: Tween = pill.create_tween().set_ignore_time_scale(bool(pill.get_meta("toast_tappable")))
	if keep is Callable and (keep as Callable).is_valid() and age < KEEP_MAX_SECONDS and bool((keep as Callable).call()):
		tween.tween_interval(KEEP_CHECK_SECONDS)
		tween.tween_callback(_hold_or_fade.bind(pill))
	else:
		tween.tween_property(pill, "modulate:a", 0.0, FADE_SECONDS)
		tween.tween_callback(_expire.bind(pill))
	pill.set_meta("toast_tween", tween)


## I2: whether a pill with this text is showing (tests, offers).
func is_showing(text: String) -> bool:
	for pill: PanelContainer in _live_pills():
		if str(pill.get_meta("toast_text", "")) == text:
			return true
	return false


func _expire(pill: PanelContainer) -> void:
	_retire(pill)
	var now: int = Time.get_ticks_msec()
	while not _pending.is_empty() and _live_pills().size() < MAX_VISIBLE:
		var entry: Dictionary = _pending.pop_front()
		if now - int(entry.queued_msec) <= PENDING_LIFETIME_MSEC:
			_show(entry)
	_promote()


## An offer (a hint with a `keep_while`) pushed aside by feedback (or the
## guided step) waits to come back if it still applies; a tapped or expired one
## does not. A plain tip has had its turn once it appeared: it never returns,
## so each tip shows at most once.
func _park_hint(pill: PanelContainer, unread: bool = false) -> void:
	if not bool(pill.get_meta("toast_hint", false)) or bool(pill.get_meta("toast_answered", false)):
		return
	var keep: Variant = pill.get_meta("toast_keep_while", Callable())
	if not unread and not (keep is Callable and (keep as Callable).is_valid()):
		return
	var entry: Dictionary = (pill.get_meta("toast_entry", {}) as Dictionary).duplicate()
	if entry.is_empty():
		return
	entry["queued_msec"] = Time.get_ticks_msec()
	for waiting: Dictionary in _waiting_hints:
		if str(waiting.text) == str(entry.text):
			return
	_waiting_hints.append(entry)


func _hint_still_applies(entry: Dictionary, now: int) -> bool:
	var keep: Callable = entry.get("keep_while", Callable())
	if keep.is_valid():
		return now - int(entry.queued_msec) <= int(KEEP_MAX_SECONDS * 1000.0) and bool(keep.call())
	return now - int(entry.queued_msec) <= HINT_WAIT_MSEC


## Show the most important waiting hint that still applies, if the channel is free.
func _promote() -> void:
	if _hints_held or not _live_pills().is_empty() or not is_inside_tree():
		return
	var now: int = Time.get_ticks_msec()
	var best: int = -1
	for index: int in range(_waiting_hints.size() - 1, -1, -1):
		if not _is_held(_waiting_hints[index]) and not _hint_still_applies(_waiting_hints[index], now):
			_waiting_hints.remove_at(index)
	for index: int in _waiting_hints.size():
		if _is_held(_waiting_hints[index]):
			continue
		if best < 0 or int(_waiting_hints[index].priority) > int(_waiting_hints[best].priority):
			best = index
	if best >= 0:
		var entry: Dictionary = _waiting_hints[best]
		_waiting_hints.remove_at(best)
		_show(entry)


func _retire(pill: PanelContainer) -> void:
	if not is_instance_valid(pill) or pill.is_queued_for_deletion():
		return
	if pill.is_visible_in_tree() and bool(pill.get_meta("toast_tappable")) \
			and Engine.get_process_frames() > int(pill.get_meta("toast_shown_frame")):
		var bounds := pill.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, pill.size)
		_prune_targets()
		_retired_targets[bounds] = Time.get_ticks_msec() + RETIRED_TARGET_MSEC
	# Stay in the tree until any input dispatch has unwound, out of the layout.
	pill.set_meta("toast_retired", true)
	pill.visible = false
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.name = "RetiredToast_%d" % pill.get_instance_id()
	pill.queue_free()
	# The slot is free once this unwinds (a replacement may already be in it).
	_promote.call_deferred()


func _prune_targets() -> void:
	var now := Time.get_ticks_msec()
	for bounds: Rect2 in _retired_targets.keys():
		if now >= _retired_targets[bounds]:
			_retired_targets.erase(bounds)


func _unhandled_input(event: InputEvent) -> void:
	# After GUI routing, live controls have already had first refusal. Both
	# selection and camera require a world press to own a drag or release.
	if _retired_targets.is_empty() or not is_visible_in_tree():
		return
	if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return
	if not event.pressed:
		return
	_prune_targets()
	for bounds: Rect2 in _retired_targets:
		if bounds.has_point(event.position):
			get_viewport().set_input_as_handled()
			return


func _fit(pill: PanelContainer) -> void:
	## Short messages hug their words; long ones wrap at the lane width.
	var label := pill.get_child(0) as Label
	var style: StyleBox = pill.get_theme_stylebox("panel")
	var inner: float = maxf(40.0, _lane_width - style.get_minimum_size().x)
	var font: Font = label.get_theme_font("font")
	var natural: float = font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	if natural <= inner and not label.text.contains("\n"):
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.custom_minimum_size = Vector2.ZERO
	else:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var wrapped: Vector2 = font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, inner, FONT_SIZE, -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)
		label.custom_minimum_size = Vector2(inner, ceilf(wrapped.y))
