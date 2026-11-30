#!/usr/bin/env bash
# Сборка и рендер. Все кадры рисует программа на Аде; ffmpeg только кодирует.
#   ./render.sh            — полный ролик, out/bernoulli_music_box.mp4
#   ./render.sh still 4200 — один кадр в out/frame_4200.png и .jpg
#   ./render.sh loom       — вторая работа, out/lovelace_loom.mp4
#   ./render.sh loom-still 2600 — кадр станка в out/loom_2600.png и .jpg
set -euo pipefail
cd "$(dirname "$0")"
gprbuild -P music_box.gpr -p -q
mkdir -p out
RAW=(-f rawvideo -pix_fmt rgb24 -s 1920x1080 -r 30 -i -)
# Цвет кодируется и помечается как BT.709 — стандарт HD-экранов,
# иначе плеер может сдвинуть оттенки.
BT709=(-vf "scale=out_color_matrix=bt709:out_range=tv"
       -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv)
if [[ "${1:-}" == "loom" ]]; then
  # Вторая работа: «Станок Лавлейс», out/lovelace_loom.mp4
  ./bin/weave | ffmpeg -loglevel error -stats -y "${RAW[@]}" "${BT709[@]}" \
    -c:v libx264 -preset slow -crf 16 -tune animation \
    -pix_fmt yuv420p -profile:v high -level 4.1 -movflags +faststart -an \
    out/lovelace_loom.mp4
elif [[ "${1:-}" == "loom-still" ]]; then
  ./bin/weave "$2" 1 | ffmpeg -loglevel error -y "${RAW[@]}" "out/loom_$2.png"
  ffmpeg -loglevel error -y -i "out/loom_$2.png" -pix_fmt yuvj444p -q:v 2 "out/loom_$2.jpg"
elif [[ "${1:-}" == "still" ]]; then
  ./bin/music_box "$2" 1 | ffmpeg -loglevel error -y "${RAW[@]}" "out/frame_$2.png"
  # JPEG-версия: экран принимает изображения в JPEG; цвет без прореживания.
  ffmpeg -loglevel error -y -i "out/frame_$2.png" -pix_fmt yuvj444p -q:v 2 "out/frame_$2.jpg"
else
  ./bin/music_box | ffmpeg -loglevel error -stats -y "${RAW[@]}" "${BT709[@]}" \
    -c:v libx264 -preset slow -crf 16 -tune animation \
    -pix_fmt yuv420p -profile:v high -level 4.1 -movflags +faststart -an \
    out/bernoulli_music_box.mp4
fi
