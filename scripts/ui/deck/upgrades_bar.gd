class_name UpgradesBar
extends DeckBar
## Eight upgrades, each in one place for the whole match: a thumb finds them
## blind. What follows an upgrade stands where that one was, and what cannot be
## bought says why in its place. The two plans of the next age stand above the
## row, at the side of the right thumb, while it can be chosen; in the first age
## they are the whole bar. Orders go to `upgrades:*`.
## `snapshot["upgrades"]`: age (UpgradeOrders._describe_age), lines (_describe_line), star.

## No card: the next age as such. A mark on it lights both its plans.
const AGE := &"upgrades:age"
const PLAN := "upgrades:age:"
const DONE_ICON: Texture2D = preload("res://assets/ui/icons/check.svg")
const TICK := 14.0

var _heading := Heading.new()
## The age whose plans are there, 0 without any.
var _age: int = 0
## How long that will take, 0 once it runs.
var _age_seconds: int = 0
## Nothing but the next age can be bought in the first one.
var _only_age: bool = false
var _geo: Dictionary = {}
## Card -> the order a tap on it is now.
var _orders: Dictionary[StringName, StringName] = {}
var _done: Dictionary[StringName, bool] = {}
## Card whose place is still empty -> what stands there, and when.
var _later: Dictionary[StringName, String] = {}


func build() -> void:
	for age: int in TechData.AGE_PLANS:
		for plan: Dictionary in Plans.choices(age):
			add_card(StringName(PLAN + plan["plan"]), {"layout": DeckCard.Layout.TALL, "hold": DeckCard.Hold.ONCE, "caption": plan["name"], "visible": false})
	for id: StringName in UpgradeOrders.LINES:
		add_card(id, {"layout": DeckCard.Layout.TEXT, "hold": DeckCard.Hold.ONCE, "draw_extra": _draw_tick})
	add_child(_heading)


func layout(geo: Dictionary) -> void:
	_geo = geo
	_arrange()


func refresh(snapshot: Dictionary) -> void:
	var upgrades: Dictionary = snapshot.get("upgrades", {})
	if not upgrades.has("lines"):
		return
	var only_age: bool = upgrades["lines"].is_empty()
	var age: Dictionary = upgrades["age"]
	var open: int = age["target"] if not age.has("last") and (age["need"] == "" or age["progress"] >= 0.0) else 0
	if only_age != _only_age or open != _age:
		_only_age = only_age
		_age = open
		_arrange()
	for id: StringName in cards:
		if only_age or not UpgradeOrders.LINES.has(id):
			cards[id].visible = id in _plan_cards()
	for line: Dictionary in upgrades["lines"]:
		_refresh_line(cards[line["id"]], line)
		cards[line["id"]].star = line["id"] == upgrades.get("star", &"")
	_refresh_plans(age)


## How long they take, where that has no room beside the prices.
func line_text() -> String:
	var parts := PackedStringArray()
	var timed: Array = cards.values().filter(func(card: DeckCard) -> bool: return card.visible and card.seconds > 0)
	if not timed.all(func(card: DeckCard) -> bool: return card.shows_seconds()):
		var times: Array = timed.map(func(card: DeckCard) -> int: return card.seconds)
		parts.append("Each takes %s s" % (str(times.min()) if times.min() == times.max() else "%d to %d" % [times.min(), times.max()]))
	if _age_seconds > 0:
		parts.append("%s%s %d s" % [DeckWords.AGES[_age], " takes" if parts.is_empty() else "", _age_seconds])
	return ", ".join(parts)


func empty_line(id: StringName) -> String:
	return _later.get(id, "")


func _bands() -> Array[Array]:
	return [[] if _only_age else UpgradeOrders.LINES.keys(), _plan_cards()]


func order_of(id: StringName) -> StringName:
	return _orders.get(id, id)


func _refresh_line(card: DeckCard, line: Dictionary) -> void:
	const STEP := UpgradeOrders.Step
	card.seconds = line["seconds"] if line["step"] in [STEP.OPEN, STEP.BUSY] else 0
	var step: int = line["step"]
	var type: int = line["type"]
	var building: String = DeckWords.building(type)
	var state: Dictionary = {"caption": line["who"], "note": line["effect"], "cost": line["cost"], "missing": line["missing"], "need": "",
		"progress": line["progress"], "plus": false, "visible": true, "look": DeckCard.Look.NORMAL}
	match step:
		STEP.DONE:
			state.merge({"look": DeckCard.Look.GREY, "cost": {}, "missing": {}}, true)
		STEP.LATER:
			state["visible"] = false
		STEP.BUILD:
			state.merge({"note": BuildBar.caption_of(type), "plus": true}, true)
		STEP.COMING:
			state.merge({"note": BuildBar.caption_of(type), "need": "Coming", "look": DeckCard.Look.GREY}, true)
		STEP.RUNNING:
			state["need"] = "%d s" % line["left"]
	var order: StringName = BuildBar.id_of(type) if step == STEP.BUILD else StringName("upgrades:" + line["research"])
	if _orders.get(card.id, order) != order:
		card.turned()
	_orders[card.id] = order
	_done[card.id] = step == STEP.DONE
	_later[card.id] = UpgradeOrders.comes(line) if step == STEP.LATER else ""
	card.apply(state)
	card.accessibility_name = "%s %s%s" % [line["who"], line["effect"], {STEP.DONE: ", done", STEP.BUILD: ", needs a %s" % building}.get(step, "")]


func _draw_tick(card: DeckCard) -> void:
	if _done.get(card.id, false):
		var at := Vector2((card.size.x - TICK) * 0.5, card.size.y - TICK - 1.0)
		card.draw_texture_rect(DONE_ICON, Rect2(at, Vector2.ONE * TICK), false, Color(DeckCard.MINT, 0.8))


## The next age is bought by either of its two plans.
func highlight(id: StringName) -> bool:
	var plans: Array[StringName] = _plan_cards()
	for key: StringName in cards:
		cards[key].pointed = key == id or id == AGE and key in plans
	return cards.has(id) or id == AGE


## The one that was taken keeps its place and shows the time, the other goes
## quiet. The price is the same for both and stands once above them.
func _refresh_plans(age: Dictionary) -> void:
	_age_seconds = age["seconds"] if _age > 0 and age["progress"] < 0.0 else 0
	if _age == 0:
		_heading.tell("", {}, {})
		return
	var running: bool = age["progress"] >= 0.0
	_heading.tell(age["name"], {} if running else age["cost"], age["missing"])
	for plan: Dictionary in age["plans"]:
		var card: DeckCard = cards[StringName(PLAN + plan["plan"])]
		var taken: bool = running and age["plan"] == plan["plan"]
		card.icon = _picture(plan["plan"])
		card.note = "" if taken else plan["short"]
		card.need = "Ready in %d s" % age["left"] if taken else ""
		card.cost = {} if running else age["cost"]
		card.missing = age["missing"]
		card.ring = age["progress"] if taken else -1.0
		card.accessibility_name = "%s, %s%s" % [plan["name"], Plans.in_a_sentence(plan["short"]), ", not chosen" if running and not taken else ""]
		card.look = DeckCard.Look.GREY if running and not taken else (DeckCard.Look.GOLD if age["ready"] else DeckCard.Look.NORMAL)


## The cards of the plans that can be chosen now.
func _plan_cards() -> Array[StringName]:
	var ids: Array[StringName] = []
	for plan: Dictionary in Plans.choices(_age):
		ids.append(StringName(PLAN + plan["plan"]))
	return ids


static func _picture(plan: String) -> Texture2D:
	return load(UnitData.get_unit_icon_path(TechData.PLAN_MEN[plan]["kind"], 0)) if TechData.PLAN_MEN.has(plan) else BuildBar.icon_of(BuildingData.BuildingType.TOWN_CENTER)


func _arrange() -> void:
	if _geo.is_empty():
		return
	var plans: Array[StringName] = _plan_cards()
	var places: Dictionary = DeckGeometry.upgrades(_geo, 0 if _only_age else UpgradeOrders.LINES.size(), plans.size())
	var slots: Array[Rect2] = places["slots"]
	take_places(places)
	var ids: Array = UpgradeOrders.LINES.keys()
	for index: int in slots.size():
		cards[ids[index]].place(slots[index])
	for index: int in plans.size():
		cards[plans[index]].place(places["plans"][index])
	_heading.position = (places["heading"] as Rect2).position - global_position
	_heading.size = (places["heading"] as Rect2).size


## The name of the next age and its price, on a plate like the sentence: no button.
class Heading extends Control:
	const LETTERS := 14
	const SIDE := 11.0
	const PADDING := 5.0
	var _title: String = ""
	var _cost: Dictionary = {}
	var _missing: Dictionary = {}

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func tell(title: String, cost: Dictionary, missing: Dictionary) -> void:
		if title != _title or cost != _cost or missing != _missing:
			_title = title
			_cost = cost.duplicate()
			_missing = missing.duplicate()
			queue_redraw()

	func _draw() -> void:
		if _title.is_empty():
			return
		var kinds: Array = ["food", "wood", "gold"].filter(func(kind: String) -> bool: return int(_cost.get(kind, 0)) > 0)
		var x: float = size.x - PADDING
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color(KingdomTheme.INK_PANEL, 0.86)
		plate.set_corner_radius_all(7)
		draw_style_box(plate, Rect2(0, 0, size.x, size.y - 2.0))
		for index: int in range(kinds.size() - 1, -1, -1):
			var amount: String = str(int(_cost[kinds[index]]))
			x -= DeckCard._text_width(amount, LETTERS)
			_write(amount, x, DeckCard.LACK if _missing.has(kinds[index]) else KingdomTheme.PARCHMENT)
			x -= SIDE + 1.0
			draw_texture_rect(CommandIcons.get_icon(kinds[index]), Rect2(x, (size.y - SIDE) * 0.5 - 1.0, SIDE, SIDE), false)
			x -= 5.0
		_write(_title, x - DeckCard._text_width(_title, LETTERS), KingdomTheme.PARCHMENT)

	func _write(text: String, x: float, color: Color) -> void:
		draw_string(DeckCard.FACE, Vector2(x, size.y * 0.5 + 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS, color)
