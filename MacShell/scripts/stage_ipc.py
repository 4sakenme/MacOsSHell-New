#!/usr/bin/env python3
import os
import socket
import sys

SOCK = "/tmp/macnux_stage.sock"
if len(sys.argv) < 2 or not os.path.exists(SOCK):
    sys.exit(1)

cmd = " ".join(sys.argv[1:]).strip() + "\n"
try:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(0.4)
        s.connect(SOCK)
        s.sendall(cmd.encode("utf-8"))
        data = s.recv(65536).decode("utf-8", errors="replace").strip()
        if data:
            print(data)
except Exception:
    sys.exit(1)
