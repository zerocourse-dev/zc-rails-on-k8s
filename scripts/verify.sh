#!/usr/bin/env bash
# Grades the deployed Helm chart against the checkpoint requirements.
#
# Runs kubectl/helm queries against a live cluster (kind, in CI) where the
# chart has already been installed into the `zc` namespace, and writes an
# RSpec-compatible test-results.json the ZeroCourse pipeline understands.
#
# You never need to edit this file. Make `helm install` of your chart
# succeed and satisfy each requirement below.
set -uo pipefail

NS="${NS:-zc}"
REL="${REL:-zc}"
RESULTS=()
FAILS=0

# record <status> <description> <exception-or-empty>
record() {
  local status="$1" desc="$2" exc="${3:-}"
  if [[ "$status" == "failed" ]]; then FAILS=$((FAILS + 1)); fi
  # JSON-escape the description and exception
  local d e
  d=$(printf '%s' "$desc" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')
  e=$(printf '%s' "$exc" | python3 -c 'import json,sys; s=sys.stdin.read(); print(json.dumps(s) if s else "null")')
  RESULTS+=("{\"description\": $d, \"full_description\": $d, \"status\": \"$status\", \"file_path\": \"scripts/verify.sh\", \"line_number\": null, \"run_time\": 0, \"exception\": $e}")
  printf '  %s %s\n' "$([[ "$status" == passed ]] && echo PASS || echo FAIL)" "$desc"
}

# check <description> <command...>  — passes if the command exits 0
check() {
  local desc="$1"; shift
  local out
  if out=$("$@" 2>&1); then
    record passed "$desc"
  else
    record failed "$desc" "$out"
  fi
}

# assert_eq <description> <expected> <actual>
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    record passed "$desc"
  else
    record failed "$desc" "expected '$expected', got '$actual'"
  fi
}

# assert_ge <description> <min> <actual>
assert_ge() {
  local desc="$1" min="$2" actual="$3"
  if [[ -n "$actual" && "$actual" -ge "$min" ]] 2>/dev/null; then
    record passed "$desc"
  else
    record failed "$desc" "expected >= $min, got '$actual'"
  fi
}

# assert_nonempty <description> <value> <hint>
assert_nonempty() {
  local desc="$1" value="$2" hint="${3:-}"
  if [[ -n "$value" ]]; then
    record passed "$desc"
  else
    record failed "$desc" "$hint"
  fi
}

kq() { kubectl -n "$NS" "$@" 2>/dev/null; }

# ----- Rollout: give the workloads a chance to come up -----
kubectl -n "$NS" rollout status deploy -l app.kubernetes.io/component=web --timeout=180s >/dev/null 2>&1
kubectl -n "$NS" wait --for=condition=ready pod -l app.kubernetes.io/component=web --timeout=120s >/dev/null 2>&1

# ----- 1. Web deployment exists -----
WEB_DEPLOY=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "a web Deployment exists (labelled app.kubernetes.io/component=web)" "$WEB_DEPLOY" \
  "no Deployment with label app.kubernetes.io/component=web found"

# ----- 2. Web has 3 replicas declared -----
WEB_REPLICAS=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].spec.replicas}')
assert_eq "the web Deployment declares 3 replicas" "3" "$WEB_REPLICAS"

# ----- 3. Web has 3 ready replicas -----
WEB_READY=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].status.readyReplicas}')
assert_eq "all 3 web replicas are Ready" "3" "$WEB_READY"

# ----- 4. Readiness probe -----
READINESS=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].spec.template.spec.containers[0].readinessProbe}')
assert_nonempty "the web container defines a readiness probe" "$READINESS" \
  "no readinessProbe on the web container"

# ----- 5. Liveness probe -----
LIVENESS=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].spec.template.spec.containers[0].livenessProbe}')
assert_nonempty "the web container defines a liveness probe" "$LIVENESS" \
  "no livenessProbe on the web container"

# ----- 6. Resource requests -----
REQ_CPU=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].spec.template.spec.containers[0].resources.requests.cpu}')
assert_nonempty "the web container sets resource requests (cpu)" "$REQ_CPU" \
  "no resources.requests.cpu on the web container"

# ----- 7. Resource limits -----
LIM_MEM=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].spec.template.spec.containers[0].resources.limits.memory}')
assert_nonempty "the web container sets resource limits (memory)" "$LIM_MEM" \
  "no resources.limits.memory on the web container"

# ----- 8. Rolling update strategy -----
STRATEGY=$(kq get deploy -l app.kubernetes.io/component=web -o jsonpath='{.items[0].spec.strategy.type}')
assert_eq "the web Deployment uses the RollingUpdate strategy" "RollingUpdate" "$STRATEGY"

# ----- 9. Postgres StatefulSet exists -----
PG_STS=$(kq get statefulset -l app.kubernetes.io/component=postgres -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "PostgreSQL runs as a StatefulSet" "$PG_STS" \
  "no StatefulSet with label app.kubernetes.io/component=postgres"

# ----- 10. Postgres has volumeClaimTemplates (persistent storage) -----
PG_VCT=$(kq get statefulset -l app.kubernetes.io/component=postgres -o jsonpath='{.items[0].spec.volumeClaimTemplates[0].metadata.name}')
assert_nonempty "the PostgreSQL StatefulSet has a volumeClaimTemplate" "$PG_VCT" \
  "the postgres StatefulSet has no volumeClaimTemplates (no persistent storage)"

# ----- 11. Postgres is Ready -----
kubectl -n "$NS" rollout status statefulset -l app.kubernetes.io/component=postgres --timeout=120s >/dev/null 2>&1
PG_READY=$(kq get statefulset -l app.kubernetes.io/component=postgres -o jsonpath='{.items[0].status.readyReplicas}')
assert_ge "the PostgreSQL StatefulSet has at least 1 ready replica" 1 "$PG_READY"

# ----- 12. Redis workload exists -----
REDIS=$(kq get all -l app.kubernetes.io/component=redis -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "a Redis workload exists" "$REDIS" \
  "no workload with label app.kubernetes.io/component=redis"

# ----- 13. Redis is Ready -----
kubectl -n "$NS" wait --for=condition=ready pod -l app.kubernetes.io/component=redis --timeout=120s >/dev/null 2>&1
REDIS_POD=$(kq get pod -l app.kubernetes.io/component=redis -o jsonpath='{.items[0].status.phase}')
assert_eq "the Redis pod is Running" "Running" "$REDIS_POD"

# ----- 14. Sidekiq worker deployment exists -----
SIDEKIQ=$(kq get deploy -l app.kubernetes.io/component=worker -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "a Sidekiq worker Deployment exists (component=worker)" "$SIDEKIQ" \
  "no Deployment with label app.kubernetes.io/component=worker"

# ----- 15. Sidekiq is Ready -----
kubectl -n "$NS" rollout status deploy -l app.kubernetes.io/component=worker --timeout=120s >/dev/null 2>&1
SIDEKIQ_READY=$(kq get deploy -l app.kubernetes.io/component=worker -o jsonpath='{.items[0].status.readyReplicas}')
assert_ge "the Sidekiq worker Deployment has at least 1 ready replica" 1 "$SIDEKIQ_READY"

# ----- 16. Service for the web app -----
WEB_SVC=$(kq get svc -l app.kubernetes.io/component=web -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "a Service targets the web pods" "$WEB_SVC" \
  "no Service with label app.kubernetes.io/component=web"

# ----- 17. Ingress exists -----
ING=$(kq get ingress -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "an Ingress resource exists" "$ING" \
  "no Ingress resource in namespace $NS"

# ----- 18. Ingress has TLS -----
ING_TLS=$(kq get ingress -o jsonpath='{.items[0].spec.tls[0].secretName}')
assert_nonempty "the Ingress configures TLS (spec.tls)" "$ING_TLS" \
  "the Ingress has no spec.tls block"

# ----- 19. Ingress routes to the web service -----
ING_BACKEND=$(kq get ingress -o jsonpath='{.items[0].spec.rules[0].http.paths[0].backend.service.name}')
assert_nonempty "the Ingress routes to a backend Service" "$ING_BACKEND" \
  "the Ingress has no backend service"

# ----- 20. Postgres headless/service exists -----
PG_SVC=$(kq get svc -l app.kubernetes.io/component=postgres -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "a Service exists for PostgreSQL" "$PG_SVC" \
  "no Service with label app.kubernetes.io/component=postgres"

# ----- 21. Redis service exists -----
REDIS_SVC=$(kq get svc -l app.kubernetes.io/component=redis -o jsonpath='{.items[0].metadata.name}')
assert_nonempty "a Service exists for Redis" "$REDIS_SVC" \
  "no Service with label app.kubernetes.io/component=redis"

# ----- 22. All pods in the namespace are healthy (no CrashLoopBackOff) -----
BAD_PODS=$(kq get pods -o jsonpath='{range .items[*]}{.status.containerStatuses[*].state.waiting.reason}{" "}{end}' | tr ' ' '\n' | grep -E 'CrashLoopBackOff|ImagePullBackOff|ErrImagePull' | head -1)
if [[ -z "$BAD_PODS" ]]; then
  record passed "no pods are crash-looping or failing to pull images"
else
  record failed "no pods are crash-looping or failing to pull images" "found pods in state: $BAD_PODS"
fi

# ----- Emit RSpec-compatible test-results.json -----
COUNT=${#RESULTS[@]}
{
  printf '{\n  "version": "ZeroCourse K8s Verifier",\n  "examples": [\n'
  for i in "${!RESULTS[@]}"; do
    printf '    %s' "${RESULTS[$i]}"
    if [[ $i -lt $((COUNT - 1)) ]]; then printf ','; fi
    printf '\n'
  done
  printf '  ],\n  "summary": { "duration": 0, "example_count": %d, "failure_count": %d, "pending_count": 0 },\n' "$COUNT" "$FAILS"
  printf '  "summary_line": "%d examples, %d failures"\n}\n' "$COUNT" "$FAILS"
} > test-results.json

echo ""
echo "$COUNT examples, $FAILS failures"
[[ "$FAILS" -eq 0 ]]
