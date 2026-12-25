extends RefCounted
## Saves what the rival's helpers remember, in the `ext` section of a solo save.
## A save without it loads with fresh helpers: a gathering army then marches on,
## and a rival without a plan keeps the standard one.

static func install(main: Node) -> void:
	var extensions: RefCounted = main.get("ext") as RefCounted
	if extensions == null:
		return
	extensions.register_save("rival",
		func(codec: RefCounted) -> Dictionary: return _capture(main.ai_controller, codec),
		func(_saved: Dictionary, _codec: RefCounted) -> void: pass,
		func(saved: Dictionary, codec: RefCounted) -> void: _restore(main.ai_controller, saved, codec))


static func _capture(ai: AIController, codec: RefCounted) -> Dictionary:
	return {"muster": codec.encode(ai._muster.capture()), "raid": codec.encode(ai._raid_answer.capture()), "shrine": codec.encode(ai._shrine.capture()),
		"plan": ai._plan.capture(), "last_stand": codec.encode(ai._last_stand.capture()), "raiders": codec.encode(ai._raiders.capture()), "counter_raid": codec.encode(ai._counter_raid.capture()), "momentum": codec.encode(ai._momentum.capture()), "answer": codec.encode(ai._answer.capture()), "war": codec.encode(ai._war.capture()), "thinking": ai._thinking.capture(), "gentle": codec.encode(ai._gentle.capture()), "growth": codec.encode(ai._growth.capture()), "stand": codec.encode(ai._stand.capture())}


static func _restore(ai: AIController, saved: Dictionary, codec: RefCounted) -> void:
	for entry: Array in [["muster", ai._muster], ["raid", ai._raid_answer], ["shrine", ai._shrine], ["plan", ai._plan], ["last_stand", ai._last_stand], ["raiders", ai._raiders], ["counter_raid", ai._counter_raid], ["momentum", ai._momentum], ["answer", ai._answer], ["war", ai._war], ["thinking", ai._thinking], ["gentle", ai._gentle], ["growth", ai._growth], ["stand", ai._stand]]:
		var data: Variant = codec.decode(saved.get(entry[0], {}))
		if data is Dictionary and not data.is_empty():
			entry[1].restore(data)
