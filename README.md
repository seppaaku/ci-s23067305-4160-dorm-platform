# Dorm Repairs Platform on AWS

**CSS4005 Cloud Infrastructure Construction — Final Project**
Miramuly Zharaskhan (s23067305) · variant `ci-s23067305-4160`

A small web service for dorm repair requests (with photo attachments), deployed and operated on AWS:
a k3s cluster on autoscaled VMs across two availability zones, a self-hosted PostgreSQL primary and
replica, CI/CD with security checks, and monitoring with alarms. Everything is built with Terraform.

> The full report (`REPORT.pdf`) contains the evidence for every claim below: screenshots, command
> output and test results.

## Variant

| Field | Value | How it is met |
|---|---|---|
| theme | Dorm repairs | FastAPI app: repair requests + photos in S3 |
| resource_prefix | `ci-s23067305-4160` | every resource name, Kubernetes names |
| vpc_cidr | `10.161.0.0/16` | 6 subnets: public / app / db × 2 AZ |
| cluster | k3s on autoscaled VMs | 1 server + agents in an Auto Scaling group (2–4) |
| traffic_pattern | spiky | HPA on pods (50% CPU) + ASG target tracking on nodes (60%) |
| database | PostgreSQL, self-hosted | primary in us-east-1a, streaming replica in us-east-1b |
| RPO / RTO | 1 h / 1 h | replica + hourly `pg_dump` to S3, daily EBS snapshots |
| backup retention | 7 days | S3 lifecycle + snapshot cleanup |
| alerts | CPU 70% · 5xx 5/min | CloudWatch alarms → SNS e-mail |
| password policy | min 13, symbol not required | PostgreSQL `passwordcheck` + app check + CI test |
| budget | $25 / month | single NAT, small t3 instances, AWS Budget alert |

## Architecture

```mermaid
flowchart TB
  user((User)) -->|HTTPS 443, HTTP 80 redirect| alb
  dev((Developer)) -->|PR / merge| gh[GitHub Actions]
  subgraph VPC["VPC 10.161.0.0/16, us-east-1"]
    subgraph AZA["us-east-1a"]
      pubA["public 10.161.1.0/24: ALB node, NAT GW"]
      appA["app 10.161.11.0/24: k3s server 10.161.11.10 + agent(s)"]
      dbA[("db 10.161.21.0/24: PG primary 10.161.21.10")]
    end
    subgraph AZB["us-east-1b"]
      pubB["public 10.161.2.0/24: ALB node"]
      appB["app 10.161.12.0/24: agent(s) from ASG"]
      dbB[("db 10.161.22.0/24: PG replica 10.161.22.10")]
    end
  end
  alb["ALB, self-signed TLS, health /readyz"] --> appA & appB
  appA & appB -->|5432 only from node SG| dbA
  dbA -->|streaming replication| dbB
  appA & appB -->|egress| pubA
  dbA -->|hourly pg_dump| s3[("S3 ci-s23067305-4160-data: items/, backups/")]
  appA & appB --> s3
  appA & appB --> sm[Secrets Manager]
  dbA & dbB --> sm
  gh -.jobs.-> runner["self-hosted runner on k3s server"] -->|push SHA| ecr[ECR]
  appA & appB & dbA & dbB --> cw["CloudWatch: logs, 4 alarms -> SNS email"]
```

**Path of one request:** user → ALB (TLS, health check `/readyz`) → Traefik ingress on a k3s node →
Service → app pod → PostgreSQL primary. Only the ALB is reachable from the internet; nodes and
databases have no public IP and no SSH (access through SSM only). The database is protected by
security-group chaining (`alb-sg → node-sg → db-sg`) and a network ACL on the db subnets.

Draw.io source: [`docs/architecture.drawio`](docs/architecture.drawio).

### Architecture decisions

| ADR | Decision |
|---|---|
| [0001](docs/adr/0001-single-nat-gateway.md) | One NAT gateway shared by both zones (saves ~$33/month) |
| [0002](docs/adr/0002-k3s-on-autoscaled-vms.md) | k3s on autoscaled VMs instead of EKS (variant; saves ~$73/month) |
| [0003](docs/adr/0003-async-replication-manual-failover.md) | Async streaming replication with a scripted manual failover |
| [0004](docs/adr/0004-self-signed-tls-on-alb.md) | Self-signed TLS certificate on the ALB (no domain name) |

## Results

| Test | Result |
|---|---|
| Network | DB unreachable from the internet and from the public subnet; reachable from the app subnet only |
| Load test (k6, spiky, ~13 min) | HPA scaled 2 → 8 pods, then back to 2 after the spike |
| Self-healing | deleted pod back in 14 s; terminated agent VM replaced by the ASG |
| Zone-failure drill (us-east-1b stopped) | 2 of ~220 health checks failed (one 502, one 504), ~1 min impact, no data lost |
| Backup restore | latest dump restored in 2 s, row counts match the live database |
| Database failover | replica promoted, app repointed: service back in 25 s, 0 data lost (RTO/RPO 1 h met) |
| Alarms | `alb-5xx` and `unhealthy-targets` fired, sent e-mail and returned to OK |
| Tracing | one request found by its ID in CloudWatch Log Analytics (pod, node, status, latency) |
| Security scans | gitleaks: no secrets · Trivy image: 0 findings · IaC: one accepted finding (`.trivyignore`) |

## Repository layout

```
app/                  FastAPI service: /, /info, /healthz, /readyz, /metrics, /api/items, attachments
tests/                pytest suite (runs in CI)
Dockerfile            multi-stage, non-root (uid 10001), HEALTHCHECK
compose.yaml          local development only (app + PostgreSQL, optional Prometheus/Grafana)
infra/
  bootstrap-state.sh  creates the Terraform state bucket and the data / ALB-log buckets
  envs/prod/          root module: versions, variables, terraform.tfvars, outputs
  modules/
    network/          VPC, subnets, IGW, NAT, route tables, security groups, NACL
    storage/          bucket settings (versioning, encryption, lifecycle), ECR
    secrets/          generated passwords and the k3s token in Secrets Manager
    iam/              least-privilege policy JSON (Learner Lab only allows LabRole)
    database/         PostgreSQL VMs, data volumes, startup script (roles, replication, backups)
    cluster/          k3s server, agent launch template, Auto Scaling group + target tracking
    lb/               ALB, listeners 80 → 443, certificate, target group
    monitoring/       log groups, alarms, SNS, CloudWatch dashboard, saved query, budget
k8s/                  namespace, ExternalSecrets, ConfigMap, Service/Ingress/HPA, ServiceMonitor, Deployment
monitoring/           kube-prometheus-stack and Fluent Bit values, Grafana dashboard, k6 load test
ops/                  bootstrap-cluster, deploy, db-failover, db-restore-test, trace-request, install-runner
scripts/              password-policy check used in CI
docs/                 ADRs, architecture diagram
.github/workflows/    ci.yml, cd.yml, rollback.yml
```

## CI/CD

| Workflow | Trigger | Runner | What it does |
|---|---|---|---|
| `ci.yml` | every PR and push to `main` | GitHub-hosted | ruff + pytest · `terraform fmt -check` / `validate` · gitleaks · Trivy IaC scan · image build + Trivy scan · password-policy check |
| `cd.yml` | push to `main` or manual | self-hosted on the k3s server | build → push to ECR (tag = commit SHA, immutable) → ECR scan result → `ops/deploy.sh` (rolling update, maxSurge 1 / maxUnavailable 0) → smoke test |
| `rollback.yml` | manual | self-hosted | `kubectl rollout undo` to the previous revision |

The self-hosted runner authenticates to AWS with the server's instance role, so **no AWS keys are
stored in GitHub**.

## Deploy it

Requirements: an AWS account (built and tested in AWS Academy Learner Lab, `us-east-1`), Terraform,
the AWS CLI. Region and names come from `infra/envs/prod/terraform.tfvars`.

```bash
# 1. state bucket and data buckets (once)
bash infra/bootstrap-state.sh

# 2. infrastructure
cd infra/envs/prod
terraform init
terraform plan -out=tfplan
terraform apply tfplan
export URL=$(terraform output -raw app_url)   # https://<alb-dns>

# 3. on the k3s server (SSM session, as ubuntu): cluster add-ons, runner, first deploy
bash ops/bootstrap-cluster.sh
bash ops/install-runner.sh      # needs a one-time runner token from GitHub
bash ops/deploy.sh <git-sha>

# 4. check
curl -sk $URL/readyz
```

After that, every merge to `main` deploys automatically.

## Operate it

| Task | Command |
|---|---|
| Nodes per zone | `kubectl get nodes -L topology.kubernetes.io/zone` |
| App status | `kubectl get pods,svc,ingress,hpa -n ci-s23067305-4160` |
| Roll back | `kubectl rollout undo deployment/ci-s23067305-4160-app -n ci-s23067305-4160` or run `rollback.yml` |
| Restore test | `bash ops/db-restore-test.sh` (on the DB primary) |
| Database failover | `bash ops/db-failover.sh $URL` (on the k3s server) |
| Trace a request | `bash ops/trace-request.sh $URL` |
| Load test | `k6 run -e BASE_URL=$URL monitoring/k6-spiky.js` |

**Monitoring:** CloudWatch dashboard `ci-s23067305-4160-overview` (ALB, agents, targets, DB disk),
Grafana at `$URL/grafana` (app RED metrics, nodes, pods), logs in CloudWatch
`/ci-s23067305-4160/pods` and `/ci-s23067305-4160/db`, alarms sent by e-mail through SNS.

## Run the app locally

```bash
cp .env.example .env            # edit the values; never commit .env
docker compose up --build       # app + PostgreSQL
curl localhost:8000/readyz
make venv && make test && make lint
```

API docs: `http://localhost:8000/docs`.

## Cost and teardown

A full month running 24/7 would cost about $150 (EC2, NAT gateway and ALB are the largest items), so
the environment was run only for testing and the defence, and then destroyed:

```bash
cd infra/envs/prod && terraform destroy
aws s3 rb s3://ci-s23067305-4160-data --force
aws s3 rb s3://ci-s23067305-4160-alb-logs --force
aws s3 rb s3://ci-s23067305-4160-tfstate --force   # last
```

## Credits

Built on the course's `campus-app` template (application code, tests, local compose setup).
Infrastructure, Kubernetes manifests, pipelines, monitoring and operations scripts were added for this
project. AI was used as a tool to draft files; every change was reviewed, applied and tested by me.
