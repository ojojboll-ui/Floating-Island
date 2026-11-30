extends RefCounted
## A house: a square or round ruin shape that becomes a building, with as
## many storeys as its height holds and a roof of clay tiles or thatch.
##
## Its walls are the ruins' own (RuinBuilder.wall), with a door at the front,
## windows on every storey and a band of stone where one storey meets the
## next. A square house has a gable roof along its longer side, stone gables
## at its ends; a round one a cone. The roof is laid piece by piece on
## rafters: tiles overlapping row on row, or thick layers of straw.
##
## It ages with the other ruins: first the roof loses tiles or straw in
## patches, then its rafters go, and last the walls crumble from the top.
##
## record: {kind "house", shape "square"|"round", at [x, z], size [w, d]
## (a round house uses w), height (of its walls), rot, roof "tile"|"thatch",
## seed}

const RuinBuilder := preload("res://scripts/ruin_builder.gd")
const Stones := RuinBuilder.Stones

const STOREY := 2.4          # about this high a storey
const MAX_STOREYS := 4
const OVERHANG := 0.35
const TILE_W := 0.26
const TILE_L := 0.34
const WALL := RuinBuilder.WALL_THICK

# roof colours: vertex alpha tells the roof shader what a piece is
const TILE := 1.0
const STRAW := 0.5
const WOOD := 0.0


static func storeys(height: float) -> int:
	return clampi(int(round(height / STOREY)), 1, MAX_STOREYS)


## How far each part has gone at `age` (the ruins' dial): the roof's
## covering, its rafters, and the walls.
static func wear(age: float) -> Vector3:
	var walls := clampf((age - 0.5) / 0.5, 0.0, 1.0)
	# rafters go before the walls under them
	return Vector3(smoothstep(0.15, 0.7, age), maxf(smoothstep(0.45, 0.8, age), minf(walls * 2.0, 1.0)), walls)


## [stone mesh, roof mesh] for house `r` at `age`.
static func build(data, r: Dictionary, age: float) -> Array:
	var w := wear(age)
	var st := Stones.new()
	var roof := Stones.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(r.seed)
	var paths := footprint(r)
	# the walls all end at one level: the lowest ground under them plus the
	# height, so the roof sits level on a slope
	var ground_min := INF
	for path in paths:
		for p in path:
			ground_min = minf(ground_min, data.sample_height(p.x, p.y))
	var top := ground_min - 0.12 + float(r.height)
	var n := storeys(float(r.height))
	var sh := float(r.height) / n
	for k in paths.size():
		var path: PackedVector2Array = paths[k]
		var side_min := INF
		for p in path:
			side_min = minf(side_min, data.sample_height(p.x, p.y))
		var height := top - (side_min - 0.12)
		var holes := _holes(path, k, r.shape == "round", n, sh, height)
		# no stone above the eaves, where the roof starts
		RuinBuilder.wall(data, path, int(r.seed) + 31 * (k + 1), height, w.z, [], w.z <= 0.0, holes, top - 0.02, st)
		_bands(st, rng, path, r.shape == "round", ground_min - 0.12, n, sh, w.z)
	if r.shape == "round":
		_cone(st, roof, rng, r, top, w)
	else:
		_gable_roof(st, roof, rng, r, top, w)
	return [RuinBuilder.finish(st), RuinBuilder.finish(roof)]


## The wall lines: four sides, or a ring (closed, the first point again at
## the end), as world points.
static func footprint(r: Dictionary) -> Array:
	var c := Vector2(r.at[0], r.at[1])
	var rot := float(r.rot)
	if r.shape == "round":
		var rad := float(r.size[0]) * 0.5
		var ring := PackedVector2Array()
		var count := maxi(16, int(TAU * rad / 0.35))
		for k in count + 1:
			# starting at the front (+z before turning), where the door is
			var a := TAU * k / count + PI * 0.5
			ring.append(c + Vector2(cos(a), sin(a)).rotated(rot) * rad)
		return [ring]
	var hw := float(r.size[0]) * 0.5
	var hd := float(r.size[1]) * 0.5
	var corners := [Vector2(-hw, hd), Vector2(hw, hd), Vector2(hw, -hd), Vector2(-hw, -hd)]
	var out := []
	for k in 4:
		out.append(PackedVector2Array([c + (corners[k] as Vector2).rotated(rot), c + (corners[(k + 1) % 4] as Vector2).rotated(rot)]))
	return out


## The door and windows of one wall line, shaped for RuinBuilder.wall: a
## door in the middle of the front, and windows spread along every storey.
static func _holes(path: PackedVector2Array, side: int, round: bool, n: int, sh: float, height: float) -> Array:
	var out := []
	var length := RuinBuilder.path_length(path)
	var door_at := 0.0 if round else length * 0.5
	if side == 0:
		var d := RuinBuilder.hole_shape("door", door_at if not round else 0.6, minf(sh, height), 1.0)
		out.append(d)
	for s in n:
		var bottom := s * sh + 0.85
		if bottom + 0.9 > height:
			break
		var spots := []
		if round:
			var count := maxi(2, int(length / 2.6))
			for k in count:
				spots.append(length * (k + 0.5) / count)
		else:
			var count := int((length - 1.2) / 2.0)
			for k in count:
				spots.append(0.6 + (length - 1.2) * (k + 0.5) / count)
		for at: float in spots:
			# not over the door
			if s == 0 and side == 0 and absf(at - (0.6 if round else door_at)) < 1.1:
				continue
			if round and side == 0 and s == 0 and at > length - 1.1:
				continue
			out.append({"s": at, "hw": RuinBuilder.WINDOW_HALF, "bottom": bottom, "spring": bottom + 0.45, "sill": true})
	return out


## A band of stone round the house where one storey meets the next.
static func _bands(st: Stones, rng: RandomNumberGenerator, path: PackedVector2Array, round: bool, foot: float, n: int, sh: float, gone: float) -> void:
	var length := RuinBuilder.path_length(path)
	for s in range(1, n):
		var y := foot + s * sh
		var count := maxi(1, int(length / 0.5))
		for k in count:
			var at: Array = RuinBuilder._along(path, length * (k + 0.5) / count)
			var p: Vector2 = at[0]
			var dir: Vector2 = at[1]
			var outward := Vector2(dir.y, -dir.x)
			if round:
				var centre := Vector2.ZERO
				for q in path:
					centre += q
				centre /= path.size()
				outward = (p - centre).normalized()
			# a band falls as the walls do, more of it higher up
			if rng.randf() < gone * (0.4 + 0.6 * float(s) / n):
				continue
			var q := p + outward * (WALL * 0.5 + 0.03)
			var basis := Basis(Vector3.UP, atan2(-dir.y, dir.x))
			RuinBuilder.block(st, Vector3(q.x, y, q.y), basis, Vector3(length / count - 0.02, 0.15, 0.2), RuinBuilder._stone_tint(rng))


## A roof's covering piece by piece: whether the piece at `p` is gone,
## in patches that grow with `gone`.
static func _missing(noise: FastNoiseLite, p: Vector3, gone: float, rng: RandomNumberGenerator) -> bool:
	if gone <= 0.0:
		return false
	var v := noise.get_noise_3d(p.x * 1.6, p.y * 1.6, p.z * 1.6) * 0.5 + 0.5
	return v + rng.randf() * 0.15 < gone * 1.15


static func _tile_tint(rng: RandomNumberGenerator, thatch: bool) -> Color:
	if thatch:
		var c := Color(0.86, 0.68, 0.34).lerp(Color(0.72, 0.54, 0.26), rng.randf())
		return Color(c.lightened(rng.randf_range(-0.05, 0.08)), STRAW)
	var t := Color(0.74, 0.36, 0.22).lerp(Color(0.62, 0.3, 0.2), rng.randf())
	return Color(t.lightened(rng.randf_range(-0.06, 0.06)), TILE)


static func _wood(rng: RandomNumberGenerator) -> Color:
	return Color(Color(0.36, 0.25, 0.16).lightened(rng.randf_range(-0.05, 0.05)), WOOD)


## A gable roof along the longer side, its ends closed by stone gables.
static func _gable_roof(st: Stones, roof: Stones, rng: RandomNumberGenerator, r: Dictionary, top: float, w: Vector3) -> void:
	var thatch: bool = r.roof == "thatch"
	var c := Vector2(r.at[0], r.at[1])
	var along := float(r.size[0])
	var across := float(r.size[1])
	var rot := float(r.rot)
	if across > along:
		var t := along
		along = across
		across = t
		rot += PI * 0.5
	var ax := Vector3(cos(rot), 0.0, sin(rot))         # along the ridge (as footprint turns its corners)
	var ay := Vector3(-sin(rot), 0.0, cos(rot))        # across it
	var pitch := deg_to_rad(48.0 if thatch else 38.0)
	var half := across * 0.5
	var rise := half * tan(pitch)
	var base := Vector3(c.x, top, c.y)
	var noise := FastNoiseLite.new()
	noise.seed = int(r.seed) + 7
	noise.frequency = 0.5

	# the gables: stone courses closing the triangle at each end, falling
	# with the walls
	for end: float in [-1.0, 1.0]:
		var face := base + ax * end * (along * 0.5)
		var basis := _right(Basis(ay, Vector3.UP, ax))
		var rows := int(rise / 0.25)
		for k in rows:
			var y := 0.13 + k * 0.25
			if w.z > 0.0 and rng.randf() < w.z * (0.3 + float(k) / rows):
				break
			# the row's outer stones stay under the roof's slope: their top
			# corner meets it at most
			var span := ((rise - (y + 0.14)) / tan(pitch) - 0.04) * 2.0
			if span < 0.3:
				break
			var count := maxi(1, int(span / 0.55))
			for i in count:
				var off := -span * 0.5 + span * (i + 0.5) / count
				RuinBuilder.block(st, face + ay * off + Vector3(0.0, y, 0.0), basis, Vector3(span / count - 0.02, 0.23, WALL), RuinBuilder._stone_tint(rng))

	# rafters both sides, and a ridge beam
	if w.y < 1.0:
		var count := int(along / 0.6) + 1
		for i in count:
			var x := -along * 0.5 + along * i / maxi(count - 1, 1)
			for side: float in [-1.0, 1.0]:
				if rng.randf() < w.y:
					continue
				var lo := base + ax * x + ay * side * (half + OVERHANG) + Vector3(0.0, -OVERHANG * tan(pitch), 0.0)
				var hi := base + ax * x + Vector3(0.0, rise, 0.0)
				_beam(roof, lo, hi, ax, Vector2(0.12, 0.14), _wood(rng))
		if rng.randf() > w.y:
			_beam(roof, base + Vector3(0.0, rise, 0.0) - ax * (along * 0.5 + 0.1), base + Vector3(0.0, rise, 0.0) + ax * (along * 0.5 + 0.1), ay, Vector2(0.16, 0.16), _wood(rng))

	# the covering: rows from the eave up, overlapping
	var slope_len := (half + OVERHANG) / cos(pitch)
	if thatch:
		var tiers := clampi(int(round(slope_len / 0.85)), 2, 4)
		var width := along + OVERHANG * 2.0
		var count := maxi(2, int(round(width / 1.35)))
		for side: float in [-1.0, 1.0]:
			var down := (ay * side * cos(pitch) + Vector3(0.0, -sin(pitch), 0.0)).normalized()
			var normal := (ay * side * sin(pitch) + Vector3(0.0, cos(pitch), 0.0)).normalized()
			var ridge := base + Vector3(0.0, rise, 0.0)
			_thatch_tiers(roof, rng, noise, w.x, ridge, ax, down, normal, width, slope_len, tiers, count)
		# a pole along the ridge holds the top down
		var pole_y := base + Vector3(0.0, rise + 0.34, 0.0)
		if rng.randf() > w.y:
			_beam(roof, pole_y - ax * (along * 0.5 + OVERHANG + 0.15), pole_y + ax * (along * 0.5 + OVERHANG + 0.15), ay, Vector2(0.12, 0.12), _wood(rng))
		return
	var piece_l := 0.62 if thatch else TILE_L
	var piece_w := 0.8 if thatch else TILE_W
	var thick := 0.22 if thatch else 0.035
	var step := piece_l * (0.45 if thatch else 0.72)
	var rows := int(ceil(slope_len / step))
	var cols := int(ceil((along + OVERHANG * 2.0) / piece_w))
	for side: float in [-1.0, 1.0]:
		var down := (ay * side * cos(pitch) + Vector3(0.0, -sin(pitch), 0.0)).normalized()
		var normal := (ay * side * sin(pitch) + Vector3(0.0, cos(pitch), 0.0)).normalized()
		var ridge := base + Vector3(0.0, rise, 0.0)
		for row in rows:
			var d := slope_len - row * step - piece_l * 0.5
			if d < -piece_l * 0.3:
				continue
			for col in cols:
				var x := -(along * 0.5 + OVERHANG) + piece_w * (col + 0.5) + (piece_w * 0.5 if row % 2 == 1 and not thatch else 0.0)
				if absf(x) > along * 0.5 + OVERHANG:
					continue
				var p := ridge + ax * x + down * d + normal * (thick * 0.5 + 0.08 + (0.02 * (row % 2) if not thatch else 0.0))
				if _missing(noise, p, w.x, rng):
					continue
				# each piece tipped a little more than the slope, so its lower
				# end stands proud of the one below
				var tip := Basis(ax, deg_to_rad(4.0 if not thatch else 2.0))
				var basis := tip * _right(Basis(ax, normal, down))
				if thatch:
					# bundles of straw: of uneven width and lie, softly rounded,
					# the eave course thickest
					var eave := 1.0 + 0.6 * float(row == 0)
					var wide := piece_w * rng.randf_range(0.85, 1.3)
					var along_jit := rng.randf_range(-0.06, 0.06)
					RuinBuilder.block(roof, p + ax * rng.randf_range(-0.1, 0.1) + down * along_jit + normal * thick * (eave - 1.0) * 0.5, basis, Vector3(wide, thick * eave * rng.randf_range(0.85, 1.15), piece_l), _tile_tint(rng, true), 0.1)
					continue
				var jit := rng.randf_range(-0.02, 0.02)
				RuinBuilder.block(roof, p + ax * jit, basis, Vector3(piece_w - 0.015, thick, piece_l), _tile_tint(rng, thatch), 0.012)
	# the ridge: a row of capping tiles, or a thick roll of straw
	var ridge_c := base + Vector3(0.0, rise + (0.1 if not thatch else 0.16), 0.0)
	var caps := int(ceil((along + OVERHANG * 2.0) / 0.3))
	for i in caps:
		var x := -(along * 0.5 + OVERHANG) + 0.3 * (i + 0.5)
		var p := ridge_c + ax * x
		if _missing(noise, p, w.x * 1.1, rng):
			continue
		var c2 := _tile_tint(rng, thatch)
		if not thatch:
			c2 = Color(c2.darkened(0.12), TILE)
		RuinBuilder.block(roof, p, _right(Basis(ax, Vector3.UP, ay)), Vector3(0.31, 0.16 if not thatch else 0.3, 0.26 if not thatch else 0.5), c2, 0.05 if not thatch else 0.12)


## A round house's cone: rafters from the eave to the top, and rings of
## tiles or straw from the eave up.
static func _cone(st: Stones, roof: Stones, rng: RandomNumberGenerator, r: Dictionary, top: float, w: Vector3) -> void:
	var thatch: bool = r.roof == "thatch"
	var c := Vector3(r.at[0], top, r.at[1])
	var rad := float(r.size[0]) * 0.5 + OVERHANG
	var pitch := deg_to_rad(52.0 if thatch else 44.0)
	var rise := rad * tan(pitch)
	var apex := c + Vector3(0.0, rise - OVERHANG * tan(pitch), 0.0)
	var noise := FastNoiseLite.new()
	noise.seed = int(r.seed) + 7
	noise.frequency = 0.5
	var eave_y := -OVERHANG * tan(pitch)
	if w.y < 1.0:
		var count := 12
		for i in count:
			if rng.randf() < w.y:
				continue
			var a := TAU * i / count
			var out := Vector3(cos(a), 0.0, sin(a))
			_beam(roof, c + out * rad + Vector3(0.0, eave_y, 0.0), apex, out.cross(Vector3.UP), Vector2(0.12, 0.14), _wood(rng))
	var slope_len := rad / cos(pitch)
	if thatch:
		var tiers := clampi(int(round(slope_len / 0.85)), 2, 4)
		var tier_l := slope_len / tiers * 1.35
		for t in tiers:
			# rings of bundles from the eave up, each tier sitting on the one below
			var d_top := slope_len - tier_l - (tiers - 1 - t) * (slope_len - tier_l) / maxf(tiers - 1, 1)
			d_top = maxf(d_top, 0.0)
			var ring_r := (d_top + tier_l * 0.5) * cos(pitch)
			var count := maxi(4, int(round(TAU * ring_r / 1.2)))
			for i in count:
				var a := TAU * (i + 0.5 * (t % 2)) / count
				var out := Vector3(cos(a), 0.0, sin(a))
				var down := (out * cos(pitch) + Vector3(0.0, -sin(pitch), 0.0)).normalized()
				var normal := (out * sin(pitch) + Vector3(0.0, cos(pitch), 0.0)).normalized()
				var tangent := normal.cross(down).normalized()
				var top_c := apex + down * d_top
				var bw := TAU * (d_top + tier_l * 0.6) * cos(pitch) / count + 0.25
				_bundle(roof, rng, noise, w.x, top_c, tangent, down, normal, bw, tier_l, 0.1 + (tiers - 1 - t) * 0.0 + 0.12 * (tiers - 1 - t) * 0.0 + 0.06 * t)
		# a knot of straw on the top, and the pole's end through it
		if rng.randf() > w.x:
			RuinBuilder.block(roof, apex + Vector3(0.0, 0.18, 0.0), Basis.IDENTITY, Vector3(0.5, 0.42, 0.5), _tile_tint(rng, true), 0.2)
			_beam(roof, apex + Vector3(0.0, 0.2, 0.0), apex + Vector3(0.0, 0.7, 0.0), Vector3.RIGHT, Vector2(0.09, 0.09), _wood(rng))
		return
	var piece_l := 0.62 if thatch else TILE_L
	var thick := 0.22 if thatch else 0.035
	var step := piece_l * (0.45 if thatch else 0.72)
	var rows := int(ceil(slope_len / step))
	for row in rows:
		var d := slope_len - row * step - piece_l * 0.5   # from the apex down the slope
		if d < piece_l * 0.4:
			continue
		var ring_r := d * cos(pitch)
		var piece_w := 0.8 if thatch else TILE_W
		var count := maxi(6, int(ceil(TAU * ring_r / piece_w)))
		for i in count:
			var a := TAU * (i + (0.5 if row % 2 == 1 else 0.0)) / count
			var out := Vector3(cos(a), 0.0, sin(a))
			var down := (out * cos(pitch) + Vector3(0.0, -sin(pitch), 0.0)).normalized()
			var normal := (out * sin(pitch) + Vector3(0.0, cos(pitch), 0.0)).normalized()
			var tangent := normal.cross(down).normalized()
			var p := apex + down * d + normal * (thick * 0.5 + 0.08)
			if _missing(noise, p, w.x, rng):
				continue
			var basis := Basis(tangent, deg_to_rad(4.0 if not thatch else 2.0)) * _right(Basis(tangent, normal, down))
			var eave := 1.0 + 0.6 * float(row == 0)
			var size := Vector3(TAU * ring_r / count + (0.12 if thatch else 0.03), thick * eave, piece_l)
			if thatch:
				size.x *= rng.randf_range(0.9, 1.25)
			RuinBuilder.block(roof, p + normal * thick * (eave - 1.0) * 0.5, basis, size, _tile_tint(rng, thatch), 0.012 if not thatch else 0.1)
	# a cap on the very top
	if rng.randf() > w.x:
		RuinBuilder.block(roof, apex + Vector3(0.0, 0.12, 0.0), Basis.IDENTITY, Vector3(0.32, 0.32 if thatch else 0.22, 0.32), _tile_tint(rng, thatch), 0.1)


## A gable slope's thatch: `tiers` layers from the ridge down to the eave,
## each a row of `count` thick bundles, every layer lying over the top of
## the one below it with its fringe hanging over it.
static func _thatch_tiers(roof: Stones, rng: RandomNumberGenerator, noise: FastNoiseLite, gone: float, ridge: Vector3,
		across: Vector3, down: Vector3, normal: Vector3, width: float, slope_len: float, tiers: int, count: int) -> void:
	var tier_l := slope_len / tiers * 1.35
	for t in tiers:
		# t 0 is the eave's layer; the higher ones lie further out, over it
		var d_top := (slope_len - tier_l) * (1.0 - float(t) / maxf(tiers - 1, 1))
		var lift := 0.1 + 0.07 * t
		var bw := width / count
		for i in count:
			var x := -width * 0.5 + bw * (i + 0.5)
			_bundle(roof, rng, noise, gone, ridge + across * x + down * d_top, across, down, normal, bw + 0.22, tier_l, lift)


## One bundle of straw: a thick, soft, bulging pad from `top` down the slope,
## `w` wide and `l` long, `lift` out from the rafters, and along its lower
## edge a fringe of stalks hanging over whatever is below.
static func _bundle(roof: Stones, rng: RandomNumberGenerator, noise: FastNoiseLite, gone: float, top: Vector3,
		across: Vector3, down: Vector3, normal: Vector3, w: float, l: float, lift: float) -> void:
	var mid := top + down * (l * 0.5) + normal * (lift + 0.16)
	if _missing(noise, mid, gone, rng):
		return
	var basis := _right(Basis(across, normal, down))
	var thick := 0.36 * rng.randf_range(0.9, 1.15)
	RuinBuilder.block(roof, mid + across * rng.randf_range(-0.05, 0.05), basis, Vector3(w * rng.randf_range(0.97, 1.06), thick, l), _tile_tint(rng, true), 0.14)
	# the swell in its middle, a little lighter where the light catches it
	RuinBuilder.block(roof, mid + normal * (thick * 0.22) - down * (l * 0.08), basis, Vector3(w * 0.7, thick * 0.7, l * 0.62), Color(_tile_tint(rng, true).lightened(0.06), STRAW), 0.16)
	# loose stalks over its lower part, lying down the slope, so the pad
	# reads as straw and not as a cushion
	var loose := int(w * l * 40.0)
	for k in loose:
		var u := rng.randf_range(-0.48, 0.48) * w
		var v := rng.randf_range(0.35, 0.98) * l
		var len0 := rng.randf_range(0.14, 0.3)
		var at0 := top + across * u + down * v + normal * (lift + 0.16 + thick * 0.5 + 0.01) + down * (len0 * 0.3)
		var b0 := _right(Basis(across, normal, down)) * Basis(normal, rng.randf_range(-0.2, 0.2))
		RuinBuilder.block(roof, at0, b0, Vector3(0.035, 0.02, len0), _tile_tint(rng, true), 0.008)
	# the fringe: two rows of stalks of uneven length hanging from the lower
	# edge, the outer row longer
	var edge := top + down * l + normal * (lift + 0.1)
	var hang := (down * 0.5 + Vector3.DOWN * 0.5).normalized()
	var side := hang.cross(across).normalized()
	var strands := int(w / 0.035)
	for row in 2:
		for k in strands:
			var x := -w * 0.5 + w * (k + rng.randf()) / strands
			var len := rng.randf_range(0.14, 0.42) * (0.75 + 0.35 * row) * (1.0 - 0.6 * pow(absf(x) / (w * 0.5), 4.0))
			var at := edge + across * x + normal * (rng.randf_range(-0.1, 0.06) + 0.1 * row) + hang * (len * 0.5 - 0.05)
			var b := _right(Basis(across, side, hang)) * Basis(Vector3.FORWARD, rng.randf_range(-0.2, 0.2))
			var c := _tile_tint(rng, true)
			if row == 0:
				c = Color(c.darkened(0.15), STRAW)
			RuinBuilder.block(roof, at, b, Vector3(0.04, 0.022, len), c, 0.008)


## A basis that does not mirror: a mirrored one turns a block's faces
## inside out, and the back of the roof showed hollow pieces.
static func _right(b: Basis) -> Basis:
	if b.determinant() < 0.0:
		b.x = -b.x
	return b


## A square timber from a to b, its width side along `side`.
static func _beam(st: Stones, a: Vector3, b: Vector3, side: Vector3, size: Vector2, c: Color) -> void:
	var along := (b - a).normalized()
	var x := side.normalized()
	x = (x - along * x.dot(along)).normalized()
	var y := along.cross(x).normalized()
	RuinBuilder.block(st, (a + b) * 0.5, _right(Basis(x, y, along)), Vector3(size.x, size.y, a.distance_to(b)), c, 0.02)


## The highest point of a house's roof as built, for picking and for what
## stands on it.
static func ridge_height(data, r: Dictionary) -> float:
	var ground_min := INF
	for path in footprint(r):
		for p in path:
			ground_min = minf(ground_min, data.sample_height(p.x, p.y))
	var top := ground_min - 0.12 + float(r.height)
	var thatch: bool = r.roof == "thatch"
	if r.shape == "round":
		var rad := float(r.size[0]) * 0.5
		return top + rad * tan(deg_to_rad(52.0 if thatch else 44.0))
	var across := minf(float(r.size[0]), float(r.size[1]))
	return top + across * 0.5 * tan(deg_to_rad(48.0 if thatch else 38.0))
