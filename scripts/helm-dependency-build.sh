#!/usr/bin/env bash
# Retry `helm dependency build` against Docker Hub OCI flakes.
#
# Chart subcharts are pulled from oci://registry-1.docker.io/cloudpirates
# (postgres + redis). Docker Hub intermittently returns 500 on HEAD/manifest
# requests during CI, which fails the helm-chart workflow before any lint or
# render work runs. A short exponential-ish backoff is enough — the same
# Chart.lock succeeds on retry.
set -euo pipefail

CHART_DIR="${1:-deploy/charts/buzz}"
MAX_ATTEMPTS="${HELM_DEP_BUILD_ATTEMPTS:-5}"

for attempt in $(seq 1 "$MAX_ATTEMPTS"); do
  if helm dependency build "$CHART_DIR"; then
    exit 0
  fi
  if [[ "$attempt" -ge "$MAX_ATTEMPTS" ]]; then
    break
  fi
  delay=$((attempt * 5))
  echo "helm dependency build failed (attempt ${attempt}/${MAX_ATTEMPTS}); retrying in ${delay}s..." >&2
  sleep "$delay"
done

echo "::error::helm dependency build failed after ${MAX_ATTEMPTS} attempts for ${CHART_DIR}" >&2
exit 1
