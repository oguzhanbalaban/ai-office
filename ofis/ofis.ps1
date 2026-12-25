<#
ofis.ps1 - AI Ekip "görsel ofis" paneli: yalnızca 127.0.0.1'e bağlanan küçük yerel web sunucusu.

  Masaüstü kısayolu bunu çağırır (pencere görünmez):
    conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File ofis\ofis.ps1 -Ac
  Elle (konsolda günlükle):
    powershell -NoProfile -ExecutionPolicy Bypass -File ofis\ofis.ps1 -Ac -Konsol

  * Tek kopya çalışır (mutex). İkinci çağrı yalnızca paneli tarayıcıda açar.
  * Okuma: kayıtlar (gorevler\*\durum.json, kadro.json, ayarlar.json, katlar.json, projeler.json) E05b'den beri kayıt sınırından
    (record-consumer.ps1 > Read-RecordView, eski görünüm) okunur; durum\*.json, bildirimler.jsonl, günlük doğrudan okunur.
    Yanıt şekli yola bağlıdır (ADR-02): eski yollar eski DTO'yu, /api/task EN DTO'yu verir; X-Office-Schema yalnız yolun sürümünü doğrular.
    Dosyalar FileShare.ReadWrite|Delete ile açılır; döngünün atomik yazmalarını engellemez.
  * Eylemler mevcut betikleri çağırır: gorev-ekle.ps1, durum.ps1 (-Duraklat/-Surdur/-Devam/-Iptal/-Tasi/-Komut).
    Çalışana doğrudan komutta (/api/komut) iş hemen ilerleyecekse paralel hattı (paralel.ps1) bu sunucu başlatır.
    Soru yanıtı görevin gorev.md dosyasına eklenir (BENIOKU'daki akış; döngü değişikliği görüp yeniden planlar).
  * BosKapanDk dakika boyunca hiç istek gelmezse kendini kapatır (kısayol yeniden başlatır).
  * Güvenlik: yalnızca 127.0.0.1; Host başlığı denetimi (DNS rebinding'e karşı); tüm /api isteklerinde
    sunucu her açılışta ürettiği oturum anahtarı + Origin/Sec-Fetch-Site denetimi. Dışarıya hiçbir veri gitmez.
  * Bu dosya ofis\ alt klasöründe durur: kök klasördeki .ps1 değişiklikleri döngüyü yeniden yükletir, bu yüklemez.
#>
param(
    [ValidateRange(1024, 65000)][int]$Port = 8765,
    [switch]$Ac,
    [ValidatePattern('^$|^[a-z0-9][a-z0-9-]{0,30}$')][string]$AcilacakKat = '',   # -Ac ile binayı bu katta aç (kısayollar)
    [switch]$Konsol,
    [ValidateRange(0, 1440)][int]$BosKapanDk = 60,
    # A5: yalnız işlevleri tanımla (host\kopru\kat_eylem.ps1 dot-source eder); kilit, port, anahtar ve dinleyici yok
    [switch]$YalnizIslevler
)
$ErrorActionPreference = 'Stop'
$script:OfisKok = $PSScriptRoot
$script:Kok = Split-Path -Parent $PSScriptRoot
$script:Utf8 = New-Object Text.UTF8Encoding $false
$script:Latin1 = [Text.Encoding]::GetEncoding(28591)
$script:YolGorev = Join-Path $Kok 'gorevler'
$script:YolDurum = Join-Path $Kok 'durum'
$script:YolGunluk = Join-Path $Kok 'gunluk'

# ---------------------------------------------------------------- şirket binası (katlar)
# Tek panel sunucusu bütün katlara hizmet eder. Kat panelleri isteklerine X-Ofis-Kat başlığı (önizlemelerde yol, sayfada /kat/<id>/)
# ekler; istek hangi kata aitse $Kok o katın veri klasörü olur (sunucu tek iş parçacıklıdır). Kod her zaman $KodKok'tadır.
$script:KodKok = $Kok
if (-not [IO.File]::Exists((Join-Path $KodKok 'ayarlar.json')) -and -not [IO.File]::Exists((Join-Path $KodKok 'ayarlar.json.bak'))) { throw 'AI Office is not set up yet. Run .\setup.ps1 first.' }
. (Join-Path $KodKok 'ajan-manifesti.ps1')
# Panel ortak.ps1'i yüklemez; aynı atomik yazım servisini kullanır.
function Metin-Yaz([string]$Yol, [string]$Metin) { Manifest-Atomik-Yaz $Yol $Metin }
# E05a / E05b · record boundary (shared with the engine): bekleyenler.ps1 and birlestir.ps1 below read records through
# Read-RecordView. Missing dependencies fail the affected operation; raw versioned data is never returned as a legacy view.
try { if (Test-Path -LiteralPath (Join-Path $KodKok 'record-compat.ps1')) { . (Join-Path $KodKok 'record-compat.ps1') } } catch { }
try { . (Join-Path $KodKok 'record-consumer.ps1') } catch { throw 'RecordBoundaryUnavailable' }
# Bekleyenler kutusu (#0136): kart türetme ve kart yanıtı (motorla ortak modül). Yüklenemezse panel çalışır, yalnız
# /api/bekleyenler ve /api/bekleyen-yanit 503 döner (Bekleyenler-Hazir-mi).
$script:BekleyenlerYuklenemedi = ''
try { . (Join-Path $KodKok 'bekleyenler.ps1') } catch { $script:BekleyenlerYuklenemedi = $_.Exception.Message }
# Teslim kartı (#0142, B2): TESLIM.md ayrıştırma ve "Teslim edildi" / "Kapatıldı" / "İşleniyor" etiketleri (motorla ortak modül).
# Yüklenemezse panel çalışır; iş ayrıntısında teslim alanı boş, etiketler aşama adı olur.
$script:TeslimYuklenemedi = ''
try { . (Join-Path $KodKok 'teslim.ps1') } catch { $script:TeslimYuklenemedi = $_.Exception.Message }
function Teslim-Hazir-mi { return (-not $script:TeslimYuklenemedi -and [bool](Get-Command Teslim-Panel-Bilgisi -ErrorAction SilentlyContinue)) }
# Birleştir (#0142, B2): düğmenin görünürlüğü ve son sonuç (git çağırmaz). Asıl iş durum.ps1 -Birlestir ile arka planda koşar.
# Yüklenemezse panel çalışır; iş ayrıntısında birlestir alanı boş, POST /api/birlestir 503 döner.
$script:BirlestirYuklenemedi = ''
try { . (Join-Path $KodKok 'birlestir.ps1') } catch { $script:BirlestirYuklenemedi = $_.Exception.Message }
function Birlestir-Hazir-mi { return (-not $script:BirlestirYuklenemedi -and [bool](Get-Command Birlestir-Panel-Bilgisi -ErrorAction SilentlyContinue)) }
# E01b · TR/EN metin servisi (office-text.ps1; motorla ortak modül): GET / POST /api/lang. Yüklenemezse panel çalışır, yalnız /api/lang 500 döner.
if ([IO.File]::Exists((Join-Path $KodKok 'claude-share.ps1'))) { . (Join-Path $KodKok 'claude-share.ps1') }
# Real share of the Claude account for the current floor (claude-share.ps1); $null = unknown
$script:ClaudeShareNow = {
    param($Settings)
    if (-not $script:ClaudeShare) { return $null }
    return (& $script:ClaudeShare (& $script:NewestRights @((Join-Path $YolDurum 'arac-haklari.json'), (Join-Path $KodKok 'durum\arac-haklari.json'))) $Settings (Get-Date))
}
try { . (Join-Path $KodKok 'office-text.ps1') } catch { }
# Live model lists for the character card and the save check of a model chain
. (Join-Path $KodKok 'model-updates.ps1')
# Panelde görünen durum adı: kapatılan iş "Kapatıldı", teslim kartı olan iş "Teslim edildi", yanıtı döngüyü bekleyen iş "İşleniyor"
function Durum-Etiketi-Bul($G, [string]$Temel, [bool]$Isleniyor) {
    if (Teslim-Hazir-mi) { try { return (Teslim-Durum-Etiketi $G $Temel $Isleniyor) } catch {} }
    if ($Isleniyor) { return 'İşleniyor' }
    return $Temel
}
# Kullanıcı karta yanıt verdi, döngü henüz işlemedi mi (yalnız kart üretebilen aşamalarda bakılır)
function Gorev-Isleniyor-mi($G) {
    if (-not $G -or -not (Bekleyenler-Hazir-mi)) { return $false }
    if (@('onay_bekliyor', 'bekliyor_kullanici', 'takildi', 'tamam', 'iptal', 'reddedildi') -notcontains [string](Ozellik $G 'asama')) { return $false }
    try { return [bool](Bekleyen-Isleniyor-mi $G (Join-Path $YolGorev ([string]$G.id))) } catch { return $false }
}
$script:AktifKatId = 'ana'
$script:AktifKat = $null
$script:KatlarOnbellek = $null; $script:KatlarDamga = -1; $script:BinaAdiOnbellek = 'AI Team Company'
# Yerel görünen ad (ortak.ps1 > Kat-Gorunen-Ad ile aynı kural): katın veri klasöründeki gorunen-ad.json { ad, kisa_ad } katlar.json adını değiştirir.
# Geçersiz / bozuk / eksik dosya: katlar.json adı kalır (asla kimliğe düşülmez). Kimlik, kok, gizli ve kat_no değişmez.
function Gorunen-Ad-Gecerli-P($Deger) {
    if ($null -eq $Deger -or -not ($Deger -is [string])) { return '' }
    $t = $Deger.Trim()
    if ($t.Length -lt 1 -or $t.Length -gt 60 -or $t -match '[\x00-\x1F\x7F]') { return '' }
    return $t
}
function Gorunen-Ad-Yolu-P($K) {
    if (-not $K -or [string]$K.id -eq 'ana' -or -not ([string]$K.kok).Trim()) { return '' }
    try { return (Join-Path (Kat-Koku-P $K) 'gorunen-ad.json') } catch { return '' }
}
function Kat-Gorunen-Ad-P($K) {
    $y = Gorunen-Ad-Yolu-P $K
    if (-not $y) { return $K }
    try {
        if (-not [IO.File]::Exists($y)) { return $K }
        $t = ([IO.File]::ReadAllText($y, (New-Object Text.UTF8Encoding $false))).TrimStart([char]0xFEFF)
        if (-not $t.Trim().StartsWith('{')) { return $K }
        $j = ConvertFrom-Json -InputObject $t
        if (-not $j -or $j -is [array] -or $j -is [string]) { return $K }
        foreach ($a in @('ad', 'kisa_ad')) {
            if (-not $j.PSObject.Properties[$a]) { continue }
            $v = Gorunen-Ad-Gecerli-P $j.$a
            if (-not $v) { continue }
            $eski = [string]$K.$a
            if ($v -ceq $eski) { continue }
            $ka = $a + '_kaynak'
            if (-not $K.PSObject.Properties[$ka]) { $K | Add-Member -NotePropertyName $ka -NotePropertyValue $eski }
            if ($K.PSObject.Properties[$a]) { $K.$a = $v } else { $K | Add-Member -NotePropertyName $a -NotePropertyValue $v }
        }
    } catch {}
    return $K
}
# Önbellek damgası: katlar.json ve katların gorunen-ad.json dosyalarının yazım zamanları (biri değişince liste yeniden okunur)
function Gorunen-Ad-Damgasi-P($Liste) {
    $d = ''
    foreach ($k in @($Liste)) {
        $y = Gorunen-Ad-Yolu-P $k
        if (-not $y) { continue }
        try { $fi = New-Object IO.FileInfo $y; if ($fi.Exists) { $d += '|' + $fi.LastWriteTimeUtc.Ticks } else { $d += '|0' } } catch { $d += '|0' }
    }
    return $d
}
function Katlar-Listesi {
    $y = Join-Path $KodKok 'katlar.json'
    $damga = 0; try { $fi = New-Object IO.FileInfo $y; if ($fi.Exists) { $damga = $fi.LastWriteTimeUtc.Ticks } } catch {}
    if ($null -ne $script:KatlarOnbellek -and ([string]$damga + (Gorunen-Ad-Damgasi-P $script:KatlarOnbellek)) -eq $script:KatlarDamga) { return , $script:KatlarOnbellek }
    $l = @()
    $script:BinaAdiOnbellek = 'AI Team Company'
    # E05b: floor registry through the record boundary (legacy view: katlar / gizli). An unreadable or rejected registry fails
    # closed to the main floor only (no floor, protected or not, is listed from a record the boundary refused).
    # The building name (sirket) comes from the same validated read and is kept with the list (Bina-Bilgisi).
    if ($damga) {
        $j = $null
        try { $j = Read-RecordView $y 'floor' } catch { Ofis-Kayit ('Kat kaydı sınırdan geçmedi: {0}' -f ([string]$_.Exception.Message -replace '[^A-Za-z:]', '')) 'UYARI' }
        if ($j) {
            $l = @($j.katlar | Where-Object { $_ -and ([string]$_.id) -match '^[a-z0-9][a-z0-9-]{0,30}$' })
            if ($j.PSObject.Properties['sirket'] -and [string]$j.sirket) { $script:BinaAdiOnbellek = [string]$j.sirket }
        }
    }
    if (-not @($l | Where-Object { [string]$_.id -eq 'ana' }).Count) { $l = @([pscustomobject]@{ id = 'ana'; ad = 'AI Team Office'; kisa_ad = 'AI Team'; kat_no = 0; tur = 'ekip'; kok = '' }) + $l }
    $l = @($l | ForEach-Object { Kat-Gorunen-Ad-P $_ })
    $script:KatlarOnbellek = $l; $script:KatlarDamga = [string]$damga + (Gorunen-Ad-Damgasi-P $l)
    return , $l
}
function Bina-Bilgisi { try { [void](Katlar-Listesi) } catch {}; $ad = [string]$script:BinaAdiOnbellek; if (-not $ad) { $ad = 'AI Team Company' }; return $ad }
function Kat-Bul-P([string]$Id) { foreach ($k in (Katlar-Listesi)) { if ([string]$k.id -eq $Id) { return $k } }; return $null }
function Kat-Koku-P($K) {
    if (-not $K -or [string]$K.id -eq 'ana' -or -not ([string]$K.kok).Trim()) { return $KodKok }
    $y = ([string]$K.kok).Trim()
    if (-not [IO.Path]::IsPathRooted($y)) { $y = Join-Path $KodKok $y }
    return [IO.Path]::GetFullPath($y)
}
function Kat-Sec([string]$Id) {
    $Id = ([string]$Id).Trim().ToLowerInvariant(); if (-not $Id) { $Id = 'ana' }
    $k = Kat-Bul-P $Id
    if (-not $k) { throw 'HTTP:404:Bilinmeyen kat' }
    $script:AktifKat = $k; $script:AktifKatId = $Id
    $script:Kok = Kat-Koku-P $k
    $script:YolGorev = Join-Path $Kok 'gorevler'; $script:YolDurum = Join-Path $Kok 'durum'; $script:YolGunluk = Join-Path $Kok 'gunluk'
    $script:YolKullanim = Join-Path $YolDurum 'kullanim'
    $script:YolSohbet = Join-Path $YolDurum 'sohbet'
    # Panelin başlattığı betikler (durum.ps1, is-ver.ps1, paralel.ps1...) bu katın verisinde çalışsın (ortak.ps1 AIEKIP_KAT okur)
    if ($Id -eq 'ana') { Remove-Item -LiteralPath env:AIEKIP_KAT -ErrorAction SilentlyContinue } else { $env:AIEKIP_KAT = $Id }
}
function Kat-Ekip-mi($K) { if (-not $K) { $K = $AktifKat }; return ([string]$K.tur -ne 'uygulama') }
# Alt katlar ana katın ayarlarını miras alır (ortak.ps1 > Ayarlari-Yukle ile aynı kural: katta olmayan üst düzey bloklar)
function Kat-Ayar-Oku {
    # E05b: settings through the record boundary (legacy view); boundary failures propagate like ortak.ps1 > Ayarlari-Yukle
    # (#0286: stamp-cached view, shared; the floor merge builds a new object so the cached view is never changed)
    $a = Read-JsonCached (Join-Path $Kok 'ayarlar.json') 'settings'
    if ($a -and $Kok -ne $KodKok) {
        $ana = Read-JsonCached (Join-Path $KodKok 'ayarlar.json') 'settings'
        if ($ana) {
            $h = [ordered]@{}
            foreach ($p in $a.PSObject.Properties) { $h[$p.Name] = $p.Value }
            foreach ($p in $ana.PSObject.Properties) { if (-not $h.Contains($p.Name)) { $h[$p.Name] = $p.Value } }
            $a = [pscustomobject]$h
        }
    }
    return $a
}
function Kok-Dosyasi-P([string]$Goreli) {
    $k = Join-Path $Kok $Goreli
    if ($Kok -ne $KodKok -and -not [IO.File]::Exists($k)) { return (Join-Path $KodKok $Goreli) }
    return $k
}
function Kat-Kapali-P([string]$KatKoku) {
    $d = Join-Path $KatKoku 'DURDUR'
    if (-not [IO.File]::Exists($d)) { return $false }
    return ((Metin-Oku $d 200).TrimStart([char]0xFEFF).StartsWith('Ofis kapatıldı'))
}
function Kat-Dongu-Kilidi-P([string]$Id) { if ($Id -eq 'ana') { return 'Local\AIEkipDongusu' }; return 'Local\AIEkipDongusu_' + ($Id -replace '[^a-z0-9]', '_') }
function Kat-Dongusu-Calisiyor-P([string]$Id) {
    $m = $null
    if ([Threading.Mutex]::TryOpenExisting((Kat-Dongu-Kilidi-P $Id), [ref]$m)) { $m.Dispose(); return $true }
    return $false
}
function Gizli-Baslat([string]$Betik, [string]$ArgMetni, [string]$KatId) {
    $arg = '--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" {2}' -f $PsExe, $Betik, $ArgMetni
    $eski = $env:AIEKIP_KAT
    if ($KatId -and $KatId -ne 'ana') { $env:AIEKIP_KAT = $KatId } else { Remove-Item -LiteralPath env:AIEKIP_KAT -ErrorAction SilentlyContinue }
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList $arg.TrimEnd() -WorkingDirectory (Split-Path -Parent $Betik) -WindowStyle Hidden | Out-Null }
    finally { if ($null -ne $eski) { $env:AIEKIP_KAT = $eski } else { Remove-Item -LiteralPath env:AIEKIP_KAT -ErrorAction SilentlyContinue } }
}
function Kat-Dongusu-Baslat-P([string]$Id) { Gizli-Baslat (Join-Path $KodKok 'baslat.ps1') '' $Id; Ofis-Kayit "Kat döngüsü başlatıldı: $Id" }
# Uygulama katı (kendi sunucusu olan uygulama, ör. Creative Studio): API adresinin portu açık mı (kısa TCP denemesi)
function Uygulama-Calisiyor($K) {
    try {
        $u = [Uri]([string]$K.uygulama.api)
        $c = New-Object Net.Sockets.TcpClient
        try { $t = $c.ConnectAsync($u.Host, $u.Port); return ($t.Wait(400) -and $c.Connected) } finally { $c.Close() }
    } catch { return $false }
}
# Uygulama katının mesai API'si (katlar.json > uygulama.ofis, ör. Creative Studio /api/office): acik / duraklatildi / kapali.
# "Katı kapat / aç" bununla yapılır (ekip eve gider, kat görünür kalır); "Durdur" sunucuları kapatır.
function Uygulama-Ofis-Adresi($K) {
    $y = [string]$K.uygulama.ofis; if (-not $y) { return '' }
    return (([string]$K.uygulama.api).TrimEnd('/') + '/' + $y.TrimStart('/'))
}
function Uygulama-Ofis-Durumu($K) {
    $u = Uygulama-Ofis-Adresi $K; if (-not $u) { return '' }
    try {
        $r = [Net.HttpWebRequest]::Create($u); $r.Timeout = 1500; $r.ReadWriteTimeout = 1500; $r.Proxy = $null
        $y = $r.GetResponse()
        try { $j = (New-Object IO.StreamReader($y.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json } finally { $y.Close() }
        $d = [string]$j.durum; if (@('acik', 'duraklatildi', 'kapali') -contains $d) { return $d }
    } catch {}
    return ''
}
function Uygulama-Ofis-Eylemi($K, [string]$Eylem) {
    $u = Uygulama-Ofis-Adresi $K; if (-not $u) { throw 'HTTP:400:Bu uygulama katının mesai (ofis) eylemi yok' }
    $govde = [Text.Encoding]::UTF8.GetBytes(('{"eylem":"' + $Eylem + '"}'))
    $r = [Net.HttpWebRequest]::Create($u); $r.Method = 'POST'; $r.ContentType = 'application/json'; $r.Timeout = 8000; $r.Proxy = $null
    $s = $r.GetRequestStream(); try { $s.Write($govde, 0, $govde.Length) } finally { $s.Close() }
    try { $y = $r.GetResponse(); $y.Close() } catch { throw "HTTP:502:$($K.ad) mesai eylemine yanıt vermedi: $($_.Exception.Message)" }
}
# Ekip katı "Durdur" ile tamamen durdurulduysa DURDUR metni "Ofis kapatıldı ve durduruldu" ile başlar (kapalı sayılır, bekçi başlatmaz)
function Kat-Durduruldu-P([string]$KatKoku) {
    $d = Join-Path $KatKoku 'DURDUR'
    if (-not [IO.File]::Exists($d)) { return $false }
    return ((Metin-Oku $d 200).TrimStart([char]0xFEFF).StartsWith('Ofis kapatıldı ve durduruldu'))
}
# Kat döngüsünün süreç kimliği (durum\kalp.json > pid): yalnızca kalp tazeyse ve süreç bu döngünün PowerShell'iyse
function Kat-Dongusu-Pid-P([string]$KatKoku) {
    $j = Json-Oku (Join-Path $KatKoku 'durum\kalp.json'); if (-not $j) { return 0 }
    $p = 0; try { $p = [int]$j.pid } catch {}
    if ($p -le 0 -or $p -eq $PID) { return 0 }
    try { if (((Get-Date) - [datetime]$j.zaman).TotalMinutes -gt 15) { return 0 } } catch { return 0 }
    $s = Get-CimInstance Win32_Process -Filter "ProcessId=$p" -ErrorAction SilentlyContinue
    if (-not $s -or [string]$s.Name -notmatch '^powershell' -or [string]$s.CommandLine -notmatch '(baslat|ekip)\.ps1') { return 0 }
    return $p
}
function Uygulama-Koku($K) {
    $y = ([string]$K.kok).Trim(); if (-not $y) { return '' }
    if (-not [IO.Path]::IsPathRooted($y)) { $y = Join-Path $KodKok $y }
    return [IO.Path]::GetFullPath($y)
}
function Kat-Ozeti($K) {
    $id = [string]$K.id
    $o = [ordered]@{ id = $id; ad = [string]$K.ad; kisa_ad = [string]$K.kisa_ad; kat_no = $K.kat_no; tur = $(if ([string]$K.tur) { [string]$K.tur } else { 'ekip' })
        renk = [string]$K.renk; simge = [string]$K.simge; alan = [string]$K.alan; aciklama = [string]$K.aciklama
        kurulu = $false; acik = $false; durum = 'kapali'; dongu = $false; aktif = 0; bekleyen_soru = 0; bekleyen_kart = 0; takilan = 0; bekleyen_kat = 0; kisi = 0; adres = ''
        gizli = [bool]$K.gizli }   # bina: gizli kat toplam rozetin hedefi olmaz (sayısı sunucuda zaten toplama girmez)
    if ($o.tur -eq 'uygulama') {
        $kk = Uygulama-Koku $K
        $o.kurulu = [bool]($kk -and [IO.Directory]::Exists($kk))
        $o.acik = Uygulama-Calisiyor $K   # sunucular açık: kendi paneli bu katta görünür (mesai kapalıyken de)
        $o.durum = 'durduruldu'
        if ($o.acik) { $od = Uygulama-Ofis-Durumu $K; $o.durum = $(if ($od) { $od } else { 'acik' }) }
        $o.adres = [string]$K.uygulama.adres
        $o.kisi = [int]$K.uygulama.kisi
        return $o
    }
    $kk = Kat-Koku-P $K
    $o.kurulu = [IO.File]::Exists((Join-Path $kk 'kadro.json'))
    if (-not $o.kurulu) { $o.durum = 'kurulmadi'; return $o }
    $kapali = Kat-Kapali-P $kk
    $durdur = [IO.File]::Exists((Join-Path $kk 'DURDUR'))
    $o.dongu = Kat-Dongusu-Calisiyor-P $id
    $o.acik = -not $kapali
    $o.durum = $(if ($kapali -and -not $o.dongu -and (Kat-Durduruldu-P $kk)) { 'durduruldu' } elseif ($kapali) { 'kapali' } elseif ($durdur) { 'duraklatildi' } elseif ($o.dongu) { 'acik' } else { 'calismiyor' })
    $kd = $null; try { $kd = Read-JsonCached (Join-Path $kk 'kadro.json') 'staff' } catch {}; $o.kisi = @($kd.uyeler | Where-Object { $_ -and $_.anahtar }).Count
    $yg = Join-Path $kk 'gorevler'
    if ([IO.Directory]::Exists($yg)) {
        foreach ($d in [IO.Directory]::GetDirectories($yg)) {
            $f = Join-Path $d 'durum.json'
            $fi = New-Object IO.FileInfo $f
            if (-not $fi.Exists) { continue }
            $damga = '{0}-{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length
            $c = Kat-Gorev-Onbellek $f $damga
            if ($c.kart_olabilir -and (Bekleyenler-Hazir-mi)) { $o.bekleyen_kart += (Bekleyen-Gorev-Kartlari $c.g $d).Count }
            switch ($c.asama) {
                'bekliyor_kullanici' { $o.bekleyen_soru++ }
                'takildi' { $o.takilan++ }
                'kat_bekliyor' { $o.bekleyen_kat++ }
                default { if ($AktifAsamalar -contains $c.asama -or @('fikir', 'elestiri', 'poc_plan', 'maliyet', 'karar', 'teslim', 'puanlama') -contains $c.asama) { $o.aktif++ } }
            }
        }
    }
    return $o
}
$script:KatOzetOnbellek = @{}
# Kat özeti / bekleyen sayımı için görev kaydı önbelleği (durum.json değişmedikçe yeniden okunmaz)
function Kat-Gorev-Onbellek([string]$Yol, [string]$Damga = '') {
    if (-not $Damga) { $fi = New-Object IO.FileInfo $Yol; if (-not $fi.Exists) { return $null }; $Damga = '{0}-{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length }
    $c = $KatOzetOnbellek[$Yol]
    if (-not $c -or $c.damga -ne $Damga) {
        # E05b: task record through the boundary; a rejected record counts as unreadable until it changes (cached by stamp)
        $g = $null; try { $g = Read-RecordView $Yol 'task' } catch {}
        $c = @{ damga = $Damga; asama = [string](Ozellik $g 'asama'); g = $g; kart_olabilir = (Test-PendingCardPossible $g) }; $KatOzetOnbellek[$Yol] = $c
    }
    return $c
}
# ---------------------------------------------------------------- Bekleyenler kutusu (#0136; kartlar bekleyenler.ps1'de türetilir)
$script:BekleyenlerKomutuVar = $false
function Bekleyenler-Hazir-mi {
    if ($script:BekleyenlerYuklenemedi) { return $false }
    if (-not $script:BekleyenlerKomutuVar) { $script:BekleyenlerKomutuVar = [bool](Get-Command Bekleyen-Gorev-Kartlari -ErrorAction SilentlyContinue) }
    return $script:BekleyenlerKomutuVar
}
# #0222: bekleyenler.ps1 > Bekleyen-Gorev-Karti yalnız bu aşamalarda kart üretir (onay_bekliyor, bekliyor_kullanici, takildi; tamam'da
# yalnız canlıya alma onayı bekleniyorsa). Bu koşul gerekli koşuldur: tutmayan görev için kart / "işleniyor" araması yapılmaz.
# bekleyenler.ps1'de yeni bir kart aşaması eklenirse buraya da eklenmeli (testler\panel-performance.test.ps1 eşdeğerliği sınar).
function Test-PendingCardPossible($G) {
    if (-not $G) { return $false }
    $a = [string](Ozellik $G 'asama')
    if ($a -eq 'onay_bekliyor' -or $a -eq 'bekliyor_kullanici' -or $a -eq 'takildi') { return $true }
    # #0375: card of a stopped programme on its last job (also a cancelled one)
    if (($a -eq 'tamam' -or $a -eq 'iptal' -or $a -eq 'reddedildi') -and [string](Ozellik (Ozellik $G 'programStop') 'state') -ceq 'waiting') { return $true }
    if ($a -eq 'tamam') { $c = Ozellik $G 'canliya_alim'; return [bool]($c -and [string](Ozellik $c 'durum') -eq 'bekliyor') }
    return $false
}
# Bir katın listede görünen kart sayısı (açık + ertelenmiş)
function Kat-Bekleyen-Sayisi($K) {
    if (-not (Bekleyenler-Hazir-mi) -or -not (Kat-Ekip-mi $K)) { return 0 }
    $yg = Join-Path (Kat-Koku-P $K) 'gorevler'
    if (-not [IO.Directory]::Exists($yg)) { return 0 }
    $n = 0
    foreach ($d in [IO.Directory]::GetDirectories($yg)) {
        $c = Kat-Gorev-Onbellek (Join-Path $d 'durum.json')
        if (-not $c -or -not $c.g -or -not $c.kart_olabilir) { continue }
        $n += (Bekleyen-Gorev-Kartlari $c.g $d).Count
    }
    return $n
}
# GET /api/bekleyenler: istenen katın kartları + bina toplamı. Toplama gizli katlar ve (kısıtlı hesapta) izinsiz katlar girmez;
# yanıtta gizli katın kimliği / adı geçmez (gizli kat kendi panelinden sorarsa kartlarındaki kat alanı boş kalır).
function Bekleyenler-Bilgisi {
    if (-not (Bekleyenler-Hazir-mi)) { throw 'HTTP:503:Bekleyenler kutusu şu an yüklenemedi; panel yeniden başlatılmalı.' }
    $kartlar = New-Object Collections.Generic.List[object]
    if (Kat-Ekip-mi $AktifKat) {
        $etiket = [string]$AktifKatId; if ($AktifKat.gizli) { $etiket = '' }
        # Yanıtlanıp döngüyü bekleyen kartlar da "isleniyor" (düğmesiz, listenin sonunda) gelir; sayaçlara girmez
        # #0222: yalnız kart üretebilecek görevler gönderilir (aynı sonuç; kart üretmeyen yüzlerce görev için çağrı yapılmaz)
        $adaylar = New-Object Collections.Generic.List[object]
        foreach ($g in (Gorevleri-Oku)) { if (Test-PendingCardPossible $g) { $adaylar.Add($g) } }
        $kartlar = Bekleyen-Kartlar $adaylar $etiket -IsleniyorDahil
    }
    $sayi = 0
    for ($i = 0; $i -lt $kartlar.Count; $i++) { if ([string]$kartlar[$i].durum -ne 'isleniyor') { $sayi++ } }
    $toplam = 0
    foreach ($k in (Katlar-Listesi)) {
        if ($k.gizli -or -not (Kat-Ekip-mi $k)) { continue }
        if ($IstekKatlari -and $IstekKatlari -notcontains [string]$k.id) { continue }
        $toplam += [int](Kat-Bekleyen-Sayisi $k)
    }
    return [ordered]@{ sayi = $sayi; toplam_bina = $toplam; kartlar = $kartlar }
}
# POST /api/bekleyen-yanit { kart_id, secim: onayla|reddet|yanit|sonra, metin }: yanıt kart dosyasına ve gorev.md'ye yazılır
function Eylem-BekleyenYanit($Veri) {
    if (-not (Bekleyenler-Hazir-mi)) { throw 'HTTP:503:Bekleyenler kutusu şu an yüklenemedi; panel yeniden başlatılmalı.' }
    $kartId = Metin-Alani $Veri 'kart_id' 40 -Zorunlu
    $secim = Metin-Alani $Veri 'secim' 10 -Zorunlu
    $metin = Metin-Alani $Veri 'metin' 8000
    $kaynak = 'panel'; if ($script:IstekUzak) { $kaynak = 'telefon' }
    # Kısıtlı hesap (uzak.json > kat_kisitlari) ofis geneli eylemleri (canlıya alma) yapamaz; kart yolu da bu sınırı delmez
    $kisitli = [bool]$script:IstekKatlari
    # Adımlı kartta "onayla" ile onaylanan adım numaraları (dizi); doğrulama Bekleyen-Yanitla'da (400)
    $adimlar = Ozellik $Veri 'adimlar'
    if ($null -ne $adimlar -and -not ($adimlar -is [Array])) { $adimlar = @($adimlar) }
    if (@($adimlar).Count -gt 20) { throw 'HTTP:400:Geçersiz adım numarası' }
    $r = Bekleyen-Yanitla $kartId $secim $metin $kaynak -CanliyaYasak:$kisitli -Adimlar $adimlar
    Ofis-Kayit "Bekleyenler: kart $kartId yanıtlandı ($secim, $kaynak)"
    return $r
}
function Yazisma-Listesi([string]$Kat = '', [int]$Adet = 30) {
    $kl = Join-Path (Join-Path $KodKok 'sirket') 'yazismalar'
    $l = New-Object Collections.Generic.List[object]
    if (-not [IO.Directory]::Exists($kl)) { return , $l }
    foreach ($f in @([IO.Directory]::GetFiles($kl, '*.json') | Sort-Object -Descending)) {
        if ($l.Count -ge $Adet) { break }
        $y = Read-JsonCached $f
        if (-not $y -or -not $y.id) { continue }
        if ($Kat -and [string]$y.kaynak_kat -ne $Kat -and [string]$y.hedef_kat -ne $Kat) { continue }
        $son = @($y.gecmis | Where-Object { $_ }) | Select-Object -Last 1
        $l.Add([ordered]@{ id = [string]$y.id; tur = [string]$y.tur; durum = [string]$y.durum; baslik = [string]$y.baslik
            kaynak_kat = [string]$y.kaynak_kat; kaynak_ofis = [string]$y.kaynak_ofis; kaynak_gorev = [string]$y.kaynak_gorev
            hedef_kat = [string]$y.hedef_kat; hedef_ofis = [string]$y.hedef_ofis; hedef_gorev = [string]$y.hedef_gorev; hedef_asama = [string]$y.hedef_asama
            gonderen = [string]$y.gonderen; alan = [string]$y.alan; olusturma = $y.olusturma; guncelleme = $y.guncelleme
            son_olay = $(if ($son) { [string]$son.olay } else { '' }); ozet = $(if ($y.sonuc) { [string]$y.sonuc.ozet } else { '' }) })
    }
    return , $l
}
function Yazisma-Ayrinti([string]$Id) {
    if ($Id -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{5,90}$') { throw 'HTTP:400:Geçersiz yazışma' }
    $kl = Join-Path (Join-Path $KodKok 'sirket') 'yazismalar'
    $y = Json-Oku (Join-Path $kl "$Id.json")
    if (-not $y) { throw 'HTTP:404:Yazışma bulunamadı' }
    return $y
}
function Katlar-Bilgisi {
    $l = New-Object Collections.Generic.List[object]
    foreach ($k in (Katlar-Listesi)) { $l.Add((Kat-Ozeti $k)) }
    return [ordered]@{ sirket = (Bina-Bilgisi); zaman = (Get-Date).ToString('o'); uzak = [bool]$script:IstekUzak; katlar = $l; yazismalar = (Yazisma-Listesi '' 20) }
}
# Katı aç: ekip katında DURDUR kaldırılır, döngü çalışmıyorsa başlatılır. Uygulama katında sunucular açıksa mesai açılır,
# durdurulmuşsa kendi başlatıcısı (gizli) mesaiyi de açacak argümanla çalışır (uygulama.ofis_ac_arg)
function Eylem-KatAc($Veri) {
    $id = [string](Ozellik $Veri 'kat'); if (-not $id) { $id = $AktifKatId }
    $k = Kat-Bul-P $id; if (-not $k) { throw 'HTTP:404:Bilinmeyen kat' }
    if (-not (Kat-Ekip-mi $k)) {
        $kk = Uygulama-Koku $k; $b = [string]$k.uygulama.baslat
        if (-not $kk -or -not $b -or -not [IO.File]::Exists((Join-Path $kk $b))) { throw 'HTTP:400:Bu katın başlatıcısı yok' }
        if (Uygulama-Calisiyor $k) {
            if (-not (Uygulama-Ofis-Adresi $k)) { return [ordered]@{ basarili = $true; cikti = "$($k.ad) zaten açık."; hata = '' } }
            Uygulama-Ofis-Eylemi $k 'ac'
            Ofis-Kayit "Uygulama katı açıldı (mesai): $id"
            return [ordered]@{ basarili = $true; cikti = "$($k.ad) açıldı; ekip asansörden geliyor."; hata = '' }
        }
        Gizli-Baslat (Join-Path $kk $b) (([string]$k.uygulama.baslat_arg + ' ' + [string]$k.uygulama.ofis_ac_arg).Trim()) ''
        Ofis-Kayit "Uygulama katı başlatılıyor: $id"
        return [ordered]@{ basarili = $true; cikti = "$($k.ad) açılıyor (sunucuların hazır olması birkaç saniye sürer)."; hata = '' }
    }
    $kk = Kat-Koku-P $k
    if (-not [IO.File]::Exists((Join-Path $kk 'kadro.json'))) { throw 'HTTP:400:Bu kat kurulmamış' }
    $durdur = Join-Path $kk 'DURDUR'
    if ([IO.File]::Exists($durdur)) { Remove-Item -LiteralPath $durdur -Force }
    if (-not (Kat-Dongusu-Calisiyor-P $id)) { Kat-Dongusu-Baslat-P $id }
    Ofis-Kayit "Kat açıldı: $id"
    return [ordered]@{ basarili = $true; cikti = "$($k.ad) açıldı; ekip geliyor."; hata = '' }
}
# Katı kapat (mesai biter): ekip eve gider, kat panelde görünür kalır. Uygulama katında uygulamanın kendi "Ofisi kapat"ı;
# mesai API'si olmayan uygulamada eskisi gibi sunucular durur. Tamamen durdurmak için Eylem-KatDurdur.
function Eylem-KatKapat($Veri) {
    $id = [string](Ozellik $Veri 'kat'); if (-not $id) { $id = $AktifKatId }
    $k = Kat-Bul-P $id; if (-not $k) { throw 'HTTP:404:Bilinmeyen kat' }
    if (-not (Kat-Ekip-mi $k) -and (Uygulama-Ofis-Adresi $k)) {
        if (-not (Uygulama-Calisiyor $k)) { return [ordered]@{ basarili = $true; cikti = "$($k.ad) zaten durdurulmuş."; hata = '' } }
        Uygulama-Ofis-Eylemi $k 'kapat'
        Ofis-Kayit "Uygulama katı kapatıldı (mesai): $id"
        return [ordered]@{ basarili = $true; cikti = "$($k.ad) kapanıyor: süren iş biter, ekip vedalaşıp çıkar; kat görünür kalır."; hata = '' }
    }
    if (-not (Kat-Ekip-mi $k)) {
        $kk = Uygulama-Koku $k; $b = [string]$k.uygulama.durdur
        if (-not $kk -or -not $b -or -not [IO.File]::Exists((Join-Path $kk $b))) { throw 'HTTP:400:Bu katın durdurucusu yok' }
        Gizli-Baslat (Join-Path $kk $b) ([string]$k.uygulama.durdur_arg) ''
        Ofis-Kayit "Uygulama katı kapatılıyor: $id"
        return [ordered]@{ basarili = $true; cikti = "$($k.ad) kapatılıyor."; hata = '' }
    }
    if ($id -eq 'ana') { $eski = $AktifKatId; Kat-Sec 'ana'; try { return (Eylem-OfisKapat) } finally { Kat-Sec $eski } }
    $kk = Kat-Koku-P $k
    $metin = "Ofis kapatıldı (panelden), {0}. Kat yeni iş almaz; açmak için panelde katı aç.`n" -f (Get-Date).ToString('dd.MM.yyyy HH:mm')
    [IO.File]::WriteAllText((Join-Path $kk 'DURDUR'), $metin, (New-Object Text.UTF8Encoding($false)))
    Ofis-Kayit "Kat kapatıldı: $id"
    return [ordered]@{ basarili = $true; cikti = "$($k.ad) kapanıyor: çalışan adımını bitiren çıkar."; hata = '' }
}
# Katı tamamen durdur (her kat için ayrı "Durdur"): uygulama katında sunucular kapanır (kendi durdurucusu); ekip katında DURDUR
# yazılır ve kat döngüsü süren adımıyla birlikte hemen sonlandırılır (adım, kat başlatılınca kaldığı yerden yeniden yapılır).
# Ana kat buradan durdurulmaz (zamanlanmış görevi ve bekçisi var); onun için panelindeki "Ofisi kapat".
function Eylem-KatDurdur($Veri) {
    $id = [string](Ozellik $Veri 'kat'); if (-not $id) { $id = $AktifKatId }
    $k = Kat-Bul-P $id; if (-not $k) { throw 'HTTP:404:Bilinmeyen kat' }
    if (-not (Kat-Ekip-mi $k)) {
        $kk = Uygulama-Koku $k; $b = [string]$k.uygulama.durdur
        if (-not $kk -or -not $b -or -not [IO.File]::Exists((Join-Path $kk $b))) { throw 'HTTP:400:Bu katın durdurucusu yok' }
        Gizli-Baslat (Join-Path $kk $b) ([string]$k.uygulama.durdur_arg) ''
        Ofis-Kayit "Uygulama katı durduruluyor: $id"
        return [ordered]@{ basarili = $true; cikti = "$($k.ad) durduruluyor: sunucuları kapanıyor."; hata = '' }
    }
    if ($id -eq 'ana') { throw 'HTTP:400:Ana kat buradan durdurulmaz; panelindeki "Ofisi kapat" kullanılır.' }
    $kk = Kat-Koku-P $k
    if (-not [IO.File]::Exists((Join-Path $kk 'kadro.json'))) { throw 'HTTP:400:Bu kat kurulmamış' }
    $metin = "Ofis kapatıldı ve durduruldu (panelden), {0}. Döngü ve süren adım durduruldu; başlatmak için panelde katı başlat.`n" -f (Get-Date).ToString('dd.MM.yyyy HH:mm')
    [IO.File]::WriteAllText((Join-Path $kk 'DURDUR'), $metin, (New-Object Text.UTF8Encoding($false)))
    $not = ''
    if (Kat-Dongusu-Calisiyor-P $id) {
        $p = Kat-Dongusu-Pid-P $kk
        if ($p) {
            # Ana döngüdeki ErrorActionPreference=Stop, taskkill'in stderr çıktısını hataya çevirmesin
            $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            try { & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $p /T /F 2>&1 | Out-Null } catch {} finally { $ErrorActionPreference = $eap }
            $not = ' Döngü ve süren adım sonlandırıldı.'
            Ofis-Kayit "Kat döngüsü sonlandırıldı: $id (PID $p)"
        } else { $not = ' Döngü süren adımını bitirince çıkar.' }
    }
    Ofis-Kayit "Kat durduruldu: $id"
    return [ordered]@{ basarili = $true; cikti = "$($k.ad) durduruldu.$not"; hata = '' }
}
$script:SonBinaBekcisi = Get-Date
# Panel açıkken açık katların döngüsü düşerse yeniden başlatır (ana katın zamanlanmış görevi de 10 dakikada bir bakar)
function Bina-Bekcisi-P {
    if (((Get-Date) - $script:SonBinaBekcisi).TotalSeconds -lt 120) { return }
    $script:SonBinaBekcisi = Get-Date
    foreach ($k in (Katlar-Listesi)) {
        $id = [string]$k.id
        if ($id -eq 'ana' -or -not (Kat-Ekip-mi $k)) { continue }
        $kk = Kat-Koku-P $k
        if (-not [IO.File]::Exists((Join-Path $kk 'ayarlar.json')) -or (Kat-Kapali-P $kk)) { continue }
        if (-not (Kat-Dongusu-Calisiyor-P $id)) { try { Kat-Dongusu-Baslat-P $id } catch { Ofis-Kayit "Bina bekçisi: $id başlatılamadı: $($_.Exception.Message)" 'UYARI' } }
    }
}
# ---------------------------------------------------------------- fikir hattı (Innovation Lab katı; tip = yaratici, yaratici.ps1)
$script:YaraticiAsamaRol = @{ yeni = 'fikirci'; fikir = 'fikirci'; elestiri = 'elestirmen'; poc_plan = 'planlamaci'; maliyet = 'maliyet'; karar = 'karar-verici'; teslim = 'karar-verici'; bekleme = 'karar-verici'; puanlama = 'puanlayici' }
$script:YaraticiAsamaAdlari = @{
    yeni = 'Sırada'; fikir = 'Fikir üretiliyor'; elestiri = 'Eleştiriliyor'; poc_plan = 'POC planlanıyor'; maliyet = 'Maliyet hesaplanıyor'
    karar = 'Karar bekliyor'; teslim = 'Teslim hazırlanıyor'; bekleme = 'Ana ofiste uygulanıyor'; puanlama = 'Puanlanıyor'; tamam = 'Puanlandı'; reddedildi = 'Reddedildi'
}
$script:YaraticiMetni = @{
    yeni = 'Konuyu fikir hattına alıyor'; fikir = 'Fikir üretiyor'; elestiri = 'Fikirleri eleştiriyor'; poc_plan = 'POC planı yazıyor'; maliyet = 'Maliyet hesaplıyor'
    karar = 'Karar veriyor'; teslim = 'Teslim paketi hazırlıyor'; bekleme = 'Ana ofisi izliyor'; puanlama = 'Çıktıyı puanlıyor'
}
$script:YaraticiFaaliyet = @{ yeni = 'fikir'; fikir = 'fikir'; elestiri = 'elestiri'; poc_plan = 'poc_plan'; maliyet = 'maliyet'; karar = 'karar'; teslim = 'teslim'; bekleme = 'bekleme'; puanlama = 'puanlama' }
function Yaratici-Katinda-mi($Kadro) { return [bool](Kadro-Bul $Kadro 'fikirci') }
function Yaratici-Ayar-Oku($A) {
    $s = [ordered]@{ revizyon_siniri = 3; ana_ofis_yolu = ''; varsayilan_proje = '' }
    if ($A) {
        foreach ($ad in @('revizyon_siniri', 'ana_ofis_yolu', 'varsayilan_proje')) { $v = Ozellik $A $ad; if ($null -ne $v) { $s[$ad] = $v } }
        $y = Ozellik $A 'yaratici'
        if ($y) { foreach ($ad in @('revizyon_siniri', 'ana_ofis_yolu', 'varsayilan_proje')) { $v = Ozellik $y $ad; if ($null -ne $v) { $s[$ad] = $v } } }
    }
    $s.revizyon_siniri = [Math]::Max(0, [Math]::Min(3, [int]$s.revizyon_siniri))
    $s.ana_ofis_yolu = ([string]$s.ana_ofis_yolu).Trim()
    if (-not $s.ana_ofis_yolu -and $AktifKatId -ne 'ana') { $s.ana_ofis_yolu = $KodKok }
    return [pscustomobject]$s
}
function Ana-Kok($A, $G) {
    $yol = ''
    if ($G -and (Ozellik $G 'ana_ofis')) { $yol = [string](Ozellik $G 'ana_ofis') }
    else { $yol = (Yaratici-Ayar-Oku $A).ana_ofis_yolu }
    if (-not $yol) { return '' }
    if (-not [IO.Path]::IsPathRooted($yol)) { $yol = Join-Path $Kok $yol }
    return $yol
}
$script:AnaAsamaOnbellek = @{}
function Yaratici-Ana-Asama($G) {
    $a = [string](Ozellik $G 'ana_asama')
    $id = [string](Ozellik $G 'ana_gorev_id')
    if (-not $id -or $id -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,119}$' -or @('bekleme', 'puanlama') -notcontains [string]$G.asama) { return $a }
    $kok = Ana-Kok $null $G
    if (-not $kok) { return $a }
    $f = Join-Path (Join-Path (Join-Path $kok 'gorevler') $id) 'durum.json'
    try {
        $fi = New-Object IO.FileInfo $f
        if (-not $fi.Exists) { return $a }
        $o = $AnaAsamaOnbellek[$f]
        if ($o -and $o.damga -eq $fi.LastWriteTimeUtc.Ticks) { return $o.asama }
        $j = Read-RecordView $f 'task'
        if ($j -and $j.asama) { $AnaAsamaOnbellek[$f] = @{ damga = $fi.LastWriteTimeUtc.Ticks; asama = [string]$j.asama }; return [string]$j.asama }
    } catch {}
    return $a
}
function Ana-Ofis($A) {
    $s = [ordered]@{ yapilandirildi = $false; bagli = $false; canli = $false; kapali = $false; durum = ''; panel = '' }
    $kok = Ana-Kok $A $null
    if (-not $kok) { return $s }
    $s.yapilandirildi = $true
    if (-not [IO.File]::Exists((Join-Path $kok 'gorev-ekle.ps1'))) { return $s }
    $s.bagli = $true
    $k = Json-Oku (Join-Path $kok 'durum\kalp.json')
    if ($k) { try { $s.canli = (((Get-Date) - [datetime]$k.zaman).TotalMinutes -lt 15) -and [string]$k.durum -ne 'durdu'; $s.durum = [string]$k.durum } catch {} }
    $s.kapali = [IO.File]::Exists((Join-Path $kok 'DURDUR'))
    $s.panel = '/#kat=ana'
    return $s
}
function Ofis-Durumu($A, [bool]$Durdur) {
    $kapali = Kat-Kapali-P $Kok
    return [ordered]@{ acik = (-not $kapali -and -not $Durdur); niyet = (-not $kapali); mesai = $true; calisma_saatleri = [string]$A.dongu.calisma_saatleri }
}
function Eylem-KonuEkle($Veri) {
    $konu = Metin-Alani $Veri 'konu' 500 -Zorunlu
    $alan = Metin-Alani $Veri 'alan' 60
    $proje = Metin-Alani $Veri 'proje' 400
    $oncelik = [int](Ozellik $Veri 'oncelik')
    if ($oncelik -lt 1 -or $oncelik -gt 3) { $oncelik = 2 }
    $a = @('-Konu', (Ps-Tirnak $konu))
    if ($alan) { $a += '-Alan'; $a += (Ps-Tirnak $alan) }
    if ($proje) { $a += '-Proje'; $a += (Ps-Tirnak $proje) }
    $a += '-Oncelik'; $a += [string]$oncelik
    $r = Betik-Calistir 'proje-ekle.ps1' ($a -join ' ')
    $m = [regex]::Match([string]$r.cikti, 'Konu eklendi: (\S+)')
    if ($m.Success) { $r['id'] = $m.Groups[1].Value; $r['cikti'] = "Konu fikir hattına eklendi: #$(($m.Groups[1].Value -split '-')[0])" }
    if ($r.basarili -and [bool](Ozellik $Veri 'ofisi_ac') -and (Kat-Kapali-P $Kok)) { [void](Eylem-KatAc ([pscustomobject]@{ kat = $AktifKatId })) }
    return $r
}
$script:SunucuDosyasi = Join-Path $OfisKok 'sunucu.json'
$script:KayitDosyasi = Join-Path $OfisKok 'ofis.log'
# #0222: 500 ms'den uzun süren istekler (yalnız zaman, yöntem, arındırılmış yol ve süre) ofis.log'un yanındaki bu dosyaya yazılır;
# 256 KB'ta .old'a döner. AIEKIP_SLOW_REQUEST_MS (yalnız testler için) eşiği düşürebilir; ayar anahtarı değildir.
$script:SlowRequestLog = Join-Path $OfisKok 'panel-slow-requests.log'
$script:SlowRequestMs = 500
$esikOrtam = 0
if ([int]::TryParse([string]$env:AIEKIP_SLOW_REQUEST_MS, [ref]$esikOrtam) -and $esikOrtam -ge 1 -and $esikOrtam -lt 500) { $script:SlowRequestMs = $esikOrtam }
# #0297 backpressure: per-write socket send timeout and whole-response limit. AIEKIP_RESPONSE_SEND_TIMEOUT_MS (tests only, 200-15000)
# can only shorten the per-write timeout; it is not a settings key.
$script:ResponseSendTimeoutMs = 15000
$script:ResponseTotalTimeoutMs = 120000
$gondermeOrtam = 0
if ([int]::TryParse([string]$env:AIEKIP_RESPONSE_SEND_TIMEOUT_MS, [ref]$gondermeOrtam) -and $gondermeOrtam -ge 200 -and $gondermeOrtam -lt 15000) { $script:ResponseSendTimeoutMs = $gondermeOrtam }
$script:PanelDosyasi = Join-Path $OfisKok 'panel.html'
$script:PsExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script:Konsolda = [bool]$Konsol

# Claude masaüstü uygulamasından devralınmış olabilecek değişkenler alt süreçlere geçmesin
$adlar = @(Get-ChildItem env: | Where-Object { $_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { $_.Name })
foreach ($a in $adlar) { Remove-Item -LiteralPath "env:$a" -ErrorAction SilentlyContinue }
# Panelin git okumaları dizin kilidi almasın (döngünün "git add" adımıyla çakışmasın)
$env:GIT_OPTIONAL_LOCKS = '0'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$script:AktifAsamalar = @('yeni', 'analiz', 'kesif', 'plan', 'gelistirme', 'kontrol', 'test', 'denetim', 'kabul', 'tamamla', 'yardim', 'canliya_al')
$script:AsamaAdlari = @{
    yeni = 'Sırada'; analiz = 'Gereksinimler netleşiyor'; kesif = 'Kod tabanı taranıyor'; plan = 'Planlanıyor'; gelistirme = 'Geliştiriliyor'
    kontrol = 'Kontrol ediliyor'; test = 'Test ediliyor'; denetim = 'Denetleniyor'; kabul = 'Engineering Manager onayında'; tamamla = 'Commit ediliyor'; tamam = 'Tamamlandı'
    takildi = 'Takıldı'; bekliyor_kullanici = 'Yanıtını bekliyor'; onay_bekliyor = 'Onayını bekliyor'; iptal = 'İptal'
    yardim = 'Engineering Managerʼda (yardım isteği)'; yardim_bekliyor = 'Ekipten yardım bekliyor'
    kat_bekliyor = 'Başka katta yapılıyor (Comms)'; reddedildi = 'Reddedildi'; canliya_al = 'Canlıya alınıyor'
}
# "İş ver" ile gelen, Engineering Managerʼın henüz yönlendirmediği işler (tip = genel; bkz. yonlendirme.ps1)
$script:GenelAsamaAdlari = @{ yeni = 'Engineering Managerʼda'; plan = 'Engineering Managerʼda' }
# kadro.json yoksa ya da bozuksa kullanılacak en küçük kadro (rol anahtarı "lider" = Engineering Manager)
$script:VarsayilanKadro = @(
    [pscustomobject]@{ anahtar = 'lider'; ad = 'Engineering Manager'; departman = 'Teknik koordinasyon'; yerlesik = $true }
    [pscustomobject]@{ anahtar = 'gelistirici'; ad = 'Full-Stack Developer'; departman = 'Yazılım'; yerlesik = $true }
    [pscustomobject]@{ anahtar = 'denetci'; ad = 'Code Reviewer'; departman = 'Yazılım'; yerlesik = $true }
    [pscustomobject]@{ anahtar = 'sistem'; ad = 'System Administrator'; departman = 'Altyapı ve güvenlik'; yerlesik = $true }
    [pscustomobject]@{ anahtar = 'ag'; ad = 'Network Engineer'; departman = 'Altyapı ve güvenlik'; yerlesik = $true }
)
function Kadro-Listesi {
    # E05b: staff through the record boundary (legacy view: uyeler / anahtar); boundary failures propagate
    $k = Read-JsonCached (Join-Path $Kok 'kadro.json') 'staff'
    $l = @()
    if ($k) { $l = @($k.uyeler | Where-Object { $_ -and $_.anahtar }) }
    if ($l.Count -eq 0) { $l = $VarsayilanKadro }
    $l = @(Manifest-Uyeleri-Birlestir $l)
    return , $l
}
function Kadro-Bul($Liste, [string]$Anahtar) { foreach ($u in $Liste) { if ([string]$u.anahtar -eq $Anahtar) { return $u } }; return $null }
# Yazılım akışı (planlama.ps1): analiz = Product Manager, kesif = Codebase Explorer, test = QA Engineer
$script:AsamaRol = @{ canliya_al = 'lider'; yeni = 'lider'; analiz = 'urun'; kesif = 'kasif'; plan = 'lider'; gelistirme = 'gelistirici'; kontrol = 'denetci'; test = 'tester'; denetim = 'denetci'; kabul = 'lider'; tamamla = 'lider' }
$script:AsamaFaaliyet = @{ canliya_al = 'kabul'; yeni = 'plan'; analiz = 'analiz'; kesif = 'kesif'; plan = 'plan'; gelistirme = 'gelistirme'; kontrol = 'kontrol'; test = 'test'; denetim = 'denetim'; kabul = 'kabul'; tamamla = 'kabul' }
$script:AsamaMetni = @{
    yeni = 'Çalışma dalını hazırlıyor'; analiz = 'Talebi netleştiriyor, kabul ölçütlerini yazıyor'; kesif = 'Kod tabanını tarıyor'
    plan = 'Plan yazıyor, işi dağıtıyor'; gelistirme = 'Kodu yazıyor'
    kontrol = 'Testleri ve taramaları çalıştırıyor'; test = 'Birim / entegrasyon testi yazıp koşturuyor'; denetim = 'Kodu inceliyor'
    kabul = 'Son kararı veriyor'; tamamla = 'Onayları denetleyip commit ediyor'; canliya_al = 'Değişikliği ofise uygulayıp doğruluyor'
}
# Sunucu / kurulum talepleri (tip = altyapi): aynı aşama adları, farklı roller ve metinler (bkz. altyapi.ps1)
$script:AltyapiFaaliyet = @{ yeni = 'kesif'; plan = 'plan'; gelistirme = 'uygulama'; kontrol = 'kontrol'; denetim = 'dogrulama'; kabul = 'kabul'; tamamla = 'kabul' }
$script:AltyapiMetni = @{
    yeni = 'VM ve ağ durumunu tarıyor'; plan = 'Talebi planlıyor'; gelistirme = 'Sunucuda çalışıyor'
    kontrol = 'Doğrulama komutlarını çalıştırıyor'; denetim = 'Bağımsız doğruluyor'; kabul = 'Son kararı veriyor'; tamamla = 'Talebi kapatıyor'
}
$script:AltyapiAsamaAdlari = @{ yeni = 'Sırada'; gelistirme = 'Uygulanıyor'; denetim = 'Doğrulanıyor'; tamamla = 'Kapatılıyor' }
# Uzman işleri (tip = uzman; bkz. uzman.ps1): sorumlu ve inceleyen kadrodan seçilir
$script:UzmanFaaliyet = @{ yeni = 'plan'; plan = 'plan'; gelistirme = 'calisma'; kontrol = 'kontrol'; denetim = 'inceleme'; kabul = 'kabul'; tamamla = 'kabul' }
$script:UzmanMetni = @{
    yeni = 'İşi hazırlıyor'; plan = 'İşi planlıyor'; gelistirme = 'Çalışıyor'
    kontrol = 'Teslimleri kontrol ediyor'; denetim = 'İnceliyor'; kabul = 'Son kararı veriyor'; tamamla = 'İşi kapatıyor'
}
$script:UzmanAsamaAdlari = @{ gelistirme = 'Çalışılıyor'; denetim = 'İnceleniyor'; tamamla = 'Kapatılıyor' }
# Kalp atışındaki adım etiketi -> görev aşaması
$script:EtiketAsama = @{ uygulama = 'gelistirme'; dogrulama = 'denetim'; calisma = 'gelistirme'; inceleme = 'denetim'; ise_alim = 'plan'; danisman = 'gelistirme'
    fikirci = 'fikir'; elestirmen = 'elestiri'; planlamaci = 'poc_plan'; maliyet = 'maliyet'; 'karar-verici' = 'karar'; teslim = 'teslim'; puanlayici = 'puanlama' }
# Outsource Consultant işleri (tip = danisman; danisman.ps1): her aşama danışmanda
$script:DanismanAsamaAdlari = @{ yeni = 'Danışmana veriliyor'; gelistirme = 'Danışmanda'; kontrol = 'Kontrol ediliyor'; tamamla = 'Kapatılıyor' }
$script:DanismanMetni = @{ yeni = 'Çalışma klasörünü hazırlıyor'; gelistirme = 'Terminalde işi baştan sona yapıyor'; kontrol = 'Sonucu otomatik kontrolden geçiriyor'; tamamla = 'Sonucu teslim ediyor' }
function Gorev-Tipi($G) {
    $t = [string](Ozellik $G 'tip')
    if ($t -eq 'altyapi' -or $t -eq 'uzman' -or $t -eq 'genel' -or $t -eq 'danisman' -or $t -eq 'yaratici') { return $t }
    return 'yazilim'
}
function Altyapi-Mi($G) { return ((Gorev-Tipi $G) -eq 'altyapi') }
# Kullanıcının "Devral" komutu: bu işte o rolün işini başka bir çalışan yapar (görevde devralan = { rol: çalışan }; komut.ps1)
function Gorev-Rolu($G, [string]$Etiket = '') {
    $r = Gorev-Rolu-Ham $G $Etiket
    if (-not $r -or $Etiket -eq 'ise_alim' -or $Etiket -match '^(inceleme|birlikte)-') { return $r }
    $d = Ozellik $G 'devralan'
    if ($d) { $k = [string](Ozellik $d $r); if ($k) { return $k } }
    return $r
}
# Kalp atışındaki "etiket (araç/model)" -> o anki ajan adımının etiketi ve aracı (adım görevin aşamasına uymuyorsa boş)
function Kalp-Etiketi([string]$Adim, $G) {
    $e = ''; $arac = ''
    if ($G -and $Adim -match '^(\S+) \((.+)\)$') {
        $e = $Matches[1]; $kimlik = $Matches[2]
        $x = $e
        if ($x -match '^inceleme-') { $x = 'denetim' }
        if ($x -match '^birlikte-') { $x = 'yardim' }   # yardımcı, yardım isteyen işin içinde hemen çalışıyor
        if ($x -match '^kat-') { $x = [string]$G.asama }   # Comms başka kata yazışıyor (iletisim.ps1)
        if ($x -eq 'yonlendirme') { $x = [string]$G.asama }   # Engineering Managerʼın "İş ver" yönlendirmesi (yeni ya da plan)
        if ($EtiketAsama.ContainsKey($x)) { $x = $EtiketAsama[$x] }
        if ($x -eq [string]$G.asama) { $arac = $kimlik } else { $e = '' }
    }
    return @{ etiket = $e; arac = $arac }
}
# Panelden komutla açılan paralel hatlar (paralel.ps1 > durum\paralel\<no>.json); süreci ölmüş kayıtlar atlanır
function Paralel-Hatlari-Oku($Gorevler, $BostaDurumlari) {
    $l = New-Object Collections.Generic.List[object]
    $kl = Join-Path $YolDurum 'paralel'
    if (-not [IO.Directory]::Exists($kl)) { return , $l }
    foreach ($f in [IO.Directory]::GetFiles($kl, '*.json')) {
        $h = Json-Oku $f
        if (-not $h) { continue }
        $pidNo = [int](Ozellik $h 'pid')
        $canli = $false
        if ($pidNo -gt 0) { $canli = [bool](Get-Process -Id $pidNo -ErrorAction SilentlyContinue) }
        $z = Tarih (Ozellik $h 'zaman')
        if (-not $canli -and -not ($z -and ((Get-Date) - $z).TotalSeconds -lt 20)) { continue }
        $g = $null; $hid = [string](Ozellik $h 'gorev')
        foreach ($x in $Gorevler) { if ([string]$x.id -eq $hid) { $g = $x; break } }
        if (-not $g) { continue }
        $durum = [string](Ozellik $h 'durum')
        $hCalisiyor = ($AktifAsamalar -contains [string]$g.asama) -and ($BostaDurumlari -notcontains $durum)
        $ke = @{ etiket = ''; arac = '' }; if ($hCalisiyor) { $ke = Kalp-Etiketi ([string](Ozellik $h 'adim')) $g }
        $l.Add([ordered]@{ gorev = $hid; kim = [string](Ozellik $h 'kim'); emir = [string](Ozellik $h 'emir'); baslangic = (Ozellik $h 'baslangic')
            zaman = (Ozellik $h 'zaman'); durum = $durum; adim_sayisi = [int](Ozellik $h 'adim_sayisi'); pid = $pidNo
            g = $g; etiket = $ke.etiket; arac = $ke.arac; calisiyor = [bool]$hCalisiyor; paralel = $true })
    }
    return , $l
}
function Gorev-Rolu-Ham($G, [string]$Etiket = '') {
    # Görevin şu anki aşamasını hangi rol yürütüyor (kalp atışındaki etiket önceliklidir: işe alım, ek inceleme)
    if ($Etiket -eq 'ise_alim') { return 'ik' }
    if ($Etiket -match '^inceleme-(.+)$') { return $Matches[1] }
    if ($Etiket -match '^birlikte-(.+)$') { return $Matches[1] }
    if ($Etiket -match '^kat-') { return 'iletisim' }   # katlar arası yazışma (Comms)
    $asama = [string]$G.asama
    $tip = Gorev-Tipi $G
    if ($asama -eq 'kat_bekliyor') { return 'iletisim' }
    if ($tip -eq 'yaratici') { if ($YaraticiAsamaRol.ContainsKey($asama)) { return $YaraticiAsamaRol[$asama] }; return 'lider' }
    if ($asama -eq 'analiz') { return 'urun' }   # Product Manager ("İş ver" ve yazılım işleri)
    if ($tip -eq 'danisman') { return 'danisman' }   # Outsource Consultant
    if ($tip -eq 'genel' -or $asama -eq 'yardim') { return 'lider' }
    if ($tip -eq 'altyapi') {
        $sorumlu = [string](Ozellik $G 'sorumlu'); if ($sorumlu -ne 'ag') { $sorumlu = 'sistem' }
        $destek = [string](Ozellik $G 'destek'); if ($destek -ne 'ag' -and $destek -ne 'sistem') { $destek = '' }
        if ($asama -eq 'gelistirme') { return $sorumlu }
        if ($asama -eq 'denetim' -or $asama -eq 'kontrol') { if ($destek) { return $destek }; return $sorumlu }
        return 'lider'
    }
    if ($tip -eq 'uzman') {
        $sorumlu = [string](Ozellik $G 'sorumlu'); if (-not $sorumlu) { $sorumlu = 'lider' }
        $inceleyen = [string](Ozellik $G 'inceleyen'); if ($inceleyen -eq 'yok') { $inceleyen = '' }
        if ($asama -eq 'gelistirme') { return $sorumlu }
        if ($asama -eq 'denetim') { if ($inceleyen) { return $inceleyen }; return 'lider' }
        if ($asama -eq 'kontrol') { if ($inceleyen) { return $inceleyen }; return $sorumlu }
        return 'lider'
    }
    if ($asama -eq 'gelistirme') {
        # Bölünmüş geliştirmede sıradaki parçanın geliştiricisi (Backend / Frontend Developer…)
        foreach ($p in @(Ozellik $G 'gelistirme_isleri')) { if ($p -and [string](Ozellik $p 'rol') -and [string](Ozellik $p 'durum') -ne 'tamam') { return [string]$p.rol } }
    }
    if ($asama -eq 'kontrol' -and (Ozellik $G 'qa_testi') -eq $true) { return 'tester' }
    return $AsamaRol[$asama]
}
function Asama-Adi-Bul($G) {
    $asama = [string]$G.asama
    $tip = Gorev-Tipi $G
    if ($tip -eq 'altyapi' -and $AltyapiAsamaAdlari.ContainsKey($asama)) { return $AltyapiAsamaAdlari[$asama] }
    if ($tip -eq 'uzman' -and $UzmanAsamaAdlari.ContainsKey($asama)) { return $UzmanAsamaAdlari[$asama] }
    if ($tip -eq 'danisman' -and $DanismanAsamaAdlari.ContainsKey($asama)) { return $DanismanAsamaAdlari[$asama] }
    if ($tip -eq 'yaratici' -and $YaraticiAsamaAdlari.ContainsKey($asama)) {
        if ($asama -eq 'bekleme' -and [string](Ozellik $G 'teslim_turu') -eq 'yerel') { return 'Uygulama çıktısı bekleniyor (yerel teslim)' }
        if ($asama -eq 'bekleme' -and (Ozellik $G 'ana_takildi')) { return 'Ana ofiste takıldı (bekleniyor)' }
        return $YaraticiAsamaAdlari[$asama]
    }
    if ($tip -eq 'genel' -and $GenelAsamaAdlari.ContainsKey($asama)) { return $GenelAsamaAdlari[$asama] }
    if ($AsamaAdlari.ContainsKey($asama)) { return $AsamaAdlari[$asama] }
    return $asama
}

# ---------------------------------------------------------------- token / bağlam kullanımı
# Döngü (ortak.ps1 > Kullanim-Kaydet) her ajan çağrısını durum\kullanim\kullanim-yyyyMM.jsonl'a ekler. Panel dosyaları
# artımlı okur (yalnızca yeni eklenen satırlar çözülür) ve özetler: rol, araç, gün/saat, görev.
$script:YolKullanim = Join-Path $YolDurum 'kullanim'
$script:KullanimOnbellek = @{}
Add-Type -AssemblyName System.Web.Extensions
$script:JsCozucu = New-Object Web.Script.Serialization.JavaScriptSerializer
$script:JsCozucu.MaxJsonLength = 16MB
function Kullanim-Dosyasi-Oku([string]$Yol) {
    $fi = New-Object IO.FileInfo $Yol
    if (-not $fi.Exists) { return , (New-Object Collections.Generic.List[object]) }
    $o = $KullanimOnbellek[$Yol]
    if (-not $o -or $fi.Length -lt $o.uzunluk) { $o = @{ uzunluk = [long]0; kayitlar = (New-Object Collections.Generic.List[object]) }; $KullanimOnbellek[$Yol] = $o }
    if ($fi.Length -gt $o.uzunluk) {
        $fs = Paylasimli-Ac $Yol
        try {
            [void]$fs.Seek($o.uzunluk, [IO.SeekOrigin]::Begin)
            $b = New-Object byte[] ([int]($fs.Length - $o.uzunluk))
            $n = $fs.Read($b, 0, $b.Length)
        } finally { $fs.Dispose() }
        $metin = $Utf8.GetString($b, 0, $n)
        $son = $metin.LastIndexOf("`n")
        if ($son -ge 0) {
            $tam = $metin.Substring(0, $son + 1)
            foreach ($s in $tam.Split("`n")) {
                $t = $s.Trim(); if (-not $t) { continue }
                try {
                    $r = $JsCozucu.DeserializeObject($t)
                    $r['_z'] = [datetime]$r['zaman']
                    $o.kayitlar.Add($r)
                } catch {}
            }
            $o.uzunluk += $Utf8.GetByteCount($tam)
        }
    }
    return , $o.kayitlar
}
function Kullanim-Kayitlari([datetime]$Bas) {
    $l = New-Object Collections.Generic.List[object]
    $simdi = Get-Date
    $ay = New-Object DateTime ($Bas.Year, $Bas.Month, 1)
    while ($ay -le $simdi) {
        $kayitlar = Kullanim-Dosyasi-Oku (Join-Path $YolKullanim ('kullanim-{0}.jsonl' -f $ay.ToString('yyyyMM')))
        # Kayıtlar kabaca zaman sırasında: sondan başa tara, başlangıçtan bir gün öncesine inince dur
        $sinir = $Bas.AddDays(-1)
        for ($i = $kayitlar.Count - 1; $i -ge 0; $i--) {
            $r = $kayitlar[$i]
            if ($r['_z'] -ge $Bas) { $l.Add($r) } elseif ($r['_z'] -lt $sinir) { break }
        }
        $ay = $ay.AddMonths(1)
    }
    $l.Reverse()
    return , $l
}
function Sayi-Al($R, [string]$Ad) { $v = $R[$Ad]; if ($null -eq $v) { return [long]0 }; try { return [long]$v } catch { return [long]0 } }
function Kullanim-Bugun-Rol {
    $h = @{}
    foreach ($r in (Kullanim-Kayitlari (Get-Date).Date)) {
        $rol = [string]$r['rol']
        if (-not $h.ContainsKey($rol)) { $h[$rol] = @{ cagri = 0; toplam = [long]0 } }
        $h[$rol].cagri++; $h[$rol].toplam += (Sayi-Al $r 'toplam')
    }
    return $h
}
function Kullanim-Ozeti([int]$Gun) {
    if (@(1, 7, 30) -notcontains $Gun) { $Gun = 7 }
    $simdi = Get-Date
    $bas = $simdi.Date.AddDays(1 - $Gun)
    $kayitlar = Kullanim-Kayitlari $bas
    $kadro = Kadro-Listesi
    $ozet = [ordered]@{ cagri = 0; basarisiz = 0; toplam = [long]0; giris = [long]0; onbellek_okuma = [long]0; onbellek_yazma = [long]0; cikis = [long]0
        sure_sn = [long]0; maliyet_usd = [double]0; tepe_yuzde = [double]0; tepe_rol = ''; olcumsuz = 0; gecmis = 0 }
    $araclar = @{}
    $roller = @{}
    $seri = [ordered]@{}
    if ($Gun -eq 1) { for ($h = 0; $h -lt 24; $h++) { $seri['{0:D2}' -f $h] = @{ claude = [long]0; codex = [long]0; diger = [long]0; cagri = 0 } } }
    else { for ($d = 0; $d -lt $Gun; $d++) { $seri[$bas.AddDays($d).ToString('yyyy-MM-dd')] = @{ claude = [long]0; codex = [long]0; diger = [long]0; cagri = 0 } } }
    $gorevler = @{}
    foreach ($r in $kayitlar) {
        $arac = [string]$r['arac']; $ak = 'diger'; if ($arac -eq 'claude' -or $arac -eq 'codex') { $ak = $arac }
        $tok = Sayi-Al $r 'toplam'
        $ok = [bool]$r['basarili']
        $sure = Sayi-Al $r 'sure_sn'
        $tepe = Sayi-Al $r 'baglam_tepe'; $pencere = Sayi-Al $r 'baglam_pencere'
        $yuzde = -1.0; if ($tepe -gt 0 -and $pencere -gt 0) { $yuzde = [Math]::Round(100.0 * $tepe / $pencere, 1) }
        $ozet.cagri++; if (-not $ok) { $ozet.basarisiz++ }
        $ozet.toplam += $tok; $ozet.giris += (Sayi-Al $r 'giris'); $ozet.onbellek_okuma += (Sayi-Al $r 'onbellek_okuma')
        $ozet.onbellek_yazma += (Sayi-Al $r 'onbellek_yazma'); $ozet.cikis += (Sayi-Al $r 'cikis'); $ozet.sure_sn += $sure
        if ($r['maliyet_usd']) { $ozet.maliyet_usd += [double]$r['maliyet_usd'] }
        if ($tok -le 0) { $ozet.olcumsuz++ }
        if ([string]$r['kaynak'] -eq 'gecmis') { $ozet.gecmis++ }
        if (-not $araclar.ContainsKey($ak)) { $araclar[$ak] = @{ cagri = 0; toplam = [long]0 } }
        $araclar[$ak].cagri++; $araclar[$ak].toplam += $tok
        $rol = [string]$r['rol']; if (-not $rol) { $rol = '?' }
        if (-not $roller.ContainsKey($rol)) {
            $roller[$rol] = @{ cagri = 0; basarisiz = 0; sohbet = 0; sure_sn = [long]0; giris = [long]0; onbellek_okuma = [long]0; onbellek_yazma = [long]0; cikis = [long]0
                toplam = [long]0; claude = [long]0; codex = [long]0; diger = [long]0; tepe_yuzde = [double]-1; yuzde_top = [double]0; yuzde_adet = 0; tepe_token = [long]0
                son = $null; modeller = @{} }
        }
        $o = $roller[$rol]
        $o.cagri++; if (-not $ok) { $o.basarisiz++ }; if ([string]$r['etiket'] -like 'sohbet*') { $o.sohbet++ }
        $o.sure_sn += $sure; $o.giris += (Sayi-Al $r 'giris'); $o.onbellek_okuma += (Sayi-Al $r 'onbellek_okuma'); $o.onbellek_yazma += (Sayi-Al $r 'onbellek_yazma')
        $o.cikis += (Sayi-Al $r 'cikis'); $o.toplam += $tok; $o[$ak] += $tok
        if ($yuzde -ge 0) { $o.yuzde_top += $yuzde; $o.yuzde_adet++; if ($yuzde -gt $o.tepe_yuzde) { $o.tepe_yuzde = $yuzde } }
        if ($tepe -gt $o.tepe_token) { $o.tepe_token = $tepe }
        if ($yuzde -gt $ozet.tepe_yuzde) { $ozet.tepe_yuzde = $yuzde; $ozet.tepe_rol = $rol }
        $o.son = $r['_z']
        $o.modeller[('{0}/{1}' -f $arac, $r['model'])] = $true
        $k = $(if ($Gun -eq 1) { $r['_z'].ToString('HH') } else { $r['_z'].ToString('yyyy-MM-dd') })
        if ($seri.Contains($k)) { $seri[$k][$ak] += $tok; $seri[$k].cagri++ }
        $gid = [string]$r['gorev']
        if ($gid) { if (-not $gorevler.ContainsKey($gid)) { $gorevler[$gid] = @{ toplam = [long]0; cagri = 0 } }; $gorevler[$gid].toplam += $tok; $gorevler[$gid].cagri++ }
    }
    $rolListe = New-Object Collections.Generic.List[object]
    foreach ($a in $roller.Keys) {
        $o = $roller[$a]
        $uye = Kadro-Bul $kadro $a
        $ad = $a; if ($uye) { $ad = [string]$uye.ad } elseif ($a -eq 'lider') { $ad = 'Engineering Manager' }
        $rolListe.Add([ordered]@{
            anahtar = $a; ad = $ad; renk = [string](Ozellik $uye 'renk'); renk_koyu = [string](Ozellik $uye 'renk_koyu')
            cagri = $o.cagri; basarisiz = $o.basarisiz; sohbet = $o.sohbet; sure_sn = $o.sure_sn
            giris = $o.giris; onbellek_okuma = $o.onbellek_okuma; onbellek_yazma = $o.onbellek_yazma; cikis = $o.cikis; toplam = $o.toplam
            claude = $o.claude; codex = $o.codex; diger = $o.diger
            tepe_yuzde = $(if ($o.tepe_yuzde -ge 0) { $o.tepe_yuzde } else { $null })
            ort_yuzde = $(if ($o.yuzde_adet) { [Math]::Round($o.yuzde_top / $o.yuzde_adet, 1) } else { $null })
            tepe_token = $o.tepe_token; son = $(if ($o.son) { $o.son.ToString('o') } else { $null }); modeller = @($o.modeller.Keys | Sort-Object)
        })
    }
    $rolSirali = @($rolListe | Sort-Object { [long]$_.toplam } -Descending)
    $seriListe = New-Object Collections.Generic.List[object]
    foreach ($k in $seri.Keys) { $seriListe.Add([ordered]@{ anahtar = $k; claude = $seri[$k].claude; codex = $seri[$k].codex; diger = $seri[$k].diger; cagri = $seri[$k].cagri }) }
    $basliklar = @{}; foreach ($g in (Gorevleri-Oku)) { $basliklar[[string]$g.id] = [string]$g.baslik }
    $gorevListe = @($gorevler.Keys | Sort-Object { [long]$gorevler[$_].toplam } -Descending | Select-Object -First 8 | ForEach-Object {
        [ordered]@{ id = $_; baslik = $basliklar[$_]; toplam = $gorevler[$_].toplam; cagri = $gorevler[$_].cagri } })
    $son = New-Object Collections.Generic.List[object]
    for ($i = $kayitlar.Count - 1; $i -ge 0 -and $son.Count -lt 12; $i--) {
        $r = $kayitlar[$i]
        $p = Sayi-Al $r 'baglam_pencere'; $t = Sayi-Al $r 'baglam_tepe'
        $son.Add([ordered]@{ zaman = $r['_z'].ToString('o'); rol = [string]$r['rol']; etiket = [string]$r['etiket']; gorev = [string]$r['gorev']
            arac = ('{0}/{1}' -f $r['arac'], $r['model']); toplam = (Sayi-Al $r 'toplam'); sure_sn = (Sayi-Al $r 'sure_sn'); basarili = [bool]$r['basarili']
            yuzde = $(if ($t -gt 0 -and $p -gt 0) { [Math]::Round(100.0 * $t / $p, 1) } else { $null }); hata = [string]$r['hata'] })
    }
    # Araç hakları: Claude için günlük çağrı sınırı + (varsa güncel) kullanım kartı; Codex için oturum dosyasındaki yüzdeler
    $ayar = Kat-Ayar-Oku
    $sayac = Sayac-Bugun
    $claude = [ordered]@{ bugun = [int](Ozellik $sayac 'claude'); sinir = [int](Ozellik $ayar.gunluk_sinir 'claude'); kalan_yuzde = $null; guncelleme = $null }
    if ($ayar -and $ayar.claude -and $ayar.claude.kullanim_dosyasi) {
        $ck = Json-Oku ([string]$ayar.claude.kullanim_dosyasi)
        $gz = Tarih (Ozellik $ck 'guncelleme_zamani')
        if ($gz) { $claude.guncelleme = $gz.ToString('o'); if (($simdi - $gz).TotalHours -lt [double]$ayar.claude.kullanim_dosyasi_gecerlilik_saat) { $claude.kalan_yuzde = [int]$ck.kalan_yuzde } }
    }
    $codex = [ordered]@{ bugun = [int](Ozellik $sayac 'codex'); sinir = [int](Ozellik $ayar.gunluk_sinir 'codex'); bes_saat = $null; haftalik = $null; guncelleme = $null }
    $hk = Json-Oku (Join-Path $YolDurum 'arac-haklari.json')
    if (& $script:ClaudeShareNow $ayar) { $claude.sinir = 0 }   # the real share decides, not the number
    if ($hk -and $hk.codex) { $codex.bes_saat = $hk.codex.bes_saat; $codex.haftalik = $hk.codex.haftalik; $codex.guncelleme = $hk.codex.guncelleme }
    $ilk = $null
    $dosyalar = @(Get-ChildItem -LiteralPath $YolKullanim -Filter 'kullanim-*.jsonl' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($dosyalar.Count) { $l = Kullanim-Dosyasi-Oku $dosyalar[0].FullName; if ($l.Count) { $ilk = $l[0]['_z'].ToString('o') } }
    $aracListe = @($araclar.Keys | Sort-Object | ForEach-Object { [ordered]@{ arac = $_; cagri = $araclar[$_].cagri; toplam = $araclar[$_].toplam } })
    # Hesap limitleri (Claude: AI Ekip'in son Claude çağrısındaki oran; Codex: bu bilgisayardaki en yeni Codex oturumu) ve ofis dışı tüketim
    $gorevsiz = [long]0; $gorevsizCagri = 0
    foreach ($r in $kayitlar) { if (-not [string]$r['gorev']) { $gorevsiz += (Sayi-Al $r 'toplam'); $gorevsizCagri++ } }
    # While transcripts are still unread the page gets no figure for them (it shows "no measurement") instead of one that is too small
    $disClaude = $null; $disCodex = $null; $script:TranscriptsUnread = $false
    try { $disClaude = Claude-Oturum-Tuketimi $bas $script:TranscriptReadMs } catch {}
    try { $disCodex = Codex-Oturum-Tuketimi $bas $script:TranscriptReadMs } catch {}
    $codexSayisi = $disCodex
    if ($disClaude -and $disClaude.eksik) { $disClaude = $null; $script:TranscriptsUnread = $true }
    if ($disCodex -and $disCodex.eksik) { $codexSayisi = $null; $script:TranscriptsUnread = $true }
    if ($hk -and $hk.claude) { $claude.bes_saat = $hk.claude.bes_saat; $claude.haftalik = $hk.claude.haftalik; $claude.oran_guncelleme = $hk.claude.guncelleme }
    if ($disCodex -and $disCodex.haklar -and (-not $codex.guncelleme -or (Tarih $disCodex.haklar.guncelleme) -gt (Tarih $codex.guncelleme))) {
        $codex.bes_saat = $disCodex.haklar.bes_saat; $codex.haftalik = $disCodex.haklar.haftalik; $codex.guncelleme = $disCodex.haklar.guncelleme
    }
    # Ekip performansı (bu dönem): çağrılar kayıtlardan; başarısız adım ve takılmalar görev geçmişinden, olduğu aşamanın rolüne yazılır
    $perf = @{}
    $pfAl = { param([string]$k) if (-not $perf.ContainsKey($k)) { $perf[$k] = @{ cagri = 0; basarisiz = 0; hata = 0; takilma = 0; biten = 0; yardim = 0; birlikte = 0 } }; return $perf[$k] }
    foreach ($r in $kayitlar) {
        $rol = [string]$r['rol']; if (-not $rol -or [string]$r['etiket'] -like 'sohbet*') { continue }
        $o = & $pfAl $rol; $o.cagri++; if (-not [bool]$r['basarili']) { $o.basarisiz++ }
    }
    $adAnahtar = @{}; foreach ($u in $kadro) { if ($u) { $adAnahtar[[string]$u.ad] = [string]$u.anahtar } }
    foreach ($g in (Gorevleri-Oku)) {
        # Every save sets guncelleme (Gorev-Kaydet), so a job last saved before this period has nothing in it: skip its whole history
        $sonKayit = Tarih (Ozellik $g 'guncelleme'); if ($sonKayit -and $sonKayit -lt $bas) { continue }
        foreach ($e in @(Ozellik $g 'gecmis')) {
            if (-not $e) { continue }
            $z = Tarih (Ozellik $e 'zaman'); if (-not $z -or $z -lt $bas) { continue }
            $olay = [string]$e.olay
            if ($olay -match '^(.+) yardım istedi$' -and $adAnahtar.ContainsKey($Matches[1])) { $o = & $pfAl $adAnahtar[$Matches[1]]; $o.yardim++; continue }
            $tur = ''; if ($olay -eq 'takıldı') { $tur = 'takilma' } elseif ($olay -eq 'deneme başarısız') { $tur = 'hata' }
            if (-not $tur -or -not [string]$e.asama) { continue }
            $kopya = $g.PSObject.Copy(); $kopya.asama = [string]$e.asama
            $rol = [string](Gorev-Rolu $kopya)
            if ($rol) { $o = & $pfAl $rol; $o[$tur] = [int]$o[$tur] + 1 }
        }
        foreach ($b in @(Ozellik $g 'birlikte')) { if ($b -and $b.rol) { $bz = Tarih (Ozellik $b 'zaman'); if ($bz -and $bz -ge $bas) { $o = & $pfAl ([string]$b.rol); $o.birlikte++ } } }
        if ([string]$g.asama -eq 'tamam') {
            $gz = Tarih (Ozellik $g 'guncelleme')
            if ($gz -and $gz -ge $bas) {
                foreach ($u in $kadro) {
                    $a = [string]$u.anahtar; if (-not $a) { continue }
                    if (([string](Ozellik $g $a) -match '/') -or [bool](@('sorumlu', 'inceleyen', 'destek') | Where-Object { [string](Ozellik $g $_) -eq $a })) { $o = & $pfAl $a; $o.biten++ }
                }
            }
        }
    }
    $perfListe = @()
    foreach ($k in @($perf.Keys)) {
        $o = $perf[$k]; $u = Kadro-Bul $kadro $k
        $ad = $k; if ($u) { $ad = [string]$u.ad } elseif ($k -eq 'lider') { $ad = 'Engineering Manager' }
        $oran = $null; if ($o.cagri -gt 0) { $oran = [Math]::Round(100.0 * ($o.cagri - $o.basarisiz) / $o.cagri, 1) }
        $perfListe += [pscustomobject][ordered]@{ anahtar = $k; ad = $ad; renk = [string](Ozellik $u 'renk'); renk_koyu = [string](Ozellik $u 'renk_koyu')
            cagri = $o.cagri; basarisiz = $o.basarisiz; oran = $oran; hata = $o.hata; takilma = $o.takilma; biten = $o.biten; yardim = $o.yardim; birlikte = $o.birlikte
            sorun = ($o.basarisiz + $o.hata + 2 * $o.takilma) }
    }
    $enBasarili = @($perfListe | Where-Object { $_.cagri -ge 2 -and $null -ne $_.oran } |
        Sort-Object @{ e = { [double]$_.oran }; Descending = $true }, @{ e = { $_.biten }; Descending = $true }, @{ e = { $_.sorun }; Descending = $false }, @{ e = { $_.cagri }; Descending = $true } | Select-Object -First 3)
    $enSorunlu = @($perfListe | Where-Object { $_.sorun -gt 0 } |
        Sort-Object @{ e = { $_.sorun }; Descending = $true }, @{ e = { $_.takilma }; Descending = $true } | Select-Object -First 3)
    return [ordered]@{
        performans = [ordered]@{ basarili = $enBasarili; sorunlu = $enSorunlu }
        gun = $Gun; bas = $bas.ToString('o'); zaman = $simdi.ToString('o'); ozet = $ozet; araclar = $aracListe; roller = $rolSirali
        seri = $seriListe; gorevler = $gorevListe; son = $son; haklar = [ordered]@{ claude = $claude; codex = $codex }; ilk_kayit = $ilk
        bosta = [ordered]@{
            ekip_gorevsiz = $gorevsiz; ekip_gorevsiz_cagri = $gorevsizCagri
            claude_dis = $(if ($disClaude) { $disClaude.toplam } else { $null }); claude_dis_mesaj = $(if ($disClaude) { $disClaude.mesaj } else { 0 }); claude_dis_oturum = $(if ($disClaude) { $disClaude.oturum } else { 0 })
            codex_dis = $(if ($codexSayisi) { $codexSayisi.dis } else { $null }); codex_dis_oturum = $(if ($codexSayisi) { $codexSayisi.dis_oturum } else { 0 })
        }
        nedenler = (Kok-Neden-Ozeti)
    }
}

# ---------------------------------------------------------------- görev başına token (pano kartları; dosyalar değişmedikçe önbellekten)
$script:GorevTokenOnbellek = @{ imza = '-'; veri = @{} }
function Gorev-Token-Toplamlari {
    $imza = (@(Get-ChildItem -LiteralPath $YolKullanim -Filter 'kullanim-*.jsonl' -File -ErrorAction SilentlyContinue | ForEach-Object { '{0}:{1}' -f $_.Name, $_.Length }) -join '|')
    if ($imza -eq $GorevTokenOnbellek.imza) { return $GorevTokenOnbellek.veri }
    $h = @{}
    foreach ($r in (Kullanim-Kayitlari ((Get-Date).Date.AddDays(-60)))) { $gid = [string]$r['gorev']; if ($gid) { $h[$gid] = [long]$h[$gid] + (Sayi-Al $r 'toplam') } }
    $script:GorevTokenOnbellek = @{ imza = $imza; veri = $h }
    return $h
}

# ---------------------------------------------------------------- ofis dışı tüketim (bu bilgisayardaki diğer Claude Code / Codex oturumları)
# AI Ekip'in Claude çağrıları --no-session-persistence ile çalışır; ~\.claude\projects altındaki dökümler başka oturumlarındır.
# Codex oturumlarından çalışma klasörü ai-ekip altında olanlar ekibe aittir. Dosyalar artımlı okunur (yalnızca eklenen satırlar).
$script:DisOnbellek = @{}
$script:TranscriptReadMs = 0       # 0: read everything in one call
$script:UsageTranscriptMs = 1000   # what Send-UsageSummary sets instead, for Claude and for Codex: the panel serves one request at a time
$script:TranscriptsUnread = $false
function Dosya-Ekini-Oku($O, [string]$Yol, [long]$Uzunluk) {
    $fs = Paylasimli-Ac $Yol
    try {
        [void]$fs.Seek($O.uzunluk, [IO.SeekOrigin]::Begin)
        $b = New-Object byte[] ([int][Math]::Min([long]64MB, $Uzunluk - $O.uzunluk))
        $n = $fs.Read($b, 0, $b.Length)
    } finally { $fs.Dispose() }
    $metin = $Utf8.GetString($b, 0, $n)
    $son = $metin.LastIndexOf([char]10)
    if ($son -lt 0) { return @() }
    $tam = $metin.Substring(0, $son + 1)
    $O.uzunluk += $Utf8.GetByteCount($tam)
    return $tam.Split("`n")
}
# Both counters read only what was added since the last call. Right after a panel start that is everything (this can be hundreds of megabytes), and the
# panel answers nothing else meanwhile: with EnFazlaMs a call reads at least one piece, stops after about that time and sets eksik; the
# next call goes on from there.
# The searched texts are plain ASCII: a culture-aware IndexOf gives the same result and takes twice as long.
function Claude-Oturum-Tuketimi([datetime]$Bas, [int]$EnFazlaMs = 0) {
    $kok = Join-Path $env:USERPROFILE '.claude\projects'
    $sonuc = [ordered]@{ toplam = [long]0; mesaj = 0; oturum = 0; eksik = $false }
    $sure = [Diagnostics.Stopwatch]::StartNew(); $parca = 0
    if (-not [IO.Directory]::Exists($kok)) { return $sonuc }
    foreach ($f in [IO.Directory]::GetFiles($kok, '*.jsonl', [IO.SearchOption]::AllDirectories)) {
        $fi = New-Object IO.FileInfo $f
        if ($fi.LastWriteTime -lt $Bas) { continue }
        $o = $DisOnbellek[$f]
        if (-not $o -or $fi.Length -lt $o.uzunluk) { $o = @{ uzunluk = [long]0; gunler = @{}; idler = (New-Object 'Collections.Generic.HashSet[string]') }; $DisOnbellek[$f] = $o }
        while ($fi.Length -gt $o.uzunluk) {
            if ($EnFazlaMs -and $parca -and $sure.ElapsedMilliseconds -ge $EnFazlaMs) { $sonuc.eksik = $true; break }
            $once = $o.uzunluk
            foreach ($s in (Dosya-Ekini-Oku $o $f $fi.Length)) {
                if ($s.IndexOf('"type":"assistant"', [StringComparison]::Ordinal) -lt 0 -or $s.IndexOf('"usage"', [StringComparison]::Ordinal) -lt 0) { continue }
                try {
                    $j = $JsCozucu.DeserializeObject($s)
                    $m = $j['message']; if (-not $m) { continue }
                    $id = [string]$m['id']; if ($id -and -not $o.idler.Add($id)) { continue }
                    $u = $m['usage']; if (-not $u) { continue }
                    $t = (Sayi-Al $u 'input_tokens') + (Sayi-Al $u 'cache_read_input_tokens') + (Sayi-Al $u 'cache_creation_input_tokens') + (Sayi-Al $u 'output_tokens')
                    $gun = ([datetime]$j['timestamp']).ToString('yyyy-MM-dd')
                    if (-not $o.gunler.ContainsKey($gun)) { $o.gunler[$gun] = @{ toplam = [long]0; mesaj = 0 } }
                    $o.gunler[$gun].toplam += $t; $o.gunler[$gun].mesaj++
                } catch {}
            }
            if ($o.uzunluk -eq $once) { break }   # only an unfinished last line is left; it does not count as a piece
            $parca++
        }
        $var = $false
        foreach ($g in $o.gunler.Keys) { if ([datetime]$g -ge $Bas.Date) { $sonuc.toplam += $o.gunler[$g].toplam; $sonuc.mesaj += $o.gunler[$g].mesaj; $var = $true } }
        if ($var) { $sonuc.oturum++ }
    }
    return $sonuc
}
function Codex-Oturum-Tuketimi([datetime]$Bas, [int]$EnFazlaMs = 0) {
    $ev = $env:CODEX_HOME; if (-not $ev) { $ev = Join-Path $env:USERPROFILE '.codex' }
    $sonuc = [ordered]@{ dis = [long]0; dis_oturum = 0; ekip = [long]0; haklar = $null; eksik = $false }
    $sure = [Diagnostics.Stopwatch]::StartNew(); $parca = 0
    $enYeni = $null
    for ($d = (Get-Date).Date; $d -ge $Bas.Date; $d = $d.AddDays(-1)) {   # newest day first: it holds the current limits
        $kl = Join-Path (Join-Path $ev 'sessions') ('{0:yyyy}\{0:MM}\{0:dd}' -f $d)
        if (-not [IO.Directory]::Exists($kl)) { continue }
        foreach ($f in [IO.Directory]::GetFiles($kl, 'rollout-*.jsonl')) {
            $fi = New-Object IO.FileInfo $f
            $o = $DisOnbellek[$f]
            if (-not $o -or $fi.Length -lt $o.uzunluk) { $o = @{ uzunluk = [long]0; cwd = ''; toplam = [long]0; haklar = $null; haklar_zaman = $null }; $DisOnbellek[$f] = $o }
            while ($fi.Length -gt $o.uzunluk) {
                if ($EnFazlaMs -and $parca -and $sure.ElapsedMilliseconds -ge $EnFazlaMs) { $sonuc.eksik = $true; break }
                $once = $o.uzunluk
                foreach ($s in (Dosya-Ekini-Oku $o $f $fi.Length)) {
                    if (-not $o.cwd -and $s.IndexOf('"session_meta"', [StringComparison]::Ordinal) -ge 0) { try { $o.cwd = [string]($JsCozucu.DeserializeObject($s))['payload']['cwd'] } catch {} ; continue }
                    if ($s.IndexOf('"token_count"', [StringComparison]::Ordinal) -lt 0) { continue }
                    try {
                        $j = $JsCozucu.DeserializeObject($s); $p = $j['payload']
                        if ($p['info']) { $o.toplam = Sayi-Al $p['info']['total_token_usage'] 'total_tokens' }
                        if ($p['rate_limits']) { $o.haklar = $p['rate_limits']; $o.haklar_zaman = [datetime]$j['timestamp'] }
                    } catch {}
                }
                if ($o.uzunluk -eq $once) { break }
                $parca++
            }
            $ekipten = ($o.cwd -and $o.cwd.StartsWith($KodKok, [StringComparison]::OrdinalIgnoreCase))
            if ($ekipten) { $sonuc.ekip += $o.toplam } elseif ($o.toplam -gt 0) { $sonuc.dis += $o.toplam; $sonuc.dis_oturum++ }
            if ($o.haklar -and (-not $enYeni -or $o.haklar_zaman -gt $enYeni.haklar_zaman)) { $enYeni = $o }
        }
    }
    if ($enYeni) {
        $cevir = { param($x) if (-not $x) { return $null }; $s = $null; if ($x['resets_at']) { $s = [DateTimeOffset]::FromUnixTimeSeconds([int64]$x['resets_at']).LocalDateTime.ToString('o') }; return [ordered]@{ yuzde = [double]$x['used_percent']; sifirlanma = $s } }
        $sonuc.haklar = [ordered]@{ bes_saat = (& $cevir $enYeni.haklar['primary']); haftalik = (& $cevir $enYeni.haklar['secondary']); guncelleme = $enYeni.haklar_zaman.ToString('o') }
    }
    return $sonuc
}

# ---------------------------------------------------------------- kök nedenler (Incident Manager'ın kategorileri; cozucu.ps1)
function Kok-Neden-Ozeti {
    $gruplar = [ordered]@{}
    $bekleyen = 0
    foreach ($g in (Gorevleri-Oku)) {
        $a = [string]$g.asama
        $kn = Ozellik $g 'kok_neden'
        if (-not $kn) { if ($a -eq 'iptal' -or $a -eq 'takildi') { $bekleyen++ }; continue }
        $k = [string]$kn.kategori
        if (-not $gruplar.Contains($k)) { $gruplar[$k] = [ordered]@{ kategori = $k; ad = [string]$kn.ad; adet = 0; gorevler = (New-Object Collections.Generic.List[object]) } }
        $gruplar[$k].adet++
        $gruplar[$k].gorevler.Add([ordered]@{ id = $g.id; baslik = $g.baslik; asama = $a; alt = [string]$kn.alt; ozet = [string]$kn.ozet; onlem = [string]$kn.onlem; zaman = [string]$kn.zaman })
    }
    return [ordered]@{ kategoriler = @($gruplar.Values | Sort-Object { $_.adet } -Descending); bekleyen = $bekleyen }
}

# ---------------------------------------------------------------- günlük
function Ofis-Kayit([string]$Mesaj, [string]$Seviye = 'BILGI') {
    $satir = '{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Seviye, $Mesaj
    try {
        if ([IO.File]::Exists($KayitDosyasi) -and (New-Object IO.FileInfo $KayitDosyasi).Length -gt 1MB) {
            Move-Item -LiteralPath $KayitDosyasi "$KayitDosyasi.eski" -Force
        }
        [IO.File]::AppendAllText($KayitDosyasi, $satir + "`r`n", $Utf8)
    } catch {}
    if ($Konsolda) { Write-Host $satir }
}

# ---------------------------------------------------------------- okuma (döngünün yazmalarını engellemeden)
function Paylasimli-Ac([string]$Yol) {
    return [IO.FileStream]::new($Yol, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
}
function Metin-Oku([string]$Yol, [int]$EnFazla = 0) {
    if (-not $Yol -or -not [IO.File]::Exists($Yol)) { return '' }
    for ($i = 0; $i -lt 3; $i++) {
        try {
            $fs = Paylasimli-Ac $Yol
            try {
                $sr = [IO.StreamReader]::new($fs, $Utf8, $true)
                if ($EnFazla -le 0) { return $sr.ReadToEnd() }
                $tampon = New-Object char[] ($EnFazla + 1)
                $n = $sr.ReadBlock($tampon, 0, $tampon.Length)
                $m = [string]::new($tampon, 0, [Math]::Min($n, $EnFazla))
                if ($n -gt $EnFazla) { $m += "`n`n… (dosya uzun; ilk $EnFazla karakter gösteriliyor)" }
                return $m
            } finally { $fs.Dispose() }
        } catch {
            if (-not [IO.File]::Exists($Yol)) { return '' }
            Start-Sleep -Milliseconds 40
        }
    }
    return ''
}
function Json-Oku([string]$Yol) {
    foreach ($aday in @($Yol, "$Yol.bak")) {
        $t = Metin-Oku $aday
        if ($t -and $t.Trim()) { try { return ($t | ConvertFrom-Json) } catch {} }
    }
    return $null
}
# #0222: salt okunur çağrı yerleri için Json-Oku; dosya (LastWriteTimeUtc + Length) değişmedikçe yeniden ayrıştırılmaz. Dönen nesne
# paylaşılır: çağıran onu DEĞİŞTİRMEMELİ. Yalnız asıl dosya başarıyla ayrıştırılınca saklanır; bozuk / yarım dosya ya da .bak'tan
# okuma saklanmaz (bir sonraki çağrı yeniden dener).
$script:JsonReadCache = @{}
# E05b (#0286): with -Family the record view comes from the boundary (Read-RecordView, validated legacy view) and is kept while
# the file and its .bak keep their stamps (LastWriteTimeUtc + Length), so settings / staff / floor / project records are not
# re-normalised on every /api/durum. A boundary error is not cached (it is raised again on the next call, as before).
function Read-JsonCached([string]$Yol, [string]$Family = '') {
    if ($Family) {
        $damgaR = ''
        foreach ($aday in @($Yol, ($Yol + '.bak'))) {
            $fiR = $null; try { $fiR = New-Object IO.FileInfo $aday } catch {}
            if ($fiR -and $fiR.Exists) { $damgaR += '{0}-{1};' -f $fiR.LastWriteTimeUtc.Ticks, $fiR.Length } else { $damgaR += '0;' }
        }
        # #0293: a view is valid only for the dictionary object it was built with (changed / missing / unreadable -> read again)
        $szR = $null
        try { $szR = Get-RecordDictionary } catch { $damgaR += 'error:' + ([string]$_.Exception.Message -replace '[^A-Za-z:]', '') }
        $anahtarR = 'record|' + $Family + '|' + $Yol
        $oR = $script:JsonReadCache[$anahtarR]
        if ($oR -and $oR.damga -ceq $damgaR -and [object]::ReferenceEquals($oR.sozluk, $szR)) { return $oR.nesne }
        $jR = Read-RecordView $Yol $Family
        if ($script:JsonReadCache.Count -gt 2000) { $script:JsonReadCache.Clear() }
        $script:JsonReadCache[$anahtarR] = @{ damga = $damgaR; sozluk = $szR; nesne = $jR }
        return $jR
    }
    $fi = $null
    try { $fi = New-Object IO.FileInfo $Yol } catch { return (Json-Oku $Yol) }
    if (-not $fi.Exists) { $script:JsonReadCache.Remove($Yol); return (Json-Oku $Yol) }
    $damga = '{0}-{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length
    $o = $script:JsonReadCache[$Yol]
    if ($o -and $o.damga -eq $damga) { return $o.nesne }
    $j = $null
    $t = Metin-Oku $Yol
    if ($t -and $t.Trim()) { try { $j = $t | ConvertFrom-Json } catch { $j = $null } }
    if ($null -ne $j) {
        if ($script:JsonReadCache.Count -gt 2000) { $script:JsonReadCache.Clear() }
        $script:JsonReadCache[$Yol] = @{ damga = $damga; nesne = $j }
        return $j
    }
    $script:JsonReadCache.Remove($Yol)
    return (Json-Oku $Yol)
}
function Kuyruk-Oku([string]$Yol, [int]$Satir = 20, [int]$Bayt = 65536) {
    $sonuc = New-Object Collections.Generic.List[string]
    if (-not $Yol -or -not [IO.File]::Exists($Yol)) { return , $sonuc }
    try {
        $fs = Paylasimli-Ac $Yol
        try {
            $bas = [Math]::Max([long]0, $fs.Length - $Bayt)
            [void]$fs.Seek($bas, [IO.SeekOrigin]::Begin)
            $t = ([IO.StreamReader]::new($fs, $Utf8, $false)).ReadToEnd()
        } finally { $fs.Dispose() }
        $s = @($t -split "`r?`n" | Where-Object { $_.Trim() })
        if ($bas -gt 0 -and $s.Count -gt 0) { $s = @($s | Select-Object -Skip 1) }
        foreach ($x in @($s | Select-Object -Last $Satir)) { $sonuc.Add([string]$x) }
    } catch {}
    return , $sonuc
}
function Tarih($Deger) {
    if (-not $Deger) { return $null }
    try { return [datetime]$Deger } catch { return $null }
}
function Ozellik($Nesne, [string]$Ad) {
    if ($null -eq $Nesne) { return $null }
    $p = $Nesne.PSObject.Properties[$Ad]
    if ($p) { return $p.Value }
    return $null
}

# ---------------------------------------------------------------- görevler (değişmeyen dosyalar önbellekten)
$script:Onbellek = @{}
# #0222: katın sıralı görev listesi; hiçbir durum.json değişmediyse (aynı nesneler, aynı sayı) yeniden sıralanmaz. Kat başına ($YolGorev).
$script:TaskListCache = @{}
function Gorevleri-Oku {
    $liste = New-Object Collections.Generic.List[object]
    if (-not [IO.Directory]::Exists($YolGorev)) { return , $liste }
    $gorulen = @{}
    $degisti = $false
    # #0293: a cached view is valid only for the dictionary object it was built with (Get-RecordDictionary keeps one object per
    # file stamp); a changed, missing or unreadable dictionary sends each record through the boundary again (same result as cold).
    $szNesne = $null; $szHata = ''
    try { $szNesne = Get-RecordDictionary } catch { $szHata = 'error:' + ([string]$_.Exception.Message -replace '[^A-Za-z:]', '') }
    foreach ($d in [IO.Directory]::GetDirectories($YolGorev)) {
        $f = [IO.Path]::Combine($d, 'durum.json')
        $fi = New-Object IO.FileInfo $f
        $g = $null
        if ($fi.Exists) {
            $damga = '{0}-{1}|{2}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length, $szHata
            $o = $Onbellek[$d]
            if ($o -and $o.damga -eq $damga -and [object]::ReferenceEquals($o.sozluk, $szNesne)) { $g = $o.nesne; if ($o.reddedildi) { $gorulen[$d] = $true } }
            else {
                $degisti = $true
                # E05b: task records through the boundary (legacy view). A record the boundary rejects (alias conflict, unknown
                # workflow, unsupported schema) is left out of the list and remembered by stamp, so it is logged once per change.
                $red = ''
                try { $g = Read-RecordView $f 'task' } catch { $g = $null; $red = ([string]$_.Exception.Message -replace '[^A-Za-z:]', '') }
                if ($g) { $Onbellek[$d] = @{ damga = $damga; sozluk = $szNesne; nesne = $g } }
                elseif ($red) { $Onbellek[$d] = @{ damga = $damga; sozluk = $szNesne; nesne = $null; reddedildi = $true }; $gorulen[$d] = $true; Ofis-Kayit ('Görev kaydı sınırdan geçmedi, listede gösterilmiyor: {0}' -f $red) 'UYARI' }
            }
        } else { $g = $null; try { $g = Read-RecordView $f 'task' } catch {}; if ($g) { $degisti = $true } }
        if ($g -and (Ozellik $g 'id')) { $liste.Add($g); $gorulen[$d] = $true }
    }
    $onEk = $YolGorev.TrimEnd('\') + '\'
    foreach ($k in @($Onbellek.Keys)) { if ($k.StartsWith($onEk, [StringComparison]::OrdinalIgnoreCase) -and -not $gorulen.ContainsKey($k)) { $Onbellek.Remove($k); $degisti = $true } }
    $sirali = New-Object Collections.Generic.List[object]
    $onceki = $script:TaskListCache[$YolGorev]
    if (-not $degisti -and $onceki -and $onceki.dizi.Count -eq $liste.Count) {
        $sirali.AddRange([object[]]$onceki.dizi)
        return , $sirali
    }
    $dizi = @($liste | Sort-Object { [string]$_.id })
    $script:TaskListCache[$YolGorev] = @{ dizi = $dizi; guncel = $null }
    $sirali.AddRange([object[]]$dizi)
    return , $sirali
}
# Görevler, son güncellemeye göre yeniden eskiye (Durum-Uret > son_kullanilan); liste değişmedikçe yeniden sıralanmaz
function Get-TasksByUpdateTime($Gorevler) {
    $e = $script:TaskListCache[$YolGorev]
    $ayni = $e -and $e.dizi.Count -eq $Gorevler.Count -and ($Gorevler.Count -eq 0 -or [object]::ReferenceEquals($e.dizi[0], $Gorevler[0]))
    if ($ayni -and $null -ne $e.guncel) { return , $e.guncel }
    $d = @($Gorevler | Sort-Object { [string](Ozellik $_ 'guncelleme') } -Descending)
    if ($ayni) { $e.guncel = $d }
    return , $d
}
# #0222: görev kaydına bağlı (yalnız durum.json'dan türeyen) değerler; Gorevleri-Oku aynı nesneyi döndürdükçe yeniden hesaplanmaz.
$script:TaskInfoCache = @{}
function Get-TaskInfo($G) {
    $anahtar = $YolGorev + '|' + [string]$G.id
    $e = $script:TaskInfoCache[$anahtar]
    if ($e -and [object]::ReferenceEquals($e.nesne, $G)) { return $e }
    if ($script:TaskInfoCache.Count -gt 5000) { $script:TaskInfoCache.Clear() }
    $e = @{ nesne = $G; tip = (Gorev-Tipi $G); rol = (Gorev-Rolu $G); sonraki = (Tarih (Ozellik $G 'sonraki_deneme')); kart_olabilir = (Test-PendingCardPossible $G); kart = $null; etiket = '' }
    $script:TaskInfoCache[$anahtar] = $e
    return $e
}
function Gorev-Klasoru-Bul([string]$Id) {
    if ($Id -notmatch '^\d{4}-[A-Za-z0-9-]{1,60}$') { throw 'HTTP:400:Geçersiz görev numarası' }
    $gk = Join-Path $YolGorev $Id
    if (-not [IO.Directory]::Exists($gk)) { throw 'HTTP:404:Görev bulunamadı' }
    return $gk
}

# ---------------------------------------------------------------- araç uygunluğu (ortak.ps1 > Arac-Uygun'un hafif, salt okunur eşi)
function Sayac-Bugun {
    $s = Json-Oku (Join-Path $YolDurum 'sayaclar.json')
    $bugun = (Get-Date).ToString('yyyy-MM-dd')
    if (-not $s -or (Ozellik $s 'tarih') -ne $bugun) {
        $s = [pscustomobject]@{ tarih = $bugun; claude = 0; codex = 0; gemini = 0; tamamlanan = 0; takilan = 0 }
    }
    return $s
}
function Arac-Engeli($Giris, $Sayac, $Kilitler, $Ayar, $ClaudeKullanim, [datetime]$Simdi) {
    $arac = [string]$Giris.arac
    $sinir = [int](Ozellik $Ayar.gunluk_sinir $arac)
    $kul = [int](Ozellik $Sayac $arac)
    $pay = $null; if ($arac -eq 'claude') { $pay = & $script:ClaudeShareNow $Ayar }
    if ($sinir -gt 0 -and $kul -ge $sinir -and -not $pay) { return "günlük sınır doldu ($kul/$sinir)" }
    foreach ($anahtar in @($arac, ('{0}:{1}' -f $arac, $Giris.model))) {
        $v = Ozellik $Kilitler $anahtar
        if ($v) {
            $b = Tarih $v.bitis
            if ($b -and $b -gt $Simdi) { return ('{0} ({1}''e kadar)' -f $v.neden, $b.ToString('HH:mm')) }
        }
    }
    if ($pay -and $pay.blocked) { return (& $script:ClaudeShareText $pay $Simdi) }
    if ($arac -eq 'claude' -and $ClaudeKullanim -and (Ozellik $ClaudeKullanim 'guncelleme_zamani')) {
        $gz = Tarih $ClaudeKullanim.guncelleme_zamani
        if ($gz) {
            $yas = ($Simdi - $gz).TotalHours
            if ($yas -lt [double]$Ayar.claude.kullanim_dosyasi_gecerlilik_saat -and [int]$ClaudeKullanim.kalan_yuzde -lt [int]$Ayar.claude.min_kalan_yuzde) {
                return "Claude kullanım hakkı az (kalan %$($ClaudeKullanim.kalan_yuzde))"
            }
        }
    }
    return ''
}

# ---------------------------------------------------------------- ajan manifesti sahne alanları (pilot varken panel saniyede bir ister)
# Yalnız pilot ajanların süzülmüş sahne alanları (Manifest-Genel-Gorunum > scene); pilot yoksa boş liste. Karantinada / kapalıysa sahne null.
function Sahne-Uret {
    $l = New-Object Collections.Generic.List[object]
    foreach ($id in @((Manifest-Ayari).pilot)) {
        if (-not (Manifest-Pilot-mi ([string]$id))) { continue }
        $m = Manifest-Ajan ([string]$id)
        $s = $null; $rev = 0
        if ($m -and $m.enabled) { $s = (Manifest-Genel-Gorunum $m).scene; $rev = $m.revision }
        $l.Add([ordered]@{ anahtar = [string]$id; sahne = $s; revizyon = $rev })
    }
    return [ordered]@{ zaman = (Get-Date).ToString('o'); roller = $l.ToArray() }
}

# ---------------------------------------------------------------- anlık durum (panel birkaç saniyede bir ister)
function Durum-Uret {
    $simdi = Get-Date
    $ayar = Kat-Ayar-Oku
    # #0222: aşağıdaki dosyalar burada yalnız okunur (nesne değiştirilmez): Read-JsonCached
    $kalp = Read-JsonCached (Join-Path $YolDurum 'kalp.json')
    $kilitler = Read-JsonCached (Join-Path $YolDurum 'kilitler.json')
    $sayac = Sayac-Bugun
    $claudeKullanim = $null
    if ($ayar -and $ayar.claude -and $ayar.claude.kullanim_dosyasi) { $claudeKullanim = Read-JsonCached ([string]$ayar.claude.kullanim_dosyasi) }
    $durdurYolu = Join-Path $Kok 'DURDUR'
    $duraklatildi = [IO.File]::Exists($durdurYolu)
    $bekciDk = 12.0
    if ($ayar -and $ayar.dongu -and $ayar.dongu.bekci_dk) { $bekciDk = [double]$ayar.dongu.bekci_dk }

    # ---- döngü sağlığı
    $kalpZaman = Tarih (Ozellik $kalp 'zaman')
    $yasSn = $null
    if ($kalpZaman) { $yasSn = [int][Math]::Round(($simdi - $kalpZaman).TotalSeconds) }
    $pidCanli = $false
    $kalpPid = [int](Ozellik $kalp 'pid')
    if ($kalpPid -gt 0) {
        # #0222: Get-Process yerine doğrudan süreç kimliği (aynı sonuç, daha ucuz); süreç yoksa / çıktıysa canlı değil
        try { $pr = [Diagnostics.Process]::GetProcessById($kalpPid); try { $pidCanli = ($pr.ProcessName -eq 'powershell') } finally { $pr.Dispose() } } catch { $pidCanli = $false }
    }
    $kalpDurum = [string](Ozellik $kalp 'durum')
    $saglik = 'saglikli'
    if (-not $kalp) { $saglik = 'bilinmiyor' }
    elseif (-not $pidCanli -or $kalpDurum -eq 'durdu') { $saglik = 'calismiyor' }
    elseif ($null -ne $yasSn -and $yasSn -gt ($bekciDk * 60)) { $saglik = 'donmus' }

    $gorevler = Gorevleri-Oku
    $aktif = $null
    $kalpGorev = [string](Ozellik $kalp 'gorev')
    if ($kalpGorev) { foreach ($g in $gorevler) { if ($g.id -eq $kalpGorev) { $aktif = $g; break } } }
    if ($aktif -and ($AktifAsamalar -notcontains [string]$aktif.asama)) { $aktif = $null }
    $bostaDurumlari = @('boşta', 'durduruldu', 'mesai dışı', 'durdu', '')
    $calisiyor = ($saglik -eq 'saglikli') -and ($bostaDurumlari -notcontains $kalpDurum) -and ($null -ne $aktif)

    $anlikArac = ''
    $kalpEtiket = ''
    $kalpAdim = [string](Ozellik $kalp 'adim')
    if ($calisiyor) { $ke = Kalp-Etiketi $kalpAdim $aktif; $kalpEtiket = $ke.etiket; $anlikArac = $ke.arac }
    # Panelden komutla açılan paralel hatlar: ana döngüden bağımsız yürüyen işler
    $paralelHatlar = Paralel-Hatlari-Oku $gorevler $bostaDurumlari
    $paralelGorev = @{}; foreach ($h in $paralelHatlar) { $paralelGorev[[string]$h.gorev] = $h }
    $anaHat = [ordered]@{ g = $aktif; etiket = $kalpEtiket; arac = $anlikArac; calisiyor = $calisiyor; paralel = $false }
    # Incident Manager takılan bir işi inceliyor (görev aşaması 'takildi' olduğundan yukarıdaki "aktif" görev değildir)
    $cozumGorev = $null; $cozumArac = ''
    $cozumTur = ''
    if ($saglik -eq 'saglikli' -and $kalpGorev -and ($bostaDurumlari -notcontains $kalpDurum) -and $kalpAdim -match '^(cozum|kategori)(?: \((.+)\))?$') {
        $cozumTur = [string]$Matches[1]; $cozumArac = [string]$Matches[2]
        foreach ($g in $gorevler) { if ($g.id -eq $kalpGorev) { $cozumGorev = $g; break } }
    }
    # CTO yönetim değerlendirmesi yapıyor (yonetim.ps1: görev yok, kalp adımı "yonetim" ya da "yonetim (araç/model)")
    $ctoCalisiyor = $false; $ctoArac = ''
    if ($saglik -eq 'saglikli' -and ($bostaDurumlari -notcontains $kalpDurum) -and $kalpAdim -match '^yonetim(?: \((.+)\))?$') { $ctoCalisiyor = $true; $ctoArac = [string]$Matches[1] }
    $yardimBekleyen = $null
    foreach ($g in $gorevler) { if ([string]$g.asama -eq 'takildi' -and [string](Ozellik $g 'cozum_durumu') -eq 'yardim_bekleniyor') { $yardimBekleyen = $g; break } }
    $bugunRol = @{}
    try { $bugunRol = Kullanim-Bugun-Rol } catch {}
    $epostaKurulu = [IO.File]::Exists((Join-Path $YolDurum 'eposta.json'))

    # ---- roller (kadro.json sırasıyla)
    $kadro = Kadro-Listesi
    # #0222: rol döngüsünün her rol için bütün görevleri dolaştığı aramalar bir kez, görev sırasıyla (ilk eşleşen) yapılır:
    # yeniden deneme bekleyen iş (rol -> görev), Engineering Manager'ın sorusu, yardım isteyen çalışan (rol -> görev), son kullanılan araç.
    $denemeRol = @{}; $soruGorevi = $null; $yardimRol = @{}
    foreach ($g in $gorevler) {
        $bilgi = Get-TaskInfo $g
        $ga = [string]$g.asama
        # Fikir hattında "bekleme" ana katı izleme aralığıdır, yeniden deneme değil
        if (-not ($bilgi.tip -eq 'yaratici' -and $ga -eq 'bekleme') -and ($AktifAsamalar -contains $ga) -and $bilgi.sonraki -and $bilgi.sonraki -gt $simdi) {
            $dr = [string]$bilgi.rol
            if (-not $denemeRol.ContainsKey($dr)) { $denemeRol[$dr] = $g }
        }
        if (-not $soruGorevi -and $ga -eq 'bekliyor_kullanici') { $soruGorevi = $g }
        if ($ga -eq 'yardim' -or $ga -eq 'yardim_bekliyor') {
            $yi = [string](Ozellik $g 'yardim_isteyen')
            if (-not $yardimRol.ContainsKey($yi)) { $yardimRol[$yi] = $g }
        }
    }
    $sonKullanilanRol = @{}
    $arananRoller = New-Object Collections.Generic.List[string]
    foreach ($uye in $kadro) { $arananRoller.Add([string]$uye.anahtar) }
    foreach ($g in (Get-TasksByUpdateTime $gorevler)) {
        if ($arananRoller.Count -eq 0) { break }
        $ozellikler = $g.PSObject.Properties
        for ($i = $arananRoller.Count - 1; $i -ge 0; $i--) {
            $p = $ozellikler[$arananRoller[$i]]
            if (-not $p) { continue }
            $v = [string]$p.Value
            if ($v -and $v -match '/') { $sonKullanilanRol[$arananRoller[$i]] = $v; $arananRoller.RemoveAt($i) }
        }
    }
    $roller = New-Object Collections.Generic.List[object]
    $anaAktif = $aktif; $anaEtiket = $kalpEtiket
    foreach ($uye in $kadro) {
        $rol = [string]$uye.anahtar
        # Bu çalışan hangi hatta iş başında: ana döngü ya da panelden komutla açılan paralel hat
        $hat = $null
        if ($calisiyor -and ((Gorev-Rolu $anaAktif $anaEtiket) -eq $rol)) { $hat = $anaHat }
        else { foreach ($h in $paralelHatlar) { if ($h.calisiyor -and ((Gorev-Rolu $h.g $h.etiket) -eq $rol)) { $hat = $h; break } } }
        if ($hat) { $aktif = $hat.g; $kalpEtiket = $hat.etiket; $anlikArac = $hat.arac }
        else { $aktif = $anaAktif; $kalpEtiket = $anaEtiket; $anlikArac = '' }
        $aktifTip = ''; if ($aktif) { $aktifTip = Gorev-Tipi $aktif }
        $haric = @()
        if ($aktifTip -eq 'yazilim' -and ($rol -eq 'denetci' -or $kalpEtiket -eq "inceleme-$rol") -and (Ozellik $aktif 'gelistirici')) { $haric = @([string]$aktif.gelistirici) }
        if ($aktifTip -eq 'altyapi' -and $rol -eq [string](Ozellik $aktif 'destek') -and (Ozellik $aktif 'uygulayan')) { $haric = @([string]$aktif.uygulayan) }
        if ($aktifTip -eq 'uzman' -and $rol -eq [string](Ozellik $aktif 'inceleyen') -and (Ozellik $aktif 'uygulayan')) { $haric = @([string]$aktif.uygulayan) }
        $zincir = New-Object Collections.Generic.List[object]
        $siradaki = ''
        $girisler = @()
        $ayarZinciri = $null; if ($ayar -and $ayar.roller) { $ayarZinciri = Ozellik $ayar.roller $rol }
        $zincirKaynak = ''
        $sahne = $null; $sahneRev = 0
        if ($ayarZinciri) { $girisler = @($ayarZinciri); $zincirKaynak = 'ayarlar' } elseif ($uye.araclar) { $girisler = @($uye.araclar); $zincirKaynak = 'kadro' }
        if (Manifest-Pilot-mi $rol) {
            $m = Manifest-Ajan $rol
            $girisler = @(); if ($m -and $m.enabled) { $girisler = @(Manifest-Etkin-Zincir $m); $sahne = (Manifest-Genel-Gorunum $m).scene; $sahneRev = $m.revision }
            $zincirKaynak = 'manifest'
        }
        foreach ($gi in $girisler) {
            if (-not $gi) { continue }
            $kimlik = '{0}/{1}' -f $gi.arac, $gi.model
            $neden = ''
            if ($haric -contains $kimlik) { $neden = 'işi yapanla aynı model; incelemede atlanır' }
            else { $neden = Arac-Engeli $gi $sayac $kilitler $ayar $claudeKullanim $simdi }
            if (-not $neden -and -not $siradaki) { $siradaki = $kimlik }
            $zincir.Add([ordered]@{ kimlik = $kimlik; arac = [string]$gi.arac; model = [string]$gi.model; efor = [string](Ozellik $gi 'efor'); neden = $neden })
        }
        $isbasinda = [bool]$hat
        $faaliyet = 'bosta'; $metin = 'Boşta'; $gorevBilgi = $null; $baslangic = $null
        $arac = $siradaki; $aracKaynak = 'sıradaki'; $not = ''
        if ($rol -eq 'sorun-giderici' -and $cozumGorev) {
            $isbasinda = $true
            $faaliyet = 'cozum'; $metin = $(if ($cozumTur -eq 'kategori') { 'Başarısızlığın kök nedenini inceliyor' } else { 'Takılan işi inceliyor' })
            $gorevBilgi = [ordered]@{ id = $cozumGorev.id; baslik = $cozumGorev.baslik; tur = $cozumGorev.tur; max_tur = $cozumGorev.max_tur }
            $baslangic = Ozellik $kalp 'zaman'
            if ($cozumArac) { $arac = $cozumArac; $aracKaynak = 'şu an' }
        } elseif ($rol -eq 'cto' -and $ctoCalisiyor) {
            $isbasinda = $true
            $faaliyet = 'yonetim'; $metin = 'Yönetim değerlendirmesi yapıyor'
            $baslangic = Ozellik $kalp 'zaman'
            if ($ctoArac) { $arac = $ctoArac; $aracKaynak = 'şu an' }
        } elseif ($isbasinda) {
            $asama = [string]$aktif.asama
            $altyapi = ($aktifTip -eq 'altyapi')
            if ($kalpEtiket -eq 'ise_alim') { $faaliyet = 'ise_alim'; $metin = 'İşe alım yapıyor' }
            elseif ($kalpEtiket -match '^birlikte-') { $faaliyet = 'calisma'; $metin = 'Ekip arkadaşıyla birlikte çalışıyor (anlık yardım)' }
            elseif ($kalpEtiket -eq 'kat-gonder') { $faaliyet = 'calisma'; $metin = 'İşi başka kata brif olarak yazıyor (katlar arası iletişim)' }
            elseif ($kalpEtiket -eq 'kat-rapor') { $faaliyet = 'calisma'; $metin = 'Başka kattan gelen sonucu ekibe raporluyor' }
            elseif ($aktifTip -eq 'yaratici' -and $YaraticiFaaliyet.ContainsKey($asama)) { $faaliyet = $YaraticiFaaliyet[$asama]; $metin = $YaraticiMetni[$asama] }
            elseif ($asama -eq 'yardim') { $faaliyet = 'plan'; $metin = 'Ekip içi yardım isteğini değerlendiriyor' }
            elseif ($asama -eq 'analiz') { $faaliyet = 'analiz'; $metin = $AsamaMetni['analiz'] }
            elseif ($aktifTip -eq 'genel') { $faaliyet = 'plan'; $metin = 'Yeni işi okuyup kime vereceğine karar veriyor' }
            elseif ($rol -eq 'tester' -and $asama -eq 'test') { $faaliyet = 'test'; $metin = $AsamaMetni['test'] }
            elseif ($rol -eq 'tester') { $faaliyet = 'inceleme'; $metin = 'Uygulamayı test ediyor' }
            elseif ($kalpEtiket -match '^inceleme-') { $faaliyet = 'inceleme'; $metin = 'Kodu kendi alanından inceliyor' }
            elseif ($altyapi) {
                $faaliyet = $AltyapiFaaliyet[$asama]; $metin = $AltyapiMetni[$asama]
                if ($asama -eq 'gelistirme' -and $rol -eq 'ag') { $metin = 'Ağ işini yapıyor' }
            } elseif ($aktifTip -eq 'danisman') {
                $faaliyet = $(if ($asama -eq 'kontrol') { 'kontrol' } else { 'calisma' }); $metin = $DanismanMetni[$asama]
                if (-not $metin) { $metin = 'Terminalde çalışıyor' }
            } elseif ($aktifTip -eq 'uzman') {
                $faaliyet = $UzmanFaaliyet[$asama]; $metin = $UzmanMetni[$asama]
                if ($asama -eq 'gelistirme' -and $uye.faaliyet_metni) { $metin = [string]$uye.faaliyet_metni }
            } else {
                $faaliyet = $AsamaFaaliyet[$asama]; $metin = $AsamaMetni[$asama]
                if ($asama -eq 'gelistirme' -and $uye.faaliyet_metni) { $metin = [string]$uye.faaliyet_metni }
            }
            $gorevBilgi = [ordered]@{ id = $aktif.id; baslik = $aktif.baslik; tur = $aktif.tur; max_tur = $aktif.max_tur }
            $baslangic = Ozellik $aktif 'olusturma'
            $gecmis = @(Ozellik $aktif 'gecmis')
            if ($gecmis.Count -gt 0 -and $gecmis[-1]) { $baslangic = $gecmis[-1].zaman }
            if ($anlikArac) { $arac = $anlikArac; $aracKaynak = 'şu an' }
            elseif ($asama -eq 'kontrol') { $arac = $(if ($aktifTip -eq 'yazilim') { 'betik · otomatik kontrol' } else { 'betik · doğrulama komutları' }); $aracKaynak = 'şu an' }
            elseif ($aktifTip -eq 'yaratici' -and ($asama -eq 'yeni' -or $asama -eq 'bekleme')) { $arac = $(if ($asama -eq 'bekleme') { 'betik · ana kata köprü' } else { 'betik' }); $aracKaynak = 'şu an' }
            elseif (($asama -eq 'yeni' -or $asama -eq 'tamamla') -and $aktifTip -ne 'genel') { $arac = $(if ($altyapi) { 'betik · keşif' } elseif ($aktifTip -eq 'uzman') { 'betik' } else { 'git' }); $aracKaynak = 'şu an' }
        } else {
            if ($denemeRol.ContainsKey($rol)) {
                $g = $denemeRol[$rol]; $sd = (Get-TaskInfo $g).sonraki
                $faaliyet = 'bekliyor'; $metin = 'Yeniden denemeyi bekliyor'
                $gorevBilgi = [ordered]@{ id = $g.id; baslik = $g.baslik; tur = $g.tur; max_tur = $g.max_tur }
                $not = 'Son deneme başarısız; {0} civarı yeniden denenecek.' -f $sd.ToString('HH:mm')
            }
            if ($rol -eq 'lider' -and $soruGorevi) {
                $g = $soruGorevi
                $faaliyet = 'soru'; $metin = 'Senden yanıt bekliyor'
                $gorevBilgi = [ordered]@{ id = $g.id; baslik = $g.baslik; tur = $g.tur; max_tur = $g.max_tur }
                $baslangic = Ozellik $g 'soru_zamani'
            }
            # Ekip içi yardım isteyen çalışan, yardım gelene kadar bekler
            if ($faaliyet -eq 'bosta' -and $yardimRol.ContainsKey($rol)) {
                $g = $yardimRol[$rol]
                $ga = [string]$g.asama
                $faaliyet = 'bekliyor'; $metin = $(if ($ga -eq 'yardim') { 'Engineering Managerʼdan yardım istedi' } else { 'Ekipten yardım bekliyor' })
                $gorevBilgi = [ordered]@{ id = $g.id; baslik = $g.baslik; tur = $g.tur; max_tur = $g.max_tur }
                $yb = @(Ozellik $g 'yardim_bekleyen' | Where-Object { $_ })
                $not = 'İstek: {0}{1}' -f [string](Ozellik $g 'yardim_istek'), $(if ($yb.Count) { ' · yardım işi: ' + (($yb | ForEach-Object { '#' + ([string]$_ -split '-')[0] }) -join ', ') } else { '' })
            }
            if ($rol -eq 'sorun-giderici' -and $yardimBekleyen) {
                $faaliyet = 'bekliyor'; $metin = 'Yardım işinin bitmesini bekliyor'
                $gorevBilgi = [ordered]@{ id = $yardimBekleyen.id; baslik = $yardimBekleyen.baslik; tur = $yardimBekleyen.tur; max_tur = $yardimBekleyen.max_tur }
                $not = 'Yardım işi: #{0}' -f ([string](Ozellik $yardimBekleyen 'yardim_gorevi'))
            }
        }
        if (-not $not -and $rol -eq 'iletisim' -and -not $epostaKurulu) { $not = 'E-posta hesabı kurulmadı (eposta-kur.ps1); bildirimler çalışır.' }
        $sonKullanilan = ''
        if ($sonKullanilanRol.ContainsKey($rol)) { $sonKullanilan = [string]$sonKullanilanRol[$rol] }
        $iseAlinma = Tarih (Ozellik $uye 'ise_alinma')
        $roller.Add([ordered]@{
            anahtar = $rol; ad = [string]$uye.ad; departman = [string]$uye.departman; renk = [string](Ozellik $uye 'renk'); renk_koyu = [string](Ozellik $uye 'renk_koyu')
            uzmanlik = [string](Ozellik $uye 'uzmanlik'); yetki = [string](Ozellik $uye 'yetki'); yerlesik = [bool](Ozellik $uye 'yerlesik')
            uzman_isi = [bool](Ozellik $uye 'uzman_isi'); dogrudan_is = [bool](Ozellik $uye 'dogrudan_is'); tanisma = [string](Ozellik $uye 'tanisma'); ise_alan = [string](Ozellik $uye 'ise_alan')
            kisa_ad = [string](Ozellik $uye 'kisa_ad')
            yeni = [bool]($iseAlinma -and ($simdi - $iseAlinma).TotalDays -lt 7)
            faaliyet = $faaliyet; metin = (& $script:FixedText $metin); calisiyor = [bool]$isbasinda
            gorev = $gorevBilgi; baslangic = $baslangic; arac = $arac; arac_kaynak = $aracKaynak; zincir = $zincir
            not = $not; son_kullanilan = $sonKullanilan
            sohbette = [bool](Sohbet-Isleniyor $rol); sohbet_son = (Sohbet-Son $rol)
            bugun = $(if ($bugunRol.ContainsKey($rol)) { [ordered]@{ cagri = $bugunRol[$rol].cagri; toplam = $bugunRol[$rol].toplam } } else { [ordered]@{ cagri = 0; toplam = 0 } })
            zincir_kaynak = $zincirKaynak; rol_tr = [string](Ozellik $uye 'rol_tr')
            sahne = $sahne; sahne_revizyon = $sahneRev
            hat = $(if ($hat -and $hat.paralel) { 'paralel' } elseif ($hat) { 'ana' } else { '' })
        })
    }
    $aktif = $anaAktif; $kalpEtiket = $anaEtiket; $anlikArac = $anaHat.arac

    # ---- görev kartları (son 60 günün token toplamlarıyla)
    $gorevToken = @{}
    try { $gorevToken = Gorev-Token-Toplamlari } catch {}
    $kartlar = New-Object Collections.Generic.List[object]
    # #0222: kartın durum.json'dan türeyen alanları görev başına saklanır (Get-TaskInfo > kart; görev nesnesi değişince yeniden kurulur).
    # Her çağrıda yalnız anlık alanlar yazılır: isleniyor, durum_etiketi, ana_asama (fikir hattı), aktif, cozuluyor, paralel, token.
    # Kart sözlüğü yanıt hemen serileştirildiği için yerinde güncellenir; çağıranlar onu saklayıp sonra değişmesini beklememeli.
    foreach ($g in $gorevler) {
        $bilgi = Get-TaskInfo $g
        $kart = $bilgi.kart
        if ($null -eq $kart) {
        $son = $null
        $gecmis = @(Ozellik $g 'gecmis')
        if ($gecmis.Count -gt 0) { $son = $gecmis[-1] }
        $asama = [string]$g.asama
        $ad = Asama-Adi-Bul $g
        $isleniyor = $false
        $kart = [ordered]@{
            id = $g.id; baslik = $g.baslik; proje = $g.proje; asama = $asama; asama_adi = $ad
            isleniyor = $isleniyor; durum_etiketi = (Durum-Etiketi-Bul $g $ad $isleniyor); kapatildi = (Ozellik $g 'kapatildi')
            tip = (Gorev-Tipi $g); hedef = @(Ozellik $g 'hedef' | Where-Object { $_ })
            sorumlu = (Ozellik $g 'sorumlu'); destek = (Ozellik $g 'destek'); inceleyen = (Ozellik $g 'inceleyen'); hedef_rol = (Ozellik $g 'hedef_rol')
            tur = $g.tur; max_tur = $g.max_tur; dal = (Ozellik $g 'dal'); oncelik = $g.oncelik
            son_olay = (Ozellik $son 'olay'); son_zaman = (Ozellik $son 'zaman')
            son_hata = (Ozellik $g 'son_hata'); ozet = (Ozellik $g 'ozet'); commit = (Ozellik $g 'commit')
            canliya_alim = (Ozellik $g 'canliya_alim')
            onay_karti_gorev = (Ozellik $g 'onay_karti_gorev'); devam_gorevi = (Ozellik $g 'devam_gorevi')
            kaynak_kat = (Ozellik $g 'kaynak_kat'); kaynak_gorev = (Ozellik $g 'kaynak_gorev'); yazisma = (Ozellik $g 'yazisma'); kat_yazismalari = @(Ozellik $g 'kat_yazismalari' | Where-Object { $_ })
            alan = (Ozellik $g 'alan'); revizyon = (Ozellik $g 'revizyon'); karar = (Ozellik $g 'karar'); puan = (Ozellik $g 'puan')
            ana_gorev_id = (Ozellik $g 'ana_gorev_id'); ana_asama = $(if ((Gorev-Tipi $g) -eq 'yaratici') { Yaratici-Ana-Asama $g } else { '' }); teslim_turu = (Ozellik $g 'teslim_turu')
            ana_takildi = [bool](Ozellik $g 'ana_takildi'); takildi_asama = (Ozellik $g 'takildi_asama')
            sonraki_deneme = (Ozellik $g 'sonraki_deneme'); guncelleme = (Ozellik $g 'guncelleme'); olusturma = (Ozellik $g 'olusturma')
            lider = (Ozellik $g 'lider'); gelistirici = (Ozellik $g 'gelistirici'); denetci = (Ozellik $g 'denetci')
            aktif = [bool](($calisiyor -and $aktif.id -eq $g.id) -or ($paralelGorev.ContainsKey([string]$g.id) -and $paralelGorev[[string]$g.id].calisiyor))
            cozuluyor = [bool]($cozumGorev -and $cozumGorev.id -eq $g.id)
            cozum_durumu = (Ozellik $g 'cozum_durumu'); cozum_son_karar = (Ozellik $g 'cozum_son_karar'); cozum_teshis = (Ozellik $g 'cozum_teshis')
            cozum_kullaniciya = (Ozellik $g 'cozum_kullaniciya'); cozum_sayisi = (Ozellik $g 'cozum_sayisi')
            yardim_gorevi = (Ozellik $g 'yardim_gorevi'); ana_gorev = (Ozellik $g 'ana_gorev'); yonlendirme_karari = (Ozellik $g 'yonlendirme_karari')
            yardim_bekleyen = @(Ozellik $g 'yardim_bekleyen' | Where-Object { $_ }); yardim_isteyen = (Ozellik $g 'yardim_isteyen')
            yardim_istek = (Ozellik $g 'yardim_istek'); yardim_donus_asama = (Ozellik $g 'yardim_donus_asama'); yardim_sayisi = (Ozellik $g 'yardim_sayisi')
            kok_neden = (Ozellik $g 'kok_neden'); tur_sayisi = $g.tur
            puan_yonetici = (Ozellik $g 'puan_yonetici'); puan_ajan = (Ozellik $g 'puan_ajan')
            birlikte_sayisi = @(Ozellik $g 'birlikte' | Where-Object { $_ }).Count
            devralan = (Ozellik $g 'devralan'); one_al = [bool](Ozellik $g 'one_al'); komut_sayisi = @(Ozellik $g 'komutlar' | Where-Object { $_ }).Count
            gelistirme_isleri = @(Ozellik $g 'gelistirme_isleri' | Where-Object { $_ } | ForEach-Object { [ordered]@{ rol = [string](Ozellik $_ 'rol'); is = [string](Ozellik $_ 'is'); durum = [string](Ozellik $_ 'durum'); tur = (Ozellik $_ 'tur') } })
            qa_testi = (Ozellik $g 'qa_testi'); gereksinim_durumu = (Ozellik $g 'gereksinim_durumu'); kesif_durumu = (Ozellik $g 'kesif_durumu')
            kapsam = (Ozellik $g 'kapsam'); soru_soran = (Ozellik $g 'soru_soran'); urun = (Ozellik $g 'urun'); kasif = (Ozellik $g 'kasif'); tester = (Ozellik $g 'tester')
            paralel = $(if ($paralelGorev.ContainsKey([string]$g.id)) { $ph = $paralelGorev[[string]$g.id]; [ordered]@{ kim = $ph.kim; emir = $ph.emir; baslangic = $ph.baslangic; adim_sayisi = $ph.adim_sayisi; durum = $ph.durum } } else { $null })
            sahip = $(if ($AktifAsamalar -contains $asama) { Gorev-Rolu $g }
                elseif ($asama -eq 'yardim_bekliyor') {
                    $yi = [string](Ozellik $g 'yardim_isteyen')
                    if (-not $yi -and (Ozellik $g 'yardim_donus_asama')) { $kopya = $g.PSObject.Copy(); $kopya.asama = [string](Ozellik $g 'yardim_donus_asama'); $yi = Gorev-Rolu $kopya }
                    $yi
                } elseif ($asama -eq 'takildi') { 'sorun-giderici' } else { '' })
            donus_asama = $(if ($asama -eq 'takildi') { Ozellik $g 'takildi_asama' } elseif ($asama -like 'yardim*') { Ozellik $g 'yardim_donus_asama' } else { $null })
            token = $(if ($gorevToken.ContainsKey([string]$g.id)) { $gorevToken[[string]$g.id] } else { 0 })
        }
        $bilgi.etiket = Durum-Etiketi-Bul $g $ad $false
        $bilgi.kart = $kart
        }
        # Anlık alanlar (yalnız kart üretebilen aşamada "işleniyor" aranır: Test-PendingCardPossible)
        $isleniyor = $false
        if ($bilgi.kart_olabilir) { $isleniyor = Gorev-Isleniyor-mi $g }
        $gid = [string]$g.id
        $kart['isleniyor'] = $isleniyor
        $kart['durum_etiketi'] = $(if ($isleniyor) { 'İşleniyor' } else { $bilgi.etiket })
        if ($bilgi.tip -eq 'yaratici') { $kart['ana_asama'] = Yaratici-Ana-Asama $g }
        $kart['aktif'] = [bool](($calisiyor -and $aktif.id -eq $g.id) -or ($paralelGorev.ContainsKey($gid) -and $paralelGorev[$gid].calisiyor))
        $kart['cozuluyor'] = [bool]($cozumGorev -and $cozumGorev.id -eq $g.id)
        $kart['paralel'] = $(if ($paralelGorev.ContainsKey($gid)) { $ph = $paralelGorev[$gid]; [ordered]@{ kim = $ph.kim; emir = $ph.emir; baslangic = $ph.baslangic; adim_sayisi = $ph.adim_sayisi; durum = $ph.durum } } else { $null })
        $kart['token'] = $(if ($gorevToken.ContainsKey($gid)) { $gorevToken[$gid] } else { 0 })
        $kartlar.Add($kart)
    }

    # ---- bildirimler, günlük, kilitler, projeler
    $bildirimler = New-Object Collections.Generic.List[object]
    $satirlar = Kuyruk-Oku (Join-Path $YolDurum 'bildirimler.jsonl') 15
    for ($i = $satirlar.Count - 1; $i -ge 0; $i--) {
        try {
            $b = $satirlar[$i] | ConvertFrom-Json
            $bildirimler.Add([ordered]@{ zaman = $b.zaman; baslik = $b.baslik; metin = $b.metin; onem = $b.onem })
        } catch {}
    }
    $gunluk = Kuyruk-Oku (Join-Path $YolGunluk ('ekip-{0}.log' -f $simdi.ToString('yyyyMMdd'))) 40
    $aktifKilitler = New-Object Collections.Generic.List[object]
    if ($kilitler) {
        foreach ($p in $kilitler.PSObject.Properties) {
            $b = Tarih (Ozellik $p.Value 'bitis')
            if ($b -and $b -gt $simdi) { $aktifKilitler.Add([ordered]@{ anahtar = $p.Name; neden = $p.Value.neden; bitis = $p.Value.bitis }) }
        }
    }
    $projeler = New-Object Collections.Generic.List[object]
    # E05b: projects through the record boundary (legacy view: projeler / ad / klasor); a rejected file shows no projects
    $pj = $null; try { $pj = Read-JsonCached (Join-Path $Kok 'projeler.json') 'project' } catch {}
    if ($pj) { foreach ($x in @($pj.projeler)) { if ($x) { $projeler.Add([ordered]@{ ad = $x.ad; klasor = $x.klasor }) } } }

    $makineler = New-Object Collections.Generic.List[object]
    if ($ayar -and $ayar.altyapi) { foreach ($m in @($ayar.altyapi.makineler)) { if ($m) { $makineler.Add([ordered]@{ ad = $m.ad; ip = $m.ip; aciklama = $m.aciklama }) } } }
    $sinir = [ordered]@{ claude = 0; codex = 0; gemini = 0 }
    if ($ayar -and $ayar.gunluk_sinir) { foreach ($k in @('claude', 'codex', 'gemini')) { $sinir[$k] = [int](Ozellik $ayar.gunluk_sinir $k) } }
    $duyurular = New-Object Collections.Generic.List[object]
    $dsat = Kuyruk-Oku (Join-Path $YolDurum 'duyurular.jsonl') 10
    for ($i = $dsat.Count - 1; $i -ge 0; $i--) { try { $duyurular.Add(($dsat[$i] | ConvertFrom-Json)) } catch {} }

    return [ordered]@{
        zaman = $simdi.ToString('o')
        kok = $Kok
        dongu = [ordered]@{
            saglik = $saglik; calisiyor = [bool]($calisiyor -or $cozumGorev -or $ctoCalisiyor -or @($paralelHatlar | Where-Object { $_.calisiyor }).Count); duraklatildi = $duraklatildi
            durdur_metni = $(if ($duraklatildi) { (Metin-Oku $durdurYolu 500).Trim() } else { '' })
            kalp_durum = $kalpDurum; kalp_zaman = (Ozellik $kalp 'zaman'); kalp_gorev = $kalpGorev; kalp_adim = $kalpAdim
            yas_sn = $yasSn; pid = $kalpPid; pid_canli = $pidCanli; bekci_dk = $bekciDk
            aktif_gorev = $(if ($aktif) { $aktif.id } else { '' })
            paralel = @($paralelHatlar | ForEach-Object { [ordered]@{ gorev = $_.gorev; kim = $_.kim; emir = $_.emir; baslangic = $_.baslangic; adim_sayisi = $_.adim_sayisi; durum = $_.durum; calisiyor = $_.calisiyor } })
            paralel_etkin = [bool](-not ($ayar -and $ayar.paralel -and $ayar.paralel.etkin -eq $false))
            paralel_en_fazla = $(if ($ayar -and $ayar.paralel -and $ayar.paralel.en_fazla) { [int]$ayar.paralel.en_fazla } else { 2 })
        }
        roller = $roller
        gorevler = $kartlar
        sayaclar = [ordered]@{
            tarih = $sayac.tarih; tamamlanan = [int](Ozellik $sayac 'tamamlanan'); takilan = [int](Ozellik $sayac 'takilan')
            claude = [int](Ozellik $sayac 'claude'); codex = [int](Ozellik $sayac 'codex'); gemini = [int](Ozellik $sayac 'gemini')
            sinir = $sinir
            pay = $(
                $cp = & $script:ClaudeShareNow $ayar
                if ($cp -and $null -ne $cp.left) { [ordered]@{ claude = [ordered]@{ kalan = $cp.left; hafta = $cp.leftWeek; ayrilan = $cp.reserve; kapali = $cp.blocked; acilis = $(if ($cp.opens) { $cp.opens.ToString('o') } else { $null }) } } } else { $null })
        }
        kilitler = $aktifKilitler
        bildirimler = $bildirimler
        gunluk = $gunluk
        projeler = $projeler
        makineler = $makineler
        duyurular = $duyurular
        eposta_kurulu = $epostaKurulu
        model_katalogu = (& $script:SelectModelCatalog $ayar ([bool]$AktifKat.gizli))
        yonetim = (Yonetim-Ozeti $ayar $ctoCalisiyor)
        kat = [ordered]@{ id = $AktifKatId; ad = [string]$AktifKat.ad; kisa_ad = [string]$AktifKat.kisa_ad; renk = [string]$AktifKat.renk; simge = [string]$AktifKat.simge; kat_no = $AktifKat.kat_no; sirket = (Bina-Bilgisi); kat_sayisi = @(Katlar-Listesi).Count }
        yazismalar = (Yazisma-Listesi $AktifKatId 12)
        ofis = (Ofis-Durumu $ayar $duraklatildi)
        ana_ofis = $(if ($AktifKatId -ne 'ana') { Ana-Ofis $ayar } else { $null })
        yaratici = $(if (Yaratici-Katinda-mi $kadro) { $ya = Yaratici-Ayar-Oku $ayar; [ordered]@{ revizyon_siniri = $ya.revizyon_siniri; varsayilan_proje = $ya.varsayilan_proje; kopru = [bool]$ya.ana_ofis_yolu } } else { $null })
        uzak = [bool]$script:IstekUzak
        sorun_giderici = [ordered]@{
            etkin = [bool]($ayar -and $ayar.roller -and (Ozellik $ayar.roller 'sorun-giderici') -and -not ($ayar.sorun_giderici -and $ayar.sorun_giderici.etkin -eq $false))
            en_fazla = $(if ($ayar -and $ayar.sorun_giderici -and $ayar.sorun_giderici.gorev_basina_en_fazla) { [int]$ayar.sorun_giderici.gorev_basina_en_fazla } else { 2 })
        }
        # Ekip içi yardım hakkı sınırı (görev ayrıntısındaki "Yardım hakkı: n/S"): katın kendi ayarı, yoksa 20
        yardimlasma = [ordered]@{ en_fazla = $(if ($ayar -and $ayar.yardimlasma -and [int](Ozellik $ayar.yardimlasma 'gorev_basina_en_fazla') -gt 0) { [int](Ozellik $ayar.yardimlasma 'gorev_basina_en_fazla') } else { 20 }) }
    }
}
# Görevin çalışma klasöründeki dosyalar (uzman ve altyapı işlerinin teslimleri; önizleme /onizle üzerinden)
function Cikti-Listesi([string]$Id) {
    $l = New-Object Collections.Generic.List[object]
    $wt = Join-Path (Join-Path $Kok 'calisma') $Id
    if (-not [IO.Directory]::Exists($wt) -or [IO.File]::Exists((Join-Path $wt '.git'))) { return , $l }
    $tum = @(Get-ChildItem -LiteralPath $wt -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\(\.git|node_modules|__pycache__)\\' })
    $sirali = @($tum | Sort-Object @{ e = { if ($_.FullName -like "$wt\cikti\*") { 0 } else { 1 } } }, FullName | Select-Object -First 400)
    foreach ($f in $sirali) {
        $l.Add([ordered]@{ yol = ($f.FullName.Substring($wt.Length + 1) -replace '\\', '/'); boyut = $f.Length; zaman = $f.LastWriteTime.ToString('o'); uzanti = $f.Extension.ToLowerInvariant() })
    }
    return , $l
}

# ---------------------------------------------------------------- görev ayrıntısı ve dosyaları
function Dosya-Listesi([string]$Klasor, [string]$Onek) {
    $l = New-Object Collections.Generic.List[object]
    if (-not [IO.Directory]::Exists($Klasor)) { return , $l }
    foreach ($f in @(Get-ChildItem -LiteralPath $Klasor -File | Where-Object { $_.Extension -in @('.md', '.txt', '.diff') } | Sort-Object Name)) {
        $l.Add([ordered]@{ ad = $f.Name; yol = ($Onek + $f.Name); boyut = $f.Length; zaman = $f.LastWriteTime.ToString('o') })
    }
    return , $l
}
function Gorev-Ayrinti([string]$Id) {
    $gk = Gorev-Klasoru-Bul $Id
    $g = Read-RecordView (Join-Path $gk 'durum.json') 'task'
    $turlar = New-Object Collections.Generic.List[object]
    $turKlasorleri = @(Get-ChildItem -LiteralPath $gk -Directory | Where-Object { $_.Name -match '^tur\d+$' } | Sort-Object { [int]$_.Name.Substring(3) })
    foreach ($td in $turKlasorleri) {
        $turlar.Add([ordered]@{ no = [int]$td.Name.Substring(3); dosyalar = (Dosya-Listesi $td.FullName "$($td.Name)/") })
    }
    $sorular = Join-Path $gk 'sorular.md'
    $cozumler = New-Object Collections.Generic.List[object]
    foreach ($f in @(Get-ChildItem -LiteralPath $gk -Filter 'cozum-*.md' -File -ErrorAction SilentlyContinue | Sort-Object { [int]($_.BaseName -replace '\D', '') })) {
        $cozumler.Add([ordered]@{ ad = $f.Name; zaman = $f.LastWriteTime.ToString('o'); md = (Metin-Oku $f.FullName 60000) })
    }
    # Ekip içi yardım: istekler, Engineering Managerʼın kararları ve gelen yardımlar (yardim.ps1)
    $yardimlar = New-Object Collections.Generic.List[object]
    foreach ($f in @(Get-ChildItem -LiteralPath $gk -Filter 'yardim-*.md' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)) {
        $yardimlar.Add([ordered]@{ ad = $f.Name; zaman = $f.LastWriteTime.ToString('o'); md = (Metin-Oku $f.FullName 60000) })
    }
    $katYazismalari = New-Object Collections.Generic.List[object]
    $yids = @(); if ($g) { $yids = @(Ozellik $g 'kat_yazismalari' | Where-Object { $_ }); $yz = [string](Ozellik $g 'yazisma'); if ($yz) { $yids += $yz } }
    foreach ($yid in $yids) { try { $katYazismalari.Add((Yazisma-Ayrinti ([string]$yid))) } catch {} }
    $yaratici = $null
    if ($g -and (Gorev-Tipi $g) -eq 'yaratici') {
        $dokumanlar = [ordered]@{}
        foreach ($ad in @('gorev.md', 'fikir.md', 'elestiri.md', 'poc-plan.md', 'maliyet.md', 'karar.md', 'teslim.json', 'teslim.md', 'ana-ofis-ciktisi.md', 'uygulama-ciktisi.md', 'puanlama.md', 'sonuc.md')) {
            $dokumanlar[$ad] = Metin-Oku (Join-Path $gk $ad) 200000
        }
        $kayit = New-Object Collections.Generic.List[object]
        $kd = Join-Path $gk 'kayitlar'
        if ([IO.Directory]::Exists($kd)) {
            foreach ($f in @(Get-ChildItem -LiteralPath $kd -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.md', '.txt') } | Sort-Object FullName | Select-Object -First 400)) {
                $kayit.Add([ordered]@{ ad = $f.Name; yol = ($f.FullName.Substring($gk.Length + 1) -replace '\\', '/'); boyut = $f.Length; zaman = $f.LastWriteTime.ToString('o') })
            }
        }
        $ayarY = Kat-Ayar-Oku
        $yaratici = [ordered]@{
            dokumanlar = $dokumanlar; geri_bildirimler = @(Ozellik $g 'geri_bildirimler' | Where-Object { $_ }); revizyon_siniri = (Yaratici-Ayar-Oku $ayarY).revizyon_siniri
            ana_asama = (Yaratici-Ana-Asama $g); ana_panel = (Ana-Ofis $ayarY).panel; ana_kok = (Ana-Kok $ayarY $g); kayitlar = $kayit
            onceki_teslimler = @(Ozellik $g 'onceki_teslimler' | Where-Object { $_ })
        }
    }
    # Teslim kartı (#0142): beş bölüm, teslim klasörü (gizli katta hiç yok), GitHub dışı dosyalar; görünen durum adı
    $teslim = $null; $isleniyor = $false; $durumEtiketi = ''
    if ($g) {
        $isleniyor = Gorev-Isleniyor-mi $g
        $durumEtiketi = Durum-Etiketi-Bul $g (Asama-Adi-Bul $g) $isleniyor
        if (Teslim-Hazir-mi) { try { $teslim = Teslim-Panel-Bilgisi $g $gk ([bool]($AktifKat -and $AktifKat.gizli)) } catch {} }
    }
    # Birleştir (#0142): düğme görünür mü (uygun), görünmüyorsa neden, son sonuç (son)
    $birlestir = $null
    if ($g -and (Birlestir-Hazir-mi)) { try { $birlestir = Birlestir-Panel-Bilgisi $g (Kat-Ayar-Oku) } catch {} }
    return [ordered]@{
        teslim = $teslim
        birlestir = $birlestir
        durum_etiketi = $durumEtiketi
        isleniyor = $isleniyor
        kat_yazismalari = $katYazismalari
        canliya_alim_md = (Metin-Oku (Join-Path $gk 'canliya-alim.md') 60000)
        yaratici = $yaratici
        yardimlar = $yardimlar
        yonlendirme_md = (Metin-Oku (Join-Path $gk 'yonlendirme.md') 60000)
        cozumler = $cozumler
        durum = $g
        asama_adi = $(if ($g) { Asama-Adi-Bul $g } else { '' })
        tip = $(if ($g) { Gorev-Tipi $g } else { 'yazilim' })
        ciktilar = (Cikti-Listesi $Id)
        sonuc_md = (Metin-Oku (Join-Path $gk 'sonuc.md') 100000)
        kesif_md = (Metin-Oku (Join-Path $gk 'kesif.md') 50000)
        gereksinimler_md = (Metin-Oku (Join-Path $gk 'gereksinimler.md') 100000)
        gorev_md = (Metin-Oku (Join-Path $gk 'gorev.md') 200000)
        plan_md = (Metin-Oku (Join-Path $gk 'plan.md') 200000)
        plan_gecersiz_md = (Metin-Oku (Join-Path $gk 'plan-gecersiz.md') 100000)
        sorular_md = (Metin-Oku $sorular 100000)
        sorular_zaman = $(if ([IO.File]::Exists($sorular)) { (New-Object IO.FileInfo $sorular).LastWriteTime.ToString('o') } else { $null })
        bekleyen_geri_bildirim = (Metin-Oku (Join-Path $gk 'bekleyen-geri-bildirim.md') 100000)
        turlar = $turlar
        kayitlar = (Dosya-Listesi (Join-Path $gk 'kayitlar') 'kayitlar/')
        ust_dosyalar = (Dosya-Listesi $gk '')
    }
}
function Gorev-Dosyasi-Oku([string]$Id, [string]$Yol) {
    $gk = Gorev-Klasoru-Bul $Id
    if ($Yol -notmatch '^((tur\d{1,3}|kayitlar(/revizyon-\d{1,2}/[a-z-]{2,40}-deneme-\d{1,2})?)/)?[A-Za-z0-9][A-Za-z0-9._-]{0,150}$' -or $Yol -match '\.\.') { throw 'HTTP:400:Geçersiz dosya yolu' }
    if ($Yol -notmatch '\.(md|txt|diff|err|json)$') { throw 'HTTP:400:Bu dosya türü gösterilmiyor' }
    $tam = Join-Path $gk ($Yol -replace '/', '\')
    if (-not [IO.File]::Exists($tam)) { throw 'HTTP:404:Dosya bulunamadı' }
    # #0297 G03: same on-disk boundary as the preview (no junction / symlink out of the task folder)
    if (-not (& $script:PathStaysInside $gk $tam)) { throw 'HTTP:403:Görev klasörü dışına çıkan bağlantı' }
    return (Metin-Oku $tam 400000)
}

# ---------------------------------------------------------------- dış süreçler
function Surec-Cikti([string]$Exe, [string]$Argumanlar, [string]$Klasor, [int]$ZamanAsimiSn = 60) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = $Argumanlar
    $psi.WorkingDirectory = $Klasor
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $Utf8
    $psi.StandardErrorEncoding = $Utf8
    $p = [Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync()
    $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($ZamanAsimiSn * 1000)) {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id 2>&1 | Out-Null } catch {} finally { $ErrorActionPreference = $eap }
        [void]$p.WaitForExit(5000)
        return [pscustomobject]@{ kod = -1; cikti = ''; hata = "zaman aşımı ($ZamanAsimiSn sn)" }
    }
    $p.WaitForExit()
    return [pscustomobject]@{ kod = $p.ExitCode; cikti = $o.Result; hata = $e.Result }
}
function Ps-Tirnak([string]$Metin) {
    # PowerShell tek tırnak dizesi; Unicode tek tırnaklar (‘ ’ ‚ ‛) da dizeyi kapatabildiği için ikilenir
    $temiz = $Metin -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', ''
    return "'" + ($temiz -replace '([‘’‚‛''])', '$1$1') + "'"
}
function Betik-Calistir([string]$Betik, [string]$ArgMetni, [int]$ZamanAsimiSn = 120) {
    $yol = Join-Path $KodKok $Betik
    if (-not [IO.File]::Exists($yol)) { throw "HTTP:500:Betik bulunamadı: $Betik" }
    $komut = @"
`$ErrorActionPreference = 'Stop'
`$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try {
    & $(Ps-Tirnak $yol) $ArgMetni
    exit 0
} catch {
    [Console]::Out.WriteLine('HATA: ' + `$_.Exception.Message)
    exit 1
}
"@
    $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($komut))
    Ofis-Kayit "Çalıştırılıyor: $Betik $(if ($ArgMetni.Length -gt 160) { $ArgMetni.Substring(0, 160) + '…' } else { $ArgMetni })"
    $s = Surec-Cikti $PsExe "-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $b64" $Kok $ZamanAsimiSn
    $cikti = (([string]$s.cikti) -replace "`r", '').Trim()
    $hata = (([string]$s.hata) -replace "`r", '').Trim()
    if ($hata -match '^#< CLIXML') { $hata = '' }
    $basarili = ($s.kod -eq 0)
    $mesaj = ''
    if (-not $basarili) {
        $m = [regex]::Match($cikti, '(?m)^HATA: (.+)$')
        if ($m.Success) { $mesaj = $m.Groups[1].Value } elseif ($hata) { $mesaj = $hata } else { $mesaj = "çıkış kodu $($s.kod)" }
    }
    Ofis-Kayit ("Bitti: {0} (kod {1}) {2}" -f $Betik, $s.kod, $mesaj)
    return [ordered]@{ basarili = $basarili; cikti = $cikti; hata = $mesaj }
}
function Git-Cikti([string]$Klasor, [string]$ArgMetni) {
    $s = Surec-Cikti 'git' ("-c core.quotepath=off --no-pager -C `"$Klasor`" $ArgMetni") $Klasor 30
    return $s
}
function Diff-Uret([string]$Id) {
    $gk = Gorev-Klasoru-Bul $Id
    $g = Read-RecordView (Join-Path $gk 'durum.json') 'task'
    if (-not $g) { throw 'HTTP:404:Görev durumu okunamadı' }
    if (Altyapi-Mi $g) { return '# Bu bir sunucu / kurulum talebi; git diff yok. Yapılanlar için Turlar sekmesindeki uygulama ve doğrulama raporlarına bak.' }
    if ((Gorev-Tipi $g) -eq 'uzman') { return '# Bu bir uzman işi; git diff yok. Teslimler için Çıktılar sekmesine bak.' }
    $temel = [string](Ozellik $g 'temel_commit')
    $dal = [string](Ozellik $g 'dal')
    $wt = [string](Ozellik $g 'calisma_klasoru')
    $proje = [string](Ozellik $g 'klasor')
    if (-not $temel) { return 'Bu görev henüz bir çalışma dalı açmadı; gösterilecek diff yok.' }
    if ($temel -notmatch '^[0-9a-f]{7,40}$') { throw 'HTTP:400:Geçersiz temel commit' }
    if ($dal -and $dal -notmatch '^[A-Za-z0-9._/-]+$') { throw 'HTTP:400:Geçersiz dal adı' }
    $baslik = ''; $s = $null; $ek = ''
    if ($wt -and [IO.Directory]::Exists($wt) -and -not (Ozellik $g 'calisma_klasoru_kaldirildi')) {
        $baslik = "# Çalışma klasöründeki güncel değişiklikler ($temel..çalışma ağacı)"
        $s = Git-Cikti $wt "diff --no-color $temel"
        $yeni = Git-Cikti $wt 'ls-files --others --exclude-standard'
        $yeniler = @(([string]$yeni.cikti) -split "`r?`n" | Where-Object { $_.Trim() })
        if ($yeniler.Count -gt 0) { $ek = "`n# Henüz git'e eklenmemiş yeni dosyalar:`n" + (($yeniler | ForEach-Object { "#   $_" }) -join "`n") }
    } elseif ($dal -and $proje -and [IO.Directory]::Exists($proje)) {
        $baslik = "# $dal dalı ($temel..$dal)"
        $s = Git-Cikti $proje "diff --no-color $temel $dal"
    } else {
        return 'Çalışma klasörü ya da dal bulunamadı.'
    }
    if ($s.kod -ne 0) { return "$baslik`n# git hata verdi: $($s.hata)" }
    $metin = [string]$s.cikti
    if (-not $metin.Trim()) { $metin = '# (değişiklik yok)' }
    $sinir = 600000
    if ($metin.Length -gt $sinir) { $metin = $metin.Substring(0, $sinir) + "`n# … diff $sinir karakterde kesildi" }
    return "$baslik$ek`n$metin"
}

# ---------------------------------------------------------------- eylemler
function Govde-Coz([string]$Govde) {
    if (-not $Govde -or -not $Govde.Trim()) { return [pscustomobject]@{} }
    try { return ($Govde | ConvertFrom-Json) } catch { throw 'HTTP:400:İstek gövdesi JSON değil' }
}
function Metin-Alani($Nesne, [string]$Ad, [int]$EnFazla, [switch]$Zorunlu) {
    $v = [string](Ozellik $Nesne $Ad)
    $v = $v.Trim()
    if ($Zorunlu -and -not $v) { throw "HTTP:400:'$Ad' alanı boş olamaz" }
    if ($v.Length -gt $EnFazla) { throw "HTTP:400:'$Ad' çok uzun (en fazla $EnFazla karakter)" }
    return $v
}
function Liste-Alani($Nesne, [string]$Ad, [int]$Adet, [int]$EnFazla) {
    $l = @()
    foreach ($x in @(Ozellik $Nesne $Ad)) {
        $s = ([string]$x).Trim()
        if (-not $s) { continue }
        if ($s.Length -gt $EnFazla) { throw "HTTP:400:'$Ad' içinde çok uzun satır var (en fazla $EnFazla karakter)" }
        $l += $s
    }
    if ($l.Count -gt $Adet) { throw "HTTP:400:'$Ad' en fazla $Adet satır olabilir" }
    return , $l
}
function Eylem-GorevEkle($Veri) {
    $proje = Metin-Alani $Veri 'proje' 400 -Zorunlu
    $baslik = Metin-Alani $Veri 'baslik' 120 -Zorunlu
    $aciklama = Metin-Alani $Veri 'aciklama' 8000 -Zorunlu
    $kabul = Liste-Alani $Veri 'kabul' 20 500
    $dogrulama = Liste-Alani $Veri 'dogrulama' 10 300
    $oncelik = [int](Ozellik $Veri 'oncelik')
    if ($oncelik -lt 1 -or $oncelik -gt 3) { $oncelik = 2 }
    $a = @('-Proje', (Ps-Tirnak $proje), '-Baslik', (Ps-Tirnak $baslik), '-Aciklama', (Ps-Tirnak $aciklama))
    if ($kabul.Count -gt 0) { $a += '-Kabul'; $a += ('@(' + (($kabul | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    if ($dogrulama.Count -gt 0) { $a += '-Dogrulama'; $a += ('@(' + (($dogrulama | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    $a += '-Oncelik'; $a += [string]$oncelik
    $r = Betik-Calistir 'gorev-ekle.ps1' ($a -join ' ')
    $m = [regex]::Match([string]$r.cikti, 'Görev eklendi: (\S+)')
    if ($m.Success) { $r['id'] = $m.Groups[1].Value }
    return $r
}
# "İş ver": türü seçilmemiş iş; Engineering Manager okur ve kime vereceğine kendisi karar verir (is-ver.ps1, yonlendirme.ps1)
function Eylem-IsVer($Veri) {
    $baslik = Metin-Alani $Veri 'baslik' 120 -Zorunlu
    $aciklama = Metin-Alani $Veri 'aciklama' 8000 -Zorunlu
    $ipucu = Metin-Alani $Veri 'ipucu' 400
    $rol = Metin-Alani $Veri 'rol' 40
    $kabul = Liste-Alani $Veri 'kabul' 20 500
    $dogrulama = Liste-Alani $Veri 'dogrulama' 10 300
    $oncelik = [int](Ozellik $Veri 'oncelik')
    if ($oncelik -lt 1 -or $oncelik -gt 3) { $oncelik = 2 }
    if ($rol -and $rol -notmatch '^[a-z][a-z0-9-]{1,39}$') { throw 'HTTP:400:Geçersiz çalışan anahtarı' }
    $a = @('-Baslik', (Ps-Tirnak $baslik), '-Aciklama', (Ps-Tirnak $aciklama))
    if ($ipucu) { $a += '-Ipucu'; $a += (Ps-Tirnak $ipucu) }
    if ($rol) { $a += '-Rol'; $a += (Ps-Tirnak $rol) }
    if ($kabul.Count -gt 0) { $a += '-Kabul'; $a += ('@(' + (($kabul | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    if ($dogrulama.Count -gt 0) { $a += '-Dogrulama'; $a += ('@(' + (($dogrulama | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    $a += '-Oncelik'; $a += [string]$oncelik
    $r = Betik-Calistir 'is-ver.ps1' ($a -join ' ')
    $m = [regex]::Match([string]$r.cikti, 'İş eklendi: (\S+)')
    if ($m.Success) { $r['id'] = $m.Groups[1].Value }
    return $r
}
function Eylem-TalepEkle($Veri) {
    $baslik = Metin-Alani $Veri 'baslik' 120 -Zorunlu
    $aciklama = Metin-Alani $Veri 'aciklama' 8000 -Zorunlu
    $hedef = Liste-Alani $Veri 'hedef' 20 80
    $kabul = Liste-Alani $Veri 'kabul' 20 500
    $dogrulama = Liste-Alani $Veri 'dogrulama' 10 300
    $oncelik = [int](Ozellik $Veri 'oncelik')
    if ($oncelik -lt 1 -or $oncelik -gt 3) { $oncelik = 2 }
    $a = @('-Baslik', (Ps-Tirnak $baslik), '-Aciklama', (Ps-Tirnak $aciklama))
    if ($hedef.Count -gt 0) { $a += '-Hedef'; $a += ('@(' + (($hedef | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    if ($kabul.Count -gt 0) { $a += '-Kabul'; $a += ('@(' + (($kabul | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    if ($dogrulama.Count -gt 0) { $a += '-Dogrulama'; $a += ('@(' + (($dogrulama | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    $a += '-Oncelik'; $a += [string]$oncelik
    $r = Betik-Calistir 'talep-ekle.ps1' ($a -join ' ')
    $m = [regex]::Match([string]$r.cikti, 'Talep eklendi: (\S+)')
    if ($m.Success) { $r['id'] = $m.Groups[1].Value }
    return $r
}
function Eylem-UzmanEkle($Veri) {
    $baslik = Metin-Alani $Veri 'baslik' 120 -Zorunlu
    $aciklama = Metin-Alani $Veri 'aciklama' 8000 -Zorunlu
    $rol = Metin-Alani $Veri 'rol' 40
    $klasor = Metin-Alani $Veri 'klasor' 400
    $kabul = Liste-Alani $Veri 'kabul' 20 500
    $dogrulama = Liste-Alani $Veri 'dogrulama' 10 300
    $oncelik = [int](Ozellik $Veri 'oncelik')
    if ($oncelik -lt 1 -or $oncelik -gt 3) { $oncelik = 2 }
    if ($rol -and $rol -notmatch '^[a-z][a-z0-9-]{1,39}$') { throw 'HTTP:400:Geçersiz çalışan anahtarı' }
    $a = @('-Baslik', (Ps-Tirnak $baslik), '-Aciklama', (Ps-Tirnak $aciklama))
    if ($rol) { $a += '-Rol'; $a += (Ps-Tirnak $rol) }
    if ($klasor) { $a += '-Klasor'; $a += (Ps-Tirnak $klasor) }
    if ($kabul.Count -gt 0) { $a += '-Kabul'; $a += ('@(' + (($kabul | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    if ($dogrulama.Count -gt 0) { $a += '-Dogrulama'; $a += ('@(' + (($dogrulama | ForEach-Object { Ps-Tirnak $_ }) -join ', ') + ')') }
    $a += '-Oncelik'; $a += [string]$oncelik
    $r = Betik-Calistir 'uzman-ekle.ps1' ($a -join ' ')
    $m = [regex]::Match([string]$r.cikti, 'İş eklendi: (\S+)')
    if ($m.Success) { $r['id'] = $m.Groups[1].Value }
    return $r
}
# /onizle/<önizleme anahtarı>/<görev no>/<göreli yol> : görevin çalışma klasöründeki teslimleri gösterir (salt okunur).
# Anahtar URL'de olduğundan <img>, <iframe> ve göreli bağlantılar çalışır; HTML/SVG belgeleri CSP sandbox ile
# kökeni olmayan bir ortamda açılır (panel API'sine erişemez).
$script:IcerikTurleri = @{
    '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.gif' = 'image/gif'; '.webp' = 'image/webp'; '.svg' = 'image/svg+xml'
    '.ico' = 'image/x-icon'; '.bmp' = 'image/bmp'; '.html' = 'text/html; charset=utf-8'; '.htm' = 'text/html; charset=utf-8'
    '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.json' = 'application/json; charset=utf-8'
    '.md' = 'text/plain; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8'; '.csv' = 'text/plain; charset=utf-8'; '.log' = 'text/plain; charset=utf-8'
    '.xml' = 'text/plain; charset=utf-8'; '.yaml' = 'text/plain; charset=utf-8'; '.yml' = 'text/plain; charset=utf-8'; '.ps1' = 'text/plain; charset=utf-8'
    '.py' = 'text/plain; charset=utf-8'; '.sql' = 'text/plain; charset=utf-8'; '.pdf' = 'application/pdf'; '.mp3' = 'audio/mpeg'; '.wav' = 'audio/wav'
    '.mp4' = 'video/mp4'; '.webm' = 'video/webm'; '.woff2' = 'font/woff2'; '.ttf' = 'font/ttf'
}
# #0297 G03: does $Tam stay inside $Kok on disk, not only lexically? Every existing segment below $Kok is checked; a reparse point
# (junction, directory or file symlink) is allowed only when its target also resolves inside $Kok, and the target is checked the
# same way (a link to a link that leaves the root is refused; depth limit 8). Unreadable attributes / targets -> $false (fail
# closed). Script block, not a function (no new engine function name). The callers check again after opening the file, which
# narrows (does not remove) the check-then-open window; a workspace writer racing a junction swap is the residual case.
$script:PathStaysInside = {
    param([string]$Kok, [string]$Tam, [int]$Derinlik = 0)
    if ($Derinlik -gt 8) { return $false }
    try { $kokT = [IO.Path]::GetFullPath($Kok).TrimEnd('\'); $tamT = [IO.Path]::GetFullPath($Tam).TrimEnd('\') } catch { return $false }
    if (-not $tamT.StartsWith($kokT + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $simdiki = $kokT
    foreach ($p in $tamT.Substring($kokT.Length + 1).Split('\')) {
        $simdiki = $simdiki + '\' + $p
        if (-not ([IO.File]::Exists($simdiki) -or [IO.Directory]::Exists($simdiki))) { return $false }
        $oz = 0
        try { $oz = [IO.File]::GetAttributes($simdiki) } catch { return $false }
        if (($oz -band [IO.FileAttributes]::ReparsePoint) -eq 0) { continue }
        $hedef = ''
        try { $hedef = [string](@((Get-Item -LiteralPath $simdiki -Force -ErrorAction Stop).Target) | Select-Object -First 1) } catch { return $false }
        if (-not $hedef) { return $false }
        if ($hedef.StartsWith('\??\') -or $hedef.StartsWith('\\?\')) { $hedef = $hedef.Substring(4) }
        if (-not [IO.Path]::IsPathRooted($hedef)) { $hedef = Join-Path (Split-Path -Parent $simdiki) $hedef }
        if (-not (& $script:PathStaysInside $kokT $hedef ($Derinlik + 1))) { return $false }
    }
    return $true
}
function Onizleme-Gonder($Akis, [string]$Yol) {
    $m = [regex]::Match($Yol, '^/onizle/([0-9a-f]{32,64})/(?:@([a-z0-9][a-z0-9-]{0,30})/)?(\d{4}-[A-Za-z0-9-]{1,60})/(.+)$')
    if (-not $m.Success -or $m.Groups[1].Value -cne $OnizlemeAnahtari) { Yanit-Metin $Akis 404 'Bulunamadı'; return }
    $katP = $m.Groups[2].Value; if (-not $katP) { $katP = 'ana' }
    try { Kat-Sec $katP } catch { Yanit-Metin $Akis 404 'Bulunamadı'; return }
    $wt = [IO.Path]::GetFullPath((Join-Path (Join-Path $Kok 'calisma') $m.Groups[3].Value))
    $parcalar = @($m.Groups[4].Value.Split('/') | ForEach-Object { [Uri]::UnescapeDataString($_) })
    foreach ($p in $parcalar) { if (-not $p -or $p -eq '.' -or $p -eq '..' -or $p -match '[\\:*?"<>|]') { Yanit-Metin $Akis 400 'Geçersiz yol'; return } }
    $tam = [IO.Path]::GetFullPath((Join-Path $wt ($parcalar -join '\')))
    if (-not $tam.StartsWith($wt + '\', [StringComparison]::OrdinalIgnoreCase) -or -not [IO.File]::Exists($tam)) { Yanit-Metin $Akis 404 'Bulunamadı'; return }
    # #0297 G03: a junction / symlink below the workspace that resolves outside it is refused (before and after opening)
    if (-not (& $script:PathStaysInside $wt $tam)) { Yanit-Metin $Akis 403 'Çalışma klasörü dışına çıkan bağlantı'; return }
    $fi = New-Object IO.FileInfo $tam
    if ($fi.Length -gt 40MB) { Yanit-Metin $Akis 413 'Dosya önizleme için çok büyük'; return }
    $uz = $fi.Extension.ToLowerInvariant()
    $tur = 'application/octet-stream'; if ($IcerikTurleri.ContainsKey($uz)) { $tur = $IcerikTurleri[$uz] }
    $baytlar = $null
    $fs = Paylasimli-Ac $tam
    try {
        if (-not (& $script:PathStaysInside $wt $tam)) { Yanit-Metin $Akis 403 'Çalışma klasörü dışına çıkan bağlantı'; return }
        if ($fs.Length -gt 40MB) { Yanit-Metin $Akis 413 'Dosya önizleme için çok büyük'; return }
        # #0297 preview race: a file that is still being written can shrink or be read short; read until EOF and send only the
        # bytes actually read (no zero padding up to the length seen at open time)
        $baytlar = New-Object byte[] $fs.Length; $okunan = 0
        while ($okunan -lt $baytlar.Length) { $n = $fs.Read($baytlar, $okunan, $baytlar.Length - $okunan); if ($n -le 0) { break }; $okunan += $n }
        if ($okunan -lt $baytlar.Length) { $kisa = New-Object byte[] $okunan; [Array]::Copy($baytlar, $kisa, $okunan); $baytlar = $kisa }
    } finally { $fs.Dispose() }
    $ek = @{ 'Content-Security-Policy' = "sandbox allow-scripts; frame-ancestors 'self'" }
    if ($tur -eq 'application/octet-stream') { $ek['Content-Disposition'] = 'attachment' }
    Yanit-Gonder $Akis 200 $tur $baytlar $ek
}
function Eylem-Yanit($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    $yanit = Metin-Alani $Veri 'yanit' 8000 -Zorunlu
    $gk = Gorev-Klasoru-Bul $id
    $g = Read-RecordView (Join-Path $gk 'durum.json') 'task'
    $f = Join-Path $gk 'gorev.md'
    if (-not [IO.File]::Exists($f)) { throw 'HTTP:404:gorev.md bulunamadı' }
    $mevcut = Metin-Oku $f
    $ek = "`n`n### Yanıt ({0})`n`n{1}`n" -f (Get-Date).ToString('dd.MM.yyyy HH:mm'), (($yanit -replace "`r`n", "`n").Trim())
    # ortak.ps1 > Metin-Yaz ile aynı biçim: UTF-8 (BOM'suz), geçici dosya + yedekli değiştirme
    $tmp = "$f.tmp"
    [IO.File]::WriteAllText($tmp, $mevcut.TrimEnd() + $ek, $Utf8)
    [IO.File]::Replace($tmp, $f, "$f.bak")
    Ofis-Kayit "Yanıt gorev.md'ye eklendi: $id"
    $not = 'Yanıt gorev.md dosyasına eklendi.'
    if ($g -and [string]$g.asama -eq 'bekliyor_kullanici') { $not += ' Ekip değişikliği görüp görevi yeniden planlayacak (genellikle 1 dakika içinde).' }
    return [ordered]@{ basarili = $true; cikti = $not; hata = '' }
}
function Eylem-Devam($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    $not = Metin-Alani $Veri 'not' 4000
    [void](Gorev-Klasoru-Bul $id)
    $a = '-Devam ' + (Ps-Tirnak $id)
    if ($not) { $a += ' -Not ' + (Ps-Tirnak $not) }
    return (Betik-Calistir 'durum.ps1' $a)
}
# Günlük hak sıfırlama (panel: "Günlük hak" çubukları ve "Bugün" kartındaki ↺): durum.ps1 -KotaSifirla ofisin kendi günlük çağrı
# sayacını ve aracın sınır kilitlerini sıfırlar, sınır yüzünden duran işleri sürdürür. Hesaptaki gerçek kota değişmez.
function Eylem-KotaSifirla($Veri) {
    $arac = (Metin-Alani $Veri 'arac' 10 -Zorunlu).ToLowerInvariant()
    if (@('claude', 'codex', 'gemini', 'hepsi') -notcontains $arac) { throw 'HTTP:400:Bilinmeyen araç (claude | codex | gemini | hepsi)' }
    return (Betik-Calistir 'durum.ps1' "-KotaSifirla $arac")
}
# Ekip içi yardım hakkını sıfırlama (panel: görev ayrıntısındaki "Yardım hakkını sıfırla ↺"): durum.ps1 -YardimSifirla görev kilidini
# alır (iş yürütülüyorsa dokunmaz), yedekler, sayacı sıfırlar; hak dolduğu için yanan deneme haklarını geri verir (yardim.ps1)
function Eylem-YardimSifirla($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    [void](Gorev-Klasoru-Bul $id)
    return (Betik-Calistir 'durum.ps1' ('-YardimSifirla ' + (Ps-Tirnak $id)))
}
# Panoda sürükle-bırak: görevi başka aşamaya taşır (durum.ps1 -Tasi > cozucu.ps1 Gorev-Asamaya-Tasi)
function Eylem-Tasi($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    $asama = Metin-Alani $Veri 'asama' 20 -Zorunlu
    if (@('yeni', 'plan', 'gelistirme', 'kontrol', 'tamamla') -notcontains $asama) { throw 'HTTP:400:Bu aşamaya taşınamaz' }
    $not = Metin-Alani $Veri 'not' 4000
    [void](Gorev-Klasoru-Bul $id)
    $a = '-Tasi ' + (Ps-Tirnak $id) + ' -Asama ' + $asama
    if ($not) { $a += ' -Not ' + (Ps-Tirnak $not) }
    return (Betik-Calistir 'durum.ps1' $a)
}
# Çalışana doğrudan komut (karakter kartı / görev ayrıntısı): durum.ps1 -Komut kaydeder (komut.ps1); iş hemen ilerleyecekse
# paralel hattı (paralel.ps1) bu sunucu görünmez pencerede başlatır
function Eylem-Komut($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    $kim = Sohbet-Rolu (Metin-Alani $Veri 'kim' 40 -Zorunlu)
    $emir = Metin-Alani $Veri 'emir' 10 -Zorunlu
    if (@('devam', 'devral') -notcontains $emir) { throw 'HTTP:400:Bilinmeyen komut (devam | devral)' }
    $not = Metin-Alani $Veri 'not' 4000
    [void](Gorev-Klasoru-Bul $id)
    $a = '-Komut ' + (Ps-Tirnak $id) + ' -Kim ' + (Ps-Tirnak $kim) + ' -Emir ' + $emir + ' -Baslatma'
    if ($not) { $a += ' -Not ' + (Ps-Tirnak $not) }
    $r = Betik-Calistir 'durum.ps1' $a
    if ($r.basarili -and ([string]$r.cikti -match '(?m)^PARALEL: (\d{4}-[A-Za-z0-9-]{1,60})\s*$')) {
        $gid = $Matches[1]
        $arg = '--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -Gorev {2} -Kim {3} -Komut {4}' -f $PsExe, (Join-Path $KodKok 'paralel.ps1'), $gid, $kim, $emir
        $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList $arg -WindowStyle Hidden -PassThru
        # Hat kendi kaydını yazana kadar panel "başlıyor" göstersin (paralel.ps1 aynı dosyayı günceller)
        $kl = Join-Path $YolDurum 'paralel'
        if (-not [IO.Directory]::Exists($kl)) { [void][IO.Directory]::CreateDirectory($kl) }
        $kf = Join-Path $kl "$gid.json"
        if (-not [IO.File]::Exists($kf)) {
            $on = [ordered]@{ pid = $p.Id; gorev = $gid; kim = $kim; emir = $emir; baslangic = (Get-Date).ToString('o'); zaman = (Get-Date).ToString('o'); durum = 'başlıyor'; adim = ''; asama = ''; adim_sayisi = 0 }
            try { [IO.File]::WriteAllText($kf, ($on | ConvertTo-Json -Compress), $Utf8) } catch {}
        }
        Ofis-Kayit "Paralel hat başlatıldı: $gid, $kim ($emir), PID $($p.Id)"
        $r.cikti = ([string]$r.cikti -replace '(?m)^PARALEL: .*$', 'Paralel hat başladı: iş ana sırayı beklemeden ilerliyor.').Trim()
        $r['paralel'] = $true
    }
    return $r
}
# ---------------------------------------------------------------- yönetim (CTO; yonetim.ps1 > durum\yonetim\)
function Yonetim-Ozeti($Ayar, [bool]$Calisiyor) {
    $kl = Join-Path $YolDurum 'yonetim'
    $son = $null; if ([IO.Directory]::Exists($kl)) { $son = Json-Oku (Join-Path $kl 'son.json') }
    $y = $null; if ($Ayar) { $y = Ozellik $Ayar 'yonetim' }
    $etkin = [bool]($Ayar -and $Ayar.roller -and (Ozellik $Ayar.roller 'cto') -and -not ($y -and $y.etkin -eq $false))
    return [ordered]@{
        etkin = $etkin; aralik_saat = $(if ($y -and $y.aralik_saat) { [int]$y.aralik_saat } else { 24 }); calisiyor = $Calisiyor
        istek = [IO.File]::Exists((Join-Path $kl 'istek'))
        zaman = (Ozellik $son 'zaman'); durum = (Ozellik $son 'durum'); ozet = (Ozellik $son 'ozet'); hata = (Ozellik $son 'hata')
        oneriler = @(Ozellik $son 'oneriler' | Where-Object { $_ }); ilke_sayisi = [int](Ozellik $son 'ilke_sayisi')
        oncelik_degisiklikleri = @(Ozellik $son 'oncelik_degisiklikleri' | Where-Object { $_ })
    }
}
function Yonetim-Bilgisi {
    $kl = Join-Path $YolDurum 'yonetim'
    $rapor = ''; $ad = ''; $ilkeler = ''; $sayi = 0
    if ([IO.Directory]::Exists($kl)) {
        $ilkeler = Metin-Oku (Join-Path $kl 'ekip-ilkeleri.md') 20000
        $raporlar = @([IO.Directory]::GetFiles($kl, 'degerlendirme-*.md') | Sort-Object -Descending)
        $sayi = $raporlar.Count
        if ($sayi) { $ad = [IO.Path]::GetFileName($raporlar[0]); $rapor = Metin-Oku $raporlar[0] 100000 }
    }
    return [ordered]@{ rapor_md = $rapor; rapor_adi = $ad; rapor_sayisi = $sayi; ilkeler_md = $ilkeler }
}
function Eylem-YonetimIste {
    $kl = Join-Path $YolDurum 'yonetim'
    if (-not [IO.Directory]::Exists($kl)) { [void][IO.Directory]::CreateDirectory($kl) }
    [IO.File]::WriteAllText((Join-Path $kl 'istek'), ("Panelden {0}ʼde istendi.`n" -f (Get-Date).ToString('dd.MM.yyyy HH:mm')), $Utf8)
    Ofis-Kayit 'CTO değerlendirmesi istendi.'
    return [ordered]@{ basarili = $true; cikti = 'CTO değerlendirmesi istendi: ofis boşalınca (sırada iş yokken) birkaç dakika içinde yapılır.'; hata = '' }
}
function Eylem-ParalelDurdur($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    [void](Gorev-Klasoru-Bul $id)
    return (Betik-Calistir 'durum.ps1' ('-ParalelDurdur ' + (Ps-Tirnak $id)))
}
function Eylem-Iptal($Veri) {
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    [void](Gorev-Klasoru-Bul $id)
    return (Betik-Calistir 'durum.ps1' ('-Iptal ' + (Ps-Tirnak $id)))
}
# Birleştir (#0142): uygunluk panelde denetlenir, asıl iş (geçici worktree, testler, main'i ilerletme) dakikalar sürebildiği için
# durum.ps1 -Birlestir arka planda başlatılır (panel sunucusu tek iş parçacıklı; beklerse bütün panel donar). Sonuç görev kaydına
# yazılır; panel GET /api/gorev > birlestir.son'u durum 'deneniyor' olmaktan çıkana kadar yoklar. İstekten yalnız görev no alınır.
function Eylem-Birlestir($Veri) {
    if (-not (Birlestir-Hazir-mi)) { throw "HTTP:503:Birleştir şu an kullanılamıyor (modül yüklenemedi: $($script:BirlestirYuklenemedi))" }
    $id = Metin-Alani $Veri 'id' 80 -Zorunlu
    if ($id -notmatch '^\d{4}(-[A-Za-z0-9-]{1,60})?$') { throw 'HTTP:400:Geçersiz görev' }
    if ($id -match '^\d{4}$') {
        $d = $null
        if ([IO.Directory]::Exists($YolGorev)) { $d = @(Get-ChildItem -LiteralPath $YolGorev -Directory | Where-Object { $_.Name -like "$id-*" } | Select-Object -First 1) }
        if (-not $d -or -not $d.Count) { throw 'HTTP:404:Görev bulunamadı' }
        $id = $d[0].Name
    }
    $gk = Gorev-Klasoru-Bul $id
    $g = Read-RecordView (Join-Path $gk 'durum.json') 'task'
    if (-not $g) { throw 'HTTP:404:Görev durumu okunamadı' }
    $ayarY = Kat-Ayar-Oku
    $u = Birlestir-Uygun $g $ayarY
    if (-not $u.uygun) { return [ordered]@{ basarili = $false; cikti = ''; hata = $u.neden; sonuc = (Birlestir-Son $g) } }
    Gizli-Baslat (Join-Path $KodKok 'durum.ps1') ('-Birlestir ' + $id) $AktifKatId
    Ofis-Kayit "Birleştir başlatıldı: $id"
    $sonuc = [ordered]@{ durum = 'deneniyor'; neden = 'Birleşik hal geçici klasörde deneniyor; testler koşuyor.'; main_commit = ''; gecen = 0; toplam = 0; cakisan = @(); zaman = (Get-Date).ToString('o') }
    return [ordered]@{ basarili = $true; cikti = 'Birleştir başladı. Testler geçerse dal main''e alınır; sonuç bu işin kartında görünecek.'; hata = ''; sonuc = $sonuc }
}
# ---------------------------------------------------------------- sohbet (çalışanlarla yazışma)
# Her mesaj durum\sohbet\<rol>.jsonl'a eklenir; yanıtı arka planda sohbet.ps1 yazar (salt okunur, rolün araç zinciriyle).
$script:YolSohbet = Join-Path $YolDurum 'sohbet'
function Sohbet-Rolu([string]$Rol) {
    if ($Rol -notmatch '^[a-z0-9-]{1,40}$') { throw 'HTTP:400:Geçersiz çalışan' }
    if (-not (Kadro-Bul (Kadro-Listesi) $Rol)) { throw 'HTTP:404:Kadroda böyle bir çalışan yok' }
    return $Rol
}
function Sohbet-Isleniyor([string]$Rol) {
    $f = Join-Path $YolSohbet "$Rol.isleniyor"
    if (-not [IO.File]::Exists($f)) { return $null }
    $t = Json-Oku $f
    $pidNo = [int](Ozellik $t 'pid')
    if ($pidNo -gt 0 -and (Get-Process -Id $pidNo -ErrorAction SilentlyContinue)) { return $t }
    if ($t -and (Tarih (Ozellik $t 'zaman')) -and ((Get-Date) - (Tarih (Ozellik $t 'zaman'))).TotalSeconds -lt 15) { return $t }   # süreç yeni başlıyor
    try { [IO.File]::Delete($f) } catch {}   # süreç ölmüş; işareti kaldır
    return $null
}
function Sohbet-Son([string]$Rol) {
    $l = Kuyruk-Oku (Join-Path $YolSohbet "$Rol.jsonl") 1 65536
    if ($l.Count -eq 0) { return $null }
    try { $m = $l[$l.Count - 1] | ConvertFrom-Json; return [ordered]@{ zaman = $m.zaman; kim = $m.kim } } catch { return $null }
}
function Sohbet-Oku([string]$Rol) {
    $Rol = Sohbet-Rolu $Rol
    $l = New-Object Collections.Generic.List[object]
    foreach ($s in (Kuyruk-Oku (Join-Path $YolSohbet "$Rol.jsonl") 80 262144)) { try { $l.Add(($s | ConvertFrom-Json)) } catch {} }
    $i = Sohbet-Isleniyor $Rol
    return [ordered]@{ rol = $Rol; mesajlar = $l; dusunuyor = [bool]$i; baslangic = (Ozellik $i 'zaman') }
}
function Eylem-Sohbet($Veri) {
    $rol = Sohbet-Rolu (Metin-Alani $Veri 'rol' 40 -Zorunlu)
    $mesaj = Metin-Alani $Veri 'mesaj' 4000 -Zorunlu
    if (Sohbet-Isleniyor $rol) { return [ordered]@{ basarili = $false; hata = 'Hâlâ önceki mesajına yanıt yazıyor; biraz bekle.' } }
    if (-not [IO.Directory]::Exists($YolSohbet)) { [void][IO.Directory]::CreateDirectory($YolSohbet) }
    $suren = @([IO.Directory]::GetFiles($YolSohbet, '*.isleniyor') | Where-Object { Sohbet-Isleniyor ([IO.Path]::GetFileNameWithoutExtension($_)) })
    if ($suren.Count -ge 3) { return [ordered]@{ basarili = $false; hata = 'Aynı anda en fazla 3 çalışan yanıt yazabilir; biri bitince yeniden dene.' } }
    $kayit = [ordered]@{ zaman = (Get-Date).ToString('o'); kim = 'sen'; metin = $mesaj } | ConvertTo-Json -Compress
    [IO.File]::AppendAllText((Join-Path $YolSohbet "$rol.jsonl"), $kayit + "`n", $Utf8)
    $isaret = Join-Path $YolSohbet "$rol.isleniyor"
    [IO.File]::WriteAllText($isaret, (([ordered]@{ pid = 0; zaman = (Get-Date).ToString('o') }) | ConvertTo-Json -Compress), $Utf8)
    $betik = Join-Path $OfisKok 'sohbet.ps1'
    $arg = '--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -Rol {2}' -f $PsExe, $betik, $rol
    $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList $arg -WindowStyle Hidden -PassThru
    if ([IO.File]::Exists($isaret)) { [IO.File]::WriteAllText($isaret, (([ordered]@{ pid = $p.Id; zaman = (Get-Date).ToString('o') }) | ConvertTo-Json -Compress), $Utf8) }
    Ofis-Kayit "Sohbet: $rol yanıt yazıyor (PID $($p.Id))"
    return [ordered]@{ basarili = $true }
}
function Eylem-SohbetTemizle($Veri) {
    $rol = Sohbet-Rolu (Metin-Alani $Veri 'rol' 40 -Zorunlu)
    if (Sohbet-Isleniyor $rol) { return [ordered]@{ basarili = $false; hata = 'Yanıt yazılırken temizlenemez; biraz bekle.' } }
    $f = Join-Path $YolSohbet "$rol.jsonl"
    if ([IO.File]::Exists($f)) { Move-Item -LiteralPath $f "$f.eski" -Force }
    return [ordered]@{ basarili = $true }
}

# Ofisi kapat: ekibi durum.ps1 ile duraklatır, DURDUR dosyasına "Ofis kapatıldı" yazar (panel bunu "herkes evde" diye gösterir).
# Döngü yalnızca DURDUR dosyasının varlığına bakar; açmak için /api/surdur (durum.ps1 -Surdur) yeterli.
function Eylem-OfisKapat {
    $r = Betik-Calistir 'durum.ps1' '-Duraklat'
    if ($r.basarili) {
        $metin = "Ofis kapatıldı (panelden), {0}. Ekip yeni iş almaz; açmak için panelde 'Ofisi aç' ya da durum.ps1 -Surdur.`n" -f (Get-Date).ToString('dd.MM.yyyy HH:mm')
        [IO.File]::WriteAllText((Join-Path $Kok 'DURDUR'), $metin, (New-Object Text.UTF8Encoding($false)))
        Ofis-Kayit 'Ofis kapatıldı (DURDUR yazıldı).'
    }
    return $r
}

# ---------------------------------------------------------------- karakter kartı (/api/karakter?rol=)
$script:RolIstemleri = @{
    lider = @('yonetici-yonlendirme.md', 'lider-plan.md', 'lider-kabul.md', 'lider-uzman-plan.md', 'lider-uzman-kabul.md', 'lider-altyapi-plan.md', 'lider-altyapi-kabul.md', 'yonetici-yardim.md')
    'sorun-giderici' = @('sorun-giderici.md', 'sorun-kategori.md'); gelistirici = @('gelistirici.md'); denetci = @('denetci.md')
    sistem = @('altyapi-uygulama.md', 'altyapi-dogrulama.md'); ag = @('altyapi-uygulama.md', 'altyapi-dogrulama.md')
    tester = @('qa-test.md', 'tester-inceleme.md', 'uzman-calisma.md'); ik = @('ik-ise-alim.md')
    urun = @('urun-analiz.md'); kasif = @('kasif-kesif.md'); frontend = @('gelistirici.md'); backend = @('gelistirici.md'); cto = @('cto-degerlendirme.md')
    danisman = @('danisman-gorev.md', 'danisman-claude.md'); iletisim = @('iletisim-gonder.md', 'iletisim-rapor.md', 'uzman-calisma.md')
    fikirci = @('fikirci.md'); elestirmen = @('elestirmen.md'); planlamaci = @('planlamaci.md'); maliyet = @('maliyet.md')
    'karar-verici' = @('karar-verici.md', 'teslim.md'); puanlayici = @('puanlayici.md')
}
$script:RolAdimlari = @{
    lider = @('İş ver yönlendirmesi', 'Plan ve iş dağılımı', 'Kabul / ret', 'Ekip içi yardım kararı'); 'sorun-giderici' = @('Takılan işi inceleme', 'Kök neden kategorisi')
    gelistirici = @('Geliştirme (tek başına ya da bir parça)'); denetci = @('Kod ve güvenlik denetimi (onay kapısı)'); sistem = @('Sunucu / kurulum uygulama', 'Doğrulama'); ag = @('Ağ uygulama', 'Doğrulama')
    tester = @('Yazılım işinde test (birim / entegrasyon)', 'Ek inceleme (test)', 'Uzman işi inceleme', 'Test işi'); ik = @('İşe alım')
    urun = @('Gereksinim analizi (kabul ölçütleri)'); kasif = @('Kod tabanı keşfi'); frontend = @('Önyüz geliştirme parçası'); backend = @('Arka uç geliştirme parçası')
    cto = @('Yönetim değerlendirmesi (ofis boştayken)', 'Ekip ilkeleri', 'Önceliklendirme', 'İş önerisi')
    danisman = @('Tek parça iş: terminal ajanı (Claude Code / Codex / Gemini, masadaki kural dosyası)', 'Sonucu ve özeti ofise / sohbete raporlama')
    iletisim = @('Katlar arası iletişim: başka kata brif (KARAR: KAT)', 'Başka kattan dönen sonucu ekibe raporlama', 'Uzman işi (yazışma, rapor, bildirim)')
    fikirci = @('1 · Fikir'); elestirmen = @('2 · Eleştiri'); planlamaci = @('3 · POC planı'); maliyet = @('4 · Maliyet')
    'karar-verici' = @('5 · Karar (ONAYLA / REVIZE / REDDET)', 'Teslim paketi (ana kat)'); puanlayici = @('6 · Puan (1-10)')
}
function Karakter-Bilgisi([string]$Rol) {
    $Rol = Sohbet-Rolu $Rol
    $uye = Kadro-Bul (Kadro-Listesi) $Rol
    $istemler = New-Object Collections.Generic.List[object]
    $talimatYolu = [string](Ozellik $uye 'istem')
    if ($talimatYolu -and $talimatYolu -match '^istemler\\kadro\\[a-z0-9-]+\.md$') { $istemler.Add([ordered]@{ ad = ($talimatYolu -replace '\\', '/'); tur = 'rol talimatı' }) }
    $adimIstemleri = @(); if ($RolIstemleri.ContainsKey($Rol)) { $adimIstemleri = $RolIstemleri[$Rol] } elseif ([bool](Ozellik $uye 'uzman_isi')) { $adimIstemleri = @('uzman-calisma.md', 'uzman-inceleme.md', 'ek-inceleme.md') }
    foreach ($a in $adimIstemleri) { $istemler.Add([ordered]@{ ad = "istemler/$a"; tur = 'adım istemi' }) }
    $talimat = ''; if ($istemler.Count -and $istemler[0].tur -eq 'rol talimatı') { $talimat = Metin-Oku (Kok-Dosyasi-P ($istemler[0].ad -replace '/', '\')) 30000 }
    if (Manifest-Pilot-mi $Rol) {
        $m = Manifest-Ajan $Rol
        if ($m) {
            if ($m.prompt.PSObject.Properties['inline']) { $talimat = [string]$m.prompt.inline }
            else { $talimat = Metin-Oku (Kok-Dosyasi-P ([string]$m.prompt.file_ref)) 30000 }
        }
    }
    # İstatistik (son 30 gün)
    $st = [ordered]@{ cagri = 0; basarisiz = 0; toplam = [long]0; sure_sn = [long]0; tepe_yuzde = $null; ort_yuzde = $null; modeller = [ordered]@{}; adimlar = [ordered]@{}; son = $null; gun = 30 }
    $yt = 0.0; $ya = 0
    foreach ($r in (Kullanim-Kayitlari ((Get-Date).Date.AddDays(-29)))) {
        if ([string]$r['rol'] -ne $Rol) { continue }
        $st.cagri++; if (-not [bool]$r['basarili']) { $st.basarisiz++ }
        $st.toplam += (Sayi-Al $r 'toplam'); $st.sure_sn += (Sayi-Al $r 'sure_sn')
        $p = Sayi-Al $r 'baglam_pencere'; $t = Sayi-Al $r 'baglam_tepe'
        if ($p -gt 0 -and $t -gt 0) { $y = [Math]::Round(100.0 * $t / $p, 1); $yt += $y; $ya++; if ($null -eq $st.tepe_yuzde -or $y -gt $st.tepe_yuzde) { $st.tepe_yuzde = $y } }
        $m = [string]$r['model_gercek']; if (-not $m) { $m = '{0}/{1}' -f $r['arac'], $r['model'] }
        $st.modeller[$m] = [int]$st.modeller[$m] + 1
        $e = [string]$r['etiket']; if ($e -like 'sohbet*') { $e = 'sohbet' }; if ($e -like 'inceleme-*') { $e = 'ek inceleme' }; if ($e -like 'birlikte-*') { $e = 'birlikte çalışma' }
        $st.adimlar[$e] = [int]$st.adimlar[$e] + 1
        $st.son = $r['_z'].ToString('o')
    }
    if ($ya) { $st.ort_yuzde = [Math]::Round($yt / $ya, 1) }
    # Katıldığı işler
    $isler = New-Object Collections.Generic.List[object]
    $yardimIstedi = 0; $yardimEtti = 0
    $tumGorevler = Gorevleri-Oku   # liste tek nesne olarak döner; değişkenden borulayınca öğelerine açılır
    foreach ($g in @($tumGorevler | Sort-Object { [string](Ozellik $_ 'guncelleme') } -Descending)) {
        $birlikte = @(Ozellik $g 'birlikte' | Where-Object { $_ -and [string]$_.rol -eq $Rol }).Count
        $yardimEtti += $birlikte
        $katildi = ($birlikte -gt 0) -or ([string](Ozellik $g $Rol) -match '/') -or [bool](@('sorumlu', 'inceleyen', 'destek', 'hedef_rol', 'istenen_sorumlu') | Where-Object { [string](Ozellik $g $_) -eq $Rol })
        if ([string](Ozellik $g 'yardim_isteyen') -eq $Rol) { $yardimIstedi++ }
        if ((Ozellik $g 'ana_gorev') -and ([string](Ozellik $g 'hedef_rol') -eq $Rol -or [string](Ozellik $g 'istenen_sorumlu') -eq $Rol)) { $yardimEtti++ }
        if ($katildi -and $isler.Count -lt 12) { $isler.Add([ordered]@{ id = $g.id; baslik = $g.baslik; asama = [string]$g.asama; asama_adi = (Asama-Adi-Bul $g); tip = (Gorev-Tipi $g); guncelleme = (Ozellik $g 'guncelleme') }) }
    }
    $adimlar = @(); if ($RolAdimlari.ContainsKey($Rol)) { $adimlar = $RolAdimlari[$Rol] } elseif ([bool](Ozellik $uye 'uzman_isi')) { $adimlar = @('Uzman işi (sorumlu)', 'İnceleyen', 'Ek inceleme') }
    return [ordered]@{
        anahtar = $Rol; ad = [string]$uye.ad; rol_tr = [string](Ozellik $uye 'rol_tr'); departman = [string](Ozellik $uye 'departman')
        yetki = [string](Ozellik $uye 'yetki'); uzmanlik = [string](Ozellik $uye 'uzmanlik'); uzman_isi = [bool](Ozellik $uye 'uzman_isi'); dogrudan_is = [bool](Ozellik $uye 'dogrudan_is'); yerlesik = [bool](Ozellik $uye 'yerlesik')
        tanisma = [string](Ozellik $uye 'tanisma'); ise_alan = [string](Ozellik $uye 'ise_alan'); ise_alinma = [string](Ozellik $uye 'ise_alinma')
        faaliyet_metni = [string](Ozellik $uye 'faaliyet_metni'); kadro_zinciri = @(Ozellik $uye 'araclar' | Where-Object { $_ })
        adimlar = $adimlar; istemler = $istemler; talimat = $talimat; istatistik = $st; isler = $isler; yardim_istedi = $yardimIstedi; yardim_etti = $yardimEtti
        karantina = $(if (Manifest-Pilot-mi $Rol) { (Manifest-Karakter-Bilgisi $Rol).karantina } else { $null })
        manifest = (Manifest-Karakter-Bilgisi $Rol)
    }
}

# ---------------------------------------------------------------- model zinciri (panelden seçilir; ayarlar.json > roller)
function Roller-Blogu-Metni($Roller) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append("{`r`n")
    $adlar = @($Roller.PSObject.Properties | ForEach-Object { $_.Name })
    for ($i = 0; $i -lt $adlar.Count; $i++) {
        $ad = $adlar[$i]
        [void]$sb.Append(('    "{0}": [' -f $ad) + "`r`n")
        $girisler = @($Roller.$ad | Where-Object { $_ })
        for ($j = 0; $j -lt $girisler.Count; $j++) {
            $g = $girisler[$j]
            $ek = ''; if ($g.efor) { $ek = ', "efor": "{0}"' -f $g.efor }
            [void]$sb.Append(('      {{ "arac": "{0}", "model": "{1}"{2} }}' -f $g.arac, $g.model, $ek) + $(if ($j -lt $girisler.Count - 1) { ',' } else { '' }) + "`r`n")
        }
        [void]$sb.Append('    ]' + $(if ($i -lt $adlar.Count - 1) { ',' } else { '' }) + "`r`n")
    }
    [void]$sb.Append('  }')
    return $sb.ToString()
}
function Roller-Blogu-Degistir([string]$Metin, [string]$Blok) {
    $m = [regex]::Match($Metin, '"roller"\s*:\s*\{')
    if (-not $m.Success) { throw 'HTTP:500:ayarlar.json içinde "roller" bulunamadı' }
    $bas = $m.Index + $m.Length - 1
    $derinlik = 0; $tirnak = $false; $son = -1
    for ($i = $bas; $i -lt $Metin.Length; $i++) {
        $c = $Metin[$i]
        if ($tirnak) { if ($c -eq '\') { $i++ } elseif ($c -eq '"') { $tirnak = $false }; continue }
        if ($c -eq '"') { $tirnak = $true } elseif ($c -eq '{') { $derinlik++ } elseif ($c -eq '}') { $derinlik--; if ($derinlik -eq 0) { $son = $i; break } }
    }
    if ($son -lt 0) { throw 'HTTP:500:ayarlar.json "roller" bloğu kapanmıyor' }
    return $Metin.Substring(0, $bas) + $Blok + $Metin.Substring($son + 1)
}
function Eylem-ModelZinciri($Veri) {
    $rol = Sohbet-Rolu (Metin-Alani $Veri 'rol' 40 -Zorunlu)
    $yol = Join-Path $Kok 'ayarlar.json'
    $metin = Metin-Oku $yol
    $ayar = $metin | ConvertFrom-Json
    # E05b exception (legacy writer, moves with E05c): this edits the "roller" block of the legacy file text in place. A versioned
    # or canonical settings record is refused before any write instead of being rewritten as a legacy record.
    if ($ayar -and ($ayar.PSObject.Properties['schemaVersion'] -or ($ayar.PSObject.Properties['roles'] -and -not $ayar.PSObject.Properties['roller']))) { throw 'HTTP:409:RecordLegacyWriteRequired' }
    $uye = Kadro-Bul (Kadro-Listesi) $rol
    if ([bool](Ozellik $Veri 'sifirla')) {
        if (-not (Ozellik $uye 'araclar')) { throw 'HTTP:400:Bu rolün kadroda varsayılan zinciri yok; sıfırlanamaz' }
        $ayar.roller.PSObject.Properties.Remove($rol)
        $ozet = 'kadro varsayılanı'
    } else {
        $liste = @()
        $gorulen = @{}
        foreach ($x in @(Ozellik $Veri 'zincir')) {
            if (-not $x) { continue }
            $arac = ([string](Ozellik $x 'arac')).Trim().ToLowerInvariant()
            $model = ([string](Ozellik $x 'model')).Trim()
            if (@('claude', 'codex', 'gemini') -notcontains $arac) { throw "HTTP:400:Bilinmeyen araç: $arac" }
            if ($model -notmatch '^[A-Za-z0-9._-]{1,60}$') { throw "HTTP:400:Geçersiz model adı: $model" }
            $katListe = @(& $script:GetAllowedModels $arac $ayar)
            # A protected floor may not use Gemini (ortak.ps1 > Arac-Uygun refuses it at run time as well)
            if (($arac -eq 'gemini' -and $AktifKat.gizli) -or ($katListe.Count -and $katListe -notcontains $model)) { throw "HTTP:400:$arac/$model model kataloğunda yok (ayarlar.json > model_katalogu)" }
            $k = "$arac/$model"; if ($gorulen.ContainsKey($k)) { continue }; $gorulen[$k] = $true
            $o = [ordered]@{ arac = $arac; model = $model }
            if ($arac -eq 'codex') { $e = ([string](Ozellik $x 'efor')).Trim().ToLowerInvariant(); if (@('low', 'medium', 'high', 'xhigh') -notcontains $e) { $e = 'high' }; $o.efor = $e }
            $liste += [pscustomobject]$o
        }
        if ($liste.Count -lt 1 -or $liste.Count -gt 6) { throw 'HTTP:400:Zincirde 1 ile 6 arasında model olmalı' }
        if ($ayar.roller.PSObject.Properties[$rol]) { $ayar.roller.$rol = $liste } else { $ayar.roller | Add-Member -NotePropertyName $rol -NotePropertyValue $liste }
        $ozet = ($liste | ForEach-Object { '{0}/{1}' -f $_.arac, $_.model }) -join ' > '
    }
    if (Manifest-Yazici-Acik-mi) {
        $beklenen = -1
        if ($Veri.PSObject.Properties['revizyon'] -and $null -ne $Veri.revizyon) {
            # Yalnız 0 ya da pozitif tam sayı (JSON sayısı ya da rakam dizisi); başka her şey istemci hatasıdır
            $rv = $Veri.revizyon
            if ($rv -is [bool] -or ([string]$rv) -notmatch '^\d{1,9}$') { throw 'HTTP:400:revizyon 0 ya da pozitif bir tam sayı olmalı' }
            $beklenen = [int]([string]$rv)
        }
        if ([bool](Ozellik $Veri 'sifirla')) { $m = Manifest-Yaz -Id $rol -Sifirla -BeklenenRevizyon $beklenen }
        else { $m = Manifest-Yaz -Id $rol -Zincir $liste -BeklenenRevizyon $beklenen }
    } else {
        $yeni = Roller-Blogu-Degistir $metin (Roller-Blogu-Metni $ayar.roller)
        $kontrol = $yeni | ConvertFrom-Json   # bozuk JSON yazma
        if (-not $kontrol.roller) { throw 'HTTP:500:Yeni ayarlar doğrulanamadı' }
        Metin-Yaz $yol $yeni
    }
    Ofis-Kayit "Model zinciri değişti: $rol -> $ozet"
    return [ordered]@{ basarili = $true; cikti = "Kaydedildi: $ozet. Ekip bir sonraki adımda bu sırayı kullanır."; hata = '' }
}

# ---------------------------------------------------------------- arka plan: kod, istemler, ayarlar (salt okunur; /api/kaynak)
function Kaynak-Listesi {
    $gruplar = @(
        @('Döngü betikleri', '*.ps1', ''), @('Panel', '*.ps1', 'ofis'), @('Panel', 'panel.html', 'ofis'),
        @('Adım istemleri', '*.md', 'istemler'), @('Rol talimatları (yetenekler)', '*.md', 'istemler\kadro'),
        @('Ayarlar', 'ayarlar.json', ''), @('Ayarlar', 'kadro.json', ''), @('Ayarlar', 'projeler.json', ''),
        @('Araçlar', '*.ps1', 'araclar'), @('Araçlar', '*.py', 'araclar'), @('Testler', '*.ps1', 'testler'), @('Outsource Consultant masası', '*.md', 'danisman'), @('Dokümanlar', 'README.md', ''),
        @('Şirket binası', 'katlar.json', ''), @('Panel', 'bina.html', 'ofis')
    )
    # Alt katta: ayarlar / kadro / projeler katın kendi dosyaları; katın istem ve bilgi dosyaları ayrı grup (yol öneki @kat/)
    $katGruplari = @()
    if ($Kok -ne $KodKok) {
        $gruplar = @($gruplar | Where-Object { $_[0] -ne 'Ayarlar' })
        $katGruplari = @(@('Kat ayarları', 'ayarlar.json', ''), @('Kat ayarları', 'kadro.json', ''), @('Kat ayarları', 'projeler.json', ''), @('Kat ayarları', 'katlar.json', ''),
            @('Kat istemleri', '*.md', 'istemler'), @('Kat istemleri', '*.md', 'istemler\kadro'), @('Kat bilgisi', '*.md', 'bilgi'))
    }
    $l = New-Object Collections.Generic.List[object]
    foreach ($kume in @(@{ kok = $KodKok; onek = ''; liste = $gruplar }, @{ kok = $Kok; onek = '@kat/'; liste = $katGruplari })) {
        foreach ($g in $kume.liste) {
            $kl = $kume.kok; if ($g[2]) { $kl = Join-Path $kume.kok $g[2] }
            if (-not [IO.Directory]::Exists($kl)) { continue }
            foreach ($f in @(Get-ChildItem -LiteralPath $kl -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like $g[1] } | Sort-Object Name)) {
                $l.Add([ordered]@{ grup = $g[0]; yol = ($kume.onek + ($f.FullName.Substring($kume.kok.Length + 1) -replace '\\', '/')); boyut = $f.Length; zaman = $f.LastWriteTime.ToString('o') })
            }
        }
    }
    return , $l
}
function Kaynak-Oku([string]$Yol) {
    $liste = Kaynak-Listesi
    $k = $null; foreach ($x in $liste) { if ($x.yol -ceq $Yol) { $k = $x; break } }
    if (-not $k) { throw 'HTTP:404:Bu dosya listede yok' }
    $taban = $KodKok; $goreli = $Yol
    if ($Yol.StartsWith('@kat/')) { $taban = $Kok; $goreli = $Yol.Substring(5) }
    # #0297 G03: a listed name that is (or passes through) a link leaving the code / floor root is not read
    if (-not (& $script:PathStaysInside $taban (Join-Path $taban ($goreli -replace '/', '\')))) { throw 'HTTP:403:Kök klasör dışına çıkan bağlantı' }
    $metin = Metin-Oku (Join-Path $taban ($goreli -replace '/', '\')) 800000
    if ($goreli -eq 'ayarlar.json') {
        # Gizli değerler panelde gösterilmez. #0297: key match is case-insensitive and also covers compound keys (smtp_password,
        # ApiKey, access_token, client_secret); an escaped quote inside the value no longer ends the mask early
        $metin = [regex]::Replace($metin, '(?i)("(?:ntfy_konu|anahtar|[a-z0-9_-]*(?:parola|sifre|şifre|password|passwd|pwd|secret|token|api[_-]?key)[a-z0-9_-]*)"\s*:\s*")(?:[^"\\]|\\.)*(")', '$1***$2')
    }
    return $metin
}

# ---------------------------------------------------------------- HTTP
$script:DurumMetinleri = @{ 200 = 'OK'; 204 = 'No Content'; 400 = 'Bad Request'; 401 = 'Unauthorized'; 403 = 'Forbidden'; 404 = 'Not Found'; 405 = 'Method Not Allowed'; 409 = 'Conflict'; 413 = 'Payload Too Large'; 500 = 'Internal Server Error' }
function Yanit-Gonder($Akis, [int]$Kod, [string]$Tur, [byte[]]$Govde, [hashtable]$Ek = @{}) {
    if ($null -eq $Govde) { $Govde = [byte[]]@() }
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append("HTTP/1.1 $Kod $($DurumMetinleri[$Kod])`r`n")
    if ($Tur) { [void]$sb.Append("Content-Type: $Tur`r`n") }
    [void]$sb.Append("Content-Length: $($Govde.Length)`r`n")
    $cerceve = 'DENY'; if ($Ek.ContainsKey('Content-Security-Policy') -and $Ek['Content-Security-Policy'] -match "frame-ancestors 'self'") { $cerceve = 'SAMEORIGIN' }
    [void]$sb.Append("Cache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`nX-Frame-Options: $cerceve`r`nConnection: close`r`n")
    foreach ($k in $Ek.Keys) { [void]$sb.Append("${k}: $($Ek[$k])`r`n") }
    [void]$sb.Append("`r`n")
    $bas = [Text.Encoding]::ASCII.GetBytes($sb.ToString())
    # #0297 backpressure: the listener is single-threaded, so a client that stops reading must not stall every other request.
    # Each write is bounded by the socket send timeout (set on accept) and the whole body by ResponseTotalTimeoutMs; on expiry
    # the write throws and the connection is dropped by the caller's catch.
    $sure = [Diagnostics.Stopwatch]::StartNew()
    $Akis.Write($bas, 0, $bas.Length)
    $parca = 65536; $yazilan = 0
    while ($yazilan -lt $Govde.Length) {
        if ($sure.ElapsedMilliseconds -gt $script:ResponseTotalTimeoutMs) { throw "yanıt $($script:ResponseTotalTimeoutMs) ms içinde gönderilemedi (istemci okumuyor)" }
        $n = [Math]::Min($parca, $Govde.Length - $yazilan)
        $Akis.Write($Govde, $yazilan, $n)
        $yazilan += $n
    }
    $Akis.Flush()
}
function Yanit-Json($Akis, [int]$Kod, $Nesne) {
    $j = ConvertTo-Json -InputObject $Nesne -Depth 12 -Compress
    Yanit-Gonder $Akis $Kod 'application/json; charset=utf-8' ($Utf8.GetBytes($j))
}
function Yanit-Metin($Akis, [int]$Kod, [string]$Metin) {
    Yanit-Gonder $Akis $Kod 'text/plain; charset=utf-8' ($Utf8.GetBytes($Metin))
}

# ---------------------------------------------------------------- #0222 panel yükü: kısa ömürlü yanıt önbelleği, sayfa şablonu, yavaş istek günlüğü
# Panelin yoklamaları (X-Panel-Poll: 1) /api/durum, /api/bekleyenler ve /api/katlar yanıtını en çok PanelResponseCacheMs boyunca
# paylaşır (aynı kat, aynı kök, aynı uzak / yerel ve kat kısıtı). Başlıksız istekler (testler, diğer araçlar) her zaman taze hesaplanır
# ama ürettikleri yanıt da saklanır. Her POST (eylem) önbelleği boşaltır. Hata yanıtları saklanmaz (yalnız başarılı 200 gövdesi).
$script:PanelResponseCache = @{}
$script:PanelResponseCacheMs = 1500
function Get-PanelCacheKey([string]$Yol) {
    return ('{0}|{1}|{2}|{3}|{4}' -f $Yol, $AktifKatId, $Kok, [bool]$script:IstekUzak, (@($script:IstekKatlari | Where-Object { $_ }) -join ','))
}
function Get-CachedResponse([string]$Anahtar) {
    $e = $script:PanelResponseCache[$Anahtar]
    if (-not $e) { return $null }
    if ($e.saat.ElapsedMilliseconds -gt $script:PanelResponseCacheMs) { $script:PanelResponseCache.Remove($Anahtar); return $null }
    return $e
}
function Set-CachedResponse([string]$Anahtar, [byte[]]$Govde) {
    if ($script:PanelResponseCache.Count -gt 64) { $script:PanelResponseCache.Clear() }
    $script:PanelResponseCache[$Anahtar] = @{ govde = $Govde; saat = [Diagnostics.Stopwatch]::StartNew() }
}
function Clear-PanelCache { $script:PanelResponseCache.Clear(); $script:UsageResponseCache.Clear() }
# /api/kullanim (dönem kayıtları, görev geçmişi, ofis dışı oturum dökümleri) çağrı başına ~2 sn sürer ve tek iş parçacıklı sunucuda
# sayfa isteklerini bekletir. Yoklama isteğinde saklı gövde en çok UsageCacheMaxMs boyunca ve gün, kullanım dosyaları (ad + boy) ve
# görev listesi (Gorevleri-Oku'nun sıralı dizisi, aynı nesne) değişmedikçe gönderilir. Anahtar: kat / kök / uzak / kat kısıtı + dönem.
$script:UsageResponseCache = @{}
# Panelin kullanım yoklaması 30 sn (yavaşta en çok 60 sn, gizlide 120 sn); 3 dk sınırı bunlardan uzun olmalı, yoksa hiç isabet olmaz.
# Ofis dışı oturum tüketimi (dosyası yerel damgaya girmez) bu yüzden en çok 3 dk eski kalabilir.
$script:UsageCacheMaxMs = 180000
function Get-UsageSourceStamp {
    $parca = New-Object Collections.Generic.List[string]
    $parca.Add((Get-Date).ToString('yyyy-MM-dd'))
    $hakDosyasi = Join-Path $YolDurum 'arac-haklari.json'
    if ([IO.File]::Exists($hakDosyasi)) { $hfi = New-Object IO.FileInfo $hakDosyasi; $parca.Add(('haklar:{0}-{1}' -f $hfi.LastWriteTimeUtc.Ticks, $hfi.Length)) }
    if ([IO.Directory]::Exists($YolKullanim)) {
        foreach ($f in [IO.Directory]::GetFiles($YolKullanim, 'kullanim-*.jsonl')) { $parca.Add(('{0}:{1}' -f [IO.Path]::GetFileName($f), (New-Object IO.FileInfo $f).Length)) }
    }
    return ($parca -join '|')
}
function Send-UsageSummary($Akis, $I, [int]$Gun) {
    $ck = (Get-PanelCacheKey '/api/kullanim') + '|' + $Gun
    $damga = Get-UsageSourceStamp
    [void](Gorevleri-Oku)
    $gorevDizi = $null; $tl = $script:TaskListCache[$YolGorev]; if ($tl) { $gorevDizi = $tl.dizi }
    if ([string]$I.basliklar['x-panel-poll'] -eq '1') {
        $e = $script:UsageResponseCache[$ck]
        if ($e -and $e.saat.ElapsedMilliseconds -le $script:UsageCacheMaxMs -and $e.damga -ceq $damga -and [object]::ReferenceEquals($e.gorevler, $gorevDizi)) {
            Yanit-Gonder $Akis 200 'application/json; charset=utf-8' $e.govde @{ 'X-Panel-Cache' = 'hit' }
            return
        }
    }
    # Hata (istisna) saklanmaz: çağırana gider, bir sonraki çağrı yeniden hesaplar
    $script:TranscriptReadMs = $script:UsageTranscriptMs
    try { $govde = $Utf8.GetBytes((ConvertTo-Json -InputObject (Kullanim-Ozeti $Gun) -Depth 12 -Compress)) } finally { $script:TranscriptReadMs = 0 }
    if ($script:UsageResponseCache.Count -gt 32) { $script:UsageResponseCache.Clear() }
    # An incomplete answer is not kept: the next poll reads on
    if (-not $script:TranscriptsUnread) { $script:UsageResponseCache[$ck] = @{ govde = $govde; damga = $damga; gorevler = $gorevDizi; saat = [Diagnostics.Stopwatch]::StartNew() } }
    Yanit-Gonder $Akis 200 'application/json; charset=utf-8' $govde @{ 'X-Panel-Cache' = 'miss' }
}
# Yoklama isteği ve taze kayıt varsa saklı gövdeyi gönderir ($true); yoksa $false (çağıran hesaplar)
function Send-CachedResponse($Akis, $I, [string]$Anahtar) {
    if ([string]$I.basliklar['x-panel-poll'] -ne '1') { return $false }
    $e = Get-CachedResponse $Anahtar
    if (-not $e) { return $false }
    Yanit-Gonder $Akis 200 'application/json; charset=utf-8' $e.govde @{ 'X-Panel-Cache' = 'hit' }
    return $true
}
function Send-JsonAndCache($Akis, [string]$Anahtar, $Nesne) {
    $govde = $Utf8.GetBytes((ConvertTo-Json -InputObject $Nesne -Depth 12 -Compress))
    Set-CachedResponse $Anahtar $govde
    Yanit-Gonder $Akis 200 'application/json; charset=utf-8' $govde @{ 'X-Panel-Cache' = 'miss' }
}
# Sayfa dosyalarının ham metni (LastWriteTimeUtc + Length değişmedikçe yeniden okunmaz). Nonce ve anahtar her istekte ayrıca yerleştirilir.
$script:PageTemplateCache = @{}
function Get-PageTemplate([string]$Yol) {
    $fi = New-Object IO.FileInfo $Yol
    if (-not $fi.Exists) { $script:PageTemplateCache.Remove($Yol); return '' }
    $damga = '{0}-{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length
    $o = $script:PageTemplateCache[$Yol]
    if ($o -and $o.damga -eq $damga) { return $o.metin }
    $m = Metin-Oku $Yol
    if ($m) { $script:PageTemplateCache[$Yol] = @{ damga = $damga; metin = $m } } else { $script:PageTemplateCache.Remove($Yol) }
    return $m
}
# Günlüğe yazılacak yol: sorgu ve parça atılır; önizleme anahtarı ve kat kimliği (gizli kat dahil) yazılmaz; yalnız güvenli karakterler
function Get-SafeLogPath([string]$Yol) {
    $y = [string]$Yol
    $q = $y.IndexOfAny([char[]]@('?', '#')); if ($q -ge 0) { $y = $y.Substring(0, $q) }
    if ($y.StartsWith('/onizle/')) { return '/onizle/{key}' }
    if ($y -match '^/kat/([^/]*)') { if ($Matches[1] -eq 'ana') { return '/kat/ana/' }; return '/kat/{floor}/' }
    $y = $y -replace '[^A-Za-z0-9/._-]', '_'
    if ($y.Length -gt 120) { $y = $y.Substring(0, 120) }
    return $y
}
function Write-SlowRequestLog([string]$Yontem, [string]$Yol, [long]$Ms) {
    try {
        $dosya = $script:SlowRequestLog
        if ([IO.File]::Exists($dosya) -and (New-Object IO.FileInfo $dosya).Length -gt 256KB) { Move-Item -LiteralPath $dosya "$dosya.old" -Force }
        $yontemAd = ([string]$Yontem).ToUpperInvariant() -replace '[^A-Z]', ''
        if ($yontemAd.Length -gt 10) { $yontemAd = $yontemAd.Substring(0, 10) }
        $satir = '{0} {1} {2} {3}ms' -f (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fffzzz'), $yontemAd, (Get-SafeLogPath $Yol), $Ms
        [IO.File]::AppendAllText($dosya, $satir + "`r`n", $Utf8)
    } catch {}
}
function Sorgu-Coz([string]$Sorgu) {
    $h = @{}
    foreach ($parca in $Sorgu.Split('&')) {
        if (-not $parca) { continue }
        $kv = $parca.Split([char[]]@('='), 2)
        $k = [Uri]::UnescapeDataString($kv[0].Replace('+', ' '))
        $v = ''
        if ($kv.Count -gt 1) { $v = [Uri]::UnescapeDataString($kv[1].Replace('+', ' ')) }
        $h[$k] = $v
    }
    return $h
}
function Istek-Coz([IO.MemoryStream]$Tampon) {
    $baytlar = $Tampon.ToArray()
    $metin = $Latin1.GetString($baytlar)
    $son = $metin.IndexOf("`r`n`r`n")
    if ($son -lt 0) {
        if ($baytlar.Length -gt 65536) { return 'buyuk' }
        return $null
    }
    $satirlar = $metin.Substring(0, $son).Split([string[]]@("`r`n"), [StringSplitOptions]::None)
    $ilk = $satirlar[0].Split(' ')
    if ($ilk.Count -lt 2) { return 'bozuk' }
    $basliklar = @{}
    for ($i = 1; $i -lt $satirlar.Count; $i++) {
        $j = $satirlar[$i].IndexOf(':')
        if ($j -gt 0) {
            $bAd = $satirlar[$i].Substring(0, $j).Trim().ToLowerInvariant(); $bDeger = $satirlar[$i].Substring($j + 1).Trim()
            # E05b: a repeated schema marker is kept joined so it is rejected (400), never silently replaced by the last value
            if ($bAd -ceq 'x-office-schema' -and $basliklar.ContainsKey($bAd)) { $bDeger = [string]$basliklar[$bAd] + ',' + $bDeger }
            $basliklar[$bAd] = $bDeger
        }
    }
    $uzunluk = 0
    if ($basliklar.ContainsKey('content-length')) { [void][int]::TryParse($basliklar['content-length'], [ref]$uzunluk) }
    if ($uzunluk -gt 1MB) { return 'buyuk' }
    $govdeBas = $son + 4
    if ($baytlar.Length - $govdeBas -lt $uzunluk) { return $null }
    $govde = ''
    if ($uzunluk -gt 0) { $govde = $Utf8.GetString($baytlar, $govdeBas, $uzunluk) }
    $hedef = $ilk[1]; $yol = $hedef; $sorgu = ''
    $q = $hedef.IndexOf('?')
    if ($q -ge 0) { $yol = $hedef.Substring(0, $q); $sorgu = $hedef.Substring($q + 1) }
    return [pscustomobject]@{ yontem = $ilk[0].ToUpperInvariant(); yol = $yol; sorgu = (Sorgu-Coz $sorgu); basliklar = $basliklar; govde = $govde }
}
# Telefona uygulama olarak eklenebilsin (PWA): manifest ve simgeler; simgeler ofis\simge-*.png (telefon-kur.ps1 üretir)
function Manifest-Gonder($Akis) {
    $m = [ordered]@{
        name = 'AI Team Office'; short_name = 'AI Team'; lang = 'en'; start_url = '/'; scope = '/'; display = 'standalone'
        background_color = '#161a23'; theme_color = '#161a23'
        icons = @([ordered]@{ src = '/simge-192.png'; sizes = '192x192'; type = 'image/png' }, [ordered]@{ src = '/simge-512.png'; sizes = '512x512'; type = 'image/png'; purpose = 'any maskable' })
    }
    Yanit-Gonder $Akis 200 'application/manifest+json; charset=utf-8' ($Utf8.GetBytes((ConvertTo-Json -InputObject $m -Depth 5 -Compress))) @{ 'Cache-Control' = 'no-cache' }
}
function Simge-Gonder($Akis, [string]$Boyut) {
    $f = Join-Path $OfisKok "simge-$Boyut.png"
    if (-not [IO.File]::Exists($f)) { Yanit-Metin $Akis 404 'Simge yok'; return }
    Yanit-Gonder $Akis 200 'image/png' ([IO.File]::ReadAllBytes($f)) @{ 'Cache-Control' = 'max-age=86400' }
}
# Bina kabuğu (/): solda kat seçici, sağda seçilen katın paneli (aynı sunucudan /kat/<id>/) ya da uygulama katının kendi paneli
function Bina-Gonder($Akis) {
    $html = Get-PageTemplate (Join-Path $OfisKok 'bina.html')
    if (-not $html) { Panel-Gonder $Akis 'ana'; return }
    $nonce = [Guid]::NewGuid().ToString('N')
    $html = $html.Replace('__OFIS_ANAHTARI__', $Anahtar).Replace('__NONCE__', $nonce)
    # Uygulama katlarının panelleri yalnız bu bilgisayardan (yerel adres) çerçevelenebilir
    $kaynaklar = @("'self'")
    if (-not $script:IstekUzak) { foreach ($k in (Katlar-Listesi)) { if ([string]$k.tur -eq 'uygulama' -and [string]$k.uygulama.adres -match '^(https?://(127\.0\.0\.1|localhost)(:\d{1,5})?)(/|$)') { $kaynaklar += $Matches[1] } } }
    $csp = "default-src 'none'; script-src 'nonce-$nonce'; style-src 'unsafe-inline'; img-src 'self' data:; frame-src $($kaynaklar -join ' '); connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    Yanit-Gonder $Akis 200 'text/html; charset=utf-8' ($Utf8.GetBytes($html)) @{ 'Content-Security-Policy' = $csp }
}
function Panel-Gonder($Akis, [string]$KatId = 'ana') {
    $k = Kat-Bul-P $KatId
    if (-not $k -or -not (Kat-Ekip-mi $k)) { Yanit-Metin $Akis 404 'Bulunamadı'; return }
    # Katın kendi paneli olabilir (katlar.json > panel, ofis\ altında; ör. Innovation Lab'in stüdyo paneli)
    $dosya = $PanelDosyasi
    $ozel = [string]$k.panel
    if ($ozel -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,80}\.html$' -and [IO.File]::Exists((Join-Path $OfisKok $ozel))) { $dosya = Join-Path $OfisKok $ozel }
    $html = Get-PageTemplate $dosya
    if (-not $html) { Yanit-Metin $Akis 500 'panel.html bulunamadı'; return }
    $nonce = [Guid]::NewGuid().ToString('N')
    $html = $html.Replace('__OFIS_ANAHTARI__', $Anahtar).Replace('__ONIZLEME_ANAHTARI__', $OnizlemeAnahtari).Replace('__NONCE__', $nonce).Replace('__OFIS_KATI__', $KatId)
    $csp = "default-src 'none'; script-src 'nonce-$nonce'; style-src 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self'; frame-src 'self'; connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    $csp = $csp -replace "frame-ancestors 'none'", "frame-ancestors 'self'"   # bina kabuğunun çerçevesinde açılır
    Yanit-Gonder $Akis 200 'text/html; charset=utf-8' ($Utf8.GetBytes($html)) @{ 'Content-Security-Policy' = $csp }
}
function Istek-Isle($Akis, $I) {
    try {
        $hostBasligi = ([string]$I.basliklar['host']).ToLowerInvariant()
        if ($IzinliHostlar -notcontains $hostBasligi) { Yanit-Metin $Akis 403 'Yalnızca yerel erişime izin verilir.'; return }
        # Telefondan (Tailscale serve üzerinden) gelen istek: yalnızca uzak.json'daki Tailscale hesaplarına izin ver
        $tsKim = ([string]$I.basliklar['tailscale-user-login']).Trim().ToLowerInvariant()
        if (($UzakHostlar -contains $hostBasligi) -or $tsKim) {
            if (-not $tsKim -or ($UzakKullanicilar.Count -gt 0 -and $UzakKullanicilar -notcontains $tsKim)) { Yanit-Metin $Akis 403 'Bu hesaba izin verilmiyor.'; return }
            # #0297 G02: unreadable kat_kisitlari block -> no remote access at all (fail closed)
            if ($script:RemoteRestrictionInvalid) { Yanit-Metin $Akis 403 'Bu hesaba izin verilmiyor.'; return }
        }
        $script:IstekUzak = [bool](($UzakHostlar -contains $hostBasligi) -or $tsKim)
        # Hesap bazlı kat kısıtı (uzak.json > kat_kisitlari): $IstekKatlari doluysa yalnızca bu katlar
        $script:IstekKatlari = $null
        if ($tsKim -and $UzakKatKisitlari.ContainsKey($tsKim)) { $script:IstekKatlari = @($UzakKatKisitlari[$tsKim]) }
        # #0297 G02: an account whose restriction is empty or invalid ('#kapali') gets nothing, not even the building page
        if ($IstekKatlari -and $IstekKatlari -contains '#kapali') { Yanit-Metin $Akis 403 'Bu hesap hiçbir katı kullanamaz (kat kısıtı boş ya da geçersiz).'; return }
        $yol = [string]$I.yol
        $yontem = [string]$I.yontem
        if ($yontem -eq 'GET' -and ($yol -eq '/' -or $yol -eq '/index.html')) { Bina-Gonder $Akis; return }
        if ($yontem -eq 'GET' -and $yol -match '^/kat/([a-z0-9][a-z0-9-]{0,30})/?$') {
            if ($IstekKatlari -and $IstekKatlari -notcontains $Matches[1]) { Yanit-Metin $Akis 403 'Bu hesap bu katı kullanamaz.'; return }
            Panel-Gonder $Akis $Matches[1]; return
        }
        if ($yontem -eq 'GET' -and $yol -eq '/manifest.webmanifest') { Manifest-Gonder $Akis; return }
        if ($yontem -eq 'GET' -and $yol -match '^/simge-(180|192|512)\.png$') { Simge-Gonder $Akis $Matches[1]; return }
        if ($yontem -eq 'GET' -and $yol.StartsWith('/onizle/')) {
            if ($IstekKatlari) {
                $om = [regex]::Match($yol, '^/onizle/[0-9a-f]{32,64}/(?:@([a-z0-9][a-z0-9-]{0,30})/)?')
                $ok = $om.Groups[1].Value; if (-not $ok) { $ok = 'ana' }
                if (-not $om.Success -or $IstekKatlari -notcontains $ok) { Yanit-Metin $Akis 403 'Bu hesap bu katı kullanamaz.'; return }
            }
            Onizleme-Gonder $Akis $yol; return
        }
        if (-not $yol.StartsWith('/api/')) { Yanit-Metin $Akis 404 'Bulunamadı'; return }

        if ([string]$I.basliklar['x-ofis-anahtar'] -cne $Anahtar) { Yanit-Json $Akis 401 @{ hata = 'Oturum anahtarı geçersiz; sayfayı yenile.' }; return }
        $koken = [string]$I.basliklar['origin']
        if ($koken -and $IzinliKokenler -notcontains $koken.ToLowerInvariant()) { Yanit-Json $Akis 403 @{ hata = 'Bu kaynaktan istek kabul edilmiyor.' }; return }
        $sfs = [string]$I.basliklar['sec-fetch-site']
        if ($sfs -and $sfs -ne 'same-origin' -and $sfs -ne 'none') { Yanit-Json $Akis 403 @{ hata = 'Siteler arası istek kabul edilmiyor.' }; return }
        # E05b · ADR-02 record DTO negotiation (record-consumer.ps1 > Get-RecordRequestShape). The route decides the shape: the
        # canonical alias /api/task (02-sozluk: /api/gorev -> /api/task) answers the EN DTO; every other (legacy) route keeps today's
        # legacy DTO. X-Office-Schema may only confirm the route's version (legacy 1, en 2); empty, repeated, other or conflicting
        # values get 400 without echoing the value. A missing header is the route default, so old clients are unchanged.
        $rotaSekli = 'legacy'; if ($yol -ceq '/api/task') { $rotaSekli = 'en' }
        $semaIsareti = $null; if ($I.basliklar.ContainsKey('x-office-schema')) { $semaIsareti = [string]$I.basliklar['x-office-schema'] }
        $istekSekli = Get-RecordRequestShape -Marker $semaIsareti -Shape $rotaSekli
        if (-not $istekSekli.ok) { Yanit-Json $Akis 400 @{ hata = 'invalidSchemaMarker' }; return }
        # Şirket binası: istek hangi katın paneli için (kat panelleri X-Ofis-Kat başlığı gönderir; yoksa ana kat)
        $katIstek = [string]$I.basliklar['x-ofis-kat']; if (-not $katIstek) { $katIstek = [string]$I.sorgu['kat'] }
        if ($IstekKatlari) {
            # Kısıtlı hesap: bina listesi yalnız izinli katlar, bina geneli yazışmalar boş; başka kata, kod çekmecesine ve ofis geneli
            # (model zinciri, canlıya alma, yönetim) eylemlerine izin yok
            if ($yol -eq '/api/katlar') {
                Kat-Sec ([string]$IstekKatlari[0])
                $kb = Katlar-Bilgisi
                $kb['katlar'] = @($kb['katlar'] | Where-Object { $IstekKatlari -contains [string]$_.id })
                $kb['yazismalar'] = @()
                Yanit-Json $Akis 200 $kb; return
            }
            if ($yol -eq '/api/yazismalar') { Yanit-Json $Akis 200 ([ordered]@{ yazismalar = @() }); return }
            $hedefKat = $katIstek.Trim().ToLowerInvariant(); if (-not $hedefKat) { $hedefKat = 'ana' }
            if ($yol -match '^/api/kat-(ac|kapat|durdur)$') { $gk = ''; try { $gk = [string](Ozellik (Govde-Coz $I.govde) 'kat') } catch {}; if ($gk) { $hedefKat = $gk.Trim().ToLowerInvariant() } }
            if ($IstekKatlari -notcontains $hedefKat) { Yanit-Json $Akis 403 @{ hata = 'Bu hesap bu katı kullanamaz.' }; return }
            if (@('/api/kaynak', '/api/yazisma', '/api/model-zinciri', '/api/geri-al', '/api/canliya-al', '/api/birlestir', '/api/yonetim-iste', '/api/kota-sifirla', '/api/yardim-sifirla') -contains $yol) { Yanit-Json $Akis 403 @{ hata = 'Bu hesabın bu işleme yetkisi yok.' }; return }
        }
        Kat-Sec $katIstek
        if ($yol -eq '/api/katlar') { $ck = Get-PanelCacheKey $yol; if (Send-CachedResponse $Akis $I $ck) { return }; Send-JsonAndCache $Akis $ck (Katlar-Bilgisi); return }
        if ($yol -eq '/api/yazismalar') { Yanit-Json $Akis 200 ([ordered]@{ yazismalar = (Yazisma-Listesi ([string]$I.sorgu['filtre']) 60) }); return }
        if ($yol -eq '/api/yazisma') { Yanit-Json $Akis 200 (Yazisma-Ayrinti ([string]$I.sorgu['id'])); return }
        # Bekleyenler kutusu (salt okunur). Uygulama katında kart listesi boş döner.
        if ($yontem -eq 'GET' -and $yol -eq '/api/bekleyenler') { $ck = Get-PanelCacheKey $yol; if (Send-CachedResponse $Akis $I $ck) { return }; Send-JsonAndCache $Akis $ck (Bekleyenler-Bilgisi); return }
        if (-not (Kat-Ekip-mi $AktifKat) -and $yol -notmatch '^/api/kat-(ac|kapat|durdur)$') { Yanit-Json $Akis 400 @{ hata = 'Bu kat bir uygulama katı; kendi paneli kullanılır.' }; return }

        if ($yontem -eq 'GET') {
            switch ($yol) {
                '/api/durum' { $ck = Get-PanelCacheKey $yol; if (Send-CachedResponse $Akis $I $ck) { return }; Send-JsonAndCache $Akis $ck (Durum-Uret); return }
                '/api/sahne' { Yanit-Json $Akis 200 (Sahne-Uret); return }
                '/api/gorev' { Yanit-Json $Akis 200 (Gorev-Ayrinti ([string]$I.sorgu['id'])); return }
                # E05b · canonical alias of /api/gorev: the task record alone in the EN DTO (schemaVersion 2). The legacy route keeps
                # its legacy envelope. Three separate consumer checks, none calling another: identity on the record read (key = the
                # requested task id), schema version and language on the response DTO.
                '/api/task' {
                    $tid = [string]$I.sorgu['id']
                    $tgk = Gorev-Klasoru-Bul $tid
                    $tg = Read-RecordView (Join-Path $tgk 'durum.json') 'task'
                    if (-not $tg) { throw 'HTTP:404:Task record could not be read.' }
                    $tKimlik = Test-RecordIdentity $tg 'task' -Key $tid
                    if (-not $tKimlik.ok) { throw ('HTTP:409:' + $tKimlik.reason) }
                    $tDto = Select-RecordShape $tg $istekSekli.shape 'task' -SchemaVersion $istekSekli.schemaVersion
                    if (-not (Test-RecordSchemaVersion $tDto -Supported @($istekSekli.schemaVersion)).ok) { throw 'HTTP:500:responseSchemaMismatch' }
                    if (-not (Test-RecordLanguage $tDto 'task' -Expected 'en').ok) { throw 'HTTP:500:responseLanguageMismatch' }
                    Yanit-Json $Akis 200 $tDto; return
                }
                '/api/dosya' { Yanit-Metin $Akis 200 (Gorev-Dosyasi-Oku ([string]$I.sorgu['id']) ([string]$I.sorgu['yol'])); return }
                '/api/diff' { Yanit-Metin $Akis 200 (Diff-Uret ([string]$I.sorgu['id'])); return }
                '/api/sohbet' { Yanit-Json $Akis 200 (Sohbet-Oku ([string]$I.sorgu['rol'])); return }
                '/api/kullanim' { $gn = 7; [void][int]::TryParse([string]$I.sorgu['gun'], [ref]$gn); Send-UsageSummary $Akis $I $gn; return }
                '/api/karakter' { Yanit-Json $Akis 200 (Karakter-Bilgisi ([string]$I.sorgu['rol'])); return }
                '/api/yonetim' { Yanit-Json $Akis 200 (Yonetim-Bilgisi); return }
                # E01b: katın etkin dili, katalog sürümü ve geri düşme uygulanmış metinler { language, version, texts }
                '/api/lang' {
                    if (-not (Get-Command Get-OfficeTextCatalog -ErrorAction SilentlyContinue)) { throw 'HTTP:500:Language service is not available.' }
                    Yanit-Json $Akis 200 (Get-OfficeTextCatalog); return
                }
                '/api/kaynak' {
                    $ky = [string]$I.sorgu['yol']
                    if ($ky) { Yanit-Metin $Akis 200 (Kaynak-Oku $ky) } else { Yanit-Json $Akis 200 ([ordered]@{ kok = $KodKok; kat_kok = $Kok; dosyalar = (Kaynak-Listesi) }) }
                    return
                }
            }
            Yanit-Json $Akis 404 @{ hata = 'Bulunamadı' }; return
        }
        if ($yontem -eq 'POST') {
            # #0222: eylem durumu değiştirebilir; sonraki yoklama saklı yanıtı değil yeni hesabı görür
            Clear-PanelCache
            if (-not ([string]$I.basliklar['content-type']).StartsWith('application/json')) { Yanit-Json $Akis 400 @{ hata = 'JSON bekleniyor' }; return }
            $v = Govde-Coz $I.govde
            if ($yol -eq '/api/lang') {
                # E01b: katın dili { "language": "en" | "tr" }. Yetki yukarıdaki anahtar / köken / kat kısıtı denetimleridir; değer
                # Set-OfficeLanguage'da doğrulanır (geçersiz: 400), ayarlar.json yalnız language anahtarı değişerek atomik yazılır (CAS).
                if (-not (Get-Command Set-OfficeLanguage -ErrorAction SilentlyContinue)) { throw 'HTTP:500:Language service is not available.' }
                $dilAlani = $null; if ($null -ne $v) { $dilAlani = $v.PSObject.Properties['language'] }
                $dilDegeri = $null; if ($dilAlani) { $dilDegeri = $dilAlani.Value }
                $kaydedilen = Set-OfficeLanguage -Language $dilDegeri
                Ofis-Kayit "Kat dili kaydedildi: $kaydedilen"
                Yanit-Json $Akis 200 (Get-OfficeTextCatalog); return
            }
            $r = $null
            switch ($yol) {
                '/api/is-ver' { $r = Eylem-IsVer $v }
                '/api/model-zinciri' { $r = & $script:InvokeLockedUpdate (Join-Path $Kok 'ayarlar.json') { Eylem-ModelZinciri $v } }
                '/api/gorev-ekle' { $r = Eylem-GorevEkle $v }
                '/api/talep-ekle' { $r = Eylem-TalepEkle $v }
                '/api/uzman-ekle' { $r = Eylem-UzmanEkle $v }
                '/api/duraklat' { $r = Betik-Calistir 'durum.ps1' '-Duraklat' }
                '/api/surdur' {
                    $r = Betik-Calistir 'durum.ps1' '-Surdur'
                    # Alt katların döngüsü kapalıyken çıkar: sürdürünce döngü yoksa başlat
                    if ($r.basarili -and $AktifKatId -ne 'ana' -and -not (Kat-Kapali-P $Kok) -and -not (Kat-Dongusu-Calisiyor-P $AktifKatId)) { Kat-Dongusu-Baslat-P $AktifKatId }
                }
                '/api/ofis-kapat' { if ($AktifKatId -eq 'ana') { $r = Eylem-OfisKapat } else { $r = Eylem-KatKapat ([pscustomobject]@{ kat = $AktifKatId }) } }
                '/api/ofis-ac' { $r = Eylem-KatAc ([pscustomobject]@{ kat = $AktifKatId }) }
                '/api/kat-ac' { $r = Eylem-KatAc $v }
                '/api/kat-kapat' { $r = Eylem-KatKapat $v }
                '/api/kat-durdur' { $r = Eylem-KatDurdur $v }
                '/api/ofis-durdur' { $r = Eylem-KatDurdur ([pscustomobject]@{ kat = $AktifKatId }) }
                '/api/konu-ekle' { $r = Eylem-KonuEkle $v }
                '/api/geri-al' { $gid = Metin-Alani $v 'id' 80 -Zorunlu; if ($gid -notmatch '^\d{4}(-[A-Za-z0-9-]{1,60})?$') { throw 'HTTP:400:Geçersiz görev' }; $r = Betik-Calistir 'durum.ps1' "-GeriAl $gid" }
                '/api/canliya-al' { $gid = Metin-Alani $v 'id' 80 -Zorunlu; if ($gid -notmatch '^\d{4}(-[A-Za-z0-9-]{1,60})?$') { throw 'HTTP:400:Geçersiz görev' }; $r = Betik-Calistir 'durum.ps1' "-CanliyaAl $gid" }
                '/api/sohbet' { $r = Eylem-Sohbet $v }
                '/api/sohbet-temizle' { $r = Eylem-SohbetTemizle $v }
                '/api/devam' { $r = Eylem-Devam $v }
                '/api/iptal' { $r = Eylem-Iptal $v }
                '/api/birlestir' { $r = Eylem-Birlestir $v }
                '/api/tasi' { $r = Eylem-Tasi $v }
                '/api/komut' { $r = Eylem-Komut $v }
                '/api/paralel-durdur' { $r = Eylem-ParalelDurdur $v }
                '/api/yonetim-iste' { $r = Eylem-YonetimIste }
                '/api/yanit' { $r = Eylem-Yanit $v }
                '/api/bekleyen-yanit' { $r = Eylem-BekleyenYanit $v }
                '/api/kota-sifirla' { $r = Eylem-KotaSifirla $v }
                '/api/yardim-sifirla' { $r = Eylem-YardimSifirla $v }
            }
            if ($null -eq $r) { Yanit-Json $Akis 404 @{ hata = 'Bulunamadı' }; return }
            $kod = 200; if (-not $r.basarili) { $kod = 400 }
            Yanit-Json $Akis $kod $r
            return
        }
        Yanit-Json $Akis 405 @{ hata = 'Yöntem desteklenmiyor' }
    } catch {
        $m = $_.Exception.Message
        if ($m -match '^HTTP:(\d{3}):(.*)$') { Yanit-Json $Akis ([int]$Matches[1]) @{ hata = $Matches[2] }; return }
        # E05b: a record the boundary refuses is a conflict in the stored data (409, fixed code only; no path, value or floor)
        if ($m -cmatch '^(RecordAliasConflict|RecordWorkflowUnknown|RecordSchemaUnsupported|RecordEnumUnknown|RecordReadFailed)$') {
            Ofis-Kayit ('Kayıt sınırdan geçmedi {0} {1}: {2}' -f $I.yontem, $I.yol, $m) 'UYARI'
            try { Yanit-Json $Akis 409 @{ hata = $m } } catch {}; return
        }
        Ofis-Kayit ("İstek hatası {0} {1}: {2} @ {3}" -f $I.yontem, $I.yol, $m, ($_.InvocationInfo.PositionMessage -replace '\s+', ' ')) 'HATA'
        try { Yanit-Json $Akis 500 @{ hata = $m } } catch {}
    }
}

# ---------------------------------------------------------------- başlatma
function Panel-Ac([int]$P) {
    $ek = ''; if ($AcilacakKat) { $ek = "#kat=$AcilacakKat" }
    try { Start-Process "http://127.0.0.1:$P/$ek" } catch { Ofis-Kayit "Tarayıcı açılamadı: $($_.Exception.Message)" 'UYARI' }
}

# A5 · host köprüsü: işlevler ve betik değişkenleri hazır; panel kilidi, port, oturum anahtarı, sunucu.json ve dinleyici kurulmaz
if ($YalnizIslevler) { return }

$mutex = New-Object Threading.Mutex($false, 'Local\AIEkipOfis')
$sahip = $false
try { $sahip = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $sahip = $true }
if (-not $sahip) {
    # Sunucu zaten çalışıyor: yalnızca paneli aç
    $calisan = Json-Oku $SunucuDosyasi
    $p = $Port
    if ($calisan -and $calisan.port) { $p = [int]$calisan.port }
    if ($Ac) { Panel-Ac $p }
    if ($Konsolda) { Write-Host "Ofis paneli zaten çalışıyor: http://127.0.0.1:$p/" }
    exit 0
}

# E05b (#0286): cold read before the listener starts. Each team floor's task records go through the record boundary once
# (Read-RecordView via Gorevleri-Oku) and its cards are built (Durum-Uret), so the first /api/durum is served from the stamp
# caches and no HTTP request waits for the full cold normalisation. Validation is unchanged: a record the boundary rejects
# stays out of the list exactly as on a request. The port is bound and sunucu.json is written only after this step, so
# clients see the panel as not yet started instead of a blocked one. A floor that fails is logged without its id and is
# read on its first request as before; after 45 s no further floor is started.
$isitmaSuresi = [Diagnostics.Stopwatch]::StartNew()
$isitilanKat = 0; $isitmaHatasi = 0
# Katlar-Listesi returns its array as one object (return , $l): assign it as is; @(...) would wrap the whole list as one floor
$isitmaKatlari = @(); try { $isitmaKatlari = Katlar-Listesi } catch { $isitmaHatasi++ }
foreach ($isitmaKati in $isitmaKatlari) {
    if ($isitmaSuresi.Elapsed.TotalSeconds -gt 45) { break }
    try {
        if (-not (Kat-Ekip-mi $isitmaKati)) { continue }
        Kat-Sec ([string]$isitmaKati.id); [void](Durum-Uret); $isitilanKat++
    } catch { $isitmaHatasi++ }
}
try { Kat-Sec 'ana' } catch {}
$isitmaSuresi.Stop()
Ofis-Kayit ('Panel warm-up: {0} floor(s) read, {1} failed, {2} ms' -f $isitilanKat, $isitmaHatasi, $isitmaSuresi.ElapsedMilliseconds)

$dinleyici = $null
$secilenPort = 0
foreach ($aday in ($Port..($Port + 9))) {
    try {
        $d = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $aday)
        $d.ExclusiveAddressUse = $true
        $d.Start()
        $dinleyici = $d; $secilenPort = $aday
        break
    } catch { Ofis-Kayit "Port $aday kullanılamadı: $($_.Exception.Message)" 'UYARI' }
}
if (-not $dinleyici) {
    Ofis-Kayit "Boş port bulunamadı ($Port-$($Port + 9)); çıkılıyor" 'HATA'
    $mutex.ReleaseMutex(); $mutex.Dispose()
    exit 1
}

$rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
$ab = New-Object byte[] 24
$rng.GetBytes($ab)
$script:Anahtar = (($ab | ForEach-Object { $_.ToString('x2') }) -join '')
$ob = New-Object byte[] 20
$rng.GetBytes($ob)
$script:OnizlemeAnahtari = (($ob | ForEach-Object { $_.ToString('x2') }) -join '')
# Uzaktan erişim (telefon): ofis\uzak.json  { "hostlar": ["bilgisayar.tailXXXX.ts.net"], "kullanicilar": ["hesap@ornek.com"] }
# telefon-kur.ps1 yazar. Panel yine yalnızca 127.0.0.1'i dinler; telefondan gelen istekleri Tailscale serve buraya iletir.
$script:UzakHostlar = @(); $script:UzakKullanicilar = @()
$uzak = Json-Oku (Join-Path $OfisKok 'uzak.json')
if ($uzak) {
    $script:UzakHostlar = @(@($uzak.hostlar) | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim().TrimEnd('.').ToLowerInvariant() })
    $script:UzakKullanicilar = @(@($uzak.kullanicilar) | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() })
}
# Hesap bazlı kat kısıtı: uzak.json > kat_kisitlari { "hesap@ornek.com": ["<kat-kimligi>"] }. Bu hesaplar (izinli sayılır) yalnızca listedeki
# katların sayfasını, API'sini ve önizlemelerini kullanır; diğer katlar, bina geneli yazışmalar ve kod çekmecesi kapalıdır.
# #0297 G02 (fail closed): an account that HAS an entry here is restricted. A value that is empty, null, not a string / list of
# strings, or contains anything that is not a floor id ([a-z0-9][a-z0-9-]{0,30}) no longer drops the entry (which used to leave
# the account unrestricted); it becomes the deny marker '#kapali' (matches no floor), and every request of that account gets 403.
# Accounts without an entry (the owner, the local panel) keep their behaviour. A kat_kisitlari block that is not a JSON object
# cannot say which accounts are restricted: then every remote (Tailscale) request is refused; local requests are unaffected.
$script:UzakKatKisitlari = @{}
$script:RemoteRestrictionInvalid = $false
if ($uzak -and $uzak.PSObject.Properties['kat_kisitlari'] -and $null -ne $uzak.kat_kisitlari) {
    if (-not ($uzak.kat_kisitlari -is [Management.Automation.PSCustomObject])) {
        $script:RemoteRestrictionInvalid = $true
        Ofis-Kayit 'uzak.json > kat_kisitlari bir nesne değil; bütün uzak istekler reddedilecek (fail closed)'
    } else {
        foreach ($p in $uzak.kat_kisitlari.PSObject.Properties) {
            $hk = ([string]$p.Name).Trim().ToLowerInvariant()
            if (-not $hk) { continue }
            $ham = @($p.Value | Where-Object { $null -ne $_ })
            $gecerli = ($ham.Count -gt 0)
            $kl = @()
            foreach ($x in $ham) {
                if (-not ($x -is [string])) { $gecerli = $false; break }
                $t = $x.Trim().ToLowerInvariant()
                if (-not $t) { continue }   # blank items were ignored before as well
                if ($t -notmatch '^[a-z0-9][a-z0-9-]{0,30}$') { $gecerli = $false; break }
                if ($kl -notcontains $t) { $kl += $t }
            }
            if (-not $kl.Count) { $gecerli = $false }
            if (-not $gecerli) { $kl = @('#kapali'); Ofis-Kayit 'Kat kısıtı boş ya da geçersiz bir uzak hesap var; bu hesabın erişimi kapalı (fail closed)' }
            $script:UzakKatKisitlari[$hk] = $kl
            if ($UzakKullanicilar -notcontains $hk) { $script:UzakKullanicilar += $hk }
        }
    }
    if ($UzakKatKisitlari.Count) { Ofis-Kayit "Kat kısıtlı uzak hesap: $($UzakKatKisitlari.Count)" }
}
$script:IzinliHostlar = @("127.0.0.1:$secilenPort", "localhost:$secilenPort") + $UzakHostlar
$script:IzinliKokenler = @("http://127.0.0.1:$secilenPort", "http://localhost:$secilenPort") + @($UzakHostlar | ForEach-Object { "https://$_" })
if ($UzakHostlar.Count -gt 0 -and $BosKapanDk -gt 0) { $BosKapanDk = 0; Ofis-Kayit "Uzaktan erişim açık ($($UzakHostlar -join ', ')); panel boşta kapanmaz" }
[IO.File]::WriteAllText($SunucuDosyasi, (ConvertTo-Json -InputObject ([ordered]@{ pid = $PID; port = $secilenPort; adres = "http://127.0.0.1:$secilenPort/"; baslangic = (Get-Date).ToString('o') })), $Utf8)
Ofis-Kayit "Ofis paneli başladı: http://127.0.0.1:$secilenPort/ (PID $PID, boşta kapanma: $BosKapanDk dk)"
# Same processor cores as the main loop (ortak.ps1 > SetOfficeProcessors; ayarlar.json > office_processors.mask). Lanes started here inherit them.
try {
    $cekirdekAyari = Kat-Ayar-Oku; $cekirdekMaskesi = ''
    if ($cekirdekAyari -and $cekirdekAyari.office_processors) { $cekirdekMaskesi = ([string]$cekirdekAyari.office_processors.mask).Trim() }
    if ($cekirdekMaskesi) {
        [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = [IntPtr][Convert]::ToInt64($cekirdekMaskesi, 16)
        Ofis-Kayit "Processor cores: mask $cekirdekMaskesi"
    }
} catch { Ofis-Kayit "Processor mask '$cekirdekMaskesi' was not applied: $($_.Exception.Message)" 'UYARI' }
if ($Ac) { Panel-Ac $secilenPort }

$baglantilar = New-Object Collections.Generic.List[object]
$sonIstek = Get-Date
try {
    while ($true) {
        $is = $false
        while ($dinleyici.Pending()) {
            $c = $dinleyici.AcceptTcpClient()
            $c.NoDelay = $true
            $c.SendTimeout = $script:ResponseSendTimeoutMs   # #0297 backpressure: a stalled reader cannot block the loop
            $baglantilar.Add([pscustomobject]@{ c = $c; s = $c.GetStream(); tampon = (New-Object IO.MemoryStream); bas = (Get-Date) })
            $is = $true
        }
        for ($i = $baglantilar.Count - 1; $i -ge 0; $i--) {
            $b = $baglantilar[$i]
            $bitti = $false
            try {
                if ($b.c.Available -gt 0) {
                    $buf = New-Object byte[] ([Math]::Min($b.c.Available, 65536))
                    $n = $b.s.Read($buf, 0, $buf.Length)
                    if ($n -gt 0) { $b.tampon.Write($buf, 0, $n) }
                    $is = $true
                    $istek = Istek-Coz $b.tampon
                    if ($istek -is [string]) {
                        if ($istek -eq 'buyuk') { Yanit-Metin $b.s 413 'İstek çok büyük' } else { Yanit-Metin $b.s 400 'Bozuk istek' }
                        $bitti = $true
                    } elseif ($istek) {
                        $sonIstek = Get-Date
                        $istekSuresi = [Diagnostics.Stopwatch]::StartNew()
                        Istek-Isle $b.s $istek
                        $istekSuresi.Stop()
                        if ($istekSuresi.ElapsedMilliseconds -gt $SlowRequestMs) { Write-SlowRequestLog $istek.yontem $istek.yol $istekSuresi.ElapsedMilliseconds }
                        $bitti = $true
                    }
                } elseif ($b.c.Client.Poll(0, [Net.Sockets.SelectMode]::SelectRead) -and $b.c.Available -eq 0) {
                    $bitti = $true      # karşı taraf bağlantıyı kapattı
                } elseif (((Get-Date) - $b.bas).TotalSeconds -gt 15) {
                    $bitti = $true      # boş bekleyen bağlantı (ör. tarayıcının ön bağlantısı)
                }
            } catch {
                Ofis-Kayit "Bağlantı hatası: $($_.Exception.Message)" 'UYARI'
                $bitti = $true
            }
            if ($bitti) {
                try { $b.c.Client.Shutdown([Net.Sockets.SocketShutdown]::Send) } catch {}
                try { $b.c.Close() } catch {}
                $baglantilar.RemoveAt($i)
            }
        }
        if (-not $is) {
            try { Bina-Bekcisi-P } catch {}
            if ($BosKapanDk -gt 0 -and $baglantilar.Count -eq 0 -and ((Get-Date) - $sonIstek).TotalMinutes -ge $BosKapanDk) {
                Ofis-Kayit "$BosKapanDk dakikadır istek gelmedi; panel sunucusu kapanıyor"
                break
            }
            Start-Sleep -Milliseconds 25
        }
    }
} catch {
    Ofis-Kayit "Sunucu çöktü: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')" 'HATA'
} finally {
    foreach ($b in $baglantilar) { try { $b.c.Close() } catch {} }
    try { $dinleyici.Stop() } catch {}
    try { if ([IO.File]::Exists($SunucuDosyasi)) { Remove-Item -LiteralPath $SunucuDosyasi -Force } } catch {}
    try { $mutex.ReleaseMutex() } catch {}
    $mutex.Dispose()
    Ofis-Kayit 'Ofis paneli durdu'
}
