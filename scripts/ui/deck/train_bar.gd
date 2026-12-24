class_name TrainBar
extends DeckBar
## Buys soldiers and villagers from anywhere. Orders go to `train:*`.
## `snapshot["train"]`: offers {UnitType: TrainOffers offer}, answer (the star),
## fresh (ids that came with the last age), news (one of them was never seen), hire (HireOrders.describe), line,
## meet ("", "town", "army" or "here").

const STATE := TrainOffers.State
const CARDS: Array[Array] = [
	[&"train:villager", UnitData.UnitType.VILLAGER],
	[&"train:infantry", UnitData.UnitType.INFANTRY],
	[&"train:archer", UnitData.UnitType.ARCHER],
	[&"train:cavalry", UnitData.UnitType.CAVALRY],
	[&"train:siege", UnitData.UnitType.SIEGE],
]
## One soldier for gold, the last place.
const FREE := &"train:hire"
## The ring round his price runs down in steps this large.
const RING_STEP := 1.0 / 60.0
const MEET := &"train:meet"
const MEET_WORDS: Dictionary[String, String] = {"town": "At town", "army": "At army", "here": "At flag"}
## What the margins and the queue number take from the line of the name.
const NAME_MARGIN := 15.0
## The part of it for the queue number, free on a card that never has one.
const NUMBER := 9.0
## A name may be drawn this much narrower and still read well.
const NAME_SQUEEZE := 0.85

var _line: String = ""
## How much of the wait for a lower price of Hire is left; below 0 it is the lowest.
var _falls: float = -1.0
## Unit card -> the card of the building it stands for now.
var _needs: Dictionary[StringName, StringName] = {}


func build() -> void:
	var row: Array[StringName] = []
	for entry: Array in CARDS:
		add_card(entry[0], {"caption": DeckWords.PLAIN[entry[1]][0], "hold": DeckCard.Hold.REPEAT, "look": DeckCard.Look.GREY})
		row.append(entry[0])
	add_card(MEET, {"caption": "Meet", "draggable": true, "icon": CommandIcons.get_icon("rally"), "visible": false,
		"tooltip_text": "Where new soldiers go. Drag it to a place on the map."})
	add_card(FREE, {"caption": "Hire", "hold": DeckCard.Hold.ONCE, "visible": false, "draw_extra": _draw_hire, "price_margin": 3.0,
		"icon": load(UnitData.get_unit_icon_path(Hire.kind_of(0), 0))})
	row.append_array([MEET, FREE])
	rows = [row]


func refresh(snapshot: Dictionary) -> void:
	var data: Dictionary = snapshot.get("train", {})
	var meet: String = data.get("meet", "")
	cards[MEET].visible = not meet.is_empty()
	cards[MEET].note = MEET_WORDS.get(meet, "")
	cards[MEET].accessibility_name = "Meet: %s" % cards[MEET].note
	_line = data.get("line", "")
	if not data.has("offers"):
		return
	for entry: Array in CARDS:
		var card: DeckCard = cards[entry[0]]
		card.visible = data["offers"][entry[1]]["state"] != STATE.AGE
		card.fresh = entry[0] in data.get("fresh", [])
		card.apply(card_state(data["offers"][entry[1]]))
		_needs.erase(entry[0])
		if data["offers"][entry[1]]["state"] == STATE.BUILD:
			_needs[entry[0]] = BuildBar.id_of(data["offers"][entry[1]]["kind"])
		card.star = data["answer"].get("type", -1) == entry[1]
	_refresh_hire(data.get("hire", {}), FREE in data.get("fresh", []))


func _refresh_hire(hire: Dictionary, fresh: bool) -> void:
	var card: DeckCard = cards[FREE]
	card.visible = not hire.is_empty()
	if hire.is_empty():
		return
	var refused: bool = hire["refusal"] != ""
	card.apply({"fresh": fresh, "note": hire["note"], "look": DeckCard.Look.GREY if refused else DeckCard.Look.NORMAL,
		"icon": load(UnitData.get_unit_icon_path(hire["kind"], 0)), "badge": str(hire["coming"].size()) if not hire["coming"].is_empty() else "",
		"cost": {"gold": hire["price"]}, "missing": hire["missing"],
		"progress": 1.0 - hire["coming"][0]["left"] / Hire.ARRIVAL_SECONDS if not hire["coming"].is_empty() else -1.0})
	card.accessibility_name = "Hire a %s" % DeckWords.unit(hire["kind"])
	var falls: float = snappedf(hire["falls"], RING_STEP) if not refused else -1.0
	if falls != _falls:
		_falls = falls
		card.queue_redraw()


## A gold line inside the edge tells him from the card that trains the same
## soldier. While his price is up, a thin ring round it runs down.
func _draw_hire(card: DeckCard) -> void:
	var grey: bool = card.look == DeckCard.Look.GREY
	var edge := StyleBoxFlat.new()
	edge.draw_center = false
	edge.border_color = Color(KingdomTheme.GOLD, 0.35 if grey else 0.8)
	edge.set_border_width_all(1)
	edge.set_corner_radius_all(7)
	card.draw_style_box(edge, Rect2(Vector2.ZERO, card.size).grow(-2.5))
	if _falls < 0.0 or not card.note.is_empty():
		return
	var place: Rect2 = card.price_place().grow_individual(1.0, 0.5, 1.5, 0.5)
	_draw_round(card, place, 1.0, Color(KingdomTheme.GOLD, 0.3))
	_draw_round(card, place, _falls, KingdomTheme.GOLD)


## The first `share` of the way round a pill, from its top.
static func _draw_round(card: DeckCard, place: Rect2, share: float, color: Color) -> void:
	var radius: float = place.size.y * 0.5
	var right := Vector2(place.end.x - radius, place.get_center().y)
	var left := Vector2(place.position.x + radius, right.y)
	var points: PackedVector2Array = [Vector2(place.get_center().x, place.position.y)]
	for step: int in 9:
		points.append(right + Vector2.from_angle(-PI * 0.5 + PI * step / 8.0) * radius)
	for step: int in 9:
		points.append(left + Vector2.from_angle(PI * 0.5 + PI * step / 8.0) * radius)
	points.append(points[0])
	var whole: float = 0.0
	for index: int in range(1, points.size()):
		whole += points[index - 1].distance_to(points[index])
	var left_over: float = whole * share
	for index: int in range(1, points.size()):
		var step: float = points[index - 1].distance_to(points[index])
		if left_over <= 0.0:
			return
		card.draw_line(points[index - 1], points[index - 1].lerp(points[index], minf(1.0, left_over / maxf(step, 0.01))), color, 1.5, true)
		left_over -= step


func order_of(id: StringName) -> StringName:
	return _needs.get(id, id)


func line_text() -> String:
	return _line


## The fields of a unit card. Shared with a building's own bar.
static func card_state(offer: Dictionary) -> Dictionary:
	var type: int = offer["type"]
	var state: int = offer["state"]
	var picture: String = UnitData.get_unit_icon_path(type, 0)
	var shown: Dictionary = {"caption": DeckWords.unit(type), "note": "", "plus": false, "leads_to": null,
		"icon": load(picture), "cost": {}, "missing": {}, "progress": offer["progress"],
		"badge": str(offer["queued"]) if offer["queued"] > 0 else "", "look": DeckCard.Look.NORMAL}
	match state:
		STATE.NO_TOWN:
			shown.merge({"note": "No town", "look": DeckCard.Look.GREY}, true)
		STATE.FULL:
			shown.merge({"note": "Full", "look": DeckCard.Look.GREY}, true)
		STATE.ROOM:
			shown.merge({"note": "No room", "look": DeckCard.Look.GREY}, true)
		STATE.BUILD, STATE.COMING:
			var site: BuildingBase = offer["site"]
			var progress: float = -1.0 if state == STATE.BUILD else (clampf(site.build_progress, 0.0, 1.0) if site != null else 0.0)
			shown.merge(BuildBar.needed_state(offer["kind"], offer["cost"], offer["missing"], progress), true)
			if state == STATE.BUILD:
				shown["leads_to"] = load(picture)
		_:
			shown.merge({"cost": offer["cost"], "missing": offer["missing"]}, true)
	shown["accessibility_name"] = shown["caption"]
	return shown


## The first of these that fits in one line beside the queue number, or the last.
static func fitting(names: Array[String], width: float) -> String:
	for title: String in names:
		if DeckCard.FACE.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x * NAME_SQUEEZE <= width - NAME_MARGIN:
			return title
	return names[-1]
