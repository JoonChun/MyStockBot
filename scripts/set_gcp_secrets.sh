#!/usr/bin/env bash
# GitHub Actions 일일 배치가 쓰는 값을 Google Secret Manager 에 넣는다(최초 등록·교체 겸용).
#
#   bash scripts/set_gcp_secrets.sh            # 6개를 차례로 묻는다
#   bash scripts/set_gcp_secrets.sh KIS_APP_KEY # 하나만 교체
#
# - 입력은 화면에 표시되지 않는다(read -s). 값은 파일·셸 기록에 남지 않고 gcloud 로 바로 간다.
# - 빈 값으로 Enter 를 치면 그 항목은 건너뛴다(기존 값 유지).
# - 새 버전이 추가되면 워크플로는 다음 실행부터 latest 를 읽는다.
# 사전 조건: gcloud auth login 으로 프로젝트 소유 계정에 로그인되어 있을 것.
set -euo pipefail

PROJECT="${GCP_PROJECT:-mystockbot-497909}"
ALL=(KIS_APP_KEY KIS_APP_SECRET GMAIL_APP_PASSWORD SENDER_EMAIL NOTIFY_EMAIL SPREADSHEET_ID)
if [ $# -gt 0 ]; then NAMES=("$@"); else NAMES=("${ALL[@]}"); fi

GCLOUD="$(command -v gcloud || echo "$HOME/.local/bin/gcloud")"

for name in "${NAMES[@]}"; do
  read -r -s -p "$name 값 (Enter=건너뜀): " value
  echo
  if [ -z "$value" ]; then
    echo "  → 건너뜀"
    continue
  fi
  printf '%s' "$value" | "$GCLOUD" secrets versions add "$name" \
    --project "$PROJECT" --data-file=- --format="value(name.basename())" \
    | sed "s/^/  → 버전 /"
  unset value
done

echo
echo "현재 상태 (버전이 없으면 '-'):"
for name in "${ALL[@]}"; do
  v=$("$GCLOUD" secrets versions list "$name" --project "$PROJECT" \
        --filter="state=ENABLED" --limit=1 --format="value(name.basename())" 2>/dev/null || true)
  printf "  %-20s %s\n" "$name" "${v:--}"
done
