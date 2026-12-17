class_name ChopShopZone3D
extends Area3D

## Nighttime Chop Shop Zone parked near TeamVan3D.
## Driving a StealableCar3D into this zone immediately ejects the driver, sells the car
## Host-authoritatively at 100% value via GameSession.process_loot_sale, and plays SFX!

signal car_sold(car_id: String, sale_value: int, driver_peer_id: int)

const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

@export var zone_extents: Vector3 = Vector3(3.6, 2.8, 6.2)
@export var require_hotwired_or_driver: bool = false


func _ready() -> void:
	add_to_group("chop_shop_zone")
	collision_layer = LAYER_ZONE_TRIGGER
	collision_mask = LAYER_VEHICLE_BODY
	monitoring = true
	monitorable = true
	_ensure_nodes()
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)


func _physics_process(_delta: float) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		sell_cars_in_zone()


func sell_vehicle(car: StealableCar3D) -> int:
	return try_sell_car(car)


func process_car_sale(car: StealableCar3D) -> int:
	return try_sell_car(car)


func try_sell_car(car: StealableCar3D) -> int:
	if car == null or not is_instance_valid(car) or car.is_sold:
		return 0
	if not ModelLoaderHelper.is_host_authority(self):
		return 0
	if require_hotwired_or_driver and not car.is_hotwired and car.driver == null:
		return 0

	var trunk_val: int = car.get_trunk_loot_total_value() if car.has_method("get_trunk_loot_total_value") else 0
	var trunk_cnt: int = car.get_trunk_loot_count() if car.has_method("get_trunk_loot_count") else 0
	var value: int = maxi(0, car.car_value) + maxi(0, trunk_val)

	var driver_peer_id: int = car.driver_peer_id if car.driver_peer_id > 0 else 1
	if car.driver != null and is_instance_valid(car.driver):
		if "peer_id" in car.driver:
			driver_peer_id = int(car.driver.get("peer_id"))
		if car.driver.has_method("notify_message"):
			if trunk_cnt > 0:
				car.driver.call("notify_message", "Đã bán xe + %d món trong cốp: +$%d Quota!" % [trunk_cnt, value])
			else:
				car.driver.call("notify_message", "Đã bán xe ăn trộm: +%d$ Quota!" % value)
		car.exit_car()

	var cid: String = car.car_id
	car.is_sold = true
	if trunk_cnt > 0:
		ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", float(trunk_cnt))
		ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(trunk_val))
		if "trunk_loot_manifest" in car:
			var raw_manifest: Variant = car.get("trunk_loot_manifest")
			if raw_manifest is Array:
				for entry_var: Variant in (raw_manifest as Array):
					if entry_var is Dictionary:
						ModelLoaderHelper.record_item_condition_sample(
							self, float((entry_var as Dictionary).get("condition_pct", 100.0))
						)
	ModelLoaderHelper.play_sfx_3d(self, "cash_lever", global_position, 0.5, 0.04, true)
	if value > 0:
		ModelLoaderHelper.process_loot_sale(self, value)
	car_sold.emit(cid, value, driver_peer_id)
	car.despawn_sold_everywhere()
	return value


func sell_cars_in_zone() -> int:
	var total_sold_value: int = 0
	var candidates: Array[StealableCar3D] = []

	if monitoring:
		for body in get_overlapping_bodies():
			if body is StealableCar3D and not candidates.has(body):
				candidates.append(body as StealableCar3D)

	if is_inside_tree() and get_tree() != null:
		for node in get_tree().get_nodes_in_group("stealable_car"):
			if node is StealableCar3D:
				var sc: StealableCar3D = node as StealableCar3D
				if not candidates.has(sc) and _is_point_inside_zone(sc.global_position):
					candidates.append(sc)

	for car in candidates:
		total_sold_value += try_sell_car(car)

	return total_sold_value


func _on_body_entered(body: Node3D) -> void:
	if body is StealableCar3D and ModelLoaderHelper.is_host_authority(self):
		try_sell_car(body as StealableCar3D)


func _is_point_inside_zone(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	var half: Vector3 = zone_extents * 0.5 + Vector3(0.35, 0.6, 0.35)
	return (
		absf(local_pos.x) <= half.x
		and absf(local_pos.y) <= half.y + 1.0
		and absf(local_pos.z) <= half.z
	)


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var box := BoxShape3D.new()
	box.size = zone_extents
	cs.shape = box
	cs.position = Vector3(0.0, zone_extents.y * 0.5, 0.0)

	var pad: MeshInstance3D = get_node_or_null("ChopShopPad") as MeshInstance3D
	if pad == null:
		pad = MeshInstance3D.new()
		pad.name = "ChopShopPad"
		add_child(pad)
	var pm := BoxMesh.new()
	pm.size = Vector3(zone_extents.x - 0.16, 0.020, zone_extents.z - 0.16)
	pad.mesh = pm
	pad.position = Vector3(0.0, 0.010, 0.0)
	pad.material_override = _make_chop_bay_deck_material()
	_ensure_chop_shop_industrial_trim()


func _make_chop_bay_deck_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.16, 0.19)
	mat.metallic = 0.30
	mat.roughness = 0.76
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.42, 0.42, 0.42)
	if ResourceLoader.exists("res://assets/textures/asphalt_road.png"):
		var tex: Texture2D = load("res://assets/textures/asphalt_road.png") as Texture2D
		if tex != null:
			mat.albedo_texture = tex
			mat.albedo_color = Color(0.44, 0.48, 0.54)
	if ResourceLoader.exists("res://assets/textures/asphalt_road_normal.png"):
		var ntex: Texture2D = load("res://assets/textures/asphalt_road_normal.png") as Texture2D
		if ntex != null:
			mat.normal_enabled = true
			mat.normal_scale = 0.82
			mat.normal_texture = ntex
	if ResourceLoader.exists("res://assets/textures/asphalt_road_rough.png"):
		var rtex: Texture2D = load("res://assets/textures/asphalt_road_rough.png") as Texture2D
		if rtex != null:
			mat.roughness_texture = rtex
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	return mat


func _ensure_chop_shop_industrial_trim() -> void:
	if get_node_or_null("ChopShopTrimRoot") != null:
		return
	var trim_root := Node3D.new()
	trim_root.name = "ChopShopTrimRoot"
	add_child(trim_root)

	var steel_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.17, 0.19, 0.23), 0.65, 0.42)
	var chevron_teal_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.64, 0.72), 0.22, 0.58)
	var chevron_dark_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.09, 0.11, 0.14), 0.20, 0.78)
	var led_cyan_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.24, 0.88, 0.96), 0.15, 0.30, Color(0.08, 0.46, 0.55)
	)

	var hx: float = zone_extents.x * 0.5
	var hz: float = zone_extents.z * 0.5
	var rail_w: float = 0.15
	var rail_h: float = 0.028

	# Beveled side wheel-curb rails + alternating painted hazard chevrons
	for side_x: int in [-1, 1]:
		var rail := MeshInstance3D.new()
		rail.name = "ChopSideRail_%d" % side_x
		var rbm := BoxMesh.new()
		rbm.size = Vector3(rail_w, rail_h, zone_extents.z - 0.12)
		rail.mesh = rbm
		rail.position = Vector3(float(side_x) * (hx - rail_w * 0.5), rail_h * 0.5, 0.0)
		rail.material_override = steel_mat
		trim_root.add_child(rail)

		var seg_cnt: int = maxi(int(zone_extents.z / 0.44), 6)
		var seg_span: float = (zone_extents.z - 0.44) / float(seg_cnt)
		for s_i: int in range(seg_cnt):
			var chev := MeshInstance3D.new()
			var cbm := BoxMesh.new()
			cbm.size = Vector3(rail_w * 0.76, 0.005, seg_span * 0.86)
			chev.mesh = cbm
			var cz: float = -((zone_extents.z - 0.44) * 0.5) + (float(s_i) + 0.5) * seg_span
			chev.position = Vector3(float(side_x) * (hx - rail_w * 0.5), rail_h + 0.003, cz)
			chev.rotation.y = deg_to_rad(-18.0 * float(side_x))
			chev.material_override = chevron_teal_mat if (s_i % 2 == 0) else chevron_dark_mat
			trim_root.add_child(chev)

		# Tire alignment guide strip inside bay
		var tread := MeshInstance3D.new()
		tread.name = "WheelTrackGuide_%d" % side_x
		var tbm := BoxMesh.new()
		tbm.size = Vector3(0.34, 0.004, zone_extents.z - 0.70)
		tread.mesh = tbm
		tread.position = Vector3(float(side_x) * 0.78, 0.022, 0.0)
		tread.material_override = steel_mat
		trim_root.add_child(tread)

	# Front/Rear threshold ramps
	for side_z: int in [-1, 1]:
		var thresh := MeshInstance3D.new()
		thresh.name = "ChopThreshold_%d" % side_z
		var thm := BoxMesh.new()
		thm.size = Vector3(zone_extents.x - rail_w * 2.0, 0.022, 0.14)
		thresh.mesh = thm
		thresh.position = Vector3(0.0, 0.011, float(side_z) * (hz - 0.07))
		thresh.material_override = steel_mat
		trim_root.add_child(thresh)

	# 4 Low corner LED bollards
	var b_cyl := CylinderMesh.new()
	b_cyl.top_radius = 0.062
	b_cyl.bottom_radius = 0.078
	b_cyl.height = 0.32
	b_cyl.radial_segments = 10
	var b_ring := CylinderMesh.new()
	b_ring.top_radius = 0.066
	b_ring.bottom_radius = 0.066
	b_ring.height = 0.036
	b_ring.radial_segments = 10

	var b_idx: int = 0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			post.name = "ChopBollard_%d" % b_idx
			post.mesh = b_cyl
			post.position = Vector3(sx * (hx - 0.08), 0.16, sz * (hz - 0.08))
			post.material_override = steel_mat
			trim_root.add_child(post)

			var led := MeshInstance3D.new()
			led.name = "ChopBollardLED_%d" % b_idx
			led.mesh = b_ring
			led.position = Vector3(0.0, 0.12, 0.0)
			led.material_override = led_cyan_mat
			post.add_child(led)
			b_idx += 1
