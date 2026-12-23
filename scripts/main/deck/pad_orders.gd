class_name PadOrders
extends DeckHandler
## Home and X.

const HIT_MSEC := 10000

## Town Center instance id -> when something near it was last hit.
var _hit_at: Dictionary[int, int] = {}
var _home_index: int = -1
var _home_place: Vector2 = Vector2.INF


func ready() -> void:
	main.home_attacked.connect(_note_attack)


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] != &"tap":
		return
	match id:
		&"pad:back":
			orders.back()
		&"pad:home":
			show_home()


## Moves the camera and nothing else: what is picked stays picked and the zoom
## stays. A second tap goes to the next town; an attacked one comes first.
func show_home() -> void:
	var towns: Array[BuildingBase] = _towns()
	if towns.is_empty():
		deck.say("No Town Center left")
		return
	var map: Node2D = main.game_map
	var still_there: bool = _home_index >= 0 and map.camera.position.distance_to(_home_place) < 24.0
	var attacked: int = _latest_attacked(towns)
	if attacked >= 0 and not (still_there and _home_index == attacked):
		_home_index = attacked
	else:
		_home_index = (_home_index + 1) % towns.size() if still_there else 0
	map.note_camera_interaction()
	map.camera.position = towns[_home_index].global_position
	map._clamp_camera()
	map.camera.reset_smoothing()
	_home_place = map.camera.position
	if towns.size() > 1:
		deck.say("Town %d of %d" % [_home_index + 1, towns.size()])


## The capital first, then in the order they were built.
func _towns() -> Array[BuildingBase]:
	var towns: Array[BuildingBase] = []
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and entry.state != BuildingBase.State.DESTROYED:
			towns.append(entry)
	return towns


func _latest_attacked(towns: Array[BuildingBase]) -> int:
	var best: int = -1
	var latest: int = Time.get_ticks_msec() - HIT_MSEC
	for index: int in towns.size():
		var hit: int = _hit_at.get(towns[index].get_instance_id(), -HIT_MSEC)
		if hit > latest:
			latest = hit
			best = index
	return best


func _note_attack(place: Vector2) -> void:
	var nearest: BuildingBase = null
	for town: BuildingBase in _towns():
		if nearest == null or town.global_position.distance_squared_to(place) < nearest.global_position.distance_squared_to(place):
			nearest = town
	if nearest != null:
		_hit_at[nearest.get_instance_id()] = Time.get_ticks_msec()
