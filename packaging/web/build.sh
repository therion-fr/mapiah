#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2023- Mapiah Ltda
# Builds Mapiah for Underock, then the container image that holds the build, the licence and the
# sources. Run it on a commit: the sources come from HEAD.
# Usage: packaging/web/build.sh <image>
set -euo pipefail

image=${1:?usage: packaging/web/build.sh <image>}
cd "$(dirname "$0")/../.."

# The sources of the image must be those of its build.
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "error: commit the changes first, the sources of the image come from HEAD" >&2
    exit 1
fi

revision=$(git rev-parse HEAD)
# What _About Mapiah_ shows: the version alone does not tell two builds apart.
dart scripts/write_build_info.dart build/web_build_info.json
flutter build web --release --target lib/main_underock.dart --base-href /mapiah/ \
    --csp --no-web-resources-cdn --output build/web_underock \
    --dart-define="mapiahBuildInfo=$(tr -d '\n' < build/web_build_info.json)"
# Only debugging tools read these files, 8 MB of them.
find build/web_underock -type f \( -name '*.symbols' -o -name '*.map' \) -delete
cp LICENSE.md build/web_underock/LICENSE.md
git archive --format=tar.gz --prefix=mapiah/ --output=build/web_underock/sources.tar.gz HEAD
printf '%s\n' "$revision" > build/web_underock/REVISION

docker build --build-arg "MAPIAH_REVISION=$revision" --tag "$image" \
    --file packaging/web/Dockerfile build/web_underock
