extends Node2D
## Sacred Site — a neutral capturable building at the center of the map.
## Generates gold per second when captured. Becomes contested if both
## players have units nearby.

signal captured(player_id: int)
signal contested()
signal neutralized()
signal victory_timer_tick(player_id: int, remaining: float, total: float)
signal status_changed()
## Shrines only: full with nobody to take the gift, and the gift taken.
signal filled()
signal paid(player_id: int)

enum SiteState {
	NEUTRAL,
	CAPTURING,
	CAPTURED,
	CONTESTED,
}

const NEUTRAL_COLOR: Color = Color("d5cdb5")
const FRIENDLY_COLOR: Color = Color("88b7ad")
const ENEMY_COLOR: Color = Color("d69477")
const CONTESTED_COLOR: Color = Color("c6b486")

## Current state of the sacred site.
var state: SiteState = SiteState.NEUTRAL

## Which player currently owns/is capturing this site (-1 = none).
var owning_player: int = -1

## Capture progress (0.0 to 1.0). Resets when contested.
var capture_progress: float = 0.0

## Time in seconds to fully capture.
@export var capture_time: float = 30.0

## Gold generated per second when captured.
@export var gold_per_second: float = 2.0

## Radius in tiles to detect nearby units.
@export var capture_radius: int = 3

## False for a flank shrine: the same capture ring and gold income, but no
## victory clock, no objective HUD and no building/objective groups.
@export var victory_enabled: bool = true

## Shrines only (ShrineBonus): how full it is, how often it paid, and who was
## last announced as its holder.
var fill: float = 1.0
var payments: int = 0
## What it paid last (ShrineBonus.KINDS), and to whom.
var paid_kind: String = "wood"
var paid_player: int = -1
var last_holder: int = -1
## What it holds for each side since it is full, or "".
var prize: Array[String] = ["", ""]

## How long whoever holds the site now has to hold it for a victory (seconds).
@export var victory_hold_time: float = SkirmishData.SACRED_VICTORY_HOLD_SECONDS:
	set(value):
		victory_hold_time = value
		full_hold_time = value

## The same without a plan. Guardians need less (hold_time_of).
var full_hold_time: float = SkirmishData.SACRED_VICTORY_HOLD_SECONDS

## Game time at which the victory clock may start.
var victory_wake_time: float = SkirmishData.SACRED_VICTORY_WAKE_SECONDS

## Accumulated hold time for the current owner.
var victory_timer: float = 0.0
var match_mode: int = SkirmishData.MatchMode.STANDARD
var control_banks: Array[float] = [0.0, 0.0]
## Public objective facts; replicas receive these from the authority, never fog actors.
var clock_ticking: bool = false
var garrison_paused: bool = false
var _armed_nearby_counts: Array[int] = [0, 0]
const CENSUS_INTERVAL: float = 0.2
## Not saved: a restored site recounts on its first frame.
var _census_cooldown: float = 0.0
var _census: Array[int] = [0, 0]


func configure_match_mode(mode: int) -> void:
	match_mode = SkirmishData.normalize_match_mode(mode)
	victory_hold_time = SkirmishData.get_sacred_target(match_mode)
	victory_wake_time = SkirmishData.get_sacred_wake_seconds(match_mode)
	control_banks = [0.0, 0.0]
	victory_timer = 0.0
	clock_ticking = false
	garrison_paused = false


func hold_time_of(player_id: int) -> float:
	return minf(full_hold_time, SkirmishData.GUARDIANS_HOLD_SECONDS) if player_id in [0, 1] and Plans.is_guardian(player_id) else full_hold_time


## The clock is that of whoever holds the site.
func _follow_owner() -> void:
	var hold: float = hold_time_of(owning_player)
	if hold != victory_hold_time:
		var full: float = full_hold_time
		victory_hold_time = hold
		full_hold_time = full


## Guardians were chosen: what this side has held already stays the same share
## of the whole, so that nobody wins in the very moment of the new age.
func shorten_hold(player_id: int) -> void:
	var share: float = hold_time_of(player_id) / full_hold_time
	control_banks[player_id] *= share
	if owning_player == player_id:
		victory_timer *= share
	_follow_owner()


func _reset_or_restore_timer() -> void:
	victory_timer = control_banks[owning_player] if match_mode != SkirmishData.MatchMode.STANDARD and owning_player in [0, 1] else 0.0


func _advance_victory(delta: float) -> void:
	if owning_player not in [0, 1]:
		return
	clock_ticking = true
	victory_timer += delta
	if match_mode != SkirmishData.MatchMode.STANDARD:
		control_banks[owning_player] = victory_timer
	victory_timer_tick.emit(owning_player, victory_hold_time - victory_timer, victory_hold_time)


## Standard only: an owned clock that no soldier guards loses held time. While
## both sides stand in the ring it stops.
func _drain_victory(delta: float) -> void:
	if match_mode != SkirmishData.MatchMode.STANDARD or owning_player not in [0, 1] or victory_timer <= 0.0:
		return
	victory_timer = maxf(0.0, victory_timer - delta * SkirmishData.SACRED_DRAIN_RATE)
	victory_timer_tick.emit(owning_player, victory_hold_time - victory_timer, victory_hold_time)


## True while an owned Standard clock is losing held time (derived from the
## replicated fields, so clients agree without a protocol change).
func is_draining() -> bool:
	if match_mode != SkirmishData.MatchMode.STANDARD or owning_player not in [0, 1] or victory_timer <= 0.0:
		return false
	return state == SiteState.CAPTURED and (garrison_paused or _being_neutralized)


## ResourceManager stores whole resources. Preserve sub-resource income between
## frames so a normal 60 FPS update does not truncate every award to zero.
var _gold_accumulator: float = 0.0
var _gold_accumulator_owner: int = -1

## Tile position on the map grid.
var tile_position: Vector2i = Vector2i.ZERO
var _last_status_key: String = ""
var _being_neutralized: bool = false


func _ready() -> void:
	# The perimeter inlay keeps a fine screen width through a pinch, even
	# when no capture or clock changes are invalidating the ground art.
	var map := get_parent().get_parent()
	if map != null and map.has_signal("zoom_changed"):
		map.connect("zoom_changed", queue_redraw.unbind(3))
	if not victory_enabled:
		add_to_group("shrines")
		return
	add_to_group("sacred_sites")
	add_to_group("buildings")


func _process(delta: float) -> void:
	_being_neutralized = false
	clock_ticking = false
	garrison_paused = false
	_follow_owner()
	var _pp: int = Time.get_ticks_usec() if PerfProbe.on else 0
	# Round 2 E2 (perf): the ring census runs at about 5 Hz, not every frame.
	# A long step (tests, a hitch) always recounts.
	_census_cooldown -= delta
	if _census_cooldown <= 0.0 or delta >= CENSUS_INTERVAL:
		_census_cooldown = CENSUS_INTERVAL
		_census = _count_nearby_players()
	var nearby: Array[int] = _census
	if PerfProbe.on: PerfProbe.add(&"site.count", _pp)
	var p1_count: int = nearby[0]
	var p2_count: int = nearby[1]

	match state:
		SiteState.NEUTRAL:
			_handle_neutral(p1_count, p2_count, delta)
		SiteState.CAPTURING:
			_handle_capturing(p1_count, p2_count, delta)
		SiteState.CAPTURED:
			var armed_friendly: int = _armed_nearby_counts[owning_player] if owning_player in [0, 1] else 0
			_handle_captured(p1_count, p2_count, delta, armed_friendly)
		SiteState.CONTESTED:
			_handle_contested(p1_count, p2_count, delta)
	if state != SiteState.CAPTURED:
		_reset_gold_accumulator()
	if not victory_enabled:
		ShrineBonus.tick(self, delta)

	_update_visuals()
	_publish_status()


func _handle_neutral(p1: int, p2: int, _delta: float) -> void:
	if p1 > 0 and p2 == 0:
		state = SiteState.CAPTURING
		owning_player = 0
		capture_progress = 0.0
		_reset_or_restore_timer()
	elif p2 > 0 and p1 == 0:
		state = SiteState.CAPTURING
		owning_player = 1
		capture_progress = 0.0
		_reset_or_restore_timer()


func _handle_capturing(p1: int, p2: int, delta: float) -> void:
	var friendly := p1 if owning_player == 0 else p2
	var enemy := p2 if owning_player == 0 else p1

	if enemy > 0 and friendly > 0:
		state = SiteState.CONTESTED
		contested.emit()
		return

	if friendly == 0:
		# Capturing player left — decay progress.
		capture_progress -= delta / capture_time
		if capture_progress <= 0.0:
			capture_progress = 0.0
			state = SiteState.NEUTRAL
			owning_player = -1
			neutralized.emit()
		return

	# Continue capturing — more units = faster capture.
	var speed_mult := minf(friendly, 5) * 0.5 + 0.5  # 1x to 3x speed.
	capture_progress += (delta / capture_time) * speed_mult
	if capture_progress >= 1.0:
		capture_progress = 1.0
		state = SiteState.CAPTURED
		captured.emit(owning_player)


func _handle_captured(p1: int, p2: int, delta: float, armed_friendly: int = 0) -> void:
	_being_neutralized = false
	clock_ticking = false
	garrison_paused = false
	var enemy := p2 if owning_player == 0 else p1
	var friendly := p1 if owning_player == 0 else p2

	if enemy > 0 and friendly > 0:
		state = SiteState.CONTESTED
		contested.emit()
		return

	if enemy > 0 and friendly == 0:
		# Enemy is de-capturing.
		_being_neutralized = true
		_drain_victory(delta)
		capture_progress -= (delta / capture_time) * (minf(enemy, 5) * 0.5 + 0.5)
		if capture_progress <= 0.0:
			capture_progress = 0.0
			state = SiteState.NEUTRAL
			var _old_owner := owning_player
			owning_player = -1
			_reset_or_restore_timer()
			neutralized.emit()
		return

	# Generate gold for the owning player.
	_generate_gold(delta)
	# Shrines only pay. Before the clock opens, the site pays but cannot win.
	if not victory_enabled or victory_wake_remaining() > 0.0:
		return

	# Standard asks an army to occupy the ground it wants to win from. Scouts
	# and workers retain capture, contest and income utility. Control race keeps
	# its established banked-ownership rules. Round 2 E2: leaving drains the
	# held time at SACRED_DRAIN_RATE; losing the site resets it.
	garrison_paused = match_mode == SkirmishData.MatchMode.STANDARD and armed_friendly <= 0
	if garrison_paused:
		_drain_victory(delta)
	else:
		_advance_victory(delta)


## With both sides in the ring everything stops: claim, gold and clock.
func _handle_contested(p1: int, p2: int, delta: float) -> void:
	if p1 == 0 and p2 == 0:
		state = SiteState.NEUTRAL if capture_progress <= 0.0 else SiteState.CAPTURING
		return
	if p1 > 0 and p2 == 0:
		if owning_player == 0:
			state = SiteState.CAPTURING
		else:
			# Switch capturing player.
			capture_progress -= delta / capture_time
			if capture_progress <= 0.0:
				owning_player = 0
				capture_progress = 0.0
				_reset_or_restore_timer()
				state = SiteState.CAPTURING
		return
	if p2 > 0 and p1 == 0:
		if owning_player == 1:
			state = SiteState.CAPTURING
		else:
			capture_progress -= delta / capture_time
			if capture_progress <= 0.0:
				owning_player = 1
				capture_progress = 0.0
				_reset_or_restore_timer()
				state = SiteState.CAPTURING


func _generate_gold(delta: float) -> void:
	# Add gold to the owning player via the ResourceManager autoload.
	if owning_player < 0 or delta <= 0.0:
		return
	if _gold_accumulator_owner != owning_player:
		_gold_accumulator = 0.0
		_gold_accumulator_owner = owning_player
	_gold_accumulator += gold_per_second * delta
	var whole_gold: int = floori(_gold_accumulator + 0.000001)
	if whole_gold <= 0:
		return
	var rm: Node = get_node_or_null("/root/ResourceManager")
	if rm == null or not rm.has_method("add_resource"):
		return
	_gold_accumulator -= float(whole_gold)
	rm.add_resource(owning_player, "gold", whole_gold)


func _reset_gold_accumulator() -> void:
	_gold_accumulator = 0.0
	_gold_accumulator_owner = -1


## Count how many units each player has within the capture radius.
func _count_nearby_players() -> Array[int]:
	var counts: Array[int] = [0, 0]
	_armed_nearby_counts = [0, 0]
	# The map's unit index returns the same units in the same order as the group
	# scan would within this radius; sites outside a GameMap keep the scan.
	var map: Node = get_parent().get_parent() if get_parent() != null else null
	var candidates: Array = map.get_units_near(global_position, get_capture_radius_world()) if map != null and map.has_method("get_units_near") and get_tree().get_node_count_in_group("units") == map.get_spatial_unit_count() else get_tree().get_nodes_in_group("units")
	var radius: float = get_capture_radius_world()
	for unit in candidates:
		if not is_instance_valid(unit) or not unit is Node2D:
			continue
		# Typed fast path for units (same tests, same order, same result).
		if unit is UnitBase:
			var live := unit as UnitBase
			if live.current_state == UnitBase.State.DEAD or global_position.distance_to(live.global_position) > radius:
				continue
			# Who only walks through on the way to somewhere else neither claims
			# the site nor disturbs a claim.
			if live.current_state == UnitBase.State.MOVING and global_position.distance_to(live.move_target) > radius:
				continue
			var owner_id: int = live.get_player_id()
			if owner_id >= 0 and owner_id <= 1:
				counts[owner_id] += 1
				if live.hp > 0.0 and live.damage > 0.0 and live.unit_type != UnitData.UnitType.VILLAGER and live.unit_type != UnitData.UnitType.SCOUT:
					_armed_nearby_counts[owner_id] += 1
			continue
		# Unit death fades for a short time before queue_free. The visual remnant
		# must not capture, contest, or cross a victory boundary during that fade.
		if unit is UnitBase and (unit as UnitBase).current_state == UnitBase.State.DEAD:
			continue
		var unit_node := unit as Node2D
		var dist := global_position.distance_to(unit_node.global_position)
		# Convert pixel distance to approximate tile distance.
		if dist <= get_capture_radius_world():
			var pid := 0
			if unit_node.has_method("get_player_id"):
				pid = unit_node.get_player_id()
			elif unit_node.has_meta("player_id"):
				pid = unit_node.get_meta("player_id")
			if pid >= 0 and pid <= 1:
				counts[pid] += 1
				if unit is UnitBase and is_armed_garrison_unit(unit as UnitBase):
					_armed_nearby_counts[pid] += 1
	return counts


static func is_armed_garrison_unit(unit: UnitBase) -> bool:
	return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and unit.hp > 0.0 and unit.damage > 0.0 and unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT]


# A shallow compass rose is set into the soil. Its rim fills as the site
# changes hands. The slimmer gold inlay measures held time. A full shrine
# lies in light.
const RIM_RADIUS := 54.0
const BRONZE := Color("493d32")
const GILT := Color("f0c779")
const CLAIM_TEAL := Color("4ad8c7")
const CLAIM_RUST := Color("f18459")
const RIM_SCALE := Vector2(1.0, 0.55)
var _visual_key := Vector4i(-1, -1, -1, -1)


func _update_visuals() -> void:
	# One step is less than half a world pixel along the longest part of the rim.
	var key := Vector4i(state, owning_player, roundi(capture_progress * 720.0), roundi(_inlay() * 720.0))
	if key != _visual_key:
		_visual_key = key
		queue_redraw()


func _inlay() -> float:
	if not victory_enabled:
		return 1.0 if fill >= 1.0 else 0.0
	return clampf(victory_timer / victory_hold_time, 0.0, 1.0) if state == SiteState.CAPTURED else 0.0


func _draw() -> void:
	var owner_color := FRIENDLY_COLOR if owning_player == 0 else ENEMY_COLOR
	var site_color := NEUTRAL_COLOR if state == SiteState.NEUTRAL else owner_color
	if state == SiteState.CONTESTED:
		site_color = CONTESTED_COLOR
	# Flank shrines shrink their compass art, but their radius, like the
	# public circle drawn above fog, is measured in world units.
	var radius := get_capture_radius_world() / scale.x
	draw_arc(Vector2.ZERO, radius, 0, TAU, 96, Color(site_color, 0.24), 1.2, true)
	# A crowd can cover the whole compass. Repeat its clockwise claim just
	# inside the pale boundary, still beneath the troops and the fog.
	if state != SiteState.NEUTRAL and capture_progress > 0.0 and owning_player in [0, 1]:
		var pixel := 1.0 / get_global_transform_with_canvas().x.length()
		var inset := radius - 3.0 * pixel
		var end := -PI * 0.5 + TAU * clampf(capture_progress, 0.0, 1.0)
		var claim := CLAIM_TEAL if owning_player == 0 else CLAIM_RUST
		draw_arc(Vector2.ZERO, inset, -PI * 0.5, end, 96, Color(BRONZE, 0.76), 4.0 * pixel, true)
		draw_arc(Vector2.ZERO, inset, -PI * 0.5, end, 96, claim, 2.0 * pixel, true)

	draw_set_transform(Vector2.ZERO, 0.0, RIM_SCALE)
	if not victory_enabled and fill >= 1.0:
		for step: int in 6:
			draw_circle(Vector2.ZERO, radius * (1.0 - step * 0.13), Color(GILT, 0.09))
	draw_arc(Vector2.ZERO, RIM_RADIUS, 0, TAU, 64, Color(BRONZE, 0.72), 9.0, true)
	var stone := NEUTRAL_COLOR if state == SiteState.NEUTRAL else Color("938366")
	draw_arc(Vector2.ZERO, RIM_RADIUS, 0, TAU, 64, stone, 5.0, true)
	if capture_progress > 0.0:
		var end := -PI * 0.5 + TAU * clampf(capture_progress, 0.0, 1.0)
		draw_arc(Vector2.ZERO, RIM_RADIUS, -PI * 0.5, end, 64, site_color, 5.0, true)
	if _inlay() > 0.0:
		var end := -PI * 0.5 + TAU * _inlay()
		draw_arc(Vector2.ZERO, 43.0, -PI * 0.5, end, 48, Color(BRONZE, 0.72), 6.0, true)
		draw_arc(Vector2.ZERO, 43.0, -PI * 0.5, end, 48, GILT, 3.5, true)
	draw_set_transform(Vector2.ZERO)
	# Break the rim with pointed, gilt stones along the two axes.
	_keystone(Vector2(RIM_RADIUS, 0))
	_keystone(Vector2(-RIM_RADIUS, 0))
	_keystone(Vector2(0, RIM_RADIUS * RIM_SCALE.y))
	_keystone(Vector2(0, -RIM_RADIUS * RIM_SCALE.y))


func _keystone(at: Vector2) -> void:
	var x := Vector2(9, 0)
	var y := Vector2(0, 5)
	draw_colored_polygon(PackedVector2Array([at - x, at - y, at + x, at + y]), BRONZE)
	draw_colored_polygon(PackedVector2Array([at - x * 0.65, at - y * 0.65, at + x * 0.65, at + y * 0.65]), GILT)


## API for external systems.
func get_player_id() -> int:
	return owning_player

func get_state() -> SiteState:
	return state

func get_capture_progress() -> float:
	return capture_progress


func get_capture_radius_world() -> float:
	return float(capture_radius * MapData.TILE_WIDTH)


func victory_wake_remaining() -> float:
	return maxf(0.0, victory_wake_time - GameManager.game_time)


func get_status() -> Dictionary:
	var phase: String = "neutral"
	var wake_remaining: float = victory_wake_remaining()
	# While nobody has it, the time is what the player on this screen would need.
	var hold: float = victory_hold_time if owning_player in [0, 1] else hold_time_of(0)
	match state:
		SiteState.CAPTURING: phase = "capturing"
		SiteState.CAPTURED: phase = "neutralizing" if _being_neutralized else ("waiting" if wake_remaining > 0.0 else ("unguarded" if garrison_paused else "holding"))
		SiteState.CONTESTED: phase = "contested"
	return {
		"phase": phase,
		"owner": owning_player,
		"capture_progress": clampf(capture_progress, 0.0, 1.0),
		"remaining": maxf(0.0, hold - victory_timer),
		"total": hold,
		"gold_per_second": gold_per_second,
		"match_mode": match_mode,
		"control_banks": control_banks.duplicate(),
		"clock_ticking": clock_ticking,
		"garrison_paused": garrison_paused,
		"draining": is_draining(),
		"wake_remaining": wake_remaining,
	}


func _publish_status() -> void:
	# Refresh immediately when the phase/owner changes, and only on visible
	# second/percentage boundaries while a timer advances.
	var status: Dictionary = get_status()
	var key: String = "%s:%d:%d:%d:%s:%s:%d:%s" % [status["phase"], owning_player, floori(capture_progress * 100.0), ceili(float(status["remaining"])), clock_ticking, garrison_paused, ceili(float(status["wake_remaining"])), status["draining"]]
	if key == _last_status_key:
		return
	_last_status_key = key
	status_changed.emit()
