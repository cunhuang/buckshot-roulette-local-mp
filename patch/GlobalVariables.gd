extends Node

var currentVersion_nr = "v2.2.0"
var currentVersion_hotfix = 6
var using_steam = false

var currentVersion = ""
var versuffix_steam = " (STEAM)"
var versuffix_itch = " (ITCH.IO)"

var discord_link = "https://discord.gg/UdjMNaKkQe"

var using_gl = false
var controllerEnabled = false
var music_enabled = true
var current_button_hovered_over : Control

var colorblind = false
var colorblind_color = Color(1, 1, 0)
var greyscale_death = false
var looping_input_main = false
var looping_input_secondary = false
var cursor_state_after_toggle = false

var default_color_live = Color(1, 0.28, 0.29)
var default_color_blank = Color(0.29, 0.5, 1)
var colorblind_color_live = Color(1, 1, 1)
var colorblind_color_blank = Color(0.34, 0.34, 0.34)

var mp_debugging = false #mp debugging with temporary bots
var mp_printing_to_console = true #whether or not disconnect messages, etc are printed to console
var mp_debug_keys_enabled = false #whether or not the debug keys are enabled
var printing_packets = true #whether or not packets get logged
var sending_lobby_change_alerts_to_console = false #whether or not lobby status changes are sent to the console in lobby
var forcing_lobby_enter_from_main_menu = false #whether or not the game immediately goes to lobby scene from main menu
var message_to_forward = "" #message to forward through scenes, for instance a disconnect message
var original_volume_linear_interaction #original volume for bus 3 (interactions)
var original_volume_linear_music #original volume for bus 1 (music)
var debug_round_index_to_end_game_at : int #the game ends when this round index is met
var disband_lobby_after_exiting_main_scene = false #whether or not the lobby is disbanded when exiting to lobby scene from main
var exiting_to_lobby_after_inactivity = false  #when a user is inactive for a set amount of time, all users exit to the lobby
var timeouts_enabled = false #whether or not timeouts are enabled for adrenaline, turn, shotgun target selection, item grabbing, etc
var skipping_intro = false #whether or not to skip the intro
var lobby_id_found_in_command_line = 0 #lobby ID for when a player joins through an invite with the game closed
var running_short_intro_in_lobby_scene : bool = false #if the user is entering the lobby scene from mp main, or has a command line lobby ID, skip the bootup animation
var command_line_checked = false #whether or not the command line has been checked on running the game
var version_to_check : String = "" #full version string that includes major, minor, patch, hotfix
var steam_id_version_checked_array : Array[int] #array of steam IDs that have the version checked. this must match the steam lobby member array IDs
var returning_to_main_menu_on_popup_close : bool #whether or not closing the popup window will return the user to the main menu
var active_match_customization_dictionary : Dictionary #match customization dictionary that will be used in the game. gets cleared on game end etc
var stashed_match_customization_dictionary : Dictionary #match customization dictionary that will be stored in the current game session
var previous_match_customization_differences : Dictionary #previously active match customization differences that were received by the host

var debug_match_customization = {
	"number_of_rounds": 3,
	"skipping_intro": false,
	"round_property_array": [
		{
			"round_index": 0,
			"starting_health": -1,
			"item_properties": [
				{
					"item_id": 1, #handsaw
					"max_per_player": 2,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 2, #magnifying glass
					"max_per_player": 2,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 3, #jammer
					"max_per_player": 1,
					"max_on_table": 1,
					"is_ingame": true}, 
				{
					"item_id": 4, #cigarettes
					"max_per_player": 1,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 5, #beer
					"max_per_player": 8,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 6, #burner phone
					"max_per_player": 8,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 8, #adrenaline
					"max_per_player": 4,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 9, #inverter
					"max_per_player": 4,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 10, #remote
					"max_per_player": 1,
					"max_on_table": 2,
					"is_ingame": true}],
			"shell_load_properties": [
				{
					"sequence_index": 0,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 1,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 2,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 3,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},]},
		{
			"round_index": 1,
			"starting_health": -1,
			"item_properties": [
				{
					"item_id": 1, #handsaw
					"max_per_player": 2,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 2, #magnifying glass
					"max_per_player": 2,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 3, #jammer
					"max_per_player": 1,
					"max_on_table": 1,
					"is_ingame": true}, 
				{
					"item_id": 4, #cigarettes
					"max_per_player": 1,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 5, #beer
					"max_per_player": 8,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 6, #burner phone
					"max_per_player": 8,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 8, #adrenaline
					"max_per_player": 4,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 9, #inverter
					"max_per_player": 4,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 10, #remote
					"max_per_player": 1,
					"max_on_table": 2,
					"is_ingame": true}],
			"shell_load_properties": [
				{
					"sequence_index": 0,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 1,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 2,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 3,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},]
		},
		{
			"round_index": 2,
			"starting_health": -1,
			"item_properties": [
				{
					"item_id": 1, #handsaw
					"max_per_player": 2,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 2, #magnifying glass
					"max_per_player": 2,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 3, #jammer
					"max_per_player": 1,
					"max_on_table": 1,
					"is_ingame": true}, 
				{
					"item_id": 4, #cigarettes
					"max_per_player": 1,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 5, #beer
					"max_per_player": 8,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 6, #burner phone
					"max_per_player": 8,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 8, #adrenaline
					"max_per_player": 4,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 9, #inverter
					"max_per_player": 4,
					"max_on_table": 32,
					"is_ingame": true}, 
				{
					"item_id": 10, #remote
					"max_per_player": 1,
					"max_on_table": 2,
					"is_ingame": true}],
			"shell_load_properties": [
				{
					"sequence_index": 0,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 1,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 2,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},
				{
					"sequence_index": 3,
					"number_of_blanks": -1,
					"number_of_lives": -1,
					"number_of_items": -1,},]
		}
		]
}

func _ready():
	add_child(preload("res://scripts/fish_bridge.gd").new())
	if using_steam: currentVersion = currentVersion_nr + versuffix_steam
	else: currentVersion = currentVersion_nr + versuffix_itch
	debug_round_index_to_end_game_at = 2
	original_volume_linear_interaction = db_to_linear(AudioServer.get_bus_volume_db(3))
	original_volume_linear_music = db_to_linear(AudioServer.get_bus_volume_db(1))
	version_to_check = currentVersion_nr + "." + str(currentVersion_hotfix)
	print("running full version name: ", version_to_check)
	if GlobalVariables.mp_debugging:
		TranslationServer.set_locale("EN")
		active_match_customization_dictionary = debug_match_customization

func _unhandled_input(event):
	if mp_debugging or mp_debug_keys_enabled:
		if event.is_action_pressed("debug_q"):
			SwapLanguage(false)
		if event.is_action_pressed("debug_e"):
			SwapLanguage(true)
		if event.is_action_pressed("-"):
			Engine.time_scale = .05
		if event.is_action_pressed(","):
			Engine.time_scale = 1
		if event.is_action_pressed("."):
			Engine.time_scale = 10
		if event.is_action_pressed("end"):
			Engine.time_scale = 0

var language_array = ["EN", "EE", "RU", "ES LATAM", "ES", "FR", "IT", "JA", "KO", "PL", "PT", "DE", "TR", "UA", "ZHS", "ZHT"]
var index = 0
func SwapLanguage(dir : bool):
	if dir:
		if index == language_array.size() - 1:
			index = 0
		else:
			index += 1
	else:
		if index == 0:
			index = language_array.size() - 1
		else:
			index -= 1
	TranslationServer.set_locale(language_array[index])
	print("setting locale to: ", language_array[index])

# ═══════ fish 本地联机传输（autoload 里，跨场景持久） ═══════

const FISH_HOST_ID: int = 1000
const FISH_LOBBY_ID: int = 9000
var fish_local_mp: bool = false
var fish_local_ip: String = "127.0.0.1"
var fish_local_port: int = 7788
var fish_net_mode: bool = false
var fish_net_is_host: bool = false
var fish_net_server: TCPServer = null
var fish_net_peers: Dictionary = {}
var fish_net_buffers: Dictionary = {}
var fish_net_names: Dictionary = {}
var fish_net_my_id: int = 1000
var fish_net_next_id: int = 1001
var fish_net_said_hello: bool = false
var fish_net_pm = null


func fish_net_register(pm) -> void:
	fish_net_pm = pm
	print("[fish-mp] packet manager registered, net_mode=", fish_net_mode)
	if fish_net_mode:
		fish_net_apply_ids()


func fish_net_apply_ids() -> void:
	GlobalSteam.STEAM_ID = FISH_HOST_ID if fish_net_is_host else fish_net_my_id
	GlobalSteam.HOST_ID = FISH_HOST_ID
	GlobalSteam.LOBBY_ID = FISH_LOBBY_ID
	GlobalSteam.ONLINE = true
	if fish_net_is_host:
		GlobalSteam.STEAM_NAME = "HOST"
	elif GlobalSteam.STEAM_NAME == "":
		GlobalSteam.STEAM_NAME = "FISH"


func fish_net_host(port: int) -> void:
	fish_net_mode = true
	fish_net_is_host = true
	fish_net_said_hello = true
	fish_net_my_id = FISH_HOST_ID
	fish_net_server = TCPServer.new()
	var ok: bool = fish_net_server.listen(port, "0.0.0.0")
	print("[fish-mp] host listen ", port, " = ", ok)
	GlobalSteam.LOBBY_MEMBERS = [{"steam_id": FISH_HOST_ID, "steam_name": "HOST"}]
	fish_net_apply_ids()


func fish_net_join(ip: String, port: int) -> void:
	fish_net_mode = true
	fish_net_is_host = false
	fish_net_said_hello = false
	var peer := StreamPeerTCP.new()
	var err: int = peer.connect_to_host(ip, port)
	fish_net_peers[FISH_HOST_ID] = peer
	fish_net_buffers[FISH_HOST_ID] = PackedByteArray()
	fish_net_names[FISH_HOST_ID] = "HOST"
	print("[fish-mp] join ", ip, ":", port, " err=", err)
	fish_net_apply_ids()


func fish_net_frame(data: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	var n: int = data.size()
	out.append((n >> 24) & 0xFF)
	out.append((n >> 16) & 0xFF)
	out.append((n >> 8) & 0xFF)
	out.append(n & 0xFF)
	out.append_array(data)
	return out


func fish_net_send_ctrl(peer: StreamPeerTCP, d: Dictionary) -> void:
	var body := PackedByteArray()
	body.append(74)
	body.append_array(JSON.stringify(d).to_utf8_buffer())
	peer.put_data(fish_net_frame(body))


func fish_net_send_game(target: int, packet_data: Dictionary) -> void:
	var compressed: PackedByteArray = var_to_bytes(packet_data).compress(FileAccess.COMPRESSION_GZIP)
	var body := PackedByteArray()
	body.append(71)
	body.append_array(compressed)
	var frame := fish_net_frame(body)
	if fish_net_is_host:
		if target == 0:
			for pid in fish_net_peers.keys():
				var p = fish_net_peers[pid]
				if p != null:
					p.put_data(frame)
		else:
			if fish_net_peers.has(target) and fish_net_peers[target] != null:
				fish_net_peers[target].put_data(frame)
	else:
		var hp = fish_net_peers.get(FISH_HOST_ID)
		if hp != null:
			hp.put_data(frame)


func fish_net_members() -> Array:
	var arr: Array = [{"steam_id": FISH_HOST_ID, "steam_name": "HOST"}]
	if fish_net_is_host:
		for pid in fish_net_peers.keys():
			arr.append({"steam_id": pid, "steam_name": String(fish_net_names.get(pid, "PLAYER"))})
	else:
		arr.append({"steam_id": fish_net_my_id, "steam_name": String(GlobalSteam.STEAM_NAME)})
	return arr


func fish_net_poll() -> void:
	if not fish_net_mode:
		return
	# SYNC_OFF_TEST 先不广播（排查闪退）
	if fish_net_server != null and fish_net_server.is_connection_available():
		var peer := fish_net_server.take_connection()
		var cid: int = fish_net_next_id
		fish_net_next_id += 1
		fish_net_peers[cid] = peer
		fish_net_buffers[cid] = PackedByteArray()
		fish_net_names[cid] = "PLAYER" + str(cid)
		print("[fish-mp] accepted client id=", cid)
	for pid in fish_net_peers.keys():
		fish_net_poll_peer(pid)
	if (not fish_net_is_host) and (not fish_net_said_hello):
		var hp = fish_net_peers.get(FISH_HOST_ID)
		if hp != null and hp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			fish_net_said_hello = true
			fish_net_send_ctrl(hp, {"hello": 1})
			print("[fish-mp] sent hello")


func fish_net_poll_peer(pid: int) -> void:
	var peer = fish_net_peers.get(pid)
	if peer == null:
		return
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var avail: int = peer.get_available_bytes()
	if avail > 0:
		var chunk = peer.get_data(avail)
		if chunk.size() >= 2 and chunk[0] == OK:
			var buf: PackedByteArray = fish_net_buffers.get(pid, PackedByteArray())
			buf.append_array(chunk[1])
			fish_net_buffers[pid] = buf
	var buf2: PackedByteArray = fish_net_buffers.get(pid, PackedByteArray())
	while buf2.size() >= 4:
		var n: int = (buf2[0] << 24) | (buf2[1] << 16) | (buf2[2] << 8) | buf2[3]
		if buf2.size() < 4 + n:
			break
		var body: PackedByteArray = buf2.slice(4, 4 + n)
		buf2 = buf2.slice(4 + n)
		fish_net_buffers[pid] = buf2
		if body.size() >= 2:
			var kind: int = body[0]
			var payload: PackedByteArray = body.slice(1)
			if kind == 75:
				var sd3 = JSON.parse_string(payload.get_string_from_utf8())
				if typeof(sd3) == TYPE_DICTIONARY:
					fish_sync = sd3
			elif kind == 74:
				var d = JSON.parse_string(payload.get_string_from_utf8())
				if typeof(d) == TYPE_DICTIONARY:
					fish_net_handle_ctrl(pid, d)
			elif kind == 71:
				if fish_net_pm != null:
					fish_net_pm._fish_deliver(pid, payload)


func fish_net_broadcast_ctrl(d: Dictionary) -> void:
	if not fish_net_mode or not fish_net_is_host:
		return
	for pid in fish_net_peers.keys():
		var peer = fish_net_peers.get(pid)
		if peer != null and peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			fish_net_send_ctrl(peer, d)


func fish_net_apply_steal_clean(clean: Dictionary) -> void:
	if not fish_net_mode:
		return
	if not clean.has("socket") or not clean.has("grid") or not clean.has("item_id"):
		return
	var socket_number: int = int(clean.get("socket", -1))
	var grid_index: int = int(clean.get("grid", -1))
	var expected_item_id: int = int(clean.get("item_id", -1))
	if socket_number < 0 or grid_index < 0 or expected_item_id < 0 or fish_net_pm == null:
		return
	var game_state = fish_net_pm.get("game_state")
	var instance_handler = fish_net_pm.get("instance_handler")
	if game_state == null or not is_instance_valid(game_state) or instance_handler == null or not is_instance_valid(instance_handler):
		return
	var inventories = game_state.get("MAIN_inventory_by_socket")
	if not (inventories is Array) or socket_number >= inventories.size():
		return
	var inventory = inventories[socket_number]
	if not (inventory is Array) or grid_index >= inventory.size():
		return
	var entry = inventory[grid_index]
	if entry is Dictionary and not entry.is_empty():
		if int(entry.get("item_id", -1)) != expected_item_id:
			print("[fish-mp] steal cleanup skipped: global slot changed socket=", socket_number, " grid=", grid_index)
			return
		game_state.call("Global_RemoveItemFromInventory", socket_number, grid_index)
	var properties = instance_handler.get("instance_property_array")
	if not (properties is Array):
		return
	var cleared_property: bool = false
	for user_property in properties:
		if user_property == null or not is_instance_valid(user_property) or int(user_property.get("socket_number")) != socket_number:
			continue
		var user_inventory = user_property.get("user_inventory")
		if user_inventory is Array and grid_index < user_inventory.size():
			var user_entry = user_inventory[grid_index]
			if user_entry is Dictionary and not user_entry.is_empty():
				if int(user_entry.get("item_id", -1)) != expected_item_id:
					continue
				user_inventory[grid_index] = {}
		var instance_array = user_property.get("user_inventory_instance_array")
		if instance_array is Array and grid_index < instance_array.size():
			# 被偷走的道具 3D 节点残留会留在桌面上：藏起来并挪出桌面，免得下一回合新道具刷在同一格"重叠"
			var orphan_node = instance_array[grid_index]
			instance_array[grid_index] = null
			if orphan_node != null and is_instance_valid(orphan_node) and orphan_node is Node3D:
				orphan_node.visible = false
				orphan_node.global_position = Vector3(orphan_node.global_position.x, -50.0, orphan_node.global_position.z)
				print("[fish] steal_clean: hid orphan item node at grid ", grid_index)
		cleared_property = true
		break
	print("[fish-mp] steal cleanup socket=", socket_number, " grid=", grid_index, " item=", expected_item_id, " property=", cleared_property)


func fish_net_handle_ctrl(pid: int, d: Dictionary) -> void:
	if d.has("steal_clean"):
		# Host-authored cleanup only; ignore a client-originated request on host.
		if not fish_net_is_host and typeof(d["steal_clean"]) == TYPE_DICTIONARY:
			fish_net_apply_steal_clean(d["steal_clean"])
		return
	if d.has("hello"):
		var members: Array = fish_net_members()
		fish_net_send_ctrl(fish_net_peers[pid], {"welcome": 1, "your_id": pid,
			"host_id": FISH_HOST_ID, "lobby_id": FISH_LOBBY_ID, "members": members})
		for other in fish_net_peers.keys():
			if other != pid and fish_net_peers[other] != null:
				fish_net_send_ctrl(fish_net_peers[other], {"members": members})
		GlobalSteam.LOBBY_MEMBERS = members.duplicate()
		if fish_net_pm != null and fish_net_pm.lobby != null:
			fish_net_pm.lobby.get_lobby_members()
	elif d.has("welcome"):
		fish_net_my_id = int(d["your_id"])
		GlobalSteam.STEAM_ID = fish_net_my_id
		GlobalSteam.STEAM_NAME = "FISH"
		GlobalSteam.HOST_ID = int(d["host_id"])
		GlobalSteam.LOBBY_ID = int(d["lobby_id"])
		GlobalSteam.ONLINE = true
		GlobalSteam.LOBBY_MEMBERS = d["members"]
		print("[fish-mp] joined as ", fish_net_my_id, " members=", GlobalSteam.LOBBY_MEMBERS)
		if fish_net_pm != null and fish_net_pm.lobby != null:
			fish_net_pm.lobby.get_lobby_members()
			fish_net_pm.lobby.make_p2p_handshake()
			fish_net_pm.lobby.check_version()
	elif d.has("members"):
		GlobalSteam.LOBBY_MEMBERS = d["members"]
		GlobalSteam.HOST_ID = FISH_HOST_ID
		if fish_net_pm != null and fish_net_pm.lobby != null:
			fish_net_pm.lobby.get_lobby_members()


var fish_sync: Dictionary = {}
var fish_sync_timer: float = 0.0


func fish_net_broadcast_sync(delta: float) -> void:
	if (not fish_net_mode) or (not fish_net_is_host):
		return
	fish_sync_timer += delta
	if fish_sync_timer < 1.0:
		return
	fish_sync_timer = 0.0
	if fish_net_pm == null:
		return
	var gs = fish_net_pm.game_state
	if gs == null:
		return
	var payload: Dictionary = {"sync": 1}
	var sd = gs.get("MAIN_active_sequence_dict")
	if sd != null and sd.has("sequence_in_shotgun"):
		var seq: Array = sd["sequence_in_shotgun"]
		var live: int = 0
		var blank: int = 0
		for sh in seq:
			if sh == "live":
				live += 1
			elif sh == "blank":
				blank += 1
		payload["shells"] = {"live": live, "blank": blank, "total": seq.size()}
	payload["shooter_shell"] = String(gs.get("MAIN_shooter_shell"))
	payload["first_turn_socket"] = int(gs.get("MAIN_active_first_turn_socket"))
	payload["round_index"] = int(gs.get("MAIN_active_round_index"))
	var ih = fish_net_pm.instance_handler
	if ih != null:
		var arr: Array = []
		for p in ih.get("instance_property_array"):
			if p == null:
				continue
			arr.append({"socket": int(p.get("socket_number")), "user_id": str(p.get("user_id")),
				"hp": int(p.get("health_current")), "has_turn": bool(p.get("has_turn"))})
		payload["players"] = arr
	var body := PackedByteArray()
	body.append(75)
	body.append_array(JSON.stringify(payload).to_utf8_buffer())
	var frame: PackedByteArray = fish_net_frame(body)
	for pid in fish_net_peers.keys():
		if fish_net_peers[pid] != null:
			fish_net_peers[pid].put_data(frame)
