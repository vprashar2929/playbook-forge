# Contributing to playbook-forge

Start from the latest `main` and keep each pull request focused on one change an Engineer can verify. For a bug, share the shortest command or lab scenario that reproduces it and what you expected to happen. Improvements to the playbooks, lab, tests, and runbook are welcome.

## Run the local checks

Install Make, Python 3.12, and `jq` if needed. Run the checks from the repository root before opening a pull request.

```sh
make check
```

This installs the pinned development tools outside the checkout, runs the [Ansible Lint production profile](https://docs.ansible.com/projects/lint/profiles/#production), and exercises host selection, evidence, and hold handling on the controller. CI runs the same target. Lima is only needed for the VM scenarios below.

## Verify the behavior you changed

| Change | What to check |
| --- | --- |
| Documentation | Check the referenced paths and follow any setup or operator steps you changed. |
| Provisioning | Run `make lab` on a fresh lab, then run it again. Redis should answer `PING` on its VM and Kafka should list the `forge-pilot` topic on its own VM. |
| Patching | Run `make ready`, then `make patch` twice. Check the running kernel and service on each guest. The second apply should report both hosts already current and healthy. |
| Failure reporting or recovery | On a fresh lab, run `make rollback-drill` **before the first successful patch**. Compare the failed Redis report with the recovery report and check that Kafka kept its original boot ID. |

The [lab runbook](README.md#run-the-lab) covers Mac setup and the direct Ansible commands. The [recovery procedure](README.md#rehearse-recovery) explains when to archive the hold and retry.

## Open a pull request

Describe the problem, the change, the commands you ran, and what you observed. Name any relevant scenario you couldn't run. For a recovery fix, useful evidence is that Redis booted the previous kernel and answered `PONG` while Kafka kept its original boot ID.

Keep client inventories, credentials, real advisory manifests, and raw `.run/` records private. Use synthetic values or a short, sanitized observation in the PR.
