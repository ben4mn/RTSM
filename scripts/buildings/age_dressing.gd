class_name AgeDressing
extends Node2D
## What a building gains with the ages, each kingdom in its own way: paved
## ground with a kerb in Age II, with something green or packed beside the large
## ones, and the owner's colour round it in Age III, with cloth on some and two
## fires at the Town Center.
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
const SMALL_RIM_TILES: float = 0.19 # Two tiles wide: clear of the painted yard.
const KINGDOMS: Array[String] = ["french", "english", "mongols"]
const OWNERS: Array[String] = ["blue", "red"]

const TOWN: int = BuildingData.BuildingType.TOWN_CENTER
const TOWER: int = BuildingData.BuildingType.WATCH_TOWER
## Who has something beside it from Age II. The Mongol chest is low and hides
## behind a yurt, so it stands in front and only where there is room.
const WITH_PROP: Array[int] = [TOWN, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.SIEGE_WORKSHOP]
const WITH_CHEST: Array[int] = [TOWN, BuildingData.BuildingType.BARRACKS, BuildingData.BuildingType.STABLE]
## Who flies cloth in Age III. The Barracks has a painted flag of its own.
const WITH_BANNER: Array[int] = [TOWN, TOWER, BuildingData.BuildingType.ARCHERY_RANGE, BuildingData.BuildingType.STABLE, BuildingData.BuildingType.SIEGE_WORKSHOP]

## Where the pieces stand, in footprint sizes from its center, and how large.
## The side pieces stand a little behind the corner, so people beside it are in front.
const PROP_AT := Vector2(0.38, -0.04)
const CHEST_AT := Vector2(0.39, 0.07)
const LEFT_AT := Vector2(-0.41, -0.04)
const TOWER_AT := Vector2(0.42, -0.04) # Where its cloth flies clear of the walls.
const TOWN_FIRES: Array[Vector2] = [Vector2(-0.22, 0.27), Vector2(0.22, 0.27)]
const PROP_SCALE: float = 1.15
const BANNER_SCALE: float = 1.0
const TOWER_BANNER_SCALE: float = 0.8
const TOWN_FIRE_SCALE: float = 1.2
## The part of a fire that hides somebody; round it is only its light.
const FIRE_BODY := Rect2(37, 24, 58, 126)

## The wave through a town that reaches an age.
const WAVE_SECONDS: float = 1.0 # Until the farthest building starts.
const POP_SECONDS: float = 0.42
const GLOW := Color(1.0, 0.82, 0.38)

## Piece -> [place in the atlas, its foot inside that].
const PIECES: Dictionary = {
	&"banner_english_blue": [Rect2(555, 3, 108, 204), Vector2(18, 195)],
	&"banner_english_red": [Rect2(669, 3, 108, 204), Vector2(18, 195)],
	&"banner_french_blue": [Rect2(783, 3, 90, 204), Vector2(45, 195)],
	&"banner_french_red": [Rect2(879, 3, 90, 204), Vector2(45, 195)],
	&"banner_mongols_blue": [Rect2(3, 3, 132, 222), Vector2(45, 213)],
	&"banner_mongols_red": [Rect2(141, 3, 132, 222), Vector2(45, 213)],
	&"corner_english_2": [Rect2(873, 357, 27, 27), Vector2(0, 0)],
	&"corner_english_3_blue": [Rect2(873, 390, 27, 27), Vector2(0, 0)],
	&"corner_english_3_red": [Rect2(975, 168, 27, 27), Vector2(0, 0)],
	&"corner_french_2": [Rect2(597, 396, 27, 27), Vector2(0, 0)],
	&"corner_french_3_blue": [Rect2(735, 396, 27, 27), Vector2(0, 0)],
	&"corner_french_3_red": [Rect2(1113, 3, 27, 27), Vector2(0, 0)],
	&"corner_mongols_2": [Rect2(1113, 36, 27, 27), Vector2(0, 0)],
	&"corner_mongols_3_blue": [Rect2(1113, 69, 27, 27), Vector2(0, 0)],
	&"corner_mongols_3_red": [Rect2(1113, 102, 27, 27), Vector2(0, 0)],
	&"fire_english": [Rect2(975, 3, 132, 159), Vector2(66, 147)],
	&"fire_french": [Rect2(597, 231, 132, 159), Vector2(66, 147)],
	&"fire_mongols": [Rect2(735, 231, 132, 159), Vector2(66, 147)],
	&"floor_english": [Rect2(3, 231, 192, 192), Vector2(0, 0)],
	&"floor_french": [Rect2(201, 231, 192, 192), Vector2(0, 0)],
	&"floor_mongols": [Rect2(399, 231, 192, 192), Vector2(0, 0)],
	&"prop_english": [Rect2(957, 333, 90, 90), Vector2(45, 81)],
	&"prop_french": [Rect2(873, 231, 78, 120), Vector2(39, 111)],
	&"prop_mongols": [Rect2(957, 231, 102, 96), Vector2(51, 84)],
	&"rim_english_2": [Rect2(3, 429, 96, 27), Vector2(0, 0)],
	&"rim_english_3_blue": [Rect2(105, 429, 96, 27), Vector2(0, 0)],
	&"rim_english_3_red": [Rect2(207, 429, 96, 27), Vector2(0, 0)],
	&"rim_french_2": [Rect2(309, 429, 96, 27), Vector2(0, 0)],
	&"rim_french_3_blue": [Rect2(411, 429, 96, 27), Vector2(0, 0)],
	&"rim_french_3_red": [Rect2(513, 429, 96, 27), Vector2(0, 0)],
	&"rim_mongols_2": [Rect2(615, 429, 96, 27), Vector2(0, 0)],
	&"rim_mongols_3_blue": [Rect2(717, 429, 96, 27), Vector2(0, 0)],
	&"rim_mongols_3_red": [Rect2(819, 429, 96, 27), Vector2(0, 0)],
	&"step_english": [Rect2(975, 201, 96, 15), Vector2(0, 0)],
	&"step_french": [Rect2(921, 429, 96, 15), Vector2(0, 0)],
	&"step_mongols": [Rect2(1023, 429, 96, 15), Vector2(0, 0)],
	&"streamer_mongols_blue": [Rect2(279, 3, 132, 222), Vector2(45, 213)],
	&"streamer_mongols_red": [Rect2(417, 3, 132, 222), Vector2(45, 213)],
}

var _shown: Array = [] # What it was built for; the same again is no work.
var builds: int = 0
var _pop: Tween = null
var _fresh: Array[Node2D] = [] # What the last change added.


class Ground extends Node2D:
	var tiles: Vector2i
	var floor_piece: StringName
	var rim_piece: StringName
	var corner_piece: StringName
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
		var wide: float = RIM_TILES if mini(tiles.x, tiles.y) > 2 else SMALL_RIM_TILES
		for side: int in 4:
			var along: float = edge.x if side % 2 == 0 else edge.y
			var across: float = edge.y if side % 2 == 0 else edge.x
			var count: int = tiles.x if side % 2 == 0 else tiles.y
			draw_set_transform_matrix(flat * Transform2D(side * PI * 0.5, Vector2.ZERO))
			for index: int in count:
				draw_texture_rect_region(ATLAS, Rect2(-along + index * 2.0 * along / count, -across, 2.0 * along / count, wide), rim)
		for side: int in 4:
			draw_set_transform_matrix(flat * Transform2D(side * PI * 0.5, Vector2.ZERO))
			draw_texture_rect_region(ATLAS, Rect2(-(edge.x if side % 2 == 0 else edge.y), -(edge.y if side % 2 == 0 else edge.x), wide, wide), PIECES[corner_piece][0])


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
	var old: Array[StringName] = []
	for child: Node in get_children():
		old.append(child.name)
		remove_child(child)
		child.queue_free()
	_fresh.clear()
	if age < 2:
		return
	var side: String = OWNERS[clampi(owner, 0, 1)]
	var ground := Ground.new()
	ground.name = "Ground"
	ground.z_index = GROUND_Z
	ground.tiles = tiles
	ground.floor_piece = StringName("floor_" + kingdom)
	ground.step_piece = StringName("step_" + kingdom)
	var border: String = "%s_2" % kingdom if age == 2 else "%s_3_%s" % [kingdom, side]
	ground.rim_piece = StringName("rim_" + border)
	ground.corner_piece = StringName("corner_" + border)
	add_child(ground)
	var size := Vector2(tiles.x * MapData.TILE_WIDTH, tiles.y * MapData.TILE_HEIGHT)
	var mongols: bool = kingdom == "mongols"
	if type in (WITH_CHEST if mongols else WITH_PROP):
		_stand("Prop", "prop_" + kingdom, (CHEST_AT if mongols else PROP_AT) * size, PROP_SCALE)
	if age >= 3 and type in WITH_BANNER:
		# The Mongol Town Center has a painted horse-tail already.
		var cloth: String = "streamer" if mongols and type == TOWN else "banner"
		_stand("Banner", "%s_%s_%s" % [cloth, kingdom, side], (TOWER_AT if type == TOWER else LEFT_AT) * size, TOWER_BANNER_SCALE if type == TOWER else BANNER_SCALE)
	if age >= 3 and type == TOWN:
		for index: int in TOWN_FIRES.size():
			_stand("Fire%d" % index, "fire_" + kingdom, TOWN_FIRES[index] * size, TOWN_FIRE_SCALE)
	for child: Node2D in get_children():
		if not child.name in old:
			_fresh.append(child)


## Each piece sorts by its own foot, so people walk in front of it and behind it.
func _stand(label: String, piece: String, foot: Vector2, piece_scale: float) -> void:
	var sprite := Sprite2D.new()
	sprite.name = label
	sprite.texture = ATLAS
	sprite.region_enabled = true
	sprite.region_rect = PIECES[StringName(piece)][0]
	sprite.centered = false
	sprite.offset = -PIECES[StringName(piece)][1]
	sprite.scale = Vector2.ONE * piece_scale / ATLAS_SCALE
	sprite.position = foot
	add_child(sprite)


## What stands up here and can hide somebody.
static func standing(host: Node2D) -> Array[Sprite2D]:
	var result: Array[Sprite2D] = []
	var dressing: Node = host.get_node_or_null(NodePath(NODE_NAME))
	if dressing != null:
		for child: Node in dressing.get_children():
			if child is Sprite2D:
				result.append(child)
	return result


## Where a standing piece is solid, in its own coordinates.
static func body(sprite: Sprite2D) -> Rect2:
	var whole: Rect2 = sprite.get_rect()
	return Rect2(whole.position + FIRE_BODY.position, FIRE_BODY.size) if sprite.name.begins_with("Fire") else whole


## The building falls: nothing keeps standing beside it, the ground fades with it.
static func fall(host: Node2D) -> void:
	for sprite: Sprite2D in standing(host):
		sprite.hide()


## The new age arrives at one building: `change` puts the new look on after
## `delay`, then what is new springs up from the ground.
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
	if _fresh.is_empty() or (_pop != null and _pop.is_running()):
		return
	_pop = create_tween().set_parallel()
	for child: Node2D in _fresh:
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
