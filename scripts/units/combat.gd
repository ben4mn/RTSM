class_name Combat
extends RefCounted
## Canonical damage calculation and combat resolution.
##
## Contract:
## - Unit `damage` and `armor` fields are base stats. Player upgrades are read
##   dynamically here, so existing and newly trained units receive them once.
## - Every function named `calculate_*_damage` returns final HP loss after all
##   relevant multipliers and armor. `take_damage()` never mitigates it again.
## - Buildings currently have no armor. Towers use their data-defined attack,
##   do not inherit unit weapon upgrades, and subtract a unit's effective armor.

# Counter bonus table: attacker_type -> target_type -> bonus multiplier
# Warriors +100% vs Horsemen
# Archers +100% vs Warriors
# Horsemen +50% vs Archers
# Siege x3 vs Buildings (handled via bonus_vs_buildings stat)
const COUNTER_BONUSES: Dictionary = UnitData.COUNTER_BONUSES


class CommittedMeleeHit extends Node:
	var attacker_ref: WeakRef
	var defender_ref: WeakRef
	var final_damage: float = 0.0
	var counter_bonus: float = 1.0
	var charged: bool = false
	var finished: bool = false

	func _ready() -> void:
		# All units release their attacks before coincident hits resolve. A
		# committed blow still lands if its attacker dies in that same frame.
		call_deferred("advance_committed_hit")

	func advance_committed_hit() -> void:
		if finished:
			return
		finished = true
		Combat.resolve_unit_hit(attacker_ref.get_ref() as UnitBase, defender_ref.get_ref() as UnitBase, final_damage, counter_bonus, charged)
		queue_free()


class RangedProjectile extends Node2D:
	var attacker_ref: WeakRef
	var defender_ref: WeakRef
	var visibility_map_ref: WeakRef
	var final_damage: float = 0.0
	var counter_bonus: float = 1.0
	var start_position: Vector2
	var elapsed: float = 0.0
	var flight_seconds: float = 0.2
	var finished: bool = false
	var stone: bool = false
	## What this shot still promises on the target's `_pledged_damage`.
	var pledged: float = 0.0
	var _heading: Vector2 = Vector2.RIGHT
	# Presentation only: the node travels the straight sight line (fog checks
	# use it); the drawn shaft rides a visible arc above that line.
	var _arc: float = 12.0
	var _lift: float = 0.0
	var _phase: float = 0.0
	var _aim: Vector2 = Vector2.ZERO

	func _process(delta: float) -> void:
		advance_projectile(delta)

	func advance_projectile(delta: float) -> void:
		if finished:
			return
		var defender: UnitBase = defender_ref.get_ref() as UnitBase
		if not is_instance_valid(defender) or defender.current_state == UnitBase.State.DEAD:
			finished = true
			if visible and _aim != Vector2.ZERO and not stone:
				BattleFX.stray_arrow(start_position, _aim, _phase, flight_seconds)
			queue_free()
			return
		elapsed += delta
		var phase: float = minf(1.0, elapsed / flight_seconds)
		# Aim at where the target is drawn (eased between simulation steps).
		_aim = defender.get_visual_position() + Vector2(0.0, -16.0 * UnitData.WORLD_VISUAL_SCALE)
		if _phase <= 0.0:
			var distance: float = start_position.distance_to(_aim)
			_arc = clampf(distance * 0.34, 26.0, 78.0) if stone else BattleFX.arrow_arc(distance)
		_phase = phase
		global_position = start_position.lerp(_aim, phase)
		_lift = sin(phase * PI) * _arc
		_heading = BattleFX.shot_heading(start_position, _aim, _arc, phase)
		# A shot already released remains valid, but its rendering must not
		# reveal a target that subsequently enters unexplored fog.
		var visibility_map: Node2D = visibility_map_ref.get_ref() as Node2D if visibility_map_ref != null else null
		if is_instance_valid(visibility_map) and visibility_map.has_method("is_entity_visible_to_player"):
			visible = bool(visibility_map.call("is_entity_visible_to_player", self, 0))
		else:
			visible = defender.visible
		queue_redraw()
		if phase >= 1.0:
			finished = true
			defender.pledge_damage(-pledged)
			var attacker: UnitBase = attacker_ref.get_ref() as UnitBase
			if visible:
				BattleFX.arrow_arrived(defender, _heading, stone)
			Combat.resolve_unit_hit(attacker, defender, final_damage, counter_bonus)
			queue_free()

	func _draw() -> void:
		var point := Vector2(0.0, -_lift)
		BattleFX.draw_shadow(self, Vector2(0.0, 16.0 * UnitData.WORLD_VISUAL_SCALE * (1.0 - _phase * 0.4)), 5.0 if stone else 3.0, 0.14)
		if stone:
			BattleFX.draw_stone(self, point, elapsed * 9.0)
		else:
			BattleFX.draw_arrow(self, point, _heading, minf(1.0, _phase * 4.0))


static func get_counter_bonus(attacker_type: int, defender_type: int) -> float:
	if COUNTER_BONUSES.has(attacker_type):
		var bonuses: Dictionary = COUNTER_BONUSES[attacker_type]
		if bonuses.has(defender_type):
			return bonuses[defender_type]
	return 1.0


static func get_effective_attack(unit: UnitBase) -> float:
	# A weapon upgrade cannot arm a zero-damage reconnaissance unit.
	if unit.damage <= 0.0:
		return 0.0
	var result: float = unit.damage
	var gm: Node = unit.get_node_or_null("/root/GameManager")
	if gm != null:
		result += float(gm.get_attack_bonus(unit.player_owner))
	return result


static func get_effective_unit_type_stats(unit_type: int, player_id: int) -> Dictionary:
	## Preview the HP, attack and armor a newly recruited unit will receive.
	## Base data stays immutable; age unlocks do not scale these values.
	var stats: Dictionary = UnitData.get_unit_stats(unit_type, player_id)
	if stats.is_empty():
		return stats
	var scene_tree: SceneTree = Engine.get_main_loop() as SceneTree
	var gm: Node = scene_tree.root.get_node_or_null("GameManager") if scene_tree != null else null
	if gm == null:
		return stats
	if float(stats.get("damage", 0.0)) > 0.0:
		stats["damage"] = float(stats["damage"]) + float(gm.get_attack_bonus(player_id))
	stats["armor"] = float(stats.get("armor", 0.0)) + float(gm.get_armor_bonus(player_id))
	if unit_type == UnitData.UnitType.VILLAGER:
		stats["hp"] = int(stats["hp"]) + int(gm.get_villager_hp_bonus(player_id))
	return stats


static func get_effective_armor(unit: UnitBase) -> float:
	var result: float = unit.armor
	var gm: Node = unit.get_node_or_null("/root/GameManager")
	if gm != null:
		result += float(gm.get_armor_bonus(unit.player_owner))
	return result


static func calculate_unit_damage(attacker: UnitBase, defender: UnitBase) -> float:
	var counter_multiplier: float = get_counter_bonus(attacker.unit_type, defender.unit_type)
	return maxf(
		1.0,
		get_effective_attack(attacker) * counter_multiplier - get_effective_armor(defender)
	)


static func calculate_damage(attacker: UnitBase, defender: UnitBase) -> float:
	## Compatibility alias for callers that predate the explicit target name.
	return calculate_unit_damage(attacker, defender)


static func get_building_damage_multiplier(attacker: UnitBase) -> float:
	var stats: Dictionary = UnitData.get_unit_stats(attacker.unit_type, attacker.player_owner)
	return float(stats.get("bonus_vs_buildings", 1.0))


static func calculate_building_damage(attacker: UnitBase) -> int:
	var raw_damage: float = get_effective_attack(attacker) * get_building_damage_multiplier(attacker)
	return maxi(1, roundi(raw_damage))


static func calculate_tower_damage(attacker: BuildingBase, defender: UnitBase) -> float:
	## Tower damage follows the same post-mitigation contract as unit damage,
	## but tower weapons do not receive the player unit-attack upgrade.
	return maxf(1.0, float(attacker.tower_attack_damage) - get_effective_armor(defender))


static func calculate_tower_building_damage(attacker: BuildingBase) -> int:
	## Buildings have no armor in the current ruleset.
	return maxi(1, attacker.tower_attack_damage)


static func deal_damage(attacker: UnitBase, defender: UnitBase) -> void:
	var final_damage: float = calculate_unit_damage(attacker, defender)
	resolve_unit_hit(attacker, defender, final_damage, get_counter_bonus(attacker.unit_type, defender.unit_type))


static func queue_melee_attack(attacker: UnitBase, defender: UnitBase) -> void:
	var hit := CommittedMeleeHit.new()
	hit.attacker_ref = weakref(attacker)
	hit.defender_ref = weakref(defender)
	hit.final_damage = calculate_unit_damage(attacker, defender)
	hit.counter_bonus = get_counter_bonus(attacker.unit_type, defender.unit_type)
	# Round 2 C: a rested Chevalier's Charge rides on this blow.
	var ability_bonus: float = UnitAbilities.melee_bonus_damage(attacker)
	hit.final_damage += ability_bonus
	hit.charged = ability_bonus > 0.0
	attacker.get_parent().add_child(hit)


static func launch_ranged_attack(attacker: UnitBase, defender: UnitBase) -> void:
	## Calculate at release; apply HP loss only when the visible arrow arrives.
	var projectile := RangedProjectile.new()
	projectile.attacker_ref = weakref(attacker)
	projectile.defender_ref = weakref(defender)
	var visibility_map: Node2D = attacker.call("_get_navigation_map") as Node2D
	if visibility_map != null:
		projectile.visibility_map_ref = weakref(visibility_map)
	projectile.final_damage = calculate_unit_damage(attacker, defender)
	projectile.pledged = projectile.final_damage
	defender.pledge_damage(projectile.pledged)
	projectile.counter_bonus = get_counter_bonus(attacker.unit_type, defender.unit_type)
	projectile.start_position = attacker.get_projectile_origin(defender.global_position)
	projectile.stone = attacker.unit_type == UnitData.UnitType.SIEGE
	var projectile_speed: float = float(UnitData.UNITS[attacker.unit_type].get("projectile_speed", 300.0))
	projectile.flight_seconds = clampf(attacker.global_position.distance_to(defender.global_position) / projectile_speed, 0.10, 0.40)
	projectile.z_index = 80
	attacker.get_parent().add_child(projectile)
	projectile.global_position = projectile.start_position
	projectile.visible = attacker.visible


static func resolve_unit_hit(attacker: UnitBase, defender: UnitBase, final_damage: float, counter_bonus: float, charged: bool = false) -> void:
	if not is_instance_valid(defender) or defender.current_state == UnitBase.State.DEAD:
		return
	var was_alive: bool = defender.hp > 0.0
	var previous_hp: float = defender.hp
	if is_instance_valid(attacker):
		# Presentation only: a flinch (or a fall) goes away from the blow.
		defender.present_recoil((defender.global_position - attacker.global_position).normalized())
	defender.take_damage(final_damage)
	if is_instance_valid(attacker):
		attacker.attack_landed.emit(attacker, defender, maxf(0.0, previous_hp - maxf(0.0, defender.hp)), counter_bonus)

	# A unit may have entered a shelter since release. It stays alive off-tree.
	var tree: SceneTree = defender.get_tree() if defender.is_inside_tree() else null
	if BattleFX.get_fx() != null:
		# Weapon-class impact, flinch direction and the counter-bonus figure.
		if defender.visible:
			BattleFX.unit_struck(attacker, defender, counter_bonus)
	elif tree and tree.current_scene and defender.visible:
		VFX.hit_burst(tree, defender.global_position + Vector2(0.0, -14.0))
		# Show counter bonus text when type advantage applies
		if counter_bonus > 1.0 and (defender.is_selected or (is_instance_valid(attacker) and attacker.is_selected)):
			VFX.counter_bonus_float(tree, defender.global_position, "×%.1f" % counter_bonus)

	# Track kill
	if is_instance_valid(attacker) and was_alive and defender.hp <= 0.0:
		attacker.kills += 1
	# Round 2 C: Charge impact and Pillage payout.
	UnitAbilities.on_unit_hit(attacker, defender, charged, was_alive and defender.hp <= 0.0)

	# UnitBase owns intent priority, including passive movement, explicit
	# building attacks, stand ground and resuming attack-move after retaliation.
	if (
		is_instance_valid(attacker)
		and attacker.current_state != UnitBase.State.DEAD
		and defender.current_state != UnitBase.State.DEAD
	):
		defender.respond_to_attacker(attacker)


static func deal_damage_to_building(attacker: UnitBase, defender: BuildingBase) -> void:
	# Round 2 C: a spent Charge adds damage; an Outrider's hit pillages gold.
	defender.take_damage(calculate_building_damage(attacker) + UnitAbilities.on_building_hit(attacker, defender))


static func deal_tower_damage(attacker: BuildingBase, defender: UnitBase) -> void:
	defender.take_damage(calculate_tower_damage(attacker, defender))


static func deal_tower_damage_to_building(attacker: BuildingBase, defender: BuildingBase) -> void:
	defender.take_damage(calculate_tower_building_damage(attacker))
