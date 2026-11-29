# Working on playbook-forge

An Engineer runs `ansible-playbook` from the Mac to patch Enterprise Linux 9 hosts. The pilot has two dedicated Rocky Linux guests, one for Redis and one for Kafka. Keep the same patch play usable with a private Dev/Test inventory.

## Find the right place to edit

| If you're changing | Start here |
| --- | --- |
| VM creation, service setup, or synthetic inventory | [Lima template](lab/lima.yaml), [setup play](lab/setup.yml), [lab inventory](inventories/lab/) |
| Patch order, RPM verification, or service health | [Patch play](playbooks/patch.yml) and the [tasks it calls](playbooks/tasks/) |
| Held hosts, kernel recovery, or reporting | [Recovery play](playbooks/recover.yml), [evidence task](playbooks/tasks/evidence.yml), [controller regression tests](tests/window.yml) |
| Local commands or the optional reporting wrapper | [Makefile](Makefile), [shell launcher](scripts/run-patch), [selection tests](tests/selection.sh) |

## Preserve the patch workflow

- Keep patch decisions in Ansible YAML. Use named tasks, `snake_case` variables, and fully qualified modules such as `ansible.builtin.dnf`. For a read-only command, use `changed_when: false` and handle its documented return codes. Keep custom Python files out of the pilot.
- Keep direct CLI use working. The default run checks readiness and stages signed RPMs. Installing them requires `patch_apply=true`. Keep Lima-specific setup and connection details in the lab files.
- Process one host at a time. A failed check stops the selected rollout. Preserve the hold for the Engineer when maintenance fails. On success, save verified evidence on the controller before releasing the hold.
- Verify platform health through Redis replication and persistence or Kafka quorum and partition checks. Keep baseline observations separate from post-maintenance results. A retained-kernel recovery verifies the previous kernel and service health. Package and data restoration follow separate procedures.

## Verify a change

Run `make check` from the repository root. Use the disposable lab inventory for guest tests and the [contributor guide](CONTRIBUTING.md#verify-the-behavior-you-changed) to choose the scenario. Use the [README](README.md) for operator-facing instructions and update it when an Engineer's commands or expected results change.

Worktrees on the same Mac share Lima's default `forge-redis` and `forge-kafka` instances. If you need a fresh baseline alongside an existing lab, set `LIMA_HOME` to a separate short directory before `make lab` and keep it set through `make stop`.
