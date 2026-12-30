# Smart Execute

## ⚠️ ÖNEMLI GÜVENLİK UYARISI / IMPORTANT SECURITY WARNING

**Bu yazılım bir LLM (Büyük Dil Modeli) kullanarak terminal komutları üretir ve çalıştırır. Bu, potansiyel olarak TEHLİKELİ bir işlemdir.**

### RİSKLER:
- ❌ LLM tarafından üretilen komutlar sisteminize zarar verebilir
- ❌ Veri kaybı yaşanabilir 
- ❌ Güvenlik açıkları oluşabilir
- ❌ Sistem dosyaları bozulabilir

### SORUMLULUK REDDİ:
- ⚠️ Bu yazılımı kullanarak **TÜM SORUMLULUĞU ÜZERİNİZE ALIYORSUNUZ**
- ⚠️ Yazarlar hiçbir sorumluluk kabul etmez
- ⚠️ Herhangi bir garanti verilmez
- ⚠️ Kendi riskinizle kullanın

### KULLANIM KOŞULLARI:
- ✅ Komutları çalıştırmadan önce mutlaka kontrol edin
- ✅ Test ortamında deneme yapın
- ✅ Yedeklerinizi alın
- ✅ Bu uyarıları kabul ettiğinizi onaylayın

---

Smart Execute, çoklu shell desteği olan gelişmiş bir akıllı komut yorumlayıcısıdır. Doğal dil girdilerini veya hatalı komutları alır, LLM (Büyük Dil Modeli) aracılığıyla işler ve çalıştırılabilir komutlara dönüştürür. Kapsamlı güvenlik katmanları ve gelişmiş özelliklerle donatılmıştır.

## 🚀 Yeni Özellikler v2.0

### 🔒 Gelişmiş Güvenlik

- **Çok Katmanlı Güvenlik:** Kara liste, beyaz liste, risk değerlendirmesi ve anomali tespiti
- **Risk Skorlaması:** Komutlar tehlike seviyelerine göre kategorize edilir
- **Session Yönetimi:** Oturum zaman aşımı ve güvenlik kontrolleri
- **Rate Limiting:** API çağrılarını sınırlayarak kötüye kullanımı önler
- **Audit Loglama:** Detaylı güvenlik ve kullanım logları
- **Oturum Bütçesi (Budget Guard):** `MAX_CALLS_PER_SESSION=30`, `MAX_WALL_TIME_PER_SESSION=90`, `MAX_COST_PER_SESSION=0` (`0` = sınırsız) ile çağrı/duvar süresi/maliyet sınırı; aşım durumunda temiz `[LimitsExceeded]` çıkışı ve `smart-execute budget` / `budget-reset` yönetimi.
- **Biçim-Hatası Koruması:** API hata zarfları (`{"error": ...}`) veya bozuk JSON artık ham komut olarak sızmaz; `MAX_FORMAT_RETRIES=2` düzeltmeli yeniden deneme ve `MAX_FORMAT_ERRORS=3` ardışık eşikte `/komut` elle yazma önerisi.
- **Maskeli JSONL İz Kaydı (`SMART_EXECUTE_TRACE=1`):** Varsayılan kapalı; etkinleştirildiğinde anahtar/token maskeli istek, yanıt, süre ve token bilgisi `trace.jsonl` (`600` izinli) dosyasına yazılır.
- **API Anahtarı Güvenliği:** API anahtarları kod içinde tutulmaz. Çevre değişkeni (`$GEMINI_API_KEY` vb.) ya da `~/.config/smart_execute/<saglayici>_api_key` (600 izinli) dosyasından okunur; `curl --config` ve `--data-binary @file` ile `argv` (`ps`) dışında gönderilir, prompt, log (`600`) ve audit (`600`) kayıtlarına maskelenmiş yazılır.
- **Fail-Closed & URL Sertleştirmesi (`v2.0.13`):** Etkileşimsiz (`non-TTY`/ajan) oturumlarda otomatik çalıştırma varsayılan kapalıdır (`SMART_EXECUTE_ALLOW_NON_TTY_EXEC=1` ile opt-in); `security.zsh` eksikse sistem fail-closed durur; tüm sağlayıcı ve `model list` çağrıları `--proto '=http,https' --proto-redir '=https' --max-filesize 2097152` ve host-kapsamlı anahtar politikası uygular.

### 🤖 Çoklu LLM Desteği

- **Foolproof JSON Parsing:** LLM'lerden gelen kesik (truncated), eksik veya bozuk JSON yanıtlarını regex tabanlı Perl scripti ile mükemmel şekilde ayrıştırır. "Reasoning" modellerin (örn. qwen3.5:2b) kendi iç düşünme ("thinking") bloklarına gömdüğü JSON nesnelerini bile bulup çıkarır, bu sayede en karmaşık modellerle bile sorunsuz çalışır.
- **Google Gemini (Yeni!):** Google One Pro aboneliği ile **Gemini 3.1 Pro Preview** desteği. En güçlü "Complex" provider.
- **Ollama:** Yerel, ücretsiz LLM desteği. Uzak/LAN Ollama **opsiyoneldir** ve yalnız `OLLAMA_REMOTE_URL` (veya `OLLAMA_REMOTE_HOST`) tanımlıysa fallback zincirine girer — gömülü IP yoktur.
- **OpenAI:** Chat Completions API (`OPENAI_API_KEY` veya `openai_api_key` dosyası; model `OPENAI_MODEL`).
- **Azure OpenAI:** Deployment tabanlı Chat Completions API (`AZURE_OPENAI_ENDPOINT`, `AZURE_OPENAI_DEPLOYMENT`, `AZURE_OPENAI_API_KEY`; `api-key` başlığı).
- **Anthropic:** Messages API (`ANTHROPIC_API_KEY` veya `anthropic_api_key` dosyası; model `ANTHROPIC_MODEL`).
- **Akıllı Provider Seçimi:** Sorgu karmaşıklığına göre otomatik provider seçimi. Basit işler için Ollama, karmaşık işler için Gemini kullanılır.
- **Fallback Mekanizması:** Bir provider başarısız olursa yerel Ollama'ya (ve yapılandırıldıysa uzak Ollama'ya) geçiş; her deneme audit log'a yazılır.

### ⚡ Performans İyileştirmeleri

- **Optimized Parsing:** Gelişmiş JSON işleme (Gemini v1beta desteği dahil) ve hata yönetimi.
- **Smart Network Support:** Yerel ağdaki (LAN) Ollama sunucularını fallback olarak kullanabilme.
- **Provider Optimizasyonu:** Akıllı provider seçimi ve fallback.

### 🔧 Cross-Shell Desteği

- **Zsh:** Tam destek (varsayılan; ZLE widget'ı yalnız gerçek interaktif terminalde bağlanır)
- **Bash:** `bind -x` tabanlı key binding — yalnız bash oturumunda kurulur, zsh'ten source edildiğinde devre dışı
- **Fish:** `aiterm ask` CLI'ı üzerinden köprü (fish fonksiyonları zsh fonksiyonlarını çağıramaz)
- **TTY'siz ortamlar (ajan/CI):** Dosya yine yüklenir; ZLE/bağlama yapılmaz, `aiterm` CLI'ı tam çalışır

### 🎯 Kullanıcı Deneyimi

- **İnteraktif Kurulum:** Adım adım yapılandırma sihirbazı
- **Yapılandırma Yönetimi:** Güvenlik seviyeleri ve özellik bayrakları
- **Status Dashboard:** Sistem durumu ve istatistikler
- **Gelişmiş Hata Mesajları:** Daha açıklayıcı hata raporları

## Temel Özellikler

- **Doğal Dil Komut Anlama:** "Masaüstümdeki tüm metin dosyalarını bul" gibi doğal dil ifadelerini komutlara çevirir
- **Hata Düzeltme:** Yazım hataları olan veya yanlış komutları düzelterek doğru komutu önerir
- **Güvenlik Filtreleri:** Çok katmanlı güvenlik sistemi ile tehlikeli komutları engeller
- **Kullanıcı Onayı:** Risk seviyesine göre kullanıcı onayı ister
- **Özelleştirilebilir:** Tüm ayarlar kullanıcı tarafından yapılandırılabilir
- **Gelişmiş İndikatör Desteği:**
  - `@istek`: Standart modda doğal dil isteği gönderir (Basit işlerde Ollama, karmaşık işlerde Gemini kullanılır). Onay menüsünde `msajan` kuruluysa `[M]` tuşuyla görevi doğrudan çok adımlı ajana devredebilirsiniz.
  - `@?istek`: Bir komutun ne işe yaradığına dair LLM'den açıklama ister
  - `@@istek`: Chat modunda doğal dil isteği gönderir (LLM ile doğrudan sohbet eder).
  - `komut | @@istek`: Komutun çıktısını LLM'e göndererek üzerine sohbet etmenizi sağlar (Örn: `ls -la | @@ bu dosyalar ne işe yarıyor?`).
  - `@!görev`: Çok adımlı görevi opsiyonel `msajan` (`mini-swe-ajan`) ajanına bulunduğunuz dizinde devreder (`BUFFER` + `zle .accept-line` ile gerçek TTY korunur).
  - `komut | @!görev`: Komutun çıktısını (kara liste kontrollü, ilk 4 KB stdout + son 5 satır stderr + çıkış kodu) `msajan` görevine ekler.
  - `/komut`: Komutu LLM'e göndermeden doğrudan çalıştırır

## Kurulum

### Hızlı Kurulum (Önerilen)

1. **Depoyu Klonlayın:**
   ```bash
   git clone https://github.com/onkanat/AiTerm.git
   cd AiTerm
   ```

2. **Otomatik Kurulum Script'ini Çalıştırın:**
   ```bash
   ./scripts/install.sh
   ```

3. **Terminali Yeniden Başlatın:**
   ```bash
   source ~/.zshrc  # veya ~/.bashrc
   ```

4. **Kurulum Sihirbazını Çalıştırın:**
   ```bash
   smart-execute setup
   ```

### Manuel Kurulum

1. **Gerekli Araçları Yükleyin:**
   - Debian/Ubuntu: `sudo apt update && sudo apt install curl jq`
   - Fedora: `sudo dnf install curl jq`
   - macOS (Homebrew): `brew install curl jq`

2. **Ana Dosyayı Yükleyin:**
   ```bash
   source src/core/smart_execute_v2.zsh
   ```

3. **Shell Konfigürasyonunu Güncelleyin:**
   ```bash
   echo "source $(pwd)/src/core/smart_execute_v2.zsh" >> ~/.zshrc
   ```

### Proje Yapısı

```text
AiTerm/
├── src/                          # Ana kaynak kodları
│   ├── core/                     # Çekirdek modüller
│   │   ├── aiterm                # Agent dostu CLI wrapper
│   │   └── smart_execute_v2.zsh  # Ana uygulama
│   ├── modules/                  # Alt modüller
│   │   ├── security.zsh          # Güvenlik modülü
│   │   ├── providers.zsh         # LLM provider'ları, bütçe, biçim koruması ve iz kaydı
│   │   ├── cache.zsh             # Cache sistemi
│   │   ├── cross_shell.zsh       # Cross-shell desteği
│   │   ├── wizard.zsh            # Kurulum sihirbazı
│   │   └── msajan_bridge.zsh     # Opsiyonel msajan (mini-swe-ajan) köprüsü
│   └── experimental/             # Deneysel özellikler
├── config/                       # Konfigürasyon dosyaları
│   ├── security.conf            # Güvenlik, bütçe ve iz ayarları
│   └── blacklist.txt            # Kara liste
├── scripts/                      # Script'ler
│   ├── install.sh               # Kurulum script'i
│   ├── update_install.sh        # Mevcut kurulumu yedekli güncelleme script'i
│   └── test.sh                  # Test suite
├── docs/                         # Dokümantasyon
└── data/                         # Veri dosyaları
```

### Gereklilikler
- Zsh 5.0+ (shell yüzeyi zsh'tir; bash/fish için CLI köprüsü, bkz. Cross-Shell)
- curl, jq, perl
- Ollama (yerel LLM için)
- **API anahtarları (opsiyonel):** `$GEMINI_API_KEY` / `$OPENAI_API_KEY` / `$ANTHROPIC_API_KEY` çevre değişkeni veya sihirbazın yazdığı 600 izinli `~/.config/smart_execute/<saglayici>_api_key` dosyası.

### İlk Yapılandırma
- İlk çalıştırmada yapılandırma dosyaları otomatik oluşturulur
- Gelişmiş kara liste otomatik yüklenir
- Varsayılan güvenlik ayarları uygulanır

## Kullanım

Normalde Zsh'e komut girer gibi komutlarınızı yazın. Ek olarak, Smart Execute aşağıdaki özel sembolleri destekler:

- **`/komut`** : Komut başında `/` varsa, komut LLM'e gönderilmeden doğrudan çalıştırılır.
- **`@istek`** : Komut başında `@` varsa, bu bir doğal dil isteği olarak değerlendirilir ve LLM'e gönderilir.
- **`@?istek`**: Komutun başına `@?` koyarak, LLM'den komut hakkında açıklama talep edebilirsiniz.

### Kullanım Örnekleri

```bash
# Doğal dil komut istekleri
@dosyaları listele (Ollama ile hızlı yanıt)
@masaüstündeki txt dosyalarını bul ve hepsini tek bir pdf yap (Gemini 3.1 Pro ile karmaşık işlem)
@sistem bilgilerini göster

# Komut açıklamaları
@?ls -la
@?git status
@?find . -name "*.txt"

# Doğrudan çalıştırma
/ls -la
/pwd
```

### 🤖 AI Agent ve CLI Kullanımı (`aiterm`)

Interactive shell veya Zsh ZLE widget'larını kullanamayan **AI Agent'lar** ve **otomasyon senaryoları** için `aiterm` (veya `se` kısayolu) komut satırı aracı geliştirilmiştir.

`aiterm` CLI aracı, agent'ların terminal kullanımlarındaki çıktılarını optimize eder, ANSI renk ve kontrol karakterlerini ayıklar ve çıktıları akıllıca kırparak **yoğun context tüketimini ve API maliyetlerini engeller.**

#### Komut Yapısı:
```bash
aiterm <subcommand> [options] [arguments]
```

#### CLI Komutları:
1. **`aiterm run [options] "<command>"`**: Belirtilen terminal komutunu çalıştırır ve çıktısını agent dostu bir biçime getirir.
   - `-l, --max-lines <n>`: Maksimum satır sayısı (Varsayılan: `200`).
   - `-b, --max-bytes <n>`: Maksimum byte sınırı (Varsayılan: `10000`).
   - `-f, --format <raw|markdown|json>`: Çıktı formatı (Varsayılan: `markdown`).
   - `-s, --summary`: Komut çıktısını LLM kullanarak özetler.
   - `-n, --no-strip`: ANSI renk kodlarının temizlenmesini kapatır.
2. **`aiterm run "npm install"`**: Örnek wrapper kullanımı.
   - **`aiterm run -- <komut> <arg...>`**: Argümanlar olduğu gibi (eval'siz) çalıştırılır; tırnak/boşluk içeren argümanlar için bunu kullanın.
3. **`aiterm ask "<prompt>"`** (veya `aiterm "<prompt>"`): Doğal dil ile komut önerisi ister.
4. **`aiterm explain "<command>"`**: Belirtilen komutun ne işe yaradığını açıklar.
5. **`aiterm model [show|list|<model>|<sağlayıcı> [<model> [url]]]`**: Aktif LLM sağlayıcısını, model adını ve isteğe bağlı uç nokta URL'sini tek komutla görüntüler/değiştirir (`smart-execute model` ile aynı).
6. **`aiterm howto [shell|model|cli|debug|security]`** ve **`aiterm help [konu]`**: Gruplanmış yardım ve pratik kullanım rehberini çevrimdışı gösterir.
7. **`aiterm agent "<görev>"`** / **`aiterm agent status|check|sessions`** / **`aiterm onay`**: Opsiyonel `msajan` (`mini-swe-ajan`) köprüsü; görevleri bulunduğunuz `$PWD` dizininde çalıştırır (`MSAJAN_BIN` ve `MSAJAN_DEFAULT_FLAGS` ile yapılandırılır).
8. **`aiterm status` / `setup` / `logs` / `audit` / `budget` / `budget-reset` / `trace` / `cache-*`**: Yapılandırma, bütçe, iz ve önbellek yönetimi araçları.
   - `status`, `model`, `howto`, `help`, `setup`, `logs`, `audit`, `budget`, `budget-reset`, `trace`, `cache-stats`, `cache-prune`, `cache-invalidate`, `cache-clear`, `ask`, `explain` TTY olmayan ortamlarda (ajan, CI, pipe) da çalışır.
   - İnteraktif Zsh onayında `[E]` Çalıştır, `[D]` Düzenle, `[A]` Açıkla (çalıştırmadan önce komutu LLM'e açıklatıp onaya döner) ve risk rozeti (`Düşük`/`Orta`/`Yüksek`) sunulur; tüm çıktılar `NO_COLOR` çevre değişkenine ve non-TTY spinner korumasına uyar.

#### Akıllı Çıktı Kırpma (Context Saving):
Eğer bir komutun çıktısı limitleri aşarsa, `aiterm run` çıktıyı ortasından kırpar. Ancak kırpılan kısımda hata (`Error`, `Exception`, `Failed` vb.) olup olmadığını kontrol eder. Eğer hata satırları bulunursa bunları özel bir başlık altında (`⚠️ Omitted Output Error Highlights:`) koruyarak çıktıya ekler. Böylece agent hem çıktının başlangıç/bitiş bağlamını görür hem de hata detayını kaçırmaz.

#### Otomatik Sarma (Auto-Wrap):
`AITERM_AUTO_WRAP=true` çevre değişkeni tanımlandığında, yüksek çıktı üreten komutlar (`npm`, `cargo`, `pip`, `make` vb.) otomatik olarak `aiterm run` filtresinden geçirilerek çalıştırılır. Sarmalanacak araç listesi `AITERM_AUTO_WRAP_COMMANDS` ile değiştirilebilir. **`git` bilinçli olarak hariçtir**: git komutları çıktı ayrıştırması için kullanılır ve alias'landığında `git commit -m "..."` tırnakları bozulur. `git status`, `pwd`, `ls` gibi bilgi komutları da bypass listesiyle ham çalışır.

#### OpenAI uyumlu uçlar (yerel/LAN model sunucusu):
`OPENAI_BASE_URL` verilirse OpenAI sağlayıcısı bu adrese gider — Ollama'nın `/v1` ucu, LM Studio, llama.cpp server, Azure veya ağdaki başka bir makine olabilir:

```bash
# Örnek: ağdaki bir makinenin Ollama /v1 ucu (ECE_PC)
export OPENAI_BASE_URL="http://ece_pc.local:11434/v1"
export OPENAI_MODEL="gemma4:12b-it-qat"
export OPENAI_API_KEY=dummy          # Ollama anahtar istemez, boş olmamalı
export SMART_EXECUTE_CURL_OPTS="--ipv4"   # mDNS IPv6 link-local yavaşlığını atla
aiterm ask "masaüstündeki txt dosyalarını bul"
```

- `response_format: json_object` yalnız gerçek `api.openai.com` ucunda varsayılan; uyumlu uçlarda `OPENAI_JSON_MODE=true` ile açıkça istenir.
- Yapılandırmada seçilen `LLM_PROVIDER` artık **önceliklidir** (eskiden basit sorgular sessizce yerel Ollama'ya düşürülüyordu). Karmaşıklığa göre otomatik seçim için `SMART_EXECUTE_AUTO_PROVIDER=true`.
- Kurulumu repodan tazelemek için: `./scripts/update_install.sh` (yedek alır, dosyaları kopyalar, `aiterm` CLI'ı doğrular).

#### Oturum Bütçesi, Biçim Koruması ve İz Kaydı:

| Parametre | Varsayılan | Açıklama |
| --- | --- | --- |
| `MAX_CALLS_PER_SESSION` | `30` | Oturum başına azami LLM çağrı sayısı (`0` = sınırsız) |
| `MAX_WALL_TIME_PER_SESSION` | `90` | Oturum toplam LLM duvar süresi sınırı (saniye, `0` = sınırsız) |
| `MAX_COST_PER_SESSION` | `0` | Tahmini USD maliyet sınırı (`0` = sınırsız; `LLM_INPUT_COST_PER_1M` / `LLM_OUTPUT_COST_PER_1M` ile özelleştirilebilir) |
| `MAX_FORMAT_RETRIES` | `2` | Bozuk JSON yanıtında aynı sağlayıcıya düzeltme yönergesiyle yeniden deneme sayısı |
| `MAX_FORMAT_ERRORS` | `3` | Ardışık biçim hatası eşiği; aşılınca `/komut` elle yazma önerisiyle durur |
| `OLLAMA_API_MODE` | `chat` | `chat` (`/api/chat`, `system`/`user` ayrı → KV prefix cache) veya `generate` |
| `OLLAMA_THINK` | `false` | Ollama düşünme modu (`false`, `true` veya `auto`) |
| `OLLAMA_JSON_SCHEMA` | `true` | Ollama'da mod bazlı katı JSON şeması (`required: [mode]`) gönderir |
| `SMART_EXECUTE_TRACE` | `0` | `1` veya `true` iken anahtar maskeli JSONL iz kaydını açar |
| `SMART_EXECUTE_TRACE_FILE` | `""` | İz dosyası yolu (boşsa `$SMART_EXECUTE_CONFIG_DIR/trace.jsonl`) |

```bash
# Tek seferlik maskeli JSONL iz kaydıyla sorgu çalıştır
SMART_EXECUTE_TRACE=1 aiterm ask "son 24 saatte değişen .zsh dosyalarını bul"

# Oturum bütçesini görüntüle, sıfırla ve son iz kayıtlarını incele
aiterm budget
aiterm budget-reset
aiterm trace
aiterm cache-prune
aiterm cache-invalidate "son 10 log satırını göster"
```

#### Azure OpenAI Kullanımı:

```bash
export LLM_PROVIDER="azure"
export AZURE_OPENAI_ENDPOINT="https://my-resource.openai.azure.com"
export AZURE_OPENAI_DEPLOYMENT="gpt-4o-mini"
# AZURE_OPENAI_MODEL="gpt-4o-mini"          # Opsiyonel maliyet tahmini modeli
export AZURE_OPENAI_API_KEY="your-azure-key"   # veya ~/.config/smart_execute/azure_api_key (600)
aiterm ask "son 10 log satırını göster"
```

#### Opsiyonel `msajan` (`mini-swe-ajan`) Köprüsü:

İki proje tamamen bağımsızdır: `msajan` kurulu değilse AiTerm normal şekilde çalışır; `msajan` da AiTerm'e ihtiyaç duymaz. Köprü yalnızca çalıştırılabilir ikili bulunduğunda (`MSAJAN_BIN` → `PATH` içindeki `msajan` → `~/Git/mini-swe-ajan/bin/msajan`) devreye girer.

```bash
# Kabuktan doğrudan çok adımlı göreve geçiş (gerçek TTY korunur)
@!testleri koş ve başarısız olan testi incele
pytest | @!bu hatanın kök nedenini bul ve düzelt

# CLI üzerinden
aiterm agent "depo yapısını özetle"
aiterm agent --no-izle --uc local-107 "hata ayıkla"
aiterm agent status --json
aiterm onay
```

| Parametre | Varsayılan | Açıklama |
| --- | --- | --- |
| `MSAJAN_BIN` | `""` | Açık `msajan` yürütülebilir yolu (tanımlıysa yalnız bu yol kabul edilir) |
| `MSAJAN_DEFAULT_FLAGS` | `--izle` | `msajan run` çağrısına eklenen varsayılan bayraklar (`--no-izle` ile atlanır) |
| `MSAJAN_ALLOW_NESTED` | `0` | `MSAJAN_SESSION` tanımlı iken iç içe `msajan` çalıştırmaya izin verir |

#### `qwen35-ajan` (v29) Yerel Kurulumu:

```bash
# GGUF dosyasını (onkanat/qwen35-ajan, v29) indirdikten sonra:
ollama create qwen35-ajan-aiterm -f config/Modelfile.qwen35-ajan
LLM_MODEL="qwen35-ajan-aiterm" aiterm ask "masaüstündeki pdf dosyalarını bul"
```

---

Diğer tüm komutlar normal şekilde çalıştırılır. LLM'e göndermek için `@` veya `@?` öneklerini kullanın.

## Güvenlik Tedbirleri

Smart Execute, kullanıcıların sistemlerini yanlışlıkla veya kötü niyetli komutlarla tehlikeye atmalarını önlemek için çeşitli güvenlik katmanları içerir:

1.  **Kara Liste (`blacklist.txt`):** Bu dosya, tehlikeli olduğu bilinen komut kalıplarını (regex olarak) içerir. Bir komut bu kalıplardan biriyle eşleşirse, çalıştırılması derhal engellenir. Varsayılan kara liste, `rm -rf /`, `dd` komutları gibi yaygın tehlikeli işlemleri içerir. Kullanıcılar bu listeyi kendi ihtiyaçlarına göre düzenleyebilirler.

2.  **Beyaz Liste (`whitelist.txt`):** Bu dosya, her zaman güvenli kabul edilen ve LLM'e gönderilmesine gerek olmayan komutları içerir. Bu, `ls`, `cd`, `pwd` gibi sık kullanılan basit komutlar için kullanışlıdır. Beyaz listedeki komutlar doğrudan çalıştırılır.

3.  **LLM Tehlike Algılaması:** LLM'e, tehlikeli bir komut üretmesi istendiğinde "DANGER" kelimesini döndürmesi talimatı verilmiştir. Eğer LLM bu yanıtı verirse veya LLM'in ürettiği komut kara listeyle eşleşirse, komut engellenir.

4.  **Kullanıcı Onayı:** LLM tarafından bir komut değişikliği önerildiğinde, bu komut otomatik olarak çalıştırılmaz. Bunun yerine, kullanıcıya önerilen komut gösterilir ve çalıştırmak, düzenlemek veya iptal etmek için bir seçenek sunulur. Bu, kullanıcının her zaman son sözü söylemesini sağlar.

5.  **ZLE Widget Kullanımı:** Kod, komutları doğrudan `exec` veya `eval` ile çalıştırmak yerine Zsh Line Editor (ZLE) widget'larını kullanır. `smart_accept_line` widget'ı, Enter tuşunun varsayılan davranışını üzerine yazar. Komutlar, `zle .accept-line` aracılığıyla Zsh tarafından güvenli bir şekilde işlenir. Bu, tırnaklama ve özel karakterlerle ilgili many potansiyel sorunu önler ve `exec` kullanımının getirdiği terminalin kapanması gibi sorunları ortadan kaldırır.

6. **İndikatörlerin Etkisi:** Kullanıcı, komutun başına özel semboller ekleyerek (örneğin `@` veya `/`), komutun nasıl işlendiğini doğrudan kontrol edebilir. Bu özellik, hem esneklik hem de öngörülebilirlik sağlar.

7. **API Anahtarı Güvenliği:** API anahtarları kod içinde saklanmaz. Çevre değişkenleri (`$GEMINI_API_KEY`, `$OPENAI_API_KEY`, `$ANTHROPIC_API_KEY`) veya `~/.config/smart_execute/<saglayici>_api_key` (600) dosyası okunur; yapılandırma dosyasına, prompt'a, log'a ve audit kaydına yazılmaz. Gemini anahtarı URL sorgu dizesinde değil `x-goog-api-key` başlığında gönderilir.

**Önemli Güvenlik Notları:**

*   **LLM Güvenilirliği:** LLM'ler güçlü araçlar olsalar da, her zaman mükemmel veya tamamen güvenli çıktılar üretmeyebilirler. Smart Execute, LLM çıktılarını filtrelemek için mekanizmalar içerse de, kullanıcıların özellikle karmaşık veya sistem düzeyinde değişiklik yapan komut önerilerini dikkatlice incelemesi önerilir.
*   **Kara Liste Bakımı:** Kara listenin etkinliği, içerdiği kalıpların güncelliğine ve kapsamlılığına bağlıdır. Kullanıcıların, kendi kullanım senaryolarına göre bu listeyi gözden geçirmeleri ve gerekirse güncellemeleri önemlidir.
*   **Yapılandırma Dosyaları:** `~/.config/smart_execute/` dizinindeki yapılandırma dosyalarının (özellikle `blacklist.txt`) yetkisiz erişime karşı korunması önemlidir.
*   **Sorumluluk:** Bu araç, komut satırı deneyimini geliştirmek ve bazı riskleri azaltmak için tasarlanmıştır, ancak nihai olarak çalıştırılan komutların sorumluluğu kullanıcıya aittir.

Projenin geliştirilmesi sırasında güvenlik her zaman öncelikli bir konu olmuştur ve kullanıcıların da bu araçları dikkatli ve bilinçli bir şekilde kullanmaları teşvik edilir.

## Test Etme

```bash
# Tüm testleri çalıştır
./scripts/test.sh

# Sadece temel testler
./scripts/test.sh basic

# Performans testleri
./scripts/test.sh performance
```

## Geliştirme

### Geliştirici Modu
```bash
# Geliştirme için doğrudan yükle
source src/core/smart_execute_v2.zsh

# Deneysel özellikleri test et
source src/experimental/enhanced_prompts.zsh
```

### Modüler Yapı
- **src/core/**: Ana uygulama mantığı
- **src/modules/**: Ayrıştırılmış modüller
- **src/experimental/**: Deneysel özellikler
- **config/**: Konfigürasyon dosyaları
- **scripts/**: Yardımcı script'ler

Daha fazla bilgi için [docs/AGENTS.md](docs/AGENTS.md) dosyasına bakın.

## Lisans ve Sorumluluk Reddi

Bu proje MIT lisansı altında lisanslanmıştır. Detaylar için [LICENSE](LICENSE) dosyasına bakın.

### MIT License Özeti:
- ✅ Ticari kullanım izni
- ✅ Değiştirme izni  
- ✅ Dağıtım izni
- ✅ Özel kullanım izni
- ❌ Garanti yok
- ❌ Sorumluluk yok

**ÖNEMLI:** Bu yazılım "OLDUĞU GİBİ" sağlanır ve yazarlar hiçbir garanti vermez. Yazarlar, bu yazılımın kullanımından doğabilecek hiçbir zarar için sorumlu tutulamaz.

### Katkı ve Destek

Bu açık kaynak bir projedir. Katkılarınızı memnuniyetle karşılarız, ancak:
- Hiçbir garanti verilmez
- Teknik destek zorunluluğu yoktur  
- Yazarlar hiçbir sorumluluk kabul etmez
- Kullanım tamamen kendi riskinizedir

**Son Uyarı:** Bu araç güçlü ve potansiyel olarak tehlikelidir. Sadece deneyimli kullanıcılar tarafından, dikkatli bir şekilde kullanılmalıdır.

## 🚧 Yol Haritası ve Gelecek Geliştirmeler

Aşağıdaki liste yalnızca kod tabanında **henüz uygulanmamış** kalemleri içerir (önbellek anahtarlama/temizlik, `[A] Açıkla` önizleme, `NO_COLOR`/non-TTY koruma, oturum bütçesi, biçim-hatası eşiği, maskeli JSONL iz kaydı, Azure OpenAI desteği ve `qwen35-ajan` / Ollama `/api/chat` uyumu tamamlandı):

### Orta Öncelik
- **Kurulum Sihirbazı Genişletme:** `smart-execute setup` akışına Azure OpenAI ve `OPENAI_BASE_URL` seçeneklerinin eklenmesi.
- **Bash/Fish Özellik Eşitliği:** `cross_shell.zsh` altında bash/fish oturumları için `[A] Açıkla` ve risk rozeti önizleme paritesi.

### Araştırma Aşamasında
- **Gelişmiş Güvenlik:**
  - Davranışsal/anomali sezgisel kurallarının genişletilmesi
  - Smart sandboxing (`config/security.conf` içindeki `ENABLE_SANDBOX` bayrağının `docker`/`chroot` yürütücü katmanına bağlanması)

## Lisans
