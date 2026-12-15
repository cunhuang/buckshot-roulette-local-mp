class_name MP_ItemInteraction extends Node

@export var properties : MP_UserInstanceProperties
@export var pos_pickup_item : Node3D
@export var hands : MP_HandManager

@export var animator_items_firstperson : AnimationPlayer
@export var animator_items_thirdperson : AnimationPlayer
@export var shotgun : MP_ShotgunInteraction
@export var shell_branch_inspection : MP_ShellBranch
@export var jammer : MP_Jammer

var active_item_parent : Node3D
var active_pickup_indicator : MP_PickupIndicator
var active_interaction_branch : MP_InteractionBranch
var active_separate_lerp : MP_SeparateLerp
var active_id : int
var active_item_has_secondary_interaction : bool

var debug_index = -1
func _unhandled_input(event):
	if GlobalVariables.mp_debugging:
		if event.is_action_pressed("8") && properties.socket_number == properties.intermediary.game_state.MAIN_active_current_turn_socket:
			debug_index += 1
			InteractWithItemRequest(properties.user_inventory_instance_array[debug_index])
		if event.is_action_pressed("2"):
			if properties.socket_number == 1:
				var packet = {
				"packet category": "MP_PacketVerification",
				"packet alias": "interact with item request",
				"sent_from": "client",
				"packet_id": 22,
				"item_socket_number": 2,
				"local_grid_index": 0,
				"item_id": 2,
				"stealing_item": true,
				"sent_from_socket": 1,
				}
				properties.intermediary.packets.PipeData(packet)

func _fish_item_node_matches(candidate, expected_item_id: int) -> bool:
	if candidate == null or not (candidate is Node3D) or not is_instance_valid(candidate) or candidate.is_queued_for_deletion():
		return false
	if candidate.get_child_count() < 3:
		return false
	var branch = candidate.get_child(1)
	if branch == null or not is_instance_valid(branch):
		return false
	return int(branch.get("item_id")) == expected_item_id


func _fish_get_inventory_item(socket_number: int, grid_index: int, expected_item_id: int) -> Node3D:
	if grid_index < 0 or expected_item_id < 0:
		return null
	var game_state = properties.intermediary.get("game_state")
	if game_state != null and is_instance_valid(game_state):
		var inventory_by_socket = game_state.get("MAIN_inventory_by_socket")
		var socket_inventory = null
		if inventory_by_socket is Array:
			if socket_number >= 0 and socket_number < inventory_by_socket.size():
				socket_inventory = inventory_by_socket[socket_number]
		elif inventory_by_socket is Dictionary and inventory_by_socket.has(socket_number):
			socket_inventory = inventory_by_socket[socket_number]
		if socket_inventory is Array and grid_index < socket_inventory.size():
			var global_entry = socket_inventory[grid_index]
			if global_entry is Dictionary and int(global_entry.get("item_id", -1)) == expected_item_id:
				var global_node = global_entry.get("item_instance")
				if _fish_item_node_matches(global_node, expected_item_id):
					return global_node
	var intermediary = properties.get("intermediary")
	if intermediary != null and is_instance_valid(intermediary):
		var instance_handler = intermediary.get("instance_handler")
		if instance_handler != null and is_instance_valid(instance_handler):
			var instance_properties = instance_handler.get("instance_property_array")
			if instance_properties is Array:
				for target_property in instance_properties:
					if target_property == null or not is_instance_valid(target_property) or int(target_property.get("socket_number")) != socket_number:
						continue
					var target_inventory = target_property.get("user_inventory")
					if target_inventory is Array and grid_index < target_inventory.size():
						var target_entry = target_inventory[grid_index]
						if target_entry is Dictionary and not target_entry.is_empty() and int(target_entry.get("item_id", -1)) != expected_item_id:
							return null
					var target_instances = target_property.get("user_inventory_instance_array")
					if target_instances is Array and grid_index < target_instances.size():
						var target_node = target_instances[grid_index]
						if _fish_item_node_matches(target_node, expected_item_id):
							return target_node
	# This final fallback is valid only when using the current player's own item.
	if socket_number == int(properties.get("socket_number")):
		var own_instances = properties.get("user_inventory_instance_array")
		if own_instances is Array and grid_index < own_instances.size():
			var own_node = own_instances[grid_index]
			if _fish_item_node_matches(own_node, expected_item_id):
				return own_node
	return null

func InteractWithItemRequest(item_object_parent : Node3D, stealing_item : bool = false):
	properties.permissions.SetMainPermission(false)
	GetItemVariables(item_object_parent)
	var packet = {
	"packet category": "MP_PacketVerification",
	"packet alias": "interact with item request",
	"sent_from": "client",
	"packet_id": 22,
	"item_socket_number": active_interaction_branch.socket_number,
	"local_grid_index": active_interaction_branch.local_grid_index,
	"item_id": active_id,
	"stealing_item": stealing_item,
	"sent_from_socket": properties.socket_number,
	}
	properties.intermediary.packets.send_p2p_packet_directly_to_host(GlobalSteam.STEAM_ID, packet)
	if GlobalVariables.mp_debugging: properties.intermediary.packets.PipeData(packet)

func RevertJammer():
	jammer.speaker_fp_jammer_bootup_idle.stop()
	jammer.speaker_tp_jammer_bootup_idle.stop()
	animator_items_firstperson.play("RESET")
	animator_items_thirdperson.play("RESET")

func InteractWIthItemRequest_Secondary(secondary_interaction_dictionary : Dictionary):
	var item_id = secondary_interaction_dictionary.values()[0]
	var packet = {
	"packet category": "MP_PacketVerification",
	"packet alias": "secondary item interaction request",
	"sent_from": "client",
	"packet_id": 24,
	"sent_from_socket": properties.socket_number,
	"item_id": secondary_interaction_dictionary.item_id,
	"has_exit_animation": false,
	"item_selected_socket_number": 0,
	"item_selected_local_grid_index": 0,
	}
	match item_id:
		3:	#jammer
			packet.item_selected_socket_number = secondary_interaction_dictionary.item_selected_socket_number
			packet.has_exit_animation = true
		8:	#adrenaline
			packet.item_selected_local_grid_index = secondary_interaction_dictionary.item_selected_local_grid_index
			packet.has_exit_animation = false
	properties.intermediary.packets.send_p2p_packet_directly_to_host(GlobalSteam.STEAM_ID, packet)
	if GlobalVariables.mp_debugging: properties.intermediary.packets.PipeData(packet)

func ReceivePacket_InteractWithItem(packet : Dictionary):
	if packet.socket_number == properties.socket_number:
		properties.has_turn = false
		if packet.item_id == 8 or packet.item_id == 3:
			properties.has_turn = true
		properties.intermediary.game_state.MAIN_phone_verbal_shell = packet.phone_verbal_shell
		properties.intermediary.game_state.MAIN_phone_verbal_index = packet.phone_verbal_index
		properties.intermediary.game_state.MAIN_shell_to_eject = packet.current_shell_in_chamber
		properties.is_interacting_with_item = true
		if packet.stealing_item:
			properties.intermediary.game_state.StopTimeoutForSocket("adrenaline", properties.socket_number)
		if properties.is_active: 
			InteractWithItem_FirstPerson(packet)
		else:
			InteractWithItem_ThirdPerson(packet)

func ReceivePacket_InteractWithItem_Secondary(packet : Dictionary):
	if packet.socket_number == properties.socket_number:
		properties.has_turn = false
		if packet.item_id == 3:
			properties.intermediary.game_state.StopTimeoutForSocket("jammer", properties.socket_number)
		if properties.is_active: 
			InteractWithItem_FirstPerson_Secondary(packet)
		else:
			InteractWithItem_ThirdPerson_Secondary(packet)

func InteractWithItem_FirstPerson(packet : Dictionary):
	properties.permissions.SetMainPermission(false)
	if packet.stealing_item:
		properties.SetAdrenalineControllerPrompts(false)
		properties.permissions.SetItemPermissions(false, true)
		properties.is_stealing_item = false
		properties.is_on_secondary_interaction = false
	var local_grid_index = packet.local_grid_index
	var item_object : Node3D
	#for user_property in properties.intermediary.instance_handler.instance_property_array:
	#	if user_property.socket_number == packet.item_socket_number:
	#		item_object = user_property.user_inventory_instance_array[local_grid_index]
	#		break
	item_object = _fish_get_inventory_item(int(packet.item_socket_number), int(local_grid_index), int(packet.item_id))
	if item_object == null:
		print("[fish-mp] target item node missing or mismatched; aborting interaction")
		properties.is_interacting_with_item = false
		if packet.stealing_item:
			properties.is_stealing_item = false
			properties.is_on_secondary_interaction = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		return
	RemoveItemFromInventory(local_grid_index, packet.item_socket_number)
	GetItemVariables(item_object)
	ChangeGameStateWithItem(active_id, packet)
	if !packet.stealing_item:
		animator_items_firstperson.play("RESET")
	else:
		properties.intermediary.filter.PanLowPass_In()
		PanCameraBack()
	await(PickupItem(active_item_parent))
	match active_id:
		1:	#hand saw
			shotgun.SetShotgunVisible_Global(false)
			shotgun.SetShotgunVisible_Local(true)
		2:	#magnifying glass
			shotgun.SetShotgunVisible_Global(false)
			shotgun.SetShotgunVisible_Local(true)
		3:	#jammer
			properties.cam.moving = false
		4:	#cigarettes
			pass
		5:	#beer	
			shotgun.SetShotgunVisible_Global(false)
			shotgun.SetShotgunVisible_Local(true)
		6:	#burner phone
			pass
		9:	#inverter
			pass
	
	var active_stream : AudioStream
	for res in properties.intermediary.game_state.MAIN_item_resource_array:
		if res.id == active_id:
			active_stream = res.sound_initial_interaction_fp
	if active_stream != null:
		properties.item_manager.speaker_fp_initial_interaction.stream = active_stream
		properties.item_manager.speaker_fp_initial_interaction.play()
	
	var animation_name = "use item id " + str(active_id) + " first person"
	animator_items_firstperson.play(animation_name)
	if active_item_has_secondary_interaction: return
	var _anim_fp = animator_items_firstperson.get_animation(animation_name)
	var _dur_fp: float = 0.6
	if _anim_fp != null:
		_dur_fp = _anim_fp.length
	await get_tree().create_timer(_dur_fp, false).timeout
	match active_id:
		1:	#hand saw
			shotgun.SetShotgunVisible_Global(true)
			shotgun.SetShotgunVisible_Local(false)
		2:	#magnifying glass
			shotgun.SetShotgunVisible_Global(true)
			shotgun.SetShotgunVisible_Local(false)
		5:	#beer
			shotgun.SetShotgunVisible_Global(true)
			shotgun.SetShotgunVisible_Local(false)
	await get_tree().create_timer(.2, false).timeout
	EndItemInteraction(packet)

func InteractWithItem_ThirdPerson(packet : Dictionary):
	var local_grid_index = packet.local_grid_index
	var item_object : Node3D #= properties.user_inventory_instance_array[local_grid_index]
	#for user_property in properties.intermediary.instance_handler.instance_property_array:
	#	if user_property.socket_number == packet.item_socket_number:
	#		item_object = user_property.user_inventory_instance_array[local_grid_index]
	#		break
	item_object = _fish_get_inventory_item(int(packet.item_socket_number), int(local_grid_index), int(packet.item_id))
	if item_object == null:
		print("[fish-mp] target item node missing or mismatched; aborting interaction")
		properties.is_interacting_with_item = false
		if packet.stealing_item:
			properties.is_stealing_item = false
			properties.is_on_secondary_interaction = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		return
	if packet.stealing_item:
		properties.is_stealing_item = false
		properties.is_on_secondary_interaction = false
	RemoveItemFromInventory(local_grid_index, packet.item_socket_number)
	GetItemVariables(item_object)
	ChangeGameStateWithItem(active_id, packet)
	animator_items_thirdperson.play("RESET")
	await(hands.Hand_PickupItem(local_grid_index, active_id, active_interaction_branch.which_hand_to_grab_with, item_object))
	match active_id:
		1:	#hand saw
			shotgun.SetShotgunVisible_Global(false)
			shotgun.SetShotgunVisible_Local(true)
		3:	#jammer
			jammer.speaker_tp_jammer_bootup_idle.play()
		5:	#beer
			shotgun.SetShotgunVisible_Global(false)
			shotgun.SetShotgunVisible_Local(true)
	
	var active_stream : AudioStream
	for res in properties.intermediary.game_state.MAIN_item_resource_array:
		if res.id == active_id:
			active_stream = res.sound_initial_interaction_tp
	if active_stream != null:
		properties.item_manager.speaker_tp_initial_interaction.stream = active_stream
		properties.item_manager.speaker_tp_initial_interaction.play()
	
	var animation_name = "use item id " + str(active_id) + " third person"
	animator_items_thirdperson.play(animation_name)
	if active_item_has_secondary_interaction && packet.item_id != 8:
		var _a3 = animator_items_thirdperson.get_animation(animation_name)
		await get_tree().create_timer(0.6 if _a3 == null else _a3.length, false).timeout
		var animation_name_idle = "use item id " + str(active_id) + " third person_secondary idle"
		animator_items_thirdperson.play(animation_name_idle)
		return
	var _a4 = animator_items_thirdperson.get_animation(animation_name)
	await get_tree().create_timer(0.6 if _a4 == null else _a4.length, false).timeout
	match active_id:
		1:	#hand saw
			shotgun.SetShotgunVisible_Global(true)
			shotgun.SetShotgunVisible_Local(false)
		5:	#beer
			shotgun.SetShotgunVisible_Global(true)
			shotgun.SetShotgunVisible_Local(false)
	await get_tree().create_timer(.2, false).timeout
	EndItemInteraction(packet)

func InteractWithItem_FirstPerson_Secondary(packet : Dictionary):
	if packet.has_exit_animation:
		var animation_name_exit = "use item id " + str(packet.item_id) + " first person_secondary exit"
		animator_items_firstperson.play(animation_name_exit)
	print("first person secondary packet item id: ", packet.item_id)
	match packet.item_id:
		3:	#jammer
			properties.is_viewing_jammer = false
			var previous_camerw_socket = properties.cam.activeSocket
			var property_to_jam : MP_UserInstanceProperties = properties.GetSocketProperties(packet.item_selected_socket_number)
			if property_to_jam != null:
				var direction = properties.GetDirection(properties.socket_number, packet.item_selected_socket_number)
				jammer.speaker_fp_jammer_bootup_idle.stop()
				properties.cam.BeginLerp("opponent " + direction)
				await get_tree().create_timer(.4, false).timeout
				property_to_jam.jammer_manager.Jammer_Enable()
				await get_tree().create_timer(.4, false).timeout
				if !packet.ending_turn_after_item_use:
					properties.cam.BeginLerp(previous_camerw_socket)
				properties.jammer_manager.looping = false
			EndItemInteraction(packet)
		8:	#adrenaline
			var item_parent_to_steal : Node3D = properties.intermediary.game_state.MAIN_inventory_by_socket[packet.item_selected_socket_number][packet.item_selected_local_grid_index].item_instance
			print("item to steal: ", item_parent_to_steal.get_child(1).itemName)

func InteractWithItem_ThirdPerson_Secondary(packet : Dictionary):
	if packet.has_exit_animation:
		var animation_name_exit = "use item id " + str(packet.item_id) + " third person_secondary exit"
		animator_items_thirdperson.play(animation_name_exit)
	match packet.item_id:
		3:	#jammer
			jammer.speaker_tp_jammer_bootup_idle.stop()
			properties.is_viewing_jammer = false
			var active_property : MP_UserInstanceProperties
			for property in properties.intermediary.instance_handler.instance_property_array:
				if property.is_active:
					active_property = property
					break
			var previous_camera_socket = active_property.cam.activeSocket
			var property_to_jam : MP_UserInstanceProperties = properties.GetSocketProperties(packet.item_selected_socket_number)
			if property_to_jam != null:
				var direction = properties.GetDirection(active_property.socket_number, packet.item_selected_socket_number)
				active_property.cam.BeginLerp("opponent " + direction)
				await get_tree().create_timer(.4, false).timeout
				property_to_jam.jammer_manager.Jammer_Enable()
				await get_tree().create_timer(.4, false).timeout
				if !packet.ending_turn_after_item_use:
					active_property.cam.BeginLerp(previous_camera_socket)
			EndItemInteraction(packet)

func EndItemInteraction(with_packet : Dictionary):
	print("end item interaction with packet: ", with_packet)
	var _fish_was_stealing = properties.is_stealing_item
	if with_packet.item_id == 3:
		properties.is_on_secondary_interaction = false
	properties.is_interacting_with_item = false
	# fish：只在"本地玩家自己"身上退出偷道具视图；远端玩家的副本必须保留 is_stealing_item
	# （主机的校验要看这个标志），否则客户端偷道具请求会被判失败
	if properties.is_active:
		# 连锁偷：偷到的如果是肾上腺素，游戏会再开一次偷道具视图（第二层），这里不能把它收掉
		var _fish_chain_steal: bool = int(with_packet.get("item_id", -1)) == 8 and bool(with_packet.get("stealing_item", false))
		if _fish_chain_steal:
			print("[fish] chain steal: keep second steal view open")
		else:
			properties.is_stealing_item = false
			properties.is_viewing_jammer = false
			properties.is_on_secondary_interaction = false
			properties.SetAdrenalineControllerPrompts(false)
			properties.permissions.SetItemPermissions(false)
		if _fish_was_stealing and not _fish_chain_steal:
			properties.cam.BeginLerp("home")
			properties.intermediary.filter.PanLowPass_Out()
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			properties.cursor.SetCursor(true, true)
	if with_packet.ending_turn_after_item_use:
		if GlobalSteam.STEAM_ID == GlobalSteam.HOST_ID:
			var shotgun_empty = properties.intermediary.game_state.MAIN_active_sequence_dict.sequence_in_shotgun.size() == 0
			var passing_turn_to_next_player = true
			properties.intermediary.roundManager.UserEndTurn_Packet(properties.socket_number, passing_turn_to_next_player, shotgun_empty, -1)
		if properties.is_active:
			properties.camera_look.looking_active = false
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			properties.cursor.SetCursor(true, true)
		return
	properties.has_turn = true
	properties.is_interacting_with_item = false
	properties.is_viewing_jammer = false
	properties.is_stealing_item = false
	properties.is_on_secondary_interaction = false
	if properties.is_active:
		properties.permissions.SetMainPermission(true)
		properties.SetTurnControllerPrompts(true)
		# fish 本地联机兜底：互动结束必须把鼠标还给玩家（遥控器等道具也一样）
		properties.camera_look.looking_active = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		properties.cursor.SetCursor(true, true)

func ReturnJammerAfterTimeout():
	# fish：手铐视图退出时彻底复位标志（超时返回这条路径原来不清，会一直残留 true）
	properties.is_viewing_jammer = false
	properties.is_on_secondary_interaction = false
	if properties.is_active:
		properties.is_interacting_with_item = false
		jammer.speaker_fp_jammer_bootup_idle.stop()
		properties.jammer_manager.looping = false
		animator_items_firstperson.play("use item id 3 first person_secondary exit")
	else:
		properties.is_interacting_with_item = false
		jammer.speaker_tp_jammer_bootup_idle.stop()
		properties.jammer_manager.looping = false
		animator_items_thirdperson.play("use item id 3 third person_secondary exit")

func ChangeGameStateWithItem(item_id : int, packet : Dictionary = {}):
	properties.stat_number_of_items_used += 1
	match active_id:
		2:	#magnifying glass
			#var shell_in_chamber = properties.intermediary.game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0]
			var shell_in_chamber = packet.current_shell_in_chamber
			shell_branch_inspection.SetState_Inspecting(shell_in_chamber)
		3:	#jammer
			properties.is_viewing_jammer = true
			properties.is_on_secondary_interaction = true
			properties.intermediary.game_state.BeginTimeoutForSocket("jammer", properties.intermediary.game_state.MAIN_timeout_duration_jammer, properties.socket_number)
			# fish 兜底：手铐的"选择目标界面"本来由动画方法轨调 BootupJammer 启动，
			# 本地联机/回合切换时偶尔不触发，就卡在"手铐悬浮但没有选择画面"。
			if properties.is_active and properties.jammer_manager != null:
				await get_tree().create_timer(0.8, false).timeout
				if properties.is_viewing_jammer and not properties.is_on_jammer_selection:
					print("[fish] jammer: bootup not started, force BootupJammer")
					properties.jammer_manager.BootupJammer()
		4:	#cigarettes
			properties.stat_number_of_cigarettes_smoked += 1
			print("health current: ", properties.health_current, " health on round start: ", properties.health_on_round_start)
			if properties.health_current < properties.health_on_round_start:
				print("health before heal: ", properties.health_current)
				properties.health_current += 1
				await get_tree().create_timer(3.8, false).timeout
				properties.health_counter.healing_health = true
				properties.health_counter.UpdateDisplay()
				print("health after heal: ", properties.health_current)
		5:	#beer
			shotgun.RemoveFirstShellFromSequence()
		8:	#adrenaline
			await get_tree().create_timer(1.2, false).timeout
			properties.is_stealing_item = true
			properties.is_on_secondary_interaction = true
			properties.intermediary.game_state.BeginTimeoutForSocket("adrenaline", properties.intermediary.game_state.MAIN_timeout_duration_adrenaline, properties.socket_number)
			for property in properties.intermediary.instance_handler.instance_property_array:
				if property.socket_number != properties.socket_number:
					property.cam.BeginLerp("home", true)
			# fish 本地联机兜底：确保进入偷道具视图（动画里的方法轨偶发不触发，
			# 会导致鼠标不出现、选不了对方道具）。
			print("[fish] adrenaline case8: active=", properties.is_active, " stealing=", properties.is_stealing_item, " item_stealing_node=", properties.item_stealing != null)
			if properties.is_active and properties.is_stealing_item and properties.item_stealing != null:
				properties.item_stealing.BeginItemStealing()
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
				properties.cursor.SetCursor(true, true)
				# fish 兜底：相机 lerp 结束后（避免 looking_active 让 SetCursor 提前 return）再强制开一次偷道具权限+鼠标
				await get_tree().create_timer(2.0, false).timeout
				if properties.is_active and properties.is_stealing_item:
					print("[fish] adrenaline case8: re-force steal permissions, looking=", properties.camera_look.looking_active)
					properties.permissions.SetMainPermission_Stealing()
					Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
					properties.cursor.SetCursor(true, true)
		9:	#inverter
			if GlobalSteam.STEAM_ID == GlobalSteam.HOST_ID:
				var shell_in_chamber = properties.intermediary.game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0]
				if shell_in_chamber == "live": properties.intermediary.game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0] = "blank"
				else: properties.intermediary.game_state.MAIN_active_sequence_dict.sequence_in_shotgun[0] = "live"
		10:	#indicator remote
			properties.intermediary.game_state.turn_order.FlipTurnOrder()

func RemoveItemFromInventory(at_local_grid_index : int, item_at_socket_number : int):
	for user_property in properties.intermediary.instance_handler.instance_property_array:
		if user_property.socket_number == item_at_socket_number:
			properties.intermediary.game_state.Global_RemoveItemFromInventory(user_property.socket_number, at_local_grid_index)
			user_property.user_inventory[at_local_grid_index] = {}
			user_property.user_inventory_instance_array[at_local_grid_index] = null
			return
	#remove item from global inventory if the instance property was not found
	properties.intermediary.game_state.Global_RemoveItemFromInventory(item_at_socket_number, at_local_grid_index)

func PickupItem(item_object_parent : Node3D):
	var active_stream : AudioStream
	for res in properties.intermediary.game_state.MAIN_item_resource_array:
		if res.id == active_id:
			active_stream = res.sound_pick_up_fp
	properties.item_manager.speaker_fp_grab_item_on_table.stream = active_stream
	properties.item_manager.speaker_fp_grab_item_on_table.play()
	
	var active_socket_number = active_interaction_branch.socket_number
	var pickup_duration = .6
	active_pickup_indicator.lerpEnabled = false
	#active_pickup_indicator.SnapToMax()
	var original_transform = item_object_parent.global_transform
	item_object_parent.get_parent().remove_child(item_object_parent)
	pos_pickup_item.get_parent().add_child(item_object_parent)
	item_object_parent.global_transform = original_transform
	active_separate_lerp.StartLerp(item_object_parent.transform.origin, pos_pickup_item.transform.origin, item_object_parent.rotation_degrees, pos_pickup_item.rotation_degrees, -2, pickup_duration)
	await get_tree().create_timer(pickup_duration, false).timeout
	active_item_parent.queue_free()

func GetItemVariables(item_object_parent : Node3D):
	if item_object_parent == null:
		active_id = 0
		return
	active_item_parent = item_object_parent
	active_pickup_indicator = item_object_parent.get_child(0)
	active_interaction_branch = item_object_parent.get_child(1)
	active_separate_lerp = item_object_parent.get_child(2)
	active_id = active_interaction_branch.item_id
	active_item_has_secondary_interaction = active_interaction_branch.has_secondary_interaction

func TurnOrderSwapVisuals():
	for user_property in properties.intermediary.instance_handler.instance_property_array:
		if user_property.is_active:
			print("running")
			var previous_socket = user_property.cam.activeSocket
			user_property.cam.BeginLerp("tabletop centerpiece", true)
			await get_tree().create_timer(.6, false).timeout
			user_property.intermediary.game_state.turn_order.StartIndicator(user_property.intermediary.game_state.MAIN_active_turn_order)
			await get_tree().create_timer(1.2, false).timeout
			user_property.cam.BeginLerp(previous_socket, true)

func PanCameraBack():
	await get_tree().create_timer(.2, false).timeout
	properties.cam.BeginLerp("home")
