"""setup_mp3.py — 三人本地局：A 房主(12345) + B 鱼(23456) + C 第三玩家(34567)。"""
from __future__ import annotations

import json
import socket
import sys
import time

PORTS = [12345, 23456, 34567]


def call(port: int, payload: dict, timeout: float = 40.0) -> dict:
    last = None
    for _ in range(8):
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
        except Exception as exc:
            last = exc
            time.sleep(1.0)
    raise SystemExit(f"[{port}] bridge 连不上: {last}")


def summary(port: int) -> str:
    mp = call(port, {"action": "mpprobe"}).get("mp", {})
    if not mp.get("in_match"):
        return f"[{port}] 不在对局"
    me = mp.get("me", {})
    players = mp.get("players", [])
    others = [p for p in players if str(p.get("socket")) != str(me.get("socket"))]
    return (
        f"[{port}] 座位{me.get('socket')} {me.get('hp')}血 {'该我' if me.get('has_turn') else '等'} "
        f"cur_turn={mp.get('current_turn_socket')} 玩家数={len(players)} "
        f"我道具{me.get('inventory_items')} | 其他{[(o.get('socket'), o.get('hp')) for o in others]}"
    )


def main() -> None:
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 3
    ports = PORTS[:n]
    print("进多人场景...")
    for p in ports:
        call(p, {"action": "mp_menu"})
        time.sleep(3)
    time.sleep(2)
    print("A 主持...")
    call(ports[0], {"action": "mp_local_host"})
    time.sleep(2)
    for p in ports[1:]:
        print(f"{p} 加入...")
        call(p, {"action": "mp_local_join"})
        time.sleep(2.5)
    print("A 开局...")
    call(ports[0], {"action": "mp_start"})
    time.sleep(25)
    print("各自拿道具...")
    for p in ports:
        try:
            call(p, {"action": "mp_grab"}, timeout=45)
        except SystemExit as exc:
            print("grab fail", p, exc)
    time.sleep(10)
    for i, p in enumerate(ports):
        print(chr(ord('A') + i) + ":", summary(p))


if __name__ == "__main__":
    main()
