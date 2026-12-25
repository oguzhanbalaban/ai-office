# AI Office

[English](README.md)

AI Office, zaten kullandığınız yapay zekâ araçlarını (Claude Code, Codex, Gemini CLI) bir ekip gibi çalıştıran bir Windows programıdır. İşi siz tarif edersiniz. Engineering Manager planlar, geliştiriciler yazar, QA test eder, Code Reviewer inceler; yalnızca onaylanan değişiklik işin kendi dalına commit edilir. Bilgisayarınızda açılan bir web sayfası kimin ne yaptığını gösterir.

![Uydurma işlerle ofis paneli](docs/panel.png)

## Ne yapar

- **Önce planlar.** Product Manager isteğinizi test edilebilir gereksinimlere çevirir, Codebase Explorer projenizi önce okur.
- **Ayrı dalda çalışır.** Her yazılım işinin kendi Git dalı ve klasörü vardır. Siz Birleştir'e basana kadar ana dalınız değişmez. Ofisin kendisi hiçbir yere push yapmaz.
- **Yazan ile inceleyeni ayırır.** İnceleyen, geliştiriciden farklı bir model kullanır.
- **Gerektiğinde size sorar.** Sorular ve onaylar panelde kart olarak çıkar.
- **Kullanım hakkınızın bir kısmını size bırakır.** Claude'da 5 saatlik pencerenin %30'u kalınca ofis durur, yeni pencere açılınca kendiliğinden sürer.
- **Katları vardır.** Yazılım, SAP veri ve analitik, fikir ve deneme projeleri için ayrı ekipler.

## Gerekenler

- Windows 10 ya da 11 (Windows PowerShell 5.1 içinde gelir)
- [Git for Windows](https://git-scm.com/download/win); Git'te adınız ve e-postanız ayarlı olmalı
- Kendi hesabınızla giriş yapılmış en az bir araç: [Claude Code](https://code.claude.com/docs/en/setup), [Codex](https://learn.chatgpt.com/docs/codex/cli) ya da [Gemini CLI](https://geminicli.com/) (ücretli API anahtarı ya da Code Assist lisansı ister)

Araçlar sizin aboneliğinizi kullanır; sınırları ve ücreti size aittir.

## Kurulum

```powershell
git clone https://github.com/oguzhanbalaban/ai-office.git
cd ai-office
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\setup.ps1
.\ofis\ofis.ps1 -Ac
```

`setup.ps1` birkaç soru sorar; Enter önerilen değeri kabul eder. İlk soruda `tr` yazarsanız panel Türkçe açılır. Son satır paneli açar (http://127.0.0.1:8765/), o pencere açık kalmalı. Ekibi aynı klasörde ikinci bir pencerede başlatın. Ctrl+C ekibi ve o an çalışan ajanı durdurur:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\baslat.ps1 -Konsol
```

**İlk gerçek işten önce [SECURITY.md](SECURITY.md) dosyasını okuyun:** bazı roller komutları size sormadan çalıştırır. Küçük bir deneme projesiyle başlayın.

## İlk iş

Panelde **+ İş ver** ya da üçüncü bir pencerede komut satırı. Proje, en az bir commit'i olan bir Git deposu olmalı. `-Ipucu` proje klasörü, `-Dogrulama` testleri çalıştıran komuttur:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\is-ver.ps1 -Baslik "Koyu tema" -Aciklama "Ayarlar sayfasına açık/koyu tema seçimi ekle" -Ipucu C:\Projeler\uygulamam -Dogrulama "npm test"
```

İş bitince panelde planı, değişiklikleri, test raporunu ve incelemeyi görürsünüz. **Birleştir** düğmesi, testler orada da geçerse dalı ana dalınıza alır; sonucu sayılabilen bir test komutu (Jest, Vitest, pytest, cargo) ve `main` adlı bir dal ister. Yoksa adı `ekip/` ile başlayan dalı Git ile kendiniz birleştirin.

## Günlük kullanım

Her yeni pencerede önce `Set-ExecutionPolicy` satırını çalıştırın.

| İstediğiniz | Komut |
|---|---|
| Durumu görmek | `.\durum.ps1` |
| Duraklatmak, sürdürmek | `.\durum.ps1 -Duraklat`, `.\durum.ps1 -Surdur` |
| Windows ile başlatmak, bundan vazgeçmek | `.\kur.ps1`, `.\kaldir.ps1` |
| Paneli telefonda açmak (Tailscale) | `.\ofis\telefon-kur.ps1` |

## Bilmeniz gerekenler

- Yalnızca Windows'ta çalışır.
- Proje Türkçe başladı: dosya ve işlev adları Türkçedir. Panel ve istemler İngilizcedir, panelden Türkçeye geçilir. Raporlardaki sabit sözcükler ile iş geçmişindeki ve hata nedenlerindeki hazır cümleler dosyalarda Türkçe kalır (`KARAR: ONAY`); panel İngilizceyken bunları İngilizce gösterir.
- Veri ve analitik katı kendi SAP sunucularınızı ister.
- Bir Windows hesabında tek kopya kullanın; ikinci kopya aynı kilit ve görev adlarını paylaşır.
- Yapay zekâ hata yapar; birleştirmeden önce değişikliği okuyun.
- Kişisel bir projedir; Anthropic, OpenAI, Google ya da SAP ürünü değildir.

Ayarlar, klasörler ve diğer ayrıntılar [İngilizce README](README.md) dosyasındadır. Lisans: [MIT](LICENSE).
