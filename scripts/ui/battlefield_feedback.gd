extends Control
## Public objective annotation and two independent, recent owned attack fronts.
## Never changes fog or reads enemies. Ordinary toasts cannot retire these cards.

signal interaction_bounds_changed()

const FRONT_RADIUS: float = 320.0
const FRONT_LIFETIME: float = 20.0
const FRONT_SOUND_COOLDOWN: float = 8.0
const RAID_MARK_INSET := 25.0
const EMPTY_SLOT := {}
var fronts: Array[Dictionary] = []
var _hud: CanvasLayer
var _map: Node2D
var _focus: Callable
var _lane: VBoxContainer
var _buttons: Array[Button] = []
var _held_fronts: Dictionary = {}
var _ping_tweens: Array[Tween] = [null, null]
var _card_keys: Array[String] = ["", ""]
var _site: Node2D
var _last_interaction_bounds: Array[Rect2] = []
var _last_ping_index: int = -1
var _ping_count: int = 0
## Response shortcuts beside the alert cards: id -> {"button": Button, "action": Callable}.
var _responses: Dictionary = {}
var _held_responses: Dictionary = {}
var _orphaned_button_release := false
# A tap already on its way to a departing card must not become a map order.
const RETIRED_TARGET_MSEC := 300
var _retired_targets: Dictionary[Rect2, int] = {}
var _blocked_contacts: Dictionary[int, bool] = {}


func setup(hud: CanvasLayer, map: Node2D, focus: Callable) -> void:
	_hud = hud
	_map = map
	_focus = focus
	interaction_bounds_changed.connect(Callable(hud, "_refresh_dismissal_shield"))
	_site = map.get("sacred_site") as Node2D
	name = "BattlefieldFeedback"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lane = VBoxContainer.new()
	_lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lane.add_theme_constant_override("separation", 4)
	add_child(_lane)
	for index: int in 2:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 48)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_font_override("font", KingdomTheme.FONT_MEDIUM)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var card_style: StyleBoxFlat = KingdomTheme.button_style("secondary", "pressed" if state == "hover_pressed" else state)
			card_style.set_content_margin_all(3.0)
			button.add_theme_stylebox_override(state, card_style)
		button.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
		button.draw.connect(_draw_raid_mark.bind(button))
		button.button_down.connect(_hold_front.bind(index))
		button.gui_input.connect(_check_cancel.bind(index))
		button.pressed.connect(_view_front.bind(index))
		button.button_up.connect(func() -> void: _held_fronts.erase(index))
		_lane.add_child(button)
		_buttons.append(button)
	_refresh()


func report_attack(target_name: String, world_position: Vector2) -> bool:
	var now: float = GameManager.game_time
	for front: Dictionary in fronts:
		if (front["position"] as Vector2).distance_to(world_position) <= FRONT_RADIUS:
			front["position"] = world_position
			front["target"] = target_name
			front["last_hit"] = now
			var sound_due: bool = now - float(front["last_sound"]) >= FRONT_SOUND_COOLDOWN
			if sound_due:
				front["last_sound"] = now
			_refresh()
			return sound_due
	# Retain the two most recently hit distinct locations. A busy front does not
	# throttle a new raid elsewhere, and production never enters this collection.
	if fronts.size() >= 2:
		fronts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["last_hit"]) < float(b["last_hit"]))
		fronts.pop_front()
	# Recency decides which front leaves, never where the survivor sits.
	var slot := 0 if fronts.is_empty() else 1 - int(fronts[0]["slot"])
	_stop_ping(slot)
	fronts.append({"slot": slot, "position": world_position, "target": target_name, "last_hit": now, "last_sound": now})
	_refresh()
	if _front_kind(target_name) == "BATTLE" and not _is_on_screen(world_position):
		_ping_front(slot)
	return true


## The battle around this place is over and its result was told.
func settle_battle(world_position: Vector2) -> void:
	for index: int in range(fronts.size() - 1, -1, -1):
		if _front_kind(str(fronts[index]["target"])) == "BATTLE" and (fronts[index]["position"] as Vector2).distance_to(world_position) <= FRONT_RADIUS:
			fronts.remove_at(index)
	_refresh()


func _process(_delta: float) -> void:
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	if not _retired_targets.is_empty():
		for bounds: Rect2 in _retired_targets.keys():
			if Time.get_ticks_msec() >= _retired_targets[bounds]:
				_retired_targets.erase(bounds)
	for index: int in range(fronts.size() - 1, -1, -1):
		if GameManager.game_time - float(fronts[index]["last_hit"]) > FRONT_LIFETIME:
			fronts.remove_at(index)
	_refresh()
	if PerfProbe.on: PerfProbe.add(&"feedback.process", _pp)
	queue_redraw()


# --- Response shortcuts (supported hook) --------------------------------------
# A stream that can answer an attack with one tap (the town bell) offers a
# button here instead of reaching into the lane. The gold plate stays beside
# row one even as row two appears or expires. Only a standalone action, such as
# recalling sheltered workers, keeps its slot after the last card expires.

const RESPONSE_WIDTH: float = 58.0
const RESPONSE_GAP: float = 4.0
var _response_slot_held: bool = false


func offer_response(id: String, label: String, icon: Texture2D, action: Callable, hint: String = "", standalone: bool = false) -> void:
	if _lane == null or not action.is_valid():
		return
	var entry: Dictionary = _responses.get(id, {})
	var button: Button = entry.get("button") as Button
	if not is_instance_valid(button):
		button = Button.new()
		button.name = "Response_%s" % id.validate_node_name()
		button.custom_minimum_size = Vector2(RESPONSE_WIDTH, 48)
		button.focus_mode = Control.FOCUS_NONE
		button.visible = false
		button.add_theme_font_size_override("font_size", 11)
		button.add_theme_constant_override("line_spacing", -2)
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		button.add_theme_constant_override("icon_max_width", 24)
		button.add_theme_constant_override("h_separation", 0)
		KingdomTheme.apply_primary(button)
		FieldStyle.soften(button, 12)
		for state: String in ["normal", "hover", "pressed"]:
			var style: StyleBox = button.get_theme_stylebox(state).duplicate()
			style.set_content_margin_all(3.0)
			button.add_theme_stylebox_override(state, style)
		for state: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
			button.add_theme_color_override(state, KingdomTheme.INK)
		button.pressed.connect(_on_response_pressed.bind(id))
		button.button_down.connect(func() -> void:
			# The same plate can change from Ring to All clear while held.
			_held_responses[id] = _responses[id]["action"]
			if is_instance_valid(_hud) and _hud.has_signal("world_gesture_cancel_requested"):
				_hud.emit_signal("world_gesture_cancel_requested")
		)
		button.gui_input.connect(func(event: InputEvent) -> void:
			if id in _held_responses and (event is InputEventMouseButton or event is InputEventScreenTouch) and event.canceled:
				_held_responses[id] = Callable()
		)
		button.button_up.connect(func() -> void: _held_responses.erase(id))
		add_child(button)
		entry = {"button": button, "offered": false}
		_responses[id] = entry
	entry["action"] = action
	button.text = label
	button.icon = icon
	button.tooltip_text = hint
	button.accessibility_name = label.replace("\n", " ") if hint.is_empty() else "%s. %s" % [label.replace("\n", " "), hint]
	if not bool(entry.get("offered", false)) or entry.get("standalone", false) != standalone:
		entry["standalone"] = standalone
		entry["offered"] = true
		_refresh()


func withdraw_response(id: String) -> void:
	var entry: Dictionary = _responses.get(id, {})
	if bool(entry.get("offered", false)):
		entry["offered"] = false
		entry.erase("action")
		_refresh()


func has_response(id: String) -> bool:
	var button: Button = (_responses.get(id, {}) as Dictionary).get("button") as Button
	return is_instance_valid(button) and button.visible


func _on_response_pressed(id: String) -> void:
	var entry: Dictionary = _responses.get(id, {})
	var action: Callable = _held_responses.get(id, entry.get("action", Callable()))
	if not action.is_valid() or not has_response(id) or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_held_responses.erase(id)
	withdraw_response(id)
	action.call()


func _input(event: InputEvent) -> void:
	# Hiding a held Button drops Godot's mouse capture, including the mouse
	# event emulated by touch. Retire that release before it reaches the world.
	if _orphaned_button_release and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_orphaned_button_release = false
		if not event.pressed:
			get_viewport().set_input_as_handled()

	if _blocked_contacts.is_empty():
		return
	# Keep an admitted contact through release even if a new control appears
	# under it or the grace period expires while the finger is still down.
	var contact := -1
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		contact = event.index
	elif not (event is InputEventMouseMotion or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if _blocked_contacts.erase(contact) and not event.pressed:
			get_viewport().set_input_as_handled()
	elif _blocked_contacts.has(contact):
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# Retired alerts protect the world. Let live GUI controls (including
	# Recruit + under a narrowing alert) accept a fresh press first.
	if _retired_targets.is_empty() or not event.is_pressed():
		return
	if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
		return
	if _is_retired_target(get_canvas_transform().affine_inverse() * event.position):
		var contact: int = event.index if event is InputEventScreenTouch else -1
		_blocked_contacts[contact] = true
		get_viewport().set_input_as_handled()


func _is_retired_target(point: Vector2) -> bool:
	# Build already owns every outside press through dismissal.
	if not visible or (_hud.has_method("is_build_menu_open") and _hud.call("is_build_menu_open")):
		return false
	for bounds: Rect2 in _last_interaction_bounds:
		if bounds.has_point(point):
			return false
	for bounds: Rect2 in _retired_targets:
		if bounds.has_point(point) and Time.get_ticks_msec() < _retired_targets[bounds]:
			return true
	return false


func _offered_response() -> Button:
	## One response at a time: the first still on offer.
	for entry: Dictionary in _responses.values():
		var button: Button = entry.get("button") as Button
		if fronts.is_empty() and not bool(entry.get("standalone", false)):
			continue
		if is_instance_valid(button) and bool(entry.get("offered", false)):
			return button
	return null


## World positions of raid fronts (workers, traders or buildings hit) whose
## last hit is at most `max_age` game seconds old.
func get_live_raid_positions(max_age: float) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for front: Dictionary in fronts:
		if _front_kind(str(front.get("target", ""))) == "RAID" and GameManager.game_time - float(front.get("last_hit", -100.0)) <= max_age:
			positions.append(front.get("position", Vector2.INF))
	return positions


## Counts what a raid took. Fallen soldiers are told once, with the result of
## their fight (scripts/main/fight_report.gd).
func report_loss(target_name: String, world_position: Vector2) -> void:
	report_attack(target_name, world_position)
	if _front_kind(target_name) == "BATTLE":
		return
	for front: Dictionary in fronts:
		if (front["position"] as Vector2).distance_to(world_position) <= FRONT_RADIUS:
			front["losses"] = int(front.get("losses", 0)) + 1
			front["last_loss"] = target_name
			break
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(_hud) or _lane == null:
		return
	var field: bool = GameManager.current_state == GameManager.GameState.PLAYING
	visible = field
	if _hud.get("deck") != null:
		# The notice row says it. The rings on the ground stay.
		_lane.hide()
		return
	var safe: Rect2 = _hud.call("get_hold_safe_rect")
	var previous_lane := _lane.position
	_lane.position = safe.position + Vector2(8, 0)
	# At Extra Large UI with a notch, only 96px remain above map navigation.
	# Preserve both 48px targets by using the top rail's four-pixel inset.
	var compact: bool = safe.size.y < 280.0
	_lane.add_theme_constant_override("separation", 0 if compact else 4)
	if compact:
		_lane.position.y -= 4.0
	var shown: Array[Dictionary] = fronts.filter(_needs_card)
	var cards: int = shown.size()
	var response: Button = _offered_response()
	# Never grow a card under a thumb reaching for the departing plate.
	_response_slot_held = response != null or (cards > 0 and _response_slot_held)
	var width: float = minf(224.0, safe.size.x * 0.34)
	if _response_slot_held and _hud.has_method("get_response_column_width"):
		width = _hud.call("get_response_column_width", safe.size.x)
		# At 667px / XL only 60 logical pixels remain beside Research.
		# Spend the inset before shrinking a touch target.
		_lane.position.x = maxf(safe.position.x, _lane.position.x + minf(0.0, width - RESPONSE_WIDTH))
		width = maxf(RESPONSE_WIDTH, width)
	else:
		var guidance: Control = _hud.get("_progression_hint_panel") as Control
		if is_instance_valid(guidance) and guidance.is_visible_in_tree():
			width = minf(width, guidance.get_global_rect().position.x - _lane.position.x - 8.0)
		width = maxf(120.0, width)
	var overview: Control = _hud.get("_strategy_overview") as Control
	var panel: Control = overview.get("panel") if is_instance_valid(overview) else null
	if is_instance_valid(panel) and panel.is_visible_in_tree():
		# Workers has Buy wood beside the sheet. Keep its entire tab and the
		# saved groups free, stacking in the left margin on narrow phones.
		var right := panel.get_global_rect().position.x
		_lane.position.x = maxf(safe.position.x, minf(_lane.position.x, right - RESPONSE_WIDTH - RESPONSE_GAP))
		width = minf(width, maxf(RESPONSE_WIDTH, right - _lane.position.x - RESPONSE_GAP))
	var response_position := _lane.position + Vector2(width - RESPONSE_WIDTH, 0.0)
	if _response_slot_held and width < 120.0:
		_lane.position.y += 48.0 if compact else 52.0
	elif _response_slot_held:
		width -= RESPONSE_WIDTH + RESPONSE_GAP
	if previous_lane != _lane.position:
		for held: Dictionary in _held_fronts.values():
			held["canceled"] = true
	for id: String in _responses:
		var entry: Dictionary = _responses[id]
		# Retire every card-bound offer, including ones behind another plate.
		# A later battle must receive a fresh offer from its owner.
		if fronts.is_empty() and entry["offered"] and not entry["standalone"]:
			entry["offered"] = false
			entry.erase("action")
		var plate: Button = entry["button"]
		if is_instance_valid(plate):
			if plate == response and plate.position != response_position and id in _held_responses:
				_held_responses[id] = Callable()
			if plate != response and _held_responses.erase(id):
				_orphaned_button_release = true
			# Disabling also resets BaseButton's held state before reuse.
			plate.disabled = plate != response
			plate.visible = plate == response
	if response != null:
		response.position = response_position
		response.size = response.custom_minimum_size
	# With just row two occupied, align it to the bottom of the two-row
	# lane. Its empty sibling is hidden and takes no input or camera space.
	_lane.size = Vector2(width, 96 if compact else 100)
	_lane.alignment = BoxContainer.ALIGNMENT_END if cards == 1 and shown[0]["slot"] == 1 else BoxContainer.ALIGNMENT_BEGIN
	for index: int in _buttons.size():
		var button: Button = _buttons[index]
		var front := _front_in_slot(index)
		if front not in shown:
			front = EMPTY_SLOT
		if front.is_empty() and button.visible:
			_stop_ping(index)
			if _held_fronts.erase(index):
				_orphaned_button_release = true
		button.visible = not front.is_empty()
		if button.visible:
			var age: int = maxi(0, int(GameManager.game_time - float(front["last_hit"])))
			var losses: int = int(front.get("losses", 0))
			var target: String = str(front["target"])
			# Only measure and reshape on a change, not every frame of combat.
			var key := "%s:%d:%d:%d" % [target, age, losses, floori(width)]
			if _card_keys[index] != key:
				_card_keys[index] = key
				_set_card_copy(button, index, target, age, losses, floori(width))
	_hud.call("set_battlefield_alerts_active", cards > 0 or response != null)
	var bounds: Array[Rect2] = get_visible_bounds()
	if bounds != _last_interaction_bounds:
		if field:
			for old: Rect2 in _last_interaction_bounds:
				if old.has_area() and old not in bounds:
					_retired_targets[old] = Time.get_ticks_msec() + RETIRED_TARGET_MSEC
		_last_interaction_bounds = bounds
		interaction_bounds_changed.emit()


func _set_card_copy(button: Button, index: int, target: String, age: int, losses: int, width: int) -> void:
	var kind: String = _front_kind(target)
	# A warm enamel plate and flame distinguish a fresh home raid from a
	# field battle. Both settle to the same quiet history after "Under fire".
	var raid := kind == "RAID" and age < 3
	if raid:
		_stop_ping(index)
	var normal: StyleBoxFlat = button.get_theme_stylebox("normal")
	normal.bg_color = Color("63362e") if raid else KingdomTheme.INK_PANEL
	normal.border_color = KingdomTheme.GOLD if raid else (KingdomTheme.RUST if age < 3 else KingdomTheme.BORDER)
	var hover: StyleBoxFlat = button.get_theme_stylebox("hover")
	hover.bg_color = Color("784336") if raid else KingdomTheme.INK_LIGHT
	# Narrow plates prioritize the words and keep the same touch footprint.
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var style: StyleBoxFlat = button.get_theme_stylebox(state)
		style.content_margin_left = RAID_MARK_INSET if raid and width >= 120 else 3.0
	var label := "%s %d" % [kind, index + 1]
	var heading := "%s · %s" % [label, target]
	var when := "Under fire" if age < 3 else "%ds ago" % age
	var lost := " · %d lost" % losses if losses > 0 else ""
	var detail := when + lost + " · view"
	button.accessibility_name = "%s. %s%s. Tap to view." % [heading, when, lost]
	button.tooltip_text = "Recent attack on your %s. View location without changing selection." % target
	var available: float = width - button.get_theme_stylebox("normal").get_minimum_size().x
	var font: Font = button.get_theme_font("font")
	var size_px: int = button.get_theme_font_size("font_size")
	# At the management rail, a bell can leave only 94px for both lines.
	if font.get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
		heading = "%s %s" % [label, target]
		if font.get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
			heading = label
	if font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
		detail = when + lost
		if font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
			detail = ("Hit now" if age < 3 else "%ds" % age) + lost
		if font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
			heading = ("Raid" if kind == "RAID" else "Fight") + (" now" if age < 3 else " %ds" % age)
			detail = "%d lost" % losses if losses else "Tap to view"
	button.text = heading + "\n" + detail


func _draw_raid_mark(button: Button) -> void:
	if button.get_theme_stylebox("normal").content_margin_left < RAID_MARK_INSET:
		return
	var flame := Color("ef8956")
	var core := Color("ffdc8b")
	if button.is_pressed():
		flame = Color("87422e")
		core = KingdomTheme.GOLD
	button.draw_colored_polygon(PackedVector2Array([
		Vector2(14, 13), Vector2(19, 20), Vector2(19, 23), Vector2(22, 21),
		Vector2(22, 28), Vector2(19, 33), Vector2(15, 35), Vector2(10, 33),
		Vector2(7, 28), Vector2(8, 21), Vector2(11, 24), Vector2(14, 18),
	]), flame)
	button.draw_colored_polygon(PackedVector2Array([
		Vector2(16, 23), Vector2(19, 29), Vector2(18, 33), Vector2(15, 35),
		Vector2(12, 33), Vector2(11, 29), Vector2(14, 30),
	]), core)


func _front_in_slot(slot: int) -> Dictionary:
	for front: Dictionary in fronts:
		if front["slot"] == slot:
			return front
	return EMPTY_SLOT


## A modal shield can own the contact without forwarding input through the HUD.
## Use the same down location and lifetime check as a native card press.
func capture_front_tap(point: Vector2) -> Callable:
	for index: int in _buttons.size():
		var button := _buttons[index]
		if button.is_visible_in_tree() and button.get_global_rect().has_point(point):
			var held := _capture_front(index)
			return func(release: Vector2) -> bool:
				if not button.is_visible_in_tree() or not button.get_global_rect().has_point(release):
					return false
				return _visit_front(held)
	return Callable()


func _capture_front(index: int) -> Dictionary:
	var front := _front_in_slot(index)
	if front.is_empty():
		return {}
	return {"front": front, "position": front["position"]}


func _hold_front(index: int) -> void:
	_held_fronts[index] = _capture_front(index)
	if _hud.has_signal("world_gesture_cancel_requested"):
		_hud.emit_signal("world_gesture_cancel_requested")


func _check_cancel(event: InputEvent, index: int) -> void:
	# Godot also emits pressed for a canceled emulated mouse release.
	if index in _held_fronts and (event is InputEventMouseButton or event is InputEventScreenTouch) and event.canceled:
		_held_fronts[index]["canceled"] = true


func _view_front(index: int) -> void:
	# A third raid can replace a front under a finger. Preserve the down
	# location; an activation without a pointer uses the current card.
	_visit_front(_held_fronts[index] if index in _held_fronts else _capture_front(index))


func _visit_front(held: Dictionary) -> bool:
	if held.is_empty():
		return false
	var front: Dictionary = held["front"]
	if GameManager.current_state != GameManager.GameState.PLAYING or held.get("canceled", false):
		return false
	if GameManager.game_time - float(front["last_hit"]) > FRONT_LIFETIME:
		return false
	_hud.call("close_secondary_surface")
	_focus.call(held["position"])
	return true


func get_visible_bounds() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for button: Button in _buttons:
		if button.is_visible_in_tree():
			result.append(button.get_global_rect())
	for entry: Dictionary in _responses.values():
		var response: Button = entry.get("button") as Button
		if is_instance_valid(response) and response.is_visible_in_tree():
			result.append(response.get_global_rect())
	return result


func _draw() -> void:
	if not is_instance_valid(_site) or not is_instance_valid(_map) or not visible:
		return
	_draw_shrines()
	# Render a map annotation above fog. Only this known location and its public
	# objective state are used; terrain, units and capture participants stay hidden.
	var center: Vector2 = _site.get_global_transform_with_canvas().origin
	var safe: Rect2 = _hud.call("get_world_safe_rect")
	if not safe.has_point(center):
		return
	var status: Dictionary = _site.call("get_status")
	var owner: int = int(status.get("owner", -1))
	var phase: String = str(status.get("phase", "neutral"))
	var color := KingdomTheme.PARCHMENT
	if owner == 0:
		color = KingdomTheme.TEAL
	elif owner == 1:
		color = KingdomTheme.RUST
	if phase in ["contested", "neutralizing"]:
		color = Color("c6b486")
	var camera: Camera2D = _map.get("camera") as Camera2D
	var radius: float = float(_site.call("get_capture_radius_world")) * camera.zoom.x
	draw_arc(center, radius, 0, TAU, 96, Color(color, 0.5), 2.0, true)
	# The badge locates an unseen public objective. Once its ground is visible,
	# let the units at its center remain readable; the ring and HUD keep status.
	var site_tile: Vector2i = _map.call("world_to_tile", _site.global_position)
	if bool(_map.call("is_tile_visible_to_player", site_tile, 0)):
		return
	draw_circle(center, 23, Color(KingdomTheme.INK, 0.95))
	draw_arc(center, 23, 0, TAU, 32, color, 2.5, true)
	draw_line(center + Vector2(-5, 12), center + Vector2(-5, -13), color, 3, true)
	draw_colored_polygon(PackedVector2Array([center + Vector2(-4,-13),center + Vector2(13,-7),center + Vector2(-4,0)]), color)
	# With the deck the chip beside pause says the rest.
	var title: String = "Sacred Site" if _hud.get("deck") != null else _site_caption(status)
	var font: Font = KingdomTheme.FONT_MEDIUM
	var text_size: Vector2 = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var label_rect := _site_caption_rect(center, safe, text_size + Vector2(12, 8))
	if not safe.encloses(label_rect):
		return
	draw_style_box(KingdomTheme.panel_style(Color(KingdomTheme.INK, 0.95), color, 4), label_rect)
	draw_string(font, label_rect.position + Vector2(6, 17), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


static func _site_caption(status: Dictionary) -> String:
	const SITE := "SACRED SITE · "
	var phase: String = str(status.get("phase", "neutral"))
	var yours: bool = int(status.get("owner", -1)) == 0
	var wake: int = ceili(float(status.get("wake_remaining", 0.0)))
	if wake > 0:
		if phase == "neutral":
			return SITE + "capture for gold"
		return SITE + "victory clock in %d:%02d" % [wake / 60, wake % 60]
	if bool(status.get("draining", false)):
		return SITE + ("your time fading" if yours else "rival’s time fading")
	match phase:
		"capturing":
			var progress: int = floori(float(status.get("capture_progress", 0.0)) * 100.0)
			return SITE + ("You" if yours else "Rival") + " · %d%%" % progress
		"contested", "neutralizing":
			var banked: bool = float(status.get("remaining", 0.0)) < float(status.get("total", 0.0))
			if banked and int(status.get("match_mode", 0)) == SkirmishData.MatchMode.QUICK_CONTROL:
				return SITE + "clock paused"
			return SITE + ("contested" if phase == "contested" else "changing hands")
		"unguarded":
			return SITE + ("bring a fighter" if yours else "rival unguarded")
		"holding":
			if bool(status.get("clock_ticking", false)):
				return SITE + ("defend" if yours else "enter to contest")
			return SITE + ("yours" if yours else "rival holds")
	return SITE + "enter ring"


static func _site_caption_rect(center: Vector2, safe: Rect2, label_size: Vector2) -> Rect2:
	var x := clampf(center.x - label_size.x * 0.5, safe.position.x, maxf(safe.position.x, safe.end.x - label_size.x))
	var y := center.y + 27.0
	if y + label_size.y > safe.end.y:
		y = center.y - 27.0 - label_size.y
	return Rect2(Vector2(x, y), label_size)


## Soldiers being hit is a battle you chose; workers, traders and buildings
## being hit is a raid on you. The word tells which without reading further.
static func _front_kind(target_name: String) -> String:
	if target_name in ["Villager", "Trader"]:
		return "RAID"
	for stats: Dictionary in BuildingData.BUILDINGS.values():
		if str(stats.get("name", "")) == target_name:
			return "RAID"
	return "BATTLE"


## A battle you are watching needs no card. A raid keeps its card, and with it
## the place of the town bell.
func _needs_card(front: Dictionary) -> bool:
	return _front_kind(str(front["target"])) == "RAID" or not _is_on_screen(front["position"])


func _is_on_screen(world_position: Vector2) -> bool:
	var screen: Vector2 = get_viewport().get_canvas_transform() * world_position
	return get_viewport().get_visible_rect().grow(-24.0).has_point(screen)


func _stop_ping(slot: int) -> void:
	if _ping_tweens[slot] != null:
		if _ping_tweens[slot].is_valid():
			_ping_tweens[slot].kill()
		_ping_tweens[slot] = null
		_buttons[slot].scale = Vector2.ONE


## A fight you are not looking at must still be noticed: the card swells twice
## and the phone gives one short buzz where the browser allows it.
func _ping_front(index: int) -> void:
	_last_ping_index = index
	_ping_count += 1
	if index < 0 or index >= _buttons.size():
		return
	var button: Button = _buttons[index]
	button.pivot_offset = button.size * 0.5
	var tween: Tween = button.create_tween()
	_ping_tweens[index] = tween
	for pulse: int in 2:
		tween.tween_property(button, "scale", Vector2(1.08, 1.08), 0.12)
		tween.tween_property(button, "scale", Vector2.ONE, 0.16)
	if OS.has_feature("mobile") or OS.has_feature("web"):
		Input.vibrate_handheld(80)


## Shrines are public map features: a ring in their owner's colour and, while
## their ground is unseen, a small badge saying what holding one is worth.
func _draw_shrines() -> void:
	var shrines: Variant = _map.get("shrines")
	if not shrines is Array:
		return
	var safe: Rect2 = _hud.call("get_world_safe_rect")
	var camera: Camera2D = _map.get("camera") as Camera2D
	for shrine: Node2D in shrines:
		if not is_instance_valid(shrine):
			continue
		var center: Vector2 = shrine.get_global_transform_with_canvas().origin
		if not safe.has_point(center):
			continue
		var owner: int = int(shrine.get("owning_player"))
		var color: Color = KingdomTheme.TEAL if owner == 0 else (KingdomTheme.RUST if owner == 1 else KingdomTheme.PARCHMENT)
		var radius: float = float(shrine.call("get_capture_radius_world")) * camera.zoom.x
		draw_arc(center, radius, 0, TAU, 64, Color(color, 0.55), 2.0, true)
		if bool(_map.call("is_tile_visible_to_player", _map.call("world_to_tile", shrine.global_position), 0)):
			continue
		draw_circle(center, 15, Color(KingdomTheme.INK, 0.95))
		draw_arc(center, 15, 0, TAU, 24, color, 2.0, true)
		draw_circle(center, 5, color)
		var title: String = "SHRINE · +%d gold" % roundi(float(shrine.get("gold_per_second")))
		if owner == 0:
			title = "YOUR SHRINE"
		elif owner == 1:
			title = "RIVAL SHRINE"
		var font: Font = KingdomTheme.FONT_MEDIUM
		var text_size: Vector2 = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
		var label_rect := Rect2(center + Vector2(-text_size.x * 0.5 - 5, 18), text_size + Vector2(10, 6))
		draw_style_box(KingdomTheme.panel_style(Color(KingdomTheme.INK, 0.9), color, 4), label_rect)
		draw_string(font, label_rect.position + Vector2(5, 14), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
