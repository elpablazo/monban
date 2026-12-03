#!/usr/bin/env bash
# The notification icon: 門 in cream on a vermilion seal (the colours of the gate).
#   dev/icon.sh   → assets/icon.png      needs ImageMagick and noto-fonts-cjk
set -euo pipefail
cd "$(dirname "$0")/.."
font=$(fc-match -f '%{file}' "Noto Serif CJK JP:style=Black")
magick -size 256x256 xc:none \
  -fill '#D0331F' -draw 'roundrectangle 8,8 247,247 36,36' \
  -font "$font" -pointsize 164 -fill '#F2E8D5' -gravity center -annotate +0+6 '門' \
  -strip assets/icon.png
echo assets/icon.png
