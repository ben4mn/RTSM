extends Node2D
## Exercise the real ground layer and canvas invalidation without AI or orders.

var failures: Array[String] = []
var body_draws: int = 0
var shadow_draws: int = 0
var health_draws: int = 0


func _ready() -> void:
	call_deferred("_run")


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _settle() -> void:
	for frame: int in 3:
		await get_tree().process_frame


func _run() -> void:
	GameManager.initialize_game(2)
	AudioManager.set_all_enabled(false)
	_check_atlas()
	var unit: UnitBase = preload("res://scenes/units/infantry.tscn").instantiate()
	add_child(unit)
	unit.set_process(false)
	unit.position = get_viewport_rect().get_center().round()
	var shadow := unit._ground_shadow
	var bar := unit._health_bar
	_expect(not shadow.z_as_relative and shadow.z_index > -10 and shadow.z_index < 0, "ring above terrain, below figures")
	_expect(shadow.z_index == unit._owner_marker.z_index, "shared ground layer")
	_expect(bar.z_index > 0 and bar.z_index < 10, "health below fog")
	unit.draw.connect(func() -> void: body_draws += 1)
	shadow.draw.connect(func() -> void: shadow_draws += 1)
	bar.draw.connect(func() -> void: health_draws += 1)
	await _settle()
	_expect(not bar.visible, "healthy idle bar hidden")
	var before := shadow_draws
	unit.select()
	await _settle()
	_expect(bar.visible and shadow_draws == before + 1, "one shadow refresh on selection")
	_expect(health_draws > 0, "selection paints health")
	var selected_draws := Vector3i(body_draws, shadow_draws, health_draws)
	for tick: int in 8:
		unit._process(0.05)
		unit.position.x += 1.0
		await get_tree().process_frame
	await _settle()
	_expect(Vector3i(body_draws, shadow_draws, health_draws) == selected_draws, "idle thinks and transforms reuse marks")
	_expect(shadow.global_position == unit.global_position + Vector2(0, 3), "ring follows the foot anchor")
	unit.stance = UnitBase.Stance.STAND_GROUND
	await _settle()
	_expect(body_draws > selected_draws.x and shadow_draws == selected_draws.y, "stance redraw independent of ring")
	before = health_draws
	unit.take_damage(8.0)
	await _settle()
	_expect(health_draws > before and bar.visible and unit.hp == unit.max_hp - 8.0, "selected damage updates health")
	unit.deselect()
	await _settle()
	_expect(shadow_draws == selected_draws.y + 1 and bar.visible, "deselection removes ring and keeps wound")
	unit.heal(8.0)
	unit._update_sprite_motion(3.0)
	await _settle()
	_expect(not bar.visible and unit.hp == unit.max_hp, "healed bar fades")
	unit.is_selected = true
	await _settle()
	_expect(bar.visible and shadow_draws == selected_draws.y + 2, "direct selection on a frozen unit")
	unit.hide()
	_expect(not shadow.is_visible_in_tree() and not bar.is_visible_in_tree(), "hidden unit leaves no marks")
	unit.free()
	for failure: String in failures:
		push_error("[FAIL] batched_unit_rings: " + failure)
	if failures.is_empty():
		print("[PASS] batched_unit_rings: atlas, depth, redraw counts, stance, damage, healing and visibility")
	get_tree().quit(0 if failures.is_empty() else 1)


func _check_atlas() -> void:
	var atlas := UnitGroundMarks._bake()
	var ring := UnitGroundMarks.RING_RECT
	_expect(Rect2(Vector2.ZERO, Vector2(atlas.get_size())).encloses(ring), "atlas contains ring")
	for cell: Rect2 in [UnitGroundMarks.SHADOW_RECT, UnitGroundMarks.MARKER_BAR_RECT, UnitGroundMarks.MARKER_CHEVRON_RECT]:
		_expect(not cell.intersects(ring), "ring has its own cell")
	var center := ring.get_center()
	_expect(atlas.get_pixelv(Vector2i(center)).a == 0.0, "hollow center")
	for index: int in 32:
		var direction := Vector2.from_angle(TAU * index / 32.0)
		var point := center + direction * UnitGroundMarks.SHADOW_RECT.size * 0.5
		var sample := atlas.get_pixelv(Vector2i(point))
		_expect(sample.a > 0.8 and sample.r > 0.75, "ivory stroke at angle %d" % index)
		var outside := Vector2i(point + direction * 6.0)
		_expect(atlas.get_pixelv(outside).a == 0.0, "transparent gutter at angle %d" % index)
	for type: int in UnitData.UnitType.values():
		var size: float = UnitBase.UNIT_SIZES.get(type, 10.0) * UnitData.WORLD_VISUAL_SCALE
		var axes := UnitGroundMarks.shadow_scale(size) * UnitGroundMarks.SHADOW_RECT.size * 0.5
		_expect(axes.is_equal_approx(Vector2(size + 1.0, size * 0.48)), "same footprint for role %d" % type)
