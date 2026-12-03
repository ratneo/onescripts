#!/bin/bash
# Install and configure Fail2Ban with systemd backend and native nftables on Debian 12
# Author: ratneo<https://yezim.com>

export DEBIAN_FRONTEND=noninteractive
SSH_PORT="${SSH_PORT:-30022}"

if [[ "${EUID}" -ne 0 ]]; then
  echo "请以root身份执行该脚本" >&2
  exit 1
fi

if [[ ! "${SSH_PORT}" =~ ^[0-9]+$ ]] || (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
  echo "无效的 SSH_PORT=${SSH_PORT}，端口范围必须为 1-65535" >&2
  exit 1
fi

apt-get update
apt-get install -y fail2ban python3-systemd nftables

cat > /etc/fail2ban/jail.local <<-EOF
[sshd]
enabled   = true
mode      = aggressive

bantime   = 48h
findtime  = 48h
maxretry  = 3

port      = ${SSH_PORT}
backend   = systemd
banaction = nftables[type=multiport, blocktype=drop]
EOF

systemctl enable --now fail2ban
systemctl restart fail2ban

if ! fail2ban-client status sshd >/dev/null 2>&1; then
  echo "Fail2Ban sshd jail 启动校验失败" >&2
  exit 1
fi
