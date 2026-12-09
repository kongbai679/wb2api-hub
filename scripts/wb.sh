#!/system/bin/sh
# ============================================================
#  WorkBuddy2API-Hub 控制台（v2.1.4 · 端口 8788）
#   作者：忘念
#
#   菜单： su -c "sh /storage/emulated/0/wb终端/wb.sh"
#   直调： sh /storage/emulated/0/wb终端/wb.sh start|stop|restart|status|log
#         sh /storage/emulated/0/wb终端/wb.sh boot-on|boot-off|boot-status
#         sh /storage/emulated/0/wb终端/wb.sh watch-on|watch-off
#         sh /storage/emulated/0/wb终端/wb.sh check-update|update
#   说明： 控制台放在手机存储（文件管理器可直接查看/编辑）；
#          /data/local/tmp/wb.sh 保留一份稳定副本，供开机自启与守护调用。
# ============================================================

PORT=${WB_PORT:-8788}
PREFIX=/data/local/tmp/termux/usr
DIR=/data/local/tmp/wb2api
LOG=$DIR/wb-$PORT.log
BOOT_DIR=/data/adb/boot-completed.d
BOOT_FILE=$BOOT_DIR/wb2api.sh
WATCH_PID=/data/local/tmp/wb-watch.pid
RUN_UID=10341
SELF="$0"
case "$SELF" in
  */*) ;;
  *) SELF="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/$(basename "$0")" ;;
esac

# ---- 不是 root 就自己提权 ----
if [ "$(id -u)" != "0" ]; then
  exec su -c "sh $SELF $*"
fi

# ---- 内部函数 ----
health() {
  /data/local/tmp/tmrun.sh python3 -c "import urllib.request;print(urllib.request.urlopen(\"http://127.0.0.1:$PORT/health\",timeout=4).read().decode())" 2>/dev/null
}

pids() {
  /system/bin/ps -A -o PID,ARGS 2>/dev/null | grep "wb_proxy --port $PORT" | grep -v grep | awk "{print \$1}"
}

listening() {
  # 看本次启动后日志里有没有 listening，比 /health 更可靠
  [ -f "$LOG" ] || return 1
  tail -n "${1:-30}" "$LOG" 2>/dev/null | grep -q "listening"
}

env_ok() {
  [ -x "$PREFIX/bin/python3" ] || { echo "错误：前缀缺少 python3（$PREFIX）"; return 1; }
  /data/local/tmp/tmrun.sh python3 -c "import sys" 2>/dev/null || { echo "错误：python 环境异常"; return 1; }
  return 0
}

ensure_ca() {
  # 用系统证书库拼 CA bundle：设备/运营商/代理的自签根证书只存在于系统库
  [ -s "$DIR/cacert.pem" ] && return 0
  : > "$DIR/cacert.pem"
  for d in /system/etc/security/cacerts /apex/com.android.conscrypt/cacerts; do
    [ -d "$d" ] && cat "$d"/* >> "$DIR/cacert.pem" 2>/dev/null
  done
  chown $RUN_UID:$RUN_UID "$DIR/cacert.pem" 2>/dev/null
  chmod 644 "$DIR/cacert.pem"
  echo "已生成 CA bundle: $DIR/cacert.pem"
}

svc_start() {
  if [ -n "$(health)" ]; then echo "服务已在运行: http://127.0.0.1:$PORT/"; return 0; fi
  if [ -n "$(pids)" ]; then
    echo "发现残留进程，先清理"
    svc_stop keep-watch
    sleep 1
  fi
  env_ok || return 1
  ensure_ca
  # 以 root 运行：OPPO 的后台清理会杀 uid 10341 的进程，root 进程不在清理范围
  setsid /data/local/tmp/tmrun.sh /data/local/tmp/wb-run.sh >/dev/null 2>&1 < /dev/null &
  sleep 2
  pin_oom
  i=0
  while [ $i -lt 40 ]; do
    sleep 1
    pin_oom
    if [ -n "$(health)" ]; then
      echo "已开启: http://127.0.0.1:$PORT/"
      echo "面板: http://127.0.0.1:$PORT/  |  接口: http://127.0.0.1:$PORT/v1"
      return 0
    fi
    if [ -n "$(pids)" ] && listening 5; then
      echo "已开启（端口已监听，健康接口稍后）: http://127.0.0.1:$PORT/"
      return 0
    fi
    i=$((i+1))
  done
  echo "启动失败，最近日志:"
  tail -n 15 "$LOG" 2>/dev/null
  return 1
}

pin_oom() {
  # -1000 = 内存回收永不杀它
  for p in $(pids); do
    echo -1000 > /proc/$p/oom_score_adj 2>/dev/null
  done
}

svc_stop() {
  [ "${1:-}" = "keep-watch" ] || watch_stop >/dev/null 2>&1
  P=$(pids)
  if [ -z "$P" ]; then echo "服务未在运行"; return 0; fi
  for p in $P; do kill "$p" 2>/dev/null; done
  sleep 2
  for p in $P; do kill -0 "$p" 2>/dev/null && kill -9 "$p" 2>/dev/null; done
  echo "已关闭（端口 $PORT 已释放，账号与日志保留）"
  return 0
}

svc_status() {
  H=$(health)
  if [ -n "$H" ]; then
    echo "服务: 运行中  http://127.0.0.1:$PORT/"
    echo "$H" | /data/local/tmp/tmrun.sh python3 -c "
import json,sys
d=json.load(sys.stdin)
print(\"  账号: %s（就绪 %s）  realm: %s\" % (d.get(\"accounts\"), d.get(\"accounts_ready\"), d.get(\"realm\")))
print(\"  按 realm: %s\" % d.get(\"accounts_by_realm\"))" 2>/dev/null
  else
    echo "服务: 未运行"
  fi
  if watch_running; then echo "守护进程: 开"; else echo "守护进程: 关"; fi
  if [ -f "$BOOT_FILE" ]; then echo "开机自启: 开"; else echo "开机自启: 关"; fi
}

# ---- 守护进程：掉了自动拉起 ----
watch_running() {
  [ -f "$WATCH_PID" ] || return 1
  W=$(cat "$WATCH_PID" 2>/dev/null)
  [ -n "$W" ] && kill -0 "$W" 2>/dev/null
}

watch_start() {
  if watch_running; then echo "守护进程已在运行"; return 0; fi
  cat > /data/local/tmp/wb-watch.sh <<'WEOF'
#!/system/bin/sh
PORT=${1:-8788}
echo $$ > /data/local/tmp/wb-watch.pid
echo -1000 > /proc/$$/oom_score_adj 2>/dev/null
while [ -f /data/local/tmp/wb-watch.pid ]; do
  if ! /system/bin/ps -A -o ARGS 2>/dev/null | grep "wb_proxy --port $PORT" | grep -v grep >/dev/null 2>&1; then
    setsid /data/local/tmp/tmrun.sh /data/local/tmp/wb-run.sh >/dev/null 2>&1 < /dev/null &
    sleep 6
    for p in $(/system/bin/ps -A -o PID,ARGS 2>/dev/null | grep "wb_proxy --port $PORT" | grep -v grep | awk '{print $1}'); do
      echo -1000 > /proc/$p/oom_score_adj 2>/dev/null
    done
    sleep 6
  fi
  sleep 15
done
WEOF
  chmod 755 /data/local/tmp/wb-watch.sh
  setsid /data/local/tmp/wb-watch.sh "$PORT" "$RUN_UID" >/dev/null 2>&1 < /dev/null &
  sleep 2
  if watch_running; then echo "守护进程: 已开启（每 20 秒检查一次，掉了自动拉起）"; else echo "守护进程启动失败"; fi
}

watch_stop() {
  if [ -f "$WATCH_PID" ]; then
    W=$(cat "$WATCH_PID" 2>/dev/null)
    rm -f "$WATCH_PID"
    [ -n "$W" ] && kill "$W" 2>/dev/null
  fi
  return 0
}

# ---- 开机自启 ----
boot_on() {
  mkdir -p "$BOOT_DIR"
  # 开机自启读的是 /data/local/tmp/wb.sh：这个路径不受 sdcard 挂载/权限影响，
  # 所以每次开启自启都从当前控制台刷新一份稳定副本。
  if cp "$SELF" /data/local/tmp/wb.sh 2>/dev/null; then
    chmod 755 /data/local/tmp/wb.sh
  else
    echo "警告：刷新 /data/local/tmp/wb.sh 失败，自启将沿用旧副本"
  fi
  cat > "$BOOT_FILE" <<BOOTEOF
#!/system/bin/sh
# wb2api 开机自启（由 wb.sh 生成；关闭：sh /data/local/tmp/wb.sh boot-off）
sleep 20
/data/local/tmp/wb.sh start >/dev/null 2>&1
if [ -f /data/local/tmp/wb-watch.pid ]; then
  /data/local/tmp/wb.sh watch-on >/dev/null 2>&1
fi
BOOTEOF
  chmod 755 "$BOOT_FILE"
  echo "开机自启: 已开启（$BOOT_FILE）"
}

boot_off() {
  rm -f "$BOOT_FILE"
  echo "开机自启: 已关闭"
}

# ---- 云更新 ----
have_selfupdate() {
  ( cd "$DIR" && /data/local/tmp/tmrun.sh python3 -c "import wb_selfupdate" >/dev/null 2>&1 )
}

check_update() {
  env_ok || return 1
  have_selfupdate || { echo "当前版本没有 wb_selfupdate.py：请重新运行 install-env.sh 升级到 v2.1.4"; return 1; }
  [ -f "$DIR/cacert.pem" ] && export SSL_CERT_FILE="$DIR/cacert.pem"
  ( cd "$DIR" && /data/local/tmp/tmrun.sh python3 -m wb_selfupdate --check )
}

do_update() {
  env_ok || return 1
  have_selfupdate || { echo "当前版本没有 wb_selfupdate.py：请重新运行 install-env.sh 升级到 v2.1.4"; return 1; }
  [ -f "$DIR/cacert.pem" ] && export SSL_CERT_FILE="$DIR/cacert.pem"
  echo "检查云更新..."
  OUT=$( ( cd "$DIR" && /data/local/tmp/tmrun.sh python3 -m wb_selfupdate --check ) 2>&1 )
  echo "$OUT"
  case "$OUT" in
    *'"ok": false'*) echo "检查失败，未更新"; return 1 ;;
    *'"update_available": true'*) ;;
    *) echo "已是最新版本，无需更新"; return 0 ;;
  esac
  echo
  echo "开始安装更新（会短暂停止服务）..."
  # 守护进程每 15 秒会拉起服务，更新期间必须先停掉，否则会把旧进程拉回来。
  WAS_WATCH=0
  watch_running && WAS_WATCH=1
  watch_stop
  svc_stop
  ( cd "$DIR" && /data/local/tmp/tmrun.sh python3 -m wb_selfupdate --apply )
  RC=$?
  if [ "$RC" -ne 0 ]; then
    echo "更新失败，尝试启动旧版本..."
    svc_start
    [ "$WAS_WATCH" = "1" ] && watch_start
    return 1
  fi
  svc_start
  [ "$WAS_WATCH" = "1" ] && watch_start
  return 0
}

show_menu() {
  clear 2>/dev/null
  echo "=============================================="
  echo "   WorkBuddy2API-Hub 控制台    端口 $PORT"
  echo "=============================================="
  if [ -n "$(health)" ]; then
    echo "   服务状态 : 运行中"
  else
    echo "   服务状态 : 已停止"
  fi
  if watch_running; then echo "   守护进程 : 开"; else echo "   守护进程 : 关"; fi
  if [ -f "$BOOT_FILE" ]; then echo "   开机自启 : 开"; else echo "   开机自启 : 关"; fi
  echo "----------------------------------------------"
  echo "   1) 开启服务"
  echo "   2) 关闭服务"
  echo "   3) 重启服务"
  echo "   4) 查看状态"
  echo "   5) 查看日志"
  echo "   6) 打开开机自启"
  echo "   7) 关闭开机自启"
  echo "   8) 打开守护进程"
  echo "   9) 关闭守护进程"
  echo "  10) 检查并安装更新"
  echo "   0) 退出"
  echo "----------------------------------------------"
  printf "   请选择: "
}

menu() {
  while true; do
    show_menu
    read c
    case "$c" in
      1) echo; svc_start ;;
      2) echo; svc_stop ;;
      3) echo; svc_stop keep-watch; svc_start ;;
      4) echo; svc_status ;;
      5) echo; tail -n 40 "$LOG" 2>/dev/null || echo "没有日志" ;;
      6) echo; boot_on ;;
      7) echo; boot_off ;;
      8) echo; watch_start ;;
      9) echo; watch_stop; echo "守护进程: 已关闭" ;;
      10) echo; do_update ;;
      0|q|Q) echo; exit 0 ;;
      "") continue ;;
      *) echo "无效选择: $c" ;;
    esac
    printf "\n按回车返回菜单..."
    read dummy
  done
}

case "${1:-menu}" in
  menu) menu ;;
  start) svc_start ;;
  stop) svc_stop ;;
  restart) svc_stop keep-watch; svc_start ;;
  status) svc_status ;;
  log) tail -n 40 "$LOG" 2>/dev/null || echo "没有日志" ;;
  boot-on) boot_on ;;
  boot-off) boot_off ;;
  boot-status) if [ -f "$BOOT_FILE" ]; then echo "开"; else echo "关"; fi ;;
  watch-on) watch_start ;;
  watch-off) watch_stop; echo "守护进程: 已关闭" ;;
  check-update) check_update ;;
  update) do_update ;;
  *) echo "用法: sh $SELF {menu|start|stop|restart|status|log|boot-on|boot-off|watch-on|watch-off|check-update|update}" ;;
esac
