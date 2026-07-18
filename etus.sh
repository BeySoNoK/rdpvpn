#!/bin/bash
set -e
if [ "$EUID" -ne 0 ]; then
  echo "Запустите с sudo: sudo $0"
  exit 1
fi

echo "=== Установка EasyTier Client на Ubuntu ==="
apt update
apt install -y wget unzip curl

cd /tmp
wget -q https://github.com/EasyTier/EasyTier/releases/download/v2.6.4/easytier-linux-x86_64-v2.6.4.zip
unzip -q -j easytier-linux-x86_64-v2.6.4.zip -d /opt/easytier
chmod +x /opt/easytier/easytier-*
ln -sf /opt/easytier/easytier-core /usr/local/bin/
ln -sf /opt/easytier/easytier-cli /usr/local/bin/

cat > /etc/systemd/system/easytier.service <<'EOF'
[Unit]
Description=EasyTier Client
After=network.target

[Service]
Type=simple
User=root
ExecStart=/opt/easytier/easytier-core -d \
    --network-name "BeySoN-VPN" \
    --network-secret "Asdf-1234" \
    -p tcp://qwe.p8.ink:11010 \
    -p tcp://37.221.197.17:11010 \
    --listeners "tcp://127.0.0.1:0"
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable easytier --now

sleep 5
echo "=== Установка завершена ==="
systemctl status easytier --no-pager
echo ""
echo "Виртуальный IP:"
/opt/easytier/easytier-cli node
