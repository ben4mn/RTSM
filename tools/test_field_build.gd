extends "res://tools/test_field_counter.gd"
## Funded midgame, frozen simulation, real touch contacts and paid placement.

const STABLE := BuildingData.BuildingType.STABLE
var _placement: BuildingPlacement
var _card: PlacementGhostCard
var _fighter: UnitBase
var _place_offer: Button


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		_placement = _main.get("_building_placement")
		_card = _hud.get_placement_ghost_card()
		_fighter = _troop(WARRIOR, 0, _map.sacred_site.global_position)
		_fighter.command_move(_fighter.global_position + Vector2(96, 0))
		_main.call("_on_minimap_clicked", _fighter.global_position)
		_selection.select_single(_fighter)
		_controller.call("_refresh", true)
		await _button(_hud.get("_unit_recruit_button"))
		_place_offer = _overview._field_build
		await _check_blockers()
		await _check_layouts()
		await _check_guards()
		await _check_placement()
		await _tear_down_match()
	_finish("field_build")


func _role_point(role: int) -> Vector2:
	return _overview._field_tiles[role].get_global_rect().get_center()


func _check_place_offer() -> void:
	var rect := _place_offer.get_global_rect()
	_expect(_place_offer.is_visible_in_tree() and rect.size.y >= 48 and rect.size.x >= _place_offer.get_combined_minimum_size().x, "legible thumb-sized action " + _place_offer.text)
	_expect(_hud.get_world_safe_rect().encloses(rect), "safe action " + str(rect))
	for obstacle: Rect2 in _hud.get_world_occlusion_rects():
		if not rect.is_equal_approx(obstacle):
			_expect(not rect.intersects(obstacle), "action %s overlaps %s" % [rect, obstacle])


func _check_blockers() -> void:
	var bank := ResourceManager.get_all_resources(0)
	var camera: Vector2 = _map.camera.position
	GameManager.players[0].age = 1
	await _tap(_role_point(CAVALRY))
	_check_place_offer()
	_expect(_place_offer.disabled and _place_offer.text.contains("Feudal Age") and _place_offer.text.contains("120 wood"), "Stable has age and price before advice")
	await _tap(_place_offer.get_global_rect().get_center())
	GameManager.players[0].age = 3
	_controller.call("_refresh", true)
	_expect(not _place_offer.disabled, "offer follows age")
	var point := _place_offer.get_global_rect().get_center()
	await _contact(point, true)
	ResourceManager.try_spend(0, {"wood": bank.wood - 115})
	await _contact(point, false)
	_expect(_place_offer.disabled and _place_offer.text.contains("5 more wood") and not _placement.active, "live shortfall at release")
	ResourceManager.add_resource(0, "wood", bank.wood - 115)
	for worker: Villager in _controller.call("_own_workers"):
		worker.set_meta("network_recovering", true)
	_controller.call("_refresh", true)
	_expect(_place_offer.disabled and _place_offer.text.contains("Villager"), "a free worker is required")
	await _tap(_place_offer.get_global_rect().get_center())
	for worker: Villager in _controller.call("_own_workers"):
		worker.remove_meta("network_recovering")
	await _tap(_role_point(UnitData.UnitType.SIEGE))
	_check_place_offer()
	_expect(not _place_offer.disabled and _place_offer.text.contains("Workshop") and _place_offer.text.contains("200 wood") and _place_offer.text.contains("150 gold"), "Workshop shows both prices")
	_expect(_selection.selected == [_fighter] and _map.camera.position == camera and ResourceManager.get_all_resources(0) == bank and not _placement.active, "no blocker can move the camera or pay")


func _check_layouts() -> void:
	var workers: Array[Villager] = _controller.call("_own_workers")
	var party: Array[Node2D] = [_fighter, workers.front()]
	for role: int in [ARCHER, CAVALRY, UnitData.UnitType.SIEGE]:
		party.append(_troop(role, 0, _fighter.global_position))
	_selection.select_many(party)
	await _button(_hud.get("_unit_recruit_button"))
	await _tap(_role_point(UnitData.UnitType.SIEGE))
	var bank := ResourceManager.get_all_resources(0)
	ResourceManager.try_spend(0, bank)
	_controller.call("_refresh", true)
	for scale: float in [1.0, 1.075, 1.15]:
		for notch: bool in [false, true]:
			_synthetic_notch = notch
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			await _frames(6)
			_check_place_offer()
			var roster: Control = _hud.get("_selection_type_chips")
			_expect(not roster.is_visible_in_tree() or not roster.get_global_rect().intersects(_place_offer.get_global_rect()), "mixed roster clear of the offer")
	ResourceManager.refund(0, bank)
	_synthetic_notch = false
	GameManager.ui_scale = 1.0
	get_window().content_scale_factor = 1.0
	get_window().content_scale_size = get_window().size
	_selection.select_single(_fighter)
	await _frames(5)
	await _button(_hud.get("_unit_recruit_button"))


func _check_guards() -> void:
	var bank := ResourceManager.get_all_resources(0)
	var camera: Vector2 = _map.camera.position
	var point := _role_point(ARCHER)
	await _contact(point, true)
	var building: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.ARCHERY_RANGE, 0, _map.world_to_tile(_barracks_position()))
	building.complete_instantly()
	_controller.call("_refresh", true)
	await _contact(point, false)
	var queue := building.get_production_queue() as ProductionQueue
	_expect(queue.queue.is_empty() and not _placement.active, "a held missing role never buys a newly available recruit")
	await _contact(point, true)
	building.take_damage(10000)
	_controller.call("_refresh", true)
	await _contact(point, false)
	for repeat: int in 3:
		await _tap(point)
	_expect(_place_offer.is_visible_in_tree() and _place_offer.text.contains("Place Range") and not _placement.active, "repeating the lost train contact can only show a price")
	point = _place_offer.get_global_rect().get_center()
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, 70), false)
	_expect(_place_offer.is_visible_in_tree() and not _placement.active, "cancelled and dragged actions stay in Recruit")
	await _contact(point, true)
	var site: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.ARCHERY_RANGE, 0, _map.world_to_tile(_barracks_position()))
	site.start_construction()
	await _contact(point, false)
	_expect(not _place_offer.is_visible_in_tree() and not _placement.active, "new foundation revokes a stale plan before the periodic refresh")
	var tile: Button = _overview._field_tiles[ARCHER]
	_expect(tile.disabled and tile.get_node("TileStatus").text == "Building…" and not tile.get_node("PlanProducer").visible, "separate construction state")
	await _tap(_role_point(ARCHER))
	_expect(not _place_offer.visible and _map.camera.position == camera and ResourceManager.get_all_resources(0) == bank, "no duplicate plan or leaked payment")


func _check_placement() -> void:
	var destination := _fighter.move_target
	var builder: Villager = _main.get("_player_units")[0][0]
	var old_job: BuildingBase = _main.get("_player_buildings")[0].back()
	builder.command_build(old_job)
	var recovering: Villager = _main.get("_player_units")[0][1]
	recovering.call("_begin_recovery")
	var tc: BuildingBase = _main.get("_player_town_center")
	var casualty := _troop(UnitData.UnitType.VILLAGER, 0, tc.global_position)
	var sheltered := _troop(UnitData.UnitType.VILLAGER, 0, tc.global_position)
	var gone := _troop(UnitData.UnitType.VILLAGER, 0, tc.global_position)
	_selection.select_many([_fighter, builder, recovering, casualty, sheltered, gone])
	_summary([[WARRIOR, ARCHER, 7]])
	await _button(_hud.get("_unit_recruit_button"))
	await _button(_overview._field_tiles[WARRIOR])
	var queue := _barracks.get_production_queue() as ProductionQueue
	var bank := ResourceManager.get_all_resources(0)
	var camera: Vector2 = _map.camera.position
	var reserved := GameManager.get_reserved_population(0)
	var count: int = _main.get("_player_buildings")[0].size()
	var home: Vector2 = _main.get("_player_town_center").global_position
	var roster: Array[Node2D] = [_fighter, builder, recovering]
	for confirm: bool in [false, true]:
		_expect(_overview._field_advice.is_visible_in_tree() and _overview._field_tiles[CAVALRY].get_node("CounterOutline").visible, "action follows witnessed advice")
		var targets := _field_targets(_overview._field_tiles)
		await _tap(_role_point(CAVALRY))
		_check_place_offer()
		_expect(_place_offer.text.contains("Place Stable at home") and _place_offer.text.contains("120 wood") and not _place_offer.disabled, "Stable asks for separate placement contact")
		_expect(_field_targets(_overview._field_tiles) == targets and _map.camera.position == camera and not _placement.active, "showing the price leaves every paid target fixed")
		var source := _place_offer.get_global_rect().get_center()
		await _tap(source)
		if not _placement.active:
			_expect(false, "offer opens an ordinary ghost")
			return
		var ghost := _placement.ghost_position
		_expect(_hud.get_secondary_surface_name() == "none" and _placement.current_building_type == STABLE and _placement.is_valid_placement, "valid Stable preview replaces tray")
		_expect(ghost.distance_to(home) < ghost.distance_to(camera) and _map.is_tile_visible_to_player(_map.world_to_tile(ghost), 0), "visible home ground instead of the remote battle")
		_expect(_card.is_cancel_visible() and _card.build_button.text.contains("120W"), "normal confirm and cancel with price")
		_expect(_selection.selected == [_fighter] and _fighter.move_target == destination, "mixed selection keeps the army in motion")
		print("FIELD_BUILD ", _profile, " source=", source, " build=", _card.get_build_button_rect(), " cancel=", _card.get_cancel_button_rect(), " ghost=", _placement.get_ghost_screen_rect())
		for repeat: int in 3:
			await _tap(source)
		_expect(_placement.active and _placement.ghost_position == ghost and ResourceManager.get_all_resources(0) == bank and _main.get("_player_buildings")[0].size() == count, "repeating the placement contact cannot move or buy the ghost")
		await get_tree().create_timer(0.4).timeout
		if not confirm:
			casualty.take_damage(10000)
			casualty.queue_free()
			_expect(Garrison.enter(tc, sheltered), "worker enters shelter during placement")
			# Simulate an online removal before the node itself has been freed.
			_main.get("_player_units")[0].erase(gone)
			await _button(_card.cancel_button)
			_expect(not is_instance_valid(casualty) and _selection.selected == roster, "skip deleted, sheltered and disconnected members")
			_main.get("_player_units")[0].append(gone)
			_expect(not _placement.active and _map.camera.position == camera and ResourceManager.get_all_resources(0) == bank, "cancel restores the remote view for free")
			await _button(_hud.get("_unit_recruit_button"))
		else:
			await _button(_card.build_button)
			var stable: BuildingBase = _main.get("_player_buildings")[0].back()
			bank.wood -= 120
			_expect(stable.building_type == STABLE and stable.global_position == ghost and _main.get("_player_buildings")[0].size() == count + 1 and ResourceManager.get_all_resources(0) == bank, "exactly one paid foundation at the preview")
			_expect(_selection.selected == roster and builder.build_target == old_job and recovering.is_auto_recovering(), "mixed selection restored without stealing protected workers")
			_expect(_controller.call("_own_workers").any(func(worker: Villager) -> bool: return worker.build_target == stable), "free worker assigned by ordinary placement")
		_expect(_fighter.move_target == destination and queue.queue == [WARRIOR] and GameManager.get_reserved_population(0) == reserved and not _barracks.has_custom_rally_point(), "orders, paid queue, reservations and rally intact")
