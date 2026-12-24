class_name BuildBar
extends DeckBar
## Buys buildings. Orders go to `build:*`. What each card says comes from
## BuildOrders in snapshot["build"].

const B := BuildingData.BuildingType
const WOOD := &"build:buy_wood"
const CARDS: Array[Array] = [
	[[&"build:house", "House", B.HOUSE], [&"build:farm", "Farm", B.FARM], [&"build:camp", "Camp", B.RESOURCE_CAMP],
		[&"build:town_center", "Town", B.TOWN_CENTER], [WOOD, "+%d wood" % ResourceManager.TIMBER_WOOD, -1]],
	[[&"build:barracks", "Barracks", B.BARRACKS], [&"build:smithy", "Smithy", B.BLACKSMITH], [&"build:range", "Range", B.ARCHERY_RANGE],
		[&"build:stable", "Stable", B.STABLE], [&"build:watch_tower", "Tower", B.WATCH_TOWER], [&"build:workshop", "Workshop", B.SIEGE_WORKSHOP]],
]

var _outlined: Array[int] = []
var _pointed: StringName = &""
var _line: String = ""


func build() -> void:
	for line: Array in CARDS:
		var row: Array[StringName] = []
		for entry: Array in line:
			if entry[0] == WOOD:
				add_card(WOOD, {"caption": entry[1], "icon": CommandIcons.get_icon("wood"),
					"cost": {"gold": ResourceManager.TIMBER_GOLD_COST}})
			else:
				add_card(entry[0], {"caption": entry[1], "draggable": true,
					"icon": load(BuildingBase.get_sprite_texture_path(entry[2], 0)), "cost": BuildingData.get_building_cost(entry[2])})
			row.append(entry[0])
		rows.append(row)


func refresh(snapshot: Dictionary) -> void:
	var state: Dictionary = snapshot.get("build", {})
	_line = state.get("line", "")
	for id: StringName in state.get("cards", {}):
		cards[id].apply(state["cards"][id])


func line_text() -> String:
	return _line


## Marks the cards of these buildings with a gold edge: the next age needs
## them. An empty list takes the marks away.
func outline(types: Array[int]) -> void:
	_outlined = types.duplicate()
	highlight(_pointed)


func highlight(id: StringName) -> bool:
	_pointed = id
	for key: StringName in cards:
		cards[key].pointed = key == id or type_of(key) in _outlined
	return cards.has(id)


## The building a card buys, or -1.
static func type_of(id: StringName) -> int:
	for line: Array in CARDS:
		for entry: Array in line:
			if entry[0] == id:
				return entry[2]
	return -1


static func id_of(type: int) -> StringName:
	for line: Array in CARDS:
		for entry: Array in line:
			if entry[2] == type:
				return entry[0]
	return &""


## The name on its card, the shortest there is.
static func caption_of(type: int) -> String:
	for line: Array in CARDS:
		for entry: Array in line:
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
