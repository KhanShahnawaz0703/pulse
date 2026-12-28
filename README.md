# Pulse

**An uptime and latency monitor for public websites, built end to end as a hands-on DevOps / SRE project: serverless on AWS, containerised on Kubernetes, observable with Prometheus and Grafana, and delivered through a keyless CI/CD pipeline.**

Pulse checks whether a list of URLs is up and how fast each one responds. It runs in two complementary ways:

- **Serverless on AWS**: a Python Lambda, triggered every 5 minutes, writes every result to DynamoDB, so there is a queryable history.
- **Containerised on Kubernetes**: a Prometheus exporter checks every 30 seconds and publishes live metrics, which feed Grafana dashboards and alert rules.

Everything is defined as code (Terraform, Helm, Grafana JSON, alert rules), tested in CI, and kept inside the AWS Always Free tier.

![Pulse Grafana dashboard catching a down site](docs/dashboard.png)

---

## Contents

- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Design decisions](#design-decisions)
- [Security](#security)
- [CI/CD pipeline](#cicd-pipeline)
- [Observability, SLOs and alerting](#observability-slos-and-alerting)
- [Cost](#cost)
- [Repository layout](#repository-layout)
- [Running it](#running-it)
- [What's next](#whats-next)

---

## Architecture

### Serverless checker on AWS

```mermaid
flowchart LR
    S["EventBridge Scheduler<br/>rate(5 minutes)"] -->|"invokes<br/>(scheduler role)"| L["Lambda: pulse-checker<br/>Python 3.13 · 128 MB"]
    L -->|"PutItem<br/>(one table only)"| D[("DynamoDB: pulse-check<br/>PK url · SK check_at<br/>TTL expires_at")]
    L -->|"logs (7-day retention)"| C["CloudWatch Logs"]
    L -->|traces| X["AWS X-Ray"]
    L -->|HTTPS| W(("Monitored websites"))
    R["pulse-report.sh<br/>24h uptime report"] -->|Query| D
```

### Exporter and monitoring on Kubernetes

```mermaid
flowchart LR
    subgraph ns_pulse["namespace: pulse"]
        E["pulse-exporter pods<br/>non-root · read-only FS"] --- SVC["Service<br/>port: metrics (8000)"]
        NP["NetworkPolicy<br/>ingress: Prometheus only<br/>egress: DNS + 80/443"]
        SM["ServiceMonitor"]
        PR["PrometheusRule<br/>PulseSiteDown · PulseExporterMissing"]
        CM["ConfigMap<br/>Grafana dashboard JSON"]
    end
    subgraph ns_mon["namespace: monitoring (kube-prometheus-stack)"]
        OP["Prometheus Operator"]
        P["Prometheus"]
        G["Grafana"]
        AM["Alertmanager"]
    end
    E -->|HTTPS checks| W(("Monitored websites"))
    SM -.->|read by| OP
    PR -.->|read by| OP
    OP -->|configures| P
    P -->|"scrapes /metrics every 30s"| SVC
    P -->|alerts| AM
    G -->|PromQL| P
    CM -.->|"loaded by sidecar"| G
```

### Delivery pipeline

```mermaid
flowchart LR
    PR1["Pull request"] --> CH["checks<br/>ShellCheck · fmt · validate<br/>TFLint · Checkov"]
    CH --> PL["plan<br/>OIDC read-only role"]
    CH --> IM["image<br/>build (push only from main)"]
    M["Merge to main"] --> CH2["checks"] --> PL2["plan"] --> GATE{{"Manual approval<br/>production environment"}} --> AP["apply<br/>OIDC apply role"]
    CH2 --> IM2["image<br/>push to GHCR<br/>:commit-SHA + :latest"]
```

---

## Tech stack

| Area | Tools |
|---|---|
| Cloud | AWS Lambda, DynamoDB, EventBridge Scheduler, S3, IAM, CloudWatch Logs, X-Ray, AWS Budgets, CloudTrail |
| Infrastructure as code | Terraform (S3 backend with native locking, reusable module) |
| Containers | Docker, GitHub Container Registry (GHCR) |
| Orchestration | Kubernetes (k3d / k3s), Helm |
| Observability | Prometheus, Grafana, Alertmanager (kube-prometheus-stack), Prometheus Operator CRDs |
| CI/CD | GitHub Actions, OIDC federation to AWS, protected environments, branch rulesets |
| Quality and security | ShellCheck, `terraform fmt` / `validate`, TFLint, Checkov |
| Languages | Python, Bash, HCL, YAML, PromQL, jq |

---

## Design decisions

- **Two runtimes, each used for what it does best.** The Lambda is cheap and stores long-term history in DynamoDB; the Kubernetes exporter gives second-by-second live metrics for dashboards and alerts. The same `check()` logic powers both.
- **Serverless with no VPC, so no NAT gateway.** The Lambda only needs to reach public URLs. Inside a VPC it would need a NAT gateway (roughly €30 a month, about six times the project's whole budget) for no security gain, so it deliberately runs outside one.
- **Always Free by design.** DynamoDB uses **provisioned** capacity (1 RCU / 1 WCU), which the Always Free tier covers; on-demand mode is not covered. The Lambda uses 128 MB (it peaks at about 91 MB).
- **Data that expires.** DynamoDB **TTL** deletes check results after 60 days, CloudWatch logs expire after 7 days, and an S3 lifecycle rule expires old Terraform state versions after 90 days. Nothing grows forever.
- **A two-part DynamoDB key.** `url` (partition key) + `check_at` (ISO 8601 sort key) lets `pulse-report.sh` run a fast `Query` for "one site, last 24 hours" instead of scanning the whole table.
- **Base units in metrics.** Latency is exported in **seconds** and availability as **1 or 0**, so the average of `pulse_up` over time *is* the uptime percentage, and Grafana handles unit display.
- **Settings outside the code.** URLs, table name, retention and schedule are Terraform variables and Helm values, passed to the code as environment variables. Adding a site never means editing Python.
- **Pointers, not copied names.** Terraform resources reference each other (`aws_s3_bucket.state.id`), so build order is automatic and renames can't leave stale references.

---

## Security

- **Least-privilege IAM.** The Lambda's role may only `dynamodb:PutItem` on one table (plus its logs and traces). The scheduler's role may only `lambda:InvokeFunction` on one function.
- **No stored cloud credentials.** CI authenticates to AWS with **OIDC**: each run receives short-lived credentials (one hour at most). The trust policies match GitHub's subject claim **including immutable owner and repository IDs**, which protects against repository-name takeover ("repojacking").
- **Two CI roles.** A read-only role (`ReadOnlyAccess` plus state-lock permissions) for `plan` on any branch, and a separate apply role usable **only** by jobs in the protected `production` environment, after manual approval. The apply role's IAM permissions are limited to roles named `pulse*`.
- **Hardened containers.** Non-root user (UID 10001), read-only root filesystem, all Linux capabilities dropped, privilege escalation blocked, `RuntimeDefault` seccomp profile, no Kubernetes API token mounted, CPU and memory limits.
- **Network isolation.** A Kubernetes NetworkPolicy lets **only Prometheus** reach the exporter, and limits the exporter's outbound traffic to DNS and HTTP(S). Verified by testing from an unauthorised pod with and without the policy.
- **Protected Terraform state.** Private, versioned S3 bucket with public access blocked, native S3 state locking, and `lifecycle { prevent_destroy = true }`.
- **Scanned on every change.** Checkov runs across Terraform, Kubernetes manifests, the Helm chart, the Dockerfile and the GitHub Actions workflow. Every finding is either fixed or skipped **inline with a written reason** (for example, customer-managed KMS keys are skipped because each costs about $1 a month for non-sensitive data).
- **Least privilege in CI itself.** The workflow token defaults to `contents: read`; only the image job gets `packages: write`, and only the AWS jobs get `id-token: write`.

---

## CI/CD pipeline

Defined in [`.github/workflows/ci.yml`](.github/workflows/ci.yml). `main` is protected by a ruleset: changes must arrive through a pull request with passing checks.

| Job | Runs on | Does |
|---|---|---|
| `checks` | Every PR and push to `main` | ShellCheck on all scripts, `terraform fmt -check`, `terraform validate` + TFLint, Checkov on the whole repository |
| `plan` | After `checks` | Assumes the read-only role via OIDC and runs `terraform plan` against real infrastructure |
| `image` | After `checks` | Builds the exporter image on every PR; on `main`, pushes it to GHCR tagged with the **commit SHA** and `latest` |
| `apply` | Push to `main` only | Waits for **manual approval** in the `production` environment, then assumes the apply role and runs `terraform apply` |

Terraform jobs share a `concurrency` group, so runs queue instead of colliding on the state lock.

---

## Observability, SLOs and alerting

**Metrics** exported by `pulse-exporter`:

| Metric | Type | Meaning |
|---|---|---|
| `pulse_up{url}` | Gauge | `1` if the last check returned HTTP 200, else `0` |
| `pulse_http_status{url}` | Gauge | Last HTTP status code (`0` = no connection) |
| `pulse_latency_seconds{url}` | Gauge | Response time of the last check |

**Dashboard** (Grafana, shipped as code in the Helm chart and loaded automatically, so it survives Grafana restarts):

| Panel | PromQL |
|---|---|
| Up right now | `min by (url) (pulse_up)` |
| Uptime (last 24h) | `sum by (url) (sum_over_time(pulse_up[24h])) / sum by (url) (count_over_time(pulse_up[24h])) * 100` |
| Latency | `max by (url) (pulse_latency_seconds)` |

**SLO:** 99% of checks succeed. At one check every 30 seconds (2,880 a day), the **error budget** is 28 failed checks a day, roughly 14 minutes.

**Alerts** (a `PrometheusRule` in the chart):

| Alert | Expression | For | Severity |
|---|---|---|---|
| `PulseSiteDown` | `min by (url) (pulse_up) == 0` | 2m | critical |
| `PulseExporterMissing` | `absent(up{job="pulse-exporter"} == 1)` | 5m | warning |

The second alert monitors the monitor: if the exporter itself disappears, site metrics simply stop, so silence must not be mistaken for health. Both alerts were tested by deploying a deliberately unreachable URL and watching the alert move from Pending to Firing.

---

## Cost

| Item | Usage | Cost |
|---|---|---|
| Lambda | ~8,600 runs a month, ~1.4 s billed at 128 MB ≈ 1,550 GB-s (≈ 0.4% of the 400,000 GB-s free allowance) | €0 |
| DynamoDB | Provisioned 1 RCU / 1 WCU, a few MB of data | €0 (Always Free) |
| EventBridge Scheduler, CloudWatch Logs, X-Ray | Low volume, short retention | €0 to cents |
| S3 state bucket | A few KB of state | Fractions of a cent |
| Kubernetes + monitoring stack | Local k3d cluster | €0 |
| GitHub Actions + GHCR | Public repository | €0 |

**Guardrails:** an AWS Budget (created by [`scripts/budget-alert.sh`](scripts/budget-alert.sh)) emails at 50% of actual and 100% of forecast spend, and [`scripts/cost-scan.sh`](scripts/cost-scan.sh) scans every region for idle, billable resources (running EC2, unattached EBS volumes, unused Elastic IPs).

---

## Repository layout

```
pulse/
├── .github/workflows/ci.yml        # CI/CD: checks, plan, apply, image
├── scripts/                         # Bash tooling
│   ├── budget-alert.sh              #   idempotent AWS Budget setup
│   ├── cost-scan.sh                 #   multi-region idle-resource scan
│   ├── check-urls.sh                #   quick local URL check
│   └── pulse-report.sh              #   24h uptime report from DynamoDB
├── lambda/checker/handler.py        # serverless checker
├── exporter/                        # Prometheus exporter + Dockerfile
├── terraform/
│   ├── bootstrap/                   # state bucket, GitHub OIDC provider and CI roles
│   ├── modules/secure-bucket/       # reusable private, versioned S3 bucket module
│   ├── pulseApp/                    # the serverless application
│   └── 00-basics, 01-variables, 02-modules/   # learning exercises
├── charts/pulse-exporter/           # Helm chart: Deployment, Service, ServiceMonitor,
│                                    #   PrometheusRule, NetworkPolicy, dashboard ConfigMap
├── monitoring/values.yaml           # kube-prometheus-stack configuration for k3d
└── docs/                            # screenshots
```

---

## Running it

### AWS side

Prerequisites: AWS CLI with credentials, Terraform ≥ 1.10.

```bash
# 1. Cost guardrail first
./scripts/budget-alert.sh you@example.com

# 2. Foundation: state bucket, OIDC provider, CI roles
#    (on a brand-new account, apply once with local state,
#     then move the state into the new bucket with: terraform init -migrate-state)
cd terraform/bootstrap
terraform init && terraform apply

# 3. The application: normally deployed by CI
#    (open a PR → review the plan → merge → approve the apply)
cd ../pulseApp
terraform init && terraform plan

# 4. Read the results
./scripts/pulse-report.sh
```

### Kubernetes side (local)

Prerequisites: Docker, k3d, kubectl, Helm.

```bash
k3d cluster create pulse

# Monitoring stack (pin the chart version)
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install monitoring prometheus-community/kube-prometheus-stack \
  --version <pinned-version> -n monitoring --create-namespace -f monitoring/values.yaml

# The exporter (image tag = the commit SHA published by CI, set in values.yaml)
helm install pulse-exporter charts/pulse-exporter \
  -f charts/pulse-exporter/values-dev.yaml -n pulse --create-namespace --wait

# Grafana
kubectl port-forward -n monitoring service/monitoring-grafana 3000:80
```
