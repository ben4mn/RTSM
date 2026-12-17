extends Node2D
## Small synthetic selection, real overlay and waypoint reads. Timing is
## informational only. The regression gate counts work, independent of CPU.

const Overlay := preload("res://scripts/ui/command_path_overlay.gd")
const INFANTRY := preload("res://scenes/units/infantry.tscn")
const READS := 100

var failures: Array[String] = []


class CountingUnit extends UnitBase:
	var reads: int = 0

	func _ready() -> void:
		set_process(false)

	func get_remaining_navigation_path() -> PackedVector2Array:
		reads += 1
		return super.get_remaining_navigation_path()


func _ready() -> void:
	_check_atlas()
	var selection := SelectionManager.new()
	selection.name = "SelectionManager"
	add_child(selection)
	var overlay := Overlay.new()
	add_child(overlay)
	var path := PackedVector2Array()
	for i: int in 32:
		path.append(Vector2(32 * (i + 1), 48))
	for index: int in 30:
		var actor := INFANTRY.instantiate()
		actor.set_script(CountingUnit)
		add_child(actor)
		var unit := actor as CountingUnit
		unit.command_move_path(path)
		selection.selected.append(unit)
	_expect(overlay.get_display_routes().size() == 1, "shared route previews once")
	_expect(overlay._observed_orders.size() == 30, "each follower gets its own preview clock")
	for record: Dictionary in overlay._observed_orders.values():
		record.started = Time.get_ticks_msec() * 0.001 - 2.1
	for unit: CountingUnit in selection.selected:
		unit.reads = 0
	var start := Time.get_ticks_usec()
	for iteration: int in READS:
		_expect(overlay.get_display_routes().is_empty(), "expired paths stay hidden")
	var elapsed := Time.get_ticks_usec() - start
	var total_reads := 0
	for unit: CountingUnit in selection.selected:
		total_reads += unit.reads
	print("Expired previews: %d reads in %d passes over 30 units with 32 waypoints, %.1f us/pass" % [total_reads, READS, float(elapsed) / READS])
	_expect(total_reads == 0, "no expired path copies")
	var leader := selection.selected[0] as CountingUnit
	leader.command_attack_move_path(path)
	var routes := overlay.get_display_routes()
	_expect(routes.size() == 1 and routes[0].mode == "attack", "new mode at same destination previews again")
	leader.command_attack_move_path(PackedVector2Array([Vector2(1040, 48)]))
	routes = overlay.get_display_routes()
	_expect(routes.size() == 1 and routes[0].destination == Vector2(1040, 48), "new destination replaces old route")
	for failure: String in failures:
		push_error("[FAIL] command_overlay_cost: " + failure)
	if failures.is_empty():
		print("[PASS] command_overlay_cost")
	get_tree().quit(0 if failures.is_empty() else 1)


func _check_atlas() -> void:
	var image := Overlay._bake_cues()
	var feet := Vector2i(Overlay.FOOT_REGION.get_center())
	var target := Vector2i(Overlay.TARGET_REGION.get_center())
	var density := Overlay.CUE_DENSITY
	_expect(not Overlay.FOOT_REGION.intersects(Overlay.TARGET_REGION), "distinct cells")
	_expect(image.get_size() == Vector2i(Overlay.TARGET_REGION.end), "source regions fit atlas")
	for side: int in [-1, 1]:
		var leg := feet + Vector2i(side * 6, 0) * density
		var edge := target + Vector2i(side * 11, 0) * density
		_expect(image.get_pixelv(leg).to_rgba32() == Overlay.SELECTION_CUE_BONE.to_rgba32(), "ivory foot stroke")
		_expect(image.get_pixelv(leg + Vector2i(2, 0)).to_rgba32() == Overlay.SELECTION_CUE_INK.to_rgba32(), "ink outline")
		_expect(image.get_pixelv(feet + Vector2i(side * 4, 4) * density).a == 1.0, "visible toe")
		_expect(image.get_pixelv(edge).to_rgba32() == Overlay.ATTACK_COLOR.to_rgba32(), "attack stroke")
		for dy: int in [-6, 4]:
			_expect(image.get_pixelv(target + Vector2i(side * 9, dy) * density).a == 1.0, "target bracket ends")
	for y: int in range(-7 * density, 7 * density):
		for x: int in range(-2 * density, 2 * density):
			_expect(image.get_pixelv(feet + Vector2i(x, y)).a == 0.0, "open foot center")
			_expect(image.get_pixelv(target + Vector2i(x, y)).a == 0.0, "open target center")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
