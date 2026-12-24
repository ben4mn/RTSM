extends SceneTree
## The deck's places at every phone size, interface scale and notch side:
## no overlap, all inside the safe area, every target at least 48 units.

const SIZES: Array[Vector2] = [Vector2(633, 357), Vector2(728, 409), Vector2(740, 508), Vector2(750, 369), Vector2(844, 390), Vector2(844, 594)]
const TARGETS: Array[String] = ["food", "wood", "gold", "homes", "age", "sacred", "pause", "minimap", "undo", "notices",
	"pad_back", "pad_look", "pad_army", "pad_train", "pad_build",
	"squad_hurt", "squad_charge", "squad_archer", "squad_cavalry", "squad_infantry", "squad_siege", "offer"]
## Cards in the rows of each bar: Train and a building, Build, Upgrades.
const BARS: Array[Array] = [[7], [6, 6], [7, 7]]

var _failures: Array[String] = []
var _checked: int = 0


func _init() -> void:
	for size: Vector2 in SIZES:
		for ui_scale: float in [1.0, 1.15]:
			var screen: Vector2 = size / ui_scale
			_check(Rect2(Vector2.ZERO, screen))
			# The listed sizes are what is left beside a notch, so the notch adds
			# to the screen and moves the safe area; the home bar is below it.
			_check(Rect2(Vector2(47, 0), screen))
			_check(Rect2(Vector2(0, 10), screen))
	_expect(_checked == SIZES.size() * 6, "not every size was checked")
	if _failures.is_empty():
		print("[PASS] deck_geometry: %d safe areas" % _checked)
	for failure: String in _failures:
		push_error("[FAIL] deck_geometry: " + failure)
	quit(0 if _failures.is_empty() else 1)


func _check(safe: Rect2) -> void:
	_checked += 1
	var geo: Dictionary = DeckGeometry.solve(safe)
	for name: String in TARGETS:
		var rect: Rect2 = geo[name]
		_expect(rect.size.x >= 47.99 and rect.size.y >= 47.99, "%s: %s is too small %s" % [safe, name, rect])
		_inside(safe, name, rect)
	_apart(safe, TARGETS, geo)
	if safe.size.y >= 356.0:
		_expect((geo["minimap"] as Rect2).size == DeckGeometry.MINIMAP_SIZE, "%s: the minimap shrank to %s" % [safe, geo["minimap"]])
	_expect((geo["undo"] as Rect2).position.y == (geo["notices"] as Rect2).position.y, "%s: Undo left the row of the notices" % safe)
	for counts: Array in BARS:
		var rows: Array[int] = []
		rows.assign(counts)
		var bar: Dictionary = DeckGeometry.bar(geo, rows)
		var wanted: int = 0
		for count: int in rows:
			wanted += count
		var slots: Array[Rect2] = bar["slots"]
		_expect(slots.size() == wanted, "%s: %d of %d cards placed" % [safe, slots.size(), wanted])
		var places: Dictionary = {"line": bar["line"]}
		for index: int in slots.size():
			places["card %d" % index] = slots[index]
			_expect(slots[index].size.x >= 48.0 and slots[index].size.y >= 48.0, "%s: card %s is too small" % [safe, slots[index]])
			_expect((bar["area"] as Rect2).encloses(slots[index]), "%s: a card sticks out of the bar" % safe)
			_inside(safe, "card %d" % index, slots[index])
		# While a bar is open: both pads and Undo stay, the bar covers nothing.
		for name: String in ["pad_look", "pad_train", "pad_back", "pad_army", "pad_build", "squad_infantry", "squad_siege",
				"squad_archer", "squad_cavalry", "squad_hurt", "squad_charge", "undo", "minimap", "strip"]:
			places[name] = geo[name]
		_apart(safe, places.keys(), places)
		_expect(not (bar["area"] as Rect2).intersects(geo["pad"]), "%s: the bar covers the pad" % safe)
	# On an opened phone the white flag lies where the thumb is, and no bar hides it.
	if safe.size.y >= 500.0:
		var offer: Rect2 = geo["offer"]
		var highest: Dictionary = DeckGeometry.bar(geo, [6, 6] as Array[int])
		_expect((geo["pad"] as Rect2).position.y - offer.position.y <= 60.0 and offer.end.x >= (geo["pad"] as Rect2).position.x - 40.0, "%s: Accept is out of the thumb's reach: %s" % [safe, offer])
		_expect(not offer.intersects((highest["area"] as Rect2).merge(highest["line"])), "%s: an open bar hides Accept" % safe)


func _inside(safe: Rect2, name: String, rect: Rect2) -> void:
	_expect(safe.grow(0.01).encloses(rect), "%s: %s leaves the safe area %s" % [safe, name, rect])


func _apart(safe: Rect2, names: Array, places: Dictionary) -> void:
	for first: int in names.size():
		for second: int in range(first + 1, names.size()):
			var a: Rect2 = places[names[first]]
			var b: Rect2 = places[names[second]]
			_expect(not a.grow(-0.05).intersects(b.grow(-0.05)), "%s: %s %s overlaps %s %s" % [safe, names[first], a, names[second], b])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
