#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/czg-issue-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/fzf"

cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' \
  $'I_1\t#12322\tFix thing' \
  $'I_2\t#12344\tRef thing'
EOF

cat >"$tmp/bin/fzf" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

count_file="${FZF_OUTPUT_DIR}/count"
count=0
[[ -f "$count_file" ]] && count=$(<"$count_file")
count=$((count + 1))
printf '%s\n' "$count" >"$count_file"
cat >"${FZF_OUTPUT_DIR}/${count}.input"

output_file="${FZF_OUTPUT_DIR}/${count}.out"
if [[ ! -f "$output_file" ]]; then
  exit 130
fi
cat "$output_file"
EOF

cat >"$tmp/bin/czg" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${CZG_ISSUES:-}" >"$CZG_CAPTURE_FILE"
printf '%s\n' "$*" >>"$CZG_CAPTURE_FILE"
EOF

chmod +x "$tmp/bin/gh" "$tmp/bin/fzf" "$tmp/bin/czg"

run_script() {
  PATH="$tmp/bin:$PATH" \
    FZF_OUTPUT_DIR="$tmp/fzf" \
    CZG_CAPTURE_FILE="$1" \
    CZ_ISSUE_PREFIX="${CZ_ISSUE_PREFIX:-}" \
    "$root/tool/czg-issue.sh" --hook "$tmp/COMMIT_EDITMSG" >/dev/null
}

printf '%s\n' \
  $'closes\t#12322\tcloses  #12322  Fix thing' \
  $'refs\t#12344\trefs    #12344  Ref thing' >"$tmp/fzf/1.out"

run_script "$tmp/mixed"
if [[ "$(<"$tmp/mixed")" != $'closes #12322, refs #12344\n--hook '"$tmp"'/COMMIT_EDITMSG' ]]; then
  echo "mixed issue prefixes were not passed to czg correctly" >&2
  cat "$tmp/mixed" >&2
  exit 1
fi
if ! grep -Fq $'closes  #12322  Fix thing' "$tmp/fzf/1.input" ||
   ! grep -Fq $'refs    #12322  Fix thing' "$tmp/fzf/1.input" ||
   grep -Fq $'fixes' "$tmp/fzf/1.input"; then
  echo "association columns are not aligned" >&2
  cat "$tmp/fzf/1.input" >&2
  exit 1
fi

rm -f "$tmp/fzf/count"
printf '%s\n' \
  $'closes\t#12322\tcloses  #12322  Fix thing' \
  $'closes\t#12344\tcloses  #12344  Ref thing' >"$tmp/fzf/1.out"
CZ_ISSUE_PREFIX=closes run_script "$tmp/single"
if [[ "$(<"$tmp/single")" != $'closes #12322, closes #12344\n--hook '"$tmp"'/COMMIT_EDITMSG' ]]; then
  echo "CZ_ISSUE_PREFIX compatibility was not preserved" >&2
  cat "$tmp/single" >&2
  exit 1
fi

echo "czg-issue smoke test passed"
