<#
kendini-gelistirme.test.ps1 - Ofisin kendi kendini geliştirmesini sınar (kendini.ps1): ayna deposunun kurulması ve proje kaydı,
canlıdan eşitleme, görev dalında değişiklik, canlıya alma (birleştirme, yedek, kopya, ayar dosyalarının dışarıda kalması, doğrulama),
geri alma, bozuk değişikliğin doğrulamada yakalanıp otomatik geri alınması, otomatik kapalıyken onayla canlıya alma, güvenlik ağı.
Gerçek git depolarıyla, kum havuzunda; yapay zeka çağrılmaz, canlı ofise dokunulmaz.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\kendini-gelistirme.test.ps1 [-Kaynak <betik klasörü>] [-Koru] [-OrnekKlasoru <klasör>]
  -OrnekKlasoru: gizli kat bölümünün (8) ürettiği sentetik canlıya alma kayıtlarını gizlilik taraması için oraya kopyalar.
#>
param([string]$Kaynak = '', [switch]$Koru, [string]$OrnekKlasoru = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-kendini-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$kum = Join-Path $ust 'ofis'; $ayna = Join-Path $ust 'ofis-kaynak'
New-Item -ItemType Directory -Force $kum, (Join-Path $kum 'ofis') | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"
$env:AIEKIP_KAT = ''
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
Copy-Item -Path (Join-Path $Kaynak 'ofis\*.ps1') -Destination (Join-Path $kum 'ofis')
foreach ($f in @(Get-ChildItem -LiteralPath $kum -Recurse -Filter '*.ps1' -File)) {
    $t = [IO.File]::ReadAllText($f.FullName, $bom); $y = $t.Replace('Local\AIEkip', 'Local\AIEkipKendiniTest')
    if ($y -cne $t) { [IO.File]::WriteAllText($f.FullName, $y, $bom) }
}
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
$ayarJ.bildirim.masaustu = $false; $ayarJ.bildirim.telefon = $null
$ayarJ | Add-Member -Force -NotePropertyName kendini_gelistirme -NotePropertyValue ([pscustomobject]@{ etkin = $true; otomatik = $true; kaynak_deposu = $ayna; guvenlik_agi_dk = 60 })
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom)
$uye = { param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad işleri" } }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'gelistirici' 'Full-Stack Developer'), (& $uye 'denetci' 'Code Reviewer')) }) | ConvertTo-Json -Depth 5), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), '{ "projeler": [] }', $bom)
function Git-T { $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { return (& git @args 2>$null) } finally { $ErrorActionPreference = $eap } }
. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($KodKok -ne $kum) { throw "Betikler kum havuzunu değil $KodKok klasörünü kullanıyor" }
Ayarlari-Yukle

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
function Oku([string]$Y) { if (Test-Path -LiteralPath $Y) { return [IO.File]::ReadAllText($Y) }; return '' }
function Kendi-Gorevi([string]$Id) {
    $gk = Gorev-Klasoru $Id; New-Item -ItemType Directory -Force $gk | Out-Null
    Metin-Yaz (Join-Path $gk 'gorev.md') "# $Id`n"
    $g = [pscustomobject][ordered]@{ id = $Id; baslik = "Kendi $Id"; tip = 'yazilim'; proje = 'ai-ekip-ofis'; klasor = $ayna; asama = 'yeni'; tur = 1; max_tur = 3; deneme = 0
        dogrulama = @(); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }
    $h = Calisma-Agaci-Kur $g
    if ($h) { throw "Çalışma ağacı kurulamadı: $h" }
    return $g
}
function Dalda-Degistir($G, [scriptblock]$Is) {
    $wt = [string]$G.calisma_klasoru
    & $Is $wt
    Git-T -C $wt add -A | Out-Null
    Git-T -C $wt -c user.name=t -c user.email=t@t commit -q -m "degisiklik $($G.id)" | Out-Null
    $G.asama = 'canliya_al'
    Gorev-Kaydet $G
}

try {
    Write-Host ''
    Write-Host '1) Ayna depo ve proje kaydı'
    Kendi-Projesi-Hazirla
    $p = Proje-Bul 'ai-ekip-ofis'
    Dogrula 'ayna git deposu main dalında, ilk commit var' ((Test-Path -LiteralPath (Join-Path $ayna '.git')) -and (Git-T -C $ayna symbolic-ref --short HEAD) -eq 'main' -and [int](Git-T -C $ayna rev-list --count HEAD) -ge 1)
    Dogrula 'proje kaydı: kendi, temel dal main, doğrulama komutları' ($p -and $p.kendi -and $p.temel_dal -eq 'main' -and $p.klasor -eq $ayna -and @($p.dogrulama).Count -ge 1 -and @($p.dogrulama)[0] -match 'ofis-duman')
    Dogrula 'aynada kod, istemler, testler için ayar dosyaları ve ajan rehberi var' ((Test-Path (Join-Path $ayna 'ortak.ps1')) -and (Test-Path (Join-Path $ayna 'istemler\lider-plan.md')) -and (Test-Path (Join-Path $ayna 'ayarlar.json')) -and (Oku (Join-Path $ayna 'CLAUDE.md')) -match '(aynasıdır|the mirror of)' -and (Oku (Join-Path $ayna 'AGENTS.md')) -match 'BOM')
    Dogrula 'yönlendirme proje tablosu ofisin kendi projesini anlatır' ((Projeler-Metni) -match 'PROJE: ai-ekip-ofis')
    Kendi-Projesi-Hazirla
    Dogrula 'ikinci çağrı yeni kayıt açmaz' (@((Projeleri-Yukle).projeler | Where-Object { $_.kendi }).Count -eq 1)
    Dogrula 'kapsam: kod / istem canlıya alınır, ayar JSON ve rehber alınmaz' ((Canliya-Alinir-mi 'ekip.ps1') -and (Canliya-Alinir-mi 'istemler\kadro\iletisim.md') -and (Canliya-Alinir-mi 'katlar\innovation-lab\istemler\lider-plan.md') -and -not (Canliya-Alinir-mi 'ayarlar.json') -and -not (Canliya-Alinir-mi 'katlar\innovation-lab\kadro.json') -and -not (Canliya-Alinir-mi 'CLAUDE.md'))
    Dogrula 'kapsam (E01a): dil kataloğu ve İngilizce geçiş plan paketi alınır; PROGRAM.md, başka program, başka dil ve kanıt alınmaz' ((Canliya-Alinir-mi 'lang\en.json') -and (Canliya-Alinir-mi 'lang\tr.json') -and (Canliya-Alinir-mi 'programlar\ingilizce-gecis\plan\asamalar\E01a-dagitim-kapsami.md') -and -not (Canliya-Alinir-mi 'programlar\ingilizce-gecis\PROGRAM.md') -and -not (Canliya-Alinir-mi 'programlar\baska\plan\x.md') -and -not (Canliya-Alinir-mi 'lang\de.json') -and -not (Canliya-Alinir-mi 'cikti\x.md') -and -not (Canliya-Alinir-mi 'calisma\x\y.md'))

    Write-Host ''
    Write-Host '2) Canlıdan eşitleme'
    $once = [int](Git-T -C $ayna rev-list --count HEAD)
    [IO.File]::AppendAllText((Join-Path $kum 'istemler\lider-plan.md'), "`nCANLIDA-EKLENDI`n", $utf8)
    $h = Ofis-Kaynagi-Esitle 'test'
    Dogrula 'canlıdaki değişiklik aynaya commit edildi' ($h -eq '' -and [int](Git-T -C $ayna rev-list --count HEAD) -eq ($once + 1) -and (Oku (Join-Path $ayna 'istemler\lider-plan.md')) -match 'CANLIDA-EKLENDI') $h
    $h = Ofis-Kaynagi-Esitle 'test'
    Dogrula 'değişiklik yokken boş commit açılmaz' ([int](Git-T -C $ayna rev-list --count HEAD) -eq ($once + 1))

    Write-Host ''
    Write-Host '3) Görev dalında değişiklik → canlıya alma'
    $denetciOnce = Oku (Join-Path $kum 'istemler\denetci.md')
    $ayarOnce = Oku (Join-Path $kum 'ayarlar.json')
    $g1 = Kendi-Gorevi '0001-istem'
    Dogrula 'görev ofisin kendi projesi, çalışma ağacı aynanın dalı' ((Kendi-Projesi-mi $g1) -and $g1.dal -eq 'ekip/0001-istem' -and (Test-Path (Join-Path $g1.calisma_klasoru 'ortak.ps1')))
    Dalda-Degistir $g1 { param($wt)
        [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nDALDA-EKLENDI`n", $utf8)
        [IO.File]::WriteAllText((Join-Path $wt 'istemler\yeni-istem.md'), "yeni istem`n", $utf8)
        [IO.File]::AppendAllText((Join-Path $wt 'ayarlar.json'), ' ', $utf8) }
    Adim-CanliyaAl $g1; Gorev-Kaydet $g1
    $g1 = Gorev-Oku '0001-istem'
    $k1 = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'görev tamam; canlıda' ($g1.asama -eq 'tamam' -and $g1.canliya_alim.durum -eq 'canlida') "$($g1.asama) $(Kisalt ([string]$g1.son_hata) 200)"
    Dogrula 'değişen ve yeni istem canlıda; ayar dosyası canlıya alınmadı' ((Oku (Join-Path $kum 'istemler\denetci.md')) -match 'DALDA-EKLENDI' -and (Test-Path (Join-Path $kum 'istemler\yeni-istem.md')) -and (Oku (Join-Path $kum 'ayarlar.json')) -ceq $ayarOnce -and @($k1.atlanan) -contains 'ayarlar.json')
    Dogrula 'yedek: değişen dosyanın eski hali ve kayıt' ((Oku (Join-Path $k1.yedek 'istemler\denetci.md')) -ceq $denetciOnce -and (Test-Path (Join-Path $k1.yedek 'canliya-alim.json')) -and @($k1.eklenen) -contains 'istemler\yeni-istem.md')
    Dogrula 'ayna main birleştirmeyi içerir; doğrulama raporu yazıldı' ((Git-T -C $ayna log -1 --format=%s) -match 'Canlıya: #0001-istem' -and $k1.dogrulama -match 'Kat yüklendi: ana' -and (Test-Path (Join-Path (Gorev-Klasoru '0001-istem') 'canliya-alim.md')))

    Write-Host ''
    Write-Host '4) Geri alma (yalnızca son canlıya alma)'
    $h = Canliya-Alimi-Geri-Al '0002' 'test'
    Dogrula 'başka görevin numarasıyla geri alınamaz' ($h -match 'yalnızca en sonuncusu')
    $h = Canliya-Alimi-Geri-Al '0001' 'test'
    $g1 = Gorev-Oku '0001-istem'
    Dogrula 'canlı eski haline döndü, yeni dosya silindi' ($h -eq '' -and (Oku (Join-Path $kum 'istemler\denetci.md')) -ceq $denetciOnce -and -not (Test-Path (Join-Path $kum 'istemler\yeni-istem.md'))) $h
    Dogrula 'ayna geri alma commit''i; görev kaydı geri alındı' ((Oku (Join-Path $ayna 'istemler\denetci.md')) -notmatch 'DALDA-EKLENDI' -and $g1.canliya_alim.durum -eq 'geri_alindi' -and (Json-Oku (Canli-Kayit-Yolu)).geri_alindi)
    Dogrula 'ikinci geri alma yapılmaz' ((Canliya-Alimi-Geri-Al '' 'test') -match 'yok')

    Write-Host ''
    Write-Host '5) Bozuk değişiklik doğrulamada yakalanır, geri alınır'
    $raporOnce = Oku (Join-Path $kum 'rapor.ps1')
    $basOnce = Git-T -C $ayna rev-parse HEAD
    $g2 = Kendi-Gorevi '0002-bozuk'
    Dalda-Degistir $g2 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'rapor.ps1'), "`r`nfunction Bozuk-Islev {`r`n    if (`$true) {`r`n", $utf8) }
    Adim-CanliyaAl $g2; Gorev-Kaydet $g2
    $g2 = Gorev-Oku '0002-bozuk'
    Dogrula 'görev takıldı, neden doğrulama' ($g2.asama -eq 'takildi' -and [string]$g2.son_hata -match 'doğrulamadan geçmedi' -and $g2.canliya_alim.durum -eq 'geri_alindi') "$($g2.asama)"
    Dogrula 'canlı betik eski haliyle, ayna eski commit''te' ((Oku (Join-Path $kum 'rapor.ps1')) -ceq $raporOnce -and (Git-T -C $ayna rev-parse HEAD) -eq $basOnce)

    Write-Host ''
    Write-Host '6) Otomatik kapalı: onayla canlıya alma'
    $ayarJ.kendini_gelistirme.otomatik = $false
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom); Ayarlari-Yukle
    $g3 = Kendi-Gorevi '0003-onay'
    Dalda-Degistir $g3 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nONAYLI`n", $utf8) }
    Adim-CanliyaAl $g3; Gorev-Kaydet $g3
    $g3 = Gorev-Oku '0003-onay'
    # #0136: onay bekleyen iş "Tamam" değil "Onayını bekliyor" (onay_bekliyor) görünür ve Bekleyenler'de onay kartı açılır
    Dogrula 'otomatik kapalı: görev onay_bekliyor, onay kartı açık, canlıya alma bekliyor, canlı değişmedi' ($g3.asama -eq 'onay_bekliyor' -and [string]$g3.kart.tur -eq 'onay' -and [string]$g3.kart.onay_sonrasi.tur -eq 'canliya_al' -and $g3.canliya_alim.durum -eq 'bekliyor' -and (Oku (Join-Path $kum 'istemler\denetci.md')) -notmatch 'ONAYLI') "$($g3.asama)"
    $c = & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $kum 'durum.ps1') -CanliyaAl 0003 2>&1 | Out-String
    $g3 = Gorev-Oku '0003-onay'
    Dogrula 'durum.ps1 -CanliyaAl onayı: aşama canliya_al' ($g3.asama -eq 'canliya_al' -and $g3.canliya_al_onaylandi) (Kisalt $c 200)
    Adim-CanliyaAl $g3; Gorev-Kaydet $g3
    $g3 = Gorev-Oku '0003-onay'
    Dogrula 'onaydan sonra canlıya alındı' ($g3.asama -eq 'tamam' -and $g3.canliya_alim.durum -eq 'canlida' -and (Oku (Join-Path $kum 'istemler\denetci.md')) -match 'ONAYLI')

    Write-Host ''
    Write-Host '7) Güvenlik ağı'
    Dogrula 'iki hata geri almaz' (-not (Canliya-Alim-Guvenlik-Agi 2) -and (Oku (Join-Path $kum 'istemler\denetci.md')) -match 'ONAYLI')
    Dogrula 'üst üste üç hata son canlıya almayı geri alır' ((Canliya-Alim-Guvenlik-Agi 3) -and (Oku (Join-Path $kum 'istemler\denetci.md')) -notmatch 'ONAYLI')
    Dogrula 'geri alınmış canlıya alma için ağ yeniden tetiklenmez' (-not (Canliya-Alim-Guvenlik-Agi 5))

    Write-Host ''
    Write-Host '7b) Dürüst bitiş: onay isteyen ofis işi canlıya alındıktan sonra "Onayını bekliyor"da kalır (#0136)'
    $ayarJ.kendini_gelistirme.otomatik = $true
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom); Ayarlari-Yukle
    $sOnce = [int](Sayac-Oku).tamamlanan
    $g6 = Kendi-Gorevi '0006-asamali'
    Ayarla $g6 'onay_iste' 'tasarim | Tasarım onaylansın mı?'
    Ayarla $g6 'onay_sonrasi_is' 'Geliştirmeyi başlat.'
    Dalda-Degistir $g6 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nASAMALI`n", $utf8) }
    Adim-CanliyaAl $g6; Gorev-Kaydet $g6
    $g6 = Gorev-Oku '0006-asamali'
    Dogrula 'ONAY_ISTE dolu: canlıya alındı, iş onay_bekliyor, tasarım onayı kartı 0006-k1, onay_iste temizlendi' ($g6.asama -eq 'onay_bekliyor' -and $g6.canliya_alim.durum -eq 'canlida' -and @('tasarim_onayi', 'onay') -contains [string]$g6.kart.tur -and [string]$g6.kart.kart_id -eq '0006-k1' -and -not [string]$g6.onay_iste -and (Oku (Join-Path $kum 'istemler\denetci.md')) -match 'ASAMALI') "$($g6.asama) $([string]$g6.kart.kart_id)"
    Dogrula 'ONAY_ISTE dolu: "tamamlanan" sayacı artmadı' ([int](Sayac-Oku).tamamlanan -eq $sOnce) "$sOnce -> $([int](Sayac-Oku).tamamlanan)"
    # Bekleyen-Kartlar listeyi tek nesne döndürür (return , $l): parantez listeyi açar, kartlar tek tek süzülür
    $kl6 = @((Bekleyen-Kartlar) | Where-Object { [string]$_.kart_id -eq '0006-k1' })
    Dogrula 'ONAY_ISTE dolu: kart Bekleyenler listesinde' ($kl6.Count -eq 1)

    $g7 = Kendi-Gorevi '0007-duz'
    Dalda-Degistir $g7 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nDUZ`n", $utf8) }
    Adim-CanliyaAl $g7; Gorev-Kaydet $g7
    $g7 = Gorev-Oku '0007-duz'
    Dogrula 'ONAY_ISTE boş: eski davranış, tamam, kart yok, sayaç arttı' ($g7.asama -eq 'tamam' -and $g7.canliya_alim.durum -eq 'canlida' -and -not $g7.kart -and [int](Sayac-Oku).tamamlanan -eq ($sOnce + 1)) "$($g7.asama)"

    # Otomatik kapalı: önce canlıya alma kartı (k1), onaydan sonra canlıya alınır ve yeni kimlikli onay kartı (k2) açılır
    $ayarJ.kendini_gelistirme.otomatik = $false
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom); Ayarlari-Yukle
    $g8 = Kendi-Gorevi '0008-iki-kart'
    Ayarla $g8 'onay_iste' 'onay | Sıradaki aşamaya geçilsin mi?'
    Dalda-Degistir $g8 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nIKIKART`n", $utf8) }
    Adim-CanliyaAl $g8; Gorev-Kaydet $g8
    $g8 = Gorev-Oku '0008-iki-kart'
    Dogrula 'otomatik kapalı: önce canlıya alma kartı 0008-k1' ($g8.asama -eq 'onay_bekliyor' -and [string]$g8.kart.kart_id -eq '0008-k1' -and [string]$g8.kart.onay_sonrasi.tur -eq 'canliya_al') "$($g8.asama) $([string]$g8.kart.kart_id)"
    [void](Bekleyen-Yanitla '0008-k1' 'onayla' '' 'panel')
    Kart-Yanitlarini-Isle
    $g8 = Gorev-Oku '0008-iki-kart'
    Dogrula 'canlıya alma kartı onaylandı: aşama canliya_al' ($g8.asama -eq 'canliya_al') "$($g8.asama)"
    Adim-CanliyaAl $g8; Gorev-Kaydet $g8
    $g8 = Gorev-Oku '0008-iki-kart'
    $kl8 = @((Bekleyen-Kartlar) | Where-Object { [string]$_.gorev -eq '0008' })
    Dogrula 'canlıya alındıktan sonra yeni onay kartı 0008-k2; eski k1 yanıtı onu yanıtlanmış saydırmaz' ($g8.asama -eq 'onay_bekliyor' -and $g8.canliya_alim.durum -eq 'canlida' -and [string]$g8.kart.kart_id -eq '0008-k2' -and [string]$g8.kart.tur -eq 'onay' -and -not [string]$g8.onay_iste -and $kl8.Count -eq 1 -and [string]$kl8[0].kart_id -eq '0008-k2') "$($g8.asama) $([string]$g8.kart.kart_id) liste $($kl8.Count)"

    Write-Host ''
    Write-Host '7c) Dil kataloğu (E01a): geçerli katalog yeni dosya olarak canlıya alınır; yarım katalog yakalanır, eklenen dosya geri çekilir'
    $ayarJ.kendini_gelistirme.otomatik = $true
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom); Ayarlari-Yukle
    $g9 = Kendi-Gorevi '0009-katalog'
    Dalda-Degistir $g9 { param($wt)
        New-Item -ItemType Directory -Force (Join-Path $wt 'lang') | Out-Null
        [IO.File]::WriteAllText((Join-Path $wt 'lang\en.json'), '{ "panel.title": "Office {NAME}" }', $utf8)
        [IO.File]::WriteAllText((Join-Path $wt 'lang\tr.json'), '{ "panel.title": "Ofis {NAME}" }', $utf8) }
    Adim-CanliyaAl $g9; Gorev-Kaydet $g9
    $g9 = Gorev-Oku '0009-katalog'
    $k9 = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'geçerli katalog: yeni dosya olarak canlıda, doğrulama raporunda "Katalog geçerli"' ($g9.asama -eq 'tamam' -and (Test-Path (Join-Path $kum 'lang\tr.json')) -and @($k9.eklenen) -contains 'lang\en.json' -and [string]$k9.dogrulama -match 'Katalog geçerli') "$($g9.asama) $(Kisalt ([string]$g9.son_hata) 200)"
    $enOnce = Dosya-Ozeti (Join-Path $kum 'lang\en.json'); $trOnce = Dosya-Ozeti (Join-Path $kum 'lang\tr.json')
    $basOnce = Git-T -C $ayna rev-parse HEAD
    $g10 = Kendi-Gorevi '0010-yarim-katalog'
    Dalda-Degistir $g10 { param($wt)
        [IO.File]::WriteAllText((Join-Path $wt 'lang\en.json'), '{ "panel.title": "Office {NAME}", "panel.new": "New" }', $utf8)
        New-Item -ItemType Directory -Force (Join-Path $wt 'programlar\ingilizce-gecis\plan') | Out-Null
        [IO.File]::WriteAllText((Join-Path $wt 'programlar\ingilizce-gecis\plan\yeni.md'), "yeni`n", $utf8) }
    Adim-CanliyaAl $g10; Gorev-Kaydet $g10
    $g10 = Gorev-Oku '0010-yarim-katalog'
    Dogrula 'yarım katalog: görev takıldı, geri alındı, neden katalog' ($g10.asama -eq 'takildi' -and $g10.canliya_alim.durum -eq 'geri_alindi' -and [string]$g10.canliya_alim.neden -match 'Katalog geçersiz') "$($g10.asama) $(Kisalt ([string]$g10.canliya_alim.neden) 200)"
    Dogrula 'yarım katalog: katalog önceki SHA256 değerinde, eklenen plan dosyası geri çekildi, ayna eski commit''te' ((Dosya-Ozeti (Join-Path $kum 'lang\en.json')) -eq $enOnce -and (Dosya-Ozeti (Join-Path $kum 'lang\tr.json')) -eq $trOnce -and -not (Test-Path (Join-Path $kum 'programlar\ingilizce-gecis\plan\yeni.md')) -and (Git-T -C $ayna rev-parse HEAD) -eq $basOnce)

    Write-Host ''
    Write-Host '8) Gizli kat: canlıya alma kayıtları korunan kimliği içermez (başarı ve hata yolu)'
    # Yalnız sentetik belirteçler; gerçek kat bilgisi kullanılmaz
    $gkKok = 'katlar\zqx-klasor-7k'
    $belirtec = @('zqx-korunan-7k', 'Zqx Sentetik Kat', 'zqx-klasor-7k', 'Zqx')
    [IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), (([pscustomobject]@{ katlar = @(
        [pscustomobject][ordered]@{ id = 'ana'; ad = 'AI Ekip Ofisi'; kisa_ad = 'AI Ekip'; kat_no = 0; tur = 'ekip'; kok = '' },
        [pscustomobject][ordered]@{ id = 'zqx-korunan-7k'; ad = 'Zqx Sentetik Kat'; kisa_ad = 'Zqx'; kat_no = 9; tur = 'ekip'; kok = $gkKok; gizli = $true }) }) | ConvertTo-Json -Depth 5), $bom)
    $gkKlasor = Join-Path $kum $gkKok
    New-Item -ItemType Directory -Force $gkKlasor | Out-Null
    [IO.File]::WriteAllText((Join-Path $gkKlasor 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager')) }) | ConvertTo-Json -Depth 5), $bom)
    [IO.File]::WriteAllText((Join-Path $gkKlasor 'ayarlar.json'), '{ "kat_testi": true }', $bom)
    $ayarJ.kendini_gelistirme.otomatik = $true
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 10), $bom); Ayarlari-Yukle
    $sizinti = { param([string]$T) foreach ($b in $belirtec) { if ($T -match [regex]::Escape($b)) { return $true } }; return $false }
    $klasorMetni = { param([string]$Y) $s = ''; foreach ($f in @(Get-ChildItem -LiteralPath $Y -File -Recurse -ErrorAction SilentlyContinue)) { $s += [IO.File]::ReadAllText($f.FullName) + "`n" }; return $s }
    $m = Gizli-Maskele 'yüklendi: zqx-korunan-7k · ZQX SENTETIK KAT · katlar\zqx-klasor-7k · ana'
    Dogrula 'maskeleme: kimlik, ad (büyük harf), klasör çıkar; gizli olmayan kat kalır' (-not (& $sizinti $m) -and $m -match '\[korunan kat\]' -and $m -match 'ana$') $(if (& $sizinti $m) { 'sızıntı var' } else { '' })
    # #0297 (suspected issue 3): one Gizli-Maskele with both rules; parola / password values are masked in any letter case and
    # in the same call as the floor tokens (before the fix kendini.ps1 replaced altyapi.ps1's password-only version)
    $m2 = Gizli-Maskele 'Parola: Zx9!sahte PASSWORD=Qq7sahte pwd : w0sahte API_KEY=k3ysahte zqx-korunan-7k bitti'
    Dogrula 'maskeleme (#0297): parola, PASSWORD, pwd, API_KEY değerleri her harf büyüklüğünde *** olur; gizli kat aynı çağrıda maskelenir' (-not ($m2 -match 'Zx9!sahte|Qq7sahte|w0sahte|k3ysahte') -and ([regex]::Matches($m2, '\*\*\*')).Count -eq 4 -and $m2 -match '\[korunan kat\]' -and $m2 -match 'bitti$') $m2
    $tanimlar = @(Get-ChildItem -LiteralPath $kum -Filter '*.ps1' -File | Where-Object { [IO.File]::ReadAllText($_.FullName) -match '(?m)^\s*function\s+Gizli-Maskele\b' } | ForEach-Object { $_.Name })
    Dogrula "Gizli-Maskele tek dosyada tanımlı (#0297): $($tanimlar -join ', ')" ($tanimlar.Count -eq 1 -and $tanimlar[0] -eq 'kendini.ps1')

    $g4 = Kendi-Gorevi '0004-gizli-basari'
    Dalda-Degistir $g4 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nGIZLI-BASARI`n", $utf8) }
    Adim-CanliyaAl $g4; Gorev-Kaydet $g4
    $g4 = Gorev-Oku '0004-gizli-basari'
    $k4 = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'başarı yolu: gizli kat yüklendi, görev canlıda' ($g4.asama -eq 'tamam' -and $g4.canliya_alim.durum -eq 'canlida' -and [string]$k4.dogrulama -match 'Kat yüklendi: korunan kat #1' -and [string]$k4.dogrulama -match 'Kat yüklendi: ana') "$($g4.asama) $(Kisalt ([string]$g4.son_hata) 200)"
    $m4 = (& $klasorMetni (Gorev-Klasoru '0004-gizli-basari')) + (Oku (Canli-Kayit-Yolu)) + (Oku (Join-Path ([string]$k4.yedek) 'canliya-alim.json'))
    Dogrula 'başarı yolu: Markdown, JSON kayıtları ve görev durumu korunan belirteç içermez' ((-not (& $sizinti $m4)) -and $m4.Length -gt 0)

    Remove-Item -LiteralPath (Join-Path $gkKlasor 'ayarlar.json') -Force   # gizli kat artık yüklenemez: doğrulama geçmemeli
    $g5 = Kendi-Gorevi '0005-gizli-hata'
    Dalda-Degistir $g5 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nGIZLI-HATA`n", $utf8) }
    Adim-CanliyaAl $g5; Gorev-Kaydet $g5
    $g5 = Gorev-Oku '0005-gizli-hata'
    $md5 = Oku (Join-Path (Gorev-Klasoru '0005-gizli-hata') 'canliya-alim.md')
    Dogrula 'hata yolu: yükleme hatası gizlenmez; görev takıldı, geri alındı, canlı eski halinde' ($g5.asama -eq 'takildi' -and $g5.canliya_alim.durum -eq 'geri_alindi' -and $md5 -match 'Kat yüklenemedi: korunan kat #1' -and [string]$g5.son_hata -match 'doğrulamadan geçmedi' -and (Oku (Join-Path $kum 'istemler\denetci.md')) -notmatch 'GIZLI-HATA') "$($g5.asama)"
    $y5 = Join-Path (Join-Path $kum 'yedek') '*-0005'
    $m5 = (& $klasorMetni (Gorev-Klasoru '0005-gizli-hata')) + [string]$g5.son_hata + [string]$g5.canliya_alim.neden
    foreach ($yk in @(Get-ChildItem -Path $y5 -Directory -ErrorAction SilentlyContinue)) { $m5 += Oku (Join-Path $yk.FullName 'canliya-alim.json') }
    Dogrula 'hata yolu: Markdown, JSON dogrulama, neden ve son_hata korunan belirteç ya da ham çıktı içermez' ((-not (& $sizinti $m5)) -and $m5 -match 'ham çıktısı kayda alınmadı')
    if ($OrnekKlasoru) {
        New-Item -ItemType Directory -Force $OrnekKlasoru | Out-Null
        Copy-Item -LiteralPath (Join-Path (Gorev-Klasoru '0004-gizli-basari') 'canliya-alim.md') -Destination (Join-Path $OrnekKlasoru 'basari-canliya-alim.md') -Force
        Copy-Item -LiteralPath (Join-Path ([string]$k4.yedek) 'canliya-alim.json') -Destination (Join-Path $OrnekKlasoru 'basari-canliya-alim.json') -Force
        Copy-Item -LiteralPath (Join-Path (Gorev-Klasoru '0005-gizli-hata') 'canliya-alim.md') -Destination (Join-Path $OrnekKlasoru 'hata-canliya-alim.md') -Force
        Copy-Item -LiteralPath (Join-Path (Gorev-Klasoru '0005-gizli-hata') 'durum.json') -Destination (Join-Path $OrnekKlasoru 'hata-durum.json') -Force -ErrorAction SilentlyContinue
        Write-Host "Sentetik kayıt örnekleri: $OrnekKlasoru"
    }

    Write-Host ''
    Write-Host '9) Panel doğrulaması (#0217): zaman aşımı ve yeniden deneme (sahte HTTP, sanal saat, sahte bekleme; gerçek istek ve bekleme yok)'
    $gercek17 = @{}
    foreach ($ad in @('Http-Al', 'Panel-Bilgisi', 'Panel-Yeniden-Baslat', 'Kalp')) { $gercek17[$ad] = (Get-Item -LiteralPath "function:$ad").ScriptBlock }
    # Saat bir betik bloğudur (kendini.ps1 > $script:SaatSimdi; yeni fonksiyon adı açılmaz): gerçeği ayrıca saklanır
    $gercekSaat17 = $script:SaatSimdi

    # 9a) Gerçek Http-Al: varsayılan zaman aşımı 10 sn kalır (Invoke-WebRequest sahtesi aldığı TimeoutSec değerini kaydeder)
    $iwr17 = New-Object Collections.Generic.List[int]; $iwrHata17 = $false
    function Invoke-WebRequest { param([switch]$UseBasicParsing, $Uri, $Headers, [int]$TimeoutSec)
        $iwr17.Add($TimeoutSec)
        if ($iwrHata17) { throw 'sahte zaman aşımı' }
        return [pscustomobject]@{ StatusCode = 200; Content = '<script>' } }
    try {
        $a1 = Http-Al 'http://127.0.0.1:1/'
        $a2 = Http-Al 'http://127.0.0.1:1/' @{} 60
        $a3 = Http-Al 'http://127.0.0.1:1/' -ZamanAsimi 0
        $iwrHata17 = $true; $a4 = Http-Al 'http://127.0.0.1:1/' @{} 60; $iwrHata17 = $false
    } finally { Remove-Item -Path 'function:\Invoke-WebRequest' -Force -ErrorAction SilentlyContinue }
    Dogrula 'Http-Al: zaman aşımı verilmezse 10 sn, 60 verilirse 60, 0 verilirse 10; yanıt biçimi aynı' ($iwr17.Count -eq 4 -and $iwr17[0] -eq 10 -and $iwr17[1] -eq 60 -and $iwr17[2] -eq 10 -and $iwr17[3] -eq 60 -and $a1.kod -eq 200 -and [string]$a2.metin -eq '<script>' -and $a3.kod -eq 200) ($iwr17 -join ',')
    Dogrula 'Http-Al: istek hata verirse (zaman aşımı) kod 0' ($a4.kod -eq 0) "$($a4.kod)"
    Dogrula 'Invoke-WebRequest sahtesi kaldırıldı' (-not (Test-Path -Path 'function:\Invoke-WebRequest'))

    # Sahteler: sanal saat, bekleme yalnız saati ilerletir, HTTP yol başına yanıt listesinden (liste bitince son yanıt tekrarlanır)
    $script:Saat17 = [datetime]'2026-01-01T00:00:00'
    $script:Uyku17 = New-Object Collections.Generic.List[double]
    $script:Cagri17 = New-Object Collections.Generic.List[object]
    $script:Yanit17 = @{}; $script:Sira17 = @{}; $script:PanelYok17 = $false; $script:Yeniden17 = 0
    function T17-Yanit([int]$Kod, [string]$Metin = '', [double]$Sn = 0) { return [pscustomobject]@{ kod = $Kod; metin = $Metin; sn = $Sn } }
    function T17-Sifirla([hashtable]$Yanitlar = @{}) {
        $script:Saat17 = [datetime]'2026-01-01T00:00:00'; $script:Uyku17.Clear(); $script:Cagri17.Clear(); $script:Sira17 = @{}; $script:Yeniden17 = 0; $script:PanelYok17 = $false; $script:Kalp17 = 0
        $script:Yanit17 = @{ '/' = @(T17-Yanit 200 "<html><script>const ANAHTAR = 'k17';</script></html>"); '/api/durum' = @(T17-Yanit 200 '{}'); '/kat/*' = @(T17-Yanit 200 '<html><script>1</script></html>') }
        foreach ($yk in @($Yanitlar.Keys)) { $script:Yanit17[$yk] = @($Yanitlar[$yk]) }
    }
    function T17-Gecen { return [int][math]::Round(($script:Saat17 - [datetime]'2026-01-01T00:00:00').TotalSeconds) }
    function T17-Zamanlar([string]$Desen) { return @($script:Cagri17 | Where-Object { $_.yol -like $Desen } | ForEach-Object { [int]$_.zaman }) }
    try {
        function Http-Al([string]$Url, [hashtable]$Baslik = @{}, [int]$ZamanAsimi = 10) {
            $yol = ([uri]$Url).AbsolutePath
            $script:Cagri17.Add([pscustomobject]@{ yol = $yol; zaman = $ZamanAsimi })
            $an = $yol; if (-not $script:Yanit17.ContainsKey($an) -and $yol -like '/kat/*') { $an = '/kat/*' }
            if (-not $script:Yanit17.ContainsKey($an)) { $script:Saat17 = $script:Saat17.AddSeconds($ZamanAsimi); return [pscustomobject]@{ kod = 0; metin = 'yanıt yok' } }
            $liste = @($script:Yanit17[$an])
            $i = [int]$script:Sira17[$an]; $script:Sira17[$an] = $i + 1
            $y = $liste[[math]::Min($i, $liste.Count - 1)]
            $script:Saat17 = $script:Saat17.AddSeconds([double]$y.sn)
            return [pscustomobject]@{ kod = [int]$y.kod; metin = [string]$y.metin }
        }
        $script:SaatSimdi = { return $script:Saat17 }
        function Start-Sleep([int]$Seconds = 0, [int]$Milliseconds = 0) { $script:Uyku17.Add($Seconds + $Milliseconds / 1000.0); $script:Saat17 = $script:Saat17.AddSeconds($Seconds).AddMilliseconds($Milliseconds) }
        function Panel-Bilgisi { if ($script:PanelYok17) { return $null }; return [pscustomobject]@{ port = 1 } }
        function Panel-Yeniden-Baslat { $script:Yeniden17++ }
        $script:Kalp17 = 0; $script:KalpDurum17 = ''
        function Kalp([string]$Durum) { $script:Kalp17++; $script:KalpDurum17 = $Durum }
        $u17 = 'http://127.0.0.1:1/kat/ana/'

        # 9b) $script:PanelSayfasiDene birim denetimleri
        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 500 'hata' 1) }
        $p = & $script:PanelSayfasiDene $u17
        Dogrula 'sayfa: her denemede 500 → düşer, 3 deneme, aralarda iki kez 5 sn, son kod 500' (-not $p.gecti -and $p.kod -eq 500 -and $p.deneme -eq 3 -and $script:Uyku17.Count -eq 2 -and @($script:Uyku17 | Where-Object { $_ -ne 5 }).Count -eq 0 -and $script:Cagri17.Count -eq 3) "kod $($p.kod), deneme $($p.deneme), bekleme $($script:Uyku17 -join ',')"
        Dogrula 'sayfa: her denemede kalp atışı tazelenir (bekçi doğrulamanın ortasında döngüyü öldürmesin): 3 deneme → 3 Kalp' ($script:Kalp17 -eq 3 -and $script:KalpDurum17 -eq 'canlıya alma doğrulanıyor') "$($script:Kalp17) Kalp, '$($script:KalpDurum17)'"
        Dogrula 'sayfa: her istek 60 sn zaman aşımıyla' (@(T17-Zamanlar '/kat/*' | Where-Object { $_ -ne 60 }).Count -eq 0 -and @(T17-Zamanlar '/kat/*').Count -eq 3) ((T17-Zamanlar '/kat/*') -join ',')
        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 200 '<html>betik yok</html>' 1) }
        $p = & $script:PanelSayfasiDene $u17
        Dogrula 'sayfa: 200 ama <script yok → düşer, 3 deneme' (-not $p.gecti -and $p.kod -eq 200 -and $p.deneme -eq 3) "kod $($p.kod), deneme $($p.deneme)"
        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 0 'zaman aşımı' 60) }
        $p = & $script:PanelSayfasiDene $u17
        Dogrula 'sayfa: sunucu hiç yanıt vermiyor (kod 0) → düşer, 3 deneme, süre 3x60 + 2x5 = 190 sn' (-not $p.gecti -and $p.kod -eq 0 -and $p.deneme -eq 3 -and $p.sure -eq 190) "kod $($p.kod), deneme $($p.deneme), $($p.sure) sn"
        T17-Sifirla @{ '/kat/ana/' = @((T17-Yanit 0 'zaman aşımı' 25), (T17-Yanit 200 '<script>x</script>' 0)) }
        $p = & $script:PanelSayfasiDene $u17
        Dogrula 'sayfa: önce kod 0, sonra 200 + <script → geçer, 2 deneme, bir bekleme, süre sanal saatle 25 + 5 = 30 sn' ($p.gecti -and $p.kod -eq 200 -and $p.deneme -eq 2 -and $script:Uyku17.Count -eq 1 -and $p.sure -eq 30) "deneme $($p.deneme), $($p.sure) sn, bekleme $($script:Uyku17.Count)"
        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 200 '<script>x</script>' 25) }
        $p = & $script:PanelSayfasiDene $u17
        Dogrula 'sayfa: ilk denemede 200 + <script → 1 deneme, bekleme yok' ($p.gecti -and $p.deneme -eq 1 -and $script:Uyku17.Count -eq 0 -and $p.sure -eq 25 -and $script:Cagri17.Count -eq 1) "deneme $($p.deneme), $($p.sure) sn"

        # 9c) $script:PanelKokBekle: saatle ölçülen en az 120 sn pencere
        T17-Sifirla @{ '/' = (@(1..89 | ForEach-Object { T17-Yanit 0 '' 0 }) + @(T17-Yanit 200 '<script>' 0)) }
        $b = & $script:PanelKokBekle 120
        Dogrula '"/" ancak sanal 90. sn''de 200 dönüyor → bulunur, ilk 200''de durur' ($b -and [int]$b.port -eq 1 -and (T17-Gecen) -eq 90 -and $script:Cagri17.Count -eq 90) "$(T17-Gecen) sn, $($script:Cagri17.Count) istek"
        Dogrula '"/" bekleme istekleri 10 sn zaman aşımıyla' (@(T17-Zamanlar '/' | Where-Object { $_ -ne 10 }).Count -eq 0)
        T17-Sifirla @{ '/' = @(T17-Yanit 0 '' 0) }
        $b = & $script:PanelKokBekle 120
        Dogrula '"/" hiç yanıt vermiyor (anında 0) → $null, sanal süre en az 120 sn' ($null -eq $b -and (T17-Gecen) -ge 120) "$(T17-Gecen) sn"
        Dogrula '"/" beklemesi boyunca kalp atışı her turda tazelenir (birden çok Kalp, istek sayısı kadar)' ($script:Kalp17 -gt 1 -and $script:Kalp17 -eq $script:Cagri17.Count) "$($script:Kalp17) Kalp, $($script:Cagri17.Count) istek"
        T17-Sifirla @{ '/' = @(T17-Yanit 0 'zaman aşımı' 10) }
        $b = & $script:PanelKokBekle 120
        Dogrula '"/" her istekte 10 sn zaman aşımı → $null, pencere yine en az 120 sn (döngü sayısına değil saate bağlı)' ($null -eq $b -and (T17-Gecen) -ge 120 -and $script:Cagri17.Count -lt 30) "$(T17-Gecen) sn, $($script:Cagri17.Count) istek"
        T17-Sifirla; $script:PanelYok17 = $true
        $b = & $script:PanelKokBekle 120
        Dogrula 'sunucu bilgisi hiç yazılmıyor → $null, en az 120 sn, istek yok' ($null -eq $b -and (T17-Gecen) -ge 120 -and $script:Cagri17.Count -eq 0) "$(T17-Gecen) sn"

        # 9d) Canli-Dogrula üzerinden (kum havuzu; ayrıştırma ve kat yükleme gerçek, HTTP / saat / bekleme sahte)
        [IO.File]::WriteAllText((Join-Path $gkKlasor 'ayarlar.json'), '{ "kat_testi": true }', $bom)   # 8. bölümde bozulan gizli kat yeniden yüklenebilir
        [IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), (([pscustomobject]@{ katlar = @(
            [pscustomobject][ordered]@{ id = 'ana'; ad = 'AI Ekip Ofisi'; kisa_ad = 'AI Ekip'; kat_no = 0; tur = 'ekip'; kok = '' },
            [pscustomobject][ordered]@{ id = 'zqx-korunan-7k'; ad = 'Zqx Sentetik Kat'; kisa_ad = 'Zqx'; kat_no = 9; tur = 'ekip'; kok = $gkKok; gizli = $true; panel = 'panel-zqx.html' }) }) | ConvertTo-Json -Depth 5), $bom)

        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 500 'hata' 1); '/kat/zqx-korunan-7k/' = @((T17-Yanit 0 '' 60), (T17-Yanit 200 '<script>x</script>' 14)) }
        $c = Canli-Dogrula @('ofis\panel.html')
        Dogrula 'bütünleşik: /kat/ana/ her denemede 500 → doğrulama düşer, satır deneme ve süreyle' (-not $c.gecti -and $c.rapor -match 'Panel sayfası açılmadı: /kat/ana/ \(500\); 3 deneme, \d+ sn') (Kisalt $c.rapor 400)
        Dogrula 'bütünleşik: korunan kat paneli önce 0, sonra 200 → "2. denemede" satırı, etiket anonim, ham kimlik yok' ($c.rapor -match 'Panel sayfası açıldı: korunan kat paneli #1 \(2\. denemede, 79 sn\)' -and $c.rapor -notmatch 'zqx' -and $c.rapor -notmatch '\[korunan kat\]' -and $c.rapor -notmatch 'açılmadı: korunan') (Kisalt $c.rapor 400)
        Dogrula 'bütünleşik: panel sayfaları ve /api/durum 60 sn zaman aşımıyla; yalnız HTML değişince yeniden başlatma yok' (@(T17-Zamanlar '/kat/*' | Where-Object { $_ -ne 60 }).Count -eq 0 -and @(T17-Zamanlar '/kat/*').Count -eq 5 -and @(T17-Zamanlar '/api/durum').Count -eq 1 -and (T17-Zamanlar '/api/durum')[0] -eq 60 -and $script:Yeniden17 -eq 0) "sayfa $((T17-Zamanlar '/kat/*') -join ','); api $((T17-Zamanlar '/api/durum') -join ',')"

        T17-Sifirla @{ '/kat/ana/' = @((T17-Yanit 0 '' 60), (T17-Yanit 200 '<script>x</script>' 20)) }
        $c = Canli-Dogrula @('ofis\panel.html')
        Dogrula 'bütünleşik: yük altında yavaş ama sağlıklı panel (önce 0, sonra 200) → doğrulama geçer, rapor 2 deneme ve süre' ($c.gecti -and $c.rapor -match 'Panel sayfası açıldı: /kat/ana/ \(2\. denemede, 85 sn\)' -and $c.rapor -match 'Panel API yanıt veriyor' -and $c.rapor -notmatch 'açılmadı') (Kisalt $c.rapor 400)

        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 200 '<html>betik yok</html>' 1) }
        $c = Canli-Dogrula @('ofis\panel.html')
        Dogrula 'bütünleşik: 200 ama <script yok → doğrulama düşer' (-not $c.gecti -and $c.rapor -match 'Panel sayfası açılmadı: /kat/ana/ \(200\); 3 deneme') (Kisalt $c.rapor 400)

        T17-Sifirla @{ '/kat/ana/' = @(T17-Yanit 0 'zaman aşımı' 60) }
        $c = Canli-Dogrula @('ofis\panel.html')
        Dogrula 'bütünleşik: sunucu sayfaya hiç yanıt vermiyor (kod 0) → doğrulama düşer, 190 sn' (-not $c.gecti -and $c.rapor -match 'Panel sayfası açılmadı: /kat/ana/ \(0\); 3 deneme, 190 sn') (Kisalt $c.rapor 400)

        T17-Sifirla @{ '/' = @(T17-Yanit 0 '' 10) }
        $c = Canli-Dogrula @('ofis\ofis.ps1')
        Dogrula 'bütünleşik: yeniden başlatmadan sonra "/" hiç yanıt vermiyor → "yanıt vermedi", düşer, en az 120 sn beklendi, sayfa denetimi yapılmadı' (-not $c.gecti -and $c.rapor -match 'Panel sunucusu yeniden başlatıldıktan sonra yanıt vermedi' -and $script:Yeniden17 -eq 1 -and (T17-Gecen) -ge 120 -and @(T17-Zamanlar '/kat/*').Count -eq 0) "$(T17-Gecen) sn; $(Kisalt $c.rapor 300)"

        T17-Sifirla @{ '/' = (@(1..70 | ForEach-Object { T17-Yanit 0 '' 0 }) + @(T17-Yanit 200 "<html><script>const ANAHTAR = 'k17';</script></html>" 0)) }
        $c = Canli-Dogrula @('ofis\ofis.ps1')
        Dogrula 'bütünleşik: "/" yeniden başlatmadan ~71 sn sonra yanıt veriyor → bulunur, doğrulama geçer' ($c.gecti -and $c.rapor -match 'Panel yeniden başladı' -and $script:Yeniden17 -eq 1) (Kisalt $c.rapor 300)

        T17-Sifirla
        $c = Canli-Dogrula @('ortak.ps1')
        Dogrula 'bütünleşik: panele dokunmayan canlıya alma panel denetimini atlar (HTTP çağrısı yok, yeniden başlatma yok)' ($c.gecti -and $script:Cagri17.Count -eq 0 -and $script:Yeniden17 -eq 0) "$($script:Cagri17.Count) çağrı"
    } finally {
        foreach ($ad in @($gercek17.Keys)) { Set-Item -Path "function:\$ad" -Value $gercek17[$ad] }
        $script:SaatSimdi = $gercekSaat17
        Remove-Item -Path 'function:\Start-Sleep' -Force -ErrorAction SilentlyContinue
    }
    Dogrula 'sahteler geri alındı: Start-Sleep yine cmdlet, Http-Al / $script:SaatSimdi gerçek tanım' ((Get-Command Start-Sleep).CommandType -eq 'Cmdlet' -and [string]${function:Http-Al} -match 'Invoke-WebRequest' -and [string]$script:SaatSimdi -match 'Get-Date' -and [string]${function:Kalp} -match 'kalp\.json')

    Write-Host ''
    Write-Host '10) Canlıya alma bütünlüğü (#0297 H01 yarım canlıya alma, H02 sıraya girme, H03 git çakışması)'
    $isaretYolu = & $script:DeploymentPointerPath
    $gitDir = Join-Path $ayna '.git'
    $aynaTemiz = { (-not (Test-Path -LiteralPath (Join-Path $gitDir 'MERGE_HEAD'))) -and (-not (Test-Path -LiteralPath (Join-Path $gitDir 'REVERT_HEAD'))) -and -not (Test-MirrorClean $ayna -IndexDahil) }
    $ozetY = { param([string]$G) $y = Join-Path $kum $G; if (Test-Path -LiteralPath $y) { return (Dosya-Ozeti $y) }; return '' }

    # 10a) işaret yokken ve eski biçim günlükte hiçbir şey yapılmaz
    $basA = Git-T -C $ayna rev-parse HEAD; $ozetA = & $ozetY 'istemler\denetci.md'
    $r = Resume-PendingDeployment
    Dogrula '10a işaret yok: Resume-PendingDeployment hiçbir şey yapmaz (canlı, ayna ve yedek değişmez)' ($r -eq '' -and -not (Test-Path -LiteralPath $isaretYolu) -and (Git-T -C $ayna rev-parse HEAD) -eq $basA -and (& $ozetY 'istemler\denetci.md') -eq $ozetA) $r
    $eskiYedek = Join-Path $kum 'yedek\eski-bicim'; New-Item -ItemType Directory -Force $eskiYedek | Out-Null
    Json-Yaz ([pscustomobject]@{ gorev = '0000-eski'; yedek = $eskiYedek; degisen = @('istemler\denetci.md'); eklenen = @(); silinen = @(); geri_alindi = $false }) (Join-Path $eskiYedek 'canliya-alim.json')
    Json-Yaz ([pscustomobject]@{ kayit = (Join-Path $eskiYedek 'canliya-alim.json'); gorev = '0000-eski' }) $isaretYolu
    $r = Resume-PendingDeployment
    Dogrula '10a eski biçim günlüğe giden işaret: çökmez, işaret kalkar, canlıya dokunulmaz' ($r -eq '' -and -not (Test-Path -LiteralPath $isaretYolu) -and (& $ozetY 'istemler\denetci.md') -eq $ozetA) $r

    # 10b) H01: iki dosyalı canlıya alma ilk kopyadan sonra kesilir, açılışta önceki haline döner, yeniden denemede tam canlıya alınır
    $g11 = Kendi-Gorevi '0011-kesinti'
    Dalda-Degistir $g11 { param($wt)
        [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nKESINTI-1`n", $utf8)
        [IO.File]::WriteAllText((Join-Path $wt 'istemler\kesinti-yeni.md'), "kesinti yeni`n", $utf8) }
    $wt11 = [string]$g11.calisma_klasoru
    $aday11 = @{ 'istemler\denetci.md' = (Dosya-Ozeti (Join-Path $wt11 'istemler\denetci.md')); 'istemler\kesinti-yeni.md' = (Dosya-Ozeti (Join-Path $wt11 'istemler\kesinti-yeni.md')) }
    $once11 = & $ozetY 'istemler\denetci.md'
    $script:DeploymentCopyHook = { param($Yol) throw 'sahte kesinti' }
    $kesinti = ''
    try { Adim-CanliyaAl $g11 } catch { $kesinti = $_.Exception.Message } finally { $script:DeploymentCopyHook = $null }
    $p11 = Json-Oku $isaretYolu; $j11 = $null; if ($p11) { $j11 = Json-Oku ([string]$p11.kayit) }
    $kopyalanan = @($aday11.Keys | Where-Object { (& $ozetY $_) -eq $aday11[$_] })
    Dogrula '10b kesinti: işaret ve günlük (kopyalaniyor, aday + onceki_ozet) duruyor, canlı yarım (2 dosyadan 1''i aday)' ($kesinti -match 'sahte kesinti' -and $j11 -and [string]$j11.durum -eq 'kopyalaniyor' -and $j11.aday -and $j11.onceki_ozet -and $kopyalanan.Count -eq 1) "kopyalanan $($kopyalanan.Count); $kesinti"
    $r = Resume-PendingDeployment
    $d11 = Gorev-Oku '0011-kesinti'; $j11 = Json-Oku ([string]$p11.kayit)
    Dogrula '10b yeniden başlatma: canlı tam önceki halinde (özetle), eklenen dosya yok, işaret yok' ($r -eq '' -and (& $ozetY 'istemler\denetci.md') -eq $once11 -and -not (Test-Path -LiteralPath (Join-Path $kum 'istemler\kesinti-yeni.md')) -and -not (Test-Path -LiteralPath $isaretYolu)) $r
    Dogrula '10b ayna birleştirmeden önceki commit''te ve temiz; günlük geri_alindi; görev canliya_al, kesinti 1' ((Git-T -C $ayna rev-parse HEAD) -eq [string]$j11.onceki -and (& $aynaTemiz) -and [string]$j11.durum -eq 'geri_alindi' -and $d11.asama -eq 'canliya_al' -and [int]$d11.canliya_alim_kesinti -eq 1 -and $d11.canliya_alim.durum -eq 'geri_alindi') "$($d11.asama) $([string]$j11.durum)"
    Adim-CanliyaAl $d11; Gorev-Kaydet $d11
    $d11 = Gorev-Oku '0011-kesinti'; $k11 = Json-Oku (Canli-Kayit-Yolu)
    $esit11 = @($aday11.Keys | Where-Object { (& $ozetY $_) -eq $aday11[$_] })
    Dogrula '10b yeniden deneme: iki dosya da adayın özetinde, görev tamam, işaret yok' ($d11.asama -eq 'tamam' -and $d11.canliya_alim.durum -eq 'canlida' -and $esit11.Count -eq 2 -and -not (Test-Path -LiteralPath $isaretYolu)) "$($d11.asama) $($esit11.Count)"
    Dogrula '10b yayımlanan kayıt aday özetlerini taşır ve canlıdaki baytlarla aynı' ($k11.aday -and [string]$k11.durum -eq 'canlida' -and @($aday11.Keys | Where-Object { [string]$k11.aday.$_ -ne $aday11[$_] }).Count -eq 0)

    # 10c) H01: "değişiklik yok" yalnız canlı aynayla bayt bayt aynıysa
    $g12 = Kendi-Gorevi '0012-kopru'
    Dalda-Degistir $g12 { param($wt) New-Item -ItemType Directory -Force (Join-Path $wt 'host\kopru') | Out-Null; [IO.File]::WriteAllText((Join-Path $wt 'host\kopru\deneme.ps1'), "# deneme`r`n'ok'`r`n", $bom) }
    Adim-CanliyaAl $g12; Gorev-Kaydet $g12
    $kopruAday = Dosya-Ozeti (Join-Path ([string]$g12.calisma_klasoru) 'host\kopru\deneme.ps1')
    Dogrula '10c köprü dosyası canlıya alındı' ((Gorev-Oku '0012-kopru').asama -eq 'tamam' -and (& $ozetY 'host\kopru\deneme.ps1') -eq $kopruAday)
    [IO.File]::WriteAllText((Join-Path $kum 'host\kopru\deneme.ps1'), "# elle bozuldu`r`n", $bom)   # canlı aynadan ayrıldı (host\ canlıdan eşitlenmez)
    $g13 = Kendi-Gorevi '0013-kapsam-disi'
    Dalda-Degistir $g13 { param($wt) New-Item -ItemType Directory -Force (Join-Path $wt 'cikti') | Out-Null; [IO.File]::WriteAllText((Join-Path $wt 'cikti\not.md'), "not`n", $utf8) }
    Adim-CanliyaAl $g13; Gorev-Kaydet $g13
    $d13 = Gorev-Oku '0013-kapsam-disi'
    Dogrula '10c birleştirme farkı boş ama canlı farklı: "değişiklik yok" denmez, fark canlıya alınır' ($d13.canliya_alim.durum -eq 'canlida' -and (& $ozetY 'host\kopru\deneme.ps1') -eq $kopruAday) "$($d13.canliya_alim.durum)"
    $g14 = Kendi-Gorevi '0014-gercekten-yok'
    Dalda-Degistir $g14 { param($wt) New-Item -ItemType Directory -Force (Join-Path $wt 'cikti') | Out-Null; [IO.File]::WriteAllText((Join-Path $wt 'cikti\not2.md'), "not2`n", $utf8) }
    Adim-CanliyaAl $g14; Gorev-Kaydet $g14
    Dogrula '10c canlı aynayla aynı: değişiklik yok, işaret kalmaz' ((Gorev-Oku '0014-gercekten-yok').canliya_alim.durum -eq 'degisiklik_yok' -and -not (Test-Path -LiteralPath $isaretYolu))

    # 10d) H02: iki canlıya alma iç içe geçirilir (A ayrı süreçte, kopyada yavaşlatılmış); B kilitte bekler, kimse ötekinin içeriğini yayımlamaz
    $g15 = Kendi-Gorevi '0015-paralel-a'
    Dalda-Degistir $g15 { param($wt) [IO.File]::WriteAllText((Join-Path $wt 'istemler\paralel-a.md'), "A`n", $utf8) }
    $g16 = Kendi-Gorevi '0016-paralel-b'
    Dalda-Degistir $g16 { param($wt) [IO.File]::WriteAllText((Join-Path $wt 'istemler\paralel-b.md'), "B`n", $utf8) }
    $cocuk = Join-Path $ust 'paralel-a.ps1'; $cocukLog = Join-Path $ust 'paralel-a.log'
    [IO.File]::WriteAllText($cocuk, ((@('$ErrorActionPreference = ''Stop''', '$env:AIEKIP_KAT = ''''',
        (". '{0}'" -f (Join-Path $kum 'ortak.ps1')), (". '{0}'" -f (Join-Path $kum 'rapor.ps1')), (". '{0}'" -f (Join-Path $kum 'ekip.ps1')), 'Ayarlari-Yukle',
        '$script:DeploymentCopyHook = { param($Yol) Start-Sleep -Seconds 6 }',
        '$g = Gorev-Oku ''0015-paralel-a''; Adim-CanliyaAl $g; Gorev-Kaydet $g', '''A-BITTI''') -join "`r`n") + "`r`n"), $bom)
    $pc = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cocuk) `
        -WindowStyle Hidden -PassThru -RedirectStandardOutput $cocukLog -RedirectStandardError ($cocukLog + '.err')
    $son = (Get-Date).AddSeconds(120)
    while (-not (Test-Path -LiteralPath $isaretYolu) -and -not $pc.HasExited -and (Get-Date) -lt $son) { Start-Sleep -Milliseconds 100 }
    $aSuruyordu = Test-Path -LiteralPath $isaretYolu
    Adim-CanliyaAl $g16; Gorev-Kaydet $g16
    $null = $pc.WaitForExit(240000)
    $d15 = Gorev-Oku '0015-paralel-a'; $d16 = Gorev-Oku '0016-paralel-b'; $k16 = Json-Oku (Canli-Kayit-Yolu)
    $j15y = Join-Path ([string]$d15.canliya_alim.yedek) 'canliya-alim.json'; $j15 = Json-Oku $j15y
    $j16 = Json-Oku (Join-Path ([string]$d16.canliya_alim.yedek) 'canliya-alim.json')
    $aSon = $null; if (Test-Path -LiteralPath $j15y) { $aSon = (Get-Item -LiteralPath $j15y).LastWriteTime }
    Dogrula '10d A sürerken B kilitte bekledi: B''nin günlüğü A''nın son günlük yazımından sonra açıldı' ($aSuruyordu -and $j15 -and $j16 -and $aSon -and ([datetime][string]$j16.zaman) -ge $aSon) "A sürüyordu=$aSuruyordu; A son=$aSon; B=$([string]$j16.zaman); $(Kisalt (Oku ($cocukLog + '.err')) 200)"
    Dogrula '10d iki iş de canlıda; her günlük yalnız kendi dosyasını taşır' ($d15.asama -eq 'tamam' -and $d16.asama -eq 'tamam' -and ((@($j15.aday.PSObject.Properties | ForEach-Object { $_.Name })) -join ',') -eq 'istemler\paralel-a.md' -and ((@($j16.aday.PSObject.Properties | ForEach-Object { $_.Name })) -join ',') -eq 'istemler\paralel-b.md') "$($d15.asama) $($d16.asama)"
    Dogrula '10d yayımlanan kayıt B''nin; özeti canlıdaki baytlarla aynı; A''nın dosyası da canlıda adayıyla aynı' ([string]$k16.gorev -eq '0016-paralel-b' -and [string]$k16.aday.'istemler\paralel-b.md' -eq (& $ozetY 'istemler\paralel-b.md') -and [string]$j15.aday.'istemler\paralel-a.md' -eq (& $ozetY 'istemler\paralel-a.md'))

    # Immutable staging: mutate mirror working files after the first live copy. The remaining copy must use the staged blob.
    $g20 = Kendi-Gorevi '0020-immutable'
    Dalda-Degistir $g20 { param($wt)
        [IO.File]::WriteAllText((Join-Path $wt 'istemler\immutable-a.md'), "A candidate`n", $utf8)
        [IO.File]::WriteAllText((Join-Path $wt 'istemler\immutable-b.md'), "B candidate`n", $utf8) }
    $expected20 = @{}
    foreach ($rel20 in @('istemler\immutable-a.md', 'istemler\immutable-b.md')) { $expected20[$rel20] = Dosya-Ozeti (Join-Path $g20.calisma_klasoru $rel20) }
    $script:DeploymentCopyHook = {
        param($Rel)
        foreach ($rel20 in @('istemler\immutable-a.md', 'istemler\immutable-b.md')) {
            [IO.File]::WriteAllText((Join-Path $ayna $rel20), 'changed working tree', $utf8)
        }
    }
    try { Adim-CanliyaAl $g20; Gorev-Kaydet $g20 } finally { $script:DeploymentCopyHook = $null }
    $pub20 = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'immutable stage: working-tree mutation cannot alter live bytes or published hashes' ($g20.asama -eq 'tamam' -and @($expected20.Keys | Where-Object { (& $ozetY $_) -cne $expected20[$_] -or [string]$pub20.aday.$_ -cne $expected20[$_] }).Count -eq 0)
    Git-T -C $ayna reset --hard HEAD | Out-Null

    # 10e) H03: çakışan birleştirme, yarım birleştirmesi olan ayna, çakışan geri alma
    $g17 = Kendi-Gorevi '0017-cakisma'
    Dalda-Degistir $g17 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\denetci.md'), "`nDAL-SATIRI`n", $utf8) }
    [IO.File]::AppendAllText((Join-Path $kum 'istemler\denetci.md'), "`nCANLI-SATIRI`n", $utf8)   # canlıda aynı yere başka satır
    $denetciCanli = & $ozetY 'istemler\denetci.md'
    Adim-CanliyaAl $g17; Gorev-Kaydet $g17
    $d17 = Gorev-Oku '0017-cakisma'
    Dogrula '10e çakışan birleştirme: iş takıldı, MERGE_HEAD yok, ayna temiz, canlı değişmedi, işaret yok' ($d17.asama -eq 'takildi' -and [string]$d17.son_hata -match 'çakıştı' -and (& $aynaTemiz) -and (& $ozetY 'istemler\denetci.md') -eq $denetciCanli -and -not (Test-Path -LiteralPath $isaretYolu)) "$($d17.asama) $(Kisalt ([string]$d17.son_hata) 150)"
    Git-T -C $ayna -c user.name=t -c user.email=t@t merge --no-ff --no-edit ([string]$g17.dal) | Out-Null   # aynayı yarım birleştirmede bırak
    $yarim = Test-Path -LiteralPath (Join-Path $gitDir 'MERGE_HEAD')
    [IO.File]::AppendAllText((Join-Path $kum 'istemler\lider-plan.md'), "`nESITLENMEMELI`n", $utf8)
    $h = Ofis-Kaynagi-Esitle 'test'
    $d17.asama = 'canliya_al'; Gorev-Kaydet $d17
    Adim-CanliyaAl $d17; Gorev-Kaydet $d17
    $d17 = Gorev-Oku '0017-cakisma'
    Dogrula '10e yarım birleştirmesi olan ayna reddedilir: eşitleme yapılmaz, canlıya alma takılır' ($yarim -and $h -match 'temiz değil' -and (Oku (Join-Path $ayna 'istemler\lider-plan.md')) -notmatch 'ESITLENMEMELI' -and $d17.asama -eq 'takildi' -and [string]$d17.son_hata -match 'temiz değil') "$h | $(Kisalt ([string]$d17.son_hata) 150)"
    Git-T -C $ayna merge --abort | Out-Null
    $g19 = Kendi-Gorevi '0019-geri-cakisma'
    Dalda-Degistir $g19 { param($wt) [IO.File]::AppendAllText((Join-Path $wt 'istemler\lider-plan.md'), "`nG19`n", $utf8) }
    Adim-CanliyaAl $g19; Gorev-Kaydet $g19
    $once19 = & $ozetY 'istemler\lider-plan.md'
    $lp = Join-Path $kum 'istemler\lider-plan.md'
    [IO.File]::WriteAllText($lp, ([IO.File]::ReadAllText($lp, $utf8).Replace("`nG19`n", "`nG19-DEGISTI`n")), $utf8)   # aynı satır canlıda değişti
    [void](Ofis-Kaynagi-Esitle 'test')
    $h = Canliya-Alimi-Geri-Al '0019' 'test'
    $k19 = Json-Oku (Canli-Kayit-Yolu)
    Dogrula '10e conflicting revert is reported, task is stuck, REVERT_HEAD is removed and mirror matches restored live bytes' ((Gorev-Oku '0019-geri-cakisma').asama -eq 'takildi' -and $h -match 'Git conflict' -and (& $aynaTemiz) -and (Dosya-Ozeti (Join-Path $ayna 'istemler\lider-plan.md')) -eq (& $ozetY 'istemler\lider-plan.md') -and $k19.geri_alindi -and [string]$k19.ayna_geri_alma -match 'çakıştı' -and (Oku $lp) -notmatch 'G19') "$h | $([string]$k19.ayna_geri_alma) | $once19"

    # 10f) geri yükleme doğrulaması: eksik yedek ve tutmayan özet "tamamlandı" sayılmaz (sözleşme: ok, eksik, basarisiz, uyusmayan)
    $ek10 = Join-Path $ust 'eksik-yedek'; New-Item -ItemType Directory -Force $ek10 | Out-Null
    $gy = Yedekten-Geri-Yukle ([pscustomobject]@{ yedek = $ek10; degisen = @('istemler\denetci.md'); eklenen = @(); silinen = @(); onceki_ozet = [pscustomobject]@{ 'istemler\denetci.md' = 'YANLIS' } })
    Dogrula '10f eksik yedek: ok değil, eksik ve uyuşmayan listelenir, canlıya dokunulmaz' (-not $gy.ok -and @($gy.eksik) -contains 'istemler\denetci.md' -and @($gy.uyusmayan) -contains 'istemler\denetci.md' -and @($gy.basarisiz).Count -eq 0)
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    Write-Host ''
    Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
    if (-not $Koru) {
        try { Get-ChildItem -LiteralPath (Join-Path $kum 'calisma') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Git-T -C $ayna worktree remove --force $_.FullName | Out-Null } } catch {}
        Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue
    } else { Write-Host "Kum havuzu korundu: $ust" }
}
if ($script:Kalan -gt 0) { exit 1 }
exit 0
