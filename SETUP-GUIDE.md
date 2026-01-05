# KubeVirt VM Lab Setup Guide
## Browser-Based VNC Access for 20 Students

This guide sets up ephemeral Ubuntu desktop VMs with web-based VNC access for training/lab environments.

---

## Prerequisites
- Kubernetes cluster (bare metal recommended)
- kubectl configured
- Internet access for downloads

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

Expected output: All pods should be Running.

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
# Clone the repo (replace with your actual repo)
cd ~
git clone <your-repo-url> kubevirt-lab
cd kubevirt-lab
```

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

```bash
# Check the golden-image-dv.yaml file
cat golden-image-dv.yaml

# Create the DataVolume
kubectl apply -f golden-image-dv.yaml

# Wait for it to complete (5-10 minutes - downloads Ubuntu and installs desktop)
kubectl wait --for=condition=Ready dv/ubuntu-golden-rootdisk --timeout=15m

# Check status
kubectl get dv ubuntu-golden-rootdisk
```

Expected: STATUS should be "Succeeded", PROGRESS "100.0%"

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
              users:
                - name: student
                  sudo: ALL=(ALL) NOPASSWD:ALL
                  lock_passwd: false
                  plain_text_passwd: ubuntu
EOF
done
```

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

## Architecture Overview

```
┌─────────────────────────────────────────────────────┐
│ ubuntu-golden-rootdisk PVC (10GB)                   │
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
# Increase storage in golden-image-dv.yaml
# Change: storage: 10Gi
# To: storage: 20Gi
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
- **Total for 20 VMs**: ~10GB + (20 × 3GB) = **70GB**

Much better than 20 × 20GB = 400GB!

---

## Questions?

Contact: [Your contact info]
