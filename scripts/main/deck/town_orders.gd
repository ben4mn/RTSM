class_name TownOrders
extends DeckHandler
## Workers, Homes and Idle: `town:*`. `town:age` opens the Upgrades bar by itself.


func handle(id: StringName, args: Dictionary) -> void:
	if id == &"town:idle" and args["kind"] == &"tap":
		main._on_idle_villager_pressed()
