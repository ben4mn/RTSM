class_name NeighbourData
extends RefCounted
## Which building helps which when they stand side by side, and by how much.
## One helper is enough and a second one adds nothing.

const B := BuildingData.BuildingType

## At most this many free tiles between the two. One always stays free.
const REACH := 2
## Who is helped -> who helps.
const HELPER: Dictionary[int, int] = {
	B.BARRACKS: B.HOUSE,
	B.ARCHERY_RANGE: B.HOUSE,
	B.STABLE: B.HOUSE,
	B.FARM: B.RESOURCE_CAMP,
	B.WATCH_TOWER: B.BLACKSMITH,
}
## Soldiers train this much faster beside a House.
const TRAIN_BONUS := 0.25
## A Farm beside a Camp gives this much more.
const FARM_BONUS := 0.20
## Damage a Watch Tower's arrows gain beside a Smithy.
const ARROW_BONUS := 3


## Every kind this one can stand beside with a use, helped or helping.
static func partners_of(type: int) -> Array[int]:
	var partners: Array[int] = []
	if HELPER.has(type):
		partners.append(HELPER[type])
	for helped: int in HELPER:
		if HELPER[helped] == type:
			partners.append(helped)
	return partners


## "trains 25% faster": what the helped one gains.
static func gain(helped: int) -> String:
	match helped:
		B.FARM:
			return "gives %d%% more food" % roundi(FARM_BONUS * 100.0)
		B.WATCH_TOWER:
			return "hits %d harder" % ARROW_BONUS
	return "trains %d%% faster" % roundi(TRAIN_BONUS * 100.0)
