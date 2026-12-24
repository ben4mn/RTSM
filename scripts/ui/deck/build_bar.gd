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

## What the Camp is for, a small picture at the foot of its card, or "".
var camp_for: String = "": set = _set_camp_for

var _line: String = ""


func build() -> void:
	var row: Array[StringName] = []
	for entry: Array in CARDS:
		add_card(entry[0], {"caption": entry[1], "draggable": true,
			"icon": load(BuildingBase.get_sprite_texture_path(entry[2], 0)), "cost": BuildingData.get_building_cost(entry[2])})
		row.append(entry[0])
	rows = [row]
	cards[&"build:camp"].draw_extra = _draw_kind


func _set_camp_for(kind: String) -> void:
	if kind != camp_for:
		camp_for = kind
		cards[&"build:camp"].queue_redraw()


## Right of the place where the clock of one that waits stands.
func _draw_kind(card: DeckCard) -> void:
	if camp_for != "" and card.note.is_empty():
		var at := Vector2(22, card.size.y - 11.0)
		card.draw_circle(at, 9.0, KingdomTheme.INK_PANEL, true, -1.0, true)
		card.draw_texture_rect(CommandIcons.get_icon(camp_for), Rect2(at - Vector2.ONE * 7.0, Vector2.ONE * 14.0), false)


func refresh(snapshot: Dictionary) -> void:
	var state: Dictionary = snapshot.get("build", {})
	_line = state.get("line", "")
	for id: StringName in state.get("cards", {}):
		cards[id].apply(state["cards"][id])


func line_text() -> String:
	return _line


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


## The fields of a card for a building that is needed first, in any bar. With
## `progress` 0 or more it is on its way.
static func needed_state(type: int, cost: Dictionary, missing: Dictionary, progress: float) -> Dictionary:
	var coming: bool = progress >= 0.0
	return {"caption": caption_of(type), "accessibility_name": caption_of(type), "icon": icon_of(type), "progress": progress, "plus": not coming,
		"cost": {} if coming else cost, "missing": {} if coming else missing, "note": "Coming" if coming else "",
		"look": DeckCard.Look.GREY if coming else DeckCard.Look.NORMAL}


static func icon_of(type: int) -> Texture2D:
	return load(BuildingBase.get_sprite_texture_path(type, 0))
