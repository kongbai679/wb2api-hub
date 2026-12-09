#!/system/bin/sh
# =============================================================================
#  WorkBuddy2API-Hub 全套环境一键安装（Android + root + Termux 前缀）
#  作者：忘念
#
#  用法：
#    su -c "sh /storage/emulated/0/傻/源代码/install-env.sh"
#    su -c "sh install-env.sh --port 8788 --uid 10341 --api-key sk-xxx"
#
#  参数：
#    --port N        监听端口，默认 8788
#    --uid N         运行服务的 uid（必须有网络权限），默认自动探测
#    --api-key K     面板 API Key，默认自动生成
#    --bootstrap P   Termux 前缀压缩包路径，默认用同目录 termux-bootstrap.zip
#    --no-start      只安装不启动
#
#  做的事：
#    1 环境自检  2 解包 Termux 前缀并 bind 挂载  3 安装辅助脚本
#    4 确定运行 uid  5 apt 装 python  6 安装源码  7 启动并验证
# =============================================================================

set -u

PORT=8788
RUN_UID=""
API_KEY=""
DO_START=1
BOOTSTRAP=""

PREFIX_SRC=/data/local/tmp/termux/usr
PREFIX_DST=/data/data/com.termux/files/usr
APP_DIR=/data/local/tmp/wb2api
BOOTSTRAP_SHA=ec8a753279a52b2499a60eaf9845aba34c1e079726ebd5eab0ce6287312b94ba

SELF_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
[ -n "$SELF_DIR" ] || SELF_DIR=$(pwd)

ok()   { echo "  [OK] $*"; }
info() { echo "  ...  $*"; }
warn() { echo "  [!]  $*"; }
die()  { echo; echo "  [X] $*"; exit 1; }
step() { echo; echo "[$1] $2"; }

usage() {
  sed -n '4,20p' "$0"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --port)      PORT="$2"; shift 2 ;;
    --uid)       RUN_UID="$2"; shift 2 ;;
    --api-key)   API_KEY="$2"; shift 2 ;;
    --bootstrap) BOOTSTRAP="$2"; shift 2 ;;
    --no-start)  DO_START=0; shift ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "未知参数: $1"; usage; exit 2 ;;
  esac
done

# ---- 不是 root 就自己提权 ----
if [ "$(id -u)" != "0" ]; then
  exec su -c "sh '$SELF_DIR/install-env.sh' $*"
fi

echo "WorkBuddy2API-Hub 全套环境安装 · 作者：忘念"

# ---------------------------------------------------------------- 1 环境自检
step 1/7 "环境自检"

ABI=$(getprop ro.product.cpu.abi 2>/dev/null)
[ "$ABI" = "arm64-v8a" ] || die "本安装包只带 arm64 前缀（当前 $ABI）"
ok "架构 $ABI / Android $(getprop ro.build.version.release 2>/dev/null)"

command -v pm >/dev/null 2>&1 || die "找不到 pm，这不像 Android 环境"
ok "root 可用"

# ------------------------------------------------------- 2 准备 Termux 前缀
step 2/7 "准备 Termux 前缀"

if [ -x "$PREFIX_SRC/bin/bash" ]; then
  ok "前缀已存在，跳过解包"
else
  ZIP="$BOOTSTRAP"
  [ -n "$ZIP" ] || ZIP="$SELF_DIR/termux-bootstrap.zip"
  [ -f "$ZIP" ] || ZIP="/sdcard/Download/termux-bootstrap.zip"
  [ -f "$ZIP" ] || die "找不到 termux-bootstrap.zip，请用 --bootstrap 指定"

  if command -v sha256sum >/dev/null 2>&1; then
    GOT=$(sha256sum "$ZIP" | awk '{print $1}')
    [ "$GOT" = "$BOOTSTRAP_SHA" ] && ok "bootstrap 校验通过" || warn "bootstrap 校验不符（$GOT）"
  fi

  info "解包到 $PREFIX_SRC"
  mkdir -p "$PREFIX_SRC"
  unzip -q -o "$ZIP" -d "$PREFIX_SRC" || die "解包失败"

  # Termux 前缀里的软链接不打包，靠 SYMLINKS.txt 重建
  if [ -f "$PREFIX_SRC/SYMLINKS.txt" ]; then
    ( cd "$PREFIX_SRC" && while IFS= read -r line; do
        t="${line%%←*}"; l="${line#*←}"
        [ -n "$l" ] && ln -sfn "$t" "$l" 2>/dev/null
      done < SYMLINKS.txt )
    ok "软链接已重建"
  fi
fi

mkdir -p "$PREFIX_DST"
if mountpoint -q "$PREFIX_DST" 2>/dev/null; then
  ok "前缀已挂载"
else
  mount --bind "$PREFIX_SRC" "$PREFIX_DST" || die "bind 挂载失败"
  ok "已 bind 挂载 $PREFIX_SRC → $PREFIX_DST"
fi

# 说明：Android 15+ 把 /data/data 挂成 noexec，Termux 前缀必须放在可执行目录
# 再 bind 到硬编码路径，否则 python/bash 全部 Permission denied。

# ------------------------------------------------------- 3 安装辅助脚本
step 3/7 "安装辅助脚本"

cat > /data/local/tmp/tmrun.sh <<'EOF'
#!/system/bin/sh
# Termux 运行环境包装（不依赖 /data/data/com.termux，重启也不会失效）
#   Android 15+ 的 /data/data 是 noexec，所以前缀直接放在 /data/local/tmp
P=/data/local/tmp/termux/usr
export PREFIX=$P
export HOME=/data/local/tmp/tmhome
export PATH=$P/bin:$PATH
export TMPDIR=$P/tmp
export LD_LIBRARY_PATH=$P/lib
export PYTHONHOME=$P
mkdir -p "$TMPDIR" "$HOME" 2>/dev/null
exec "$@"
EOF
chmod 755 /data/local/tmp/tmrun.sh
mkdir -p /data/local/tmp/tmhome

cat > /data/local/tmp/wb-run.sh <<'EOF'
#!/system/bin/sh
# wb2api 启动器（由 wb.sh 以服务 uid 调用）
DIR=/data/local/tmp/wb2api
PORT=${WB_PORT:-8788}
cd "$DIR" || exit 1
export WB_TLS_FINGERPRINT=auto
export WB_PROXY_DEFAULT_REALM=cn
exec setsid python3 -m wb_proxy --port "$PORT" \
  --accounts-dir "$DIR/accounts" --usage-dir "$DIR/usage" \
  --lan --api-key "$(cat "$DIR/.apikey")" >> "$DIR/wb-$PORT.log" 2>&1 < /dev/null
EOF
chmod 755 /data/local/tmp/wb-run.sh

CONSOLE_DIR=/storage/emulated/0/wb终端
CONSOLE=$CONSOLE_DIR/wb.sh

if [ -f "$SELF_DIR/scripts/wb.sh" ]; then
  mkdir -p "$CONSOLE_DIR"
  cp "$SELF_DIR/scripts/wb.sh" "$CONSOLE"
  chmod 755 "$CONSOLE"
  ok "控制台 $CONSOLE"
  # 开机自启/守护进程读稳定路径，避免 sdcard 未挂载或权限变化导致失效
  cp "$SELF_DIR/scripts/wb.sh" /data/local/tmp/wb.sh
  chmod 755 /data/local/tmp/wb.sh
  ok "稳定副本 /data/local/tmp/wb.sh"
fi

# ------------------------------------------------------- 4 确定运行 uid
step 4/7 "确定运行 uid"

if [ -z "$RUN_UID" ]; then
  for pkg in com.workbuddy2api.panel com.termux; do
    U=$(pm list packages -U "$pkg" 2>/dev/null | grep -o 'uid:[0-9]*' | head -1 | cut -d: -f2)
    [ -n "$U" ] && { RUN_UID="$U"; info "选用 $pkg 的 uid=$U"; break; }
  done
fi
[ -n "$RUN_UID" ] || RUN_UID=2000
ok "服务运行 uid = $RUN_UID"

chown -R "$RUN_UID:$RUN_UID" "$PREFIX_SRC" 2>/dev/null
ok "前缀属主已设为 $RUN_UID"

# ------------------------------------------------------- 5 安装 Python
step 5/7 "安装 Python（Termux apt）"

if [ -x "$PREFIX_SRC/bin/python3" ]; then
  ok "python 已存在：$(/data/local/tmp/tmrun.sh python3 -V 2>&1)"
else
  printf 'deb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main stable main\n' \
    > "$PREFIX_SRC/etc/apt/sources.list"
  ok "apt 源已切清华镜像"

  # apt/dpkg 的前缀是写死的 /data/data/...，所以装包时必须走 bind 挂载点
  cat > /data/local/tmp/tmrun-apt.sh <<'EOF'
#!/system/bin/sh
P=/data/data/com.termux/files/usr
export PREFIX=$P
export HOME=/data/local/tmp/tmhome
export PATH=$P/bin:$PATH
export TMPDIR=$P/tmp
export LD_LIBRARY_PATH=$P/lib
mkdir -p "$TMPDIR" "$HOME" 2>/dev/null
exec "$@"
EOF
  chmod 755 /data/local/tmp/tmrun-apt.sh

  info "apt update"
  su "$RUN_UID" -g "$RUN_UID" -G 3003 -c "/data/local/tmp/tmrun-apt.sh apt update" 2>&1 | tail -3

  info "apt install python（约 50MB，请耐心等）"
  su "$RUN_UID" -g "$RUN_UID" -G 3003 -c "/data/local/tmp/tmrun-apt.sh apt install -y python" 2>&1 | tail -3

  [ -x "$PREFIX_SRC/bin/python3" ] || die "python 安装失败"
  ok "python $(/data/local/tmp/tmrun.sh python3 -V 2>&1)"
fi

# ------------------------------------------------------- 6 安装源码
step 6/7 "安装源码"

mkdir -p "$APP_DIR"
chown "$RUN_UID:$RUN_UID" "$APP_DIR"

if [ ! -f "$APP_DIR/wb_proxy.py" ]; then
  [ -d "$SELF_DIR/wb2api" ] || die "安装包里没有 wb2api/ 目录"
  info "复制源码到 $APP_DIR"
  ( cd "$SELF_DIR/wb2api" && tar -cf - . ) | ( cd "$APP_DIR" && tar -xf - )
  ok "源码已安装"
else
  ok "源码已存在，跳过"
fi

mkdir -p "$APP_DIR/accounts" "$APP_DIR/usage"
chown -R "$RUN_UID:$RUN_UID" "$APP_DIR"

# CA bundle：设备/运营商/代理的自签根证书只在系统证书库里，
# 不拼这个，登录账号会报 self-signed certificate in certificate chain
CA="$APP_DIR/cacert.pem"
if [ ! -s "$CA" ]; then
  : > "$CA"
  for d in /system/etc/security/cacerts /apex/com.android.conscrypt/cacerts; do
    [ -d "$d" ] && cat "$d"/* >> "$CA" 2>/dev/null
  done
  chown "$RUN_UID:$RUN_UID" "$CA" 2>/dev/null
  chmod 644 "$CA"
  ok "CA bundle: $CA（$(grep -c 'BEGIN CERTIFICATE' "$CA" 2>/dev/null) 张证书）"
fi

if [ -n "$API_KEY" ]; then
  printf '%s\n' "$API_KEY" > "$APP_DIR/.apikey"
elif [ ! -f "$APP_DIR/.apikey" ]; then
  K=$(su "$RUN_UID" -g "$RUN_UID" -G 3003 -c "/data/local/tmp/tmrun.sh python3 -c 'import secrets;print(\"sk-wb-\"+secrets.token_hex(16))'" 2>/dev/null)
  [ -n "$K" ] || K="sk-wb-$(date +%s)"
  printf '%s\n' "$K" > "$APP_DIR/.apikey"
fi
chown "$RUN_UID:$RUN_UID" "$APP_DIR/.apikey"
chmod 600 "$APP_DIR/.apikey"
ok "API Key: $(cat "$APP_DIR/.apikey")"

# ------------------------------------------------------- 7 启动 + 验证
step 7/7 "启动并验证"

if [ "$DO_START" = "1" ]; then
  WB_PORT="$PORT" sh /data/local/tmp/wb.sh start
  sleep 2
  H=$(/data/local/tmp/tmrun.sh python3 -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:$PORT/health',timeout=5).read().decode())" 2>/dev/null)
  if [ -n "$H" ]; then
    ok "服务已就绪"
  else
    warn "服务未响应，看日志：sh /storage/emulated/0/wb终端/wb.sh log"
  fi
else
  info "跳过启动（--no-start）"
fi

echo
echo "==================== 安装完成 ===================="
echo "  面板   http://127.0.0.1:$PORT/"
echo "  接口   http://127.0.0.1:$PORT/v1"
echo "  Key    $(cat "$APP_DIR/.apikey")"
echo "  控制   su -c \"sh /storage/emulated/0/wb终端/wb.sh\""
echo "  作者   忘念"
echo "=================================================="
echo
echo "  下一步：浏览器打开面板 → 登录 WorkBuddy 账号"
