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

_wiz_escape_val() {
    local v="$1"
    if [[ "$v" == *$'\n'* || "$v" == *$'\r'* ]]; then
        print -r -- "❌ Hata: Yapılandırma değeri satır sonu içeremez." >&2
        return 1
    fi
    v="${v//\\/\\\\}"
    v="${v//\"/\\\"}"
    v="${v//\$/\\\$}"
    v="${v//\`/\\\`}"
    print -r -- "$v"
}

_wiz_uint() {
    local v="$1" def="$2"
    [[ "$v" == <-> ]] && print -r -- "$v" || print -r -- "$def"
}

_wiz_ufloat() {
    local v="$1" def="$2" _re='^[0-9]+(\.[0-9]+)?$'
    [[ "$v" =~ $_re ]] && print -r -- "$v" || print -r -- "$def"
}

_wiz_bool() {
    local v="$1" def="$2"
    case "$v" in
        true|false|0|1) print -r -- "$v" ;;
        *) print -r -- "$def" ;;
    esac
}

_save_configuration() {
    local dir="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
    mkdir -p -m 700 "$dir"
    chmod 700 "$dir" 2>/dev/null
    local conf="$dir/.smart_execute_security.conf"

    local v_prov v_url v_model v_omode v_othink v_oschema v_tfile v_rem v_oai v_ant v_gem
    v_prov=$(_wiz_escape_val "${LLM_PROVIDER:-ollama}") || return 1
    v_url=$(_wiz_escape_val "${LLM_URL:-http://localhost:11434/api/generate}") || return 1
    v_model=$(_wiz_escape_val "${LLM_MODEL:-gemma3:1b-it-qat}") || return 1
    v_omode=$(_wiz_escape_val "${OLLAMA_API_MODE:-chat}") || return 1
    v_othink=$(_wiz_escape_val "${OLLAMA_THINK:-false}") || return 1
    v_oschema=$(_wiz_bool "${OLLAMA_JSON_SCHEMA:-true}" "true")
    v_tfile=$(_wiz_escape_val "${SMART_EXECUTE_TRACE_FILE:-}") || return 1
    v_rem=$(_wiz_escape_val "${OLLAMA_REMOTE_URL:-}") || return 1
    v_oai=$(_wiz_escape_val "${OPENAI_MODEL:-gpt-4o-mini}") || return 1
    v_ant=$(_wiz_escape_val "${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}") || return 1
    v_gem=$(_wiz_escape_val "${GEMINI_MODEL:-gemini-3.1-pro-preview}") || return 1

    local n_timeout n_calls n_wall n_cost n_fret n_ferr n_trace n_seclvl n_maxlen n_maxrisk n_rate n_stimeout n_ttl n_maxent
    n_timeout=$(_wiz_uint "${LLM_TIMEOUT:-60}" "60")
    n_calls=$(_wiz_uint "${MAX_CALLS_PER_SESSION:-30}" "30")
    n_wall=$(_wiz_uint "${MAX_WALL_TIME_PER_SESSION:-90}" "90")
    n_cost=$(_wiz_ufloat "${MAX_COST_PER_SESSION:-0}" "0")
    n_fret=$(_wiz_uint "${MAX_FORMAT_RETRIES:-2}" "2")
    n_ferr=$(_wiz_uint "${MAX_FORMAT_ERRORS:-3}" "3")
    n_trace=$(_wiz_bool "${SMART_EXECUTE_TRACE:-0}" "0")
    n_seclvl=$(_wiz_uint "${SECURITY_LEVEL:-2}" "2")
    n_maxlen=$(_wiz_uint "${MAX_COMMAND_LENGTH:-1000}" "1000")
    n_maxrisk=$(_wiz_uint "${MAX_RISK_SCORE:-3}" "3")
    n_rate=$(_wiz_uint "${RATE_LIMIT_PER_MINUTE:-20}" "20")
    n_stimeout=$(_wiz_uint "${SESSION_TIMEOUT:-1800}" "1800")
    n_ttl=$(_wiz_uint "${CACHE_TTL:-3600}" "3600")
    n_maxent=$(_wiz_uint "${CACHE_MAX_ENTRIES:-500}" "500")

    local b_cache b_audit b_anom b_hist
    b_cache=$(_wiz_bool "${ENABLE_CACHE:-true}" "true")
    b_audit=$(_wiz_bool "${ENABLE_AUDIT_LOG:-true}" "true")
    b_anom=$(_wiz_bool "${ENABLE_ANOMALY_DETECTION:-true}" "true")
    b_hist=$(_wiz_bool "${SMART_EXECUTE_HISTORY_CONTEXT:-true}" "true")

    local tmp_conf
    tmp_conf=$(umask 077; mktemp "$dir/.conf.XXXXXX") || return 1
    {
        print -r -- '# Smart Execute Security Configuration'
        print -r -- '# Bu dosya kurulum sihirbazı tarafından oluşturulmuştur.'
        print -r -- '# API anahtarları BURADA tutulmaz: <saglayici>_api_key dosyaları (600) veya'
        print -r -- '# ortam değişkenleri kullanılır.'
        print -r -- ''
        print -r -- '# LLM Provider Settings'
        print -r -- "LLM_PROVIDER=\"${v_prov}\""
        print -r -- 'FALLBACK_PROVIDER="ollama"'
        print -r -- "LLM_URL=\"${v_url}\""
        print -r -- "LLM_MODEL=\"${v_model}\""
        print -r -- "LLM_TIMEOUT=${n_timeout}"
        print -r -- "OLLAMA_API_MODE=\"${v_omode}\""
        print -r -- "OLLAMA_THINK=\"${v_othink}\""
        print -r -- "OLLAMA_JSON_SCHEMA=\"${v_oschema}\""
        print -r -- "MAX_CALLS_PER_SESSION=${n_calls}"
        print -r -- "MAX_WALL_TIME_PER_SESSION=${n_wall}"
        print -r -- "MAX_COST_PER_SESSION=${n_cost}"
        print -r -- "MAX_FORMAT_RETRIES=${n_fret}"
        print -r -- "MAX_FORMAT_ERRORS=${n_ferr}"
        print -r -- "SMART_EXECUTE_TRACE=${n_trace}"
        print -r -- "SMART_EXECUTE_TRACE_FILE=\"${v_tfile}\""
        print -r -- "OLLAMA_REMOTE_URL=\"${v_rem}\""
        print -r -- "OPENAI_MODEL=\"${v_oai}\""
        print -r -- "ANTHROPIC_MODEL=\"${v_ant}\""
        print -r -- "GEMINI_MODEL=\"${v_gem}\""
        print -r -- ''
        print -r -- '# Security Settings'
        print -r -- "SECURITY_LEVEL=${n_seclvl}"
        print -r -- "MAX_COMMAND_LENGTH=${n_maxlen}"
        print -r -- "MAX_RISK_SCORE=${n_maxrisk}"
        print -r -- "RATE_LIMIT_PER_MINUTE=${n_rate}"
        print -r -- "SESSION_TIMEOUT=${n_stimeout}"
        print -r -- ''
        print -r -- '# Feature Flags'
        print -r -- "ENABLE_CACHE=${b_cache}"
        print -r -- "ENABLE_AUDIT_LOG=${b_audit}"
        print -r -- "ENABLE_ANOMALY_DETECTION=${b_anom}"
        print -r -- 'ENABLE_SANDBOX=false'
        print -r -- "SMART_EXECUTE_HISTORY_CONTEXT=${b_hist}"
        print -r -- ''
        print -r -- '# Cache Settings'
        print -r -- "CACHE_TTL=${n_ttl}"
        print -r -- "CACHE_MAX_ENTRIES=${n_maxent}"
        print -r -- ''
        print -r -- '# Log Retention'
        print -r -- 'LOG_RETENTION_DAYS=30'
    } > "$tmp_conf"
    chmod 600 "$tmp_conf" 2>/dev/null
    mv -f "$tmp_conf" "$conf"

    print -r -- "✓ Yapılandırma dosyası kaydedildi: $conf"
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
