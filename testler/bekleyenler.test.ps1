<#
bekleyenler.test.ps1 - #0136 B1: "Bekleyenler" kutusunu sınar (bekleyenler.ps1, ekip.ps1, uzman / kendini bitişleri, ofis\ofis.ps1 uçları).
Çevrimdışıdır: yapay zeka çağrılmaz, ekip döngüsü başlatılmaz, canlı ofise ve gerçek gorevler\ klasörüne dokunulmaz. Bütün
görevler %TEMP% altındaki kum havuzlarında kurulur.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\bekleyenler.test.ps1 [-Kaynak <betik klasörü>] [-Koru] [-Port 8797]

  K  kart türetme: soru (bekliyor_kullanici), kullanıcıya bırakılmış takılma, eski canlıya alma bekleyişi, Is-Bitir onay kartı
  Y  yanıt: gorev.md'ye kaynak ve zamanla tek blok, çift yanıt 409, "Sonra" = ertelendi, girdi denetimi, I/İ ı/i korunur
  D  döngü: soru -> kaldığı aşama, takılma -> sürer, onay -> devam işi / aşama, ret -> düzeltme, hata -> "Devam edemedi",
     aynı yanıt iki kez uygulanmaz, eski gorev.md yolu çalışır
  G  geçiş: 9127 + 9133 tek "Tasarım onayı" kartı (9133 üzerinde), tekrar çalışınca değişmez, onayla ikisi kapanır + devam işi
  S  sade dil: kart ve yeni bildirim metinlerinde iç terim yok; "turuncu" yanlış alarm vermez
  B2 (#0142): 18 Kapat (panel / telefon, kısıtlı hesap), 19 iptal / yerine iş açılmış / programda geçilmiş işler hiçbir geçişte karta
     dönmez (9040 / 9045 / 9061 / 9063), 20 çift iş (9133 -> 9137 / 9141), 21 İşleniyor, 22 adım adım onay (9123), 23 kartsız onay_bekliyor
  P  panel: GET /api/bekleyenler (anahtar, kat, gizli kat toplamın ve yanıtın dışında, kısıtlı hesap), POST /api/bekleyen-yanit
     (200, 409, 400, telefon kaynağı)
#>
param([string]$Kaynak = '', [switch]$Koru, [int]$Port = 8797)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-bekleyenler-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$kum = Join-Path $ust 'motor'
$kum2 = Join-Path $ust 'panel'
New-Item -ItemType Directory -Force $kum, $kum2 | Out-Null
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
function Hata-Metni([scriptblock]$Is) { try { & $Is | Out-Null; return '' } catch { return [string]$_.Exception.Message } }
function Var-mi([string]$Metin, [string]$Aranan) { return ($Metin.IndexOf($Aranan, [StringComparison]::Ordinal) -ge 0) }
function Say([string]$Metin, [string]$Aranan) { return ([regex]::Matches($Metin, [regex]::Escape($Aranan))).Count }

# ================================================================ motor kum havuzu
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ayarJ | ConvertTo-Json -Depth 12), $bom)
$uye = { param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad işleri" } }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'sorun-giderici' 'Incident Manager'), (& $uye 'gelistirici' 'Full-Stack Developer'), (& $uye 'denetci' 'Code Reviewer')) }) | ConvertTo-Json -Depth 5), $bom)
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), '{ "projeler": [] }', $bom)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
# Two jobs that belong together share one card; the engine's own table is empty
$script:BekleyenBirlesik = @{ '9133' = [pscustomobject]@{ uyeler = @('9127'); devam_baslik = 'Örnek Uygulama Aşama 2: tek EXE'; proje_gorevi = '9127' } }
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle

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
function Kart-Bul([string]$No) { foreach ($k in (Bekleyen-Kartlar)) { if ([string]$k.gorev -eq $No) { return $k } }; return $null }
# Virgül şart: tek kartlık dizi dönüşte açılır ve .Count kartın (OrderedDictionary) anahtar sayısını verir
function Kartlar-No([string]$No) { return , @((Bekleyen-Kartlar) | Where-Object { [string]$_.gorev -eq $No }) }
function Olaylar($G) { return @($G.gecmis | ForEach-Object { [string]$_.olay }) }
function Bildirimler { $f = Join-Path $YolDurum 'bildirimler.jsonl'; if (-not (Test-Path $f)) { return @() }; return @(Get-Content $f -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }
$script:KartMetinleri = New-Object Collections.Generic.List[string]
function Kart-Metinlerini-Topla {
    foreach ($k in (Bekleyen-Kartlar)) {
        $script:KartMetinleri.Add([string]$k.ne); $script:KartMetinleri.Add([string]$k.neden)
        foreach ($v in $k.secenekler.Values) { $script:KartMetinleri.Add([string]$v) }
    }
}

$surec = $null
try {
    # ------------------------------------------------------------ K
    Write-Host ''; Write-Host 'K: kart türetme'
    Dogrula 'onay_bekliyor etkin aşama değil (döngü seçmez), adı "Onayını bekliyor"' (($AktifAsamalar -notcontains 'onay_bekliyor') -and (Asama-Adi 'onay_bekliyor') -ceq 'Onayını bekliyor' -and (Asama-Adi 'bekliyor_kullanici') -ceq 'Yanıtını bekliyor')
    $g1 = Test-Gorevi '9601-soru' 'bekliyor_kullanici' @{ soru_zamani = (Simdi); soru_soran = 'urun'; soru_donus_asama = 'analiz' }
    Metin-Yaz (Join-Path (Gorev-Klasoru $g1.id) 'sorular.md') "KARAR: SORU_VAR`n`n## Sorular`n`n1. **Rapor hangi biçimde olsun?**`n2. Kaç şube dahil?"
    $g2 = Test-Gorevi '9602-takili' 'takildi' @{ cozum_durumu = 'kullanici'; takildi_zamani = (Simdi); takildi_asama = 'gelistirme'; cozum_kullaniciya = 'VPN bağlantısını açıp devam de.' }
    [void](Test-Gorevi '9603-takili-cozucude' 'takildi' @{ cozum_durumu = ''; takildi_zamani = (Simdi); takildi_asama = 'gelistirme' })
    [void](Test-Gorevi '9604-canli' 'tamam' @{ canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } })
    $k1 = Kart-Bul '9601'
    Dogrula 'soru kartı: tür soru, ilk soru, düğmeler yanıt / kapat / sonra, görev adı' ($k1 -and $k1.tur -eq 'soru' -and $k1.ne -ceq 'Rapor hangi biçimde olsun?' -and (@($k1.dugmeler) -join ',') -eq 'yanit,kapat,sonra' -and $k1.gorev_adi -eq 'Test 9601-soru' -and $k1.kart_id -match '^9601-k\d+$' -and $k1.durum -eq 'acik') "$($k1.ne) | $($k1.kart_id)"
    $k2 = Kart-Bul '9602'
    Dogrula 'kullanıcıya bırakılmış takılma: soru kartı, Incident Manager metni, Onayla / Yanıt / Kapat / Sonra' ($k2 -and $k2.tur -eq 'soru' -and $k2.ne -match 'VPN' -and (@($k2.dugmeler) -join ',') -eq 'onayla,yanit,kapat,sonra')
    Dogrula 'Incident Manager hâlâ inceliyorsa kart yok' ((Kartlar-No '9603').Count -eq 0)
    $k4 = Kart-Bul '9604'
    Dogrula 'eski "tamam ama canlıya alma bekliyor" kaydı: onay kartı' ($k4 -and $k4.tur -eq 'onay' -and (@($k4.dugmeler) -join ',') -eq 'onayla,reddet,kapat,sonra')
    # Is-Bitir: ONAY_ISTE doluysa onay_bekliyor + kart + bildirim; boşsa eski davranış (tamam)
    $g5 = Test-Gorevi '9605-onay' 'tamamla' @{ onay_iste = 'tasarim | Tasarımı onaylıyor musun?'; onay_sonrasi_is = 'Tek EXE geliştirmesini yap.'; dal = 'ekip/9605-onay'; commit = 'abc1234' }
    $sonuc = Is-Bitir $g5 'commit edildi' 'ekip/9605-onay @ abc1234'; Gorev-Kaydet $g5
    $g5 = Gorev-Oku '9605-onay'
    Dogrula 'Is-Bitir (ONAY_ISTE dolu): onay_bekliyor, tasarım onayı kartı 9605-k1, onay_iste temizlendi' ($sonuc -eq $true -and $g5.asama -eq 'onay_bekliyor' -and $g5.kart.kart_id -eq '9605-k1' -and $g5.kart.tur -eq 'tasarim_onayi' -and -not [string]$g5.onay_iste) "$($g5.asama)"
    # E03: bildirim metni seçili dilde (TR ya da EN; katalogsuz kum havuzunda EN kurtarma metni); ikisi de kabul edilir.
    $b5 = @(Bildirimler | Where-Object { [string]$_.baslik -like 'Onayını bekliyor*9605*' -or [string]$_.baslik -like 'Waiting for your approval*9605*' })
    $t5 = @(Bildirimler | Where-Object { [string]$_.baslik -like '*tamamlandı*9605*' -or [string]$_.baslik -like 'Task completed*9605*' })
    Dogrula 'Is-Bitir: "Onayını bekliyor" bildirimi gitti, "tamamlandı" gitmedi' ($b5.Count -eq 1 -and $t5.Count -eq 0) "$((@(Bildirimler) | ForEach-Object { [string]$_.baslik }) -join ' | ')"
    $k5 = Kart-Bul '9605'
    Dogrula 'onay kartı panel biçiminde: seçenek sonuçları, iç alanlar (onay_sonrasi) dışarı çıkmaz' ($k5 -and $k5.secenekler.onayla -match 'Tek EXE' -and $k5.secenekler.reddet -and -not $k5.Contains('onay_sonrasi'))
    $g6 = Test-Gorevi '9606-duz' 'tamamla'
    $sonuc = Is-Bitir $g6 'iş tamamlandı'; Gorev-Kaydet $g6
    Dogrula 'Is-Bitir (ONAY_ISTE boş): eski davranış, tamam, kart yok' ($sonuc -eq $false -and (Gorev-Oku '9606-duz').asama -eq 'tamam' -and (Kartlar-No '9606').Count -eq 0)
    # Gizli kat: onay / soru bildirimi telefona, masaüstüne ve bildirim kaydına gitmez (kart yalnız kendi panelinde)
    $script:DisCagri = 0
    function Toast-Goster { $script:DisCagri++ }
    function Ntfy-Gonder { $script:DisCagri++ }
    $eskiKat = $script:Kat; $eskiMasa = $Ayar.bildirim.masaustu; $eskiTel = $Ayar.bildirim.telefon
    $Ayar.bildirim.masaustu = $true
    $Ayar.bildirim.telefon = [pscustomobject]@{ kanal = 'ntfy'; ntfy_konu = 'deneme'; ntfy_sunucu = 'http://127.0.0.1:9' }
    $bildirimOnce = @(Bildirimler).Count
    try {
        $script:Kat = [pscustomobject]@{ id = 'korunan'; ad = 'Korunan Kat'; kisa_ad = 'Korunan'; gizli = $true }
        $gG = Test-Gorevi '9610-gizli' 'tamamla' @{ onay_iste = 'onay | Devam edilsin mi?'; onay_sonrasi_is = 'Devam et.' }
        $sG = Is-Bitir $gG 'commit edildi'; Gorev-Kaydet $gG
        Bekleyen-Bildir -Baslik 'Product Manager soru soruyor: Test 9610' -Metin 'deneme' -Anahtar 'soru-9610' -Onem 'yuksek'
        Dogrula 'gizli kat: iş onay_bekliyor ve kart açıldı, ama bildirim kaydı / masaüstü / telefon çağrısı yok' ($sG -eq $true -and (Gorev-Oku '9610-gizli').asama -eq 'onay_bekliyor' -and @(Bildirimler).Count -eq $bildirimOnce -and $script:DisCagri -eq 0) "kayıt $(@(Bildirimler).Count - $bildirimOnce), dış çağrı $($script:DisCagri)"
        $script:Kat = [pscustomobject]@{ id = 'acik'; ad = 'Açık Kat'; kisa_ad = 'Açık'; gizli = $false }
        Bekleyen-Bildir -Baslik 'Onayını bekliyor: Test 9611' -Metin 'deneme' -Anahtar 'kart-9611-k1'
        Dogrula 'gizli olmayan kat: aynı bildirim kayda, masaüstüne ve telefona gider' (@(Bildirimler).Count -eq ($bildirimOnce + 1) -and $script:DisCagri -eq 2) "kayıt $(@(Bildirimler).Count - $bildirimOnce), dış çağrı $($script:DisCagri)"
    } finally {
        $script:Kat = $eskiKat; $Ayar.bildirim.masaustu = $eskiMasa; $Ayar.bildirim.telefon = $eskiTel
        Remove-Item -Recurse -Force -LiteralPath (Gorev-Klasoru '9610-gizli') -ErrorAction SilentlyContinue
    }
    Dogrula 'ONAY_ISTE ayrıştırma: şablon satırı yok sayılır, tür / soru okunur' ((-not (Bekleyen-Onay-Istegi '<yalnızca gerekiyorsa: tasarim|guvenlik|onay | tek cümlelik soru>')) -and (-not (Bekleyen-Onay-Istegi 'yok')) -and (Bekleyen-Onay-Istegi 'Tasarımı onaylıyor musun?').tur -eq 'tasarim_onayi' -and (Bekleyen-Onay-Istegi 'Tasarımı onaylıyor musun?').soru -ceq 'Tasarımı onaylıyor musun?' -and (Bekleyen-Onay-Istegi 'güvenlik | Portu açayım mı?').tur -eq 'guvenlik_onayi' -and (Bekleyen-Onay-Istegi 'onay').soru -ceq 'Sıradaki aşamaya geçilsin mi?')
    # Aşama türleri için motorun açtığı kartlar
    $g7 = Test-Gorevi '9607-asama' 'onay_bekliyor'
    [void](Bekleyen-Kart-Kur $g7 'onay' 'Plana dönülsün mü?' 'Deneme.' ([ordered]@{ onayla = 'Plan yeniden yapılır.'; reddet = 'Ekip notunla düzeltir.'; sonra = 'Kart kalır.' }) @('onayla', 'reddet', 'sonra') ([pscustomobject]@{ tur = 'asama'; asama = 'plan'; metin = 'Kapsamı genişlet.' }) ([pscustomobject]@{ tur = 'asama'; asama = 'plan' }))
    Gorev-Kaydet $g7
    $g8 = Test-Gorevi '9608-ret' 'tamamla' @{ onay_iste = 'onay | Bu haliyle yayına hazır mı?'; onay_sonrasi_is = 'Yayınla.'; dal = 'ekip/9608-ret'; commit = 'def5678' }
    [void](Is-Bitir $g8 'commit edildi'); Gorev-Kaydet $g8
    $g9 = Test-Gorevi '9609-hata' 'onay_bekliyor'
    [void](Bekleyen-Kart-Kur $g9 'onay' 'Devam edilsin mi?' 'Deneme.' ([ordered]@{ onayla = 'Devam.'; sonra = 'Kart kalır.' }) @('onayla', 'sonra') ([pscustomobject]@{ tur = 'bilinmeyen' }) $null)
    Gorev-Kaydet $g9
    Kart-Metinlerini-Topla
    $hepsi = Bekleyen-Kartlar
    Dogrula 'liste: 9601, 9602, 9604, 9605, 9607, 9608, 9609 (7 kart)' ($hepsi.Count -eq 7) "$($hepsi.Count): $(@($hepsi | ForEach-Object { $_.gorev }) -join ',')"

    # ------------------------------------------------------------ Y
    Write-Host ''; Write-Host 'Y: yanıt yazma, çift yanıt, Sonra, girdi denetimi'
    $gm1 = Join-Path (Gorev-Klasoru '9601-soru') 'gorev.md'
    $r = Bekleyen-Yanitla $k1.kart_id 'yanit' 'Rapor PDF olsun; İstanbul ve Iğdır şubeleri dahil, ışık ölçümü de.' 'telefon'
    $md = [IO.File]::ReadAllText($gm1, $utf8)
    Dogrula 'yanıt kaydedildi: gorev.md sonunda tek blok, zaman · telefon · Yanıt' ($r.basarili -and (Say $md '### Yanıt (') -eq 1 -and $md -match '### Yanıt \(\d\d\.\d\d\.\d{4} \d\d:\d\d · telefon · Yanıt\)') (Kisalt $md 200)
    Dogrula 'I/İ ve ı/i: yanıt metni gorev.md''de birebir (İstanbul, Iğdır, ışık)' ((Var-mi $md 'İstanbul ve Iğdır şubeleri dahil, ışık ölçümü de.') -and -not (Var-mi $md 'Istanbul') -and -not (Var-mi $md 'işık'))
    $yj = Join-Path (Gorev-Klasoru '9601-soru') "kart-$($k1.kart_id).yanit.json"
    $yjo = [IO.File]::ReadAllText($yj, $utf8) | ConvertFrom-Json
    Dogrula 'kart yanıt dosyası: seçim, metin, kaynak, zaman' ($yjo.secim -eq 'yanit' -and $yjo.kaynak -eq 'telefon' -and [string]$yjo.metin -ceq 'Rapor PDF olsun; İstanbul ve Iğdır şubeleri dahil, ışık ölçümü de.' -and $yjo.zaman)
    $h = Hata-Metni { Bekleyen-Yanitla $k1.kart_id 'yanit' 'İkinci yanıt' 'panel' }
    $md2 = [IO.File]::ReadAllText($gm1, $utf8)
    Dogrula 'ikinci yanıt: 409 "Bu kart zaten yanıtlandı.", gorev.md''de hâlâ tek blok' ($h -ceq 'HTTP:409:Bu kart zaten yanıtlandı.' -and (Say $md2 '### Yanıt (') -eq 1 -and -not (Var-mi $md2 'İkinci yanıt')) $h
    Dogrula 'yanıtlanan kart listeden kalktı' ((Kartlar-No '9601').Count -eq 0)
    # Başka bir süreç yanıt dosyasını önce oluşturduysa (eşzamanlı istek) yine 409 ve gorev.md'ye yazılmaz
    $k2id = $k2.kart_id
    [IO.File]::WriteAllText((Join-Path (Gorev-Klasoru '9602-takili') "kart-$k2id.yanit.json"), '{"secim":"yanit","metin":"VPN açıldı.","kaynak":"panel","zaman":"2026-12-04T08:00:00"}', $utf8)
    $h = Hata-Metni { Bekleyen-Yanitla $k2id 'onayla' '' 'panel' }
    Dogrula 'eşzamanlı yanıt: dosya başka süreçte oluştuysa 409, gorev.md değişmez' ($h -like 'HTTP:409:*' -and (Say ([IO.File]::ReadAllText((Join-Path (Gorev-Klasoru '9602-takili') 'gorev.md'), $utf8)) '### Yanıt (') -eq 0) $h
    $r = Bekleyen-Yanitla $k4.kart_id 'sonra' '' 'panel'
    $k4b = Kart-Bul '9604'
    Dogrula 'Sonra: kart listede "ertelendi", iş aşaması değişmedi, gorev.md''ye yanıt yazılmadı' ($r.basarili -and $k4b -and $k4b.durum -eq 'ertelendi' -and (Gorev-Oku '9604-canli').asama -eq 'tamam' -and (Say ([IO.File]::ReadAllText((Join-Path (Gorev-Klasoru '9604-canli') 'gorev.md'), $utf8)) '### Yanıt (') -eq 0)
    # Kısıtlı hesap (uzak.json > kat_kisitlari): /api/canliya-al gibi canlıya alma kartını da onaylayamaz / reddedemez
    $gm4 = Join-Path (Gorev-Klasoru '9604-canli') 'gorev.md'
    $yj4 = Join-Path (Gorev-Klasoru '9604-canli') "kart-$($k4.kart_id).yanit.json"
    $h1 = Hata-Metni { Bekleyen-Yanitla $k4.kart_id 'onayla' '' 'telefon' -CanliyaYasak }
    $h2 = Hata-Metni { Bekleyen-Yanitla $k4.kart_id 'reddet' 'hayır' 'telefon' -CanliyaYasak }
    Dogrula 'kısıtlı hesap: canlıya alma kartına onay / ret 403, yanıt dosyası ve gorev.md bloğu yok, iş aynı' ($h1 -ceq 'HTTP:403:Bu hesabın bu işleme yetkisi yok.' -and $h2 -like 'HTTP:403:*' -and -not (Test-Path $yj4) -and (Say ([IO.File]::ReadAllText($gm4, $utf8)) '### Yanıt (') -eq 0 -and (Gorev-Oku '9604-canli').asama -eq 'tamam') "$h1 / $h2"
    $r = Bekleyen-Yanitla $k4.kart_id 'sonra' '' 'telefon' -CanliyaYasak
    Dogrula 'kısıtlı hesap: canlıya alma kartında "Sonra" serbest (zararsız)' ($r.basarili -and -not (Test-Path $yj4))
    $gcK = [pscustomobject]@{ id = '9690-x'; asama = 'onay_bekliyor'; kart = [pscustomobject]@{ onay_sonrasi = [pscustomobject]@{ tur = 'canliya_al' }; red_sonrasi = [pscustomobject]@{ tur = 'canliya_vazgec' } } }
    $gaK = [pscustomobject]@{ id = '9691-x'; asama = 'onay_bekliyor'; kart = [pscustomobject]@{ onay_sonrasi = [pscustomobject]@{ tur = 'asama'; asama = 'plan' }; red_sonrasi = $null } }
    Dogrula 'canlıya alma kartı tanıma: onay_bekliyor + canliya_al kartı evet, aşama kartı hayır' ((Bekleyen-Kart-Canliya-mi $gcK) -and -not (Bekleyen-Kart-Canliya-mi $gaK) -and -not (Bekleyen-Kart-Canliya-mi (Gorev-Oku '9605-onay')))
    $liste = Bekleyen-Kartlar
    Dogrula 'liste sırası: açık kartlar önce, ertelenen en sonda' ($liste.Count -ge 2 -and [string]$liste[$liste.Count - 1].gorev -eq '9604' -and [string]$liste[0].durum -eq 'acik')
    Dogrula 'girdi: geçersiz kart kimliği (..\, uzun) 400' ((Hata-Metni { Bekleyen-Yanitla '..\..\x' 'onayla' }) -like 'HTTP:400:*' -and (Hata-Metni { Bekleyen-Yanitla ('9601-k' + ('1' * 40)) 'onayla' }) -like 'HTTP:400:*')
    Dogrula 'girdi: bilinmeyen seçim 400, boş yanıt 400, kartta olmayan seçenek 400' ((Hata-Metni { Bekleyen-Yanitla $k5.kart_id 'sil' }) -like 'HTTP:400:*' -and (Hata-Metni { Bekleyen-Yanitla $k5.kart_id 'yanit' '' }) -like 'HTTP:400:*' -and (Hata-Metni { Bekleyen-Yanitla $k5.kart_id 'yanit' 'x' }) -like 'HTTP:400:*')
    Dogrula 'girdi: olmayan kart 404, 8000 karakteri aşan metin 400' ((Hata-Metni { Bekleyen-Yanitla '9699-k1' 'onayla' }) -like 'HTTP:404:*' -and (Hata-Metni { Bekleyen-Yanitla $k5.kart_id 'reddet' ('a' * 8001) }) -like 'HTTP:400:*')

    # ------------------------------------------------------------ D
    Write-Host ''; Write-Host 'D: döngü kart yanıtlarını uygular'
    [void](Bekleyen-Yanitla $k4.kart_id 'onayla' '' 'panel')
    # kısıtlı hesap canlıya alma dışındaki onay kartlarını yanıtlayabilir (d5 denetimi bunu doğrular)
    [void](Bekleyen-Yanitla $k5.kart_id 'onayla' 'Renkler kurumsal olsun.' 'panel' -CanliyaYasak)
    [void](Bekleyen-Yanitla (Kart-Bul '9607').kart_id 'onayla' '' 'panel')
    [void](Bekleyen-Yanitla (Kart-Bul '9608').kart_id 'reddet' 'Başlıkları büyüt.' 'panel')
    [void](Bekleyen-Yanitla (Kart-Bul '9609').kart_id 'onayla' '' 'panel')
    Dogrula 'yanıtlanan kartlar listeden kalktı (yalnız döngüyü bekleyen yanıtlar)' ((Bekleyen-Kartlar).Count -eq 0) "$((Bekleyen-Kartlar).Count)"
    Bekleyenleri-Kontrol
    $d1 = Gorev-Oku '9601-soru'
    Dogrula 'soru yanıtı: iş kaldığı aşamadan (analiz) sürer, yanıt işlendi olarak işaretli' ($d1.asama -eq 'analiz' -and @($d1.kart_yanitlari) -contains $k1.kart_id -and (Olaylar $d1) -contains 'kullanıcı karttan yanıtladı') "$($d1.asama)"
    Dogrula 'eski gorev.md yolu aynı yanıtı ikinci kez işlemedi' (-not ((Olaylar $d1) -contains 'kullanıcı gorev.md dosyasını güncelledi'))
    $d2 = Gorev-Oku '9602-takili'
    Dogrula 'takılma yanıtı: iş takıldığı aşamadan (gelistirme) sürer, not ekibe iletildi' ($d2.asama -eq 'gelistirme' -and [string]$d2.cozum_durumu -eq '' -and (Metin-Oku (Join-Path (Gorev-Klasoru '9602-takili') 'tur1\geri-bildirim.md')) -match 'VPN açıldı') "$($d2.asama)"
    $d4 = Gorev-Oku '9604-canli'
    Dogrula 'eski canlıya alma kartı onaylandı: aşama canliya_al, onay işareti, erteleme dosyası silindi' ($d4.asama -eq 'canliya_al' -and $d4.canliya_al_onaylandi -and -not (Test-Path (Join-Path (Gorev-Klasoru '9604-canli') "kart-$($k4.kart_id).ertele.json"))) "$($d4.asama)"
    $d5 = Gorev-Oku '9605-onay'
    $yeni5 = $null; if ($d5.devam_gorevi) { $yeni5 = Gorev-Oku ([string]$d5.devam_gorevi) }
    $yeniMd = ''; if ($yeni5) { $yeniMd = Metin-Oku (Join-Path (Gorev-Klasoru $yeni5.id) 'gorev.md') }
    Dogrula 'onay (bitmiş iş): devam işi açıldı (Sırada), asıl iş tamam, kart kapandı' ($d5.asama -eq 'tamam' -and $yeni5 -and $yeni5.asama -eq 'yeni' -and $yeni5.tip -eq 'genel' -and -not $d5.kart -and (Olaylar $d5) -match 'devam işi') "$($d5.asama) / $($d5.devam_gorevi)"
    Dogrula 'devam işinin metninde sıradaki iş, önceki dal ve commit, kullanıcının notu var' ((Var-mi $yeniMd 'Tek EXE geliştirmesini yap.') -and (Var-mi $yeniMd 'ekip/9605-onay') -and (Var-mi $yeniMd 'abc1234') -and (Var-mi $yeniMd 'Renkler kurumsal olsun.'))
    $d7 = Gorev-Oku '9607-asama'
    Dogrula 'onay (süren iş): sıradaki aşama (plan) kendiliğinden başladı, onay notu ekibe iletildi' ($d7.asama -eq 'plan' -and (Metin-Oku (Join-Path (Gorev-Klasoru '9607-asama') 'yardim-sonuclari.md')) -match 'Kapsamı genişlet') "$($d7.asama)"
    $d8 = Gorev-Oku '9608-ret'
    $duz = $null; if ($d8.devam_gorevi) { $duz = Gorev-Oku ([string]$d8.devam_gorevi) }
    Dogrula 'ret: düzeltme işi kullanıcının notuyla açıldı' ($d8.asama -eq 'tamam' -and $duz -and $duz.baslik -like 'Düzeltme:*' -and (Metin-Oku (Join-Path (Gorev-Klasoru $duz.id) 'gorev.md')) -match 'Başlıkları büyüt') "$($d8.asama)"
    $d9 = Gorev-Oku '9609-hata'
    Dogrula 'devam edemezse: takıldı, "Devam edemedi: ...", tamam yazılmadı' ($d9.asama -eq 'takildi' -and [string]$d9.son_hata -like 'Devam edemedi:*') "$($d9.asama) $($d9.son_hata)"
    $once = (Gorev-Oku '9601-soru'); $gecmisOnce = @($once.gecmis).Count
    Bekleyenleri-Kontrol
    $sonra = Gorev-Oku '9601-soru'
    Dogrula 'ikinci döngü: aynı yanıt yeniden uygulanmadı' ($sonra.asama -eq 'analiz' -and @($sonra.gecmis).Count -eq $gecmisOnce -and @($sonra.kart_yanitlari).Count -eq 1)
    # Eski yol: gorev.md'yi elle düzenleyerek yanıt vermek hâlâ çalışır
    [void](Test-Gorevi '9651-elle' 'bekliyor_kullanici' @{ soru_zamani = (Get-Date).AddMinutes(-5).ToString('o') })
    Start-Sleep -Milliseconds 50
    [IO.File]::AppendAllText((Join-Path (Gorev-Klasoru '9651-elle') 'gorev.md'), "`nElle yazılan yanıt.`n", $utf8)
    Bekleyenleri-Kontrol
    $d11 = Gorev-Oku '9651-elle'
    Dogrula 'gorev.md''yi elle düzenleme yolu çalışıyor (plan)' ($d11.asama -eq 'plan' -and (Olaylar $d11) -contains 'kullanıcı gorev.md dosyasını güncelledi') "$($d11.asama)"

    # ------------------------------------------------------------ G
    Write-Host ''; Write-Host 'G: geçiş (9127 + 9133 tek kart)'
    [void](Test-Gorevi '9127-ornek-proje-tasarim' 'tamam' @{ proje = 'ornek-proje'; dal = 'ekip/9127-ornek-proje-tasarim'; commit = 'abc1234'; ozet = 'Tasarım hazır; EXE geliştirmesine geçmek için açık tasarım onayın bekleniyor.' })
    [void](Test-Gorevi '9133-rapor-ekrani' 'tamam' @{ proje = 'ornek-proje'; ozet = 'Rapor Ekranı eklendi; tasarım revizyonu onayınızı bekliyor.' })
    [void](Test-Gorevi '9120-rapor' 'tamam' @{ ozet = 'Rapor hazır; yayın için onayın bekleniyor.' })
    [void](Test-Gorevi '9126-kurulum' 'tamam' @{ ozet = 'Kurulum bitti, yapılacak bir şey kalmadı.' })
    [void](Test-Gorevi '9121-olumsuz' 'tamam' @{ ozet = 'Küçük düzeltme onay beklemeden uygulandı.' })
    Bekleyen-Gecisi
    Dogrula '"onay beklemeden" yazan iş geçişe alınmadı' ((Gorev-Oku '9121-olumsuz').asama -eq 'tamam' -and (Kartlar-No '9121').Count -eq 0)
    $a33 = Gorev-Oku '9133-rapor-ekrani'; $a27 = Gorev-Oku '9127-ornek-proje-tasarim'
    $tk = @((Bekleyen-Kartlar) | Where-Object { @('9127', '9133') -contains [string]$_.gorev })
    Dogrula '9127 / 9133: tek "Tasarım onayı" kartı, 9133 üzerinde, en güncel tasarımı (9133) açıyor' ($tk.Count -eq 1 -and $tk[0].gorev -eq '9133' -and $tk[0].tur -eq 'tasarim_onayi' -and $tk[0].ac.gorev -eq '9133') "$($tk.Count)"
    Dogrula '9127 ve 9133 onay_bekliyor; 9127 karta bağlı (onay_karti_gorev 9133)' ($a33.asama -eq 'onay_bekliyor' -and $a27.asama -eq 'onay_bekliyor' -and $a27.onay_karti_gorev -eq '9133' -and -not $a27.kart)
    $k120 = Kartlar-No '9120'
    Dogrula 'özetinde onay bekleyen başka iş (9120) kendi kartını aldı; onay beklemeyen 9126 dokunulmadı' ($k120.Count -eq 1 -and (Gorev-Oku '9120-rapor').asama -eq 'onay_bekliyor' -and (Gorev-Oku '9126-kurulum').asama -eq 'tamam') "$($k120.Count) kart, 9120 $((Gorev-Oku '9120-rapor').asama), 9126 $((Gorev-Oku '9126-kurulum').asama)"
    Dogrula 'geçiş işareti yazıldı' (Test-Path (Join-Path $YolDurum 'bekleyen-gecisi.json'))
    Kart-Metinlerini-Topla
    $sira = [int]$a33.kart_sira
    Bekleyen-Gecisi
    Dogrula 'geçiş ikinci kez çalışınca hiçbir şey değişmez' ([int](Gorev-Oku '9133-rapor-ekrani').kart_sira -eq $sira -and @((Bekleyen-Kartlar) | Where-Object { @('9127', '9133') -contains [string]$_.gorev }).Count -eq 1)
    [void](Bekleyen-Yanitla $tk[0].kart_id 'onayla' '' 'panel')
    Bekleyenleri-Kontrol
    $a33 = Gorev-Oku '9133-rapor-ekrani'; $a27 = Gorev-Oku '9127-ornek-proje-tasarim'
    $ds = $null; if ($a33.devam_gorevi) { $ds = Gorev-Oku ([string]$a33.devam_gorevi) }
    $dsMd = ''; if ($ds) { $dsMd = Metin-Oku (Join-Path (Gorev-Klasoru $ds.id) 'gorev.md') }
    Dogrula 'onaylanınca: 9133 ve 9127 tamam, "Örnek Uygulama Aşama 2: tek EXE" işi ornek-proje ipucuyla açıldı' ($a33.asama -eq 'tamam' -and $a27.asama -eq 'tamam' -and $ds -and $ds.baslik -ceq 'Örnek Uygulama Aşama 2: tek EXE' -and $ds.ipucu -eq 'ornek-proje' -and $a27.devam_gorevi -eq $ds.id) "$($a33.asama)/$($a27.asama)"
    Dogrula 'devam işinin metninde 9127 dalı / commit''i ve 9133 kaydı var' ((Var-mi $dsMd 'abc1234') -and (Var-mi $dsMd 'ekip/9127-ornek-proje-tasarim') -and (Var-mi $dsMd '#9133'))

    # ------------------------------------------------------------ S
    Write-Host ''; Write-Host 'S: sade dil'
    $yeniBildirim = @(Bildirimler | Where-Object { [string]$_.baslik -like 'Onayını bekliyor*' } | ForEach-Object { [string]$_.metin })
    $kirli = @(@($script:KartMetinleri) + $yeniBildirim | Where-Object { -not (Kullanici-Metni-Temiz $_) })
    Dogrula "kart ve yeni bildirim metinlerinde iç terim yok ($($script:KartMetinleri.Count + $yeniBildirim.Count) metin)" ($kirli.Count -eq 0 -and $script:KartMetinleri.Count -ge 10) ($kirli -join ' | ')
    Dogrula 'yasak terim denetimi: "tur" / "DoD" / "KARAR:" yakalanır, "turuncu" / "Tür" yakalanmaz' ((-not (Kullanici-Metni-Temiz '3 tur sürdü')) -and (-not (Kullanici-Metni-Temiz 'Tur bitti')) -and (-not (Kullanici-Metni-Temiz 'DoD karşılandı')) -and (-not (Kullanici-Metni-Temiz 'KARAR: ONAY')) -and (Kullanici-Metni-Temiz 'turuncu kart') -and (Kullanici-Metni-Temiz 'Tür: yazılım'))
    $tr = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    Dogrula 'I/İ ve ı/i: aşama adları ve kart metni Türkçe harfleriyle birebir' (((Asama-Adi 'onay_bekliyor') -cne 'Onayini bekliyor') -and ('Onayını'.ToUpper($tr) -ceq 'ONAYINI') -and ('İ'.ToLower($tr) -ceq 'i') -and -not [string]::Equals('ı', 'i', [StringComparison]::Ordinal))

    # ------------------------------------------------------------ B2 düzeltmeleri (#0142)
    Write-Host ''; Write-Host 'B2-18: Kapat: artık gerekmiyor'
    $gk18 = Test-Gorevi '9620-kapat' 'tamamla' @{ onay_iste = 'onay | Sıradaki aşamaya geçilsin mi?'; onay_sonrasi_is = 'Devam et.'; dal = 'ekip/9620-kapat'; commit = 'aaa1111' }
    [void](Is-Bitir $gk18 'commit edildi'); Gorev-Kaydet $gk18
    $kk18 = Kart-Bul '9620'
    Dogrula 'onay kartında "Kapat" seçeneği ve açıklaması var' ($kk18 -and @($kk18.dugmeler) -contains 'kapat' -and [string]$kk18.secenekler.kapat -match 'yeni iş açılmaz') ((@($kk18.dugmeler)) -join ',')
    $isSayisi = @(Gorevleri-Listele).Count
    $r18 = Bekleyen-Yanitla $kk18.kart_id 'kapat' 'Program bu aşamayı çoktan geçti.' 'panel'
    $md18 = [IO.File]::ReadAllText((Join-Path (Gorev-Klasoru '9620-kapat') 'gorev.md'), $utf8)
    Kart-Yanitlarini-Isle
    $d18 = Gorev-Oku '9620-kapat'
    Dogrula 'Kapat (panel): yeni iş / düzeltme işi açılmadı, iş tamam ve kapatıldı, neden kayıtta, kart kalktı' ($r18.basarili -and $d18.asama -eq 'tamam' -and $d18.kapatildi -and [string]$d18.kapatildi.neden -match 'çoktan geçti' -and -not [string]$d18.devam_gorevi -and @(Gorevleri-Listele).Count -eq $isSayisi -and -not $d18.kart -and (Kartlar-No '9620').Count -eq 0 -and (Olaylar $d18) -contains 'kullanıcı kapattı: artık gerekmiyor') "$($d18.asama), $(@(Gorevleri-Listele).Count - $isSayisi) yeni iş"
    Dogrula 'Kapat: gorev.md''de "Kapattı" bloğu; etiket "Kapatıldı"' ($md18 -match '· panel · Kapattı\)' -and (Asama-Etiketi $d18) -ceq 'Kapatıldı')
    $gt18 = Test-Gorevi '9621-takili' 'takildi' @{ cozum_durumu = 'kullanici'; takildi_zamani = (Simdi); takildi_asama = 'gelistirme'; cozum_kullaniciya = 'Elle bir adım gerekiyor.' }
    $kt18 = Kart-Bul '9621'
    $isSayisi = @(Gorevleri-Listele).Count   # 9621 yeni açıldı; kapatma sonrası sayı bununla aynı kalmalı
    [void](Bekleyen-Yanitla $kt18.kart_id 'kapat' '' 'telefon')
    Kart-Yanitlarini-Isle
    $dt18 = Gorev-Oku '9621-takili'
    Dogrula 'Kapat (telefon, soru kartı, notsuz): iş tamam, neden "Artık gerekmiyor.", kaynak telefon, teslim kartından muaf' ($dt18.asama -eq 'tamam' -and [string]$dt18.kapatildi.neden -ceq 'Artık gerekmiyor.' -and $dt18.kapatildi.kaynak -eq 'telefon' -and @(Gorevleri-Listele).Count -eq $isSayisi) "$($dt18.asama)"
    [void](Test-Gorevi '9622-canli' 'tamam' @{ canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } })
    $kc18 = Kart-Bul '9622'
    $h18 = Hata-Metni { Bekleyen-Yanitla $kc18.kart_id 'kapat' '' 'telefon' -CanliyaYasak }
    Dogrula 'kısıtlı hesap canlıya alma kartını kapatamaz (403), yanıt dosyası yok' ($h18 -like 'HTTP:403:*' -and -not (Test-Path (Join-Path (Gorev-Klasoru '9622-canli') "kart-$($kc18.kart_id).yanit.json"))) $h18
    [void](Bekleyen-Yanitla $kc18.kart_id 'kapat' 'Bu değişiklik artık gerekmiyor.' 'panel')
    Kart-Yanitlarini-Isle
    $dc18 = Gorev-Oku '9622-canli'
    Dogrula 'eski canlıya alma kartı kapatılınca kart kalkar, canlıya alınmaz' ($dc18.asama -eq 'tamam' -and $dc18.kapatildi -and [string]$dc18.canliya_alim.durum -eq 'kapatildi' -and (Kartlar-No '9622').Count -eq 0) "$($dc18.asama) / $($dc18.canliya_alim.durum)"

    Write-Host ''; Write-Host 'B2-19: iptal edilmiş / yerine iş açılmış / programda geçilmiş işler karta dönmez'
    foreach ($n in '9040', '9045', '9061', '9063') {
        # Bugünkü hali: onay kartı açıkken /api/iptal ile iptal edildi (kart alanı ve onay_gecisi kayıtta duruyor)
        $kartE = [pscustomobject]@{ kart_id = "$n-k1"; tur = 'onay'; ne = 'Sıradaki aşamaya geçilsin mi?'; neden = 'Ekip işi bitirdi.'; secenekler = [pscustomobject]@{ onayla = 'a'; reddet = 'b'; sonra = 'c' }
            dugmeler = @('onayla', 'reddet', 'sonra'); ac = [pscustomobject]@{ gorev = $n; dosya = '' }; zaman = (Simdi)
            onay_sonrasi = [pscustomobject]@{ tur = 'yeni_gorev'; baslik = "Devam: Örnek program $n"; metin = 'x'; proje = ''; bagli = @() }; red_sonrasi = $null }
        [void](Test-Gorevi "$n-ornek-program" 'iptal' @{ baslik = "Örnek program $n"; ozet = 'Aşama hazır; sıradaki aşama için onayın bekleniyor.'; onay_gecisi = $true; kart = $kartE
            gecmis = @([pscustomobject]@{ zaman = (Simdi); asama = 'onay_bekliyor'; tur = 1; olay = 'kullanıcı iptal etti'; ayrinti = '' }) })
    }
    [void](Test-Gorevi '9630-iptal-gecmisi' 'tamam' @{ ozet = 'Rapor hazır; onayın bekleniyor.'; gecmis = @([pscustomobject]@{ zaman = (Simdi); asama = 'yeni'; tur = 1; olay = 'kullanıcı iptal etti'; ayrinti = '' }) })
    [void](Test-Gorevi '9631-yerine-kayit' 'tamam' @{ ozet = 'Tasarım hazır; onayın bekleniyor.' })
    [void](Test-Gorevi '9632-yeni-is' 'gelistirme' @{ onceki_gorev = '9631' })
    [void](Test-Gorevi '9633-yerine-md' 'tamam' @{ ozet = 'Kurulum hazır; onayın bekleniyor.' })
    [void](Test-Gorevi '9634-yeni-is-md' 'plan')
    Metin-Yaz (Join-Path (Gorev-Klasoru '9634-yeni-is-md') 'gorev.md') "# Devam`n`n- Önceki iş: #9633`n`n## Açıklama`n`nDevam işi.`n"
    [void](Test-Gorevi '9635-program' 'tamam' @{ ozet = 'A8 hazır; onayın bekleniyor.'; program_gecildi = (Simdi) })
    [void](Test-Gorevi '9636-canli-program' 'tamam' @{ program_gecildi = (Simdi); canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } })
    [void](Test-Gorevi '9637-aday' 'tamam' @{ ozet = 'Yayın paketi hazır; onayın bekleniyor.' })
    $gecisiDosyasi = Join-Path $YolDurum 'bekleyen-gecisi.json'
    for ($tekrar = 1; $tekrar -le 2; $tekrar++) {
        # Her yeniden başlatmada: geçiş işareti silinip geçiş yeniden çalışır
        Remove-Item -LiteralPath $gecisiDosyasi -Force -ErrorAction SilentlyContinue
        Bekleyen-Gecisi
        $donen = @('9040', '9045', '9061', '9063', '9630', '9631', '9633', '9635', '9636') | Where-Object { (Kartlar-No $_).Count -gt 0 }
        $iptaller = @('9040', '9045', '9061', '9063') | Where-Object { [string](Bekleyen-Gorev-Oku $_).asama -ne 'iptal' }
        Dogrula "geçiş #$($tekrar): 9040 / 9045 / 9061 / 9063 (iptal), geçmişte iptal, yerine iş açılmış (kayıt ve gorev.md), programda geçilmiş işler karta dönmedi" (@($donen).Count -eq 0 -and @($iptaller).Count -eq 0 -and (Gorev-Oku '9631-yerine-kayit').asama -eq 'tamam' -and (Gorev-Oku '9633-yerine-md').asama -eq 'tamam' -and (Gorev-Oku '9635-program').asama -eq 'tamam') (@($donen) -join ',')
        Dogrula "geçiş #$($tekrar): kontrol için onay bekleyen gerçek aday (9637) yine kartını aldı (tek kart)" ((Kartlar-No '9637').Count -eq 1 -and (Gorev-Oku '9637-aday').asama -eq 'onay_bekliyor')
    }
    Dogrula 'programda geçilmiş eski canlıya alma kaydı (9636) türetilmiş kart üretmez' ((Kartlar-No '9636').Count -eq 0)

    Write-Host ''; Write-Host 'B2-20: çift iş (9133 -> 9137 / 9141 eşdeğeri)'
    $c20 = Test-Gorevi '9640-tasarim' 'tamamla' @{ onay_iste = 'tasarim | Tasarımı onaylıyor musun?'; onay_sonrasi_is = 'Tek EXE geliştirmesini yap.'; proje = 'ornek-proje' }
    [void](Is-Bitir $c20 'commit edildi'); Gorev-Kaydet $c20
    [void](Test-Gorevi '9641-yuruyen' 'gelistirme' @{ baslik = 'Örnek Uygulama Aşama 2: tek EXE' })
    Metin-Yaz (Join-Path (Gorev-Klasoru '9641-yuruyen') 'gorev.md') "# Örnek Uygulama Aşama 2: tek EXE`n`n- Önceki iş: #9640`n`n## Açıklama`n`nTek EXE.`n"
    $isSayisi = @(Gorevleri-Listele).Count
    [void](Bekleyen-Yanitla (Kart-Bul '9640').kart_id 'onayla' 'Renkler kurumsal olsun.' 'panel')
    Kart-Yanitlarini-Isle
    $d20 = Gorev-Oku '9640-tasarim'
    $md20 = Metin-Oku (Join-Path (Gorev-Klasoru '9641-yuruyen') 'gorev.md')
    Dogrula 'onay yürüyen işe bağlandı: yeni iş açılmadı, devam_gorevi = 9641, kayıtta "var olan #9641"' ($d20.asama -eq 'tamam' -and [string]$d20.devam_gorevi -eq '9641-yuruyen' -and @(Gorevleri-Listele).Count -eq $isSayisi -and @((Olaylar $d20) | Where-Object { $_ -match 'var olan #9641' }).Count -eq 1) "$($d20.devam_gorevi), $(@(Gorevleri-Listele).Count - $isSayisi) yeni iş"
    Dogrula 'yürüyen işin gorev.md''sine kullanıcının onayı ve notu eklendi' ((Var-mi $md20 '· panel · Onayladı)') -and (Var-mi $md20 'yeni iş açılmadı') -and (Var-mi $md20 'Renkler kurumsal olsun.'))
    # Başlık eşleşmesi: "Önceki iş" bağlantısı olmayan ama aynı adı taşıyan açık iş
    $c20b = Test-Gorevi '9642-tasarim-b' 'tamamla' @{ onay_iste = 'onay | Devam edilsin mi?'; onay_sonrasi_is = 'Sürdür.' }
    [void](Is-Bitir $c20b 'commit edildi'); Gorev-Kaydet $c20b
    [void](Test-Gorevi '9643-ayni-ad' 'yeni' @{ baslik = 'Devam: Test 9642-tasarim-b' })
    $isSayisi = @(Gorevleri-Listele).Count
    [void](Bekleyen-Yanitla (Kart-Bul '9642').kart_id 'onayla' '' 'panel')
    Kart-Yanitlarini-Isle
    Dogrula 'aynı başlıklı açık iş varsa yenisi açılmaz' ([string](Gorev-Oku '9642-tasarim-b').devam_gorevi -eq '9643-ayni-ad' -and @(Gorevleri-Listele).Count -eq $isSayisi)

    Write-Host ''; Write-Host 'B2-21: İşleniyor'
    [void](Test-Gorevi '9650-isleniyor' 'bekliyor_kullanici' @{ soru_zamani = (Simdi); soru_donus_asama = 'plan' })
    $k21 = Kart-Bul '9650'
    [void](Bekleyen-Yanitla $k21.kart_id 'yanit' 'Devam edin.' 'telefon')
    $g21 = Gorev-Oku '9650-isleniyor'
    $ki21 = @((Bekleyen-Kartlar -IsleniyorDahil) | Where-Object { [string]$_.gorev -eq '9650' })
    # Bekleyen-Kartlar listeyi tek nesne olarak döndürür (return , $l); boru hattında açılsın diye parantez + ForEach
    $son21 = @((Bekleyen-Kartlar -IsleniyorDahil) | ForEach-Object { $_ })
    Dogrula 'yanıttan sonra kart "isleniyor": düğmesiz, listenin sonunda, sayaçlarda yok; iş "İşleniyor" (Onayını / Yanıtını bekliyor değil)' ($ki21.Count -eq 1 -and $ki21[0].durum -eq 'isleniyor' -and @($ki21[0].dugmeler).Count -eq 0 -and [string]$son21[$son21.Count - 1].durum -eq 'isleniyor' -and (Kartlar-No '9650').Count -eq 0 -and (Bekleyen-Isleniyor-mi $g21 (Gorev-Klasoru '9650-isleniyor')) -and (Teslim-Durum-Etiketi $g21 (Asama-Adi $g21.asama) $true) -ceq 'İşleniyor') "$(@($ki21).Count) kart"
    $h21 = Hata-Metni { Bekleyen-Yanitla $k21.kart_id 'yanit' 'İkinci.' 'panel' }
    Dogrula 'işlenen karta ikinci yanıt 409' ($h21 -like 'HTTP:409:*')
    Kart-Yanitlarini-Isle
    $g21 = Gorev-Oku '9650-isleniyor'
    Dogrula 'döngü işi alınca normale döner: kart yok, İşleniyor değil, iş plan aşamasında' ($g21.asama -eq 'plan' -and @((Bekleyen-Kartlar -IsleniyorDahil) | Where-Object { [string]$_.gorev -eq '9650' }).Count -eq 0 -and -not (Bekleyen-Isleniyor-mi $g21 (Gorev-Klasoru '9650-isleniyor'))) "$($g21.asama)"

    Write-Host ''; Write-Host 'B2-22: adım adım onay (iki ayrı izin)'
    $a22 = Test-Gorevi '9660-sql-cms' 'tamamla' @{ onay_iste = 'guvenlik | İki erişim açılsın mı? | Salt okunur SQL girişi açılsın ; CMS kullanıcısı oluşturulsun'; onay_sonrasi_is = 'Onaylanan erişimleri hazırla.' }
    [void](Is-Bitir $a22 'iş tamamlandı'); Gorev-Kaydet $a22
    $k22 = Kart-Bul '9660'
    Dogrula 'kartta iki numaralı adım' ($k22 -and @($k22.adimlar).Count -eq 2 -and [int]$k22.adimlar[0].no -eq 1 -and [string]$k22.adimlar[0].metin -ceq 'Salt okunur SQL girişi açılsın' -and [int]$k22.adimlar[1].no -eq 2 -and [string]$k22.adimlar[1].metin -ceq 'CMS kullanıcısı oluşturulsun' -and $k22.tur -eq 'guvenlik_onayi') "$(@($k22.adimlar).Count) adım"
    $yj22 = Join-Path (Gorev-Klasoru '9660-sql-cms') "kart-$($k22.kart_id).yanit.json"
    $h22 = @((Hata-Metni { Bekleyen-Yanitla $k22.kart_id 'onayla' '' 'panel' }), (Hata-Metni { Bekleyen-Yanitla $k22.kart_id 'onayla' '' 'panel' -Adimlar @() }),
        (Hata-Metni { Bekleyen-Yanitla $k22.kart_id 'onayla' '' 'panel' -Adimlar @(3) }), (Hata-Metni { Bekleyen-Yanitla $k22.kart_id 'onayla' '' 'panel' -Adimlar @(1, 1) }),
        (Hata-Metni { Bekleyen-Yanitla $k22.kart_id 'onayla' '' 'panel' -Adimlar @('x') }))
    Dogrula 'adım listesi yok / boş / aralık dışı / tekrarlı / sayı değil: 400, yanıt dosyası yazılmadı' (@($h22 | Where-Object { $_ -notlike 'HTTP:400:*' }).Count -eq 0 -and -not (Test-Path $yj22)) ($h22 -join ' | ')
    [void](Bekleyen-Yanitla $k22.kart_id 'onayla' 'Yalnız SQL.' 'panel' -Adimlar @(1))
    $y22 = [IO.File]::ReadAllText($yj22, $utf8) | ConvertFrom-Json
    $md22 = Metin-Oku (Join-Path (Gorev-Klasoru '9660-sql-cms') 'gorev.md')
    Dogrula 'yanıt kaydında onaylanan adımlar [1]; gorev.md''de adım adım (onaylanan / onaylanmayan)' ((@($y22.adimlar) -join ',') -eq '1' -and (Var-mi $md22 "Onaylanan adımlar:`n- 1. Salt okunur SQL girişi açılsın") -and (Var-mi $md22 "Onaylanmayan adımlar:`n- 2. CMS kullanıcısı oluşturulsun")) (@($y22.adimlar) -join ',')
    Kart-Yanitlarini-Isle
    $d22 = Gorev-Oku '9660-sql-cms'
    $dv22 = $null; if ($d22.devam_gorevi) { $dv22 = Gorev-Oku ([string]$d22.devam_gorevi) }
    $dvmd22 = ''; if ($dv22) { $dvmd22 = Metin-Oku (Join-Path (Gorev-Klasoru $dv22.id) 'gorev.md') }
    Dogrula 'kayıtta her adım ayrı satır: "adım 1 onaylandı", "adım 2 onaylanmadı"' ((Olaylar $d22) -contains 'adım 1 onaylandı' -and (Olaylar $d22) -contains 'adım 2 onaylanmadı')
    Dogrula 'sıradaki işe yalnız onaylanan adım "yap", onaylanmayan "yapma" diye gitti' ((Var-mi $dvmd22 "yalnız bunları yap):`n1. Salt okunur SQL girişi açılsın") -and (Var-mi $dvmd22 "bunları yapma):`n2. CMS kullanıcısı oluşturulsun")) (Kisalt $dvmd22 200)

    Write-Host ''; Write-Host 'B2-23: kartı olmayan onay_bekliyor işi'
    [void](Test-Gorevi '9670-kartsiz' 'onay_bekliyor' @{ ozet = 'Rapor hazır.'; gecmis = @([pscustomobject]@{ zaman = (Get-Date).AddMinutes(-3).ToString('o'); asama = 'kabul'; tur = 1; olay = 'Engineering Manager kabul etti'; ayrinti = '' }) })
    [void](Test-Gorevi '9671-karta-bagli' 'onay_bekliyor' @{ onay_karti_gorev = '9670' })
    $k23 = Kart-Bul '9670'
    Dogrula 'kartsız onay_bekliyor iş Bekleyenler''de soru kartı (Yanıt / Kapat / Sonra); başka karta bağlı iş kart almaz' ($k23 -and $k23.tur -eq 'soru' -and (@($k23.dugmeler) -join ',') -eq 'yanit,kapat,sonra' -and $k23.kart_id -match '^9670-k\d+$' -and (Kartlar-No '9671').Count -eq 0) "$($k23.kart_id)"
    [void](Bekleyen-Yanitla $k23.kart_id 'yanit' 'Raporu PDF olarak da üret.' 'panel')
    Kart-Yanitlarini-Isle
    $d23 = Gorev-Oku '9670-kartsiz'
    Dogrula 'yanıt verilince iş plana döner, not ekibe iletilir' ($d23.asama -eq 'plan' -and (Metin-Oku (Join-Path (Gorev-Klasoru '9670-kartsiz') 'yardim-sonuclari.md')) -match 'PDF olarak') "$($d23.asama)"

    # ================================================================ panel
    Write-Host ''; Write-Host 'P: panel uçları'
    Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum2
    Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum2
    foreach ($j in 'ayarlar.json', 'kadro.json') { Copy-Item -LiteralPath (Join-Path $Kaynak $j) -Destination $kum2 }
    $ay = [IO.File]::ReadAllText((Join-Path $kum2 'ayarlar.json'), $utf8) | ConvertFrom-Json
    if ($ay.bildirim) { $ay.bildirim.masaustu = $false; if ($ay.bildirim.telefon) { $ay.bildirim.telefon.kanal = 'yok' } }
    if ($ay.PSObject.Properties['ajan_manifesti']) { $ay.PSObject.Properties.Remove('ajan_manifesti') }
    [IO.File]::WriteAllText((Join-Path $kum2 'ayarlar.json'), ($ay | ConvertTo-Json -Depth 12), $utf8)
    New-Item -ItemType Directory -Force (Join-Path $kum2 'ofis') | Out-Null
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Kaynak 'ofis') -File | Where-Object { $_.Extension -in '.ps1', '.html', '.png', '.ico' })) {
        $hedef = Join-Path (Join-Path $kum2 'ofis') $f.Name
        if ($f.Name -eq 'ofis.ps1') {
            $t = [IO.File]::ReadAllText($f.FullName, $utf8).Replace("'Local\AIEkipOfis'", "'Local\AIEkipOfisBekleyenlerTesti'")
            [IO.File]::WriteAllText($hedef, $t, $bom)
        } else { Copy-Item -LiteralPath $f.FullName -Destination $hedef }
    }
    $gizliAd = 'Saklı Deneme Katı'; $gizliId = 'saklikat'
    $katlar = [ordered]@{ surum = 1; sirket = 'Test Şirketi'; katlar = @(
            [ordered]@{ id = 'ana'; ad = 'Ana'; kat_no = 1; tur = 'ekip'; kok = '' },
            [ordered]@{ id = $gizliId; ad = $gizliAd; kisa_ad = 'Saklı'; kat_no = 9; tur = 'ekip'; kok = "katlar\$gizliId"; gizli = $true }) }
    [IO.File]::WriteAllText((Join-Path $kum2 'katlar.json'), ($katlar | ConvertTo-Json -Depth 6), $utf8)
    [IO.File]::WriteAllText((Join-Path $kum2 'DURDUR'), 'Ofis kapatıldı ve durduruldu (test)', $utf8)
    $gkk = Join-Path $kum2 "katlar\$gizliId"; New-Item -ItemType Directory -Force $gkk | Out-Null
    Copy-Item -LiteralPath (Join-Path $Kaynak 'kadro.json') -Destination $gkk
    [IO.File]::WriteAllText((Join-Path $gkk 'ayarlar.json'), '{ "surum": 1 }', $utf8)
    [IO.File]::WriteAllText((Join-Path $gkk 'DURDUR'), 'Ofis kapatıldı ve durduruldu (test)', $utf8)
    $uzakHost = 'bekleyen-test.tailtest.ts.net'
    $uzak = [ordered]@{ hostlar = @($uzakHost); kullanicilar = @('sahip@test.example'); kat_kisitlari = [ordered]@{ 'kisitli@test.example' = @('ana') } }
    [IO.File]::WriteAllText((Join-Path $kum2 'ofis\uzak.json'), ($uzak | ConvertTo-Json -Depth 5), $utf8)
    function Panel-Gorevi([string]$KatKoku, [string]$Id, [string]$Soru) {
        $gk = Join-Path (Join-Path $KatKoku 'gorevler') $Id; New-Item -ItemType Directory -Force $gk | Out-Null
        [IO.File]::WriteAllText((Join-Path $gk 'gorev.md'), "# $Id`n", $utf8)
        [IO.File]::WriteAllText((Join-Path $gk 'sorular.md'), "KARAR: SORU_VAR`n`n1. $Soru", $utf8)
        $d = [ordered]@{ id = $Id; baslik = "Panel $Id"; proje = 'test'; asama = 'bekliyor_kullanici'; soru_zamani = (Get-Date).ToString('o'); tur = 1; gecmis = @() }
        [IO.File]::WriteAllText((Join-Path $gk 'durum.json'), ($d | ConvertTo-Json -Depth 4), $utf8)
    }
    Panel-Gorevi $kum2 '9701-ana' 'İzmir şubesinin ışık raporu hangi gün çıksın?'
    Panel-Gorevi $kum2 '9702-ana' 'Iğdır verisi dahil mi?'
    Panel-Gorevi $gkk '9711-gk-bir' 'Korunan kat sorusu?'
    Panel-Gorevi $gkk '9712-gk-iki' 'Korunan kat ikinci soru?'

    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $surec = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $kum2 'ofis\ofis.ps1'), '-Port', $Port, '-BosKapanDk', '0') -WindowStyle Hidden -PassThru
    $sunucu = Join-Path $kum2 'ofis\sunucu.json'
    $son = (Get-Date).AddSeconds(40)
    while (-not (Test-Path -LiteralPath $sunucu) -and (Get-Date) -lt $son) { Start-Sleep -Milliseconds 300 }
    if (-not (Test-Path -LiteralPath $sunucu)) { throw 'test paneli başlamadı (ofis\ofis.log)' }
    $p = [int](Get-Content -LiteralPath $sunucu -Raw | ConvertFrom-Json).port
    $taban = "http://127.0.0.1:$p"
    $script:Anahtar = ''
    function Istek([string]$Yol, [string]$Kat = '', $Govde = $null, [string]$Hesap = '', [switch]$Anahtarsiz) {
        $rq = [Net.HttpWebRequest]::Create("$taban$Yol"); $rq.Timeout = 30000; $rq.KeepAlive = $false; $rq.Proxy = $null
        if ($Hesap) { $rq.Host = $uzakHost; $rq.Headers.Add('Tailscale-User-Login', $Hesap) }
        if ($script:Anahtar -and -not $Anahtarsiz) { $rq.Headers.Add('X-Ofis-Anahtar', $script:Anahtar) }
        if ($Kat) { $rq.Headers.Add('X-Ofis-Kat', $Kat) }
        if ($null -ne $Govde) {
            $rq.Method = 'POST'; $b = [Text.Encoding]::UTF8.GetBytes(($Govde | ConvertTo-Json -Compress -Depth 6))
            $rq.ContentType = 'application/json; charset=utf-8'; $rq.ContentLength = $b.Length
            $s = $rq.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
        }
        try { $y = $rq.GetResponse() } catch [Net.WebException] { $y = $_.Exception.Response; if (-not $y) { throw } }
        try { $m = (New-Object IO.StreamReader($y.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd(); return [pscustomobject]@{ kod = [int]$y.StatusCode; metin = $m; j = $(try { $m | ConvertFrom-Json } catch { $null }) } } finally { $y.Close() }
    }
    $sayfa = Istek '/'
    $script:Anahtar = [regex]::Match($sayfa.metin, "ANAHTAR\s*=\s*'([^']+)'").Groups[1].Value
    Dogrula 'panel açıldı, oturum anahtarı alındı' ($sayfa.kod -eq 200 -and $script:Anahtar.Length -ge 32)
    $r = Istek '/api/bekleyenler' -Anahtarsiz
    Dogrula "anahtarsız GET /api/bekleyenler 401 ($($r.kod))" ($r.kod -eq 401)
    $r = Istek '/api/bekleyenler'
    Dogrula "ana kat: 200, sayi 2, toplam_bina 2 (gizli kat toplamda değil) ($($r.kod))" ($r.kod -eq 200 -and [int]$r.j.sayi -eq 2 -and [int]$r.j.toplam_bina -eq 2 -and @($r.j.kartlar).Count -eq 2) "$($r.j.sayi)/$($r.j.toplam_bina) $(Kisalt $r.metin 300)"
    $gizliIzi = { param($m) (Var-mi $m $gizliId) -or (Var-mi $m $gizliAd) -or (Var-mi $m 'Saklı') -or (Var-mi $m 'saklı') }
    Dogrula 'ana kat yanıtında gizli katın kimliği / adı / klasörü yok' (-not (& $gizliIzi $r.metin))
    $izmir = @($r.j.kartlar | Where-Object { $_.gorev -eq '9701' })[0]
    Dogrula 'I/İ ve ı/i: kart metni API''den birebir döner (İzmir, ışık)' ($izmir -and [string]$izmir.ne -ceq 'İzmir şubesinin ışık raporu hangi gün çıksın?' -and $izmir.kat -eq 'ana')
    $rg = Istek '/api/bekleyenler' $gizliId
    Dogrula "gizli kat kendi panelinde kendi kartlarını görür (sayi 2), kart kat alanı boş, toplam_bina yine 2 ($($rg.kod))" ($rg.kod -eq 200 -and [int]$rg.j.sayi -eq 2 -and [int]$rg.j.toplam_bina -eq 2 -and -not @($rg.j.kartlar | Where-Object { [string]$_.kat }).Count)
    $kb = Istek '/api/katlar'
    $anaSatir = @($kb.j.katlar | Where-Object { $_.id -eq 'ana' })[0]
    Dogrula 'kat özeti: bekleyen_kart sayacı var, bekleyen_soru geriye uyum için duruyor' ($anaSatir -and [int]$anaSatir.bekleyen_kart -eq 2 -and [int]$anaSatir.bekleyen_soru -eq 2)
    $r = Istek '/api/bekleyen-yanit' '' @{ kart_id = $izmir.kart_id; secim = 'yanit'; metin = 'Pazartesi çıksın.' }
    Dogrula "POST yanıt: 200 ($($r.kod))" ($r.kod -eq 200 -and $r.j.basarili -eq $true) $r.metin
    $r = Istek '/api/bekleyen-yanit' '' @{ kart_id = $izmir.kart_id; secim = 'yanit'; metin = 'Salı çıksın.' }
    Dogrula "ikinci POST: 409 ""Bu kart zaten yanıtlandı."" ($($r.kod))" ($r.kod -eq 409 -and [string]$r.j.hata -ceq 'Bu kart zaten yanıtlandı.')
    $md = [IO.File]::ReadAllText((Join-Path $kum2 'gorevler\9701-ana\gorev.md'), $utf8)
    Dogrula 'gorev.md: tek yanıt bloğu, kaynak panel' ((Say $md '### Yanıt (') -eq 1 -and $md -match '· panel · Yanıt\)' -and (Var-mi $md 'Pazartesi çıksın.') -and -not (Var-mi $md 'Salı'))
    $r = Istek '/api/bekleyenler'
    Dogrula 'yanıtlanan kart listeden kalktı; sayi ve toplam güncellendi (1)' ([int]$r.j.sayi -eq 1 -and [int]$r.j.toplam_bina -eq 1)
    $r = Istek '/api/bekleyen-yanit' '' @{ kart_id = '..\..\gorevler'; secim = 'onayla' }
    $r2 = Istek '/api/bekleyen-yanit' '' @{ kart_id = '9702-k1'; secim = 'xyz' }
    Dogrula "girdi: geçersiz kart kimliği 400 ($($r.kod)), bilinmeyen seçim 400 ($($r2.kod))" ($r.kod -eq 400 -and $r2.kod -eq 400)
    $r = Istek '/api/bekleyenler' $gizliId $null 'kisitli@test.example'
    Dogrula "kısıtlı hesap izinsiz kat: 403 ($($r.kod))" ($r.kod -eq 403)
    $r = Istek '/api/bekleyenler' 'ana' $null 'kisitli@test.example'
    Dogrula "kısıtlı hesap kendi katı: 200, gizli kat izi yok ($($r.kod))" ($r.kod -eq 200 -and [int]$r.j.toplam_bina -eq 1 -and -not (& $gizliIzi $r.metin))
    $kalanKart = @($r.j.kartlar)[0]
    $r = Istek '/api/bekleyen-yanit' 'ana' @{ kart_id = $kalanKart.kart_id; secim = 'yanit'; metin = 'Evet, dahil.' } 'sahip@test.example'
    $md2 = [IO.File]::ReadAllText((Join-Path $kum2 'gorevler\9702-ana\gorev.md'), $utf8)
    Dogrula "telefondan (Tailscale) yanıt: 200, gorev.md'de kaynak telefon ($($r.kod))" ($r.kod -eq 200 -and $md2 -match '· telefon · Yanıt\)')
    # Canlıya alma kartı: kısıtlı hesap /api/canliya-al gibi bu kartı da onaylayamaz / reddedemez; "Sonra" serbest; kısıtsız hesap onaylar
    $cgk = Join-Path $kum2 'gorevler\9703-canli'; New-Item -ItemType Directory -Force $cgk | Out-Null
    [IO.File]::WriteAllText((Join-Path $cgk 'gorev.md'), "# 9703-canli`n", $utf8)
    $cd = [ordered]@{ id = '9703-canli'; baslik = 'Panel canlı'; proje = 'test'; asama = 'tamam'; tur = 1; gecmis = @(); canliya_alim = [ordered]@{ durum = 'bekliyor'; zaman = '2026-12-04T08:00:00' } }
    [IO.File]::WriteAllText((Join-Path $cgk 'durum.json'), ($cd | ConvertTo-Json -Depth 4), $utf8)
    $ckid = '9703-k20261204080000'
    $cyj = Join-Path $cgk "kart-$ckid.yanit.json"
    $r = Istek '/api/bekleyen-yanit' 'ana' @{ kart_id = $ckid; secim = 'onayla'; metin = '' } 'kisitli@test.example'
    $r2 = Istek '/api/bekleyen-yanit' 'ana' @{ kart_id = $ckid; secim = 'reddet'; metin = '' } 'kisitli@test.example'
    $cmd = [IO.File]::ReadAllText((Join-Path $cgk 'gorev.md'), $utf8)
    Dogrula "kısıtlı hesap canlıya alma kartını onaylayamaz / reddedemez: 403 ($($r.kod)/$($r2.kod)), yanıt dosyası ve gorev.md bloğu yok" ($r.kod -eq 403 -and $r2.kod -eq 403 -and [string]$r.j.hata -ceq 'Bu hesabın bu işleme yetkisi yok.' -and -not (Test-Path -LiteralPath $cyj) -and (Say $cmd '### Yanıt (') -eq 0) $r.metin
    $r = Istek '/api/bekleyen-yanit' 'ana' @{ kart_id = $ckid; secim = 'sonra'; metin = '' } 'kisitli@test.example'
    Dogrula "kısıtlı hesap canlıya alma kartında Sonra: 200 ($($r.kod))" ($r.kod -eq 200 -and -not (Test-Path -LiteralPath $cyj))
    $r = Istek '/api/bekleyen-yanit' 'ana' @{ kart_id = $ckid; secim = 'onayla'; metin = '' } 'sahip@test.example'
    Dogrula "kısıtsız hesap canlıya alma kartını onaylar: 200 ($($r.kod)), yanıt dosyası oluştu" ($r.kod -eq 200 -and (Test-Path -LiteralPath $cyj)) $r.metin
    # B2 (#0142): İşleniyor, Kapat, adım adım onay ve teslim kartı API alanları
    $r = Istek '/api/bekleyenler'
    $isl = @($r.j.kartlar | Where-Object { $_.gorev -eq '9701' })
    Dogrula 'yanıtlanan kart listede "isleniyor" (düğmesiz, en sonda), sayaca girmiyor' ($isl.Count -eq 1 -and $isl[0].durum -eq 'isleniyor' -and @($isl[0].dugmeler).Count -eq 0 -and [string]@($r.j.kartlar)[-1].durum -eq 'isleniyor' -and [int]$r.j.sayi -eq @($r.j.kartlar | Where-Object { $_.durum -ne 'isleniyor' }).Count) "$($r.j.sayi) / $(@($r.j.kartlar).Count)"
    $rg = Istek '/api/gorev?id=9701-ana'
    Dogrula "GET /api/gorev: yanıtı bekleyen iş isleniyor, durum_etiketi ""İşleniyor"" ($($rg.kod))" ($rg.kod -eq 200 -and $rg.j.isleniyor -eq $true -and [string]$rg.j.durum_etiketi -ceq 'İşleniyor') ([string]$rg.j.durum_etiketi)
    $agk = Join-Path $kum2 'gorevler\9704-adimli'; New-Item -ItemType Directory -Force $agk | Out-Null
    [IO.File]::WriteAllText((Join-Path $agk 'gorev.md'), "# 9704-adimli`n", $utf8)
    $ad = [ordered]@{ id = '9704-adimli'; baslik = 'Panel adımlı'; proje = 'test'; asama = 'onay_bekliyor'; tur = 1; gecmis = @()
        kart = [ordered]@{ kart_id = '9704-k1'; tur = 'guvenlik_onayi'; ne = 'İki erişim açılsın mı?'; neden = 'Güvenlik.'; secenekler = [ordered]@{ onayla = 'a'; reddet = 'b'; sonra = 'c' }
            dugmeler = @('onayla', 'reddet', 'sonra'); ac = [ordered]@{ gorev = '9704'; dosya = '' }; zaman = '2026-12-04T09:00:00'
            onay_sonrasi = [ordered]@{ tur = 'yeni_gorev'; baslik = 'Devam'; metin = 'x'; proje = ''; bagli = @() }; red_sonrasi = $null
            adimlar = @([ordered]@{ no = 1; metin = 'Salt okunur SQL girişi açılsın' }, [ordered]@{ no = 2; metin = 'CMS kullanıcısı oluşturulsun' }) } }
    [IO.File]::WriteAllText((Join-Path $agk 'durum.json'), ($ad | ConvertTo-Json -Depth 8), $utf8)
    $r = Istek '/api/bekleyenler'
    $ka = @($r.j.kartlar | Where-Object { $_.gorev -eq '9704' })[0]
    Dogrula 'API: adımlı kartta numaralı adimlar ve Kapat düğmesi' ($ka -and @($ka.adimlar).Count -eq 2 -and [int]$ka.adimlar[1].no -eq 2 -and [string]$ka.adimlar[0].metin -ceq 'Salt okunur SQL girişi açılsın' -and @($ka.dugmeler) -contains 'kapat')
    $r = Istek '/api/bekleyen-yanit' '' @{ kart_id = '9704-k1'; secim = 'onayla'; metin = '' }
    $r2 = Istek '/api/bekleyen-yanit' '' @{ kart_id = '9704-k1'; secim = 'onayla'; metin = ''; adimlar = @() }
    Dogrula "API: adımlı kartta adım listesi yok / boş: 400 ($($r.kod)/$($r2.kod))" ($r.kod -eq 400 -and $r2.kod -eq 400 -and -not (Test-Path (Join-Path $agk 'kart-9704-k1.yanit.json')))
    $r = Istek '/api/bekleyen-yanit' '' @{ kart_id = '9704-k1'; secim = 'onayla'; metin = ''; adimlar = @(2) }
    $ya = $null; if (Test-Path (Join-Path $agk 'kart-9704-k1.yanit.json')) { $ya = [IO.File]::ReadAllText((Join-Path $agk 'kart-9704-k1.yanit.json'), $utf8) | ConvertFrom-Json }
    Dogrula "API: adım 2 onayı 200 ($($r.kod)), yanıt kaydında adimlar [2]" ($r.kod -eq 200 -and $ya -and (@($ya.adimlar) -join ',') -eq '2') $r.metin
    $tgk = Join-Path $kum2 'gorevler\9705-teslim'; New-Item -ItemType Directory -Force $tgk | Out-Null
    [IO.File]::WriteAllText((Join-Path $tgk 'gorev.md'), "# 9705-teslim`n", $utf8)
    [IO.File]::WriteAllText((Join-Path $tgk 'TESLIM.md'), "# Teslim`n`n## Ne üretildi`n`nİzmir raporu hazır.`n`n## Nerede`n`n- ``C:\x```n`n## Nasıl açılır`n`n``explorer C:\x```n`n## Senden beklenen`n`nYok`n`n## Kalan / bilinen sorunlar`n`nYok`n", $utf8)
    $td = [ordered]@{ id = '9705-teslim'; baslik = 'Panel teslim'; proje = 'test'; asama = 'tamam'; tur = 1; gecmis = @()
        teslim = [ordered]@{ yol = (Join-Path $tgk 'TESLIM.md'); klasor = 'C:\teslimler\2026-12-04-9705-teslim'; zaman = '2026-12-04T10:00:00'; yalniz_yerel = $false; dosyalar = @([ordered]@{ yol = 'C:\x\kurulum.exe'; github_disi = $true; neden = 'exe' }) } }
    [IO.File]::WriteAllText((Join-Path $tgk 'durum.json'), ($td | ConvertTo-Json -Depth 6), $utf8)
    $rt = Istek '/api/gorev?id=9705-teslim'
    Dogrula "API: teslim kartı beş bölümle, klasör, GitHub dışı dosya, ""Teslim edildi"" ($($rt.kod))" ($rt.kod -eq 200 -and $rt.j.teslim.var -eq $true -and [string]$rt.j.teslim.bolumler.ne -ceq 'İzmir raporu hazır.' -and [string]$rt.j.teslim.bolumler.kalan -ceq 'Yok' -and [string]$rt.j.teslim.klasor -like '*9705-teslim' -and @($rt.j.teslim.dosyalar)[0].github_disi -eq $true -and [string]$rt.j.durum_etiketi -ceq 'Teslim edildi') ([string]$rt.j.durum_etiketi)
    $ggk = Join-Path $gkk 'gorevler\9713-gk-teslim'; New-Item -ItemType Directory -Force $ggk | Out-Null
    [IO.File]::WriteAllText((Join-Path $ggk 'gorev.md'), "# 9713`n", $utf8)
    [IO.File]::WriteAllText((Join-Path $ggk 'TESLIM.md'), [IO.File]::ReadAllText((Join-Path $tgk 'TESLIM.md'), $utf8), $utf8)
    $td.id = '9713-gk-teslim'; $td.teslim.yol = (Join-Path $ggk 'TESLIM.md')
    [IO.File]::WriteAllText((Join-Path $ggk 'durum.json'), ($td | ConvertTo-Json -Depth 6), $utf8)
    $rt = Istek '/api/gorev?id=9713-gk-teslim' $gizliId
    Dogrula "API (gizli kat): teslim kartı kendi panelinde görünür, ortak teslim klasörü gösterilmez ($($rt.kod))" ($rt.kod -eq 200 -and $rt.j.teslim.var -eq $true -and -not [string]$rt.j.teslim.klasor) ([string]$rt.j.teslim.klasor)
} catch {
    $script:Kalan++; $script:Toplam++
    Write-Host "  [KALDI] beklenmeyen hata: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')"
} finally {
    # Panel denetimi kaldıysa test panelinin hata satırlarını göster (500'ün nedeni burada; kum havuzu birazdan silinir)
    $plog = Join-Path $kum2 'ofis\ofis.log'
    if ($script:Kalan -and (Test-Path -LiteralPath $plog)) {
        Write-Host ''; Write-Host 'Test panelinin hata kayıtları (son 10):'
        @(Get-Content -LiteralPath $plog -Encoding UTF8 | Where-Object { $_ -match '\[HATA\]|\[UYARI\]' } | Select-Object -Last 10) | ForEach-Object { Write-Host "    $_" }
    }
    if ($surec) { try { Stop-Process -Id $surec.Id -Force -ErrorAction SilentlyContinue } catch {} }
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($ust) } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch {} }
    Start-Sleep -Milliseconds 500
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $($script:Toplam - $script:Kalan)/$($script:Toplam) denetim geçti (simüle)"
if ($script:Kalan -or $script:Toplam -eq 0) { exit 1 }
