#!/usr/bin/env bash

set -euo pipefail

cd /root/git/f2b-output

: "${FAIL2BAN_REPORT_BIN:?FAIL2BAN_REPORT_BIN must be set}"

PREFIX="${1:-}"
COMMIT_MESSAGE="${FAIL2BAN_REPORT_COMMIT_MESSAGE:-Update fail2ban reports}"
COPY_WWW_PATH="${COPY_WWW_PATH:-}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  printf 'This script must be run inside a git repository.\n' >&2
  exit 1
fi

git pull --ff-only

STATUS_OUTPUT="$(fail2ban-client status)"
JAIL_LINE="$(printf '%s\n' "$STATUS_OUTPUT" | sed -n 's/.*Jail list:[[:space:]]*//p' | head -n 1)"

if [[ -z "$JAIL_LINE" ]]; then
  printf 'Could not find "Jail list" in fail2ban-client status output.\n' >&2
  exit 1
fi

IFS=',' read -r -a RAW_JAILS <<< "$JAIL_LINE"

if [[ "${#RAW_JAILS[@]}" -eq 0 ]]; then
  printf 'No jails found in fail2ban-client status output.\n' >&2
  exit 1
fi

generated_files=()

for raw_jail in "${RAW_JAILS[@]}"; do
  jail="$(printf '%s' "$raw_jail" | xargs)"

  if [[ -z "$jail" ]]; then
    continue
  fi

  output_file="${PREFIX}${jail}-report.html"
  printf 'Generating %s\n' "$output_file"
  if ! fail2ban-client status "$jail" | "$FAIL2BAN_REPORT_BIN" > "$output_file"; then
    rm -f "$output_file"
    printf 'Skipping %s: report generation failed or no banned IPs found\n' "$jail" >&2
    continue
  fi

  generated_files+=("$output_file")
done

if [[ "${#generated_files[@]}" -eq 0 ]]; then
  printf 'No reports were generated. Skipping git add/commit/push.\n' >&2
  exit 0
fi

shopt -s nullglob
html_files=(./*.html)
shopt -u nullglob

{
  printf '%s\n' '<!doctype html>'
  printf '%s\n' '<html lang="en">'
  printf '%s\n' '<head>'
  printf '%s\n' '  <meta charset="utf-8">'
  printf '%s\n' '  <meta name="viewport" content="width=device-width, initial-scale=1">'
  printf '%s\n' '  <title>Fail2ban Reports</title>'
  printf '%s\n' '  <style>'
  printf '%s\n' '    body { font-family: sans-serif; margin: 2rem; line-height: 1.5; }'
  printf '%s\n' '    h1 { margin-bottom: 1rem; }'
  printf '%s\n' '    ul { padding-left: 1.25rem; }'
  printf '%s\n' '    li + li { margin-top: 0.4rem; }'
  printf '%s\n' '  </style>'
  printf '%s\n' '</head>'
  printf '%s\n' '<body>'
  printf '%s\n' '  <h1>Fail2ban Reports</h1>'
  printf '%s\n' '  <ul>'

  for html_file in "${html_files[@]}"; do
    file_name="${html_file#./}"

    if [[ "$file_name" == "index.html" ]]; then
      continue
    fi

    printf '    <li><a href="%s">%s</a></li>\n' "$file_name" "$file_name"
  done

  printf '%s\n' '  </ul>'
  printf '%s\n' '</body>'
  printf '%s\n' '</html>'
} > index.html

if [[ -n "$COPY_WWW_PATH" ]]; then
  mkdir -p "$COPY_WWW_PATH"
  shopt -s nullglob
  html_files=(./*.html)
  shopt -u nullglob

  if [[ "${#html_files[@]}" -gt 0 ]]; then
    cp -- "${html_files[@]}" "$COPY_WWW_PATH"/
  fi
fi

git add -- "${generated_files[@]}" index.html

if git diff --cached --quiet -- "${generated_files[@]}" index.html; then
  printf 'No report changes detected. Skipping git commit/push.\n'
  exit 0
fi

git commit -m "$COMMIT_MESSAGE"
git push

