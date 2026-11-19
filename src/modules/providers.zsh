#!/bin/zsh
# Smart Execute Multi-LLM Provider Module
# Bu dosya çoklu LLM sağlayıcı desteğini içerir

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
        "anthropic" "${ANTHROPIC_MODEL:-claude-3-5-haiku-latest}"
        "gemini"    "${GEMINI_MODEL:-gemini-3.1-pro-preview}"
    )
}

# --- Yardımcılar -------------------------------------------------------------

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

# LLM metninden hedef alanı (command/explanation/chat) çıkarır.
# Reasoning modellerin "thinking" bloğuna gömülü veya token limitinde kesilmiş
# JSON'u da yakalar. TEK uygulama: core ve provider katmanı bunu çağırır.
_extract_json_field() {
    local raw="$1"
    local mode="$2"
    [[ -z "$raw" || -z "$mode" ]] && return 0

    local extracted
    extracted=$(print -r -- "$raw" | perl -0777 -ne '
        if (/\\?"('"$mode"')\\?"\s*:\s*\\?"(.*?)(?<!\\)\\?"/s) { print $2; }
        elsif (/\\?"('"$mode"')\\?"\s*:\s*\\?"(.*)/s) { print $2; }
    ' 2>/dev/null)

    if [[ -n "$extracted" ]]; then
        print -r -- "$extracted" | perl -pe 's/\\n/\n/g; s/\\"/"/g; s/\\\\/\\/g' 2>/dev/null
        return 0
    fi

    # Regex bulamadıysa: geçerli JSON ise jq ile, değilse hiçbir şey döndürme.
    if print -r -- "$raw" | jq -e . >/dev/null 2>&1; then
        local content
        content=$(print -r -- "$raw" | jq -r --arg m "$mode" '.[$m] // .command // .explanation // .chat // .response // empty' 2>/dev/null)
        [[ -n "$content" && "$content" != "null" ]] && echo "$content"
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
        "anthropic")     _call_anthropic "$prompt" "$mode" ;;
        "gemini")        _call_gemini "$prompt" "$mode" ;;
        *)
            _audit_log "ERROR" "UNKNOWN_PROVIDER" "Provider: $provider"
            return 1
            ;;
    esac
}

# Ollama (/api/generate). host=localhost -> LLM_URL, aksi halde verilen URL.
_call_ollama() {
    local user_prompt="$1"
    local mode="$2"
    local host="${3:-localhost}"
    local url model

    if [[ "$host" == "localhost" ]]; then
        url="${LLM_URL:-http://localhost:11434/api/generate}"
        model="${LLM_MODELS[ollama]}"
    else
        url="${host%/}"
        [[ "$url" != */api/generate ]] && url="${url}/api/generate"
        model="${OLLAMA_REMOTE_MODEL:-${LLM_MODELS[ollama]}}"
    fi

    local full_prompt=$(_provider_prompt "$user_prompt" "$mode")
    local json_payload
    json_payload=$(jq -n \
        --arg model "$model" \
        --arg prompt "$full_prompt" \
        '{model: $model, prompt: $prompt, stream: false, format: "json"}') || return 1

    curl ${=SMART_EXECUTE_CURL_OPTS} -s --max-time "$LLM_TIMEOUT" -X POST "$url" \
        -H "Content-Type: application/json" \
        -d "$json_payload"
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

    curl ${=SMART_EXECUTE_CURL_OPTS} -s --max-time "$LLM_TIMEOUT" -X POST "$url" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer ${key}" \
        -d "$json_payload"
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

    curl ${=SMART_EXECUTE_CURL_OPTS} -s --max-time "$LLM_TIMEOUT" -X POST "$(_anthropic_url)" \
        -H "Content-Type: application/json" \
        -H "x-api-key: ${key}" \
        -H "anthropic-version: 2023-06-01" \
        -d "$json_payload"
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

    local full_prompt=$(_provider_prompt "$user_prompt" "$mode")
    local json_payload
    json_payload=$(jq -n \
        --arg prompt "$full_prompt" \
        '{contents: [{parts: [{text: $prompt}]}],
          generationConfig: {response_mime_type: "application/json", temperature: 0.1}}') || return 1

    curl ${=SMART_EXECUTE_CURL_OPTS} -s --max-time "$LLM_TIMEOUT" -X POST \
        "${LLM_PROVIDERS[gemini]}/${LLM_MODELS[gemini]}:generateContent" \
        -H "Content-Type: application/json" \
        -H "x-goog-api-key: ${key}" \
        -d "$json_payload"
}

# --- Fallback zinciri --------------------------------------------------------
_call_llm_with_fallback() {
    local prompt="$1"
    local mode="$2"
    local primary_provider=$(_select_best_provider "$prompt")

    print -n $'\n\e[2m🧠 LLM düşünüyor...\e[0m' >&2

    # Sırasıyla dene: Primary -> yerel Ollama -> (yalnız yapılandırılmışsa) uzak Ollama
    local -a providers_to_try=("$primary_provider" "ollama")
    _ollama_remote_url >/dev/null 2>&1 && providers_to_try+=("ollama_remote")

    local provider raw_response response
    for provider in "${providers_to_try[@]}"; do
        [[ -z "$provider" ]] && continue

        _audit_log "LLM" "TRYING_PROVIDER" "Provider: $provider"
        raw_response=$(_call_llm_provider "$provider" "$prompt" "$mode")

        if [[ -n "$raw_response" ]]; then
            response=$(_parse_provider_response "$provider" "$raw_response" "$mode")
            if [[ -n "$response" && "$response" != "null" ]]; then
                printf '\r\e[K' >&2
                echo "$response"
                return 0
            fi
        fi
        _audit_log "LLM" "PROVIDER_FAILED" "Provider: $provider | raw: $(print -r -- "$raw_response" | head -c 200)"
    done

    printf '\r\e[K' >&2
    return 1
}

# --- Yanıt ayrıştırma --------------------------------------------------------
_parse_provider_response() {
    local provider="$1"
    local raw_response="$2"
    local mode="$3"
    local parsed_text=""

    case "$provider" in
        "gemini")
            parsed_text=$(print -r -- "$raw_response" | jq -r '.candidates[0].content.parts[0].text // ""' 2>/dev/null)
            ;;
        "ollama"|"ollama_remote")
            parsed_text=$(print -r -- "$raw_response" | jq -r '.response // empty' 2>/dev/null)
            if [[ -z "$parsed_text" || "$parsed_text" == "null" ]]; then
                parsed_text=$(print -r -- "$raw_response" | jq -r '.thinking // empty' 2>/dev/null)
            fi
            ;;
        "openai")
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
    if [[ -n "$extracted" ]]; then
        echo "$extracted"
    else
        echo "$parsed_text"
    fi
}

_refresh_model_map
