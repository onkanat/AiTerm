#!/bin/zsh
# Smart Execute Configuration Wizard
# Bu dosya kurulum sihirbazını içerir. TEK uygulama: core'daki kopya kaldırıldı.
#
# NOT: zsh'in `read` yerleşiği `-p` KABUL ETMEZ ("read: -p: no coprocess").
# Prompt sözdizimi zsh'e özgüdür:  read -r "degisken?Metin: "

_create_config_wizard() {
    clear
    echo "╔════════════════════════════════════════════╗"
    echo "║         Smart Execute Kurulum Sihirbazı    ║"
    echo "╚════════════════════════════════════════════╝"
    echo ""

    echo "⚠️  ÖNEMLI GÜVENLİK UYARISI:"
    echo "Smart Execute bir LLM kullanarak komutlar üretir."
    echo "Bu potansiyel olarak tehlikeli olabilir."
    echo ""
    read -r "continue_setup?Devam etmek istiyor musunuz? [y/N]: "
    if [[ ! "$continue_setup" =~ ^[Yy]$ ]]; then
        echo "Kurulum iptal edildi."
        return 1
    fi

    echo ""
    echo "═══════════════════════════════════════════"
    echo "1. LLM Provider Seçimi"
    echo "═══════════════════════════════════════════"
    echo ""
    echo "Hangi LLM sağlayıcısını kullanmak istersiniz?"
    echo "1) Ollama (Yerel, ücretsiz)"
    echo "2) OpenAI API (Ücretli, güçlü)"
    echo "3) Anthropic Claude (Ücretli)"
    echo "4) Gemini (Google AI Studio / Google One Pro)"
    echo ""
    read -r "provider_choice?Seçiminiz [1-4]: "

    LLM_URL="${LLM_URL:-http://localhost:11434/api/generate}"
    LLM_MODEL="${LLM_MODEL:-gemma3:1b-it-qat}"

    case "$provider_choice" in
        2)
            LLM_PROVIDER="openai"
            echo "✓ OpenAI seçildi"
            _setup_openai_api
            ;;
        3)
            LLM_PROVIDER="anthropic"
            echo "✓ Anthropic seçildi"
            _setup_anthropic_api
            ;;
        4)
            LLM_PROVIDER="gemini"
            echo "✓ Gemini seçildi"
            _setup_gemini_api
            ;;
        *)
            LLM_PROVIDER="ollama"
            echo "✓ Ollama seçildi"
            read -r "ollama_model?Model adı [${LLM_MODEL}]: "
            [[ -n "$ollama_model" ]] && LLM_MODEL="$ollama_model"
            read -r "ollama_url?Ollama URL [${LLM_URL}]: "
            [[ -n "$ollama_url" ]] && LLM_URL="$ollama_url"
            ;;
    esac

    # Uzak (LAN) Ollama tamamen opsiyonel: boş bırakılırsa fallback zincirine girmez.
    echo ""
    read -r "remote_ollama?Uzak (LAN) Ollama adresi (boş = yok) [${OLLAMA_REMOTE_URL:-}]: "
    [[ -n "$remote_ollama" ]] && OLLAMA_REMOTE_URL="$remote_ollama"

    echo ""
    echo "═══════════════════════════════════════════"
    echo "2. Güvenlik Seviyesi"
    echo "═══════════════════════════════════════════"
    echo ""
    echo "Güvenlik seviyenizi seçin:"
    echo "1) Paranoid (Maksimum güvenlik, her komut için onay)"
    echo "2) Dengeli (Önerilen, orta risk komutlar için onay)"
    echo "3) Rahat (Minimum kontrol, sadece yüksek risk için onay)"
    echo ""
    read -r "security_choice?Seçiminiz [1-3]: "

    case "$security_choice" in
        1)
            SECURITY_LEVEL=1
            MAX_RISK_SCORE=1
            echo "✓ Paranoid güvenlik seviyesi seçildi"
            ;;
        3)
            SECURITY_LEVEL=3
            MAX_RISK_SCORE=5
            echo "✓ Rahat güvenlik seviyesi seçildi"
            ;;
        *)
            SECURITY_LEVEL=2
            MAX_RISK_SCORE=3
            echo "✓ Dengeli güvenlik seviyesi seçildi"
            ;;
    esac

    echo ""
    echo "═══════════════════════════════════════════"
    echo "3. Ek Özellikler"
    echo "═══════════════════════════════════════════"
    echo ""

    read -r "enable_cache?Cache özelliğini etkinleştir? [Y/n]: "
    [[ "$enable_cache" =~ ^[Nn]$ ]] && ENABLE_CACHE=false || ENABLE_CACHE=true

    read -r "enable_audit?Detaylı audit loglamasını etkinleştir? [Y/n]: "
    [[ "$enable_audit" =~ ^[Nn]$ ]] && ENABLE_AUDIT_LOG=false || ENABLE_AUDIT_LOG=true

    read -r "enable_anomaly?Anomali tespitini etkinleştir? [Y/n]: "
    [[ "$enable_anomaly" =~ ^[Nn]$ ]] && ENABLE_ANOMALY_DETECTION=false || ENABLE_ANOMALY_DETECTION=true

    # Geçmiş bağlamı sağlayıcıya gönderilir; veri hassasiyeti yüksekse kapatılabilir.
    read -r "history_ctx?Kabuk geçmişi bağlamı gönderilsin mi? [Y/n]: "
    [[ "$history_ctx" =~ ^[Nn]$ ]] && SMART_EXECUTE_HISTORY_CONTEXT=false || SMART_EXECUTE_HISTORY_CONTEXT=true

    echo ""
    echo "═══════════════════════════════════════════"
    echo "4. Yapılandırma Özeti"
    echo "═══════════════════════════════════════════"
    echo ""
    echo "LLM Provider: ${LLM_PROVIDER}"
    echo "LLM Model: ${LLM_MODEL}"
    echo "LLM URL: ${LLM_URL}"
    echo "Uzak Ollama: ${OLLAMA_REMOTE_URL:-(yok)}"
    echo "Güvenlik Seviyesi: ${SECURITY_LEVEL} (MAX_RISK_SCORE=${MAX_RISK_SCORE})"
    echo "Cache: ${ENABLE_CACHE}"
    echo "Audit Log: ${ENABLE_AUDIT_LOG}"
    echo "Anomali Tespiti: ${ENABLE_ANOMALY_DETECTION}"
    echo "Geçmiş Bağlamı: ${SMART_EXECUTE_HISTORY_CONTEXT}"
    echo ""

    read -r "confirm_config?Bu ayarlarla devam etmek istiyor musunuz? [Y/n]: "
    if [[ "$confirm_config" =~ ^[Nn]$ ]]; then
        echo "Kurulum iptal edildi."
        return 1
    fi

    _save_configuration
    [[ "$(whence -w _refresh_model_map 2>/dev/null)" == *function* ]] && _refresh_model_map

    echo ""
    echo "✅ Kurulum tamamlandı!"
    echo "Smart Execute artık kullanıma hazır."
    echo ""
    echo "Kullanım örnekleri:"
    echo "  @ masaüstündeki txt dosyalarını listele"
    echo "  @? ls -la"
    echo "  /ls (doğrudan çalıştır)"
    echo ""
}

# API anahtarı dosyaya 600 izinle yazılır; yapılandırma dosyasına ASLA yazılmaz.
_store_api_key() {
    local name="$1"
    local value="$2"
    local dir="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
    mkdir -p "$dir"
    chmod 700 "$dir" 2>/dev/null
    local target="$dir/${name}_api_key"
    ( umask 077; print -r -- "$value" > "$target" )
    chmod 600 "$target" 2>/dev/null
    echo "✓ ${name} API key kaydedildi: $target (600)"
}

_setup_openai_api() {
    echo ""
    echo "OpenAI API Key kurulumu:"
    echo "1. https://platform.openai.com/api-keys adresinden API key alın"
    echo "2. API key'inizi girin (görünmeyecektir)"
    echo ""
    read -rs "openai_api_key?OpenAI API Key: "
    echo ""

    if [[ -n "$openai_api_key" ]]; then
        _store_api_key openai "$openai_api_key"
        export OPENAI_API_KEY="$openai_api_key"
        read -r "openai_model?Model [${OPENAI_MODEL:-gpt-4o-mini}]: "
        [[ -n "$openai_model" ]] && OPENAI_MODEL="$openai_model"
    else
        echo "⚠️  API key girilmedi, Ollama'ya geri dönülüyor"
        LLM_PROVIDER="ollama"
    fi
}

_setup_anthropic_api() {
    echo ""
    echo "Anthropic API Key kurulumu:"
    echo "1. https://console.anthropic.com/ adresinden API key alın"
    echo "2. API key'inizi girin (görünmeyecektir)"
    echo ""
    read -rs "anthropic_api_key?Anthropic API Key: "
    echo ""

    if [[ -n "$anthropic_api_key" ]]; then
        _store_api_key anthropic "$anthropic_api_key"
        export ANTHROPIC_API_KEY="$anthropic_api_key"
        read -r "anthropic_model?Model [${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}]: "
        [[ -n "$anthropic_model" ]] && ANTHROPIC_MODEL="$anthropic_model"
    else
        echo "⚠️  API key girilmedi, Ollama'ya geri dönülüyor"
        LLM_PROVIDER="ollama"
    fi
}

_setup_gemini_api() {
    echo ""
    echo "Gemini API Key kurulumu:"
    echo "1. https://aistudio.google.com/apikey adresinden anahtar alın"
    echo "2. Anahtarı girin (görünmeyecektir)"
    echo ""
    read -rs "gemini_api_key?Gemini API Key: "
    echo ""

    if [[ -n "$gemini_api_key" ]]; then
        _store_api_key gemini "$gemini_api_key"
        export GEMINI_API_KEY="$gemini_api_key"
        read -r "gemini_model?Model [${GEMINI_MODEL:-gemini-3.1-pro-preview}]: "
        [[ -n "$gemini_model" ]] && GEMINI_MODEL="$gemini_model"
    else
        echo "⚠️  API key girilmedi, Ollama'ya geri dönülüyor"
        LLM_PROVIDER="ollama"
    fi
}

_save_configuration() {
    local dir="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
    mkdir -p "$dir"
    chmod 700 "$dir" 2>/dev/null
    local conf="$dir/.smart_execute_security.conf"

    ( umask 077; cat > "$conf" << EOF
# Smart Execute Security Configuration
# Bu dosya kurulum sihirbazı tarafından oluşturulmuştur.
# API anahtarları BURADA tutulmaz: <saglayici>_api_key dosyaları (600) veya
# ortam değişkenleri kullanılır.

# LLM Provider Settings
LLM_PROVIDER="${LLM_PROVIDER:-ollama}"
FALLBACK_PROVIDER="ollama"
LLM_URL="${LLM_URL:-http://localhost:11434/api/generate}"
LLM_MODEL="${LLM_MODEL:-gemma3:1b-it-qat}"
LLM_TIMEOUT=${LLM_TIMEOUT:-60}
OLLAMA_API_MODE="${OLLAMA_API_MODE:-chat}"
OLLAMA_THINK="${OLLAMA_THINK:-false}"
OLLAMA_JSON_SCHEMA="${OLLAMA_JSON_SCHEMA:-true}"
MAX_CALLS_PER_SESSION=${MAX_CALLS_PER_SESSION:-30}
MAX_WALL_TIME_PER_SESSION=${MAX_WALL_TIME_PER_SESSION:-90}
MAX_COST_PER_SESSION=${MAX_COST_PER_SESSION:-0}
MAX_FORMAT_RETRIES=${MAX_FORMAT_RETRIES:-2}
MAX_FORMAT_ERRORS=${MAX_FORMAT_ERRORS:-3}
SMART_EXECUTE_TRACE=${SMART_EXECUTE_TRACE:-0}
SMART_EXECUTE_TRACE_FILE="${SMART_EXECUTE_TRACE_FILE:-}"
OLLAMA_REMOTE_URL="${OLLAMA_REMOTE_URL:-}"
OPENAI_MODEL="${OPENAI_MODEL:-gpt-4o-mini}"
ANTHROPIC_MODEL="${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}"
GEMINI_MODEL="${GEMINI_MODEL:-gemini-3.1-pro-preview}"

# Security Settings
SECURITY_LEVEL=${SECURITY_LEVEL:-2}
MAX_COMMAND_LENGTH=${MAX_COMMAND_LENGTH:-1000}
MAX_RISK_SCORE=${MAX_RISK_SCORE:-3}
RATE_LIMIT_PER_MINUTE=${RATE_LIMIT_PER_MINUTE:-20}
SESSION_TIMEOUT=${SESSION_TIMEOUT:-1800}

# Feature Flags
ENABLE_CACHE=${ENABLE_CACHE:-true}
ENABLE_AUDIT_LOG=${ENABLE_AUDIT_LOG:-true}
ENABLE_ANOMALY_DETECTION=${ENABLE_ANOMALY_DETECTION:-true}
ENABLE_SANDBOX=false
SMART_EXECUTE_HISTORY_CONTEXT=${SMART_EXECUTE_HISTORY_CONTEXT:-true}

# Cache Settings
CACHE_TTL=${CACHE_TTL:-3600}
CACHE_MAX_ENTRIES=${CACHE_MAX_ENTRIES:-500}

# Log Retention
LOG_RETENTION_DAYS=30
EOF
    )
    chmod 600 "$conf" 2>/dev/null

    echo "✓ Yapılandırma dosyası kaydedildi: $conf"
}

# Test kurulumu
_test_installation() {
    echo ""
    echo "═══════════════════════════════════════════"
    echo "Kurulum Testi"
    echo "═══════════════════════════════════════════"
    echo ""

    local missing_tools=()
    for tool in curl jq perl; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            missing_tools+=("$tool")
        fi
    done

    if [[ ${#missing_tools[@]} -gt 0 ]]; then
        echo "❌ Eksik araçlar: ${missing_tools[*]}"
        echo "Lütfen bu araçları kurun ve tekrar deneyin."
        return 1
    fi

    echo "✓ Gerekli araçlar mevcut"

    if [[ "${LLM_PROVIDER}" == "ollama" ]]; then
        local base="${LLM_URL%/api/generate}"
        if curl -s --max-time 5 "${base}/api/tags" >/dev/null 2>&1; then
            echo "✓ Ollama bağlantısı başarılı (${base})"
        else
            echo "⚠️  Ollama bağlantısı başarısız (${base}) - Ollama çalışıyor mu?"
        fi
    else
        echo "ℹ️  Sağlayıcı: ${LLM_PROVIDER} (anahtar: ortam değişkeni veya 600 dosya)"
    fi

    echo "✓ Kurulum testi tamamlandı"
}
