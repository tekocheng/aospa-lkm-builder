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
# A successful build shows the manager app link with the version the kernel printed during the build. Without it,
# the short commit as g<8 hex>, like in APK file names. A failed or cancelled one shows the plain commit and the
# run link for the logs.
if [[ "${JOB_STATUS:-unknown}" == "success" && -n "${APK_URL:-}" ]]; then
  app="${KSU_VARIANT:-KernelSU} app: ${APK_URL}"
  if [[ "${KSU_VERSION:-}" =~ ^[0-9]+$ ]]; then
    app+=" (${KSU_VERSION})"
  elif [[ -n "${KSU_REF:-}" ]]; then
    app+=" (g${KSU_REF:0:8})"
  fi
  text+=$'\n'"${app}"
else
  [[ -n "${KSU_REF:-}" ]] && text+=$'\n'"KernelSU: ${KSU_REF:0:12}"
fi
if [[ "${INCLUDE_NOMOUNT:-true}" != "false" && -n "${NOMOUNT_REF:-}" ]]; then
  text+=$'\n'"NoMount: ${NOMOUNT_REF:0:12}"
fi
if [[ "${JOB_STATUS:-unknown}" == "success" && -n "${LKM_VERMAGIC:-}" ]]; then
  text+=$'\n'"Vermagic: ${LKM_VERMAGIC}"
fi
if [[ "${JOB_STATUS:-unknown}" != "success" ]]; then
  [[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"
else
  # The zip holds modules, not a kernel, and is easy to flash by mistake.
  if [[ "${INCLUDE_NOMOUNT:-true}" == "false" ]]; then
    text+=$'\n\n'"Module only (kernelsu.ko). This is not a flashable kernel zip."
  else
    text+=$'\n\n'"Modules only (kernelsu.ko and nomount.ko). This is not a flashable kernel zip."
  fi
fi

api() { printf 'url = "https://api.telegram.org/bot%s/%s"\n' "${TELEGRAM_BOT_TOKEN}" "$1"; }
send_message() {
  curl -fsS --max-time 20 --config - --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" --data-urlencode "text=${text}" --data-urlencode "disable_web_page_preview=true" <<< "$(api sendMessage)" > /dev/null
}
zip_path="${ZIP_PATH:-}"
if [[ "${JOB_STATUS:-unknown}" == "success" && "${SEND_ZIP:-true}" != "false" && -s "${zip_path}" ]]; then
  size="$(stat -c%s "${zip_path}")"; max_zip_bytes="${MAX_ZIP_BYTES:-51380224}"
  if (( size <= max_zip_bytes )); then
    if curl -fsS --max-time 600 --config - --form-string "chat_id=${TELEGRAM_CHAT_ID}" --form-string "caption=${text:0:1000}" -F "document=@${zip_path}" <<< "$(api sendDocument)" > /dev/null; then
      echo "Telegram notification sent with ${zip_path}"; exit 0
    fi
    echo "::warning::Telegram ZIP upload failed; sending text message instead"
    [[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"
  else
    text+=$'\n'"ZIP is $(( size / 1048576 )) MB, too large for Telegram. Download it from the run page."
    [[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"
  fi
fi
if send_message; then echo "Telegram notification sent"; else echo "::warning::Telegram notification failed"; fi
exit 0
