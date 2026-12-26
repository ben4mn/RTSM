class_name TechData
extends RefCounted
## Research prices, times, requirements and effects shared by UI and both players.
##
## Every research is timed and happens in one building's single research slot
## (GameManager.try_start_research). Effects land at completion:
##   "effects": {modifier key: amount} is added to the GameManager modifier
##       registry (docs/round2_contracts.md). Fraction keys (gather_*, carry,
##       villager_speed) store +0.2 for +20% so they survive a unit rescale.
##   "tier": {"unit_type", "tier"} raises a unit line (UnitData.UNIT_TIERS).
##   "requires": id of the research that must be finished first; the follow-up
##       replaces its predecessor's card once that is done.
## All amounts here are tuning data: retune freely (workstream E).

const ICON_DIR: String = "res://assets/ui/icons/"

## Age-up is research `age_<target>` in a Town Center slot. Costs stay in
## SkirmishData.get_age_up_cost; these are the timed parts.
const AGE_RESEARCH_PREFIX: String = "age_"
## The plans each age offers (Plans). An age bought without one gets the
## default. The id of the running research carries the plan: "age_2_raiders".
const AGE_PLANS: Dictionary = {2: ["raiders", "settlers"], 3: ["besiegers", "guardians"]}
const DEFAULT_PLANS: Dictionary = {2: "settlers", 3: "besiegers"}
## Who comes at once with a plan, room in town or not.
const PLAN_MEN: Dictionary = {
	"raiders": {"kind": UnitData.UnitType.CAVALRY, "count": 2},
	"besiegers": {"kind": UnitData.UnitType.SIEGE, "count": 1},
	"guardians": {"kind": UnitData.UnitType.INFANTRY, "count": 3},
}
## SkirmishData.GUARDIANS_HOLD_SECONDS as it is read.
const GUARDIANS_CLOCK: String = "2:00"
const PLAN_PREFIX: String = "plan_"
## Registry: 1.0 once a player has had two Town Centers.
const SECOND_TOWN_KEY: String = "second_town"
const AGE_UP_TIMES: Dictionary = {2: 20.0, 3: 25.0}
## target age -> {"count": completed buildings needed, "types": [BuildingType]}.
## Feel pass (2026-11-16): Feudal needs no building; Castle needs one Feudal
## building so the player has chosen a direction, not three chores.
const AGE_UP_REQUIREMENTS: Dictionary = {
	3: {"count": 1, "types": [BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.BLACKSMITH]},
}

## Everything that can be bought. What is not in here is in no list and no count.
const RESEARCH_DEFS: Array[Dictionary] = [
	# --- Resource Camp ---
	{"id": "tools", "name": "Tools", "short": "Tools", "desc": "+25% wood, gold and load", "cost": {"food": 200, "wood": 100}, "time": 25.0, "building_type": BuildingData.BuildingType.RESOURCE_CAMP, "age_required": 2, "icon": ICON_DIR + "tech_axe.svg", "effects": {"gather_wood": 0.25, "gather_gold": 0.25, "carry": 0.25}},
	{"id": "horse_collar", "name": "Horse Collar", "short": "Collar", "desc": "Farms +20%", "cost": {"food": 75, "wood": 75}, "time": 20.0, "building_type": BuildingData.BuildingType.RESOURCE_CAMP, "age_required": 2, "icon": ICON_DIR + "tech_collar.svg", "effects": {"gather_food_farm": 0.20}},
	# --- Blacksmith ---
	{"id": "forging", "name": "Forging", "short": "Forging", "desc": "+1 Attack", "cost": {"food": 100, "gold": 50}, "time": 25.0, "building_type": BuildingData.BuildingType.BLACKSMITH, "age_required": 2, "icon": ICON_DIR + "tech_sword.svg", "effects": {"attack": 1.0}},
	{"id": "iron_casting", "name": "Iron Casting", "short": "Iron Cast", "desc": "+1 Attack", "cost": {"food": 200, "gold": 120}, "time": 35.0, "building_type": BuildingData.BuildingType.BLACKSMITH, "age_required": 3, "requires": "forging", "icon": ICON_DIR + "tech_sword2.svg", "effects": {"attack": 1.0, "range_ranged": 1.0}},
	{"id": "scale_mail", "name": "Scale Mail", "short": "Mail", "desc": "+1 Armor", "cost": {"food": 100, "gold": 50}, "time": 25.0, "building_type": BuildingData.BuildingType.BLACKSMITH, "age_required": 2, "icon": ICON_DIR + "tech_shield.svg", "effects": {"armor": 1.0}},
	{"id": "chain_mail", "name": "Chain Mail", "short": "Chain", "desc": "+1 Armor", "cost": {"food": 200, "gold": 120}, "time": 35.0, "building_type": BuildingData.BuildingType.BLACKSMITH, "age_required": 3, "requires": "scale_mail", "icon": ICON_DIR + "tech_shield2.svg", "effects": {"armor": 1.0}},
	# --- Watch Tower ---
	{"id": "stone_keep", "name": "Stone Keep", "short": "Keep", "desc": "Tough towers", "cost": {"wood": 150, "gold": 100}, "time": 30.0, "building_type": BuildingData.BuildingType.WATCH_TOWER, "age_required": 3, "icon": ICON_DIR + "tech_keep.svg", "effects": {"tower_hp": 300.0, "tower_damage": 3.0}},
	# --- Unit lines (same UnitType, higher tier) ---
	{"id": "man_at_arms", "name": "Man-at-Arms", "short": "Man-at-Arms", "desc": "Stronger infantry", "cost": {"food": 200, "gold": 100}, "time": 25.0, "building_type": BuildingData.BuildingType.BARRACKS, "age_required": 2, "icon": ICON_DIR + "tier2.svg", "tier": {"unit_type": UnitData.UnitType.INFANTRY, "tier": 2}},
	{"id": "champion", "name": "Champion", "short": "Champion", "desc": "Elite infantry", "cost": {"food": 300, "gold": 150}, "time": 35.0, "building_type": BuildingData.BuildingType.BARRACKS, "age_required": 3, "requires": "man_at_arms", "icon": ICON_DIR + "tier3.svg", "tier": {"unit_type": UnitData.UnitType.INFANTRY, "tier": 3}},
	{"id": "crossbowman", "name": "Crossbowman", "short": "Crossbow", "desc": "Stronger archers", "cost": {"food": 200, "gold": 125}, "time": 35.0, "building_type": BuildingData.BuildingType.ARCHERY_RANGE, "age_required": 2, "icon": ICON_DIR + "tier2.svg", "tier": {"unit_type": UnitData.UnitType.ARCHER, "tier": 2}},
	{"id": "knight", "name": "Knight", "short": "Knight", "desc": "Stronger Riders", "cost": {"food": 400, "gold": 200}, "time": 40.0, "building_type": BuildingData.BuildingType.STABLE, "age_required": 3, "icon": ICON_DIR + "tier2.svg", "tier": {"unit_type": UnitData.UnitType.CAVALRY, "tier": 2}},
	# --- Unique technologies (Round 2 workstream C) ---
	# "civilization" limits a row to one kingdom: it is hidden from, and cannot
	# be researched by, anyone else (TechData.is_available_to). Effects use the
	# registry: `civ_*` keys are read by UnitAbilities, `<stat>_mult_<unit type>`
	# fractions by UnitData.get_unit_stats.
	{"id": "chivalry", "name": "Chivalry", "short": "Chivalry", "desc": "Charge twice as often", "cost": {"food": 200, "gold": 150}, "time": 30.0, "building_type": BuildingData.BuildingType.STABLE, "age_required": 3, "civilization": CivilizationData.Civilization.CROWNLANDS, "icon": ICON_DIR + "tech_chivalry.svg", "effects": {"civ_charge_recharge": -11.0, "hp_mult_3": 0.12}},
	{"id": "yeomen", "name": "Yeomen", "short": "Yeomen", "desc": "+1 Range", "cost": {"wood": 150, "gold": 150}, "time": 30.0, "building_type": BuildingData.BuildingType.ARCHERY_RANGE, "age_required": 3, "civilization": CivilizationData.Civilization.VERDANT_LEAGUE, "icon": ICON_DIR + "tech_yeomen.svg", "effects": {"range_ranged": 1.0}},
	{"id": "yam", "name": "Yam", "short": "Yam", "desc": "Riders +10% speed, Pillage x2", "cost": {"food": 150, "gold": 100}, "time": 25.0, "building_type": BuildingData.BuildingType.STABLE, "age_required": 2, "civilization": CivilizationData.Civilization.SUNSTRIDE_CLANS, "icon": ICON_DIR + "tech_yam.svg", "effects": {"speed_mult_3": 0.10, "speed_mult_4": 0.10, "civ_pillage": 1.0}},
]

## Come with the second and the third age and are never bought. "line" is what they do.
const PLAN_DEFS: Array[Dictionary] = [
	{"id": "plan_raiders", "name": "Raiders", "short": "2 Riders, triple loot", "line": "2 Riders join you. Slain villagers and burnt houses pay triple.", "effects": {"raid_loot": 2.0}},
	{"id": "plan_settlers", "name": "Settlers", "short": "2nd Town half price", "line": "Your second Town Center costs half.", "effects": {}},
	{"id": "plan_besiegers", "name": "Besiegers", "short": "1 Siege, half price", "line": "A Siege engine joins you. Siege and its Workshop cost half.", "effects": {}},
	{"id": "plan_guardians", "name": "Guardians", "short": "3 Warriors, Site in " + GUARDIANS_CLOCK, "line": "3 Warriors join you. You win by holding the Sacred Site for %s." % GUARDIANS_CLOCK, "effects": {}},
]

## What the first Range, Stable or Smithy brings, once a match (Firsts).
const FIRST_PREFIX: String = "first_"
const FIRST_DEFS: Array[Dictionary] = [
	{"id": "first_range", "name": "First Range", "line": "Your Archers cost less.", "their_line": "Their Archers cost less", "building_type": BuildingData.BuildingType.ARCHERY_RANGE, "effects": {}},
	{"id": "first_stable", "name": "First Stable", "line": "Your Riders cost less.", "their_line": "Their Riders cost less", "building_type": BuildingData.BuildingType.STABLE, "effects": {}},
	{"id": "first_smithy", "name": "First Smithy", "line": "Your soldiers deal 1 more damage.", "their_line": "Their soldiers deal 1 more damage", "building_type": BuildingData.BuildingType.BLACKSMITH, "effects": {"attack": 1.0}},
]
## Unit type -> the gift that makes it cheaper, and the share of the price that is left.
const FIRST_CHEAPER: Dictionary = {UnitData.UnitType.ARCHER: "first_range", UnitData.UnitType.CAVALRY: "first_stable"}
const FIRST_PRICE: float = 0.85

## No longer for sale. Saves may hold them finished or in work.
const OLD_RESEARCH_DEFS: Array[Dictionary] = [
	{"id": "loom", "name": "Loom", "desc": "+10 Villager HP", "cost": {"gold": 50}, "time": 15.0, "building_type": BuildingData.BuildingType.TOWN_CENTER, "age_required": 1, "icon": ICON_DIR + "tech_loom.svg", "effects": {"villager_hp": 10.0}},
	{"id": "wheelbarrow", "name": "Wheelbarrow", "short": "Barrow", "desc": "Carry +35%, walk +10%", "cost": {"food": 175, "wood": 50}, "time": 25.0, "building_type": BuildingData.BuildingType.TOWN_CENTER, "age_required": 2, "icon": ICON_DIR + "tech_cart.svg", "effects": {"carry": 0.35, "villager_speed": 0.10}},
	{"id": "double_bit_axe", "name": "Double-Bit Axe", "short": "Axe", "desc": "+20% wood", "cost": {"food": 100, "wood": 50}, "time": 20.0, "building_type": BuildingData.BuildingType.RESOURCE_CAMP, "age_required": 2, "icon": ICON_DIR + "tech_axe.svg", "effects": {"gather_wood": 0.20}},
	{"id": "gold_panning", "name": "Gold Panning", "short": "Panning", "desc": "+20% gold", "cost": {"food": 100, "wood": 75}, "time": 20.0, "building_type": BuildingData.BuildingType.RESOURCE_CAMP, "age_required": 2, "icon": ICON_DIR + "tech_pan.svg", "effects": {"gather_gold": 0.20}},
	{"id": "fletching", "name": "Fletching", "short": "Fletching", "desc": "+1 Range", "cost": {"food": 100, "gold": 50}, "time": 25.0, "building_type": BuildingData.BuildingType.BLACKSMITH, "age_required": 2, "icon": ICON_DIR + "tech_arrow.svg", "effects": {"range_ranged": 1.0}},
	{"id": "hand_cart", "name": "Hand Cart", "short": "Hand Cart", "desc": "+15% all gathering", "cost": {"food": 300, "wood": 200}, "time": 45.0, "building_type": BuildingData.BuildingType.TOWN_CENTER, "age_required": 3, "requires": "wheelbarrow", "icon": ICON_DIR + "tech_cart2.svg", "effects": {"gather_all": 0.15}},
]

## Health every Villager gains for free when the second age arrives (once Loom).
const FREE_VILLAGER_HEALTH: float = 10.0

## Unique technologies sit in the same list; an AI skips other kingdoms' rows.
## Order an AI works through its own idle buildings (economy and unit lines,
## then the Blacksmith). Unknown ids are skipped.
const AI_PRIORITY: Array[String] = ["tools", "man_at_arms", "knight", "crossbowman", "horse_collar", "forging", "scale_mail", "yam", "chivalry", "yeomen", "champion", "iron_casting", "chain_mail", "stone_keep"]
## The subset an Easy AI may research.
const AI_EASY_IDS: Array[String] = ["man_at_arms", "champion", "crossbowman", "knight"]
## A better kind of soldier pays only for a long line: Medium and Hard buy it
## with this many of them alive.
const AI_LINE_WORTH_UPGRADING: int = 10

## [words, the effects whose numbers they need, in order]. The first line that
## fits an effect says it; one with two effects needs both.
const EFFECT_LINES: Array[Array] = [
	["Cut wood %d%% and mine gold %d%% faster, carry %d%% more.", "gather_wood", "gather_gold", "carry"],
	["Villagers carry %d%% more and walk %d%% faster.", "carry", "villager_speed"],
	["Villagers chop wood %d%% faster.", "gather_wood"],
	["Villagers mine gold %d%% faster.", "gather_gold"],
	["Villagers farm %d%% faster.", "gather_food_farm"],
	["Soldiers deal %d more damage.", "attack"],
	["Units take %d less damage from every hit.", "armor"],
	["Archers shoot %d tile farther.", "range_ranged"],
	["Watch Towers have %d more health and deal %d more damage.", "tower_hp", "tower_damage"],
	["Riders rest %d seconds less and have %d%% more health.", "civ_charge_recharge", "hp_mult_3"],
	["Riders and Scouts ride %d%% faster.", "speed_mult_3"],
	["Pillage pays %d%% more gold.", "civ_pillage"],
]

static func get_research_definition(research_id: String) -> Dictionary:
	for definition: Dictionary in RESEARCH_DEFS + PLAN_DEFS + FIRST_DEFS + OLD_RESEARCH_DEFS:
		if String(definition["id"]) == research_id:
			return definition.duplicate(true)
	return {}


static func is_for_sale(research_id: String) -> bool:
	return RESEARCH_DEFS.any(func(definition: Dictionary) -> bool: return definition["id"] == research_id)


static func is_available_to(definition: Dictionary, civilization: int) -> bool:
	## False only for another kingdom's unique technology.
	return not definition.has("civilization") or int(definition["civilization"]) == CivilizationData.normalize(civilization)


static func get_research_time(research_id: String) -> float:
	if is_age_research(research_id):
		return float(AGE_UP_TIMES.get(age_research_target(research_id), 0.0))
	return float(get_research_definition(research_id).get("time", 0.0))


static func get_research_name(research_id: String) -> String:
	if is_age_research(research_id):
		var target_age: int = age_research_target(research_id)
		return SkirmishData.AGE_NAMES[target_age - 1] if target_age >= 1 and target_age <= SkirmishData.AGE_NAMES.size() else "Next Age"
	return str(get_research_definition(research_id).get("name", research_id))


## What an upgrade does, with its numbers, in one line. Built from the row's
## own effects, so the words follow the tuning. With a player, the numbers of a
## unit upgrade are those of that kingdom.
static func get_effect_line(research_id: String, player_id: int = -1) -> String:
	if is_age_research(research_id):
		var opens: String = "Opens %s: new buildings, units and upgrades." % get_research_name(research_id)
		var plan: String = age_research_plan(research_id)
		return opens if plan.is_empty() else "%s %s" % [opens, get_effect_line(PLAN_PREFIX + plan)]
	var definition: Dictionary = get_research_definition(research_id)
	if definition.has("line"):
		return definition["line"]
	if definition.has("tier"):
		return _tier_line(int(definition["tier"]["unit_type"]), int(definition["tier"]["tier"]), player_id)
	var effects: Dictionary = definition.get("effects", {})
	var lines: PackedStringArray = []
	var together: Array = []
	for group: Array in EFFECT_LINES:
		var words: String = group[0]
		var numbers: Array = []
		for key: String in group.slice(1):
			if effects.has(key) and key not in together:
				numbers.append(_effect_number(key, float(effects[key])))
		if numbers.size() == group.size() - 1:
			together.append_array(group.slice(1))
			lines.append(words % numbers)
	return " ".join(lines)


static func _effect_number(key: String, amount: float) -> int:
	var fraction: bool = key.begins_with("gather_") or key in ["carry", "villager_speed"] or key.contains("_mult_") or key == "civ_pillage"
	return roundi(absf(amount) * (100.0 if fraction else 1.0))


static func _tier_line(unit_type: int, tier: int, player_id: int) -> String:
	var tiers: Dictionary = UnitData.UNIT_TIERS.get(unit_type, {})
	var now: Dictionary = tiers.get(tier, {})
	var before: Dictionary = tiers.get(tier - 1, {})
	var gains: Array[int] = []
	for key: String in ["hp_mult", "damage_mult"]:
		gains.append(roundi((float(now.get(key, 1.0)) / float(before.get(key, 1.0)) - 1.0) * 100.0))
	var names: String = UnitData.plural_name(UnitData.get_unit_name(unit_type))
	# Armor is a few whole points, so it is told in points and after rounding.
	var armor: int = int(UnitData.get_unit_stats(unit_type, player_id, tier)["armor"]) - int(UnitData.get_unit_stats(unit_type, player_id, tier - 1)["armor"])
	if armor > 0:
		return "%s hit %d%% harder, have %d%% more health and %d more armor." % [names, gains[1], gains[0], armor]
	return "%s hit %d%% harder and have %d%% more health." % [names, gains[1], gains[0]]


static func get_successor_id(research_id: String) -> String:
	## The research that lists `research_id` as its requirement, or "".
	for definition: Dictionary in RESEARCH_DEFS:
		if str(definition.get("requires", "")) == research_id:
			return str(definition["id"])
	return ""


static func age_research_id(target_age: int, plan: String = "") -> String:
	return AGE_RESEARCH_PREFIX + str(target_age) + ("" if plan.is_empty() else "_" + plan)


## The plan of an age that is reached without one, or "".
static func default_plan(age: int) -> String:
	return DEFAULT_PLANS.get(age, "")


## "age_2", "age_3", "age_2_raiders"; a plan the age does not offer is none.
static func is_age_research(research_id: String) -> bool:
	var parts: PackedStringArray = research_id.split("_")
	return research_id.begins_with(AGE_RESEARCH_PREFIX) and parts[1].is_valid_int() \
		and (parts.size() == 2 or parts.size() == 3 and parts[2] in AGE_PLANS.get(int(parts[1]), []))


static func age_research_target(research_id: String) -> int:
	return int(research_id.get_slice("_", 1)) if is_age_research(research_id) else 0


static func age_research_plan(research_id: String) -> String:
	return research_id.get_slice("_", 2) if is_age_research(research_id) and research_id.get_slice_count("_") == 3 else ""


## One age with any plan is one research: it runs once.
static func is_same_research(one: String, other: String) -> bool:
	return one == other or is_age_research(one) and age_research_target(one) == age_research_target(other)


static func describe_age_requirement(target_age: int) -> String:
	## Short "Need X" copy for the blocked age card and button.
	var requirement: Dictionary = AGE_UP_REQUIREMENTS.get(target_age, {})
	if requirement.is_empty():
		return ""
	var names: PackedStringArray = []
	for building_type: int in requirement["types"]:
		names.append(BuildingData.get_building_name(building_type))
	var count: int = int(requirement["count"])
	if count <= 1:
		return "Need a %s" % " or ".join(names)
	return "Need %d of: %s" % [count, ", ".join(names)]
