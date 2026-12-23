class_name DeckHandler
extends RefCounted
## Carries out the orders of one area with functions the match already has.
## It never draws. One instance lives as long as the match.

var main: Node2D
var deck: ControlDeck
var orders: DeckOrders


func setup(for_main: Node2D, for_deck: ControlDeck, for_orders: DeckOrders) -> void:
	main = for_main
	deck = for_deck
	orders = for_orders
	ready()


## Override: connect the signals this area needs.
func ready() -> void:
	pass


## Override: `args` as in DeckCard.acted, with "over_deck" true while a drag is
## above the deck. A drop there arrives as drag_cancel.
func handle(_id: StringName, _args: Dictionary) -> void:
	pass


## Override: add this area's own keys; see DeckOrders.build_snapshot().
func add_to_snapshot(_snapshot: Dictionary) -> void:
	pass


## Override: what is picked changed.
func on_selection(_selected: Array[Node2D]) -> void:
	pass


## Override: about 5 times a second while the match runs.
func tick() -> void:
	pass


## Override: take back a mode this handler armed (a rally, a lit building).
## X asks before it closes the bar. Return true when there was one.
func back() -> bool:
	return false


## The place on the map under a point of the screen, or on the minimap.
## Vector2.INF when the point is on the deck itself.
func world_at(point: Vector2) -> Vector2:
	var spot: Vector2 = main.hud.get_minimap_world(point)
	if spot.is_finite():
		return spot
	if deck.owns_point(point):
		return Vector2.INF
	return main.get_viewport().get_canvas_transform().affine_inverse() * point
