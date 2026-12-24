extends Node
## The way a Scout takes out of danger, without a match.

const R := preload("res://scripts/main/scout_route.gd")
const HOME := Vector2(14, 73)

var _failures: Array[String] = []


func _ready() -> void:
	_test_danger()
	_test_way_out()
	for failure: String in _failures:
		push_error("[FAIL] scout_route: " + failure)
	if _failures.is_empty():
		print("[PASS] scout_route")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _test_danger() -> void:
	_expect(R.crosses_danger(Vector2(0, 0), Vector2(20, 0), [Vector3(10, 2, 5)] as Array[Vector3]), "a way through a circle is called safe")
	_expect(not R.crosses_danger(Vector2(10, 5), Vector2(10, 20), [Vector3(10, 2, 5)] as Array[Vector3]), "the way out of a circle is called dangerous")
	_expect(R.crosses_danger(Vector2(10, 5), Vector2(10, -20), [Vector3(10, 2, 5)] as Array[Vector3]), "from inside a circle he may ride through its middle")


func _test_way_out() -> void:
	var open: Callable = func(tile: Vector2i) -> bool: return Rect2i(0, 0, 88, 88).has_point(tile)
	var out: Vector2 = R.way_out(Vector2(44, 44), [Vector2(48, 44)] as Array[Vector2], [], 12.0, HOME, open)
	_expect(out.x < 34.0, "he does not turn away from the enemy: %s" % out)
	var wall: Callable = func(tile: Vector2i) -> bool: return tile.x > 40
	out = R.way_out(Vector2(44, 44), [Vector2(48, 44)] as Array[Vector2], [], 12.0, HOME, wall)
	_expect(out.x > 40.0 and out.distance_to(Vector2(48, 44)) > 8.0, "with water behind him he runs into the enemy: %s" % out)
	# In the corner behind a town.
	out = R.way_out(Vector2(84, 4), [Vector2(84, 10)] as Array[Vector2], [Vector3(75, 14, 12)] as Array[Vector3], 12.0, HOME, open)
	_expect(not R.crosses_danger(Vector2(84, 4), out, [Vector3(75, 14, 12)] as Array[Vector3]), "cornered he runs through the town: %s" % out)
	# With an enemy beside him he rather rides towards home than away from it.
	for threat: Vector2 in [Vector2(48, 48), Vector2(40, 40)]:
		out = R.way_out(Vector2(44, 44), [threat] as Array[Vector2], [], 12.0, HOME, open)
		_expect(out.distance_to(HOME) < Vector2(44, 44).distance_to(HOME), "hit beside the way home he rides away from it: %s" % out)
