class_name MapBeacon
extends Node2D
## A gold ring and an arrow on the map for a place a lesson speaks of.

const COLOR := Color("f1d18a")
const RADIUS := 64.0
const LIFT := 96.0
const BREATH_SECONDS := 0.6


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


## Vector2.INF puts it away.
func point_to(place: Vector2) -> void:
	visible = place.is_finite()
	if visible:
		global_position = place


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 48, COLOR, 5.0, true)
	draw_set_transform(Vector2.ZERO)
	draw_colored_polygon(PackedVector2Array([Vector2(0, 26 - LIFT), Vector2(-20, -LIFT), Vector2(20, -LIFT)]), COLOR)
