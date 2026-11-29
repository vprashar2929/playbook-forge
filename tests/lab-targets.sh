#!/bin/sh
# A failed Lima inventory lookup must stop setup before it tries to start a VM.
set -eu
testdir=$(mktemp -d)
trap 'rm -rf "$testdir"' EXIT

cat > "$testdir/limactl" <<'LIMA'
#!/bin/sh
echo "$1" >> "$LIMA_TEST_LOG"
test "$1" != list
LIMA
chmod 700 "$testdir/limactl"
export LIMA_TEST_LOG="$testdir/calls"
for target in lab kube-lab; do
    : > "$LIMA_TEST_LOG"
    if PATH="$testdir:$PATH" make "$target" PLAY=true > "$testdir/log" 2>&1; then exit 1; fi
    test "$(cat "$LIMA_TEST_LOG")" = list
done
