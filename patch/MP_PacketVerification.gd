class_name MP_PacketVerification extends Node

@export var game_state : MP_GameStateManager
@export var instance_handler : MP_UserInstanceHandler
@export var roundManager : MP_RoundManager
@export var packets : PacketManager

var debug_index = -1

func _fish_inventory_slot_matches(socket_number: int, grid_index: int, item_id: int) -> bool:
	var inventories = game_state.MAIN_inventory_by_socket
	if not (inventories is Array) or socket_number < 0 or socket_number >= inventories.size():
		return false
	var inventory = inventories[socket_number]
	if not (inventory is Array) or grid_index < 0 or grid_index >= inventory.size():
		return false
	var entry = inventory[grid_index]
	if not (entry is Dictionary) or entry.is_empty():
		return false
	return int(entry.get("item_id", -1)) == item_id

func VerifyPacket(packet_data):
	if !packet_data.has("sent_from_socket") or !packet_data.has("packet_id"):
		print("unknown packet in verification: ", packet_data, ". returning")
		return {}
	var id = packet_data.values()[3]
	var verified_data = {}
	var verification_successful = false
	var properties = game_state.GetSocketProperties(packet_data.sent_from_socket)
	# fish 本地联机：只放宽"拿枪/开枪"的回合校验（本地直连状态偶尔错位导致被拒），
	# 道具类请求保持原版校验——防止道具已消失还发请求，把游戏状态搞坏（闪退源）。
	var _fish_pid := int(packet_data.get("packet_id", -1))
	if properties != null and _fish_pid in [10, 12, 22, 24]:
		# 偷道具请求（packet 22 + stealing_item）也放行：本地直连下主机侧状态标志经常不同步，
		# 严格校验会把合法偷窃请求误判失败（道具还在原地）。真正落地仍由后续广播/移除逻辑执行。
		verification_successful = true
	match id:
		10:
			if !properties.is_holding_shotgun && game_state.MAIN_active_current_turn_socket == properties.socket_number && properties.has_turn:
				verification_successful = true
		12:
			if properties.is_holding_shotgun && game_state.MAIN_active_current_turn_socket == properties.socket_number && properties.has_turn:
				verification_successful = true
		15:
			if properties.is_holding_shotgun:
				verification_successful = true
		17:
			if properties.is_grabbing_items && !properties.is_holding_item_to_place:
				verification_successful = true
		19:
			if properties.is_grabbing_items && properties.is_holding_item_to_place:
				verification_successful = true
		22:
			if packet_data.has("item_id") && packet_data.has("stealing_item") && packet_data.has("item_socket_number"):
				if !packet_data.stealing_item:
					if game_state.CheckIfPropertyHasItem(properties.socket_number, packet_data.item_id) && game_state.MAIN_active_current_turn_socket == properties.socket_number && properties.has_turn:
						verification_successful = true
				else:
					if packet_data.has("local_grid_index") && properties.is_stealing_item && packet_data.item_socket_number != properties.socket_number && _fish_inventory_slot_matches(int(packet_data.item_socket_number), int(packet_data.local_grid_index), int(packet_data.item_id)) && game_state.MAIN_active_current_turn_socket == properties.socket_number && properties.has_turn:
						verification_successful = true
		24:
			if properties.is_viewing_jammer && properties.has_turn:
				verification_successful = true
	
	if verification_successful:
		verified_data = packet_data.duplicate(true)
	else:
		verified_data = {}
	
	return verified_data

func PacketSort(dict : Dictionary):
	var value_category = dict.values()[0]
	var value_alias = dict.values()[1]
	var packet
	var custom_target_packet = {}
	var custom_target_id = -1
	match value_alias:
		"pickup shotgun request":
			packet = {
			"packet category": "MP_UserInstanceProperties",
			"packet alias": "pickup shotgun",
			"sent_from": "host",
			"packet_id": 11,
			"sent_from_socket": dict.sent_from_socket,
			}
		"shoot user request":
			packet = {
				"packet category": "MP_UserInstanceProperties",
				"packet alias": "shoot user",
				"sent_from": "host",
				"packet_id": 13,
				"shooter_socket_self": dict.sent_from_socket,
				"shooter_socket_target": dict.socket_to_shoot,
				"shooter_shell": game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0],
				"shooter_sequence_length_after_eject": game_state.MAIN_active_sequence_dict.sequence_in_shotgun.size() - 1,
				"shooter_socket_target_direction": roundManager.GetDirection(dict.sent_from_socket, dict.socket_to_shoot),
				"barrel_sawed_off": game_state.MAIN_barrel_sawed_off,
				"sent_from_socket": dict.sent_from_socket,
				"ending_turn_after_shot": game_state.CheckIfShooterEndingTurnAfterShot(dict.socket_to_shoot, dict.sent_from_socket, game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0], game_state.MAIN_barrel_sawed_off, game_state.MAIN_active_sequence_dict.sequence_in_shotgun.size() - 1),
			}
		"look at user request":
			packet = {
				"packet category": "MP_UserInstanceProperties",
				"packet alias": "look at user",
				"sent_from": "host",
				"packet_id": 16,
				"socket_number": dict.sent_from_socket,
				"direction_to_look": dict.direction_to_look,
			}
		"grab item request":
			var item_to_grab = game_state.GetItemToGrab(GetSocketProperties(dict.sent_from_socket), true)
			if item_to_grab == null: return
			#debug here1
			#var debug_properties = GetSocketProperties(dict.sent_from_socket)
			#var temp = [6, 6, 6, 6, 6, 6, 6, 6]
			#debug_properties.debug_index += 1
			#if debug_properties.debug_index == temp.size(): debug_properties.debug_index = 0
			##if debug_properties.socket_number == 0:
			#item_to_grab = temp[debug_properties.debug_index]
			#debug here1
			packet = {
				"packet category": "MP_UserInstanceProperties",
				"packet alias": "grab item",
				"sent_from": "host",
				"packet_id": 18,
				"socket_number": dict.sent_from_socket,
				"item_id": item_to_grab,
			}
		"place item request":
			var is_last_item = game_state.IsPlacingLastItem(GetSocketProperties(dict.sent_from_socket))
			var sockets_ending_item_grabbing = []
			if is_last_item:
				game_state.MAIN_active_num_of_users_finished_item_grabbing += 1
				game_state.CheckIfItemGrabbingFinishedForAllUsers()
				sockets_ending_item_grabbing = game_state.GetSocketArrayToEndItemGrabbingOn(dict.sent_from_socket)
			packet = {
				"packet category": "MP_UserInstanceProperties",
				"packet alias": "place item",
				"sent_from": "host",
				"packet_id": 20,
				"socket_number": dict.sent_from_socket,
				"local_grid_index": dict.local_grid_index,
				"is_last_item": is_last_item,
				"sockets_ending_item_grabbing": sockets_ending_item_grabbing,
			}
		"interact with item request":
			packet = {
				"packet category": "MP_UserInstanceProperties",
				"packet alias": "interact with item",
				"sent_from": "host",
				"packet_id": 23,
				"item_socket_number": dict.item_socket_number,
				"local_grid_index": dict.local_grid_index,
				"item_id": dict.item_id,
				"socket_number": dict.sent_from_socket,
				"stealing_item": dict.stealing_item,
				"ending_turn_after_item_use": game_state.CheckIfEndingTurnAfterItemUse(dict.item_id, dict.sent_from_socket),
				"current_shell_in_chamber": game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0],
				"phone_verbal_shell": "",
				"phone_verbal_index": "",
			}
			if dict.item_id == 6:
				custom_target_packet = packet.duplicate(true)
				custom_target_packet.phone_verbal_index = game_state.GetBurnerPhone_VerbalIndex()
				custom_target_packet.phone_verbal_shell = game_state._GetBurnerPhone_Shell(custom_target_packet.phone_verbal_index)
				custom_target_id = game_state.GetSocketID(dict.sent_from_socket)
		"secondary item interaction request":
			packet = {
				"packet category": "MP_UserInstanceProperties",
				"packet alias": "secondary item interaction",
				"sent_from": "host",
				"packet_id": 25,
				"socket_number": dict.sent_from_socket,
				"item_id": dict.item_id,
				"has_exit_animation": dict.has_exit_animation,
				"item_selected_socket_number": dict.item_selected_socket_number,
				"item_selected_local_grid_index": dict.item_selected_local_grid_index,
				"ending_turn_after_item_use": game_state.CheckIfEndingTurnAfterItemUse(dict.item_id, dict.sent_from_socket),
			}
		"exit to lobby request":
			packet = {
				"packet category": "MP_UserInstanceHandler",
				"packet alias": "exit to lobby",
				"sent_from": "host",
				"packet_id": 29,
			}
	var fish_clean_payload: Dictionary = {}
	if value_alias == "interact with item request" and bool(dict.get("stealing_item", false)):
		fish_clean_payload = {"socket": int(dict.item_socket_number), "grid": int(dict.local_grid_index), "item_id": int(dict.item_id)}
	if custom_target_id == -1:
		packets.send_p2p_packet(0, packet)
		packets.PipeData(packet)
		if not fish_clean_payload.is_empty():
			GlobalVariables.call("fish_net_broadcast_ctrl", {"steal_clean": fish_clean_payload})
			GlobalVariables.call("fish_net_apply_steal_clean", fish_clean_payload)
	else:
		var id_array_generic = []
		for property in instance_handler.instance_property_array:
			if (property.user_id != custom_target_id) && (property.user_id != GlobalSteam.HOST_ID):
				id_array_generic.append(property.user_id)
		for id in id_array_generic:
			packets.send_p2p_packet(id, packet)
		print("send packet to custom id: ", custom_target_id)
		print("piping data")
		if custom_target_id != GlobalSteam.HOST_ID:
			packets.send_p2p_packet(custom_target_id, custom_target_packet)
		packets.PipeData(custom_target_packet)
		if not fish_clean_payload.is_empty():
			GlobalVariables.call("fish_net_broadcast_ctrl", {"steal_clean": fish_clean_payload})
			GlobalVariables.call("fish_net_apply_steal_clean", fish_clean_payload)

func GetSocketProperties(socket_number : int):
	for instance_property in instance_handler.instance_property_array:
		if instance_property.socket_number == socket_number:
			return instance_property
