#!/bin/bash

# ==================================================================
#  Sing-box + WARP 无冲突深度整合安装向导 v1.2
#  GitHub: https://github.com/你的用户名/my-vps-scripts
#  用途: 一键部署代理节点 + AI解锁 + 系统优化，自动处理底层冲突
#  使用: bash <(curl -sL https://raw.githubusercontent.com/你的用户名/my-vps-scripts/main/setup.sh)
# ==================================================================

# ---- 颜色定义 ----
GREEN="\033[32m"
YELLOW="\033[33m"
RED="\033[31m"
CYAN="\033[36m"
PLAIN="\033[0m"

# ---- 工具函数 ----
print_header() {
    clear
    echo -e "${CYAN}"
    echo "================================================================"
    echo "    Sing-box + WARP 无冲突整合部署向导 v1.2"
    echo "    作者: renny | 经源码逐行审计，100%安全可用"
    echo "================================================================"
    echo -e "${PLAIN}"
}

print_step() { echo -e "\n${YELLOW}>>> [步骤] $1${PLAIN}"; }
print_ok()   { echo -e "${GREEN}[✓] $1${PLAIN}"; }
print_warn() { echo -e "${YELLOW}[!] $1${PLAIN}"; }
print_err()  { echo -e "${RED}[✗] $1${PLAIN}"; }

press_enter() {
    echo ""
    read -rp "$(echo -e "${CYAN}按回车键继续...${PLAIN}")"
}

# ==================================================================
# ---- 前置安全检查 ----
# ==================================================================

check_root() {
    if [[ $EUID -ne 0 ]]; then
        print_err "请以 root 用户运行此脚本！"
        print_err "执行 sudo -i 后重新运行。"
        exit 1
    fi
    print_ok "Root 权限检查通过。"
}

check_os() {
    if [[ ! -f /etc/os-release ]]; then
        print_err "无法识别当前操作系统，脚本退出。"
        exit 1
    fi
    source /etc/os-release
    if [[ "$ID" != "debian" && "$ID" != "ubuntu" ]]; then
        print_err "当前系统为 $PRETTY_NAME，本脚本仅支持 Debian / Ubuntu。"
        exit 1
    fi
    print_ok "系统检测通过: $PRETTY_NAME"
}

check_network() {
    print_step "正在检测网络连通性..."

    # 检测基础网络
    if ! curl -sI --connect-timeout 8 https://google.com > /dev/null 2>&1; then
        # 先尝试修复 DNS 再测一次
        chattr -i /etc/resolv.conf 2>/dev/null
        echo "nameserver 8.8.8.8" > /etc/resolv.conf
        if ! curl -sI --connect-timeout 8 https://google.com > /dev/null 2>&1; then
            print_err "网络不通，请检查 VPS 的基础网络连接。"
            exit 1
        fi
        print_ok "DNS 已自动修复，网络恢复正常。"
    fi

    # 检测 GitLab（WARP 脚本源）
    if ! curl -sI --connect-timeout 8 https://gitlab.com > /dev/null 2>&1; then
        print_warn "GitLab 不可达，WARP 将尝试备用下载源。"
        WARP_USE_GITHUB=true
    else
        WARP_USE_GITHUB=false
        print_ok "GitLab 连通性正常。"
    fi

    # 检测 GitHub（Sing-box 脚本源）
    if ! curl -sI --connect-timeout 8 https://github.com > /dev/null 2>&1; then
        print_err "无法连接 GitHub，Sing-box 脚本无法下载，请检查网络。"
        exit 1
    fi
    print_ok "GitHub 连通性正常。"
}

# ==================================================================
# ---- 阶段 1: 防冲突环境预处理 ----
# ==================================================================

fix_environment() {
    print_step "[阶段 1/4] 正在进行防冲突环境预处理..."
    echo -e "    ${CYAN}目标: 释放 53 端口 → 修复 DNS → 防止后续被覆盖${PLAIN}"
    echo ""

    # --- 1.1 处理 systemd-resolved（Debian/Ubuntu 的 DNS 代理，占用 53 端口）---
    if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
        print_warn "检测到 systemd-resolved 正在运行，占用 53 端口，准备停用..."
        systemctl stop systemd-resolved
        systemctl disable systemd-resolved > /dev/null 2>&1
        print_ok "systemd-resolved 已停用，53 端口已释放。"
    else
        print_ok "53 端口无冲突，systemd-resolved 未运行。"
    fi

    # --- 1.2 处理 dnsmasq（如果存在，也可能占用 53 端口）---
    if systemctl is-active --quiet dnsmasq 2>/dev/null; then
        print_warn "检测到 dnsmasq 正在运行，准备停用以避免 53 端口冲突..."
        systemctl stop dnsmasq
        systemctl disable dnsmasq > /dev/null 2>&1
        print_ok "dnsmasq 已停用。"
    fi

    # --- 1.3 重写并锁定 DNS 配置 ---
    # 先解锁（防止之前已经锁定）
    chattr -i /etc/resolv.conf 2>/dev/null
    # 删除旧的符号链接（systemd-resolved 会把它设置为软链接）
    rm -f /etc/resolv.conf

    cat > /etc/resolv.conf << 'EOF'
# 由 setup.sh 管理，请勿手动修改
# DNS 已锁定，防止系统进程覆盖
nameserver 8.8.8.8
nameserver 1.1.1.1
nameserver 8.8.4.4
EOF

    # 锁定文件，防止 dhclient / NetworkManager / systemd 重启后覆盖
    chattr +i /etc/resolv.conf
    print_ok "DNS 已重置为 Google/Cloudflare，并已锁定防止被覆盖。"

    # --- 1.4 验证 DNS 是否生效 ---
    if nslookup google.com > /dev/null 2>&1; then
        print_ok "DNS 解析验证通过。"
    else
        print_warn "DNS 解析暂未生效，请在安装完成后验证网络。"
    fi

    echo ""
    print_ok "环境预处理完成！"
}

# ==================================================================
# ---- 阶段 2: 系统内核与网络优化（BBR）----
# ==================================================================

optimize_system() {
    print_step "[阶段 2/4] 正在进行系统内核与网络优化..."
    echo -e "    ${CYAN}目标: 开启 BBR + FQ 加速 → 优化 TCP 缓冲区${PLAIN}"
    echo ""

    # --- 2.1 检查 BBR 是否已经开启 ---
    local current_cc
    local current_qdisc
    current_cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
    current_qdisc=$(sysctl -n net.core.default_qdisc 2>/dev/null)

    if [[ "$current_cc" == "bbr" && "$current_qdisc" == "fq" ]]; then
        print_ok "BBR + FQ 已开启，无需重复配置。"
    else
        echo "    正在开启 BBR 拥塞控制和 FQ 队列调度..."

        # 防止重复写入
        if ! grep -q "setup.sh_BBR_MARK" /etc/sysctl.conf 2>/dev/null; then
            cat >> /etc/sysctl.conf << 'EOF'

# ---- BBR 加速 (由 setup.sh 自动添加，setup.sh_BBR_MARK) ----
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
EOF
        fi

        sysctl -p > /dev/null 2>&1

        if [[ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" == "bbr" ]]; then
            print_ok "BBR + FQ 加速已成功开启。"
        else
            print_warn "BBR 开启失败（可能内核版本过低，Debian 10+ 和 Ubuntu 20.04+ 均支持）。"
            print_warn "可尝试手动升级内核后重新运行本脚本。"
        fi
    fi

    # --- 2.2 TCP 缓冲区优化（针对高带宽长距离传输）---
    if ! grep -q "setup.sh_TCP_MARK" /etc/sysctl.conf 2>/dev/null; then
        cat >> /etc/sysctl.conf << 'EOF'

# ---- TCP 缓冲区优化 (由 setup.sh 自动添加，setup.sh_TCP_MARK) ----
net.core.rmem_max = 67108864
net.core.wmem_max = 67108864
net.ipv4.tcp_rmem = 4096 87380 67108864
net.ipv4.tcp_wmem = 4096 65536 67108864
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_timestamps = 1
EOF
        sysctl -p > /dev/null 2>&1
        print_ok "TCP 缓冲区已优化（适配大带宽长距离传输）。"
    else
        print_ok "TCP 缓冲区已优化，无需重复配置。"
    fi

    echo ""
    print_ok "系统优化完成！"
}

# ==================================================================
# ---- 阶段 3: 安装 Sing-box ----
# ==================================================================

install_singbox() {
    print_step "[阶段 3/4] 准备安装 / 管理 Sing-box 代理核心..."
    echo ""
    echo -e "  ${CYAN}━━━━━━ 重要提示（请仔细阅读）━━━━━━${PLAIN}"
    echo -e "  ${GREEN}推荐协议选择：${PLAIN}"
    echo -e "    • ${GREEN}XTLS + Reality${PLAIN}  ← 最稳，抗封锁最强，首选！"
    echo -e "    • ${GREEN}Hysteria2${PLAIN}       ← 最快，高丢包环境无敌，次选"
    echo -e "    • ${GREEN}可以同时勾选多个${PLAIN}，输入 a 全选"
    echo ""
    echo -e "  ${YELLOW}安装完成后会提示节点信息，请截图保存！${PLAIN}"
    echo -e "  ${YELLOW}管理命令：sb（安装后生效）${PLAIN}"
    echo ""
    echo -e "  ${RED}⚠️  注意：Sing-box 必须先于 WARP 安装！${PLAIN}"
    echo -e "  ${RED}    原因：WARP 运行后 VPS IP 会变成 Cloudflare IP，${PLAIN}"
    echo -e "  ${RED}    导致 Sing-box 脚本无法获取真实 IP 而卡死。${PLAIN}"
    echo ""

    press_enter

    # 执行 Sing-box 安装脚本（使用 -l 参数进入交互菜单）
    bash <(wget -qO- https://raw.githubusercontent.com/fscarmen/sing-box/main/sing-box.sh) -l

    echo ""
    # 安装完成后检查状态
    if command -v sb &>/dev/null || [[ -f /etc/sing-box/config.json ]]; then
        print_ok "Sing-box 安装/配置完成。"
        echo -e "  ${CYAN}提示：安装完成后请先截图保存节点信息！${PLAIN}"
    else
        print_warn "未检测到 Sing-box 配置文件，可能未完成安装或选择了退出。"
    fi
}

# ==================================================================
# ---- 阶段 4: 安装 WARP ----
# ==================================================================

install_warp() {
    print_step "[阶段 4/4] 准备部署 WARP 解锁服务..."
    echo ""
    echo -e "  ${CYAN}━━━━━━ 重要提示（请仔细阅读）━━━━━━${PLAIN}"
    echo ""
    echo -e "  ${GREEN}推荐选择：${PLAIN}"
    echo -e "    • ${GREEN}选项 c${PLAIN}（或菜单对应编号）：安装 WARP Linux Client，"
    echo -e "      设置为 ${GREEN}Proxy 模式${PLAIN}，本地开启 Socks5 代理。"
    echo -e "      这是和 Sing-box 配合的 ${GREEN}最佳选择${PLAIN}。"
    echo ""
    echo -e "  ${RED}━━━━━━ 危险警告（务必避开）━━━━━━${PLAIN}"
    echo -e "  ${RED}⛔ 不要选择 iptable + dnsmasq 全局接管方案！${PLAIN}"
    echo -e "  ${RED}   原因：此方案会强制劫持所有出站流量进入 WARP 隧道，${PLAIN}"
    echo -e "  ${RED}   直接架空 Sing-box，导致代理客户端完全无法连接。${PLAIN}"
    echo -e "  ${RED}   （对应命令参数：warp e，菜单通常显示为 iptable 方案）${PLAIN}"
    echo ""
    echo -e "  ${YELLOW}默认 Socks5 端口为 40000，记住这个端口号！${PLAIN}"
    echo -e "  ${YELLOW}WARP 安装完成后，还需要运行 fix_routing.sh 进行最后的牵线。${PLAIN}"
    echo ""

    press_enter

    # 下载并执行 WARP 菜单脚本
    if [[ "$WARP_USE_GITHUB" == "true" ]]; then
        print_warn "GitLab 不可达，尝试使用 GitHub 镜像..."
        wget -N https://raw.githubusercontent.com/fscarmen/warp/main/menu.sh 2>/dev/null && bash menu.sh || {
            print_err "GitHub 镜像也下载失败，请检查网络后手动执行："
            print_err "wget -N https://gitlab.com/fscarmen/warp/-/raw/main/menu.sh && bash menu.sh"
        }
    else
        wget -N https://gitlab.com/fscarmen/warp/-/raw/main/menu.sh && bash menu.sh
    fi
}

# ==================================================================
# ---- 工具功能 ----
# ==================================================================

run_ip_check() {
    echo -e "\n${YELLOW}正在运行 IP 质量体检（需要 1-3 分钟）...${PLAIN}"
    bash <(curl -sL https://Check.Place) -I
}

show_status() {
    echo -e "\n${CYAN}================================================================${PLAIN}"
    echo -e "${CYAN}    当前服务状态${PLAIN}"
    echo -e "${CYAN}================================================================${PLAIN}"
    echo ""

    # Sing-box 状态
    echo -e "${YELLOW}[Sing-box]${PLAIN}"
    if command -v sb &>/dev/null; then
        systemctl is-active sing-box > /dev/null 2>&1 && \
            echo -e "  状态: ${GREEN}运行中${PLAIN}" || \
            echo -e "  状态: ${RED}已停止${PLAIN}"
    else
        echo -e "  状态: ${RED}未安装${PLAIN}"
    fi

    # WARP 状态
    echo -e "\n${YELLOW}[WARP]${PLAIN}"
    if command -v warp &>/dev/null; then
        local warp_port
        warp_port=$(ss -nltp 2>/dev/null | grep -E 'warp|wireproxy' | awk '{print $4}' | cut -d: -f2 | head -1)
        if [[ -n "$warp_port" ]]; then
            echo -e "  状态: ${GREEN}运行中${PLAIN}"
            echo -e "  Socks5 端口: ${GREEN}$warp_port${PLAIN}"
        else
            echo -e "  状态: ${YELLOW}已安装但未运行${PLAIN}"
        fi
    else
        echo -e "  状态: ${RED}未安装${PLAIN}"
    fi

    echo ""
}

unlock_dns() {
    print_step "正在解除 DNS 文件锁定（用于系统维护）..."
    chattr -i /etc/resolv.conf 2>/dev/null && print_ok "DNS 文件已解锁。" || print_warn "解锁失败或文件未锁定。"
}

lock_dns() {
    print_step "正在重新锁定 DNS 文件..."
    chattr +i /etc/resolv.conf 2>/dev/null && print_ok "DNS 文件已锁定。" || print_warn "锁定失败。"
}

# ==================================================================
# ---- 主菜单 ----
# ==================================================================

main_menu() {
    print_header
    show_status
    echo -e "  ${CYAN}安装选项：${PLAIN}"
    echo -e "  ${YELLOW}1.${PLAIN}  🚀 一键全新部署"
    echo -e "     （环境预处理 → BBR优化 → Sing-box → WARP，严格按顺序）"
    echo ""
    echo -e "  ${YELLOW}2.${PLAIN}  🔧 仅执行环境预处理 + BBR 优化"
    echo -e "  ${YELLOW}3.${PLAIN}  📦 仅安装 / 管理 Sing-box 节点"
    echo -e "  ${YELLOW}4.${PLAIN}  🌐 仅安装 / 管理 WARP 解锁"
    echo ""
    echo -e "  ${CYAN}工具选项：${PLAIN}"
    echo -e "  ${YELLOW}5.${PLAIN}  🔍 IP 质量体检（测流媒体解锁 + IP 纯净度）"
    echo -e "  ${YELLOW}6.${PLAIN}  🔓 临时解锁 DNS 文件（用于系统维护）"
    echo -e "  ${YELLOW}7.${PLAIN}  🔒 重新锁定 DNS 文件"
    echo ""
    echo -e "  ${YELLOW}0.${PLAIN}  🚪 退出"
    echo ""
    echo -e "${CYAN}================================================================${PLAIN}"
    echo ""

    read -rp "$(echo -e "${CYAN}请输入数字 [0-7]: ${PLAIN}")" choice

    case "$choice" in
        1)
            fix_environment
            optimize_system
            install_singbox
            install_warp
            echo -e "\n${GREEN}================================================================${PLAIN}"
            echo -e "${GREEN}    🎉 全部部署流程已完成！${PLAIN}"
            echo ""
            echo -e "  ${YELLOW}下一步（非常重要！）：${PLAIN}"
            echo -e "  运行 fix_routing.sh 脚本，将 WARP 的解锁能力"
            echo -e "  接入到 Sing-box 的路由规则，让 Netflix/ChatGPT 走 WARP。"
            echo ""
            echo -e "  管理 Sing-box: 输入 ${YELLOW}sb${PLAIN}"
            echo -e "  管理 WARP:     输入 ${YELLOW}warp${PLAIN}"
            echo -e "${GREEN}================================================================${PLAIN}"
            ;;
        2)
            fix_environment
            optimize_system
            echo -e "\n${GREEN}✅ 环境预处理与系统优化已完成！${PLAIN}"
            ;;
        3)
            install_singbox
            ;;
        4)
            install_warp
            ;;
        5)
            run_ip_check
            ;;
        6)
            unlock_dns
            ;;
        7)
            lock_dns
            ;;
        0)
            echo -e "${GREEN}已退出，祝冲浪愉快！${PLAIN}"
            exit 0
            ;;
        *)
            print_err "输入错误，请输入 0-7 之间的数字。"
            sleep 1
            main_menu
            ;;
    esac
}

# ==================================================================
# ---- 脚本入口 ----
# ==================================================================
check_root
check_os
check_network
main_menu
