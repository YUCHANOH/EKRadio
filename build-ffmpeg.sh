#!/bin/zsh
# 앱에 넣을 작은 ffmpeg(build/ffmpeg)를 만듭니다. 인터넷 방송(HLS, AAC, MP3 등)을 읽어 MP3로 바꾸는 기능만 넣습니다.
# 인텔과 애플 실리콘 모두에서 실행됩니다. 한 번만 만들면 되고, build.sh가 없을 때 알아서 부릅니다.
set -e
cd "${0:A:h}"
FFMPEG=ffmpeg-9.1 LAME=lame-4.1
W="$PWD/build/ffmpeg-src"
mkdir -p "$W"
get() {  # 주소, sha256
  [ -f "$W/${1:t}" ] || curl -fL --progress-bar -o "$W/${1:t}" "$1"
  echo "$2  $W/${1:t}" | shasum -a 256 -c - || { rm "$W/${1:t}"; exit 1 }
}
get https://ffmpeg.org/releases/$FFMPEG.tar.xz 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
get https://downloads.sourceforge.net/project/lame/lame/4.1/$LAME.tar.gz 9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11

build() {  # arm64 또는 x86_64
  local arch=$1 out="$W/$1" min="-arch $1 -mmacosx-version-min=14.0"
  rm -rf "$out"; mkdir -p "$out"
  tar xf "$W/$FFMPEG.tar.xz" -C "$out"; tar xf "$W/$LAME.tar.gz" -C "$out"
  cd "$out/$LAME"
  ./configure --host=${arch/arm64/aarch64}-apple-darwin --prefix="$out" --disable-shared --disable-frontend --disable-decoder CC="clang $min" 
  make -j4 install
  cd "$out/$FFMPEG"
  ./configure --arch=$arch --target-os=darwin --enable-cross-compile --cc="clang $min" --pkg-config=false \
    --extra-cflags="-I../include" --extra-ldflags="-L../lib" \
    --disable-everything --disable-autodetect --disable-doc --disable-debug --disable-ffplay --disable-ffprobe --disable-x86asm \
    --enable-securetransport --enable-libmp3lame --enable-encoder=libmp3lame --enable-muxer=mp3 \
    --enable-protocol=http,https,tls,tcp,crypto,data,pipe \
    --enable-demuxer=hls,aac,mpegts,mov,mp3,ogg,flac --enable-decoder=aac,aac_latm,mp3float,vorbis,opus,flac \
    --enable-parser=aac,aac_latm,mpegaudio,vorbis,opus,flac --enable-bsf=aac_adtstoasc --enable-filter=aresample,aformat,anull
  make -j4 ffmpeg
}
for arch in arm64 x86_64; do (build $arch) >"$W/$arch.log" 2>&1 & done
wait
lipo -create "$W/arm64/$FFMPEG/ffmpeg" "$W/x86_64/$FFMPEG/ffmpeg" -output build/ffmpeg
mkdir -p build/licenses
cp "$W/arm64/$FFMPEG/COPYING.LGPLv2.1" build/licenses/ffmpeg-LGPLv2.1.txt
cp "$W/arm64/$LAME/COPYING" build/licenses/lame-LGPLv2.txt
echo "완성: $PWD/build/ffmpeg"
