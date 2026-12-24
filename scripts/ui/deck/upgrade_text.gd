class_name UpgradeText
extends RefCounted
## The few words that fit on a card, from the numbers in TechData and UnitData.
## The whole sentence is TechData.get_effect_line.

## Where the first effect is not the name of the whole.
const NAMES: Dictionary[String, String] = {"yeomen": "Yeomen", "yam": "Horses", "tools": "Tools"}
## effect key -> [who, what with %d, one unit of the amount]
const EFFECTS: Dictionary[String, Array] = {
	"carry": ["Carry", "+%d%%", 0.01],
	"villager_speed": ["Walk", "+%d%%", 0.01],
	"gather_wood": ["Wood", "+%d%%", 0.01],
	"gather_gold": ["Gold", "+%d%%", 0.01],
	"gather_food_farm": ["Farms", "+%d%%", 0.01],
	"attack": ["Attack", "+%d", 1.0],
	"armor": ["Armor", "+%d", 1.0],
	"range_ranged": ["Bows", "+%d range", 1.0],
	"tower_hp": ["Towers", "stronger", 0.0],
	"tower_damage": ["Towers", "+%d attack", 1.0],
	"civ_charge_recharge": ["Charges", "2x as often", 0.0],
	"hp_mult_3": ["Riders", "+%d%% health", 0.01],
	"speed_mult_3": ["Riders", "+%d%% speed", 0.01],
	"speed_mult_4": ["Scouts", "+%d%% speed", 0.01],
	"civ_pillage": ["Pillage", "pays double", 0.0],
}


## ["Archers", "+1 range"]: at most three words together.
static func short_effect(definition: Dictionary, player: int = 0) -> Array[String]:
	if definition.has("tier"):
		var gains: Array[String] = _tier_gains(definition["tier"], player)
		return [DeckWords.PLAIN[int(definition["tier"]["unit_type"])][1], gains[0]]
	for key: String in definition.get("effects", {}):
		if EFFECTS.has(key):
			return [NAMES.get(definition["id"], EFFECTS[key][0]), _amount(key, float(definition["effects"][key]))]
	return [str(definition.get("name", "")), ""]


## The one name of an upgrade, on its card and wherever else it is spoken of:
## "Warriors +3 attack".
static func title(research_id: String, player: int = 0) -> String:
	if TechData.is_age_research(research_id):
		return DeckWords.AGES[TechData.age_research_target(research_id)]
	return " ".join(short_effect(TechData.get_research_definition(research_id), player)).strip_edges()


## For a narrow card, the longest first: "Wood +20%", "+20%", "Wood".
static func names(research_id: String) -> Array[String]:
	var words: Array[String] = short_effect(TechData.get_research_definition(research_id))
	return [" ".join(words), words[1] if " " in words[1] else words[0], words[0]]


## What the buildings of an age train, and how many upgrades: "Siege, 9 upgrades".
static func age_brings(age: int, player: int = 0) -> String:
	var names: PackedStringArray = []
	for type: int in BuildingData.BUILDINGS:
		var building: Dictionary = BuildingData.BUILDINGS[type]
		if int(building["age_required"]) == age:
			for unit: int in building["can_train"]:
				if unit in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.SIEGE] and DeckWords.PLAIN[unit][1] not in names:
					names.append(DeckWords.PLAIN[unit][1])
	var civilization: int = GameManager.get_player_civilization(player)
	names.append("%d upgrades" % TechData.RESEARCH_DEFS.filter(func(each: Dictionary) -> bool: return int(each["age_required"]) == age and TechData.is_available_to(each, civilization)).size())
	return ", ".join(names)


## "a Range, Stable or Smithy"
static func any_of(types: Array) -> String:
	var names: Array = types.map(func(type: int) -> String: return DeckWords.building(type))
	var last: String = names.pop_back()
	return "a " + (last if names.is_empty() else "%s or %s" % [", ".join(names), last])


static func _amount(key: String, amount: float) -> String:
	var unit: float = EFFECTS[key][2]
	return EFFECTS[key][1] if is_zero_approx(unit) else EFFECTS[key][1] % roundi(amount / unit)


static func _tier_gains(tier: Dictionary, player: int) -> Array[String]:
	var before: Dictionary = UnitData.get_unit_stats(int(tier["unit_type"]), player, int(tier["tier"]) - 1)
	var after: Dictionary = UnitData.get_unit_stats(int(tier["unit_type"]), player, int(tier["tier"]))
	var gains: Array[String] = []
	for stat: Array in [["damage", "attack"], ["hp", "health"], ["armor", "armor"]]:
		var gain: int = roundi(float(after.get(stat[0], 0)) - float(before.get(stat[0], 0)))
		if gain > 0:
			gains.append("+%d %s" % [gain, stat[1]])
	return gains if not gains.is_empty() else (["stronger"] as Array[String])
