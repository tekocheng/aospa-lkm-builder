#!/usr/bin/env bash
# Send a plain text file to Telegram if bot secrets are configured; never fails the job.
set -uo pipefail

if [[ -z "${TELEGRAM_BOT_TOKEN:-}" || -z "${TELEGRAM_CHAT_ID:-}" ]]; then
  echo "Telegram notification skipped: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID is not set"
  exit 0
fi

MESSAGE_FILE="${MESSAGE_FILE:-}"
if [[ -z "$MESSAGE_FILE" || ! -s "$MESSAGE_FILE" ]]; then
  echo "Telegram notification skipped: MESSAGE_FILE is missing or empty"
  exit 0
fi

text="$(cat "$MESSAGE_FILE")"
api_cfg="$(printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "${TELEGRAM_BOT_TOKEN}")"

if curl -fsS --max-time 20 --config - \
  --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
  --data-urlencode "text=${text}" \
  --data-urlencode "disable_web_page_preview=true" <<< "$api_cfg" > /dev/null; then
  echo "Telegram notification sent"
else
  echo "::warning::Telegram notification failed"
fi
exit 0
