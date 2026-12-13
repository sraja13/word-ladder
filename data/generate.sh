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

# Slurs and sexual words to leave out. The list is stored in ROT13 (each
# letter moved 13 places) so nobody reads it by accident; this decodes it.
tr 'a-z' 'n-za-m' < offensive.rot13 | sort > "$tmp/offensive.txt"

# Every 3-5 letter word, minus the offensive ones.
tr -d '\r' < "$tmp/enable.txt" | grep -E '^[a-z]{3,5}$' | sort -u |
  comm -23 - "$tmp/offensive.txt" > words.txt

# "word<TAB>count" for the words above, most used first. Names and
# abbreviations that are only common online (uncommon.txt) are left out, so
# they never count as familiar or get picked for a puzzle.
tr -d '\r' < "$tmp/counts.txt" |
  awk -F '\t' 'NR == FNR { ok[$1]; next } $1 in ok { print $1 "\t" $2 }' \
    words.txt - |
  awk -F '\t' 'NR == FNR { bad[$1]; next } !($1 in bad)' uncommon.txt - |
  sort -t "$(printf '\t')" -k2,2nr -k1,1 > frequency.txt

# The 5,000 most used words, in alphabetical order.
sed -n '1,5000p' frequency.txt | cut -f1 | sort > common.txt
