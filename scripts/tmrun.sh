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
