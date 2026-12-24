extends Control
## The voice of the rival in a solo match: who it is at the start, its last
## charge, and the white flag with the one button that accepts it.

const SIZE := Vector2(232, 60)
## Under the one-line messages of the right-hand column.
const TOP: float = 116.0
const RISE_SECONDS: float = 0.9
## The button appears during a fight: a tap this early was meant for the field.
const TAP_GUARD_MSEC: int = 700
const POLE := Vector2(0, -118)

var main: Node
var _accept: Button
var _line: Label
var _flag: Node2D
var _shown_msec: int = 0
var _raised_at: float = -1.0


static func install(match_main: Node) -> void:
	if NetworkSession.is_network_match() or NetworkSession.server_mode:
		return
	var view: Control = (load("res://scripts/ui/white_flag.gd") as GDScript).new()
	view.name = "WhiteFlag"
	view.main = match_main
	match_main.ai_controller._last_stand.main = match_main
	match_main.ai_controller.ai_last_charge.connect(view._on_last_charge)
	match_main.hud.get_node("Root").add_child(view)
	if not SoloSave.is_restoring():
		view._introduce.call_deferred()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hide()
	var card := PanelContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style: StyleBoxFlat = KingdomTheme.panel_style()
	style.content_margin_left = 14.0
	style.content_margin_right = 6.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	card.add_theme_stylebox_override("panel", style)
	add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	card.gui_input.connect(_on_card_input)
	var banner := Control.new()
	banner.custom_minimum_size = Vector2(22, 34)
	banner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.draw.connect(_draw_banner.bind(banner))
	row.add_child(banner)
	_line = Label.new()
	_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_line.add_theme_font_size_override("font_size", 14)
	_line.add_theme_constant_override("line_spacing", -2)
	_line.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	row.add_child(_line)
	_accept = Button.new()
	_accept.name = "AcceptSurrender"
	_accept.text = "Accept"
	_accept.custom_minimum_size = Vector2(88, 48)
	_accept.focus_mode = Control.FOCUS_NONE
	_accept.accessibility_name = "Accept their surrender and win"
	KingdomTheme.apply_primary(_accept)
	_accept.pressed.connect(accept)
	row.add_child(_accept)


func _introduce() -> void:
	var line: String = main.ai_controller._plan.introduction()
	if not line.is_empty():
		main.hud.show_notification(line, KingdomTheme.AMBER, 8.0)


func _on_last_charge() -> void:
	AudioManager.play_ui("war_horn")
	main.hud.show_notification("%s makes a last charge" % _name() if main.ai_controller._plan.is_active() else "%s make a last charge" % _name(), KingdomTheme.RUST, 6.0)


func _name() -> String:
	return main.ai_controller._plan.rival_name()


func _process(_delta: float) -> void:
	if main.ai_controller._last_stand.phase != main.ai_controller._last_stand.Phase.FLAG and not visible and not is_instance_valid(_flag):
		return
	var offered: bool = GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED] and main.ai_controller._last_stand.is_offered()
	_fly(offered)
	var on_screen: bool = offered and main.hud._notification_container.visible
	if on_screen and not visible:
		_shown_msec = Time.get_ticks_msec()
		_line.text = "%s\n%s" % [_name(), "surrenders" if main.ai_controller._plan.is_active() else "surrender"]
		AudioManager.play_ui("sacred_captured")
	visible = on_screen
	if visible:
		var safe: Rect2 = main.hud._get_safe_area_rect(get_viewport_rect().size)
		size = SIZE
		position = Vector2(safe.end.x - SIZE.x - 8.0, safe.position.y + TOP)


## A tap beside the button looks at the flag, if that town was ever found.
func _on_card_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.pressed or event.button_index != MOUSE_BUTTON_LEFT or not is_instance_valid(_flag):
		return
	if main.game_map.fog_of_war.is_explored(main.game_map.world_to_tile(_flag.global_position)):
		main._on_minimap_clicked(_flag.global_position)


## The ordinary end of a match, with its own reason.
func accept() -> void:
	if not visible or Time.get_ticks_msec() - _shown_msec < TAP_GUARD_MSEC or not main.ai_controller._last_stand.is_offered():
		return
	hide()
	main._conclude_match(main.ai_controller.enemy_id, "%s surrendered" % _name())


## The flag over the Town Center, or over whatever still stands.
func _fly(offered: bool) -> void:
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


func _draw_banner(banner: Control) -> void:
	banner.draw_line(Vector2(3, 2), Vector2(3, 32), Color("b89b72"), 2.5, true)
	banner.draw_colored_polygon(PackedVector2Array([Vector2(4, 3), Vector2(12, 5), Vector2(21, 3), Vector2(21, 17), Vector2(12, 19), Vector2(4, 17)]), Color("fbf8ee"))
