# KubeVirt VM Lab Setup Guide
## Browser-Based VNC Access for 20 Students

This guide sets up ephemeral Ubuntu desktop VMs with web-based VNC access for training/lab environments.

---

## 📋 Two Ways to Deploy

### Option A: Using Makefile (Recommended)
The project includes a Makefile that automates all steps. Run `make help` to see available commands.

### Option B: Manual Steps (This Guide)
Follow the detailed instructions below for complete understanding of the process.

---

## Prerequisites
- Kubernetes cluster (bare metal recommended)
- kubectl configured
- Internet access for downloads
- Docker for building VNC proxy image

---

## Step 1: Install KubeVirt

```bash
# Set KubeVirt version
export KUBEVIRT_VERSION=$(curl -s https://storage.googleapis.com/kubevirt-prow/release/kubevirt/kubevirt/stable.txt)

# Install KubeVirt operator
kubectl create -f https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-operator.yaml

# Install KubeVirt CR
kubectl create -f https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-cr.yaml

# By default KubeVirt will deploy 6 pods, 4 services, 1 daemonset, 3 deployment apps, 3 replica sets.

# Wait for KubeVirt to be ready (may take 2-3 minutes)
kubectl get kubevirt.kubevirt.io/kubevirt -n kubevirt -o=jsonpath="{.status.phase}"

# Verify installation
kubectl get all -n kubevirt
```

Expected output: All pods should be Running and kubevirt should be in deployed phase.

---

## Step 2: Install CDI (Containerized Data Importer)

CDI is needed to import VM disk images.

```bash
# Set CDI version
export CDI_VERSION=$(basename $(curl -s -w %{redirect_url} https://github.com/kubevirt/containerized-data-importer/releases/latest))

# Install CDI
kubectl create -f https://github.com/kubevirt/containerized-data-importer/releases/download/${CDI_VERSION}/cdi-operator.yaml
kubectl create -f https://github.com/kubevirt/containerized-data-importer/releases/download/${CDI_VERSION}/cdi-cr.yaml

# Wait for CDI to be ready
kubectl wait -n cdi cdi cdi --for condition=Available --timeout=5m

# Verify
kubectl get pods -n cdi
```

---

## Step 3: Install virtctl (Local Tool)

virtctl is a CLI tool for managing VMs.

```bash
# Download virtctl
VERSION=$(kubectl get kubevirt.kubevirt.io/kubevirt -n kubevirt -o=jsonpath="{.status.observedKubeVirtVersion}")
ARCH=$(uname -s | tr A-Z a-z)-$(uname -m | sed 's/x86_64/amd64/') || windows-amd64.exe
echo ${ARCH}
curl -L -o virtctl https://github.com/kubevirt/kubevirt/releases/download/${VERSION}/virtctl-${VERSION}-${ARCH}
sudo install -m 0755 virtctl /usr/local/bin

# Verify
virtctl version
```

---

## Step 4: Clone the Project Repository

```bash

The repository should contain:
- `Dockerfile` - VNC proxy container image
- `start-vnc-proxy.sh` - Proxy startup script
- `golden-image-dv.yaml` - Base Ubuntu disk image
- `vm.yaml` - VM template
- `deploy-vnc-proxies.sh` - Automation script

---

## Step 5: Build and Push VNC Proxy Image

### Option A: Build and Push to Your Registry (Production)

```bash
# Build the image
docker build -t your-registry.com/vnc-proxy:v1 .

# Push to registry
docker push your-registry.com/vnc-proxy:v1

# Update deploy-vnc-proxies.sh to use your registry image
# Change: image: vnc-proxy:v1
# To: image: your-registry.com/vnc-proxy:v1
sed -i 's|image: vnc-proxy:v1|image: your-registry.com/vnc-proxy:v1|g' deploy-vnc-proxies.sh
sed -i 's|imagePullPolicy: Never|imagePullPolicy: IfNotPresent|g' deploy-vnc-proxies.sh
```

### Option B: Build Locally (Testing on kind)

```bash
docker build -t vnc-proxy:v1 .
kind load docker-image vnc-proxy:v1
```

---

## Step 6: Create Golden Image (Base Disk)

This creates a shared Ubuntu disk with desktop pre-installed. All VMs will use this as a base.

### 6.1: Import Base Ubuntu Image

```bash
# Create the DataVolume (imports Ubuntu 24.04 from registry)
kubectl apply -f golden-image-dv.yaml

# Wait for import to complete (2-3 minutes)
kubectl get dv --watch

# Verify
kubectl get dv ubuntu-golden-rootdisk
```

Expected: STATUS "Succeeded", PROGRESS "100.0%"

**Note:** At this point, the disk only has base Ubuntu (no desktop). We need to install desktop packages next.

### 6.2: Install Desktop Environment into Golden Image

Create a temporary setup VM to install desktop packages:

```bash
# Create setup VM (writes directly to golden disk)
kubectl apply -f vm.yaml

# Wait for VM to start
kubectl wait --for=condition=Ready vmi/ubuntu --timeout=5m
```

**Important:** Wait for cloud-init to finish installing desktop packages. You can check status:

```bash
# Check if cloud-init finished
virtctl console ubuntu
# Login: student/ubuntu
# Run: sudo cloud-init status
# Expected: "status: done"
# Press Ctrl+] to exit console
```

### 6.3: Generalize and Stop Setup VM

Once desktop is installed, generalize the image (remove machine-specific data):

```bash
# Via console:
virtctl console ubuntu

# Login and run the commands, then: sudo poweroff
sudo cloud-init clean --logs --seed
sudo rm -rf /var/lib/cloud/instances
sudo rm -f /etc/machine-id /var/lib/dbus/machine-id
sudo truncate -s 0 /etc/hostname
sudo poweroff
```

### 6.4: Delete Setup VM (Keep the Disk!)

```bash
# Delete the setup VM (the golden disk PVC remains)
kubectl delete vm ubuntu

# Verify disk is still there
kubectl get pvc ubuntu-golden-rootdisk
```

**Golden image is now ready!** It contains Ubuntu 24.04 + Desktop + Firefox.

> **📝 Important:** The golden image has been configured with:
> - Username: `student`
> - Password: `ubuntu`
> 
> These credentials are baked into the golden image and will be used by all student VMs.  
> If you want different credentials, modify the `users:` section in `vm.yaml` before Step 6.2.

---

# 🎓 PROVISIONING PHASE

> **Important:** Steps 1-6 above are **one-time setup** to create the golden image.  
> The following steps (7-9) are the **actual provisioning workflow** you'll repeat for each training session.  
> Once you have `ubuntu-golden-rootdisk` with desktop installed, you can create as many student VMs as needed - they all share this base image!
> 
> **🔐 Default Credentials:** All VMs use `student` / `ubuntu` (username/password)

---

## Step 7: Create Student VMs

Now create VMs for your students. Each VM uses the golden image with ephemeral overlays.

### For 3 students (testing):

```bash
for i in 1 2 3; do
  kubectl apply -f - <<EOF
apiVersion: kubevirt.io/v1
kind: VirtualMachine
metadata:
  name: student$i
spec:
  running: true
  template:
    metadata:
      labels:
        kubevirt.io/vm: student$i
    spec:
      domain:
        cpu:
          cores: 2
          model: host-passthrough
        resources:
          requests:
            memory: 2Gi
        devices:
          disks:
            - name: rootdisk
              disk:
                bus: virtio
            - name: cloudinitdisk
              disk:
                bus: virtio
          interfaces:
            - name: default
              masquerade: {}
        features:
          smm:
            enabled: true
        firmware:
          bootloader:
            efi:
              secureBoot: false
      networks:
        - name: default
          pod: {}
      volumes:
        - name: rootdisk
          ephemeral:
            persistentVolumeClaim:
              claimName: ubuntu-golden-rootdisk
        - name: cloudinitdisk
          cloudInitNoCloud:
            userData: |
              #cloud-config
              hostname: student$i
EOF
done
```

> **Note:** Cloud-init above only sets hostname. The username/password are inherited from the golden image.  
> All student VMs will use `student` / `ubuntu` credentials from the golden image.

### For 20 students:

Change the loop: `for i in {1..20}; do`

```bash
# Check VMs are running
kubectl get vm
kubectl get vmi
```

Wait 1-2 minutes for VMs to start. They boot fast because the disk is already ready!

---

## Step 8: Deploy VNC Proxy Pods

The VNC proxy pods provide web browser access to each VM.

```bash
# Deploy VNC proxies for all VMs
./deploy-vnc-proxies.sh student1 student2 student3

# Or automatically detect all VMs:
./deploy-vnc-proxies.sh all

# Check status
kubectl get pods | grep vnc
kubectl get svc | grep vnc
```

Each student VM gets its own NodePort:
- student1 → port 30080
- student2 → port 30081
- student3 → port 30082
- ...
- student20 → port 30099

---

## Step 9: Access VMs via Browser

Share these URLs with your students:

```
http://<your-node-ip>:30080/vnc.html  (student1)
http://<your-node-ip>:30081/vnc.html  (student2)
http://<your-node-ip>:30082/vnc.html  (student3)
...
```

**To get your node IP:**
```bash
kubectl get nodes -o wide
```

Use the INTERNAL-IP or EXTERNAL-IP column.

**Login credentials:**
- Username: `student`
- Password: `ubuntu`

---

![alt text](image.png)

## Architecture Overview

```
┌─────────────────────────────────────────────────────┐
│ ubuntu-golden-rootdisk PVC (20GB)                   │
│ ✓ Ubuntu 24.04 + Desktop + Firefox                  │
│ ✓ Shared by all VMs (read-only)                     │
└────────────┬────────────────────────────────────────┘
             │
     ┌───────┴──────┬──────────┬─────────┐
     ↓              ↓          ↓         ↓
 student1       student2   student3   student20
 (overlay)      (overlay)  (overlay)  (overlay)
     ↓              ↓          ↓         ↓
vnc-student1  vnc-student2  ...    vnc-student20
 :30080         :30081              :30099
     ↓              ↓                    ↓
  Browser       Browser              Browser
```

**Key Points:**
- **One base disk** shared by all VMs (saves space)
- **Ephemeral overlays** per VM (changes not saved)
- **One VNC proxy pod** per VM
- **Delete VM** → overlay deleted, fresh start next boot

---

## Troubleshooting

### Check VM status
```bash
kubectl get vm,vmi
kubectl describe vmi student1
```

### Check VNC proxy logs
```bash
kubectl logs -l app=vnc-student1
```

### Test VNC manually (bypassing browser)
```bash
virtctl vnc student1
```

### VM not booting?
```bash
# Check cloud-init logs inside VM
virtctl console student1
# Login and run:
sudo cloud-init status --long
```

### Disk full error during golden image creation?
```bash
# The golden image is already configured with 20Gi in golden-image-dv.yaml
# If you still need more space, increase it further:
sed -i 's/20Gi/30Gi/' golden-image-dv.yaml
```

---

## Cleanup

### Delete all VMs and VNC proxies
```bash
kubectl delete vm --all
kubectl delete deployment,svc -l app | grep vnc
```

### Delete golden image (if you need to recreate)
```bash
kubectl delete dv ubuntu-golden-rootdisk
```

### Uninstall KubeVirt
```bash
kubectl delete -f https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-cr.yaml
kubectl delete -f https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}/kubevirt-operator.yaml
```

---

## Scaling to More Students

To create 50 students instead of 20:

1. **Check resources**: Each VM needs ~2GB RAM + 2 CPU cores
2. **Adjust ports**: Default is 30080-30099 (20 ports)
   - For more: Edit `deploy-vnc-proxies.sh` START_PORT range
   - Use ports 30080-30129 for 50 students
3. **Create VMs**: Change loop to `{1..50}`
4. **Deploy proxies**: `./deploy-vnc-proxies.sh all`

---

## Storage Requirements

- **Golden image**: 10-20GB (one-time)
- **Per VM overlay**: ~2-5GB ephemeral
- **Total for 20 VMs**: ~20GB + (20 × 3GB) = **80GB**

Much better than 20 × 20GB = 400GB!

---

More questions: **beldho@binghamton.edu**
