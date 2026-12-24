extends RefCounted
## The end of a war that is already won: the beaten rival throws in everything
## it has once, then raises a white flag. Both only once it is hit where it
## hurts: in its town, or at the Sacred Site. The flag is only an offer. The war
## goes on until the player accepts it, or until the rival has an army again.
## Once the Sacred clock is open the charge goes there unless its town is under
## attack, and it comes earlier, while the rival is only behind: holding the site
## is its way back into the match. Easy raises the flag without a charge.

enum Phase { FIGHTING, CHARGE, FLAG }

## The war is decided when the player's army stays this much bigger for this
## long. In 120 recorded matches nobody came back from there.
const OUTNUMBERED_RATIO: float = 2.5
const OUTNUMBERED_BY: int = 8
const OUTNUMBERED_SECONDS: float = 25.0
const PLAYER_KILLS: int = 10
## Nobody gives up earlier: a rush that failed is not yet a lost war, and the
## Mason has few soldiers until then because it builds. By now the Sacred clock
## is about to open, and the last charge can go there.
const EARLIEST_SECONDS: float = SkirmishData.SACRED_VICTORY_WAKE_SECONDS - OPENS_SOON
## A rival without any soldier needs fewer lost fights.
const NONE_SECONDS: float = 20.0
const NONE_KILLS: int = 5
## The flag comes down when the player no longer has this much more.
const RECOVERED_RATIO: float = 1.5
const FEW_FIGHTERS: int = 2
## Hit where it hurts: so many of the player's soldiers stand this near to his
## Town Center, or it has lost this much of its health, or the clock of the
## Sacred Site runs for the player.
const TOWN_SOLDIERS: int = 3
const TOWN_RADIUS: float = 560.0
const TOWN_HP_SHARE: float = 0.5
const CHARGE_SECONDS: float = 40.0
## Behind, but not beaten: after lost fights, and only with the clock open or
## about to open, everything marches to the Sacred Site.
const BEHIND_RATIO: float = 1.6
const BEHIND_BY: int = 5
const BEHIND_SECONDS: float = 15.0
const OPENS_SOON: float = 30.0
## They have this long to take the site. While it is theirs they stay.
const MARCH_SECONDS: float = 100.0
const RING: float = 100.0
## Three stragglers are no charge. Then the flag goes up at once.
const CHARGE_SOLDIERS: int = 4
## Villagers join the charge when the player's soldiers are this near, and
## this many stay at work: the war may go on.
const VILLAGER_CHARGE_RADIUS: float = 700.0
const VILLAGERS_KEPT: int = 4
const DANGER_RADIUS: float = 480.0
const DANGER_HP_SHARE: float = 0.5

var ai: AIController
## The match, for the player's army and kills. Nothing happens without it.
var main: Node = null
var phase: Phase = Phase.FIGHTING
var outnumbered_since: float = INF
var none_since: float = INF
var behind_since: float = INF
var charge_until: float = 0.0
var charging: Array = []
## There is only one last charge in a match.
var charged: bool = false
## The charge goes to the Sacred Site.
var to_site: bool = false


func _init(controller: AIController) -> void:
	ai = controller


## Once per decision. True while the last charge has every soldier.
func tick() -> bool:
	if main == null:
		return false
	if phase == Phase.FLAG:
		if _has_recovered():
			phase = Phase.FIGHTING
			outnumbered_since = INF
			none_since = INF
		return false
	if phase == Phase.CHARGE:
		return _tick_charge()
	var beaten: bool = _is_beaten()
	if not charged and _is_behind() and _is_site_worth_all() and ai._get_fighting_units().size() >= CHARGE_SOLDIERS:
		return _charge(true)
	if not beaten or not _is_struck() or not may_surrender():
		return false
	if charged or ai.difficulty == AIController.Difficulty.EASY:
		phase = Phase.FLAG
		return false
	return _charge(_is_site_open() and not _is_town_attacked())


## The offer stands now. It is taken back while the player is in danger, and
## when the rival is no longer beaten.
func is_offered() -> bool:
	return phase == Phase.FLAG and not _has_recovered() and may_surrender()


## A soldier or two is no army, unless the player has even fewer. The player's
## own losses alone do not take the offer away.
func _has_recovered() -> bool:
	var own: int = ai._get_fighting_units().size()
	return _player_fighters().size() < own * (RECOVERED_RATIO if own > FEW_FIGHTERS else 1.0)


func _is_beaten() -> bool:
	var now: float = ai._game_time
	var own: int = ai._get_fighting_units().size()
	var theirs: int = _player_fighters().size()
	var outnumbered: bool = theirs - own >= OUTNUMBERED_BY
	none_since = minf(none_since, now) if own == 0 and outnumbered else INF
	outnumbered_since = minf(outnumbered_since, now) if outnumbered and theirs >= own * OUTNUMBERED_RATIO else INF
	if now < EARLIEST_SECONDS:
		return false
	var kills: int = int(main._stats[ai.enemy_id].units_killed)
	return (now - none_since >= NONE_SECONDS and kills >= NONE_KILLS) or (now - outnumbered_since >= OUTNUMBERED_SECONDS and kills >= PLAYER_KILLS)


func _is_struck() -> bool:
	var site: Node2D = ai._get_sacred_site()
	if site != null and int(site.owning_player) == ai.enemy_id and site.victory_wake_remaining() <= 0.0:
		return true
	var towns: Array = ai._get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER).filter(func(town: BuildingBase) -> bool: return town.state == BuildingBase.State.ACTIVE)
	return towns.is_empty() or towns.any(func(town: BuildingBase) -> bool:
		return town.hp < town.max_hp * TOWN_HP_SHARE or _player_fighters().filter(func(unit: UnitBase) -> bool:
			return unit.global_position.distance_to(town.global_position) <= TOWN_RADIUS).size() >= TOWN_SOLDIERS)


func _is_behind() -> bool:
	var own: int = ai._get_fighting_units().size()
	var theirs: int = _player_fighters().size()
	var behind: bool = theirs - own >= BEHIND_BY and theirs >= own * BEHIND_RATIO
	behind_since = minf(behind_since, ai._game_time) if behind else INF
	return ai.difficulty != AIController.Difficulty.EASY and ai._game_time - behind_since >= BEHIND_SECONDS and int(main._stats[ai.enemy_id].units_killed) >= PLAYER_KILLS


func _is_site_open() -> bool:
	var site: Node2D = ai._get_sacred_site()
	return site != null and site.victory_wake_remaining() <= OPENS_SOON


## The site is free, or the player's hold is half over. Before that the rival
## gathers strength at home.
func _is_site_worth_all() -> bool:
	var site: Node2D = ai._get_sacred_site()
	return _is_site_open() and (int(site.owning_player) != ai.enemy_id or site.victory_timer >= site.victory_hold_time * 0.5)


func _is_town_attacked() -> bool:
	return ai._get_visible_enemies().any(func(foe: UnitBase) -> bool:
		return foe.damage > 0.0 and foe.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT] and foe.global_position.distance_to(ai._base_position) <= VILLAGER_CHARGE_RADIUS)


func _player_fighters() -> Array:
	return main._player_units[ai.enemy_id].filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD and (unit as UnitBase).damage > 0.0 and (unit as UnitBase).unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT])


## Never while its Sacred countdown can still win, or while the player's own
## Town Center could fall.
func may_surrender() -> bool:
	var site: Node2D = ai._get_sacred_site()
	if site != null and int(site.get("owning_player")) == ai.player_id:
		return false
	return not _player_in_danger()


func _player_in_danger() -> bool:
	var stands: bool = false
	for building: Variant in main._player_buildings[ai.enemy_id]:
		if not is_instance_valid(building) or building.building_type != BuildingData.BuildingType.TOWN_CENTER or building.state != BuildingBase.State.ACTIVE:
			continue
		stands = true
		var near := func(unit: UnitBase) -> bool: return unit.global_position.distance_to(building.global_position) <= DANGER_RADIUS
		var attackers: Array = ai._get_fighting_units().filter(near)
		if not attackers.is_empty() and (building.hp < building.max_hp * DANGER_HP_SHARE or ai._evaluate_units_strength(attackers) > ai._evaluate_units_strength(_player_fighters().filter(near))):
			return true
	return not stands


func _charge(at_site: bool) -> bool:
	to_site = at_site
	var goal: Vector2 = _charge_goal()
	charging = ai._get_fighting_units()
	if charging.size() < CHARGE_SOLDIERS:
		charging.clear()
		phase = Phase.FLAG
		return false
	var hands: Array = ai._get_villagers()
	hands.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(goal) < b.global_position.distance_squared_to(goal))
	if not to_site:
		charging.append_array(hands.slice(0, maxi(0, hands.size() - VILLAGERS_KEPT)).filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(goal) <= VILLAGER_CHARGE_RADIUS))
	ai._clear_attack_wave()
	ai._release_objective_units()
	ai._raid_units.clear()
	ai._shrine.units.clear()
	ai._healing_ids.clear()
	ai._raid_answer.militia.clear()
	phase = Phase.CHARGE
	charged = true
	charge_until = ai._game_time + (MARCH_SECONDS if to_site else CHARGE_SECONDS)
	_send(charging, goal)
	ai.ai_last_charge.emit()
	return true


func _tick_charge() -> bool:
	charging = charging.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD)
	if charging.is_empty() or _is_charge_over():
		for unit: UnitBase in charging:
			if unit is Villager:
				unit.command_stop()  # Back to work.
		charging.clear()
		# After the march the war may be open again. After a charge at home the
		# player may have fled, and then the flag waits for him.
		phase = Phase.FLAG if not to_site and _is_struck() else Phase.FIGHTING
		return false
	# Whoever finished training meanwhile joins, and nobody stands around.
	for unit: UnitBase in ai._get_fighting_units():
		if unit not in charging:
			charging.append(unit)
	# Nobody walks home to heal either.
	var goal: Vector2 = _charge_goal()
	_send(charging.filter(func(unit: UnitBase) -> bool: return (not to_site or unit.global_position.distance_to(goal) > RING) and unit.current_state not in [UnitBase.State.MOVING, UnitBase.State.ATTACKING] or ai._healing_ids.has(unit.get_instance_id())), goal)
	ai._healing_ids.clear()
	ai._last_strategy_decision = "last_charge"
	return true


func _is_charge_over() -> bool:
	if not to_site:
		return ai._game_time >= charge_until
	if ai._get_fighting_units().size() >= _player_fighters().size():
		return true
	# Fresh men who trickle in one by one do not keep a broken march alive.
	return (ai._game_time >= charge_until or charging.size() < CHARGE_SOLDIERS) and int(ai._get_sacred_site().owning_player) != ai.player_id


func _send(units: Array, goal: Vector2) -> void:
	var foes: Array = ai._get_visible_enemies()
	for unit: UnitBase in units:
		if unit is Villager:
			var nearest: UnitBase = null
			for foe: UnitBase in foes:
				if nearest == null or foe.global_position.distance_squared_to(unit.global_position) < nearest.global_position.distance_squared_to(unit.global_position):
					nearest = foe
			if nearest != null:
				unit.command_attack(nearest)
		else:
			unit.command_attack_move(goal)


## The Sacred Site, or the player's soldiers in sight nearest to its town, else
## its usual target.
func _charge_goal() -> Vector2:
	if to_site:
		return ai._get_sacred_site().global_position
	var best: Vector2 = Vector2(-1, -1)
	for foe: UnitBase in ai._get_visible_enemies():
		if foe.unit_type != UnitData.UnitType.VILLAGER and (best == Vector2(-1, -1) or foe.global_position.distance_to(ai._base_position) < best.distance_to(ai._base_position)):
			best = foe.global_position
	return best if best != Vector2(-1, -1) else ai._find_enemy_target()


func capture() -> Dictionary:
	return {"phase": phase, "outnumbered_since": outnumbered_since, "none_since": none_since, "charge_until": charge_until, "charged": charged, "to_site": to_site, "charging": charging.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))}


func restore(saved: Dictionary) -> void:
	phase = int(saved.get("phase", Phase.FIGHTING)) as Phase
	outnumbered_since = float(saved.get("outnumbered_since", INF))
	none_since = float(saved.get("none_since", INF))
	charge_until = float(saved.get("charge_until", 0.0))
	charged = bool(saved.get("charged", phase != Phase.FIGHTING))
	to_site = bool(saved.get("to_site", false))
	charging = (saved.get("charging", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
