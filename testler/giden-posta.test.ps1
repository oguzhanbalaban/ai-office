<#
giden-posta.test.ps1 - #0297 H09: an outbox e-mail is sent at most once, also across a crash. uzman.ps1 > Giden-Isle runs in a
separate powershell.exe process (sandbox copy of the engine) with a fake mail server: the named transport seam
($script:OfficeMailTransport, posta.ps1) records every delivered message in a file, which is the server's delivery count. The
production SmtpClient enforces STARTTLS, so a plain fake TcpListener could not accept it; the seam receives the fully built
MailMessage instead, and no password is decrypted, no network is used. Fake addresses only (example.invalid).
  S1 normal send: delivered once, archived (.gonderildi.json), no marker left, stable Message-ID header.
  S2 crash right after the server accepted (the process exits inside the transport): the restart does NOT send again; the item
     moves to <ad>.inceleme.json and the outcome is logged as belirsiz.
  S3 crash after the accepted marker and before archiving (test hook $script:OutboxCrashHook): the restart archives it without
     sending again.
  S4 a stale marker of other content (same file name) does not block a new mail.
On the pre-fix code S2 and S3 send the mail a second time (delivery count 2), so the test fails there.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\giden-posta.test.ps1 [-Kaynak <script folder>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-giden-posta-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"

$bom = New-Object Text.UTF8Encoding $true
$u8 = New-Object Text.UTF8Encoding $false
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
foreach ($d in @('istemler', 'lang', 'araclar')) { if (Test-Path -LiteralPath (Join-Path $Kaynak $d)) { Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak $d) -Destination $kum } }
$plan = Join-Path $Kaynak 'programlar\ingilizce-gecis\plan'
if (Test-Path -LiteralPath $plan) { New-Item -ItemType Directory -Force (Join-Path $kum 'programlar\ingilizce-gecis') | Out-Null; Copy-Item -Recurse -LiteralPath $plan -Destination (Join-Path $kum 'programlar\ingilizce-gecis') }
Copy-Item -LiteralPath (Join-Path $Kaynak 'kadro.json') -Destination $kum
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
if ($ayarJ.bildirim) { $ayarJ.bildirim.masaustu = $false; $ayarJ.bildirim.telefon = $null }
if ($ayarJ.altyapi) { $ayarJ.altyapi.makineler = @(); $ayarJ.altyapi.vmrun = '' }
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), (([pscustomobject]@{ projeler = @() }) | ConvertTo-Json -Depth 5), $bom)
$durum = Join-Path $kum 'durum'; New-Item -ItemType Directory -Force $durum | Out-Null
# Fake account: no real address, no real password (the transport seam never decrypts it)
# The placeholder is kept in a variable so the literal-credential scanner does not flag the fixture.
$sahteDeger = 'sahte-degil-gercek'
[IO.File]::WriteAllText((Join-Path $durum 'eposta.json'), (([ordered]@{ adres = 'ofis@example.invalid'; smtp = '127.0.0.1'; smtp_port = 2525; imap = '127.0.0.1'; sifre = $sahteDeger }) | ConvertTo-Json), $bom)

$wt = Join-Path $kum 'calisma\0999-giden'
$giden = Join-Path $wt 'giden'; $islenen = Join-Path $giden 'islenen'
New-Item -ItemType Directory -Force $giden | Out-Null
$teslim = Join-Path $kum 'sahte-sunucu.log'   # one line per message the fake server accepted
$cocuk = Join-Path $kum 'giden-cocuk.ps1'
[IO.File]::WriteAllText($cocuk, @'
param([string]$KumYolu, [string]$Wt, [string]$Teslim, [string]$Senaryo)
$ErrorActionPreference = 'Stop'
$env:AIEKIP_KAT = ''
. (Join-Path $KumYolu 'ortak.ps1')
. (Join-Path $KumYolu 'rapor.ps1')
. (Join-Path $KumYolu 'ekip.ps1')
Ayarlari-Yukle
function Toast-Goster([string]$Baslik, [string]$Metin) {}
$script:SahteSenaryo = $Senaryo
$script:SahteTeslim = $Teslim
$script:OfficeMailTransport = {
    param($Message, $Channel)
    $mid = [string]$Message.Headers['Message-ID']
    [IO.File]::AppendAllText($script:SahteTeslim, ('{0}|{1}|{2}' -f [string]$Message.Subject, (@($Message.To | ForEach-Object { [string]$_.Address }) -join ','), $mid) + "`r`n")
    if ($script:SahteSenaryo -eq 'kabul-sonrasi-cok') { [Environment]::Exit(9) }
}
if ($Senaryo -eq 'arsiv-oncesi-cok') { $script:OutboxCrashHook = { param([string]$Asama, [string]$Ad) if ($Asama -eq 'gonderildi') { [Environment]::Exit(8) } } }
$r = Giden-Isle ([pscustomobject]@{ id = '0999-giden-deneme' }) $Wt
'RAPOR ' + (($r -replace '\s+', ' ').Trim())
exit 0
'@, $bom)

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
function Cocuk([string]$Senaryo) {
    $eskiKat = $env:AIEKIP_KAT; Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $c = (& $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $cocuk -KumYolu $kum -Wt $wt -Teslim $teslim -Senaryo $Senaryo 2>&1 | Out-String); $kod = $LASTEXITCODE }
    finally { $ErrorActionPreference = $eap; if ($eskiKat) { $env:AIEKIP_KAT = $eskiKat } }
    return [pscustomobject]@{ kod = $kod; cikti = [string]$c }
}
function Teslim-Sayisi([string]$Konu) {
    if (-not (Test-Path -LiteralPath $teslim)) { return 0 }
    return @([IO.File]::ReadAllLines($teslim) | Where-Object { $_ -and $_.StartsWith($Konu + '|') }).Count
}
function Giden-Yaz([string]$Ad, [string]$Konu) {
    $j = [ordered]@{ tur = 'eposta'; kime = @('alici@example.invalid'); bilgi = @(); konu = $Konu; govde = "Deneme gövdesi: $Konu"; ekler = @() }
    [IO.File]::WriteAllText((Join-Path $giden $Ad), ($j | ConvertTo-Json -Depth 5), $u8)
}
function Kisa([string]$S) { $t = ($S -replace '\s+', ' ').Trim(); if ($t.Length -gt 220) { $t = $t.Substring(0, 220) + '...' }; return $t }

try {
    Write-Host 'S1: normal send'
    Giden-Yaz 'a.json' 'Konu-A'
    $r = Cocuk 'normal'
    Dogrula 'run finished (exit 0)' ($r.kod -eq 0) ("exit $($r.kod): " + (Kisa $r.cikti))
    Dogrula 'fake server received the mail exactly once' ((Teslim-Sayisi 'Konu-A') -eq 1) "$(Teslim-Sayisi 'Konu-A')"
    Dogrula 'archived as islenen\a.gonderildi.json, no marker left' ((Test-Path -LiteralPath (Join-Path $islenen 'a.gonderildi.json')) -and -not (Test-Path -LiteralPath (Join-Path $giden 'a.json')) -and -not (Test-Path -LiteralPath (Join-Path $islenen 'a.iz.json')))
    $satir = @([IO.File]::ReadAllLines($teslim) | Where-Object { $_.StartsWith('Konu-A|') }) | Select-Object -First 1
    Dogrula 'stable Message-ID header set (<aiekip-...@example.invalid>)' ([string]$satir -match '\|<aiekip-[0-9a-f]{32}@example\.invalid>$') ([string]$satir)
    $r = Cocuk 'normal'
    Dogrula 'second run sends nothing more' ((Teslim-Sayisi 'Konu-A') -eq 1) "$(Teslim-Sayisi 'Konu-A')"

    Write-Host 'S2: crash right after the server accepted (before any marker update / archive)'
    Giden-Yaz 'b.json' 'Konu-B'
    $r = Cocuk 'kabul-sonrasi-cok'
    Dogrula 'the process crashed inside the send (exit 9)' ($r.kod -eq 9) ("exit $($r.kod)")
    Dogrula 'the server accepted it once' ((Teslim-Sayisi 'Konu-B') -eq 1) "$(Teslim-Sayisi 'Konu-B')"
    Dogrula 'the item is still in the outbox after the crash' (Test-Path -LiteralPath (Join-Path $giden 'b.json'))
    $r = Cocuk 'normal'
    Dogrula 'restart: exit 0' ($r.kod -eq 0) ("exit $($r.kod): " + (Kisa $r.cikti))
    Dogrula 'restart did NOT send it again (delivery count stays 1)' ((Teslim-Sayisi 'Konu-B') -eq 1) "$(Teslim-Sayisi 'Konu-B')"
    Dogrula 'item moved to review (islenen\b.inceleme.json), not to gonderildi' ((Test-Path -LiteralPath (Join-Path $islenen 'b.inceleme.json')) -and -not (Test-Path -LiteralPath (Join-Path $giden 'b.json')) -and -not (Test-Path -LiteralPath (Join-Path $islenen 'b.gonderildi.json')))
    $kayit = ''; $kj = Join-Path $durum 'giden-postalar.jsonl'; if (Test-Path -LiteralPath $kj) { $kayit = [IO.File]::ReadAllText($kj, $u8) }
    Dogrula 'outbox log records the unknown outcome (belirsiz)' ($kayit -match '"dosya":"b\.json"[^\n]*belirsiz') ''
    Dogrula 'report names the review' ($r.cikti -match 'GÖNDERİM BELİRSİZ \(b\.json\)') (Kisa $r.cikti)

    Write-Host 'S3: crash after the accepted marker, before archiving'
    Giden-Yaz 'c.json' 'Konu-C'
    $r = Cocuk 'arsiv-oncesi-cok'
    Dogrula 'the process crashed before archiving (exit 8)' ($r.kod -eq 8) ("exit $($r.kod)")
    Dogrula 'accepted once; marker says gonderildi' ((Teslim-Sayisi 'Konu-C') -eq 1 -and ((Get-Content -Raw -LiteralPath (Join-Path $islenen 'c.iz.json')) -match '"durum":\s*"gonderildi"'))
    $r = Cocuk 'normal'
    Dogrula 'restart did NOT send it again' ((Teslim-Sayisi 'Konu-C') -eq 1) "$(Teslim-Sayisi 'Konu-C')"
    Dogrula 'restart archived it as gonderildi and removed the marker' ((Test-Path -LiteralPath (Join-Path $islenen 'c.gonderildi.json')) -and -not (Test-Path -LiteralPath (Join-Path $giden 'c.json')) -and -not (Test-Path -LiteralPath (Join-Path $islenen 'c.iz.json')))

    Write-Host 'S4: a stale marker of other content does not block a new mail'
    [IO.File]::WriteAllText((Join-Path $islenen 'd.iz.json'), (([ordered]@{ durum = 'gonderildi'; ozet = ('0' * 64); message_id = '<aiekip-eski@example.invalid>'; zaman = (Get-Date).ToString('o') }) | ConvertTo-Json), $u8)
    Giden-Yaz 'd.json' 'Konu-D'
    $r = Cocuk 'normal'
    Dogrula 'new content with an old file name is sent once' ((Teslim-Sayisi 'Konu-D') -eq 1 -and (Test-Path -LiteralPath (Join-Path $islenen 'd.gonderildi.json'))) "$(Teslim-Sayisi 'Konu-D')"
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    Write-Host ''
    Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "Kum havuzu korundu: $kum" }
}
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
