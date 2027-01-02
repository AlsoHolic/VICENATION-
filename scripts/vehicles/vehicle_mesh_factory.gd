class_name VehicleMeshFactory
extends RefCounted

## Procedural multi-part 3D vehicle & watercraft visual factory for VICE NATION.
## Builds sculpted bodywork, cabins with visible interior seats & steering wheel,
## tinted windshields, wheel arches, rubber tires + 5-spoke alloy rims, headlights,
## brake lights, police lightbars, engine smoke, and V-hull speedboats with wakes.
## Local orientation: -Z = forward, +Z = rear, -X = left, +X = right, Y = 0 ground.

static var _shared_mats: Dictionary = {}
static var _shared_meshes: Dictionary = {}


static func build_vehicle_visual(class_id: String, color: Color) -> Dictionary:
	var cid := class_id.to_lower().strip_edges()
	if not CityData.VEHICLE_SPECS.has(cid):
		cid = "sedan"

	var root := Node3D.new()
	root.name = "Visual_%s" % cid

	var chassis := Node3D.new()
	chassis.name = "Chassis"
	root.add_child(chassis)

	var body_color := color
	if cid == "taxi" and (color.a <= 0.01 or color == Color.WHITE):
		body_color = Color("#eab024")
	elif cid == "police" and (color.a <= 0.01 or color == Color.WHITE):
		body_color = Color("#16253b")
	elif cid == "swat_suv" and (color.a <= 0.01 or color == Color.WHITE):
		body_color = Color("#1f262e")
	elif cid == "boat" and (color.a <= 0.01 or color == Color.WHITE):
		body_color = Color("#d96b52")
	elif color.a <= 0.01:
		body_color = Color("#d96b52")

	var body_mat := _make_body_material(body_color, cid == "swat_suv")
	var headlight_mat := _make_emissive_lens_mat(Color("#f4f6fa"), Color("#fff7dc"), 0.0, false)
	var brakelight_mat := _make_emissive_lens_mat(Color("#7a1418"), Color("#ff2424"), 0.35, true)
	var siren_l_mat := _make_emissive_lens_mat(Color("#8c161c"), Color("#ff2934"), 0.0, false)
	var siren_r_mat := _make_emissive_lens_mat(Color("#16398c"), Color("#2988ff"), 0.0, false)
	var ind_l_mat := _make_emissive_lens_mat(Color("#9e6b16"), Color("#ffaa22"), 0.0, false)
	var ind_r_mat := _make_emissive_lens_mat(Color("#9e6b16"), Color("#ffaa22"), 0.0, false)

	var out := {
		"root": root,
		"chassis": chassis,
		"chassis_pivot": chassis,
		"body_mat": body_mat,
		"headlight_mat": headlight_mat,
		"brakelight_mat": brakelight_mat,
		"siren_l_mat": siren_l_mat,
		"siren_r_mat": siren_r_mat,
		"ind_l_mat": ind_l_mat,
		"ind_r_mat": ind_r_mat,
		"fl": null,
		"fr": null,
		"rl": null,
		"rr": null,
		"wheel_fl": null,
		"wheel_fr": null,
		"wheel_rl": null,
		"wheel_rr": null,
		"wheel_spins": {},
		"wheel_base_ys": {},
		"wheel_radius": 0.34,
		"front_fork": null,
		"handlebars": null,
		"propeller": null,
		"headlights": [],
		"headlight_spots": [],
		"brakelights": [],
		"siren_l": null,
		"siren_r": null,
		"smoke_particles": null,
		"wake_particles": null,
		"seat_pos": Vector3(-0.36, 0.56, 0.0),
		"exit_offset": Vector3(-1.45, 0.0, 0.0),
		"wheelbase": 2.72,
		"track_width": 1.72,
	}

	match cid:
		"sports":
			_build_sports(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"truck":
			_build_truck(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"suv":
			_build_civilian_suv(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"van":
			_build_van(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"delivery":
			_build_delivery(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"bus":
			_build_bus(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"swat_suv":
			_build_swat_suv(root, chassis, body_mat, headlight_mat, brakelight_mat, siren_l_mat, siren_r_mat, out)
		"bike":
			_build_bike(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"boat":
			_build_boat(root, chassis, body_mat, headlight_mat, brakelight_mat, out)
		"taxi":
			_build_sedan_family(root, chassis, body_mat, headlight_mat, brakelight_mat, siren_l_mat, siren_r_mat, "taxi", out)
		"police":
			_build_sedan_family(root, chassis, body_mat, headlight_mat, brakelight_mat, siren_l_mat, siren_r_mat, "police", out)
		_:
			_build_sedan_family(root, chassis, body_mat, headlight_mat, brakelight_mat, siren_l_mat, siren_r_mat, "sedan", out)

	# Engine smoke emitter (placed cleanly over hood / engine bay / outboard)
	var smoke_pos := Vector3(0.0, 0.92, -1.55)
	if cid == "bike":
		smoke_pos = Vector3(0.0, 0.56, -0.05)
	elif cid == "boat":
		smoke_pos = Vector3(0.0, 0.55, 2.72)
	elif cid == "truck" or cid == "swat_suv":
		smoke_pos = Vector3(0.0, 1.18, -1.75)

	var smoke := _build_smoke_particles(smoke_pos)
	chassis.add_child(smoke)
	out["smoke_particles"] = smoke

	_batch_static_chassis_meshes(chassis, body_mat, out)

	return out


static func _build_sedan_family(
	root: Node3D,
	chassis: Node3D,
	body_mat: StandardMaterial3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	siren_l_mat: StandardMaterial3D,
	siren_r_mat: StandardMaterial3D,
	variant: String,
	out: Dictionary
) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var chrome_mat := _get_shared_mat("chrome")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")

	var is_police := variant == "police"
	var is_taxi := variant == "taxi"

	var door_mat := body_mat
	var roof_mat := body_mat
	if is_police:
		var white_paint := _make_body_material(Color("#f0efe8"), false)
		door_mat = white_paint
		roof_mat = white_paint

	# Wheels
	var wr := 0.34
	var ww := 0.24
	var w_x := 0.86
	var w_fz := -1.36
	var w_rz := 1.36
	_attach_car_wheels(root, wr, ww, w_x, w_fz, w_rz, false, out)
	out["wheelbase"] = absf(w_rz - w_fz)
	out["track_width"] = w_x * 2.0
	out["seat_pos"] = Vector3(-0.36, 0.56, 0.02)
	out["exit_offset"] = Vector3(-1.42, 0.0, 0.0)

	# Wheel well liners & arch flares
	for wz in [w_fz, w_rz]:
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.30, 0.48, 0.82), dark_mat, Vector3(sx * 0.78, 0.44, wz))
			_build_wheel_arch(chassis, wr + 0.07, 0.14, sx * 0.88, 0.34, wz, trim_mat)

	# Sculpted lower nose & hood (-Z)
	var nose_profile := PackedVector2Array([
		Vector2(-2.18, 0.28),
		Vector2(-2.22, 0.56),
		Vector2(-2.06, 0.74),
		Vector2(-0.76, 0.88),
		Vector2(-0.76, 0.28),
	])
	_add_extruded_profile(chassis, nose_profile, 1.76, body_mat, "FrontClip")

	# Lower rocker sills & floorpan
	_add_box(chassis, Vector3(1.78, 0.16, 4.30), dark_mat, Vector3(0.0, 0.26, 0.0), Vector3.ZERO, "ChassisFloor")
	_add_box(chassis, Vector3(1.86, 0.14, 1.85), trim_mat, Vector3(0.0, 0.29, 0.0), Vector3.ZERO, "SideSkirts")

	# Front & rear bumpers
	_add_box(chassis, Vector3(1.84, 0.22, 0.18), trim_mat, Vector3(0.0, 0.36, -2.20), Vector3.ZERO, "FrontBumper")
	_add_box(chassis, Vector3(1.84, 0.22, 0.18), trim_mat, Vector3(0.0, 0.36, 2.18), Vector3.ZERO, "RearBumper")
	_add_box(chassis, Vector3(0.92, 0.18, 0.06), dark_mat, Vector3(0.0, 0.54, -2.21), Vector3.ZERO, "Grille")
	_add_box(chassis, Vector3(0.96, 0.04, 0.07), chrome_mat, Vector3(0.0, 0.58, -2.21), Vector3.ZERO, "GrilleBar")

	# Side doors (left & right lower door slabs so cabin remains open inside)
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.11, 0.56, 1.66), door_mat, Vector3(sx * 0.855, 0.60, 0.02))
		_add_box(chassis, Vector3(0.04, 0.05, 0.16), chrome_mat, Vector3(sx * 0.92, 0.74, 0.22))
		# Side wing mirrors
		_add_box(chassis, Vector3(0.16, 0.09, 0.10), trim_mat, Vector3(sx * 0.97, 0.92, -0.58), Vector3(0.0, sx * 8.0, 0.0))

	# Rear trunk & quarter panels (+Z)
	var trunk_profile := PackedVector2Array([
		Vector2(0.84, 0.28),
		Vector2(0.84, 0.90),
		Vector2(2.14, 0.86),
		Vector2(2.18, 0.42),
		Vector2(2.05, 0.28),
	])
	_add_extruded_profile(chassis, trunk_profile, 1.78, body_mat, "RearClip")

	# Interior cabin: dashboard, steering wheel, seats
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.36, 0.36, 0.50, -0.56, 0.42, true)

	# Cabin pillars & roof
	_add_box(chassis, Vector3(1.44, 0.07, 1.48), roof_mat, Vector3(0.0, 1.41, 0.18), Vector3.ZERO, "Roof")
	for sx in [-1.0, 1.0]:
		# A-pillars
		_add_box(chassis, Vector3(0.07, 0.68, 0.07), roof_mat, Vector3(sx * 0.72, 1.14, -0.56), Vector3(36.0, 0.0, sx * 10.0))
		# B-pillars
		_add_box(chassis, Vector3(0.06, 0.54, 0.08), trim_mat, Vector3(sx * 0.74, 1.14, 0.22), Vector3(0.0, 0.0, sx * 9.0))
		# C-pillars
		_add_box(chassis, Vector3(0.08, 0.64, 0.10), roof_mat, Vector3(sx * 0.72, 1.14, 1.04), Vector3(-38.0, 0.0, sx * 10.0))

	# Tinted front windshield, rear glass, side window panes
	_add_box(chassis, Vector3(1.40, 0.66, 0.025), glass_mat, Vector3(0.0, 1.14, -0.58), Vector3(38.0, 0.0, 0.0), "Windshield")
	_add_box(chassis, Vector3(1.38, 0.62, 0.025), glass_mat, Vector3(0.0, 1.14, 1.06), Vector3(-40.0, 0.0, 0.0), "RearGlass")
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.02, 0.44, 1.32), glass_mat, Vector3(sx * 0.77, 1.14, 0.22), Vector3(0.0, 0.0, sx * 9.0))

	# Headlights & brakelights
	_add_lights_pair(chassis, hl_mat, bl_mat, 0.64, 0.62, -2.19, 0.64, 0.72, 2.15, out)

	# Dual exhaust tips
	for sx in [-0.48, 0.48]:
		_add_cyl(chassis, 0.042, 0.042, 0.22, chrome_mat, Vector3(sx, 0.27, 2.19), Vector3(90.0, 0.0, 0.0))

	# Variant extras
	if is_taxi:
		var checker_mat := _get_checker_material()
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.02, 0.14, 1.56), checker_mat, Vector3(sx * 0.916, 0.64, 0.02), Vector3.ZERO, "TaxiChecker")
		# Lit roof sign
		_add_box(chassis, Vector3(0.46, 0.05, 0.22), trim_mat, Vector3(0.0, 1.46, 0.04))
		var sign_mat := _get_sign_mat("TAXI", Color("#ffd45a"), Color("#18130a"), 1.9)
		_add_box(chassis, Vector3(0.42, 0.15, 0.18), sign_mat, Vector3(0.0, 1.55, 0.04), Vector3.ZERO, "TaxiSign")

	if is_police:
		var badge_mat := _get_sign_mat("SOLARA PD", Color("#e0a458"), Color("#132238"), 0.85)
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.02, 0.18, 0.72), badge_mat, Vector3(sx * 0.916, 0.63, 0.02), Vector3.ZERO, "PoliceBadge")
		# Push bullbar
		_add_box(chassis, Vector3(0.84, 0.28, 0.09), trim_mat, Vector3(0.0, 0.48, -2.27))
		for bx in [-0.36, 0.36]:
			_add_box(chassis, Vector3(0.06, 0.34, 0.12), trim_mat, Vector3(bx, 0.46, -2.25))
		# Roof red/blue lightbar
		_attach_police_lightbar(chassis, Vector3(0.0, 1.48, 0.12), siren_l_mat, siren_r_mat, out)


static func _build_sports(
	root: Node3D,
	chassis: Node3D,
	body_mat: StandardMaterial3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	out: Dictionary
) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var chrome_mat := _get_shared_mat("chrome")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")

	var wr := 0.34
	var ww := 0.27
	var w_x := 0.91
	var w_fz := -1.34
	var w_rz := 1.34
	_attach_car_wheels(root, wr, ww, w_x, w_fz, w_rz, false, out)
	out["wheelbase"] = absf(w_rz - w_fz)
	out["track_width"] = w_x * 2.0
	out["seat_pos"] = Vector3(-0.35, 0.44, 0.06)
	out["exit_offset"] = Vector3(-1.46, 0.0, 0.0)

	for wz in [w_fz, w_rz]:
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.32, 0.44, 0.80), dark_mat, Vector3(sx * 0.82, 0.40, wz))
			_build_wheel_arch(chassis, wr + 0.065, 0.15, sx * 0.93, 0.34, wz, body_mat)

	# Low wedge nose & vented hood
	var nose_profile := PackedVector2Array([
		Vector2(-2.14, 0.22),
		Vector2(-2.18, 0.44),
		Vector2(-1.90, 0.60),
		Vector2(-0.62, 0.78),
		Vector2(-0.62, 0.22),
	])
	_add_extruded_profile(chassis, nose_profile, 1.84, body_mat, "SportsNose")

	# Carbon front splitter & side aero skirts
	_add_box(chassis, Vector3(1.90, 0.06, 0.32), trim_mat, Vector3(0.0, 0.20, -2.06))
	_add_box(chassis, Vector3(1.86, 0.12, 4.24), dark_mat, Vector3(0.0, 0.21, 0.0))
	_add_box(chassis, Vector3(1.92, 0.09, 1.80), trim_mat, Vector3(0.0, 0.23, 0.02))
	# Hood intake vents
	_add_box(chassis, Vector3(0.58, 0.04, 0.42), trim_mat, Vector3(0.0, 0.69, -1.26), Vector3(-8.0, 0.0, 0.0))

	# Sleek doors & rear haunches
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.11, 0.48, 1.56), body_mat, Vector3(sx * 0.90, 0.50, 0.05))
		_add_box(chassis, Vector3(0.05, 0.26, 0.48), trim_mat, Vector3(sx * 0.94, 0.50, 0.68))
		_add_box(chassis, Vector3(0.15, 0.07, 0.09), body_mat, Vector3(sx * 0.99, 0.80, -0.48))

	var rear_profile := PackedVector2Array([
		Vector2(0.76, 0.22),
		Vector2(0.76, 0.84),
		Vector2(2.08, 0.80),
		Vector2(2.14, 0.42),
		Vector2(2.02, 0.22),
	])
	_add_extruded_profile(chassis, rear_profile, 1.86, body_mat, "SportsRear")

	# Rear diffuser & quad chrome exhausts
	_add_box(chassis, Vector3(1.52, 0.18, 0.22), trim_mat, Vector3(0.0, 0.30, 2.08))
	for ex in [-0.56, -0.42, 0.42, 0.56]:
		_add_cyl(chassis, 0.042, 0.042, 0.24, chrome_mat, Vector3(ex, 0.28, 2.16), Vector3(90.0, 0.0, 0.0))

	# Low sport cabin interior (seats + steering wheel)
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.35, 0.35, 0.38, -0.48, 0.38, false)

	# Low coupe roof & fastback pillars
	_add_box(chassis, Vector3(1.36, 0.06, 1.18), body_mat, Vector3(0.0, 1.21, 0.18), Vector3.ZERO, "CoupeRoof")
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.07, 0.62, 0.07), trim_mat, Vector3(sx * 0.68, 0.98, -0.48), Vector3(48.0, 0.0, sx * 12.0))
		_add_box(chassis, Vector3(0.08, 0.68, 0.11), body_mat, Vector3(sx * 0.68, 0.99, 1.04), Vector3(-52.0, 0.0, sx * 12.0))

	# Tinted raked windshield & rear fastback glass
	_add_box(chassis, Vector3(1.34, 0.62, 0.025), glass_mat, Vector3(0.0, 0.99, -0.50), Vector3(48.0, 0.0, 0.0), "Windshield")
	_add_box(chassis, Vector3(1.30, 0.68, 0.025), glass_mat, Vector3(0.0, 1.00, 1.05), Vector3(-52.0, 0.0, 0.0), "RearGlass")
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.02, 0.36, 1.15), glass_mat, Vector3(sx * 0.75, 0.98, 0.22), Vector3(0.0, 0.0, sx * 14.0))

	# Sleek low-profile GT lip wing (keeps 3P chase camera clear)
	for sx in [-0.42, 0.42]:
		_add_box(chassis, Vector3(0.045, 0.20, 0.12), trim_mat, Vector3(sx, 0.91, 1.88), Vector3(14.0, 0.0, 0.0))
	_add_box(chassis, Vector3(1.56, 0.04, 0.22), trim_mat, Vector3(0.0, 1.02, 1.92), Vector3(6.0, 0.0, 0.0), "RearWing")
	for sx in [-0.78, 0.78]:
		_add_box(chassis, Vector3(0.03, 0.13, 0.25), body_mat, Vector3(sx, 1.02, 1.92))

	_add_lights_pair(chassis, hl_mat, bl_mat, 0.68, 0.48, -2.14, 0.66, 0.66, 2.11, out)


static func _build_truck(
	root: Node3D,
	chassis: Node3D,
	body_mat: StandardMaterial3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	out: Dictionary
) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var chrome_mat := _get_shared_mat("chrome")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")

	var wr := 0.42
	var ww := 0.29
	var w_x := 0.94
	var w_fz := -1.62
	var w_rz := 1.62
	_attach_car_wheels(root, wr, ww, w_x, w_fz, w_rz, false, out)
	out["wheelbase"] = absf(w_rz - w_fz)
	out["track_width"] = w_x * 2.0
	out["seat_pos"] = Vector3(-0.42, 0.84, -0.22)
	out["exit_offset"] = Vector3(-1.58, 0.0, -0.20)

	for wz in [w_fz, w_rz]:
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.36, 0.54, 0.96), dark_mat, Vector3(sx * 0.84, 0.52, wz))
			_build_wheel_arch(chassis, wr + 0.08, 0.17, sx * 0.96, 0.42, wz, trim_mat)

	# Heavy truck frame & side steps
	_add_box(chassis, Vector3(1.88, 0.20, 5.10), dark_mat, Vector3(0.0, 0.42, 0.0))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.18, 0.06, 1.40), chrome_mat, Vector3(sx * 1.02, 0.40, -0.20))

	# Muscular truck hood & front end
	var hood_profile := PackedVector2Array([
		Vector2(-2.58, 0.42),
		Vector2(-2.60, 1.12),
		Vector2(-2.44, 1.20),
		Vector2(-0.98, 1.26),
		Vector2(-0.98, 0.42),
	])
	_add_extruded_profile(chassis, hood_profile, 1.98, body_mat, "TruckHood")
	_add_box(chassis, Vector3(2.04, 0.24, 0.20), chrome_mat, Vector3(0.0, 0.52, -2.62))
	_add_box(chassis, Vector3(1.12, 0.36, 0.08), chrome_mat, Vector3(0.0, 0.88, -2.60))
	_add_box(chassis, Vector3(0.98, 0.26, 0.09), dark_mat, Vector3(0.0, 0.88, -2.61))

	# Cab doors
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.12, 0.72, 1.28), body_mat, Vector3(sx * 0.94, 0.84, -0.26))
		_add_box(chassis, Vector3(0.18, 0.14, 0.12), trim_mat, Vector3(sx * 1.07, 1.28, -0.78))

	# Elevated cab interior
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.42, 0.42, 0.78, -0.82, 0.34, false)

	# Cab roof & pillars
	_add_box(chassis, Vector3(1.66, 0.08, 1.16), body_mat, Vector3(0.0, 1.88, -0.20), Vector3.ZERO, "CabRoof")
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.08, 0.68, 0.09), body_mat, Vector3(sx * 0.84, 1.56, -0.84), Vector3(24.0, 0.0, sx * 7.0))
		_add_box(chassis, Vector3(0.10, 0.66, 0.12), body_mat, Vector3(sx * 0.84, 1.56, 0.32), Vector3(-8.0, 0.0, sx * 6.0))

	# Tinted cab glass
	_add_box(chassis, Vector3(1.60, 0.64, 0.03), glass_mat, Vector3(0.0, 1.56, -0.86), Vector3(24.0, 0.0, 0.0), "Windshield")
	_add_box(chassis, Vector3(1.56, 0.56, 0.03), glass_mat, Vector3(0.0, 1.56, 0.34), Vector3(-6.0, 0.0, 0.0), "CabRearGlass")
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.02, 0.52, 0.96), glass_mat, Vector3(sx * 0.88, 1.54, -0.24), Vector3(0.0, 0.0, sx * 7.0))

	# Open Rear Cargo Bed (true recessed bed walls + tailgate + ribbed bed floor!)
	_add_box(chassis, Vector3(1.94, 0.10, 2.22), trim_mat, Vector3(0.0, 0.62, 1.50), Vector3.ZERO, "BedFloor")
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.16, 0.64, 2.24), body_mat, Vector3(sx * 0.92, 0.92, 1.50))
		_add_box(chassis, Vector3(0.06, 0.06, 2.18), trim_mat, Vector3(sx * 0.92, 1.25, 1.50))
		# Inner wheelhouse humps
		_add_box(chassis, Vector3(0.24, 0.24, 0.78), trim_mat, Vector3(sx * 0.72, 0.76, 1.62))
	_add_box(chassis, Vector3(1.76, 0.60, 0.12), body_mat, Vector3(0.0, 0.92, 2.56), Vector3.ZERO, "Tailgate")
	_add_box(chassis, Vector3(2.00, 0.22, 0.20), chrome_mat, Vector3(0.0, 0.50, 2.62), Vector3.ZERO, "RearBumper")

	# Rollbar / bed rack behind cab
	for sx in [-0.78, 0.78]:
		_add_cyl(chassis, 0.045, 0.045, 0.62, dark_mat, Vector3(sx, 1.54, 0.54))
	_add_cyl(chassis, 0.045, 0.045, 1.62, dark_mat, Vector3(0.0, 1.84, 0.54), Vector3(0.0, 0.0, 90.0))

	_add_lights_pair(chassis, hl_mat, bl_mat, 0.74, 0.88, -2.59, 0.82, 0.92, 2.61, out)


static func _build_swat_suv(
	root: Node3D,
	chassis: Node3D,
	body_mat: StandardMaterial3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	siren_l_mat: StandardMaterial3D,
	siren_r_mat: StandardMaterial3D,
	out: Dictionary
) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")
	var chrome_mat := _get_shared_mat("chrome")

	var wr := 0.43
	var ww := 0.30
	var w_x := 0.95
	var w_fz := -1.55
	var w_rz := 1.55
	_attach_car_wheels(root, wr, ww, w_x, w_fz, w_rz, false, out)
	out["wheelbase"] = absf(w_rz - w_fz)
	out["track_width"] = w_x * 2.0
	out["seat_pos"] = Vector3(-0.42, 0.82, -0.05)
	out["exit_offset"] = Vector3(-1.58, 0.0, 0.0)

	for wz in [w_fz, w_rz]:
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.36, 0.56, 0.98), dark_mat, Vector3(sx * 0.84, 0.54, wz))
			_build_wheel_arch(chassis, wr + 0.08, 0.18, sx * 0.96, 0.43, wz, trim_mat)

	# Armored chassis & heavy bullbar
	_add_box(chassis, Vector3(1.94, 0.24, 4.86), dark_mat, Vector3(0.0, 0.42, 0.0))
	_add_box(chassis, Vector3(2.04, 0.28, 0.24), trim_mat, Vector3(0.0, 0.50, -2.50))
	_add_box(chassis, Vector3(1.32, 0.42, 0.10), dark_mat, Vector3(0.0, 0.78, -2.54))

	# Armored faceted hood
	var hood_profile := PackedVector2Array([
		Vector2(-2.46, 0.42),
		Vector2(-2.48, 1.16),
		Vector2(-2.30, 1.24),
		Vector2(-0.88, 1.32),
		Vector2(-0.88, 0.42),
	])
	_add_extruded_profile(chassis, hood_profile, 1.98, body_mat, "SwatHood")

	# Armored bolted side doors + rear armored cargo hull
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.14, 0.82, 2.95), body_mat, Vector3(sx * 0.94, 0.88, 0.55))
		_add_box(chassis, Vector3(0.06, 0.56, 2.40), dark_mat, Vector3(sx * 1.01, 0.82, 0.55))
	_add_box(chassis, Vector3(1.96, 1.48, 0.22), body_mat, Vector3(0.0, 1.22, 2.38))
	_add_box(chassis, Vector3(2.02, 0.24, 0.22), trim_mat, Vector3(0.0, 0.52, 2.46))

	# Interior seats & wheel
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.42, 0.42, 0.78, -0.74, 0.40, true)

	# Armored roof & pillars
	_add_box(chassis, Vector3(1.78, 0.10, 3.04), body_mat, Vector3(0.0, 1.96, 0.82))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.12, 0.68, 0.12), body_mat, Vector3(sx * 0.88, 1.62, -0.76), Vector3(-22.0, 0.0, sx * 6.0))
		_add_box(chassis, Vector3(0.12, 0.66, 0.14), body_mat, Vector3(sx * 0.88, 1.62, 0.28), Vector3(0.0, 0.0, sx * 5.0))
		_add_box(chassis, Vector3(0.12, 0.66, 0.14), body_mat, Vector3(sx * 0.88, 1.62, 1.32), Vector3(0.0, 0.0, sx * 5.0))
		_add_box(chassis, Vector3(0.14, 0.66, 0.24), body_mat, Vector3(sx * 0.88, 1.62, 2.26), Vector3(8.0, 0.0, sx * 5.0))

	# Armored ballistic tinted glass
	_add_box(chassis, Vector3(1.66, 0.54, 0.04), glass_mat, Vector3(0.0, 1.62, -0.78), Vector3(-22.0, 0.0, 0.0))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.03, 0.44, 2.48), glass_mat, Vector3(sx * 0.91, 1.60, 0.68), Vector3(0.0, 0.0, sx * 6.0))

	# Roof tactical rack + emergency lightbar
	for sx in [-0.74, 0.74]:
		_add_box(chassis, Vector3(0.06, 0.08, 2.40), dark_mat, Vector3(sx, 2.04, 0.92))
	_attach_police_lightbar(chassis, Vector3(0.0, 2.06, -0.18), siren_l_mat, siren_r_mat, out)

	# Badge
	var swat_sign := _get_sign_mat("SOLARA SWAT", Color("#e0a458"), Color("#161c22"), 0.7)
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.02, 0.20, 0.92), swat_sign, Vector3(sx * 1.045, 0.86, 0.28))

	_add_lights_pair(chassis, hl_mat, bl_mat, 0.72, 0.92, -2.47, 0.78, 1.02, 2.48, out)


static func _build_bike(
	root: Node3D,
	chassis: Node3D,
	body_mat: StandardMaterial3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	out: Dictionary
) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var chrome_mat := _get_shared_mat("chrome")
	var seat_mat := _get_shared_mat("seat_leather")
	var glass_mat := _get_shared_mat("glass_tinted")

	var wr_f := 0.30
	var wr_r := 0.31
	out["wheel_radius"] = wr_r
	out["wheelbase"] = 1.42
	out["track_width"] = 0.55
	out["seat_pos"] = Vector3(0.0, 0.68, 0.14)
	out["exit_offset"] = Vector3(-1.05, 0.0, 0.0)

	# Rear swingarm & wheel (pivoted on root/chassis so it leans with bike!)
	var rl_asm := _build_wheel_assembly(wr_r, 0.19)
	var rl: Node3D = rl_asm["pivot"]
	rl.name = "Wheel_RL"
	rl.position = Vector3(0.0, wr_r, 0.72)
	chassis.add_child(rl)
	out["rl"] = rl
	out["wheel_rl"] = rl
	out["wheel_spins"]["rl"] = rl_asm["spin"]
	out["wheel_base_ys"]["rl"] = wr_r

	# Frame, engine block & trellis bars
	_add_box(chassis, Vector3(0.30, 0.32, 0.44), dark_mat, Vector3(0.0, 0.44, -0.02), Vector3.ZERO, "EngineBlock")
	_add_box(chassis, Vector3(0.24, 0.14, 0.86), trim_mat, Vector3(0.0, 0.62, 0.08), Vector3(-6.0, 0.0, 0.0), "FrameBackbone")
	for sx in [-0.11, 0.11]:
		_add_box(chassis, Vector3(0.04, 0.06, 0.72), dark_mat, Vector3(sx, 0.34, 0.38), Vector3(-6.0, 0.0, 0.0))
		# Twin upswept chrome exhaust mufflers
		_add_cyl(chassis, 0.044, 0.036, 0.84, chrome_mat, Vector3(sx * 1.65, 0.36, 0.48), Vector3(76.0, 0.0, 0.0))

	# Sculpted fuel tank & stepped saddle
	_add_capsule(chassis, 0.16, 0.48, body_mat, Vector3(0.0, 0.76, -0.20), Vector3(78.0, 0.0, 0.0), "FuelTank")
	_add_capsule(chassis, 0.14, 0.56, seat_mat, Vector3(0.0, 0.70, 0.24), Vector3(84.0, 0.0, 0.0), "MotoSeat")
	_add_box(chassis, Vector3(0.24, 0.12, 0.42), body_mat, Vector3(0.0, 0.76, 0.66), Vector3(-16.0, 0.0, 0.0), "TailCowl")

	# Rear fender & ruby taillight
	_add_box(chassis, Vector3(0.20, 0.04, 0.34), trim_mat, Vector3(0.0, 0.64, 0.86), Vector3(28.0, 0.0, 0.0))
	var tail_mesh := _add_box(chassis, Vector3(0.16, 0.06, 0.05), bl_mat, Vector3(0.0, 0.77, 0.89), Vector3.ZERO, "TailLight")
	out["brakelights"].append(tail_mesh)

	# Steering Head & Front Fork Pivot
	var fork_pivot := Node3D.new()
	fork_pivot.name = "FrontFork"
	fork_pivot.position = Vector3(0.0, 0.78, -0.45)
	chassis.add_child(fork_pivot)
	out["front_fork"] = fork_pivot

	var fork_rake := Node3D.new()
	fork_rake.name = "ForkRake"
	fork_rake.rotation_degrees = Vector3(20.0, 0.0, 0.0)
	fork_pivot.add_child(fork_rake)

	# Front wheel attached at bottom of telescopic fork
	var fl_asm := _build_wheel_assembly(wr_f, 0.15)
	var fl: Node3D = fl_asm["pivot"]
	fl.name = "Wheel_FL"
	fl.position = Vector3(0.0, -0.50, 0.0)
	fl.rotation_degrees = Vector3(-20.0, 0.0, 0.0)
	fork_rake.add_child(fl)
	out["fl"] = fork_pivot
	out["wheel_fl"] = fl
	out["wheel_spins"]["fl"] = fl_asm["spin"]
	out["wheel_base_ys"]["fl"] = wr_f

	# Twin chrome fork stanchions + triple clamp + front fender
	for sx in [-0.11, 0.11]:
		_add_cyl(fork_rake, 0.024, 0.024, 0.66, chrome_mat, Vector3(sx, -0.20, 0.0))
	_add_box(fork_rake, Vector3(0.28, 0.04, 0.10), dark_mat, Vector3(0.0, 0.06, 0.0))
	_add_box(fork_rake, Vector3(0.16, 0.03, 0.30), body_mat, Vector3(0.0, -0.18, -0.02))

	# Handlebars + grips + mirrors + headlight + flyscreen
	var hb := Node3D.new()
	hb.name = "Handlebars"
	hb.position = Vector3(0.0, 0.12, 0.02)
	fork_rake.add_child(hb)
	out["handlebars"] = hb

	_add_cyl(hb, 0.016, 0.016, 0.68, chrome_mat, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	for sx in [-0.31, 0.31]:
		_add_cyl(hb, 0.022, 0.022, 0.14, trim_mat, Vector3(sx, 0.0, 0.0), Vector3(0.0, 0.0, 90.0))
		_add_box(hb, Vector3(0.09, 0.05, 0.03), dark_mat, Vector3(sx * 0.9, 0.11, -0.02))

	# Round chrome headlight & flyscreen
	_add_cyl(fork_rake, 0.095, 0.082, 0.12, chrome_mat, Vector3(0.0, -0.02, -0.11), Vector3(70.0, 0.0, 0.0))
	var hl_lens := _add_cyl(fork_rake, 0.082, 0.082, 0.03, hl_mat, Vector3(0.0, -0.03, -0.16), Vector3(70.0, 0.0, 0.0), "HeadlightLens")
	out["headlights"].append(hl_lens)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0.0, -0.03, -0.18)
	spot.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
	spot.light_color = Color("#fff5dc")
	spot.light_energy = 4.2
	spot.spot_range = 36.0
	spot.spot_angle = 36.0
	spot.shadow_enabled = false
	spot.visible = false
	fork_rake.add_child(spot)
	out["headlight_spots"].append(spot)
	out["headlights"].append(spot)
	_add_box(fork_rake, Vector3(0.24, 0.22, 0.02), glass_mat, Vector3(0.0, 0.12, -0.12), Vector3(-28.0, 0.0, 0.0))


static func _build_boat(
	root: Node3D,
	chassis: Node3D,
	body_mat: StandardMaterial3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	out: Dictionary
) -> void:
	var white_hull := _make_body_material(Color("#f2efe6"), false)
	var wood_mat := _get_shared_mat("wood")
	var chrome_mat := _get_shared_mat("chrome")
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var glass_mat := _get_shared_mat("glass_tinted")
	var seat_mat := _get_shared_mat("seat_ivory")

	out["seat_pos"] = Vector3(0.0, 0.44, 0.42)
	out["exit_offset"] = Vector3(-1.65, 0.25, 0.0)
	out["wheelbase"] = 4.4
	out["track_width"] = 2.0

	# Sculpted lofted V-hull (bow z=-2.95 to transom z=+2.65)
	var hull_meshes := _build_sculpted_boat_hull_meshes()
	var upper_hull_mi := MeshInstance3D.new()
	upper_hull_mi.name = "UpperHull"
	upper_hull_mi.mesh = hull_meshes["upper"]
	upper_hull_mi.material_override = body_mat
	upper_hull_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	chassis.add_child(upper_hull_mi)

	var lower_hull_mi := MeshInstance3D.new()
	lower_hull_mi.name = "LowerVHull"
	lower_hull_mi.mesh = hull_meshes["lower"]
	lower_hull_mi.material_override = white_hull
	lower_hull_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	chassis.add_child(lower_hull_mi)

	# Forward bow deck & teak cockpit floor
	_add_box(chassis, Vector3(1.66, 0.10, 1.80), wood_mat, Vector3(0.0, 0.18, 0.65), Vector3.ZERO, "CockpitFloor")
	_add_box(chassis, Vector3(1.76, 0.06, 0.55), white_hull, Vector3(0.0, 0.58, 2.38), Vector3.ZERO, "SternDeck")

	# Cushioned gunwale bolsters
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.14, 0.14, 2.35), seat_mat, Vector3(sx * 0.88, 0.54, 0.90))
		# Stainless grab rails
		_add_cyl(chassis, 0.02, 0.02, 1.65, chrome_mat, Vector3(sx * 0.45, 0.72, -1.55), Vector3(90.0, -sx * 16.0, 0.0))

	# Wrap-around tinted windshield & aluminum frame
	_add_box(chassis, Vector3(1.62, 0.44, 0.03), glass_mat, Vector3(0.0, 0.82, -0.58), Vector3(36.0, 0.0, 0.0), "BoatWindshield")
	_add_box(chassis, Vector3(1.68, 0.04, 0.05), chrome_mat, Vector3(0.0, 1.00, -0.45))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.03, 0.42, 0.64), glass_mat, Vector3(sx * 0.84, 0.82, -0.20), Vector3(12.0, 0.0, sx * 8.0))

	# Helm console & steering wheel
	_add_box(chassis, Vector3(0.68, 0.54, 0.44), white_hull, Vector3(0.0, 0.44, -0.34))
	_add_cyl(chassis, 0.025, 0.025, 0.24, dark_mat, Vector3(0.0, 0.66, -0.10), Vector3(68.0, 0.0, 0.0))
	_add_steering_wheel(chassis, Vector3(0.0, 0.70, 0.01), 0.17, trim_mat, chrome_mat)

	# Captain bucket seat & rear sunbench
	_add_seat(chassis, seat_mat, Vector3(0.0, 0.34, 0.46), 0.56)
	_add_box(chassis, Vector3(1.62, 0.24, 0.54), seat_mat, Vector3(0.0, 0.32, 1.88))
	_add_box(chassis, Vector3(1.62, 0.36, 0.16), seat_mat, Vector3(0.0, 0.54, 2.12), Vector3(-12.0, 0.0, 0.0))

	# Navigation lights (port red, starboard green) + bow floodlight
	var port_mat := _make_emissive_lens_mat(Color("#a81c22"), Color("#ff2e38"), 1.3, true)
	var stbd_mat := _make_emissive_lens_mat(Color("#1c8c42"), Color("#2eff78"), 1.3, true)
	_add_box(chassis, Vector3(0.08, 0.06, 0.12), port_mat, Vector3(-0.36, 0.66, -2.25))
	_add_box(chassis, Vector3(0.08, 0.06, 0.12), stbd_mat, Vector3(0.36, 0.66, -2.25))
	var bow_hl := _add_box(chassis, Vector3(0.18, 0.07, 0.06), hl_mat, Vector3(0.0, 0.62, -2.84))
	out["headlights"].append(bow_hl)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0.0, 0.64, -2.88)
	spot.light_color = Color("#fff6de")
	spot.light_energy = 4.0
	spot.spot_range = 42.0
	spot.spot_angle = 40.0
	spot.shadow_enabled = false
	spot.visible = false
	chassis.add_child(spot)
	out["headlight_spots"].append(spot)
	out["headlights"].append(spot)

	var stern_lt := _add_box(chassis, Vector3(0.12, 0.06, 0.06), bl_mat, Vector3(0.0, 0.68, 2.66))
	out["brakelights"].append(stern_lt)

	# Detailed Outboard Motor on Transom
	var motor := Node3D.new()
	motor.name = "OutboardMotor"
	motor.position = Vector3(0.0, 0.34, 2.74)
	chassis.add_child(motor)
	_add_box(motor, Vector3(0.38, 0.42, 0.52), dark_mat, Vector3(0.0, 0.32, 0.08))
	_add_box(motor, Vector3(0.34, 0.10, 0.44), body_mat, Vector3(0.0, 0.50, 0.08))
	_add_box(motor, Vector3(0.12, 0.64, 0.24), dark_mat, Vector3(0.0, -0.14, 0.12))
	_add_cyl(motor, 0.065, 0.055, 0.22, dark_mat, Vector3(0.0, -0.44, 0.16), Vector3(90.0, 0.0, 0.0))

	# Spinning 3-blade propeller
	var prop := Node3D.new()
	prop.name = "Propeller"
	prop.position = Vector3(0.0, -0.44, 0.28)
	motor.add_child(prop)
	for bi in range(3):
		var ang := float(bi) * TAU / 3.0
		var blade := _add_box(prop, Vector3(0.04, 0.14, 0.02), chrome_mat, Vector3(0.0, 0.07, 0.0).rotated(Vector3.FORWARD, ang), Vector3(0.0, 18.0, float(bi) * 120.0))
	out["propeller"] = prop

	# Water wake particle emitter at stern
	var wake := _build_wake_particles(Vector3(0.0, -0.02, 3.05))
	chassis.add_child(wake)
	out["wake_particles"] = wake


static func _attach_car_wheels(
	root: Node3D,
	radius: float,
	width: float,
	w_x: float,
	w_fz: float,
	w_rz: float,
	is_moto: bool,
	out: Dictionary
) -> void:
	out["wheel_radius"] = radius
	var coords := {
		"fl": Vector3(-w_x, radius, w_fz),
		"fr": Vector3(w_x, radius, w_fz),
		"rl": Vector3(-w_x, radius, w_rz),
		"rr": Vector3(w_x, radius, w_rz),
	}
	for key in coords.keys():
		var asm := _build_wheel_assembly(radius, width, is_moto)
		var pivot: Node3D = asm["pivot"]
		pivot.name = "Wheel_%s" % key.to_upper()
		pivot.position = coords[key]
		root.add_child(pivot)
		out[key] = pivot
		out["wheel_" + key] = pivot
		out["wheel_spins"][key] = asm["spin"]
		out["wheel_base_ys"][key] = radius


static func _build_wheel_assembly(radius: float, width: float, _is_moto: bool = false) -> Dictionary:
	var tire_mat := _get_shared_mat("tire")
	var rim_mat := _get_shared_mat("chrome")
	var dark_mat := _get_shared_mat("dark_metal")

	var pivot := Node3D.new()
	var spin := Node3D.new()
	spin.name = "Spin"
	pivot.add_child(spin)

	var wkey := "wheel_merged_%.3f_%.3f" % [radius, width]
	var merged_mesh: ArrayMesh = null
	if _shared_meshes.has(wkey):
		merged_mesh = _shared_meshes[wkey] as ArrayMesh
	else:
		var st_tire := SurfaceTool.new()
		st_tire.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_rim := SurfaceTool.new()
		st_rim.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_dark := SurfaceTool.new()
		st_dark.begin(Mesh.PRIMITIVE_TRIANGLES)

		var rot_z90 := Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO)
		st_tire.append_from(_get_cached_cyl(radius, radius, width, 16), 0, rot_z90)

		var rim_r := radius * 0.65
		st_rim.append_from(_get_cached_cyl(rim_r, rim_r, width * 1.03, 14), 0, rot_z90)
		st_dark.append_from(_get_cached_cyl(rim_r * 0.88, rim_r * 0.88, width * 1.045, 12), 0, rot_z90)

		var spoke_len := rim_r * 0.88
		var spoke_mesh := _get_cached_box(Vector3(width * 1.06, spoke_len, radius * 0.095))
		for i in range(5):
			var ang := float(i) * TAU / 5.0
			var dir := Vector3(0.0, cos(ang), sin(ang))
			var sxform := Transform3D(Basis(Vector3.RIGHT, ang), dir * (spoke_len * 0.48))
			st_rim.append_from(spoke_mesh, 0, sxform)

		st_rim.append_from(_get_cached_cyl(radius * 0.14, radius * 0.14, width * 1.09, 10), 0, rot_z90)

		merged_mesh = ArrayMesh.new()
		st_tire.set_material(tire_mat)
		st_tire.commit(merged_mesh)
		st_rim.set_material(rim_mat)
		st_rim.commit(merged_mesh)
		st_dark.set_material(dark_mat)
		st_dark.commit(merged_mesh)
		_shared_meshes[wkey] = merged_mesh

	var wheel_mi := MeshInstance3D.new()
	wheel_mi.name = "WheelMesh"
	wheel_mi.mesh = merged_mesh
	wheel_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin.add_child(wheel_mi)

	return {"pivot": pivot, "spin": spin, "radius": radius}


static func _build_wheel_arch(parent: Node3D, arch_r: float, arch_w: float, px: float, py: float, pz: float, mat: Material) -> void:
	var segs := 9
	for i in range(segs):
		var ang := lerpf(-1.18, 1.18, float(i) / float(segs - 1))
		var seg := MeshInstance3D.new()
		seg.mesh = _get_cached_box(Vector3(arch_w, 0.055, arch_r * 0.34))
		seg.material_override = mat
		seg.position = Vector3(px, py + cos(ang) * arch_r, pz + sin(ang) * arch_r)
		seg.rotation = Vector3(ang, 0.0, 0.0)
		parent.add_child(seg)


static func _build_civilian_suv(root: Node3D, chassis: Node3D, body_mat: StandardMaterial3D, hl_mat: StandardMaterial3D, bl_mat: StandardMaterial3D, out: Dictionary) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")
	var chrome_mat := _get_shared_mat("chrome")
	var wr := 0.39
	_attach_car_wheels(root, wr, 0.27, 0.91, -1.44, 1.44, false, out)
	out["wheelbase"] = 2.88
	out["track_width"] = 1.82
	out["seat_pos"] = Vector3(-0.40, 0.76, -0.05)
	out["exit_offset"] = Vector3(-1.52, 0.0, 0.0)
	for wz in [-1.44, 1.44]:
		for sx in [-1.0, 1.0]:
			_add_box(chassis, Vector3(0.34, 0.50, 0.92), dark_mat, Vector3(sx * 0.81, 0.48, wz))
			_build_wheel_arch(chassis, wr + 0.07, 0.14, sx * 0.93, wr, wz, trim_mat)
	_add_box(chassis, Vector3(1.88, 0.22, 4.66), dark_mat, Vector3(0.0, 0.38, 0.0))
	_add_box(chassis, Vector3(1.94, 0.64, 4.58), body_mat, Vector3(0.0, 0.78, 0.0))
	_add_box(chassis, Vector3(1.96, 0.22, 0.18), trim_mat, Vector3(0.0, 0.44, -2.32))
	_add_box(chassis, Vector3(1.96, 0.22, 0.18), trim_mat, Vector3(0.0, 0.44, 2.32))
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.40, 0.40, 0.74, -0.68, 0.38, true)
	_add_box(chassis, Vector3(1.74, 0.09, 2.98), body_mat, Vector3(0.0, 1.76, 0.78))
	_add_box(chassis, Vector3(1.64, 0.56, 0.035), glass_mat, Vector3(0.0, 1.42, -0.78), Vector3(28.0, 0.0, 0.0))
	_add_box(chassis, Vector3(1.64, 0.54, 0.035), glass_mat, Vector3(0.0, 1.42, 2.24), Vector3(-10.0, 0.0, 0.0))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.03, 0.48, 2.52), glass_mat, Vector3(sx * 0.88, 1.42, 0.66))
		_add_box(chassis, Vector3(0.09, 0.66, 0.12), body_mat, Vector3(sx * 0.86, 1.42, -0.70), Vector3(28.0, 0.0, 0.0))
		_add_box(chassis, Vector3(0.09, 0.64, 0.14), body_mat, Vector3(sx * 0.86, 1.42, 0.32))
		_add_box(chassis, Vector3(0.11, 0.64, 0.22), body_mat, Vector3(sx * 0.86, 1.42, 2.18), Vector3(-10.0, 0.0, 0.0))
		_add_box(chassis, Vector3(0.05, 0.07, 2.10), chrome_mat, Vector3(sx * 0.72, 1.84, 0.85))
		_add_box(chassis, Vector3(0.16, 0.09, 0.11), body_mat, Vector3(sx * 1.02, 1.12, -0.58))
	_add_lights_pair(chassis, hl_mat, bl_mat, 0.68, 0.84, -2.31, 0.72, 0.88, 2.31, out)


static func _build_van(root: Node3D, chassis: Node3D, body_mat: StandardMaterial3D, hl_mat: StandardMaterial3D, bl_mat: StandardMaterial3D, out: Dictionary) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")
	var chrome_mat := _get_shared_mat("chrome")
	var wr := 0.38
	_attach_car_wheels(root, wr, 0.26, 0.94, -1.55, 1.55, false, out)
	out["wheelbase"] = 3.10
	out["track_width"] = 1.88
	out["seat_pos"] = Vector3(-0.44, 0.82, -0.65)
	out["exit_offset"] = Vector3(-1.55, 0.0, -0.5)
	for wz in [-1.55, 1.55]:
		for sx in [-1.0, 1.0]:
			_build_wheel_arch(chassis, wr + 0.07, 0.14, sx * 0.95, wr, wz, trim_mat)
	_add_box(chassis, Vector3(1.98, 0.24, 5.05), dark_mat, Vector3(0.0, 0.38, 0.0))
	_add_box(chassis, Vector3(2.02, 0.82, 4.92), body_mat, Vector3(0.0, 0.88, 0.02))
	_add_box(chassis, Vector3(1.98, 1.02, 3.45), body_mat, Vector3(0.0, 1.72, 0.72))
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.44, 0.44, 0.80, -1.48, -0.42, false)
	_add_box(chassis, Vector3(1.80, 0.68, 0.04), glass_mat, Vector3(0.0, 1.58, -1.56), Vector3(24.0, 0.0, 0.0))
	_add_box(chassis, Vector3(1.90, 0.10, 1.05), body_mat, Vector3(0.0, 2.20, -0.92))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.03, 0.56, 1.05), glass_mat, Vector3(sx * 0.99, 1.58, -0.82))
		_add_box(chassis, Vector3(0.16, 0.10, 0.12), body_mat, Vector3(sx * 1.08, 1.24, -1.10))
	_add_lights_pair(chassis, hl_mat, bl_mat, 0.72, 0.82, -2.46, 0.78, 0.92, 2.49, out)


static func _build_delivery(root: Node3D, chassis: Node3D, body_mat: StandardMaterial3D, hl_mat: StandardMaterial3D, bl_mat: StandardMaterial3D, out: Dictionary) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")
	var chrome_mat := _get_shared_mat("chrome")
	var box_mat := _make_simple_mat(Color("#e6e3dc"), 0.55, 0.12)
	var wr := 0.42
	_attach_car_wheels(root, wr, 0.30, 1.02, -1.85, 1.85, false, out)
	out["wheelbase"] = 3.70
	out["track_width"] = 2.04
	out["seat_pos"] = Vector3(-0.46, 0.96, -1.35)
	out["exit_offset"] = Vector3(-1.62, 0.0, -1.2)
	_add_box(chassis, Vector3(2.08, 0.28, 6.20), dark_mat, Vector3(0.0, 0.44, 0.0))
	# Cab
	_add_box(chassis, Vector3(2.10, 1.15, 2.05), body_mat, Vector3(0.0, 1.10, -2.02))
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.46, 0.46, 0.94, -2.72, -1.35, false)
	_add_box(chassis, Vector3(1.92, 0.78, 0.04), glass_mat, Vector3(0.0, 1.98, -2.86), Vector3(14.0, 0.0, 0.0))
	_add_box(chassis, Vector3(2.06, 0.12, 1.48), body_mat, Vector3(0.0, 2.40, -2.02))
	# Cargo box
	_add_box(chassis, Vector3(2.26, 2.38, 4.18), box_mat, Vector3(0.0, 1.82, 0.98))
	_add_box(chassis, Vector3(2.28, 0.26, 4.20), trim_mat, Vector3(0.0, 0.68, 0.98))
	var logo_mat := _get_sign_mat("SOLARA EXPRESS", Color("#e0a458"), Color("#18242e"), 0.5)
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.03, 0.72, 2.85), logo_mat, Vector3(sx * 1.14, 1.96, 0.98))
		_add_box(chassis, Vector3(0.18, 0.22, 0.10), dark_mat, Vector3(sx * 1.16, 1.62, -2.35))
	_add_lights_pair(chassis, hl_mat, bl_mat, 0.76, 0.86, -3.05, 0.84, 0.92, 3.08, out)


static func _build_bus(root: Node3D, chassis: Node3D, body_mat: StandardMaterial3D, hl_mat: StandardMaterial3D, bl_mat: StandardMaterial3D, out: Dictionary) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var trim_mat := _get_shared_mat("trim_black")
	var glass_mat := _get_shared_mat("glass_tinted")
	var interior_mat := _get_shared_mat("interior")
	var seat_mat := _get_shared_mat("seat_leather")
	var chrome_mat := _get_shared_mat("chrome")
	var wr := 0.46
	_attach_car_wheels(root, wr, 0.32, 1.14, -2.95, 2.65, false, out)
	out["wheelbase"] = 5.60
	out["track_width"] = 2.28
	out["seat_pos"] = Vector3(-0.62, 0.98, -3.55)
	out["exit_offset"] = Vector3(-1.78, 0.0, -3.2)
	for wz in [-2.95, 2.65]:
		for sx in [-1.0, 1.0]:
			_build_wheel_arch(chassis, wr + 0.08, 0.16, sx * 1.20, wr, wz, trim_mat)
	_add_box(chassis, Vector3(2.38, 0.28, 9.20), dark_mat, Vector3(0.0, 0.48, 0.0))
	_add_box(chassis, Vector3(2.46, 1.05, 9.10), body_mat, Vector3(0.0, 1.08, 0.0))
	_add_box(chassis, Vector3(2.46, 0.42, 9.10), body_mat, Vector3(0.0, 2.86, 0.0))
	_add_box(chassis, Vector3(2.38, 0.14, 9.05), _make_simple_mat(Color("#e8e4dc"), 0.55, 0.1), Vector3(0.0, 3.12, 0.0))
	_add_cabin_interior(chassis, interior_mat, seat_mat, dark_mat, chrome_mat, -0.62, 0.62, 0.96, -4.18, -3.55, false)
	# Panoramic bus windows
	_add_box(chassis, Vector3(2.32, 1.05, 0.05), glass_mat, Vector3(0.0, 2.12, -4.55))
	_add_box(chassis, Vector3(2.32, 0.95, 0.05), glass_mat, Vector3(0.0, 2.12, 4.55))
	for sx in [-1.0, 1.0]:
		_add_box(chassis, Vector3(0.04, 1.05, 8.65), glass_mat, Vector3(sx * 1.22, 2.12, 0.0))
		for pz in [-3.2, -1.2, 0.8, 2.8]:
			_add_box(chassis, Vector3(0.08, 1.15, 0.16), trim_mat, Vector3(sx * 1.23, 2.12, pz))
	var dest_sign := _get_sign_mat("SOLARA BAY TRANSIT", Color("#e0a458"), Color("#0e1318"), 1.6)
	_add_box(chassis, Vector3(1.88, 0.28, 0.06), dest_sign, Vector3(0.0, 2.86, -4.58))
	_add_lights_pair(chassis, hl_mat, bl_mat, 0.88, 0.86, -4.56, 0.92, 0.96, 4.56, out)


static func _add_cabin_interior(
	parent: Node3D,
	interior_mat: Material,
	seat_mat: Material,
	dark_mat: Material,
	chrome_mat: Material,
	driver_x: float,
	pass_x: float,
	seat_y: float,
	dash_z: float,
	seat_z: float,
	has_rear_bench: bool
) -> void:
	# Dashboard, illuminated gauge cluster & gear selector
	_add_box(parent, Vector3(1.42, 0.24, 0.34), interior_mat, Vector3(0.0, seat_y + 0.32, dash_z))
	_add_box(parent, Vector3(0.42, 0.08, 0.16), dark_mat, Vector3(driver_x, seat_y + 0.45, dash_z))
	var gauge_mat := _make_emissive_lens_mat(Color("#12262e"), Color("#4ba3a6"), 0.85, true)
	_add_box(parent, Vector3(0.32, 0.06, 0.04), gauge_mat, Vector3(driver_x, seat_y + 0.44, dash_z + 0.09))
	# Center console & gear shifter
	_add_box(parent, Vector3(0.24, 0.22, 0.96), interior_mat, Vector3(0.0, seat_y + 0.08, dash_z + 0.52))
	_add_cyl(parent, 0.015, 0.020, 0.16, chrome_mat, Vector3(0.0, seat_y + 0.24, dash_z + 0.44), Vector3(-12.0, 0.0, 0.0))
	_add_capsule(parent, 0.025, 0.05, dark_mat, Vector3(0.0, seat_y + 0.32, dash_z + 0.42))
	# Tilted steering wheel & column
	_add_cyl(parent, 0.028, 0.028, 0.26, dark_mat, Vector3(driver_x, seat_y + 0.32, dash_z + 0.22), Vector3(68.0, 0.0, 0.0))
	_add_steering_wheel(parent, Vector3(driver_x, seat_y + 0.36, dash_z + 0.32), 0.165, dark_mat, chrome_mat)
	# Front bucket seats
	_add_seat(parent, seat_mat, Vector3(driver_x, seat_y, seat_z), 0.48)
	_add_seat(parent, seat_mat, Vector3(pass_x, seat_y, seat_z), 0.48)
	if has_rear_bench:
		_add_box(parent, Vector3(1.36, 0.16, 0.44), seat_mat, Vector3(0.0, seat_y, seat_z + 0.78))
		_add_box(parent, Vector3(1.36, 0.42, 0.14), seat_mat, Vector3(0.0, seat_y + 0.24, seat_z + 0.98), Vector3(-12.0, 0.0, 0.0))


static func _add_seat(parent: Node3D, mat: Material, pos: Vector3, width: float) -> void:
	_add_box(parent, Vector3(width, 0.13, 0.44), mat, pos)
	_add_box(parent, Vector3(width * 0.94, 0.46, 0.12), mat, pos + Vector3(0.0, 0.26, 0.18), Vector3(-12.0, 0.0, 0.0))
	_add_box(parent, Vector3(width * 0.52, 0.15, 0.10), mat, pos + Vector3(0.0, 0.54, 0.22), Vector3(-8.0, 0.0, 0.0))


static func _add_steering_wheel(parent: Node3D, pos: Vector3, radius: float, rim_mat: Material, spoke_mat: Material) -> void:
	var sw := Node3D.new()
	sw.position = pos
	sw.rotation_degrees = Vector3(-68.0, 0.0, 0.0)
	parent.add_child(sw)
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.78
	torus.outer_radius = radius
	torus.rings = 16
	torus.ring_segments = 8
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.material_override = rim_mat
	sw.add_child(mi)
	_add_box(sw, Vector3(radius * 1.75, 0.025, 0.03), spoke_mat, Vector3.ZERO)
	_add_box(sw, Vector3(0.03, 0.025, radius * 0.88), spoke_mat, Vector3(0.0, 0.0, radius * 0.44))


static func _add_lights_pair(
	chassis: Node3D,
	hl_mat: StandardMaterial3D,
	bl_mat: StandardMaterial3D,
	hl_x: float,
	hl_y: float,
	hl_z: float,
	bl_x: float,
	bl_y: float,
	bl_z: float,
	out: Dictionary
) -> void:
	var ind_l_mat: StandardMaterial3D = out.get("ind_l_mat", null)
	var ind_r_mat: StandardMaterial3D = out.get("ind_r_mat", null)
	for sx in [-1.0, 1.0]:
		var hl_mesh := _add_box(chassis, Vector3(0.32, 0.12, 0.06), hl_mat, Vector3(sx * hl_x, hl_y, hl_z), Vector3.ZERO, "Headlight")
		out["headlights"].append(hl_mesh)
		var spot := SpotLight3D.new()
		spot.position = Vector3(sx * hl_x, hl_y, hl_z - 0.08)
		spot.rotation_degrees = Vector3(-5.0, 0.0, 0.0)
		spot.light_color = Color("#fff6e0")
		spot.light_energy = 3.8
		spot.spot_range = 36.0
		spot.spot_angle = 38.0
		spot.shadow_enabled = false
		spot.visible = false
		chassis.add_child(spot)
		out["headlight_spots"].append(spot)
		out["headlights"].append(spot)

		var bl_mesh := _add_box(chassis, Vector3(0.34, 0.11, 0.06), bl_mat, Vector3(sx * bl_x, bl_y, bl_z), Vector3.ZERO, "Brakelight")
		out["brakelights"].append(bl_mesh)
		var imat := ind_l_mat if sx < 0.0 else ind_r_mat
		if imat != null:
			_add_box(chassis, Vector3(0.11, 0.08, 0.05), imat, Vector3(sx * (hl_x + 0.19), hl_y, hl_z), Vector3.ZERO, "IndFront")
			_add_box(chassis, Vector3(0.11, 0.08, 0.05), imat, Vector3(sx * (bl_x + 0.20), bl_y, bl_z), Vector3.ZERO, "IndRear")


static func _attach_police_lightbar(
	chassis: Node3D,
	pos: Vector3,
	siren_l_mat: StandardMaterial3D,
	siren_r_mat: StandardMaterial3D,
	out: Dictionary
) -> void:
	var dark_mat := _get_shared_mat("dark_metal")
	var bar := Node3D.new()
	bar.name = "PoliceLightbar"
	bar.position = pos
	chassis.add_child(bar)
	_add_box(bar, Vector3(1.18, 0.06, 0.24), dark_mat, Vector3(0.0, -0.02, 0.0))

	var sl_node := Node3D.new()
	sl_node.name = "SirenL"
	sl_node.position = Vector3(-0.34, 0.04, 0.0)
	bar.add_child(sl_node)
	_add_box(sl_node, Vector3(0.46, 0.09, 0.20), siren_l_mat, Vector3.ZERO)
	var omni_l := OmniLight3D.new()
	omni_l.light_color = Color("#ff2836")
	omni_l.light_energy = 2.6
	omni_l.omni_range = 9.0
	omni_l.shadow_enabled = false
	omni_l.visible = false
	omni_l.position = Vector3(0.0, 0.14, 0.0)
	sl_node.add_child(omni_l)
	out["siren_l"] = sl_node

	var sr_node := Node3D.new()
	sr_node.name = "SirenR"
	sr_node.position = Vector3(0.34, 0.04, 0.0)
	bar.add_child(sr_node)
	_add_box(sr_node, Vector3(0.46, 0.09, 0.20), siren_r_mat, Vector3.ZERO)
	var omni_r := OmniLight3D.new()
	omni_r.light_color = Color("#288aff")
	omni_r.light_energy = 2.6
	omni_r.omni_range = 9.0
	omni_r.shadow_enabled = false
	omni_r.visible = false
	omni_r.position = Vector3(0.0, 0.14, 0.0)
	sr_node.add_child(omni_r)
	out["siren_r"] = sr_node


static func _build_sculpted_boat_hull_meshes() -> Dictionary:
	if _shared_meshes.has("boat_hull_pack"):
		return _shared_meshes["boat_hull_pack"]

	# Stations along Z: [z, half_w, keel_y, chine_y, gunwale_y]
	var stations: Array = [
		[-2.95, 0.03, 0.08, 0.34, 0.72],
		[-2.30, 0.44, -0.32, 0.08, 0.70],
		[-1.40, 0.86, -0.40, -0.02, 0.66],
		[-0.30, 1.04, -0.42, -0.05, 0.64],
		[1.10, 1.06, -0.40, -0.05, 0.64],
		[2.65, 1.02, -0.36, -0.04, 0.64],
	]

	var st_upper := SurfaceTool.new()
	st_upper.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_lower := SurfaceTool.new()
	st_lower.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(stations.size() - 1):
		var s0: Array = stations[i]
		var s1: Array = stations[i + 1]
		var z0 := float(s0[0])
		var hw0 := float(s0[1])
		var k0 := float(s0[2])
		var c0 := float(s0[3])
		var g0 := float(s0[4])

		var z1 := float(s1[0])
		var hw1 := float(s1[1])
		var k1 := float(s1[2])
		var c1 := float(s1[3])
		var g1 := float(s1[4])

		# Lower V-hull (keel -> chine, both sides)
		var lk0 := Vector3(0.0, k0, z0)
		var lk1 := Vector3(0.0, k1, z1)
		var lc0_l := Vector3(-hw0, c0, z0)
		var lc1_l := Vector3(-hw1, c1, z1)
		var lc0_r := Vector3(hw0, c0, z0)
		var lc1_r := Vector3(hw1, c1, z1)
		_add_quad_flat(st_lower, lk0, lc0_l, lc1_l, lk1)
		_add_quad_flat(st_lower, lc0_r, lk0, lk1, lc1_r)

		# Upper hull topsides (chine -> gunwale)
		var lg0_l := Vector3(-hw0 * 0.96, g0, z0)
		var lg1_l := Vector3(-hw1 * 0.96, g1, z1)
		var lg0_r := Vector3(hw0 * 0.96, g0, z0)
		var lg1_r := Vector3(hw1 * 0.96, g1, z1)
		_add_quad_flat(st_upper, lc0_l, lg0_l, lg1_l, lc1_l)
		_add_quad_flat(st_upper, lg0_r, lc0_r, lc1_r, lg1_r)

		# Bow foredeck (first two segments, z <= -0.30)
		if i <= 1:
			_add_quad_flat(st_upper, lg0_l, lg0_r, lg1_r, lg1_l)

	# Stern transom (+Z outward)
	var st_back: Array = stations[stations.size() - 1]
	var zb := float(st_back[0])
	var hwb := float(st_back[1])
	var kb := float(st_back[2])
	var cb := float(st_back[3])
	var gb := float(st_back[4])
	_add_tri_flat(st_lower, Vector3(-hwb, cb, zb), Vector3(hwb, cb, zb), Vector3(0.0, kb, zb))
	_add_quad_flat(st_upper, Vector3(-hwb * 0.96, gb, zb), Vector3(hwb * 0.96, gb, zb), Vector3(hwb, cb, zb), Vector3(-hwb, cb, zb))

	var upper_mesh := st_upper.commit()
	var lower_mesh := st_lower.commit()
	var pack := {"upper": upper_mesh, "lower": lower_mesh}
	_shared_meshes["boat_hull_pack"] = pack
	return pack


static func _add_extruded_profile(parent: Node3D, profile_zy: PackedVector2Array, width: float, mat: Material, node_name: String = "") -> MeshInstance3D:
	var pts := profile_zy.duplicate()
	if Geometry2D.is_polygon_clockwise(pts):
		pts.reverse()

	var indices := Geometry2D.triangulate_polygon(pts)
	var hw := width * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Side caps (-X and +X)
	for i in range(0, indices.size(), 3):
		var p0 := pts[indices[i]]
		var p1 := pts[indices[i + 1]]
		var p2 := pts[indices[i + 2]]
		# Left face (-X outward)
		_add_tri_flat(st, Vector3(-hw, p0.y, p0.x), Vector3(-hw, p2.y, p2.x), Vector3(-hw, p1.y, p1.x))
		# Right face (+X outward)
		_add_tri_flat(st, Vector3(hw, p0.y, p0.x), Vector3(hw, p1.y, p1.x), Vector3(hw, p2.y, p2.x))

	# Perimeter quads
	var n := pts.size()
	for i in range(n):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		_add_quad_flat(
			st,
			Vector3(-hw, a.y, a.x),
			Vector3(-hw, b.y, b.x),
			Vector3(hw, b.y, b.x),
			Vector3(hw, a.y, a.x)
		)

	var mi := MeshInstance3D.new()
	if not node_name.is_empty():
		mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


static func _add_tri_flat(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var norm := (c - a).cross(b - a).normalized()
	if norm.length_squared() < 0.0001:
		norm = Vector3.UP
	st.set_normal(norm)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_normal(norm)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(b)
	st.set_normal(norm)
	st.set_uv(Vector2(0.5, 1.0))
	st.add_vertex(c)


static func _add_quad_flat(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_add_tri_flat(st, a, b, c)
	_add_tri_flat(st, a, c, d)


static func _build_smoke_particles(pos: Vector3) -> GPUParticles3D:
	var gp := GPUParticles3D.new()
	gp.name = "SmokeParticles"
	gp.position = pos
	gp.amount = 18
	gp.lifetime = 1.25
	gp.emitting = false
	gp.local_coords = false

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 1.0, 0.25)
	pm.spread = 24.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 2.8
	pm.gravity = Vector3(0.0, 1.2, 0.0)
	pm.damping_min = 0.6
	pm.damping_max = 1.2
	pm.scale_min = 0.55
	pm.scale_max = 1.45
	pm.color = Color(0.14, 0.14, 0.16, 0.62)
	gp.process_material = pm

	var puff := SphereMesh.new()
	puff.radius = 0.22
	puff.height = 0.44
	puff.radial_segments = 6
	puff.rings = 4
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.vertex_color_use_as_albedo = true
	smat.albedo_color = Color(0.18, 0.18, 0.20, 0.60)
	puff.material = smat
	gp.draw_pass_1 = puff
	return gp


static func _build_wake_particles(pos: Vector3) -> GPUParticles3D:
	var gp := GPUParticles3D.new()
	gp.name = "WakeParticles"
	gp.position = pos
	gp.amount = 28
	gp.lifetime = 0.85
	gp.emitting = false
	gp.local_coords = false

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.55, 0.05, 0.12)
	pm.direction = Vector3(0.0, 0.45, 1.0)
	pm.spread = 28.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 5.2
	pm.gravity = Vector3(0.0, -5.2, 0.0)
	pm.scale_min = 0.5
	pm.scale_max = 1.35
	pm.color = Color(0.88, 0.96, 1.0, 0.72)
	gp.process_material = pm

	var foam := SphereMesh.new()
	foam.radius = 0.18
	foam.height = 0.30
	foam.radial_segments = 6
	foam.rings = 4
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.vertex_color_use_as_albedo = true
	fmat.albedo_color = Color(0.92, 0.98, 1.0, 0.68)
	foam.material = fmat
	gp.draw_pass_1 = foam
	return gp


static func _add_box(parent: Node3D, sz: Vector3, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not node_name.is_empty():
		mi.name = node_name
	mi.mesh = _get_cached_box(sz)
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, rt: float, rb: float, h: float, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not node_name.is_empty():
		mi.name = node_name
	mi.mesh = _get_cached_cyl(rt, rb, h, 14)
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


static func _add_capsule(parent: Node3D, r: float, h: float, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not node_name.is_empty():
		mi.name = node_name
	var key := "cap_%.3f_%.3f" % [r, h]
	if not _shared_meshes.has(key):
		var cm := CapsuleMesh.new()
		cm.radius = r
		cm.height = maxf(h, r * 2.0 + 0.01)
		cm.radial_segments = 14
		cm.rings = 6
		_shared_meshes[key] = cm
	mi.mesh = _shared_meshes[key]
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


static func _get_cached_box(sz: Vector3) -> BoxMesh:
	var key := "box_%.3f_%.3f_%.3f" % [sz.x, sz.y, sz.z]
	if _shared_meshes.has(key):
		return _shared_meshes[key]
	var bm := BoxMesh.new()
	bm.size = sz
	_shared_meshes[key] = bm
	return bm


static func _get_cached_cyl(rt: float, rb: float, h: float, segs: int = 16) -> CylinderMesh:
	var key := "cyl_%.3f_%.3f_%.3f_%d" % [rt, rb, h, segs]
	if _shared_meshes.has(key):
		return _shared_meshes[key]
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	_shared_meshes[key] = cm
	return cm


static func _make_body_material(col: Color, is_matte: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if is_matte:
		mat.metallic = 0.22
		mat.roughness = 0.66
		mat.clearcoat_enabled = false
	else:
		mat.metallic = 0.48
		mat.roughness = 0.18
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.88
		mat.clearcoat_roughness = 0.08
	return mat


static func _make_emissive_lens_mat(albedo: Color, emissive: Color, energy: float, enabled: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = 0.14
	mat.metallic = 0.15
	mat.emission_enabled = enabled
	mat.emission = emissive
	mat.emission_energy_multiplier = energy
	return mat


static func _get_shared_mat(key: String) -> StandardMaterial3D:
	if _shared_mats.has(key):
		return _shared_mats[key]

	var pa := _get_proc_assets()
	var mat: StandardMaterial3D = null
	match key:
		"tire":
			mat = pa.get_material("tire_rubber") if pa != null else _make_simple_mat(Color("#17191d"), 0.88, 0.02)
		"chrome":
			mat = pa.get_material("chrome") if pa != null else _make_simple_mat(Color("#dce2e8"), 0.14, 0.94)
		"dark_metal":
			mat = pa.get_material("dark_metal") if pa != null else _make_simple_mat(Color("#2a313a"), 0.42, 0.80)
		"wood":
			mat = pa.get_material("wood_boardwalk") if pa != null else _make_simple_mat(Color("#8c6443"), 0.78, 0.0)
		"glass_tinted":
			mat = StandardMaterial3D.new()
			mat.albedo_color = Color(0.08, 0.14, 0.19, 0.48)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.metallic = 0.38
			mat.roughness = 0.07
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"trim_black":
			mat = _make_simple_mat(Color("#1a1e24"), 0.68, 0.12)
		"interior":
			mat = _make_simple_mat(Color("#20242a"), 0.82, 0.05)
		"seat_leather":
			mat = _make_simple_mat(Color("#2c2927"), 0.64, 0.04)
		"seat_ivory":
			mat = _make_simple_mat(Color("#ebe3d3"), 0.56, 0.02)
		_:
			mat = _make_simple_mat(Color("#cccccc"), 0.6, 0.1)

	_shared_mats[key] = mat
	return mat


static func _make_simple_mat(col: Color, rough: float, met: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	return m


static func _get_checker_material() -> StandardMaterial3D:
	if _shared_mats.has("taxi_checker"):
		return _shared_mats["taxi_checker"]
	var img := Image.create(64, 16, false, Image.FORMAT_RGBA8)
	for y in range(16):
		for x in range(64):
			var cell_x := x / 8
			var cell_y := y / 8
			var black := ((cell_x + cell_y) % 2) == 0
			img.set_pixel(x, y, Color("#151618") if black else Color("#f4f1e6"))
	var tex := ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.35
	_shared_mats["taxi_checker"] = m
	return m


static func _get_sign_mat(text: String, accent: Color, bg: Color, energy: float) -> StandardMaterial3D:
	var pa := _get_proc_assets()
	if pa != null and pa.has_method("make_sign_material"):
		return pa.make_sign_material(text, accent, bg, energy)
	return _make_emissive_lens_mat(accent, accent, energy, true)


static func _get_proc_assets() -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var rt := (ml as SceneTree).root
		if rt != null:
			return rt.get_node_or_null("ProcAssets")
	return null


static func _batch_static_chassis_meshes(chassis: Node3D, body_mat: StandardMaterial3D, out: Dictionary) -> void:
	var protected: Dictionary = {}
	for arr_key in ["headlights", "brakelights"]:
		var arr: Array = out.get(arr_key, [])
		for item in arr:
			if item is Node:
				protected[(item as Node).get_instance_id()] = true

	var body_st := SurfaceTool.new()
	body_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body_has_tris := false

	var detail_groups: Dictionary = {} # mat_iid -> { "mat": Material, "st": SurfaceTool }
	var to_free: Array[MeshInstance3D] = []

	for child in chassis.get_children():
		if not (child is MeshInstance3D):
			continue
		var mi := child as MeshInstance3D
		if protected.has(mi.get_instance_id()):
			continue
		var n := mi.name
		if (
			n.begins_with("Headlight")
			or n.begins_with("Brakelight")
			or n.begins_with("Ind")
			or n.begins_with("Siren")
			or n.begins_with("Steering")
			or n.begins_with("BoatHeadlight")
		):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		var mat: Material = mi.material_override
		if mat == null or mi.mesh == null or mi.mesh.get_surface_count() != 1:
			continue
		if not (mi.mesh is PrimitiveMesh):
			# Keep custom ArrayMesh sculpted shells untouched so their normals/winding remain exact
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mat == body_mat else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		if mat == body_mat:
			body_st.append_from(mi.mesh, 0, mi.transform)
			body_has_tris = true
			to_free.append(mi)
		else:
			var mid := mat.get_instance_id()
			if not detail_groups.has(mid):
				var dst := SurfaceTool.new()
				dst.begin(Mesh.PRIMITIVE_TRIANGLES)
				detail_groups[mid] = {"mat": mat, "st": dst}
			var entry: Dictionary = detail_groups[mid]
			(entry["st"] as SurfaceTool).append_from(mi.mesh, 0, mi.transform)
			to_free.append(mi)

	if body_has_tris:
		var b_mesh := ArrayMesh.new()
		body_st.set_material(body_mat)
		body_st.commit(b_mesh)
		var bmi := MeshInstance3D.new()
		bmi.name = "MergedChassisBody"
		bmi.mesh = b_mesh
		bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		chassis.add_child(bmi)

	if not detail_groups.is_empty():
		var d_mesh := ArrayMesh.new()
		for mid_key in detail_groups.keys():
			var entry: Dictionary = detail_groups[mid_key]
			var dst: SurfaceTool = entry["st"]
			dst.set_material(entry["mat"] as Material)
			dst.commit(d_mesh)
		var dmi := MeshInstance3D.new()
		dmi.name = "MergedChassisDetails"
		dmi.mesh = d_mesh
		dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chassis.add_child(dmi)

	for old_mi in to_free:
		chassis.remove_child(old_mi)
		old_mi.free()

