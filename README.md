# Rails on Kubernetes

Deploy a complete Rails stack to Kubernetes with a Helm chart: the web
app (3 replicas), Sidekiq workers, PostgreSQL as a StatefulSet, Redis,
and an Ingress with TLS — health checks, resource limits, and rolling
updates included.

Your work is the Helm chart under `chart/`. CI spins up a real Kubernetes
cluster (`kind`), installs your chart, and grades the running topology
against the requirements below.

## The stand-in images

You are not building a real Rails image here — the lesson is the
Kubernetes topology, so `chart/values.yaml` points the "web" and "worker"
tiers at tiny public images that come up fast under kind:

- **web** → `hashicorp/http-echo` (serves `ok` on `:5678`)
- **worker** → `busybox` (stays running, stands in for Sidekiq)
- **postgres** → `postgres:16-alpine`, **redis** → `redis:7-alpine`

In a real deployment you would set `web.image` / `worker.image` to your
own registry image. Everything else — replica counts, probes, the
StatefulSet, the Ingress — is exactly what you would ship.

## What the grader checks (22 checks)

Run `kubectl`/`helm` verification against the live cluster:

- **web** — a Deployment (labelled `app.kubernetes.io/component: web`) with
  **3 replicas that all become Ready**, a readiness probe, a liveness
  probe, resource requests, resource limits, and a `RollingUpdate` strategy
- **postgres** — a **StatefulSet** (not a Deployment) with a
  `volumeClaimTemplate`, a headless Service, at least one Ready replica
- **redis** — a workload + Service, pod Running
- **worker** — a Deployment (Sidekiq stand-in) with at least one Ready replica
- **networking** — a Service for each tier, and an **Ingress with a TLS
  block** routing to the web Service
- **health** — no pods in `CrashLoopBackOff` / `ImagePullBackOff`

Every workload must carry `app.kubernetes.io/component: <web|worker|postgres|redis>`
— the grader selects resources by that label.

## Getting started

```bash
helm lint chart

# Locally (needs Docker + kind + kubectl + helm):
kind create cluster --name zc
kubectl create namespace zc
helm install zc ./chart --namespace zc --wait
bash scripts/verify.sh          # writes test-results.json

kubectl -n zc get all           # inspect what you deployed
kind delete cluster --name zc
```

Edit the templates under `chart/templates/`. `web.yaml` is started for you
(a 1-replica Deployment with no probes) — make it production-grade.
`postgres.yaml`, `redis.yaml`, `worker.yaml`, and `ingress.yaml` are TODO
stubs to fill in. Tune replica counts and images in `chart/values.yaml`.

## The written half: Kamal comparison

The checkpoint also asks you to compare this Kubernetes setup to deploying
the same app with **Kamal**. In `NOTES.md`, cover: what each tool makes
easy vs hard, when the Kubernetes complexity pays off (and when it
doesn't), how stateful services (Postgres) differ between them, and which
you'd choose for a small team shipping one Rails app. The AI review reads
`NOTES.md` alongside your chart.

## Tips

- Give Postgres a `pg_isready` readiness probe so `--wait` knows when it's
  actually up — a StatefulSet with no probe reports Ready before Postgres
  can accept connections.
- `maxUnavailable: 0` in the rolling update keeps all 3 web replicas
  serving during a deploy.
- The Ingress `secretName` doesn't need a real cert to pass the structural
  check — but in production you'd wire cert-manager or a real TLS secret.
- Keep resource requests small (`25m` CPU, `32Mi`) so three replicas plus
  Postgres and Redis all schedule on kind's single node.
