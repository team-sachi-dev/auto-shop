#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# 03_visualize_sales.sh - 売上データの取得と可視化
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
# 一時ファイルの準備 (スクリプト終了時に自動削除)
# ============================================================
TMPFILE=$(mktemp /tmp/gumroad_sales_XXXXXX.json)
AGGFILE=$(mktemp /tmp/gumroad_agg_XXXXXX.txt)
trap 'rm -f "$TMPFILE" "$AGGFILE"' EXIT

USE_LOCAL=0

# ============================================================
# Gumroad APIから売上データを取得
# ============================================================
echo "=== 売上データの取得 ==="
echo "Gumroad APIに問い合わせ中..."

if curl -s --ssl-no-revoke -G "https://api.gumroad.com/v2/sales" \
    --data-urlencode "access_token=${GUMROAD_ACCESS_TOKEN}" \
    > "$TMPFILE" 2>/dev/null; then

  SUCCESS=$(jq -r '.success' "$TMPFILE" 2>/dev/null || echo "false")

  if [[ "$SUCCESS" == "true" ]]; then
    SALE_COUNT=$(jq '.sales | length' "$TMPFILE")
    echo "取得した売上件数: ${SALE_COUNT} 件"

    if [[ "$SALE_COUNT" -gt 0 ]]; then
      # 日付ごとに売上件数を集計
      jq -r '.sales[] | .created_at[0:10]' "$TMPFILE" \
        | sort | uniq -c \
        | awk '{print NR, $1}' \
        > "$AGGFILE"
    else
      echo "売上データがまだありません。"
      USE_LOCAL=1
    fi
  else
    MSG=$(jq -r '.message // "不明なエラー"' "$TMPFILE" 2>/dev/null || echo "不明なエラー")
    echo "警告: Gumroad APIエラー: $MSG" >&2
    USE_LOCAL=1
  fi
else
  echo "警告: Gumroad APIへの接続に失敗しました。" >&2
  USE_LOCAL=1
fi

# ============================================================
# フォールバック: sales_data.txt を使用
# ============================================================
if [[ $USE_LOCAL -eq 1 ]] || [[ ! -s "$AGGFILE" ]]; then
  LOCAL_DATA="${SCRIPT_DIR}/sales_data.txt"
  if [[ -f "$LOCAL_DATA" ]] && [[ -s "$LOCAL_DATA" ]]; then
    echo "ローカルの sales_data.txt を使用します。"
    cp "$LOCAL_DATA" "$AGGFILE"
    DATA_LABEL="期間 売上金額(円)"
  else
    echo "表示できるデータがありません。"
    exit 0
  fi
else
  DATA_LABEL="通番 日付 売上件数"
fi

# ============================================================
# 売上グラフの表示
# ============================================================
echo ""
echo "=== 売上推移 ==="

if command -v gnuplot &>/dev/null; then
  echo "gnuplot でグラフを描画中..."
  gnuplot -p -e "
    set terminal dumb size 80,20;
    set title '売上推移';
    set xlabel '期間';
    set ylabel '売上';
    set grid;
    plot '${AGGFILE}' using 1:2 with linespoints title '売上' pt 7 lw 2
  "
else
  # テキストテーブル表示
  echo "(gnuplot が見つからないためテキスト表示します)"
  echo ""
  printf "%-6s %-12s\n" "期間" "売上"
  printf "%-6s %-12s\n" "------" "------------"
  while IFS=' ' read -r period amount; do
    printf "%-6s %-12s\n" "$period" "$amount"
  done < "$AGGFILE"

  echo ""
  TOTAL=$(awk '{sum+=$2} END{print sum+0}' "$AGGFILE")
  echo "合計: $TOTAL"
fi

echo ""
echo "=== 売上データ表示完了 ==="
