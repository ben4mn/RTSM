class_name LetGoCard
extends DeckPanel
## X: lets go of whoever is picked, and does nothing else. It stands beside Save
## hurt while somebody or something is picked, and says how many.

const BACK := &"pad:back"
## So long after it came a finger on an enemy means the enemy.
const ENEMY_MSEC := 1500

## (point of the screen) -> bool: an enemy who can be hit is there.
var enemy_at: Callable = Callable()


func build() -> void:
	add_card(BACK, {"layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon("close"), "visible": false, "lets_through": _means_enemy})


func layout(geo: Dictionary) -> void:
	place(geo["pad_back"])
	cards[BACK].place(geo["pad_back"])


func refresh(snapshot: Dictionary) -> void:
	var picked: Dictionary = snapshot.get("selection", {})
	var count: int = picked.get("count", 0)
	cards[BACK].visible = count > 0
	if count > 0:
		var people: bool = picked.get("kind", "") == "units"
		cards[BACK].caption = "%d picked" % count if people else "Close"
		cards[BACK].accessibility_name = "Let go of the %d picked" % count if people else "Close"


func takes(point: Vector2) -> bool:
	return super(point) and not _means_enemy(point)


## Beside it is the open map.
func _touched(card: DeckCard) -> Rect2:
	return Rect2(card.position, card.size)


func _means_enemy(point: Vector2) -> bool:
	return enemy_at.is_valid() and cards[BACK].seen_for() < ENEMY_MSEC and bool(enemy_at.call(point))
