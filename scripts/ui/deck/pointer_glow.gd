class_name PointerGlow
extends Control
## A gold glow that breathes round the card a lesson points at. It is drawn
## once; only its transparency changes.

## Not over the next card, which stands DeckGeometry.GAP away.
const REACH := 3.0
const BREATH_SECONDS := 0.55
const FAINT := 0.3


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	show_behind_parent = true


func _ready() -> void:
	if GameManager.reduced_motion:
		return
	var tween: Tween = create_tween().set_loops().set_ignore_time_scale().set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "modulate:a", FAINT, BREATH_SECONDS)
	tween.tween_property(self, "modulate:a", 1.0, BREATH_SECONDS)


func _draw() -> void:
	var glow := StyleBoxFlat.new()
	glow.bg_color = Color(KingdomTheme.GOLD, 0.85)
	glow.set_corner_radius_all(12)
	glow.shadow_color = Color(KingdomTheme.GOLD, 0.5)
	glow.shadow_size = 3
	draw_style_box(glow, Rect2(Vector2.ZERO, size).grow(REACH))
