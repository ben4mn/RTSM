class_name TrainBar
extends DeckBar
## Buys soldiers and villagers from anywhere. Orders go to `train:*`.

const CARDS: Array[Array] = [
	[&"train:villager", "Villager", UnitData.UnitType.VILLAGER],
	[&"train:infantry", "Warrior", UnitData.UnitType.INFANTRY],
	[&"train:archer", "Archer", UnitData.UnitType.ARCHER],
	[&"train:cavalry", "Horseman", UnitData.UnitType.CAVALRY],
	[&"train:siege", "Siege", UnitData.UnitType.SIEGE],
]


func build() -> void:
	var row: Array[StringName] = []
	for entry: Array in CARDS:
		add_card(entry[0], {"caption": entry[1], "hold": DeckCard.Hold.REPEAT, "look": DeckCard.Look.GREY,
			"icon": load(UnitData.get_unit_icon_path(entry[2], 0)), "cost": UnitData.get_unit_cost(entry[2], 0)})
		row.append(entry[0])
	rows = [row]
