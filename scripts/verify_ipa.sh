#!/bin/bash
# Fails the build if the IPA is missing a framework that the app needs at launch.
# (Xcode can archive successfully without embedding one, and the app then crashes on start.)
set -euo pipefail
cd "$(dirname "$0")/.."

ipa=$(ls build/ios/ipa/*.ipa | head -1)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unzip -q "$ipa" -d "$tmp"
app=$(ls -d "$tmp"/Payload/*.app | head -1)
name=$(basename "$app" .app)

echo "==> $(basename "$ipa") contents"
(cd "$app" && du -sh . && ls -l && { ls -l Frameworks/* || true; })

missing=0
bins=("$app/$name")
for fw in "$app"/Frameworks/*.framework; do
  if [ -d "$fw" ]; then bins+=("$fw/$(basename "$fw" .framework)"); fi
done
for bin in "${bins[@]}"; do
  echo "==> $(basename "$bin") links:"
  deps=$(otool -L "$bin" | awk '/@rpath\/.*\.framework\//{print $1}' | sort -u)
  for dep in $deps; do
    if [ -e "$app/Frameworks/${dep#@rpath/}" ]; then
      echo "    ok       $dep"
    else
      echo "    MISSING  $dep"
      missing=1
    fi
  done
done

[ -f "$app/cacert.pem" ] || { echo "MISSING cacert.pem"; missing=1; }
codesign --verify --deep --strict "$app" && echo "==> Signature OK"
exit $missing
