
#!/bin/bash

# GASの環境変数を読み込む
if [ ! -f "./gas.sh" ]; then
  echo "エラー: gas.sh が見つかりません"
  exit 1
fi

. ./gas.sh

# 環境変数の確認
if [ -z "${GAS_WEB_APP_URL:-}" ] || [ -z "${GAS_API_TOKEN:-}" ]; then
  echo "エラー: GAS_WEB_APP_URL または GAS_API_TOKEN が設定されていません"
  exit 1
fi

CURRENT_URL=""

# GASのURLにトークンを追加
if [[ "$GAS_WEB_APP_URL" == *"?"* ]]; then
  GAS_ENDPOINT="${GAS_WEB_APP_URL}&token=${GAS_API_TOKEN}"
else
  GAS_ENDPOINT="${GAS_WEB_APP_URL}?token=${GAS_API_TOKEN}"
fi

# GASへPOSTする関数
send_to_gas() {
  local url="$1"
  local status="$2"

  local payload
  payload=$(python3 -c '
import json, sys
print(json.dumps({"url": sys.argv[1], "status": sys.argv[2]}))
' "$url" "$status") || return 1

  curl -fsSL \
    --connect-timeout 20 \
    --max-time 60 \
    -H "Content-Type: application/json" \
    -d "$payload" \
    "$GAS_ENDPOINT" > /dev/null
}

# 終了処理
cleanup() {
  local exit_code=$?

  # 二重実行を防止
  trap - EXIT SIGINT SIGTERM

  if [ -n "$CURRENT_URL" ]; then
    echo
    echo ">>> トンネルを停止中..."
    if send_to_gas "$CURRENT_URL" "停止"; then
      echo ">>> ステータスを「停止」に更新しました"
    else
      echo ">>> GASへの停止記録に失敗しました"
    fi
  fi

  exit "$exit_code"
}

trap cleanup EXIT
trap 'exit 130' SIGINT
trap 'exit 143' SIGTERM

echo ">>> ttyd用Cloudflare Tunnelを起動します"

# Cloudflare Tunnelの起動・出力監視
while IFS= read -r line; do
  echo "$line"

  if [[ "$line" =~ (https://[a-zA-Z0-9-]+\.trycloudflare\.com) ]]; then
    NEW_URL="${BASH_REMATCH[1]}"

    # 同じURLの重複記録を防止
    if [ "$NEW_URL" != "$CURRENT_URL" ]; then
      CURRENT_URL="$NEW_URL"

      if send_to_gas "$CURRENT_URL" "稼働中"; then
        echo ">>> [tunnel] シートに記録しました: $CURRENT_URL"
      else
        echo ">>> [tunnel] GASへの起動記録に失敗しました"
      fi
    fi
  fi

done < <(~/bin/cloudflared tunnel --url http://localhost:7681 2>&1)

echo ">>> cloudflaredが終了しました"
