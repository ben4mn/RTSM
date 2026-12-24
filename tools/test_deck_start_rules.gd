extends Node
## The lessons as a rule, and the Guide: short, complete, with the numbers
## of the data files.

const GUIDE := preload("res://scripts/ui/field_guide.gd")
const TITLES: Array[String] = ["Goal", "Villagers", "Homes and buildings", "Soldiers", "Who beats whom", "Moving and fighting", "Running away",
	"Scout", "Ages and upgrades", "Raids and plans", "Sacred Site and shrines", "Your kingdom"]

var _failures: Array[String] = []


func _ready() -> void:
	_lessons()
	_guide()
	for failure: String in _failures:
		push_error("[FAIL] deck_start_rules: " + failure)
	if _failures.is_empty():
		print("[PASS] deck_start_rules")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _lessons() -> void:
	var all: Array[String] = FirstLessons.ALL
	_expect(FirstLessons.next({}, all).is_empty(), "nothing to say in a quiet match")
	var facts: Dictionary = {"hurt": 2, "house_due": true, "shrine_full": true, "wake": 30.0, "hold": 300.0, "age_ready": true, "age_name": "Age II", "age_brings": "Archers", "age_plans": "Raiders or Settlers", "spend": {"food": 500, "says": "Tap Villager.", "target": &"train:villager"}, "walkers": "3 villagers",
		"answer": {"type": UnitData.UnitType.ARCHER, "against": UnitData.UnitType.INFANTRY, "count": 4}}
	var left: Array[String] = all.duplicate()
	var told: Array[String] = []
	while not left.is_empty():
		var lesson: Dictionary = FirstLessons.next(facts, left)
		_expect(not lesson.is_empty(), "everything fits, %s are left" % [left])
		if lesson.is_empty():
			break
		told.append(lesson["id"])
		left.erase(lesson["id"])
	_expect(told == all, "the most pressing first: %s" % [told])
	_expect(FirstLessons.next(facts, left).is_empty(), "each only once")
	_expect(FirstLessons.tell(FirstLessons.HURT, {"hurt": 1}).is_empty(), "one hurt soldier is no lesson")
	_expect(FirstLessons.tell(FirstLessons.SITE, {"wake": INF, "hold": 300.0}).is_empty() and FirstLessons.tell(FirstLessons.SITE, {"wake": 0.0, "hold": 300.0}).is_empty(), "the site is told of just before it wakes")
	_expect(FirstLessons.tell(FirstLessons.AGE, facts.merged({"bar": &"upgrades"})).get("target") == &"upgrades:age", "the open bar shows which card to tap")
	_expect(FirstLessons.tell(FirstLessons.SPEND, {"spend": {}}).is_empty(), "nothing idle, nothing said")


func _guide() -> void:
	var entries: Array[Array] = GUIDE.entries()
	_expect(entries.map(func(entry: Array) -> String: return entry[1]) == TITLES, "the entries and their order")
	for entry: Array in entries:
		_expect(CommandIcons.get_icon(entry[0]) != null, "%s has a picture" % entry[1])
		_expect((entry[2] as String).length() <= 210 and not (";" in entry[2] or "—" in entry[2]), "%s is short and plain: %d" % [entry[1], (entry[2] as String).length()])
	var house: Dictionary = BuildingData.BUILDINGS[BuildingData.BuildingType.HOUSE]
	_expect("%d places" % int(house["pop_provided"]) in entries[2][2], "Homes: %s" % entries[2][2])
	_expect("Archers beat Warriors" in entries[4][2] and "Warriors beat Riders" in entries[4][2] and "Riders beat Archers" in entries[4][2], "who beats whom: %s" % entries[4][2])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
