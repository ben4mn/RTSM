class_name UpgradeText
extends RefCounted
## Names an upgrade by what it does, from the numbers in TechData and UnitData.

const PLURALS: Dictionary[int, String] = {
	UnitData.UnitType.INFANTRY: "Warriors", UnitData.UnitType.ARCHER: "Archers", UnitData.UnitType.CAVALRY: "Horsemen",
	UnitData.UnitType.SIEGE: "Siege", UnitData.UnitType.SCOUT: "Scouts", UnitData.UnitType.TRADER: "Traders",
}
## The short names of the Build bar.
const BUILDINGS: Dictionary[int, String] = {
	BuildingData.BuildingType.TOWN_CENTER: "Town", BuildingData.BuildingType.RESOURCE_CAMP: "Camp", BuildingData.BuildingType.BLACKSMITH: "Smithy",
	BuildingData.BuildingType.BARRACKS: "Barracks", BuildingData.BuildingType.ARCHERY_RANGE: "Range", BuildingData.BuildingType.STABLE: "Stable",
	BuildingData.BuildingType.SIEGE_WORKSHOP: "Workshop", BuildingData.BuildingType.HOUSE: "House", BuildingData.BuildingType.FARM: "Farm",
	BuildingData.BuildingType.TRADE_POST: "Trade", BuildingData.BuildingType.WATCH_TOWER: "Tower",
}
const AGES: Array[String] = ["Age I", "Age II", "Age III"]
## effect key -> [who, what with %d, one unit of the amount, the same for a sentence]
const EFFECTS: Dictionary[String, Array] = {
	"villager_hp": ["Villagers", "+%d health", 1.0, "Villagers"],
	"carry": ["Carry", "+%d%%", 0.01, "Villagers carry"],
	"villager_speed": ["Walk", "+%d%%", 0.01, "walk"],
	"gather_all": ["Gathering", "+%d%%", 0.01, "Food, wood and gold"],
	"gather_wood": ["Wood", "+%d%%", 0.01, "Wood"],
	"gather_gold": ["Gold", "+%d%%", 0.01, "Gold"],
	"farm_food": ["Farms", "+%d food", 1.0, "Farms"],
	"attack": ["Attack", "+%d", 1.0, "All fighters, hit"],
	"armor": ["Armor", "+%d", 1.0, "All units, armor"],
	"range_ranged": ["Archers", "+%d range", 1.0, "Archers, Towers and Towns"],
	"tower_hp": ["Towers", "+%d health", 1.0, "Towers"],
	"tower_damage": ["Towers", "+%d hit", 1.0, "and"],
	"civ_charge_recharge": ["Charge", "%ds sooner", -1.0, "Charge is ready"],
	"hp_mult_3": ["Horsemen", "+%d%% health", 0.01, "Horsemen"],
	"speed_mult_3": ["Horsemen", "+%d%% speed", 0.01, "Horsemen"],
	"speed_mult_4": ["Scouts", "+%d%% speed", 0.01, "Scouts"],
	"civ_pillage": ["Pillage", "pays double", 0.0, "Pillage"],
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
			return [EFFECTS[key][0], _amount(key, float(definition["effects"][key]))]
	return [str(definition.get("name", "")), ""]


## Everything it does, for the line: "Villagers carry +34%, walk +10%".
static func full_effect(definition: Dictionary, player: int = 0) -> String:
	if definition.has("tier"):
		return "%s %s" % [PLURALS[int(definition["tier"]["unit_type"])], ", ".join(_tier_gains(definition["tier"], player))]
	var parts: PackedStringArray = []
	for key: String in definition.get("effects", {}):
		if EFFECTS.has(key):
			parts.append("%s %s" % [EFFECTS[key][3], _amount(key, float(definition["effects"][key]))])
	return ", ".join(parts)


## What the buildings of an age train, and that there is more.
static func age_brings(age: int) -> String:
	var names: PackedStringArray = []
	for type: int in BuildingData.BUILDINGS:
		var building: Dictionary = BuildingData.BUILDINGS[type]
		if int(building["age_required"]) == age:
			for unit: int in building["can_train"]:
				if unit in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.SIEGE] and PLURALS[unit] not in names:
					names.append(PLURALS[unit])
	names.append("more")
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


static func _amount(key: String, amount: float) -> String:
	var unit: float = EFFECTS[key][2]
	return EFFECTS[key][1] if is_zero_approx(unit) else EFFECTS[key][1] % roundi(amount / unit)


static func _tier_gains(tier: Dictionary, player: int) -> Array[String]:
	var before: Dictionary = UnitData.get_unit_stats(int(tier["unit_type"]), player, int(tier["tier"]) - 1)
	var after: Dictionary = UnitData.get_unit_stats(int(tier["unit_type"]), player, int(tier["tier"]))
	var gains: Array[String] = []
	for stat: Array in [["damage", "hit"], ["hp", "health"], ["armor", "armor"]]:
		var gain: int = roundi(float(after.get(stat[0], 0)) - float(before.get(stat[0], 0)))
		if gain > 0:
			gains.append("+%d %s" % [gain, stat[1]])
	return gains if not gains.is_empty() else (["stronger"] as Array[String])
