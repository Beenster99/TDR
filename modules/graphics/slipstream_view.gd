class_name SlipstreamView
extends Node3D
## Shows where the slipstream is: a soft shaded band on the road behind each
## of the nearest cars ahead of ours, as long and as wide as the tow reaches
## (Slipstream.DRAFT_RANGE, widening by Slipstream.WAKE_SPREAD), strongest
## right behind the car and fading out with distance like the tow itself.
## Streaks of air flow back through it. While our car is in a tow, that wake
## shows a shade lighter, more so the closer we are. Our own car's wake shows
## too, fainter, for the cars behind. Wakes build with speed (none below
## Slipstream.WAKE_MIN), so they show down the straights. Greys only, kept
## subtle (user, 2026-12-24). Goes straight back from each car along the
## way it points (as the tow in Slipstream.compute), never along the road
## (user, 2026-12-26). Settings > Gameplay > Show slipstream.

const MAX_WAKES := 2           ## nearest cars ahead to show a wake for
const LOOK_AHEAD := 30.0       ## m: wakes show once our nose is this far from their reach
const SEGMENTS := 20
const LIFT := 0.1              ## above the road, under the driving line
const COLOUR := Color(0.75, 0.75, 0.75)  ## soft grey
const LIT := Color(0.92, 0.92, 0.92)     ## a lighter grey while we are in it
const ALPHA := 0.13            ## shading right behind the car
const ALPHA_LIT := 0.22        ## the same while our car is in this tow at full strength
const ALPHA_OWN := 0.09        ## our own car's wake, behind us (fainter: it's for the cars behind)
const STREAK_ALPHA := 0.4
const STREAK_LEN := 3.5        ## m per streak of air
const STREAK_GAP := 9.0        ## m from one streak to the next
const STREAK_W := 0.1          ## half width of a streak (m)
const STREAK_SPEED := 22.0     ## m/s the streaks flow back at

var track_view: TrackView
var track: TrackData
var _mesh := ImmediateMesh.new()
var _mat := StandardMaterial3D.new()
var _mi := MeshInstance3D.new()
var _time := 0.0
## The wake being drawn: its car's tail, straight back and to its right.
var _tail := Vector2.ZERO
var _back := Vector2.LEFT
var _side := Vector2.UP
var _tail_s := 0.0
## What update() drew last: [leader index, strength of our tow from it]
## per wake (tests read it).
var wakes: Array = []


func setup(tv: TrackView) -> void:
	track_view = tv
	track = tv.track
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.vertex_color_use_as_albedo = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.render_priority = 1
	_mi.mesh = _mesh
	_mi.material_override = _mat
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mi)


## Every frame. me: our car's index. skip[i] true: car i leaves no wake
## (in the pit lane, out of play). The wakes are worked out here from where
## the cars are; our car's draft (set by the race) says which one we're in.
func update(me: int, cars: Array, defs: Array, skip: Array, delta: float) -> void:
	_time += delta
	_mesh.clear_surfaces()
	wakes.clear()
	if me < 0 or me >= cars.size():
		return
	var mine: CarState = cars[me]
	var my_def: CarDefinition = defs[me]
	var length := track.length
	# The nearest cars ahead on the road, going our way.
	var ahead := []
	for j in cars.size():
		if j == me or (j < skip.size() and skip[j]):
			continue
		var o: CarState = cars[j]
		if Slipstream.speed_factor(o.vel.length()) <= 0.0 or o.air_h > 0.05:
			continue
		if mine.forward().dot(o.forward()) < Slipstream.ALIGN_MIN:
			continue
		var od: CarDefinition = defs[j]
		var gap := fposmod(o.track_s - mine.track_s, length) - (my_def.length + od.length) * 0.5
		if gap < -od.length * 0.5 or gap > Slipstream.DRAFT_RANGE + LOOK_AHEAD:
			continue
		ahead.append([gap, j])
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	# Our own wake, for the cars behind us.
	if not (me < skip.size() and skip[me]) and mine.air_h <= 0.05 and Slipstream.speed_factor(mine.vel.length()) > 0.0:
		_draw_wake(mine, my_def, Slipstream.speed_factor(mine.vel.length()), 0.0, ALPHA_OWN)
		wakes.append([me, 0.0])
	if ahead.is_empty():
		_mesh.surface_end()
		return
	ahead.sort_custom(func(a, b): return a[0] < b[0])
	# The wake we're in: the nearest car ahead whose wake covers our car.
	var in_tow := -1
	if mine.draft > 0.03:
		for a in ahead:
			var o: CarState = cars[a[1]]
			var g: float = maxf(a[0], 0.0)
			var of := o.forward()
			var lat := absf((mine.pos - o.pos).dot(Vector2(-of.y, of.x)))
			if g < Slipstream.DRAFT_RANGE and lat < _half_width(defs[a[1]], g) + my_def.width * 0.5:
				in_tow = a[1]
				break
	var show := []
	for k in mini(ahead.size(), MAX_WAKES):
		show.append(ahead[k][1])
	if in_tow >= 0 and not show.has(in_tow):
		show[show.size() - 1] = in_tow
	for j in show:
		var o: CarState = cars[j]
		var od: CarDefinition = defs[j]
		var lit: bool = j == in_tow
		# In the tow it lights up more the stronger the tow (the closer we are).
		var tow := clampf(mine.draft / Slipstream.DRAFT_MAX, 0.0, 1.0) if lit else 0.0
		_draw_wake(o, od, Slipstream.speed_factor(o.vel.length()), tow, lerpf(ALPHA, ALPHA_LIT, tow))
		wakes.append([j, mine.draft if lit else 0.0])
	_mesh.surface_end()


## tow: how strong our tow from this wake is (0..1, 0 = not in it).
func _draw_wake(o: CarState, od: CarDefinition, speed_f: float, tow: float, alpha: float) -> void:
	# Straight back from the car along its own heading (the way it points,
	# not the way the road goes), from its tail.
	_back = -o.forward()
	_side = o.right()
	_tail = o.pos + _back * od.length * 0.5
	_tail_s = o.track_s - od.length * 0.5
	var off := 0.0
	var col := COLOUR.lerp(LIT, tow)
	var a_max := alpha * speed_f
	var range_m := Slipstream.DRAFT_RANGE
	# The shaded band: clear at its edges, shaded in the middle.
	for k in SEGMENTS:
		var g0 := range_m * k / SEGMENTS
		var g1 := range_m * (k + 1) / SEGMENTS
		var a0 := a_max * _strength(g0)
		var a1 := a_max * _strength(g1)
		var w0 := _half_width(od, g0)
		var w1 := _half_width(od, g1)
		var s0 := g0
		var s1 := g1
		var edges := [-1.0, -0.45, 0.45, 1.0]
		var fade := [0.0, 1.0, 1.0, 0.0]
		for e in 3:
			_quad(_v(s0, off + edges[e] * w0), _v(s0, off + edges[e + 1] * w0),
				_v(s1, off + edges[e] * w1), _v(s1, off + edges[e + 1] * w1),
				Color(col, a0 * fade[e]), Color(col, a0 * fade[e + 1]),
				Color(col, a1 * fade[e]), Color(col, a1 * fade[e + 1]))
	# Streaks of air flowing back through the middle of it.
	var phase := fposmod(_time * STREAK_SPEED * maxf(speed_f, 0.3), STREAK_GAP)
	var sa := STREAK_ALPHA * speed_f * alpha / ALPHA
	var streak_col := col.lightened(0.3)
	for lane in [-0.3, 0.0, 0.3]:
		var g := phase - STREAK_GAP
		while g < range_m:
			# Four stations along the streak: clear, solid, solid, clear.
			var st := [g, g + STREAK_LEN * 0.3, g + STREAK_LEN * 0.7, g + STREAK_LEN]
			var fa := [0.0, 1.0, 1.0, 0.0]
			for q in 3:
				var g0: float = clampf(st[q], 0.0, range_m)
				var g1: float = clampf(st[q + 1], 0.0, range_m)
				if g1 <= g0:
					continue
				var w0 := _half_width(od, g0)
				var w1 := _half_width(od, g1)
				var o0: float = off + lane * w0
				var o1: float = off + lane * w1
				var c0 := Color(streak_col, sa * _strength(g0) * lerpf(fa[q], fa[q + 1], (g0 - st[q]) / (st[q + 1] - st[q])))
				var c1 := Color(streak_col, sa * _strength(g1) * lerpf(fa[q], fa[q + 1], (g1 - st[q]) / (st[q + 1] - st[q])))
				_quad(_v(g0, o0 - STREAK_W), _v(g0, o0 + STREAK_W),
					_v(g1, o1 - STREAK_W), _v(g1, o1 + STREAK_W), c0, c0, c1, c1)
			g += STREAK_GAP


## How strong the tow is g m behind the car (0..1), as in Slipstream.compute.
static func _strength(g: float) -> float:
	return pow(clampf(1.0 - g / Slipstream.DRAFT_RANGE, 0.0, 1.0), Slipstream.DRAFT_FALLOFF)


static func _half_width(od: CarDefinition, g: float) -> float:
	return od.width * 0.5 + Slipstream.WAKE_SPREAD * g / 10.0


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	for v in [[a, ca], [b, cb], [c, cc], [b, cb], [d, cd], [c, cc]]:
		_mesh.surface_set_color(v[1])
		_mesh.surface_add_vertex(v[0])


## A point g m behind the wake's car and lat m to its right, on the ground.
func _v(g: float, lat: float) -> Vector3:
	var p := _tail + _back * g + _side * lat
	var y := track_view.surface_height(p, track.index_at(_tail_s - g)) if track_view.has_elevation() else 0.0
	return Vector3(p.x, y + LIFT, p.y)
