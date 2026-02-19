#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# 04_manage_inventory.sh - Gumroad商品一覧の確認と在庫管理
# 文字コード: UTF-8 (BOMなし) / 改行コード: LF

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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

require_vars GUMROAD_ACCESS_TOKEN
check_jq

# ============================================================
# Gumroad商品リストの取得
# ============================================================
echo "=== Gumroad 商品一覧 ==="
echo "商品データを取得中..."

RESPONSE=$(curl -s --ssl-no-revoke -G "https://api.gumroad.com/v2/products" \
  --data-urlencode "access_token=${GUMROAD_ACCESS_TOKEN}")

SUCCESS=$(echo "$RESPONSE" | jq -r '.success')
if [[ "$SUCCESS" != "true" ]]; then
  MSG=$(echo "$RESPONSE" | jq -r '.message // "不明なエラー"')
  echo "エラー: 商品一覧の取得に失敗しました: $MSG" >&2
  exit 1
fi

PRODUCT_COUNT=$(echo "$RESPONSE" | jq '.products | length')
echo "登録商品数: ${PRODUCT_COUNT} 件"
echo ""

# ============================================================
# 商品一覧のテーブル表示
# ============================================================
printf "%-32s %8s %6s %s\n" "商品名" "価格(¢)" "売上数" "商品ID"
printf "%-32s %8s %6s %s\n" "--------------------------------" "--------" "------" "--------------------"

ZERO_SALES=0

while IFS= read -r product; do
  NAME=$(echo "$product"      | jq -r '.name')
  PRICE=$(echo "$product"     | jq -r '.price // 0')
  SALES=$(echo "$product"     | jq -r '.sales_count // 0')
  PID=$(echo "$product"       | jq -r '.id')
  PUBLISHED=$(echo "$product" | jq -r '.published')

  # 商品名を32文字に切り詰める
  SHORT_NAME="${NAME:0:32}"
  STATUS_SUFFIX=""
  [[ "$PUBLISHED" != "true" ]] && STATUS_SUFFIX=" [非公開]"

  printf "%-32s %8s %6s %s%s\n" "$SHORT_NAME" "${PRICE}" "${SALES}" "$PID" "$STATUS_SUFFIX"

  if [[ "${SALES}" -eq 0 ]]; then
    ZERO_SALES=$((ZERO_SALES + 1))
    echo "  => 注意: 売上0件 — 説明文・価格・サムネイルの見直しを検討してください"
  fi
done < <(echo "$RESPONSE" | jq -c '.products[]')

# ============================================================
# サマリー
# ============================================================
echo ""
echo "=== サマリー ==="
echo "  総商品数:          ${PRODUCT_COUNT} 件"
echo "  売上0件の商品:     ${ZERO_SALES} 件"
echo ""
echo "管理画面: https://app.gumroad.com/products"
echo "=== 商品一覧の表示完了 ==="
