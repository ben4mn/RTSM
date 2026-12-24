extends CanvasLayer
## The few seconds between the result and its card: the place on the field where
## it was decided, then the clip of the kingdom if the page has it. The match is
## already over and the tree is paused, so nothing can fight, earn or be ordered.
## Only this node, the collapse effects and the standing poses keep moving, in
## real time.

signal finished()

const VICTORY_SECONDS := 3.0
const DEFEAT_SECONDS := 2.0
## The same when a clip follows.
const VICTORY_BEFORE_CLIP_SECONDS := 2.4
const DEFEAT_BEFORE_CLIP_SECONDS := 1.6
## A clip that shows nothing by then is left out.
const CLIP_PATIENCE_SECONDS := 0.6
const CLIP_FADE_SECONDS := 0.3
## No clip is longer than this. Whoever hears nothing more goes on.
const LONGEST_CLIP_SECONDS := 8.0
## A tap skips only after this long without one: until then the player is
## still busy with the fight.
const TAP_PAUSE_SECONDS := 0.5
## Taps this close to the card may go on over it.
const LATE_TAP_SECONDS := 0.9
const INTERFACE_FADE_SECONDS := 0.35
const GLIDE_SECONDS := 0.7
const CHEER_SECONDS := 6.0
const HOP_SECONDS := 0.62
const HOP_HEIGHT := 8.0
const MAX_STEP := 0.1
## Screen pixels the place sits below the middle, clear of the big word.
const BANNER_CLEARANCE := 45.0
const WEB_SHELL_BRIDGE := preload("res://scripts/ui/web_shell_bridge.gd")
const MATCH_CINEMA := preload("res://scripts/main/match_cinema.gd")

var main: Node
var victory: bool = false
var done: bool = false
var skipped: bool = false
var picture: Texture2D  # what the clip ends on, for the card
var _clip: String = ""
var _clip_from: float = INF  # when the page was asked to play
var _clip_seen: float = INF  # when its first picture came
var _sound: AudioStreamPlayer
var _elapsed: float = 0.0
var _last_press: float = -INF
var _match_speed: float = 1.0
var _last_msec: int = 0
var _place: Vector2 = Vector2.INF
var _fallen: BuildingBase = null
var _camera_from: Vector2 = Vector2.ZERO
var _camera_to: Vector2 = Vector2.ZERO
var _units: Array[UnitBase] = []
var _cheering: Dictionary[UnitBase, float] = {}  # unit -> start delay
var _light: SacredLight = null
var _banner: Control
var _title: Label


## `scene`: {"victory", "winner_id", "title", "line", "place", "fallen", "sacred"}
func play(target_main: Node, scene: Dictionary) -> void:
	main = target_main
	victory = scene.victory
	_place = scene.place
	_fallen = scene.fallen
	picture = MATCH_CINEMA.picture(MATCH_CINEMA.name_for(victory))
	if MATCH_CINEMA.is_ready(MATCH_CINEMA.name_for(victory)):
		_clip = MATCH_CINEMA.name_for(victory)
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 19
	_last_msec = Time.get_ticks_msec()
	_match_speed = Engine.time_scale
	Engine.time_scale = 1.0  # The collapse plays at normal speed.
	_quiet_field()
	_choose_cheers(int(scene.winner_id), bool(scene.sacred))
	_build_banner(str(scene.title), str(scene.line))
	var fx: BattleFX = BattleFX.get_fx()
	if fx != null:
		fx.process_mode = Node.PROCESS_MODE_ALWAYS
	var camera: Camera2D = main.game_map.camera
	camera.position_smoothing_enabled = false
	_camera_from = camera.position
	_camera_to = main.game_map.get_clamped_camera_focus(_place - Vector2(0.0, BANNER_CLEARANCE / camera.zoom.y)) if _place.is_finite() else camera.position
	if GameManager.reduced_motion and not _in_view(_place):
		camera.position = _camera_to
	if bool(scene.sacred) and is_instance_valid(main.game_map.sacred_site):
		_light = SacredLight.new()
		_light.radius = main.game_map.sacred_site.get_capture_radius_world()
		main.game_map.sacred_site.add_child(_light)


func _process(_delta: float) -> void:
	# Wall time: game speed and pause must not change how long this lasts.
	var now: int = Time.get_ticks_msec()
	var step: float = clampf((now - _last_msec) / 1000.0, 0.0, MAX_STEP)
	_last_msec = now
	_elapsed += step
	if done:
		return
	if _clip_from < INF:
		_present_clip()
		return
	_present_units(step)
	if _light != null:
		_light.advance(step)
	_present_interface()
	_present_camera()
	if _elapsed >= _moment_seconds() and not _start_clip():
		finish()


func _moment_seconds() -> float:
	if _clip != "":
		return VICTORY_BEFORE_CLIP_SECONDS if victory else DEFEAT_BEFORE_CLIP_SECONDS
	return VICTORY_SECONDS if victory else DEFEAT_SECONDS


func _start_clip() -> bool:
	if _clip == "" or not MATCH_CINEMA.play(_clip, _on_clip):
		return false
	_clip_from = _elapsed
	if is_instance_valid(VoiceLines.current):
		VoiceLines.current.hush()
	return true


func _on_clip(what: String) -> void:
	if done:
		return
	if what != "playing":
		finish()
		return
	_clip_seen = _elapsed
	_sound = AudioStreamPlayer.new()
	_sound.stream = MATCH_CINEMA.sound(_clip)
	_sound.bus = "Music"
	_sound.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_sound)
	_sound.play()


## Under the video the field gives way to the picture the video ends on.
func _present_clip() -> void:
	if _elapsed - minf(_clip_seen, _elapsed) >= CLIP_FADE_SECONDS and _banner.visible:
		_banner.hide()
		var behind := TextureRect.new()
		behind.texture = picture
		behind.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		behind.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		behind.mouse_filter = Control.MOUSE_FILTER_IGNORE
		behind.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(behind)
	if (_clip_seen == INF and _elapsed - _clip_from >= CLIP_PATIENCE_SECONDS) or _elapsed - _clip_from >= LONGEST_CLIP_SECONDS:
		finish()


func _input(event: InputEvent) -> void:
	if done:
		return
	var press: bool = (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey) and event.is_pressed() and not event.is_echo()
	get_viewport().set_input_as_handled()
	if not press:
		return
	var quiet: float = minf(_elapsed, _elapsed - _last_press)
	_last_press = _elapsed
	if quiet >= TAP_PAUSE_SECONDS:
		skipped = true
		finish()


## Whether the finger that was busy a moment ago may land on the card.
func was_tapped_lately() -> bool:
	return _elapsed - _last_press < LATE_TAP_SECONDS


## Opens the card. Safe to call twice.
func finish() -> void:
	if done:
		return
	done = true
	_drop_town_center()
	_banner.hide()
	_hide_interface(0.0)
	Engine.time_scale = _match_speed
	finished.emit()
	if _clip == "":
		return
	# The card stands: the video may go, and the result music may begin.
	MATCH_CINEMA.end()
	AudioManager.play_result_music(victory)
	if _sound != null:
		var fade: Tween = create_tween().set_ignore_time_scale(true)
		fade.tween_property(_sound, "volume_db", -60.0, 0.4)
		fade.tween_callback(_sound.queue_free)


## The match can be left without a card. The page must not keep the clip.
func _exit_tree() -> void:
	if not done and _clip_from < INF:
		MATCH_CINEMA.end()


func _quiet_field() -> void:
	# Fighting aids: routes, outlines behind walls, health bars.
	main.game_map.get_node("CommandPaths").hide()
	main.game_map.get_node("UnitOcclusionOverlay").queue_free()
	for owner_id: int in [0, 1]:
		for unit: Variant in main._player_units[owner_id]:
			if not is_instance_valid(unit) or not unit.is_inside_tree() or unit.current_state in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]:
				continue
			# A resting state lets the ordinary puppet settle and breathe.
			unit.current_state = UnitBase.State.IDLE
			unit.is_selected = false
			_units.append(unit)
	for building: Variant in main._player_buildings[0]:
		if is_instance_valid(building) and building.is_selected:
			building.is_selected = false
			building.queue_redraw()
	# Shots in the air would hang there.
	for shot: Node in main.game_map.get_node("UnitsContainer").get_children():
		if shot is Combat.RangedProjectile:
			(shot as Node2D).hide()
	for shot: Node in get_tree().get_nodes_in_group("defensive_projectiles"):
		(shot as CanvasItem).hide()


func _choose_cheers(winner_id: int, sacred: bool) -> void:
	if GameManager.reduced_motion:
		return
	var ring: float = main.game_map.sacred_site.get_capture_radius_world() if sacred and is_instance_valid(main.game_map.sacred_site) else INF
	for unit: UnitBase in _units:
		if unit.player_owner != winner_id or unit is Villager or unit.unit_type == UnitData.UnitType.SIEGE:
			continue
		if ring < INF and unit.global_position.distance_to(main.game_map.sacred_site.global_position) > ring:
			continue
		_cheering[unit] = 0.25 + float(hash(unit.get_instance_id()) % 100) / 100.0 * 0.7


func _present_units(step: float) -> void:
	UnitBase.view_rect = _view().grow(96.0)
	for entry: Variant in _units:
		if not is_instance_valid(entry):
			continue
		var unit: UnitBase = entry
		unit._update_sprite_motion(step)
		if unit._health_bar != null:
			unit._health_bar.hide()
		var time: float = _elapsed - float(_cheering.get(unit, INF))
		if time > 0.0 and _elapsed < CHEER_SECONDS and unit.visible and unit._sprite != null:
			# Crouch, leap with the weapon thrown up, land, breathe.
			var beat: float = fposmod(time, HOP_SECONDS * 1.35) / HOP_SECONDS
			var air: float = sin(clampf((beat - 0.15) / 0.7, 0.0, 1.0) * PI)
			var crouch: float = sin(clampf(beat / 0.2, 0.0, 1.0) * PI) * 0.06
			var facing: float = -1.0 if unit._sprite.flip_h else 1.0
			var stretch := Vector2(1.0 - air * 0.04 + crouch, 1.0 + air * 0.08 - crouch)
			unit._sprite.transform = Transform2D(-0.16 * air * facing, unit._sprite_rest_scale * stretch, 0.0, Vector2(0.0, -air * HOP_HEIGHT * UnitData.WORLD_VISUAL_SCALE))


func _present_interface() -> void:
	_hide_interface(1.0 - clampf(_elapsed / INTERFACE_FADE_SECONDS, 0.0, 1.0))
	var shown: float = clampf((_elapsed - 0.2) / 0.3, 0.0, 1.0)
	_banner.modulate.a = shown
	if not GameManager.reduced_motion:
		_title.pivot_offset = _title.size * 0.5
		_title.scale = Vector2.ONE * lerpf(1.25, 1.0, ease(shown, 0.3))


func _hide_interface(alpha: float) -> void:
	for child: Node in main.hud.get_children():
		if child is CanvasItem:
			(child as CanvasItem).modulate.a = minf((child as CanvasItem).modulate.a, alpha)
			if alpha <= 0.0:
				(child as CanvasItem).hide()


func _present_camera() -> void:
	if not GameManager.reduced_motion:
		var t: float = smoothstep(0.0, 1.0, _elapsed / GLIDE_SECONDS)
		main.game_map.camera.position = _camera_from.lerp(_camera_to, t)
	if _elapsed >= (0.0 if GameManager.reduced_motion else GLIDE_SECONDS * 0.8):
		_drop_town_center()


## A Town Center in view starts to fall by itself. One out of view waits for
## the camera, and online the last snapshot may still show it standing.
func _drop_town_center() -> void:
	if not is_instance_valid(_fallen):
		return
	if _fallen._sprite != null and _fallen._sprite.visible:
		BattleFX.building_collapse(_fallen, true)
	# Its own fade is paused with the match.
	_fallen.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(_fallen, "modulate:a", 0.0, 0.4)
	_fallen = null


func _view() -> Rect2:
	return main.game_map.get_canvas_transform().affine_inverse() * main.game_map.get_viewport_rect()


func _in_view(place: Vector2) -> bool:
	return not place.is_finite() or _view().grow(-60.0).has_point(place)


func _build_banner(title: String, line: String) -> void:
	_banner = Control.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner.modulate.a = 0.0
	add_child(_banner)
	var shade := TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(KingdomTheme.INK, 0.85))
	gradient.set_color(1, Color(KingdomTheme.INK, 0.0))
	gradient.add_point(0.55, Color(KingdomTheme.INK, 0.6))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2.ZERO
	texture.fill_to = Vector2(0.0, 1.0)
	shade.texture = texture
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_TOP_WIDE)
	shade.offset_bottom = 170.0
	_banner.add_child(shade)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_preset(Control.PRESET_TOP_WIDE)
	column.offset_top = WEB_SHELL_BRIDGE.get_safe_area_rect(main.game_map.get_viewport_rect().size).position.y + 18.0
	column.add_theme_constant_override("separation", 0)
	_banner.add_child(column)
	_title = Label.new()
	_title.text = title
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	KingdomTheme.apply_title(_title, 60 if victory else 40, KingdomTheme.GOLD if victory else KingdomTheme.RUST)
	column.add_child(_title)
	var story := Label.new()
	story.text = line
	story.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	KingdomTheme.apply_heading(story, 18)
	column.add_child(story)
	for label: Label in [_title, story]:
		label.add_theme_color_override("font_outline_color", KingdomTheme.INK)
		label.add_theme_constant_override("outline_size", 6)


## Warm light over the Sacred Site, drawn under the soldiers.
class SacredLight extends Node2D:
	var radius: float = 200.0
	var _age: float = 0.0

	func _init() -> void:
		var glow := CanvasItemMaterial.new()
		glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = glow

	func advance(step: float) -> void:
		_age += step
		if _age < CHEER_SECONDS:
			queue_redraw()

	func _draw() -> void:
		var strength: float = smoothstep(0.0, 0.8, _age)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.55))
		for ring: int in 8:
			draw_circle(Vector2.ZERO, radius * (1.0 - ring * 0.12), Color(KingdomTheme.GOLD, 0.055 * strength))
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, Color(KingdomTheme.GOLD, 0.8 * strength), 4.0, true)
		if GameManager.reduced_motion:
			return
		for wave: int in 3:
			var t: float = fposmod(_age * 0.55 + wave / 3.0, 1.0)
			draw_arc(Vector2.ZERO, radius * t, 0.0, TAU, 96, Color(KingdomTheme.GOLD, 0.55 * (1.0 - t) * strength), 5.0, true)
