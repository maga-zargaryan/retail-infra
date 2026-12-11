# retail-infra

> Part of **Retail Store** · [retail-app](https://github.com/maga-zargaryan/retail-app) (source) · [retail-bootstrap](https://github.com/maga-zargaryan/retail-bootstrap) → [retail-platform-infra](https://github.com/maga-zargaryan/retail-platform-infra) → **retail-infra**
>
> See [retail-app](https://github.com/maga-zargaryan/retail-app) for how the layers fit together.

The running store, per environment: five ECS Fargate services, their data stores,
the public load balancer, DNS and alarms. Builds on the VPC, keys, certificate and
image repositories of retail-platform-infra.

```text
terraform/
├── modules/
│   ├── workload/      # cluster, Service Connect, security groups, RDS, ElastiCache,
│   │                  # DynamoDB, SQS, ALB (+WAF), DNS, alarms; one call per service
│   └── ecs-service/   # one microservice: task definition, service, roles, logs, autoscaling
└── environments/
    ├── dev/           # state infra/dev,  config terraform.tfvars
    └── prod/          # state infra/prod, config terraform.tfvars
```

## How the projects link

Four repositories, applied in this order. Each one hands its outputs to the next through **SSM Parameter Store** (`/retail-store/...`), never through another repo's Terraform state. Images travel through **ECR**; the version that runs is chosen in retail-infra.

```mermaid
flowchart LR
  B["retail-bootstrap<br/>state bucket · CI roles · GitHub settings · DNS zone"]
  P["retail-platform-infra<br/>ECR · VPC · endpoints · KMS · certificate"]
  A["retail-app<br/>5 services · tests · scans · images"]
  I["retail-infra<br/>ECS · databases · queue · ALB · alarms"]
  B -- "SSM: zone, boundary<br/>OIDC roles" --> P
  B -- "OIDC release role" --> A
  P -- "SSM: VPC, subnets, KMS, cert" --> I
  P -- "ECR repositories" --> A
  A -- "image svc:X.Y.Z<br/>(tag svc/vX.Y.Z)" --> I
  style I stroke-width:4px
```

| Repository | Gives | Takes |
|---|---|---|
| [retail-bootstrap](https://github.com/maga-zargaryan/retail-bootstrap) | state bucket, CI roles (OIDC), GitHub environments, `/retail-store/route53_*` | nothing (applied by an admin, locally) |
| [retail-platform-infra](https://github.com/maga-zargaryan/retail-platform-infra) | ECR repos, `/retail-store/<env>/*` (VPC, subnets, KMS, certificate) | bootstrap roles and zone |
| [retail-app](https://github.com/maga-zargaryan/retail-app) | images `retail-store/<svc>:X.Y.Z` in ECR | ECR repos, release role |
| [retail-infra](https://github.com/maga-zargaryan/retail-infra) | the running shop at `dev.shop.margarita.c-loud.am` | everything above, and `service_versions` picks the images |

Full guide with every diagram: [retail-app/docs](https://github.com/maga-zargaryan/retail-app/tree/main/docs) · one-page [cheat sheet](https://github.com/maga-zargaryan/retail-app/blob/main/docs/cheatsheet.md).

## Documentation

| Document | Contents |
|---|---|
| [docs/workload.md](docs/workload.md) | Every service's configuration, data stores, security groups, edge, alarms |
| [docs/operations.md](docs/operations.md) | Deploy, release a version, inspect, destroy, common problems |

Whole-project documentation: [retail-app/docs](https://github.com/maga-zargaryan/retail-app/tree/main/docs).

## Architecture

```text
 Browser ── HTTPS ──► Route53 (dev.)shop.margarita.c-loud.am
                         │ alias
                  ┌──────▼──────┐  public subnets, TLS 1.3/1.2, HTTP→HTTPS, WAF (prod)
                  │     ALB     │
                  └──────┬──────┘
 ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ┼ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─  app subnets (no internet route)
                      ┌──▼──┐
                      │ ui  │──────────┬────────────┬─────────────┐   Service Connect
                      └─────┘          │            │             │   http://<svc>:8080
                   ┌─────────┐    ┌────▼───┐   ┌────▼─────┐   ┌───▼────┐
                   │ catalog │    │  cart  │   │ checkout │──►│ orders │
                   └────┬────┘    └────┬───┘   └────┬─────┘   └─┬────┬─┘
 ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─┼─ ─ ─ ─ ─ ─ ─ ┼ ─ ─ ─ ─ ─ ─┼─ ─ ─ ─ ─ ─ ┼ ─ ─┼ ─  db subnets / AWS APIs
                   RDS MySQL      DynamoDB      ElastiCache    RDS     SQS (+DLQ)
                                  (gateway ep)  Valkey, TLS    Postgres (interface ep)
```

## Design

| Decision | Why |
|---|---|
| ECS Fargate on ARM64 (Graviton) | No servers to patch; cheaper per vCPU; images are built for arm64 |
| Service Connect | Services call each other by name (`http://orders:8080`) with retries and per-call metrics, no internal load balancers |
| One security group per service and data store | Only the calls in the diagram are allowed; tasks have no internet egress |
| Execution role vs task role per service | ECS may pull only that service's image, write its logs and read its own DB secret; the app gets only its own table (cart) or queue (orders) |
| RDS-managed master passwords | Generated and stored by RDS in Secrets Manager (KMS); never in Terraform state; injected by ECS as `secrets` |
| Everything encrypted with the environment key | RDS, ElastiCache (also TLS in transit), DynamoDB, SQS, SNS, logs |
| `wait_for_steady_state` + circuit breaker with rollback | An apply only succeeds once services are healthy; a bad version rolls back by itself |
| `service_versions` map | Each microservice is pinned to a released, immutable ECR tag and deployed on its own |
| `protect_data = false` | Environments are built for a test and destroyed straight after |

## Environments

| | dev | prod |
|---|---|---|
| Tasks per service | 1 (max 2) | 2 (max 4), two AZs |
| RDS | db.t4g.micro, single AZ | db.t4g.small, Multi-AZ, 7-day backups |
| ElastiCache | 1 node | primary + replica, automatic failover |
| WAF | off | AWS managed rules + rate limit |
| Logs | 7 days | 30 days |

## Contract

Reads only from SSM (never another layer's state):
`/retail-store/<env>/*` and `/retail-store/shared/ecr/<service>` from retail-platform-infra,
`/retail-store/boundary_arn` from retail-bootstrap. Every IAM role created here is named
`retail-workload-*` and carries that permissions boundary.

## Releasing a service

```text
retail-app: git tag cart/v1.1.0 ─► image retail-store/cart:1.1.0 in ECR
retail-infra: PR  service_versions.cart = "1.1.0" in environments/dev ─► merge ─► dev deploy + smoke test
              PR  same change in environments/prod ─► merge ─► approval ─► prod
```

## Workflows

| Workflow | Trigger | What it does |
|---|---|---|
| `pr.yml` | pull request to `main` | fmt, validate, tflint, Trivy; read-only plan per environment (prod only when `PRODUCTION_ENABLED`); single required check `ci` |
| `deploy.yml` | push to `main` (terraform changes), manual | apply dev → smoke test → prod plan stored in S3 → approval → apply that exact plan → smoke test |
| `destroy.yml` | manual, type the environment to confirm | destroy one environment; run before destroying it in retail-platform-infra |

Alarm emails go to the `ALERT_EMAIL` environment secret (set by retail-bootstrap),
passed as `TF_VAR_alert_email`; the address is never committed.

## Order of operations

```text
up:    platform shared → platform dev → release images (retail-app tags) → infra dev
down:  infra dev (destroy.yml) → platform dev → platform shared
```
