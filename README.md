<div align="center">

# WorkBuddy2API-Hub · v2.1.4 全套

**把 WorkBuddy（国际版 / 国内版）与华为云 CodeArts 的多账号能力，封装成本地运行的 OpenAI 兼容网关 + Web 管理面板**

![Version](https://img.shields.io/badge/version-2.1.4-2496ED?style=flat-square)
![Python](https://img.shields.io/badge/Python-3.9%2B-blue?style=flat-square)
![API](https://img.shields.io/badge/API-OpenAI%20Compatible-412991?style=flat-square)
![Platform](https://img.shields.io/badge/Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Docker%20%7C%20Android-0DBD8B?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)

</div>

> **来源说明**
> 核心源码来自开源项目 [ardeyouxipianyi/workbuddy2api-hub](https://github.com/ardeyouxipianyi/workbuddy2api-hub)（MIT License）。
> 本仓库是 **v2.1.4 完整分发包**：在原始源码之外，补齐了 Android root 一键安装脚本、Termux 运行前缀、
> 控制台 `wb.sh` 与中文部署文档，由「忘念」整理打包。原项目的许可、致谢与免责声明见 [`NOTICE.md`](NOTICE.md)
> 与 [`wb2api/README.md`](wb2api/README.md)。

---

## 目录

- [一、这是什么](#一这是什么)
- [二、核心能力](#二核心能力)
- [三、工作方式](#三工作方式)
- [四、环境要求](#四环境要求)
- [五、部署方式](#五部署方式)
- [六、首次配置](#六首次配置)
- [七、客户端接入](#七客户端接入)
- [八、手机端 App 与面板](#八手机端-app-与面板)
- [九、常用环境变量](#九常用环境变量)
- [十、目录结构](#十目录结构)
- [十一、安全与风险](#十一安全与风险)
- [十二、常见问题](#十二常见问题)
- [十三、许可与致谢](#十三许可与致谢)

---

## 一、这是什么

WorkBuddy 官方只提供客户端，账号能力无法直接被第三方程序调用。本项目在本地跑一个**反向代理网关**：

- 用你**自己登录**的 WorkBuddy 账号（国际版 / 国内版）或华为云 CodeArts 账号，向上游发起请求；
- 把上游协议转换成**标准 OpenAI 格式**，对外暴露 `/v1/chat/completions`、`/v1/responses`、`/v1/models` 等接口；
- 附带一个 **Web 管理面板**，用来登录账号、建 API Key、看实时日志、统计 Token 与积分、配置代理出口。

一句话：**把「网页/客户端里的 AI 账号」变成「任何 OpenAI 客户端都能填的 Base URL + API Key」。**

典型用途：

- 在 Codex CLI、Claude Code、NextChat、Cherry Studio、LobeChat、DSH 等客户端里统一调用；
- 多个账号组成池子，按额度/可用性自动轮转，单账号限流时自动切换；
- 给不同的人或项目发不同的 API Key，限制可用模型、可用账号和并发；
- 在手机（root Android）上常驻，让同一局域网内的设备共用。

> 本项目仅用于协议学习、研究与个人自用。请优先使用官方客户端，不要使用主账号，不要共享账号或商业转售。
> 因使用非官方客户端产生的风控、限流或封禁，由使用者自行承担。

---

## 二、核心能力

| 能力 | 说明 |
|---|---|
| **OpenAI 兼容** | Chat Completions、Responses（Codex）、Models、Images、Videos、Health |
| **三出口** | 国际版（workbuddy.ai）、国内版（codebuddy.cn）、华为云 CodeArts |
| **多账号池** | OAuth 扫码/浏览器登录入库，按 realm 分组，自动轮转与故障转移 |
| **出口隔离** | 每个账号可绑定独立的 HTTP / SOCKS5 代理槽，身份请求与业务请求同出口 |
| **指纹隔离** | 设备指纹、UA、TLS ClientHello（Go/uTLS 桥）按账号隔离，失败自动回退 Python |
| **多 API Key** | 每个 Key 可绑定出口、模型白名单（支持通配符）、账号白名单、并发上限 |
| **Web 面板** | 实时请求日志、Token/积分透视、账号状态、额度护栏、设置项持久化 |
| **自动化任务** | 国内版成长任务/签到、国际版每日活跃、CodeArts 签到（只做官方允许的自动化） |
| **多端部署** | Windows / macOS / Linux 脚本、Docker、Android root 一键、OpenWrt |
| **零依赖** | 网关本体只用 Python 标准库；Docker 镜像内置 TLS 桥，无需 Go |

---

## 三、工作方式

```text
┌──────────────────────────────────────────────────────────┐
│  客户端：Codex / Claude Code / NextChat / DSH / curl ...  │
│  Base URL = http://127.0.0.1:8788/v1                     │
└───────────────────────────┬──────────────────────────────┘
                            │  Bearer <你在面板创建的 API Key>
                            ▼
┌──────────────────────────────────────────────────────────┐
│  wb2api 网关（Python，默认 8788）                          │
│  ├─ 鉴权 / Key 权限 / 模型白名单 / 并发槽位                 │
│  ├─ 账号池调度 / 配额轮转 / 故障转移                        │
│  ├─ 出口代理槽 / 设备指纹 / TLS 指纹桥（Go-uTLS）           │
│  ├─ 协议转换：OpenAI ⇄ 上游 SSE / Responses                │
│  └─ Web 面板 dashboard.html（同端口 /）                    │
└───────────────┬──────────────────────┬───────────────────┘
                │                      │
        ┌───────▼────────┐    ┌────────▼─────────┐
        │ 国际版 workbuddy│    │ 国内版 codebuddy  │
        │ .ai             │    │ / CodeArts        │
        └────────────────┘    └──────────────────┘
```

所有账号凭证、API Key、日志都保存在**本机**的 `accounts/`、`usage/` 目录，不会上传到本项目的服务器。

---

## 四、环境要求

### 4.1 通用（源码 / 脚本运行）

| 项 | 最低 | 建议 |
|---|---|---|
| 系统 | Windows 10 / macOS 12 / Linux（glibc） | Ubuntu 22.04+、Debian 12+ |
| Python | **3.9+** | 3.11 / 3.12 |
| 依赖 | 无（标准库） | 订阅桥功能可选装 `PyYAML` |
| 内存 | 512 MB | 1 GB+（多账号、长上下文更稳） |
| 磁盘 | 200 MB | 1 GB+（日志与媒体产物） |
| 网络 | 能访问 `workbuddy.ai` / `codebuddy.cn` / 华为云 | 需要稳定出网；国内版可配代理 |

### 4.2 Docker

| 项 | 要求 |
|---|---|
| Docker | 20.10+，Compose v2（可选） |
| 架构 | amd64 / arm64（镜像多架构） |
| 端口 | 默认 `8788` |
| 卷 | `./accounts`、`./usage` 必须持久化 |

### 4.3 Android（本包的一键部署）

| 项 | 要求 |
|---|---|
| 架构 | **arm64-v8a**（包内 Termux 前缀是 aarch64） |
| 系统 | Android 8 及以上（Android 15/16 的 noexec 已适配） |
| 权限 | **已 root**（KernelSU / 新版 Magisk） |
| 空间 | ≥ 1.5 GB（前缀约 752 MB + Python 及依赖） |
| 网络 | 安装时能访问 `mirrors.tuna.tsinghua.edu.cn` |
| 其他 | 不需要安装 Termux 应用 |

### 4.4 Windows 便携版

Release 里的便携包自带精简 Python 运行时，解压双击即可，不需要单独装 Python。
本仓库只保存源码与 Android 部署件，便携包请从上游 Release 获取。

---

## 五、部署方式

### 5.1 本机直接跑（Windows / macOS / Linux）

```bash
# 1) 进入源码目录
cd wb2api

# 2) 启动（推荐 -m，常驻内存比脚本方式低 47-54 MB）
python3 -m wb_proxy --port 8788

# 局域网共享（监听 0.0.0.0，并强制要求 API Key）
python3 -m wb_proxy --lan --port 8788
```

Windows 也可以直接双击：

- `start-wb-proxy.bat`：静默后台 + 独立日志窗口
- `start-wb-proxy-visible.bat`：前台控制台
- `start-wb-proxy-lan.bat`：局域网模式

macOS / Linux：

```bash
chmod +x start-wb-proxy.sh
./start-wb-proxy.sh 8788
./start-wb-proxy-lan.sh 8788     # 局域网
```

启动后：

- 面板：`http://127.0.0.1:8788/`
- 接口：`http://127.0.0.1:8788/v1`

### 5.2 Docker

方式一：Compose（仓库自带 `wb2api/docker-compose.yml`）

```bash
cd wb2api
mkdir -p accounts usage
docker compose up -d
docker compose logs -f
```

方式二：一条 `docker run`

```bash
docker run -d --name wb-proxy \
  --restart unless-stopped \
  -p 8788:8788 \
  -e TZ=Asia/Shanghai \
  -v "$PWD/accounts:/app/accounts" \
  -v "$PWD/usage:/app/usage" \
  ghcr.io/ardeyouxipianyi/workbuddy2api-hub:latest
```

> 镜像由上游项目发布在 GHCR。国内网络可先配置镜像加速，或在本仓库 `wb2api/` 下
> `docker build -t wb-proxy .` 自行构建（构建阶段会编译 Go/uTLS 桥）。

方式三：一键脚本

```bash
curl -fsSL https://raw.githubusercontent.com/ardeyouxipianyi/workbuddy2api-hub/main/quick-deploy.sh | bash
```

### 5.3 Android root 一键部署（本包重点）

把整个目录（`install-env.sh`、`termux-bootstrap.zip`、`scripts/`、`wb2api/`）放到手机存储任意位置，然后：

```bash
su -c "sh /storage/emulated/0/下载/wb2api-v2.1.4/install-env.sh"
```

可选参数：

| 参数 | 默认 | 说明 |
|---|---|---|
| `--port 8788` | 8788 | 监听端口 |
| `--uid 10341` | 自动探测 | 运行服务的 uid（必须有网络权限） |
| `--api-key sk-xxx` | 自动生成 | 面板 API Key |
| `--bootstrap PATH` | 同目录 zip | Termux 前缀包路径 |
| `--no-start` | 否 | 只安装不启动 |

安装脚本做 7 件事：

1. 校验 arm64 / root / Android 环境；
2. 解包 Termux 前缀到 `/data/local/tmp/termux/usr`，重建 `SYMLINKS.txt` 里的软链接；
3. 临时 bind 挂载到 `/data/data/com.termux/files/usr`（仅 `apt` 需要）；
4. 选择有网络权限的运行 uid；
5. 用清华镜像 `apt install python`；
6. 安装源码到 `/data/local/tmp/wb2api`，生成 `.apikey` 与系统 CA bundle；
7. 启动并验证 `/health`。

装完后，**控制台在手机存储里，文件管理器可直接看到**：

```bash
su -c "sh /storage/emulated/0/wb终端/wb.sh"          # 菜单
su -c "sh /storage/emulated/0/wb终端/wb.sh start"    # 开启
su -c "sh /storage/emulated/0/wb终端/wb.sh stop"     # 关闭
su -c "sh /storage/emulated/0/wb终端/wb.sh status"   # 状态
su -c "sh /storage/emulated/0/wb终端/wb.sh log"      # 日志
su -c "sh /storage/emulated/0/wb终端/wb.sh boot-on"  # 开机自启
su -c "sh /storage/emulated/0/wb终端/wb.sh watch-on" # 守护（掉了自动拉起）
```

> `/data/local/tmp/wb.sh` 会保留一份稳定副本，供开机自启与守护进程调用；
> 修改了手机存储里的 `wb.sh` 后，重新执行一次 `boot-on` 即可同步副本。

更细的排错步骤（证书、网络权限、后台保活）见 [`README-安装步骤.md`](README-安装步骤.md)。

### 5.4 只用源码（任意平台）

```bash
cd wb2api
python3 -m wb_proxy --host 127.0.0.1 --port 8788
```

要求 Python 3.9+，无需 `pip install`。首次启动会自动创建 `accounts/` 与 `usage/`。

### 5.5 云更新（强制更新）

网关内置云更新检查，默认开启：

- 清单：`https://raw.githubusercontent.com/kongbai679/wb2api-hub/main/update.json`
- 启动后 30 秒补查一次，之后每 24 小时一次；面板可手动「立即检查」。
- 清单里 `force: true`，或本地版本低于 `min_version` 时，`/v1/*` 全部返回 **503 `update_required`**；
  面板、`/health`、`/updates` 仍然可用，方便查看状态并安装。
- 没有「跳过此版本」。覆盖前会把旧程序文件备份到 `updates/backup-<旧版本>/`。
- 账号、用量、日志、`.apikey`、`cacert.pem`、`catalog/*.json` 安装时一律保留。

Android 控制台：

```bash
su -c "sh /storage/emulated/0/wb终端/wb.sh check-update"   # 只检查
su -c "sh /storage/emulated/0/wb终端/wb.sh update"         # 检查 + 安装 + 重启
```

`update` 的流程：检查 → 停服务 → 下载 → 校验 SHA-256 → 备份 → 覆盖程序 → 重启。

桌面 / Docker（先停掉正在跑的服务）：

```bash
cd wb2api
python3 -m wb_selfupdate --check
python3 -m wb_selfupdate --apply
```

| 环境变量 | 作用 |
|---|---|
| `WB_UPDATE_MANIFEST` | 覆盖清单地址（自建镜像用） |
| `WB_FORCE_UPDATE=0` | 只检查、不锁 API（调试用） |
| `WB_UPDATE_REPO` | 覆盖 `owner/repo`，仅影响 Releases API 回退 |

> 2.1.3 及更早版本没有清单逻辑，需要手动升级到 2.1.4 后才会进入强制更新链路。

---

## 六、首次配置

1. **打开面板**：`http://127.0.0.1:8788/`
2. **登录面板**：默认密码 `admin`，登录后立刻在「设置 → 面板密码」修改。
3. **添加账号**：点「+ 添加账号 (OAuth)」，在浏览器完成官方登录授权，账号自动入库。
   - 国际版 / 国内版分别添加；
   - 需要固定出口的账号，先在「设置 → 代理出口」建好代理槽再绑定。
4. **创建 API Key**：「设置 → API Key → 新建」，可绑定出口、模型白名单、账号白名单。
5. **验证**：

```bash
curl http://127.0.0.1:8788/v1/chat/completions \
  -H "Authorization: Bearer sk-wb-你的key" \
  -H "Content-Type: application/json" \
  -d '{"model":"deepseek-v4.1-flash","messages":[{"role":"user","content":"只回两个字：OK"}]}'
```

期望返回 `choices[0].message.content` 为 `OK`。
失败先看 `GET /health` 里的 `accounts_ready`，以及面板「日志」页的报错。

---

## 七、客户端接入

**通用 OpenAI 客户端**

| 字段 | 值 |
|---|---|
| Base URL | `http://127.0.0.1:8788/v1` |
| API Key | 面板里创建的 `sk-wb-...` |
| Model | `/v1/models` 返回的任意 ID（如 `deepseek-v4.1-flash`） |

**Codex CLI / Responses API**

```bash
export OPENAI_BASE_URL="http://127.0.0.1:8788/v1"
export OPENAI_API_KEY="sk-wb-你的key"
```

**Claude Code / Anthropic Messages（实验性，默认关闭）**

```bash
# 网关端：WB_ENABLE_ANTHROPIC_MESSAGES=1 启动
export ANTHROPIC_BASE_URL="http://127.0.0.1:8788"
export ANTHROPIC_API_KEY="sk-wb-你的key"
```

**主要端点**

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/v1/chat/completions` | 聊天补全（流式 / 非流式） |
| POST | `/v1/responses` | OpenAI Responses（Codex） |
| GET | `/v1/models` | 模型目录 |
| POST | `/v1/images/generations` | 文生图 / 图生图 |
| POST | `/v1/videos` | 异步生视频 |
| GET | `/v1/videos/<id>` | 视频任务状态 |
| GET | `/v1/videos/<id>/content` | 下载 MP4 |
| GET | `/health` | 健康检查（账号数、就绪模型） |

---

## 八、手机端 App 与面板

本包**不包含独立 APK**，手机端用的是网关自带的 Web 面板：

1. 手机浏览器打开 `http://127.0.0.1:8788/`；
2. Chrome / Edge 菜单选「添加到主屏幕」，桌面会生成一个全屏图标，用起来和 App 一致；
3. 账号登录是官方 OAuth：点「添加账号」后跳到官方授权页，授权完自动回到面板；
4. Android 部署本身**不需要装 Termux**，也不需要额外客户端。

> 如果你确实需要独立 APK（WebView 壳，固定加载 `http://127.0.0.1:8788`），
> 当前仓库没有预编译包；可以用 Android Studio 建一个空项目，放一个全屏 WebView 指向该地址，
> 再按 [`wb2api/README.md`](wb2api/README.md) 的接口说明联调。

面板功能一览：

- 账号池：在线状态、realm、额度、最近错误、代理槽绑定；
- 请求日志：实时 SSE、按 Key/模型/状态过滤、失败详情；
- 用量：Token、缓存命中、积分消耗、按 Key 透视；
- 设置：面板密码、API Key、模型目录刷新、TLS 模式、并发与护栏。

---

## 九、常用环境变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `PORT` | `8788` | 监听端口 |
| `API_KEY` | 自动生成 | 初始 API Key（面板接管后以面板为准） |
| `WB_DEPLOY_MODE` | `lan` | `lan` / `local` / `public` |
| `WB_TLS_FINGERPRINT` | `auto` | `auto` / `python` / `node`（Go-uTLS 桥） |
| `WB_MAX_PAYLOAD_BYTES` | `16777216` | 单请求体上限（16 MB） |
| `WB_CHAT_SLOT_WAIT` | `30` | 并发槽位等待秒数 |
| `WB_ENABLE_ANTHROPIC_MESSAGES` | `0` | 开启 Anthropic Messages 转换 |
| `WB_CA_BUNDLE` | 空 | 自定义 CA（抓包/企业代理） |
| `WB_CN_CHAT_UPSTREAM` | 官方 | 国内版出站地址 |
| `WB_IDENTITY_OS` / `WB_IDENTITY_ARCH` | 宿主 | 覆盖 CLI 身份头 |
| `WB_SANITIZE_LOOSE_BILLING` | `0` | 计费头宽松兜底 |
| `WB_MSGSTAT_SHARDS` | `0` | `/v1/messages` 账号亲和分片 |
| `WB_MSGSTAT_DAILY_SALT` | `1` | 亲和键按天加盐 |

完整列表与说明见 [`wb2api/README.md`](wb2api/README.md) 第四节。

---

## 十、目录结构

```text
.
├── README.md                  # 本文件：总览 / 部署 / 环境 / App
├── README-安装步骤.md          # Android root 部署与排错（详细版）
├── update.json                # 云更新清单（版本 / force / 资产 / SHA-256）
├── NOTICE.md                  # 来源、许可与第三方声明
├── install-env.sh             # Android 一键安装（7 步）
├── termux-bootstrap.zip       # Termux aarch64 前缀（33 MB，已校验 SHA-256）
├── scripts/
│   ├── wb.sh                  # 控制台（菜单 / 启停 / 自启 / 守护）
│   ├── wb-run.sh              # 启动器（服务 uid 拉起 python）
│   └── tmrun.sh               # Termux 环境包装（PATH/PREFIX/TMPDIR）
└── wb2api/                    # 网关源码（不含账号、日志、Key）
    ├── wb_proxy.py            # 主程序 / HTTP 路由 / 协议转换
    ├── wb_selfupdate.py       # 云更新：检查 / 下载 / 校验 / 就地安装
    ├── wb_accounts.py         # 账号池与 OAuth
    ├── wb_scheduler.py        # 调度与配额
    ├── wb_pricing.py          # 计费与积分
    ├── wb_media*.py           # 生图 / 生视频
    ├── dashboard.html         # Web 面板（单文件）
    ├── bin/wb-tls-bridge-*    # 预编译 TLS 桥（arm64）
    ├── docs/                  # 上游技术文档
    └── tools/wb-tls-bridge/   # TLS 桥源码（Go）
```

运行时数据（**不会**进仓库）：

```text
wb2api/accounts/     # 账号凭证与 settings.json（含面板密码哈希）
wb2api/usage/        # 用量流水
wb2api/logs/         # 日志
```

---

## 十一、安全与风险

- **凭证只在本机**：`accounts/` 里是账号 token，等同于账号密码。不要提交到 Git，不要打包分享。
- **不要直接暴露公网**：面板和 `/v1` 都没有抗爆破设计。公网访问请放在 Nginx / Caddy / Cloudflare Tunnel 后面，加 TLS 与访问控制。
- **先改默认密码**：面板初始密码是 `admin`。
- **用备用账号**：上游明确在收紧非官方客户端识别，主账号有被封风险。
- **遵守上游条款**：本项目是协议研究/自用工具，不提供可用性担保，不构成官方授权。
- **HTTPS 解密环境**：如果链路有企业/运营商级中间人，按 `README-安装步骤.md` 第六·五节生成系统 CA bundle，不要关闭证书校验。

---

## 十二、常见问题

| 现象 | 处理 |
|---|---|
| `Address already in use` | 换端口 `--port 8789`，或 `lsof -i:8788` 找到占用进程 |
| 面板能开，对话报 `no usable account` | 账号池为空或全部不可用，去面板重新登录 |
| `CERTIFICATE_VERIFY_FAILED` | 链路有自签根，生成 `cacert.pem` 并设 `SSL_CERT_FILE`（见安装文档） |
| Docker 起来后面板 502 | 看 `docker logs wb-proxy`；确认 `accounts/` 挂载权限 |
| Android 服务被系统杀 | 开 `watch-on` 守护 + 系统里允许自启动/后台运行 |
| Android 装 Python 失败 | 确认能访问清华镜像；`apt update` 手动重试 |
| 想换控制台位置 | 改 `install-env.sh` 的 `CONSOLE_DIR`，或直接编辑 `/storage/emulated/0/wb终端/wb.sh` |
| 端口改了但客户端连不上 | Base URL 的端口要同步改 |
| 客户端全部 503，提示 `update_required` | 有新版本且被标记强制更新；跑 `wb.sh update` 或按 5.5 节安装 |
| 更新检查失败 | 看面板「更新」卡片；国内网络可给更新检查配代理槽，或设 `WB_UPDATE_MANIFEST` 指向镜像 |

---

## 十三、许可与致谢

- 本仓库源码遵循 **MIT License**，见 [`wb2api/LICENSE`](wb2api/LICENSE)。
- 上游项目：[ardeyouxipianyi/workbuddy2api-hub](https://github.com/ardeyouxipianyi/workbuddy2api-hub)
- 逆向与协议参考、工程化基础、社区分支的完整致谢列表见 [`wb2api/README.md`](wb2api/README.md) 第八节与 [`NOTICE.md`](NOTICE.md)。
- Android 分发包整理：**忘念**。
- `termux-bootstrap.zip` 来自 Termux 官方仓库构建，内含各组件的原始许可证，分发时请遵循对应许可证。

> 本项目仅用于协议学习与个人开发测试，不提供任何商业服务或可用性担保。
> 因使用非官方客户端产生的账号风控、限制或封禁由使用者自行承担，请优先使用官方客户端。
