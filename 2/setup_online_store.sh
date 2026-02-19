#!/usr/bin/env bash
# -*- coding: utf-8 -*-
# setup_online_store.sh - 初回セットアップ: 依存ツールの確認と環境準備
# 文字コード: UTF-8 (BOMなし) / 改行コード: LF

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MISSING_DEPS=0

# ============================================================
# 依存ツール確認
# ============================================================
check_dependency() {
  local cmd="$1"
  local label="$2"
  local install_hint="$3"
  if command -v "$cmd" &>/dev/null; then
    local ver
    ver=$("$cmd" --version 2>&1 | head -1)
    printf "  [OK]      %-10s %s\n" "$label:" "$ver"
  else
    printf "  [MISSING] %-10s インストールが必要: %s\n" "$label:" "$install_hint"
    MISSING_DEPS=1
  fi
}

echo "=== 依存ツールの確認 ==="
check_dependency curl    "curl"    "https://curl.se/"
check_dependency jq      "jq"      "scoop install jq  または  winget install jqlang.jq"
check_dependency gnuplot "gnuplot" "scoop install gnuplot  または  winget install gnuplot"
check_dependency base64  "base64"  "Git Bash / MSYS2 に同梱済みのはずです"

# python は py (Windows launcher) または python の両方を試す
if command -v py &>/dev/null; then
  printf "  [OK]      %-10s %s\n" "python:" "$(py --version 2>&1)"
elif command -v python &>/dev/null; then
  printf "  [OK]      %-10s %s\n" "python:" "$(python --version 2>&1)"
else
  printf "  [MISSING] %-10s インストールが必要: %s\n" "python:" "https://www.python.org/downloads/"
  MISSING_DEPS=1
fi

# ============================================================
# output/ ディレクトリの作成
# ============================================================
echo ""
echo "=== ディレクトリの準備 ==="
mkdir -p "${SCRIPT_DIR}/output"
echo "  output/ ディレクトリを確認しました"

# ============================================================
# .gitignore の作成 (APIキーを誤ってcommitしないため)
# ============================================================
GITIGNORE="${SCRIPT_DIR}/.gitignore"
if [[ ! -f "$GITIGNORE" ]]; then
  printf '.env\noutput/\n' > "$GITIGNORE"
  echo "  .gitignore を作成しました (.env と output/ を除外)"
else
  echo "  .gitignore はすでに存在します"
fi

# ============================================================
# .env.example の作成
# シングルクォートの ENVEOF で囲むことで $() の展開を防ぐ
# ============================================================
ENV_EXAMPLE="${SCRIPT_DIR}/.env.example"
if [[ ! -f "$ENV_EXAMPLE" ]]; then
  cat > "$ENV_EXAMPLE" << 'ENVEOF'
# Gumroad APIアクセストークン
# 取得先: https://app.gumroad.com/settings/advanced → "Access token"
GUMROAD_ACCESS_TOKEN=your_gumroad_access_token_here

# Anthropic API キー (Claude)
# 取得先: https://console.anthropic.com/settings/api-keys
ANTHROPIC_API_KEY=your_anthropic_api_key_here

# Stability AI API キー
# 取得先: https://platform.stability.ai/account/keys
STABILITY_API_KEY=your_stability_api_key_here
ENVEOF
  echo "  .env.example を作成しました"
else
  echo "  .env.example はすでに存在します"
fi

# ============================================================
# 完了メッセージ
# ============================================================
echo ""
echo "=== セットアップ完了 ==="
echo ""
echo "次のステップ:"
echo "  1. cp \"${SCRIPT_DIR}/.env.example\" \"${SCRIPT_DIR}/.env\""
echo "  2. .env を編集して各APIキーを入力"
echo "  3. bash 01_create_store.sh    # 初期商品の作成 (任意)"
echo "  4. bash 02_automate_store.sh  # 全自動化の実行"
echo ""

if [[ $MISSING_DEPS -eq 1 ]]; then
  echo "警告: 不足しているツールがあります。上記のインストール方法を参照してください。"
  echo "      jq は必須です。gnuplot は売上グラフ表示に必要です (なくても動作します)。"
  exit 1
fi
