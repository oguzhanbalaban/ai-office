<#
eposta-kur.ps1 - Haberleşme ve koordinasyon çalışanının e-posta hesabını kurar (bunu SEN bir kez çalıştırırsın).

Gmail için önce bir "uygulama şifresi" oluştur:
  Google Hesabı > Güvenlik > 2 Adımlı Doğrulama (açık olmalı) > Uygulama şifreleri > ad ver (ör. AI Ekip) > Oluştur
  Çıkan 16 harfli şifreyi aşağıda sorulduğunda yapıştır. Bu, asıl Gmail şifren DEĞİLDİR; istediğin an iptal edebilirsin.

Şifre durum\eposta.json içinde Windows DPAPI ile şifrelenir: yalnızca bu bilgisayardaki bu Windows kullanıcısı çözebilir.
Ekip e-postaları imap.gmail.com (okuma, okundu işaretlemez) ve smtp.gmail.com (gönderme) üzerinden kullanır.

  .\eposta-kur.ps1          kur ya da değiştir (adres + uygulama şifresi sorar, sonra giriş dener)
  .\eposta-kur.ps1 -Dene    yalnızca giriş dener ve son 3 iletinin konusunu gösterir
  .\eposta-kur.ps1 -Sil     kayıtlı hesabı siler
#>
param([switch]$Dene, [switch]$Sil)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
. (Join-Path $PSScriptRoot 'ortak.ps1')
. (Join-Path $PSScriptRoot 'posta.ps1')
if (-not $Dene -and -not $Sil) {
    Write-Host 'Before you connect a mailbox: every mail job sends the last 25 messages to your AI provider, and the Communications'
    Write-Host 'Coordinator sends messages (at most 30 a day) without asking you first. Use a separate mailbox if that is a problem.'
}
function Kalp([string]$Durum) { }   # döngünün kalp atışı dosyasına bu betik yazmasın
Ayarlari-Yukle
$yol = Join-Path $YolDurum 'eposta.json'
# E03b: visible texts from the catalog (cli.mailSetup.*) in the floor's language. The account file, its fields and the mail
# servers (channel / recipient settings) are written exactly as before.
$mt = $script:OfficeTextOrLegacy

if ($Sil) {
    foreach ($f in @($yol, "$yol.bak")) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }
    Write-Host (& $mt 'cli.mailSetup.removed' 'Kayıtlı e-posta hesabı silindi. (Google hesabındaki uygulama şifresini de iptal etmeyi unutma.)')
    return
}
if (-not $Dene) {
    Write-Host (& $mt 'cli.mailSetup.intro' 'AI Ekip e-posta kurulumu (Gmail). Uygulama şifresi gerekir; ayrıntılar bu dosyanın başında.')
    $adres = (Read-Host (& $mt 'cli.mailSetup.promptAddress' 'Gmail adresin')).Trim()
    if ($adres -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { throw (& $mt 'cli.mailSetup.invalidAddress' 'Geçerli bir e-posta adresi değil: {ADDRESS}' @{ ADDRESS = $adres }) }
    $sifre = Read-Host (& $mt 'cli.mailSetup.promptPassword' 'Uygulama şifresi (ekranda görünmez)') -AsSecureString
    if ($sifre.Length -lt 8) { throw (& $mt 'cli.mailSetup.passwordShort' 'Şifre çok kısa görünüyor.') }
    $kayit = [ordered]@{
        adres = $adres; imap = 'imap.gmail.com'; smtp = 'smtp.gmail.com'; smtp_port = 587
        sifre = (ConvertFrom-SecureString $sifre); kayit = (Simdi)
    }
    Json-Yaz $kayit $yol
    Write-Host (& $mt 'cli.mailSetup.saved' 'Kaydedildi: {PATH} (şifre DPAPI ile şifreli)' @{ PATH = $yol })
}
Write-Host (& $mt 'cli.mailSetup.trying' 'Giriş deneniyor…')
$p = Posta-Oku 3
if (-not $p.basarili) { Write-Host (& $mt 'cli.mailSetup.failed' 'Giriş BAŞARISIZ: {ERROR}' @{ ERROR = $p.hata }); Write-Host (& $mt 'cli.mailSetup.failedHint' 'Uygulama şifresini ve 2 Adımlı Doğrulama''nın açık olduğunu kontrol et.'); exit 1 }
Write-Host (& $mt 'cli.mailSetup.succeeded' 'Giriş başarılı. Gelen kutusundaki son {COUNT} iletinin konusu:' @{ COUNT = @($p.iletiler).Count })
foreach ($m in @($p.iletiler)) { Write-Host "  - $($m.konu)" }
Write-Host (& $mt 'cli.mailSetup.ready' 'Haberleşme çalışanı artık e-posta okuyup gönderebilir.')
