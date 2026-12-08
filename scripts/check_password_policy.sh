#!/usr/bin/env bash
# Политика варианта ci-s23067305-4160: длина >= 13, спецсимвол не обязателен.
# Использование: scripts/check_password_policy.sh <base-url>
set -euo pipefail
URL="${1:?usage: $0 <base-url>}"
WEAK=("Short12345ab" "alllower12345" "ALLUPPER12345" "NoDigitsInHereAtAll" "password123")
STRONG=("Dormrepairs2026" "Room312Leaking" "Dorm2026Repairs!")

check() { curl -fsS -X POST "$URL/api/admin/check-password" -H 'content-type: application/json' \
            -d "{\"password\":\"$1\"}" | jq -r .ok; }
fail=0
for p in "${WEAK[@]}";   do r=$(check "$p"); echo "weak   ${#p} -> $r"; [[ $r == false ]] || fail=1; done
for p in "${STRONG[@]}"; do r=$(check "$p"); echo "strong ${#p} -> $r"; [[ $r == true  ]] || fail=1; done

# та же спецификация, что и у random_password в infra/modules/secrets
for i in $(seq 1 20); do
  p=$(python3 -c 'import secrets,string as s
while True:
    p="".join(secrets.choice(s.ascii_letters+s.digits) for _ in range(24))
    if sum(c.isupper() for c in p)>=2 and sum(c.islower() for c in p)>=2 and sum(c.isdigit() for c in p)>=2: print(p); break')
  [[ $(check "$p") == true ]] || { echo "generated password rejected"; fail=1; }
done
echo "20 generated passwords checked"
exit $fail
