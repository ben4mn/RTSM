class_name UpgradesBar
extends DeckBar
## Twelve upgrades and the next age, each in one place for the whole match: a
## thumb finds them blind. What follows an upgrade stands where that one was,
## and what cannot be bought says why in its place. Orders go to `upgrades:*`.
## `snapshot["upgrades"]`: age (UpgradeOrders._describe_age), lines (_describe_line), star.

## The next age takes this many columns, beside the pad.
const AGE_COLUMNS := 2
const AGE := &"upgrades:age"
## An age that comes with a plan has a card for each, under its own name.
const PLAN := "upgrades:age:"
const HEAD_HEIGHT := 32.0
## Between the two, where a phone has the room for it.
const PLAN_GAP := 8.0
const DONE_ICON: Texture2D = preload("res://assets/ui/icons/check.svg")
const TICK := 18.0

## The next age is bought with a plan: its card is only the heading of theirs.
var _with_plans: bool = false
## Nothing but the next age can be bought in the first one.
var _only_age: bool = false
var _slots: Dictionary = {}
var _columns: int = DeckGeometry.WIDE_COLUMNS
## Card -> the order a tap on it is now.
var _orders: Dictionary[StringName, StringName] = {}
var _done: Dictionary[StringName, bool] = {}


func build() -> void:
	add_card(AGE, {"layout": DeckCard.Layout.TEXT, "hold": DeckCard.Hold.ONCE})
	for plan: Dictionary in Plans.choices(TechData.PLAN_AGE):
		add_card(StringName(PLAN + plan["plan"]), {"layout": DeckCard.Layout.TALL, "hold": DeckCard.Hold.ONCE, "caption": plan["name"], "visible": false})
	for id: StringName in UpgradeOrders.LINES:
		add_card(id, {"layout": DeckCard.Layout.TEXT, "hold": DeckCard.Hold.ONCE, "draw_extra": _draw_tick})


func layout(geo: Dictionary) -> void:
	_columns = DeckGeometry.upgrade_columns(geo)
	var counts: Array[int] = []
	for row: int in 1 + UpgradeOrders.LINES.size() / (_columns - AGE_COLUMNS):
		if row * (_columns - AGE_COLUMNS) < UpgradeOrders.LINES.size():
			counts.append(_columns)
	_slots = DeckGeometry.bar(geo, counts, _columns)
	_arrange()


func refresh(snapshot: Dictionary) -> void:
	var upgrades: Dictionary = snapshot.get("upgrades", {})
	if not upgrades.has("lines"):
		return
	var only_age: bool = upgrades["lines"].is_empty()
	_refresh_age(upgrades["age"])
	for id: StringName in UpgradeOrders.LINES:
		# In an open bar they come where the map was.
		if not only_age and not cards[id].visible and cards[AGE].is_settled():
			cards[id].ignore_presses(ControlDeck.LEAVE_MSEC)
		cards[id].visible = not only_age
	for line: Dictionary in upgrades["lines"]:
		_refresh_line(cards[line["id"]], line)
		cards[line["id"]].star = line["id"] == upgrades.get("star", &"")
	if only_age != _only_age:
		_only_age = only_age
		_arrange()


func order_of(id: StringName) -> StringName:
	return _orders.get(id, id)


func _refresh_line(card: DeckCard, line: Dictionary) -> void:
	const STEP := UpgradeOrders.Step
	var step: int = line["step"]
	var type: int = line["type"]
	var building: String = DeckWords.building(type)
	var state: Dictionary = {"caption": line["who"], "note": line["effect"], "cost": line["cost"], "missing": line["missing"], "need": "",
		"progress": line["progress"], "plus": false, "look": DeckCard.Look.NORMAL}
	match step:
		STEP.DONE:
			state.merge({"look": DeckCard.Look.GREY, "cost": {}, "missing": {}}, true)
		STEP.LATER:
			state.merge({"look": DeckCard.Look.EMPTY, "note": DeckWords.AGES[line["age"]], "cost": {}, "missing": {}}, true)
		STEP.BUILD:
			state.merge({"note": BuildBar.caption_of(type), "plus": true}, true)
		STEP.COMING:
			state.merge({"note": BuildBar.caption_of(type), "need": "Coming", "look": DeckCard.Look.GREY}, true)
		STEP.RUNNING:
			state["need"] = "%d s" % line["left"]
		STEP.BUSY:
			state.merge({"need": "%s busy, %d s" % [BuildBar.caption_of(type), line["left"]], "look": DeckCard.Look.GREY}, true)
		STEP.NO_TOWN:
			state.merge({"need": "No town", "look": DeckCard.Look.GREY}, true)
	var order: StringName = BuildBar.id_of(type) if step == STEP.BUILD else StringName("upgrades:" + line["research"])
	if _orders.get(card.id, order) != order:
		card.turned()
	_orders[card.id] = order
	_done[card.id] = step == STEP.DONE
	card.apply(state)
	card.accessibility_name = "%s %s%s" % [line["who"], line["effect"], {STEP.DONE: ", done", STEP.LATER: ", not yet", STEP.BUILD: ", needs a %s" % building}.get(step, "")]


func _draw_tick(card: DeckCard) -> void:
	if _done.get(card.id, false):
		var at := Vector2((card.size.x - TICK) * 0.5, card.size.y - TICK - 5.0)
		card.draw_texture_rect(DONE_ICON, Rect2(at, Vector2.ONE * TICK), false, Color(DeckCard.MINT, 0.8))


## An age that comes with a plan is bought by either of its two cards.
func highlight(id: StringName) -> bool:
	for key: StringName in cards:
		cards[key].pointed = key == id if id != AGE or not _with_plans else String(key).begins_with(PLAN)
	return cards.has(id)


func _refresh_age(age: Dictionary) -> void:
	var card: DeckCard = cards[AGE]
	_refresh_plans(age)
	if age.get("last", false):
		card.apply({"look": DeckCard.Look.EMPTY, "note": "", "cost": {}, "missing": {}, "need": "", "progress": -1.0})
		card.accessibility_name = "No further age"
		return
	var running: bool = age["progress"] >= 0.0
	card.caption = age["name"]
	card.accessibility_name = "%s: %s" % [age["name"], age["brings"]]
	if _with_plans:
		var blocked: bool = age["need"] != "" and not running
		card.apply({"cost": {}, "missing": {}, "need": "", "progress": -1.0, "note": age["need"] if blocked else fitting(age["brings"], card.size.x - 6.0),
			"look": DeckCard.Look.GREY if blocked else DeckCard.Look.NORMAL})
		return
	card.apply({"cost": {} if running else age["cost"], "missing": age["missing"], "need": "Ready in %d s" % age["left"] if running else age["need"],
		"progress": age["progress"], "note": age["brings"], "look": DeckCard.Look.GOLD if age["ready"] else DeckCard.Look.NORMAL})


## "Archers, Riders, 9 upgrades", without its end where that would be cut.
static func fitting(brings: String, room: float) -> String:
	while ", " in brings and DeckCard._text_width(brings, DeckCard.TEXT_MIN) * 0.8 > room:
		brings = brings.left(brings.rfind(", "))
	return brings


## Two cards where one stands for another age. The one that was taken keeps its
## place and shows the time, the other goes quiet.
func _refresh_plans(age: Dictionary) -> void:
	var plans: Array = age.get("plans", [])
	if plans.is_empty() == _with_plans:
		_with_plans = not plans.is_empty()
		cards[AGE].inert = _with_plans
		cards[AGE].turned()
		_arrange()
	for id: StringName in _plan_cards():
		cards[id].visible = _with_plans
	for plan: Dictionary in plans:
		var card: DeckCard = cards[StringName(PLAN + plan["plan"])]
		var running: bool = age["progress"] >= 0.0
		var taken: bool = running and age["plan"] == plan["plan"]
		card.icon = _picture(plan["plan"])
		card.note = "" if taken else plan["short"]
		card.cost = {} if running else age["cost"]
		card.missing = age["missing"]
		card.need = "Ready in %d s" % age["left"] if taken else ""
		card.ring = age["progress"] if taken else -1.0
		card.accessibility_name = "%s, %s%s" % [plan["name"], Plans.in_a_sentence(plan["short"]), ", not chosen" if running and not taken else ""]
		card.look = DeckCard.Look.GREY if running and not taken else (DeckCard.Look.GOLD if age["ready"] else DeckCard.Look.NORMAL)


func _plan_cards() -> Array:
	return cards.keys().filter(func(id: StringName) -> bool: return String(id).begins_with(PLAN))


static func _picture(plan: String) -> Texture2D:
	return load(UnitData.get_unit_icon_path(UnitData.UnitType.CAVALRY, 0)) if plan == "raiders" else BuildBar.icon_of(BuildingData.BuildingType.TOWN_CENTER)


func _arrange() -> void:
	if _slots.is_empty():
		return
	var slots: Array[Rect2] = _slots["slots"]
	var beside: int = _columns - AGE_COLUMNS
	var free: Array[Rect2] = []
	var of_age: Array[Rect2] = []
	for index: int in slots.size():
		(free if index % _columns < beside else of_age).append(slots[index])
	take_places(_slots, of_age if _only_age else slots)
	var ids: Array = UpgradeOrders.LINES.keys()
	for index: int in ids.size():
		cards[ids[index]].place(free[index])
	var age: Rect2 = of_age[0].merge(of_age[-1])
	cards[AGE].place(Rect2(age.position, Vector2(age.size.x, HEAD_HEIGHT if _with_plans else age.size.y)))
	var gap: float = clampf(age.size.x - 2.0 * DeckGeometry.SLOT_MIN, 0.0, PLAN_GAP)
	var half := Vector2((age.size.x - gap) * 0.5, age.size.y - HEAD_HEIGHT - DeckGeometry.LINE_GAP)
	var plans: Array = _plan_cards()
	for index: int in plans.size():
		cards[plans[index]].place(Rect2(Vector2(age.position.x + index * (half.x + gap), age.end.y - half.y), half))
