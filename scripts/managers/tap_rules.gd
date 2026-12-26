class_name TapRules
extends RefCounted
## What one tap or pull on the map means: who is picked, what lies under the
## finger, and the order that follows. Pure, so the whole table is one small test.
## The same tap always gives the same order, and in peace whoever is sent leaves
## the hand with it (SelectionManager.order_out).
##
## What a tap on the map is asked, in this order:
## 1. Soldiers picked, one of them fights or an enemy soldier is in view: an order,
##    whoever of your own stands there. Only while their fight is out of view does a
##    tap at home mean your town, and with the one man in your hand whom you have
##    touched a tap on another one picks that one.
## 2. Soldiers picked, in peace: gold, food and Farms near home are a job (MapJobs),
##    one of your people right under the finger is picked, everything else is an
##    order. Your buildings are ground.
## 3. Nobody picked, and people have just left the hand (0.7 s): nothing there, and
##    nowhere a job.
## 4. Nobody picked: a job (MapJobs), else a building or a person, else nothing.

## WALKERS are Scouts and Traders: they never fight. A TOWN is a building
## that trains villagers. HERD is a sheep of your own.
enum Picked { NOTHING, SOLDIERS, WALKERS, VILLAGERS, TOWN, BUILDING, HERD }
## WORK is an own building site or damaged building. SHELTER is an own Town
## Center or Camp that takes what the picked villagers carry, or takes them in.
enum Under { GROUND, ENEMY, SITE, RESOURCE, OWN_UNIT, OWN_BUILDING, WORK, SHELTER, TRADE_POST }
## NEXT waits until they have done what they do now. BACK is a short run towards
## the town. STORM is a march that attacks everything on its way, walls too.
enum Order { NONE, MARCH, ATTACK, RUN, WALK, GATHER, WORK, SHELTER, TRADE, PICK, GATHER_POINT, LET_GO, TELL, NEXT, BACK, STORM }


## `away`: the place leads soldiers out of the fight they are in. What of their
## own they have under the finger is for SelectionManager._find_under to say.
static func order(picked: Picked, under: Under, away: bool = false) -> Order:
	match picked:
		Picked.SOLDIERS:
			match under:
				Under.ENEMY: return Order.ATTACK
				Under.OWN_UNIT, Under.OWN_BUILDING: return Order.PICK
			return Order.RUN if away else Order.MARCH
		Picked.WALKERS:
			if under == Under.OWN_UNIT:
				return Order.PICK
			return Order.TRADE if under == Under.TRADE_POST else Order.WALK
		Picked.VILLAGERS:
			match under:
				Under.RESOURCE: return Order.GATHER
				Under.WORK: return Order.WORK
				Under.SHELTER: return Order.SHELTER
				Under.OWN_UNIT, Under.OWN_BUILDING, Under.TRADE_POST: return Order.PICK
			return Order.WALK
	# Nothing, a building or a sheep is picked.
	if under in [Under.OWN_UNIT, Under.OWN_BUILDING, Under.WORK, Under.SHELTER, Under.TRADE_POST]:
		return Order.PICK
	if picked == Picked.HERD and under == Under.GROUND:
		return Order.WALK
	if picked == Picked.TOWN and under == Under.RESOURCE:
		return Order.GATHER_POINT
	if under == Under.GROUND or (picked == Picked.BUILDING and under == Under.RESOURCE):
		return Order.NONE if picked == Picked.NOTHING else Order.LET_GO
	return Order.TELL


## A pull from a place instead of a tap on it: up "attack all the way there", down
## "run there, no fight". A Scout does not fight: up is his next stop. Only for those who travel: a worker's pull would end his job.
## `at_them`: it began on the soldiers or on the enemy they fight. "Run to where
## you stand" means nothing, so they fall back.
static func pull(picked: Picked, stroke: PullRules.Stroke, at_them: bool = false) -> Order:
	if picked not in [Picked.SOLDIERS, Picked.WALKERS] or stroke not in [PullRules.Stroke.UP, PullRules.Stroke.DOWN]:
		return Order.NONE
	if stroke == PullRules.Stroke.UP:
		return Order.STORM if picked == Picked.SOLDIERS else Order.NEXT
	if picked == Picked.WALKERS:
		return Order.WALK
	return Order.BACK if at_them else Order.RUN


## Soldiers go before villagers when both are picked.
static func who(soldiers: int, walkers: int, villagers: int) -> Picked:
	if soldiers > 0:
		return Picked.SOLDIERS
	if villagers > 0:
		return Picked.VILLAGERS
	return Picked.WALKERS if walkers > 0 else Picked.NOTHING


## The people a box takes: the soldiers in it, else the villagers, else the
## Scouts and Traders. An empty box takes nobody.
static func box(soldiers: Array[Node2D], villagers: Array[Node2D], walkers: Array[Node2D]) -> Array[Node2D]:
	for group: Array[Node2D] in [soldiers, villagers, walkers]:
		if not group.is_empty():
			return group
	return []
