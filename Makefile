PYTHON ?= python3.12
VENV ?= $(HOME)/.local/share/playbook-forge/venv
export PATH := $(PATH):$(VENV)/bin
PLAY := ansible-playbook
LAB := -i inventories/lab/hosts.yml
INSTANCES := forge-redis forge-kafka

.PHONY: tools check lab ready patch rollback-drill stop
tools: $(VENV)/.installed

$(VENV)/.installed: requirements.txt
	$(PYTHON) -m venv $(VENV)
	$(VENV)/bin/python -m pip install -r requirements.txt
	touch $@

$(VENV)/.dev-installed: $(VENV)/.installed requirements-dev.txt
	$(VENV)/bin/python -m pip install -r requirements-dev.txt
	touch $@

check: $(VENV)/.dev-installed
	PATH="$(abspath $(VENV))/bin:$$PATH" $(VENV)/bin/ansible-lint --offline --profile production
	$(VENV)/bin/ansible-playbook -i localhost, tests/window.yml
	PATH="$(VENV)/bin:$$PATH" sh tests/selection.sh
	sh tests/lab-targets.sh

ifeq ($(shell command -v ansible-playbook),)
lab ready patch rollback-drill: tools
endif

lab:
	@set -e; instances=$$(limactl list --format '{{.Name}}'); \
	for vm in $(INSTANCES); do \
		if printf '%s\n' "$$instances" | grep -Fxq "$$vm"; then limactl start -y "$$vm"; \
		else limactl start -y --name="$$vm" ./lab/lima.yaml; fi; \
	done
	$(PLAY) $(LAB) lab/setup.yml

ready:
	$(PLAY) $(LAB) playbooks/patch.yml

patch:
	$(PLAY) $(LAB) playbooks/patch.yml -e patch_apply=true

rollback-drill:
	$(PLAY) $(LAB) lab/rollback-drill.yml

stop:
	@set -e; for vm in $(INSTANCES); do limactl stop "$$vm"; done

KUBE_VMS := forge-cp1 forge-cp2 forge-cp3 forge-w1 forge-w2 forge-lb1 forge-lb2
KUBE_LAB := -i inventories/kube-lab/hosts.yml

.PHONY: kube-lab kube-stop
ifeq ($(shell command -v ansible-playbook),)
kube-lab: tools
endif

kube-lab:
	@set -e; instances=$$(limactl list --format '{{.Name}}'); \
	for vm in $(KUBE_VMS); do \
		if printf '%s\n' "$$instances" | grep -Fxq "$$vm"; then limactl start -y "$$vm"; \
		else case "$$vm" in forge-cp*) memory=2.25;; forge-w*) memory=1.5;; forge-lb*) memory=1;; esac; \
			limactl start -y --name="$$vm" --network=lima:user-v2 --memory="$$memory" ./lab/lima.yaml; fi; \
	done
	$(PLAY) $(KUBE_LAB) lab/kubernetes/setup.yml

kube-stop:
	@set -e; for vm in $(KUBE_VMS); do limactl stop "$$vm"; done
