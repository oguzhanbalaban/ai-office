<#
iptal-yarisi.test.ps1 - Adım (ajan çağrısı) sürerken gelen kullanıcı iptalinin korunduğunu sınar. Çevrimdışıdır:
gerçek Claude / Codex çağrılmaz, gerçek gorevler\ klasörüne, bildirimlere ve e-postaya dokunulmaz.

Betikler geçici bir kum havuzuna kopyalanır; claude.exe yerine uzun süren sahte bir ajan (.cmd) kullanılır ve
iptal, panelin de çağırdığı gerçek yoldan (ayrı bir süreçte "durum.ps1 -Iptal") verilir.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\iptal-yarisi.test.ps1
  ... -Kaynak <betik klasörü>   başka bir kopyayı sına (varsayılan: bu klasörün üstü, yani ai-ekip)
  ... -Koru                     kum havuzunu silme (günlüğü incelemek için)

Senaryolar:
  T1  ajan uzun sürerken iptal       -> ajan süreç ağacı ~15 sn içinde öldürülür, yedek araca geçilmez, iptal kalır
  T2  ajan iptalden sonra kendi biter -> ajanın sonucu kullanılmaz (plan.md yazılmaz), iptal kalır
  T3  betik adımı sürerken iptal      -> adım bellekte yeni tura geçse de iptal ezilmez (son savunma: Gorev-Ilerlet)
  T4  uzman doğrulama komutu sürerken iptal -> komut öldürülür, iptal kalır
  T5  iptal yok                        -> normal akış değişmedi (plan hazır -> gelistirme)
  #0297 H04 / H05:
  T6  bayat kopya Gorev-Kaydet ile yazılıyor          -> diskteki iptal kalır, bellekteki kopya iptale çekilir (iptal_korundu)
  T7  iptal, Gorev-Ilerlet'in disk okuması ile son kaydı arasına giriyor -> iptal kalır, adım sonucu yazılmaz, iş sıraya alınmaz
  T8  kullanıcı iptal edilmiş işi panoda taşıyor (durum.ps1 -Tasi) -> bilerek yeniden açma iptali kaldırır
  T9  kayıt yazımı başarısız (eski yol)             -> disk değişmez, sonuç writeFailed, istisna yok, hata işaretlenir
  T10 kayıt yazımı başarısız (recordSchemaVersion 2) -> disk değişmez, sonuç ok değil, hata işaretlenir
  T11 ana döngü                                     -> kaydı yazılamayan adım yeniden yürütülmez, ardışık hata sayısı sıfırlanmaz
  T14 direct/parallel stage caller stops after a failed save and cannot execute the same disk stage again.
Görev kaydı yazanlar ve iptalin korunması (H04, kabul ölçütü 6: "her yazan"):
  * Gorev-Kaydet (ortak.ps1): motorun bütün yazanları (ekip, cozucu, komut, bekleyenler, yardim, yaratici, iletisim kendi katı,
    birlestir, yonetim, paralel, sonuc-ekle, kendini, durum.ps1). Yol tabanlı kayıt kilidi altında diskteki kaydı okur; diskte iptal
    varsa iptal olmayan kopyayı yazmaz (T6, T7). Yalnız -IptaliKaldir geçer.
  * durum.ps1 -Iptal (panel /api/iptal): kayıt kilidi altında yeniden okur ve iptal yazar (T1-T4, T7).
  * durum.ps1 -Tasi / -Devam (panel taşıma / Devam): -IptaliKaldir yalnız kullanıcı işi iptal edilmiş gördüyse (T8).
  * iletisim.ps1 Kat-Gorevi-Iptal (Comms, başka katın 'yeni' işi): aynı yol tabanlı kilit (katlar.test.ps1 yazışma iptali).
  * Write-RecordFile -Family task (record-compat.ps1; canonical callers including task creation): same short path lock;
    cancelled/iptal is checked again immediately before replacement (T12). The caller receives iptal_korundu.
  * Yeni kayıt yazanlar (gorev-ekle, is-ver, talep-ekle, uzman-ekle, proje-ekle, cozucu yardım işi, bekleyenler devam işi, iletisim
    kat işi): henüz var olmayan kaydı yazar; iptal edilmiş olamaz.
  * Panel (ofis\ofis.ps1): görev kaydına doğrudan yazmaz; bütün eylemler durum.ps1 üzerinden.
Çıkış kodu: kalan denetim sayısı (0 = hepsi geçti).
#>
param([string]$Kaynak = '', [string]$KumKlasoru = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
if (-not $KumKlasoru) { $KumKlasoru = Join-Path $env:TEMP ('ai-ekip-iptal-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
$kum = $KumKlasoru
if (Test-Path -LiteralPath (Join-Path $kum 'gorevler')) { throw "Kum havuzu boş değil: $kum" }
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"

# ---------------------------------------------------------------- kum havuzunu kur
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$bom = New-Object Text.UTF8Encoding $true
$ascii = New-Object Text.ASCIIEncoding
$kumAyar = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
$sahteAjan = Join-Path $kum 'sahte-ajan.cmd'
$kumAyar.claude.exe = $sahteAjan
$kumAyar.claude.kullanim_dosyasi = (Join-Path $kum 'yok.json')
$kumAyar.zaman_asimi_dk.claude = 10
$kumAyar.gunluk_sinir.claude = 1000
# Yalnızca sahte ajana giden iki araçlı lider zinciri: ikinci araç çağrılırsa "yedek zincire geçildi" demektir
$kumAyar.roller = [pscustomobject]@{ lider = @([pscustomobject]@{ arac = 'claude'; model = 'sahte1' }, [pscustomobject]@{ arac = 'claude'; model = 'sahte2' }) }
$kumAyar.bildirim.masaustu = $false
$kumAyar.bildirim.telefon = $null
if ($kumAyar.PSObject.Properties['altyapi']) { $kumAyar.altyapi.makineler = @(); $kumAyar.altyapi.vmrun = '' }
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($kumAyar | ConvertTo-Json -Depth 10), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), '{ "surum": 1, "uyeler": [] }', $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), '{ "projeler": [] }', $bom)
# Sahte ajan: her çağrıyı kaydeder, sahte-sure.txt kadar (ping -n) bekler, başarılı bir Claude JSON çıktısı verir
[IO.File]::WriteAllText($sahteAjan, (@(
    '@echo off'
    'setlocal'
    '>> "%~dp0cagrilar.log" echo %*'
    'set SURE=3'
    'if exist "%~dp0sahte-sure.txt" set /p SURE=<"%~dp0sahte-sure.txt"'
    'ping -n %SURE% 127.0.0.1 >nul'
    'type "%~dp0sahte-cikti.json"'
) -join "`r`n") + "`r`n", $ascii)
$cikti = [ordered]@{ type = 'result'; subtype = 'success'; is_error = $false; result = "KARAR: PLAN_HAZIR`n`n## Plan`n1. sahte adım" } | ConvertTo-Json -Compress
[IO.File]::WriteAllText((Join-Path $kum 'sahte-cikti.json'), $cikti, $ascii)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle

# ---------------------------------------------------------------- yardımcılar
$script:Kalan = 0
$script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'
    if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
function Test-Gorevi([string]$Id, [string]$Asama, [hashtable]$Ek = @{}) {
    $gk = Gorev-Klasoru $Id
    New-Item -ItemType Directory -Force $gk | Out-Null
    $wt = Join-Path $YolCalisma $Id
    New-Item -ItemType Directory -Force $wt | Out-Null
    Metin-Yaz (Join-Path $gk 'gorev.md') "# İptal testi $Id`n`nSahte görev."
    $d = [ordered]@{
        id = $Id; baslik = "İptal testi $Id"; proje = 'test'; klasor = $wt; oncelik = 1
        asama = $Asama; tur = 1; max_tur = 3; deneme = 0; dogrulama = @()
        olusturma = (Simdi); guncelleme = (Simdi); gecmis = @(); calisma_klasoru = $wt
    }
    foreach ($k in $Ek.Keys) { $d[$k] = $Ek[$k] }
    Json-Yaz ([pscustomobject]$d) (Join-Path $gk 'durum.json')
    return (Gorev-Oku $Id)
}
function Sahte-Sure([int]$Ping) { [IO.File]::WriteAllText((Join-Path $kum 'sahte-sure.txt'), "$Ping", $ascii) }
function Cagri-Sayisi {
    $f = Join-Path $kum 'cagrilar.log'
    if (-not (Test-Path -LiteralPath $f)) { return 0 }
    return @(Get-Content -LiteralPath $f | Where-Object { $_.Trim() }).Count
}
function Cagrilari-Sifirla { Remove-Item -LiteralPath (Join-Path $kum 'cagrilar.log') -Force -ErrorAction SilentlyContinue }
# Panelin "Görevi iptal et" düğmesiyle aynı yol: ayrı süreçte durum.ps1 -Iptal
function Iptal-Zamanla([string]$Id, [int]$Sn) {
    $log = Join-Path $kum "iptal-$Id.log"
    $komut = "Start-Sleep -Seconds $Sn; & '$(Join-Path $kum 'durum.ps1')' -Iptal '$Id' *> '$log'"
    return (Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $komut) -WindowStyle Hidden -PassThru)
}
function Kalan-Ping([int]$N) {
    return @(Get-CimInstance Win32_Process -Filter "Name='PING.EXE'" -ErrorAction SilentlyContinue | Where-Object { [string]$_.CommandLine -match " -n $N 127\.0\.0\.1" })
}
function Olaylar($G) { return @($G.gecmis | ForEach-Object { [string]$_.olay }) }
function Gunluk-Metni { return (Metin-Oku (Join-Path $YolGunluk ('ekip-{0}.log' -f (Get-Date).ToString('yyyyMMdd')))) }

# Her senaryoda: iptal disk kaydına geçmiş, yok sayma notu düşülmüş, aşama/tur/deneme ezilmemiş olmalı
function Iptal-Korundu-mu([string]$Id, [int]$BeklenenTur = 1) {
    $d = Gorev-Oku $Id
    $o = Olaylar $d
    Dogrula 'diskteki aşama iptal' ([string]$d.asama -eq 'iptal') "asama=$($d.asama)"
    Dogrula 'geçmişte "kullanıcı iptal etti" duruyor' ($o -contains 'kullanıcı iptal etti')
    Dogrula 'geçmişe "iptal sonrası adım sonucu yok sayıldı" yazıldı' ($o -contains 'iptal sonrası adım sonucu yok sayıldı') ($o -join ' | ')
    Dogrula 'tur ilerlemedi' ([int]$d.tur -eq $BeklenenTur) "tur=$($d.tur)"
    Dogrula 'yeniden deneme planlanmadı' (-not $d.sonraki_deneme -and [int]$d.deneme -eq 0) "deneme=$($d.deneme), sonraki_deneme=$($d.sonraki_deneme)"
    return $d
}

try {
    # ------------------------------------------------------------ T1
    Write-Host ''
    Write-Host 'T1: ajan uzun sürerken iptal (ajan öldürülmeli, yedek araca geçilmemeli)'
    Cagrilari-Sifirla; Sahte-Sure 117
    $g = Test-Gorevi '9001-iptal-ajan-calisirken' 'plan'
    $ip = Iptal-Zamanla $g.id 4
    $sa = [Diagnostics.Stopwatch]::StartNew()
    Gorev-Ilerlet $g
    $sa.Stop(); $null = $ip.WaitForExit(60000)
    Start-Sleep -Seconds 1
    $sn = [int]$sa.Elapsed.TotalSeconds
    $d = Iptal-Korundu-mu $g.id
    Dogrula 'adım ajan bitmeden döndü (ajan ~116 sn sürecekti)' ($sn -lt 45) "$sn sn"
    Dogrula 'sahte ajan süreci kalmadı' ((Kalan-Ping 117).Count -eq 0)
    Dogrula 'yalnızca bir ajan çağrıldı (yedek zincire geçilmedi)' ((Cagri-Sayisi) -eq 1) "çağrı=$(Cagri-Sayisi)"
    Dogrula 'plan.md yazılmadı' (-not (Test-Path -LiteralPath (Join-Path (Gorev-Klasoru $g.id) 'plan.md')))
    Dogrula 'günlükte süreç sonlandırma kaydı var' ((Gunluk-Metni) -match [regex]::Escape("Görev $($g.id) iptal edildi; çalışan claude süreç ağacı sonlandırılıyor"))

    # ------------------------------------------------------------ T2
    Write-Host ''
    Write-Host 'T2: ajan iptalden sonra kendiliğinden bitiyor (sonuç kullanılmamalı)'
    Cagrilari-Sifirla; Sahte-Sure 13
    $g = Test-Gorevi '9002-iptal-ajan-bitince' 'plan'
    $ip = Iptal-Zamanla $g.id 1
    Gorev-Ilerlet $g
    $null = $ip.WaitForExit(60000)
    $d = Iptal-Korundu-mu $g.id
    Dogrula 'ajan tamamlandı ve tek çağrı yapıldı' ((Cagri-Sayisi) -eq 1) "çağrı=$(Cagri-Sayisi)"
    Dogrula 'plan.md yazılmadı (sonuç kullanılmadı)' (-not (Test-Path -LiteralPath (Join-Path (Gorev-Klasoru $g.id) 'plan.md')))
    Dogrula 'aşama gelistirme''ye geçmedi' (-not ((Olaylar $d) -contains 'plan hazır'))

    # ------------------------------------------------------------ T3
    Write-Host ''
    Write-Host 'T3: betik adımı sürerken iptal, adım bellekte yeni tura geçiyor'
    $g = Test-Gorevi '9003-iptal-betik-adimi' 'kontrol'
    # Adim-Kontrol'u taklit et: adım sürerken kullanıcı iptal eder, adım sonra bellekte yeni tura döner
    function Adim-Kontrol($G) {
        $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -Wait -PassThru `
            -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& '$(Join-Path $kum 'durum.ps1')' -Iptal '$($G.id)' *> '$(Join-Path $kum "iptal-$($G.id).log")'")
        Yeni-Tur $G '## Otomatik kontrol: KALDI (test)' 'otomatik kontroller kaldı: test'
    }
    Gorev-Ilerlet $g
    $d = Iptal-Korundu-mu $g.id
    Dogrula '"yeni tura dönüldü" diske yazılmadı' (-not ((Olaylar $d) -contains 'yeni tura dönüldü'))
    $not = @($d.gecmis | Where-Object { $_.olay -eq 'iptal sonrası adım sonucu yok sayıldı' } | Select-Object -Last 1)
    Dogrula 'not, adımın ezecek olduğu durumu söylüyor' ($not.Count -eq 1 -and [string]$not[0].ayrinti -match 'tur 2') ([string]$not[0].ayrinti)

    # ------------------------------------------------------------ T4
    Write-Host ''
    Write-Host 'T4: uzman işinde doğrulama komutu sürerken iptal (komut öldürülmeli)'
    $g = Test-Gorevi '9004-iptal-dogrulama-komutu' 'kontrol' @{ tip = 'uzman'; sorumlu = 'test'; inceleyen = 'yok'; dogrulama = @('ping -n 118 127.0.0.1') }
    $ip = Iptal-Zamanla $g.id 4
    $sa = [Diagnostics.Stopwatch]::StartNew()
    Gorev-Ilerlet $g
    $sa.Stop(); $null = $ip.WaitForExit(60000)
    Start-Sleep -Seconds 1
    $sn = [int]$sa.Elapsed.TotalSeconds
    $d = Iptal-Korundu-mu $g.id
    Dogrula 'adım komut bitmeden döndü (komut ~117 sn sürecekti)' ($sn -lt 45) "$sn sn"
    Dogrula 'doğrulama süreci kalmadı' ((Kalan-Ping 118).Count -eq 0)

    # ------------------------------------------------------------ T5
    Write-Host ''
    Write-Host 'T5: iptal yok (normal akış bozulmamalı)'
    Cagrilari-Sifirla; Sahte-Sure 2
    $g = Test-Gorevi '9005-iptalsiz-normal-akis' 'plan'
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    Dogrula 'aşama gelistirme' ([string]$d.asama -eq 'gelistirme') "asama=$($d.asama)"
    Dogrula 'plan.md yazıldı' (Test-Path -LiteralPath (Join-Path (Gorev-Klasoru $g.id) 'plan.md'))
    Dogrula 'geçmişte "plan hazır" var, yok sayma notu yok' (((Olaylar $d) -contains 'plan hazır') -and -not ((Olaylar $d) -contains 'iptal sonrası adım sonucu yok sayıldı'))
    Dogrula 'tek ajan çağrısı' ((Cagri-Sayisi) -eq 1) "çağrı=$(Cagri-Sayisi)"

    # ------------------------------------------------------------ T6 (#0297 H04)
    Write-Host ''
    Write-Host 'T6: bayat kopya (iptalden önce okunmuş) Gorev-Kaydet ile iptali ezemez'
    $g = Test-Gorevi '9006-bayat-kopya' 'gelistirme'
    $x = Gorev-Oku $g.id; Gecmis-Ekle $x 'kullanıcı iptal etti'; $x.asama = 'iptal'; Gorev-Kaydet $x   # kullanıcı iptal etti (işçi okuduktan sonra)
    $script:TaskRecordWriteFailure = $null
    $g.asama = 'kontrol'; Gecmis-Ekle $g 'bayat adım sonucu'
    try { Gorev-Kaydet $g } catch { Write-Host "  (Gorev-Kaydet hata verdi: $($_.Exception.Message))" }
    $d = Gorev-Oku $g.id
    Dogrula 'diskteki aşama iptal kaldı, bayat sonuç yazılmadı' ([string]$d.asama -eq 'iptal' -and -not ((Olaylar $d) -contains 'bayat adım sonucu')) "asama=$($d.asama)"
    Dogrula 'bellekteki kopya iptale çekildi; sonuç iptal_korundu, yazım hatası sayılmadı' ([string]$g.asama -eq 'iptal' -and $script:TaskRecordWriteResult -and [string]$script:TaskRecordWriteResult.error -eq 'iptal_korundu' -and -not $script:TaskRecordWriteFailure) "asama=$($g.asama) sonuc=$([string]$script:TaskRecordWriteResult.error)"
    $ps6 = Gorev-Kaydet $x -PassThru
    Dogrula 'iptal kaydının kendisi yazılabilir; -PassThru sonucu döndürür, varsayılan çıktı yok' ($ps6 -and $ps6.ok -and @(Gorev-Kaydet $x).Count -eq 0) "ok=$($ps6.ok)"

    # ------------------------------------------------------------ T7 (#0297 H04)
    Write-Host ''
    Write-Host 'T7: iptal, Gorev-Ilerlet''in disk okuması ile son kaydı arasına giriyor (durum.ps1 -Iptal, ayrı süreç)'
    $g = Test-Gorevi '9007-iptal-okuma-yazma-arasi' 'plan'
    $orjTasindi = ${function:Gorev-Elle-Tasindi-mi}; $orjPlan = ${function:Adim-Plan}
    function Adim-Plan($G) { Gecmis-Ekle $G 'plan hazır (sahte)'; $G.asama = 'gelistirme' }
    function Gorev-Elle-Tasindi-mi($D) {
        if ($D -and [string]$D.id -eq '9007-iptal-okuma-yazma-arasi' -and [string]$D.asama -ne 'iptal') {
            Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -Wait `
                -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& '$(Join-Path $kum 'durum.ps1')' -Iptal '9007' *> '$(Join-Path $kum 'iptal-9007.log')'") | Out-Null
        }
        return $false
    }
    try { $script:TaskRecordWriteFailure = $null; Gorev-Ilerlet $g }
    finally { Set-Item -Path 'function:Gorev-Elle-Tasindi-mi' -Value $orjTasindi; Set-Item -Path 'function:Adim-Plan' -Value $orjPlan }
    $d = Gorev-Oku $g.id
    Dogrula 'diskteki aşama iptal; geçmişte "kullanıcı iptal etti" var' ([string]$d.asama -eq 'iptal' -and ((Olaylar $d) -contains 'kullanıcı iptal etti')) "asama=$($d.asama)"
    Dogrula 'adımın sonucu (plan hazır, gelistirme) diske yazılmadı' (-not ((Olaylar $d) -contains 'plan hazır (sahte)')) ((Olaylar $d) -join ' | ')
    Dogrula 'iptal korunması yazım hatası sayılmadı (ana döngü hata saymaz)' (-not $script:TaskRecordWriteFailure)
    $sira = Siradaki-Gorev
    Dogrula 'iş sıraya alınmıyor (sonraki aşama planlanmadı)' (-not $sira -or [string]$sira.id -ne $g.id) "sıradaki=$([string]$sira.id)"

    # ------------------------------------------------------------ T8 (#0297 H04: bilerek yeniden açma)
    Write-Host ''
    Write-Host 'T8: kullanıcının iptal edilmiş işi panoda taşıması (durum.ps1 -Tasi) iptali kaldırır'
    $g = Test-Gorevi '9008-yeniden-acma' 'iptal'
    $p8 = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -Wait -PassThru `
        -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& '$(Join-Path $kum 'durum.ps1')' -Tasi '9008' -Asama 'yeni' *> '$(Join-Path $kum 'tasi-9008.log')'")
    $d = Gorev-Oku $g.id
    Dogrula 'iş yeniden açıldı (aşama yeni)' ([string]$d.asama -eq 'yeni') "asama=$($d.asama); $(Kisalt (Metin-Oku (Join-Path $kum 'tasi-9008.log')) 200)"

    # ------------------------------------------------------------ T9 (#0297 H05, eski yazım yolu)
    Write-Host ''
    Write-Host 'T9: kayıt yazımı başarısız (dosya kilitli): çağıran haberdar olur, disk değişmez'
    $g = Test-Gorevi '9009-yazim-hatasi' 'plan'
    $yol9 = Join-Path (Gorev-Klasoru $g.id) 'durum.json'
    $kilit9 = New-Object IO.FileStream($yol9, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    $script:TaskRecordWriteFailure = $null; $script:TaskRecordWriteResult = $null; $atti9 = ''
    try { $g.asama = 'gelistirme'; Gorev-Kaydet $g } catch { $atti9 = $_.Exception.Message } finally { $kilit9.Dispose() }
    $d = Gorev-Oku $g.id
    Dogrula 'disk değişmedi (aşama plan)' ([string]$d.asama -eq 'plan') "asama=$($d.asama)"
    Dogrula 'sonuç: ok değil, writeFailed; hata işaretlendi; istisna fırlatılmadı' ($script:TaskRecordWriteResult -and -not $script:TaskRecordWriteResult.ok -and [string]$script:TaskRecordWriteResult.error -eq 'writeFailed' -and $script:TaskRecordWriteFailure -and -not $atti9) "sonuc=$([string]$script:TaskRecordWriteResult.error) istisna=$atti9"

    # ------------------------------------------------------------ T10 (#0297 H05, kanonik yazım yolu recordSchemaVersion >= 2)
    Write-Host ''
    Write-Host 'T10: recordSchemaVersion 2 iken yazım hatası (Write-RecordFile) çağırana bildirilir'
    $g = Test-Gorevi '9010-kanonik-yazim-hatasi' 'plan'
    # Supply the real dictionary so the injected failure reaches the actual write instead of failing normalization first.
    $plan10 = Join-Path $kum 'programlar\ingilizce-gecis\plan'
    New-Item -ItemType Directory -Force $plan10 | Out-Null
    Copy-Item -LiteralPath (Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk.json') -Destination $plan10
    $ayarOnce = $script:Ayar
    $script:Ayar = $script:Ayar.PSObject.Copy(); Ayarla $script:Ayar 'recordSchemaVersion' 2
    $script:FaultReached10 = $false
    $script:RecordWriteFaultHook = { param($T) $script:FaultReached10 = $true; throw 'sahte yazım hatası' }
    $script:TaskRecordWriteFailure = $null; $script:TaskRecordWriteResult = $null
    try { $g.asama = 'gelistirme'; Gorev-Kaydet $g } finally { $script:RecordWriteFaultHook = $null; $script:Ayar = $ayarOnce }
    $d = Gorev-Oku $g.id
    Dogrula 'disk değişmedi; sonuç ok değil ve hata işaretlendi' ([string]$d.asama -eq 'plan' -and $script:TaskRecordWriteResult -and -not $script:TaskRecordWriteResult.ok -and [string]$script:TaskRecordWriteResult.error -and $script:TaskRecordWriteFailure) "asama=$($d.asama) sonuc=$([string]$script:TaskRecordWriteResult.error)"
    Dogrula 'canonical failure injection reached the write boundary' ($script:FaultReached10 -and $script:TaskRecordWriteResult.error -eq 'writeFailed')

    Write-Host 'T12: direct canonical writer and engine writer both preserve cancellation'
    $g12 = Test-Gorevi '9013-canonical-cancel' 'plan'
    $path12 = Join-Path (Gorev-Klasoru $g12.id) 'durum.json'
    $stale12 = Gorev-Oku $g12.id
    $g12.asama = 'iptal'
    $saved12 = Write-RecordFile -Path $path12 -Record $g12 -Family task
    Dogrula 'canonical cancellation fixture was written' $saved12.ok
    $before12 = (Read-RecordFile -Path $path12 -Family task).hash
    $denied12 = Write-RecordFile -Path $path12 -Record $stale12 -Family task
    Dogrula 'direct writer refuses stale advance without changing bytes' (-not $denied12.ok -and $denied12.error -eq 'iptal_korundu' -and (Read-RecordFile -Path $path12 -Family task).hash -eq $before12)
    $status12 = Gorev-Kaydet $stale12 -PassThru
    Dogrula 'engine legacy-view writer also preserves canonical cancelled stage' ($status12.error -eq 'iptal_korundu' -and $stale12.asama -eq 'iptal' -and (Gorev-Oku $g12.id).asama -eq 'iptal')

    # ------------------------------------------------------------ T11 (#0297 H05, ana döngü)
    Write-Host ''
    Write-Host 'T11: ana döngü: kaydı yazılamayan adım aynı aşamada yeniden yürütülmez, ardışık hata sayısı sıfırlanmaz'
    foreach ($schema11 in @(1, 2)) {
    Write-Host "  recordSchemaVersion=$schema11"
    $settings11 = Json-Oku (Join-Path $kum 'ayarlar.json')
    Ayarla $settings11 'recordSchemaVersion' $schema11
    Json-Yaz $settings11 (Join-Path $kum 'ayarlar.json')
    foreach ($x in @(Gorevleri-Listele)) { if (@('tamam', 'iptal') -notcontains [string]$x.asama) { $x.asama = 'iptal'; Gorev-Kaydet $x } }
    $g11a = Test-Gorevi '9011-dongu-a' 'plan'; $g11b = Test-Gorevi '9012-dongu-b' 'plan'
    $script:Ilerletilen = New-Object Collections.Generic.List[string]
    $script:Uykular = New-Object Collections.Generic.List[int]
    $tutucular = @{}
    foreach ($ad in @('Gorev-Ilerlet', 'Kendi-Projesi-Hazirla', 'Bekleyen-Gecisi', 'Bildir', 'Rapor-Uret', 'Mesaide-mi', 'Cozulecek-Gorev', 'Yardim-Gorevleri-Kontrol',
            'Bekleyenleri-Kontrol', 'Yardim-Bekleyenleri-Kontrol', 'Kat-Yazismalari-Senkron', 'Ozet-Kontrol', 'Kategorilenecek-Gorev', 'Yonetim-Degerlendirmesi-Gerekli')) {
        $tutucular[$ad] = (Get-Item -LiteralPath "function:$ad").ScriptBlock
    }
    $kilitler11 = @()
    try {
        foreach ($gg in @($g11a, $g11b)) { $kilitler11 += New-Object IO.FileStream((Join-Path (Gorev-Klasoru $gg.id) 'durum.json'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read) }
        function Gorev-Ilerlet($G) { $script:Ilerletilen.Add([string]$G.id); $G.asama = 'gelistirme'; Gorev-Kaydet $G }
        function Kendi-Projesi-Hazirla {}; function Bekleyen-Gecisi {}; function Bildir {}; function Rapor-Uret {}; function Mesaide-mi { $true }
        function Cozulecek-Gorev { $null }; function Yardim-Gorevleri-Kontrol {}; function Bekleyenleri-Kontrol {}; function Yardim-Bekleyenleri-Kontrol {}
        function Kat-Yazismalari-Senkron {}; function Ozet-Kontrol {}; function Kategorilenecek-Gorev { $null }; function Yonetim-Degerlendirmesi-Gerekli { $false }
        function Start-Sleep([int]$Seconds = 0, [int]$Milliseconds = 0) { if ($Seconds -gt 0) { $script:Uykular.Add($Seconds); if ($script:Uykular.Count -gt 6) { throw 'test döngü sınırı' } } }
        $script:TaskRecordWriteBlocks = @{}
        $sonuc11 = ''
        try { $sonuc11 = Ekip-Dongusu -BosBitir } catch { $sonuc11 = 'hata: ' + $_.Exception.Message }
    } finally {
        foreach ($k in $kilitler11) { $k.Dispose() }
        Remove-Item -Path 'function:Start-Sleep' -ErrorAction SilentlyContinue
        foreach ($ad in @($tutucular.Keys)) { Set-Item -Path "function:$ad" -Value $tutucular[$ad] }
    }
    $ilk = @($script:Ilerletilen)
    Dogrula 'her iş bir kez yürütüldü (aynı aşama yeniden yürütülmedi), döngü boşalınca bitti' ($ilk.Count -eq 2 -and @($ilk | Select-Object -Unique).Count -eq 2 -and $sonuc11 -eq 'bitti') "yürütülen=$($ilk -join ','); sonuç=$sonuc11"
    Dogrula 'ardışık hata sayısı sıfırlanmadı: bekleme 30 sn, sonra 60 sn' (($script:Uykular -join ',') -like '30,60*') "beklemeler=$($script:Uykular -join ',')"
    Dogrula 'engel kaydı: iki iş de "plan|1" ile tutuluyor; diskte aşamalar plan' ([string]$script:TaskRecordWriteBlocks['9011-dongu-a'] -eq 'plan|1' -and [string]$script:TaskRecordWriteBlocks['9012-dongu-b'] -eq 'plan|1' -and [string](Gorev-Oku '9011-dongu-a').asama -eq 'plan') "$([string]$script:TaskRecordWriteBlocks['9011-dongu-a'])"
    Dogrula 'günlükte HATA satırı (aynı aşama yeniden yürütülmeyecek)' ((Gunluk-Metni) -match 'adımın kaydı yazılamadı .*2\. ardışık hata')
    }
    Write-Host 'T14: direct stage caller cannot repeat a stage whose save failed'
    $g14 = Test-Gorevi '9014-direct-failed-save' 'plan'
    $oldPlan14 = ${function:Adim-Plan}
    $script:PlanCalls14 = 0
    function Adim-Plan($G) { $script:PlanCalls14++; $G.asama = 'gelistirme' }
    $file14 = New-Object IO.FileStream((Join-Path (Gorev-Klasoru $g14.id) 'durum.json'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        Gorev-Ilerlet $g14
        $failure14 = $script:TaskRecordWriteFailure
        $stopped14 = $script:IlerletmeAtlandi
    } finally { $file14.Dispose() }
    try { Gorev-Ilerlet (Gorev-Oku $g14.id) }
    finally { Set-Item -Path 'function:Adim-Plan' -Value $oldPlan14 }
    Dogrula 'failure reaches caller and the same stage ran exactly once' ($failure14 -and $stopped14 -and $script:PlanCalls14 -eq 1 -and $script:IlerletmeAtlandi -and (Gorev-Oku $g14.id).asama -eq 'plan')
} catch {
    $script:Kalan++
    Write-Host ("  [HATA] Test çöktü: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    # Ne olursa olsun bu testin başlattığı sahte süreçleri bırakma
    foreach ($n in 117, 118) { foreach ($p in (Kalan-Ping $n)) { try { Stop-Process -Id $p.ProcessId -Force } catch {} } }
}

Write-Host ''
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -eq 0 -and -not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue }
else { Write-Host "Kum havuzu korundu: $kum (günlük: $(Join-Path $kum 'gunluk'))" }
exit $script:Kalan
