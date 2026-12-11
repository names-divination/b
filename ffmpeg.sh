#!/bin/bash

# gas.shを読み込む
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/gas.sh"

# GASのURLが設定されているか確認
if [ -z "$GAS_WEB_APP_URL" ]; then
    echo "GASのURLが設定されていません"
    exit 1
fi

GAS_API_URL="$GAS_WEB_APP_URL"

VIDEO_DIR="$HOME/videos"
VIDEO_TMP="$VIDEO_DIR/current.new.mp4"
VIDEO_FINAL="$VIDEO_DIR/current.mp4"

mkdir -p "$VIDEO_DIR"

echo "=== 動画取得・配信システム ==="

# APIトークン入力
read -rsp "APIトークン: " API_TOKEN
echo

# GASから最新データを取得
echo "スプレッドシートから最新データを取得中..."

RESPONSE=$(curl -LfsS --get \
  --data-urlencode "row=latest" \
  --data-urlencode "token=$API_TOKEN" \
  "$GAS_API_URL")

if [ $? -ne 0 ]; then
    echo "GASへの接続に失敗しました"
    exit 1
fi

# JSON解析
URLS=$(printf '%s' "$RESPONSE" | python3 -c '
import json
import sys

try:
    data = json.load(sys.stdin)

    if not data.get("success"):
        raise ValueError(data.get("error", "データ取得に失敗しました"))

    video = data.get("videoUrl", "")
    audio = data.get("audioUrl", "")

    if not video or not audio:
        raise ValueError("映像URLまたは音声URLが空欄です")

    print(video)
    print(audio)

except Exception as e:
    print("JSON解析エラー: " + str(e), file=sys.stderr)
    sys.exit(1)
')

if [ $? -ne 0 ]; then
    echo "最新データを取得できませんでした"
    exit 1
fi

mapfile -t URL_LIST <<< "$URLS"

VIDEO_URL="${URL_LIST[0]}"
AUDIO_URL="${URL_LIST[1]}"

echo "最新データを取得しました"

rm -f "$VIDEO_TMP"

echo "=== 動画の取得を開始します ==="

ffmpeg -y \
  -reconnect 1 \
  -reconnect_streamed 1 \
  -reconnect_delay_max 10 \
  -i "$VIDEO_URL" \
  -reconnect 1 \
  -reconnect_streamed 1 \
  -reconnect_delay_max 10 \
  -i "$AUDIO_URL" \
  -map 0:v:0 \
  -map 1:a:0 \
  -c:v libx264 \
  -preset ultrafast \
  -pix_fmt yuv420p \
  -c:a aac \
  -b:a 128k \
  -movflags +faststart \
  "$VIDEO_TMP"

DOWNLOAD_STATUS=$?

if [ "$DOWNLOAD_STATUS" -ne 0 ] || [ ! -s "$VIDEO_TMP" ]; then
    echo "動画の取得に失敗しました"
    rm -f "$VIDEO_TMP"
    exit 1
fi

echo "=== 保存した動画を確認中 ==="

ffprobe -v error \
  -show_entries stream=codec_type \
  -of csv=p=0 \
  "$VIDEO_TMP" > "$VIDEO_DIR/check.txt"

if [ $? -ne 0 ] || \
   ! grep -q "video" "$VIDEO_DIR/check.txt" || \
   ! grep -q "audio" "$VIDEO_DIR/check.txt"; then
    echo "動画または音声を確認できません"
    rm -f "$VIDEO_TMP" "$VIDEO_DIR/check.txt"
    exit 1
fi

rm -f "$VIDEO_DIR/check.txt"

mv -f "$VIDEO_TMP" "$VIDEO_FINAL"

echo "動画の保存が完了しました"
ls -lh "$VIDEO_FINAL"
