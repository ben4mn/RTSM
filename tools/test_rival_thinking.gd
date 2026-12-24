extends "res://tools/rival_fixture.gd"
## The rival thinks in slices: one step a frame, always the same steps in the
## same order, and few errands and places at a time. A save between two slices
## goes on where it was.

const CODEC: GDScript = preload("res://scripts/main/solo_match_state.gd")
const INF_ := UnitData.UnitType.INFANTRY

var thinking: RefCounted


func run_cases() -> void:
	case_name = "rival_thinking"
	take_over(AIController.Difficulty.HARD, 260.0)
	ai.set_process(false)
	thinking = ai._thinking
	var men: Array = []
	for index: int in 24:
		men.append(INF_)
	rival_units(men)
	await step(0.3)
	_check_slices()
	_check_late()
	_check_errands()
	await _check_save()


func _check_slices() -> void:
	thinking.stop()
	var before: int = thinking.decision
	thinking.begin()
	expect(thinking.step == 0 and thinking.decision == before + 1, "a decision begins with looking around")
	var seen: Array[int] = []
	var frames: int = 0
	while thinking.is_busy() and frames < 1000:
		if thinking.step >= 0 and (seen.is_empty() or seen[-1] != thinking.step):
			seen.append(thinking.step)
		var waiting: int = thinking.errands.size()
		thinking.advance()
		expect(waiting - thinking.errands.size() <= thinking.ERRANDS_PER_FRAME, "too many errands in one frame")
		frames += 1
	expect(seen == Array(range(thinking._steps.size()), TYPE_INT, "", null), "the steps ran as %s" % [seen])
	expect(frames >= thinking._steps.size() and frames < 400, "one decision took %d frames" % frames)


## The clock runs out while he still thinks: the next decision waits its turn.
func _check_late() -> void:
	thinking.stop()
	thinking.begin()
	thinking.advance()
	var now: int = thinking.decision
	thinking.begin()
	expect(thinking.waiting and thinking.decision == now and thinking.step > 0, "the second decision cut the first one short")
	for _frame: int in 1000:
		if thinking.decision > now:
			break
		thinking.advance()
	expect(thinking.decision == now + 1 and not thinking.waiting, "the second decision never came")
	thinking.stop()


func _check_errands() -> void:
	var sent: Array = []
	var unit: UnitBase = ai._get_fighting_units()[0]
	thinking.send(unit, func() -> void: sent.append(0))
	expect(sent.size() == 1, "outside a decision an order goes at once")
	thinking.looked = {}
	for index: int in 5:
		thinking.send(unit, func() -> void: sent.append(index))
	thinking.looked = null
	expect(sent.size() == 1 and thinking.is_busy(), "within one it waits")
	for _frame: int in 5:
		thinking.advance()
	expect(sent.size() == 6 and not thinking.is_busy(), "%d of 6 were sent" % sent.size())


func _check_save() -> void:
	thinking.begin()
	while thinking.step < 6 or not thinking.errands.is_empty():
		thinking.advance()
	var at: int = thinking.step
	thinking.besieged = true
	var data: Dictionary = bytes_to_var(var_to_bytes(CODEC.new().capture(main)))
	expect(CODEC.validate(data) == "", "checkpoint validates (%s)" % CODEC.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	expect(await boot(), "a save between two slices loads")
	ai = main.ai_controller
	expect(ai._thinking.step in [at, at + 1, at + 2] and ai._thinking.besieged, "he goes on at step %d, saved at %d" % [ai._thinking.step, at])
	for _frame: int in 400:
		ai._thinking.advance()
	expect(not ai._thinking.is_busy(), "he never finishes that decision")
	await step(4.0)
	expect(ai._thinking.decision > 0, "and thinks no more")
