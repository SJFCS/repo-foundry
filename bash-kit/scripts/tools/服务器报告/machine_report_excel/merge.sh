#!/usr/bin/env bash
# ./merge.sh merged.csv summary-*.csv
set -e

out=$1
shift

head -n 1 "$1" > "$out"

for file in "$@"; do
    tail -n +2 "$file" >> "$out"
done

echo "合并完成: $out"
