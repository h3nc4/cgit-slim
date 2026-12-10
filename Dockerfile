# Copyright (C) 2026  Henrique Almeida
# This file is part of cgit slim.
#
# cgit slim is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# cgit slim is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with cgit slim.  If not, see <https://www.gnu.org/licenses/>.

################################################################################

ARG CGIT_VERSION="1.3"
ARG GIT_VERSION="2.56.1"
ARG FCGIWRAP_VERSION="99c942c90063c73734e56bacaa65f947772d9186"
ARG OPENSSH_VERSION="10.6p2"

ARG USER="1000"
ARG GROUP="1000"

ARG CGIT_ROOT="/var/www/cgit"

################################################################################
# Base Build Stage
FROM docker.io/library/alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS base

RUN apk add \
  build-base \
  gnupg \
  openssl-dev \
  openssl-libs-static \
  zlib-dev \
  zlib-static \
  ca-certificates

################################################################################
# Common autotools dependencies
FROM base AS autotools-base

RUN apk add \
  automake \
  autoconf \
  libtool \
  git

FROM base AS git-base

RUN apk add \
  curl-dev \
  curl-static \
  brotli-static \
  zstd-static \
  pcre2-dev \
  nghttp2-static \
  nghttp3-static \
  libpsl-static \
  libidn2-static \
  libunistring-static \
  c-ares-dev \
  expat-dev \
  expat-static \
  pkgconf

################################################################################
# cgit Build Stage
FROM git-base AS cgit-builder
ARG CGIT_VERSION
ARG CGIT_ROOT

RUN apk add git

WORKDIR /build
ADD "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0xAB9942E6D4A4CFC3412620A749FC7012A5DE03AE" "/cgit.asc"

RUN git clone --depth 1 --branch "v${CGIT_VERSION}" \
  https://git.zx2c4.com/cgit "cgit-${CGIT_VERSION}"

WORKDIR /build/cgit-${CGIT_VERSION}

RUN gpg --import /cgit.asc && \
  git verify-tag "v${CGIT_VERSION}"

RUN GIT_VERSION=$(sed -n 's/^GIT_VER *= *\([0-9.]\+\)/\1/p' Makefile) && \
  wget -qO "git-${GIT_VERSION}.tar.xz" "https://www.kernel.org/pub/software/scm/git/git-${GIT_VERSION}.tar.xz" && \
  wget -qO "git-${GIT_VERSION}.tar.sign" "https://www.kernel.org/pub/software/scm/git/git-${GIT_VERSION}.tar.sign" && \
  wget -qO "/junio.asc" "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0xE1F036B1FEE7221FC778ECEFB0B5E88696AFE6CB"

RUN gpg --import /junio.asc && \
  unxz git-*.tar.xz && \
  gpg --verify git-*.tar.sign git-*.tar

RUN GIT_VERSION=$(sed -n 's/^GIT_VER *= *\([0-9.]\+\)/\1/p' Makefile) && \
  tar -xf "git-${GIT_VERSION}.tar" -C ./git --strip-components=1

RUN make LDFLAGS="-static" \
  EXTLIBS="-lnghttp2 -lssl -lcrypto -lz -lbrotlidec -lbrotlicommon -lzstd -lpsl -lidn2 -lunistring -lcares" \
  NO_LUA=1 NO_REGEX=NeedsStartEnd NO_GETTEXT=YesPlease NO_TCLTK=YesPlease -j$(nproc)

RUN mkdir -p /rootfs/${CGIT_ROOT} /rootfs/bin && \
  cp cgit /rootfs/bin/cgit && \
  cp cgit.css cgit.png cgit.js favicon.ico /rootfs/${CGIT_ROOT}/

################################################################################
# fcgiwrap Build Stage
FROM autotools-base AS fcgiwrap-builder
ARG FCGIWRAP_VERSION

RUN apk add fcgi-dev git

WORKDIR /build/fcgiwrap
RUN git clone --branch master --depth 1 https://github.com/gnosek/fcgiwrap.git . && \
  git checkout ${FCGIWRAP_VERSION}
# Force static link of libfcgi
RUN autoreconf -i && \
  ./configure LDFLAGS="-static" && \
  make LDFLAGS="-static" LDLIBS="-lfcgi" CFLAGS="-std=gnu99 -Wall -O2"

################################################################################
# OpenSSH Client Build Stage
FROM base AS openssh-builder
ARG OPENSSH_VERSION

RUN apk add \
  linux-headers \
  libedit-dev \
  libedit-static \
  ncurses-dev \
  ncurses-static

ADD "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-${OPENSSH_VERSION}.tar.gz" .
ADD "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-${OPENSSH_VERSION}.tar.gz.asc" .
ADD "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x7168B983815A5EEF59A4ADFD2A3F414E736060BA" "/openssh.asc"

RUN gpg --import /openssh.asc && \
  gpg --verify "openssh-${OPENSSH_VERSION}.tar.gz.asc" "openssh-${OPENSSH_VERSION}.tar.gz"

RUN tar -xzf "openssh-${OPENSSH_VERSION}.tar.gz" && \
  cd "openssh-${OPENSSH_VERSION}" && \
  ./configure --enable-static --without-pie \
  --with-ldflags="-static" \
  --with-libs="-lssl -lcrypto -lz" \
  --disable-pkcs11 \
  --disable-security-key && \
  make -j$(nproc) ssh && \
  mkdir -p /build && \
  cp ssh /build/ssh

################################################################################
# Git Build Stage
FROM git-base AS git-builder
ARG GIT_VERSION

RUN apk add linux-headers

ADD "https://www.kernel.org/pub/software/scm/git/git-${GIT_VERSION}.tar.xz" "git-${GIT_VERSION}.tar.xz"
ADD "https://www.kernel.org/pub/software/scm/git/git-${GIT_VERSION}.tar.sign" "git-${GIT_VERSION}.tar.sign"
ADD "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0xE1F036B1FEE7221FC778ECEFB0B5E88696AFE6CB" "/junio.asc"

RUN gpg --import /junio.asc && \
  unxz "git-${GIT_VERSION}.tar.xz" && \
  gpg --verify "git-${GIT_VERSION}.tar.sign" "git-${GIT_VERSION}.tar"

RUN tar -xf git-${GIT_VERSION}.tar && \
  cd git-${GIT_VERSION} && \
  export LIBS="$(pkg-config --static --libs libcurl expat openssl)" && \
  ./configure LDFLAGS="-static" \
  --without-tcltk --without-python --with-curl --with-openssl --with-expat && \
  make LDFLAGS="-static" \
  EXTLIBS="$LIBS" \
  NO_RUST=YesPlease \
  -j$(nproc) && \
  make install NO_RUST=YesPlease

RUN mkdir -p /rootfs/bin /rootfs/libexec/git-core && \
  cp /usr/local/bin/git /rootfs/bin/git && \
  cp -r /usr/local/libexec/git-core/git-remote* /rootfs/libexec/git-core

################################################################################
# Helpers Build Stage
FROM base AS helpers-builder
COPY init.c sync.c ./
RUN gcc -static -O2 -o /init ./init.c && \
  gcc -static -O2 -o /mirror-sync ./sync.c

################################################################################
# Nginx Stage
FROM docker.io/h3nc4/nginx-slim:latest@sha256:3029cc39c9a0f42e08e4f7178e8c2912bc1087e3417fea913a7e1ad0880ebc0b AS nginx

################################################################################
# Assemble Root Filesystem
FROM docker.io/library/alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS rootfs-builder
ARG CGIT_VERSION
ARG CGIT_ROOT
ARG USER
ARG GROUP

# Directory structure
RUN mkdir -p \
  /rootfs/var/lib/git \
  /rootfs/${CGIT_ROOT} \
  /rootfs/etc/cgit \
  /rootfs/run \
  /rootfs/tmp \
  /rootfs/run/.ssh

# User and config
RUN echo "cgit:x:${USER}:${GROUP}:cgit User:/run:/bin/sh" >/rootfs/etc/passwd && \
  echo "cgit:x:${GROUP}:" >/rootfs/etc/group
RUN echo "Host *" >/rootfs/run/.ssh/config && \
  echo "  StrictHostKeyChecking accept-new" >>/rootfs/run/.ssh/config && \
  touch /rootfs/run/.ssh/known_hosts && \
  chmod 700 /rootfs/run/.ssh && \
  chmod 600 /rootfs/run/.ssh/*

# Copy Artifacts
COPY --from=cgit-builder /rootfs /rootfs
COPY --from=git-builder /rootfs /rootfs
COPY --from=fcgiwrap-builder /build/fcgiwrap/fcgiwrap /rootfs/bin/fcgiwrap
COPY --from=openssh-builder /build/ssh /rootfs/bin/ssh
COPY --from=nginx /nginx /rootfs/bin/nginx
COPY --from=base /etc/ssl/certs/ca-certificates.crt /rootfs/etc/ssl/certs/ca-certificates.crt

# Configuration and binaries
COPY --from=helpers-builder /init /rootfs/bin/init
COPY --from=helpers-builder /mirror-sync /rootfs/bin/mirror-sync
COPY ./cgitrc /rootfs/etc/cgitrc
COPY ./nginx.conf /rootfs/etc/nginx.conf
# After the cgit stage above, so this favicon.ico replaces the one cgit ships.
COPY ./assets/ /rootfs/${CGIT_ROOT}/
# cgit emits no link preview tags of its own, so head-include supplies them.
COPY ./head.html /rootfs/etc/cgit-head.html

RUN chown -R "${USER}:${GROUP}" /rootfs/run /rootfs/var/lib/git /rootfs/${CGIT_ROOT} /rootfs/run /rootfs/tmp

################################################################################
# Final Image
FROM scratch AS final
ARG USER
ARG GROUP

COPY --from=rootfs-builder /rootfs /

# Environment and execution
ENV GIT_EXEC_PATH=/libexec/git-core
ENV HOME=/run

USER "${USER}:${GROUP}"
WORKDIR /var/lib/git
ENTRYPOINT ["/bin/init"]

LABEL org.opencontainers.image.title="cgit slim" \
  org.opencontainers.image.description="A minimal cgit container built from scratch" \
  org.opencontainers.image.authors="Henrique Almeida <me@h3nc4.com>" \
  org.opencontainers.image.vendor="Henrique Almeida" \
  org.opencontainers.image.licenses="GPL-3.0-or-later" \
  org.opencontainers.image.source="https://github.com/h3nc4/cgit-slim"
