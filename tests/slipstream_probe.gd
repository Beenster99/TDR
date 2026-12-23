extends SceneTree
## Slipstream probe: two identical cars flat out down a long straight, the
## follower starting a set gap behind. Prints the follower's speed and the
## gap at the end, against the same car alone.
##   godot --headless --path . --script res://tests/slipstream_probe.gd -- [track] [class]
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var track_id := args[0] if args.size() > 0 else "monza"
	var cls := args[1] if args.size() > 1 else "GT3"
	Slipstream.enabled = not OS.has_environment("SLIP_OFF")
	for gap in [-1.0, 3.0, 10.0, 20.0, 40.0, 70.0]:
		var r := run(track_id, cls, gap)
		print("%-8s %-8s gap at start %5s m: end speed %.1f km/h (leader %.1f), gap at end %.1f m, draft %.2f" % [
			track_id, cls, "solo" if gap < 0 else str(gap), r["v"] * 3.6, r["lv"] * 3.6, r["gap"], r["draft"]])
	quit()


static func run(track_id: String, cls: String, gap: float) -> Dictionary:
	var cars := CarCatalog.load_all()
	var settings := RaceSettings.new()
	settings.track_id = track_id
	settings.ai_count = 2
	settings.car_class = cls
	settings.seed = 3
	settings.countdown_s = 0.1
	var start := RaceFactory.plan(settings, [], cars, DriverCatalog.load_all())
	var sim := RaceFactory.build_sim(start, cars, TyreCatalog.load_all())
	sim.defs[1] = sim.defs[0]
	sim.compounds[1] = sim.compounds[0]
	sim.wheel_compounds[1] = sim.wheel_compounds[0]
	while sim.phase != RaceSim.Phase.RACING:
		sim.step([])
	var t := sim.track
	# Longest stretch where the heading barely changes.
	var best_s := 0.0
	var best_len := 0.0
	var s := 0.0
	while s < t.length:
		var l := 0.0
		while l < 1500.0 and absf(angle_difference(t.heading_at(s), t.heading_at(s + l + 10.0))) < 0.12:
			l += 10.0
		if l > best_len:
			best_len = l
			best_s = s
		s += 20.0
	var s0 := best_s + 80.0
	var place := func(i: int, at: float, v: float) -> void:
		var c: CarState = sim.cars[i]
		c.pos = t.position_at(at)
		c.heading = t.heading_at(at)
		c.vel = c.forward() * v
		c.yaw_rate = 0.0
		c.steer_angle = 0.0
		c.gear = 5
		var q := t.project(c.pos, -1, 100000)
		c.track_idx = q["idx"]
		c.track_s = q["s"]
	place.call(0, s0, 45.0)
	if gap < 0:
		place.call(1, s0 + 3000.0 if t.length > 4000.0 else s0 - 400.0, 0.0)
	else:
		place.call(1, s0 - gap - sim.defs[0].length, 45.0)
	var ai := AIDriver.for_all_ai(sim)
	for k in ai:
		ai[k].idx = -1
	var draft_sum := 0.0
	var ticks := 0
	var run_m := 0.0
	while run_m < best_len - 150.0 and ticks < 60 * 40:
		run_m += sim.cars[0].speed() * RaceSim.TICK_DT
		var inputs := []
		for i in 2:
			var c: CarState = sim.cars[i]
			var inp := CarInput.new()
			var ai_in: CarInput = ai[i].get_input(sim, i)  # steering only
			inp.steer = ai_in.steer
			inp.throttle = 1.0 if (gap >= 0 or i == 0) else 0.0
			inputs.append(inp)
		sim.step(inputs)
		draft_sum += sim.cars[1].draft
		ticks += 1
		if OS.has_environment("SLIP_DEBUG") and ticks % 60 == 0:
			print("  t %d s0 %.0f len %.0f | c0 s %.0f v %.0f off %.1f surf %d | c1 s %.0f v %.0f off %.1f draft %.2f" % [ticks / 60, s0, best_len,
				sim.cars[0].track_s, sim.cars[0].speed() * 3.6, sim.cars[0].lateral_offset, sim.cars[0].surface,
				sim.cars[1].track_s, sim.cars[1].speed() * 3.6, sim.cars[1].lateral_offset, sim.cars[1].draft])
	if gap < 0:
		return {"v": sim.cars[0].speed(), "lv": sim.cars[0].speed(), "gap": 0.0, "draft": 0.0}
	return {"v": sim.cars[1].speed(), "lv": sim.cars[0].speed(),
		"gap": fposmod(sim.cars[0].track_s - sim.cars[1].track_s, t.length) - sim.defs[0].length, "draft": draft_sum / maxf(ticks, 1)}
