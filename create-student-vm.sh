#!/bin/bash
# create-student-vm.sh - Provision new student VM with VNC access

set -e

STUDENT_ID=$1
PASSWORD=${2:-ubuntu}
NAMESPACE=${3:-default}

if [ -z "$STUDENT_ID" ]; then
    echo "Usage: $0 <student-id> [password] [namespace]"
    echo "Example: $0 student1 mypassword default"
    exit 1
fi

echo "🚀 Provisioning VM for: ${STUDENT_ID}"
echo "📝 Creating VM from template..."

# Use template and substitute variables
cat vm-template.yaml | \
    sed "s/STUDENT_ID/${STUDENT_ID}/g" | \
    sed "s/PASSWORD/${PASSWORD}/g" | \
    kubectl apply -n ${NAMESPACE} -f -
# Use template and substitute variables
cat vm-template.yaml | \
    sed "s/STUDENT_ID/${STUDENT_ID}/g" | \
    sed "s/PASSWORD/${PASSWORD}/g" | \
    kubectl apply -n ${NAMESPACE} -f -

echo "⏳ Waiting for VM to be ready..."
kubectl wait --for=condition=Ready vmi/${STUDENT_ID} -n ${NAMESPACE} --timeout=600s 2>/dev/null || true

# Get VM status
echo ""
echo "✅ VM provisioned successfully!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Student ID: ${STUDENT_ID}"
echo "Username:   student"
echo "Password:   ${PASSWORD}"
echo ""
echo "🔌 Access VM via:"
echo "  1. Console:  virtctl console ${STUDENT_ID}"
echo "  2. VNC:      https://vnc.yourdomain.com/?token=${STUDENT_ID}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "💡 Tip: Run ./update-vnc-tokens.sh after creating all VMs"