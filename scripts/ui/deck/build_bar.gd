class_name BuildBar
extends DeckBar
## Buys buildings. Orders go to `build:*`. What each card says comes from
## BuildOrders in snapshot["build"].

const B := BuildingData.BuildingType
const CARDS: Array[Array] = [
	[&"build:house", "House", B.HOUSE], [&"build:farm", "Farm", B.FARM], [&"build:camp", "Camp", B.RESOURCE_CAMP], [&"build:town_center", "Town", B.TOWN_CENTER],
	[&"build:barracks", "Barracks", B.BARRACKS], [&"build:range", "Range", B.ARCHERY_RANGE], [&"build:stable", "Stable", B.STABLE], [&"build:watch_tower", "Tower", B.WATCH_TOWER],
]
## Without a card here: a tap on Attack or Armor builds the Smithy, one on Siege
## the Workshop. Their orders are `build:*` all the same.
const ELSEWHERE: Array[Array] = [[&"build:smithy", "Smithy", B.BLACKSMITH], [&"build:workshop", "Workshop", B.SIEGE_WORKSHOP]]

## Camps on their way: of every kind, so the number stands on the picture and not
## in the corner.
var camps_coming: int = 0: set = _set_camps_coming

var _line: String = ""


func build() -> void:
	var row: Array[StringName] = []
	for entry: Array in CARDS:
		add_card(entry[0], {"caption": entry[1], "draggable": true,
			"icon": load(BuildingBase.get_sprite_texture_path(entry[2], 0)), "cost": BuildingData.get_building_cost(entry[2])})
		row.append(entry[0])
		if CardPictures.TRAINS.has(entry[2]):
			cards[entry[0]].leads_to = CardPictures.man(CardPictures.TRAINS[entry[2]])
	rows = [row]
	cards[&"build:camp"].draw_extra = _draw_camps


func _set_camps_coming(count: int) -> void:
	if count != camps_coming:
		camps_coming = count
		cards[&"build:camp"].queue_redraw()


func _draw_camps(card: DeckCard) -> void:
	if camps_coming > 0:
		var middle := Vector2(8, 24)
		card.draw_circle(middle, 8.0, KingdomTheme.INK, true, -1.0, true)
		card.draw_circle(middle, 7.0, KingdomTheme.PARCHMENT, true, -1.0, true)
		card._draw_text(str(camps_coming), Rect2(middle - Vector2.ONE * 8.0, Vector2.ONE * 16.0), KingdomTheme.PAPER_INK, DeckCard.TEXT_MIN)


func refresh(snapshot: Dictionary) -> void:
	var state: Dictionary = snapshot.get("build", {})
	_line = state.get("line", "")
	for id: StringName in state.get("cards", {}):
		cards[id].apply(state["cards"][id])


func line_text() -> String:
	return _line


func empty_line(id: StringName) -> String:
	return DeckWords.comes(DeckWords.building(type_of(id)), BuildOrders._ages()[id])


static func type_of(id: StringName) -> int:
	for entry: Array in CARDS + ELSEWHERE:
		if entry[0] == id:
			return entry[2]
	return -1


static func id_of(type: int) -> StringName:
	for entry: Array in CARDS + ELSEWHERE:
		if entry[2] == type:
			return entry[0]
	return &""


## The name on its card, the shortest there is.
static func caption_of(type: int) -> String:
	for entry: Array in CARDS + ELSEWHERE:
		if entry[2] == type:
			return entry[1]
	return DeckWords.building(type)


## "Gold camp", or "Camp" when it is for nothing certain.
static func camp_name(kind: String) -> String:
	return caption_of(B.RESOURCE_CAMP) if kind == "" else "%s camp" % kind.capitalize()


## The fields of a card for a building that is needed first, in any bar. With
## `progress` 0 or more it is on its way.
static func needed_state(type: int, cost: Dictionary, missing: Dictionary, progress: float) -> Dictionary:
	var coming: bool = progress >= 0.0
	return {"sign": null, "caption": caption_of(type), "accessibility_name": caption_of(type), "icon": icon_of(type), "progress": progress, "plus": not coming, "gift": not coming and Firsts.is_open(0) and not Firsts.gift_of(type).is_empty(),
		"cost": {} if coming else cost, "missing": {} if coming else missing, "note": "Coming" if coming else "",
		"look": DeckCard.Look.GREY if coming else DeckCard.Look.NORMAL}


static func icon_of(type: int) -> Texture2D:
	return load(BuildingBase.get_sprite_texture_path(type, 0))
