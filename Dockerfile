# Session Open Group Server (session-pysogs) for Render, Koyeb or any Docker host.
FROM debian:trixie-slim

# Pinned upstream commit (dev branch, 2026-08-05). The "stable" branch dates from early 2023.
ARG SOGS_REF=75d0ef7c01b279d7eeb182cd8f3e45325f8f940c

ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=/opt/sogs

# The oxenmq / oxenc / session-util libraries are not on PyPI: they come from the official Session apt repo.
RUN set -eu; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl; \
    curl -fsSo /usr/share/keyrings/session-foundation.gpg https://deb.session.foundation/pub.gpg; \
    echo "deb [signed-by=/usr/share/keyrings/session-foundation.gpg] https://deb.session.foundation trixie main" \
        > /etc/apt/sources.list.d/session.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        python3 uwsgi uwsgi-plugin-python3 \
        python3-oxenmq python3-oxenc python3-session-util \
        python3-coloredlogs python3-uwsgidecorators python3-flask \
        python3-cryptography python3-nacl python3-pil python3-protobuf \
        python3-openssl python3-qrcode python3-better-profanity \
        python3-sqlalchemy python3-sqlalchemy-utils python3-psycopg2; \
    mkdir -p /opt/sogs; \
    curl -fsSL "https://github.com/session-foundation/session-pysogs/archive/${SOGS_REF}.tar.gz" \
        | tar -xz -C /opt/sogs --strip-components=1; \
    apt-get purge -y curl; \
    apt-get autoremove -y; \
    rm -rf /var/lib/apt/lists/*; \
    useradd --system --create-home --home-dir /data sogs

# Fail the build (not the live server) if a library is missing or incompatible.
# Note: uwsgidecorators imports the embedded `uwsgi` module, which only exists inside a running uWSGI process.
RUN python3 -c "import importlib.util, oxenmq, oxenc, session_util.onionreq, psycopg2; from session_util import xed25519; assert importlib.util.find_spec('uwsgidecorators') is not None"

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
# Strip Windows line endings in case the file was edited on Windows.
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh && chmod 755 /usr/local/bin/entrypoint.sh

USER sogs
WORKDIR /data
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
