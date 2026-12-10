#!/usr/bin/env bash
# Send a Telegram message about the finished build job.
# Does nothing when the bot secrets are not set, and never fails the job.
set -uo pipefail

if [[ -z "${TELEGRAM_BOT_TOKEN:-}" || -z "${TELEGRAM_CHAT_ID:-}" ]]; then
  echo "Telegram notification skipped: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID is not set"
  exit 0
fi

include_ksu="${INCLUDE_KSU:-true}"
include_nomount="${INCLUDE_NOMOUNT:-true}"
nomount_ko_path="${NOMOUNT_KO_PATH:-lkm/nomount-android12-5.10.ko}"

case "${JOB_STATUS:-unknown}" in
  success) icon="✅"; word="Build succeeded" ;;
  cancelled) icon="⚠️"; word="Build cancelled" ;;
  *) icon="❌"; word="Build failed" ;;
esac

text="${icon} ${word}: marble / ${SOURCE_BRANCH:-?} / ${KSU_VARIANT:-?} LKM (r${RUN_NUMBER:-?})"
# A successful build shows the manager app link with the version the kernel printed during the build. Without it,
# the short commit as g<8 hex>, like in APK file names. A failed or cancelled one shows the plain commit and the
# run link for the logs.
if [[ "${include_ksu}" != "false" ]]; then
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
fi

if [[ "${include_nomount}" != "false" ]]; then
  if [[ -n "${NOMOUNT_TAG:-}" && -n "${NOMOUNT_REF:-}" ]]; then
    text+=$'\n'"NoMount: ${NOMOUNT_TAG} (${NOMOUNT_REF:0:12})"
  elif [[ -n "${NOMOUNT_REF:-}" ]]; then
    text+=$'\n'"NoMount: ${NOMOUNT_REF:0:12}"
  fi
fi

if [[ "${JOB_STATUS:-unknown}" == "success" && -n "${LKM_VERMAGIC:-}" ]]; then
  text+=$'\n'"Vermagic: ${LKM_VERMAGIC}"
fi

if [[ "${JOB_STATUS:-unknown}" != "success" ]]; then
  [[ -n "${ERROR_EXCERPT:-}" ]] && text+=$'\n'"Error: ${ERROR_EXCERPT}"
  [[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"
else
  if [[ "${include_ksu}" == "false" ]]; then
    text+=$'\n\n'"Flashable NoMount metamodule ZIP for KernelSU / APatch (contains ${nomount_ko_path})."
  elif [[ "${include_nomount}" == "false" ]]; then
    text+=$'\n\n'"Module only (kernelsu.ko). This is not a flashable kernel zip."
  else
    text+=$'\n\n'"Modules only (kernelsu.ko and nomount.ko). This is not a flashable kernel zip."
  fi
fi

api() { printf 'url = "https://api.telegram.org/bot%s/%s"\n' "${TELEGRAM_BOT_TOKEN}" "$1"; }
send_message() {
  curl -fsS --max-time 20 --config - --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" --data-urlencode "text=${text}" --data-urlencode "disable_web_page_preview=true" <<< "$(api sendMessage)" > /dev/null
}
send_document() {
  local doc_path="$1" caption="$2"
  curl -fsS --max-time 600 --config - --form-string "chat_id=${TELEGRAM_CHAT_ID}" --form-string "caption=${caption:0:1000}" -F "document=@${doc_path}" <<< "$(api sendDocument)" > /dev/null
}

max_zip_bytes="${MAX_ZIP_BYTES:-51380224}"
nomount_zip="${NOMOUNT_ZIP_PATH:-}"

if [[ "${include_ksu}" == "false" ]]; then
  zip_path="${nomount_zip}"
else
  zip_path="${ZIP_PATH:-}"
fi

sent_main=false
if [[ "${JOB_STATUS:-unknown}" == "success" && "${SEND_ZIP:-true}" != "false" && -s "${zip_path}" ]]; then
  size="$(stat -c%s "${zip_path}")"
  if (( size <= max_zip_bytes )); then
    if send_document "${zip_path}" "${text}"; then
      echo "Telegram notification sent with ${zip_path}"
      sent_main=true
    else
      echo "::warning::Telegram ZIP upload failed; sending text message instead"
      [[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"
    fi
  else
    text+=$'\n'"ZIP is $(( size / 1048576 )) MB, too large for Telegram. Download it from the run page."
    [[ -n "${RUN_URL:-}" ]] && text+=$'\n'"${RUN_URL}"
  fi
fi

if [[ "${sent_main}" != "true" ]]; then
  if send_message; then echo "Telegram notification sent"; else echo "::warning::Telegram notification failed"; fi
fi

# For combined KernelSU + NoMount builds, also send the standalone flashable NoMount metamodule ZIP.
if [[ "${JOB_STATUS:-unknown}" == "success" && "${include_ksu}" != "false" && "${include_nomount}" != "false" \
      && "${SEND_ZIP:-true}" != "false" && "${SEND_NOMOUNT_ZIP:-true}" != "false" && -s "${nomount_zip}" ]]; then
  nm_size="$(stat -c%s "${nomount_zip}")"
  if (( nm_size <= max_zip_bytes )); then
    nm_label="${NOMOUNT_TAG:-${NOMOUNT_REF:0:12}}"
    nm_caption="📦 Flashable NoMount metamodule: marble / ${SOURCE_BRANCH:-?}"
    [[ -n "${nm_label}" ]] && nm_caption+=" (${nm_label})"
    nm_caption+=$'\n'"Flash directly in KernelSU Manager / APatch (${nomount_ko_path})."
    if send_document "${nomount_zip}" "${nm_caption}"; then
      echo "Telegram flashable NoMount module sent: ${nomount_zip}"
    else
      echo "::warning::Telegram NoMount module ZIP upload failed"
    fi
  fi
fi

exit 0
