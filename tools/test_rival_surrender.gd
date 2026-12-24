extends "res://tools/rival_fixture.gd"
## A beaten rival makes one last charge and then offers its surrender. The
## player decides; nothing is offered while the player could still lose.

const INF_ := UnitData.UnitType.INFANTRY
const PLAN := preload("res://scripts/ai/rival_plan.gd")

var stand: RefCounted
var charges: Array[float] = []


func run_cases() -> void:
	case_name = "rival_surrender"
	take_over(AIController.Difficulty.MEDIUM, 500.0)
	stand = ai._last_stand
	ai._plan.id = PLAN.Id.WOLF
	ai.ai_last_charge.connect(func() -> void: charges.append(ai._game_time))
	await _check_not_beaten()
	await _check_not_in_his_town()
	await _check_charge_and_flag()
	await _check_recovery()
	await _check_stragglers()
	await _check_site_march()
	await _check_easy()
	await _check_site_or_town()
	await _check_rally()
	await _check_nobody_left()
	await _check_accept()


## Runs the decision for `seconds` of the rival's clock without moving the match.
func wait_out(seconds: float) -> void:
	for _tick: int in ceili(seconds / 1.5):
		ai._game_time += 1.5
		stand.tick()


func reset() -> void:
	stand.phase = stand.Phase.FIGHTING
	stand.outnumbered_since = INF
	stand.none_since = INF
	stand.behind_since = INF
	stand.to_site = false
	stand.charging.clear()
	stand.charged = false
	stand.marched = false
	stand.rally_until = 0.0


## In the rival's town: only there he gives up.
func besiege(count: int) -> Array[UnitBase]:
	return army(count, map.world_to_tile(home.global_position) - tc_tile() + Vector2i(-5, 5))


func twelve_hands() -> void:
	while ai._get_villagers().size() < 12:
		spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(map.world_to_tile(home.global_position) + Vector2i(6, 6), ai._get_villagers().size()))
		await step(0.1)


func army(count: int, offset: Vector2i = Vector2i(6, -6)) -> Array[UnitBase]:
	var result: Array[UnitBase] = []
	for index: int in count:
		result.append(spawn_at(INF_, 0, free_tile(tc_tile() + offset, index)))
	return result


func _check_not_beaten() -> void:
	await clear_soldiers()
	army(9)
	main._stats[0].units_killed = 3
	rival_units([INF_])
	wait_out(80.0)
	expect(stand.phase == stand.Phase.FIGHTING, "few kills and one soldier left: not beaten yet")
	main._stats[0].units_killed = 12
	reset()
	wait_out(12.0)
	expect(stand.phase == stand.Phase.FIGHTING, "a short gap in its army is no defeat")
	rival_units([INF_])
	reset()
	wait_out(60.0)
	expect(stand.phase == stand.Phase.FIGHTING, "nine soldiers against two do not decide a war")
	await clear_soldiers()
	army(9)
	ai._game_time = 150.0
	reset()
	wait_out(100.0)
	expect(stand.phase == stand.Phase.FIGHTING, "nobody gives up in the first minutes")
	ai._game_time = 500.0
	await clear_soldiers()


## His army is gone, but the player has not been to his town yet.
func _check_not_in_his_town() -> void:
	reset()
	await clear_soldiers()
	var men: Array[UnitBase] = army(12)
	main._stats[0].units_killed = 20
	wait_out(100.0)
	expect(stand.phase == stand.Phase.FIGHTING, "he gives up a town nobody has attacked")
	var hp: int = home.hp
	home.hp = int(home.max_hp * 0.45)
	wait_out(3.0)
	expect(stand.phase != stand.Phase.FIGHTING, "half his Town Center is gone and he fights on")
	home.hp = hp
	reset()
	wait_out(100.0)
	for index: int in 3:
		men[index].position = map.tile_to_world(free_tile(map.world_to_tile(home.global_position) + Vector2i(-4, 4), index))
	wait_out(3.0)
	expect(stand.phase != stand.Phase.FIGHTING, "three soldiers stand in his town and he fights on")
	reset()
	charges.clear()
	await clear_soldiers()


func _check_charge_and_flag() -> void:
	reset()
	var town: Vector2i = map.world_to_tile(home.global_position)
	var soldiers: Array[UnitBase] = []
	for index: int in 12:
		var soldier: UnitBase = spawn_at(INF_, 0, free_tile(town + Vector2i(-5, 5), index))
		soldier.max_hp = 4000.0
		soldier.hp = 4000.0
		soldiers.append(soldier)
	var last: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_], Vector2i(5, 5))
	wait_out(60.0)
	expect(stand.phase == stand.Phase.FIGHTING, "twelve against five is not over")
	kill(last.pop_back())
	await step(0.5)
	# A Sacred countdown of its own can still win the match.
	map.sacred_site.owning_player = 1
	wait_out(60.0)
	expect(stand.phase == stand.Phase.FIGHTING, "no surrender while its Sacred countdown runs")
	map.sacred_site.owning_player = -1
	var villagers: int = ai._get_villagers().size()
	ai._game_time += 1.5
	expect(stand.tick() and stand.phase == stand.Phase.CHARGE and charges.size() == 1, "twelve against four for half a minute is: it makes its last charge")
	expect(last.all(func(unit: UnitBase) -> bool: return unit in stand.charging), "with every soldier")
	expect(stand.charging.size() > last.size() and stand.charging.size() == last.size() + mini(villagers, stand.MOB[ai.difficulty] - last.size()), "and villagers until ten come")
	expect(not stand.is_offered(), "the flag waits for the end of the charge")
	await drive(ai._check_attack_or_defend, func() -> bool: return stand.phase == stand.Phase.FLAG, 60.0)
	expect(stand.phase == stand.Phase.FLAG and stand.is_offered(), "then the white flag goes up")
	# From now on his town falls fast. Here it has to stand for the rest of the test.
	for soldier: UnitBase in soldiers:
		soldier.process_mode = Node.PROCESS_MODE_DISABLED
	home.hp = home.max_hp
	await step(1.0)
	var accept: DeckCard = card(&"field:accept")
	expect(accept.is_visible_in_tree() and home.has_node("SurrenderFlag"), "the offer and the flag are seen")
	expect(accept.note == "The Wolf surrenders", "the card says who: '%s'" % accept.note)
	# The first place of the notices is his, they stand beside him.
	main.hud.show_notification("War horn from the north")
	await wait(0.5)
	var beside: Array = main.hud.deck.panel(&"notices").cards.values().filter(func(one: DeckCard) -> bool: return one.is_visible_in_tree())
	expect(not beside.is_empty() and beside.all(func(one: DeckCard) -> bool: return one.global_position.x >= accept.get_global_rect().end.x and is_equal_approx(one.global_position.y, accept.global_position.y)),
		"the notices %s lie on Accept" % [notices()])
	# The war goes on, and the offer steps back while the player is in danger.
	await step(20.0)
	expect(GameManager.current_state == GameManager.GameState.PLAYING and accept.is_visible_in_tree() and charges.size() == 1, "without a tap the war goes on, with one charge only")
	var hp: float = tc.hp
	var raider: UnitBase = spawn_at(INF_, 1, free_tile(tc_tile() + Vector2i(3, 3)))
	raider.process_mode = Node.PROCESS_MODE_DISABLED
	tc.hp = int(tc.max_hp * 0.3)
	main.deck_orders.refresh()
	await wait(0.5)
	expect(not accept.is_visible_in_tree() and not home.has_node("SurrenderFlag"), "no offer while the player's Town Center could fall")
	tc.hp = int(hp)
	kill(raider)
	await step(0.5)
	expect(accept.is_visible_in_tree(), "and it comes back")
	var saved: Dictionary = stand.capture()
	reset()
	stand.restore(saved)
	expect(stand.phase == stand.Phase.FLAG, "a saved match keeps the offer")


## The player ignored the flag and the rival has an army again.
func _check_recovery() -> void:
	var accept: DeckCard = card(&"field:accept")
	await clear_soldiers()
	var guards: Array[UnitBase] = army(3)
	await step(0.5)
	expect(stand.is_offered() and accept.is_visible_in_tree(), "the player's own losses do not take the offer away")
	var fresh: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	await step(0.5)
	await wait(0.3)
	expect(not stand.is_offered() and not accept.is_visible_in_tree() and not home.has_node("SurrenderFlag"), "with an army again it takes the flag down")
	main.get_node("WhiteFlag").accept()
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "and a late tap does not win")
	stand.tick()
	expect(stand.phase == stand.Phase.FIGHTING, "the war is open again")
	await step(0.3)
	for unit: UnitBase in fresh + guards:
		kill(unit)
	besiege(9)
	main._stats[0].units_killed = 20
	await step(0.5)
	var before: int = charges.size()
	wait_out(100.0)
	expect(stand.phase == stand.Phase.FLAG and charges.size() == before, "beaten again, it raises the flag without a second charge")


## However few soldiers are left, a last charge comes: villagers fill it up. Only
## then the flag, and from then on his town falls fast.
func _check_stragglers() -> void:
	for level: int in [AIController.Difficulty.MEDIUM, AIController.Difficulty.EASY]:
		reset()
		charges.clear()
		await clear_soldiers()
		ai.difficulty = level as AIController.Difficulty
		var men: Array[UnitBase] = besiege(12)
		main._stats[0].units_killed = 20
		await twelve_hands()
		stand.tick()
		var whole: int = home.hp
		Combat.deal_damage_to_building(men[0], home)
		var usual: int = whole - home.hp
		wait_out(33.0)
		expect(stand.phase == stand.Phase.CHARGE and charges.size() == 1, "level %d: without a soldier he does not make a last charge" % level)
		expect(stand.charging.size() == int(stand.MOB[level]), "level %d: %d come" % [level, stand.charging.size()])
		expect(not stand.is_offered() and not FallingTown.is_falling(home), "the flag waits until the charge is broken")
		for unit: UnitBase in stand.charging.duplicate():
			kill(unit)
		await step(0.5)
		wait_out(1.5)
		expect(stand.phase == stand.Phase.FLAG and stand.is_offered(), "level %d: broken, it raises the flag" % level)
		whole = home.hp
		Combat.deal_damage_to_building(men[0], home)
		expect(whole - home.hp >= usual * 2, "his walls hold as if somebody defended them: %d, before %d" % [whole - home.hp, usual])
		home.hp = int(home.max_hp * 0.6)
		expect(BuildingFire.is_burning(home), "a hurt Town Center of a beaten rival does not burn")
		home.hp = home.max_hp
	ai.difficulty = AIController.Difficulty.MEDIUM
	reset()
	stand.tick()
	expect(not FallingTown.is_falling(home), "a rival who is back in the war has weak walls")
	FallingTown.set_falling(1, true)
	NetworkSession.online = true
	expect(not FallingTown.is_falling(home), "the walls of a player online are weak because of the solo match before")
	NetworkSession.online = false
	FallingTown.set_falling(1, false)


## Behind, but not beaten: with the Sacred clock open everything goes there.
func _check_site_march() -> void:
	reset()
	charges.clear()
	await clear_soldiers()
	army(12)
	var last: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	main._stats[0].units_killed = 20
	wait_out(30.0)
	expect(charges.is_empty(), "twelve against six: no march while the site is closed")
	var clock: float = GameManager.game_time
	GameManager.game_time = SkirmishData.SACRED_VICTORY_WAKE_SECONDS
	reset()
	map.sacred_site.owning_player = 0
	wait_out(30.0)
	var site: Node2D = map.sacred_site
	expect(charges.is_empty(), "and none while the player's hold has just begun")
	site.victory_timer = site.victory_hold_time * 0.6
	wait_out(3.0)
	expect(charges.size() == 1 and stand.to_site and stand.phase == stand.Phase.CHARGE, "with the hold half over they march")
	expect(last.all(func(unit: UnitBase) -> bool: return unit in stand.charging and unit.move_target.distance_to(site.global_position) < 200.0) and stand.charging.size() == last.size(), "every soldier to the site, and no villager")
	var saved: Dictionary = stand.capture()
	reset()
	stand.restore(saved)
	expect(stand.to_site, "a save remembers where they go")
	site.owning_player = 1
	wait_out(stand.MARCH_SECONDS + 20.0)
	expect(stand.phase == stand.Phase.CHARGE and not stand.is_offered(), "they stay while the site is theirs")
	home.hp = int(home.max_hp * 0.4)
	expect(stand._is_charge_over(), "their Town Center falls and they stand at the site")
	home.hp = home.max_hp
	for unit: UnitBase in last.slice(2):
		kill(unit)
	await step(0.5)
	wait_out(1.5)
	expect(stand.phase == stand.Phase.CHARGE, "even the last two")
	site.owning_player = -1
	stand.charge_until = INF
	wait_out(1.5)
	expect(stand.phase == stand.Phase.FIGHTING, "but two men do not go on without it")
	wait_out(stand.OUTNUMBERED_SECONDS + 5.0)
	expect(stand.phase == stand.Phase.FIGHTING, "beaten after the march, but nobody is at the site or in their town")
	site.owning_player = 0
	wait_out(1.5)
	expect(stand.phase == stand.Phase.CHARGE and stand.charged and charges.size() == 2, "once the player's clock runs the last charge is next: the march was not yet it")
	# Beaten outright: to the site as well, but not while its own town is attacked.
	for in_town: bool in [false, true]:
		reset()
		await clear_soldiers()
		army(14)
		if in_town:
			spawn_at(INF_, 0, free_tile(map.world_to_tile(home.global_position) + Vector2i(-3, 3))).process_mode = Node.PROCESS_MODE_DISABLED
		rival_units([INF_, INF_, INF_, INF_])
		site.owning_player = 0
		site.victory_timer = 0.0
		await step(0.3)
		wait_out(stand.OUTNUMBERED_SECONDS + 3.0)
		expect(stand.phase == stand.Phase.CHARGE and stand.to_site != in_town, "the last charge: attacked at home %s, to the site %s" % [in_town, stand.to_site])
	site.owning_player = -1
	GameManager.game_time = clock


func _check_easy() -> void:
	reset()
	charges.clear()
	ai.difficulty = AIController.Difficulty.EASY
	await clear_soldiers()
	besiege(9)
	main._stats[0].units_killed = 0
	wait_out(50.0)
	expect(stand.phase == stand.Phase.FIGHTING, "a rival that never fought does not surrender")
	main._stats[0].units_killed = 5
	wait_out(1.5)
	expect(stand.phase == stand.Phase.CHARGE and charges.size() == 1, "Easy without soldiers makes its last charge too")
	for unit: UnitBase in stand.charging.duplicate():
		kill(unit)
	await step(0.5)
	wait_out(1.5)
	ai.difficulty = AIController.Difficulty.MEDIUM


## Beaten early, he first gathers men under his Town Center, and only then comes
## the last charge. With half the Town Center gone nothing is left to wait for.
func _check_rally() -> void:
	for half_down: bool in [false, true]:
		reset()
		charges.clear()
		await clear_soldiers()
		ai._momentum.restore({})
		await twelve_hands()
		ai._game_time = 290.0
		besiege(12)
		rival_units([INF_, INF_])
		main._stats[0].units_killed = 20
		wait_out(33.0)
		expect(stand.phase == stand.Phase.FIGHTING and ai._momentum.is_recovering() and ai._momentum.needs_soldiers(), "beaten for the first time he does not gather men")
		wait_out(18.0)
		expect(charges.is_empty(), "he charges before he has gathered")
		if half_down:
			home.hp = int(home.max_hp * 0.4)
		wait_out(6.0 if half_down else stand.RALLY_SECONDS)
		expect(charges.size() == 1, "the last charge never comes, half down: %s" % half_down)
		home.hp = home.max_hp
		for unit: UnitBase in stand.charging.duplicate():
			kill(unit)
		await step(0.5)
		wait_out(1.5)
	ai._game_time = 500.0


## With nobody left to charge there is no horn: the flag goes up at once.
func _check_nobody_left() -> void:
	reset()
	charges.clear()
	await clear_soldiers()
	ai._momentum.restore({})
	var hands: Array = ai._get_villagers().duplicate()
	for hand: UnitBase in hands:
		kill(hand)
	besiege(12)
	main._stats[0].units_killed = 20
	await step(0.5)
	wait_out(60.0)
	expect(charges.is_empty(), "a last charge of nobody is announced")
	expect(stand.phase == stand.Phase.FLAG and stand.is_offered(), "nobody is left and there is no flag: phase %d" % stand.phase)


## Half his Town Center is gone and the Sacred Site he holds needs three more
## minutes: his men come home for the last charge. In its last seconds they stay.
func _check_site_or_town() -> void:
	var site: Node2D = map.sacred_site
	for seconds_left: float in [20.0, 180.0]:
		reset()
		charges.clear()
		await clear_soldiers()
		await twelve_hands()
		ai._game_time = 420.0
		besiege(16)
		rival_units([INF_, INF_, INF_])
		main._stats[0].units_killed = 20
		site.owning_player = 1
		site.victory_timer = site.victory_hold_time - seconds_left
		home.hp = int(home.max_hp * 0.4)
		stand.tick()
		ai._game_time += 1.5
		stand.tick()
		expect(charges.size() == (1 if seconds_left > 60.0 else 0), "holding the site with %d s left, last charges: %d" % [seconds_left, charges.size()])
		home.hp = home.max_hp
		site.owning_player = -1
		site.victory_timer = 0.0
	ai._game_time = 500.0


func _check_accept() -> void:
	var accept: DeckCard = card(&"field:accept")
	await frames(2)
	# It has just appeared.
	accept.get_parent().hide()
	main.deck_orders.refresh()
	expect(accept.is_visible_in_tree(), "the offer is there")
	expect(accept.modulate.a < 0.6, "it looks ready before it takes a tap")
	tap(&"field:accept")
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "a tap meant for the field does not end the match")
	await get_tree().create_timer(0.9, true, false, true).timeout
	expect(is_equal_approx(accept.modulate.a, 1.0), "it takes a tap and still looks dim")
	tap(&"field:accept")
	expect(GameManager.current_state == GameManager.GameState.GAME_OVER and GameManager.players[1].is_defeated, "Accept wins the match")
	expect(main._victory_reason == "The Wolf surrendered", "and says how")
	var ending: Node = main.get_node("MatchEnding")
	var town: BuildingBase = main._match_story.find_town_center(1)
	expect(town != null and ending._fallen == town and ending._place == town.global_position and not ending.done, "his Town Center falls before the result comes")
	expect(main.match_summary_diagnostics.rival == "Wolf", "and the results name the rival")
