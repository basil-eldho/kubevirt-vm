#!/bin/bash
set -e

# VM name should be passed as environment variable
VM_NAME=${VM_NAME:-ubuntu}

echo "Starting VNC proxy for VM: $VM_NAME"

# Start virtctl vnc proxy in background on port 5900
virtctl vnc --proxy-only --port 5900 ${VM_NAME} &
VIRTCTL_PID=$!

# Wait for virtctl to be ready
echo "Waiting for virtctl proxy to start..."
for i in {1..30}; do
  if nc -z localhost 5900 2>/dev/null; then
    echo "virtctl proxy is ready on port 5900"
    break
  fi
  sleep 1
done

# Start websockify to provide browser access
echo "Starting websockify on port 8080..."
exec websockify --web /novnc 8080 localhost:5900
