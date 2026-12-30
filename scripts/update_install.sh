#!/bin/bash
# Smart Execute - mevcut kurulumu repo'dan güncelleyen script.
# Kullanım: scripts/update_install.sh [--to <dizin>]
#
# Yaptığı iş: mevcut kurulumu zaman damgalı yedekler, ana dosya + modüller +
# config şablonları + aiterm CLI'ı kopyalar, izinleri düzeltir, sürümü doğrular.
# Kullanıcı yapılandırmasına (~/.config/smart_execute) DOKUNMAZ.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

INSTALL_DIR="$HOME/.smart_execute"
if [[ "${1:-}" == "--to" && -n "${2:-}" ]]; then
    INSTALL_DIR="$2"
fi

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'

[[ -d "$INSTALL_DIR" ]] || {
    echo -e "${RED}❌ Kurulum dizini yok: $INSTALL_DIR (önce scripts/install.sh)${NC}"
    exit 1
}

BACKUP="${INSTALL_DIR}.bak.$(date +%Y%m%d%H%M%S)"
( umask 077; cp -R "$INSTALL_DIR" "$BACKUP" )
chmod 700 "$BACKUP" 2>/dev/null || true
echo -e "${YELLOW}⚠️  Yedek: $BACKUP${NC}"

cp "$PROJECT_ROOT/src/core/smart_execute_v2.zsh" "$INSTALL_DIR/"
for m in security cache providers cross_shell wizard msajan_bridge; do
    cp "$PROJECT_ROOT/src/modules/$m.zsh" "$INSTALL_DIR/"
done

mkdir -p "$INSTALL_DIR/config"
cp "$PROJECT_ROOT/config/blacklist.txt" "$PROJECT_ROOT/config/security.conf" "$INSTALL_DIR/config/"
# Kök kopyalar da güncel tutulur (eski yerleşimlerle uyumluluk)
cp "$PROJECT_ROOT/config/blacklist.txt" "$PROJECT_ROOT/config/security.conf" "$INSTALL_DIR/"

mkdir -p "$INSTALL_DIR/bin"
cp "$PROJECT_ROOT/src/core/aiterm" "$INSTALL_DIR/bin/aiterm"
chmod +x "$INSTALL_DIR/bin/aiterm"
chmod 700 "$INSTALL_DIR" "$INSTALL_DIR/config" 2>/dev/null || true

# Doğrulama: kurulu dosyalar repoyla aynı mı + CLI çalışıyor mu
status=0
check() {
    local installed="$1" source="$2"
    if cmp -s "$installed" "$source"; then
        return 0
    fi
    echo -e "${RED}❌ farklı: $(basename "$installed")${NC}"
    status=1
}

check "$INSTALL_DIR/smart_execute_v2.zsh" "$PROJECT_ROOT/src/core/smart_execute_v2.zsh"
for m in security cache providers cross_shell wizard msajan_bridge; do
    check "$INSTALL_DIR/$m.zsh" "$PROJECT_ROOT/src/modules/$m.zsh"
done
check "$INSTALL_DIR/bin/aiterm" "$PROJECT_ROOT/src/core/aiterm"
check "$INSTALL_DIR/config/blacklist.txt" "$PROJECT_ROOT/config/blacklist.txt"

if "$INSTALL_DIR/bin/aiterm" help >/dev/null 2>&1; then
    echo -e "${GREEN}✓ aiterm CLI çalışıyor${NC}"
else
    echo -e "${RED}❌ aiterm CLI hata verdi${NC}"; status=1
fi

echo ""
if [[ $status -eq 0 ]]; then
    echo -e "${GREEN}✅ Kurulum güncellendi: $INSTALL_DIR${NC}"
    echo "   Kara listeyi de tazelemek için: aiterm blacklist-refresh"
else
    echo -e "${RED}⚠️  Güncelleme tamamlanmadı (yukarıdaki farklara bakın)${NC}"
fi
exit $status
