class_name UpgradeText
extends RefCounted
## Names an upgrade by what it does, from the numbers in TechData and UnitData.

const PLURALS: Dictionary[int, String] = {
	UnitData.UnitType.INFANTRY: "Warriors", UnitData.UnitType.ARCHER: "Archers", UnitData.UnitType.CAVALRY: "Horsemen",
	UnitData.UnitType.SIEGE: "Siege", UnitData.UnitType.SCOUT: "Scouts", UnitData.UnitType.TRADER: "Traders",
}
## Those that research, named as on the Build bar.
const BUILDINGS: Dictionary[int, String] = {
	BuildingData.BuildingType.TOWN_CENTER: "Town Center", BuildingData.BuildingType.RESOURCE_CAMP: "Camp", BuildingData.BuildingType.BLACKSMITH: "Smithy",
	BuildingData.BuildingType.BARRACKS: "Barracks", BuildingData.BuildingType.ARCHERY_RANGE: "Range", BuildingData.BuildingType.STABLE: "Stable",
}
## Tells it from Fletching, which has the same effect.
const NAMES: Dictionary[String, String] = {"yeomen": "Longbows"}
const AGES: Array[String] = ["Age I", "Age II", "Age III"]
## effect key -> [who, what with %d, one unit of the amount, the same as a sentence]
const EFFECTS: Dictionary[String, Array] = {
	"villager_hp": ["Villagers", "+%d health", 1.0, "Villagers get %d more health"],
	"carry": ["Carry", "+%d%%", 0.01, "Villagers carry %d%% more"],
	"villager_speed": ["Walk", "+%d%%", 0.01, "walk %d%% faster"],
	"gather_all": ["Gathering", "+%d%%", 0.01, "Villagers gather %d%% faster"],
	"gather_wood": ["Wood", "+%d%%", 0.01, "Wood comes in %d%% faster"],
	"gather_gold": ["Gold", "+%d%%", 0.01, "Gold comes in %d%% faster"],
	"farm_food": ["Farms", "+%d food", 1.0, "Farms hold %d more food"],
	"attack": ["Attack", "+%d", 1.0, "All fighters hit for %d more"],
	"armor": ["Armor", "+%d", 1.0, "All units get %d more armor"],
	"range_ranged": ["Archers", "+%d range", 1.0, "Archers, Towers and Town Centers reach %d further"],
	"tower_hp": ["Towers", "+%d health", 1.0, "Towers get %d more health"],
	"tower_damage": ["Towers", "+%d hit", 1.0, "hit for %d more"],
	"civ_charge_recharge": ["Charge", "%ds sooner", -1.0, "Charge comes %d s sooner"],
	"hp_mult_3": ["Horsemen", "+%d%% health", 0.01, "Horsemen +%d%% health"],
	"speed_mult_3": ["Horsemen", "+%d%% speed", 0.01, "Horsemen +%d%% speed"],
	"speed_mult_4": ["Scouts", "+%d%% speed", 0.01, "Scouts +%d%% speed"],
	"civ_pillage": ["Pillage", "pays double", 0.0, "Pillage pays double"],
}


static func age_name(age: int) -> String:
	return AGES[clampi(age, 1, AGES.size()) - 1]


## ["Archers", "+1 range"]: at most three words together.
static func short_effect(definition: Dictionary, player: int = 0) -> Array[String]:
	if definition.has("tier"):
		var gains: Array[String] = _tier_gains(definition["tier"], player)
		return [PLURALS[int(definition["tier"]["unit_type"])], gains[0]]
	for key: String in definition.get("effects", {}):
		if EFFECTS.has(key):
			return [NAMES.get(definition["id"], EFFECTS[key][0]), _amount(key, 1, float(definition["effects"][key]))]
	return [str(definition.get("name", "")), ""]


## Everything it does, for the line: "Villagers carry 34% more, walk 10% faster".
static func full_effect(definition: Dictionary, player: int = 0) -> String:
	if definition.has("tier"):
		return "%s %s" % [PLURALS[int(definition["tier"]["unit_type"])], ", ".join(_tier_gains(definition["tier"], player))]
	var parts: PackedStringArray = []
	for key: String in definition.get("effects", {}):
		if EFFECTS.has(key):
			parts.append(_amount(key, 3, float(definition["effects"][key])))
	return ", ".join(parts)


## What the buildings of an age train, and how many upgrades: "Siege, 9 upgrades".
static func age_brings(age: int, player: int = 0) -> String:
	var names: PackedStringArray = []
	for type: int in BuildingData.BUILDINGS:
		var building: Dictionary = BuildingData.BUILDINGS[type]
		if int(building["age_required"]) == age:
			for unit: int in building["can_train"]:
				if unit in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.SIEGE] and PLURALS[unit] not in names:
					names.append(PLURALS[unit])
	var civilization: int = GameManager.get_player_civilization(player)
	names.append("%d upgrades" % TechData.RESEARCH_DEFS.filter(func(each: Dictionary) -> bool: return int(each["age_required"]) == age and TechData.is_available_to(each, civilization)).size())
	return ", ".join(names)


## "a Range, Stable or Smithy"
static func any_of(types: Array) -> String:
	var names: Array = types.map(func(type: int) -> String: return BUILDINGS[type])
	var last: String = names.pop_back()
	return "a " + (last if names.is_empty() else "%s or %s" % [", ".join(names), last])


## "40 more food and 10 more gold"
static func shortfall(missing: Dictionary) -> String:
	var parts: PackedStringArray = []
	for kind: String in ["food", "wood", "gold"]:
		if int(missing.get(kind, 0)) > 0:
			parts.append("%d more %s" % [int(missing[kind]), kind])
	return " and ".join(parts)


## `wording` is the place of the text in EFFECTS.
static func _amount(key: String, wording: int, amount: float) -> String:
	var unit: float = EFFECTS[key][2]
	return EFFECTS[key][wording] if is_zero_approx(unit) else EFFECTS[key][wording] % roundi(amount / unit)


static func _tier_gains(tier: Dictionary, player: int) -> Array[String]:
	var before: Dictionary = UnitData.get_unit_stats(int(tier["unit_type"]), player, int(tier["tier"]) - 1)
	var after: Dictionary = UnitData.get_unit_stats(int(tier["unit_type"]), player, int(tier["tier"]))
	var gains: Array[String] = []
	for stat: Array in [["damage", "hit"], ["hp", "health"], ["armor", "armor"]]:
		var gain: int = roundi(float(after.get(stat[0], 0)) - float(before.get(stat[0], 0)))
		if gain > 0:
			gains.append("+%d %s" % [gain, stat[1]])
	return gains if not gains.is_empty() else (["stronger"] as Array[String])
