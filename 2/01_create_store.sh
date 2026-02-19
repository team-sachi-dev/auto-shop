#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# 01_create_store.sh - Gumroadストアへの初期商品作成
# 文字コード: UTF-8 (BOMなし) / 改行コード: LF

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# .envファイルの読み込み (未設定の変数のみ上書きしない)
if [[ -f "${SCRIPT_DIR}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${SCRIPT_DIR}/.env"
  set +a
fi

# ============================================================
# 必須環境変数の確認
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

require_vars GUMROAD_ACCESS_TOKEN
check_jq

GUMROAD_API="https://api.gumroad.com/v2"

# ============================================================
# 商品作成関数
# ============================================================
create_product() {
  local name="$1"
  local price_cents="$2"   # 価格 (セント単位: 980 = $9.80)
  local description="$3"

  echo ""
  echo "商品を作成中: $name"

  local response
  response=$(curl -s --ssl-no-revoke -X POST "${GUMROAD_API}/products" \
    -d "access_token=${GUMROAD_ACCESS_TOKEN}" \
    --data-urlencode "name=${name}" \
    -d "price=${price_cents}" \
    --data-urlencode "description=${description}")

  local success
  success=$(echo "$response" | jq -r '.success')

  if [[ "$success" != "true" ]]; then
    local msg
    msg=$(echo "$response" | jq -r '.message // "不明なエラー"')
    echo "  エラー: 商品作成に失敗しました: $msg" >&2
    return 1
  fi

  local product_id short_url
  product_id=$(echo "$response" | jq -r '.product.id')
  short_url=$(echo "$response"  | jq -r '.product.short_url')

  echo "  作成完了!"
  echo "  商品ID: $product_id"
  echo "  URL:    $short_url"
}

# ============================================================
# サンプル商品の作成
# ============================================================
echo "=== Gumroad 初期商品の作成 ==="

create_product \
  "AIが教えるデジタルマーケティング入門" \
  "980" \
  "AIが生成したデジタルマーケティングの基礎を学ぶための電子書籍です。SEO、SNS運用、メールマーケティングなどを網羅しています。"

create_product \
  "瞑想と生産性向上ガイド" \
  "780" \
  "毎日の瞑想習慣があなたの集中力と生産性をどのように変えるかを解説したセルフヘルプガイドです。"

create_product \
  "AIアート入門コレクション" \
  "1200" \
  "Stability AIで生成された印象派スタイルのデジタルアート作品集です。高解像度PNG形式・商用利用可能。"

echo ""
echo "=== 商品作成完了 ==="
echo "Gumroad管理画面でファイルをアップロードしてください:"
echo "  https://app.gumroad.com/products"
