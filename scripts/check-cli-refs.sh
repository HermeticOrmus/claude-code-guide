#!/usr/bin/env bash
# Checks that every `claude <subcommand ...>` written in a fenced code block of a markdown
# file exists in the installed claude CLI.
# Usage: bash scripts/check-cli-refs.sh [FILE]     (default: README.md at the repo root)
# Exit 0 when every command exists, 1 when one is missing, 2 when it cannot run.
# It only runs `claude ... --help`. It writes no file and reads no config.
#
# How a word is judged: the "Commands:" list of the parent's --help decides. The exit code
# of --help proves nothing, because `claude plugin frobnicate --help` exits 0 and prints the
# help of `claude plugin`. A word after a command that lists no subcommands is an argument
# (`starter-kit` in `claude plugin install starter-kit`) and is not checked.
# Known limit: a command that lists subcommands and also takes an argument (`claude [prompt]`,
# `claude plugin eval [target]`) would fail on a bare lowercase word as its argument. The
# README has none today (its arguments there are quoted, flags or paths), so no case is made.
set -euo pipefail
if [[ $# -gt 0 ]]; then
  FILE="$1"
else
  cd "$(dirname "$0")/.."
  FILE="README.md"
fi
command -v claude >/dev/null || { echo "check-cli-refs.sh: claude is not on PATH" >&2; exit 2; }
[[ -r "$FILE" ]] || { echo "check-cli-refs.sh: cannot read $FILE" >&2; exit 2; }

# subs "claude plugin marketplace" sets LIST to the subcommand names of that command, one
# per line, aliases (`remove|rm`) as separate names. --help runs once per parent.
declare -A SUBS
subs() {
  local words
  if [[ -z "${SUBS[$1]+set}" ]]; then
    read -r -a words <<<"${1#claude}"
    SUBS[$1]="$(claude "${words[@]}" --help 2>/dev/null |
      awk '/^Commands:/{f=1; next} f && /^  [a-z]/{print $1}' | tr '|' '\n')"
  fi
  LIST="${SUBS[$1]}"
}
subs claude
[[ -n "$LIST" ]] || { echo "check-cli-refs.sh: claude --help lists no commands" >&2; exit 2; }

# Every distinct chain with the line of its first use: "LINE<TAB>claude word word".
chains="$(awk '/^```/{f=!f; next} f && /claude/{print NR "\t" $0}' "$FILE" |
  while IFS=$'\t' read -r nr line; do
    { grep -o -E '(^|[^[:alnum:]/._-])claude( +[a-z][a-z-]*)+' <<<"$line" || true; } |
      sed -E -e 's/^[^c]?claude/claude/' -e 's/ +/ /g' -e "s/^/$nr\t/"
  done | sort -t$'\t' -k2,2 -k1,1n | awk -F'\t' '!seen[$2]++')"

total=0
missing=0
while IFS=$'\t' read -r nr chain; do
  [[ -n "$chain" ]] || continue
  total=$((total + 1))
  parent="claude"
  state=ok
  for word in ${chain#claude}; do
    subs "$parent"
    [[ -n "$LIST" ]] || break                       # no subcommands: the rest are arguments
    grep -qx -e "$word" <<<"$LIST" || { state=MISSING; break; }
    parent="$parent $word"
  done
  if [[ $state == ok ]]; then
    echo "ok  $chain"
  else
    missing=$((missing + 1))
    echo "MISSING  $chain  ($FILE:$nr)"
  fi
done <<<"$chains"

echo "check-cli-refs.sh: $total commands in $FILE, $missing missing"
[[ $missing -eq 0 ]]
