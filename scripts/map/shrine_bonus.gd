class_name ShrineBonus
extends RefCounted
## The first side to take each flank shrine is paid once per match. The mark is
## `first_taken` on the shrine: saved in `ext`, and sent to clients so that they
## can announce it. Only the authority pays.

const WOOD: int = 100
const SECTION: String = "shrine_bonus"


static func install(main: Node) -> void:
	main.ext.register_save(SECTION, _capture.bind(main), _restore.bind(main))
	main.ext.register_snapshot(SECTION, func(_slot: int) -> Variant: return _taken(main), _apply_snapshot.bind(main))


static func on_captured(player_id: int, shrine: Node2D, main: Node) -> void:
	var first: bool = not shrine.first_taken
	if first:
		shrine.first_taken = true
		ResourceManager.add_resource(player_id, "wood", WOOD)
	_announce(player_id, shrine, main, first)


static func _announce(player_id: int, shrine: Node2D, main: Node, first: bool) -> void:
	if first and player_id == 0:
		AudioManager.play_ui("coins")
	if player_id == 0:
		var gold: int = roundi(float(shrine.gold_per_second))
		main.hud.show_notification("First to this shrine · +%d wood, +%d gold/s" % [WOOD, gold] if first else "Shrine taken · +%d gold/s" % gold, Color(0.9, 0.8, 0.2))
	else:
		main.hud.show_notification("Rival took a shrine first · tap to view" if first else "Rival took a shrine · tap to view", Color(1.0, 0.4, 0.2), 6.0, main._on_minimap_clicked.bind(shrine.global_position))


static func _taken(main: Node) -> Array:
	return main.game_map.shrines.map(func(shrine: Node2D) -> bool: return shrine.first_taken)


static func _capture(_codec: RefCounted, main: Node) -> Dictionary:
	return {"taken": _taken(main)}


static func _restore(saved: Dictionary, _codec: RefCounted, main: Node) -> void:
	_mark(saved.get("taken"), main)


## Client: the shrine's owner is already up to date. The first snapshot of a
## match (or of a page that rejoined one) only fills in the marks.
static func _apply_snapshot(data: Variant, main: Node) -> void:
	var known: bool = main.has_meta(SECTION)
	main.set_meta(SECTION, true)
	for shrine: Node2D in _mark(data, main):
		if known and shrine.owning_player in [0, 1]:
			_announce(shrine.owning_player, shrine, main, true)


static func _mark(taken: Variant, main: Node) -> Array[Node2D]:
	var fresh: Array[Node2D] = []
	if not taken is Array:
		return fresh
	for index: int in mini(taken.size(), main.game_map.shrines.size()):
		var shrine: Node2D = main.game_map.shrines[index]
		if typeof(taken[index]) == TYPE_BOOL and taken[index] and not shrine.first_taken:
			shrine.first_taken = true
			fresh.append(shrine)
	return fresh
