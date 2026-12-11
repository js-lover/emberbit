# Emberbit

<img src="Resources/AppIcon-1024.png" width="128" alt="Emberbit uygulama simgesi">

**MacBook çentiğinde yaşayan, Claude Code'un ne yaptığını gösteren piksel bir kor ruhu. Pencere değiştirmeden onay ver, soruları cevapla, yanıt yaz.**

English: [README.md](README.md)

![Emberbit çentikte](docs/images/hero.png)

Native macOS uygulaması (SwiftUI + AppKit). Çentikte Dynamic Island gibi durur; çentiksiz Mac'lerde menü çubuğunun ortasında. Claude Code oturumlarını hook'lar üzerinden canlı izler. Her şey yerelde çalışır: hesap yok, telemetri yok.

## Demo

https://github.com/user-attachments/assets/4e1df807-9921-4e30-a779-c91396b772ae

## Özellikler

### Canlı ilerleme
- **Kompakt ada:** solda animasyonlu Emberbit + plan ilerlemesi (`2/5`) ya da süre; sağda titreşen piksel kıvılcım, ocak/demirci temalı fiiller (*Közleniyor…, Dövülüyor…*) ve birden fazla ajan çalışırken renkli mikro nabız noktaları. Onay / bekleme / bitti durumlarında kısa etiket.
- **Genişletilmiş ada** (üzerine gel ya da ⌥⌘C): proje, ne yaptığı, süre, adım sayısı, bağlam doluluğu, plan (TodoWrite / TaskCreate), son adımlar; onay/soru kartı beklerken dikkati dağıtan ikincil kartları gizleyen odak modu.
- **Bitince:** genişletilebilir Markdown özet kartı, kısa sohbet geçmişi ve tek tıkla panoya kopyalama.
- **Alt ajanlar:** çalışırken maskotun altında mini Emberbit'ler.
- Esc ile kesilen görevi algılar, çalışan terminal oturumlarını çentikten doğrudan durdurabilir ve kapatılan Terminal/iTerm sekmelerini otomatik temizler.

### Çentikten onay ve cevap
- **İzin kartları:** İzin ver / Hep izin ver / Reddet / Terminal. Düzenlemelerde kırmızı-yeşil **diff önizlemesi**.
- **Sorular** (`AskUserQuestion`): seçenekler çentikte tıklanabilir, cevap doğrudan Claude'a gider.
- **Akıllı yönlendirme:** o oturumun sekmesine bakıyorsan izin terminalde sorulur; sonradan o sekmeye geçersen bekleyen kart terminale taşınır.
- Kısayollar: ⌥⌘↩ izin, ⌥⌘⌫ ret.

### Yanıtlar ve yeni sohbet
- **Hızlı cevap:** Claude seni beklerken (ya da çalışırken, sıraya) çentikten yaz; metin doğru terminal sekmesine gider ve gönderilir.
- **Görsel ekleme:** ⌘V, sürükle-bırak ya da 📎. Görseller PNG olarak önbelleğe kaydedilip mesaja dosya yolu olarak eklenir.
- **Yeni sohbet:** istem, proje klasörü ve kurulu CLI ajanını (`Claude`, `Codex`, `Gemini`) seç; yeni bir Terminal ya da iTerm2 penceresinde başlar (en son hangisini kullandıysan).

### Birden fazla oturum
- Ajan renk noktalı, yatay kaydırılabilir ve hover `×` ile kapatılabilir oturum sekmeleri; üst çubukta tek tık sessize alma (DND) ve `…` hızlı menüsü (1 saat sustur, boşta sekmeleri temizle, İstatistikler, Ayarlar). ⌥⌘] / ⌥⌘[ ile geç.
- **Uygulamayı aç** (⌥⌘T): tam o terminal sekmesi/paneli ya da masaüstü uygulaması (Antigravity, VS Code, Cursor…) öne gelir.

### Desteklenen terminaller

| Terminal | Sekmeye odak | Çentikten cevap | Not |
|---|---|---|---|
| Terminal.app | ✓ | ✓ | AppleScript |
| iTerm2 | ✓ | ✓ | AppleScript |
| tmux | ✓ | ✓ | `tmux` CLI, herhangi bir terminalde |
| kitty | ✓ | ✓ | `kitty.conf`: `allow_remote_control yes`, `listen_on unix:/tmp/kitty` |
| WezTerm | ✓ | ✓ | `wezterm cli` |
| Ghostty | ✓ | ✓ | Ghostty 1.3+ AppleScript; ekran okunamaz |
| Warp | yalnızca uygulama | — | tmux içindeyse tmux kullanılır |

Diğerleri (Claude Desktop, VS Code…) uygulama olarak öne getirilir.

### Diğer ajanlar
- **Codex CLI**, **Gemini CLI** ve **Antigravity** (Masaüstü / IDE / CLI): Ayarlar → Diğer ajanlar (`~/.codex/hooks.json`, `~/.gemini/settings.json`, `~/.gemini/config/hooks.json`; ilk yazmadan önce `.emberbit.bak` yedeği).
- Codex'te kurulumdan sonra Codex içinde `/hooks` ile onayla. Gemini ve Antigravity yalnızca durum gösterir; onaylar kendi uygulamasında kalır.

### Plan limitleri (isteğe bağlı)
- 5 saatlik / 7 günlük kullanım yüzdesi adanın üst çubuğunda; üzerine gelince sıfırlanma zamanı.
- Varsayılan kapalı. Açıksa Claude Code'un Keychain'deki girişi `/usr/bin/security` ile okunur, yalnızca `api.anthropic.com/api/oauth/usage` adresine gönderilir, saklanmaz. **Resmî olmayan, belgelenmemiş uç nokta; her an değişebilir.**

### Telefona bildirim (ntfy)
- İzin istekleri, sorular ve biten görevler [ntfy](https://ntfy.sh) (ntfy.sh ya da kendi sunucun) üzerinden telefona.
- Tahmin edilemez bir konu (`emberbit-…`) üretilir; ntfy uygulamasında abone ol ve gizli tut.
- Varsayılan olarak yalnızca uzaktayken (ekran kilitli/uykuda ya da 1/3/5/10 dk hareketsiz). "Komut detayını gönderme" ile yalnızca proje ve araç adı gider.

### Otomatik onay ("YOLO listesi")
- Claude Code izin kurallarına benzer: `Read`, `Bash(git status*)`, `Edit(src/**)`, `WebFetch(domain:example.com)`. Hazır listeler: Salt-okur araçlar, git okuma, Listeleme.
- **Güvenlik kuralları:** `Bash(...)` kuralları `;`, `&&`, `||`, `|`, backtick, `$(`, `>`, `<` ya da satır sonu içeren komutlarla asla eşleşmez. Sorular ve plan onayı hiçbir zaman otomatik onaylanmaz. Otomatik onaylananlar oturum satırında görünür.

### Sessizlik
- **Akıllı susturma:** o oturumun sekmesi öndeyse ses/bildirim yok.
- Ekran kilitliyken ses yok; **sessiz saatler** (ada çalışmaya devam eder).
- Ada görünmezken (ya da her zaman) macOS bildirimi.
- **Değiştirilebilir kısayollar** (Ayarlar → Kısayollar; ⌘/⌥/⌃ şart, Esc iptal, çakışma uyarısı).
- Düşük CPU: ekran kilitli/uykudayken animasyonlar durur; boştaki maskot yarı kare hızında.

### İstatistik ve tahmini token maliyeti
- İstatistik penceresi (⌘I): günlük görev, çalışma süresi, onay/ret, en çok kullanılan araçlar, projeler.
- Bugünün ve son 7 günün token kullanımı, API liste fiyatıyla **tahmini** maliyet (abonelikte token başına ödeme yok). Veriler yalnızca bu Mac'te.

### Dil ve güncellemeler
- İngilizce / Türkçe arayüz: Ayarlar'ın en üstünden ya da `defaults write io.github.js-lover.emberbit appLanguage tr`.
- **Sparkle 2** ile otomatik güncelleme (EdDSA imzalı); `Info.plist`'te `SUFeedURL` / `SUPublicEDKey` boşken tamamen kapalı.

## Kurulum

**macOS 14 (Sonoma) veya üstü** gerekir.

```bash
brew install --cask js-lover/tap/emberbit
```

Ya da [GitHub Releases](https://github.com/js-lover/emberbit/releases)'tan `Emberbit-<sürüm>.dmg` indir (universal, imzalı, notarize). Kaynaktan:

```bash
git clone https://github.com/js-lover/emberbit.git && cd emberbit
scripts/build.sh --install     # derler, /Applications'a kopyalar ve açar
```

## İlk açılış

1. Emberbit, `~/.claude/settings.json` içine hook eklemeden önce izin ister. Mevcut ayarlar ve sıraları korunur; dosya önce `settings.json.emberbit.bak` olarak yedeklenir. Yalnızca `/emberbit/` içeren girdilere dokunulur.
2. Hook'lar kurulduktan **sonra** açılan Claude Code oturumları görünür. Uygulama güncellenince kendi hook'larını otomatik yeniler.
3. macOS gerektiğinde şu izinleri ister: **Otomasyon** (Terminal, iTerm2, Ghostty: sekme odağı ve hızlı cevap), **Bildirimler**, **Erişilebilirlik** (isteğe bağlı, menü öğelerini ölçmek için).

Menüden **Demo göster** (⌘D) gerçek oturum olmadan adayı gösterir. Komut satırı: `Emberbit --install-hooks`, `--uninstall-hooks`.

## Kısayollar

| Kısayol | İşlem |
|---|---|
| ⌥⌘C | Adayı aç / kapat |
| ⌥⌘↩ | İzin ver |
| ⌥⌘⌫ | Reddet |
| ⌥⌘T | Terminale git |
| ⌥⌘] | Sonraki oturum |
| ⌥⌘[ | Önceki oturum |

Uygulama içinde: ⌘, Ayarlar, ⌘I İstatistikler.

## Ayarlar

İzinler (çentikten onay, terminal öndeyse terminalde sor, sekmeye geçince kartı terminale taşı), görünüm (ekran, menüleri kapatma, boştayken hover, fiil dili), ses ve bildirim, plan limitleri, ntfy, otomatik onay, diğer ajanlar, kısayollar, sistem (dil, girişte başlat, hook kur/kaldır, güncellemeler).

Geliştirme için ortam değişkenleri: `EMBERBIT_DEBUG=1`, `EMBERBIT_SETTINGS_PATH`, `EMBERBIT_STATS_PATH`.

## Nasıl çalışır

Claude Code hook'ları (`SessionStart`, `SessionEnd`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `Stop`, `SubagentStop`, `PreCompact`) olay JSON'unu `curl` ile `127.0.0.1:47811`'e gönderir; başlıklarda terminal uygulaması ve TTY taşınır. İzin ve soru istekleri sen karar verene kadar açık tutulur, cevap hook çıktısı olarak Claude'a döner. Uygulama kapalıysa `curl` anında başarısız olur, Claude normal çalışır.

## Gizlilik

Her şey Mac'inde çalışır; varsayılan olarak **hiçbir ağ isteği yapılmaz** (plan limitleri, ntfy ve Sparkle yalnızca açarsan). Sunucu yalnızca loopback'e bağlanır ve `Origin` başlıklı (tarayıcı kaynaklı) istekleri reddeder. Ayrıntılar: [PRIVACY.md](PRIVACY.md).

## Kaldırma

1. Menü çubuğu simgesi → **Hook'ları kaldır** (yalnızca Emberbit girdileri silinir). Codex/Gemini hook'larını Ayarlar → Diğer ajanlar'dan kaldır.
2. Emberbit'den çık ve `/Applications/Emberbit.app`'i sil (Homebrew: `brew uninstall --cask emberbit`).
3. İsteğe bağlı: `~/Library/Application Support/Emberbit`, `~/Library/Caches/Emberbit` ve `.emberbit.bak` yedekleri (gerekirse bunlardan geri yükleyebilirsin).

## Geliştirme

```bash
swift build
swift test
$(swift build --show-bin-path)/Emberbit --snapshot /tmp/snaps      # tüm ada durumlarını PNG'ye çiz
$(swift build --show-bin-path)/Emberbit --icon /tmp/icon           # uygulama simgesi
$(swift build --show-bin-path)/Emberbit --mascot-sheet /tmp/sheet  # maskot ruh halleri
EMBERBIT_DEBUG=1 $(swift build --show-bin-path)/Emberbit     # GET /emberbit/state, POST /emberbit/debug-resolve/<allow|deny|answer>
```

Sürüm çıkarma: [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md).

## Proje yapısı

| Dosya (`Sources/Emberbit/`) | Görev |
|---|---|
| `main.swift` | Uygulama, menü, komut satırı |
| `HookServer` | Loopback HTTP sunucusu |
| `SessionStore` | Oturum durumu, izinler, sorular, transcript, diff |
| `TranscriptReader`, `SubagentTracker` | Artımlı transcript okuma, alt ajanlar |
| `NotchController`, `MenuBarScanner`, `SystemState` | Panel, ekran, hover, menü boşluğu, kilit/uyku |
| `IslandView`, `RecentChatView`, `ClaudeSpinner` | SwiftUI ada, son yanıt, fiiller |
| `Mascot`, `EmberbitArt` | Piksel Emberbit, simge ve maskot sayfaları |
| `TerminalBridge`, `TerminalBackends` | Terminale göre sekme odağı, hızlı cevap, öndeki sekme |
| `HotKeyBindings` | Global kısayollar, kaydedici |
| `HookInstaller`, `OrderedJSON` | Sıra koruyan settings.json düzenleme |
| `AgentEvents`, `AgentInstallers` | Codex / Gemini CLI |
| `AutoApprove` | Otomatik onay kuralları |
| `Push` | ntfy |
| `UsageLimits` | Plan limitleri |
| `ImageAttachments` | Görsel ekleri |
| `StatsStore`, `StatsView`, `TokenUsageView`, `TokenPricing` | İstatistik, token, maliyet |
| `Notifier`, `SettingsView` | Bildirimler, ayarlar |
| `AppUpdater` | Sparkle |
| `L10n` | Kod içi TR/EN metinler (`L("tr", "en")`) |
| `LegacyMigration` | "Clawd Notch"tan tek seferlik geçiş |
| `Snapshot` | `--snapshot` çizici |

## Maskot

Sağlam, yuvarlak tabanlı ve iki kare gözlü, yaşayan bir alev: piksel sanatı küçük bir kor ruhu; tamamen kodla çizilir. Boştayken alev uçları titrer ve iç ışığı nefes alır, uyurken çatlakları yavaşça parlayan gri bir köze dönüşüp hafifçe tüter, düşünürken yavaşça salınıp yukarı bakar, çalışırken uzun ve hızlı yanıp kıvılcım saçar, okurken gözleriyle satır tarar, ararken etrafında bir kıvılcım dolaşır, seni beklerken mavi-beyaz parlayıp "!" gösterir, iş bitince kıvılcımlar saçarak parlar.

**Clawd Notch'tan geçiş:** ilk açılışta eski ayarlar, istatistikler ve hook'lar otomatik taşınır. "Girişte başlat" ve macOS izinleri yeniden verilmelidir.

## Katkı, güvenlik

[CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [CHANGELOG.md](CHANGELOG.md)

## Feragat

Emberbit bağımsız bir projedir; Anthropic, OpenAI veya Google ile bağlantılı değildir ve onlar tarafından desteklenmez. Claude, Anthropic PBC'nin ticari markasıdır.

## Lisans

[MIT](LICENSE) © 2026 Barış Aydın
