extends Control
## Where the player was attacked lately, for the notice row, the bell and the
## fight report, and the rings around the Sacred Site and the shrines.
## Never changes fog or reads enemies.

const FRONT_RADIUS: float = 320.0
const FRONT_LIFETIME: float = 20.0
const FRONT_SOUND_COOLDOWN: float = 8.0
const GIFT_RADIUS: float = 15.0
## At most two: {position, target, last_hit, last_sound}.
var fronts: Array[Dictionary] = []
var _hud: CanvasLayer
var _map: Node2D
var _site: Node2D


func setup(hud: CanvasLayer, map: Node2D) -> void:
	_hud = hud
	_map = map
	_site = map.get("sacred_site") as Node2D
	name = "BattlefieldFeedback"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## True when it should sound.
func report_attack(target_name: String, world_position: Vector2) -> bool:
	var now: float = GameManager.game_time
	for front: Dictionary in fronts:
		if (front["position"] as Vector2).distance_to(world_position) <= FRONT_RADIUS:
			front["position"] = world_position
			front["target"] = target_name
			front["last_hit"] = now
			var sound_due: bool = now - float(front["last_sound"]) >= FRONT_SOUND_COOLDOWN
			if sound_due:
				front["last_sound"] = now
			return sound_due
	# Retain the two most recently hit distinct locations. A busy front does not
	# throttle a new raid elsewhere, and production never enters this collection.
	if fronts.size() >= 2:
		fronts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["last_hit"]) < float(b["last_hit"]))
		fronts.pop_front()
	fronts.append({"position": world_position, "target": target_name, "last_hit": now, "last_sound": now})
	if _front_kind(target_name) == "BATTLE" and not _is_on_screen(world_position) and (OS.has_feature("mobile") or OS.has_feature("web")):
		Input.vibrate_handheld(80)
	return true


## The battle around this place is over and its result was told.
func settle_battle(world_position: Vector2) -> void:
	for index: int in range(fronts.size() - 1, -1, -1):
		if _front_kind(str(fronts[index]["target"])) == "BATTLE" and (fronts[index]["position"] as Vector2).distance_to(world_position) <= FRONT_RADIUS:
			fronts.remove_at(index)


func _process(_delta: float) -> void:
	for index: int in range(fronts.size() - 1, -1, -1):
		if GameManager.game_time - float(fronts[index]["last_hit"]) > FRONT_LIFETIME:
			fronts.remove_at(index)
	visible = GameManager.current_state == GameManager.GameState.PLAYING
	queue_redraw()


## World positions of raid fronts (workers, traders or buildings hit) whose
## last hit is at most `max_age` game seconds old.
func get_live_raid_positions(max_age: float) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for front: Dictionary in fronts:
		if _front_kind(str(front.get("target", ""))) == "RAID" and GameManager.game_time - float(front.get("last_hit", -100.0)) <= max_age:
			positions.append(front.get("position", Vector2.INF))
	return positions


func _draw() -> void:
	if not is_instance_valid(_site) or not is_instance_valid(_map) or not visible:
		return
	_draw_shrines()
	# Render a map annotation above fog. Only this known location and its public
	# objective state are used; terrain, units and capture participants stay hidden.
	var center: Vector2 = _site.get_global_transform_with_canvas().origin
	var safe: Rect2 = _hud.call("get_world_safe_rect")
	if not safe.has_point(center):
		return
	var status: Dictionary = _site.call("get_status")
	var owner: int = int(status.get("owner", -1))
	var phase: String = str(status.get("phase", "neutral"))
	var color := KingdomTheme.PARCHMENT
	if owner == 0:
		color = KingdomTheme.TEAL
	elif owner == 1:
		color = KingdomTheme.RUST
	if phase in ["contested", "neutralizing"]:
		color = Color("c6b486")
	var camera: Camera2D = _map.get("camera") as Camera2D
	var radius: float = float(_site.call("get_capture_radius_world")) * camera.zoom.x
	draw_arc(center, radius, 0, TAU, 96, Color(color, 0.5), 2.0, true)
	# The badge locates an unseen public objective. Once its ground is visible,
	# let the units at its center remain readable; the ring and HUD keep status.
	var site_tile: Vector2i = _map.call("world_to_tile", _site.global_position)
	if bool(_map.call("is_tile_visible_to_player", site_tile, 0)):
		return
	draw_circle(center, 23, Color(KingdomTheme.INK, 0.95))
	draw_arc(center, 23, 0, TAU, 32, color, 2.5, true)
	draw_line(center + Vector2(-5, 12), center + Vector2(-5, -13), color, 3, true)
	draw_colored_polygon(PackedVector2Array([center + Vector2(-4,-13),center + Vector2(13,-7),center + Vector2(-4,0)]), color)
	var title: String = "Sacred Site"
	var font: Font = DeckCard.FACE
	var text_size: Vector2 = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	var label_rect := _site_caption_rect(center, safe, text_size + Vector2(12, 8))
	if not safe.encloses(label_rect):
		return
	draw_style_box(KingdomTheme.panel_style(Color(KingdomTheme.INK, 0.95), color, 4), label_rect)
	draw_string(font, label_rect.position + Vector2(6, 17), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


static func _site_caption_rect(center: Vector2, safe: Rect2, label_size: Vector2) -> Rect2:
	var x := clampf(center.x - label_size.x * 0.5, safe.position.x, maxf(safe.position.x, safe.end.x - label_size.x))
	var y := center.y + 27.0
	if y + label_size.y > safe.end.y:
		y = center.y - 27.0 - label_size.y
	return Rect2(Vector2(x, y), label_size)


## Soldiers being hit is a battle you chose; workers, traders and buildings
## being hit is a raid on you. The word tells which without reading further.
static func _front_kind(target_name: String) -> String:
	if target_name in ["Villager", "Trader"]:
		return "RAID"
	for stats: Dictionary in BuildingData.BUILDINGS.values():
		if str(stats.get("name", "")) == target_name:
			return "RAID"
	return "BATTLE"


func _is_on_screen(world_position: Vector2) -> bool:
	var screen: Vector2 = get_viewport().get_canvas_transform() * world_position
	return get_viewport().get_visible_rect().grow(-24.0).has_point(screen)


## Shrines are public map features: a ring in their owner's colour, what they
## pay you floating above and, while their ground is unseen, a small badge
## saying what holding one is worth.
func _draw_shrines() -> void:
	var shrines: Variant = _map.get("shrines")
	if not shrines is Array:
		return
	var safe: Rect2 = _hud.call("get_world_safe_rect")
	var camera: Camera2D = _map.get("camera") as Camera2D
	for shrine: Node2D in shrines:
		if not is_instance_valid(shrine):
			continue
		var center: Vector2 = shrine.get_global_transform_with_canvas().origin
		if not safe.has_point(center):
			continue
		var owner: int = int(shrine.get("owning_player"))
		var color: Color = KingdomTheme.TEAL if owner == 0 else (KingdomTheme.RUST if owner == 1 else KingdomTheme.PARCHMENT)
		var radius: float = float(shrine.call("get_capture_radius_world")) * camera.zoom.x
		draw_arc(center, radius, 0, TAU, 64, Color(color, 0.55), 2.0, true)
		var full: bool = shrine.fill >= 1.0
		if full:
			_draw_gift(_gift_place(shrine), ShrineBonus.prize_of(shrine, 0))
		if bool(_map.call("is_tile_visible_to_player", _map.call("world_to_tile", shrine.global_position), 0)):
			continue
		draw_circle(center, 15, Color(KingdomTheme.INK, 0.95))
		draw_arc(center, 15, 0, TAU, 24, color, 2.0, true)
		draw_circle(center, 5, color)
		var title: String = "Shrine, %d gold a second" % roundi(float(shrine.get("gold_per_second")))
		if full:
			title = "Shrine, %d %s" % [ShrineBonus.GIFT, ShrineBonus.prize_of(shrine, 0)]
		elif owner == 0:
			title = "Your shrine"
		elif owner == 1:
			title = "Rival shrine"
		var font: Font = DeckCard.FACE
		var text_size: Vector2 = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
		var label_rect := Rect2(center + Vector2(-text_size.x * 0.5 - 5, 18), text_size + Vector2(10, 6))
		if (_hud.call("get_world_occlusion_rects") as Array[Rect2]).any(label_rect.intersects):
			continue  # Half under a button it is only in the way.
		draw_style_box(KingdomTheme.panel_style(Color(KingdomTheme.INK, 0.9), color, 4), label_rect)
		draw_string(font, label_rect.position + Vector2(5, 14), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


## On the screen, above the ring.
func _gift_place(shrine: Node2D) -> Vector2:
	var radius: float = float(shrine.call("get_capture_radius_world")) * (_map.get("camera") as Camera2D).zoom.x
	return shrine.get_global_transform_with_canvas().origin - Vector2(0, radius * 0.55 + GIFT_RADIUS)


## A finger at this place of the world is on the sign of a full shrine.
func is_gift_at(shrine: Node2D, world: Vector2) -> bool:
	if not is_instance_valid(shrine) or shrine.fill < 1.0:
		return false
	var at: Vector2 = shrine.get_canvas_transform() * world - _gift_place(shrine)
	return absf(at.x) <= 34.0 and absf(at.y) <= GIFT_RADIUS + 6.0


## What a full shrine holds for you, as a picture and a number.
func _draw_gift(at: Vector2, kind: String) -> void:
	if not GameManager.reduced_motion:
		at.y += sin(float(Time.get_ticks_msec()) / 350.0) * 3.0
	var plate := Rect2(at - Vector2(30.0, GIFT_RADIUS), Vector2(60.0, GIFT_RADIUS * 2.0))
	draw_style_box(KingdomTheme.panel_style(Color(KingdomTheme.INK, 0.95), KingdomTheme.GOLD, 8), plate)
	draw_texture_rect(CommandIcons.get_icon(kind), Rect2(at + Vector2(-26.0, -10.0), Vector2.ONE * 20.0), false)
	draw_string(DeckCard.FACE, at + Vector2(-5.0, 6.0), str(ShrineBonus.GIFT), HORIZONTAL_ALIGNMENT_CENTER, 32.0, 17, KingdomTheme.PARCHMENT)
