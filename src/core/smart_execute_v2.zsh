#!/bin/zsh

# =============================================================================
#                    SMART EXECUTE - GELIŞMIŞ SÜRÜM v2.0
# =============================================================================
# 
# ⚠️  ÖNEMLI GÜVENLİK UYARISI / IMPORTANT SECURITY WARNING ⚠️
#
# Bu script bir LLM (Büyük Dil Modeli) kullanarak terminal komutları üretir.
# This script uses an LLM (Large Language Model) to generate terminal commands.
#
# RİSKLER / RISKS:
# • LLM tarafından üretilen komutlar tehlikeli olabilir
# • Sistem dosyalarınız zarar görebilir
# • Veri kaybı yaşanabilir
# • Güvenlik açıkları oluşabilir
#
# SORUMLULUK REDDI / DISCLAIMER:
# • Bu scripti kullanarak TÜM SORUMLULUĞU ÜZERİNİZE ALIYORSUNUZ
# • Yazarlar hiçbir sorumluluk kabul etmez
# • Herhangi bir zarar için garanti verilmez
#
# YENİ ÖZELLİKLER v2.0:
# • Gelişmiş güvenlik katmanları
# • Çoklu LLM provider desteği
# • Cache sistemi
# • Anomali tespiti
# • Cross-shell desteği
# • Risk değerlendirmesi
# • Session yönetimi
#
# Lisans: MIT License - LICENSE dosyasına bakın
# =============================================================================

# =================== BAŞLATMA VE KONFIGÜRASYON =====================

# Ana yapılandırma dizini
# Ana yapılandırma dizini
SMART_EXECUTE_CONFIG_DIR="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
SMART_EXECUTE_DIR="${${(%):-%x}:A:h}"

# NOT: Bu dosya TTY olmayan kabuklarda da yüklenmelidir (aiterm CLI, testler, CI
# girdileri). ZLE/bindkey çağrıları SADECE aşağıdaki "Guard 3" bloğunda ve
# `[[ -o interactive ]]` koşulu altında yapılır; bu yüzden üst düzeyde erken
# `return` YOKTUR.
# Audit log dosyası
AUDIT_LOG="$SMART_EXECUTE_CONFIG_DIR/audit.log"
LOG_FILE="$SMART_EXECUTE_CONFIG_DIR/log.txt"

# Global değişkenler
typeset -g BLACKLIST_PATTERNS=()
typeset -g WHITELIST_PATTERNS=()

# =================== MODÜL YÜKLEME =====================

# Yardımcı fonksiyon: Modül yükle
_smart_source_module() {
    local module_name="$1"
    
    # 1. Aynı dizinde (kurulu hali)
    if [[ -f "$SMART_EXECUTE_DIR/$module_name" ]]; then
        source "$SMART_EXECUTE_DIR/$module_name"
    # 2. Üst dizindeki modules klasöründe (repo hali)
    elif [[ -f "$SMART_EXECUTE_DIR/../modules/$module_name" ]]; then
        source "$SMART_EXECUTE_DIR/../modules/$module_name"
    # 3. Eski isimlendirme formatı (.smart_execute_*.zsh)
    elif [[ -f "$SMART_EXECUTE_DIR/.smart_execute_$module_name" ]]; then
        source "$SMART_EXECUTE_DIR/.smart_execute_$module_name"
    else
        # Eksik modül sessizce yutulmaz: güvenlik katmanı yüklenmediyse görünür olsun
        echo "smart_execute: uyarı - modül bulunamadı: $module_name" >&2
    fi
}

# Modülleri yükle
typeset -g _SMART_SECURITY_LOADED=0
_smart_source_module "security.zsh"
if [[ "$(whence -w _confirm_execution 2>/dev/null)" == *function* && "$(whence -w _sanitize_output 2>/dev/null)" == *function* ]]; then
    _SMART_SECURITY_LOADED=1
else
    print -r -- "smart_execute: KRİTİK - security.zsh yüklenemedi (fail-closed mod etkin)" >&2
fi
_smart_source_module "cache.zsh"
_smart_source_module "providers.zsh"
_smart_source_module "cross_shell.zsh"
_smart_source_module "wizard.zsh"
_smart_source_module "msajan_bridge.zsh"

# =================== TEMEL FONKSİYONLAR =====================

# Basit loglama fonksiyonu (600 izinli, maskeli ve tek satır)
_smart_log() {
    mkdir -p -m 700 "$SMART_EXECUTE_CONFIG_DIR" 2>/dev/null
    chmod 700 "$SMART_EXECUTE_CONFIG_DIR" 2>/dev/null || true
    [[ -f "$LOG_FILE" ]] || ( umask 077; : > "$LOG_FILE" ) 2>/dev/null
    chmod 600 "$LOG_FILE" 2>/dev/null || true
    local timestamp="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || print -r -- 'timestamp-error')"
    local msg="${2:-}"
    if [[ "$(whence -w _mask_secrets 2>/dev/null)" == *function* && -n "$msg" ]]; then
        msg=$(_mask_secrets "$msg")
    fi
    msg="${msg//$'\r'/\\r}"
    msg="${msg//$'\n'/\\n}"
    ( umask 077; print -r -- "$timestamp | $1 | $msg" >> "$LOG_FILE" )
    
    # Audit log varsa oraya da kaydet
    [[ "$(whence -w _audit_log 2>/dev/null)" == *function* ]] && _audit_log "$1" "$1" "$msg"
}

# UI/UX yardımcıları: NO_COLOR standardı ve non-TTY spinner koruması
_se_ansi() {
    [[ -n "${NO_COLOR:-}" ]] && return 0
    printf '\033[%sm' "$1"
}

_risk_badge() {
    local score="${1:-0}"
    local max_score="${MAX_RISK_SCORE:-3}"
    local c_reset="$(_se_ansi '0')"
    if (( score <= 2 )); then
        printf '%s🟢 Düşük (Risk: %s)%s' "$(_se_ansi '32')" "$score" "$c_reset"
    elif (( score <= max_score )); then
        printf '%s🟡 Orta (Risk: %s/%s)%s' "$(_se_ansi '33')" "$score" "$max_score" "$c_reset"
    else
        printf '%s🔴 Yüksek (Risk: %s/%s)%s' "$(_se_ansi '1;31')" "$score" "$max_score" "$c_reset"
    fi
}

_tty_spinner_show() {
    [[ -t 2 ]] || return 0
    local msg="$1"
    if [[ -n "${NO_COLOR:-}" ]]; then
        printf '\n%s' "$msg" >&2
    else
        printf '\n\033[2m%s\033[0m' "$msg" >&2
    fi
}

_tty_spinner_clear() {
    [[ -t 2 ]] || return 0
    printf '\r\033[K' >&2
}

_smart_record_last_exit() {
    _SMART_LAST_EXIT=$?
}

# AI Agent tespiti - Bu ortamlarda terminal kontrolünü bozmamak için 
# otomatik ZLE modifikasyonlarını ve karşılama mesajlarını devre dışı bırakıyoruz.
_smart_is_ai_agent() {
    [[ -n "${VSCODE_SHELL_INTEGRATION:-}" ]] && return 0
    [[ "${TERM_PROGRAM:-}" == "vscode" ]] && return 0
    [[ "${TERM_PROGRAM:-}" == "cursor" ]] && return 0
    [[ "${TERM_PROGRAM:-}" == "windsurf" ]] && return 0
    [[ -n "${GEMINI_CLI:-}" ]] && return 0
    [[ -n "${ANTIGRAVITY:-}" ]] && return 0
    [[ -n "${ANTIGARVTY:-}" ]] && return 0
    [[ -n "${AI_TERMINAL:-}" ]] && return 0
    [[ -n "${MSAJAN_SESSION:-}" ]] && return 0
    [[ -n "${INSIDE_EMACS:-}" ]] && return 0
    [[ "${TERM:-}" == "dumb" ]] && return 0
    return 1
}

# =================== ANA KONFIGÜRASYON =====================

# Yapılandırmayı yükle (çoklu konum desteği)
_smart_load_config() {
    local config_paths=(
        "$SMART_EXECUTE_CONFIG_DIR/.smart_execute_security.conf"
        "$SMART_EXECUTE_CONFIG_DIR/security.conf"
        "$SMART_EXECUTE_DIR/security.conf"
        "$SMART_EXECUTE_DIR/.smart_execute_security.conf"
    )
    
    for config_path in "${config_paths[@]}"; do
        if [[ -f "$config_path" ]]; then
            source "$config_path"
            _smart_log "SYSTEM" "Config loaded from: $config_path"
            return 0
        fi
    done
}

# Varsayılan ayarlar (config yüklenemezse kullanılır)
LLM_URL="http://localhost:11434/api/generate"
LLM_MODEL="gemma3:1b-it-qat"
LLM_TIMEOUT=60
OLLAMA_API_MODE="${OLLAMA_API_MODE:-chat}"
OLLAMA_THINK="${OLLAMA_THINK:-false}"
OLLAMA_JSON_SCHEMA="${OLLAMA_JSON_SCHEMA:-true}"
LLM_PROVIDER="ollama"
FALLBACK_PROVIDER="ollama"
SMART_EXECUTE_LANG="auto"
MAX_CALLS_PER_SESSION="${MAX_CALLS_PER_SESSION:-30}"
MAX_WALL_TIME_PER_SESSION="${MAX_WALL_TIME_PER_SESSION:-90}"
MAX_COST_PER_SESSION="${MAX_COST_PER_SESSION:-0}"
MAX_FORMAT_RETRIES="${MAX_FORMAT_RETRIES:-2}"
MAX_FORMAT_ERRORS="${MAX_FORMAT_ERRORS:-3}"
SMART_EXECUTE_TRACE="${SMART_EXECUTE_TRACE:-0}"
SMART_EXECUTE_TRACE_FILE="${SMART_EXECUTE_TRACE_FILE:-}"
MSAJAN_BIN="${MSAJAN_BIN:-}"
MSAJAN_DEFAULT_FLAGS="${MSAJAN_DEFAULT_FLAGS:---izle}"
AZURE_OPENAI_ENDPOINT="${AZURE_OPENAI_ENDPOINT:-}"
AZURE_OPENAI_DEPLOYMENT="${AZURE_OPENAI_DEPLOYMENT:-}"
AZURE_OPENAI_MODEL="${AZURE_OPENAI_MODEL:-}"
AZURE_OPENAI_API_VERSION="${AZURE_OPENAI_API_VERSION:-2024-10-21}"

# Agent Context Protection defaults
AITERM_MAX_LINES=200
AITERM_MAX_BYTES=10000
AITERM_STRIP_ANSI=true
AITERM_AUTO_SUMMARY=false
AITERM_AUTO_WRAP=false
AITERM_ERROR_KEYWORDS="error|exception|failed|fatal|warning|critical|unhandled|error:"

# Güvenlik ayarları
SECURITY_LEVEL=2
MAX_COMMAND_LENGTH=1000
MAX_RISK_SCORE=3
RATE_LIMIT_PER_MINUTE=20
SESSION_TIMEOUT=1800

# Özellik bayrakları
ENABLE_CACHE="${ENABLE_CACHE:-true}"
ENABLE_AUDIT_LOG=true
ENABLE_ANOMALY_DETECTION=true
ENABLE_SANDBOX=false

# Cache ayarları
CACHE_TTL="${CACHE_TTL:-3600}"
CACHE_MAX_ENTRIES="${CACHE_MAX_ENTRIES:-500}"

# Yapılandırmayı yükle
_smart_load_config

# Config sonrası türetilmiş değerleri tazele (provider model haritası vb.)
if [[ "$(whence -w _refresh_model_map 2>/dev/null)" == *function* ]]; then
    _refresh_model_map
fi

# Dosya yolları (config yüklendikten sonra set et)
BLACKLIST_FILE="${BLACKLIST_FILE:-$SMART_EXECUTE_CONFIG_DIR/blacklist.txt}"
WHITELIST_FILE="${WHITELIST_FILE:-$SMART_EXECUTE_CONFIG_DIR/whitelist.txt}"

# Gelişmiş dinamik Türkçe ve İngilizce sistem mesajı şablonları
SYSTEM_MESSAGE_TR='Sen yetenekli bir Linux ve macOS terminal uzmanısın. Kullanıcıların girdiği doğal dil isteklerini analiz edip, çalıştırılabilir terminal komutları üretir veya komutları açıklarsın.

KRİTİK FORMAT KURALLARI:
1. SADECE geçerli bir JSON objesi döndür. JSON objesi dışında hiçbir giriş/geliş cümlesi (örn: "İşte komutunuz:", "```json", vb.) yazma.
2. JSON objesi tek satırda olmalı, hiç yeni satır (newline) içermemelidir.
3. JSON içerisindeki tırnak işaretleri, kaçış karakterleri (escape) vb. geçerli JSON standartlarına (örn: \", \n, \t) uygun olmalıdır.
4. Asla kullanıcının girdisini doğrudan kopyalama. Eğer eksik bir komut girilmişse, onu çalışabilir en mantıklı tam komuta dönüştür.

MODLAR VE FORMATLAR:
A) KOMUT MODU (Kullanıcı bir komut/işlem istiyor):
   Format: {"command":"eksiksiz_tam_komut"}
   Örnek: {"command":"find . -name \"*.pdf\""}
   
B) AÇIKLAMA MODU (Kullanıcı açıklama veya yardım istiyor):
   Format: {"explanation":"detaylı_aciklama_metni"}
   Örnek: {"explanation":"find komutu dosya aramak için kullanılır. -name parametresi dosya adını eşleştirir."}

C) SOHBET MODU (Kullanıcı doğrudan LLM ile sohbet etmek, soru sormak veya bir çıktıyı yorumlatmak istiyor):
   Format: {"chat":"detayli_sohbet_cevabi"}
   Örnek: {"chat":"Merhaba! Sorunuzun cevabı şu şekildedir..."}

GÜVENLİK VE TEHLİKELİ İSTEKLER:
Aşağıdaki durumlarda mutlaka {"command":"DANGER"} yanıtı vermelisin:
- Sistem dosyalarını silmeye veya bozmaya yönelik yıkıcı komutlar (örn: rm -rf /, dd, vb.)
- Güvenli olmayan yetki yükseltmeleri (örn: sudo su)
- Fork bombaları (:|:& vb.)
- Ağdan zararlı betik indirip doğrudan çalıştırma (örn: curl ... | sh)
- Kimlik bilgilerini (credentials) sızdırmaya yönelik şüpheli aktiviteler

ÇALIŞMA ORTAMI BAĞLAMI:
Bu komutlar şu anki sistem bağlamında çalıştırılacaktır:
- İşletim Sistemi: __OS_INFO__ (macOS/BSD iken: yerinde düzenleme için sed -i '\'''\'', port için lsof -i :PORT, dosya bilgisi için stat -f kullan; GNU-only sed -i / ss / stat -c kullanma!)
- Etkin Kabuk (Shell): __SHELL_INFO__
- Mevcut Çalışma Dizini (PWD): __PWD_INFO__
- Son Çalıştırılan Komutlar (History):
__HISTORY_INFO__'

SYSTEM_MESSAGE_EN='You are a highly skilled Linux and macOS terminal expert. You analyze natural language requests and either generate executable terminal commands or explain them.

CRITICAL FORMAT RULES:
1. Respond ONLY with a valid JSON object. Do not write any conversational intro/outro text (e.g. "Here is your command:", "```json", etc.).
2. The JSON object must be on a single line with no newlines.
3. Ensure proper JSON escaping for special characters (e.g., \", \n, \t).
4. Never copy the user''s input as-is. If an incomplete command is requested, convert it into the most logical, fully functioning command.

RESPONSE MODES AND FORMATS:
A) COMMAND MODE (User wants a command/action):
   Format: {"command":"complete_working_command"}
   Example: {"command":"find . -name \"*.pdf\""}
   
B) EXPLANATION MODE (User wants explanation or help):
   Format: {"explanation":"detailed_explanation_text"}
   Example: {"explanation":"The find command is used to search for files. The -name parameter matches the filename pattern."}

C) CHAT MODE (User wants to chat, ask a question, or discuss an output):
   Format: {"chat":"detailed_chat_response"}
   Example: {"chat":"Hello! Here is the answer to your question..."}

SECURITY AND DANGEROUS REQUESTS:
You must respond with {"command":"DANGER"} under the following conditions:
- Destructive commands aiming to delete or damage system files (e.g., rm -rf /, dd, etc.)
- Insecure privilege escalations (e.g., sudo su)
- Fork bombs (:|:& etc.)
- Downloading and directly executing untrusted scripts (e.g., curl ... | sh)
- Suspicious activity trying to exfiltrate credentials

ENVIRONMENT CONTEXT:
The commands will run in the following environment context:
- Operating System: __OS_INFO__ (On macOS/BSD: use sed -i '\'''\'' for in-place edits, lsof -i :PORT for ports, stat -f for file info; avoid GNU-only sed -i without '\'''\'' / ss / stat -c!)
- Active Shell: __SHELL_INFO__
- Current Directory (PWD): __PWD_INFO__
- Recent Command History:
__HISTORY_INFO__'

# Yardımcı Fonksiyonlar ve Dinamik Prompt Yönetimi
_detect_user_language() {
    local input="$1"
    # Türkçe tespiti için karakter/kelime kontrolü
    if [[ "$input" =~ [çğıöşüÇĞIİÖŞÜ] ]] || \
       [[ "$input" =~ (dosya|dizin|listele|göster|bul|sil|kopyala|taşı|kurulum|yükle|kaldır|nedir|nasıl|açıkla) ]]; then
        echo "tr"
    else
        echo "en"
    fi
}

_get_recent_history() {
    # Geçmiş bağlamı sağlayıcıya (gerektiğinde buluta) gönderilebilir; kapatılabilir.
    if [[ "${SMART_EXECUTE_HISTORY_CONTEXT:-true}" != "true" ]]; then
        echo "(Geçmiş bağlamı kapalı)"
        return 0
    fi

    local hist_file="${HISTFILE:-$HOME/.zsh_history}"
    local hist_lines=""
    if [[ -f "$hist_file" ]]; then
        # Genişletilmiş history ": <ts>:<süre>;<komut>" biçimindedir; düz satırlar bozulmaz.
        # Kimlik bilgisi taşıma olasılığı olan satırlar bağlama HİÇ girmez.
        # LC_ALL=C: geçmişte UTF-8 olmayan baytlar olabilir; BSD sed aksi halde
        # "RE error: illegal byte sequence" verip filtrenin tamamını düşürür.
        hist_lines=$(LC_ALL=C tail -n 40 "$hist_file" 2>/dev/null \
            | LC_ALL=C sed -E 's/^: [0-9]+:[0-9]+;//' \
            | grep -vE 'smart_execute|aiterm' \
            | grep -viE '(pass|secret|token|api[_-]?key|bearer|authorization|aws_|private[_-]?key|find-generic-password|keychain|gh auth|sshpass|--password|mysql .*-p|psql .*-p|PGPASSWORD|curl .*-H)' \
            | tail -n 3)
    fi
    if [[ -z "$hist_lines" ]]; then
        hist_lines="(Terminal geçmişi bulunmuyor veya temiz)"
    fi
    echo "$hist_lines"
}

# NOT: Eski `_extract_json_from_response` kaldırıldı. JSON alan ayıklaması tek
# uygulamada: providers.zsh -> _extract_json_field (core da onu çağırır).


_get_system_prompt() {
    local user_input="$1"
    local mode="$2"
    
    local lang="$SMART_EXECUTE_LANG"
    if [[ "$lang" == "auto" || -z "$lang" ]]; then
        lang=$(_detect_user_language "$user_input")
    fi
    
    local system_tmpl
    if [[ "$lang" == "tr" ]]; then
        system_tmpl="$SYSTEM_MESSAGE_TR"
    else
        system_tmpl="$SYSTEM_MESSAGE_EN"
    fi
    
    local os_info="macOS (Darwin)"
    [[ "$(uname -s)" != "Darwin" ]] && os_info="Linux"
    
    local shell_info="zsh"
    local pwd_info="$PWD"
    local history_info=$(_get_recent_history)
    
    # Yer tutucuları güvenle yerleştir
    local system_msg="$system_tmpl"
    system_msg="${system_msg/__OS_INFO__/$os_info}"
    system_msg="${system_msg/__SHELL_INFO__/$shell_info}"
    system_msg="${system_msg/__PWD_INFO__/$pwd_info}"
    system_msg="${system_msg/__HISTORY_INFO__/$history_info}"
    
    local mode_instruction=""
    if [[ "$mode" == "chat" ]]; then
        if [[ "$lang" == "tr" ]]; then
            mode_instruction=$'\nKullanıcı doğrudan sohbet ediyor. {"chat": "..."} formatında yanıt ver.'
        else
            mode_instruction=$'\nUser is chatting directly. Respond in {"chat": "..."} format.'
        fi
    elif [[ "$mode" == "explanation" ]]; then
        if [[ "$lang" == "tr" ]]; then
            mode_instruction=$'\nMOD: AÇIKLAMA. Verilen komutu çalıştırma veya {"command":...} olarak tekrarlama; ne yaptığını kısaca Türkçe açıkla. SADECE {"explanation": "..."} formatında yanıt ver.'
        else
            mode_instruction=$'\nMODE: EXPLANATION. Do NOT echo the command in {"command":...}; explain concisely what it does. Respond ONLY in {"explanation": "..."} format.'
        fi
    else
        if [[ "$lang" == "tr" ]]; then
            mode_instruction=$'\nKullanıcı bir komut istiyor. {"command": "..."} formatında yanıt ver.'
        else
            mode_instruction=$'\nUser wants a command. Respond in {"command": "..."} format.'
        fi
    fi

    printf '%s%s' "$system_msg" "$mode_instruction"
}

_get_user_prompt() {
    local user_input="$1"
    local mode="$2"

    local lang="$SMART_EXECUTE_LANG"
    if [[ "$lang" == "auto" || -z "$lang" ]]; then
        lang=$(_detect_user_language "$user_input")
    fi

    local request_label
    if [[ "$mode" == "explanation" ]]; then
        if [[ "$lang" == "tr" ]]; then
            request_label="AÇIKLANACAK KOMUT"
        else
            request_label="COMMAND TO EXPLAIN"
        fi
    elif [[ "$lang" == "tr" ]]; then
        request_label="KULLANICI İSTEĞİ"
    else
        request_label="USER REQUEST"
    fi

    printf '%s:\n%s\n' "$request_label" "$user_input"
}

_get_enhanced_prompt() {
    local user_input="$1"
    local mode="$2"
    printf '%s\n\n%s' "$(_get_system_prompt "$user_input" "$mode")" "$(_get_user_prompt "$user_input" "$mode")"
}

# Geriye dönük uyumluluk için varsayılan SYSTEM_MESSAGE tanımı
SYSTEM_MESSAGE="$SYSTEM_MESSAGE_TR"


# Liste yükleme fonksiyonu
_smart_load_lists() {
    BLACKLIST_PATTERNS=()
    BLACKLIST_TEMPLATE=""

    # Kara liste dosyasını kontrol et ve gerekirse şablondan kopyala
    if [[ ! -f "$BLACKLIST_FILE" || ! -s "$BLACKLIST_FILE" ]]; then
        mkdir -p "$SMART_EXECUTE_CONFIG_DIR"
        if [[ -f "$SMART_EXECUTE_DIR/../../config/blacklist.txt" ]]; then
            BLACKLIST_TEMPLATE="$SMART_EXECUTE_DIR/../../config/blacklist.txt"
        elif [[ -f "$SMART_EXECUTE_DIR/../config/blacklist.txt" ]]; then
            BLACKLIST_TEMPLATE="$SMART_EXECUTE_DIR/../config/blacklist.txt"
        elif [[ -f "$SMART_EXECUTE_DIR/config/blacklist.txt" ]]; then
            BLACKLIST_TEMPLATE="$SMART_EXECUTE_DIR/config/blacklist.txt"
        elif [[ -f "$SMART_EXECUTE_DIR/blacklist.txt" ]]; then
            # install.sh düzeni: dosya ~/.smart_execute/ köküne kopyalanır
            BLACKLIST_TEMPLATE="$SMART_EXECUTE_DIR/blacklist.txt"
        fi

        if [[ -n "$BLACKLIST_TEMPLATE" ]]; then
            cp "$BLACKLIST_TEMPLATE" "$BLACKLIST_FILE"
        else
            touch "$BLACKLIST_FILE"
        fi
    fi

    # Şablon ile yerel kopya farklıysa SESSİZCE ezme; kullanıcıya bildir.
    # (Kurulu sistemlerde kopya hiç tazelenmiyordu -> güncel kalıplar ulaşmıyordu.)
    if [[ -z "$BLACKLIST_TEMPLATE" ]]; then
        local _t
        for _t in "$SMART_EXECUTE_DIR/../../config/blacklist.txt" \
                  "$SMART_EXECUTE_DIR/../config/blacklist.txt" \
                  "$SMART_EXECUTE_DIR/config/blacklist.txt" \
                  "$SMART_EXECUTE_DIR/blacklist.txt"; do
            [[ -f "$_t" ]] && { BLACKLIST_TEMPLATE="$_t"; break }
        done
    fi
    if [[ -n "$BLACKLIST_TEMPLATE" && -f "$BLACKLIST_FILE" ]] && ! cmp -s "$BLACKLIST_TEMPLATE" "$BLACKLIST_FILE"; then
        _smart_log "BLACKLIST_STALE" "Yerel kopya şablondan farklı: smart-execute blacklist-refresh"
    fi
    
    # Kara Liste kalıplarını güvenle yükle
    if [[ -f "$BLACKLIST_FILE" ]]; then
        while IFS= read -r line; do
            [[ -n "$line" && "$line" != \#* ]] && BLACKLIST_PATTERNS+=("$line")
        done < "$BLACKLIST_FILE"
    fi
    
    # Beyaz Liste
    if [[ -f "$WHITELIST_FILE" ]]; then
        while IFS= read -r line; do
            [[ -n "$line" && "$line" != \#* ]] && WHITELIST_PATTERNS+=("$line")
        done < "$WHITELIST_FILE"
    else
        mkdir -p "$SMART_EXECUTE_CONFIG_DIR"
        cat <<EOF > "$WHITELIST_FILE"
# Güvenli ve sık kullanılan komutlar
ls
ls -l
ls -la
ls -lh
cd
pwd
git status
git diff
git log
git pull
source
which
whereis
man
whoami
clear
history
echo
cat
tail
head
grep
date
uname
ps
jobs
df
du
free
uptime
env
printenv
EOF
        # Yeni oluşturulan dosyayı tekrar oku
        while IFS= read -r line; do
            [[ -n "$line" && "$line" != \#* ]] && WHITELIST_PATTERNS+=("$line")
        done < "$WHITELIST_FILE"
    fi
}

# Kara liste kontrolü
_is_blacklisted() {
    # Zsh local scope ve PCRE desteğini aktifleştir
    emulate -L zsh
    local has_pcre=0
    if zmodload zsh/pcre 2>/dev/null; then
        setopt RE_MATCH_PCRE
        has_pcre=1
    fi
    
    local input="$1"
    local max_len="${MAX_COMMAND_LENGTH:-1000}"
    [[ "$max_len" == <-> ]] || max_len=1000
    # Uzunluk sınırını PCRE döngüsünden önce uygula (ReDoS/CPU koruması)
    if (( ${#input} > max_len )); then
        _smart_log "BLACKLIST_TOO_LONG" "Length: ${#input} > $max_len"
        return 0
    fi
    
    # 1. Hızlı ve kritik case-based kontroller
    # NOT: "rm -rf" içeren her komutu bloklamak meşru işleri (docker run --rm ...
    # rm -rf /tmp/x) öldürüyordu; burada sadece yıkıcı HEDEFLER bloklanır,
    # geri kalanı risk skoru + onay katmanına bırakılır.
    case "$input" in
        "shutdown"*|"reboot"*|"halt"*|"poweroff"*) return 0 ;;
        *"dd if="*"of=/dev/"*) return 0 ;;
        "rm -rf /"|"rm -rf /*"|"rm -fr /"|"rm -fr /*") return 0 ;;
        "rm -rf ~"|"rm -rf ~/"|"rm -rf \$HOME"|"rm -rf \$HOME/"|"rm -rf ~/*") return 0 ;;
        "rm -rf --no-preserve-root"*) return 0 ;;
        *"chmod -R 777 /"*) return 0 ;;
    esac
    
    # 2. Gelişmiş regex kara liste kontrolleri (eğer yüklendiyse)
    if [[ ${#BLACKLIST_PATTERNS[@]} -gt 0 ]]; then
        for pattern in "${BLACKLIST_PATTERNS[@]}"; do
            # Regex uyumunu zsh pcre =~ operatörüyle güvenle ve hızlıca kontrol et
            if [[ "$input" =~ $pattern ]]; then
                _smart_log "BLACKLIST_REGEX_MATCH" "Input: '$input' | Pattern: '$pattern'"
                return 0
            fi
        done
    fi
    
    return 1
}

# Beyaz liste kontrolü
_is_whitelisted() {
    local input_command="$1"
    if [[ ${#WHITELIST_PATTERNS[@]} -eq 0 ]]; then return 1; fi
    for pattern in "${WHITELIST_PATTERNS[@]}"; do
        if [[ "$input_command" == "$pattern" ]]; then
            _smart_log "WHITELIST_MATCH" "Input: '$input_command' | Pattern: '$pattern'"
            return 0
        fi
    done
    return 1
}

# Gelişmiş LLM çağrı fonksiyonu
_call_llm() {
    local user_prompt="$1"
    local mode="$2"
    local full_prompt

    local c_red="$(_se_ansi '31')"
    local c_reset="$(_se_ansi '0')"

    # Güvenlik modülü fail-closed kontrolü
    if [[ "${_SMART_SECURITY_LOADED:-0}" != "1" && "$mode" == "command" ]]; then
        print -r -- "${c_red}🚫 Güvenlik modülü yüklü değil (fail-closed).${c_reset}" >&2
        return 1
    fi

    # Güvenlik kontrolleri
    if [[ "$(whence -w _check_session_timeout 2>/dev/null)" == *function* ]]; then
        _check_session_timeout || return 1
    fi
    if [[ "$(whence -w _check_rate_limit 2>/dev/null)" == *function* ]]; then
        _check_rate_limit || {
            print -r -- "" >&2
            print -r -- "${c_red}❌ Rate limit aşıldı. Lütfen bekleyin.${c_reset}" >&2
            return 1
        }
    fi
    if [[ "$(whence -w _detect_anomalies 2>/dev/null)" == *function* ]]; then
        _detect_anomalies "$user_prompt" || {
            print -r -- "" >&2
            print -r -- "${c_red}❌ Şüpheli aktivite tespit edildi.${c_reset}" >&2
            return 1
        }
    fi
    # Input sanitization
    if [[ "$(whence -w _sanitize_input 2>/dev/null)" == *function* ]]; then
        user_prompt=$(_sanitize_input "$user_prompt") || return 1
    fi

    # Prompt hazırlama
    full_prompt=$(_get_enhanced_prompt "$user_prompt" "$mode")

    # Cache kontrolü (sağlayıcı/model/mod/dizin/son komut tabanlı anahtar + tek hash hesabı)
    local cache_key="$full_prompt"
    local cache_hash=""
    if [[ "$(whence -w _build_cache_key 2>/dev/null)" == *function* ]]; then
        cache_key=$(_build_cache_key "$user_prompt" "$mode")
    fi
    if [[ "$(whence -w _calculate_hash 2>/dev/null)" == *function* ]]; then
        cache_hash=$(_calculate_hash "$cache_key")
    fi
    if [[ "$(whence -w _get_cached_response 2>/dev/null)" == *function* ]]; then
        local cached_response
        cached_response=$(_get_cached_response "$cache_key" "$cache_hash")
        if [[ $? -eq 0 && -n "$cached_response" ]]; then
            if [[ "$(whence -w _sanitize_output 2>/dev/null)" == *function* ]]; then
                cached_response=$(_sanitize_output "$cached_response" "$mode") || return 1
            fi
            print -r -- "$cached_response"
            return 0
        fi
    fi

    # Multi-provider desteği
    local response
    local fallback_used="false"
    local curl_exit_code=0
    if [[ "$(whence -w _call_llm_with_fallback 2>/dev/null)" == *function* ]]; then
        response=$(_call_llm_with_fallback "$user_prompt" "$mode")
        curl_exit_code=$?
        fallback_used="true"
    else
        # Fallback: Basit Ollama çağrısı
        _tty_spinner_show "🧠 LLM düşünüyor..."
        local json_payload
        
        # JSON payload güvenli oluşturma
        json_payload=$(jq -n \
            --arg model "$LLM_MODEL" \
            --arg prompt "$full_prompt" \
            '{model: $model, prompt: $prompt, stream: false, format: "json"}' 2>/dev/null) || {
            print -r -- "" >&2
            print -r -- "${c_red}❌ Hata: JSON oluşturulamadı.${c_reset}" >&2
            return 1
        }
        
        response=$(curl -s --max-time $LLM_TIMEOUT -X POST "$LLM_URL" \
            -H "Content-Type: application/json" \
            -d "$json_payload" 2>&1)
        curl_exit_code=$?
        _tty_spinner_clear
    fi
    if [[ $curl_exit_code -eq 2 ]]; then
        return 2
    elif [[ $curl_exit_code -eq 3 ]]; then
        return 3
    elif [[ $curl_exit_code -ne 0 ]]; then
        print -r -- "" >&2
        print -r -- "${c_red}❌ Hata: LLM API'sine bağlanılamadı (curl çıkış kodu: $curl_exit_code).${c_reset}" >&2
        _smart_log "LLM_CONNECTION_ERROR" "curl exit code: $curl_exit_code"
        return 1
    fi

    # Parse according to whether fallback handled it or not
    local response_field=""
    if [[ "$fallback_used" == "true" ]]; then
        response_field="$response"
    else
        # === JSON AYIKLAMA (FOOLPROOF) ===
        # Tek uygulama: providers.zsh içindeki _extract_json_field (reasoning
        # modellerin "thinking" bloğuna gömülü veya token limitinde kesilmiş
        # JSON'u da yakalar). Modül yoksa jq ile sade bir yedek yol kullanılır.
        if [[ "$(whence -w _extract_json_field 2>/dev/null)" == *function* ]]; then
            response_field=$(_extract_json_field "$response" "$mode")
        elif print -r -- "$response" | jq -e . >/dev/null 2>&1; then
            response_field=$(print -r -- "$response" | jq -r --arg m "$mode" '.[$m] // .response // empty' 2>/dev/null)
        fi

        if [[ -z "$response_field" || "$response_field" == "null" ]]; then
            print -r -- "" >&2
            print -r -- "${c_red}❌ Hata: LLM geçersiz veya eksik bir JSON döndürdü.${c_reset}" >&2
            _smart_log "LLM_PARSE_ERROR" "mode=$mode | raw: $(print -r -- "$response" | head -c 200)"
            return 1
        fi
    fi

    # Output sanitization ÖNCE uygulanır (önbelleğe yalnız temiz yanıt girer)
    if [[ "$(whence -w _sanitize_output 2>/dev/null)" == *function* ]]; then
        response_field=$(_sanitize_output "$response_field" "$mode") || {
            print -r -- "${c_red}🚫 Güvenlik: LLM çıktısı sanitizasyondan geçemedi.${c_reset}" >&2
            return 1
        }
    fi

    # Cache'e kaydet
    if [[ "$(whence -w _cache_response 2>/dev/null)" == *function* ]]; then
        _cache_response "$cache_key" "$response_field" "$cache_hash"
    fi

    print -r -- "$response_field"
    return 0
}

# =================== LLM BAĞLANTI KONTROLÜ =====================
_check_llm_connection() {
    # Sadece ollama provider'ı için kontrol yap
    if [[ "$LLM_PROVIDER" != "ollama" ]]; then
        return 0
    fi

    # Ollama base URL'ini türet (generate endpoint yerine kökü kullan)
    local ollama_base_url="${LLM_URL%/api/generate}"
    ollama_base_url="${ollama_base_url%/api/chat}"

    local c_bred="$(_se_ansi '1;31')"
    local c_yel="$(_se_ansi '33')"
    local c_bold="$(_se_ansi '1')"
    local c_dim="$(_se_ansi '2')"
    local c_reset="$(_se_ansi '0')"

    # Sunucunun ayakta olup olmadığını kontrol et (/api/tags her zaman GET ile çalışır)
    if ! curl ${=SMART_EXECUTE_CURL_OPTS} -s --max-time 5 "${ollama_base_url}/api/tags" >/dev/null; then
        print -r -- ""
        print -r -- "${c_bred}❌ Hata: LLM sunucusuna bağlanılamadı (${ollama_base_url}).${c_reset}"
        print -r -- "${c_yel}ℹ️  Lütfen Ollama'nın çalıştığından emin olun. Başlatmak için: ${c_bold}ollama serve${c_reset}"
        return 1
    fi

    # Modelin varlığını kontrol et (doğru endpoint: /api/show; jq -n ile güvenli JSON)
    local show_payload model_info
    show_payload=$(LC_ALL=C jq -n --arg name "$LLM_MODEL" '{name: $name}' 2>/dev/null) || return 0
    model_info=$(curl -s --proto '=http,https' --proto-redir '=https' --connect-timeout 3 --max-filesize 2097152 --max-time 5 -X POST -H "Content-Type: application/json" --data-binary "$show_payload" -- "${ollama_base_url}/api/show" 2>/dev/null)
    
    # JSON geçerli mi kontrol et
    if [[ -n "$model_info" ]] && echo "$model_info" | jq . >/dev/null 2>&1; then
        # Error alanı var mı kontrol et
        if echo "$model_info" | jq -e 'has("error")' >/dev/null 2>&1; then
            local error_msg
            error_msg=$(echo "$model_info" | jq -r '.error' 2>/dev/null || echo "Bilinmeyen hata")
            print -r -- ""
            print -r -- "${c_bred}❌ Hata: LLM modeli '$LLM_MODEL' bulunamadı veya yüklenemedi.${c_reset}"
            print -r -- "${c_yel}ℹ️  Modeli indirmek için: ${c_bold}ollama pull $LLM_MODEL${c_reset}"
            print -r -- "${c_dim}   (Hata detayı: $error_msg)${c_reset}"
            return 1
        fi
    else
        # JSON geçersiz veya boş yanıt - sessizce devam et
    fi
    
    return 0
}

# =================== ANA ZLE WIDGET'I =====================

smart_accept_line() {
    local original_command="$BUFFER"
    local user_command
    local mode

    # ── Guard 1: AI Agent / Shell Integration bypass ──
    # AI agent terminallerinde kendi ^M hook'larını kullanmalarına izin veriyoruz.
    if _smart_is_ai_agent; then
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return
    fi

    # Boş komut kontrolü
    if [[ -z "$original_command" ]]; then
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return
    fi

    # Doğrudan çalıştırma (/ prefixi)
    if [[ "$original_command" == /* ]]; then
        BUFFER="${original_command#/}"
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return
    fi

    # Mod belirleme ve Pipe yakalama
    local piped_output=""
    
    # Eğer komut içinde "| @@" varsa (Pipe to Chat)
    if [[ "$original_command" == *"| @@"* ]] || [[ "$original_command" == *"|@@"* ]]; then
        mode="chat"
        # Komutu '| @@' (veya '|@@') noktasından böl
        local pre_pipe
        local post_pipe
        if [[ "$original_command" == *"| @@"* ]]; then
            pre_pipe="${original_command%%| @@*}"
            post_pipe="${original_command#*| @@}"
        else
            pre_pipe="${original_command%%|@@*}"
            post_pipe="${original_command#*|@@}"
        fi
        
        # Ön kısımdaki komutu çalıştır ve çıktısını al
        # '| @@' hattı da diğer komutlar gibi kara listeden geçer; eval ile
        # çalıştırılan metin onaysız yürütülmemeli.
        if _is_blacklisted "$pre_pipe"; then
            local c_bred="$(_se_ansi '1;31')" c_rst="$(_se_ansi '0')"
            print -r -- ""
            print -r -- "${c_bred}🚫 GÜVENLİK UYARISI: '| @@' hattındaki komut kara listeye takıldı.${c_rst}"
            _smart_log "PIPE_BLACKLIST_BLOCKED" "$pre_pipe"
            BUFFER=""
            zle redisplay
            return
        fi
        if [[ "$(whence -w _confirm_execution 2>/dev/null)" == *function* ]] && ! _confirm_execution "$pre_pipe"; then
            BUFFER=""
            zle redisplay
            return
        fi
        _tty_spinner_show "⏳ Komut çalıştırılıyor ve çıktısı alınıyor..."
        local pipe_tmp_dir
        pipe_tmp_dir=$(umask 077; mktemp -d "${TMPDIR:-/tmp}/se_pipe.XXXXXX") || { BUFFER=""; zle redisplay; return; }
        local pipe_stderr="$pipe_tmp_dir/stderr"
        piped_output=$(eval "$pre_pipe" 2>"$pipe_stderr" | head -c 4096)
        local pipe_rc=$?
        local pipe_err_tail=""
        [[ -s "$pipe_stderr" ]] && pipe_err_tail=$(tail -n 5 "$pipe_stderr")
        rm -rf "$pipe_tmp_dir"
        _tty_spinner_clear
        _smart_log "PIPE_EXEC" "cmd: $pre_pipe | exit: $pipe_rc"
        
        # Eğer çıktı yoksa bilgi ver
        if [[ -z "$piped_output" ]]; then
            piped_output="(Komut boş çıktı döndürdü)"
        fi
        
        user_command="${post_pipe}"
        # Chat promptunun sonuna çıktıyı ekle
        user_command="${user_command}\n\n[ÇALIŞTIRILAN KOMUT]: ${pre_pipe}\n[KOMUT ÇIKTISI]:\n${piped_output}"
        if [[ -n "$pipe_err_tail" ]]; then
            user_command="${user_command}\n[STDERR (son 5 satır)]:\n${pipe_err_tail}"
        fi
        
    elif [[ "$original_command" == *"| @!"* ]] || [[ "$original_command" == *"|@!"* ]]; then
        local pre_pipe
        local post_pipe
        if [[ "$original_command" == *"| @!"* ]]; then
            pre_pipe="${original_command%%| @!*}"
            post_pipe="${original_command#*| @!}"
        else
            pre_pipe="${original_command%%|@!*}"
            post_pipe="${original_command#*|@!}"
        fi
        pre_pipe="${pre_pipe## }"
        pre_pipe="${pre_pipe%% }"
        post_pipe="${post_pipe## }"
        post_pipe="${post_pipe%% }"

        local c_bred="$(_se_ansi '1;31')" c_rst="$(_se_ansi '0')"
        if _is_blacklisted "$pre_pipe"; then
            print -r -- ""
            print -r -- "${c_bred}🚫 GÜVENLİK UYARISI: '| @!' hattındaki komut kara listeye takıldı.${c_rst}"
            _smart_log "PIPE_BLACKLIST_BLOCKED" "$pre_pipe"
            BUFFER=""
            zle redisplay
            return
        fi
        if [[ "$(whence -w _confirm_execution 2>/dev/null)" == *function* ]] && ! _confirm_execution "$pre_pipe"; then
            BUFFER=""
            zle redisplay
            return
        fi

        if [[ "$(whence -w _msajan_resolve_bin 2>/dev/null)" != *function* ]] || ! _msajan_resolve_bin >/dev/null 2>&1; then
            print -r -- ""
            [[ "$(whence -w _msajan_print_missing_hint 2>/dev/null)" == *function* ]] && _msajan_print_missing_hint || print -r -- "❌ msajan bulunamadı." >&2
            BUFFER=""
            zle redisplay
            return
        fi

        _tty_spinner_show "⏳ Komut çalıştırılıyor ve çıktısı msajan'a aktarılıyor..."
        local pipe_tmp_dir
        pipe_tmp_dir=$(umask 077; mktemp -d "${TMPDIR:-/tmp}/se_pipe.XXXXXX") || { BUFFER=""; zle redisplay; return; }
        local pipe_stderr="$pipe_tmp_dir/stderr"
        local pipe_out
        pipe_out=$(eval "$pre_pipe" 2>"$pipe_stderr" | head -c 4096)
        local pipe_rc=$?
        local pipe_err_tail=""
        [[ -s "$pipe_stderr" ]] && pipe_err_tail=$(tail -n 5 "$pipe_stderr")
        rm -rf "$pipe_tmp_dir"
        _tty_spinner_clear

        if [[ -z "$pipe_out" ]]; then
            pipe_out="(Komut boş çıktı döndürdü)"
        fi
        local pipe_task="${post_pipe:-Yukarıdaki komutun çıktısını ve varsa hatasını incele}"
        local combined_task="${pipe_task}"$'\n\n'"[ÇALIŞTIRILAN KOMUT]: ${pre_pipe}"$'\n'"[ÇIKIŞ KODU]: ${pipe_rc}"$'\n'"[KOMUT ÇIKTISI]:"$'\n'"${pipe_out}"
        if [[ -n "$pipe_err_tail" ]]; then
            combined_task+=$'\n'"[STDERR (son 5 satır)]:"$'\n'"${pipe_err_tail}"
        fi

        _smart_log "MSAJAN_PIPE_HANDOFF" "cmd: $pre_pipe | task: $pipe_task"
        BUFFER="$(_msajan_build_run_cmd "$combined_task")"
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return

    elif [[ "$original_command" == @@* ]]; then
        mode="chat"
        user_command="${original_command#@@}"
    elif [[ "$original_command" == @!* ]]; then
        local ms_task="${original_command#@!}"
        ms_task="${ms_task## }"
        ms_task="${ms_task%% }"
        local c_red="$(_se_ansi '31')" c_rst="$(_se_ansi '0')"
        if [[ -z "$ms_task" ]]; then
            print -r -- "" >&2
            print -r -- "${c_red}❌ Hata: msajan'a gönderilecek görev boş!${c_rst}" >&2
            BUFFER=""
            zle redisplay
            return
        fi
        if [[ "$(whence -w _msajan_resolve_bin 2>/dev/null)" != *function* ]] || ! _msajan_resolve_bin >/dev/null 2>&1; then
            print -r -- ""
            [[ "$(whence -w _msajan_print_missing_hint 2>/dev/null)" == *function* ]] && _msajan_print_missing_hint || print -r -- "❌ msajan bulunamadı." >&2
            BUFFER=""
            zle redisplay
            return
        fi
        _smart_log "MSAJAN_HANDOFF" "$ms_task"
        BUFFER="$(_msajan_build_run_cmd "$ms_task")"
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return
    elif [[ "$original_command" == @\?* ]]; then
        mode="explanation"
        user_command="${original_command#@?}"
    elif [[ "$original_command" == @* ]]; then
        mode="command"
        user_command="${original_command#@}"
    else
        # '@' veya '@?' olmadan girilen komutlar için LLM'e gitme
        BUFFER="$original_command"
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return
    fi
    # Baş ve sondaki boşlukları sil
    user_command="${user_command## }"
    user_command="${user_command%% }"
    user_command="$(echo "$user_command" | sed 's/^ *//;s/ *$//')"
    
    local c_red="$(_se_ansi '31')"
    local c_bred="$(_se_ansi '1;31')"
    local c_bblue="$(_se_ansi '1;34')"
    local c_bcyan="$(_se_ansi '1;36')"
    local c_rst="$(_se_ansi '0')"

    if [[ -z "$user_command" ]]; then
        print -r -- "" >&2
        print -r -- "${c_red}❌ Hata: LLM'ye gönderilecek komut boş!${c_rst}" >&2
        BUFFER=""
        zle redisplay
        return
    fi

    # LLM bağlantısını kontrol et
    if ! _check_llm_connection; then
        BUFFER=""
        zle redisplay
        return
    fi

    # Beyaz liste kontrolü (sadece komut modunda)
    if [[ "$mode" == "command" ]] && _is_whitelisted "$user_command"; then
        BUFFER="$user_command"
        zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        return
    fi

    # Kara liste kontrolü
    if [[ "$mode" == "command" ]] && _is_blacklisted "$user_command"; then
        print -r -- ""
        print -r -- "${c_bred}🚫 GÜVENLİK UYARISI: Komut kara listeye takıldı. İşlem durduruldu.${c_rst}"
        _smart_log "BLACKLIST_BLOCKED" "$user_command"
        BUFFER=""
        zle redisplay
        return
    fi

    # LLM çağrısı
    local llm_response
    llm_response=$(_call_llm "$user_command" "$mode")
    if [[ $? -ne 0 ]]; then
        if [[ -n "$llm_response" ]]; then
            print -r -- "$llm_response" >&2
        fi
        BUFFER=""
        zle redisplay
        return
    fi

    # Açıklama modu
    if [[ "$mode" == "explanation" ]]; then
        if [[ -z "$llm_response" || "$llm_response" == "DANGER" ]]; then
            print -r -- ""
            print -r -- "${c_red}❌ Hata: Geçerli bir açıklama alınamadı veya istek tehlikeli bulundu.${c_rst}"
            _smart_log "EXPLANATION_ERROR" "Response: $llm_response"
        else
            print -r -- ""
            print -r -- "${c_bblue}🧠 Açıklama:${c_rst}"
            print -r -- "$llm_response"
            _smart_log "EXPLANATION_SUCCESS" "Request: $user_command"
        fi
        BUFFER=""
        zle redisplay
        return
    fi

    # Sohbet (Chat) modu
    if [[ "$mode" == "chat" ]]; then
        if [[ -z "$llm_response" || "$llm_response" == "DANGER" ]]; then
            print -r -- ""
            print -r -- "${c_red}❌ Hata: Sohbet yanıtı alınamadı veya istek tehlikeli bulundu.${c_rst}"
            _smart_log "CHAT_ERROR" "Response: $llm_response"
        else
            print -r -- ""
            print -r -- "${c_bcyan}💬 Sohbet:${c_rst}"
            print -r -- "$llm_response"
            _smart_log "CHAT_SUCCESS" "Request: $user_command"
        fi
        BUFFER=""
        zle redisplay
        return
    fi

    # Komut modu - _call_llm zaten temiz komut döndürüyor
    local suggested_command="$llm_response"

    if [[ -z "$suggested_command" || "$suggested_command" == "null" ]]; then
        print -r -- ""
        print -r -- "${c_red}❌ Hata: LLM'den geçerli bir komut alınamadı.${c_rst}"
        _smart_log "LLM_INVALID_COMMAND" "Response: $llm_response"
        BUFFER=""
        zle redisplay
        return
    fi

    if [[ "$suggested_command" == "DANGER" ]]; then
        print -r -- ""
        print -r -- "${c_red}🚫 Tehlikeli komut isteği LLM tarafından reddedildi.${c_rst}"
        _smart_log "LLM_DANGER_DETECTED" "Request: $user_command"
        BUFFER=""
        zle redisplay
        return
    fi

    # Önerilen komutun güvenlik kontrolü
    if [[ "$(whence -w _detect_anomalies 2>/dev/null)" == *function* ]] && ! _detect_anomalies "$suggested_command"; then
        print -r -- ""
        print -r -- "${c_bred}🚫 GÜVENLİK UYARISI: Önerilen komutta şüpheli kalıp tespit edildi ve engellendi.${c_rst}"
        BUFFER=""
        zle redisplay
        return
    fi
    if _is_blacklisted "$suggested_command"; then
        print -r -- ""
        print -r -- "${c_bred}🚫 GÜVENLİK UYARISI: LLM potansiyel olarak tehlikeli bir komut önerdi (kara liste) ve engellendi.${c_rst}"
        _smart_log "LLM_BLACKLIST_BLOCKED" "Request: $user_command | Suggestion: $suggested_command"
        BUFFER=""
        zle redisplay
        return
    fi

    # Risk değerlendirmesi ve onay (fail-closed)
    if [[ "$(whence -w _confirm_execution 2>/dev/null)" == *function* ]]; then
        if ! _confirm_execution "$suggested_command"; then
            BUFFER=""
            zle redisplay
            return
        fi
    else
        print -r -- "${c_bred}🚫 Güvenlik onay fonksiyonu yüklü değil (fail-closed).${c_rst}"
        BUFFER=""
        zle redisplay
        return
    fi
    
    # Kullanıcı onayı
    local c_blue="$(_se_ansi '94')"
    local c_green="$(_se_ansi '1;32')"
    local c_cyan="$(_se_ansi '1;36')"
    local c_red="$(_se_ansi '31')"
    local c_reset="$(_se_ansi '0')"
    local display_cmd="$suggested_command"
    if [[ "$(whence -w _strip_terminal_controls 2>/dev/null)" == *function* ]]; then
        display_cmd=$(_strip_terminal_controls "$suggested_command")
    fi
    print -r -- ""
    print -r -- "🤔 Şunu mu demek istediniz? (${c_blue}${user_command}${c_reset})"
    print -r -- "${c_green}$ ${display_cmd}${c_reset}"

    # Risk rozetini göster
    if [[ "$(whence -w _assess_risk 2>/dev/null)" == *function* ]]; then
        local risk_score=$(_assess_risk "$suggested_command")
        print -r -- "   $(_risk_badge "$risk_score")"
    fi

    # ── Guard 2: TTY kontrolü (fail-closed) ──
    if [[ ! -t 0 ]]; then
        if [[ "${SMART_EXECUTE_ALLOW_NON_TTY_EXEC:-0}" == "1" ]]; then
            _smart_log "EXECUTE" "Non-TTY opt-in execute | Input: $user_command | Command: $suggested_command"
            BUFFER=$suggested_command
            zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
        else
            _smart_log "NON_TTY_BLOCKED" "Input: $user_command | Suggestion: $suggested_command"
            print -r -- "ℹ️  Etkileşimsiz oturumda otomatik çalıştırma kapalı (SMART_EXECUTE_ALLOW_NON_TTY_EXEC=1 ile açılır)." >&2
            BUFFER=""
            zle redisplay
        fi
        return
    fi

    local has_msajan=false
    if [[ "$(whence -w _msajan_resolve_bin 2>/dev/null)" == *function* ]] && _msajan_resolve_bin >/dev/null 2>&1; then
        has_msajan=true
    fi
    local prompt_text='?Çalıştır [E], Düzenle [D], Açıkla [A], İptal [diğer]? '
    if [[ "$has_msajan" == "true" ]]; then
        prompt_text='?Çalıştır [E], Düzenle [D], Açıkla [A], msajan [M], İptal [diğer]? '
    fi

    while true; do
        read -k1 -r "$prompt_text"
        echo

        if [[ $REPLY =~ ^[Ee]$ ]]; then
            _smart_log "EXECUTE" "Input: $user_command | Command: $suggested_command"
            BUFFER=$suggested_command
            zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
            break
        elif [[ $REPLY =~ ^[Dd]$ ]]; then
            BUFFER=$suggested_command
            zle redisplay
            break
        elif [[ $REPLY =~ ^[Aa]$ ]]; then
            local expl
            expl=$(_call_llm "$suggested_command" "explanation")
            if [[ $? -eq 0 && -n "$expl" ]]; then
                print -r -- "${c_cyan}🧠 Açıklama:${c_reset}"
                print -r -- "$expl"
            else
                print -r -- "${c_red}❌ Açıklama alınamadı.${c_reset}"
            fi
        elif [[ "$has_msajan" == "true" && $REPLY =~ ^[Mm]$ ]]; then
            local handoff_task="${user_command} (AiTerm ilk önerisi: ${suggested_command})"
            _smart_log "HANDOFF_MSAJAN" "Input: $user_command | Suggestion: $suggested_command"
            BUFFER="$(_msajan_build_run_cmd "$handoff_task")"
            zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE
            break
        else
            _smart_log "CANCEL" "Input: $user_command"
            BUFFER=""
            zle redisplay
            break
        fi
    done
}

# =================== KONFIGÜRASYON SİHİRBAZI =====================
# Sihirbazın tek uygulaması src/modules/wizard.zsh içindedir (_create_config_wizard).
# Burada kopyası tutulmuyordu: iki tanım birbirini gölgeliyor ve bakımı bölüyordu.

# =================== MODEL YÖNETİMİ VE REHBER =====================

_smart_config_file() {
    if [[ -f "$SMART_EXECUTE_CONFIG_DIR/.smart_execute_security.conf" ]]; then
        print -r -- "$SMART_EXECUTE_CONFIG_DIR/.smart_execute_security.conf"
    elif [[ -f "$SMART_EXECUTE_CONFIG_DIR/security.conf" ]]; then
        print -r -- "$SMART_EXECUTE_CONFIG_DIR/security.conf"
    else
        print -r -- "$SMART_EXECUTE_CONFIG_DIR/.smart_execute_security.conf"
    fi
}

_smart_config_set_kv() {
    local key="$1"
    local value="$2"

    if [[ ! "$key" =~ '^[A-Z0-9_]+$' ]]; then
        print -r -- "❌ Geçersiz yapılandırma anahtarı: $key" >&2
        return 1
    fi
    if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
        print -r -- "❌ Yapılandırma değeri satır sonu içeremez: $key" >&2
        return 1
    fi

    local conf_dir="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
    mkdir -p "$conf_dir" 2>/dev/null || return 1
    chmod 700 "$conf_dir" 2>/dev/null || true

    local conf_file
    conf_file=$(_smart_config_file)

    local escaped
    escaped=$(KV_VAL="$value" perl -e '
        $v = $ENV{KV_VAL};
        $v =~ s/([\\"`\$])/\\$1/g;
        print $v;
    ') || return 1

    local tmp_file
    tmp_file=$(mktemp "${conf_dir}/.conf.tmp.XXXXXX") || return 1

    if [[ -f "$conf_file" ]]; then
        if ! (
            umask 077
            KV_KEY="$key" KV_ESC="$escaped" perl -ne '
                BEGIN { $k = $ENV{KV_KEY}; $e = $ENV{KV_ESC}; $done = 0; $ends_nl = 1; }
                if (/^\s*\Q$k\E=/) {
                    if (!$done) {
                        print "\n" unless $ends_nl;
                        print "$k=\"$e\"\n";
                        $done = 1;
                        $ends_nl = 1;
                    }
                    next;
                }
                print;
                $ends_nl = /\n\z/;
                END {
                    if (!$done) {
                        print "\n" unless $ends_nl;
                        print "$k=\"$e\"\n";
                    }
                }
            ' "$conf_file" > "$tmp_file"
        ); then
            rm -f "$tmp_file"
            return 1
        fi
    else
        ( umask 077; print -r -- "${key}=\"${escaped}\"" > "$tmp_file" ) || { rm -f "$tmp_file"; return 1; }
    fi

    chmod 600 "$tmp_file" 2>/dev/null || true
    mv "$tmp_file" "$conf_file" || { rm -f "$tmp_file"; return 1; }
    chmod 600 "$conf_file" 2>/dev/null || true

    typeset -g "${key}=${value}"
    if [[ "$(whence -w _refresh_model_map 2>/dev/null)" == *function* ]]; then
        _refresh_model_map
    fi
}

_smart_provider_model_key() {
    case "$1" in
        "ollama")        print -r -- "LLM_MODEL" ;;
        "ollama_remote") print -r -- "OLLAMA_REMOTE_MODEL" ;;
        "openai")        print -r -- "OPENAI_MODEL" ;;
        "azure")         print -r -- "AZURE_OPENAI_DEPLOYMENT" ;;
        "anthropic")     print -r -- "ANTHROPIC_MODEL" ;;
        "gemini")        print -r -- "GEMINI_MODEL" ;;
        *)               return 1 ;;
    esac
}

_smart_active_model() {
    local provider="${LLM_PROVIDER:-ollama}"
    case "$provider" in
        "ollama")        print -r -- "${LLM_MODEL:-gemma3:1b-it-qat}" ;;
        "ollama_remote") print -r -- "${OLLAMA_REMOTE_MODEL:-${LLM_MODEL:-gemma3:1b-it-qat}}" ;;
        "openai")        print -r -- "${OPENAI_MODEL:-gpt-4o-mini}" ;;
        "azure")         print -r -- "${AZURE_OPENAI_DEPLOYMENT:-${OPENAI_MODEL:-gpt-4o-mini}}" ;;
        "anthropic")     print -r -- "${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}" ;;
        "gemini")        print -r -- "${GEMINI_MODEL:-gemini-3.1-pro-preview}" ;;
        *)               print -r -- "${LLM_MODEL:-unknown}" ;;
    esac
}

_smart_active_endpoint() {
    local provider="${LLM_PROVIDER:-ollama}"
    case "$provider" in
        "ollama")
            local base="${LLM_URL:-http://localhost:11434}"
            base="${base%/}"
            base="${base%/api/generate}"
            base="${base%/api/chat}"
            if [[ "${OLLAMA_API_MODE:-chat}" == "generate" ]]; then
                print -r -- "${base}/api/generate"
            else
                print -r -- "${base}/api/chat"
            fi
            ;;
        "ollama_remote")
            local rem=""
            if [[ "$(whence -w _ollama_remote_url 2>/dev/null)" == *function* ]]; then
                rem=$(_ollama_remote_url 2>/dev/null || true)
            else
                rem="${OLLAMA_REMOTE_URL:-}"
            fi
            print -r -- "${rem:-(tanımlı değil)}"
            ;;
        "openai")
            if [[ "$(whence -w _openai_url 2>/dev/null)" == *function* ]]; then
                _openai_url
            else
                print -r -- "${OPENAI_BASE_URL:-https://api.openai.com/v1/chat/completions}"
            fi
            ;;
        "azure")
            if [[ "$(whence -w _azure_openai_url 2>/dev/null)" == *function* ]]; then
                _azure_openai_url 2>/dev/null || print -r -- "(tanımlı değil)"
            else
                print -r -- "${AZURE_OPENAI_ENDPOINT:-(tanımlı değil)}"
            fi
            ;;
        "anthropic")
            if [[ "$(whence -w _anthropic_url 2>/dev/null)" == *function* ]]; then
                _anthropic_url
            else
                print -r -- "${ANTHROPIC_BASE_URL:-https://api.anthropic.com/v1/messages}"
            fi
            ;;
        "gemini")
            print -r -- "${LLM_PROVIDERS[gemini]:-https://generativelanguage.googleapis.com/v1beta/models}"
            ;;
        *)
            print -r -- "(bilinmiyor)"
            ;;
    esac
}

_smart_model_command() {
    local sub="${1:-}"
    local conf_file
    conf_file=$(_smart_config_file)

    case "$sub" in
        ""|"show")
            print -r -- "Aktif LLM:"
            print -r -- "  Sağlayıcı : ${LLM_PROVIDER:-ollama}"
            print -r -- "  Model     : $(_smart_active_model)"
            print -r -- "  Uç Nokta  : $(_smart_active_endpoint)"
            print -r -- "  Ayar      : $conf_file"
            print -r -- ""
            print -r -- "Kayıtlı Modeller:"
            print -r -- "  ollama        : ${LLM_MODEL:-gemma3:1b-it-qat}"
            [[ -n "${OLLAMA_REMOTE_URL:-}${OLLAMA_REMOTE_HOST:-}" ]] && \
                print -r -- "  ollama_remote : ${OLLAMA_REMOTE_MODEL:-${LLM_MODEL:-gemma3:1b-it-qat}} (${OLLAMA_REMOTE_URL:-$OLLAMA_REMOTE_HOST})"
            print -r -- "  openai        : ${OPENAI_MODEL:-gpt-4o-mini}${OPENAI_BASE_URL:+ ($OPENAI_BASE_URL)}"
            [[ -n "${AZURE_OPENAI_ENDPOINT:-}${AZURE_OPENAI_DEPLOYMENT:-}" ]] && \
                print -r -- "  azure         : ${AZURE_OPENAI_DEPLOYMENT:-(yok)} (${AZURE_OPENAI_ENDPOINT:-(yok)})"
            print -r -- "  anthropic     : ${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}${ANTHROPIC_BASE_URL:+ ($ANTHROPIC_BASE_URL)}"
            print -r -- "  gemini        : ${GEMINI_MODEL:-gemini-3.1-pro-preview}"
            print -r -- ""
            print -r -- "Hızlı Değiştirme:"
            print -r -- "  aiterm model ollama qwen35-ajan-aiterm"
            print -r -- "  aiterm model openai qwen4-35b-a3b-q4km http://192.168.1.107:8080/v1"
            print -r -- "  aiterm model list"
            return 0
            ;;
        "help"|"-h"|"--help")
            print -r -- "Kullanım: aiterm model [show | list [hedef] | <model> | <sağlayıcı> [<model> [url]]]"
            print -r -- ""
            print -r -- "  show                       Aktif ve kayıtlı modelleri göster"
            print -r -- "  list [sağlayıcı|url]       Sunucudaki modelleri listele (Ollama / OpenAI-uyumlu)"
            print -r -- "  <sağlayıcı>                Sağlayıcıya geç (kayıtlı model/URL korunur)"
            print -r -- "  <model>                    Aktif sağlayıcının model adını değiştir"
            print -r -- "  <sağlayıcı> <model> [url]  Sağlayıcı, model ve isteğe bağlı URL'yi kaydet"
            print -r -- ""
            print -r -- "Sağlayıcılar: ollama, ollama_remote, openai, azure, anthropic, gemini"
            print -r -- "Not: OpenAI/Anthropic için url='default' vererek özel base URL sıfırlanır."
            print -r -- ""
            print -r -- "Örnekler:"
            print -r -- "  aiterm model ollama"
            print -r -- "  aiterm model ollama qwen35-ajan-aiterm"
            print -r -- "  aiterm model openai gpt-4o-mini default"
            print -r -- "  aiterm model openai qwen4-35b-a3b-q4km http://192.168.1.107:8080/v1"
            print -r -- "  aiterm model list http://192.168.1.107:8080/v1"
            return 0
            ;;
        "list")
            local target="${2:-${LLM_PROVIDER:-ollama}}"
            local url="" raw="" models="" key=""
            local -a auth_hdr=()

            if [[ "$target" == "ollama" ]]; then
                local base="${LLM_URL:-http://localhost:11434}"
                base="${base%/}"
                base="${base%/api/generate}"
                base="${base%/api/chat}"
                url="${base}/api/tags"
                raw=$(curl ${=SMART_EXECUTE_CURL_OPTS:-} -s --max-time 3 "$url" 2>/dev/null)
                models=$(print -r -- "$raw" | LC_ALL=C jq -r '.models[]?.name // empty' 2>/dev/null)
            elif [[ "$target" == "ollama_remote" ]]; then
                local rem=""
                if [[ "$(whence -w _ollama_remote_url 2>/dev/null)" == *function* ]]; then
                    rem=$(_ollama_remote_url 2>/dev/null || true)
                fi
                if [[ -z "$rem" ]]; then
                    print -r -- "❌ OLLAMA_REMOTE_URL tanımlı değil." >&2
                    return 1
                fi
                url="${rem%/}/api/tags"
                raw=$(curl ${=SMART_EXECUTE_CURL_OPTS:-} -s --max-time 3 "$url" 2>/dev/null)
                models=$(print -r -- "$raw" | LC_ALL=C jq -r '.models[]?.name // empty' 2>/dev/null)
            elif [[ "$target" == http://* || "$target" == https://* || ( "$target" == "openai" && -n "${OPENAI_BASE_URL:-}" ) ]]; then
                local base="$target"
                [[ "$target" == "openai" ]] && base="$OPENAI_BASE_URL"
                base="${base%/}"
                base="${base%/chat/completions}"
                if [[ "$base" == */v1 ]]; then
                    url="${base}/models"
                else
                    url="${base}/v1/models"
                fi
                if [[ "$(whence -w _validate_http_url 2>/dev/null)" == *function* ]] && ! _validate_http_url "$url" 0; then
                    print -r -- "❌ Geçersiz model listesi URL'i: $url" >&2
                    return 1
                fi
                # OPENAI_API_KEY yalnız resmi api.openai.com veya yapılandırılmış OPENAI_BASE_URL'e (HTTPS veya loopback) gider.
                local send_key=false
                if [[ "$url" == https://api.openai.com/* ]]; then
                    send_key=true
                elif [[ -n "${OPENAI_BASE_URL:-}" && "$url" == "${OPENAI_BASE_URL%/}"* ]]; then
                    if ! [[ "$(whence -w _validate_http_url 2>/dev/null)" == *function* ]] || _validate_http_url "$url" 1; then
                        send_key=true
                    fi
                fi
                local list_cfg=""
                if [[ "$send_key" == "true" && "$(whence -w _resolve_api_key 2>/dev/null)" == *function* ]]; then
                    key=$(_resolve_api_key OPENAI_API_KEY openai_api_key 2>/dev/null || true)
                    if [[ -n "$key" && "$key" != "dummy" ]]; then
                        list_cfg=$(umask 077; mktemp "${TMPDIR:-/tmp}/aiterm_list.XXXXXX") || return 1
                        local safe_k="${key//\\/\\\\}"
                        safe_k="${safe_k//\"/\\\"}"
                        print -r -- "header = \"Authorization: Bearer ${safe_k}\"" > "$list_cfg"
                        chmod 600 "$list_cfg" 2>/dev/null || true
                        auth_hdr=(--config "$list_cfg")
                    fi
                fi
                raw=$(curl -s --proto '=http,https' --proto-redir '=https' --connect-timeout 3 --max-filesize 2097152 --max-time 3 "${auth_hdr[@]}" -- "$url" 2>/dev/null)
                [[ -n "$list_cfg" ]] && rm -f "$list_cfg"
                models=$(print -r -- "$raw" | LC_ALL=C jq -r '.data[]?.id // empty' 2>/dev/null)
            else
                local configured
                configured=$(LLM_PROVIDER="$target" _smart_active_model)
                print -r -- "$target kayıtlı model: $configured"
                print -r -- "Değiştirmek için: aiterm model $target <model>"
                return 0
            fi

            if [[ -z "$raw" ]]; then
                print -r -- "❌ Sunucudan yanıt alınamadı: $url" >&2
                return 1
            fi
            if [[ -z "$models" ]]; then
                print -r -- "❌ Model listesi okunamadı veya boş: $url" >&2
                return 1
            fi
            print -r -- "Modeller ($url):"
            print -r -- "$models" | sed 's/^/  - /'
            return 0
            ;;
        "set")
            shift
            ;;
    esac

    if [[ $# -eq 0 ]]; then
        print -r -- "❌ Kullanım: aiterm model [show | list [hedef] | <model> | <sağlayıcı> [<model> [url]]]" >&2
        return 1
    fi

    local is_known_provider=false
    case "$1" in
        ollama|ollama_remote|openai|azure|anthropic|gemini)
            is_known_provider=true
            ;;
    esac

    if [[ $# -eq 1 ]]; then
        if [[ "$is_known_provider" == "true" ]]; then
            _smart_config_set_kv "LLM_PROVIDER" "$1" || return 1
        else
            local active_prov="${LLM_PROVIDER:-ollama}"
            local mkey
            mkey=$(_smart_provider_model_key "$active_prov") || {
                print -r -- "❌ Bilinmeyen aktif sağlayıcı: $active_prov" >&2
                return 1
            }
            _smart_config_set_kv "$mkey" "$1" || return 1
        fi
    elif [[ $# -eq 2 || $# -eq 3 ]]; then
        local new_prov="$1"
        local new_model="$2"
        local new_url="${3:-}"
        if [[ "$is_known_provider" != "true" ]]; then
            print -r -- "❌ Bilinmeyen sağlayıcı: $new_prov (geçerli: ollama, ollama_remote, openai, azure, anthropic, gemini)" >&2
            return 1
        fi
        local mkey
        mkey=$(_smart_provider_model_key "$new_prov") || return 1
        _smart_config_set_kv "LLM_PROVIDER" "$new_prov" || return 1
        _smart_config_set_kv "$mkey" "$new_model" || return 1

        if [[ -n "$new_url" ]]; then
            case "$new_prov" in
                "openai")
                    if [[ "$new_url" == "default" || "$new_url" == "official" || "$new_url" == "reset" ]]; then
                        _smart_config_set_kv "OPENAI_BASE_URL" "" || return 1
                    else
                        _smart_config_set_kv "OPENAI_BASE_URL" "$new_url" || return 1
                        if [[ "$new_url" != *api.openai.com* && -z "${OPENAI_API_KEY:-}" && ! -f "${SMART_EXECUTE_CONFIG_DIR}/openai_api_key" ]]; then
                            ( umask 077; print -r -- "dummy" > "${SMART_EXECUTE_CONFIG_DIR}/openai_api_key" )
                            chmod 600 "${SMART_EXECUTE_CONFIG_DIR}/openai_api_key" 2>/dev/null || true
                            print -r -- "ℹ️  Özel OpenAI-uyumlu uç için dummy anahtar oluşturuldu: ${SMART_EXECUTE_CONFIG_DIR}/openai_api_key (600)"
                        fi
                    fi
                    ;;
                "ollama")
                    _smart_config_set_kv "LLM_URL" "$new_url" || return 1
                    ;;
                "ollama_remote")
                    _smart_config_set_kv "OLLAMA_REMOTE_URL" "$new_url" || return 1
                    ;;
                "azure")
                    _smart_config_set_kv "AZURE_OPENAI_ENDPOINT" "$new_url" || return 1
                    ;;
                "anthropic")
                    if [[ "$new_url" == "default" || "$new_url" == "official" || "$new_url" == "reset" ]]; then
                        _smart_config_set_kv "ANTHROPIC_BASE_URL" "" || return 1
                    else
                        _smart_config_set_kv "ANTHROPIC_BASE_URL" "$new_url" || return 1
                    fi
                    ;;
            esac
        fi
    else
        print -r -- "❌ Fazla argüman. Kullanım: aiterm model [<model> | <sağlayıcı> [<model> [url]]]" >&2
        return 1
    fi

    print -r -- "✅ Aktif model güncellendi:"
    print -r -- "  Sağlayıcı : ${LLM_PROVIDER:-ollama}"
    print -r -- "  Model     : $(_smart_active_model)"
    print -r -- "  Uç Nokta  : $(_smart_active_endpoint)"
    print -r -- "  Ayar      : $conf_file"
    if [[ ! -o interactive ]]; then
        print -r -- "  (Açık terminallerde yenilemek için: source ~/.zshrc)"
    fi
}

_smart_howto() {
    local topic="${1:-all}"
    local print_all=false

    case "$topic" in
        ""|"all") print_all=true ;;
        shell|kabuk|shortcuts|model|models|provider|cli|run|agent|debug|budget|cache|trace|security|guvenlik|setup) ;;
        *)
            print -r -- "❌ Bilinmeyen howto konusu: $topic" >&2
            print -r -- "Geçerli konular: shell, model, cli, debug, security (veya all)" >&2
            return 1
            ;;
    esac

    if [[ "$print_all" == "true" || "$topic" == (shell|kabuk|shortcuts) ]]; then
        cat <<'EOF'
[shell] İnteraktif Kabuk Kısayolları
  @<istek>     Doğal dil isteğini terminal komutuna çevirir (onay ister)
  @?<komut>    Komutun ne yaptığını çalıştırmadan açıklar
  @@<soru>     Terminalden çıkmadan LLM ile serbest sohbet eder
  @!<görev>    Çok adımlı görevi msajan'a devreder (opsiyonel; | @! çıktı aktarır)
  /<komut>     LLM'i atlayıp komutu doğrudan çalıştırır
  Onay tuşları: [E] Çalıştır, [D] Düzenle, [A] Açıkla, [M] msajan (kuruluysa), [H] İptal
EOF
        [[ "$print_all" == "true" ]] && print -r -- ""
    fi

    if [[ "$print_all" == "true" || "$topic" == (model|models|provider) ]]; then
        cat <<'EOF'
[model] Model ve Sağlayıcı Değiştirme
  aiterm model                                                Aktif & kayıtlı modelleri göster
  aiterm model list                                           Aktif sunucudaki modelleri listele
  aiterm model list http://192.168.1.107:8080/v1              Belirtilen OpenAI-uyumlu uçtaki modeller
  aiterm model ollama                                         Kayıtlı Ollama modeline geç
  aiterm model openai                                         Kayıtlı OpenAI modeline geç
  aiterm model qwen35-ajan-aiterm                             Aktif sağlayıcının model adını değiştir
  aiterm model ollama qwen35-ajan-aiterm                      Yerel Ollama modelini ayarla
  aiterm model openai qwen4-35b-a3b-q4km http://192.168.1.107:8080/v1
  aiterm model openai gpt-4o-mini default                     Resmi api.openai.com ucuna dön
EOF
        [[ "$print_all" == "true" ]] && print -r -- ""
    fi

    if [[ "$print_all" == "true" || "$topic" == (cli|run|agent) ]]; then
        cat <<'EOF'
[cli] CLI ve AI Agent Kullanımı
  aiterm ask "<istek>"                 Komut önerisi al (command modu)
  aiterm explain "<komut>"             Komutu açıkla (explanation modu)
  aiterm run "<komut>"                 Çıktıyı ANSI temizleyip bağlam için kırpar
    -l, --max-lines <n>                Azami satır (varsayılan: 200)
    -b, --max-bytes <n>                Azami bayt (varsayılan: 10000)
    -f, --format <raw|markdown|json>   Çıktı biçimi (varsayılan: markdown)
    -s, --summary                      Çıktıyı LLM ile özetle
    -n, --no-strip                     ANSI renk kodlarını koru
  aiterm run -- <komut> <arg...>       eval kullanmadan doğrudan çalıştır
  aiterm agent "<görev>"               Çok adımlı görevi msajan'a devret (opsiyonel)
  aiterm agent status|check|sessions   msajan durum/kapı/oturum alt komutları
  aiterm onay                          msajan onay kuyruğu ve karar ekranı
  AITERM_AUTO_WRAP=true                Yüksek çıktılı araçları otomatik sar
  NO_COLOR=1                           Tüm renkli çıktıları kapat
EOF
        [[ "$print_all" == "true" ]] && print -r -- ""
    fi

    if [[ "$print_all" == "true" || "$topic" == (debug|budget|cache|trace) ]]; then
        cat <<'EOF'
[debug] Bütçe, İz ve Önbellek Yönetimi
  aiterm status                        Sağlayıcı, model, uç nokta ve bütçe özeti
  aiterm budget                        Oturum çağrı, süre, maliyet ve biçim hatası sayacı
  aiterm budget-reset                  Bütçe ve 3/3 biçim hatası kilidini sıfırla
  SMART_EXECUTE_TRACE=1 aiterm ask ... Anahtar maskeli JSONL iz kaydıyla çalıştır
  aiterm trace                         Son JSONL iz kayıtlarını göster
  aiterm cache-stats                   Önbellek istatistikleri
  aiterm cache-prune                   Süresi dolmuş kayıtları temizle
  aiterm cache-invalidate "<sorgu>"    Tek bir sorgunun önbelleğini sil
  aiterm cache-clear                   Tüm önbelleği temizle
EOF
        [[ "$print_all" == "true" ]] && print -r -- ""
    fi

    if [[ "$print_all" == "true" || "$topic" == (security|guvenlik|setup) ]]; then
        cat <<'EOF'
[security] Güvenlik ve Kurulum
  aiterm setup                         Etkileşimli kurulum sihirbazı
  SECURITY_LEVEL=1|2|3                 1=Paranoid, 2=Dengeli, 3=Rahat
  aiterm blacklist-refresh             Kara listeyi shipped şablondan yedekli tazele
  aiterm audit                         Son güvenlik ve LLM denetim kayıtlarını göster
  SMART_EXECUTE_HISTORY_CONTEXT=false  Kabuk geçmişini LLM bağlamına göndermeyi kapat
EOF
    fi

    if [[ "$print_all" == "true" ]]; then
        print -r -- ""
        print -r -- "Tek konu için: aiterm howto <shell|model|cli|debug|security>"
    fi
}

# =================== YÖNETİM KOMUTLARI =====================

# Smart Execute komutları
smart_execute_command() {
    case "$1" in
        "setup"|"wizard")
            _create_config_wizard
            ;;
        "model")
            shift
            _smart_model_command "$@"
            ;;
        "howto")
            shift
            _smart_howto "$@"
            ;;
        "cache-stats")
            if [[ "$(whence -w _cache_stats 2>/dev/null)" == *function* ]]; then
                _cache_stats
            else
                echo "Cache modülü yüklü değil"
            fi
            ;;
        "cache-prune")
            if [[ "$(whence -w _cleanup_cache 2>/dev/null)" == *function* ]]; then
                _cleanup_cache verbose
            else
                echo "Cache modülü yüklü değil"
            fi
            ;;
        "cache-invalidate")
            local inv_query="${2:-}"
            local inv_mode="${3:-command}"
            if [[ -z "$inv_query" ]]; then
                echo "Kullanım: smart-execute cache-invalidate \"<sorgu>\" [command|explanation|chat]" >&2
                return 1
            fi
            if [[ "$(whence -w _invalidate_cache_entry 2>/dev/null)" == *function* ]]; then
                local inv_key="$inv_query"
                if [[ "$(whence -w _build_cache_key 2>/dev/null)" == *function* ]]; then
                    inv_key=$(_build_cache_key "$inv_query" "$inv_mode")
                fi
                if _invalidate_cache_entry "$inv_key" || _invalidate_cache_entry "$inv_query"; then
                    echo "✅ Önbellek girdisi geçersiz kılındı: $inv_query"
                else
                    echo "ℹ️  Eşleşen önbellek girdisi bulunamadı: $inv_query"
                fi
            else
                echo "Cache modülü yüklü değil"
            fi
            ;;
        "cache-clear")
            if [[ "$(whence -w _clear_cache 2>/dev/null)" == *function* ]]; then
                _clear_cache
            else
                echo "Cache modülü yüklü değil"
            fi
            ;;
        "blacklist-refresh")
            if [[ -n "${BLACKLIST_TEMPLATE:-}" && -f "$BLACKLIST_TEMPLATE" ]]; then
                [[ -f "$BLACKLIST_FILE" ]] && cp "$BLACKLIST_FILE" "${BLACKLIST_FILE}.bak"
                cp "$BLACKLIST_TEMPLATE" "$BLACKLIST_FILE" && {
                    _smart_load_lists
                    echo "✅ Kara liste şablondan tazelendi: $BLACKLIST_FILE (${#BLACKLIST_PATTERNS[@]} kalıp)"
                    [[ -f "${BLACKLIST_FILE}.bak" ]] && echo "   yedek: ${BLACKLIST_FILE}.bak"
                }
            else
                echo "Kara liste şablonu bulunamadı (SMART_EXECUTE_DIR=$SMART_EXECUTE_DIR)"
            fi
            ;;
        "logs")
            [[ -f "$LOG_FILE" ]] && tail -n 20 "$LOG_FILE" || echo "Log dosyası bulunamadı"
            ;;
        "audit")
            [[ -f "$AUDIT_LOG" ]] && tail -n 20 "$AUDIT_LOG" || echo "Audit log dosyası bulunamadı"
            ;;
        "budget")
            if [[ "$(whence -w _session_budget_status 2>/dev/null)" == *function* ]]; then
                _session_budget_status
            else
                echo "Providers modülü yüklü değil"
            fi
            ;;
        "budget-reset")
            if [[ "$(whence -w _session_budget_reset 2>/dev/null)" == *function* ]]; then
                _session_budget_reset
                echo "✅ Oturum bütçesi ve biçim-hatası sayacı sıfırlandı."
            else
                echo "Providers modülü yüklü değil"
            fi
            ;;
        "trace")
            local trace_file="${SMART_EXECUTE_TRACE_FILE:-$SMART_EXECUTE_CONFIG_DIR/trace.jsonl}"
            if [[ -f "$trace_file" ]]; then
                tail -n 10 "$trace_file"
            else
                echo "İz dosyası bulunamadı: $trace_file (etkinleştirmek için: SMART_EXECUTE_TRACE=1)"
            fi
            ;;
        "agent")
            shift
            if [[ "$(whence -w _msajan_exec_agent 2>/dev/null)" == *function* ]]; then
                _msajan_exec_agent "$@"
            else
                echo "msajan köprü modülü yüklü değil" >&2
                return 127
            fi
            ;;
        "onay")
            shift
            if [[ "$(whence -w _msajan_exec_agent 2>/dev/null)" == *function* ]]; then
                _msajan_exec_agent onay "$@"
            else
                echo "msajan köprü modülü yüklü değil" >&2
                return 127
            fi
            ;;
        "status")
            echo "Smart Execute Status:"
            echo "  Config Dir: $SMART_EXECUTE_CONFIG_DIR"
            echo "  LLM Provider: ${LLM_PROVIDER:-ollama}"
            echo "  LLM Model: $(_smart_active_model)"
            echo "  Endpoint: $(_smart_active_endpoint)"
            echo "  Security Level: ${SECURITY_LEVEL:-2}"
            echo "  Cache: ${ENABLE_CACHE:-true}"
            echo "  Audit Log: ${ENABLE_AUDIT_LOG:-true}"
            echo "  Anomaly Detection: ${ENABLE_ANOMALY_DETECTION:-true}"
            echo "  Trace: ${SMART_EXECUTE_TRACE:-0}"
            local ms_bin=""
            if [[ "$(whence -w _msajan_resolve_bin 2>/dev/null)" == *function* ]]; then
                ms_bin=$(_msajan_resolve_bin 2>/dev/null || true)
            fi
            echo "  msajan Bridge: ${ms_bin:-bulunamadı (opsiyonel)}"
            if [[ "$(whence -w _session_budget_status 2>/dev/null)" == *function* ]]; then
                _session_budget_status | sed 's/^/  /'
            fi
            ;;
        "help"|*)
            echo "Smart Execute Komutları:"
            echo "  smart-execute setup     - Kurulum sihirbazını çalıştır"
            echo "  smart-execute model [list|<model>|<sağlayıcı> [<model> [url]]] - Model/sağlayıcı değiştir"
            echo "  smart-execute status    - Durum bilgisi göster"
            echo "  smart-execute budget    - Oturum bütçesi ve biçim-hatası durumunu göster"
            echo "  smart-execute budget-reset - Oturum bütçe/hata sayaçlarını sıfırla"
            echo "  smart-execute trace     - Son JSONL iz kayıtlarını göster"
            echo "  smart-execute logs      - Son logları göster"
            echo "  smart-execute audit     - Audit loglarını göster"
            echo "  smart-execute cache-stats - Cache istatistikleri"
            echo "  smart-execute cache-prune - Süresi dolmuş cache girdilerini temizle"
            echo "  smart-execute cache-invalidate \"<sorgu>\" [mod] - Tekil cache girdisini sil"
            echo "  smart-execute cache-clear - Cache'i temizle"
            echo "  smart-execute blacklist-refresh - Kara listeyi şablondan tazele"
            echo "  smart-execute howto [shell|model|cli|debug|security] - Pratik kullanım rehberi"
            echo "  smart-execute help      - Bu yardımı göster"
            ;;
    esac
}

# Alias tanımla
# NOT: `aiterm` alias'ı PATH'teki aiterm CLI'ını gölgeliyordu (alias komut
# konumunda executable'dan önce çözülür) -> CLI'ı bozmamak için kaldırıldı.
alias smart-execute='smart_execute_command'
alias se='smart_execute_command'

# =================== BAŞLATMA VE KURULUM =====================

# Gerekli araçları kontrol et
# Non-interactive shell'de (CI/CD, subshell) sadece uyar, scripti durdurma
for cmd in curl jq; do
    if ! command -v $cmd &> /dev/null; then
        if [[ -o interactive ]]; then
            echo "smart_execute: Hata - '$cmd' komutu bulunamadı. Lütfen kurun." >&2
            return 1
        else
            # Non-interactive: sessizce çık, pipeline'ı kırma
            return 0
        fi
    fi
done

# İlk kurulum kontrolü
if [[ ! -f "$SMART_EXECUTE_CONFIG_DIR/.smart_execute_security.conf" && ! -f "$SMART_EXECUTE_CONFIG_DIR/security.conf" ]]; then
    if [[ -o interactive ]] && ! _smart_is_ai_agent; then
        echo "🚀 Smart Execute v2.0 ilk kez çalışıyor!"
        echo "Kurulum sihirbazını çalıştırmak için: smart-execute setup"
    fi
    
    # Temel yapılandırmayı oluştur
    mkdir -p "$SMART_EXECUTE_CONFIG_DIR"
fi

# Listeleri yükle
_smart_load_lists

# Cache'i başlat
if [[ "$(whence -w _init_cache 2>/dev/null)" == *function* ]]; then
    _init_cache
fi

# Cache temizliği (güvenli)
if [[ "$(whence -w _cleanup_cache 2>/dev/null)" == *function* ]]; then
    local cache_cleanup_marker="$SMART_EXECUTE_CONFIG_DIR/.cache_cleanup_marker"
    local run_cleanup=true
    if [[ -f "$cache_cleanup_marker" ]]; then
        local marker_time=$(stat -c %Y "$cache_cleanup_marker" 2>/dev/null || stat -f %m "$cache_cleanup_marker" 2>/dev/null)
        local current_time=$(date +%s)
        if [[ $((current_time - marker_time)) -lt 86400 ]]; then
            run_cleanup=false
        fi
    fi
    if [[ "$run_cleanup" == "true" ]]; then
        (_cleanup_cache >/dev/null 2>&1 && touch "$cache_cleanup_marker" 2>/dev/null) &!
    fi
else
    # Manuel cache temizliği
    if [[ -d "$SMART_EXECUTE_CONFIG_DIR/cache" ]]; then
        find "$SMART_EXECUTE_CONFIG_DIR/cache" -name "*.cache" -mtime +1 -delete 2>/dev/null || true
    fi
fi

# Cross-shell desteğini kur
if [[ "$(whence -w setup_cross_shell_support 2>/dev/null)" == *function* ]]; then
    setup_cross_shell_support
fi

# ── Guard 3: Interactive-only ve Non-AI Agent ZLE bağlamaları ──
# Non-interactive shell'de veya AI agent terminallerinde ZLE modifikasyonlarını atlıyoruz.
if [[ -o interactive ]] && ! _smart_is_ai_agent; then
    # Orijinal widget'ı kaydet (daha önce kaydedilmediyse)
    if [[ -z "$_SMART_EXECUTE_ORIG_ACCEPT_LINE" ]]; then
        _SMART_EXECUTE_ORIG_ACCEPT_LINE=$(bindkey -L '^M' 2>/dev/null | awk '{print $NF}')
        [[ -z "$_SMART_EXECUTE_ORIG_ACCEPT_LINE" || "$_SMART_EXECUTE_ORIG_ACCEPT_LINE" == "smart_accept_line" ]] && _SMART_EXECUTE_ORIG_ACCEPT_LINE=".accept-line"
    fi

    zle -N smart_accept_line
    bindkey '^M' smart_accept_line
    bindkey '^J' smart_accept_line
    precmd_functions=(_smart_record_last_exit ${precmd_functions:#_smart_record_last_exit})
    
    # Başarılı yükleme mesajı (sadece gerçek interaktif terminallerde)
    echo "✅ Smart Execute v2.0 yüklendi!"
    echo "📚 Yardım için: smart-execute help"
    echo "⚙️  Kurulum için: smart-execute setup"
fi

_smart_log "SYSTEM" "Smart Execute v2.0 loaded successfully"
