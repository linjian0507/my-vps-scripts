# my-vps-scripts

🚀 **个人 VPS 部署脚本集合** — 为 RackNerd / 美国便宜 VPS 设计，解决代理节点和 AI 解锁的所有坑。

---

## 📦 包含脚本

| 脚本 | 用途 |
|------|------|
| `setup.sh` | Sing-box + WARP 无冲突整合部署（主脚本） |
| `fix_routing.sh` | WARP 路由牵线——让 Netflix/ChatGPT 自动走 WARP 解锁 |

---

## 🚀 使用方法

### 第一步：安装部署（在 VPS 上执行）

```bash
bash <(curl -sL https://raw.githubusercontent.com/你的用户名/my-vps-scripts/main/setup.sh)
```

> 选择菜单 **1**（一键全新部署），脚本会自动按正确顺序完成所有安装。

---

### 第二步：WARP 路由牵线（Sing-box + WARP 都装完后执行）

```bash
bash <(curl -sL https://raw.githubusercontent.com/你的用户名/my-vps-scripts/main/fix_routing.sh)
```

> 此步骤将 WARP 的解锁能力接入 Sing-box 路由，让 Netflix/ChatGPT 自动走 WARP。

---

## ⚠️ 重要注意事项

### 安装顺序（必须遵守）
```
环境预处理 → Sing-box → WARP → fix_routing.sh
```

**绝对不能颠倒 Sing-box 和 WARP 的安装顺序！**
- 原因：WARP 运行后，VPS 获取到的 IP 变成 Cloudflare IP，导致 Sing-box 脚本无法获取真实 IP 而卡死。

### WARP 安装时必须选 Proxy 模式（`warp c`）
- ✅ 推荐：安装 WARP Linux Client，设置为 **Proxy 模式**（本地 Socks5 代理，默认端口 40000）
- ❌ 禁止：选择 `iptable + dnsmasq` 全局接管（会直接架空 Sing-box，导致代理客户端断连）

---

## 🔧 脚本功能详情

### setup.sh

| 功能 | 详情 |
|------|------|
| 环境预处理 | 自动释放 53 端口（停用 systemd-resolved/dnsmasq）|
| DNS 锁定 | 重置 DNS 为 8.8.8.8/1.1.1.1 并用 `chattr +i` 锁定防覆盖 |
| BBR 加速 | 开启 BBR 拥塞控制 + FQ 队列调度 |
| TCP 优化 | 优化缓冲区参数，适配大带宽长距离传输 |
| 防重复写入 | 多次运行不会重复往 `sysctl.conf` 写入参数 |
| 网络检测 | 自动检测 GitHub/GitLab 连通性并选择最佳下载源 |

### fix_routing.sh

| 功能 | 详情 |
|------|------|
| 自动检测 | 自动获取 WARP Socks5 端口号 |
| 配置备份 | 修改前自动备份配置文件 |
| 双模式支持 | 支持 Sing-box 单文件和多文件两种配置模式 |
| 精确修改 | 使用 Python 精确修改 JSON，不会破坏已有配置 |
| 语法验证 | 修改后自动用 `sing-box check` 验证配置语法 |
| 效果验证 | 自动测试 ChatGPT 解锁状态 |

---

## 📋 常用命令

```bash
# Sing-box 管理
sb              # 打开 Sing-box 管理菜单
sb -n           # 查看节点链接信息
systemctl status sing-box   # 查看运行状态
systemctl restart sing-box  # 重启服务

# WARP 管理
warp            # 打开 WARP 管理菜单

# DNS 维护
chattr -i /etc/resolv.conf  # 临时解锁 DNS 文件（系统维护用）
chattr +i /etc/resolv.conf  # 重新锁定 DNS 文件
```

---

## 🌍 适用环境

- **系统**：Debian 10/11/12、Ubuntu 20.04/22.04/24.04
- **架构**：AMD64、ARM64
- **推荐 VPS**：RackNerd 美国 San Jose 机房（CN2 优化线路）
