.PHONY: help build-vnc load-vnc push-vnc create-golden-dv install-desktop check-cloud-init finalize-golden delete-setup-vm setup-golden create-vms deploy-proxies status urls clean clean-golden clean-all

# Use bash for shell commands
SHELL := /bin/bash

# Configuration
REGISTRY ?= vnc-proxy
IMAGE_TAG ?= v1
NUM_STUDENTS ?= 3
GOLDEN_IMAGE := ubuntu-golden-rootdisk

# Colors for output
GREEN := \033[0;32m
YELLOW := \033[1;33m
NC := \033[0m # No Color
ECHO := echo -e

help: ## Show this help message
	@echo "KubeVirt Lab Environment - Makefile"
	@echo ""
	@echo "Usage: make [target]"
	@echo ""
	@echo "Available targets:"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  $(GREEN)%-20s$(NC) %s\n", $$1, $$2}'
	@echo ""
	@echo "Variables:"
	@echo "  REGISTRY       - Container registry (default: vnc-proxy)"
	@echo "  IMAGE_TAG      - Image tag (default: v1)"
	@echo "  NUM_STUDENTS   - Number of student VMs (default: 3)"
	@echo ""
	@echo "Examples:"
	@echo "  make build-vnc                    # Build VNC proxy image"
	@echo "  make create-vms NUM_STUDENTS=20   # Create 20 student VMs"
	@echo "  make deploy-proxies               # Deploy VNC proxies for all VMs"
	@echo "  make clean                        # Delete VMs and proxies"

build-vnc: ## Build VNC proxy container image
	@$(ECHO) "$(GREEN)Building VNC proxy image...$(NC)"
	docker build -t $(REGISTRY):$(IMAGE_TAG) .
	@$(ECHO) "$(GREEN)✓ Image built: $(REGISTRY):$(IMAGE_TAG)$(NC)"

load-vnc: build-vnc ## Load VNC proxy image into kind cluster (for testing)
	@$(ECHO) "$(GREEN)Loading image into kind cluster...$(NC)"
	kind load docker-image $(REGISTRY):$(IMAGE_TAG)
	@$(ECHO) "$(GREEN)✓ Image loaded into kind$(NC)"

push-vnc: build-vnc ## Push VNC proxy image to registry
	@$(ECHO) "$(GREEN)Pushing image to registry...$(NC)"
	docker push $(REGISTRY):$(IMAGE_TAG)
	@$(ECHO) "$(GREEN)✓ Image pushed$(NC)"

create-golden-dv: ## Create golden image DataVolume
	@$(ECHO) "$(GREEN)Creating golden image DataVolume...$(NC)"
	kubectl apply -f golden-image-dv.yaml
	@$(ECHO) "$(YELLOW)Monitoring DataVolume progress (Ctrl+C to stop watching, import continues)...$(NC)"
	@kubectl get dv $(GOLDEN_IMAGE) -w & \
	WATCH_PID=$$!; \
	kubectl wait --for=condition=Ready dv/$(GOLDEN_IMAGE) --timeout=10m; \
	kill $$WATCH_PID 2>/dev/null || true
	@$(ECHO) "$(GREEN)✓ Golden image DataVolume ready$(NC)"

install-desktop: ## Install desktop into golden image
	@$(ECHO) "$(GREEN)Creating setup VM to install desktop...$(NC)"
	kubectl apply -f vm.yaml
	@$(ECHO) "$(YELLOW)Waiting for VM to start...$(NC)"
	kubectl wait --for=condition=Ready vmi/ubuntu --timeout=5m
	@$(ECHO) "$(YELLOW)Desktop installation in progress (5-10 minutes)...$(NC)"
	@echo ""
	@$(ECHO) "$(YELLOW)Run 'make check-cloud-init' to check installation status$(NC)"
	@$(ECHO) "$(YELLOW)Run 'make finalize-golden' when installation is complete$(NC)"

check-cloud-init: ## Check cloud-init status in setup VM
	@$(ECHO) "$(GREEN)Checking cloud-init status...$(NC)"
	@echo "Connecting to VM console (login: student/ubuntu)"
	@echo "Run: sudo cloud-init status"
	@echo "Expected: 'status: done'"
	@echo "Press Ctrl+] to exit"
	@echo ""
	virtctl console ubuntu

finalize-golden: ## Generalize and delete setup VM
	@$(ECHO) "$(GREEN)Finalizing golden image...$(NC)"
	@$(ECHO) "$(YELLOW)Please manually generalize the VM:$(NC)"
	@echo "  1. virtctl console ubuntu"
	@echo "  2. Login: student/ubuntu"
	@echo "  3. Run these commands:"
	@echo "     sudo cloud-init clean --logs --seed"
	@echo "     sudo rm -rf /var/lib/cloud/instances"
	@echo "     sudo rm -f /etc/machine-id /var/lib/dbus/machine-id"
	@echo "     sudo truncate -s 0 /etc/hostname"
	@echo "     sudo poweroff"
	@echo "  4. Then run: make delete-setup-vm"

delete-setup-vm: ## Delete setup VM (keeps golden disk)
	@$(ECHO) "$(GREEN)Deleting setup VM...$(NC)"
	kubectl delete vm ubuntu
	@$(ECHO) "$(GREEN)✓ Setup VM deleted, golden image ready$(NC)"
	kubectl get pvc $(GOLDEN_IMAGE)

setup-golden: create-golden-dv install-desktop ## Complete golden image setup workflow (interactive)
	@$(ECHO) "$(YELLOW)=======================================$(NC)"
	@$(ECHO) "$(YELLOW)Golden image setup initiated!$(NC)"
	@$(ECHO) "$(YELLOW)Next steps:$(NC)"
	@$(ECHO) "  1. Wait for desktop installation to complete (~10 min)"
	@$(ECHO) "  2. Run: make finalize-golden"
	@$(ECHO) "  3. Then: make delete-setup-vm"
	@$(ECHO) "$(YELLOW)=======================================$(NC)"

create-vms: ## Create student VMs (use NUM_STUDENTS=N to change count)
	@$(ECHO) "$(GREEN)Creating $(NUM_STUDENTS) student VMs...$(NC)"
	@for i in $$(seq 1 $(NUM_STUDENTS)); do \
		echo "Creating student$$i..."; \
		sed "s/STUDENT_NAME/student$$i/g; s/GOLDEN_IMAGE_NAME/$(GOLDEN_IMAGE)/g" student-vm-template.yaml | kubectl apply -f - ; \
	done
	@$(ECHO) "$(GREEN)✓ Created $(NUM_STUDENTS) VMs$(NC)"
	@$(ECHO) "$(YELLOW)Waiting for VMs to start...$(NC)"
	@sleep 10
	@kubectl get vm,vmi

deploy-proxies: ## Deploy VNC proxy pods for all VMs
	@$(ECHO) "$(GREEN)Deploying VNC proxies...$(NC)"
	@if [ -f deploy-vnc-proxies.sh ]; then \
		chmod +x deploy-vnc-proxies.sh; \
		./deploy-vnc-proxies.sh all; \
	else \
		echo "$(YELLOW)deploy-vnc-proxies.sh not found$(NC)"; \
		exit 1; \
	fi
	@$(ECHO) "$(GREEN)✓ VNC proxies deployed$(NC)"

status: ## Show status of VMs and proxies
	@$(ECHO) "$(GREEN)=== Virtual Machines ===$(NC)"
	@kubectl get vm,vmi
	@echo ""
	@$(ECHO) "$(GREEN)=== VNC Proxy Pods ===$(NC)"
	@kubectl get pods -l app | grep vnc || echo "No VNC proxies found"
	@echo ""
	@$(ECHO) "$(GREEN)=== VNC Services ===$(NC)"
	@kubectl get svc | grep vnc || echo "No VNC services found"

urls: ## Show VNC access URLs for students
	@$(ECHO) "$(GREEN)Student VNC Access URLs:$(NC)"
	@NODE_IP=$$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}'); \
	for i in $$(seq 1 $(NUM_STUDENTS)); do \
		PORT=$$((30079 + i)); \
		echo "  student$$i: http://$$NODE_IP:$$PORT/vnc.html"; \
	done
	@echo ""
	@echo "Login: student / ubuntu"

clean: ## Delete all student VMs and VNC proxies
	@$(ECHO) "$(GREEN)Cleaning up VMs and proxies...$(NC)"
	@kubectl delete vm --all 2>/dev/null || true
	@kubectl get deployment -o name | grep vnc- | xargs -r kubectl delete 2>/dev/null || true
	@kubectl get svc -o name | grep vnc- | xargs -r kubectl delete 2>/dev/null || true
	@kubectl delete sa virtvnc 2>/dev/null || true
	@kubectl delete clusterrolebinding virtvnc 2>/dev/null || true
	@kubectl delete clusterrole virtvnc 2>/dev/null || true
	@$(ECHO) "$(GREEN)✓ Cleanup complete$(NC)"

clean-golden: ## Delete golden image (WARNING: requires rebuilding)
	@$(ECHO) "$(YELLOW)Warning: This will delete the golden image!$(NC)"
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		kubectl delete dv $(GOLDEN_IMAGE) 2>/dev/null || true; \
		kubectl delete pvc $(GOLDEN_IMAGE) 2>/dev/null || true; \
		echo "$(GREEN)✓ Golden image deleted$(NC)"; \
	fi

clean-all: clean clean-golden ## Delete everything including golden image and Docker images
	@$(ECHO) "$(GREEN)Removing Docker images...$(NC)"
	@docker rmi $(REGISTRY):$(IMAGE_TAG) 2>/dev/null || true
	@$(ECHO) "$(GREEN)✓ All cleanup complete$(NC)"

.DEFAULT_GOAL := help
