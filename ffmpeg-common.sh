# 맥(build-ffmpeg.sh)과 윈도우(windows/build-ffmpeg.sh)가 함께 쓰는 ffmpeg 버전, 내려받기, 기능 목록. W에 소스를 받는다.
FFMPEG=ffmpeg-9.1 LAME=lame-4.1
sha256() { if command -v shasum >/dev/null; then shasum -a 256 "$@"; else sha256sum "$@"; fi; }  # MSYS2에는 shasum이 없다
get() {  # 주소, sha256
  local file="$W/${1##*/}"
  [ -f "$file" ] || curl -fL --progress-bar -o "$file" "$1"
  echo "$2  $file" | sha256 -c - || { rm "$file"; exit 1; }
}
mkdir -p "$W"
get https://ffmpeg.org/releases/$FFMPEG.tar.xz 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
get https://downloads.sourceforge.net/project/lame/lame/4.1/$LAME.tar.gz 9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
OPTIONS=(
  --disable-everything --disable-autodetect --disable-doc --disable-debug --disable-ffplay --disable-ffprobe --disable-x86asm
  --enable-libmp3lame --enable-encoder=libmp3lame --enable-muxer=mp3
  --enable-protocol=http,https,tls,tcp,crypto,data,pipe
  --enable-demuxer=hls,aac,mpegts,mov,mp3,ogg,flac --enable-decoder=aac,aac_latm,mp3float,vorbis,opus,flac
  --enable-parser=aac,aac_latm,mpegaudio,vorbis,opus,flac --enable-bsf=aac_adtstoasc --enable-filter=aresample,aformat,anull
)
