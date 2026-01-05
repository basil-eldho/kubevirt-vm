#!/bin/bash
set -e

# Get all VMs (or pass specific names)
if [ $# -eq 0 ]; then
  echo "Usage: $0 <vm1> <vm2> ... or 'all' to discover VMs"
  echo "Example: $0 student1 student2 student3"
  echo "Example: $0 all"
  exit 1
fi

START_PORT=30080

# Apply RBAC once
echo "=== Creating RBAC ==="
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
  name: virtvnc
---
kind: ClusterRole
apiVersion: rbac.authorization.k8s.io/v1
metadata:
  name: virtvnc
rules:
- apiGroups:
  - subresources.kubevirt.io
  resources:
  - virtualmachineinstances/vnc
  verbs:
  - get
- apiGroups:
  - kubevirt.io
  resources:
  - virtualmachines
  - virtualmachineinstances
  verbs:
  - get
  - list
---
kind: ClusterRoleBinding
apiVersion: rbac.authorization.k8s.io/v1
metadata:
  name: virtvnc
subjects:
- kind: ServiceAccount
  name: virtvnc
  namespace: default
roleRef:
  kind: ClusterRole
  name: virtvnc
  apiGroup: rbac.authorization.k8s.io
EOF

echo ""
echo "=== Creating VNC Proxies ==="

# If 'all', get all VMs
if [ "$1" == "all" ]; then
  VMS=$(kubectl get vm -o jsonpath='{.items[*].metadata.name}')
else
  VMS="$@"
fi

i=0
for VM in $VMS; do
  PORT=$((START_PORT + i))
  echo "Creating VNC proxy for $VM on port $PORT..."
  
  kubectl apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: vnc-$VM
spec:
  type: NodePort
  selector:
    app: vnc-$VM
  ports:
  - port: 8080
    targetPort: 8080
    nodePort: $PORT
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: vnc-$VM
spec:
  replicas: 1
  selector:
    matchLabels:
      app: vnc-$VM
  template:
    metadata:
      labels:
        app: vnc-$VM
    spec:
      serviceAccountName: virtvnc
      containers:
      - name: vnc-proxy
        image: vnc-proxy:v1
        imagePullPolicy: Never
        ports:
        - containerPort: 8080
        env:
        - name: VM_NAME
          value: "$VM"
EOF
  
  i=$((i + 1))
done

echo ""
echo "=== Done! ==="
echo "Access URLs:"
i=0
for VM in $VMS; do
  PORT=$((START_PORT + i))
  echo "  $VM: http://<node-ip>:$PORT/vnc.html"
  i=$((i + 1))
done
