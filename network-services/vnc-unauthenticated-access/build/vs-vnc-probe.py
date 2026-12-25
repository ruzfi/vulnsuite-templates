#!/usr/bin/env python3
# Speaks RFB 3.8 to the VNC server on 127.0.0.1:5900 and prints one line per
# step: the security types the server offers, the desktop it hands out, a
# framebuffer read, and a pointer move that is checked against the X server.
# With no argument the client asks for security type 1 (None), whatever the
# server offered; with a password it uses type 2 (VNC Authentication).
import random
import socket
import struct
import subprocess
import sys

NAMES = {1: "None", 2: "VncAuth"}


def recv(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise EOFError("connection closed by the server")
        buf += chunk
    return buf


def des_response(password, challenge):
    key = password.encode()[:8].ljust(8, b"\0")
    key = bytes(int("{:08b}".format(b)[::-1], 2) for b in key)
    out = subprocess.run(
        ["openssl", "enc", "-des-ecb", "-nopad", "-provider", "legacy",
         "-provider", "default", "-K", key.hex()],
        input=challenge, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
    return out.stdout


def pointer():
    out = subprocess.run(["xdotool", "getmouselocation"], stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, check=True).stdout.decode()
    fields = dict(f.split(":") for f in out.split())
    return int(fields["x"]), int(fields["y"])


def main():
    password = sys.argv[1] if len(sys.argv) > 1 else None
    sock = socket.create_connection(("127.0.0.1", 5900), timeout=10)
    version = recv(sock, 12)
    print("version: " + version.decode().strip())
    sock.sendall(b"RFB 003.008\n")
    count = recv(sock, 1)[0]
    if count == 0:
        length = struct.unpack(">I", recv(sock, 4))[0]
        print("security types: none (" + recv(sock, length).decode(errors="replace") + ")")
        return 1
    types = list(recv(sock, count))
    print("security types: " + ", ".join(
        "{} ({})".format(t, NAMES.get(t, "other")) for t in types))

    if password is None:
        label = "none"
        sock.sendall(b"\x01")
    else:
        label = "vncauth"
        sock.sendall(b"\x02")
    try:
        if password is not None:
            sock.sendall(des_response(password, recv(sock, 16)))
        result = struct.unpack(">I", recv(sock, 4))[0]
    except EOFError as exc:
        print("{}: refused ({})".format(label, exc))
        return 0
    if result != 0:
        length = struct.unpack(">I", recv(sock, 4))[0]
        print("{}: refused ({})".format(label, recv(sock, length).decode(errors="replace")))
        return 0
    print("{}: accepted".format(label))

    sock.sendall(b"\x01")
    width, height = struct.unpack(">HH", recv(sock, 4))
    bpp = recv(sock, 16)[0]
    name = recv(sock, struct.unpack(">I", recv(sock, 4))[0]).decode(errors="replace")
    print("desktop: {}x{} {}".format(width, height, name))

    # SetEncodings: raw only, then a full (non-incremental) update of 16x16.
    sock.sendall(struct.pack(">BxHi", 2, 1, 0))
    sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, 16, 16))
    got = 0
    while got < 16 * 16 * bpp // 8:
        kind = recv(sock, 1)[0]
        if kind != 0:
            print("framebuffer: unexpected message type {}".format(kind))
            return 1
        rects = struct.unpack(">xH", recv(sock, 3))[0]
        for _ in range(rects):
            _, _, w, h, enc = struct.unpack(">HHHHi", recv(sock, 12))
            if enc != 0:
                print("framebuffer: unexpected encoding {}".format(enc))
                return 1
            got += len(recv(sock, w * h * bpp // 8))
    print("framebuffer: 16x16 region read ({} bits per pixel)".format(bpp))

    before = pointer()
    while True:
        x, y = random.randint(32, width - 32), random.randint(32, height - 32)
        if (x, y) != before:
            break
    sock.sendall(struct.pack(">BBHH", 5, 0, x, y))
    # A second update request is answered only after the pointer event before
    # it has been processed, so no sleep is needed.
    sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, 1, 1))
    recv(sock, 1)
    after = pointer()
    if after == (x, y):
        print("pointer: moved by the client (confirmed by the X server)")
    else:
        print("pointer: not moved (asked for {},{}, X server reports {},{})".format(
            x, y, after[0], after[1]))
        return 1
    sock.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
