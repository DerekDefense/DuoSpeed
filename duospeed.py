#!/usr/bin/env python3
"""DuoSpeed sender: sends UDP and TCP test traffic to the DuoSpeed app. Linux, no root. Ctrl-C ends it."""
import fcntl, ipaddress, json, os, select, socket, struct, time

PORT, SIZE, MAX_MBPS, MAX_SECONDS, SEGMENTS, FPS = 48123, 1408, 3000, 65, 45, 120
HEADER = struct.Struct("!4sIQQ")  # magic, test id, sequence, sender time in ns


def say(text):
    print(time.strftime("%H:%M:%S"), text, flush=True)


def private(ip):
    a = ipaddress.ip_address(ip)
    return a.is_private or a.is_link_local


def addresses():
    found = []
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        for _, name in socket.if_nameindex():
            try:
                packed = fcntl.ioctl(s, 0x8915, struct.pack("256s", name.encode()[:15]))  # SIOCGIFADDR
                found.append((name, socket.inet_ntoa(packed[20:24])))
            except OSError:
                pass
    return found


def link(peer):
    """The interface that reaches this peer, its speed in Mbps and whether it is wireless."""
    name, speed = None, None
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect((peer, 9))
            local = s.getsockname()[0]
        name = next((n for n, ip in addresses() if ip == local), None)
        with open(f"/sys/class/net/{name}/speed") as f:
            speed = int(f.read())
    except (OSError, ValueError):
        pass
    wireless = name is not None and any(os.path.exists(f"/sys/class/net/{name}/{x}") for x in ("wireless", "phy80211"))
    return {"interface": name, "speed": speed if speed and speed > 0 else None, "wireless": wireless}


class Server:
    def __init__(self):
        self.udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.udp.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 8 << 20)
        self.udp.bind(("0.0.0.0", PORT))
        self.tcp = socket.socket()
        self.tcp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.tcp.bind(("0.0.0.0", PORT))
        self.tcp.listen(2)
        self.gso = self.segment(SIZE)
        self.buffer = bytearray(SIZE * SEGMENTS)
        self.done = []  # tests already run, so that a repeated request does not run one again

    def segment(self, size):
        try:
            self.udp.setsockopt(17, 103, size)  # SOL_UDP, UDP_SEGMENT
            return True
        except OSError:
            return False

    def reply(self, message, to):
        try:
            self.udp.sendto(json.dumps(message).encode(), to)
        except OSError:
            pass

    def receive(self):
        try:
            data, sender = self.udp.recvfrom(2048, socket.MSG_DONTWAIT)
            message = json.loads(data) if private(sender[0]) else None
            return (message if isinstance(message, dict) else {}), sender
        except BlockingIOError:
            return None, None
        except (OSError, ValueError):
            return {}, None

    def run(self):
        while True:
            ready, _, _ = select.select([self.udp, self.tcp], [], [], 1)
            if self.tcp in ready:
                self.download()
            if self.udp in ready:
                message, sender = self.receive()
                if not message:
                    continue
                if "hello" in message:
                    self.reply({"hello": True, **link(sender[0])}, sender)
                elif "mbps" in message and (sender, message.get("id")) not in self.done:
                    self.done = self.done[-20:] + [(sender, message.get("id"))]
                    try:
                        self.test(message, sender)
                    except (KeyError, TypeError, ValueError, OverflowError, struct.error):
                        say("Ignored a request that made no sense")

    def test(self, request, to):
        ident = int(request["id"]) & 0xFFFFFFFF
        mbps = min(max(float(request["mbps"]), 1), MAX_MBPS)
        seconds = min(max(float(request["seconds"]), 0.1), MAX_SECONDS)
        game = request.get("pattern") == "game"
        rate = mbps * 1e6 / 8  # bytes a second
        pace = max(800, 1.25 * mbps) * 1e6 / 8 if game else rate
        chunk = 32 if game else 8  # each batch has its own time to leave, against the start of the test
        view = memoryview(self.buffer)
        sent = errors = planned = frame = in_frame = frame_size = 0
        start = heard = polled = time.monotonic_ns()
        end = start + int(seconds * 1e9)
        stopped = ""
        while not stopped:
            if game:
                if in_frame >= frame_size:
                    total = round(rate * (frame + 1) / FPS / SIZE)
                    frame_size, in_frame, planned = total - planned, 0, total
                    frame += 1
                    if not frame_size:
                        continue
                count = min(chunk, frame_size - in_frame)
                due = start + int(((frame - 1) / FPS + in_frame * SIZE / pace) * 1e9)
            else:
                count = chunk
                due = start + int(planned * SIZE / rate * 1e9)
            if due >= end:
                break
            now = time.monotonic_ns()
            while now < due:
                if due - now > 1_000_000:
                    time.sleep((due - now - 500_000) / 1e9)
                now = time.monotonic_ns()
            if now >= end:
                break
            if now - polled > 20_000_000:
                polled = now
                while True:
                    message, sender = self.receive()
                    if message is None:
                        break
                    if sender == to and message.get("keep") == ident:
                        heard = now
                    elif sender == to and message.get("stop") == ident:
                        stopped = ", stopped by the app"
                    elif sender and "hello" in message:
                        self.reply({"hello": True, **link(sender[0])}, sender)
                if now - heard > 1_500_000_000:
                    stopped = ", stopped: the app went quiet"
            for i in range(count):
                HEADER.pack_into(self.buffer, i * SIZE, b"DSPD", ident, sent + i, now)
            try:
                if self.gso:
                    self.udp.sendto(view[: count * SIZE], to)
                    sent += count
                else:
                    for i in range(count):
                        self.udp.sendto(view[i * SIZE : (i + 1) * SIZE], to)
                        sent += 1
            except OSError as e:
                errors += 1
                if self.gso and e.errno in (5, 22, 92, 95):  # this network card can't take segments
                    self.gso = False
                    self.segment(0)
                elif errors > 1000 and not sent:
                    stopped = f", stopped: {e.strerror}"
            if game:
                in_frame += count
            else:
                planned += count
        elapsed = (time.monotonic_ns() - start) / 1e9
        if not stopped:
            elapsed = max(elapsed, seconds)
        real = sent * SIZE * 8 / elapsed / 1e6
        summary = {"summary": ident, "sent": sent, "mbps": round(real, 1), "seconds": round(elapsed, 3),
                   "errors": errors, **link(to[0])}
        for _ in range(5):
            self.reply(summary, to)
            time.sleep(0.02)
        say(f"{'game' if game else 'steady'} {mbps:.0f} Mbps: sent {real:.0f} Mbps, {sent} packets, "
            f"{errors} send errors{stopped}")

    def download(self):
        client, peer = self.tcp.accept()
        total, began = 0, time.monotonic()
        try:
            with client:
                if not private(peer[0]):
                    return
                client.settimeout(2)
                seconds = min(max(float(json.loads(client.recv(200))["tcp"]), 0.1), MAX_SECONDS)
                data = bytes(256 * 1024)
                began = time.monotonic()
                while time.monotonic() - began < seconds:
                    total += client.send(data)
        except (OSError, ValueError, KeyError, TypeError):
            pass
        say(f"TCP: {total * 8 / max(time.monotonic() - began, 0.001) / 1e6:.0f} Mbps")


def main():
    try:
        server = Server()
    except OSError as e:
        raise SystemExit(f"Port {PORT} can't be opened ({e.strerror}). Is DuoSpeed already running?")
    print("DuoSpeed sender. Type one of these addresses into the app:")
    for name, ip in addresses():
        if name != "lo" and private(ip):
            print(f"  {ip}   ({name})")
    print("Ready. Ctrl-C ends it.", flush=True)
    server.run()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print()
