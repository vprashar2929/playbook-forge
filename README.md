# playbook-forge

This pilot rehearses an approved Enterprise Linux 9 **OS patch window**. The Mac runs Ansible over SSH to two dedicated Rocky Linux VMs. One hosts Redis and the other hosts a Kafka broker/controller. The playbook patches the operating system on one host at a time, verifies the running kernel and waits for that host's platform to recover.

The [Kubernetes patch pilot](docs/kubernetes-pilot.md) uses the shared OS patch sequence with dedicated control-plane and worker VMs, stacked etcd, two API load balancers and a staged containerd update.

## Patch architecture

The Engineer selects the approved hosts from a private inventory. The default run checks readiness and records the package plan. With `patch_apply=true`, Ansible patches one host at a time and checks its platform before advancing. A host that is already current and healthy skips maintenance. For Kubernetes, the patch playbook accepts one node per invocation.

![Ansible patch workflow from host selection and readiness through patching, platform verification, and recovery after a failed check.](docs/assets/ansible-patching-architecture.png)

If a check fails during maintenance, the selected rollout stops for the Engineer. The control node keeps the run evidence under `.run/`. The host hold lives on the target. For Kubernetes, the first HAProxy peer holds the cluster-wide lock. On success, Ansible saves verified evidence before releasing the holds.

To update the diagram, open the [editable Excalidraw source](docs/assets/ansible-patching-architecture.excalidraw), export the PNG alongside it, and commit both files together.

## Run the lab

Use the Mac as the control node. With Lima and `ansible-playbook` on your PATH, run these commands from the checkout. The first playbook invocation checks readiness. The second applies the approved patch window.

```sh
make lab
ansible-playbook -i inventories/lab/hosts.yml playbooks/patch.yml
ansible-playbook -i inventories/lab/hosts.yml playbooks/patch.yml -e patch_apply=true
make stop
```

If you need the pinned Ansible version, install Lima and Python 3.12 (`brew install lima python@3.12`), run `make tools`, then activate it with `. "$HOME/.local/share/playbook-forge/venv/bin/activate"`. Dependencies are installed outside the checkout.

`make lab` creates `forge-redis` and `forge-kafka` (two CPUs and 3 GiB default memory each). It builds a local DNF repository on each guest from vendor-signed kernel RPMs and gives the package set a **synthetic lab advisory**. The lab uses the distribution's Redis package and pins Kafka 3.9.1. It uses a loopback plaintext Kafka listener; the private inventory supplies client-side TLS/SASL settings where required. Initial setup uses the internet. The patch window stages signed RPMs from this guest-local repository. Lima provides SSH, and the services listen on guest loopback.

`make ready` stages the advisory RPMs in a temporary directory, checks their signatures, previews the local DNF transaction and removes the staged files. Services stay online. `make patch` applies the approved transaction. The repeat run should report both hosts already current and healthy. `make stop` preserves the VM disks. To reset a disposable lab, stop the VMs, delete each with `limactl delete NAME`, then run `make lab`.

## Select a platform

Run the [Redis](playbooks/redis.yml), [Kafka](playbooks/kafka.yml) or [Kubernetes](playbooks/kubernetes.yml) playbook to select that platform within `patch_targets`. Each uses the same OS patch sequence and approval flag. Add `--list-hosts` to preview the selection without connecting to the servers. For Kubernetes, select exactly one worker or control-plane node with `--limit`. The HAProxy peers participate in control-plane maintenance. Patching the proxy hosts themselves would require a separate procedure.

```sh
ansible-playbook -i inventories/lab/hosts.yml playbooks/redis.yml
ansible-playbook -i inventories/lab/hosts.yml playbooks/kafka.yml
ansible-playbook -i inventories/kube-lab/hosts.yml playbooks/kubernetes.yml --limit lima-forge-w1
```

## What the Engineer's patch run does

| Manual step | Playbook behavior |
| --- | --- |
| Confirm host, role and scope | Record the selected hosts before the first connection. Match hostname, EL9, service role and topology. Match the inventory IP when supplied (required in cluster mode). Require a change ID, recovery reference, advisory list, approved repositories and exact target package builds. |
| Establish a baseline | Capture running/default kernel, boot ID, RPM inventory, failed units, free space and role health. Redis checks liveness, replication, persistence and key count. Kafka checks the expected KRaft voters, leader, follower lag, unavailable partitions, under-replicated partitions and partitions below minimum ISR. |
| Preview, review and stage | DNF downloads the selected advisory upgrade and its dependencies from the approved repositories. Check the RPM headers against the approved missing builds, verify every signature, and preview the offline install. A proposed kernel removal or unrelated package removal stops the run before service shutdown. |
| Prepare and patch | Acquire a persistent host hold. Archive and compare the service configuration. Run the site’s maintenance preparation, stop the service and check surviving peers where applicable. Install the staged RPMs with `ansible.builtin.dnf` and all repositories disabled. Compare DNF’s changes with the preview and record the new DNF history ID. An ambiguous history entry holds the run for review. |
| Reboot and verify | Check old and new boot entries, select the approved kernel, reboot and reconnect when required. A package-only change that needs no reboot restarts the stopped service. Set `patch_force_reboot` if an active change window explicitly calls for reboot. Verify `uname -r`, installed targets, zero remaining scoped work, automatic service startup, failed units and reboot status. Sample role health twice across the observation interval before advancing. |
| Close out | Save verified results on the controller before releasing the host hold and, for Kubernetes, the cluster hold. Record completion after both applicable releases. An unreachable or unvisited host stays unverified. A failed or interrupted change holds the rollout for the Engineer. Authenticated rescanning is a separate verification step. |

The lab intentionally permits an outage of each single instance. Host separation demonstrates that maintenance on Redis can stop before Kafka changes. Zero-downtime failover requires peers.

## Rehearse recovery

On a baseline Redis guest, run `make rollback-drill` **before** the first successful patch. The drill prevents Redis from starting under the target kernel, invokes the real two-host patch run and verifies that Kafka retained both its boot ID and installed kernel list. It runs the single-host recovery playbook and removes the test fault. The recovered host stays held.

The recovery play requires a reachable, explicitly approved single-node host, a matching held change, the target kernel currently running and a distinct retained previous boot entry. It boots the previous kernel and repeats platform checks. Installed RPMs, service data and configuration have separate recovery procedures. An uncertain transaction, inaccessible host or cluster recovery requires reconciliation over the management console.

After reviewing the lab evidence, check the running kernel and Redis, then archive the hold before retrying.

```sh
limactl shell forge-redis -- uname -r
limactl shell forge-redis -- redis-cli ping
limactl shell forge-redis -- sudo mv -T /var/lib/playbook-forge-os.hold "/var/backups/playbook-forge/reviewed-$(date +%s)"
make patch
```

## Run against an existing Dev/Test inventory

Keep client inventory, credentials, topology procedures and real advisory manifests outside this public repository. Use the same Ansible CLI as the lab. On a disconnected control node, install the pinned Python dependency from your internal package mirror or wheelhouse. Only lab creation uses Lima. The existing Dev/Test hosts need system Python with DNF4/RPM bindings, grubby, needs-restarting, platform CLIs, persistent SSH access through reboot and approved privilege escalation.

```sh
ansible-playbook -i /path/to/dev/hosts.yml playbooks/patch.yml --limit approved_group
ansible-playbook -i /path/to/dev/hosts.yml playbooks/patch.yml --limit approved_group -e patch_apply=true
ansible-playbook -i /path/to/dev/hosts.yml playbooks/recover.yml --limit one_held_host
```

Define `patch_targets` with role groups `redis` and `kafka`. Use [the synthetic lab inputs](inventories/lab/group_vars/all.yml) as the inventory contract. Set `patch_repos` to the approved, published content-view repository IDs, `patch_advisories` to that host's findings, and `patch_targets_nevra` and `patch_kernel` to the reviewed builds. Nonzero epochs use `name-epoch:version-release.arch`. Supply a frozen repository view and pre-enrolled signing keys. Every incoming dependency must appear in the approved builds. The offline transaction uses a temporary copy of the host’s DNF configuration with kernel pruning disabled so the previous boot entry remains available. A private snapshot/restore record belongs in `recovery_reference`. The playbook makes a configuration archive on the host; arrange an independent backup and console through the site's existing process.

Set `patch_role`, `expected_hostname`, `config_paths`, `patch_change_id` and `patch_topology` per host or group. Use `redis_cli_args` for the local Redis listener/TLS/ACL and a vaulted `redis_password` if required. Set `kafka_bin`, `kafka_bootstrap`, `kafka_voters` and optional persistent guest-side `kafka_command_config` for the actual listener and credentials. Set `allowed_failed_units` only for reviewed exceptions. Use one designated control node and schedule one active run per service group. The patch play processes one host at a time and takes an exclusive hold on that host before maintenance.

Redis health checks use `redis-cli -e` so command errors stop the window at the failed probe. The account needs `PING`, `INFO`, and `DBSIZE`. Redis Cluster also requires `CLUSTER INFO`.

### Clustered Dev/Test

A hostname list establishes service placement. It cannot establish a Redis primary/replica relationship, Kafka voting membership, or acceptable write interruption. Set `patch_topology: cluster` for a real Redis Cluster or multi-voter KRaft deployment. Supply the site's reviewed Ansible tasks under `maintenance/<role>/` beside the private inventory. Readiness runs the peer precheck. Apply requires all four files before maintenance. These are site integration points; validation in this repository exercises the single-node branches.

| Phase file | Redis Cluster | Kafka KRaft |
| --- | --- | --- |
| `precheck.yml` | Query the actual primary and replicas. Check slot coverage, offsets, links, persistence and minimum replicas for writes. Select replicas first. | Verify broker membership, voter majority, replica availability and the impact of single-replica or at-minimum-ISR topics. |
| `prepare.yml` | For an approved primary change, perform planned failover on the synchronized replica. Verify the exact role exchange and accepted write impact before stopping the target. | Confirm other brokers can serve and that controller majority survives this specific stop. |
| `peers_offline.yml` | Check the surviving primary and write availability from a peer while the target is down. | From a surviving endpoint, verify controller election and the expected in-service replicas. |
| `returned.yml` | Verify the expected role and upstream, synchronization, minimum healthy replicas, all slots and stable peer membership. | Verify the specific broker rejoined, replicas caught up and the expected quorum and ISR recovered. |

The two-VM lab does not authorize a client change. A separate client-side readiness run must establish the real access path, topology and approved contents. Independent service groups can be selected with `--limit`; the first failure stops the selected window.

## Evidence and contributions

The playbook prints its private `.run/window-…` directory and saves the selected hosts, per-host outcomes, and RPM inventories there. A selected host with no outcome file is unverified. An interruption can leave `verified - hold release unconfirmed` as the last report. If Ansible handles a release error, it records the failed step and the holds it could observe. Inspect the target and, for Kubernetes, the coordinating proxy before retrying. Keep the evidence on storage available to the Engineer independently of the guests.

`before_health` contains the pre-patch baseline. `last_health` stays `null` until both post-maintenance platform checks pass. On a held patch, `outcome` identifies the failed step. After a reboot, Ansible reads `boot_id_after` as soon as it reconnects.

For a consolidated `summary.json`, Ansible log, checksums and a checkout-wide lock across launcher invocations, use the optional [shell launcher](scripts/run-patch) with jq installed. It accepts the same inventory, limit and extra variables, plus `--recover` for recovery. An interrupted launcher can leave `.run/os-window.lock.d`. Reconcile that run before removing its lock.

The [shared task sequence](playbooks/tasks/patch-window.yml) defines the maintenance order for all patch entry points and the launcher. Platform checks live under [Redis](playbooks/tasks/redis/), [Kafka](playbooks/tasks/kafka/) and [Kubernetes](playbooks/tasks/kubernetes/). Kubernetes control-plane isolation and rejoin use the [HAProxy backend tasks](playbooks/tasks/kubernetes/haproxy.yml) on both proxies.

To contribute, start with [CONTRIBUTING.md](CONTRIBUTING.md) for local checks, lab scenarios, and pull requests. Coding agents can find the relevant playbooks and project conventions in [AGENTS.md](AGENTS.md).
