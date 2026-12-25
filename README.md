# 恶魔轮盘 · 本地联机（Buckshot Roulette Local Multiplayer）

一个非官方的《Buckshot Roulette》本地多人联机 Mod，附带 Windows 桌面「开房器」。

- 支持 **2 / 3 / 4 人** 本地联机（不走 Steam，纯局域网 / 本机 TCP 直连）
- 图形化开房器：选人数 → 按人数启动对应数量的游戏窗口 → 一键自动开局 → 实时状态 → 一键关闭
- 统一音量控制
- 可选：接入 AI 陪玩（需要额外的 `dsh-fish-soul` 插件与 DSH 运行环境，**不在本仓库内**）

<p align="center">
  <img src="docs/images/deepseek-dealer.png" width="680" alt="蓝发的 DeepSeek 娘端着鲸鱼饭碗，和庄家隔桌对局">
</p>

> **大肥鱼，先吃饭还是先看弹？** 这张 AI 生成的同人插画画的是 DeepSeek 娘和庄家的对局。图中的女仆形象仅用于封面，游戏里没有这款角色皮肤。想让 AI 坐进玩家席位，还需要下文「可选：AI 鱼陪玩」中的额外组件。

> ⚠️ **版权声明**：本仓库不包含《Buckshot Roulette》游戏本体。游戏本体及其中所有美术/音频/关卡资源版权归原作者（Mike Klubnika）所有。你需要自行购买正版游戏。`release_assets` 中的 `mod_*.pck` 是**基于正版游戏修改的完整游戏包**，仅供拥有正版的玩家个人使用，请勿公开传播或用于商业用途。

---

## 开房器图解

第一次玩，先按「快速开始」放好游戏文件。打开开房器后，只要记住两个按钮的分工：**启动游戏**负责打开窗口，**自动开局**负责把这些窗口拉进同一局。

<p align="center">
  <img src="docs/images/launcher.png" width="620" alt="Windows 开房器待机界面，上方选择人数，中间显示各玩家状态，下方是总音量和运行日志">
</p>

### 选几个人，就开几个窗口

左上角蓝色高亮的数字表示这一局的总人数，**已经包括房主**。例如，两个人玩就选「2 人」，会打开一个房主窗口和一个加入者窗口。四个人玩就选「4 人」，由一个房主带三个加入者。

<p align="center">
  <img src="docs/images/player-count.png" width="520" alt="两人和四人模式的按钮对比，蓝色按钮表示当前选择">
</p>

### 点了「自动开局」之后发生什么？

开房器先等所有窗口响应，再让它们进入多人模式。第一个窗口建房，其余窗口依次加入，最后由房主开始对局。要是某个窗口还在加载，先看底部的**运行日志**，确认卡在哪一步。

<p align="center">
  <img src="docs/images/room-setup.png" width="570" alt="自动开局流程：检查窗口就绪、房主建房、其他玩家加入、房主开始对局">
</p>

开局后，在状态表里查看各个座位的血量、道具和当前行动玩家。多个窗口的声音叠在一起时，拖动「总音量」就能一起调低。

## 目录结构

```
docs/images/              同人封面与开房器图解
launcher/
  launcher.py             开房器（Python + Tkinter，无第三方依赖）
  launcher_config.json    实例配置（pck / APPDATA / 桥端口 / 窗口位置）
  启动开房器.bat           双击启动（Windows）
patch/                    注入游戏的 GDScript 源码补丁
tools/                    重建 pck 的脚本（rebuild_*.ps1）与三人/四人开局脚本
release_assets/           可直接使用的 mod_*.pck（需配合正版游戏 exe）
README.md
```

## 快速开始（使用 Release 里的 pck）

1. 准备正版游戏的可执行文件 `Buckshot Roulette.exe`（Steam 版）。
2. 按开房器期望的目录放好文件：

```
<任意目录>/fish_buckshot/
  launcher/
    launcher.py
    launcher_config.json
   mod/
    work/
      run/Buckshot Roulette.exe     ← 正版游戏 exe（放到这里，或改 launcher_config.json 的 game_exe）
      mod_a72.pck                    ← 房主
      mod_b72.pck                    ← 玩家 B（可给 AI 鱼用）
      mod_c72.pck                    ← 玩家 C
      mod_d72.pck                    ← 玩家 D
```
> 开房器默认按相对路径找：`launcher/` 的上一级就是 `fish_buckshot/`。
> 如果 `Buckshot Roulette.exe` 放在别处，改 `launcher/launcher_config.json` 里的 `game_exe`。

3. 双击 `launcher/启动开房器.bat`（或 `pythonw launcher.py`）。
4. 选人数（2 / 3 / 4 人）→ 点 **▶ 启动游戏**（自动拉起对应数量的窗口，各自独立存档、独立窗口位置）。
5. 等约 18 秒，点 **⚡ 自动开局**（自动完成：进多人→房主建房→其他玩家加入→开始→自动拿道具）。
6. 状态表会显示每个实例的座位 / 血量 / 是否该行动 / 道具。
7. 拖动 **总音量** 滑块可同时调整所有实例音量；结束点 **✖ 关闭全部**。

### 命令行（可选）

```powershell
python launcher.py --cli start 4      # 启动 4 个实例
python launcher.py --cli setup 4      # 自动开局
python launcher.py --cli state 4      # 查看状态
python launcher.py --cli volume 60 4  # 总音量 60%
python launcher.py --cli stop         # 全部关闭
```

## 关于 API 桥接端口

每个实例的 pck 里内置一个 TCP 调试/控制桥（只监听 127.0.0.1），开房器靠它自动开局：

| 实例 | pck | 桥端口 | APPDATA 目录 |
|---|---|---|---|
| A 房主 | mod_a72.pck | 12345 | appdata_game_a |
| B 鱼/玩家 | mod_b72.pck | 23456 | appdata_game_b |
| C 玩家 | mod_c72.pck | 34567 | appdata_game_c |
| D 玩家 | mod_d72.pck | 34568 | appdata_game_d |

## 可选：AI 鱼陪玩

- 开房器本身**不包含** AI。若想让 B 窗口由 AI「鱼」操作，需要：
  - DSH（DeepSeek Harness）在后台运行
  - 安装并启用 `dsh-fish-soul` 插件（含本 Mod 的 `game_look` / `game_act` 工具与状态探测）
- 没有该插件时，B 窗口就是一个普通本地玩家窗口，可以手动操作或直接选 2 人局不用它。

## 已知问题

- 偶尔某个格子出现上一回合道具的**模型残留**（视觉重叠，不影响功能，点不到/正常道具可用）
- 手机道具：在弹巢很短时原版就是"无信息（不幸）"；极少数情况下屏幕有位置但 AI 读到空
- 4 人局中偷道具/清理逻辑按 2 人场景设计，3-4 人时个别清理广播可能不同步（游戏流程基本可玩，遇到问题请提 issue）
- 仅支持 Windows（游戏本体只有 Windows 版）

## 从源码构建 pck（开发者）

需要：
1. 正版游戏 `Buckshot Roulette.exe`（v2.2.0.6，Godot 4.1.1）
2. [GDRE Tools](https://github.com/GDRETools/gdsdecomp)（`--headless --pck-patch` 功能），放在 `mod/tools/gdre_tools.exe`
3. `release_assets` 目录布局（`mod/work/run/Buckshot Roulette.exe`）

把 `patch/` 里的文件按 `tools/rebuild_a72.ps1` 中的对应关系作为 `--patch-file=<本地>=res://<游戏内路径>` 注入：

| 补丁文件 | 游戏内路径 |
|---|---|
| GlobalVariables.gd | res://scripts/GlobalVariables.gd |
| fish_bridge.gd | res://scripts/fish_bridge.gd |
| MP_PacketManager.gd | res://multiplayer/scripts/MP_PacketManager.gd |
| MP_LobbyManager.gd | res://multiplayer/scripts/MP_LobbyManager.gd |
| MP_LobbyController.gd | res://multiplayer/scripts/MP_LobbyController.gd |
| MP_PacketVerification.gd | res://multiplayer/scripts/global scripts/MP_PacketVerification.gd |
| MP_GameStateManager.gd | res://multiplayer/scripts/global scripts/MP_GameStateManager.gd |
| MP_ItemRemover_Main.gd | res://multiplayer/scripts/global scripts/MP_ItemRemover_Main.gd |
| MP_ItemManager.gd | res://multiplayer/scripts/user scripts/MP_ItemManager.gd |
| MP_ItemInteraction.gd | res://multiplayer/scripts/user scripts/MP_ItemInteraction.gd |
| MP_UserInstanceProperties.gd | res://multiplayer/scripts/user scripts/MP_UserInstanceProperties.gd |
| port_a/b/c/d.txt | res://fish_bridge_port.txt（不同实例不同端口） |

然后运行 `tools/rebuild_a72.ps1` 等脚本（会生成 `mod_a72.pck` ~ `mod_d72.pck`）。脚本里假定工作目录是 `<fish_buckshot>/`。

## 实现概览

- **本地联机传输**：把原版依赖 Steam P2P 的发送/接收层替换为本地 TCP（`GlobalVariables.gd` 的 `fish_net_*`），假 ID：房主 1000、客户端 1001+，大厅号 9000，游戏端口 7788；帧格式 = 4 字节长度 + 1 字节类型（74=JSON 控制 / 71=游戏包 GZIP） + 数据。
- **桥（fish_bridge.gd）**：每个实例的调试/控制 TCP 服务（行分隔 JSON），提供 `mpprobe`（状态）、`mp_menu/mp_local_host/mp_local_join/mp_start/mp_grab`（开房流程）、`mp_item/mp_pickup/mp_shoot`（动作）、`mp_steal_real`（肾上腺素偷道具）、`mp_jam/mp_jam_as`（手铐）、`mp_volume`（音量）等。
- **对原版的修复**：本地直连下原版的严格回合校验会误杀合法请求（拿枪/开枪/道具/偷窃），校验对 `10/12/22/24` 放行；鼠标丢失由桥层每帧保底强制可见；相机/手铐视图有卡死看门狗与硬清理；被偷道具残留由 `steal_clean` 幂等清理并隐藏残留模型节点；手铐选择界面由 `BootupJammer` 兜底启动。
- **开房器**：纯 Python 标准库（Tkinter + socket + subprocess），无第三方依赖。

## License

本仓库中由作者编写的代码（开房器、桥、补丁脚本、文档）以 MIT 协议发布。
游戏本体及游戏内资源不在此许可范围内，版权归其原作者所有。


## 小窗与游戏设置
- 开房器启动实例时优先沿用游戏自带设置：如果某个实例的 APPDATA 里还没有选项存档，会自动从已有实例复制一份（窗口化等设置随游戏走）。
- 所有实例都用 `--windowed` + 小窗口分辨率 + 2×2 排布，不会全屏。
- 注意：D 实例桥端口为 34568（45678 在部分 Windows 上被系统保留，绑定会失败）。
