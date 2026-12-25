extends Node2D
## Immutable last observations, rendered without actors, collision or activity.
## One record per observed resource tile/building; art is lazy and reused.
var game_map: Node2D
var resources: Dictionary = {}
var buildings: Dictionary = {}
## Bumped when a record is added, redrawn or erased, so GameMap can skip the
## per-frame refresh while fog, sources and records are all unchanged.
var revision: int = 0
var _sighted_resources: Array[ResourceNode] = []
var _sighted_buildings: Array[BuildingBase] = []
const MEMORY_TINT := Color(0.76, 0.80, 0.87, 1.0)

func observe_resource(source: ResourceNode) -> void:
	remember_resource(source.tile_position, source.resource_type, source.remaining, source.get_instance_id())

func remember_resource(tile: Vector2i, kind: String, amount: int, source_id: int = 0) -> void:
	if amount <= 0: return
	if resources.has(tile):
		resources[tile].remaining = amount
		if source_id > 0: resources[tile].source_id = source_id
		return
	revision += 1
	resources[tile] = {"tile": tile, "footprint": Vector2i.ONE, "remaining": amount, "resource_type": kind, "visual": null, "source_id": source_id}

## Beta 31: the nearest resource of a kind the player has seen but cannot see
## now. Only the observation is returned (where it was and which one it was);
## the live node is never consulted, so nothing hidden leaks. A worker sent
## here re-checks that exact resource once its tile is back in sight.
func nearest_remembered_resource(kind: String, from: Vector2, viewer: int = 0) -> Dictionary:
	var best: Dictionary = {}
	var best_distance: float = INF
	for record: Dictionary in resources.values():
		if str(record.resource_type) != kind or int(record.get("source_id", 0)) <= 0:
			continue
		if _in_sight(record, viewer) or not _explored(record):
			continue
		var position: Vector2 = game_map.tile_to_world(record.tile)
		var distance: float = from.distance_squared_to(position)
		if distance < best_distance:
			best_distance = distance
			best = {"position": position, "id": int(record.source_id), "tile": record.tile}
	return best

func observe_building(source: BuildingBase) -> void:
	if source.player_owner == 0 or source.state == BuildingBase.State.DESTROYED: return
	var id: int = int(source.get_meta("network_id", source.get_instance_id()))
	remember_building({"id": id, "owner": source.player_owner, "type": source.building_type, "state": source.state, "progress": source.build_progress, "hp": source.hp, "x": source.global_position.x, "y": source.global_position.y, "source_id": source.get_instance_id(), "age": source.age_dressing})

func remember_building(data: Dictionary) -> void:
	## "age" is how it was dressed when last seen. Old saves and the server's
	## records do not carry it: then the one already known stays.
	var id: int = int(data.id)
	var age: int = int(data.get("age", buildings[id].age if buildings.has(id) else 1))
	var signature: Array = [int(data.owner), int(data.type), int(data.state), float(data.progress), age]
	if buildings.has(id) and buildings[id].signature == signature:
		buildings[id].hp = int(data.hp)
		return
	revision += 1
	var record: Dictionary = buildings.get(id, {"visual": null, "material": null})
	record.merge(data, true)
	record.signature = signature
	record.age = age
	record.tile = game_map.world_to_tile(Vector2(float(data.x), float(data.y)))
	record.footprint = BuildingData.get_building_stats(int(data.type)).get("footprint", Vector2i(2, 2))
	buildings[id] = record
	if is_instance_valid(record.visual): _draw_building(record)

func _new_visual(record: Dictionary) -> Node2D:
	var visual := Node2D.new()
	visual.name = "LastSeen"
	visual.process_mode = Node.PROCESS_MODE_DISABLED
	visual.modulate = MEMORY_TINT
	visual.y_sort_enabled = true
	visual.position = game_map.tile_to_world(record.tile)
	add_child(visual)
	var sprite := Sprite2D.new()
	sprite.name = "Artwork"
	visual.add_child(sprite)
	record.visual = visual
	return visual

func _draw_resource(record: Dictionary) -> void:
	var visual: Node2D = _new_visual(record)
	var sprite: Sprite2D = visual.get_node("Artwork")
	var kind: String = record.resource_type
	var tile: Vector2i = record.tile
	var path: String = ResourceNode.WOOD_SPRITES[posmod(tile.x * 7 + tile.y * 11, ResourceNode.WOOD_SPRITES.size())] if kind == "wood" else ResourceNode.RESOURCE_SPRITES.get(kind, ResourceNode.RESOURCE_SPRITES.stone)
	sprite.texture = load(path)
	sprite.scale = ResourceNode.RESOURCE_SCALES.get(kind, Vector2.ONE)
	sprite.offset = ResourceNode.RESOURCE_OFFSETS.get(kind, Vector2.ZERO)

func _draw_building(record: Dictionary) -> void:
	var visual: Node2D = record.visual if is_instance_valid(record.visual) else _new_visual(record)
	var sprite: Sprite2D = visual.get_node("Artwork")
	var type: int = int(record.type)
	var owner: int = int(record.owner)
	sprite.texture = load(BuildingBase.get_sprite_texture_path(type, owner))
	sprite.position = BuildingBase.get_footprint_center_offset(record.footprint, game_map)
	BuildingBase.configure_art_sprite(sprite, type, record.footprint)
	var tint := Color(1.0, 0.55, 0.55) if owner != 0 and not BuildingBase.COMPANY_ENEMY_SPRITES.has(type) and not KingdomArt.is_kingdom_texture(sprite.texture) else Color.WHITE
	var frame: Node2D = visual.get_node_or_null("Frame")
	if int(record.state) == BuildingBase.State.CONSTRUCTING:
		var progress: float = float(record.progress)
		var dark: float = lerpf(0.18, 0.0, progress)
		sprite.modulate = Color(tint.r - dark, tint.g - dark, tint.b - dark, lerpf(0.4, 1.0, progress))
		if record.material == null:
			var material := ShaderMaterial.new()
			material.shader = BuildingBase.CONSTRUCTION_REVEAL_SHADER
			material.set_shader_parameter("dye", OwnerPennant.dye_of(owner))
			var ink: Vector2 = KingdomArt.vertical_uv_range(sprite.texture)
			material.set_shader_parameter("ink_top", ink.x)
			material.set_shader_parameter("ink_bottom", ink.y)
			record.material = material
		record.material.set_shader_parameter("construction_progress", progress)
		sprite.material = record.material
		if frame == null:
			frame = BuildingBase.ConstructionFrame.new()
			frame.name = "Frame"
			visual.add_child(frame)
		frame.position = sprite.position
		frame.half_width = record.footprint.x * MapData.TILE_WIDTH * 0.34
		frame.half_depth = record.footprint.y * MapData.TILE_HEIGHT * 0.30
		var bounds: Rect2 = sprite.transform * Rect2(sprite.get_rect().position + Vector2(KingdomArt.ink_rect(sprite.texture).position), Vector2(KingdomArt.ink_rect(sprite.texture).size))
		frame.full_height = 14.0 if type == BuildingData.BuildingType.FARM else clampf(bounds.size.y * 0.65, 18.0, 100.0)
		frame.stage = 0 if progress < 0.25 else 1 if progress < 0.6 else 2
		frame.show()
		frame.queue_redraw()
	else:
		sprite.modulate = tint
		sprite.material = OwnerPennant.material_of(owner)
		if frame != null: frame.hide()
	var pennant: OwnerPennant = visual.get_node_or_null("OwnershipPennant") as OwnerPennant
	if pennant == null:
		pennant = OwnerPennant.new()
		visual.add_child(pennant)
	pennant.position = sprite.position + OwnerPennant.foot(record.footprint)
	pennant.player_owner = owner
	AgeDressing.dress(visual, type, owner, record.footprint, sprite.position, int(record.age) if int(record.state) == BuildingBase.State.ACTIVE else 1)

## Stock and health drift while something stays in sight. Refresh no longer
## runs on frames where nothing about fog changed, so bring those records up to
## date before sight changes (and before a save reads them).
func sync_sighted() -> void:
	if NetworkSession.is_client(): return
	for resource: ResourceNode in _sighted_resources:
		if is_instance_valid(resource) and not resource.is_queued_for_deletion(): observe_resource(resource)
	for building: BuildingBase in _sighted_buildings:
		if is_instance_valid(building) and not building.is_queued_for_deletion(): observe_building(building)

func refresh(viewer: int = 0) -> void:
	if viewer != 0: return
	if not NetworkSession.is_client():
		sync_sighted()
		_sighted_resources.clear()
		_sighted_buildings.clear()
		for resource: Node2D in game_map.resource_nodes.values():
			if is_instance_valid(resource) and resource is ResourceNode and game_map.is_tile_visible_to_player(resource.tile_position, viewer):
				observe_resource(resource)
				_sighted_resources.append(resource)
		for building: Node in game_map.get_node("BuildingsContainer").get_children():
			if building is BuildingBase and building.player_owner != viewer and game_map.is_entity_visible_to_player(building, viewer):
				observe_building(building)
				_sighted_buildings.append(building)
	for tile: Vector2i in resources.keys():
		var record: Dictionary = resources[tile]
		var in_sight: bool = _in_sight(record, viewer)
		if in_sight and game_map.get_resource_node_at(tile) == null:
			_erase(resources, tile)
			continue
		_show_memory(record, not in_sight and _explored(record), false)
	for key: int in buildings.keys():
		var record: Dictionary = buildings[key]
		var in_sight: bool = _in_sight(record, viewer)
		if in_sight and not NetworkSession.is_client():
			var source: Node = instance_from_id(int(record.get("source_id", 0)))
			if not is_instance_valid(source) or source.is_queued_for_deletion() or source.state == BuildingBase.State.DESTROYED:
				_erase(buildings, key)
				continue
		_show_memory(record, not in_sight and _explored(record), true)

func _show_memory(record: Dictionary, show_art: bool, building: bool) -> void:
	if show_art and not is_instance_valid(record.visual):
		if building: _draw_building(record)
		else: _draw_resource(record)
	if is_instance_valid(record.visual): record.visual.visible = show_art

## The enemy building drawn here from memory: {"tile": the middle of its ground,
## "name"}, or {}. Nothing says whether it still stands.
func building_at(world: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var nearest: float = INF
	for record: Dictionary in buildings.values():
		if int(record.owner) == 0 or not is_instance_valid(record.visual) or not record.visual.visible:
			continue
		var art: Sprite2D = record.visual.get_node("Artwork")
		var away: float = art.global_position.distance_squared_to(world)
		if away < nearest and art.texture != null and art.is_pixel_opaque(art.to_local(world)):
			nearest = away
			best = {"tile": record.tile + Vector2i(record.footprint) / 2, "name": str(BuildingData.get_building_stats(int(record.type)).get("name", "building"))}
	return best

func forget_buildings(ids: Array) -> void:
	for key: Variant in ids:
		if typeof(key) in [TYPE_INT, TYPE_FLOAT]: _erase(buildings, int(key))

func _in_sight(record: Dictionary, viewer: int) -> bool:
	for dy: int in record.footprint.y:
		for dx: int in record.footprint.x:
			if game_map.is_tile_visible_to_player(record.tile + Vector2i(dx, dy), viewer): return true
	return false

func _explored(record: Dictionary) -> bool:
	for dy: int in record.footprint.y:
		for dx: int in record.footprint.x:
			if game_map.fog_of_war.is_explored(record.tile + Vector2i(dx, dy)): return true
	return false

func _erase(records: Dictionary, key: Variant) -> void:
	if not records.has(key): return
	revision += 1
	var visual: Node2D = records[key].visual
	if is_instance_valid(visual):
		visual.hide()
		visual.queue_free()
	records.erase(key)
