# Kubernetes worker pilot on Google Distributed Cloud

Start with the Test workload cluster. The first run collects a read-only baseline through its Kubernetes API. Keep Kubernetes hosts outside the Redis/Kafka OS patch inventory. A worker's OS image and maintenance procedure depend on the Google Distributed Cloud (Anthos) edition and installed release.

## Identify who manages the worker

Confirm the edition, installed GDC version, and cluster role with the platform Engineer or the cluster's management record. A VM name or kubelet version alone cannot establish those facts. For a **user cluster enrolled in the GKE On-Prem API**, the Engineer can run the matching read-only command on an authorized workstation. Substitute the private resource values locally.

```sh
# Google Distributed Cloud for VMware
gcloud container vmware clusters describe CLUSTER --project=PROJECT --location=LOCATION \
  --format='table(name,onPremVersion,state)'

# Google Distributed Cloud for bare metal
gcloud container bare-metal clusters describe CLUSTER --project=PROJECT --location=LOCATION \
  --format='table(name,bareMetalVersion,state)'
```

For a disconnected or unenrolled installation, use the existing site admin configuration or ask the platform owner for those three facts. A missing resource or permission error leaves the edition unconfirmed.

## Record the baseline

Run from the repo root with Ansible and `kubectl` on the approved control machine. The selected identity needs read access to `/readyz`, nodes, Deployments and DaemonSets in `kube-system`, and PodDisruptionBudgets across namespaces. Set `KUBECONFIG_FILE` to the absolute path of a trusted kubeconfig and `TEST_CONTEXT` to its exact context.

```sh
ansible-playbook -i localhost, playbooks/kubernetes-baseline.yml \
  -e "pilot_kubeconfig=$KUBECONFIG_FILE" -e "pilot_context=$TEST_CONTEXT"
```

The play fails if the API readiness check or a resource query fails. A successful recap means the observations were collected. Review the node Ready conditions, cordons, taints, kernel versions, system workload availability, and budgets before selecting a worker. A budget with zero allowed disruptions matters when it selects pods on that worker. Record peer capacity and any local storage dependencies separately. Keep the output with the private change record.

## Rehearse locally on the Mac

With Docker and `kind` available, create a disposable cluster with one control plane and two workers. Run this in one shell. The temporary kubeconfig keeps the current Kubernetes context intact.

```sh
pilot_dir=$(mktemp -d)
pilot_name="forge-baseline-$(date +%s)"
kind create cluster --name "$pilot_name" --config lab/kind-baseline.yml \
  --kubeconfig "$pilot_dir/config" --wait 2m
ansible-playbook -i localhost, playbooks/kubernetes-baseline.yml \
  -e "pilot_kubeconfig=$pilot_dir/config" -e "pilot_context=kind-$pilot_name"
kind delete cluster --name "$pilot_name" --kubeconfig "$pilot_dir/config"
```

Expect three node rows and `changed=0`. This rehearses Kubernetes API observation. The disposable nodes share the container host kernel. A GDC node-image replacement or physical reboot needs a separate Test rehearsal.

## Choose the first maintenance window

- **For VMware**, identify the worker pool's node OS image and the supported pool or cluster upgrade path for the installed release. Rehearse that lifecycle on a disposable Test worker pool. [Google's node image guide](https://docs.cloud.google.com/kubernetes-engine/distributed-cloud/vmware/docs/concepts/node-image) · [VMware upgrade procedure](https://docs.cloud.google.com/kubernetes-engine/distributed-cloud/vmware/docs/how-to/upgrading)
- **For bare metal**, select one worker, confirm its supported host OS and patch source, and agree on the maintenance-mode procedure and drain deadline. Check spare capacity, storage, and the applicable disruption budgets before entering maintenance. Review what the installed release does when eviction reaches its deadline. [Google's bare-metal maintenance procedure](https://docs.cloud.google.com/kubernetes-engine/distributed-cloud/bare-metal/docs/how-to/maintenance-mode)

For either path, capture the baseline before and after the approved change. Verify the intended OS image or kernel, worker readiness and scheduling state, and recovery of the system workloads and affected replicas. If a check fails, pause before moving to another worker. Control-plane and etcd maintenance require their own quorum and recovery rehearsal.
