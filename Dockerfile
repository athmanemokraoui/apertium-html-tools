FROM ghcr.io/apertium/base:latest

LABEL org.opencontainers.image.title="Apertium Kabyle demo"
LABEL org.opencontainers.image.source="https://github.com/athmanemokraoui/apertium-html-tools"

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH"

RUN apt-get update && apt-get install -y --no-install-recommends \
      autoconf automake ca-certificates curl gettext-base git nginx nodejs npm \
      python3-pip python3-venv apertium-all-dev apertium-eng \
    && npm install --global yarn@1.22.22 \
    && rm -rf /var/lib/apt/lists/*

# Compile the Kabyle morphology and the Kabyle-English transfer pair.
ARG KAB_COMMIT=5c1da0b554eeccaf28e5111381ca86c1a2ad8c32
ARG KAB_ENG_COMMIT=7036835d7d71b79997c2a4be9da0708f6b92b0a3
RUN git clone --depth=1 https://github.com/athmanemokraoui/apertium-kab.git /opt/apertium-kab \
    && git -C /opt/apertium-kab fetch --depth=1 origin "$KAB_COMMIT" \
    && git -C /opt/apertium-kab checkout "$KAB_COMMIT" \
    && cd /opt/apertium-kab && autoreconf -fvi && ./configure --prefix=/usr \
    && make -j"$(nproc)" && make install

# The kab-eng mode shipped in this commit uses `-u 2`, which leaves the
# persistent APy pipeline waiting instead of emitting its NUL-delimited
# response. Keep the linguistic files, but use the working tagger command.
RUN git clone --depth=1 https://github.com/athmanemokraoui/apertium-kab-eng.git /opt/apertium-kab-eng \
    && git -C /opt/apertium-kab-eng fetch --depth=1 origin "$KAB_ENG_COMMIT" \
    && git -C /opt/apertium-kab-eng checkout "$KAB_ENG_COMMIT" \
    && sed -i 's/apertium-tagger -u 2 -g/apertium-tagger -g/' /opt/apertium-kab-eng/modes.xml \
    && cd /opt/apertium-kab-eng && autoreconf -fvi && ./configure --prefix=/usr \
    && make -j"$(nproc)" && make install

# Install the official APy server and build its language-name database.
RUN git clone --depth=1 https://github.com/apertium/apertium-apy.git /opt/apertium-apy \
    && cd /opt/apertium-apy && make langNames.db \
    && sed -i "s/if 'ca-oc@aran' in mode_str:/if os.path.basename(mode_path) == 'kab-eng.mode' or 'ca-oc@aran' in mode_str:/" apertium_apy/utils/translation.py \
    && python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir 'tornado>=4.2,<7' \
    && /opt/venv/bin/pip install --no-cache-dir .

WORKDIR /opt/app
COPY package.json yarn.lock ./
RUN yarn install --frozen-lockfile
COPY . ./

# APy supplies pair metadata while the static React bundle is built. The
# browser-facing URL remains /apy, as configured in config.ts.
RUN set -eux; \
    apertium-apy /usr/share/apertium/modes --port 2737 >/tmp/apy-build.log 2>&1 & \
    APY_PID=$!; \
    for i in $(seq 1 60); do curl --fail --silent http://127.0.0.1:2737/list >/dev/null && break; sleep 1; done; \
    curl --fail --silent http://127.0.0.1:2737/list >/dev/null; \
    curl --fail --silent --show-error \
      --data 'langpair=kab%7Ceng&q=Azul' \
      http://127.0.0.1:2737/translate | grep -q '"responseStatus": 200'; \
    BUILD_APY_URL=http://127.0.0.1:2737 yarn build --prod; \
    kill "$APY_PID" 2>/dev/null || true

COPY render/nginx.conf.template /opt/nginx.conf.template
COPY render/entrypoint.sh /opt/entrypoint.sh
RUN chmod +x /opt/entrypoint.sh

EXPOSE 10000
ENTRYPOINT ["/opt/entrypoint.sh"]
