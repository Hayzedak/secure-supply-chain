#!/usr/bin/env bash
# End-to-end admission tests against a cluster running Kyverno and
# policies/verify-images.yaml. Each case creates a Pod in an enforced namespace
# and checks whether Kyverno admits or rejects it.
set -euo pipefail

NS=prod
SIGNED=ghcr.io/hayzedak/secure-supply-chain:latest
# Unsigned (by us): official nginx, pinned by digest.
UNSIGNED=docker.io/library/nginx:1.29-alpine@sha256:${NGINX_DIGEST:?set NGINX_DIGEST}
# Signed, but by someone else's workflow: Chainguard signs its images keylessly.
OTHER_SIGNER=cgr.dev/chainguard/static:latest

pass=0 fail=0
ok() { echo "PASS: $*"; pass=$((pass + 1)); }
ko() { echo "FAIL: $*"; fail=$((fail + 1)); }

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace "$NS" supply-chain.hayzedak.dev/enforce=true --overwrite

expect_admitted() {
  local name=$1 image=$2 out
  if out=$(kubectl -n "$NS" run "$name" --image="$image" --restart=Never 2>&1); then
    local got
    got=$(kubectl -n "$NS" get pod "$name" -o jsonpath='{.spec.containers[0].image}')
    if [[ "$got" == *@sha256:* ]]; then
      ok "$name admitted and pinned to digest: $got"
    else
      ko "$name admitted but image was not pinned to a digest: $got"
    fi
  else
    ko "$name should be admitted: $out"
  fi
}

expect_rejected() {
  local name=$1 image=$2 out
  if out=$(kubectl -n "$NS" run "$name" --image="$image" --restart=Never 2>&1); then
    ko "$name should be rejected but was admitted"
    kubectl -n "$NS" delete pod "$name" --wait=false
  elif [[ "$out" == *"verify-supply-chain"* ]]; then
    ok "$name rejected by verify-supply-chain"
    echo "      ${out//$'\n'/$'\n'      }"
  else
    ko "$name failed for another reason: $out"
  fi
}

expect_admitted signed "$SIGNED"
expect_rejected unsigned "$UNSIGNED"
expect_rejected other-signer "$OTHER_SIGNER"

# Namespaces without the label are not enforced.
if kubectl -n default run unenforced --image="$UNSIGNED" --restart=Never --dry-run=server -o name > /dev/null; then
  ok "unsigned image allowed in a namespace without the enforce label"
else
  ko "unsigned image should be allowed outside enforced namespaces"
fi

echo
echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
