class_name ChopShopZone3D
extends Area3D

## Nighttime Chop Shop Zone parked near TeamVan3D.
## Driving a StealableCar3D into this zone immediately ejects the driver and sells the car
## at 100% value via GameSession.process_loot_sale!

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
	sell_cars_in_zone()


func sell_vehicle(car: StealableCar3D) -> int:
	return try_sell_car(car)


func process_car_sale(car: StealableCar3D) -> int:
	return try_sell_car(car)


func try_sell_car(car: StealableCar3D) -> int:
	if car == null or not is_instance_valid(car) or car.is_sold:
		return 0
	if require_hotwired_or_driver and not car.is_hotwired and car.driver == null:
		return 0

	var driver_peer_id: int = 1
	if car.driver != null and is_instance_valid(car.driver):
		if "peer_id" in car.driver:
			driver_peer_id = int(car.driver.get("peer_id"))
		if car.driver.has_method("notify_message"):
			car.driver.call("notify_message", "Đã bán xe ăn trộm: +%d$ Quota!" % car.car_value)
		car.exit_car()

	var value: int = maxi(0, car.car_value)
	var cid: String = car.car_id
	car.is_sold = true
	if value > 0:
		ModelLoaderHelper.process_loot_sale(self, value)
	car_sold.emit(cid, value, driver_peer_id)
	car.queue_free()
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
	if body is StealableCar3D:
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

	if get_node_or_null("ChopShopPad") == null:
		var pad := MeshInstance3D.new()
		pad.name = "ChopShopPad"
		var pm := BoxMesh.new()
		pm.size = Vector3(zone_extents.x, 0.05, zone_extents.z)
		pad.mesh = pm
		pad.position = Vector3(0.0, 0.025, 0.0)
		pad.material_override = ModelLoaderHelper.make_flat_material(
			Color(0.18, 0.85, 0.95), 0.25, 0.65, Color(0.08, 0.45, 0.55)
		)
		add_child(pad)
