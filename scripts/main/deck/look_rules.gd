class_name LookRules
extends RefCounted
## Where the eye button leads: to the town, or to the army while the town is in
## view. It moves the camera and nothing else.

## How long after a hit a town still counts as attacked.
const HIT_MSEC := 10000
## Soldiers this near to each other are one group, in units of the map.
const GROUP_CELL := 420.0
## A place this close to the edge of the screen is not yet seen well.
const EDGE := Vector2(70, 56)

var main: Node2D
## Town Center instance id -> when something near it was last hit.
var _hit_at: Dictionary[int, int] = {}


func setup(for_main: Node2D) -> void:
	main = for_main


## {"kind": "town" | "army" | "", "place": Vector2}. An attacked town out of
## view always wins. "" while there is nothing else to see.
func goal() -> Dictionary:
	var towns: Array[BuildingBase] = _towns()
	var attacked: BuildingBase = _attacked_out_of_view(towns)
	if attacked != null:
		return {"kind": "town", "place": attacked.global_position}
	var hidden: Array[BuildingBase] = towns.filter(func(town: BuildingBase) -> bool: return not is_seen(town.global_position))
	if not towns.is_empty() and hidden.size() == towns.size():
		return {"kind": "town", "place": towns[0].global_position}
	var army: Vector2 = army_place()
	if army.is_finite() and not is_seen(army):
		return {"kind": "army", "place": army}
	if not hidden.is_empty():
		return {"kind": "town", "place": hidden[0].global_position}
	return {"kind": "", "place": Vector2.ZERO}


func go() -> void:
	var target: Dictionary = goal()
	if target["kind"] != "":
		show(target["place"])


func show(place: Vector2) -> void:
	var map: Node2D = main.game_map
	map.note_camera_interaction()
	map.camera.position = place
	map._clamp_camera()
	map.camera.reset_smoothing()


func is_seen(place: Vector2) -> bool:
	var viewport: Viewport = main.get_viewport()
	return viewport.get_visible_rect().grow_individual(-EDGE.x, -EDGE.y, -EDGE.x, -EDGE.y).has_point(viewport.get_canvas_transform() * place)


## Where your soldiers fight, else the picked ones, else the biggest group.
## Vector2.INF without soldiers.
func army_place() -> Vector2:
	var fighting: Array[UnitBase] = []
	var picked: Array[UnitBase] = []
	var all: Array[UnitBase] = []
	for entry: Variant in main._player_units[0]:
		if main._is_live_owned_fighter(entry):
			all.append(entry)
			if entry.current_state == UnitBase.State.ATTACKING:
				fighting.append(entry)
			if entry in main.game_map.selection_mgr.selected:
				picked.append(entry)
	for group: Array[UnitBase] in [fighting, picked, all]:
		if not group.is_empty():
			return _thickest(group)
	return Vector2.INF


func note_attack(place: Vector2) -> void:
	var nearest: BuildingBase = null
	for town: BuildingBase in _towns():
		if nearest == null or town.global_position.distance_squared_to(place) < nearest.global_position.distance_squared_to(place):
			nearest = town
	if nearest != null:
		_hit_at[nearest.get_instance_id()] = Time.get_ticks_msec()


## The middle of the fullest square of the map, so that two armies far apart
## never lead to the empty field between them.
func _thickest(units: Array[UnitBase]) -> Vector2:
	var cells: Dictionary[Vector2i, Array] = {}
	for unit: UnitBase in units:
		var cell := Vector2i((unit.global_position / GROUP_CELL).floor())
		if not cells.has(cell):
			cells[cell] = [0, Vector2.ZERO]
		cells[cell][0] += 1
		cells[cell][1] += unit.global_position
	var best: Array = [0, Vector2.ZERO]
	for cell: Vector2i in cells:
		if cells[cell][0] > best[0]:
			best = cells[cell]
	return best[1] / float(best[0])


## The capital first, then in the order they were built.
func _towns() -> Array[BuildingBase]:
	var towns: Array[BuildingBase] = []
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and entry.state != BuildingBase.State.DESTROYED:
			towns.append(entry)
	return towns


func _attacked_out_of_view(towns: Array[BuildingBase]) -> BuildingBase:
	var found: BuildingBase = null
	var latest: int = Time.get_ticks_msec() - HIT_MSEC
	for town: BuildingBase in towns:
		var hit: int = _hit_at.get(town.get_instance_id(), -HIT_MSEC)
		if hit > latest and not is_seen(town.global_position):
			latest = hit
			found = town
	return found
