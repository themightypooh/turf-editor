func fixtures() -> void:
	# ---- cooler wall along the north wall, doors facing south ----
	var coolers := [
		["prop_am_conv_fridge_01a", -6.65], ["prop_am_conv_fridge_01b", -5.6],
		["prop_am_conv_fridge_01c", -4.55], ["prop_am_conv_fridge_01d", -3.5],
		["prop_am_conv_fridge_01a", -2.45], ["prop_am_conv_fridge_01b", -1.4],
		["prop_am_conv_fridge_01c", -0.35], ["prop_am_vending_fridge_01a", 0.62],
	]
	for c in coolers:
		put(c[0], c[1], 5.45, 0.0, 180.0)
	# ---- centre runs ----
	# Run A: tall island shelving, x = -3.5, y -2.7 .. 4.9
	for y in [-1.55, 1.0, 3.55]:
		put("prop_am_conv_shelf_ind_01a", -3.5, y, 0.04, 90.0)
	# Run B: 2 m grocery gondolas, x = 0.8
	for y in [-1.7, 0.5, 2.7]:
		put("prop_am_shelf_2m_grocery_01a", 0.8, y, 0.04, 90.0)
	# Run C: 1 m grocery shelves, x = 3.4 (lower, household / cans)
	for y in [-1.2, -0.1, 1.0, 2.1]:
		put("prop_am_shelf_1m_grocery_01a", 3.4, y, 0.04, -90.0)
	# deliberate gap in run C at y ~ 0.55: stock sold through
	# ---- endcaps facing the entrance ----
	put("prop_am_grocery_chips_display_01a", -3.5, -3.15, 0.04, 180.0)
	put("prop_am_grocery_soda_display_01a", 0.8, -3.1, 0.04, 180.0)
	put("prop_am_grocery_chips_display_02a", 3.4, -1.9, 0.04, 180.0)
	# ---- checkout: counter run facing the door, cashier behind it ----
	put("mint_counter_retail_03b", 3.35, -3.55, 0.0, 0.0)
	put("prop_am_counter_candy_01a", 5.6, -5.45, 0.0, 0.0)
	put("prop_am_vending_cigarettes_01a", 7.3, -5.5, 0.0, 180.0)
	put("prop_am_shelf_1m_cashier_01a", 6.9, -4.2, 0.0, -90.0)
	# ---- coffee / hot-food station on the west wall ----
	put("kit_x_in_bar_4", -7.0, 0.0, 0.0, 90.0)
	put("prop_am_coffee_machine_01a", -7.05, -0.9, 1.06, -90.0)
	put("prop_am_coffee_machine_02a", -7.05, 0.3, 1.06, -90.0)
	put("prop_am_microwave_01a", -7.1, 1.3, 1.06, -90.0)
	put("prop_am_grill_sandwich_01a", -7.05, -1.7, 1.06, -90.0)
	put("prop_am_chair_stool_01a", -5.9, -0.6, 0.04, 90.0)
	put("prop_am_chair_stool_02a", -5.9, 0.9, 0.04, 90.0)
	# ---- household goods low shelving, west wall north end ----
	put("prop_am_int_storage_shelf_01a", -7.55, 2.6, 0.04, -90.0)
	put("prop_am_int_storage_shelf_01a", -7.55, 3.7, 0.04, -90.0)
	put("prop_am_int_storage_shelf_01a", -7.55, 4.8, 0.04, -90.0)
	# ---- entrance area ----
	put("mint_rug_02a", -0.6, -3.1, 0.045, 0.0)
	put("prop_am_display_magazine_01a", -5.0, -3.3, 0.04, 0.0)
	put("prop_am_display_dvd_01a", -5.9, -3.3, 0.04, 0.0)
	put("prop_am_basket_plastic_01b", -1.5, -4.0, 0.05, 15.0)
	put("prop_am_basket_plastic_01b", -1.5, -4.0, 0.14, -10.0)
	put("prop_am_basket_plastic_01b", -1.5, -4.0, 0.23, 5.0)
	put("prop_am_atm_conv_01a", -7.5, -5.35, 0.0, 90.0)
	put("prop_am_watercooler_01a", 2.2, 5.5, 0.0, 180.0)
	put("mint_fridge_icecream_01a", 1.0, 5.5, 0.0, 180.0)
	await shot("fitout-fixtures")


func merchandising() -> void:
	# candy boxes on the checkout counter, a couple turned naturally
	var top := 0.90
	var candies := ["prop_am_snack_candy_bar_box_candybox_01a", "prop_am_snack_candy_bar_box_choco_01a",
		"prop_am_snack_candy_bar_box_mrite_01a", "prop_am_snack_candy_bar_box_twankiep_01a"]
	var cx := 2.15
	var cyaws := [4.0, -12.0, 8.0, -6.0]
	for k in candies.size():
		put(candies[k], cx, -3.35, top, cyaws[k])
		cx += 0.24
	# register cluster
	put("prop_am_till_scanner_01a", 2.5, -3.8, top, 180.0)
	put("prop_am_receipt_printer_01a", 2.75, -3.75, top, 160.0)
	put("prop_am_com_cash_pile_used_01a", 2.35, -3.75, top, 40.0)
	# cups + jug at the coffee station
	put("prop_am_cup_coffee_01a", -6.9, 0.62, 1.06, 20.0)
	put("prop_am_cup_coffee_01a", -6.88, 0.78, 1.06, -30.0)
	put("prop_am_coffee_jug_01a", -6.9, 0.05, 1.06, 90.0)
	put("prop_am_coffee_tray_takeaway_01a", -6.9, -0.25, 1.06, 0.0)
	# soda packs stacked by the cooler wall (restock drop)
	put("prop_am_soda_ecola_light_pack_01a", 7.35, 0.9, 0.04, 80.0)
	put("prop_am_soda_ecola_light_pack_01a", 7.35, 1.15, 0.04, 100.0)
	put("prop_am_soda_ecola_light_pack_01a", 7.33, 1.02, 0.18, 15.0)
	# boxes on the low household shelving
	put("prop_am_box_cardboard_03a", -7.5, 2.6, 0.80, -90.0)
	put("prop_am_box_cardboard_01a", -7.55, 3.7, 0.80, -70.0)
	# water cooler bottle
	put("prop_am_watercooler_bottle_01a", 2.2, 5.5, 1.06, 0.0)


func history() -> void:
	# delivery halfway unpacked in the stockroom
	put("prop_am_chips_pallet_01a", 2.6, 4.5, 0.04, 12.0)
	put("prop_am_beer_disp_pallet_01a", 5.6, 3.7, 0.04, -8.0)
	put("prop_am_box_cardboard_05a", 3.4, 4.4, 0.04, 30.0)
	put("prop_am_box_cardboard_07a", 3.4, 4.4, 0.71, -15.0)
	put("prop_am_box_cardboard_03a", 4.1, 5.0, 0.04, 75.0)
	put("prop_am_box_cardboard_01a", 3.9, 4.9, 0.44, 10.0)
	put("mint_box_cardboard_flat_01a", 2.5, 5.6, 0.04, 90.0)
	put("prop_am_crate_beer_pisswasser_01a", 6.3, 3.2, 0.04, 20.0)
	put("prop_am_crate_beer_barracho_01a", 6.3, 3.2, 0.32, -10.0)
	put("prop_am_crate_beer_logger_01a", 6.5, 3.5, 0.04, 65.0)
	# cleaning gear near the service door
	put("prop_am_mopbucket_01a", 4.3, 5.55, 0.04, -70.0)
	put("prop_am_tool_broom_01a", 4.75, 5.75, 0.04, -85.0)
	put("prop_am_bucket_05a", 4.05, 5.35, 0.04, 40.0)
	put("prop_am_bin_01a", 5.4, 5.6, 0.04, 0.0)
	# stockroom shelving with boxes
	put("prop_am_int_storage_shelf_01a", 7.55, 3.4, 0.04, 90.0)
	put("prop_am_int_storage_shelf_01a", 7.55, 4.5, 0.04, 90.0)
	put("prop_am_box_cardboard_05a", 7.5, 3.4, 0.80, 90.0)
	put("prop_am_box_cardboard_03a", 7.55, 4.5, 0.80, 80.0)
	# trash bin by the coffee station
	put("mint_bin_01", -6.6, 2.0, 0.04, 0.0)
	# extinguisher by the stockroom door
	put("prop_am_extinguisher_02a", 1.75, 2.75, 1.0, 0.0)


func ceiling_and_services() -> void:
	# acoustic tile ceiling over the whole shop
	for cx in [-6.0, -2.0, 2.0, 6.0]:
		for cy in [-4.0, 0.0, 4.0]:
			put("kit_x_clg_4_aco", cx, cy, 3.0, 0.0)
	# lights: track over checkout, neon strip over the cooler wall, vents, AC, alarms
	put("kit_x_in_trkl_4", 3.4, -3.6, 3.0, 0.0)
	put("kit_x_in_neon_4", -3.0, 5.2, 3.0, 0.0)
	put("mint_aircon_vent_01a", -1.5, -1.0, 2.985, 0.0)
	put("mint_aircon_vent_01a", 2.5, 1.5, 2.985, 90.0)
	put("mint_aircon_vent_01a", -5.5, 2.5, 2.985, 0.0)
	put("mint_aircon_ceiling_01a", 0.5, -1.5, 3.0, 0.0)
	put("mint_aircon_ceiling_01a", -4.5, 3.5, 3.0, 0.0)
	put("prop_am_alarm_smoke_01a", -2.5, 0.5, 2.995, 0.0)
	put("prop_am_alarm_smoke_01a", 5.0, -3.0, 2.995, 0.0)
	put("prop_am_alarm_smoke_01a", 4.5, 4.5, 2.995, 0.0)
	put("prop_am_fire_alarm_ceiling_01a", 6.5, 1.0, 2.99, 0.0)
	# cameras: over the door and over the cooler wall
	put("prop_am_cctv_camera_01a", 0.9, -4.5, 2.75, 235.0)
	put("prop_am_cctv_camera_01a", -7.6, 5.6, 2.75, 55.0)
	put("mint_sign_cctv_01a", 1.05, -5.1, 2.1, 90.0)
	# stockroom: exposed duct + electrical panel + bare strip light
	put("kit_x_in_trkl_4", 4.8, 4.2, 3.0, 0.0)
	put("kit_x_hv_d2", 6.2, 4.6, 3.05, 0.0)
	put("kit_x_el_box_l", 7.85, 2.9, 1.6, 90.0)


func signage() -> void:
	# LUCKY PENNY in neon orange over the entrance, facing the street through the recess
	var word := "LUCKY PENNY"
	var advance := 0.40
	var x0 := -0.6 - (word.length() - 1) * advance * 0.5
	for i in word.length():
		var ch := word.substr(i, 1)
		if ch == " ":
			continue
		put("kit_x_lt_bno6_" + ch, x0 + i * advance, -4.42, 2.72, 0.0)
	# MARKET in gold on the storefront fascia east of the recess
	var word2 := "MARKET"
	var adv2 := 0.34
	var x20 := 4.5 - (word2.length() - 1) * adv2 * 0.5
	for i in word2.length():
		put("kit_x_lt_bp4g_" + word2.substr(i, 1), x20 + i * adv2, -6.02, 2.98, 0.0)
	# blade sign on the recess cheek
	put("kit_bld_a5_neonsign", 1.12, -5.2, 1.45, 90.0)
	# interior signs
	put("mint_sign_cashier_01a", 3.35, -4.35, 2.15, 0.0)
	put("mint_sign_sale_01a", -3.5, -3.15, 1.75, 180.0)
	put("mint_sign_low_price_01a", 0.8, -3.1, 2.1, 180.0)
	put("mint_sign_bogo_sale_01a", 3.4, -1.9, 1.8, 180.0)
	put("mint_sign_food_01a", -7.8, -0.3, 2.3, -90.0)
	put("mint_sign_store_open_01a", 0.35, -4.42, 2.05, 0.0)
	put("mint_sign_shoplift_01a", -1.6, -4.42, 2.0, 0.0)
	put("mint_sign_credit_01a", 4.3, -4.35, 2.0, 0.0)
	put("mint_sign_beer_01a", 0.62, 4.9, 2.45, 180.0)
	put("mint_sign_liquor_01a", 6.0, 3.02, 2.3, 0.0)
	put("mint_sign_fireexit_01a", 3.0, 2.62, 2.35, 0.0)
	put("prop_am_clock_wall_ecola_01a", 7.85, -3.3, 2.5, -90.0)
	# chalkboard specials behind the counter
	put("kit_bld_a5_chalkbrd", 5.9, -5.85, 0.0, 0.0)
	await shot("fitout-dressed")

