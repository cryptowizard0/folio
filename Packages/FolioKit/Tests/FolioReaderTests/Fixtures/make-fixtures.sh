#!/bin/sh
# Rebuilds sample-epub2.epub and sample-epub3.epub from the epub2/ and epub3/ sources next to this script.
# OCF: the first entry is `mimetype`, stored (no compression, no extra field); everything else follows.
set -eu
cd "$(dirname "$0")"
for v in epub2 epub3; do
  out="$PWD/sample-$v.epub"
  rm -f "$out"
  (cd "$v" && zip -X0q "$out" mimetype && zip -Xr9Dq "$out" . -x mimetype -x '.*')
done
