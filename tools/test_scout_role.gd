extends "res://tools/test_attack_drag.gd"
## Real Town Center purchases and touchscreen orders. Advance only training
## time to check the second Scout and the first armed unit in the same match.

var _done: Array[String] = []


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		await _scout_journey()
		await _tear_down_match()
	_expect(_done == ["667x375", "844x390"], "both profiles finished")
	_finish("scout_role")


func _scout_journey() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var first: UnitBase = _main.get("_player_units")[0].back()
	_expect(first.unit_type == UnitData.UnitType.SCOUT, "opening Scout")
	_selection.select_single(town)
	await _frames(6)
	var tile: Button = _hud.get("_train_buttons_container").get_node("TrainButton_%d" % UnitData.UnitType.SCOUT)
	var price := int(UnitData.get_unit_cost(UnitData.UnitType.SCOUT, 0).food)
	var bank := ResourceManager.get_resource(0, "food")
	var queue := town.get_production_queue() as ProductionQueue
	var room := int(GameManager.players[0].population_cap) - GameManager.get_committed_population(0)
	_expect(room >= 2 and room * price <= bank, "starting food covers the available housing")
	_check_tile(tile, 0, price, false)
	await _capture("scout-ready")
	for paid: int in range(1, room + 1):
		await _button(tile)
		_expect(queue.get_queue_size() == paid and ResourceManager.get_resource(0, "food") == bank - paid * price, "one paid Scout per tap")
		_check_tile(tile, paid, price, paid == room)
		if paid == 2:
			await _capture("scout-queued")
	await _capture("scout-blocked")
	queue.advance(queue.current_train_time)
	queue.cancel_all()
	var second: UnitBase = _main.get("_player_units")[0].back()
	second.set_process(false)
	_expect(second != first and second.unit_type == UnitData.UnitType.SCOUT, "paid Scout trained")
	_expect(ResourceManager.get_resource(0, "food") == bank - price, "refunded waiting Scouts only")
	_main.call("_on_train_unit_requested", _barracks, UnitData.UnitType.INFANTRY)
	var fighters := _barracks.get_production_queue() as ProductionQueue
	fighters.advance(fighters.current_train_time)
	var warrior: UnitBase = _main.get("_player_units")[0].back()
	warrior.set_process(false)
	_expect(warrior.unit_type == UnitData.UnitType.INFANTRY, "paid Warrior trained")
	await _scout_orders([first], "scout-single")
	await _scout_orders([first, second], "scout-group")
	for units: Array in [[first, warrior], [warrior]]:
		var chosen: Array[Node2D] = []
		chosen.assign(units)
		_selection.select_many(chosen)
		await _button(_hud.get("_unit_more_button"))
		var hint: Label = _hud.find_child("ScoutOrdersHint", true, false)
		_expect(not is_instance_valid(hint) or not hint.is_visible_in_tree(), "no Scout-only guidance on armed selections")
		_expect(_hud.get("_unit_stance_button").is_visible_in_tree(), "stance returns for armed units")
		var orders: String = _hud.get("_more_hold").get_info().body
		_expect("Attack-move" in orders and "Stance" in orders, "combat guidance returns for armed selections")
		if chosen.size() == 1:
			_expect("Stance: " in orders and "Range 1 tile" in orders, "Warrior keeps combat stats")
		else:
			_expect("Scout ×1" in orders and "Warrior ×1" in orders, "mixed inspection shows both roles")
		await _button(_hud.get("_unit_attack_move_button"))
		_expect(_main.get("_attack_move_command_armed"), "armed groups retain attack-move")
		_main.call("_clear_armed_unit_commands")
	_done.append(_profile)


func _check_tile(tile: Button, count: int, price: int, blocked: bool) -> void:
	var badge: Label = tile.get_node("CommandIconBadge")
	var portrait: TextureRect = tile.get_node("TilePortrait")
	var role := tile.get_node_or_null("TileName") as Label
	var costs: Control = tile.get_node("TileCosts")
	_expect(portrait.is_visible_in_tree() and portrait.texture != null and portrait.size.y >= 20.0, "rider remains recognizable")
	# One paid unit is training. Only the other paid units are waiting.
	var seam: ProgressBar = tile.get_node("ProductionSeam")
	var waiting := maxi(0, count - 1)
	_expect(seam.is_visible_in_tree() == (count > 0), "one active training seam for %d paid" % count)
	_expect(badge.is_visible_in_tree() == (waiting > 0) and badge.text == (str(waiting) if waiting > 0 else ""), "exact waiting count %d" % waiting)
	_expect(int(seam.is_visible_in_tree()) + badge.text.to_int() == count, "correct total paid count %d" % count)
	_expect(role != null and role.is_visible_in_tree() and role.text == "Unarmed", "unarmed role visible directly on the card")
	var detail: Control = costs
	if blocked:
		var reason := tile.get_node_or_null("TileStatus") as Label
		_expect(reason != null and reason.is_visible_in_tree() and reason.text == "Need House", "blocked card names the remedy")
		detail = reason
	else:
		_expect(costs.is_visible_in_tree() and costs.get_node("food/Amount").text == str(price), "live food cost")
	if role != null and detail != null:
		var bounds := role.get_global_rect()
		_expect(tile.get_global_rect().encloses(bounds) and role.mouse_filter == Control.MOUSE_FILTER_IGNORE, "role fits and cannot intercept a tap")
		_expect(not bounds.intersects(detail.get_global_rect()) and not bounds.intersects(badge.get_global_rect()), "role clear of price, status and queue")


func _scout_orders(scouts: Array[Node2D], tag: String) -> void:
	_selection.select_many(scouts)
	await _button(_hud.get("_selection_info_button"))
	var body: String = _hud.get("_info_body").text
	_expect(_hud.get_secondary_surface_name() == "info" and body == _hud.get("_more_hold").get_info().body, "portrait and More describe the same Scouts")
	var health := "Health " if scouts.size() == 1 else "Combined health "
	var order := "Current order: " if scouts.size() == 1 else "First unit order: "
	_expect(health in body and "Armor " in body and order in body, "Scout health, armor and order")
	_expect("Wide vision" in body and "capture or contest" in body and "fighter must guard" in body, "Scout vision and capture limits")
	_expect("Move" in body and "Patrol" in body and "Stop" in body, "Scout orders explained")
	for combat_hint: String in ["stance", "aggressive", "range ", "attack-move"]:
		_expect(not body.to_lower().contains(combat_hint), "Scout inspection omits " + combat_hint)
	await _capture(tag + "-info")
	await _button(_hud.get("_info_panel").find_child("InfoCloseButton", true, false))
	await _button(_hud.get("_unit_more_button"))
	var panel: Control = _hud.get("_advanced_command_panel")
	var hint := panel.find_child("ScoutOrdersHint", true, false) as Label
	_expect(panel.is_visible_in_tree() and _hud.get_world_safe_rect().encloses(panel.get_global_rect()), "More fits the screen")
	_expect(not panel.get_global_rect().intersects(_overview.rail.get_global_rect()), "More leaves shortcuts clear")
	_expect(hint != null and hint.is_visible_in_tree() and "unarmed" in hint.text and "claim" in hint.text, "Scout role and purpose")
	_expect(not _hud.get("_unit_attack_move_button").visible and not _hud.get("_unit_stance_button").visible, "no combat controls for Scouts")
	for choice: Dictionary in _hud.call("_more_hold_choices"):
		_expect(choice.id != "stance", "no combat stance on hold")
	await _capture(tag)
	await _button(_hud.get("_unit_patrol_button"))
	_expect(_main.get("_patrol_command_armed"), "Patrol arms on Scout tap")
	_main.call("_clear_armed_unit_commands")
	await _button(_hud.get("_unit_more_button"))
	await _button(_hud.get("_unit_move_button"))
	_expect(_main.get("_move_command_armed"), "Move arms on Scout tap")
	_main.call("_clear_armed_unit_commands")
	await _button(_hud.get("_unit_more_button"))
	await _button(_hud.get("_unit_stop_button"))
	_expect(_selection.selected == scouts and scouts.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "Stop reaches all Scouts")
