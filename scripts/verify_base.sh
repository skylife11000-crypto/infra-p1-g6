#!/usr/bin/env bash
# ==============================================================================
# infra-p1 全节点基线核验脚本（符合指导书“主机名+时间戳同屏”证据规范）
# 用法：bash scripts/verify_base.sh | tee /tmp/verify_$(hostname -s).txt
# ==============================================================================

set -u

echo "============================================================"
echo "HOSTNAME : $(hostnamectl --static 2>/dev/null || hostname)"
echo "TIMESTAMP: $(date '+%F %T %Z')"
echo "OS       : $(cat /etc/openEuler-release 2>/dev/null || cat /etc/os-release | grep PRETTY_NAME)"
echo "KERNEL   : $(uname -r)"
echo "SELINUX  : $(getenforce 2>/dev/null || echo unknown)"
echo "============================================================"

echo -e "\n--- [1] 网络与默认路由 ---"
ip -br addr
ip route | grep default || echo "[FAIL] 未找到默认路由"

echo -e "\n--- [2] /etc/hosts 规划条目 ---"
grep -E '192\.168\.100\.' /etc/hosts || echo "[FAIL] /etc/hosts 缺少规划条目"

echo -e "\n--- [3] 运维账号 ops 与 SSH 加固 ---"
id ops 2>&1 || echo "[FAIL] ops 账号不存在"
sudo -n true 2>/dev/null && echo "sudo_nopass: yes" || echo "sudo_nopass: password_required"
if command -v sshd &>/dev/null; then
    sshd -T 2>/dev/null | grep -iE '^(permitrootlogin|passwordauthentication|pubkeyauthentication) ' || echo "[WARN] 需要 root/sudo 权限运行 sshd -T"
fi

echo -e "\n--- [4] chronyd 时间同步状态 (要求偏差 <= 1s) ---"
systemctl is-active chronyd || echo "[FAIL] chronyd 未运行"
chronyc tracking 2>&1 || true
chronyc sources -v 2>&1 || true

echo -e "\n--- [5] 离线本地 YUM 源校验 (严禁存在公网源) ---"
ls -la /etc/yum.repos.d/*.repo 2>&1 || true
grep -iE '^(name|baseurl|metalink|mirrorlist)=' /etc/yum.repos.d/*.repo 2>&1 || true
if grep -qiE 'https?://(repo\.openeuler\.org|mirrors\.)' /etc/yum.repos.d/*.repo 2>/dev/null; then
    echo "[FAIL] 检测到公网源配置，请立即移至 /etc/yum.repos.d/bak/！"
else
    echo "[OK] 未检测到公网源 URL"
fi
dnf repolist 2>&1 || true

echo -e "\n--- [6] 防火墙状态与放行策略 ---"
systemctl is-active firewalld || echo "[FAIL] firewalld 未运行"
firewall-cmd --list-all 2>&1 || echo "[WARN] 需要 root/sudo 权限查看 firewall-cmd"

echo -e "\n--- [7] 已安装关键软件小版本（用于回填 02 环境规划表）---"
for pkg in bind nginx keepalived php-fpm mysql-server chrony rsyslog prometheus; do
    if rpm -q "${pkg}" &>/dev/null; then
        rpm -q "${pkg}"
    fi
done

echo -e "\n==================== 核验结束 $(date '+%F %T') ===================="
