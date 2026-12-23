# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2023- Mapiah Ltda
# Image archive.cds74.org/cds74/mapiah-web: the files of Mapiah for the web, and no server.
# packaging/web/build.sh builds it. Underock copies the files into its own image:
#   COPY --from=archive.cds74.org/cds74/mapiah-web:<commit> /mapiah /usr/share/underock/mapiah
FROM scratch
ARG MAPIAH_REVISION=
COPY . /mapiah/
LABEL org.opencontainers.image.source="https://archive.cds74.org/CDS74/mapiah" \
  org.opencontainers.image.revision="${MAPIAH_REVISION}" \
  org.opencontainers.image.licenses="GPL-3.0-or-later" \
  org.opencontainers.image.description="Mapiah for the web, as Underock embeds it"
