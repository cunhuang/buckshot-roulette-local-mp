extends Node
## fish_bridge — 给"飞鱼"用的本地 TCP 桥（塞进游戏 pck 内运行）。
## 监听 127.0.0.1:7777，按行收发 JSON。
## 请求示例:
##   {"action":"state"}
##   {"action":"start_game"}           # 标题页 → 开始
##   {"action":"intro_bathroom"}       # 浴室 → 出门
##   {"action":"intro_backroom"}       # 走廊 → 进后房
##   {"action":"sign","name":"FEIYU"}  # 合同签名
##   {"action":"shoot","who":"self|dealer"}
##   {"action":"use_item","item":"beer"}
##   {"action":"grab_item"}
## 回复: {"ok":true,...状态...}

var server: TCPServer = TCPServer.new()
var _listen_port: int = 7777
var _auto_grabbing: bool = false
var _auto_grab_cooldown: float = 0.0
var _listen_tries: int = 0
var _listening: bool = false
var clients: Array = []
var buffers: Dictionary = {}


func _ready() -> void:
	var port: int = 0
	var rf: FileAccess = FileAccess.open("res://fish_bridge_port.txt", FileAccess.READ)
	if rf != null:
		var rtext: String = rf.get_as_text().strip_edges()
		rf.close()
		if rtext.is_valid_int():
			port = int(rtext)
	for a in OS.get_cmdline_user_args():
		var arg: String = String(a)
		if arg.begins_with("--fish-port="):
			port = int(arg.substr(12))
	if port <= 0:
		var pf: FileAccess = FileAccess.open("user://bridge_port.txt", FileAccess.READ)
		if pf != null:
			var port_text: String = pf.get_as_text().strip_edges()
			pf.close()
			if port_text.is_valid_int():
				port = int(port_text)
	if port <= 0:
		var envp: int = int(OS.get_environment("FISH_BRIDGE_PORT"))
		if envp > 0:
			port = envp
	if port <= 0:
		port = 7777
	_listen_port = port
	_try_listen()


func _process(_delta: float) -> void:
	if not _listening and _listen_tries < 20:
		_try_listen()
	if not _listening:
		return
	while server.is_connection_available():
		var peer: StreamPeerTCP = server.take_connection()
		clients.append(peer)
		buffers[peer] = ""
	_auto_grab_tick(_delta)
	_fish_mouse_keepalive()
	for peer_v in clients.duplicate():
		var peer: StreamPeerTCP = peer_v
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			clients.erase(peer)
			buffers.erase(peer)
			continue
		var n: int = peer.get_available_bytes()
		if n <= 0:
			continue
		var chunk: String = peer.get_utf8_string(n)
		var buf: String = String(buffers.get(peer, "")) + chunk
		while true:
			var idx: int = buf.find("\n")
			if idx < 0:
				break
			var line: String = buf.substr(0, idx)
			buf = buf.substr(idx + 1)
			_handle(peer, line)
		buffers[peer] = buf


func _send(peer: StreamPeerTCP, d: Dictionary) -> void:
	var msg: String = JSON.stringify(d) + "\n"
	peer.put_data(msg.to_utf8_buffer())



# fish：不依赖 is_active 的鼠标保活 + 偷道具视图卡死自愈（桥在 autoload 上，任何场景都在跑）
var _fish_keepalive_accum: float = 0.0
var _fish_jammer_stale_secs: float = 0.0
var _fish_jammer_hard_secs: float = 0.0
func _fish_mouse_keepalive() -> void:
	_fish_keepalive_accum += get_process_delta_time()
	if _fish_keepalive_accum < 0.0:
		return
	_fish_keepalive_accum = 0.0
	if not _scene_path().contains("mp_main"):
		return
	var me: Node = _my_property()
	if me == null:
		return
	var cam = me.get("camera_look")
	var looking: bool = false
	if cam != null:
		looking = bool(cam.get("looking_active"))
	# 偷道具视图卡死自愈：只在"已经不是你的回合"时才清，避免把连锁偷的第二层视图清掉
	if bool(me.get("is_stealing_item")) and not bool(me.get("is_interacting_with_item")) and not bool(me.get("has_turn")):
		me.set("is_stealing_item", false)
		me.set("is_on_secondary_interaction", false)
		if cam != null:
			cam.call("BeginLerp", "home")
		_flog("keepalive: cleared stale steal view")
	# 手铐视图卡死自愈：已经不在交互、也不在"正式选择目标"状态，连续 3 秒就清掉残留标志
	if bool(me.get("is_viewing_jammer")) and not bool(me.get("is_interacting_with_item")) and not bool(me.get("is_on_jammer_selection")):
		_fish_jammer_stale_secs += get_process_delta_time() * 1000.0
	else:
		_fish_jammer_stale_secs = 0.0
	if _fish_jammer_stale_secs > 3000.0:
		me.set("is_viewing_jammer", false)
		me.set("is_on_secondary_interaction", false)
		_fish_jammer_stale_secs = 0.0
		_flog("keepalive: cleared stale jammer flags")
	# 手铐视图超过 45 秒还在（含 is_interacting 卡 true 的情况）→ 强制全部清掉，防永久残留
	if bool(me.get("is_viewing_jammer")):
		_fish_jammer_hard_secs += get_process_delta_time()
	else:
		_fish_jammer_hard_secs = 0.0
	if _fish_jammer_hard_secs > 45.0:
		me.set("is_viewing_jammer", false)
		me.set("is_on_secondary_interaction", false)
		me.set("is_interacting_with_item", false)
		_fish_jammer_hard_secs = 0.0
		_flog("keepalive: hard-cleared jammer view after 45s")
	if looking:
		return
	# 用 call_deferred：桥的自处理顺序在场景节点之前，游戏每帧又会把鼠标藏起来，
	# 必须延到本帧末尾再设置才压得住
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.call_deferred("set_mouse_mode", Input.MOUSE_MODE_VISIBLE)
	var cur = me.get("cursor")
	if cur != null and not bool(cur.get("cursor_visible")):
		cur.call_deferred("SetCursor", true, true)


func _handle(peer: StreamPeerTCP, line: String) -> void:
	var data = JSON.parse_string(line)
	if typeof(data) != TYPE_DICTIONARY:
		_send(peer, {"ok": false, "error": "bad_json"})
		return
	var action: String = String(data.get("action", "state"))
	_flog("action: " + action + " " + JSON.stringify(data))
	if action == "state":
		_send(peer, _state())
		return
	if action == "mpprobe":
		_send(peer, {"ok": true, "mp": _mp_state(), "scene": _scene_path()})
		return
	if action == "mp_volume":
		var vol: float = clampf(float(data.get("value", 1.0)), 0.0, 1.0)
		if vol <= 0.0:
			AudioServer.set_bus_mute(0, true)
		else:
			AudioServer.set_bus_mute(0, false)
			AudioServer.set_bus_volume_db(0, linear_to_db(vol))
		_send(peer, {"ok": true, "volume": vol})
		_flog("mp_volume: " + str(vol))
		return
	if action == "mp_jam_as":
		# 主机桥代发：player_socket 正在手铐选目标视图，替他把次级请求发给主机（本地 pipe，路径已验证）
		var p_sock: int = int(data.get("player_socket", -1))
		var t_sock: int = int(data.get("target_socket", -1))
		var out_ja: Dictionary = {}
		var prop_ja = _property_by_socket(p_sock)
		if prop_ja != null and t_sock != -1 and t_sock != p_sock:
			var ii_ja = prop_ja.get("item_interaction")
			if ii_ja != null:
				ii_ja.call("InteractWIthItemRequest_Secondary", {"item_id": 3, "item_selected_socket_number": t_sock})
				out_ja = {"player": p_sock, "target": t_sock}
		_send(peer, {"ok": true, "jam_as": out_ja})
		_flog("mp_jam_as: " + str(out_ja))
		return
	if action == "mp_jam":
		var me_j: Node = _my_property()
		var jammed: Dictionary = {}
		if me_j != null:
			var players_j = _find_script("MP_UserInstanceHandler.gd")
			var my_sock_j: int = int(me_j.get("socket_number"))
			var target_sock: int = int(data.get("target_socket", -1))
			if target_sock == my_sock_j:
				target_sock = -1
			# 不再替玩家自动选目标：没给目标就返回 need_target，由工具/玩家决定
			if target_sock == -1:
				_send(peer, {"ok": true, "jam": {}, "need_target": true})
				_flog("mp_jam: no target given, refusing")
				return
			if target_sock != -1:
				var dict_j: Dictionary = {"item_id": 3, "item_selected_socket_number": target_sock}
				me_j.get("item_interaction").InteractWIthItemRequest_Secondary(dict_j)
				jammed = {"target": target_sock}
				# 客户端兜底：显式把 secondary 请求（packet 24）发一次给主机（原版 Steam 发送在本地直连下会丢）
				var gv_j: Node = _find_script("GlobalVariables.gd")
				if gv_j != null and not bool(gv_j.get("fish_net_is_host")):
					var packet_j: Dictionary = {
						"packet category": "MP_PacketVerification",
						"packet alias": "secondary item interaction request",
						"sent_from": "client",
						"packet_id": 24,
						"sent_from_socket": my_sock_j,
						"item_id": 3,
						"has_exit_animation": true,
						"item_selected_socket_number": target_sock,
						"item_selected_local_grid_index": 0,
					}
					gv_j.call("fish_net_send_game", 1000, packet_j)
					_flog("mp_jam: explicit client send packet 24 target=" + str(target_sock) + " my=" + str(my_sock_j))
			# 本地兜底：把"手铐视图"状态收干净（服务器广播不一定回到自己，标志会残留）
			me_j.set("is_viewing_jammer", false)
			me_j.set("is_on_secondary_interaction", false)
			me_j.set("is_interacting_with_item", false)
			var cam_j = me_j.get("camera_look")
			if cam_j != null:
				cam_j.call("BeginLerp", "home")
			var perm_j = me_j.get("permissions")
			if perm_j != null:
				perm_j.call("SetMainPermission", true)
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_send(peer, {"ok": true, "jam": jammed})
		_flog("mp_jam: " + str(jammed))
		return
	if action == "mp_steal_real":
		var me_r: Node = _my_property()
		var result_r: Dictionary = {}
		if me_r != null:
			var my_r: int = int(me_r.get("socket_number"))
			var v_sock: int = int(data.get("socket", -1))
			var v_grid: int = int(data.get("grid", -1))
			var v_prop = _property_by_socket(v_sock)
			var item_id_r: int = 0
			var node_r = null
			if v_prop != null:
				var v_inv = v_prop.get("user_inventory")
				if v_inv != null and v_grid >= 0 and v_grid < v_inv.size() and v_inv[v_grid] is Dictionary:
					item_id_r = int(v_inv[v_grid].get("item_id", 0))
				var v_arr = v_prop.get("user_inventory_instance_array")
				if v_arr != null and v_grid >= 0 and v_grid < v_arr.size():
					node_r = v_arr[v_grid]
			if item_id_r == 0:
				var gs_r: Node = _find_script("MP_GameStateManager.gd")
				if gs_r != null:
					var imap = gs_r.get("MAIN_inventory_by_socket")
					if imap is Dictionary and imap.has(v_sock):
						var arr = imap[v_sock]
						if arr != null and v_grid >= 0 and v_grid < arr.size() and arr[v_grid] != null:
							item_id_r = int(arr[v_grid].get("item_id", 0))
							if node_r == null:
								node_r = arr[v_grid].item_instance
			if item_id_r != 0 and bool(me_r.get("is_stealing_item")) and bool(me_r.get("has_turn")):
				var ii_r = me_r.get("item_interaction")
				if node_r != null and is_instance_valid(node_r) and ii_r != null:
					ii_r.InteractWithItemRequest(node_r, true)
					result_r = {"method": "node", "socket": v_sock, "grid": v_grid, "item_id": item_id_r}
					# 客户端兜底：原版函数内部走 Steam 发送，本地直连下有时没送到主机；这里走我们的传输再发一次
					var gv_n: Node = _find_script("GlobalVariables.gd")
					if gv_n != null and not bool(gv_n.get("fish_net_is_host")):
						var packet_n: Dictionary = {
							"packet category": "MP_PacketVerification",
							"packet alias": "interact with item request",
							"sent_from": "client",
							"packet_id": 22,
							"item_socket_number": v_sock,
							"local_grid_index": v_grid,
							"item_id": item_id_r,
							"stealing_item": true,
							"sent_from_socket": my_r,
						}
						gv_n.call("fish_net_send_game", 1000, packet_n)
						_flog("mp_steal_real: explicit client send packet 22 socket=" + str(v_sock) + " grid=" + str(v_grid) + " item=" + str(item_id_r) + " my=" + str(my_r) + " steam=" + str(GlobalSteam.STEAM_ID))
				else:
					var packet_r: Dictionary = {
						"packet category": "MP_PacketVerification",
						"packet alias": "interact with item request",
						"sent_from": "client",
						"packet_id": 22,
						"item_socket_number": v_sock,
						"local_grid_index": v_grid,
						"item_id": item_id_r,
						"stealing_item": true,
						"sent_from_socket": my_r,
					}
					var inter = me_r.get("intermediary")
					if inter != null:
						var pkts = inter.get("packets")
						if pkts != null:
							pkts.send_p2p_packet_directly_to_host(GlobalSteam.STEAM_ID, packet_r)
							result_r = {"method": "packet", "socket": v_sock, "grid": v_grid, "item_id": item_id_r}
			if result_r.is_empty():
				result_r = {"debug": true, "stealing": bool(me_r.get("is_stealing_item")),
					"has_turn": bool(me_r.get("has_turn")), "v_sock": v_sock, "v_grid": v_grid,
					"item_id": item_id_r, "v_prop_found": v_prop != null}
		_send(peer, {"ok": true, "steal": result_r})
		_flog("mp_steal_real: " + str(result_r))
		return
	if action == "mp_steal":
		var me_s: Node = _my_property()
		var stolen: Dictionary = {}
		if me_s != null:
			var want_grid: int = int(data.get("grid", -1))
			var want_sock: int = int(data.get("socket", -1))
			var my_sock_s: int = int(me_s.get("socket_number"))
			var players_s = _find_script("MP_UserInstanceHandler.gd")
			if players_s != null:
				if want_sock == -1 or want_sock == my_sock_s:
					for ps in players_s.get("instance_property_array"):
						if ps != null and int(ps.get("socket_number")) != my_sock_s and int(ps.get("health_current")) > 0:
							want_sock = int(ps.get("socket_number"))
							break
			if want_sock != -1 and want_grid == -1:
				if players_s != null:
					for ps2 in players_s.get("instance_property_array"):
						if ps2 != null and int(ps2.get("socket_number")) == want_sock:
							var inv_s = ps2.get("user_inventory")
							if inv_s != null:
								for gs_i in range(inv_s.size()):
									if inv_s[gs_i] is Dictionary and not inv_s[gs_i].is_empty():
										want_grid = gs_i
										break
							break
			if want_sock != -1:
				var dict_s: Dictionary = {"item_id": 8, "item_selected_socket_number": want_sock, "item_selected_local_grid_index": want_grid}
				me_s.get("item_interaction").InteractWIthItemRequest_Secondary(dict_s)
				stolen = {"socket": want_sock, "grid": want_grid}
		_send(peer, {"ok": true, "stolen": stolen})
		_flog("mp_steal: " + str(stolen))
		return
	if action == "mp_mouse":
		var me_m: Node = _my_property()
		if me_m != null:
			me_m.set("is_interacting_with_item", false)
			me_m.set("is_viewing_jammer", false)
			me_m.set("is_stealing_item", false)
			me_m.set("is_on_secondary_interaction", false)
			var cam_m = me_m.get("cam")
			if cam_m != null:
				cam_m.set("looking_active", false)
			var cur_m = me_m.get("cursor")
			if cur_m != null:
				cur_m.set("cursor_visible", true)
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_send(peer, {"ok": true, "mouse": "visible"})
		return
	if action == "mp_item_nodes":
		var out_n: Array = []
		var data_map: Dictionary = {}
		var gs_n: Node = _find_script("MP_GameStateManager.gd")
		if gs_n != null:
			var inv_n = gs_n.get("MAIN_inventory_by_socket")
			if inv_n is Array:
				for sock_n in range(inv_n.size()):
					var arr_n = inv_n[sock_n]
					if arr_n is Array:
						for gi_n in range(arr_n.size()):
							if arr_n[gi_n] is Dictionary and not arr_n[gi_n].is_empty():
								data_map[str(sock_n) + ":" + str(gi_n)] = int(arr_n[gi_n].get("item_id", 0))
		var me_n = _my_property()
		var gp_n: Node = null
		if me_n != null:
			var inter_n = me_n.get("intermediary")
			if inter_n != null:
				gp_n = inter_n.get("item_spawn_global_parent")
		if gp_n != null:
			for ch in gp_n.get_children():
				if ch.get_child_count() < 2:
					continue
				var br_o = ch.get_child(1)
				if br_o == null:
					continue
				var scr_o = br_o.get_script()
				var path_o: String = String(scr_o.resource_path) if scr_o != null else ""
				if not path_o.contains("InteractionBranch"):
					continue
				var sock_o: int = int(br_o.get("socket_number"))
				var grid_o: int = int(br_o.get("local_grid_index"))
				var iid_o: int = int(br_o.get("item_id"))
				var pos_o: Array = []
				if ch is Node3D:
					pos_o = [ch.global_position.x, ch.global_position.y, ch.global_position.z]
				out_n.append({"name": String(ch.name), "socket": sock_o, "grid": grid_o, "item_id": iid_o,
					"pos": pos_o, "visible": ch.visible, "data_item": int(data_map.get(str(sock_o) + ":" + str(grid_o), -1))})
		_send(peer, {"ok": true, "nodes": out_n, "data": data_map})
		_flog("mp_item_nodes: nodes=" + str(out_n.size()) + " data=" + str(data_map.size()))
		return
	if action == "mp_phone":
		var gs_p: Node = _find_script("MP_GameStateManager.gd")
		var phone_out: Dictionary = {}
		if gs_p != null:
			var pidx: int = int(gs_p.call("GetBurnerPhone_VerbalIndex"))
			var psh: String = String(gs_p.call("_GetBurnerPhone_Shell", pidx))
			phone_out = {"phone_index": pidx, "phone_shell": psh}
		_send(peer, {"ok": true, "phone": phone_out})
		return
	_send(peer, {"ok": true, "accepted": action})
	_do(action, data)


func _do(action: String, data: Dictionary) -> void:
	match action:
		"mp_menu":
			var gv_menu: Node = _find_script("GlobalVariables.gd")
			if gv_menu != null:
				gv_menu.set("fish_local_mp", true)
			get_tree().change_scene_to_file("res://multiplayer/scenes/mp_lobby.tscn")
		"mp_host":
			var lm_host: Node = _find_script("MP_LobbyManager.gd")
			if lm_host != null:
				lm_host.CreateLobby()
		"mp_join":
			var lm_join: Node = _find_script("MP_LobbyManager.gd")
			if lm_join != null:
				lm_join.join_lobby(int(data.get("lobby_id", 0)))
		"mp_grab":
			await _mp_grab()
		"mp_pickup":
			_mp_pickup()
		"mp_shoot":
			_mp_shoot(int(data.get("target_socket", 0)))
		"mp_item":
			_mp_item(int(data.get("grid", 0)))
		"mp_local_host":
			var gv1: Node = _find_script("GlobalVariables.gd")
			if gv1 != null:
				gv1.set("fish_local_mp", true)
				gv1.set("fish_local_port", int(data.get("port", 7788)))
			var lm1: Node = _find_script("MP_LobbyManager.gd")
			_flog("mp_local_host: gv=" + str(gv1 != null) + " lm=" + str(lm1 != null))
			if lm1 != null:
				lm1.CreateLobby()
				_flog("CreateLobby called; diag=" + JSON.stringify(_diag()))
		"mp_local_join":
			var gv2: Node = _find_script("GlobalVariables.gd")
			if gv2 != null:
				gv2.set("fish_local_mp", true)
				gv2.set("fish_local_ip", String(data.get("ip", "127.0.0.1")))
				gv2.set("fish_local_port", int(data.get("port", 7788)))
			var lm2: Node = _find_script("MP_LobbyManager.gd")
			_flog("mp_local_join: gv=" + str(gv2 != null) + " lm=" + str(lm2 != null))
			if lm2 != null:
				lm2.join_lobby(1)
		"mp_start":
			var lc: Node = _find_script("MP_LobbyController.gd")
			_flog("mp_start: lc=" + str(lc != null))
			if lc != null:
				lc.StartGame()
		"start_game":
			var mm: Node = _find_script("MenuManager.gd")
			if mm != null:
				mm.Start()
		"skip":
			var im_skip: Node = _find_script("IntroManager.gd")
			if im_skip != null:
				im_skip.BeginGame()
		"intro_bathroom":
			var im: Node = _find_script("IntroManager.gd")
			if im != null:
				im.Interaction_BathroomDoor()
		"intro_backroom":
			var im2: Node = _find_script("IntroManager.gd")
			if im2 != null:
				im2.Interaction_BackroomDoor()
		"sign":
			await _sign(String(data.get("name", "FEIYU")))
		"shoot":
			await _shoot(String(data.get("who", "dealer")))
		"use_item":
			await _use_item(String(data.get("item", "")))
		"grab_item":
			var rm: Node = _find_script("RoundManager.gd")
			if rm != null:
				rm.itemManager.GrabItem()
		_:
			pass


func _sign(player_name: String) -> void:
	var sm: Node = _find_script("SignatureManager.gd")
	if sm == null:
		return
	sm.PickUpWaiver()
	await get_tree().create_timer(3.2, false).timeout
	var nm: String = player_name.to_upper()
	for i in range(nm.length()):
		var ch: String = nm.substr(i, 1)
		if ch == "" or ch == " ":
			continue
		sm.GetInput(ch, "")
		await get_tree().create_timer(0.18, false).timeout
	sm.GetInput("", "enter")


func _shoot(who: String) -> void:
	var target: String = who
	if target != "self" and target != "dealer":
		target = "dealer"
	var ss: Node = _find_script("ShotgunShooting.gd")
	if ss == null:
		return
	ss.GrabShotgun()
	await get_tree().create_timer(0.9, false).timeout
	ss.Shoot(target)


func _use_item(item: String) -> void:
	if item == "":
		return
	var ii: Node = _find_script("ItemInteraction.gd")
	if ii == null:
		return
	ii.InteractWith(item)


# ─── 状态 ────────────────────────────────────────────────────────────
func _state() -> Dictionary:
	var rm: Node = _find_script("RoundManager.gd")
	var menu: Node = _find_script("MenuManager.gd")
	var intro: Node = _find_script("IntroManager.gd")
	if rm == null:
		var phase: String = "menu" if menu != null else "loading"
		if intro != null:
			phase = "intro"
		var steam0: Node = _find_script("Steam.gd")
		var lobby0: Node = _find_script("MP_LobbyManager.gd")
		if lobby0 != null:
			phase = "mp_lobby"
		return {
			"ok": true,
			"phase": phase,
			"scene": _scene_path(),
			"online": bool(steam0.get("ONLINE")) if steam0 != null else false,
			"lobby_id": int(steam0.get("LOBBY_ID")) if steam0 != null else 0,
			"in_mp_lobby": lobby0 != null,
			"lobby_members": _member_strings(steam0),
			"steam_name": String(steam0.get("STEAM_NAME")) if steam0 != null else "",
			"mp": _mp_state(),
			"diag": _diag()
		}
	var shells: Dictionary = {"live": 0, "blank": 0, "total": 0}
	var seq: Array = []
	var spawner = rm.get("shellSpawner")
	if spawner != null and spawner.get("sequenceArray") != null:
		seq = spawner.get("sequenceArray")
	for s in seq:
		if s == "live":
			shells["live"] = int(shells["live"]) + 1
		elif s == "blank":
			shells["blank"] = int(shells["blank"]) + 1
	shells["total"] = seq.size()
	var items_player: Array = []
	var items_dealer: Array = []
	var im = rm.get("itemManager")
	if im != null:
		if im.get("itemArray_player") != null:
			items_player = im.get("itemArray_player").duplicate()
		if im.get("itemArray_dealer") != null:
			items_dealer = im.get("itemArray_dealer").duplicate()
	var can_act: bool = false
	var desk = rm.get("deskUI_shotgun")
	if desk != null:
		can_act = bool(desk.visible)
	var pd = rm.get("playerData")
	var batch: int = -1
	if pd != null:
		batch = int(pd.get("currentBatchIndex"))
	var phase2: String = "table" if can_act else "waiting"
	if intro != null and not can_act:
		phase2 = "intro"
	var steam: Node = _find_script("Steam.gd")
	var lobby_node: Node = _find_script("MP_LobbyManager.gd")
	return {
		"ok": true,
		"phase": phase2,
		"can_act": can_act,
		"hp_player": int(rm.get("health_player")),
		"hp_dealer": int(rm.get("health_opponent")),
		"round": int(rm.get("currentRound")),
		"batch": batch,
		"shells": shells,
		"items_player": items_player,
		"items_dealer": items_dealer,
		"cuffed_player": bool(rm.get("playerCuffed")),
		"cuffed_dealer": bool(rm.get("dealerCuffed")),
		"barrel_sawed": bool(rm.get("barrelSawedOff")),
		"damage": int(rm.get("currentShotgunDamage")),
		"scene": _scene_path(),
		"mp": _mp_state(),
		"online": bool(steam.get("ONLINE")) if steam != null else false,
		"lobby_id": int(steam.get("LOBBY_ID")) if steam != null else 0,
		"in_mp_lobby": lobby_node != null,
		"lobby_members": _member_strings(steam),
		"steam_name": String(steam.get("STEAM_NAME")) if steam != null else ""
	}


# ─── 查找节点（按脚本文件名后缀） ────────────────────────────────────
func _find_script(target: String) -> Node:
	return _walk(get_tree().root, target)


func _walk(n: Node, target: String) -> Node:
	var scr = n.get_script()
	if scr != null:
		var path: String = String(scr.resource_path)
		if path.get_file() == target:
			return n
	for c in n.get_children():
		var hit: Node = _walk(c, target)
		if hit != null:
			return hit
	return null

func _member_strings(steam: Node) -> Array:
	var out: Array = []
	if steam == null:
		return out
	var members = steam.get("LOBBY_MEMBERS")
	if members != null:
		for m in members:
			out.append(str(m))
	return out


func _send_peer_probe(_peer) -> void:
	_send(_peer, {"ok": true, "mp": _mp_state(), "scene": _scene_path()})


func _scene_path() -> String:
	var cs: Node = get_tree().current_scene
	if cs == null:
		return ""
	return String(cs.scene_file_path)


func _mp_state() -> Dictionary:
	var out: Dictionary = {}
	var ih: Node = _find_script("MP_UserInstanceHandler.gd")
	var gs: Node = _find_script("MP_GameStateManager.gd")
	var rm: Node = _find_script("MP_RoundManager.gd")
	if ih == null and gs == null and rm == null:
		return out
	out["in_match"] = true
	var me: Dictionary = {}
	var players: Array = []
	if ih != null:
		var props = ih.get("instance_property_array")
		if props != null:
			for p in props:
				if p == null:
					continue
				var counts = p.get("user_inventory_count_by_item_id")
				var inv = p.get("user_inventory")
				var item_list: Array = []
				if inv != null:
					for slot in inv:
						if slot is Dictionary and not slot.is_empty():
							item_list.append(_item_name(int(slot.get("item_id", 0))))
				if item_list.is_empty() and counts != null:
					for i in range(counts.size()):
						if int(counts[i]) > 0:
							item_list.append(_item_name(i))
				var inv_items: Array = []
				var inv_d = p.get("user_inventory")
				if inv_d != null:
					for gi2 in range(inv_d.size()):
						if inv_d[gi2] is Dictionary and not inv_d[gi2].is_empty():
							inv_items.append({"grid": gi2, "item_id": int(inv_d[gi2].get("item_id", 0))})
				var d: Dictionary = {
					"cursor_visible": bool(p.get("cursor").get("cursor_visible")) if p.get("cursor") != null else false,
					"is_active": bool(p.get("is_active")),
					"counts": str(p.get("user_inventory_count_by_item_id")),
					"inventory": str(p.get("user_inventory")),
					"socket": int(p.get("socket_number")),
					"user_id": str(p.get("user_id")),
					"name": String(p.get("user_name")),
					"hp": int(p.get("health_current")),
					"hp_start": int(p.get("health_on_round_start")),
					"has_turn": bool(p.get("has_turn")),
					"holding_shotgun": bool(p.get("is_holding_shotgun")),
					"jammed": bool(p.get("is_jammed")),
					"items": item_list,
					"inventory_items": inv_items,
					"interacting": bool(p.get("is_interacting_with_item")),
					"stealing": bool(p.get("is_stealing_item")),
					"viewing_jammer": bool(p.get("is_viewing_jammer")),
					"on_secondary": bool(p.get("is_on_secondary_interaction")),
					"jammer_selection": bool(p.get("is_on_jammer_selection")),
				}
				players.append(d)
				if str(p.get("user_id")) == str(GlobalSteam.STEAM_ID):
					me = d
	var dbg_players: Array = []
	var ih_dbg: Node = _find_script("MP_UserInstanceHandler.gd")
	if ih_dbg != null:
		var arr_dbg = ih_dbg.get("instance_property_array")
		if arr_dbg != null:
			for pd in arr_dbg:
				if pd == null:
					continue
				dbg_players.append({
					"socket": int(pd.get("socket_number")),
					"user_id": str(pd.get("user_id")),
					"is_active": bool(pd.get("is_active")),
					"viewing_jammer": bool(pd.get("is_viewing_jammer")),
					"on_secondary": bool(pd.get("is_on_secondary_interaction")),
					"interacting": bool(pd.get("is_interacting_with_item")),
					"jammer_selection": bool(pd.get("is_on_jammer_selection")),
				})
	out["debug_players"] = dbg_players
	out["players"] = players
	out["me"] = me
	if gs != null:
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
			out["shells"] = {"live": live, "blank": blank, "total": seq.size()}
		out["mouse_visible"] = (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
		out["steam_id"] = GlobalSteam.STEAM_ID
		out["is_interacting_with_item"] = bool(me.get("interacting"))
		out["is_stealing_item"] = bool(me.get("stealing"))
		out["is_viewing_jammer"] = bool(me.get("viewing_jammer"))
		out["is_on_secondary_interaction"] = bool(me.get("on_secondary"))
		out["has_turn_prop"] = bool(me.get("has_turn"))
		var cam_dbg = me.get("camera_look")
		out["looking_active"] = bool(cam_dbg.get("looking_active")) if cam_dbg != null else false
		var cur_dbg = me.get("cursor")
		out["cursor_visible_prop"] = bool(cur_dbg.get("cursor_visible")) if cur_dbg != null else false
		out["sawed"] = bool(gs.get("MAIN_barrel_sawed_off"))
		out["revealed_shell"] = String(gs.get("MAIN_shell_to_eject"))
		out["phone_shell"] = String(gs.get("MAIN_phone_verbal_shell"))
		out["phone_index"] = int(gs.get("MAIN_phone_verbal_index"))
		out["first_turn_socket"] = int(gs.get("MAIN_active_first_turn_socket"))
		out["current_turn_socket"] = int(gs.get("MAIN_active_current_turn_socket"))
		out["turn_order"] = String(gs.get("MAIN_active_turn_order"))
		out["shooter_shell"] = String(gs.get("MAIN_shooter_shell"))
		out["round_index"] = int(gs.get("MAIN_active_round_index"))
	var gv_sync: Node = _find_script("GlobalVariables.gd")
	if gv_sync != null:
		var fsync = gv_sync.get("fish_sync")
		if fsync is Dictionary and not fsync.is_empty():
			out["synced"] = true
			if not out.has("shells") and fsync.has("shells"):
				out["shells"] = fsync["shells"]
			if not out.has("players") or out["players"].is_empty():
				if fsync.has("players"):
					out["players"] = fsync["players"]
			if fsync.has("shooter_shell"):
				out["shooter_shell"] = fsync["shooter_shell"]
			if fsync.has("first_turn_socket"):
				out["first_turn_socket"] = fsync["first_turn_socket"]
			if fsync.has("round_index"):
				out["round_index"] = fsync["round_index"]
	if rm != null:
		out["intro_finished"] = bool(rm.get("intro_finished"))
		out["round_index_rm"] = int(rm.get("active_round_index"))
	return out



func _flog(msg: String) -> void:
	var path := "user://fish_bridge.log"
	var f: FileAccess = null
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_line(msg)
		f.close()


func _diag() -> Dictionary:
	var gv: Node = _find_script("GlobalVariables.gd")
	var lm: Node = _find_script("MP_LobbyManager.gd")
	return {
		"gv": gv != null,
		"lm": lm != null,
		"fish_local_mp": bool(gv.get("fish_local_mp")) if gv != null else false,
		"net_mode": bool(gv.get("fish_net_mode")) if gv != null else false,
		"net_host": bool(gv.get("fish_net_is_host")) if gv != null else false,
		"my_id": int(gv.get("fish_net_my_id")) if gv != null else -1,
	}



func _try_listen() -> void:
	_listen_tries += 1
	var err: int = server.listen(_listen_port, "127.0.0.1")
	if err == OK:
		_listening = true
		print("[fish-bridge] listen OK port=", _listen_port)
		_flog("listen OK port=" + str(_listen_port))
	else:
		print("[fish-bridge] listen FAIL err=", err, " port=", _listen_port)
		_flog("listen FAIL err=" + str(err) + " port=" + str(_listen_port))



func _my_property() -> Node:
	var ih: Node = _find_script("MP_UserInstanceHandler.gd")
	if ih == null:
		return null
	var props = ih.get("instance_property_array")
	if props == null:
		return null
	for p in props:
		if p != null and str(p.get("user_id")) == str(GlobalSteam.STEAM_ID):
			return p
	return null


func _mp_grab() -> void:
	var me: Node = _my_property()
	var gs: Node = _find_script("MP_GameStateManager.gd")
	if me == null:
		_flog("mp_grab: no property")
		return
	var target: int = int(gs.get("MAIN_active_num_of_items_to_grab")) if gs != null else 0
	var tries: int = 0
	while tries < 16:
		tries += 1
		if not bool(me.get("is_grabbing_items")):
			break
		if target > 0 and int(me.get("num_of_items_currently_grabbed")) >= target:
			break
		if bool(me.get("is_holding_item_to_place")):
			await get_tree().create_timer(0.3, false).timeout
			continue
		var im: Node = me.get("item_manager")
		if im == null:
			break
		im.GrabItemRequest()
		for i in range(20):
			if bool(me.get("is_holding_item_to_place")):
				break
			await get_tree().create_timer(0.12, false).timeout
		var idx: int = 0
		var inv = me.get("user_inventory")
		if inv != null:
			for k in range(min(8, inv.size())):
				if inv[k] is Dictionary and inv[k].is_empty():
					idx = k
					break
		im.PlaceItemRequest(idx)
		await get_tree().create_timer(0.75, false).timeout
	_flog("mp_grab done grabbed=" + str(me.get("num_of_items_currently_grabbed")) + " target=" + str(target))


func _mp_pickup() -> void:
	var me: Node = _my_property()
	if me == null:
		return
	var sg: Node = me.get("shotgun")
	if sg != null:
		sg.PickupShotgun()
		_flog("mp_pickup called")


func _mp_shoot(target_socket: int) -> void:
	var me: Node = _my_property()
	if me == null:
		return
	var sg: Node = me.get("shotgun")
	if sg != null:
		sg.Shoot(null, target_socket)
		_flog("mp_shoot target=" + str(target_socket))


func _mp_item(grid: int) -> void:
	var me: Node = _my_property()
	if me == null:
		return
	var inv = me.get("user_inventory")
	if inv == null or grid < 0 or grid >= inv.size() or not (inv[grid] is Dictionary) or inv[grid].is_empty():
		_flog("mp_item: grid " + str(grid) + " is empty, refusing")
		return
	if bool(me.get("is_interacting_with_item")):
		_flog("mp_item: already interacting, refusing")
		return
	# 优先从游戏权威库存表拿道具实例（客户端自己的 instance 数组经常是空的）
	var node = null
	var sock: int = int(me.get("socket_number"))
	var gs2: Node = _find_script("MP_GameStateManager.gd")
	if gs2 != null:
		var imap = gs2.get("MAIN_inventory_by_socket")
		if imap is Dictionary and imap.has(sock):
			var arr0 = imap[sock]
			if arr0 != null and grid < arr0.size() and arr0[grid] != null:
				node = arr0[grid].item_instance
	if node == null or not is_instance_valid(node):
		var arr = me.get("user_inventory_instance_array")
		if arr != null and grid < arr.size():
			node = arr[grid]
	if node == null or not is_instance_valid(node):
		_flog("mp_item: grid " + str(grid) + " no usable node, refusing")
		return
	var ii: Node = me.get("item_interaction")
	if ii != null:
		ii.InteractWithItemRequest(node)
		_flog("mp_item ok grid=" + str(grid))


func _auto_grab_tick(delta: float) -> void:
	_auto_grab_cooldown -= delta
	if _auto_grab_cooldown > 0.0 or _auto_grabbing:
		return
	var me: Node = _my_property()
	if me == null:
		return
	if bool(me.get("is_grabbing_items")):
		_auto_grabbing = true
		_flog("auto grab start")
		await _mp_grab()
		_auto_grabbing = false
		_auto_grab_cooldown = 0.8
		_flog("auto grab end")


func _property_by_socket(socket_number: int) -> Node:
	var ih: Node = _find_script("MP_UserInstanceHandler.gd")
	if ih == null:
		return null
	var arr = ih.get("instance_property_array")
	if arr == null:
		return null
	for p in arr:
		if p != null and int(p.get("socket_number")) == socket_number:
			return p
	return null



func _item_name(item_id: int) -> String:
	match item_id:
		1: return "钢锯"
		2: return "放大镜"
		3: return "手铐"
		4: return "香烟"
		5: return "啤酒"
		6: return "手机"
		7: return "药片"
		8: return "肾上腺素"
		9: return "逆变器"
		10: return "遥控器"
		_: return "道具" + str(item_id)
