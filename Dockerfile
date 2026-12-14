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
      apertium-cat apertium-oci apertium-fra apertium-bre \
      apertium-fra-eng apertium-eng-cat apertium-fra-cat \
      apertium-oci-cat apertium-oci-fra apertium-br-fr \
    && npm install --global yarn@1.22.22 \
    && rm -rf /var/lib/apt/lists/*

# Compile the Kabyle morphology (latest master) and the Kabyle-English transfer pair (latest main).
RUN git clone --depth=1 --branch master https://github.com/athmanemokraoui/apertium-kab.git /opt/apertium-kab \
    && cd /opt/apertium-kab && autoreconf -fvi && ./configure --prefix=/usr \
    && make -j"$(nproc)" && make install

# The kab-eng mode uses `-u 2`, which leaves the persistent APy pipeline waiting
# instead of emitting its NUL-delimited response. Strip `-u 2` so APy handles it directly.
RUN git clone --depth=1 --branch main https://github.com/athmanemokraoui/apertium-kab-eng.git /opt/apertium-kab-eng \
    && sed -i 's/apertium-tagger -u 2 -g/apertium-tagger -g/' /opt/apertium-kab-eng/modes.xml \
    && cd /opt/apertium-kab-eng && autoreconf -fvi && ./configure --prefix=/usr \
    && make -j"$(nproc)" && make install

# Install the official APy server and build its language-name database.
RUN git clone --depth=1 https://github.com/apertium/apertium-apy.git /opt/apertium-apy \
    && cd /opt/apertium-apy && make langNames.db \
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
    for pair in 'eng|fra' 'fra|eng' 'eng|cat' 'cat|eng' 'fra|cat' 'cat|fra' 'oci|cat' 'cat|oci' 'oci|fra' 'fra|oci' 'bre|fra'; do \
      curl --fail --silent --show-error --max-time 60 \
        --data-urlencode "langpair=$pair" --data 'q=test' \
        http://127.0.0.1:2737/translate | grep -q '"responseStatus": 200'; \
    done; \
    for chain in 'kab|cat' 'bre|kab'; do \
      curl --fail --silent --show-error --max-time 120 \
        --data-urlencode "langpairs=$chain" --data 'q=test' \
        http://127.0.0.1:2737/translateChain | grep -q '"responseStatus": 200'; \
    done; \
    BUILD_APY_URL=http://127.0.0.1:2737 yarn build --prod; \
    kill "$APY_PID" 2>/dev/null || true

COPY render/nginx.conf.template /opt/nginx.conf.template
COPY render/entrypoint.sh /opt/entrypoint.sh
RUN chmod +x /opt/entrypoint.sh

EXPOSE 10000
ENTRYPOINT ["/opt/entrypoint.sh"]
