#!/bin/sh
# Regression checks for the Puma (10.1) OpenSSH build compatibility patches.
# Run from the repo root or anywhere; skips the tarball/source checks if no
# cached OpenSSH tarball is available.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-cc}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/aqt-openssh-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "== Puma monotime unit test =="
"$CC" -O2 -Wall -Wextra -o "$TMP/puma_monotime_test" \
    "$ROOT/tests/puma_monotime_test.c"
"$TMP/puma_monotime_test"

echo "== OpenSSH misc.c monotime patch test =="
cat > "$TMP/misc.c" <<'C'
#include "includes.h"
void
monotime_ts(struct timespec *ts)
{
	struct timeval tv;
	gettimeofday(&tv, NULL);
	ts->tv_sec = tv.tv_sec;
	ts->tv_nsec = (long)tv.tv_usec * 1000;
}
C
awk -f "$ROOT/tools/openssh/puma/patch-monotime.awk" "$TMP/misc.c" > "$TMP/misc.out"
grep -q '^#include "puma-monotime.h"$' "$TMP/misc.out"
grep -q 'aqt_puma_monotime_ts(ts);' "$TMP/misc.out"
! grep -q 'gettimeofday(&tv, NULL);' "$TMP/misc.out"
! grep -q 'ts->tv_sec = tv.tv_sec;' "$TMP/misc.out"

TARBALL=
for f in "$ROOT"/build/openssh-cache/openssh-*.tar.gz; do
    [ -f "$f" ] && TARBALL=$f && break
done
if [ -n "$TARBALL" ]; then
    MISCPATH=$(tar -tzf "$TARBALL" 2>/dev/null | grep '/misc\.c$' | head -n 1)
    if [ -n "$MISCPATH" ]; then
        tar -xOzf "$TARBALL" "$MISCPATH" \
            | awk -f "$ROOT/tools/openssh/puma/patch-monotime.awk" > "$TMP/upstream.out"
        grep -q '^#include "puma-monotime.h"$' "$TMP/upstream.out"
        grep -q 'aqt_puma_monotime_ts(ts);' "$TMP/upstream.out"
        ! grep -q 'gettimeofday(&tv, NULL);' "$TMP/upstream.out"
    else
        echo "skipping cached OpenSSH tarball check (misc.c not found)"
    fi
else
    echo "skipping cached OpenSSH tarball check (no build/openssh-cache tarball)"
fi

grep -q 'patch-monotime.awk' "$ROOT/tools/build-openssh.sh"
grep -q 'puma-monotime.h' "$ROOT/tools/build-openssh.sh"
echo "ALL TESTS PASSED"
