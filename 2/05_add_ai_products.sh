#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# 05_add_ai_products.sh - AI商品の生成 (Claude + Stability AI) とGumroad登録
# 文字コード: UTF-8 (BOMなし) / 改行コード: LF

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="${SCRIPT_DIR}/output"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# .envファイルの読み込み
if [[ -f "${SCRIPT_DIR}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${SCRIPT_DIR}/.env"
  set +a
fi

# ============================================================
# 必須環境変数・依存ツールの確認
# ============================================================
require_vars() {
  local missing=0
  for var in "$@"; do
    if [[ -z "${!var:-}" ]]; then
      echo "エラー: 環境変数 $var が設定されていません。" >&2
      missing=1
    fi
  done
  if [[ $missing -ne 0 ]]; then
    echo ".env ファイルを確認してください。テンプレート: .env.example" >&2
    exit 1
  fi
}

check_jq() {
  if ! command -v jq &>/dev/null; then
    echo "エラー: jq がインストールされていません。" >&2
    echo "インストール方法: scoop install jq  または  winget install jqlang.jq" >&2
    exit 1
  fi
}

require_vars GUMROAD_ACCESS_TOKEN ANTHROPIC_API_KEY STABILITY_API_KEY
check_jq

mkdir -p "$OUTPUT_DIR"

# グローバル変数 (関数からの戻り値用)
LAST_PRODUCT_URL=""
LAST_PRODUCT_ID=""
EBOOK_FILE=""
ARTWORK_FILE=""
FASHION_FILE=""
EBOOK_URL=""
ARTWORK_URL=""
FASHION_URL=""

# ============================================================
# Claude API 呼び出し関数
# jq -n --arg を使うことで特殊文字を安全にエスケープ
# ============================================================
call_claude() {
  local system_prompt="$1"
  local user_message="$2"
  local max_tokens="${3:-1000}"

  local payload
  payload=$(jq -n \
    --arg model "claude-opus-4-6" \
    --arg system "$system_prompt" \
    --arg content "$user_message" \
    --argjson max_tokens "$max_tokens" \
    '{
      model: $model,
      max_tokens: $max_tokens,
      system: $system,
      messages: [{ role: "user", content: $content }]
    }')

  local response
  response=$(curl -s --ssl-no-revoke -X POST "https://api.anthropic.com/v1/messages" \
    -H "x-api-key: ${ANTHROPIC_API_KEY}" \
    -H "anthropic-version: 2023-06-01" \
    -H "content-type: application/json" \
    -d "$payload")

  # エラーチェック
  local error_type
  error_type=$(echo "$response" | jq -r '.error.type // ""')
  if [[ -n "$error_type" ]]; then
    local error_msg
    error_msg=$(echo "$response" | jq -r '.error.message // "不明なエラー"')
    echo "Claude APIエラー [$error_type]: $error_msg" >&2
    return 1
  fi

  echo "$response" | jq -r '.content[0].text'
}

# ============================================================
# Gumroad商品作成関数
# ============================================================
create_gumroad_product() {
  local name="$1"
  local price_cents="$2"
  local description="$3"

  echo "  Gumroad商品を作成中: ${name:0:40}..."

  local response
  response=$(curl -s --ssl-no-revoke -X POST "https://api.gumroad.com/v2/products" \
    -d "access_token=${GUMROAD_ACCESS_TOKEN}" \
    --data-urlencode "name=${name}" \
    -d "price=${price_cents}" \
    --data-urlencode "description=${description}")

  local success
  success=$(echo "$response" | jq -r '.success')

  if [[ "$success" != "true" ]]; then
    local msg
    msg=$(echo "$response" | jq -r '.message // "不明なエラー"')
    echo "  エラー: Gumroad商品作成失敗: $msg" >&2
    LAST_PRODUCT_URL=""
    LAST_PRODUCT_ID=""
    return 1
  fi

  LAST_PRODUCT_ID=$(echo "$response" | jq -r '.product.id')
  LAST_PRODUCT_URL=$(echo "$response" | jq -r '.product.short_url')
  echo "  完了! URL: $LAST_PRODUCT_URL"
}

# ============================================================
# Step 1: 電子書籍の生成 (Claude API)
# ============================================================
generate_ebook() {
  local outfile="${OUTPUT_DIR}/ebook_${TIMESTAMP}.md"
  echo "電子書籍コンテンツを Claude で生成中..."

  local content
  content=$(call_claude \
    "あなたはプロの日本語ライターです。読者に実践的な価値を提供するセルフヘルプコンテンツを書いてください。" \
    "「毎日の習慣で人生を変える: 生産性向上のための10のステップ」という電子書籍の第1章を約500語で書いてください。マークダウン形式で、見出しと箇条書きを使って読みやすくしてください。" \
    "1500")

  {
    echo "# 毎日の習慣で人生を変える: 生産性向上のための10のステップ"
    echo ""
    echo "_生成日時: $(date '+%Y-%m-%d %H:%M:%S')_"
    echo ""
    echo "$content"
  } > "$outfile"

  echo "  保存完了: $outfile"
  EBOOK_FILE="$outfile"
}

# ============================================================
# Step 2: アートワークの生成 (Stability AI)
# base64デコードは GNU coreutils の base64 -d を使用
# ============================================================
generate_artwork() {
  local outfile="${OUTPUT_DIR}/artwork_${TIMESTAMP}.png"
  echo "アートワークを Stability AI で生成中..."

  local payload
  payload=$(jq -n '{
    text_prompts: [
      { text: "impressionist landscape painting, golden hour, rolling hills, oil on canvas style, masterpiece quality, high detail", weight: 1 },
      { text: "blurry, low quality, watermark, signature, ugly", weight: -1 }
    ],
    cfg_scale: 7,
    height: 1024,
    width: 1024,
    samples: 1,
    steps: 30
  }')

  local response
  response=$(curl -s --ssl-no-revoke -X POST \
    "https://api.stability.ai/v1/generation/stable-diffusion-xl-1024-v1-0/text-to-image" \
    -H "Authorization: Bearer ${STABILITY_API_KEY}" \
    -H "Content-Type: application/json" \
    -H "Accept: application/json" \
    -d "$payload")

  # エラーチェック: 成功時は .artifacts[0] が存在する
  if ! echo "$response" | jq -e '.artifacts[0]' &>/dev/null; then
    local msg
    msg=$(echo "$response" | jq -r '.message // "不明なエラー"')
    echo "  Stability AI エラー: $msg" >&2
    return 1
  fi

  # base64デコードしてPNGとして保存
  echo "$response" | jq -r '.artifacts[0].base64' | base64 -d > "$outfile"

  echo "  保存完了: $outfile"
  ARTWORK_FILE="$outfile"
}

# ============================================================
# Step 3: ファッションデザインの生成 (Claude API)
# ============================================================
generate_fashion() {
  local outfile="${OUTPUT_DIR}/fashion_${TIMESTAMP}.md"
  echo "ファッションデザインコンセプトを Claude で生成中..."

  local content
  content=$(call_claude \
    "あなたはプロのファッションデザイナーです。トレンドを取り入れた独創的なデザインコンセプトを書いてください。" \
    "2025年春夏シーズンのミニマリストスタイルにインスパイアされたファッションコレクション「静寂の輪郭」のデザインコンセプト、素材選び、コーディネート提案を詳しく説明してください。マークダウン形式で約400語。" \
    "1200")

  {
    echo "# ファッションデザイン: 静寂の輪郭 (2025 Spring/Summer)"
    echo ""
    echo "_生成日時: $(date '+%Y-%m-%d %H:%M:%S')_"
    echo ""
    echo "$content"
  } > "$outfile"

  echo "  保存完了: $outfile"
  FASHION_FILE="$outfile"
}

# ============================================================
# メイン処理
# ============================================================
echo "=== AI商品生成とGumroad登録を開始します ==="
echo "生成時刻: $(date '+%Y-%m-%d %H:%M:%S')"
echo ""

# --- コンテンツ生成 ---
echo "--- コンテンツ生成フェーズ ---"
generate_ebook
generate_artwork
generate_fashion

# --- Gumroad登録 ---
echo ""
echo "--- Gumroad商品登録フェーズ ---"

create_gumroad_product \
  "毎日の習慣で人生を変える: 生産性向上のための10のステップ (AI生成電子書籍)" \
  "980" \
  "AIが生成した実践的なセルフヘルプ電子書籍です。毎日の習慣改善で生産性を高める10のステップを解説。マークダウン形式・PDF変換可能。購入後にファイルをお届けします。"
EBOOK_URL="${LAST_PRODUCT_URL:-}"

create_gumroad_product \
  "印象派風デジタルアートワーク (Stability AI生成 1024x1024px)" \
  "1500" \
  "Stability AIで生成した高品質な印象派スタイルの風景アートワークです。1024x1024px PNG形式・商用利用可能なライセンス付き。購入後にファイルをお届けします。"
ARTWORK_URL="${LAST_PRODUCT_URL:-}"

create_gumroad_product \
  "2025春夏コレクション「静寂の輪郭」デザインコンセプトブック (AI生成)" \
  "680" \
  "AIが生成したファッションデザインコンセプトブックです。ミニマリストスタイルの2025年春夏コレクションのデザイン詳細、素材選び、コーディネート提案を収録。マークダウン形式。"
FASHION_URL="${LAST_PRODUCT_URL:-}"

# --- サマリー ---
echo ""
echo "========================================"
echo "=== 生成ファイル一覧 ==="
echo "  電子書籍:             ${EBOOK_FILE:-生成失敗}"
echo "  アートワーク:         ${ARTWORK_FILE:-生成失敗}"
echo "  ファッションデザイン: ${FASHION_FILE:-生成失敗}"
echo ""
echo "=== Gumroad商品URL ==="
echo "  電子書籍:             ${EBOOK_URL:-登録失敗}"
echo "  アートワーク:         ${ARTWORK_URL:-登録失敗}"
echo "  ファッションデザイン: ${FASHION_URL:-登録失敗}"
echo ""
echo "注意: ファイルのアップロードはGumroadダッシュボードから手動で行ってください。"
echo "      管理画面: https://app.gumroad.com/products"
echo "========================================"
