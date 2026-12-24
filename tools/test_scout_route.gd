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
	_test_others_and_ways()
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


func _next(dark: PackedByteArray, from: Vector2, dangers: Array[Vector3] = [], others: Array[Vector2] = [], refused: Dictionary = {}, heading: Vector2 = Vector2.ZERO, water: Array[Rect2i] = []) -> int:
	return R.next_cell(dark, R.ways(_solid(water), from, dangers), from, heading, HOME, RIVAL, others, refused)


func _solid(water: Array[Rect2i]) -> PackedByteArray:
	var solid := PackedByteArray()
	solid.resize(MapData.MAP_WIDTH * MapData.MAP_HEIGHT)
	for area: Rect2i in water:
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				solid[y * MapData.MAP_WIDTH + x] = 1
	return solid


func _test_order_of_places() -> void:
	var near: int = R.cell_at(HOME + Vector2(12, 0))
	var far: int = R.cell_at(HOME + Vector2(30, 0))
	_expect(_next(_dark([near, far]), HOME + Vector2(26, 0)) == near, "the ground around home does not come first")
	_expect(_next(_dark([far, R.cell_at(HOME + Vector2(60, 0))]), HOME) == far, "the nearest dark ground does not come first")
	_expect(_next(_dark([R.cell_at(HOME + Vector2(0, -40)), R.cell_at(RIVAL + Vector2(-8, 16))]), Vector2(44, 44)) == R.cell_at(HOME + Vector2(0, -40)), "the rival's half comes before his own")
	var up: int = R.cell_at(Vector2(30, 30))
	var down: int = R.cell_at(Vector2(58, 58))
	_expect(_next(_dark([up, down]), Vector2(44, 44), [], [], {}, Vector2(-1, -1)) == up and _next(_dark([up, down]), Vector2(44, 44), [], [], {}, Vector2(1, 1)) == down, "he turns back for nothing")
	# On the rival's side he finishes what is near before he rides back.
	var left_behind: int = R.cell_at(HOME + Vector2(-10, 8))
	var beside_rival: int = R.cell_at(RIVAL + Vector2(-20, 20))
	_expect(_next(_dark([left_behind, beside_rival]), RIVAL + Vector2(-24, 2)) == beside_rival, "a dark spot at home draws him back over the whole map")
	var empty := PackedByteArray()
	empty.resize(R.COLUMNS * R.ROWS)
	_expect(_next(empty, HOME) == R.NONE, "there is a goal though everything is seen")


func _test_danger() -> void:
	var town := Vector3(RIVAL.x, RIVAL.y, 12.0)
	var inside: int = R.cell_at(RIVAL)
	_expect(_next(_dark([inside]), Vector2(44, 44), [town] as Array[Vector3]) == R.NONE, "he rides into the rival's town")
	_expect(_next(_dark([R.cell_at(Vector2(86, 2))]), Vector2(44, 44), [Vector3(86, 2, 3), Vector3(75, 14, 14)] as Array[Vector3]) == R.NONE, "the corner behind the town is a goal without a way there")
	_expect(R.crosses_danger(Vector2(0, 0), Vector2(20, 0), [Vector3(10, 2, 5)] as Array[Vector3]), "a way through a circle is called safe")
	_expect(not R.crosses_danger(Vector2(10, 5), Vector2(10, 20), [Vector3(10, 2, 5)] as Array[Vector3]), "the way out of a circle is called dangerous")
	_expect(R.crosses_danger(Vector2(10, 5), Vector2(10, -20), [Vector3(10, 2, 5)] as Array[Vector3]), "from inside a circle he may ride through its middle")


func _test_others_and_ways() -> void:
	var one: int = R.cell_at(Vector2(30, 30))
	var two: int = R.cell_at(Vector2(60, 60))
	var from := Vector2(42, 42)
	_expect(_next(_dark([one, two]), from) == one, "the nearer one is not first")
	_expect(_next(_dark([one, two]), from, [], [Vector2(28, 28)] as Array[Vector2]) == two, "two Scouts ride the same way")
	_expect(_next(_dark([one]), from, [], [Vector2(28, 28)] as Array[Vector2]) == one, "the last dark place is left out because of the other Scout")
	_expect(_next(_dark([one, two]), from, [], [], {}, Vector2.ZERO, [Rect2i(0, 36, 80, 4)] as Array[Rect2i]) == two, "a long way round the river counts as short")
	_expect(_next(_dark([one]), from, [], [], {}, Vector2.ZERO, [Rect2i(0, 36, 88, 4)] as Array[Rect2i]) == R.NONE, "a place he cannot get to is a goal")
	_expect(_next(_dark([one]), from, [], [], {one: 60.0}) == R.NONE, "a refused place is a goal")
	var pond: PackedInt32Array = R.ways(_solid([Rect2i(28, 28, 4, 4)] as Array[Rect2i]), from, [])
	_expect(R.block_for(one, pond) != R.NONE, "a cell full of water is not looked at from its shore")
	# The last dark cell at home belongs to one of two Scouts.
	var at_home: int = R.cell_at(HOME + Vector2(12, 0))
	var outside: int = R.cell_at(HOME + Vector2(30, -14))
	_expect(_next(_dark([at_home, outside]), HOME, [], [HOME + Vector2(11, 1)] as Array[Vector2]) == outside, "both Scouts ride to the last dark place at home")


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
