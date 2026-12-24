#!/bin/bash
# Prepares everything Xcode needs: the libtorrent engine, CA certificates and the
# generated Xcode project. Runs on Codemagic (or any Mac with Xcode + Homebrew).
set -euo pipefail
cd "$(dirname "$0")/.."

# Pinned engine version (same wrapper iTorrent uses).
LIBTORRENT_SWIFT_REPO="https://github.com/XITRIX/LibTorrent-Swift.git"
LIBTORRENT_SWIFT_COMMIT="3fb5883196f02108d3ae4bc712cc8b1dba620504"

export BUNDLE_ID="${BUNDLE_ID:-com.example.seedling}"
export DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-}"
# The TestFlight workflow sets SEEDLING_BUILD_NUMBER (latest App Store Connect build + 1).
export BUILD_NUMBER="${SEEDLING_BUILD_NUMBER:-${BUILD_NUMBER:-1}}"

echo "==> Installing build tools"
brew list boost   >/dev/null 2>&1 || brew install boost
brew list cmake   >/dev/null 2>&1 || brew install cmake
brew list xcodegen >/dev/null 2>&1 || brew install xcodegen

echo "==> Fetching LibTorrent-Swift @ ${LIBTORRENT_SWIFT_COMMIT}"
mkdir -p Submodules
if [ ! -d Submodules/LibTorrent-Swift/.git ]; then
  git clone "$LIBTORRENT_SWIFT_REPO" Submodules/LibTorrent-Swift
fi
git -C Submodules/LibTorrent-Swift fetch --quiet origin
git -C Submodules/LibTorrent-Swift checkout --quiet "$LIBTORRENT_SWIFT_COMMIT"
git -C Submodules/LibTorrent-Swift submodule update --init --recursive

# The wrapper project carries its author's team id; strip it so it never asks to sign
# the framework with someone else's team (the app re-signs it when embedding).
sed -i '' 's/DEVELOPMENT_TEAM = D59DHVRS87;/DEVELOPMENT_TEAM = "";/g' \
  Submodules/LibTorrent-Swift/LibTorrent.xcodeproj/project.pbxproj

# The wrapper doesn't expose libtorrent's connection limit (how many peers and seeds it talks to at once);
# add it as Session.Settings.maxConnections. Safe to run again: it only patches once.
LT_SETTINGS=Submodules/LibTorrent-Swift/LibTorrent/Core/SessionSettings
if ! grep -q maxConnections "$LT_SETTINGS/SessionSettings.h"; then
  perl -0pi -e 's/(\@property \(readwrite, nonatomic\) NSInteger maxUploadingTorrents;\n)/$1\@property (readwrite, nonatomic) NSInteger maxConnections;\n/' \
    "$LT_SETTINGS/SessionSettings.h"
  perl -0pi -e 's/(    settings\.set_int\(lt::settings_pack::active_seeds, \(int\)_maxUploadingTorrents\);\n)/$1    if (_maxConnections > 0) settings.set_int(lt::settings_pack::connections_limit, (int)_maxConnections);\n/' \
    "$LT_SETTINGS/SessionSettings.mm"
  grep -q maxConnections "$LT_SETTINGS/SessionSettings.h" && grep -q connections_limit "$LT_SETTINGS/SessionSettings.mm" \
    || { echo "Couldn't add the connection limit to LibTorrent-Swift" >&2; exit 1; }
fi

echo "==> Generating libtorrent Xcode project (cmake)"
if [ ! -d Submodules/LibTorrent-Swift/libtorrent-build/libtorrent.xcodeproj ]; then
  zsh Submodules/LibTorrent-Swift/make.sh
fi

echo "==> CA bundle for HTTPS trackers"
if [ ! -f Seedling/Resources/cacert.pem ]; then
  curl -fsSL https://curl.se/ca/cacert.pem -o Seedling/Resources/cacert.pem
fi

echo "==> Generating Seedling.xcodeproj (bundle id: $BUNDLE_ID)"
xcodegen generate

echo "==> Done. Open Seedling.xcworkspace"
