extends "res://tools/test_recruit_stability.gd"
## Real Main selection cleanup, deaths, HUD refresh and native touch dispatch.
## Spawn a midgame French army without waiting for production.
const HORSE := UnitData.UnitType.CAVALRY
const BOW := UnitData.UnitType.ARCHER
const FOOT := UnitData.UnitType.INFANTRY
var _requests: Array[int] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(844, 390), Vector2i(667, 375)]:
		for scale: float in [1.0, 1.15]:
			_synthetic_notch = false
			await _set_up_match(phone)
			_synthetic_notch = scale > 1.0
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			_profile += " scale %.2f" % scale
			GameManager.increase_population_cap(0, 40)
			_hud.selection_type_requested.connect(func(role: int) -> void: _requests.append(role))
			_selection.attack_move_command.connect(func(_target: Vector2i) -> void: _orders += 1)
			await _frames(5)
			await _check_swapping_ranks()
			await _check_vanishing_roles()
			await _check_full_row()
			await _tear_down_match()
	_finish("army_chip_stability")


func _spawn(role: int, count: int) -> Array[Node2D]:
	var troops: Array[Node2D] = []
	for index: int in count:
		var fighter: UnitBase = _main._spawn_unit(role, 0, _barracks.global_position + Vector2(100 + index * 16, 0))
		fighter.set_process(false)
		troops.append(fighter)
	return troops


func _chip(role: int) -> Button:
	var row: Control = _hud.get("_selection_type_chips")
	return row.get_node_or_null("TypeChip%d" % role) as Button if is_instance_valid(row) else null


func _check_swapping_ranks() -> void:
	_requests.clear()
	var horse := _spawn(HORSE, 6)
	var archers := _spawn(BOW, 5)
	var reserve := _spawn(HORSE, 1)
	_selection.select_many(archers + horse)
	await _frames(5)
	var cavalry := _chip(HORSE)
	var bows := _chip(BOW)
	_expect(cavalry != null and bows != null, "mixed army has both roles")
	if cavalry == null or bows == null:
		return
	var target := cavalry.get_global_rect()
	var other := bows.get_global_rect()
	_expect(target.end.x < other.position.x and cavalry.text == "×6" and bows.text == "×5", "larger contingent first")
	_check_bounds([cavalry, bows])
	var screen := get_viewport().get_final_transform()
	print("CHIP_TARGET ", _profile, " window pixels Cavalry=", screen * target, " Archers=", screen * other)
	await _button(_hud.get("_unit_recruit_button"))
	await _frames(4)
	if _overview.field_recruit_raised:
		_expect(not cavalry.is_visible_in_tree(), "raised Recruit tray owns the strip")
		await _button(_hud.get("_unit_recruit_button"))
	else:
		_check_bounds([cavalry, bows])
	await _frames(4)
	_expect(cavalry.is_visible_in_tree() and target == cavalry.get_global_rect(), "same target after opening or closing Recruit")
	await _touch(target.get_center(), true)
	_expect(cavalry.is_pressed(), "press reached cavalry")
	for remaining: int in [5, 4]:
		horse.pop_back().take_damage(10000)
		await _frames(3)
		_main._on_selection_changed(_selection.selected)
		await _frames(2)
		_expect(_chip(HORSE) == cavalry and _chip(BOW) == bows, "count changes retain button identities")
		_expect(_chip(HORSE).get_global_rect() == target and _chip(BOW).get_global_rect() == other, "tie and rank reversal keep target centers")
		_expect(_chip(HORSE).text == "×%d" % remaining and ("%d Chevalier" % remaining) in _chip(HORSE).accessibility_name, "updated visible and spoken count")
	await _touch(target.get_center(), false)
	_expect(_requests == [HORSE] and _selection.selected == horse, "one release narrows to the surviving cavalry")
	if _requests != [HORSE]:
		return
	_expect(not bows.is_visible_in_tree(), "no ghost neighbor during second-tap window")
	_expect(cavalry.get_global_rect() == target, "grace target moved from %s to %s" % [target, cavalry.get_global_rect()])
	await _tap(target.get_center())
	_expect(_requests == [HORSE, HORSE] and _selection.selected.size() == horse.size() + 1 and reserve.front() in _selection.selected, "second tap includes reserve cavalry")
	_expect(cavalry.text == "×5", "second tap refreshes the map-wide count")
	_selection.select_many(horse + archers)
	await _frames(4)
	_expect(_chip(BOW).get_global_rect().position.x < _chip(HORSE).get_global_rect().position.x, "new selection gets its own initial order")
	await _button(_hud.get("_unit_more_button"))
	_expect(not _chip(BOW).is_visible_in_tree(), "More takes precedence")
	await _button(_hud.get("_unit_more_button"))
	await _frames(3)
	_expect(_chip(BOW).is_visible_in_tree(), "closing More restores role buttons")


func _check_vanishing_roles() -> void:
	_requests.clear()
	var foot := _spawn(FOOT, 2)
	var horse := _spawn(HORSE, 1)
	var archers := _spawn(BOW, 3)
	_selection.select_many(foot + horse + archers)
	await _frames(5)
	_check_bounds([_chip(FOOT), _chip(HORSE), _chip(BOW)])
	var cavalry_rect := _chip(HORSE).get_global_rect()
	var archer_rect := _chip(BOW).get_global_rect()
	var lost := _chip(FOOT).get_global_rect()
	await _touch(lost.get_center(), true)
	_expect(_chip(FOOT).is_pressed(), "press reached infantry before both soldiers died")
	for fighter: UnitBase in foot:
		fighter.take_damage(10000)
	await _frames(2)
	await _touch(lost.get_center(), false)
	_expect(_requests.is_empty() and _selection.selected == horse + archers, "losing the touched role issues no request")
	_expect(_chip(FOOT) == null or not _chip(FOOT).is_visible_in_tree(), "vacated slot has no hit target")
	_expect(_chip(HORSE).get_global_rect() == cavalry_rect and _chip(BOW).get_global_rect() == archer_rect, "survivors keep their own slots")
	await _touch(archer_rect.get_center(), true)
	_expect(_chip(BOW).is_pressed(), "press reached archers before the last cavalry died")
	horse.front().take_damage(10000)
	await _frames(2)
	_expect(_selection.selected == archers, "cleanup keeps exactly the archers before release: %s" % [_selection.selected])
	await _touch(archer_rect.get_center(), false)
	var row: Control = _hud.get("_selection_type_chips")
	_expect(_requests.is_empty(), "automatic uniform selection cannot turn a held tap into map-wide selection: %s" % [_requests])
	_expect(_selection.selected == archers, "release keeps the surviving archers: %s" % [_selection.selected])
	_expect(not is_instance_valid(row) or not row.is_visible_in_tree(), "last remaining role does not retain a grace chip")
	var replacement := _spawn(HORSE, 1)
	_selection.select_many(archers + replacement)
	await _frames(3)
	var point := _chip(BOW).get_global_rect().get_center()
	await _touch(point, true)
	_expect(_chip(BOW).is_pressed(), "press reached the old selection")
	_selection.select_single(replacement.front())
	_selection.select_many(archers + replacement)
	await _frames(3)
	await _touch(point, false)
	_expect(_requests.is_empty() and _selection.selected == archers + replacement, "a stale release cannot act on a replacement selection")
	await _tap(point)
	_expect(_requests == [BOW] and _selection.selected == archers, "rebuilt target takes the next tap once")
	_hud.set("_selection_chip_grace_until", 0)
	await _frames(2)
	row = _hud.get("_selection_type_chips")
	_expect(not is_instance_valid(row) or not row.is_visible_in_tree(), "second-tap window expires")

	# A release can arrive before the first selection cleanup after a death.
	_selection.select_many(archers + replacement)
	await _frames(3)
	point = _chip(BOW).get_global_rect().get_center()
	_requests.clear()
	await _touch(point, true)
	_expect(_chip(BOW).is_pressed(), "press reached archers before same-frame release")
	replacement.front().take_damage(10000)
	_send_touch(point, false)
	Input.flush_buffered_events()
	await _frames(2)
	_expect(_requests.is_empty() and _selection.selected == archers, "same-frame casualty and release cannot request a role")
	_expect(_chip(BOW) == null, "same-frame casualty cannot arm a map-wide second tap")


func _check_full_row() -> void:
	var army: Array[Node2D] = []
	for role: int in UnitData.UNITS:
		army.append_array(_spawn(role, 1))
	_selection.select_many(army)
	await _frames(5)
	var buttons: Array[Button] = []
	for role: int in UnitData.UNITS:
		buttons.append(_chip(role))
	_check_bounds(buttons)


func _check_bounds(chips: Array[Button]) -> void:
	var safe: Rect2 = _hud.get_world_safe_rect()
	var screen_safe := Rect2(Vector2.ZERO, Vector2(get_window().size))
	if _synthetic_notch:
		screen_safe = screen_safe.grow_individual(-44, 0, -44, -18)
	var occupied: Array[Rect2] = _overview.get_visible_bounds()
	occupied.append(_hud.selection_panel.get_global_rect())
	occupied.append(_hud.minimap_bg.get_global_rect())
	for chip: Button in chips:
		var bounds := chip.get_global_rect()
		_expect(chip.is_visible_in_tree() and not chip.disabled and safe.encloses(bounds) and bounds.size.x >= 48 and bounds.size.y >= 48, "safe role target " + str(bounds))
		var screen_bounds := get_viewport().get_final_transform() * bounds
		_expect(screen_safe.encloses(screen_bounds), "window target %s inside %s" % [screen_bounds, screen_safe])
		for obstacle: Rect2 in occupied:
			_expect(not obstacle.intersects(bounds), "%s clear of %s" % [bounds, obstacle])
		occupied.append(bounds)


func _touch(point: Vector2, pressed: bool) -> void:
	_send_touch(point, pressed)
	await _frames(2)


func _send_touch(point: Vector2, pressed: bool) -> void:
	if pressed:
		_contact_id += 1
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.position = get_viewport().get_final_transform() * point
	event.pressed = pressed
	Input.parse_input_event(event)
