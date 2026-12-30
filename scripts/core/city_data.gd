extends Node

## Static world geometry, districts, shops, vehicle/weapon specs, and deterministic
## terrain/road/signal queries for VICE NATION — Solara Bay.

const WORLD_HALF: float = 800.0
const WORLD_SIZE: float = 1600.0
const ROAD_XS: Array[float] = [-520.0, -320.0, -120.0, 80.0, 280.0]
const ROAD_ZS: Array[float] = [-520.0, -320.0, -120.0, 80.0, 280.0, 480.0]
const ROAD_WIDTH: float = 16.0
const LANE_OFFSET: float = 4.0
const SIDEWALK_WIDTH: float = 3.5
const WATER_Y: float = -1.2
const COAST_X: float = 355.0
const BAY_Z: float = 535.0
const SPAWN_POS: Vector3 = Vector3(24.0, 0.0, 24.0)

# Canonical world landmark rectangles (shared across Terrain, Buildings, AI & UI Maps)
const BOARDWALK_RECT := Rect2(337.0, 90.0, 10.0, 230.0)
const OCEAN_PIER_RECT := Rect2(347.0, 205.75, 84.0, 8.5)
const OCEAN_PIER_PAVILION_RECT := Rect2(413.0, 196.0, 18.0, 28.0)
const PORT_SEAWALL_RECT := Rect2(-265.0, 492.0, 430.0, 14.0)
const PORT_DOCK_RECTS: Array[Rect2] = [
	Rect2(-199.0, 504.0, 18.0, 56.0),
	Rect2(-57.0, 504.0, 18.0, 56.0),
	Rect2(13.0, 504.0, 18.0, 56.0),
]
const MARINA_RECT := Rect2(166.5, 491.0, 165.0, 90.0)
const MARINA_MAIN_PIER_RECT := Rect2(245.7, 508.0, 4.6, 70.0)
const HIGHWAY_RECT := Rect2(268.0, -430.0, 24.0, 390.0)
const OUTER_CAY_ROADS: Array[Dictionary] = [
	{"from": Vector2(-120.0, 680.0), "to": Vector2(-120.0, 758.0), "width": 16.0},
	{"from": Vector2(80.0, 680.0), "to": Vector2(80.0, 758.0), "width": 16.0},
	{"from": Vector2(-120.0, 758.0), "to": Vector2(80.0, 758.0), "width": 16.0},
]
const SECONDARY_ROADS: Array[Dictionary] = [
	# Residential loop lanes in Palms Suburbs & commercial access drives
	{"from": Vector2(-220.0, -320.0), "to": Vector2(-220.0, -120.0), "width": 10.0, "kind": "residential"},
	{"from": Vector2(-420.0, -320.0), "to": Vector2(-420.0, -120.0), "width": 10.0, "kind": "residential"},
	{"from": Vector2(-120.0, -420.0), "to": Vector2(-320.0, -420.0), "width": 10.0, "kind": "residential"},
	{"from": Vector2(80.0, -220.0), "to": Vector2(280.0, -220.0), "width": 11.0, "kind": "commercial"},
	{"from": Vector2(-120.0, 380.0), "to": Vector2(80.0, 380.0), "width": 11.0, "kind": "industrial"},
]
const PARKS: Array[Dictionary] = [
	{"id": "central_plaza", "name": "Solara Civic Plaza", "rect": Rect2(-52.0, -42.0, 96.0, 98.0), "kind": "plaza"},
	{"id": "palms_rec", "name": "Palms Recreation Park", "rect": Rect2(-294.0, -294.0, 148.0, 148.0), "kind": "recreation"},
	{"id": "old_town_square", "name": "Old Town Courtyard", "rect": Rect2(-290.0, 118.0, 70.0, 62.0), "kind": "park"},
	{"id": "harbor_promenade", "name": "Bayview Promenade", "rect": Rect2(174.0, 384.0, 144.0, 92.0), "kind": "waterfront"},
]
const PARKING_LOTS: Array[Dictionary] = [
	{"id": "dt_garage_lot", "name": "Downtown Parking Plaza", "rect": Rect2(14.0, -96.0, 56.0, 34.0)},
	{"id": "mall_lot", "name": "Solara Mall Parking", "rect": Rect2(108.0, 142.0, 64.0, 44.0)},
	{"id": "port_lot", "name": "Port Freight Staging", "rect": Rect2(-104.0, 358.0, 80.0, 46.0)},
	{"id": "beach_lot", "name": "Coral Beach Lot", "rect": Rect2(296.0, 224.0, 24.0, 48.0)},
]

# Dynamic runtime building footprint registry populated by BuildingFactory.build_world()
var _building_footprints: Array[Dictionary] = []

const COLORS: Dictionary = {
	"obsidian": Color("#0c1218"),
	"panel": Color("#131d27"),
	"ivory": Color("#f4efe6"),
	"amber": Color("#e0a458"),
	"coral": Color("#d96b52"),
	"teal": Color("#4ba3a6"),
	"ocean_slate": Color("#1f3b4d"),
	"sand": Color("#e5c896"),
	"turf": Color("#4e8452"),
	"swamp": Color("#384a36"),
}

const QUALITY_PRESETS: Dictionary = {
	"Low": {
		"render_scale": 0.75,
		"msaa": 0,
		"shadow_size": 1024,
		"shadow_dist": 0.0,
		"glow": false,
		"fog_density": 0.0022,
		"max_traffic": 10,
		"max_npcs": 16,
		"rain_count": 250,
	},
	"Medium": {
		"render_scale": 0.90,
		"msaa": 1,
		"shadow_size": 2048,
		"shadow_dist": 90.0,
		"glow": true,
		"fog_density": 0.0018,
		"max_traffic": 18,
		"max_npcs": 28,
		"rain_count": 650,
	},
	"High": {
		"render_scale": 1.0,
		"msaa": 2,
		"shadow_size": 2048,
		"shadow_dist": 150.0,
		"glow": true,
		"fog_density": 0.0014,
		"max_traffic": 26,
		"max_npcs": 42,
		"rain_count": 1100,
	},
	"Ultra": {
		"render_scale": 1.0,
		"msaa": 2,
		"shadow_size": 4096,
		"shadow_dist": 240.0,
		"glow": true,
		"fog_density": 0.0011,
		"max_traffic": 36,
		"max_npcs": 56,
		"rain_count": 1600,
	},
}

const DISTRICTS: Array[Dictionary] = [
	{"id": "downtown", "name": "Downtown Towers", "x": 0.0, "z": 0.0, "radius": 185.0, "color": Color("#e0a458")},
	{"id": "beach", "name": "Coral Beach", "x": 420.0, "z": 30.0, "radius": 190.0, "color": Color("#f0c674")},
	{"id": "boardwalk", "name": "Sunset Boardwalk", "x": 350.0, "z": 210.0, "radius": 125.0, "color": Color("#eb9462")},
	{"id": "suburbs", "name": "Palms Suburbs", "x": -220.0, "z": -260.0, "radius": 220.0, "color": Color("#78b878")},
	{"id": "old_town", "name": "Old Town", "x": -220.0, "z": 180.0, "radius": 165.0, "color": Color("#d96b52")},
	{"id": "port", "name": "Commercial Port", "x": -40.0, "z": 410.0, "radius": 165.0, "color": Color("#7b8fa1")},
	{"id": "marina", "name": "Bayview Marina", "x": 240.0, "z": 470.0, "radius": 140.0, "color": Color("#4ba3a6")},
	{"id": "highway", "name": "Coastal Highway", "x": 280.0, "z": -220.0, "radius": 180.0, "color": Color("#9daab8")},
	{"id": "bridges", "name": "Harbor Bridges", "x": -20.0, "z": 580.0, "radius": 145.0, "color": Color("#63b4b8")},
	{"id": "swamps", "name": "Mangrove Swamps", "x": -480.0, "z": 470.0, "radius": 210.0, "color": Color("#4a7c59")},
	{"id": "outer_cay", "name": "Outer Cay", "x": 50.0, "z": 725.0, "radius": 230.0, "color": Color("#5cc4b0")},
]

const SHOPS: Array[Dictionary] = [
	{
		"id": "clothing",
		"category": "clothing",
		"name": "Solara Threads",
		"x": 56.0,
		"z": -30.0,
		"yaw": PI * 0.5,
		"color": Color("#e0a458"),
		"items": [
			{"id": "coastal", "name": "Coastal Linen", "price": 250, "desc": "Breezy ivory shirt & ocean slacks"},
			{"id": "street", "name": "Solara Street", "price": 320, "desc": "Coral bomber jacket & dark denim"},
			{"id": "resort", "name": "Sunset Resort", "price": 420, "desc": "Teal resort camp shirt & chinos"},
			{"id": "tactical", "name": "Night Tactical", "price": 680, "desc": "Stealth slate rig with reinforced seams"},
		],
	},
	{
		"id": "guns",
		"category": "guns",
		"name": "Bayside Armory",
		"x": -144.0,
		"z": 40.0,
		"yaw": PI * 0.5,
		"color": Color("#d96b52"),
		"items": [
			{"id": "pistol", "name": "Coral 9mm + 24 Ammo", "price": 450, "desc": "Reliable sidearm with crisp balance", "weapon_id": "pistol", "ammo": 24},
			{"id": "smg", "name": "Bayline SMG + 60 Ammo", "price": 1100, "desc": "Compact rapid-fire submachine gun", "weapon_id": "smg", "ammo": 60},
			{"id": "shotgun", "name": "Harbor 12G + 16 Ammo", "price": 1600, "desc": "Heavy close-quarters pump scattergun", "weapon_id": "shotgun", "ammo": 16},
			{"id": "rifle", "name": "Vega Carbine + 60 Ammo", "price": 2200, "desc": "Accurate automatic assault carbine", "weapon_id": "rifle", "ammo": 60},
			{"id": "ammo_pack", "name": "Universal Ammo Crate", "price": 220, "desc": "Refills ammo for all owned firearms"},
			{"id": "armor", "name": "Kevlar Vest (+100 Armor)", "price": 500, "desc": "Full ballistic chest protection", "armor": 100.0},
		],
	},
	{
		"id": "food",
		"category": "food",
		"name": "Tropico Diner",
		"x": 104.0,
		"z": 20.0,
		"yaw": -PI * 0.5,
		"color": Color("#eb9462"),
		"items": [
			{"id": "cafecito", "name": "Solara Cafecito", "price": 18, "hp": 12.0, "stamina": 60.0, "desc": "Sweet espresso boost"},
			{"id": "fish_tacos", "name": "Coral Fish Tacos", "price": 35, "hp": 35.0, "stamina": 35.0, "desc": "Grilled snapper & citrus slaw"},
			{"id": "mango_bowl", "name": "Mango Sunrise Bowl", "price": 28, "hp": 25.0, "stamina": 50.0, "desc": "Fresh fruit, coconut & granola"},
			{"id": "bodega_plate", "name": "Harbor Platter", "price": 55, "hp": 65.0, "stamina": 45.0, "desc": "Full hot meal restoring health"},
		],
	},
	{
		"id": "barber",
		"category": "barber",
		"name": "Clip & Tide Barber",
		"x": -144.0,
		"z": 140.0,
		"yaw": PI * 0.5,
		"color": Color("#4ba3a6"),
		"items": [
			{"id": "style_fade", "name": "Clean Fade Cut", "price": 90, "hair_style": "Fade", "desc": "Sharp coastal taper fade"},
			{"id": "style_swept", "name": "Ocean Swept", "price": 110, "hair_style": "Swept", "desc": "Wind-brushed coastal volume"},
			{"id": "style_bob", "name": "Solara Bob", "price": 120, "hair_style": "Bob", "desc": "Classic layered chin-length cut"},
			{"id": "style_buzz", "name": "Street Buzz", "price": 70, "hair_style": "Buzz", "desc": "Low-maintenance close crop"},
			{"id": "dye_amber", "name": "Sunset Amber Tint", "price": 140, "hair_color": Color("#b87333"), "desc": "Warm sunlit copper dye"},
			{"id": "dye_obsidian", "name": "Midnight Obsidian", "price": 100, "hair_color": Color("#1b1716"), "desc": "Deep natural black"},
			{"id": "dye_espresso", "name": "Roasted Espresso", "price": 110, "hair_color": Color("#3a251c"), "desc": "Rich warm dark brown"},
			{"id": "dye_platinum", "name": "Coastal Platinum", "price": 180, "hair_color": Color("#dfd8c8"), "desc": "Sun-bleached silver blonde"},
			{"id": "dye_crimson", "name": "Coral Crimson", "price": 170, "hair_color": Color("#8b2e2e"), "desc": "Deep sunset crimson tint"},
			{"id": "dye_teal", "name": "Lagoon Teal", "price": 175, "hair_color": Color("#3b8a8d"), "desc": "Coastal electric teal streak"},
		],
	},
	{
		"id": "dealer",
		"category": "dealer",
		"name": "Solara Auto Gallery",
		"x": 252.0,
		"z": -40.0,
		"yaw": PI * 0.5,
		"color": Color("#e0a458"),
		"items": [
			{"id": "bike", "name": "Costa 600 Moto", "price": 3200, "vehicle_type": "bike", "desc": "Agile twin-cylinder coastal sportbike"},
			{"id": "sedan", "name": "Solara Sedan", "price": 4500, "vehicle_type": "sedan", "desc": "Balanced four-door daily cruiser"},
			{"id": "suv", "name": "Palma Explorer SUV", "price": 7600, "vehicle_type": "suv", "desc": "Spacious all-weather family SUV"},
			{"id": "truck", "name": "Manglar Hauler", "price": 6800, "vehicle_type": "truck", "desc": "High-torque heavy utility pickup"},
			{"id": "van", "name": "Harbor Crew Van", "price": 5400, "vehicle_type": "van", "desc": "Full-size coastal utility van"},
			{"id": "boat", "name": "Solara Interceptor Boat", "price": 9500, "vehicle_type": "boat", "desc": "Fast V-hull craft moored at Bayview Marina"},
			{"id": "sports", "name": "Dorado GT Coupe", "price": 12000, "vehicle_type": "sports", "desc": "High-speed coastal grand tourer"},
		],
	},
	{
		"id": "garage",
		"category": "garage",
		"name": "Bayline Customs",
		"x": -96.0,
		"z": 340.0,
		"yaw": -PI * 0.5,
		"color": Color("#7b8fa1"),
		"items": [
			{"id": "repair_full", "name": "Full Body & Engine Repair", "price": 250, "desc": "Restores active vehicle to 100% hull & fuel"},
			{"id": "turbo_tune", "name": "Twin-Scroll Turbo Tune", "price": 1400, "desc": "+18% top speed & acceleration on current ride"},
			{"id": "respray_amber", "name": "Sunset Amber Respray", "price": 400, "color": Color("#e09132"), "desc": "Metallic coastal gold-amber paint"},
			{"id": "respray_teal", "name": "Lagoon Teal Respray", "price": 400, "color": Color("#2d8b8e"), "desc": "Deep ocean metallic teal paint"},
			{"id": "respray_crimson", "name": "Coral Crimson Respray", "price": 450, "color": Color("#b8333a"), "desc": "Glossy crimson street finish"},
			{"id": "respray_obsidian", "name": "Obsidian Matte Respray", "price": 450, "color": Color("#1c2128"), "desc": "Stealth satin obsidian coat"},
		],
	},
	{
		"id": "market",
		"category": "market",
		"name": "Coral Market",
		"x": 304.0,
		"z": 180.0,
		"yaw": -PI * 0.5,
		"color": Color("#5cc4b0"),
		"items": [
			{"id": "medkit", "name": "Trauma Medkit", "price": 180, "inv_id": "medkit", "desc": "Carryable kit (+50 Health on use)"},
			{"id": "armor_plate", "name": "Ballistic Plate", "price": 260, "inv_id": "armor_plate", "desc": "Spare vest insert (+50 Armor on use)"},
			{"id": "energy_drink", "name": "Solara Surge Drink", "price": 45, "inv_id": "energy_drink", "desc": "Instant stamina refill (+100 Stamina)"},
			{"id": "snacks", "name": "Tropical Trail Pack", "price": 30, "inv_id": "snacks", "desc": "Quick snack (+20 Health & +30 Stamina)"},
		],
	},
	{
		"id": "safehouse",
		"category": "safehouse",
		"name": "Paloma Loft Safehouse",
		"x": -20.0,
		"z": -144.0,
		"yaw": 0.0,
		"color": Color("#f4efe6"),
		"items": [
			{"id": "rest_save", "name": "Rest & Save Progress (+6h)", "price": 0, "desc": "Full heal, advance 6 hours, save to disk"},
			{"id": "swap_protagonist", "name": "Swap Protagonist (Rafe / Cami)", "price": 0, "desc": "Switch active playable lead character"},
			{"id": "equip_coastal", "name": "Wear Coastal Linen", "price": 0, "outfit_id": "coastal", "desc": "Equip Coastal Linen from wardrobe"},
			{"id": "refill_stash", "name": "Stash Medkit & Ammo", "price": 150, "desc": "Top up pistol ammo & emergency medkit"},
		],
	},
	{
		"id": "petrol_station",
		"category": "petrol_station",
		"name": "Solara Fuel & Mart",
		"x": 182.0,
		"z": -222.0,
		"yaw": PI * 0.5,
		"color": Color("#e0a458"),
		"items": [
			{"id": "refuel_full", "name": "Full Tank Refuel (93 Octane)", "price": 85, "fuel_amount": 150.0, "desc": "Refills your active or parked vehicle tank to 100%"},
			{"id": "refuel_half", "name": "Quick Splash (+50% Fuel)", "price": 45, "fuel_amount": 60.0, "desc": "Fast top-up at the pump"},
			{"id": "energy_drink", "name": "Solara Surge Drink", "price": 45, "inv_id": "energy_drink", "desc": "Cold drink from station cooler (+100 Stamina)"},
			{"id": "snacks", "name": "Highway Snack Pack", "price": 30, "inv_id": "snacks", "desc": "Travel snack (+20 Health & +30 Stamina)"},
		],
	},
]

const VEHICLE_SPECS: Dictionary = {
	"sedan": {
		"id": "sedan", "name": "Solara Sedan", "max_speed": 32.0, "accel": 16.0, "brake": 26.0,
		"grip": 0.92, "mass": 1450.0, "length": 4.4, "width": 1.85, "height": 1.45,
		"hull_max": 100.0, "fuel_cap": 100.0, "price": 4500, "is_watercraft": false,
	},
	"sports": {
		"id": "sports", "name": "Dorado GT", "max_speed": 46.0, "accel": 24.0, "brake": 32.0,
		"grip": 0.96, "mass": 1280.0, "length": 4.3, "width": 1.92, "height": 1.24,
		"hull_max": 90.0, "fuel_cap": 95.0, "price": 12000, "is_watercraft": false,
	},
	"suv": {
		"id": "suv", "name": "Palma Explorer SUV", "max_speed": 30.0, "accel": 14.5, "brake": 24.0,
		"grip": 0.89, "mass": 2150.0, "length": 4.85, "width": 2.02, "height": 1.82,
		"hull_max": 140.0, "fuel_cap": 120.0, "price": 7600, "is_watercraft": false,
	},
	"truck": {
		"id": "truck", "name": "Manglar Hauler", "max_speed": 26.0, "accel": 12.0, "brake": 22.0,
		"grip": 0.85, "mass": 2400.0, "length": 5.3, "width": 2.1, "height": 1.95,
		"hull_max": 150.0, "fuel_cap": 130.0, "price": 6800, "is_watercraft": false,
	},
	"van": {
		"id": "van", "name": "Harbor Crew Van", "max_speed": 27.0, "accel": 12.5, "brake": 22.0,
		"grip": 0.86, "mass": 2100.0, "length": 5.1, "width": 2.02, "height": 2.15,
		"hull_max": 135.0, "fuel_cap": 115.0, "price": 5400, "is_watercraft": false,
	},
	"delivery": {
		"id": "delivery", "name": "Solara Cargo Box", "max_speed": 24.0, "accel": 10.5, "brake": 20.0,
		"grip": 0.83, "mass": 3200.0, "length": 5.9, "width": 2.22, "height": 2.65,
		"hull_max": 175.0, "fuel_cap": 145.0, "price": 0, "is_watercraft": false,
	},
	"bus": {
		"id": "bus", "name": "Bayline Transit Bus", "max_speed": 22.0, "accel": 8.5, "brake": 19.0,
		"grip": 0.82, "mass": 8500.0, "length": 9.8, "width": 2.48, "height": 2.95,
		"hull_max": 260.0, "fuel_cap": 210.0, "price": 0, "is_watercraft": false,
	},
	"bike": {
		"id": "bike", "name": "Costa 600 Moto", "max_speed": 42.0, "accel": 26.0, "brake": 30.0,
		"grip": 0.89, "mass": 220.0, "length": 2.1, "width": 0.78, "height": 1.15,
		"hull_max": 65.0, "fuel_cap": 60.0, "price": 3200, "is_watercraft": false,
	},
	"boat": {
		"id": "boat", "name": "Solara Interceptor", "max_speed": 34.0, "accel": 18.0, "brake": 16.0,
		"grip": 0.78, "mass": 1600.0, "length": 5.8, "width": 2.15, "height": 1.5,
		"hull_max": 120.0, "fuel_cap": 120.0, "price": 9500, "is_watercraft": true,
	},
	"taxi": {
		"id": "taxi", "name": "Bay Cab", "max_speed": 31.0, "accel": 15.5, "brake": 25.0,
		"grip": 0.90, "mass": 1500.0, "length": 4.45, "width": 1.85, "height": 1.5,
		"hull_max": 100.0, "fuel_cap": 100.0, "price": 0, "is_watercraft": false,
	},
	"police": {
		"id": "police", "name": "Solara PD Cruiser", "max_speed": 41.0, "accel": 22.0, "brake": 30.0,
		"grip": 0.95, "mass": 1620.0, "length": 4.55, "width": 1.9, "height": 1.5,
		"hull_max": 125.0, "fuel_cap": 110.0, "price": 0, "is_watercraft": false,
	},
	"swat_suv": {
		"id": "swat_suv", "name": "Tactical Armored SUV", "max_speed": 35.0, "accel": 17.0, "brake": 26.0,
		"grip": 0.90, "mass": 2800.0, "length": 5.0, "width": 2.1, "height": 2.0,
		"hull_max": 220.0, "fuel_cap": 140.0, "price": 0, "is_watercraft": false,
	},
}
const VEHICLES: Dictionary = VEHICLE_SPECS

const WEAPONS: Dictionary = {
	"fists": {
		"id": "fists", "name": "Fists", "damage": 22.0, "fire_rate": 0.42, "range": 2.1,
		"spread": 0.0, "pellets": 1, "mag_size": 0, "ammo_pack": 0, "price": 0,
		"is_melee": true, "automatic": false,
	},
	"pistol": {
		"id": "pistol", "name": "Coral 9mm", "damage": 28.0, "fire_rate": 0.24, "range": 65.0,
		"spread": 0.015, "pellets": 1, "mag_size": 12, "ammo_pack": 24, "price": 450,
		"is_melee": false, "automatic": false,
	},
	"smg": {
		"id": "smg", "name": "Bayline SMG", "damage": 17.0, "fire_rate": 0.095, "range": 55.0,
		"spread": 0.04, "pellets": 1, "mag_size": 30, "ammo_pack": 60, "price": 1100,
		"is_melee": false, "automatic": true,
	},
	"rifle": {
		"id": "rifle", "name": "Vega Carbine", "damage": 32.0, "fire_rate": 0.13, "range": 110.0,
		"spread": 0.018, "pellets": 1, "mag_size": 30, "ammo_pack": 60, "price": 2200,
		"is_melee": false, "automatic": true,
	},
	"shotgun": {
		"id": "shotgun", "name": "Harbor 12G", "damage": 16.0, "fire_rate": 0.72, "range": 30.0,
		"spread": 0.09, "pellets": 6, "mag_size": 8, "ammo_pack": 16, "price": 1600,
		"is_melee": false, "automatic": false,
	},
}

const PROTAGONISTS: Dictionary = {
	"rafe": {
		"id": "rafe",
		"name": "Rafe Navarro",
		"skin": Color("#c98f68"),
		"default_outfit": "coastal",
		"default_hair": "Fade",
		"default_hair_color": Color("#1d1612"),
		"bio": "Former harbor courier taking back Solara Bay from Vega Logistics.",
	},
	"cami": {
		"id": "cami",
		"name": "Cami Reyes",
		"skin": Color("#b97d56"),
		"default_outfit": "street",
		"default_hair": "Bob",
		"default_hair_color": Color("#2a1712"),
		"bio": "Ex-customs investigator dismantling Vega's black-cargo network.",
	},
}

const OUTFITS: Dictionary = {
	"coastal": {
		"id": "coastal", "name": "Coastal Linen",
		"top": Color("#f0eadc"), "bottom": Color("#2d4a5a"), "accent": Color("#e0a458"), "shoes": Color("#e4ded2"),
		"top_style": "shirt", "bottom_style": "trousers", "shoe_style": "sneakers",
		"price": 250,
	},
	"street": {
		"id": "street", "name": "Solara Street",
		"top": Color("#d96b52"), "bottom": Color("#1b222c"), "accent": Color("#f4efe6"), "shoes": Color("#262930"),
		"top_style": "jacket", "bottom_style": "jeans", "shoe_style": "sneakers",
		"price": 320,
	},
	"tactical": {
		"id": "tactical", "name": "Night Tactical",
		"top": Color("#263038"), "bottom": Color("#161c22"), "accent": Color("#4ba3a6"), "shoes": Color("#12161a"),
		"top_style": "jacket", "bottom_style": "trousers", "shoe_style": "boots",
		"price": 680,
	},
	"resort": {
		"id": "resort", "name": "Sunset Resort",
		"top": Color("#4ba3a6"), "bottom": Color("#dcd3be"), "accent": Color("#d96b52"), "shoes": Color("#8c6239"),
		"top_style": "tshirt", "bottom_style": "trousers", "shoe_style": "sneakers",
		"price": 420,
	},
	"athletic": {
		"id": "athletic", "name": "Bayview Hoodie",
		"top": Color("#3b556e"), "bottom": Color("#232c37"), "accent": Color("#e0a458"), "shoes": Color("#f0eadc"),
		"top_style": "hoodie", "bottom_style": "jeans", "shoe_style": "sneakers",
		"price": 360,
	},
	"exec": {
		"id": "exec", "name": "Dorado Executive",
		"top": Color("#242b34"), "bottom": Color("#181e26"), "accent": Color("#d8c8a8"), "shoes": Color("#191716"),
		"top_style": "jacket", "bottom_style": "trousers", "shoe_style": "boots",
		"price": 540,
	},
}

const HAIR_STYLES: Array[String] = ["Fade", "Swept", "Bob", "Buzz"]

const HAIR_COLORS: Dictionary = {
	"obsidian": Color("#1b1716"),
	"espresso": Color("#3a251c"),
	"amber": Color("#b87333"),
	"platinum": Color("#dfd8c8"),
	"crimson": Color("#8b2e2e"),
	"teal": Color("#3b8a8d"),
}


static func _smoothstep(edge0: float, edge1: float, v: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0 if v < edge0 else 1.0
	var t := clampf((v - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Distance from (x, z) to the nearest road centerline within city road extents.
static func distance_to_nearest_road(x: float, z: float) -> float:
	var best := 9999.0
	if z >= -540.0 and z <= 500.0:
		for rx in ROAD_XS:
			best = minf(best, absf(x - rx))
	if x >= -540.0 and x <= 300.0:
		for rz in ROAD_ZS:
			best = minf(best, absf(z - rz))
	if z >= 480.0 and z <= 685.0:
		best = minf(best, absf(x - 80.0))
		best = minf(best, absf(x + 120.0))
	return best


## Returns true if (x, z) is within `pad` meters of any road or harbor bridge corridor.
static func is_near_road(x: float, z: float, pad: float = 12.0) -> bool:
	return distance_to_nearest_road(x, z) < pad


## Returns true if (x, z) lies on one of the two Harbor Bridges connecting mainland to Outer Cay.
static func is_on_bridge(x: float, z: float) -> bool:
	if z < 480.0 or z > 680.0:
		return false
	return absf(x - 80.0) <= 9.5 or absf(x + 120.0) <= 9.5


## Exact arched bridge deck height for Harbor Bridges along x = 80 and x = -120 (z in 480..680).
static func get_bridge_height(x: float, z: float) -> float:
	if not is_on_bridge(x, z):
		return get_ground_height(x, z)
	var t := clampf((z - 480.0) / 200.0, 0.0, 1.0)
	var end_blend := lerpf(0.0, 0.8, _smoothstep(0.65, 1.0, t))
	var arch := sin(t * PI) * 4.4
	return end_blend + arch


## Deterministic continuous land/seabed height for terrain mesh generation.
## Note: Downtown/road pads are flat y=0.0; Outer Cay rises to y=0.8; Swamps dip to -1.6..-0.3 with dry islets;
## Coral Beach slopes east past COAST_X=355; Harbor Bay drops below WATER_Y past BAY_Z=535.
static func get_ground_height(x: float, z: float) -> float:
	var h := 0.0

	# 1. Palms Suburbs gentle rolling hills away from road corridors
	if x < -140.0 and z < -140.0:
		var d_road := distance_to_nearest_road(x, z)
		var w_sub := _smoothstep(-160.0, -240.0, x) * _smoothstep(-160.0, -240.0, z) * _smoothstep(14.0, 28.0, d_road)
		var hill := (sin(x * 0.015) * cos(z * 0.015) + 1.0) * 1.15
		h += hill * w_sub

	# 2. Western & Northern coastal perimeter hills framing the city
	if x < -550.0 or z < -550.0:
		var rim_x := _smoothstep(-550.0, -760.0, x) * 5.2
		var rim_z := _smoothstep(-550.0, -760.0, z) * 4.8
		var undul := 0.7 * (sin(x * 0.02 + 0.3) * cos(z * 0.02) + 1.0)
		h += maxf(rim_x, rim_z) + undul * clampf(maxf(rim_x, rim_z) / 4.0, 0.0, 1.0)

	# 3. Coral Beach & Eastern Ocean (x > 315)
	if x > 315.0:
		var beach_slope := _smoothstep(315.0, 355.0, x) * -0.65
		var sea_drop := _smoothstep(355.0, 445.0, x) * -4.15
		var dune := sin(z * 0.032) * 0.14 * _smoothstep(318.0, 338.0, x) * (1.0 - _smoothstep(350.0, 385.0, x))
		h = minf(h, beach_slope + sea_drop + dune)

	# 4. Bayview Marina protected yacht basin (x in 175..325, z >= 496)
	if x > 170.0 and x < 335.0 and z > 495.0:
		var mx := minf(_smoothstep(170.0, 195.0, x), 1.0 - _smoothstep(305.0, 335.0, x))
		var mz := _smoothstep(495.0, 520.0, z)
		h = minf(h, lerpf(0.0, -2.8, mx * mz))

	# 5. Harbor Bay Channel (z > 498)
	if z > 498.0:
		var bay_drop := _smoothstep(498.0, 535.0, z) * -1.35 + _smoothstep(535.0, 595.0, z) * -2.85
		h = minf(h, bay_drop)

	# 6. Outer Cay Island (x in [-220, 320], z in [640, 820], rising smoothly to y = 0.8)
	if x > -245.0 and x < 345.0 and z > 620.0 and z < 845.0:
		var ix := minf(_smoothstep(-235.0, -185.0, x), 1.0 - _smoothstep(275.0, 335.0, x))
		var iz := minf(_smoothstep(625.0, 665.0, z), 1.0 - _smoothstep(790.0, 835.0, z))
		var island_w := ix * iz
		if island_w > 0.001:
			var on_cay_road := (
				(absf(z - 758.0) < 12.0 and x >= -134.0 and x <= 94.0)
				or (z >= 675.0 and z <= 770.0 and (absf(x - 80.0) < 12.0 or absf(x + 120.0) < 12.0))
			)
			var bump := 0.0 if on_cay_road else 0.14 * sin(x * 0.024) * cos(z * 0.024)
			var cay_h := 0.8 + bump
			h = lerpf(h, cay_h, island_w)

	# 7. Mangrove Swamps (x < -340, z > 320) dipping gently to -1.6..-0.3 with dry islets
	if x < -335.0 and z > 315.0:
		var sw_w := _smoothstep(-335.0, -375.0, x) * _smoothstep(315.0, 360.0, z)
		var d_road_sw := distance_to_nearest_road(x, z)
		var road_keep := _smoothstep(10.5, 16.0, d_road_sw)
		var noise := 0.55 * sin(x * 0.036 + 0.6) * cos(z * 0.041 - 0.4) + 0.45 * sin((x + z) * 0.027)
		var swamp_h := clampf(-0.95 + noise * 0.88, -1.6, 0.35)
		h = lerpf(h, swamp_h, sw_w * road_keep)

	return h


## Walkable / drivable surface height including Harbor Bridge decks.
static func get_drive_height(x: float, z: float) -> float:
	var th := get_ground_height(x, z)
	if is_on_bridge(x, z):
		return maxf(th, get_bridge_height(x, z))
	return th


## Returns true if surface at (x, z) is navigable water (false on Harbor Bridge decks).
static func is_water(x: float, z: float) -> bool:
	if is_on_bridge(x, z):
		return false
	return get_ground_height(x, z) < WATER_Y - 0.02


## Returns true if the terrain seabed itself is underwater (even underneath a bridge arch).
static func is_water_channel(x: float, z: float) -> bool:
	return get_ground_height(x, z) < WATER_Y - 0.02


static func get_surface_type(x: float, z: float) -> String:
	if is_on_bridge(x, z):
		return "bridge"
	if is_water(x, z):
		return "water"
	var d_road := distance_to_nearest_road(x, z)
	if d_road <= ROAD_WIDTH * 0.5:
		return "road"
	if d_road <= ROAD_WIDTH * 0.5 + SIDEWALK_WIDTH:
		return "sidewalk"
	if x < -340.0 and z > 320.0:
		return "swamp"
	if x > 315.0 or (z > 620.0 and get_ground_height(x, z) < 0.45):
		return "sand"
	if x < -140.0 and z < -140.0:
		return "grass"
	return "concrete"


static func get_district(x: float, z: float) -> Dictionary:
	# Exact geographic priority overrides for waterfront, bridges, swamps, and Outer Cay
	if z >= 635.0 and x >= -240.0 and x <= 340.0:
		return get_district_by_id("outer_cay")
	if is_on_bridge(x, z) or (z >= 505.0 and z <= 635.0 and x >= -150.0 and x <= 115.0):
		return get_district_by_id("bridges")
	if x < -340.0 and z > 320.0:
		return get_district_by_id("swamps")
	if x >= 325.0 and x <= 385.0 and z >= 100.0 and z <= 340.0:
		return get_district_by_id("boardwalk")
	if x > 340.0 and z < 490.0:
		return get_district_by_id("beach")

	var best := DISTRICTS[0]
	var best_score := 99999.0
	for d in DISTRICTS:
		var dx := x - float(d["x"])
		var dz := z - float(d["z"])
		var score := sqrt(dx * dx + dz * dz) / maxf(float(d["radius"]), 1.0)
		if score < best_score:
			best_score = score
			best = d
	return best


static func get_district_by_id(district_id: String) -> Dictionary:
	for d in DISTRICTS:
		if d["id"] == district_id:
			return d
	return DISTRICTS[0]


static func get_shop(shop_id: String) -> Dictionary:
	for s in SHOPS:
		if s["id"] == shop_id:
			return s
	return {}


## Synchronized 4-way traffic signal state at intersection (rx, rz) and time `sim_time`.
## Returns {"ns": "green"|"yellow"|"red", "ew": "green"|"yellow"|"red", "phase_t": float}.
static func get_traffic_signal(rx: float, rz: float, sim_time: float) -> Dictionary:
	var offset := fmod(absf(rx * 0.017 + rz * 0.023), 6.0)
	var cycle := 18.0
	var t := fmod(maxf(sim_time, 0.0) + offset, cycle)
	var ns := "red"
	var ew := "red"
	if t < 7.0:
		ns = "green"
		ew = "red"
	elif t < 9.0:
		ns = "yellow"
		ew = "red"
	elif t < 16.0:
		ns = "red"
		ew = "green"
	else:
		ns = "red"
		ew = "yellow"
	return {"ns": ns, "ew": ew, "phase_t": t}


## Canonical exterior & interior coordinates for a shop venue (safe >= 4.0m spawn-to-exit separation).
static func get_shop_layout(shop_id: String) -> Dictionary:
	var idx := -1
	var shop: Dictionary = {}
	for i in range(SHOPS.size()):
		if String(SHOPS[i].get("id", "")) == shop_id:
			idx = i
			shop = SHOPS[i]
			break
	if shop.is_empty():
		return {}
	var yaw := float(shop.get("yaw", 0.0))
	var bsize := Vector3(14.0, 5.4, 12.0)
	var room_w := 16.0
	var room_d := 14.0
	if shop_id == "dealer":
		bsize = Vector3(22.0, 6.2, 16.0)
		room_w = 24.0
		room_d = 18.0
	elif shop_id == "petrol_station":
		bsize = Vector3(18.0, 5.6, 12.0)
	elif shop_id == "market":
		bsize = Vector3(16.0, 5.4, 14.0)
		room_w = 18.0
		room_d = 16.0
	var door_pos := Vector3(float(shop["x"]), get_drive_height(float(shop["x"]), float(shop["z"])), float(shop["z"]))
	var interior_origin := Vector3(2200.0 + float(idx) * 90.0, 0.0, 0.0)
	var spawn_z := room_d * 0.5 - 3.6
	var exit_z := room_d * 0.5 - 0.35
	if shop_id == "dealer":
		spawn_z = room_d * 0.5 - 4.2
		exit_z = room_d * 0.5 - 0.45
	return {
		"id": shop_id,
		"name": String(shop.get("name", shop_id)),
		"category": String(shop.get("category", shop_id)),
		"pos": door_pos,
		"yaw": yaw,
		"building_size": bsize,
		"doorway_pos": door_pos,
		"interior_pos": interior_origin,
		"room_size": Vector3(room_w, 5.2, room_d),
		"interior_spawn": interior_origin + Vector3(0.0, 0.08, spawn_z),
		"exit_pos": interior_origin + Vector3(0.0, 0.08, exit_z),
	}


func register_building_footprints(records: Array) -> void:
	_building_footprints.clear()
	for r in records:
		if r is Dictionary:
			_building_footprints.append((r as Dictionary).duplicate())


func get_building_footprints() -> Array[Dictionary]:
	return _building_footprints


func clear_building_footprints() -> void:
	_building_footprints.clear()


func is_point_in_building(x: float, z: float, pad: float = 0.0) -> bool:
	for rec in _building_footprints:
		var c: Vector3 = rec.get("center", rec.get("pos", Vector3.ZERO))
		var sz: Vector3 = rec.get("size", Vector3.ZERO)
		var yaw := float(rec.get("yaw", 0.0))
		var dx := x - c.x
		var dz := z - c.z
		var ca := cos(-yaw)
		var sa := sin(-yaw)
		var lx := dx * ca - dz * sa
		var lz := dx * sa + dz * ca
		if absf(lx) <= sz.x * 0.5 + pad and absf(lz) <= sz.z * 0.5 + pad:
			return true
	return false


## Finds shortest road-network polyline via A* across ROAD_XS x ROAD_ZS intersections + Harbor Bridges.
static func compute_road_path(from_xz: Vector2, to_xz: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var nx := ROAD_XS.size()
	var nz := ROAD_ZS.size()
	var nodes: Array[Vector2] = []
	for rz in ROAD_ZS:
		for rx in ROAD_XS:
			nodes.append(Vector2(rx, rz))
	# Add Outer Cay bridge nodes at z=758 (x=-120, x=80)
	var cay_w := nodes.size()
	nodes.append(Vector2(-120.0, 758.0))
	var cay_e := nodes.size()
	nodes.append(Vector2(80.0, 758.0))

	var astar := AStar2D.new()
	for i in range(nodes.size()):
		astar.add_point(i, nodes[i])
	for zi in range(nz):
		for xi in range(nx):
			var id := zi * nx + xi
			if xi + 1 < nx:
				astar.connect_points(id, id + 1)
			if zi + 1 < nz:
				astar.connect_points(id, id + nx)
	# Bridge connections from z=480 (zi = nz - 1) to Outer Cay
	var west_south_id := (nz - 1) * nx + ROAD_XS.find(-120.0)
	var east_south_id := (nz - 1) * nx + ROAD_XS.find(80.0)
	if west_south_id >= 0:
		astar.connect_points(west_south_id, cay_w)
	if east_south_id >= 0:
		astar.connect_points(east_south_id, cay_e)
	astar.connect_points(cay_w, cay_e)

	var start_id := astar.get_closest_point(from_xz)
	var end_id := astar.get_closest_point(to_xz)
	var ids := astar.get_id_path(start_id, end_id)
	out.append(from_xz)
	for pid in ids:
		out.append(nodes[pid])
	if to_xz.distance_to(out[out.size() - 1]) > 1.0:
		out.append(to_xz)
	return out


## Nudges coordinates off active road lanes onto the nearest clear sidewalk/plaza edge.
static func get_safe_offroad_pos(x: float, z: float, min_road_dist: float = 10.5) -> Vector3:
	var sx := x
	var sz := z
	for rx in ROAD_XS:
		if absf(sx - rx) < min_road_dist:
			sx = rx + (min_road_dist + 1.0 if sx >= rx else -(min_road_dist + 1.0))
	for rz in ROAD_ZS:
		if absf(sz - rz) < min_road_dist:
			sz = rz + (min_road_dist + 1.0 if sz >= rz else -(min_road_dist + 1.0))
	return Vector3(sx, get_drive_height(sx, sz), sz)
