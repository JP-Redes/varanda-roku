"""Empacota, instala e inspeciona o app em uma Roku com modo desenvolvedor.

  ROKU_HOST=ip ROKU_DEV_PASSWORD=senha python tools/deploy.py [--autopilot passos.json]
       [--log SEGUNDOS] [--shot arquivo.jpg] [--no-install] [--package saida.zip]
"""
import argparse, io, os, re, socket, sys, time, urllib.request, uuid, zipfile
from pathlib import Path

APP = Path(__file__).resolve().parent.parent / "app"


def build(autopilot=None):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as z:
        for path in sorted(APP.rglob("*")):
            if path.is_file():
                z.write(path, path.relative_to(APP).as_posix())
        if autopilot:
            z.writestr("autopilot.json", Path(autopilot).read_text(encoding="utf-8"))
    return buffer.getvalue()


def opener(host):
    passwords = urllib.request.HTTPPasswordMgrWithDefaultRealm()
    passwords.add_password(None, f"http://{host}/", "rokudev", os.environ["ROKU_DEV_PASSWORD"])
    return urllib.request.build_opener(urllib.request.HTTPDigestAuthHandler(passwords))


def post(web, url, fields, archive=None):
    mark = uuid.uuid4().hex
    body = b""
    for name, value in fields.items():
        body += f'--{mark}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
    name = '; filename="app.zip"' if archive else ""
    body += f'--{mark}\r\nContent-Disposition: form-data; name="archive"{name}\r\n\r\n'.encode() + (archive or b"") + f"\r\n--{mark}--\r\n".encode()
    request = urllib.request.Request(url, body, {"Content-Type": f"multipart/form-data; boundary={mark}"})
    return web.open(request, timeout=60).read().decode("utf-8", "replace")


def read_log(sock, seconds):
    end, out = time.time() + seconds, b""
    sock.settimeout(0.5)
    while time.time() < end:
        try:
            data = sock.recv(65536)
            if not data:
                break
            out += data
        except socket.timeout:  # antes do Python 3.10 não é o mesmo que TimeoutError
            pass
    return out.decode("utf-8", "replace")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--autopilot")
    parser.add_argument("--log", type=float, default=0)
    parser.add_argument("--shot")
    parser.add_argument("--no-install", action="store_true")
    parser.add_argument("--package")
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    if args.package:
        Path(args.package).write_bytes(build())
        return
    host = os.environ["ROKU_HOST"]
    web = opener(host)
    log = None
    if args.log:
        log = socket.create_connection((host, 8085), 5)
        read_log(log, 1)  # descarta o histórico
    if not args.no_install:
        page = post(web, f"http://{host}/plugin_install", {"mysubmit": "Replace"}, build(args.autopilot))
        messages = re.findall(r'"text":"([^"]+)"', page) or re.findall(r"<font[^>]*>([^<]+)", page)
        print("instalador:", " | ".join(messages) or "sem mensagem")
    if log:
        print(read_log(log, args.log))
    if args.shot:
        page = post(web, f"http://{host}/plugin_inspect", {"mysubmit": "Screenshot"})
        found = re.search(r"pkgs/dev\.(jpg|png)[^\"'\\<]*", page)
        if not found:
            sys.exit("a Roku não gerou screenshot")
        Path(args.shot).write_bytes(web.open(f"http://{host}/{found.group(0)}", timeout=20).read())
        print("screenshot:", args.shot)


main()
