#!/usr/bin/env bash
# Сборка и рендер. Все кадры рисует программа на Аде; ffmpeg только кодирует.
#   ./render.sh            — полный ролик, out/bernoulli_music_box.mp4
#   ./render.sh still 3000 — один кадр в out/frame_3000.png и .jpg
set -euo pipefail
cd "$(dirname "$0")"
gprbuild -P music_box.gpr -p -q
mkdir -p out
RAW=(-f rawvideo -pix_fmt rgb24 -s 1920x1080 -r 30 -i -)
# Цвет кодируется и помечается как BT.709 — стандарт HD-экранов,
# иначе плеер может сдвинуть оттенки.
BT709=(-vf "scale=out_color_matrix=bt709:out_range=tv"
       -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv)
if [[ "${1:-}" == "still" ]]; then
  ./bin/music_box "$2" 1 | ffmpeg -loglevel error -y "${RAW[@]}" "out/frame_$2.png"
  # JPEG-версия: экран принимает изображения в JPEG; цвет без прореживания.
  ffmpeg -loglevel error -y -i "out/frame_$2.png" -pix_fmt yuvj444p -q:v 2 "out/frame_$2.jpg"
else
  ./bin/music_box | ffmpeg -loglevel error -stats -y "${RAW[@]}" "${BT709[@]}" \
    -c:v libx264 -preset slow -crf 16 -tune animation \
    -pix_fmt yuv420p -profile:v high -level 4.1 -movflags +faststart -an \
    out/bernoulli_music_box.mp4
fi
