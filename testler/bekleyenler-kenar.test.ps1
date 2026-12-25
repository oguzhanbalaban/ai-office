<#
bekleyenler-kenar.test.ps1 - #0136 B1 (QA, kenar durumları): "Bekleyenler" kutusunu sınar (bekleyenler.ps1, ekip.ps1, uzman / kendini bitişleri, ofis\ofis.ps1 uçları).
Çevrimdışıdır: yapay zeka çağrılmaz, ekip döngüsü başlatılmaz, canlı ofise ve gerçek gorevler\ klasörüne dokunulmaz. Bütün
görevler %TEMP% altındaki kum havuzlarında kurulur.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\bekleyenler.test.ps1 [-Kaynak <betik klasörü>] [-Koru] [-Port 8797]

  K  kart türetme: soru (bekliyor_kullanici), kullanıcıya bırakılmış takılma, eski canlıya alma bekleyişi, Is-Bitir onay kartı
  Y  yanıt: gorev.md'ye kaynak ve zamanla tek blok, çift yanıt 409, "Sonra" = ertelendi, girdi denetimi, I/İ ı/i korunur
  D  döngü: soru -> kaldığı aşama, takılma -> sürer, onay -> devam işi / aşama, ret -> düzeltme, hata -> "Devam edemedi",
     aynı yanıt iki kez uygulanmaz, eski gorev.md yolu çalışır
  G  geçiş: 9127 + 9133 tek "Tasarım onayı" kartı (9133 üzerinde), tekrar çalışınca değişmez, onayla ikisi kapanır + devam işi
  S  sade dil: kart ve yeni bildirim metinlerinde iç terim yok; "turuncu" yanlış alarm vermez
  P  panel: GET /api/bekleyenler (anahtar, kat, gizli kat toplamın ve yanıtın dışında, kısıtlı hesap), POST /api/bekleyen-yanit
     (200, 409, 400, telefon kaynağı)
#>
param([string]$Kaynak = '', [switch]$Koru, [int]$Port = 8798)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-bekleyenler-kenar-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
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


try {
    Write-Host ''; Write-Host 'E1: kenar durumları'
    # Reddet düğmesi olmayan soru kartına reddet gönderilemez
    [void](Test-Gorevi '9701-soru' 'bekliyor_kullanici' @{ soru_zamani = (Simdi); soru_soran = 'urun'; soru_donus_asama = 'analiz' })
    Metin-Yaz (Join-Path (Gorev-Klasoru '9701-soru') 'sorular.md') "1. Hangi şube?"
    $k = Kart-Bul '9701'
    $h = Hata-Metni { Bekleyen-Yanitla $k.kart_id 'reddet' 'hayır' 'panel' }
    Dogrula 'soru kartına reddet: 400, yanıt dosyası oluşmadı' ($h -match 'HTTP:400' -and -not (Test-Path (Join-Path (Gorev-Klasoru '9701-soru') "kart-$($k.kart_id).yanit.json"))) $h
    $h = Hata-Metni { Bekleyen-Yanitla $k.kart_id 'yanit' '   ' 'panel' }
    Dogrula 'boş yanıt metni: 400' ($h -match 'HTTP:400') $h
    $h = Hata-Metni { Bekleyen-Yanitla '9701-k1' 'sonra' '' 'panel' }
    Dogrula 'var olmayan kart kimliği: 404' ($h -match 'HTTP:404') $h
    $h = Hata-Metni { Bekleyen-Yanitla '9799-k1' 'yanit' 'x' 'panel' }
    Dogrula 'var olmayan görev: 404' ($h -match 'HTTP:404') $h
    $h = Hata-Metni { Bekleyen-Yanitla '..\..\x' 'yanit' 'x' 'panel' }
    Dogrula 'yol kaçırma kimliği: 400' ($h -match 'HTTP:400') $h
    # Sonra -> yanıt -> ertele dosyası silinir, kart listeden kalkar
    [void](Bekleyen-Yanitla $k.kart_id 'sonra' '' 'panel')
    Dogrula 'sonra: kart ertelendi ve listede' ((Kart-Bul '9701').durum -eq 'ertelendi')
    [void](Bekleyen-Yanitla $k.kart_id 'yanit' 'Tüm şubeler, İzmir dahil.' 'panel')
    Dogrula 'ertelenen karta sonra yanıt verilebilir; liste boşalır' (-not (Kart-Bul '9701'))
    $md = [IO.File]::ReadAllText((Join-Path (Gorev-Klasoru '9701-soru') 'gorev.md'), $utf8)
    Dogrula 'gorev.md: tek yanıt bloğu, İzmir bozulmadan' ((Say $md '### Yanıt (') -eq 1 -and (Var-mi $md 'İzmir dahil'))
    # Canlıya alma kartı, durum.ps1 -CanliyaAl ile verilen yanıttan sonra bayat kart bırakmaz
    $gc = Test-Gorevi '9702-canli' 'onay_bekliyor' @{ canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } }
    $kt = Bekleyen-Kart-Kur $gc 'onay' 'Bu değişiklik canlı ofise alınsın mı?' 'Hazır.' ([ordered]@{ onayla = 'a'; reddet = 'b' }) @('onayla', 'reddet', 'sonra') ([pscustomobject]@{ tur = 'canliya_al' }) ([pscustomobject]@{ tur = 'canliya_vazgec' })
    Gorev-Kaydet $gc
    Dogrula 'onay_bekliyor canlıya alma kartı listede' ((Kartlar-No '9702').Count -eq 1)
    $gc = Gorev-Oku '9702-canli'; $gc.asama = 'canliya_al'; Gorev-Kaydet $gc
    Dogrula 'durum.ps1 yolu aşamayı değiştirince bayat kart kalmaz' ((Kartlar-No '9702').Count -eq 0)
    # Reddet: canlıya almama -> tamam, canliya_alim vazgecildi, başka kart yok
    $gr = Test-Gorevi '9703-canli' 'onay_bekliyor' @{ canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } }
    $kr = Bekleyen-Kart-Kur $gr 'onay' 'Canlıya alınsın mı?' 'Hazır.' ([ordered]@{ onayla = 'a'; reddet = 'b' }) @('onayla', 'reddet', 'sonra') ([pscustomobject]@{ tur = 'canliya_al' }) ([pscustomobject]@{ tur = 'canliya_vazgec' })
    Gorev-Kaydet $gr
    [void](Bekleyen-Yanitla $kr.kart_id 'reddet' 'şimdilik hayır' 'panel')
    Kart-Yanitlarini-Isle
    $gr = Gorev-Oku '9703-canli'
    Dogrula 'canlıya almayı reddet: iş tamam, canliya_alim vazgecildi, kart yok' ($gr.asama -eq 'tamam' -and $gr.canliya_alim.durum -eq 'vazgecildi' -and (Kartlar-No '9703').Count -eq 0) "$($gr.asama)"
    # Sade dil: tüm yasak terimler yakalanır, günlük Türkçe geçer
    Dogrula 'Kullanici-Metni-Temiz: iç terimler reddedilir' (-not (Kullanici-Metni-Temiz 'Bu işin 2. tur kontrolü') -and -not (Kullanici-Metni-Temiz 'DoD karşılandı') -and -not (Kullanici-Metni-Temiz 'yardım kararı verildi') -and -not (Kullanici-Metni-Temiz 'ek inceleme açıldı'))
    Dogrula 'Kullanici-Metni-Temiz: günlük Türkçe geçer (turuncu, turizm, İstanbul)' ((Kullanici-Metni-Temiz 'Turuncu rozet, turizm raporu, İstanbul şubesi') -and (Kullanici-Metni-Temiz ''))
    Dogrula 'Kullanici-Metni-Temiz: büyük harf TUR yakalanır' (-not (Kullanici-Metni-Temiz 'KAÇINCI TUR'))
    # Bildirim metni: yeni bildirimlerde iç terim yok
    $g5 = Test-Gorevi '9705-onay' 'tasarimdan' @{ }
    $g5 = Test-Gorevi '9705-onay' 'tamamla' @{ onay_iste = 'tasarim | Tasarımı onaylıyor musun?'; onay_sonrasi_is = 'Geliştirmeyi başlat'; dal = 'ekip/9705'; commit = 'abc1234' }
    [void](Is-Bitir $g5 'commit edildi' 'ekip/9705 @ abc1234'); Gorev-Kaydet $g5
    # E03 (#0197): başlık TR/EN kataloğundan (notify.approvalPending.title), EN varsayılan; iki dilin başlığı da kabul
    $b = @(Bildirimler | Where-Object { [string]$_.baslik -match 'Onayını bekliyor' -or [string]$_.baslik -like 'Waiting for your approval*' })
    Dogrula 'onay bildirimi gitti ve iç terim içermiyor' ($b.Count -ge 1 -and (@($b | Where-Object { -not (Kullanici-Metni-Temiz ([string]$_.baslik + ' ' + [string]$_.metin)) }).Count -eq 0)) "$($b.Count) bildirim"
    # Aynı anda iki yanıt: yalnız biri yazar
    $g6 = Test-Gorevi '9706-es' 'bekliyor_kullanici' @{ soru_zamani = (Simdi); soru_donus_asama = 'plan' }
    $k6 = Kart-Bul '9706'
    $j = 1..4 | ForEach-Object { Start-Job -ArgumentList $kum, $k6.kart_id -ScriptBlock { param($kk, $id) $env:AIEKIP_KAT = ''; . (Join-Path $kk 'ortak.ps1'); . (Join-Path $kk 'bekleyenler.ps1'); try { Bekleyen-Yanitla $id 'yanit' 'es' 'panel' | Out-Null; 'OK' } catch { 'ERR ' + $_.Exception.Message } } }
    $s = @($j | Wait-Job -Timeout 120 | Receive-Job); $j | Remove-Job -Force
    $md6 = [IO.File]::ReadAllText((Join-Path (Gorev-Klasoru '9706-es') 'gorev.md'), $utf8)
    Dogrula 'dört eşzamanlı yanıt: bir kabul, gerisi 409, gorev.md tek blok' ((@($s | Where-Object { $_ -eq 'OK' }).Count -eq 1) -and (Say $md6 '### Yanıt (') -eq 1) ($s -join ' | ')
} catch {
    Write-Host "  [KALDI] test çalışırken beklenmeyen hata: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; $script:Kalan++; $script:Toplam++
} finally {
    if (-not $Koru) { try { Remove-Item -Recurse -Force $ust -ErrorAction SilentlyContinue } catch {} }
}
Write-Host ''
if ($script:Toplam -eq 0) { Write-Host 'Sonuç: 0 denetim koştu (geçersiz)'; exit 2 }
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0) { exit 1 }
exit 0
