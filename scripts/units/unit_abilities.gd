class_name UnitAbilities
extends RefCounted
## Round 2 workstream C: the three kingdoms' unit abilities.
##
## A unit gets an ability from its civilization override (`"ability"` in
## CivilizationData.unit_overrides). Everything here is static; the unit only
## carries `_ability_kind` (derived from data) plus two saved fields
## (`_ability_timer`, `_ability_ready`) and calls `tick` while it has one.
##
##   Charge  (French Chevalier)  an order: a rested rider gallops at an enemy
##           for up to CHARGE_SECONDS and its first hit is heavy, then it rests
##           for CHARGE_RECHARGE_SECONDS. A gallop that hits nobody is wasted.
##           Warriors stop it: no rider aims at one, and none gets the bonus.
##           The computer's riders charge by themselves. Pennon up = rested.
##   Emplace (English Longbow)   after EMPLACE_SECONDS standing still: more
##           range and a faster bow. Stakes at its feet = emplaced.
##   Pillage (Mongol Outrider)   gold for every hit on a building and for every
##           Villager slain. A loot sack and a "+n" figure show each payout.
##
## `_ability_ready` is the one visible flag (pennon / stakes / sack). It is
## saved with the unit and sent to clients as the unit actor's `ability` field.
##
## Hooks into shared code, one call each:
##   UnitBase._load_stats_from_data -> setup          UnitBase._process -> tick
##   Combat.queue_melee_attack -> melee_bonus_damage  Combat.resolve_unit_hit -> on_unit_hit
##   Combat.deal_damage_to_building -> on_building_hit
##   UnitBase.get_movement_speed -> CHARGE_SPEED   UnitBase._strike -> pending_charge_damage
##   ResearchEffects.gather_multiplier -> gather_bonus (the wildlife hook)
##   main._on_research_completed -> on_research_completed
##   network_match snapshot/apply -> `ability` flag / set_replica_ready

enum Kind { NONE, CHARGE, EMPLACE, PILLAGE }
const KIND_BY_ID: Dictionary = {"charge": Kind.CHARGE, "emplace": Kind.EMPLACE, "pillage": Kind.PILLAGE}

# --- Tuning (workstream E: retune freely; ratios survive the stat rescale) ---
## Rest after a Charge, in seconds. Fighting on does not delay it.
const CHARGE_RECHARGE_SECONDS: float = 22.0
## The gallop: how long it lasts and how much faster the rider is meanwhile.
const CHARGE_SECONDS: float = 2.0
const CHARGE_SPEED: float = 1.7
## World pixels within which a rider finds somebody to charge.
const CHARGE_REACH: float = 240.0
## Bonus HP loss of the charged hit, as a ratio of the attacker's own base
## damage: +18 at the Chevalier's 9 damage (+26 as a Knight).
const CHARGE_DAMAGE_RATIO: float = 2.0
## Registry key: seconds added to the rest (Chivalry writes -11).
const CHARGE_RECHARGE_KEY: String = "civ_charge_recharge"
const CHARGE_MIN_RECHARGE_SECONDS: float = 1.0

## Seconds a Longbow must stand still before it is emplaced.
const EMPLACE_SECONDS: float = 2.5
const EMPLACE_RANGE_TILES: float = 1.0
const EMPLACE_INTERVAL_MULTIPLIER: float = 0.8
## World pixels of jostling (formation spacing) that do not break the stakes.
const EMPLACE_DRIFT: float = 10.0

## Gold per Outrider hit on a building / per Villager slain (Round 2 E scale).
const PILLAGE_GOLD_PER_BUILDING_HIT: int = 2
const PILLAGE_GOLD_PER_VILLAGER_KILL: int = 10
## Registry key: fraction added to both payouts (Yam writes +1.0 = doubled).
const PILLAGE_KEY: String = "civ_pillage"
const LOOT_SHOW_SECONDS: float = 1.6

## Registry key (fraction) for the Mongol herd-and-game gathering bonus.
## Wildlife stream: any harvest target in group "wildlife", or exposing a
## `gather_multiplier` property, receives it through `gather_bonus` below; no
## other call is needed.
const WILDLIFE_KEY: String = "gather_wildlife"
const WILDLIFE_GROUP: String = "wildlife"

const SECTION: String = "civ_abilities"
const OVERLAY_NAME: String = "AbilityOverlay"
const OVERLAY_TEXTURES: Dictionary = {
	Kind.CHARGE: "res://assets/units/overlay_pennon.svg",
	Kind.EMPLACE: "res://assets/units/overlay_stakes.svg",
	Kind.PILLAGE: "res://assets/units/overlay_loot.svg",
}


## Balance telemetry, per player: counts since the match started. Read by
## tools/probe_joy_match.gd; nothing in the simulation depends on it.
static var telemetry: Dictionary = {}


class Overlay extends Sprite2D:
	## The pennon / stakes / loot sack. Presentation only. It keeps its own
	## process mode so it also animates on inert network replicas.
	var host_sprite: Sprite2D = null
	var anchor: Vector2 = Vector2.ZERO
	var rest_scale: Vector2 = Vector2.ONE
	var mirrors: bool = false
	var flutter: float = 0.0
	var _age: float = 0.0

	func appear(animated: bool) -> void:
		_age = 0.0 if animated else 1.0
		visible = true
		set_process(true)
		_pose()

	func disappear() -> void:
		visible = false
		set_process(false)

	func _process(delta: float) -> void:
		_age += delta
		_pose()
		if not mirrors and flutter <= 0.0 and _age > 0.3:
			set_process(false)

	func _pose() -> void:
		var pop: float = 1.0
		if _age < 0.24 and not GameManager.reduced_motion:
			var t: float = _age / 0.24
			# Overshoot, then settle: the pennon snaps up, the stakes thud in.
			pop = 1.0 + 0.28 * sin(t * PI) - (1.0 - t) * (1.0 - t)
		var flipped: bool = mirrors and is_instance_valid(host_sprite) and host_sprite.flip_h
		position = Vector2(-anchor.x if flipped else anchor.x, anchor.y)
		scale = Vector2(-rest_scale.x if flipped else rest_scale.x, rest_scale.y) * maxf(0.05, pop)
		if flutter > 0.0 and not GameManager.reduced_motion:
			skew = sin(_age * 6.5) * flutter


static func install(main: Node) -> void:
	## Ability state travels in UNIT_FIELDS; this only re-derives the overlays
	## once a solo save has been restored.
	main.ext.register_save(SECTION, _capture, _restore, _finalize_restore.bind(main))
	main.ext.register_command("charge", func(_owner: int, _packet: Dictionary, units: Array, _target: Node2D, _position: Vector2) -> String: return order_charge(units))
	telemetry = {0: {"charge_hits": 0, "charge_damage": 0, "emplacements": 0, "pillage_gold": 0}, 1: {"charge_hits": 0, "charge_damage": 0, "emplacements": 0, "pillage_gold": 0}}


static func _count(player_id: int, key: String, amount: int = 1) -> void:
	if telemetry.has(player_id):
		telemetry[player_id][key] = int(telemetry[player_id].get(key, 0)) + amount


# --- Data helpers ------------------------------------------------------------

static func kind_of(unit_type: int, player_id: int) -> int:
	if player_id < 0:
		return Kind.NONE
	return int(KIND_BY_ID.get(CivilizationData.get_unit_ability(CivilizationData.for_player(player_id), unit_type), Kind.NONE))


static func get_charge_recharge(player_id: int) -> float:
	return maxf(CHARGE_MIN_RECHARGE_SECONDS, CHARGE_RECHARGE_SECONDS + GameManager.get_modifier(player_id, CHARGE_RECHARGE_KEY))


static func get_charge_bonus(unit: UnitBase) -> float:
	return maxf(1.0, round(unit.damage * CHARGE_DAMAGE_RATIO))


static func get_pillage_gold(player_id: int, villager_kill: bool) -> int:
	var base: int = PILLAGE_GOLD_PER_VILLAGER_KILL if villager_kill else PILLAGE_GOLD_PER_BUILDING_HIT
	return maxi(0, int(round(float(base) * GameManager.get_modifier_multiplier(player_id, PILLAGE_KEY))))


static func describe(kind: int, player_id: int = -1, unit_type: int = UnitData.UnitType.CAVALRY) -> String:
	## One learnable line for the unit card, the recruit sheet and the picker.
	## Numbers come from the constants and the player's research.
	match kind:
		Kind.CHARGE:
			var bonus: int = int(round(float(UnitData.get_unit_stats(unit_type, player_id).get("damage", 0)) * CHARGE_DAMAGE_RATIO))
			return _describe_charge(bonus, get_charge_recharge(player_id))
		Kind.EMPLACE:
			return "Emplace: stands still %s s to plant stakes: +%d range and shoots %d%% faster until it moves." % [str(EMPLACE_SECONDS).trim_suffix(".0"), int(EMPLACE_RANGE_TILES), int(round((1.0 / EMPLACE_INTERVAL_MULTIPLIER - 1.0) * 100.0))]
		Kind.PILLAGE:
			return "Pillage: +%d gold for every hit on a building, +%d for every Villager slain." % [get_pillage_gold(player_id, false), get_pillage_gold(player_id, true)]
	return ""


static func _describe_charge(bonus: int, rest: float) -> String:
	return "Charge: on your order they gallop in, and the first hit deals +%d damage. Then they rest for %d s. Warriors stop it." % [bonus, int(round(rest))]


static func card_line(unit_type: int, player_id: int) -> String:
	return describe(kind_of(unit_type, player_id), player_id, unit_type)


static func describe_for_civilization(civilization: int) -> String:
	## Picker copy, before any match exists: the base numbers.
	for unit_type: int in CivilizationData.DEFINITIONS[CivilizationData.normalize(civilization)]["unit_overrides"]:
		var kind: int = int(KIND_BY_ID.get(CivilizationData.get_unit_ability(civilization, unit_type), Kind.NONE))
		if kind == Kind.CHARGE:
			var damage: float = float(CivilizationData.get_unit_stats(UnitData.UNITS[unit_type], unit_type, civilization).get("damage", 0))
			return _describe_charge(int(round(damage * CHARGE_DAMAGE_RATIO)), CHARGE_RECHARGE_SECONDS)
		if kind == Kind.PILLAGE:
			return "Pillage: +%d gold for every hit on a building, +%d for every Villager slain." % [PILLAGE_GOLD_PER_BUILDING_HIT, PILLAGE_GOLD_PER_VILLAGER_KILL]
		if kind != Kind.NONE:
			return describe(kind)
	return ""


# --- Unit lifecycle ----------------------------------------------------------

static func setup(unit: UnitBase) -> void:
	## Called when a unit loads its data stats (spawn, replicas, restore).
	unit._ability_kind = kind_of(unit.unit_type, unit.player_owner)
	unit._ability_timer = 0.0
	unit._ability_ready = false


static func tick(unit: UnitBase, delta: float) -> void:
	## Authority only (replicas never process). Cheap: a few float compares.
	match unit._ability_kind:
		Kind.CHARGE:
			if is_charging(unit):
				unit._ability_timer += delta
				if unit._ability_timer >= 0.0:
					_end_charge(unit)
			elif not unit._ability_ready:
				unit._ability_timer += delta
				if unit._ability_timer >= get_charge_recharge(unit.player_owner):
					unit._ability_timer = 0.0
					_set_ready(unit, true)
			elif unit.current_state == UnitBase.State.ATTACKING and _charges_by_itself(unit.player_owner) and _can_reach_with_charge(unit.attack_target, unit):
				_begin_charge(unit)
		Kind.EMPLACE:
			var position: Vector2 = unit.global_position
			if not unit._ability_anchor.is_finite():
				unit._ability_anchor = position
			if unit.current_state == UnitBase.State.MOVING or position.distance_squared_to(unit._ability_anchor) > EMPLACE_DRIFT * EMPLACE_DRIFT:
				unit._ability_anchor = position
				unit._ability_timer = 0.0
				if unit._ability_ready:
					_set_emplaced(unit, false)
			elif not unit._ability_ready:
				unit._ability_timer += delta
				if unit._ability_timer >= EMPLACE_SECONDS:
					_set_emplaced(unit, true)
		Kind.PILLAGE:
			if unit._ability_ready:
				unit._ability_timer -= delta
				if unit._ability_timer <= 0.0:
					_set_ready(unit, false)


static func _set_ready(unit: UnitBase, ready: bool) -> void:
	if unit._ability_ready == ready:
		return
	unit._ability_ready = ready
	refresh_overlay(unit, true)


static func _set_emplaced(unit: UnitBase, emplaced: bool) -> void:
	## The single place a Longbow's range and bow speed change. `attack_range`
	## and `attack_speed` stay the unit's effective values, so research
	## (`attack_range += ...`) and saves compose without special cases.
	if unit._ability_ready == emplaced:
		return
	var range_bonus: float = MapData.range_tiles_to_world(EMPLACE_RANGE_TILES)
	if emplaced:
		_count(unit.player_owner, "emplacements")
		unit.attack_range += range_bonus
		unit.attack_speed /= EMPLACE_INTERVAL_MULTIPLIER
	else:
		unit.attack_range -= range_bonus
		unit.attack_speed *= EMPLACE_INTERVAL_MULTIPLIER
	unit._ability_timer = 0.0
	_set_ready(unit, emplaced)


# --- Charge ------------------------------------------------------------------
# One pair of saved fields tells all: `_ability_ready` with a timer below zero
# is a gallop that ends at zero, ready otherwise is rested, and not ready
# counts the rest up.

static func is_charging(unit: UnitBase) -> bool:
	return unit._ability_timer < 0.0 and unit._ability_kind == Kind.CHARGE


static func has_charge(units: Array) -> bool:
	return units.any(_has_charge)


## True while at least one of these soldiers is rested and could charge.
static func can_charge(units: Array) -> bool:
	return units.any(_is_rested)


## 0 to 1: how far the soldier closest to its next Charge has rested. 0 when
## nobody here can ever charge.
static func recharge_fraction(units: Array) -> float:
	var best: float = 0.0
	for unit: Variant in units:
		if _is_rested(unit):
			return 1.0
		if _has_charge(unit):
			best = maxf(best, clampf(unit._ability_timer / get_charge_recharge(unit.player_owner), 0.0, 1.0))
	return best


## Every rested rider among `units` with an enemy in reach charges: the enemy
## it is fighting, else the one worth fighting most. The others keep their
## Charge. Returns "" or a short reason for the player.
static func order_charge(units: Array) -> String:
	if not has_charge(units):
		return "Select Chevaliers to charge"
	if not can_charge(units):
		# A second tap during the gallop asks for what is already happening.
		if units.any(func(unit: Variant) -> bool: return _has_charge(unit) and is_charging(unit)):
			return ""
		return "Your Chevaliers are still resting"
	var started: bool = false
	for unit: Variant in units:
		if not _is_rested(unit):
			continue
		var target: UnitBase = unit.attack_target if _can_reach_with_charge(unit.attack_target, unit) else UnitAutoTargeting.best_unit(unit, CHARGE_REACH, false, _can_reach_with_charge.bind(unit))
		if target == null:
			continue
		if unit.current_state != UnitBase.State.ATTACKING or unit.attack_target != target:
			unit.command_attack(target, false, false)
		unit._told_to_run = false
		_begin_charge(unit)
		started = true
	if started:
		return ""
	var warriors: bool = units.any(func(unit: Variant) -> bool: return _is_rested(unit) and UnitAutoTargeting.best_unit(unit, CHARGE_REACH, false, _gallop_reaches.bind(unit)) != null)
	return "Warriors stop a Charge" if warriors else "No enemy close enough to charge"


static func _has_charge(unit: Variant) -> bool:
	return is_instance_valid(unit) and unit is UnitBase and unit._ability_kind == Kind.CHARGE and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]


static func _is_rested(unit: Variant) -> bool:
	return _has_charge(unit) and unit._ability_ready and unit._ability_timer >= 0.0


## Nobody charges at Warriors, neither the player's riders nor the computer's.
static func _can_reach_with_charge(target: Variant, unit: UnitBase) -> bool:
	return is_instance_valid(target) and not _stops_charge(target) and _gallop_reaches(target, unit)


static func _stops_charge(target: UnitBase) -> bool:
	return target.unit_type == UnitData.UnitType.INFANTRY


## Near enough, and one gallop gets there by a way the rider can take.
static func _gallop_reaches(target: Variant, unit: UnitBase) -> bool:
	if not unit._is_valid_target(target):
		return false
	var from: Vector2 = unit.global_position
	var to: Vector2 = target.global_position
	var map: Node2D = unit._get_navigation_map()
	if from.distance_to(to) > CHARGE_REACH:
		return false
	if map == null or not map.has_method("get_navigation_world_path") or unit._is_navigation_segment_clear(from, to, map):
		return true
	var reach: float = unit.attack_range + 8.0
	var route: PackedVector2Array = map.get_navigation_world_path(from, to, reach)
	if route.is_empty() or route[route.size() - 1].distance_to(to) > reach + MapData.TILE_WIDTH * 0.5:
		return false
	var length: float = 0.0
	for index: int in range(1, route.size()):
		length += route[index - 1].distance_to(route[index])
	return length <= unit.speed * CHARGE_SPEED * CHARGE_SECONDS


static func _charges_by_itself(player_id: int) -> bool:
	return player_id != 0 and not NetworkSession.is_network_match()


static func _begin_charge(unit: UnitBase) -> void:
	unit._ability_timer = -CHARGE_SECONDS
	# A swing under way becomes the heavy hit; the next one waits its turn.
	if unit._attack_windup_remaining < 0.0:
		unit.attack_cooldown = 0.0


static func _end_charge(unit: UnitBase) -> void:
	unit._ability_timer = 0.0
	_set_ready(unit, false)


## What the gallop adds to a blow on this enemy. The blow itself and the damage
## promised for it both ask here.
static func pending_charge_damage(attacker: UnitBase, defender: UnitBase) -> float:
	return get_charge_bonus(attacker) if is_charging(attacker) and not _stops_charge(defender) else 0.0


# --- Combat hooks ------------------------------------------------------------

static func melee_bonus_damage(attacker: UnitBase, defender: UnitBase) -> float:
	## Bonus HP loss for the melee blow being released now; spends the Charge.
	var bonus: float = pending_charge_damage(attacker, defender)
	if bonus > 0.0:
		_end_charge(attacker)
		_count(attacker.player_owner, "charge_hits")
		_count(attacker.player_owner, "charge_damage", int(bonus))
	return bonus


static func on_unit_hit(attacker: UnitBase, defender: UnitBase, charged: bool, killed: bool) -> void:
	## After a unit-vs-unit hit resolved. `attacker` may already be gone.
	if not is_instance_valid(attacker):
		return
	if charged and is_instance_valid(defender) and defender.visible:
		BattleFX.charge_struck(attacker, defender)
	if killed and attacker._ability_kind == Kind.PILLAGE and is_instance_valid(defender) and defender.unit_type == UnitData.UnitType.VILLAGER and defender.player_owner != attacker.player_owner:
		_pay_pillage(attacker, defender, get_pillage_gold(attacker.player_owner, true))


static func on_building_hit(attacker: UnitBase, building: BuildingBase) -> void:
	if attacker._ability_kind == Kind.PILLAGE and building.player_owner != attacker.player_owner:
		_pay_pillage(attacker, building, get_pillage_gold(attacker.player_owner, false))


static func _pay_pillage(attacker: UnitBase, victim: Node2D, gold: int) -> void:
	if gold <= 0:
		return
	ResourceManager.add_resource(attacker.player_owner, "gold", gold)
	_count(attacker.player_owner, "pillage_gold", gold)
	attacker._ability_timer = LOOT_SHOW_SECONDS
	_set_ready(attacker, true)
	# The figure belongs to the raider: only its owner's screen shows it.
	if attacker.player_owner == 0:
		BattleFX.loot_gained(attacker, victim, gold)


# --- Economy hook ------------------------------------------------------------

static func is_wildlife(target: Node) -> bool:
	return target != null and (target.is_in_group(WILDLIFE_GROUP) or target.get("gather_multiplier") != null)


static func gather_bonus(player_id: int, resource_type: String, target: Node) -> float:
	## Fraction added to one villager gather tick by kingdom identity.
	## Wildlife hook: sheep, deer and boar carcasses qualify through
	## `is_wildlife`. Until they exist, berry bushes also qualify
	## (CivilizationData.WILDLIFE_BONUS_INCLUDES_BERRIES).
	if resource_type != "food" or target == null or target is BuildingBase:
		return 0.0
	var bonus: float = GameManager.get_modifier(player_id, WILDLIFE_KEY)
	if bonus == 0.0:
		return 0.0
	if is_wildlife(target):
		return bonus
	if CivilizationData.WILDLIFE_BONUS_INCLUDES_BERRIES and target is ResourceNode:
		return bonus
	return 0.0


# --- Research ----------------------------------------------------------------

static func on_research_completed(main: Node, player_id: int, research_id: String) -> void:
	## Authority: unique technologies that scale a line's HP or speed reach the
	## units already on the field (new ones read UnitData.get_unit_stats).
	if player_id < 0 or player_id >= main._player_units.size():
		return
	var effects: Dictionary = TechData.get_research_definition(research_id).get("effects", {})
	var touched: Dictionary = {}
	for key: String in effects:
		for stat: String in ["hp", "speed"]:
			var prefix: String = stat + "_mult_"
			if key.begins_with(prefix) and key.trim_prefix(prefix).is_valid_int():
				touched[int(key.trim_prefix(prefix))] = true
	if touched.is_empty():
		return
	for unit: Variant in main._player_units[player_id]:
		if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD or not touched.has(unit.unit_type):
			continue
		var stats: Dictionary = UnitData.get_unit_stats(unit.unit_type, player_id)
		ResearchEffects.upgrade_unit_tier(unit)  # Re-reads HP, keeping the ratio.
		if unit.unit_type != UnitData.UnitType.VILLAGER:
			unit.speed = float(stats.get("speed", unit.speed))


# --- Presentation ------------------------------------------------------------

static func network_rest(unit: UnitBase) -> Variant:
	## Server, for the owner only: the Charge clock while it runs, else null.
	return snappedf(unit._ability_timer, 0.1) if unit._ability_kind == Kind.CHARGE and unit._ability_timer != 0.0 else null


static func set_replica_ready(unit: UnitBase, ready: bool, rest: Variant = null) -> void:
	## Client: the authoritative flag for a visible unit actor, and the Charge
	## clock of one of its own.
	unit._ability_timer = float(rest) if typeof(rest) in [TYPE_INT, TYPE_FLOAT] else 0.0
	if unit._ability_ready == ready:
		return
	unit._ability_ready = ready
	refresh_overlay(unit, true)


static func refresh_overlay(unit: UnitBase, animated: bool = false) -> void:
	if NetworkSession.server_mode or not is_instance_valid(unit) or not unit.is_inside_tree():
		return
	var overlay: Overlay = unit.get_meta(OVERLAY_NAME) as Overlay if unit.has_meta(OVERLAY_NAME) else null
	if not is_instance_valid(overlay):
		overlay = null
	if not unit._ability_ready or unit._ability_kind == Kind.NONE:
		if overlay != null:
			overlay.disappear()
		return
	if overlay == null:
		overlay = _create_overlay(unit)
		if overlay == null:
			return
	overlay.appear(animated)


static func _create_overlay(unit: UnitBase) -> Overlay:
	var path: String = str(OVERLAY_TEXTURES.get(unit._ability_kind, ""))
	var sprite: Sprite2D = unit._sprite
	if path.is_empty() or not ResourceLoader.exists(path) or sprite == null:
		return null
	var overlay := Overlay.new()
	overlay.name = OVERLAY_NAME
	overlay.texture = load(path)
	overlay.centered = false
	overlay.process_mode = Node.PROCESS_MODE_PAUSABLE
	var size: Vector2 = overlay.texture.get_size()
	var top: float = unit.get_health_bar_y() + 6.0  # Top of the painted figure, unit space.
	if unit._ability_kind == Kind.EMPLACE:
		# Planted in the ground in front of the boots: stays put while the
		# archer's puppet sways, and never mirrors.
		overlay.offset = Vector2(-size.x * 0.5, -size.y)
		overlay.rest_scale = Vector2(0.4, 0.4) * UnitData.WORLD_VISUAL_SCALE
		overlay.anchor = Vector2(0.0, 6.0)
		unit.add_child(overlay)
	else:
		# Carried: a child of the painted sprite, so it hops, leans and
		# squashes with the rider. Sprite-local = unit space / sprite scale.
		var rest: Vector2 = unit._sprite_rest_scale
		overlay.host_sprite = sprite
		overlay.mirrors = true
		var size_factor: float = 0.34 if unit._ability_kind == Kind.CHARGE else 0.3
		overlay.rest_scale = Vector2(size_factor, size_factor) * UnitData.WORLD_VISUAL_SCALE / rest
		if unit._ability_kind == Kind.CHARGE:
			# Pole foot at the rider's back; the pennon flies behind the lance.
			overlay.offset = Vector2(-size.x + 5.0, -size.y)
			overlay.anchor = Vector2(-4.0, top + 12.0) / rest
			overlay.flutter = 0.10
		else:
			# Loot sack slung behind the saddle.
			overlay.offset = Vector2(-size.x * 0.5, -size.y)
			overlay.anchor = Vector2(-14.0, top * 0.45) / rest
		sprite.add_child(overlay)
	unit.set_meta(OVERLAY_NAME, overlay)
	return overlay


static func refresh_all(main: Node) -> void:
	for player_units: Variant in main._player_units:
		for unit: Variant in player_units:
			if is_instance_valid(unit) and unit._ability_kind != Kind.NONE:
				refresh_overlay(unit)


# --- Save seam ---------------------------------------------------------------

static func _capture(_codec: RefCounted) -> Dictionary:
	return {"version": 1}


static func _restore(_saved: Dictionary, _codec: RefCounted) -> void:
	pass


static func _finalize_restore(_saved: Dictionary, _codec: RefCounted, main: Node) -> void:
	refresh_all(main)
