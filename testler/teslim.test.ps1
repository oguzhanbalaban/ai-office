<#
teslim.test.ps1 - #0142 B2: teslim kartı (TESLIM.md), "tamam" kapısı, teslimler klasörü ve TESLIMLER.md dizini (teslim.ps1).
Çevrimdışıdır: yapay zeka çağrılmaz, ekip döngüsü başlatılmaz, canlı ofise ve gerçek gorevler\ / teslimler\ klasörüne dokunulmaz.
Bütün görevler %TEMP% altındaki kum havuzunda kurulur.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\teslim.test.ps1 [-Kaynak <betik klasörü>] [-Koru]

  A  ayrıştırma ve geçerlilik: tam kart, eksik bölüm, boş bölüm; kısa ad (I/İ, ı/i)
  K  kapı: kartsız ve eksik kart reddedilir (iş tamam olmaz, takılır, neden kayıtta), tam kart geçer, kapatılan iş muaf
  B  bitiş yolları: Is-Bitir (onaysız / onaylı), uzman, altyapı, katlar arası (Comms), canlıya almadan vazgeçme, onay kartından devam
  S  statik: kapıyı atlayıp doğrudan "tamam"a giden yol kalmadı
  D  teslimler klasörü ve dizin: klasör adı, ikinci teslimde tek satır, en yeni en üstte, exe / büyük dosya "GitHub'a gitmez",
     kopya sınırı, teslimler\ canlıya alma ve ayna kapsamına girmez
  Y  yalnız yerel (D&A katı), G gizli kat (klasör / dizin / bildirim yok, adı hiçbir çıktıda geçmez)
  E  eski bitmiş işler için geriye dönük kart üretilmez
  L  etiketler ve bildirim: "Teslim edildi", "Kapatıldı", "Tamamlandı"; bildirimde teslim klasörü ve dal adı
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-teslim-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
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
function Say([string]$Metin, [string]$Aranan) { return ([regex]::Matches($Metin, [regex]::Escape($Aranan))).Count }

Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 12), $bom)
$uye = { param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad işleri" } }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'sorun-giderici' 'Incident Manager'), (& $uye 'gelistirici' 'Full-Stack Developer'), (& $uye 'tasarimci-ui' 'UI/UX Designer')) }) | ConvertTo-Json -Depth 5), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), '{ "projeler": [ { "ad": "musteri", "klasor": "C:\\yok\\musteri", "yalniz_yerel": true } ] }', $bom)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle
# Altyapı bitişi VM taraması yapmasın (çevrimdışı)
function Altyapi-Kesif { return [pscustomobject]@{ metin = '(test: tarama yapılmadı)' } }

function Test-Gorevi([string]$Id, [string]$Asama, [hashtable]$Ek = @{}) {
    $gk = Gorev-Klasoru $Id
    New-Item -ItemType Directory -Force $gk | Out-Null
    Metin-Yaz (Join-Path $gk 'gorev.md') "# Test $Id`n`n## Açıklama`n`nDeneme işi.`n`n## Notlar ve yanıtlar`n"
    $d = [ordered]@{ id = $Id; baslik = "Test $Id"; proje = 'test'; klasor = ''; oncelik = 2; asama = $Asama; tur = 1; max_tur = 3
        deneme = 0; dogrulama = @(); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }
    foreach ($k in $Ek.Keys) { $d[$k] = $Ek[$k] }
    Json-Yaz ([pscustomobject]$d) (Join-Path $gk 'durum.json')
    return (Gorev-Oku $Id)
}
function Olaylar($G) { return @($G.gecmis | ForEach-Object { [string]$_.olay }) }
function Bildirimler { $f = Join-Path $YolDurum 'bildirimler.jsonl'; if (-not (Test-Path $f)) { return @() }; return @(Get-Content $f -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }
function Kart-Metni([string]$Id) { return (Metin-Oku (Join-Path (Gorev-Klasoru $Id) 'TESLIM.md')) }
function Kart-Tam-mi([string]$Id) { $m = Kart-Metni $Id; return ($m -and (Teslim-Kart-Gecerli-mi $m).gecerli) }
function Dizin { return (Metin-Oku (Join-Path (Teslim-Kok) 'TESLIMLER.md')) }
function Dizin-Satirlari([string]$No) { return @(((Dizin) -split "`n") | Where-Object { $_ -match "<!-- teslim:[a-z0-9-]+:$No -->" }) }
$tamKart = "# Teslim`n`n## Ne üretildi`n`nRapor hazır.`n`n## Nerede`n`n- ``C:\x``, dal ``ekip/1```n`n## Nasıl açılır / çalıştırılır`n`n``explorer C:\x```n`n## Senden beklenen`n`nYok`n`n## Kalan / bilinen sorunlar`n`nYok`n"

try {
    # ------------------------------------------------------------ A
    Write-Host ''; Write-Host 'A: ayrıştırma ve geçerlilik'
    $v = Teslim-Kart-Gecerli-mi $tamKart
    Dogrula 'tam kart geçerli; "Nasıl açılır / çalıştırılır" başlığı da tanınır' ($v.gecerli -and [string]$v.bolumler['nasil'] -match 'explorer') (($v.eksik) -join ',')
    $eksik = $tamKart.Replace("## Kalan / bilinen sorunlar`n`nYok`n", '')
    $v2 = Teslim-Kart-Gecerli-mi $eksik
    Dogrula 'eksik bölüm (Kalan / bilinen sorunlar yok): geçersiz, eksik listede' ((-not $v2.gecerli) -and @($v2.eksik) -contains 'Kalan / bilinen sorunlar') (($v2.eksik) -join ',')
    $bos = $tamKart.Replace("``explorer C:\x``", "   ")
    $v3 = Teslim-Kart-Gecerli-mi $bos
    Dogrula 'boş bölüm (yalnız boşluk): geçersiz' ((-not $v3.gecerli) -and @($v3.eksik) -contains 'Nasıl açılır') (($v3.eksik) -join ',')
    Dogrula 'boş metin: beş bölümün beşi de eksik' (@((Teslim-Kart-Gecerli-mi '').eksik).Count -eq 5)
    Dogrula 'I/İ ve ı/i: kısa ad Türkçe harfleri ASCII''ye doğru çevirir' ((Teslim-Kisa-Ad '0142-IĞDIR-İzmir-ışık-Şube') -ceq 'igdir-izmir-isik-sube' -and (Teslim-Kisa-Ad '0143-ÇÖĞÜ çalışma') -ceq 'cogu-calisma') (Teslim-Kisa-Ad '0142-IĞDIR-İzmir-ışık-Şube')
    $tr = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    Dogrula 'I/İ ve ı/i: bölüm adları birebir (Ne üretildi, Nasıl açılır)' (($TeslimBolumleri.ne -ceq 'Ne üretildi') -and ($TeslimBolumleri.nasil -ceq 'Nasıl açılır') -and ('ı'.ToUpper($tr) -ceq 'I') -and ('i'.ToUpper($tr) -ceq 'İ'))
    # E03 delivery-card:v1 zarfı: yalnız zarf okunur (görünür gövde değil); bozuk zarf görünür başlıklardan geçemez
    $zarfli = "<!-- delivery-card:v1`n## Ne üretildi`nRapor hazır.`n## Nerede`n- ``C:\x```n## Nasıl açılır`n``explorer C:\x```n## Senden beklenen`nYok`n## Kalan / bilinen sorunlar`nYok`n## delivery-card:end`n-->`n`n# Delivery`n`n## What was produced`n`nBAŞKA`n`n## Where`n`ny`n`n## How to open`n`nz`n`n## What you need to do`n`nNone`n`n## Remaining / known issues`n`nNone`n"
    $vz = Teslim-Kart-Gecerli-mi $zarfli
    Dogrula 'E03 zarflı kart geçerli; değerler zarftan (görünür EN gövdeden değil)' ($vz.gecerli -and [string]$vz.bolumler['ne'] -ceq 'Rapor hazır.' -and [string]$vz.bolumler['nasil'] -ceq '`explorer C:\x`' -and [string]$vz.bolumler['kalan'] -ceq 'Yok' -and -not [string]$vz.hata)
    $vzCrlf = Teslim-Kart-Gecerli-mi (([string][char]0xFEFF) + $zarfli.Replace("`n", "`r`n"))
    Dogrula 'E03 zarf: tek BOM ve CRLF kabul edilir, değerler aynı' ($vzCrlf.gecerli -and (($vzCrlf.bolumler.Values | ForEach-Object { [string]$_ }) -join '|') -ceq (($vz.bolumler.Values | ForEach-Object { [string]$_ }) -join '|'))
    $bozukZarf = [ordered]@{
        surum = $zarfli.Replace('delivery-card:v1', 'delivery-card:v2')
        bolumEksik = $zarfli.Replace("## Nerede`n- ``C:\x```n", '')
        bosBolum = $zarfli.Replace("## Senden beklenen`nYok`n", "## Senden beklenen`n  `n")
        ekBaslik = $zarfli.Replace("`n## delivery-card:end", "`n## Ek`nx`n## delivery-card:end")
        kapanisYok = $zarfli.Replace("## delivery-card:end`n-->`n", "## delivery-card:end`n")
        ikinciZarf = $zarfli + "<!-- delivery-card:v1`n"
        sahipsizBitis = $tamKart + "`n## delivery-card:end`n"
    }
    $gecenBozuk = @(@($bozukZarf.Keys) | Where-Object { $dz = Teslim-Kart-Gecerli-mi $bozukZarf[$_]; $dz.gecerli -or -not [string]$dz.hata -or @($dz.eksik).Count -ne 5 })
    Dogrula 'E03 bozuk zarf (sürüm, eksik / boş bölüm, beklenmeyen başlık, kapanış, ikinci zarf, sahipsiz bitiş): geçersiz, nedenli, görünür gövde kurtarmaz' ($gecenBozuk.Count -eq 0) ($gecenBozuk -join ', ')
    Dogrula 'E03 öncesi (zarfsız) kart eski okuma yoluyla geçerli kalır' ((Teslim-Kart-Gecerli-mi $tamKart).gecerli -and -not [string](Teslim-Kart-Gecerli-mi $tamKart).hata)

    # ------------------------------------------------------------ K
    Write-Host ''; Write-Host 'K: "tamam" kapısı'
    $g = Test-Gorevi '9801-kartsiz' 'tamamla'
    Asama-Gec $g 'tamam' 'deneme'
    Dogrula 'kartsız iş tamam olmaz: takıldı, "teslim kartı reddedildi" kayıtta, bayrak' ($g.asama -eq 'takildi' -and (Olaylar $g) -contains 'teslim kartı reddedildi' -and $script:TeslimReddedildi -and [string]$g.son_hata -match 'Teslim kartı eksik') "$($g.asama) / $($g.son_hata)"
    $g = Test-Gorevi '9802-eksik' 'tamamla'
    Metin-Yaz (Join-Path (Gorev-Klasoru '9802-eksik') 'TESLIM.md') $eksik
    Asama-Gec $g 'tamam' 'deneme'
    $red = @($g.gecmis | Where-Object { [string]$_.olay -eq 'teslim kartı reddedildi' })
    Dogrula 'eksik kart reddedilir, neden eksik bölümü sayar' ($g.asama -ne 'tamam' -and $red.Count -eq 1 -and [string]$red[0].ayrinti -match 'Kalan / bilinen sorunlar') ([string]$red[0].ayrinti)
    $g = Test-Gorevi '9803-tam' 'tamamla'
    Metin-Yaz (Join-Path (Gorev-Klasoru '9803-tam') 'TESLIM.md') $tamKart
    $script:TeslimReddedildi = $false
    Asama-Gec $g 'tamam' 'deneme'
    Dogrula 'tam kart kabul edilir: iş tamam' ($g.asama -eq 'tamam' -and -not $script:TeslimReddedildi -and -not ((Olaylar $g) -contains 'teslim kartı reddedildi'))
    $g = Test-Gorevi '9804-kapat' 'onay_bekliyor' @{ kapatildi = [pscustomobject]@{ zaman = (Simdi); neden = 'Artık gerekmiyor.'; kaynak = 'panel' } }
    Asama-Gec $g 'tamam' 'kullanıcı kapattı: artık gerekmiyor'; Gorev-Kaydet $g
    Dogrula 'kapatılan iş kapıdan muaf (kartsız tamam olur)' ($g.asama -eq 'tamam' -and -not (Test-Path (Join-Path (Gorev-Klasoru '9804-kapat') 'TESLIM.md')))

    # ------------------------------------------------------------ B
    Write-Host ''; Write-Host 'B: bitiş yolları'
    $g = Test-Gorevi '9810-yazilim' 'tamamla' @{ dal = 'ekip/9810-yazilim'; commit = 'abc1234'; ozet = 'Panelde yeni rapor sekmesi var. Testler geçti. Üçüncü cümle. Dördüncü cümle karta girmez.'; nasil_acilir = 'start http://127.0.0.1:8765/'; kalan_sorunlar = 'Koyu temada bir ikon soluk.' }
    $s = Is-Bitir $g 'commit edildi' 'ekip/9810-yazilim @ abc1234'; Gorev-Kaydet $g
    $g = Gorev-Oku '9810-yazilim'
    $km = Kart-Metni '9810-yazilim'
    $b = (Teslim-Kart-Gecerli-mi $km).bolumler
    Dogrula 'Is-Bitir (onaysız): tamam, TESLIM.md beş bölüm dolu' ($s -eq $false -and $g.asama -eq 'tamam' -and (Kart-Tam-mi '9810-yazilim')) "$($g.asama)"
    Dogrula 'kart içeriği: en fazla 3 cümle, dal + commit, NASIL_ACILIR, KALAN, Birleştir beklentisi' ((Var-mi $b['ne'] 'Üçüncü cümle.') -and -not (Var-mi $b['ne'] 'Dördüncü') -and (Var-mi $b['nerede'] 'ekip/9810-yazilim') -and (Var-mi $b['nerede'] 'abc1234') -and (Var-mi $b['nasil'] 'start http://127.0.0.1:8765/') -and (Var-mi $b['kalan'] 'ikon soluk') -and (Var-mi $b['beklenen'] 'Merge button'))
    Dogrula 'teslim kaydı (durum.json > teslim) ve teslim klasörü var' ($g.teslim -and [string]$g.teslim.klasor -and (Test-Path (Join-Path $g.teslim.klasor 'TESLIM.md'))) ([string]$g.teslim.klasor)
    $g = Test-Gorevi '9811-onayli' 'tamamla' @{ onay_iste = 'tasarim | Tasarımı onaylıyor musun?'; onay_sonrasi_is = 'Geliştir.' }
    $s = Is-Bitir $g 'commit edildi'; Gorev-Kaydet $g
    $b = (Teslim-Kart-Gecerli-mi (Kart-Metni '9811-onayli')).bolumler
    Dogrula 'Is-Bitir (onaylı): onay_bekliyor; kullanıcıdan bekleyen işte de kart var, "Senden beklenen" kartı gösteriyor' ($s -eq $true -and $g.asama -eq 'onay_bekliyor' -and (Kart-Tam-mi '9811-onayli') -and (Var-mi $b['beklenen'] '9811-k1')) ([string]$b['beklenen'])
    # Uzman işi: çıktı klasörü dosyaları kopyalanır; exe ve büyük dosya "GitHub'a gitmez"; kopya sınırını aşan kopyalanmaz
    Ayarla $Ayar 'teslim' ([pscustomobject]@{ github_ust_mb = 0.001; kopya_ust_mb = 0.003 })
    $g = Test-Gorevi '9812-uzman' 'tamamla' @{ tip = 'uzman'; proje = 'uzman'; sorumlu = 'tasarimci-ui'; ozet = 'Logo ve ikon seti hazır.' }
    $ck = Uzman-Cikti $g
    [IO.File]::WriteAllText((Join-Path $ck 'rapor.md'), '# Rapor', $utf8)
    [IO.File]::WriteAllBytes((Join-Path $ck 'kurulum.exe'), (New-Object byte[] 100))
    [IO.File]::WriteAllBytes((Join-Path $ck 'buyuk.bin'), (New-Object byte[] 2048))
    [IO.File]::WriteAllBytes((Join-Path $ck 'cok-buyuk.bin'), (New-Object byte[] 4096))
    Uzman-Tamamla $g; Gorev-Kaydet $g
    $g = Gorev-Oku '9812-uzman'
    $tk = [string]$g.teslim.klasor
    $dsy = @($g.teslim.dosyalar)
    $exe = @($dsy | Where-Object { [string]$_.yol -like '*kurulum.exe' })[0]
    $byk = @($dsy | Where-Object { [string]$_.yol -like '*buyuk.bin' -and [string]$_.yol -notlike '*cok-buyuk.bin' })[0]
    $cok = @($dsy | Where-Object { [string]$_.yol -like '*cok-buyuk.bin' })[0]
    Dogrula 'uzman bitişi: tamam, kart tam, çıktılar teslim klasörüne kopyalandı' ($g.asama -eq 'tamam' -and (Kart-Tam-mi '9812-uzman') -and (Test-Path (Join-Path $tk 'cikti\rapor.md')) -and (Test-Path (Join-Path $tk 'cikti\kurulum.exe'))) $tk
    Dogrula 'exe ve eşik üstü dosya "GitHub''a gitmez" (neden exe / 50MB+)' ($exe -and $exe.github_disi -and $exe.neden -eq 'exe' -and $byk -and $byk.github_disi -and $byk.neden -eq '50MB+')
    Dogrula 'kopya sınırını aşan dosya kopyalanmaz, yerel yolu (çıktı klasöründeki) yazılır' ($cok -and -not (Test-Path (Join-Path $tk 'cikti\cok-buyuk.bin')) -and (Test-Path -LiteralPath ([string]$cok.yol)) -and -not ([string]$cok.yol).StartsWith($tk, [StringComparison]::OrdinalIgnoreCase)) ([string]$cok.yol)
    $us = @(Dizin-Satirlari '9812')
    Dogrula 'dizinde "GitHub''a gitmez" işareti ve yerel yol' ($us.Count -eq 1 -and (Var-mi $us[0] "GitHub'a gitmez") -and (Var-mi $us[0] 'kurulum.exe')) ($us -join ' | ')
    $Ayar.PSObject.Properties.Remove('teslim')
    # Altyapı (talep) bitişi
    $g = Test-Gorevi '9813-altyapi' 'tamamla' @{ tip = 'altyapi'; proje = 'altyapi'; ozet = 'Port açıldı.' }
    Altyapi-Tamamla $g; Gorev-Kaydet $g
    Dogrula 'altyapı bitişi: tamam, kart tam' ((Gorev-Oku '9813-altyapi').asama -eq 'tamam' -and (Kart-Tam-mi '9813-altyapi'))
    # Katlar arası (Comms) bitişi
    $g = Test-Gorevi '9814-kat' 'kat_bekliyor' @{ yardim_bekleyen = @('@y1') }
    $sk = [pscustomobject]@{ id = '@y1'; baslik = 'D&A katı · rapor'; durum = 'tamamlandı'; metin = 'Rapor teslim edildi.'; basarili = $true
        yazisma = [pscustomobject]@{ hedef_ofis = 'D&A'; hedef_gorev = '0005-rapor'; sonuc = [pscustomobject]@{ ozet = 'Rapor hazır.' } } }
    Kat-Isi-Sonuclandir $g @($sk)
    Dogrula 'katlar arası bitiş: tamam, kart tam' ((Gorev-Oku '9814-kat').asama -eq 'tamam' -and (Kart-Tam-mi '9814-kat'))
    # Canlıya almadan vazgeçme ve onay kartından devam (bekleyenler.ps1)
    $g = Test-Gorevi '9815-vazgec' 'onay_bekliyor' @{ canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } }
    Bekleyen-Sonrasi-Uygula $g ([pscustomobject]@{ tur = 'canliya_vazgec' }) 'reddet' 'hayır'; Gorev-Kaydet $g
    Dogrula 'canlıya almadan vazgeçme: tamam, kart tam' ($g.asama -eq 'tamam' -and (Kart-Tam-mi '9815-vazgec'))
    $g = Test-Gorevi '9816-devam' 'onay_bekliyor'
    Bekleyen-Sonrasi-Uygula $g ([pscustomobject]@{ tur = 'yeni_gorev'; baslik = 'Devam: Test 9816-devam'; metin = 'Sıradaki iş.'; proje = 'test'; bagli = @() }) 'onayla' ''; Gorev-Kaydet $g
    Dogrula 'onay kartından devam: önce teslim (tamam, kart tam), sonra devam işi' ($g.asama -eq 'tamam' -and (Kart-Tam-mi '9816-devam') -and [string]$g.devam_gorevi)

    # ------------------------------------------------------------ S
    Write-Host ''; Write-Host 'S: kapıyı atlayan yol yok'
    $ihlal = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $kum -Filter '*.ps1' -File)) {
        $satirNo = 0
        foreach ($s in ([IO.File]::ReadAllText($f.FullName, $utf8) -split "`n")) {
            $satirNo++
            $t = $s.Trim(); if ($t.StartsWith('#')) { continue }
            if ($t -match '\.asama\s*=\s*[''"]tamam[''"]') { $ihlal += "$($f.Name):$satirNo doğrudan atama" }
            if ($t -match 'Asama-Gec\s+\$\w+\s+[''"]tamam[''"]') {
                $izinli = ($f.Name -eq 'teslim.ps1') -or ($f.Name -eq 'bekleyenler.ps1' -and $t -match 'kullanıcı kapattı')
                if (-not $izinli) { $ihlal += "$($f.Name):$satirNo" }
            }
        }
    }
    Dogrula 'motorda "tamam"a giden her yol Is-Teslim-Et (kapı) ya da Kapat muafiyetinden geçiyor' ($ihlal.Count -eq 0) ($ihlal -join ', ')
    Dogrula 'Asama-Gec kapısı Teslim-Kapisi''ni çağırıyor; kendi işlerimiz (canlıya alma) Is-Bitir''den geçiyor' (([IO.File]::ReadAllText((Join-Path $kum 'ekip.ps1'), $utf8) -match 'Teslim-Kapisi \$G') -and ([regex]::Matches([IO.File]::ReadAllText((Join-Path $kum 'kendini.ps1'), $utf8), 'Is-Bitir \$G').Count -ge 2))

    # ------------------------------------------------------------ D
    Write-Host ''; Write-Host 'D: teslimler klasörü ve dizin'
    $g1 = Gorev-Oku '9810-yazilim'
    Dogrula 'klasör adı <YYYY-MM-DD>-<no>-<kısa-ad>' ((Split-Path -Leaf ([string]$g1.teslim.klasor)) -match '^\d{4}-\d{2}-\d{2}-9810-yazilim$') (Split-Path -Leaf ([string]$g1.teslim.klasor))
    $ilk = @((Dizin) -split "`n" | Where-Object { $_ -match '^- ' })[0]
    Dogrula 'en yeni iş en üstte (son teslim 9816)' ($ilk -match '#9816') $ilk
    Dogrula 'satırda tarih, görev no, kısa ad ve klasör bağlantısı' (@(Dizin-Satirlari '9810')[0] -match '^- \d{4}-\d{2}-\d{2} · #9810 · yazilim · \[\d{4}-\d{2}-\d{2}-9810-yazilim\]\(\d{4}-\d{2}-\d{2}-9810-yazilim/\)') (@(Dizin-Satirlari '9810')[0])
    # İkinci teslim (düzeltme turundan sonra): tek satır, yerinde güncellenir; aynı klasör kullanılır
    $sira = [array]::IndexOf(@((Dizin) -split "`n"), @(Dizin-Satirlari '9810')[0])
    $g1.asama = 'tamamla'; Ayarla $g1 'ozet' 'İkinci teslim.'
    Is-Teslim-Et $g1 'düzeltme sonrası yeniden teslim'; Gorev-Kaydet $g1
    $sira2 = [array]::IndexOf(@((Dizin) -split "`n"), @(Dizin-Satirlari '9810')[0])
    $klasorler = @(Get-ChildItem -LiteralPath (Teslim-Kok) -Directory | Where-Object { $_.Name -match '-9810-' })
    Dogrula 'ikinci teslim: dizinde tek satır, yeri değişmedi, tek klasör, kopya güncel' ((Dizin-Satirlari '9810').Count -eq 1 -and $sira -eq $sira2 -and $klasorler.Count -eq 1 -and (Var-mi (Metin-Oku (Join-Path $klasorler[0].FullName 'TESLIM.md')) 'İkinci teslim.')) "$sira/$sira2, $($klasorler.Count) klasör"
    Dogrula 'teslimler\ ayna / canlıya alma kapsamına girmez' (-not (Canliya-Alinir-mi 'teslimler\TESLIMLER.md') -and -not (Canliya-Alinir-mi 'teslimler\2026-12-04-0142-x\TESLIM.md') -and -not @(Kapsam-Dosyalari $kum | Where-Object { $_ -like 'teslimler\*' }).Count)

    # ------------------------------------------------------------ Y / G
    Write-Host ''; Write-Host 'Y / G: yalnız yerel ve gizli kat'
    $eskiKat = $script:Kat; $eskiKimlik = $script:KatKimligi
    try {
        $script:Kat = [pscustomobject]@{ id = 'data-analytics'; ad = 'Data and Analytics Office'; kisa_ad = 'D&A'; yalniz_yerel = $true }
        $script:KatKimligi = 'data-analytics'
        $g = Test-Gorevi '9810-musteri-raporu' 'tamamla' @{ ozet = 'Müşteri raporu hazır.' }
        Is-Teslim-Et $g 'iş tamamlandı'; Gorev-Kaydet $g
        $ys = @(Dizin-Satirlari '9810' | Where-Object { $_ -match 'teslim:data-analytics:9810' })
        Dogrula 'D&A katı: "yalnız yerel" işareti; aynı numaralı ana kat işinden ayrı klasör ve satır' ($g.teslim.yalniz_yerel -and $ys.Count -eq 1 -and (Var-mi $ys[0] 'yalnız yerel') -and [string]$g.teslim.klasor -ne [string](Gorev-Oku '9810-yazilim').teslim.klasor -and (Dizin-Satirlari '9810').Count -eq 2) ($ys -join ' | ')
    } finally { $script:Kat = $eskiKat; $script:KatKimligi = $eskiKimlik }
    $g = Test-Gorevi '9817-proje-yerel' 'tamamla' @{ proje = 'musteri' }
    Is-Teslim-Et $g 'iş tamamlandı'; Gorev-Kaydet $g
    Dogrula 'projeler.json > yalniz_yerel: proje işi de "yalnız yerel"' ($g.teslim.yalniz_yerel -and (Var-mi @(Dizin-Satirlari '9817')[0] 'yalnız yerel'))
    $gizliAd = 'Saklı Deneme Katı'
    $dizinOnce = Dizin; $bildirimOnce = @(Bildirimler).Count
    $klasorOnce = @(Get-ChildItem -LiteralPath (Teslim-Kok) -Directory).Count
    try {
        $script:Kat = [pscustomobject]@{ id = 'saklikat'; ad = $gizliAd; kisa_ad = 'Saklı'; gizli = $true }
        $script:KatKimligi = 'saklikat'
        $g = Test-Gorevi '9818-gizli' 'tamamla' @{ ozet = 'Rapor hazır.'; dal = 'ekip/9818-gizli' }
        Is-Teslim-Et $g 'iş tamamlandı'; Gorev-Kaydet $g
        Teslim-Bildir $g "Görev tamamlandı: $($g.baslik)" 'Rapor hazır.' 'tamam-9818'
        $gb = Teslim-Panel-Bilgisi $g (Gorev-Klasoru '9818-gizli') $true
    } finally { $script:Kat = $eskiKat; $script:KatKimligi = $eskiKimlik }
    $g = Gorev-Oku '9818-gizli'
    Dogrula 'gizli kat: iş tamam, kart görev klasöründe (yalnız kendi paneli için)' ($g.asama -eq 'tamam' -and (Kart-Tam-mi '9818-gizli') -and -not (Var-mi (Kart-Metni '9818-gizli') 'Teslim klasörü'))
    Dogrula 'gizli kat: ortak klasöre ve TESLIMLER.md''ye girmedi, bildirim kaydı yok, panel bilgisinde klasör yok' ((Dizin) -ceq $dizinOnce -and @(Get-ChildItem -LiteralPath (Teslim-Kok) -Directory).Count -eq $klasorOnce -and @(Bildirimler).Count -eq $bildirimOnce -and -not [string]$g.teslim.klasor -and -not $gb.klasor)
    $tumCikti = (Dizin) + (@(Bildirimler | ForEach-Object { [string]$_.baslik + ' ' + [string]$_.metin }) -join ' ')
    foreach ($d in @(Get-ChildItem -LiteralPath (Teslim-Kok) -Recurse -File)) { $tumCikti += [IO.File]::ReadAllText($d.FullName, $utf8) }
    Dogrula 'gizli katın adı / kimliği hiçbir ortak teslim çıktısında ve bildirimde geçmiyor' (-not (Var-mi $tumCikti $gizliAd) -and -not (Var-mi $tumCikti 'saklikat') -and -not (Var-mi $tumCikti 'Saklı'))

    # ------------------------------------------------------------ E
    Write-Host ''; Write-Host 'E: eski işlere geriye dönük kart yok'
    [void](Test-Gorevi '9820-eski' 'tamam' @{ ozet = 'Eski iş bitti.' })
    [void](Test-Gorevi '9821-eski-onay' 'tamam' @{ ozet = 'Rapor hazır; yayın için onayın bekleniyor.' })
    Remove-Item -LiteralPath (Join-Path $YolDurum 'bekleyen-gecisi.json') -Force -ErrorAction SilentlyContinue
    Bekleyenleri-Kontrol
    Bekleyen-Gecisi
    Dogrula 'döngü kontrolleri ve geçiş eski "tamam" işlere TESLIM.md yazmaz, dizine eklemez' (-not (Test-Path (Join-Path (Gorev-Klasoru '9820-eski') 'TESLIM.md')) -and -not (Test-Path (Join-Path (Gorev-Klasoru '9821-eski-onay') 'TESLIM.md')) -and (Dizin-Satirlari '9820').Count -eq 0 -and (Dizin-Satirlari '9821').Count -eq 0)

    # ------------------------------------------------------------ L
    Write-Host ''; Write-Host 'L: etiketler ve bildirim'
    Dogrula 'teslim kartı olan iş "Teslim edildi"' ((Asama-Etiketi (Gorev-Oku '9810-yazilim')) -ceq 'Teslim edildi')
    Dogrula 'kapatılan iş "Kapatıldı"' ((Asama-Etiketi (Gorev-Oku '9804-kapat')) -ceq 'Kapatıldı')
    Dogrula 'eski tamam iş "Tamamlandı"; yanıtı bekleyen "İşleniyor"; diğerleri aşama adı' ((Asama-Etiketi (Gorev-Oku '9820-eski')) -ceq 'Tamamlandı' -and (Teslim-Durum-Etiketi (Gorev-Oku '9811-onayli') 'Onayını bekliyor' $true) -ceq 'İşleniyor' -and (Asama-Etiketi (Gorev-Oku '9811-onayli')) -ceq 'Onayını bekliyor')
    $g = Gorev-Oku '9810-yazilim'
    Teslim-Bildir $g "Görev tamamlandı: $($g.baslik)" 'Değişiklik hazır.' 'tamam-9810-test'
    $son = @(Bildirimler | Where-Object { [string]$_.baslik -like 'Görev tamamlandı: Test 9810*' } | Select-Object -Last 1)
    Dogrula 'iş bitti bildiriminde teslim klasörü ve dal adı var' ($son.Count -eq 1 -and (Var-mi ([string]$son[0].metin) ([string]$g.teslim.klasor)) -and (Var-mi ([string]$son[0].metin) 'Branch: ekip/9810-yazilim')) ([string]$son[0].metin)
    $pb = Teslim-Panel-Bilgisi $g (Gorev-Klasoru '9810-yazilim') $false
    Dogrula 'panel bilgisi: beş bölüm dolu, klasör, dosya listesi alanı' ($pb.var -and @($pb.bolumler.Keys).Count -eq 5 -and -not @($pb.bolumler.Values | Where-Object { -not ([string]$_).Trim() }).Count -and $pb.klasor)
} catch {
    $script:Kalan++; $script:Toplam++
    Write-Host "  [KALDI] beklenmeyen hata: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')"
} finally {
    # Tanı: denetim kaldıysa motorun teslimle ilgili uyarılarını göster (yakalanan hatalar yalnız günlüğe yazılıyor)
    if ($script:Kalan) {
        try {
            $uy = @(Get-ChildItem -LiteralPath $YolGunluk -Filter 'ekip-*.log' -File -ErrorAction SilentlyContinue | ForEach-Object { Get-Content -LiteralPath $_.FullName -Encoding UTF8 } | Where-Object { $_ -match '\[UYARI\]' -and $_ -match '(?i)teslim' } | Select-Object -Last 15)
            if ($uy.Count) { Write-Host ''; Write-Host 'Motor uyarıları (teslim, son 15):'; foreach ($s in $uy) { Write-Host "  $s" } }
        } catch {}
    }
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $($script:Toplam - $script:Kalan)/$($script:Toplam) denetim geçti"
if ($script:Kalan -or $script:Toplam -eq 0) { exit 1 }
exit 0
