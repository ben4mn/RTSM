extends Node
## What the notice row, the Sacred chip and the minimap show, without a match:
## which news comes when, and that nothing overlaps or is cut at any size.

const SIZES: Array[Vector2] = [Vector2(633, 357), Vector2(728, 409), Vector2(740, 508), Vector2(750, 369), Vector2(844, 390), Vector2(844, 594), Vector2(550, 310)]

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	_test_sorting()
	_test_order()
	_test_places()
	_test_sacred()
	await _test_views()
	if _failures.is_empty():
		print("[PASS] deck_field_views")
	for failure: String in _failures:
		push_error("[FAIL] deck_field_views: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_sorting() -> void:
	for row: Array in [
		["Enemy claimed Sacred. Enter the ring to contest.", NoticeRules.To.LANE, "They hold the Sacred Site"],
		["Enemy claimed Sacred for gold. It is not open yet.", NoticeRules.To.LANE, "They took the Sacred Site"],
		["Sacred claimed for gold. It is not open yet.", NoticeRules.To.LANE, "You took the Sacred Site"],
		["Research complete: Forging", NoticeRules.To.LANE, "Forging is ready"],
		["You lost 3, they lost 9. Fight won. Best: Archer, 4 kills.", NoticeRules.To.LANE, "You lost 3, they lost 9"],
		["You lost 5 and 2 Villagers, they lost 3", NoticeRules.To.LANE, "You lost 5 and 2 Villagers, they lost 3"],
		["Rival: the Wolf. Strikes early, strikes often.", NoticeRules.To.LANE, "Rival: the Wolf"],
		["War horn from the north-east", NoticeRules.To.LANE, "War horn from the north-east"],
		["The Wolf's last charge. Everything he has", NoticeRules.To.LANE, "The Wolf's last charge"],
		["Lost: House", NoticeRules.To.LANE, "House lost"],
		["North shrine full. Send a soldier: 100 wood", NoticeRules.To.LANE, "North shrine full"],
		["Town Bell active · use All clear", NoticeRules.To.LINE, "Tap Back to work first"],
		["Need 30 more wood", NoticeRules.To.LINE, "Need 30 more wood"],
		["Order not sent · check connection", NoticeRules.To.LINE, "Order not sent. Check connection."],
	]:
		var said: Dictionary = NoticeRules.sort(row[0])
		_expect(not "last charge" in said["text"] or said["note"] == "Everything he has", "the last charge says nothing more: %s" % said)
		_expect(said["to"] == row[1] and (row[2] == "" or said["text"] == row[2]), "%s became %s" % [row[0], said])


func _test_order() -> void:
	var rules := NoticeRules.new()
	rules.offer("A farm lies empty", "farm", NoticeRules.OTHER)
	rules.offer("Forging is ready", "research", NoticeRules.AGE)
	rules.offer("You hold the Sacred Site", "sacred", NoticeRules.SACRED)
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["You hold the Sacred Site", "Forging is ready"], "the two most important come first")
	_expect(_texts(rules.advance(200, true, [0, 1])) == ["You hold the Sacred Site"], "in a fight only Sacred news")
	_expect(rules.advance(200, true, []).is_empty(), "a raid and the bell leave no room")
	for step: int in 24:
		rules.advance(500, true, [0, 1])
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["Forging is ready"], "after the fight the age and research are told, small news is old")
	for step: int in 12:
		rules.advance(500, false, [0, 1])
	_expect(rules.advance(200, false, [0, 1]).is_empty(), "news leaves after its time")
	rules.offer("Forging is ready", "research", NoticeRules.AGE)
	_expect(rules.advance(200, false, [0, 1]).is_empty(), "the same news twice within 20 s")
	for step: int in 41:
		rules.advance(500, false, [0, 1])
	rules.offer("Forging is ready", "research", NoticeRules.AGE)
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["Forging is ready"], "and again after 20 s")
	rules.offer("You hold the Sacred Site", "sacred", NoticeRules.SACRED)
	rules.advance(200, false, [0, 1])
	rules.offer("They hold the Sacred Site", "sacred", NoticeRules.SACRED)
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["They hold the Sacred Site", "Forging is ready"], "two holders at once")
	rules.offer("You hold the Sacred Site", "sacred", NoticeRules.SACRED)
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["Forging is ready"], "the old holder stays because the new one was just told")
	rules = NoticeRules.new()
	rules.offer("You lost 3, they lost 9", "army", NoticeRules.FIGHT, "Fight won. Best: Archer, 4 kills")
	rules.offer("War horn from the north", "attack", NoticeRules.WARNING)
	_expect(_texts(rules.advance(200, true, [0, 1])) == ["War horn from the north"], "in a fight a warning comes, the end of another fight waits")
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["War horn from the north", "You lost 3, they lost 9"], "and is told afterwards")
	rules = NoticeRules.new()
	rules.offer("Forging is ready", "research", NoticeRules.AGE)
	rules.offer("You lost 3, they lost 9", "army", NoticeRules.FIGHT, "Fight won")
	rules.offer("He chose Raiders", "attack", NoticeRules.PLAN)
	for step: int in 34:
		rules.advance(500, true, [0, 1])
	_expect(_texts(rules.advance(200, false, [0, 1])) == ["He chose Raiders"], "after a long fight old research and an old fight are told")
	rules = NoticeRules.new()
	rules.offer("Forging is ready", "research", NoticeRules.AGE)
	rules.advance(200, false, [0, 1])
	rules.forget("Forging is ready")
	_expect(rules.advance(200, false, [0, 1]).is_empty(), "what is no longer true leaves at once")


## What stands somewhere stays there until it ends; what comes takes the place that is
## free, and nothing makes room for it.
func _test_places() -> void:
	var rules := NoticeRules.new()
	rules.offer("Forging is ready", "research", NoticeRules.AGE)
	rules.offer("Shrine taken", "gold", NoticeRules.OTHER)
	_expect(_places(rules.advance(200, false, [0, 1])) == {"Forging is ready": 0, "Shrine taken": 1}, "the greater news does not come first")
	rules.advance(3000, false, [0, 1])
	rules.forget("Forging is ready")
	_expect(_places(rules.advance(200, false, [0, 1])) == {"Shrine taken": 1}, "the second notice slides when the first one ends")
	rules.offer("You hold the Sacred Site", "sacred", NoticeRules.SACRED)
	_expect(_places(rules.advance(200, false, [0, 1])) == {"You hold the Sacred Site": 0, "Shrine taken": 1}, "greater news moves what stands there")
	rules.offer("War horn from the north", "attack", NoticeRules.WARNING)
	_expect(_places(rules.advance(200, false, [0, 1])) == {"You hold the Sacred Site": 0, "Shrine taken": 1}, "a third notice takes a place that is not free")
	_expect(_places(rules.advance(200, false, [1])) == {"Shrine taken": 1}, "a raid in the first place moves its news down")
	_expect(_places(rules.advance(200, false, [0, 1])) == {"War horn from the north": 0, "Shrine taken": 1}, "news that a raid has ended comes back, or the waiting one does not come")


func _places(news: Array[Dictionary]) -> Dictionary:
	var places: Dictionary = {}
	for entry: Dictionary in news:
		places[entry["text"]] = entry["place"]
	return places


func _texts(news: Array[Dictionary]) -> Array:
	return news.map(func(entry: Dictionary) -> String: return entry["text"])


func _test_sacred() -> void:
	var asleep: Dictionary = {"phase": "neutral", "owner": -1, "wake_remaining": 61.0, "wake_total": 480.0, "remaining": 180.0, "total": 180.0}
	for owner: int in [-1, 0, 1]:
		var status: Dictionary = asleep.merged({"owner": owner, "phase": "waiting"}, true)
		_expect(SacredChip.describe(status).is_empty(), "a sleeping site does not matter, held by %d" % owner)
		status["wake_remaining"] = 60.0
		_expect(SacredChip.describe(status).get("caption") == "1:00" and SacredChip.describe(status).get("note") == "Opens", "it shows in the last minute, held by %d" % owner)
	var held: Dictionary = {"phase": "holding", "owner": 0, "wake_remaining": 0.0, "remaining": 61.0, "total": 180.0, "clock_ticking": true}
	_expect(SacredChip.describe(held)["look"] == DeckCard.Look.NORMAL, "more than a minute is not gold")
	_expect(SacredChip.describe(held.merged({"remaining": 48.0}, true))["look"] == DeckCard.Look.GOLD, "gold when you can win within a minute")
	_expect(SacredChip.describe(held.merged({"remaining": 48.0, "owner": 1}, true))["look"] == DeckCard.Look.ALARM, "red when they can")
	_expect(SacredChip.describe(held.merged({"remaining": 48.0, "clock_ticking": false}, true))["look"] == DeckCard.Look.NORMAL, "not while the clock stands")


func _test_views() -> void:
	var deck := ControlDeck.new()
	add_child(deck)
	var lane := deck.panel(&"notices") as NoticeLane
	var map := deck.panel(&"minimap") as FieldMinimap
	var news: Array = [{"text": "They reached the Imperial Age", "icon": "age_up"}, {"text": "Nobody holds the Sacred Site", "icon": "sacred"}]
	var sacred: Dictionary = {"phase": "holding", "owner": 1, "wake_remaining": 0.0, "remaining": 200.0, "total": 480.0, "clock_ticking": true}
	for screen: Vector2 in SIZES:
		deck.apply_layout(Rect2(Vector2.ZERO, screen))
		for state: Array in [["raid and bell", {"raid": {"count": "14 enemies", "where": "at 2nd town", "also": "also at your workers"}, "bell": "hide", "news": news}, 2],
				["work", {"bell": "work", "news": news}, 2], ["news", {"news": news}, 2], ["raid", {"raid": {"count": "9 enemies", "where": "at your workers"}, "news": news}, 2]]:
			lane._raid_until = 0
			var field: Dictionary = {"clock": "12:05", "sacred": sacred}
			field.merge(state[1])
			deck.refresh({"field": field})
			await get_tree().create_timer(NoticeLane.LEAVE_MSEC / 1000.0 + 0.05).timeout
			lane._raid_until = 0
			deck.refresh({"field": field})
			var shown: Array[DeckCard] = []
			for card: DeckCard in lane.cards.values():
				if card.visible:
					shown.append(card)
			var where: String = "%s at %s" % [state[0], screen]
			var narrow: bool = lane._is_narrow()
			_expect(shown.size() == (state[2] if not narrow else (2 if state[0] == "raid and bell" else 1)), "%d notices, %s" % [shown.size(), where])
			for card: DeckCard in shown + [deck.card(&"field:pause"), deck.card(&"field:sacred")]:
				var rect: Rect2 = card.get_global_rect()
				if card in shown:
					var place: Rect2 = deck.geometry["bell"] if card.id == &"field:bell" and (deck.geometry["bell"] as Rect2).has_area() else deck.geometry["notices"]
					_expect(place.grow(0.5).encloses(rect) and rect.size.x <= NoticeLane.MAX_WIDTH, "%s leaves its place, %s" % [card.id, where])
				if card.mouse_filter != Control.MOUSE_FILTER_IGNORE:
					_expect(rect.size.x >= 48.0 and rect.size.y >= 48.0, "%s is too small, %s: %s" % [card.id, where, rect.size])
				for text: String in [card.caption, "" if card.is_wordless else card.note] if card.sign == null else [card.brief]:
					var room: float = rect.size.x - (71.0 if card.sign != null else 37.0 if card.icon != null else 5.0) - 4.0
					_expect(DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x * 0.8 <= room + 0.5, "%s is cut, %s" % [text, where])
			if shown.size() == 2:
				_expect(not shown[0].get_global_rect().intersects(shown[1].get_global_rect()), "two notices overlap, %s" % where)
			for id: StringName in NoticeLane.NEWS:
				_expect(lane.cards[id].mouse_filter == Control.MOUSE_FILTER_STOP, "news lets touches through")
		# The diamond: its corners belong to the field, its middle to the map.
		var box: Rect2 = deck.geometry["minimap"]
		_expect(map.is_inside(box.get_center()) and not map.is_inside(box.position + Vector2(8, 8)) and not map.world_at(box.position + Vector2(8, 8)).is_finite(), "the corners are not the map, %s" % screen)
		_expect(not deck.owns_point(box.position + Vector2(8, 8)) and deck.owns_point(box.get_center()), "the corners take touches, %s" % screen)
		_expect(deck.owns_point(Vector2(box.get_center().x, box.end.y + 1.0)) and deck.owns_point(Vector2(box.get_center().x, box.end.y + 7.0)) \
			and not deck.owns_point(Vector2(box.get_center().x, box.end.y + FieldMinimap.SLIP_REACH + 3.0)), "a thumb that slips off the diamond misses it, or the ground below is not the field's, %s" % screen)
		# Its right corner is thin: beside it, up and down, a thumb still means it.
		var corner := Vector2(box.end.x, box.get_center().y)
		_expect([Vector2(-3, -11), Vector2(-3, 11), Vector2(5, -11)].all(func(aside: Vector2) -> bool: return deck.owns_point(corner + aside)), "a thumb beside the right corner is on the field, %s" % screen)
		# But an enemy there is meant himself.
		var finder: Callable = map.enemy_at
		map.enemy_at = func(_point: Vector2) -> bool: return true
		_expect(not deck.owns_point(Vector2(box.get_center().x, box.end.y + 7.0)) and deck.owns_point(box.get_center()), "beside the diamond an enemy is not meant, %s" % screen)
		map.enemy_at = finder
		# A drop there lands on the nearest edge.
		var beside: Vector2 = box.position + box.size * 0.25 - Vector2(box.size.y, box.size.x).normalized() * 5.0
		_expect(map.world_at(beside).is_finite() and map.world_at(beside).distance_to(map.world_at(box.position + box.size * 0.26)) < 500.0, "a drop just beside the diamond is lost, %s" % screen)
		for spot: Vector2 in [box.get_center(), box.get_center() + Vector2(20, 9), box.get_center() - Vector2(31, 5)]:
			_expect((map.spot_of(map.world_at(spot)) + box.position).distance_to(spot) < 0.1, "a place on the map does not lead back, %s" % screen)
		var up: Vector2 = map.world_at(box.get_center() - Vector2(0, 10)) - map.world_at(box.get_center())
		_expect(absf(up.x) < 0.1 and up.y < 0.0, "up on the map must be up on the screen")
	deck.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
