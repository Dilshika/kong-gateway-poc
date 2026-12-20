#!/bin/sh

set -eu

# Fail startup if any required secret is missing
: "${KONG_PAYMENT_JWT_SECRET:?Payment secret is missing}"
: "${KONG_INVENTORY_JWT_SECRET:?Inventory secret is missing}"
: "${KONG_USER_JWT_SECRET:?User secret is missing}"

umask 077

# Generate declarative configuration
envsubst '${KONG_PAYMENT_JWT_SECRET} ${KONG_INVENTORY_JWT_SECRET} ${KONG_USER_JWT_SECRET}' \
    < /etc/kong/kong.template.yaml \
    > /tmp/kong.yaml

# Validate configuration
kong config parse /tmp/kong.yaml > /dev/null

# Start Kong using its original entrypoint
exec /docker-entrypoint.sh "$@"