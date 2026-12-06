# Odoo 20 (Community + Enterprise single-tree source) runtime image.
# Build context = repo root (docker build -f deploy/Dockerfile .). Contains python deps + our custom-addons.
# The proprietary Odoo source is NOT in the image: it is bind-mounted at /opt/odoo-src (see docker-compose.yml).
FROM python:3.12-slim-bookworm

# links the GHCR package to this repo so the workflow's GITHUB_TOKEN can pull it
LABEL org.opencontainers.image.source="https://github.com/emtek-lk/odoo"

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/opt/odoo-src \
    LANG=C.UTF-8

# System libraries (build deps for python-ldap/lxml/psycopg2, runtime libs, fonts, node for rtlcss)
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential libpq-dev libldap2-dev libsasl2-dev libxml2-dev libxslt1-dev libjpeg-dev \
        libmagic1 ca-certificates curl gnupg fonts-liberation fonts-dejavu-core \
        nodejs npm \
    && rm -rf /var/lib/apt/lists/*

# PostgreSQL 18 client tools (psql/pg_dump/pg_restore) - must be >= the server that made the backups
RUN curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --dearmor -o /usr/share/keyrings/pgdg.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/pgdg.gpg] https://apt.postgresql.org/pub/repos/apt bookworm-pgdg main" > /etc/apt/sources.list.d/pgdg.list \
    && apt-get update && apt-get install -y --no-install-recommends postgresql-client-18 \
    && rm -rf /var/lib/apt/lists/*

# wkhtmltopdf 0.12.6.1 (patched Qt build, required by Odoo for PDF reports)
RUN ARCH="$(dpkg --print-architecture)" \
    && curl -fsSL -o /tmp/wkhtmltox.deb "https://github.com/wkhtmltopdf/packaging/releases/download/0.12.6.1-3/wkhtmltox_0.12.6.1-3.bookworm_${ARCH}.deb" \
    && apt-get update && apt-get install -y --no-install-recommends /tmp/wkhtmltox.deb \
    && rm -rf /var/lib/apt/lists/* /tmp/wkhtmltox.deb

RUN npm install -g rtlcss && npm cache clean --force

# Python dependencies (deploy/requirements.txt = requirements.txt of the Odoo 20.0 source, LGPL)
COPY deploy/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt \
    && pip install --no-cache-dir pdfminer.six markdown2   # optional: PDF attachment indexing, markdown rendering (AI/Documents apps)

# Non-root runtime user; /var/lib/odoo holds the filestore + sessions (mounted as a volume)
RUN useradd -m -u 1000 -d /var/lib/odoo -s /bin/bash odoo \
    && mkdir -p /etc/odoo /opt/odoo-src /opt/custom-addons \
    && chown -R odoo:odoo /var/lib/odoo
# Our custom modules are baked in, so one image push = one deploy
COPY --chown=odoo:odoo custom-addons /opt/custom-addons
USER odoo
VOLUME /var/lib/odoo
EXPOSE 8069 8072
CMD ["python", "-m", "odoo", "-c", "/etc/odoo/odoo.conf"]
