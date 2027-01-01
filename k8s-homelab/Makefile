.PHONY: all lint syntax inventory deps check-deps preprod-up preprod-up-bare preprod-destroy preprod-recreate preprod-status preprod-provision preprod-sync-kubeconfig prod-sync-kubeconfig preprod-deploy prod-deploy preprod-caddy preprod-cert-manager prod-cert-manager preprod-cni preprod-ceph prod-ceph preprod-ceph-status preprod-iscsi preprod-fc preprod-fc-status preprod-nfs prod-nfs preprod-ha-nfs preprod-nfs-csi prod-nfs-csi preprod-upgrade preprod-reset cka-generate preprod-cka preprod-cka-lab preprod-cks-lab preprod-cks-hubble-ui preprod-cks-addons preprod-llm-routing preprod-ha-llm-routing preprod-multus-llm-routing preprod-llm-routing-test preprod-llm-routing-destroy preprod-ha-up preprod-ha-destroy preprod-ha-recreate preprod-ha-deploy preprod-ha-sync-kubeconfig preprod-ha-cka preprod-ha-cka-lab preprod-switch-ha preprod-switch-standard preprod-multus-up preprod-multus-destroy preprod-multus-recreate preprod-multus-status preprod-multus-deploy preprod-multus-cni preprod-multus-sync-kubeconfig preprod-switch-multus preprod-stage-bare preprod-stage-prebootstrap preprod-stage-cp-only preprod-stage-ready cka-snapshot-save cka-snapshot-restore preprod-snapshot-run preprod-snapshot-revert cncf-lab-sync help

ERRANT_BIN ?= $(shell command -v errant 2>/dev/null || echo /home/xeno/git/gitea/errant/dist/errant)

all: help

help:
	@echo "k8s-homelab Makefile"
	@echo "===================="
	@echo ""
	@echo "Preliminaries:"
	@echo "  make deps                        - Install Ansible collection dependencies from requirements.yml"
	@echo "  make check-deps                  - Verify installed Ansible collection dependencies"
	@echo "  make lint                        - Run yamllint, syntax check, inventory parse, and ansible-lint"
	@echo "  make syntax                      - Run ansible-playbook --syntax-check on all playbooks"
	@echo "  make inventory                   - Show inventory host graph"
	@echo ""
	@echo "Preprod - Cluster Lifecycle & Deployment (Errant):"
	@echo "  make preprod-up                  - Boot libvirt preprod VMs and provision NFS server"
	@echo "  make preprod-up-bare             - Boot preprod VMs without running Errant steps or NFS"
	@echo "  make preprod-status              - Check status of preprod VMs"
	@echo "  make preprod-provision           - Run VM provisioners on running preprod VMs"
	@echo "  make preprod-destroy             - Destroy libvirt preprod VMs"
	@echo "  make preprod-recreate            - Clean rebuild: destroy and boot fresh preprod VMs"
	@echo "  make preprod-sync-kubeconfig     - Sync preprod credentials (context: k8s-homelab-preprod)"
	@echo "  make preprod-deploy              - Run full Ansible playbook deployment on preprod"
	@echo "  make preprod-upgrade             - Run rolling upgrade on preprod"
	@echo "  make preprod-reset               - Teardown/reset cluster on preprod"
	@echo "  make preprod-snapshot-run TARGET=<t> [STEP=<s>] - Run target and save Errant snapshot"
	@echo "  make preprod-snapshot-revert STEP=<s>           - Revert Errant VMs to step or user:<name>"
	@echo ""
	@echo "Preprod - Individual Roles:"
	@echo "  make preprod-cni                 - Install/verify Cilium CNI on preprod"
	@echo "  make preprod-cert-manager        - Deploy/configure cert-manager and self-signed TLS on preprod"
	@echo "  make preprod-caddy               - Deploy/configure Caddy ingress reverse proxy on preprod"
	@echo "  make preprod-nfs                 - Deploy/configure NFS storage server on preprod"
	@echo "  make preprod-nfs-csi             - Deploy/configure NFS CSI dynamic storage driver on preprod"
	@echo "  make preprod-ceph                - Deploy/configure Rook-Ceph block storage on preprod"
	@echo "  make preprod-ceph-status         - Inspect Rook-Ceph operator, cluster, and Ceph status"
	@echo "  make preprod-iscsi               - Deploy/configure standalone iSCSI storage target on preprod"
	@echo "  make preprod-fc                  - Deploy/configure Fibre Channel SAN storage emulator on preprod"
	@echo "  make preprod-fc-status           - Inspect Fibre Channel SAN status, WWPNs, and LUN mappings"
	@echo ""
	@echo "Preprod HA - Cluster Lifecycle & Deployment:"
	@echo "  make preprod-ha-up               - Boot up Errant libvirt preprod HA VMs (3 CPs + 1 Worker)"
	@echo "  make preprod-ha-deploy           - Run full Ansible playbook deployment on HA preprod"
	@echo "  make preprod-ha-destroy          - Destroy Errant libvirt preprod HA VMs"
	@echo "  make preprod-ha-recreate         - Clean rebuild: destroy and boot fresh HA Errant VMs"
	@echo "  make preprod-ha-sync-kubeconfig  - Sync HA preprod credentials (VIP: 192.168.56.9:8443)"
	@echo "  make preprod-switch-ha           - Switch active topology to HA profile cleanly"
	@echo "  make preprod-switch-standard     - Switch active topology to Standard profile cleanly"
	@echo ""
	@echo "Preprod Multus - Dual-Network Topology (Errant):"
	@echo "  make preprod-multus-up           - Boot Errant multus topology VMs (1 CP + 1 Worker + 1 Service Host)"
	@echo "  make preprod-multus-deploy       - Deploy full cluster with Cilium + Multus + service-host"
	@echo "  make preprod-multus-cni          - Deploy/reconcile Multus DaemonSet and service-host only"
	@echo "  make preprod-multus-status       - Check status of multus topology VMs"
	@echo "  make preprod-multus-destroy      - Destroy Errant multus topology VMs"
	@echo "  make preprod-multus-recreate     - Clean rebuild of multus topology VMs"
	@echo "  make preprod-multus-sync-kubeconfig - Sync multus credentials (context: k8s-homelab-preprod-multus)"
	@echo "  make preprod-switch-multus       - Switch active topology to Multus profile cleanly"
	@echo ""
	@echo "Preprod HA - Individual Roles & Lab:"
	@echo "  make preprod-ha-nfs              - Deploy/configure NFS storage server on preprod HA"
	@echo "  make preprod-ha-cka-lab          - Deploy CKA lab scenarios on HA preprod (alias: preprod-ha-cka)"
	@echo ""
	@echo "CKA / CKS Training Lab:"
	@echo "  make cka-generate                - Generate CKA lab docs and manifests locally in repo (offline)"
	@echo "  make cncf-lab-sync               - Sync standalone os76-cncf-lab into control plane ~/cncf-lab"
	@echo "  make preprod-cka-lab             - Deploy CKA training lab scenarios on preprod (alias: preprod-cka)"
	@echo "  make preprod-cks-lab             - Deploy CKS training lab scenarios on preprod"
	@echo "  make preprod-cks-hubble-ui       - Enable Cilium Hubble Relay & UI in CKS lab on demand (opt-in)"
	@echo "  make preprod-cks-addons          - Enable CKS lab addons (Cilium Hubble UI) on demand"
	@echo "  make preprod-llm-routing         - Deploy CKNE LLM-aware routing lab (Envoy Gateway + GAIE + llm-d)"
	@echo "  make preprod-ha-llm-routing      - Deploy CKNE LLM-aware routing lab on HA preprod"
	@echo "  make preprod-multus-llm-routing  - Deploy CKNE LLM-aware routing lab on Multus preprod"
	@echo "  make preprod-llm-routing-test    - Run automated CKNE LLM-aware routing verification checks"
	@echo "  make preprod-llm-routing-destroy - Remove CKNE LLM-aware routing lab namespace"
	@echo "  make preprod-stage-bare          - Provision Stage 0: OS tuning & prerequisites only (bare nodes)"
	@echo "  make preprod-stage-prebootstrap  - Provision Stage 1: containerd & k8s packages (uninitialized)"
	@echo "  make preprod-stage-cp-only       - Provision Stage 2: Control plane initialized, workers unjoined"
	@echo "  make preprod-stage-ready         - Provision Stage 3: Full multi-node cluster ready"
	@echo "  make cka-snapshot-save           - Save snapshot of current VM state (name: cka-baseline)"
	@echo "  make cka-snapshot-restore        - Restore VMs from snapshot (name: cka-baseline)"
	@echo ""
	@echo "Prod - Cluster Deployment:"
	@echo "  make prod-sync-kubeconfig        - Sync prod credentials (context: k8s-homelab)"
	@echo "  make prod-deploy                 - Run full Ansible playbook deployment on prod"
	@echo ""
	@echo "Prod - Individual Roles:"
	@echo "  make prod-cert-manager           - Deploy/configure cert-manager and Let's Encrypt TLS on prod"
	@echo "  make prod-nfs                    - Deploy/configure NFS storage server on prod"
	@echo "  make prod-nfs-csi                - Deploy/configure NFS CSI dynamic storage driver on prod"
	@echo "  make prod-ceph                   - Deploy/configure Rook-Ceph block storage on prod"

deps:
	ansible-galaxy collection install -r requirements.yml

check-deps:
	@echo "Checking required collections from requirements.yml..."
	@awk '/name:/ {print $$3}' requirements.yml | while read -r col; do \
		ansible-galaxy collection list "$$col" >/dev/null 2>&1 || { echo "❌ Missing collection: $$col. Run 'make deps' to install."; exit 1; }; \
		echo "✔ $$col is installed."; \
	done
	@echo "All required dependencies are satisfied."

lint:
	./scripts/lint.sh

syntax:
	@for pb in playbooks/*.yml; do \
		echo "Checking $$pb"; \
		ansible-playbook -i inventory/preprod/hosts.ini $$pb --syntax-check; \
	done

inventory:
	ansible-inventory -i inventory/preprod/hosts.ini --graph

preprod-up:
	@echo "standard" > .topology
	$(ERRANT_BIN) up --no-steps
	./scripts/run-playbook.sh -e preprod -p inter_node_ssh.yml
	./scripts/run-playbook.sh -e preprod -p nfs.yml
	@./scripts/sync-kubeconfig.sh --best-effort || true

preprod-up-bare:
	@echo "standard" > .topology
	$(ERRANT_BIN) up --no-steps

preprod-destroy:
	$(ERRANT_BIN) destroy -f
	@rm -f admin.conf kubeconfig.preprod .topology

preprod-status:
	$(ERRANT_BIN) status

preprod-recreate: preprod-destroy preprod-up

preprod-provision:
	$(ERRANT_BIN) provision

preprod-sync-kubeconfig:
	@./scripts/sync-kubeconfig.sh -e preprod

prod-sync-kubeconfig:
	@./scripts/sync-kubeconfig.sh -e prod

preprod-deploy:
	./scripts/run-playbook.sh -e preprod -p site.yml

prod-deploy:
	./scripts/run-playbook.sh -e prod -p site.yml

preprod-caddy:
	./scripts/run-playbook.sh -e preprod -p caddy.yml

preprod-cert-manager:
	./scripts/run-playbook.sh -e preprod -p cert_manager.yml

prod-cert-manager:
	./scripts/run-playbook.sh -e prod -p cert_manager.yml

preprod-cni:
	./scripts/run-playbook.sh -e preprod -p cni.yml

preprod-ceph:
	./scripts/run-playbook.sh -e preprod -p ceph.yml

prod-ceph:
	./scripts/run-playbook.sh -e prod -p ceph.yml

preprod-ceph-status:
	@./scripts/check-ceph-status.sh

preprod-iscsi:
	./scripts/run-playbook.sh -e preprod -p iscsi.yml

preprod-fc:
	./scripts/run-playbook.sh -e preprod -p fc.yml

preprod-fc-status:
	@echo "Checking Fibre Channel SAN status on preprod nodes..."
	./scripts/run-playbook.sh -e preprod -p fc.yml

preprod-nfs:
	./scripts/run-playbook.sh -e preprod -p nfs.yml

prod-nfs:
	./scripts/run-playbook.sh -e prod -p nfs.yml

preprod-ha-nfs:
	./scripts/run-playbook.sh -e preprod-ha -p nfs.yml

preprod-nfs-csi:
	./scripts/run-playbook.sh -e preprod -p nfs_csi.yml

prod-nfs-csi:
	./scripts/run-playbook.sh -e prod -p nfs_csi.yml

preprod-upgrade:
	./scripts/run-playbook.sh -e preprod -p upgrade.yml

preprod-reset:
	./scripts/run-playbook.sh -e preprod -p reset.yml

cka-generate:
	ansible-playbook -i "localhost," -c local playbooks/cka_lab_generate.yml

preprod-cka: preprod-cka-lab
preprod-cka-lab:
	./scripts/run-playbook.sh -e preprod -p cka_lab.yml

preprod-stage-bare:
	./scripts/run-playbook.sh -e preprod -p cka_stage_bare.yml

preprod-stage-prebootstrap:
	./scripts/run-playbook.sh -e preprod -p cka_stage_prebootstrap.yml

preprod-stage-cp-only:
	./scripts/run-playbook.sh -e preprod -p cka_stage_cp_only.yml

preprod-stage-ready:
	./scripts/run-playbook.sh -e preprod -p cka_stage_ready.yml

cka-snapshot-save:
	@echo "Saving Errant snapshot 'user:cka-baseline'..."
	$(ERRANT_BIN) steps save cka-baseline --force -m "CKA baseline snapshot"
	@echo "✔ Snapshot 'user:cka-baseline' saved successfully."

cka-snapshot-restore:
	@echo "Restoring preprod VMs from Errant snapshot 'user:cka-baseline'..."
	$(ERRANT_BIN) steps revert user:cka-baseline
	@./scripts/sync-kubeconfig.sh --best-effort || true
	@echo "✔ Restored to snapshot 'user:cka-baseline'."

preprod-snapshot-run:
	@if [ -z "$(TARGET)" ]; then echo "Usage: make preprod-snapshot-run TARGET=<make-target> [STEP=<name>]"; exit 1; fi
	$(MAKE) $(TARGET)
	$(ERRANT_BIN) steps save "$(or $(STEP),$(TARGET))" --force -m "Makefile target: $(TARGET)"

preprod-snapshot-revert:
	@if [ -z "$(STEP)" ]; then echo "Usage: make preprod-snapshot-revert STEP=<step-or-user:name>"; exit 1; fi
	$(ERRANT_BIN) steps revert "$(STEP)"
	@./scripts/sync-kubeconfig.sh --best-effort || true

cncf-lab-sync:
	@echo "Synchronizing standalone os76-cncf-lab repository to control plane ~/cncf-lab..."
	@CP_IP=$$(awk '/\[control_plane\]/{getline; print $$2}' inventory/preprod/hosts.ini 2>/dev/null | cut -d= -f2); \
	CP_IP=$${CP_IP:-192.168.56.10}; \
	if [ -f ".errant/ssh_config" ]; then \
		SSH_CMD="ssh -F .errant/ssh_config"; \
		REMOTE_TARGET="kube-control-plane"; \
	else \
		SSH_CMD="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"; \
		REMOTE_TARGET="errant@$$CP_IP"; \
	fi; \
	rsync -avz --delete \
		-e "$$SSH_CMD" \
		--exclude '.git' \
		--exclude 'cncflab.env' \
		/home/xeno/git/gitea/os76-cncf-lab/ \
		$$REMOTE_TARGET:/home/errant/cncf-lab/ && \
	$$SSH_CMD $$REMOTE_TARGET \
		"chmod +x /home/errant/cncf-lab/cncflab /home/errant/cncf-lab/scripts/*.sh 2>/dev/null || true"
	@echo "✔ Standalone CNCF lab synced to kube-control-plane:~/cncf-lab"

preprod-cks-lab:
	./scripts/run-playbook.sh -e preprod -p cks_lab.yml

preprod-cks-hubble-ui:
	./scripts/run-playbook.sh -e preprod -p cks_lab.yml -t hubble_ui --extra-vars "cks_lab_hubble_ui_enabled=true"

preprod-cks-addons:
	./scripts/run-playbook.sh -e preprod -p cks_lab.yml -t cks_addons --extra-vars "cks_lab_hubble_ui_enabled=true"

preprod-llm-routing:
	./scripts/run-playbook.sh -e preprod -p llm_routing.yml

preprod-ha-llm-routing:
	./scripts/run-playbook.sh -e preprod-ha -p llm_routing.yml

preprod-multus-llm-routing:
	./scripts/run-playbook.sh -e preprod-multus -p llm_routing.yml

preprod-llm-routing-test:
	./scripts/test-llm-routing.sh

preprod-llm-routing-destroy:
	kubectl delete namespace llm-routing-lab --ignore-not-found=true

preprod-ha-up:
	@echo "ha" > .topology
	$(ERRANT_BIN) up --topology=ha --no-steps
	./scripts/run-playbook.sh -e preprod-ha -p inter_node_ssh.yml
	./scripts/run-playbook.sh -e preprod-ha -p ha_control_plane.yml
	@./scripts/sync-kubeconfig.sh -e preprod-ha --best-effort || true

preprod-ha-destroy:
	$(ERRANT_BIN) destroy --topology=ha -f
	@rm -f admin.conf kubeconfig.preprod-ha .topology

preprod-ha-recreate: preprod-ha-destroy preprod-ha-up

preprod-ha-deploy:
	./scripts/run-playbook.sh -e preprod-ha -p site.yml

preprod-ha-sync-kubeconfig:
	@./scripts/sync-kubeconfig.sh -e preprod-ha

preprod-ha-cka: preprod-ha-cka-lab
preprod-ha-cka-lab:
	./scripts/run-playbook.sh -e preprod-ha -p cka_lab.yml

preprod-switch-ha: preprod-destroy preprod-ha-up

preprod-switch-standard: preprod-ha-destroy preprod-up

preprod-multus-up:
	@echo "multus" > .topology
	$(ERRANT_BIN) up --topology=multus --no-steps
	./scripts/run-playbook.sh -e preprod-multus -p inter_node_ssh.yml
	@./scripts/sync-kubeconfig.sh -e preprod-multus --best-effort || true

preprod-multus-destroy:
	$(ERRANT_BIN) destroy --topology=multus -f
	@rm -f admin.conf kubeconfig.preprod-multus .topology

preprod-multus-recreate:
	$(MAKE) preprod-multus-destroy
	$(MAKE) preprod-multus-up

preprod-multus-status:
	$(ERRANT_BIN) status --topology=multus

preprod-multus-deploy:
	./scripts/run-playbook.sh -e preprod-multus -p site.yml

preprod-multus-cni:
	./scripts/run-playbook.sh -e preprod-multus -p multus.yml

preprod-multus-sync-kubeconfig:
	@./scripts/sync-kubeconfig.sh -e preprod-multus

preprod-switch-multus:
	$(MAKE) preprod-destroy
	$(MAKE) preprod-multus-up
