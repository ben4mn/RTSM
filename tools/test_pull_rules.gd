extends Node
## What one stroke of a thumb on the map means. The first rows are touches of
## the owner's own iPhone, taken from the play records.

const R := preload("res://scripts/managers/pull_rules.gd")
const HEIGHT := 651.0

var failures: int = 0


func _ready() -> void:
	var look: int = R.Stroke.LOOK
	var tap: int = R.Stroke.TAP
	var up: int = R.Stroke.UP
	var down: int = R.Stroke.DOWN
	# [what, wanted, start, points after it as [offset, msec], msec of the lift]
	for row: Array in [
		# From the owner's phone.
		["a tap of 14 ms", tap, Vector2(400, 300), [], 14],
		["a tap of 316 ms", tap, Vector2(400, 300), [], 316],
		["a tap that slipped", tap, Vector2(400, 300), [[Vector2(9, -4), 60], [Vector2(17, -8), 95]], 98],
		["a look round to the left", look, Vector2(600, 400), [[Vector2(-60, -30), 100], [Vector2(-172, -76), 280]], 284],
		["a swipe home from the bottom", look, Vector2(420, 623.4), [[Vector2(4, -80), 60], [Vector2(10, -162), 95]], 99],
		["a short swipe home", look, Vector2(420, 617.9), [[Vector2(11, -22), 160]], 174],
		# What a thumb means by a pull.
		["a pull up", up, Vector2(400, 300), [[Vector2(0, -30), 60], [Vector2(0, -60), 120]], 150],
		["a short pull up", up, Vector2(400, 300), [[Vector2(2, -26), 60]], 90],
		["a pull up that leans right", up, Vector2(400, 300), [[Vector2(12, -30), 60], [Vector2(32, -62), 130]], 150],
		["a pull up that leans left", up, Vector2(400, 300), [[Vector2(-32, -62), 130]], 150],
		["a pull up that curves", up, Vector2(400, 300), [[Vector2(-20, -30), 60], [Vector2(5, -70), 160]], 200],
		["a pull down", down, Vector2(400, 300), [[Vector2(0, 40), 90], [Vector2(3, 90), 180]], 200],
		["a long pull down", down, Vector2(400, 300), [[Vector2(10, 104), 260]], 280],
		["a short look down", look, Vector2(400, 300), [[Vector2(10, 118), 260]], 280],
		["a slow start, then a pull", up, Vector2(400, 300), [[Vector2(1, -3), 200], [Vector2(3, -40), 330]], 380],
		["a pull that comes back a little", up, Vector2(400, 300), [[Vector2(0, -70), 120], [Vector2(2, -55), 180]], 200],
		# What it does not mean.
		["slanted", look, Vector2(400, 300), [[Vector2(45, -60), 120]], 150],
		["sideways", look, Vector2(400, 300), [[Vector2(70, 5), 120]], 150],
		["a long look up", look, Vector2(400, 400), [[Vector2(4, -200), 300]], 320],
		["a slow look up", look, Vector2(400, 300), [[Vector2(0, -20), 100], [Vector2(3, -90), 700]], 750],
		["a change of mind", look, Vector2(400, 300), [[Vector2(0, -80), 120], [Vector2(0, -14), 250]], 300],
		["from the top edge", look, Vector2(400, 20), [[Vector2(0, 80), 120]], 150],
	]:
		var stroke := R.new()
		stroke.press(row[2], 1000)
		for point: Array in row[3]:
			stroke.move(row[2] + point[0], 1000 + point[1])
		_check(stroke.read(1000 + row[4], HEIGHT) == row[1], "%s is read as %s" % [row[0], R.Stroke.find_key(stroke.read(1000 + row[4], HEIGHT))])
	# A finger that rested first may take its time.
	var held := R.new()
	held.press(Vector2(400, 300), 0)
	held.move(Vector2(404, 250), 900)
	held.move(Vector2(404, 240), 2500)
	_check(held.read(2600, HEIGHT, true) == up and held.read(2600, HEIGHT) == look, "a held pull has no time limit, a quick one has")
	_check(held.why_not(2600, HEIGHT) == "late", "the records name a late pull: %s" % held.why_not(2600, HEIGHT))
	held.spoil()
	_check(held.read(2600, HEIGHT, true) == look, "a second finger ends the pull")
	# How much a thumb may lean and still mean it.
	var answers: Dictionary[int, int] = {}
	for angle: int in range(0, 91, 5):
		var lean := R.new()
		lean.press(Vector2(400, 300), 0)
		lean.move(Vector2(400, 300) + Vector2.UP.rotated(deg_to_rad(angle)) * 60.0, 100)
		answers[angle] = lean.read(150, HEIGHT)
	_check(answers[30] == up and answers[35] == look and answers[90] == look, "a pull may lean 30 degrees: %s" % answers)
	_check(TapRules.pull(TapRules.Picked.SOLDIERS, up) == TapRules.Order.STORM and TapRules.pull(TapRules.Picked.SOLDIERS, down) == TapRules.Order.RUN, "soldiers: up is attack, down is run")
	_check(TapRules.pull(TapRules.Picked.WALKERS, down) == TapRules.Order.WALK and TapRules.pull(TapRules.Picked.WALKERS, up) == TapRules.Order.NEXT, "a Scout walks, up is his next stop")
	_check(TapRules.pull(TapRules.Picked.SOLDIERS, look) == TapRules.Order.NONE and TapRules.pull(TapRules.Picked.SOLDIERS, tap) == TapRules.Order.NONE, "only a pull is one")
	for picked: TapRules.Picked in [TapRules.Picked.NOTHING, TapRules.Picked.VILLAGERS, TapRules.Picked.TOWN, TapRules.Picked.BUILDING, TapRules.Picked.HERD]:
		_check(TapRules.pull(picked, up) == TapRules.Order.NONE and TapRules.pull(picked, down) == TapRules.Order.NONE, "%s: a pull only looks round" % TapRules.Picked.find_key(picked))
	print("PASS: pull rules" if failures == 0 else "FAIL: %d" % failures)
	get_tree().quit(0 if failures == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + what)
