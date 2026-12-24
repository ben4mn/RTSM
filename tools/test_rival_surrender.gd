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
	await _check_charge_and_flag()
	await _check_recovery()
	await _check_stragglers()
	await _check_easy()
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
	stand.charging.clear()
	stand.charged = false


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
	wait_out(25.0)
	expect(stand.phase == stand.Phase.FIGHTING, "a short gap in its army is no defeat")
	rival_units([INF_])
	reset()
	wait_out(60.0)
	expect(stand.phase == stand.Phase.FIGHTING, "nine soldiers against two do not decide a war")
	await clear_soldiers()
	army(9)
	ai._game_time = 300.0
	reset()
	wait_out(100.0)
	expect(stand.phase == stand.Phase.FIGHTING, "nobody gives up in the first seven minutes")
	ai._game_time = 500.0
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
	expect(stand.charging.size() > last.size() and stand.charging.size() <= last.size() + villagers - stand.VILLAGERS_KEPT, "and villagers, but not all of them")
	expect(not stand.is_offered(), "the flag waits for the end of the charge")
	await drive(ai._check_attack_or_defend, func() -> bool: return stand.phase == stand.Phase.FLAG, 60.0)
	expect(stand.phase == stand.Phase.FLAG and stand.is_offered(), "then the white flag goes up")
	await step(1.0)
	var view: Control = main.hud.get_node("Root/WhiteFlag")
	expect(view.visible and home.has_node("SurrenderFlag"), "the offer and the flag are seen")
	expect(view._line.text == "The Wolf\nsurrenders" and view.get_child(0).get_combined_minimum_size().x <= view.SIZE.x, "the card says who, and fits (%s, %d)" % [view._line.text, view.get_child(0).get_combined_minimum_size().x])
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	map.fog_of_war.remember_explored(map.world_to_tile(home.global_position))
	main._on_minimap_clicked(tc.global_position)
	view._on_card_input(tap)
	expect(map.camera.position.distance_to(map.get_clamped_camera_focus(home.global_position)) < 200.0, "a tap beside the button looks at the flag")
	main._on_minimap_clicked(tc.global_position)
	# The war goes on, and the offer steps back while the player is in danger.
	await step(20.0)
	expect(GameManager.current_state == GameManager.GameState.PLAYING and view.visible and charges.size() == 1, "without a tap the war goes on, with one charge only")
	var hp: float = tc.hp
	var raider: UnitBase = spawn_at(INF_, 1, free_tile(tc_tile() + Vector2i(3, 3)))
	raider.process_mode = Node.PROCESS_MODE_DISABLED
	tc.hp = int(tc.max_hp * 0.3)
	await get_tree().process_frame
	await get_tree().process_frame
	expect(not view.visible and not home.has_node("SurrenderFlag"), "no offer while the player's Town Center could fall")
	tc.hp = int(hp)
	kill(raider)
	await step(0.5)
	expect(view.visible, "and it comes back")
	var saved: Dictionary = stand.capture()
	reset()
	stand.restore(saved)
	expect(stand.phase == stand.Phase.FLAG, "a saved match keeps the offer")


## The player ignored the flag and the rival has an army again.
func _check_recovery() -> void:
	var view: Control = main.hud.get_node("Root/WhiteFlag")
	await clear_soldiers()
	var guards: Array[UnitBase] = army(3)
	await step(0.5)
	expect(stand.is_offered() and view.visible, "the player's own losses do not take the offer away")
	var fresh: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	await step(0.5)
	expect(not stand.is_offered() and not view.visible and not home.has_node("SurrenderFlag"), "with an army again it takes the flag down")
	view.show()
	view._accept.pressed.emit()
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "and a late tap does not win")
	stand.tick()
	expect(stand.phase == stand.Phase.FIGHTING, "the war is open again")
	await step(0.3)
	for unit: UnitBase in fresh + guards:
		kill(unit)
	army(9)
	main._stats[0].units_killed = 20
	await step(0.5)
	var before: int = charges.size()
	wait_out(100.0)
	expect(stand.phase == stand.Phase.FLAG and charges.size() == before, "beaten again, it raises the flag without a second charge")


## Three men are no charge, so none is announced.
func _check_stragglers() -> void:
	reset()
	charges.clear()
	await clear_soldiers()
	army(12)
	rival_units([INF_, INF_, INF_])
	main._stats[0].units_killed = 20
	wait_out(33.0)
	expect(stand.phase == stand.Phase.FLAG and charges.is_empty() and stand.charging.is_empty(), "with three soldiers left the flag goes up without a charge")


func _check_easy() -> void:
	reset()
	charges.clear()
	ai.difficulty = AIController.Difficulty.EASY
	await clear_soldiers()
	army(9)
	main._stats[0].units_killed = 0
	wait_out(50.0)
	expect(stand.phase == stand.Phase.FIGHTING, "a rival that never fought does not surrender")
	main._stats[0].units_killed = 5
	wait_out(1.5)
	expect(stand.phase == stand.Phase.FLAG and charges.is_empty(), "Easy without soldiers raises the flag and does not charge")
	ai.difficulty = AIController.Difficulty.MEDIUM


func _check_accept() -> void:
	var view: Control = main.hud.get_node("Root/WhiteFlag")
	view.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	view._accept.pressed.emit()
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "a tap meant for the field does not end the match")
	await get_tree().create_timer(0.9, true, false, true).timeout
	view._accept.pressed.emit()
	expect(GameManager.current_state == GameManager.GameState.GAME_OVER and GameManager.players[1].is_defeated, "Accept wins the match")
	expect(main._victory_reason == "The Wolf surrendered", "and says how")
	expect(main.match_summary_diagnostics.rival == "Wolf", "and the results name the rival")
