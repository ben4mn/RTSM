extends Node2D
## Synthetic phone-sized volleys through the actual BattleFX pool and layout.
## No renderer required. Compare measured glyphs at different animation phases.

const PHONE := Vector2(667, 375)
var _failures: int = 0
var _visible: bool = true


func _ready() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("[FAIL] battle_text: " + message)


func _pool(zoom: float) -> BattleFX:
	var fx := BattleFX.new()
	fx._zoom = zoom
	fx._view = Rect2(-PHONE * 0.5 / zoom, PHONE / zoom)
	return fx


func _verify(fx: BattleFX, reduced: bool) -> int:
	var font: Font = ThemeDB.fallback_font
	fx._layout_numbers(font, reduced)
	# Independently measure the actual outlined strings, not just reserved boxes.
	var collisions: int = 0
	for phase: float in [0.0, 0.07, 0.27, 0.65, 0.84]:
		var drawn: Array[Rect2] = []
		for n: int in fx._t_shown:
			var i: int = fx._t_order[n]
			var px: int = roundi(fx._t_px[i])
			var size: Vector2 = font.get_string_size(fx._t_text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px)
			var glyphs := Rect2(Vector2(-size.x * 0.5, -font.get_ascent(px)), size)
			glyphs = glyphs.grow(BattleFX.TEXT_OUTLINE)
			var t: float = phase / fx._t_life[i]
			var rise: float = 0.0 if reduced else t * (2.0 - t) * BattleFX.TEXT_RISE_PX
			var scale_factor: float = 1.0 if reduced else lerpf(BattleFX.TEXT_POP, 1.0, minf(phase / 0.12, 1.0))
			var at: Vector2 = fx._t_pos[i] * fx._zoom - Vector2(0, rise)
			var ink := Rect2(at + glyphs.position * scale_factor, glyphs.size * scale_factor)
			_check(fx._t_boxes[n].encloses(ink), "drawn label left its reservation")
			_check(Rect2(-PHONE * 0.5, PHONE).encloses(ink), "test data left phone viewport")
			for previous: Rect2 in drawn:
				if previous.intersects(ink):
					collisions += 1
			drawn.append(ink)
	_check(collisions == 0, "outlined text collisions at zoom %.2f" % fx._zoom)
	return collisions


func _density(zoom: float, reduced: bool) -> int:
	var fx: BattleFX = _pool(zoom)
	var rng_before: int = fx._rng.state
	for y: int in 4:
		for x: int in 6:
			var at := Vector2((x - 2.5) * 22.0, (y - 1.5) * 21.0)
			fx._number(1 + y * 6 + x, at, 10.0 + x, Color.WHITE, 13.0)
	# Marked after HP loss, when both patch and pool may already be full.
	fx._number(100, Vector2.ZERO, 8.0, Color.WHITE, 13.0)
	fx._mark_counter(100, 1.5)
	var overlaps: int = _verify(fx, reduced)
	var count: int = fx._t_shown
	_check(count > 0 and fx._t_host[fx._t_order[0]] == 100, "late counter lost to ordinary hits")
	_check(fx._t_live == fx._count_live(fx._t_age, fx._t_life), "pool count drifted on replacement")
	_check(fx._rng.state == rng_before, "numbers consumed cosmetic RNG")
	if zoom < 0.5:
		_check(count <= 3, "too many labels in a 47 by 27 pixel melee")
	fx.free()
	fx = _pool(zoom)
	for n: int in 5:
		var at := Vector2((n - 2) * 110.0 / zoom, 0)
		fx._number(n + 1, at, 12.0, Color.WHITE, 13.0)
	fx._mark_counter(1, 2.0)
	fx._mark_heavy(3)
	overlaps += _verify(fx, reduced)
	_check(fx._t_shown == 5, "sparse labels suppressed")
	print("battle_text zoom=%.2f reduced=%s dense=%d/25 sparse=%d/5 collisions=%d" % [zoom, reduced, count, fx._t_shown, overlaps])
	fx.free()
	return count


func _priority_and_zoom() -> void:
	var fx: BattleFX = _pool(2.2)
	var first := Vector2(-35, 0)
	var second := Vector2(35, 0)
	fx._number(1, first, 420.0, Color.WHITE, 13.0)
	fx._number(2, second, 9.0, Color.WHITE, 13.0)
	fx._mark_heavy(2)
	_verify(fx, false)
	_check(fx._t_shown == 2, "duel should retain both readings")
	fx._zoom = 0.42
	_verify(fx, false)
	_check(fx._t_shown == 1 and fx._t_host[fx._t_order[0]] == 2, "charge lost during pinch")
	fx._zoom = 2.2
	_verify(fx, false)
	_check(fx._t_shown == 1, "pinch resurrected stale suppressed text")
	fx._number(1, first + Vector2.RIGHT, 9.0, Color.WHITE, 13.0)
	fx._mark_counter(1, 1.5)
	fx._mark_heavy(1)
	_verify(fx, false)
	var winner: int = fx._t_order[0]
	_check(fx._t_shown == 2 and fx._t_text[winner] == "-429 ×1.5", "merged charge lost its counter or total")
	_check(fx._t_pos[winner] == first + Vector2.RIGHT, "merge detached from latest impact")
	fx._number(-1, first, 3.0, Color.GOLD, 15.0, 0.5, true)
	fx._number(-1, first, 4.0, Color.GOLD, 15.0, 0.5, true)
	_verify(fx, false)
	_check(fx._t_live == 3 and fx._t_shown == 2 and fx._t_text[fx._t_order[0]] == "+7", "gold lost, stacked, or combined with damage")
	fx.free()


func _stability() -> void:
	var fx: BattleFX = _pool(1.0)
	fx._number(1, Vector2.ZERO, 8.0, Color.WHITE, 13.0)
	fx._layout_numbers(ThemeDB.fallback_font, false)
	for host: int in range(2, 40):
		fx._number(host, Vector2(host % 7, 0), 8.0, Color.WHITE, 13.0)
		fx._layout_numbers(ThemeDB.fallback_font, false)
		_check(fx._t_shown == 1 and fx._t_host[fx._t_order[0]] == 1, "equal chip hits displaced the visible reading")
	_check(fx._t_live <= 3, "single patch monopolized pool")
	fx.free()


func is_entity_visible_to_player(_actor: Node2D, _player: int) -> bool:
	return _visible


func _visibility() -> void:
	var fx: BattleFX = _pool(1.0)
	add_child(fx)
	var unit: UnitBase = load("res://scenes/units/archer.tscn").instantiate() as UnitBase
	unit.player_owner = 1
	add_child(unit)
	_visible = false
	BattleFX.unit_damaged(unit, 6.0)
	_check(fx._t_live == 0, "hidden unit admitted")
	_visible = true
	BattleFX.unit_damaged(unit, 6.0)
	var anchor: Vector2 = fx._t_pos[0]
	unit.position += Vector2(80, 0)
	_visible = false
	BattleFX.unit_damaged(unit, 10.0)
	_verify(fx, false)
	_check(fx._t_shown == 1 and fx._t_amount[0] == 6.0 and fx._t_pos[0] == anchor, "hidden motion or damage leaked")
	fx._process_fx(1.2)
	_check(fx._t_live == 0 and fx._t_shown == 0, "expired readings survived")
	unit.free()
	fx.free()


func _run() -> void:
	for reduced: bool in [false, true]:
		var wide: int = _density(0.42, reduced)
		_density(1.25, reduced)
		var close: int = _density(2.2, reduced)
		_check(close > wide, "zoomed-in melee did not recover separated readings")
	_priority_and_zoom()
	_stability()
	_visibility()
	if _failures == 0:
		print("[PASS] battle_text: phone density, zoom, priority, pooling, visibility and reduced motion")
	get_tree().quit(0 if _failures == 0 else 1)
