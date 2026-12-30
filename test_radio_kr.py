"""실행: python3 test_radio_kr.py"""
import json

from radio_kr import DEFAULT_CHANNELS, resolve, set_channels

HEAD = "SiiNunit\n{\nlive_stream_def : _nameless.1 {\n"
TAIL = "}\n\n}\n"
OLD = HEAD + ' stream_data: 2\n stream_data[0]: "http://a/;x|A|Pop|AT|128|0"\n stream_data[1]: "http://b/|R\\xc3\\xa1dio|Pop|CZ|128|1"\n' + TAIL
channels = json.loads(DEFAULT_CHANNELS.read_text("utf-8"))
n = len(channels)
assert n == len({c["id"] for c in channels}) == 16

new = set_channels(OLD, channels)
assert new.startswith(HEAD + f" stream_data: {n + 2}\n") and new.endswith(TAIL)
assert f' stream_data[{n}]: "http://a/;x|A|Pop|AT|128|0"\n' in new  # 기존 방송 유지
assert new.isascii()
assert set_channels(new, channels) == new  # 다시 설치해도 중복되지 않음
assert set_channels(new, channels[:3]).count("|KO|") == 3  # 끈 채널은 빠짐
assert set_channels(new, []) == OLD  # 삭제하면 원래대로
assert set_channels(HEAD + " stream_data: 0\n" + TAIL, channels).count("|KO|") == n  # 빈 목록

# 이름에 구분 기호를 넣어도 목록 파일이 깨지지 않음
bad = set_channels(OLD, [dict(id="x", name='A|B"\\\n', freq="", genre="Pop", source="https://x", on=True)])
assert bad.splitlines()[4].count("|") == 5 and bad.splitlines()[4].count('"') == 2
assert set_channels(bad, []) == OLD


def fails(error, f, *args):
    try:
        f(*args)
    except error:
        return True


assert fails(SystemExit, set_channels, OLD.replace("stream_data: 2", "stream_data: 3"), [])  # 개수가 안 맞으면 수정 안 함
assert fails(ValueError, resolve, "file:///etc/passwd")  # 웹 주소만 재생
assert resolve("https://x/a.m3u8") == "https://x/a.m3u8"
print("OK")
