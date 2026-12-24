class_name AgeDressing
extends Node2D
## What a building gains with the ages: paved ground with a kerb and something
## green or packed by the door in Age II, the owner's colour and gold round the
## ground and a banner or a fire in Age III, each kingdom in its own way.
## Presentation only. Built once and again only when something it shows changes.
##
## Every piece is in one picture, painted by tools/age_dressing_art.

const ATLAS: Texture2D = preload("res://assets/buildings/age_dressing.png")
const ATLAS_SCALE: float = 3.0 # Atlas pixels per world unit.
const NODE_NAME: StringName = &"AgeDressing"
## Above the terrain and its flowers, below the placement grid and all that stands.
const GROUND_Z: int = -6
const GROUND_INSET: float = 0.07 # Tiles kept free inside the footprint's edge.
const RIM_TILES: float = 27.0 / 96.0
const KINGDOMS: Array[String] = ["french", "english", "mongols"]
const OWNERS: Array[String] = ["blue", "red"]

## Where the pieces stand, in footprint sizes from its center, and how large.
## The side pieces stand a little behind the corner, so people beside it are in front.
const PROP_AT := Vector2(0.38, -0.04)
const LEFT_AT := Vector2(-0.41, -0.04)
const TOWER_AT := Vector2(0.42, -0.04) # Where its cloth flies clear of the walls.
const TOWN_FIRES: Array[Vector2] = [Vector2(-0.22, 0.27), Vector2(0.22, 0.27)]
const TOWN_FIRE_SCALE: float = 1.2
const SCALES: Dictionary = {
	BuildingData.BuildingType.TOWN_CENTER: 1.45, BuildingData.BuildingType.HOUSE: 0.95, BuildingData.BuildingType.BLACKSMITH: 0.95,
	BuildingData.BuildingType.RESOURCE_CAMP: 0.95, BuildingData.BuildingType.FARM: 0.85, BuildingData.BuildingType.WATCH_TOWER: 0.8,
}
const DEFAULT_SCALE: float = 1.15
## People live and work by the fire here; the others fly a banner.
const FIRESIDE: Array[int] = [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.BLACKSMITH]

## Too small or too full at the side for anything but the paving in Age II.
const BARE_SIDE: Array[int] = [BuildingData.BuildingType.FARM, BuildingData.BuildingType.RESOURCE_CAMP, BuildingData.BuildingType.BLACKSMITH, BuildingData.BuildingType.WATCH_TOWER]

## The wave through a town that reaches an age.
const WAVE_SECONDS: float = 1.0 # Until the farthest building starts.
const POP_SECONDS: float = 0.42
const GLOW := Color(1.0, 0.82, 0.38)

## Piece -> [place in the atlas, its foot inside that].
const PIECES: Dictionary = {
	&"banner_english_blue": [Rect2(279, 3, 108, 204), Vector2(18, 195)],
	&"banner_english_red": [Rect2(393, 3, 108, 204), Vector2(18, 195)],
	&"banner_french_blue": [Rect2(507, 3, 90, 204), Vector2(45, 195)],
	&"banner_french_red": [Rect2(603, 3, 90, 204), Vector2(45, 195)],
	&"banner_mongols_blue": [Rect2(3, 3, 132, 222), Vector2(45, 213)],
	&"banner_mongols_red": [Rect2(141, 3, 132, 222), Vector2(45, 213)],
	&"fire_english": [Rect2(399, 231, 132, 159), Vector2(66, 147)],
	&"fire_french": [Rect2(537, 231, 132, 159), Vector2(66, 147)],
	&"fire_mongols": [Rect2(675, 231, 132, 159), Vector2(66, 147)],
	&"floor_english": [Rect2(699, 3, 192, 192), Vector2(0, 0)],
	&"floor_french": [Rect2(3, 231, 192, 192), Vector2(0, 0)],
	&"floor_mongols": [Rect2(201, 231, 192, 192), Vector2(0, 0)],
	&"prop_english": [Rect2(813, 333, 90, 90), Vector2(45, 81)],
	&"prop_french": [Rect2(897, 3, 78, 120), Vector2(39, 111)],
	&"prop_mongols": [Rect2(813, 231, 102, 96), Vector2(51, 84)],
	&"rim_english_2": [Rect2(399, 396, 96, 27), Vector2(0, 0)],
	&"rim_english_3_blue": [Rect2(537, 396, 96, 27), Vector2(0, 0)],
	&"rim_english_3_red": [Rect2(675, 396, 96, 27), Vector2(0, 0)],
	&"rim_french_2": [Rect2(921, 231, 96, 27), Vector2(0, 0)],
	&"rim_french_3_blue": [Rect2(921, 264, 96, 27), Vector2(0, 0)],
	&"rim_french_3_red": [Rect2(921, 297, 96, 27), Vector2(0, 0)],
	&"rim_mongols_2": [Rect2(921, 330, 96, 27), Vector2(0, 0)],
	&"rim_mongols_3_blue": [Rect2(921, 363, 96, 27), Vector2(0, 0)],
	&"rim_mongols_3_red": [Rect2(921, 396, 96, 27), Vector2(0, 0)],
	&"step_english": [Rect2(699, 201, 96, 15), Vector2(0, 0)],
	&"step_french": [Rect2(3, 429, 96, 15), Vector2(0, 0)],
	&"step_mongols": [Rect2(105, 429, 96, 15), Vector2(0, 0)],
}

var _shown: Array = [] # What it was built for; the same again is no work.
var builds: int = 0
var _pop: Tween = null


class Ground extends Node2D:
	var tiles: Vector2i
	var floor_piece: StringName
	var rim_piece: StringName
	var step_piece: StringName

	func _draw() -> void:
		var half := Vector2(tiles) * 0.5
		var right := Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT) * 0.5
		var left := Vector2(-right.x, right.y)
		# One unit is one tile here, with the middle of the footprint at zero.
		var flat := Transform2D(right, left, Vector2.ZERO)
		draw_set_transform_matrix(flat)
		var paving: Rect2 = PIECES[floor_piece][0]
		for x: int in tiles.x:
			for y: int in tiles.y:
				var source := Rect2(paving.position + Vector2(x % 2, y % 2) * paving.size * 0.5, paving.size * 0.5)
				var cell := Rect2(Vector2(x, y) - half, Vector2.ONE).intersection(Rect2(-half, tiles).grow(-GROUND_INSET))
				draw_texture_rect_region(ATLAS, cell, source)
		var edge: Vector2 = half - Vector2.ONE * GROUND_INSET
		var step: Rect2 = PIECES[step_piece][0]
		var drop := Vector2(0.0, 1.0)
		for index: int in tiles.x:
			draw_set_transform_matrix(Transform2D(right, drop, flat * Vector2(-edge.x, edge.y)))
			draw_texture_rect_region(ATLAS, Rect2(index * 2.0 * edge.x / tiles.x, -0.5, 2.0 * edge.x / tiles.x, step.size.y / ATLAS_SCALE), step)
		for index: int in tiles.y:
			draw_set_transform_matrix(Transform2D(-left, drop, flat * edge))
			draw_texture_rect_region(ATLAS, Rect2(index * 2.0 * edge.y / tiles.y, -0.5, 2.0 * edge.y / tiles.y, step.size.y / ATLAS_SCALE), step)
		var rim: Rect2 = PIECES[rim_piece][0]
		for side: int in 4:
			var along: float = edge.x if side % 2 == 0 else edge.y
			var count: int = tiles.x if side % 2 == 0 else tiles.y
			draw_set_transform_matrix(flat * Transform2D(side * PI * 0.5, Vector2.ZERO))
			for index: int in count:
				draw_texture_rect_region(ATLAS, Rect2(-along + index * 2.0 * along / count, -(edge.y if side % 2 == 0 else edge.x), 2.0 * along / count, RIM_TILES), rim)


## Dresses `host`, a building or the memory of one, for an age. `center` is the
## middle of its footprint. Returns null when there is nothing to show.
static func dress(host: Node2D, type: int, owner: int, tiles: Vector2i, center: Vector2, age: int) -> AgeDressing:
	var dressing: AgeDressing = host.get_node_or_null(NodePath(NODE_NAME)) as AgeDressing
	if dressing == null:
		if age < 2 or NetworkSession.server_mode:
			return null
		dressing = AgeDressing.new()
		dressing.name = NODE_NAME
		dressing.y_sort_enabled = true
		dressing.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		host.add_child(dressing)
	dressing.position = center
	dressing._build(type, owner, tiles, age)
	return dressing


func _build(type: int, owner: int, tiles: Vector2i, age: int) -> void:
	var kingdom: String = KINGDOMS[clampi(CivilizationData.for_player(owner), 0, KINGDOMS.size() - 1)]
	var wanted: Array = [type, owner, kingdom, tiles, age]
	if wanted == _shown:
		return
	_shown = wanted
	builds += 1
	if _pop != null:
		_pop.kill()
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	if age < 2:
		return
	var side: String = OWNERS[clampi(owner, 0, 1)]
	var ground := Ground.new()
	ground.name = "Ground"
	ground.z_index = GROUND_Z
	ground.tiles = tiles
	ground.floor_piece = StringName("floor_" + kingdom)
	ground.step_piece = StringName("step_" + kingdom)
	ground.rim_piece = StringName("rim_%s_2" % kingdom if age == 2 else "rim_%s_3_%s" % [kingdom, side])
	add_child(ground)
	var size := Vector2(tiles.x * MapData.TILE_WIDTH, tiles.y * MapData.TILE_HEIGHT)
	var piece_scale: float = SCALES.get(type, DEFAULT_SCALE)
	if not type in BARE_SIDE:
		_stand("prop_" + kingdom, PROP_AT * size, piece_scale)
	if age < 3:
		return
	_stand("fire_" + kingdom if type in FIRESIDE else "banner_%s_%s" % [kingdom, side], (TOWER_AT if type == BuildingData.BuildingType.WATCH_TOWER else LEFT_AT) * size, piece_scale)
	if type == BuildingData.BuildingType.TOWN_CENTER:
		for place: Vector2 in TOWN_FIRES:
			_stand("fire_" + kingdom, place * size, TOWN_FIRE_SCALE)


## Each piece sorts by its own foot, so people walk in front of it and behind it.
func _stand(piece: String, foot: Vector2, piece_scale: float) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = ATLAS
	sprite.region_enabled = true
	sprite.region_rect = PIECES[StringName(piece)][0]
	sprite.centered = false
	sprite.offset = -PIECES[StringName(piece)][1]
	sprite.scale = Vector2.ONE * piece_scale / ATLAS_SCALE
	sprite.position = foot
	add_child(sprite)


## The new age arrives at one building: `change` puts the new look on after
## `delay`, then it springs up from the ground.
static func celebrate(building: Node2D, art: Sprite2D, delay: float, change: Callable) -> void:
	if GameManager.reduced_motion:
		change.call()
		return
	var tween: Tween = building.create_tween()
	tween.tween_interval(maxf(0.001, delay))
	tween.tween_callback(func() -> void:
		change.call()
		var dressing: AgeDressing = building.get_node_or_null(NodePath(NODE_NAME)) as AgeDressing
		if dressing != null:
			dressing._spring()
		if not GameManager.reduced_flashes and art != null and art.texture != null:
			_glow(art)
	)


func _spring() -> void:
	if get_child_count() == 0 or (_pop != null and _pop.is_running()):
		return
	_pop = create_tween().set_parallel()
	for child: Node2D in get_children():
		var full: Vector2 = child.scale
		child.scale = full * (0.8 if child is Ground else 0.0)
		_pop.tween_property(child, "scale", full, POP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _glow(art: Sprite2D) -> void:
	var glow := Sprite2D.new()
	glow.name = "AgeGlow"
	glow.texture = art.texture
	glow.offset = art.offset
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = blend
	glow.modulate = Color(GLOW, 0.0)
	art.add_child(glow)
	var tween: Tween = glow.create_tween()
	tween.tween_property(glow, "modulate:a", 0.55, 0.12)
	tween.tween_property(glow, "modulate:a", 0.0, 0.45)
	tween.tween_callback(glow.queue_free)
