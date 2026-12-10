# Workload reference

What `terraform/modules/workload` creates for one environment, and how each
service is configured.

## Services

| Service | CPU / memory (dev) | Health check | Configuration (environment) | Secrets (from RDS-managed secret) | Task role can |
|---|---|---|---|---|---|
| ui | 0.5 vCPU / 1 GB | `/actuator/health` | `RETAIL_UI_ENDPOINTS_{CATALOG,CARTS,CHECKOUT,ORDERS}=http://<svc>:8080` | – | ECS Exec only |
| catalog | 0.25 / 0.5 GB | `/health` | `RETAIL_CATALOG_PERSISTENCE_PROVIDER=mysql`, `…_ENDPOINT`, `…_DB_NAME` | `…_USER`, `…_PASSWORD` | ECS Exec only |
| cart | 0.5 / 1 GB | `/actuator/health` | `RETAIL_CART_PERSISTENCE_PROVIDER=dynamodb`, `…_DYNAMODB_TABLE_NAME`, `…_CREATE_TABLE=false` | – | read/write its table + index |
| checkout | 0.25 / 0.5 GB | `/health` | `RETAIL_CHECKOUT_PERSISTENCE_PROVIDER=redis`, `…_REDIS_URL=rediss://…:6379`, `RETAIL_CHECKOUT_ENDPOINTS_ORDERS` | – | ECS Exec only |
| orders | 0.5 / 1 GB | `/actuator/health` | `RETAIL_ORDERS_PERSISTENCE_PROVIDER=postgres`, `…_ENDPOINT`, `…_NAME`, `RETAIL_ORDERS_MESSAGING_PROVIDER=sqs`, `…_SQS_TOPIC` | `…_USERNAME`, `…_PASSWORD` | send to its queue |

Every task also gets `AWS_REGION`, runs on ARM64, logs to `/retail-store/<env>/<service>`
(KMS-encrypted) and autoscales on CPU (target 70 %).

### Start order

Service Connect gives a task the names of the services that exist when it starts, so
the module creates services in call order:

```text
module.backend   catalog, cart, orders      (call nobody)
module.checkout  checkout                   (calls orders)
module.frontend  ui                         (calls all four; also needs the HTTPS listener)
```

### Deployments

- `wait_for_steady_state`: an apply finishes only when the new tasks are healthy.
- Deployment circuit breaker with rollback: a version that never becomes healthy is
  rolled back automatically and the apply fails.
- Autoscaling owns `desired_count` after the first deployment (`ignore_changes`).

## Data stores

| Store | Resource | Notes |
|---|---|---|
| catalog DB | `retail-<env>-catalog` RDS MySQL 8.4, gp3, autoscaling storage | Master password managed by RDS in Secrets Manager; tables created by the service on start |
| orders DB | `retail-<env>-orders` RDS PostgreSQL 17 | Same; schema migrated by Flyway on start; TLS enforced by default |
| checkout cache | `retail-<env>-checkout` ElastiCache Valkey 8 | TLS in transit and at-rest encryption; failover when 2+ nodes |
| carts | `retail-<env>-carts` DynamoDB, on demand | Hash key `id`, index `idx_global_customerId`; point-in-time recovery |
| order events | `retail-<env>-orders-events` SQS (+ `-dlq`, 5 receives) | KMS-encrypted; 14-day DLQ retention |

## Security groups

| Group | Inbound | Outbound |
|---|---|---|
| `retail-<env>-alb` | 443, 80 from anywhere | 8080 → ui |
| `retail-<env>-ui` | 8080 ← ALB | 8080 → catalog, cart, checkout, orders; 443 → endpoints, S3 |
| `retail-<env>-catalog` | 8080 ← ui | 3306 → catalog-db; 443 → endpoints, S3 |
| `retail-<env>-cart` | 8080 ← ui | 443 → endpoints, S3, DynamoDB |
| `retail-<env>-checkout` | 8080 ← ui | 8080 → orders; 6379 → cache; 443 → endpoints, S3 |
| `retail-<env>-orders` | 8080 ← ui, checkout | 5432 → orders-db; 443 → endpoints, S3 |
| `retail-<env>-{catalog-db,orders-db,checkout-cache}` | its port ← its service only | none |

## Edge

- ALB `retail-<env>`: HTTPS listener (policy `ELBSecurityPolicy-TLS13-1-2-2021-06`, ACM
  certificate from the platform), HTTP listener redirecting to HTTPS, invalid headers dropped,
  access logs to `retail-workload-<env>-alb-logs-<account>` (SSE-S3, expiring).
- Route53 A alias `(dev.)shop.margarita.c-loud.am` → ALB.
- WAF (when `enable_waf`): AWS IP reputation list, common rule set, known bad inputs, 1000
  requests / 5 min per IP.

## Alarms

All send to the `retail-<env>-alerts` SNS topic (KMS-encrypted, email subscription from
`ALERT_EMAIL`):

| Alarm | Fires when |
|---|---|
| `alb-5xx`, `ui-5xx` | more than 10 errors in 5 minutes |
| `ui-latency` | average response time above 2 s |
| `ui-unhealthy` | any unhealthy ui target |
| `<service>-cpu`, `<service>-memory` | above 85 % |
| `<db>-db-cpu`, `<db>-db-storage` | CPU above 80 %, free storage below 2 GiB |
| `checkout-cache-cpu` | Valkey engine CPU above 80 % |
| `orders-events-dlq` | any message in the dead-letter queue |
