class_name BuildBar
extends DeckBar
## Buys buildings. Orders go to `build:*`.

const B := BuildingData.BuildingType
const CARDS: Array[Array] = [
	[[&"build:house", "House", B.HOUSE], [&"build:farm", "Farm", B.FARM], [&"build:camp", "Camp", B.RESOURCE_CAMP],
		[&"build:trade_post", "Trade Post", B.TRADE_POST], [&"build:town_center", "Town", B.TOWN_CENTER]],
	[[&"build:barracks", "Barracks", B.BARRACKS], [&"build:range", "Range", B.ARCHERY_RANGE], [&"build:stable", "Stable", B.STABLE],
		[&"build:workshop", "Workshop", B.SIEGE_WORKSHOP], [&"build:smithy", "Smithy", B.BLACKSMITH], [&"build:watch_tower", "Tower", B.WATCH_TOWER]],
]


func build() -> void:
	for line: Array in CARDS:
		var row: Array[StringName] = []
		for entry: Array in line:
			add_card(entry[0], {"caption": entry[1], "draggable": true, "look": DeckCard.Look.GREY,
				"icon": load(BuildingBase.get_sprite_texture_path(entry[2], 0)), "cost": BuildingData.get_building_cost(entry[2])})
			row.append(entry[0])
		rows.append(row)
