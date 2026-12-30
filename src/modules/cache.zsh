#!/bin/zsh
# Smart Execute Cache Module
# Bu dosya cache işlevlerini içerir

# Cache yapılandırması
CACHE_DIR="$SMART_EXECUTE_CONFIG_DIR/cache"
CACHE_TTL=${CACHE_TTL:-3600}  # 1 saat varsayılan
CACHE_MAX_ENTRIES=${CACHE_MAX_ENTRIES:-500}

# Cache dizinini oluştur
_init_cache() {
    [[ "$ENABLE_CACHE" != "true" ]] && return 0
    mkdir -p -m 700 "$CACHE_DIR"
    # Yanıtlar komut metni ve dizin yolu içerir: dizin 700, dosyalar 600.
    chmod 700 "$CACHE_DIR" 2>/dev/null
}

# Hash hesaplama (pipeline maskelemeden command -v zinciri ve güvenli print -rn --)
_calculate_hash() {
    local input="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        print -rn -- "$input" | sha256sum | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        print -rn -- "$input" | shasum -a 256 | awk '{print $1}'
    elif command -v md5sum >/dev/null 2>&1; then
        print -rn -- "$input" | md5sum | awk '{print $1}'
    elif command -v md5 >/dev/null 2>&1; then
        print -rn -- "$input" | md5 | awk '{print $NF}'
    else
        print -rn -- "$input" | cksum | awk '{print $1}'
    fi
}

# Sağlayıcı/model/mod/dizin + hafif bağlam (son komut + çıkış kodu) tabanlı cache anahtarı.
# Tam geçmiş yerine son komut + çıkış kodu kullanılır: ardışık aiterm sorguları
# HIT kalırken araya yeni komut girdiğinde bayat öneri dönmez.
_build_cache_key() {
    local user_prompt="$1"
    local mode="$2"
    local provider="${LLM_PROVIDER:-ollama}"
    if [[ "$(whence -w _select_best_provider 2>/dev/null)" == *function* ]]; then
        provider=$(_select_best_provider "$user_prompt")
    fi
    if [[ "$(whence -w _refresh_model_map 2>/dev/null)" == *function* ]]; then
        _refresh_model_map
    fi
    local model="${LLM_MODELS[$provider]:-${LLM_MODEL:-default}}"
    local last_cmd=""
    if [[ "${SMART_EXECUTE_HISTORY_CONTEXT:-true}" == "true" ]] && [[ "$(whence -w _get_recent_history 2>/dev/null)" == *function* ]]; then
        last_cmd=$(_get_recent_history | tail -n 1)
    fi
    print -r -- "${provider}|${model}|${mode}|${PWD}|${last_cmd}|${_SMART_LAST_EXIT:-}|${user_prompt}"
}

# Cache'den yanıt al (opsiyonel 2. argüman: önceden hesaplanmış hash)
_get_cached_response() {
    [[ "$ENABLE_CACHE" != "true" ]] && return 1
    
    local query="$1"
    local query_hash="${2:-$(_calculate_hash "$query")}"
    [[ -z "$query_hash" ]] && return 1
    local cache_file="$CACHE_DIR/$query_hash"
    
    if [[ -f "$cache_file" ]]; then
        if [[ ! -s "$cache_file" ]]; then
            rm -f "$cache_file"
            _audit_log "CACHE" "CORRUPT_REMOVED" "Query hash: $query_hash"
            return 1
        fi

        local cache_time=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null)
        [[ "$cache_time" == <-> ]] || { rm -f "$cache_file"; return 1; }
        local current_time=$(date +%s)
        local cache_age=$((current_time - cache_time))
        local ttl="${CACHE_TTL:-3600}"
        [[ "$ttl" == <-> ]] || ttl=3600
        
        if (( cache_age < ttl )); then
            _audit_log "CACHE" "HIT" "Query hash: $query_hash, Age: ${cache_age}s"
            cat "$cache_file"
            return 0
        else
            _audit_log "CACHE" "EXPIRED" "Query hash: $query_hash, Age: ${cache_age}s"
            rm -f "$cache_file"
        fi
    fi
    
    _audit_log "CACHE" "MISS" "Query hash: $query_hash"
    return 1
}

# Cache'e yanıt kaydet (atomik yazım + CACHE_MAX_ENTRIES sınırı, opsiyonel 3. argüman: hash)
_cache_response() {
    [[ "$ENABLE_CACHE" != "true" ]] && return 0
    
    local query="$1"
    local response="$2"
    
    # Boş veya null yanıtları kaydetme
    [[ -z "$response" || "$response" == "null" ]] && return 0
    
    local query_hash="${3:-$(_calculate_hash "$query")}"
    [[ -z "$query_hash" ]] && return 0

    [[ -d "$CACHE_DIR" ]] || { mkdir -p -m 700 "$CACHE_DIR"; chmod 700 "$CACHE_DIR" 2>/dev/null; }
    local cache_file="$CACHE_DIR/$query_hash"
    local tmp_file
    tmp_file=$(umask 077; mktemp "$CACHE_DIR/.tmp.XXXXXX") || return 0
    
    # Atomik yazım (izinler: yalnız sahibi okuyabilir)
    print -r -- "$response" > "$tmp_file"
    chmod 600 "$tmp_file" 2>/dev/null
    mv -f "$tmp_file" "$cache_file"
    _audit_log "CACHE" "STORE" "Query hash: $query_hash"

    local max_entries="${CACHE_MAX_ENTRIES:-500}"
    if (( max_entries > 0 )); then
        local -a entries=()
        entries=("$CACHE_DIR"/*(N.))
        entries=(${entries:#*.tmp.*})
        if (( ${#entries[@]} > max_entries )); then
            _cleanup_cache >/dev/null 2>&1
            local -a remaining=()
            remaining=("$CACHE_DIR"/*(N.))
            remaining=(${remaining:#*.tmp.*})
            if (( ${#remaining[@]} > max_entries )); then
                local old_entry
                while IFS= read -r old_entry; do
                    [[ -n "$old_entry" && "$old_entry" != *.tmp.* ]] && rm -f "$CACHE_DIR/$old_entry"
                done < <(ls -1t "$CACHE_DIR" 2>/dev/null | grep -v '\.tmp\.' | tail -n +$((max_entries + 1)))
                _audit_log "CACHE" "EVICT_MAX_ENTRIES" "Max: $max_entries"
            fi
        fi
    fi
}

# Tekil cache girdisini geçersiz kıl (silindiyse 0, yoksa 1)
_invalidate_cache_entry() {
    local query="$1"
    local query_hash="${2:-$(_calculate_hash "$query")}"
    if [[ -n "$query_hash" && -f "$CACHE_DIR/$query_hash" ]]; then
        rm -f "$CACHE_DIR/$query_hash"
        _audit_log "CACHE" "INVALIDATE" "Query hash: $query_hash"
        return 0
    fi
    return 1
}

# Cache temizleme
_cleanup_cache() {
    emulate -L zsh
    setopt localoptions NULL_GLOB
    [[ "$ENABLE_CACHE" != "true" ]] && return 0
    [[ ! -d "$CACHE_DIR" ]] && return 0

    local mode_arg="${1:-}"
    local current_time=$(date +%s)
    local cleaned_count=0
    
    for cache_file in "$CACHE_DIR"/*; do
        [[ -f "$cache_file" ]] || continue
        
        local cache_time=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null)
        [[ "$cache_time" == <-> ]] || continue
        local cache_age=$((current_time - cache_time))
        local ttl="${CACHE_TTL:-3600}"
        [[ "$ttl" == <-> ]] || ttl=3600

        if [[ "$cache_file" == *.tmp.* || "${cache_file:t}" == .tmp.* ]]; then
            if (( cache_age > 300 )); then
                rm -f "$cache_file"
                ((cleaned_count++))
            fi
            continue
        fi
        
        if (( cache_age > ttl )) || [[ ! -s "$cache_file" ]]; then
            rm -f "$cache_file"
            ((cleaned_count++))
        fi
    done
    
    [[ $cleaned_count -gt 0 ]] && _audit_log "CACHE" "CLEANUP" "Removed $cleaned_count expired entries"
    if [[ "$mode_arg" == "verbose" ]]; then
        echo "✅ Süresi dolmuş ${cleaned_count} önbellek girdisi temizlendi."
    fi
}

# Cache istatistikleri
_cache_stats() {
    [[ "$ENABLE_CACHE" != "true" ]] && {
        echo "Cache devre dışı"
        return 0
    }
    
    [[ ! -d "$CACHE_DIR" ]] && {
        echo "Cache dizini bulunamadı"
        return 0
    }
    
    local total_files=$(find "$CACHE_DIR" -maxdepth 1 -type f ! -name '*.tmp.*' | wc -l | tr -d ' ')
    local total_size=$(du -sh "$CACHE_DIR" 2>/dev/null | cut -f1)
    
    echo "Cache İstatistikleri:"
    echo "  Toplam girdi: $total_files"
    echo "  Max girdi: ${CACHE_MAX_ENTRIES:-500}"
    echo "  Toplam boyut: $total_size"
    echo "  TTL: ${CACHE_TTL}s ($(($CACHE_TTL / 60)) dakika)"
    echo "  Dizin: $CACHE_DIR"
}

# Cache'i tamamen temizle
_clear_cache() {
    [[ "$ENABLE_CACHE" != "true" ]] && return 0
    
    if [[ -d "$CACHE_DIR" ]]; then
        find "$CACHE_DIR" -maxdepth 1 -type f -delete 2>/dev/null || true
        _audit_log "CACHE" "CLEAR_ALL" "All cache entries removed"
        print -r -- "Cache temizlendi"
    fi
}

# Cache başlatma
_init_cache
