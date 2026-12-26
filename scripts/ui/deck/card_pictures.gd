class_name CardPictures
extends RefCounted
## The pictures that stand for words on the cards of the deck. Every function gives
## null or "" where there is none: the card then writes the words.

const B := BuildingData.BuildingType
const U := UnitData.UnitType
## Whom a building of the Build bar trains, on its corner: the roofs look alike.
const TRAINS: Dictionary[int, int] = {B.BARRACKS: U.INFANTRY, B.ARCHERY_RANGE: U.ARCHER, B.STABLE: U.CAVALRY}
const LINES := "res://assets/ui/icons/"
## Word in the effect of an upgrade -> the picture beside its number.
const GAINS: Dictionary[String, String] = {"attack": "attack", "armor": "tech_shield", "health": "hurt", "range": "tech_arrow"}
## What a plan brings besides its men: [picture, text]. The rest is said in words.
const PLANS: Dictionary[String, Array] = {
	"raiders": ["gold", "x3"], "settlers": ["", "-50%"], "besiegers": ["", "-50%"], "guardians": ["sacred", TechData.GUARDIANS_CLOCK],
}


static func line(key: String) -> Texture2D:
	return null if key.is_empty() else load(LINES + key + ".svg")


static func man(type: int) -> Texture2D:
	return load(UnitData.get_unit_icon_path(type, 0))


## What a building gains beside its helper: {"icon", "text"} for the map and the Guide.
static func pair(helped: int) -> Dictionary:
	match helped:
		B.FARM:
			return {"icon": line("food"), "text": "+%d%%" % roundi(NeighbourData.FARM_BONUS * 100.0)}
		B.WATCH_TOWER:
			return {"icon": line("attack"), "text": "+%d" % NeighbourData.ARROW_BONUS}
	return {"icon": man(TRAINS[helped]), "text": "+%d%%" % roundi(NeighbourData.TRAIN_BONUS * 100.0)}


## The first word of `text` that names a building, a person or a place.
static func of_words(text: String) -> Texture2D:
	if text.contains("home") or text.contains(" town"):
		return BuildBar.icon_of(B.TOWN_CENTER)
	if text.contains("Site") or text.contains("shrine"):
		return line("sacred")
	if text.contains("worker"):
		return man(U.VILLAGER)
	if text.contains("soldiers"):
		return line("army")
	for type: int in DeckWords.PLAIN:
		if text.contains(DeckWords.unit(type)):
			return man(type)
	for type: int in BuildingData.BUILDINGS:
		if text.ends_with(DeckWords.building(type)):
			return BuildBar.icon_of(type)
	return null


## What Undo takes back, {"sign", "brief"}, for its label: "Gold camp", "2 to Wood",
## "Archers +1 range".
static func undo(label: String) -> Dictionary:
	var count: String = label.get_slice(" ", 0) if label.get_slice(" ", 0).is_valid_int() else ""
	for kind: String in ["food", "wood", "gold"]:
		if label == BuildBar.camp_name(kind):
			return {"sign": line(kind), "brief": ""}
		if label.ends_with(" to " + kind.capitalize()):
			return {"sign": line(kind), "brief": count}
	match label:
		"Repair":
			return {"sign": line("repair"), "brief": ""}
		"Hire":
			return {"sign": line("army"), "brief": ""}
	if label.ends_with(" moved"):
		return {"sign": man(U.VILLAGER), "brief": count}
	if label.ends_with(" to Site"):
		return {"sign": line("sacred"), "brief": count}
	for each: Dictionary in TechData.RESEARCH_DEFS:
		if label == UpgradeText.title(each["id"]):
			return {"sign": upgrade(each), "brief": ""}
	if label in DeckWords.AGES:
		return {"sign": line("age_up"), "brief": ""}
	for age: int in TechData.AGE_PLANS:
		for plan: String in TechData.AGE_PLANS[age]:
			if label == Plans.describe(plan)["name"]:
				return {"sign": UpgradesBar._picture(plan), "brief": ""}
	return {"sign": of_words(label), "brief": count}


## Whose upgrade it is: the soldier, or the icon of the research.
static func upgrade(definition: Dictionary) -> Texture2D:
	return man(int(definition["tier"]["unit_type"])) if definition.has("tier") else load(definition["icon"])


## {"gain", "gain_icon"} for "+3 attack", "+25%", "2x as often".
static func gain(effect: String) -> Dictionary:
	var number: String = ""
	var picture: String = ""
	for word: String in effect.split(" "):
		if number.is_empty() and Array(word.split("")).any(func(letter: String) -> bool: return letter.is_valid_int()):
			number = word
		picture = GAINS.get(word, picture)
	return {"gain": effect if number.is_empty() else number, "gain_icon": line(picture)}


## {"brief", "gain", "gain_icon"} of a plan; without a gain the card writes its words.
static func plan(id: String) -> Dictionary:
	var count: int = TechData.PLAN_MEN[id]["count"] if TechData.PLAN_MEN.has(id) else 0
	var more: Array = PLANS.get(id, ["", ""])
	return {"brief": str(count) if count > 0 else "", "gain": more[1], "gain_icon": line(more[0])}
