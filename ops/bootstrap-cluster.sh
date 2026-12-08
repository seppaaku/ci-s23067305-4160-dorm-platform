#!/usr/bin/env bash
# Платформа в чистом k3s: ESO + секреты, Fluent Bit, kube-prometheus-stack, манифесты.
set -euo pipefail
cd "$(dirname "$0")/.."
P=ci-s23067305-4160
helm repo add external-secrets https://charts.external-secrets.io
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add fluent https://fluent.github.io/helm-charts
helm repo update
helm upgrade --install external-secrets external-secrets/external-secrets -n external-secrets --create-namespace --wait
kubectl apply -f k8s/00-namespace.yaml -f k8s/10-secrets.yaml
kubectl -n $P wait externalsecret/$P-app-secrets --for=condition=Ready --timeout=180s
helm upgrade --install fluent-bit fluent/fluent-bit -n logging -f monitoring/fluent-bit-values.yaml --wait
helm upgrade --install kps prometheus-community/kube-prometheus-stack -n monitoring \
  -f monitoring/kps-values.yaml --wait --timeout 10m
kubectl apply -f k8s/20-config.yaml -f k8s/40-app.yaml -f k8s/60-monitoring.yaml
kubectl -n monitoring create configmap $P-dashboards --from-file=monitoring/dashboards/ --dry-run=client -o yaml \
  | kubectl label --local -f - grafana_dashboard=1 -o yaml | kubectl apply -f -
sudo systemctl start ecr-refresh.service
echo "platform ready: now run the cd workflow (GitHub -> Actions -> cd -> Run workflow)"
