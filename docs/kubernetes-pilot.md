# Kubernetes OS patch pilot

The PreProd window covered five control-plane nodes and twelve workers. The local rehearsal uses three kubeadm control planes with stacked etcd, two workers and two HAProxy VMs. Three voting members keep quorum when one control plane reboots. The workers run a two-replica deployment with a disruption budget. Each node has its own bootable EL9 kernel, kubelet and containerd.

## Start the Mac lab

Use Lima with the macOS VZ driver and Ansible as described in the [main runbook](../README.md#run-the-lab). Run the commands from the checkout in one shell. The seven guests use about 12 GiB of configured memory. A dedicated short Lima home keeps the cluster independent of other labs.

```sh
export LIMA_HOME="$HOME/.lima-forge-kube"
mkdir -p "$LIMA_HOME"
make kube-lab
```

If you used `make tools` for Ansible, add `$HOME/.local/share/playbook-forge/venv/bin` to your shell’s `PATH` for the direct commands below.

Initial provisioning downloads Rocky 9.9, Kubernetes 1.32.4, container images, pinned runtime archives and signed kernel RPMs. Those Kubernetes and runtime versions reproduce the historical window. The lab uses Flannel, Rocky's signed packages and a synthetic advisory. Each HAProxy peer has its own TCP endpoint. Kubeadm uses the first peer as its stable endpoint. VIP failover, the client's CNI and external storage require site testing.

## Rehearse a worker window

The same patch play drives readiness and apply. Select one node per invocation. Keep both load balancers and all cluster members in inventory even when using `--limit`.

```sh
inv=inventories/kube-lab/hosts.yml
ansible-playbook -i "$inv" playbooks/kubernetes.yml --limit lima-forge-w1
ansible-playbook -i "$inv" playbooks/kubernetes.yml --limit lima-forge-w1 -e patch_apply=true
```

Readiness verifies the host and Kubernetes boot identity, cluster membership, node and runtime health, assigned pods and storage, and specified platform rollouts. It records budgets, stages the advisory RPMs, checks signatures and previews the exact transaction. If a containerd update is in scope, it validates the approved local archive and staged executable. Inspect `targets.json`, `eviction-review.txt` and the host report in the printed private window directory before applying.

Apply takes a cluster-wide hold and a host hold. It verifies a protected configuration and runtime backup, drains one node with eviction, and waits for the required workloads on the remaining capacity. The play respects disruption budgets and stops on unreviewed local storage or unmanaged pods. It applies the reviewed RPM transaction, activates any approved runtime update, verifies the selected and previous boot entries, and reboots when required. The cluster must observe the new boot ID, expected kernel and runtime before scheduling is restored. Running apply again on a current, healthy host should record `already current and healthy`.

## Rehearse a control-plane window

Choose a healthy etcd follower. On the lab, inspect the current leader on CP1 using this command. Substitute a follower in both invocations if CP2 is leading.

```sh
limactl shell forge-cp1 -- sudo /usr/local/bin/etcdctl \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/healthcheck-client.crt \
  --key=/etc/kubernetes/pki/etcd/healthcheck-client.key endpoint status --cluster -w table

ansible-playbook -i "$inv" playbooks/kubernetes.yml --limit lima-forge-cp2
ansible-playbook -i "$inv" playbooks/kubernetes.yml --limit lima-forge-cp2 -e patch_apply=true
```

The observer is another control-plane host. It checks each direct API endpoint and the load-balanced API, verifies etcd can commit on every member, and inspects the snapshot saved on the observer. Both proxies must show the target in maintenance and the surviving backends up. After the reboot the play repeats the direct API and etcd checks before returning the backend to both proxies, verifying actual health, and uncordoning. To rehearse the backend identity check, change another control-plane node’s `kube_backend_server` in a copy of the lab inventory. Readiness should fail even when all three API backends are up.

Stop the local VMs when finished. Use the same `LIMA_HOME` when restarting.

```sh
make kube-stop
```

## Use a private Dev/Test inventory

Copy the [example inventory](../inventories/kube-lab/hosts.yml) and [window variables](../inventories/kube-lab/group_vars/kubelet.yml) to the private inventory. Replace Lima SSH settings, the hostname and **expected IP for each node**, the Kubernetes node names, HAProxy backend/server names and socket path, and the API/etcd client paths. The control-plane group must represent the stacked voting members and their reachable TLS endpoints. Keep a consistent first load-balancer host across invocations because it owns the cluster hold. On the surviving control-plane hosts, supply an approved kubeconfig and context with the operator permissions for the procedure. On both HAProxy peers, supply access to the local administration socket.

Supply the change ID, recovery reference, site-approved Satellite repositories, per-host advisories, exact RPM builds and target kernel. Inventory the Deployments and DaemonSets whose availability is required, including site-specific CNI and CSI components. The play holds on unmanaged pods, host paths, node-bound volumes and unreviewed scratch data. For a verified disposable `emptyDir`, add the exact pod UID and approved volume names from `eviction-review.txt` to the private window, for example `kube_disposable_volumes: {"reviewed-pod-uid": ["scratch"]}`. The play rechecks the volumes after cordoning and requests eviction with a UID precondition. A new pod needs its own review. The Engineer reviews remaining storage and capacity exceptions separately. A runtime change requires the trusted archive already on the node, its SHA-256, intended version and all four runtime binaries in the verified backup scope. Omit the runtime variables for an OS-only window. Real workloads, air-gap access, private registry pulls, storage failover and site-specific sudo policy need verification during Dev/Test readiness.

## Handle a failed window

After an interruption, inspect both holds. If release was interrupted, the host hold may already be gone while the cluster hold still blocks another window. Read the controller's `.run/window-*` evidence, the target's `/var/lib/playbook-forge-os.hold/window.json`, and the coordinating proxy's `/var/lib/playbook-forge-kubernetes.hold/window.json`. From the surviving peer, check the node's scheduling state, affected workloads, endpoint readiness and both backend states before choosing recovery. A drain can evict some pods before a budget blocks it.

If the patch did not start, reconcile evictions and restore the original scheduling and proxy state after confirming health. For a reachable, still-cordoned **worker** that has booted the new kernel and failed verification, the Engineer can approve recovery with the following command.

```sh
ansible-playbook -i "$inv" playbooks/recover.yml --limit lima-forge-w2 -e kernel_recovery_approved=true
```

Replace the example worker with the held host. Recovery matches both holds, checks the protected archive digest and rechecks eviction. A cordoned worker may be `NotReady`. If its reported boot ID is stale, the worker’s local machine ID must match the Kubernetes node record. All peers must be Ready and the required workloads must be available there. Only a DaemonSet pod on the held worker may be unavailable. Recovery restores the saved runtime tools if they changed and boots the retained kernel. It verifies the previous kernel and runtime through the host and cluster. Other RPM changes remain installed. Both holds and the cordon stay in place for the Engineer. A failed recovery also keeps its recovery marker for investigation. The play requires a recorded, distinct previous kernel and a reachable worker running the target kernel. Runtime-only reversals and console recovery need separate Engineer review.

For a failed control plane, keep the API backend isolated and follow the site's reviewed recovery procedure. Snapshot restoration requires a separate cluster recovery decision. After recovery, verify platform health, restore the original scheduling and backend state, archive the results, then release the **matching** holds. A host that fails to boot requires console or VM recovery.

For a read-only API inventory from a workstation, the [baseline play](../playbooks/kubernetes-baseline.yml) accepts explicit `pilot_kubeconfig` and `pilot_context` variables. The [small kind fixture](../lab/kind-baseline.yml) can exercise that query on a machine with less memory.

### Rehearse worker recovery on a disposable VM

On a fresh `forge-w2`, prevent kubelet from starting only under the target kernel. The lab mirror contains one approved kernel build.

```sh
limactl shell forge-w2 -- sudo sh -eu -c '
  target=$(rpm -qp --qf "%{VERSION}-%{RELEASE}.%{ARCH}" /srv/forge-repo/kernel-core-*.rpm)
  test "$(uname -r)" != "$target"
  install -d /etc/systemd/system/kubelet.service.d
  printf "[Unit]\nConditionKernelVersion=!%s\n" "$target" > /etc/systemd/system/kubelet.service.d/90-forge-drill.conf
  systemctl daemon-reload
'
ansible-playbook -i "$inv" playbooks/kubernetes.yml --limit lima-forge-w2 -e patch_apply=true
```

The apply should fail on kubelet health after reboot. Wait for the API to report the held worker `NotReady,SchedulingDisabled`, then run the approved worker recovery command above. Verify that the worker reports `Ready,SchedulingDisabled` with its original kernel and runtime, and that both holds still exist. Remove the test drop-in before another rehearsal.

```sh
limactl shell forge-w2 -- sudo rm -f /etc/systemd/system/kubelet.service.d/90-forge-drill.conf
limactl shell forge-w2 -- sudo systemctl daemon-reload
```
