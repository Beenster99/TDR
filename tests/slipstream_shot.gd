extends Node
## Screenshot of the slipstream view in a real race: the shaded wake and
## streaks of air behind the cars ahead, lit green while our car is in a tow,
## TOW on the speed dash. Needs a GPU or xvfb + mesa vulkan:
##   godot --path . res://tests/slipstream_shot.tscn -- <out.png> [track] [min draft] [after s] [min curvature 1/m] --autodrive --zoom 0.3

var session: RaceSession
var out := "user://slipstream.png"
var min_draft := 0.08
var after_s := 3.0
var min_curv := 0.0
var _held := 0.0
var _done := false


func _ready() -> void:
	var a := Array(OS.get_cmdline_user_args()).filter(func(x): return not str(x).begins_with("--"))
	out = a[0] if a.size() > 0 else out
	var track: String = a[1] if a.size() > 1 else "monza"
	min_draft = float(a[2]) if a.size() > 2 else min_draft
	after_s = float(a[3]) if a.size() > 3 else after_s
	min_curv = float(a[4]) if a.size() > 4 else min_curv
	var s := RaceSettings.new()
	s.seed = 3
	s.track_id = track
	s.laps = 3
	s.ai_count = 7
	s.environment = {"time_h": 15.0, "weather": "dry"}
	var start := RaceFactory.plan(s, [{"name": "You", "car_id": "bmw_m4_gt3"}], GameData.cars, GameData.drivers)
	session = RaceSession.create(RaceSession.Mode.OFFLINE, start, 0)
	GameData.active_session = session
	add_child(load("res://modules/game/race.tscn").instantiate())
	get_tree().create_timer(400.0).timeout.connect(func(): print("[ss] gave up"); get_tree().quit(1))


func _physics_process(delta: float) -> void:
	if session == null or _done:
		return
	var sim := session.sim
	if sim.phase != RaceSim.Phase.RACING or sim.race_time < after_s:
		return
	var c := sim.cars[session.local_car]
	var bend := absf(angle_difference(sim.track.heading_at(c.track_s), sim.track.heading_at(c.track_s + 40.0))) / 40.0
	_held = _held + delta if c.draft >= min_draft and c.speed() > 25.0 and bend >= min_curv else 0.0
	if _held > 0.5:
		_shoot()


func _shoot() -> void:
	_done = true
	var c := session.sim.cars[session.local_car]
	for k in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	var sc = get_child(0)
	print("[ss] saved %s at %.1f s, %.0f km/h, draft %.2f, wakes %s" % [out, session.sim.race_time, c.speed() * 3.6, c.draft, str(sc.world.slipstream.wakes if sc.world.slipstream else [])])
	get_tree().quit()
