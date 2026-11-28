#!/usr/bin/env python3
"""Exercise rule revocation with real conntrack in disposable Docker containers.

Run: python3 packer/workspace-vm/test-firewall.py
Requires Docker with IPv6 bridge networking and NET_ADMIN in the test container.
"""

import http.client
import json
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import uuid


SERVER = '''import http.server, socket, threading
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"ok")
    def log_message(self, *args): pass
class IPv6Server(http.server.ThreadingHTTPServer):
    address_family = socket.AF_INET6
for port in (18080, 18081):
    server = IPv6Server(("::", port), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp.bind(("0.0.0.0", 18083))
while True:
    data, address = udp.recvfrom(4096)
    udp.sendto(data, address)
'''

SESSION = '''import http.client, socket, sys
connection = http.client.HTTPConnection(sys.argv[1], int(sys.argv[2]), timeout=2)
for line in sys.stdin:
    try:
        connection.request("GET", "/")
        response = connection.getresponse()
        assert response.read() == b"ok"
        print("OK", flush=True)
    except (TimeoutError, ConnectionError):
        print("BLOCKED", flush=True)
'''


def docker(*args, data=None):
    return subprocess.run(
        ["docker", *args], input=data, text=True, check=True, capture_output=True
    ).stdout.strip()


def put(container, path, content):
    docker(
        "exec", "-i", container, "python", "-c",
        "from pathlib import Path; import sys; p=Path(sys.argv[1]); "
        "p.parent.mkdir(parents=True, exist_ok=True); p.write_text(sys.stdin.read())",
        path, data=content,
    )


def get(connection):
    connection.request("GET", "/")
    response = connection.getresponse()
    assert response.status == 200 and response.read() == b"ok"


def session(container, address, port):
    return subprocess.Popen(
        ["docker", "exec", "-i", container, "python", "-u", "-c", SESSION,
         address, str(port)],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
    )


def check_session(process, expected):
    process.stdin.write("request\n")
    process.stdin.flush()
    actual = process.stdout.readline().strip()
    assert actual == expected, (actual, expected)


def main():
    suffix = uuid.uuid4().hex[:12]
    network = "firewall-test-" + suffix
    server = "firewall-server-" + suffix
    peer = "firewall-peer-" + suffix
    image = "workspaced-firewall-test:local"
    setup = Path(__file__).with_name("setup.sh").read_text()
    strict = setup.split("cat > /etc/nftables.conf <<'NFT'\n", 1)[1].split("\nNFT\n", 1)[0]
    assert "ct state established,related ct direction reply accept" in strict
    legacy = strict.replace("ct state established,related ct direction reply accept",
                            "ct state established,related accept")
    sessions = []
    connections = []
    udp = None
    try:
        with tempfile.TemporaryDirectory(prefix="firewall-test-") as directory:
            build = Path(directory)
            (build / "server.py").write_text(SERVER)
            (build / "Dockerfile").write_text(
                "FROM python:3.12-alpine\nRUN apk add --no-cache nftables\n"
                "COPY server.py /server.py\nCMD [\"python\",\"/server.py\"]\n"
            )
            subprocess.run(["docker", "build", "-q", "-t", image, directory], check=True)
        docker("network", "create", "--ipv6", "--subnet",
               "fd73:" + suffix[:4] + ":" + suffix[4:8] + "::/64", network)
        docker("run", "-d", "--name", peer, "--network", network, image)
        docker("run", "-d", "--name", server, "--network", network,
               "--cap-add", "NET_ADMIN", "-p", "127.0.0.1::18080",
               "-p", "127.0.0.1::18081", "-p", "127.0.0.1::18083/udp", image)
        ports = {port: int(docker("port", server, port).rsplit(":", 1)[1])
                 for port in ("18080/tcp", "18081/tcp", "18083/udp")}
        address6 = next(iter(json.loads(docker("inspect", server))[0]
                             ["NetworkSettings"]["Networks"].values()))["GlobalIPv6Address"]
        assert address6
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", ports["18080/tcp"]), timeout=1):
                    break
            except OSError:
                time.sleep(0.1)
        else:
            raise AssertionError("test server did not start")
        put(server, "/etc/nftables.conf", legacy)
        put(server, "/var/lib/workspaced/firewall.d/rules.nft",
            "tcp dport { 18080, 18081 } accept\nudp dport 18083 accept\n")
        docker("exec", server, "nft", "-f", "/etc/nftables.conf")
        browser = http.client.HTTPConnection("127.0.0.1", ports["18080/tcp"], timeout=2)
        other = http.client.HTTPConnection("127.0.0.1", ports["18081/tcp"], timeout=2)
        connections.extend((browser, other))
        get(browser)
        get(other)
        assert browser.sock is not None
        udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        udp.settimeout(2)
        udp.connect(("127.0.0.1", ports["18083/udp"]))
        udp.send(b"before")
        assert udp.recv(1024) == b"before"
        inbound6 = session(peer, address6, 18080)
        outbound = session(server, peer, 18080)
        sessions.extend((inbound6, outbound))
        check_session(inbound6, "OK")
        check_session(outbound, "OK")
        put(server, "/var/lib/workspaced/firewall.d/rules.nft", "tcp dport 18081 accept\n")
        docker("exec", server, "nft", "-f", "/etc/nftables.conf")
        get(browser)
        check_session(inbound6, "OK")
        udp.send(b"legacy")
        assert udp.recv(1024) == b"legacy"
        print("Reproduced: legacy policy keeps removed TCP/UDP rules reachable on existing sessions.")
        put(server, "/etc/nftables.conf", strict)
        docker("exec", server, "nft", "-c", "-f", "/etc/nftables.conf")
        docker("exec", server, "nft", "-f", "/etc/nftables.conf")
        try:
            get(browser)
        except (TimeoutError, ConnectionError):
            pass
        else:
            raise AssertionError("removed TCP rule still permits the existing browser connection")
        check_session(inbound6, "BLOCKED")
        udp.send(b"after")
        try:
            udp.recv(1024)
        except TimeoutError:
            pass
        else:
            raise AssertionError("removed UDP rule still permits the existing session")
        get(other)
        check_session(outbound, "OK")
        new_outbound = session(server, peer, 18080)
        sessions.append(new_outbound)
        check_session(new_outbound, "OK")
        new_browser = http.client.HTTPConnection("127.0.0.1", ports["18080/tcp"], timeout=2)
        connections.append(new_browser)
        try:
            get(new_browser)
        except (TimeoutError, ConnectionError):
            pass
        else:
            raise AssertionError("removed TCP rule still permits new connections")
        print("Passed: removed rules block existing IPv4/IPv6 TCP and UDP sessions.")
        print("Passed: other allowed ports and existing/new outbound connections still work.")
    finally:
        for connection in connections:
            connection.close()
        if udp:
            udp.close()
        for process in sessions:
            process.stdin.close()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.terminate()
                process.wait(timeout=5)
        for container in (server, peer):
            subprocess.run(["docker", "rm", "-f", container], capture_output=True)
        subprocess.run(["docker", "network", "rm", network], capture_output=True)


if __name__ == "__main__":
    main()
