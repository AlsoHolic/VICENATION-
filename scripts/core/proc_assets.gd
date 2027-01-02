extends Node

## Procedural PBR textures, cached StandardMaterial3D library, neon sign generator,
## and 16-bit PCM AudioStreamWAV synthesizer (3 original CC0 radio loops + SFX).

const SAMPLE_RATE: int = 22050
const TEX_SIZE: int = 256

var _materials: Dictionary = {}
var _textures: Dictionary = {}
var _radio_streams: Dictionary = {}
var _sfx_streams: Dictionary = {}
var _ambient_streams: Dictionary = {}

var _sfx_2d_players: Array[AudioStreamPlayer] = []
var _sfx_3d_players: Array[AudioStreamPlayer3D] = []
var _sfx_2d_idx: int = 0
var _sfx_3d_idx: int = 0

var _road_wetness: float = 0.0

const GLYPHS_5X7: Dictionary = {
	"A": [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
	"B": [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
	"C": [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E],
	"D": [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C],
	"E": [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
	"F": [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
	"G": [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F],
	"H": [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
	"I": [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E],
	"J": [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C],
	"K": [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
	"L": [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
	"M": [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11],
	"N": [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
	"O": [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
	"P": [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
	"Q": [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D],
	"R": [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
	"S": [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
	"T": [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
	"U": [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
	"V": [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
	"W": [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11],
	"X": [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
	"Y": [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04],
	"Z": [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
	"0": [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
	"1": [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
	"2": [0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F],
	"3": [0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E],
	"4": [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
	"5": [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
	"6": [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
	"7": [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
	"8": [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
	"9": [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
	" ": [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
	"-": [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
	".": [0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C],
	"!": [0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04],
	"&": [0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D],
	":": [0x00, 0x0C, 0x0C, 0x00, 0x0C, 0x0C, 0x00],
	"/": [0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10],
	"+": [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00],
	"$": [0x04, 0x0F, 0x14, 0x0E, 0x05, 0x1E, 0x04],
}


func _ready() -> void:
	for i in range(10):
		var p2d := AudioStreamPlayer.new()
		p2d.name = "Sfx2D_%d" % i
		p2d.bus = "SFX"
		add_child(p2d)
		_sfx_2d_players.append(p2d)
	for i in range(14):
		var p3d := AudioStreamPlayer3D.new()
		p3d.name = "Sfx3D_%d" % i
		p3d.bus = "SFX"
		p3d.max_distance = 70.0
		p3d.unit_size = 6.0
		add_child(p3d)
		_sfx_3d_players.append(p3d)


func stop_all_sfx() -> void:
	for p in _sfx_2d_players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	for p3 in _sfx_3d_players:
		if is_instance_valid(p3):
			p3.stop()
			p3.stream = null


func _exit_tree() -> void:
	stop_all_sfx()
	_sfx_2d_players.clear()
	_sfx_3d_players.clear()
	_radio_streams.clear()
	_sfx_streams.clear()
	_ambient_streams.clear()
	_materials.clear()
	_textures.clear()


## Returns a cached StandardMaterial3D for the requested key.
func get_material(key: String) -> StandardMaterial3D:
	var k := key.to_lower().strip_edges()
	if _materials.has(k):
		return _materials[k]
	var mat := _build_material(k)
	_materials[k] = mat
	return mat


## Dynamically blends road, sidewalk, plaza, concrete, and boardwalk wetness (0.0 dry -> 1.0 drenched).
func set_road_wetness(wet: float) -> void:
	_road_wetness = clampf(wet, 0.0, 1.0)
	var asphalt := get_material("road_asphalt")
	asphalt.roughness = lerpf(0.88, 0.14, _road_wetness)
	asphalt.metallic = lerpf(0.02, 0.24, _road_wetness)
	asphalt.clearcoat_enabled = _road_wetness > 0.15
	asphalt.clearcoat = _road_wetness * 0.85
	asphalt.clearcoat_roughness = lerpf(0.45, 0.08, _road_wetness)
	var dark_mul := lerpf(1.0, 0.56, _road_wetness)
	asphalt.albedo_color = Color(dark_mul, dark_mul, dark_mul * 1.04)

	var sw := get_material("sidewalk")
	sw.roughness = lerpf(0.88, 0.24, _road_wetness)
	sw.clearcoat_enabled = _road_wetness > 0.2
	sw.clearcoat = _road_wetness * 0.52
	var sw_mul := lerpf(1.0, 0.72, _road_wetness)
	sw.albedo_color = Color(sw_mul, sw_mul, sw_mul)

	for wet_key in ["concrete", "plaza_stone", "wood_boardwalk", "asphalt_lot"]:
		var wm := get_material(wet_key)
		var base_r := 0.82 if wet_key == "wood_boardwalk" else (0.86 if wet_key != "asphalt_lot" else 0.90)
		wm.roughness = lerpf(base_r, 0.28, _road_wetness)
		wm.clearcoat_enabled = _road_wetness > 0.25
		wm.clearcoat = _road_wetness * (0.45 if wet_key != "asphalt_lot" else 0.75)
		var mul := lerpf(1.0, 0.74 if wet_key != "asphalt_lot" else 0.60, _road_wetness)
		wm.albedo_color = Color(mul, mul, mul)


func get_road_wetness() -> float:
	return _road_wetness


func _build_material(k: String) -> StandardMaterial3D:
	match k:
		"road_asphalt", "asphalt", "road":
			var m := _make_pbr_mat("asphalt", Color("#262b33"), Color("#191d23"), "grain", 0.16, 2.2, 0.88, 0.10, 0.02, Vector3(0.32, 0.32, 0.32))
			_materials["road_asphalt"] = m
			_materials["asphalt"] = m
			_materials["road"] = m
			return m
		"asphalt_lot", "parking_asphalt":
			var ml := _make_pbr_mat("asphalt_lot", Color("#31363d"), Color("#20242a"), "grain", 0.14, 1.9, 0.90, 0.10, 0.02, Vector3(0.30, 0.30, 0.30))
			_materials["asphalt_lot"] = ml
			_materials["parking_asphalt"] = ml
			return ml
		"sidewalk", "pavement":
			var m := _make_pbr_mat("sidewalk", Color("#a6a094"), Color("#857f74"), "grid", 0.09, 1.9, 0.88, 0.08, 0.0, Vector3(0.36, 0.36, 0.36))
			_materials["sidewalk"] = m
			_materials["pavement"] = m
			return m
		"plaza_stone", "plaza":
			var mp := _make_pbr_mat("plaza_stone", Color("#aba498"), Color("#999286"), "grid", 0.035, 1.4, 0.88, 0.06, 0.0, Vector3(0.16, 0.16, 0.16))
			_materials["plaza_stone"] = mp
			_materials["plaza"] = mp
			return mp
		"concrete", "downtown_concrete", "tower_concrete":
			var mc := _make_pbr_mat("concrete", Color("#b4aea2"), Color("#989286"), "panel", 0.055, 1.6, 0.86, 0.08, 0.01, Vector3(0.20, 0.20, 0.20))
			_materials["concrete"] = mc
			_materials["downtown_concrete"] = mc
			_materials["tower_concrete"] = mc
			return mc
		"sand", "beach_sand":
			return _make_pbr_mat("sand", Color("#c4a672"), Color("#a68856"), "ripple", 0.09, 1.6, 0.94, 0.06, 0.0, Vector3(0.24, 0.24, 0.24))
		"grass", "turf":
			return _make_pbr_mat("grass", Color("#4a7c46"), Color("#305630"), "grain", 0.14, 2.0, 0.92, 0.08, 0.0, Vector3(0.30, 0.30, 0.30))
		"swamp_mud", "swamp":
			return _make_pbr_mat("swamp", Color("#3b4432"), Color("#252c1f"), "grain", 0.12, 2.4, 0.74, 0.18, 0.04, Vector3(0.26, 0.26, 0.26))
		"wood_boardwalk", "wood", "dock_wood":
			var mw := _make_pbr_mat("wood", Color("#876040"), Color("#5d3e26"), "plank", 0.12, 2.5, 0.82, 0.12, 0.0, Vector3(0.36, 0.36, 0.36))
			_materials["wood_boardwalk"] = mw
			_materials["wood"] = mw
			_materials["dock_wood"] = mw
			return mw
		"stucco_pastel", "stucco", "pastel_coral":
			return _make_pbr_mat("stucco_coral", Color("#d6a590"), Color("#ba8670"), "grain", 0.11, 1.5, 0.86, 0.08, 0.0, Vector3(0.28, 0.28, 0.28))
		"stucco_warm", "stucco_terracotta":
			var mst := _make_pbr_mat("stucco_warm", Color("#d5b394"), Color("#b89171"), "grain", 0.10, 1.5, 0.85, 0.08, 0.0, Vector3(0.28, 0.28, 0.28))
			_materials["stucco_warm"] = mst
			_materials["stucco_terracotta"] = mst
			return mst
		"pastel_mint":
			return _make_pbr_mat("stucco_mint", Color("#adc9be"), Color("#8cb0a4"), "grain", 0.11, 1.5, 0.86, 0.08, 0.0, Vector3(0.28, 0.28, 0.28))
		"pastel_cream", "ivory":
			return _make_pbr_mat("stucco_cream", Color("#ded4c2"), Color("#c3b7a1"), "grain", 0.10, 1.4, 0.85, 0.08, 0.0, Vector3(0.28, 0.28, 0.28))
		"brick_red", "brick":
			var mb := _make_pbr_mat("brick_red", Color("#965042"), Color("#6d362b"), "brick", 0.10, 2.6, 0.88, 0.10, 0.0, Vector3(0.38, 0.38, 0.38))
			_materials["brick_red"] = mb
			_materials["brick"] = mb
			return mb
		"marble", "marble_cream":
			var mm := _make_pbr_mat("marble", Color("#cfc9be"), Color("#aba499"), "ripple", 0.06, 0.6, 0.22, 0.12, 0.04, Vector3(0.25, 0.25, 0.25))
			_materials["marble"] = mm
			_materials["marble_cream"] = mm
			return mm
		"tile_cream", "tile_floor":
			var mtc := _make_pbr_mat("tile_cream", Color("#cfc7b8"), Color("#ada494"), "grid", 0.06, 1.3, 0.34, 0.10, 0.02, Vector3(0.55, 0.55, 0.55))
			_materials["tile_cream"] = mtc
			_materials["tile_floor"] = mtc
			return mtc
		"tile_slate", "slate":
			var mts := _make_pbr_mat("tile_slate", Color("#515962"), Color("#373d45"), "grid", 0.07, 1.5, 0.42, 0.12, 0.06, Vector3(0.55, 0.55, 0.55))
			_materials["tile_slate"] = mts
			_materials["slate"] = mts
			return mts
		"leather_dark", "leather":
			var mld := _make_pbr_mat("leather_dark", Color("#2a221d"), Color("#191411"), "grain", 0.18, 1.4, 0.48, 0.14, 0.06, Vector3(0.65, 0.65, 0.65))
			_materials["leather_dark"] = mld
			_materials["leather"] = mld
			return mld
		"fabric_charcoal":
			return _make_pbr_mat("fabric_charcoal", Color("#343940"), Color("#22262b"), "grain", 0.22, 1.3, 0.90, 0.06, 0.0, Vector3(0.8, 0.8, 0.8))
		"fabric_olive":
			return _make_pbr_mat("fabric_olive", Color("#576148"), Color("#3d4531"), "grain", 0.22, 1.3, 0.90, 0.06, 0.0, Vector3(0.8, 0.8, 0.8))
		"fabric_navy":
			return _make_pbr_mat("fabric_navy", Color("#2b3e5a"), Color("#1c293d"), "grain", 0.22, 1.3, 0.90, 0.06, 0.0, Vector3(0.8, 0.8, 0.8))
		"fabric_cream":
			return _make_pbr_mat("fabric_cream", Color("#cbc2b2"), Color("#aba18f"), "grain", 0.22, 1.3, 0.90, 0.06, 0.0, Vector3(0.8, 0.8, 0.8))
		"roof_tar":
			return _make_pbr_mat("roof_tar", Color("#3c3e42"), Color("#282a2d"), "grain", 0.15, 2.0, 0.90, 0.08, 0.02, Vector3(0.28, 0.28, 0.28))
		"corrugated_metal", "metal", "steel":
			return _make_pbr_mat("corrugated", Color("#6a7988"), Color("#4b5866"), "rib", 0.08, 3.0, 0.48, 0.15, 0.75, Vector3(0.38, 0.38, 0.38))
		"metal_yellow":
			return _make_pbr_mat("metal_yellow", Color("#d4a428"), Color("#ab7e16"), "grain", 0.10, 1.0, 0.36, 0.12, 0.55, Vector3(0.45, 0.45, 0.45))
		"metal_white":
			return _make_pbr_mat("metal_white", Color("#cfd4d8"), Color("#aeb5bc"), "panel", 0.08, 0.8, 0.34, 0.10, 0.45, Vector3(0.42, 0.42, 0.42))
		"metal_rust":
			return _make_pbr_mat("metal_rust", Color("#7c4d3a"), Color("#4e2c20"), "grain", 0.18, 2.2, 0.78, 0.16, 0.38, Vector3(0.40, 0.40, 0.40))
		"dark_metal", "gunmetal":
			return _make_pbr_mat("dark_metal", Color("#2a313a"), Color("#1b2027"), "grain", 0.14, 1.2, 0.42, 0.14, 0.80, Vector3(0.45, 0.45, 0.45))
		"chrome", "alloy":
			var mc := StandardMaterial3D.new()
			mc.albedo_color = Color("#dce2e8")
			mc.metallic = 0.94
			mc.roughness = 0.14
			return mc
		"tire_rubber", "rubber":
			return _make_pbr_mat("rubber", Color("#17191d"), Color("#0e1013"), "rib", 0.22, 2.2, 0.88, 0.08, 0.02, Vector3(0.8, 0.8, 0.8))
		"glass_tower", "glass":
			var mg := StandardMaterial3D.new()
			mg.albedo_color = Color("#285569")
			mg.metallic = 0.84
			mg.roughness = 0.10
			mg.clearcoat_enabled = true
			mg.clearcoat = 0.72
			return mg
		"glass_storefront":
			var mgs := StandardMaterial3D.new()
			mgs.albedo_color = Color(0.22, 0.40, 0.48, 0.38)
			mgs.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mgs.metallic = 0.52
			mgs.roughness = 0.06
			mgs.clearcoat_enabled = true
			mgs.clearcoat = 0.85
			return mgs
		"glass_tinted", "windshield":
			var mw := StandardMaterial3D.new()
			mw.albedo_color = Color(0.08, 0.14, 0.18, 0.62)
			mw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mw.metallic = 0.45
			mw.roughness = 0.08
			return mw
		"road_line_yellow":
			var my := StandardMaterial3D.new()
			my.albedo_color = Color("#dfb042")
			my.roughness = 0.64
			return my
		"road_line_white":
			var mwh := StandardMaterial3D.new()
			mwh.albedo_color = Color("#dbd6cb")
			mwh.roughness = 0.64
			return mwh
		"window_lit":
			var ml := StandardMaterial3D.new()
			ml.albedo_color = Color("#f5d292")
			ml.emission_enabled = true
			ml.emission = Color("#ffca75")
			ml.emission_energy_multiplier = 1.45
			ml.roughness = 0.25
			return ml
		"window_dark":
			var md := StandardMaterial3D.new()
			md.albedo_color = Color("#182834")
			md.metallic = 0.7
			md.roughness = 0.14
			return md
		"trunk_palm", "bark":
			return _make_pbr_mat("bark", Color("#7c5d43"), Color("#563e2a"), "plank", 0.16, 2.6, 0.90, 0.08, 0.0, Vector3(0.5, 0.5, 0.5))
		"frond_palm", "foliage":
			return _make_pbr_mat("foliage", Color("#427d43"), Color("#2a582e"), "rib", 0.14, 1.5, 0.74, 0.12, 0.0, Vector3(0.4, 0.4, 0.4))
		"brushed_paint", "car_paint":
			var mp := StandardMaterial3D.new()
			mp.albedo_color = Color("#c85d46")
			mp.metallic = 0.48
			mp.roughness = 0.18
			mp.clearcoat_enabled = true
			mp.clearcoat = 0.9
			mp.clearcoat_roughness = 0.08
			return mp
		_:
			var h: int = absi(k.hash())
			var hue := fmod(float(h % 360) / 360.0, 1.0)
			var col := Color.from_hsv(hue, 0.30, 0.66)
			return _make_pbr_mat("gen_" + k, col, col.darkened(0.22), "grain", 0.12, 1.6, 0.78, 0.10, 0.05, Vector3(0.3, 0.3, 0.3))


func _make_pbr_mat(
	tex_key: String,
	col_a: Color,
	col_b: Color,
	pattern: String,
	noise_freq: float,
	bump_strength: float,
	rough_base: float,
	rough_var: float,
	metallic: float,
	triplanar_scale: Vector3
) -> StandardMaterial3D:
	var pack: Dictionary = _get_or_build_texture_pack(tex_key, col_a, col_b, pattern, noise_freq, bump_strength, rough_base, rough_var)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = pack["albedo"]
	mat.normal_enabled = true
	mat.normal_texture = pack["normal"]
	mat.normal_scale = 0.85
	mat.roughness_texture = pack["roughness"]
	mat.roughness = 1.0
	mat.ao_enabled = true
	mat.ao_texture = pack["ao"]
	mat.ao_light_affect = 0.45
	mat.metallic = metallic
	mat.uv1_triplanar = true
	mat.uv1_scale = triplanar_scale
	mat.uv1_triplanar_sharpness = 4.0
	return mat


func _get_or_build_texture_pack(
	tex_key: String,
	col_a: Color,
	col_b: Color,
	pattern: String,
	noise_freq: float,
	bump_strength: float,
	rough_base: float,
	rough_var: float
) -> Dictionary:
	if _textures.has(tex_key):
		return _textures[tex_key]

	var sz := TEX_SIZE
	var noise := FastNoiseLite.new()
	noise.seed = absi(tex_key.hash()) % 99991 + 7
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = noise_freq
	noise.fractal_octaves = 3
	var n_img := noise.get_seamless_image(sz, sz)
	var n_bytes := n_img.get_data()

	var albedo_bytes := PackedByteArray()
	albedo_bytes.resize(sz * sz * 3)
	var bump_bytes := PackedByteArray()
	bump_bytes.resize(sz * sz)
	var rough_bytes := PackedByteArray()
	rough_bytes.resize(sz * sz)
	var ao_bytes := PackedByteArray()
	ao_bytes.resize(sz * sz)

	for y in range(sz):
		for x in range(sz):
			var idx := y * sz + x
			var nv := float(n_bytes[idx]) / 255.0
			var pat := 0.0
			var ao := 1.0
			match pattern:
				"grid":
					var gx := x % 32
					var gy := y % 32
					if gx < 2 or gy < 2:
						pat = -0.35
						ao = 0.56
					elif gx < 4 or gy < 4:
						ao = 0.84
				"panel":
					var py := y % 32
					if py < 2:
						pat = -0.30
						ao = 0.58
					elif py < 4:
						ao = 0.86
				"brick":
					var row := y / 16
					var by := y % 16
					var bx := (x + (row % 2) * 16) % 32
					if by < 2 or bx < 2:
						pat = -0.45
						ao = 0.48
					else:
						pat = ((float(((row * 31 + (x + (row % 2) * 16) / 32 * 17) % 11)) / 10.0) - 0.5) * 0.25
				"plank":
					if (y % 16) < 2 or ((x + (y / 16) * 29) % 48) < 1:
						pat = -0.38
						ao = 0.54
					else:
						pat = sin(float(x) * 0.2 + nv * 4.0) * 0.08
				"rib":
					pat = sin(float(x) * TAU / 12.0) * 0.35
					ao = 0.78 + 0.22 * sin(float(x) * TAU / 12.0)
				"ripple":
					pat = sin(float(y) * TAU / 16.0 + nv * 3.0) * 0.22
					ao = 0.88 + 0.12 * sin(float(y) * TAU / 16.0 + nv * 3.0)
				_:
					pat = 0.0
					ao = 0.86 + nv * 0.14

			var t := clampf(nv + pat * 0.5, 0.0, 1.0)
			var c := col_b.lerp(col_a, t)
			var a3 := idx * 3
			albedo_bytes[a3] = clampi(int(c.r * 255.0), 0, 255)
			albedo_bytes[a3 + 1] = clampi(int(c.g * 255.0), 0, 255)
			albedo_bytes[a3 + 2] = clampi(int(c.b * 255.0), 0, 255)

			var bh := clampf(nv * 0.7 + (pat + 0.4) * 0.35, 0.0, 1.0)
			bump_bytes[idx] = clampi(int(bh * 255.0), 0, 255)

			var rv := clampf(rough_base + (0.5 - nv) * rough_var - pat * 0.1, 0.04, 0.99)
			rough_bytes[idx] = clampi(int(rv * 255.0), 0, 255)

			ao_bytes[idx] = clampi(int(clampf(ao * (0.90 + nv * 0.10), 0.30, 1.0) * 255.0), 0, 255)

	var albedo_img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGB8, albedo_bytes)
	albedo_img.generate_mipmaps()
	var bump_img := Image.create_from_data(sz, sz, false, Image.FORMAT_L8, bump_bytes)
	bump_img.bump_map_to_normal_map(bump_strength)
	bump_img.generate_mipmaps()
	var rough_img := Image.create_from_data(sz, sz, false, Image.FORMAT_L8, rough_bytes)
	rough_img.generate_mipmaps()
	var ao_img := Image.create_from_data(sz, sz, false, Image.FORMAT_L8, ao_bytes)
	ao_img.generate_mipmaps()

	var pack := {
		"albedo": ImageTexture.create_from_image(albedo_img),
		"normal": ImageTexture.create_from_image(bump_img),
		"roughness": ImageTexture.create_from_image(rough_img),
		"ao": ImageTexture.create_from_image(ao_img),
	}
	_textures[tex_key] = pack
	return pack


## Creates an emissive neon sign StandardMaterial3D with crisp readable 5x7 typography.
func make_sign_material(
	text: String,
	accent_color: Color = Color("#e0a458"),
	bg_color: Color = Color("#0c1218"),
	emission_energy: float = 2.4
) -> StandardMaterial3D:
	var clean := text.to_upper().strip_edges()
	if clean.is_empty():
		clean = "SOLARA"
	if clean.length() > 18:
		clean = clean.substr(0, 18)

	var key := "sign_%s_%s_%s" % [clean, accent_color.to_html(false), bg_color.to_html(false)]
	if _materials.has(key):
		return _materials[key]

	var w := 256
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(bg_color)

	# Draw illuminated neon border (2px inset)
	for x in range(4, w - 4):
		img.set_pixel(x, 4, accent_color)
		img.set_pixel(x, 5, accent_color)
		img.set_pixel(x, h - 5, accent_color)
		img.set_pixel(x, h - 6, accent_color)
	for y in range(4, h - 4):
		img.set_pixel(4, y, accent_color)
		img.set_pixel(5, y, accent_color)
		img.set_pixel(w - 5, y, accent_color)
		img.set_pixel(w - 6, y, accent_color)

	# Compute scale so text fits cleanly inside border
	var cols := clean.length() * 6 - 1
	var scale := maxi(2, mini(5, int((w - 28) / maxf(float(cols), 1.0))))
	var text_w := cols * scale
	var text_h := 7 * scale
	var start_x := (w - text_w) / 2
	var start_y := (h - text_h) / 2
	var halo := accent_color.lerp(bg_color, 0.55)
	var core_col := accent_color.lightened(0.32)

	for ci in range(clean.length()):
		var ch := clean.substr(ci, 1)
		var rows: Array = GLYPHS_5X7.get(ch, GLYPHS_5X7[" "])
		var gx := start_x + ci * 6 * scale
		for ry in range(7):
			var mask := int(rows[ry])
			for rx in range(5):
				if ((mask >> (4 - rx)) & 1) == 1:
					var px0 := gx + rx * scale
					var py0 := start_y + ry * scale
					for dy in range(-1, scale + 1):
						for dx in range(-1, scale + 1):
							var px := px0 + dx
							var py := py0 + dy
							if px >= 7 and px < w - 7 and py >= 7 and py < h - 7:
								if dx >= 0 and dx < scale and dy >= 0 and dy < scale:
									img.set_pixel(px, py, core_col)
								elif img.get_pixel(px, py) == bg_color:
									img.set_pixel(px, py, halo)

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.emission_enabled = true
	mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	mat.emission_texture = tex
	mat.emission = Color.WHITE
	mat.emission_energy_multiplier = emission_energy
	mat.roughness = 0.25
	mat.uv1_triplanar = false
	_materials[key] = mat
	return mat


## Returns one of 3 original procedural CC0 WAV music loops (0, 1, 2) or null for station 3 (Off).
func get_radio_stream(station_idx: int) -> AudioStreamWAV:
	var idx := posmod(station_idx, 4)
	if idx == 3:
		return null
	if _radio_streams.has(idx):
		return _radio_streams[idx]
	var wav := _synth_radio_loop(idx)
	_radio_streams[idx] = wav
	return wav


## Returns a cached procedural 16-bit PCM SFX AudioStreamWAV.
func get_sfx_stream(sfx_name: String) -> AudioStreamWAV:
	var key := sfx_name.to_lower().strip_edges()
	if _sfx_streams.has(key):
		return _sfx_streams[key]
	var wav := _synth_sfx(key)
	_sfx_streams[key] = wav
	return wav


## Returns a cached looping procedural ambient AudioStreamWAV.
func get_ambient_stream(amb_name: String) -> AudioStreamWAV:
	var key := amb_name.to_lower().strip_edges()
	if _ambient_streams.has(key):
		return _ambient_streams[key]
	var wav := _synth_ambient_loop(key)
	_ambient_streams[key] = wav
	return wav


func _get_sfx_bus(key: String) -> String:
	if key in ["ui_click", "ui", "ui_open", "ui_close", "mission_notify", "purchase_ok", "buy", "cash"]:
		return "UI"
	if key in ["engine_idle", "engine_rev", "brake", "tyre_screech", "horn", "siren", "door_open", "door_close", "indicator"]:
		return "Vehicle"
	if key in ["thunder", "splash"]:
		return "Ambience"
	return "SFX"


## Plays a procedural SFX at optional 3D world position (or 2D if Vector3.ZERO).
func play_sfx(sfx_name: String, pos: Vector3 = Vector3.ZERO, volume_db: float = 0.0) -> void:
	var key := sfx_name.to_lower().strip_edges()
	var stream := get_sfx_stream(key)
	if stream == null:
		return
	var bus_name := _get_sfx_bus(key)
	if pos == Vector3.ZERO:
		if _sfx_2d_players.is_empty():
			return
		var p := _sfx_2d_players[_sfx_2d_idx % _sfx_2d_players.size()]
		_sfx_2d_idx += 1
		p.bus = bus_name
		p.stream = stream
		p.volume_db = volume_db
		p.play()
	else:
		if _sfx_3d_players.is_empty():
			return
		var p3 := _sfx_3d_players[_sfx_3d_idx % _sfx_3d_players.size()]
		_sfx_3d_idx += 1
		p3.bus = bus_name
		p3.global_position = pos
		p3.stream = stream
		p3.volume_db = volume_db
		p3.play()


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v := clampi(int(clampf(samples[i], -0.98, 0.98) * 32767.0), -32767, 32767)
		pcm[i * 2] = v & 0xFF
		pcm[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _synth_radio_loop(idx: int) -> AudioStreamWAV:
	var bpm := 108.0 if idx == 0 else (124.0 if idx == 1 else 102.0)
	var beat_sec := 60.0 / bpm
	var total_beats := 16
	var total_sec := beat_sec * float(total_beats)
	var n := int(total_sec * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)

	# 4-bar chord roots & triads/7ths (Hz)
	var chords := []
	var bass_roots := []
	if idx == 0:
		# Solara Sunset FM: warm Fmaj7 - Em7 - Dm9 - Cmaj7 synthwave Rhodes
		chords = [
			[174.61, 220.00, 261.63, 329.63],
			[164.81, 196.00, 246.94, 293.66],
			[146.83, 174.61, 220.00, 329.63],
			[130.81, 164.81, 196.00, 246.94],
		]
		bass_roots = [87.31, 82.41, 73.42, 65.41]
	elif idx == 1:
		# Bayview Bass: Am - F - C - G electro groove
		chords = [
			[220.00, 261.63, 329.63],
			[174.61, 220.00, 261.63],
			[130.81, 164.81, 196.00],
			[196.00, 246.94, 293.66],
		]
		bass_roots = [55.00, 87.31, 65.41, 98.00]
	else:
		# Tropico Coast: C - G - Am - F sunlit coastal marimba
		chords = [
			[261.63, 329.63, 392.00, 523.25],
			[196.00, 246.94, 293.66, 392.00],
			[220.00, 261.63, 329.63, 440.00],
			[174.61, 220.00, 261.63, 349.23],
		]
		bass_roots = [65.41, 98.00, 55.00, 87.31]

	var seed_val := 1337 + idx * 97
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var beat_f := t / beat_sec
		var bar := clampi(int(beat_f / 4.0), 0, 3)
		var beat_in_bar := fmod(beat_f, 4.0)
		var sub_beat := fmod(beat_f * 2.0, 1.0)
		var beat_phase := fmod(beat_f, 1.0)

		var s := 0.0
		# Warm chord pad / Rhodes
		var chord: Array = chords[bar]
		var pad_env := 0.55 + 0.45 * sin(beat_in_bar / 4.0 * PI)
		for ci in range(chord.size()):
			var f := float(chord[ci])
			if idx == 0:
				s += sin(TAU * f * t + 0.35 * sin(TAU * f * 2.0 * t)) * 0.085 * pad_env
			elif idx == 1:
				var arp_i := int(beat_f * 2.0) % chord.size()
				if ci == arp_i:
					var pluck := exp(-sub_beat * 6.5)
					var sq := 1.0 if sin(TAU * f * t) >= 0.0 else -1.0
					s += (sin(TAU * f * t) * 0.6 + sq * 0.4) * 0.17 * pluck
			else:
				var m_i := int(beat_f * 2.0) % chord.size()
				if ci == m_i:
					var hit := exp(-sub_beat * 8.0)
					s += (sin(TAU * f * t) + 0.35 * sin(TAU * f * 3.0 * t) * exp(-sub_beat * 14.0)) * 0.22 * hit

		# Bassline
		var bf := float(bass_roots[bar])
		var bass_env := exp(-sub_beat * (4.0 if idx == 1 else 2.6))
		if idx == 1:
			s += (sin(TAU * bf * t) + 0.35 * sin(TAU * bf * 2.0 * t)) * 0.26 * bass_env
		else:
			s += sin(TAU * bf * t) * 0.22 * (0.5 + 0.5 * bass_env)

		# Kick drum on quarter beats
		if beat_phase < 0.22:
			var k_t := beat_phase * beat_sec
			var k_f := 135.0 * exp(-k_t * 28.0) + 46.0
			var k_env := exp(-k_t * 16.0)
			s += sin(TAU * k_f * k_t) * k_env * (0.34 if idx == 1 else 0.24)

		# Crisp shaker / hi-hat on offbeats
		seed_val = (seed_val * 1664525 + 1013904223) & 0x7FFFFFFF
		var noise_v := (float(seed_val % 2000) / 1000.0) - 1.0
		if sub_beat > 0.5 and sub_beat < 0.62:
			s += noise_v * exp(-(sub_beat - 0.5) * 34.0) * 0.08

		# Smooth loop crossfade at first & last 40ms
		var edge := 1.0
		if i < 800:
			edge = float(i) / 800.0
		elif i > n - 800:
			edge = float(n - i) / 800.0
		buf[i] = clampf(s * edge, -0.95, 0.95)

	return _make_wav(buf, true)


func _synth_ambient_loop(key: String) -> AudioStreamWAV:
	var dur := 3.0
	var n := int(dur * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng: int = absi(key.hash()) + 90125
	var lp := 0.0
	var lp2 := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		rng = (rng * 1664525 + 1013904223) & 0x7FFFFFFF
		var white := (float(rng % 2000) / 1000.0) - 1.0
		lp = lp * 0.96 + white * 0.04
		lp2 = lp2 * 0.85 + white * 0.15
		var s := 0.0
		match key:
			"amb_city":
				var hum := sin(TAU * 68.0 * t) * 0.06 + sin(TAU * 136.0 * t) * 0.025
				s = lp * 0.34 + hum * (0.75 + 0.25 * sin(TAU * t / dur))
			"amb_wind":
				var gust := 0.55 + 0.45 * sin(TAU * t / dur)
				s = lp2 * 0.28 * gust + lp * 0.18
			"amb_rain":
				s = white * 0.12 + lp2 * 0.28
			"amb_birds":
				var ph := fmod(t, 1.5)
				var chirp := 0.0
				if ph > 0.18 and ph < 0.32:
					var u := (ph - 0.18) / 0.14
					chirp = sin(TAU * (2400.0 + 950.0 * sin(u * PI)) * t) * sin(u * PI) * 0.14
				elif ph > 0.38 and ph < 0.48:
					var u2 := (ph - 0.38) / 0.10
					chirp = sin(TAU * (2900.0 - 650.0 * u2) * t) * sin(u2 * PI) * 0.10
				s = lp * 0.08 + chirp
			"amb_interior":
				s = sin(TAU * 60.0 * t) * 0.04 + lp * 0.09
			"amb_shop":
				s = sin(TAU * 120.0 * t) * 0.02 + lp * 0.12 + sin(TAU * 261.63 * t) * 0.015 * (0.5 + 0.5 * sin(TAU * t * 0.5))
			_:
				s = lp * 0.14
		var edge := 1.0
		if i < 660:
			edge = float(i) / 660.0
		elif i > n - 660:
			edge = float(n - i) / 660.0
		buf[i] = clampf(s * edge, -0.95, 0.95)
	return _make_wav(buf, true)


func _synth_sfx(key: String) -> AudioStreamWAV:
	var dur := 0.22
	match key:
		"smg":
			dur = 0.11
		"rifle":
			dur = 0.24
		"shotgun":
			dur = 0.36
		"explosion":
			dur = 0.78
		"splash":
			dur = 0.42
		"horn":
			dur = 0.38
		"siren":
			dur = 1.15
		"thunder":
			dur = 1.40
		"ui_click", "ui", "indicator":
			dur = 0.06
		"ui_open", "ui_close":
			dur = 0.12
		"footstep_concrete", "footstep_sand", "footstep_grass", "footstep_wood", "footstep_water":
			dur = 0.13
		"jump":
			dur = 0.14
		"land":
			dur = 0.18
		"reload":
			dur = 0.36
		"interact", "door_open", "door_close":
			dur = 0.22
		"engine_idle":
			dur = 0.48
		"engine_rev":
			dur = 0.44
		"brake", "tyre_screech":
			dur = 0.34
		"mission_notify":
			dur = 0.48
		"purchase_ok", "pickup", "cash", "buy", "door", "enter":
			dur = 0.28
		_:
			dur = 0.20

	var n := int(dur * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng: int = absi(key.hash()) + 4242

	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var u := float(i) / maxf(float(n), 1.0)
		rng = (rng * 1664525 + 1013904223) & 0x7FFFFFFF
		var noise := (float(rng % 2000) / 1000.0) - 1.0
		var s := 0.0

		match key:
			"pistol", "gunshot", "shoot":
				s = noise * exp(-t * 28.0) * 0.65 + sin(TAU * (180.0 * exp(-t * 24.0) + 55.0) * t) * exp(-t * 22.0) * 0.55
			"smg":
				s = noise * exp(-t * 42.0) * 0.55 + sin(TAU * 220.0 * t) * exp(-t * 36.0) * 0.45
			"rifle":
				s = noise * exp(-t * 22.0) * 0.70 + sin(TAU * (240.0 * exp(-t * 20.0) + 70.0) * t) * exp(-t * 18.0) * 0.50
			"shotgun":
				s = noise * exp(-t * 12.0) * 0.78 + sin(TAU * (140.0 * exp(-t * 14.0) + 42.0) * t) * exp(-t * 11.0) * 0.65
			"reload":
				var c1 := sin(TAU * 1350.0 * t) * exp(-t * 65.0) * 0.35
				var c2 := sin(TAU * 980.0 * maxf(0.0, t - 0.14)) * exp(-maxf(0.0, t - 0.14) * 52.0) * (0.38 if t >= 0.14 else 0.0)
				var c3 := noise * exp(-maxf(0.0, t - 0.24) * 48.0) * (0.28 if t >= 0.24 else 0.0)
				s = c1 + c2 + c3
			"melee", "punch":
				s = sin(TAU * (120.0 * exp(-t * 18.0) + 48.0) * t) * exp(-t * 18.0) * 0.65 + noise * exp(-t * 32.0) * 0.25
			"hit", "impact":
				s = sin(TAU * 95.0 * t) * exp(-t * 26.0) * 0.55 + noise * exp(-t * 30.0) * 0.35
			"footstep_concrete":
				s = noise * exp(-t * 58.0) * 0.38 + sin(TAU * 140.0 * t) * exp(-t * 50.0) * 0.24
			"footstep_sand":
				s = noise * exp(-t * 24.0) * 0.26 * sin(minf(u * 4.0, 1.0) * PI * 0.5)
			"footstep_grass":
				s = noise * exp(-t * 32.0) * 0.22
			"footstep_wood":
				s = sin(TAU * 165.0 * t) * exp(-t * 40.0) * 0.38 + noise * exp(-t * 48.0) * 0.20
			"footstep_water":
				s = noise * exp(-t * 18.0) * 0.34 + sin(TAU * 280.0 * t) * exp(-t * 30.0) * 0.16
			"jump":
				s = sin(TAU * (120.0 + 140.0 * u) * t) * exp(-t * 18.0) * 0.25 + noise * exp(-t * 30.0) * 0.16
			"land":
				s = sin(TAU * (105.0 * exp(-t * 18.0) + 42.0) * t) * exp(-t * 20.0) * 0.45 + noise * exp(-t * 34.0) * 0.25
			"explosion":
				var sub := sin(TAU * (92.0 * exp(-t * 4.5) + 32.0) * t) * exp(-t * 3.8)
				s = (sub * 0.7 + noise * exp(-t * 5.0) * 0.6) * (1.0 - smoothstep(0.75, 1.0, u))
			"splash":
				s = noise * sin(minf(u * 4.5, 1.0) * PI * 0.5) * exp(-t * 5.5) * 0.55
			"engine_idle":
				var fe := 56.0 + 8.0 * sin(u * TAU * 4.0)
				s = (sin(TAU * fe * t) * 0.55 + sin(TAU * fe * 2.0 * t) * 0.28 + noise * 0.08) * 0.36
			"engine_rev":
				var fr := 72.0 + 95.0 * sin(u * PI)
				s = (sin(TAU * fr * t) * 0.5 + sin(TAU * fr * 2.0 * t) * 0.28 + noise * 0.12) * 0.42
			"brake":
				s = sin(TAU * (1480.0 - 260.0 * u) * t) * 0.18 * (1.0 - u) + noise * exp(-t * 8.0) * 0.16
			"tyre_screech":
				s = (sin(TAU * (1180.0 + 80.0 * sin(t * 28.0)) * t) * 0.26 + noise * 0.24) * sin(u * PI)
			"door_open":
				s = sin(TAU * 220.0 * t) * exp(-t * 18.0) * 0.32 + noise * exp(-t * 26.0) * 0.20
			"door_close":
				s = sin(TAU * (110.0 * exp(-t * 22.0) + 48.0) * t) * exp(-t * 16.0) * 0.46 + noise * exp(-t * 36.0) * 0.22
			"indicator":
				s = sin(TAU * (760.0 if t < 0.028 else 540.0) * t) * exp(-t * 95.0) * 0.25
			"horn":
				var env := minf(t * 25.0, 1.0) * minf((dur - t) * 20.0, 1.0)
				s = (sin(TAU * 349.23 * t) + sin(TAU * 440.0 * t) + 0.25 * sin(TAU * 698.46 * t)) * 0.24 * env
			"siren":
				var freq := 680.0 + 260.0 * sin(u * TAU)
				var env := minf(t * 14.0, 1.0) * minf((dur - t) * 14.0, 1.0)
				s = sin(TAU * freq * t) * 0.35 * env
			"pickup", "cash", "buy", "purchase_ok":
				var f1 := 659.25 if t < 0.09 else 987.77
				s = sin(TAU * f1 * t) * exp(-fmod(t, 0.09 if t < 0.09 else 0.19) * 12.0) * 0.40
			"mission_notify":
				var fm := 523.25 if t < 0.14 else (659.25 if t < 0.28 else 783.99)
				s = sin(TAU * fm * t) * exp(-fmod(t, 0.14) * 9.0) * 0.34
			"interact", "door", "enter":
				var fd := 440.0 if t < 0.1 else 587.33
				s = sin(TAU * fd * t) * exp(-t * 12.0) * 0.34
			"ui_open":
				s = sin(TAU * (520.0 + 380.0 * u) * t) * exp(-t * 26.0) * 0.28
			"ui_close":
				s = sin(TAU * (780.0 - 340.0 * u) * t) * exp(-t * 26.0) * 0.26
			"ui_click", "ui":
				s = sin(TAU * 920.0 * t) * exp(-t * 85.0) * 0.30
			"thunder":
				s = (noise * exp(-t * 2.1) * 0.55 + sin(TAU * (52.0 + 18.0 * sin(t * 9.0)) * t) * exp(-t * 2.4) * 0.45) * minf(t * 8.0, 1.0)
			_:
				s = sin(TAU * 440.0 * t) * exp(-t * 20.0) * 0.35

		buf[i] = clampf(s, -0.95, 0.95)

	return _make_wav(buf, false)
