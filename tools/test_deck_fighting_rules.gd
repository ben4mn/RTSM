extends SceneTree
## What one tap on the map means, for everything one can have picked.

const P := TapRules.Picked
const U := TapRules.Under
const O := TapRules.Order

var _failures: Array[String] = []


func _init() -> void:
	# Soldiers: a tap is an order. It never buys or drops anybody.
	for under: int in U.values():
		# Something of their own is under the finger only while none of them is on the screen.
		var own: bool = under in [U.OWN_UNIT, U.OWN_BUILDING]
		_check(P.SOLDIERS, under, O.PICK if own else O.ATTACK if under == U.ENEMY else O.MARCH)
		_expect(TapRules.order(P.SOLDIERS, under, true) == (O.PICK if own else O.ATTACK if under == U.ENEMY else O.RUN), "a tap on %s that leads out of the fight" % U.keys()[under])
		_check(P.WALKERS, under, O.TRADE if under == U.TRADE_POST else O.PICK if under == U.OWN_UNIT else O.WALK)
	var table: Dictionary = {
		P.VILLAGERS: {U.GROUND: O.WALK, U.ENEMY: O.WALK, U.SITE: O.WALK, U.RESOURCE: O.GATHER, U.WORK: O.WORK, U.SHELTER: O.SHELTER,
			U.OWN_UNIT: O.PICK, U.OWN_BUILDING: O.PICK},
		P.NOTHING: {U.GROUND: O.NONE, U.ENEMY: O.TELL, U.SITE: O.TELL, U.RESOURCE: O.TELL, U.WORK: O.PICK, U.OWN_UNIT: O.PICK, U.OWN_BUILDING: O.PICK},
		P.TOWN: {U.GROUND: O.LET_GO, U.ENEMY: O.TELL, U.RESOURCE: O.GATHER_POINT, U.OWN_UNIT: O.PICK, U.OWN_BUILDING: O.PICK},
		P.BUILDING: {U.GROUND: O.LET_GO, U.ENEMY: O.TELL, U.RESOURCE: O.LET_GO, U.OWN_UNIT: O.PICK, U.OWN_BUILDING: O.PICK},
		P.HERD: {U.GROUND: O.WALK, U.RESOURCE: O.TELL, U.OWN_UNIT: O.PICK},
	}
	for picked: int in table:
		for under: int in table[picked]:
			_check(picked, under, table[picked][under])
	_expect(TapRules.who(1, 2, 3) == P.SOLDIERS and TapRules.who(0, 2, 3) == P.VILLAGERS and TapRules.who(0, 2, 0) == P.WALKERS
		and TapRules.who(0, 0, 0) == P.NOTHING, "soldiers go before villagers, villagers before Scouts")
	var one: Array[Node2D] = [Node2D.new()]
	var two: Array[Node2D] = [Node2D.new(), Node2D.new()]
	var none: Array[Node2D] = []
	_expect(TapRules.box(one, two, two) == one and TapRules.box(none, two, one) == two and TapRules.box(none, none, one) == one
		and TapRules.box(none, none, none).is_empty(), "a box takes soldiers, else villagers, else Scouts")
	for node: Node2D in one + two:
		node.free()
	if _failures.is_empty():
		print("[PASS] deck_fighting_rules")
	for failure: String in _failures:
		push_error("[FAIL] deck_fighting_rules: " + failure)
	quit(0 if _failures.is_empty() else 1)


func _check(picked: int, under: int, expected: int) -> void:
	var got: int = TapRules.order(picked, under)
	_expect(got == expected, "%s, then %s: %s instead of %s" % [P.keys()[picked], U.keys()[under], O.keys()[got], O.keys()[expected]])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
