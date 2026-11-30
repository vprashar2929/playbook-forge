# Working on playbook-forge

An Engineer runs `ansible-playbook` from the Mac to patch Enterprise Linux 9 hosts. The service lab has dedicated Redis and Kafka guests. The [Kubernetes lab](docs/kubernetes-pilot.md) uses dedicated control-plane, worker and HAProxy guests. Keep the same patch play usable with a private Dev/Test inventory.

## From a change to a pull request

1. Read [CONTRIBUTING.md](CONTRIBUTING.md) and check the current branch and working tree. For new work, branch from current `main`. For an existing change, continue on its branch and preserve other contributors' edits.
2. Identify what the Engineer should observe. For a bug, reproduce the failure where practical and add a regression check if the existing tests miss it. Update the [runbook](README.md) when the commands or expected results change.
3. Run `make check` and choose the [verification scenario](CONTRIBUTING.md#verify-the-behavior-you-changed) for the change. Record the command, the observed result, and anything relevant you couldn't verify.
4. Review `git status --short` and `git diff --cached` before committing. Before pushing, review the full branch diff against its base, usually `git diff origin/main...HEAD`.
5. When asked to publish, push the branch and open or update the PR for this change. Use the [PR template](.github/pull_request_template.md) even when submitting from a CLI. Share the PR link and the CI status for the pushed commit.

## Find the right place to edit

| If you're changing | Start here |
| --- | --- |
| Architecture diagram | Update the [README overview and editable drawing](README.md#patch-architecture) when the workflow they show changes. |
| VM creation, service setup, or synthetic inventory | [Lima template](lab/lima.yaml), [setup play](lab/setup.yml), [lab inventory](inventories/lab/) |
| Patch order, RPM verification, or service health | [Shared patch sequence](playbooks/tasks/patch-window.yml) and [platform entry points](README.md#select-a-platform) |
| Held hosts, kernel recovery, or reporting | [Recovery play](playbooks/recover.yml), [evidence task](playbooks/tasks/evidence.yml), [controller regression tests](tests/window.yml) |
| Local commands or the optional reporting wrapper | [Makefile](Makefile), [shell launcher](scripts/run-patch), [selection tests](tests/selection.sh) |

## Preserve the patch workflow

Apply the [Ansible and Makefile conventions](CONTRIBUTING.md#ansible-and-makefile-conventions) whenever you change a play, task, or Make target. Keep patch decisions in Ansible YAML and custom Python files out of the pilot.

- Keep direct CLI use working. The default run checks readiness and stages signed RPMs. Installing them requires `patch_apply=true`. Keep Lima-specific setup and connection details in the lab files.
- Process one host at a time. A failed check stops the selected rollout. Preserve the hold for the Engineer when maintenance fails. On success, save verified evidence on the controller before releasing the hold.
- Verify platform health through Redis replication and persistence or Kafka quorum and partition checks. Keep baseline observations separate from post-maintenance results. A retained-kernel recovery verifies the previous kernel and service health. Package and data restoration follow separate procedures.

## Use the disposable lab

Use the lab inventory for guest tests. Worktrees on the same Mac share Lima's default `forge-redis` and `forge-kafka` instances. If you need a fresh baseline alongside an existing lab, set `LIMA_HOME` to a separate short directory before `make lab` and keep it set through `make stop`.
