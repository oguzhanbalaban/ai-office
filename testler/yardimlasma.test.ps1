<#
yardimlasma.test.ps1 - Ekip içi yardımlaşma (yardim.ps1) ve QA Engineer akışını sınar. Çevrimdışıdır: gerçek Claude / Codex
çağrılmaz, gerçek gorevler\ klasörüne, bildirimlere ve e-postaya dokunulmaz. Sahte ajan --model değerine göre
cikti-<model>.txt dosyasını (yoksa sahte-cikti.txt) stream-json biçiminde basar.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\yardimlasma.test.ps1 [-Kaynak <betik klasörü>] [-Koru]

  I  istem: yardım talimatı ve gelen yardımlar doğru adımlara eklenir
  A  akış: Software Developer yardım ister -> Engineering Manager ATA -> yardım işi -> bitince geliştirme sürer (sonuç istemde)
  K  kararlar: YANIT, KULLANICI (yanıttan sonra kaldığı aşama), ISE_ALIM, geçersiz atama, hak sınırı, zincir sınırı
  P  plan ön işleri (YARDIM: satırları), Engineering Managerʼın kabulde doğrudan yardım istemesi
  T  QA Engineer: ek incelemede tam yetkiyle çalışır, raporu yazılır, ağaçta bıraktığı değişiklikler geri alınır,
     ek incelemede yardım isterse görev yardım akışına geçer
  Y  yardım hakkını sıfırlama (durum.ps1 -YardimSifirla): sayaç 0, yedek, geçmiş olayı; deneme yalnız hak yüzünden yandıysa geri
     verilir, takıldıysa sürer; kilitli / kapanmış / bulunamayan göreve dokunulmaz; tespit büyük / küçük harf ve ı / i duyarsız
  YP panel ucu /api/yardim-sifirla (id doğrulaması, kilit mesajı, X-Ofis-Kat ile yalnız o kat), sayfalarda gösterge, düğme, onay
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-yardim-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"

Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false
$ascii = New-Object Text.ASCIIEncoding
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
if ($ayarJ.PSObject.Properties['model_routing']) { $ayarJ.PSObject.Properties.Remove('model_routing') }
$sahteAjan = Join-Path $kum 'sahte-ajan.cmd'
$ayarJ.claude.exe = $sahteAjan
$ayarJ.claude.kullanim_dosyasi = (Join-Path $kum 'yok.json')
$ayarJ.zaman_asimi_dk.claude = 5
$ayarJ.gunluk_sinir.claude = 1000
$s = { param($m) [pscustomobject]@{ arac = 'claude'; model = $m } }
$ayarJ.roller = [pscustomobject]@{ lider = @(& $s 'sahte-yonetici'); 'sorun-giderici' = @(& $s 'sahte-cozucu'); gelistirici = @(& $s 'sahte-gelistirici')
    denetci = @(& $s 'sahte-denetci'); sistem = @(& $s 'sahte-sistem'); ag = @(& $s 'sahte-ag') }
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
$ayarJ.altyapi.makineler = @()
$ayarJ.altyapi.vmrun = ''
$ayarJ.sorun_giderici = [pscustomobject]@{ etkin = $true; gorev_basina_en_fazla = 2; en_eski_saat = 72 }
$ayarJ | Add-Member -Force -NotePropertyName yardimlasma -NotePropertyValue ([pscustomobject]@{ etkin = $true; gorev_basina_en_fazla = 4; derinlik = 2 })
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom)
$uye = { param($a, $ad, $uzman, $yetki, $model) $o = [ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = (-not $uzman); uzman_isi = $uzman; yetki = $yetki; uzmanlik = "$ad işleri" }
    if ($model) { $o.araclar = @(& $s $model) }; if ($a -eq 'tester') { $o.istem = 'istemler\kadro\tester.md' }; [pscustomobject]$o }
$kadro = [pscustomobject]@{ surum = 1; uyeler = @(
    (& $uye 'lider' 'Engineering Manager' $false 'oku' ''), (& $uye 'sorun-giderici' 'Incident Manager' $false 'oku' ''), (& $uye 'gelistirici' 'Software Developer' $false 'yaz' ''),
    (& $uye 'denetci' 'Code Reviewer' $false 'oku' ''), (& $uye 'sistem' 'System Administrator' $false 'tam' ''), (& $uye 'ag' 'Network Engineer' $false 'tam' ''),
    (& $uye 'tester' 'QA Engineer' $true 'tam' 'sahte-tester'), (& $uye 'tasarimci-ui' 'UI/UX Designer' $true 'yaz' 'sahte-tasarimci'), (& $uye 'ik' 'HR Specialist' $true 'oku' 'sahte-ik')) }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), ($kadro | ConvertTo-Json -Depth 6), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), '{ "projeler": [] }', $bom)
# git'in uyarıları (LF/CRLF) Stop kipinde hata sayılmasın
function Git-T { $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { return (& git @args 2>$null) } finally { $ErrorActionPreference = $eap } }
# Test için git deposu (Software Developerʼın işi index'te)
$repo = Join-Path $kum 'depo'
New-Item -ItemType Directory -Force $repo | Out-Null
Git-T -C $repo init -q -b main
[IO.File]::WriteAllText((Join-Path $repo 'a.txt'), "a`n", $ascii)
Git-T -C $repo add -A
Git-T -C $repo -c user.name=t -c user.email=t@t commit -q -m ilk
$temel = (Git-T -C $repo rev-parse HEAD).Trim()
# Sahte ajan: --model değerine göre çıktı seçer (SHIFT %0'ı da kaydırdığından klasör baştan saklanır)
[IO.File]::WriteAllText($sahteAjan, (@(
    '@echo off', 'set D=%~dp0', '>> "%D%cagrilar.log" echo %*', 'set MODEL=',
    ':dongu', 'if "%~1"=="" goto bitti', 'if "%~1"=="--model" set MODEL=%~2', 'shift', 'goto dongu', ':bitti',
    'if defined MODEL if exist "%D%cikti-%MODEL%.txt" goto ozel', 'type "%D%sahte-cikti.txt"', 'exit /b 0',
    ':ozel', 'type "%D%cikti-%MODEL%.txt"', 'exit /b 0'
) -join "`r`n") + "`r`n", $ascii)
function Akis([string]$Metin) {
    $satirlar = @(
        ([ordered]@{ type = 'system'; subtype = 'init' } | ConvertTo-Json -Compress),
        ([ordered]@{ type = 'assistant'; message = [ordered]@{ id = 'm1'; usage = [ordered]@{ input_tokens = 5; cache_read_input_tokens = 10; cache_creation_input_tokens = 0; output_tokens = 5 } } } | ConvertTo-Json -Compress -Depth 5),
        ([ordered]@{ type = 'result'; subtype = 'success'; is_error = $false; num_turns = 1; result = $Metin; usage = [ordered]@{ input_tokens = 5; cache_read_input_tokens = 10; cache_creation_input_tokens = 0; output_tokens = 5 } } | ConvertTo-Json -Compress -Depth 5))
    return (($satirlar -join "`n") + "`n")
}
function Yanit([string]$Metin) { [IO.File]::WriteAllText((Join-Path $kum 'sahte-cikti.txt'), (Akis $Metin), $utf8) }
function Model-Yanit([string]$Model, [string]$Metin) { [IO.File]::WriteAllText((Join-Path $kum "cikti-$Model.txt"), (Akis $Metin), $utf8) }
function Model-Yanitlari-Sil { Get-ChildItem -LiteralPath $kum -Filter 'cikti-*.txt' | Remove-Item -Force }
$BT = '```'
function Yardim-Blogu([string]$Ne, [string]$Kim = '') { return "`n`n${BT}yardim`n" + ([ordered]@{ ne = $Ne; neden = 'test nedeni'; kim = $Kim; kabul = @('ölçüt 1') } | ConvertTo-Json -Compress) + "`n$BT`n" }
Yanit 'KARAR: ONAY'

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
function Test-Gorevi([string]$Id, [string]$Asama, [hashtable]$Ek = @{}) {
    $gk = Gorev-Klasoru $Id
    New-Item -ItemType Directory -Force $gk | Out-Null
    $wt = Join-Path $YolCalisma $Id
    New-Item -ItemType Directory -Force $wt | Out-Null
    Metin-Yaz (Join-Path $gk 'gorev.md') "# Test $Id`n`nUygulama yaz. Kabul: 5 kullanıcıdan 4'ü beğenmeli."
    Metin-Yaz (Join-Path $gk 'plan.md') "KARAR: PLAN_HAZIR`n`n## Plan`n1. yaz"
    $d = [ordered]@{ id = $Id; baslik = "Test $Id"; proje = 'test'; klasor = $repo; oncelik = 2; asama = $Asama; tur = 1; max_tur = 3
        deneme = 0; dogrulama = @(); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @(); calisma_klasoru = $wt }
    foreach ($k in $Ek.Keys) { $d[$k] = $Ek[$k] }
    Json-Yaz ([pscustomobject]$d) (Join-Path $gk 'durum.json')
    return (Gorev-Oku $Id)
}
function Olaylar($G) { return @($G.gecmis | ForEach-Object { [string]$_.olay }) }
function Son-Istem([string]$Klasor, [string]$Desen) { $f = Get-ChildItem -LiteralPath $Klasor -Filter $Desen -File | Sort-Object LastWriteTime | Select-Object -Last 1; if ($f) { return (Metin-Oku $f.FullName) }; return '' }
function Bildirimler { $f = Join-Path $YolDurum 'bildirimler.jsonl'; if (-not (Test-Path $f)) { return @() }; return @(Get-Content $f -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }
function Gorev-Sayisi { return @(Get-ChildItem -LiteralPath $YolGorev -Directory).Count }

try {
    # ------------------------------------------------------------ I
    Write-Host ''; Write-Host 'I1: yardım talimatı yalnızca uygun adımlara eklenir'
    $g = Test-Gorevi '9301-istem' 'gelistirme'
    $script:AktifGorev = $g.id
    $kk = Join-Path $kum 'kayit-i1'
    Yanit 'tamam'
    [void](Ajan-Cagir -Rol 'gelistirici' -Istem 'ISTEM-GELISTIRICI' -Klasor $kum -KayitKlasoru $kk -Etiket 'gelistirme')
    $i1 = Son-Istem $kk 'gelistirme-*.istem.md'
    Dogrula 'Software Developer isteminde yardım talimatı ve ekip listesi var' ($i1 -match 'EKİPTEN YARDIM İSTEME' -and $i1 -match 'tester \(QA Engineer\)' -and $i1 -match '```yardim')
    Dogrula 'talimatta kullanıcı testi kuralı var' ($i1 -match 'simüle kullanıcı testi')
    [void](Ajan-Cagir -Rol 'lider' -Istem 'ISTEM-PLAN' -Klasor $kum -KayitKlasoru $kk -Etiket 'plan')
    Dogrula 'Engineering Managerʼın plan isteminde yok (plan "YARDIM:" satırlarını kullanır)' (-not ((Son-Istem $kk 'plan-*.istem.md') -match 'EKİPTEN YARDIM İSTEME'))
    [void](Ajan-Cagir -Rol 'lider' -Istem 'ISTEM-KABUL' -Klasor $kum -KayitKlasoru $kk -Etiket 'kabul')
    Dogrula 'Engineering Managerʼın kabul isteminde var' ((Son-Istem $kk 'kabul-*.istem.md') -match 'EKİPTEN YARDIM İSTEME')
    [void](Ajan-Cagir -Rol 'sorun-giderici' -Istem 'ISTEM-COZUM' -Klasor $kum -KayitKlasoru $kk -Etiket 'cozum')
    Dogrula 'Incident Managerʼın isteminde yok' (-not ((Son-Istem $kk 'cozum-*.istem.md') -match 'EKİPTEN YARDIM İSTEME'))
    $script:AktifGorev = ''
    [void](Ajan-Cagir -Rol 'gelistirici' -Istem 'ISTEM-SOHBET' -Klasor $kum -KayitKlasoru $kk -Etiket 'sohbet')
    Dogrula 'görevsiz (sohbet) çağrıda yok' (-not ((Son-Istem $kk 'sohbet-*.istem.md') -match 'EKİPTEN YARDIM'))
    $script:AktifGorev = $g.id; $Ayar.yardimlasma.etkin = $false
    [void](Ajan-Cagir -Rol 'gelistirici' -Istem 'ISTEM-KAPALI' -Klasor $kum -KayitKlasoru (Join-Path $kum 'kayit-i1b') -Etiket 'gelistirme')
    Dogrula 'ayar kapalıyken eklenmez' (-not ((Son-Istem (Join-Path $kum 'kayit-i1b') 'gelistirme-*.istem.md') -match 'EKİPTEN YARDIM'))
    $Ayar.yardimlasma.etkin = $true; $script:AktifGorev = ''

    # ------------------------------------------------------------ A
    Write-Host ''; Write-Host 'A1: Software Developer iş sırasında yardım istiyor (adım başarısız sayılmaz)'
    $g = Test-Gorevi '9302-akis' 'gelistirme'
    Yanit ("Ekran kodunu yazdım ama test edemiyorum." + (Yardim-Blogu 'Flutter SDK kur ve flutter test çalışsın' 'sistem'))
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    Dogrula 'aşama yardim, dönüş gelistirme, deneme 0' ($d.asama -eq 'yardim' -and $d.yardim_donus_asama -eq 'gelistirme' -and [int]$d.deneme -eq 0 -and -not $d.sonraki_deneme) "$($d.asama)/$($d.yardim_donus_asama)/$($d.deneme)"
    Dogrula 'yardim-istek-1.md yazıldı; geçmişte "Software Developer yardım istedi", "deneme başarısız" yok' ((Test-Path (Join-Path (Gorev-Klasoru $g.id) 'yardim-istek-1.md')) -and ((Olaylar $d) -contains 'Software Developer yardım istedi') -and -not ((Olaylar $d) -contains 'deneme başarısız'))
    Dogrula 'isteğin içeriği kaydedildi' ($d.yardim_isteyen -eq 'gelistirici' -and $d.yardim_istek -match 'Flutter SDK' -and [int]$d.yardim_sayisi -eq 1)
    Dogrula 'yardim etkin aşama (döngü seçebilir)' ($AktifAsamalar -contains $d.asama)

    Write-Host ''; Write-Host 'A2: Engineering Manager ATA -> System Administratorʼa yardım işi'
    $once = Gorev-Sayisi
    Yanit "KARAR: ATA`nKIM: sistem`nBASLIK: Flutter SDK kurulumu`n`n## Gerekçe`nKurulum sistemin işi.`n`n## İş`nFlutter SDK'yı kur ve PATH'e ekle.`n`n## Kabul`n- flutter --version çalışır"
    Gorev-Ilerlet $d
    $d = Gorev-Oku $g.id
    $yid = @($d.yardim_bekleyen)[0]
    $y = $null; if ($yid) { $y = Gorev-Oku $yid }
    Dogrula 'görev yardım bekliyor, bir yardım işi açıldı' ($d.asama -eq 'yardim_bekliyor' -and @($d.yardim_bekleyen).Count -eq 1 -and (Gorev-Sayisi) -eq ($once + 1)) "$($d.asama)"
    Dogrula 'yardım işi: altyapı, öncelik 1, ana_gorev bağlı, başlık' ($y -and $y.tip -eq 'altyapi' -and [int]$y.oncelik -eq 1 -and $y.ana_gorev -eq $g.id -and $y.baslik -eq 'Flutter SDK kurulumu')
    Dogrula 'yardım işinin tanımında açan ve iş var' ((Gorev-Metni $y) -match 'Engineering Manager \(Software Developer istedi\) açtı' -and (Gorev-Metni $y) -match "Flutter SDK'yı kur")
    Dogrula 'yardim-karar-1.md yazıldı' (Test-Path (Join-Path (Gorev-Klasoru $g.id) 'yardim-karar-1.md'))
    Dogrula 'beklerken seçilmez' (-not ((Siradaki-Gorev) -and (Siradaki-Gorev).id -eq $g.id))

    Write-Host ''; Write-Host 'A3: yardım işi bitince görev geliştirmeden sürer, sonuç sonraki istemde'
    Yardim-Bekleyenleri-Kontrol
    Dogrula 'yardım bitmeden sürmez' ((Gorev-Oku $g.id).asama -eq 'yardim_bekliyor')
    $y.asama = 'tamam'; Ayarla $y 'ozet' 'Flutter 3.38 kuruldu; flutter test çalışıyor.'; Gorev-Kaydet $y
    Metin-Yaz (Join-Path (Gorev-Klasoru $yid) 'sonuc.md') "# Sonuç`n`nflutter --version: 3.38"
    Yardim-Bekleyenleri-Kontrol
    $d = Gorev-Oku $g.id
    $ys = Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'yardim-sonuclari.md')
    Dogrula 'aşama gelistirme, geçmişte "yardım geldi"' ($d.asama -eq 'gelistirme' -and ((Olaylar $d) -contains 'yardım geldi')) "$($d.asama)"
    Dogrula 'yardim-sonuclari.md özet ve sonucu içeriyor' ($ys -match 'Flutter 3.38 kuruldu' -and $ys -match 'flutter --version: 3.38')
    Yanit 'Kod tamam.'
    Gorev-Ilerlet $d
    $d = Gorev-Oku $g.id
    $ist = Son-Istem (Tur-Klasoru $d) 'gelistirme-*.istem.md'
    Dogrula 'Software Developer yeniden çalıştı, isteminde EKİPTEN GELEN YARDIM ve sonuç var' ($ist -match 'EKİPTEN GELEN YARDIM' -and $ist -match 'Flutter 3.38 kuruldu')
    Dogrula 'adım normal ilerledi (kontrol)' ($d.asama -eq 'kontrol') "$($d.asama)"

    # ------------------------------------------------------------ K
    Write-Host ''; Write-Host 'K1: Code Reviewer yardım istiyor, Engineering Manager YANIT veriyor -> denetim yeniden'
    $g = Test-Gorevi '9303-yanit' 'denetim' @{ dal = 'ekip/9303'; temel_commit = $temel; calisma_klasoru = $repo; gelistirici = 'claude/sahte-gelistirici' }
    Model-Yanit 'sahte-denetci' ("KARAR: DUZELT`n`nTest sonucu görmeden onaylayamam." + (Yardim-Blogu 'flutter test sonucunu kim üretecek?'))
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    Dogrula 'Code Reviewerʼın isteği: aşama yardim, dönüş denetim, yeni tur açılmadı' ($d.asama -eq 'yardim' -and $d.yardim_donus_asama -eq 'denetim' -and [int]$d.tur -eq 1 -and $d.yardim_isteyen -eq 'denetci') "$($d.asama) tur=$($d.tur)"
    Model-Yanitlari-Sil
    Yanit "KARAR: YANIT`n`n## Gerekçe`nx`n`n## Yanıt`nTest sonucu kontrol.md içinde; onu kullan."
    Gorev-Ilerlet $d
    $d = Gorev-Oku $g.id
    Dogrula 'aşama denetim, yanıt yardım sonuçlarında' ($d.asama -eq 'denetim' -and (Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'yardim-sonuclari.md')) -match 'kontrol.md içinde') "$($d.asama)"
    Dogrula 'geçmişte "Engineering Manager yanıtladı"' ((Olaylar $d) -contains 'Engineering Manager yanıtladı')

    Write-Host ''; Write-Host 'K2: KULLANICI -> soru; kullanıcı yanıtlayınca kaldığı aşamadan (plan değil)'
    $g = Test-Gorevi '9304-kullanici' 'gelistirme'
    Yanit ("Kod hazır." + (Yardim-Blogu 'GitHub erişim izni gerekiyor'))
    Gorev-Ilerlet $g
    Yanit "KARAR: KULLANICI`n`n## Kullanıcıya`nDepoya yazma izni verir misin?"
    Gorev-Ilerlet (Gorev-Oku $g.id)
    $d = Gorev-Oku $g.id
    Dogrula 'bekliyor_kullanici, soru_donus_asama gelistirme, sorular.md' ($d.asama -eq 'bekliyor_kullanici' -and $d.soru_donus_asama -eq 'gelistirme' -and (Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'sorular.md')) -match 'yazma izni')
    # E03 (#0197): bildirim başlığı TR/EN kataloğundan (notify.managerQuestion.title), EN varsayılan; iki dilin öneki de kabul
    $soruOnekleri = @(foreach ($dil in @('en', 'tr')) {
        $kat = [IO.File]::ReadAllText((Join-Path $Kaynak "lang\$dil.json"), $bom) | ConvertFrom-Json
        ([string]$kat.'notify.managerQuestion.title') -replace '\{TITLE\}.*$', '' })
    Dogrula 'bildirim "Engineering Manager soru soruyor" (katalog başlığı, EN / TR)' (@(Bildirimler | Where-Object { $b = [string]$_.baslik; $_.metin -match '9304' -and @($soruOnekleri | Where-Object { $_ -and $b.StartsWith($_) }).Count -gt 0 }).Count -eq 1) (($soruOnekleri -join ' | '))
    Start-Sleep -Milliseconds 1100
    $f = Join-Path (Gorev-Klasoru $g.id) 'gorev.md'; Metin-Yaz $f ((Metin-Oku $f) + "`n### Yanıt`nİzin verdim.")
    Bekleyenleri-Kontrol
    $d = Gorev-Oku $g.id
    Dogrula 'yanıttan sonra aşama gelistirme' ($d.asama -eq 'gelistirme' -and -not $d.soru_donus_asama) "$($d.asama)"

    Write-Host ''; Write-Host 'K3: ISE_ALIM -> İK işe alım yardım işi'
    $g = Test-Gorevi '9305-isealim' 'gelistirme'
    Yanit ("x" + (Yardim-Blogu 'Seslendirme gerekiyor'))
    Gorev-Ilerlet $g
    Yanit "KARAR: ISE_ALIM`nARANAN: Türkçe seslendirme sanatçısı`nBASLIK: Seslendirme`n`n## İş`nAna menü için 3 cümle seslendir.`n`n## Kabul`n- 3 WAV"
    Gorev-Ilerlet (Gorev-Oku $g.id)
    $d = Gorev-Oku $g.id; $y = Gorev-Oku (@($d.yardim_bekleyen)[0])
    Dogrula 'yardım işi uzman, ise_alim_aranan dolu, hedef boş' ($d.asama -eq 'yardim_bekliyor' -and $y.tip -eq 'uzman' -and $y.ise_alim_aranan -eq 'Türkçe seslendirme sanatçısı' -and -not $y.hedef_rol)

    Write-Host ''; Write-Host 'K4: geçersiz atama (Software Developerʼa) -> yanıt olarak iletilir'
    $g = Test-Gorevi '9306-gecersiz' 'gelistirme'
    Yanit ("x" + (Yardim-Blogu 'şu fonksiyonu yaz'))
    Gorev-Ilerlet $g
    $once = Gorev-Sayisi
    Yanit "KARAR: ATA`nKIM: gelistirici`n`n## İş`nBunu kendin yaz: hesapla() fonksiyonunu ekle."
    Gorev-Ilerlet (Gorev-Oku $g.id)
    $d = Gorev-Oku $g.id
    Dogrula 'yeni görev açılmadı, aşama gelistirme, iş metni yanıt olarak geldi' ((Gorev-Sayisi) -eq $once -and $d.asama -eq 'gelistirme' -and (Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'yardim-sonuclari.md')) -match 'hesapla\(\)')

    Write-Host ''; Write-Host 'K5: yardım hakkı dolunca istek normal başarısızlık sayılır'
    $g = Test-Gorevi '9307-hak' 'gelistirme' @{ yardim_sayisi = 4 }
    Yanit ("x" + (Yardim-Blogu 'yine yardım'))
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    Dogrula 'aşama gelistirme, deneme 1' ($d.asama -eq 'gelistirme' -and [int]$d.deneme -eq 1 -and [string]$d.son_hata -match 'yardım hakkı doldu') "$($d.asama)/$($d.deneme)"

    Write-Host ''; Write-Host 'K6: zincir sınırında Engineering Manager yeni yardım işi açamaz'
    $p1 = Test-Gorevi '9308-ana' 'yardim_bekliyor'
    $p2 = Test-Gorevi '9309-yardim1' 'gelistirme' @{ tip = 'uzman'; ana_gorev = '9308-ana' }
    $p3 = Test-Gorevi '9310-yardim2' 'gelistirme' @{ tip = 'uzman'; ana_gorev = '9309-yardim1'; sorumlu = 'tasarimci-ui' }
    Model-Yanit 'sahte-tasarimci' ("x" + (Yardim-Blogu 'kurulum lazım' 'sistem'))
    Gorev-Ilerlet $p3
    Model-Yanitlari-Sil
    $once = Gorev-Sayisi
    Yanit "KARAR: ATA`nKIM: sistem`n`n## İş`nKur.`n`n## Yanıt`nZincir sınırı; elindekiyle bitir."
    Gorev-Ilerlet (Gorev-Oku $p3.id)
    $d = Gorev-Oku $p3.id
    Dogrula 'yeni görev yok, yanıtla geri döndü' ((Gorev-Sayisi) -eq $once -and $d.asama -eq 'gelistirme') "$($d.asama)"

    # ------------------------------------------------------------ P
    Write-Host ''; Write-Host 'P1: plan ön işleri (YARDIM: satırları) -> geliştirmeden önce açılır'
    $g = Test-Gorevi '9311-plan' 'plan'
    $once = Gorev-Sayisi
    Yanit "KARAR: PLAN_HAZIR`nEK_INCELEME: tester`nYARDIM: sistem | Flutter SDK kur`nYARDIM: tester | test senaryolarını hazırla`nYARDIM: gelistirici | geçersiz satır`n`n## Özet`nplan"
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    # Planlama katmanı (planlama.ps1): QA testi açıkken EK_INCELEME: tester ayrı inceleme olmaz, QA Engineerʼın test aşamasına katılır
    Dogrula 'plan.md yazıldı; tester QA test aşamasında (ek incelemede değil)' ((Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'plan.md')) -match 'YARDIM: sistem' -and $d.qa_testi -eq $true -and @($d.ek_inceleme) -notcontains 'tester')
    Dogrula 'iki ön iş açıldı (geçersiz satır atlandı), dönüş gelistirme' ($d.asama -eq 'yardim_bekliyor' -and @($d.yardim_bekleyen).Count -eq 2 -and (Gorev-Sayisi) -eq ($once + 2) -and $d.yardim_donus_asama -eq 'gelistirme')
    $tipler = @($d.yardim_bekleyen | ForEach-Object { (Gorev-Oku $_).tip }) -join ','
    Dogrula 'sistem -> altyapı, tester -> uzman' ($tipler -eq 'altyapi,uzman') $tipler
    foreach ($i in @($d.yardim_bekleyen)) { $x = Gorev-Oku $i; $x.asama = 'tamam'; Ayarla $x 'ozet' "bitti $i"; Gorev-Kaydet $x }
    Yardim-Bekleyenleri-Kontrol
    Dogrula 'ikisi de bitince geliştirme başlar' ((Gorev-Oku $g.id).asama -eq 'gelistirme')

    Write-Host ''; Write-Host 'P2: Engineering Manager kabulde tester istiyor -> değerlendirme adımı olmadan doğrudan yardım işi'
    Git-T -C $repo checkout -q -b ekip/9312
    [IO.File]::WriteAllText((Join-Path $repo 'b.txt'), "b`n", $ascii)
    $g = Test-Gorevi '9312-kabul' 'kabul' @{ dal = 'ekip/9312'; temel_commit = $temel; calisma_klasoru = $repo }
    Yanit ("KARAR: KABUL`nCOMMIT: x`nOZET: y" + (Yardim-Blogu 'uygulamayı 5 kullanıcıyla test et' 'tester'))
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id; $y = Gorev-Oku (@($d.yardim_bekleyen)[0])
    Dogrula 'doğrudan yardım işi (tester), dönüş kabul' ($d.asama -eq 'yardim_bekliyor' -and $d.yardim_donus_asama -eq 'kabul' -and $y.hedef_rol -eq 'tester' -and $y.kaynak_klasor -eq $repo) "$($d.asama) $($y.hedef_rol)"

    # ------------------------------------------------------------ T
    Write-Host ''; Write-Host 'T1: test sonrası ağaç temizliği (index korunur)'
    Git-T -C $repo add -A    # Software Developerʼın işi index'te (b.txt)
    [IO.File]::WriteAllText((Join-Path $repo 'a.txt'), "testçi bozdu`n", $ascii)
    [IO.File]::WriteAllText((Join-Path $repo 'tester-kalinti.txt'), "x`n", $ascii)
    $n = Test-Sonrasi-Agaci-Temizle $repo
    $durum = (Git-T -C $repo status --porcelain) -join ' | '
    Dogrula '2 değişiklik geri alındı, b.txt index''te kaldı' ($n -eq 2 -and (Test-Path (Join-Path $repo 'b.txt')) -and -not (Test-Path (Join-Path $repo 'tester-kalinti.txt')) -and ((Get-Content (Join-Path $repo 'a.txt')) -eq 'a') -and $durum -match '^A  b.txt') $durum

    Write-Host ''; Write-Host 'T2: Code Reviewer onaylar, QA Engineer ek incelemede tam yetkiyle çalışır ve düzeltme ister'
    $g = Test-Gorevi '9313-tester' 'denetim' @{ dal = 'ekip/9312'; temel_commit = $temel; calisma_klasoru = $repo; gelistirici = 'claude/sahte-gelistirici'; ek_inceleme = @('tester') }
    Model-Yanit 'sahte-denetci' "KARAR: ONAY`n`n## Bulgular`nyok"
    Model-Yanit 'sahte-tester' "KARAR: DUZELT`n`n## Test özeti`nKayıt ekranı çöküyor.`n`n## Simüle kullanıcı testi`n5 personadan 2'si tamamladı."
    Remove-Item -LiteralPath (Join-Path $kum 'cagrilar.log') -Force -ErrorAction SilentlyContinue
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    $tk = Join-Path (Gorev-Klasoru $g.id) 'tur1'
    $cagri = @(Get-Content (Join-Path $kum 'cagrilar.log') | Where-Object { $_ -match 'sahte-tester' })
    Dogrula 'tester tam yetkiyle çağrıldı' ($cagri.Count -eq 1 -and $cagri[0] -match 'bypassPermissions')
    Dogrula 'tester raporu test-raporu.md ve inceleme-tester.md' ((Test-Path (Join-Path $tk 'test-raporu.md')) -and (Test-Path (Join-Path $tk 'inceleme-tester.md')))
    Dogrula 'tester isteminde test klasörü (calisma\<no>-test) ve talimat var' ((Son-Istem $tk 'inceleme-tester-*.istem.md') -match '9313-tester-test' -and (Son-Istem $tk 'inceleme-tester-*.istem.md') -match 'simüle kullanıcı testi')
    Dogrula 'düzeltme istendi: yeni tur' ([int]$d.tur -eq 2 -and $d.asama -eq 'gelistirme' -and (Metin-Oku (Join-Path (Tur-Klasoru $d) 'geri-bildirim.md')) -match 'Kayıt ekranı çöküyor') "$($d.asama) tur=$($d.tur)"

    Write-Host ''; Write-Host 'T3: QA Engineer ek incelemede yardım isterse görev yardım akışına geçer'
    $g = Test-Gorevi '9314-tester-yardim' 'denetim' @{ dal = 'ekip/9312'; temel_commit = $temel; calisma_klasoru = $repo; gelistirici = 'claude/sahte-gelistirici'; ek_inceleme = @('tester') }
    Model-Yanit 'sahte-tester' ("Uygulamayı çalıştıramadım." + (Yardim-Blogu 'Android emülatörü kur' 'sistem'))
    Gorev-Ilerlet $g
    $d = Gorev-Oku $g.id
    Dogrula 'aşama yardim, isteyen tester, dönüş denetim' ($d.asama -eq 'yardim' -and $d.yardim_isteyen -eq 'tester' -and $d.yardim_donus_asama -eq 'denetim') "$($d.asama) $($d.yardim_isteyen)"
    Model-Yanitlari-Sil

    # ------------------------------------------------------------ Y: yardım hakkını sıfırlama (durum.ps1 -YardimSifirla)
    # durum.ps1 ayrı süreçte, kum havuzunun kendi kopyasıyla çalışır ($KatId boşsa ana kat). Sarmalayıcı panelinkiyle aynı
    # (ofis.ps1 > Betik-Calistir): hata "HATA: <mesaj>" satırı olarak basılır, çıkış kodu 1
    function Durum-Calistir([string]$ArgMetni, [string]$KatId = '') {
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $komut = "`$ErrorActionPreference = 'Stop'; try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}; try { & '" + (Join-Path $kum 'durum.ps1') + "' $ArgMetni; exit 0 } catch { [Console]::Out.WriteLine('HATA: ' + `$_.Exception.Message); exit 1 }"
        $eskiKat = $env:AIEKIP_KAT
        if ($KatId) { $env:AIEKIP_KAT = $KatId } else { Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue }
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $c = (& $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $komut 2>&1 | Out-String); $kod = $LASTEXITCODE }
        finally { $ErrorActionPreference = $eap; if ($eskiKat) { $env:AIEKIP_KAT = $eskiKat } else { Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue } }
        return [pscustomobject]@{ kod = $kod; cikti = [string]$c }
    }
    function Karma([string]$Yol) { return (Get-FileHash -LiteralPath $Yol -Algorithm SHA256).Hash }
    function Yedekler([string]$Klasor) { return @(Get-ChildItem -LiteralPath $Klasor -Filter 'durum.yardim-sifirla-*.bak.json' -File -ErrorAction SilentlyContinue) }
    function Tum-Yedekler { return @(Get-ChildItem -LiteralPath $kum -Recurse -Filter 'durum.yardim-sifirla-*.bak.json' -File -ErrorAction SilentlyContinue) }
    # Virgül şart: tek öğeli dizi işlevden dönerken açılır ve PS 5.1'de [pscustomobject]'in .Count'u yoktur ($null döner)
    function Sifirlama-Olayi($G) { return ,@(@($G.gecmis) | Where-Object { $_ -and [string]$_.olay -eq 'ekip içi yardım hakkı sıfırlandı' }) }
    $hakHatasi = 'Backend Developer çalışamadı: yardım istendi (yine yardım) ' + "($script:YardimHakkiDolduMetni)"
    $olayY = { param([string]$Olay, [string]$Ayrinti, [string]$Asama) [pscustomobject][ordered]@{ zaman = (Simdi); asama = $Asama; tur = 1; olay = $Olay; ayrinti = $Ayrinti } }
    $ileri = (Get-Date).AddMinutes(30).ToString('o')

    Write-Host ''; Write-Host 'Y1: yardım hakkı yüzünden başarısız: sayaç 0, deneme geri verilir, beklemez, yedek ve geçmiş'
    $g = Test-Gorevi '9320-ys-hak' 'gelistirme' @{ yardim_sayisi = 4; deneme = 2; sonraki_deneme = $ileri; son_hata = $hakHatasi
        gecmis = @((& $olayY 'deneme başarısız' $hakHatasi 'gelistirme')) }
    $r = Durum-Calistir "-YardimSifirla 9320"
    $d = Gorev-Oku $g.id
    $yd = Yedekler (Gorev-Klasoru $g.id)
    Dogrula 'komut başarılı, çıktı 4/4 → 0/4 ve deneme geri verildi' ($r.kod -eq 0 -and $r.cikti -match 'yardım hakkı sıfırlandı: 4/4 → 0/4' -and $r.cikti -match 'deneme hakları geri verildi') (($r.cikti -split "`n" | Select-Object -First 2) -join ' / ')
    Dogrula 'yardim_sayisi 0, deneme 0, sonraki_deneme boş, aşama aynı, tur aynı' ([int]$d.yardim_sayisi -eq 0 -and [int]$d.deneme -eq 0 -and -not $d.sonraki_deneme -and $d.asama -eq 'gelistirme' -and [int]$d.tur -eq 1) "$($d.yardim_sayisi)/$($d.deneme)/$($d.asama)"
    Dogrula 'yedek oluştu ve içinde eski sayaç (4) var' ($yd.Count -eq 1 -and [int](Json-Oku $yd[0].FullName).yardim_sayisi -eq 4) "$($yd.Count) yedek"
    $o = Sifirlama-Olayi $d
    Dogrula 'geçmişte olay: önceki / sonraki değer, kullanıcı, geri verildi: evet' ($o.Count -eq 1 -and [string]$o[0].ayrinti -match '^kullanıcı: yardım sayacı 4 → 0' -and [string]$o[0].ayrinti -match 'geri verildi: evet') ([string]$o[0].ayrinti)

    Write-Host ''; Write-Host 'Y2: son hata yardım hakkıyla ilgisiz: yalnız sayaç sıfırlanır'
    $g = Test-Gorevi '9321-ys-ilgisiz' 'gelistirme' @{ yardim_sayisi = 3; deneme = 2; sonraki_deneme = $ileri; son_hata = 'Full-Stack Developer çalışamadı: derleme hatası'
        gecmis = @((& $olayY 'deneme başarısız' 'Full-Stack Developer çalışamadı: derleme hatası' 'gelistirme')) }
    $once = Gorev-Oku $g.id
    $r = Durum-Calistir "-YardimSifirla '9321-ys-ilgisiz'"
    $d = Gorev-Oku $g.id
    Dogrula 'tam klasör adıyla da çalışır; sayaç 0' ($r.kod -eq 0 -and [int]$d.yardim_sayisi -eq 0) "kod $($r.kod)"
    Dogrula 'deneme, sonraki_deneme, son_hata ve aşama değişmedi' ([int]$d.deneme -eq 2 -and [string]$d.sonraki_deneme -eq [string]$once.sonraki_deneme -and [string]$d.son_hata -eq [string]$once.son_hata -and $d.asama -eq 'gelistirme')
    $o = Sifirlama-Olayi $d
    Dogrula 'olay: geri verildi: hayır; çıktı bunu söylüyor' ($o.Count -eq 1 -and [string]$o[0].ayrinti -match 'geri verildi: hayır' -and $r.cikti -match 'yardım hakkıyla ilgili değil')

    Write-Host ''; Write-Host 'Y3: yardım hakkı yüzünden takılan iş sürdürülür (son_hata kesilmiş; kök neden geçmişte)'
    $kesik = "'Geliştirme' aşaması 4 denemede tamamlanamadı: Backend Developer çalışamadı: " + ('x' * 120) + '...'
    $g = Test-Gorevi '9322-ys-takildi' 'takildi' @{ takildi_asama = 'gelistirme'; yardim_sayisi = 4; deneme = 4; son_hata = $kesik
        gecmis = @((& $olayY 'deneme başarısız' $hakHatasi 'gelistirme'), (& $olayY 'takıldı' $kesik 'gelistirme')) }
    $r = Durum-Calistir "-YardimSifirla 9322"
    $d = Gorev-Oku $g.id
    Dogrula 'aşama artık takildi değil (gelistirme), deneme 0, sayaç 0, tur aynı' ($r.kod -eq 0 -and $d.asama -eq 'gelistirme' -and [int]$d.deneme -eq 0 -and [int]$d.yardim_sayisi -eq 0 -and [int]$d.tur -eq 1) "$($d.asama)/$($d.deneme)"
    Dogrula 'geçmiş: sıfırlama olayı (sürdürüldü) ve "kullanıcı devam ettirdi"' ((Sifirlama-Olayi $d).Count -eq 1 -and [string](Sifirlama-Olayi $d)[0].ayrinti -match 'sürdürüldü' -and (Olaylar $d) -contains 'kullanıcı devam ettirdi')
    Dogrula 'çıktı: iş takıldığı yerden sürüyor' ($r.cikti -match 'takıldığı yerden sürüyor')

    Write-Host ''; Write-Host 'Y4: başka nedenle takılan iş takılı kalır'
    $tk4 = "'Kontrol ediliyor' aşaması 4 denemede tamamlanamadı: derleme hatası"
    $g = Test-Gorevi '9323-ys-takildi-baska' 'takildi' @{ takildi_asama = 'kontrol'; yardim_sayisi = 2; deneme = 4; son_hata = $tk4
        gecmis = @((& $olayY 'deneme başarısız' 'derleme hatası' 'kontrol'), (& $olayY 'takıldı' $tk4 'kontrol')) }
    $r = Durum-Calistir "-YardimSifirla 9323"
    $d = Gorev-Oku $g.id
    Dogrula 'aşama takildi, deneme 4, sayaç 0' ($r.kod -eq 0 -and $d.asama -eq 'takildi' -and [int]$d.deneme -eq 4 -and [int]$d.yardim_sayisi -eq 0 -and -not ((Olaylar $d) -contains 'kullanıcı devam ettirdi')) "$($d.asama)/$($d.deneme)"

    Write-Host ''; Write-Host 'Y5: iş yürütülüyor (görev kilidi tutuluyor): hiçbir şeye dokunulmaz'
    $g = Test-Gorevi '9324-ys-kilitli' 'gelistirme' @{ yardim_sayisi = 4; deneme = 2; sonraki_deneme = $ileri; son_hata = $hakHatasi }
    $dj = Join-Path (Gorev-Klasoru $g.id) 'durum.json'
    $k0 = Karma $dj
    $gm = Gorev-Kilidi-Al $g.id
    try { $r = Durum-Calistir "-YardimSifirla 9324" } finally { Gorev-Kilidi-Birak $gm }
    $d = Gorev-Oku $g.id
    Dogrula 'komut hata verdi: "yürütülüyor ... dokunulmadı"' ($r.kod -ne 0 -and $r.cikti -match 'yürütülüyor' -and $r.cikti -match 'dokunulmadı') (($r.cikti -split "`n" | Where-Object { $_ -match 'yürütülüyor' } | Select-Object -First 1))
    Dogrula 'durum.json bayt bayt aynı, yedek yok, olay yok' ((Karma $dj) -eq $k0 -and (Yedekler (Gorev-Klasoru $g.id)).Count -eq 0 -and (Sifirlama-Olayi $d).Count -eq 0)
    $r = Durum-Calistir "-YardimSifirla 9324"
    Dogrula 'kilit bırakılınca sıfırlama yapılır' ($r.kod -eq 0 -and [int](Gorev-Oku $g.id).yardim_sayisi -eq 0)

    Write-Host ''; Write-Host 'Y6: geçersiz ya da bulunamayan görev no'
    $yOnce = (Tum-Yedekler).Count
    $r1 = Durum-Calistir "-YardimSifirla 9399"
    $r2 = Durum-Calistir "-YardimSifirla '..\x'"
    Dogrula 'ikisi de "Görev bulunamadı" hatası, yeni yedek yok' ($r1.kod -ne 0 -and $r1.cikti -match 'Görev bulunamadı' -and $r2.kod -ne 0 -and $r2.cikti -match 'Görev bulunamadı' -and (Tum-Yedekler).Count -eq $yOnce) "kod $($r1.kod)/$($r2.kod)"

    Write-Host ''; Write-Host 'Y7: sayaç alanı yok: hata vermez, olay önceki değeri 0 kaydeder'
    $g = Test-Gorevi '9325-ys-alan-yok' 'plan'
    $r = Durum-Calistir "-YardimSifirla 9325"
    $d = Gorev-Oku $g.id; $o = Sifirlama-Olayi $d
    Dogrula 'başarılı, sayaç 0, olay "0 → 0"' ($r.kod -eq 0 -and [int]$d.yardim_sayisi -eq 0 -and $null -ne $d.PSObject.Properties['yardim_sayisi'] -and $o.Count -eq 1 -and [string]$o[0].ayrinti -match 'sayacı 0 → 0') "kod $($r.kod)"

    Write-Host ''; Write-Host 'Y8: kapanmış iş (tamam): değişiklik yok, bilgi mesajı'
    $g = Test-Gorevi '9326-ys-kapali' 'tamam' @{ yardim_sayisi = 4 }
    $dj = Join-Path (Gorev-Klasoru $g.id) 'durum.json'; $k0 = Karma $dj
    $r = Durum-Calistir "-YardimSifirla 9326"
    Dogrula 'başarılı çıkış, "kapanmış" mesajı, dosya aynı, yedek yok' ($r.kod -eq 0 -and $r.cikti -match 'kapanmış' -and (Karma $dj) -eq $k0 -and (Yedekler (Gorev-Klasoru $g.id)).Count -eq 0) "kod $($r.kod)"

    Write-Host ''; Write-Host 'Y9: hata metni tek kaynak; tespit büyük / küçük harf ve ı / i duyarsız'
    Dogrula 'sabit metin birebir: "ekip içi yardım hakkı doldu"; ekip.ps1 onu kullanıyor' ($script:YardimHakkiDolduMetni -ceq 'ekip içi yardım hakkı doldu' -and ([IO.File]::ReadAllText((Join-Path $Kaynak 'ekip.ps1'), $bom)).Contains('$Hata = "$Hata ($script:YardimHakkiDolduMetni)"'))
    Dogrula 'Türkçe karakterli: "Yardım hakkı doldu" ve "EKİP İÇİ YARDIM HAKKI DOLDU" tanınır' ((Yardim-Hakki-Hatasi-Mi 'X çalışamadı (Yardım hakkı doldu)') -and (Yardim-Hakki-Hatasi-Mi 'EKİP İÇİ YARDIM HAKKI DOLDU'))
    Dogrula 'ı''sız / büyük I''lı: "yardim hakki doldu" ve "YARDIM HAKKI DOLDU" tanınır' ((Yardim-Hakki-Hatasi-Mi 'yardim hakki doldu') -and (Yardim-Hakki-Hatasi-Mi 'YARDIM HAKKI DOLDU'))
    Dogrula 'ilgisiz ve boş metin tanınmaz' (-not (Yardim-Hakki-Hatasi-Mi 'derleme hatası') -and -not (Yardim-Hakki-Hatasi-Mi '') -and -not (Yardim-Hakki-Hatasi-Mi 'yardım istendi'))

    # ------------------------------------------------------------ YP: panel ucu (/api/yardim-sifirla), kat ve düğme
    Write-Host ''; Write-Host 'YP1: ofis.ps1 ucu tanımlı, kısıtlı hesap listesinde, sınır bilgisi durumda'
    $ofisYol = Join-Path $Kaynak 'ofis\ofis.ps1'
    $ofisMetni = [IO.File]::ReadAllText($ofisYol, $bom)
    Dogrula 'POST /api/yardim-sifirla yolu tanımlı' ($ofisMetni.Contains('''/api/yardim-sifirla'' { $r = Eylem-YardimSifirla $v }'))
    Dogrula 'kısıtlı hesap 403 listesinde' ($ofisMetni.Contains('''/api/kota-sifirla'', ''/api/yardim-sifirla'') -contains $yol'))
    Dogrula 'Durum-Uret: yardimlasma.en_fazla (yoksa 20)' ($ofisMetni -match 'yardimlasma = \[ordered\]@\{ en_fazla = ' -and $ofisMetni -match "gorev_basina_en_fazla'\) \} else \{ 20 \}")
    $hata = $null
    $agac = [System.Management.Automation.Language.Parser]::ParseFile($ofisYol, [ref]$null, [ref]$hata)
    foreach ($ad in @('Eylem-YardimSifirla', 'Metin-Alani', 'Ozellik', 'Gorev-Klasoru-Bul', 'Ps-Tirnak')) {
        $f = $agac.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $ad }.GetNewClosure(), $true)
        if (-not $f) { throw "ofis.ps1 içinde $ad bulunamadı" }
        . ([scriptblock]::Create($f.Extent.Text))
    }
    # Panelin Betik-Calistir'i yerine: durum.ps1'i seçili katın ortamında (ofis.ps1 > Kat-Sec AIEKIP_KAT'ı böyle ayarlar) gerçekten çalıştırır
    $script:ApiKat = ''; $script:ApiCagri = @()
    function Betik-Calistir([string]$Betik, [string]$ArgMetni) {
        $script:ApiCagri += "$Betik $ArgMetni"
        $s = Durum-Calistir $ArgMetni $script:ApiKat
        $m = [regex]::Match($s.cikti, '(?m)^HATA: (.+)$')
        return [ordered]@{ basarili = ($s.kod -eq 0); cikti = $s.cikti.Trim(); hata = $(if ($m.Success) { $m.Groups[1].Value } else { '' }) }
    }
    $g = Test-Gorevi '9327-ys-api' 'gelistirme' @{ yardim_sayisi = 4; deneme = 1; son_hata = $hakHatasi }
    $u = Eylem-YardimSifirla ([pscustomobject]@{ id = ' 9327-ys-api ' })
    Dogrula 'geçerli id: durum.ps1 -YardimSifirla tırnaklı çağrılır, sayaç 0' ($u.basarili -and $script:ApiCagri[-1] -eq "durum.ps1 -YardimSifirla '9327-ys-api'" -and [int](Gorev-Oku $g.id).yardim_sayisi -eq 0) ([string]$script:ApiCagri[-1])
    $gm = Gorev-Kilidi-Al $g.id
    try { $u = Eylem-YardimSifirla ([pscustomobject]@{ id = '9327-ys-api' }) } finally { Gorev-Kilidi-Birak $gm }
    Dogrula 'kilitli görevde yanıt başarısız ve mesaj "yürütülüyor"' (-not $u.basarili -and [string]$u.hata -match 'yürütülüyor') ([string]$u.hata)
    $cagriOnce = $script:ApiCagri.Count; $yOnce = (Tum-Yedekler).Count
    foreach ($kotu in @($null, '', '..\x', '9137', '9327', '9327-ys-api;x', '9399-yok')) {
        $m = ''; try { [void](Eylem-YardimSifirla ([pscustomobject]@{ id = $kotu })) } catch { $m = $_.Exception.Message }
        Dogrula "geçersiz id reddedilir: '$kotu'" ($m -match '^HTTP:40[04]:') $m
    }
    Dogrula 'geçersiz id''lerde betik çalışmadı, dosya değişmedi' ($script:ApiCagri.Count -eq $cagriOnce -and (Tum-Yedekler).Count -eq $yOnce)

    Write-Host ''; Write-Host 'YP2: X-Ofis-Kat: yalnız o katın görevi etkilenir'
    $katKok = Join-Path $kum 'katlar\deneme-kat'
    New-Item -ItemType Directory -Force $katKok | Out-Null
    foreach ($f in @('ayarlar.json', 'kadro.json', 'projeler.json')) { Copy-Item -LiteralPath (Join-Path $kum $f) -Destination $katKok }
    [IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), (([pscustomobject]@{ katlar = @(
        [pscustomobject]@{ id = 'ana'; ad = 'AI Ekip Ofisi'; kisa_ad = 'AI Ekip'; kat_no = 0; tur = 'ekip'; kok = '' },
        [pscustomobject]@{ id = 'deneme-kat'; ad = 'Deneme Katı'; kisa_ad = 'Deneme'; kat_no = 1; tur = 'ekip'; kok = 'katlar\deneme-kat' }) }) | ConvertTo-Json -Depth 5), $bom)
    $anaG = Test-Gorevi '9328-ys-kat' 'gelistirme' @{ yardim_sayisi = 4 }
    $katGorevKlasoru = Join-Path $katKok 'gorevler\9328-ys-kat'
    New-Item -ItemType Directory -Force $katGorevKlasoru | Out-Null
    Json-Yaz ([pscustomobject][ordered]@{ id = '9328-ys-kat'; baslik = 'Kat testi'; proje = 'test'; oncelik = 2; asama = 'gelistirme'; tur = 1; max_tur = 3; deneme = 0
        yardim_sayisi = 3; olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }) (Join-Path $katGorevKlasoru 'durum.json')
    $anaKarma = Karma (Join-Path (Gorev-Klasoru $anaG.id) 'durum.json')
    $eskiYolGorev = $script:YolGorev
    $script:YolGorev = Join-Path $katKok 'gorevler'; $script:ApiKat = 'deneme-kat'
    try { $u = Eylem-YardimSifirla ([pscustomobject]@{ id = '9328-ys-kat' }) } finally { $script:YolGorev = $eskiYolGorev; $script:ApiKat = '' }
    $katD = Json-Oku (Join-Path $katGorevKlasoru 'durum.json')
    Dogrula 'katın görevi sıfırlandı, yedek ve olay katın klasöründe' ($u.basarili -and [int]$katD.yardim_sayisi -eq 0 -and (Yedekler $katGorevKlasoru).Count -eq 1 -and (Sifirlama-Olayi $katD).Count -eq 1) ([string]$u.hata)
    Dogrula 'ana kattaki aynı nolu göreve dokunulmadı' ((Karma (Join-Path (Gorev-Klasoru $anaG.id) 'durum.json')) -eq $anaKarma -and [int](Gorev-Oku $anaG.id).yardim_sayisi -eq 4 -and (Yedekler (Gorev-Klasoru $anaG.id)).Count -eq 0)

    Write-Host ''; Write-Host 'YP3: panel sayfalarında gösterge, düğme ve onay sorusu'
    # E02a (#0178): görünen metinler TR/EN kataloğuna taşındı; sayfa katalog anahtarını çağırır, TR metni lang\tr.json'da aynen durur.
    $trKatalog = [IO.File]::ReadAllText((Join-Path $Kaynak 'lang\tr.json'), $bom) | ConvertFrom-Json
    Dogrula 'TR kataloğunda yardım hakkı metinleri aynen' ($trKatalog.'panel.help.resetConfirmTitle' -eq 'Yardım hakkını sıfırla' -and $trKatalog.'panel.help.reset' -eq 'Yardım hakkını sıfırla ↺' -and $trKatalog.'panel.help.allowance' -eq 'Yardım hakkı: {USED}/{LIMIT}')
    foreach ($sayfa in @('panel.html', 'panel-innovation-lab.html')) {
        $p = [IO.File]::ReadAllText((Join-Path $Kaynak "ofis\$sayfa"), $bom)
        Dogrula "${sayfa}: api('/api/yardim-sifirla', onay sorusu, düğme ve gösterge metni" ($p.Contains("api('/api/yardim-sifirla'") -and $p.Contains("onayla(dilMetni('panel.help.resetConfirmTitle'") -and $p.Contains("text: dilMetni('panel.help.reset'") -and $p.Contains("dilMetni('panel.help.allowance', 'Help allowance: {USED}/{LIMIT}', { USED: n, LIMIT: S })"))
        Dogrula "${sayfa}: ayrıntıda gösteriliyor; hak dolu ya da hata metninde vurgulu; kapanmış işte yok; sınır ayardan, yoksa 20" ($p.Contains('const yardimK = yardimBolumu(g);') -and $p.Contains("(dolu ? ' dikkat' : '')") -and $p.Contains('const dolu = n >= S || yardimHakkiDolduMu(g.son_hata);') -and $p.Contains("['tamam', 'reddedildi', 'iptal']") -and $p.Contains('veri.yardimlasma.en_fazla) || 20'))
        # Onay iptal edilirse istek gitmez: onayla(...) false dönünce api çağrılmadan çıkılır
        Dogrula "${sayfa}: onaylanmazsa istek gönderilmez" ($p -match "if \(!\(await onayla\(dilMetni\('panel\.help\.resetConfirmTitle'[^\n]*\)\)\) return;\s*\n\s*yardimIsleniyor = true")
    }
} catch {
    $script:Kalan++
    Write-Host ("  [HATA] Test çöktü: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
}

Write-Host ''
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -eq 0 -and -not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue }
else { Write-Host "Kum havuzu korundu: $kum (günlük: $(Join-Path $kum 'gunluk'))" }
exit $script:Kalan
