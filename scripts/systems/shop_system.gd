class_name ShopSystem
extends Node

## Handles all 8 Solara Bay storefront purchases, vehicle dealership spawns,
## garage upgrades/repairs, barber live rig edits, safehouse actions, and consumables.

signal shop_purchased(shop_id: String, item_id: String, ok: bool, message: String)
signal item_used(item_id: String, ok: bool)

const HumanRigScript := preload("res://scripts/player/human_rig.gd")

var _dealer_spawn_slot: int = 0
var _boat_spawn_slot: int = 0


func _ready() -> void:
	add_to_group("shop_system")


func get_all_shops() -> Array[Dictionary]:
	return CityData.SHOPS


func get_shop_data(shop_id: String) -> Dictionary:
	return CityData.get_shop(shop_id.strip_edges().to_lower())


func get_item_data(shop_id: String, item_id: String) -> Dictionary:
	var shop := get_shop_data(shop_id)
	if shop.is_empty():
		return {}
	var key := item_id.strip_edges()
	var key_low := key.to_lower()
	var items: Array = shop.get("items", [])
	for raw_item in items:
		var it: Dictionary = raw_item
		if String(it.get("id", "")).to_lower() == key_low:
			return it
	return _resolve_alias_item(shop_id.strip_edges().to_lower(), key_low)


func buy_item(shop_id: String, item_id: String) -> Dictionary:
	var sid := shop_id.strip_edges().to_lower()
	var iid := item_id.strip_edges()
	var iid_low := iid.to_lower()
	var shop := get_shop_data(sid)
	if shop.is_empty():
		return _finish_purchase(sid, iid, false, "Unknown shop: %s" % shop_id)

	var item := get_item_data(sid, iid)
	if item.is_empty():
		return _finish_purchase(sid, iid, false, "Item '%s' unavailable at %s" % [item_id, shop.get("name", sid)])

	var price := int(item.get("price", 0))
	var item_name := String(item.get("name", iid))

	match sid:
		"clothing":
			var outfit_key := String(item.get("id", iid_low)).to_lower()
			if outfit_key == "coastal_casual":
				outfit_key = "coastal"
			if not CityData.OUTFITS.has(outfit_key):
				return _finish_purchase(sid, iid, false, "Unknown outfit: %s" % outfit_key)
			if GameState.owned_outfits.has(outfit_key):
				GameState.set_outfit(outfit_key)
				_sync_player_rig()
				ProcAssets.play_sfx("ui_click")
				return _finish_purchase(sid, iid, true, "Equipped %s" % item_name)
			if not GameState.spend_money(price):
				return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
			GameState.set_outfit(outfit_key)
			_sync_player_rig()
			ProcAssets.play_sfx("buy")
			return _finish_purchase(sid, iid, true, "Purchased & equipped %s" % item_name)

		"guns":
			var resolved_id := String(item.get("id", iid_low)).to_lower()
			if item.has("weapon_id") or resolved_id in ["pistol", "smg", "rifle", "shotgun"]:
				var wid := String(item.get("weapon_id", resolved_id)).to_lower()
				if not CityData.WEAPONS.has(wid):
					return _finish_purchase(sid, iid, false, "Unknown weapon: %s" % wid)
				var already := GameState.owned_weapons.has(wid)
				var charge := mini(price, 220) if already else price
				if not GameState.spend_money(charge):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [charge, item_name])
				var ammo_amt := int(item.get("ammo", CityData.WEAPONS[wid].get("ammo_pack", 24)))
				GameState.give_weapon(wid, ammo_amt)
				GameState.equip_weapon(wid)
				_sync_player_rig()
				ProcAssets.play_sfx("buy")
				var msg := "Added +%d ammo for %s ($%d)" % [ammo_amt, CityData.WEAPONS[wid]["name"], charge] if already else "Bought & equipped %s (+%d ammo)" % [CityData.WEAPONS[wid]["name"], ammo_amt]
				return _finish_purchase(sid, iid, true, msg)

			if resolved_id == "ammo_pack" or resolved_id == "ammo":
				var has_firearm := false
				for w in GameState.owned_weapons:
					if w != "fists" and CityData.WEAPONS.has(w):
						has_firearm = true
						break
				if not has_firearm:
					return _finish_purchase(sid, iid, false, "Purchase a firearm first")
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
				for w in GameState.owned_weapons:
					if w != "fists" and CityData.WEAPONS.has(w):
						var pack := maxi(12, int(CityData.WEAPONS[w].get("ammo_pack", 24)))
						GameState.give_weapon(w, pack)
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Refilled ammo for all owned firearms")

			if item.has("weapon_ammo_target"):
				var target_w := String(item["weapon_ammo_target"])
				if not GameState.owned_weapons.has(target_w):
					return _finish_purchase(sid, iid, false, "You don't own %s yet" % target_w)
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
				var pack_w := maxi(12, int(item.get("ammo", 24)))
				GameState.give_weapon(target_w, pack_w)
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Added +%d ammo for %s" % [pack_w, target_w])

			if item.has("armor") or resolved_id.begins_with("armor"):
				if GameState.armor >= GameState.max_armor - 0.1:
					return _finish_purchase(sid, iid, false, "Armor is already at 100%")
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
				var armor_amt := float(item.get("armor", 100.0))
				GameState.add_armor(armor_amt)
				_sync_player_rig()
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Equipped ballistic vest (+%d Armor)" % int(armor_amt))

			return _finish_purchase(sid, iid, false, "Unsupported armory item: %s" % iid)

		"food":
			if not GameState.spend_money(price):
				return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
			var hp_gain := float(item.get("hp", 25.0))
			var stam_gain := float(item.get("stamina", 35.0))
			if GameState.health < GameState.max_health - 0.1 or GameState.stamina < GameState.max_stamina - 0.1:
				GameState.heal_player(hp_gain)
				GameState.regen_stamina(stam_gain)
				ProcAssets.play_sfx("pickup")
				return _finish_purchase(sid, iid, true, "Ate %s (+%d HP, +%d Stamina)" % [item_name, int(hp_gain), int(stam_gain)])
			GameState.inventory["snacks"] = int(GameState.inventory.get("snacks", 0)) + 1
			GameState.inventory_changed.emit()
			ProcAssets.play_sfx("pickup")
			return _finish_purchase(sid, iid, true, "Packed %s into snacks stash" % item_name)

		"barber":
			if not GameState.spend_money(price):
				return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
			var next_style := String(item.get("hair_style", GameState.hair_style))
			var next_col: Color = item.get("hair_color", GameState.hair_color)
			GameState.set_appearance(next_style, next_col)
			_sync_player_rig()
			ProcAssets.play_sfx("buy")
			return _finish_purchase(sid, iid, true, "Styled: %s" % item_name)

		"dealer":
			var vtype := String(item.get("vehicle_type", iid_low)).to_lower()
			if not CityData.VEHICLE_SPECS.has(vtype):
				return _finish_purchase(sid, iid, false, "Unknown vehicle class: %s" % vtype)
			var already_owned := GameState.owned_vehicles.has(vtype)
			if not already_owned:
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
				GameState.owned_vehicles.append(vtype)
				GameState.vehicles_changed.emit()

			var spawn_pos := Vector3.ZERO
			var spawn_yaw := 0.0
			var v_color := _default_vehicle_color(vtype)
			if vtype == "boat":
				var bx := 244.0 + float(_boat_spawn_slot % 4) * 10.5
				_boat_spawn_slot += 1
				spawn_pos = Vector3(bx, CityData.WATER_Y, 540.0)
				spawn_yaw = PI
			else:
				var col_idx := _dealer_spawn_slot % 2
				var row_idx := (_dealer_spawn_slot / 2) % 3
				_dealer_spawn_slot += 1
				var dx := 268.0 + float(col_idx) * 4.6
				var dz := -48.0 + float(row_idx) * 8.0
				spawn_pos = Vector3(dx, CityData.get_drive_height(dx, dz), dz)
				spawn_yaw = 0.0

			GameState.vehicle_spawn_requested.emit(vtype, spawn_pos, spawn_yaw, v_color)
			ProcAssets.play_sfx("buy")
			var loc_note := "Bayview Marina slip" if vtype == "boat" else "Solara Auto Gallery curb"
			var dmsg := "Delivered owned %s to %s" % [item_name, loc_note] if already_owned else "Delivered %s to %s" % [item_name, loc_note]
			return _finish_purchase(sid, iid, true, dmsg)

		"garage":
			var g_id := String(item.get("id", iid_low)).to_lower()
			var target := _find_target_vehicle()
			if target == null:
				return _finish_purchase(sid, iid, false, "Park a vehicle outside Bayline Customs first")
			if (g_id == "turbo_tune" or g_id == "turbo") and target.get("has_turbo") == true:
				return _finish_purchase(sid, iid, false, "Twin-Scroll Turbo is already installed!")
			if not GameState.spend_money(price):
				return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
			if g_id == "repair_full" or g_id == "repair":
				_apply_vehicle_repair(target)
				GameState.vehicle_upgrade_requested.emit("repair_full", target)
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Repaired & refueled vehicle to 100%")
			elif g_id == "turbo_tune" or g_id == "turbo":
				_apply_vehicle_turbo(target)
				GameState.vehicle_upgrade_requested.emit("turbo_tune", target)
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Installed Twin-Scroll Turbo upgrade")
			elif item.has("color") or g_id.begins_with("respray"):
				var paint_col: Color = item.get("color", Color("#e09132"))
				_apply_vehicle_respray(target, paint_col)
				GameState.vehicle_upgrade_requested.emit("respray", {"vehicle": target, "color": paint_col})
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Applied %s" % item_name)
			return _finish_purchase(sid, iid, false, "Unknown garage service: %s" % iid)

		"market":
			var inv_id := String(item.get("inv_id", iid_low)).to_lower()
			if not GameState.spend_money(price):
				return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
			GameState.inventory[inv_id] = int(GameState.inventory.get(inv_id, 0)) + 1
			GameState.inventory_changed.emit()
			ProcAssets.play_sfx("buy")
			return _finish_purchase(sid, iid, true, "Bought %s (x%d)" % [item_name, int(GameState.inventory[inv_id])])

		"petrol_station":
			if item.has("fuel_amount"):
				var target_v := _find_target_vehicle()
				if target_v == null:
					return _finish_purchase(sid, iid, false, "Pull a vehicle into Solara Fuel first")
				var fcur: Variant = target_v.get("fuel")
				var fcap: Variant = target_v.get("fuel_cap")
				if fcur != null and fcap != null and float(fcur) >= float(fcap) - 0.5:
					return _finish_purchase(sid, iid, false, "Fuel tank is already full")
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
				var amt := float(item.get("fuel_amount", 100.0))
				if target_v.has_method("refuel"):
					target_v.call("refuel", amt)
				elif fcur != null and fcap != null:
					target_v.set("fuel", minf(float(fcap), float(fcur) + amt))
				ProcAssets.play_sfx("purchase_ok")
				return _finish_purchase(sid, iid, true, "Refueled vehicle (+%dL)" % int(amt))
			elif item.has("inv_id"):
				var p_inv := String(item["inv_id"]).to_lower()
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d for %s" % [price, item_name])
				GameState.inventory[p_inv] = int(GameState.inventory.get(p_inv, 0)) + 1
				GameState.inventory_changed.emit()
				ProcAssets.play_sfx("purchase_ok")
				return _finish_purchase(sid, iid, true, "Bought %s (x%d)" % [item_name, int(GameState.inventory[p_inv])])
			return _finish_purchase(sid, iid, false, "Unsupported station item: %s" % iid)

		"safehouse":
			var sh_id := String(item.get("id", iid_low)).to_lower()
			if sh_id == "rest_save" or sh_id == "rest":
				var next_hour := GameState.time_of_day + 6.0
				if next_hour >= 24.0:
					GameState.day_count += int(next_hour / 24.0)
				GameState.set_time(next_hour)
				GameState.heal_player(GameState.max_health)
				GameState.regen_stamina(GameState.max_stamina)
				if GameState.wanted_stars > 0:
					GameState.set_wanted(0, false)
				var saved := SaveSystem.save_game()
				ProcAssets.play_sfx("pickup")
				var msg := "Rested +6h, healed & saved game" if saved else "Rested +6h & healed (disk save failed)"
				return _finish_purchase(sid, iid, saved, msg)

			if sh_id == "swap_protagonist" or sh_id == "swap":
				var next_prot := GameState.swap_protagonist()
				_sync_player_rig()
				ProcAssets.play_sfx("door")
				var p_name := String(CityData.PROTAGONISTS.get(next_prot, {}).get("name", next_prot.capitalize()))
				return _finish_purchase(sid, iid, true, "Swapped protagonist to %s" % p_name)

			if sh_id == "equip_outfit" or sh_id.begins_with("equip_"):
				var oid := ""
				if sh_id == "equip_outfit":
					var owned := GameState.owned_outfits
					if owned.is_empty():
						oid = "coastal"
					else:
						var cur_idx := owned.find(GameState.outfit_id)
						oid = owned[(cur_idx + 1) % owned.size()]
				else:
					oid = String(item.get("outfit_id", sh_id.trim_prefix("equip_")))
				if not CityData.OUTFITS.has(oid):
					return _finish_purchase(sid, iid, false, "Unknown outfit: %s" % oid)
				if oid != "coastal" and not GameState.owned_outfits.has(oid):
					return _finish_purchase(sid, iid, false, "Unlock %s at Solara Threads first" % CityData.OUTFITS[oid]["name"])
				GameState.set_outfit(oid)
				_sync_player_rig()
				ProcAssets.play_sfx("ui_click")
				return _finish_purchase(sid, iid, true, "Equipped %s" % CityData.OUTFITS[oid]["name"])

			if sh_id == "refill_stash" or sh_id == "stash":
				if not GameState.spend_money(price):
					return _finish_purchase(sid, iid, false, "Need $%d to refill stash" % price)
				GameState.give_weapon("pistol", 24)
				GameState.inventory["medkit"] = int(GameState.inventory.get("medkit", 0)) + 1
				GameState.inventory_changed.emit()
				ProcAssets.play_sfx("buy")
				return _finish_purchase(sid, iid, true, "Refilled stash (+24 9mm Ammo & +1 Medkit)")

			return _finish_purchase(sid, iid, false, "Unknown safehouse action: %s" % iid)

	return _finish_purchase(sid, iid, false, "Shop handler missing for %s" % sid)


func use_inventory_item(item_id: String) -> bool:
	var key := item_id.strip_edges().to_lower()
	var count := int(GameState.inventory.get(key, 0))
	if count <= 0:
		item_used.emit(key, false)
		return false

	match key:
		"medkit":
			GameState.heal_player(50.0)
			GameState.notify("Medkit Used", "+50 Health restored", "success")
		"armor_plate":
			GameState.add_armor(50.0)
			_sync_player_rig()
			GameState.notify("Armor Plate", "+50 Ballistic Armor equipped", "success")
		"energy_drink":
			GameState.regen_stamina(100.0)
			GameState.notify("Solara Surge", "+100 Stamina restored", "info")
		"snacks":
			GameState.heal_player(20.0)
			GameState.regen_stamina(30.0)
			GameState.notify("Trail Pack", "+20 HP & +30 Stamina", "info")
		_:
			item_used.emit(key, false)
			return false

	GameState.inventory[key] = count - 1
	GameState.inventory_changed.emit()
	ProcAssets.play_sfx("pickup")
	item_used.emit(key, true)
	return true


func _resolve_alias_item(sid: String, key_low: String) -> Dictionary:
	match sid:
		"clothing":
			if key_low == "coastal_casual":
				return get_item_data(sid, "coastal")
		"guns":
			if key_low in ["ammo", "ammo_crate"]:
				return get_item_data(sid, "ammo_pack")
			if key_low in ["armor_50", "armor_light"]:
				return {"id": "armor_50", "name": "Light Kevlar Vest (+50 Armor)", "price": 250, "armor": 50.0}
			if key_low in ["armor_100", "armor_heavy", "vest"]:
				return get_item_data(sid, "armor")
			if key_low.begins_with("ammo_"):
				var w := key_low.trim_prefix("ammo_")
				if CityData.WEAPONS.has(w) and w != "fists":
					var pack := maxi(12, int(CityData.WEAPONS[w].get("ammo_pack", 24)))
					return {"id": key_low, "name": "%s Ammo (+%d)" % [CityData.WEAPONS[w]["name"], pack], "price": 120, "weapon_ammo_target": w, "ammo": pack}
		"barber":
			for style in CityData.HAIR_STYLES:
				if style.to_lower() == key_low or ("style_" + style.to_lower()) == key_low:
					return {"id": "style_" + style.to_lower(), "name": "%s Cut" % style, "price": 95, "hair_style": style}
			for cname in CityData.HAIR_COLORS.keys():
				if cname == key_low or ("dye_" + cname) == key_low:
					return {"id": "dye_" + cname, "name": "%s Dye" % cname.capitalize(), "price": 120, "hair_color": CityData.HAIR_COLORS[cname]}
		"garage":
			if key_low == "repair":
				return get_item_data(sid, "repair_full")
			if key_low == "turbo":
				return get_item_data(sid, "turbo_tune")
			if key_low == "respray":
				return get_item_data(sid, "respray_amber")
		"safehouse":
			if key_low == "rest":
				return get_item_data(sid, "rest_save")
			if key_low == "swap":
				return get_item_data(sid, "swap_protagonist")
			if key_low == "stash":
				return get_item_data(sid, "refill_stash")
			if key_low == "equip_outfit":
				return {"id": "equip_outfit", "name": "Cycle Owned Outfit", "price": 0}
			if key_low.begins_with("equip_"):
				var oid := key_low.trim_prefix("equip_")
				if CityData.OUTFITS.has(oid):
					return {"id": key_low, "name": "Wear %s" % CityData.OUTFITS[oid]["name"], "price": 0, "outfit_id": oid}
	return {}


func _finish_purchase(sid: String, iid: String, ok: bool, message: String) -> Dictionary:
	shop_purchased.emit(sid, iid, ok, message)
	if not message.is_empty():
		GameState.notify(
			String(CityData.get_shop(sid).get("name", "Shop")) if ok else "Purchase Failed",
			message,
			"success" if ok else "warning"
		)
	return {"ok": ok, "message": message}


func _default_vehicle_color(vtype: String) -> Color:
	match vtype:
		"sports":
			return Color("#d96b52")
		"sedan":
			return Color("#e0a458")
		"truck":
			return Color("#4ba3a6")
		"bike":
			return Color("#f4efe6")
		"boat":
			return Color("#f0ece4")
		_:
			return Color("#4ba3a6")


func _find_target_vehicle() -> Node:
	if is_instance_valid(GameState.current_vehicle):
		return GameState.current_vehicle
	var tree := get_tree()
	if tree != null:
		var ref_pos := GameState.get_world_player_pos()
		var best: Node = null
		var best_d2 := 14400.0 # 120m radius
		for grp in ["vehicles", "drivable"]:
			for n in tree.get_nodes_in_group(grp):
				if not is_instance_valid(n) or not (n is Node3D):
					continue
				if n.get("is_ai_traffic") == true:
					continue
				var d2 := (n as Node3D).global_position.distance_squared_to(ref_pos)
				if d2 < best_d2:
					best_d2 = d2
					best = n
		if best != null:
			return best
	if is_instance_valid(GameState.active_vehicle_ref):
		return GameState.active_vehicle_ref
	return null


func _apply_vehicle_repair(veh: Node) -> void:
	if not is_instance_valid(veh):
		return
	if veh.has_method("repair_full"):
		veh.call("repair_full")
	else:
		if veh.get("hull_max") != null and veh.get("hull_hp") != null:
			veh.set("hull_hp", float(veh.get("hull_max")))
		if veh.get("fuel_cap") != null and veh.get("fuel") != null:
			veh.set("fuel", float(veh.get("fuel_cap")))
		if veh.get("is_disabled") != null:
			veh.set("is_disabled", false)


func _apply_vehicle_turbo(veh: Node) -> void:
	if not is_instance_valid(veh):
		return
	if veh.has_method("install_turbo"):
		veh.call("install_turbo")
	elif veh.has_method("set_turbo"):
		veh.call("set_turbo", true)
	elif veh.get("has_turbo") != null:
		veh.set("has_turbo", true)


func _apply_vehicle_respray(veh: Node, col: Color) -> void:
	if not is_instance_valid(veh):
		return
	if veh.has_method("set_paint_color"):
		veh.call("set_paint_color", col)
	elif veh.has_method("set_color"):
		veh.call("set_color", col)
	elif veh.has_method("apply_respray"):
		veh.call("apply_respray", col)


func _sync_player_rig() -> void:
	var p := GameState.player_ref
	if not is_instance_valid(p):
		return
	var rig: Node = p.get("rig")
	if not is_instance_valid(rig):
		rig = p.find_child("HumanRig", true, false)
	if not is_instance_valid(rig):
		for child in p.get_children():
			if child.has_method("setup_character"):
				rig = child
				break
	if is_instance_valid(rig) and rig.has_method("setup_character"):
		if String(rig.get("role_id")) != GameState.protagonist_id or String(rig.get("current_outfit_id")) != GameState.outfit_id:
			rig.call("setup_character", GameState.protagonist_id, GameState.outfit_id, GameState.hair_style, GameState.hair_color)
		else:
			if rig.has_method("set_hair_style"):
				rig.call("set_hair_style", GameState.hair_style)
			if rig.has_method("set_hair_color"):
				rig.call("set_hair_color", GameState.hair_color)
		if rig.has_method("set_armor_visible"):
			rig.call("set_armor_visible", GameState.armor > 1.0)
		if rig.has_method("set_weapon_visual"):
			rig.call("set_weapon_visual", GameState.active_weapon)
