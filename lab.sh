#!/usr/bin/env bash
set -euo pipefail
mkdir -p evidence
exec > >(tee evidence/cluster.txt) 2>&1
set -x
export KUBECONFIG=$(mktemp)
kind create cluster --name pets-lab --wait 120s --kubeconfig "$KUBECONFIG"
for v in v1 v2; do
  docker build --build-arg VERSION="$v" -t pets:"$v" .
  kind load docker-image pets:"$v" --name pets-lab
done
kubectl apply -f k8s/
status(){
  kubectl rollout status deployment/pets --timeout=180s
  kubectl get pods
  kubectl get deployments
}
status
kubectl scale deployment pets --replicas=4
status
kubectl set image deployment/pets web=pets:v2
status
kubectl rollout history deployment/pets
kubectl port-forward service/pets 8080:80 &
pf=$!
trap 'kill "$pf" 2>/dev/null || true' EXIT
curl --retry 12 --retry-connrefused -fsS localhost:8080/health | grep 'ok v2'
kubectl wait --for=condition=complete job/pets-smoke --timeout=180s
kubectl logs job/pets-smoke
kubectl get jobs
kubectl get cronjobs
helm lint chart
helm install poll chart -n packaged --create-namespace --wait
helm upgrade poll chart -n packaged --set-string 'title=Choose your favourite' --wait
helm list -n packaged
helm history poll -n packaged
kubectl -n packaged exec deployment/pets -- printenv TITLE
echo "Capture http://localhost:8080 then press Return"
read -r
kill "$pf"
trap - EXIT
rm "$KUBECONFIG"
