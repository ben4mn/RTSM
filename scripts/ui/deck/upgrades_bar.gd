class_name UpgradesBar
extends DeckBar
## The next age, then what can be researched, each named by its effect, then
## one card for each building that is still missing for more of them.
## Orders go to `upgrades:*`. Two rows; when they do not fit, they slide
## sideways and a cut card shows that there is more.
## While the bar is open no card moves: one that is done says so in its place,
## and new ones come at the end. The order settles when it opens again.

const ROWS := 2
## The next age takes this many places of both rows.
const AGE_COLUMNS := 2
const AGE := &"upgrades:age"
## An age that comes with a plan has a card for each, under its own name.
const PLAN := "upgrades:age:"
const HEAD_HEIGHT := 32.0
## Between the two, where a phone has the room for it.
const PLAN_GAP := 8.0
## How much of the cut card one sees.
const PEEK := 0.45
## Badges stand a little above their card.
const HEADROOM := 6.0
const SETTLE_MSEC := 200
## Card of a building that is needed first: this and its type.
const SITE := "upgrades:site_"
## Buildings that make upgrades, in the order of their cards.
const SITES: Array[BuildingData.BuildingType] = [
	BuildingData.BuildingType.RESOURCE_CAMP, BuildingData.BuildingType.BLACKSMITH, BuildingData.BuildingType.BARRACKS,
	BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE,
]

var _window: Control
var _sheet: Control
## Upgrade ids in the order shown.
var _shown: Array[StringName] = []
var _places: Dictionary = {}
var _with_age: bool = true
## The next age is bought with a plan: its card is only the heading of theirs.
var _with_plans: bool = false
## The width of a card as long as the bar is open; 0 while it is closed.
var _width: float = 0.0
var _slide: float = 0.0
var _slide_limit: float = 0.0
var _finger_x: float = 0.0
var _bar_finger: int = DeckCard.NO_FINGER
var _line: String = ""


func build() -> void:
	_window = Control.new()
	_window.name = "Window"
	_window.clip_contents = true
	_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_window)
	_sheet = Control.new()
	_sheet.name = "Sheet"
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window.add_child(_sheet)
	add_card(AGE, {"layout": DeckCard.Layout.TEXT, "hold": DeckCard.Hold.ONCE})
	for plan: Dictionary in Plans.choices(TechData.PLAN_AGE):
		add_card(StringName(PLAN + plan["plan"]), {"layout": DeckCard.Layout.TALL, "hold": DeckCard.Hold.ONCE, "caption": plan["name"], "visible": false})
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		_add_sliding(StringName("upgrades:" + str(definition["id"])), {"layout": DeckCard.Layout.TEXT, "hold": DeckCard.Hold.ONCE})
	for type: int in SITES:
		_add_sliding(StringName(SITE + str(type)), {})


func _add_sliding(id: StringName, state: Dictionary) -> void:
	var card: DeckCard = add_card(id, state.merged({"draggable": true, "slides": true}))
	card.acted.disconnect(order.emit)
	card.acted.connect(_on_card)
	card.reparent(_sheet, false)
	card.hide()


func layout(geo: Dictionary) -> void:
	var columns: int = geo["columns"]
	var counts: Array[int] = [columns, columns]
	_places = DeckGeometry.bar(geo, counts)
	place(_places["area"])
	line_rect = _places["line"]
	_width = 0.0
	_arrange()


func refresh(snapshot: Dictionary) -> void:
	var fresh_start: bool = not is_visible_in_tree()
	if fresh_start:
		_shown.clear()
		_width = 0.0
		_slide = 0.0
	var upgrades: Dictionary = snapshot.get("upgrades", {})
	var age: Dictionary = upgrades.get("age", {})
	if fresh_start or _shown.is_empty():
		_with_age = not age.get("last", false)
	_refresh_age(age)
	var shown: Array[StringName] = []
	for row: Dictionary in upgrades.get("rows", []):
		var id := StringName("upgrades:" + str(row["id"]))
		shown.append(id)
		var card: DeckCard = cards[id]
		card.caption = row["who"]
		card.look = DeckCard.Look.NORMAL
		card.star = row["id"] == upgrades.get("star", "")
		card.note = row["effect"]
		var running: bool = row["progress"] >= 0.0
		card.cost = {} if running else row["cost"]
		card.missing = row["missing"]
		card.need = "%d s" % row["left"] if running else ""
		card.progress = row["progress"]
		card.accessibility_name = "%s %s" % [row["who"], row["effect"]]
	for site: Dictionary in upgrades.get("sites", []):
		var id := StringName(SITE + str(site["type"]))
		shown.append(id)
		var card: DeckCard = cards[id]
		card.apply(BuildBar.needed_state(site["type"], site["cost"], site["missing"], site["progress"]))
		card.need = "1 upgrade" if site["count"] == 1 else "%d upgrades" % site["count"]
		card.accessibility_name = "%s, %s" % [card.caption, card.need]
	var all: Array[StringName] = _shown.duplicate()
	for id: StringName in _shown:
		if id not in shown:
			_retire(cards[id], String(id).get_slice(":", 1) in upgrades.get("done", []) or String(id).begins_with(SITE))
	for id: StringName in shown:
		if id not in all:
			all.append(id)
			# A thumb on its way down must not buy the card that has just come.
			if not _shown.is_empty():
				cards[id].ignore_presses(SETTLE_MSEC)
	if all != _shown or fresh_start:
		if _shown.is_empty():
			_width = 0.0
		_shown = all
		_arrange()
	_line = "Everything is researched" if shown.is_empty() and not _with_age and not upgrades.is_empty() and bool(is_visible_in_tree()) else ""


## It keeps its place. What is not done has lost its building.
func _retire(card: DeckCard, done: bool) -> void:
	card.look = DeckCard.Look.GREY
	card.star = false
	card.plus = false
	card.cost = {}
	card.missing = {}
	card.progress = -1.0
	if done and card.layout == DeckCard.Layout.CARD:
		card.note = "Done"
		card.need = ""
	elif done:
		card.need = "Done"


func order_of(id: StringName) -> StringName:
	return BuildBar.id_of(int(String(id).trim_prefix(SITE))) if String(id).begins_with(SITE) else id


## The cards lie on a sheet that slides: the whole bar takes the finger.
func _touch_rects() -> Array[Rect2]:
	return [Rect2(Vector2.ZERO, size)]


func line_text() -> String:
	return _line


## An age that comes with a plan is bought by either of its two cards.
func highlight(id: StringName) -> bool:
	for key: StringName in cards:
		cards[key].pointed = key == id if id != AGE or not _with_plans else String(key).begins_with(PLAN)
	return cards.has(id)


func _refresh_age(age: Dictionary) -> void:
	var card: DeckCard = cards[AGE]
	card.visible = not age.is_empty() and _with_age
	_refresh_plans(age if card.visible else {})
	if card.visible and age.get("last", false):
		_retire(card, true)
		card.need = "Done"
	if not card.visible or age.get("last", false):
		return
	var running: bool = age["progress"] >= 0.0
	card.caption = age["name"]
	card.accessibility_name = "%s: %s" % [age["name"], age["brings"]]
	if _with_plans:
		var blocked: bool = age["need"] != "" and not running
		card.apply({"cost": {}, "missing": {}, "need": "", "progress": -1.0, "note": age["need"] if blocked else _fitting(age["brings"], card.size.x - 6.0),
			"look": DeckCard.Look.GREY if blocked else DeckCard.Look.NORMAL})
		return
	card.apply({"cost": {} if running else age["cost"], "missing": age["missing"], "need": "Ready in %d s" % age["left"] if running else age["need"],
		"progress": age["progress"], "note": age["brings"], "look": DeckCard.Look.GOLD if age["ready"] else DeckCard.Look.NORMAL})


## "Archers, Riders, 9 upgrades", without its end where that would be cut.
static func _fitting(brings: String, room: float) -> String:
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
		cards[AGE].ignore_presses(SETTLE_MSEC)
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
	if _places.is_empty():
		return
	var slots: Array[Rect2] = _places["slots"]
	var all: Rect2 = _places["cards"]
	var columns: int = slots.size() / ROWS
	var from: int = AGE_COLUMNS if _with_age else 0
	var age: Rect2 = slots[0].merge(slots[columns + AGE_COLUMNS - 1])
	var heading: float = HEAD_HEIGHT if _with_plans else age.size.y
	cards[AGE].place(Rect2(age.position, Vector2(age.size.x, heading)))
	var gap: float = clampf(age.size.x - 2.0 * DeckGeometry.SLOT_MIN, 0.0, PLAN_GAP)
	var half := Vector2((age.size.x - gap) * 0.5, age.size.y - HEAD_HEIGHT - DeckGeometry.LINE_GAP)
	var plans: Array = _plan_cards()
	for index: int in plans.size():
		cards[plans[index]].place(Rect2(Vector2(age.position.x + index * (half.x + gap), age.end.y - half.y), half))
	var view := Rect2(slots[from].position, all.end - slots[from].position)
	_window.global_position = view.position - Vector2(0, HEADROOM)
	_window.size = view.size + Vector2(0, HEADROOM)
	var needed: int = ceili(float(_shown.size()) / float(ROWS))
	var fitting: int = columns - from
	if _width == 0.0:
		_width = _cut_width(view.size.x, fitting) if needed > fitting else slots[0].size.x
	var width: float = _width
	var step: float = width + DeckGeometry.GAP
	_slide_limit = maxf(0.0, step * needed - DeckGeometry.GAP - view.size.x) if needed > fitting else 0.0
	# Beyond the last card the map is free.
	var area: Rect2 = _places["area"]
	size.x = area.size.x - step * maxi(0, fitting - needed)
	_sheet.position = Vector2.ZERO
	for id: StringName in cards:
		if id != AGE and id not in _shown and not String(id).begins_with(PLAN):
			cards[id].hide()
	# Down the first column, then the next: the first ones never need a slide.
	for index: int in _shown.size():
		var at := Vector2(float(index / ROWS) * step, HEADROOM + float(index % ROWS) * (slots[0].size.y + DeckGeometry.GAP))
		cards[_shown[index]].place(Rect2(_window.global_position + at, Vector2(width, slots[0].size.y)))
	_slide_to(_slide)


## Cards a little narrower than a place, or wider where they are as narrow as
## a finger allows, so that the last one is cut and tells there is more.
static func _cut_width(room: float, fitting: int) -> float:
	var narrower: float = (room - DeckGeometry.GAP * fitting) / (fitting + PEEK)
	if narrower >= DeckGeometry.SLOT_MIN:
		return narrower
	return (room - DeckGeometry.GAP * (fitting - 1)) / (fitting - 1 + PEEK)


func _slide_to(offset: float) -> void:
	_slide = clampf(offset, 0.0, _slide_limit)
	_sheet.position.x = -_slide
	for id: StringName in _shown:
		var card: DeckCard = cards[id]
		card.visible = card.is_held() or (card.position.x + card.size.x > _slide and card.position.x < _slide + _window.size.x)


func _on_card(id: StringName, args: Dictionary) -> void:
	match args["kind"]:
		&"drag_start":
			_finger_x = args["position"].x
		&"drag_move":
			_slide_to(_slide + _finger_x - args["position"].x)
			_finger_x = args["position"].x
		&"tap", &"hold":
			order.emit(id, args)


## A finger between two cards slides them as well.
func _gui_input(event: InputEvent) -> void:
	super(event)
	if event is InputEventScreenTouch:
		if event.pressed and _bar_finger == DeckCard.NO_FINGER:
			_bar_finger = event.index
		elif not event.pressed and event.index == _bar_finger:
			_bar_finger = DeckCard.NO_FINGER
	elif event is InputEventScreenDrag and event.index == _bar_finger:
		_slide_to(_slide - event.relative.x)
