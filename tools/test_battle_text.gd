extends Node2D
## The figures over the battlefield: only gold that was gained ("+3"). They
## stay apart, few, readable at every zoom and out of the fog. No blow shows one.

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


## Lays the figures out and measures the drawn strings through their whole life.
func _verify(fx: BattleFX, reduced: bool) -> void:
	var font: Font = ThemeDB.fallback_font
	fx._layout_numbers(font, reduced)
	for phase: float in [0.0, 0.07, 0.27, 0.65, 0.84]:
		var drawn: Array[Rect2] = []
		for n: int in fx._t_shown:
			var i: int = fx._t_order[n]
			var size: Vector2 = font.get_string_size(fx._t_text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, BattleFX.TEXT_PX)
			var glyphs := Rect2(Vector2(-size.x * 0.5, -font.get_ascent(BattleFX.TEXT_PX)), size).grow(BattleFX.TEXT_OUTLINE)
			var t: float = phase / fx._t_life[i]
			var rise: float = 0.0 if reduced else t * (2.0 - t) * BattleFX.TEXT_RISE_PX
			var grown: float = 1.0 if reduced else lerpf(BattleFX.TEXT_POP, 1.0, minf(phase / 0.12, 1.0))
			var at: Vector2 = fx._t_pos[i] * fx._zoom - Vector2(0, rise)
			var ink := Rect2(at + glyphs.position * grown, glyphs.size * grown)
			_check(fx._t_boxes[n].encloses(ink), "a figure left its reserved place")
			_check(not drawn.any(func(other: Rect2) -> bool: return other.intersects(ink)), "figures collide at zoom %.2f" % fx._zoom)
			drawn.append(ink)


func _density(zoom: float, reduced: bool) -> int:
	var fx: BattleFX = _pool(zoom)
	for y: int in 4:
		for x: int in 6:
			fx._number(1 + y * 6 + x, Vector2((x - 2.5) * 22.0, (y - 1.5) * 21.0), 1 + x)
	_verify(fx, reduced)
	var count: int = fx._t_shown
	_check(count > 0 and fx._t_live == fx._count_live(fx._t_age, fx._t_life), "the pool lost count")
	if zoom < 0.5:
		_check(count <= 3, "%d figures over a 47 by 27 pixel raid" % count)
	fx.free()
	return count


func _merging() -> void:
	var fx: BattleFX = _pool(1.0)
	fx._number(1, Vector2.ZERO, 3)
	fx._number(1, Vector2.RIGHT, 4)
	_verify(fx, false)
	_check(fx._t_live == 1 and fx._t_text[0] == "+7" and fx._t_pos[0] == Vector2.RIGHT, "gold of one raider does not add up")
	for host: int in range(2, 40):
		fx._number(host, Vector2(host % 7, 0), 7)
		fx._layout_numbers(ThemeDB.fallback_font, false)
		_check(fx._t_shown == 1 and fx._t_host[fx._t_order[0]] == 1, "an equal gain pushed the visible one away")
	fx._step_pool(fx._t_age, fx._t_life, 1.2)
	_check(fx._count_live(fx._t_age, fx._t_life) == 0, "old figures stay")
	fx.free()


func is_entity_visible_to_player(_actor: Node2D, _player: int) -> bool:
	return _visible


func _raids_and_blows() -> void:
	var fx: BattleFX = _pool(1.0)
	add_child(fx)
	var raider: UnitBase = load("res://scenes/units/cavalry.tscn").instantiate() as UnitBase
	var victim: UnitBase = load("res://scenes/units/archer.tscn").instantiate() as UnitBase
	victim.player_owner = 1
	victim.position = Vector2(20, 0)
	add_child(raider)
	add_child(victim)
	var house := BuildingBase.new()
	house.building_type = BuildingData.BuildingType.HOUSE
	house.player_owner = 1
	house.state = BuildingBase.State.ACTIVE
	add_child(house)
	_check(Combat.get_counter_bonus(raider.unit_type, victim.unit_type) > 1.0, "the staged blow has no bonus")
	Combat.deal_damage(raider, victim)
	Combat.deal_damage_to_building(raider, house)
	BattleFX.charge_struck(raider, victim)
	_check(victim.hp < victim.max_hp and house.hp < house.max_hp, "the blows did not land")
	_check(fx._p_live > 0, "a blow has no picture at all")
	_check(fx._t_live == 0, "a blow shows a figure")
	_visible = false
	BattleFX.loot_gained(raider, victim, 3)
	_check(fx._t_live == 0, "gold shows out of the fog")
	_visible = true
	BattleFX.loot_gained(raider, victim, 3)
	_check(fx._t_live == 1 and fx._t_text[0] == "+3", "gold gained is not shown")
	for node: Node in [raider, victim, house, fx]:
		node.free()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.reduced_motion = false
	for reduced: bool in [false, true]:
		var wide: int = _density(0.42, reduced)
		_density(1.25, reduced)
		_check(_density(2.2, reduced) > wide, "zooming in does not bring the figures back")
	_merging()
	_raids_and_blows()
	if _failures == 0:
		print("[PASS] battle_text")
	get_tree().quit(0 if _failures == 0 else 1)
