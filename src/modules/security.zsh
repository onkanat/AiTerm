#!/bin/zsh
# Smart Execute Security Module
# Bu dosya gelişmiş güvenlik fonksiyonlarını içerir

# Güvenlik yapılandırmasını yükle
_load_security_config() {
    local config_file="$SMART_EXECUTE_CONFIG_DIR/.smart_execute_security.conf"
    if [[ -f "$config_file" ]]; then
        source "$config_file"
    else
        # Varsayılan değerler
        SECURITY_LEVEL=2
        MAX_COMMAND_LENGTH=1000
        RATE_LIMIT_PER_MINUTE=20
        SESSION_TIMEOUT=1800
        ENABLE_AUDIT_LOG=true
        ENABLE_ANOMALY_DETECTION=true
    fi
}

# Güvenli tek-satır alan temizleyici (audit/log sahteciliği önleme)
_sec_log_field() {
    local s="$1"
    s="${s//$'\r'/\\r}"
    s="${s//$'\n'/\\n}"
    s="${s//|/\\|}"
    print -r -- "$s"
}

# Gelişmiş audit loglama
_audit_log() {
    [[ "$ENABLE_AUDIT_LOG" != "true" ]] && return 0

    local level="$1"
    local action="$2" 
    local details="$3"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local user=${USER:-$(whoami)}
    local pid=$$
    local tty=${TTY:-$(tty 2>/dev/null || echo "unknown")}
    local pwd="$PWD"

    [[ -n "$AUDIT_LOG" ]] || return 0
    local audit_dir="${AUDIT_LOG:h}"
    [[ -d "$audit_dir" ]] || mkdir -p -m 700 "$audit_dir" 2>/dev/null
    chmod 700 "$audit_dir" 2>/dev/null || true
    [[ -f "$AUDIT_LOG" ]] || ( umask 077; : > "$AUDIT_LOG" ) 2>/dev/null
    chmod 600 "$AUDIT_LOG" 2>/dev/null || true

    if [[ "$(whence -w _mask_secrets 2>/dev/null)" == *function* && -n "$details" ]]; then
        details=$(_mask_secrets "$details")
    fi
    local safe_pwd safe_details safe_action safe_level
    safe_level=$(_sec_log_field "$level")
    safe_action=$(_sec_log_field "$action")
    safe_pwd=$(_sec_log_field "$pwd")
    safe_details=$(_sec_log_field "$details")

    ( umask 077; print -r -- "$timestamp|$safe_level|$user|$pid|$tty|$safe_pwd|$safe_action|$safe_details" >> "$AUDIT_LOG" )
}

# Risk değerlendirmesi
# NOT: zsh'de `[[ x =~ "desen" ]]` TIRNAKLI desende literal eşleşir; bu yüzden
# alt dize kontrolleri glob ile, gerçek regex gereken yer =~ ile yazılır.
_assess_risk() {
    local command="$1"
    local risk_score=0

    [[ "$command" == *sudo* ]] && (( risk_score += 3 ))
    [[ "$command" == *"rm -r"* || "$command" == *"rm -f"* || "$command" == *"rm -fr"* || "$command" == *"rm --recursive"* ]] && (( risk_score += 2 ))
    [[ "$command" == *">"* ]] && (( risk_score += 1 ))
    [[ "$command" == *chmod*777* ]] && (( risk_score += 4 ))
    local _r1='(curl|wget).*\|[[:space:]]*(sh|bash|zsh)'
    local _r2='(bash|sh|zsh)[[:space:]]+<\([[:space:]]*(curl|wget)'
    [[ "$command" =~ $_r1 ]] && (( risk_score += 5 ))
    [[ "$command" =~ $_r2 ]] && (( risk_score += 5 ))
    [[ "$command" == *eval* || "$command" == *exec* ]] && (( risk_score += 3 ))
    [[ "$command" == *"&&"* || "$command" == *"||"* ]] && (( risk_score += 1 ))
    [[ "$command" == *"/dev/sd"* || "$command" == *"/dev/nvme"* || "$command" == *"/dev/disk"* || "$command" == *"/dev/rdisk"* ]] && (( risk_score += 5 ))
    [[ "$command" == *"diskutil erase"* || "$command" == *mkfs* || "$command" == *"dd "* ]] && (( risk_score += 5 ))

    print -r -- "$risk_score"
}

# Kontrol karakterlerini ve ANSI CSI/OSC kaçış dizilerini temizler (UTF-8 güvenli, terminal spoofing önleme)
_strip_terminal_controls() {
    local s="$1"
    print -rn -- "$s" | perl -MEncode -0777 -ne '
        s/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)//g;
        s/\x1b\[[0-9;?]*[ -\/]*[@-~]//g;
        s/\x1b[P_X^].*?\x1b\\//gs;
        s/\x1b[@-Z\\-_]//g;
        $_ = Encode::decode("UTF-8", $_);
        s/\x9b[0-9;?]*[ -\/]*[@-~]//g;
        s/[\x00-\x08\x0b-\x1f\x7f\x80-\x9f]//g;
        print Encode::encode("UTF-8", $_);
    ' 2>/dev/null
}

# Input sanitization
_sanitize_input() {
    local input="$1"
    local max_len="${MAX_COMMAND_LENGTH:-1000}"
    [[ "$max_len" == <-> ]] || max_len=1000
    
    # Uzunluk kontrolü
    if (( ${#input} > max_len )); then
        _audit_log "SECURITY" "INPUT_TOO_LONG" "Length: ${#input}, Max: $max_len"
        return 1
    fi
    
    # Zararlı karakterleri kontrol et (ancak kaldırma, sadece uyar)
    if [[ "$input" =~ [\`\$\(\)\{\}] ]]; then
        _audit_log "WARNING" "SUSPICIOUS_CHARS" "Input: $input"
    fi
    
    print -r -- "$input"
}

# Rate limiting kontrolü (atomik yazım)
_check_rate_limit() {
    local current_minute=$(date '+%Y-%m-%d %H:%M')
    local dir="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
    mkdir -p -m 700 "$dir" 2>/dev/null
    local rate_file="$dir/.rate_limit"
    local count=0
    local limit="${RATE_LIMIT_PER_MINUTE:-20}"
    [[ "$limit" == <-> ]] || limit=20
    
    if [[ -f "$rate_file" ]]; then
        local last_minute=$(head -1 "$rate_file" 2>/dev/null)
        local raw_count=$(tail -1 "$rate_file" 2>/dev/null)
        if [[ "$last_minute" == "$current_minute" && "$raw_count" == <-> ]]; then
            count=$raw_count
        fi
    fi
    
    ((count++))
    
    if (( count > limit )); then
        _audit_log "SECURITY" "RATE_LIMIT_EXCEEDED" "Count: $count, Limit: $limit"
        return 1
    fi
    
    local tmp_rate
    tmp_rate=$(umask 077; mktemp "$dir/.rate_limit.XXXXXX") 2>/dev/null || return 0
    {
        print -r -- "$current_minute"
        print -r -- "$count"
    } > "$tmp_rate"
    chmod 600 "$tmp_rate" 2>/dev/null || true
    mv -f "$tmp_rate" "$rate_file" 2>/dev/null || rm -f "$tmp_rate"
    
    return 0
}

# Anomali tespiti (gerçek 5 dakikalık pencere)
_detect_anomalies() {
    [[ "$ENABLE_ANOMALY_DETECTION" != "true" ]] && return 0
    
    local command="$1"
    local anomaly_score=0
    local recent_commands=0
    
    # Son 5 dakikanın her dakikasını say (macOS date ve GNU date uyumlu)
    if [[ -f "$LOG_FILE" ]]; then
        local -a mins=()
        local off
        for off in 0 1 2 3 4; do
            if command -v gdate >/dev/null 2>&1; then
                mins+=("$(gdate '+%Y-%m-%d %H:%M' -d "${off} minutes ago")")
            else
                mins+=("$(date -v -${off}M '+%Y-%m-%d %H:%M' 2>/dev/null || date '+%Y-%m-%d %H:%M')")
            fi
        done
        local pat="${(j:|:)mins}"
        recent_commands=$(tail -n 1000 "$LOG_FILE" 2>/dev/null | grep -cE "$pat" 2>/dev/null || echo 0)
        [[ "$recent_commands" == <-> ]] || recent_commands=0
    fi
    (( recent_commands > 50 )) && ((anomaly_score += 2))
    
    # Şüpheli komut kalıpları
    local _anom_re='(curl[[:space:]].*\|[[:space:]]*(sh|bash|zsh)|wget[[:space:]].*\|[[:space:]]*(sh|bash|zsh)|bash[[:space:]]+<\([[:space:]]*(curl|wget)|base64.*exec|eval[[:space:]].*\$)'
    [[ "$command" =~ $_anom_re ]] && ((anomaly_score += 3))
    
    # Gece saatlerinde yoğun aktivite (00:00-06:00)
    local hour=$(date '+%H')
    [[ "$hour" == <-> ]] || hour=12
    (( hour >= 0 && hour <= 6 && recent_commands > 10 )) && ((anomaly_score += 1))
    
    local threshold=3
    [[ "${SECURITY_LEVEL:-2}" == "1" ]] && threshold=2
    if (( anomaly_score >= threshold )); then
        _audit_log "ANOMALY" "SUSPICIOUS_BEHAVIOR" "Score: $anomaly_score, Command: $command"
        return 1
    fi
    
    return 0
}

# Session timeout kontrolü
_check_session_timeout() {
    # AI agent veya TTY değilse zaman aşımını kontrol etme
    if [[ "$(whence -w _smart_is_ai_agent 2>/dev/null)" == *function* ]] && _smart_is_ai_agent; then
        return 0
    fi
    if [[ ! -t 0 ]]; then
        return 0
    fi

    local session_file="$SMART_EXECUTE_CONFIG_DIR/.session"
    local current_time=$(date +%s)
    
    if [[ -f "$session_file" ]]; then
        local last_activity=$(cat "$session_file" 2>/dev/null || echo 0)
        local time_diff=$((current_time - last_activity))
        
        if [[ $time_diff -gt $SESSION_TIMEOUT ]]; then
            _audit_log "SESSION" "TIMEOUT" "Inactive for ${time_diff}s"
            local c_yel="" c_rst=""
            [[ -z "${NO_COLOR:-}" ]] && { c_yel=$'\e[33m'; c_rst=$'\e[0m'; }
            print -r -- "" >&2
            print -r -- "${c_yel}⚠️  Oturum zaman aşımına uğradı. Lütfen devam etmek için Enter'a basın.${c_rst}" >&2
            # Update session file so user is not permanently locked out
            echo "$current_time" > "$session_file"
            return 1
        fi
    fi
    
    # Session dosyasını güncelle
    echo "$current_time" > "$session_file"
    return 0
}

# Risk seviyesine göre onay (fail-closed)
_confirm_execution() {
    local command="$1"
    local risk_score=$(_assess_risk "$command")
    local effective_max="${MAX_RISK_SCORE:-3}"
    [[ "$effective_max" == <-> ]] || effective_max=3
    [[ "${SECURITY_LEVEL:-2}" == "1" ]] && (( effective_max > 1 )) && effective_max=1
    local safe_cmd=$(_strip_terminal_controls "$command")
    
    # Fail-closed: TTY olmayan veya AI agent oturumlarında otomatik onay kapalıdır.
    # Otomasyon için açık SMART_EXECUTE_ALLOW_NON_TTY_EXEC=1 gerekir; yüksek risk yine engellenir.
    if [[ ! -t 0 ]] || { [[ "$(whence -w _smart_is_ai_agent 2>/dev/null)" == *function* ]] && _smart_is_ai_agent; }; then
        if [[ "${SMART_EXECUTE_ALLOW_NON_TTY_EXEC:-0}" == "1" ]] && (( risk_score <= effective_max )); then
            _audit_log "SECURITY" "NON_TTY_OPTIN_ALLOW" "Risk: $risk_score/$effective_max, Command: $safe_cmd"
            return 0
        fi
        _audit_log "SECURITY" "NON_TTY_CONFIRM_BLOCKED" "Risk: $risk_score/$effective_max, Command: $safe_cmd"
        print -r -- "🚫 Güvenlik: Etkileşimsiz (non-TTY/ajan) oturumda komut onayı fail-closed reddedildi (Risk: $risk_score/$effective_max)." >&2
        return 1
    fi
    
    if (( risk_score > effective_max )); then
        local c_red="" c_rst=""
        [[ -z "${NO_COLOR:-}" ]] && { c_red=$'\e[31m'; c_rst=$'\e[0m'; }
        print -r -- ""
        print -r -- "🚨 YÜKSEK RİSK KOMUTU TESPİT EDİLDİ!"
        print -r -- "Risk Seviyesi: $risk_score/$effective_max"
        print -r -- "Komut: ${c_red}${safe_cmd}${c_rst}"
        print -r -- ""
        read -r "confirmation?Devam etmek için 'CONFIRM' yazın (büyük harf): "
        
        if [[ "$confirmation" != "CONFIRM" ]]; then
            _audit_log "SECURITY" "HIGH_RISK_REJECTED" "Risk: $risk_score, Command: $safe_cmd"
            return 1
        else
            _audit_log "SECURITY" "HIGH_RISK_CONFIRMED" "Risk: $risk_score, Command: $safe_cmd"
        fi
    elif (( risk_score > 2 )); then
        print -r -- ""
        print -r -- "⚠️  Orta risk komutu (Risk: $risk_score)"
        read -k1 -r "?Devam et? [y/N]: "
        echo
        [[ $REPLY =~ ^[Yy]$ ]] || return 1
    fi
    
    return 0
}

# Güvenli JSON parsing (--arg ile filtre enjeksiyonuna kapalı)
_parse_json_safely() {
    local json="$1"
    local field="$2"
    
    if ! print -r -- "$json" | jq -e . >/dev/null 2>&1; then
        _audit_log "ERROR" "INVALID_JSON" "Input: $json"
        return 1
    fi
    
    local result
    result=$(print -r -- "$json" | jq -r --arg f "$field" '.[$f] // empty' 2>/dev/null)
    
    if [[ -z "$result" || "$result" == "null" ]]; then
        return 1
    fi
    
    print -r -- "$result"
    return 0
}

# Output sanitization (backtick, ANSI CSI/OSC, kontrol karakterleri ve uzunluk)
_sanitize_output() {
    local output="$1"
    local mode="${2:-command}"
    local max_len="${MAX_COMMAND_LENGTH:-1000}"
    [[ "$max_len" == <-> ]] || max_len=1000
    
    # Terminal kaçış dizileri ve kontrol karakterlerini temizle
    output=$(_strip_terminal_controls "$output")
    # backtick eval vektörünü kaldır
    output="${output//\`/}"
    
    # Komut modunda çok satırlı çıktıyı reddet (ekran gizleme/sahtecilik önlemi)
    if [[ "$mode" == "command" && ( "$output" == *$'\n'* || "$output" == *$'\r'* ) ]]; then
        _audit_log "SECURITY" "MULTILINE_COMMAND_BLOCKED" "Output contained newline"
        return 1
    fi
    
    if (( ${#output} > max_len )); then
        output="${output:0:$max_len}"
        _audit_log "WARNING" "OUTPUT_TRUNCATED" "Original length: ${#1}"
    fi
    
    print -r -- "$output"
}

# Başlangıçta güvenlik konfigürasyonunu yükle
_load_security_config
