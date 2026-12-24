class_name MapBeacon
extends Node2D
## A gold ring and an arrow on the map for a place a lesson speaks of. Where one
## should press and pull down, the arrow slides down out of the ring.

const COLOR := Color("f1d18a")
const RADIUS := 64.0
const LIFT := 96.0
const BREATH_SECONDS := 0.6
const PULL_WAY := 90.0
const PULL_SECONDS := 1.1

var _pull: bool = false
## How far the arrow has come, 0 to 1.
var _way: float = 1.0


func _init() -> void:
	name = "MapBeacon"
	z_index = 79
	hide()


func _ready() -> void:
	if GameManager.reduced_motion:
		return
	var tween: Tween = create_tween().set_loops().set_ignore_time_scale().set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "modulate:a", 0.4, BREATH_SECONDS)
	tween.tween_property(self, "modulate:a", 1.0, BREATH_SECONDS)


func _process(delta: float) -> void:
	if _pull and visible and not GameManager.reduced_motion:
		_way = fmod(_way + delta / maxf(Engine.time_scale, 0.01) / PULL_SECONDS, 1.0)
		queue_redraw()


## Vector2.INF puts it away.
func point_to(place: Vector2, pull: bool = false) -> void:
	visible = place.is_finite()
	if visible:
		global_position = place
	if pull != _pull:
		_pull = pull
		_way = 1.0
		queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 48, COLOR, 5.0, true)
	draw_set_transform(Vector2.ZERO)
	var head: float = _way * PULL_WAY if _pull else -LIFT
	if _pull:
		draw_line(Vector2.ZERO, Vector2(0, head), COLOR, 6.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, head + 26), Vector2(-20, head), Vector2(20, head)]), COLOR)
