class_name ShrineBonus
extends RefCounted
## A flank shrine fills up. When it is full, the side that holds it alone with
## a soldier is paid what it has least of, and it starts to fill again. How full it
## is (`fill` on the shrine, 0 to 1) is public: saved in `ext` and sent to
## clients. Only the authority fills and pays.

const GIFT: int = 100
const KINDS: Array[String] = ["food", "wood", "gold"]
## With the gold, both shrines are worth about four villagers.
const FILL_SECONDS: float = 90.0
const SECTION: String = "shrine_bonus"
const TAKEN := Color(0.9, 0.8, 0.2)
const LOST := Color(1.0, 0.4, 0.2)


static func install(main: Node) -> void:
	main.ext.register_save(SECTION, _capture.bind(main), _restore.bind(main))
	main.ext.register_snapshot(SECTION, _snapshot.bind(main), _apply_snapshot.bind(main))


static func watch(shrine: Node2D, main: Node) -> void:
	shrine.captured.connect(_on_captured.bind(shrine, main))
	shrine.filled.connect(_on_filled.bind(shrine, main))
	shrine.paid.connect(_on_paid.bind(shrine, main))


## Once per frame on the authority, after the shrine knows who holds it.
static func tick(shrine: Node2D, delta: float) -> void:
	var was_full: bool = shrine.fill >= 1.0
	shrine.fill = minf(1.0, shrine.fill + delta / FILL_SECONDS)
	if shrine.fill < 1.0:
		return
	if is_guarded(shrine):
		shrine.fill = 0.0
		shrine.payments += 1
		shrine.paid_kind = kind_for(shrine.owning_player)
		shrine.paid_player = shrine.owning_player
		ResourceManager.add_resource(shrine.owning_player, shrine.paid_kind, GIFT)
		shrine.paid.emit(shrine.owning_player)
	elif not was_full:
		shrine.filled.emit()


## What a shrine would pay this side now: the lowest of its stocks.
static func kind_for(player: int) -> String:
	var least: String = KINDS[0]
	for kind: String in KINDS:
		if ResourceManager.get_resource(player, kind) < ResourceManager.get_resource(player, least):
			least = kind
	return least


## Held by one side alone, with at least one soldier in the ring.
static func is_guarded(shrine: Node2D) -> bool:
	return shrine.state == shrine.SiteState.CAPTURED and shrine._armed_nearby_counts[shrine.owning_player] > 0 and shrine._census[1 - shrine.owning_player] == 0


static func seconds_until_full(shrine: Node2D) -> float:
	return (1.0 - shrine.fill) * FILL_SECONDS


# --- What the player hears. Player 0 is always the one at this screen. ---

static func _on_captured(player: int, shrine: Node2D, main: Node) -> void:
	# After a fight in the ring its holder takes it again, which is no news.
	if player == shrine.last_holder:
		return
	shrine.last_holder = player
	if player == 1:
		main.hud.show_notification("Rival took a shrine", LOST, 6.0, _look.bind(shrine, main))
	elif shrine.fill < 1.0 or not is_guarded(shrine):
		main.hud.show_notification("Shrine taken", TAKEN)


static func _on_filled(shrine: Node2D, main: Node) -> void:
	main.hud.show_notification("Shrine full: %d %s" % [GIFT, kind_for(0)], TAKEN, 6.0, _look.bind(shrine, main))


## What the rival takes shows on the minimap only: its ring is empty again.
static func _on_paid(player: int, shrine: Node2D, main: Node) -> void:
	if player != 0:
		return
	AudioManager.play_ui("coins")
	main.hud.show_notification("Shrine: +%d %s" % [GIFT, shrine.paid_kind], TAKEN, 6.0, _look.bind(shrine, main))


static func _look(shrine: Node2D, main: Node) -> void:
	main._on_minimap_clicked(shrine.global_position)


# --- Saves and clients ---

static func _fills(main: Node) -> Array:
	return main.game_map.shrines.map(func(shrine: Node2D) -> float: return snappedf(shrine.fill, 0.001))


static func _capture(_codec: RefCounted, main: Node) -> Dictionary:
	return {"fill": _fills(main)}


## Older saves know only which shrines were taken once. Those start empty.
static func _restore(saved: Dictionary, _codec: RefCounted, main: Node) -> void:
	var fills: Variant = saved.get("fill")
	if not fills is Array:
		var taken: Variant = saved.get("taken")
		fills = taken.map(func(done: Variant) -> float: return 0.0 if done is bool and done else 1.0) if taken is Array else []
	_fill_up(fills, main)


## What was paid is the lowest stock of who got it: only he is told.
static func _snapshot(slot: int, main: Node) -> Dictionary:
	return {"fill": _fills(main), "paid": main.game_map.shrines.map(func(shrine: Node2D) -> int: return shrine.payments),
		"kind": main.game_map.shrines.map(func(shrine: Node2D) -> int: return KINDS.find(shrine.paid_kind) if shrine.paid_player == slot else -1)}


## The shrine's owner is already up to date, and it is the one who was paid.
## The first snapshot of a match, or of a page that rejoined one, is no news.
static func _apply_snapshot(data: Variant, main: Node) -> void:
	if not data is Dictionary:
		return
	var known: bool = main.has_meta(SECTION)
	main.set_meta(SECTION, true)
	var before: Array = _fills(main)
	_fill_up(data.get("fill"), main)
	var paid: Variant = data.get("paid")
	var kinds: Variant = data.get("kind")
	for index: int in main.game_map.shrines.size():
		var shrine: Node2D = main.game_map.shrines[index]
		var held: bool = shrine.state == shrine.SiteState.CAPTURED and shrine.owning_player in [0, 1]
		var news: bool = paid is Array and index < paid.size() and (paid[index] is int or paid[index] is float) and int(paid[index]) != shrine.payments
		if news:
			shrine.payments = int(paid[index])
			if kinds is Array and index < kinds.size() and (kinds[index] is int or kinds[index] is float) and int(kinds[index]) in range(KINDS.size()):
				shrine.paid_kind = KINDS[int(kinds[index])]
		if not known or (news and held and shrine.owning_player == 0):
			shrine.last_holder = shrine.owning_player if held else -1
		if not known:
			continue
		if held:
			_on_captured(shrine.owning_player, shrine, main)
		if news and held:
			shrine.paid.emit(shrine.owning_player)
		elif not news and before[index] < 1.0 and shrine.fill >= 1.0:
			shrine.filled.emit()


static func _fill_up(fills: Variant, main: Node) -> void:
	if not fills is Array:
		return
	for index: int in mini(fills.size(), main.game_map.shrines.size()):
		if (fills[index] is float or fills[index] is int) and is_finite(float(fills[index])):
			main.game_map.shrines[index].fill = clampf(float(fills[index]), 0.0, 1.0)
			main.game_map.shrines[index]._update_visuals()
