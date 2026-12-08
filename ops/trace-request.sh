#!/usr/bin/env bash
# Один запрос: access log ALB (S3) -> лог пода (CloudWatch Logs Insights).
# ALB ставит X-Amzn-Trace-Id, приложение использует его как request_id и возвращает в x-request-id.
# Использование: ops/trace-request.sh <https://alb-url> [trace-id]
set -euo pipefail
P=ci-s23067305-4160
URL="${1:?usage: $0 <app-url> [trace-id]}"
TRACE="${2:-}"
if [[ -z "$TRACE" ]]; then
  TRACE=$(curl -sk -D - -o /dev/null "$URL/api/items" | awk -F': ' 'tolower($1)=="x-request-id"{print $2}' | tr -d '\r')
  echo "request sent, trace id: $TRACE"
  echo "waiting 6 minutes: ALB delivers access logs every 5 minutes"; sleep 360
fi

echo "== ALB access log (S3) =="
ACC=$(aws sts get-caller-identity --query Account --output text)
DIR=$(mktemp -d)
aws s3 cp --recursive --quiet \
  "s3://$P-alb-logs/alb/AWSLogs/$ACC/elasticloadbalancing/us-east-1/$(date -u +%Y/%m/%d)/" "$DIR"
zcat "$DIR"/*.gz | grep -F "$TRACE" || echo "not delivered yet, retry later with: $0 $URL '$TRACE'"

echo "== application log (CloudWatch Logs Insights) =="
QID=$(aws logs start-query --log-group-name "/$P/pods" \
  --start-time $(( $(date +%s) - 7200 )) --end-time "$(date +%s)" \
  --query-string "fields @timestamp, kubernetes.pod_name, kubernetes.host, method, path, status, duration_ms | filter request_id = '$TRACE'" \
  --query queryId --output text)
sleep 8
aws logs get-query-results --query-id "$QID" --query 'results[]' --output table
