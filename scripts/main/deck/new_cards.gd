class_name NewCards
extends RefCounted
## Which cards of a bar came with the last age. They glow until the player has
## had them on the screen for a while; until then the bar's button has a dot.

const GLOW_SECONDS := 4.0

## Card -> the age it needs.
var _ages: Dictionary
## Card -> seconds it still glows on the screen.
var _left: Dictionary = {}
var _age: int = 0
var _played: float = 0.0


func _init(ages: Dictionary) -> void:
	_ages = ages


## `shown`: the cards that are on the screen now. What a loaded match has is not new.
func tick(shown: Array, seconds: float) -> void:
	var age: int = GameManager.get_player_age(0)
	var loaded: bool = _age == 0 or absf(GameManager.game_time - _played) > FieldOrders.JUMP_SECONDS
	_played = GameManager.game_time
	if loaded:
		_left.clear()
	else:
		for id: Variant in _ages:
			if _ages[id] > _age and _ages[id] <= age:
				_left[id] = GLOW_SECONDS
	_age = age
	for id: Variant in _left.keys():
		if id in shown:
			_left[id] -= seconds
			if _left[id] <= 0.0:
				_left.erase(id)


func is_new(id: Variant) -> bool:
	return _left.has(id)


## Something came that the player has not had on the screen at all.
func is_waiting() -> bool:
	return _left.values().any(func(left: float) -> bool: return left >= GLOW_SECONDS)
