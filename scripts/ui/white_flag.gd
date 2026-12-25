extends Node
## The voice of the rival in a solo match: who it is at the start, its last
## charge, and the white flag. The button that accepts it is OfferCard.

const RISE_SECONDS: float = 0.9
## So far round his Town Center the fog lifts when he has given up, in tiles.
const LAST_LOOK_TILES: int = 16
const POLE := Vector2(0, -118)

var main: Node
## True while the player may accept.
var offered: bool = false
var _flag: Node2D
var _raised_at: float = -1.0


static func install(match_main: Node) -> void:
	if NetworkSession.is_network_match() or NetworkSession.server_mode:
		return
	var view: Node = (load("res://scripts/ui/white_flag.gd") as GDScript).new()
	view.name = "WhiteFlag"
	view.main = match_main
	match_main.ai_controller._last_stand.main = match_main
	match_main.ai_controller.ai_last_charge.connect(view._on_last_charge)
	match_main.ai_controller.ai_answers.connect(view._on_answer)
	match_main.add_child(view)
	if not SoloSave.is_restoring():
		view._introduce.call_deferred()


func _introduce() -> void:
	var line: String = main.ai_controller._plan.introduction()
	if not line.is_empty():
		main.hud.show_notification(line, KingdomTheme.AMBER, 8.0)


func _on_last_charge() -> void:
	AudioManager.play_ui("war_horn")
	var one: bool = main.ai_controller._plan.is_active()
	var stand: RefCounted = main.ai_controller._last_stand
	if stand.to_site and not stand.charged:
		main.hud.show_notification("%s %s. To the Sacred Site" % [_name(), "marches" if one else "march"], KingdomTheme.RUST, 6.0, main._on_sacred_site_pressed)
	else:
		main.hud.show_notification("%s last charge. Everything %s" % [_name() + "'s" if one else "Their", "he has" if one else "they have"], KingdomTheme.RUST, 6.0, main._on_sacred_site_pressed if stand.to_site else Callable())


func _on_answer(kind: int, against: int) -> void:
	var one: bool = main.ai_controller._plan.is_active()
	main.hud.show_notification("%s %s %s against your %s" % [_name(), "trains" if one else "train", DeckWords.units(kind), DeckWords.units(against)], KingdomTheme.AMBER, 6.0)


func _name() -> String:
	return main.ai_controller._plan.rival_name()


func _process(_delta: float) -> void:
	var stand: RefCounted = main.ai_controller._last_stand
	var now: bool = GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED] and stand.phase == stand.Phase.FLAG and stand.is_offered()
	if now and not offered:
		AudioManager.play_ui("sacred_captured")
	offered = now
	_fly()


## "The Wolf surrenders" while the player may accept, else "".
func offer() -> String:
	return "%s %s" % [_name(), "surrenders" if main.ai_controller._plan.is_active() else "surrender"] if offered else ""


## The ordinary end of a match, with its own reason.
func accept() -> void:
	if not offered or not main.ai_controller._last_stand.is_offered():
		return
	offered = false
	_lift_fog()
	main._conclude_match(main.ai_controller.enemy_id, "%s surrendered" % _name())


## The last picture goes to his town: one sees it stand, not the fog over it.
func _lift_fog() -> void:
	var home: Node2D = main.ai_controller._find_building_of_type(BuildingData.BuildingType.TOWN_CENTER)
	if home == null:
		return
	var fog: FogManager = main.game_map.fog_of_war
	fog.register_vision_source(main.game_map.world_to_tile(home.global_position), LAST_LOOK_TILES, false)
	fog.refresh_visibility_now()
	main._update_fog_entity_visibility()
	# The match stands still from here on, the veil still has to part.
	main.game_map.get_node("FogLayer").process_mode = Node.PROCESS_MODE_ALWAYS


## The flag over the Town Center, or over whatever still stands.
func _fly() -> void:
	if not offered:
		if is_instance_valid(_flag):
			_flag.queue_free()
			_flag = null
		return
	if is_instance_valid(_flag):
		_flag.queue_redraw()
		return
	var home: Node2D = main.ai_controller._find_building_of_type(BuildingData.BuildingType.TOWN_CENTER)
	if home == null:
		return
	_flag = Node2D.new()
	_flag.name = "SurrenderFlag"
	_flag.z_index = 90
	_flag.draw.connect(_draw_flag)
	home.add_child(_flag)
	_raised_at = GameManager.game_time


func _draw_flag() -> void:
	var now: float = GameManager.game_time
	var raised: float = 1.0 if GameManager.reduced_motion else clampf((now - _raised_at) / RISE_SECONDS, 0.0, 1.0)
	var top: Vector2 = POLE + Vector2(0, (1.0 - raised) * 40.0)
	_flag.draw_line(Vector2(0, -46), POLE + Vector2(0, -4), Color("5b4632"), 4.0, true)
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	for step: int in 7:
		var along: float = float(step) / 6.0
		var wave: float = 0.0 if GameManager.reduced_motion else sin(now * 4.0 - along * 4.5) * 4.0 * along
		upper.append(top + Vector2(along * 46.0, wave))
		lower.append(top + Vector2(along * 46.0, wave + 28.0))
	lower.reverse()
	upper.append_array(lower)
	_flag.draw_colored_polygon(upper, Color("fbf8ee"))
	upper.append(upper[0])
	_flag.draw_polyline(upper, Color("4a4a42"), 1.5, true)
