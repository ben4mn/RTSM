extends Node
## Where a Scout looks next, without a match: near and dark first, home before
## the rest, never into danger, not where another Scout goes.

const R := preload("res://scripts/main/scout_route.gd")
const HOME := Vector2(14, 73)
const RIVAL := Vector2(73, 14)

var _failures: Array[String] = []


func _ready() -> void:
	_test_order_of_places()
	_test_danger()
	_test_others_and_detours()
	_test_way_out()
	for failure: String in _failures:
		push_error("[FAIL] scout_route: " + failure)
	if _failures.is_empty():
		print("[PASS] scout_route")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _dark(cells: Array = []) -> PackedByteArray:
	var dark := PackedByteArray()
	dark.resize(R.COLUMNS * R.ROWS)
	dark.fill(1 if cells.is_empty() else 0)
	for cell: int in cells:
		dark[cell] = 1
	return dark


func _next(dark: PackedByteArray, from: Vector2, dangers: Array[Vector3] = [], others: Array[Vector2] = [], detours: Dictionary = {}, heading: Vector2 = Vector2.ZERO) -> int:
	return R.next_cell(dark, from, heading, HOME, RIVAL, dangers, others, detours)


func _test_order_of_places() -> void:
	var near: int = R.cell_at(HOME + Vector2(12, 0))
	var far: int = R.cell_at(HOME + Vector2(30, 0))
	_expect(_next(_dark([near, far]), HOME + Vector2(26, 0)) == near, "the ground around home does not come first")
	_expect(_next(_dark([far, R.cell_at(HOME + Vector2(60, 0))]), HOME) == far, "the nearest dark ground does not come first")
	_expect(_next(_dark([R.cell_at(HOME + Vector2(0, -40)), R.cell_at(RIVAL + Vector2(-8, 16))]), Vector2(44, 44)) == R.cell_at(HOME + Vector2(0, -40)), "the rival's half comes before his own")
	var up: int = R.cell_at(Vector2(30, 30))
	var down: int = R.cell_at(Vector2(58, 58))
	_expect(_next(_dark([up, down]), Vector2(44, 44), [], [], {}, Vector2(-1, -1)) == up and _next(_dark([up, down]), Vector2(44, 44), [], [], {}, Vector2(1, 1)) == down, "he turns back for nothing")
	var empty := PackedByteArray()
	empty.resize(R.COLUMNS * R.ROWS)
	_expect(_next(empty, HOME) == R.NONE, "there is a goal though everything is seen")


func _test_danger() -> void:
	var town := Vector3(RIVAL.x, RIVAL.y, 12.0)
	var inside: int = R.cell_at(RIVAL)
	_expect(_next(_dark([inside]), Vector2(44, 44), [town] as Array[Vector3]) == R.NONE, "he rides into the rival's town")
	var behind: int = R.cell_at(Vector2(44, 20))
	var beside: int = R.cell_at(Vector2(20, 46))
	_expect(_next(_dark([behind, beside]), Vector2(44, 44), [Vector3(44, 32, 6)] as Array[Vector3]) == beside, "the way past an enemy does not come last")
	_expect(R.crosses_danger(Vector2(0, 0), Vector2(20, 0), [Vector3(10, 2, 5)] as Array[Vector3]), "a way through a circle is called safe")
	_expect(not R.crosses_danger(Vector2(10, 5), Vector2(10, 20), [Vector3(10, 2, 5)] as Array[Vector3]), "the way out of a circle is called dangerous")
	_expect(R.crosses_danger(Vector2(10, 5), Vector2(10, -20), [Vector3(10, 2, 5)] as Array[Vector3]), "from inside a circle he may ride through its middle")


func _test_others_and_detours() -> void:
	var one: int = R.cell_at(Vector2(30, 30))
	var two: int = R.cell_at(Vector2(60, 60))
	var from := Vector2(42, 42)
	_expect(_next(_dark([one, two]), from) == one, "the nearer one is not first")
	_expect(_next(_dark([one, two]), from, [], [Vector2(28, 28)] as Array[Vector2]) == two, "two Scouts ride the same way")
	_expect(_next(_dark([one]), from, [], [Vector2(28, 28)] as Array[Vector2]) == one, "the last dark place is left out because of the other Scout")
	_expect(_next(_dark([one, two]), from, [], [], {one: 60.0}) == two, "a long way round counts as short")
	_expect(_next(_dark([one]), from, [], [], {one: INF}) == R.NONE, "a refused place is a goal")


func _test_way_out() -> void:
	var open: Callable = func(tile: Vector2i) -> bool: return Rect2i(0, 0, 88, 88).has_point(tile)
	var out: Vector2 = R.way_out(Vector2(44, 44), [Vector2(48, 44)] as Array[Vector2], [], 12.0, open)
	_expect(out.x < 34.0, "he does not turn away from the enemy: %s" % out)
	var wall: Callable = func(tile: Vector2i) -> bool: return tile.x > 40
	out = R.way_out(Vector2(44, 44), [Vector2(48, 44)] as Array[Vector2], [], 12.0, wall)
	_expect(out.x > 40.0 and out.distance_to(Vector2(48, 44)) > 8.0, "with water behind him he runs into the enemy: %s" % out)
	# In the corner behind a town.
	out = R.way_out(Vector2(84, 4), [Vector2(84, 10)] as Array[Vector2], [Vector3(75, 14, 12)] as Array[Vector3], 12.0, open)
	_expect(not R.crosses_danger(Vector2(84, 4), out, [Vector3(75, 14, 12)] as Array[Vector3]), "cornered he runs through the town: %s" % out)
