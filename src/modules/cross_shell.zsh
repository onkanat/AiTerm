#!/bin/zsh
# Smart Execute Cross-Shell Support
# Bu dosya farklı shell'ler için ince bir uyumluluk katmanıdır.
#
# ÖNEMLİ: Bu modül kendi güvenlik/LLM mantığını TAŞIMAZ. Kara liste, beyaz liste,
# risk skoru ve LLM çağrısı tek yerde (core + security + providers) yaşar; burada
# yalnızca zsh/basit-shell yüzeyi bunlara delege edilir. Önceden burada sabit
# cevaplar döndüren bir "LLM" taslağı vardı ("list files" -> ls -la) ve gerçek
# araca bağlı değildi.

# Shell tipini tespit et
detect_shell() {
    if [[ -n "$ZSH_VERSION" ]]; then
        echo "zsh"
    elif [[ -n "$BASH_VERSION" ]]; then
        echo "bash"
    elif [[ -n "$FISH_VERSION" ]]; then
        echo "fish"
    else
        echo "unknown"
    fi
}

# AI Agent tespiti: tek uygulama core'daki _smart_is_ai_agent'tır.
_is_ai_agent() {
    if [[ "$(whence -w _smart_is_ai_agent 2>/dev/null)" == *function* ]]; then
        _smart_is_ai_agent
        return $?
    fi
    [[ -n "${VSCODE_SHELL_INTEGRATION:-}${GEMINI_CLI:-}${ANTIGRAVITY:-}${ANTIGARVTY:-}${AI_TERMINAL:-}${INSIDE_EMACS:-}" ]] && return 0
    [[ "${TERM_PROGRAM:-}" == (vscode|cursor|windsurf) ]] && return 0
    [[ "${TERM:-}" == "dumb" ]] && return 0
    return 1
}

# Universal giriş noktası: core fonksiyonlarına delege eder.
smart_execute_logic() {
    local original_command="$1"
    local shell_type=$(detect_shell)

    [[ -z "$original_command" ]] && return 0

    # /komut -> doğrudan çalıştır
    if [[ "$original_command" == /* ]]; then
        echo "${original_command#/}"
        return 0
    fi

    # Güvenlik katmanı yoksa hiçbir şeyi "güvenli" varsayma
    if [[ "$(whence -w _is_blacklisted 2>/dev/null)" != *function* ]]; then
        echo "⚠️  Güvenlik modülü yüklenmedi; istek işlenmedi." >&2
        return 1
    fi

    local mode="command"
    local user_command="$original_command"

    if [[ "$original_command" == @@* ]]; then
        mode="chat"
        user_command="${original_command#@@}"
    elif [[ "$original_command" == @\?* ]]; then
        mode="explanation"
        user_command="${original_command#@?}"
    elif [[ "$original_command" == @* ]]; then
        mode="command"
        user_command="${original_command#@}"
    fi

    # Beyaz liste: LLM'e hiç gitmeden geç
    if [[ "$mode" == "command" ]] && _is_whitelisted "$original_command"; then
        echo "$original_command"
        return 0
    fi

    # Kara liste: istek daha LLM'e gitmeden engellenir
    if [[ "$mode" == "command" ]] && _is_blacklisted "$user_command"; then
        echo "🚫 Komut kara listeye takıldı: $user_command" >&2
        return 1
    fi

    if [[ "$(whence -w _call_llm 2>/dev/null)" != *function* ]]; then
        echo "⚠️  LLM katmanı yüklenmedi." >&2
        return 1
    fi

    local llm_response
    llm_response=$(_call_llm "$user_command" "$mode")
    [[ $? -ne 0 || -z "$llm_response" ]] && return 1

    case "$mode" in
        "chat"|"explanation")
            echo "$llm_response" >&2
            return 0
            ;;
    esac

    [[ "$llm_response" == "DANGER" ]] && {
        echo "🚫 İstek LLM tarafından tehlikeli bulundu." >&2
        return 1
    }

    # LLM'in önerdiği komut da kara listeden geçer
    if _is_blacklisted "$llm_response"; then
        echo "🚫 LLM'in önerdiği komut kara listeye takıldı: $llm_response" >&2
        return 1
    fi

    if confirm_command_execution "$llm_response" "$shell_type"; then
        echo "$llm_response"
        return 0
    fi
    return 1
}

# Shell'e uygun onay
confirm_command_execution() {
    local command="$1"
    local shell_type="$2"
    local reply=""

    if [[ ! -t 0 ]]; then
        # TTY yoksa onay alınamaz: komutu yaz ama çalıştırma kararını çağırana bırak
        echo "ℹ️  TTY yok; komut onaylanmadı: $command" >&2
        return 1
    fi

    case "$shell_type" in
        "bash")
            read -n 1 -r -p "Komutu çalıştır? $command [y/N]: " reply
            echo >&2
            ;;
        *)
            print -n "Komutu çalıştır? $command [y/N]: " >&2
            read -k1 reply
            echo >&2
            ;;
    esac
    [[ "$reply" =~ ^[Yy]$ ]]
}

# Bash: bu dosya zsh tarafından source edildiği için bash yüzeyi ayrı kurulur.
# Dürüst davran: bağlama gerçekten bash'te yapılabilir, aksi halde kurulum yok.
setup_bash_support() {
    if [[ -z "$BASH_VERSION" ]]; then
        echo "ℹ️  Bash key-binding kurulumu yalnız bash oturumunda yapılabilir (şu an: $(detect_shell))."
        return 0
    fi

    smart_accept_line_bash() {
        local original_command="$READLINE_LINE"
        local result
        result=$(smart_execute_logic "$original_command")
        if [[ -n "$result" ]]; then
            READLINE_LINE="$result"
            READLINE_POINT=${#READLINE_LINE}
        fi
    }

    bind -x '"\C-m": smart_accept_line_bash' 2>/dev/null && \
        echo "✓ Bash desteği etkinleştirildi" || \
        echo "⚠️  Bash bağlaması kurulamadı"
}

# Fish: fish fonksiyonu ayrı bir süreçte çalışır; zsh fonksiyonlarını çağıramaz.
# Bu yüzden fish tarafında aiterm CLI'ı üzerinden köprü kurulur.
setup_fish_support() {
    if [[ -z "$FISH_VERSION" ]]; then
        echo "ℹ️  Fish kurulumu yalnız fish oturumunda yapılabilir (şu an: $(detect_shell))."
        return 0
    fi

    local fish_config="$HOME/.config/fish/functions/smart_execute.fish"
    mkdir -p "$(dirname "$fish_config")"

    cat > "$fish_config" << 'EOF'
function smart_execute_fish
    set -l original_command (commandline)
    if string match -qr '^@(!|\?|@)?' -- "$original_command"
        set -l body (string replace -r '^@(!|\?|@)?\s*' '' -- "$original_command")
        if string match -q '@!*' -- "$original_command"
            commandline -r "aiterm agent -- "(string escape -- "$body")
            commandline -f execute
        else if string match -q '@?*' -- "$original_command"
            aiterm explain "$body"
            commandline -r ""
        else if test -n "$body"
            set -l result (aiterm ask "$body" 2>/dev/null)
            if test $status -eq 0 -a -n "$result"
                commandline -r "$result"
            end
        end
    else
        commandline -f execute
    end
end

if not functions -q _smart_execute_orig_fish_bindings
    if functions -q fish_user_key_bindings
        functions -c fish_user_key_bindings _smart_execute_orig_fish_bindings
    end
end
function fish_user_key_bindings
    if functions -q _smart_execute_orig_fish_bindings
        _smart_execute_orig_fish_bindings
    end
    bind \r smart_execute_fish
end
EOF

    echo "✓ Fish köprüsü yazıldı: $fish_config (aiterm CLI üzerinden)"
}

# Ana kurulum fonksiyonu
setup_cross_shell_support() {
    _is_ai_agent && return 0

    local current_shell=$(detect_shell)

    case "$current_shell" in
        "bash") setup_bash_support ;;
        "fish") setup_fish_support ;;
        "zsh")
            # TTY'siz kabuklarda (ajan/CI) yükleme çıktısı üretme
            [[ -o interactive ]] && echo "✓ Zsh desteği varsayılan olarak mevcuttur"
            ;;
        *)
            [[ -o interactive ]] && echo "⚠️  Bilinmeyen shell tipi: $current_shell"
            ;;
    esac
}

# Agent Auto-Wrap: yüksek çıktılı komutları aiterm run'dan geçir.
# NOT: `git` bilinçli olarak listede DEĞİL — git komutları çoğunlukla çıktı
# ayrıştırması için kullanılır ve alias'lanınca commit mesajı tırnakları bozulur.
setup_agent_auto_wrap() {
    [[ "$AITERM_AUTO_WRAP" == "true" ]] || return 0

    local -a wrap_tools=(
        ${=AITERM_AUTO_WRAP_COMMANDS:-npm cargo pip pip3 make cmake gradle mvn pytest go bundle yarn}
    )

    local tool _tool_re='^[A-Za-z0-9._-]+$'
    for tool in "${wrap_tools[@]}"; do
        [[ "$tool" == "git" ]] && continue      # güvenlik: git asla sarmalanmaz
        [[ "$tool" =~ $_tool_re ]] || continue
        alias "$tool=aiterm run -- $tool"
    done

    if [[ "$(whence -w _smart_log 2>/dev/null)" == *function* ]]; then
        _smart_log "SYSTEM" "AiTerm Auto-Wrap enabled: ${wrap_tools[*]}"
    fi
}

setup_agent_auto_wrap
