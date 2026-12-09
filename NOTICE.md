# NOTICE · 来源、许可与第三方声明

## 1. 上游项目

本仓库的核心源码来自：

- **WorkBuddy2API-Hub** — <https://github.com/ardeyouxipianyi/workbuddy2api-hub>
- 许可：**MIT License**（见 [`wb2api/LICENSE`](wb2api/LICENSE)）
- 版本基线：**v2.1.4**

上游项目的协议逆向、调度、面板、文档等成果归其作者与贡献者所有。本仓库保留原始
LICENSE、README、docs 与致谢列表，未删除任何版权声明。

## 2. 本分发包新增内容

以下内容由「忘念」整理，随源码一并按 MIT 分发：

- `install-env.sh` — Android root 一键安装脚本（7 步）；
- `termux-bootstrap.zip` — Termux aarch64 运行前缀（SHA-256 见下）；
- `scripts/wb.sh`、`scripts/wb-run.sh`、`scripts/tmrun.sh` — Android 控制台与启动器；
- `README.md`、`README-安装步骤.md` — 总览与 Android 部署文档；
- 对 `wb.sh` 控制台路径的调整：默认安装到 `/storage/emulated/0/wb终端/wb.sh`，
  并在 `/data/local/tmp/wb.sh` 保留开机自启/守护用的稳定副本。

`termux-bootstrap.zip` 校验值：

```text
ec8a753279a52b2499a60eaf9845aba34c1e079726ebd5eab0ce6287312b94ba
```

## 3. 第三方组件

| 组件 | 位置 | 许可 |
|---|---|---|
| Termux bootstrap（aarch64 前缀） | `termux-bootstrap.zip` | 内含各软件包原始许可证，分发时遵循对应许可证 |
| Go/uTLS TLS 桥 | `wb2api/tools/wb-tls-bridge/` | 见 `licenses/`（utls、brotli、x/crypto、x/sys 等） |
| Python 标准库 | 运行时 | PSF License |

`wb2api/bin/wb-tls-bridge-linux-arm64` 是上述 Go 桥的预编译产物，源码在同一目录。

## 4. 无凭证声明

本仓库**不包含**任何账号 token、Cookie、API Key、设备指纹或运行日志。
`accounts/`、`usage/`、`logs/`、`media/` 均为运行时目录，已被 `.gitignore` 排除。
使用者需要自行在面板里登录自己的账号。

## 5. 商标与隶属关系

WorkBuddy、CodeBuddy、华为云 CodeArts 等名称与商标归各自权利人所有。
本项目是非官方第三方工具，与上述公司无隶属、合作或背书关系。

## 6. 免责声明

本项目仅用于协议学习、研究与个人自用，不提供任何商业服务或可用性担保。
因使用非官方客户端产生的账号风控、限流或封禁，由使用者自行承担。
请优先使用官方客户端，不要使用主账号，不要共享账号或商业转售。
