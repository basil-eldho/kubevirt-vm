#!/bin/bash
# Generalize Ubuntu VM for cloning (like Windows sysprep)

echo "Generalizing Ubuntu VM for golden image..."

# Stop services that might be writing
sudo systemctl stop qemu-guest-agent || true

# Clean cloud-init to force it to run on clones
echo "Cleaning cloud-init..."
sudo cloud-init clean --logs --seed

# Remove machine ID (will be regenerated on boot)
echo "Removing machine ID..."
sudo truncate -s 0 /etc/machine-id
sudo rm -f /var/lib/dbus/machine-id

# Remove SSH host keys (will be regenerated on first boot)
echo "Removing SSH host keys..."
sudo rm -f /etc/ssh/ssh_host_*

# Clean network cache
echo "Cleaning network cache..."
sudo rm -f /etc/netplan/50-cloud-init.yaml
sudo rm -rf /var/lib/dhcp/*

# Clean logs
echo "Cleaning logs..."
sudo journalctl --rotate
sudo journalctl --vacuum-time=1s
sudo rm -rf /var/log/*.log /var/log/*.gz
sudo rm -rf /tmp/*
sudo rm -rf /var/tmp/*

# Clean bash history
echo "Cleaning bash history..."
history -c
rm -f ~/.bash_history
sudo rm -f /root/.bash_history

# Clean apt cache
echo "Cleaning apt cache..."
sudo apt-get clean

echo ""
echo "✅ VM generalized successfully!"
echo ""
echo "Next steps:"
echo "1. Exit this SSH session"
echo "2. Shutdown the VM: sudo shutdown -h now"
echo "3. The disk is now ready as golden image"
