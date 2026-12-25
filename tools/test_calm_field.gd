extends "res://tools/deck_fixture.gd"
## What the battlefield draws on top of its art: one ring under who is picked,
## one ring that closes where an order went, small marks under the feet only
## when the figures alone do not tell the sides apart.


func run_cases() -> void:
	case_name = "calm_field"
	VFX.mark_headless = true
	await look_at_place(map.tile_to_world(map.world_to_tile(tc.global_position) + Vector2i(8, -4)))
	var spot: Vector2 = open_ground()
	var warriors: Array[UnitBase] = []
	for step: int in 3:
		warriors.append(place(UnitData.UnitType.INFANTRY, 0, world_of(spot + Vector2(-60 + 24 * step, 20))))
	await frames(3)
	_feet(warriors[0])
	await _ground_order(warriors, spot)
	await _enemy_order(warriors, spot)
	await _tree_order()
	VFX.mark_headless = false


func _feet(warrior: UnitBase) -> void:
	expect(not GameManager.clearer_player_markers, "the marks under the feet are on by default")
	expect(CivilizationData.for_player(0) == CivilizationData.for_player(1), "the staged kingdoms differ")
	_look_again(warrior)
	expect(tc._ownership_marker.visible, "nothing tells two towns of one kingdom apart")
	expect(warrior._owner_marker.visible, "nothing tells two armies of one kingdom apart")
	GameManager.players[1]["civilization"] = CivilizationData.Civilization.VERDANT_LEAGUE
	_look_again(warrior)
	map._process(0.0)
	tc._update_sprite_appearance()
	expect(tc._ownership_marker.visible, "a town of another kingdom has no flag")
	expect(not warrior._owner_marker.visible, "a mark under the feet of clearly different kingdoms")
	GameManager.clearer_player_markers = true
	map._process(0.0)
	expect(tc._ownership_marker.visible, "the setting does not bring the flags")
	_look_again(warrior)
	expect(warrior._owner_marker.visible, "the setting does not bring the marks")
	GameManager.clearer_player_markers = false


func _ground_order(warriors: Array[UnitBase], spot: Vector2) -> void:
	snap()
	tap(&"army:all")
	await frames(2)
	expect(warriors.all(func(unit: UnitBase) -> bool: return unit.is_selected), "the staged soldiers are not picked")
	tap_at(spot)
	expect(_rings().size() == 1, "%d rings for one order" % _rings().size())
	expect(map.get_node("CommandPaths").get_display_route().is_empty(), "a group shows its path")
	await wait(0.2)
	tap_at(spot + Vector2(30, 0))
	expect(_rings().size() == 1, "the last order's ring stays beside the new one")
	await wait(0.55)
	expect(_rings().is_empty(), "the ring is still there after half a second")


func _enemy_order(warriors: Array[UnitBase], spot: Vector2) -> void:
	var enemy: UnitBase = place(UnitData.UnitType.INFANTRY, 1, world_of(spot + Vector2(70, 0)))
	enemy.visible = true
	enemy.max_hp = 9999.0
	enemy.hp = 9999.0
	await frames(3)
	var marks: OrderMarks = map.get_node("OrderMarks")
	# Those sent before have left the hand.
	tap(&"army:all")
	# The picture may have moved, and for so long a finger means the one before.
	await wait(ArmyOrders.JUMP_MSEC * 0.001 + 0.05)
	tap_at(screen_of(enemy.get_visual_position() - Vector2(0, 16)))
	expect(warriors.any(func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "nobody attacks")
	expect(marks.is_marking(enemy) and _rings().is_empty(), "an enemy you tapped has one ring, not %d more" % _rings().size())
	await wait(0.55)
	expect(is_instance_valid(enemy), "fixture: he is dead")
	expect(not marks.is_marking(enemy), "the enemy keeps his mark")
	remove([enemy])


func _tree_order() -> void:
	map.selection_mgr.deselect_all()
	var villager: UnitBase = main._player_units[0].filter(func(unit: Node) -> bool: return unit is Villager)[0]
	var tree: Node2D = map.get_nearest_resource_node("wood", villager.global_position, 0, villager)
	map.selection_mgr.select_single(villager)
	map.selection_mgr.gather_command.emit(tree)
	expect(_rings().size() == 1, "work gives %d rings" % _rings().size())
	map.selection_mgr.order_given.emit(TapRules.Order.GATHER, tree)
	expect(_rings().is_empty() and map.get_node("OrderMarks").is_marking(tree), "the tree you tapped has not exactly one ring")


## What the map and the unit do before they are drawn, which nobody is here.
func _look_again(unit: UnitBase) -> void:
	UnitBase.set_marker_view(1.0, GameManager.clearer_player_markers)
	unit._refresh_owner_marker()


func _rings() -> Array[Node]:
	return get_tree().current_scene.get_children().filter(func(node: Node) -> bool: return node is VFX.OrderMarker and not node.is_queued_for_deletion())
