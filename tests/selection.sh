#!/bin/sh
# A changing inventory must be read once, even when the first host fails.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
testdir=$(mktemp -d)
trap 'rm -rf "$testdir"' EXIT
mkdir "$testdir/scripts"
cp "$root/scripts/run-patch" "$testdir/scripts/"
ln -s "$root/playbooks" "$testdir/"

cat > "$testdir/inventory.sh" <<'INVENTORY'
#!/bin/sh
set -eu
echo read >> "$0.reads"
hosts='["first","second"]'
if [ "$(wc -l < "$0.reads")" -gt 1 ]; then hosts='["first","second","unexpected"]'; fi
jq -n --argjson hosts "$hosts" '{_meta: {hostvars: {}}, patch_targets: {hosts: $hosts,
  vars: {ansible_connection:"local", ansible_become:false, ansible_python_interpreter:"/usr/bin/false"}}}'
INVENTORY
chmod 700 "$testdir/inventory.sh"
if "$testdir/scripts/run-patch" -i "$testdir/inventory.sh" > "$testdir/log" 2>&1; then exit 1; fi
test "$(cat "$testdir/inventory.sh.reads")" = read
jq -e '. == ["first", "second"]' "$testdir"/.run/window-*/targets.json >/dev/null
jq -e 'map(.host) == ["first", "second"] and all(.[]; .outcome == "unverified")' "$testdir"/.run/window-*/summary.json >/dev/null

# The ordinary CLI also records the entire selection before connecting.
rm "$testdir/inventory.sh.reads"
if ansible-playbook -i "$testdir/inventory.sh" "$root/playbooks/patch.yml" -e "report_root=$testdir/direct" > "$testdir/direct.log" 2>&1; then exit 1; fi
test "$(cat "$testdir/inventory.sh.reads")" = read
jq -e '. == ["first", "second"]' "$testdir"/direct/window-*/targets.json >/dev/null

# Conflicting extra vars must never redirect a platform entry to another service.
for platform in redis kafka; do
    ansible-playbook -i "$root/inventories/lab/hosts.yml" "$root/playbooks/$platform.yml" -e patch_target_group=all --list-hosts > "$testdir/hosts"
    grep -Eq '^[[:space:]]*hosts \(1\):$' "$testdir/hosts"
    grep -Eq "^[[:space:]]*lima-forge-${platform}$" "$testdir/hosts"
done
ansible-playbook -i "$root/inventories/kube-lab/hosts.yml" "$root/playbooks/kubernetes.yml" -e patch_target_group=kafka --limit lima-forge-w1 --list-hosts > "$testdir/hosts"
grep -Eq '^[[:space:]]*hosts \(1\):$' "$testdir/hosts"
grep -Eq '^[[:space:]]*lima-forge-w1$' "$testdir/hosts"
