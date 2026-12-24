#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
恶魔轮盘 · 本地联机开房器 v3（深色现代界面 + 后台线程轮询，不卡 UI）
- 2 / 3 / 4 人局
- 一键启动实例（独立 APPDATA / 桥端口 / 窗口位置）
- 一键自动开局（进多人 → 建房 → 加入 → 开始 → 拿道具）
- 实时状态表（座位 / 血量 / 回合 / 道具 / 其他人），后台线程探测，不阻塞界面
- 统一音量滑块
- 一键关闭

CLI：launcher.py --cli state|start|setup|stop|volume [人数]
配置：launcher_config.json
"""
from __future__ import annotations

import json
import os
import queue
import socket
import subprocess
import sys
import threading
import time
import tkinter as tk
from tkinter import messagebox, ttk

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)                 # fish_buckshot
MOD = os.path.join(ROOT, "mod")
WORK = os.path.join(MOD, "work")
RUN_DIR = os.path.join(WORK, "run")
EXE = os.path.join(RUN_DIR, "Buckshot Roulette.exe")
CONFIG_PATH = os.path.join(HERE, "launcher_config.json")

CREATE_NO_WINDOW = 0x08000000 if os.name == "nt" else 0

GAME_ITEM_NAMES = {1: "钢锯", 2: "放大镜", 3: "手铐", 4: "香烟", 5: "啤酒",
                   6: "手机", 8: "肾上腺素", 9: "逆变器", 10: "遥控器"}

DEFAULT_CONFIG = {
    "game_exe": EXE,
    "instances": [
        {"name": "A 房主", "pck": "mod_a72.pck", "appdata": "appdata_game_a", "port": 12345,
         "pos": [40, 80], "res": [960, 540]},
        {"name": "B 鱼",   "pck": "mod_b72.pck", "appdata": "appdata_game_b", "port": 23456,
         "pos": [1040, 80], "res": [960, 540]},
        {"name": "C 玩家", "pck": "mod_c72.pck", "appdata": "appdata_game_c", "port": 34567,
         "pos": [40, 660], "res": [960, 540]},
        {"name": "D 玩家", "pck": "mod_d72.pck", "appdata": "appdata_game_d", "port": 34568,
         "pos": [1040, 660], "res": [960, 540]},
    ],
}

# 配色（深色现代）
BG = "#0b1220"
CARD = "#111c33"
CARD2 = "#16233d"
BORDER = "#22314f"
TEXT = "#e2e8f0"
MUTED = "#8ea0bd"
ACCENT = "#38bdf8"
ACCENT_DARK = "#0ea5e9"
GREEN = "#22c55e"
AMBER = "#fbbf24"
RED = "#f87171"
ROW_ALT = "#0f1a2e"
ROW_HI = "#123a2b"


# ---------------- 基础工具 ----------------
def run_hidden(args, timeout=15):
    if os.name == "nt":
        return subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                              creationflags=CREATE_NO_WINDOW)
    return subprocess.run(args, capture_output=True, text=True, timeout=timeout)


def bridge_call(port: int, payload: dict, timeout: float = 1.2) -> dict | None:
    sock = None
    try:
        sock = socket.socket()
        sock.settimeout(timeout)
        sock.connect(("127.0.0.1", port))
        sock.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        data = b""
        while b"\n" not in data:
            chunk = sock.recv(65536)
            if not chunk:
                break
            data += chunk
        return json.loads(data.split(b"\n")[0].decode("utf-8"))
    except Exception:
        return None
    finally:
        if sock:
            try:
                sock.close()
            except Exception:
                pass


def probe(port: int) -> dict | None:
    r = bridge_call(port, {"action": "mpprobe"}, 1.4)
    return (r or {}).get("mp") if r else None


def kill_all_games() -> None:
    try:
        run_hidden(["taskkill", "/F", "/IM", "Buckshot Roulette.exe"])
    except Exception:
        pass


# ---------------- 配置 ----------------
def load_config() -> dict:
    if os.path.exists(CONFIG_PATH):
        try:
            with open(CONFIG_PATH, encoding="utf-8") as f:
                cfg = json.load(f)
            for k, v in DEFAULT_CONFIG.items():
                cfg.setdefault(k, v)
            known = {str(i.get("name")) for i in cfg.get("instances", [])}
            for d in DEFAULT_CONFIG["instances"]:
                if d["name"] not in known:
                    cfg["instances"].append(dict(d))
            return cfg
        except Exception:
            pass
    save_config(DEFAULT_CONFIG)
    return json.loads(json.dumps(DEFAULT_CONFIG))


def save_config(cfg: dict) -> None:
    with open(CONFIG_PATH, "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)


# ---------------- 动作 ----------------
OPTIONS_REL = os.path.join("Godot", "app_userdata", "Buckshot Roulette", "buckshotroulette_options_12.shell")


def ensure_game_options(insts: list[dict], log=print) -> None:
    """优先沿用游戏自带设置：给缺少存档的新实例复制一份已有的选项文件（窗口化等设置随游戏走）。"""
    template = None
    for inst in insts:
        f = os.path.join(MOD, inst["appdata"], OPTIONS_REL)
        if os.path.exists(f):
            template = f
            break
    if not template:
        return
    for inst in insts:
        f = os.path.join(MOD, inst["appdata"], OPTIONS_REL)
        if not os.path.exists(f):
            try:
                os.makedirs(os.path.dirname(f), exist_ok=True)
                import shutil
                shutil.copyfile(template, f)
                log(f"{inst['name']}: 已复制游戏设置（窗口化）")
            except Exception as e:
                log(f"!! {inst['name']} 复制设置失败: {e}")


def launch_instances(cfg: dict, insts: list[dict], log=print):
    procs = {}
    kill_all_games()
    time.sleep(1.0)
    ensure_game_options(insts, log)
    for inst in insts:
        pck = os.path.join(WORK, inst["pck"])
        appdata = os.path.join(MOD, inst["appdata"])
        if not os.path.exists(pck):
            raise FileNotFoundError(pck)
        os.makedirs(appdata, exist_ok=True)
        env = dict(os.environ)
        env["APPDATA"] = appdata
        args = [cfg["game_exe"], "--main-pack", pck, "--windowed"]
        if inst.get("res"):
            args += ["--resolution", f"{inst['res'][0]}x{inst['res'][1]}"]
        if inst.get("pos"):
            args += ["--position", f"{inst['pos'][0]},{inst['pos'][1]}"]
        out = open(os.path.join(WORK, f"launcher_{inst['appdata']}_out.log"), "wb")
        err = open(os.path.join(WORK, f"launcher_{inst['appdata']}_err.log"), "wb")
        p = subprocess.Popen(args, cwd=RUN_DIR, env=env, stdout=out, stderr=err)
        procs[inst["name"]] = p
        log(f"启动 {inst['name']}（端口 {inst['port']}）")
        time.sleep(0.35)
    return procs


def auto_setup_flow(insts: list[dict], log=print, progress=None) -> bool:
    def step(msg):
        log(msg)
        if progress:
            progress(msg)

    ports = [i["port"] for i in insts]
    step("等待所有实例就绪…")
    deadline = time.time() + 45
    while time.time() < deadline:
        if all(probe(p) is not None for p in ports):
            break
        time.sleep(1.0)
    else:
        log("!! 有实例没就绪（窗口没起来或桥没监听）")
        return False

    for p in ports:
        if bridge_call(p, {"action": "mp_menu"}, 40) is None:
            log(f"!! [{p}] 进多人场景失败")
            return False
        time.sleep(2.5)
    if bridge_call(ports[0], {"action": "mp_local_host"}, 20) is None:
        log("!! 房主建房失败")
        return False
    time.sleep(2)
    for p in ports[1:]:
        if bridge_call(p, {"action": "mp_local_join"}, 30) is None:
            log(f"!! [{p}] 加入失败")
            return False
        time.sleep(2.2)
    if bridge_call(ports[0], {"action": "mp_start"}, 20) is None:
        log("!! 开始游戏失败")
        return False
    step("已开始，等待开场…")
    time.sleep(22)
    for p in ports:
        bridge_call(p, {"action": "mp_grab"}, 45)
    time.sleep(7)
    ok = True
    for p in ports:
        mp = probe(p)
        if not mp or not mp.get("in_match"):
            ok = False
            log(f"!! [{p}] 开局后不在对局里")
    log("开局完成" if ok else "开局完成（有实例状态异常）")
    return ok


# ---------------- CLI ----------------
def cli_main() -> None:
    cfg = load_config()
    argv = [a for a in sys.argv[1:] if a != "--cli"]
    if not argv:
        print("用法: launcher.py --cli state|start|setup|stop|volume [人数]")
        return
    cmd = argv[0]
    n = int(argv[1]) if len(argv) > 1 and argv[1].isdigit() else 3
    insts = cfg["instances"][:n]
    if cmd == "state":
        for i in insts:
            mp = probe(i["port"])
            if not mp:
                print(f"{i['name']} 未连接")
                continue
            me = mp.get("me") or {}
            print(f"{i['name']} 座位{me.get('socket')} {me.get('hp')}血 "
                  f"{'该我' if me.get('has_turn') else '等'} 玩家数={len(mp.get('players') or [])}")
    elif cmd == "start":
        launch_instances(cfg, insts)
        print("实例已启动")
    elif cmd == "setup":
        print("OK" if auto_setup_flow(insts) else "FAILED")
    elif cmd == "volume":
        v = max(0, min(100, int(argv[1]))) / 100.0 if len(argv) > 1 and argv[1].isdigit() else 0.8
        for i in insts:
            bridge_call(i["port"], {"action": "mp_volume", "value": v}, 2)
        print(f"已设置音量 {int(v * 100)}%")
    elif cmd == "stop":
        kill_all_games()
        print("已关闭")
    else:
        print("未知命令")


# ---------------- GUI ----------------
class Launcher(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("恶魔轮盘 · 本地联机开房器")
        self.geometry("1080x680")
        self.minsize(940, 560)
        self.configure(bg=BG)
        self.cfg = load_config()
        self.procs = {}
        self._busy = False
        self._vol_job = None
        self._q: "queue.Queue" = queue.Queue()
        self._last_snap = None
        self._worker = None
        self._stop_worker = False
        self.count_var = tk.IntVar(value=3)
        self._build_style()
        self._build_ui()
        self._start_worker()
        self.after(120, self._drain_queue)
        self.protocol("WM_DELETE_WINDOW", self.on_close)

    # -------- 样式 --------
    def _build_style(self):
        st = ttk.Style(self)
        try:
            st.theme_use("clam")
        except Exception:
            pass
        st.configure(".", background=BG, foreground=TEXT, font=("Microsoft YaHei UI", 10))
        st.configure("Card.TFrame", background=CARD)
        st.configure("Head.TLabel", background=BG, foreground=TEXT,
                     font=("Microsoft YaHei UI", 16, "bold"))
        st.configure("Sub.TLabel", background=BG, foreground=MUTED, font=("Microsoft YaHei UI", 9))
        st.configure("Card.TLabel", background=CARD, foreground=TEXT, font=("Microsoft YaHei UI", 10))
        st.configure("Muted.TLabel", background=CARD, foreground=MUTED, font=("Microsoft YaHei UI", 9))
        st.configure("Pill.TLabel", background=CARD2, foreground=GREEN,
                     font=("Microsoft YaHei UI", 9, "bold"), padding=(10, 4))
        # 人数按钮
        st.configure("Seg.TButton", background=CARD2, foreground=MUTED, borderwidth=0,
                     padding=(14, 7), font=("Microsoft YaHei UI", 10))
        st.map("Seg.TButton",
               background=[("active", "#1d2d4d")],
               foreground=[("active", TEXT)])
        st.configure("SegOn.TButton", background=ACCENT, foreground="#06263a", borderwidth=0,
                     padding=(14, 7), font=("Microsoft YaHei UI", 10, "bold"))
        st.map("SegOn.TButton", background=[("active", ACCENT_DARK)], foreground=[("active", "#06263a")])
        # 主按钮
        st.configure("Primary.TButton", background=ACCENT, foreground="#06263a", borderwidth=0,
                     padding=(18, 8), font=("Microsoft YaHei UI", 10, "bold"))
        st.map("Primary.TButton", background=[("active", ACCENT_DARK), ("disabled", "#334155")],
               foreground=[("disabled", "#64748b")])
        st.configure("Ghost.TButton", background=CARD2, foreground=TEXT, borderwidth=0,
                     padding=(14, 8), font=("Microsoft YaHei UI", 10))
        st.map("Ghost.TButton", background=[("active", "#1d2d4d"), ("disabled", "#1a2438")],
               foreground=[("disabled", "#64748b")])
        st.configure("Danger.TButton", background="#3a1d24", foreground="#fca5a5", borderwidth=0,
                     padding=(14, 8), font=("Microsoft YaHei UI", 10))
        st.map("Danger.TButton", background=[("active", "#4c2430")])
        # 表格
        st.configure("Treeview", background=CARD, fieldbackground=CARD, foreground=TEXT,
                     rowheight=32, borderwidth=0, font=("Microsoft YaHei UI", 10))
        st.configure("Treeview.Heading", background=CARD2, foreground=MUTED, borderwidth=0,
                     relief="flat", font=("Microsoft YaHei UI", 9, "bold"), padding=(6, 6))
        st.map("Treeview.Heading", background=[("active", CARD2)])
        st.map("Treeview", background=[("selected", "#1e3a5f")], foreground=[("selected", TEXT)])
        # 音量条
        st.configure("Vol.Horizontal.TScale", background=CARD, troughcolor=CARD2, borderwidth=0)

    # -------- 界面 --------
    def _build_ui(self):
        root = tk.Frame(self, bg=BG)
        root.pack(fill="both", expand=True, padx=18, pady=14)

        # 顶栏
        head = tk.Frame(root, bg=BG)
        head.pack(fill="x")
        left = tk.Frame(head, bg=BG)
        left.pack(side="left")
        tk.Label(left, text="🎲 恶魔轮盘 · 本地联机", bg=BG, fg=TEXT,
                 font=("Microsoft YaHei UI", 17, "bold")).pack(anchor="w")
        tk.Label(left, text="2–4 人本地联机 · 一键开房 · 实时状态", bg=BG, fg=MUTED,
                 font=("Microsoft YaHei UI", 9)).pack(anchor="w", pady=(2, 0))
        self.status_lbl = tk.Label(head, text="就绪", bg=CARD2, fg=GREEN,
                                   font=("Microsoft YaHei UI", 9, "bold"),
                                   padx=12, pady=5)
        self.status_lbl.pack(side="right", anchor="n", pady=(6, 0))

        # 控制条
        bar = tk.Frame(root, bg=CARD, highlightbackground=BORDER, highlightthickness=1)
        bar.pack(fill="x", pady=(14, 12))
        inner = tk.Frame(bar, bg=CARD)
        inner.pack(fill="x", padx=14, pady=12)

        tk.Label(inner, text="人数", bg=CARD, fg=MUTED,
                 font=("Microsoft YaHei UI", 9)).pack(side="left", padx=(0, 6))
        self.seg_btns = {}
        for n in (2, 3, 4):
            b = ttk.Button(inner, text=f"{n} 人", style="Seg.TButton",
                           command=lambda n=n: self.set_count(n))
            b.pack(side="left", padx=(0, 4))
            self.seg_btns[n] = b
        self._paint_segments()

        self.btn_start = ttk.Button(inner, text="▶  启动游戏", style="Primary.TButton",
                                    command=self.start_instances)
        self.btn_start.pack(side="left", padx=(18, 6))
        self.btn_setup = ttk.Button(inner, text="⚡  自动开局", style="Ghost.TButton",
                                    command=self.auto_setup)
        self.btn_setup.pack(side="left", padx=4)
        self.btn_stop = ttk.Button(inner, text="✖  关闭全部", style="Danger.TButton",
                                   command=self.stop_all)
        self.btn_stop.pack(side="right")

        # 状态表
        table_wrap = tk.Frame(root, bg=CARD, highlightbackground=BORDER, highlightthickness=1)
        table_wrap.pack(fill="both", expand=True)
        cols = ("name", "port", "state", "seat", "hp", "turn", "items")
        self.tree = ttk.Treeview(table_wrap, columns=cols, show="headings", height=6)
        heads = {"name": ("实例", 130), "port": ("端口", 70), "state": ("状态", 90),
                 "seat": ("座位", 60), "hp": ("血量", 60), "turn": ("回合", 90),
                 "items": ("道具", 420)}
        for c, (text, w) in heads.items():
            self.tree.heading(c, text=text)
            self.tree.column(c, width=w, anchor="center" if c != "items" else "w",
                             stretch=(c == "items"))
        self.tree.tag_configure("odd", background=ROW_ALT)
        self.tree.tag_configure("hi", background=ROW_HI, foreground="#86efac")
        self.tree.tag_configure("off", foreground="#64748b")
        vsb = ttk.Scrollbar(table_wrap, orient="vertical", command=self.tree.yview)
        self.tree.configure(yscrollcommand=vsb.set)
        self.tree.pack(side="left", fill="both", expand=True, padx=(6, 0), pady=6)
        vsb.pack(side="right", fill="y", pady=6)

        # 音量条
        vol = tk.Frame(root, bg=CARD, highlightbackground=BORDER, highlightthickness=1)
        vol.pack(fill="x", pady=(10, 10))
        vin = tk.Frame(vol, bg=CARD)
        vin.pack(fill="x", padx=14, pady=10)
        tk.Label(vin, text="🔊 总音量", bg=CARD, fg=TEXT,
                 font=("Microsoft YaHei UI", 10)).pack(side="left", padx=(0, 10))
        self.vol_var = tk.IntVar(value=80)
        self.vol_scale = ttk.Scale(vin, from_=0, to=100, orient="horizontal",
                                   variable=self.vol_var, style="Vol.Horizontal.TScale",
                                   command=self.on_volume_change)
        self.vol_scale.pack(side="left", fill="x", expand=True, padx=(0, 10))
        self.vol_lbl = tk.Label(vin, text="80%", bg=CARD, fg=ACCENT, width=5, anchor="e",
                                font=("Microsoft YaHei UI", 10, "bold"))
        self.vol_lbl.pack(side="left")

        # 日志
        log_wrap = tk.Frame(root, bg=BG)
        log_wrap.pack(fill="x")
        tk.Label(log_wrap, text="运行日志", bg=BG, fg=MUTED,
                 font=("Microsoft YaHei UI", 9)).pack(anchor="w", pady=(0, 4))
        self.log = tk.Text(log_wrap, height=6, bg=CARD, fg="#93c5fd", insertbackground=TEXT,
                           relief="flat", bd=0, font=("Consolas", 9), padx=10, pady=8,
                           highlightbackground=BORDER, highlightthickness=1)
        self.log.pack(fill="x")
        self.log.configure(state="disabled")

    # -------- 人数选择 --------
    def set_count(self, n: int):
        self.count_var.set(n)
        self._paint_segments()
        self.after(50, self._push_snapshot)   # 立即刷新一次（后台线程取数）

    def _paint_segments(self):
        for n, b in self.seg_btns.items():
            b.configure(style="SegOn.TButton" if n == self.count_var.get() else "Seg.TButton")

    def active_instances(self) -> list[dict]:
        return self.cfg["instances"][: self.count_var.get()]

    # -------- 日志 / 状态 --------
    def logmsg(self, text: str):
        self._q.put(("log", text))

    def _drain_queue(self):
        try:
            while True:
                kind, val = self._q.get_nowait()
                if kind == "log":
                    self._append_log(val)
                elif kind == "snap":
                    self._apply_snapshot(val)
                elif kind == "buttons":
                    self._apply_buttons(val)
                elif kind == "status":
                    self.status_lbl.configure(text=val[0], fg=val[1])
        except queue.Empty:
            pass
        self.after(120, self._drain_queue)

    def _append_log(self, text: str):
        self.log.configure(state="normal")
        self.log.insert("end", f"[{time.strftime('%H:%M:%S')}] {text}\n")
        self.log.see("end")
        self.log.configure(state="disabled")

    def _apply_buttons(self, state: str):
        if state == "busy":
            self.btn_start.configure(state="disabled")
            self.btn_setup.configure(state="disabled")
            self.btn_stop.configure(state="disabled")
        else:
            self.btn_start.configure(state="normal")
            self.btn_setup.configure(state="normal")
            self.btn_stop.configure(state="normal")

    def _apply_snapshot(self, snap: list):
        for row in self.tree.get_children():
            self.tree.delete(row)
        for i, row in enumerate(snap):
            tags = []
            if row["turn"] == "该我":
                tags.append("hi")
            elif row["state"] != "对局":
                tags.append("off")
            elif i % 2 == 1:
                tags.append("odd")
            self.tree.insert("", "end", values=(
                row["name"], row["port"], row["state"], row["seat"], row["hp"],
                row["turn"], row["items"]), tags=tuple(tags))

    # -------- 后台轮询 --------
    def _start_worker(self):
        self._stop_worker = False
        self._worker = threading.Thread(target=self._worker_loop, daemon=True)
        self._worker.start()

    def _push_snapshot(self):
        self._q.put(("snap", self._collect_snapshot()))

    def _collect_snapshot(self) -> list:
        insts = self.active_instances()
        out = []
        # 并发探测：每个端口一个短连接，最多 1.4s
        results = {}

        def one(inst):
            results[inst["name"]] = probe(inst["port"])

        threads = [threading.Thread(target=one, args=(i,), daemon=True) for i in insts]
        for t in threads:
            t.start()
        for t in threads:
            t.join(timeout=2.2)
        for inst in insts:
            mp = results.get(inst["name"])
            if not mp:
                out.append({"name": inst["name"], "port": inst["port"], "state": "未连接",
                            "seat": "-", "hp": "-", "turn": "-", "items": "-"})
                continue
            me = mp.get("me") or {}
            others = [p for p in (mp.get("players") or [])
                      if str(p.get("socket")) != str(me.get("socket"))]
            items = "、".join(f"{GAME_ITEM_NAMES.get(i.get('item_id'), i.get('item_id'))}(格{i.get('grid')})"
                              for i in (me.get("inventory_items") or [])) or "空"
            base = {"name": inst["name"], "port": inst["port"],
                    "state": "对局" if mp.get("in_match") else "菜单",
                    "seat": str(me.get("socket", "-")), "hp": str(me.get("hp", "-")),
                    "turn": "该我" if me.get("has_turn") else "等",
                    "items": items}
            if others:
                base["items"] += "  |  " + "、".join(
                    f"座位{o.get('socket')}:{o.get('hp')}血" for o in others)
            out.append(base)
        return out

    def _worker_loop(self):
        while not self._stop_worker:
            try:
                snap = self._collect_snapshot()
                if snap != self._last_snap:
                    self._last_snap = snap
                    self._q.put(("snap", snap))
            except Exception as e:
                self._q.put(("log", f"状态刷新出错: {e}"))
            time.sleep(1.2)

    # -------- 动作 --------
    def start_instances(self):
        if self._busy:
            return
        self._busy = True
        self._q.put(("buttons", "busy"))
        self._set_status("启动中…", AMBER)

        def work():
            try:
                self.procs = launch_instances(self.cfg, self.active_instances(), log=self.logmsg)
                self.logmsg("实例已启动，等待窗口就绪（约 15 秒），然后点「自动开局」")
            except FileNotFoundError as e:
                self.logmsg(f"!! 缺少文件: {e}")
            except Exception as e:
                self.logmsg(f"!! 启动失败: {e}")
            finally:
                self._busy = False
                self._q.put(("buttons", "idle"))
                self._set_status("就绪", GREEN)

        threading.Thread(target=work, daemon=True).start()

    def auto_setup(self):
        if self._busy:
            return
        self._busy = True
        self._q.put(("buttons", "busy"))
        self._set_status("自动开局中…", AMBER)

        def work():
            try:
                ok = auto_setup_flow(self.active_instances(), log=self.logmsg,
                                     progress=lambda m: self._set_status(m, AMBER))
                self.logmsg("✅ 开局完成" if ok else "⚠️ 开局有异常，看日志")
            except Exception as e:
                self.logmsg(f"!! 自动开局异常: {e}")
            finally:
                self._busy = False
                self._q.put(("buttons", "idle"))
                self._set_status("就绪", GREEN)

        threading.Thread(target=work, daemon=True).start()

    def stop_all(self):
        kill_all_games()
        self.logmsg("已关闭全部游戏实例")
        self._last_snap = None

    def _set_status(self, text, color):
        self._q.put(("status", (text, color)))

    # -------- 音量 --------
    def on_volume_change(self, _=None):
        try:
            v = int(float(self.vol_scale.get()))
        except Exception:
            return
        self.vol_lbl.configure(text=f"{v}%")
        if self._vol_job:
            try:
                self.after_cancel(self._vol_job)
            except Exception:
                pass
        self._vol_job = self.after(180, self.apply_volume)

    def apply_volume(self):
        try:
            v = max(0, min(100, int(self.vol_scale.get()))) / 100.0
        except Exception:
            return

        def send():
            for inst in self.active_instances():
                bridge_call(inst["port"], {"action": "mp_volume", "value": v}, 1.5)

        threading.Thread(target=send, daemon=True).start()

    def on_close(self):
        if messagebox.askyesno("退出", "是否同时关闭所有游戏实例？"):
            kill_all_games()
        self._stop_worker = True
        self.destroy()


if __name__ == "__main__":
    if "--cli" in sys.argv:
        cli_main()
    else:
        try:
            if os.name == "nt":
                import ctypes
                ctypes.windll.shcore.SetProcessDpiAwareness(1)
        except Exception:
            pass
        app = Launcher()
        app.mainloop()
