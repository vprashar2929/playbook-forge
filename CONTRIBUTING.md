# Contributing to playbook-forge

Start from the latest `main` and keep each pull request focused on one change an Engineer can verify. For a bug, share the shortest command or lab scenario that reproduces it and what you expected to happen. Improvements to the playbooks, lab, tests, and runbook are welcome.

When proposing support for a platform, describe the manual maintenance step, the observation that makes it safe to continue, and what the Engineer does if it fails. Distinguish what you verified in the lab from what needs site confirmation. For example, the kubeadm lab can demonstrate how the play handles a blocked eviction. Draining a Dev/Test worker also depends on that cluster's disruption budgets and spare capacity.

## Run the local checks

Make sure `make`, `python3.12`, and `jq` are on your `PATH`. Run the checks from the repository root before opening a pull request.

```sh
make check
```

This installs the pinned development tools outside the checkout, runs the [Ansible Lint production profile](https://docs.ansible.com/projects/lint/profiles/#production), and exercises host selection, evidence, and hold handling on the controller. CI runs the same target. Lima is only needed for the VM scenarios below.

## Ansible and Makefile conventions

### Ansible

- Give plays, blocks, and tasks names that tell the Engineer what is happening. Keep host selection visible in each entry play and the order of maintenance steps readable in the [shared patch sequence](playbooks/tasks/patch-window.yml). Extract a task file when it has a clear responsibility, such as checking Redis health. Keep environment-specific values in inventory and use descriptive `snake_case` variables. [Ansible playbook and inventory guidance](https://docs.ansible.com/projects/ansible/latest/tips_tricks/ansible_tips_tricks.html)
- Prefer a fully qualified module that expresses the desired state, such as `ansible.builtin.dnf`. When a platform CLI provides the check you need, use `ansible.builtin.command` with `argv` for variable arguments. Use `shell` only when the task needs shell features.
- Make repeat runs idempotent. Mark read-only probes with `changed_when: false`. For a mutating command, check whether work is needed and report a change only when it occurs. Handle expected nonzero exit codes explicitly and let unexpected failures stop the rollout. [Ansible error and change handling](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_error_handling.html)
- Use a notified handler for a configuration-driven service restart. Keep an ordered patch reboot and its subsequent health checks visible in the maintenance workflow. [Ansible handlers](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_handlers.html)

### Makefile

- Keep recipes short. Targets such as `ready` and `patch` should call the same playbook an Engineer runs directly. Put host selection checks, patch decisions, and recovery logic in Ansible.
- Declare action targets in `.PHONY`. For a generated file or installation stamp, list the files it depends on and create it only after its recipe succeeds. [GNU Make guidance on phony targets](https://www.gnu.org/software/make/manual/html_node/Phony-Targets.html)
- Use tab-indented recipes and shell syntax that works with `/bin/sh` on the Mac and in CI. Propagate failures from each step, including commands inside loops. A failed playbook must cause its Make target to fail. [GNU Make recipe semantics](https://www.gnu.org/software/make/manual/html_node/Recipes.html)

## Verify the behavior you changed

| Change | What to check |
| --- | --- |
| Documentation | Check the referenced paths and follow any setup or operator steps you changed. |
| Host selection | Preview the affected inventory and limit, for example `ansible-playbook -i inventories/lab/hosts.yml playbooks/patch.yml --limit redis --list-hosts`. Expect only `lima-forge-redis`. For changes to how a run records its targets, check the resulting `targets.json` through both the direct CLI and the reporting wrapper, as in [the selection tests](tests/selection.sh). |
| Architecture diagram | Compare the changed steps with the playbooks. Follow the [diagram update instructions](README.md#patch-architecture), then open the README preview and check that the labels and arrows are readable. |
| Makefile target | Preview the changed recipe, then run the target. For example, use `make -n ready` followed by `make ready` against the disposable lab. |
| Provisioning | Run `make lab` on a fresh lab, then run it again. Redis should answer `PING` on its VM and Kafka should list the `forge-pilot` topic on its own VM. |
| Patching | Run `make ready`, then `make patch` twice. Check the running kernel and service on each guest. The second apply should report both hosts already current and healthy. |
| Kubernetes lab setup | On one disposable worker, add a comment to `/etc/containerd/config.toml` and record `systemctl show containerd -p MainPID`. Run `make kube-lab` and verify that the configuration is restored and the PID changes. Run it again and verify that the PID stays the same and all guests report zero changes. |
| Kubernetes patching | Start the [Kubernetes VM lab](docs/kubernetes-pilot.md). Run readiness, apply and repeat apply on one worker and one control-plane follower. Verify a blocked eviction leaves the node held and prevents the next window. For worker recovery changes, [rehearse an unavailable kubelet on the target kernel](docs/kubernetes-pilot.md#rehearse-worker-recovery-on-a-disposable-vm). |
| Failure reporting or recovery | On a fresh lab, run `make rollback-drill` **before the first successful patch**. Compare the failed Redis report with the recovery report and check that Kafka kept its original boot ID. |

The [lab runbook](README.md#run-the-lab) covers Mac setup and the direct Ansible commands. The [recovery procedure](README.md#rehearse-recovery) explains when to archive the hold and retry.

## Open a pull request

Review the full branch diff against `main` and give the PR a title that describes the change. Use the [PR template](.github/pull_request_template.md) to explain the problem, the fix, and how you verified it. For a recovery fix, useful evidence is that Redis booted the previous kernel and answered `PONG` while Kafka kept its original boot ID.

Keep client inventories, credentials, real advisory manifests, and raw `.run/` records private. Use synthetic values or a short, sanitized observation in the PR.
