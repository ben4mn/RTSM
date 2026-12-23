extends Node2D
## Small synthetic selection, real overlay: the line of one man costs one read of
## his path, a group none.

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
	for iteration: int in READS:
		_expect(overlay.get_display_route().is_empty(), "a group shows a line")
	var total_reads := 0
	for unit: CountingUnit in selection.selected:
		total_reads += unit.reads
	_expect(total_reads == 0, "a group's paths are copied for nothing")
	var one := selection.selected[0] as CountingUnit
	one.unit_type = UnitData.UnitType.SCOUT
	selection.selected.assign([one])
	_expect(not overlay.get_display_route().is_empty() and one.reads == 1, "one Scout has a line")
	overlay._shown_order.started -= 2.1
	for iteration: int in READS:
		_expect(overlay.get_display_route().is_empty(), "the line stays")
	_expect(one.reads == 1, "an old path is copied again")
	one.command_move_path(PackedVector2Array([Vector2(16, 48), Vector2(1040, 48)]))
	_expect(not overlay.get_display_route().is_empty(), "a new order shows no line")
	for failure: String in failures:
		push_error("[FAIL] command_overlay_cost: " + failure)
	if failures.is_empty():
		print("[PASS] command_overlay_cost")
	get_tree().quit(0 if failures.is_empty() else 1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
