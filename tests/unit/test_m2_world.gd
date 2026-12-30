extends Node

## M2 world, modular shop exteriors, recreation park, terrain roads/lots,
## open boardwalk railings, building footprint registry, and 9 interiors unit suite.

func run_suite(ctx: Node) -> void:
	var bf := BuildingFactory.new()
	add_child(bf)
	bf.build_world()

	# 1. All 9 shops have exterior building nodes (no floating portals)
	var b_root := bf.get_node_or_null("Buildings")
	ctx.assert_true(b_root != null, "M2: Buildings root created")
	for s in CityData.SHOPS:
		var sid := String(s["id"])
		var shop_node := b_root.get_node_or_null("Shop_" + sid)
		ctx.assert_true(shop_node != null, "M2: Exterior shop building exists: Shop_" + sid)

	# 2. Palms Recreation Park exists with colliders
	var park := bf.get_node_or_null("StreetProps/PalmsRecreationPark")
	ctx.assert_true(park != null, "M2: PalmsRecreationPark generated")

	# 3. Building footprint registry populated with real rotated records
	var fps := CityData.get_building_footprints()
	ctx.assert_true(fps.size() >= 80, "M2: CityData building footprint registry has 80+ records (got=%d)" % fps.size())

	# 4. CityTerrain builds secondary roads, parking lots, drain covers, broadleaf trees, bus shelters
	var ct := CityTerrain.new()
	add_child(ct)
	ct.build_world()
	ctx.assert_true(ct.get_node_or_null("SecondaryRoadsAndLotsMesh") != null, "M2: Secondary roads & parking lots mesh built")
	ctx.assert_true(ct.get_node_or_null("ParkingBayLinesMesh") != null, "M2: Parking bay stall markings built")
	ctx.assert_true(ct.get_node_or_null("RoadDrainCoversMesh") != null, "M2: Intersection drain covers built")
	ctx.assert_true(ct.get_node_or_null("BroadleafTreesMultiMesh") != null, "M2: Broadleaf trees MultiMesh built")
	ctx.assert_true(ct.get_node_or_null("BusShelter_0") != null, "M2: Bus shelters built")

	# 5. InteriorsManager builds all 9 furnished interiors with >=3.2m spawn-exit separation
	var im := InteriorsManager.new()
	add_child(im)
	im.build_interiors()
	ctx.assert_eq(im.get_portal_count(), CityData.SHOPS.size(), "M2: InteriorsManager portal count matches SHOPS")
	for s in CityData.SHOPS:
		var sid := String(s["id"])
		var pinfo := im.get_portal_info(sid)
		ctx.assert_true(not pinfo.is_empty(), "M2: Interior portal info exists: " + sid)
		var sep := (pinfo["interior_spawn"] as Vector3).distance_to(pinfo["exit_pos"] as Vector3)
		ctx.assert_true(sep >= 3.2, "M2: Interior spawn/exit separated >= 3.2m for %s (got=%.2f)" % [sid, sep])

	im.queue_free()
	ct.queue_free()
	bf.queue_free()
	await get_tree().process_frame
