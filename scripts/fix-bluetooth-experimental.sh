#!/bin/bash
set -e
mkdir -p /etc/systemd/system/bluetooth.service.d
tee /etc/systemd/system/bluetooth.service.d/experimental.conf << 'EOF'
[Service]
ExecStart=
ExecStart=/usr/libexec/bluetooth/bluetoothd --experimental
EOF
systemctl daemon-reload
systemctl restart bluetooth
echo "Done. bluetoothd restarted with --experimental"
