
FROM ghcr.io/apertium/base:latest
# For fully reproducible builds, pin the base image by digest instead of :latest
# (docker pull ghcr.io/apertium/base:latest, then docker image inspect to read the
# digest, then FROM ghcr.io/apertium/base@sha256:...).

LABEL org.opencontainers.image.title="Apertium Kabyle demo"
LABEL org.opencontainers.image.source="https://github.com/kabyle-specs/apertium-html-tools"

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH"

# --------------------------------------------------
# System dependencies and language packages
# --------------------------------------------------

RUN apt-get update && apt-get install -y --no-install-recommends \
      autoconf automake ca-certificates curl gettext-base git nginx \
      nodejs npm python3-pip python3-venv apertium-all-dev apertium-eng \
      apertium-cat apertium-oci apertium-fra apertium-bre \
      apertium-fra-eng apertium-eng-cat apertium-fra-cat \
      apertium-oci-cat apertium-oci-fra apertium-br-fr \
    && npm install --global yarn@1.22.22 \
    && rm -rf /var/lib/apt/lists/*

# --------------------------------------------------
# Build Kabyle morphology
# --------------------------------------------------

# Commits pinned on 2026-12-16; bump them deliberately.
RUN git clone https://github.com/athmanemokraoui/apertium-kab.git \
      /opt/apertium-kab \
    && git -C /opt/apertium-kab checkout 9318236b8b20ebd9b2da6987ba536d7c15ded790 \
    && autoreconf -fvi \
    && ./configure --prefix=/usr \
    && make -j"$(nproc)" \
    && make install

# --------------------------------------------------
# Build Kabyle-English pair
# --------------------------------------------------

RUN git clone https://github.com/athmanemokraoui/apertium-kab-eng.git \
      /opt/apertium-kab-eng \
    && git -C /opt/apertium-kab-eng checkout c5d994fc547c0f30f88225a9534aabbba1e2623f \
    && sed -i 's/apertium-tagger -u 2 -g/apertium-tagger -g/' \
      /opt/apertium-kab-eng/modes.xml \
    && cd /opt/apertium-kab-eng \
    && autoreconf -fvi \
    && ./configure --prefix=/usr \
    && make -j"$(nproc)" \
    && make install

# --------------------------------------------------
# Install APy
# --------------------------------------------------

RUN git clone https://github.com/apertium/apertium-apy.git \
      /opt/apertium-apy \
    && git -C /opt/apertium-apy checkout d9b02fbfb02fad4bbdcf6f7b43ae5d66ceee988e \
    && cd /opt/apertium-apy \
    && make langNames.db \
    && python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir 'tornado>=4.2,<7' 'lxml' \
    && /opt/venv/bin/pip install --no-cache-dir .

# --------------------------------------------------
# Build frontend
# --------------------------------------------------

WORKDIR /opt/app

COPY package.json yarn.lock ./

RUN yarn install --frozen-lockfile

COPY . ./

# --------------------------------------------------
# APy integration and translation tests
# --------------------------------------------------

RUN set -eux; \
    apertium-apy /usr/share/apertium/modes --port 2737 \
      >/tmp/apy-build.log 2>&1 & \
    APY_PID=$!; \
    trap 'kill "$APY_PID" 2>/dev/null || true' EXIT; \
    for i in $(seq 1 60); do \
      curl --fail --silent http://127.0.0.1:2737/list >/dev/null && break; \
      sleep 1; \
    done; \
    curl --fail --silent http://127.0.0.1:2737/list >/dev/null; \
    \
    echo "===== Testing direct Kabyle-English ====="; \
    curl --fail --silent --show-error \
      --data 'langpair=kab%7Ceng&q=Azul' \
      http://127.0.0.1:2737/translate \
      | grep -q '"responseStatus": 200'; \
    \
    echo "===== Testing installed direct pairs ====="; \
    for pair in \
      'eng|fra' 'fra|eng' \
      'eng|cat' 'cat|eng' \
      'fra|cat' 'cat|fra' \
      'oci|cat' 'cat|oci' \
      'oci|fra' 'fra|oci' \
      'bre|fra'; do \
      echo "Testing $pair"; \
      curl --fail --silent --show-error --max-time 60 \
        --data-urlencode "langpair=$pair" \
        --data 'q=test' \
        http://127.0.0.1:2737/translate \
        | grep -q '"responseStatus": 200'; \
    done; \
    \
    echo "===== Testing existing translation chains ====="; \
    for chain in 'kab|cat' 'bre|kab'; do \
      echo "Testing $chain"; \
      curl --fail --silent --show-error --max-time 120 \
        --data-urlencode "langpairs=$chain" \
        --data 'q=test' \
        http://127.0.0.1:2737/translateChain \
        | grep -q '"responseStatus": 200'; \
    done; \
    \
    echo "===== Checking French to Breton ====="; \
    if curl --silent --show-error --max-time 120 \
      --data-urlencode 'langpair=fra|bre' \
      --data 'q=water' \
      http://127.0.0.1:2737/translate \
      | grep -q '"responseStatus": 200'; then \
      echo "French to Breton is available"; \
    else \
      echo "WARNING: French to Breton is not installed"; \
    fi; \
    \
    echo "===== Checking Kabyle to Breton pivot ====="; \
    if curl --silent --show-error --max-time 120 \
      --data-urlencode 'langpairs=kab|bre' \
      --data 'q=aman' \
      http://127.0.0.1:2737/translateChain \
      | grep -q '"responseStatus": 200'; then \
      echo "Kabyle to Breton pivot is available"; \
    else \
      echo "WARNING: No Kabyle to Breton route"; \
    fi; \
    \
    BUILD_APY_URL=http://127.0.0.1:2737 yarn build --prod

# --------------------------------------------------
# Nginx and startup
# --------------------------------------------------

COPY render/nginx.conf.template /opt/nginx.conf.template
COPY render/entrypoint.sh /opt/entrypoint.sh

RUN chmod +x /opt/entrypoint.sh

EXPOSE 10000

ENTRYPOINT ["/opt/entrypoint.sh"]
