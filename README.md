# Kong Gateway DB-less POC

Proof of Concept for routing and authorizing API traffic through **Kong Gateway (DB-less mode)** across three backend microservices (`payment-service`, `inventory-service`, `master-data-service`) using **three distinct JWT auth domains** via declarative `kong.yml` configuration.

## Architecture Diagram

```mermaid
flowchart LR
    Client["Client / Frontend\n(Bearer JWT)"] -->|HTTP :8000| Kong["Kong Gateway\n(DB-less Mode)"]
    Admin["Admin / Dev"] -->|HTTP :8001| Kong

    subgraph Config ["Declarative Config"]
        YAML["etc/kong/kong.yml"]
    end
    YAML -.->|Loaded in memory| Kong

    subgraph Auth ["JWT Consumers & ACL Groups"]
        PAuth["payment-auth\n(iss: auth.payment.local)\ngroup: payment-domain"]
        IAuth["inventory-auth\n(iss: auth.inventory.local)\ngroup: inventory-domain"]
        UAuth["user-auth\n(iss: auth.user.local)\ngroup: user-domain"]
    end

    Kong -.->|Verify JWT + ACL| Auth

    Kong -->|"JWT: payment-domain\nPOST /transaction/initiate\nPOST /transaction/proceed\nGET /transaction/:userId"| Payment["payment-service\n(:3001)"]
    Kong -->|"JWT: inventory-domain\nGET /product/:id\nPUT /product/:id\nPOST /product/:id"| Inventory["inventory-service\n(:3002)"]
    Kong -->|"JWT: inventory-domain\nGET /warehouse/:id"| MasterData["master-data-service\n(:3003)"]
    Kong -->|"JWT: user-domain\nGET /user/:id\nPUT /user/:id"| MasterData
```

## Project Structure

```text
kong-gateway-poc/
├── kong.yml       # Declarative services, routes, consumers, JWT & ACL plugins
├── kong-dbless.yml           # Docker Compose file
└── README.md
```

## Auth Domains & Authorization Model

Each external auth domain is modeled as a Kong **Consumer** with its own `jwt_secrets` entry (matched by the JWT `iss` claim) and an **ACL Group**. Routes enforce both the `jwt` plugin (signature + `exp` verification) and the `acl` plugin (domain restriction), returning `403 Forbidden` if a valid token from the wrong domain is presented.

| Consumer (Auth Domain) | JWT Issuer (`iss`) | ACL Group | Authorized Services & Routes |
| :--- | :--- | :--- | :--- |
| **`payment-auth`** | `https://auth.payment.local` | `payment-domain` | `payment-service` (all routes) |
| **`inventory-auth`** | `https://auth.inventory.local` | `inventory-domain` | `inventory-service` (all routes), `master-data-service` (`GET /warehouse/:id`) |
| **`user-auth`** | `https://auth.user.local` | `user-domain` | `master-data-service` (`GET /user/:id`, `PUT /user/:id`) |

## Configured Routes

| Service | Upstream URL | Method | Route Path | Required Auth Group | Description |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **payment-service** | `http://payment-service:3001` | `POST` | `/transaction/initiate` | `payment-domain` | Initial call before starting the real payment |
| **payment-service** | `http://payment-service:3001` | `POST` | `/transaction/proceed` | `payment-domain` | Proceed with payment after confirmation |
| **payment-service** | `http://payment-service:3001` | `GET` | `/transaction/:userId` | `payment-domain` | Retrieve transactions for a specific user |
| **inventory-service** | `http://inventory-service:3002` | `GET` | `/product/:id` | `inventory-domain` | Get product details by ID |
| **inventory-service** | `http://inventory-service:3002` | `PUT` | `/product/:id` | `inventory-domain` | Update product (`{ price, quantity, serial_no }`) |
| **inventory-service** | `http://inventory-service:3002` | `POST` | `/product/:id` | `inventory-domain` | Create/submit product (`{ product: Product }`) |
| **master-data-service** | `http://master-data-service:3003` | `GET` | `/warehouse/:id` | `inventory-domain` | Get warehouse details by ID (shares `inventory-auth` JWT) |
| **master-data-service** | `http://master-data-service:3003` | `GET` | `/user/:id` | `user-domain` | Get user details by ID |
| **master-data-service** | `http://master-data-service:3003` | `PUT` | `/user/:id` | `user-domain` | Update user (`{ username, email, address }`) |

## Prerequisites

- Docker & Docker Compose (`docker compose` v2 or `docker-compose` v1)
- Node.js (optional, for generating simulated local JWTs)

## Running the Gateway

1. **Start Kong in DB-less mode:**
   ```bash
   docker compose -f kong-dbless.yml up -d
   ```
   *(If using standalone Compose v1, run `docker-compose -f kong-dbless.yml up -d`.)*

2. **Verify Kong is running and healthy:**
   ```bash
   curl -i http://localhost:8001/status
   ```

3. **View logs:**
   ```bash
   docker compose -f kong-dbless.yml logs -f kong
   ```

4. **Hot-reload `kong.yml` without restarting:**
   ```bash
   curl -i -X POST http://localhost:8001/config --form config=@etc/kong/kong.yml
   ```

5. **Stop the gateway:**
   ```bash
   docker compose -f kong-dbless.yml down
   ```

## Generating Simulated JWTs

Generate three distinct tokens representing the three auth domains and export them in your shell:

```bash
node -e '
const crypto = require("crypto");
function makeJwt(iss, secret, sub) {
  const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString("base64url");
  const header = b64({ alg: "HS256", typ: "JWT" });
  const payload = b64({ iss, sub, exp: Math.floor(Date.now() / 1000) + 3600 });
  const sig = crypto.createHmac("sha256", secret).update(`${header}.${payload}`).digest("base64url");
  return `${header}.${payload}.${sig}`;
}
console.log("PAYMENT_TOKEN="   + makeJwt("[https://auth.payment.local](https://auth.payment.local)",   "payment-super-secret-key-change-me",   "svc-payment"));
console.log("INVENTORY_TOKEN=" + makeJwt("[https://auth.inventory.local](https://auth.inventory.local)", "inventory-super-secret-key-change-me", "svc-inventory"));
console.log("USER_TOKEN="      + makeJwt("[https://auth.user.local](https://auth.user.local)",      "user-super-secret-key-change-me",      "user-123"));
'
```

Export the printed values:
```bash
export PAYMENT_TOKEN="<paste-payment-token>"
export INVENTORY_TOKEN="<paste-inventory-token>"
export USER_TOKEN="<paste-user-token>"
```

## Testing Routes (`curl`)

### Payment Service (`payment-domain`)
```bash
# Initiate payment
curl -X POST http://localhost:8000/transaction/initiate \
  -H "Authorization: Bearer $PAYMENT_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"amount": 100, "currency": "USD"}'

# Proceed payment
curl -X POST http://localhost:8000/transaction/proceed \
  -H "Authorization: Bearer $PAYMENT_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"transactionId": "txn-123", "confirmed": true}'

# Get transactions by userId
curl http://localhost:8000/transaction/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $PAYMENT_TOKEN"
```

### Inventory Service (`inventory-domain`)
```bash
# Get product
curl http://localhost:8000/product/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $INVENTORY_TOKEN"

# Update product
curl -X PUT http://localhost:8000/product/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $INVENTORY_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"price": 49.99, "quantity": 10, "serial_no": "550e8400-e29b-41d4-a716-446655440000"}'

# Create/post product
curl -X POST http://localhost:8000/product/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $INVENTORY_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"product": {"name": "Sample Item", "price": 49.99}}'
```

### Master Data Service (Mixed Auth Domains)
```bash
# Get warehouse (uses INVENTORY_TOKEN)
curl http://localhost:8000/warehouse/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $INVENTORY_TOKEN"

# Get user (uses USER_TOKEN)
curl http://localhost:8000/user/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $USER_TOKEN"

# Update user (uses USER_TOKEN)
curl -X PUT http://localhost:8000/user/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $USER_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"username": "dilshika", "email": "dilshika@example.com", "address": {"city": "Colombo"}}'
```

### Verify Cross-Domain Rejection (`403 Forbidden`)
```bash
# Payment token on warehouse route (expects inventory-domain)
curl -i http://localhost:8000/warehouse/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $PAYMENT_TOKEN"

# User token on inventory route (expects inventory-domain)
curl -i http://localhost:8000/product/550e8400-e29b-41d4-a716-446655440000 \
  -H "Authorization: Bearer $USER_TOKEN"
```

The below is an additional part I have tried out apart from the POC - In future, planning to do a POC with Kubernetes and this part POC will be inside the folder kong. Both have separate dockerfiles you can try out

## Official Documentation

Kong Gateway includes a **native Vault / Secrets Management** feature that lets you store and reference secrets (via environment variables, Konnect Config Store, HashiCorp Vault, AWS Secrets Manager, GCP Secret Manager, etc.) without exposing them in plaintext.

> **Important:** Prefer Kong's native Vault whenever possible. **Only use the startup substitution (`envsubst`) approach below if Kong's native Vault does not support runtime secret replacement for your specific field or Kong version** (for example, `jwt_secrets`).

* [Secrets management with Kong Gateway](https://developer.konghq.com/gateway/secrets-management/)
* [Vaults entity & referenceable fields](https://developer.konghq.com/gateway/entities/vault/)

---

## Generate Kong YAML at Container Startup

This is the recommended fallback approach if your Kong version doesn't support Vault references in `jwt_secrets`. Instead of committing plaintext secrets or relying on runtime Vault lookups for JWT signing keys, a custom entrypoint generates `/tmp/kong.yaml` at startup using `envsubst`.

### Project Structure

```text
kong/
├── .env
├── .gitignore
├── Dockerfile
├── docker-compose.yaml
├── kong.template.yaml
└── entrypoint.sh
