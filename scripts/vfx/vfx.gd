class_name VFX
extends RefCounted
## Lightweight one-shot particle effect spawner.
## All methods are static — call VFX.hit_burst(tree, pos) etc.


static func hit_burst(tree: SceneTree, pos: Vector2, color: Color = Color("e8e5db")) -> void:
	if GameManager.reduced_motion or BattleFX.puff("hit", pos, color):
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 3
	p.lifetime = 0.18
	p.explosiveness = 0.95
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 12.0
	p.initial_velocity_max = 26.0
	p.gravity = Vector2(0, 80)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.4
	p.color = color
	p.global_position = pos
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true


static func death_puff(tree: SceneTree, pos: Vector2) -> void:
	if GameManager.reduced_motion or BattleFX.puff("death", pos):
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 5
	p.lifetime = 0.3
	p.explosiveness = 0.85
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 18.0
	p.gravity = Vector2(0, -30)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.5
	var grad := Gradient.new()
	grad.set_color(0, Color(0.24, 0.28, 0.25, 0.4))
	grad.set_color(1, Color(0.24, 0.28, 0.25, 0.0))
	p.color_ramp = grad
	p.global_position = pos
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true


static func gather_particles(tree: SceneTree, pos: Vector2, resource_type: String) -> void:
	if GameManager.reduced_motion:
		return
	var color: Color
	match resource_type:
		"wood":
			color = Color(0.55, 0.35, 0.15)
		"gold":
			color = Color(1.0, 0.85, 0.2)
		"food":
			color = Color(0.4, 0.7, 0.25)
		_:
			color = Color(0.6, 0.6, 0.6)
	if BattleFX.puff("gather", pos, color):
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 5
	p.lifetime = 0.4
	p.explosiveness = 0.9
	p.direction = Vector2.UP
	p.spread = 120.0
	p.initial_velocity_min = 15.0
	p.initial_velocity_max = 35.0
	p.gravity = Vector2(0, 60)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.0
	p.color = color
	p.global_position = pos
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true


static func construction_dust(tree: SceneTree, pos: Vector2) -> void:
	if GameManager.reduced_motion or BattleFX.puff("construction", pos):
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 6
	p.lifetime = 0.5
	p.explosiveness = 0.8
	p.direction = Vector2.UP
	p.spread = 160.0
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 20.0
	p.gravity = Vector2(0, -15)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 3.0
	var grad := Gradient.new()
	grad.set_color(0, Color(0.65, 0.55, 0.35, 0.5))
	grad.set_color(1, Color(0.5, 0.45, 0.3, 0.0))
	p.color_ramp = grad
	p.global_position = pos
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true


## One order, one mark: a ring on the ground that closes on the place. The next
## order takes the last one away.
const MARK_SECONDS := 0.45
## Screen pixels. It starts wide enough to be seen round a thumb.
const MARK_WIDE := 32.0
const MARK_CLOSED := 7.0
const MARK_INK := Color("172d2b")
const MARK_COLORS: Dictionary[String, Color] = {"attack": Color("ffb479"), "move": Color("8cdecf"), "gather": Color("f1d18a"), "rally": Color("88c9f0")}

static var _order_mark: WeakRef
## A match server draws nothing. A test may want the mark all the same.
static var mark_headless: bool = false


## Flat on the ground, like the field itself. `left` runs from 1 to 0; `closed`
## and `extra` are in units of the canvas, `pixel` is one screen pixel in them.
static func draw_order_ring(canvas: CanvasItem, center: Vector2, closed: float, extra: float, left: float, color: Color, pixel: float) -> void:
	var radius: float = closed + (extra * 0.4 if GameManager.reduced_motion else extra * left)
	var alpha: float = minf(1.0, left * 3.0)
	canvas.draw_set_transform(center, 0.0, Vector2(1.0, 0.5))
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 36, Color(MARK_INK, 0.5 * alpha), 6.0 * pixel, true)
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 36, Color(color, alpha), 3.0 * pixel, true)
	canvas.draw_set_transform(Vector2.ZERO)


## A target takes over the mark of the order that was just given.
static func clear_order_mark() -> void:
	var mark: Node = _order_mark.get_ref() if _order_mark != null else null
	if mark != null:
		mark.queue_free()
		(mark as Node2D).hide()


class OrderMarker extends Node2D:
	var kind: String = "move"
	var left: float = 1.0

	func _process(delta: float) -> void:
		# As short at every game speed.
		left -= delta / maxf(0.01, Engine.time_scale) / VFX.MARK_SECONDS
		if left <= 0.0:
			queue_free()
		else:
			queue_redraw()

	func _draw() -> void:
		var pixel: float = 1.0 / maxf(0.1, get_canvas_transform().x.length())
		VFX.draw_order_ring(self, Vector2.ZERO, VFX.MARK_CLOSED * pixel, (VFX.MARK_WIDE - VFX.MARK_CLOSED) * pixel, left, VFX.MARK_COLORS.get(kind, Color.WHITE), pixel)


static func _order_indicator(tree: SceneTree, pos: Vector2, kind: String) -> void:
	if tree.current_scene == null or (DisplayServer.get_name() == "headless" and not mark_headless):
		return
	var marker := OrderMarker.new()
	marker.kind = kind
	marker.z_index = 80
	marker.position = pos
	clear_order_mark()
	_order_mark = weakref(marker)
	tree.current_scene.add_child(marker)


static func move_indicator(tree: SceneTree, pos: Vector2) -> void:
	_order_indicator(tree, pos, "move")


static func attack_move_indicator(tree: SceneTree, pos: Vector2) -> void:
	_order_indicator(tree, pos, "attack")


static func gather_indicator(tree: SceneTree, pos: Vector2) -> void:
	_order_indicator(tree, pos, "gather")


static func rally_indicator(tree: SceneTree, pos: Vector2) -> void:
	_order_indicator(tree, pos, "rally")


## `mark` stands small behind the text. With `stay` it is outlined, to be read
## over a fight, and starts to fade that many seconds later.
static func resource_float(tree: SceneTree, pos: Vector2, text: String, color: Color, size: int = 14, mark: String = "", stay: float = 0.0) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	if stay > 0.0:
		lbl.add_theme_color_override("font_outline_color", KingdomTheme.INK)
		lbl.add_theme_constant_override("outline_size", 5)
	lbl.z_index = 100
	tree.current_scene.add_child(lbl)
	lbl.global_position = pos - Vector2(lbl.get_minimum_size().x * 0.5, 10)
	if mark != "":
		var small := lbl.duplicate() as Label
		small.text = mark
		small.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		small.add_theme_font_size_override("font_size", roundi(size * 0.65))
		lbl.add_child(small)
		small.position = Vector2(lbl.get_minimum_size().x + 3.0, size * 0.35)
	var tween := tree.create_tween()
	tween.set_parallel(true)
	if not GameManager.reduced_motion:
		tween.tween_property(lbl, "global_position:y", pos.y - 40.0, 1.0 + stay)
	tween.tween_property(lbl, "modulate:a", 0.0, 1.0).set_delay(stay)
	tween.chain().tween_callback(lbl.queue_free)
	return lbl


static func building_smoke(tree: SceneTree, pos: Vector2) -> void:
	if GameManager.reduced_motion:
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 4
	p.lifetime = 0.8
	p.explosiveness = 0.6
	p.direction = Vector2.UP
	p.spread = 40.0
	p.initial_velocity_min = 5.0
	p.initial_velocity_max = 15.0
	p.gravity = Vector2(0, -20)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	var grad := Gradient.new()
	grad.set_color(0, Color(0.4, 0.4, 0.4, 0.5))
	grad.set_color(1, Color(0.3, 0.3, 0.3, 0.0))
	p.color_ramp = grad
	p.global_position = pos + Vector2(randf_range(-10, 10), randf_range(-5, 5))
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true


static func building_fire(tree: SceneTree, pos: Vector2) -> void:
	if GameManager.reduced_motion:
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 6
	p.lifetime = 0.5
	p.explosiveness = 0.7
	p.direction = Vector2.UP
	p.spread = 30.0
	p.initial_velocity_min = 10.0
	p.initial_velocity_max = 25.0
	p.gravity = Vector2(0, -30)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 3.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.6, 0.1, 0.8))
	grad.set_color(1, Color(1.0, 0.2, 0.0, 0.0))
	p.color_ramp = grad
	p.global_position = pos + Vector2(randf_range(-8, 8), randf_range(-10, 0))
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true


static func arrow_projectile(tree: SceneTree, from_pos: Vector2, to_pos: Vector2) -> void:
	## Simple arrow: a small yellow-brown dot that flies from attacker to target.
	var arrow := Sprite2D.new()
	arrow.texture = PlaceholderTexture2D.new()
	(arrow.texture as PlaceholderTexture2D).size = Vector2(4, 4)
	arrow.modulate = Color(0.85, 0.65, 0.2)
	arrow.global_position = from_pos
	arrow.z_index = 90
	tree.current_scene.add_child(arrow)
	var fly_time: float = clampf(from_pos.distance_to(to_pos) / 300.0, 0.1, 0.5)
	var tween := tree.create_tween()
	# Arc upward slightly for a natural arrow trajectory
	var mid := (from_pos + to_pos) * 0.5 + Vector2(0, -20)
	tween.tween_property(arrow, "global_position", mid, fly_time * 0.5)
	tween.tween_property(arrow, "global_position", to_pos, fly_time * 0.5)
	tween.tween_callback(arrow.queue_free)


static func building_complete(tree: SceneTree, pos: Vector2) -> void:
	if GameManager.reduced_motion or BattleFX.puff("complete", pos):
		return
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 20
	p.lifetime = 0.5
	p.explosiveness = 0.95
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 30.0
	p.initial_velocity_max = 70.0
	p.gravity = Vector2(0, 50)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 3.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.6, 0.9))
	grad.set_color(1, Color(1.0, 0.8, 0.3, 0.0))
	p.color_ramp = grad
	p.global_position = pos
	tree.current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.emitting = true
