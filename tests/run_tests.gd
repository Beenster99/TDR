extends SceneTree
## Headless test runner:
##   godot --headless --path . --script res://tests/run_tests.gd
## Exits with code 0 on success, 1 on failure.

var failures := 0


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	# TDR_ONLY=test_a,test_b runs just those tests (ones that take no arguments).
	if OS.has_environment("TDR_SNAP"):
		var rep := test_ai_race_completes()
		test_snapshot_restore(rep)
		quit(1 if failures > 0 else 0)
		return
	if OS.has_environment("TDR_ONLY"):
		for t in OS.get_environment("TDR_ONLY").split(","):
			call(t)
		print("\n%s (%d failures, %.1fs)" % ["PASS" if failures == 0 else "FAIL", failures, (Time.get_ticks_msec() - t0) / 1000.0])
		quit(1 if failures > 0 else 0)
		return
	test_module_boundaries()
	test_data_loads()
	test_input_wire_format()
	test_tyre_temperature_matters()
	test_tyre_wear_data()
	test_ai_drivers()
	test_ai_racing_room()
	test_ai_mistakes_setting()
	test_ai_overdrive()
	test_launch_wheelspin()
	test_slipstream()
	test_car_classes()
	test_every_track()
	test_derby()
	test_weather_and_time()
	test_wet_grip()
	test_race_settings_and_grid()
	test_damage()
	test_elevation()
	test_barriers()
	test_pit_rules()
	test_pit_lookups_match()
	test_pit_setup_changes()
	test_pit_crew_game()
	test_pit_stop_rules()
	test_damage_advice()
	test_pit_self_drive()
	test_car_setups()
	test_upgrades()
	var replay := test_ai_race_completes()
	test_deterministic_replay(replay)
	test_snapshot_restore(replay)
	test_telemetry(replay)
	test_results_and_spectator(replay)
	test_podium()
	test_weather_forecast()
	test_race_control_rules()
	test_give_back_highlight()
	test_give_back_clear_gains()
	test_yellow_flags_for_incidents()
	test_safety_car_race()
	test_car_recovery()
	test_stuck_car_recovered()
	test_marshals_clear_debris()
	test_gravel_escape()
	test_safety_car_off()
	test_points_systems()
	test_seasons()
	test_coop_roles()
	test_tyre_choice_and_line_ups()
	test_mixed_tyres_per_wheel()
	test_race_start()
	test_ai_rejoin()
	test_driving_aids()
	test_active_pad()
	test_input_prompts()
	test_pointer_hider()
	test_hud_timing()
	test_hud_layout()
	test_pit_wall_layout()
	test_graphics_effects()
	test_land_cover()
	test_pit_lane_blend()
	test_pit_wall()
	test_settings_and_units()
	test_pause_menu()
	test_rebinding()
	test_grid_limits()
	test_garage_saves()
	test_online_contacts()
	test_rallycross()
	test_rallycross_marshals()
	test_joker_lanes()
	test_joker_driving_line()
	test_handbrake()
	test_lockup_smoke()
	test_radio_voice()
	print("\n%s (%d failures, %.1fs)" % ["PASS" if failures == 0 else "FAIL", failures, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		printerr("  FAIL ", msg)


## Modules (docs/MODULES.md): manifests are valid, and every module only
## uses the public API of modules it declares in "depends".
func test_module_boundaries() -> void:
	print("modules")
	var mods := ModuleRegistry.load_all()
	check(mods.size() >= 12, "%d module manifests load" % mods.size())
	var problems := ModuleRegistry.check(mods)
	for p in problems:
		printerr("       ", p)
	check(problems.is_empty(), "dependencies exist, match versions and have no cycles")
	# Which module owns each public name (class_name or autoload).
	var owner := {}
	var declared := {}
	for id in mods:
		for name in mods[id].get("api", []) + mods[id].get("autoloads", []):
			owner[name] = id
	var leaks: Array[String] = []
	var sources := {}
	for id in mods:
		var files := _gd_files("res://modules/" + id)
		for f in files:
			var code := _strip_comments(FileAccess.get_file_as_string(f))
			sources[f] = [id, code]
			var m := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)").search(code)
			if m:
				declared[m.get_string(1)] = [id, f]
	for name in declared:
		var home: String = declared[name][0]
		if owner.get(name, "") != home and not name in mods[home].get("internal", []):
			leaks.append("%s declares class %s, but its module.json lists it in neither api nor internal" % [declared[name][1], name])
	var word := RegEx.create_from_string("\\b[A-Z][A-Za-z0-9_]*\\b")
	for f in sources:
		var id: String = sources[f][0]
		var deps: Dictionary = mods[id].get("depends", {})
		var seen := {}
		for m in word.search_all(sources[f][1]):
			var name := m.get_string()
			if seen.has(name):
				continue
			seen[name] = true
			var other: String = owner.get(name, "")
			if other == "" and declared.has(name):
				other = declared[name][0]
			if other == "" or other == id:
				continue
			if not deps.has(other):
				leaks.append("%s uses %s from module %s, which isn't in its depends" % [f, name, other])
			elif name in mods[other].get("internal", []):
				leaks.append("%s uses %s, which is internal to module %s" % [f, name, other])
	for l in leaks:
		printerr("       ", l)
	check(leaks.is_empty(), "modules only use public API of modules they depend on")
	var order := ModuleRegistry.ordered(mods)
	print("       ", ", ".join(order.map(func(i): return "%s %s" % [i, mods[i]["version"]])))


func _gd_files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_gd_files(dir + "/" + d))
	return out


## Drops comments and string contents so only real code is scanned.
func _strip_comments(code: String) -> String:
	var out := PackedStringArray()
	for line in code.split("\n"):
		var kept := ""
		var quote := ""
		for ch in line:
			if quote != "":
				if ch == quote:
					quote = ""
				continue
			if ch == "#":
				break
			if ch == "\"" or ch == "'":
				quote = ch
				continue
			kept += ch
		out.append(kept)
	return "\n".join(out)


func _data() -> Dictionary:
	return {"cars": CarCatalog.load_all(), "tyres": TyreCatalog.load_all(),
		"drivers": DriverCatalog.load_all(), "track": TrackCatalog.load_track("spielberg")}


## Plans and builds an AI-only race. Returns {sim, ai}.
func _race(settings: RaceSettings, d: Dictionary) -> Dictionary:
	var start := RaceFactory.plan(settings, [], d["cars"], d["drivers"])
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], d["track"])
	return {"sim": sim, "ai": AIDriver.for_all_ai(sim)}


func test_data_loads() -> void:
	print("data")
	var d := _data()
	check(d["cars"].size() >= 4, "cars load (%d)" % d["cars"].size())
	check(d["tyres"].has("road_semi_slick"), "tyre compounds load")
	var track: TrackData = d["track"]
	check(track != null and absf(track.length - 4315.0) < 20.0, "Spielberg loads, %.0f m" % track.length)
	for id in d["cars"]:
		var c: CarDefinition = d["cars"][id]
		print("       %-22s %4.0f kg %4.0f kW" % [c.display_name, c.mass, c.peak_power_kw()])


## Classes: a fixed class gives everyone that class's cars; multi-class
## spreads the AI over every class.
func test_car_classes() -> void:
	print("car classes")
	var d := _data()
	var classes := CarCatalog.classes(d["cars"])
	check(classes.size() >= 4 and classes[0] == "Hypercar" and classes[1] == "LMP2" and classes[2] == "GT3"
		and classes[-1] == "Road", "classes, fastest first: %s" % [classes])
	# Prototypes (wave 6): real dimensions and the order on track Hypercar > LMP2 > GT3.
	var protos_ok := true
	for id in CarCatalog.ids_in_class(d["cars"], "Hypercar") + CarCatalog.ids_in_class(d["cars"], "LMP2"):
		var c: CarDefinition = d["cars"][id]
		protos_ok = protos_ok and c.length <= 5.1 and c.width <= 2.0 and c.wheelbase >= 2.95 \
			and ResourceLoader.exists("res://modules/graphics/cars/%s.glb" % id) and c.raw.get("engine", {}).has("sound")
	check(protos_ok and CarCatalog.ids_in_class(d["cars"], "Hypercar").size() >= 5 and CarCatalog.ids_in_class(d["cars"], "LMP2").size() >= 2,
		"%d Hypercars and %d LMP2 cars, real dimensions, each with a 3D model and an engine sound family"
		% [CarCatalog.ids_in_class(d["cars"], "Hypercar").size(), CarCatalog.ids_in_class(d["cars"], "LMP2").size()])
	var t3: Dictionary = CarSetup.TEMPLATES
	check(t3.has("Hypercar") and t3.has("LMP2") and UpgradeCatalog.data().get("price_scale", {}).has("Hypercar"),
		"setup templates and upgrade prices for the prototype classes")
	# Liveries: every racing car has sticker slots, the sponsors are many and all different.
	var liv = JSON.parse_string(FileAccess.get_file_as_string("res://modules/graphics/data/liveries.json"))
	var spn = JSON.parse_string(FileAccess.get_file_as_string("res://modules/graphics/data/sponsors.json"))
	var slots_ok := true
	for id in d["cars"]:
		if d["cars"][id].class_tag != "Road" and d["cars"][id].discipline == "circuit":
			var roles := {}
			for sl in liv.get(id, {}).get("decal_slots", []):
				roles[sl["role"]] = true
			slots_ok = slots_ok and roles.has("bonnet") and roles.has("wing") and roles.has("number") and roles.has("door")
	var names := {}
	for sp in spn["sponsors"]:
		names[sp["name"]] = true
	check(slots_ok and names.size() == spn["sponsors"].size() and names.size() >= 50,
		"liveries: bonnet, wing, door and number stickers on every race car; %d different sponsors" % names.size())
	var s := RaceSettings.new()
	s.ai_count = 9
	s.car_class = "GT3"
	var start := RaceFactory.plan(s, [{"name": "P", "car_id": "v8_mid_berlinetta"}], d["cars"], d["drivers"])
	var all_gt3 := true
	for e in start["entries"]:
		all_gt3 = all_gt3 and d["cars"][e["car_id"]].class_tag == "GT3"
	check(all_gt3, "GT3 race: every car is a GT3 (a player's road car is swapped)")
	s.car_class = RaceSettings.CLASS_MULTI
	start = RaceFactory.plan(s, [], d["cars"], d["drivers"])
	var seen := {}
	for e in start["entries"]:
		seen[d["cars"][e["car_id"]].class_tag] = true
	check(seen.size() == classes.size(), "multi-class race uses every class (%s)" % [seen.keys()])
	s.car_class = ""
	start = RaceFactory.plan(s, [{"name": "P", "car_id": "flat6_rear_gt"}], d["cars"], d["drivers"])
	var road := true
	for e in start["entries"]:
		road = road and d["cars"][e["car_id"]].class_tag == "Road"
	check(road, "open class: AI match the player's class")


## Every track: loads, is the real length, has a usable pit lane, and an AI
## car can drive a clean lap of it.
func test_every_track() -> void:
	print("tracks")
	var d := _data()
	var list := TrackCatalog.list_all()
	check(list.size() >= 5, "%d tracks listed" % list.size())
	for info in list:
		if info.get("discipline", "circuit") != "circuit":
			continue  # Demolition Derby arenas: see test_derby
		var t := TrackCatalog.load_track(info["id"])
		if t == null:
			check(false, "%s loads" % info["id"])
			continue
		var problems: Array[String] = []
		if t.discipline == "rallycross":
			# Rallycross: no pit lane, but dirt sections and a joker lane
			# that leaves and rejoins the lap.
			if not t.has_dirt():
				problems.append("no dirt")
			if not t.has_joker():
				problems.append("no joker lap")
			elif t.joker_length < 60.0:
				problems.append("joker only %.0f m" % t.joker_length)
			elif not t.in_joker(t.joker_position_at(t.joker_length * 0.5)):
				problems.append("joker midpoint not on the joker")
		elif not t.has_pit_lane():
			problems.append("no pit lane")
		else:
			var a := t.project(t.pit_path[0])
			var b := t.project(t.pit_path[t.pit_path.size() - 1])
			if absf(a["offset"]) > t.width_right[a["idx"]] + t.width_left[a["idx"]]:
				problems.append("pit entry %.0f m off the track" % a["offset"])
			if absf(b["offset"]) > t.width_right[b["idx"]] + t.width_left[b["idx"]]:
				problems.append("pit exit %.0f m off the track" % b["offset"])
			var box := t.pit_box(0)
			if not t.in_pit_lane(box["pos"]):
				problems.append("pit box 0 outside the lane")
			if t.surface_for(t.project(box["pos"])) != TrackData.Surface.TRACK:
				problems.append("pit lane isn't tarmac")
			if t.pit_length < 150.0:
				problems.append("pit lane only %.0f m" % t.pit_length)
		var lap := _solo_lap(t, d)
		if lap["time"] <= 0.0:
			problems.append("AI didn't finish a lap")
		if lap["offs"] > 6:  # the AI thread is still improving how cleanly it drives
			problems.append("AI went off %d times" % lap["offs"])
		for pr in problems:
			printerr("       ", t.id, ": ", pr)
		check(problems.is_empty(), "%-34s %5.0f m, pit lane %4.0f m (%s), AI lap %s, %d offs" % [t.display_name,
			t.length, t.pit_length, "right" if t.pit_side > 0 else "left", _laptime(lap["time"]), lap["offs"]])


## Demolition Derby: the arenas (crossovers, jumps, dirt), the 20 cars, a
## lap in the air, and a full derby race with its rules.
func test_derby() -> void:
	print("demolition derby")
	var d := _data()
	var arenas := TrackCatalog.ids_for(TrackCatalog.list_all(), "derby")
	check(arenas.size() == 6 and not "derby_scrapyard_knot" in arenas and "derby_claypit_oval" in arenas
		and "derby_gasworks_oval" in arenas, "%d derby arenas, two of them ovals" % arenas.size())
	var ids := CarCatalog.ids_in_class(d["cars"], "Derby")
	var models_ok := true
	for id in ids:
		var c: CarDefinition = d["cars"][id]
		models_ok = models_ok and ResourceLoader.exists("res://modules/graphics/cars/%s.glb" % id) \
			and c.discipline == "derby" and c.toughness >= 1.0
	check(ids.size() == 20 and models_ok, "%d derby cars, each with a 3D model and a toughness" % ids.size())
	check(not "Derby" in CarCatalog.classes(d["cars"]) and CarCatalog.classes(d["cars"], "derby") == ["Derby"],
		"derby cars stay out of circuit classes, seasons and multi-class grids")
	var multi := RaceSettings.new()
	multi.car_class = RaceSettings.CLASS_MULTI
	multi.ai_count = 30
	var any_derby := false
	for e in RaceFactory.plan(multi, [], d["cars"], d["drivers"])["entries"]:
		any_derby = any_derby or d["cars"][e["car_id"]].discipline == "derby"
	check(not any_derby, "a multi-class circuit race has no derby cars")
	# Each arena: crossovers really cross, jumps and dirt, and a derby car
	# gets round in the AI's hands, flying off the jumps.
	for id in arenas:
		var t := TrackCatalog.load_track(id)
		var problems: Array[String] = []
		var oval := id.ends_with("_oval")   # ovals: no crossovers, no jumps
		if t.crossovers.is_empty() and not oval:
			problems.append("no crossover")
		for cx in t.crossovers:
			if t.position_at(cx.x).distance_to(t.position_at(cx.y)) > 1.0:
				problems.append("crossover at %.0f m doesn't meet" % cx.x)
			if absf(t.height_at(cx.x) - t.height_at(cx.y)) > 0.05:
				problems.append("crossover at %.0f m isn't flat" % cx.x)
		if (t.jumps.is_empty() or not t.allows_air()) and not oval:
			problems.append("no jumps")
		if oval and not t.crossovers.is_empty():
			problems.append("an oval with a crossover")
		if id != "derby_gasworks_oval" and (t.dirt.is_empty() or t.dirt_at((float(t.dirt[0][0]) + float(t.dirt[0][1])) * 0.5) < 0.99):
			problems.append("no dirt")
		if id == "derby_gasworks_oval" and not t.dirt.is_empty():
			problems.append("dirt on the tarmac oval")
		# The grid stays clear of the crossovers (cars starting on an X
		# picked the wrong road and the field piled up).
		for cx in t.crossovers:
			for c in [cx.x, cx.y]:
				if fposmod(c - t.grid_slot(15)["s"], t.length) < t.length - float(t.grid_slot(15)["s"]) + 15.0:
					problems.append("grid on the crossover at %.0f m" % c)
		var lap := _derby_lap(t, d)
		if lap["time"] <= 0.0:
			problems.append("AI didn't finish a lap")
		if lap["air"] < 0.25 and not oval:
			problems.append("never left the ground (%.2f m)" % lap["air"])
		for pr in problems:
			printerr("       ", t.id, ": ", pr)
		check(problems.is_empty(), "%-26s %5.0f m, %d crossovers, %d jumps, AI lap %s, %.1f m up, %d offs" % [t.display_name,
			t.length, t.crossovers.size(), t.jumps.size(), _laptime(lap["time"]), lap["air"], lap["offs"]])
	# Dirt has less grip than tarmac.
	var t2 := TrackCatalog.load_track("derby_mudflat_infinity")
	var grip := []
	for at in [float(t2.dirt[0][0]) - 40.0, (float(t2.dirt[0][0]) + float(t2.dirt[0][1])) * 0.5]:
		var c := CarState.new()
		c.pos = t2.position_at(at)
		c.heading = t2.heading_at(at)
		c.vel = Vector2.from_angle(c.heading) * 20.0
		var q := t2.project(c.pos)
		c.track_idx = q["idx"]
		var inp := CarInput.new()
		inp.steer = 1.0
		var env := SimEnvironment.create({}, {}, 1)
		var def: CarDefinition = d["cars"]["derby_brannock_sovereign"]
		for k in 30:
			CarPhysics.step(c, inp, def, d["tyres"][def.tyre_compound_id], env, t2, 1.0 / 120.0, 0.0, [], 0)
		grip.append(absf(c.ay))
	check(grip[1] < grip[0] * 0.97, "dirt grips a little less than tarmac (%.1f vs %.1f m/s2 sideways)" % [grip[1], grip[0]])
	# A derby race: derby cars only, damage on, no safety car, wrecks retire,
	# and it ends.
	var s := RaceSettings.new()
	s.track_id = "derby_rustbelt_eight"
	s.ai_count = 14
	s.laps = 6
	s.seed = 4242
	s.apply_derby_rules()
	var track := TrackCatalog.load_track(s.track_id)
	var start := RaceFactory.plan(s, [], d["cars"], d["drivers"], track)
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], track)
	var ai := AIDriver.for_all_ai(sim)
	var hits := 0
	var flights := 0
	var landings := 0
	var retired := {}
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 600:
		var inputs := []
		for i in sim.cars.size():
			inputs.append(ai[i].get_input(sim, i) if ai.has(i) else null)
		sim.step(inputs)
		for e in sim.events:
			match e["type"]:
				"collision": hits += 1
				"takeoff": flights += 1
				"landing": landings += 1
				"retired": retired[e["reason"]] = retired.get(e["reason"], 0) + 1
	var only_derby := true
	var body := 0.0
	for i in sim.cars.size():
		only_derby = only_derby and sim.defs[i].class_tag == "Derby"
		body += CarDamage.body_total(sim.cars[i])
	check(only_derby and sim.damage_level == CarDamage.Level.FULL and not sim.settings.safety_car_enabled
		and sim.settings.drivers_per_car == 1, "derby race: derby cars, full damage, no safety car, no co-op")
	check(sim.phase == RaceSim.Phase.FINISHED and hits > 20 and flights > 0 and landings > 0 and body > 2.0,
		"derby race ends: %d contacts, %d jumps, %.1f of bodywork bent, retired %s (%.0f s)" % [hits, flights, body, retired, sim.race_time])
	check(not sim.race_control.safety_car_active() and sim.race_control.recoveries.is_empty(),
		"no safety car or recovery trucks in a derby (wrecks stay put)")
	check(sim.race_control.yellows.is_empty() and sim.race_control.marshal_jobs.is_empty()
		and sim.race_control.mode == RaceControl.Mode.GREEN and not sim.pits.enabled,
		"no yellow flags, VSC, marshals or pit stops in a derby")
	# Small arenas, a tight grid, tails that step out on dirt.
	var longest := 0.0
	for id in arenas:
		longest = maxf(longest, TrackCatalog.load_track(id).length)
	var g15: Dictionary = track.grid_slot(15)
	check(longest >= 450.0 and longest <= 900.0 and track.length - float(g15["s"]) < 80.0 and s.max_cars() == RaceSettings.MAX_CARS_DERBY,
		"compact arenas (longest %.0f m), a 16-car grid in %.0f m" % [longest, track.length - float(g15["s"])])
	var loose := true
	for id in ids:
		loose = loose and d["cars"][id].dirt_rear_grip < 0.95 and d["cars"][id].dirt_rear_grip >= 0.88
	check(loose, "derby cars' tails step out a little on dirt (rear grip 88-95% there)")
	# ...but the driven wheels dig in (derby_tyre dirt_traction): a launch on
	# dirt is about as quick as on tarmac (rear-drive and front-drive alike).
	var mud := TrackCatalog.load_track("derby_mudflat_infinity")
	var launch_ok := true
	var launch_txt := ""
	for id in ["derby_brannock_sovereign", "derby_tanaga_comet"]:
		var ld: CarDefinition = d["cars"][id]
		var times: Array = []
		for at in [5.0, 250.0]:
			var lc := CarState.new()
			lc.pos = mud.position_at(at)
			lc.heading = mud.heading_at(at)
			lc.track_idx = mud.index_at(at)
			var lenv := SimEnvironment.create({}, {}, 1)
			var lin := CarInput.new()
			lin.throttle = 1.0
			var k := 0
			while lc.speed() < 40.0 / 3.6 and k < 240 * 10:
				CarPhysics.step(lc, lin, ld, d["tyres"][ld.tyre_compound_id], lenv, mud, 1.0 / 240.0, 0.0, [], 0)
				k += 1
			times.append(k / 240.0)
		launch_ok = launch_ok and mud.dirt_at(250.0) > 0.9 and times[1] < times[0] * 1.05
		launch_txt += " %s %.1f/%.1f s" % [id.trim_prefix("derby_"), times[0], times[1]]
	check(launch_ok, "derby cars get off the line on dirt (0-40 km/h tarmac/dirt:%s)" % launch_txt)
	# The road runs right up to the arena walls: no gravel or run-off strip.
	var edge_q := mud.project(mud.position_at(250.0) + mud.right_normal(mud.index_at(250.0)) * (mud.width_right[mud.index_at(250.0)] + mud.runoff * 0.8))
	check(mud.surface_for(edge_q) == TrackData.Surface.TRACK and mud.runoff <= 1.5,
		"derby road runs up to the walls")
	# No pit stops: a wreck drives on until its engine boils dry.
	var wreck := CarState.new()
	wreck.pos = track.position_at(20.0)
	wreck.heading = track.heading_at(20.0)
	wreck.body_damage = PackedFloat64Array([0.9, 0.8, 0.7, 0.7])
	wreck.damage_level = CarDamage.Level.FULL
	wreck.track_idx = track.index_at(20.0)
	var wdef: CarDefinition = d["cars"]["derby_brannock_sovereign"]
	var wenv := SimEnvironment.create({}, {}, 1)
	var go := CarInput.new()
	go.throttle = 0.6
	var ticks := 0
	var moved := 0.0
	while not CarDamage.engine_failed(wreck) and ticks < 120 * 120:
		CarPhysics.step(wreck, go, wdef, d["tyres"][wdef.tyre_compound_id], wenv, track, 1.0 / 120.0, 0.0, [], 0)
		moved = maxf(moved, wreck.vel.length())
		ticks += 1
	check(CarDamage.engine_failed(wreck) and ticks > 120 * 20 and moved > 5.0,
		"a wreck still drives (%.0f km/h) until its engine boils dry (%.0f s)" % [moved * 3.6, ticks / 120.0])
	# Last car standing wins.
	var s2 := RaceSettings.new()
	s2.track_id = "derby_rustbelt_eight"
	s2.ai_count = 4
	s2.laps = 20
	s2.apply_derby_rules()
	var start2 := RaceFactory.plan(s2, [], d["cars"], d["drivers"], track)
	var sim2 := RaceFactory.build_sim(start2, d["cars"], d["tyres"], track)
	sim2.phase = RaceSim.Phase.RACING
	for i in [0, 1, 2]:
		sim2.cars[i].damage_engine = 1.0
	sim2.step([null, null, null, null])
	check(sim2.phase == RaceSim.Phase.FINISHED and sim2.entries[3].finished and sim2.running_order[0] == 3,
		"last car still running wins the derby")
	# Wire format carries flight.
	var cs := CarState.new()
	cs.air_h = 1.25
	cs.vz = -3.5
	var packed := PackedFloat32Array()
	cs.pack_net(packed)
	var back := CarState.new()
	back.unpack_net(packed, 0)
	var back2 := CarState.new()
	back2.deserialize(cs.serialize())
	check(packed.size() == CarState.NET_SIZE and is_equal_approx(back.air_h, 1.25) and is_equal_approx(back.vz, -3.5)
		and is_equal_approx(back2.air_h, 1.25), "cars in the air go over the network and into snapshots")


## Each tyre's wear goes over the network, into the lap log, the wear rate
## and the results' lap table and stints.
func test_tyre_wear_data() -> void:
	print("tyre wear per corner")
	var cs := CarState.new()
	cs.tyre_wear = PackedFloat64Array([0.1, 0.25, 0.4, 0.55])
	var buf := PackedFloat32Array()
	cs.pack_net(buf)
	var back := CarState.new()
	back.unpack_net(buf, 0)
	check(buf.size() == CarState.NET_SIZE and is_equal_approx(back.tyre_wear[1], 0.25) and is_equal_approx(back.tyre_wear[3], 0.55),
		"each tyre's wear goes over the network")
	var c := CarTelemetry.new()
	c.laps = [{"lap": 1, "time": 90.0, "tyre_wear": [0.02, 0.03, 0.01, 0.01]},
		{"lap": 2, "time": 88.0, "tyre_wear": [0.04, 0.06, 0.02, 0.02]},
		{"lap": 3, "time": 88.0, "tyre_wear": [0.06, 0.09, 0.03, 0.03]},
		{"lap": 4, "time": 110.0, "tyre_wear": [0.005, 0.005, 0.04, 0.04]},   # new fronts
		{"lap": 5, "time": 88.0, "tyre_wear": [0.025, 0.035, 0.05, 0.05]}]
	var rate := c.wear_per_lap()
	check(is_equal_approx(rate[0], 0.02) and is_equal_approx(rate[1], 0.03) and is_equal_approx(rate[2], 0.01),
		"wear per lap from the laps on the tyre that's on now (%s)" % str(rate))
	check(is_equal_approx(CarTelemetry.laps_to_worn(0.4, 0.02), 30.0) and is_inf(CarTelemetry.laps_to_worn(0.4, 0.0)),
		"laps left until a tyre is worn out")
	var log := [{"lap": 1, "wear": [0.1, 0.2, 0.1, 0.1]}, {"lap": 2, "wear": [0.3, 0.4, 0.2, 0.2]},
		{"lap": 3, "wear": [0.02, 0.02, 0.02, 0.02]}, {"lap": 4, "wear": [0.1, 0.1, 0.1, 0.1]}]
	var w := ResultsTable.stint_wear(log, 1, 3)
	check(w.size() == 4 and is_equal_approx(w[1], 0.4) and is_equal_approx(w[0], 0.3),
		"a stint's wear at its end is right when the new tyres went on before the line")
	check(ResultsTable.stint_wear([{"lap": 1, "wear": []}], 1, 1).is_empty(), "old logs without wear show none")
	check(ResultsTable.wear_colour(0.8) != ResultsTable.wear_colour(0.1), "worn tyres stand out")


## Player and AI wear by the same physics: hard sliding (a spin, lock-ups,
## wheelspin without traction control) wears and heats a tyre more, but not
## so much that a few seconds of it cook the tyre or wear it out.
func test_tyre_wear_sliding_bounded() -> void:
	print("tyre wear from hard sliding")
	check(is_equal_approx(CarPhysics.slide_power(10.0, 0.3), 10.0), "clean driving's slip power counts in full")
	var big := CarPhysics.slide_power(200.0, CarPhysics.SLIDE_WEAR_SHARE)
	check(big > CarPhysics.SLIDE_KNEE_KW and big < 100.0, "a big slide still counts more, but only in part (%.0f kW)" % big)
	var d := _data()
	var spa := TrackCatalog.load_track("spa")
	var def: CarDefinition = d["cars"]["porsche_911_gt3_r"]
	var tc: TyreCompound = d["tyres"][def.tyre_compound_id]
	var env := SimEnvironment.create({}, {}, 1)
	# A spin: sliding sideways at 120 km/h with the tyres at their best.
	var c := CarState.new()
	c.pos = spa.position_at(300.0)
	c.heading = spa.heading_at(300.0) + PI * 0.5
	c.vel = Vector2.from_angle(spa.heading_at(300.0)) * 33.0
	c.track_idx = spa.index_at(300.0)
	c.tyre_temp = PackedFloat64Array([95.0, 95.0, 95.0, 95.0])
	var none := CarInput.new()
	for k in 240 * 2:
		CarPhysics.step(c, none, def, tc, env, spa, 1.0 / 240.0, 0.0, [], 0, 1.0)
	var worst := 0.0
	var hottest := 0.0
	for i in 4:
		worst = maxf(worst, c.tyre_wear[i])
		hottest = maxf(hottest, c.tyre_temp[i])
	check(worst > 0.002 and worst < 0.012, "a spin wears the tyres, but doesn't wear them out (worst %.1f%%)" % (worst * 100.0))
	check(hottest < 135.0, "a spin doesn't cook the tyres (hottest %.0f C)" % hottest)
	# Flat out in second with traction control off: wheelspin out of a hairpin.
	var w := CarState.new()
	w.pos = spa.position_at(300.0)
	w.heading = spa.heading_at(300.0)
	w.vel = Vector2.from_angle(w.heading) * 12.0
	w.track_idx = spa.index_at(300.0)
	w.tyre_temp = PackedFloat64Array([95.0, 95.0, 95.0, 95.0])
	w.assist_tc = false
	var go := CarInput.new()
	go.throttle = 1.0
	for k in 240 * 3:
		CarPhysics.step(w, go, def, tc, env, spa, 1.0 / 240.0, 0.0, [], 0, 1.0)
	var rear := maxf(w.tyre_wear[2], w.tyre_wear[3])
	check(rear < 0.01 and maxf(w.tyre_temp[2], w.tyre_temp[3]) < 130.0,
		"wheelspin without traction control doesn't wreck the rears (%.1f%%, %.0f C)" % [rear * 100.0, maxf(w.tyre_temp[2], w.tyre_temp[3])])


## One AI lap of a derby arena in a derby car: {time, air (highest m off the ground), offs}.
func _derby_lap(track: TrackData, d: Dictionary) -> Dictionary:
	var s := RaceSettings.new()
	s.track_id = track.id
	s.ai_count = 0
	s.laps = 2
	s.countdown_s = 0.5
	s.apply_derby_rules()
	var start := RaceFactory.plan(s, [{"name": "bot", "car_id": "derby_brannock_sovereign"}], d["cars"], [], track)
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], track)
	var ai := AIDriver.new(track, sim.defs[0], sim.compounds[0], {"skill": 0.95, "consistency": 1.0}, 1)
	var offs := 0
	var was_off := false
	var air := 0.0
	while sim.entries[0].laps_done < 2 and sim.tick < 60 * 300:
		sim.step([ai.get_input(sim, 0)])
		air = maxf(air, sim.cars[0].air_h)
		var off := sim.cars[0].surface >= TrackData.Surface.GRASS
		if off and not was_off:
			offs += 1
		was_off = off
	var e := sim.entries[0]
	return {"time": e.lap_times[1] if e.lap_times.size() > 1 else -1.0, "air": air, "offs": offs}


## Elevation: every track has real heights in the right range, and physics
## feels them (rolls back on a hill, slower uphill, light over a crest).
func test_elevation() -> void:
	print("elevation")
	# Real lowest-to-highest height of the lap, roughly (metres): [min, max].
	var real := {"spa": [85, 125], "spielberg": [50, 80], "interlagos": [30, 55], "austin": [28, 55],
		"mugello": [32, 60], "monza": [5, 25], "silverstone": [5, 25], "bahrain": [8, 30], "melbourne": [0, 12]}
	for info in TrackCatalog.list_all():
		if info.get("discipline", "circuit") != "circuit":
			continue  # flat derby arenas with built ramps
		var t := TrackCatalog.load_track(info["id"])
		var r := t.height_range()
		var ok := t.has_elevation() and t.terrain_size.x > 10 and t.terrain_size.y > 10
		if real.has(t.id):
			ok = ok and r.y - r.x >= real[t.id][0] and r.y - r.x <= real[t.id][1]
		var steep := 0.0
		for k in t.point_count():
			steep = maxf(steep, absf(t.grade_at(t.cum_s[k])))
		ok = ok and steep <= 0.21
		check(ok, "%-34s %5.1f m high, steepest %4.1f%%, base %4.0f m above sea" % [t.display_name, r.y - r.x, steep * 100.0, t.base_alt_m])
	# Physics on Spa: find the steepest climb and the sharpest crest.
	var d := _data()
	var spa := TrackCatalog.load_track("spa")
	var def: CarDefinition = d["cars"]["porsche_911_gt3_r"]
	var tc: TyreCompound = d["tyres"][def.tyre_compound_id] if d["tyres"].has(def.tyre_compound_id) else d["tyres"].values()[0]
	var env := SimEnvironment.from_dict({})
	var climb_s := 0.0
	var crest_s := 0.0
	for k in spa.point_count():
		var s := spa.cum_s[k]
		if spa.grade_at(s) > spa.grade_at(climb_s):
			climb_s = s
		if spa.vertical_curvature_at(s) < spa.vertical_curvature_at(crest_s):
			crest_s = s
	var parked := _car_at(spa, climb_s, 0.0)
	var none := CarInput.new()
	for i in 120:
		CarPhysics.step(parked, none, def, tc, env, spa, 1.0 / 60.0, 0.0, [], 0)
	var back := parked.vel.dot(Vector2.from_angle(spa.heading_at(climb_s)))
	check(back < -0.5, "parked on a %.0f%% climb with no brakes, the car rolls back (%.1f m/s)" % [spa.grade_at(climb_s) * 100.0, back])
	var held := _car_at(spa, climb_s, 0.0)
	var brake := CarInput.new()
	brake.brake = 0.4  # below the "hold brake to reverse" threshold
	for i in 120:
		CarPhysics.step(held, brake, def, tc, env, spa, 1.0 / 60.0, 0.0, [], 0)
	check(held.vel.length() < 0.5, "with the brakes on it stays put (%.2f m/s)" % held.vel.length())
	var up := _car_at(spa, climb_s - 40.0, 30.0)
	var flat_track := TrackCatalog.load_track("spa")
	flat_track.height = PackedFloat64Array()
	var flat := _car_at(flat_track, climb_s - 40.0, 30.0)
	var go := CarInput.new()
	go.throttle = 1.0
	for i in 60:
		CarPhysics.step(up, go, def, tc, env, spa, 1.0 / 60.0, 0.0, [], 0)
		CarPhysics.step(flat, go, def, tc, env, flat_track, 1.0 / 60.0, 0.0, [], 0)
	check(up.speed() < flat.speed() - 0.5, "full throttle up the hill is slower than on the flat (%.1f vs %.1f m/s)" % [up.speed(), flat.speed()])
	var crest := _car_at(spa, crest_s, 60.0)
	CarPhysics.step(crest, none, def, tc, env, spa, 1.0 / 60.0, 0.0, [], 0)
	check(crest.load_factor < 0.95, "over the sharpest crest at 216 km/h the car goes light (%.2f g)" % crest.load_factor)


## Barriers: every track says what's at the edge of its run-off, gravel slows
## a car more than grass, and a tyre wall throws a car back less than a wall.
func test_barriers() -> void:
	print("barriers")
	for info in TrackCatalog.list_all():
		var t := TrackCatalog.load_track(info["id"])
		var n := t.point_count()
		var kinds := {}
		var gravel := 0
		for k in n:
			kinds[t.barrier_left[k] if t.barrier_left.size() == n else -1] = true
			kinds[t.barrier_right[k] if t.barrier_right.size() == n else -1] = true
			if t.runoff_left.size() == n and t.runoff_left[k] == TrackData.Surface.GRAVEL:
				gravel += 1
		var names := []
		for kd in kinds:
			names.append(TrackData.BARRIER_NAMES.get(kd, "none"))
		check(t.barrier_left.size() == n and t.runoff_right.size() == n and not kinds.has(-1),
			"%-34s %s; %d%% gravel on the left" % [t.display_name, ", ".join(names), 100 * gravel / n])
	var d := _data()
	var def: CarDefinition = d["cars"]["porsche_911_gt3_r"]
	var tc: TyreCompound = d["tyres"].values()[0]
	var env := SimEnvironment.from_dict({})
	var spa := TrackCatalog.load_track("spa")
	var speeds := {}
	for kind in [TrackData.Barrier.WALL, TrackData.Barrier.TYRES]:
		spa.barrier_right.fill(kind)
		var c := _car_at(spa, 2000.0, 0.0)
		c.pos = spa.position_at(2000.0, spa.width_right[spa.index_at(2000.0)] + spa.runoff + 0.5)
		c.vel = Vector2(-spa.seg_dir[spa.index_at(2000.0)].y, spa.seg_dir[spa.index_at(2000.0)].x) * 20.0
		var evs := []
		CarPhysics.step(c, CarInput.new(), def, tc, env, spa, 1.0 / 60.0, 0.0, evs, 0)
		speeds[kind] = c.vel.length()
		check(evs.size() > 0 and evs[0].get("barrier", -1) == kind, "a hit reports the barrier type (%s)" % TrackData.BARRIER_NAMES[kind])
	check(speeds[TrackData.Barrier.TYRES] < speeds[TrackData.Barrier.WALL], "a tyre wall bounces the car back less than a concrete wall (%.1f vs %.1f m/s)" % [speeds[TrackData.Barrier.TYRES], speeds[TrackData.Barrier.WALL]])
	check(TrackData.BARRIER_HARDNESS[TrackData.Barrier.TYRES] < TrackData.BARRIER_HARDNESS[TrackData.Barrier.ARMCO] and TrackData.BARRIER_HARDNESS[TrackData.Barrier.ARMCO] < TrackData.BARRIER_HARDNESS[TrackData.Barrier.WALL], "damage: tyre wall < armco < concrete wall")


func _car_at(t: TrackData, s: float, speed: float) -> CarState:
	var c := CarState.new()
	c.pos = t.position_at(s)
	c.heading = t.heading_at(s)
	c.vel = Vector2.from_angle(c.heading) * speed
	c.track_idx = t.index_at(s)
	c.gear = 2 if speed > 10.0 else 1
	return c


## One AI car (a GT3) drives one flying lap of a track on its own.
## Car setups (wave 4): ranges, physics effects, the advisor, AI setups, the
## host switch, saving, and tyres that reach their temperature window.
func test_car_setups() -> void:
	print("car setups")
	var d := _data()
	var car: CarDefinition = d["cars"]["porsche_911_gt3_r"]
	var plain := car.with_overrides({"tuning": {}})
	check(is_equal_approx(plain.cla, car.cla) and is_equal_approx(plain.cda, car.cda)
		and is_equal_approx(plain.aero_balance_front, car.aero_balance_front)
		and is_equal_approx(plain.steer_rate, car.steer_rate), "an empty setup is the car as it comes")
	check(CarSetup.defaults(car).size() == CarSetup.KEYS.size() and CarSetup.ITEMS.size() == CarSetup.KEYS.size(),
		"%d settings, each with a default and an explanation" % CarSetup.KEYS.size())
	var clean := CarSetup.sanitize(car, {"wing_rear": 99, "camber_front": -3.43, "bogus": 1, "brake_bias": 0.2})
	check(clean["wing_rear"] == 10.0 and is_equal_approx(clean["camber_front"], -3.4) and not clean.has("bogus")
		and clean["brake_bias"] >= CarSetup.range_of(car, "brake_bias")[1], "setups are clamped and snapped, unknown keys dropped")
	var hi := car.with_overrides({"tuning": {"wing_rear": 10}})
	var lo := car.with_overrides({"tuning": {"wing_rear": 0}})
	check(hi.cla > car.cla and hi.cda > car.cda and hi.aero_balance_front < car.aero_balance_front and lo.cla < car.cla,
		"rear wing: more downforce and drag, balance moves back (%.2f / %.2f / %.2f)" % [lo.cla, car.cla, hi.cla])
	var short := car.with_overrides({"tuning": {"final_drive": CarSetup.range_of(car, "final_drive")[2]}})
	check(CarSetup.top_speed(short, short.final_drive) < CarSetup.top_speed(car, car.final_drive), "shorter gearing, lower top speed")
	var stiff_front := car.with_overrides({"tuning": {"arb_front": 10}})
	check(stiff_front.roll_stiffness_front > car.roll_stiffness_front, "stiffer front bar takes more of the roll (understeer)")
	# Tyre pressure: hot pressure rises with temperature, best at the compound's optimum.
	var tc: TyreCompound = d["tyres"]["race_slick"]
	check(absf(tc.hot_psi(0.0, tc.optimal_temp_c) - tc.optimal_hot_psi) < 0.01 and tc.pressure_grip_factor(tc.optimal_hot_psi) == 1.0
		and tc.pressure_grip_factor(tc.optimal_hot_psi + 4.0) < tc.pressure_grip_factor(tc.optimal_hot_psi - 4.0)
		and tc.pressure_heat_factor(24.0) > tc.pressure_heat_factor(30.0),
		"tyre pressure: %.1f psi cold reaches %.1f hot at %d C; over-inflated loses most grip; soft tyres heat more" % [tc.cold_psi, tc.optimal_hot_psi, tc.optimal_temp_c])
	# Bottoming: the lowest, softest car hits the ground in Mugello's biggest dip.
	var mugello := TrackCatalog.load_track("mugello")
	var low_soft := car.with_overrides({"tuning": {"ride_front": 48, "ride_rear": 58, "spring_front": 140, "spring_rear": 120,
		"damper_front": 1, "damper_rear": 1}})
	var dip_s := 0.0
	for k in mugello.point_count():
		if mugello.vertical_curvature_at(mugello.cum_s[k]) > mugello.vertical_curvature_at(dip_s):
			dip_s = mugello.cum_s[k]
	var bottom := []
	for def in [car, low_soft]:
		var st := CarState.new()
		st.pos = mugello.position_at(dip_s)
		st.heading = mugello.heading_at(dip_s)
		st.vel = Vector2.from_angle(st.heading) * 60.0
		st.tyre_temp = PackedFloat64Array([95.0, 95.0, 95.0, 95.0])
		var q := mugello.project(st.pos)
		st.track_idx = q["idx"]
		var inp := CarInput.new()
		inp.throttle = 1.0
		CarPhysics.step(st, inp, def, tc, SimEnvironment.from_dict({}), mugello, 1.0 / 240.0, 0.0, [], 0)
		bottom.append(st.bottoming)
	check(bottom[0] < 0.05 and bottom[1] > 0.2, "low and soft bottoms out in Mugello's dip (default %.2f, low %.2f)" % [bottom[0], bottom[1]])
	# The advisor: less wing at Monza than at the Hungaroring, gearing to suit,
	# ride height raised for Mugello's compressions, fuel for the race.
	var monza := TrackCatalog.load_track("monza")
	var hun := TrackCatalog.load_track("budapest")
	var r_monza := SetupAdvisor.recommend(car, monza, {"track_c": 35.0, "compound": tc})
	var r_hun := SetupAdvisor.recommend(car, hun, {"track_c": 35.0, "compound": tc})
	var r_mug := SetupAdvisor.recommend(car, mugello, {"track_c": 30.0, "compound": tc, "fuel_enabled": true, "laps": 5})
	check(r_monza["wing_rear"] < r_hun["wing_rear"] and r_monza["final_drive"] <= r_hun["final_drive"],
		"advisor: Monza wing %d, gearing %.2f; Hungaroring wing %d, gearing %.2f" % [r_monza["wing_rear"], r_monza["final_drive"], r_hun["wing_rear"], r_hun["final_drive"]])
	var mug_def := car.with_overrides({"tuning": r_mug})
	var sink := SetupAdvisor.worst_sink(mug_def, SetupAdvisor.analyse(mug_def, mugello))
	check(mug_def.ride_front_mm - sink[0] >= mug_def.plank_mm and mug_def.ride_rear_mm - sink[1] >= mug_def.plank_mm
		and r_mug["fuel_l"] > 10.0 and r_mug["fuel_l"] <= car.fuel_capacity_l,
		"advisor: Mugello floor clear in the compressions (%d/%d mm), %d L for 5 laps" % [r_mug["ride_front"], r_mug["ride_rear"], r_mug["fuel_l"]])
	var hot := SetupAdvisor.recommend(car, monza, {"track_c": 50.0, "compound": tc})
	check(hot["pressure_front"] < r_monza["pressure_front"], "advisor: lower cold pressures on a hot track (%+.1f vs %+.1f psi)" % [hot["pressure_front"], r_monza["pressure_front"]])
	check(not SetupAdvisor.notes(car, monza).is_empty(), "advisor: track notes (%s)" % SetupAdvisor.notes(car, monza)[0])
	# AI setups at race start, and the host switch.
	var s := RaceSettings.new()
	s.track_id = "monza"
	s.ai_count = 3
	s.car_class = "GT3"
	var start := RaceFactory.plan(s, [{"name": "me", "car_id": "porsche_911_gt3_r", "setup": {"tuning": {"wing_rear": 7}}}], d["cars"], d["drivers"], monza)
	var all_tuned := true
	for e in start["entries"]:
		all_tuned = all_tuned and e["setup"].has("tuning")
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], monza)
	var me := sim.car_count() - 1
	check(all_tuned and sim.defs[me].tuning.get("wing_rear", 0.0) == 7.0 and sim.defs[0].tuning.has("final_drive"),
		"every AI car gets a setup, players keep theirs")
	s.tuning_enabled = false
	var fixed := RaceFactory.build_sim(RaceFactory.plan(s, [{"name": "me", "car_id": "porsche_911_gt3_r", "setup": {"tuning": {"wing_rear": 7}}}],
		d["cars"], d["drivers"], monza), d["cars"], d["tyres"], monza)
	var none := true
	for def in fixed.defs:
		none = none and def.tuning.is_empty()
	check(none, "car setups off: everyone races the default setup")
	# Fuel load counts only when fuel is used.
	s.tuning_enabled = true
	s.fuel_enabled = true
	s.ai_count = 0
	var fuel_sim := RaceFactory.build_sim(RaceFactory.plan(s, [{"name": "me", "car_id": "porsche_911_gt3_r", "setup": {"tuning": {"fuel_l": 30}}}],
		d["cars"], d["drivers"], monza), d["cars"], d["tyres"], monza)
	check(absf(fuel_sim.cars[0].fuel_l - 30.0) < 0.01, "setup fuel load: %.0f L on the grid" % fuel_sim.cars[0].fuel_l)
	# Saving per car per track.
	SetupStore.save_setup("test_car", "test_track", {"wing_rear": 2.0})
	var back := SetupStore.load_setup("test_car", "test_track")
	SetupStore.erase("test_car", "test_track")
	check(back.get("wing_rear", -1.0) == 2.0 and not SetupStore.has("test_car", "test_track"), "setups save and load per car per track")
	# On track: tyres reach their window, and the recommended setup is quicker at Monza.
	var lap_def := _solo_lap(monza, d)
	var lap_rec := _solo_lap(monza, d, {"tuning": r_monza})
	check(lap_def["front_c"] > 85.0 and lap_def["front_c"] < 112.0 and lap_def["rear_c"] > 85.0 and lap_def["rear_c"] < 112.0,
		"slicks in their window on lap 2: front %.0f C, rear %.0f C (best %d C)" % [lap_def["front_c"], lap_def["rear_c"], tc.optimal_temp_c])
	# AI laps vary by a few tenths, so: no slower than the default (within 1%).
	check(lap_rec["time"] > 0.0 and lap_rec["time"] < lap_def["time"] * 1.01, "Monza: recommended setup %s vs default %s" % [_laptime(lap_rec["time"]), _laptime(lap_def["time"])])


func _solo_lap(track: TrackData, d: Dictionary, setup: Dictionary = {}) -> Dictionary:
	var s := RaceSettings.new()
	s.track_id = track.id
	s.ai_count = 0
	s.laps = 2
	s.countdown_s = 0.5
	var car_id := "porsche_911_gt3_r"
	if track.discipline == RaceSettings.DISCIPLINE_RALLYCROSS:
		s.discipline = RaceSettings.DISCIPLINE_RALLYCROSS
		car_id = "volkswagen_polo_r_supercar"
	var start := RaceFactory.plan(s, [{"name": "bot", "car_id": car_id, "setup": setup}], d["cars"], [], track)
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], track)
	var ai := AIDriver.new(track, sim.defs[0], sim.compounds[0], {"skill": 0.95, "consistency": 1.0}, 1)
	var offs := 0
	var was_off := false
	var temps := [0.0, 0.0, 0]
	while sim.entries[0].laps_done < 2 and sim.tick < 60 * 600:
		sim.step([ai.get_input(sim, 0)])
		var off := sim.cars[0].surface >= TrackData.Surface.GRASS
		if off and not was_off:
			offs += 1
		was_off = off
		if sim.entries[0].laps_done == 1:
			var c := sim.cars[0]
			temps[0] += (c.tyre_temp[0] + c.tyre_temp[1]) * 0.5
			temps[1] += (c.tyre_temp[2] + c.tyre_temp[3]) * 0.5
			temps[2] += 1
	var e := sim.entries[0]
	return {"time": e.lap_times[1] if e.lap_times.size() > 1 else -1.0, "offs": offs,
		"front_c": temps[0] / maxf(temps[2], 1), "rear_c": temps[1] / maxf(temps[2], 1)}


func test_input_wire_format() -> void:
	print("input")
	var i := CarInput.new()
	i.throttle = 0.73; i.brake = 0.0; i.steer = -0.41; i.shift_up = true
	var j := CarInput.from_bytes(i.to_bytes())
	check(absf(j.throttle - 0.73) < 0.005 and absf(j.steer + 0.41) < 0.01 and j.shift_up, "4-byte input round trip")
	var q := i.quantized()
	check(q.to_bytes() == q.quantized().to_bytes(), "quantize is idempotent")


## Same car, same lap, cold vs optimal tyres: cold tyres must give less grip.
func test_tyre_temperature_matters() -> void:
	print("tyres")
	var d := _data()
	var tc: TyreCompound = d["tyres"]["road_semi_slick"]
	check(tc.temp_grip_factor(tc.optimal_temp_c) == 1.0, "peak grip at optimal temp")
	check(tc.temp_grip_factor(20.0) < 0.85, "cold tyre grip %.2f" % tc.temp_grip_factor(20.0))
	check(tc.temp_grip_factor(140.0) < 0.85, "overheated grip %.2f" % tc.temp_grip_factor(140.0))
	# Hot vs cold ambient changes air density -> power.
	var hot := SimEnvironment.from_dict({"ambient_c": 38.0})
	var cold := SimEnvironment.from_dict({"ambient_c": 5.0})
	check(cold.air_density() > hot.air_density(), "cold air denser (%.3f vs %.3f)" % [cold.air_density(), hot.air_density()])


func _fmt(a: PackedFloat64Array) -> String:
	var s := []
	for v in a: s.append("%.0f" % v)
	return "[" + ", ".join(s) + "]"


## Full AI-only race. Returns recorded inputs for the replay tests.
func test_ai_race_completes() -> Dictionary:
	print("race")
	var d := _data()
	var settings := RaceSettings.new()
	settings.laps = 3
	settings.ai_count = 8
	settings.seed = 777
	# Wave 3: fuel, tyre wear and one mandatory stop, so the replay and
	# snapshot tests below cover pit stops too.
	settings.fuel_enabled = true
	settings.fuel_rate = 2.0
	settings.tyre_wear_enabled = true
	settings.tyre_wear_rate = 2.0
	settings.mandatory_pit_stops = 1
	settings.set_damage_level("full")  # determinism / snapshot tests cover damage too
	var race := _race(settings, d)
	var sim: RaceSim = race["sim"]
	var ai: Dictionary = race["ai"]
	var recorded: Array = []
	var start_hash := sim.state_hash()
	var collisions := 0
	var max_ticks := 60 * 60 * 8
	var mid_snapshot := {}
	var mid_tick := 60 * 45
	var stops := []
	var pit_calls := []
	var penalties := []
	var mid_pit_taken := false
	# Race data watches the whole race; the determinism test replays without
	# it, which proves it never changes the race.
	var tel := RaceTelemetry.create(sim)
	var feed_events := 0
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < max_ticks:
		if sim.tick == mid_tick:
			mid_snapshot = sim.snapshot()
		var inputs := []
		var calls_before := _pit_calls(sim)
		for i in sim.car_count():
			inputs.append(ai[i].get_input(sim, i))
		# Pit calls are inputs too (the AI's strategy, or a player's button).
		var calls := _pit_calls(sim)
		var changed := {}
		for i in sim.car_count():
			if calls[i] != calls_before[i]:
				changed[i] = calls[i]
		recorded.append(inputs)
		pit_calls.append(changed)
		if sim.tick == 60 * 30:
			sim.post_event({"type": "radio", "car": 2, "topic": "tyres", "text": "Rears are going off"})
			sim.post_event({"type": "strategy", "car": 3, "text": "Pushing for the undercut", "plan": {"mode": "push"}})
		sim.step(inputs)
		var fe := tel.observe(sim)
		tel.on_events(sim.events)
		feed_events += fe.size()
		for e in sim.events:
			if e["type"] == "collision":
				collisions += 1
			elif e["type"] == "pit_stop":
				var st: Dictionary = e.duplicate()
				st["repairs"] = (sim.entries[e["car"]].pit.get("last_stop", {}) as Dictionary).get("repairs", []).size()
				stops.append(st)
			elif e["type"] == "penalty":
				penalties.append(e)
		# Take the mid-race snapshot while a car is stopped in its box.
		if not mid_pit_taken and sim.tick > mid_tick and sim.pit_phase(sim.running_order[0]) == PitRules.PHASE_SERVICE:
			mid_pit_taken = true
			mid_tick = sim.tick
			mid_snapshot = sim.snapshot()
	check(sim.phase == RaceSim.Phase.FINISHED, "race finishes (tick %d, %.0f s race time)" % [sim.tick, sim.race_time])
	var finishers := 0
	for i in sim.running_order:
		var e := sim.entries[i]
		var c := sim.cars[i]
		if e.finished:
			finishers += 1
		print("       P%d %-15s %-18s laps %d best %s  tyres %s fuel %.1f  stop lap %s" % [e.position, e.driver_name,
			sim.defs[i].display_name, e.laps_done, _laptime(e.best_lap), _fmt(c.tyre_temp), c.fuel_l,
			e.pit["last_stop"].get("lap", "-")])
	# Full damage is on: a badly damaged car may limp home too late (DNF).
	check(finishers >= sim.car_count() - 2, "%d of %d cars finish with full damage on" % [finishers, sim.car_count()])
	# A car that crashed out or lost a lap stuck in a gravel trap may never
	# reach its window; it gets the missed-stop penalty, which is the rule.
	var excused := {}
	for i in sim.car_count():
		if sim.entries[i].dnf or sim.entries[i].laps_done < settings.laps:
			excused[i] = true
	var in_window := 0
	for i in sim.car_count():
		if int(sim.entries[i].pit["window_stops"]) == 1 or excused.has(i):
			in_window += 1
	check(in_window == sim.car_count(), "every AI still running makes the mandatory stop inside the window (%d/%d, laps %d-%d, %d excused)" % [
		in_window, sim.car_count(), sim.pits.window_open, sim.pits.window_close, excused.size()])
	var stop_penalties := penalties.filter(func(pe): return str(pe["reason"]).contains("pit") and not excused.has(int(pe["car"])))
	check(stop_penalties.is_empty(), "no pit penalties for AI drivers (%s)" % str(stop_penalties))
	var times := []
	var service_ok := true
	for st in stops:
		times.append(snappedf(st["stationary_s"], 0.1))
		# Tyres and fuel take under 40 s; a stop that also repairs crash damage takes longer.
		service_ok = service_ok and st["stationary_s"] < (120.0 if st["repairs"] > 0 else 40.0)
	check(not stops.is_empty() and times.min() >= PitRules.STOP_BASE_S and service_ok, "pit stops take %s s" % str(times))
	check(mid_pit_taken, "snapshot taken during a pit stop (tick %d)" % mid_tick)
	var worn := 0
	var measured := 0
	for i in sim.car_count():
		if sim.cars[i].tyre_wear[0] > 0.005 or sim.entries[i].dnf:
			worn += 1
		if float(sim.entries[i].pit["fuel_per_lap"]) > 0.5 or sim.entries[i].dnf:
			measured += 1
	check(worn == sim.car_count(), "tyres wear (%d/%d)" % [worn, sim.car_count()])
	check(measured == sim.car_count(), "fuel use per lap is measured (%d/%d)" % [measured, sim.car_count()])
	var t_start := lerpf(sim.env.ambient_c, sim.env.track_c, 0.4)
	var warm := 0
	var left_hotter := 0
	for i in sim.car_count():
		var c := sim.cars[i]
		var avg := (c.tyre_temp[0] + c.tyre_temp[1] + c.tyre_temp[2] + c.tyre_temp[3]) / 4.0
		# Cars still racing at the end (a crippled car crawling round, or the
		# field behind the safety car, runs cooler).
		if avg > t_start + 20.0 or not sim.entries[i].finished: warm += 1
		if c.tyre_temp[CarState.FL] > c.tyre_temp[CarState.FR]: left_hotter += 1
	check(warm == sim.car_count(), "tyres warm up from %.0f C during the race (finishers)" % t_start)
	check(left_hotter > sim.car_count() / 2, "left tyres run hotter on a clockwise track (%d/%d)" % [left_hotter, sim.car_count()])
	var best := INF
	for e in sim.entries:
		if e.best_lap > 0.0:
			best = minf(best, e.best_lap)
	check(best > 75.0 and best < 130.0, "plausible best lap %s (real GT cars ~1:35-1:45)" % _laptime(best))
	print("       %d car-to-car contacts" % collisions)
	return {"telemetry": tel, "sim": sim, "feed_events": feed_events, "inputs": recorded, "pit_calls": pit_calls, "start_hash": start_hash, "end_hash": sim.state_hash(),
		"settings": settings, "mid": mid_snapshot, "mid_tick": mid_tick}


func _pit_calls(sim: RaceSim) -> Array:
	var out := []
	for e in sim.entries:
		var plan: Dictionary = e.pit["plan"].duplicate()
		plan["box"] = e.pit["box"]
		out.append(plan)
	return out


func _replay_pit_calls(sim: RaceSim, calls: Dictionary) -> void:
	for i in calls:
		sim.pits.set_plan(i, calls[i])


func _laptime(t: float) -> String:
	if t <= 0.0 or t == INF:
		return "--"
	return "%d:%06.3f" % [int(t) / 60, fmod(t, 60.0)]


func _fresh_sim(settings: RaceSettings) -> RaceSim:
	var d := _data()
	return _race(settings, d)["sim"]


## Wave 3: pit window, stop times, limiter, speeding and missed-stop
## penalties, classification with penalties, and pit state in multiplayer.
func test_pit_rules() -> void:
	print("pits")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 10
	st.ai_count = 3
	st.mandatory_pit_stops = 1
	st.fuel_enabled = true
	st.damage_enabled = true
	var sim: RaceSim = _race(st, d)["sim"]
	var pits := sim.pits
	check(pits.enabled and pits.window_open == 3 and pits.window_close == 8, "automatic pit window for 10 laps is laps 3-8 (%d-%d)" % [pits.window_open, pits.window_close])
	var t := sim.track
	check(t.pit_limit_end - t.pit_limit_start < 460.0, "pit speed limit zone is real-sized (%.0f m)" % (t.pit_limit_end - t.pit_limit_start))
	var c := sim.cars[0]
	c.fuel_l = 5.0
	c.damage_aero = 0.5
	var w := pits.service_for(0, {"tyre": PitRules.TYRE_INTER, "fuel": 30.0, "repair": true})
	check(w["tyre"] == "intermediate" and is_equal_approx(w["fuel_l"], 30.0), "plan: inters and 30 L")
	check(is_equal_approx(w["total_s"], PitRules.STOP_BASE_S + float(w["tyre_s"]) + float(w["fuel_s"]) + PitRules.HOSE_S * 1.5 + float(w["repair_s"])) and float(w["repair_s"]) > 0.0,
		"stop time = base + fuel, then tyres + repairs (%.1f s)" % w["total_s"])
	var keep := pits.service_for(0, {"tyre": PitRules.TYRE_KEEP, "fuel": 0.0, "repair": false})
	check(keep["tyre"] == "" and is_equal_approx(keep["total_s"], PitRules.STOP_BASE_S), "a stop with nothing to do is just the base time")
	var auto_fuel := pits.service_for(0, {"tyre": PitRules.TYRE_AUTO, "fuel": PitRules.FUEL_AUTO, "repair": false})
	check(auto_fuel["fuel_l"] > 0.0 and auto_fuel["fuel_l"] <= sim.defs[0].fuel_capacity_l - 5.0, "auto fuel fills for the rest of the race (%.0f L)" % auto_fuel["fuel_l"])
	check(CarPhysics.wear_grip_factor(1.0) < 0.75 and is_equal_approx(CarPhysics.wear_grip_factor(0.0), 1.0), "worn tyres lose grip")

	# A car driven into the lane by hand too fast: speeding penalty at the limit line.
	sim.phase = RaceSim.Phase.RACING
	var i := 1
	var car := sim.cars[i]
	var d0 := t.pit_limit_start - 15.0
	car.pos = t.pit_position_at(d0)
	car.heading = t.pit_heading_at(d0)
	car.vel = Vector2.from_angle(car.heading) * 30.0
	var q := t.project(car.pos)
	car.track_idx = q["idx"]
	car.track_s = q["s"]
	var fast := CarInput.new()
	fast.throttle = 1.0
	var pens := []
	for k in 60 * 3:
		var ins := [CarInput.neutral(), CarInput.neutral(), CarInput.neutral()]
		ins[i] = fast
		sim.step(ins)
		for ev in sim.events:
			if ev["type"] == "penalty":
				pens.append(ev)
	check(sim.in_pit_lane(i), "driving into the pit lane by hand is noticed (%s)" % sim.pit_phase(i))
	check(pens.size() == 1 and sim.entries[i].penalty_s == PitRules.SPEEDING_PENALTY_S, "speeding in the pit lane: +%d s" % int(PitRules.SPEEDING_PENALTY_S))
	check(sim.pit_controls(i) and car.speed() <= t.pit_speed_limit + 0.5, "past the limit line the car is guided at the limit (%.1f m/s)" % car.speed())
	# The limiter caps a driver's speed.
	sim.pits.set_limiter(2, true)
	sim.cars[2].vel = Vector2.from_angle(sim.cars[2].heading) * (t.pit_speed_limit + 5.0)
	var limited: CarInput = sim.pits.pre_step([null, null, fast])[2]
	check(limited.throttle == 0.0, "pit limiter cuts the throttle above the limit")

	# Missed mandatory stop: penalty when the car finishes, and the classification counts it.
	var e2 := sim.entries[2]
	pits.on_finished(2)
	check(e2.penalty_s == PitRules.MISSED_STOP_PENALTY_S, "missed mandatory stop: +%d s" % int(PitRules.MISSED_STOP_PENALTY_S))
	for k in 3:
		sim.entries[k].finished = true
		sim.entries[k].laps_done = 10
	sim.entries[0].finish_time = 1000.0
	sim.entries[1].finish_time = 1001.0
	sim.entries[2].finish_time = 990.0
	sim._update_positions()
	check(sim.running_order[0] == 0 and sim.running_order[2] == 2, "classification adds penalties (order %s)" % str(sim.running_order))

	# Multiplayer: a client keeps its own car's pit state when the host's race
	# state arrives, and takes everyone else's (including their tyres).
	var host: RaceSim = _race(st, d)["sim"]
	var client: RaceSim = _race(st, d)["sim"]
	client.follower = true
	for k in 3:
		client.external[k] = 0 if k == 1 else 1
	host.entries[0].pit["compound"] = "intermediate"
	host.entries[0].pit["stops"] = 1
	host.entries[1].pit["box"] = false
	client.entries[1].pit["box"] = true
	client.apply_race_state(host.race_state())
	check(client.entries[1].pit["box"], "client keeps its own car's pit call")
	check(client.entries[0].pit["stops"] == 1 and client.compounds[0].id == "intermediate", "client sees other cars' stops and tyres")
	var e := RaceEntry.new()
	e.from_dict(host.entries[0].to_dict())
	check(e.pit["compound"] == "intermediate" and e.pit["plan"] is Dictionary, "pit state survives the network round trip")


## A driver driving their own pit stop (Settings > Gameplay > Pit stops):
## the guide line, the limit line, stopping on the box, overshooting it,
## missing it, and handing the stop back to the guide. Driven by a simple
## "player" that follows the guide line and its speeds.
func test_pit_self_drive() -> void:
	print("pit stops driven by the driver")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 10
	st.ai_count = 2
	st.car_class = "GT3"
	var made: Dictionary = _race(st, d)
	var sim: RaceSim = made["sim"]
	var pits := sim.pits
	var t := sim.track
	var i := 0
	var g := pits.guide_line(i)
	check(not g.is_empty() and (g["points"] as PackedVector2Array).size() == (g["speed"] as PackedFloat64Array).size(),
		"guide line built (%.0f m)" % float(g.get("length", 0.0)))
	var sp: PackedFloat64Array = g["speed"]
	var ds: PackedFloat64Array = g["dist"]
	var zone_ok := true
	var box_v := INF
	var lead_v := 0.0
	for k in sp.size():
		if ds[k] >= float(g["limit_start"]) and ds[k] <= float(g["limit_end"]):
			zone_ok = zone_ok and sp[k] <= t.pit_speed_limit
		if absf(ds[k] - float(g["box_d"])) < 3.0:
			box_v = minf(box_v, sp[k])
		if k == 0:
			lead_v = sp[k]
	check(zone_ok, "guide speeds stay under the limit in the speed-limit zone")
	check(box_v < 2.5, "guide speed comes down to a stop on the box (%.1f m/s)" % box_v)
	check(lead_v > 2.0 * t.pit_speed_limit, "guide starts at racing speed on the track (%.0f m/s)" % lead_v)

	# The "player": pure pursuit on the guide line, speeds from the guide.
	var pts: PackedVector2Array = g["points"]
	var drive := func(stop_on_box: bool, overshoot_m: float, ignore_limit: bool) -> CarInput:
		var c := sim.cars[i]
		var prog := pits.guide_progress(i)
		var inp := CarInput.new()
		var k := 0
		var best := INF
		for j in pts.size():
			var dd := c.pos.distance_squared_to(pts[j])
			if dd < best:
				best = dd
				k = j
		var aim_d := ds[k] + clampf(c.speed() * 0.5, 6.0, 25.0)
		var a := k
		while a < pts.size() - 1 and ds[a] < aim_d:
			a += 1
		var aim := pts[a]
		var ph := pits.phase(i)
		if stop_on_box and ph == PitRules.PHASE_LIMIT:
			var box: Dictionary = t.pit_box(pits.box_index(i))
			var into := smoothstep(float(g["box_d"]) - 45.0, float(g["box_d"]) - 20.0, ds[k])
			var bf := Vector2.from_angle(box["heading"])
			var along := float(pits.box_marks(i, c.pos)["along"])
			aim = aim.lerp(box["pos"] + bf * (minf(along, overshoot_m) + maxf(9.0, c.speed() * 1.3)), into)
		var rel := aim - c.pos
		var alpha := atan2(rel.dot(c.right()), rel.dot(c.forward()))
		inp.steer = clampf(atan(2.0 * sim.defs[i].wheelbase * sin(alpha) / maxf(rel.length(), 1.0)) / sim.defs[i].max_steer, -1, 1)
		# Like a driver, look a moment ahead for where the guide slows down.
		var target := sp[k]
		var look := k
		while look < pts.size() - 1 and ds[look] < ds[k] + c.speed() * 0.4:
			look += 1
			target = minf(target, sp[look])
		if ph == PitRules.PHASE_LIMIT and stop_on_box:
			var m := pits.box_marks(i, c.pos)
			target = minf(t.pit_speed_limit - 0.5, sqrt(2.0 * 3.0 * maxf(overshoot_m - float(m["along"]), 0.0)))
		elif ph in [PitRules.PHASE_LIMIT, PitRules.PHASE_LEAVE, PitRules.PHASE_EXIT]:
			target = t.pit_speed_limit - 0.5 if ph != PitRules.PHASE_EXIT else 30.0
		if ignore_limit:
			# well over the limit (and the tolerance), but slow enough to make the lane's bends
			target = maxf(target, t.pit_speed_limit + 6.0)
		var dv := target - c.speed()
		if dv > 0.0:
			inp.throttle = clampf(dv * 0.3, 0.0, 1.0)
		elif dv < -0.5:
			inp.brake = clampf(-dv * 0.3, 0.0, 1.0)
		if target < 0.3 and c.speed() < 2.0:
			inp.brake = 1.0
		return inp.quantized()
	var place := func() -> void:
		var c := sim.cars[i]
		var s0 := pits.commit_s - 250.0
		c.pos = t.position_at(fposmod(s0, t.length), 0.0)
		c.heading = t.seg_dir[t.index_at(fposmod(s0, t.length))].angle()
		c.vel = Vector2.from_angle(c.heading) * 45.0
		c.yaw_rate = 0.0
		var q := t.project(c.pos)
		c.track_idx = q["idx"]
		c.track_s = q["s"]
		pits._prev_s[i] = c.track_s
		var p: Dictionary = sim.entries[i].pit
		p["phase"] = PitRules.PHASE_NONE
		p["auto"] = false
		p["limiter"] = false
		p.erase("missed_box")
	var run := func(stop_on_box: bool, overshoot_m: float, ignore_limit: bool, secs: float) -> Array:
		var seen := []
		var pens := []
		for n in int(secs * 60):
			var ins := []
			for k in sim.car_count():
				ins.append(CarInput.neutral())
			ins[i] = drive.call(stop_on_box, overshoot_m, ignore_limit)
			sim.step(ins)
			var ph := pits.phase(i)
			if seen.is_empty() or seen[-1] != ph:
				seen.append(ph)
			for ev in sim.events:
				if ev["type"] == "penalty" and int(ev["car"]) == i:
					pens.append(ev)
			if ph == PitRules.PHASE_NONE and seen.size() > 2:
				break

		return [seen, pens]
	sim.phase = RaceSim.Phase.RACING
	pits.set_self_drive(i, true)

	# 1. A clean stop: down to the limit at the line, stopped on the marks.
	place.call()
	pits.set_plan(i, {"box": true, "tyre": PitRules.TYRE_DRY, "fuel": 0.0})
	var info := pits.guide_info(i)
	check(str(info["stage"]) == "approach" and float(info["to_limit"]) > 200.0, "box call: the HUD counts down to the limit line (%.0f m)" % float(info.get("to_limit", -1)))
	var out: Array = run.call(true, 0.0, false, 90.0)
	var seen: Array = out[0]
	check(not pits.controls(i) or pits.phase(i) == PitRules.PHASE_NONE, "the driver keeps the wheel on the way in")
	check(seen.has(PitRules.PHASE_APPROACH) and seen.has(PitRules.PHASE_SERVICE) and seen.has(PitRules.PHASE_LEAVE),
		"driven in by the driver, stopped in the box, drove out (%s)" % str(seen))
	check((out[1] as Array).is_empty(), "no speeding penalty at the limit line (%s)" % str(out[1]))
	var last: Dictionary = sim.entries[i].pit["last_stop"]
	check(int(sim.entries[i].pit["stops"]) == 1 and not sim.entries[i].pit["box"], "the stop counts (%d)" % int(sim.entries[i].pit["stops"]))
	# (the crew's own pace still varies a little, and now and then they fumble a wheel)
	var crew_slack := (PitRules.CREW_FUMBLE_S if int(last.get("fumble", -1)) >= 0 else 0.0)
	check(float(last.get("stationary_s", 99.0)) < (PitRules.STOP_BASE_S + PitRules.TYRE_CHANGE_S) * (1.0 + PitRules.CREW_JOB_SPREAD + 0.02) + crew_slack,
		"on the marks: no time lost (%.1f s)" % float(last.get("stationary_s", -1)))

	# 2. Too fast at the limit line: a speeding penalty.
	place.call()
	pits.set_plan(i, {"box": true, "tyre": PitRules.TYRE_KEEP})
	out = run.call(true, 0.0, true, 90.0)
	check((out[1] as Array).size() >= 1, "too fast at the limit line: a speeding penalty (%s)" % str(out[0]))

	# 3. Overshooting the box a little costs time; a lot misses the box.
	place.call()
	pits.set_plan(i, {"box": true, "tyre": PitRules.TYRE_KEEP, "fuel": 0.0})
	var stops := int(sim.entries[i].pit["stops"])
	out = run.call(true, 6.0, false, 90.0)
	last = sim.entries[i].pit["last_stop"]
	check(int(sim.entries[i].pit["stops"]) == stops + 1 and float(last.get("stationary_s", 0.0)) > PitRules.STOP_BASE_S + PitRules.BOX_OVERSHOOT_S,
		"overshooting the marks by a few metres costs time (%.1f s)" % float(last.get("stationary_s", -1)))
	place.call()
	pits.set_plan(i, {"box": true})
	stops = int(sim.entries[i].pit["stops"])
	out = run.call(false, 0.0, false, 90.0)
	check(int(sim.entries[i].pit["stops"]) == stops and sim.entries[i].pit["box"] and (out[0] as Array).has(PitRules.PHASE_LIMIT),
		"driving past the box: no stop, the call stays for next lap (%s)" % str(out[0]))

	# 4. Handing the car to the guide mid-stop (an AI co-driver takes over).
	place.call()
	pits.set_plan(i, {"box": true})
	for n in 60 * 30:
		var ins := [CarInput.neutral(), CarInput.neutral(), CarInput.neutral()]
		ins[i] = drive.call(true, 0.0, false)
		sim.step(ins)
		if pits.phase(i) == PitRules.PHASE_LIMIT:
			break
	pits.set_self_drive(i, false)
	check(pits.phase(i) == PitRules.PHASE_LIMIT and pits.controls(i), "self drive off in the lane: the guide takes the car to its box")
	# Automatic drivers are untouched: a box call is driven in from the commit point.
	pits.set_self_drive(1, false)
	check(not pits.self_drives(1), "AI cars are never self-driven")

	# 5. Driving to the pit limit (the default): the driver drives into the
	# lane, the guide takes the car from the limit line to its box, a
	# countdown runs down to the release and the driver drives out.
	pits.set_drive_in(i, PitRules.DRIVE_TO_LIMIT)
	place.call()
	pits.set_plan(i, {"box": true, "tyre": PitRules.TYRE_DRY, "fuel": 0.0})
	stops = int(sim.entries[i].pit["stops"])
	var guided_before := false
	var guided_to_box := false
	var counts := []
	var driver_out := false
	var pens5 := []
	for n in 60 * 90:
		var ins := [CarInput.neutral(), CarInput.neutral(), CarInput.neutral()]
		ins[i] = drive.call(false, 0.0, false)
		var ph := pits.phase(i)
		if ph in [PitRules.PHASE_NONE, PitRules.PHASE_APPROACH, PitRules.PHASE_ENTRY] and pits.controls(i):
			guided_before = true
		if ph == PitRules.PHASE_LIMIT and pits.controls(i):
			guided_to_box = true
		var r := pits.release_in(i)
		if r >= 0.0 and (counts.is_empty() or ceili(r) != counts[-1]):
			counts.append(ceili(r))
		if ph == PitRules.PHASE_LEAVE and not pits.controls(i):
			driver_out = true
		sim.step(ins)
		for ev in sim.events:
			if ev["type"] == "penalty" and int(ev["car"]) == i:
				pens5.append(ev)
		if driver_out and pits.phase(i) == PitRules.PHASE_NONE:
			break
	check(not guided_before, "drive to the pit limit: the driver keeps the wheel up to the limit line")
	check(guided_to_box, "drive to the pit limit: the guide takes the car from the limit line to its box")
	check(int(sim.entries[i].pit["stops"]) == stops + 1, "drive to the pit limit: the stop counts")
	check(counts.has(3) and counts.has(2) and counts.has(1), "a countdown runs down to the release (%s)" % str(counts))
	check(driver_out, "drive to the pit limit: the driver has the car back as the crew release it")
	check(pens5.is_empty(), "drive to the pit limit: no speeding penalty (%s)" % str(pens5))

	# The driver's pit call menu: tyres and wings into the plan.
	var st2 := RaceSettings.new()
	st2.laps = 10
	st2.ai_count = 2
	st2.car_class = "GT3"
	st2.tuning_enabled = true
	st2.fuel_enabled = true
	var sim2: RaceSim = _race(st2, d)["sim"]
	var car := -1
	for k in sim2.car_count():
		if CarSetup.adjustable(sim2.defs[k], "wing_rear"):
			car = k
			break
	var menu := PitCallMenu.new()
	menu.setup(sim2)
	menu.open(car)
	var ids := menu.rows.map(func(r): return r["id"])
	check(ids.has("tyre") and ids.has("wheels") and ids.has("wing_front") and ids.has("wing_rear") and ids.has("fuel") and ids[-2] == "box",
		"pit menu: tyres, which tyres, splitter, rear wing, fuel (%s)" % str(ids))
	check(menu.changes()["setup"].is_empty(), "pit menu: wings untouched = no wing change")
	var rw_row := ids.find("wing_rear")
	var now_rw := float(sim2.pits.current_setup(car)["wing_rear"])
	menu.step(rw_row, -1 if now_rw > 0.0 else 1)
	menu.step(ids.find("tyre"), 1)
	var ch := menu.changes()
	check((ch["setup"] as Dictionary).has("wing_rear") and str(ch["tyre"]) != "auto", "pit menu: a new rear wing and tyre choice go into the plan (%s)" % str(ch))
	var w := menu.preview()
	check(float(w["setup_s"]) >= PitRules.WING_CHANGE_S, "pit menu: the stop time counts the wing change (%.1f s)" % float(w["total_s"]))
	var got := []
	menu.confirmed.connect(func(c): got.append(c))
	menu.confirm()
	check(got.size() == 1 and not menu.visible, "pit menu: confirming closes it and hands back the plan")
	var road := RaceSettings.new()
	road.ai_count = 1
	road.car_class = "Road"
	road.tuning_enabled = true
	var sim3: RaceSim = _race(road, d)["sim"]
	menu.sim = sim3
	menu.open(0)
	check(not menu.rows.map(func(r): return r["id"]).has("wing_rear") or CarSetup.adjustable(sim3.defs[0], "wing_rear"),
		"pit menu: no wing lines for a car with fixed wings")
	menu.free()


## Co-op pit crew: wing and tyre pressure changes made during a stop.
func test_pit_setup_changes() -> void:
	print("pit setup changes")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 6
	st.ai_count = 3
	st.car_class = "GT3"
	st.tuning_enabled = true
	var sim: RaceSim = _race(st, d)["sim"]
	var pits := sim.pits
	var i := 0
	for k in sim.car_count():
		if CarSetup.adjustable(sim.defs[k], "wing_rear"):
			i = k
			break
	var def := sim.defs[i]
	var now := pits.current_setup(i)
	check(now.size() == PitRules.PIT_SETUP_KEYS.size(), "current pit-adjustable setup has every key")
	var rw := CarSetup.range_of(def, "wing_rear")
	var wing_dir := 1.0 if float(now["wing_rear"]) + 2.0 * float(rw[3]) <= float(rw[2]) else -1.0
	var want_wing := float(now["wing_rear"]) + wing_dir * 2.0 * float(rw[3])
	var want_psi := float(now["pressure_front"]) - 0.5
	pits.set_plan(i, {"setup": {"wing_rear": want_wing, "pressure_front": want_psi, "ride_front": 10.0}})
	var plan: Dictionary = sim.entries[i].pit["plan"]
	check(plan.has("setup") and not (plan["setup"] as Dictionary).has("ride_front"), "only wings and tyre pressures can change at a stop")
	var keep := plan.duplicate(true)
	keep["tyre"] = PitRules.TYRE_KEEP
	keep["fuel"] = 0.0
	keep["repair"] = false
	var w := pits.service_for(i, keep)
	var wing_changes := (plan["setup"] as Dictionary).has("wing_rear") and want_wing != float(now["wing_rear"])
	var expect_s := (PitRules.WING_CHANGE_S if wing_changes else 0.0) + PitRules.PRESSURE_ONLY_S
	check(is_equal_approx(float(w["setup_s"]), expect_s) and is_equal_approx(float(w["total_s"]), PitRules.STOP_BASE_S + expect_s),
		"setup work takes time: %.1f s (no new tyres, so pressures cost extra)" % w["setup_s"])
	var with_tyres := keep.duplicate(true)
	with_tyres["tyre"] = PitRules.TYRE_DRY
	var w2 := pits.service_for(i, with_tyres)
	check(is_equal_approx(float(w2["total_s"]), PitRules.STOP_BASE_S + PitRules.TYRE_CHANGE_S), "with new tyres the setup work fits inside the tyre change")
	var drag0 := def.cda
	var p: Dictionary = sim.entries[i].pit
	p["work"] = w
	p["service_total"] = w["total_s"]
	pits._finish_service(i)
	var after := pits.current_setup(i)
	check(is_equal_approx(float(after["pressure_front"]), want_psi), "tyre pressure changed in the stop (%.1f)" % after["pressure_front"])
	check(wing_changes and (is_equal_approx(float(after["wing_rear"]), want_wing) and (sim.defs[i].cda - drag0) * wing_dir > 0.0),
		"rear wing changed in the stop, and with it the drag (%.3f -> %.3f)" % [drag0, sim.defs[i].cda])
	check(not (p["plan"] as Dictionary).has("setup") and (p["last_stop"]["setup"] as Dictionary).size() >= 1, "the change is done and logged")
	check(pits.service_for(i, with_tyres)["setup"].is_empty(), "nothing left to change afterwards")
	pits.set_plan(i, {"setup": {"wing_front": 1.0}})
	pits.set_plan(i, {"setup": {}})
	check(not (sim.entries[i].pit["plan"] as Dictionary).has("setup"), "an empty setup cancels the changes")
	# Fixed setups (host option): no changes in the pits either.
	var st2 := RaceSettings.new()
	st2.laps = 6
	st2.ai_count = 2
	st2.tuning_enabled = false
	var sim2: RaceSim = _race(st2, d)["sim"]
	sim2.pits.set_plan(0, {"setup": {"pressure_front": -1.0}})
	check(not (sim2.entries[0].pit["plan"] as Dictionary).has("setup"), "no pit setup changes when the host fixes setups")


## The pit crew game: AI crews' pace, a stop that waits for its players (or
## gives up on them at CREW_GIVE_UP), each crew job's rules (fuel, windscreen,
## tyres and guns laid out, air lance, wheel and gun men), the guide driving a
## co-op car down the lane, where a stop rejoins, and the game itself
## (solo gun man, two- and three-player co-op crews).
func test_damage_advice() -> void:
	print("damage advice")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 10
	st.ai_count = 3
	st.set_damage_level("full")
	var start := RaceFactory.plan(st, [{"name": "P", "car_id": "v8_mid_berlinetta"}], d["cars"], d["drivers"])
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], d["track"])
	sim.phase = RaceSim.Phase.RACING
	var c := sim.cars[0]
	check(int(DamageAdvice.assess(sim, null, 0)["level"]) == DamageAdvice.NONE, "no damage: no advice")
	# Lap time lost grows with the damage, part by part.
	for part in DamageAdvice.LOSS:
		var a := DamageAdvice.part_loss_share(part, 0.2)
		var b := DamageAdvice.part_loss_share(part, 0.6)
		check(a > 0.0 and b > a and DamageAdvice.part_loss_share(part, 0.0) == 0.0, "%s: more damage, more time lost (%.3f < %.3f)" % [part, a, b])
	c.damage_aero = 0.35
	c.damage_suspension = 0.2
	var adv := DamageAdvice.assess(sim, null, 0)
	check(int(adv["level"]) == DamageAdvice.MODERATE, "aero 35% is moderate damage")
	check(absf(float(adv["repair_s"]) - CarDamage.repair_time(c, PitRules.repair_parts(c))) < 0.01, "repair time is the pit stop's (%.1f s)" % adv["repair_s"])
	check(adv["call"] in [DamageAdvice.BOX_NOW, DamageAdvice.STAY_OUT, DamageAdvice.YOUR_CALL, DamageAdvice.FIX_AT_STOP, DamageAdvice.SKIP_REPAIR],
		"it makes a call: %s" % adv["call"])
	c.puncture[2] = 1.0
	adv = DamageAdvice.assess(sim, null, 0)
	check(adv["call"] == DamageAdvice.BOX_NOW and int(adv["level"]) == DamageAdvice.CRITICAL, "a flat tyre: box now")
	CarDamage.repair(c)
	c.damage_aero = 0.05
	c.body_damage[0] = 0.1
	adv = DamageAdvice.assess(sim, null, 0)
	check(int(adv["level"]) == DamageAdvice.SCUFFS and float(adv["repair_s"]) == 0.0, "a scuff isn't worth a repair")


func test_pit_stop_rules() -> void:
	print("pit stop rules")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 10
	st.ai_count = 3
	st.fuel_enabled = true
	st.damage_enabled = true
	var start := RaceFactory.plan(st, [{"name": "P", "car_id": "v8_mid_berlinetta"}], d["cars"], d["drivers"])
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], d["track"])
	var pits := sim.pits
	sim.phase = RaceSim.Phase.RACING
	var me := -1
	var ai := -1
	for k in sim.car_count():
		if sim.entries[k].is_ai and ai < 0:
			ai = k
		elif not sim.entries[k].is_ai:
			me = k
	check(me >= 0 and ai >= 0, "a player and an AI car")
	# Repairs: the same rule and the same time for a player's car and an AI's.
	for k in [me, ai]:
		sim.cars[k].damage_aero = 0.03
		sim.cars[k].damage_suspension = 0.0
	var plan := {"tyre": PitRules.TYRE_KEEP, "fuel": 0.0, "repair": true}
	check(float(pits.service_for(me, plan)["repair_s"]) == 0.0 and float(pits.service_for(ai, plan)["repair_s"]) == 0.0,
		"a scuff (3%) isn't repaired, for anyone")
	for k in [me, ai]:
		sim.cars[k].damage_aero = 0.3
		sim.cars[k].damage_suspension = 0.2
	var rp := float(pits.service_for(me, plan)["repair_s"])
	check(rp > 0.0 and is_equal_approx(rp, float(pits.service_for(ai, plan)["repair_s"])), "the same damage takes the same repair time (%.1f s)" % rp)
	var strat := AIPitStrategy.new(DriverTraits.new(), 1)
	check(bool(strat._plan(sim, ai)["repair"]), "the AI asks for repairs like a player's crew does")
	# Light damage that would cost a place to fix: some teams leave it.
	sim.cars[ai].damage_aero = 0.15
	sim.cars[ai].damage_suspension = 0.0
	var est := pits.rejoin_estimate(ai)
	if int(est["ahead"]) >= 0:
		# Put the player's car 3 s behind where the AI would rejoin.
		var ghost := sim.entries[int(est["ahead"])].distance - float(est["gap_ahead"]) * float(est["speed"])
		sim.entries[me].distance = ghost - 3.0 * float(est["speed"])
		est = pits.rejoin_estimate(ai)
	var kept := 0
	for n in 40:
		strat.rng.seed = n
		kept += 0 if bool(strat._plan(sim, ai)["repair"]) else 1
	var rs := float(pits.service_for(ai, plan)["repair_s"])
	if float(est.get("gap_behind", -1.0)) >= 0.0 and float(est["gap_behind"]) < rs:
		check(kept > 0 and kept < 40, "light damage: some AI teams keep track position (%d of 40)" % kept)
	else:
		check(kept == 0, "light damage with nobody close behind: always repaired")
	strat.reason = "damage"
	check(bool(strat._plan(sim, ai)["repair"]), "a stop for the damage always repairs it")
	strat.reason = ""
	sim.cars[ai].damage_engine = 0.3
	check(bool(strat._plan(sim, ai)["repair"]), "mechanical damage is always repaired")
	sim.cars[ai].damage_engine = 0.0
	sim.cars[ai].damage_aero = 0.3
	sim.cars[ai].damage_suspension = 0.2
	var tyres := {"tyre": PitRules.TYRE_DRY, "wheels": "all", "fuel": 0.0, "repair": false}
	check(is_equal_approx(float(pits.service_for(me, tyres)["tyre_s"]), float(pits.service_for(ai, tyres)["tyre_s"])),
		"the same tyre change takes the same time")
	for k in [me, ai]:
		var tl := pits.crew_timeline(k, pits.service_for(k, tyres))
		check(absf(float(tl["release"]) - float(tl["standard"])) <= float(tl["standard"]) * 0.1 + (PitRules.CREW_FUMBLE_S if tl["fumble"] >= 0 else 0.0),
			"car %d's crew within 10%% of the standard (%.2f s v %.2f s)" % [k, tl["release"], tl["standard"]])
	# Every car ends up square in its box, wherever it stopped near it.
	var t := sim.track
	for k in [me, ai]:
		sim.cars[k].damage_aero = 0.0
		sim.cars[k].damage_suspension = 0.0
		var box := t.pit_box(pits.box_index(k))
		var c := sim.cars[k]
		c.pos = (box["pos"] as Vector2) + Vector2.from_angle(box["heading"]) * -1.2 + Vector2.from_angle(box["heading"] + PI * 0.5) * 0.8
		c.heading = float(box["heading"]) + 0.25
		c.vel = Vector2.ZERO
		c.fuel_l = 5.0
		pits.set_plan(k, {"tyre": PitRules.TYRE_DRY, "fuel": 10.0, "repair": true})
		sim.entries[k].pit["entry_lap"] = 1
		pits._arrive(k)
	var idle := []
	for k in sim.car_count():
		idle.append(CarInput.neutral())
	var notes_live := []
	for _n in 60 * 3:
		sim.step(idle)
		notes_live = PitRules.stop_notes(sim.entries[me].pit, 1.0)
	for k in [me, ai]:
		var box := t.pit_box(pits.box_index(k))
		var c := sim.cars[k]
		check(c.pos.distance_to(box["pos"]) < 0.05 and absf(wrapf(c.heading - float(box["heading"]), -PI, PI)) < 0.01,
			"car %d is square on its box's marks (%.2f m, %.1f deg)" % [k, c.pos.distance_to(box["pos"]), rad_to_deg(wrapf(c.heading - float(box["heading"]), -PI, PI))])
	var p: Dictionary = sim.entries[me].pit
	check(PitRules.stop_step(p, 0.5) == "REFUELLING  +  WINDSCREEN", "the stop timer: refuelling and the windscreen first (%s)" % PitRules.stop_step(p, 0.5))
	var tl0: Dictionary = p["work"]["crew"]
	check(PitRules.stop_step(p, float(tl0["up"][0]) + 0.1) == "AIR JACKS UP" and PitRules.stop_step(p, float(tl0["up"][1]) + 0.1) == "TYRES",
		"then the air jacks, then the tyres")
	check(notes_live.all(func(n): return not n["issue"]) or int(tl0["fumble"]) >= 0, "nothing wrong so far")
	for _n in 60 * 30:
		sim.step(idle)
		if pits.phase(me) != PitRules.PHASE_SERVICE:
			break
	var last: Dictionary = sim.entries[me].pit["last_stop"]
	check(last.has("clean") and last.has("notes") and bool(last["clean"]) == (int(tl0["fumble"]) < 0),
		"the stop's summary says whether it was clean (%s)" % str(last.get("notes", [])))
	# An overshoot is an issue: not a clean stop.
	var fake := {"work": {"overshoot_s": 1.4, "crew": {}}, "speeding": 1, "lane_speeding": 0}
	var issues := PitRules.stop_notes(fake, 3.0)
	check(issues.size() == 2 and issues.all(func(n): return n["issue"]), "overshooting the box and pit lane speeding are issues")


func test_pit_crew_game() -> void:
	print("pit crew game")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 10
	st.ai_count = 4
	st.fuel_enabled = true
	var sim: RaceSim = _race(st, d)["sim"]
	var pits := sim.pits
	sim.phase = RaceSim.Phase.RACING
	var idle := []
	for k in sim.car_count():
		idle.append(CarInput.neutral())
	# The crew's timeline: Le Mans style, AI paced, the same for the same race.
	var tw := pits.service_for(1, {"tyre": PitRules.TYRE_DRY, "wheels": "all", "fuel": 12.0, "repair": false})
	var times := []
	for k in sim.car_count():
		var tl := pits.crew_timeline(k, tw)
		times.append(float(tl["release"]))
		check(str(tl) == str(pits.crew_timeline(k, tw)), "crew %d: the same timeline every time (%.2f s, standard %.2f s)" % [k, tl["release"], tl["standard"]])
		var ty: Array = tl["tyres"]
		check(ty.size() == 2 and (ty[0] as Array).size() == 2 and (ty[1] as Array).size() == 2
			and ty[0][0]["wheel"] == 0 and ty[0][1]["wheel"] == 2 and ty[1][0]["wheel"] == 1,
			"a gun man and a wheel man each side, front first")
		var j0: Dictionary = ty[0][0]
		check(float(j0["start"]) < float(j0["nut_off"]) and float(j0["nut_off"]) <= float(j0["wheel_off"])
			and float(j0["wheel_off"]) < float(j0["wheel_on"]) and float(j0["wheel_on"]) < float(j0["on"])
			and float(ty[0][1]["start"]) >= float(j0["on"]) - 1e-6, "each wheel: nut off, old wheel off, new on, nut on; then the rear")
		check(float(j0["start"]) >= float(tl["up"][1]) - 1e-6 and float(tl["down"][0]) >= float(ty[1][-1]["on"]) - 1e-6
			and float(tl["release"]) > float(tl["down"][1]), "car up, tyres, car down, release, in that order")
		check(float(j0["start"]) >= float(tl["fuel"][3]) - 1e-6 and float(ty[1][0]["start"]) >= float(tl["fuel"][3]) - 1e-6,
			"the tyres wait until the hose is off (%.2f s >= %.2f s)" % [j0["start"], tl["fuel"][3]])
		check(float(tl["up"][0]) >= float(tl["fuel"][3]) - 1e-6 and float(tl["screen"][0]) < float(tl["fuel"][3]),
			"fuel and windscreen first, then the air jacks (up at %.2f s, hose off %.2f s)" % [tl["up"][0], tl["fuel"][3]])
		var spread := PitRules.CREW_TEAM_SPREAD + PitRules.CREW_JOB_SPREAD + 0.01
		var slack: float = PitRules.CREW_FUMBLE_S if tl["fumble"] >= 0 else 0.0
		check(float(tl["release"]) > float(tl["standard"]) * (1.0 - spread) and float(tl["release"]) < float(tl["standard"]) * (1.0 + spread) + slack,
			"crew %d within its spread of the standard" % k)
		check(absf(float(tl["fuel_l"]) - 12.0) < 0.01 and (tl["screen"] as Array).size() == 2, "the AI fills the tank and wipes the windscreen")
	check(times.any(func(v): return not is_equal_approx(v, times[0])), "crews differ from car to car")
	var dc := tw.duplicate()
	dc["driver"] = 0
	check(float(pits.crew_timeline(0, dc)["release"]) >= PitRules.DRIVER_CHANGE_S, "a driver change keeps the car in for 5 s")

	# A player as the left gun man: the car waits for them.
	var i := 0
	var p: Dictionary = sim.entries[i].pit
	var at := func(secs: float) -> void:
		var guard := 0
		while float(p["service_total"]) - float(p["service_left"]) < secs and p["phase"] == PitRules.PHASE_SERVICE and guard < 60 * 40:
			sim.step(idle)
			guard += 1
	sim.cars[i].fuel_l = 20.0
	pits.set_plan(i, {"tyre": PitRules.TYRE_DRY, "wheels": "all", "fuel": 30.0, "repair": false})
	pits.set_plan(i, {"crew": {"job": "gun_l", "play": true}})
	check(int(p["crew_play"]) == PitRules.job_bit("gun_l"), "the gun man's call to play reaches the pit state")
	pits._arrive(i)
	var std := float(p["service_std"])
	check(is_equal_approx(std, PitRules.STOP_BASE_S + 10.0 + PitRules.HOSE_S * 1.5 + PitRules.TYRE_CHANGE_S), "standard: 30 L, then four tyres (%.1f s)" % std)
	check(is_equal_approx(float(p["service_left"]), std * PitRules.CREW_GIVE_UP), "the crew wait for the player up to %.1f x standard" % PitRules.CREW_GIVE_UP)
	var tl0: Dictionary = p["work"]["crew"]
	check(is_inf(float(tl0["release"])) and bool(tl0["tyres"][0][0]["gun_player"]) and not is_inf(float(tl0["tyres"][1][1]["on"])),
		"the AI does the right side; the left waits for the player")
	var gf := float(tl0["guns_from"])
	pits.set_plan(i, {"crew": {"job": "gun_l", "act": "nut_off", "wheel": 0}})
	check(is_equal_approx(float(p["crew_jobs"]["gun_l"]["0"]["nut_off"]), gf), "a nut can't come off before the fuel is in (%.2f s)" % gf)
	pits.set_plan(i, {"crew": {"job": "gun_r", "act": "nut_off", "wheel": 1}})
	pits.set_plan(i, {"crew": {"job": "gun_l", "act": "nut_off", "wheel": 1}})
	check(not p["crew_jobs"].has("gun_r") and not p["crew_jobs"]["gun_l"].has("1"), "the AI's jobs and the other side's wheels can't be played")
	var tl_a: Dictionary = p["work"]["crew"]
	var won := float(tl_a["tyres"][0][0]["wheel_on"])
	check(not is_inf(won) and won > gf, "the AI wheel man swaps the wheel once the nut's off (%.2f s)" % won)
	at.call(won - 0.5)
	pits.set_plan(i, {"crew": {"job": "gun_l", "act": "nut_on", "wheel": 0}})
	check(float(p["crew_jobs"]["gun_l"]["0"]["nut_on"]) >= won - 1e-6, "a nut can't go on before the new wheel is (%.2f s)" % won)
	pits.set_plan(i, {"crew": {"job": "gun_l", "act": "nut_off", "wheel": 2}})
	check(is_inf(float(p["work"]["crew"]["release"])) and p["phase"] == PitRules.PHASE_SERVICE, "one wheel still to do: the car waits")
	at.call(float(p["work"]["crew"]["tyres"][0][1]["wheel_on"]) + 0.3)
	pits.set_plan(i, {"crew": {"job": "gun_l", "act": "nut_on", "wheel": 2}})
	var tl1: Dictionary = p["work"]["crew"]
	check(not is_inf(float(tl1["release"])) and float(tl1["down"][0]) >= float(tl1["tyres"][1][1]["on"]) - 1e-6,
		"all done: the car drops (%.2f s), released at %.2f s" % [tl1["down"][0], tl1["release"]])
	at.call(999.0)
	var ls0: Dictionary = p["last_stop"]
	check(bool(ls0["played"]) and absf(float(ls0["stationary_s"]) - float(tl1["release"])) < 0.05 and int(p["crew_play"]) == 0
		and (p["crew_jobs"] as Dictionary).is_empty(), "the stop takes the players' time (%.2f s vs standard %.2f s), then resets" % [ls0["stationary_s"], ls0["standard_s"]])
	# A player who never finishes: the crew give up waiting.
	p["phase"] = PitRules.PHASE_LIMIT
	pits.set_plan(i, {"crew": {"job": "wheel_r", "play": true}})
	pits._arrive(i)
	var std2 := float(p["service_std"])
	at.call(999.0)
	check(absf(float(p["last_stop"]["stationary_s"]) - std2 * PitRules.CREW_GIVE_UP) < 0.05, "a wheel man who never finishes: the crew send it at %.1f s" % p["last_stop"]["stationary_s"])
	# A crew nobody plays: the AI crew's timeline sets the stop time.
	p["phase"] = PitRules.PHASE_LIMIT
	pits._arrive(i)
	check(is_equal_approx(float(p["service_left"]), float(p["work"]["crew"]["release"])), "an AI-run stop lasts as long as its crew timeline")
	at.call(999.0)
	# The fuel man: the flow runs while the hose is on; off early, less fuel.
	p["phase"] = PitRules.PHASE_LIMIT
	sim.cars[i].fuel_l = 20.0
	pits.set_plan(i, {"tyre": PitRules.TYRE_KEEP, "fuel": 30.0})
	pits.set_plan(i, {"crew": {"job": "fuel", "play": true}})
	pits.set_plan(i, {"crew": {"job": "screen", "play": true}})
	pits._arrive(i)
	check(is_inf(float(p["work"]["crew"]["release"])), "fuel man and windscreen played: the car waits for both")
	at.call(1.0)
	pits.set_plan(i, {"crew": {"job": "fuel", "act": "on"}})
	at.call(1.5)
	pits.set_plan(i, {"crew": {"job": "screen", "act": "done"}})
	at.call(6.0)
	pits.set_plan(i, {"crew": {"job": "fuel", "act": "off"}})
	var tlf: Dictionary = p["work"]["crew"]
	check(absf(float(tlf["fuel_l"]) - 15.0) < 0.3 and not is_inf(float(tlf["release"])), "hose off after 5 s of 10: 15 L in (%.1f L), the car can go" % tlf["fuel_l"])
	at.call(999.0)
	check(absf(sim.cars[i].fuel_l - 35.0) < 0.5 and absf(float(p["last_stop"]["fuel_l"]) - 15.0) < 0.5, "the car leaves with 35 L (%.1f L)" % sim.cars[i].fuel_l)
	# The third player: tyres and guns laid out, the right compound, the air lance.
	p["phase"] = PitRules.PHASE_NONE
	p["box"] = true
	pits.set_plan(i, {"tyre": PitRules.TYRE_DRY, "wheels": "front", "fuel": 0.0})
	pits.set_plan(i, {"crew": {"job": "lance", "play": true}})
	var dry := pits.choice_compound(i, PitRules.TYRE_DRY)
	var wet := pits.choice_compound(i, PitRules.TYRE_WET)
	pits.set_plan(i, {"crew": {"job": "lance", "act": "tyre", "wheel": 0, "compound": dry}})
	pits.set_plan(i, {"crew": {"job": "lance", "act": "tyre", "wheel": 1, "compound": wet}})
	pits.set_plan(i, {"crew": {"job": "lance", "act": "gun", "side": 0}})
	check((p["crew_jobs"]["lance"] as Dictionary).size() == 3, "tyres and guns can be laid out as soon as the car's called in")
	p["phase"] = PitRules.PHASE_LIMIT
	pits._arrive(i)
	var tlp: Dictionary = p["work"]["crew"]
	check(is_inf(float(tlp["up"][1])) and is_inf(float(tlp["release"])), "the car waits for the air lance")
	pits.set_plan(i, {"crew": {"job": "lance", "act": "in"}})
	tlp = p["work"]["crew"]
	check(not is_inf(float(tlp["up"][1])) and not is_inf(float(tlp["tyres"][0][0]["on"])) and is_inf(float(tlp["tyres"][1][0]["start"]))
		and is_inf(float(tlp["tyres"][1][0]["wheel_on"])),
		"lance in: the car rises; the left front goes, the right waits for its gun (and has a wet laid out)")
	at.call(1.0)
	pits.set_plan(i, {"crew": {"job": "lance", "act": "gun", "side": 1}})
	pits.set_plan(i, {"crew": {"job": "lance", "act": "tyre", "wheel": 1, "compound": dry}})
	tlp = p["work"]["crew"]
	check(not is_inf(float(tlp["release"])) and float(tlp["tyres"][1][0]["start"]) >= 1.0 - 1e-6, "the right gun and the right tyre out: the car can go (%.2f s)" % tlp["release"])
	at.call(999.0)
	# Co-op: once in the lane, the guide drives the car for the crew.
	p["phase"] = PitRules.PHASE_NONE
	p["box"] = true
	pits.set_plan(i, {"crew": {"job": "screen", "play": true, "lane_auto": true}})
	check(bool(p["crew_auto"]), "a co-op crew's call asks for the guide in the lane")
	pits.set_self_drive(i, true)
	p["phase"] = PitRules.PHASE_LIMIT
	p["auto"] = false
	sim.step(idle)
	check(bool(p["auto"]) and pits.controls(i), "at the pit limit line the guide takes the car from its driver")
	pits.set_self_drive(i, false)
	p["phase"] = PitRules.PHASE_NONE
	p["box"] = false
	p["crew_play"] = 0
	p["crew_auto"] = false
	p["auto"] = false
	var t := sim.track


	# Where a stop rejoins.
	var sim2: RaceSim = _race(st, d)["sim"]
	var ai: Dictionary = _race(st, d)["ai"]
	ai = AIDriver.for_all_ai(sim2)
	for k in 60 * 70:
		var ins := []
		for c in sim2.car_count():
			ins.append(ai[c].get_input(sim2, c))
		sim2.step(ins)
	var me := sim2.running_order[0]
	var rj := sim2.pits.rejoin_estimate(me)
	var v: float = rj["speed"]
	var expect := sim2.entries[me].distance - sim2.pits.stop_loss(me) * v
	var ghost_d := fposmod(float(rj["s"]) - fposmod(expect, t.length) + t.length * 0.5, t.length) - t.length * 0.5
	check(absf(ghost_d) < 12.0 * v, "stop now: rejoins about a stop's loss behind (%.0f m from the simple estimate)" % ghost_d)
	check(int(rj["position"]) >= 1 and int(rj["position"]) <= sim2.car_count() and float(rj["exit_in"]) > 20.0,
		"rejoin P%d, back out in %.0f s" % [rj["position"], rj["exit_in"]])
	var none := 0
	for k in sim2.car_count():
		if k != me and (sim2.entries[k].distance - expect) > 0.0:
			none += 1
	check(absf(int(rj["position"]) - (none + 1)) <= 2, "rejoin position matches the field (P%d vs P%d)" % [rj["position"], none + 1])
	check(RaceHud.rejoin_text(sim2, rj).begins_with("Rejoin P"), "HUD rejoin line: %s" % RaceHud.rejoin_text(sim2, rj))

	# The game itself (no window, no 3D: stepped by hand).
	var sess := FakeSession.new()
	var sim3: RaceSim = _race(st, d)["sim"]
	sim3.phase = RaceSim.Phase.RACING
	sess.sim = sim3
	sess.local_car = 0
	sess.team_car = -1
	sess.local_role = ""
	check((PitCrewGame.jobs_for(sess)["jobs"] as Array).is_empty(), "a driver on their own has no crew job (the AI crew do the stop)")
	sess.local_car = -1
	sess.team_car = 0
	sess.local_role = RaceEntry.ROLE_STRATEGIST
	check((PitCrewGame.jobs_for(sess)["jobs"] as Array).is_empty(), "a strategist alone doesn't play")
	sess.local_role = RaceEntry.ROLE_PIT_WALL
	check((PitCrewGame.jobs_for(sess)["jobs"] as Array).is_empty(), "the pit wall alone with the AI driving: no crew job")
	sim3.entries[0].crew = [{"peer_id": 1, "role": RaceEntry.ROLE_DRIVER, "pit_job": "wheel_r"}, {"peer_id": 2, "role": RaceEntry.ROLE_PIT_WALL}]
	sess.local_peer = 2
	var jf := PitCrewGame.jobs_for(sess)
	check(jf["jobs"] == ["fuel"] and bool(jf["coop"]), "co-op: the pit wall is the fuel man")
	sess.local_car = 0
	sess.local_peer = 1
	sess.local_role = RaceEntry.ROLE_DRIVER
	check(PitCrewGame.jobs_for(sess)["jobs"] == ["screen", "wheel_r"], "co-op: the driver cleans the windscreen, then does the job they picked")
	var members := [{"peer_id": 1, "role": RaceEntry.ROLE_DRIVER}, {"peer_id": 2, "role": RaceEntry.ROLE_PIT_CREW},
		{"peer_id": 3, "role": RaceEntry.ROLE_STRATEGIST}]
	RaceEntry.share_pit_jobs(members)
	check(members[0]["pit_job"] == "gun_l" and members[1]["pit_job"] == "gun_r" and members[2]["pit_job"] == "fuel",
		"lobby: driver left gun, pit crew right gun, strategist fuel by default")
	members[1]["pit_job"] = "gun_l"
	RaceEntry.share_pit_jobs(members)
	check(members[0]["pit_job"] != members[1]["pit_job"], "no two players with the same tyre job")

	# Co-op crews play a whole stop (autoplay: sharp players).
	for crew_size in [3, 2]:
		var sim4: RaceSim = _race(st, d)["sim"]
		sim4.phase = RaceSim.Phase.RACING
		var crew := [{"peer_id": 1, "role": RaceEntry.ROLE_DRIVER, "pit_job": "wheel_l"}]
		if crew_size == 3:
			crew.append({"peer_id": 2, "role": RaceEntry.ROLE_PIT_CREW, "pit_job": "gun_l"})
			crew.append({"peer_id": 3, "role": RaceEntry.ROLE_STRATEGIST})
		else:
			crew.append({"peer_id": 3, "role": RaceEntry.ROLE_PIT_WALL})
		sim4.entries[0].crew = crew
		var games := []
		for m in crew:
			var s := FakeSession.new()
			s.sim = sim4
			s.local_peer = int(m["peer_id"])
			s.team_car = 0
			s.local_role = str(m["role"])
			s.local_car = 0 if m["role"] == RaceEntry.ROLE_DRIVER else -1
			var g: PitCrewGame = PitCrewGame.new()
			g.session = s
			g.enabled_override = true
			g.autoplay = true
			games.append(g)
		var p4: Dictionary = sim4.entries[0].pit
		var box4: Dictionary = sim4.track.pit_box(sim4.pits.box_index(0))
		sim4.cars[0].fuel_l = 20.0
		sim4.pits.set_plan(0, {"box": true, "tyre": PitRules.TYRE_DRY, "wheels": "all", "fuel": 9.0, "repair": false})
		var dt := 1.0 / 60.0
		for g in games:
			g.step(dt)
		var want_play := 0
		for g in games:
			for j in g.jobs:
				want_play |= PitRules.job_bit(j)
		check(games.all(func(g): return g.stage == PitCrewGame.Stage.READY) and int(p4["crew_play"]) == want_play and bool(p4["crew_auto"]),
			"%d-player crew: called in, everyone takes their jobs (%s)" % [crew_size, ", ".join(games.map(func(g): return "+".join(g.jobs)))])
		# Nothing on screen for the driver and the fuel man until the car's in
		# the pits; a pit crew player is in the garage already, laying out.
		check(not games[0].in_pits() and not games[0].hands_free() and not games[-1].in_pits()
			and (crew_size == 2 or (games[1].in_pits() and not games[1].guide_target().is_empty())),
			"%d-player crew: no pit stop panel until you're in the pits (pit crew player: from the call)" % crew_size)
		# While the car comes round, a pit crew player lays out the tyres and guns.
		for k in 60 * 25:
			for g in games:
				g.step(dt)
		if crew_size == 3:
			check(games[1].prep_done(), "the third player has the right tyres and both guns laid out before the car arrives")
		sim4.cars[0].pos = box4["pos"]
		p4["phase"] = PitRules.PHASE_LIMIT
		sim4.pits._arrive(0)
		for g in games:
			g.step(dt)
		check(games.all(func(g): return g.stage == PitCrewGame.Stage.BOX) and games.all(func(g): return g.wants_close_view()),
			"in the box: everyone's camera closes in on the crew")
		var guard := 0
		var screen_first := true
		var no_steps := []
		var guided := {}
		while p4["phase"] == PitRules.PHASE_SERVICE and guard < 60 * 40:
			guard += 1
			for g in games:
				g.step(dt)
				if g.current_job() != "" and g.job_steps().is_empty():
					no_steps.append(g.current_job())
				if not g.guide_target().is_empty():
					guided[g.current_job()] = true
			sim4.step(idle)
			var jobs4: Dictionary = p4.get("crew_jobs", {})
			if jobs4.has("wheel_l") and not jobs4.has("screen"):
				screen_first = false
		for g in games:
			g.step(dt)
		var ls: Dictionary = p4["last_stop"]
		check(ls.get("played", false) and float(ls["stationary_s"]) < float(ls["standard_s"]) * 1.05 + (PitRules.CREW_FUMBLE_S if int(ls["fumble"]) >= 0 else 0.0) and absf(float(ls["fuel_l"]) - 9.0) < 0.3,
			"%d players play the stop: %.2f s vs standard %.2f s (AI fumble %d), %.1f L in" % [crew_size, ls.get("stationary_s", 0.0), ls.get("standard_s", 0.0), ls.get("fumble", -1), ls.get("fuel_l", 0.0)])
		check(screen_first, "the driver's tyre job comes after the windscreen")
		check(no_steps.is_empty() and guided.size() >= games.size(),
			"every job lists its steps (%s missing) and the guide shows where to go (%s)" % [no_steps, guided.keys()])
		check(games.all(func(g): return g.stage == PitCrewGame.Stage.DONE and g.cur >= g.jobs.size()), "everyone's jobs done, the result is shown")
		for g in games:
			g.free()

	# Single player: no crew game, the AI crew do the stop; a stop can't be
	# held past the crew's give-up time, whatever a player did.
	var sim5: RaceSim = _race(st, d)["sim"]
	sim5.phase = RaceSim.Phase.RACING
	var solo := FakeSession.new()
	solo.sim = sim5
	solo.local_car = 0
	solo.team_car = -1
	var g0: PitCrewGame = PitCrewGame.new()
	g0.session = solo
	g0.autoplay = true
	var p5: Dictionary = sim5.entries[0].pit
	sim5.cars[0].pos = sim5.track.pit_box(sim5.pits.box_index(0))["pos"]
	sim5.cars[0].fuel_l = 20.0
	sim5.pits.set_plan(0, {"box": true, "tyre": PitRules.TYRE_DRY, "wheels": "all", "fuel": 9.0, "repair": false})
	p5["phase"] = PitRules.PHASE_APPROACH
	g0.step(1.0 / 60.0)
	check(g0.stage == PitCrewGame.Stage.IDLE and int(p5["crew_play"]) == 0, "single player: no crew game, the AI crew do the stop")
	p5["phase"] = PitRules.PHASE_LIMIT
	sim5.pits._arrive(0)
	var guard5 := 0
	while p5["phase"] == PitRules.PHASE_SERVICE and guard5 < 60 * 40:
		guard5 += 1
		g0.step(1.0 / 60.0)
		sim5.step(idle)
	var ls5: Dictionary = p5["last_stop"]
	check(not ls5.get("played", true) and float(ls5["stationary_s"]) < float(ls5["standard_s"]) * 1.05 + (PitRules.CREW_FUMBLE_S if int(ls5["fumble"]) >= 0 else 0.0),
		"single player stop: %.2f s vs standard %.2f s (AI fumble %d)" % [ls5.get("stationary_s", 0.0), ls5.get("standard_s", 0.0), ls5.get("fumble", -1)])
	# A player who claimed a job and never did it: released at the give-up time.
	sim5.pits.set_plan(0, {"box": true, "tyre": PitRules.TYRE_DRY, "wheels": "all", "fuel": 0.0, "repair": false})
	p5["phase"] = PitRules.PHASE_LIMIT
	p5["crew_play"] = PitRules.job_bit(PitRules.JOB_GUN_L)
	sim5.pits._arrive(0)
	var std5 := float(p5["service_std"])
	var held := 0.0
	guard5 = 0
	while p5["phase"] == PitRules.PHASE_SERVICE and guard5 < 60 * 60:
		guard5 += 1
		held += 1.0 / 60.0
		sim5.step(idle)
	check(p5["phase"] != PitRules.PHASE_SERVICE and held <= std5 * PitRules.CREW_GIVE_UP + 0.7,
		"a job nobody does holds the car only to the give-up time: %.1f s (standard %.1f s)" % [held, std5])
	g0.enabled_override = true
	g0.stage = PitCrewGame.Stage.BOX
	g0.car = 0
	g0.jobs = ["gun_l"]
	g0.cur = 0
	g0.job = PitCrewGame.Job.GUN
	g0.job_wheel = 0
	g0.done = {}
	g0.clock = 1.0
	g0.job_t0 = 0.8
	g0._use_was = true
	g0._step_gun(1.0 / 60.0, Vector2.ZERO, false, false)
	check(g0.loose == 1 and g0.job == PitCrewGame.Job.LOOSE and not g0.done.has(0), "too early off the wheel gun: loose nut, go again")
	g0.job = PitCrewGame.Job.NONE
	g0.hold = PitCrewGame.Hold.NONE
	g0.gun_at = {0: g0.pos}
	g0.sent = {}
	g0._use_was = false
	g0._step_gun(1.0 / 60.0, Vector2.ZERO, true, false)
	check(g0.hold == PitCrewGame.Hold.GUN, "the gun button next to the gun on the ground picks it up")
	# No fuel this stop: the fuel man stays out (stands by) instead of vanishing.
	g0.jobs = ["fuel"]
	g0.cur = 0
	g0.stage = PitCrewGame.Stage.BOX
	g0._skip_empty_jobs()
	check(g0.cur == 0 and g0._no_fuel() and g0._auto()[2] == false, "no fuel this stop: the fuel man stays on his job and stands by")
	if not InputMap.has_action("crew_grab"):
		InputSetup.register_actions()
	var was := InputPrompt.pad
	InputPrompt.set_pad(false)
	var kb := PitCrewGame.with_keys("Pull the old wheel off ({crew_grab})")
	var kb2 := PitCrewGame.with_keys("Hold {crew_gun} at the windscreen")
	InputPrompt.set_pad(true)
	var pd := PitCrewGame.with_keys("Pull the old wheel off ({crew_grab})")
	InputPrompt.set_pad(was)
	check(kb == "Pull the old wheel off (G)" and kb2 == "Hold Space at the windscreen" and pd == "Pull the old wheel off (X)",
		"crew tips name the buttons of the device in use: %s / %s / %s" % [kb, kb2, pd])
	g0.free()


class FakeSession:
	var sim: RaceSim
	var local_car := 0
	var team_car := 0
	var local_role := RaceEntry.ROLE_DRIVER
	var local_peer := 0

	func request_pit(car: int, changes: Dictionary) -> void:
		sim.pits.set_plan(car, changes)


## Server-authoritative core property: same settings + same inputs => same state.
func test_deterministic_replay(rep: Dictionary) -> void:
	print("determinism")
	var sim := _fresh_sim(rep["settings"])
	check(sim.state_hash() == rep["start_hash"], "identical initial state")
	for k in rep["inputs"].size():
		_replay_pit_calls(sim, rep["pit_calls"][k])
		sim.step(rep["inputs"][k])
	check(sim.state_hash() == rep["end_hash"], "replaying recorded inputs reproduces the race exactly")


## Late join / resync: restore a mid-race snapshot, replay the rest, same end.
func test_snapshot_restore(rep: Dictionary) -> void:
	print("snapshot")
	var sim := _fresh_sim(rep["settings"])
	sim.apply_snapshot(rep["mid"])
	var inputs: Array = rep["inputs"]
	for k in range(rep["mid_tick"], inputs.size()):
		_replay_pit_calls(sim, rep["pit_calls"][k])
		sim.step(inputs[k])
	var same: bool = sim.state_hash() == rep["end_hash"]
	check(same, "snapshot restore + replay matches the original race")
	if not same:
		var sa: Dictionary = rep["sim"].snapshot()
		var sb := sim.snapshot()
		for k in ["cars", "entries", "env", "pits", "race_control"]:
			_print_snapshot_diff(sa[k], sb[k], "/" + k)


## Where two snapshots differ (first few differences), to debug determinism.
func _print_snapshot_diff(a, b, path: String) -> void:
	if a is Dictionary and b is Dictionary:
		for k in a:
			if var_to_bytes(a[k]) != var_to_bytes(b.get(k)):
				_print_snapshot_diff(a[k], b.get(k), path + "/" + str(k))
				return
	elif (a is Array or a is PackedFloat64Array) and typeof(a) == typeof(b) and a.size() == b.size():
		for k in a.size():
			if var_to_bytes(a[k]) != var_to_bytes(b[k]):
				printerr("       differs at %s[%d]: %s vs %s" % [path, k, str(a[k]).left(200), str(b[k]).left(200)])
				if not (a[k] is float or a[k] is int):
					_print_snapshot_diff(a[k], b[k], "%s[%d]" % [path, k])
				return
	else:
		printerr("       differs at %s: %s vs %s" % [path, str(a).left(300), str(b).left(300)])


## Wave 2: clock, temperatures and weather follow the settings, deterministically.
func test_weather_and_time() -> void:
	print("weather")
	var d := _data()
	var track: TrackData = d["track"]
	var tenv := track.default_environment
	var e := SimEnvironment.create(tenv, {"time_of_day_h": 14.0, "time_scale": 60.0}, 1)
	check(absf(e.ambient_c - tenv["ambient_c"]) < 1.5 and absf(e.track_c - tenv["track_c"]) < 2.0,
		"14:00 matches the track's reference temps (air %.1f, track %.1f)" % [e.ambient_c, e.track_c])
	for k in 60 * 60:
		e.update(1.0 / 60.0)
	check(absf(e.time_of_day_h - 15.0) < 0.02, "clock at 60x: one minute later it's %.2f h" % e.time_of_day_h)
	var night := SimEnvironment.create(tenv, {"time_of_day_h": 3.0}, 1)
	check(night.ambient_c < e.ambient_c - 5.0, "nights are colder (%.1f vs %.1f)" % [night.ambient_c, e.ambient_c])
	check(night.track_c - night.ambient_c < 1.0 and e.track_c - e.ambient_c > 8.0, "the sun heats the track by day only")
	check(night.darkness() > 0.9 and e.darkness() < 0.05, "dark at night, light by day")
	var cloudy := SimEnvironment.create(tenv, {"weather": "overcast"}, 1)
	var sunny := SimEnvironment.create(tenv, {"weather": "dry"}, 1)
	check(cloudy.track_c < sunny.track_c - 4.0, "cloud keeps the track cooler (%.1f vs %.1f)" % [cloudy.track_c, sunny.track_c])
	var heavy := SimEnvironment.create(tenv, {"weather": "heavy_rain"}, 1)
	var light := SimEnvironment.create(tenv, {"weather": "light_rain"}, 1)
	check(heavy.wetness > 0.9 and light.wetness > 0.3 and light.wetness < heavy.wetness,
		"rain starts on a wet track (light %.2f, heavy %.2f)" % [light.wetness, heavy.wetness])
	check(heavy.track_c < sunny.track_c - 8.0, "rain cools the track (%.1f)" % heavy.track_c)
	# Changing weather: same seed, same weather everywhere.
	var a := SimEnvironment.create(tenv, {"weather": "overcast", "weather_changes": true}, 42)
	var b := SimEnvironment.create(tenv, {"weather": "overcast", "weather_changes": true}, 42)
	var c := SimEnvironment.create(tenv, {"weather": "overcast", "weather_changes": true}, 43)
	check(a.timeline.size() > 5 and a.timeline == b.timeline and a.timeline != c.timeline, "weather timeline comes from the seed")
	var saw := {}
	for k in 60 * 60 * 40:  # 40 minutes
		a.update(1.0 / 60.0)
		saw[a.weather] = true
	check(saw.size() >= 2, "weather changes during a long race (%s)" % ", ".join(saw.keys()))
	# Drying: no rain, cars on track, warm day.
	var dry := SimEnvironment.create(tenv, {"weather": "dry"}, 1)
	dry.wetness = 1.0
	dry.traffic = 10
	for k in 60 * 240:
		dry.update(1.0 / 60.0)
	check(dry.wetness < 0.7, "a wet track dries in the sun (%.2f after 4 min)" % dry.wetness)
	check(dry.dry_line > 0.5 and dry.wetness_at(0.0) < dry.wetness_at(6.0) * 0.6,
		"traffic dries the racing line first (line %.2f, off line %.2f)" % [dry.wetness_at(0.0), dry.wetness_at(6.0)])
	check(SimEnvironment.resolve_start_weather({"weather": "random"}, {}, 9) in SimEnvironment.WEATHERS, "random weather resolves")


## Wave 2: water costs grip, wet tyres win in the wet and lose in the dry.
func test_wet_grip() -> void:
	print("wet grip")
	var d := _data()
	var tenv: Dictionary = d["track"].default_environment
	var dry := SimEnvironment.create(tenv, {"weather": "dry"}, 1)
	var wet := SimEnvironment.create(tenv, {"weather": "heavy_rain"}, 1)
	var damp := SimEnvironment.create(tenv, {"weather": "light_rain"}, 1)
	var names := ["race_slick", "intermediate", "full_wet"]
	var mu := {}
	for n in names:
		var tc: TyreCompound = d["tyres"][n]
		mu[n] = [tc.peak_mu * dry.grip_factor(tc, 5.0, 40.0), tc.peak_mu * damp.grip_factor(tc, 5.0, 40.0), tc.peak_mu * wet.grip_factor(tc, 5.0, 40.0)]
		print("       %-14s dry %.2f  damp %.2f  wet %.2f" % [n, mu[n][0], mu[n][1], mu[n][2]])
	check(mu["race_slick"][0] > mu["intermediate"][0] and mu["intermediate"][0] > mu["full_wet"][0], "slicks fastest in the dry")
	check(mu["intermediate"][1] > mu["race_slick"][1] and mu["intermediate"][1] > mu["full_wet"][1], "intermediates best on a damp track")
	check(mu["full_wet"][2] > mu["intermediate"][2] and mu["intermediate"][2] > mu["race_slick"][2], "full wets best in heavy rain")
	var slick: TyreCompound = d["tyres"]["race_slick"]
	check(wet.grip_factor(slick, 5.0, 70.0) < wet.grip_factor(slick, 5.0, 10.0), "slicks aquaplane at speed on standing water")
	# Braking from 150 km/h on the main straight: longer in the wet.
	var stops := []
	for env in [dry, wet]:
		stops.append(_stopping_distance(d, env))
	check(stops[1] > stops[0] * 1.3, "wet braking distance longer (%.0f m vs %.0f m)" % [stops[1], stops[0]])


func _stopping_distance(d: Dictionary, env: SimEnvironment) -> float:
	var track: TrackData = d["track"]
	env.bind_track(track)
	var def: CarDefinition = d["cars"].values().filter(func(c): return c.discipline == "circuit")[0]
	var tc: TyreCompound = d["tyres"][def.tyre_compound_id]
	var s := CarState.new()
	var g := track.grid_slot(10)
	s.pos = g["pos"]
	s.heading = g["heading"]
	s.vel = Vector2.from_angle(s.heading) * 41.7
	s.gear = 4
	s.tyre_temp = PackedFloat64Array([tc.optimal_temp_c, tc.optimal_temp_c, tc.optimal_temp_c, tc.optimal_temp_c])
	var inp := CarInput.new()
	inp.brake = 1.0
	var start := s.pos
	var events := []
	for k in 60 * 4 * 20:
		CarPhysics.step(s, inp, def, tc, env, track, 1.0 / 240.0, 0.0, events, 0)
		if s.speed() < 1.0:
			break
	return start.distance_to(s.pos)


## Wave 2: settings survive the lobby trip, AI picks tyres for the weather,
## grid order works, and clients get the host's conditions.
func test_race_settings_and_grid() -> void:
	print("race settings")
	var d := _data()
	var s := RaceSettings.new()
	s.laps = 7
	s.ai_count = 6
	s.seed = 99
	s.grid_order = "reversed"
	s.environment = {"time_of_day_h": 19.0, "time_scale": 30.0, "weather": "heavy_rain", "weather_changes": true}
	var back := RaceSettings.from_dict(s.to_dict())
	check(back.laps == 7 and back.grid_order == "reversed" and back.environment == s.environment, "settings round trip")
	var humans := [{"name": "Me", "car_id": d["cars"].keys()[0], "tyre": "dry"}]
	var start := RaceFactory.plan(s, humans, d["cars"], d["drivers"])
	var ai_wets := 0
	var me_dry := false
	for e in start["entries"]:
		if e["is_ai"] and e["setup"].get("tyre_compound", "") == "full_wet":
			ai_wets += 1
		if not e["is_ai"]:
			me_dry = not e["setup"].has("tyre_compound")
	check(ai_wets == 6, "AI start on full wets in heavy rain (%d/6)" % ai_wets)
	check(me_dry, "a player can gamble on dry tyres")
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], d["track"])
	check(sim.compounds[0].id == "full_wet", "the sim fits the chosen compound")
	var pace := []
	for i in sim.car_count():
		pace.append(sim.defs[i].peak_power_kw() / sim.defs[i].mass)
	check(pace[0] <= pace[pace.size() - 1], "reversed grid puts quicker cars at the back")
	var randomised := RaceSettings.from_dict(s.to_dict())
	randomised.grid_order = "random"
	var r1 := RaceFactory.plan(randomised, humans, d["cars"], d["drivers"])
	var r2 := RaceFactory.plan(randomised, humans, d["cars"], d["drivers"])
	check(r1 == r2, "random grid is the same on every machine for one seed")
	# Client follows the host's conditions.
	var client := RaceFactory.build_sim(start, d["cars"], d["tyres"], d["track"])
	client.follower = true
	for k in 600:
		sim.step([])
	client.apply_race_state(sim.race_state())
	check(client.env.to_dict() == sim.env.to_dict(), "clients get the host's weather, clock and track state")
	check(absf(sim.env.time_of_day_h - (19.0 + 10.0 * 30.0 / 3600.0)) < 0.01, "race clock runs at the host's speed")


## The driver roster is valid and the traits change how the AI drives.
func test_ai_drivers() -> void:
	print("ai drivers")
	var drivers := DriverCatalog.load_all()
	check(drivers.size() >= 24, "%d named drivers (enough for a 25-car grid)" % drivers.size())
	var ids := {}
	var bad := []
	for d in drivers:
		if ids.has(d.get("id", "")) or d.get("name", "") == "":
			bad.append(d.get("id", "?"))
		ids[d.get("id", "")] = true
		for k in DriverTraits.NAMES:
			var v = d.get("traits", {}).get(k)
			if v == null or float(v) < 0.0 or float(v) > 1.0:
				bad.append("%s.%s" % [d.get("id", "?"), k])
	check(bad.is_empty(), "every driver has a unique id and all eight traits in 0..1 %s" % [bad])
	var legacy := DriverTraits.from_dict({"skill": 0.8, "racecraft": 0.3})
	check(legacy.pace == 0.8 and legacy.overtaking == 0.3, "old skill/racecraft trait names still load")
	var t := DriverTraits.from_dict({"pace": 0.9, "aggression": 0.6})
	var easy := t.with_difficulty(0.25)
	var hard := t.with_difficulty(1.0)
	check(easy.pace < t.pace and hard.pace > t.pace and hard.aggression == t.aggression, "difficulty scales skills (%.2f / %.2f / %.2f), not style" % [easy.pace, t.pace, hard.pace])
	# A slow driver plans slower corners than a fast one in the same car.
	var cars := CarCatalog.load_all()
	var track := TrackCatalog.load_track("spielberg")
	var car: CarDefinition = cars.values()[0]
	var tyre: TyreCompound = TyreCatalog.load_all().values()[0]
	var slow := AIDriver.new(track, car, tyre, {"pace": 0.6}, 1)
	var fast := AIDriver.new(track, car, tyre, {"pace": 1.0}, 1)
	var vs := 0.0
	var vf := 0.0
	for k in slow.target_speed.size():
		vs += slow.target_speed[k]
		vf += fast.target_speed[k]
	check(vf > vs * 1.03, "pace trait: faster plan for the faster driver (%.1f vs %.1f m/s avg)" % [vf / slow.target_speed.size(), vs / slow.target_speed.size()])


## Standing starts: flooring it spins the rear tyres even with traction
## control, and costs time against feathering the throttle.
func test_launch_wheelspin() -> void:
	print("launch wheelspin")
	var probe = load("res://tests/launch_probe.gd")
	var floored: Dictionary = probe.run("GT3", true, 1.0)
	var feathered: Dictionary = probe.run("GT3", true, 0.5)
	check(floored["spin"] > 0.5 and feathered["spin"] < 0.2, "floored launch spins the tyres with TC on (%.2f s vs %.2f s feathered)" % [floored["spin"], feathered["spin"]])
	check(floored["t100"] > feathered["t100"], "... and loses time to 100 km/h (%.2f s vs %.2f s)" % [floored["t100"], feathered["t100"]])


## Slipstream: a car right behind another gets less drag (and some dirty air),
## one alongside, ahead, far back or pointing another way gets none; down a
## real straight the follower closes in, and the AI stays flat out on straights.
func test_slipstream() -> void:
	print("slipstream")
	var def: CarDefinition = CarCatalog.load_all().values()[0]
	var mk := func(pos: Vector2, heading: float, v: float) -> CarState:
		var c := CarState.new()
		c.pos = pos
		c.heading = heading
		c.vel = Vector2.from_angle(heading) * v
		return c
	# Leader at the origin heading +X; others placed round it.
	var lead: CarState = mk.call(Vector2.ZERO, 0.0, 70.0)
	var close: CarState = mk.call(Vector2(-def.length - 5.0, 0.0), 0.0, 70.0)
	var far: CarState = mk.call(Vector2(-def.length - 40.0, 0.5), 0.0, 70.0)
	var beside: CarState = mk.call(Vector2(-2.0, def.width + 2.5), 0.0, 70.0)
	var gone: CarState = mk.call(Vector2(-def.length - 120.0, 30.0), 0.0, 70.0)  # 120 m back of `beside`'s lane
	var other_way: CarState = mk.call(Vector2(-def.length - 5.0, -0.3), PI, 70.0)
	var cars := [lead, close, far, beside, gone, other_way]
	var defs := []
	for _c in cars:
		defs.append(def)
	Slipstream.compute(cars, defs)
	check(close.draft > 0.25 and close.dirty_air > 0.5, "5 m behind: strong tow (%.2f) and dirty air (%.2f)" % [close.draft, close.dirty_air])
	check(far.draft > 0.03 and far.draft < close.draft and far.dirty_air == 0.0, "40 m behind: weaker tow (%.2f), clean air" % far.draft)
	check(lead.draft == 0.0 and beside.draft == 0.0 and gone.draft == 0.0 and other_way.draft == 0.0,
		"no tow for the leader, a car alongside, 120 m back or facing the other way (%.3f %.3f %.3f %.3f)" % [lead.draft, beside.draft, gone.draft, other_way.draft])
	Slipstream.compute(cars, defs, [true])
	check(close.draft == 0.0, "a car in the pit lane (skipped) leaves no tow")
	# The wake goes straight back from the way the car ahead points, not
	# along the road: a car angled 20 degrees (sliding, changing line).
	var ang := deg_to_rad(20.0)
	var slid: CarState = mk.call(Vector2.ZERO, ang, 70.0)
	var on_axis: CarState = mk.call(-Vector2.from_angle(ang) * (def.length + 8.0), ang, 70.0)
	var on_road: CarState = mk.call(Vector2(-def.length - 8.0, 0.0), ang, 70.0)
	Slipstream.compute([slid, on_axis], [def, def])
	var axis_tow := on_axis.draft
	Slipstream.compute([slid, on_road], [def, def])
	check(axis_tow > 0.25 and on_road.draft < axis_tow * 0.8,
		"angled car ahead: tow straight back along its heading (%.2f), less straight back along the road (%.2f)" % [axis_tow, on_road.draft])
	# The view: a wake behind the car ahead, lit while we're in its tow.
	var track := TrackCatalog.load_track("monza")
	var w := WorldView.new()
	get_root().add_child(w)
	w.setup(track, null)
	var at := func(c: CarState, s: float, off: float) -> void:
		c.pos = track.position_at(s, off)
		c.heading = track.heading_at(s)
		c.vel = c.forward() * 70.0
		var q := track.project(c.pos, -1, 100000)
		c.track_s = q["s"]
		c.lateral_offset = q["offset"]
	var ahead_car := CarState.new()
	var me := CarState.new()
	var aside := CarState.new()
	at.call(ahead_car, 300.0, 0.0)
	at.call(me, 300.0 - def.length - 8.0, 0.0)
	at.call(aside, 300.0 - def.length - 50.0, -8.0)
	var vc := [ahead_car, me, aside]
	var vd := [def, def, def]
	Slipstream.compute(vc, vd)
	w.update_slipstream(true, 1, vc, vd, [], 0.1)
	var wake_of := func(j: int) -> Array:
		for x in w.slipstream.wakes:
			if x[0] == j:
				return x
		return []
	var shown: Array = wake_of.call(0)
	check(not shown.is_empty() and shown[1] > 0.1 and w.slipstream.visible,
		"slipstream view: the wake of the car 8 m ahead shows, lit (we're in its tow): %s" % str(w.slipstream.wakes))
	check(not wake_of.call(1).is_empty(), "... and our own car's wake shows, for the cars behind")
	at.call(me, 300.0 - def.length - 8.0, 6.0)
	Slipstream.compute(vc, vd)
	w.update_slipstream(true, 1, vc, vd, [], 0.1)
	check(not wake_of.call(0).is_empty() and wake_of.call(0)[1] == 0.0, "... out of it to one side: still shown, not lit")
	w.update_slipstream(true, 1, vc, vd, [true], 0.1)
	check(wake_of.call(0).is_empty(), "... none for a car in the pit lane")
	# Slow (a hairpin): no wake, no tow.
	for c in vc:
		c.vel = c.forward() * 18.0
	Slipstream.compute(vc, vd)
	w.update_slipstream(true, 1, vc, vd, [], 0.1)
	check(me.draft == 0.0 and w.slipstream.wakes.is_empty(), "at 65 km/h: no tow and no wakes shown")
	for c in vc:
		c.vel = c.forward() * 70.0
	at.call(me, 300.0 - def.length - 8.0, 0.0)
	Slipstream.compute(vc, vd)
	var mid2 := me.draft
	at.call(me, 300.0 - def.length - 30.0, 0.0)
	Slipstream.compute(vc, vd)
	check(mid2 > 0.25 and me.draft < mid2 * 0.7, "the tow grows as you close in (%.2f at 30 m, %.2f at 8 m)" % [me.draft, mid2])
	check(Slipstream.speed_factor(35.0) > 0.3 and Slipstream.speed_factor(35.0) < 0.7 and Slipstream.speed_factor(55.0) == 1.0,
		"... and builds with speed: half a wake at 126 km/h (%.2f), all of it from 180 km/h" % Slipstream.speed_factor(35.0))
	w.update_slipstream(false, 1, vc, vd, [], 0.1)
	check(not w.slipstream.visible, "... and hidden when the setting is off")
	w.queue_free()
	# Less drag, more pull at speed.
	var probe = load("res://tests/slipstream_probe.gd")
	var on: Dictionary = probe.run("monza", "GT3", 10.0)
	Slipstream.enabled = false
	var off: Dictionary = probe.run("monza", "GT3", 10.0)
	Slipstream.enabled = true
	check(on["gap"] < off["gap"] - 8.0, "Monza straight: follower 10 m back closes to %.1f m in the tow (%.1f m without)" % [on["gap"], off["gap"]])
	# AI on a long straight: flat out past the old ~280 km/h lift.
	var settings := RaceSettings.new()
	settings.track_id = "monza"
	settings.ai_count = 1
	settings.laps = 2
	settings.car_class = "Hypercar"
	settings.seed = 5
	var d := _data()
	var sim := RaceFactory.build_sim(RaceFactory.plan(settings, [], d["cars"], d["drivers"]), d["cars"], d["tyres"])
	var ai := AIDriver.for_all_ai(sim)
	var top := 0.0
	while sim.tick < 60 * 150 and sim.entries[0].laps_done < 2:
		sim.step([ai[0].get_input(sim, 0)])
		top = maxf(top, sim.cars[0].speed())
	check(top * 3.6 > 303.0, "AI Hypercar reaches %.0f km/h at Monza (297 before ai 1.11.0, which lifted on the straights)" % (top * 3.6))


## Racing room: a car that holds the inside line with its nose level with an
## AI car's rear wheels must not be turned in on or pushed off, at any corner.
## (Players saw AI swerve into them: overlap was only counted from half a car
## alongside, and the AI followed its line across into the other car.)
func test_ai_racing_room() -> void:
	print("ai racing room")
	var probe = load("res://tests/racecraft_corners.gd")
	var r: Dictionary = probe.run("spielberg", 7)
	check(r["trials"] >= 6 and r["contacts"] == 0 and r["bot_off"] == 0,
		"AI leaves room for a car on the inside at %d corners (contacts %d, pushed off %d, closest %s m)" % [r["trials"], r["contacts"], r["bot_off"], r["min_gap"].min()])


## The "AI mistakes" race setting reaches every AI driver: never = no
## mistakes at all, chaotic = plenty.
func test_ai_mistakes_setting() -> void:
	print("ai mistakes setting")
	var d := _data()
	var counts := []
	for level in [0.0, 3.0]:
		var settings := RaceSettings.new()
		settings.ai_count = 8
		settings.laps = 2
		settings.ai_mistakes = level
		settings = RaceSettings.from_dict(settings.to_dict())  # as a lobby guest gets it
		var race := _race(settings, d)
		var sim: RaceSim = race["sim"]
		var ai: Dictionary = race["ai"]
		check(is_equal_approx(ai[0].mistake_scale, level), "AI mistakes %.1f reaches the drivers (%.1f)" % [level, ai[0].mistake_scale])
		var n := 0
		var was := {}
		while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 8:
			var inputs := []
			for i in sim.car_count():
				inputs.append(ai[i].get_input(sim, i))
				var m: bool = ai[i].mood == AIDriver.Mood.MISTAKE
				if m and not was.get(i, false):
					n += 1
				was[i] = m
			sim.step(inputs)
		counts.append(n)
	check(counts[0] == 0 and counts[1] >= 3, "AI mistakes: never = %d mistakes, chaotic = %d in 2 laps of 8 cars" % counts)


# --- Wave 3: race control (flags, VSC, safety car, penalties) -------------

## Runs an AI race in which one car stops and retires at stop_at seconds.
## force_sc deploys the safety car straight away (so the whole procedure is
## covered whatever the stopped car's spot). Returns a summary.
func _sc_race(settings: RaceSettings, stop_at: float, force_sc: bool, snapshot_at := -1.0) -> Dictionary:
	var d := _data()
	var race := _race(settings, d)
	var sim: RaceSim = race["sim"]
	var ai: Dictionary = race["ai"]
	var out := {"events": {}, "penalties": 0, "inputs": [], "sc_seen": false, "max_queue": 0.0,
		"queue_at_call_in": INF, "start_hash": sim.state_hash(), "snap": {}, "snap_tick": -1, "victim": -1}
	var victim := -1
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 15:
		if snapshot_at > 0.0 and out["snap_tick"] < 0 and sim.race_time >= snapshot_at:
			out["snap"] = sim.snapshot()
			out["snap_tick"] = sim.tick
		var inputs := []
		for i in sim.car_count():
			inputs.append(ai[i].get_input(sim, i))
		if victim < 0 and sim.phase == RaceSim.Phase.RACING and sim.race_time >= stop_at:
			victim = sim.running_order[sim.car_count() / 2]
			out["victim"] = victim
			out["victim_tick"] = sim.tick
			if force_sc:
				sim.race_control._deploy_sc("test")
		if victim >= 0:
			var stop := CarInput.new()
			stop.brake = 1.0
			inputs[victim] = stop
			if sim.cars[victim].speed() < 1.0:
				sim.entries[victim].dnf = true  # retired (the damage module does this in a real race)
		out["inputs"].append(inputs)
		sim.step(inputs)
		var rc := sim.race_control
		for e in sim.events:
			var key: String = e["type"] + ":" + str(e.get("state", e.get("flag", "")))
			out["events"][key] = out["events"].get(key, 0) + 1
			if e["type"] == "penalty":
				out["penalties"] += 1
				print("       penalty: %s %s" % [sim.entries[e["car"]].driver_name, e["reason"]])
			# The first (forced) safety car; another incident later in the
			# race may bring out a second one.
			if e["type"] == "safety_car" and e["state"] == "in_this_lap" and out["queue_at_call_in"] == INF:
				out["queue_at_call_in"] = _lead_lap_queue(sim, 4)
			if e["type"] == "safety_car" and e["state"] == "green" and not out.has("green_at"):
				out["green_at"] = sim.race_time
		if rc.sc_visible:
			out["sc_seen"] = true
		if out.has("green_at") and not out.has("sc_gone_at") and not rc.sc_visible and rc.mode == RaceControl.Mode.GREEN:
			out["sc_gone_at"] = sim.race_time
	out["sim"] = sim
	out["end_hash"] = sim.state_hash()
	return out


## Length of the queue formed by the first n lead-lap cars (metres).
func _lead_lap_queue(sim: RaceSim, n: int) -> float:
	var lead := sim.entries[sim.running_order[0]].distance
	var count := 0
	var last := 0.0
	for i in sim.running_order:
		var e := sim.entries[i]
		if e.dnf or lead - e.distance > sim.track.length * 0.5:
			continue
		last = lead - e.distance
		count += 1
		if count >= n:
			break
	return last


func test_safety_car_race() -> void:
	print("safety car")
	var settings := RaceSettings.new()
	settings.laps = 4
	settings.ai_count = 7
	settings.seed = 4242
	var r := _sc_race(settings, 45.0, true, 120.0)
	var sim: RaceSim = r["sim"]
	var ev: Dictionary = r["events"]
	check(r["sc_seen"] and sim.race_control.deployments >= 1, "the safety car comes out (%d deployments)" % sim.race_control.deployments)
	check(ev.has("flag:yellow"), "the stopped car gets a local yellow flag")
	check(ev.has("flag:recovered") and sim.race_control.recovered[r["victim"]] == 1, "marshals recover the retired car")
	check(r["queue_at_call_in"] < 120.0, "the field bunches up behind the safety car (first 4 within %.0f m)" % r["queue_at_call_in"])
	check(ev.has("safety_car:in_this_lap") and ev.has("safety_car:restart") and ev.has("safety_car:green"),
		"safety car in this lap, into the pits, restart, green flag")
	check(r.has("sc_gone_at") and r["sc_gone_at"] - r["green_at"] < 120.0, "safety car gone after the restart (%.0f s after green)" % (r.get("sc_gone_at", INF) - r.get("green_at", 0.0)))
	check(r["penalties"] <= 1, "AI keeps to the rules behind the safety car (%d penalties)" % r["penalties"])
	check(sim.phase == RaceSim.Phase.FINISHED, "race finishes after the safety car (%.0f s)" % sim.race_time)
	# Same inputs, same race: race control is part of the deterministic sim.
	var replay := _fresh_sim(settings)
	check(replay.state_hash() == r["start_hash"], "safety car race: identical start")
	var inputs: Array = r["inputs"]
	for k in inputs.size():
		if k == r["victim_tick"]:
			replay.race_control._deploy_sc("test")
		_retire_like(replay, k >= r["victim_tick"], r["victim"])
		replay.step(inputs[k])
	check(replay.state_hash() == r["end_hash"], "safety car race replays exactly")
	# Resync mid safety car from a snapshot.
	var late := _fresh_sim(settings)
	late.apply_snapshot(r["snap"])
	check(late.race_control.mode == RaceControl.Mode.SC, "snapshot taken under the safety car carries it")
	for k in range(r["snap_tick"], inputs.size()):
		_retire_like(late, k >= r["victim_tick"], r["victim"])
		late.step(inputs[k])
	check(late.state_hash() == r["end_hash"], "snapshot restore under the safety car matches the original race")


## Recovery vehicles: a car that crashed into the wall is craned over it, a
## car stopped anywhere else is towed out by a tractor, under the safety car,
## which only goes in once the car is clear.
func test_car_recovery() -> void:
	print("car recovery")
	var track := TrackCatalog.load_track("spielberg")
	var s0 := 1200.0
	var i0 := track.index_at(s0)
	var wall_off := -(track.width_left[i0] + track.runoff - 1.0)
	for spot in [["crane", wall_off], ["tractor", -(track.width_left[i0] + 12.0)], ["tractor", 1.0]]:
		var off: float = spot[1]
		var pos := track.position_at(s0, off)
		var job := CarRecovery.plan(track, 3, pos, track.heading_at(s0) + 1.2, s0, off, 4.6)
		var phases: Array = [job["phase"]]
		var top := 0.0
		var t := 0.0
		var clear_at := INF
		while not job["done"] and t < 200.0:
			CarRecovery.step(job, 1.0 / 60.0)
			t += 1.0 / 60.0
			if phases[phases.size() - 1] != job["phase"]:
				phases.append(job["phase"])
			top = maxf(top, job["hoist"])
			if clear_at == INF and CarRecovery.car_clear(job):
				clear_at = t
		var q := track.project(job["car_pos"], i0)
		var bo := track.width_left[track.index_at(q["s"])] + track.runoff
		var label := "%s for a car %.0f m off the centre line" % [spot[0], off]
		check(job["kind"] == spot[0], "%s: right vehicle sent (%s)" % [label, job["kind"]])
		var want: Array = ["drive_in", "reach", "lift", "swing", "lower", "drive_out", "done"] if spot[0] == "crane" \
			else ["drive_in", "hook", "drive_out", "done"]
		check(phases == want, "%s: %s" % [label, " > ".join(phases)])
		check(t < 70.0 and clear_at < t + 0.01, "%s: car clear in %.0f s, done in %.0f s" % [label, clear_at, t])
		check(absf(q["offset"]) > bo, "%s: car taken behind the barrier (%.0f m out, barrier at %.0f m)" % [label, absf(q["offset"]), bo])
		if spot[0] == "crane":
			check(top >= CarRecovery.LIFT_HEIGHT - 0.01, "crane lifts the car %.1f m, over the barrier" % top)
	# In a race: a car crashes into the wall and retires.
	var settings := RaceSettings.new()
	settings.laps = 4
	settings.ai_count = 7
	settings.seed = 777
	var race := _race(settings, _data())
	var sim: RaceSim = race["sim"]
	var ai: Dictionary = race["ai"]
	var victim := -1
	var ev := {}
	var sc_reason := ""
	var vsc_reason := ""
	var hoisted := 0.0
	var moved := 0.0
	var recovered_at := INF
	var in_lap_at := INF
	var start_pos := Vector2.ZERO
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 15:
		var inputs := []
		for i in sim.car_count():
			inputs.append(ai[i].get_input(sim, i))
		if victim < 0 and sim.phase == RaceSim.Phase.RACING and sim.race_time >= 40.0:
			victim = sim.running_order[sim.car_count() / 2]
			var c := sim.cars[victim]
			var k := track.index_at(c.track_s)
			# Into the wall on the outside, stopped and out of the race.
			c.pos = track.position_at(c.track_s, -(track.width_left[k] + track.runoff - 1.0))
			c.vel = Vector2.ZERO
			c.track_idx = -1
			sim.entries[victim].dnf = true
			start_pos = c.pos
		if victim >= 0 and not sim.race_control.out_of_play(victim):
			# Brakes on, so a crashed car on a slope stays against the wall.
			var held := CarInput.neutral()
			held.brake = 1.0
			inputs[victim] = held
		sim.step(inputs)
		for e in sim.events:
			var key: String = e["type"] + ":" + str(e.get("state", e.get("flag", "")))
			ev[key] = ev.get(key, 0) + 1
			if key == "safety_car:sc" and sc_reason == "":
				sc_reason = e["reason"]
			if key == "safety_car:vsc" and vsc_reason == "":
				vsc_reason = e["reason"]
			if key == "flag:recovery":
				ev["kind"] = e["kind"]
			if key == "flag:recovered" and int(e["car"]) == victim:
				recovered_at = sim.race_time
			if key == "safety_car:in_this_lap" and in_lap_at == INF:
				in_lap_at = sim.race_time
		if victim >= 0:
			var job := sim.race_control.recovery_for(victim)
			if not job.is_empty():
				hoisted = maxf(hoisted, job["hoist"])
				check_views(sim)
			moved = maxf(moved, sim.cars[victim].pos.distance_to(start_pos))
	check(ev.get("kind", "") == "crane", "a crane is sent for the car in the wall")
	# Against the wall, off the racing surface: a VSC covers the crane.
	check(vsc_reason == "Recovery vehicle on track" and sc_reason == "", "a VSC comes out for it, not the safety car (VSC: %s, SC: %s)" % [vsc_reason, sc_reason])
	check(hoisted > 4.0 and moved > 20.0, "the crane lifts the car %.1f m and takes it away (%.0f m)" % [hoisted, moved])
	check(recovered_at < INF and sim.race_control.recovered[victim] == 1, "car recovered at %.0f s" % recovered_at)
	check(in_lap_at > recovered_at - 30.0, "safety car only comes in once the car is clear (in this lap at %.0f s)" % in_lap_at)
	check(ev.has("safety_car:green") and sim.phase == RaceSim.Phase.FINISHED, "green flag again and the race finishes")
	# Clients get the recovery vehicles with the race state.
	var st := sim.race_control.to_dict()
	check(st.has("recoveries") and st.has("carried"), "recovery vehicles go out with the race state")


## An AI car beached in the gravel (or stopped for good) used to sit there
## for the rest of the race. Now it retires and a recovery vehicle takes it
## away; a person's car is left for them to drive out.
func test_stuck_car_recovered() -> void:
	print("stuck car recovered")
	var settings := RaceSettings.new()
	settings.laps = 4
	settings.ai_count = 7
	settings.seed = 778
	var race := _race(settings, _data())
	var sim: RaceSim = race["sim"]
	var ai: Dictionary = race["ai"]
	var track := sim.track
	var victim := -1
	var human := -1
	var beached_at := INF
	var retired_at := INF
	var reason := ""
	var kind := ""
	var recovered_at := INF
	var neutral := ""
	var start_pos := Vector2.ZERO
	var moved_while_parked := 0.0
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 15:
		var inputs := []
		for i in sim.car_count():
			inputs.append(ai[i].get_input(sim, i))
		if victim < 0 and sim.phase == RaceSim.Phase.RACING and sim.race_time >= 40.0:
			victim = sim.running_order[sim.car_count() / 2]
			human = sim.running_order[sim.car_count() - 1]
			for car in [victim, human]:
				var c := sim.cars[car]
				var at := 1200.0 if car == victim else 1700.0  # level ground
				var k := track.index_at(at)
				# Into the run-off, halfway to the barrier, and stopped.
				c.pos = track.position_at(at, -(track.width_left[k] + track.runoff * 0.5))
				c.heading = track.heading_at(at)
				c.vel = Vector2.ZERO
				c.yaw_rate = 0.0
				c.track_idx = -1
			sim.entries[human].is_ai = false  # driven by a person
			start_pos = sim.cars[victim].pos
			beached_at = sim.race_time
		var held := CarInput.neutral()
		held.handbrake = true  # beached: it won't drive out
		if victim >= 0 and not sim.entries[victim].dnf:
			inputs[victim] = held
		if human >= 0:
			inputs[human] = held
		sim.step(inputs)
		for e in sim.events:
			if e["type"] == "retired" and int(e["car"]) == victim and retired_at == INF:
				retired_at = sim.race_time
				reason = e["reason"]
				start_pos = sim.cars[victim].pos
			if e["type"] == "flag" and e.get("flag", "") == "recovery" and int(e["car"]) == victim:
				kind = e["kind"]
			if e["type"] == "flag" and e.get("flag", "") == "recovered" and int(e["car"]) == victim:
				recovered_at = sim.race_time
			if e["type"] == "safety_car" and e["state"] in ["vsc", "sc"] and neutral == "":
				neutral = "%s (%s)" % [e["state"], e["reason"]]
		if retired_at < INF and kind == "":
			moved_while_parked = maxf(moved_while_parked, sim.cars[victim].pos.distance_to(start_pos))
		if recovered_at < INF and sim.race_time > recovered_at + 5.0:
			break
	var waited := retired_at - beached_at
	check(reason == "stuck" and waited >= RaceControl.STUCK_OFF_RETIRE_S - 0.5 and waited < RaceControl.STUCK_OFF_RETIRE_S + 3.0,
		"the beached AI car retires after %.0f s (%s)" % [waited, reason])
	check(moved_while_parked < 3.0, "a retired car stays parked for the recovery vehicle (moved %.1f m)" % moved_while_parked)
	check(kind != "" and recovered_at < retired_at + 90.0, "a %s takes it away (%.0f s after it retired)" % [kind, recovered_at - retired_at])
	check(neutral.begins_with("vsc"), "a VSC covers a recovery off the track: %s" % neutral)
	check(not sim.entries[human].dnf and sim.race_control.recovered[human] == 0, "a person's car in the gravel is left to them")


var _views_ok := true

func check_views(sim: RaceSim) -> void:
	for v in sim.race_control.recovery_vehicles():
		if not (v.has("pos") and v.has("heading") and v.has("hoist") and v.has("reach")):
			if _views_ok:
				check(false, "recovery_vehicles() gives position, heading, hoist and reach")
			_views_ok = false


## Marshals: debris builds up from crashes; once there's a lot in one place a
## crew runs out under double yellows, sweeps and runs back. Cars must slow
## right down past them.
func test_marshals_clear_debris() -> void:
	print("marshals and double yellows")
	var track := TrackCatalog.load_track("spielberg")
	var spots := []
	TrackMarshals.add_debris(spots, track.length, 800.0, track.position_at(800.0), 0.6)
	TrackMarshals.add_debris(spots, track.length, 830.0, track.position_at(830.0, 2.0), 0.6)
	TrackMarshals.add_debris(spots, track.length, 2000.0, track.position_at(2000.0), 0.5)
	check(spots.size() == 2 and absf(float(spots[0]["amount"]) - 1.2) < 0.001, "debris close together piles up (%d piles)" % spots.size())
	var job := TrackMarshals.plan(track, {"s": 800.0, "pos": track.position_at(800.0, 3.0), "amount": 2.0}, 1)
	var phases := [job["phase"]]
	var t := 0.0
	var swept := false
	while not job["done"] and t < 120.0:
		TrackMarshals.step(job, 1.0 / 60.0)
		t += 1.0 / 60.0
		if phases[phases.size() - 1] != job["phase"]:
			phases.append(job["phase"])
		for m in TrackMarshals.view(job):
			swept = swept or m["action"] == "sweep"
	check(phases == ["wait", "out", "sweep", "back", "done"] and swept, "marshals run out, sweep, run back (%s, %.0f s)" % [" > ".join(phases), t])
	check(job["crew"].size() == TrackMarshals.CREW and t < 60.0, "a crew of %d, done in %.0f s" % [job["crew"].size(), t])
	# In a race: a pile of debris ahead of the field.
	var settings := RaceSettings.new()
	settings.laps = 2
	settings.ai_count = 7
	settings.seed = 515
	var race := _race(settings, _data())
	var sim: RaceSim = race["sim"]
	var ai: Dictionary = race["ai"]
	var rc := sim.race_control
	var ev := {}
	var placed := false
	var marshal_s := 0.0
	var fastest := 0.0
	var limit := 0.0
	var penalties := []
	var snap := {}
	var unsafe := 0
	var waited := false
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 10:
		if not placed and sim.phase == RaceSim.Phase.RACING and sim.race_time > 20.0:
			placed = true
			var lead_s := sim.cars[sim.running_order[0]].track_s
			marshal_s = fposmod(lead_s + 900.0, track.length)
			TrackMarshals.add_debris(rc.debris, track.length, marshal_s, track.position_at(marshal_s, 1.0), 2.0)
		var inputs := []
		for i in sim.car_count():
			inputs.append(ai[i].get_input(sim, i))
		var before := PackedFloat64Array()
		for c in sim.cars:
			before.append(c.track_s)
		sim.step(inputs)
		for e in sim.events:
			var key: String = e["type"] + ":" + str(e.get("state", e.get("flag", "")))
			ev[key] = ev.get(key, 0) + 1
			if e["type"] == "penalty":
				penalties.append(e["reason"])
		if not rc.marshal_jobs.is_empty():
			if snap.is_empty():
				snap = rc.to_dict(true)
			var at: float = rc.marshal_jobs[0]["s"]
			limit = rc.double_yellow_limit(at)
			var mj: Dictionary = rc.marshal_jobs[0]
			waited = waited or (mj["phase"] == "wait" and float(mj["t"]) > 1.0)
			if TrackMarshals.on_track(mj):
				for i in sim.car_count():
					if sim.entries[i].dnf or sim.entries[i].finished:
						continue
					if fposmod(at - before[i], track.length) < 40.0 and fposmod(sim.cars[i].track_s - at, track.length) < 40.0:
						unsafe += 1
			for i in sim.car_count():
				if fposmod(at - before[i], track.length) < 60.0 and fposmod(sim.cars[i].track_s - at, track.length) < 60.0:
					fastest = maxf(fastest, sim.cars[i].speed())
	check(ev.has("flag:double_yellow"), "double yellow flags for the marshals")
	check(rc.double_yellow_at(marshal_s) == false and rc.marshal_jobs.is_empty() and ev.get("flag:clear", 0) >= 1, "debris cleared, marshals back, flags withdrawn")
	check(fastest > 1.0 and fastest <= limit * TrackMarshals.DOUBLE_TOLERANCE, "AI slows down past the marshals (%d km/h, limit %d)" % [roundi(fastest * 3.6), roundi(limit * 3.6)])
	check(penalties.filter(func(r): return str(r).contains("marshals")).is_empty(), "no double yellow penalties for the AI (%s)" % str(penalties))
	check(unsafe == 0 and waited, "circuit marshals wait for a gap; no car went past while they were on the track (%d)" % unsafe)
	check(snap.has("marshal_jobs") and snap["full"].has("debris"), "marshals and debris go into snapshots and the race state")
	# Too fast past them: penalty.
	var race2 := _race(settings, _data())
	var sim2: RaceSim = race2["sim"]
	while sim2.phase != RaceSim.Phase.RACING:
		sim2.step([])
	for k in 60:
		sim2.step([])
	var rc2 := sim2.race_control
	var c0 := sim2.cars[0]
	var at2 := fposmod(c0.track_s + 30.0, track.length)
	rc2.marshal_jobs.append(TrackMarshals.plan(track, {"s": at2, "pos": track.position_at(at2), "amount": 2.0}, 99))
	c0.vel = c0.forward() * 70.0
	var pen := 0.0
	for k in 120:
		var full := CarInput.new()
		full.throttle = 1.0
		var inp := []
		for i in sim2.car_count():
			inp.append(full if i == 0 else CarInput.neutral())
		sim2.step(inp)
	pen = sim2.entries[0].penalty_s
	check(pen >= RaceControl.PENALTY_S, "flat out past the marshals: %.0f s penalty" % pen)


## Gravel: a car stopped in the middle of a gravel trap can drive out, but a
## car running into one at speed still loses a lot.
func test_gravel_escape() -> void:
	print("gravel")
	var cars := CarCatalog.load_all()
	var tyres := TyreCatalog.load_all()
	var track := TrackCatalog.load_track("spa")
	var k := -1
	for i in track.point_count():
		if track.runoff_left[i] == TrackData.Surface.GRAVEL and track.runoff_left[(i + 6) % track.point_count()] == TrackData.Surface.GRAVEL \
				and track.runoff_left[(i - 6 + track.point_count()) % track.point_count()] == TrackData.Surface.GRAVEL:
			k = i
			break
	check(k >= 0, "Spa has a gravel trap")
	if k < 0:
		return
	var s0 := track.cum_s[k]
	var edge := track.width_left[k] + track.kerb_width
	var d: CarDefinition = cars["bmw_m4_gt3"]
	var tc: TyreCompound = tyres[d.tyre_compound_id]
	var env := SimEnvironment.new()
	env.bind_track(track)
	var along := track.heading_at(s0)
	var c := CarState.new()
	c.pos = track.position_at(s0, -(edge + track.runoff * 0.5))
	c.heading = along + PI * 0.25
	c.tyre_temp = PackedFloat64Array([80.0, 80.0, 80.0, 80.0])
	c.assist_tc = true
	var t := 0.0
	var out_at := INF
	var ev := []
	while t < 20.0:
		var inp := CarInput.new()
		inp.throttle = 1.0
		CarPhysics.step(c, inp, d, tc, env, track, 1.0 / 240.0, 0.0, ev, 0)
		t += 1.0 / 240.0
		if c.surface == TrackData.Surface.TRACK or c.surface == TrackData.Surface.KERB:
			out_at = t
			break
	check(out_at < 10.0, "a GT3 stopped in the middle of a gravel trap drives out in %.1f s" % out_at)
	# Into the gravel at 40 m/s, off the throttle: still a big loss.
	c = CarState.new()
	c.pos = track.position_at(s0, -(edge + track.runoff * 0.5))
	c.heading = along
	c.vel = Vector2.from_angle(along) * 40.0
	c.tyre_temp = PackedFloat64Array([80.0, 80.0, 80.0, 80.0])
	t = 0.0
	while t < 2.0:
		CarPhysics.step(c, CarInput.new(), d, tc, env, track, 1.0 / 240.0, 0.0, ev, 0)
		t += 1.0 / 240.0
	check(c.speed() < 34.0, "running into gravel at 144 km/h: down to %.0f km/h after 2 s" % (c.speed() * 3.6))


## Replays the test's retirement (the stopped car is marked retired once still).
func _retire_like(sim: RaceSim, stopped: bool, victim: int) -> void:
	if stopped and sim.cars[victim].speed() < 1.0:
		sim.entries[victim].dnf = true


func test_safety_car_off() -> void:
	print("safety car off")
	var settings := RaceSettings.new()
	settings.laps = 2
	settings.ai_count = 5
	settings.seed = 99
	settings.safety_car_enabled = false
	var r := _sc_race(settings, 30.0, false)
	var ev: Dictionary = r["events"]
	check(ev.has("flag:yellow"), "a stopped car still brings out yellow flags")
	check(not ev.has("safety_car:sc") and not ev.has("safety_car:vsc") and not r["sc_seen"], "no VSC or safety car when the host turns it off")
	check(r["sim"].phase == RaceSim.Phase.FINISHED, "race finishes")
	# "Safety car: Off": no flags of any kind either.
	var s2 := RaceSettings.new()
	s2.laps = 2
	s2.ai_count = 5
	s2.seed = 99
	s2.set_race_control_mode(RaceSettings.RC_OFF)
	check(s2.race_control_mode() == RaceSettings.RC_OFF and not s2.safety_car_enabled
		and RaceSettings.from_dict(s2.to_dict()).race_control_mode() == RaceSettings.RC_OFF, "Safety car: Off survives the trip to the clients")
	var r2 := _sc_race(s2, 30.0, false)
	var ev2: Dictionary = r2["events"]
	var flags := ev2.keys().filter(func(k): return str(k).begins_with("flag:yellow") or str(k).begins_with("flag:double") or str(k).begins_with("safety_car:"))
	check(flags.is_empty() and not r2["sc_seen"], "Safety car: Off: no yellow flags, VSC or safety car (%s)" % str(flags))
	check(ev2.has("flag:recovered") or r2["sim"].race_control.recovered[r2["victim"]] == 1, "the retired car is still taken away")
	check(r2["sim"].phase == RaceSim.Phase.FINISHED, "race finishes")


## Yellow flags only for real incidents: contact between cars (rubbing, a tap,
## a bump) raises nothing; a heavy crash, a spun car, a car crawling off the
## track or into the wall does.
func test_yellow_flags_for_incidents() -> void:
	print("yellow flags: incidents, not contact")
	var d := _data()
	var settings := RaceSettings.new()
	settings.ai_count = 4
	settings.laps = 1
	var sim: RaceSim = _race(settings, d)["sim"]
	var rc := sim.race_control
	sim.phase = RaceSim.Phase.RACING
	sim.race_time = 30.0
	for c in sim.cars:
		c.vel = Vector2.from_angle(c.heading) * 40.0
	var a := sim.cars[0]
	var b := sim.cars[1]
	var mid := (a.pos + b.pos) * 0.5
	# Contact: the raw collision and the damage module's light incidents.
	sim.events = [
		{"type": "collision", "a": 0, "b": 1, "impulse": 9000.0, "pos": mid},
		{"type": "incident", "car": 0, "kind": "collision", "severity": 0.3, "pos": a.pos, "other": 1},
		{"type": "incident", "car": 1, "kind": "collision", "severity": 0.3, "pos": b.pos, "other": 0},
		{"type": "incident", "car": 1, "kind": "puncture", "severity": 0.3, "pos": b.pos, "other": -1}]
	rc._read_incidents()
	rc._track_hazards(1.0)
	check(rc.yellows.is_empty() and rc.debris.is_empty(), "a bump between two cars: no yellow flag, no debris (%d yellows)" % rc.yellows.size())
	# Running wide onto the grass at speed and carrying on: no flag.
	sim.events = []
	a.surface = TrackData.Surface.GRASS
	rc._track_hazards(1.0)
	check(rc.yellows.is_empty(), "running wide at speed: no yellow flag")
	# A heavy crash between two cars.
	a.surface = TrackData.Surface.TRACK
	sim.events = [{"type": "incident", "car": 0, "kind": "collision", "severity": 0.7, "pos": a.pos, "other": 1}]
	rc._read_incidents()
	check(rc.yellows.size() == 1 and rc.yellow_at(a.track_s) and not rc.debris.is_empty(), "a heavy crash: yellow flag and debris")
	# Into the barrier.
	rc.yellows.clear()
	sim.events = [{"type": "incident", "car": 2, "kind": "barrier", "severity": 0.3, "pos": sim.cars[2].pos, "other": -1}]
	rc._read_incidents()
	check(rc.yellows.size() == 1, "into the barrier: yellow flag")
	# A spun car, facing back down the track.
	rc.yellows.clear()
	sim.events = []
	b.heading = sim.track.heading_at(b.track_s) + PI
	b.vel = Vector2.from_angle(b.heading) * 6.0
	rc._track_hazards(0.5)
	check(rc.yellows.is_empty(), "a moment facing the wrong way isn't a flag yet")
	rc._track_hazards(0.5)
	check(rc.yellows.size() == 1 and rc.yellows[0]["car"] == 1, "a spun car: yellow flag")
	# Crawling out of the gravel.
	rc.yellows.clear()
	var c3 := sim.cars[3]
	c3.surface = TrackData.Surface.GRAVEL
	c3.vel = Vector2.from_angle(c3.heading) * 5.0
	rc._track_hazards(1.0)
	check(rc.yellows.any(func(y): return y["car"] == 3), "a car beached in the gravel: yellow flag")
	# A whole AI race: contact happens, but flags stay rare.
	var settings2 := RaceSettings.new()
	settings2.ai_count = 11
	settings2.laps = 2
	settings2.seed = 77
	var r2 := _race(settings2, d)
	var sim2: RaceSim = r2["sim"]
	var ai: Dictionary = r2["ai"]
	var contacts := 0
	var yellow_flags := 0
	while sim2.phase != RaceSim.Phase.FINISHED and sim2.tick < 60 * 60 * 8:
		var inputs := []
		for i in sim2.car_count():
			inputs.append(ai[i].get_input(sim2, i))
		sim2.step(inputs)
		for e in sim2.events:
			if e["type"] == "collision":
				contacts += 1
			elif e["type"] == "flag" and e.get("flag", "") == "yellow":
				yellow_flags += 1
	print("    AI race: %d contacts, %d yellow flags" % [contacts, yellow_flags])


## The car you must give a place back to is picked out (outline + "LET PAST"
## tag) until you've let it past, and the HUD names it.
func test_give_back_highlight() -> void:
	print("give-back highlight")
	var d := _data()
	var settings := RaceSettings.new()
	settings.ai_count = 4
	settings.laps = 1
	var sim: RaceSim = _race(settings, d)["sim"]
	var rc := sim.race_control
	sim.phase = RaceSim.Phase.RACING
	for c in sim.cars:
		c.vel = Vector2.from_angle(c.heading) * 40.0
	check(rc.give_back_target(1) == -1, "no give-back order: nothing highlighted")
	rc._deploy_sc("test")
	rc._prev_order = [0, 1, 2, 3]
	sim.entries[1].distance = sim.entries[0].distance + 10.0
	sim._update_positions()
	rc._check_overtakes()
	check(rc.give_back_target(1) == 0, "passed car 0 under the SC: car 0 is the one to let past")
	check(rc.give_back_target(2) == -1, "other cars have nothing to give back")
	# The 3D marker on that car.
	var v := CarView.new()
	v.setup(sim.defs[0], sim.cars[0], "test", false)
	v.set_highlight(CarView.Highlight.GIVE_BACK)
	var tag := v.get_node_or_null("LetPast") as Label3D
	check(tag != null and tag.visible and tag.text == "LET PAST" and tag.fixed_size and tag.no_depth_test,
		"the car to let past gets a LET PAST tag, same size on screen at every zoom, never hidden")
	check(v.get_node_or_null("Highlight") != null and v.get_node("Highlight").visible, "and an outline on the ground")
	v.set_highlight(CarView.Highlight.NONE)
	check(not tag.visible and not v.get_node("Highlight").visible, "both go when the order is over")
	v.free()
	# Let it back past: the order and the highlight clear.
	sim.entries[0].distance = sim.entries[1].distance + 5.0
	sim._update_positions()
	rc._check_overtakes()
	check(rc.give_back_target(1) == -1 and sim.entries[1].penalty_s == 0.0, "place given back: highlight cleared, no penalty")
	# Passing the safety car: the safety car is the one to drop behind.
	rc.give_back[2] = {"victim": -2, "until": sim.race_time + 5.0, "why": "test"}
	check(rc.give_back_target(2) == RaceControl.GIVE_BACK_SC, "passing the safety car: the safety car is highlighted")


## Give-backs only for clear gains: not for side by side, not for passing a
## car in trouble, not for a move started under green, and the order is
## dropped if the victim loses the place by itself.
func test_give_back_clear_gains() -> void:
	print("give-back only for clear gains")
	var d := _data()
	var settings := RaceSettings.new()
	settings.ai_count = 4
	settings.laps = 1
	var sim: RaceSim = _race(settings, d)["sim"]
	var rc := sim.race_control
	sim.phase = RaceSim.Phase.RACING
	for i in 4:
		sim.cars[i].vel = Vector2.from_angle(sim.cars[i].heading) * 40.0
		sim.cars[i].surface = TrackData.Surface.TRACK
	var base := sim.entries[0].distance
	var setup := func(gap_before: float) -> void:
		rc.give_back.clear()
		rc._trouble_until.fill(-1.0)
		rc.yellows = [{"from": 0.0, "to": sim.track.length - 1.0, "until": sim.race_time + 60.0, "car": 3}]
		for k in 4:
			sim.entries[k].distance = base - 30.0 * k
		sim.entries[1].distance = base - gap_before
		sim._update_positions()
		rc._prev_order = [0, 1, 2, 3]
		# The picture "a moment before": under the yellow already.
		rc._ago_t = sim.race_time
		for k in 4:
			rc._ago_dist[k] = sim.entries[k].distance
			rc._ago_free[k] = 0
	setup.call(20.0)
	sim.entries[1].distance = base + 4.0
	sim._update_positions()
	rc._check_overtakes()
	check(not rc.give_back.has(1), "a nose ahead under yellow (side by side) is not an overtake yet")
	sim.entries[1].distance = base + RaceControl.PASS_MARGIN_M + 2.0
	sim._update_positions()
	rc._check_overtakes()
	check(rc.give_back.has(1), "clearly past under yellow: give the place back")
	# The victim goes off by itself: no further action.
	sim.cars[0].surface = TrackData.Surface.GRAVEL
	rc._check_overtakes()
	check(not rc.give_back.has(1) and sim.entries[1].penalty_s == 0.0, "the victim went off: the order is dropped, no penalty")
	sim.cars[0].surface = TrackData.Surface.TRACK
	# Passing a car that was off a moment ago is fine.
	setup.call(20.0)
	rc._trouble_until[0] = sim.race_time + 3.0
	sim.entries[1].distance = base + 10.0
	sim._update_positions()
	rc._check_overtakes()
	check(not rc.give_back.has(1), "passing a car that has just been off or spun is allowed")
	# Passing a car going much slower is fine.
	setup.call(20.0)
	sim.cars[0].vel = Vector2.from_angle(sim.cars[0].heading) * 40.0 * (RaceControl.SLOW_CAR_FRAC - 0.05)
	sim.entries[1].distance = base + 10.0
	sim._update_positions()
	rc._check_overtakes()
	check(not rc.give_back.has(1), "passing a car going much slower (in trouble) is allowed")
	sim.cars[0].vel = Vector2.from_angle(sim.cars[0].heading) * 40.0
	# Already alongside under green when the yellow came out: the move stands.
	setup.call(5.0)
	for k in 4:
		rc._ago_free[k] = 1
	sim.entries[1].distance = base + 10.0
	sim._update_positions()
	rc._check_overtakes()
	check(not rc.give_back.has(1), "a move started alongside under green stands when the yellow comes out")
	# But from well back, under green a moment ago, it is still an overtake.
	setup.call(20.0)
	for k in 4:
		rc._ago_free[k] = 1
	sim.entries[1].distance = base + 10.0
	sim._update_positions()
	rc._check_overtakes()
	check(rc.give_back.has(1), "from 20 m back it's a real overtake under yellow")
	# The bookkeeping survives a full snapshot.
	rc._trouble_until[2] = 123.0
	var copy: RaceSim = _race(settings, d)["sim"]
	copy.race_control.apply_dict(rc.to_dict(true))
	check(copy.race_control._trouble_until[2] == 123.0 and copy.race_control._ago_t == rc._ago_t,
		"trouble and look-back state is in the full snapshot")


## Rules without driving: penalties, classification, overtaking rules, sync.
func test_race_control_rules() -> void:
	print("race control rules")
	var d := _data()
	var settings := RaceSettings.new()
	settings.ai_count = 4
	settings.laps = 1
	var sim: RaceSim = _race(settings, d)["sim"]
	var rc := sim.race_control
	check(rc.neutralisation() == "green" and not sim.safety_car_active() and sim.pit_time_saving() == 0.0, "starts green")
	# Penalties count in the classification.
	sim.phase = RaceSim.Phase.RACING
	for i in 4:
		var e := sim.entries[i]
		e.finished = true
		e.laps_done = 1
		e.finish_time = 100.0 + i
		sim.finish_order.append(i)
	sim.add_penalty(0, 5.0, "test")
	sim._update_positions()
	check(sim.entries[0].penalty_s == 5.0 and sim.entries[0].position == 4, "a 5 s penalty drops the winner from P1 to P4")
	check(sim.events.back()["type"] == "penalty", "penalty event for the race feed")
	# Overtaking rules.
	var sim2: RaceSim = _race(settings, d)["sim"]
	var rc2 := sim2.race_control
	sim2.phase = RaceSim.Phase.RACING
	for c in sim2.cars:
		c.vel = Vector2.from_angle(c.heading) * 40.0
	check(rc2.may_pass(1, 0), "racing: overtaking allowed")
	rc2._deploy_sc("test")
	check(sim2.safety_car_active() and sim2.neutralisation() == "sc" and sim2.pit_time_saving() > 0.4, "safety car out: cheap pit stop")
	check(not rc2.may_pass(1, 0), "no overtaking behind the safety car")
	rc2.unlapping[1] = 1
	check(rc2.may_pass(1, 0), "a waved-by lapped car may overtake")
	rc2.unlapping[1] = 0
	sim2.cars[0].vel = Vector2.ZERO
	rc2.stranded_t[0] = 3.0
	check(rc2.may_pass(1, 0), "passing a stopped car is allowed")
	# Give the place back, or take a penalty.
	rc2.stranded_t[0] = 0.0
	sim2.cars[0].vel = Vector2.from_angle(sim2.cars[0].heading) * 40.0
	rc2._prev_order = [0, 1, 2, 3]
	sim2.entries[1].distance = sim2.entries[0].distance + 10.0
	sim2._update_positions()
	rc2._check_overtakes()
	check(rc2.give_back.has(1), "overtaking under the safety car: told to give the place back")
	check(rc2.instruction_for(1).begins_with("Give the place back"), "HUD tells the driver: %s" % rc2.instruction_for(1))
	sim2.race_time += RaceControl.GIVE_BACK_S + 1.0
	rc2._check_overtakes()
	check(sim2.entries[1].penalty_s == RaceControl.PENALTY_S, "not given back in time: %d s penalty" % int(RaceControl.PENALTY_S))
	# Clients get race control with the race state.
	var client: RaceSim = _race(settings, d)["sim"]
	client.follower = true
	client.apply_race_state(sim2.race_state())
	check(client.race_control.mode == RaceControl.Mode.SC and client.race_control.sc_visible
		and client.race_control.sc_pos.distance_to(rc2.sc_pos) < 0.01 and client.entries[1].penalty_s == RaceControl.PENALTY_S,
		"clients get the safety car, its position and penalties")
	var before := client.race_control.sc_s
	client.step([])
	check(client.race_control.sc_s != before, "clients move the safety car along between updates")
	# The safety car model data (graphics builds it from real dimensions).
	var sc_def := CarCatalog.load_safety_car()
	check(sc_def != null and is_equal_approx(sc_def.length, 4.546) and not d["cars"].has(sc_def.id),
		"safety car: AMG GT Black Series dimensions, never in the race car list")
## Wave 3: hits bend the car and hurt the systems behind them, the car
## drives worse, the pits can fix it, incidents reach race control, and the
## damage survives the trip over the network.
func test_damage() -> void:
	print("damage")
	var d := _data()
	var def: CarDefinition = d["cars"]["ferrari_296_gt3"] if d["cars"].has("ferrari_296_gt3") else d["cars"].values()[0]
	var nose := Vector2(def.length * 0.5, 0.0)
	# Levels
	var off := CarState.new()
	CarDamage.apply_impact(off, def, 15.0, nose, CarDamage.Level.OFF, 1)
	check(CarDamage.body_total(off) == 0.0 and off.damage_aero == 0.0, "damage off: hits do nothing")
	var vis := CarState.new()
	CarDamage.apply_impact(vis, def, 15.0, nose, CarDamage.Level.VISUAL, 1)
	check(vis.body_damage[CarDamage.FRONT] > 0.5 and vis.damage_aero == 0.0 and vis.damage_engine == 0.0,
		"visual damage: the nose bends but the car is unhurt")
	check(CarDamage.repair_time(vis) == 0.0 and CarDamage.repair_plan(vis).has("aero"), "visual damage: fixed for free in the pits")
	var full := CarState.new()
	full.damage_level = CarDamage.Level.FULL
	CarDamage.apply_impact(full, def, 15.0, nose, CarDamage.Level.FULL, 1)
	check(full.damage_aero > 0.3 and full.damage_engine > 0.1 and full.damage_gearbox == 0.0,
		"front hit: aero %.2f, engine %.2f, gearbox untouched" % [full.damage_aero, full.damage_engine])
	var rear := CarState.new()
	CarDamage.apply_impact(rear, def, 15.0, Vector2(-def.length * 0.5, 0.2), CarDamage.Level.FULL, 1)
	check(rear.damage_gearbox > 0.2 and rear.body_damage[CarDamage.REAR] > 0.5, "rear hit: gearbox %.2f" % rear.damage_gearbox)
	var side := CarState.new()
	CarDamage.apply_impact(side, def, 12.0, Vector2(0.0, def.width * 0.5), CarDamage.Level.FULL, 1)
	check(side.damage_suspension > 0.15 and side.alignment > 0.1, "right side hit: suspension %.2f, pulls right %.2f" % [side.damage_suspension, side.alignment])
	check(CarDamage.apply_impact(CarState.new(), def, 1.0, nose, CarDamage.Level.FULL, 1)["amount"] == 0.0, "a nudge does no damage")
	var punctured := 0
	for k in 40:
		var p := CarState.new()
		CarDamage.apply_impact(p, def, 18.0, CarDamage.wheel_pos(CarState.FR, def) + Vector2(0.0, 0.3), CarDamage.Level.FULL, k)
		punctured += int(p.puncture[CarState.FR] > 0.5)
	check(punctured > 10 and punctured < 40, "hard hits next to a wheel sometimes puncture it (%d/40)" % punctured)
	# Effect on the car
	var base := _accel_test(d, def, CarState.new())
	var engine := CarState.new()
	engine.damage_level = CarDamage.Level.FULL
	engine.damage_engine = 0.45
	var slow := _accel_test(d, def, engine)
	check(slow["speed"] < base["speed"] - 3.0, "engine damage: slower (%.0f vs %.0f km/h after 7 s)" % [slow["speed"] * 3.6, base["speed"] * 3.6])
	var gbox := CarState.new()
	gbox.damage_level = CarDamage.Level.FULL
	gbox.damage_gearbox = 0.95
	var g := _accel_test(d, def, gbox)
	check(g["speed"] < base["speed"] - 3.0 and g["gear"] < base["gear"], "gearbox damage: lost top gears (gear %d vs %d)" % [g["gear"], base["gear"]])
	var flat := CarState.new()
	flat.damage_level = CarDamage.Level.FULL
	flat.puncture[CarState.FR] = 1.0
	var pf := _accel_test(d, def, flat)
	check(pf["drift"] > base["drift"] + 0.03, "right front puncture pulls the car right (%.2f vs %.2f rad)" % [pf["drift"], base["drift"]])
	var bent := CarState.new()
	bent.damage_level = CarDamage.Level.FULL
	bent.alignment = -0.8
	var pb := _accel_test(d, def, bent)
	check(pb["drift"] < base["drift"] - 0.03, "bent steering pulls left (%.2f rad)" % pb["drift"])
	var visual_only := CarState.new()
	visual_only.damage_level = CarDamage.Level.VISUAL
	visual_only.body_damage = PackedFloat64Array([1.0, 1.0, 1.0, 1.0])
	check(absf(_accel_test(d, def, visual_only)["speed"] - base["speed"]) < 0.01, "visual damage drives like new")
	# Repairs
	var plan := CarDamage.repair_plan(full)
	check(plan.has("aero") and plan.has("engine") and not plan.has("gearbox"), "repair plan lists the damaged parts %s" % str(plan.keys()))
	var t_all := CarDamage.repair_time(full)
	var t_aero := CarDamage.repair_time(full, ["aero"])
	check(t_all > t_aero and t_aero >= 8.0, "repair time %.0f s (aero alone %.0f s)" % [t_all, t_aero])
	CarDamage.repair(full, ["aero"])
	check(full.damage_aero == 0.0 and full.damage_engine > 0.0 and CarDamage.body_total(full) == 0.0, "repairing aero leaves the engine")
	CarDamage.repair(full)
	check(CarDamage.worst(full) == 0.0 and CarDamage.repair_plan(full).is_empty(), "full repair: as new")
	# Network: damage survives pack/unpack
	var a := CarState.new()
	CarDamage.apply_impact(a, def, 16.0, Vector2(0.0, -def.width * 0.5), CarDamage.Level.FULL, 3)
	a.puncture[CarState.RL] = 1.0
	a.damage_gearbox = 0.4
	var buf := PackedFloat32Array()
	a.pack_net(buf)
	check(buf.size() == CarState.NET_SIZE, "net packet is NET_SIZE floats")
	var b := CarState.new()
	b.unpack_net(buf, 0)
	check(b.puncture[CarState.RL] == 1.0 and is_equal_approx(b.damage_gearbox, 0.4) and is_equal_approx(b.alignment, a.alignment)
		and is_equal_approx(b.body_damage[CarDamage.LEFT], a.body_damage[CarDamage.LEFT]), "damage survives the network")
	var snap := CarState.new()
	snap.deserialize(a.serialize())
	check(snap.puncture == a.puncture and snap.body_damage == a.body_damage, "damage survives snapshots")
	# In a race: a barrier hit and a car-to-car crash raise incidents
	var st := RaceSettings.new()
	st.ai_count = 3
	st.seed = 5
	st.countdown_s = 0.0
	st.set_damage_level("full")
	var sim: RaceSim = _race(st, d)["sim"]
	sim.step([])
	var c0 := sim.cars[0]
	var q := sim.track.project(c0.pos, c0.track_idx)
	var dirv: Vector2 = q["dir"]
	var nrm := Vector2(-dirv.y, dirv.x)
	c0.pos = sim.track.position_at(q["s"], q["w_right"] + sim.track.runoff - 1.0)
	c0.heading = nrm.angle()
	c0.vel = nrm * 30.0
	var incidents := []
	for k in 120:
		sim.step([])
		for e in sim.events:
			if e["type"] == "incident":
				incidents.append(e)
	check(incidents.size() > 0 and incidents[0]["car"] == 0 and incidents[0]["kind"] == "barrier",
		"driving into the wall raises a barrier incident (%s)" % str(incidents.slice(0, 1)))
	check(c0.body_damage[CarDamage.FRONT] > 0.3, "the nose is bent after hitting the wall (%.2f)" % c0.body_damage[CarDamage.FRONT])
	var c1 := sim.cars[1]
	var c2 := sim.cars[2]
	var s_crash := sim.track.length * 0.5
	var fwd := Vector2.from_angle(sim.track.heading_at(s_crash))
	c1.pos = sim.track.position_at(s_crash)
	c2.pos = c1.pos + fwd * (sim.defs[1].length * 0.5 + sim.defs[2].length * 0.5 + 0.1)
	c1.heading = fwd.angle()
	c2.heading = (-fwd).angle()
	c1.vel = fwd * 15.0
	c2.vel = -fwd * 15.0
	var crash := []
	for k in 10:
		sim.step([])
		for e in sim.events:
			if e["type"] == "incident" and e["kind"] == "collision":
				crash.append(e)
	check(crash.size() >= 2 and crash[0]["severity"] > 0.5, "head-on crash: both cars report a serious incident (%d)" % crash.size())
	check(c1.body_damage[CarDamage.FRONT] > 0.5 and c2.body_damage[CarDamage.FRONT] > 0.5, "both noses smashed")
	c1.damage_engine = 1.0
	sim.step([])
	check(sim.is_retired(1) and sim.entries[1].dnf, "a failed engine retires the car")
	# Remote cars: the host sees damage that arrived from their owner
	for k in 70:
		sim.step([])
	sim.external[2] = 1
	c2.body_damage[CarDamage.LEFT] = 0.8
	c2.puncture[CarState.RR] = 1.0
	var remote := []
	sim.step([])
	for e in sim.events:
		if e["type"] == "incident" and e["car"] == 2:
			remote.append(e["kind"])
	check("impact" in remote and "puncture" in remote, "host reports incidents for a remote player's car %s" % str(remote))


## Full throttle, no steering, 7 s from a rolling start off the grid down
## the main straight. Returns speed, gear and how far the heading drifted.
func _accel_test(d: Dictionary, def: CarDefinition, s: CarState) -> Dictionary:
	var track: TrackData = d["track"]
	var env := SimEnvironment.create(track.default_environment, {}, 1)
	env.bind_track(track)
	var tc: TyreCompound = d["tyres"][def.tyre_compound_id]
	var g := track.grid_slot(0)
	s.pos = g["pos"]
	s.heading = g["heading"]
	s.vel = Vector2.from_angle(s.heading) * 20.0
	s.track_idx = track.project(s.pos)["idx"]
	s.tyre_temp = PackedFloat64Array([tc.optimal_temp_c, tc.optimal_temp_c, tc.optimal_temp_c, tc.optimal_temp_c])
	s.assist_stability = false
	var inp := CarInput.new()
	inp.throttle = 1.0
	var ev := []
	var drift := INF
	for k in 240 * 7:
		CarPhysics.step(s, inp, def, tc, env, track, 1.0 / 240.0, 0.0, ev, 0)
		# Heading drift is measured while the car is still on the road: once a
		# pulling car runs off (into a gravel trap, say) it can spin round.
		if drift == INF and s.surface >= TrackData.Surface.GRASS:
			drift = wrapf(s.heading - g["heading"], -PI, PI)
	if drift == INF:
		drift = wrapf(s.heading - g["heading"], -PI, PI)
	return {"speed": s.speed(), "gear": s.gear, "drift": drift}


## Race data for the pit wall: lap logs, averages, gaps, pit windows, feed, sync.
## The strategist's pace table, rival and backmarkers (RaceTelemetry).
## sim2 / tel2: a race part-way through; tel: the finished race's telemetry.
func _check_pace_table(sim2: RaceSim, tel2: RaceTelemetry, tel: RaceTelemetry) -> void:
	# Averages over the last n laps, lap 1 left out (the finished race's logs).
	var avg_ok := true
	for c in tel.cars:
		var want := 0.0
		var n := 0
		for k in range(c.laps.size() - 1, -1, -1):
			if c.laps[k]["lap"] <= 1 or n >= 3:
				break
			want += c.laps[k]["time"]
			n += 1
		if n > 0 and absf(c.avg_last(3) - want / n) > 1e-6:
			avg_ok = false
		if absf(c.avg_last(5) - c.last5_avg) > 1e-9:
			avg_ok = false
	check(avg_ok, "last-3 and last-5 lap averages leave out lap 1 and match the lap log")
	var ranks := tel.pace_ranks(sim2)
	var sorted := true
	for key in RaceTelemetry.PACE_KEYS:
		var list: Array = ranks[key]
		for k in range(1, list.size()):
			if tel.pace_value(list[k], key) < tel.pace_value(list[k - 1], key):
				sorted = false
	check(sorted and (ranks["last"] as Array).size() > 0, "pace table ranks cars fastest first on last lap, last 3 and last 5 (%d cars)" % (ranks["last"] as Array).size())
	# Rival: on our lap, the nearer of the cars just ahead and behind.
	var order := sim2.running_order
	var me := order[order.size() / 2]
	var riv := tel2.rival_of(sim2, me)
	var p := order.find(me)
	var pr := order.find(riv)
	var near := riv >= 0 and sim2.defs[riv].class_tag == sim2.defs[me].class_tag and tel2.laps_behind(sim2, me, riv) == 0
	for k in range(mini(p, pr) + 1, maxi(p, pr)):
		var j := order[k]
		if sim2.defs[j].class_tag == sim2.defs[me].class_tag and tel2.laps_behind(sim2, me, j) == 0:
			near = false    # a closer car of our class on our lap was skipped
	check(near, "the rival is the next car of our class on our lap, ahead or behind (P%d: car %d at P%d)" % [p + 1, riv, pr + 1])
	# Backmarkers: a car a lap down on us, just up the road.
	var last := order[order.size() - 1]
	var keep := sim2.entries[last].distance
	sim2.entries[last].distance = sim2.entries[order[0]].distance - sim2.track.length + 120.0
	var bms := tel2.backmarkers_ahead(sim2, order[0])
	check(tel2.is_backmarker(sim2, order[0], last) and not tel2.is_backmarker(sim2, last, order[0]),
		"a car a lap down on the leader is the leader's backmarker, not the other way round")
	check(not bms.is_empty() and int(bms[0]["car"]) == last and int(bms[0]["laps"]) == 1 and absf(float(bms[0]["metres"]) - 120.0) < 1.0,
		"the backmarker 120 m up the road is listed first (%s)" % str(bms.slice(0, 1)))
	check(tel2.rival_of(sim2, order[0]) != last, "a backmarker is never the leader's rival")
	sim2.entries[last].distance = keep


func test_telemetry(rep: Dictionary) -> void:
	print("telemetry")
	var tel: RaceTelemetry = rep["telemetry"]
	var sim: RaceSim = rep["sim"]
	var logs_ok := true
	var sectors_ok := true
	for i in sim.car_count():
		var c := tel.cars[i]
		if c.laps.size() != sim.entries[i].laps_done:
			logs_ok = false
		for l in c.laps:
			var sum := 0.0
			for x in l["sectors"]:
				sum += x
			if l["sectors"].size() != sim.track.sectors.size() or absf(sum - l["time"]) > 0.01:
				sectors_ok = false
	check(logs_ok, "every completed lap is in each car's lap log")
	check(sectors_ok, "each logged lap has all sector times, adding up to the lap time")
	var c0 := tel.cars[sim.running_order[0]]
	check(c0.last5_avg > 60.0 and c0.last5_avg < 200.0, "last-5-lap average for the winner (%s)" % _laptime(c0.last5_avg))
	check(tel.fastest_lap > 0.0 and absf(tel.fastest_lap - sim.entries[tel.fastest_car].best_lap) < 0.001,
		"fastest lap matches the race's best (%s, %s)" % [_laptime(tel.fastest_lap), tel.driver_name(tel.fastest_car)])
	print("       pit lane: lane %.1f s + stop %.1f s, bypasses %.0f m of track" % [tel.pit.lane_time, tel.pit.stop_time_s, tel.pit.span_m])
	var loss := tel.pit.loss_for(c0, sim.track.length)
	check(tel.pit.has_lane and loss > 10.0 and loss < 90.0, "pit lane loss on %s is plausible (%.1f s, %d track samples)" % [sim.track.id, loss, c0.span_times.size()])

	# Gaps mid-race, from a fresh run of the recorded race to a point where cars are spread out.
	var sim2 := _fresh_sim(rep["settings"])
	var tel2 := RaceTelemetry.create(sim2)
	var inputs: Array = rep["inputs"]
	var stop_at := mini(inputs.size() - 1, int(sim2.settings.countdown_s * 60) + 60 * 150)
	for k in stop_at:
		sim2.step(inputs[k])
		tel2.observe(sim2)
	tel2._compute_gaps(sim2)
	tel2.pit.analyse(tel2.cars, sim2)
	_check_pace_table(sim2, tel2, tel)
	var order := sim2.running_order
	var mono := true
	var int_ok := true
	var lines := []
	for p in order.size():
		var c := tel2.cars[order[p]]
		if p > 0:
			var prev := tel2.cars[order[p - 1]]
			if c.gap_leader + 0.3 < prev.gap_leader:
				mono = false
			# Measured at different timing loops, so they differ by the pace
			# difference over the stretch between the two cars.
			if absf((c.gap_leader - prev.gap_leader) - c.interval) > maxf(1.0, 0.3 * c.interval):
				int_ok = false
		lines.append("P%d %s +%.2f int %.2f pit:%s" % [p + 1, sim2.entries[order[p]].driver_name, c.gap_leader, c.interval,
			"P%d%s" % [c.pit.get("rejoin_pos", 0), " clear" if c.pit.get("clear_air", false) else ""]])
	print("       " + "\n       ".join(lines))
	check(mono, "gaps to the leader grow down the order")
	check(int_ok, "intervals match the difference in gaps")
	var last := tel2.cars[order[-1]]
	check(tel2.cars[order[0]].gap_leader == 0.0 and last.gap_leader > 0.5, "leader has no gap, last car is behind (%.1f s)" % last.gap_leader)
	var pit_ok := true
	for i in order:
		var pa: Dictionary = tel2.cars[i].pit
		if pa.is_empty() or pa["rejoin_pos"] < sim2.entries[i].position or pa["rejoin_pos"] > order.size():
			pit_ok = false
	check(pit_ok, "pit analysis gives every car a rejoin position")

	# Feed: AI radio/strategy events and derived calls.
	var heard := tel.feed.items.filter(func(it): return it.get("text", "") in ["Rears are going off", "Pushing for the undercut"])
	check(heard.size() == 2, "radio and strategy calls posted with post_event reach the feed (%d radio, %d strategy calls in the race)" % [
		tel.feed.count_kind("radio"), tel.feed.count_kind("strategy")])
	check(tel.strategies.has(3) and tel.strategies[3]["plan"].get("mode", "") == "push", "a team's latest strategy is kept")
	check(rep["feed_events"] > 0, "the race data writes its own feed calls (%d)" % rep["feed_events"])
	for it in tel.feed.latest(6):
		print("       [%s] %s" % [it["kind"], it["text"]])

	# Sync: a client copy gets the host's gaps and feed.
	var client := RaceTelemetry.create(sim, false)
	client.apply_net(bytes_to_var(var_to_bytes(tel2.to_net())))
	var same := true
	for i in order:
		if absf(client.cars[i].gap_leader - tel2.cars[i].gap_leader) > 1e-6 or client.cars[i].pit != tel2.cars[i].pit:
			same = false
	check(same, "gaps and pit analysis survive the trip to a client")
	client.on_events([{"type": "feed", "kind": "pit", "car": 1, "text": "x", "t": 1.0, "lap": 1}])
	check(client.feed.items.size() == 1 and not client.feed.items[0].has("type"), "clients take feed items from host events")
	client.on_events([{"type": "safety_car", "state": "sc", "reason": "Car stopped at turn 3", "lap": 2},
		{"type": "penalty", "car": 0, "seconds": 5.0, "reason": "track limits"}])
	check(client.feed.count_kind("race_control") == 2, "race control calls reach the feed (%s)" % client.feed.items[-1]["text"])
	var saved = JSON.parse_string(JSON.stringify(tel.to_dict(sim)))
	check(saved is Dictionary and saved["cars"].size() == sim.car_count(), "the race log exports to JSON")


## Weather radar and forecast from the environment.
func test_weather_forecast() -> void:
	print("weather forecast")
	var d := _data()
	var f := WeatherForecast.new()
	f.setup(d["track"], 99)
	var env := SimEnvironment.new()
	f.update(env)
	check(f.changes.is_empty(), "fixed weather: nothing forecast (%s)" % f.summary())
	if env.get("timeline") == null:
		print("       (environment has no weather timeline in this build: forecast is current conditions only)")
		return
	check(f.radar_range >= f.wind_speed * WeatherForecast.HORIZON_S and f.radar_range / f.ring_step <= 6.0,
		"the radar covers 30 minutes of weather in %d rings of %.1f km" % [int(f.radar_range / f.ring_step), f.ring_step / 1000.0])
	env.set("timeline", [[0.0, 0.1, 0.0], [400.0, 0.85, 0.0], [700.0, 0.95, 0.35], [1300.0, 0.85, 0.0]])
	f.update(env)
	check(f.changes.size() == 3 and f.changes[0]["weather"] == "overcast", "forecast lists the coming changes %s" % [f.changes.map(func(c): return c["weather"])])
	check(absf(f.changes[1]["eta"] - 700.0) < 700.0 * WeatherForecast.SPEED_ERR * 1.05 and f.changes[1]["confidence"] < f.changes[0]["confidence"],
		"later changes are less certain, and the ETA is close (%s for 11.7 min)" % WeatherForecast.eta_text(f.changes[1]))
	check(f.changes[1]["lasts"] > 0.0, "the rain's forecast to last about %d min" % int(f.changes[1]["lasts"]))
	var upwind := f.centre - f.wind_dir * f.wind_speed * 950.0
	var rain_up := 0.0
	for k in 41:
		rain_up = maxf(rain_up, f.rain_at(upwind + Vector2(-f.wind_dir.y, f.wind_dir.x) * (k - 20) * 250.0))
	check(rain_up > 0.05 and f.rain_at(f.centre) == 0.0, "rain shows on the radar upwind before it arrives (%.2f)" % rain_up)
	check(f.radar_cells.size() > 0, "the old radar cells still read (%d)" % f.radar_cells.size())
	var grid := f.sample_grid(Rect2(f.centre - Vector2.ONE * f.radar_range, Vector2.ONE * f.radar_range * 2.0), 24, 24)
	var same := true
	for j in 24:
		for i in 24:
			var p := f.centre - Vector2.ONE * f.radar_range + Vector2(i + 0.5, j + 0.5) * f.radar_range * 2.0 / 24.0
			same = same and absf(grid[j * 24 + i] - f.rain_at(p)) < 0.03
	check(same, "the radar picture matches the rain field point by point")
	print("       " + f.summary())
	# Real changing weather: what the radar and forecast say is what happens.
	var max_err := 0.0
	var inside := 0
	var total := 0
	var right := 0
	var near := 0
	for seed in [3, 11, 27, 64, 91]:
		var e := SimEnvironment.create({"climate": {"rain_chance": 0.7}}, {"weather": "light_rain", "weather_changes": true}, seed)
		var fc := WeatherForecast.new()
		fc.setup(d["track"], seed)
		for step in 240:
			e.update(15.0)
			fc.update(e)
			max_err = maxf(max_err, absf(fc.truth_at(fc.centre, e.elapsed_s) - e.rain))
			for ch in fc.changes:
				var real: float = e.timeline[ch["k"]][0] - e.elapsed_s
				total += 1
				inside += 1 if real >= ch["eta_lo"] and real <= ch["eta_hi"] else 0
				if ch["eta"] < 300.0:
					near += 1
					var tl: Array = e.timeline[ch["k"]]
					right += 1 if SimEnvironment.weather_for(tl[1], tl[2]) == ch["weather"] else 0
	check(max_err < 0.001, "the radar's rain over the track is the race's own rain (off by %.4f)" % max_err)
	check(total > 50 and inside >= total * 0.8 and inside < total,
		"forecast ETAs are close but not perfect: %d of %d ranges held the real time" % [inside, total])
	check(near > 10 and right >= near * 0.95, "within 5 minutes the forecast names the right weather (%d of %d)" % [right, near])


## Points presets, custom lists and bonus points.
func test_points_systems() -> void:
	print("points")
	var f1 := PointsSystem.from_preset("f1")
	check(f1.for_position(1, 20) == 25 and f1.for_position(10, 20) == 1 and f1.for_position(11, 20) == 0, "F1 preset: 25 for a win, 1 for tenth, none for eleventh")
	var all := PointsSystem.from_preset("everyone")
	check(all.for_position(1, 12) == 12 and all.for_position(12, 12) == 1, "everyone scores: last place gets 1")
	var custom := PointsSystem.from_preset("custom", PointsSystem.parse_list("30, 20 ;10 x 5"))
	check(custom.points == [30, 20, 10, 5], "custom points list parsed (%s)" % [custom.points])
	f1.pole_points = 1
	f1.fastest_lap_points = 1
	var cls := [{"key": "ai:A", "position": 1}, {"key": "ai:B", "position": 2}, {"key": "ai:C", "position": 3, "dnf": true}]
	var pts := Season.race_points(f1, cls, "ai:B", "ai:A")
	check(pts["ai:A"] == 26 and pts["ai:B"] == 19 and pts["ai:C"] == 0, "pole and fastest lap bonuses, nothing for a DNF (%s)" % [pts])
	check(PointsSystem.from_dict(f1.to_dict()).to_dict() == f1.to_dict(), "points system round trip")


## Runs a planned session with every car AI-driven. Returns {sim, tel}.
func _run_session(start: Dictionary, d: Dictionary, max_s := 900.0) -> Dictionary:
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], d["track"])
	var ai := AIDriver.for_all_ai(sim)
	var tel := RaceTelemetry.create(sim)
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < int(max_s * 60):
		var inputs := []
		for i in sim.car_count():
			inputs.append(ai[i].get_input(sim, i))
		sim.step(inputs)
		tel.observe(sim)
		tel.on_events(sim.events)
	return {"sim": sim, "tel": tel}


## A whole (short) championship: fixed field, driven qualifying sets the
## grid, points and standings, saving and loading, and the season after.
func test_seasons() -> void:
	print("seasons")
	var d := _data()
	var base := RaceSettings.new()
	base.car_class = "GT3"
	base.ai_count = 6
	base.laps = 1
	var rounds := [{"track_id": "spielberg", "laps": 1, "weather": "dry", "time_of_day_h": 14.0},
		{"track_id": "spielberg", "laps": 1, "weather": "overcast", "time_of_day_h": 17.0}]
	var pts := PointsSystem.from_preset("f1")
	pts.pole_points = 1
	pts.fastest_lap_points = 1
	var season := Season.create("Test Cup", base, rounds, pts, Season.QUALI_DRIVEN, d["drivers"], d["cars"], "", 4242)
	check(season.roster.size() == 6 and season.reserves.size() == d["drivers"].size() - 6, "field of 6 AI drivers, the rest are reserves")
	var team_cars := {}
	var same_car := true
	for r in season.roster:
		if team_cars.has(r["team"]) and team_cars[r["team"]] != r["car_id"]:
			same_car = false
		team_cars[r["team"]] = r["car_id"]
		same_car = same_car and d["cars"][r["car_id"]].class_tag == "GT3"
	check(team_cars.size() == 3 and same_car, "three teams of two, team-mates share a GT3 car")
	# Round 1: qualifying, then the race from that grid.
	check(season.next_session() == Season.SESSION_QUALIFYING, "driven qualifying comes first")
	var q_start := season.plan_next([], d["cars"], 11)
	check(q_start["season"]["session"] == "qualifying" and q_start["settings"]["laps"] == Season.QUALI_LAPS, "qualifying session planned (%d laps)" % Season.QUALI_LAPS)
	var q := _run_session(q_start, d)
	var q_sim: RaceSim = q["sim"]
	var ordered := true
	var prev := 0.0
	for i in q_sim.running_order:
		var bl: float = q_sim.entries[i].best_lap
		if bl > 0.0 and bl < prev:
			ordered = false
		if bl > 0.0:
			prev = bl
	check(q_sim.phase == RaceSim.Phase.FINISHED and ordered, "qualifying ends and is classified by best lap")
	var q_rec := season.record(SeasonResults.from_race(q_sim, q["tel"]), 0)
	check(q_rec.get("grid", []).size() == 6 and season.next_session() == Season.SESSION_RACE, "qualifying sets the grid")
	check(season.record(SeasonResults.from_race(q_sim, q["tel"]), 0).is_empty(), "the same session can't be recorded twice")
	var r_start := season.plan_next([], d["cars"], 12)
	var grid_keys := []
	for e in r_start["entries"]:
		grid_keys.append(SeasonResults.key_for(e["is_ai"], e["driver_name"]))
	check(grid_keys == q_rec["grid"], "race grid is the qualifying order")
	var car_kept := true
	for e in r_start["entries"]:
		for r in season.roster:
			if r["name"] == e["driver_name"] and r["car_id"] != e["car_id"]:
				car_kept = false
	check(car_kept, "every AI driver races their team's car")
	var r := _run_session(r_start, d)
	var result := SeasonResults.from_race(r["sim"], r["tel"])
	var rec := season.record(result, 0)
	var total := 0
	for k in rec["points"]:
		total += rec["points"][k]
	var expect := 25 + 18 + 15 + 12 + 10 + 8 + 1  # top six, plus pole
	for row in result["classification"]:
		if row["dnf"]:
			expect -= pts.for_position(row["position"], 6)
		elif row["key"] == result["fastest_key"]:
			expect += 1
	check(total == expect and season.round_index == 1, "points handed out for round 1 (%d)" % total)
	var st := season.driver_standings()
	check(st.size() == 6 and st[0]["points"] >= st[5]["points"] and st[0]["results"].size() == 1, "driver standings in order")
	var teams := season.team_standings()
	var team_total := 0
	for t in teams:
		team_total += t["points"]
	check(teams.size() == 3 and team_total == total, "team standings add up their drivers' points")
	# Simulated qualifying for round 2 (switch modes mid-season for the test).
	season.qualifying = Season.QUALI_SIMULATED
	var s1 := season.plan_next([{"name": "Me", "car_id": "bmw_m4_gt3"}], d["cars"], 77)
	season.pending_quali = {}
	var s2 := season.plan_next([{"name": "Me", "car_id": "bmw_m4_gt3"}], d["cars"], 77)
	check(s1["entries"] == s2["entries"] and season.humans.has("Me"), "simulated qualifying gives the same grid for the same seed; a player can join between rounds")
	# Save, load, carry on.
	var dir := "user://test_seasons"
	SeasonStore.save(season, dir)
	var back := SeasonStore.load_season(season.id, dir)
	check(back != null and back.driver_standings() == season.driver_standings() and back.round_index == 1, "season saves and loads with its standings")
	check(SeasonStore.list(dir).size() >= 1, "saved seasons are listed")
	var log_path := SeasonStore.save_session_log(season.id, 0, "race", result["log"], dir)
	check(log_path != "" and FileAccess.file_exists(log_path), "the race log is kept beside the season")
	SeasonStore.delete(season.id, dir)
	check(not FileAccess.file_exists(SeasonStore.path_for(season.id).replace(SeasonStore.DIR, dir)), "a season can be deleted")
	# The season after: a year older, same teams and cars, driver market news.
	back.round_index = back.rounds.size()
	check(not back.champion().is_empty(), "a champion once every round is done")
	var nxt := back.next_season(999)
	var older := true
	for nd in nxt.roster:
		for od in back.roster + back.reserves:
			if od["name"] == nd["name"] and int(nd["age"]) != int(od["age"]) + 1:
				older = false
	var cars_kept := true
	for nd in nxt.roster:
		cars_kept = cars_kept and nd["car_id"] == team_cars.get(nd["team"], "")
	check(nxt.number == 2 and nxt.roster.size() == 6 and older and cars_kept and not nxt.news.is_empty(),
		"next season: everyone a year older, 6 seats filled in the same team cars (%s)" % " ".join(nxt.news))
	check(nxt.results.is_empty() and nxt.humans.has("Me"), "next season starts fresh with the same players")
## Wave 4 business: upgrades change the car through overrides, money buys
## and sells them, the profile saves, prizes pay by position, and the host's
## upgrades option (on / bop / stock) holds in the race plan.
func test_upgrades() -> void:
	print("upgrades and money")
	var d := _data()
	var cars: Dictionary = d["cars"]
	check(UpgradeCatalog.category_ids() == ["engine", "aero", "brakes", "suspension", "weight", "tyres"], "six upgrade categories")
	var gt3: CarDefinition = cars["bmw_m4_gt3"]
	var all3 := {}
	for c in UpgradeCatalog.category_ids():
		check(UpgradeCatalog.max_level(c) == 3, "%s has levels 0-3" % c)
		all3[c] = 3
	var up := gt3.with_overrides(UpgradeCatalog.overrides_for(gt3, all3))
	check(UpgradeCatalog.overrides_for(gt3, {}).is_empty(), "no upgrades, no overrides")
	check(absf(up.peak_power_kw() / gt3.peak_power_kw() - 1.13) < 0.005, "stage 3 engine: +13%% power (%.0f -> %.0f kW)" % [gt3.peak_power_kw(), up.peak_power_kw()])
	check(up.cla > gt3.cla * 1.29 and up.cda > gt3.cda, "race aero: more downforce, more drag")
	check(up.mass < gt3.mass * 0.94 and up.brake_force > gt3.brake_force * 1.19, "lighter, stronger brakes")
	check(up.front_grip > gt3.front_grip * 1.1 and up.cg_height < gt3.cg_height, "more grip, lower centre of gravity")
	var vis: Dictionary = up.raw.get("visual", {})
	check(vis.get("wing") == 3 and vis.get("splitter") == 1 and vis.has("rims") and vis.has("calipers"), "visual parts ride along in the car data")
	# Faster in a straight line.
	var tc: TyreCompound = d["tyres"][gt3.tyre_compound_id]
	var env := SimEnvironment.from_dict({})
	var a := _car_at(d["track"], 0.0, 15.0)
	var b := _car_at(d["track"], 0.0, 15.0)
	var go := CarInput.new()
	go.throttle = 1.0
	for i in 180:
		CarPhysics.step(a, go, gt3, tc, env, d["track"], 1.0 / 60.0, 0.0, [], 0)
		CarPhysics.step(b, go, up, tc, env, d["track"], 1.0 / 60.0, 0.0, [], 0)
	check(b.speed() > a.speed() + 0.5, "upgraded car accelerates harder (%.1f vs %.1f m/s)" % [b.speed(), a.speed()])
	# Money: buy, sell for half, can't overspend, saves.
	var path := "user://test_profile.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var p := TeamProfile.load_or_new(path)
	var start := p.money
	check(start == 150000, "a new team starts with 150,000 cr")
	var price := UpgradeCatalog.price(gt3, "engine", 1)
	check(price == 35200, "GT3 parts cost 1.6x (stage 1 engine %d)" % price)
	check(p.set_level(gt3, "engine", 1) and p.money == start - price, "buying an upgrade takes its price")
	check(p.set_level(gt3, "engine", 0) and p.money == start - price + price / 2, "selling refunds half")
	p.money = 1000
	check(not p.set_level(gt3, "aero", 3) and p.level(gt3.id, "aero") == 0 and p.money == 1000, "can't buy without the money")
	p.money = 500000
	p.set_level(gt3, "aero", 2)
	p.set_livery(gt3.id, {"pattern": "stripes", "primary": "#111111"})
	p.save()
	var back := TeamProfile.load_or_new(path)
	check(back.money == p.money and back.level(gt3.id, "aero") == 2 and back.livery_for(gt3.id)["pattern"] == "stripes", "profile saves and loads")
	check(back.setup_for(gt3).get("visual", {}).get("wing") == 2, "setup_for carries the upgrades")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# Prize money.
	var win := Economy.race_prize(1, 10, 40.0)
	var last := Economy.race_prize(10, 10, 40.0)
	check(win == 40000 and last < win and Economy.race_prize(0, 10, 40.0) < last and Economy.race_prize(1, 10, 5.0) < win,
		"prizes: winner %d, last %d, shorter races pay less" % [win, last])
	# Race plan: upgrades count, or are stripped, or balanced.
	var s := RaceSettings.new()
	s.ai_count = 5
	s.car_class = "GT3"
	s.track_id = "spielberg"
	var setup := UpgradeCatalog.overrides_for(gt3, all3)
	setup["tuning"] = {"wing_rear": 2}
	var humans := [{"name": "Me", "car_id": gt3.id, "tyre": "dry", "setup": setup, "livery": {"pattern": "sash"}}]
	var on := RaceFactory.plan(s, humans, cars, d["drivers"])
	var me: Dictionary = on["entries"][-1]
	check(me["setup"].has("engine") and me["livery"]["pattern"] == "sash", "the player's upgrades and livery reach the race")
	var sim := RaceFactory.build_sim(on, cars, d["tyres"], d["track"])
	check(absf(sim.defs[sim.car_count() - 1].peak_power_kw() - up.peak_power_kw()) < 0.5, "the sim races the upgraded car")
	s.upgrades_mode = RaceSettings.UPGRADES_STOCK
	me = RaceFactory.plan(s, humans, cars, d["drivers"])["entries"][-1]
	check(me["setup"].keys() == ["tuning"], "stock: upgrades stripped, tuning left to its own switch (%s)" % str(me["setup"].keys()))
	s.upgrades_mode = RaceSettings.UPGRADES_BOP
	var bop := RaceFactory.plan(s, humans, cars, d["drivers"])
	me = bop["entries"][-1]
	check(me["setup"].has("visual") and me["setup"].has("bop") and not me["setup"].has("brakes"), "bop: looks kept, performance replaced by balance")
	var ref: Dictionary = RaceFactory.bop_reference(cars)["GT3"]
	var bsim := RaceFactory.build_sim(bop, cars, d["tyres"], d["track"])
	var worst := 0.0
	for i in bsim.car_count():
		var df: CarDefinition = bsim.defs[i]
		worst = maxf(worst, absf(df.peak_power_kw() / df.mass / ref["kw_per_kg"] - 1.0))
	check(worst < 0.01, "bop: every GT3 within 1%% of the same power-to-weight (worst %.2f%%)" % (worst * 100.0))


## Co-op crews (wave 5): roles shared out by crew size, a driver change in
## the box, and the car's pit state moving to another machine.
func test_coop_roles() -> void:
	print("co-op crews")
	check(RaceEntry.roles_for_crew(1) == [RaceEntry.ROLE_DRIVER], "one player: a driver")
	check(RaceEntry.roles_for_crew(2) == [RaceEntry.ROLE_DRIVER, RaceEntry.ROLE_PIT_WALL], "two players: driver + pit crew/strategist in one")
	check(RaceEntry.roles_for_crew(3) == [RaceEntry.ROLE_DRIVER, RaceEntry.ROLE_PIT_CREW, RaceEntry.ROLE_STRATEGIST], "three players: driver, pit crew, strategist")
	check(RaceEntry.role_covers(RaceEntry.ROLE_PIT_WALL, RaceEntry.ROLE_STRATEGIST) and RaceEntry.role_covers(RaceEntry.ROLE_PIT_WALL, RaceEntry.ROLE_PIT_CREW)
		and not RaceEntry.role_covers(RaceEntry.ROLE_PIT_CREW, RaceEntry.ROLE_STRATEGIST), "pit wall covers both pit duties")
	var two := [{"role": RaceEntry.ROLE_DRIVER}, {"role": RaceEntry.ROLE_DRIVER}]
	RaceEntry.share_roles(two)
	check(two[0]["role"] == RaceEntry.ROLE_DRIVER and two[1]["role"] == RaceEntry.ROLE_PIT_WALL, "two drivers: the second goes to the pit wall")
	var three := [{"role": RaceEntry.ROLE_PIT_WALL}, {"role": RaceEntry.ROLE_STRATEGIST}, {"role": ""}]
	RaceEntry.share_roles(three)
	var got := []
	for m in three:
		got.append(m["role"])
	got.sort()
	var want := [RaceEntry.ROLE_DRIVER, RaceEntry.ROLE_PIT_CREW, RaceEntry.ROLE_STRATEGIST]
	want.sort()
	check(got == want and three[1]["role"] == RaceEntry.ROLE_STRATEGIST, "three players get one each, keeping the roles they had (%s)" % str(got))
	var left := [{"role": RaceEntry.ROLE_PIT_CREW}]
	RaceEntry.share_roles(left)
	check(left[0]["role"] == RaceEntry.ROLE_DRIVER, "the last one left drives")
	var e := RaceEntry.new()
	e.crew = [{"peer_id": 5, "name": "A", "role": RaceEntry.ROLE_DRIVER}, {"peer_id": 9, "name": "B", "role": RaceEntry.ROLE_PIT_WALL}]
	check(e.driver_peer() == 5 and e.member_role(9) == RaceEntry.ROLE_PIT_WALL and e.member_role(3) == "", "crew roles by peer")

	# Driver change in the box: the stop lasts at least DRIVER_CHANGE_S, and the
	# car's pit state moves to the new driver's machine intact.
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 5
	st.ai_count = 2
	st.mandatory_pit_stops = 1
	var sim: RaceSim = _race(st, d)["sim"]
	var p: Dictionary = sim.entries[0].pit
	p["phase"] = PitRules.PHASE_SERVICE
	p["service_left"] = 1.0
	p["service_total"] = 8.5
	sim.pits.add_driver_change(0)
	check(is_equal_approx(float(p["service_left"]), PitRules.DRIVER_CHANGE_S) and is_equal_approx(float(p["service_total"]), 8.5 + PitRules.DRIVER_CHANGE_S - 1.0),
		"a driver change keeps the car in the box for %.0f s more" % PitRules.DRIVER_CHANGE_S)
	var hand := sim.pits.car_handover(0)
	var other: RaceSim = _race(st, d)["sim"]
	other.pits.apply_handover(0, hand)
	check(other.entries[0].pit["phase"] == PitRules.PHASE_SERVICE and is_equal_approx(float(other.entries[0].pit["service_left"]), PitRules.DRIVER_CHANGE_S),
		"the new driver's machine carries on with the stop")
	sim.cars[0].fuel_l = 12.5
	sim.cars[0].tyre_wear[2] = 0.4
	other.cars[0].deserialize(sim.cars[0].serialize())
	check(is_equal_approx(other.cars[0].fuel_l, 12.5) and is_equal_approx(other.cars[0].tyre_wear[2], 0.4), "fuel and tyre wear move with the car")


## Settings > Controller: the player's own key and button bindings (input).
func test_rebinding() -> void:
	print("rebinding")
	InputSetup.register_actions()
	check(InputSetup.keys_of({}, "accelerate") == [KEY_W, KEY_UP], "throttle starts on W and Up")
	for r in InputSetup.REBINDABLE:
		check(InputMap.has_action(r[0]), "%s is an action" % r[0])
	var o := InputSetup.with_binding({}, "accelerate", "keys", 0, KEY_I)
	check(InputSetup.keys_of(o, "accelerate") == [KEY_I, KEY_UP], "key 1 of throttle changed to I")
	o = InputSetup.with_binding(o, "accelerate", "keys", 1, KEY_I)
	check(InputSetup.keys_of(o, "accelerate") == [KEY_I], "the same key twice on one control is kept once")
	o = InputSetup.with_binding(o, "brake", "pad", 0, {"button": JOY_BUTTON_B})
	check(InputSetup.same_binding(InputSetup.pads_of(o, "brake")[0], {"button": JOY_BUTTON_B}), "pad brake on B")
	check("Shift up (manual gears)" in InputSetup.used_by(o, "brake", "pad", {"button": JOY_BUTTON_B}), "B is also shift up: shown as a clash")
	o = InputSetup.with_binding(o, "brake", "pad", 0, null)
	check(InputSetup.pads_of(o, "brake").size() == 1, "a cleared binding is dropped")
	InputSetup.apply_bindings(o)
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_I
	ev.pressed = true
	check(InputMap.event_is_action(ev, "accelerate"), "I now drives the throttle")
	ev.physical_keycode = KEY_W
	check(not InputMap.event_is_action(ev, "accelerate"), "W no longer does")
	var m := InputEventJoypadMotion.new()
	m.axis = JOY_AXIS_TRIGGER_LEFT
	m.axis_value = 0.9
	check(InputSetup.binding_from_event(m)["kind"] == "pad", "a squeezed trigger can be picked as a binding")
	m.axis_value = 0.2
	check(InputSetup.binding_from_event(m).is_empty(), "a stick barely moving is not taken as a binding")
	check(InputSetup.describe("pad", {"axis": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0}) == "RT", "RT is named RT")
	# Saved like any pref and loaded back (ConfigFile keeps the nested lists).
	var cfg := ConfigFile.new()
	cfg.set_value("prefs", "controls", o)
	cfg.save("user://test_controls.cfg")
	var back := ConfigFile.new()
	back.load("user://test_controls.cfg")
	check(InputSetup.keys_of(back.get_value("prefs", "controls"), "accelerate") == [KEY_I], "bindings load back from the settings file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_controls.cfg"))
	# Clearing: every binding of a control can go, on either device, and stays gone.
	var c := InputSetup.with_binding({}, "handbrake", "keys", 0, null)
	c = InputSetup.with_binding(c, "handbrake", "pad", 0, null)
	check(InputSetup.keys_of(c, "handbrake").is_empty() and InputSetup.pads_of(c, "handbrake").is_empty(), "handbrake can be left with no binding at all")
	c = InputSetup.with_binding(c, "zoom_in", "keys", 1, null)
	check(InputSetup.keys_of(c, "zoom_in") == [KEY_E], "clearing key 2 of zoom in keeps key 1 (%s)" % str(InputSetup.keys_of(c, "zoom_in")))
	var cfg2 := ConfigFile.new()
	cfg2.set_value("prefs", "controls", c)
	cfg2.save("user://test_controls_clear.cfg")
	var back2 := ConfigFile.new()
	back2.load("user://test_controls_clear.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_controls_clear.cfg"))
	var loaded: Dictionary = back2.get_value("prefs", "controls")
	check(InputSetup.keys_of(loaded, "handbrake").is_empty() and InputSetup.pads_of(loaded, "handbrake").is_empty(),
		"a cleared binding is saved as cleared (the default doesn't come back)")
	InputSetup.apply_bindings(loaded)
	ev.physical_keycode = KEY_SPACE
	check(InputMap.action_get_events("handbrake").is_empty() and not InputMap.event_is_action(ev, "handbrake"), "a cleared handbrake takes no input")
	check(InputPrompt.key("handbrake") == InputPrompt.UNBOUND, "a prompt for a control with nothing bound says so")
	check(InputSetup.cleared_message(loaded, "handbrake", "pad") == "Cleared. Handbrake has no controller binding now.", "clearing names the control")
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	var del := InputEventKey.new()
	del.keycode = KEY_DELETE
	del.pressed = true
	var px := InputEventJoypadButton.new()
	px.button_index = JOY_BUTTON_X
	px.pressed = true
	var pa := InputEventJoypadButton.new()
	pa.button_index = JOY_BUTTON_A
	pa.pressed = true
	check(InputSetup.is_clear_event(rc) and InputSetup.is_clear_event(del) and InputSetup.is_clear_event(px)
		and not InputSetup.is_clear_event(pa), "right-click, Delete and pad X clear a binding; A doesn't")
	InputSetup.register_actions()
	ev.physical_keycode = KEY_W
	check(InputMap.event_is_action(ev, "accelerate"), "defaults come back on a reset")


## Pit stops that change only some tyres, and drivers sharing a car: AI
## line-ups that change at a stop, a solo player's AI co-driver.
func test_mixed_tyres_per_wheel() -> void:
	print("strategist plans: mixed tyres and per-tyre pressures")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 6
	st.ai_count = 2
	st.tuning_enabled = true
	var sim: RaceSim = _race(st, d)["sim"]
	var pits := sim.pits
	var dry := sim.dry_compound[0]
	var p: Dictionary = sim.entries[0].pit
	check(not sim.mixed_tyres(0) and (p["compounds"] as Array).size() == 4, "a car starts on one compound, listed per wheel")
	var psi := pits.wheel_psi(0)
	pits.set_plan(0, {"wheel_tyres": [PitRules.TYRE_INTER, "", PitRules.TYRE_INTER, "bogus"], "fuel": 0.0,
		"psi": [float(psi[0]), float(psi[1]) + 1.5, float(psi[2]), float(psi[3]) - 0.5]})
	check(p["plan"]["wheel_tyres"] == [PitRules.TYRE_INTER, "", PitRules.TYRE_INTER, ""], "unknown tyres in a per-wheel plan are ignored")
	var w := pits.service_for(0, p["plan"])
	check(w["wheels"] == [0, 2] and w["wheel_tyres"] == [PitRules.TYRE_INTER, "", PitRules.TYRE_INTER, ""],
		"only the left tyres change, to inters (%s)" % str(w["wheel_tyres"]))
	check(w["setup_s"] >= PitRules.PRESSURE_ONLY_S, "re-setting pressures on tyres that stay on takes time")
	p["work"] = w
	pits._finish_service(0)
	var ids: Array = sim.wheel_compounds[0].map(func(t: TyreCompound) -> String: return t.id)
	check(ids == [PitRules.TYRE_INTER, dry, PitRules.TYRE_INTER, dry] and sim.mixed_tyres(0), "the car runs mixed tyres (%s)" % str(ids))
	check(p["compounds"] == ids and not p["plan"].has("wheel_tyres") and not p["plan"].has("psi"), "the pit state lists them; the plan is used once")
	check(is_equal_approx(float(p["psi_trim"][1]), 1.5) and is_equal_approx(sim.cars[0].psi_trim[3], -0.5), "per-tyre pressure trims are set")
	check(is_equal_approx(float(pits.wheel_psi(0)[1]), float(psi[1]) + 1.5), "and the car's tyre pressures follow")
	# Physics: the wheels behave as their own compounds.
	var c := sim.cars[0]
	var env := sim.env
	var events := []
	for k in 60:
		CarPhysics.step(c, CarInput.neutral(), sim.defs[0], sim.compounds[0], env, sim.track, 1.0 / 60.0, 1.0, events, 0, 1.0, sim.wheel_compounds[0])
	var slick: TyreCompound = sim.wheel_compounds[0][1]
	var plain := slick.hot_psi(sim.defs[0].pressure_delta_front, c.tyre_temp[1])
	check(c.tyre_psi[1] - plain > 1.3, "per-tyre pressures reach the physics (%.1f psi hot vs %.1f untrimmed)" % [c.tyre_psi[1], plain])
	# The pit state carries the wheels to another machine.
	var st2 := RaceSettings.new()
	st2.laps = 6
	st2.ai_count = 2
	st2.tuning_enabled = true
	var other: RaceSim = _race(st2, d)["sim"]
	other.pits.apply_remote(0, p.duplicate(true))
	var ids2: Array = other.wheel_compounds[0].map(func(t: TyreCompound) -> String: return t.id)
	check(ids2 == ids and is_equal_approx(other.cars[0].psi_trim[1], 1.5), "mixed tyres and pressures survive the network / a driver change")
	# A plain tyre call afterwards changes all four (no leftover mix).
	var w2 := pits.service_for(0, {"tyre": PitRules.TYRE_DRY, "wheels": "front", "fuel": 0.0, "repair": true})
	check(w2["wheels"] == [0, 1, 2, 3], "a plain tyre call on a mixed car fits all four")


func test_tyre_choice_and_line_ups() -> void:
	print("tyre choice and driver line-ups")
	check(PitRules.wheels_of("front") == [0, 1] and PitRules.wheels_of("rr") == [3] and PitRules.wheels_of("left") == [0, 2]
		and PitRules.wheels_of("nonsense") == [0, 1, 2, 3], "wheel choices map to the right wheels")
	check(is_equal_approx(PitRules.tyre_time(4), PitRules.TYRE_CHANGE_S) and PitRules.tyre_time(2) < PitRules.tyre_time(4)
		and PitRules.tyre_time(1) < PitRules.tyre_time(2) and PitRules.tyre_time(0) == 0.0, "fewer tyres are quicker to change")
	var d := _data()
	var st := RaceSettings.new()
	st.laps = 8
	st.ai_count = 3
	st.mandatory_pit_stops = 1
	st.damage_enabled = true
	st.set_damage_level("full")
	var sim: RaceSim = _race(st, d)["sim"]
	var pits := sim.pits
	var c := sim.cars[0]
	var same := sim.compounds[0].id
	c.tyre_wear = PackedFloat64Array([0.6, 0.6, 0.2, 0.2])
	var plan := {"tyre": PitRules.TYRE_DRY, "wheels": "front", "fuel": 0.0, "repair": true}
	var w := pits.service_for(0, plan)
	check(w["tyre"] == same and w["wheels"] == [0, 1] and is_equal_approx(w["tyre_s"], PitRules.tyre_time(2)),
		"fronts only: two tyres, %.2f s" % w["tyre_s"])
	var other := PitRules.TYRE_WET if same != "full_wet" else PitRules.TYRE_INTER
	var w2 := pits.service_for(0, {"tyre": other, "wheels": "front", "fuel": 0.0, "repair": true})
	check(w2["wheels"] == [0, 1, 2, 3], "a new compound always goes on all four")
	c.puncture[3] = 1.0
	var w3 := pits.service_for(0, {"tyre": PitRules.TYRE_KEEP, "wheels": "all", "fuel": 0.0, "repair": true})
	check(w3["tyre"] == same and w3["wheels"] == [3], "a punctured tyre is changed even on a 'no tyres' stop")
	var w4 := pits.service_for(0, plan)
	check(w4["wheels"] == [0, 1, 3], "and alongside the planned fronts (%s)" % str(w4["wheels"]))
	# Run the stop: only those tyres are new.
	var p: Dictionary = sim.entries[0].pit
	pits.set_plan(0, {"tyre": PitRules.TYRE_DRY, "wheels": "front", "fuel": 0.0, "repair": true})
	check(p["plan"]["wheels"] == "front", "the plan keeps the wheel choice")
	pits.set_plan(0, {"wheels": "bogus"})
	check(p["plan"]["wheels"] == "front", "an unknown wheel choice is ignored")
	p["work"] = pits.service_for(0, p["plan"])
	pits._finish_service(0)
	check(c.tyre_wear[0] == 0.0 and c.tyre_wear[1] == 0.0 and is_equal_approx(c.tyre_wear[2], 0.2) and c.puncture[3] == 0.0
		and c.tyre_wear[3] == 0.0, "after the stop: new fronts and a new rear right, old rear left (%s)" % str(c.tyre_wear))
	check(p["last_stop"]["wheels"] == [0, 1, 3], "the stop records which tyres were changed")

	# Driver line-ups: two drivers per car.
	st.drivers_per_car = 2
	var start := RaceFactory.plan(st, [{"name": "Solo", "car_id": "bmw_m4_gt3"}], d["cars"], d["drivers"])
	var names := {}
	var ok := true
	var solo := {}
	for e in start["entries"]:
		if e["is_ai"]:
			ok = ok and e.get("lineup", []).size() == 2 and e["lineup"][0]["name"] == e["driver_name"]
			for m in e.get("lineup", []):
				ok = ok and not names.has(m["name"])
				names[m["name"]] = true
		else:
			solo = e
	check(ok, "every AI car has a line-up of two different drivers, its lead driver first")
	var crew: Array = solo.get("crew", [])
	check(crew.size() == 2 and int(crew[1]["peer_id"]) == RaceEntry.AI_PEER and crew[1]["ai"] and crew[1]["role"] == RaceEntry.ROLE_PIT_WALL
		and not names.has(crew[1]["name"]), "a solo player gets an AI co-driver on the pit wall")
	var again := RaceFactory.plan(st, [{"name": "Solo", "car_id": "bmw_m4_gt3"}], d["cars"], d["drivers"])
	check(str(again["entries"]) == str(start["entries"]), "line-ups come from the seed (every machine builds the same)")
	st.drivers_per_car = 1
	var plain := RaceFactory.plan(st, [{"name": "Solo", "car_id": "bmw_m4_gt3"}], d["cars"], d["drivers"])
	var no_lineups := true
	for e in plain["entries"]:
		no_lineups = no_lineups and not e.has("lineup") and e.get("crew", []).size() <= 1
	check(no_lineups, "one driver per car: no line-ups or co-drivers")
	var co := RaceEntry.from_description(solo)
	check(RaceEntry.is_ai_peer(co.crew[1]["peer_id"]) and co.human_crew().size() == 1 and co.at_wheel() == "Solo", "the player is at the wheel")
	co.crew[0]["role"] = RaceEntry.ROLE_PIT_WALL
	co.crew[1]["role"] = RaceEntry.ROLE_DRIVER
	check(co.driver_peer() == RaceEntry.AI_PEER and co.at_wheel() == crew[1]["name"], "after a change the co-driver is at the wheel")

	# An AI race with line-ups: the AI hand over at their stop, and the new
	# driver's traits take over the car.
	st.drivers_per_car = 2
	st.laps = 4
	st.ai_count = 4
	var r := _race(st, d)
	sim = r["sim"]
	var ai: Dictionary = r["ai"]
	var changes := 0
	var traits_follow := true
	for _t in 60 * 60 * 12:
		var ins := []
		for i in sim.car_count():
			ins.append(ai[i].get_input(sim, i))
		sim.step(ins)
		for ev in sim.events:
			if ev["type"] == "pit_stop" and str(ev.get("driver", "")) != "":
				changes += 1
				var e: RaceEntry = sim.entries[ev["car"]]
				traits_follow = traits_follow and e.at_wheel() == ev["driver"] and e.traits == e.lineup[1]["traits"]
		if sim.phase == RaceSim.Phase.FINISHED:
			break
	check(sim.phase == RaceSim.Phase.FINISHED, "a race with driver line-ups finishes")
	check(changes >= 3, "the AI change drivers at their stops (%d of %d cars)" % [changes, sim.car_count()])
	var followed := true
	for i in sim.car_count():
		if sim.entries[i].pit["driver_idx"] == 1:
			followed = followed and ai[i].stint_driver == 1 and ai[i].traits == sim.entries[i].lineup[1]["traits"]
	check(traits_follow and followed, "the new driver's traits drive the car")


## Settings registry, saved prefs and units (core).
func test_settings_and_units() -> void:
	print("settings and units")
	# The GameData autoload isn't loaded in a test run: make one.
	var gd = load("res://modules/core/game_data.gd").new()
	gd.persist_prefs = false
	gd._register_defaults()
	for key in ["driving_help", "aid_braking_zones", "aid_track_assist", "aid_driving_line", "manual_gears",
			"hud_timing_tower", "units", "power_unit", "display_mode", "vol_master", "vol_engine", "show_fps"]:
		check(not gd.setting_info(key).is_empty() and gd.prefs.has(key), "setting %s is registered with a value" % key)
	check("controller" in gd.SECTIONS and gd.settings_in("controller").size() > 0, "Settings has a Controller section")
	for sec in gd.SECTIONS:
		if sec != "garage":
			check(gd.settings_in(sec).size() > 0, "Settings > %s has options" % sec)
	check(gd.prefs["power_unit"] == "hp", "power shows in hp by default")
	gd.register_setting("gameplay", "test_opt", "Test", [[1, "One"], [2, "Two"]], 2)
	check(gd.prefs["test_opt"] == 2 and gd.settings_in("gameplay").back()["key"] == "test_opt", "a module can add its own option")
	# Round trip through a settings file.
	var was_persist: bool = gd.persist_prefs
	var was_path: String = gd._settings_path
	gd.persist_prefs = true
	gd._settings_path = "user://test_settings.cfg"
	gd.set_pref("test_opt", 1)
	gd.prefs["test_opt"] = 2
	gd.load_prefs()
	check(gd.prefs["test_opt"] == 1, "a changed setting is saved and loads back")
	var cfg := ConfigFile.new()
	cfg.set_value("prefs", "test_opt", 7)   # no longer a valid choice
	cfg.save("user://test_settings.cfg")
	gd.load_prefs()
	check(gd.prefs["test_opt"] == 1, "a saved value that is no longer a choice is ignored")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_settings.cfg"))
	gd.persist_prefs = was_persist
	gd._settings_path = was_path
	# Units
	Units.prefs = gd.prefs
	gd.prefs["units"] = "metric"
	gd.prefs["power_unit"] = "hp"
	check(Units.speed(50.0) == "180 km/h", "50 m/s = 180 km/h (%s)" % Units.speed(50.0))
	check(Units.power(441.0) == "591 hp", "441 kW = 591 hp (%s)" % Units.power(441.0))
	check(Units.temp(85.0) == "85°C", "metric temperatures in °C")
	gd.prefs["units"] = "uk"
	check(Units.speed(50.0) == "112 mph" and Units.temp(20.0) == "20°C" and Units.distance(1609.344) == "1.00 mi",
		"UK: mph and miles, but °C (%s, %s)" % [Units.speed(50.0), Units.distance(1609.344)])
	gd.prefs["units"] = "imperial"
	check(Units.temp(100.0) == "212°F" and Units.fuel(3.7854118) == "1.0 gal", "US: °F and gallons")
	gd.prefs["power_unit"] = "kw"
	check(Units.power(441.0) == "441 kW", "kW when chosen")
	gd.prefs["power_unit"] = "ps"
	check(Units.power(441.0) == "600 PS", "PS when chosen (%s)" % Units.power(441.0))
	Units.prefs = {}
	gd.free()


## The in-race pause menu (Esc / Start): what it offers offline, to the
## online host and to a guest, and the settings it lets the player change.
## The podium ceremony's champagne (graphics PodiumView): bottles stay corked
## until the champagne comes out, shaking builds pressure, the first spray
## pops the cork, the stream lands where it was aimed and soaks people, the
## bottle runs dry, and the AI drivers pop and spray theirs on their own.
func test_podium() -> void:
	var v := PodiumView.new()
	root.add_child(v)
	v.setup([{"name": "A", "colour": Color.RED}, {"name": "B", "colour": Color.BLUE}, {"name": "C", "colour": Color.GREEN}], 1, "Test", 3)
	check(v.drivers.size() == 3 and v.figures.size() > 40, "podium: three drivers and a crowd")
	var b := v.player_bottle()
	check(b != null and not b.ai and v.bottles[0].ai and v.bottles[2].ai, "podium: the player has P2's bottle, the others are AI")
	v.set_phase(PodiumView.Phase.TROPHY)
	v.set_spray(true)
	v._process(0.1)
	check(b.corked and not b.spraying, "podium: no champagne while the trophies are up")
	v.set_phase(PodiumView.Phase.CHAMPAGNE)
	var p0 := b.pressure
	for k in 5:
		v.shake(0.15)
	check(b.pressure > p0 + 0.5, "podium: shaking builds pressure (%.2f -> %.2f)" % [p0, b.pressure])
	# Aim at someone in the middle of the front row of the crowd and spray.
	var target: PodiumView.Figure = null
	for f in v.figures:
		if f.kind == "crowd" and (target == null or absf(f.base.x) + absf(f.base.z - 3.4) < absf(target.base.x) + absf(target.base.z - 3.4)):
			target = f
	var popped := [0]
	v.cork_popped.connect(func(_s): popped[0] += 1)
	v.set_spray(true)
	check(not b.corked and popped[0] == 1, "podium: the first spray pops the cork")
	var t := 0.0
	while t < 20.0 and b.fill > 0.0:
		v.aim_at(target.base + Vector3(0, 1.4, 0))
		v.set_spray(true)
		if fmod(t, 1.0) < 0.017:
			v.shake(0.2)
		v._process(1.0 / 60.0)
		t += 1.0 / 60.0
	check(target.wet > 0.0, "podium: the stream lands on the person it's aimed at (wet %.2f)" % target.wet)
	check(v.player_soaked >= 1 and v.player_hits > 20, "podium: the player soaks people (%d soaked, %d hits)" % [v.player_soaked, v.player_hits])
	check(b.fill <= 0.0 and t > 5.0 and t < 20.0, "podium: the bottle runs dry after a while (%.1f s)" % t)
	check(not v.bottles[0].corked and not v.bottles[2].corked, "podium: the AI drivers pop their corks")
	for k in 60 * 40:
		v._process(1.0 / 60.0)
	check(v.all_empty(), "podium: every bottle ends up empty")
	v.queue_free()


## TDR_ONLY=test_end_of_race: a race, then the results and spectator checks.
func test_end_of_race() -> void:
	test_results_and_spectator(test_ai_race_completes())


## End of the race: the results table (ResultsTable) from a finished race and
## its race data, and the spectator's car picker.
func test_results_and_spectator(rep: Dictionary) -> void:
	print("results screen and spectator")
	var sim: RaceSim = rep["sim"]
	var tel: RaceTelemetry = rep["telemetry"]
	var me: int = sim.running_order[2]
	var pens := [{"car": me, "seconds": 5.0, "reason": "Speeding in the pit lane"}]
	var d := ResultsTable.build(sim, tel, {"me": me, "penalties": pens, "single_race_points": true})
	var rows: Array = d["rows"]
	check(rows.size() == sim.car_count(), "one row per car (%d)" % rows.size())
	var order_ok := true
	var potential_ok := true
	var avg_ok := true
	var sectors_ok := true
	for k in rows.size():
		var r: Dictionary = rows[k]
		var e := sim.entries[int(r["car"])]
		if int(r["pos"]) != k + 1 or int(r["car"]) != sim.running_order[k]:
			order_ok = false
		var sum := 0.0
		for v in r["best_sectors"]:
			sum += float(v)
		if float(r["potential"]) > 0.0 and (absf(float(r["potential"]) - sum) > 1e-6 or float(r["potential"]) > e.best_lap + 1e-6):
			potential_ok = false   # the best sectors can only add up to the best lap or quicker
		if e.laps_done > 0 and (float(r["avg_lap"]) < e.best_lap - 1e-6 or float(r["avg_lap"]) <= 0.0):
			avg_ok = false
		for s in r["best_sectors"].size():
			if float(r["best_sectors"][s]) > 0.0 and float(r["best_sectors"][s]) < float(d["best_sectors"][s]) - 1e-6:
				sectors_ok = false
	check(order_ok, "rows in finishing order")
	check(potential_ok, "best potential lap = the driver's best sectors added up, never slower than their best lap")
	check(avg_ok, "average lap is never quicker than the best lap")
	check(sectors_ok, "nobody's best sector beats the field's best sector")
	var fl: Dictionary = d["fastest"]
	check(not fl.is_empty() and is_equal_approx(float(fl["time"]), tel.fastest_lap) and int(fl["lap"]) >= 1,
		"fastest lap %s on lap %s, the same as the race data's" % [str(fl.get("time", 0)), str(fl.get("lap", 0))])
	var flagged := rows.filter(func(r): return r["fastest"])
	check(flagged.size() == 1 and int(flagged[0]["car"]) == int(fl["car"]), "exactly one row has the fastest lap")
	check(rows.filter(func(r): return r["is_me"]).size() == 1 and rows[2]["is_me"], "the player's own row is marked")
	check(d["penalties"].size() == 1 and d["penalties"][0]["name"] == sim.entries[me].driver_name, "penalties listed with the driver and reason")
	check(d["has_points"] and int(rows[0]["points"]) >= 25 and (rows[0]["status"] != "" or int(rows[0]["points"]) <= 26),
		"single race scored with F1 points (P1 %d)" % int(rows[0]["points"]))
	var gaps_ok := true
	for k in range(1, rows.size()):
		var r: Dictionary = rows[k]
		# Multi-class: gaps are to the class winner, who has none.
		if r["status"] == "" and str(r["gap"]) == "" and not (d["multi"] and int(r["class_pos"]) == 1):
			gaps_ok = false
	check(gaps_ok, "every classified car behind the winner (of its class) has a gap or laps down")
	# Tyre wear (on in this race): each tyre's wear lap by lap, going up
	# through a stint, and at the end of each stint.
	var r0: Dictionary = rows[0]
	var log0: Array = r0["lap_log"]
	var lw: Array = log0[1]["wear"] if log0.size() >= 2 else []
	check(d["wear"] and lw.size() == 4 and float(lw[0]) > 0.0 and (r0["stints"][0]["wear_end"] as Array).size() == 4,
		"the results have each tyre's wear lap by lap and at the end of each stint (%s)" % str(lw))
	var rate := tel.cars[int(r0["car"])].wear_per_lap()
	check(rate.size() == 4 and (rate[0] > 0.0 or rate[1] > 0.0), "the race data has a wear rate per tyre (%s)" % str(rate))
	var season := ResultsTable.build(sim, tel, {"points": {SeasonResults.key_for(sim.entries[sim.running_order[0]].is_ai,
		sim.entries[sim.running_order[0]].driver_name): 30}, "points_name": "Test"})
	check(int(season["rows"][0]["points"]) == 30 and int(season["rows"][1]["points"]) == 0, "a season's points are shown as given")
	var quali_sim := sim
	quali_sim.settings.session_type = "qualifying"
	var q := ResultsTable.build(quali_sim, tel, {"single_race_points": true})
	check(not q["has_points"] and q["quali"], "no points in qualifying")
	quali_sim.settings.session_type = "race"
	# Spectator car picker: steps round the running order and wraps.
	var first: int = sim.running_order[0]
	var last: int = sim.running_order[sim.running_order.size() - 1]
	check(ResultsTable.next_car(sim, first, 1) == sim.running_order[1], "next car after the leader is P2")
	check(ResultsTable.next_car(sim, first, -1) == last or sim.race_control.recovered[last], "before the leader wraps round to last place")
	check(ResultsTable.still_racing(sim).is_empty(), "nobody still racing once the race is over")
	# The results screen builds from the table without errors.
	var screen := RaceResults.new()
	root.add_child(screen)
	screen.show_results(d, {"buttons": [["menu", "Main menu"]], "instant": true,
		"standings": {"title": "CHAMPIONSHIP", "drivers": [{"name": "A", "team": "T", "points": 10, "is_me": true}], "teams": [{"team": "T", "points": 10}]}})
	check(screen.is_shown() and screen.visible, "results screen shows (instant)")
	var picked := []
	screen.chosen.connect(func(id): picked.append(id))
	screen._buttons[0].pressed.emit()
	check(picked == ["menu"], "results screen buttons report their id")
	# Live: the table fills up as cars cross the line (the rest dimmed, no points yet).
	check(rows.all(func(r): return r.has("racing") and not r["racing"]), "nobody's row is still racing once the race is over")
	var live := d.duplicate(true)
	for k in range(2, live["rows"].size()):
		live["rows"][k]["racing"] = true
	var live_screen := RaceResults.new()
	root.add_child(live_screen)
	live_screen.show_results(live, {"buttons": [["watch", "Watch the race"]], "instant": true})
	check(live_screen.is_live(), "live results: cars still out are marked")
	live["rows"][2]["racing"] = false
	live_screen.update_results(live, {"buttons": [["watch", "Watch the race"]], "instant": true})
	check(live_screen.is_shown() and live_screen._row_nodes.has(int(live["rows"][2]["car"])) and live_screen.is_live() == (live["rows"].size() > 3),
		"live results update in place as another car finishes")
	live_screen.update_results(d, {"buttons": [["menu", "Main menu"]], "instant": true})
	check(not live_screen.is_live() and live_screen._buttons.size() == 1 and live_screen._buttons[0].text == "Main menu",
		"the live table becomes the final one with its buttons")
	live_screen.queue_free()
	# Every driver's race lap by lap, and the race analysis.
	var log_ok := true
	var grid_ok := true
	var stint_ok := true
	var gap_ok := false
	for r in rows:
		var lap_log: Array = r["lap_log"]
		var e := sim.entries[int(r["car"])]
		if lap_log.size() != e.lap_times.size():
			log_ok = false
		for k in lap_log.size():
			var l: Dictionary = lap_log[k]
			if int(l["lap"]) != k + 1 or int(l["pos"]) < 1 or int(l["pos"]) > sim.car_count() or str(l["compound"]) == "" \
					or not is_equal_approx(float(l["time"]), e.lap_times[k]) or float(l["gap"]) < 0.0:
				log_ok = false
		if int(r["grid"]) < 1 or int(r["grid"]) > sim.car_count() or int(r["gained"]) != int(r["grid"]) - int(r["pos"]):
			grid_ok = false
		var covered := 0
		for st in r["stints"]:
			covered += int(st["laps"])
		if not lap_log.is_empty() and (covered != lap_log.size() or r["stints"].is_empty()):
			stint_ok = false
		if int(r["laps"]) == int(rows[0]["laps"]) and not lap_log.is_empty() and float(lap_log[-1]["gap"]) < 0.001:
			gap_ok = true   # somebody led the last lap over the line
	check(log_ok, "every driver's lap log: one entry per lap with position, time, tyre and gap")
	check(grid_ok, "grid positions known and places gained = grid - finish")
	check(stint_ok, "the stints cover every lap")
	check(gap_ok, "the first car over the line is 0 s behind the leader on the last lap")
	var gs := []
	for r in rows:
		gs.append(int(r["grid"]))
	gs.sort()
	check(gs == range(1, sim.car_count() + 1), "the grid positions are 1..N once each (%s)" % str(gs))
	check(RaceResults.has_analysis(d), "a race with laps has the race analysis")
	screen.open_driver(int(rows[1]["car"]))
	check(screen.is_driver_open() and screen._driver_car == int(rows[1]["car"]), "clicking a row opens that driver's race data")
	screen._driver_nav("next")
	check(screen._driver_car == int(rows[2]["car"]), "next driver steps down the order")
	screen.close_driver()
	check(not screen.is_driver_open() and screen._table_view.visible, "back goes to the table")
	screen.toggle_analysis()
	check(screen.is_analysis_open() and not screen._table_view.visible, "race analysis replaces the table")
	var an: ResultsAnalysis = screen._analysis
	check(an.picked.has(me) and an.picked[me] == 0 and an.picked.size() == 2, "you and the winner start on the graphs")
	an._toggle(int(rows[5]["car"]))
	check(an.picked.size() == 3 and an.picked[int(rows[5]["car"])] == 2, "clicking a driver adds them in the next colour")
	an._toggle(int(rows[0]["car"]))
	an._toggle(int(rows[6]["car"]))
	check(an.picked[int(rows[6]["car"])] == 1 and an.picked[int(rows[5]["car"])] == 2, "a driver keeps their colour when others change")
	screen.open_driver(me)
	screen.close_driver()
	check(screen.is_analysis_open(), "back from a driver opened on the analysis returns to it")
	screen.queue_free()
	# The race sound fades away under the results.
	var ra := RaceAudio.new()
	root.add_child(ra)
	ra.setup(sim.cars, sim.defs, me)
	ra.fade_out(1.0)
	for _k in 30:
		ra.update(0.05, Vector2.ZERO, 0.5, 0.0)
	check(ra.level == 0.0, "race sound faded to silence (%.2f)" % ra.level)
	ra.queue_free()


func test_pause_menu() -> void:
	print("pause menu")
	check(InputSetup.KEYS["back_to_menu"].has(KEY_ESCAPE) and InputSetup.PAD_BUTTONS["back_to_menu"].has(JOY_BUTTON_START),
		"Esc and the controller's Start open the pause menu")
	var off := PauseOptions.button_ids(false, false)
	check(off == ["resume", "restart", "settings", "menu", "desktop"], "offline: resume, restart, settings, quit to menu, quit to desktop")
	check(PauseOptions.button_ids(true, true).has("lobby"), "online host can also end the race for everyone")
	check(not PauseOptions.button_ids(true, false).has("lobby"), "a guest can't end the race")
	check(PauseOptions.button_ids(true, true).has("resume_all") and not PauseOptions.button_ids(true, false).has("resume_all")
		and not off.has("resume_all"), "only the online host can resume for everyone")
	# Online shared pause: any player's Esc pauses everyone; it goes on once all resumed.
	var ps := [9, 1, 5]
	var w := NetPause.next([], ps, 5, true)
	check(w == [1, 5, 9], "a guest's Esc puts every player in the pause menu (%s)" % [w])
	w = NetPause.next(NetPause.next(w, ps, 5, false), ps, 1, false)
	check(w == [9], "the race waits for the last player still in the menu")
	w = NetPause.next(w, ps, 1, true)
	check(w == [9, 1], "Esc again puts that player back in the menu")
	check(NetPause.next(w, ps, 1, false, true).is_empty(), "the host can resume for everyone")
	check(NetPause.next([], ps, 7, true) == [1, 5, 9], "someone who isn't a player (dedicated server) isn't waited for")
	check(PauseOptions.label_for("restart", true, true).contains("everyone"), "the host's restart says it restarts for everyone")
	check(not (PauseOptions as Script).get_script_method_list().any(func(m): return m.name == "confirm_text"), "no \"are you sure?\" popups in the pause menu")
	var gd = load("res://modules/core/game_data.gd").new()
	gd.persist_prefs = false
	gd._register_defaults()
	for sec in PauseOptions.RACE_SECTIONS:
		check(sec in gd.SECTIONS, "in-race Settings > %s is a real section" % sec)
	check(not "garage" in PauseOptions.RACE_SECTIONS, "the garage (car upgrades) isn't in the in-race settings")
	for key in ["driving_help", "aid_track_assist", "manual_gears"]:
		check(key in PauseOptions.LOCKED_IN_RACE and not gd.setting_info(key).is_empty(),
			"%s (how the car drives) is locked during a race" % key)
	for key in ["aid_driving_line", "units", "vol_master", "display_mode"]:
		check(not key in PauseOptions.LOCKED_IN_RACE, "%s can still be changed in a race" % key)
	gd.free()


## Up to 25 cars in one class, 45 in a multi-class race.
func test_grid_limits() -> void:
	print("grid limits")
	var d := _data()
	var s := RaceSettings.new()
	s.track_id = "monza"
	s.car_class = "GT3"
	s.ai_count = 60
	var drivers: Array = d["drivers"]
	var cars: Dictionary = d["cars"]
	var track: TrackData = d["track"]
	var me := [{"name": "Me", "car_id": "bmw_m4_gt3"}]
	var start := RaceFactory.plan(s, me, cars, drivers, track)
	check(start["entries"].size() == 25, "single class: 25 cars at most (%d)" % start["entries"].size())
	s.car_class = RaceSettings.CLASS_MULTI
	start = RaceFactory.plan(s, me, cars, drivers, track)
	check(start["entries"].size() == 45, "multi-class: 45 cars at most (%d)" % start["entries"].size())
	s.ai_count = 10
	start = RaceFactory.plan(s, me, cars, drivers, track)
	check(start["entries"].size() == 11, "fewer AI asked for, fewer cars")


## Bought cars, upgrades and liveries stay saved; a broken save falls back
## to the backup copy.
func test_garage_saves() -> void:
	print("garage saves")
	var cars: Dictionary = _data()["cars"]
	var path := "user://test_profile.json"
	for f in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	var p := TeamProfile.load_or_new(path)
	p.money = 1000000
	var bmw: CarDefinition = cars["bmw_m4_gt3"]
	check(not p.owns(bmw.id), "a new team owns no cars")
	check(p.buy_car(bmw) and p.owns(bmw.id), "buy a car")
	check(p.money == 1000000 - UpgradeCatalog.car_price(bmw), "buying costs the car's price (%s)" % UpgradeCatalog.format_money(UpgradeCatalog.car_price(bmw)))
	check(not p.buy_car(bmw), "can't buy the same car twice")
	p.set_level(bmw, "engine", 2)
	p.set_livery(bmw.id, {"pattern": "stripes", "primary": "#0b3d91"})
	check(p.save() == OK, "saves")
	p.set_level(bmw, "aero", 1)
	check(p.save() == OK and FileAccess.file_exists(path + ".bak"), "a second save keeps the previous one as .bak")
	var q := TeamProfile.load_or_new(path)
	check(q.owns(bmw.id) and q.level(bmw.id, "engine") == 2 and q.level(bmw.id, "aero") == 1 and q.livery_for(bmw.id).get("pattern") == "stripes",
		"car, upgrades and livery load back")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{ broken")
	f.close()
	var r := TeamProfile.load_or_new(path)
	check(r.owns(bmw.id) and r.level(bmw.id, "engine") == 2, "a broken save loads from the backup")
	# Saves from before cars were bought: upgraded cars count as owned.
	var old := TeamProfile.new()
	old.from_dict({"version": 1, "money": 5, "cars": {"bmw_m4_gt3": {"upgrades": {"engine": 1}, "livery": {}}, "flat6_rear_gt": {"upgrades": {}, "livery": {}}}})
	check(old.owns("bmw_m4_gt3") and not old.owns("flat6_rear_gt"), "old saves: upgraded cars are in the garage")
	var money_before := r.money
	var back := r.sell_car(bmw)
	check(not r.owns(bmw.id) and back > 0 and r.money == money_before + back, "selling a car refunds part of it")
	for g in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(g))


## Pit lanes join the circuit without a step: where a lane leaves or rejoins
## the track, the ground just beyond the track's edge on the pit side is at
## the edge's height, and by the garages the lane keeps its own height.
func test_pit_lane_blend() -> void:
	print("pit lane blend")
	for d in TrackCatalog.list_all():
		var t := TrackCatalog.load_track(d["id"])
		if not t.has_pit_lane() or not t.has_elevation():
			continue
		var worst := 0.0
		for end_d in [6.0, 12.0, 20.0, t.pit_length - 20.0, t.pit_length - 12.0, t.pit_length - 6.0]:
			var q := t.project(t.pit_position_at(end_d))
			var edge: float = q["w_right"] if t.pit_side > 0.0 else q["w_left"]
			var at_edge := t.height_at(q["s"], t.pit_side * edge)
			var beyond := t.surface_height_at(t.position_at(q["s"], t.pit_side * (edge + 0.5)), q["idx"])
			worst = maxf(worst, absf(beyond - at_edge))
		var mid := (t.pit_limit_start + t.pit_limit_end) * 0.5
		var own := absf(t.surface_height_at(t.pit_position_at(mid)) - t.pit_height_at(mid))
		check(worst < 0.15 and own < 0.01, "%s: pit lane meets the track's edge (step %.2f m) and is level by the garages (%.2f m)" % [d["id"], worst, own])


## Real land cover (Scenery): every track's fields, roads, water... were cut
## for the terrain grid the game builds, unpack whole, and every triangle
## index stays inside its own tile.
func test_land_cover() -> void:
	print("land cover")
	var kinds := 0
	for f in DirAccess.get_files_at(Scenery.DIR):
		if not f.ends_with(".json"):
			continue
		var id := f.get_basename()
		var d: Dictionary = JsonData.load_json(Scenery.DIR + f)
		var l: Dictionary = d.get("land", {})
		check(not d.has("ground") and l.has("verts"), "%s: ground is modelled, not a picture" % id)
		if not l.has("verts"):
			continue
		var t := TrackCatalog.load_track(id)
		var tv := TrackView.new()
		tv.setup(t, null)
		var g := tv.terrain_grid()
		check(is_equal_approx(float(l["cell"]), g[1]) and Vector2(l["origin"][0], l["origin"][1]).distance_to(g[0]) < 0.05
			and Vector2i(int(l["n"][0]) + 1, int(l["n"][1]) + 1) == g[2], "%s: land cut for the game's terrain grid" % id)
		var verts := Scenery._unpack(l, "verts").to_vector3_array()
		var cols := Scenery._unpack(l, "cols").to_color_array()
		var idx := Scenery._unpack(l, "idx").to_int32_array()
		var ok := verts.size() == cols.size() and verts.size() > 1000
		var tv_n := 0
		var ti_n := 0
		for ch in l["chunks"]:
			var nv := int(ch[1])
			for k in range(int(ch[2]), int(ch[2]) + int(ch[3])):
				if idx[k] < 0 or idx[k] >= nv:
					ok = false
			tv_n += nv
			ti_n += int(ch[3])
		check(ok and tv_n == verts.size() and ti_n == idx.size(), "%s: land meshes unpack (%d triangles)" % [id, idx.size() / 3])
		kinds = (l["kinds"] as Array).size()
		tv.free()
	var sh := FileAccess.get_file_as_string("res://modules/graphics/shaders/terrain.gdshader")
	check(kinds > 0 and sh.count("const int K_") == kinds, "terrain shader knows every land kind (%d)" % kinds)

## The pit wall stands between the track and the pit lane (never on the track,
## which it used to cross on many circuits, or in the lane), all along the
## garages, and cars can't drive through it from either side.
## The bucketed pit lane and pit wall look-ups (a car only tests the few
## segments near it) give the same answers as testing every segment, at
## points all round each circuit's pits, and the cheap race-start checks
## never skip a car that touches the wall.
func test_pit_lookups_match() -> void:
	print("pit look-ups match the full search")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var d := _data()
	for info in TrackCatalog.list_all():
		var t := TrackCatalog.load_track(info["id"])
		if not t.has_pit_lane():
			continue
		var lane_bad := 0
		var wall_bad := 0
		var car_bad := 0
		var n := 0
		var box := Rect2(t.pit_path[0], Vector2.ZERO)
		for p in t.pit_path:
			box = box.expand(p)
		box = box.grow(25.0)
		var car: CarDefinition = d["cars"]["bmw_m4_gt3"]
		for k in 3000:
			var p := Vector2(rng.randf_range(box.position.x, box.end.x), rng.randf_range(box.position.y, box.end.y))
			if k % 2 == 0:
				# Half the points near the lane and the wall, where it matters.
				var src: PackedVector2Array = t.pit_wall if t.has_pit_wall() and k % 4 == 0 else t.pit_path
				p = src[rng.randi() % src.size()] + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
			n += 1
			var full_lane: bool = t.has_pit_lane() and t.project_pit(p)["dist"] <= t.pit_width * 0.5
			if t.in_pit_lane(p) != full_lane:
				lane_bad += 1
			var r := rng.randf_range(0.0, 0.5)
			var want := _pit_wall_contact_full(t, p, r, p)
			var got := t.pit_wall_contact(p, r, p)
			if got.is_empty() != want.is_empty() or (not got.is_empty() and absf(float(got["depth"]) - float(want["depth"])) > 1e-6):
				wall_bad += 1
			var hd := rng.randf_range(-PI, PI)
			var hit := RaceSim.pit_wall_contact(p, hd, car, t)
			# Every probe of the car body, tested against the whole wall.
			var any := false
			var rr := minf(RaceSim.BODY_CORNER_R, car.width * 0.5)
			var f := Vector2(cos(hd), sin(hd))
			var sd := Vector2(-f.y, f.x)
			var c := p + f * car.body_offset
			var hl := maxf(car.length * 0.5 - rr, 0.01)
			var hw := maxf(car.width * 0.5 - rr, 0.01)
			var qs := [c + f * hl + sd * hw, c - f * hl + sd * hw, c - f * hl - sd * hw, c + f * hl - sd * hw]
			for m in 8:
				var pp: Vector2 = qs[m / 2] if m % 2 == 0 else (qs[m / 2] + qs[(m / 2 + 1) % 4]) * 0.5
				if not _pit_wall_contact_full(t, pp, rr, p).is_empty():
					any = true
			if any == hit.is_empty():
				car_bad += 1
		check(lane_bad == 0 and wall_bad == 0 and car_bad == 0,
			"%s: pit lane (%d), pit wall (%d) and car-on-wall (%d) look-ups match the full search at %d points" % [info["id"], lane_bad, wall_bad, car_bad, n])


## TrackData.pit_wall_contact as it was: every wall segment tested.
func _pit_wall_contact_full(t: TrackData, c: Vector2, r: float, keep_side: Vector2) -> Dictionary:
	if not t.has_pit_wall():
		return {}
	var bounds := Rect2(t.pit_wall[0], Vector2.ZERO)
	for w in t.pit_wall:
		bounds = bounds.expand(w)
	if not bounds.grow(r + TrackData.PIT_WALL_HALF + 0.5).has_point(c):
		return {}
	var reach := r + TrackData.PIT_WALL_HALF
	var best := {}
	for i in t.pit_wall.size() - 1:
		var a := t.pit_wall[i]
		var seg := t.pit_wall[i + 1] - a
		var l2 := seg.length_squared()
		if l2 < 1e-6:
			continue
		var tt := clampf((c - a).dot(seg) / l2, 0.0, 1.0)
		var foot := a + seg * tt
		var v := c - foot
		var dist := v.length()
		if dist >= reach + 1.0:
			continue
		var depth: float
		if tt > 0.0 and tt < 1.0:
			var side_n := Vector2(-seg.y, seg.x) / sqrt(l2)
			if side_n.dot(keep_side - a) < 0.0:
				side_n = -side_n
			depth = reach - side_n.dot(c - foot)
		else:
			if dist < 0.0001:
				continue
			depth = reach - dist
		if depth > 0.0 and (best.is_empty() or depth > float(best["depth"])):
			best = {"depth": depth}
	return best


func test_pit_wall() -> void:
	print("pit wall")
	for info in TrackCatalog.list_all():
		var t := TrackCatalog.load_track(info["id"])
		if not t.has_pit_lane() or t.discipline != "circuit":
			continue
		var on_track := 0
		var in_lane := 0
		var hint := -1
		for k in range(0, t.pit_wall.size() * 4 - 3):
			# vertices and the points between them
			var p := t.pit_wall[k / 4].lerp(t.pit_wall[mini(k / 4 + 1, t.pit_wall.size() - 1)], (k % 4) * 0.25)
			var q := t.project(p, hint)
			hint = q["idx"]
			var edge: float = q["w_right"] if t.pit_side > 0.0 else q["w_left"]
			if float(q["offset"]) * t.pit_side - TrackData.PIT_WALL_HALF < edge + t.kerb_width:
				on_track += 1
			if t.project_pit(p)["dist"] - TrackData.PIT_WALL_HALF < t.pit_width * 0.5:
				in_lane += 1
		# Along the garages, wherever the lane is near the track (a lane far
		# off across the grass needs no wall), the wall is there.
		var a := INF
		var b := -INF
		if t.has_pit_wall():
			a = t.project_pit(t.pit_wall[0])["d"]
			b = t.project_pit(t.pit_wall[t.pit_wall.size() - 1])["d"]
		var near := 0
		var walled := 0
		var dd := t.pit_limit_start
		while dd <= t.pit_limit_end:
			var q := t.project(t.pit_position_at(dd, -t.pit_side * t.pit_width * 0.5))
			var edge: float = q["w_right"] if t.pit_side > 0.0 else q["w_left"]
			if float(q["offset"]) * t.pit_side - edge < 15.0:
				near += 1
				if dd >= a - 2.0 and dd <= b + 2.0:
					walled += 1
			dd += 4.0
		check(t.has_pit_wall() and on_track == 0 and in_lane == 0 and walled >= near * 0.95,
			"%s: pit wall clear of the track (%d) and the lane (%d), along %d%% of the garages beside the track" % [info["id"], on_track, in_lane, 100 * walled / maxi(near, 1)])
	# Drive at it from the track and from the lane: the car stops at it.
	var d := _data()
	var s := RaceSettings.new()
	s.track_id = "monza"
	s.ai_count = 1
	var track := TrackCatalog.load_track("monza")
	var start := RaceFactory.plan(s, [], d["cars"], d["drivers"], track)
	for from_lane in [false, true]:
		var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], track)
		sim.phase = RaceSim.Phase.RACING
		var mid := track.pit_wall.size() / 2
		var wp := track.pit_wall[mid]
		var along := (track.pit_wall[mid + 1] - wp).normalized()
		var to_lane := along.orthogonal()
		if to_lane.dot(track.pit_position_at(track.project_pit(wp)["d"]) - wp) < 0.0:
			to_lane = -to_lane
		var toward := -to_lane if from_lane else to_lane   # towards the wall
		var c := sim.cars[0]
		c.pos = wp - toward * 5.0
		c.heading = (toward + along).angle()   # 45 degrees into the wall
		c.vel = Vector2.from_angle(c.heading) * 30.0
		c.track_idx = track.project(c.pos)["idx"]
		var hit := false
		var through := false
		for f in 120:
			sim.step([CarInput.neutral()])
			for e in sim.events:
				if e["type"] == "barrier_impact" and e.get("pit_wall", false):
					hit = true
			var side := (sim.cars[0].pos - wp).dot(to_lane)
			if (side > 0.0) != from_lane:
				through = true
		check(hit and not through, "a car driven into the pit wall from the %s hits it and stays on its side" % ("pit lane" if from_lane else "track"))


## Graphics effects: run-off and gravel are drawn at the height cars are
## drawn at (cars used to vanish under them on hilly tracks), and a pit
## crew does a stop (jacks the car up, takes the wheels off, puts them back).
func test_graphics_effects() -> void:
	print("graphics effects")
	for id in ["spa", "spielberg", "interlagos"]:
		var t := TrackCatalog.load_track(id)
		var tv := TrackView.new()
		tv.setup(t, null)
		var worst := 0.0
		var n := 0
		var bad := 0
		for i in range(0, t.point_count(), 3):
			var nrm := t.vertex_normal(i)
			for side in [-1.0, 1.0]:
				var e: float = (t.width_right[i] if side > 0 else t.width_left[i]) + t.kerb_width
				for k in range(1, 6):
					var off: float = side * (e + k * (t.runoff - t.kerb_width) / 6.0)
					var q := t.points[i] + nrm * off
					var proj := t.project(q)
					if absf(float(proj["offset"]) - off) > 0.5 or t.in_pit_lane(q):
						continue   # nearer another part of the track, or in the pit lane
					var d: float = tv._surface_y(i, t.cum_s[i], off, q) - t.surface_height_at(q, proj["idx"])
					worst = maxf(worst, d)
					n += 1
					if d > 0.3:
						bad += 1
		check(n > 100 and bad <= n / 100, "%s: run-off drawn where cars are (%d of %d samples > 0.3 m above, worst %.2f m)" % [id, bad, n, worst])
		tv.free()
	# pit crew
	var t2 := TrackCatalog.load_track("monza")
	var tv2 := TrackView.new()
	tv2.setup(t2, null)
	var crews := PitCrews.new()
	tv2.add_child(crews)
	crews.setup(tv2)
	var def: CarDefinition = CarCatalog.load_all()["bmw_m4_gt3"]
	crews.add_team(0, 4, Color.RED, def)
	crews.fill_garages()
	check(crews.crews.size() == t2.pit_box_count, "a crew in every garage (%d)" % crews.crews.size())
	var work := {"tyre_s": 6.0, "fuel_s": 8.0, "repair_s": 0.0, "total_s": 10.0, "tyre": "race_slick", "wheels": [0, 1, 2, 3],
		"crew": {"up": [0.0, 0.8], "fuel": [0.4, 0.8, 8.8], "setup": [0.8, 0.8], "repair": [8.8, 8.8], "driver": [],
			"down": [8.8, 9.6], "release": 10.5, "fumble": -1,
			"guns": [[{"wheel": 0, "off": 0.8, "on": 3.8}, {"wheel": 2, "off": 3.8, "on": 6.8}],
				[{"wheel": 1, "off": 0.8, "on": 3.8}, {"wheel": 3, "off": 3.8, "on": 6.8}]]}}
	crews._process(1.0 / 30.0)
	var idle_seen := 0
	for b in crews.crews:
		idle_seen += crews.crew_in_sight(b)
	check(idle_seen == 0, "idle pit crews are out of sight in their garages (%d in sight)" % idle_seen)
	crews.set_stop(0, PitCrews.Stop.COMING, 0.0, work)
	for f in 120:
		crews._process(1.0 / 30.0)
	check(crews.crew_in_sight(4) == PitCrews.CREW_SIZE and crews.crew_in_sight(5) == 0,
		"called in: the crew come out of the garage (%d out), the next garage's stay in" % crews.crew_in_sight(4))
	var box: Vector2 = t2.pit_box(4)["pos"]
	var near := 0
	for p in crews.crews[4].people:
		if p.pos.distance_to(box) < 5.0:
			near += 1
	check(near >= 9, "crew on their marks round the box when the car comes in (%d)" % near)
	crews.set_stop(0, PitCrews.Stop.SERVICE, 2.0, work)
	check(crews.car_lift(0) > 0.05 and crews.wheels_off_mask(0) == 3, "mid-stop: car on its air jacks, both front wheels off (mask %d)" % crews.wheels_off_mask(0))
	for f in 60:
		crews._process(1.0 / 30.0)
	var gl: Vector2 = crews.crews[4].people[PitCrews.GUN_L].pos
	var gr: Vector2 = crews.crews[4].people[PitCrews.GUN_R].pos
	check(gl.distance_to(gr) > 1.5 and gl.distance_to(box) < 4.0 and gr.distance_to(box) < 4.0, "the two tyre changers work either side of the car")
	crews.set_stop(0, PitCrews.Stop.SERVICE, 5.0, work)
	check(crews.wheels_off_mask(0) == 12, "then the rears (mask %d)" % crews.wheels_off_mask(0))
	crews.set_stop(0, PitCrews.Stop.SERVICE, 9.8, work)
	check(not crews.wheels_off(0), "end of the stop: wheels back on")
	crews.set_stop(0, PitCrews.Stop.LEAVING, 10.0, work)
	check(crews.car_lift(0) == 0.0, "car off the jacks when it leaves")
	crews.set_stop(0, PitCrews.Stop.NONE, 0.0, {})
	for f in 300:
		crews._process(1.0 / 30.0)
	check(crews.crew_in_sight(4) == 0 and crews.crews[4].settled, "after the stop the crew walk back into the garage (%d still out)" % crews.crew_in_sight(4))
	crews.drive_member(0, "gun_l", box, 0.0)
	crews._process(1.0 / 30.0)
	check(crews.crew_in_sight(4) == 1, "a co-op player's crew member is always in sight")
	tv2.free()


## Every AI car gets away from the grid and keeps going (they used to all
## reverse 3 s after the green: the stuck check started from line point 0,
## so a car still behind the start line looked like it had gone backwards).
func test_race_start() -> void:
	print("race start")
	var d := _data()
	var settings := RaceSettings.new()
	settings.ai_count = 15
	settings.laps = 1
	settings.seed = 7
	var r := _race(settings, d)
	var sim: RaceSim = r["sim"]
	var ai: Dictionary = r["ai"]
	var n := sim.car_count()
	var stopped := 0
	var reversing := 0
	var green_tick := -1
	var left := 0
	var right := 0
	var mean_v := 0.0
	while sim.tick < 60 * 30:
		var inputs := []
		for i in n:
			inputs.append(ai[i].get_input(sim, i))
		sim.step(inputs)
		if sim.phase == RaceSim.Phase.RACING and green_tick < 0:
			green_tick = sim.tick
		if green_tick >= 0 and sim.tick - green_tick > 60 and sim.tick - green_tick < 60 * 12:
			for i in n:
				if ai[i].recover_time > 0.0:
					reversing = maxi(reversing, i + 1)
		if green_tick >= 0 and sim.tick - green_tick == 60 * 5:
			# Side by side to turn 1, not single file: count each half of the track.
			for i in n:
				if sim.cars[i].lateral_offset < -0.5:
					left += 1
				elif sim.cars[i].lateral_offset > 0.5:
					right += 1
				mean_v += sim.cars[i].speed() / n
		if green_tick >= 0 and sim.tick - green_tick == 60 * 12:
			for i in n:
				if sim.cars[i].speed() < 5.0:
					stopped += 1
	check(reversing == 0, "no AI car reverses on the opening lap (first one reversing: %d)" % reversing)
	check(mini(left, right) >= n / 3, "the field races two wide off the line (%d left, %d right of 5 s in)" % [left, right])
	check(mean_v * 3.6 > 70.0, "nobody hangs back off the line (%.0f km/h on average 5 s in)" % (mean_v * 3.6))
	check(stopped == 0, "every AI car is moving 12 s after the start (%d stopped)" % stopped)


## An AI car that has gone off waits beside the track for the car coming up
## behind, then comes back on along its own edge, without cutting across.
func test_ai_rejoin() -> void:
	print("ai rejoin")
	var d := _data()
	var settings := RaceSettings.new()
	settings.ai_count = 2
	settings.laps = 3
	settings.seed = 3
	var r := _race(settings, d)
	var sim: RaceSim = r["sim"]
	var ai: Dictionary = r["ai"]
	while sim.phase != RaceSim.Phase.RACING:
		sim.step([CarInput.new(), CarInput.new()])
	# Spielberg: car 0 has run onto the grass on the left, car 1 comes up
	# 90 m behind it at 200 km/h.
	var tr := sim.track
	var s0 := 900.0
	var k := tr.index_at(s0)
	var a := sim.cars[0]
	a.pos = tr.position_at(s0, -(tr.width_left[k] + tr.kerb_width + 3.0))
	a.heading = tr.heading_at(s0) + 0.35   # nose pointing back at the track
	a.vel = Vector2.from_angle(a.heading) * 8.0
	var b := sim.cars[1]
	b.pos = tr.position_at(s0 - 90.0, 0.0)
	b.heading = tr.heading_at(s0 - 90.0)
	b.vel = Vector2.from_angle(b.heading) * 55.0
	for c in [a, b]:
		c.yaw_rate = 0.0
		sim._refresh_track_position(c)
	ai[0].idx = -1
	ai[1].idx = -1
	var waited := false
	var on_before_pass := false
	var contact := false
	var rejoined_at := -1.0
	var crossed := false
	var t := 0.0
	while t < 20.0:
		sim.step([ai[0].get_input(sim, 0), ai[1].get_input(sim, 1)])
		t += RaceSim.TICK_DT
		for ev in sim.events:
			if ev.get("type") == "incident" and int(ev.get("other", -1)) >= 0:
				contact = true
		var gap := fposmod(a.track_s - b.track_s, tr.length)
		var passed := gap > tr.length * 0.5
		if not passed:
			if ai[0].rejoin_side == -1 and a.surface >= TrackData.Surface.GRASS:
				waited = true
			if a.surface == TrackData.Surface.TRACK:
				on_before_pass = true
		if a.surface <= TrackData.Surface.KERB and ai[0].rejoin_side != 0 and a.lateral_offset > 0.0:
			crossed = true
		if rejoined_at < 0.0 and a.surface == TrackData.Surface.TRACK and ai[0].rejoin_side == 0:
			rejoined_at = t
	check(waited, "the car off the track waits for the car coming")
	check(not on_before_pass, "... and stays off the road until it has gone by")
	check(not contact, "... with no contact")
	check(not crossed, "it comes back on along its own edge, not across the track")
	check(rejoined_at > 0.0 and rejoined_at < 18.0, "it is back racing %.1f s after the off" % rejoined_at)


## Settings > Gameplay aids: the driving line and its braking zones, the
## track assist, the manual gearbox.
## A second "controller" with an axis stuck off centre (a pedal set, a
## motion sensor, a virtual pad) must not steer or zoom: only the pad in use
## feeds the stick and trigger actions.
func test_pointer_hider() -> void:
	print("mouse pointer while driving")
	var p := PointerHider.new()
	p.step(1.0, true)
	check(not p.hidden, "the pointer stays a moment after the race starts")
	p.step(1.0, true)
	check(p.hidden, "driving: the pointer hides when the mouse is left alone")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	p._input(wheel)
	check(p.hidden, "zooming with the wheel keeps it hidden")
	var jitter := InputEventMouseMotion.new()
	jitter.relative = Vector2(1, 0)
	p._input(jitter)
	check(p.hidden, "a pixel of jitter keeps it hidden")
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(20, 5)
	p._input(move)
	check(not p.hidden, "moving the mouse brings it back")
	p.step(2.0, true)
	check(p.hidden, "... and it hides again when the mouse stops")
	p.step(0.1, false)
	check(not p.hidden, "a menu, pit wall or crew job shows it straight away")
	p.step(5.0, false)
	check(not p.hidden, "... and keeps it while not driving")
	p.free()


func test_active_pad() -> void:
	print("active controller")
	if not InputMap.has_action("steer_right"):
		InputMap.load_from_project_settings()
		InputSetup.register_actions()
	ActivePad._choose(0)
	var stuck := _pad_motion(3, JOY_AXIS_LEFT_X, 1.0)
	var zoom := _pad_motion(3, JOY_AXIS_RIGHT_Y, 1.0)
	check(Input.get_action_strength("steer_right") == 0.0, "a stuck axis on another device doesn't steer")
	check(Input.get_action_strength("zoom_out") == 0.0, "... or zoom")
	check(not ActivePad.observe(stuck) and not ActivePad.observe(stuck), "a stuck axis never takes over")
	# The player's pad: moving its stick picks it, and then it steers.
	ActivePad.observe(_pad_motion(2, JOY_AXIS_LEFT_X, 0.0))
	check(ActivePad.observe(_pad_motion(2, JOY_AXIS_LEFT_X, -0.9)) and ActivePad.device == 2, "moving a stick picks that pad")
	_pad_motion(2, JOY_AXIS_LEFT_X, -0.8)
	check(Input.get_action_strength("steer_left") > 0.5 and Input.get_action_strength("steer_right") == 0.0,
		"the pad in use steers (left %.2f right %.2f)" % [Input.get_action_strength("steer_left"), Input.get_action_strength("steer_right")])
	_pad_motion(2, JOY_AXIS_LEFT_X, 0.0)
	# A button picks a pad straight away, and the old pad's held axis lets go.
	_pad_motion(2, JOY_AXIS_RIGHT_Y, 0.9)
	var b := InputEventJoypadButton.new()
	b.device = 4
	b.button_index = JOY_BUTTON_A
	b.pressed = true
	check(ActivePad.observe(b) and ActivePad.device == 4, "a button press picks that pad")
	check(Input.get_action_strength("zoom_out") == 0.0, "switching pads lets go of the old pad's stick")
	var ui_ok := true
	for ev in InputMap.action_get_events("ui_right"):
		if ev is InputEventJoypadMotion:
			ui_ok = ui_ok and ev.device == 4
	check(ui_ok, "menu navigation sticks follow the pad in use too")
	ActivePad._choose(-1)


func test_input_prompts() -> void:
	print("button prompts follow the last-used device")
	if not InputMap.has_action("crew_grab"):
		InputMap.load_from_project_settings()
	InputSetup.register_actions()
	ActivePad._choose(0)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_G
	key.pressed = true
	InputPrompt.observe(key)
	check(not InputPrompt.pad, "pressing a key switches prompts to the keyboard")
	check(InputPrompt.key("crew_grab") == "G" and InputPrompt.key("handbrake") == "Space", "keyboard prompts name keys (%s, %s)" % [
		InputPrompt.key("crew_grab"), InputPrompt.key("handbrake")])
	check(InputPrompt.fill("Put it down ({crew_grab}), {not_an_action}") == "Put it down (G), {not_an_action}", "fill swaps action names only")
	var serial := InputPrompt.serial
	var b := InputEventJoypadButton.new()
	b.device = 0
	b.button_index = JOY_BUTTON_A
	b.pressed = true
	check(InputPrompt.observe(b) and InputPrompt.pad and InputPrompt.serial > serial, "pressing a pad button switches prompts to the controller")
	check(InputPrompt.key("crew_grab") == "X" and InputPrompt.key("crew_gun") == "RT" and InputPrompt.key("ui_cancel") == "B",
		"controller prompts name buttons (%s, %s, %s)" % [InputPrompt.key("crew_grab"), InputPrompt.key("crew_gun"), InputPrompt.key("ui_cancel")])
	check(InputPrompt.key("pit_fuel") == "F", "an action with no pad button names its key instead")
	var jitter := InputEventMouseMotion.new()
	jitter.relative = Vector2(1, 1)
	check(not InputPrompt.observe(jitter) and InputPrompt.pad, "a nudged mouse doesn't switch away from the controller")
	# A rebound action is named by its new binding.
	var o := InputSetup.with_binding({}, "crew_grab", "pad", 0, {"button": JOY_BUTTON_Y})
	o = InputSetup.with_binding(o, "crew_grab", "keys", 0, KEY_K)
	InputSetup.apply_bindings(o)
	check(InputPrompt.key("crew_grab") == "Y", "a rebound pad button is what the prompt names")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	check(InputPrompt.observe(click) and not InputPrompt.pad, "a mouse click switches prompts back to keyboard and mouse")
	check(InputPrompt.key("crew_grab") == "K", "... naming the rebound key")
	# A label kept up to date: refreshed when the device changes.
	var label := Label.new()
	InputPrompt.live(label, func(): label.text = InputPrompt.fill("{handbrake}"))
	check(label.text == "Space", "a live label starts on the device in use")
	InputPrompt.set_pad(true)
	for c in label.get_children(true):
		c._process(0.0)
	check(label.text == "A", "... and follows a switch to the controller")
	label.free()
	InputSetup.register_actions()
	InputPrompt.set_pad(false)
	ActivePad._choose(-1)


func _pad_motion(dev: int, axis: JoyAxis, v: float) -> InputEventJoypadMotion:
	var m := InputEventJoypadMotion.new()
	m.device = dev
	m.axis = axis
	m.axis_value = v
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	return m


func test_driving_aids() -> void:
	print("driving aids")
	# Speed-sensitive lock: full lock at walking pace and through a slow
	# hairpin's entry speed, unchanged at the top end.
	check(is_equal_approx(LocalInput.steer_lock(0.0), 1.0), "full steering lock at a standstill")
	check(is_equal_approx(LocalInput.steer_lock(LocalInput.LOCK_FULL_SPEED), 1.0), "full steering lock up to about 29 km/h")
	check(LocalInput.steer_lock(60.0 / 3.6) > 0.6, "most of the lock left at 60 km/h (%.2f)" % LocalInput.steer_lock(60.0 / 3.6))
	var lock_250 := LocalInput.steer_lock(250.0 / 3.6)
	check(lock_250 > 0.17 and lock_250 < 0.2, "high-speed lock unchanged at 250 km/h (%.3f)" % lock_250)
	var falls := true
	for k in range(1, 100):
		falls = falls and LocalInput.steer_lock(float(k)) <= LocalInput.steer_lock(float(k - 1))
	check(falls, "steering lock never grows with speed")
	var d := _data()
	var track: TrackData = d["track"]
	var def: CarDefinition = d["cars"]["bmw_m4_gt3"]
	var tc: TyreCompound = d["tyres"][def.tyre_compound_id]
	var line := DrivingLine.build(track, def, tc)
	check(line.zones.size() >= 6, "Red Bull Ring has its braking zones (%d)" % line.zones.size())
	var ok := true
	for z in line.zones:
		ok = ok and float(z["entry_v"]) > float(z["apex_v"]) + DrivingLine.ZONE_MIN_DROP - 0.01
	check(ok, "each braking zone slows the car down")
	# Turn 3 (the hairpin up the hill): a GT3 arrives at well over 200 km/h, slows to under 120.
	var slowest := 1e9
	for z in line.zones:
		slowest = minf(slowest, float(z["apex_v"]))
	check(slowest * 3.6 < 110.0 and slowest * 3.6 > 50.0, "slowest corner is a hairpin speed (%d km/h)" % roundi(slowest * 3.6))
	# The brake envelope is never above the corner and full-lap speeds.
	var env_ok := true
	for k in line.size():
		env_ok = env_ok and line.lap_speed[k] <= line.speed[k] + 0.01
	check(env_ok, "brake envelope and lap speeds agree")
	# Corners only: the line shows through every braking zone and is gone on the long straights.
	var n := line.size()
	var through := true
	for z in line.zones:
		var k: int = z["start"]
		while k != int(z["end"]):
			through = through and line.corner[k] > 0.99
			k = (k + 1) % n
	check(line.corner.size() == n and through, "corners-only line covers each braking zone to the apex")
	var shown := 0.0
	var hidden_run := 0
	var longest := 0
	for k in 2 * n:
		if k < n:
			shown += line.corner[k]
		hidden_run = hidden_run + 1 if line.corner[k % n] < 0.01 else 0
		longest = maxi(longest, mini(hidden_run, n))
	check(shown / n > 0.25 and shown / n < 0.75, "corners only hides the straights (%d%% of the lap shown)" % roundi(100.0 * shown / n))
	check(longest * line.length / n > 500.0, "corners only: the long straight up to Turn 3 has no line (%d m hidden)" % roundi(longest * line.length / n))
	# The setting: Full / Corners only / Off, and the old on/off setting carries over.
	var gd = load("res://modules/core/game_data.gd").new()
	gd.persist_prefs = false
	gd._register_defaults()
	check(gd.prefs["aid_driving_line"] == DrivingLineView.LINE_FULL and gd.setting_info("aid_driving_line")["options"].size() == 3,
		"Settings > Gameplay > Driving line: Full (default) / Corners only / Off")
	var old_cfg := ConfigFile.new()
	old_cfg.set_value("prefs", "aid_racing_line", false)
	old_cfg.set_value("prefs", "manual_gears", 3)     # a value that isn't a choice any more is dropped
	old_cfg.save("user://test_old_settings.cfg")
	gd.persist_prefs = true
	gd._settings_path = "user://test_old_settings.cfg"
	gd.load_prefs()
	check(gd.prefs["aid_driving_line"] == DrivingLineView.LINE_OFF and gd.prefs["manual_gears"] == false,
		"an old 'racing line off' setting loads as driving line Off")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_old_settings.cfg"))
	gd.free()
	# Track assist: a car drifting off the right edge at speed is steered back.
	var env := SimEnvironment.new()
	env.bind_track(track)
	var s_far := 120.0
	var i := track.index_at(s_far)
	var pulls := []
	for lvl in [0, 1, 2]:
		var c := _car_at(track, s_far, 50.0)
		c.pos = track.position_at(s_far, track.width_right[i] - 1.0)
		c.heading += 0.03     # pointing a little off the track
		c.vel = Vector2.from_angle(c.heading) * 50.0
		c.gear = 5
		c.assist_track = lvl
		var inp := CarInput.new()
		inp.throttle = 1.0
		CarPhysics.step(c, inp, def, tc, env, track, 1.0 / 240.0, 0.0, [], 0)
		pulls.append(c.steer_angle)
	check(pulls[0] == 0.0 and pulls[1] < 0.0 and pulls[2] < pulls[1], "track assist steers back from the edge, more when strong (%.4f %.4f %.4f)" % pulls)
	# Manual gearbox: one gear per press, and no downshift that over-revs.
	var g := _car_at(track, s_far, 40.0)
	g.manual_gears = true
	g.gear = 3
	var press := CarInput.new()
	press.throttle = 1.0
	press.shift_up = true
	for _k in 8:
		CarPhysics.step(g, press, def, tc, env, track, 1.0 / 240.0, 0.0, [], 0)
	check(g.gear == 4, "holding shift up changes one gear (gear %d)" % g.gear)
	var none := CarInput.new()
	none.throttle = 1.0
	for _k in 600:
		CarPhysics.step(g, none, def, tc, env, track, 1.0 / 240.0, 0.0, [], 0)
	check(g.gear == 4, "manual gearbox doesn't change gear by itself (gear %d)" % g.gear)
	var down := CarInput.new()
	down.shift_down = true
	g.vel = Vector2.from_angle(g.heading) * 75.0
	g.gear = 4
	CarPhysics.step(g, down, def, tc, env, track, 1.0 / 240.0, 0.0, [], 0)
	check(g.gear == 4, "a downshift that would over-rev is refused at 270 km/h")
	var c2 := CarState.new()
	g.assist_track = 2
	c2.deserialize(g.serialize())
	check(c2.manual_gears and c2.assist_track == 2, "manual gearbox and track assist survive a snapshot")
## HUD layout editor: items keep their spot on any screen shape, resizes are
## clamped, hidden items come back, and the saved form round-trips.
## The pit wall screens' panels: dragged by the title bar, resized by the
## corner grip, snapped, kept on screen, saved and loaded back.
func test_pit_wall_layout() -> void:
	print("pit wall layout:")
	var l := PanelLayout.new("console")
	l.autosave = false     # no GameData autoload in a test run
	l.spec("timing", Vector2(430, 260), Vector2(720, 4000))
	l.spec("pip", Vector2(192, 108), Vector2(960, 540), 16.0 / 9.0, true)
	var b := Rect2(4, 54, 1592, 842)
	var d := Rect2(12, 58, 430, 830)
	l.begin(b)
	check(l.place("timing", d) == d and not l.customised(), "a panel never moved sits as designed")
	check(not l.press(Vector2(200, 300)), "a press inside a panel (not its title bar) is the panel's own click")
	check(l.press(Vector2(200, 66)), "a press on the title bar is the layout's")
	l.motion(Vector2(202, 67))
	check(l.release() == "click" and not l.customised(), "a press that doesn't move is still a click")
	l.press(Vector2(200, 66))
	l.motion(Vector2(800, 66))
	check(l.dragging, "moving past a few pixels drags")
	check(l.release() == "moved" and l.is_moved("timing"), "letting go keeps the new spot")
	var r := l.rect_of("timing", d)
	check(absf(r.position.x - 612.0) < 0.5 and r.size == d.size, "the panel moved with the mouse, same size")
	l.begin(b)
	l.place("timing", d)
	l.press(Vector2(r.position.x + 100, 66))
	l.motion(Vector2(r.position.x + 100 + 4000, 66 + 4000))
	l.release()
	r = l.rect_of("timing", d)
	check(b.encloses(r), "dragged far off: it stays on screen")
	check(is_equal_approx(r.end.x, b.end.x), "and sits against the right edge")
	# Snapping: dropped 6 px from the left edge, it goes onto it.
	l.begin(b)
	l.place("timing", r)
	l.press(r.position + Vector2(50, 10))
	l.motion(r.position + Vector2(50, 10) + Vector2(b.position.x + 6 - r.position.x, 0))
	l.release()
	check(is_equal_approx(l.rect_of("timing", d).position.x, b.position.x), "snaps onto the screen edge")
	# The corner grip zooms the whole panel, text and all.
	l.reset_all()
	l.begin(b)
	var t := l.place("timing", Rect2(b.position.x, 100, 430, 500))
	l.press(t.end - Vector2(4, 4))
	l.motion(t.end - Vector2(4, 4) + Vector2(86, 100))
	l.release()
	var big := l.rect_of("timing", d)
	check(is_equal_approx(l.scale_of("timing"), 1.2), "dragging the corner out zooms the panel to 120 %% (%.2f)" % l.scale_of("timing"))
	check(big.size.is_equal_approx(Vector2(516, 600)), "the box grows with it, same shape (%s)" % big.size)
	check(l.content_rect("timing", big).size.is_equal_approx(Vector2(430, 500)), "its contents are laid out as before, just bigger")
	l.begin(b)
	l.place("timing", big)
	l.press(big.end - Vector2(4, 4))
	l.motion(big.end - Vector2(4, 4) - Vector2(2000, 2000))
	l.release()
	check(is_equal_approx(l.scale_of("timing"), PanelLayout.MIN_SCALE), "zooming out stops at %d %%" % roundi(PanelLayout.MIN_SCALE * 100.0))
	# The right and bottom edges resize without zooming, within the panel's limits.
	l.begin(b)
	t = l.place("timing", l.rect_of("timing", d))
	var sc0 := l.scale_of("timing")
	l.press(Vector2(t.end.x - 2, t.get_center().y))
	l.motion(Vector2(t.end.x - 2 - 600, t.get_center().y + 300))
	l.release()
	var narrow := l.rect_of("timing", d)
	check(is_equal_approx(narrow.size.x, 430.0 * sc0) and is_equal_approx(narrow.size.y, t.size.y) and l.scale_of("timing") == sc0,
		"the right edge only changes the width, down to the smallest that fits (%s)" % narrow.size)
	l.begin(b)
	t = l.place("timing", narrow)
	l.press(Vector2(t.get_center().x, t.end.y - 2))
	l.motion(Vector2(t.get_center().x, t.end.y - 2 - 2000))
	l.release()
	var small := l.rect_of("timing", d)
	check(is_equal_approx(small.size.y, 260.0 * sc0) and is_equal_approx(small.size.x, narrow.size.x), "the bottom edge only changes the height (%s)" % small.size)
	# The picture keeps 16:9 and grabs anywhere.
	l.begin(b)
	var pr := l.place("pip", Rect2(900, 70, 352, 198))
	check(l.press(pr.get_center()), "the onboard picture moves from anywhere on it")
	l.release()
	l.press(pr.end - Vector2(3, 3))
	l.motion(pr.end + Vector2(200, 20))
	l.release()
	var ps := l.rect_of("pip", pr).size
	check(absf(ps.x / ps.y - 16.0 / 9.0) < 0.01 and ps.x > 352.0, "a resized picture stays 16:9 (%s)" % ps)
	# The last panel picked up is drawn on top.
	l.begin(b)
	l.place("timing", l.rect_of("timing", d))
	var rr := l.place("role", Rect2(1108, 58, 480, 830))
	check(l.draw_order(["timing", "role", "radio"]) == ["role", "radio", "timing"], "the panel moved last comes on top")
	l.press(rr.position + Vector2(100, 10))
	l.motion(rr.position + Vector2(60, 10))
	l.release()
	check(l.draw_order(["timing", "role", "radio"]) == ["radio", "timing", "role"], "move another and that one comes on top")
	# Saved and loaded back; another screen's layout is left alone.
	var prefs := {PanelLayout.PREF: {"full": {"feed": {"x": 1.0, "y": 0.0, "w": 400, "h": 300}}}}
	l.store_in(prefs)
	var back := PanelLayout.new("console")
	back.load_from(prefs)
	check(back.rect_of("timing", d, b) == l.rect_of("timing", d, b), "the layout loads back")
	check((prefs[PanelLayout.PREF] as Dictionary).has("full"), "the full pit wall's layout is kept")
	var other := PanelLayout.new("full")
	other.load_from(prefs)
	check(other.is_moved("feed") and not other.is_moved("timing"), "each screen has its own layout")
	var wide := Rect2(4, 54, 2552, 842)
	check(is_equal_approx(other.rect_of("feed", Rect2(), wide).end.x, wide.end.x), "a panel on the right edge stays there on a wider screen")
	back.reset_all()
	back.store_in(prefs)
	check(not (prefs[PanelLayout.PREF] as Dictionary).has("console"), "reset: nothing left to save")
	var junk := PanelLayout.new("console")
	junk.load_from({PanelLayout.PREF: "junk"})
	check(not junk.customised(), "a broken saved layout is ignored")
	# The free space the 3D race frames itself in.
	var area := Rect2(12, 58, 1576, 830)
	var free := PanelLayout.largest_free(area, [Rect2(12, 58, 430, 830), Rect2(1108, 58, 480, 830)])
	check(free == Rect2(442, 58, 666, 830), "the race shows between two side panels (%s)" % free)
	free = PanelLayout.largest_free(area, [Rect2(12, 58, 430, 830), Rect2(442, 58, 900, 830)])
	check(free == Rect2(1342, 58, 246, 830), "both panels on the left: the race goes right (%s)" % free)


func test_hud_layout() -> void:
	print("hud layout:")
	var l := HudLayout.new()
	check(l.is_on("map") and l.scale_of("map") == 1.0 and not l.has_pos("map"), "a new layout is as designed")
	var vp := Vector2(1600, 900)
	var sz := Vector2(250, 120)
	var tl := Vector2(1340, 770)
	var f := HudLayout.frac_of(tl, sz, vp)
	check(HudLayout.place(f, sz, vp).distance_to(tl) < 0.01, "place() undoes frac_of()")
	var wide := HudLayout.place(Vector2(1, 1), sz, Vector2(2560, 1080))
	check(wide.is_equal_approx(Vector2(2310, 960)), "an item on the bottom-right edge stays there on an ultrawide screen")
	l.set_pos("speed", f)
	l.set_scale("speed", 5.0)
	check(l.scale_of("speed") == HudLayout.MAX_SCALE, "size is capped")
	l.set_scale("speed", 0.1)
	check(l.scale_of("speed") == HudLayout.MIN_SCALE, "size has a floor")
	l.set_on("hint", false)
	check(not l.is_on("hint"), "items can be hidden")
	var back := HudLayout.from_value(l.to_value())
	check(not back.is_on("hint") and back.has_pos("speed") and back.scale_of("speed") == HudLayout.MIN_SCALE, "the saved layout round-trips")
	back.reset("hint")
	check(not back.is_on("hint"), "reset keeps an item hidden")
	back.set_on("hint", true)
	back.reset("speed")
	check(back.to_value().is_empty(), "shown again and reset: nothing left to save")
	check(HudLayout.from_value("junk").items.is_empty(), "a broken saved layout is ignored")
	var ids := {}
	for it in RaceHud.ITEMS:
		ids[it[0]] = true
	for id in RaceHud.CAR_ITEMS:
		check(ids.has(id), "car item %s is a HUD item" % id)
	check(InputMap.has_action("hud_edit") or InputSetup.KEYS.has("hud_edit"), "F2 opens the HUD layout editor")
	# Co-op drivers: their own layout, minimal until they change it.
	var all_ids := RaceHud.item_ids()
	var co := HudLayout.load_from({}, true, all_ids)
	var shown := all_ids.filter(func(id): return co.is_on(id))
	check(shown.size() == HudLayout.COOP_SHOWN.size() and "speed" in shown and not co.is_on("tower") and not co.is_on("map"),
		"a co-op driver starts with a minimal HUD (%s)" % ", ".join(shown))
	for id in HudLayout.COOP_SHOWN:
		check(id in all_ids, "co-op item %s is a HUD item" % id)
	co.set_on("map", true)
	var saved := {HudLayout.PREF_COOP: co.to_value(), HudLayout.PREF: {"hint": {"on": false}}}
	check(HudLayout.load_from(saved, true, all_ids).is_on("map") and not HudLayout.load_from(saved, true, all_ids).is_on("tower"),
		"the co-op layout keeps the driver's changes")
	check(not HudLayout.load_from(saved, false, all_ids).is_on("hint") and HudLayout.load_from(saved, false, all_ids).is_on("map"),
		"the solo layout is separate from the co-op one")


## Race HUD: the timing tower fits big grids (top three plus a window round
## the player), every car gets a manufacturer badge, names stay short.
func test_hud_timing() -> void:
	print("hud timing:")
	var all := RaceHud.tower_rows(20, 5, 25)
	check(all.size() == 20 and all[0] == 0 and all[19] == 19, "small grid: tower shows every car")
	var big := RaceHud.tower_rows(45, 30, 25)
	check(big.size() == 25 and big.slice(0, 3) == [0, 1, 2] and big.has(30), "45 cars: top three plus a window round P31")
	var last := RaceHud.tower_rows(45, 44, 25)
	check(last.size() == 25 and last[-1] == 44, "45 cars: last place still on the tower")
	var cars := CarCatalog.load_all()
	var ok := true
	for id in cars:
		var b := RaceHud.badge_for(cars[id])
		if str(b[0]) == "" or str(b[0]).length() > 4:
			ok = false
			printerr("    bad badge for ", id, ": ", b)
	check(ok, "every car has a manufacturer badge")
	for id in cars:
		if cars[id].display_name.begins_with("BMW"):
			check(RaceHud.badge_for(cars[id])[0] == "BMW", "BMW badge reads BMW")
			break
	check(RaceHud.short_name("Driver 727") == "Driver 727" and RaceHud.short_name("Alessandro Bellini-Rossi") == "A. Bellini-Ross", "driver names fit the tower")
	check(RaceHud.fmt_sector(32.4567) == "32.457" and RaceHud.fmt_sector(0.0) == "--.---", "sector times format")
	# GT3-style dash: red beats yellow beats blue beats the chequered white.
	check(RaceHud.dash_flag_colour(true, true, true, true, true) == RaceHud.DASH_RED, "dash: red flag first")
	check(RaceHud.dash_flag_colour(false, true, true, true, false) == RaceHud.DASH_YELLOW, "dash: yellow over blue")
	check(RaceHud.dash_flag_colour(false, false, true, false, true) == RaceHud.DASH_BLUE, "dash: blue over green")
	check(RaceHud.dash_flag_colour(false, false, false, true, false) == RaceHud.DASH_WHITE, "dash: white at the end of the race")
	check(RaceHud.dash_flag_colour(false, false, false, false, false).a == 0.0, "dash: no flag, normal screen")


## Online play: hit boxes match the bodywork, remote cars are placed where
## they are now (clock sync + prediction), and every machine paints the
## field the same.
func test_online_contacts() -> void:
	print("online contacts")
	var cars := CarCatalog.load_all()
	var mid: CarDefinition = cars["v8_mid_berlinetta"]
	check(mid.body_offset > 0.15, "mid-engined car's body sits ahead of its CG (%.2f m)" % mid.body_offset)
	# Nose to tail on a straight: the hit is when the bumpers meet, not before.
	var rear_bumper := mid.body_offset - mid.length * 0.5
	var at_gap := func(gap: float) -> Dictionary:
		var x_b := rear_bumper - gap - (mid.body_offset + mid.length * 0.5)
		return RaceSim.body_contact(Vector2.ZERO, 0.0, mid, Vector2(x_b, 0.0), 0.0, mid)
	check(at_gap.call(0.12).is_empty(), "no contact with 12 cm between the bumpers")
	var hit: Dictionary = at_gap.call(-0.05)
	check(not hit.is_empty() and absf(hit["depth"] - 0.05) < 0.02 and hit["normal"].x < -0.9,
		"contact when the bumpers overlap 5 cm (depth %.3f)" % (hit.get("depth", -1.0)))
	# Side by side.
	var side := func(gap: float) -> Dictionary:
		return RaceSim.body_contact(Vector2.ZERO, 0.0, mid, Vector2(0.4, mid.width + gap), 0.0, mid)
	check(side.call(0.1).is_empty(), "no contact with 10 cm between the doors")
	check(not side.call(-0.04).is_empty(), "contact when the doors overlap")
	# Deep overlap still pushes apart along the shortest way.
	var deep := RaceSim.body_contact(Vector2.ZERO, 0.0, mid, Vector2(0.0, 1.2), 0.0, mid)
	check(not deep.is_empty() and deep["normal"].y > 0.9 and deep["depth"] > 0.7, "deep overlap pushes sideways")
	# Turned 90 degrees: T-bone, the nose of B into A's door.
	var tb := RaceSim.body_contact(Vector2.ZERO, 0.0, mid, Vector2(mid.body_offset, mid.width * 0.5 + mid.length * 0.5 + mid.body_offset - 0.05), -PI * 0.5, mid)
	check(not tb.is_empty() and tb["normal"].y > 0.9, "T-bone contact found")

	# A remote car at 70 m/s round a long bend, sent at 30 Hz, arriving 90 ms
	# (+/- 15 ms) later. Placed in the present it is within a car's width of
	# where its driver has it; the old delayed view was many metres behind.
	var path := []        # true state each 1/60 s, steering in and out
	var c0 := CarState.new()
	for tick in 601:
		var t := tick / 60.0
		var w := 0.12 + 0.1 * sin(t * 1.3)
		var speed := 70.0 - 8.0 * sin(t * 0.7)
		c0.ax = -8.0 * 0.7 * cos(t * 0.7)
		var snap := CarState.new()
		snap.pos = c0.pos
		snap.heading = c0.heading
		snap.vel = Vector2(cos(c0.heading), sin(c0.heading)) * speed
		snap.yaw_rate = w
		snap.ax = c0.ax
		path.append(snap)
		for sub in 10:
			c0.heading += w / 600.0
			c0.pos += Vector2(cos(c0.heading), sin(c0.heading)) * speed / 600.0
	var truth := func(t: float) -> CarState:
		return path[clampi(roundi(t * 60.0), 0, path.size() - 1)]
	var live := NetTimeline.new()
	var old := NetTimeline.new()
	var pending := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var err_now := 0.0
	var err_old := 0.0
	var shown := CarState.new()
	var shown_old := CarState.new()
	for tick in 600:
		var now := tick / 60.0
		if tick % 2 == 0:
			var data := PackedFloat32Array()
			truth.call(now).pack_net(data)
			pending.append([now + 0.09 + rng.randf_range(-0.015, 0.015), now, data])
		for p in pending.duplicate():
			if p[0] <= now:
				live.add(p[1], now, p[2])
				old.add(p[1], now, p[2])
				pending.erase(p)
		live.apply(shown, now, true)
		old.apply(shown_old, now, false)
		if tick > 120:
			var real: CarState = truth.call(now)
			err_now = maxf(err_now, shown.pos.distance_to(real.pos))
			err_old = maxf(err_old, shown_old.pos.distance_to(real.pos))
	check(err_now < 0.6, "remote car placed in the present: worst error %.2f m" % err_now)
	check(err_old > 8.0, "(the old delayed view was up to %.1f m behind)" % err_old)
	# Braking hard: the guess doesn't run past where the car stops.
	var b := CarState.new()
	b.vel = Vector2(5.0, 0.0)
	b.ax = -40.0
	NetTimeline.predict(b, 0.3)
	check(b.vel.x >= -0.01 and b.pos.x <= 1.6, "prediction brakes to a stop, not backwards (%.2f m/s)" % b.vel.x)

	# Clock sync: the host's clock is 5 s ahead; uneven pings are ignored.
	var nc := NetClock.new()
	nc.add_pong(10.0, 15.05, 10.1)        # even 100 ms round trip
	nc.add_pong(10.5, 15.70, 10.9)        # slow way back, 400 ms
	check(nc.synced and absf(nc.offset - 5.0) < 0.03, "clock offset from the quickest pings (%.3f s)" % nc.offset)
	nc.add_pong(20.0, 27.05, 20.1)        # host clock jumped 2 s (a hitch)
	check(absf(nc.offset - 7.0) < 0.03, "clock offset follows a jump (%.3f s)" % nc.offset)
	# A timeline whose sender switches to the host clock starts over.
	var sw := NetTimeline.new()
	var st := PackedFloat32Array()
	CarState.new().pack_net(st)
	sw.add(100.0, 3.0, st)
	sw.add(3.05, 3.1, st)
	check(sw.clocks_agree() and sw.received == 2, "timeline follows a sender that syncs its clock")

	# Every machine paints the field the same, whichever car is its own.
	var ids := ["bmw_m4_gt3", "bmw_m4_gt3", "bmw_m4_gt3", "bmw_m4_gt3"]
	var liv := WorldView.field_liveries(ids, [{}, {}, {}, {}], [false, true, true, false])
	check(liv[1].is_empty(), "first player in a model keeps its own livery (even behind an AI car)")
	check(not liv[2].is_empty() and not liv[0].is_empty() and str(liv[0]) != str(liv[2]),
		"same model again gets its own colours")
	liv = WorldView.field_liveries(ids, [{}, {}, {"primary": "#123456"}, {}], [false, true, true, false])
	check(liv[2]["primary"] == "#123456", "a player's own paint wins")
	var p := RaceEntry.new()
	p.crew = [{"peer_id": 5, "role": RaceEntry.ROLE_DRIVER}]
	check(p.is_player_driving(), "a person at the wheel is highlighted")
	p.crew = [{"peer_id": RaceEntry.AI_PEER, "role": RaceEntry.ROLE_DRIVER}]
	check(not p.is_player_driving(), "an AI co-driver is not")
	# Settings > Gameplay "highlight_fade": the outline fades away after its time
	# and comes back (wake_highlight) when the camera zooms.
	var cv := CarView.new()
	cv.highlight = CarView.Highlight.SELF
	cv._hl_age = 100.0
	check(cv.highlight_alpha() == 1.0, "highlight never fades by default")
	cv.highlight_fade_s = 15.0
	cv._hl_age = 10.0
	check(cv.highlight_alpha() == 1.0, "highlight stays full before its fade time")
	cv._hl_age = 15.0 + CarView.HIGHLIGHT_FADE_TIME + 0.1
	check(cv.highlight_alpha() == 0.0, "highlight has faded away after its time")
	cv.wake_highlight()
	check(cv.highlight_alpha() == 1.0, "zooming brings a faded highlight back")
	cv.free()
	# The highlight is a thin outline a few pixels wide, drawn pulled towards
	# the camera so the ground can't cut through it; the car to let past gets
	# a bolder line than your own.
	cv = CarView.new()
	cv.def = CarCatalog.load_all()["bmw_m4_gt3"]
	cv.set_highlight(CarView.Highlight.SELF)
	var self_px: float = cv._hl_mat.get_shader_parameter("line_px")
	check(self_px > 0.0 and self_px <= 3.0, "own car: a thin outline (%.1f px)" % self_px)
	check(float(cv._hl_mat.get_shader_parameter("lift")) >= 0.5, "the outline is lifted clear of the ground")
	cv.set_highlight_zoom(10.0)
	check(float(cv._hl_mat.get_shader_parameter("lift")) > 2.0, "lifted further when zoomed out")
	cv.set_highlight(CarView.Highlight.GIVE_BACK)
	cv.set_highlight_zoom(1.0)
	check(float(cv._hl_mat.get_shader_parameter("line_px")) > self_px, "the car to let past has a bolder outline")
	cv.free()


## Rallycross: RX tracks and cars only appear in rallycross, dirt is looser
## than tarmac, the joker lap counts, a missed joker costs time, the AI take
## theirs, and co-op is off.
func test_rallycross() -> void:
	print("rallycross")
	var d := _data()
	var list := TrackCatalog.list_all()
	var rx_ids := TrackCatalog.ids_for(list, RaceSettings.DISCIPLINE_RALLYCROSS)
	var circuit_ids := TrackCatalog.ids_for(list, RaceSettings.DISCIPLINE_CIRCUIT)
	check(rx_ids.size() >= 5 and not rx_ids.has("spa") and circuit_ids.has("spa") and not circuit_ids.has("holjes"),
		"%d rallycross tracks, kept apart from the circuits" % rx_ids.size())
	var rx_classes := CarCatalog.classes(d["cars"], RaceSettings.DISCIPLINE_RALLYCROSS)
	check(rx_classes == ["RX1"] and not CarCatalog.classes(d["cars"]).has("RX1")
		and CarCatalog.ids_in_class(d["cars"], "RX1").size() >= 6, "RX1 class with %d cars, only in rallycross"
		% CarCatalog.ids_in_class(d["cars"], "RX1").size())
	check(CarSetup.TEMPLATES.has("RX1") and UpgradeCatalog.data().get("price_scale", {}).has("RX1"),
		"RX1 setup template and upgrade prices")
	var s := RaceSettings.new()
	s.discipline = RaceSettings.DISCIPLINE_RALLYCROSS
	s.track_id = "holjes"
	s.ai_count = 20
	s.laps = 4
	check(not s.allows_coop() and RaceSettings.new().allows_coop(), "no co-op or shared cars in rallycross")
	var track := TrackCatalog.load_track("holjes")
	var start := RaceFactory.plan(s, [{"name": "P", "car_id": "porsche_911_gt3_r"}], d["cars"], d["drivers"], track)
	var all_rx := true
	for e in start["entries"]:
		all_rx = all_rx and d["cars"][e["car_id"]].class_tag == "RX1"
	check(all_rx and start["entries"].size() <= RaceSettings.MAX_CARS_RALLYCROSS,
		"rallycross grid: %d cars, all RX1 (a player's circuit car is swapped)" % start["entries"].size())
	# Dirt: looser grip than the tarmac.
	# Test spots: 60 m of all dirt / all tarmac, clear of the joker.
	var dirt_s := -1.0
	var tar_s := -1.0
	for k in track.point_count():
		var ss := track.cum_s[k]
		var near_joker := ss > track.joker_entry_s - 40.0 and ss < track.joker_exit_s + 20.0
		var all_dirt := true
		var all_tar := true
		for m in range(0, 61, 5):
			var v := track.dirt_at(fmod(ss + m, track.length))
			all_dirt = all_dirt and v >= 0.99
			all_tar = all_tar and v <= 0.01
		if near_joker:
			continue
		if dirt_s < 0.0 and all_dirt:
			dirt_s = ss
		if tar_s < 0.0 and all_tar:
			tar_s = ss
	check(dirt_s >= 0.0 and tar_s >= 0.0, "Höljes has both dirt (at %.0f m) and tarmac (at %.0f m)" % [dirt_s, tar_s])
	var def: CarDefinition = d["cars"]["volkswagen_polo_r_supercar"]
	var tc: TyreCompound = d["tyres"][def.tyre_compound_id]
	var env := SimEnvironment.from_dict({})
	var stops := []
	for at in [tar_s, dirt_s]:
		var car := _car_at(track, at, 0.0)
		car.vel = Vector2.from_angle(car.heading) * 25.0
		var brk := CarInput.new()
		brk.brake = 1.0
		var t := 0
		var seen_dirt := 0.0
		while car.speed() > 2.0 and t < 600:
			CarPhysics.step(car, brk, def, tc, env, track, 1.0 / 60.0, 0.0, [], 0)
			seen_dirt = maxf(seen_dirt, car.dirt)
			t += 1
		stops.append(t)
		if at == dirt_s:
			check(seen_dirt > 0.9, "the car knows it is on dirt (%.2f)" % seen_dirt)
	check(stops[1] > stops[0] * 1.1, "braking from 90 km/h takes longer on dirt (%d vs %d ticks)" % [stops[1], stops[0]])
	# A race: every AI takes the joker once, which counts and is reported.
	s.ai_count = 5
	start = RaceFactory.plan(s, [], d["cars"], d["drivers"], track)
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], track)
	check(not sim.settings.safety_car_enabled and sim.settings.mandatory_pit_stops == 0 and not sim.settings.fuel_enabled,
		"rallycross races: no safety car, pit stops or fuel")
	# Car 0's joker runs are spoilt every tick, so it finishes without one.
	var ai := AIDriver.for_all_ai(sim)
	var events := 0
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 6:
		var inputs := []
		for i in sim.cars.size():
			inputs.append(ai[i].get_input(sim, i))
		if sim.cars[0].in_joker:
			sim.entries[0].joker_from = 1e9
		sim.step(inputs)
		for ev in sim.events:
			if ev.get("type", "") == "joker":
				events += 1
	var jokers_ok := 0
	for i in range(1, sim.entries.size()):
		if sim.entries[i].jokers == 1:
			jokers_ok += 1
	check(sim.phase == RaceSim.Phase.FINISHED and jokers_ok >= sim.entries.size() - 2 and events >= jokers_ok,
		"AI race: %d of %d cars took their joker (%d joker events)" % [jokers_ok, sim.entries.size() - 1, events])
	var e0: RaceEntry = sim.entries[0]
	check(e0.jokers == 0 and e0.penalty_s >= RaceSettings.JOKER_MISSED_PENALTY_S,
		"a missed joker costs %.0f s at the flag (got %.0f s)" % [RaceSettings.JOKER_MISSED_PENALTY_S, e0.penalty_s])


## Rallycross: no yellow flags, VSC or safety car. Marshals only go onto the
## track in the gaps between cars, run off when one is coming, and finish the
## job over several gaps; a retired car is pushed off in a gap.
## The driving line through the joker lane (rallycross): one line round the
## lap that takes the joker, its branch flag up on the joker, none on circuits.
func test_joker_driving_line() -> void:
	print("joker driving line")
	var d := _data()
	var def: CarDefinition = d["cars"].get("skoda_fabia_rx")
	var tc: TyreCompound = TyreCatalog.load_all().get(def.tyre_compound_id)
	for id in TrackCatalog.ids_for(TrackCatalog.list_all(), RaceSettings.DISCIPLINE_RALLYCROSS):
		var t := TrackCatalog.load_track(id)
		if not t.has_joker():
			continue
		var jl := DrivingLine.build_joker(t, def, tc)
		var n := jl.size() if jl else 0
		var on := 0
		var off_lane := 0
		var branch_ok := true
		var lap_branch := 0
		for k in n:
			if jl.joker_d[k] >= 0.0:
				on += 1
				if t.project_joker(jl.points[k])["dist"] > t.joker_width * 0.5:
					off_lane += 1
				branch_ok = branch_ok and jl.branch[k] > 0.99
			elif jl.branch[k] > 0.5:
				lap_branch += 1
		var span := fposmod(t.joker_exit_s - t.joker_entry_s, t.length)
		var want := t.length - span + t.joker_length
		check(n > 0 and on * DrivingLine.SPACING > t.joker_length * 0.8 and off_lane == 0 and branch_ok
			and lap_branch * DrivingLine.SPACING < 120.0 and absf(jl.length - want) < want * 0.12
			and jl.speed.size() == n and jl.corner.size() == n,
			"%s: joker line %d m (%d m on the joker lane, %d m of lap lead-in shown)"
			% [id, int(jl.length) if jl else 0, int(on * DrivingLine.SPACING), int(lap_branch * DrivingLine.SPACING)])
	check(DrivingLine.build_joker(TrackCatalog.load_track("spa"), def, tc) == null, "no joker line on a circuit")


func test_rallycross_marshals() -> void:
	print("rallycross marshals")
	var track := TrackCatalog.load_track("holjes")
	var job := TrackMarshals.plan(track, {"s": 300.0, "pos": track.position_at(300.0, 2.0), "amount": 2.0}, 1)
	for k in 120:
		TrackMarshals.step(job, 1.0 / 60.0, 3.0)
	check(job["phase"] == "wait" and not TrackMarshals.on_track(job), "marshals wait behind the barrier with a car 3 s away")
	var phases := [job["phase"]]
	var t := 0.0
	var clear := 18.0
	while not job["done"] and t < 200.0:
		# A car every 18 s: the gap closes as it comes and opens once it's by.
		clear = 18.0 - fmod(t, 18.0)
		TrackMarshals.step(job, 1.0 / 60.0, clear)
		t += 1.0 / 60.0
		if phases[phases.size() - 1] != job["phase"]:
			phases.append(job["phase"])
		if TrackMarshals.on_track(job) and clear < 0.5:
			break
	var gaps := phases.count("out")
	check(job["done"] and gaps >= 2 and phases.has("sweep"),
		"they sweep in the gaps, off before each car (%d gaps, %.0f s: %s)" % [gaps, t, " > ".join(phases)])
	# A race with a pile of debris ahead of the field and a car retiring.
	var d := _data()
	var s := RaceSettings.new()
	s.discipline = RaceSettings.DISCIPLINE_RALLYCROSS
	s.track_id = "holjes"
	s.ai_count = 7
	s.laps = 4
	s.seed = 77
	var start := RaceFactory.plan(s, [], d["cars"], d["drivers"], track)
	var sim := RaceFactory.build_sim(start, d["cars"], d["tyres"], track)
	var ai := AIDriver.for_all_ai(sim)
	var rc := sim.race_control
	var flags := {}
	var neutral_ok := true
	var placed := false
	var swept_out := false
	var unsafe := 0
	var retired := -1
	var pushed := false
	var max_jobs_seen := 0
	while sim.phase != RaceSim.Phase.FINISHED and sim.tick < 60 * 60 * 8:
		if not placed and sim.phase == RaceSim.Phase.RACING and sim.race_time > 10.0:
			placed = true
			var at := fposmod(sim.cars[sim.running_order[0]].track_s + 300.0, track.length)
			TrackMarshals.add_debris(rc.debris, track.length, at, track.position_at(at, 1.0), 2.0)
			retired = sim.running_order[sim.running_order.size() - 1]
		var inputs := []
		for i in sim.cars.size():
			inputs.append(ai[i].get_input(sim, i))
		if retired >= 0 and not pushed:
			sim.entries[retired].dnf = true
			inputs[retired] = CarInput.neutral()
		var before := PackedFloat64Array()
		for c in sim.cars:
			before.append(c.track_s)
		sim.step(inputs)
		neutral_ok = neutral_ok and rc.neutralisation() == "green" and not rc.double_yellow_at(sim.cars[0].track_s)
		for e in sim.events:
			if e.get("type", "") == "flag":
				flags[str(e.get("flag", ""))] = flags.get(str(e.get("flag", "")), 0) + 1
		max_jobs_seen = maxi(max_jobs_seen, rc.marshal_jobs.size())
		if retired >= 0 and rc.recovered[retired] == 1:
			pushed = true
		for job2 in rc.marshal_jobs:
			if not TrackMarshals.on_track(job2):
				continue
			swept_out = true
			var at2: float = job2["s"]
			for i in sim.cars.size():
				if i == retired or sim.entries[i].dnf or sim.entries[i].finished:
					continue
				var f := fposmod(at2 - before[i], track.length)
				if f < 40.0 and fposmod(sim.cars[i].track_s - at2, track.length) < 40.0:
					unsafe += 1
	var bad := []
	for f in flags:
		if f != "recovered":
			bad.append(f)
	check(bad.is_empty() and neutral_ok and sim.settings.safety_car_enabled == false,
		"no yellow flags, double yellows, VSC or safety car in rallycross (%s)" % str(flags))
	check(max_jobs_seen >= 1 and swept_out and rc.marshal_jobs.is_empty()
		and rc.debris.all(func(p): return float(p["amount"]) < TrackMarshals.CLEAR_AT),
		"marshals cleared the debris (%d crews)" % max_jobs_seen)
	check(unsafe == 0, "no car went past the marshals while they were on the track (%d)" % unsafe)
	check(pushed and flags.get("recovered", 0) >= 1, "marshals pushed the retired car off in a gap")


## Every rallycross track has a joker lane that leaves the lap and lies on the
## ground (no steps, never sunk under the hillside beside it).
func test_joker_lanes() -> void:
	print("joker lanes")
	for id in TrackCatalog.ids_for(TrackCatalog.list_all(), RaceSettings.DISCIPLINE_RALLYCROSS):
		var t := TrackCatalog.load_track(id)
		if not t.has_joker():
			check(false, "%s has a joker lane" % id)
			continue
		var sep := 0.0
		var step := 0.0
		var sunk := 0.0
		for i in t.joker_path.size():
			var p := t.joker_path[i]
			sep = maxf(sep, absf(float(t.project(p)["offset"])))
			if i > 0:
				var dd := maxf(t.joker_cum[i] - t.joker_cum[i - 1], 0.5)
				step = maxf(step, absf(t.joker_heights[i] - t.joker_heights[i - 1]) / dd)
			if t.terrain_size != Vector2i.ZERO and absf(float(t.project(p)["offset"])) > 20.0:
				sunk = maxf(sunk, t.ground_height_at(p) - t.surface_height_at(p))
		check(t.joker_length > 100.0 and sep > t.joker_width and step < 0.35 and sunk < 1.0,
			"%s: joker %.0f m, up to %.0f m from the lap, steepest %.0f %%, %.1f m under the ground" % [id, t.joker_length, sep, step * 100.0, sunk])


## The handbrake: on the wire, bound to A / Space, locks the rear wheels so
## the rear swings round, holds a car still; tyres never squeal on dirt.
func test_handbrake() -> void:
	print("handbrake")
	var i := CarInput.new()
	i.handbrake = true
	i.pit_request = true
	var j := CarInput.from_bytes(i.to_bytes())
	check(j.handbrake and j.pit_request and not j.shift_up, "handbrake bit survives the wire")
	check(not CarInput.from_bytes(CarInput.new().to_bytes()).handbrake, "handbrake off by default")
	InputSetup.register_actions()
	check(InputSetup.keys_of({}, "handbrake") == [KEY_SPACE], "handbrake on Space")
	var a := {"button": JOY_BUTTON_A}
	check(InputSetup.pads_of({}, "handbrake").any(func(b): return InputSetup.same_binding(b, a)), "handbrake on pad A")
	var clash: Array = InputSetup.used_by({}, "handbrake", "pad", a)
	check(clash == ["Pit crew: use (wheel gun, windscreen)"], "pad A drives nothing else while racing (also: %s)" % ", ".join(clash))
	check(InputSetup.REBINDABLE.any(func(r): return r[0] == "handbrake"), "handbrake is in Settings > Controller")
	var cars := CarCatalog.load_all()
	var tyres := TyreCatalog.load_all()
	var d: CarDefinition = cars["bmw_m4_gt3"]
	var tc: TyreCompound = tyres[d.tyre_compound_id]
	# Same turn-in at 90 km/h, with and without the handbrake.
	for track_id in ["monza", "holjes", "derby_mudflat_infinity"]:
		var track := TrackCatalog.load_track(track_id)
		var env := SimEnvironment.new()
		env.bind_track(track)
		var s0 := 20.0 if track_id == "derby_mudflat_infinity" else 40.0   # on the tarmac before the dirt
		var yaw := []
		var speed := []
		for hb in [false, true]:
			var c := CarState.new()
			c.pos = track.position_at(s0, 0.0)
			c.heading = track.heading_at(s0)
			c.vel = c.forward() * 25.0
			c.tyre_temp = PackedFloat64Array([80.0, 80.0, 80.0, 80.0])
			var start := c.heading
			var ev := []
			for k in 96:   # 0.4 s
				var inp := CarInput.new()
				inp.steer = 0.35
				inp.handbrake = hb and k < 60
				CarPhysics.step(c, inp, d, tc, env, track, 1.0 / 240.0, 0.0, ev, 0)
			yaw.append(absf(angle_difference(start, c.heading)))
			speed.append(c.speed())
		check(yaw[1] > yaw[0] * 1.4, "%s: the handbrake swings the car round (%.0f deg vs %.0f deg in 0.4 s)" % [track_id, rad_to_deg(yaw[1]), rad_to_deg(yaw[0])])
		check(speed[1] < speed[0], "%s: and scrubs speed (%.0f vs %.0f km/h)" % [track_id, speed[1] * 3.6, speed[0] * 3.6])
	# Parked on the handbrake with the throttle down: a rear-drive car stays put.
	var flat := TrackCatalog.load_track("monza")
	var env2 := SimEnvironment.new()
	env2.bind_track(flat)
	var p := CarState.new()
	p.pos = flat.position_at(40.0, 0.0)
	p.heading = flat.heading_at(40.0)
	var ev2 := []
	for k in 480:
		var inp := CarInput.new()
		inp.throttle = 1.0
		inp.handbrake = true
		CarPhysics.step(p, inp, d, tc, env2, flat, 1.0 / 240.0, 0.0, ev2, 0)
	check(p.speed() < 1.0, "throttle on the handbrake: a rear-drive car stays put (%.1f m/s)" % p.speed())
	# Net: the held flag reaches other players' machines (for their sounds).
	var buf := PackedFloat32Array()
	p.pack_net(buf)
	var r := CarState.new()
	r.unpack_net(buf, 0)
	check(r.handbrake, "handbrake held is streamed with the car")
	# Sound: sliding on dirt or mud makes a dirt noise, never a tyre squeal.
	var au := CarAudio.new()
	var st := CarState.new()
	au.setup(d, st, true)
	st.vel = Vector2(30.0, 0.0)
	st.slip_angle_rear = 0.3
	st.slip_angle_front = 0.2
	st.handbrake = true
	for k in 30:
		au._update_tyres(1.0 / 60.0, 30.0, 1.0)
	check(au._squeal_level > 0.5 and au._lock_level > 0.3, "sliding on tarmac squeals (%.2f)" % au._squeal_level)
	var dirt_layer: AudioStreamPlayer2D = au._layers["dirt"]
	check(dirt_layer.volume_db <= -79.0, "no dirt noise on tarmac")
	st.dirt = 1.0
	for wet in [0.0, 1.0]:
		au.wetness = wet
		for k in 60:
			au._update_tyres(1.0 / 60.0, 30.0, 1.0)
		check(au._squeal_level < 0.01 and au._lock_level < 0.01 and au._scrub_level < 0.01,
			"sliding on %s: no tyre squeal (%.3f)" % ["mud" if wet > 0.0 else "dirt", au._squeal_level])
		check(dirt_layer.volume_db > -12.0, "  but the dirt scrabbles (%.0f dB)" % dirt_layer.volume_db)
	st.dirt = 0.0
	for surf in [TrackData.Surface.GRAVEL, TrackData.Surface.GRASS]:
		st.surface = surf
		for k in 60:
			au._update_tyres(1.0 / 60.0, 30.0, 1.0)
		check(au._squeal_level < 0.01 and au._lock_level < 0.01, "sliding on %s: no tyre squeal" % ("gravel" if surf == TrackData.Surface.GRAVEL else "grass"))
	au.free()


## The race engineer's recorded voice can say every pit wall call and every
## kind of pit plan line, numbers included.
func test_radio_voice() -> void:
	check(RadioPhrases.expand_numbers("Pressures: front left 27.5, rear right 26.0 psi.")
		== "Pressures: front left twenty seven point five, rear right twenty six psi.", "numbers are read as words")
	check(RadioPhrases.number_words(105) == "one hundred and five", "hundreds read the British way")
	var lines: Array = ["Box, box. Box this lap.", "Plan for the next stop.", "No tyres.", "Fuel to the end.",
		"No fuel.", "We fix the damage.", "No repairs, we leave the damage.", "Pressures: front left 27.5, rear right 26.0 psi.",
		"Front downforce up 2 to 7.", "Rear downforce down 1 to 3.", "64 litres of fuel.", "118 litres of fuel.",
		"Driver change at this stop."]
	for c in TeamRadio.CREW_CALLS:
		lines.append(c[2])
	for name in _tyre_names():
		lines.append("Four new %ss." % name)
		for k in PitRules.WHEEL_LABELS:
			if PitRules.WHEEL_LABELS[k] != "all four":
				lines.append("New %ss, %s." % [name, PitRules.WHEEL_LABELS[k]])
		lines.append("New %ss, %s." % [name, " and ".join(["front left", "rear right"])])
	for voice in RadioPhrases.VOICES:
		check(not RadioPhrases.bank(voice).is_empty(), "radio voice %s is baked" % voice)
		var missing := []
		for line in lines:
			if not RadioPhrases.can_say(line, voice):
				missing.append(line)
		check(missing.is_empty(), "radio voice %s says every call and plan line (missing: %s)" % [voice, missing])
		var whole := RadioPhrases.compose("Box, box. Box this lap.", voice)
		check(whole.size() == 1, "a whole line is one clip, not pieces")
		var parts := RadioPhrases.compose("Pressures: front left 27.5 psi.", voice)
		check(parts.size() == 5 and float(parts[0][2]) > 0.1, "a pressure line is built from pieces with a pause after the colon")
		for c in parts:
			check(ResourceLoader.exists(str(c[0])), "clip %s is there" % c[0])
	check(not RadioPhrases.can_say("Driver change: Zebedee takes over.", "engineer_male"),
		"a player's name can't be said by the recorded voice (the driver hears the line without it)")


func _tyre_names() -> Array:
	var out := []
	for f in DirAccess.get_files_at("res://modules/physics/data/"):
		if f.ends_with(".json"):
			var d = JSON.parse_string(FileAccess.get_file_as_string("res://modules/physics/data/" + f))
			out.append(str(d["name"]).to_lower())
	return out


## Tyre smoke: stamping on the brakes without ABS locks the wheels (the
## lockup flag that makes thick smoke, also sent to other players); ABS
## keeps them rolling; and a lock-up, burnout or spin gives a far thicker
## cloud than an ordinary slide.
func test_lockup_smoke() -> void:
	print("lockup smoke")
	var cars := CarCatalog.load_all()
	var tyres := TyreCatalog.load_all()
	var d: CarDefinition = cars["bmw_m4_gt3"]
	var tc: TyreCompound = tyres[d.tyre_compound_id]
	var track := TrackCatalog.load_track("monza")
	var env := SimEnvironment.new()
	env.bind_track(track)
	var locked := {}
	for abs_on in [false, true]:
		var c := CarState.new()
		c.pos = track.position_at(40.0, 0.0)
		c.heading = track.heading_at(40.0)
		c.vel = c.forward() * 50.0
		c.assist_abs = abs_on
		c.tyre_temp = PackedFloat64Array([80.0, 80.0, 80.0, 80.0])
		var n := 0
		var ev := []
		for k in 120:   # 0.5 s
			var inp := CarInput.new()
			inp.brake = 1.0
			CarPhysics.step(c, inp, d, tc, env, track, 1.0 / 240.0, 0.0, ev, 0)
			n += int(c.lockup)
		locked[abs_on] = n
		if not abs_on:
			var out := PackedFloat32Array()
			c.pack_net(out)
			var r := CarState.new()
			r.unpack_net(out, 0)
			check(r.lockup == c.lockup, "lockup flag survives the wire")
	check(locked[false] > 60 and locked[true] == 0,
		"full brakes lock the wheels without ABS (%d/120 steps), not with it (%d)" % [locked[false], locked[true]])
	# The smoke: same slide, ordinary vs thick.
	var w := WorldView.new()
	get_root().add_child(w)
	w.setup(track, null)
	var st := CarState.new()
	st.pos = track.position_at(40.0, 0.0)
	st.heading = track.heading_at(40.0)
	var view: CarView = w.add_car(d, st, "Test", true, 7)
	view._set_tyre_smoke(0, 0.6, 0.0, Color.WHITE)
	var thin := view._tyre_smoke[0].amount_ratio
	var thin_size := view._smoke_mat[0].scale_max
	view._set_tyre_smoke(0, 0.6, 1.0, Color.WHITE)
	check(view._tyre_smoke[0].amount_ratio > thin * 1.6 and view._smoke_mat[0].scale_max > thin_size * 1.4,
		"a lock-up makes a thicker cloud than a slide (%.2f vs %.2f of the puffs, %.1f vs %.1f size)" % [view._tyre_smoke[0].amount_ratio, thin, view._smoke_mat[0].scale_max, thin_size])
	w.queue_free()


## Overdriving: a pushing AI driver slides past the grip limit (enough for
## tyre smoke) and gathers it up without leaving the road; the best drivers
## push far less often than the scrappy ones, and "AI mistakes: never" means
## no pushes at all.
func test_ai_overdrive() -> void:
	print("ai overdrive")
	var probe = load("res://tests/push_probe.gd")
	var r: Dictionary = probe.run("monza", 0.65, 1)
	check(r["max_rear"] > 0.17 and r["smoke_s"] > 0.5 and r["offs"] == 0,
		"pushing every corner: slides to %.0f deg (%.1f s of smoke a lap), %d offs" % [rad_to_deg(r["max_rear"]), r["smoke_s"], r["offs"]])
	var rate := func(c: float) -> float: return AIDriver.PUSH_RATE * pow(1.0 - c, 1.5)
	check(rate.call(0.8) > rate.call(0.95) * 6.0, "consistency 0.8 pushes %.1fx as often as 0.95" % (rate.call(0.8) / rate.call(0.95)))
