# Operations

## Deploy

| What | How |
|---|---|
| Whole environment | Merge a Terraform change to `main`, or Actions → Deploy → Run workflow |
| New version of one service | Release it in retail-app (`git tag <service>/vX.Y.Z`), then PR changing `service_versions.<service>` in `terraform/environments/dev/terraform.tfvars` |
| Promote to prod | Same one-line change in `environments/prod`, merge, approve the `production` environment |
| Roll back | Set the previous version and merge (a never-healthy version is rolled back automatically anyway) |
| Resize a service | Change `service_sizing.<service>` (cpu, memory, counts) |

Prerequisites: the platform stacks (`shared`, `<env>`) are deployed and every version in
`service_versions` exists in ECR.

After the apply, `.github/scripts/smoke-test.sh` checks `/` and `/catalog` through the
public URL, retrying for up to five minutes.

## Inspect

```bash
aws ecs describe-services --cluster retail-dev --services ui catalog cart checkout orders \
  --query 'services[].[serviceName,runningCount,desiredCount,deployments[0].rolloutState]' --output table
aws logs tail /retail-store/dev/orders --since 30m
aws ecs execute-command --cluster retail-dev --task <task-id> --container orders --interactive --command /bin/sh
```

Database credentials: Secrets Manager secret `rds!db-…` linked from the RDS instance
(`master_user_secret`). Nobody needs them for normal operation.

## Destroy

Actions → Destroy → environment `dev` (type `dev` again). Run it **before** destroying the
same environment in retail-platform-infra. With `protect_data = false` everything goes in
one run, including RDS (no final snapshot), the log bucket and the Secrets Manager secrets.

## Common problems

| Symptom | Fix |
|---|---|
| Plan: `reading SSM Parameter (/retail-store/dev/…)` | Deploy retail-platform-infra (`shared` and `dev`) first |
| Apply: image not found / tasks stuck pulling | The version in `service_versions` was not released (or was deleted with the ECR repositories): re-run its release |
| `UnknownHostException: <service>` in a caller's log | The caller started before the callee existed. Force a new deployment of the caller: `aws ecs update-service --cluster retail-dev --service ui --force-new-deployment` |
| Apply fails: deployment circuit breaker | The new tasks never became healthy: check the service's log group for the startup error |
| Smoke test fails on `/catalog` only | ui is up but cannot reach catalog or catalog cannot reach MySQL: check both logs |
