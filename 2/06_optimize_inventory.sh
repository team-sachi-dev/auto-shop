#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# 06_optimize_inventory.sh - 売上データの分析と在庫・価格の最適化提案 (Claude)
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

require_vars GUMROAD_ACCESS_TOKEN ANTHROPIC_API_KEY
check_jq

# ============================================================
# Gumroadデータの取得
# ============================================================
echo "=== 在庫・売上データの取得中 ==="

PRODUCTS_JSON=$(curl -s --ssl-no-revoke -G "https://api.gumroad.com/v2/products" \
  --data-urlencode "access_token=${GUMROAD_ACCESS_TOKEN}")

SALES_JSON=$(curl -s --ssl-no-revoke -G "https://api.gumroad.com/v2/sales" \
  --data-urlencode "access_token=${GUMROAD_ACCESS_TOKEN}")

# 商品サマリーの構築
PRODUCTS_SUMMARY=$(echo "$PRODUCTS_JSON" | jq -r '
  if .success then
    .products[] |
    "商品名: \(.name) | 価格: \(.price)セント | 売上数: \(.sales_count // 0) | 公開: \(.published)"
  else
    "商品データ取得失敗: \(.message // "不明なエラー")"
  end
' 2>/dev/null || echo "商品データ取得失敗")

# 直近20件の売上サマリーの構築
SALES_SUMMARY=$(echo "$SALES_JSON" | jq -r '
  if .success then
    if (.sales | length) == 0 then
      "売上データなし"
    else
      .sales[0:20][] |
      "日時: \(.created_at[0:10]) | 商品: \(.product_name) | 金額: \(.price)セント"
    end
  else
    "売上データ取得失敗: \(.message // "不明なエラー")"
  end
' 2>/dev/null || echo "売上データ取得失敗")

PRODUCT_COUNT=$(echo "$PRODUCTS_JSON" | jq '.products | length' 2>/dev/null || echo "不明")
TOTAL_REVENUE=$(echo "$SALES_JSON" | jq '[.sales[].price] | add // 0' 2>/dev/null || echo "不明")

echo "商品数: ${PRODUCT_COUNT} 件 / 総売上: ${TOTAL_REVENUE} セント"

# ============================================================
# Claude APIへの分析依頼
# jq -n --arg を使って特殊文字を安全にエスケープ
# ============================================================
ANALYSIS_PROMPT="以下はGumroadオンラインストアの現在の状況です。

=== 商品一覧 (${PRODUCT_COUNT}件) ===
${PRODUCTS_SUMMARY}

=== 直近の売上 ===
${SALES_SUMMARY}

=== 総売上金額 ===
${TOTAL_REVENUE} セント

上記のデータを分析して、以下の観点で具体的な改善提案をしてください:
1. 売上が低い商品の価格調整の提案 (具体的な金額)
2. 商品説明文の改善ポイント (キーワードや訴求ポイントの追加)
3. 追加すべき商品カテゴリーの提案 (デジタルコンテンツとして売れやすいもの)
4. 収益改善のための具体的なアクションアイテム3つ

日本語で、実用的かつ具体的な提案をお願いします。"

echo ""
echo "=== Claude による売上分析中 ==="

PAYLOAD=$(jq -n \
  --arg model "claude-opus-4-6" \
  --arg content "$ANALYSIS_PROMPT" \
  '{
    model: $model,
    max_tokens: 2000,
    messages: [{ role: "user", content: $content }]
  }')

CLAUDE_RESPONSE=$(curl -s --ssl-no-revoke -X POST "https://api.anthropic.com/v1/messages" \
  -H "x-api-key: ${ANTHROPIC_API_KEY}" \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d "$PAYLOAD")

ERROR_TYPE=$(echo "$CLAUDE_RESPONSE" | jq -r '.error.type // ""')
if [[ -n "$ERROR_TYPE" ]]; then
  ERROR_MSG=$(echo "$CLAUDE_RESPONSE" | jq -r '.error.message // "不明なエラー"')
  echo "エラー: Claude API呼び出し失敗 [$ERROR_TYPE]: $ERROR_MSG" >&2
  exit 1
fi

RECOMMENDATIONS=$(echo "$CLAUDE_RESPONSE" | jq -r '.content[0].text')

# ============================================================
# 分析結果の表示と保存
# ============================================================
echo ""
echo "========================================"
echo "=== Claude の分析・最適化提案 ==="
echo "========================================"
echo "$RECOMMENDATIONS"
echo "========================================"

# 提案内容をファイルに保存
REPORT_FILE="${SCRIPT_DIR}/output/optimization_report_$(date +%Y%m%d_%H%M%S).md"
mkdir -p "${SCRIPT_DIR}/output"
{
  echo "# 在庫最適化レポート"
  echo ""
  echo "_生成日時: $(date '+%Y-%m-%d %H:%M:%S')_"
  echo ""
  echo "## 分析データ"
  echo ""
  echo "- 商品数: ${PRODUCT_COUNT} 件"
  echo "- 総売上: ${TOTAL_REVENUE} セント"
  echo ""
  echo "## Claude の提案"
  echo ""
  echo "$RECOMMENDATIONS"
} > "$REPORT_FILE"

echo ""
echo "レポートを保存しました: $REPORT_FILE"
echo "=== 分析完了 ==="
