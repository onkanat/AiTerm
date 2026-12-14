# AiTerm Güvenlik Politikası

AiTerm, sisteminizde doğrudan shell komutları çalıştıran bir yapay zeka asistanı olduğu için güvenlik en büyük önceliğimizdir.

## Çok Katmanlı Güvenlik Mimarisi

### 1. Komut Analizi ve Risk Skorlaması
AiTerm, kullanıcının girdiği istemleri ve LLM'den gelen komutları çalıştırmadan önce analiz eder.
- **Whitelist (Beyaz Liste):** Zararsız komutlar (`ls`, `echo`, `pwd`) doğrudan çalıştırılabilir.
- **Blacklist (Kara Liste):** Sistem için tehlikeli olan komutlar (`rm -rf /`, `dd`, `mkfs`) engellenir veya çok sıkı uyarı mekanizmalarına tabi tutulur.
- **Anomaly Detection:** Anormal veya olağandışı komut zincirleri, potansiyel tehlike olarak işaretlenir.

### 2. Akıllı LLM Yanıt Doğrulama (Foolproof JSON Parser)
LLM (Büyük Dil Modeli) çıktıları doğası gereği manipüle edilebilir veya hatalı olabilir (Halüsinasyon).
AiTerm v2.0 ile birlikte:
- LLM'den gelen JSON yanıtları, **Perl tabanlı gelişmiş bir Regex katmanından** geçirilir.
- Model, kötü niyetli komutları veya bozuk JSON dizilerini "thinking" (düşünme) bloklarının arasına saklamaya çalışsa veya token limiti nedeniyle yanıt yarım kalsa bile; sistem **hedef komutu güvenli bir şekilde ayrıştırır**.
- Bu sayede Terminal ekranına asla ham ve tehlikeli olabilecek ayrıştırılamamış çıktılar basılmaz.
- Sağlayıcı API hata zarfları (`{"error": ...}`) veya JSON alanı çıkarılamayan bozuk yanıtlar açıkça reddedilir (asla komut gibi yukarı sızmaz); `MAX_FORMAT_RETRIES=2` ile sınırlı düzeltmeli yeniden deneme ve `MAX_FORMAT_ERRORS=3` ardışık eşiğinde durdurma uygulanır.

### 3. Kullanıcı Onayı
AiTerm interaktif terminalde hiçbir komutu **onaysız** çalıştırmaz: LLM'in önerdiği komut önce yazılır, çalıştırmak için `E` (Execute) onayı istenir.
- Onay davranışı ortama göre değişir ve bu **bilinçli** bir tasarım kararıdır:
  - **Gerçek terminal (TTY):** `Çalıştır [E] / Düzenle [D] / İptal` sorulur.
  - **TTY olmayan ortam / ajan kabuğu:** Onay sorulamadığı için komut yazılır ve yürütülür; bu yol audit log'a `NON_TTY_CONFIRM_BYPASS` / `AGENT_CONFIRM_BYPASS` olarak kaydedilir.
- Bu davranışı sıkılaştırmak için `SECURITY_LEVEL` ve `MAX_RISK_SCORE` ayarları kullanılabilir; yüksek riskli komutlar (eşik üstü) `CONFIRM` yazılmadan reddedilir.

### 4. Oturum Bütçesi ve Maskeli İz Kaydı
- **Bütçe Üçlüsü:** `MAX_CALLS_PER_SESSION`, `MAX_WALL_TIME_PER_SESSION` ve `MAX_COST_PER_SESSION` sınırları oturum bazlı `.session_state_<id>` dosyasında (`600` izinli) izlenir; aşım durumunda `[LimitsExceeded]` ile çağrılar durdurulur.
- **Maskeli JSONL İz Kaydı (`SMART_EXECUTE_TRACE=1`):** Varsayılan olarak kapalıdır. Açıldığında `trace.jsonl` (`600` izinli) dosyasına yazılmadan önce `_mask_secrets` ile API anahtarları (`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `sk-*`, `AIza*`, `ghp_*`, `xox*-`) ve `Bearer` token'lar maskelenir.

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
