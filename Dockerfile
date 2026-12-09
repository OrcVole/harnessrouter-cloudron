# HarnessRouter Community Edition on Cloudron: rebuilt from the upstream tag's source on cloudron/base.
#
# Not a repack of upstream's image (python:3.12-slim, Debian): the final stage is cloudron/base, as every
# package here is, and the source is fetched by commit so the build is reproducible. The steps follow upstream's
# own Dockerfile at the same tag (diff it against upstream's `Dockerfile` at HR_COMMIT on every bump).
#
# AGENT CLIs ARE NOT IN THIS IMAGE. Claude Code and hermes-agent cannot be redistributed in a public
# image (upstream's own licensing note), so upstream's entrypoint installs them on first start into the
# data volume, under their own licences, exactly as if the operator had installed them. Nothing here
# changes that. Starter Kits (licence not yet read) are not built in.
#
# Pins: UPSTREAM_VERSION and HR_COMMIT move together; HR_SKILLS_REF is a commit sha, never `main`.
ARG UPSTREAM_VERSION=0.44.1
ARG HR_COMMIT=2bf22d7913a6c3166aec2b42ae39eda2aef7e0a5
ARG HR_SKILLS_REF=1553417dca0e5e2f9378a1e0ff5ebc260c894cea

FROM ghcr.io/astral-sh/uv:0.13.1@sha256:4a1f3666816dafadd20ceb71eac9a7d56d7ef30279f7d64048519ab901ada336 AS uvbin

# ---- source ---------------------------------------------------------------------------------------------
FROM docker.io/cloudron/base:6.0.2@sha256:3b2c72e405f6e04abd52d22fc285e08710df9e6bdaef3c1850b0c27f00d5bc7b AS src
ARG HR_COMMIT
WORKDIR /src
RUN git init && git remote add origin https://github.com/HarnessRouter/harnessrouter.git \
 && git fetch --depth 1 origin "${HR_COMMIT}" && git checkout FETCH_HEAD

# ---- console build (the same UI the hosted product runs, edition flag set to self-hosted) ----------------
# Official Node.js 22.24.0 (security release 2026-12-07) from nodejs.org, checked against the release's SHASUMS256.txt,
# whose signature was verified with the Node release keys (estate evidence). Same paths as the official Docker image.
FROM docker.io/cloudron/base:6.0.2@sha256:3b2c72e405f6e04abd52d22fc285e08710df9e6bdaef3c1850b0c27f00d5bc7b AS ui
ARG NODE_VERSION=22.24.0
ARG NODE_SHA256=d97f6cf3dcda8aac8401ffc168b0e6b6debb387a10816752e40e4bc88de33fa2
RUN set -eux; curl -fsSL -o /tmp/node.tar.xz "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz"; \
    echo "${NODE_SHA256}  /tmp/node.tar.xz" | sha256sum -c -; \
    tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 --no-same-owner; rm /tmp/node.tar.xz; \
    /usr/local/bin/node --version
WORKDIR /ui
# git: the UI depends on a component library straight from its repository.
RUN apt-get update -y && apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# .npmrc carries legacy-peer-deps, without which npm refuses the tree.
COPY --from=src /src/ui/package.json /src/ui/package-lock.json* /src/ui/.npmrc ./
# vendor/no-sharp stands in for sharp (package.json: "sharp": "file:./vendor/no-sharp"), so npm ci needs it first. It
# also keeps the LGPL libvips binaries out of the image; the image optimiser is off upstream since 0.37.16.
COPY --from=src /src/ui/vendor ./vendor
RUN npm ci --no-audit --no-fund
COPY --from=src /src/ui/ ./
ENV NEXT_TELEMETRY_DISABLED=1 NEXT_PUBLIC_HR_EDITION=selfhost
RUN npm run build
# The bundles cannot carry their packages' licence notices, so the image carries them in one file (upstream's NOTICE).
RUN node scripts/third-party-licenses.mjs > THIRD-PARTY-console.txt && test -s THIRD-PARTY-console.txt

# ---- Node 24 for the Playwright wheel's driver ---------------------------------------------------------------------
# The `playwright` Python wheel (upstream's gateway and runner requirements) ships its own driver `node` (24.21.0 in 1.63.0). The
# final stage replaces it with the official Node.js 24.24.0 (security release 2026-12-07) unpacked here from nodejs.org, checked
# against the release's SHASUMS256.txt, whose signature was verified with the Node release keys (estate evidence). Only the binary leaves this stage.
FROM docker.io/cloudron/base:6.0.2@sha256:3b2c72e405f6e04abd52d22fc285e08710df9e6bdaef3c1850b0c27f00d5bc7b AS node24
ARG NODE_VERSION=24.24.0
ARG NODE_SHA256=e18f625c59096773a08eabc889e41a9b44a265478ca3ad36441b66f8216dde17
RUN set -eux; curl -fsSL -o /tmp/node.tar.xz "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz"; \
    echo "${NODE_SHA256}  /tmp/node.tar.xz" | sha256sum -c -; \
    tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 --no-same-owner; rm /tmp/node.tar.xz; \
    /usr/local/bin/node --version

# ---- the prompt hand-over library (runner/prompt_argv.c) -------------------------------------------------
# The runner hands jcode its prompt through it instead of its command line. Built on the runtime's own base so it links
# against the same glibc; only the .so leaves this stage.
FROM docker.io/cloudron/base:6.0.2@sha256:3b2c72e405f6e04abd52d22fc285e08710df9e6bdaef3c1850b0c27f00d5bc7b AS promptargv
COPY --from=src /src/runner/prompt_argv.c /src/prompt_argv.c
RUN gcc -shared -fPIC -O2 -Wall -Wextra -Werror -o /src/prompt_argv.so /src/prompt_argv.c

# ---- runtime ---------------------------------------------------------------------------------------------
FROM docker.io/cloudron/base:6.0.2@sha256:3b2c72e405f6e04abd52d22fc285e08710df9e6bdaef3c1850b0c27f00d5bc7b
ARG UPSTREAM_VERSION
ARG HR_SKILLS_REF
ARG WITH_DOC_PREVIEW=0
ARG WITH_MEDIA=0

ENV DEBIAN_FRONTEND=noninteractive PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 NEXT_TELEMETRY_DISABLED=1
# The uv-managed CPython carries a PEP 668 marker, which makes a bare `pip install` (upstream's skills installer and
# first-boot installers run them) refuse. Inside a container image the marker protects nothing.
ENV PIP_BREAK_SYSTEM_PACKAGES=1

# tmux: openhands drives the real binary. iptables (and ip6tables): the egress firewall start.sh installs.
# libicu78: the skills' officecli is a .NET binary that aborts without ICU. Upstream's image gets it only as a side
# effect of installing LibreOffice (WITH_DOC_PREVIEW), so a lean build must ask for it.
# tini, setpriv (util-linux), git, curl, bash already come with the base.
RUN apt-get update -y && apt-get install -y --no-install-recommends tmux iptables ca-certificates libicu78 \
    && rm -rf /var/lib/apt/lists/*

# Optional parts that genuinely belong in the image layer. Off by default: the memory and size budget decides.
RUN set -eux; \
    if [ "$WITH_DOC_PREVIEW" = "1" ]; then \
      apt-get update -y && apt-get install -y --no-install-recommends \
        libreoffice-impress libreoffice-writer libreoffice-calc fonts-dejavu-core \
      && rm -rf /var/lib/apt/lists/*; \
    fi; \
    if [ "$WITH_MEDIA" = "1" ]; then \
      apt-get update -y && apt-get install -y --no-install-recommends ffmpeg \
      && rm -rf /var/lib/apt/lists/*; \
    fi

# Node 22 (upstream's floor for pi is 22.19), from the official release tarball unpacked in the ui stage above. npm comes with it.
COPY --from=ui /usr/local/bin/node /usr/local/bin/node
COPY --from=ui /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && node --version && npm --version

# Python 3.12, the minor upstream runs on (the base carries 3.14). A pinned uv-managed CPython, and upstream's
# entrypoint hard-codes PY=/usr/local/bin/python3, so that path points straight at it. No venv: a symlink to a
# venv's interpreter ignores the venv (sys.prefix is the base CPython, measured), so the dependencies would not
# import. They go into the interpreter's own site-packages instead, which also keeps `python3 -m venv` (used by
# the first-boot installer) behaving normally.
COPY --from=uvbin /uv /usr/local/bin/uv
ENV UV_PYTHON_INSTALL_DIR=/usr/local/python UV_PYTHON_PREFERENCE=only-managed
RUN uv python install 3.12.15 && ln -s "$(uv python find 3.12.15)" /usr/local/bin/python3 \
 && ln -s "$(dirname "$(uv python find 3.12.15)")/pip3" /usr/local/bin/pip3 \
 && ln -s "$(dirname "$(uv python find 3.12.15)")/pip3" /usr/local/bin/pip \
 && /usr/local/bin/python3 --version
# Cloudron's security advisory of 2026-10-21 asks for pip 26.2.2 or later in any image that carries pip; the
# build fails if the result is older.
RUN /usr/local/bin/python3 -m pip install --no-cache-dir --break-system-packages 'pip>=26.2.2' \
 && /usr/local/bin/python3 -c "from importlib.metadata import version; v=tuple(int(x) for x in version('pip').split('.')[:3]); assert v>=(26,2,2), v; print('pip', version('pip'))" \
 && pip --version

WORKDIR /app
COPY --from=src /src/gateway/requirements.txt /app/gateway/requirements.txt
COPY --from=src /src/runner/requirements.txt  /app/runner/requirements.txt
# The gateway's requirements include hosted-only clients (cloud identity); they are imported lazily and never
# used self-hosted, so they are stripped, as upstream does.
RUN grep -viE "^(azure-|azure_)" /app/gateway/requirements.txt > /app/gateway/req.local.txt \
 && uv pip install --python /usr/local/bin/python3 --break-system-packages -r /app/gateway/req.local.txt \
 && uv pip install --python /usr/local/bin/python3 --break-system-packages -r /app/runner/requirements.txt \
 && test "$(/usr/local/bin/python3 -c 'import sys; print(sys.version_info[:2])')" = "(3, 12)" \
 && /usr/local/bin/python3 -c 'import uvicorn, fastapi; print("python3 ok", uvicorn.__version__)'
# The wheel's driver node is replaced by the official 24.24.0 (stage node24), and uv's download cache, which holds a second copy of the
# wheel and its node (it lives under /run/root.cache, where the base points /root/.cache), is removed: the layer would carry both.
RUN --mount=type=bind,from=node24,source=/usr/local/bin/node,target=/tmp/node24 \
    set -eux; \
    PW="$(/usr/local/bin/python3 -c 'import os, playwright; print(os.path.join(os.path.dirname(playwright.__file__), "driver", "node"))')"; \
    test -x "$PW"; \
    install -m 0755 -o root -g root /tmp/node24 "$PW"; \
    "$PW" --version | grep -qx 'v24.24.0'; \
    rm -rf /run/root.cache/uv; \
    ! find / -xdev -path '*/uv/archive-v0/*' -name node 2>/dev/null | grep -q .

# Built-in skills, pinned by commit sha so two builds of one tag ship the same catalogue.
ENV HR_BUILTIN_SKILLS_DIR=/opt/harnessrouter/skills OFFICECLI_RESIDENT_FLUSH=each
COPY --from=src /src/docker/install-skills.sh /tmp/install-skills.sh
RUN chmod +x /tmp/install-skills.sh \
 && WITH_BUILTIN_SKILLS=1 HR_SKILLS_REPO=https://github.com/HarnessRouter/skills.git \
    HR_SKILLS_REF="$HR_SKILLS_REF" HR_SKILLS_DIR=/opt/harnessrouter/skills /tmp/install-skills.sh \
 && rm -f /tmp/install-skills.sh

# Starter Kits are NOT built in (their licence terms are unread). The directory stays so the gateway finds none.
ENV HR_VERSION=${UPSTREAM_VERSION} HR_KITS_DIR=/opt/harnessrouter/kits
RUN mkdir -p /opt/harnessrouter/kits

COPY --from=src /src/gateway/ /app/gateway/
COPY --from=src /src/runner/  /app/runner/
COPY --from=promptargv /src/prompt_argv.so /app/runner/prompt_argv.so
COPY --from=src /src/docker/entrypoint.sh /app/entrypoint.sh
COPY --from=src /src/docker/locks/ /app/locks/
COPY --from=src /src/docker/hr-retention /usr/local/bin/hr-retention
# Apache-2.0 section 4(d): a redistribution carries upstream's NOTICE (and its LICENSE beside it).
# upstream's deploy/memories is a host-side Docker stack and is not copied.
COPY --from=src /src/LICENSE /src/NOTICE /app/
COPY --from=ui /ui/THIRD-PARTY-console.txt /app/THIRD-PARTY-console.txt
RUN chmod +x /app/entrypoint.sh /usr/local/bin/hr-retention

COPY --from=ui /ui/.next/standalone /app/ui/
COPY --from=ui /ui/.next/static     /app/ui/.next/static
COPY --from=ui /ui/public           /app/ui/public

# Node check, at build time: every executable named `node` in the image must be a 7 December 2026 security release (24.24.0 or 22.24.0).
# A node that arrives later through a new dependency or an upstream change fails the build instead of shipping.
RUN set -eu; n=0; \
    for f in $(find / -xdev -type f -name node -perm -u+x 2>/dev/null); do \
      v="$("$f" --version)"; echo "node: $f $v"; n=$((n+1)); \
      case "$v" in v24.24.0|v22.24.0) ;; *) echo "FATAL: $f is $v, not a 7 December 2026 release"; exit 1;; esac; \
    done; \
    test "$n" -ge 2 || { echo "FATAL: expected at least two node binaries, found $n"; exit 1; }

# `agent` is the product's user (gateway and console); every agent process gets its own session uid on top.
# The container starts as root and the entrypoint drops privileges per process (the per-session uid switch
# needs root). Cloudron's root filesystem is READ-ONLY, and upstream's entrypoint writes two paths in it on
# every boot (measured locally): /env and /etc/profile.d/hr-environment.sh. Neither patches upstream: /env is a
# symlink into the data volume (start.sh creates the target) and the profile file a symlink into /run.
# Everything under /app is root's and writable by nobody else (GHSA-mm72-wr37-26pv: root runs the entrypoint and the runner
# from here). Compiled here because nobody can write __pycache__ at run time. The prompt launchers run as each session's uid
# and are read-only to everyone. Next's cache, the one place upstream lets the product write under /app, is a link into
# /run (start.sh makes it, owned by the product's user); Cloudron's root filesystem is read-only anyway.
RUN useradd -M -u 10001 agent \
 && rm -rf /home/agent && ln -s /app/data/home /home/agent \
 && ln -s /app/data/.hr-env /env \
 && ln -s /app/data /data \
 && rm -rf /var/tmp && ln -s /tmp /var/tmp \
 && rm -f /etc/profile.d/hr-environment.sh && ln -s /run/hr-environment.sh /etc/profile.d/hr-environment.sh \
 && rm -rf /root/.npm /root/.cache \
 && rm -rf /app/ui/.next/cache && ln -s /run/hr-next-cache /app/ui/.next/cache \
 && chown -R root:root /app && chmod -R go-w,a+rX /app \
 && chmod 0444 /app/runner/prompt_launcher.py /app/runner/prompt_launcher.mjs /app/runner/prompt_preload.cjs \
 && chmod 0555 /app/runner/prompt_argv.so \
 && /usr/local/bin/python3 -m compileall -q /app/gateway /app/runner \
 && test -n "$(find /app/runner/__pycache__ -name '*.cpython-312.pyc' -print -quit)" \
 && chmod -R a+rX /opt/harnessrouter

ENV HOME=/home/agent HR_DATA_DIR=/app/data HARNESS_WORKSPACE=/app/data/workspaces
EXPOSE 3000

# `/var/tmp` -> `/tmp`: Cloudron's root is read-only and only /tmp and /run are writable, and upstream's entrypoint chowns
# /tmp, /var/tmp and /dev/shm on every boot (a read-only /var/tmp aborted it: measured on the lab, 2026-10-31).
# `/data` -> `/app/data` is a safety net: a few of upstream's defaults (the auth store, four opt-in backends' venvs)
# are literal /data paths, and /data does not exist on a read-only root. start.sh sets the important ones explicitly.
# start.sh prepares the volume, installs the egress firewall, drops CLOUDRON_* and execs upstream's entrypoint.
COPY start.sh /app/pkg/start.sh
COPY test/containment.sh /app/pkg/test/containment.sh
RUN chmod 0755 /app/pkg/start.sh /app/pkg/test/containment.sh
CMD ["/app/pkg/start.sh"]
