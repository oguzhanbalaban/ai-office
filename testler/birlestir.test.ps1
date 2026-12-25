<#
birlestir.test.ps1 - #0142 B2: Birleştir (birlestir.ps1, durum.ps1 -Birlestir, POST /api/birlestir).
Çevrimdışıdır: yapay zeka çağrılmaz, ekip döngüsü başlatılmaz, canlı ofise ve gerçek depolara dokunulmaz. %TEMP% altında bir kum
havuzu, geçici bir git deposu (main) ve sahte bir bare uzak depo (origin) kurulur. Gerekli: git.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\birlestir.test.ps1 [-Kaynak <betik klasörü>] [-Koru]

  U  uygunluk (panel): tamam + dal -> düğme görünür; kabul edilmemiş, dalsız, kapatılmış, geçersiz dal, zaten birleşik, ofisin
     kendi işi, sürmekte olan deneme -> görünmez; eskimiş "deneniyor" işareti engellemez
  T  test sayısı okuma: "x/y geçti", Jest, pytest, [GEÇTİ]/[KALDI], okunamayan çıktı; Türkçe I/İ, ı/i
  C  çakışma: main değişmez, çakışan dosya ve neden kayıtta
  K  kırık test: main değişmez, geçen/toplam kayıtta
  S  0 test ve tanımsız test komutu: birleştirme yapılmaz
  A  main'in açık olduğu ağaçta kaydedilmemiş değişiklik: main değişmez
  B  başarılı birleşme (açık main ağacında --ff-only): main ilerler, birleştirme commit'i, geçen/toplam, kayıt, düğme gizlenir
  Z  zaten birleşik ve silinmiş dal: hata yok, anlaşılır mesaj, main değişmez
  R  main hiçbir ağaçta açık değil: update-ref ile ilerler, açık ağaca dokunulmaz
  P  push yok: uzak deponun ref'leri değişmez; Birlestir-Git push / fetch / remote argümanında durur
  W  geçici worktree'ler temizlendi
  D  durum.ps1 -Birlestir ayrı süreçte: BIRLESTIR_SONUC satırı, main ilerler
  O  panel: ekip.ps1 dot-source, ofis.ps1 POST /api/birlestir ucu, kısıtlı hesap 403 listesi, birlestir alanı
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-birlestir-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$kum = Join-Path $ust 'motor'
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $ust"
$env:AIEKIP_KAT = ''
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
function Var-mi([string]$Metin, [string]$Aranan) { return ($Metin.IndexOf($Aranan, [StringComparison]::Ordinal) -ge 0) }
# Testin kendi git çağrıları (kurulum ve denetim). Param bloğu yok: -C, -q gibi argümanlar olduğu gibi $args'a gelir.
function Gt {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $o = & git @args 2>&1 | ForEach-Object { "$_" }; $script:GtKod = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    return ((@($o) -join "`n").Trim())
}

Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 12), $bom)
$uye = { param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad işleri" } }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'gelistirici' 'Full-Stack Developer')) }) | ConvertTo-Json -Depth 5), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), '{ "projeler": [ { "ad": "ofis-kendi", "klasor": "C:\\yok\\ayna", "kendi": true } ] }', $bom)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle

# ---- geçici depo (main) ve sahte bare uzak depo
$repo = Join-Path $ust 'depo'
$uzak = Join-Path $ust 'uzak.git'
New-Item -ItemType Directory -Force $repo | Out-Null
[void](Gt init -q $repo)
[void](Gt -C $repo symbolic-ref HEAD refs/heads/main)
foreach ($c in @(@('user.name', 'Test'), @('user.email', 'test@localhost'), @('core.autocrlf', 'false'))) { [void](Gt -C $repo config $c[0] $c[1]) }
function Yaz([string]$Goreli, [string]$Metin) { [IO.File]::WriteAllText((Join-Path $repo $Goreli), $Metin, $utf8) }
$kontrolTam = "@echo off`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n"
$kontrolKirik = "@echo off`r`necho [KALDI] bir test bilerek kirildi`r`necho Sonuc: 2/3 denetim gecti`r`nexit /b 1`r`n"
Yaz 'kontrol.cmd' $kontrolTam
Yaz 'c.txt' "ana`n"
[void](Gt -C $repo add -A); [void](Gt -C $repo commit -q -m ilk)
[void](Gt init -q --bare $uzak)
[void](Gt -C $repo remote add origin $uzak)
[void](Gt -C $repo push -q origin main)   # kurulum: uzak depoya ilk hal (Birleştir'in kendisi değil)
$uzakOnce = Gt -C $uzak for-each-ref
function Main { return (Gt -C $repo rev-parse refs/heads/main) }
# Dal: main'in o anki halinden açılır, $Islem ile değiştirilip commit edilir; kök ağaç yeniden main'e döner
function Dal-Kur([string]$Dal, [scriptblock]$Islem) {
    [void](Gt -C $repo checkout -q -b $Dal main)
    & $Islem
    [void](Gt -C $repo add -A); [void](Gt -C $repo commit -q -m "dal $Dal")
    [void](Gt -C $repo checkout -q main)
}
function Test-Gorevi([string]$Id, [hashtable]$Ek = @{}) {
    $gk = Gorev-Klasoru $Id
    New-Item -ItemType Directory -Force $gk | Out-Null
    Metin-Yaz (Join-Path $gk 'gorev.md') "# Test $Id`n`n## Açıklama`n`nDeneme işi.`n"
    $d = [ordered]@{ id = $Id; baslik = "Test $Id"; proje = 'test'; klasor = $repo; oncelik = 2; asama = 'tamam'; tur = 1; max_tur = 3
        deneme = 0; dal = "ekip/$Id"; commit = 'abc1234'; dogrulama = @('kontrol.cmd'); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }
    foreach ($k in $Ek.Keys) { $d[$k] = $Ek[$k] }
    Json-Yaz ([pscustomobject]$d) (Join-Path $gk 'durum.json')
    return (Gorev-Oku $Id)
}
function Birlestir-Olaylari($G) { return @(@($G.gecmis) | Where-Object { $_ -and ([string]$_.olay).StartsWith('Birleştir') }) }

try {
    # ------------------------------------------------------------ U
    Write-Host ''; Write-Host 'U: uygunluk (düğme görünür mü)'
    $g = Test-Gorevi '9901-uygun'
    $pb = Birlestir-Panel-Bilgisi $g
    Dogrula 'tamam + dal: düğme görünür, son sonuç yok' ($pb.uygun -and $null -eq $pb.son -and @($pb.Keys) -contains 'neden')
    Dogrula 'kabul edilmemiş iş: görünmez' (-not (Birlestir-Uygun (Test-Gorevi '9901-kabul' @{ asama = 'kabul' })).uygun)
    Dogrula 'onayı bekleyen iş: görünmez' (-not (Birlestir-Uygun (Test-Gorevi '9901-onay' @{ asama = 'onay_bekliyor' })).uygun)
    Dogrula 'dalı olmayan iş: görünmez' (-not (Birlestir-Uygun (Test-Gorevi '9901-dalsiz' @{ dal = '' })).uygun)
    Dogrula 'kapatılan iş ve iptal edilen iş: görünmez' (-not (Birlestir-Uygun (Test-Gorevi '9901-kapali' @{ kapatildi = [pscustomobject]@{ neden = 'artık gerekmiyor' } })).uygun -and -not (Birlestir-Uygun (Test-Gorevi '9901-iptal' @{ asama = 'iptal' })).uygun)
    Dogrula 'seçenek gibi başlayan / ".." içeren dal adı: görünmez' (-not (Birlestir-Uygun (Test-Gorevi '9901-tire' @{ dal = '--upload-pack=x' })).uygun -and -not (Birlestir-Uygun (Test-Gorevi '9901-nokta' @{ dal = 'ekip/../main' })).uygun -and -not (Birlestir-Dal-Gecerli-mi 'a b'))
    Dogrula 'ofisin kendi işi: görünmez (canlıya alınırken birleşir)' (-not (Birlestir-Uygun (Test-Gorevi '9901-kendi' @{ proje = 'ofis-kendi' })).uygun)
    $zb = Test-Gorevi '9901-zaten' @{ birlestirme = [pscustomobject]@{ durum = 'zaten_birlesik'; neden = 'x'; main_commit = 'abc'; zaman = (Simdi) } }
    $sb = Birlestir-Son $zb
    Dogrula 'zaten birleşik kayıt: görünmez, son sonuç okunur' (-not (Birlestir-Uygun $zb).uygun -and $sb.durum -eq 'zaten_birlesik' -and $sb.main_commit -eq 'abc')
    $taze = Test-Gorevi '9901-taze' @{ birlestirme = [pscustomobject]@{ durum = 'deneniyor'; zaman = (Simdi) } }
    $eski = Test-Gorevi '9901-eski' @{ birlestirme = [pscustomobject]@{ durum = 'deneniyor'; zaman = (Get-Date).AddDays(-2).ToString('o') } }
    Dogrula 'süren deneme: görünmez; eskimiş "deneniyor" işareti engellemez' (-not (Birlestir-Uygun $taze).uygun -and (Birlestir-Uygun $eski).uygun)
    $rd = Test-Gorevi '9901-red' @{ birlestirme = [pscustomobject]@{ durum = 'reddedildi'; neden = 'çakışma'; zaman = (Simdi) } }
    Dogrula 'reddedilen deneme sonrası düğme yeniden görünür' ((Birlestir-Uygun $rd).uygun)

    # ------------------------------------------------------------ T
    Write-Host ''; Write-Host 'T: test sayısı okuma'
    $t1 = Birlestir-Test-Say "  [GEÇTİ] a`n  [KALDI] b`nSonuç: 39/40 denetim geçti"
    $t2 = Birlestir-Test-Say "Tests:       1 failed, 4 passed, 5 total"
    $t3 = Birlestir-Test-Say "==== 5 passed, 1 failed, 2 errors in 0.3s ===="
    $t4 = Birlestir-Test-Say "  [GEÇTİ] a`n  [GEÇTİ] b`n  [KALDI] c"
    $t5 = Birlestir-Test-Say "hazır"
    Dogrula '"x/y geçti" biçimi (son özet satırı)' ($t1.okundu -and $t1.gecen -eq 39 -and $t1.toplam -eq 40)
    Dogrula 'Jest biçimi' ($t2.okundu -and $t2.gecen -eq 4 -and $t2.toplam -eq 5)
    Dogrula 'pytest biçimi (geçen + kalan + hata)' ($t3.okundu -and $t3.gecen -eq 5 -and $t3.toplam -eq 8)
    Dogrula '[GEÇTİ] / [KALDI] satırları' ($t4.okundu -and $t4.gecen -eq 2 -and $t4.toplam -eq 3)
    Dogrula 'sayı okunamayan çıktı: 0 test' (-not $t5.okundu -and $t5.toplam -eq 0)
    # Türkçe I/İ, ı/i (ekip ilkesi): büyük harfli "GEÇTİ" (İ) ve ASCII "GECTI" ayrı ayrı tanınır; "geçti" küçük harfle de
    $t6 = Birlestir-Test-Say "[GECTI] a`n[GEÇTİ] b"
    $t7 = Birlestir-Test-Say "SONUÇ: 2/2 DENETIM GEÇTI"
    Dogrula 'Türkçe I/İ: [GEÇTİ] ve [GECTI] sayılır; "GEÇTI" (noktasız I) büyük harfli özet okunur' ($t6.gecen -eq 2 -and $t6.toplam -eq 2 -and $t7.okundu -and $t7.toplam -eq 2)

    # ------------------------------------------------------------ C
    Write-Host ''; Write-Host 'C: çakışma'
    Dal-Kur 'ekip/9902-cakisma' { Yaz 'c.txt' "dal`n" }
    Yaz 'c.txt' "ana-2`n"; [void](Gt -C $repo commit -q -am 'main c.txt')
    $m0 = Main
    $g = Test-Gorevi '9902-cakisma'
    $s = Is-Birlestir $g
    $gd = Gorev-Oku '9902-cakisma'
    Dogrula 'çakışma: reddedildi, main değişmedi' ($s.durum -eq 'reddedildi' -and (Main) -eq $m0) "$($s.durum): $($s.neden)"
    Dogrula 'çakışma: çakışan dosya ve sade neden kayıtta' (@($gd.birlestirme.cakisan) -contains 'c.txt' -and (Var-mi ([string]$gd.birlestirme.neden) 'Çakışma var') -and (Var-mi ([string]$gd.birlestirme.neden) 'c.txt'))
    Dogrula 'çakışma: geçmişte "Birleştir: reddedildi"' (@(Birlestir-Olaylari $gd | Where-Object { [string]$_.olay -eq 'Birleştir: reddedildi' }).Count -eq 1)
    Dogrula 'çakışma: kök ağaç temiz kaldı' (-not (Gt -C $repo status --porcelain))

    # ------------------------------------------------------------ K
    Write-Host ''; Write-Host 'K: kırık test'
    Dal-Kur 'ekip/9903-kirik' { Yaz 'kontrol.cmd' $kontrolKirik; Yaz 'k.txt' "k`n" }
    $m0 = Main
    $s = Is-Birlestir (Test-Gorevi '9903-kirik')
    $gd = Gorev-Oku '9903-kirik'
    Dogrula 'kırık test: reddedildi, main değişmedi' ($s.durum -eq 'reddedildi' -and (Main) -eq $m0) "$($s.durum): $($s.neden)"
    Dogrula 'kırık test: geçen/toplam (2/3) ve neden kayıtta' ([int]$gd.birlestirme.gecen -eq 2 -and [int]$gd.birlestirme.toplam -eq 3 -and (Var-mi ([string]$gd.birlestirme.neden) '2/3'))
    Dogrula 'kırık test: test çıktısı görev klasöründe' (Var-mi (Metin-Oku (Join-Path (Gorev-Klasoru '9903-kirik') 'birlestir\test-1.txt')) '2/3')

    # ------------------------------------------------------------ S
    Write-Host ''; Write-Host 'S: 0 test'
    Dal-Kur 'ekip/9904-sifir' { Yaz 's.txt' "s`n" }
    $m0 = Main
    $s = Is-Birlestir (Test-Gorevi '9904-sifir' @{ dogrulama = @('echo hazir') })
    Dogrula '0 test koşan komut: birleştirme yok, neden "0 test"' ($s.durum -eq 'reddedildi' -and (Main) -eq $m0 -and (Var-mi $s.neden '0 test')) $s.neden
    $s = Is-Birlestir (Test-Gorevi '9904-tanimsiz' @{ dal = 'ekip/9904-sifir'; dogrulama = @() })
    Dogrula 'test komutu tanımsız: birleştirme yok' ($s.durum -eq 'reddedildi' -and (Main) -eq $m0 -and (Var-mi $s.neden 'Test komutu tanımlı değil')) $s.neden

    # ------------------------------------------------------------ A
    Write-Host ''; Write-Host 'A: açık main ağacında kaydedilmemiş değişiklik'
    Dal-Kur 'ekip/9905-basarili' { Yaz 'yeni.txt' "yeni dosya`n" }
    $m0 = Main
    Yaz 'c.txt' "kaydedilmemiş`n"
    $s = Is-Birlestir (Test-Gorevi '9905-basarili')
    Dogrula 'kirli main ağacı: reddedildi, main değişmedi, değişiklik yerinde' ($s.durum -eq 'reddedildi' -and (Main) -eq $m0 -and (Var-mi $s.neden 'kaydedilmemiş') -and ([IO.File]::ReadAllText((Join-Path $repo 'c.txt')) -eq "kaydedilmemiş`n")) $s.neden
    [void](Gt -C $repo checkout -- c.txt)

    # ------------------------------------------------------------ B
    Write-Host ''; Write-Host 'B: başarılı birleşme'
    $s = Is-Birlestir (Gorev-Oku '9905-basarili')
    $gd = Gorev-Oku '9905-basarili'
    $m1 = Main
    Dogrula 'testler geçti: birleştirildi, main ilerledi ve sonuçtaki commit''e eşit' ($s.durum -eq 'birlestirildi' -and $m1 -ne $m0 -and $m1 -eq $s.main_commit) "$($s.durum): $($s.neden)"
    $ebeveyn = @((Gt -C $repo rev-list --parents -n 1 $m1) -split ' ')
    Dogrula 'birleştirme commit''i (iki ebeveyn: eski main + dal)' ($ebeveyn.Count -eq 3 -and $ebeveyn -contains $m0 -and $ebeveyn -contains (Gt -C $repo rev-parse refs/heads/ekip/9905-basarili))
    Dogrula 'açık main ağacı ileri alındı (--ff-only), ağaç temiz' ((Gt -C $repo rev-parse HEAD) -eq $m1 -and (Test-Path (Join-Path $repo 'yeni.txt')) -and -not (Gt -C $repo status --porcelain))
    $olaylar = @(Birlestir-Olaylari $gd | ForEach-Object { [string]$_.olay })
    Dogrula 'kayıt: birlestirildi, main commit, 3/3, geçmişte "deneniyor" ve "birleştirildi"' ($gd.birlestirme.durum -eq 'birlestirildi' -and $gd.birlestirme.main_commit -eq $m1 -and [int]$gd.birlestirme.gecen -eq 3 -and [int]$gd.birlestirme.toplam -eq 3 -and $olaylar -contains 'Birleştir: deneniyor' -and $olaylar -contains 'Birleştir: main''e birleştirildi')
    Dogrula 'sade sonuç: yeni main commit''i ve geçen/toplam' ((Var-mi $s.neden $m1.Substring(0, 8)) -and (Var-mi $s.neden '3/3'))
    $pb = Birlestir-Panel-Bilgisi $gd
    Dogrula 'birleşen işte düğme gizlenir, son sonuç panelde' (-not $pb.uygun -and $pb.son.durum -eq 'birlestirildi' -and $pb.son.gecen -eq 3)

    # ------------------------------------------------------------ Z
    Write-Host ''; Write-Host 'Z: zaten birleşik ve silinmiş dal'
    $olaySay = @(Birlestir-Olaylari $gd).Count
    $s = Is-Birlestir $gd
    $gd2 = Gorev-Oku '9905-basarili'
    Dogrula 'birleşmiş işte yeniden basmak: hata yok, mesaj, main ve kayıt değişmedi' ($s.durum -eq 'uygun_degil' -and (Var-mi $s.neden 'zaten') -and (Main) -eq $m1 -and @(Birlestir-Olaylari $gd2).Count -eq $olaySay -and $gd2.birlestirme.durum -eq 'birlestirildi')
    $s = Is-Birlestir (Test-Gorevi '9905-yeniden' @{ dal = 'ekip/9905-basarili' })
    Dogrula 'kaydı olmayan ama main''de olan dal: zaten_birlesik, main değişmedi' ($s.durum -eq 'zaten_birlesik' -and (Main) -eq $m1 -and (Gorev-Oku '9905-yeniden').birlestirme.durum -eq 'zaten_birlesik') $s.neden
    $s = $null; $hata = ''
    try { $s = Is-Birlestir (Test-Gorevi '9906-silinmis') } catch { $hata = $_.Exception.Message }
    Dogrula 'silinmiş dal: hata yok, dal_yok, anlaşılır mesaj, main değişmedi' (-not $hata -and $s.durum -eq 'dal_yok' -and (Var-mi $s.neden 'artık yok') -and (Main) -eq $m1) "$hata $($s.neden)"

    # ------------------------------------------------------------ R
    Write-Host ''; Write-Host 'R: main hiçbir ağaçta açık değil (update-ref)'
    Dal-Kur 'ekip/9907-ref' { Yaz 'r.txt' "r`n" }
    [void](Gt -C $repo checkout -q -b baska main)
    $kokOnce = Gt -C $repo rev-parse HEAD
    $s = Is-Birlestir (Test-Gorevi '9907-ref')
    $m2 = Main
    Dogrula 'update-ref: main ilerledi, açık ağaç (baska) yerinde ve temiz' ($s.durum -eq 'birlestirildi' -and $m2 -eq $s.main_commit -and $m2 -ne $m1 -and (Gt -C $repo rev-parse HEAD) -eq $kokOnce -and (Gt -C $repo symbolic-ref --short HEAD) -eq 'baska' -and -not (Gt -C $repo status --porcelain)) "$($s.durum): $($s.neden)"
    [void](Gt -C $repo checkout -q main)

    # ------------------------------------------------------------ P
    Write-Host ''; Write-Host 'P: push yok'
    $korumaHata = ''
    foreach ($arg in @(@('push', 'origin', 'main'), @('fetch', 'origin'), @('remote', '-v'), @('-c', 'x=y', 'push'))) {
        try { [void](Birlestir-Git $repo $arg -Sessiz); $korumaHata += "[$($arg -join ' ') çalıştı]" } catch { }
    }
    Dogrula 'Birlestir-Git push / fetch / remote argümanında durur' (-not $korumaHata) $korumaHata
    Dogrula 'sahte uzak deponun ref''leri değişmedi' ((Gt -C $uzak for-each-ref) -eq $uzakOnce)
    $kod = [IO.File]::ReadAllText((Join-Path $kum 'birlestir.ps1'), $utf8)
    $dogrudanGit = [regex]::Matches($kod, '(?m)^(?!\s*#).*\bGit-Calistir\b').Count
    Dogrula 'birlestir.ps1 git''i yalnız korumalı sarmalayıcıdan çağırır' ($dogrudanGit -eq 1) "Git-Calistir satırı: $dogrudanGit"

    # ------------------------------------------------------------ W
    Write-Host ''; Write-Host 'W: geçici worktree temizliği'
    $wl = Gt -C $repo worktree list --porcelain
    $artik = @(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'ai-ekip-birlestir-990*' -ErrorAction SilentlyContinue)
    Dogrula 'geçici worktree kaydı ve klasörü kalmadı' (-not (Var-mi $wl 'ai-ekip-birlestir-99') -and $artik.Count -eq 0) "$($artik.Count) klasör"

    # ------------------------------------------------------------ D
    Write-Host ''; Write-Host 'D: durum.ps1 -Birlestir (ayrı süreç)'
    Dal-Kur 'ekip/9908-cocuk' { Yaz 'd.txt' "d`n" }
    [void](Test-Gorevi '9908-cocuk')
    $m3 = Main
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $cikti = (& $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $kum 'durum.ps1') -Birlestir 9908 2>&1 | ForEach-Object { "$_" }) -join "`n"; $cocukKod = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    $satir = @($cikti -split "`n" | Where-Object { $_ -match '^BIRLESTIR_SONUC: ' } | Select-Object -First 1)
    $js = $null; if ($satir.Count) { try { $js = $satir[0].Substring(17) | ConvertFrom-Json } catch {} }
    Dogrula 'durum.ps1 -Birlestir: çıkış 0, BIRLESTIR_SONUC satırı, birlestirildi' ($cocukKod -eq 0 -and $js -and $js.durum -eq 'birlestirildi') (Kisalt $cikti 300)
    Dogrula 'durum.ps1 -Birlestir: main ilerledi, kayıt diskte' ((Main) -ne $m3 -and (Main) -eq [string]$js.main_commit -and (Gorev-Oku '9908-cocuk').birlestirme.durum -eq 'birlestirildi')
    Dogrula 'durum.ps1 -Birlestir sonrası uzak depo yine değişmedi' ((Gt -C $uzak for-each-ref) -eq $uzakOnce)

    # ------------------------------------------------------------ O
    Write-Host ''; Write-Host 'O: modül ve panel ucu'
    $ekipKod = [IO.File]::ReadAllText((Join-Path $Kaynak 'ekip.ps1'), $utf8)
    $ofisKod = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\ofis.ps1'), $utf8)
    $b = [IO.File]::ReadAllBytes((Join-Path $Kaynak 'birlestir.ps1'))
    Dogrula 'birlestir.ps1 UTF-8 BOM ile, ekip.ps1 dot-source eder' ($b.Length -gt 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF -and (Var-mi $ekipKod "'birlestir.ps1'"))
    Dogrula 'ofis.ps1: POST /api/birlestir ucu, kısıtlı hesap 403 listesinde, iş ayrıntısında birlestir alanı' ((Var-mi $ofisKod "'/api/birlestir' { `$r = Eylem-Birlestir `$v }") -and ($ofisKod -match "'/api/canliya-al', '/api/birlestir'") -and (Var-mi $ofisKod 'birlestir = $birlestir'))
    $ey = [regex]::Match($ofisKod, '(?s)function Eylem-Birlestir\(\$Veri\) \{.*?\r?\n\}').Value
    Dogrula 'panel ucu istekten yalnız görev no alır, komutu durum.ps1 -Birlestir ile arka planda başlatır' ($ey -and @([regex]::Matches($ey, 'Metin-Alani \$Veri')).Count -eq 1 -and (Var-mi $ey "'-Birlestir '") -and (Var-mi $ey 'Gizli-Baslat'))
} finally {
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $($script:Toplam - $script:Kalan)/$($script:Toplam) denetim geçti"
if ($script:Kalan -or $script:Toplam -eq 0) { exit 1 }
exit 0
