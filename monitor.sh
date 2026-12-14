#!/usr/bin/env bash
set -euo pipefail
mkdir -p evidence
exec > >(tee -a evidence/monitor-run.txt) 2>&1
export KUBECONFIG=$(mktemp)
trap 'rm -f "$KUBECONFIG"' EXIT
kind get kubeconfig --name pets-lab > "$KUBECONFIG"
k(){ kubectl --context kind-pets-lab "$@"; }
k create configmap observability --from-file=monitoring/ --dry-run=client -o yaml | k apply -f -
k apply -f stack.json
diagnose(){
  k get pods -o wide || true
  k describe pods -l "component=$1" | tail -35 || true
  k logs "deployment/$1" --tail=20 --pod-running-timeout=5s || true
}
k get pods
for app in prom alerts probe grafana inbox; do
  state=$(k get pods -l "component=$app" -o jsonpath='{.items[*].status.containerStatuses[*].state.waiting.reason}')
  echo "Checking $app $state"
  case "$state" in
    *ImagePullBackOff*|*ErrImagePull*)
      diagnose "$app"
      image=$(k get deployment "$app" -o jsonpath='{.spec.template.spec.containers[0].image}')
      docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"
      kind load docker-image "$image" --name pets-lab
      k rollout restart deployment/"$app"
      ;;
    *CrashLoopBackOff*|*CreateContainerConfigError*|*CreateContainerError*)
      diagnose "$app"
      exit 1 ;;
    *ContainerCreating*|*Pending*) k describe pods -l "component=$app" | tail -8 || true ;;
  esac
  k rollout status deployment/"$app" --timeout=600s || { diagnose "$app"; exit 1; }
done
owned=()
if ! curl -fsS --max-time 3 http://127.0.0.1:3100/api/health >/dev/null 2>&1; then
  kubectl --context kind-pets-lab port-forward svc/grafana 3100:3000 >evidence/grafana-forward.log 2>&1 &
  owned+=("$!")
fi
if ! curl -fsS --max-time 3 http://127.0.0.1:9090/-/ready >/dev/null 2>&1; then
  kubectl --context kind-pets-lab port-forward svc/prom 9090:9090 >evidence/prom-forward.log 2>&1 &
  owned+=("$!")
fi
restore(){ k scale deployment pets --replicas=4; }
down=0
cleanup(){
  if [ "$down" = 1 ]; then restore || true; fi
  if [ "${#owned[@]}" -gt 0 ]; then kill "${owned[@]}" 2>/dev/null || true; fi
  rm -f "$KUBECONFIG"
}
trap cleanup EXIT
for attempt in {1..30}; do
  if curl -fsSG localhost:9090/api/v1/query --data-urlencode 'query=probe_success' > evidence/baseline.json && grep -q '"1"' evidence/baseline.json; then break; fi
  sleep 3
done
grep -q '"1"' evidence/baseline.json || { diagnose prom; exit 1; }
echo "Monitoring active. Sign in at http://localhost:3100/d/pets and open http://localhost:9090/alerts"
echo "Press Return to start the outage test."
read -r
for i in {1..12}; do k get --raw /api/v1/namespaces/default/services/pets/proxy/ >/dev/null; sleep 2; done
start=$(date -u +%Y-%m-%dT%H:%M:%SZ)
down=1
k scale deployment pets --replicas=0
echo "Checking for a firing alert for up to two minutes..."
for i in {1..40}; do
  curl -fsS --max-time 3 localhost:9090/api/v1/alerts > evidence/alerts.json
  if grep -q '"state":"firing"' evidence/alerts.json; then
    echo "Firing detected. Refresh Prometheus and take a screenshot now. Restoring in 35 seconds."
    sleep 35
    break
  fi
  sleep 3
done
restore
down=0
k rollout status deployment/pets --timeout=180s
for i in {1..30}; do
  sleep 3
  curl -fsSG localhost:9090/api/v1/query --data-urlencode 'query=probe_success' > evidence/recovery.json
  k logs deployment/inbox --since-time="$start" > evidence/notifications.txt
  if grep -q '"1"' evidence/recovery.json && grep -q PetsUnavailable evidence/notifications.txt; then break; fi
done
grep -q '"1"' evidence/recovery.json && echo "Probe recovered" || echo "Check probe recovery"
grep -q '"state":"firing"' evidence/alerts.json && echo "Firing alert saved" || echo "Firing not confirmed"
grep -q PetsUnavailable evidence/notifications.txt && echo "Notification saved" || echo "Notification not confirmed"
echo "Capture http://localhost:3100/d/pets then press Return"
read -r
