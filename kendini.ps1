<#
kendini.ps1 - Ofisin kendi kendini geliştirmesi. ekip.ps1 dot-source eder. Yalnızca fonksiyon tanımları ve $script: betik blokları.

Yol (ayna + denetimli canlıya alma):
  * Ofisin kodu (bütün katlar: motor, panel, istemler, testler, katların istem / bilgi / araçları) bir AYNA git deposunda tutulur
    (varsayılan: ofis klasörünün yanında "ai-ekip-kaynak"). Canlı klasör git değildir; ayna canlının kopyasıdır.
  * Ayna projeler.json'da "ai-ekip-ofis" adıyla (kendi: true) kayıtlıdır. Ofisle ilgili işleri Engineering Manager bu projeye verir;
    ekip olağan yazılım akışıyla çalışır: görev dalı ekip/<no>, çalışma ağacı calisma\<no> (canlıya dokunulmaz), kontrol aşamasında
    testler kum havuzlarında koşar, QA / Code Reviewer / onay kapısı.
  * Görev başlamadan ayna canlıyla eşitlenir (Ofis-Kaynagi-Esitle): kullanıcının ya da başka bir yolun canlıda yaptığı değişiklik
    önce aynaya commit edilir, iş güncel kod üzerinde yapılır.
  * Commit'ten sonra aşama "canliya_al" (Adim-CanliyaAl): dal aynanın main'ine birleştirilir; değişen dosyalar (yalnızca canlıya alma
    kapsamı: ayarlar / kadro / projeler JSON'ları hariç, onlar çalışırken değişir) yedeklenip canlıya kopyalanır; doğrulama: bütün
    betikler ayrıştırılır, her kat ayrı süreçte yüklenir, panel değiştiyse sunucu yeniden başlatılıp yanıt ve sayfa betikleri denetlenir.
    Doğrulama geçmezse canlı yedekten geri yüklenir, ayna eski haline döner, görev takılır. Döngü yeni kodu bir sonraki turda yükler.
  * Güvenlik ağı: canlıya almadan sonraki 60 dakika içinde döngü üst üste 3 kez hata verirse son canlıya alma kendiliğinden geri alınır.
    Kullanıcı son canlıya almayı panelden ya da durum.ps1 -GeriAl <no> ile geri alabilir.
Ayar: ayarlar.json > kendini_gelistirme { etkin, otomatik, kaynak_deposu, proje_adi, dogrulama }.
#>

function Kendini-Ayari {
    $s = [ordered]@{ etkin = $false; otomatik = $false; kaynak_deposu = ''; proje_adi = 'ai-ekip-ofis'; guvenlik_agi_dk = 60
        dogrulama = @('powershell -NoProfile -ExecutionPolicy Bypass -File testler\ofis-duman.test.ps1', 'powershell -NoProfile -ExecutionPolicy Bypass -File testler\katlar.test.ps1',
            'powershell -NoProfile -ExecutionPolicy Bypass -File testler\planlama-katmani.test.ps1', 'powershell -NoProfile -ExecutionPolicy Bypass -File testler\yardimlasma.test.ps1') }
    if ($Ayar -and $Ayar.kendini_gelistirme) { foreach ($p in $Ayar.kendini_gelistirme.PSObject.Properties) { if ($s.Contains($p.Name) -and $null -ne $p.Value) { $s[$p.Name] = $p.Value } } }
    if (-not ([string]$s.kaynak_deposu).Trim()) { $s.kaynak_deposu = Join-Path (Split-Path -Parent $KodKok) ((Split-Path -Leaf $KodKok) + '-kaynak') }
    return [pscustomobject]$s
}
function Kendi-Projesi-mi($G) {
    if (-not $G -or -not $G.proje) { return $false }
    $p = Proje-Bul ([string]$G.proje)
    return [bool]($p -and $p.kendi)
}

# ---------------------------------------------------------------- kapsam
# Aynada tutulan dosyalar (testler ayarlara da ihtiyaç duyduğu için JSON'lar dahil) ve canlıya alınanlar (JSON'lar hariç)
$script:AynaJsonlari = @('ayarlar.json', 'kadro.json', 'projeler.json')
# Gizli katlar (katlar.json > gizli: true) aynaya ve kendini geliştirme kapsamına girmez
function Gizli-Kat-Klasorleri([string]$Taban) {
    $l = @()
    $okunan = 0; $katKlasoru = $false
    foreach ($kk in @(@($Taban, $KodKok) | Where-Object { $_ } | Select-Object -Unique)) {
        if ([IO.Directory]::Exists((Join-Path $kk 'katlar'))) { $katKlasoru = $true }
        $ky = Join-Path $kk 'katlar.json'
        if (-not [IO.File]::Exists($ky)) { continue }
        # E05b: through the record boundary, so a canonical katlar.json still yields the protected-floor list. Without the boundary
        # (an older ortak.ps1 mid-deployment) the plain read accepts only the legacy shape (katlar array).
        # Privacy fail closed: an existing registry that cannot be read, parsed or normalised stops the caller (deployment / mirror
        # sync); it never becomes an empty list. The message names no floor and no path.
        $kj = $null
        try {
            if (Get-Command Read-RecordView -CommandType Function -ErrorAction SilentlyContinue) { $kj = Read-RecordView $ky 'floor' }
            else { $kj = [IO.File]::ReadAllText($ky, $Utf8).TrimStart([char]0xFEFF) | ConvertFrom-Json }
        } catch { $kj = $null }
        if (-not ($kj -is [Management.Automation.PSCustomObject]) -or -not $kj.PSObject.Properties['katlar']) {
            throw 'Korunan kat listesi okunamadı (katlar.json bozuk, okunamıyor ya da tanınmayan biçimde); işlem durduruldu, aynaya bir şey kopyalanmadı.'
        }
        $okunan++
        foreach ($x in @($kj.katlar)) { if ($x -and $x.gizli) { $l += [string]$x.id; if ([string]$x.kok) { $l += (Split-Path -Leaf ([string]$x.kok)) } } }
    }
    # Floor folders exist but no registry was read anywhere: the protected-floor list is unknown, so stop as well.
    if (-not $okunan -and $katKlasoru) { throw 'Korunan kat listesi okunamadı (katlar.json yok); işlem durduruldu, aynaya bir şey kopyalanmadı.' }
    return @($l | Where-Object { $_ } | Select-Object -Unique)
}
function Kapsam-Dosyalari([string]$Taban) {
    $l = New-Object Collections.Generic.List[string]
    if (-not (Test-Path -LiteralPath $Taban)) { return , $l }
    $ekle = { param($klasor, $desen, $alt)
        $k = $Taban; if ($klasor) { $k = Join-Path $Taban $klasor }
        if (-not (Test-Path -LiteralPath $k)) { return }
        $ff = @(Get-ChildItem -LiteralPath $k -File -Filter $desen -Recurse:$alt -ErrorAction SilentlyContinue)
        foreach ($f in $ff) {
            $g = $f.FullName.Substring($Taban.TrimEnd('\').Length + 1)
            if ($g -match '(^|\\)(__pycache__|node_modules|\.venv[^\\]*)(\\|$)' -or $f.Name -match '\.(bak|tmp|pyc|log)$') { continue }
            $l.Add($g)
        }
    }
    foreach ($d in @(@('', '*.ps1', $false), @('', 'katlar.json', $false), @('', 'README.md', $false), @('ofis', '*.ps1', $false), @('ofis', '*.html', $false),
            @('istemler', '*.md', $true), @('testler', '*.ps1', $false), @('araclar', '*.ps1', $true), @('araclar', '*.py', $true), @('danisman', 'CLAUDE.md', $false))) { & $ekle $d[0] $d[1] $d[2] }
    # İngilizce geçiş (E01a) dar izin listesi: yalnız lang\en.json, lang\tr.json ve programlar\ingilizce-gecis\plan\ altındaki
    # .md / .json / .txt / .py dosyaları. PROGRAM.md (canlıdaki kutular tek kaynak), başka programlar ve çalışma kanıtları kapsam dışı.
    foreach ($d in @(@('lang', 'en.json', $false), @('lang', 'tr.json', $false))) { & $ekle $d[0] $d[1] $d[2] }
    $planKlasoru = 'programlar\ingilizce-gecis\plan'
    if (Test-Path -LiteralPath (Join-Path $Taban $planKlasoru)) {
        $ilk = $l.Count
        foreach ($uz in @('*.md', '*.json', '*.txt', '*.py')) { & $ekle $planKlasoru $uz $true }
        # Gizli kat belirteci (kimlik ya da klasör adı) adında ya da içeriğinde geçen plan dosyası aynaya alınmaz; uzantı süzgeci de
        # kesinleşir (Windows'un 3 harfli uzantı eşleşmesi *.txt ile .txtx gibi adları da getirebilir)
        $gizliIz = @(Gizli-Kat-Klasorleri $Taban | Where-Object { ([string]$_).Length -ge 3 })
        for ($i = $l.Count - 1; $i -ge $ilk; $i--) {
            if ($l[$i] -notmatch '\.(md|json|txt|py)$') { $l.RemoveAt($i); continue }
            if (-not $gizliIz.Count) { continue }
            $icerik = $null
            try { $icerik = $l[$i] + "`n" + [IO.File]::ReadAllText((Join-Path $Taban $l[$i]), $Utf8) } catch { $l.RemoveAt($i); continue }
            foreach ($b in $gizliIz) { if ($icerik.IndexOf([string]$b, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $l.RemoveAt($i); break } }
        }
    }
    foreach ($j in $AynaJsonlari) { if (Test-Path -LiteralPath (Join-Path $Taban $j)) { $l.Add($j) } }
    $katlar = Join-Path $Taban 'katlar'
    if (Test-Path -LiteralPath $katlar) {
        $gizli = @(Gizli-Kat-Klasorleri $Taban)
        foreach ($kd in @(Get-ChildItem -LiteralPath $katlar -Directory -ErrorAction SilentlyContinue)) {
            if ($gizli -contains $kd.Name) { continue }
            $r = "katlar\$($kd.Name)"
            foreach ($d in @(@("$r\istemler", '*.md'), @("$r\bilgi", '*'), @("$r\araclar", '*'))) { & $ekle $d[0] $d[1] $true }
            foreach ($j in $AynaJsonlari) { if (Test-Path -LiteralPath (Join-Path $kd.FullName $j)) { $l.Add("$r\$j") } }
        }
    }
    return , $l
}
function Canliya-Alinir-mi([string]$Goreli) {
    $g = $Goreli -replace '/', '\'
    if ($AynaJsonlari -contains (Split-Path -Leaf $g) -and ($g -notmatch '\\' -or $g -match '^katlar\\[^\\]+\\[^\\]+$')) { return $false }
    if ($g -match '^(CLAUDE|AGENTS|GEMINI)\.md$' -or $g -eq '.gitignore') { return $false }
    # İngilizce geçiş (E01a) dar izin listesi; Kapsam-Dosyalari ile aynı küme. programlar\ altında başka hiçbir şey canlıya alınmaz.
    if ($g -in @('lang\en.json', 'lang\tr.json')) { return $true }
    if ($g -match '^programlar\\ingilizce-gecis\\plan\\.+\.(md|json|txt|py)$' -and $g -notmatch '(^|\\)(\.\.|__pycache__)(\\|$)') { return $true }
    if ($g -match '^(ofis|istemler|testler|araclar|danisman)\\' -or $g -match '^[^\\]+\.(ps1)$' -or $g -in @('katlar.json', 'README.md')) { return $true }
    # E05b: the host's PowerShell bridges (host\kopru\*.ps1) are deployed with the record boundary they load from the code root
    # (record-compat.ps1, record-consumer.ps1, plan\02-sozluk.json are already in scope); backed up and rolled back like any file.
    # Only for deployment: Kapsam-Dosyalari (live -> mirror sync) leaves host\ out, so a live tree without host\ never deletes the
    # mirror's copy. The rest of host\ (Python) is not deployed.
    if ($g -match '^host\\kopru\\[^\\]+\.ps1$') { return $true }
    return ($g -match '^katlar\\[^\\]+\\(istemler|bilgi|araclar)\\')
}
function Dosya-Ozeti([string]$Yol) {
    $fs = [IO.File]::OpenRead($Yol)
    try { return ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($fs))) } finally { $fs.Dispose() }
}

# ---------------------------------------------------------------- ayna deposu
function Ayna-Git([string[]]$Arg, [switch]$Sessiz) { $k = (Kendini-Ayari).kaynak_deposu; return (Git-Calistir $k (@('-c', 'user.name=AI Ekip', '-c', 'user.email=ai-ekip@localhost') + $Arg) -Sessiz:$Sessiz) }
function Ayna-Rehberi-Yaz([string]$Ayna) {
    $r = Metin-Oku (Join-Path $YolIstem 'ofis-gelistirme.md')
    if (-not $r) { return }
    $r = $r.Replace('{AYNA}', $Ayna).Replace('{CANLI}', $KodKok)
    foreach ($ad in @('CLAUDE.md', 'AGENTS.md', 'GEMINI.md')) {
        $y = Join-Path $Ayna $ad
        if ((Metin-Oku $y) -cne $r) { [IO.File]::WriteAllText($y, $r, $Utf8) }
    }
}
# Canlıdaki kapsam dosyalarını aynanın main'ine yansıtır ve commit eder. Döner: '' ya da hata metni
# #0297: canlıya alma kilidi altında (yarım bir canlıya almanın canlısı aynaya yazılmaz); önce yarım canlıya alma kurtarılır,
# yarım kalmış bir git işlemi (birleştirme, geri alma, çakışma) olan aynaya hiçbir şey kopyalanmaz.
function Ofis-Kaynagi-Esitle([string]$Neden = 'canlıdan eşitleme') {
    $a = Kendini-Ayari
    $ayna = $a.kaynak_deposu
    if (-not (Test-Path -LiteralPath (Join-Path $ayna '.git'))) { return "Ofisin kaynak deposu yok: $ayna" }
    $kilit = Lock-Deployment 600
    if (-not $kilit) { return 'Başka bir canlıya alma sürüyor; ayna eşitlenemedi (sonra yeniden denenmeli)' }
    try {
        $yk = Resume-PendingDeployment
        if ($yk) { return "Yarım kalmış canlıya alma kurtarılamadı: $yk" }
        $temiz = Test-MirrorClean $ayna -IndexDahil
        if ($temiz) { return "Ofisin kaynak deposu temiz değil ($temiz); eşitleme yapılmadı, depo elle denetlenmeli" }
        return (& $script:MirrorSyncBody $a $ayna $Neden)
    } finally { Unlock-Deployment $kilit }
}
# Eşitlemenin gövdesi (kilit ve temizlik denetimi Ofis-Kaynagi-Esitle'de). Betik bloğudur: yeni fonksiyon adı açılmaz.
$script:MirrorSyncBody = {
    param($a, [string]$ayna, [string]$Neden)
    $dal = (Git-Calistir $ayna @('symbolic-ref', '--short', 'HEAD') -Sessiz)
    if ([string]$dal -ne 'main') { return "Kaynak deposu main dalında değil ($dal)" }
    # Both lists are computed before anything is copied: a protected-floor list that cannot be read (Gizli-Kat-Klasorleri,
    # fail closed) stops the sync here, so the mirror is untouched and Adim-CanliyaAl stops before the merge.
    try { $canli = Kapsam-Dosyalari $KodKok; $aynadaki = Kapsam-Dosyalari $ayna }
    catch { return ('Canlıya alma kapsamı hesaplanamadı: ' + [string]$_.Exception.Message) }
    $set = @{}; foreach ($g in $canli) { $set[$g.ToLowerInvariant()] = $true }
    $n = 0
    foreach ($g in $canli) {
        $k = Join-Path $KodKok $g; $h = Join-Path $ayna $g
        if ((Test-Path -LiteralPath $h) -and (Dosya-Ozeti $k) -eq (Dosya-Ozeti $h)) { continue }
        New-Item -ItemType Directory -Force (Split-Path -Parent $h) | Out-Null
        Copy-Item -LiteralPath $k -Destination $h -Force; $n++
    }
    foreach ($g in $aynadaki) { if (-not $set.ContainsKey($g.ToLowerInvariant())) { Remove-Item -LiteralPath (Join-Path $ayna $g) -Force; $n++ } }
    Ayna-Rehberi-Yaz $ayna
    $durum = Git-Calistir $ayna @('status', '--porcelain') -Sessiz
    if ($durum) {
        Ayna-Git @('add', '-A') | Out-Null
        # Yalnızca gerçekten sahnelenmiş fark varsa (satır sonu dönüşümü yüzünden "değişmiş" görünen dosyalar boş commit açmasın)
        Git-Calistir $ayna @('diff', '--cached', '--quiet') -Sessiz | Out-Null
        if ($script:GitKod -ne 0) {
            Ayna-Git @('commit', '-q', '-m', "Canlıdan eşitleme ($Neden)") | Out-Null
            Gunluk "Ofis kaynak deposu canlıyla eşitlendi ($n dosya; $Neden)"
        }
    }
    return ''
}
# Ayna yoksa oluşturur (git init, .gitignore, rehber, ilk commit) ve projeler.json'a "ai-ekip-ofis" olarak kaydeder (yalnızca ana kat)
function Kendi-Projesi-Hazirla {
    $a = Kendini-Ayari
    if (-not $a.etkin -or $KatKimligi -ne 'ana') { return }
    $ayna = $a.kaynak_deposu
    if (-not (Test-Path -LiteralPath (Join-Path $ayna '.git'))) {
        New-Item -ItemType Directory -Force $ayna | Out-Null
        Git-Calistir $ayna @('init', '-q', '-b', 'main') | Out-Null
        if ($script:GitKod -ne 0) { Gunluk "Ofis kaynak deposu oluşturulamadı: $ayna" 'UYARI'; return }
        # Dosyalar canlıyla bayt bayt aynı kalsın (satır sonu dönüşümü yok); canlıya kopya birebir
        Git-Calistir $ayna @('config', 'core.autocrlf', 'false') | Out-Null
        [IO.File]::WriteAllText((Join-Path $ayna '.gitignore'), "# Testlerin ve döngünün çalışma klasörleri (kaynak değil)`ngorevler/`ndurum/`ngunluk/`nraporlar/`ncalisma/`nsirket/`nyedek/`n*.bak`n*.tmp`nDURDUR`n.test-calisma/`n__pycache__/`n", $Utf8)
        $h = Ofis-Kaynagi-Esitle 'ilk kopya'
        if ($h) { Gunluk "Ofis kaynak deposu ilk kopya: $h" 'UYARI' }
        Gunluk "Ofis kaynak deposu oluşturuldu: $ayna"
    }
    $pj = Projeleri-Yukle
    if (-not @($pj.projeler | Where-Object { $_ -and $_.kendi }).Count) {
        $p = [pscustomobject][ordered]@{ ad = [string]$a.proje_adi; klasor = $ayna; temel_dal = 'main'; dogrulama = @($a.dogrulama); kendi = $true
            aciklama = 'AI Ekip Ofisinin kendi kodu: bütün katlar (motor, panel, istemler, testler, katların istemleri). Değişiklik testlerden ve incelemeden geçince otomatik canlıya alınır.' }
        Ayarla $pj 'projeler' (@($pj.projeler | Where-Object { $_ }) + $p)
        Json-Yaz $pj (Join-Path $Kok 'projeler.json')
        Gunluk "Ofisin kendi projesi kaydedildi: $($p.ad) ($ayna)"
    }
}

# ---------------------------------------------------------------- canlıya alma
function Canli-Kayit-Yolu { Join-Path (Join-Path $KodKok 'durum') 'son-canliya-alim.json' }
function Panel-Bilgisi { $sj = Json-Oku (Join-Path $KodKok 'ofis\sunucu.json'); if ($sj -and $sj.port) { return $sj }; return $null }
function Panel-Yeniden-Baslat([switch]$Gecikmeli) {
    if ($Gecikmeli) {
        # Panelin kendi isteği içinden çağrıldıysa (geri al düğmesi) yanıt gitsin diye ayrı süreçte, birkaç saniye sonra
        $b = Join-Path (Join-Path $KodKok 'durum') 'panel-yeniden.ps1'
        [IO.File]::WriteAllText($b, "Start-Sleep -Seconds 3`r`n`$env:AIEKIP_KAT = ''`r`n. (Join-Path '$KodKok' 'ortak.ps1')`r`n. (Join-Path '$KodKok' 'kendini.ps1')`r`nPanel-Yeniden-Baslat`r`n", (New-Object Text.UTF8Encoding $true))
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList ('--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}"' -f $ps, $b) -WorkingDirectory $KodKok -WindowStyle Hidden | Out-Null
        return
    }
    $sj = Panel-Bilgisi
    if ($sj -and $sj.pid) { try { Stop-Process -Id ([int]$sj.pid) -Force -ErrorAction Stop } catch {} ; Start-Sleep -Seconds 2 }
    $gorev = $null; try { $gorev = Get-ScheduledTask -TaskPath '\AI-Ekip\' -TaskName 'Ofis' -ErrorAction Stop } catch {}
    if ($gorev) { Start-ScheduledTask -TaskPath '\AI-Ekip\' -TaskName 'Ofis' }
    else {
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $arg = '--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}"' -f $ps, (Join-Path $KodKok 'ofis\ofis.ps1')
        $eski = $env:AIEKIP_KAT; Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue
        try { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList $arg -WorkingDirectory $KodKok -WindowStyle Hidden | Out-Null } finally { if ($eski) { $env:AIEKIP_KAT = $eski } }
    }
}
function Http-Al([string]$Url, [hashtable]$Baslik = @{}, [int]$ZamanAsimi = 10) {
    if ($ZamanAsimi -le 0) { $ZamanAsimi = 10 }
    try { $r = Invoke-WebRequest -UseBasicParsing -Uri $Url -Headers $Baslik -TimeoutSec $ZamanAsimi; return [pscustomobject]@{ kod = [int]$r.StatusCode; metin = [string]$r.Content } }
    catch { $kod = 0; try { $kod = [int]$_.Exception.Response.StatusCode } catch {}; return [pscustomobject]@{ kod = $kod; metin = $_.Exception.Message } }
}
# Panel doğrulama yardımcıları (#0217) betik bloklarıdır, fonksiyon değil: kanonik ad sözlüğü dondurulmuştur, yeni fonksiyon adı
# açılmaz (E03b düzeltmesi #0220; emsal ortak.ps1 > $script:OfficeHttpRequest). Çağrı: & $script:<ad> ...
# Geçen süre ölçümleri için saat (testler sanal saatle değiştirir; üretimde Get-Date)
$script:SaatSimdi = { return (Get-Date) }
# Uzun panel beklemelerinde kalp atışını tazeler: aksi halde bekçi (baslat.ps1, bekci_dk) doğrulamanın ortasında döngüyü öldürebilir
$script:DogrulamaKalp = { if (Get-Command Kalp -ErrorAction SilentlyContinue) { Kalp 'canlıya alma doğrulanıyor' } }
# Panel sayfası denetimi (#0217): yeniden başlatma sonrası yük altındaki panel yavaş yanıt verebilir. En çok $Deneme kez,
# her istek $ZamanAsimi sn, denemeler arası $Ara sn; ilk "200 + <script" yanıtında durur. Döner: @{ gecti; kod (son); deneme; sure (sn) }
$script:PanelSayfasiDene = {
    param([string]$Url, [int]$Deneme = 3, [int]$Ara = 5, [int]$ZamanAsimi = 60)
    if ($Deneme -lt 1) { $Deneme = 1 }
    $bas = & $script:SaatSimdi; $tamam = $false; $sonKod = 0; $kullanilan = 0
    for ($n = 1; $n -le $Deneme; $n++) {
        $kullanilan = $n
        & $script:DogrulamaKalp
        $y = Http-Al $Url @{} $ZamanAsimi
        $sonKod = [int]$y.kod
        if ($y.kod -eq 200 -and [string]$y.metin -match '<script') { $tamam = $true; break }
        if ($n -lt $Deneme) { Start-Sleep -Seconds $Ara }
    }
    return [pscustomobject]@{ gecti = $tamam; kod = $sonKod; deneme = $kullanilan; sure = [int][math]::Round(((& $script:SaatSimdi) - $bas).TotalSeconds) }
}
# Panel yeniden başlatıldıktan sonra "/" 200 dönene kadar saatle ölçülen en az $Pencere sn bekler. Döner: sunucu bilgisi ya da $null
$script:PanelKokBekle = {
    param([int]$Pencere = 120)
    $son = (& $script:SaatSimdi).AddSeconds($Pencere)
    do {
        & $script:DogrulamaKalp
        Start-Sleep -Seconds 1
        $s2 = Panel-Bilgisi
        if ($s2 -and (Http-Al "http://127.0.0.1:$($s2.port)/").kod -eq 200) { return $s2 }
    } while ((& $script:SaatSimdi) -lt $son)
    return $null
}
# Gizli katların (katlar.json > gizli: true) kayıtlara yazılmaması gereken belirteçleri: kimlik, ad, kısa ad, klasör.
# Uzun olan önce gelir ki maskelemede kısa belirteç uzun olanın parçasını bozmasın.
function Gizli-Kat-Belirtecleri {
    $l = @()
    foreach ($x in @(Katlar-Oku)) {
        if (-not ($x -and $x.gizli)) { continue }
        foreach ($v in @([string]$x.id, [string]$x.ad, [string]$x.kisa_ad, [string]$x.ad_kaynak, [string]$x.kisa_ad_kaynak)) { if ($v.Trim()) { $l += $v.Trim() } }
        $yol = ([string]$x.kok).Trim()
        if ($yol) { $l += $yol; $l += (Split-Path -Leaf $yol); $l += (Kat-Koku $x) }
    }
    return @($l | Where-Object { $_ -and $_.Length -ge 2 } | Select-Object -Unique | Sort-Object -Property Length -Descending)
}
# Kayda (canlıya alma raporu, JSON, görev hata alanları, bildirimler) gidecek metinden gizli kat belirteçlerini ve parola / gizli
# anahtar değerlerini çıkarır. #0297: the only definition. altyapi.ps1 used to define a second, password-only Gizli-Maskele;
# because ekip.ps1 dot-sources kendini.ps1 later, that one was silently replaced and password masking never ran. Both rules
# live here now, case-insensitive.
function Gizli-Maskele([string]$Metin) {
    if (-not $Metin) { return $Metin }
    foreach ($b in @(Gizli-Kat-Belirtecleri)) { $Metin = [regex]::Replace($Metin, [regex]::Escape($b), '[korunan kat]', [Text.RegularExpressions.RegexOptions]'IgnoreCase, CultureInvariant') }
    return ($Metin -replace '(?i)((?:parola|şifre|sifre|password|passwd|pwd|api[_-]?key|client[_-]?secret)\s*[:=]\s*)\S+', '$1***')
}
# Canlı kodu denetler: ayrıştırma, her ekip katının ayrı süreçte yüklenmesi, panel (değiştiyse yeniden başlatıp). Döner: @{ gecti; rapor }
# Rapor kayda yazılır: gizli katlar kimlikleriyle değil "korunan kat #n" diye anılır, ham yükleme çıktıları kayda alınmaz.
function Canli-Dogrula([string[]]$Degisen) {
    $r = New-Object Collections.Generic.List[string]; $gecti = $true
    $betikler = @(Get-ChildItem -LiteralPath $KodKok -Filter '*.ps1' -File) + @(Get-ChildItem -LiteralPath (Join-Path $KodKok 'ofis') -Filter '*.ps1' -File)
    foreach ($f in $betikler) {
        $tok = $null; $hata = $null
        [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$hata)
        if (@($hata).Count) { $gecti = $false; $r.Add("Ayrıştırma hatası: $($f.Name): $(@($hata)[0].Message) (satır $(@($hata)[0].Extent.StartLineNumber))") }
    }
    if ($gecti) { $r.Add("$($betikler.Count) betik ayrıştırıldı") }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $deneme = Join-Path (Join-Path $KodKok 'durum') 'canli-deneme.ps1'
    [IO.File]::WriteAllText($deneme, "`$ErrorActionPreference = 'Stop'`r`n. (Join-Path '$KodKok' 'ortak.ps1')`r`n. (Join-Path '$KodKok' 'rapor.ps1')`r`n. (Join-Path '$KodKok' 'ekip.ps1')`r`nAyarlari-Yukle`r`nKadro-Rolleri-Yukle`r`n'YUKLENDI ' + `$KatKimligi`r`n", (New-Object Text.UTF8Encoding $true))
    $gn = 0
    foreach ($k in @(Katlar-Oku | Where-Object { [string]$_.tur -ne 'uygulama' })) {
        if (-not $gecti) { break }   # betik ayrışmıyorsa yükleme denemesi anlamsız
        $kk = Kat-Koku $k
        if (-not (Test-Path -LiteralPath (Join-Path $kk 'kadro.json'))) { continue }
        $etiket = [string]$k.id; if ($k.gizli) { $gn++; $etiket = "korunan kat #$gn" }
        $eski = $env:AIEKIP_KAT; $env:AIEKIP_KAT = $(if ([string]$k.id -eq 'ana') { '' } else { [string]$k.id })
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $cikti = & $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $deneme 2>&1 | Out-String } finally { $env:AIEKIP_KAT = $eski; $ErrorActionPreference = $eap }
        if ($cikti -match "YUKLENDI $([regex]::Escape([string]$k.id))") { $r.Add("Kat yüklendi: $etiket") }
        elseif ($k.gizli) { $gecti = $false; $r.Add("Kat yüklenemedi: $etiket (yükleme denetimi geçmedi; korunan katın ham çıktısı kayda alınmadı)") }
        else { $gecti = $false; $r.Add("Kat yüklenemedi: $($etiket): $(Kisalt $cikti 600)") }
    }
    Remove-Item -LiteralPath $deneme -Force -ErrorAction SilentlyContinue
    # E05b: deployed host bridge (host\kopru\*.ps1 changed): each changed bridge parses, and the deployed read bridge answers once
    # for the main floor from the live code root through the deployed record boundary (read-only). Its raw answer is not recorded.
    $kopruDegisen = @($Degisen | Where-Object { ([string]$_ -replace '/', '\') -match '^host\\kopru\\[^\\]+\.ps1$' })
    if ($gecti -and $kopruDegisen.Count) {
        foreach ($kd in $kopruDegisen) {
            $ky = Join-Path $KodKok ([string]$kd -replace '/', '\')
            if (-not (Test-Path -LiteralPath $ky)) { continue }
            $tok = $null; $hata = $null
            [void][Management.Automation.Language.Parser]::ParseFile($ky, [ref]$tok, [ref]$hata)
            if (@($hata).Count) { $gecti = $false; $r.Add("Ayrıştırma hatası: $($kd): $(@($hata)[0].Message) (satır $(@($hata)[0].Extent.StartLineNumber))") }
        }
        $kopru = Join-Path $KodKok 'host\kopru\kat_oku.ps1'
        if ($gecti -and (Test-Path -LiteralPath $kopru)) {
            $kkod = -1; $kc = ''
            $eski = $env:AIEKIP_KAT; $env:AIEKIP_KAT = ''
            $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            try { $kc = & $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $kopru -KodKoku $KodKok -BeklenenKat 'ana' -KilitAdi 'AIEkipCanliKopruDenetim' 2>&1 | Out-String; $kkod = $LASTEXITCODE }
            finally { $env:AIEKIP_KAT = $eski; $ErrorActionPreference = $eap }
            $kj = $null
            try { $kj = (@(([string]$kc).Trim() -split "`r?`n") | Select-Object -Last 1) | ConvertFrom-Json } catch { $kj = $null }
            if ($kkod -eq 0 -and $kj -and [string]$kj.durum -eq 'ok' -and [string]$kj.kat -eq 'ana') { $r.Add('Host köprüsü yanıt veriyor (ana kat, kayıt sınırından)') }
            else { $gecti = $false; $r.Add("Host köprüsü okuyamadı (çıkış $kkod; ham yanıt kayda alınmadı)") }
        }
    }
    # Dil kataloğu (E01a): lang\ değiştiyse iki dosya da var, katı UTF-8 JSON nesnesi, en / tr anahtar kümeleri eşit, boş değer yok,
    # yer tutucu kümeleri iki dilde aynı. Rapora dosya içeriği ya da anahtar adı yazılmaz. lang\ değişmediyse denetim atlanır.
    if (@($Degisen | Where-Object { ([string]$_ -replace '/', '\') -match '^lang\\' }).Count) {
        $neden = ''; $diller = @{}
        $katiUtf8 = New-Object Text.UTF8Encoding $false, $true
        $duzle = { param($Nesne, [string]$Onek, $Hedef)
            foreach ($p in @($Nesne.PSObject.Properties)) {
                $ad = $p.Name; if ($Onek) { $ad = "$Onek.$ad" }
                if ($p.Value -is [Management.Automation.PSCustomObject]) { & $duzle $p.Value $ad $Hedef } else { $Hedef[$ad] = $p.Value }
            } }
        foreach ($dil in @('en', 'tr')) {
            $y = Join-Path $KodKok "lang\$dil.json"
            if (-not (Test-Path -LiteralPath $y)) { $neden = "lang\$dil.json yok"; break }
            $j = $null
            try { $j = [IO.File]::ReadAllText($y, $katiUtf8) | ConvertFrom-Json } catch { $neden = "lang\$dil.json geçerli UTF-8 JSON değil"; break }
            if (-not ($j -is [Management.Automation.PSCustomObject])) { $neden = "lang\$dil.json bir JSON nesnesi değil"; break }
            $sozl = New-Object 'Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
            & $duzle $j '' $sozl
            $diller[$dil] = $sozl
        }
        $anahtarSayisi = 0
        if (-not $neden) {
            $enK = $diller['en']; $trK = $diller['tr']; $anahtarSayisi = $enK.Count
            $fark = @($enK.Keys | Where-Object { -not $trK.ContainsKey($_) }).Count + @($trK.Keys | Where-Object { -not $enK.ContainsKey($_) }).Count
            if ($fark) { $neden = "en / tr anahtar kümeleri farklı ($fark anahtar)" }
        }
        if (-not $neden) {
            $bos = 0; $ytHata = 0
            foreach ($a in @($enK.Keys)) {
                $me = [string]$enK[$a]; $mt = [string]$trK[$a]
                if (-not $me.Trim() -or -not $mt.Trim()) { $bos++; continue }
                $ye = @([regex]::Matches($me, '\{[^{}\s]*\}') | ForEach-Object { $_.Value } | Sort-Object -CaseSensitive -Unique) -join ','
                $yt = @([regex]::Matches($mt, '\{[^{}\s]*\}') | ForEach-Object { $_.Value } | Sort-Object -CaseSensitive -Unique) -join ','
                $dengesiz = (([regex]::Matches($me, '\{')).Count -ne ([regex]::Matches($me, '\}')).Count) -or (([regex]::Matches($mt, '\{')).Count -ne ([regex]::Matches($mt, '\}')).Count)
                if ($dengesiz -or $ye -cne $yt) { $ytHata++ }
            }
            if ($bos) { $neden = "$bos anahtarda boş değer" } elseif ($ytHata) { $neden = "$ytHata anahtarda yer tutucu uyuşmuyor" }
        }
        if ($neden) { $gecti = $false; $r.Add("Katalog geçersiz: $neden") }
        elseif ($anahtarSayisi) { $r.Add("Katalog geçerli (en / tr $anahtarSayisi anahtar)") }
        else { $r.Add('Katalog iskelet (0 anahtar)') }
    }
    $panelPs = @($Degisen | Where-Object { $_ -match '^ofis\\[^\\]+\.ps1$' }).Count -gt 0
    $panelHtml = @($Degisen | Where-Object { $_ -match '^ofis\\[^\\]+\.html$' })
    if ($panelPs -and $gecti) {
        Panel-Yeniden-Baslat
        $sj = & $script:PanelKokBekle 120
        if (-not $sj) { $gecti = $false; $r.Add('Panel sunucusu yeniden başlatıldıktan sonra yanıt vermedi') } else { $r.Add("Panel yeniden başladı (:$($sj.port))") }
    }
    $sj = Panel-Bilgisi
    if ($gecti -and $sj -and ($panelPs -or $panelHtml.Count)) {
        $kabuk = Http-Al "http://127.0.0.1:$($sj.port)/"
        $m = [regex]::Match($kabuk.metin, "const ANAHTAR = '([^']+)'")
        $sayfalar = @([pscustomobject]@{ yol = '/kat/ana/'; etiket = '/kat/ana/' }); $pn = 0
        foreach ($k in @(Katlar-Oku | Where-Object { [string]$_.panel })) {
            $e = "/kat/$($k.id)/"; if ($k.gizli) { $pn++; $e = "korunan kat paneli #$pn" }
            $sayfalar += [pscustomobject]@{ yol = "/kat/$($k.id)/"; etiket = $e }
        }
        foreach ($s in $sayfalar) {
            $p = & $script:PanelSayfasiDene "http://127.0.0.1:$($sj.port)$($s.yol)"
            if (-not $p.gecti) { $gecti = $false; $r.Add("Panel sayfası açılmadı: $($s.etiket) ($($p.kod)); $($p.deneme) deneme, $($p.sure) sn") }
            elseif ($p.deneme -gt 1) { $r.Add("Panel sayfası açıldı: $($s.etiket) ($($p.deneme). denemede, $($p.sure) sn)") }
        }
        if ($m.Success) {
            $d = Http-Al "http://127.0.0.1:$($sj.port)/api/durum" @{ 'X-Ofis-Anahtar' = $m.Groups[1].Value } 60
            if ($d.kod -ne 200) { $gecti = $false; $r.Add("Panel /api/durum yanıt vermedi ($($d.kod))") } else { $r.Add('Panel API yanıt veriyor') }
        }
        # Sayfa betiklerinin sözdizimi (node varsa)
        $node = Get-Command node.exe -ErrorAction SilentlyContinue
        if ($node) {
            foreach ($h in $panelHtml) {
                $html = Metin-Oku (Join-Path $KodKok $h); $i = 0
                foreach ($sm in [regex]::Matches($html, '(?s)<script[^>]*>(.*?)</script>')) {
                    $i++; $js = Join-Path $env:TEMP ("ofis-betik-{0}-{1}.js" -f $PID, $i)
                    [IO.File]::WriteAllText($js, $sm.Groups[1].Value, $Utf8)
                    $c = & $node.Source --check $js 2>&1 | Out-String
                    if ($LASTEXITCODE -ne 0) { $gecti = $false; $r.Add("Sayfa betiği hatalı: $h #$($i): $(Kisalt $c 300)") }
                    Remove-Item -LiteralPath $js -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
    return [pscustomobject]@{ gecti = $gecti; rapor = (Gizli-Maskele ($r -join "`n")) }
}
# Canlıyı canlıya alma kaydındaki yedekten geri yükler. Döner (#0297 sözleşmesi):
#   [pscustomobject]@{ ok = [bool]; eksik = @(yedeği olmayan); basarisiz = @(silinemeyen / kopyalanamayan); uyusmayan = @(özeti tutmayan) }
# Kayıtta önceki_ozet (canlıya almadan önceki SHA256'lar; $null = dosya yoktu) varsa her dosya geri yüklemeden sonra onunla
# doğrulanır ve canlıda zaten önceki halinde olan dosyaya dokunulmaz. Eski biçim kayıtta (önceki_ozet yok) özet doğrulaması
# yapılamaz; yalnız eksik yedek ve başarısız kopya sayılır. Çağıran ok değilse geri almayı tamamlanmış saymaz.
function Yedekten-Geri-Yukle($Kayit) {
    $s = [pscustomobject]@{ ok = $false; eksik = @(); basarisiz = @(); uyusmayan = @() }
    $yedek = [string]$Kayit.yedek
    $ozet = $null
    if ($Kayit.PSObject.Properties['onceki_ozet'] -and $null -ne $Kayit.onceki_ozet) { $ozet = $Kayit.onceki_ozet; if ($ozet -is [Collections.IDictionary]) { $ozet = [pscustomobject]$ozet } }
    foreach ($g in @($Kayit.eklenen)) {
        if (-not $g) { continue }
        $h = Join-Path $KodKok $g
        try { if (Test-Path -LiteralPath $h) { Remove-Item -LiteralPath $h -Force -ErrorAction Stop } } catch { $s.basarisiz += [string]$g }
    }
    foreach ($g in @(@($Kayit.degisen) + @($Kayit.silinen))) {
        if (-not $g) { continue }
        $h = Join-Path $KodKok $g
        if ($ozet -and $ozet.PSObject.Properties[[string]$g] -and $null -eq $ozet.PSObject.Properties[[string]$g].Value) {
            try { if (Test-Path -LiteralPath $h) { Remove-Item -LiteralPath $h -Force -ErrorAction Stop } }
            catch { $s.basarisiz += [string]$g }
            continue
        }
        if ($ozet -and $ozet.PSObject.Properties[[string]$g] -and (Test-Path -LiteralPath $h)) {
            $simdiki = ''; try { $simdiki = Dosya-Ozeti $h } catch {}
            if ($simdiki -and $simdiki -ceq [string]$ozet.PSObject.Properties[[string]$g].Value) { continue }   # canlı zaten önceki halinde
        }
        $y = Join-Path $yedek $g
        if (-not (Test-Path -LiteralPath $y)) { $s.eksik += [string]$g; continue }
        try { New-Item -ItemType Directory -Force (Split-Path -Parent $h) -ErrorAction Stop | Out-Null; Copy-Item -LiteralPath $y -Destination $h -Force -ErrorAction Stop }
        catch { $s.basarisiz += [string]$g }
    }
    if ($ozet) {
        foreach ($p in @($ozet.PSObject.Properties)) {
            $h = Join-Path $KodKok $p.Name
            $simdiki = ''
            if (Test-Path -LiteralPath $h) { try { $simdiki = Dosya-Ozeti $h } catch { $simdiki = '?' } }
            if ($simdiki -cne [string]$p.Value -and $s.uyusmayan -notcontains $p.Name) { $s.uyusmayan += [string]$p.Name }
        }
    }
    $s.ok = (-not $s.eksik.Count -and -not $s.basarisiz.Count -and -not $s.uyusmayan.Count)
    return $s
}

# ---------------------------------------------------------------- canlıya alma kilidi, günlüğü ve kurtarma (#0297 H01 / H02 / H03)
# Tek ad, bütün katlarda aynı (Kat-Soneki yok): canlıya alma, geri alma, yarım canlıya alma kurtarması ve ayna eşitlemesi sıraya
# girer. Bekleme dilimlerle yapılır, her dilimde kalp atışı tazelenir (bekçi beklemeyi donma sanmasın). Aynı iş parçacığında yeniden
# alınabilir (her alış ayrıca bırakılır). Kilit sırası: canlıya alma kilidi > görev kayıt kilidi (Enter-TaskRecordLock).
# Döner: mutex ya da zaman aşımında $null. Süreç ölürse kilit bırakılır (AbandonedMutexException alınmış sayılır).
function Lock-Deployment([int]$ZamanAsimiSn = 600) {
    $m = New-Object Threading.Mutex($false, 'Local\AIEkipCanliyaAlim')
    $al = $false
    $son = (Get-Date).AddSeconds([Math]::Max(0, $ZamanAsimiSn))
    while ($true) {
        $bekle = [int][Math]::Max(0, [Math]::Min(30000, ($son - (Get-Date)).TotalMilliseconds))
        try { $al = $m.WaitOne($bekle) } catch [Threading.AbandonedMutexException] { $al = $true }
        if ($al -or (Get-Date) -ge $son) { break }
        # Kalp atışı yalnız döngünün kendisi (kalp.json bu sürecin) ya da paralel hat beklerken tazelenir; panel / durum.ps1 yazmaz
        $kj = $null; try { $kj = Json-Oku (Join-Path $YolDurum 'kalp.json') } catch {}
        if ($script:ParalelGorev -or ($kj -and [int]$kj.pid -eq $PID)) { & $script:DogrulamaKalp }
    }
    if ($al) { return $m }
    $m.Dispose()
    return $null
}
function Unlock-Deployment($M) {
    if (-not $M) { return }
    try { $M.ReleaseMutex() } catch {}
    $M.Dispose()
}
# Canlıya alma sürerken var olan işaret: yedek\canliya-alim-suruyor.json { kayit (günlük yolu), gorev, zaman }. Yalnız son duruma
# (canlida, geri_alindi, geri_alma_basarisiz) ulaşınca silinir; açılışta varsa Resume-PendingDeployment işi tamamlar.
$script:DeploymentPointerPath = { Join-Path (Join-Path $KodKok 'yedek') 'canliya-alim-suruyor.json' }
# Test kancası: her canlı kopyadan sonra göreli yolla çağrılır (kesinti benzetimi). Üretimde boş.
$script:DeploymentCopyHook = $null
# Git blob kimliği (SHA-1 "blob <boyut>\0" + içerik): canlıdaki / aday dosyanın birleştirme commit'indeki baytlarla aynı olduğunu
# git'e içerik sordurmadan (ikili güvenli) doğrular.
$script:DeploymentBlobId = {
    param([string]$Yol)
    $b = [IO.File]::ReadAllBytes($Yol)
    $bas = [Text.Encoding]::ASCII.GetBytes("blob $($b.Length)`0")
    $s = [Security.Cryptography.SHA1]::Create()
    try { [void]$s.TransformBlock($bas, 0, $bas.Length, $null, 0); [void]$s.TransformFinalBlock($b, 0, $b.Length); return (-join ($s.Hash | ForEach-Object { $_.ToString('x2') })) }
    finally { $s.Dispose() }
}
# Bir commit'in ağacı: küçük harfli göreli yol (ters bölü) -> @{ yol; blob }
$script:DeploymentTreeBlobs = {
    param([string]$Ayna, [string]$Rev)
    $h = @{}
    foreach ($s in @((Git-Calistir $Ayna @('-c', 'core.quotepath=false', 'ls-tree', '-r', '--full-tree', $Rev)) -split "`r?`n")) {
        $m = [regex]::Match($s, '^\d+ blob ([0-9a-f]{40})\t(.+)$')
        if ($m.Success) { $y = $m.Groups[2].Value -replace '/', '\'; $h[$y.ToLowerInvariant()] = [pscustomobject]@{ yol = $y; blob = $m.Groups[1].Value } }
    }
    return $h
}
# Günlüğü (yedek\<damga>-<no>\canliya-alim.json) yazar; -Suruyor işareti kurar, -Bitti işareti kaldırır. Eski alanlar aynen kalır;
# eklenenler: durum, aday { yol: sha256 }, onceki_ozet { yol: sha256 | null }, aday_klasoru.
function Write-DeploymentJournal($Kayit, [string]$Durum = '', [switch]$Suruyor, [switch]$Bitti) {
    if ($Durum) { Ayarla $Kayit 'durum' $Durum }
    New-Item -ItemType Directory -Force ([string]$Kayit.yedek) | Out-Null
    $y = Join-Path ([string]$Kayit.yedek) 'canliya-alim.json'
    Json-Yaz $Kayit $y
    $isaret = & $script:DeploymentPointerPath
    if ($Suruyor) {
        New-Item -ItemType Directory -Force (Split-Path -Parent $isaret) | Out-Null
        Json-Yaz ([pscustomobject][ordered]@{ kayit = $y; gorev = [string]$Kayit.gorev; zaman = (Simdi) }) $isaret
    }
    # An incomplete restore remains a blocker and is retried on the next startup; never silently enable another deployment.
    if ($Bitti -and @('canlida', 'geri_alindi') -contains [string]$Kayit.durum) {
        foreach ($f in @("$isaret.bak", $isaret)) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction Stop } }
    }
}
# Ayna temiz mi: yarım kalmış birleştirme / geri alma / cherry-pick / rebase ve çözülmemiş çakışma; -IndexDahil ile sahnelenmiş
# değişiklik de. Döner: '' ya da neden.
function Test-MirrorClean([string]$Ayna, [switch]$IndexDahil = $true) {
    $gd = Git-Calistir $Ayna @('rev-parse', '--git-dir') -Sessiz
    if ($script:GitKod -ne 0 -or -not $gd) { return 'git klasörü okunamadı' }
    if (-not [IO.Path]::IsPathRooted($gd)) { $gd = Join-Path $Ayna $gd }
    $l = @()
    foreach ($ad in @('MERGE_HEAD', 'REVERT_HEAD', 'CHERRY_PICK_HEAD', 'rebase-merge', 'rebase-apply')) { if (Test-Path -LiteralPath (Join-Path $gd $ad)) { $l += $ad } }
    $u = Git-Calistir $Ayna @('ls-files', '-u') -Sessiz
    if ($script:GitKod -ne 0) { return 'git index okunamadı' }
    if ($u) { $l += 'çözülmemiş çakışma' }
    if ($IndexDahil) {
        Git-Calistir $Ayna @('diff', '--cached', '--quiet') -Sessiz | Out-Null
        if ($script:GitKod -ne 0) { $l += 'sahnelenmiş değişiklik' }
    }
    if ($l.Count) { return ('yarım kalmış git işlemi: ' + ($l -join ', ')) }
    return ''
}
# Yarım kalmış canlıya almayı (işaret var, günlük son durumda değil) sonlandırır: canlı önceki haline döndürülüp önceki_ozet'le
# doğrulanır, ayna birleştirmeden önceki commit'e alınır, günlük geri_alindi / geri_alma_basarisiz olur, işaret kalkar. Görev
# canliya_al aşamasında kalır ve bir sonraki turda baştan, tam olarak canlıya alınır; iki kesintiden sonra takılır.
# İşaret yoksa (eski kayıtlar dahil) hiçbir şey yapmaz. Başka bir süreç kilidi tutuyorsa (canlıya alma sürüyor) dokunmaz.
# -Gorev: bellekteki görev nesnesi (Adim-CanliyaAl içinden); günlüğün görevi oysa kayıt yerine bu nesne güncellenir.
# Döner: '' ya da hata metni (geri yükleme tamamlanamadı / günlük okunamadı).
function Resume-PendingDeployment($Gorev = $null) {
    $isaret = & $script:DeploymentPointerPath
    if (-not (Test-Path -LiteralPath $isaret)) { return '' }
    $kilit = Lock-Deployment 600
    if (-not $kilit) { return 'Pending deployment is locked by another process; retry later.' }
    try {
        if (-not (Test-Path -LiteralPath $isaret)) { return '' }
        $p = Json-Oku $isaret
        $k = $null; if ($p -and [string]$p.kayit) { $k = Json-Oku ([string]$p.kayit) }
        if (-not $k) { return 'yarım canlıya alma günlüğü okunamadı; canlı ve ayna elle denetlenmeli (yedek\canliya-alim-suruyor.json)' }
        if (@('canlida', 'geri_alindi') -contains [string]$k.durum) {
            # Finish publication if the process stopped after writing the terminal journal but before clearing its pointer.
            $terminalAday = $k.aday
            if ($terminalAday -is [Collections.IDictionary]) { $terminalAday = [pscustomobject]$terminalAday }
            $terminalFiles = @($k.silinen | Where-Object { $_ }).Count
            if ($terminalAday) { $terminalFiles += @($terminalAday.PSObject.Properties).Count }
            if ([string]$k.durum -eq 'canlida' -and $terminalFiles -gt 0) { Json-Yaz $k (Canli-Kayit-Yolu) }
            foreach ($f in @("$isaret.bak", $isaret)) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction Stop } }
            return ''
        }
        if (-not $k.PSObject.Properties['aday'] -or -not $k.PSObject.Properties['onceki_ozet']) {
            Gunluk "Yarım canlıya alma işareti eski biçim bir kayda gidiyor ($($k.gorev)); özet doğrulaması yapılamaz, işaret kaldırıldı" 'UYARI'
            foreach ($f in @($isaret, "$isaret.bak")) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
            return ''
        }
        # Copy may have completed before the process died. Publish only after every candidate/deletion hash and Canli-Dogrula
        # agree; otherwise use the previous tree. Empty/legacy manifests cannot prove a complete candidate.
        $aday = $k.aday
        if ($aday -is [Collections.IDictionary]) { $aday = [pscustomobject]$aday }
        $candidateCount = @($k.silinen | Where-Object { $_ }).Count
        if ($aday) { $candidateCount += @($aday.PSObject.Properties).Count }
        $tamAday = ($k.PSObject.Properties['aday'] -and $candidateCount -gt 0)
        if ($tamAday) {
            foreach ($p2 in @($aday.PSObject.Properties)) {
                $canliYol = Join-Path $KodKok $p2.Name
                if ($null -eq $p2.Value) { if (Test-Path -LiteralPath $canliYol) { $tamAday = $false } }
                elseif (-not (Test-Path -LiteralPath $canliYol) -or (Dosya-Ozeti $canliYol) -cne [string]$p2.Value) { $tamAday = $false }
            }
            foreach ($sil in @($k.silinen)) { if ($sil -and (Test-Path -LiteralPath (Join-Path $KodKok $sil))) { $tamAday = $false } }
        }
        if ($tamAday -and [string]$k.durum -ne 'geri_alma_basarisiz') {
            $dogru = Canli-Dogrula @(@($k.degisen) + @($k.eklenen) + @($k.silinen))
            Ayarla $k 'dogrulama' $dogru.rapor
            if ($dogru.gecti) {
                Ayarla $k 'durum' 'canlida'
                Json-Yaz $k (Canli-Kayit-Yolu)
                Write-DeploymentJournal $k 'canlida' -Bitti
                # Leave the task's normal completion/approval path to Adim-CanliyaAl on its next turn.
                return ''
            }
        }
        Gunluk "Yarım kalmış canlıya alma bulundu: $($k.gorev) ($($k.durum)); canlı önceki sürüme döndürülüyor" 'UYARI'
        $gy = Yedekten-Geri-Yukle $k
        # Ayna: yarım birleştirme temizlenir; HEAD bu canlıya almanın birleştirmesiyse önceki commit'e dönülür
        $aynaHata = ''
        $ayna = (Kendini-Ayari).kaynak_deposu
        if ([string]$k.onceki -and (Test-Path -LiteralPath (Join-Path $ayna '.git'))) {
            if (Test-MirrorClean $ayna) { Ayna-Git @('merge', '--abort') -Sessiz | Out-Null }
            $bas = Git-Calistir $ayna @('rev-parse', 'HEAD') -Sessiz
            if ($bas -ne [string]$k.onceki) {
                $ebeveyn = Git-Calistir $ayna @('rev-parse', 'HEAD^1') -Sessiz
                if (($k.birlestirme -and $bas -eq [string]$k.birlestirme) -or $ebeveyn -eq [string]$k.onceki) {
                    Ayna-Git @('reset', '-q', '--hard', [string]$k.onceki) -Sessiz | Out-Null
                    if ($script:GitKod -ne 0) { $aynaHata = 'ayna önceki commit''e alınamadı' }
                } else { $aynaHata = 'ayna beklenmeyen bir commit''te; elle denetlenmeli' }
            }
            if (-not $aynaHata) { $kalan = Test-MirrorClean $ayna; if ($kalan) { $aynaHata = "ayna temizlenemedi ($kalan)" } }
        }
        $durumSon = 'geri_alindi'; if (-not $gy.ok -or $aynaHata) { $durumSon = 'geri_alma_basarisiz' }
        Ayarla $k 'geri_alindi' ([bool]($gy.ok -and -not $aynaHata))
        Ayarla $k 'kesinti' ([pscustomobject][ordered]@{ zaman = (Simdi); onceki_durum = [string]$k.durum; geri_yukleme = $gy; ayna = $aynaHata })
        Write-DeploymentJournal $k $durumSon -Bitti
        # Yayımlanmış kayıt bu canlıya almayı gösteriyorsa (kayıt yazıldıktan sonra kesildi) o da geri alınmış sayılır
        $yk = Json-Oku (Canli-Kayit-Yolu)
        if ($yk -and [string]$yk.yedek -eq [string]$k.yedek) { Json-Yaz $k (Canli-Kayit-Yolu) }
        if (@(@($k.degisen) + @($k.eklenen) + @($k.silinen) | Where-Object { $_ -match '^ofis\\[^\\]+\.ps1$' }).Count) { Panel-Yeniden-Baslat -Gecikmeli }
        $neden = 'Canlıya alma yarıda kesildi; canlı önceki sürüme döndürüldü, iş baştan canlıya alınacak.'
        if (-not $gy.ok) { $neden = 'Canlıya alma yarıda kesildi ve geri yükleme tamamlanamadı (eksik: {0}; başarısız: {1}; uyuşmayan: {2}).' -f (@($gy.eksik) -join ', '), (@($gy.basarisiz) -join ', '), (@($gy.uyusmayan) -join ', ') }
        if ($aynaHata) { $neden += " Ayna: $aynaHata." }
        $ayniKat = (-not $k.kat -or [string]$k.kat -eq [string]$KatKimligi)
        $g = $null; $bellekte = ($ayniKat -and $Gorev -and [string]$Gorev.id -eq [string]$k.gorev)
        if ($bellekte) { $g = $Gorev } elseif ($ayniKat -and [string]$k.gorev) { $g = Gorev-Oku ([string]$k.gorev) }
        if ($g) {
            $sayi = 1; if ($g.PSObject.Properties['canliya_alim_kesinti']) { $sayi = [int]$g.canliya_alim_kesinti + 1 }
            Ayarla $g 'canliya_alim_kesinti' $sayi
            Ayarla $g 'canliya_alim' ([pscustomobject]@{ durum = $durumSon; zaman = (Simdi); yedek = [string]$k.yedek; neden = (Kisalt (Gizli-Maskele $neden) 600) })
            Gecmis-Ekle $g 'canlıya alma yarıda kesildi' (Gizli-Maskele $neden)
            if (-not $gy.ok -or $aynaHata -or ($sayi -ge 2 -and [string]$g.asama -eq 'canliya_al')) {
                if ([string]$g.asama -eq 'canliya_al') { Takildi $g (Gizli-Maskele "Canlıya alma yarıda kesildi ($sayi. kez). $neden") }
            }
            if (-not $bellekte) { Gorev-Kaydet $g }
        }
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployRolledBack.title' 'Canlıya alma geri alındı: {TITLE}' @{ TITLE = [string]$k.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.numberedText' '#{NO}: {TEXT}' @{ NO = ((([string]$k.gorev) -split '-')[0]); TEXT = (Gizli-Maskele $neden) }) -Anahtar "yarim-$($k.gorev)" -Onem 'yuksek'
        if (-not $gy.ok -or $aynaHata) { return (Gizli-Maskele $neden) }
        return ''
    } finally { Unlock-Deployment $kilit }
}
# Görevin dalını aynaya birleştirir, değişen dosyaları yedekleyip canlıya kopyalar, doğrular; olmazsa geri alır
function Adim-CanliyaAl($G) {
    $a = Kendini-Ayari
    $ayna = $a.kaynak_deposu
    $gk = Gorev-Klasoru $G.id
    if (-not $a.otomatik -and -not $G.canliya_al_onaylandi) {
        # Onay bekleyen iş "tamam" görünmez: onay_bekliyor + Bekleyenler kartı (bekleyenler.ps1). durum.ps1 -CanliyaAl yolu da çalışır.
        Ayarla $G 'canliya_alim' ([pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) })
        $kart = Bekleyen-Kart-Kur $G 'onay' 'Bu değişiklik canlı ofise alınsın mı?' 'Değişiklik hazır; kendiliğinden canlıya alma kapalı olduğu için onayın gerekiyor.' `
            (Bekleyen-Canli-Secenekleri) @('onayla', 'reddet', 'sonra') ([pscustomobject]@{ tur = 'canliya_al' }) ([pscustomobject]@{ tur = 'canliya_vazgec' })
        Asama-Gec $G 'onay_bekliyor' 'commit edildi; canlıya alma kullanıcının onayında' "kart $($kart.kart_id) ya da durum.ps1 -CanliyaAl $($G.id)"
        Bekleyen-Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.approvalPending.title' 'Onayını bekliyor: {TITLE}' @{ TITLE = $G.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.deployApproval.body' '#{NO}: değişiklik hazır; canlı ofise alınması için onayın gerekiyor. Panelde Bekleyenler kutusundan yanıtla.' @{ NO = (($G.id -split '-')[0]) }) -Anahtar "kart-$($kart.kart_id)"
        return
    }
    # #0297 H02: bütün canlıya almalar (süreçler, paralel hatlar, katlar) tek kilitle sıraya girer. Kilit alınamazsa aşama değişmez,
    # iş biraz sonra yeniden denenir (takılmaz).
    $kilit = Lock-Deployment 600
    if (-not $kilit) {
        Ayarla $G 'sonraki_deneme' ((Get-Date).AddMinutes(2).ToString('o'))
        Gunluk "Görev $($G.id): başka bir canlıya alma sürüyor; kilit alınamadı, aşama değişmedi (sonra yeniden denenecek)" 'UYARI'
        return
    }
    try {
    # #0297 H01: önce yarım kalmış bir canlıya alma varsa canlı önceki haline döner (bu işinse iş baştan canlıya alınır)
    $yk = Resume-PendingDeployment -Gorev $G
    if ($yk) { if ([string]$G.asama -eq 'canliya_al') { Takildi $G "Canlıya alınamadı: yarım kalmış canlıya alma kurtarılamadı. $yk" }; return }
    if ([string]$G.asama -ne 'canliya_al') { return }
    $h = Ofis-Kaynagi-Esitle "#$($G.id) öncesi"
    if ($h) { Takildi $G "Canlıya alınamadı: $h"; return }
    $temiz = Test-MirrorClean $ayna -IndexDahil
    if ($temiz) { Takildi $G "Canlıya alınamadı: ofisin kaynak deposu temiz değil ($temiz)"; return }
    $onceki = Git-Calistir $ayna @('rev-parse', 'HEAD')
    $zaman = Get-Date
    $yedek = Join-Path $KodKok ('yedek\{0}-{1}-{2}' -f $zaman.ToString('yyyyMMdd-HHmmssfff'), (($G.id -split '-')[0]), ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    $kayit = [pscustomobject][ordered]@{ gorev = [string]$G.id; kat = [string]$KatKimligi; baslik = [string]$G.baslik; zaman = $zaman.ToString('o'); yedek = $yedek; onceki = $onceki; birlestirme = ''
        degisen = @(); eklenen = @(); silinen = @(); atlanan = @(); geri_alindi = $false; dogrulama = ''
        durum = 'hazirlaniyor'; aday = [ordered]@{}; onceki_ozet = [ordered]@{}; aday_klasoru = (Join-Path $yedek 'aday') }
    # Günlük birleştirmeden önce: bundan sonra nerede kesilirse kesilsin açılışta canlı ve ayna önceki haline döner (Resume-PendingDeployment)
    Write-DeploymentJournal $kayit -Suruyor
    # #0297 H03: birleştirme hatası fırlatmaz (-Sessiz); --abort gerçekten çalışır, ayna yarım birleştirmede kalmaz
    $mergeKod = -1
    try {
        Ayna-Git @('merge', '--no-ff', '-m', ("Canlıya: #$($G.id) $($G.baslik)").Replace('"', "'"), [string]$G.dal) -Sessiz | Out-Null
        $mergeKod = $script:GitKod
    } finally {
        $gitYolu = Git-Calistir $ayna @('rev-parse', '--git-path', 'MERGE_HEAD') -Sessiz
        if ($gitYolu -and -not [IO.Path]::IsPathRooted($gitYolu)) { $gitYolu = Join-Path $ayna $gitYolu }
        if ($gitYolu -and (Test-Path -LiteralPath $gitYolu)) { Ayna-Git @('merge', '--abort') -Sessiz | Out-Null }
    }
    if ($mergeKod -ne 0) {
        $kalan = Test-MirrorClean $ayna
        if ($kalan) { Ayna-Git @('reset', '-q', '--hard', $onceki) -Sessiz | Out-Null; $kalan = Test-MirrorClean $ayna }
        if (-not $kalan) { Write-DeploymentJournal $kayit 'geri_alindi' -Bitti }
        $ek = ''; if ($kalan) { $ek = " Ayna temizlenemedi ($kalan); elle denetlenmeli." }
        Takildi $G "Görev dalı ($($G.dal)) ofisin güncel koduyla çakıştı; birleştirilemedi. Dal yeniden ele alınmalı (canlı bu arada değişmiş).$ek"
        return
    }
    $sonraki = Git-Calistir $ayna @('rev-parse', 'HEAD')
    $kayit.birlestirme = $sonraki
    $satirlar = @(((Git-Calistir $ayna @('-c', 'core.quotepath=false', 'diff', '--name-status', '--no-renames', $onceki, $sonraki)) -split "`r?`n") | Where-Object { $_ })
    $degisen = @(); $eklenen = @(); $silinen = @(); $atlanan = @()
    foreach ($s in $satirlar) {
        $p = $s -split "`t"; if ($p.Count -lt 2) { continue }
        $dy = $p[1] -replace '/', '\'
        if (-not (Canliya-Alinir-mi $dy)) { $atlanan += $dy; continue }
        if ($p[0] -eq 'D') { $silinen += $dy } elseif (Test-Path -LiteralPath (Join-Path $KodKok $dy)) { $degisen += $dy } else { $eklenen += $dy }
    }
    $agac = & $script:DeploymentTreeBlobs $ayna $sonraki
    if (-not ($degisen.Count + $eklenen.Count + $silinen.Count)) {
        # #0297 H01: "değişiklik yok" yalnız canlıdaki her canlıya alınır dosya birleştirme commit'iyle bayt bayt aynıysa
        foreach ($e in @($agac.Values)) {
            if (-not (Canliya-Alinir-mi $e.yol)) { continue }
            $c = Join-Path $KodKok $e.yol
            if (-not (Test-Path -LiteralPath $c)) { $eklenen += $e.yol }
            elseif ((& $script:DeploymentBlobId $c) -ne $e.blob) { $degisen += $e.yol }
        }
        if ($degisen.Count) { Gunluk "Görev $($G.id): birleştirme farkı boş ama canlıdaki $($degisen.Count) dosya aynadan farklı; farklar canlıya alınıyor" 'UYARI' }
    }
    $kayit.degisen = @($degisen); $kayit.eklenen = @($eklenen); $kayit.silinen = @($silinen); $kayit.atlanan = @($atlanan)
    if (-not ($degisen.Count + $eklenen.Count + $silinen.Count)) {
        Write-DeploymentJournal $kayit 'canlida' -Bitti
        Ayarla $G 'canliya_alim' ([pscustomobject]@{ durum = 'degisiklik_yok'; zaman = (Simdi); atlanan = @($atlanan) })
        # Dal aynanın main'ine birleşti: Birleştir düğmesi görünmez, teslim kartı "Birleştir" beklemez
        Ayarla $G 'birlestirme' ([pscustomobject][ordered]@{ durum = 'zaten_birlesik'; neden = 'canlıya alınırken aynanın main dalına birleşti'; main_commit = $sonraki; zaman = (Simdi) })
        # Dürüst bitiş (bekleyenler.ps1 > Is-Bitir): sıradaki aşama için onay istendiyse iş "Onayını bekliyor"da kalır;
        # onay yoksa teslim kartı + "tamam" kapısı (teslim.ps1; kapı reddederse de $true döner, iş takılır)
        if (Is-Bitir $G 'canlıya alınacak kod değişikliği yok' ($atlanan -join ', ')) { return }
        Sayac-Artir 'tamamlanan'
        return
    }
    # #0297 H02: aday dosyalar birleştirme commit'inden değişmez bir hazırlık klasörüne alınır (git blob kimliğiyle doğrulanır);
    # canlıya oradan kopyalanır, aynanın çalışma ağacından değil. Özetleri (SHA256) günlüğe ve yayımlanan kayda girer.
    $uyusmaz = @()
    foreach ($dy in @($degisen + $eklenen)) {
        $e = $agac[$dy.ToLowerInvariant()]
        $hd = Join-Path $kayit.aday_klasoru $dy
        New-Item -ItemType Directory -Force (Split-Path -Parent $hd) | Out-Null
        # Extract the exact blob from the merge commit. Binary stdout is copied as bytes; PowerShell redirection transcodes it.
        if (-not $e) { throw "Candidate blob missing: $dy" }
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = (Get-Command git.exe -ErrorAction Stop).Source
        $psi.Arguments = '-C "' + $ayna + '" cat-file blob ' + $e.blob
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $proc = New-Object Diagnostics.Process
        $proc.StartInfo = $psi
        $outFile = $null
        try {
            [void]$proc.Start()
            $errTask = $proc.StandardError.ReadToEndAsync()
            $outFile = [IO.File]::Create($hd)
            $copyTask = $proc.StandardOutput.BaseStream.CopyToAsync($outFile)
            if (-not $copyTask.Wait(60000) -or -not $proc.WaitForExit(60000) -or -not $errTask.Wait(10000)) {
                throw "Git candidate extraction timed out: $dy"
            }
            if ($proc.ExitCode -ne 0) { throw "Git candidate extraction failed: $dy" }
        } finally {
            try { if (-not $proc.HasExited) { $proc.Kill(); [void]$proc.WaitForExit(5000) } } catch {}
            if ($outFile) { $outFile.Dispose() }
            $proc.Dispose()
        }
        if (-not $e -or (& $script:DeploymentBlobId $hd) -ne $e.blob) { $uyusmaz += $dy } else { $kayit.aday[$dy] = Dosya-Ozeti $hd }
    }
    if ($uyusmaz.Count) {
        Ayna-Git @('reset', '-q', '--hard', $onceki) -Sessiz | Out-Null
        Write-DeploymentJournal $kayit 'geri_alindi' -Bitti
        Takildi $G "Canlıya alınamadı: aday dosyalar birleştirme commit'iyle uyuşmuyor ($($uyusmaz -join ', ')); canlıya dokunulmadı, ayna eski haline döndü."
        return
    }
    foreach ($dy in @($degisen + $silinen)) {
        $canliDosya = Join-Path $KodKok $dy
        $kayit.onceki_ozet[$dy] = $null
        if (Test-Path -LiteralPath $canliDosya) { $kayit.onceki_ozet[$dy] = Dosya-Ozeti $canliDosya }
    }
    foreach ($dy in $eklenen) { $kayit.onceki_ozet[$dy] = $null }
    Write-DeploymentJournal $kayit
    foreach ($dy in @($degisen + $silinen)) {
        if ($null -eq $kayit.onceki_ozet[$dy]) { continue }
        $y = Join-Path $yedek $dy; New-Item -ItemType Directory -Force (Split-Path -Parent $y) | Out-Null
        Copy-Item -LiteralPath (Join-Path $KodKok $dy) -Destination $y -Force -ErrorAction Stop
        if ((Dosya-Ozeti $y) -cne [string]$kayit.onceki_ozet[$dy]) { throw "Backup hash mismatch: $dy" }
    }
    Write-DeploymentJournal $kayit 'kopyalaniyor'
    foreach ($dy in @($degisen + $eklenen)) {
        $h2 = Join-Path $KodKok $dy; New-Item -ItemType Directory -Force (Split-Path -Parent $h2) | Out-Null
        Copy-Item -LiteralPath (Join-Path $kayit.aday_klasoru $dy) -Destination $h2 -Force -ErrorAction Stop
        if ($script:DeploymentCopyHook) { & $script:DeploymentCopyHook $dy }
    }
    foreach ($dy in $silinen) { if (Test-Path -LiteralPath (Join-Path $KodKok $dy)) { Remove-Item -LiteralPath (Join-Path $KodKok $dy) -Force -ErrorAction Stop } }
    Write-DeploymentJournal $kayit 'dogrulaniyor'
    Gunluk "Görev $($G.id): canlıya kopyalandı ($($degisen.Count) değişen, $($eklenen.Count) yeni, $($silinen.Count) silinen); doğrulanıyor"
    # Yayımlanacak kayıt canlıdaki baytlarla aynı olmalı: her aday dosya canlıda aynı özette, her silinen dosya yok
    $farkli = @($degisen + $eklenen | Where-Object { $c = Join-Path $KodKok $_; -not (Test-Path -LiteralPath $c) -or (Dosya-Ozeti $c) -cne [string]$kayit.aday[$_] })
    $farkli += @($silinen | Where-Object { Test-Path -LiteralPath (Join-Path $KodKok $_) })
    if ($farkli.Count) { $d = [pscustomobject]@{ gecti = $false; rapor = "Canlıdaki dosyalar adayla uyuşmuyor: $($farkli -join ', ')" } }
    else { $d = Canli-Dogrula (@($degisen + $eklenen + $silinen)) }
    $kayit.dogrulama = $d.rapor
    $rapor = @("# Canlıya alma · #$($G.id)", '', "- Zaman: $($zaman.ToString('dd.MM.yyyy HH:mm'))", "- Dal: $($G.dal) → ayna main ($($sonraki.Substring(0, 8)))", "- Yedek: $yedek",
        "- Değişen: $($degisen -join ', ')", "- Yeni: $($eklenen -join ', ')", "- Silinen: $($silinen -join ', ')", "- Canlıya alınmayan (ayar dosyaları): $($atlanan -join ', ')", '', '## Doğrulama', '', $d.rapor)
    if (-not $d.gecti) {
        $gy = Yedekten-Geri-Yukle $kayit
        Ayna-Git @('reset', '-q', '--hard', $onceki) -Sessiz | Out-Null
        if ($script:GitKod -ne 0) { Gunluk "Görev $($G.id): ayna önceki commit'e alınamadı ($onceki)" 'HATA' }
        if (@($degisen + $eklenen + $silinen | Where-Object { $_ -match '^ofis\\[^\\]+\.ps1$' }).Count) { Panel-Yeniden-Baslat }
        # #0297: geri yükleme doğrulanmadıysa (eksik / başarısız / uyuşmayan dosya) geri alınmış sayılmaz
        $kayit.geri_alindi = [bool]$gy.ok
        $durumSon = 'geri_alindi'; $sonucMetni = 'Doğrulama geçmedi; canlı yedekten geri yüklendi, ayna eski haline döndü.'
        if (-not $gy.ok) {
            $durumSon = 'geri_alma_basarisiz'; Ayarla $kayit 'geri_yukleme' $gy
            $sonucMetni = 'Doğrulama geçmedi; canlı yedekten TAM geri yüklenemedi (eksik: {0}; başarısız: {1}; uyuşmayan: {2}). Canlı elle denetlenmeli.' -f (@($gy.eksik) -join ', '), (@($gy.basarisiz) -join ', '), (@($gy.uyusmayan) -join ', ')
        }
        Write-DeploymentJournal $kayit $durumSon -Bitti
        Metin-Yaz (Join-Path $gk 'canliya-alim.md') (Gizli-Maskele (($rapor + @('', '## Sonuç', '', $sonucMetni)) -join "`n"))
        Ayarla $G 'canliya_alim' ([pscustomobject]@{ durum = $durumSon; zaman = (Simdi); yedek = $yedek; neden = (Kisalt $d.rapor 600) })
        if ($gy.ok) { Takildi $G "Canlıya alma doğrulamadan geçmedi; geri alındı. $(Kisalt $d.rapor 300)" }
        else { Takildi $G (Gizli-Maskele "Canlıya alma doğrulamadan geçmedi ve geri alma tamamlanamadı. $sonucMetni") }
        return
    }
    # Önce yayımlanan kayıt, sonra günlüğün son durumu ve işaretin kaldırılması (arada kesilirse açılışta geri alınır, kayıt da düzeltilir)
    Ayarla $kayit 'durum' 'canlida'
    Json-Yaz $kayit (Canli-Kayit-Yolu)
    Write-DeploymentJournal $kayit 'canlida' -Bitti
    Metin-Yaz (Join-Path $gk 'canliya-alim.md') (Gizli-Maskele (($rapor + @('', '## Sonuç', '', 'Canlıya alındı. Döngü yeni kodu bir sonraki turda yükler; panel sayfaları ve istemler hemen geçerli.')) -join "`n"))
    Ayarla $G 'canliya_alim' ([pscustomobject]@{ durum = 'canlida'; zaman = (Simdi); yedek = $yedek; dosya_sayisi = ($degisen.Count + $eklenen.Count + $silinen.Count); birlestirme = $sonraki.Substring(0, 8) })
    # Dal aynanın main'ine birleşti: Birleştir düğmesi görünmez, teslim kartı "Birleştir" beklemez
    Ayarla $G 'birlestirme' ([pscustomobject][ordered]@{ durum = 'zaten_birlesik'; neden = 'canlıya alınırken aynanın main dalına birleşti'; main_commit = $sonraki; zaman = (Simdi) })
    # Dürüst bitiş (bekleyenler.ps1 > Is-Bitir): ONAY_ISTE doluysa iş "Onayını bekliyor"da kalır, kart açılır (kimliği yeni: kart_sira artar).
    # Onay yoksa teslim kartı + "tamam" kapısı (teslim.ps1); kapı reddederse de $true döner (iş takıldı).
    $script:TeslimReddedildi = $false
    $onayda = Is-Bitir $G 'canlıya alındı' ('{0} dosya · yedek {1}' -f ($degisen.Count + $eklenen.Count + $silinen.Count), (Split-Path -Leaf $yedek))
    if (-not $onayda) { Sayac-Artir 'tamamlanan' }
    $canliMetni = & $script:OfficeTextOrLegacy 'notify.deployed.body' '#{NO}: {COUNT} dosya ofise uygulandı ve doğrulandı. Geri almak için panel ya da durum.ps1 -GeriAl {NO}' @{ NO = (($G.id -split '-')[0]); COUNT = ($degisen.Count + $eklenen.Count + $silinen.Count) }
    if ($script:TeslimReddedildi) { $canliMetni += ' ' + (& $script:OfficeTextOrLegacy 'notify.deployed.cardMissing' 'Teslim kartı eksik olduğu için iş takıldı.') }
    elseif ($onayda) { $canliMetni += ' ' + (& $script:OfficeTextOrLegacy 'notify.deployed.awaitingApproval' 'Sıradaki adım için onayın bekleniyor.') }
    else { $canliMetni += (Teslim-Bildirim-Eki $G) }
    Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployed.title' 'Canlıya alındı: {TITLE}' @{ TITLE = $G.baslik }) -Metin (Teslim-Maskele $canliMetni) -Anahtar "canli-$($G.id)"
    } finally { Unlock-Deployment $kilit }   # try: Lock-Deployment (yukarıda); gövde okunurluk için girintisiz bırakıldı
}
# Son canlıya almayı geri alır (yalnız en sonuncusu: sonrakiler aynı dosyaları değiştirmiş olabilir). Döner: '' ya da hata metni
function Canliya-Alimi-Geri-Al([string]$Id = '', [string]$Neden = 'kullanıcı istedi') {
    # #0297 H02: canlıya almayla aynı kilit (geri alma bir canlıya almanın ortasına girmez)
    $kilit = Lock-Deployment 600
    if (-not $kilit) { return 'Başka bir canlıya alma ya da geri alma sürüyor; biraz sonra yeniden deneyin.' }
    try {
    $pendingError = Resume-PendingDeployment
    if ($pendingError) { return $pendingError }
    $k = Json-Oku (Canli-Kayit-Yolu)
    if (-not $k -or $k.geri_alindi) { return 'Geri alınacak bir canlıya alma yok.' }
    if ($Id -and [string]$k.gorev -ne $Id -and -not ([string]$k.gorev).StartsWith("$Id-")) { return "Son canlıya alma #$((([string]$k.gorev) -split '-')[0]); yalnızca en sonuncusu geri alınabilir." }
    # E05a rollback floor (ADR-01): never below the last release that reads schemaVersion 2 records; the safety net then does not roll back
    if (Get-Command Test-RecordRollbackFloor -ErrorAction SilentlyContinue) {
        $taban = Test-RecordRollbackFloor $k
        if ($taban) { Gunluk $taban 'UYARI'; return $taban }
    }
    $ayna = (Kendini-Ayari).kaynak_deposu
    if (Test-Path -LiteralPath (Join-Path $ayna '.git')) {
        $temiz = Test-MirrorClean $ayna -IndexDahil
        if ($temiz) { return "Rollback refused: mirror is not clean ($temiz)." }
    }
    $gy = Yedekten-Geri-Yukle $k
    $aynaNot = ''
    $aynaCakisti = $false
    if (Test-Path -LiteralPath (Join-Path $ayna '.git')) {
        # #0297 H03: geri alma commit'i hatası fırlatmaz; çakışırsa --abort gerçekten çalışır, ayna REVERT_HEAD ile kalmaz, canlıdan eşitlenir
        $revertKod = -1
        try {
            Ayna-Git @('revert', '--no-edit', '-m', '1', [string]$k.birlestirme) -Sessiz | Out-Null
            $revertKod = $script:GitKod
        } finally {
            $gitYolu = Git-Calistir $ayna @('rev-parse', '--git-path', 'REVERT_HEAD') -Sessiz
            if ($gitYolu -and -not [IO.Path]::IsPathRooted($gitYolu)) { $gitYolu = Join-Path $ayna $gitYolu }
            if ($gitYolu -and (Test-Path -LiteralPath $gitYolu)) { Ayna-Git @('revert', '--abort') -Sessiz | Out-Null }
        }
        if ($revertKod -ne 0) {
            $aynaCakisti = $true
            $kalan = Test-MirrorClean $ayna
            if ($kalan) { Ayna-Git @('reset', '-q', '--hard', 'HEAD') -Sessiz | Out-Null; $kalan = Test-MirrorClean $ayna }
            if ($kalan) { $aynaNot = "ayna temizlenemedi ($kalan); elle denetlenmeli" }
            else { $he = Ofis-Kaynagi-Esitle 'geri alma'; if ($he) { $aynaNot = "geri alma commit'i çakıştı ve ayna eşitlenemedi: $he" } else { $aynaNot = "geri alma commit'i çakıştı; ayna canlıdan eşitlendi" } }
            Gunluk "Canlıya alma geri alınırken ayna: $aynaNot" 'UYARI'
        }
    }
    if (@($k.degisen + $k.eklenen + $k.silinen | Where-Object { $_ -match '^ofis\\[^\\]+\.ps1$' }).Count) { Panel-Yeniden-Baslat -Gecikmeli }
    # #0297: geri yükleme doğrulanmadıysa geri alınmış sayılmaz (güvenlik ağı da başarı saymaz)
    $k.geri_alindi = [bool]$gy.ok
    if ($aynaNot) { Ayarla $k 'ayna_geri_alma' $aynaNot }
    if (-not $gy.ok) { Ayarla $k 'durum' 'geri_alma_basarisiz'; Ayarla $k 'geri_yukleme' $gy } elseif ($k.PSObject.Properties['durum']) { $k.durum = 'geri_alindi' }
    Json-Yaz $k (Canli-Kayit-Yolu)
    Json-Yaz $k (Join-Path ([string]$k.yedek) 'canliya-alim.json')
    $sonDurum = 'geri_alindi'; $metin = $Neden
    if (-not $gy.ok) { $sonDurum = 'geri_alma_basarisiz'; $metin = '{0}; geri yükleme tamamlanamadı (eksik: {1}; başarısız: {2}; uyuşmayan: {3})' -f $Neden, (@($gy.eksik) -join ', '), (@($gy.basarisiz) -join ', '), (@($gy.uyusmayan) -join ', ') }
    $g = Gorev-Oku ([string]$k.gorev)
    if ($g) {
        Ayarla $g 'canliya_alim' ([pscustomobject]@{ durum = $sonDurum; zaman = (Simdi); yedek = [string]$k.yedek; neden = (Gizli-Maskele $metin) })
        Gecmis-Ekle $g 'canlıya alma geri alındı' (Gizli-Maskele $metin)
        if ($aynaCakisti) { Takildi $g ("Rollback Git conflict: " + $aynaNot) }
        Gorev-Kaydet $g
    }
    if (-not $gy.ok) {
        Gunluk "Canlıya alma geri alınamadı (tamamlanmadı): $($k.gorev) ($(Gizli-Maskele $metin))" 'HATA'
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployRolledBack.title' 'Canlıya alma geri alındı: {TITLE}' @{ TITLE = $k.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.numberedText' '#{NO}: {TEXT}' @{ NO = ((([string]$k.gorev) -split '-')[0]); TEXT = (Gizli-Maskele $metin) }) -Anahtar "geri-al-$($k.gorev)" -Onem 'yuksek'
        return (Gizli-Maskele "Geri alma tamamlanamadı: $metin")
    }
    Gunluk "Canlıya alma geri alındı: $($k.gorev) ($Neden)" 'UYARI'
    Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployRolledBack.title' 'Canlıya alma geri alındı: {TITLE}' @{ TITLE = $k.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.numberedText' '#{NO}: {TEXT}' @{ NO = ((([string]$k.gorev) -split '-')[0]); TEXT = $Neden }) -Anahtar "geri-al-$($k.gorev)" -Onem 'yuksek'
    if ($aynaCakisti) { return ("Rollback Git conflict: " + $aynaNot) }
    return ''
    } finally { Unlock-Deployment $kilit }   # try: Lock-Deployment (yukarıda)
}
# Güvenlik ağı: canlıya almadan sonra döngü üst üste hata veriyorsa (ekip.ps1 > Ekip-Dongusu) son canlıya almayı geri al
function Canliya-Alim-Guvenlik-Agi([int]$HataSayisi) {
    if ($HataSayisi -lt 3) { return $false }
    $k = Json-Oku (Canli-Kayit-Yolu)
    if (-not $k -or $k.geri_alindi) { return $false }
    try { if (((Get-Date) - [datetime][string]$k.zaman).TotalMinutes -gt [double](Kendini-Ayari).guvenlik_agi_dk) { return $false } } catch { return $false }
    return ((Canliya-Alimi-Geri-Al '' "döngü canlıya almadan sonra üst üste $HataSayisi kez hata verdi") -eq '')
}
