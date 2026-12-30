#!/bin/zsh
# 앱에 넣을 작은 ffmpeg(build/ffmpeg)를 만듭니다. 인터넷 방송(HLS, AAC, MP3 등)을 읽어 MP3로 바꾸는 기능만 넣습니다.
# 인텔과 애플 실리콘 모두에서 실행됩니다. 한 번만 만들면 되고, build.sh가 없을 때 알아서 부릅니다.
set -e
cd "${0:A:h}"
W="$PWD/build/ffmpeg-src"
source ./ffmpeg-common.sh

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
    --enable-securetransport $OPTIONS
  make -j4 ffmpeg
}
for arch in arm64 x86_64; do (build $arch) >"$W/$arch.log" 2>&1 & done
wait
lipo -create "$W/arm64/$FFMPEG/ffmpeg" "$W/x86_64/$FFMPEG/ffmpeg" -output build/ffmpeg
mkdir -p build/licenses
cp "$W/arm64/$FFMPEG/COPYING.LGPLv2.1" build/licenses/ffmpeg-LGPLv2.1.txt
cp "$W/arm64/$LAME/COPYING" build/licenses/lame-LGPLv2.txt
echo "완성: $PWD/build/ffmpeg"
