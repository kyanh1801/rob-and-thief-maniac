class_name ChopShopZone3D
extends Area3D

## Nighttime Chop Shop Zone parked near TeamVan3D.
## Driving a StealableCar3D into this zone immediately ejects the driver, sells the car
## Host-authoritatively at 100% value via GameSession.process_loot_sale, and plays SFX!

signal car_sold(car_id: String, sale_value: int, driver_peer_id: int)

const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

@export var zone_extents: Vector3 = Vector3(4.5, 2.8, 6.2)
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
	if get_node_or_null("CollisionShape3D") == null:
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = zone_extents
		cs.shape = box
		cs.position = Vector3(0.0, zone_extents.y * 0.5, 0.0)
		add_child(cs)

	var pad: MeshInstance3D = get_node_or_null("ChopShopPad") as MeshInstance3D
	if pad == null:
		pad = MeshInstance3D.new()
		pad.name = "ChopShopPad"
		var pm := BoxMesh.new()
		pm.size = Vector3(zone_extents.x, 0.05, zone_extents.z)
		pad.mesh = pm
		pad.position = Vector3(0.0, 0.025, 0.0)
		add_child(pad)
	pad.material_override = ModelLoaderHelper.make_flat_material(
		Color(0.14, 0.58, 0.68), 0.22, 0.72, Color(0.04, 0.22, 0.28)
	)
