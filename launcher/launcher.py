#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
恶魔轮盘 · 本地联机开房器（桌面版 v2）
功能：
  1. 选 2/3 人局，一键启动所有游戏实例（各自独立 APPDATA / 独立桥端口 / 自动排窗口）
  2. 一键自动开局（进多人 → 房主建房 → 其他人加入 → 开始 → 自动拿道具），带失败检测
  3. 实时状态表：座位 / 血量 / 回合 / 道具 / 其他人
  4. 一键全部关闭
用法：
  pythonw launcher.py            # 图形界面
  python launcher.py --cli state|start|setup|stop [人数]
配置：launcher_config.json（首次运行自动生成）
"""
from __future__ import annotations

import json
import os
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


def run_hidden(args, timeout=15):
    """跑命令但不弹黑框（Windows CREATE_NO_WINDOW）。"""
    return subprocess.run(args, capture_output=True, text=True,
                          timeout=timeout, creationflags=CREATE_NO_WINDOW)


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
        {"name": "D 玩家", "pck": "mod_d72.pck", "appdata": "appdata_game_d", "port": 45678,
         "pos": [1040, 660], "res": [960, 540]},
    ],
}


# ---------------- config ----------------
def load_config() -> dict:
    if os.path.exists(CONFIG_PATH):
        try:
            with open(CONFIG_PATH, encoding="utf-8") as f:
                cfg = json.load(f)
            for k, v in DEFAULT_CONFIG.items():
                cfg.setdefault(k, v)
            # 老配置里没有的实例自动补上（比如后来新增的第 4 人）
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


# ---------------- bridge ----------------
def bridge_call(port: int, payload: dict, timeout: float = 8.0) -> dict | None:
    try:
        s = socket.socket()
        s.settimeout(timeout)
        s.connect(("127.0.0.1", port))
        s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        data = b""
        while b"\n" not in data:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
        s.close()
        return json.loads(data.split(b"\n")[0].decode("utf-8"))
    except Exception:
        return None


def probe(port: int) -> dict | None:
    r = bridge_call(port, {"action": "mpprobe"}, 4)
    return (r or {}).get("mp") if r else None


def kill_all_games() -> None:
    try:
        run_hidden(["taskkill", "/F", "/IM", "Buckshot Roulette.exe"])
    except Exception:
        pass


def launch_instances(cfg: dict, insts: list[dict], log=print) -> dict[str, subprocess.Popen]:
    procs: dict[str, subprocess.Popen] = {}
    kill_all_games()
    time.sleep(1.2)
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
        log(f"启动 {inst['name']}（pid={p.pid} 桥端口={inst['port']}）")
        time.sleep(0.6)
    return procs


def wait_bridges(insts: list[dict], timeout: float = 45.0) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        if all(probe(i["port"]) is not None for i in insts):
            return True
        time.sleep(1.5)
    return False


def auto_setup_flow(insts: list[dict], log=print, progress=None) -> bool:
    def step(msg):
        log(msg)
        if progress:
            progress(msg)
    ports = [i["port"] for i in insts]
    step("等待所有桥就绪…")
    if not wait_bridges(insts, 45):
        log("!! 有实例桥没起来（可能某实例启动失败）")
        return False
    for p in ports:
        if bridge_call(p, {"action": "mp_menu"}, 40) is None:
            log(f"!! [{p}] 进多人场景失败"); return False
        time.sleep(3)
    if bridge_call(ports[0], {"action": "mp_local_host"}, 20) is None:
        log("!! 房主建房失败"); return False
    time.sleep(2)
    for p in ports[1:]:
        if bridge_call(p, {"action": "mp_local_join"}, 30) is None:
            log(f"!! [{p}] 加入失败"); return False
        time.sleep(2.5)
    if bridge_call(ports[0], {"action": "mp_start"}, 20) is None:
        log("!! 开始游戏失败"); return False
    step("已开始，等待开场…")
    time.sleep(24)
    for p in ports:
        bridge_call(p, {"action": "mp_grab"}, 45)
    time.sleep(8)
    # 校验：三人都应在对局里
    ok = True
    for p in ports:
        mp = probe(p)
        if not mp or not mp.get("in_match"):
            ok = False
            log(f"!! [{p}] 开局后不在对局里")
    log("开局完成" if ok else "开局完成（有实例状态异常，见上）")
    return ok


# ---------------- CLI ----------------
def cli_main() -> None:
    cfg = load_config()
    argv = [a for a in sys.argv[1:] if a != "--cli"]
    if not argv:
        print("用法: launcher.py --cli state|start|setup|stop [人数]")
        return
    cmd = argv[0]
    n = int(argv[1]) if len(argv) > 1 else 3
    insts = cfg["instances"][:n]
    if cmd == "state":
        for i in insts:
            mp = probe(i["port"])
            if not mp:
                print(f"{i['name']} 未连接"); continue
            me = mp.get("me") or {}
            print(f"{i['name']} 座位{me.get('socket')} {me.get('hp')}血 "
                  f"{'该我' if me.get('has_turn') else '等'} "
                  f"cur_turn={mp.get('current_turn_socket')} 玩家数={len(mp.get('players') or [])}")
    elif cmd == "start":
        launch_instances(cfg, insts)
        print("实例已启动")
    elif cmd == "setup":
        ok = auto_setup_flow(insts)
        print("OK" if ok else "FAILED")
    elif cmd == "volume":
        v = max(0, min(100, int(argv[1]))) / 100.0 if len(argv) > 1 else 0.8
        for i in insts:
            bridge_call(i["port"], {"action": "mp_volume", "value": v}, 3)
        print(f"已设置音量 {int(v*100)}%（{len(insts)} 个实例）")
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
        self.geometry("1000x640")
        self.cfg = load_config()
        self.procs: dict[str, subprocess.Popen] = {}
        self._refresh_job = None
        self._busy = False
        self.build_ui()
        self.after(1000, self.refresh_status)

    def build_ui(self):
        top = ttk.Frame(self, padding=10)
        top.pack(fill="x")
        ttk.Label(top, text="玩家数:").pack(side="left")
        self.count_var = tk.IntVar(value=3)
        for n in (2, 3, 4):
            ttk.Radiobutton(top, text=f"{n} 人", value=n, variable=self.count_var).pack(side="left", padx=4)
        self.btn_start = ttk.Button(top, text="▶ 启动游戏", command=self.start_instances)
        self.btn_start.pack(side="left", padx=(16, 6))
        self.btn_setup = ttk.Button(top, text="⚡ 自动开局", command=self.auto_setup)
        self.btn_setup.pack(side="left", padx=6)
        ttk.Button(top, text="🔄 刷新", command=self.refresh_status).pack(side="left", padx=6)
        ttk.Button(top, text="✖ 关闭全部", command=self.stop_all).pack(side="left", padx=6)
        self.status_lbl = ttk.Label(top, text="就绪", foreground="#006600")
        self.status_lbl.pack(side="right")

        vol_row = ttk.Frame(self, padding=(10, 0, 10, 6))
        vol_row.pack(fill="x")
        ttk.Label(vol_row, text="总音量:").pack(side="left")
        self.vol_var = tk.IntVar(value=80)
        self.vol_scale = ttk.Scale(vol_row, from_=0, to=100, orient="horizontal",
                                   variable=self.vol_var, command=self.on_volume_change)
        self.vol_scale.pack(side="left", fill="x", expand=True, padx=8)
        self.vol_lbl = ttk.Label(vol_row, text="80%")
        self.vol_lbl.pack(side="left")

        cols = ("name", "port", "proc", "scene", "seat", "hp", "turn", "items", "others")
        self.tree = ttk.Treeview(self, columns=cols, show="headings", height=9)
        heads = {"name": ("实例", 100), "port": ("桥端口", 65), "proc": ("进程", 55),
                 "scene": ("场景", 55), "seat": ("座位", 50), "hp": ("血量", 50),
                 "turn": ("回合", 60), "items": ("道具", 280), "others": ("其他人", 220)}
        for c, (text, w) in heads.items():
            self.tree.heading(c, text=text)
            self.tree.column(c, width=w, anchor="center")
        self.tree.pack(fill="both", expand=True, padx=10, pady=8)

        self.log = tk.Text(self, height=10, bg="#101010", fg="#7f7")
        self.log.pack(fill="both", expand=False, padx=10, pady=(0, 10))

    # 线程安全日志
    def logmsg(self, text: str):
        self.after(0, self._logmsg_ui, text)

    def _logmsg_ui(self, text: str):
        self.log.insert("end", f"[{time.strftime('%H:%M:%S')}] {text}\n")
        self.log.see("end")

    def active_instances(self) -> list[dict]:
        return self.cfg["instances"][: self.count_var.get()]

    def start_instances(self):
        if self._busy:
            return
        self._busy = True
        self.btn_start.config(state="disabled")
        try:
            self.status_lbl.config(text="启动中…")
            self.procs = launch_instances(self.cfg, self.active_instances(), log=self.logmsg)
            self.logmsg("实例已启动，18 秒后可点「自动开局」")
        except FileNotFoundError as e:
            messagebox.showerror("缺少文件", str(e)); self.logmsg(f"!! 缺少文件: {e}")
        except Exception as e:
            messagebox.showerror("启动失败", str(e)); self.logmsg(f"!! 启动失败: {e}")
        finally:
            self._busy = False
            self.btn_start.config(state="normal")
            self.status_lbl.config(text="就绪")
            self.refresh_status()

    def auto_setup(self):
        if self._busy:
            return
        self._busy = True
        self.btn_setup.config(state="disabled")
        self.status_lbl.config(text="自动开局中…")

        def work():
            try:
                ok = auto_setup_flow(self.active_instances(), log=self.logmsg,
                                     progress=lambda m: self.status_lbl.config(text=m))
                self.logmsg("✅ 开局完成" if ok else "⚠️ 开局有异常，看日志")
            except Exception as e:
                self.logmsg(f"!! 自动开局异常: {e}")
            finally:
                self._busy = False
                self.after(0, lambda: (self.btn_setup.config(state="normal"),
                                       self.status_lbl.config(text="就绪"),
                                       self.refresh_status()))

        threading.Thread(target=work, daemon=True).start()

    def on_volume_change(self, _=None):
        try:
            v = int(float(self.vol_scale.get()))
        except Exception:
            return
        self.vol_lbl.config(text=f"{v}%")
        if getattr(self, "_vol_job", None):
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
        for inst in self.active_instances():
            bridge_call(inst["port"], {"action": "mp_volume", "value": v}, 3)
        self.logmsg(f"音量 → {int(v * 100)}%（已应用到 {len(self.active_instances())} 个实例）")

    def stop_all(self):
        kill_all_games()
        self.procs.clear()
        self.logmsg("已关闭全部游戏实例")
        self.refresh_status()

    def refresh_status(self):
        if self._refresh_job:
            try:
                self.after_cancel(self._refresh_job)
            except Exception:
                pass
            self._refresh_job = None
        for row in self.tree.get_children():
            self.tree.delete(row)
        try:
            out = run_hidden(["tasklist", "/FI", "IMAGENAME eq Buckshot Roulette.exe"]).stdout.lower()
        except Exception:
            out = ""
        alive = out.count("buckshot roulette.exe")
        for inst in self.active_instances():
            mp = probe(inst["port"])
            if not mp:
                self.tree.insert("", "end", values=(inst["name"], inst["port"],
                                                    "运行" if alive else "无", "未连接",
                                                    "-", "-", "-", "-", "-"))
                continue
            me = mp.get("me") or {}
            others = [p for p in (mp.get("players") or [])
                      if str(p.get("socket")) != str(me.get("socket"))]
            items = "、".join(f"{GAME_ITEM_NAMES.get(i.get('item_id'), i.get('item_id'))}(格{i.get('grid')})"
                              for i in (me.get("inventory_items") or [])) or "空"
            self.tree.insert("", "end", values=(
                inst["name"], inst["port"], "运行" if alive else "无",
                "对局" if mp.get("in_match") else "菜单",
                me.get("socket", "-"), me.get("hp", "-"),
                "该我" if me.get("has_turn") else "等", items,
                "、".join(f"座位{o.get('socket')}:{o.get('hp')}血" for o in others)))
        self.status_lbl.config(text=time.strftime("已刷新 %H:%M:%S"))
        self._refresh_job = self.after(3000, self.refresh_status)

    def on_close(self):
        if messagebox.askyesno("退出", "是否同时关闭所有游戏实例？"):
            kill_all_games()
        self.destroy()


if __name__ == "__main__":
    if "--cli" in sys.argv:
        cli_main()
    else:
        app = Launcher()
        app.protocol("WM_DELETE_WINDOW", app.on_close)
        app.mainloop()
