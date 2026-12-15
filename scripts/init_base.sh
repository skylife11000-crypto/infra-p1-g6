#!/usr/bin/env bash
# ==============================================================================
# infra-p1 (选题一：校园门户网站高可用集群部署)
# 全节点基础环境基线初始化脚本（openEuler 24.03 LTS）
#
# 用法：
#   sudo OPS_PASSWORD='YourStrongPassword' bash scripts/init_base.sh <role>
#   可选环境变量：
#     LOCAL_REPO_URL="http://192.168.100.11:8080/repo"  # 或 file:///mnt/iso
#     APPLY_IP_IFACE=""                                 # 如 ens33，不设则仅校验 IP
#
# 支持的 <role>：dns01 | lb01 | lb02 | web01 | web02 | db01 | db02
# ==============================================================================

set -euo pipefail

ROLE="${1:-}"
LOCAL_REPO_URL="${LOCAL_REPO_URL:-http://192.168.100.11:8080/repo}"
OPS_USER="ops"
OPS_PASSWORD="${OPS_PASSWORD:-}"
APPLY_IP_IFACE="${APPLY_IP_IFACE:-}"
GATEWAY="192.168.100.1"
NET_CIDR="192.168.100.0/24"
NTP_SERVER="192.168.100.11"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "[ERROR] 请使用 root 或 sudo 执行本脚本。" >&2
    exit 1
fi

declare -A HOSTNAME_MAP=(
    [dns01]="portal-dns01.lab.local"
    [lb01]="portal-lb01.lab.local"
    [lb02]="portal-lb02.lab.local"
    [web01]="portal-web01.lab.local"
    [web02]="portal-web02.lab.local"
    [db01]="portal-db01.lab.local"
    [db02]="portal-db02.lab.local"
)

declare -A IP_MAP=(
    [dns01]="192.168.100.11"
    [lb01]="192.168.100.21"
    [lb02]="192.168.100.22"
    [web01]="192.168.100.31"
    [web02]="192.168.100.32"
    [db01]="192.168.100.41"
    [db02]="192.168.100.42"
)

if [[ -z "${ROLE}" || -z "${HOSTNAME_MAP[$ROLE]:-}" ]]; then
    echo "用法: sudo bash $0 <dns01|lb01|lb02|web01|web02|db01|db02>" >&2
    exit 1
fi

TARGET_FQDN="${HOSTNAME_MAP[$ROLE]}"
TARGET_IP="${IP_MAP[$ROLE]}"

echo "============================================================"
echo "[INFO] 开始初始化节点: ${TARGET_FQDN} (${TARGET_IP}) | 时间: $(date '+%F %T')"
echo "============================================================"

# 1. 可选配置静态 IP（仅在显式传入 APPLY_IP_IFACE 时修改，避免误断当前 SSH）
if [[ -n "${APPLY_IP_IFACE}" ]]; then
    echo "[STEP 1] 通过 nmcli 为网卡 ${APPLY_IP_IFACE} 配置静态 IP ${TARGET_IP}/24 ..."
    CONN_NAME="$(nmcli -t -f NAME,DEVICE con show --active | awk -F: -v dev="${APPLY_IP_IFACE}" '$2==dev{print $1; exit}')"
    if [[ -z "${CONN_NAME}" ]]; then
        CONN_NAME="${APPLY_IP_IFACE}"
    fi
    nmcli con mod "${CONN_NAME}" ipv4.method manual \
        ipv4.addresses "${TARGET_IP}/24" \
        ipv4.gateway "${GATEWAY}" \
        ipv4.dns "${NTP_SERVER}" \
        connection.autoconnect yes
    nmcli con up "${CONN_NAME}"
else
    echo "[STEP 1] 校验当前节点 IP 是否包含规划地址 ${TARGET_IP} ..."
    if ip -4 -o addr show | grep -qw "${TARGET_IP}"; then
        echo "[OK] 检测到规划 IP ${TARGET_IP}"
    else
        echo "[WARN] 当前网卡未检测到 ${TARGET_IP}，请确认静态 IP 配置或传入 APPLY_IP_IFACE=<网卡名> 重新执行。"
    fi
fi

# 2. 设置主机名与幂等写入 /etc/hosts
echo "[STEP 2] 设置主机名为 ${TARGET_FQDN} 并同步 /etc/hosts ..."
hostnamectl set-hostname "${TARGET_FQDN}"

HOSTS_TMP="$(mktemp)"
awk '
    /^# BEGIN infra-p1$/ { skip=1; next }
    /^# END infra-p1$/   { skip=0; next }
    !skip { print }
' /etc/hosts > "${HOSTS_TMP}"

cat >> "${HOSTS_TMP}" <<'EOF'
# BEGIN infra-p1
192.168.100.11 portal-dns01.lab.local portal-dns01
192.168.100.21 portal-lb01.lab.local  portal-lb01
192.168.100.22 portal-lb02.lab.local  portal-lb02
192.168.100.31 portal-web01.lab.local portal-web01
192.168.100.32 portal-web02.lab.local portal-web02
192.168.100.41 portal-db01.lab.local  portal-db01
192.168.100.42 portal-db02.lab.local  portal-db02
# END infra-p1
EOF

install -m 0644 "${HOSTS_TMP}" /etc/hosts
rm -f "${HOSTS_TMP}"

# 3. 创建统一运维账号 ops（sudo 提权）并禁止 root 远程 SSH 登录
echo "[STEP 3] 配置运维账号 ${OPS_USER} 与 SSH 加固 ..."
if ! id "${OPS_USER}" &>/dev/null; then
    useradd -m -s /bin/bash -G wheel "${OPS_USER}"
else
    usermod -aG wheel "${OPS_USER}"
fi

if [[ -n "${OPS_PASSWORD}" ]]; then
    echo "${OPS_USER}:${OPS_PASSWORD}" | chpasswd
    echo "[OK] 已设置 ${OPS_USER} 口令（请记录至小组离线密码本，严禁提交到 Git）。"
fi

cat > /etc/sudoers.d/ops <<'EOF'
ops ALL=(ALL) ALL
EOF
chmod 0440 /etc/sudoers.d/ops
visudo -cf /etc/sudoers.d/ops

OPS_PASS_STATE="$(passwd -S "${OPS_USER}" | awk '{print $2}')"
if [[ "${OPS_PASS_STATE}" == "P" || "${OPS_PASS_STATE}" == "PS" ]]; then
    mkdir -p /etc/ssh/sshd_config.d
    cat > /etc/ssh/sshd_config.d/99-infra-p1.conf <<'EOF'
PermitRootLogin no
PasswordAuthentication yes
PubkeyAuthentication yes
EOF
    sshd -t
    systemctl reload sshd
    echo "[OK] 已禁止 root 远程 SSH 登录（PermitRootLogin no）。"
else
    echo "[WARN] ${OPS_USER} 尚未设置可用口令（状态: ${OPS_PASS_STATE}），暂未启用 PermitRootLogin no，避免失联！"
    echo "       请先执行 'passwd ops' 并验证 'ssh ops@${TARGET_IP}' 成功后，再重新执行本脚本。"
fi

# 4. 配置离线本地 YUM 源并禁用所有公网源
echo "[STEP 4] 配置离线本地 YUM 源 (${LOCAL_REPO_URL}) 并隔离公网源 ..."
mkdir -p /etc/yum.repos.d/bak
shopt -s nullglob
for repo_file in /etc/yum.repos.d/*.repo; do
    if [[ "$(basename "${repo_file}")" != "local-openeuler.repo" ]]; then
        mv -f "${repo_file}" /etc/yum.repos.d/bak/
    fi
done
shopt -u nullglob

cat > /etc/yum.repos.d/local-openeuler.repo <<EOF
[local-openeuler]
name=openEuler Local Offline Repository
baseurl=${LOCAL_REPO_URL}
enabled=1
gpgcheck=0
EOF

dnf clean all
if dnf makecache; then
    echo "[OK] 离线本地 YUM 源元数据缓存生成成功。"
else
    echo "[WARN] 本地源 ${LOCAL_REPO_URL} 暂不可达（如尚未在 portal-dns01 启动本地仓库，请先完成仓库挂载后再运行 dnf makecache）。"
fi

# 5. 配置 chronyd 内网时间同步
echo "[STEP 5] 配置 chronyd 时间同步 ..."
if ! rpm -q chrony &>/dev/null; then
    dnf install -y chrony || echo "[WARN] 未能安装 chrony，请检查本地 YUM 源。"
fi

if [[ -f /etc/chrony.conf ]]; then
    cp -n /etc/chrony.conf /etc/chrony.conf.orig
    if [[ "${ROLE}" == "dns01" ]]; then
        cat > /etc/chrony.conf <<EOF
# infra-p1 内网主时间源 (portal-dns01)
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
allow ${NET_CIDR}
local stratum 10
logdir /var/log/chrony
EOF
    else
        cat > /etc/chrony.conf <<EOF
# infra-p1 内网时间同步客户端 -> ${NTP_SERVER}
server ${NTP_SERVER} iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
logdir /var/log/chrony
EOF
    fi
    systemctl enable --now chronyd
    systemctl restart chronyd
    chronyc tracking || true
fi

# 6. 配置防火墙最小权限策略（严格对齐 02-环境规划.md 2.1 访问矩阵）
echo "[STEP 6] 配置 firewalld 防火墙规则（角色: ${ROLE}）..."
systemctl enable --now firewalld

# 全节点通用：SSH(22) + Prometheus node_exporter(9100，仅限监控中心 dns01 拉取)
firewall-cmd --permanent --add-service=ssh
firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='${NTP_SERVER}/32' port port='9100' protocol='tcp' accept"

case "${ROLE}" in
    dns01)
        firewall-cmd --permanent --add-port=53/tcp
        firewall-cmd --permanent --add-port=53/udp
        firewall-cmd --permanent --add-port=123/udp
        firewall-cmd --permanent --add-port=8080/tcp
        firewall-cmd --permanent --add-port=514/tcp
        firewall-cmd --permanent --add-port=514/udp
        firewall-cmd --permanent --add-port=9090/tcp
        firewall-cmd --permanent --add-port=3000/tcp
        ;;
    lb01)
        firewall-cmd --permanent --add-service=http
        firewall-cmd --permanent --add-service=https
        # 放行与 lb02 之间的 VRRP 协议 (IP protocol 112)
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.22/32' protocol value='vrrp' accept"
        ;;
    lb02)
        firewall-cmd --permanent --add-service=http
        firewall-cmd --permanent --add-service=https
        # 放行与 lb01 之间的 VRRP 协议 (IP protocol 112)
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.21/32' protocol value='vrrp' accept"
        ;;
    web01|web02)
        # 仅允许两台 LB 与 dns01(监控/压测排查) 访问 8080
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.21/32' port port='8080' protocol='tcp' accept"
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.22/32' port port='8080' protocol='tcp' accept"
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.11/32' port port='8080' protocol='tcp' accept"
        ;;
    db01)
        # 仅允许 web01/web02/db02 访问 MySQL 3306
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.31/32' port port='3306' protocol='tcp' accept"
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.32/32' port port='3306' protocol='tcp' accept"
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.42/32' port port='3306' protocol='tcp' accept"
        ;;
    db02)
        # 允许 web01/web02 读 3306，以及 dns01 与网内客户端验证 DNS 从库 53 端口
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.31/32' port port='3306' protocol='tcp' accept"
        firewall-cmd --permanent --add-rich-rule="rule family='ipv4' source address='192.168.100.32/32' port port='3306' protocol='tcp' accept"
        firewall-cmd --permanent --add-port=53/tcp
        firewall-cmd --permanent --add-port=53/udp
        ;;
esac

firewall-cmd --reload
echo "[OK] 节点 ${TARGET_FQDN} 基线初始化完成！请接着执行 scripts/verify_base.sh 核验并留存证据。"
