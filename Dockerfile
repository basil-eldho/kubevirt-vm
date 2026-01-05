FROM python:3.11-slim

# Install dependencies
RUN apt-get update && \
    apt-get install -y wget curl && \
    rm -rf /var/lib/apt/lists/*

# Install websockify
RUN pip install --no-cache-dir websockify

# Download and install virtctl
RUN VIRTCTL_VERSION=v1.3.0 && \
    wget https://github.com/kubevirt/kubevirt/releases/download/${VIRTCTL_VERSION}/virtctl-${VIRTCTL_VERSION}-linux-amd64 -O /usr/local/bin/virtctl && \
    chmod +x /usr/local/bin/virtctl

# Download noVNC
RUN mkdir -p /novnc && \
    wget https://github.com/novnc/noVNC/archive/refs/tags/v1.4.0.tar.gz -O /tmp/novnc.tar.gz && \
    tar xzf /tmp/novnc.tar.gz -C /novnc --strip-components=1 && \
    rm /tmp/novnc.tar.gz

# Copy startup script
COPY start-vnc-proxy.sh /start-vnc-proxy.sh
RUN chmod +x /start-vnc-proxy.sh

EXPOSE 8080

ENTRYPOINT ["/start-vnc-proxy.sh"]
