# WorkBuddy2API-Hub v2.1.4 · 部署包

**作者：忘念**

在已 root 的 Android 手机上，把 WorkBuddy2API-Hub（OpenAI 兼容网关 + 网页面板）从零装起来。

---

## 一、包里有什么

```
源代码/
├── install-env.sh            一键安装脚本（全套环境）
├── termux-bootstrap.zip      Termux 前缀（arm64，33MB，已校验）
├── README-安装步骤.md        本文件
├── scripts/
│   ├── wb.sh                 控制台（菜单：开关服务 / 开机自启）
│   ├── wb-run.sh             启动器（以服务 uid 拉起 python）
│   └── tmrun.sh              Termux 环境包装（PATH/PREFIX/TMPDIR）
└── wb2api/                   源码（不含账号、日志、Key）
```

> 账号 token、API Key、运行日志**都没有打进包里**，装完自己登录。

---

## 二、环境要求

| 项 | 要求 |
|---|---|
| 架构 | arm64-v8a（本包前缀是 aarch64） |
| 系统 | Android 8 及以上 |
| 权限 | **已 root**（KernelSU / 新版 Magisk） |
| 空间 | ≥ 1.5 GB（前缀 752MB + python 及其依赖） |
| 网络 | 能访问 `mirrors.tuna.tsinghua.edu.cn`（装 python 用） |

不需要装 Termux 应用，原因见第五节。

---

## 三、一键安装

```bash
su -c "sh /storage/emulated/0/傻/源代码/install-env.sh"
```

可选参数：

```bash
--port 8788         # 监听端口，默认 8788
--uid 10341         # 运行服务的 uid（要有网络权限），默认自动探测
--api-key sk-xxx    # 面板 API Key，默认自动生成
--bootstrap PATH    # 指定 termux-bootstrap.zip 路径
--no-start          # 只装不启动
```

装完会打印面板地址、接口地址和 API Key。

---

## 四、它到底做了什么（手动分步）

脚本会走 7 步，每一步也可以手敲：

### 1. 环境自检

```bash
getprop ro.product.cpu.abi     # 必须是 arm64-v8a
id -u                          # 必须是 0
```

### 2. 解包 Termux 前缀

```bash
mkdir -p /data/local/tmp/termux/usr
unzip -q -o termux-bootstrap.zip -d /data/local/tmp/termux/usr
```

### 3. 重建软链接（关键）

Termux 的 bootstrap 压缩包里软链接是**不打包**的，靠 `SYMLINKS.txt` 记录，不解会报
`library "libreadline.so.8" not found`：

```bash
cd /data/local/tmp/termux/usr
while IFS= read -r line; do
  t="${line%%←*}"; l="${line#*←}"
  ln -sfn "$t" "$l"
done < SYMLINKS.txt
```

### 4. bind 挂载到硬编码路径（**只为 apt 需要**）

```bash
mkdir -p /data/data/com.termux/files/usr
mount --bind /data/local/tmp/termux/usr /data/data/com.termux/files/usr
```

Termux 的 `apt`/`dpkg` 里前缀路径是**写死**的 `/data/data/com.termux/files/usr`，
但 Android 15+ 把 `/data/data` 挂成了 **noexec**，所以真身放可执行目录、再 bind 过去。

**运行时不需要这个挂载**：python 靠 `PYTHONHOME` + `LD_LIBRARY_PATH` 直接指到
`/data/local/tmp/termux/usr`，`tmrun.sh` 已经处理好了。这样即使系统把
`/data/data/com.termux` 目录清掉，服务也照跑（这台机器上就被清过两次）。


### 5. 装 Python

```bash
printf 'deb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main stable main\n' \
  > /data/local/tmp/termux/usr/etc/apt/sources.list

su $UID -g $UID -G 3003 -c "/data/local/tmp/tmrun.sh apt update"
su $UID -g $UID -G 3003 -c "/data/local/tmp/tmrun.sh apt install -y python"
```

> `-G 3003` 是补 `inet` 组，少了会 DNS 解析失败。

### 6. 装源码

```bash
mkdir -p /data/local/tmp/wb2api
cp -r 源代码/wb2api/. /data/local/tmp/wb2api/
mkdir -p /data/local/tmp/wb2api/accounts /data/local/tmp/wb2api/usage
echo "sk-wb-你的key" > /data/local/tmp/wb2api/.apikey
```

### 7. 启动

```bash
sh /storage/emulated/0/wb终端/wb.sh start
```

---

## 五、为什么不用 Termux 应用

这台机器（Android 16）上 `/data/data` 是 **noexec** 挂载，Termux 官方 APK 装上去连自己的
bootstrap 都建不出来（数据目录创建失败），`bash` 一执行就是 `Permission denied`。

所以这套方案干脆**不要 Termux 应用**：只借它的 rootfs 前缀 + apt 仓库，前缀放
`/data/local/tmp`，再 bind 到它期望的路径。效果完全等价，还少一个 App。

---

## 六、网络权限（很重要）

服务必须以**有网络权限的 uid** 运行。部分国产 ROM（例如 OPPO ColorOS）会把新装应用拉进
联网黑名单，症状是：

```
Something wicked happened resolving 'xxx': No address associated with hostname
```

排查：

```bash
# 换 uid 测出网，能打印 NET_OK 才行
su 10341 -g 10341 -G 3003 -c "/data/local/tmp/tmrun.sh python3 -c \"import urllib.request;print(urllib.request.urlopen('https://www.codebuddy.cn',timeout=10).status)\""
```

`install-env.sh` 默认优先用 `com.workbuddy2api.panel` 的 uid，其次 `com.termux`，最后 2000；
也可以用 `--uid` 手动指定。

---

## 六·五、证书（登录账号报 SSL 错必看）

症状（面板里点「Login new account」或刷新模型清单时）：

```
CERTIFICATE_VERIFY_FAILED: certificate verify failed:
self-signed certificate in certificate chain
```

原因不是代码问题：**这台手机的链路上有 HTTPS 解密**（运营商/系统级/代理），
上游证书链里挂着一张自签根证书。这张根证书只装在**系统证书库**里，
而 Termux 自带的证书库（Mozilla 那套）不认识它。

解决：把系统证书库拼成一个 bundle 给网关用。

```bash
B=/data/local/tmp/wb2api/cacert.pem
: > $B
for d in /system/etc/security/cacerts /apex/com.android.conscrypt/cacerts; do
  [ -d "$d" ] && cat "$d"/* >> $B
done
chown 10341:10341 $B; chmod 644 $B
```

`wb-run.sh` 会自动把它塞进 `SSL_CERT_FILE` / `WB_CA_BUNDLE` / `CURL_CA_BUNDLE`，
`wb.sh start` 发现文件不存在也会自动生成一次。

自检（能打印 OK 就说明证书链通了）：

```bash
su 10341 -g 10341 -G 3003 -c "SSL_CERT_FILE=/data/local/tmp/wb2api/cacert.pem \
  /data/local/tmp/tmrun.sh python3 -c \"import urllib.request;print(urllib.request.urlopen('https://www.workbuddy.ai',timeout=10).status)\""
```

> 不要图省事关掉校验（`verify=False`）——账号 token 是明文走这条链的。

---

## 七、装完怎么用

1. 手机浏览器打开面板：`http://127.0.0.1:8788/`
2. 点 **[Login new account]** 登录 WorkBuddy 账号（至少要一个）
3. 客户端 Base URL 填 `http://127.0.0.1:8788/v1`，API Key 填装完打印的那串
4. 直接测：

```bash
curl http://127.0.0.1:8788/v1/chat/completions \
  -H "Authorization: Bearer sk-wb-你的key" \
  -H "Content-Type: application/json" \
  -d '{"model":"deepseek-v4.1-flash","messages":[{"role":"user","content":"只回两个字：OK"}]}'
```

---

## 八、控制台（开关服务 / 守护 / 开机自启）

> 控制台装在 `/storage/emulated/0/wb终端/wb.sh`，文件管理器里能直接看到、改。
> 安装脚本会同时在 `/data/local/tmp/wb.sh` 留一份稳定副本，开机自启和守护进程用那份，
> 不受 sdcard 挂载状态影响。改了控制台后重新执行一次 `boot-on` 即可同步副本。


```bash
su -c "sh /storage/emulated/0/wb终端/wb.sh"          # 菜单
```

菜单项：1 开启 · 2 关闭 · 3 重启 · 4 状态 · 5 日志 · 6 开自启 · 7 关自启 ·
8 开守护 · 9 关守护 · 0 退出

也可以直接传参数：

```bash
su -c "sh /storage/emulated/0/wb终端/wb.sh start"
su -c "sh /storage/emulated/0/wb终端/wb.sh stop"
su -c "sh /storage/emulated/0/wb终端/wb.sh status"
su -c "sh /storage/emulated/0/wb终端/wb.sh boot-on"
su -c "sh /storage/emulated/0/wb终端/wb.sh boot-off"
su -c "sh /storage/emulated/0/wb终端/wb.sh watch-on"
su -c "sh /storage/emulated/0/wb终端/wb.sh watch-off"
su -c "sh /storage/emulated/0/wb终端/wb.sh check-update"   # 检查云更新
su -c "sh /storage/emulated/0/wb终端/wb.sh update"         # 检查 + 安装 + 重启
```

### 8.1 云更新（强制更新）

v2.1.4 起网关默认每天检查一次 `update.json`。远端 `force: true` 时，`/v1/*`
会返回 503 `update_required`，面板和 `/health` 仍可用。安装命令：

```bash
su -c "sh /storage/emulated/0/wb终端/wb.sh update"
```

安装过程会停服务、下载、校验 SHA-256、把旧文件备份到
`/data/local/tmp/wb2api/updates/backup-<旧版本>/`，再覆盖程序并重启。
`accounts/`、`usage/`、`logs/`、`.apikey`、`cacert.pem` 不会被覆盖。

- **开机自启默认关闭**。打开后会写 `/data/adb/boot-completed.d/wb2api.sh`。
- **守护进程默认关闭**。打开后每 20 秒检查一次，服务被杀掉会自动拉起
  （国产 ROM 的后台清理会杀它，建议配合守护用）。
- 关闭服务会同时关掉守护，不会删账号和日志。

---

## 九、目录结构

```
/data/local/tmp/termux/usr           Termux 前缀（python、apt、bash）——真身
/data/local/tmp/tmhome               运行 HOME（python 缓存等）
/data/local/tmp/wb2api               源码 + accounts/ + usage/ + 日志
/storage/emulated/0/wb终端/wb.sh     控制台（手机存储，可直接编辑）
/data/local/tmp/wb.sh                控制台稳定副本（开机自启/守护用）
/data/adb/boot-completed.d/wb2api.sh 开机自启（可选）
```

运行时不依赖 `/data/data/com.termux`，所以重启、系统清理都不影响；那个目录只在
`apt install` 时需要（install-env.sh 会临时挂上去）。

---

## 十、常见问题

| 现象 | 原因 / 处理 |
|---|---|
| `can't execute: Permission denied` | 前缀不在可执行目录，或没设 `LD_LIBRARY_PATH`/`PYTHONHOME` |
| `library "libxxx.so.N" not found` | 软链接没重建，重跑第 3 步 |
| DNS `No address associated with hostname` | 运行 uid 没网络权限，换 uid |
| `address already in use` | 端口被占，`--port` 换一个 |
| 面板能开但对话报 `no usable account` | 账号池空，去面板登录账号 |
| 报 `no usable account for realm 'intl'` 但账号明明在 | 账号文件里的 `realm` 只能是 **`intl`**（www.workbuddy.ai）或 **`cn`**（www.workbuddy.cn），写成 `global` 之类会被忽略 |
| 重启后面板打不开 | 自启没开，跑 `wb.sh start` |
| 提示「启动失败」但日志里服务明明在跑 | 健康检查用的 python 挂了（旧版依赖 `/data/data`）。现在 `wb.sh` 会检测到"进程在跑但 /health 不通"并自动重启一次；启动判定也改成看日志里的 `listening` |
| 服务过一会儿就变「已停止」/ 自动关闭 | 被系统后台清理杀了。新版 `wb.sh` 已经：① 以 **root** 身份运行服务（OPPO 只清理 app uid 的进程）② 把 `oom_score_adj` 钉成 **-1000**（内存回收永不杀）③ 守护进程每 15 秒检查一次。再在系统设置里给面板 app 放开「自启动 / 后台耗电」更稳 |
| 菜单显示「守护进程: 开」但服务还是不起来 | 守护脚本里 `ps | grep` 会匹配到 grep 自己，已修（用 `grep -v grep` 过滤）；若用的是旧版脚本，重新装一次本包 |
| 登录账号报 `self-signed certificate in certificate chain` | 链路有 HTTPS 解密，自签根只在系统证书库 → 按第六·五节生成 `cacert.pem`；`wb.sh start` 会自动生成 |

---

## 十一、许可

wb2api 上游为 MIT 许可（见 `wb2api/LICENSE`）。
本部署包与安装脚本：**忘念**。
