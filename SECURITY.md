# AiTerm Güvenlik Politikası

AiTerm, sisteminizde doğrudan shell komutları çalıştıran bir yapay zeka asistanı olduğu için güvenlik en büyük önceliğimizdir.

## Çok Katmanlı Güvenlik Mimarisi

### 1. Komut Analizi ve Risk Skorlaması
AiTerm, kullanıcının girdiği istemleri ve LLM'den gelen komutları çalıştırmadan önce analiz eder.
- **Whitelist (Beyaz Liste):** Zararsız komutlar (`ls`, `echo`, `pwd`) doğrudan çalıştırılabilir.
- **Blacklist (Kara Liste):** Sistem için tehlikeli olan komutlar (`rm -rf /`, `dd`, `mkfs`) engellenir veya çok sıkı uyarı mekanizmalarına tabi tutulur.
- **Anomaly Detection:** Anormal veya olağandışı komut zincirleri, potansiyel tehlike olarak işaretlenir.

### 2. Akıllı LLM Yanıt Doğrulama & Terminal Sanitizasyonu
LLM (Büyük Dil Modeli) çıktıları doğası gereği manipüle edilebilir veya hatalı olabilir.
AiTerm v2.0.13 ile birlikte:
- LLM'den gelen geçerli JSON yanıtları `LC_ALL=C jq` ile katı mod kontrolüyle ayrıştırılır (`explanation` modunda `.command` reddedilir).
- `command` modunda kesik/kapanmamış JSON çıkarımı kapalıdır (yarım komut yürütülmez); Perl yedek yolu yalnız tam kapanmış dizeleri çözer ve kontrol karakterlerini temizler.
- `_sanitize_output` backtick, ANSI CSI/OSC, C1/NUL/`\r` karakterlerini temizler; `command` modunda çok satırlı çıktıyı engeller.
- Sağlayıcı API hata zarfları (`{"error": ...}`) veya bozuk yanıtlar reddedilir; `MAX_FORMAT_RETRIES=2` ve `MAX_FORMAT_ERRORS=3` sınırları uygulanır.

### 3. Kullanıcı Onayı (Fail-Closed)
AiTerm interaktif terminalde hiçbir komutu **onaysız** çalıştırmaz: LLM'in önerdiği komut kontrol karakterlerinden arındırılmış hâlde yazılır, çalıştırmak için `E` (Execute) onayı istenir.
- **Gerçek terminal (TTY):** `Çalıştır [E] / Düzenle [D] / Açıkla [A] / msajan [M] / İptal` sorulur; eşik üstü (`MAX_RISK_SCORE`; `SECURITY_LEVEL=1` için `1`) komutlar `CONFIRM` yazılmadan reddedilir.
- **TTY olmayan ortam / ajan kabuğu:** **Varsayılan fail-closed** reddedilir (`NON_TTY_CONFIRM_BLOCKED` / `NON_TTY_BLOCKED`). Otomasyon için açık `SMART_EXECUTE_ALLOW_NON_TTY_EXEC=1` gerekir; yüksek risk eşiği yine korunur.
- **`security.zsh` eksikse:** Sistem fail-closed kapanır ve `command` modunda yanıt üretmez.
- **`aiterm ask` ve borular (`| @@`, `| @!`):** `aiterm ask` girdi/çıktı kara liste ve `DANGER` engeline tabidir; boru ön komutları `_confirm_execution` ve özel `mktemp -d` (`700`) diziniyle çalışır.

### 4. API Anahtarı, Ağ Güvenliği, Oturum Bütçesi ve Maskeli İz Kaydı
- **Anahtar Gizliliği:** Tüm sağlayıcı istekleri `curl --config` ve `--data-binary @file` (`700` dizin / `600` dosya) üzerinden gider; API anahtarları ve prompt'lar `argv` (`ps`) içinde görünmez. Azure `OPENAI_API_KEY` fallback'i yoktur; `aiterm model list <url>` ve `_call_openai` gerçek anahtarı yalnızca resmi HTTPS veya yapılandırılmış HTTPS/loopback ucuna gönderir.
- **URL ve Taşıma Sertleştirmesi:** `_validate_http_url`, `_validate_url_segment`, `_safe_curl_opts`, `--proto '=http,https'`, `--proto-redir '=https'`, `--connect-timeout 5` ve `--max-filesize 2097152` zorunludur.
- **Log & Önbellek İzinleri:** `log.txt`, `audit.log`, `trace.jsonl`, `.session_state_*` ve önbellek girdileri `600` izinli (dizinler `700`), `_mask_secrets` ile maskeli ve tek satır olarak yazılır.
- **Bütçe Üçlüsü:** `MAX_CALLS_PER_SESSION`, `MAX_WALL_TIME_PER_SESSION` ve `MAX_COST_PER_SESSION` sınırları oturum bazlı `.session_state_<id>` dosyasında (`SMART_EXECUTE_SESSION_ID` regex doğrulamalı) izlenir; aşım durumunda `[LimitsExceeded]` ile çağrılar durdurulur.
- **Opsiyonel `msajan` Köprüsü:** `msajan_bridge.zsh` görev öncesi `--`, `MSAJAN_DEFAULT_FLAGS` beyaz-listesi, `MSAJAN_SESSION` iç içe engel ve ikili sahiplik/izin (`g-w,o-w`) doğrulaması uygular.

## Kara Liste Bakımı ve Kurulum
Kara liste (`config/blacklist.txt`, PCRE kalıpları) çalışma anında `~/.config/smart_execute/blacklist.txt` dosyasına kopyalanır. Kurulum düzeni (`~/.smart_execute/`) dahil tüm yerleşimlerde kaynak dosya bulunur; dosya bulunamazsa kara liste **boş kalır** ve yalnız yerleşik `case` kalıpları korur. Kurulumdan sonra `smart-execute status` ve bir `pkexec` denemesiyle listenin yüklendiğini doğrulayın.

---

## Güvenlik Zafiyeti Bildirimi
Eğer AiTerm'in güvenlik modelini aşan bir zafiyet bulursanız (örneğin kara listedeki bir komutun LLM manipülasyonu ile çalıştırılması) lütfen sorunu doğrudan GitHub "Issues" bölümünden **[SECURITY]** etiketi ile bildirin. Zafiyetler öncelikli olarak değerlendirilip yamalanacaktır.

## Desteklenen Sürümler

| Versiyon | Güvenlik Güncellemesi |
| ------- | ------------------ |
| 2.0.x   | :white_check_mark: (Aktif Geliştirme) |
| 1.0.x   | :x: (Desteklenmiyor) |
