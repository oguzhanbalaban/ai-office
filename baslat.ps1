<#
baslat.ps1 - AI Ekip giriş noktası (Zamanlanmış görev "conhost --headless powershell ..." ile çağırır).

  * Döngü zaten çalışıyor ve kalp atışı tazeyse hemen çıkar (10 dakikada bir gelen bekçi tetikleri böyle biter).
  * Kalp atışı ayarlar.dongu.bekci_dk'dan eskiyse donmuş döngüyü sonlandırır ve yerine geçer.
  * Betikler değişirse döngü kendini yeni sürümle yeniden yükler.

Elle deneme:
  powershell -NoProfile -ExecutionPolicy Bypass -File baslat.ps1 -Konsol -BosBitir
#>
param([switch]$Konsol, [int]$AdimSiniri = 0, [switch]$BosBitir)
$ErrorActionPreference = 'Stop'
$script:Konsol = [bool]$Konsol

# Claude masaüstü uygulamasından devralınan değişkenler arka plandaki claude.exe'yi bozar (401); temizle.
$adlar = @(Get-ChildItem env: | Where-Object { $_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { $_.Name })
foreach ($a in $adlar) { Remove-Item -LiteralPath "env:$a" -ErrorAction SilentlyContinue }
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

# ---------------------------------------------------------------- #0297 H06: launcher-level rollback (no ortak.ps1 dependency)
# A deployment that breaks module loading (ortak.ps1 / rapor.ps1 / ekip.ps1 cannot be parsed or dot-sourced) stops every start
# before ekip.ps1's safety net exists, so live stayed broken. This block uses only built-in cmdlets and .NET, reads the deployment
# record (durum\son-canliya-alim.json, or the in-progress journal named by yedek\canliya-alim-suruyor.json) and restores the backed
# up files with the same rules as kendini.ps1 > Yedekten-Geri-Yukle, then verifies them against onceki_ozet. It runs when:
#   * the modules fail to load, and the last deployment is within kendini_gelistirme.guvenlik_agi_dk (default 60 min), or an
#     in-progress journal exists; or
#   * the process ended with an error within BootEarlySeconds of its start for the 2nd consecutive time for the same deployment.
# It holds the deployment mutex (Local\AIEkipCanliyaAlim) and re-reads the record under it. An incomplete restore is recorded as
# geri_alma_basarisiz (geri_alindi = $false), never as complete. For an in-progress journal only the files are restored and the
# journal keeps its non-final state, so Resume-PendingDeployment finishes it (mirror reset, notification) once the code loads.
# The mirror is not touched here; the next Ofis-Kaynagi-Esitle commits the restored live tree to it.
# Script blocks only (no new function names). Returns [pscustomobject]@{ ok; calisti; mesaj; geri_yukleme }.
$script:BootRoot = $PSScriptRoot
$script:BootStart = Get-Date
$script:BootEarlySeconds = 180
$script:EarlyRestoreResult = $null
$script:BootJsonRead = {
    param([string]$Yol)
    foreach ($a in @($Yol, "$Yol.bak")) {
        try { if ([IO.File]::Exists($a)) { $t = [IO.File]::ReadAllText($a, (New-Object Text.UTF8Encoding $false)).TrimStart([char]0xFEFF); if ($t.Trim()) { return ($t | ConvertFrom-Json) } } } catch {}
    }
    return $null
}
$script:BootJsonWrite = {
    param($Nesne, [string]$Yol)
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Yol))
    $tmp = "$Yol.$PID.tmp"
    [IO.File]::WriteAllText($tmp, ($Nesne | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding $false))
    if ([IO.File]::Exists($Yol)) { [IO.File]::Replace($tmp, $Yol, "$Yol.bak") } else { [IO.File]::Move($tmp, $Yol) }
}
$script:BootLog = {
    param([string]$Mesaj, [string]$Seviye = 'UYARI')
    try {
        $gk = Join-Path $script:BootRoot 'gunluk'; [void][IO.Directory]::CreateDirectory($gk)
        [IO.File]::AppendAllText((Join-Path $gk ('ekip-{0}.log' -f (Get-Date).ToString('yyyyMMdd'))), ('{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Seviye, $Mesaj) + "`r`n", (New-Object Text.UTF8Encoding $false))
    } catch {}
}
$script:EarlyRestore = {
    param([string]$Neden)
    $r = [pscustomobject]@{ ok = $false; calisti = $false; mesaj = ''; geri_yukleme = $null }
    $kok = $script:BootRoot
    $kayitYol = Join-Path $kok 'durum\son-canliya-alim.json'
    $isaret = Join-Path $kok 'yedek\canliya-alim-suruyor.json'
    $mutex = New-Object Threading.Mutex($false, 'Local\AIEkipCanliyaAlim')
    $al = $false
    # No wait: a held lock means a deployment or rollback is running right now and the failure may be its half-copied state; that
    # process finishes or rolls back itself (journal). An abandoned lock (the deployer died) counts as acquired.
    try { $al = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $al = $true }
    if (-not $al) { $mutex.Dispose(); $r.mesaj = 'deployment lock busy (a deployment is running)'; return $r }
    try {
        # Record under the lock: an unfinished journal first, otherwise the published record
        $k = $null; $gunlukYol = ''
        $p = & $script:BootJsonRead $isaret
        if ($p -and [string]$p.kayit) {
            $j = & $script:BootJsonRead ([string]$p.kayit)
            if ($j -and @('canlida', 'geri_alindi') -notcontains [string]$j.durum) { $k = $j; $gunlukYol = [string]$p.kayit }
        }
        if (-not $k) {
            $k = & $script:BootJsonRead $kayitYol
            if (-not $k) { $r.mesaj = 'no deployment record'; return $r }
            if ($k.geri_alindi -eq $true) { $r.mesaj = 'last deployment already rolled back'; return $r }
            $dk = 60
            $ay = & $script:BootJsonRead (Join-Path $kok 'ayarlar.json')
            try { if ($ay -and $ay.kendini_gelistirme -and $null -ne $ay.kendini_gelistirme.guvenlik_agi_dk) { $dk = [double]$ay.kendini_gelistirme.guvenlik_agi_dk } } catch {}
            $yas = [double]::MaxValue
            try { $yas = ((Get-Date) - [datetime][string]$k.zaman).TotalMinutes } catch {}
            if ($yas -gt $dk) { $r.mesaj = 'last deployment is outside the safety window'; return $r }
        }
        $yedek = [string]$k.yedek
        if (-not $yedek -or -not [IO.Directory]::Exists($yedek)) { $r.mesaj = 'backup folder of the last deployment is missing'; return $r }
        $r.calisti = $true
        $ozetAl = { param([string]$Y) $fs = [IO.File]::OpenRead($Y); try { return ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($fs))) } finally { $fs.Dispose() } }
        $oo = $null
        if ($k.PSObject.Properties['onceki_ozet'] -and $null -ne $k.onceki_ozet) { $oo = $k.onceki_ozet }
        $gy = [pscustomobject]@{ ok = $false; eksik = @(); basarisiz = @(); uyusmayan = @() }
        foreach ($g in @($k.eklenen)) {
            if (-not $g) { continue }
            $h = Join-Path $kok $g
            try { if ([IO.File]::Exists($h)) { Remove-Item -LiteralPath $h -Force -ErrorAction Stop } } catch { $gy.basarisiz += [string]$g }
        }
        foreach ($g in @(@($k.degisen) + @($k.silinen))) {
            if (-not $g) { continue }
            $h = Join-Path $kok $g
            $op = $null; if ($oo) { $op = $oo.PSObject.Properties[[string]$g] }
            if ($op -and $null -eq $op.Value) {
                try { if ([IO.File]::Exists($h)) { Remove-Item -LiteralPath $h -Force -ErrorAction Stop } } catch { $gy.basarisiz += [string]$g }
                continue
            }
            if ($op -and [IO.File]::Exists($h)) { $s = ''; try { $s = & $ozetAl $h } catch {}; if ($s -and $s -ceq [string]$op.Value) { continue } }
            $y = Join-Path $yedek $g
            if (-not [IO.File]::Exists($y)) { $gy.eksik += [string]$g; continue }
            try { [void][IO.Directory]::CreateDirectory((Split-Path -Parent $h)); Copy-Item -LiteralPath $y -Destination $h -Force -ErrorAction Stop } catch { $gy.basarisiz += [string]$g }
        }
        if ($oo) {
            foreach ($op in @($oo.PSObject.Properties)) {
                $h = Join-Path $kok $op.Name
                $s = ''; if ([IO.File]::Exists($h)) { try { $s = & $ozetAl $h } catch { $s = '?' } }
                $beklenen = ''; if ($null -ne $op.Value) { $beklenen = [string]$op.Value }
                if ($s -cne $beklenen -and $gy.uyusmayan -notcontains $op.Name) { $gy.uyusmayan += [string]$op.Name }
            }
        }
        $gy.ok = (-not $gy.eksik.Count -and -not $gy.basarisiz.Count -and -not $gy.uyusmayan.Count)
        $r.geri_yukleme = $gy
        $r.ok = $gy.ok
        $not = [pscustomobject][ordered]@{ zaman = (Get-Date).ToString('o'); pid = $PID; neden = $Neden; geri_yukleme = $gy
            ayna = 'mirror not changed by the launcher; the next mirror sync commits the restored live tree' }
        if ($k.PSObject.Properties['baslat_geri_alma']) { $k.baslat_geri_alma = $not } else { $k | Add-Member -NotePropertyName baslat_geri_alma -NotePropertyValue $not }
        if ($gunlukYol) {
            # In-progress journal: files only; Resume-PendingDeployment completes it (state, mirror, task, notification)
            & $script:BootJsonWrite $k $gunlukYol
        } else {
            $durum = 'geri_alindi'; if (-not $gy.ok) { $durum = 'geri_alma_basarisiz' }
            if ($k.PSObject.Properties['durum']) { $k.durum = $durum } else { $k | Add-Member -NotePropertyName durum -NotePropertyValue $durum }
            if ($k.PSObject.Properties['geri_alindi']) { $k.geri_alindi = [bool]$gy.ok } else { $k | Add-Member -NotePropertyName geri_alindi -NotePropertyValue ([bool]$gy.ok) }
            & $script:BootJsonWrite $k $kayitYol
            & $script:BootJsonWrite $k (Join-Path $yedek 'canliya-alim.json')
        }
        $r.mesaj = ('#{0}: {1}' -f ((([string]$k.gorev) -split '-')[0]), $(if ($gy.ok) { 'the launcher restored the previous files' } else { 'the launcher could not restore every file (missing: ' + (@($gy.eksik) -join ', ') + '; failed: ' + (@($gy.basarisiz) -join ', ') + '; mismatched: ' + (@($gy.uyusmayan) -join ', ') + ')' }))
        & $script:BootLog ('Launcher rollback after a start failure ({0}): {1}' -f $Neden, $r.mesaj) $(if ($gy.ok) { 'UYARI' } else { 'HATA' })
        return $r
    } finally { try { $mutex.ReleaseMutex() } catch {}; $mutex.Dispose() }
}
# Consecutive early failures for the same deployment (durum\baslat-erken-cikis.json { yedek, sayi, zaman })
$script:EarlyExitCount = {
    param([switch]$Sifirla)
    $y = Join-Path $script:BootRoot 'durum\baslat-erken-cikis.json'
    if ($Sifirla) { foreach ($f in @($y, "$y.bak")) { try { if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) } } catch {} }; return 0 }
    $k = & $script:BootJsonRead (Join-Path $script:BootRoot 'durum\son-canliya-alim.json')
    $yedek = ''; if ($k) { $yedek = [string]$k.yedek }
    $c = & $script:BootJsonRead $y
    $n = 1; if ($c -and [string]$c.yedek -eq $yedek) { $n = [int]$c.sayi + 1 }
    try { & $script:BootJsonWrite ([pscustomobject][ordered]@{ yedek = $yedek; sayi = $n; zaman = (Get-Date).ToString('o') }) $y } catch {}
    return $n
}

# Dot-invoked (". $script:BootLoadModules"), so the modules land in this script's scope, as a plain dot-source would.
$script:BootLoadModules = {
    . (Join-Path $script:BootRoot 'ortak.ps1')
    . (Join-Path $script:BootRoot 'rapor.ps1')
    . (Join-Path $script:BootRoot 'ekip.ps1')
}
# Load; on failure roll back the last deployment (launcher level) and load once more. Without a successful restore the original
# error is rethrown (the process ends as before).
$script:BootLoadOrRestore = {
    try { . $script:BootLoadModules }
    catch {
        $yuklemeHatasi = $_
        & $script:BootLog ('Modules could not be loaded: ' + $yuklemeHatasi.Exception.Message) 'HATA'
        $script:EarlyRestoreResult = & $script:EarlyRestore ('modules could not be loaded: ' + $yuklemeHatasi.Exception.Message)
        if (-not $script:EarlyRestoreResult.ok) { throw $yuklemeHatasi }
        . $script:BootLoadModules
    }
}

. $script:BootLoadOrRestore
Ayarlari-Yukle

function Kalp-Yasi-Dk {
    $k = Json-Oku (Join-Path $YolDurum 'kalp.json')
    if (-not $k -or -not $k.zaman) { return [pscustomobject]@{ dk = 9999; pid = 0 } }
    return [pscustomobject]@{ dk = ((Get-Date) - [datetime]$k.zaman).TotalMinutes; pid = [int]$k.pid }
}

# Şirket binası: ana kat (bu görev) açık alt katların döngülerini de ayakta tutar (ortak.ps1 > Bina-Bekcisi)
if ($KatKimligi -eq 'ana') { try { Bina-Bekcisi } catch { Gunluk "Bina bekçisi hatası: $($_.Exception.Message)" 'UYARI' } }
# Her katın kendi döngü kilidi var (ana: Local\AIEkipDongusu, diğerleri: Local\AIEkipDongusu_<kat>)
$mutex = New-Object Threading.Mutex($false, (Kat-Dongu-Kilidi $KatKimligi))
$sahip = $false
try { $sahip = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $sahip = $true }

if (-not $sahip) {
    $kalp = Kalp-Yasi-Dk
    if ($kalp.dk -lt [double]$Ayar.dongu.bekci_dk) { exit 0 }   # döngü sağlıklı
    # Uyku/hazırda bekletmeden yeni uyanmış olabilir: kendine gelmesi için bekle, tekrar bak
    Start-Sleep -Seconds 90
    $kalp = Kalp-Yasi-Dk
    if ($kalp.dk -lt [double]$Ayar.dongu.bekci_dk) { exit 0 }
    Gunluk ('Bekçi: kalp atışı {0:N0} dk önce; döngü (PID {1}) donmuş sayılıp yeniden başlatılıyor' -f $kalp.dk, $kalp.pid) 'UYARI'
    if ($kalp.pid -gt 0 -and $kalp.pid -ne $PID -and (Get-Process -Id $kalp.pid -ErrorAction SilentlyContinue)) {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $kalp.pid 2>&1 | Out-Null } catch {} finally { $ErrorActionPreference = $eap }
    }
    try { $sahip = $mutex.WaitOne(60000) } catch [Threading.AbandonedMutexException] { $sahip = $true }
    if (-not $sahip) { Gunluk 'Bekçi: döngü kilidi alınamadı; çıkılıyor' 'HATA'; exit 1 }
    Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.watchdogRestart.title' '{OFFICE} yeniden başlatıldı' @{ OFFICE = (Ofis-Adi) }) -Metin (& $script:OfficeTextOrLegacy 'notify.watchdogRestart.body' 'Döngü {MINUTES} dakikadır yanıt vermiyordu; bekçi yeniden başlattı.' @{ MINUTES = ('{0:N0}' -f $kalp.dk) }) -Anahtar 'bekci' -Onem 'yuksek'
}

try {
    # #0297 H06: the launcher rolled the last deployment back because the modules did not load; tell the user (high priority)
    if ($script:EarlyRestoreResult -and $script:EarlyRestoreResult.calisti) {
        try { Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployRolledBack.title' 'Canlıya alma geri alındı: {TITLE}' @{ TITLE = (Ofis-Adi) }) -Metin ([string]$script:EarlyRestoreResult.mesaj) -Anahtar 'baslat-geri-al' -Onem 'yuksek' } catch {}
    }
    # Reconcile before reloading potentially half-copied modules. Ekip-Dongusu repeats this before mirror initialization.
    # No pointer (including installations with only legacy records) is a strict no-op.
    $yk = Resume-PendingDeployment
    if ($yk) { throw "Pending deployment recovery failed: $yk" }
    $sonuc = 'yeniden'
    while ($sonuc -eq 'yeniden') {
        $yk = Resume-PendingDeployment
        if ($yk) { throw "Pending deployment recovery failed: $yk" }
        # Her turda betikleri yeniden yükle: güncellenen sürüm yeniden başlatmaya gerek kalmadan devreye girer
        # (#0297 H06: a reload that fails right after a deployment rolls it back at launcher level and loads the previous code)
        $script:EarlyRestoreResult = $null
        . $script:BootLoadOrRestore
        if ($script:EarlyRestoreResult -and $script:EarlyRestoreResult.calisti) {
            Gunluk ('Betikler yüklenemedi; son canlıya alma başlatıcıda geri alındı: ' + [string]$script:EarlyRestoreResult.mesaj) 'UYARI'
            try { Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployRolledBack.title' 'Canlıya alma geri alındı: {TITLE}' @{ TITLE = (Ofis-Adi) }) -Metin ([string]$script:EarlyRestoreResult.mesaj) -Anahtar 'baslat-geri-al' -Onem 'yuksek' } catch {}
        }
        $sonuc = Ekip-Dongusu -AdimSiniri $AdimSiniri -BosBitir:$BosBitir
    }
    Gunluk "Döngü sona erdi ($sonuc)"
} catch {
    $cokus = $_
    $cokusMesaji = [string]$_.Exception.Message
    Gunluk "Döngü çöktü: $cokusMesaji" 'HATA'
    # #0297 H06: the 2nd consecutive early exit (within BootEarlySeconds of start) for the same deployment rolls it back at launcher
    # level, even when the engine's own safety net could not run. A busy deployment lock is a wait, not a failure.
    if (((Get-Date) - $script:BootStart).TotalSeconds -lt $script:BootEarlySeconds -and $cokusMesaji -notmatch 'locked by another process') {
        try {
            $erken = & $script:EarlyExitCount
            if ($erken -ge 2) {
                $gr = & $script:EarlyRestore ("loop ended with an error $erken times within $($script:BootEarlySeconds) s of start: $cokusMesaji")
                if ($gr.calisti) {
                    & $script:EarlyExitCount -Sifirla | Out-Null
                    try { Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.deployRolledBack.title' 'Canlıya alma geri alındı: {TITLE}' @{ TITLE = (Ofis-Adi) }) -Metin ([string]$gr.mesaj) -Anahtar 'baslat-geri-al' -Onem 'yuksek' } catch {}
                }
            }
        } catch { & $script:BootLog ('Launcher early-exit check failed: ' + $_.Exception.Message) 'HATA' }
    }
    throw $cokus
} finally {
    if (((Get-Date) - $script:BootStart).TotalSeconds -ge $script:BootEarlySeconds) { try { & $script:EarlyExitCount -Sifirla | Out-Null } catch {} }
    Kalp 'durdu'
    try { $mutex.ReleaseMutex() } catch {}
    $mutex.Dispose()
}
