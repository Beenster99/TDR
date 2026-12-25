extends SceneTree
## Overdriving tuning aid: one AI car laps alone with a push held on every
## corner (AIDriver._push), and reports how far it slides and whether it
## stays on the road:
##   godot --headless --path . --script res://tests/push_probe.gd -- [track] [push 0..1] [laps]

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var r := run(a[0] if a.size() > 0 else "spielberg", float(a[1]) if a.size() > 1 else 0.65, int(a[2]) if a.size() > 2 else 2)
	print(r["text"])
	quit()


static func run(track_id: String, push: float, laps: int) -> Dictionary:
	var cars := CarCatalog.load_all()
	var settings := RaceSettings.new()
	settings.track_id = track_id
	settings.laps = laps
	settings.ai_count = 1
	settings.car_class = "GT3"
	settings.ai_mistakes = 0.0
	var start := RaceFactory.plan(settings, [], cars, DriverCatalog.load_all())
	var sim := RaceFactory.build_sim(start, cars, TyreCatalog.load_all(), TrackCatalog.load_track(track_id))
	var ai := AIDriver.for_all_ai(sim)
	var d: AIDriver = ai[0]
	var slide_s := 0.0
	var any_s := 0.0
	var offs := 0
	var was_off := false
	var mr := 0.0
	var mf := 0.0
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 10:
		if push > 0.0 and d._push_until < 0 and sim.phase == RaceSim.Phase.RACING:
			d._push = push
			d._push_gain = 0.04
			d._push_slid = -1.0
			d._push_until = (d.idx + 24) % d.line.size()
		sim.step([d.get_input(sim, 0)])
		if sim.phase != RaceSim.Phase.RACING:
			continue
		var c := sim.cars[0]
		var off := c.surface >= TrackData.Surface.GRASS
		offs += int(off and not was_off)
		was_off = off
		if c.speed() > 15.0 and not off:
			mr = maxf(mr, absf(c.slip_angle_rear))
			mf = maxf(mf, absf(c.slip_angle_front))
			if absf(c.slip_angle_rear) > 0.2 or absf(c.slip_angle_front) > 0.23:
				slide_s += RaceSim.TICK_DT
			if absf(c.slip_angle_rear) > 0.15 or absf(c.slip_angle_front) > 0.18:
				any_s += RaceSim.TICK_DT
	var text := ("%s push %.1f: best lap %.2f s, %.1f s of thick / %.1f s of any smoke per lap, max slip rear %.1f deg front %.1f deg, offs %d" % [track_id, push,
		sim.entries[0].best_lap, slide_s / laps, any_s / laps, rad_to_deg(mr), rad_to_deg(mf), offs])
	return {"text": text, "best": sim.entries[0].best_lap, "thick_s": slide_s / laps, "smoke_s": any_s / laps,
		"max_rear": mr, "max_front": mf, "offs": offs}
