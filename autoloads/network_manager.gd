extends Node

# NetworkManager Autoload ("*res://autoloads/network_manager.gd")
# Host-authoritative 1-4 player ENet multiplayer + seamless Solo local mode.
# Tracks live SceneTree scene path so late-joining Co-op Clients immediately
# transition out of main_menu.tscn into the Host's active map.

signal peer_list_changed(peers: Array[int])
signal player_info_updated(peer_id: int, info: Dictionary)
signal connection_succeeded_event()
signal connection_failed_event(reason: String)
signal server_disconnected_event()
signal scene_transition_started(map_id: String, scene_path: String)
signal all_peers_scene_ready(map_id: String)
signal chat_message_received(sender_peer_id: int, sender_name: String, message: String)

const DEFAULT_PORT: int = 24560
const MAX_PLAYERS: int = 4
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu/main_menu.tscn"

const MASK_PALETTE: Array[Color] = [
	Color(0.88, 0.18, 0.22, 1.0), # Đỏ Đạo Chích
	Color(0.18, 0.52, 0.94, 1.0), # Xanh Lam
	Color(0.20, 0.80, 0.42, 1.0), # Xanh Ngọc
	Color(0.96, 0.76, 0.16, 1.0), # Vàng Hoàng Kim
	Color(0.68, 0.28, 0.92, 1.0), # Tím Neon
	Color(0.16, 0.84, 0.88, 1.0), # Lục Lam Cyber
	Color(0.96, 0.48, 0.14, 1.0), # Cam Cháy
	Color(0.94, 0.30, 0.66, 1.0), # Hồng Đậm
]

var is_online_multiplayer: bool = false
var connected_peers: Array[int] = [1]
var player_infos: Dictionary = {}
var current_map_id: String = "main_menu"
var current_scene_path: String = MAIN_MENU_SCENE_PATH
var local_player_name: String = "Đạo Chích"
var local_mask_color: Color = MASK_PALETTE[0]
var auto_change_scene_tree: bool = true

var _enet_peer: ENetMultiplayerPeer = null
var _scene_ready_peers: Dictionary = {}
var _fade_layer: CanvasLayer = null
var _fade_rect: ColorRect = null
var _fade_tween: Tween = null


func _init() -> void:
	_reset_to_solo_defaults()


func _ready() -> void:
	_ensure_solo_peer_present()
	_sync_current_scene_from_tree(false)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	_sync_current_scene_from_tree(true)


func _resolve_map_id_from_path(scene_path: String) -> String:
	if scene_path.is_empty() or scene_path == MAIN_MENU_SCENE_PATH or scene_path.ends_with("main_menu.tscn"):
		return "main_menu"
	if GameRegistry != null:
		for m_def: MapDef in GameRegistry.get_all_maps():
			if m_def.scene_path == scene_path:
				return m_def.id
	return scene_path.get_file().get_basename()


func _sync_current_scene_from_tree(broadcast_if_host: bool) -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var live_path: String = tree.current_scene.scene_file_path
	if live_path.is_empty() or live_path == current_scene_path:
		return
	current_scene_path = live_path
	current_map_id = _resolve_map_id_from_path(live_path)
	if broadcast_if_host and is_online_multiplayer and is_host() and multiplayer.multiplayer_peer != null:
		_rpc_sync_full_roster.rpc(connected_peers, player_infos, current_map_id, current_scene_path)


func _reset_to_solo_defaults() -> void:
	is_online_multiplayer = false
	connected_peers = [1]
	player_infos = {
		1: {
			"peer_id": 1,
			"name": local_player_name,
			"mask_color": local_mask_color,
			"ready": true,
		}
	}
	if is_inside_tree() and get_tree() != null and get_tree().current_scene != null:
		var live_path: String = get_tree().current_scene.scene_file_path
		if not live_path.is_empty():
			current_scene_path = live_path
			current_map_id = _resolve_map_id_from_path(live_path)


func _ensure_solo_peer_present() -> void:
	if not is_online_multiplayer:
		if not connected_peers.has(1):
			connected_peers.push_front(1)
		if not player_infos.has(1):
			player_infos[1] = {
				"peer_id": 1,
				"name": local_player_name,
				"mask_color": local_mask_color,
				"ready": true,
			}


func start_solo_game(
	player_name: String = "Đạo Chích",
	mask_color: Color = MASK_PALETTE[0]
) -> void:
	disconnect_network()
	local_player_name = player_name if not player_name.strip_edges().is_empty() else "Đạo Chích"
	local_mask_color = mask_color
	is_online_multiplayer = false
	connected_peers = [1]
	player_infos = {
		1: {
			"peer_id": 1,
			"name": local_player_name,
			"mask_color": local_mask_color,
			"ready": true,
		}
	}
	peer_list_changed.emit(connected_peers.duplicate())
	player_info_updated.emit(1, (player_infos[1] as Dictionary).duplicate())


func host_game(
	port: int = DEFAULT_PORT,
	max_players: int = MAX_PLAYERS,
	player_name: String = "Chủ Phòng",
	mask_color: Color = MASK_PALETTE[0]
) -> Error:
	disconnect_network()
	local_player_name = player_name if not player_name.strip_edges().is_empty() else "Chủ Phòng"
	local_mask_color = mask_color

	var clamped_max: int = clampi(max_players, 1, MAX_PLAYERS)
	_enet_peer = ENetMultiplayerPeer.new()
	var err: Error = _enet_peer.create_server(port, clamped_max)
	if err != OK:
		_enet_peer = null
		_reset_to_solo_defaults()
		connection_failed_event.emit("Không thể mở cổng mạng %d (mã lỗi %d)" % [port, int(err)])
		return err

	multiplayer.multiplayer_peer = _enet_peer
	is_online_multiplayer = true
	connected_peers = [1]
	player_infos = {
		1: {
			"peer_id": 1,
			"name": local_player_name,
			"mask_color": local_mask_color,
			"ready": true,
		}
	}
	_sync_current_scene_from_tree(false)
	peer_list_changed.emit(connected_peers.duplicate())
	player_info_updated.emit(1, (player_infos[1] as Dictionary).duplicate())
	connection_succeeded_event.emit()
	return OK


func join_game(
	ip: String = "127.0.0.1",
	port: int = DEFAULT_PORT,
	player_name: String = "Đồng Đội",
	mask_color: Color = MASK_PALETTE[1]
) -> Error:
	disconnect_network()
	var target_ip: String = ip.strip_edges()
	if target_ip.is_empty():
		target_ip = "127.0.0.1"
	local_player_name = player_name if not player_name.strip_edges().is_empty() else "Đồng Đội"
	local_mask_color = mask_color

	_enet_peer = ENetMultiplayerPeer.new()
	var err: Error = _enet_peer.create_client(target_ip, port)
	if err != OK:
		_enet_peer = null
		_reset_to_solo_defaults()
		connection_failed_event.emit("Không thể kết nối tới %s:%d (mã lỗi %d)" % [target_ip, port, int(err)])
		return err

	multiplayer.multiplayer_peer = _enet_peer
	is_online_multiplayer = true
	_sync_current_scene_from_tree(false)
	return OK


func disconnect_network() -> void:
	if _enet_peer != null:
		_enet_peer.close()
		_enet_peer = null
	if is_inside_tree() and multiplayer != null:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_reset_to_solo_defaults()
	peer_list_changed.emit(connected_peers.duplicate())


func is_host() -> bool:
	if not is_online_multiplayer or not is_inside_tree():
		return true
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return true
	return multiplayer.is_server()


func get_local_peer_id() -> int:
	if not is_online_multiplayer or not is_inside_tree():
		return 1
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


func get_player_count() -> int:
	_ensure_solo_peer_present()
	return maxi(connected_peers.size(), 1)


func get_connected_peers() -> Array[int]:
	_ensure_solo_peer_present()
	return connected_peers.duplicate()


func set_simulated_player_count(count: int) -> void:
	var clamped: int = clampi(count, 1, MAX_PLAYERS)
	connected_peers.clear()
	for i: int in range(1, clamped + 1):
		connected_peers.append(i)
		if not player_infos.has(i):
			var palette_idx: int = (i - 1) % MASK_PALETTE.size()
			player_infos[i] = {
				"peer_id": i,
				"name": "Đạo Chích #%d" % i,
				"mask_color": MASK_PALETTE[palette_idx],
				"ready": true,
			}
	peer_list_changed.emit(connected_peers.duplicate())


func set_player_mask_color(peer_id: int, color: Color) -> void:
	_update_local_player_info(peer_id, "", color, true)
	if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_sync_player_cosmetics.rpc(peer_id, get_player_name(peer_id), color)


func get_player_mask_color(peer_id: int) -> Color:
	if player_infos.has(peer_id):
		var info: Dictionary = player_infos[peer_id] as Dictionary
		return info.get("mask_color", MASK_PALETTE[0]) as Color
	var idx: int = absi(peer_id - 1) % MASK_PALETTE.size()
	return MASK_PALETTE[idx]


func set_player_name(peer_id: int, p_name: String) -> void:
	var clean: String = p_name.strip_edges()
	if clean.is_empty():
		clean = "Đạo Chích #%d" % peer_id
	_update_local_player_info(peer_id, clean, get_player_mask_color(peer_id), false)
	if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_sync_player_cosmetics.rpc(peer_id, clean, get_player_mask_color(peer_id))


func get_player_name(peer_id: int) -> String:
	if player_infos.has(peer_id):
		var info: Dictionary = player_infos[peer_id] as Dictionary
		return String(info.get("name", "Đạo Chích #%d" % peer_id))
	return "Đạo Chích #%d" % peer_id


func _update_local_player_info(
	peer_id: int,
	new_name: String,
	new_color: Color,
	update_color: bool
) -> void:
	var info: Dictionary = {}
	if player_infos.has(peer_id):
		info = (player_infos[peer_id] as Dictionary).duplicate()
	else:
		info = {
			"peer_id": peer_id,
			"name": "Đạo Chích #%d" % peer_id,
			"mask_color": MASK_PALETTE[absi(peer_id - 1) % MASK_PALETTE.size()],
			"ready": true,
		}
	if not new_name.is_empty():
		info["name"] = new_name
	if update_color:
		info["mask_color"] = new_color
	player_infos[peer_id] = info
	if peer_id == get_local_peer_id():
		local_player_name = String(info["name"])
		local_mask_color = info["mask_color"] as Color
	player_info_updated.emit(peer_id, info.duplicate())


@rpc("any_peer", "call_local", "reliable")
func _rpc_sync_player_cosmetics(peer_id: int, p_name: String, color: Color) -> void:
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	if sender != 0 and sender != 1 and sender != peer_id:
		return
	_update_local_player_info(peer_id, p_name, color, true)


func send_chat_message(message: String) -> void:
	var trimmed: String = message.strip_edges()
	if trimmed.is_empty():
		return
	var sender_id: int = get_local_peer_id()
	var sender_name: String = get_player_name(sender_id)
	if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_broadcast_chat.rpc(sender_id, sender_name, trimmed)
	else:
		chat_message_received.emit(sender_id, sender_name, trimmed)


@rpc("any_peer", "call_local", "reliable")
func _rpc_broadcast_chat(sender_id: int, sender_name: String, message: String) -> void:
	chat_message_received.emit(sender_id, sender_name, message)


func request_change_map(map_id: String, force_tree_change: bool = false) -> bool:
	if not is_host():
		if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_client_request_change_map.rpc_id(1, map_id)
		return false
	if map_id == "main_menu":
		_scene_ready_peers.clear()
		if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_transition_to_scene.rpc("main_menu", MAIN_MENU_SCENE_PATH, force_tree_change)
		else:
			_apply_scene_transition("main_menu", MAIN_MENU_SCENE_PATH, force_tree_change)
		return true
	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def == null:
		return false
	_scene_ready_peers.clear()
	if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_transition_to_scene.rpc(map_def.id, map_def.scene_path, force_tree_change)
	else:
		_apply_scene_transition(map_def.id, map_def.scene_path, force_tree_change)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_request_change_map(map_id: String) -> void:
	if is_host():
		request_change_map(map_id)


func change_scene_to_path(
	scene_path: String,
	map_id: String = "",
	force_tree_change: bool = false
) -> Error:
	var resolved_map_id: String = map_id if not map_id.is_empty() else _resolve_map_id_from_path(scene_path)
	if is_online_multiplayer and is_host() and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_scene_ready_peers.clear()
		_rpc_transition_to_scene.rpc(resolved_map_id, scene_path, force_tree_change)
		return OK
	return _apply_scene_transition(resolved_map_id, scene_path, force_tree_change)


@rpc("authority", "call_local", "reliable")
func _rpc_transition_to_scene(
	map_id: String,
	scene_path: String,
	force_tree_change: bool
) -> void:
	_apply_scene_transition(map_id, scene_path, force_tree_change)


func _apply_scene_transition(
	map_id: String,
	scene_path: String,
	force_tree_change: bool
) -> Error:
	current_map_id = map_id if not map_id.is_empty() else _resolve_map_id_from_path(scene_path)
	current_scene_path = scene_path
	scene_transition_started.emit(current_map_id, scene_path)

	var err: Error = OK
	var should_switch_tree: bool = auto_change_scene_tree and is_inside_tree()
	if should_switch_tree and (get_tree().current_scene != null or force_tree_change):
		if ResourceLoader.exists(scene_path):
			if DisplayServer.get_name() != "headless":
				_play_scene_transition_fade(0.25)
			err = get_tree().change_scene_to_file(scene_path)

	var my_id: int = get_local_peer_id()
	if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		if is_host():
			_mark_peer_scene_ready(my_id, current_map_id)
		else:
			_rpc_notify_peer_scene_ready.rpc_id(1, my_id, current_map_id)
	else:
		_scene_ready_peers[1] = true
		all_peers_scene_ready.emit(current_map_id)
	return err


@rpc("any_peer", "call_remote", "reliable")
func _rpc_notify_peer_scene_ready(peer_id: int, map_id: String) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	_mark_peer_scene_ready(actual_peer, map_id)


func _mark_peer_scene_ready(peer_id: int, map_id: String) -> void:
	if map_id != current_map_id:
		return
	_scene_ready_peers[peer_id] = true
	for pid: int in connected_peers:
		if not bool(_scene_ready_peers.get(pid, false)):
			return
	if is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_broadcast_all_peers_ready.rpc(map_id)
	else:
		all_peers_scene_ready.emit(map_id)


@rpc("authority", "call_local", "reliable")
func _rpc_broadcast_all_peers_ready(map_id: String) -> void:
	all_peers_scene_ready.emit(map_id)


func _on_peer_connected(peer_id: int) -> void:
	_sync_current_scene_from_tree(false)
	if not connected_peers.has(peer_id):
		connected_peers.append(peer_id)
		connected_peers.sort()
	if not player_infos.has(peer_id):
		var palette_idx: int = absi(peer_id - 1) % MASK_PALETTE.size()
		player_infos[peer_id] = {
			"peer_id": peer_id,
			"name": "Đạo Chích #%d" % peer_id,
			"mask_color": MASK_PALETTE[palette_idx],
			"ready": true,
		}
	peer_list_changed.emit(connected_peers.duplicate())
	if is_host() and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_sync_full_roster.rpc(connected_peers, player_infos, current_map_id, current_scene_path)


func _on_peer_disconnected(peer_id: int) -> void:
	connected_peers.erase(peer_id)
	player_infos.erase(peer_id)
	_scene_ready_peers.erase(peer_id)
	if connected_peers.is_empty() and not is_online_multiplayer:
		connected_peers = [1]
	peer_list_changed.emit(connected_peers.duplicate())
	if is_host() and is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_sync_full_roster.rpc(connected_peers, player_infos, current_map_id, current_scene_path)


func _on_connected_to_server() -> void:
	_sync_current_scene_from_tree(false)
	var my_id: int = multiplayer.get_unique_id()
	if not connected_peers.has(my_id):
		connected_peers.append(my_id)
		connected_peers.sort()
	_rpc_register_client_info.rpc_id(1, my_id, local_player_name, local_mask_color)
	connection_succeeded_event.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_register_client_info(peer_id: int, p_name: String, mask_color: Color) -> void:
	if not is_host():
		return
	_sync_current_scene_from_tree(false)
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_id: int = sender if sender > 0 else peer_id
	if not connected_peers.has(actual_id):
		connected_peers.append(actual_id)
		connected_peers.sort()
	_update_local_player_info(actual_id, p_name, mask_color, true)
	peer_list_changed.emit(connected_peers.duplicate())
	_rpc_sync_full_roster.rpc(connected_peers, player_infos, current_map_id, current_scene_path)


@rpc("authority", "call_local", "reliable")
func _rpc_sync_full_roster(
	peers: Array,
	infos: Dictionary,
	host_map_id: String,
	host_scene_path: String
) -> void:
	var typed_peers: Array[int] = []
	for p: Variant in peers:
		typed_peers.append(int(p))
	connected_peers = typed_peers
	player_infos = infos.duplicate(true)
	peer_list_changed.emit(connected_peers.duplicate())
	for k: Variant in player_infos.keys():
		var pid: int = int(k)
		player_info_updated.emit(pid, (player_infos[pid] as Dictionary).duplicate())
	if not is_host() and not host_scene_path.is_empty():
		var live_tree_path: String = current_scene_path
		if is_inside_tree() and get_tree() != null and get_tree().current_scene != null:
			var sc_path: String = get_tree().current_scene.scene_file_path
			if not sc_path.is_empty():
				live_tree_path = sc_path
		if live_tree_path != host_scene_path:
			_apply_scene_transition(host_map_id, host_scene_path, false)


func _on_connection_failed() -> void:
	disconnect_network()
	connection_failed_event.emit("Kết nối tới máy chủ thất bại.")


func _on_server_disconnected() -> void:
	disconnect_network()
	server_disconnected_event.emit()


func _ensure_transition_fade_layer() -> void:
	if _fade_layer != null and is_instance_valid(_fade_layer):
		return
	_fade_layer = CanvasLayer.new()
	_fade_layer.name = "SceneTransitionFadeLayer"
	_fade_layer.layer = 120
	add_child(_fade_layer)

	_fade_rect = ColorRect.new()
	_fade_rect.name = "FadeCurtainRect"
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.color = Color(0.03, 0.04, 0.06, 0.0)
	_fade_rect.visible = false
	_fade_layer.add_child(_fade_rect)


func _play_scene_transition_fade(duration_sec: float = 0.25) -> void:
	if DisplayServer.get_name() == "headless" or not auto_change_scene_tree or not is_inside_tree():
		return
	_ensure_transition_fade_layer()
	if _fade_rect == null or not is_instance_valid(_fade_rect):
		return
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_rect.visible = true
	_fade_rect.color = Color(0.03, 0.04, 0.06, 1.0)
	_fade_tween = create_tween()
	_fade_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(_fade_rect, "color:a", 0.0, maxf(duration_sec, 0.05))
	_fade_tween.tween_callback(_hide_fade_rect_after_tween)


func _hide_fade_rect_after_tween() -> void:
	if _fade_rect != null and is_instance_valid(_fade_rect):
		_fade_rect.visible = false
