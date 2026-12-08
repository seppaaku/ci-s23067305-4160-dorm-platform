#!/usr/bin/env bash
# Failover: остановить primary -> promote replica -> переключить приложение. Мерит RTO и проверяет RPO.
# Использование: ops/db-failover.sh <https://alb-url>
set -euo pipefail
P=ci-s23067305-4160; NS=$P
OLD=10.161.21.10; NEW=10.161.22.10
URL="${1:?usage: $0 <app-url>}"
id_of() { aws ec2 describe-instances --filters "Name=private-ip-address,Values=$1" "Name=instance-state-name,Values=running" \
            --query 'Reservations[0].Instances[0].InstanceId' --output text; }
PRI=$(id_of $OLD); REP=$(id_of $NEW)

# маркер перед аварией: если он переживёт failover, данные не потеряны
MARK="failover-marker-$(date -u +%H%M%S)"
curl -sk -X POST "$URL/api/items" -H 'content-type: application/json' \
  -d "{\"title\":\"$MARK\",\"description\":\"written right before primary stop\"}" >/dev/null
sleep 2

T0=$(date +%s); echo "$(date -u +%T) stop primary $PRI"
aws ec2 stop-instances --instance-ids "$PRI" >/dev/null

echo "$(date -u +%T) promote replica $REP"
CMD=$(aws ssm send-command --instance-ids "$REP" --document-name AWS-RunShellScript \
  --parameters 'commands=["sudo -u postgres psql -tAc \"SELECT pg_promote(true, 60)\""]' \
  --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$CMD" --instance-id "$REP"
aws ssm get-command-invocation --command-id "$CMD" --instance-id "$REP" --query StandardOutputContent --output text

echo "$(date -u +%T) repoint app to $NEW"
kubectl -n $NS get cm $P-app-config -o json \
  | jq --arg o "$OLD" --arg n "$NEW" '.data.DB_URL |= sub($o; $n)' | kubectl apply -f -
kubectl -n $NS rollout restart deploy/$P-app
kubectl -n $NS rollout status deploy/$P-app --timeout=300s
until [ "$(curl -sk -o /dev/null -w '%{http_code}' "$URL/readyz")" = 200 ]; do sleep 2; done
T1=$(date +%s)
echo "service restored after $((T1 - T0)) s (RTO target 3600 s)"
curl -sk "$URL/api/items?limit=100" | jq -r '.[].title' | grep -F "$MARK" \
  && echo "marker found on new primary: data loss = 0 (RPO 1 h met)"
