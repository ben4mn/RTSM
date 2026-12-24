class_name DeckWords
extends RefCounted
## The names and phrases every bar and every line shares, each written once.

const B := BuildingData.BuildingType
const U := UnitData.UnitType
const AGES: Array[String] = ["", "Age I", "Age II", "Age III"]
## One and many of a type, whatever the kingdom calls it: the only words a
## player reads for a soldier, but for his held card and his building's bar
## (UnitData.get_kingdom_name).
const PLAIN: Dictionary[int, Array] = {
	U.VILLAGER: ["Villager", "Villagers"], U.SCOUT: ["Scout", "Scouts"], U.TRADER: ["Trader", "Traders"],
	U.INFANTRY: ["Warrior", "Warriors"], U.ARCHER: ["Archer", "Archers"], U.CAVALRY: ["Rider", "Riders"], U.SIEGE: ["Siege", "Siege"],
}
const SHORT_BUILDINGS: Dictionary[int, String] = {
	B.RESOURCE_CAMP: "Camp", B.ARCHERY_RANGE: "Range", B.SIEGE_WORKSHOP: "Workshop", B.BLACKSMITH: "Smithy",
}
const NOT_SENT := "No connection. Try again."


## As on its card in the Build bar; only the Town Center is spelled out.
static func building(type: int) -> String:
	return SHORT_BUILDINGS.get(type, BuildingData.get_building_name(type))


static func unit(type: int) -> String:
	return PLAIN[type][0]


static func units(type: int) -> String:
	return PLAIN[type][1]


## "Archers come with Age II"
static func comes(title: String, age: int) -> String:
	return "%s %s with %s" % [title, "come" if title.ends_with("s") else "comes", AGES[age]]


## "a Rider", "an Archer"
static func one(title: String) -> String:
	return ("an " if title[0] in "AEIOU" else "a ") + title


## "20 more food and 10 more wood"
static func more(missing: Dictionary) -> String:
	return amounts(missing, "%d more %s")


## "20 food and 10 wood"
static func amounts(missing: Dictionary, form: String = "%d %s") -> String:
	var parts := PackedStringArray()
	for kind: String in ["food", "wood", "gold"]:
		if int(missing.get(kind, 0)) > 0:
			parts.append(form % [int(missing[kind]), kind])
	return " and ".join(parts)
