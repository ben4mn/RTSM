class_name MapData
## Shared tile/map constants and enums used across the map system.

enum MapArchetype { OPEN_PLAINS, RIVER_CROSSINGS, WOODLAND_FLANKS, TWIN_LAKES, GOLDEN_BASIN }

const MAP_ARCHETYPES: Dictionary = {
	MapArchetype.OPEN_PLAINS: {"name": "Open Plains", "description": "Roomy homesteads and open approaches. Expand into rich side clearings."},
	MapArchetype.RIVER_CROSSINGS: {"name": "River Crossings", "description": "Three broad crossings connect rich banks. Build behind one and raid another."},
	MapArchetype.WOODLAND_FLANKS: {"name": "Woodland Flanks", "description": "Deep woods frame broad routes and sheltered expansion clearings."},
	MapArchetype.TWIN_LAKES: {"name": "Twin Lakes", "description": "Large lakes frame the middle. Broad outer routes reward raids."},
	MapArchetype.GOLDEN_BASIN: {"name": "Golden Basin", "description": "A wooded rim surrounds an open basin rich in contested gold. Control the approaches."},
}


static func normalize_archetype(value: int) -> int:
	return value if MAP_ARCHETYPES.has(value) else MapArchetype.OPEN_PLAINS


static func get_archetype_name(value: int) -> String:
	return str(MAP_ARCHETYPES[normalize_archetype(value)]["name"])


static func get_archetype_description(value: int) -> String:
	return str(MAP_ARCHETYPES[normalize_archetype(value)]["description"])


## Tile types present on the map.
enum TileType {
	GRASS,
	WATER,
	FOREST,
	GOLD_MINE,
	BERRY_BUSH,
	STONE,
	SACRED_SITE,
	GRASS_ALT,    ## Visual variant — plain grass.
	GRASS_DARK,   ## Visual variant — darker grass.
}

## Fog-of-war visibility states.
enum FogState {
	UNEXPLORED,  ## Never seen — fully black.
	EXPLORED,    ## Previously seen — dimmed / greyed out.
	VISIBLE,     ## Currently in a unit's line of sight.
}

## Generator5 preserves the roomy 88-tile field and guarantees equal starts,
## while seeds vary lanes, expansion positions, home groves and finite stock.
## Older generators give a different battlefield; online peers must agree.
## Generator6: six opening berry bushes, plus the wildlife placement pass
## (scripts/map/wildlife_placement.gd) that both peers derive from the seed.
const GENERATOR_VERSION := 6
const MAP_WIDTH := 88
const MAP_HEIGHT := 88

## Isometric tile size in pixels.
const TILE_WIDTH := 64
const TILE_HEIGHT := 32

## Canonical conversion for gameplay ranges. UnitData and BuildingData express
## attack/vision ranges in range tiles; runtime distance checks use world units.
## A range tile is half an isometric tile's screen height (16 world units).
const WORLD_UNITS_PER_RANGE_TILE := float(TILE_HEIGHT) * 0.5

## Exact natural-resource interaction radius shared by route preflight and
## Villager arrival checks. An adjacent isometric tile center is ~35.78px away.
const RESOURCE_GATHER_INTERACTION_RADIUS_WORLD: float = 36.0


static func range_tiles_to_world(range_tiles: float) -> float:
	return range_tiles * WORLD_UNITS_PER_RANGE_TILE


static func world_to_range_tiles(world_units: float) -> float:
	return world_units / WORLD_UNITS_PER_RANGE_TILE

## Movement cost multiplier for forest tiles (slows movement).
const FOREST_MOVE_COST := 2.5


## Whether a tile blocks ground movement.
static func is_obstacle(tile_type: TileType) -> bool:
	return tile_type == TileType.WATER

## Whether a tile is walkable open ground (grass or grass variant).
static func is_grass(tile_type: TileType) -> bool:
	return tile_type in [TileType.GRASS, TileType.GRASS_ALT, TileType.GRASS_DARK]
