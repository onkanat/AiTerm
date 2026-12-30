# AGENTS.md - Smart Execute Development Guide

## Build/Test Commands

### Testing

- **Run all tests**: `./scripts/test.sh` or `./scripts/test.sh full`
- **Basic tests only**: `./scripts/test.sh basic`
- **Performance tests**: `./scripts/test.sh performance`
- **Interactive test mode**: `./scripts/test.sh interactive`
- **Single test function**: Use `test_assert`, `test_function_exists`, or `test_file_exists` helpers in `scripts/test.sh`

### Installation

- **Install**: `./scripts/install.sh`
- **Update existing install**: `./scripts/update_install.sh`
- **Manual setup**: Source `src/core/smart_execute_v2.zsh` in shell rc file, and append `$HOME/.smart_execute/bin` to your `PATH` environment variable.
- **Verification**: Run `aiterm status`, `aiterm model`, `aiterm howto model`, or `se help` to verify the CLI wrapper is successfully linked.

## Code Style Guidelines

### Shell Scripting (Zsh)

- Use `#!/bin/zsh` shebang for all Zsh scripts
- Function naming: `_private_function()` for internal, `public_function()` for API
- Global variables: Use `typeset -g` for global scope
- Error handling: Use `set -e` in install scripts, check command existence with `command -v`
- Logging: Use `_smart_log()` function for consistent logging format
- Prompt generation: Use `_get_system_prompt()` / `_get_user_prompt()` (joined by `_get_enhanced_prompt()`) so Ollama `/api/chat` keeps a cacheable system prefix and includes macOS BSD hints (`sed -i ''`, `lsof -i :PORT`, `stat -f`)
- Cache keys: Use `_build_cache_key()` (`provider|model|mode|pwd|last_cmd|last_exit|user_prompt`, capped by `CACHE_MAX_ENTRIES`) and pass a single precomputed hash in `_call_llm()`; `_smart_record_last_exit` tracks `$_SMART_LAST_EXIT` via `precmd_functions`
- UI output: Respect `NO_COLOR` across all runtime messages (`_se_ansi()`, `_risk_badge()`, `security.zsh`, `providers.zsh`) and guard terminal spinners on `[[ -t 2 ]]`
- Secret masking: `_mask_secrets()` masks both env vars and `<provider>_api_key` files literally via `${(b)key_val}` plus base64/URL-safe header tokens
- Language detection: Use `_detect_user_language()` to identify user input language
- History context: Use `_get_recent_history()` to fetch sanitized recent terminal command history
- JSON Extraction: Use `_extract_json_field()` (`providers.zsh`) — `LC_ALL=C jq`-first with strict mode matching (never accepts `.command` in `explanation` mode) and a Perl fallback for embedded/truncated JSON; `_call_ollama()` defaults to `/api/chat` (`OLLAMA_API_MODE=chat`), `OLLAMA_THINK=false`, and mode-specific schemas via `OLLAMA_JSON_SCHEMA=true` (`config/Modelfile.qwen35-ajan` ships the `qwen35-ajan` v29 template)

### Security Patterns

- Always validate input with `_sanitize_input()` before processing
- Use `_is_blacklisted()` and `_is_whitelisted()` for command filtering
- Implement risk assessment with `_assess_risk()` for command execution
- Audit all operations with `_audit_log()`

### Module Structure

- Core functionality in `src/core/smart_execute_v2.zsh`
- Security module: `src/modules/security.zsh`
- Provider integrations: `src/modules/providers.zsh`
- Cross-shell support: `src/modules/cross_shell.zsh`
- Configuration wizard: `src/modules/wizard.zsh`

### JSON Handling

- Use `LC_ALL=C jq` and `LC_ALL=C awk` for JSON parsing, numeric formatting, and cost math so decimal points do not break under Turkish locales (`tr_TR.UTF-8`)
- Validate JSON responses with `_parse_json_safely()`
- `_parse_provider_response()` exit codes: `0` = extracted field, `1` = empty or provider API error envelope (`{"error": ...}`), `2` = format error (triggers retry / consecutive cutoff)
- `_call_llm_with_fallback()` exit codes: `0` = ok, `1` = provider/network error, `2` = `LimitsExceeded`, `3` = `FormatError`
- Persist session counters via `_session_state_file()` (`600` perms) because `_call_llm` runs inside a `$(...)` subshell in `smart_accept_line`
- Handle API errors gracefully with fallback mechanisms

### Testing Patterns

- Use helper functions: `test_assert()`, `test_function_exists()`, `test_file_exists()`
- Test both positive and negative cases
- Include security tests for blacklist/whitelist functionality
- Performance tests should measure execution time in milliseconds

### Configuration

- Store config in `~/.config/smart_execute/`
- Use environment variables for overrides (`SMART_EXECUTE_CONFIG_DIR`)
- Security settings in `security.conf`
- Blacklist patterns in `blacklist.txt`
- Language preferences in `SMART_EXECUTE_LANG` (options: `auto`, `tr`, `en`)
- Session budget & format guard: `MAX_CALLS_PER_SESSION`, `MAX_WALL_TIME_PER_SESSION`, `MAX_COST_PER_SESSION`, `MAX_FORMAT_RETRIES`, `MAX_FORMAT_ERRORS`
- Cache limits: `CACHE_TTL`, `CACHE_MAX_ENTRIES` (`500`), and `cache-invalidate` CLI subcommand
- Azure OpenAI: `LLM_PROVIDER="azure"`, `AZURE_OPENAI_ENDPOINT` (trailing `/openai` normalized), `AZURE_OPENAI_DEPLOYMENT`, `AZURE_OPENAI_MODEL` (optional cost hint), `AZURE_OPENAI_API_VERSION` (via `_azure_openai_url()`)
- Opt-in masked JSONL trace: `SMART_EXECUTE_TRACE` (`0` | `1`) and `SMART_EXECUTE_TRACE_FILE`
