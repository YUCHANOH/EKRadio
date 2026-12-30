#!/usr/bin/env python3
"""EKRadio 중계기. 보통은 EKRadio.app이 실행합니다.

  radio_kr.py install <게임 폴더>    게임 라디오 목록에 채널 넣기 (이미 있으면 최신 내용으로 바꿈)
  radio_kr.py uninstall <게임 폴더>  게임 라디오 목록에서 채널 빼기
  radio_kr.py serve                  중계 시작. 표준 입력이 닫히면 끝남 (앱이 꺼지면 함께 꺼지도록)
  radio_kr.py url <채널 id>          지금 재생할 수 있는 방송 주소 출력

게임 폴더는 live_streams.sii가 있는 곳입니다. 맥 기본: ~/Library/Application Support/Euro Truck Simulator 2
방송사 스트림을 MP3로 바꿔 게임에 넘겨줍니다. ffmpeg가 필요합니다 (brew install ffmpeg).
"""
import json
import re
import shutil
import subprocess
import sys
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DEFAULT_CHANNELS = Path(__file__).with_name("channels.json")
CHANNELS = Path.home() / "Library/Application Support/EKRadio/channels.json"  # 앱에서 고친 채널
PORT = 18951
BASE = f"http://127.0.0.1:{PORT}/"


def load_channels():
    return json.loads((CHANNELS if CHANNELS.exists() else DEFAULT_CHANNELS).read_text("utf-8"))


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=10) as r:
        return r.read().decode().strip()


def find_channel(id):
    return next((c for c in load_channels() if c["id"] == id), None)


def resolve(source):
    """채널의 source를 재생할 주소로 바꾼다. KBS, MBC, SBS는 만료되는 주소를 주므로 매번 새로 받는다."""
    kind, _, code = source.partition(":")
    if kind == "kbs":
        items = json.loads(fetch(f"https://cfpwwwapi.kbs.co.kr/api/v1/landing/live/channel_code/{code}"))["channel_item"]
        source = next(i["service_url"] for i in items if i["media_type"] == "radio")
    elif kind == "mbc":
        source = fetch(f"https://sminiplay.imbc.com/aacplay.ashx?agent=webapp&channel={code}")
    elif kind == "sbs":
        source = fetch(f"https://apis.sbs.co.kr/play-api/1.0/livestream/{code}?protocol=hls&ssl=Y")
    if not source.startswith(("https://", "http://")):
        raise ValueError(f"스트림 주소가 아님: {source[:100]}")
    return source


def title(channel):
    return f"{channel['name']} {channel['freq']}".strip()


def set_channels(sii, channels):
    """live_streams.sii 내용에서 우리 채널을 channels로 바꿔 돌려준다. 빈 목록이면 모두 뺀다."""
    block = re.search(r'^ stream_data: (\d+)\n((?: stream_data\[\d+\]: ".*"\n)*)', sii, re.M)
    entries = re.findall(r': (".*")\n', block[2]) if block else []
    if not block or int(block[1]) != len(entries):
        raise SystemExit("live_streams.sii 형식이 예상과 달라 수정하지 않았습니다.")
    ours = []
    for c in channels:
        # | 와 " 는 목록 파일의 구분 기호라 이름에 들어가면 파일이 깨진다.
        name, genre = (re.sub(r'[|"\\\x00-\x1f]', " ", t) for t in (title(c), c["genre"]))
        ours.append(f'"{BASE}{c["id"]}|{name}|{genre}|KO|128|1"')
    # 게임은 ASCII가 아닌 글자를 \xNN 형태로 저장한다.
    ours = ["".join(chr(b) if b < 128 else f"\\x{b:02x}" for b in e.encode()) for e in ours]
    entries = ours + [e for e in entries if not e.startswith(f'"{BASE}')]
    lines = "".join(f" stream_data[{i}]: {e}\n" for i, e in enumerate(entries))
    return f"{sii[:block.start()]} stream_data: {len(entries)}\n{lines}{sii[block.end():]}"


class Radio(BaseHTTPRequestHandler):
    def do_GET(self):
        channel = find_channel(self.path.strip("/"))
        if not channel:
            return self.send_error(404)
        name = title(channel)
        started = False
        while True:  # 토큰 만료나 순간 끊김으로 ffmpeg가 끝나면 새 주소로 이어서 보낸다.
            try:
                url = resolve(channel["source"])
            except Exception as e:  # 방송사 응답은 무엇이든 올 수 있다. 서버는 계속 돌아야 한다.
                print(f"{name}: 방송 주소를 받지 못했습니다 ({e})", flush=True)
                return None if started else self.send_error(502)
            ffmpeg = subprocess.Popen(
                ["ffmpeg", "-nostdin", "-loglevel", "error", "-rw_timeout", "15000000", "-i", url,
                 "-vn", "-c:a", "libmp3lame", "-b:a", "128k", "-ar", "44100", "-ac", "2",
                 "-write_xing", "0", "-id3v2_version", "0", "-f", "mp3", "-"],
                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE)
            try:
                chunk = ffmpeg.stdout.read(4096)
                if not chunk:
                    print(f"{name}: 방송이 나오지 않습니다", flush=True)
                    return None if started else self.send_error(502)
                if not started:
                    started = True
                    print(f"{name} 재생 시작", flush=True)
                    self.send_response(200)
                    self.send_header("Content-Type", "audio/mpeg")
                    self.end_headers()
                while chunk:
                    self.wfile.write(chunk)
                    chunk = ffmpeg.stdout.read(4096)
            except ConnectionError:  # 게임에서 채널을 바꾸거나 라디오를 끔
                print(f"{name} 재생 끝", flush=True)
                return
            finally:
                ffmpeg.kill()
                ffmpeg.stdout.close()
                ffmpeg.wait()

    def log_message(self, *args):
        pass


def update_game(folder, channels):
    path = Path(folder) / "live_streams.sii"
    if not path.exists():
        raise SystemExit("이 폴더에 라디오 목록(live_streams.sii)이 없습니다. 게임을 한 번 실행해 라디오를 열거나 유로트럭 폴더를 확인하세요.")
    old = path.read_bytes().decode()
    new = set_channels(old, channels)
    if new != old:
        backup = path.with_name("live_streams.sii.bak")
        if not backup.exists():
            shutil.copy2(path, backup)
        path.write_bytes(new.encode())


def print_url(id):
    channel = find_channel(id)
    if not channel:
        raise SystemExit("채널을 찾을 수 없습니다.")
    try:
        print(resolve(channel["source"]))
    except Exception as e:  # 방송사 응답은 무엇이든 올 수 있다
        raise SystemExit(f"{title(channel)}: 방송 주소를 받지 못했습니다 ({e})")


def serve():
    if not shutil.which("ffmpeg"):
        raise SystemExit("ffmpeg가 없습니다. 터미널에서 brew install ffmpeg 를 먼저 실행하세요.")
    try:
        server = ThreadingHTTPServer(("127.0.0.1", PORT), Radio)
    except OSError:
        raise SystemExit("라디오가 이미 다른 곳에서 켜져 있습니다. 먼저 끄고 다시 시작하세요.")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    print("준비됐습니다. 게임 라디오에서 채널을 고르세요.", flush=True)
    sys.stdin.read()


def main():
    command, *args = sys.argv[1:] or [""]
    if command == "install" and len(args) == 1:
        update_game(args[0], [c for c in load_channels() if c["on"]])
    elif command == "uninstall" and len(args) == 1:
        update_game(args[0], [])
    elif command == "serve" and not args:
        serve()
    elif command == "url" and len(args) == 1:
        print_url(args[0])
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
