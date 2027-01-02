class_name HumanRig
extends Node3D

## Articulated anatomical 3D character rig built on a 19-bone Skeleton3D with
## BoneAttachment3D sculpted organic geometry, stylized hairstyles, outfits,
## armor vest toggle, weapon models, and smooth quaternion-blended poses.

const BONE_NAMES := [
	"Hips",
	"Spine",
	"Chest",
	"Neck",
	"Head",
	"Shoulder_L",
	"UpperArm_L",
	"Forearm_L",
	"Hand_L",
	"Shoulder_R",
	"UpperArm_R",
	"Forearm_R",
	"Hand_R",
	"Thigh_L",
	"Shin_L",
	"Foot_L",
	"Thigh_R",
	"Shin_R",
	"Foot_R",
]

const SKIN_TONES := [
	Color("#4c2e1c"),
	Color("#684027"),
	Color("#835436"),
	Color("#9f6a47"),
	Color("#b9815a"),
	Color("#cc946d"),
	Color("#d9a984"),
	Color("#e6bfa0"),
]

const DEFAULT_HAIR_COLORS := [
	Color("#191513"),
	Color("#291f19"),
	Color("#3c291d"),
	Color("#553927"),
	Color("#744d30"),
	Color("#946a40"),
	Color("#76736e"),
	Color("#cbc5bc"),
]

const EYE_COLORS := [
	Color("#3b281c"),
	Color("#563b22"),
	Color("#4a6246"),
	Color("#3e5d73"),
	Color("#6e572b"),
]

const HIPS_REST_Y := 0.95

static var _mesh_cache: Dictionary = {}
static var _shared_rig_mats: Dictionary = {}

var skeleton: Skeleton3D
var weapon_muzzle: Marker3D
var current_anim: String = "idle"
var role_id: String = "rafe"
var current_outfit_id: String = "coastal"
var current_hair_style: String = "Fade"
var current_hair_color: Color = Color("#231b16")
var current_weapon_id: String = "fists"

var _bone_idx: Dictionary = {}
var _attachments: Dictionary = {}
var _cur_rot: Dictionary = {}
var _tgt_rot: Dictionary = {}
var _cur_hips_offset: Vector3 = Vector3.ZERO
var _tgt_hips_offset: Vector3 = Vector3.ZERO

var _anim_time: float = 0.0
var _recoil_kick: float = 0.0
var _hit_timer: float = 0.0
var _hit_dir: Vector3 = Vector3.BACK
var _melee_side: float = 1.0
var _melee_phase_lock: float = 0.0
var _one_shot_action: String = ""
var _one_shot_timer: float = 0.0
var _is_female_build: bool = false
var _rig_height_scale: float = 1.0

# Materials updated cleanly on setup_character()
var _mat_skin: StandardMaterial3D
var _mat_top: StandardMaterial3D
var _mat_inner: StandardMaterial3D
var _mat_bottom: StandardMaterial3D
var _mat_shoe: StandardMaterial3D
var _mat_sole: StandardMaterial3D
var _mat_belt: StandardMaterial3D
var _mat_hair: StandardMaterial3D
var _mat_iris: StandardMaterial3D
var _mat_sclera: StandardMaterial3D
var _mat_pupil: StandardMaterial3D
var _mat_lip: StandardMaterial3D
var _mat_armor: StandardMaterial3D
var _mat_metal: StandardMaterial3D
var _mat_accent: StandardMaterial3D
var _mat_visor: StandardMaterial3D
var _slot_surfaces: Dictionary = {} # slot_key -> Array[Dictionary] { "mesh": ArrayMesh, "surf": int }
var _batched_meshes: Array[MeshInstance3D] = []

# Toggleable / customizable sub-groups
var _hair_groups: Dictionary = {}
var _headgear_groups: Dictionary = {}
var _facial_hair_node: Node3D
var _armor_node: Node3D
var _badge_node: Node3D
var _utility_belt_node: Node3D
var _tie_node: Node3D
var _watch_node: Node3D
var _sleeve_l_node: Node3D
var _sleeve_r_node: Node3D
var _cuff_l_node: Node3D
var _cuff_r_node: Node3D
var _weapon_mount: Node3D
var _weapon_models: Dictionary = {}
var _weapon_muzzles: Dictionary = {}
var _built: bool = false


func _ready() -> void:
	if not _built:
		_build_rig()
		setup_character(role_id, current_outfit_id, current_hair_style, current_hair_color)


func _ensure_built() -> void:
	if not _built:
		_build_rig()


func _build_rig() -> void:
	if _built:
		return
	_built = true

	_init_materials()

	skeleton = Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	add_child(skeleton)

	_add_bone("Hips", "", Vector3(0.0, HIPS_REST_Y, 0.0))
	_add_bone("Spine", "Hips", Vector3(0.0, 0.14, 0.0))
	_add_bone("Chest", "Spine", Vector3(0.0, 0.21, 0.0))
	_add_bone("Neck", "Chest", Vector3(0.0, 0.21, 0.0))
	_add_bone("Head", "Neck", Vector3(0.0, 0.10, 0.0))

	_add_bone("Shoulder_L", "Chest", Vector3(-0.070, 0.16, 0.0))
	_add_bone("UpperArm_L", "Shoulder_L", Vector3(-0.125, -0.01, 0.0))
	_add_bone("Forearm_L", "UpperArm_L", Vector3(0.0, -0.27, 0.0))
	_add_bone("Hand_L", "Forearm_L", Vector3(0.0, -0.25, 0.0))

	_add_bone("Shoulder_R", "Chest", Vector3(0.070, 0.16, 0.0))
	_add_bone("UpperArm_R", "Shoulder_R", Vector3(0.125, -0.01, 0.0))
	_add_bone("Forearm_R", "UpperArm_R", Vector3(0.0, -0.27, 0.0))
	_add_bone("Hand_R", "Forearm_R", Vector3(0.0, -0.25, 0.0))

	_add_bone("Thigh_L", "Hips", Vector3(-0.098, -0.03, 0.0))
	_add_bone("Shin_L", "Thigh_L", Vector3(0.0, -0.42, 0.0))
	_add_bone("Foot_L", "Shin_L", Vector3(0.0, -0.41, 0.0))

	_add_bone("Thigh_R", "Hips", Vector3(0.098, -0.03, 0.0))
	_add_bone("Shin_R", "Thigh_R", Vector3(0.0, -0.42, 0.0))
	_add_bone("Foot_R", "Shin_R", Vector3(0.0, -0.41, 0.0))

	skeleton.reset_bone_poses()

	for bname in BONE_NAMES:
		_cur_rot[bname] = Quaternion.IDENTITY
		_tgt_rot[bname] = Quaternion.IDENTITY
		var att := BoneAttachment3D.new()
		att.name = "Attach_" + bname
		att.bone_name = bname
		skeleton.add_child(att)
		_attachments[bname] = att

	_build_anatomy()
	_build_weapons()
	_batch_rig_static_meshes()
	set_armor_visible(false)
	set_weapon_visual("fists")


func _add_bone(bname: String, parent_name: String, offset: Vector3) -> void:
	var idx := skeleton.add_bone(bname)
	_bone_idx[bname] = idx
	if not parent_name.is_empty() and _bone_idx.has(parent_name):
		skeleton.set_bone_parent(idx, int(_bone_idx[parent_name]))
	skeleton.set_bone_rest(idx, Transform3D(Basis.IDENTITY, offset))


func _get_shared_rig_mat(key: String, col: Color, rough: float, met: float = 0.0, rim_amt: float = 0.0) -> StandardMaterial3D:
	if _shared_rig_mats.has(key):
		return _shared_rig_mats[key]
	var m := _make_std_mat(col, rough, met, rim_amt)
	_shared_rig_mats[key] = m
	return m


func _init_materials() -> void:
	_mat_skin = _get_shared_rig_mat("slot_skin_default", Color("#c68e68"), 0.58, 0.0, 0.14)
	_mat_top = _get_shared_rig_mat("slot_top_default", Color("#e6dfd1"), 0.80, 0.02)
	_mat_inner = _get_shared_rig_mat("slot_inner_default", Color("#f2efe9"), 0.82, 0.0)
	_mat_bottom = _get_shared_rig_mat("slot_bottom_default", Color("#7a6d5c"), 0.82, 0.02)
	_mat_shoe = _get_shared_rig_mat("slot_shoe_default", Color("#eceae4"), 0.55, 0.04)
	_mat_sole = _get_shared_rig_mat("slot_sole_default", Color("#d5cfc3"), 0.85, 0.0)
	_mat_belt = _get_shared_rig_mat("belt", Color("#38261a"), 0.45, 0.06)
	_mat_hair = _get_shared_rig_mat("slot_hair_default", Color("#231b16"), 0.68, 0.05)
	_mat_iris = _get_shared_rig_mat("slot_iris_default", Color("#543b24"), 0.16, 0.08)
	_mat_sclera = _get_shared_rig_mat("sclera", Color("#f7f6f2"), 0.18, 0.0)
	_mat_pupil = _get_shared_rig_mat("pupil", Color("#121215"), 0.08, 0.1)
	_mat_lip = _get_shared_rig_mat("slot_lip_default", Color("#9f6258"), 0.50, 0.02)
	_mat_armor = _get_shared_rig_mat("armor", Color("#212730"), 0.64, 0.12)
	_mat_metal = _get_shared_rig_mat("metal", Color("#c4b27a"), 0.28, 0.82)
	_mat_accent = _get_shared_rig_mat("slot_accent_default", Color("#4c717a"), 0.72, 0.05)
	_mat_visor = _get_shared_rig_mat("visor", Color("#1a2430"), 0.12, 0.35)


func _make_std_mat(col: Color, rough: float, met: float = 0.0, rim_amt: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	if rim_amt > 0.0:
		m.rim_enabled = true
		m.rim = rim_amt
		m.rim_tint = 0.35
	return m


func _cached_sphere(radius: float, radial_segs: int = 10, rings: int = 6) -> SphereMesh:
	var rsegs := mini(radial_segs, 10)
	var rgs := mini(rings, 6)
	var key := "s_%.4f_%d_%d" % [radius, rsegs, rgs]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = rsegs
	m.rings = rgs
	_mesh_cache[key] = m
	return m


func _cached_capsule(radius: float, height: float, radial_segs: int = 8, rings: int = 4) -> CapsuleMesh:
	var rsegs := mini(radial_segs, 8)
	var rgs := mini(rings, 4)
	var key := "c_%.4f_%.4f_%d_%d" % [radius, height, rsegs, rgs]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = maxf(height, radius * 2.0 + 0.002)
	m.radial_segments = rsegs
	m.rings = rgs
	_mesh_cache[key] = m
	return m


func _cached_cyl(r_top: float, r_bot: float, height: float, radial_segs: int = 10) -> CylinderMesh:
	var rsegs := mini(radial_segs, 10)
	var key := "y_%.4f_%.4f_%.4f_%d" % [r_top, r_bot, height, rsegs]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = height
	m.radial_segments = rsegs
	m.rings = 1
	_mesh_cache[key] = m
	return m


func _add_part(
	parent: Node3D,
	mesh: Mesh,
	mat: Material,
	pos: Vector3,
	rot_deg: Vector3 = Vector3.ZERO,
	scl: Vector3 = Vector3.ONE,
	pname: String = ""
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not pname.is_empty():
		mi.name = pname
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _build_anatomy() -> void:
	# 1. HIPS / PELVIS
	var hips: BoneAttachment3D = _attachments["Hips"]
	_add_part(hips, _cached_sphere(0.145, 18, 12), _mat_bottom, Vector3(0.0, 0.015, 0.0), Vector3.ZERO, Vector3(1.06, 0.80, 0.78), "Pelvis")
	_add_part(hips, _cached_sphere(0.075, 14, 10), _mat_bottom, Vector3(-0.056, -0.015, 0.032), Vector3.ZERO, Vector3(0.95, 1.0, 0.90), "Glute_L")
	_add_part(hips, _cached_sphere(0.075, 14, 10), _mat_bottom, Vector3(0.056, -0.015, 0.032), Vector3.ZERO, Vector3(0.95, 1.0, 0.90), "Glute_R")
	_add_part(hips, _cached_cyl(0.148, 0.154, 0.034, 18), _mat_belt, Vector3(0.0, 0.082, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 0.73), "Belt")
	_add_part(hips, _cached_cyl(0.020, 0.020, 0.012, 12), _mat_metal, Vector3(0.0, 0.082, -0.109), Vector3(90.0, 0.0, 0.0), Vector3(1.3, 1.0, 0.85), "BeltBuckle")

	_utility_belt_node = Node3D.new()
	_utility_belt_node.name = "UtilityBelt"
	hips.add_child(_utility_belt_node)
	_add_part(_utility_belt_node, _cached_capsule(0.022, 0.070), _mat_armor, Vector3(-0.145, 0.068, -0.01), Vector3(0.0, 0.0, 10.0), Vector3(0.8, 1.0, 1.1))
	_add_part(_utility_belt_node, _cached_capsule(0.022, 0.075), _mat_armor, Vector3(0.148, 0.060, -0.01), Vector3(0.0, 0.0, -8.0), Vector3(0.8, 1.0, 1.15))
	_add_part(_utility_belt_node, _cached_capsule(0.020, 0.085), _mat_armor, Vector3(0.0, 0.070, 0.112), Vector3(0.0, 0.0, 90.0), Vector3(1.0, 1.0, 0.85))
	_utility_belt_node.visible = false

	# 2. SPINE / WAIST
	var spine: BoneAttachment3D = _attachments["Spine"]
	_add_part(spine, _cached_cyl(0.148, 0.136, 0.23, 18), _mat_top, Vector3(0.0, 0.10, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 0.72), "Waist")
	_add_part(spine, _cached_sphere(0.136, 16, 10), _mat_top, Vector3(0.0, 0.01, 0.0), Vector3.ZERO, Vector3(1.0, 0.65, 0.73), "WaistTuck")

	# 3. CHEST / RIBCAGE + COLLAR + ARMOR
	var chest: BoneAttachment3D = _attachments["Chest"]
	_add_part(chest, _cached_cyl(0.175, 0.146, 0.24, 18), _mat_top, Vector3(0.0, 0.10, 0.0), Vector3.ZERO, Vector3(1.02, 1.0, 0.68), "Ribcage")
	_add_part(chest, _cached_sphere(0.168, 18, 12), _mat_top, Vector3(0.0, 0.165, -0.005), Vector3.ZERO, Vector3(1.08, 0.60, 0.70), "UpperChest")
	_add_part(chest, _cached_sphere(0.095, 14, 10), _mat_inner, Vector3(0.0, 0.185, -0.036), Vector3(-16.0, 0.0, 0.0), Vector3(0.82, 0.65, 0.75), "InnerShirtV")
	_add_part(chest, _cached_cyl(0.072, 0.088, 0.042, 16), _mat_top, Vector3(0.0, 0.215, 0.004), Vector3.ZERO, Vector3(1.05, 1.0, 0.96), "Collar")

	_tie_node = Node3D.new()
	_tie_node.name = "TieAndBadge"
	chest.add_child(_tie_node)
	_add_part(_tie_node, _cached_cyl(0.014, 0.022, 0.19, 10), _mat_accent, Vector3(0.0, 0.11, -0.108), Vector3(-6.0, 0.0, 0.0), Vector3(1.0, 1.0, 0.45))
	_tie_node.visible = false

	_badge_node = Node3D.new()
	_badge_node.name = "ChestBadge"
	chest.add_child(_badge_node)
	_add_part(_badge_node, _cached_cyl(0.019, 0.019, 0.008, 12), _mat_metal, Vector3(-0.078, 0.145, -0.114), Vector3(84.0, 0.0, 10.0), Vector3(0.85, 1.0, 1.1))
	_badge_node.visible = false

	# Tactical Ballistic Armor Vest
	_armor_node = Node3D.new()
	_armor_node.name = "ArmorVest"
	chest.add_child(_armor_node)
	_add_part(_armor_node, _cached_cyl(0.178, 0.152, 0.21, 18), _mat_armor, Vector3(0.0, 0.098, 0.0), Vector3.ZERO, Vector3(1.02, 1.0, 0.70), "VestCore")
	_add_part(_armor_node, _cached_capsule(0.076, 0.17, 14, 8), _mat_armor, Vector3(0.0, 0.105, -0.062), Vector3(0.0, 0.0, 0.0), Vector3(1.22, 1.0, 0.44), "FrontPlate")
	_add_part(_armor_node, _cached_capsule(0.076, 0.17, 14, 8), _mat_armor, Vector3(0.0, 0.105, 0.062), Vector3(0.0, 0.0, 0.0), Vector3(1.20, 1.0, 0.44), "BackPlate")
	_add_part(_armor_node, _cached_capsule(0.025, 0.10, 10, 6), _mat_armor, Vector3(-0.102, 0.192, -0.005), Vector3(86.0, 0.0, 14.0), Vector3(1.05, 1.0, 0.58), "Strap_L")
	_add_part(_armor_node, _cached_capsule(0.025, 0.10, 10, 6), _mat_armor, Vector3(0.102, 0.192, -0.005), Vector3(86.0, 0.0, -14.0), Vector3(1.05, 1.0, 0.58), "Strap_R")

	# 4. NECK
	var neck: BoneAttachment3D = _attachments["Neck"]
	_add_part(neck, _cached_cyl(0.052, 0.062, 0.125, 14), _mat_skin, Vector3(0.0, 0.050, 0.004), Vector3.ZERO, Vector3(0.95, 1.0, 0.95), "NeckGeo")

	# 5. HEAD + SCULPTED FACE + HAIRSTYLES + HEADGEAR
	var head: BoneAttachment3D = _attachments["Head"]
	_add_part(head, _cached_sphere(0.095, 20, 14), _mat_skin, Vector3(0.0, 0.078, 0.006), Vector3.ZERO, Vector3(0.95, 1.12, 1.04), "Cranium")
	_add_part(head, _cached_sphere(0.078, 18, 12), _mat_skin, Vector3(0.0, 0.032, -0.022), Vector3(-14.0, 0.0, 0.0), Vector3(0.84, 0.88, 0.94), "Jaw")
	_add_part(head, _cached_sphere(0.036, 14, 10), _mat_skin, Vector3(0.0, -0.008, -0.064), Vector3.ZERO, Vector3(0.95, 0.78, 0.86), "Chin")
	# Cheekbones
	_add_part(head, _cached_sphere(0.028, 12, 8), _mat_skin, Vector3(-0.044, 0.056, -0.065), Vector3.ZERO, Vector3(0.95, 0.82, 0.85), "Cheek_L")
	_add_part(head, _cached_sphere(0.028, 12, 8), _mat_skin, Vector3(0.044, 0.056, -0.065), Vector3.ZERO, Vector3(0.95, 0.82, 0.85), "Cheek_R")
	# Ears
	_add_part(head, _cached_sphere(0.020, 12, 8), _mat_skin, Vector3(-0.090, 0.070, 0.008), Vector3(0.0, 0.0, 10.0), Vector3(0.45, 1.40, 0.95), "Ear_L")
	_add_part(head, _cached_sphere(0.020, 12, 8), _mat_skin, Vector3(0.090, 0.070, 0.008), Vector3(0.0, 0.0, -10.0), Vector3(0.45, 1.40, 0.95), "Ear_R")
	# Eyes (Sclera + Iris + Pupil + Brows)
	for side in [-1.0, 1.0]:
		var sx: float = 0.032 * side
		var tag := "L" if side < 0.0 else "R"
		_add_part(head, _cached_sphere(0.0145, 12, 10), _mat_sclera, Vector3(sx, 0.080, -0.082), Vector3.ZERO, Vector3(1.12, 0.84, 0.78), "Sclera_" + tag)
		_add_part(head, _cached_sphere(0.0086, 12, 8), _mat_iris, Vector3(sx, 0.080, -0.090), Vector3.ZERO, Vector3(1.0, 1.0, 0.55), "Iris_" + tag)
		_add_part(head, _cached_sphere(0.0046, 10, 8), _mat_pupil, Vector3(sx, 0.080, -0.0935), Vector3.ZERO, Vector3(1.0, 1.0, 0.45), "Pupil_" + tag)
		_add_part(head, _cached_capsule(0.0052, 0.032, 10, 4), _mat_hair, Vector3(sx * 1.05, 0.102, -0.084), Vector3(0.0, 12.0 * side, 90.0 - 7.0 * side), Vector3(0.85, 1.0, 0.75), "Brow_" + tag)
	# Nose & Lips
	_add_part(head, _cached_capsule(0.0078, 0.028, 10, 4), _mat_skin, Vector3(0.0, 0.062, -0.095), Vector3(-22.0, 0.0, 0.0), Vector3(0.9, 1.0, 1.05), "NoseBridge")
	_add_part(head, _cached_sphere(0.0102, 12, 8), _mat_skin, Vector3(0.0, 0.050, -0.102), Vector3.ZERO, Vector3(1.12, 0.82, 0.96), "NoseTip")
	_add_part(head, _cached_capsule(0.0052, 0.028, 10, 4), _mat_lip, Vector3(0.0, 0.024, -0.093), Vector3(0.0, 0.0, 90.0), Vector3(0.82, 1.0, 0.82), "UpperLip")
	_add_part(head, _cached_capsule(0.0058, 0.024, 10, 4), _mat_lip, Vector3(0.0, 0.017, -0.091), Vector3(0.0, 0.0, 90.0), Vector3(0.90, 1.0, 0.85), "LowerLip")

	# Subtle Stubble / Facial Hair Layer
	_facial_hair_node = Node3D.new()
	_facial_hair_node.name = "Stubble"
	head.add_child(_facial_hair_node)
	_add_part(_facial_hair_node, _cached_sphere(0.075, 16, 10), _mat_hair, Vector3(0.0, 0.023, -0.024), Vector3(-14.0, 0.0, 0.0), Vector3(0.86, 0.72, 0.94))
	_facial_hair_node.visible = false

	_build_hairstyles(head)
	_build_headgear(head)

	# 6. ARMS & HANDS (Left & Right)
	for side_str in ["L", "R"]:
		var s: float = -1.0 if side_str == "L" else 1.0
		var uarm: BoneAttachment3D = _attachments["UpperArm_" + side_str]
		var farm: BoneAttachment3D = _attachments["Forearm_" + side_str]
		var hand: BoneAttachment3D = _attachments["Hand_" + side_str]

		# Deltoid shoulder + bicep/tricep + sleeve overlay
		_add_part(uarm, _cached_sphere(0.056, 14, 10), _mat_top, Vector3(0.0, -0.012, 0.0), Vector3.ZERO, Vector3(1.0, 1.06, 0.96), "Deltoid_" + side_str)
		_add_part(uarm, _cached_capsule(0.044, 0.27, 14, 6), _mat_skin, Vector3(0.0, -0.135, 0.0), Vector3.ZERO, Vector3(0.96, 1.0, 1.02), "UpperArmSkin_" + side_str)
		var sleeve_short := _add_part(uarm, _cached_cyl(0.054, 0.049, 0.14, 14), _mat_top, Vector3(0.0, -0.068, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 1.02), "ShortSleeve_" + side_str)
		var sleeve_long := _add_part(uarm, _cached_cyl(0.048, 0.044, 0.15, 14), _mat_top, Vector3(0.0, -0.200, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 1.02), "LongUpperSleeve_" + side_str)
		if side_str == "L":
			_sleeve_l_node = sleeve_long
		else:
			_sleeve_r_node = sleeve_long
		sleeve_short.visible = true

		# Elbow + Tapered Forearm + Long-Sleeve Cuff
		_add_part(farm, _cached_sphere(0.040, 12, 8), _mat_skin, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector3(0.95, 1.0, 0.95), "Elbow_" + side_str)
		_add_part(farm, _cached_cyl(0.040, 0.029, 0.245, 14), _mat_skin, Vector3(0.0, -0.122, 0.0), Vector3.ZERO, Vector3(0.94, 1.0, 1.04), "ForearmSkin_" + side_str)
		var cuff := _add_part(farm, _cached_cyl(0.044, 0.034, 0.225, 14), _mat_top, Vector3(0.0, -0.112, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 1.05), "ForearmSleeve_" + side_str)
		if side_str == "L":
			_cuff_l_node = cuff
		else:
			_cuff_r_node = cuff

		# Articulated Hand with sculpted Palm, Curled Fingers, and Thumb Silhouette
		_add_part(hand, _cached_sphere(0.036, 12, 10), _mat_skin, Vector3(0.0, -0.040, 0.0), Vector3.ZERO, Vector3(0.58, 1.15, 0.92), "Palm_" + side_str)
		_add_part(hand, _cached_capsule(0.018, 0.068, 12, 6), _mat_skin, Vector3(-0.004 * s, -0.088, -0.004), Vector3(14.0, 0.0, -4.0 * s), Vector3(0.70, 1.0, 1.28), "Fingers_" + side_str)
		_add_part(hand, _cached_capsule(0.010, 0.046, 10, 4), _mat_skin, Vector3(-0.016 * s, -0.046, -0.028), Vector3(36.0, 0.0, -24.0 * s), Vector3(0.92, 1.0, 0.92), "Thumb_" + side_str)

		if side_str == "L":
			_watch_node = Node3D.new()
			_watch_node.name = "WristWatch"
			farm.add_child(_watch_node)
			_add_part(_watch_node, _cached_cyl(0.032, 0.032, 0.016, 12), _mat_metal, Vector3(0.0, -0.228, 0.0), Vector3.ZERO, Vector3(0.98, 1.0, 1.08))
		else:
			_weapon_mount = Node3D.new()
			_weapon_mount.name = "WeaponMount"
			_weapon_mount.position = Vector3(-0.006, -0.064, -0.026)
			hand.add_child(_weapon_mount)

	# 7. LEGS & FEET (Left & Right, soles strictly flush at y=0)
	for side_str in ["L", "R"]:
		var thigh: BoneAttachment3D = _attachments["Thigh_" + side_str]
		var shin: BoneAttachment3D = _attachments["Shin_" + side_str]
		var foot: BoneAttachment3D = _attachments["Foot_" + side_str]

		# Hip joint + Tapered Thigh
		_add_part(thigh, _cached_sphere(0.068, 14, 10), _mat_bottom, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector3(0.96, 1.0, 1.04), "HipJoint_" + side_str)
		_add_part(thigh, _cached_cyl(0.072, 0.053, 0.42, 16), _mat_bottom, Vector3(0.0, -0.21, 0.0), Vector3.ZERO, Vector3(0.96, 1.0, 1.04), "ThighGeo_" + side_str)

		# Knee + Sculpted Calf + Tapered Shin
		_add_part(shin, _cached_sphere(0.052, 14, 10), _mat_bottom, Vector3(0.0, 0.0, -0.003), Vector3.ZERO, Vector3(0.95, 1.0, 1.02), "Knee_" + side_str)
		_add_part(shin, _cached_sphere(0.056, 14, 10), _mat_bottom, Vector3(0.0, -0.135, 0.012), Vector3.ZERO, Vector3(0.92, 1.95, 1.04), "Calf_" + side_str)
		_add_part(shin, _cached_cyl(0.050, 0.037, 0.40, 14), _mat_bottom, Vector3(0.0, -0.205, 0.0), Vector3.ZERO, Vector3(0.96, 1.0, 1.02), "ShinGeo_" + side_str)

		# Detailed Sneaker/Boot grounded at foot local y = -0.09 (world y = 0.00)
		_add_part(foot, _cached_sphere(0.044, 14, 10), _mat_shoe, Vector3(0.0, -0.028, 0.014), Vector3.ZERO, Vector3(0.92, 1.05, 1.18), "ShoeHeel_" + side_str)
		_add_part(foot, _cached_capsule(0.042, 0.145, 14, 6), _mat_shoe, Vector3(0.0, -0.054, -0.046), Vector3(90.0, 0.0, 0.0), Vector3(1.02, 1.0, 0.66), "ShoeUpper_" + side_str)
		_add_part(foot, _cached_cyl(0.046, 0.048, 0.020, 16), _mat_sole, Vector3(0.0, -0.080, -0.046), Vector3.ZERO, Vector3(1.0, 1.0, 2.35), "ShoeSole_" + side_str)
		_add_part(foot, _cached_cyl(0.045, 0.045, 0.010, 16), _mat_accent, Vector3(0.0, -0.068, -0.046), Vector3.ZERO, Vector3(1.01, 1.0, 2.32), "ShoeStripe_" + side_str)


func _build_hairstyles(head: BoneAttachment3D) -> void:
	# 1. Fade: short tapered sides/back + fuller sculpted crown wave
	var fade := Node3D.new()
	fade.name = "Hair_Fade"
	head.add_child(fade)
	_add_part(fade, _cached_sphere(0.095, 18, 12), _mat_hair, Vector3(0.0, 0.092, 0.012), Vector3.ZERO, Vector3(0.97, 1.04, 1.04))
	_add_part(fade, _cached_capsule(0.048, 0.11, 14, 6), _mat_hair, Vector3(0.0, 0.158, -0.012), Vector3(82.0, 0.0, 0.0), Vector3(1.18, 1.0, 0.68))
	_add_part(fade, _cached_sphere(0.052, 14, 10), _mat_hair, Vector3(0.012, 0.155, -0.048), Vector3(-18.0, 0.0, 0.0), Vector3(1.12, 0.66, 0.85))
	_hair_groups["fade"] = fade

	# 2. Swept: layered swept-back medium volume with side part
	var swept := Node3D.new()
	swept.name = "Hair_Swept"
	head.add_child(swept)
	_add_part(swept, _cached_sphere(0.099, 18, 12), _mat_hair, Vector3(0.0, 0.094, 0.014), Vector3.ZERO, Vector3(1.0, 1.06, 1.08))
	_add_part(swept, _cached_capsule(0.046, 0.145, 14, 6), _mat_hair, Vector3(-0.024, 0.158, 0.004), Vector3(72.0, -14.0, 0.0), Vector3(1.08, 1.0, 0.72))
	_add_part(swept, _cached_capsule(0.044, 0.140, 14, 6), _mat_hair, Vector3(0.032, 0.154, 0.006), Vector3(70.0, 16.0, 0.0), Vector3(1.0, 1.0, 0.70))
	_add_part(swept, _cached_capsule(0.040, 0.11, 12, 6), _mat_hair, Vector3(0.0, 0.088, 0.090), Vector3(16.0, 0.0, 0.0), Vector3(1.45, 1.0, 0.62))
	_hair_groups["swept"] = swept

	# 3. Bob: sculpted chin-length curved bob framing face & nape
	var bob := Node3D.new()
	bob.name = "Hair_Bob"
	head.add_child(bob)
	_add_part(bob, _cached_sphere(0.102, 18, 12), _mat_hair, Vector3(0.0, 0.095, 0.014), Vector3.ZERO, Vector3(1.04, 1.08, 1.08))
	_add_part(bob, _cached_capsule(0.040, 0.155, 14, 6), _mat_hair, Vector3(-0.082, 0.068, 0.004), Vector3(6.0, 0.0, -10.0), Vector3(0.75, 1.0, 1.28))
	_add_part(bob, _cached_capsule(0.040, 0.155, 14, 6), _mat_hair, Vector3(0.082, 0.068, 0.004), Vector3(6.0, 0.0, 10.0), Vector3(0.75, 1.0, 1.28))
	_add_part(bob, _cached_capsule(0.056, 0.135, 14, 6), _mat_hair, Vector3(0.0, 0.065, 0.078), Vector3(12.0, 0.0, 0.0), Vector3(1.55, 1.0, 0.72))
	_add_part(bob, _cached_capsule(0.032, 0.095, 12, 6), _mat_hair, Vector3(0.025, 0.148, -0.055), Vector3(-28.0, 18.0, -72.0), Vector3(0.65, 1.0, 0.85))
	_hair_groups["bob"] = bob

	# 4. Buzz: tight close-cropped cranial cap
	var buzz := Node3D.new()
	buzz.name = "Hair_Buzz"
	head.add_child(buzz)
	_add_part(buzz, _cached_sphere(0.095, 18, 12), _mat_hair, Vector3(0.0, 0.089, 0.010), Vector3.ZERO, Vector3(0.96, 1.05, 1.04))
	_hair_groups["buzz"] = buzz


func _build_headgear(head: BoneAttachment3D) -> void:
	# Police peaked cap
	var pol := Node3D.new()
	pol.name = "Headgear_Police"
	head.add_child(pol)
	_add_part(pol, _cached_cyl(0.114, 0.100, 0.072, 18), _mat_top, Vector3(0.0, 0.155, 0.006), Vector3(-8.0, 0.0, 0.0), Vector3(1.02, 1.0, 1.08))
	_add_part(pol, _cached_cyl(0.102, 0.102, 0.018, 18), _mat_belt, Vector3(0.0, 0.125, 0.002), Vector3(-8.0, 0.0, 0.0), Vector3(1.02, 1.0, 1.08))
	_add_part(pol, _cached_cyl(0.086, 0.090, 0.010, 14), _mat_belt, Vector3(0.0, 0.114, -0.068), Vector3(12.0, 0.0, 0.0), Vector3(1.0, 1.0, 0.85))
	_add_part(pol, _cached_cyl(0.014, 0.014, 0.008, 10), _mat_metal, Vector3(0.0, 0.156, -0.102), Vector3(82.0, 0.0, 0.0))
	pol.visible = false
	_headgear_groups["police"] = pol

	# SWAT tactical helmet + ballistic visor
	var swat := Node3D.new()
	swat.name = "Headgear_SWAT"
	head.add_child(swat)
	_add_part(swat, _cached_sphere(0.114, 18, 12), _mat_armor, Vector3(0.0, 0.102, 0.008), Vector3.ZERO, Vector3(1.02, 0.96, 1.08))
	_add_part(swat, _cached_capsule(0.036, 0.125, 12, 6), _mat_visor, Vector3(0.0, 0.084, -0.082), Vector3(0.0, 0.0, 90.0), Vector3(0.75, 1.0, 0.82))
	swat.visible = false
	_headgear_groups["swat"] = swat


func _build_weapons() -> void:
	var gun_dark := _get_shared_rig_mat("gun_dark", Color("#23272d"), 0.34, 0.72)
	var gun_steel := _get_shared_rig_mat("gun_steel", Color("#545b64"), 0.28, 0.85)
	var gun_grip := _get_shared_rig_mat("gun_grip", Color("#1a1c20"), 0.76, 0.06)
	var gun_wood := _get_shared_rig_mat("gun_wood", Color("#583924"), 0.62, 0.04)

	# Pistol (pointed along +Y downward relative to Hand_R? Wait: in resting pose Hand_R hangs down -Y,
	# and when aiming forward, UpperArm_R rotates +90deg around X so local -Y becomes world -Z (forward!),
	# and local -Z becomes world +Y (up)! Let's align the barrel along -Y (with top sight toward -Z)
	# so in natural grip when arm aims +90X forward, barrel points cleanly forward -Z and top sight points UP +Y!)
	# Let's verify: Basis(Vector3.RIGHT, +PI/2):
	# local (0, -1, 0) -> (0, 0, -1) (WORLD FORWARD!)
	# local (0, 0, -1) -> (0, +1, 0) (WORLD UP!)
	# local (+1, 0, 0) -> (+1, 0, 0) (WORLD RIGHT!)
	# YES!! Aligning barrel along local -Y and top rail along local -Z makes every firearm sit NATURALLY in Hand_R!
	var pistol := Node3D.new()
	pistol.name = "Weapon_pistol"
	_weapon_mount.add_child(pistol)
	_add_part(pistol, _cached_capsule(0.015, 0.16, 10, 4), gun_dark, Vector3(0.0, -0.070, -0.032), Vector3.ZERO, Vector3(0.82, 1.0, 1.15))
	_add_part(pistol, _cached_cyl(0.008, 0.008, 0.17, 10), gun_steel, Vector3(0.0, -0.076, -0.030))
	_add_part(pistol, _cached_capsule(0.014, 0.088, 10, 4), gun_grip, Vector3(0.0, -0.004, 0.004), Vector3(106.0, 0.0, 0.0), Vector3(0.85, 1.0, 1.15))
	var m_pistol := Marker3D.new()
	m_pistol.position = Vector3(0.0, -0.165, -0.032)
	pistol.add_child(m_pistol)
	_weapon_models["pistol"] = pistol
	_weapon_muzzles["pistol"] = m_pistol

	# SMG
	var smg := Node3D.new()
	smg.name = "Weapon_smg"
	_weapon_mount.add_child(smg)
	_add_part(smg, _cached_capsule(0.021, 0.28, 12, 4), gun_dark, Vector3(0.0, -0.085, -0.034), Vector3.ZERO, Vector3(0.86, 1.0, 1.32))
	_add_part(smg, _cached_cyl(0.010, 0.010, 0.16, 10), gun_steel, Vector3(0.0, -0.245, -0.030))
	_add_part(smg, _cached_capsule(0.014, 0.095, 10, 4), gun_grip, Vector3(0.0, -0.002, 0.005), Vector3(104.0, 0.0, 0.0))
	_add_part(smg, _cached_capsule(0.012, 0.140, 10, 4), gun_steel, Vector3(0.0, -0.105, 0.040), Vector3(82.0, 0.0, 0.0), Vector3(0.85, 1.0, 1.05))
	_add_part(smg, _cached_capsule(0.012, 0.068, 10, 4), gun_grip, Vector3(0.0, -0.175, 0.016), Vector3(90.0, 0.0, 0.0))
	var m_smg := Marker3D.new()
	m_smg.position = Vector3(0.0, -0.330, -0.030)
	smg.add_child(m_smg)
	_weapon_models["smg"] = smg
	_weapon_muzzles["smg"] = m_smg

	# Rifle
	var rifle := Node3D.new()
	rifle.name = "Weapon_rifle"
	_weapon_mount.add_child(rifle)
	_add_part(rifle, _cached_capsule(0.022, 0.38, 12, 4), gun_dark, Vector3(0.0, -0.110, -0.034), Vector3.ZERO, Vector3(0.85, 1.0, 1.35))
	_add_part(rifle, _cached_cyl(0.009, 0.009, 0.28, 10), gun_steel, Vector3(0.0, -0.350, -0.032))
	_add_part(rifle, _cached_capsule(0.014, 0.095, 10, 4), gun_grip, Vector3(0.0, -0.004, 0.005), Vector3(106.0, 0.0, 0.0))
	_add_part(rifle, _cached_capsule(0.014, 0.140, 10, 4), gun_dark, Vector3(0.0, -0.125, 0.045), Vector3(72.0, 0.0, 0.0), Vector3(0.82, 1.0, 1.15))
	_add_part(rifle, _cached_capsule(0.020, 0.180, 10, 4), gun_grip, Vector3(0.0, 0.100, -0.024), Vector3.ZERO, Vector3(0.76, 1.0, 1.45))
	_add_part(rifle, _cached_cyl(0.014, 0.014, 0.085, 10), gun_steel, Vector3(0.0, -0.090, -0.072))
	var m_rifle := Marker3D.new()
	m_rifle.position = Vector3(0.0, -0.495, -0.032)
	rifle.add_child(m_rifle)
	_weapon_models["rifle"] = rifle
	_weapon_muzzles["rifle"] = m_rifle

	# Shotgun
	var shotgun := Node3D.new()
	shotgun.name = "Weapon_shotgun"
	_weapon_mount.add_child(shotgun)
	_add_part(shotgun, _cached_capsule(0.022, 0.26, 12, 4), gun_dark, Vector3(0.0, -0.070, -0.032), Vector3.ZERO, Vector3(0.88, 1.0, 1.32))
	_add_part(shotgun, _cached_cyl(0.012, 0.012, 0.42, 12), gun_steel, Vector3(0.0, -0.295, -0.040))
	_add_part(shotgun, _cached_cyl(0.010, 0.010, 0.36, 10), gun_dark, Vector3(0.0, -0.265, -0.016))
	_add_part(shotgun, _cached_capsule(0.018, 0.130, 10, 4), gun_wood, Vector3(0.0, -0.220, -0.014))
	_add_part(shotgun, _cached_capsule(0.021, 0.200, 10, 4), gun_wood, Vector3(0.0, 0.105, -0.012), Vector3(10.0, 0.0, 0.0), Vector3(0.80, 1.0, 1.38))
	var m_shotgun := Marker3D.new()
	m_shotgun.position = Vector3(0.0, -0.505, -0.040)
	shotgun.add_child(m_shotgun)
	_weapon_models["shotgun"] = shotgun
	_weapon_muzzles["shotgun"] = m_shotgun

	weapon_muzzle = m_pistol


func setup_character(
	role: String = "rafe",
	outfit_id: String = "",
	hair_style: String = "",
	hair_color: Variant = null
) -> void:
	_ensure_built()
	role_id = role.to_lower()
	var seed_val: int = absi(get_instance_id()) % 9973
	if not outfit_id.is_empty():
		seed_val = (seed_val + absi(outfit_id.hash())) % 9973

	var chosen_outfit := outfit_id.to_lower()
	var chosen_hair := hair_style
	var resolved_hair_col := Color("#231b16")
	var skin_col: Color = SKIN_TONES[seed_val % SKIN_TONES.size()]
	var iris_col: Color = EYE_COLORS[seed_val % EYE_COLORS.size()]
	var show_stubble := false
	var show_long_sleeves := false
	var show_tie := false
	var show_badge := false
	var show_utility_belt := false
	var show_watch := true
	var headgear_key := ""
	var armor_on := false

	_is_female_build = false
	_rig_height_scale = 1.0

	match role_id:
		"rafe":
			skin_col = Color("#c98f68")
			iris_col = Color("#5a4025")
			if chosen_outfit.is_empty():
				chosen_outfit = "coastal"
			if chosen_hair.is_empty():
				chosen_hair = "Fade"
			resolved_hair_col = Color("#1d1612")
			show_stubble = true
			_rig_height_scale = 1.01
		"cami":
			skin_col = Color("#b97d56")
			iris_col = Color("#4a3320")
			if chosen_outfit.is_empty():
				chosen_outfit = "street"
			if chosen_hair.is_empty():
				chosen_hair = "Bob"
			resolved_hair_col = Color("#2a1712")
			_is_female_build = true
			_rig_height_scale = 0.97
		"police":
			chosen_outfit = "police"
			if chosen_hair.is_empty():
				chosen_hair = "Buzz"
			resolved_hair_col = DEFAULT_HAIR_COLORS[seed_val % 5]
			headgear_key = "police"
			show_badge = true
			show_utility_belt = true
			show_tie = true
		"swat":
			chosen_outfit = "swat"
			chosen_hair = "Buzz"
			resolved_hair_col = Color("#1b1715")
			headgear_key = "swat"
			show_long_sleeves = true
			show_utility_belt = true
			armor_on = true
			_rig_height_scale = 1.03
		"gang_manglar":
			chosen_outfit = "gang_manglar"
			if chosen_hair.is_empty():
				chosen_hair = ["Fade", "Swept", "Buzz"][seed_val % 3]
			resolved_hair_col = DEFAULT_HAIR_COLORS[seed_val % 4]
			show_stubble = (seed_val % 2 == 0)
		"gang_redline":
			chosen_outfit = "gang_redline"
			if chosen_hair.is_empty():
				chosen_hair = ["Swept", "Fade", "Bob"][seed_val % 3]
			resolved_hair_col = DEFAULT_HAIR_COLORS[seed_val % 5]
			show_long_sleeves = true
		"shopkeeper":
			chosen_outfit = "shopkeeper"
			if chosen_hair.is_empty():
				chosen_hair = ["Swept", "Bob", "Fade"][seed_val % 3]
			resolved_hair_col = DEFAULT_HAIR_COLORS[seed_val % DEFAULT_HAIR_COLORS.size()]
			show_tie = false
		_:
			# "npc" / "pedestrian"
			_is_female_build = (seed_val % 2 == 1)
			_rig_height_scale = 0.96 if _is_female_build else 1.0
			if chosen_outfit.is_empty():
				var presets := ["coastal", "street", "resort", "tactical"]
				chosen_outfit = presets[seed_val % presets.size()]
			if chosen_hair.is_empty():
				var styles := ["Fade", "Swept", "Bob", "Buzz"]
				chosen_hair = styles[(seed_val + 1) % styles.size()] if _is_female_build else styles[seed_val % styles.size()]
			resolved_hair_col = DEFAULT_HAIR_COLORS[seed_val % DEFAULT_HAIR_COLORS.size()]
			show_stubble = (not _is_female_build) and (seed_val % 3 == 0)

	if hair_color is Color:
		resolved_hair_col = hair_color
	elif hair_color is String and not String(hair_color).is_empty():
		resolved_hair_col = Color.from_string(String(hair_color), resolved_hair_col)

	current_outfit_id = chosen_outfit
	current_hair_style = chosen_hair
	current_hair_color = resolved_hair_col

	# Apply outfit palette (matching CityData.OUTFITS)
	var top_col := Color("#f0eadc")
	var inner_col := Color("#f6f3ec")
	var bot_col := Color("#2d4a5a")
	var shoe_col := Color("#e4ded2")
	var sole_col := Color("#d4cec2")
	var accent_col := Color("#e0a458")
	var belt_col := Color("#3d2a1c")

	match chosen_outfit:
		"coastal", "coastal_casual":
			top_col = Color("#f0eadc")
			inner_col = Color("#f7f4ed")
			bot_col = Color("#2d4a5a")
			shoe_col = Color("#e4ded2")
			sole_col = Color("#cfc7b8")
			accent_col = Color("#e0a458")
		"street", "street_jacket":
			top_col = Color("#d96b52")
			inner_col = Color("#f4efe6")
			bot_col = Color("#1b222c")
			shoe_col = Color("#262930")
			sole_col = Color("#16181d")
			accent_col = Color("#f4efe6")
			show_long_sleeves = true
		"tactical":
			top_col = Color("#263038")
			inner_col = Color("#181e24")
			bot_col = Color("#161c22")
			shoe_col = Color("#12161a")
			sole_col = Color("#0c0e11")
			accent_col = Color("#4ba3a6")
			show_long_sleeves = true
		"resort", "beachwear":
			top_col = Color("#4ba3a6")
			inner_col = Color("#f4efe6")
			bot_col = Color("#dcd3be")
			shoe_col = Color("#8c6239")
			sole_col = Color("#593d23")
			accent_col = Color("#d96b52")
		"athletic":
			top_col = Color("#2e66a8")
			inner_col = Color("#1e2530")
			bot_col = Color("#2a303a")
			shoe_col = Color("#e2e5ea")
			sole_col = Color("#3a7bd5")
			accent_col = Color("#5cc4b0")
		"exec":
			top_col = Color("#22262e")
			inner_col = Color("#f0ede6")
			bot_col = Color("#1c2026")
			shoe_col = Color("#161412")
			sole_col = Color("#0e0c0a")
			accent_col = Color("#b88e44")
			show_long_sleeves = true
			show_tie = true
		"police":
			top_col = Color("#1f314b")
			inner_col = Color("#182436")
			bot_col = Color("#192437")
			shoe_col = Color("#16171b")
			sole_col = Color("#111214")
			accent_col = Color("#cfa756")
			belt_col = Color("#18181b")
		"swat":
			top_col = Color("#1e232a")
			inner_col = Color("#15191f")
			bot_col = Color("#1b2027")
			shoe_col = Color("#141619")
			sole_col = Color("#0f1012")
			accent_col = Color("#4d6278")
			belt_col = Color("#15171a")
		"gang_manglar":
			top_col = Color("#2d5a47")
			inner_col = Color("#e0d6c2")
			bot_col = Color("#2d3330")
			shoe_col = Color("#d4cfc4")
			sole_col = Color("#2b4d3f")
			accent_col = Color("#42a684")
		"gang_redline":
			top_col = Color("#8f2428")
			inner_col = Color("#1c1e24")
			bot_col = Color("#222630")
			shoe_col = Color("#1c1c20")
			sole_col = Color("#9f2c2f")
			accent_col = Color("#d94c4c")
		"shopkeeper":
			top_col = Color("#34656c")
			inner_col = Color("#f4efe6")
			bot_col = Color("#2b3036")
			shoe_col = Color("#2a221b")
			sole_col = Color("#191614")
			accent_col = Color("#e0a458")

	_mat_skin = _apply_slot_mat("skin", skin_col, 0.58, 0.0, 0.14)
	_mat_top = _apply_slot_mat("top", top_col, 0.80, 0.02)
	_mat_inner = _apply_slot_mat("inner", inner_col, 0.82, 0.0)
	_mat_bottom = _apply_slot_mat("bottom", bot_col, 0.82, 0.02)
	_mat_shoe = _apply_slot_mat("shoe", shoe_col, 0.55, 0.04)
	_mat_sole = _apply_slot_mat("sole", sole_col, 0.85, 0.0)
	_mat_accent = _apply_slot_mat("accent", accent_col, 0.72, 0.05)
	_mat_belt = _apply_slot_mat("belt", belt_col, 0.45, 0.06)
	_mat_hair = _apply_slot_mat("hair", resolved_hair_col, 0.68, 0.05)
	_mat_iris = _apply_slot_mat("iris", iris_col, 0.16, 0.08)
	_mat_lip = _apply_slot_mat("lip", skin_col.lerp(Color("#8c433e"), 0.42), 0.50, 0.02)

	# Proportions & ground-preserving scale
	var width_scale := 0.93 if _is_female_build else 1.02
	skeleton.scale = Vector3(width_scale * _rig_height_scale, _rig_height_scale, width_scale * _rig_height_scale)

	# Apply sleeve / accessory / headgear visibility
	_sleeve_l_node.visible = show_long_sleeves
	_sleeve_r_node.visible = show_long_sleeves
	_cuff_l_node.visible = show_long_sleeves
	_cuff_r_node.visible = show_long_sleeves
	_tie_node.visible = show_tie
	_badge_node.visible = show_badge
	_utility_belt_node.visible = show_utility_belt
	_watch_node.visible = show_watch and not show_long_sleeves
	_facial_hair_node.visible = show_stubble

	set_hair_style(chosen_hair)
	for hg_key in _headgear_groups:
		_headgear_groups[hg_key].visible = (hg_key == headgear_key)

	set_armor_visible(armor_on)


func set_hair_style(style_name: String) -> void:
	_ensure_built()
	var key := style_name.strip_edges().to_lower()
	match key:
		"swept", "long", "slick", "silver_slick":
			key = "swept"
		"bob", "curly", "ponytail":
			key = "bob"
		"buzz":
			key = "buzz"
		_:
			key = "fade"
	current_hair_style = key.capitalize()
	for hkey in _hair_groups:
		_hair_groups[hkey].visible = (hkey == key)


func set_hair_color(col: Variant) -> void:
	_ensure_built()
	if col is Color:
		current_hair_color = col
	elif col is String:
		current_hair_color = Color.from_string(String(col), current_hair_color)
	_mat_hair.albedo_color = current_hair_color


func set_armor_visible(visible_flag: bool) -> void:
	_ensure_built()
	if _armor_node:
		_armor_node.visible = visible_flag


func set_head_visible(visible_flag: bool) -> void:
	_ensure_built()
	for bname in ["Head", "Neck"]:
		if _attachments.has(bname):
			(_attachments[bname] as Node3D).visible = visible_flag


func play_one_shot_action(action_name: String, duration: float = 0.75) -> void:
	_one_shot_action = action_name.strip_edges().to_lower()
	_one_shot_timer = maxf(0.1, duration)


func set_weapon_visual(weapon_id: String) -> void:
	_ensure_built()
	var wid := weapon_id.strip_edges().to_lower()
	current_weapon_id = wid
	for wkey in _weapon_models:
		var active: bool = (String(wkey) == wid)
		_weapon_models[wkey].visible = active
		if active and _weapon_muzzles.has(wkey):
			weapon_muzzle = _weapon_muzzles[wkey]


func get_muzzle_world_position() -> Vector3:
	if weapon_muzzle and weapon_muzzle.is_inside_tree():
		return weapon_muzzle.global_position
	if is_inside_tree():
		return global_position + Vector3(0.0, 1.38, 0.0)
	return position + Vector3(0.0, 1.38, 0.0)


func trigger_recoil(strength: float = 1.0) -> void:
	_recoil_kick = clampf(_recoil_kick + strength, 0.0, 1.5)


func trigger_hit_react(local_dir: Vector3 = Vector3.BACK) -> void:
	_hit_timer = 0.34
	_hit_dir = local_dir.normalized() if local_dir.length_squared() > 0.001 else Vector3.BACK


func trigger_melee() -> void:
	_melee_side = -_melee_side
	_melee_phase_lock = 0.36


func reset_pose() -> void:
	_ensure_built()
	for bname in BONE_NAMES:
		_cur_rot[bname] = Quaternion.IDENTITY
		_tgt_rot[bname] = Quaternion.IDENTITY
		skeleton.set_bone_pose_rotation(_bone_idx[bname], Quaternion.IDENTITY)
	_cur_hips_offset = Vector3.ZERO
	_tgt_hips_offset = Vector3.ZERO
	skeleton.set_bone_pose_position(_bone_idx["Hips"], Vector3(0.0, HIPS_REST_Y, 0.0))


func _set_tgt(bname: String, euler_rad: Vector3) -> void:
	_tgt_rot[bname] = Quaternion.from_euler(euler_rad)


func update_pose(
	dt: float,
	anim_name: String,
	speed_norm: float = 0.0,
	aim_pitch: float = 0.0,
	weapon_id: String = "fists"
) -> void:
	_ensure_built()
	var safe_dt: float = clampf(dt, 0.001, 0.06)
	_anim_time += safe_dt
	_recoil_kick = maxf(0.0, _recoil_kick - safe_dt * 7.5)
	if _hit_timer > 0.0:
		_hit_timer = maxf(0.0, _hit_timer - safe_dt)
	if _melee_phase_lock > 0.0:
		_melee_phase_lock = maxf(0.0, _melee_phase_lock - safe_dt)
	if _one_shot_timer > 0.0:
		_one_shot_timer = maxf(0.0, _one_shot_timer - safe_dt)
		if _one_shot_timer <= 0.0:
			_one_shot_action = ""

	if weapon_id != current_weapon_id and not weapon_id.is_empty():
		set_weapon_visual(weapon_id)

	var anim := anim_name.to_lower()
	current_anim = anim
	var spd: float = clampf(speed_norm, 0.0, 1.5)
	var pitch: float = clampf(aim_pitch, -1.0, 1.0)
	var two_handed := current_weapon_id in ["smg", "rifle", "shotgun"]

	for bname in BONE_NAMES:
		_tgt_rot[bname] = Quaternion.IDENTITY
	_tgt_hips_offset = Vector3.ZERO

	match anim:
		"walk":
			_pose_locomotion(spd, false)
		"sprint":
			_pose_locomotion(maxf(spd, 0.9), true)
		"jump":
			_pose_jump()
		"crouch":
			_pose_crouch(spd)
		"cover":
			_pose_cover(two_handed)
		"swim":
			_pose_swim(spd)
		"climb":
			_pose_climb()
		"aim":
			if spd > 0.08:
				_pose_locomotion(spd * 0.72, false)
			else:
				_pose_idle()
			_layer_upper_aim(pitch, two_handed, 0.0)
		"shoot":
			if spd > 0.08:
				_pose_locomotion(spd * 0.72, false)
			else:
				_pose_idle()
			var auto_kick: float = 0.22 + 0.14 * absf(sin(_anim_time * 28.0))
			_layer_upper_aim(pitch, two_handed, maxf(_recoil_kick, auto_kick))
		"melee":
			if spd > 0.1:
				_pose_locomotion(spd * 0.65, false)
			else:
				_pose_idle()
			_layer_melee()
		"drive":
			_pose_drive()
		"sit":
			_pose_drive()
			_set_tgt("UpperArm_L", Vector3(0.28, 0.0, -0.14))
			_set_tgt("Forearm_L", Vector3(0.88, 0.0, 0.12))
			_set_tgt("UpperArm_R", Vector3(0.28, 0.0, 0.14))
			_set_tgt("Forearm_R", Vector3(0.88, 0.0, -0.12))
		"hit_react":
			_pose_idle()
			_layer_hit_react(1.0)
		"dead":
			_pose_dead()
		_:
			_pose_idle()
			if current_weapon_id != "fists" and not current_weapon_id.is_empty():
				_layer_weapon_carry(two_handed)

	if not _one_shot_action.is_empty() and anim not in ["dead", "shoot", "aim", "melee"]:
		match _one_shot_action:
			"use_phone":
				_set_tgt("UpperArm_R", Vector3(0.75, -0.18, 0.16))
				_set_tgt("Forearm_R", Vector3(1.42, 0.0, -0.12))
				_set_tgt("Head", Vector3(-0.24, 0.0, 0.0))
			"interact", "enter_vehicle", "exit_vehicle":
				_set_tgt("UpperArm_R", Vector3(0.95, -0.10, 0.12))
				_set_tgt("Forearm_R", Vector3(0.45, 0.0, -0.05))
			"gesture":
				var gv := sin(_anim_time * 7.5)
				_set_tgt("UpperArm_R", Vector3(0.65, -0.15, 0.25 + 0.15 * gv))
				_set_tgt("Forearm_R", Vector3(0.95, 0.18 * gv, -0.12))
			"land":
				_tgt_hips_offset.y -= 0.14
				_set_tgt("Spine", Vector3(-0.18, 0.0, 0.0))

	if _hit_timer > 0.0 and anim != "dead" and anim != "hit_react":
		_layer_hit_react(_hit_timer / 0.34)

	var blend_speed := 16.0 if anim in ["shoot", "melee", "hit_react"] else 11.5
	if anim == "dead":
		blend_speed = 7.5
	var alpha: float = 1.0 - exp(-blend_speed * safe_dt)

	for bname in BONE_NAMES:
		var cur_q: Quaternion = _cur_rot[bname]
		var tgt_q: Quaternion = _tgt_rot[bname]
		var next_q := cur_q.slerp(tgt_q, alpha)
		_cur_rot[bname] = next_q
		skeleton.set_bone_pose_rotation(_bone_idx[bname], next_q)

	_cur_hips_offset = _cur_hips_offset.lerp(_tgt_hips_offset, alpha)
	skeleton.set_bone_pose_position(_bone_idx["Hips"], Vector3(_cur_hips_offset.x, HIPS_REST_Y + _cur_hips_offset.y, _cur_hips_offset.z))


func _pose_idle() -> void:
	var breath := sin(_anim_time * 2.1)
	var sway := sin(_anim_time * 1.05)
	_tgt_hips_offset = Vector3(0.008 * sway, 0.006 * breath, 0.0)
	_set_tgt("Hips", Vector3(0.0, 0.02 * sway, -0.015 * sway))
	_set_tgt("Spine", Vector3(-0.015 + 0.015 * breath, -0.015 * sway, 0.0))
	_set_tgt("Chest", Vector3(0.02 * breath, 0.0, 0.0))
	_set_tgt("Head", Vector3(-0.015 * breath, 0.03 * sin(_anim_time * 0.7), 0.0))

	_set_tgt("UpperArm_L", Vector3(0.04 * sway, 0.0, -0.08))
	_set_tgt("Forearm_L", Vector3(0.16 + 0.03 * breath, 0.0, 0.04))
	_set_tgt("UpperArm_R", Vector3(-0.04 * sway, 0.0, 0.08))
	_set_tgt("Forearm_R", Vector3(0.16 + 0.03 * breath, 0.0, -0.04))

	_set_tgt("Thigh_L", Vector3(0.02, 0.0, -0.02))
	_set_tgt("Shin_L", Vector3(-0.04, 0.0, 0.0))
	_set_tgt("Thigh_R", Vector3(-0.02, 0.0, 0.02))
	_set_tgt("Shin_R", Vector3(-0.03, 0.0, 0.0))


func _pose_locomotion(speed_norm: float, is_sprint: bool) -> void:
	var freq := 10.8 if is_sprint else 7.6
	var phase := _anim_time * freq
	var s := sin(phase)
	var c := cos(phase)
	var amp: float = clampf(speed_norm, 0.2, 1.2)
	var stride := (0.76 if is_sprint else 0.48) * amp

	var bob: float = (0.048 if is_sprint else 0.026) * absf(c) * amp
	_tgt_hips_offset = Vector3(0.0, -0.02 * amp + bob, 0.0)
	_set_tgt("Hips", Vector3(-0.05 if is_sprint else -0.015, 0.09 * s * amp, 0.035 * s * amp))
	_set_tgt("Spine", Vector3(-0.14 if is_sprint else -0.04, -0.06 * s * amp, 0.0))
	_set_tgt("Chest", Vector3(-0.12 if is_sprint else -0.03, -0.10 * s * amp, -0.02 * s * amp))
	_set_tgt("Head", Vector3(0.18 if is_sprint else 0.05, 0.06 * s * amp, 0.0))

	# Legs (+X swings thigh forward, -X bends knee backward)
	var thigh_l := stride * s
	var thigh_r := -stride * s
	var knee_l: float = -maxf(0.06, (0.98 if is_sprint else 0.62) * maxf(0.0, c) + (0.28 if s > 0.0 else 0.08)) * amp
	var knee_r: float = -maxf(0.06, (0.98 if is_sprint else 0.62) * maxf(0.0, -c) + (0.28 if s < 0.0 else 0.08)) * amp

	_set_tgt("Thigh_L", Vector3(thigh_l, 0.0, -0.02))
	_set_tgt("Shin_L", Vector3(knee_l, 0.0, 0.0))
	_set_tgt("Foot_L", Vector3(-thigh_l * 0.35 - knee_l * 0.35, 0.0, 0.0))

	_set_tgt("Thigh_R", Vector3(thigh_r, 0.0, 0.02))
	_set_tgt("Shin_R", Vector3(knee_r, 0.0, 0.0))
	_set_tgt("Foot_R", Vector3(-thigh_r * 0.35 - knee_r * 0.35, 0.0, 0.0))

	# Opposite arm swing (+X swings arm forward)
	var arm_amp := (0.85 if is_sprint else 0.44) * amp
	var elbow_base := 1.25 if is_sprint else 0.36
	_set_tgt("UpperArm_L", Vector3(-arm_amp * s, 0.0, -0.09))
	_set_tgt("Forearm_L", Vector3(elbow_base + 0.25 * maxf(0.0, -s), 0.0, 0.05))
	_set_tgt("UpperArm_R", Vector3(arm_amp * s, 0.0, 0.09))
	_set_tgt("Forearm_R", Vector3(elbow_base + 0.25 * maxf(0.0, s), 0.0, -0.05))

	if current_weapon_id != "fists" and not current_weapon_id.is_empty() and not is_sprint:
		_layer_weapon_carry(current_weapon_id in ["smg", "rifle", "shotgun"])


func _pose_jump() -> void:
	_tgt_hips_offset = Vector3(0.0, 0.04, 0.0)
	_set_tgt("Hips", Vector3(-0.08, 0.0, 0.0))
	_set_tgt("Spine", Vector3(-0.08, 0.0, 0.0))
	_set_tgt("Chest", Vector3(0.05, 0.0, 0.0))
	_set_tgt("Thigh_L", Vector3(0.68, 0.0, -0.06))
	_set_tgt("Shin_L", Vector3(-0.98, 0.0, 0.0))
	_set_tgt("Foot_L", Vector3(-0.20, 0.0, 0.0))
	_set_tgt("Thigh_R", Vector3(0.24, 0.0, 0.06))
	_set_tgt("Shin_R", Vector3(-0.62, 0.0, 0.0))
	_set_tgt("Foot_R", Vector3(-0.25, 0.0, 0.0))
	_set_tgt("UpperArm_L", Vector3(0.65, 0.0, -0.45))
	_set_tgt("Forearm_L", Vector3(0.85, 0.0, 0.0))
	_set_tgt("UpperArm_R", Vector3(0.55, 0.0, 0.45))
	_set_tgt("Forearm_R", Vector3(0.80, 0.0, 0.0))


func _pose_crouch(speed_norm: float) -> void:
	var step: float = sin(_anim_time * 6.0) * clampf(speed_norm, 0.0, 1.0)
	_tgt_hips_offset = Vector3(0.0, -0.30 + 0.02 * absf(step), 0.0)
	_set_tgt("Hips", Vector3(-0.14, 0.06 * step, 0.0))
	_set_tgt("Spine", Vector3(-0.22, -0.04 * step, 0.0))
	_set_tgt("Chest", Vector3(-0.14, 0.0, 0.0))
	_set_tgt("Head", Vector3(0.32, 0.0, 0.0))

	_set_tgt("Thigh_L", Vector3(1.05 + 0.25 * step, 0.0, -0.08))
	_set_tgt("Shin_L", Vector3(-1.75 - 0.15 * step, 0.0, 0.0))
	_set_tgt("Foot_L", Vector3(0.70, 0.0, 0.0))

	_set_tgt("Thigh_R", Vector3(1.05 - 0.25 * step, 0.0, 0.08))
	_set_tgt("Shin_R", Vector3(-1.75 + 0.15 * step, 0.0, 0.0))
	_set_tgt("Foot_R", Vector3(0.70, 0.0, 0.0))

	_set_tgt("UpperArm_L", Vector3(0.35 - 0.2 * step, 0.0, -0.14))
	_set_tgt("Forearm_L", Vector3(0.85, 0.0, 0.15))
	_set_tgt("UpperArm_R", Vector3(0.35 + 0.2 * step, 0.0, 0.14))
	_set_tgt("Forearm_R", Vector3(0.85, 0.0, -0.15))


func _pose_cover(two_handed: bool) -> void:
	_tgt_hips_offset = Vector3(0.0, -0.31, 0.0)
	_set_tgt("Hips", Vector3(-0.12, -0.35, 0.0))
	_set_tgt("Spine", Vector3(-0.20, 0.25, 0.0))
	_set_tgt("Chest", Vector3(-0.12, 0.18, 0.0))
	_set_tgt("Head", Vector3(0.28, -0.18, 0.0))

	_set_tgt("Thigh_L", Vector3(1.08, 0.0, -0.10))
	_set_tgt("Shin_L", Vector3(-1.78, 0.0, 0.0))
	_set_tgt("Foot_L", Vector3(0.70, 0.0, 0.0))

	_set_tgt("Thigh_R", Vector3(0.98, 0.0, 0.10))
	_set_tgt("Shin_R", Vector3(-1.68, 0.0, 0.0))
	_set_tgt("Foot_R", Vector3(0.70, 0.0, 0.0))

	if two_handed or current_weapon_id != "fists":
		_set_tgt("UpperArm_R", Vector3(0.72, 0.18, 0.14))
		_set_tgt("Forearm_R", Vector3(1.22, -0.25, -0.18))
		_set_tgt("UpperArm_L", Vector3(0.68, -0.35, -0.10))
		_set_tgt("Forearm_L", Vector3(1.28, 0.30, 0.20))
	else:
		_set_tgt("UpperArm_L", Vector3(0.55, 0.0, -0.22))
		_set_tgt("Forearm_L", Vector3(1.15, 0.0, 0.25))
		_set_tgt("UpperArm_R", Vector3(0.55, 0.0, 0.22))
		_set_tgt("Forearm_R", Vector3(1.15, 0.0, -0.25))


func _pose_swim(speed_norm: float) -> void:
	var p := _anim_time * (5.2 if speed_norm > 0.1 else 2.6)
	var stroke := sin(p)
	var stroke_c := cos(p)
	var kick := sin(_anim_time * 9.5)
	var moving: float = clampf(speed_norm, 0.15, 1.0)

	_tgt_hips_offset = Vector3(0.0, -0.64 + 0.04 * sin(_anim_time * 2.4), 0.0)
	_set_tgt("Hips", Vector3(-1.34, 0.0, 0.16 * stroke * moving))
	_set_tgt("Spine", Vector3(0.24, 0.0, 0.0))
	_set_tgt("Chest", Vector3(0.32, 0.0, -0.14 * stroke * moving))
	_set_tgt("Neck", Vector3(0.28, 0.0, 0.0))
	_set_tgt("Head", Vector3(0.42, 0.08 * stroke * moving, 0.0))

	_set_tgt("UpperArm_L", Vector3(1.65 + 1.05 * stroke * moving, 0.0, -0.35 - 0.35 * maxf(0.0, stroke_c)))
	_set_tgt("Forearm_L", Vector3(0.55 + 0.45 * maxf(0.0, -stroke), 0.0, 0.0))
	_set_tgt("UpperArm_R", Vector3(1.65 - 1.05 * stroke * moving, 0.0, 0.35 + 0.35 * maxf(0.0, -stroke_c)))
	_set_tgt("Forearm_R", Vector3(0.55 + 0.45 * maxf(0.0, stroke), 0.0, 0.0))

	_set_tgt("Thigh_L", Vector3(0.26 * kick * moving, 0.0, -0.06))
	_set_tgt("Shin_L", Vector3(-0.32 + 0.18 * kick * moving, 0.0, 0.0))
	_set_tgt("Foot_L", Vector3(-0.45, 0.0, 0.0))
	_set_tgt("Thigh_R", Vector3(-0.26 * kick * moving, 0.0, 0.06))
	_set_tgt("Shin_R", Vector3(-0.32 - 0.18 * kick * moving, 0.0, 0.0))
	_set_tgt("Foot_R", Vector3(-0.45, 0.0, 0.0))


func _pose_climb() -> void:
	var p := _anim_time * 9.0
	var alt := sin(p)
	_tgt_hips_offset = Vector3(0.0, -0.10 + 0.08 * absf(cos(p)), 0.0)
	_set_tgt("Hips", Vector3(-0.18, 0.0, 0.0))
	_set_tgt("Spine", Vector3(-0.18, 0.0, 0.0))
	_set_tgt("Chest", Vector3(-0.14, 0.0, 0.0))
	_set_tgt("Head", Vector3(0.32, 0.0, 0.0))

	_set_tgt("UpperArm_L", Vector3(2.15 + 0.45 * alt, 0.0, -0.18))
	_set_tgt("Forearm_L", Vector3(0.85 - 0.40 * alt, 0.0, 0.0))
	_set_tgt("UpperArm_R", Vector3(2.15 - 0.45 * alt, 0.0, 0.18))
	_set_tgt("Forearm_R", Vector3(0.85 + 0.40 * alt, 0.0, 0.0))

	_set_tgt("Thigh_L", Vector3(0.85 - 0.45 * alt, 0.0, -0.06))
	_set_tgt("Shin_L", Vector3(-1.35 + 0.35 * alt, 0.0, 0.0))
	_set_tgt("Thigh_R", Vector3(0.85 + 0.45 * alt, 0.0, 0.06))
	_set_tgt("Shin_R", Vector3(-1.35 - 0.35 * alt, 0.0, 0.0))


func _pose_drive() -> void:
	_tgt_hips_offset = Vector3(0.0, -0.36, 0.0)
	_set_tgt("Hips", Vector3(0.14, 0.0, 0.0))
	_set_tgt("Spine", Vector3(0.06, 0.0, 0.0))
	_set_tgt("Chest", Vector3(0.05, 0.0, 0.0))
	_set_tgt("Head", Vector3(-0.08, 0.0, 0.0))

	_set_tgt("Thigh_L", Vector3(1.38, 0.0, -0.08))
	_set_tgt("Shin_L", Vector3(-1.42, 0.0, 0.0))
	_set_tgt("Foot_L", Vector3(0.05, 0.0, 0.0))
	_set_tgt("Thigh_R", Vector3(1.38, 0.0, 0.08))
	_set_tgt("Shin_R", Vector3(-1.42, 0.0, 0.0))
	_set_tgt("Foot_R", Vector3(0.05, 0.0, 0.0))

	_set_tgt("UpperArm_L", Vector3(0.95, 0.16, -0.14))
	_set_tgt("Forearm_L", Vector3(0.68, 0.0, 0.18))
	_set_tgt("UpperArm_R", Vector3(0.95, -0.16, 0.14))
	_set_tgt("Forearm_R", Vector3(0.68, 0.0, -0.18))


func _pose_dead() -> void:
	_tgt_hips_offset = Vector3(0.0, -0.81, 0.0)
	_set_tgt("Hips", Vector3(1.52, 0.12, 0.18))
	_set_tgt("Spine", Vector3(0.05, 0.04, -0.05))
	_set_tgt("Chest", Vector3(0.04, 0.06, -0.04))
	_set_tgt("Head", Vector3(0.08, 0.28, 0.12))

	_set_tgt("Thigh_L", Vector3(-0.06, 0.0, -0.16))
	_set_tgt("Shin_L", Vector3(-0.14, 0.0, 0.0))
	_set_tgt("Thigh_R", Vector3(-0.08, 0.0, 0.22))
	_set_tgt("Shin_R", Vector3(-0.22, 0.0, 0.0))

	_set_tgt("UpperArm_L", Vector3(0.18, 0.0, -0.78))
	_set_tgt("Forearm_L", Vector3(0.28, 0.0, 0.0))
	_set_tgt("UpperArm_R", Vector3(0.22, 0.0, 0.85))
	_set_tgt("Forearm_R", Vector3(0.32, 0.0, 0.0))


func _layer_weapon_carry(two_handed: bool) -> void:
	if two_handed:
		_set_tgt("UpperArm_R", Vector3(0.62, 0.22, 0.16))
		_set_tgt("Forearm_R", Vector3(1.12, -0.28, -0.12))
		_set_tgt("UpperArm_L", Vector3(0.75, -0.45, -0.08))
		_set_tgt("Forearm_L", Vector3(1.15, 0.35, 0.15))
	else:
		_set_tgt("UpperArm_R", Vector3(0.36, 0.08, 0.10))
		_set_tgt("Forearm_R", Vector3(0.78, -0.10, -0.06))


func _layer_upper_aim(aim_pitch: float, two_handed: bool, kick: float) -> void:
	var recoil_rad: float = kick * 0.24
	var p: float = aim_pitch * 0.85 + recoil_rad

	_set_tgt("Spine", Vector3(-0.04 + recoil_rad * 0.18, -0.18 if two_handed else -0.08, 0.0))
	_set_tgt("Chest", Vector3(0.04 + p * 0.22, -0.14 if two_handed else -0.06, 0.0))
	_set_tgt("Neck", Vector3(p * 0.22, 0.16 if two_handed else 0.08, 0.0))
	_set_tgt("Head", Vector3(p * 0.28, 0.14 if two_handed else 0.06, 0.0))

	if two_handed:
		_set_tgt("Shoulder_R", Vector3(0.0, 0.10, 0.0))
		_set_tgt("UpperArm_R", Vector3(1.42 + p * 0.80, 0.24, 0.08))
		_set_tgt("Forearm_R", Vector3(0.34 - recoil_rad * 0.35, -0.15, 0.0))
		_set_tgt("Hand_R", Vector3(-0.18 + recoil_rad * 0.4, 0.0, 0.0))

		_set_tgt("Shoulder_L", Vector3(0.0, -0.22, 0.0))
		_set_tgt("UpperArm_L", Vector3(1.36 + p * 0.78, -0.58, -0.08))
		_set_tgt("Forearm_L", Vector3(0.86, 0.35, 0.10))
		_set_tgt("Hand_L", Vector3(0.0, 0.22, 0.0))
	else:
		# Pistol aimed cleanly forward
		_set_tgt("Shoulder_R", Vector3(0.0, 0.06, 0.0))
		_set_tgt("UpperArm_R", Vector3(1.48 + p * 0.82, 0.12, 0.04))
		_set_tgt("Forearm_R", Vector3(0.14 - recoil_rad * 0.2, 0.0, 0.0))
		_set_tgt("Hand_R", Vector3(-0.08 + recoil_rad * 0.55, 0.0, 0.0))

		_set_tgt("Shoulder_L", Vector3(0.0, -0.14, 0.0))
		_set_tgt("UpperArm_L", Vector3(1.30 + p * 0.72, -0.52, -0.06))
		_set_tgt("Forearm_L", Vector3(0.75, 0.36, 0.10))


func _layer_melee() -> void:
	var swing := sin(_anim_time * 16.0)
	var thrust: float = maxf(0.0, swing)
	_set_tgt("Spine", Vector3(-0.10, -0.28 * _melee_side * thrust, 0.0))
	_set_tgt("Chest", Vector3(-0.08, -0.38 * _melee_side * thrust, 0.0))
	_set_tgt("Head", Vector3(0.08, 0.25 * _melee_side * thrust, 0.0))

	if _melee_side > 0.0:
		_set_tgt("UpperArm_R", Vector3(1.48 * thrust + 0.45, 0.18 * thrust, 0.12))
		_set_tgt("Forearm_R", Vector3(1.35 - 1.10 * thrust, 0.0, 0.0))
		_set_tgt("UpperArm_L", Vector3(0.85, -0.20, -0.18))
		_set_tgt("Forearm_L", Vector3(1.45, 0.25, 0.12))
	else:
		_set_tgt("UpperArm_L", Vector3(1.48 * thrust + 0.45, -0.18 * thrust, -0.12))
		_set_tgt("Forearm_L", Vector3(1.35 - 1.10 * thrust, 0.0, 0.0))
		_set_tgt("UpperArm_R", Vector3(0.85, 0.20, 0.18))
		_set_tgt("Forearm_R", Vector3(1.45, -0.25, -0.12))


func _layer_hit_react(weight: float) -> void:
	var w: float = clampf(weight, 0.0, 1.0)
	var back_amt: float = (0.34 if _hit_dir.z >= 0.0 else -0.26) * w
	var side_amt: float = _hit_dir.x * 0.26 * w
	_set_tgt("Spine", Vector3(back_amt * 0.55, 0.0, side_amt * 0.4))
	_set_tgt("Chest", Vector3(back_amt * 0.75, 0.14 * w, side_amt * 0.5))
	_set_tgt("Head", Vector3(back_amt * 0.60, -0.16 * w, -side_amt * 0.4))
	_set_tgt("UpperArm_L", Vector3(0.35 * w, 0.0, -0.45 * w))
	_set_tgt("UpperArm_R", Vector3(0.35 * w, 0.0, 0.45 * w))


func _apply_slot_mat(slot: String, col: Color, rough: float, met: float = 0.0, rim_amt: float = 0.0) -> StandardMaterial3D:
	var key := "slot_%s_%s" % [slot, col.to_html(false)]
	var mat := _get_shared_rig_mat(key, col, rough, met, rim_amt)
	if _slot_surfaces.has(slot):
		var refs: Array = _slot_surfaces[slot]
		for r in refs:
			var am: ArrayMesh = r["mesh"]
			var sidx: int = int(r["surf"])
			if is_instance_valid(am) and sidx < am.get_surface_count():
				am.surface_set_material(sidx, mat)
	return mat


func set_damage_flash(active: bool) -> void:
	var overlay: StandardMaterial3D = null
	if active:
		if not _shared_rig_mats.has("damage_flash_overlay"):
			var fm := StandardMaterial3D.new()
			fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fm.albedo_color = Color(1.0, 0.24, 0.18, 0.58)
			fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_shared_rig_mats["damage_flash_overlay"] = fm
		overlay = _shared_rig_mats["damage_flash_overlay"] as StandardMaterial3D
	for mi in _batched_meshes:
		if is_instance_valid(mi):
			mi.material_overlay = overlay


func _batch_rig_static_meshes() -> void:
	_slot_surfaces.clear()
	_batched_meshes.clear()

	var mat_to_slot: Dictionary = {}
	mat_to_slot[_mat_skin.get_instance_id()] = "skin"
	mat_to_slot[_mat_top.get_instance_id()] = "top"
	mat_to_slot[_mat_inner.get_instance_id()] = "inner"
	mat_to_slot[_mat_bottom.get_instance_id()] = "bottom"
	mat_to_slot[_mat_shoe.get_instance_id()] = "shoe"
	mat_to_slot[_mat_sole.get_instance_id()] = "sole"
	mat_to_slot[_mat_belt.get_instance_id()] = "belt"
	mat_to_slot[_mat_hair.get_instance_id()] = "hair"
	mat_to_slot[_mat_iris.get_instance_id()] = "iris"
	mat_to_slot[_mat_lip.get_instance_id()] = "lip"
	mat_to_slot[_mat_accent.get_instance_id()] = "accent"

	var containers: Array[Node3D] = []
	var protected_ids: Dictionary = {}
	for bname in BONE_NAMES:
		if _attachments.has(bname):
			containers.append(_attachments[bname] as Node3D)
	for n in [_facial_hair_node, _armor_node, _badge_node, _utility_belt_node, _tie_node, _watch_node, _sleeve_l_node, _sleeve_r_node, _cuff_l_node, _cuff_r_node]:
		if n != null and is_instance_valid(n):
			protected_ids[n.get_instance_id()] = true
			containers.append(n)
	for hg in _hair_groups.values():
		if hg is Node3D and is_instance_valid(hg):
			protected_ids[(hg as Node3D).get_instance_id()] = true
			containers.append(hg as Node3D)
	for hdg in _headgear_groups.values():
		if hdg is Node3D and is_instance_valid(hdg):
			protected_ids[(hdg as Node3D).get_instance_id()] = true
			containers.append(hdg as Node3D)
	for wm in _weapon_models.values():
		if wm is Node3D and is_instance_valid(wm):
			protected_ids[(wm as Node3D).get_instance_id()] = true
			containers.append(wm as Node3D)

	var shadow_bones := {"Hips": true, "Spine": true, "Chest": true, "Head": true, "UpperArm_L": true, "UpperArm_R": true, "Thigh_L": true, "Thigh_R": true}
	var no_shadow_slots := {"iris": true, "lip": true}

	for cont in containers:
		if not is_instance_valid(cont):
			continue
		var is_bone_attach := cont is BoneAttachment3D
		var allow_shadow := is_bone_attach and shadow_bones.has((cont as BoneAttachment3D).bone_name)
		var shadow_groups: Dictionary = {}
		var noshadow_groups: Dictionary = {}
		var to_free: Array[MeshInstance3D] = []

		for child in cont.get_children():
			if not is_instance_valid(child) or not (child is MeshInstance3D):
				continue
			if protected_ids.has(child.get_instance_id()):
				continue
			var mi := child as MeshInstance3D
			var mat: Material = mi.material_override
			if mat == null or mi.mesh == null or mi.mesh.get_surface_count() != 1:
				continue
			var mid := mat.get_instance_id()
			var slot := String(mat_to_slot.get(mid, ""))
			var is_tiny := no_shadow_slots.has(slot) or mat == _mat_sclera or mat == _mat_pupil or mat == _mat_metal or mat == _mat_visor
			var cast_sh := allow_shadow and not is_tiny
			var target_dict := shadow_groups if cast_sh else noshadow_groups
			if not target_dict.has(mid):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				target_dict[mid] = {"mat": mat, "slot": slot, "st": st}
			var entry: Dictionary = target_dict[mid]
			(entry["st"] as SurfaceTool).append_from(mi.mesh, 0, mi.transform)
			to_free.append(mi)

		if to_free.is_empty():
			continue

		for pair in [[shadow_groups, true, "BatchedBody"], [noshadow_groups, false, "BatchedDetail"]]:
			var grp: Dictionary = pair[0]
			if grp.is_empty():
				continue
			var am := ArrayMesh.new()
			var surf_idx := 0
			for mid_k in grp.keys():
				var entry: Dictionary = grp[mid_k]
				var st: SurfaceTool = entry["st"]
				st.set_material(entry["mat"] as Material)
				st.commit(am)
				var slot_k := String(entry["slot"])
				if not slot_k.is_empty():
					if not _slot_surfaces.has(slot_k):
						_slot_surfaces[slot_k] = []
					(_slot_surfaces[slot_k] as Array).append({"mesh": am, "surf": surf_idx})
				surf_idx += 1
			var bmi := MeshInstance3D.new()
			bmi.name = String(pair[2])
			bmi.mesh = am
			bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(pair[1]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cont.add_child(bmi)
			_batched_meshes.append(bmi)

		for old_mi in to_free:
			cont.remove_child(old_mi)
			old_mi.free()

