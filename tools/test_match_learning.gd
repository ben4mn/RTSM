extends "res://tools/deck_fixture.gd"
## What the explanation after a defeat is made of: only paid soldiers, real
## losses and their replacements, and fights for the Sacred Site count.

const T := UnitData.UnitType
const B := BuildingData.BuildingType


func run_cases() -> void:
	case_name = "match_learning"
	var count: RefCounted = main._match_learning
	main.set_process(false)
	var barracks: BuildingBase = main._spawn_building(B.BARRACKS, 0, (main.deck_orders.handlers[&"build"] as BuildOrders).sites.near_home(B.BARRACKS))
	barracks._complete_construction()
	main._on_train_unit_requested(tc, T.SCOUT)
	main._advance_production_queues(8.1)
	expect(count.paid_army == 0, "a Scout is no soldier")
	main._on_train_unit_requested(barracks, T.INFANTRY)
	expect(count.paid_army == 0, "nor is one in training")
	barracks.get_production_queue().cancel_all()
	main._advance_production_queues(12.1)
	expect(count.paid_army == 0, "nor one taken back")
	var warrior: UnitBase = await _train(barracks, T.INFANTRY)
	expect(count.paid_army == 1 and count.army_replacements == 0, "a paid Warrior counts")
	warrior.take_damage(1000)
	expect(count.army_losses == 1, "so does his death")
	await _train(barracks, T.INFANTRY)
	expect(count.army_replacements == 1, "and the one who follows him")
	own_villagers()[0].take_damage(1000)
	await _train(tc, T.VILLAGER)
	expect(count.worker_losses == 1 and count.worker_replacements == 1, "the same for villagers")
	await _site(count)
	main._conclude_match(1, "Sacred Site held for 10:00")
	var told: Dictionary = main.match_summary_diagnostics["learning"]
	expect(told["paid_army"] == 2 and told["army_replacements"] == 1 and told["objective_contests"] == 1, "the result has them: %s" % told)


## A fight for the ring counts once, however long it lasts.
func _site(count: RefCounted) -> void:
	var site: Node2D = map.sacred_site
	var ours: UnitBase = place(T.INFANTRY, 0, site.global_position)
	var theirs: UnitBase = place(T.INFANTRY, 1, site.global_position + Vector2(10, 0))
	site.state = site.SiteState.CONTESTED
	for look: int in 3:
		count.observe_site([ours], site)
	expect(count.objective_contests == 1, "one contest: %d" % count.objective_contests)
	remove([theirs])


func _train(building: BuildingBase, type: int) -> UnitBase:
	main._on_train_unit_requested(building, type)
	main._advance_production_queues(16.1)
	await frames(1)
	return main._player_units[0].back()
