#!/bin/zsh
# Smart Execute Multi-LLM Provider Module
# Bu dosya çoklu LLM sağlayıcı desteğini içerir

zmodload zsh/datetime 2>/dev/null || true

# --- Sağlayıcı sabitleri -----------------------------------------------------
typeset -gA LLM_PROVIDERS=(
    "ollama"         "http://localhost:11434/api/generate"
    "openai"         "https://api.openai.com/v1/chat/completions"
    "anthropic"      "https://api.anthropic.com/v1/messages"
    "gemini"         "https://generativelanguage.googleapis.com/v1beta/models"
)

typeset -gA LLM_MODELS=()

# Model haritasını (yeniden) kur. Modül yüklenirken LLM_MODEL henüz config'ten
# gelmemiş olabilir; bu yüzden config yüklendikten sonra (core içindeki
# _refresh_model_map çağrısı) ve her sağlayıcı çağrısında tazelenir. Aksi halde
# kullanıcının seçtiği model yok sayılıp varsayılan model isteniyordu
# ("model ... not found").
_refresh_model_map() {
    LLM_MODELS=(
        "ollama"    "${LLM_MODEL:-gemma3:1b-it-qat}"
        "openai"    "${OPENAI_MODEL:-gpt-4o-mini}"
        "azure"     "${AZURE_OPENAI_DEPLOYMENT:-${OPENAI_MODEL:-gpt-4o-mini}}"
        "anthropic" "${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}"
        "gemini"    "${GEMINI_MODEL:-gemini-3.1-pro-preview}"
    )
}

# --- Yardımcılar -------------------------------------------------------------

# URL şema/host doğrulaması (SSRF, file://, gömülü kimlik ve curl option injection önleme)
_validate_http_url() {
    local url="$1"
    local require_https="${2:-0}"
    [[ -n "$url" ]] || return 1
    [[ "$url" == -* ]] && return 1
    [[ "$url" == http://* || "$url" == https://* ]] || return 1
    [[ "$url" == *[[:space:]]* || "$url" == *$'\r'* || "$url" == *$'\n'* ]] && return 1
    local rest="${url#http://}"
    rest="${rest#https://}"
    local authority="${rest%%/*}"
    authority="${authority%%\?*}"
    authority="${authority%%#*}"
    [[ -n "$authority" && "$authority" != *@* ]] || return 1
    local _auth_re='^([A-Za-z0-9._-]+|\[[0-9A-Fa-f:]+\])(:[0-9]+)?$'
    [[ "$authority" =~ $_auth_re ]] || return 1
    local host="${authority%%:*}"
    if [[ "$require_https" == "1" && "$url" == http://* ]]; then
        case "$host" in
            localhost|127.*|"[::1]"|::1) ;;
            *) return 1 ;;
        esac
    fi
    return 0
}

# Model / deployment / api-version URL yol parçası doğrulaması
_validate_url_segment() {
    local seg="$1"
    [[ -n "$seg" ]] || return 1
    [[ "$seg" == *..* || "$seg" == *\?* || "$seg" == *#* || "$seg" == *[[:space:]]* ]] && return 1
    local _seg_re='^[A-Za-z0-9._:@/-]+$'
    [[ "$seg" =~ $_seg_re ]]
}

# SMART_EXECUTE_CURL_OPTS beyaz-liste süzgeci (yalnız güvenli taşıma bayrakları)
_safe_curl_opts() {
    local raw="${SMART_EXECUTE_CURL_OPTS:-}"
    [[ -z "$raw" ]] && return 0
    local opt
    for opt in ${=raw}; do
        case "$opt" in
            --ipv4|--ipv6|-4|-6|--http1.1|--http2|--compressed)
                print -r -- "$opt"
                ;;
        esac
    done
}

# Güvenli curl POST: hassas başlıklar (API anahtarı) ve JSON gövde argv'da (ps) görünmez.
_curl_secure_post() {
    local url="$1"
    local timeout_sec="$2"
    local json_payload="$3"
    shift 3
    local -a extra_headers=("$@")

    _validate_http_url "$url" 0 || {
        _audit_log "SECURITY" "INVALID_PROVIDER_URL" "$url"
        return 1
    }

    local -a c_opts=()
    local o
    while IFS= read -r o; do
        [[ -n "$o" ]] && c_opts+=("$o")
    done < <(_safe_curl_opts)

    local tmp_dir
    tmp_dir=$(umask 077; mktemp -d "${TMPDIR:-/tmp}/aiterm_curl.XXXXXX") || return 1
    chmod 700 "$tmp_dir" 2>/dev/null || true
    local cfg_file="$tmp_dir/curl.cfg"
    local body_file="$tmp_dir/body.json"
    {
        print -r -- 'header = "Content-Type: application/json"'
        local hdr safe_hdr
        for hdr in "${extra_headers[@]}"; do
            [[ "$hdr" == *$'\n'* || "$hdr" == *$'\r'* ]] && { rm -rf "$tmp_dir"; return 1; }
            safe_hdr="${hdr//\\/\\\\}"
            safe_hdr="${safe_hdr//\"/\\\"}"
            print -r -- "header = \"${safe_hdr}\""
        done
    } > "$cfg_file"
    print -rn -- "$json_payload" > "$body_file"
    chmod 600 "$cfg_file" "$body_file" 2>/dev/null || true

    local rc=0
    curl "${c_opts[@]}" -s --proto '=http,https' --proto-redir '=https' --connect-timeout 5 --max-filesize 2097152 \
        --max-time "$timeout_sec" -X POST --config "$cfg_file" --data-binary "@$body_file" -- "$url" || rc=$?
    rm -rf "$tmp_dir"
    return $rc
}

# Uzak (LAN) Ollama adresi tamamen yapılandırmadan gelir; gömülü IP yoktur.
# Tanımlı değilse uzak sağlayıcı fallback zincirine hiç girmez.
_ollama_remote_url() {
    if [[ -n "${OLLAMA_REMOTE_URL:-}" ]]; then
        echo "${OLLAMA_REMOTE_URL%/}"
        return 0
    fi
    if [[ -n "${OLLAMA_REMOTE_HOST:-}" ]]; then
        echo "http://${OLLAMA_REMOTE_HOST}:11434"
        return 0
    fi
    return 1
}

# API anahtarı: önce çevre değişkeni, sonra 600 izinli dosya.
# Anahtar hiçbir zaman prompt/log/audit içine yazılmaz.
_resolve_api_key() {
    local env_name="$1"
    local file_name="$2"
    local key="${(P)env_name:-}"
    if [[ -z "$key" && -n "${SMART_EXECUTE_CONFIG_DIR:-}" && -f "$SMART_EXECUTE_CONFIG_DIR/$file_name" ]]; then
        key=$(<"$SMART_EXECUTE_CONFIG_DIR/$file_name")
    fi
    [[ -z "$key" ]] && return 1
    echo "$key"
}

# Sağlayıcıya gönderilecek tam prompt: sistem şablonu + mod talimatı + İSTEK.
_provider_prompt() {
    local user_prompt="$1"
    local mode="$2"
    if [[ "$(whence -w _get_enhanced_prompt 2>/dev/null)" == *function* ]]; then
        _get_enhanced_prompt "$user_prompt" "$mode"
    else
        printf 'Sen Linux/macOS terminal uzmanısın. SADECE JSON döndür.\nMod: %s\nKULLANICI İSTEĞİ: %s\n' "$mode" "$user_prompt"
    fi
}

_provider_system_prompt() {
    local user_prompt="$1"
    local mode="$2"
    if [[ "$(whence -w _get_system_prompt 2>/dev/null)" == *function* ]]; then
        _get_system_prompt "$user_prompt" "$mode"
    else
        printf 'Sen Linux/macOS terminal uzmanısın. SADECE {"%s": "..."} JSON döndür.\n' "$mode"
    fi
}

_provider_user_prompt() {
    local user_prompt="$1"
    local mode="$2"
    if [[ "$(whence -w _get_user_prompt 2>/dev/null)" == *function* ]]; then
        _get_user_prompt "$user_prompt" "$mode"
    else
        print -r -- "$user_prompt"
    fi
}

# LLM metninden hedef alanı (command/explanation/chat) çıkarır.
# Reasoning modellerin "thinking" bloğuna gömülü veya token limitinde kesilmiş
# JSON'u da yakalar. TEK uygulama: core ve provider katmanı bunu çağırır.
_extract_json_field() {
    local raw="$1"
    local mode="$2"
    [[ -z "$raw" || -z "$mode" ]] && return 0

    # 1. Geçerli JSON ise önce jq ile doğrudan hedef modu çıkar (katı mod kontrolü:
    # explanation modunda .command kabul edilmez; kaçışlı \" asla kırpılmaz).
    if print -r -- "$raw" | LC_ALL=C jq -e 'type == "object"' >/dev/null 2>&1; then
        local content
        content=$(print -r -- "$raw" | LC_ALL=C jq -r --arg m "$mode" 'if (.[$m] | type) == "string" then .[$m] else empty end' 2>/dev/null)
        if [[ -n "$content" ]]; then
            print -r -- "$content"
            return 0
        fi
        # Doğrudan Ollama ham zarfı ({"response": "{\"command\":...}"}) verildiyse içini çöz
        local inner
        inner=$(print -r -- "$raw" | LC_ALL=C jq -r 'if (.response | type) == "string" then .response else empty end' 2>/dev/null)
        if [[ -n "$inner" && "$inner" != "$raw" ]]; then
            _extract_json_field "$inner" "$mode"
            return $?
        fi
        # Geçerli JSON ama hedef mod alanı yok -> biçim hatası (yanlış mod sızmasın)
        return 0
    fi

    # 2. Yedek yol: thinking bloğuna gömülü JSON (command modunda kesik JSON reddedilir).
    # ((?:[^"\\]|\\.)*) kaçışlı tırnakları (\") tüketir, dizeyi erken kesmez.
    local extracted
    extracted=$(print -r -- "$raw" | MODE="$mode" perl -0777 -ne '
        binmode STDOUT, ":utf8";
        my $m = quotemeta($ENV{MODE});
        my $v;
        if (/"$m"\s*:\s*"((?:[^"\\]|\\.)*)"/s) {
            $v = $1;
        } elsif ($ENV{MODE} ne "command" && /"$m"\s*:\s*"((?:[^"\\]|\\.)*)/s) {
            $v = $1;
        } elsif (/\\"$m\\"\s*:\s*\\"((?:[^"\\]|\\.)*)\\"/s) {
            $v = $1;
            $v =~ s/\\\\"/\\"/g;
        }
        if (defined $v && length($v)) {
            $v =~ s{\\(["\\\/bfnrt]|u[0-9a-fA-F]{4})}{
                $1 eq "n" ? "\n" :
                $1 eq "r" ? "\r" :
                $1 eq "t" ? "\t" :
                $1 eq "b" ? "\b" :
                $1 eq "f" ? "\f" :
                $1 =~ /^u(.+)/ ? chr(hex($1)) : $1
            }ge;
            $v =~ s/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]//g;
            print $v;
        }
    ' 2>/dev/null)

    if [[ -n "$extracted" ]]; then
        print -r -- "$extracted"
    fi
}

# --- Sorgu karmaşıklığı ve sağlayıcı seçimi ----------------------------------
_assess_query_complexity() {
    local query="$1"
    local complexity="simple"
    local word_count
    word_count=$(print -r -- "$query" | wc -w | tr -d ' ')

    (( word_count > 10 )) && complexity="medium"
    (( word_count > 20 )) && complexity="complex"

    if [[ "$query" =~ '(\||\&\&|\;|grep|awk|sed|find)' ]]; then
        complexity="medium"
    fi
    if [[ "$query" =~ '(while|for|if|case|function|\$\(|\{\})' ]]; then
        complexity="complex"
    fi

    echo "$complexity"
}

_select_best_provider() {
    local query="$1"

    # Varsayılan davranış: yapılandırmada AÇIKÇA seçilen sağlayıcı kullanılır.
    # (Eskiden basit sorgular sessizce Ollama'ya düşürülüyordu; LLM_PROVIDER=openai
    # ayarlayan kullanıcı bunu beklemiyor.) Karmaşıklığa göre otomatik seçim
    # yalnız SMART_EXECUTE_AUTO_PROVIDER=true iken yapılır.
    if [[ "${SMART_EXECUTE_AUTO_PROVIDER:-false}" != "true" ]]; then
        echo "${LLM_PROVIDER:-ollama}"
        return 0
    fi

    local complexity=$(_assess_query_complexity "$query")
    local selected_provider="${LLM_PROVIDER:-ollama}"

    if [[ -n "${GEMINI_API_KEY:-}" || -f "${SMART_EXECUTE_CONFIG_DIR:-/nonexistent}/gemini_api_key" ]]; then
        if [[ "$complexity" == "complex" || "$complexity" == "medium" ]]; then
            echo "gemini"
            return 0
        fi
    fi

    case "$complexity" in
        "simple")
            selected_provider="ollama"
            ;;
        "medium"|"complex")
            if [[ -n "${OPENAI_API_KEY:-}" || -f "${SMART_EXECUTE_CONFIG_DIR:-/nonexistent}/openai_api_key" ]]; then
                selected_provider="openai"
            else
                selected_provider="ollama"
            fi
            ;;
    esac

    echo "$selected_provider"
}

# Sağlayıcı çağrıları -----------------------------------------------------

# OpenAI uyumlu uçlar (Ollama /v1, LM Studio, llama.cpp, Azure, ECE_PC...).
# OPENAI_BASE_URL verilirse endpoint oradan türetilir; verilmezse api.openai.com.
_openai_url() {
    local base="${OPENAI_BASE_URL:-}"
    if [[ -z "$base" ]]; then
        echo "${LLM_PROVIDERS[openai]}"
        return 0
    fi
    base="${base%/}"
    case "$base" in
        */chat/completions) echo "$base" ;;
        */v1)              echo "$base/chat/completions" ;;
        *)                 echo "$base/v1/chat/completions" ;;
    esac
}

# Anthropic uyumlu uçlar için aynı mantık
_anthropic_url() {
    local base="${ANTHROPIC_BASE_URL:-}"
    base="${base%/}"
    if [[ -z "$base" ]]; then
        echo "${LLM_PROVIDERS[anthropic]}"
    elif [[ "$base" == */messages ]]; then
        echo "$base"
    elif [[ "$base" == */v1 ]]; then
        echo "$base/messages"
    else
        echo "$base/v1/messages"
    fi
}

_azure_openai_url() {
    local ep="${AZURE_OPENAI_ENDPOINT:-}"
    if [[ -z "$ep" && "${OPENAI_BASE_URL:-}" == *.openai.azure.com* ]]; then
        ep="$OPENAI_BASE_URL"
    fi
    [[ -z "$ep" ]] && return 1
    local ver="${AZURE_OPENAI_API_VERSION:-2024-10-21}"
    ep="${ep%/}"

    if [[ "$ep" == */chat/completions* ]]; then
        if [[ "$ep" == *api-version=* ]]; then
            echo "$ep"
        elif [[ "$ep" == *\?* ]]; then
            echo "${ep}&api-version=${ver}"
        else
            echo "${ep}?api-version=${ver}"
        fi
        return 0
    fi

    [[ -z "${AZURE_OPENAI_DEPLOYMENT:-}" ]] && return 1
    ep="${ep%/openai}"
    ep="${ep%/}"
    echo "${ep}/openai/deployments/${AZURE_OPENAI_DEPLOYMENT}/chat/completions?api-version=${ver}"
}

_call_llm_provider() {
    local provider="$1"
    local prompt="$2"
    local mode="$3"

    _refresh_model_map

    case "$provider" in
        "ollama")        _call_ollama "$prompt" "$mode" "localhost" ;;
        "ollama_remote")
            local remote
            remote=$(_ollama_remote_url) || {
                _audit_log "ERROR" "OLLAMA_REMOTE_NOT_CONFIGURED" "OLLAMA_REMOTE_URL/HOST tanımlı değil"
                return 1
            }
            _call_ollama "$prompt" "$mode" "$remote"
            ;;
        "openai")        _call_openai "$prompt" "$mode" ;;
        "azure")         _call_azure "$prompt" "$mode" ;;
        "anthropic")     _call_anthropic "$prompt" "$mode" ;;
        "gemini")        _call_gemini "$prompt" "$mode" ;;
        *)
            _audit_log "ERROR" "UNKNOWN_PROVIDER" "Provider: $provider"
            return 1
            ;;
    esac
}

# Ollama (/api/chat varsayılan — KV prefix cache için; OLLAMA_API_MODE=generate ile klasik mod).
# host=localhost -> LLM_URL, aksi halde verilen URL.
_call_ollama() {
    local user_prompt="$1"
    local mode="$2"
    local host="${3:-localhost}"
    local api_mode="${OLLAMA_API_MODE:-chat}"
    local base_url url model

    if [[ "$host" == "localhost" ]]; then
        base_url="${LLM_URL:-http://localhost:11434/api/chat}"
        model="${LLM_MODELS[ollama]}"
    else
        base_url="${host}"
        model="${OLLAMA_REMOTE_MODEL:-${LLM_MODELS[ollama]}}"
    fi

    base_url="${base_url%/}"
    base_url="${base_url%/api/generate}"
    base_url="${base_url%/api/chat}"
    if [[ "$api_mode" == "generate" ]]; then
        url="${base_url}/api/generate"
    else
        api_mode="chat"
        url="${base_url}/api/chat"
    fi

    local fmt_json
    if [[ "${OLLAMA_JSON_SCHEMA:-true}" == "true" && ( "$mode" == "command" || "$mode" == "explanation" || "$mode" == "chat" ) ]]; then
        fmt_json=$(LC_ALL=C jq -cn --arg mode "$mode" \
            '{type: "object", properties: {($mode): {type: "string"}}, required: [$mode], additionalProperties: false}') || return 1
    else
        fmt_json='"json"'
    fi

    local think_mode="${OLLAMA_THINK:-false}"
    local json_payload
    if [[ "$api_mode" == "chat" ]]; then
        local sys_prompt usr_prompt
        sys_prompt=$(_provider_system_prompt "$user_prompt" "$mode")
        usr_prompt=$(_provider_user_prompt "$user_prompt" "$mode")
        json_payload=$(LC_ALL=C jq -n \
            --arg model "$model" \
            --arg sys "$sys_prompt" \
            --arg usr "$usr_prompt" \
            --argjson fmt "$fmt_json" \
            --arg think_mode "$think_mode" \
            '{model: $model, messages: [{role: "system", content: $sys}, {role: "user", content: $usr}], stream: false, format: $fmt}
             + (if $think_mode == "false" then {think: false} elif $think_mode == "true" then {think: true} else {} end)') || return 1
    else
        local full_prompt
        full_prompt=$(_provider_prompt "$user_prompt" "$mode")
        json_payload=$(LC_ALL=C jq -n \
            --arg model "$model" \
            --arg prompt "$full_prompt" \
            --argjson fmt "$fmt_json" \
            --arg think_mode "$think_mode" \
            '{model: $model, prompt: $prompt, stream: false, format: $fmt}
             + (if $think_mode == "false" then {think: false} elif $think_mode == "true" then {think: true} else {} end)') || return 1
    fi

    local timeout_sec
    timeout_sec=$(_effective_llm_timeout)
    _curl_secure_post "$url" "$timeout_sec" "$json_payload"
}

# OpenAI Chat Completions (OPENAI_BASE_URL ile uyumlu uçlara yönlendirilebilir)
_call_openai() {
    local user_prompt="$1"
    local mode="$2"
    local key
    key=$(_resolve_api_key OPENAI_API_KEY openai_api_key) || {
        _audit_log "ERROR" "OPENAI_NO_API_KEY" "OPENAI_API_KEY veya openai_api_key dosyası yok"
        return 1
    }

    local full_prompt=$(_provider_prompt "$user_prompt" "$mode")
    local url=$(_openai_url)

    # Gerçek anahtarı loopback-dışı düz HTTP ucuna gönderme (opt-in hariç)
    if [[ "$key" != "dummy" && "${OPENAI_ALLOW_INSECURE_HTTP:-0}" != "1" ]]; then
        if ! _validate_http_url "$url" 1; then
            _audit_log "SECURITY" "OPENAI_INSECURE_HTTP_BLOCKED" "url=$url"
            return 1
        fi
    fi

    # response_format yalnız gerçek OpenAI ucunda varsayılan; uyumlu uçlarda
    # (Ollama /v1 gibi) OPENAI_JSON_MODE=true ile açıkça istenir.
    local json_mode="false"
    case "${OPENAI_JSON_MODE:-auto}" in
        true)  json_mode="true" ;;
        false) json_mode="false" ;;
        *)     [[ "$url" == *api.openai.com* ]] && json_mode="true" ;;
    esac

    local json_payload
    json_payload=$(jq -n \
        --arg model "${LLM_MODELS[openai]}" \
        --arg prompt "$full_prompt" \
        --argjson jsonmode "$json_mode" \
        '{model: $model, messages: [{role: "user", content: $prompt}], temperature: 0.1}
         + (if $jsonmode then {response_format: {type: "json_object"}} else {} end)') || return 1

    local timeout_sec
    timeout_sec=$(_effective_llm_timeout)
    _curl_secure_post "$url" "$timeout_sec" "$json_payload" "Authorization: Bearer ${key}"
}

# Azure OpenAI Chat Completions (api-key başlığı + deployment URL)
_call_azure() {
    local user_prompt="$1"
    local mode="$2"
    local key
    key=$(_resolve_api_key AZURE_OPENAI_API_KEY azure_api_key) || {
        _audit_log "ERROR" "AZURE_NO_API_KEY" "AZURE_OPENAI_API_KEY veya azure_api_key dosyası yok"
        return 1
    }

    if [[ -n "${AZURE_OPENAI_DEPLOYMENT:-}" ]] && ! _validate_url_segment "$AZURE_OPENAI_DEPLOYMENT"; then
        _audit_log "SECURITY" "AZURE_INVALID_DEPLOYMENT" "$AZURE_OPENAI_DEPLOYMENT"
        return 1
    fi
    if [[ -n "${AZURE_OPENAI_API_VERSION:-}" ]] && ! _validate_url_segment "$AZURE_OPENAI_API_VERSION"; then
        _audit_log "SECURITY" "AZURE_INVALID_API_VERSION" "$AZURE_OPENAI_API_VERSION"
        return 1
    fi

    local url
    url=$(_azure_openai_url) || {
        _audit_log "ERROR" "AZURE_NOT_CONFIGURED" "AZURE_OPENAI_ENDPOINT veya AZURE_OPENAI_DEPLOYMENT tanımlı değil"
        return 1
    }
    if ! _validate_http_url "$url" 1; then
        _audit_log "SECURITY" "AZURE_INSECURE_URL_BLOCKED" "$url"
        return 1
    fi

    local full_prompt=$(_provider_prompt "$user_prompt" "$mode")
    local json_mode="true"
    [[ "${OPENAI_JSON_MODE:-auto}" == "false" ]] && json_mode="false"

    local json_payload
    json_payload=$(jq -n \
        --arg prompt "$full_prompt" \
        --argjson jsonmode "$json_mode" \
        '{messages: [{role: "user", content: $prompt}], temperature: 0.1}
         + (if $jsonmode then {response_format: {type: "json_object"}} else {} end)') || return 1

    local timeout_sec
    timeout_sec=$(_effective_llm_timeout)
    _curl_secure_post "$url" "$timeout_sec" "$json_payload" "api-key: ${key}"
}


# Anthropic Messages API
_call_anthropic() {
    local user_prompt="$1"
    local mode="$2"
    local key
    key=$(_resolve_api_key ANTHROPIC_API_KEY anthropic_api_key) || {
        _audit_log "ERROR" "ANTHROPIC_NO_API_KEY" "ANTHROPIC_API_KEY veya anthropic_api_key dosyası yok"
        return 1
    }

    local full_prompt=$(_provider_prompt "$user_prompt" "$mode")
    local json_payload
    json_payload=$(jq -n \
        --arg model "${LLM_MODELS[anthropic]}" \
        --arg prompt "$full_prompt" \
        '{model: $model, max_tokens: 1024, temperature: 0.1,
          messages: [{role: "user", content: $prompt}]}') || return 1

    local timeout_sec
    timeout_sec=$(_effective_llm_timeout)
    _curl_secure_post "$(_anthropic_url)" "$timeout_sec" "$json_payload" \
        "x-api-key: ${key}" \
        "anthropic-version: 2023-06-01"
}

# Gemini (Google AI Studio / Google One Pro)
# Anahtar SORGU DİZESİNDE değil başlıkta gider: URL'ler proxy ve erişim loglarına düşer.
_call_gemini() {
    local user_prompt="$1"
    local mode="$2"
    local key
    key=$(_resolve_api_key GEMINI_API_KEY gemini_api_key) || {
        _audit_log "ERROR" "GEMINI_NO_API_KEY" "GEMINI_API_KEY veya gemini_api_key dosyası yok"
        return 1
    }

    if ! _validate_url_segment "${LLM_MODELS[gemini]}"; then
        _audit_log "SECURITY" "GEMINI_INVALID_MODEL" "${LLM_MODELS[gemini]}"
        return 1
    fi

    local full_prompt=$(_provider_prompt "$user_prompt" "$mode")
    local json_payload
    json_payload=$(jq -n \
        --arg prompt "$full_prompt" \
        '{contents: [{parts: [{text: $prompt}]}],
          generationConfig: {response_mime_type: "application/json", temperature: 0.1}}') || return 1

    local timeout_sec
    timeout_sec=$(_effective_llm_timeout)
    _curl_secure_post "${LLM_PROVIDERS[gemini]}/${LLM_MODELS[gemini]}:generateContent" "$timeout_sec" "$json_payload" \
        "x-goog-api-key: ${key}"
}

# --- Oturum bütçesi, biçim-hatası eşiği ve JSONL iz kaydı ---------------------

_now_ms() {
    if [[ -n "${EPOCHREALTIME:-}" ]]; then
        LC_ALL=C awk -v t="$EPOCHREALTIME" 'BEGIN { printf "%.0f\n", t * 1000 }'
    else
        echo "$(date +%s)000"
    fi
}

# smart_accept_line içinde _call_llm $(...) alt kabuğunda çalışır; oturum
# sayaçları bellekte kaybolmasın diye dosya tabanlı tutulur (zsh'de $$ ana
# kabuk PID'sini korur).
_session_state_file() {
    local dir="${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}"
    local sid="${SMART_EXECUTE_SESSION_ID:-${PPID:-$$}}"
    local _sid_re='^[A-Za-z0-9._-]+$'
    [[ "$sid" =~ $_sid_re ]] || sid="${PPID:-$$}"
    print -r -- "${dir}/.session_state_${sid}"
}

_session_state_read() {
    local f
    f=$(_session_state_file)
    if [[ -f "$f" ]]; then
        local calls cost wall fmt_err
        read -r calls cost wall fmt_err < "$f" 2>/dev/null || true
        echo "${calls:-0} ${cost:-0.000000} ${wall:-0} ${fmt_err:-0}"
    else
        echo "0 0.000000 0 0"
    fi
}

_session_state_write() {
    local calls="${1:-0}"
    local cost="${2:-0.000000}"
    local wall="${3:-0}"
    local fmt_err="${4:-0}"
    [[ "$calls" == <-> ]] || calls=0
    [[ "$wall" == <-> ]] || wall=0
    [[ "$fmt_err" == <-> ]] || fmt_err=0
    local f
    f=$(_session_state_file)
    local dir="${f:h}"
    [[ -d "$dir" ]] || mkdir -p -m 700 "$dir" 2>/dev/null
    local tmp_f
    tmp_f=$(umask 077; mktemp "$dir/.sstate.XXXXXX") || return 0
    print -r -- "$calls $cost $wall $fmt_err" > "$tmp_f"
    chmod 600 "$tmp_f" 2>/dev/null || true
    mv -f "$tmp_f" "$f"
}

_session_budget_reset() {
    local f
    f=$(_session_state_file)
    rm -f "$f"
}

_session_budget_status() {
    local calls cost wall fmt_err
    read -r calls cost wall fmt_err <<< "$(_session_state_read)"
    local wall_s
    wall_s=$(LC_ALL=C awk -v w="$wall" 'BEGIN { printf "%.2f", w / 1000 }')
    echo "Session Budget:"
    echo "  Calls:         ${calls} / ${MAX_CALLS_PER_SESSION:-30} (0=unlimited)"
    echo "  Wall Time:     ${wall_s}s / ${MAX_WALL_TIME_PER_SESSION:-90}s (0=unlimited)"
    echo "  Est. Cost:     \$${cost} / \$${MAX_COST_PER_SESSION:-0} (0=unlimited)"
    echo "  Format Errors: ${fmt_err} / ${MAX_FORMAT_ERRORS:-3} (consecutive)"
}

_extract_usage_tokens() {
    local provider="$1"
    local raw_response="$2"
    [[ -z "$raw_response" ]] && { echo "0 0"; return 0; }

    local counts=""
    case "$provider" in
        "ollama"|"ollama_remote")
            counts=$(print -r -- "$raw_response" | LC_ALL=C jq -r '[(.prompt_eval_count // 0), (.eval_count // 0)] | @tsv' 2>/dev/null)
            ;;
        "openai"|"azure")
            counts=$(print -r -- "$raw_response" | LC_ALL=C jq -r '[(.usage.prompt_tokens // 0), (.usage.completion_tokens // 0)] | @tsv' 2>/dev/null)
            ;;
        "anthropic")
            counts=$(print -r -- "$raw_response" | LC_ALL=C jq -r '[(.usage.input_tokens // 0), (.usage.output_tokens // 0)] | @tsv' 2>/dev/null)
            ;;
        "gemini")
            counts=$(print -r -- "$raw_response" | LC_ALL=C jq -r '[(.usageMetadata.promptTokenCount // 0), (.usageMetadata.candidatesTokenCount // 0)] | @tsv' 2>/dev/null)
            ;;
    esac

    if [[ -n "$counts" ]]; then
        local tin tout
        read -r tin tout <<< "$counts"
        [[ "$tin" == <-> ]] || tin=0
        [[ "$tout" == <-> ]] || tout=0
        echo "$tin $tout"
    else
        echo "0 0"
    fi
}

_estimate_call_cost() {
    local provider="$1"
    local model="$2"
    local in_tokens="${3:-0}"
    local out_tokens="${4:-0}"

    if [[ "$provider" == "ollama" || "$provider" == "ollama_remote" ]]; then
        echo "0.000000"
        return 0
    fi

    local in_rate="${LLM_INPUT_COST_PER_1M:-}"
    local out_rate="${LLM_OUTPUT_COST_PER_1M:-}"

    # Özel LAN/yerel OpenAI-uyumlu uçlar (api.openai.com dışı) varsayılan olarak ücretsiz sayılır
    if [[ "$provider" == "openai" && -z "$in_rate" && -z "$out_rate" && -n "${OPENAI_BASE_URL:-}" && "${OPENAI_BASE_URL}" != *api.openai.com* ]]; then
        echo "0.000000"
        return 0
    fi

    if [[ -z "$in_rate" || -z "$out_rate" ]]; then
        case "$provider" in
            "openai"|"azure")
                if [[ "$model" == *gpt-4o-mini* || "$model" == *mini* ]]; then
                    in_rate="0.15"; out_rate="0.60"
                else
                    in_rate="2.50"; out_rate="10.00"
                fi
                ;;
            "anthropic")
                if [[ "$model" == *haiku* ]]; then
                    in_rate="0.80"; out_rate="4.00"
                else
                    in_rate="3.00"; out_rate="15.00"
                fi
                ;;
            "gemini")
                if [[ "$model" == *flash* ]]; then
                    in_rate="0.15"; out_rate="0.60"
                else
                    in_rate="1.25"; out_rate="10.00"
                fi
                ;;
            *)
                in_rate="0"; out_rate="0"
                ;;
        esac
    fi

    LC_ALL=C awk -v tin="$in_tokens" -v tout="$out_tokens" -v ir="$in_rate" -v orate="$out_rate" \
        'BEGIN { printf "%.6f\n", (tin * ir + tout * orate) / 1000000.0 }'
}

_effective_llm_timeout() {
    local base="${LLM_TIMEOUT:-60}"
    local max_wall="${MAX_WALL_TIME_PER_SESSION:-90}"
    if (( max_wall > 0 )); then
        local calls cost wall fmt_err
        read -r calls cost wall fmt_err <<< "$(_session_state_read)"
        local rem_ms=$(( max_wall * 1000 - wall ))
        local rem_s=$(( (rem_ms + 999) / 1000 ))
        (( rem_s < 1 )) && rem_s=1
        (( rem_s < base )) && base=$rem_s
    fi
    echo "$base"
}

_record_session_usage() {
    local added_calls="${1:-0}"
    local added_cost="${2:-0}"
    local added_wall_ms="${3:-0}"
    local fmt_action="${4:-keep}"

    local calls cost wall fmt_err
    read -r calls cost wall fmt_err <<< "$(_session_state_read)"

    (( calls += added_calls ))
    (( wall += added_wall_ms ))
    cost=$(LC_ALL=C awk -v c="$cost" -v a="$added_cost" 'BEGIN { printf "%.6f", c + a }')

    case "$fmt_action" in
        "reset") fmt_err=0 ;;
        "inc")   (( fmt_err += 1 )) ;;
        *)       ;;
    esac

    _session_state_write "$calls" "$cost" "$wall" "$fmt_err"
}

_mask_secrets() {
    local text="$1"
    [[ -z "$text" ]] && return 0

    local -a secret_vals=()
    local pair key_var key_file key_val
    for pair in \
        "OPENAI_API_KEY:openai_api_key" \
        "AZURE_OPENAI_API_KEY:azure_api_key" \
        "ANTHROPIC_API_KEY:anthropic_api_key" \
        "GEMINI_API_KEY:gemini_api_key"; do
        key_var="${pair%%:*}"
        key_file="${pair#*:}"
        key_val="${(P)key_var:-}"
        key_val="${key_val%$'\n'}"
        key_val="${key_val%$'\r'}"
        (( ${#key_val} >= 8 )) && secret_vals+=("$key_val")

        if [[ -n "${SMART_EXECUTE_CONFIG_DIR:-}" && -f "$SMART_EXECUTE_CONFIG_DIR/$key_file" ]]; then
            key_val=$(<"$SMART_EXECUTE_CONFIG_DIR/$key_file")
            key_val="${key_val%$'\n'}"
            key_val="${key_val%$'\r'}"
            (( ${#key_val} >= 8 )) && secret_vals+=("$key_val")
        fi
    done

    if [[ -n "${SMART_EXECUTE_CONFIG_DIR:-}" && -f "$SMART_EXECUTE_CONFIG_DIR/api_key" ]]; then
        key_val=$(<"$SMART_EXECUTE_CONFIG_DIR/api_key")
        key_val="${key_val%$'\n'}"
        key_val="${key_val%$'\r'}"
        (( ${#key_val} >= 8 )) && secret_vals+=("$key_val")
    fi

    for key_val in "${secret_vals[@]}"; do
        text="${text//${(b)key_val}/[MASKED_KEY]}"
    done

    print -r -- "$text" | perl -pe '
        s/Bearer\s+[A-Za-z0-9._~+\/=-]+/Bearer [MASKED_TOKEN]/gi;
        s/Basic\s+[A-Za-z0-9+\/=]{8,}/Basic [MASKED_TOKEN]/gi;
        s/:\/\/[^:\/\s@]+:[^\/\s@]+@/:\/\/[MASKED]:[MASKED]@/g;
        s/((?:api-key|x-api-key|x-goog-api-key)):\s*[A-Za-z0-9._~+\/=-]+/$1: [MASKED_KEY]/gi;
        s/("?(?:api_key|apikey|access_token|secret)"?\s*[:=]\s*"?)[A-Za-z0-9._~+\/=-]{8,}/$1[MASKED_KEY]/gi;
        s/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----/[MASKED_PRIVATE_KEY]/g;
        s/sk-ant-[A-Za-z0-9_-]{12,}/[MASKED_KEY]/g;
        s/sk-[A-Za-z0-9_-]{12,}/[MASKED_KEY]/g;
        s/AIza[A-Za-z0-9_-]{20,}/[MASKED_KEY]/g;
        s/(?:ghp|gho|ghs|github_pat)_[A-Za-z0-9_]{16,}/[MASKED_TOKEN]/g;
        s/(?:AKIA|ASIA)[A-Z0-9]{16}/[MASKED_KEY]/g;
        s/xox[baprs]-[A-Za-z0-9-]+/[MASKED_TOKEN]/g;
    ' 2>/dev/null
}

_trace_log() {
    [[ "${SMART_EXECUTE_TRACE:-0}" == "1" || "${SMART_EXECUTE_TRACE:-0}" == "true" ]] || return 0

    local provider="${1:-}"
    local model="${2:-}"
    local mode="${3:-}"
    local attempt="${4:-0}"
    local status_str="${5:-}"
    local elapsed_ms="${6:-0}"
    local tokens_in="${7:-0}"
    local tokens_out="${8:-0}"
    local cost_usd="${9:-0}"
    local prompt="${10:-}"
    local raw_response="${11:-}"
    local parsed="${12:-}"

    local trace_file="${SMART_EXECUTE_TRACE_FILE:-${SMART_EXECUTE_CONFIG_DIR:-$HOME/.config/smart_execute}/trace.jsonl}"
    local trace_dir="${trace_file:h}"
    [[ -d "$trace_dir" ]] || mkdir -p "$trace_dir" 2>/dev/null
    [[ -f "$trace_file" ]] || ( umask 077; : > "$trace_file" )
    chmod 600 "$trace_file" 2>/dev/null || true

    local masked_prompt masked_raw masked_parsed
    masked_prompt=$(_mask_secrets "$prompt")
    masked_raw=$(_mask_secrets "${raw_response:0:4000}")
    masked_parsed=$(_mask_secrets "$parsed")

    local ts sid
    ts=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date '+%Y-%m-%d %H:%M:%S')
    sid="${SMART_EXECUTE_SESSION_ID:-${PPID:-$$}}"

    LC_ALL=C jq -cn \
        --arg ts "$ts" \
        --arg sid "$sid" \
        --arg provider "$provider" \
        --arg model "$model" \
        --arg mode "$mode" \
        --argjson attempt "${attempt:-0}" \
        --arg status "$status_str" \
        --argjson elapsed_ms "${elapsed_ms:-0}" \
        --argjson tokens_in "${tokens_in:-0}" \
        --argjson tokens_out "${tokens_out:-0}" \
        --arg cost_usd "${cost_usd:-0.000000}" \
        --arg prompt "$masked_prompt" \
        --arg raw_response "$masked_raw" \
        --arg parsed "$masked_parsed" \
        '{ts: $ts, session_id: $sid, provider: $provider, model: $model, mode: $mode, attempt: $attempt, status: $status, elapsed_ms: $elapsed_ms, tokens_in: $tokens_in, tokens_out: $tokens_out, cost_usd: ($cost_usd|tonumber), prompt: $prompt, raw_response: $raw_response, parsed: $parsed}' \
        >> "$trace_file" 2>/dev/null
}

_check_session_budget() {
    local calls cost wall fmt_err
    read -r calls cost wall fmt_err <<< "$(_session_state_read)"

    local max_calls="${MAX_CALLS_PER_SESSION:-30}"
    local max_wall="${MAX_WALL_TIME_PER_SESSION:-90}"
    local max_cost="${MAX_COST_PER_SESSION:-0}"
    local reason=""

    if (( max_calls > 0 && calls >= max_calls )); then
        reason="çağrı limiti (${calls}/${max_calls})"
    elif (( max_wall > 0 && wall >= max_wall * 1000 )); then
        local wall_s
        wall_s=$(LC_ALL=C awk -v w="$wall" 'BEGIN { printf "%.1f", w / 1000 }')
        reason="duvar süresi limiti (${wall_s}s/${max_wall}s)"
    elif LC_ALL=C awk -v c="$cost" -v lim="$max_cost" 'BEGIN { exit !(lim > 0 && c >= lim) }'; then
        reason="maliyet limiti (\$${cost}/\$${max_cost})"
    fi

    if [[ -n "$reason" ]]; then
        local c_red="" c_reset=""
        if [[ -z "${NO_COLOR:-}" ]]; then
            c_red=$'\e[31m'; c_reset=$'\e[0m'
        fi
        print -r -- "" >&2
        print -r -- "${c_red}⛔ [LimitsExceeded] Oturum bütçesi aşıldı: ${reason}. Sıfırlamak için: smart-execute budget-reset${c_reset}" >&2
        _audit_log "BUDGET" "LIMITS_EXCEEDED" "$reason"
        _trace_log "" "" "" 0 "limits_exceeded" 0 0 0 "$cost" "" "$reason" ""
        return 2
    fi
    return 0
}

# --- Fallback zinciri --------------------------------------------------------
_call_llm_with_fallback() {
    local prompt="$1"
    local mode="$2"
    local primary_provider=$(_select_best_provider "$prompt")

    _check_session_budget || return $?

    local calls cost wall fmt_err
    read -r calls cost wall fmt_err <<< "$(_session_state_read)"
    local max_fmt_errors="${MAX_FORMAT_ERRORS:-3}"
    local c_red="" c_reset=""
    if [[ -z "${NO_COLOR:-}" ]]; then
        c_red=$'\e[31m'; c_reset=$'\e[0m'
    fi
    if (( max_fmt_errors > 0 && fmt_err >= max_fmt_errors )); then
        print -r -- "" >&2
        print -r -- "${c_red}❌ Ardışık biçim hatası eşiği aşıldı (${fmt_err}/${max_fmt_errors}). Komutu elle yazmanız önerilir (örn: /komut) veya 'smart-execute budget-reset' ile sıfırlayın.${c_reset}" >&2
        _audit_log "LLM" "FORMAT_ERROR_LIMIT" "Consecutive: $fmt_err/$max_fmt_errors"
        return 3
    fi

    if [[ -t 2 ]]; then
        if [[ -n "${NO_COLOR:-}" ]]; then
            print -n $'\n🧠 LLM düşünüyor...' >&2
        else
            print -n $'\n\e[2m🧠 LLM düşünüyor...\e[0m' >&2
        fi
    fi

    # Sırasıyla dene (tekilleştirilmiş): Primary -> yerel Ollama -> (yalnız yapılandırılmışsa) uzak Ollama
    local -a providers_to_try=("$primary_provider")
    [[ "$primary_provider" != "ollama" ]] && providers_to_try+=("ollama")
    if _ollama_remote_url >/dev/null 2>&1 && [[ "$primary_provider" != "ollama_remote" ]]; then
        providers_to_try+=("ollama_remote")
    fi

    local -i max_retries="${MAX_FORMAT_RETRIES:-2}"
    (( max_retries < 1 )) && max_retries=1
    local saw_format_error="false"

    local provider attempt attempt_prompt raw_response response parse_rc
    local t0 t1 elapsed_ms tokens_in tokens_out call_cost model_name cost_model resp_model
    for provider in "${providers_to_try[@]}"; do
        [[ -z "$provider" ]] && continue
        _refresh_model_map
        model_name="${LLM_MODELS[$provider]:-${LLM_MODEL:-unknown}}"

        for (( attempt = 1; attempt <= max_retries; attempt++ )); do
            if ! _check_session_budget; then
                [[ -t 2 ]] && printf '\r\e[K' >&2
                return 2
            fi

            attempt_prompt="$prompt"
            if (( attempt > 1 )); then
                attempt_prompt="${prompt}"$'\n'"[FORMAT HATASI: Yanıtın geçerli JSON değildi. SADECE tek satır {\"${mode}\":\"...\"} JSON nesnesi döndür.]"
            fi

            _audit_log "LLM" "TRYING_PROVIDER" "Provider: $provider | attempt: $attempt/$max_retries"
            t0=$(_now_ms)
            raw_response=$(_call_llm_provider "$provider" "$attempt_prompt" "$mode")
            t1=$(_now_ms)
            elapsed_ms=$(( t1 - t0 ))
            (( elapsed_ms < 0 )) && elapsed_ms=0

            cost_model="$model_name"
            if [[ "$provider" == "azure" || "$provider" == "openai" ]]; then
                resp_model=$(print -r -- "$raw_response" | LC_ALL=C jq -r '.model // empty' 2>/dev/null)
                if [[ -n "$resp_model" && "$resp_model" != "null" ]]; then
                    cost_model="$resp_model"
                elif [[ "$provider" == "azure" && -n "${AZURE_OPENAI_MODEL:-}" ]]; then
                    cost_model="$AZURE_OPENAI_MODEL"
                fi
            fi

            read -r tokens_in tokens_out <<< "$(_extract_usage_tokens "$provider" "$raw_response")"
            call_cost=$(_estimate_call_cost "$provider" "$cost_model" "$tokens_in" "$tokens_out")

            if [[ -z "$raw_response" ]]; then
                _record_session_usage 1 "$call_cost" "$elapsed_ms" "keep"
                _trace_log "$provider" "$cost_model" "$mode" "$attempt" "provider_error" "$elapsed_ms" "$tokens_in" "$tokens_out" "$call_cost" "$attempt_prompt" "" ""
                _audit_log "LLM" "PROVIDER_FAILED" "Provider: $provider | empty response"
                break
            fi

            response=$(_parse_provider_response "$provider" "$raw_response" "$mode")
            parse_rc=$?

            if [[ $parse_rc -eq 0 && -n "$response" && "$response" != "null" ]]; then
                _record_session_usage 1 "$call_cost" "$elapsed_ms" "reset"
                _trace_log "$provider" "$cost_model" "$mode" "$attempt" "ok" "$elapsed_ms" "$tokens_in" "$tokens_out" "$call_cost" "$attempt_prompt" "$raw_response" "$response"
                [[ -t 2 ]] && printf '\r\e[K' >&2
                print -r -- "$response"
                return 0
            elif [[ $parse_rc -eq 2 ]]; then
                saw_format_error="true"
                _record_session_usage 1 "$call_cost" "$elapsed_ms" "inc"
                read -r calls cost wall fmt_err <<< "$(_session_state_read)"
                _trace_log "$provider" "$cost_model" "$mode" "$attempt" "format_error" "$elapsed_ms" "$tokens_in" "$tokens_out" "$call_cost" "$attempt_prompt" "$raw_response" ""
                _audit_log "LLM" "FORMAT_ERROR" "Provider: $provider | attempt: $attempt/$max_retries | consecutive: $fmt_err"
                if (( max_fmt_errors > 0 && fmt_err >= max_fmt_errors )); then
                    [[ -t 2 ]] && printf '\r\e[K' >&2
                    print -r -- "" >&2
                    print -r -- "${c_red}❌ Ardışık biçim hatası eşiği aşıldı (${fmt_err}/${max_fmt_errors}). Komutu elle yazmanız önerilir (örn: /komut) veya 'smart-execute budget-reset' ile sıfırlayın.${c_reset}" >&2
                    return 3
                fi
            else
                _record_session_usage 1 "$call_cost" "$elapsed_ms" "keep"
                _trace_log "$provider" "$cost_model" "$mode" "$attempt" "provider_error" "$elapsed_ms" "$tokens_in" "$tokens_out" "$call_cost" "$attempt_prompt" "$raw_response" ""
                _audit_log "LLM" "PROVIDER_FAILED" "Provider: $provider | raw: $(print -r -- "$raw_response" | head -c 200)"
                break
            fi
        done
    done

    [[ -t 2 ]] && printf '\r\e[K' >&2
    if [[ "$saw_format_error" == "true" ]]; then
        print -r -- "" >&2
        print -r -- "${c_red}❌ Hata: LLM geçerli JSON üretemedi (${max_retries} deneme). Komutu elle yazmanız önerilir (örn: /komut).${c_reset}" >&2
        return 3
    fi
    return 1
}

# --- Yanıt ayrıştırma --------------------------------------------------------
# Çıkış kodları: 0=başarılı, 1=sağlayıcı/API hata zarfı veya boş, 2=biçim hatası
_parse_provider_response() {
    local provider="$1"
    local raw_response="$2"
    local mode="$3"
    local parsed_text=""

    [[ -z "$raw_response" ]] && return 1

    # Sağlayıcı API hata zarfı (örn. {"error": {...}}) asla komut olarak dönmemeli
    if print -r -- "$raw_response" | jq -e 'type == "object" and has("error")' >/dev/null 2>&1; then
        return 1
    fi

    case "$provider" in
        "gemini")
            parsed_text=$(print -r -- "$raw_response" | jq -r '.candidates[0].content.parts[0].text // ""' 2>/dev/null)
            ;;
        "ollama"|"ollama_remote")
            parsed_text=$(print -r -- "$raw_response" | jq -r '.message.content // .response // empty' 2>/dev/null)
            if [[ -z "$parsed_text" || "$parsed_text" == "null" ]]; then
                parsed_text=$(print -r -- "$raw_response" | jq -r '.message.thinking // .thinking // empty' 2>/dev/null)
            fi
            ;;
        "openai"|"azure")
            parsed_text=$(print -r -- "$raw_response" | jq -r '.choices[0].message.content // ""' 2>/dev/null)
            ;;
        "anthropic")
            parsed_text=$(print -r -- "$raw_response" | jq -r '.content[0].text // ""' 2>/dev/null)
            ;;
        *)
            parsed_text="$raw_response"
            ;;
    esac

    if [[ -z "$parsed_text" || "$parsed_text" == "null" ]]; then
        parsed_text="$raw_response"
    fi

    local extracted
    extracted=$(_extract_json_field "$parsed_text" "$mode")
    if [[ -n "$extracted" && "$extracted" != "null" ]]; then
        print -r -- "$extracted"
        return 0
    fi
    return 2
}

_refresh_model_map
