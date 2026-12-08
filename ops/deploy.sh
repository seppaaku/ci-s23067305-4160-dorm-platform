#!/usr/bin/env bash
# Деплой образа из ECR. Использование: ops/deploy.sh <tag>  (git SHA из 7 символов; latest запрещён)
# Падает (exit != 0), если новые поды не стали Ready за 180 с: CD-джоб потому и краснеет.
set -euo pipefail
TAG="${1:?usage: $0 <image-tag>}"
[[ "$TAG" != "latest" ]] || { echo "refusing to deploy latest" >&2; exit 2; }
P=ci-s23067305-4160
GIT_SHA="${GIT_SHA:-$(git rev-parse HEAD 2>/dev/null || echo unknown)}"
cd "$(dirname "$0")/.."
REPO=$(aws ecr describe-repositories --repository-names "$P/app" --query 'repositories[0].repositoryUri' --output text)
aws ecr describe-images --repository-name "$P/app" --image-ids imageTag="$TAG" >/dev/null \
  || { echo "tag $TAG not in ECR" >&2; exit 3; }
kubectl apply -f k8s/20-config.yaml
sed -e "s|APP_IMAGE|$REPO:$TAG|" -e "s|APP_VERSION_VALUE|$TAG|" -e "s|GIT_SHA_VALUE|$GIT_SHA|" \
  k8s/deploy/app-deployment.yaml | kubectl apply -f -
kubectl -n $P annotate deployment $P-app kubernetes.io/change-cause="deploy $TAG" --overwrite
kubectl -n $P rollout status deployment $P-app --timeout=180s
echo "deployed $REPO:$TAG"
