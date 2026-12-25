<#
ortak.ps1 - AI Ekip ortak işlevleri (diğer betikler dot-source eder: . "$PSScriptRoot\ortak.ps1")
Windows PowerShell 5.1 uyumludur. Dosya UTF-8 BOM ile kaydedilmelidir (Türkçe karakterler için).
#>
$ErrorActionPreference = 'Stop'
$script:Utf8       = New-Object Text.UTF8Encoding $false
# ---------------------------------------------------------------- şirket binası (katlar)
# Kod tek (bu klasör); her kat (ofis) kendi veri klasöründe çalışır: kadro.json, ayarlar.json, projeler.json, gorevler, durum, calisma...
# Kat AIEKIP_KAT ortam değişkeninden okunur (boşsa 'ana' = AI Ekip Ofisi, verisi bu klasörde). Katlar katlar.json'da tanımlıdır.
$script:KodKok = $PSScriptRoot
function Katlar-Oku {
    $liste = @()
    $y = Join-Path $script:KodKok 'katlar.json'
    if ([IO.File]::Exists($y)) {
        $j = $null
        # E05b bootstrap-safe normalisation: the registry always goes through the record boundary (legacy, canonical v2 and mixed
        # TR/EN all become the legacy view). At engine start ortak.ps1 has not loaded the boundary yet, so record-compat.ps1 and
        # record-consumer.ps1 (definitions only, no ortak.ps1 dependency) are dot-sourced into this call only. A registry the
        # boundary refuses throws (never a silent main-floor fallback); a broken file uses its valid .bak, otherwise main floor only
        # (as before). Boundary files absent (half deployment): only an unversioned legacy registry is read, as before.
        foreach ($sm in @(@('Read-RecordFile', 'record-compat.ps1'), @('Read-RecordView', 'record-consumer.ps1'))) {
            if (Get-Command $sm[0] -CommandType Function -ErrorAction SilentlyContinue) { continue }
            $smYol = Join-Path $script:KodKok $sm[1]
            if ([IO.File]::Exists($smYol)) { . $smYol }
        }
        if ((Get-Command Read-RecordFile -CommandType Function -ErrorAction SilentlyContinue) -and (Get-Command Read-RecordView -CommandType Function -ErrorAction SilentlyContinue)) {
            $j = Read-RecordView $y 'floor'
        } else {
            try { $j = [IO.File]::ReadAllText($y, $script:Utf8) | ConvertFrom-Json } catch {}
            if ($j -and ($j.PSObject.Properties['schemaVersion'] -or $j.PSObject.Properties['floors'])) { throw 'RecordBootstrapSchemaUnsupported' }
        }
        if ($j) { $liste = @($j.katlar | Where-Object { $_ -and ([string]$_.id) -match '^[a-z0-9][a-z0-9-]{0,30}$' }) }
    }
    if (-not @($liste | Where-Object { [string]$_.id -eq 'ana' }).Count) {
        $liste = @([pscustomobject]@{ id = 'ana'; ad = 'AI Team Office'; kisa_ad = 'AI Team'; kat_no = 0; tur = 'ekip'; kok = '' }) + $liste
    }
    return @($liste | ForEach-Object { Kat-Gorunen-Ad $_ })
}
# Yerel görünen ad: katın kendi veri klasöründeki gorunen-ad.json { "ad": "...", "kisa_ad": "..." } katlar.json'daki adı değiştirir.
# Kat veri klasörleri aynaya / canlıya taşınmaz; dosya yalnız bulunduğu makinede geçerlidir. Kimlik, kok, gizli ve kat_no değişmez.
# Geçersiz / bozuk / eksik dosya: katlar.json adı kalır (asla kimliğe düşülmez). Eski ad ad_kaynak / kisa_ad_kaynak alanında tutulur.
function Gorunen-Ad-Gecerli($Deger) {
    if ($null -eq $Deger -or -not ($Deger -is [string])) { return '' }
    $t = $Deger.Trim()
    if ($t.Length -lt 1 -or $t.Length -gt 60 -or $t -match '[\x00-\x1F\x7F]') { return '' }
    return $t
}
function Kat-Gorunen-Ad($K) {
    if (-not $K -or [string]$K.id -eq 'ana' -or -not ([string]$K.kok).Trim()) { return $K }
    try {
        $y = Join-Path (Kat-Koku $K) 'gorunen-ad.json'
        if (-not [IO.File]::Exists($y)) { return $K }
        $t = ([IO.File]::ReadAllText($y, $script:Utf8)).TrimStart([char]0xFEFF)
        if (-not $t.Trim().StartsWith('{')) { return $K }
        $j = ConvertFrom-Json -InputObject $t
        if (-not $j -or $j -is [array] -or $j -is [string]) { return $K }
        foreach ($a in @('ad', 'kisa_ad')) {
            if (-not $j.PSObject.Properties[$a]) { continue }
            $v = Gorunen-Ad-Gecerli $j.$a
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
function Kat-Bul([string]$Id) { foreach ($k in @(Katlar-Oku)) { if ([string]$k.id -eq $Id) { return $k } }; return $null }
function Kat-Koku($K) {
    if (-not $K -or [string]$K.id -eq 'ana' -or -not ([string]$K.kok).Trim()) { return $script:KodKok }
    $y = ([string]$K.kok).Trim()
    if (-not [IO.Path]::IsPathRooted($y)) { $y = Join-Path $script:KodKok $y }
    return [IO.Path]::GetFullPath($y)
}
$script:KatKimligi = ([string]$env:AIEKIP_KAT).Trim().ToLowerInvariant()
if (-not $script:KatKimligi) { $script:KatKimligi = 'ana' }
$script:Kat = Kat-Bul $script:KatKimligi
if (-not $script:Kat) { throw "Bilinmeyen kat: '$($script:KatKimligi)' (katlar.json)" }
if ($script:KatKimligi -ne 'ana' -and [string]$script:Kat.tur -and [string]$script:Kat.tur -ne 'ekip') { throw "'$($script:KatKimligi)' katı bir ekip katı değil (tur: $($script:Kat.tur)); ekip motoru çalışmaz" }
$script:Kok        = Kat-Koku $script:Kat
if (-not [IO.Directory]::Exists($script:Kok)) { [void][IO.Directory]::CreateDirectory($script:Kok) }
$script:YolGorev   = Join-Path $Kok 'gorevler'
$script:YolDurum   = Join-Path $Kok 'durum'
$script:YolGunluk  = Join-Path $Kok 'gunluk'
$script:YolRapor   = Join-Path $Kok 'raporlar'
$script:YolCalisma = Join-Path $Kok 'calisma'
# İstem şablonları kodla gelir (istemler); bir kat aynı adlı dosyayı kendi istemler klasörüne koyarak değiştirebilir
$script:YolIstem   = Join-Path $KodKok 'istemler'
$script:YolKatIstem = Join-Path $Kok 'istemler'
foreach ($d in @($YolGorev, $YolDurum, $YolGunluk, $YolRapor, $YolCalisma)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Force $d | Out-Null }
}
if (-not (Test-Path variable:script:Konsol)) { $script:Konsol = $false }
$script:AktifGorev = ''
$script:AktifAdim  = ''
# Kök neden analizi iptal edilmiş görevler üzerinde çalışır: o sırada iptal izlemesi kapatılır (cozucu.ps1 > Kok-Neden-Belirle)
$script:IptalIzleme = $true
$script:YardimIstegi = $null   # son ajan çağrısının ekip içi yardım isteği (yardim.ps1 > Yardim-Istegi-Kaydet işler)
# Kullanıcının "Devral" komutu: bu adımda { rol = devralan çalışan } (komut.ps1 > Rol-Degisimi-Kur; Ajan-Cagir uygular)
$script:RolDegisimi = $null
# Bu süreç bir paralel hatsa yürüttüğü görev (paralel.ps1 kurar; Gorev-Iptal-mi "paralel-durdur" dosyasına bakar)
$script:ParalelGorev = ''
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

# ---------------------------------------------------------------- dosya / json
function Metin-Oku([string]$Yol) {
    if (-not $Yol -or -not (Test-Path -LiteralPath $Yol)) { return '' }
    # Paylaşımlı okuma: dosyayı başka bir süreç yazmak için açık tutsa da okunur. Örn. ajanın err / out kaydının tanıtıcısını
    # devralıp bırakmayan adb sunucusu ([IO.File]::ReadAllText bu durumda "dosya kullanımda" hatası verip döngüyü kilitliyordu)
    $fs = New-Object IO.FileStream($Yol, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
        $sr = New-Object IO.StreamReader($fs, $Utf8, $true)
        return $sr.ReadToEnd()
    } finally { $fs.Dispose() }
}
function Metin-Yaz([string]$Yol, [string]$Metin) {
    # Süreç başına geçici dosya ve kısa yeniden deneme: ana döngü ile paralel hatlar (paralel.ps1) aynı dosyaya yazabilir
    $tmp = "$Yol.$PID.tmp"
    for ($i = 0; ; $i++) {
        try {
            [IO.File]::WriteAllText($tmp, $Metin, $Utf8)
            if (Test-Path -LiteralPath $Yol) { [IO.File]::Replace($tmp, $Yol, "$Yol.bak") }
            else { [IO.File]::Move($tmp, $Yol) }
            return
        } catch [IO.IOException], [UnauthorizedAccessException] {
            if ($i -ge 6) { try { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } } catch {}; throw }
            Start-Sleep -Milliseconds (50 * ($i + 1))
        }
    }
}
function Json-Oku([string]$Yol) {
    foreach ($aday in @($Yol, "$Yol.bak")) {
        $t = Metin-Oku $aday
        if ($t.Trim()) { try { return ($t | ConvertFrom-Json) } catch {} }
    }
    return $null
}
function Json-Yaz($Nesne, [string]$Yol) { Metin-Yaz $Yol ($Nesne | ConvertTo-Json -Depth 10) }
function Ayarla($Nesne, [string]$Ad, $Deger) {
    if ($Nesne.PSObject.Properties[$Ad]) { $Nesne.$Ad = $Deger }
    else { $Nesne | Add-Member -NotePropertyName $Ad -NotePropertyValue $Deger }
}
function Kisalt([string]$Metin, [int]$Uzunluk = 300) {
    if (-not $Metin) { return '' }
    $m = ($Metin -replace '\s+', ' ').Trim()
    if ($m.Length -le $Uzunluk) { return $m }
    return $m.Substring(0, $Uzunluk) + '...'
}
function Son-Satirlar([string]$Metin, [int]$Adet = 10) {
    if (-not $Metin) { return '' }
    $s = $Metin -split "`r?`n" | Where-Object { $_.Trim() }
    return (@($s) | Select-Object -Last $Adet) -join "`n"
}
function Simdi { (Get-Date).ToString('o') }
function Slug([string]$s) {
    $t = $s.Replace('İ', 'i').Replace('I', 'i').ToLowerInvariant()
    foreach ($c in @(@('ç', 'c'), @('ğ', 'g'), @('ı', 'i'), @('ö', 'o'), @('ş', 's'), @('ü', 'u'), @('â', 'a'), @('î', 'i'), @('û', 'u'))) { $t = $t.Replace($c[0], $c[1]) }
    $t = ($t -replace '[^a-z0-9]+', '-').Trim('-')
    if ($t.Length -gt 40) { $t = $t.Substring(0, 40).Trim('-') }
    if (-not $t) { $t = 'gorev' }
    return $t
}
function Q([string]$s) { '"' + $s + '"' }
# Katın kendi dosyası varsa o, yoksa kodla gelen (ör. kadro istemleri: istemler\kadro\x.md)
function Kok-Dosyasi([string]$Goreli) {
    if (-not $Goreli) { return '' }
    if ([IO.Path]::IsPathRooted($Goreli)) { return $Goreli }
    $k = Join-Path $Kok $Goreli
    if ($Kok -ne $KodKok -and -not (Test-Path -LiteralPath $k)) { return (Join-Path $KodKok $Goreli) }
    return $k
}
# Kodla gelen istemler ana katın unvanlarını kullanır; alt katta kadro unvanları farklıysa ajanın istemi çevrilir (Ajan-Cagir)
$script:VarsayilanUnvanlar = [ordered]@{ lider = 'Engineering Manager'; 'sorun-giderici' = 'Incident Manager'; gelistirici = 'Full-Stack Developer'; denetci = 'Code Reviewer'
    sistem = 'System Administrator'; ag = 'Network Engineer'; tester = 'QA Engineer'; mimar = 'Solution Architect'; guvenlik = 'Security Engineer' }
function Unvan-Uyarla([string]$Metin) {
    if (-not $Metin) { return $Metin }
    if ($KatKimligi -eq 'ana' -and (-not (Get-Command Manifest-Ayari -ErrorAction SilentlyContinue) -or -not @((Manifest-Ayari).pilot).Count)) { return $Metin }
    $k = Read-RecordView (Join-Path $Kok 'kadro.json') 'staff'
    if (Get-Command Manifest-Uyeleri-Birlestir -ErrorAction SilentlyContinue) { $k.uyeler = @(Manifest-Uyeleri-Birlestir $k.uyeler) }
    $es = New-Object 'Collections.Generic.Dictionary[string,string]'
    foreach ($a in $VarsayilanUnvanlar.Keys) {
        $u = ''; foreach ($x in @($k.uyeler)) { if ($x -and [string]$x.anahtar -eq $a -and $x.ad) { $u = [string]$x.ad } }
        $v = [string]$VarsayilanUnvanlar[$a]
        if (-not $u -or $u -eq $v) { continue }
        $es[$v] = $u; $es[$v.ToUpperInvariant()] = $u.ToUpperInvariant()
        # Katın kendi unvanı (ör. "BI QA Engineer" içinde "QA Engineer") yeniden çevrilmesin: kendisine eşlenir, uzun olan önce denenir
        $es[$u] = $u; $es[$u.ToUpperInvariant()] = $u.ToUpperInvariant()
    }
    if (-not @($es.Keys | Where-Object { $es[$_] -cne $_ }).Count) { return $Metin }
    $desen = (@($es.Keys | Sort-Object { $_.Length } -Descending | ForEach-Object { [regex]::Escape($_) }) -join '|')
    $h = $es
    return [regex]::Replace($Metin, $desen, [Text.RegularExpressions.MatchEvaluator]{ param($m) $h[$m.Value] }.GetNewClosure())
}
function Ofis-Adi { if ($script:Kat -and $script:Kat.ad) { return [string]$script:Kat.ad }; return 'AI Team' }
# Adlandırılmış kilitler / görev kimlikleri katlar arasında karışmasın: ana katta boş, diğerlerinde "_<kat>"
function Kat-Soneki { if ($script:KatKimligi -eq 'ana') { return '' }; return '_' + ($script:KatKimligi -replace '[^a-z0-9]', '_') }
# Kat kapalı mı: DURDUR dosyası "Ofis kapatıldı" ile başlıyorsa (panel böyle yazar). Yalnız duraklatma kapalı sayılmaz.
function Kat-Kapali-mi([string]$KatKoku = '') {
    if (-not $KatKoku) { $KatKoku = $Kok }
    $d = Join-Path $KatKoku 'DURDUR'
    if (-not (Test-Path -LiteralPath $d)) { return $false }
    return ((Metin-Oku $d).TrimStart([char]0xFEFF).StartsWith('Ofis kapatıldı'))
}
function Kat-Dongu-Kilidi([string]$Id) { if ($Id -eq 'ana') { return 'Local\AIEkipDongusu' }; return 'Local\AIEkipDongusu_' + ($Id -replace '[^a-z0-9]', '_') }
function Kat-Dongusu-Calisiyor-mu([string]$Id) {
    $m = $null
    if ([Threading.Mutex]::TryOpenExisting((Kat-Dongu-Kilidi $Id), [ref]$m)) { $m.Dispose(); return $true }
    return $false
}
function Kat-Dongusu-Baslat([string]$Id) {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arg = '--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}"' -f $ps, (Join-Path $KodKok 'baslat.ps1')
    $eski = $env:AIEKIP_KAT; $env:AIEKIP_KAT = $Id
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList $arg -WorkingDirectory $KodKok -WindowStyle Hidden | Out-Null }
    finally { $env:AIEKIP_KAT = $eski }
}
# Bina bekçisi (ana katın baslat.ps1'i her bekçi tetiğinde çağırır): açık alt katların döngüsü yoksa ya da kalbi durmuşsa başlatır;
# donmuş döngüyü o katın baslat.ps1'i (kalp yaşına bakarak) kendisi sonlandırır.
function Bina-Bekcisi {
    foreach ($k in @(Katlar-Oku)) {
        $id = [string]$k.id
        if ($id -eq 'ana' -or ([string]$k.tur -and [string]$k.tur -ne 'ekip')) { continue }
        $kk = Kat-Koku $k
        if (-not (Test-Path -LiteralPath (Join-Path $kk 'ayarlar.json'))) { continue }
        if (Kat-Kapali-mi $kk) { continue }
        $calisiyor = Kat-Dongusu-Calisiyor-mu $id
        if ($calisiyor) {
            $kalp = Json-Oku (Join-Path $kk 'durum\kalp.json')
            $yas = 9999; try { $yas = ((Get-Date) - [datetime]$kalp.zaman).TotalMinutes } catch {}
            if ($yas -lt [double]$Ayar.dongu.bekci_dk) { continue }
        }
        Gunluk "Bina bekçisi: $($k.ad) katının döngüsü başlatılıyor"
        try { Kat-Dongusu-Baslat $id } catch { Gunluk "Bina bekçisi: $id başlatılamadı: $($_.Exception.Message)" 'UYARI' }
    }
}

# ---------------------------------------------------------------- günlük
function Gunluk([string]$Mesaj, [string]$Seviye = 'BILGI') {
    $satir = '{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Seviye, $Mesaj
    $yol = Join-Path $YolGunluk ('ekip-{0}.log' -f (Get-Date).ToString('yyyyMMdd'))
    try { [IO.File]::AppendAllText($yol, $satir + "`r`n", $Utf8) } catch {}
    if ($script:Konsol) { Write-Host $satir }
}

# ---------------------------------------------------------------- ayarlar
function Ayarlari-Yukle {
    if (-not (Test-Path -LiteralPath (Join-Path $KodKok 'ayarlar.json')) -and -not (Test-Path -LiteralPath (Join-Path $KodKok 'ayarlar.json.bak'))) { throw 'AI Office is not set up yet. Run .\setup.ps1 first.' }
    # E05b: settings come through the record boundary (record-consumer.ps1); a legacy file is returned exactly as Json-Oku read it
    $a = Read-RecordView (Join-Path $Kok 'ayarlar.json') 'settings'
    # Kapalı hata (fail-closed): ayarlar.json ve .bak okunamazsa yükleme durur. Boş ayarla sürmek korunan_desenler'i (.env, *.pem ...)
    # sessizce kapatırdı (E01b K-1). Dil çözümü buna bağlı değil: Get-OfficeLanguage ayar dosyasını kendisi okur, okunamazsa EN döner.
    if (-not ($a -is [Management.Automation.PSCustomObject])) { throw 'ayarlar.json okunamadı' }
    # Alt katlar ana katın ayarlarını miras alır: katın dosyasında olmayan üst düzey bloklar (ör. paralel, puanlama, model_katalogu)
    # ana kattan gelir. Rol isteyen katmanlar (Product Manager, CTO, Outsource Consultant...) kadroda o çalışan yoksa zaten çalışmaz.
    if ($Kok -ne $KodKok) {
        $ana = Read-RecordView (Join-Path $KodKok 'ayarlar.json') 'settings'
        if ($ana) { foreach ($p in $ana.PSObject.Properties) { if ($p.Name -ne 'language' -and -not $a.PSObject.Properties[$p.Name]) { $a | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value } } }
    }
    $script:Ayar = $a
}
# Processor cores of this process: ayarlar.json > office_processors.mask, a hexadecimal mask such as "FF00" (logical processors 8-15).
# Windows keeps a background program on the slow cores of a hybrid processor, where a loop turn and the test suites take more than
# twice as long. Programs started by this process (agents, checks, tests) inherit the cores. No value: all cores, as before. A value
# this computer refuses changes nothing and is logged once. The loop calls this every turn, so a new value needs no restart.
# The two values survive a reload of the scripts in the same process, so removing the mask frees the cores then too. The panel reads the
# mask only when it starts, and the lanes it opens inherit its cores: after removing the mask, restart the panel.
if (-not (Test-Path variable:script:OfficeProcessorsLimited)) { $script:OfficeProcessorMask = ''; $script:OfficeProcessorsLimited = $false }
$script:SetOfficeProcessors = {
    $istenen = ''
    if ($Ayar -and $Ayar.office_processors) { $istenen = ([string]$Ayar.office_processors.mask).Trim() }
    if ($istenen -ceq $script:OfficeProcessorMask) { return }
    $script:OfficeProcessorMask = $istenen
    if (-not $istenen -and -not $script:OfficeProcessorsLimited) { return }
    $surec = [Diagnostics.Process]::GetCurrentProcess()
    try {
        $maske = [long]0
        if ($istenen) { $maske = [Convert]::ToInt64($istenen, 16) }
        else { $n = [int]$env:NUMBER_OF_PROCESSORS; if ($n -ge 64) { $maske = [long]-1 } else { $maske = ([long]1 -shl $n) - 1 } }
        if ($maske -eq 0) { throw 'the mask is empty' }
        $surec.ProcessorAffinity = [IntPtr]$maske
        $script:OfficeProcessorsLimited = [bool]$istenen
        Gunluk ('Processor cores: {0}' -f $(if ($istenen) { "mask $istenen" } else { 'all' }))
    } catch { Gunluk "Processor mask '$istenen' was not applied: $($_.Exception.Message)" 'UYARI' } finally { $surec.Dispose() }
}
function Projeleri-Yukle {
    $p = Read-RecordView (Join-Path $Kok 'projeler.json') 'project'
    if (-not $p) { $p = [pscustomobject]@{ projeler = @() } }
    return $p
}
function Proje-Bul([string]$AdVeyaKlasor) {
    $p = Projeleri-Yukle
    foreach ($x in @($p.projeler)) {
        if ($x.ad -eq $AdVeyaKlasor) { return $x }
        if ($AdVeyaKlasor -and (Test-Path -LiteralPath $AdVeyaKlasor) -and
            ((Resolve-Path -LiteralPath $AdVeyaKlasor).Path.TrimEnd('\') -eq ([string]$x.klasor).TrimEnd('\'))) { return $x }
    }
    return $null
}

# Kadro anahtarından görünen ad (kadro.json); bulunamazsa anahtarın kendisi
function Calisan-Adi([string]$Anahtar) {
    if (Get-Command Manifest-Pilot-Uye -ErrorAction SilentlyContinue) {
        $m = Manifest-Pilot-Uye $Anahtar
        if ($m -and $m.ad) { return [string]$m.ad }
    }
    $k = Read-RecordView (Join-Path $Kok 'kadro.json') 'staff'
    foreach ($u in @($k.uyeler)) { if ($u -and [string]$u.anahtar -eq $Anahtar -and $u.ad) { return [string]$u.ad } }
    if ($Anahtar -eq 'lider') { return 'Engineering Manager' }
    return $Anahtar
}

# ---------------------------------------------------------------- kalp atışı (bekçi bunu izler)
function Kalp([string]$Durum) {
    try {
        Json-Yaz ([ordered]@{ pid = $PID; zaman = (Simdi); durum = $Durum; gorev = $script:AktifGorev; adim = $script:AktifAdim }) (Join-Path $YolDurum 'kalp.json')
    } catch {}
}

# ---------------------------------------------------------------- günlük sayaçlar
function Sayac-Oku {
    $s = Json-Oku (Join-Path $YolDurum 'sayaclar.json')
    $bugun = (Get-Date).ToString('yyyy-MM-dd')
    if (-not $s -or $s.tarih -ne $bugun) {
        $s = [pscustomobject]@{ tarih = $bugun; claude = 0; codex = 0; gemini = 0; tamamlanan = 0; takilan = 0; ozet_gonderilen = @() }
    }
    return $s
}
# #0297 H08: read-modify-write of a shared state file (sayaclar.json, kilitler.json) under a named mutex per file, so the loop, the
# parallel lines (paralel.ps1), durum.ps1 and the panel do not lose each other's updates. The mutex name comes from the file's full
# path (floor-specific because each floor has its own durum\ folder). $Guncelle runs while the mutex is held; it re-reads the file
# itself and must be short (no agent call). AbandonedMutexException counts as acquired; a timeout throws (never an unlocked write).
# Returns the script block's output. Script block, not a function: no new engine function name (dictionary guard).
$script:InvokeLockedUpdate = {
    param([string]$Dosya, [scriptblock]$Guncelle, [int]$ZamanAsimiMs = 15000)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $kimlik = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([IO.Path]::GetFullPath($Dosya)).ToLowerInvariant()))[0..7] | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    $m = New-Object Threading.Mutex($false, ('Local\AIEkipDosya_' + $kimlik))
    $al = $false
    try { $al = $m.WaitOne($ZamanAsimiMs) } catch [Threading.AbandonedMutexException] { $al = $true }
    if (-not $al) { $m.Dispose(); throw ('Paylaşılan durum dosyası kilitlenemedi ({0} ms): {1}' -f $ZamanAsimiMs, (Split-Path -Leaf $Dosya)) }
    try { & $Guncelle } finally { try { $m.ReleaseMutex() } catch {}; $m.Dispose() }
}
function Sayac-Artir([string]$Ad, [int]$Miktar = 1) {
    $sayacDosyasi = Join-Path $YolDurum 'sayaclar.json'
    & $script:InvokeLockedUpdate $sayacDosyasi {
        $s = Sayac-Oku
        $eski = 0; if ($s.PSObject.Properties[$Ad]) { $eski = [int]$s.$Ad }
        Ayarla $s $Ad ([Math]::Max(0, $eski + $Miktar))
        Json-Yaz $s $sayacDosyasi
    } | Out-Null
}

# ---------------------------------------------------------------- kilitler (limit / giriş sorunu olan araçlar)
function Kilit-Oku {
    $k = Json-Oku (Join-Path $YolDurum 'kilitler.json')
    if (-not $k) { $k = New-Object psobject }
    return $k
}
function Kilit-Koy([string]$Anahtar, [datetime]$Bitis, [string]$Neden) {
    $kilitDosyasi = Join-Path $YolDurum 'kilitler.json'
    & $script:InvokeLockedUpdate $kilitDosyasi {
        $k = Kilit-Oku
        Ayarla $k $Anahtar ([pscustomobject]@{ bitis = $Bitis.ToString('o'); neden = $Neden })
        Json-Yaz $k $kilitDosyasi
    } | Out-Null
    Gunluk ("Kilit: {0} -> {1} ({2})" -f $Anahtar, $Bitis.ToString('dd.MM HH:mm'), $Neden) 'UYARI'
}
function Kilitli([string]$Anahtar) {
    $k = Kilit-Oku
    if (-not $k.PSObject.Properties[$Anahtar]) { return $null }
    $v = $k.$Anahtar
    if ($v -and ([datetime]$v.bitis) -gt (Get-Date)) { return $v }
    return $null
}

# ---------------------------------------------------------------- günlük hak sıfırlama (panel ↺ düğmesi, durum.ps1 -KotaSifirla)
# Ofisin kendi günlük çağrı sayacını (ayarlar.json > gunluk_sinir) sıfırlar ve aracın kullanım / kota sınırı kilitlerini kaldırır.
# Hesaptaki gerçek kota (Anthropic, OpenAI, Google) değişmez; giriş ve model kilitleri kalır, onlar sıfırlamayla düzelmez.
$script:KotaAraclari = @('claude', 'codex', 'gemini')
function Kota-Araclari([string]$Arac) {
    $a = ([string]$Arac).Trim().ToLowerInvariant()
    if ($a -eq 'hepsi') { return $KotaAraclari }
    if ($KotaAraclari -contains $a) { return @($a) }
    throw "Bilinmeyen araç: '$Arac' (claude | codex | gemini | hepsi)"
}
function Kota-Sifirla([string]$Arac) {
    $hedef = @(Kota-Araclari $Arac)
    $onceki = [ordered]@{}
    # #0297 H08: the reset re-reads both files under their update locks, so a concurrent increment or lock is not overwritten
    $sayacDosyasi = Join-Path $YolDurum 'sayaclar.json'
    & $script:InvokeLockedUpdate $sayacDosyasi {
        $s = Sayac-Oku
        foreach ($a in $hedef) {
            $v = 0; if ($s.PSObject.Properties[$a]) { $v = [int]$s.$a }
            $onceki[$a] = $v
            Ayarla $s $a 0
        }
        Json-Yaz $s $sayacDosyasi
    } | Out-Null
    $kilitDosyasi = Join-Path $YolDurum 'kilitler.json'
    $kalkan = @(& $script:InvokeLockedUpdate $kilitDosyasi {
        $k = Kilit-Oku
        $sil = @(@($k.PSObject.Properties) | Where-Object { ($hedef -contains ([string]$_.Name -split ':')[0]) -and ([string]$_.Value.neden -match '(?i)sınır|kota') } | ForEach-Object { [string]$_.Name })
        foreach ($ad in $sil) { $k.PSObject.Properties.Remove($ad) }
        if ($sil.Count) { Json-Yaz $k $kilitDosyasi }
        $sil
    })
    $ozet = @($hedef | ForEach-Object { '{0} {1} -> 0' -f $_, $onceki[$_] }) -join ', '
    $ek = ''; if ($kalkan.Count) { $ek = '; kaldırılan kilitler: ' + ($kalkan -join ', ') }
    Gunluk "Günlük hak sıfırlandı (kullanıcı): $ozet$ek"
    return [pscustomobject]@{ araclar = $hedef; onceki = [pscustomobject]$onceki; kilitler = $kalkan }
}
# Bu araçların günlük sınırı ya da kullanım / kota sınırı yüzünden takılan ya da yeniden denemeyi bekleyen işler
function Sinirdan-Duran-Gorevler([string[]]$Araclar) {
    $desen = '(?i)\b(' + (@($Araclar | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')/[^|]*?(günlük sınır doldu|kullanım sınırı|kota sınırı|usage limit|(hit|reached) your [^|]{0,30}limit)'
    $l = @()
    foreach ($g in @(Gorevleri-Listele)) {
        $asama = [string]$g.asama
        if ($asama -eq 'takildi') {
            $son = @(@($g.gecmis) | Where-Object { $_ -and [string]$_.olay -eq 'takıldı' } | Select-Object -Last 1)
            $metin = [string]$g.son_hata; if ($son.Count) { $metin += ' | ' + [string]$son[0].ayrinti }
            if ($metin -match $desen) { $l += $g }
        } elseif ((@('tamam', 'iptal', 'bekliyor_kullanici') -notcontains $asama) -and $g.sonraki_deneme -and ([string]$g.son_hata -match $desen)) { $l += $g }
    }
    return $l
}

# ---------------------------------------------------------------- sınır beklemesi (deneme hakkı yakmadan)
# Araç yalnız sınır yüzünden kapalıysa (günlük sınır, kullanım / kota sınırı kilidi, Claude kullanım hakkı az) en erken açılış saatini
# döner; açıksa ya da başka bir nedenle kapalıysa (model kilidi, çalıştırılabilir dosya yok) $null. -YalnizKilit: yalnız
# kilide bakar (araç çalışıp sınır / giriş hatası verince Claude / Codex / Gemini kilidi koyar).
# A sign-in problem counts as a wait too: it used to burn all four attempts within an hour and park the job, and the job
# then stayed parked even when another tool was free again. The tool is tried again when its lock ends, and the owner is reminded.
$script:WaitingLockPattern = '(?i)sınır|kota|giriş|login required'
function Sinir-Acilisi($Giris, [string]$Neden = '', [switch]$YalnizKilit) {
    $simdi = Get-Date
    $arac = [string]$Giris.arac
    $acilis = $null
    # A private floor sends no notifications, so nobody would hear of a lost sign-in there: its job is parked as before, where it is seen
    $bekleten = $script:WaitingLockPattern; if ($script:Kat -and $script:Kat.gizli) { $bekleten = '(?i)sınır|kota' }
    foreach ($ad in @($arac, ('{0}:{1}' -f $arac, $Giris.model))) {
        $kl = Kilitli $ad
        if (-not $kl) { continue }
        if ([string]$kl.neden -notmatch $bekleten) { return $null }
        $b = [datetime]$kl.bitis
        if (-not $acilis -or $b -gt $acilis) { $acilis = $b }
    }
    if ($YalnizKilit) { return $acilis }
    if ($arac -eq 'claude') {
        $pay = & $script:ClaudeShareNow
        if ($pay) { if ($pay.blocked -and (-not $acilis -or $pay.opens -gt $acilis)) { $acilis = $pay.opens }; return $acilis }   # the daily number does not apply
    }
    $sinir = 0
    if ($Ayar.gunluk_sinir -and $Ayar.gunluk_sinir.PSObject.Properties[$arac]) { $sinir = [int]$Ayar.gunluk_sinir.$arac }
    $s = Sayac-Oku
    $kullanilan = 0; if ($s.PSObject.Properties[$arac]) { $kullanilan = [int]$s.$arac }
    if ($sinir -gt 0 -and $kullanilan -ge $sinir) {
        $gece = $simdi.Date.AddDays(1).AddMinutes(1)   # sayaç gün değişince sıfırlanır (Sayac-Oku)
        if (-not $acilis -or $gece -gt $acilis) { $acilis = $gece }
    }
    # Etkileşimli Claude hakkı az: açılış saati bilinmez, yarım saatte bir yeniden bakılır
    if (-not $acilis -and [string]$Neden -match '(?i)kullanım hakkı az') { $acilis = $simdi.AddMinutes(30) }
    return $acilis
}
# Hata metni yalnız sınır kaynaklı mı: "<çalışan> çalışamadı: arac/model: neden | arac/model: neden" parçalarının hepsi sınır, kota ya
# da "atlandı", en az biri sınır. Geçmiş kayıtları 400 karakterde kesilir; yarım kalan parça sınır sözcüğü içermiyorsa $false.
$script:SinirHataDeseni = '(?i)günlük sınır doldu|kullanım sınırı|kota sınırı|kullanım hakkı az|usage limit|hit your .{0,30}limit|rate.?limit|\b429\b|quota|exceeded your'
function Sinir-Hatasi-mi([string]$Metin) {
    if (-not $Metin) { return $false }
    $m = [regex]::Match($Metin, '(?i)\b(claude|codex|gemini)/')
    if (-not $m.Success) { return $false }
    $sinirVar = $false
    foreach ($p in @($Metin.Substring($m.Index) -split '\s\|\s')) {
        $p = $p.Trim(); if (-not $p) { continue }
        $pm = [regex]::Match($p, '(?i)^(claude|codex|gemini)/[^:\s]*:\s*(?<neden>.*)$')
        if (-not $pm.Success) { return $false }
        $neden = $pm.Groups['neden'].Value
        if ($neden -match '^atlandı') { continue }
        if ($neden -match $SinirHataDeseni) { $sinirVar = $true; continue }
        return $false
    }
    return $sinirVar
}
# Günlük hak sıfırlanınca bu aşamada yalnız sınır yüzünden yanan deneme haklarını geri verir (son $G.deneme başarısız denemeye
# bakar; başka nedenle başarısız olanlar sayılı kalır). Geri verilen hak sayısını döner.
function Sinir-Denemelerini-Geri-Ver($G) {
    $n = [int]$G.deneme
    if ($n -le 0) { return 0 }
    $liste = @(@($G.gecmis) | Where-Object { $_ })
    $geri = 0; $bakilan = 0
    for ($i = $liste.Count - 1; $i -ge 0 -and $bakilan -lt $n; $i--) {
        $o = $liste[$i]
        if ([string]$o.olay -ne 'deneme başarısız') { continue }
        if ([string]$o.asama -ne [string]$G.asama) { break }
        $bakilan++
        if (Sinir-Hatasi-mi ([string]$o.ayrinti)) { $geri++ }
    }
    if ($geri) { $G.deneme = [Math]::Max(0, $n - $geri) }
    return $geri
}

# ---------------------------------------------------------------- araç yolları
function Codex-Exe {
    if ($Ayar.codex.exe -and (Test-Path -LiteralPath $Ayar.codex.exe -PathType Leaf)) { return [string]$Ayar.codex.exe }
    if ($script:CodexYolu -and (Test-Path -LiteralPath $script:CodexYolu)) { return $script:CodexYolu }
    $pkg = Get-AppxPackage -Name 'OpenAI.Codex' -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($pkg) {
        $a = Join-Path $pkg.InstallLocation 'app\resources\codex.exe'
        if (Test-Path -LiteralPath $a) { $script:CodexYolu = $a; return $a }
    }
    $c = Get-Command codex -ErrorAction SilentlyContinue
    if ($c) { $script:CodexYolu = $c.Source; return $c.Source }
    return $null
}
function Gemini-Exe {
    if ($Ayar.gemini.exe -and (Test-Path -LiteralPath $Ayar.gemini.exe -PathType Leaf)) { return [string]$Ayar.gemini.exe }
    $c = Get-Command gemini.cmd -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

# ---------------------------------------------------------------- süreç çalıştırma (zaman aşımı + kalp atışı)
function Surec-Calistir {
    param(
        [Parameter(Mandatory)][string]$Komut,   # cmd.exe içinde çalışacak komut (yönlendirmeler hariç)
        [string]$Girdi = '',
        [Parameter(Mandatory)][string]$Cikti,
        [string]$Hata = '',                     # boşsa stderr çıktıya eklenir
        [Parameter(Mandatory)][string]$Klasor,
        [int]$ZamanAsimiDk = 30,
        [string]$Etiket = 'surec'
    )
    $ic = $Komut
    if ($Girdi) { $ic += ' < ' + (Q $Girdi) }
    $ic += ' > ' + (Q $Cikti)
    if ($Hata) { $ic += ' 2> ' + (Q $Hata) } else { $ic += ' 2>&1' }
    $bas = Get-Date
    $p = Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList ('/d /s /c "' + $ic + '"') `
        -WorkingDirectory $Klasor -WindowStyle Hidden -PassThru
    $null = $p.Handle
    $asim = $false
    $iptal = $false
    $gorevId = [string]$script:AktifGorev
    # Ctrl+C or an error in this window runs only the finally block: never leave a hidden agent working behind a closed window
    try {
    while (-not $p.WaitForExit(15000)) {
        Kalp "$Etiket çalışıyor"
        # Kullanıcı görevi bu süreç çalışırken iptal ettiyse (panel / durum.ps1 -Iptal) işi bitirmesini bekleme
        if ($script:IptalIzleme -and $gorevId -and (Gorev-Iptal-mi $gorevId)) {
            $iptal = $true
            Gunluk "Görev $gorevId iptal edildi; çalışan $Etiket süreç ağacı sonlandırılıyor (PID $($p.Id))" 'UYARI'
            $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            try { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id 2>&1 | Out-Null } catch {} finally { $ErrorActionPreference = $eap }
            $null = $p.WaitForExit(20000)
            break
        }
        if (((Get-Date) - $bas).TotalMinutes -ge $ZamanAsimiDk) {
            $asim = $true
            Gunluk "$Etiket zaman aşımına uğradı ($ZamanAsimiDk dk), süreç ağacı sonlandırılıyor" 'UYARI'
            & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id 2>$null | Out-Null
            $null = $p.WaitForExit(20000)
            break
        }
    }
    } finally {
        if (-not $p.HasExited) {
            $son = [Diagnostics.ProcessStartInfo]::new("$env:SystemRoot\System32\taskkill.exe", "/T /F /PID $($p.Id)")
            $son.UseShellExecute = $false; $son.CreateNoWindow = $true; [void][Diagnostics.Process]::Start($son).WaitForExit(10000)
        }
    }
    $kod = -1
    if (-not $asim -and -not $iptal) { $kod = $p.ExitCode }
    return [pscustomobject]@{ kod = $kod; zaman_asimi = $asim; iptal = $iptal; sure_sn = [int]((Get-Date) - $bas).TotalSeconds }
}

# ---------------------------------------------------------------- git
function Git-Calistir([string]$Klasor, [string[]]$Arg, [switch]$Sessiz) {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $o = & git -c core.quotepath=off -C $Klasor @Arg 2>&1 | ForEach-Object { "$_" }
        $script:GitKod = $LASTEXITCODE
    } finally { $ErrorActionPreference = $eap }
    $metin = (@($o) -join "`n").Trim()
    if ($script:GitKod -ne 0 -and -not $Sessiz) { throw ("git {0} başarısız ({1}): {2}" -f ($Arg -join ' '), $script:GitKod, (Kisalt $metin 400)) }
    return $metin
}
# Büyük çıktıları (diff) UTF-8 bozulmadan dosyaya alır
function Git-Dosyaya([string]$Klasor, [string]$ArgMetni, [string]$Dosya) {
    $s = Surec-Calistir -Komut ('git -c core.quotepath=off --no-pager ' + $ArgMetni) -Cikti $Dosya -Hata "$Dosya.err" -Klasor $Klasor -ZamanAsimiDk 5 -Etiket 'git'
    return (Metin-Oku $Dosya)
}

# ---------------------------------------------------------------- değişen dosya sınırı (otomatik kontrol)
# Kanıt klasörlerindeki dosyalar (ayarlar.json > gorev.kanit_klasorleri; ayar yoksa cikti/) ayrı sayılır. Kapsam taşması sınırı
# (gorev.max_degisen_dosya) yalnızca kod ve öbür dosyalara uygulanır; kanıtlar kendi sınırına (gorev.max_kanit_dosya; ayar yoksa 300,
# 0 = sınırsız) bağlıdır. Klasör yolu depo kökünden başlar: cikti/ kanıttır, host/cikti/ değildir.
function Kanit-Klasorleri {
    $k = @('cikti/')
    if ($Ayar -and $Ayar.gorev -and $Ayar.gorev.PSObject.Properties['kanit_klasorleri']) { $k = @($Ayar.gorev.kanit_klasorleri | Where-Object { $_ }) }
    return @($k | ForEach-Object { ([string]$_).Trim().Replace('\', '/').Trim('/') } | Where-Object { $_ } | ForEach-Object { $_ + '/' })
}
function Kanit-Dosyasi-mi([string]$Yol, [string[]]$Klasorler) {
    $y = $Yol.Trim().Trim('"').Replace('\', '/').TrimStart('/')
    foreach ($k in @($Klasorler | Where-Object { $_ })) { if ($y.StartsWith($k, [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}
# Değişen dosyaları kod / kanıt diye ayırır, sınırları denetler; rapor satırları önce kod ve öbür dosyaları gösterir (en çok 40 satır)
function Dosya-Siniri-Denetle([string[]]$Dosyalar) {
    $klasorler = @(Kanit-Klasorleri)
    $kod = New-Object 'Collections.Generic.List[string]'
    $kanit = New-Object 'Collections.Generic.List[string]'
    foreach ($f in @($Dosyalar | Where-Object { $_ -and $_.Trim() })) { if (Kanit-Dosyasi-mi $f $klasorler) { $kanit.Add($f) } else { $kod.Add($f) } }
    $maxKod = [int]$Ayar.gorev.max_degisen_dosya
    $maxKanit = 300; if ($Ayar.gorev.PSObject.Properties['max_kanit_dosya']) { $maxKanit = [int]$Ayar.gorev.max_kanit_dosya }
    $sorunlar = @()
    if ($kod.Count -gt $maxKod) { $sorunlar += "Çok fazla dosya değişmiş ($($kod.Count) kod ve öbür dosya, sınır $maxKod); kapsam taşmış olabilir." }
    if ($maxKanit -gt 0 -and $kanit.Count -gt $maxKanit) { $sorunlar += "Çok fazla kanıt dosyası değişmiş ($($kanit.Count), sınır $maxKanit; $($klasorler -join ', ')); kanıtlar birleştirilmeli ya da azaltılmalı." }
    $toplam = $kod.Count + $kanit.Count
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("### Değişen dosyalar ($toplam)")
    $kanitSiniri = "$maxKanit"; if ($maxKanit -le 0) { $kanitSiniri = 'sınırsız' }
    if ($klasorler.Count) { [void]$sb.AppendLine("Kod ve öbür dosyalar: $($kod.Count) / $maxKod · kanıt ($($klasorler -join ', ')): $($kanit.Count) / $kanitSiniri") }
    else { [void]$sb.AppendLine("Kod ve öbür dosyalar: $($kod.Count) / $maxKod (kanıt klasörü tanımlı değil)") }
    $liste = @($kod) + @($kanit)
    foreach ($f in ($liste | Select-Object -First 40)) { [void]$sb.AppendLine("- $f") }
    if ($liste.Count -gt 40) { [void]$sb.AppendLine("- … ve $($liste.Count - 40) dosya daha") }
    return [pscustomobject]@{ kod = @($kod); kanit = @($kanit); toplam = $toplam; sorunlar = @($sorunlar); rapor = $sb.ToString().TrimEnd() }
}
# İnceleme istemlerindeki diff'te kanıt dosyaları sona alınır: diff karakter sınırında kesilince kod değişiklikleri görünür kalır
function Diff-Kod-Once([string]$Diff) {
    $klasorler = @(Kanit-Klasorleri)
    if (-not $Diff -or -not $klasorler.Count) { return $Diff }
    $kod = New-Object Text.StringBuilder
    $kanit = New-Object Text.StringBuilder
    foreach ($p in [regex]::Split($Diff, '(?m)^(?=diff --git )')) {
        if (-not $p) { continue }
        $bas = ($p -split "`n", 2)[0]
        $yol = $bas -replace '^diff --git "?a/', ''
        if ($bas -ne $yol -and (Kanit-Dosyasi-mi $yol $klasorler)) { [void]$kanit.Append($p) } else { [void]$kod.Append($p) }
    }
    return ($kod.ToString() + $kanit.ToString())
}

# ---------------------------------------------------------------- şablon doldurma
function Sablon-Doldur([string]$SablonAdi, [hashtable]$Degerler) {
    $s = ''
    if ($YolKatIstem -ne $YolIstem) { $s = Metin-Oku (Join-Path $YolKatIstem $SablonAdi) }
    if (-not $s) { $s = Metin-Oku (Join-Path $YolIstem $SablonAdi) }
    if (-not $s) { throw "İstem şablonu bulunamadı: $SablonAdi" }
    $d = $Degerler
    $deg = [Text.RegularExpressions.MatchEvaluator]{
        param($m)
        $ad = $m.Groups[1].Value
        if ($d.ContainsKey($ad)) { return [string]$d[$ad] }
        return $m.Value
    }.GetNewClosure()
    return [regex]::Replace($s, '\{([A-Z_]+)\}', $deg)
}
# ---------------------------------------------------------------- ajan protokolü (E04a, sözlük 2.6)
# Ajan çıktısındaki etiketlerin, değerlerin, yardım bloğunun ve bölüm başlıklarının TEK tanımı. İç model TR kalır (E05'e kadar):
# her EN biçim okunurken iç TR değere çevrilir. Adlar 02-sozluk.json > protokol-belirteci (2.6) girdileridir; yeni ad buraya
# sözlükte onaylanmadan girmez. Erişimde dizinleyici kullan ($script:ProtocolDefinition['values']): .Values / .Keys tablonun
# kendi özellikleridir. Üst anahtarlar (version, labels, values, help, headings) mimari kararla sabittir.
$script:ProtocolDefinition = [ordered]@{
    version  = 1
    # iç TR etiket -> EN etiket (satır başı "ETİKET: değer")
    labels   = [ordered]@{
        'KARAR' = 'DECISION'; 'KAPSAM' = 'SCOPE'; 'ATAMA' = 'ASSIGNMENT'; 'PUAN' = 'SCORE'; 'PUAN_GEREKCE' = 'SCORE_REASON'
        'QA_TESTI' = 'QA_TEST'; 'SORUMLU' = 'OWNER'; 'EK_INCELEME' = 'EXTRA_REVIEW'; 'GELISTIRME_ONERISI' = 'DEV_PROPOSAL'
        'GUVENLIK_HASSAS' = 'SECURITY_SENSITIVE'; 'TEST_KOMUTU' = 'TEST_COMMAND'; 'IS' = 'TASK'; 'YARDIM' = 'HELP'
        'DOGRULAMA_EKLE' = 'ADD_VERIFICATION'; 'KONTROL' = 'CHECK'; 'AŞAMA' = 'STAGE'; 'ONCELIK' = 'PRIORITY'
        'DUZELTECEK' = 'FIX_BY'; 'TEST_DOSYASI' = 'TEST_FILE'; 'COMMIT' = 'COMMIT'; 'ALAN' = 'DOMAIN'; 'ALT_NEDEN' = 'SUB_CAUSE'
        'ARANAN' = 'WANTED'; 'BASLIK' = 'TITLE'; 'BEKLE_DK' = 'WAIT_MIN'; 'HEDEF' = 'TARGET'; 'INCELEYEN' = 'REVIEWER'
        'KATEGORI' = 'CATEGORY'; 'KIM' = 'WHO'; 'KONU' = 'TOPIC'; 'NASIL_ACILIR' = 'HOW_TO_OPEN'; 'ONAY_ISTE' = 'REQUEST_APPROVAL'
        'ONAY_SONRASI' = 'AFTER_APPROVAL'; 'OZET' = 'SUMMARY'; 'PROJE' = 'PROJECT'; 'ROL' = 'ROLE'; 'TUR' = 'ROUND'
        'KALAN' = 'REMAINING'; 'DESTEK' = 'SUPPORT'; 'KAT' = 'FLOOR'; 'YENI_PROJE' = 'NEW_PROJECT'
    }
    # değerleri belirteç olan etiketler: iç TR değer -> EN değer (KAPSAM değerleri json-degeri kapsam=* girdileridir)
    values   = [ordered]@{
        'KARAR'           = [ordered]@{
            'HAZIR' = 'READY'; 'PLAN_HAZIR' = 'PLAN_READY'; 'ONAY' = 'APPROVE'; 'DUZELT' = 'FIX'; 'RET' = 'REJECT'; 'SORU_VAR' = 'QUESTION'
            'ISE_ALIM' = 'HIRE'; 'TAMAM' = 'COMPLETE'; 'YAPILAMADI' = 'UNABLE'; 'MEVCUT' = 'EXISTING'; 'ISE_ALINDI' = 'HIRED'
            'YAPILAMAZ' = 'NOT_FEASIBLE'; 'ONAYLA' = 'GREENLIGHT'; 'REVIZE' = 'REVISE'; 'REDDET' = 'DECLINE'; 'YONLENDIR' = 'ROUTE'
            'AKTAR' = 'REASSIGN'; 'KULLANICI' = 'ASK_USER'; 'ATA' = 'ASSIGN'; 'YANIT' = 'ANSWER'; 'YARATICI' = 'CREATIVE'
            'KABUL' = 'ACCEPT'; 'KAT' = 'FLOOR'; 'YAZILIM' = 'SOFTWARE'; 'ALTYAPI' = 'INFRASTRUCTURE'; 'UZMAN' = 'SPECIALIST'
            'BIRLIKTE' = 'COLLABORATE'; 'YENIDEN_DENE' = 'RETRY'
        }
        'KONTROL'         = [ordered]@{ 'GEÇTİ' = 'PASSED'; 'KALDI' = 'FAILED'; 'BEKLİYOR' = 'WAITING' }
        'QA_TESTI'        = [ordered]@{ 'evet' = 'yes'; 'hayır' = 'no'; 'yok' = 'none' }
        'GUVENLIK_HASSAS' = [ordered]@{ 'evet' = 'yes'; 'hayır' = 'no' }
        'EK_INCELEME'     = [ordered]@{ 'yok' = 'none' }
        'KAPSAM'          = [ordered]@{ 'kucuk' = 'small'; 'orta' = 'medium'; 'buyuk' = 'large' }
    }
    # yardım bloğu: çit adı (yardim) ve JSON alanları; surum yoksa 1 sayılır
    help     = [ordered]@{ 'yardim' = 'help'; 'ne' = 'what'; 'neden' = 'why'; 'kim' = 'who'; 'hemen' = 'urgent'; 'kabul' = 'acceptance'; 'surum' = 'version' }
    # bölüm başlıkları (Bolum-Oku) ve teslim kartı zarfı (dile bağlı değil, TR = EN)
    headings = [ordered]@{
        '## Açık kalanlar' = '## Open items'; '## Brif' = '## Brief'; '## Danışman brifi' = '## Consultant brief'; '## Ekip ilkeleri' = '## Team principles'
        '## Gerekçe' = '## Rationale'; '## İş' = '## Task'; '## Kabul' = '## Acceptance'; '## Kendi kontrolüm' = '## Self-check'
        '## Kullanıcıya' = '## For the user'; '## Not' = '## Note'; '## Sonuç' = '## Result'; '## Sorular' = '## Questions'; '## Talep' = '## Request'
        '## Talep özeti' = '## Request summary'; '## Teknoloji yığını' = '## Technology stack'; '## Teslimler' = '## Deliverables'
        '## Teşhis' = '## Diagnosis'; '## Yanıt' = '## Answer'; '## Yapılanlar' = '## Done'; '## Önlem' = '## Prevention'; '## Özet' = '## Summary'
        '<!-- delivery-card:v1' = '<!-- delivery-card:v1'; '## delivery-card:end' = '## delivery-card:end'
    }
}
# İç TR etiket(ler) için satır başı etiket seçeneği: "(?:KARAR|DECISION(?!\w))". $Dil: '' ikisi, 'tr' yalnız TR (AŞAMA için ASCII
# yazım ASAMA dahil), 'en' yalnız EN (EN etiket TR ile aynıysa boş döner). TR etiket bir EN etiketin başıysa (PROJE / PROJECT)
# EN satırı TR sanılmaz; TR tarafının kalan davranışı (önek toleransı dahil) bugünküyle aynıdır.
function Get-ProtocolLabelPattern([string[]]$Etiket, [string]$Dil = '') {
    $etiketler = $script:ProtocolDefinition['labels']
    $enTum = @(@($etiketler.Keys) | ForEach-Object { [string]$etiketler[$_] })
    $parca = New-Object System.Collections.Generic.List[string]
    foreach ($e in @($Etiket)) {
        $tr = [string]$e
        if (-not $tr) { continue }
        $en = ''; if ($etiketler.Contains($tr)) { $en = [string]$etiketler[$tr] }
        if ($Dil -ne 'en') {
            $trSecenek = @($tr); if ($tr -ceq ('A' + [char]0x015E + 'AMA')) { $trSecenek += 'ASAMA' }
            foreach ($t in $trSecenek) {
                $haric = @($enTum | Where-Object { $_.Length -gt $t.Length -and $_.StartsWith($t, [StringComparison]::Ordinal) } | ForEach-Object { '(?!' + [regex]::Escape($_.Substring($t.Length)) + ')' })
                $parca.Add([regex]::Escape($t) + ($haric -join ''))
            }
        }
        if ($Dil -ne 'tr' -and $en -and $en -cne $tr) { $parca.Add([regex]::Escape($en) + '(?!\w)') }
    }
    if ($parca.Count -eq 0) { return '' }
    return '(?:' + ($parca -join '|') + ')'
}
# Bir etiketin yakalanmış tek TR ya da EN değerini iç TR değere çevirir (büyük / küçük harf duyarsız); değer belirteci olmayan
# etikette ya da bilinmeyen değerde ''.
function Resolve-ProtocolToken([string]$Etiket, [string]$Deger) {
    $d = ([string]$Deger).Trim()
    $tum = $script:ProtocolDefinition['values']
    if (-not $d -or -not $tum.Contains([string]$Etiket)) { return '' }
    $harita = $tum[[string]$Etiket]
    foreach ($tr in @($harita.Keys)) {
        if ([string]::Equals($d, [string]$tr, [StringComparison]::OrdinalIgnoreCase) -or [string]::Equals($d, [string]$harita[$tr], [StringComparison]::OrdinalIgnoreCase)) { return [string]$tr }
    }
    return ''
}
# Tek çözümleyici: metinde iç TR etiketin TR ve EN satırlarını okur. $Desen etiketten sonrasını tarif eder (ilk grup değerdir).
# Dönüş: iç TR değer (TR biçim yazıldığı gibi, EN belirteç iç TR değere çevrilmiş); bulunamazsa ''; ÇELİŞKİDE $null (çelişki bayrağı).
# Çelişki kuralı: en az bir EN biçim (EN etiket ya da EN değer) varsa ve değerler (belirteçler iç TR'ye çevrilerek) farklıysa yanıt
# geçersizdir; neden günlüğe yazılır. Yalnız TR satırlarında bugünkü gibi ilk eşleşme geçerlidir (eski yanıtlar aynen okunur).
function Read-ProtocolValue([string]$Metin, [string]$Etiket, [string]$Desen = '\W{0,4}\s*(.+?)\s*$', [switch]$BuyukKucukDuyarsiz) {
    $metinLf = ([string]$Metin) -replace "`r`n", "`n"
    $bayrak = '(?m)'; if ($BuyukKucukDuyarsiz) { $bayrak = '(?im)' }
    $bulunan = New-Object System.Collections.Generic.List[object]
    foreach ($dil in @('tr', 'en')) {
        $p = Get-ProtocolLabelPattern @($Etiket) $dil
        if (-not $p) { continue }
        foreach ($m in [regex]::Matches($metinLf, $bayrak + '^\W{0,4}' + $p + $Desen)) {
            $ham = $m.Groups[1].Value.Trim('*', ' ', '`')
            $tr = Resolve-ProtocolToken $Etiket $ham
            $enDeger = ($tr -and -not [string]::Equals($ham, $tr, [StringComparison]::OrdinalIgnoreCase))
            $deger = $ham; if ($enDeger) { $deger = $tr }
            $karsilastir = $ham; if ($tr) { $karsilastir = $tr }
            $bulunan.Add([pscustomobject]@{ yer = $m.Index; deger = $deger; karsilastir = $karsilastir; en = ($dil -eq 'en' -or $enDeger) })
        }
    }
    if ($bulunan.Count -eq 0) { return '' }
    $sirali = @($bulunan | Sort-Object yer)
    if (@($sirali | Where-Object { $_.en }).Count -eq 0) { return $sirali[0].deger }
    $farkli = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($b in $sirali) { [void]$farkli.Add([string]$b.karsilastir) }
    if ($farkli.Count -eq 1) { return $sirali[0].deger }
    $ozet = (@($farkli) -join ' / '); if ($ozet.Length -gt 200) { $ozet = $ozet.Substring(0, 200) + '…' }
    Gunluk ("Ajan yanıtı geçersiz: {0} etiketinde çelişen TR/EN değerler ({1})" -f $Etiket, $ozet) 'UYARI'
    return $null
}
function Karar-Oku([string]$Metin) {
    $v = Read-ProtocolValue $Metin 'KARAR' '\W{0,4}\s*([A-ZÇĞİÖŞÜ_]+)'
    if ($null -eq $v -or -not $v) { return '' }
    return ([string]$v).ToUpperInvariant()
}
function Alan-Oku([string]$Metin, [string]$Ad) {
    $v = Read-ProtocolValue $Metin $Ad
    if ($null -eq $v) { return '' }
    return [string]$v
}

# ---------------------------------------------------------------- araç uygunluğu
# Claude's real share (claude-share.ps1); $null = no reading yet, the daily number of calls applies
$script:ClaudeShareNow = {
    if (-not $script:ClaudeShare) { return $null }
    return (& $script:ClaudeShare (& $script:NewestRights @((Join-Path $YolDurum 'arac-haklari.json'), (Join-Path $KodKok 'durum\arac-haklari.json'))) $Ayar (Get-Date))
}
function Arac-Uygun($Giris) {
    $arac = [string]$Giris.arac
    $pay = $null; if ($arac -eq 'claude') { $pay = & $script:ClaudeShareNow }
    $sinir = 0
    if ($Ayar.gunluk_sinir.PSObject.Properties[$arac]) { $sinir = [int]$Ayar.gunluk_sinir.$arac }
    $s = Sayac-Oku
    $kullanilan = 0; if ($s.PSObject.Properties[$arac]) { $kullanilan = [int]$s.$arac }
    if ($sinir -gt 0 -and $kullanilan -ge $sinir -and -not $pay) { return "günlük sınır doldu ($kullanilan/$sinir)" }
    $kl = Kilitli $arac
    if ($kl) { return "$($kl.neden) ($(([datetime]$kl.bitis).ToString('HH:mm'))'e kadar)" }
    $kl = Kilitli ("{0}:{1}" -f $arac, $Giris.model)
    if ($kl) { return "$($kl.neden) ($(([datetime]$kl.bitis).ToString('HH:mm'))'e kadar)" }
    switch ($arac) {
        'claude' {
            if (-not $Ayar.claude.exe -or -not (Test-Path -LiteralPath $Ayar.claude.exe)) { return 'claude.exe bulunamadı' }
            if ($pay -and $pay.blocked) { return (& $script:ClaudeShareText $pay (Get-Date)) }
            # İsteğe bağlı kullanım dosyası (claude.kullanim_dosyasi) ile kullanıcının kalan hakkını koru
            $kd = Json-Oku $Ayar.claude.kullanim_dosyasi
            if ($kd -and $kd.guncelleme_zamani) {
                $yas = ((Get-Date) - [datetime]$kd.guncelleme_zamani).TotalHours
                if ($yas -lt [double]$Ayar.claude.kullanim_dosyasi_gecerlilik_saat -and [int]$kd.kalan_yuzde -lt [int]$Ayar.claude.min_kalan_yuzde) {
                    return "Claude kullanım hakkı az (kalan %$($kd.kalan_yuzde))"
                }
            }
        }
        'codex'  { if (-not (Codex-Exe)) { return 'codex.exe bulunamadı' } }
        'gemini' {
            if ($Giris.model -like 'agy-*') {
                if ($script:Kat.gizli) { return 'private floor' }
                if ($Giris.model -cnotmatch '^agy-gemini-[a-z0-9.-]{1,48}$') { return 'invalid Antigravity model' }
                if (-not (Get-Command agy.exe -CommandType Application -ErrorAction SilentlyContinue)) { return 'agy.exe bulunamadı' }
                return $null
            }
            if (-not (Gemini-Exe)) { return 'gemini CLI bulunamadı' }
        }
        default  { return "bilinmeyen araç: $arac" }
    }
    return $null
}

function Sonuc([bool]$Basarili, [string]$Metin, [string]$Hata, $Surec, $Kullanim = $null) {
    $sure = 0; if ($Surec) { $sure = $Surec.sure_sn }
    return [pscustomobject]@{ basarili = $Basarili; metin = $Metin; hata = $Hata; sure_sn = $sure; arac = ''; model = ''; kullanim = $Kullanim }
}

# ---------------------------------------------------------------- token / bağlam kullanımı (panelde "Kullanım" panosu)
# Her ajan çağrısı durum\kullanim\kullanim-yyyyMM.jsonl dosyasına bir satır ekler (başarısız ve iptal edilen çağrılar dahil).
#   giris          önbellekten gelmeyen istem tokenleri      onbellek_okuma / onbellek_yazma  istem önbelleği
#   cikis          üretilen tokenler (akıl yürütme dahil)    toplam   hepsinin toplamı
#   baglam_tepe    çağrıdaki en büyük tek istek (istem + önbellek + çıktı); baglam_pencere modelin bağlam penceresi
$script:YolKullanim = Join-Path $YolDurum 'kullanim'
function Sayi($Deger) {
    if ($null -eq $Deger -or $Deger -eq '') { return [long]0 }
    try { return [long]$Deger } catch { return [long]0 }
}
function Bas-Oku([string]$Yol, [int]$Bayt = 4096) {
    if (-not $Yol -or -not (Test-Path -LiteralPath $Yol)) { return '' }
    try {
        $fs = [IO.FileStream]::new($Yol, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try { $b = New-Object byte[] ([Math]::Min([long]$Bayt, $fs.Length)); [void]$fs.Read($b, 0, $b.Length); return $Utf8.GetString($b) } finally { $fs.Dispose() }
    } catch { return '' }
}
function Satir-Ekle([string]$Yol, [string]$Satir) {
    for ($i = 0; $i -lt 6; $i++) {
        try { [IO.File]::AppendAllText($Yol, $Satir + "`n", $Utf8); return $true } catch { Start-Sleep -Milliseconds (80 * ($i + 1)) }
    }
    return $false
}
# Claude stream-json kaydından CLI başlangıç (system/init) satırını çıkarır: bu satır oturumun tüm araç adlarını listeler
# ve saklanan ajan kaydında gereksizdir (Claude-Cikti-Coz system satırlarını zaten okumaz). Satır, yalnızca "{" ile başlayıp
# üst düzeyde type=system ve subtype=init taşıyorsa silinir; diğer system satırları ve ajan metni olduğu gibi kalır.
# Dosya yalnızca bir satır silindiyse yeniden yazılır (.bak bırakılmaz). Temizlenmiş metni döndürür; hiçbir zaman hata fırlatmaz.
function Remove-AgentLogInitLine([string]$Yol) {
    $ham = ''
    try { $ham = Metin-Oku $Yol } catch { return '' }
    try {
        if (-not $ham) { return $ham }
        $parcalar = [regex]::Split($ham, '(?<=\n)')   # satır sonları parçada kalır: init yoksa metin bayt bayt aynı kalır
        $sb = New-Object Text.StringBuilder
        $silinen = 0
        foreach ($p in $parcalar) {
            $satir = $p.TrimEnd("`r", "`n").Trim()
            $init = $false
            if ($satir.StartsWith('{') -and $satir -match '"type"\s*:\s*"system"' -and $satir -match '"subtype"\s*:\s*"init"') {
                try {
                    $j = $satir | ConvertFrom-Json
                    $init = ([string]$j.type -eq 'system' -and [string]$j.subtype -eq 'init')
                } catch {
                    # Ayrıştırılamayan (ör. büyük/küçük harfçe çakışan anahtarlı) başlangıç satırı: araç listesi taşıyorsa ve
                    # başka bir üst tür içermiyorsa yine başlangıç satırı sayılır
                    $init = ($satir -match '"tools"\s*:\s*\[' -and $satir -notmatch '"type"\s*:\s*"(assistant|user|result|rate_limit_event)"')
                }
            }
            if ($init) { $silinen++ } else { [void]$sb.Append($p) }
        }
        if ($silinen -eq 0) { return $ham }
        $yeni = $sb.ToString()
        $tmp = "$Yol.$PID.tmp"
        try {
            [IO.File]::WriteAllText($tmp, $yeni, $Utf8)
            # Yedek dosyası bırakılmaz (yedek yolu boş)
            if (Test-Path -LiteralPath $Yol) { [IO.File]::Replace($tmp, $Yol, [NullString]::Value) } else { [IO.File]::Move($tmp, $Yol) }
        } catch {
            try { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } } catch {}
            # Değiştirme olmadıysa (ör. kayıt tanıtıcısı başka süreçte açık) yerinde yazmayı dene
            try { [IO.File]::WriteAllText($Yol, $yeni, $Utf8) }
            catch { try { Gunluk "Ajan kaydındaki başlangıç satırı temizlenemedi: $(Split-Path -Leaf $Yol)" 'UYARI' } catch {} }
        }
        return $yeni
    } catch { return $ham }
}
# Claude: --output-format stream-json --verbose çıktısı (eski tek JSON biçimini de okur)
function Claude-Cikti-Coz([string]$Ham) {
    $sonuc = $null; $tepe = [long]0
    $gorulen = @{}
    $top = [ordered]@{ giris = [long]0; onbellek_okuma = [long]0; onbellek_yazma = [long]0; cikis = [long]0 }
    $haklar = $null
    foreach ($satir in ($Ham -split "`r?`n")) {
        # Araç sonuçlarını (type=user, büyük dosya içerikleri) hiç çözme. Alan sırası CLI sürümüne göre değişir
        # (2.1.3xx'te sonuç satırı "duration_api_ms" ile başlar), bu yüzden "type" alanı satırın herhangi bir yerinde aranır.
        if (-not $satir.StartsWith('{') -or $satir.StartsWith('{"type":"user"')) { continue }
        if ($satir -notmatch '"type":"(assistant|result|rate_limit_event)"') { continue }
        $j = $null
        try { $j = $satir | ConvertFrom-Json } catch { continue }
        if ($j.type -eq 'result') { $sonuc = $j; continue }
        if ($j.type -eq 'rate_limit_event') { if ($j.rate_limit_info) { $haklar = $j.rate_limit_info }; continue }
        if ($j.type -ne 'assistant') { continue }
        $m = $j.message
        if (-not $m -or -not $m.usage) { continue }
        $u = $m.usage
        $b = (Sayi $u.input_tokens) + (Sayi $u.cache_read_input_tokens) + (Sayi $u.cache_creation_input_tokens) + (Sayi $u.output_tokens)
        if ($b -gt $tepe) { $tepe = $b }
        $kimlik = [string]$m.id
        if ($kimlik -and $gorulen.ContainsKey($kimlik)) { continue }   # aynı yanıtın içerik blokları ayrı satırlarda tekrar eder
        if ($kimlik) { $gorulen[$kimlik] = $true }
        $top.giris += (Sayi $u.input_tokens); $top.onbellek_okuma += (Sayi $u.cache_read_input_tokens)
        $top.onbellek_yazma += (Sayi $u.cache_creation_input_tokens); $top.cikis += (Sayi $u.output_tokens)
    }
    if (-not $sonuc -and $Ham.TrimStart().StartsWith('{')) {
        try { $j = $Ham | ConvertFrom-Json; if ($j.type -eq 'result') { $sonuc = $j } } catch {}
    }
    if ($haklar) { try { Claude-Haklari-Kaydet $haklar } catch {} }
    $kul = $null
    if ($sonuc -and $sonuc.usage) {
        $u = $sonuc.usage
        $pencere = [long]0
        if ($sonuc.modelUsage) { foreach ($p in $sonuc.modelUsage.PSObject.Properties) { $w = Sayi $p.Value.contextWindow; if ($w -gt $pencere) { $pencere = $w } } }
        $istek = $gorulen.Count; if ($istek -eq 0) { $istek = Sayi $sonuc.num_turns }
        # Gerçekte çalışan model ("opus" gibi kısaltmalar CLI sürümüne göre farklı modele gider): en çok harcayan
        $gercek = ''; $enCok = -1.0
        if ($sonuc.modelUsage) { foreach ($p in $sonuc.modelUsage.PSObject.Properties) { $c2 = [double]$p.Value.costUSD; if ($c2 -gt $enCok) { $enCok = $c2; $gercek = $p.Name } } }
        $kul = [ordered]@{
            giris = (Sayi $u.input_tokens); onbellek_okuma = (Sayi $u.cache_read_input_tokens); onbellek_yazma = (Sayi $u.cache_creation_input_tokens)
            cikis = (Sayi $u.output_tokens); baglam_tepe = $tepe; baglam_pencere = $pencere; istek = [long]$istek
            maliyet_usd = [double]$sonuc.total_cost_usd; olcum = $(if ($tepe -gt 0) { 'tam' } else { 'toplam' }); model_gercek = $gercek
        }
    } elseif ($gorulen.Count -gt 0) {
        # Zaman aşımı / iptal: sonuç satırı yok, yarıda kalan yanıtların kullanımı
        $kul = [ordered]@{ giris = $top.giris; onbellek_okuma = $top.onbellek_okuma; onbellek_yazma = $top.onbellek_yazma; cikis = $top.cikis
            baglam_tepe = $tepe; baglam_pencere = [long]0; istek = [long]$gorulen.Count; maliyet_usd = [double]0; olcum = 'yarim' }
    }
    return [pscustomobject]@{ sonuc = $sonuc; kullanim = $kul }
}
# Codex: stderr başlığındaki "session id" ile ~\.codex\sessions altındaki oturum dosyasını bulup token_count olaylarını okur
function Codex-Oturum-Dosyasi([string]$ErrYolu) {
    $m = [regex]::Match((Bas-Oku $ErrYolu 6144), '(?m)^session id:\s*([0-9a-fA-F-]{36})')
    if (-not $m.Success) { return '' }
    $id = $m.Groups[1].Value
    $ev = $env:CODEX_HOME; if (-not $ev) { $ev = Join-Path $env:USERPROFILE '.codex' }
    foreach ($gun in @((Get-Date), (Get-Date).AddDays(-1), (Get-Date).AddDays(-2))) {
        $d = Join-Path (Join-Path $ev 'sessions') ('{0:yyyy}\{0:MM}\{0:dd}' -f $gun)
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $f = Get-ChildItem -LiteralPath $d -Filter "*$id.jsonl" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
    return ''
}
function Codex-Kullanim([string]$ErrYolu, [string]$OturumDosyasi = '', [switch]$Gecmis) {
    $kul = $null
    $dosya = $OturumDosyasi; if (-not $dosya) { $dosya = Codex-Oturum-Dosyasi $ErrYolu }
    if ($dosya) {
        $toplam = $null; $tepe = [long]0; $pencere = [long]0; $istek = 0; $haklar = $null
        foreach ($satir in [IO.File]::ReadAllLines($dosya, $Utf8)) {
            if ($satir -notmatch '"token_count"') { continue }
            $j = $null
            try { $j = $satir | ConvertFrom-Json } catch { continue }
            $p = $j.payload
            if (-not $p -or $p.type -ne 'token_count') { continue }
            if ($p.rate_limits) { $haklar = $p.rate_limits }
            if (-not $p.info) { continue }
            $istek++
            $toplam = $p.info.total_token_usage
            $son = $p.info.last_token_usage
            if ($son) { $t = Sayi $son.total_tokens; if ($t -le 0) { $t = (Sayi $son.input_tokens) + (Sayi $son.output_tokens) }; if ($t -gt $tepe) { $tepe = $t } }
            if ($p.info.model_context_window) { $pencere = Sayi $p.info.model_context_window }
        }
        if ($toplam) {
            $girisTum = Sayi $toplam.input_tokens; $okuma = Sayi $toplam.cached_input_tokens
            $kul = [ordered]@{
                giris = [Math]::Max([long]0, $girisTum - $okuma); onbellek_okuma = $okuma; onbellek_yazma = (Sayi $toplam.cache_write_input_tokens)
                cikis = (Sayi $toplam.output_tokens); baglam_tepe = $tepe; baglam_pencere = $pencere; istek = [long]$istek; maliyet_usd = [double]0; olcum = 'tam'
            }
        }
        if ($haklar -and -not $Gecmis) { try { Codex-Haklari-Kaydet $haklar } catch {} }
    }
    if (-not $kul) {
        # Oturum dosyası yoksa yalnızca codex'in yazdığı toplam
        $m = [regex]::Match((Son-Satirlar (Metin-Oku $ErrYolu) 40), '(?ms)tokens used\s*\r?\n\s*([\d.,]+)')
        if ($m.Success) {
            $t = Sayi ($m.Groups[1].Value -replace '[.,]', '')
            $kul = [ordered]@{ giris = [long]0; onbellek_okuma = [long]0; onbellek_yazma = [long]0; cikis = [long]0; toplam = $t
                baglam_tepe = [long]0; baglam_pencere = [long]0; istek = [long]0; maliyet_usd = [double]0; olcum = 'toplam' }
        }
    }
    return $kul
}
# Codex hesabının 5 saatlik / haftalık kullanım yüzdeleri (oturum dosyasından); panel gösterir
function Codex-Haklari-Kaydet($H) {
    $cevir = { param($x) if (-not $x) { return $null }; $s = $null; if ($x.resets_at) { $s = [DateTimeOffset]::FromUnixTimeSeconds([int64]$x.resets_at).LocalDateTime.ToString('o') }; return [ordered]@{ yuzde = [double]$x.used_percent; pencere_dk = [int]$x.window_minutes; sifirlanma = $s } }
    $yol = Join-Path $YolDurum 'arac-haklari.json'
    $d = Json-Oku $yol
    if (-not $d) { $d = New-Object psobject }
    Ayarla $d 'codex' ([pscustomobject][ordered]@{ guncelleme = (Simdi); plan = [string]$H.plan_type; bes_saat = (& $cevir $H.primary); haftalik = (& $cevir $H.secondary) })
    Json-Yaz $d $yol
}
# Claude hesabının 5 saatlik / haftalık kullanım oranları (CLI 2.1.3xx stream-json "rate_limit_event"); panel KPI olarak gösterir
function Claude-Haklari-Kaydet($H) {
    $cevir = { param($x) if (-not $x) { return $null }; $s = $null; if ($x.resetsAt) { $s = [DateTimeOffset]::FromUnixTimeSeconds([int64]$x.resetsAt).LocalDateTime.ToString('o') }; return [ordered]@{ yuzde = [Math]::Round(100 * [double]$x.utilization, 1); sifirlanma = $s; durum = [string]$x.status } }
    $w = $H.unifiedWindows
    if (-not $w) { return }
    $yol = Join-Path $YolDurum 'arac-haklari.json'
    $d = Json-Oku $yol
    if (-not $d) { $d = New-Object psobject }
    Ayarla $d 'claude' ([pscustomobject][ordered]@{ guncelleme = (Simdi); bes_saat = (& $cevir $w.five_hour); haftalik = (& $cevir $w.seven_day); asim = [string]$H.overageStatus })
    Json-Yaz $d $yol
}
function Kullanim-Kaydet([string]$Rol, [string]$Etiket, $Giris, $R, [int]$IstemKarakter, [string]$Yerine = '') {
    try {
        if (-not (Test-Path -LiteralPath $YolKullanim)) { New-Item -ItemType Directory -Force $YolKullanim | Out-Null }
        $k = $R.kullanim
        $kayit = [ordered]@{
            zaman = (Simdi); gorev = [string]$script:AktifGorev; rol = $Rol; etiket = $Etiket
            arac = [string]$Giris.arac; model = [string]$Giris.model; basarili = [bool]$R.basarili; sure_sn = [int]$R.sure_sn; istem_karakter = $IstemKarakter
        }
        foreach ($a in @('giris', 'onbellek_okuma', 'onbellek_yazma', 'cikis', 'baglam_tepe', 'baglam_pencere', 'istek')) {
            $v = [long]0; if ($k -and $k.Contains($a)) { $v = Sayi $k[$a] }
            $kayit[$a] = $v
        }
        if ($k -and $k.Contains('model_gercek') -and $k['model_gercek']) { $kayit.model_gercek = [string]$k['model_gercek'] }
        $kayit.toplam = $kayit.giris + $kayit.onbellek_okuma + $kayit.onbellek_yazma + $kayit.cikis
        if ($k -and $k.Contains('toplam') -and (Sayi $k['toplam']) -gt $kayit.toplam) { $kayit.toplam = Sayi $k['toplam'] }
        if ($k -and $k.Contains('maliyet_usd') -and [double]$k['maliyet_usd'] -gt 0) { $kayit.maliyet_usd = [Math]::Round([double]$k['maliyet_usd'], 4) }
        $kayit.olcum = 'yok'; if ($k -and $k.Contains('olcum')) { $kayit.olcum = [string]$k['olcum'] }
        if (-not $R.basarili -and $R.hata) { $kayit.hata = Kisalt ([string]$R.hata) 160 }
        if ($Yerine -and $Yerine -ne $Rol) { $kayit.yerine = $Yerine }   # kullanıcının "Devral" komutuyla bu rolün işini yaptı
        $yol = Join-Path $YolKullanim ('kullanim-{0}.jsonl' -f (Get-Date).ToString('yyyyMM'))
        [void](Satir-Ekle $yol ($kayit | ConvertTo-Json -Compress))
    } catch { Gunluk "Kullanım kaydı yazılamadı: $($_.Exception.Message)" 'UYARI' }
}

# ---------------------------------------------------------------- Claude
# Until when Codex cannot take over (its limit or sign-in lock, or the office's own daily count); $null when it is open
$script:CodexClosedUntil = {
    $son = $null
    foreach ($p in (Kilit-Oku).PSObject.Properties) {
        if ($p.Name -notmatch '^codex(:|$)' -or -not $p.Value -or [string]$p.Value.neden -notmatch $script:WaitingLockPattern) { continue }
        $b = [datetime]$p.Value.bitis; if ($b -gt (Get-Date) -and (-not $son -or $b -gt $son)) { $son = $b }
    }
    $sinir = 0; if ($Ayar.gunluk_sinir) { $sinir = [int]$Ayar.gunluk_sinir.codex }
    if ($sinir -gt 0 -and [int](Sayac-Oku).codex -ge $sinir) { $gece = (Get-Date).Date.AddDays(1).AddMinutes(1); if (-not $son -or $gece -gt $son) { $son = $gece } }
    return $son
}
# Opening time in Claude's limit message: "resets 2:50am (Europe/Istanbul)", "resets 6am", "resets Dec 22, 6am" (local time; 2 minutes are
# added). $null when there is no time, it is in the past or more than 8 days away; the caller then waits 60 minutes.
$script:ClaudeLimitEnd = {
    param([string]$Text, [datetime]$Now = (Get-Date))
    $m = [regex]::Match($Text, '(?i)\bresets\s+(?:at\s+)?(?:(?<mon>[a-z]{3})[a-z]*\.?\s+(?<day>\d{1,2})(?:,\s*(?<yr>\d{4}))?,?\s+(?:at\s+)?)?(?<h>\d{1,2})(?::(?<min>\d{2}))?\s*(?<ap>[ap])\.?m\b')
    if (-not $m.Success) { return $null }
    $h = [int]$m.Groups['h'].Value; $min = 0; if ($m.Groups['min'].Success) { $min = [int]$m.Groups['min'].Value }
    if ($h -lt 1 -or $h -gt 12 -or $min -gt 59) { return $null }
    $h = $h % 12; if ($m.Groups['ap'].Value -match '(?i)p') { $h += 12 }
    if ($m.Groups['mon'].Success) {
        $mon = [array]::IndexOf(@('jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'), $m.Groups['mon'].Value.ToLowerInvariant()) + 1
        if ($mon -lt 1) { return $null }
        $yr = $Now.Year; if ($m.Groups['yr'].Success) { $yr = [int]$m.Groups['yr'].Value }
        try { $end = [datetime]::new($yr, $mon, [int]$m.Groups['day'].Value, $h, $min, 0) } catch { return $null }
        if ($end -lt $Now.AddDays(-30)) { $end = $end.AddYears(1) }
    } else { $end = $Now.Date.AddHours($h).AddMinutes($min); if ($end -lt $Now.AddMinutes(-30)) { $end = $end.AddDays(1) } }
    # Refused in the minutes around the reset itself: it opens at any moment, not a day later
    if ($end -le $Now -and $end -ge $Now.AddMinutes(-30)) { return $Now.AddMinutes(5) }
    if ($end -le $Now -or ($end - $Now).TotalDays -gt 8) { return $null }
    return $end.AddMinutes(2)
}
# Opening time in Gemini's quota message: "Resets in 80h21m23s", "Resets in 7m5s". $null when it is missing or more than 8 days away.
$script:GeminiLimitEnd = {
    param([string]$Text, [datetime]$Now = (Get-Date))
    $m = [regex]::Match($Text, '(?i)\bresets in\s+(?=\d)(?:(?<d>\d+)d)?\s*(?:(?<h>\d+)h)?\s*(?:(?<m>\d+)m)?\s*(?:(?<s>\d+)s)?')
    if (-not $m.Success) { return $null }
    $sec = 0; foreach ($u in @(@('d', 86400), @('h', 3600), @('m', 60), @('s', 1))) { if ($m.Groups[$u[0]].Success) { $sec += [double]$m.Groups[$u[0]].Value * $u[1] } }
    if ($sec -le 0 -or $sec -gt 8 * 86400) { return $null }
    return $Now.AddSeconds($sec + 120)
}
function Claude-Hata-Isle([string]$Hata, [string]$Model = '') {
    if ($Hata -match '(?i)does not support this model|claude_code_version_too_old|model.{0,40}(not found|not available|does not exist|invalid)|not_found_error') {
        # CLI bu modeli çalıştıramıyor: yalnızca bu modeli kilitle, zincirdeki sonraki model denensin
        Kilit-Koy ("claude:{0}" -f $Model) (Get-Date).AddHours(6) 'model bu Claude CLI sürümünde kullanılamıyor'
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.claudeModelUnavailable.title' 'Claude modeli kullanılamıyor: {MODEL}' @{ MODEL = $Model }) -Metin (& $script:OfficeTextOrLegacy 'notify.claudeModelUnavailable.body' "Claude CLI bu modeli çalıştıramıyor; 6 saat atlanacak. CLI'yi güncellemek gerekebilir (claude update). Ayrıntı: {DETAIL}" @{ DETAIL = (Kisalt $Hata 120) }) -Anahtar "claude-model-$Model" -AralikDk 720
    } elseif ($Hata -match '(?i)\b401\b|authenticat|oauth|not logged in|invalid api key') {
        # Tried again every 30 minutes; the owner is reminded every 2 hours, and the message says whether anything runs meanwhile
        Kilit-Koy 'claude' (Get-Date).AddMinutes(30) 'Claude CLI girişi geçersiz'
        $kapali = & $script:CodexClosedUntil
        $govde = & $script:OfficeTextOrLegacy 'notify.claudeLogin.body' 'Arka plandaki Claude CLI oturumu geçersiz. Bir terminalde "claude auth login" çalıştır. O zamana kadar Claude''un işlerini Codex yapıyor.'
        if ($kapali) { $govde = & $script:OfficeTextOrLegacy 'notify.claudeLogin.stopped' 'Arka plandaki Claude CLI oturumu geçersiz ve Codex {TIME}''e kadar kapalı: ofis şu an çalışamıyor. Bir terminalde "claude auth login" çalıştır; iş en geç 30 dakika sonra kendiliğinden sürer.' @{ TIME = $kapali.ToString('dd.MM HH:mm') } }
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.claudeLogin.title' 'Claude girişi gerekli') -Metin $govde -Anahtar 'claude-giris' -Onem 'yuksek' -AralikDk 120
    } elseif ($Hata -match '(?i)usage limit|limit reached|(hit|reached) your .{0,30}limit|rate.?limit|\b429\b|quota|overloaded|\b529\b') {
        $bitis = (Get-Date).AddMinutes(60)
        $m = [regex]::Match($Hata, '\|(\d{10})')
        if ($m.Success) { $bitis = [DateTimeOffset]::FromUnixTimeSeconds([int64]$m.Groups[1].Value).LocalDateTime.AddMinutes(2) }
        else { $ac = & $script:ClaudeLimitEnd $Hata; if ($ac) { $bitis = $ac } }
        # "your weekly limit" closes the whole account; "your Opus limit" closes one model family, so the next model of the chain is tried
        if ($Model -and $Hata -match '(?i)your .{0,15}\b(opus|sonnet|haiku|fable)\b.{0,15}limit') { Kilit-Koy "claude:$Model" $bitis 'Claude kullanım sınırı'; return }
        Kilit-Koy 'claude' $bitis 'Claude kullanım sınırı'
        if (& $script:CodexClosedUntil) { return }   # nobody takes over; the waiting job tells the owner (Adim-Basarisiz)
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.claudeLimit.title' 'Claude limiti doldu') -Metin (& $script:OfficeTextOrLegacy 'notify.claudeLimit.body' "Claude {TIME}'e kadar dinleniyor; işi Codex devraldı." @{ TIME = $bitis.ToString($(if ($bitis.Date -eq (Get-Date).Date) { 'HH:mm' } else { 'dd.MM HH:mm' })) }) -Anahtar 'claude-limit' -AralikDk 180
    }
}
# Outsource Consultant (danisman.ps1) izinleri: ayarlar.json > danisman. İzin listesi dışındaki araçlar --permission-mode dontAsk ile
# sormadan reddedilir (arka planda onay bekleyip kilitlenmez); yasak kurallar izinlerden önce gelir.
$script:DanismanIzinliVarsayilan = @('Read', 'Glob', 'Grep', 'Edit', 'Write', 'NotebookEdit', 'Bash', 'PowerShell', 'WebFetch', 'WebSearch', 'Agent', 'Task', 'TodoWrite')
$script:DanismanYasakVarsayilan = @('Bash(git push *)', 'Bash(git remote *)', 'Bash(git config --global *)', 'Bash(vmrun *)', 'Bash(shutdown *)',
    'Bash(netsh *)', 'Bash(reg add *)', 'Bash(reg delete *)', 'Bash(bcdedit *)', 'Bash(format *)', 'Bash(rm -rf /)', 'Bash(rm -rf /*)', 'Bash(rm -rf ~*)',
    'PowerShell(git push *)', 'PowerShell(vmrun *)', 'PowerShell(Set-MpPreference *)', 'PowerShell(Add-MpPreference *)', 'PowerShell(Set-NetFirewallProfile *)',
    'PowerShell(Set-NetFirewallRule *)', 'PowerShell(New-NetFirewallRule *)', 'PowerShell(Set-ExecutionPolicy *)', 'PowerShell(Stop-Computer *)', 'PowerShell(Restart-Computer *)')
function Danisman-Izinleri {
    $d = $Ayar.danisman
    $izin = $DanismanIzinliVarsayilan; $yasak = $DanismanYasakVarsayilan; $zaman = 120; $ag = $true; $push = $true
    if ($d) {
        if ($d.izinli_araclar) { $izin = @($d.izinli_araclar) }
        if ($d.PSObject.Properties['yasak_araclar'] -and $null -ne $d.yasak_araclar) { $yasak = @($d.yasak_araclar) }
        if ([int]$d.zaman_asimi_dk -gt 0) { $zaman = [int]$d.zaman_asimi_dk }
        if ($d.PSObject.Properties['ag_erisimi'] -and $null -ne $d.ag_erisimi) { $ag = [bool]$d.ag_erisimi }
        if ($d.PSObject.Properties['push_engeli'] -and $null -ne $d.push_engeli) { $push = [bool]$d.push_engeli }
    }
    # cmd.exe komut satırına girer: tırnak, yüzde, satır sonu içeren kural atlanır
    $temiz = { param($l) , @($l | ForEach-Object { [string]$_ } | Where-Object { $_ -and $_ -notmatch '["%\r\n]' }) }
    return [pscustomobject]@{ izinli = (& $temiz $izin); yasak = (& $temiz $yasak); zaman_asimi_dk = $zaman; ag = $ag; push_engeli = $push }
}
# Danışman çalışırken git push adresleri geçersiz bir yardımcıya yönlenir: push başarısız olur, fetch / commit / status etkilenmez.
# Değişken süreç ortamıyla ajana ve onun komutlarına geçer (Claude Code, Codex, Gemini); çağrıdan sonra eski değer geri konur.
$script:PushEngeliDegeri = "'url.ai-ekip-push-engeli://.pushinsteadof=https://' 'url.ai-ekip-push-engeli://.pushinsteadof=http://' 'url.ai-ekip-push-engeli://.pushinsteadof=git@' 'url.ai-ekip-push-engeli://.pushinsteadof=ssh://'"
function Push-Engeli-Ac([string]$Profil) {
    if ($Profil -ne 'danisman' -or -not (Danisman-Izinleri).push_engeli) { return $null }
    $o = [pscustomobject]@{ deger = [string]$env:GIT_CONFIG_PARAMETERS }
    $env:GIT_CONFIG_PARAMETERS = ($o.deger + ' ' + $PushEngeliDegeri).Trim()
    return $o
}
function Push-Engeli-Kapat($O) {
    if ($null -eq $O) { return }
    if ($O.deger) { $env:GIT_CONFIG_PARAMETERS = $O.deger } else { Remove-Item -LiteralPath Env:GIT_CONFIG_PARAMETERS -ErrorAction SilentlyContinue }
}
function Claude-Calistir($G, [string]$IstemYolu, [string]$Out, [string]$Err, [string]$Klasor, [bool]$Yazabilir, [bool]$TamYetki = $false, [string]$Profil = '', [string[]]$EkKlasorler = @(), [hashtable]$Lean = $null) {
    $araclar = 'Read,Glob,Grep'; $mod = 'dontAsk'
    if ($Yazabilir) { $araclar = 'Read,Glob,Grep,Edit,Write'; $mod = 'acceptEdits' }
    $zaman = [int]$Ayar.zaman_asimi_dk.claude
    # stream-json: her yanıtın token kullanımı ayrı satırda gelir (istek başına bağlam doluluğu için); son satır sonuçtur
    $komut = (Q $Ayar.claude.exe) + " -p --output-format stream-json --verbose --no-session-persistence --model $($G.model)"
    if ($Lean) {
        # Lean call (lean-flow.ps1): one question, one answer. No project files, settings, skills or MCP servers in the context
        $tools = ''
        if ($Lean.web) { $tools = 'WebSearch,WebFetch' } elseif (@($Lean.images).Count) { $tools = 'Read' }
        $komut += ' --system-prompt ' + (Q $Lean.system) + ' --tools ' + (Q $tools) + ' --strict-mcp-config --setting-sources "" --disable-slash-commands'
        if ($tools) { $komut += ' --allowedTools ' + (Q $tools) + ' --permission-mode dontAsk' }
        if (@($Lean.images).Count) { Metin-Yaz $IstemYolu ((Metin-Oku $IstemYolu) + "`nPICTURES (open each with Read; they belong to DATA)`n" + (@($Lean.images) -join "`n") + "`n") }
    } elseif ($Profil -eq 'danisman') {
        # Outsource Consultant: terminal yetkili Claude Code; çalışma dizini masası (CLAUDE.md), işin klasörü --add-dir ile
        $iz = Danisman-Izinleri
        $komut += ' --permission-mode dontAsk --allowedTools ' + (Q ($iz.izinli -join ','))
        if ($iz.yasak.Count) { $komut += ' --disallowedTools ' + (Q ($iz.yasak -join ',')) }
        foreach ($k in @($EkKlasorler | Where-Object { $_ })) { $komut += ' --add-dir ' + (Q $k) }
        $zaman = $iz.zaman_asimi_dk
    } elseif ($TamYetki) {
        # Altyapı rolleri (altyapi.ps1): kullanıcı tam yetki verdi; tüm araçlar, izin sorulmaz
        $komut += ' --permission-mode bypassPermissions'
        if ($Ayar.zaman_asimi_dk.altyapi) { $zaman = [int]$Ayar.zaman_asimi_dk.altyapi }
    } else {
        $komut += " --tools $araclar --allowedTools $araclar --permission-mode $mod"
        # Ortak klasörler (Ajan-Cagir yalnızca yazma adımlarında verir): çalışma klasörüne ek yazılabilir dizin
        foreach ($k in @($EkKlasorler | Where-Object { $_ })) { $komut += ' --add-dir ' + (Q $k) }
    }
    if ($G.efor) { $komut += " --effort $($G.efor)" }
    # The owner's personal connectors (mail, drive, calendar ...) and start-up hooks are for the owner's own sessions. In an office call
    # they cost about 225,000 tokens of context and 6 s per call, and an unattended agent could reach the owner's accounts. Project
    # rules (CLAUDE.md) and skills still load. ayarlar.json > claude.load_owner_tools = true brings the old behaviour back.
    if (-not $Lean -and $Ayar.claude.load_owner_tools -ne $true) { $komut += ' --strict-mcp-config --settings "{\"disableAllHooks\":true}"' }
    $pe = Push-Engeli-Ac $Profil
    try { $s = Surec-Calistir -Komut $komut -Girdi $IstemYolu -Cikti $Out -Hata $Err -Klasor $Klasor -ZamanAsimiDk $zaman -Etiket 'claude' }
    finally { Push-Engeli-Kapat $pe }
    # Saklanan kayıtlarda CLI başlangıç (araç listesi) satırı tutulmaz; iptal / zaman aşımı / hata dahil her yolda çalışır
    $ham = $null
    try { $ham = Remove-AgentLogInitLine $Out } catch { $ham = $null }
    if ($null -eq $ham) { $ham = Metin-Oku $Out }
    try { $null = Remove-AgentLogInitLine $Err } catch {}
    $c = $null
    try { $c = Claude-Cikti-Coz $ham } catch { $c = [pscustomobject]@{ sonuc = $null; kullanim = $null } }
    if ($s.iptal) { return (Sonuc $false '' 'görev iptal edildi; ajan durduruldu' $s $c.kullanim) }
    if ($s.zaman_asimi) { return (Sonuc $false '' "zaman aşımı ($zaman dk)" $s $c.kullanim) }
    $j = $c.sonuc
    if (-not $j) {
        $h = "çıktı çözülemedi (kod $($s.kod)): " + (Kisalt ((Son-Satirlar (Metin-Oku $Err) 6) + ' ' + (Son-Satirlar $ham 3)) 300)
        # Without a result line the end of the output can be the agent's own text: only plain lines (stderr, the program itself) may set a lock
        $kendi = @(((Metin-Oku $Err) + "`n" + $ham) -split "`r?`n" | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('{') } | Select-Object -Last 6) -join ' '
        Claude-Hata-Isle (Kisalt $kendi 300) ([string]$G.model)
        return (Sonuc $false '' $h $s $c.kullanim)
    }
    if ($j.is_error -or $j.subtype -ne 'success') {
        $h = Kisalt ("{0} {1}" -f $j.subtype, $j.result) 300
        Claude-Hata-Isle $h ([string]$G.model)
        return (Sonuc $false '' $h $s $c.kullanim)
    }
    return (Sonuc $true ([string]$j.result) '' $s $c.kullanim)
}

# ---------------------------------------------------------------- Codex (ChatGPT)
# Codex kullanım sınırı hatasındaki açılış saati: "try again at Nov 21st, 2026 2:36 AM" (Codex yerel saatle yazar; aynı günse yalnız
# "2:36 AM") ya da "try again in 2 hours 5 minutes". 2 dk pay eklenir. Bulunamazsa, geçmişteyse ya da 8 günden uzaksa $null döner
# (çağıran varsayılan 60 dk kilitler).
function Codex-Limit-Bitis([string]$Metin, [datetime]$Simdi = (Get-Date)) {
    if (-not $Metin) { return $null }
    $bitis = $null
    $m = [regex]::Match($Metin, '(?i)try again at\s+(?:(?<ay>[a-z]{3,9})\.?\s+(?<gun>\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(?<yil>\d{4}))?,?\s+)?(?<sa>\d{1,2}):(?<dk>\d{2})(?:\s*(?<ap>[ap])\.?m\b\.?)?')
    if ($m.Success) {
        $sa = [int]$m.Groups['sa'].Value; $dk = [int]$m.Groups['dk'].Value
        $ap = $m.Groups['ap'].Value.ToLowerInvariant()
        if ($ap -eq 'p' -and $sa -lt 12) { $sa += 12 } elseif ($ap -eq 'a' -and $sa -eq 12) { $sa = 0 }
        if ($sa -le 23 -and $dk -le 59) {
            if ($m.Groups['ay'].Success) {
                $ay = [array]::IndexOf(@('jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'), $m.Groups['ay'].Value.Substring(0, 3).ToLowerInvariant()) + 1
                $yil = $Simdi.Year; if ($m.Groups['yil'].Success) { $yil = [int]$m.Groups['yil'].Value }
                if ($ay -gt 0) {
                    try { $bitis = [datetime]::new($yil, $ay, [int]$m.Groups['gun'].Value, $sa, $dk, 0) } catch { $bitis = $null }
                    if ($bitis -and -not $m.Groups['yil'].Success -and $bitis -le $Simdi) { $bitis = $bitis.AddYears(1) }
                }
            } else {
                $bitis = $Simdi.Date.AddHours($sa).AddMinutes($dk)
                if ($bitis -le $Simdi) { $bitis = $bitis.AddDays(1) }
            }
        }
    } else {
        $m = [regex]::Match($Metin, '(?i)try again in\s+~?(?<sure>[^.\r\n]{1,60})')
        if ($m.Success) {
            $ek = [TimeSpan]::Zero
            foreach ($p in [regex]::Matches($m.Groups['sure'].Value, '(?i)(\d+)\s*(d(?:ays?)?|h(?:ours?|rs?)?|m(?:in(?:ute)?s?)?|s(?:ec(?:ond)?s?)?)\b')) {
                $n = [int]$p.Groups[1].Value
                switch ($p.Groups[2].Value.Substring(0, 1).ToLowerInvariant()) { 'd' { $ek += [TimeSpan]::FromDays($n) } 'h' { $ek += [TimeSpan]::FromHours($n) } 'm' { $ek += [TimeSpan]::FromMinutes($n) } 's' { $ek += [TimeSpan]::FromSeconds($n) } }
            }
            if ($ek -gt [TimeSpan]::Zero) { $bitis = $Simdi.Add($ek) }
        }
    }
    if (-not $bitis -or $bitis -le $Simdi -or $bitis -gt $Simdi.AddDays(8)) { return $null }
    return $bitis.AddMinutes(2)
}
function Codex-Calistir($G, [string]$IstemYolu, [string]$Out, [string]$Err, [string]$SonMesaj, [string]$Klasor, [bool]$Yazabilir, [bool]$TamYetki = $false, [string]$Profil = '', [string[]]$EkKlasorler = @(), [hashtable]$Lean = $null) {
    $exe = Codex-Exe
    $kum = 'read-only'; if ($Yazabilir) { $kum = 'workspace-write' }
    $zaman = [int]$Ayar.zaman_asimi_dk.codex
    if ($TamYetki) {
        # Altyapı rolleri (altyapi.ps1): sandbox yok, ağ açık
        $kum = 'danger-full-access'
        if ($Ayar.zaman_asimi_dk.altyapi) { $zaman = [int]$Ayar.zaman_asimi_dk.altyapi }
    }
    $ek = ''
    if ($Profil -eq 'danisman') {
        # Outsource Consultant (danisman.ps1): korumalı alanda (workspace-write) komut çalıştırır; yazma yalnızca masada (-C) ve işin
        # klasöründe (--add-dir); ağ ayarla (danisman.ag_erisimi). exec kipi onay sormaz, arka planda kilitlenmez. Kurallar masadaki AGENTS.md
        $iz = Danisman-Izinleri
        $kum = 'workspace-write'; $zaman = $iz.zaman_asimi_dk
        foreach ($k in @($EkKlasorler | Where-Object { $_ })) { $ek += ' --add-dir ' + (Q $k) }
        if ($iz.ag) { $ek += ' -c sandbox_workspace_write.network_access=true' }
    } elseif ($Yazabilir -and -not $TamYetki) {
        # Ortak klasörler (Ajan-Cagir yazma adımlarında verir): workspace-write için ek yazılabilir dizin
        foreach ($k in @($EkKlasorler | Where-Object { $_ })) { $ek += ' --add-dir ' + (Q $k) }
    }
    $efor = 'high'; if ($G.efor) { $efor = $G.efor }
    if (Test-Path -LiteralPath $SonMesaj) { Remove-Item -LiteralPath $SonMesaj -Force }
    $komut = (Q $exe) + " exec --skip-git-repo-check -s $kum -C $(Q $Klasor)$ek -o $(Q $SonMesaj) -m $($G.model) -c model_reasoning_effort=$efor -"
    if ($Lean) {
        # Lean call (lean-flow.ps1): one question, one answer. No user configuration, plugins, shell or sub-agents in the context
        if (-not $G.efor) { $efor = 'low' }
        $web = 'disabled'; if ($Lean.web) { $web = 'live' }
        $kapali = (@('apps', 'plugins', 'image_generation', 'browser_use', 'computer_use', 'multi_agent', 'shell_tool', 'view_image') | ForEach-Object { " --disable $_" }) -join ''
        $resim = (@($Lean.images) | Where-Object { $_ } | ForEach-Object { ' -i ' + (Q $_) }) -join ''
        $komut = (Q $exe) + " exec --skip-git-repo-check -s read-only -C $(Q $Klasor) --ignore-user-config --ignore-rules --no-subagents$kapali --web-search $web --verbosity low$resim --output-schema $(Q $Lean.schema) -o $(Q $SonMesaj) -m $($G.model) --effort $efor -"
    }
    # A floor can use its own ChatGPT sign-in (ayarlar.json > codex.home, a CODEX_HOME folder with auth.json); otherwise the computer's
    $eskiHome = $env:CODEX_HOME
    $katHome = [string]$Ayar.codex.home
    if ($katHome -and (Test-Path -LiteralPath (Join-Path $katHome 'auth.json') -PathType Leaf)) { $env:CODEX_HOME = $katHome }
    $kul = $null
    $pe = Push-Engeli-Ac $Profil
    try {
        $s = Surec-Calistir -Komut $komut -Girdi $IstemYolu -Cikti $Out -Hata $Err -Klasor $Klasor -ZamanAsimiDk $zaman -Etiket 'codex'
        try { $kul = Codex-Kullanim $Err } catch {}
    } finally { Push-Engeli-Kapat $pe; $env:CODEX_HOME = $eskiHome }
    if ($s.iptal) { return (Sonuc $false '' 'görev iptal edildi; ajan durduruldu' $s $kul) }
    if ($s.zaman_asimi) { return (Sonuc $false '' "zaman aşımı ($zaman dk)" $s $kul) }
    $metin = Metin-Oku $SonMesaj
    if ($s.kod -ne 0 -or -not $metin.Trim()) {
        # stderr tüm oturumu (istem dahil) içerir; sınıflandırma için yalnızca kuyruğa bak
        $kuyruk = Son-Satirlar ((Metin-Oku $Err) + "`n" + (Metin-Oku $Out)) 25
        if ($kuyruk -match '(?i)usage limit|rate.?limit|\b429\b|quota|exceeded your') {
            # Hata "try again at …" saatini veriyorsa kilit o saate kadar sürer (sabit 60 dk erken açılıp deneme hakkı yakıyordu)
            $bitis = Codex-Limit-Bitis $kuyruk
            if (-not $bitis) { $bitis = (Get-Date).AddMinutes(60) }
            Kilit-Koy ("codex:{0}" -f $G.model) $bitis 'Codex kullanım sınırı'
        } elseif ($kuyruk -match '(?i)model.{0,40}(not found|does not exist|not supported|unsupported|invalid)') {
            Kilit-Koy ("codex:{0}" -f $G.model) (Get-Date).AddHours(6) 'model kullanılamıyor'
        } elseif ($kuyruk -match '(?i)\b401\b|unauthorized|not logged in|please log ?in') {
            Kilit-Koy 'codex' (Get-Date).AddHours(2) 'Codex girişi geçersiz'
            Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.codexLogin.title' 'Codex girişi gerekli') -Metin (& $script:OfficeTextOrLegacy 'notify.codexLogin.body' 'Codex/ChatGPT oturumu geçersiz görünüyor. Codex uygulamasını açıp giriş yap.') -Anahtar 'codex-giris' -Onem 'yuksek' -AralikDk 720
        }
        return (Sonuc $false '' ("kod {0}: {1}" -f $s.kod, (Kisalt (Son-Satirlar $kuyruk 4) 300)) $s $kul)
    }
    return (Sonuc $true $metin '' $s $kul)
}

# ---------------------------------------------------------------- Gemini (isteğe bağlı; GEMINI_API_KEY gerektirir)
function Gemini-Calistir($G, [string]$IstemYolu, [string]$Out, [string]$Err, [string]$Klasor, [bool]$Yazabilir, [bool]$TamYetki = $false, [string]$Profil = '', [string[]]$EkKlasorler = @()) {
    if ($G.model -like 'agy-*') {
        if ($script:Kat.gizli -or $TamYetki -or $Profil -or
            $G.model -cnotmatch '^agy-(gemini-[a-z0-9.-]{1,48})$') {
            return (Sonuc $false '' 'Antigravity policy rejected' $null)
        }
        $agyModel = $Matches[1]
        $agyPath = (Get-Command agy.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
        if (-not $agyPath) { return (Sonuc $false '' 'agy.exe bulunamadı' $null) }
        $minutes = [Math]::Max(1,[int]$Ayar.zaman_asimi_dk.gemini)
        $command = (Q $agyPath) + " --sandbox --disable-slash-commands --model $agyModel --print-timeout ${minutes}m --input-format stream-json --output-format stream-json"
        $payload = @{event='user';message=@{content=(Metin-Oku $IstemYolu)}} | ConvertTo-Json -Depth 4 -Compress
        $request = $IstemYolu + '.' + [guid]::NewGuid().ToString('N') + '.ndjson'
        try {
            [IO.File]::WriteAllText($request,($payload + [Environment]::NewLine),$script:Utf8)
            $s = Surec-Calistir -Komut $command -Girdi $request -Cikti $Out -Hata $Err -Klasor $Klasor -ZamanAsimiDk $minutes -Etiket 'gemini'
        } finally { if ([IO.File]::Exists($request)) { [IO.File]::Delete($request) } }
        if ($s.iptal) { return (Sonuc $false '' 'görev iptal edildi; ajan durduruldu' $s) }
        if ($s.zaman_asimi) { return (Sonuc $false '' 'zaman aşımı' $s) }
        $answer = $null
        try {
            foreach ($line in [IO.File]::ReadLines($Out,$script:Utf8)) {
                if (-not $line.Trim()) { continue }
                $eventData = $line | ConvertFrom-Json -ErrorAction Stop
                if ($eventData.event -eq 'result') { $answer = $eventData.result }
            }
        } catch { $answer = $null }
        if ($s.kod -ne 0 -or $answer.status -ne 'SUCCESS' -or [string]::IsNullOrWhiteSpace($answer.response)) {
            $detail = [string]$answer.error + ' ' + (Metin-Oku $Err)
            $why = 'Antigravity response failed'
            if ($detail -match '\b429\b|quota|rate.?limit|resource.exhausted') {
                $why = 'Gemini kota sınırı'
                $bitis = & $script:GeminiLimitEnd $detail; if (-not $bitis) { $bitis = (Get-Date).AddMinutes(60) }
                Kilit-Koy ('gemini:' + $G.model) $bitis $why
            } elseif ($detail -match '\b401\b|unauthenticated|login required|authentication required') {
                $why = 'Antigravity login required'
                Kilit-Koy ('gemini:' + $G.model) (Get-Date).AddMinutes(60) $why   # one failing call takes about a minute
            }
            return (Sonuc $false '' $why $s)
        }
        $u = $answer.usage
        return (Sonuc $true ([string]$answer.response) '' $s @{giris=$u.input_tokens;cikis=$u.output_tokens;toplam=$u.total_tokens;olcum='agy'})
    }
    $mod = 'plan'; if ($Yazabilir) { $mod = 'auto_edit' }
    if ($TamYetki) { $mod = 'yolo' }
    $zaman = [int]$Ayar.zaman_asimi_dk.gemini
    $ek = ''
    if ($Profil -eq 'danisman') {
        # Outsource Consultant: başsız kipte onay sorulamaz; araçlar onaysız (yolo), işin klasörü çalışma alanına eklenir. Araç bazında
        # yasak listesi yok: kurallar masadaki GEMINI.md'de, git push ortam düzeyinde engelli
        $mod = 'yolo'; $zaman = (Danisman-Izinleri).zaman_asimi_dk
        $dirs = @($EkKlasorler | Where-Object { $_ })
        if ($dirs.Count) { $ek = ' --include-directories ' + (Q ($dirs -join ',')) }
    } elseif ($Yazabilir -and -not $TamYetki) {
        # Ortak klasörler (Ajan-Cagir yazma adımlarında verir)
        $dirs = @($EkKlasorler | Where-Object { $_ })
        if ($dirs.Count) { $ek = ' --include-directories ' + (Q ($dirs -join ',')) }
    }
    $komut = (Q (Gemini-Exe)) + " -p `"`" --approval-mode $mod --skip-trust$ek -o json"
    if ($G.model) { $komut += " -m $($G.model)" }
    $pe = Push-Engeli-Ac $Profil
    try { $s = Surec-Calistir -Komut $komut -Girdi $IstemYolu -Cikti $Out -Hata $Err -Klasor $Klasor -ZamanAsimiDk $zaman -Etiket 'gemini' }
    finally { Push-Engeli-Kapat $pe }
    if ($s.iptal) { return (Sonuc $false '' 'görev iptal edildi; ajan durduruldu' $s) }
    if ($s.zaman_asimi) { return (Sonuc $false '' 'zaman aşımı' $s) }
    $j = $null
    try { $j = (Metin-Oku $Out) | ConvertFrom-Json } catch {}
    if ($s.kod -ne 0 -or -not $j -or -not $j.response) {
        $kuyruk = Son-Satirlar (Metin-Oku $Err) 6
        if ($kuyruk -match '(?i)IneligibleTier|authenticat|\b401\b|api key') { Kilit-Koy 'gemini' (Get-Date).AddHours(12) 'Gemini girişi/katmanı uygun değil' }
        elseif ($kuyruk -match '(?i)\b429\b|quota|rate.?limit') { Kilit-Koy ("gemini:{0}" -f $G.model) (Get-Date).AddMinutes(60) 'Gemini kota sınırı' }
        return (Sonuc $false '' ("kod {0}: {1}" -f $s.kod, (Kisalt $kuyruk 300)) $s)
    }
    return (Sonuc $true ([string]$j.response) '' $s)
}

# ---------------------------------------------------------------- Fibonacci puanlama (story point)
# Engineering Manager işi yönlendirirken ya da planlarken, işi yapacak çalışan ilk kez üstlenirken maliyeti Fibonacci ölçeğiyle
# puanlar (ayarlar.json > puanlama.etkin). Ajan-Cagir istemi ekler ve çıktıyı okur; puan görev kaydedilirken yazılır.
$script:FibonacciPuanlari = @(1, 2, 3, 5, 8, 13, 21)
$script:BekleyenPuan = $null
function Puan-Yuvarla([int]$N) {
    if ($N -le 0) { return 0 }
    $en = 1
    foreach ($f in $FibonacciPuanlari) { if ([Math]::Abs($f - $N) -le [Math]::Abs($en - $N)) { $en = $f } }   # eşitlikte büyüğe
    return $en
}
function Puan-Coz([string]$Metin) {
    # "PUAN: 5", "- PUAN = 5", "**PUAN:** 5" (EN: "SCORE: 5"); şablonun kendisi ("PUAN: <1|2|...>") puan sayılmaz
    $v = Read-ProtocolValue $Metin 'PUAN' '\s*[:=]?\s*\**\s*(\d{1,3})\b' -BuyukKucukDuyarsiz
    if (-not $v) { return $null }
    $p = Puan-Yuvarla ([int]$v)
    if ($p -le 0) { return $null }
    return [pscustomobject]@{ puan = $p; gerekce = (Alan-Oku $Metin 'PUAN_GEREKCE') }
}
function Puanlama-Etkin { $p = $Ayar.puanlama; return (-not $p -or $null -eq $p.etkin -or [bool]$p.etkin) }
$script:PuanYoneticiMetni = @'


---

# PUANLAMA (Fibonacci story point)

Bu işin maliyetini Fibonacci ölçeğiyle puanla: 1, 2, 3, 5, 8, 13, 21. Puan emeği, belirsizliği ve riski birlikte yansıtır
(1 = birkaç dakikalık net değişiklik, 3 = küçük ama birkaç parçalı iş, 8 = birden çok bileşen, kurulum ya da ekip içi yardım
gerektiren iş, 21 = bölünmesi gereken çok büyük iş). Ekibin yeteneklerini (KADRO: kim ne yapabilir, hangi yetkiyle; işi yapacak kişinin
kurulum, internet ya da test için yardıma ihtiyacı olacak mı) hesaba kat. Çıktının biçimini bozma: KARAR satırından hemen sonra şu iki
satırı ekle:
PUAN: <1|2|3|5|8|13|21>
PUAN_GEREKCE: <tek cümle>
'@
$script:PuanAjanMetni = @'


---

# PUANLAMA (Fibonacci story point)

Bu işi ilk kez üstleniyorsun: kendi açından puanla (Engineering Managerʼın tahmininden bağımsız). Ölçek 1, 2, 3, 5, 8, 13, 21;
puan emeği, belirsizliği ve riski birlikte yansıtır. Son mesajına (varsa yardım bloğundan önce) ayrı satırlar olarak ekle:
PUAN: <1|2|3|5|8|13|21>
PUAN_GEREKCE: <tek cümle>
'@
function Puan-Istem-Metni([string]$Rol, [string]$Etiket) {
    if (-not $script:AktifGorev -or -not (Puanlama-Etkin)) { return '' }
    $lider = ($Rol -eq 'lider' -and @('yonlendirme', 'plan') -contains $Etiket)
    $ajan = ($Rol -ne 'lider' -and @('gelistirme', 'uygulama', 'calisma') -contains $Etiket)
    if (-not $lider -and -not $ajan) { return '' }
    $g = Gorev-Diskten $script:AktifGorev
    if (-not $g) { return '' }
    if ($lider) { if ($g.puan_yonetici) { return '' }; return $PuanYoneticiMetni }
    if ($g.puan_ajan -and [string]$g.puan_ajan.rol -eq $Rol) { return '' }
    # Bölünmüş geliştirmede yalnızca ilk parçayı üstlenen geliştirici puanlar (planlama.ps1)
    if ($g.puan_ajan -and (Get-Command Kod-Yazar-mi -ErrorAction SilentlyContinue) -and (Kod-Yazar-mi $Rol) -and (Kod-Yazar-mi ([string]$g.puan_ajan.rol))) { return '' }
    return $PuanAjanMetni
}

# ---------------------------------------------------------------- ekip içi yardımlaşma (ayarlar.json > yardimlasma; akış yardim.ps1)
# Görev adımlarında çalışan ajan, kendi yapamayacağı ama ekipte başkasının yapabileceği bir şeye ihtiyaç duyarsa
# çıktısının sonuna ```yardim {json}``` bloğu ekler; adım başarısız sayılmaz, Engineering Manager isteği uygun çalışana verir.
function Yardim-Uygun-mu([string]$Rol, [string]$Etiket) {
    if (-not $script:AktifGorev) { return $false }
    $a = $Ayar.yardimlasma
    if (-not $a -or -not $a.etkin) { return $false }
    if ($Rol -eq 'sorun-giderici') { return $false }
    # Fikir hattı adımları (yaratici.ps1) belge üretir; yardım isteği ancak ayarlar.json > yaratici.yardimlasma açıksa
    if ($YaraticiEtiketler -contains $Etiket -and -not ($Ayar.yaratici -and $Ayar.yaratici.yardimlasma)) { return $false }
    # Product Manager (analiz) ve Codebase Explorer (kesif) salt okunur rapor yazar; yardım istemez
    if (@('yardim', 'cozum', 'yonlendirme', 'ise_alim', 'kategori', 'analiz', 'kesif', 'danisman') -contains $Etiket -or $Etiket -like 'sohbet*' -or $Etiket -like 'birlikte-*') { return $false }
    if ($Rol -eq 'lider' -and $Etiket -ne 'kabul') { return $false }   # Engineering Manager planda ön işleri "YARDIM:" satırlarıyla ister
    return $true
}
function Yardim-Talimati-Metni {
    $k = Read-RecordView (Join-Path $Kok 'kadro.json') 'staff'
    $satirlar = @()
    foreach ($u in @($k.uyeler)) {
        if ($u -and $u.anahtar -and @('lider', 'sorun-giderici', 'cto', 'danisman') -notcontains [string]$u.anahtar) { $satirlar += ('- {0} ({1}): {2}' -f $u.anahtar, $u.ad, (Kisalt ([string]$u.uzmanlik) 120)) }
    }
    $metin = @'


---

# EKİPTEN YARDIM İSTEME (Engineering Manager aracılığıyla birlikte çalışma)

Yetkinin ya da aracının yetmediği bir şey işin için gerekiyorsa işi eksik, tahminle ya da hatalı bırakma; başarısız sayma,
reddetme: Engineering Managerʼdan yardım iste. Ekip birlikte çalışır. Yardım isteyebileceğin durumlar:
- kütüphane / paket indirip kurmak (npm, pip, NuGet, Maven, flutter pub…), bir internet sitesine bağlanmak, belge ya da dosya indirmek;
- yazdığın kodu derleyip çalıştırmak, geliştirme sırasında küçük deneme koşturmaları ve testler, emülatörde / tarayıcıda denemek;
- yazılım / SDK / araç kurulumu, sunucu, VM, servis, port, ağ ayarı (sistem, ag);
- uygulamayı gerçekten kullanarak test etmek, kullanıcı testi (tester);
- tasarım ya da görsel varlık, güvenlik ya da mimari görüşü (uzmanlar);
- gizli bilgi (API anahtarı, parola, hesap) ya da yalnızca kullanıcının verebileceği bir karar (Engineering Manager kullanıcıya sorar);
- planda olmayan büyük bir değişiklik gerekiyorsa Engineering Managerʼın onayı.
Kısa işleri Engineering Manager bir ekip arkadaşına HEMEN, senin çalışma klasöründe yaptırır (birlikte çalışma: kurulum, indirme,
çalıştırma ve test sonuçları dakikalar içinde gelir; indirilen dosyalar çalışma klasöründe .ekip-yardim altına konur). Uzun işler ayrı
yardım işi olarak açılır. Yardım gelince bu adım, gelen sonuçla ("EKİPTEN GELEN YARDIM") yeniden çalışır ve kaldığın yerden sürersin.
Özellikle DUZELT / RET vermeden önce düşün: eksik olan şey işi yapanın değil başka birinin uzmanlığı ya da yetkisiyse yardım iste.
Yapabildiğin kısmı yine yap. Yardım istemek için çıktının EN SONUNA şu bloğu ekle (gerekmiyorsa ekleme; "hemen": işin buna bağlıysa true):

```yardim
{"ne": "tam olarak ne yapılmalı (komut, paket, adres, test)", "neden": "neden sen yapamıyorsun, neden gerekli", "kim": "önerdiğin kadro anahtarı ya da boş", "hemen": true, "kabul": ["yardımın tamam sayılma ölçütü"]}
```

Bu ofiste "kullanıcı testi", "gerçek kullanıcı", "N kullanıcıdan M'i" gibi kabul ölçütlerini Test
Uzmanının (tester) simüle kullanıcı testi karşılar: bu yüzden işi reddetme, test raporu yoksa tester'dan yardım iste.

Ekip:
'@
    return $metin + ($satirlar -join "`n")
}
# Görev adımlarında istemin sonuna: bu görevde daha önce gelen yardımlar + (uygunsa) yardım isteme talimatı
function Yardim-Istem-Ekle([string]$Rol, [string]$Etiket, [string]$Istem) {
    if (-not $script:AktifGorev) { return $Istem }
    $a = $Ayar.yardimlasma
    if (-not $a -or -not $a.etkin) { return $Istem }
    if ($Etiket -like 'sohbet*' -or $Etiket -eq 'yonlendirme') { return $Istem }
    $ek = ''
    $s = Metin-Oku (Join-Path (Join-Path $YolGorev $script:AktifGorev) 'yardim-sonuclari.md')
    if ($s.Trim()) {
        if ($s.Length -gt 8000) { $s = '…' + $s.Substring($s.Length - 8000) }
        $ek += "`n`n---`n`n# EKİPTEN GELEN YARDIM (bu işte daha önce istenen yardımların sonuçları; bunları kullan)`n`n" + $s.Trim()
    }
    if (Yardim-Uygun-mu $Rol $Etiket) { $ek += (Yardim-Talimati-Metni) }
    return ($Istem + $ek)
}
function Yardim-Blogu-Oku([string]$Metin) {
    # Çit ve alanlar tek protokolden: ```yardim / ```help, TR ya da EN alan adları (aynı nesneye, TR adlarla); surum / version yoksa 1
    $h = $script:ProtocolDefinition['help']
    $cit = '(?:' + [regex]::Escape('yardim') + '|' + [regex]::Escape([string]$h['yardim']) + ')'
    $m = [regex]::Match([string]$Metin, '```' + $cit + '[ \t]*\r?\n\s*(\{[\s\S]*?\})\s*```')
    if (-not $m.Success) { return $null }
    $j = $null
    try { $j = $m.Groups[1].Value | ConvertFrom-Json } catch { Gunluk 'Yardım bloğu yok sayıldı: JSON okunamadı' 'UYARI'; return $null }
    if ($null -eq $j) { Gunluk 'Yardım bloğu yok sayıldı: JSON boş' 'UYARI'; return $null }
    foreach ($alan in @($h.Keys)) {
        if ($alan -ceq 'yardim') { continue }
        $trA = $j.PSObject.Properties[[string]$alan]; $enA = $j.PSObject.Properties[[string]$h[$alan]]
        if (-not $enA) { continue }
        if ($trA) {
            if ((ConvertTo-Json -InputObject $trA.Value -Compress -Depth 5) -cne (ConvertTo-Json -InputObject $enA.Value -Compress -Depth 5)) {
                Gunluk ("Yardım bloğu yok sayıldı: {0} / {1} alanları çelişiyor" -f $alan, $h[$alan]) 'UYARI'; return $null
            }
        } else { $j | Add-Member -NotePropertyName ([string]$alan) -NotePropertyValue $enA.Value }
    }
    $sr = $j.PSObject.Properties['surum']
    if ($sr -and [string]$sr.Value -cne [string]$script:ProtocolDefinition['version']) {
        Gunluk ("Yardım bloğu yok sayıldı: bilinmeyen protokol sürümü '{0}'" -f [string]$sr.Value) 'UYARI'; return $null
    }
    $ne = ([string]$j.ne).Trim()
    if (-not $ne -or $ne -eq 'tam olarak ne yapılmalı') { return $null }
    return $j
}

# ---------------------------------------------------------------- kullanıcının doğrudan komutları (komut.ps1)
# Kullanıcı panelden bir çalışana komut verirken eklediği talimatlar (gorevler\<no>\kullanici-talimatlari.md): bu işteki her istemde
function Talimat-Istem-Metni([string]$Etiket) {
    if (-not $script:AktifGorev -or $Etiket -like 'sohbet*') { return '' }
    $t = Metin-Oku (Join-Path (Join-Path $YolGorev $script:AktifGorev) 'kullanici-talimatlari.md')
    if (-not $t.Trim()) { return '' }
    if ($t.Length -gt 6000) { $t = '…' + $t.Substring($t.Length - 6000) }
    return "`n`n---`n`n# KULLANICININ TALİMATLARI (panelden doğrudan verdi; işini bunlara göre yap, görev metniyle çelişirse bunlar geçerli)`n`n" + $t.Trim()
}
# CTOʼnun ekip ilkeleri (yonetim.ps1; durum\yonetim\ekip-ilkeleri.md): ekibin önceki işlerden öğrendikleri, her iş isteminde
# İsteme en fazla ayarlar.json > yonetim.ilke_karakter_siniri karakter girer (varsayılan 6000, en az 500); kesim madde sınırında yapılır.
function Ilke-Karakter-Siniri {
    $s = 6000
    if ($Ayar -and $Ayar.yonetim -and $Ayar.yonetim.PSObject.Properties['ilke_karakter_siniri'] -and $null -ne $Ayar.yonetim.ilke_karakter_siniri) {
        try { $s = [int]$Ayar.yonetim.ilke_karakter_siniri } catch { }
    }
    return [Math]::Max(500, $s)
}
# Ilke listesini sınıra sığdırır: yarım madde bırakmaz, sığmayan maddeleri sayar. Döner: { metin; kesilen }
function Ilkeler-Sigdir([string]$Metin, [int]$Sinir) {
    $t = ([string]$Metin).Trim()
    if ($t.Length -le $Sinir) { return [pscustomobject]@{ metin = $t; kesilen = 0 } }
    $maddeler = New-Object System.Collections.Generic.List[string]
    foreach ($sat in @($t -split "`r?`n")) {
        if ($maddeler.Count -eq 0 -or $sat -match '^\s*([-*]|\d+[.)])\s+') { $maddeler.Add($sat) }
        else { $maddeler[$maddeler.Count - 1] = $maddeler[$maddeler.Count - 1] + "`n" + $sat }
    }
    $sb = New-Object Text.StringBuilder; $alinan = 0
    foreach ($md in $maddeler) {
        $ek = $md; if ($sb.Length) { $ek = "`n" + $md }
        if ($sb.Length + $ek.Length -gt $Sinir) { break }
        [void]$sb.Append($ek); $alinan++
    }
    $sonuc = $sb.ToString(); $kesilen = $maddeler.Count - $alinan
    if (-not $sonuc) { $sonuc = $t.Substring(0, $Sinir) + '…'; $kesilen = [Math]::Max(0, $maddeler.Count - 1) }   # tek madde bile sığmıyorsa
    return [pscustomobject]@{ metin = $sonuc; kesilen = $kesilen }
}
function Ilkeler-Istem-Metni([string]$Etiket) {
    if (-not $script:AktifGorev -or $Etiket -like 'sohbet*' -or $Etiket -eq 'yonetim') { return '' }
    $t = Metin-Oku (Join-Path (Join-Path $YolDurum 'yonetim') 'ekip-ilkeleri.md')
    if (-not $t.Trim()) { return '' }
    $sg = Ilkeler-Sigdir $t (Ilke-Karakter-Siniri)
    $not = ''; if ($sg.kesilen -gt 0) { $not = "`n`n(Karakter sınırı nedeniyle $($sg.kesilen) ilke daha bu isteme sığmadı.)" }
    return "`n`n---`n`n# EKİP İLKELERİ (CTO; ekibin önceki işlerden öğrendikleri, işini yaparken bunlara uy)`n`n" + $sg.metin + $not
}
function Devralma-Notu([string]$Rol, [string]$Kisi) {
    return ("`n`n---`n`n# DEVRALMA (kullanıcının komutu)`n`nBu adım normalde {0} rolünün işi; kullanıcı panelden bu işte o rolü sana ({1}) devretti. " +
        'Rolün adım talimatlarına, yetki sınırlarına ve çıktı biçimine aynen uy; kendi uzmanlığını da kat.') -f (Calisan-Adi $Rol), (Calisan-Adi $Kisi)
}

# ---------------------------------------------------------------- ortak klasörler
# ayarlar.json > ortak_klasorler.yollar: bütün ajanların yazma adımlarında çalışma klasörüne ek olarak yazabildiği klasörler
# (Claude / Codex --add-dir, Gemini --include-directories). Göreli yol katın köküne göredir; olmayan klasör atlanır.
# Kullanım: sıralı programların kontrol listeleri (ör. programlar\<ad>\PROGRAM.md); ajan kendi satırının kutusunu işaretler.
function Ortak-Klasorler {
    $o = $Ayar.ortak_klasorler
    if (-not $o) { return @() }
    $l = @()
    foreach ($y in @($o.yollar | Where-Object { $_ })) {
        $t = [Environment]::ExpandEnvironmentVariables([string]$y)
        if (-not [IO.Path]::IsPathRooted($t)) { $t = Join-Path $Kok $t }
        if (Test-Path -LiteralPath $t -PathType Container) { $l += (Resolve-Path -LiteralPath $t).Path }
    }
    return $l
}
function Ortak-Klasor-Notu([string[]]$Klasorler) {
    $no = ([string]$script:AktifGorev -split '-')[0]
    $s = "`n`n## Ortak klasörler`nÇalışma klasörüne ek olarak şu klasörlere de yazabilirsin: " + (($Klasorler | ForEach-Object { '`' + $_ + '`' }) -join ', ') + ".`n"
    $s += "Buradaki dosyaları (ör. sıralı programların PROGRAM.md kontrol listeleri) yalnızca görev metni ya da o dosyanın kendi kuralları istediğinde ve istediği kadar değiştir; orada başka dosya oluşturma, silme.`n"
    if ($no -match '^\d+$') { $s += "Bu işin numarası: #$no.`n" }
    return $s
}

# ---------------------------------------------------------------- rol çağırma (yedek zinciriyle)
function Ajan-Cagir {
    param(
        [Parameter(Mandatory)][string]$Rol,
        [Parameter(Mandatory)][string]$Istem,
        [Parameter(Mandatory)][string]$Klasor,
        [Parameter(Mandatory)][string]$KayitKlasoru,
        [Parameter(Mandatory)][string]$Etiket,
        [switch]$Yazabilir,
        [string[]]$Haric = @(),     # bu araçları atla (ör. Code Reviewer Full-Stack Developerʼla aynı model olmasın)
        [string]$IzinProfili = '',  # 'danisman': Outsource Consultant (dontAsk + izin / yasak listeleri, ayarlar.json > danisman)
        [string[]]$EkKlasorler = @(),   # Claude'a --add-dir ile açılacak klasörler (izin profiliyle)
        [switch]$TamYetki,          # altyapı rolleri: sandbox'sız, izin sormadan
        [hashtable]$Lean = $null    # lean-flow.ps1: { web, schema, images, system }; the prompt goes out exactly as given, one question, one answer
    )
    $leanPrompt = $Istem
    if (-not (Test-Path -LiteralPath $KayitKlasoru)) { New-Item -ItemType Directory -Force $KayitKlasoru | Out-Null }
    # E03: katın etkin dili (ayarlar.json > language; yoksa en) tur girişinde bir kez okunur. Bu turun istemi, yeniden deneme ve
    # devralma dahil, bu dilde kalır; tur sırasında dil değişirse yalnız sonraki tur yeni dili görür.
    $turDili = 'en'
    if (Get-Command Get-OfficeLanguage -ErrorAction SilentlyContinue) {
        try { $turDili = [string](Get-OfficeLanguage) } catch { $turDili = 'en' }
        if ($turDili -cne 'en' -and $turDili -cne 'tr') { $turDili = 'en' }
    }
    $Istem = Yardim-Istem-Ekle $Rol $Etiket $Istem
    $Istem += (Talimat-Istem-Metni $Etiket)
    $Istem += (Ilkeler-Istem-Metni $Etiket)
    # Ortak yazılabilir klasörler (ayarlar.json > ortak_klasorler): yalnızca yazma adımlarında; tam yetkili altyapı rolleri zaten her yere yazar
    if ($Yazabilir -and -not $TamYetki) {
        $ortak = @(Ortak-Klasorler)
        if ($ortak.Count) {
            $EkKlasorler = @(@($EkKlasorler) + $ortak | Where-Object { $_ } | Select-Object -Unique)
            $Istem += (Ortak-Klasor-Notu $ortak)
        }
    }
    # Kullanıcı bu işte rolü başka bir çalışana devrettiyse onun model zinciriyle çalış (komut.ps1)
    $kisi = $Rol
    if ($script:RolDegisimi -and $script:RolDegisimi.ContainsKey($Rol)) {
        $aday = [string]$script:RolDegisimi[$Rol]
        if (@($Ayar.roller.$aday | Where-Object { $_ }).Count) { $kisi = $aday; $Istem += (Devralma-Notu $Rol $aday) }
        else { Gunluk "$Rol rolünü devralan $aday için model zinciri yok; rolün kendi zinciri kullanılıyor" 'UYARI' }
    }
    $kimAdi = $Rol; if ($kisi -ne $Rol) { $kimAdi = "$kisi ($Rol yerine)" }
    # The rights in kadro.json are a ceiling for every call (yetki: oku < yaz < tam). Whoever takes over a step on the user's command has the
    # rights of the role they stand in for. The two infrastructure roles rest until a machine is defined.
    $hak = ''; $hakSirasi = @('oku', 'yaz', 'tam')
    if (Get-Command Kadro-Uye -ErrorAction SilentlyContinue) {
        foreach ($hakKim in @(@($kisi, $Rol) | Select-Object -Unique)) {
            $hakUye = Kadro-Uye $hakKim; if (-not $hakUye) { continue }
            $buHak = [string]$hakUye.yetki; if ($hakSirasi -notcontains $buHak) { $buHak = 'oku' }
            if (-not $hak -or [array]::IndexOf($hakSirasi, $buHak) -gt [array]::IndexOf($hakSirasi, $hak)) { $hak = $buHak }
        }
    }
    $izinHatasi = ''
    if ($hak -and ($TamYetki -or $IzinProfili -eq 'danisman') -and $hak -ne 'tam') { $izinHatasi = "$kimAdi may not run commands: kadro.json > yetki is '$hak'" }
    elseif ($hak -eq 'oku' -and $Yazabilir) { $izinHatasi = "$kimAdi may not change files: kadro.json > yetki is 'oku'" }
    elseif ($TamYetki -and ($Rol, $kisi | Where-Object { $_ -eq 'sistem' -or $_ -eq 'ag' }) -and -not @($Ayar.altyapi.makineler | Where-Object { $_ -and $_.ad }).Count) { $izinHatasi = "$kimAdi is switched off: no machine is defined in ayarlar.json > altyapi.makineler (setup.ps1 can add one)" }
    if ($izinHatasi) { Gunluk $izinHatasi 'UYARI'; return [pscustomobject]@{ basarili = $false; metin = ''; hata = $izinHatasi; sure_sn = 0; arac = ''; model = '' } }
    $puanIstemi = Puan-Istem-Metni $Rol $Etiket
    if ($puanIstemi) { $Istem += $puanIstemi }
    # E01b / E03: çıktı dili yönergesi bütün eklerden (ortak klasör, devralma, puanlama) sonra, bir kez ve tur dilinde eklenir.
    # Metin katalogdandır; protokol satırlarının (KARAR:, KAPSAM:, ATAMA:...) ve değerlerinin değişmeyeceğini söyler.
    $dilSatiri = ''
    if (Get-Command Get-OfficeText -ErrorAction SilentlyContinue) { $dilSatiri = Get-OfficeText -Key 'agent.outputLanguage' -Language $turDili }
    if (-not $dilSatiri -or $dilSatiri -ceq 'agent.outputLanguage') {
        $dilSatiri = 'Write free-text prose in English. Preserve every protocol label (KARAR:, KAPSAM:, ATAMA:, etc.), its values, required section headings and the yardim block exactly as instructed in Turkish.'
    }
    $Istem += "`n`n---`n`n" + $dilSatiri
    $Istem = (Unvan-Uyarla $Istem).Replace('{KAT_KOKU}', $Kok).Replace('{OFIS_KOKU}', $KodKok)
    if ($Lean) { $Istem = $leanPrompt; $puanIstemi = '' }
    $notlar = @()
    $gorevId = [string]$script:AktifGorev
    # Zincirdeki her araç yalnız sınır yüzünden kapalıysa Adim-Basarisiz deneme hakkı harcamaz, iş en erken açılışı bekler (ekip.ps1)
    $script:SinirBeklemesi = $null
    $acilislar = @(); $sinirDisi = $false
    $iptalHata = 'görev kullanıcı tarafından iptal edildi'
    $mc = $null
    $cagriZinciri = @($Ayar.roller.$kisi)
    if (Get-Command Manifest-Cagri-Zinciri -ErrorAction SilentlyContinue) {
        $mc = Manifest-Cagri-Zinciri $kisi $gorevId
        if ($mc) {
            if ($mc.karantina) {
                $neden = "karantinada: $($mc.karantina.tur)"
                Gunluk "$kisi bekliyor: $neden" 'UYARI'
                return [pscustomobject]@{ basarili = $false; metin = ''; hata = $neden; sure_sn = 0; arac = ''; model = '' }
            }
            # E05b: the chain comes from the atomic role model (record-consumer.ps1 > Resolve-RoleModel), the model Rol-Talimati took the
            # prompt from (same pinned revision within a task). A missing or mismatched binding starts no agent: the call fails with
            # the resolver's fixed error. Legacy cases stay: roles without a manifest use $Ayar.roller; a delegate uses its own model.
            $rm = $null; $neden = ('RoleModelMismatch: {0}: role model unavailable' -f $kisi)
            try { $rm = Resolve-RoleModel -RoleKey $kisi } catch { $rm = $null; $neden = [string]$_.Exception.Message }
            if ($rm -and $rm.manifestEntry.revision -ne $mc.revizyon) { $rm = $null; $neden = ('RoleModelMismatch: {0}: agent manifest revision differs' -f $kisi) }
            if (-not $rm) {
                Gunluk "$kimAdi not started: $neden [$gorevId / $Etiket]" 'UYARI'
                return [pscustomobject]@{ basarili = $false; metin = ''; hata = $neden; sure_sn = 0; arac = ''; model = '' }
            }
            $rmZincir = Manifest-Etkin-Zincir $rm.manifestEntry
            $cagriZinciri = @($rmZincir)
        }
    }
    # Preserve pinned manifests, private floors and existing jobs. Opt in per floor.
    $policy = $Ayar.model_routing
    if ($policy -and $policy.enabled -is [bool] -and $policy.enabled -and $policy.floor -eq $script:KatKimligi -and $policy.from_task -gt 0 -and -not $script:Kat.gizli -and
        -not $mc -and $gorevId -match '^([0-9]+)-' -and [long]$Matches[1] -ge [long]$policy.from_task -and
        $policy.roles -contains $kisi -and -not $TamYetki -and -not $IzinProfili) {
        $order = @($cagriZinciri)
        if ($policy.gemini_roles -contains $kisi -and @($order | ForEach-Object { $_.arac }) -notcontains 'gemini') {
            $candidate = [pscustomobject]@{arac='gemini';model='agy-gemini-4-carbon-medium'}
            if ($script:GetCurrentModel) { $candidate.model = & $script:GetCurrentModel 'gemini' $candidate.model }
            if ($policy.first -contains $kisi) { $order = @($candidate) + $order }
            else { $order += $candidate }
        }
        if ($policy.codex_first -contains $kisi) {
            $order = @($order | Where-Object { $_.arac -eq 'codex' }) + @($order | Where-Object { $_.arac -ne 'codex' })
        }
        if ($Haric.Count) {
            $writers = @($Haric | ForEach-Object { ($_ -split '/')[0] })
            $order = @($order | Where-Object { $writers -notcontains $_.arac }) + @($order | Where-Object { $writers -contains $_.arac })
        }
        $counts = Sayac-Oku
        $preferred = @(); $reserve = @()
        foreach ($entry in $order) {
            $provider = $entry.arac
            $limit = [int]$Ayar.gunluk_sinir.$provider
            if ($provider -eq 'claude' -and (& $script:ClaudeShareNow)) { $limit = 0 }
            if ($limit -gt 0 -and [double]$counts.$provider / $limit -ge 0.9) { $reserve += $entry }
            else { $preferred += $entry }
        }
        $cagriZinciri = $preferred + $reserve
    }
    foreach ($g in $cagriZinciri) {
        # İptal edilen görevde yedek zincirdeki sonraki araca geçme
        if ($script:IptalIzleme -and $gorevId -and (Gorev-Iptal-mi $gorevId)) {
            Gunluk "$kimAdi çağrısı yapılmadı: görev $gorevId iptal edildi, panoda taşındı ya da paralel hat durduruldu [$Etiket]" 'UYARI'
            return [pscustomobject]@{ basarili = $false; metin = ''; hata = $iptalHata; sure_sn = 0; arac = ''; model = ''; iptal = $true }
        }
        $kimlik = "{0}/{1}" -f $g.arac, $g.model
        if ($Haric -contains $kimlik) { $notlar += "${kimlik}: atlandı"; continue }
        $neden = Arac-Uygun $g
        if ($Lean -and -not $neden -and @('claude', 'codex') -notcontains [string]$g.arac) { $neden = 'not available for lean calls' }
        if ($neden) {
            $notlar += "${kimlik}: $neden"
            $ac = Sinir-Acilisi $g $neden
            if ($ac) { $acilislar += $ac } else { $sinirDisi = $true }
            continue
        }
        $ad = '{0}-{1}-{2}' -f $Etiket, $g.arac, ([string]$g.model -replace '[^A-Za-z0-9._-]', '_')
        $istemYolu = Join-Path $KayitKlasoru "$ad.istem.md"
        $out = Join-Path $KayitKlasoru "$ad.out.txt"
        $err = Join-Path $KayitKlasoru "$ad.err.txt"
        $son = Join-Path $KayitKlasoru "$ad.son.md"
        Metin-Yaz $istemYolu $Istem
        Sayac-Artir ([string]$g.arac)
        $script:AktifAdim = "$Etiket ($kimlik)"
        Kalp 'ajan'
        Gunluk "$kimAdi -> $kimlik başlıyor [$($script:AktifGorev) / $Etiket]"
        switch ($g.arac) {
            'claude' { $r = Claude-Calistir $g $istemYolu $out $err $Klasor ([bool]$Yazabilir) ([bool]$TamYetki) $IzinProfili $EkKlasorler $Lean }
            'codex'  { $r = Codex-Calistir  $g $istemYolu $out $err $son $Klasor ([bool]$Yazabilir) ([bool]$TamYetki) $IzinProfili $EkKlasorler $Lean }
            'gemini' { $r = Gemini-Calistir $g $istemYolu $out $err $Klasor ([bool]$Yazabilir) ([bool]$TamYetki) $IzinProfili $EkKlasorler }
        }
        Kullanim-Kaydet $kisi $Etiket $g $r $Istem.Length $Rol
        if ($r.basarili) {
            $r.arac = [string]$g.arac; $r.model = [string]$g.model
            Gunluk "$kimAdi -> $kimlik bitti ($($r.sure_sn) sn)"
            if ($script:IptalIzleme -and $gorevId -and (Gorev-Iptal-mi $gorevId)) {
                # Ajan iptalden sonra bitti: adım bu sonuçla ilerlemesin (soru, aktarma, e-posta, yeni tur...)
                Gunluk "$Rol -> $kimlik sonucu kullanılmadı: görev $gorevId ajan çalışırken iptal edildi ya da panoda taşındı" 'UYARI'
                return [pscustomobject]@{ basarili = $false; metin = ''; hata = $iptalHata; sure_sn = $r.sure_sn; arac = $r.arac; model = $r.model; iptal = $true }
            }
            # Fibonacci puanı: görev kaydedilirken işlenir (Gorev-Kaydet)
            if ($puanIstemi) {
                $pz = Puan-Coz $r.metin
                if ($pz) { $script:BekleyenPuan = [pscustomobject]@{ gorev = $gorevId; rol = $Rol; etiket = $Etiket; puan = $pz.puan; gerekce = $pz.gerekce; arac = $kimlik } }
                else { Gunluk "$Rol puan vermedi [$gorevId / $Etiket]" 'UYARI' }
            }
            # Ekip içi yardım isteği: adım ilerlemesin; Adim-Basarisiz bunu başarısızlık saymaz, Engineering Managerʼa iletir (yardim.ps1)
            if (-not $Lean -and (Yardim-Uygun-mu $Rol $Etiket)) {
                $y = Yardim-Blogu-Oku $r.metin
                if ($y) {
                    $script:YardimIstegi = [pscustomobject]@{ gorev = $gorevId; rol = $Rol; etiket = $Etiket; arac = $kimlik; istek = $y; metin = $r.metin }
                    Gunluk "$Rol ekip içi yardım istedi [$gorevId / $Etiket]: $(Kisalt ([string]$y.ne) 160)"
                    return [pscustomobject]@{ basarili = $false; metin = $r.metin; hata = "yardım istendi: $(Kisalt ([string]$y.ne) 200)"; sure_sn = $r.sure_sn; arac = $r.arac; model = $r.model; yardim = $y }
                }
            }
            return $r
        }
        Gunluk "$kimAdi -> $kimlik başarısız: $($r.hata)" 'UYARI'
        $notlar += "${kimlik}: $($r.hata)"
        # Araç çalışıp sınır hatası verdiyse kendi kilidini koymuştur; başka hata sınır beklemesini bozar
        $ac = Sinir-Acilisi $g -YalnizKilit
        # A refused call did no work: give the count of the day back (Gemini keeps it, the count is the only brake there)
        if ($ac) { $acilislar += $ac; if (@('claude', 'codex') -contains [string]$g.arac) { Sayac-Artir ([string]$g.arac) (-1) } } else { $sinirDisi = $true }
    }
    $hata = ($notlar -join ' | ')
    $sinirAcilis = $null
    if ($acilislar.Count -and -not $sinirDisi) {
        $sinirAcilis = @($acilislar | Sort-Object)[0]
        if ($gorevId) { $script:SinirBeklemesi = [pscustomobject]@{ gorev = $gorevId; acilis = $sinirAcilis; hata = $hata } }
    }
    return [pscustomobject]@{ basarili = $false; metin = ''; hata = $hata; sure_sn = 0; arac = ''; model = ''; sinir_acilis = $sinirAcilis }
}

# ---------------------------------------------------------------- bildirimler
function Toast-Goster([string]$Baslik, [string]$Metin) {
    try {
        $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $rapor = 'file:///' + ((Join-Path $YolRapor 'son-rapor.html') -replace '\\', '/')
        $e = { param($x) [Security.SecurityElement]::Escape([string]$x) }
        $xml = '<toast activationType="protocol" launch="{0}"><visual><binding template="ToastGeneric"><text>{1}</text><text>{2}</text></binding></visual></toast>' -f (& $e $rapor), (& $e $Baslik), (& $e $Metin)
        $d = New-Object Windows.Data.Xml.Dom.XmlDocument
        $d.LoadXml($xml)
        $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show([Windows.UI.Notifications.ToastNotification]::new($d))
    } catch { Gunluk "Masaüstü bildirimi gösterilemedi: $($_.Exception.Message)" 'UYARI' }
}
function Ntfy-Gonder([string]$Baslik, [string]$Metin, [string]$Onem) {
    try {
        $tel = $Ayar.bildirim.telefon
        $oncelik = 3; if ($Onem -eq 'yuksek') { $oncelik = 4 }
        $govde = [ordered]@{ topic = [string]$tel.ntfy_konu; title = $Baslik; message = $Metin; tags = @('robot'); priority = $oncelik } | ConvertTo-Json -Compress
        # E03b: through the named transport seam ($script:OfficeHttpRequest; same arguments, -UseBasicParsing added there). If the
        # seam is not loaded (the function was lifted out on its own, e.g. bildirim-ntfy tests), the direct call is unchanged.
        $istek = @{ Method = 'Post'; Uri = ([string]$tel.ntfy_sunucu).TrimEnd('/'); Body = ([Text.Encoding]::UTF8.GetBytes($govde))
            ContentType = 'application/json; charset=utf-8'; TimeoutSec = 20 }
        if ($script:OfficeHttpRequest -is [scriptblock]) { & $script:OfficeHttpRequest $istek | Out-Null }
        else { Invoke-RestMethod @istek -UseBasicParsing | Out-Null }
    } catch { Gunluk "Telefon bildirimi gönderilemedi: $($_.Exception.Message)" 'UYARI' }
}
function Bildir {
    param(
        [Parameter(Mandatory)][string]$Baslik,
        [Parameter(Mandatory)][string]$Metin,
        [string]$Anahtar = '',
        [ValidateSet('normal', 'yuksek')][string]$Onem = 'normal',
        [int]$AralikDk = -1
    )
    if ($AralikDk -lt 0) { $AralikDk = [int]$Ayar.bildirim.ayni_bildirim_arasi_dk }
    if ($Anahtar) {
        $zy = Join-Path $YolDurum 'bildirim_zamanlari.json'
        $z = Json-Oku $zy
        if (-not $z) { $z = New-Object psobject }
        if ($z.PSObject.Properties[$Anahtar] -and ((Get-Date) - [datetime]$z.$Anahtar).TotalMinutes -lt $AralikDk) {
            Gunluk "Bildirim bastırıldı (aynı konu, $AralikDk dk içinde): $Baslik"
            return
        }
        Ayarla $z $Anahtar (Simdi)
        Json-Yaz $z $zy
    }
    Gunluk "BİLDİRİM: $Baslik | $Metin"
    try {
        $satir = [ordered]@{ zaman = (Simdi); baslik = $Baslik; metin = $Metin; onem = $Onem } | ConvertTo-Json -Compress
        [IO.File]::AppendAllText((Join-Path $YolDurum 'bildirimler.jsonl'), $satir + "`n", $Utf8)
    } catch {}
    # Katlar aynı bildirim kanalını paylaşır: masaüstünde / telefonda hangi kattan geldiği görünsün (bildirim.telefon.baslik_on_eki ya da katın kısa adı)
    $onEk = ''; try { $onEk = [string]$Ayar.bildirim.telefon.baslik_on_eki } catch {}
    if (-not $onEk -and $script:KatKimligi -ne 'ana' -and $script:Kat) { $kisa = [string]$script:Kat.kisa_ad; if (-not $kisa) { $kisa = [string]$script:Kat.ad }; if ($kisa) { $onEk = "$kisa · " } }
    $disBaslik = $Baslik; if ($onEk -and -not $Baslik.StartsWith($onEk)) { $disBaslik = $onEk + $Baslik }
    if ($Ayar.bildirim.masaustu) { Toast-Goster $disBaslik $Metin }
    $tel = $Ayar.bildirim.telefon
    if ($tel -and $tel.kanal -eq 'ntfy' -and $tel.ntfy_konu) { Ntfy-Gonder $disBaslik $Metin $Onem }
}
# Bu süreç gizli bir katta mı çalışıyor (katlar.json > gizli: true)
function Kat-Gizli-mi { try { return [bool]($script:Kat -and $script:Kat.gizli -eq $true) } catch { return $false } }
# Kullanıcıdan yanıt / onay isteyen bildirimler (#0136): gizli katın kartları yalnız kendi panelinde görünür;
# telefona, masaüstüne ve bildirim kaydına gitmez.
function Bekleyen-Bildir {
    param(
        [Parameter(Mandatory)][string]$Baslik,
        [Parameter(Mandatory)][string]$Metin,
        [string]$Anahtar = '',
        [ValidateSet('normal', 'yuksek')][string]$Onem = 'normal'
    )
    if (Kat-Gizli-mi) { return }
    Bildir -Baslik $Baslik -Metin $Metin -Anahtar $Anahtar -Onem $Onem
}

# ---------------------------------------------------------------- görev kayıtları
function Gorev-Klasoru([string]$Id) { Join-Path $YolGorev $Id }
function Gorev-Oku([string]$Id) {
    $g = Json-Oku (Join-Path (Gorev-Klasoru $Id) 'durum.json')
    # E05a: a schemaVersion 2 record reaches today's consumers as a transient legacy view (record-compat.ps1); legacy records unchanged
    if ($g -and $g.PSObject.Properties['schemaVersion'] -and (Get-Command ConvertTo-LegacyRecord -ErrorAction SilentlyContinue)) { return (ConvertTo-LegacyRecord $g 'task') }
    return $g
}
# Görev kaydı yazımı (#0297 H04 / H05):
#  * Kısa, kayıt dosyası yoluna bağlı bir kilit altında (Enter-TaskRecordLock; katlar arası da aynı ad) diskteki kayıt okunur:
#    diskte iş iptal edilmişse ve yazılacak kopya iptal değilse yazılmaz (bayat kopya kullanıcının iptalini ezmez), bellekteki kopya
#    iptale çekilir. Yalnızca kullanıcının bilerek yeniden açtığı yollar (durum.ps1 -Tasi / -Devam) -IptaliKaldir verir.
#  * Sonuç her yolda $script:TaskRecordWriteResult'a yazılır: ok, error ('' | iptal_korundu | lockTimeout | writeFailed | Write-RecordFile
#    hata kodu), report. Gerçek yazım hatası ayrıca $script:TaskRecordWriteFailure'na düşer (ana döngü adımı tekrar etmez, hata sayar).
#    Varsayılan olarak çıktı üretmez (dönüş değeri çağıranın çıktısına karışmasın); nesneyi yalnız -PassThru döndürür.
$script:TaskRecordWriteResult = $null
$script:TaskRecordWriteFailure = $null
function Gorev-Kaydet($G, [switch]$IptaliKaldir, [switch]$PassThru) {
    $sonuc = [pscustomobject]@{ ok = $false; error = ''; report = ''; gorev = [string]$G.id }
    $kilit = $null
    try {
    if (@('tamam', 'iptal', 'reddedildi', 'onay_bekliyor') -contains [string]$G.asama -and (Get-Command Manifest-Birak -ErrorAction SilentlyContinue)) { Manifest-Birak ([string]$G.id) }
    $bp = $script:BekleyenPuan
    if ($bp -and [string]$bp.gorev -eq [string]$G.id) {
        $kayit = [pscustomobject][ordered]@{ rol = [string]$bp.rol; puan = [int]$bp.puan; gerekce = (Kisalt ([string]$bp.gerekce) 220); zaman = (Simdi); arac = [string]$bp.arac }
        if ($bp.rol -eq 'lider') { Ayarla $G 'puan_yonetici' $kayit } else { Ayarla $G 'puan_ajan' $kayit }
        $script:BekleyenPuan = $null
        Gunluk "Görev $($G.id): $($bp.rol) $($bp.puan) puan verdi"
    }
    Ayarla $G 'guncelleme' (Simdi)
    $yol = Join-Path (Gorev-Klasoru $G.id) 'durum.json'
    $kilit = Enter-TaskRecordLock $yol
    if (-not $kilit) {
        $sonuc.error = 'lockTimeout'; $sonuc.report = 'görev kaydı kilidi alınamadı'
        Gunluk ("Görev {0}: kayıt kilidi alınamadı; kayıt yazılmadı" -f $G.id) 'HATA'
    } else {
        try {
            $disk = $null
            if (-not $IptaliKaldir -and [string]$G.asama -ne 'iptal') { $disk = Gorev-Diskten ([string]$G.id) }
            if (-not $IptaliKaldir -and [string]$G.asama -ne 'iptal' -and -not $disk -and (Test-Path -LiteralPath $yol)) {
                throw 'The existing task record could not be read; refusing to replace it.'
            }
            if ($disk -and [string]$disk.asama -eq 'iptal') {
                $sonuc.error = 'iptal_korundu'; $sonuc.report = "bellekteki aşama '$($G.asama)'"
                $G.asama = 'iptal'
                Gunluk ("Görev {0}: diskte iptal edilmiş; bayat kopya ({1}) yazılmadı, iptal korundu" -f $G.id, $sonuc.report) 'UYARI'
            } else {
                # E05a: canonical schemaVersion 2 write only when ayarlar.json > recordSchemaVersion >= 2 (missing / invalid: 1, legacy write)
                $sema = 1
                try { if ($script:Ayar -and $script:Ayar.PSObject.Properties['recordSchemaVersion']) { $sema = [int]$script:Ayar.recordSchemaVersion } } catch { $sema = 1 }
                if ($sema -ge 2 -and (Get-Command Write-RecordFile -ErrorAction SilentlyContinue)) {
                    $r = Write-RecordFile -Path $yol -Record $G -Family 'task' -IptaliKaldir:$IptaliKaldir
                    $sonuc.ok = [bool]$r.ok; $sonuc.error = [string]$r.error; $sonuc.report = [string]$r.report
                    if ($sonuc.error -eq 'iptal_korundu') { $G.asama = 'iptal' }
                    if (-not $r.ok) { Gunluk ("Task {0}: canonical record write refused ({1}); the record on disk was not changed. {2}" -f $G.id, $r.error, $r.report) 'HATA' }
                } else {
                    try { Json-Yaz $G $yol; $sonuc.ok = $true }
                    catch {
                        $sonuc.error = 'writeFailed'; $sonuc.report = [string]$_.Exception.Message
                        Gunluk ("Görev {0}: kayıt yazılamadı: {1}" -f $G.id, (Kisalt $sonuc.report 300)) 'HATA'
                    }
                }
            }
        } finally { Exit-TaskRecordLock $kilit; $kilit = $null }
    }
    } catch {
        $sonuc.ok = $false; $sonuc.error = 'writeFailed'; $sonuc.report = [string]$_.Exception.Message
        try { Gunluk ("Task {0}: record write failed: {1}" -f $G.id, (Kisalt $sonuc.report 300)) 'HATA' } catch {}
    } finally {
        if ($kilit) { Exit-TaskRecordLock $kilit }
        $script:TaskRecordWriteResult = $sonuc
        if (-not $sonuc.ok -and $sonuc.error -ne 'iptal_korundu') { $script:TaskRecordWriteFailure = $sonuc }
        # The object may be the shared one of a closed job (Gorevleri-Listele): after a failed save the disk is right, not the memory
        if (-not $sonuc.ok -and $script:JobListCache) { [void]$script:JobListCache.Remove((Join-Path (Gorev-Klasoru ([string]$G.id)) 'durum.json')) }
    }
    if ($sonuc.error -eq 'iptal_korundu' -and (Get-Command Manifest-Birak -ErrorAction SilentlyContinue)) {
        try { Manifest-Birak ([string]$G.id) } catch { }
    }
    if ($PassThru) { return $sonuc }
}
# Görev kaydının kısa yazım kilidi (#0297 H04): oku-denetle-yaz boyunca (milisaniyeler) tutulur, ajan çalışırken asla tutulmaz.
# Ad, kayıt dosyasının tam yolundan türer: aynı dosyayı yazan her süreç (başka kattan Comms dahil) aynı kilidi kullanır. Yürütme
# kilidinden (Gorev-Kilit-Adi, uzun süreli) ayrıdır. Sıra: canlıya alma kilidi > görev kayıt kilidi > Write-RecordFile dosya kilidi.
# Döner: mutex ya da zaman aşımında $null. Süreç ölürse kilit bırakılır (AbandonedMutexException alınmış sayılır).
function Enter-TaskRecordLock([string]$Yol, [int]$ZamanAsimiMs = 10000) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $kimlik = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([IO.Path]::GetFullPath($Yol)).ToLowerInvariant()))[0..7] | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    $m = New-Object Threading.Mutex($false, ('Local\AIEkipGorevKayit_' + $kimlik))
    $al = $false
    try { $al = $m.WaitOne($ZamanAsimiMs) } catch [Threading.AbandonedMutexException] { $al = $true }
    if ($al) { return $m }
    $m.Dispose()
    return $null
}
function Exit-TaskRecordLock($M) {
    if (-not $M) { return }
    try { $M.ReleaseMutex() } catch {}
    $M.Dispose()
}
# Görevin diskteki güncel kaydı: adım sürerken kullanıcı panelden / durum.ps1 ile değiştirmiş olabilir.
# Dosya o an yazılıyorsa kısa aralıklarla yeniden dener; okunamazsa $null döner (hata fırlatmaz).
function Gorev-Diskten([string]$Id) {
    if (-not $Id) { return $null }
    $yol = Join-Path (Gorev-Klasoru $Id) 'durum.json'
    for ($i = 0; $i -lt 5; $i++) {
        try {
            $g = Json-Oku $yol
            if ($g -and $g.PSObject.Properties['schemaVersion'] -and (Get-Command ConvertTo-LegacyRecord -ErrorAction SilentlyContinue)) { return (ConvertTo-LegacyRecord $g 'task') }
            return $g
        } catch { Start-Sleep -Milliseconds 200 }
    }
    return $null
}
# Adım sürerken görev iptal edildiyse ya da kullanıcı panoda başka aşamaya taşıdıysa süren ajan durdurulur, sonucu kullanılmaz
function Gorev-Iptal-mi([string]$Id) {
    $d = Gorev-Diskten $Id
    if (-not $d) { return $false }
    if ([string]$d.asama -eq 'iptal') { return $true }
    # Kullanıcı bu süreçteki paralel hattı durdurdu (komut.ps1 > Paralel-Durdur): süren ajan sonlandırılır, adım başarısız sayılmaz
    if ($script:ParalelGorev -and $Id -eq $script:ParalelGorev -and (Test-Path -LiteralPath (Join-Path (Gorev-Klasoru $Id) 'paralel-durdur'))) { return $true }
    return (Gorev-Elle-Tasindi-mi $d)
}
$script:AdimBaslangic = $null
function Gorev-Elle-Tasindi-mi($D) {
    if (-not $script:AdimBaslangic -or -not $D -or -not $D.elle_tasima) { return $false }
    try { return ([datetime][string]$D.elle_tasima.zaman -gt $script:AdimBaslangic) } catch { return $false }
}
# ---------------------------------------------------------------- görev kilidi
# Ana döngü (ekip.ps1 > Gorev-Ilerlet) ve paralel hatlar (paralel.ps1) bir işi yürütürken adlandırılmış mutex tutar; aynı işi iki
# süreç aynı anda yürütmez. Süreç ölürse kilit kendiliğinden bırakılır. Kilit aynı iş parçacığında yeniden alınabilir.
function Gorev-Kilit-Adi([string]$Id) { 'Local\AIEkipGorev' + (Kat-Soneki) + '_' + ($Id -replace '[^A-Za-z0-9-]', '_') }
function Gorev-Kilidi-Al([string]$Id) {
    $m = New-Object Threading.Mutex($false, (Gorev-Kilit-Adi $Id))
    $al = $false
    try { $al = $m.WaitOne(0) } catch [Threading.AbandonedMutexException] { $al = $true }
    if ($al) { return $m }
    $m.Dispose()
    return $null
}
function Gorev-Kilidi-Birak($M) {
    if (-not $M) { return }
    try { $M.ReleaseMutex() } catch {}
    $M.Dispose()
}
# Bu işi şu an başka bir süreç mi yürütüyor
function Gorev-Kilitli-mi([string]$Id) {
    $m = $null
    if (-not [Threading.Mutex]::TryOpenExisting((Gorev-Kilit-Adi $Id), [ref]$m)) { return $false }
    try {
        $al = $false
        try { $al = $m.WaitOne(0) } catch [Threading.AbandonedMutexException] { $al = $true }
        if ($al) { $m.ReleaseMutex(); return $false }
        return $true
    } finally { $m.Dispose() }
}
# All job records of the floor, in folder order. The main loop asks for this list about eight times per turn, so a record is read (and
# converted) again only when its file changed (time or size). What a caller gets:
#  * an open job: its own copy on every call, because the loop changes the object before it saves it;
#  * a closed job (JobListClosedStages): one shared object until its file changes. Read it only; before changing it, read it with
#    Gorev-Diskten. A failed save forgets the record (Gorev-Kaydet), so a change that did not reach the disk is never handed out.
# Never kept: a file written in the last JobListFreshSeconds seconds (two writes close together can have the same time and size) and
# a record that came from its .bak. A converted record is kept only for the dictionary object it was converted with.
$script:JobListCache = $null
$script:JobListClosedStages = @('tamam', 'iptal', 'reddedildi')
$script:JobListFreshSeconds = 3
function Gorevleri-Listele {
    if ($null -eq $script:JobListCache) { $script:JobListCache = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase) }
    $onbellek = $script:JobListCache
    $liste = New-Object 'System.Collections.Generic.List[object]'
    $gorulen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $simdi = [DateTime]::UtcNow
    $sozluk = $null; $sozlukBakildi = $false
    foreach ($d in (Get-ChildItem -LiteralPath $YolGorev -Directory -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $yol = Join-Path $d.FullName 'durum.json'
        [void]$gorulen.Add($yol)
        # Time and size are taken before the read: a write in between gives them another value, so the next call reads again
        $fi = [IO.FileInfo]::new($yol)
        $k = $null
        if ($fi.Exists -and $onbellek.TryGetValue($yol, [ref]$k) -and $k.zaman -eq $fi.LastWriteTimeUtc.Ticks -and $k.boyut -eq $fi.Length) {
            $gecerli = $true
            if ($k.donusen) {
                if (-not $sozlukBakildi) { $sozlukBakildi = $true; try { $sozluk = Get-RecordDictionary } catch { $sozluk = $null } }
                $gecerli = $null -ne $sozluk -and [object]::ReferenceEquals($k.sozluk, $sozluk)
            }
            if ($gecerli) {
                if ($null -ne $k.nesne) { $liste.Add($k.nesne) } else { $liste.Add((ConvertFrom-Json -InputObject $k.metin)) }
                continue
            }
        }
        [void]$onbellek.Remove($yol)
        $metin = ''; $g = $null; $tut = $false
        if ($fi.Exists) { $metin = Metin-Oku $yol }
        if ($metin.Trim()) { try { $g = $metin | ConvertFrom-Json; $tut = $true } catch { $g = $null; $tut = $false } }
        if (-not $g) { $g = Json-Oku $yol; $tut = $false }
        $donusen = $false
        if ($g -and $g.PSObject.Properties['schemaVersion'] -and (Get-Command ConvertTo-LegacyRecord -ErrorAction SilentlyContinue)) { $g = ConvertTo-LegacyRecord $g 'task'; $donusen = $true }
        if (-not $g) { continue }
        # Still schemaVersion after the conversion: the dictionary could not be read at that moment, so ask again next time
        if ($donusen -and $g.PSObject.Properties['schemaVersion']) { $tut = $false }
        if ($tut -and ($simdi - $fi.LastWriteTimeUtc).TotalSeconds -ge $script:JobListFreshSeconds) {
            $k = @{ zaman = $fi.LastWriteTimeUtc.Ticks; boyut = $fi.Length; donusen = $donusen; sozluk = $null; nesne = $null; metin = $metin }
            if ($donusen) {
                if (-not $sozlukBakildi) { $sozlukBakildi = $true; try { $sozluk = Get-RecordDictionary } catch { $sozluk = $null } }
                $k.sozluk = $sozluk
            }
            if ($script:JobListClosedStages -contains [string]$g.asama) { $k.nesne = $g; $k.metin = '' }
            elseif ($donusen) { $k.metin = $g | ConvertTo-Json -Depth 32 -Compress }   # 32: the depth the new-format writer keeps
            if (-not $donusen -or $null -ne $k.sozluk) { $onbellek[$yol] = $k }
        }
        $liste.Add($g)
    }
    if ($onbellek.Count -gt $gorulen.Count) { foreach ($yol in @($onbellek.Keys)) { if (-not $gorulen.Contains($yol)) { [void]$onbellek.Remove($yol) } } }
    return $liste.ToArray()
}
$script:AsamaAdlari = @{
    yeni = 'Sırada'; analiz = 'Gereksinimler netleşiyor'; kesif = 'Kod tabanı taranıyor'; plan = 'Planlanıyor'; gelistirme = 'Geliştiriliyor'
    kontrol = 'Kontrol ediliyor'; test = 'Test ediliyor'; denetim = 'Denetleniyor'; kabul = 'Engineering Manager onayında'; tamamla = 'Commit ediliyor'; tamam = 'Tamamlandı'
    takildi = 'Takıldı'; bekliyor_kullanici = 'Yanıtını bekliyor'; onay_bekliyor = 'Onayını bekliyor'; iptal = 'İptal'
    yardim = 'Engineering Managerʼda (yardım isteği)'; yardim_bekliyor = 'Ekipten yardım bekliyor'
    kat_bekliyor = 'Başka katta yapılıyor (Comms)'; canliya_al = 'Canlıya alınıyor'
    # Fikir hattı (tip = yaratici; yaratici.ps1)
    fikir = 'Fikir üretiliyor'; elestiri = 'Eleştiriliyor'; poc_plan = 'POC planlanıyor'; maliyet = 'Maliyet hesaplanıyor'
    karar = 'Karar bekliyor'; teslim = 'Teslim hazırlanıyor'; bekleme = 'Ana ofiste uygulanıyor'; puanlama = 'Puanlanıyor'; reddedildi = 'Reddedildi'
}
# Fikir hattı ajan adımlarının etiketleri (Ajan-Cagir -Etiket); panel bunları aşamaya eşler
$script:YaraticiEtiketler = @('fikirci', 'elestirmen', 'planlamaci', 'maliyet', 'karar-verici', 'teslim', 'puanlayici')
function Asama-Adi([string]$A) { if ($AsamaAdlari.ContainsKey($A)) { return $AsamaAdlari[$A] }; return $A }
# Görevin görünen durum adı (#0142): teslim kartı olan iş "Teslim edildi", kapatılan iş "Kapatıldı" (teslim.ps1 > Teslim-Durum-Etiketi);
# teslim.ps1 yüklü değilse aşama adı
function Asama-Etiketi($G) {
    if (-not $G) { return '' }
    $temel = Asama-Adi ([string]$G.asama)
    if (Get-Command Teslim-Durum-Etiketi -ErrorAction SilentlyContinue) { return (Teslim-Durum-Etiketi $G $temel $false) }
    return $temel
}
# Sade dil (#0136): kullanıcıya giden kart / bildirim metinlerinde geçmemesi gereken iç terimler. Kelime sınırıyla, büyük / küçük harf
# duyarsız aranır ("tur" yakalanır, "turuncu" yakalanmaz). Kart ve yeni bildirim metinleri testlerde buna karşı denetlenir.
$script:YasakTerimler = @('tur', 'DoD', 'Definition of Done', 'yardım kararı', 'ek inceleme', 'KARAR:', 'bekliyor_kullanici', 'onay_bekliyor',
    'canliya_al', 'kat_bekliyor', 'yardim_bekliyor', 'soru_donus_asama', 'cozum_durumu', 'onay_iste')
function Kullanici-Metni-Temiz([string]$Metin) {
    if (-not $Metin) { return $true }
    foreach ($t in $script:YasakTerimler) {
        $desen = '(?<![\p{L}\p{N}_])' + [regex]::Escape($t) + '(?![\p{L}\p{N}_])'
        if ([regex]::IsMatch($Metin, $desen, [Text.RegularExpressions.RegexOptions]'IgnoreCase, CultureInvariant')) { return $false }
    }
    return $true
}
. (Join-Path $PSScriptRoot 'ajan-manifesti.ps1')
# E01b · TR/EN metin servisi (Get-OfficeText; panel de yükler). Dosya yoksa ya da yüklenemezse motor çalışmaya devam eder,
# Ajan-Cagir yalnız servis varken çıktı dili satırını ekler. Dosya varken yüklenemezse günlüğe UYARI yazılır (E01b B4); yoksa sessiz.
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'claude-share.ps1')) { . (Join-Path $PSScriptRoot 'claude-share.ps1') }
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'office-text.ps1')) {
    try { . (Join-Path $PSScriptRoot 'office-text.ps1') }
    catch { try { Gunluk ('office-text.ps1 yüklenemedi: ' + $_.Exception.Message) 'UYARI' } catch { } }
}
# E05a · record compatibility boundary (record-compat.ps1): legacy TR / canonical EN records, schemaVersion 2 writer behind
# ayarlar.json > recordSchemaVersion. Missing file: legacy behaviour; load failure is logged and the engine keeps running.
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'record-compat.ps1')) {
    try { . (Join-Path $PSScriptRoot 'record-compat.ps1') }
    catch { try { Gunluk ('record-compat.ps1 could not be loaded: ' + $_.Exception.Message) 'UYARI' } catch { } }
}
# E05b · record consumers (record-consumer.ps1): Read-RecordView (the config / record readers above), response shape, the three
# per-consumer checks and the atomic role model. Builds on record-compat.ps1; a load failure is logged.
try { . (Join-Path $PSScriptRoot 'record-consumer.ps1') }
catch { throw 'RecordBoundaryUnavailable' }
# E03: recovery text for a new-code/old-catalogue deployment. Values match lang/en.json;
# the ordinary lookup still goes through Get-OfficeText, including its masked miss counter.
# No file I/O is performed at module load time.
$script:OfficeTextE03Fallback = @{
    'cli.mail.imapFailed' = 'IMAP could not be read (code {CODE}): {DETAIL}'
    'cli.mail.notConfigured' = 'The e-mail account is not set up (eposta-kur.ps1).'
    'cli.mail.pythonMissing' = 'Python was not found.'
    'cli.mailSetup.failed' = 'Sign-in FAILED: {ERROR}'
    'cli.mailSetup.failedHint' = 'Check the app password and that 2-Step Verification is on.'
    'cli.mailSetup.intro' = 'AI Ekip e-mail setup (Gmail). An app password is needed; details are at the top of this file.'
    'cli.mailSetup.invalidAddress' = 'Not a valid e-mail address: {ADDRESS}'
    'cli.mailSetup.passwordShort' = 'The password looks too short.'
    'cli.mailSetup.promptAddress' = 'Your Gmail address'
    'cli.mailSetup.promptPassword' = 'App password (not shown on screen)'
    'cli.mailSetup.ready' = 'The communications employee can now read and send e-mail.'
    'cli.mailSetup.removed' = 'The saved e-mail account was removed. (Do not forget to revoke the app password in your Google account too.)'
    'cli.mailSetup.saved' = 'Saved: {PATH} (password encrypted with DPAPI)'
    'cli.mailSetup.succeeded' = 'Sign-in succeeded. Subjects of the last {COUNT} messages in the inbox:'
    'cli.mailSetup.trying' = 'Trying to sign in…'
    'cli.projectRegistered' = 'New project registered: {NAME} ({FOLDER}). You can add test/build commands to projeler.json > dogrulama.'
    'cli.status.columnBranch' = 'Branch'
    'cli.status.columnNo' = 'No'
    'cli.status.columnNote' = 'Note'
    'cli.status.columnRound' = 'Round'
    'cli.status.columnStatus' = 'Status'
    'cli.status.commandNextStep' = 'The job is running right now; the command applies from the next step.'
    'cli.status.deployQueued' = 'Will be deployed: {ID}'
    'cli.status.limitLocksRemoved' = 'Removed limit locks: {LOCKS}'
    'cli.status.locksCleared' ='Tool locks removed; the team tries all tools again at the next step.'
    'cli.status.loopLine' = 'Loop    : {LOOP}'
    'cli.status.loopNotRunning' = 'not running'
    'cli.status.loopState' = '{STATE} ({MINUTES} min ago, PID {PID}{MISSING})'
    'cli.status.movedUp' = 'Moved up in the queue ({REASON}); the main loop moves to this job at the next step.'
    'cli.status.noLimitStopped' = 'No job is stopped by a limit.'
    'cli.status.noPendingDeploy' = 'This task has no change waiting to be deployed.'
    'cli.status.noTasks' = 'No tasks yet. To add one: .\gorev-ekle.ps1 -Proje <name|folder> -Baslik "..." -Aciklama "..."'
    'cli.status.parallelStarted' = 'Parallel line started (PID {PID}): the job moves on without waiting for the main queue.'
    'cli.status.paused' = 'Team paused (it waits after the running step finishes).'
    'cli.status.pausedLine' = 'STATUS  : PAUSED (resume with durum.ps1 -Surdur)'
    'cli.status.processMissing' = ', no process'
    'cli.status.quotaAttemptsReturned' = '({RETURNED} attempts returned, attempt {ATTEMPT}/{MAX})'
    'cli.status.quotaReset' = '{TOOL} daily allowance reset: {USED} calls had been made today, now 0/{LIMIT}.'
    'cli.status.quotaResuming' = 'Resuming: #{ID} {TITLE} ({STAGE})'
    'cli.status.quotaRetrying' = 'Will retry without waiting: #{ID} {TITLE}{NOTE}'
    'cli.status.quotaUnlimited' = 'unlimited'
    'cli.status.reportLine' = 'Report  : {PATH}'
    'cli.status.restrictionLine' = 'Limit   : {TOOL} -> {REASON} (until {UNTIL})'
    'cli.status.resumed' = 'Team resumed.'
    'cli.status.reviewRequested' = 'CTO review requested: it runs when the office is free (no job in the queue).'
    'cli.status.rolledBack' = 'Rolled back: {ID}'
    'cli.status.taskCancelled' = 'Task {ID} cancelled. The branch ({BRANCH}) and the working folder stay in place.'
    'cli.status.taskMoved' = 'Task moved: {SUMMARY}'
    'cli.status.taskResuming' = 'Task {ID} is resuming: {STAGE} (round {ROUND}/{MAX})'
    'cli.status.teamLine' = 'Team    : {TEAM}'
    'cli.status.todayLine' = 'Today   : {DONE} completed, {STUCK} stuck | Claude {CLAUDE}/{CLAUDE_LIMIT}, Codex {CODEX}/{CODEX_LIMIT} calls'
    'cli.unknownTarget' = 'Warning: target not defined in ayarlar.json: {TARGETS} (added anyway)'
    'delivery.card.branch' = 'Branch: {BRANCH}'
    'delivery.card.commit' = 'Commit: {COMMIT}'
    'delivery.card.defaultProduced' = '{TITLE}: job completed.'
    'delivery.card.deliveryFolder' = 'Delivery folder: {PATH}'
    'delivery.card.mainFiles' = 'Main files:'
    'delivery.card.mergeHint' = 'You can merge the branch into main with the Merge button.'
    'delivery.card.moreFiles' = '... and {COUNT} more files'
    'delivery.card.none' = 'None'
    'delivery.card.outputFolder' = 'Output folder: {PATH}'
    'delivery.card.projectFolder' = 'Project folder: {PATH}'
    'delivery.card.taskRecord' = 'Task record: {PATH}'
    'delivery.card.title' = 'Delivery: #{NO} {TITLE}'
    'delivery.card.workFolder' = 'Working folder: {PATH}'
    'delivery.index.heading' = 'Deliveries'
    'delivery.index.intro' = 'Delivery folders of finished jobs; the newest job is at the top. Each folder holds TESLIM.md and a copy of the main outputs.'
    'delivery.section.expected' = 'What you need to do'
    'delivery.section.howToOpen' = 'How to open'
    'delivery.section.location' = 'Where'
    'delivery.section.produced' = 'What was produced'
    'delivery.section.remaining' = 'Remaining / known issues'
    'notify.approvalPending.body' = '#{NO}: {QUESTION} Reply from the Pending box in the panel.'
    'notify.approvalPending.title' = 'Waiting for your approval: {TITLE}'
    'notify.claudeLimit.body' = 'Claude is resting until {TIME}; Codex has taken over the work.'
    'notify.claudeLimit.title' = 'Claude limit reached'
    'notify.claudeLogin.body' = 'The background Claude CLI session is invalid. Run "claude auth login" in a terminal. Until then, Codex is doing Claude''s work.'
    'notify.claudeLogin.stopped' = 'The background Claude CLI session is invalid and Codex is closed until {TIME}, so the office cannot work right now. Run "claude auth login" in a terminal; the work goes on by itself within 30 minutes.'
    'notify.claudeLogin.title' = 'Claude sign-in required'
    'notify.claudeModelUnavailable.body' = 'The Claude CLI cannot run this model; it will be skipped for 6 hours. You may need to update the CLI (claude update). Details: {DETAIL}'
    'notify.claudeModelUnavailable.title' = 'Claude model unavailable: {MODEL}'
    'notify.codexLogin.body' = 'The Codex/ChatGPT session looks invalid. Open the Codex app and sign in.'
    'notify.codexLogin.title' = 'Codex sign-in required'
    'notify.consultantDone.branchNote' = 'Branch: {BRANCH} ({COMMIT}); you can review and merge it.'
    'notify.consultantDone.fileNote' = '{COUNT} files; see the Outputs tab in the panel.'
    'notify.consultantDone.noCodeChange' = 'No code changes.'
    'notify.consultantDone.title' = 'Outsource Consultant finished: {TITLE}'
    'notify.consultantQuestion.body' = '#{NO}: reply from the Question tab in the panel; the job continues where it left off.'
    'notify.consultantQuestion.title' = 'Outsource Consultant has a question: {TITLE}'
    'notify.ctoReview.defaultBody' = 'The report is in the office panel (Management section).'
    'notify.ctoReview.proposals' = '{COUNT} job proposals are waiting for your approval.'
    'notify.ctoReview.title' = 'CTO review ready'
    'notify.deliveryAttachment.branch' = 'Branch: {BRANCH}'
    'notify.deliveryAttachment.folder' = 'Delivery: {PATH}'
    'notify.deployApproval.body' = '#{NO}: the change is ready; your approval is needed to deploy it to the live office. Reply from the Pending box in the panel.'
    'notify.deployed.awaitingApproval' = 'Your approval is needed for the next step.'
    'notify.deployed.body' = '#{NO}: {COUNT} files were applied to the office and verified. To roll back, use the panel or durum.ps1 -GeriAl {NO}'
    'notify.deployed.cardMissing' = 'The job is stuck because the delivery card is incomplete.'
    'notify.deployed.title' = 'Deployed: {TITLE}'
    'notify.deployRolledBack.title' = 'Deployment rolled back: {TITLE}'
    'notify.floorCompleted.title' = 'Completed (on another floor): {TITLE}'
    'notify.floorHandoff.body' = '#{NO} {TITLE} → {FLOOR} ({AREA})'
    'notify.floorHandoff.title' = 'Between floors: a job went to the {FLOOR} floor'
    'notify.helpCancelled.body' = '#{NO}: help job #{HELP_NO} was cancelled; the job is still stuck. You can resume it with "Continue" in the panel.'
    'notify.incidentActive.body' = '#{NO} was stuck: {DIAGNOSIS} #{HELP_NO} was opened for {ROLE}; the job continues on its own when it finishes.'
    'notify.incidentActive.title' = 'Incident Manager is on it: {TITLE}'
    'notify.incidentFailed.body' = '#{NO}: {REASON} Incident Manager could not investigate it either. To continue, press "Continue" in the panel.'
    'notify.incidentTransferred.body' = '#{NO}: handed over to the {TEAM} team. {DIAGNOSIS}'
    'notify.incidentTransferred.teamInfrastructure' = 'infrastructure'
    'notify.incidentTransferred.teamSpecialist' = 'specialist'
    'notify.incidentTransferred.title' = 'Incident Manager handed the job over: {TITLE}'
    'notify.jobCompleted.fileNote' = '{COUNT} files; see the Outputs tab in the office panel.'
    'notify.jobCompleted.title' = 'Job completed: {TITLE}'
    'notify.jobWaits.body' = '#{ID} waits until {TIME} and goes on by itself. Reason: {REASON}'
    'notify.jobWaits.title' = 'No AI tool is open: {TITLE}'
    'notify.loopError.body' = 'The loop failed {COUNT} times in a row: {MESSAGE}'
    'notify.loopError.title' = '{OFFICE} is failing'
    'notify.managerHelpQuestion.body' = '#{NO}: {QUESTION} Reply from the panel; the job continues where it left off.'
    'notify.managerQuestion.body' = '#{NO}: the team needs information from you to continue. Reply from the Pending box in the panel; the team continues on its own.'
    'notify.managerQuestion.title' = 'Engineering Manager has a question: {TITLE}'
    'notify.modelsUpdated.body' = '{CHANGES}. The new models are used from the next step.'
    'notify.modelsUpdated.title' = 'Employee models updated'
    'notify.newHire.body' = '{INTRO} (hired by HR, #{NO})'
    'notify.newHire.title' = 'A new employee joined the team: {NAME}'
    'notify.numberedText' = '#{NO}: {TEXT}'
    'notify.officeStarted.body' = '{COUNT} tasks in the queue. Team: {TEAM}'
    'notify.officeStarted.title' = '{OFFICE} started work'
    'notify.pocApproved.body' = '#{NO}: the delivery package is ready (local delivery); add the implementation output with sonuc-ekle.ps1.'
    'notify.pocApproved.title' = 'POC approved: {TITLE}'
    'notify.pocCompleted.body' = '#{NO}: {SCORE}/10'
    'notify.pocCompleted.title' = 'POC completed: {TITLE}'
    'notify.pocMainStuck.body' = '#{NO} (AI Office #{MAIN_NO}) is stuck; scoring starts on its own once it is resolved there.'
    'notify.pocMainStuck.title' = 'Stuck in AI Office: {TITLE}'
    'notify.pocRejected.title' = 'POC rejected: {TITLE}'
    'notify.pocSent.body' = '#{NO} was approved; it is queued as AI Office task #{MAIN_NO}.'
    'notify.pocSent.title' = 'POC sent to AI Office: {TITLE}'
    'notify.productQuestion.body' = '#{NO}: the team has a question before starting. Reply from the Pending box in the panel; the team continues on its own.'
    'notify.productQuestion.title' = 'Product Manager has a question: {TITLE}'
    'notify.programAdvance.actionContinue' = 'Fix the cause, then approve continuing on the programme card in the Pending box.'
    'notify.programAdvance.actionFile' = 'Correct the file, then approve continuing on the programme card in the Pending box.'
    'notify.programAdvance.actionMerge' = 'Fix the cause and retry Merge on that job in the panel; once it is merged, the programme goes on by itself.'
    'notify.programAdvance.actionStuck' = 'Open that job in the panel and press "Continue"; when it finishes, the programme goes on by itself.'
    'notify.programAdvance.cardClose' = 'The card closes and the programme stays stopped; it goes on after a new programme job, given by hand, has finished.'
    'notify.programAdvance.cardContinue' = 'The programme is looked at again; if nothing blocks it, the next job opens. This gives no other approval.'
    'notify.programAdvance.cardLater' = 'The card stays in the list and the programme keeps waiting.'
    'notify.programAdvance.cardReply' = 'Your note is added to the record of this job and the programme goes on; the text of the next job does not change.'
    'notify.programAdvance.finishedBody' = 'Every stage has passed its check. No new job is opened; there is nothing you need to do.'
    'notify.programAdvance.finishedTitle' = 'Programme finished: {PROGRAMME}'
    'notify.programAdvance.reasonCancelled' = 'The last job (#{NO}) was cancelled or closed.'
    'notify.programAdvance.reasonFailedThree' = 'The same stage has failed its check at least three times in a row. If you approve, one more correction job opens.'
    'notify.programAdvance.reasonFileContradiction' = 'The stage marks in PROGRAM.md contradict each other.'
    'notify.programAdvance.reasonFileMissing' = 'PROGRAM.md was not found or could not be read.'
    'notify.programAdvance.reasonFileStages' = 'The stage lines in PROGRAM.md are not in the expected form.'
    'notify.programAdvance.reasonFileTexts' = 'A fixed title or text in PROGRAM.md is missing or not in the expected form.'
    'notify.programAdvance.reasonNotMerged' = 'The branch of the last job (#{NO}) could not be merged into the main branch.'
    'notify.programAdvance.reasonOpenFailed' = 'The next job could not be opened in three attempts.'
    'notify.programAdvance.reasonStuck' = 'The last job (#{NO}) is stuck and was left to you to decide.'
    'notify.programAdvance.reasonUnchanged' = 'The last job (#{NO}) ended without changing the lines of the stage; an approval may be missing, or a rule may not have allowed a start.'
    'notify.programAdvance.stageUnknown' = 'stage not readable'
    'notify.programAdvance.stoppedBody' = '{STAGE}: {REASON} {ACTION}'
    'notify.programAdvance.stoppedTitle' = 'Programme stopped: {PROGRAMME}'
    'notify.requestCompleted.body' = '{SUMMARY} ({ROUNDS} rounds)'
    'notify.requestCompleted.title' = 'Request completed: {TITLE}'
    'notify.stuckNeedsYou.body' = '#{NO}: {TEXT} When you have done it, press "Continue" in the panel.'
    'notify.stuckNeedsYou.title' = 'A stuck job is waiting for you: {TITLE}'
    'notify.stuckResumed.body' = '#{NO}: help job #{HELP_NO} finished ({SUMMARY}). The job continues where it left off.'
    'notify.stuckResumed.title' = 'Stuck job is running again: {TITLE}'
    'notify.summary.title' = '{OFFICE} summary'
    'notify.taskCompleted.alreadyMerged' = 'The change was already in {BRANCH}.'
    'notify.taskCompleted.defaultSummary' = 'The change is ready.'
    'notify.taskCompleted.mergeError' = 'The merge stopped on an unexpected error: {ERROR}'
    'notify.taskCompleted.mergeHint' = 'You can merge it into main with Merge in the panel.'
    'notify.taskCompleted.merged' = 'The change is in {BRANCH}; {PASSED}/{TOTAL} tests passed.'
    'notify.taskCompleted.notMerged' = 'Not merged: {REASON} After fixing the cause, you can retry with Merge in the panel.'
    'notify.taskCompleted.title' = 'Task completed: {TITLE}'
    'notify.taskStuck.body' = '#{ID}: {REASON} To continue, press "Continue" in the panel or run durum.ps1 -Devam {ID}'
    'notify.taskStuck.title' = 'Task stuck: {TITLE}'
    'notify.watchdogRestart.body' = 'The loop had not responded for {MINUTES} minutes; the watchdog restarted it.'
    'notify.watchdogRestart.title' = '{OFFICE} restarted'
    'report.floor.fallbackHeading' = 'Result from the {FLOOR} floor'
    'report.html.claudeCalls' = 'Claude calls (today)'
    'report.html.codexCalls' = 'Codex calls (today)'
    'report.html.colBranch' = 'Branch'
    'report.html.colLastEvent' = 'Last event'
    'report.html.colNo' = 'No'
    'report.html.colProject' = 'Project'
    'report.html.colRound' = 'Round'
    'report.html.colStatus' = 'Status'
    'report.html.colTask' = 'Task'
    'report.html.colTeam' = 'Engineering Manager / Full-Stack Developer / Code Reviewer'
    'report.html.doneToday' = 'Completed today'
    'report.html.folder' = 'Folder: {FOLDER}'
    'report.html.heartbeat' = '{STATE} ({MINUTES} min ago, PID {PID})'
    'report.html.heartbeatTask' = 'task {TASK}: {STEP}'
    'report.html.heartbeatUnknown' = 'unknown'
    'report.html.lastUpdate' = 'Last updated: {TIME}'
    'report.html.lockUntil' = 'until {UNTIL}'
    'report.html.loop' = 'Loop: {LOOP}'
    'report.html.noLocks' = 'None - all tools are available'
    'report.html.noNotifications' = 'No notifications yet'
    'report.html.noTasks' = 'No tasks yet. To add a task: gorev-ekle.ps1'
    'report.html.recentNotifications' = 'Recent notifications'
    'report.html.restrictedTools' = 'Restricted tools'
    'report.html.rollingView' = 'Rolling view: this page is rewritten after every step. Permanent summaries are kept in summary-*.md files.'
    'report.html.statusHint' = 'Status: durum.ps1'
    'report.html.stopHint' = 'To stop, put an empty file named DURDUR in the folder'
    'report.html.stuckToday' = 'Stuck today'
    'report.html.tasks' = 'Tasks'
    'report.summary.done' = 'Completed: #{ID} {TITLE} -> branch {BRANCH} ({COMMIT}). {SUMMARY}'
    'report.summary.heading' = 'Summary - {TIME}'
    'report.summary.queued' = 'Queued: #{ID} {TITLE}'
    'report.summary.running' = 'In progress: #{ID} {TITLE} [{STAGE}, round {ROUND}]'
    'report.summary.short' = 'Today {DONE} tasks were completed, {RUNNING} are in progress, {QUEUED} are queued and {WAITING} are waiting for you. Calls: Claude {CLAUDE}, Codex {CODEX}.'
    'report.summary.waiting' = 'Waiting for you: #{ID} {TITLE} [{STAGE}] {ERROR}'
    'task.floorHandover.acceptancePlaceholder' = '(not specified; {LEAD} should set testable criteria in the plan)'
    'task.floorHandover.notesNote' = '(This job came from another floor through Comms. If {LEAD} asks a question, write your answers here and save the file.)'
    'task.section.acceptance' = 'Acceptance criteria'
    'task.section.description' = 'Description'
    'task.section.goal' = 'Goal'
    'task.section.notes' = 'Notes and answers'
}
# E03b: optional -Language (4th argument) renders in a given language, e.g. the receiving floor's language on a handover
# (iletisim.ps1 > Kat-Gorevi-Ac). Empty = the floor's active language, as before.
$script:OfficeTextOrLegacy = {
    param([string]$Key, [string]$Legacy, [hashtable]$Values = $null, [string]$Language = '')
    $metin = ''
    if ($Key -and (Get-Command Get-OfficeText -CommandType Function -ErrorAction SilentlyContinue)) {
        # Render values here: a COUNT key shadows Hashtable.Count in the shared service.
        try { $metin = [string](Get-OfficeText -Key $Key -Language $Language) } catch { $metin = '' }
        if ($metin -ceq $Key) { $metin = '' }
    }
    if (-not $metin) {
        if ($script:OfficeTextE03Fallback.ContainsKey($Key)) { $metin = [string]$script:OfficeTextE03Fallback[$Key] }
        else { $metin = [string]$Legacy }
    }
    if ($null -ne $Values -and $Values.get_Count() -gt 0) {
        $verilen = $Values
        $degistir = [Text.RegularExpressions.MatchEvaluator]{
            param($m)
            $ad = $m.Groups[1].Value
            if ($verilen.ContainsKey($ad)) { return [string]$verilen[$ad] }
            return $m.Value
        }.GetNewClosure()
        $metin = [regex]::Replace($metin, '\{([A-Za-z_][A-Za-z0-9_]*)\}', $degistir)
    }
    return $metin
}
# E03b: localized stage name for summaries and the status command. Stored stage values (g.asama) do not change; the visible name
# comes from stage.<canonical EN value> (02-sozluk.json > asama-degeri; same map as panel.html ASAMA_DEGERI). Unknown value, missing
# service or missing key: the legacy name (Asama-Adi), never the raw key. Asama-Adi itself is unchanged (stored records, old tests).
$script:OfficeStageValue = @{
    yeni = 'new'; analiz = 'analysis'; kesif = 'discovery'; plan = 'plan'; gelistirme = 'development'; kontrol = 'checks'; test = 'test'; denetim = 'review'
    kabul = 'acceptance'; tamamla = 'finalize'; tamam = 'done'; takildi = 'stuck'; bekliyor_kullanici = 'awaiting_user'; onay_bekliyor = 'awaiting_approval'; iptal = 'cancelled'
    yardim = 'help'; yardim_bekliyor = 'awaiting_help'; kat_bekliyor = 'awaiting_floor'; fikir = 'ideation'; elestiri = 'critique'; poc_plan = 'poc_plan'; maliyet = 'costing'
    karar = 'decision'; teslim = 'delivery'; bekleme = 'awaiting_main_office'; puanlama = 'scoring'; reddedildi = 'rejected'; canliya_al = 'deploy'
}
$script:OfficeStageName = {
    param([string]$Stage, [string]$Language = '')
    $eski = [string]$Stage
    try { $eski = [string](Asama-Adi $Stage) } catch { $eski = [string]$Stage }
    if (-not $Stage -or -not $script:OfficeStageValue.ContainsKey($Stage)) { return $eski }
    if (-not (Get-Command Get-OfficeText -CommandType Function -ErrorAction SilentlyContinue)) { return $eski }
    $anahtar = 'stage.' + $script:OfficeStageValue[$Stage]
    $lider = 'Engineering Manager'
    try { if (Get-Command Calisan-Adi -ErrorAction SilentlyContinue) { $la = [string](Calisan-Adi 'lider'); if ($la -and $la -cne 'lider') { $lider = $la } } } catch { }
    $metin = ''
    try { $metin = [string](Get-OfficeText -Key $anahtar -Values @{ LEAD = $lider } -Language $Language) } catch { $metin = '' }
    if (-not $metin -or $metin -ceq $anahtar) { return $eski }
    return $metin
}
# E03b: named transport seam. Production: $script:OfficeTransport / $script:OfficeMailTransport are $null and the real
# Invoke-RestMethod / SmtpClient run with exactly the same arguments as before. Tests set them to an explicitly named fake
# transport scriptblock (no global Invoke-RestMethod shadow). HTTP: the fake receives the request hashtable (Method, Uri, Body,
# ContentType, TimeoutSec) and its return value is used as the response. Mail: see posta.ps1 > Posta-Gonder.
$script:OfficeTransport = $null
$script:OfficeMailTransport = $null
$script:OfficeHttpRequest = {
    param([hashtable]$Request)
    if ($script:OfficeTransport -is [scriptblock]) { return (& $script:OfficeTransport $Request) }
    return (Invoke-RestMethod @Request -UseBasicParsing)
}
