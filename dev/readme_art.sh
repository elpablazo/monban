#!/usr/bin/env bash
# The README's illustrations, drawn from Monban's own block art. Reproducible:
#   dev/readme_art.sh   → assets/readme/{banner,moods,night}.png and preview.png
# Needs ImageMagick 7, noto-fonts-cjk and the JetBrainsMono Nerd Font (all ship with Omarchy).
set -euo pipefail
cd "$(dirname "$0")/.."
out=assets/readme
mkdir -p "$out"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

serif=$(fc-match -f '%{file}' "Noto Serif CJK JP:style=Black")
serifb=$(fc-match -f '%{file}' "Noto Serif CJK JP:style=Bold")
mono=$(fc-match -f '%{file}' "JetBrainsMono Nerd Font:style=Regular")
monob=$(fc-match -f '%{file}' "JetBrainsMono Nerd Font:style=Bold")
BG='#141414' INK='#E8E4DA' MUTED='#8A857C' RED='#D0331F'

for m in calm watching angry cracked respect; do python3 dev/render_mask.py "mask_$m" "$tmp/$m.png" 6 >/dev/null; done

# a dark room with a little light in the middle
room() { magick -size "$1" radial-gradient:'#1d1c1b'-'#0d0d0d' "$2"; }

# ---- banner (1280×640; also the GitHub social preview)
room 1280x640 "$tmp/bg.png"
magick "$tmp/bg.png" \
  \( "$tmp/angry.png" -resize x430 \) -gravity west -geometry +90+10 -composite \
  -gravity northwest \
  -font "$serif" -pointsize 132 -fill "$RED" -annotate +580+92 '門番' \
  -font "$serifb" -pointsize 58 -fill "$INK" -kerning 14 -annotate +586+262 'MONBAN' \
  -fill "$RED" -draw 'rectangle 588,352 670,356' \
  -font "$mono" -pointsize 28 -kerning 0 -fill "$INK" -annotate +586+386 'A samurai gatekeeper for your nights.' \
  -font "$mono" -pointsize 21 -fill "$MUTED" -interline-spacing 10 \
  -annotate +586+446 $'An Omarchy plugin that locks your screen at bedtime\nand walks it earlier, night by night.' \
  -strip "$out/banner.png"

# ---- the marketplace card (16:9)
room 1600x900 "$tmp/bg2.png"
magick "$tmp/bg2.png" \
  \( "$tmp/angry.png" -resize x560 \) -gravity west -geometry +110+0 -composite \
  -gravity northwest \
  -font "$serif" -pointsize 170 -fill "$RED" -annotate +800+170 '門番' \
  -font "$serifb" -pointsize 74 -fill "$INK" -kerning 18 -annotate +806+390 'MONBAN' \
  -fill "$RED" -draw 'rectangle 808,505 910,510' \
  -font "$mono" -pointsize 34 -kerning 0 -fill "$INK" -annotate +806+545 $'A samurai gatekeeper\nfor your nights.' \
  -font "$mono" -pointsize 24 -fill "$MUTED" -interline-spacing 10 \
  -annotate +806+680 $'Locks your screen at bedtime.\nWalks it earlier, night by night.\nNegotiate, if you dare.' \
  -strip preview.png

# ---- his moods
labels=(asleep watching angry broken respect)
i=0
for m in calm watching angry cracked respect; do
  magick "$tmp/$m.png" -background none -gravity south -extent 768x760 \
    -background none -gravity south -splice 0x90 \
    -font "$mono" -pointsize 44 -fill "$MUTED" -annotate +0+18 "${labels[$i]}" "$tmp/l$i.png"
  i=$((i + 1))
done
magick "$tmp"/l{0,1,2,3,4}.png +append +repage -resize 1600x \
  \( -size 1600x1 xc:none \) -background "$BG" -flatten -bordercolor "$BG" -border 0x30 -strip "$out/moods.png"

# ---- how a night goes
step() {  # step file time glyph title body glyph-colour
  magick -size 400x430 xc:none -gravity north \
    -font "$monob" -pointsize 34 -fill "$RED" -annotate +0+18 "$2" \
    -font "$serif" -pointsize 120 -fill "$6" -annotate +0+70 "$3" \
    -font "$monob" -pointsize 28 -fill "$INK" -annotate +0+250 "$4" \
    -font "$mono" -pointsize 21 -fill "$MUTED" -interline-spacing 6 -annotate +0+300 "$5" "$1"
}
step "$tmp/s1.png" 'T−60' '門' 'A warning'  $'A drum, and one line\nfrom him.' "$INK"
step "$tmp/s2.png" 'T−30' '灰' 'No colour' $'Your screen\nturns grey.' "$MUTED"
step "$tmp/s3.png" 'T−10' '閃' 'Last ten' $'A red border, a low\nhum, a countdown.' "$RED"
step "$tmp/s4.png" 'T−0'  '閂' 'The gate' $'Windows close. The\ngate stays down\nuntil you wake.' "$INK"
magick "$tmp"/s{1,2,3,4}.png +append +repage -background "$BG" -flatten \
  -stroke "$MUTED" -strokewidth 2 -draw 'line 330,138 470,138' -draw 'line 730,138 870,138' -draw 'line 1130,138 1270,138' \
  -bordercolor "$BG" -border 0x20 -strip "$out/night.png"

ls -1 "$out"/*.png preview.png
