class_name TrainBar
extends DeckBar
## Buys soldiers and villagers from anywhere. Orders go to `train:*`.
## `snapshot["train"]`: offers {UnitType: TrainOffers offer}, answer (the star),
## fresh (ids that came with the last age), news (one of them was never seen), line, meet ("", "town", "army" or "here").

const STATE := TrainOffers.State
const CARDS: Array[Array] = [
	[&"train:villager", UnitData.UnitType.VILLAGER],
	[&"train:infantry", UnitData.UnitType.INFANTRY],
	[&"train:archer", UnitData.UnitType.ARCHER],
	[&"train:cavalry", UnitData.UnitType.CAVALRY],
	[&"train:siege", UnitData.UnitType.SIEGE],
]
## The place Hire takes later.
const FREE := &"train:hire"
const MEET := &"train:meet"
const MEET_WORDS: Dictionary[String, String] = {"town": "At town", "army": "At army", "here": "At flag"}
## What the margins and the queue number take from the line of the name.
const NAME_MARGIN := 15.0
## The part of it for the queue number, free on a card that never has one.
const NUMBER := 9.0
## A name may be drawn this much narrower and still read well.
const NAME_SQUEEZE := 0.85

var _line: String = ""
## Unit card -> the card of the building it stands for now.
var _needs: Dictionary[StringName, StringName] = {}


func build() -> void:
	var row: Array[StringName] = []
	for entry: Array in CARDS:
		add_card(entry[0], {"caption": DeckWords.PLAIN[entry[1]][0], "hold": DeckCard.Hold.REPEAT, "look": DeckCard.Look.GREY})
		row.append(entry[0])
	add_card(MEET, {"caption": "Meet", "draggable": true, "icon": CommandIcons.get_icon("rally"), "visible": false,
		"tooltip_text": "Where new soldiers go. Drag it to a place on the map."})
	add_card(FREE, {"visible": false})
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
