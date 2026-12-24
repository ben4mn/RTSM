extends Control
## The warning before a rival army arrives: a horn, one line, and a mark at the
## edge of the minimap it comes from. It says where, never how many.

const SHOW_SECONDS: float = 10.0
const EDGE_INSET: float = 7.0
const COMPASS: Array[String] = ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]

var main: Node
var _until: float = -INF
var _direction: Vector2 = Vector2.RIGHT
var _origin: Vector2 = Vector2.ZERO


static func install(match_main: Node) -> void:
	if NetworkSession.is_network_match() or NetworkSession.server_mode:
		return
	var horn: Control = (load("res://scripts/ui/war_horn.gd") as GDScript).new()
	horn.name = "WarHorn"
	horn.main = match_main
	match_main.hud.minimap_rect.add_child(horn)
	match_main.ai_controller.ai_war_horn.connect(horn.sound)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func sound(from: Vector2) -> void:
	var town: Node2D = main._player_town_center if is_instance_valid(main._player_town_center) else null
	var home: Vector2 = town.global_position if town != null else main.game_map.tile_to_world(main.game_map.map_generator.spawn_positions[0])
	# Directions are read on the minimap, so they are measured on its square grid.
	_origin = main.game_map.world_to_tile_float(home)
	_direction = (main.game_map.world_to_tile_float(from) - _origin).normalized()
	_until = GameManager.game_time + SHOW_SECONDS
	visible = true
	AudioManager.play_ui("war_horn")
	main.hud.show_notification("War horn from the %s" % compass_name(_direction), KingdomTheme.AMBER, 6.0)


static func compass_name(direction: Vector2) -> String:
	return COMPASS[posmod(roundi(direction.angle() / (PI / 4.0)), 8)]


func _process(_delta: float) -> void:
	if not visible:
		return
	visible = GameManager.game_time < _until
	queue_redraw()


## Where a line from the player's town in the horn's direction leaves the map.
func edge_point() -> Vector2:
	var at: Vector2 = _origin / Vector2(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) * size
	var frame := Rect2(Vector2.ONE * EDGE_INSET, size - Vector2.ONE * EDGE_INSET * 2.0)
	at = at.clamp(frame.position, frame.end)
	var reach: float = INF
	for axis: int in 2:
		if absf(_direction[axis]) > 0.001:
			reach = minf(reach, ((frame.end[axis] if _direction[axis] > 0.0 else frame.position[axis]) - at[axis]) / _direction[axis])
	return at + _direction * maxf(0.0, reach) if reach < INF else at


func _draw() -> void:
	var calm: bool = GameManager.reduced_motion or GameManager.reduced_flashes
	var pulse: float = 1.0 if calm else 0.8 + 0.2 * sin(GameManager.game_time * 6.0)
	var tip: Vector2 = edge_point()
	var side: Vector2 = _direction.orthogonal() * 7.0 * pulse
	# An arrowhead pointing into the map, the way the army is coming.
	var arrow := PackedVector2Array([tip - _direction * 18.0 * pulse, tip + side, tip - _direction * 5.0 * pulse, tip - side])
	draw_colored_polygon(arrow, KingdomTheme.RUST)
	arrow.append(arrow[0])
	draw_polyline(arrow, KingdomTheme.PARCHMENT, 1.5, true)
