#!/usr/bin/env bash
# Восстанавливает последний дамп из S3 в чистую БД dorm_restore и сравнивает с живой.
# Запуск на primary: sudo bash db-restore-test.sh
set -euo pipefail
B=ci-s23067305-4160-data
export AWS_DEFAULT_REGION=us-east-1
T0=$(date +%s)
KEY=$(aws s3api list-objects-v2 --bucket $B --prefix backups/pg/ \
  --query 'sort_by(Contents,&LastModified)[-1].Key' --output text)
[[ "$KEY" != "None" ]] || { echo "no backups" >&2; exit 1; }
aws s3 cp "s3://$B/$KEY" /tmp/restore.dump --only-show-errors
sudo -u postgres dropdb --if-exists dorm_restore
sudo -u postgres createdb -O admin dorm_restore
sudo -u postgres pg_restore -d dorm_restore --no-owner --role=admin /tmp/restore.dump
T1=$(date +%s)
echo "restored $KEY in $((T1 - T0)) s (RTO target: 3600 s)"
sudo -u postgres psql -d dorm         -tAc "SELECT 'live',     count(*), max(id) FROM items"
sudo -u postgres psql -d dorm_restore -tAc "SELECT 'restored', count(*), max(id) FROM items"
rm -f /tmp/restore.dump
