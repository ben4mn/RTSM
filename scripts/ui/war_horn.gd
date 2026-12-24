extends Control
## The warning before a rival army arrives: a horn, one line, and a mark at the
## edge of the minimap it comes from. It says where, never how many. Up on the
## minimap is up on the screen, and that is north.

const SHOW_SECONDS: float = 10.0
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
	match_main.hud.deck.panel(ControlDeck.MINIMAP_AREA).add_child(horn)
	match_main.ai_controller.ai_war_horn.connect(horn.sound)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func sound(from: Vector2) -> void:
	var town: Node2D = main._player_town_center if is_instance_valid(main._player_town_center) else null
	var home: Vector2 = town.global_position if town != null else main.game_map.tile_to_world(main.game_map.map_generator.spawn_positions[0])
	_origin = home
	_direction = (from - home).normalized()
	_until = GameManager.game_time + SHOW_SECONDS
	visible = true
	AudioManager.play_ui("war_horn")
	var rival: AIController = main.ai_controller
	if rival._war.is_for_site():
		main.hud.show_notification("%s %s. To the Sacred Site" % [rival._plan.rival_name(), "marches" if rival._plan.is_active() else "march"], KingdomTheme.RUST, 6.0, main._on_sacred_site_pressed)
	else:
		main.hud.show_notification("War horn from the %s" % compass_name(_direction), KingdomTheme.AMBER, 6.0)


static func compass_name(direction: Vector2) -> String:
	return COMPASS[posmod(roundi(direction.angle() / (PI / 4.0)), 8)]


func _process(_delta: float) -> void:
	if not visible:
		return
	visible = GameManager.game_time < _until
	queue_redraw()


## Where a line from the player's town in the horn's direction leaves the
## diamond of the minimap.
func edge_point() -> Vector2:
	var minimap: FieldMinimap = get_parent()
	var half: Vector2 = minimap.size * 0.5
	var at: Vector2 = (minimap.spot_of(_origin) - half) / half
	var step: Vector2 = (minimap.spot_of(_origin + _direction) - minimap.spot_of(_origin)) / half
	# In these units the four edges are |x| + |y| = 1.
	var reach: float = INF
	for side: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		if step.dot(side) > 0.0001:
			reach = minf(reach, (1.0 - at.dot(side)) / step.dot(side))
	return half + (at + step * maxf(0.0, reach)) * half if reach < INF else half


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
