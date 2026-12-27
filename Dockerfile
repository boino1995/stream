FROM node:22-bookworm-slim

ENV NODE_ENV=production \
    APP_HOME=/app
ENV PIP_BREAK_SYSTEM_PACKAGES=1 \
    PIP_NO_CACHE_DIR=1
    
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       python3 \
       python3-pip \
       python3-venv \
       ca-certificates \
       git \
       unzip \
    && ln -sf /usr/bin/python3 /usr/local/bin/python \
    && mkdir -p /var/www/html /var/log/app "$APP_HOME" \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh

EXPOSE 8686 8687 7777
CMD ["/app/entrypoint.sh"]
