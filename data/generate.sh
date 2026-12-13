#!/bin/sh
# Regenerates the word lists in this folder from their public sources.
set -eu
export LC_ALL=C
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsSL -o "$tmp/enable.txt" \
  https://raw.githubusercontent.com/dolph/dictionary/master/enable1.txt
curl -fsSL -o "$tmp/counts.txt" https://norvig.com/ngrams/count_1w.txt

# Every 3-5 letter word, minus the slurs and sexual words in offensive.txt.
tr -d '\r' < "$tmp/enable.txt" | grep -E '^[a-z]{3,5}$' | sort -u |
  comm -23 - offensive.txt > words.txt

# "word<TAB>count" for the words above, most used first. Names and
# abbreviations that are only common online (uncommon.txt) are left out, so
# they never count as familiar or get picked for a puzzle.
tr -d '\r' < "$tmp/counts.txt" |
  awk -F '\t' 'NR == FNR { ok[$1]; next } $1 in ok { print $1 "\t" $2 }' \
    words.txt - |
  awk -F '\t' 'NR == FNR { bad[$1]; next } !($1 in bad)' uncommon.txt - |
  sort -t "$(printf '\t')" -k2,2nr -k1,1 > frequency.txt

# The 3,000 most used words, in alphabetical order.
sed -n '1,3000p' frequency.txt | cut -f1 | sort > common.txt
