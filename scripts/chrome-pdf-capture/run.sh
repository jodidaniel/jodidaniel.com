#!/usr/bin/env bash
# Weekly Chrome PDF saves for jodidaniel.com (README.md). Runs in WSL on Adam's
# laptop, started by the Windows scheduled task that register-task.ps1 makes,
# from an installed copy (~/.local/bin/jodidaniel-chrome-pdf) so that it never
# runs code from the clone it is about to reset. It brings its own clone to
# origin/main, installs the helper's pinned dependencies, and runs one
# headless Claude Code session with Claude in Chrome.
set -euo pipefail

STATE="${HOME}/.cache/chrome-pdf-capture"
CLONE="${STATE}/jodidaniel.com"
VENV="${STATE}/venv"
LOG="${STATE}/logs/$(date +%Y%m%d-%H%M%S).log"
MODEL="${CHROME_PDF_MODEL:-claude-sonnet-5-6}"
mkdir -p "${STATE}/logs"
exec > >(tee -a "$LOG") 2>&1

if [[ -d "${CLONE}/.git" ]]; then
  git -C "$CLONE" fetch -q origin main
  git -C "$CLONE" checkout -q -f -B main origin/main
  git -C "$CLONE" clean -q -fdx
else
  git clone -q https://github.com/jodidaniel/jodidaniel.com.git "$CLONE"
fi

REQ="${CLONE}/scripts/chrome-pdf-capture/requirements.txt"
[[ -x "${VENV}/bin/python3" ]] || python3 -m venv "$VENV"
"${VENV}/bin/pip" install -q -r "$REQ"

# The session may run this one command and nothing else (see --allowedTools).
mkdir -p "${STATE}/bin"
printf '#!/usr/bin/env bash\nexec %q %q "$@"\n' "${VENV}/bin/python3" "${CLONE}/scripts/chrome-pdf-capture/chrome_pdf.py" \
  >"${STATE}/bin/chrome-pdf"
chmod +x "${STATE}/bin/chrome-pdf"
export PATH="${STATE}/bin:${PATH}"
export CHROME_PDF_WORK="${STATE}/work"
rm -rf "$CHROME_PDF_WORK"

# The AWS profile must be the create-only uploader, never an SSO or admin one.
aws sts get-caller-identity --profile media-archive-uploader --query Arn --output text \
  | grep -q ':user/jodidaniel-com-media-archive-uploader$' \
  || { echo "The media-archive-uploader AWS profile is missing or is not the uploader user."; exit 2; }

# The summary email's addresses stay on the laptop, never in this public repo:
# ~/.config/chrome-pdf-capture/alert.env sets ALERT_FROM and ALERT_TO.
ALERT_FROM="" ALERT_TO=""
ALERT_ENV="${HOME}/.config/chrome-pdf-capture/alert.env"
if [[ -f "$ALERT_ENV" ]]; then
  ALERT_FROM="$(sed -n 's/^ALERT_FROM=//p' "$ALERT_ENV" | head -1)"
  ALERT_TO="$(sed -n 's/^ALERT_TO=//p' "$ALERT_ENV" | head -1)"
fi
PROMPT="$(cat "${CLONE}/scripts/chrome-pdf-capture/PROMPT.md")"
if [[ -n "$ALERT_FROM" && -n "$ALERT_TO" ]]; then
  PROMPT+=$'\n\n## Alert addresses\n\n- From: '"${ALERT_FROM}"$'\n- To: '"${ALERT_TO}"
fi

cd "$CLONE"
claude -p "$PROMPT" \
  --chrome \
  --model "$MODEL" \
  --permission-mode dontAsk \
  --allowedTools "Bash(chrome-pdf:*)" "mcp__claude-in-chrome__*"
