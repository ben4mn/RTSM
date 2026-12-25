class_name PadOrders
extends DeckHandler
## X, and See town.

## The view changes under the thumb; a double tap must not go on to the next town.
const LOOK_GUARD_MSEC := 400

var look := LookRules.new()


func ready() -> void:
	look.setup(main, deck)
	main.home_attacked.connect(look.note_attack)
	var hands: Node = main.game_map.selection_mgr
	(deck.panel(ControlDeck.LET_GO_AREA) as LetGoCard).enemy_at = func(point: Vector2) -> bool: return hands._enemy_near(hands._screen_to_world(point)) != null
	deck.let_enemies_through(func(point: Vector2) -> bool: return hands.picked_kind() == TapRules.Picked.SOLDIERS and hands.enemy_at(point) != null)


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] != &"tap":
		return
	match id:
		&"pad:back":
			orders.let_go()
		&"pad:look":
			deck.card(&"pad:look").ignore_presses(LOOK_GUARD_MSEC)
			var town: BuildingBase = look.town_to_show()
			if town == null:
				deck.say("No town left.")
				return
			if (orders.handlers[&"army"] as ArmyOrders).is_fight_watched() or deck.snapshot.get("fighting", false):
				(orders.handlers[&"field"] as FieldOrders).keep_way_back()
			look.show(town.global_position)
			# What he does at home is for others: in ten matches of testers 61 of 62
			# such looks were followed by something else than an order for the soldiers.
			if main.game_map.selection_mgr.picked_kind() == TapRules.Picked.SOLDIERS:
				(orders.handlers[&"army"] as ArmyOrders).let_go("See town")
