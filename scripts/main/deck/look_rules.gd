class_name LookRules
extends RefCounted
## Where the eye button leads: to what needs you, else to the town, or to the
## army while the town is in view. The view then goes along with a marching army.
## It moves the camera and nothing else.

## How long after a hit a town still counts as attacked.
const HIT_SECONDS := 10.0
## A hit farther away than this is no attack on a town, in tiles.
const TOWN_TILES := FieldOrders.TOWN_TILES
## A group of soldiers fits into two by two of these squares.
const GROUP_CELL := 240.0
## Soldiers who fight this near to each other are in one fight.
const SAME_FIGHT_TILES := 10.0
## A place this close to the edge of the screen is not yet seen well.
const EDGE := Vector2(70, 56)

var main: Node2D
## Town Center instance id -> when something near it was last hit.
var _hit_at: Dictionary[int, float] = {}


func setup(for_main: Node2D) -> void:
	main = for_main


## {"kind": "town" | "army" | "", "place": Vector2}. "" while there is nothing
## else to see. First an attacked town, a fight and the soldiers in your hand,
## each while you do not see it. Then the town, then the largest group.
func goal() -> Dictionary:
	var towns: Array[BuildingBase] = towns()
	var attacked: BuildingBase = _attacked_out_of_view(towns)
	if attacked != null:
		return {"kind": "town", "place": attacked.global_position}
	var soldiers: Dictionary = _soldiers()
	var fight: Vector2 = _fight_out_of_view(soldiers["fighting"])
	if fight.is_finite():
		return {"kind": "army", "place": fight}
	if not soldiers["picked"].is_empty() and not soldiers["picked"].any(_is_watched):
		return {"kind": "army", "place": _thickest(soldiers["picked"])}
	var hidden: Array[BuildingBase] = towns.filter(func(town: BuildingBase) -> bool: return not is_seen(town.global_position))
	if not towns.is_empty() and hidden.size() == towns.size():
		return {"kind": "town", "place": towns[0].global_position}
	if not soldiers["all"].is_empty():
		var army: Vector2 = _thickest(soldiers["all"])
		if not is_seen(army):
			return {"kind": "army", "place": army}
	if not hidden.is_empty():
		return {"kind": "town", "place": hidden[0].global_position}
	return {"kind": "", "place": Vector2.ZERO}


func go() -> void:
	var target: Dictionary = goal()
	if target["kind"] != "":
		show(target["place"])
	if target["kind"] == "army":
		main.game_map.follow(_soldiers()["all"].filter(func(unit: UnitBase) -> bool:
			return FieldOrders.tiles_between(unit.global_position, target["place"]) <= SAME_FIGHT_TILES))


func show(place: Vector2) -> void:
	var map: Node2D = main.game_map
	map.note_camera_interaction()
	map.camera.position = place
	map._clamp_camera()
	map.camera.reset_smoothing()


func is_seen(place: Vector2) -> bool:
	var viewport: Viewport = main.get_viewport()
	return viewport.get_visible_rect().grow_individual(-EDGE.x, -EDGE.y, -EDGE.x, -EDGE.y).has_point(viewport.get_canvas_transform() * place)


## Where your soldiers fight, else the picked ones, else the largest group.
## Vector2.INF without any.
func army_place() -> Vector2:
	var soldiers: Dictionary = _soldiers()
	for group: String in ["fighting", "picked", "all"]:
		if not soldiers[group].is_empty():
			return _thickest(soldiers[group])
	return Vector2.INF


## {"all", "fighting", "picked"}, each an Array[UnitBase].
func _soldiers() -> Dictionary:
	var in_hand: Dictionary = {}
	for unit: Node2D in main.game_map.selection_mgr.selected:
		in_hand[unit] = true
	var fighting: Array[UnitBase] = []
	var picked: Array[UnitBase] = []
	var all: Array[UnitBase] = []
	for entry: Variant in main._player_units[0]:
		if main._is_live_owned_fighter(entry):
			all.append(entry)
			if entry.current_state == UnitBase.State.ATTACKING:
				fighting.append(entry)
			if in_hand.has(entry):
				picked.append(entry)
	return {"all": all, "fighting": fighting, "picked": picked}


## You see him, or the place you just sent him to.
func _is_watched(unit: UnitBase) -> bool:
	return _is_on_screen(unit) or unit.current_state == UnitBase.State.MOVING and is_seen(unit.move_target)


func _is_on_screen(unit: UnitBase) -> bool:
	var viewport: Viewport = main.get_viewport()
	return viewport.get_visible_rect().has_point(viewport.get_canvas_transform() * unit.get_visual_position())


## Vector2.INF without one. The far end of a fight you watch is no other fight.
func _fight_out_of_view(fighting: Array[UnitBase]) -> Vector2:
	var hidden: Array[UnitBase] = fighting.filter(func(unit: UnitBase) -> bool: return not _is_on_screen(unit))
	if hidden.is_empty():
		return Vector2.INF
	var place: Vector2 = _thickest(hidden)
	if hidden.size() < fighting.size() and fighting.any(func(unit: UnitBase) -> bool:
			return FieldOrders.tiles_between(unit.global_position, place) <= SAME_FIGHT_TILES and _is_on_screen(unit)):
		return Vector2.INF
	return place


func note_attack(place: Vector2) -> void:
	var nearest: BuildingBase = null
	for town: BuildingBase in towns():
		if nearest == null or town.global_position.distance_squared_to(place) < nearest.global_position.distance_squared_to(place):
			nearest = town
	if nearest != null and FieldOrders.tiles_between(nearest.global_position, place) <= TOWN_TILES:
		_hit_at[nearest.get_instance_id()] = GameManager.game_time


## The middle of the fullest part of the field, so that two armies far apart
## never lead to the empty ground between them. Every two by two squares are
## tried, so a group is never cut at the edge of one.
func _thickest(units: Array[UnitBase]) -> Vector2:
	var blocks: Dictionary[Vector2i, Array] = {}
	var best: Array = [0, Vector2.ZERO]
	for unit: UnitBase in units:
		var cell := Vector2i((unit.global_position / GROUP_CELL).floor())
		for corner: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i.ONE]:
			var block: Array = blocks.get_or_add(cell - corner, [0, Vector2.ZERO])
			block[0] += 1
			block[1] += unit.global_position
			if block[0] > best[0]:
				best = block
	return best[1] / float(best[0])


## The capital first, then in the order they were built.
func towns() -> Array[BuildingBase]:
	var towns: Array[BuildingBase] = []
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and entry.state != BuildingBase.State.DESTROYED:
			towns.append(entry)
	return towns


func _attacked_out_of_view(towns: Array[BuildingBase]) -> BuildingBase:
	var found: BuildingBase = null
	var latest: float = GameManager.game_time - HIT_SECONDS
	for town: BuildingBase in towns:
		var hit: float = _hit_at.get(town.get_instance_id(), -INF)
		if hit > latest and not is_seen(town.global_position):
			latest = hit
			found = town
	return found
