extends RefCounted
## The end of a war that is already won: the beaten rival throws in everything
## it has once, villagers too, and raises a white flag when that charge is
## broken. Both only once it is hit where it hurts: in its town, or at the Sacred
## Site. The flag is only an offer. The war goes on until the player accepts it,
## or until the rival has an army again. From the broken charge on its town
## falls fast (falling_town.gd).
## Once the Sacred clock is open the charge goes there unless its town is under
## attack. Before that, while the rival is only behind, its soldiers march to the
## site once: holding it is its way back into the match.

enum Phase { FIGHTING, CHARGE, FLAG }

## The war is decided when the player's army stays this much bigger for this
## long. In 120 recorded matches nobody came back from there.
const OUTNUMBERED_RATIO: float = 2.5
const OUTNUMBERED_BY: int = 8
const OUTNUMBERED_SECONDS: float = 25.0
const PLAYER_KILLS: int = 10
## Nobody gives up earlier: one battle lost at three minutes is not yet a lost
## war. On Easy he has no way back, and nobody has to wait for him.
const EARLIEST_SECONDS: float = 270.0
const EARLIEST_EASY_SECONDS: float = 180.0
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
const RALLY_SECONDS: float = 45.0
const LATEST_RALLY_SECONDS: float = 480.0
const SITE_WINS_SECONDS: float = 45.0
const RALLY_HANDS: int = 6
const CHARGE_SECONDS: float = 60.0
## The charge is broken when no more than this share of it is left.
const BROKEN_SHARE: float = 0.25
## Villagers join until so many come, however few soldiers are left.
const MOB: Dictionary = {AIController.Difficulty.EASY: 6, AIController.Difficulty.MEDIUM: 10, AIController.Difficulty.HARD: 10}
## Behind, but not beaten: after lost fights, and only with the clock open or
## about to open, everything marches to the Sacred Site.
const BEHIND_RATIO: float = 1.6
const BEHIND_BY: int = 5
const BEHIND_SECONDS: float = 15.0
const OPENS_SOON: float = 30.0
## They have this long to take the site. While it is theirs they stay.
const MARCH_SECONDS: float = 100.0
const RING: float = 100.0
## Three stragglers are no march.
const MARCH_SOLDIERS: int = 4
## More villagers join when the player's soldiers are this near, but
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
var charge_size: int = 0
## There is only one last charge in a match, and one march to the site before it.
var charged: bool = false
var marched: bool = false
## Until then he gathers men for the first time he was beaten. 0: not yet beaten.
var rally_until: float = 0.0
## The charge goes to the Sacred Site.
var to_site: bool = false


func _init(controller: AIController) -> void:
	ai = controller
	FallingTown.reset()


## Once per decision. True while the charge or the march has every soldier.
func tick() -> bool:
	if main == null:
		return false
	var busy: bool = _advance()
	FallingTown.set_falling(ai.player_id, charged and phase != Phase.CHARGE and (phase == Phase.FLAG or ai._get_fighting_units().is_empty()))
	return busy


func _advance() -> bool:
	if phase == Phase.FLAG:
		if _has_recovered():
			phase = Phase.FIGHTING
			outnumbered_since = INF
			none_since = INF
		return false
	if phase == Phase.CHARGE:
		return _tick_charge()
	var beaten: bool = _is_beaten()
	# He gathers from the moment he is beaten, not only when the player comes.
	var rallies: bool = beaten and not charged and (_is_struck() or ai._game_time >= EARLIEST_SECONDS - RALLY_SECONDS) and may_surrender() and _rallies()
	if beaten and _is_struck() and may_surrender():
		if rallies:
			return false
		if ai._game_time < (EARLIEST_EASY_SECONDS if ai.difficulty == AIController.Difficulty.EASY else EARLIEST_SECONDS):
			return false
		if not charged:
			return _charge(_is_site_open() and not _is_town_attacked())
		phase = Phase.FLAG
		return false
	if not charged and not marched and _is_behind() and not _is_town_struck() and _is_site_worth_all() and ai._get_fighting_units().size() >= MARCH_SOLDIERS:
		marched = true
		return _charge(true, true)
	return false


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
	if outnumbered_since <= now and _is_town_half_down():
		outnumbered_since = -OUTNUMBERED_SECONDS  # No time to wait for a doubt.
	var kills: int = int(main._stats[ai.enemy_id].units_killed)
	return (now - none_since >= NONE_SECONDS and kills >= NONE_KILLS) or (now - outnumbered_since >= OUTNUMBERED_SECONDS and kills >= PLAYER_KILLS)


## Beaten for the first time he comes back once: for a while every resource goes
## to soldiers, who gather under the Town Center. The last charge waits for that,
## unless there is nothing left to gather with.
func _rallies() -> bool:
	if ai.difficulty == AIController.Difficulty.EASY:
		return false
	if rally_until == 0.0:
		rally_until = minf(ai._game_time + RALLY_SECONDS, maxf(ai._game_time, LATEST_RALLY_SECONDS))
		ai._momentum.rest(ai._evaluate_units_strength(_player_fighters()), rally_until - ai._game_time)
	return ai._game_time < rally_until and ai._get_villagers().size() >= RALLY_HANDS and not _is_town_half_down()


func _is_town_half_down() -> bool:
	return not ai._get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER).any(func(town: BuildingBase) -> bool: return town.state == BuildingBase.State.ACTIVE and town.hp >= town.max_hp * TOWN_HP_SHARE)


func _is_struck() -> bool:
	var site: Node2D = ai._get_sacred_site()
	if site != null and int(site.owning_player) == ai.enemy_id and site.victory_wake_remaining() <= 0.0:
		return true
	return _is_town_struck()


func _is_town_struck() -> bool:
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


## Never while its Sacred countdown can still win (it cannot once the Town
## Center is half down and much is left on the clock), or while the player's own
## Town Center could fall.
func may_surrender() -> bool:
	var site: Node2D = ai._get_sacred_site()
	if site != null and int(site.get("owning_player")) == ai.player_id:
		if not _is_town_half_down() or float(site.victory_hold_time) - float(site.victory_timer) <= SITE_WINS_SECONDS:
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


## `march`: only the soldiers go, and the last charge is still to come.
func _charge(at_site: bool, march: bool = false) -> bool:
	to_site = at_site
	ai._clear_attack_wave()
	ai._release_objective_units()
	ai._raid_units.clear()
	ai._shrine.units.clear()
	ai._healing_ids.clear()
	ai._raid_answer.militia.clear()
	if not march:
		charged = true
		# Nobody stays under the bell.
		for town: BuildingBase in ai._get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER) + ai._get_buildings_of_type(BuildingData.BuildingType.WATCH_TOWER):
			Garrison.release(town)
			Garrison.eject_all(town)
	charging = ai._get_fighting_units()
	if not march:
		charging.append_array(_hands(_charge_goal()))
	if charging.is_empty():
		phase = Phase.FLAG  # Nobody is left to charge.
		return false
	phase = Phase.CHARGE
	charge_size = charging.size()
	charge_until = ai._game_time + (MARCH_SECONDS if to_site else CHARGE_SECONDS)
	_send(charging, _charge_goal())
	ai.ai_last_charge.emit()
	return true


## The villagers who join.
func _hands(goal: Vector2) -> Array:
	var hands: Array = ai._get_villagers()
	hands.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(goal) < b.global_position.distance_squared_to(goal))
	var near: int = 0
	if not to_site and ai.difficulty != AIController.Difficulty.EASY:
		near = hands.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(goal) <= VILLAGER_CHARGE_RADIUS).size()
	var missing: int = int(MOB[ai.difficulty]) - ai._get_fighting_units().size()
	return hands.slice(0, maxi(mini(near, hands.size() - VILLAGERS_KEPT), maxi(0, missing)))


func _tick_charge() -> bool:
	charging = charging.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD)
	if charging.is_empty() or _is_charge_over():
		for unit: UnitBase in charging:
			if unit is Villager:
				unit.command_stop()  # Back to work.
		charging.clear()
		# The player may have fled, and then the flag waits for him.
		phase = Phase.FLAG if charged and _is_struck() and not _has_recovered() else Phase.FIGHTING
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
		return ai._game_time >= charge_until or charging.size() <= charge_size * BROKEN_SHARE
	# A march is no reason to let the town fall: they come back for it.
	if ai._get_fighting_units().size() >= _player_fighters().size() or (not charged and _is_town_struck()):
		return true
	# Fresh men who trickle in one by one do not keep a broken march alive.
	return (ai._game_time >= charge_until or charging.size() < MARCH_SOLDIERS) and int(ai._get_sacred_site().owning_player) != ai.player_id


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
	return {"phase": phase, "outnumbered_since": outnumbered_since, "none_since": none_since, "charge_until": charge_until, "charged": charged, "marched": marched, "rally_until": rally_until, "charge_size": charge_size, "to_site": to_site, "charging": charging.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))}


func restore(saved: Dictionary) -> void:
	phase = int(saved.get("phase", Phase.FIGHTING)) as Phase
	outnumbered_since = float(saved.get("outnumbered_since", INF))
	none_since = float(saved.get("none_since", INF))
	charge_until = float(saved.get("charge_until", 0.0))
	charged = bool(saved.get("charged", phase != Phase.FIGHTING))
	rally_until = float(saved.get("rally_until", 0.0))
	marched = bool(saved.get("marched", false))
	charge_size = int(saved.get("charge_size", 0))
	to_site = bool(saved.get("to_site", false))
	charging = (saved.get("charging", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
