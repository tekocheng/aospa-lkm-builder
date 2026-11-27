#!/usr/bin/env bash
# Send a Telegram message about the finished build job.
# Does nothing when the bot secrets are not set, and never fails the job.
set -uo pipefail

if [[ -z "${TELEGRAM_BOT_TOKEN:-}" || -z "${TELEGRAM_CHAT_ID:-}" ]]; then
  echo "Telegram notification skipped: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID is not set"
  exit 0
fi

case "${JOB_STATUS:-unknown}" in
  success) icon="✅"; word="Build succeeded" ;;
  cancelled) icon="⚠️"; word="Build cancelled" ;;
  *) icon="❌"; word="Build failed" ;;
esac

text="${icon} ${word}: marble / ${SOURCE_BRANCH:-?} / ${KSU_VARIANT:-?} LKM (r${RUN_NUMBER:-?})"
[[ -n "${KSU_REF:-}" ]] && text+=$'\n'"KernelSU: ${KSU_REF:0:12}"
[[ -n "${NOMOUNT_REF:-}" ]] && text+=$'\n'"NoMount: ${NOMOUNT_REF:0:12}"
[[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"

# The token goes through curl's config on stdin so it never appears in the process list.
if curl -fsS --max-time 20 --config - \
    --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
    --data-urlencode "text=${text}" \
    --data-urlencode "disable_web_page_preview=true" \
    <<< "url = \"https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage\"" > /dev/null; then
  echo "Telegram notification sent"
else
  echo "::warning::Telegram notification failed"
fi
exit 0
