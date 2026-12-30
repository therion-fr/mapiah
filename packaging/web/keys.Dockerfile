# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2023- Mapiah Ltda
# The browsers, a virtual screen and what sends real keys to it, for check-keys.mjs. Run it without
# the screen, the D-Bus and the network of the machine: see docs/saas/README.md.
# The version is the one of package.json.
FROM mcr.microsoft.com/playwright:v1.65.1-noble
RUN apt-get update \
  && apt-get install -y --no-install-recommends imagemagick xdotool xvfb \
  && npx --yes playwright@1.65.1 install chrome \
  && rm -rf /var/lib/apt/lists/*
