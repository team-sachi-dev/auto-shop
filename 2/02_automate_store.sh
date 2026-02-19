#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# 02_automate_store.sh - 店舗運営の自動化 (メインオーケストレーター)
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

require_vars GUMROAD_ACCESS_TOKEN ANTHROPIC_API_KEY STABILITY_API_KEY

# ============================================================
# スクリプト実行ヘルパー
# ============================================================
run_script() {
  local script="$1"
  local description="$2"
  local path="${SCRIPT_DIR}/${script}"

  if [[ ! -f "$path" ]]; then
    echo "エラー: スクリプトが見つかりません: $path" >&2
    exit 1
  fi

  echo ""
  echo "========================================"
  echo "実行中: $description"
  echo "スクリプト: $script"
  echo "========================================"
  bash "$path"
  echo "完了: $description"
}

# ============================================================
# メイン処理
# ============================================================
echo "=== Gumroadストア自動化を開始します ==="
echo "実行時刻: $(date '+%Y-%m-%d %H:%M:%S')"

run_script "05_add_ai_products.sh"  "AI商品の生成とGumroad登録"
run_script "03_visualize_sales.sh"  "売上データの取得と可視化"
run_script "06_optimize_inventory.sh" "在庫・価格の最適化分析"

echo ""
echo "========================================"
echo "=== 全処理が完了しました ==="
echo "完了時刻: $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"
