#!/usr/bin/env bash
# Сборка и рендер. Все кадры рисует программа на Аде; ffmpeg только кодирует.
#   ./render.sh            — полный ролик, out/bernoulli_music_box.mp4
#   ./render.sh still 2070 — один кадр в out/frame_2070.png
set -euo pipefail
cd "$(dirname "$0")"
gprbuild -P music_box.gpr -p -q
mkdir -p out
RAW=(-f rawvideo -pix_fmt rgb24 -s 1920x1080 -r 30 -i -)
if [[ "${1:-}" == "still" ]]; then
  ./bin/music_box "$2" 1 | ffmpeg -loglevel error -y "${RAW[@]}" "out/frame_$2.png"
  # JPEG-версия: экран принимает изображения в JPEG
  ffmpeg -loglevel error -y -i "out/frame_$2.png" -q:v 2 "out/frame_$2.jpg"
else
  ./bin/music_box | ffmpeg -loglevel error -stats -y "${RAW[@]}" \
    -c:v libx264 -preset slow -crf 16 -tune animation \
    -pix_fmt yuv420p -profile:v high -level 4.1 -movflags +faststart -an \
    out/bernoulli_music_box.mp4
fi
