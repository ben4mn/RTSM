class_name BuildingFire
extends Node
## A finished building below a third of its health is on fire: it loses health
## by itself until it falls or somebody repairs it. Soldiers can set fire and
## ride on, and the last third of a siege takes care of itself. Two villagers
## nearby put it out unasked once no enemy soldier is near. The same for both
## sides. The authority burns; a client only tells its player.

const BURNS_BELOW: float = 1.0 / 3.0
## Of its full health, each second: the last third lasts 17 seconds.
const LOSS_PER_SECOND: float = 0.02
const TICK_SECONDS: float = 0.5
const CREW: int = 2
const CREW_TILES: float = 14.0
## No villager walks to a fire with an enemy soldier this near.
const ENEMY_TILES: float = 9.0

var main: Node
var _tick: float = 0.0
## Fires somebody was sent to, and fires the player was told of: building ids.
## One call for each fire, so that a player can take the men away again.
var _called: Dictionary[int, bool] = {}
var _told: Dictionary[int, bool] = {}


static func install(for_main: Node) -> void:
	var fire := BuildingFire.new()
	fire.name = "BuildingFire"
	fire.main = for_main
	for_main.add_child(fire)


static func is_burning(building: BuildingBase) -> bool:
	return building.state == BuildingBase.State.ACTIVE and building.hp > 0 and building.hp < building.max_hp * (FallingTown.BURNS_BELOW if FallingTown.is_falling(building) else BURNS_BELOW)


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_tick += delta
	while _tick >= TICK_SECONDS:
		_tick -= TICK_SECONDS
		for roster: Array in main._player_buildings:
			for entry: Variant in roster.duplicate():
				if is_instance_valid(entry) and entry is BuildingBase:
					_look_after(entry)


func _look_after(building: BuildingBase) -> void:
	var id: int = building.get_instance_id()
	if not is_burning(building):
		_called.erase(id)
		_told.erase(id)
		return
	var falls: bool = FallingTown.is_falling(building)
	if not falls and Garrison.is_being_repaired(building):
		return
	var safe: bool = not Garrison._armed_enemy_near(building, ENEMY_TILES)
	if not NetworkSession.is_client():
		if safe and not falls and not _called.has(id) and _send_crew(building):
			_called[id] = true
		building.burn(maxi(1, roundi(building.max_hp * (FallingTown.BURN_PER_SECOND if falls else LOSS_PER_SECOND) * TICK_SECONDS)))
		if building.state == BuildingBase.State.DESTROYED:
			RaidLoot.building_burned(building)
	if safe and building.player_owner == 0 and not NetworkSession.server_mode and not _called.has(id) and not _told.has(id) and Garrison.needs_repair(building):
		_told[id] = true
		main.hud.show_notification("%s on fire. Send villagers." % building.building_name, Color(1.0, 0.55, 0.3), 6.0, main._on_minimap_clicked.bind(building.global_position))


## True once somebody is on the way. They go back to their work afterwards.
func _send_crew(building: BuildingBase) -> bool:
	if not Garrison.needs_repair(building):
		return false
	var near: Array[Villager] = []
	for entry: Variant in main._player_units[building.player_owner]:
		if not is_instance_valid(entry) or not entry is Villager or Garrison.tile_distance(building, (entry as Villager).global_position) > CREW_TILES:
			continue
		var villager := entry as Villager
		if villager.current_state == UnitBase.State.BUILDING and villager.build_target == building:
			return true
		if villager.current_state in [UnitBase.State.IDLE, UnitBase.State.GATHERING]:
			near.append(villager)
	near.sort_custom(func(a: Villager, b: Villager) -> bool:
		return a.global_position.distance_squared_to(building.global_position) < b.global_position.distance_squared_to(building.global_position))
	return Garrison.order_repair(near.slice(0, CREW), building) > 0
