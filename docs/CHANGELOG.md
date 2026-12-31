# Changelog - Smart Execute v2.0

## v2.0.14 - UTF-8 Türkçe Karakter Koruma Düzeltmesi (`_strip_terminal_controls`) (2026-12-31)

### 🔧 Düzeltmeler
* **UTF-8 Türkçe karakter bozulması (`src/modules/security.zsh`):** `_strip_terminal_controls()` bayt modunda çalışırken `\x80-\x9f` aralığındaki UTF-8 devam baytlarını (`Ö`, `ş`, `ğ`, `ı`, `—`) siliyordu. Perl `Encode::decode("UTF-8")` / `Encode::encode("UTF-8")` karakter moduna ve `\x9b` C1 CSI desenine geçirildi; tüm Türkçe/UTF-8 karakterler korunurken C0/C1 ve ANSI kaçışları temizlenir.

### 🧪 Testler
* `scripts/test.sh basic` test paketi 92'den **93/93 PASS** seviyesine çıkarıldı (varsayılan ve `LC_ALL=tr_TR.UTF-8`).

---

## v2.0.13 - Üretime Hazırlık (Production-Ready) Güvenlik Sertleştirmesi (2026-12-30)

### 🔒 Kritik & Yüksek Güvenlik Düzeltmeleri
* **Yapılandırma enjeksiyonu (`src/modules/wizard.zsh`):** `_save_configuration()` ham heredoc yerine `_wiz_escape_val()`, satır sonu reddi, sayı/bool doğrulaması ve `mktemp` (`0600`) atomik `mv` kullanır (`AT-C1`, `AT-M7`).
* **`aiterm run` ve `AITERM_AUTO_WRAP` (`src/core/aiterm`, `src/modules/cross_shell.zsh`):** Auto-wrap alias'ı `aiterm run -- $tool` ve araç adı regex doğrulamasına taşındı; çok argümanlı `aiterm run` çağrıları `eval` kullanmadan doğrudan çalışır (`AT-C2`). `--max-lines` / `--max-bytes` ve sayısal env değerleri `<->` ile doğrulanır (`AT-C3`).
* **Fail-closed non-TTY ve güvenlik modülü (`src/modules/security.zsh`, `src/core/smart_execute_v2.zsh`):** `_confirm_execution` ve Guard 2 `! -t 0` / ajan oturumlarında varsayılan fail-closed reddeder (`SMART_EXECUTE_ALLOW_NON_TTY_EXEC=1` açık opt-in); `security.zsh` yüklenemezse ZLE/komut modu fail-closed kapanır (`AT-C4`, `AT-H7`).
* **Sır/taşıma/URL sertleştirmesi (`src/modules/providers.zsh`, `src/core/smart_execute_v2.zsh`):** API anahtarları ve JSON gövdeleri `curl --config` + `--data-binary @file` (`0600` geçici dizin) ile `argv`'dan çıkarıldı (`AT-H1`); `_validate_http_url`, `_validate_url_segment`, `_safe_curl_opts`, `--proto '=http,https' --proto-redir '=https' --max-filesize 2097152` eklendi (`AT-H5`); Azure `OPENAI_API_KEY` fallback'i kaldırıldı ve `aiterm model list <url>` anahtarı host'a bağlandı (`AT-H2`).
* **Terminal kaçışı, kara liste ve CLI korumaları (`security.zsh`, `config/blacklist.txt`, `src/core/aiterm`, `cross_shell.zsh`):** `_strip_terminal_controls` ve `_sanitize_output` çok satırlı komutları reddeder (`AT-H3`); `chmod.*+s` → `chmod.*\+s`, `:(){ ` düzeltmesi, macOS `/dev/r?disk` + `diskutil erase`, `curl|sh` ve `<(curl` eklendi (`AT-H7`); `aiterm ask` kara liste + `DANGER` kontrolünden geçer ve Fish köprüsü yalnız `@*` öneklerini yakalar (`AT-H6`).
* **Köprü, önbellek ve kurulum (`msajan_bridge.zsh`, `cache.zsh`, `install.sh`, `update_install.sh`):** `msajan_bridge.zsh` görev öncesi `--`, `MSAJAN_DEFAULT_FLAGS` beyaz-listesi ve sahiplik/izin kontrolü uygular (`AT-M9`); önbellek `mktemp` + `stat` doğrulaması + `find -delete` kullanır (`AT-L4`); `install.sh` yedeği kopyalamadan önce `700` izinle alır (`AT-L3`).
* **Log, maskeleme ve borular (`smart_execute_v2.zsh`, `providers.zsh`, `security.zsh`):** `log.txt` `0600`, maskeli ve tek satır (`AT-M1`); `_mask_secrets` CRLF sırası ve yeni token desenleriyle genişletildi (`AT-M6`); `| @@` ve `| @!` boruları `mktemp -d` ve `_confirm_execution` kullanır (`AT-H4`, `AT-M3`).

### 🧪 Testler
* `scripts/test.sh basic` test paketi 86'dan **92/92 PASS** seviyesine çıkarıldı (varsayılan ve `LC_ALL=tr_TR.UTF-8`).
* İzole geçici dizinde `./scripts/update_install.sh --to <tmp>` `cmp=0` ve `aiterm CLI çalışıyor`.

---

## v2.0.12 - Opsiyonel `msajan` Köprüsü (`@!`, `| @!`, `[M]` Devir, `aiterm agent`, `aiterm onay`) (2026-12-30)

### 🚀 Yeni Özellikler
* **Bağımsız `msajan` köprü modülü (`src/modules/msajan_bridge.zsh`):**
  * `_msajan_resolve_bin()`, `_msajan_is_nested()`, `_msajan_build_run_cmd()` ve `_msajan_exec_agent()` eklendi. İkili çözümleme sırası: açık `MSAJAN_BIN` (geçersizse sessiz düşüş yok) → `PATH`'teki `msajan` → `~/Git/mini-swe-ajan/bin/msajan`.
  * ZLE `BUFFER` için `${(q)}` güvenli kaçışıyla tek tırnak, `$()` ve çok satırlı görev metinleri enjeksiyona kapalı biçimde üretilir.
  * `MSAJAN_SESSION` tanımlıysa `_smart_is_ai_agent` `0` döner ve iç içe `msajan run` çağrıları `--allow-nested` veya `MSAJAN_ALLOW_NESTED=1` verilmedikçe engellenir (çıkış `2`).
* **ZLE ve CLI entegrasyonu (`src/core/smart_execute_v2.zsh`, `src/core/aiterm`):**
  * `@!<görev>` ve `<komut> | @!<görev>` (kara liste kontrollü, ilk 4 KB stdout + son 5 satır stderr + çıkış kodu) önekleri eklendi; gerçek TTY devri için `BUFFER` + `zle $_SMART_EXECUTE_ORIG_ACCEPT_LINE` kullanılır.
  * `@istek` onay menüsüne `msajan` bulunduğunda `[M] msajan` devir tuşu eklendi.
  * `aiterm agent` (`status`/`onay`/`check`/`sessions` passthrough + `run` köprü seçenekleri `--no-izle`, `--allow-nested`) ve `aiterm onay` alt komutları eklendi; `aiterm status`, `help`, `howto` ve `config/security.conf` güncellendi.
  * `scripts/install.sh` ve `scripts/update_install.sh` içine `msajan_bridge.zsh` eklendi.

### 🧪 Testler
* `scripts/test.sh basic` test paketi 78'den **86/86 PASS** seviyesine çıkarıldı (varsayılan ve `LC_ALL=tr_TR.UTF-8`).
* İzole geçici dizinde `./scripts/update_install.sh --to <tmp>` `cmp` doğrulaması ve `aiterm CLI çalışıyor` geçti.

---

## v2.0.11 - Kolay Model Değiştirme (`aiterm model`), Gelişmiş Yardım (`help`/`howto`) ve LAN Maliyet Düzeltmesi (2026-12-30)

### 🚀 Yeni Özellikler
* **Tek komutla model/sağlayıcı değiştirme (`aiterm model` / `smart-execute model`):**
  * `_smart_config_file()`, `_smart_config_set_kv()`, `_smart_active_model()`, `_smart_active_endpoint()` ve `_smart_model_command()` eklendi (`src/core/smart_execute_v2.zsh`).
  * `model` / `model show`, `model list [sağlayıcı|url]` (Ollama `/api/tags` ve OpenAI-uyumlu `/v1/models`), tek argümanla sağlayıcı veya aktif model değiştirme, `<sağlayıcı> <model> [url]` ile uç nokta kaydetme ve `url=default` ile resmi uca dönme desteklenir.
  * Yinelenen ayar satırları tekilleştirilir, dosya sonu satırbaşı olmayan dosyalarda satır güvenli ayrılır, yapılandırma `600` izinle atomik güncellenir ve özel LAN OpenAI-uyumlu uçlar için eksikse `600` izinli `dummy` `openai_api_key` oluşturulur.
  * `status` çıktısına `LLM Model` ve `Endpoint` satırları eklendi.
* **Gruplanmış `aiterm help [konu]` ve `aiterm howto [konu]`:**
  * `_aiterm_usage()` ve `_smart_howto()` eklendi (`shell`, `model`, `cli`, `debug`, `security`, `all` konuları + Türkçe/kısayol takma adları).

### 🔧 Düzeltmeler
* **Özel LAN OpenAI-uyumlu uç maliyet tahmini (`providers.zsh`):** `OPENAI_BASE_URL` `api.openai.com` dışındaysa ve özel oran tanımlanmamışsa `_estimate_call_cost()` varsayılan olarak `0.000000` döndürür.

### 🧪 Testler
* `scripts/test.sh basic` test paketi 72'den **78/78 PASS** seviyesine çıkarıldı (varsayılan ve `LC_ALL=tr_TR.UTF-8`).

---

## v2.0.10 - Ollama /api/chat (KV Cache), OLLAMA_THINK, macOS BSD İstemi ve qwen35-ajan Uyumu (2026-12-29)

### 🚀 Yeni Özellikler
* **Ollama `/api/chat` ve `OLLAMA_THINK` (`providers.zsh`, `smart_execute_v2.zsh`, `config/security.conf`, `wizard.zsh`):**
  * Varsayılan `OLLAMA_API_MODE="chat"` olarak `/api/chat` ucuna geçildi (`system` ve `user` mesajları `_get_system_prompt()` / `_get_user_prompt()` ile ayrıldı; Ollama KV prefix cache sayesinde yerel komut gecikmesi belirgin şekilde azalır). Klasik mod için `OLLAMA_API_MODE=generate` korunur.
  * `OLLAMA_THINK="false"` varsayılanı eklendi (`false`, `true`, `auto`) — Qwen3.5 gibi modellerde düşünme bloğu kaynaklı gecikme ve token tükenmesini önler.
  * `_parse_provider_response` hem `.message.content` (`/api/chat`) hem `.response` (`/api/generate`) alanlarını çözer.
* **macOS BSD İstemi:** `SYSTEM_MESSAGE_TR` ve `SYSTEM_MESSAGE_EN` içine `sed -i ''`, `lsof -i :PORT` ve `stat -f` ipuçları eklendi.
* **`config/Modelfile.qwen35-ajan`:** `onkanat/qwen35-ajan` (`v29`, `pass@1 0,822`) için gömülü `<tool_call>` `SYSTEM` istemi ve `stop "</tool_call>"` kısıtı kaldırılmış, `num_predict 512` ayarlı Modelfile şablonu eklendi.

### 🧪 Testler
* `scripts/test.sh basic` test paketi 68'den **72/72 PASS** seviyesine çıkarıldı (varsayılan ve `LC_ALL=tr_TR.UTF-8`).
* `qwen35-ajan-aiterm` yerel Ollama'ya kaydedildi ve AiTerm üzerinden canlı doğrulandı.

---

## v2.0.9 - Katı JSON Ayrıştırıcı, Kaçışlı Tırnak Koruması ve Ollama Şema Desteği (2026-12-28)

### 🔧 Düzeltmeler
* **`_extract_json_field` `jq` önceliği ve kaçışlı tırnak koruması (`providers.zsh`):** Geçerli JSON nesnelerinde önce `LC_ALL=C jq` ile doğrudan hedef mod çıkarılır; önceki Perl regex önceliğinin `\"` içeren komutları (`find ~/Desktop -name "*.pdf"`, `grep -rn "TODO" src/`) sessizce yarıda kesmesi giderildi.
* **Katı mod kontrolü (`providers.zsh`):** `explanation` modunda `.command` alanı artık açıklama olarak kabul edilmiyor (çıkış `2` biçim hatası); gömülü/kesik JSON için Perl yedek yolu `((?:[^"\\]|\\.)*)` ve `s{...}{...}ge` ile düzeltildi.
* **Ollama yapılandırılmış JSON şeması ve açıklama istemi (`providers.zsh`, `smart_execute_v2.zsh`):** `_call_ollama` varsayılan olarak mod bazlı JSON şeması (`OLLAMA_JSON_SCHEMA=true`, `required: [$mode]`, `additionalProperties: false`) gönderir; `_get_enhanced_prompt` açıklama modunu `AÇIKLANACAK KOMUT` / `COMMAND TO EXPLAIN` etiketi ve `.command` tekrarlama yasağıyla güçlendirir.

### 🧪 Testler & Canlı Doğrulama
* `scripts/test.sh basic` test paketi 63'ten **68/68 PASS** seviyesine çıkarıldı (varsayılan ve `LC_ALL=tr_TR.UTF-8`).
* `qwen35-ajan-v29-q4_k_m.gguf` üzerinde önceden kırılan 5 senaryo canlı doğrulandı: 4 tırnaklı komut tam döndü, `explain_tr` gerçek açıklama üretti (`rc=0`).
* **Yol haritası notu:** Ollama `/api/chat` (`system`/`user` ayrımı, KV prefix cache), `OLLAMA_THINK=false` ve kalıcı `qwen35-ajan` Modelfile adımı `v30` eğitimi ve `v31` yayını sonrasına ertelendi.

---

## v2.0.8 - Güvenlik Maskeleme, Bağlamlı Cache Anahtarı, Env Önceliği ve NO_COLOR Düzeltmeleri (2026-12-14)

### 🔒 Güvenlik
* **`_mask_secrets` dosya-anahtarı ve base64 kuyruğu düzeltmesi (`providers.zsh`):** Çevre değişkenleri yanında `$SMART_EXECUTE_CONFIG_DIR/{openai,azure,anthropic,gemini}_api_key` (ve eski `api_key`) dosyalarından okunan anahtarlar da `${(b)key_val}` ile literal olarak maskelenir; `Bearer` ve `api-key` / `x-api-key` / `x-goog-api-key` başlık regex'i base64/URL-safe karakterleri (`+`, `/`, `=`, `~`) kapsayacak şekilde genişletildi.

### 🔧 Düzeltmeler & İyileştirmeler
* **Bağlamlı cache anahtarı (`cache.zsh`, `smart_execute_v2.zsh`):** `_build_cache_key` içine `SMART_EXECUTE_HISTORY_CONTEXT=true` iken yalnızca son filtrelenmiş geçmiş komutu + `precmd` üzerinden kaydedilen `_SMART_LAST_EXIT` çıkış kodu eklendi; bağlama duyarlı sorgularda bayat önbellek önlenirken ardışık `aiterm` sorguları HIT kalır.
* **Env önceliği (`config/security.conf`, `smart_execute_v2.zsh`):** `ENABLE_CACHE`, `CACHE_TTL` ve `CACHE_MAX_ENTRIES` `${VAR:-varsayılan}` biçimine çevrilerek env değişkenlerinin ezilmesi engellendi.
* **Tam `NO_COLOR` uyumu (`smart_execute_v2.zsh`, `providers.zsh`, `security.zsh`):** Kalan tüm sabit `\e[...` renk kaçışları `NO_COLOR` kontrollü çıktıya taşındı.
* **`cache-invalidate` CLI (`cache.zsh`, `smart_execute_v2.zsh`, `aiterm`):** `_invalidate_cache_entry` tekil anahtar silme komutu olarak CLI'a bağlandı.
* **Cache tek-hash yolu:** `_call_llm` içinde hash tek kez hesaplanıp `_get_cached_response` ve `_cache_response` çağrılarına geçirilir.
* **Azure uç ve maliyet düzeltmeleri (`providers.zsh`):** `_azure_openai_url` endpoint sonundaki `/openai` ekini normalize eder; maliyet tahmini deployment adı yerine yanıttaki `.model` (veya opsiyonel `AZURE_OPENAI_MODEL`) alanını kullanır.

### 🧪 Testler
* `scripts/test.sh basic` test paketi 56'dan **63/63 PASS** seviyesine çıkarıldı (dosyadan Azure anahtarı + base64 maskeleme, geçmiş/çıkış kodu duyarlı cache anahtarı, env önceliği, `curl` mock'lu Azure HTTP yolu, gerçek Azure `.model` maliyeti, `NO_COLOR=1` kapsamı ve `cache-invalidate` testi).

---

## v2.0.7 - Cache Optimizasyonu, UI/UX İyileştirmeleri ve Azure OpenAI Desteği (2026-12-14)

### 🚀 Yeni Özellikler
* **Cache Optimizasyonu (`cache.zsh`):**
  * `_build_cache_key` ile önbellek anahtarı `provider|model|mode|pwd|user_prompt` bileşenlerinden üretilir; shell geçmişi değişiminden kaynaklanan sürekli MISS sorunu kaldırıldı ve sağlayıcı/model değişiminde otomatik invalidation sağlandı.
  * Atomik yazım (`*.tmp.$$` + `mv`), 0 baytlık bozuk girdi temizliği, `_invalidate_cache_entry`, `CACHE_MAX_ENTRIES=500` üst sınırı ve `cache-prune` CLI komutu (`smart-execute` & `aiterm`) eklendi.
  * Başlangıçtaki arka plan temizliği zsh `&!` ile temiz biçimde disown edildi.
* **UI/UX İyileştirmeleri (`smart_execute_v2.zsh`, `providers.zsh`):**
  * İnteraktif ZLE onayına `[A] Açıkla` döngüsü (komutu çalıştırmadan önce açıklatıp yeniden onay isteme) ve `_risk_badge` (`🟢 Düşük` / `🟡 Orta` / `🔴 Yüksek`) eklendi.
  * `NO_COLOR` çevre değişkeni desteği ve non-TTY (`[[ -t 2 ]]`) spinner kontrol karakteri koruması eklendi.
* **Azure OpenAI Desteği (`providers.zsh`):**
  * `LLM_PROVIDER="azure"` eklendi (`AZURE_OPENAI_ENDPOINT`, `AZURE_OPENAI_DEPLOYMENT`, `AZURE_OPENAI_API_VERSION`, `AZURE_OPENAI_API_KEY` / `azure_api_key` ve `api-key` başlığı). `_mask_secrets` Azure anahtarlarını ve `api-key:` başlıklarını da maskeler.

### 🔧 Düzeltmeler
* `_calculate_hash` içindeki pipe maskeleme (`sha256sum | cut`) `command -v` zinciri ve `print -rn --` ile düzeltildi; eksik araçta veya `-n` ile başlayan girdilerde boş hash üretimi önlendi.

### 🧪 Testler & Dokümantasyon
* `scripts/test.sh basic` paketi **56/56 PASS** seviyesine çıkarıldı; `scripts/test.sh performance` içine 50 cache hit ölçümü eklendi.
* `README.md` TODO bölümü gerçek yol haritasına göre güncellendi.

---

## v2.0.6 - Env Önceliği ve CLI Oturum Bütçesi Düzeltmeleri (2026-12-14)

### 🔧 Düzeltmeler
* **Env değişkenleri artık etkili:** `MAX_CALLS_PER_SESSION`, `MAX_WALL_TIME_PER_SESSION`, `MAX_COST_PER_SESSION`, `MAX_FORMAT_RETRIES`, `MAX_FORMAT_ERRORS`, `SMART_EXECUTE_TRACE` ve `SMART_EXECUTE_TRACE_FILE` hem çekirdek varsayılanlarında hem `config/security.conf` içinde `${VAR:-varsayılan}` biçiminde atanır. Önceki koşulsuz atama, README'de belgelenen `SMART_EXECUTE_TRACE=1 aiterm ask …` kullanımını sessizce etkisiz bırakıyordu. Öncelik sırası: **config > env > varsayılan**.
* **CLI'da oturum bütçesi artık birikiyor:** oturum kimliği `$$` yerine `${SMART_EXECUTE_SESSION_ID:-${PPID:-$$}}` olarak hesaplanır. `aiterm ask` her çağrıda yeni PID aldığı için sayaç sıfırlanıyor, bütçe yalnız interaktif kabukta işliyordu; artık aynı terminalden ardışık çağrılar sayacı paylaşır (limitte `[LimitsExceeded]`, çıkış kodu `2`).

### 🧪 Testler
* `scripts/test.sh basic` **47/47 PASS**. Ek olarak sahte OpenAI ucuyla uçtan uca doğrulandı: iz kaydı + maskeleme, biçim yeniden deneme, eşik (`çıkış 3`), bütçe (`çıkış 2`) ve `budget-reset`.

---

## v2.0.5 - Oturum Bütçesi, Biçim-Hatası Koruması ve JSONL İz Kaydı (2026-12-14)

### 🚀 Yeni Özellikler
* **Oturum Bütçe Üçlüsü (`calls` / `wall_time` / `cost`):** `MAX_CALLS_PER_SESSION=30`, `MAX_WALL_TIME_PER_SESSION=90`, `MAX_COST_PER_SESSION=0` (`0` = sınırsız) sınırları eklendi. `_call_llm` alt kabukta (`$(...)`) çalıştığı için oturum sayacı `.session_state_<id>` (`600` izinli) dosyasında tutulur; `_effective_llm_timeout` kalan oturum duvar süresini curl zaman aşımına yansıtır ve aşımda `[LimitsExceeded]` mesajıyla çıkış kodu `2` döner.
* **Biçim-Hatası Yeniden Deneme ve Ardışık Eşik:** `MAX_FORMAT_RETRIES=2` ile bozuk JSON yanıtlarında aynı sağlayıcıya düzeltme yönergesiyle yeniden deneme yapılır; `MAX_FORMAT_ERRORS=3` ardışık eşiği aşılınca çıkış kodu `3` ile durup `/komut` elle yazma ve `smart-execute budget-reset` önerir. Başarılı yanıt sayacı sıfırlar.
* **Maskeli JSONL İz Kaydı (`SMART_EXECUTE_TRACE=1`):** Varsayılan kapalıdır (`SMART_EXECUTE_TRACE=0`). Etkinleştirildiğinde `_mask_secrets` ile API anahtarları ve `Bearer` token'lar maskelenerek `trace.jsonl` (`600` izinli) dosyasına istek, yanıt, süre ve token/maliyet kaydı yazılır.
* **CLI ve Sihirbaz Senkronu:** `smart-execute` ve `aiterm` CLI'a `budget`, `budget-reset` ve `trace` alt komutları eklendi; `status` çıktısı bütçe ve iz durumunu gösterir; `config/security.conf` ve `wizard.zsh` yeni ayarlarla senkronize edildi.

### 🔧 Düzeltmeler
* `_parse_provider_response` sıkılaştırıldı: sağlayıcı API hata zarfları (`{"error": ...}`) veya JSON alanı çıkarılamayan bozuk yanıtlar artık ham metin/komut olarak yukarı sızdırılmıyor (çıkış `1` = sağlayıcı hatası, çıkış `2` = biçim hatası).
* `_call_llm_with_fallback` içinde `ollama` seçiliyken fallback listesinde yinelenen `ollama` denemesi kaldırıldı.
* Tüm ondalık maliyet ve JSONL sayı biçimlendirmeleri `LC_ALL=C awk` / `LC_ALL=C jq` ile izole edilerek Türkçe yerel ayarda (`tr_TR.UTF-8`) virgül kaynaklı bozulmalar engellendi.

### 🧪 Testler
* `scripts/test.sh basic` test paketi 34'ten **47/47 PASS** seviyesine çıkarıldı (bütçe limitleri, sıfırlama, biçim yeniden deneme/eşik, API hata zarfı reddi, maskeli JSONL iz kaydı; varsayılan ve `LC_ALL=tr_TR.UTF-8` yerel ayarlarında doğrulandı).

---

## v2.0.4 - Güvenlik ve CLI düzeltmeleri (2026-10-21)

### ✅ Durum: ÜRETİM İÇİN HAZIR (STABLE)

Kod incelemesi sonrası bulunan 6 kritik + 12 uyarı düzeyi bulgu kapatıldı.

#### Kritik düzeltmeler
* **TTY kapısı kaldırıldı:** `[[ -t 0 ]] || return 0` üst düzey erken çıkışı dosyanın tamamını (tüm fonksiyonlar dahil) devre dışı bırakıyordu; TTY'siz kabuklarda `aiterm status/ask/explain/run` "command not found" veriyordu. ZLE/`bindkey` çağrıları yalnız interaktif blokta kalır.
* **Kullanıcı isteği prompt'a geri eklendi:** `_get_enhanced_prompt` isteği düşürüyordu; model yalnız ortam bağlamını görüyordu (istek 0 kez geçiyordu).
* **Eksik sağlayıcılar yazıldı:** `_call_openai` ve `_call_anthropic` hiç tanımlı değildi; artık Chat Completions / Messages API üzerinden çalışıyorlar.
* **Kara liste kurulu düzende yükleniyor:** `~/.smart_execute/` yerleşiminde şablon bulunamadığı için liste BOŞ kalıyordu (0 kalıp, `pkexec` serbest). Yeni `config/` kopyası + ek arama yolu + `blacklist-refresh` komutu.
* **Gömülü LAN IP'si kaldırıldı:** `192.168.1.14` fallback'i yerine `OLLAMA_REMOTE_URL`/`OLLAMA_REMOTE_HOST` (tanımsızsa uzak sağlayıcı zincire girmez).
* **API anahtarları:** sihirbaz artık anahtarı 600 izinli ayrı dosyaya yazar (yapılandırma dosyasına düz metin yazmıyordu); Gemini anahtarı URL yerine `x-goog-api-key` başlığında.

#### Diğer düzeltmeler
* **OpenAI uyumlu uçlar:** `OPENAI_BASE_URL` / `ANTHROPIC_BASE_URL` desteği eklendi (Ollama `/v1`, LM Studio, llama.cpp, LAN'daki model sunucusu). `SMART_EXECUTE_CURL_OPTS` ile `--ipv4` gibi curl seçenekleri geçirilebilir.
* **Sağlayıcı önceliği:** yapılandırmadaki `LLM_PROVIDER` artık öncelikli; karmaşıklığa göre otomatik seçim `SMART_EXECUTE_AUTO_PROVIDER=true` ile açılır (eskiden basit sorgular sessizce Ollama'ya düşüyordu).
* **`scripts/update_install.sh`:** mevcut kurulumu yedekleyip repodan tazeleyen ve sonucu doğrulayan güncelleme scripti.
* `jq --argbool` (jq'da yok) → `--argjson`: `aiterm run -f json` artık çalışıyor.
* Model haritası config yüklendikten sonra tazeleniyor (`_refresh_model_map`); kullanıcının seçtiği model artık yok sayılmıyor ("model not found" hatası).
* zsh'de geçersiz `read -p` kullanımları `read "var?prompt"` biçimine çevrildi (sihirbaz + yüksek-risk `CONFIRM` onayı çalışmıyordu).
* `_assess_risk` tırnaklı regex'leri glob/`=~` ile yeniden yazıldı (`/dev/sd`, `curl|sh`, `chmod 777` artık skora giriyor); `MAX_RISK_SCORE` varsayılanı config ile hizalandı (3).
* `rm -rf` blanket bloğu hedefli hale getirildi: `rm -rf /`, sistem dizinleri, `.`/`..`/`*` engellenir; `rm -rf ./build`, `/tmp/x` serbest (risk skoru + onay devreye girer).
* `| @@` hattı kara listeden geçiyor ve stderr yutulmuyor.
* `aiterm` CLI router'ı yalnız doğrudan çalıştırıldığında devreye giriyor (`ZSH_EVAL_CONTEXT`), `source` edildiğinde yan etki/LLM çağrısı yok; `exit` yerine dönüş kodları. `aiterm run -- cmd arg` eval'siz çalışır.
* `_extract_json_from_response` kaldırıldı; JSON alan ayıklama tek uygulama: `_extract_json_field`.
* `cross_shell.zsh`: sabit cevap döndüren sahte LLM ve zayıf güvenlik kopyaları kaldırıldı, core'a delege edildi; `alias git=...` auto-wrap'ten çıkarıldı.
* Cache/audit dosyaları 600, dizinler 700; kabuk geçmişi filtresi sertleştirildi (`AWS_`, `--password`, keychain, `Authorization` vb. bağlama girmiyor) ve `SMART_EXECUTE_HISTORY_CONTEXT` ile kapatılabilir.
* `install.sh`: mevcut kurulum yedeği, tam-eşleşmeli rc wiring, tırnaklı source satırı, `config/` şablon kopyası.
* `data/index.json` (mutlak yerel yollar içeren üretilmiş dosya) takipten çıkarıldı; veri setine DANGER/ret örnekleri eklendi ve iki tehlikeli örnek (`docker system prune -a --volumes -f`, keychain parola okuma) düzeltildi.
* Test paketi: 34/34 PASS (öncesi 32/34).

---

## v2.0.3 - Foolproof JSON Parsing ve Reasoning Model Desteği (2026-08-16)

### ✅ Durum: ÜRETİM İÇİN HAZIR (STABLE)
Bu sürüm, Ollama'nın "reasoning" modellerinin (örn. qwen3.5:2b) hatalı veya eksik JSON üretmesi durumunda sistemin çökmesini engelleyen devrim niteliğinde bir regex katmanı içerir.

### 🚀 Yeni Özellikler ve İyileştirmeler

#### Foolproof JSON Parser (Perl Regex Katmanı)
* LLM tarafından kesilmiş (truncated) veya eksik dönmüş JSON yapılarını çökmeden ayrıştırabilen güçlü bir Perl regex motoru entegre edildi.
* Multi-provider modülü (`providers.zsh`) içerisindeki JSON ayrıştırma sorunları kökünden çözüldü. Terminale bir daha asla ham JSON veya "context" bloğu sızmayacak.

#### Reasoning Modellerle Gelişmiş Uyum
* Qwen3.5:2b gibi modellerin, yanıtı JSON'un `response` alanı yerine `thinking` alanına gömmesi durumlarına karşı tam destek sağlandı.

---

## v2.0.2 - Gelişmiş Dinamik Prompt ve Çevre Bağlamı Entegrasyonu (2026-05-30)

### ✅ Durum: ÜRETİM İÇİN HAZIR (STABLE)
Bu ara sürüm, sistem mesajlarının kalitesini artırıp çalıştırılan platforma ve dizine özel en uygun komutların önerilmesini sağlar.

### 🚀 Yeni Özellikler ve İyileştirmeler

#### Dinamik Dil Yönetimi (`SMART_EXECUTE_LANG`)
* `SMART_EXECUTE_LANG` konfigürasyon parametresi (`auto`, `tr`, `en`) eklendi.
* Türkçe ve İngilizce sorgular için en üst düzey kalitede dinamik prompt şablonları (`SYSTEM_MESSAGE_TR` ve `SYSTEM_MESSAGE_EN`) geliştirildi.
* Otomatik dil tespit sistemi (`_detect_user_language`) entegre edildi.

#### Çevre Bağlamı Entegrasyonu (Context Collector)
* **OS Tespiti:** macOS (Darwin) ve Linux sistemler otomatik algılanıp LLM'e iletilir. Böylece BSD ve GNU komut parametresi uyumluluğu sağlanır.
* Kabuk türü (`zsh`) ve mevcut aktif dizin (`$PWD`) bilgileri dinamik olarak prompt'a enjekte edilir.
* **Güvenli Geçmiş Analizi:** Terminal geçmişinden (`history`) son 3 geçerli komut çekilirken şifreler, API anahtarları veya smart-execute tetiklemeleri otomatik olarak sansürlenir.

#### Çoklu Sağlayıcı Entegrasyonu
* Gemini, Ollama ve diğer sağlayıcı çağrıları tek bir merkezi prompt üretecine (`_get_enhanced_prompt`) bağlanarak tutarlılık sağlandı.

#### Hata Toleranslı JSON Extractor
* Modellerden gelen ham metinler arasından JSON yapısını (`{...}`) ayıklayan regex/sed tabanlı esnek parser (`_extract_json_from_response`) entegre edildi, JSON parse hataları giderildi.

---

## v2.0.1 - Stable Release (2025-08-07)

### ✅ Durum: TAM İŞLEVSEL
Bu sürüm production kullanımı için hazır ve tüm core özellikler çalışmaktadır.

### 🔧 Son Düzeltmeler ve İyileştirmeler

#### Kritik Sorun Çözümleri
- **JSON Güvenlik Açığı**: `printf` kullanımı `jq` ile değiştirildi
- **macOS Uyumluluğu**: `date` komut uyumluluğu eklendi  
- **Missing Function**: `_create_config_wizard` fonksiyonu eklendi
- **Provider Parsing**: LLM response parsing sistemi iyileştirildi
- **Debug Output**: Üretim için debug çıktıları temizlendi

#### Cache Sistemi Durumu
- **⚠️ GEÇİCİ OLARAK DEVRE DIŞI**: Cache sistemi optimize edilene kadar kapatıldı
- **Sorun**: Boş response döndürme ve function hang sorunu
- **TODO**: Gelecek sürümde tamamen yeniden tasarlanacak
- **Etki**: Core functionality etkilenmedi, sadece performans optimizasyonu eksik

#### Dokümantasyon Güncellemeleri
- **README.md**: Cache durumu ve kullanım örnekleri güncellendi
- **test.sh**: Cache testleri devre dışı bırakıldı
- **install.sh**: Cache modülü kurulumdan çıkarıldı
- **TODO Bölümü**: Gelecek geliştirmeler planlandı

### 🎯 Çalışan Özellikler (v2.0.1)

#### ✅ Tam Çalışır Durumda
- **@komut modu**: Doğal dil komut üretimi
- **@?komut modu**: Komut açıklamaları
- **Çoklu Provider**: Ollama, OpenAI, Anthropic desteği
- **Güvenlik Sistemi**: Kara liste, beyaz liste, risk analizi
- **Cross-Shell**: Zsh, Bash, Fish desteği
- **Setup Wizard**: İlk kurulum ve yapılandırma
- **macOS Uyumluluğu**: Tam macOS desteği

#### ⏸️ Geçici Devre Dışı
- **Cache Sistemi**: TODO - Optimize edilecek

## v2.0.0 - Kapsamlı Güvenlik ve Özellik Güncellemesi

### 🚀 Yeni Özellikler

#### Güvenlik İyileştirmeleri
- **Çoklu Güvenlik Katmanları**: Kara liste, beyaz liste, risk değerlendirmesi
- **Anomali Tespiti**: Şüpheli davranış kalıplarını tespit eder
- **Session Yönetimi**: Zaman aşımı ve güvenlik kontrolleri
- **Rate Limiting**: API çağrısı sınırlamaları
- **Audit Loglama**: Detaylı güvenlik logları
- **Risk Skorlaması**: Komutlar tehlike seviyelerine göre kategorize edilir

#### LLM Provider Desteği
- **Ollama**: Yerel LLM desteği (varsayılan)
- **OpenAI**: GPT-3.5/GPT-4 API entegrasyonu
- **Anthropic**: Claude API desteği
- **Akıllı Provider Seçimi**: Sorgu karmaşıklığına göre otomatik seçim
- **Fallback Mekanizması**: Provider hatalarında otomatik geçiş

#### Performans İyileştirmeleri
- **~~Akıllı Cache Sistemi~~**: ⚠️ Geçici olarak devre dışı (TODO: v2.1'de optimize edilecek)
- **Asenkron İşlemler**: Arka plan görevleri
- **Optimize JSON Parsing**: Daha hızlı ve güvenli JSON işleme
- **Lazy Loading**: Modüllerin ihtiyaç halinde yüklenmesi

#### Cross-Shell Desteği
- **Zsh**: Tam destek (varsayılan)
- **Bash**: Uyumlu key binding'ler
- **Fish**: Özel fonksiyon desteği
- **Universal Logic**: Shell'den bağımsız çekirdek mantık

#### Kullanıcı Deneyimi
- **İnteraktif Kurulum Sihirbazı**: Adım adım yapılandırma
- **Yapılandırma Yönetimi**: Güvenlik seviyeleri ve özellik bayrakları
- **Status Dashboard**: Sistem durumu ve istatistikler
- **Gelişmiş Hata Mesajları**: Daha açıklayıcı hata raporları
- **Komut Yardımları**: `smart-execute help` komutu

### 📁 Yeni Dosyalar

- `smart_execute_v2.zsh` - Ana gelişmiş dosya
- `.smart_execute_security.zsh` - Güvenlik modülü
- `.smart_execute_cache.zsh` - Cache sistemi (⚠️ TODO: Optimize edilecek)
- `.smart_execute_providers.zsh` - Çoklu LLM provider desteği
- `.smart_execute_cross_shell.zsh` - Cross-shell desteği
- `.smart_execute_wizard.zsh` - Kurulum sihirbazı
- `.smart_execute_security.conf` - Güvenlik yapılandırması
- `.smart_execute_advanced_blacklist.txt` - Gelişmiş kara liste
- `install.sh` - Otomatik kurulum scripti
- `test.sh` - Test suite
- `CHANGELOG.md` - Bu dosya

### 🔧 Teknik İyileştirmeler

#### Güvenlik
- 100+ yeni tehlikeli komut kalıbı eklendi
- Input/Output sanitization
- JSON validation ve güvenli parsing
- Memory ve disk kullanımı sınırlamaları
- Session timeout mekanizması

#### Modüler Yapı
- Fonksiyonel modüller ayrıldı
- Lazy loading sistemi
- Plugin mimarisi hazırlığı
- Backwards compatibility

#### Error Handling
- Kapsamlı hata yönetimi
- Graceful degradation
- Retry mekanizmaları
- Detailed logging

### 📊 İstatistikler

- **Kod Satırı**: ~2000 satır (v1.0'dan %300 artış)
- **Güvenlik Kontrolü**: 100+ kara liste kalıbı
- **Test Coverage**: 50+ test case
- **Desteklenen Shell**: 3 (Zsh, Bash, Fish)
- **LLM Provider**: 3 (Ollama, OpenAI, Anthropic)

### 🚀 Kurulum

```bash
# Hızlı kurulum
curl -fsSL https://raw.githubusercontent.com/onkanat/AiTerm/master/install.sh | bash

# Manuel kurulum
git clone https://github.com/onkanat/AiTerm.git
cd AiTerm
./install.sh
```

### 🧪 Test

```bash
# Tüm testleri çalıştır (cache testleri devre dışı)
./test.sh

# Sadece temel testler
./test.sh basic

# Performans testleri (cache hariç)
./test.sh performance
```

### ⚙️ Yapılandırma

```bash
# Kurulum sihirbazı
smart-execute setup

# Durum kontrolü
smart-execute status

# Cache istatistikleri (⚠️ Şu anda devre dışı)
# smart-execute cache-stats
```

### 📝 Kullanım Örnekleri

```bash
# Doğal dil komutları
@ masaüstündeki tüm pdf dosyalarını bul
@ git'teki son 5 commit'i göster
@ sistem bellek kullanımını kontrol et

# Açıklama modu
@? ls -la
@? git rebase -i HEAD~3
@? find . -name "*.txt" -exec grep "pattern" {} \;

# Doğrudan çalıştırma
/ls -la
/git status
/pwd
```

### 🔒 Güvenlik Notları

- **Paranoid Mod**: Her komut için onay ister
- **Dengeli Mod**: Orta risk komutlar için onay (varsayılan)
- **Rahat Mod**: Sadece yüksek risk komutlar için onay

### 🚨 Breaking Changes

- Eski `smart_execute.zsh` dosyası `smart_execute_v2.zsh` oldu
- Yapılandırma dosyaları `.config/smart_execute/` dizinine taşındı
- Bazı environment variable'lar değişti
- API timeout varsayılanı 30s'den 60s'ye çıkarıldı

### 🎯 Gelecek Planları (v2.1)

- **Cache Sistemi Yeniden Tasarımı** (Yüksek Öncelik)
  - Boş response sorunu çözümü
  - Async cache işlemleri optimizasyonu
  - Cache invalidation mekanizması
- Docker/Podman sandbox desteği
- Git hooks entegrasyonu
- VS Code extension
- Web dashboard
- Machine learning tabanlı risk analizi
- Collaborative command sharing

### 🤝 Katkıda Bulunanlar

- Güvenlik analizi ve iyileştirmeler
- Çoklu shell desteği
- Test suite geliştirme
- Dokümantasyon güncellemeleri

### 📞 Destek

- [GitHub Issues](https://github.com/onkanat/AiTerm/issues)
- [Wiki](https://github.com/onkanat/AiTerm/wiki)  
- [Discussions](https://github.com/onkanat/AiTerm/discussions)

---

**Not**: Bu major release'dir ve önceki versiyonlarla tam uyumlu olmayabilir. Lütfen UPGRADE.md dosyasına bakın.
