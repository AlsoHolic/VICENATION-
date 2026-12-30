class_name ArchKit
extends RefCounted

## Reusable modular architectural geometry kit for VICE NATION (Solara Bay).
## Generates recessed framed windows with optional interior parallax backing,
## glazed storefronts, entrance doors & canopies, drainage pipes, and exterior sconces.

static func add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var x0 := center.x - hx
	var x1 := center.x + hx
	var y0 := center.y - hy
	var y1 := center.y + hy
	var z0 := center.z - hz
	var z1 := center.z + hz
	_emit_quad(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK)
	_emit_quad(st, Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3.FORWARD)
	_emit_quad(st, Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3.RIGHT)
	_emit_quad(st, Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT)
	_emit_quad(st, Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.UP)
	_emit_quad(st, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN)


static func add_cyl(st: SurfaceTool, center: Vector3, r_top: float, r_bot: float, height: float, segs: int = 8) -> void:
	var y0 := center.y - height * 0.5
	var y1 := center.y + height * 0.5
	var c_bot := Vector3(center.x, y0, center.z)
	var c_top := Vector3(center.x, y1, center.z)
	for i in range(segs):
		var a0 := float(i) / float(segs) * TAU
		var a1 := float(i + 1) / float(segs) * TAU
		var cs0 := cos(a0)
		var sn0 := sin(a0)
		var cs1 := cos(a1)
		var sn1 := sin(a1)
		var b0 := Vector3(center.x + cs0 * r_bot, y0, center.z + sn0 * r_bot)
		var b1 := Vector3(center.x + cs1 * r_bot, y0, center.z + sn1 * r_bot)
		var t1 := Vector3(center.x + cs1 * r_top, y1, center.z + sn1 * r_top)
		var t0 := Vector3(center.x + cs0 * r_top, y1, center.z + sn0 * r_top)
		var side_n := Vector3((cs0 + cs1) * 0.5, 0.0, (sn0 + sn1) * 0.5).normalized()
		_emit_auto_quad(st, b1, b0, t0, t1, side_n)
		_emit_auto_tri(st, c_top, t0, t1, Vector3.UP)
		_emit_auto_tri(st, c_bot, b1, b0, Vector3.DOWN)


static func add_entrance_door(
	st_trim: SurfaceTool,
	st_metal: SurfaceTool,
	st_glass: SurfaceTool,
	face_pos: Vector3,
	width: float = 2.4,
	height: float = 2.8,
	out_z: float = 1.0
) -> void:
	var z_f := face_pos.z + out_z * 0.14
	# Door frame & canopy
	add_box(st_trim, Vector3(face_pos.x, face_pos.y + height + 0.12, z_f), Vector3(width + 0.44, 0.24, 0.34))
	add_box(st_trim, Vector3(face_pos.x - width * 0.5 - 0.11, face_pos.y + height * 0.5, z_f), Vector3(0.22, height, 0.30))
	add_box(st_trim, Vector3(face_pos.x + width * 0.5 + 0.11, face_pos.y + height * 0.5, z_f), Vector3(0.22, height, 0.30))
	# Twin glazed doors + center mullion + push bars
	add_box(st_glass, Vector3(face_pos.x, face_pos.y + height * 0.5, face_pos.z + out_z * 0.06), Vector3(width, height, 0.08))
	add_box(st_metal, Vector3(face_pos.x, face_pos.y + height * 0.5, face_pos.z + out_z * 0.11), Vector3(0.09, height, 0.10))
	add_box(st_metal, Vector3(face_pos.x, face_pos.y + 1.02, face_pos.z + out_z * 0.16), Vector3(width * 0.72, 0.08, 0.08))
	# Entrance canopy overhang + support rods
	var canopy_z := face_pos.z + out_z * 1.15
	add_box(st_metal, Vector3(face_pos.x, face_pos.y + height + 0.48, canopy_z), Vector3(width + 1.8, 0.18, 2.2))
	add_box(st_trim, Vector3(face_pos.x, face_pos.y + height + 0.59, canopy_z), Vector3(width + 1.9, 0.08, 2.3))
	for sx in [-1.0, 1.0]:
		add_box(st_metal, Vector3(face_pos.x + sx * (width * 0.5 + 0.6), face_pos.y + height + 0.92, face_pos.z + out_z * 0.8), Vector3(0.06, 0.82, 0.06))


static func add_drain_pipe(st_metal: SurfaceTool, corner_pos: Vector3, height: float) -> void:
	add_cyl(st_metal, Vector3(corner_pos.x, corner_pos.y + height * 0.5, corner_pos.z), 0.075, 0.075, height, 6)
	# Mounting brackets every 3.5m
	var by := 1.2
	while by < height - 0.5:
		add_box(st_metal, Vector3(corner_pos.x, corner_pos.y + by, corner_pos.z), Vector3(0.24, 0.09, 0.24))
		by += 3.5


static func add_wall_sconce(st_metal: SurfaceTool, st_glow: SurfaceTool, pos: Vector3, out_z: float = 1.0) -> void:
	add_box(st_metal, Vector3(pos.x, pos.y, pos.z + out_z * 0.08), Vector3(0.20, 0.34, 0.14))
	add_box(st_glow, Vector3(pos.x, pos.y - 0.03, pos.z + out_z * 0.16), Vector3(0.14, 0.22, 0.09))


static func add_storefront_bay_z(
	st_trim: SurfaceTool,
	st_metal: SurfaceTool,
	st_glass: SurfaceTool,
	center: Vector3,
	width: float,
	height: float,
	out_z: float = 1.0
) -> void:
	var kick_h := 0.55
	add_box(st_trim, Vector3(center.x, center.y - height * 0.5 + kick_h * 0.5, center.z + out_z * 0.12), Vector3(width + 0.3, kick_h, 0.26))
	add_box(st_trim, Vector3(center.x, center.y + height * 0.5, center.z + out_z * 0.16), Vector3(width + 0.36, 0.22, 0.34))
	add_box(st_glass, Vector3(center.x, center.y + kick_h * 0.5, center.z + out_z * 0.05), Vector3(width, height - kick_h, 0.08))
	var mullions := maxi(2, int(width / 2.2))
	for i in range(mullions + 1):
		var mx := center.x - width * 0.5 + width * (float(i) / float(mullions))
		add_box(st_metal, Vector3(mx, center.y + kick_h * 0.5, center.z + out_z * 0.10), Vector3(0.09, height - kick_h, 0.14))


static func add_ac_unit(st_metal: SurfaceTool, pos: Vector3) -> void:
	add_box(st_metal, pos, Vector3(0.95, 0.68, 0.52))
	add_cyl(st_metal, pos + Vector3(-0.18, 0.0, 0.27), 0.20, 0.20, 0.06, 8)


static func _emit_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	_emit_tri_exact(st, p0, p1, p2, n, Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0))
	_emit_tri_exact(st, p0, p2, p3, n, Vector2(0.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0))


static func _emit_auto_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, hint_n: Vector3) -> void:
	var n := (p2 - p0).cross(p1 - p0)
	if n.length_squared() < 1e-6:
		n = hint_n
	n = n.normalized()
	if n.dot(hint_n) < 0.0:
		n = -n
	_emit_quad(st, p0, p1, p2, p3, n)


static func _emit_auto_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, hint_n: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-6:
		return
	n = n.normalized()
	if n.dot(hint_n) < 0.0:
		n = -n
	_emit_tri_exact(st, a, b, c, n, Vector2.ZERO, Vector2.RIGHT, Vector2.UP)


static func _emit_tri_exact(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	st.set_normal(n)
	if (c - a).cross(b - a).dot(n) >= 0.0:
		st.set_uv(ua)
		st.add_vertex(a)
		st.set_uv(ub)
		st.add_vertex(b)
		st.set_uv(uc)
		st.add_vertex(c)
	else:
		st.set_uv(ua)
		st.add_vertex(a)
		st.set_uv(uc)
		st.add_vertex(c)
		st.set_uv(ub)
		st.add_vertex(b)
