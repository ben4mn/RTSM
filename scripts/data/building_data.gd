class_name BuildingData
extends RefCounted

## Static data definitions for all building types in AOEM.
## `attack_range` values are range tiles and use MapData's shared conversion.

enum BuildingType {
	TOWN_CENTER,
	HOUSE,
	BARRACKS,
	ARCHERY_RANGE,
	STABLE,
	FARM,
	RESOURCE_CAMP = 6,
	SIEGE_WORKSHOP = 8,
	BLACKSMITH = 9,
	WATCH_TOWER = 10,
	TRADE_POST = 11,
}

## Keep a walkable tile between owned foundations, including their corners.
const BUILDING_CLEARANCE_TILES: int = 1

# Cost format: { "food": int, "wood": int, "gold": int }
# footprint: tile size in isometric grid (width x height)

const BUILDINGS: Dictionary = {
	BuildingType.TOWN_CENTER: {
		"name": "Town Center",
		"hp": 3500,
		"cost": { "food": 0, "wood": 300, "gold": 100 },
		"build_time": 45.0,
		# With the base 5 (GameManager), the opening five Villagers and Scout
		# leave room for two more Villagers before the first House (cap 8).
		"pop_provided": 5,  # Feel pass: the first House can wait until about 1:00
		# One capital and two expansions (BuildingData.get_max_count).
		"max_count": 3,
		"footprint": Vector2i(4, 4),
		"can_train": [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT],
		"age_required": 2,  # Paid expansion competes with saving for Castle.
		"drop_off": ["food", "wood", "gold"],
		# One short-range arrow buys retreat time; it does not shelter workers
		# across the whole resource pocket or replace a defending army.
		"attack_damage": 6,
		"attack_range": 8,
		"attack_interval": 2.0,
		"attack_projectile_speed": 300.0,
		"attack_buildings": false,
		# Guaranteed spawn resources are placed up to nine Chebyshev tiles
		# away. A 13-tile reveal covers that full starting pocket without
		# exposing the central objective roughly nineteen tiles away.
		"vision_radius": 13,
		"color": Color(0.85, 0.75, 0.35),
	},
	BuildingType.HOUSE: {
		"name": "House",
		"hp": 500,
		"cost": { "food": 0, "wood": 50, "gold": 0 },
		"build_time": 10.0,
		"pop_provided": 20,  # Four Houses reach 80
		"footprint": Vector2i(2, 2),
		"can_train": [],
		"age_required": 0,
		"drop_off": [],
		"color": Color(0.6, 0.45, 0.3),
	},
	BuildingType.BARRACKS: {
		"name": "Barracks",
		"hp": 1500,
		"cost": { "food": 0, "wood": 100, "gold": 0 },
		"build_time": 15.0,
		"pop_provided": 0,
		"footprint": Vector2i(3, 3),
		"can_train": [UnitData.UnitType.INFANTRY],
		"age_required": 1,
		"drop_off": [],
		"color": Color(0.65, 0.3, 0.3),
	},
	BuildingType.ARCHERY_RANGE: {
		"name": "Archery Range",
		"hp": 1200,
		"cost": { "food": 0, "wood": 100, "gold": 0 },
		"build_time": 15.0,
		"pop_provided": 0,
		"footprint": Vector2i(3, 3),
		"can_train": [UnitData.UnitType.ARCHER],
		"age_required": 2,
		"drop_off": [],
		"color": Color(0.3, 0.55, 0.3),
	},
	BuildingType.STABLE: {
		"name": "Stable",
		"hp": 1200,
		"cost": { "food": 0, "wood": 100, "gold": 0 },
		"build_time": 15.0,
		"pop_provided": 0,
		"footprint": Vector2i(3, 3),
		"can_train": [UnitData.UnitType.CAVALRY],
		"age_required": 2,
		"drop_off": [],
		"color": Color(0.5, 0.4, 0.25),
	},
	BuildingType.FARM: {
		"name": "Farm",
		"hp": 300,
		"cost": { "food": 0, "wood": 60, "gold": 0 },
		"build_time": 15.0,
		"pop_provided": 0,
		"footprint": Vector2i(2, 2),
		"can_train": [],
		"age_required": 0,
		"drop_off": [],
		"provides_food": true,
		"color": Color(0.75, 0.7, 0.3),
	},
	BuildingType.RESOURCE_CAMP: {
		"name": "Resource Camp",
		"hp": 600,
		"cost": { "food": 0, "wood": 80, "gold": 0 },
		"build_time": 10.0,
		"pop_provided": 0,
		"footprint": Vector2i(2, 2),
		"can_train": [],
		"age_required": 0,
		"drop_off": ["food", "wood", "gold"],
		"vision_radius": 10,  # Riders who come for its crew are seen in time.
		"color": Color(0.65, 0.53, 0.33),
	},
	BuildingType.SIEGE_WORKSHOP: {
		"name": "Siege Workshop",
		"hp": 1500,
		"cost": { "food": 0, "wood": 200, "gold": 150 },  # Round 2 E2: gold-heavy; wood starves Castle armies
		"build_time": 28.0,
		"pop_provided": 0,
		"footprint": Vector2i(3, 3),
		"can_train": [UnitData.UnitType.SIEGE],
		"age_required": 3,
		"drop_off": [],
		"color": Color(0.4, 0.4, 0.45),
	},
	BuildingType.BLACKSMITH: {
		"name": "Blacksmith",
		"hp": 1200,
		"cost": { "food": 0, "wood": 100, "gold": 0 },
		"build_time": 14.0,
		"pop_provided": 0,
		"footprint": Vector2i(2, 2),
		"can_train": [],
		"age_required": 2,
		"drop_off": [],
		"color": Color(0.45, 0.35, 0.35),
		"has_research": true,
	},
	# Only old saves hold one: see is_for_sale.
	BuildingType.TRADE_POST: {
		"name": "Trade Post", "hp": 850, "cost": {"food": 0, "wood": 200, "gold": 0},
		"build_time": 30.0, "pop_provided": 0, "footprint": Vector2i(2, 2),
		"can_train": [], "age_required": 2, "drop_off": [],
		"color": Color(0.72, 0.54, 0.22),
	},

	BuildingType.WATCH_TOWER: {
		"name": "Watch Tower",
		"hp": 600,
		"cost": { "food": 0, "wood": 100, "gold": 25 },
		"build_time": 20.0,
		"pop_provided": 0,
		"footprint": Vector2i(1, 1),
		"can_train": [],
		"age_required": 2,
		"drop_off": [],
		"color": Color(0.55, 0.45, 0.35),
		"attack_damage": 6,
		"attack_range": 6,
		"attack_interval": 1.5,
		"vision_radius": 8,
	},
}


## Vision radius in tiles without copying the whole stat block (hot path).
static func get_vision_radius(building_type: int) -> int:
	return int(BUILDINGS[building_type].get("vision_radius", 3)) if BUILDINGS.has(building_type) else 3


static func get_building_stats(building_type: int, player_id: int = -1) -> Dictionary:
	if BUILDINGS.has(building_type):
		var stats: Dictionary = BUILDINGS[building_type].duplicate(true)
		stats["cost"] = get_building_cost(building_type, player_id)
		stats["hp"] = roundi(float(stats["hp"]) * CivilizationData.get_building_hp_multiplier(CivilizationData.for_player(player_id)))
		return stats
	return {}


static func get_building_cost(building_type: int, player_id: int = -1) -> Dictionary:
	## `player_id` applies that player's kingdom price (French Farms, English Camps).
	if BUILDINGS.has(building_type):
		var cost: Dictionary = BUILDINGS[building_type]["cost"].duplicate()
		var half: bool = false
		if building_type == BuildingType.TOWN_CENTER and player_id >= 0:
			# SceneTree --script fixtures can compile data before autoload symbols exist.
			var scene_tree := Engine.get_main_loop() as SceneTree
			var game_manager: Node = scene_tree.root.get_node_or_null("GameManager") if scene_tree != null and scene_tree.root != null else null
			half = game_manager != null and game_manager.call("pays_half_for_town", player_id)
		if player_id >= 0:
			CivilizationData.scale_cost(cost, CivilizationData.get_building_cost_multiplier(CivilizationData.for_player(player_id), building_type))
			if half:
				halve(cost)
		return cost
	return { "food": 0, "wood": 0, "gold": 0 }


static func halve(cost: Dictionary) -> void:
	for resource: String in cost:
		cost[resource] = int(cost[resource]) / 2


static func get_max_count(building_type: int) -> int:
	## Most buildings are unlimited (0); a kingdom holds at most three Town Centers.
	return int(BUILDINGS.get(building_type, {}).get("max_count", 0))


static func get_building_name(building_type: int) -> String:
	if BUILDINGS.has(building_type):
		return BUILDINGS[building_type]["name"]
	return "Unknown"


static func can_train_units(building_type: int) -> bool:
	if BUILDINGS.has(building_type):
		return BUILDINGS[building_type]["can_train"].size() > 0
	return false


static func is_drop_off_for(building_type: int, resource: String) -> bool:
	if BUILDINGS.has(building_type):
		return resource in BUILDINGS[building_type]["drop_off"]
	return false


## A Trade Post in an old save keeps working, but nobody can buy another one
## or its Traders.
static func is_for_sale(building_type: int) -> bool:
	return BUILDINGS.has(building_type) and building_type != BuildingType.TRADE_POST


static func get_buildings_for_age(age: int) -> Array:
	var result: Array = []
	for key in BUILDINGS:
		if is_for_sale(key) and BUILDINGS[key]["age_required"] <= age:
			result.append(key)
	return result
