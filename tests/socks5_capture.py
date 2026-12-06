#!/usr/bin/env python3
import argparse
import socket
import struct


def recv_exact(conn, size):
    data = b""
    while len(data) < size:
        chunk = conn.recv(size - len(data))
        if not chunk:
            raise RuntimeError("connection closed")
        data += chunk
    return data


def handle_auth(conn, expected_user, expected_pass):
    header = recv_exact(conn, 2)
    version, methods_len = header[0], header[1]
    methods = recv_exact(conn, methods_len)

    if expected_user is not None:
        if version != 5 or 2 not in methods:
            conn.sendall(b"\x05\xff")
            raise RuntimeError("client did not offer username/password auth")
        conn.sendall(b"\x05\x02")

        auth_ver = recv_exact(conn, 1)[0]
        if auth_ver != 1:
            conn.sendall(b"\x01\x01")
            raise RuntimeError("unsupported auth version")
        ulen = recv_exact(conn, 1)[0]
        username = recv_exact(conn, ulen)
        plen = recv_exact(conn, 1)[0]
        password = recv_exact(conn, plen)

        if username == expected_user.encode("utf-8") and password == expected_pass.encode("utf-8"):
            conn.sendall(b"\x01\x00")
        else:
            conn.sendall(b"\x01\x01")
            raise RuntimeError("authentication failed")
    else:
        if version != 5 or 0 not in methods:
            raise RuntimeError("unsupported greeting")
        conn.sendall(b"\x05\x00")


def main():
    parser = argparse.ArgumentParser(description="Minimal SOCKS5 capture server for tests")
    parser.add_argument("port", nargs="?", type=int, default=18080, help="Port to listen on (default: 18080)")
    parser.add_argument("--auth", default=None, help="Optional user:pass to require RFC 1929 authentication")
    args = parser.parse_args()

    expected_user = None
    expected_pass = None
    if args.auth is not None:
        if ":" not in args.auth:
            raise ValueError("--auth must be in user:pass format")
        expected_user, expected_pass = args.auth.split(":", 1)

    host = "127.0.0.1"
    port = args.port

    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind((host, port))
    server.listen(1)
    print(f"listening {host}:{port}", flush=True)

    conn, _ = server.accept()
    with conn:
        handle_auth(conn, expected_user, expected_pass)

        req = recv_exact(conn, 4)
        version, command, _, atyp = req
        if version != 5 or command != 1:
            raise RuntimeError("unsupported request")

        if atyp == 1:
            dst = socket.inet_ntop(socket.AF_INET, recv_exact(conn, 4))
        elif atyp == 3:
            length = recv_exact(conn, 1)[0]
            dst = recv_exact(conn, length).decode("utf-8", "replace")
        elif atyp == 4:
            dst = socket.inet_ntop(socket.AF_INET6, recv_exact(conn, 16))
        else:
            raise RuntimeError("unsupported address type")

        dst_port = struct.unpack("!H", recv_exact(conn, 2))[0]
        print(f"captured {dst}:{dst_port}", flush=True)
        conn.sendall(b"\x05\x00\x00\x01\x00\x00\x00\x00\x00\x00")

    server.close()


if __name__ == "__main__":
    main()
