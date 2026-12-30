#!/bin/zsh
# Smart Execute - Opsiyonel msajan (mini-swe-ajan) Köprü Modülü
# İki proje tamamen bağımsızdır: msajan kurulu olmasa da AiTerm sıfır hatayla çalışır.

# Yapılandırma (öncelik: env > security.conf > varsayılan)
MSAJAN_BIN="${MSAJAN_BIN:-}"
MSAJAN_DEFAULT_FLAGS="${MSAJAN_DEFAULT_FLAGS:---izle}"

# Çalıştırılabilir msajan ikilisini bulur.
# MSAJAN_BIN açıkça tanımlıysa yalnız onu doğrular (geçersizse sessizce başka bir şeye düşmez).
_msajan_is_safe_bin() {
    local p="$1"
    [[ -x "$p" && -f "$p" && -O "$p" ]] || return 1
    local perms
    perms=$(stat -f '%Lp' "$p" 2>/dev/null || stat -c '%a' "$p" 2>/dev/null || echo "")
    [[ "$perms" == <-> ]] || return 0
    # Grup/dünya yazılabilir ikilileri reddet (g+w / o+w)
    (( (8#$perms & 8#022) == 0 )) || return 1
    return 0
}

_msajan_resolve_bin() {
    if [[ -n "${MSAJAN_BIN:-}" ]]; then
        if _msajan_is_safe_bin "$MSAJAN_BIN"; then
            print -r -- "$MSAJAN_BIN"
            return 0
        fi
        return 1
    fi

    local found
    found=$(command -v msajan 2>/dev/null)
    if [[ -n "$found" ]] && _msajan_is_safe_bin "$found"; then
        print -r -- "$found"
        return 0
    fi

    local default_bin="$HOME/Git/mini-swe-ajan/bin/msajan"
    if _msajan_is_safe_bin "$default_bin"; then
        print -r -- "$default_bin"
        return 0
    fi

    return 1
}

# Aktif bir msajan oturumu içindeysek (ve zorlama bayrağı yoksa) 0 döner.
_msajan_is_nested() {
    [[ -n "${MSAJAN_SESSION:-}" && "${MSAJAN_ALLOW_NESTED:-0}" != "1" ]]
}

_msajan_print_missing_hint() {
    print -r -- "❌ msajan bulunamadı. PATH'e ekleyin veya MSAJAN_BIN=\"/yol/bin/msajan\" ayarlayın." >&2
}

_msajan_default_flags() {
    local raw="${MSAJAN_DEFAULT_FLAGS:-}"
    [[ -z "$raw" ]] && return 0
    local tok
    for tok in ${=raw}; do
        case "$tok" in
            --izle|--smoke) print -r -- "$tok" ;;
            *) ;; # bilinmeyen bayraklar sessizce elenir
        esac
    done
}

# ZLE BUFFER için güvenli (tek satırlık, ${(q)} kaçışlı) `msajan run ... -- <task>` komutu üretir.
_msajan_build_run_cmd() {
    local task="$1"
    shift || true

    local bin
    bin=$(_msajan_resolve_bin) || return 1

    local -a cmd=("$bin" "run")
    local df
    while IFS= read -r df; do
        [[ -n "$df" ]] && cmd+=("$df")
    done < <(_msajan_default_flags)
    if [[ $# -gt 0 ]]; then
        cmd+=("$@")
    fi
    cmd+=("--" "$task")

    local -a quoted=()
    local arg
    for arg in "${cmd[@]}"; do
        quoted+=("${(q)arg}")
    done
    print -r -- "${(j: :)quoted}"
}

_msajan_usage() {
    cat <<'EOF'
Kullanım: aiterm agent <alt-komut | [seçenekler] "<görev>">

Alt komutlar (doğrudan msajan'a iletilir):
  status [--json]             Salt-okur durum panosu
  onay [arg...]               Onay kuyruğu ve karar ekranı
  check                       Denetim kapısını (G1-G8) koş
  sessions [arg...]           Oturum geçmişi ve arama

Görev çalıştırma (bulunulan $PWD dizininde koşar):
  aiterm agent "<görev>"
  aiterm agent run [seçenekler] "<görev>"

Köprü seçenekleri:
  --no-izle                   MSAJAN_DEFAULT_FLAGS içindeki --izle bayrağını ekleme
  --allow-nested              MSAJAN_SESSION tanımlı olsa da çalıştır

msajan run seçenekleri (passthrough):
  --izle, --smoke
  --uc <ad>, --endpoint <ad>, --sure <sn>, --profile <ad>,
  --output <yol>, --home <yol>, --break-endpoint <ad>

Ortam değişkenleri:
  MSAJAN_BIN                  msajan yürütülebilir yolu (opsiyonel)
  MSAJAN_DEFAULT_FLAGS        Varsayılan run bayrakları (varsayılan: --izle)
EOF
}

_msajan_exec_agent() {
    if [[ $# -eq 0 ]]; then
        _msajan_usage >&2
        return 1
    fi

    case "$1" in
        help|-h|--help)
            _msajan_usage
            return 0
            ;;
    esac

    local bin
    if ! bin=$(_msajan_resolve_bin); then
        _msajan_print_missing_hint
        return 127
    fi

    # Salt-okur / yönetim alt komutları: doğrudan ilet, nested engel uygulanmaz
    case "$1" in
        status|onay|check|sessions)
            "$bin" "$@"
            return $?
            ;;
        run)
            shift
            ;;
    esac

    local no_izle=false
    local allow_nested=false
    local has_izle_flag=false
    local -a pass_flags=()
    local -a task_parts=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --no-izle)
                no_izle=true
                shift
                ;;
            --allow-nested)
                allow_nested=true
                shift
                ;;
            --izle)
                has_izle_flag=true
                pass_flags+=("$1")
                shift
                ;;
            --smoke)
                pass_flags+=("$1")
                shift
                ;;
            --uc|--endpoint|--sure|--profile|--output|--home|--break-endpoint)
                if [[ $# -lt 2 ]]; then
                    print -r -- "Hata: $1 bir değer gerektirir." >&2
                    return 1
                fi
                pass_flags+=("$1" "$2")
                shift 2
                ;;
            --)
                shift
                task_parts+=("$@")
                break
                ;;
            *)
                task_parts+=("$1")
                shift
                ;;
        esac
    done

    if [[ "$allow_nested" != "true" ]] && _msajan_is_nested; then
        print -r -- "msajan zaten aktif bir oturum içinde (MSAJAN_SESSION=$MSAJAN_SESSION). Zorlamak için --allow-nested veya MSAJAN_ALLOW_NESTED=1 kullanın." >&2
        return 2
    fi

    local task="${(j: :)task_parts}"
    if [[ -z "$task" ]]; then
        print -r -- "Hata: Çalıştırılacak görev belirtilmedi." >&2
        return 1
    fi

    local -a default_flags=()
    if [[ "$no_izle" != "true" ]]; then
        local df
        while IFS= read -r df; do
            [[ -z "$df" ]] && continue
            if [[ "$df" == "--izle" && "$has_izle_flag" == "true" ]]; then
                continue
            fi
            default_flags+=("$df")
        done < <(_msajan_default_flags)
    fi

    "$bin" run "${default_flags[@]}" "${pass_flags[@]}" -- "$task"
}
