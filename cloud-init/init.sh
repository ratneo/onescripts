#!/bin/bash
# Init script for Debian 12 (Bookworm): configure APT sources and base tooling
# Author: ratneo<https://yezim.com>

export DEBIAN_FRONTEND=noninteractive
DOT_MODE="${DOT_MODE:-yes}"
SSH_PORT="${SSH_PORT:-30022}"
SSH_GITHUB_USER="${SSH_GITHUB_USER:-wesleywxie}"
SSH_PUBKEY="${SSH_PUBKEY:-}"

RED="\033[31m"      # Error message
GREEN="\033[32m"    # Success message
YELLOW="\033[33m"   # Warning message
BLUE="\033[36m"     # Info message
PLAIN='\033[0m'

coloredEcho() {
  echo -e "${1}${@:2}${PLAIN}"
}

checkRoot() {
  if [[ "${EUID}" -ne 0 ]]; then
    coloredEcho $RED " 请以root身份执行该脚本"
    exit 1
  fi
}

checkOS() {
  if [[ ! -r /etc/os-release ]]; then
    coloredEcho $RED " 无法识别操作系统（缺少 /etc/os-release）"
    exit 1
  fi

  # shellcheck disable=SC1091
  source /etc/os-release
  if [[ "${ID:-}" != "debian" || "${VERSION_CODENAME:-}" != "bookworm" ]]; then
    coloredEcho $RED " 该脚本仅支持 Debian 12 (bookworm)，当前系统: ${PRETTY_NAME:-unknown}"
    exit 1
  fi
}

apt_source() {
  # Ensure CA bundle exists before switching APT URIs to HTTPS
  if [[ ! -s /etc/ssl/certs/ca-certificates.crt ]]; then
    apt-get update
    apt-get install -y ca-certificates
  fi

  mkdir -p /etc/apt/sources.list.d

  # Backup and neutralize legacy /etc/apt/sources.list to prevent duplicate source warnings
  if [[ -s /etc/apt/sources.list ]]; then
    if [[ ! -e /etc/apt/sources.list.bak ]]; then
      cp -a /etc/apt/sources.list /etc/apt/sources.list.bak
    fi
    cat > /etc/apt/sources.list <<-'EOF'
# Modernized to DEB822 format in /etc/apt/sources.list.d/debian.sources
EOF
  fi

  # Backup existing debian.sources once in /etc/apt/ to avoid sources.list.d/ extension notices
  if [[ -f /etc/apt/sources.list.d/debian.sources && ! -e /etc/apt/debian.sources.bak ]]; then
    cp -a /etc/apt/sources.list.d/debian.sources /etc/apt/debian.sources.bak
  fi

  cat > /etc/apt/sources.list.d/debian.sources <<-'EOF'
Types: deb
URIs: https://deb.debian.org/debian
Suites: bookworm bookworm-updates bookworm-backports
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: https://deb.debian.org/debian-security
Suites: bookworm-security
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF

  apt-get update
  apt-get upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"
  apt-get install -y ca-certificates curl wget bash-completion git less screen nftables vnstat xz-utils net-tools dnsutils mtr unzip iperf3 jq nethogs iftop lsof sudo systemd-timesyncd certbot python3-certbot-nginx libnginx-mod-stream
  coloredEcho $GREEN " 初始化完成"
}

validate_ssh_port() {
  if [[ ! "${SSH_PORT}" =~ ^[0-9]+$ ]] || (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
    coloredEcho $RED " 无效的 SSH_PORT=${SSH_PORT}，端口范围必须为 1-65535"
    exit 1
  fi
}

fail2ban_install() {
  validate_ssh_port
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
    coloredEcho $RED " Fail2Ban sshd jail 启动校验失败"
    exit 1
  fi
  coloredEcho $GREEN " Fail2Ban 安装完成"
}

ssh_key_install() {
  validate_ssh_port

  local tmp_keys valid_keys line
  tmp_keys="$(mktemp)"
  valid_keys="$(mktemp)"

  if [[ -n "${SSH_PUBKEY}" ]]; then
    printf '%s\n' "${SSH_PUBKEY}" > "${tmp_keys}"
  else
    if ! curl -fsSL "https://github.com/${SSH_GITHUB_USER}.keys" -o "${tmp_keys}"; then
      rm -f "${tmp_keys}" "${valid_keys}"
      coloredEcho $RED " 从 GitHub 获取用户 ${SSH_GITHUB_USER} 的 SSH 公钥失败，已中止 SSH 加固以防锁死"
      exit 1
    fi
  fi

  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    if ssh-keygen -lf /dev/stdin <<< "${line}" >/dev/null 2>&1; then
      printf '%s\n' "${line}" >> "${valid_keys}"
    fi
  done < "${tmp_keys}"

  if [[ ! -s "${valid_keys}" ]]; then
    rm -f "${tmp_keys}" "${valid_keys}"
    coloredEcho $RED " 未获取到合法的 SSH 公钥，已中止 SSH 加固以防锁死"
    exit 1
  fi

  mkdir -p /root/.ssh
  chmod 700 /root/.ssh
  touch /root/.ssh/authorized_keys
  chmod 600 /root/.ssh/authorized_keys

  while IFS= read -r line || [[ -n "${line}" ]]; do
    if ! grep -Fqx "${line}" /root/.ssh/authorized_keys; then
      printf '%s\n' "${line}" >> /root/.ssh/authorized_keys
    fi
  done < "${valid_keys}"

  rm -f "${tmp_keys}" "${valid_keys}"

  mkdir -p /etc/ssh/sshd_config.d
  cat > /etc/ssh/sshd_config.d/00-hardening.conf <<-EOF
Port ${SSH_PORT}
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
PermitEmptyPasswords no
X11Forwarding no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2
EOF

  if ! sshd -t; then
    rm -f /etc/ssh/sshd_config.d/00-hardening.conf
    coloredEcho $RED " sshd 配置语法校验失败，已回滚 00-hardening.conf"
    exit 1
  fi

  # Comment out active Port directives in main sshd_config so sshd only listens on SSH_PORT
  sed -i 's/^[[:space:]]*Port[[:space:]]/#&/' /etc/ssh/sshd_config

  if ! sshd -t; then
    coloredEcho $RED " sshd 配置最终校验失败，请手动检查 /etc/ssh/sshd_config"
    exit 1
  fi

  systemctl restart ssh
  coloredEcho $GREEN " SSH 安全加固完成 (Port ${SSH_PORT})"
}

write_resolved_conf() {
  local dot_mode="$1"

  mkdir -p /etc/systemd/resolved.conf.d
  cat > /etc/systemd/resolved.conf.d/99-dot.conf <<-EOF
[Resolve]
DNS=
DNS=1.1.1.1#cloudflare-dns.com 8.8.8.8#dns.google
FallbackDNS=
FallbackDNS=1.0.0.1#cloudflare-dns.com 8.8.4.4#dns.google
Domains=
Domains=~.
DNSOverTLS=${dot_mode}
DNSSEC=no
LLMNR=no
MulticastDNS=no
Cache=yes
DNSStubListener=yes
EOF
}

systemd_resolved_install() {
  if [[ "${DOT_MODE}" != "yes" && "${DOT_MODE}" != "opportunistic" ]]; then
    coloredEcho $RED " 无效的 DOT_MODE=${DOT_MODE}，仅支持 yes 或 opportunistic"
    exit 1
  fi

  apt-get install -y systemd-resolved

  local active_dot_mode="${DOT_MODE}"
  write_resolved_conf "${active_dot_mode}"
  systemctl enable systemd-resolved
  systemctl restart systemd-resolved

  if ! resolvectl query --cache=no deb.debian.org >/dev/null 2>&1; then
    if [[ "${active_dot_mode}" == "yes" ]]; then
      coloredEcho $YELLOW " DoT 严格模式 (TCP 853) 解析失败，降级为 opportunistic 模式..."
      active_dot_mode="opportunistic"
      write_resolved_conf "${active_dot_mode}"
      systemctl restart systemd-resolved
    fi

    if ! resolvectl query --cache=no deb.debian.org >/dev/null 2>&1; then
      coloredEcho $RED " systemd-resolved 解析校验失败，中止切换 /etc/resolv.conf"
      exit 1
    fi
  fi

  ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
  coloredEcho $GREEN " systemd-resolved (DNSOverTLS=${active_dot_mode}) 配置完成"
}

checkRoot
checkOS
apt_source
ssh_key_install
fail2ban_install
systemd_resolved_install

coloredEcho $GREEN " 系统初始化完成，有些安装配置重启后生效"
