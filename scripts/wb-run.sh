#!/system/bin/sh
# wb2api 启动器（由 wb.sh 以服务 uid 调用）
DIR=/data/local/tmp/wb2api
PORT=${WB_PORT:-8788}
cd "$DIR" || exit 1
export WB_TLS_FINGERPRINT=auto
export WB_PROXY_DEFAULT_REALM=cn
# 关键：用「系统证书库」拼成的 bundle。
# Termux 自带的 Mozilla 证书库不认设备/运营商/代理的自签根证书，
# 会报 CERTIFICATE_VERIFY_FAILED: self-signed certificate in certificate chain
if [ -f "$DIR/cacert.pem" ]; then
  export SSL_CERT_FILE="$DIR/cacert.pem"
  export WB_CA_BUNDLE="$DIR/cacert.pem"
  export CURL_CA_BUNDLE="$DIR/cacert.pem"
fi
exec setsid python3 -m wb_proxy --port "$PORT" \
  --accounts-dir "$DIR/accounts" --usage-dir "$DIR/usage" \
  --lan --api-key "$(cat "$DIR/.apikey")" >> "$DIR/wb-$PORT.log" 2>&1 < /dev/null
