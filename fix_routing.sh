#!/bin/bash

# ==================================================================
#  Sing-box + WARP 路由牵线修复脚本 (fix_routing.sh) v1.2
#  用途: 将 WARP 的解锁能力接入 Sing-box，解决谷歌验证码和 AI 解锁
#  兼容性: 完美适配 Sing-box 1.12.0+ (移除了已弃用的 geosite)
# ==================================================================

GREEN="\033[32m"
YELLOW="\033[33m"
RED="\033[31m"
CYAN="\033[36m"
PLAIN="\033[0m"

print_ok()   { echo -e "${GREEN}[✓] $1${PLAIN}"; }
print_warn() { echo -e "${YELLOW}[!] $1${PLAIN}"; }
print_err()  { echo -e "${RED}[✗] $1${PLAIN}"; }
print_step() { echo -e "\n${YELLOW}>>> [步骤] $1${PLAIN}"; }

# ---- 前置检查 ----
check_root() {
    [[ $EUID -ne 0 ]] && print_err "请以 root 用户运行此脚本！" && exit 1
}

SINGBOX_CONFIG="/etc/sing-box/config.json"
SINGBOX_CONF_DIR="/etc/sing-box/conf"

check_singbox() {
    if [[ ! -f "$SINGBOX_CONFIG" ]] && [[ ! -d "$SINGBOX_CONF_DIR" ]]; then
        print_err "未找到 Sing-box 配置文件，请确认 Sing-box 已安装！"
        exit 1
    fi
}

check_warp() {
    WARP_PORT=$(ss -nltp 2>/dev/null | grep -E '"warp-svc"|wireproxy' | awk '{print $4}' | cut -d: -f2 | head -1)
    if [[ -z "$WARP_PORT" ]]; then
        print_err "未检测到 WARP Socks5 代理端口！请确保 WARP 已处于 Proxy 模式。"
        exit 1
    fi
    print_ok "检测到 WARP 端口: $WARP_PORT"
}

# ---- 核心功能 ----
detect_config_mode() {
    if [[ -d "$SINGBOX_CONF_DIR" ]] && ls "$SINGBOX_CONF_DIR"/*.json &>/dev/null; then
        CONFIG_MODE="multi"
    else
        CONFIG_MODE="single"
    fi
}

patch_multi_config() {
    # 写入出站文件
    local OUTBOUND_FILE="${SINGBOX_CONF_DIR}/99-warp-outbound.json"
    cat > "$OUTBOUND_FILE" << EOF
{
  "outbounds": [
    {
      "type": "socks",
      "tag": "WARP-Unlock",
      "server": "127.0.0.1",
      "server_port": ${WARP_PORT},
      "version": "5"
    }
  ]
}
EOF
    
    # 写入分流规则文件 (使用兼容新版 Sing-box 的 domain 方式)
    local ROUTE_FILE="${SINGBOX_CONF_DIR}/98-warp-routes.json"
    cat > "$ROUTE_FILE" << EOF
{
  "route": {
    "rules": [
      {
        "domain": [
          "google.com",
          "google.hk",
          "google.tw",
          "netflix.com",
          "netflix.net",
          "nflximg.net",
          "openai.com",
          "chatgpt.com",
          "youtube.com",
          "googlevideo.com",
          "disneyplus.com"
        ],
        "outbound": "WARP-Unlock"
      }
    ]
  }
}
EOF
    print_ok "WARP 路由分流已写入（多文件模式，兼容新版内核）。"
}

patch_single_config() {
    python3 << PYEOF
import json
import sys

try:
    with open("${SINGBOX_CONFIG}", 'r') as f:
        config = json.load(f)
    
    # 添加出站
    warp_outbound = {"type": "socks", "tag": "WARP-Unlock", "server": "127.0.0.1", "server_port": ${WARP_PORT}}
    if "outbounds" not in config: config["outbounds"] = []
    if not any(o.get("tag") == "WARP-Unlock" for o in config["outbounds"]):
        config["outbounds"].append(warp_outbound)

    # 添加路由规则 (使用兼容新版 Sing-box 的 domain 方式)
    warp_rule = {
        "domain": [
            "google.com", "google.hk", "google.tw", 
            "netflix.com", "netflix.net", "nflximg.net", 
            "openai.com", "chatgpt.com", 
            "youtube.com", "googlevideo.com", "disneyplus.com"
        ], 
        "outbound": "WARP-Unlock"
    }
    if "route" not in config: config["route"] = {"rules": []}
    if not any(r.get("outbound") == "WARP-Unlock" for r in config["route"]["rules"]):
        config["route"]["rules"].insert(0, warp_rule)

    with open("${SINGBOX_CONFIG}", 'w') as f:
        json.dump(config, f, indent=2)
    print("OK")
except Exception as e:
    print(e)
    sys.exit(1)
PYEOF
}

# ---- 执行 ----
check_root
check_singbox
check_warp
detect_config_mode
if [[ "$CONFIG_MODE" == "multi" ]]; then
    patch_multi_config
else
    patch_single_config
fi

systemctl restart sing-box
print_ok "配置已更新并重启！谷歌搜索现在将通过 WARP 解锁，跳过验证码！"
