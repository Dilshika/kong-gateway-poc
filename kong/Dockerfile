FROM kong:3.9

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends gettext-base \
    && rm -rf /var/lib/apt/lists/*

COPY kong.template.yaml /etc/kong/kong.template.yaml
COPY entrypoint.sh /custom-entrypoint.sh

RUN chmod +x /custom-entrypoint.sh

USER kong

ENTRYPOINT ["/custom-entrypoint.sh"]

CMD ["kong", "docker-start"]