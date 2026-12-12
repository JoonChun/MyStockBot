#!/usr/bin/env bash
# GitHub Actions 일일 배치가 쓰는 값을 Google Secret Manager 에 넣는다(최초 등록·교체 겸용).
#
#   bash scripts/set_gcp_secrets.sh            # 6개를 차례로 묻는다
#   bash scripts/set_gcp_secrets.sh KIS_APP_KEY # 하나만 교체
#   bash scripts/set_gcp_secrets.sh --from-env path/to/.env   # .env 에서 읽어 넣기
#
# --from-env: KEY=VALUE 줄에서 값을 읽는다(`export ` 접두어·양끝 따옴표 허용, 같은 키가
#   여러 번이면 마지막 줄). 값은 화면에 출력하지 않는다. .env 에 없는 키는 건너뛴다.
#
# - 입력은 화면에 표시되지 않는다(read -s). 값은 파일·셸 기록에 남지 않고 gcloud 로 바로 간다.
# - 빈 값으로 Enter 를 치면 그 항목은 건너뛴다(기존 값 유지).
# - 새 버전이 추가되면 워크플로는 다음 실행부터 latest 를 읽는다.
# 사전 조건: gcloud auth login 으로 프로젝트 소유 계정에 로그인되어 있을 것.
set -euo pipefail

PROJECT="${GCP_PROJECT:-mystockbot-497909}"
ALL=(KIS_APP_KEY KIS_APP_SECRET GMAIL_APP_PASSWORD SENDER_EMAIL NOTIFY_EMAIL SPREADSHEET_ID)
ENV_FILE=""
if [ "${1:-}" = "--from-env" ]; then
  ENV_FILE="${2:?--from-env 다음에 .env 파일 경로가 필요합니다}"
  [ -r "$ENV_FILE" ] || { echo "읽을 수 없습니다: $ENV_FILE" >&2; exit 1; }
  shift 2
fi
if [ $# -gt 0 ]; then NAMES=("$@"); else NAMES=("${ALL[@]}"); fi

# .env 에서 KEY 의 값을 읽는다(출력은 호출한 쪽이 파이프로만 쓴다).
env_value() {
  local line val
  line="$(grep -E "^[[:space:]]*(export[[:space:]]+)?$1[[:space:]]*=" "$ENV_FILE" | tail -n 1 || true)"
  [ -n "$line" ] || return 1
  val="${line#*=}"
  val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"   # 양끝 공백
  val="${val%$'\r'}"                                                          # CRLF
  if [[ "$val" == \"*\" || "$val" == \'*\' ]]; then val="${val:1:${#val}-2}"; fi
  printf '%s' "$val"
}

GCLOUD="$(command -v gcloud || echo "$HOME/.local/bin/gcloud")"

for name in "${NAMES[@]}"; do
  if [ -n "$ENV_FILE" ]; then
    value="$(env_value "$name" || true)"
    echo "$name: .env 에서 읽음"
  else
    read -r -s -p "$name 값 (Enter=건너뜀): " value
    echo
  fi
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
