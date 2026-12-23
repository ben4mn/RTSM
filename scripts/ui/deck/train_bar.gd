class_name TrainBar
extends DeckBar
## Buys soldiers and villagers from anywhere. Orders go to `train:*`.
## `snapshot["train"]`: offers {UnitType: TrainOffers offer}, answer (the star),
## line, meet ("", "town", "army" or "here").

const STATE := TrainOffers.State
const CARDS: Array[Array] = [
	[&"train:villager", "Villager", UnitData.UnitType.VILLAGER],
	[&"train:infantry", "Warrior", UnitData.UnitType.INFANTRY],
	[&"train:archer", "Archer", UnitData.UnitType.ARCHER],
	[&"train:cavalry", "Horseman", UnitData.UnitType.CAVALRY],
	[&"train:siege", "Siege", UnitData.UnitType.SIEGE],
]
## The place Hire takes later.
const FREE := &"train:hire"
const MEET := &"train:meet"
const MEET_WORDS: Dictionary[String, String] = {"town": "At town", "army": "At army", "here": "At flag"}
const BUILDING_NAMES: Dictionary[int, String] = {
	BuildingData.BuildingType.TOWN_CENTER: "Town", BuildingData.BuildingType.BARRACKS: "Barracks",
	BuildingData.BuildingType.ARCHERY_RANGE: "Range", BuildingData.BuildingType.STABLE: "Stable",
	BuildingData.BuildingType.SIEGE_WORKSHOP: "Workshop",
}
const AGES: Array[String] = ["", "Age I", "Age II", "Age III"]
## What the margins and the queue number take from the line of the name.
const NAME_MARGIN := 15.0
## The part of it for the queue number, free on a card that never has one.
const NUMBER := 9.0
## A name may be drawn this much narrower and still read well.
const NAME_SQUEEZE := 0.85

var _line: String = ""


func build() -> void:
	var row: Array[StringName] = []
	for entry: Array in CARDS:
		add_card(entry[0], {"caption": entry[1], "hold": DeckCard.Hold.REPEAT, "look": DeckCard.Look.GREY})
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
		card.apply(card_state(data["offers"][entry[2]], entry[1], card.size.x))
		card.star = data["answer"].get("type", -1) == entry[2]


func line_text() -> String:
	return _line


## The fields of a unit card. Shared with a building's own bar.
static func card_state(offer: Dictionary, plain: String, width: float) -> Dictionary:
	var type: int = offer["type"]
	var state: int = offer["state"]
	var picture: String = UnitData.get_unit_icon_path(type, 0)
	var shown: Dictionary = {"caption": fitting([TrainOrders.unit_name(type), plain, "Rider" if type == UnitData.UnitType.CAVALRY else plain], width), "note": "", "plus": false, "leads_to": null,
		"icon": load(picture), "cost": {}, "missing": {}, "progress": offer["progress"],
		"badge": str(offer["queued"]) if offer["queued"] > 0 else "", "look": DeckCard.Look.NORMAL}
	match state:
		STATE.AGE:
			shown.merge({"note": AGES[offer["age"]], "look": DeckCard.Look.GREY}, true)
		STATE.NO_TOWN:
			shown.merge({"note": "No town", "look": DeckCard.Look.GREY}, true)
		STATE.FULL:
			shown.merge({"note": "Full", "look": DeckCard.Look.GREY}, true)
		STATE.ROOM:
			shown.merge({"note": "No room", "look": DeckCard.Look.GREY}, true)
		STATE.BUILD, STATE.COMING:
			var kind: int = offer["kind"]
			shown.merge({"caption": BUILDING_NAMES[kind], "icon": load(BuildingBase.get_sprite_texture_path(kind, 0))}, true)
			if state == STATE.BUILD:
				shown.merge({"plus": true, "leads_to": load(picture), "cost": offer["cost"], "missing": offer["missing"]}, true)
			else:
				var site: BuildingBase = offer["site"]
				shown.merge({"note": "Coming", "look": DeckCard.Look.GREY,
					"progress": clampf(site.build_progress, 0.0, 1.0) if site != null else 0.0}, true)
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
