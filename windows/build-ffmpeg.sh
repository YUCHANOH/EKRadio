#!/bin/bash
# 앱에 넣을 작은 ffmpeg(build/ffmpeg.exe)를 만듭니다. MSYS2의 UCRT64 셸에서 실행합니다.
set -e
cd "$(dirname "$0")/.."
OUT="$PWD/build" W="$PWD/build/ffmpeg-src"
source ./ffmpeg-common.sh
rm -rf "$W/win"; mkdir -p "$W/win" "$OUT/licenses"
tar xf "$W/$FFMPEG.tar.xz" -C "$W/win"; tar xf "$W/$LAME.tar.gz" -C "$W/win"
cd "$W/win/$LAME"
./configure --host=x86_64-w64-mingw32 --prefix="$W/win" --disable-shared --disable-frontend --disable-decoder
make -j4 install
cp COPYING "$OUT/licenses/lame-LGPLv2.txt"
cd "$W/win/$FFMPEG"
./configure --arch=x86_64 --target-os=mingw32 --pkg-config=false --extra-cflags="-I../include" --extra-ldflags="-L../lib -static" \
  --enable-schannel --enable-w32threads "${OPTIONS[@]}" --enable-encoder=pcm_s16le --enable-muxer=pcm_s16le
make -j4 ffmpeg.exe
cp COPYING.LGPLv2.1 "$OUT/licenses/ffmpeg-LGPLv2.1.txt"
cp ffmpeg.exe "$OUT/"
