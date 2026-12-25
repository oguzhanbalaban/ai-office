<#
#0297 Part A: journal recovery and shared deployment lock, entirely in an isolated TEMP tree.
Real Git is used; only verification/notifications are faked. No live paths, agents, network or credentials.
The two-job deployment, immutable staging and merge/revert conflict scenarios are in kendini-gelistirme.test.ps1.
#0297 Part B (end of the suite): H07 rollback with a missing backup (geri_alma_basarisiz, safety net not satisfied, retry),
H06 engine start-up failure inside / outside the safety window, and H06 launcher rollback of an unparsable ortak.ps1 by a
child baslat.ps1 (inside / outside the window, incomplete restore).
Run with Windows PowerShell 5.1: powershell -NoProfile -ExecutionPolicy Bypass -File testler\canliya-alim-butunluk.test.ps1
Copy this test to baseline e4ef7d5 too: missing recovery primitives must fail, never skip or pass with zero assertions.
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$testRoot = Join-Path $env:TEMP ('aie-integrity-' + [guid]::NewGuid().ToString('N'))
$live = Join-Path $testRoot 'office'
$mirror = Join-Path $testRoot 'mirror'
$bom = New-Object Text.UTF8Encoding $true
$prefix = 'Local\AIEkipIntegrity_' + [guid]::NewGuid().ToString('N')
$envKat = $env:AIEKIP_KAT
$script:Total = 0; $script:Failed = 0
# Helper names: only dictionary-registered names are declared here (Dogrula = Test-Validate, as in the other suites).
# Mirror Git calls use the production Git-Calistir (Invoke-Git; throws on a non-zero exit) after ortak.ps1 is loaded.
# The journal fixture is a scriptblock ($newJournal), so this suite declares no new function name (#0300 F2).
function Dogrula([string]$Ad, [bool]$Kosul) {
    $script:Total++
    if ($Kosul) { Write-Host "[GEÇTİ] $Ad" } else { $script:Failed++; Write-Host "[KALDI] $Ad" }
}
try {
    New-Item -ItemType Directory -Force $live, $mirror, (Join-Path $live 'istemler'), (Join-Path $mirror 'istemler') | Out-Null
    foreach ($file in @(Get-ChildItem -LiteralPath $Kaynak -Filter '*.ps1' -File)) {
        $body = [IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8).Replace('Local\AIEkip', $prefix)
        [IO.File]::WriteAllText((Join-Path $live $file.Name), $body, $bom)
    }
    $env:AIEKIP_KAT = ''
    . (Join-Path $live 'ortak.ps1')
    . (Join-Path $live 'kendini.ps1')
    if ($KodKok -ne $live) { throw 'Sandbox isolation failed.' }
    $script:Ayar = [pscustomobject]@{ kendini_gelistirme = [pscustomobject]@{ kaynak_deposu = $mirror } }
    function Bildir {}
    function Gunluk {}
    function Panel-Yeniden-Baslat {}
    function Canli-Dogrula { $script:VerifyCalls++; [pscustomobject]@{ gecti = $script:VerifyOk; rapor = 'fake verification' } }
    $script:VerifyCalls = 0; $script:VerifyOk = $true
    foreach ($name in @('Lock-Deployment', 'Unlock-Deployment', 'Write-DeploymentJournal', 'Resume-PendingDeployment', 'Test-MirrorClean')) {
        Dogrula "required production primitive: $name" ([bool](Get-Command $name -CommandType Function -ErrorAction SilentlyContinue))
    }
    if ($script:Failed) { throw 'Required production primitives are missing.' }
    Git-Calistir $mirror @('init', '-q', '-b', 'main') | Out-Null
    Git-Calistir $mirror @('config', 'core.autocrlf', 'false') | Out-Null
    Git-Calistir $mirror @('config', 'user.name', 'Fixture') | Out-Null
    Git-Calistir $mirror @('config', 'user.email', 'fixture@example.invalid') | Out-Null
    $paths = @('istemler\one.md', 'istemler\two.md')
    foreach ($rel in $paths) { [IO.File]::WriteAllText((Join-Path $mirror $rel), "previous $rel", $bom) }
    Git-Calistir $mirror @('add', '.') | Out-Null
    Git-Calistir $mirror @('commit', '-qm', 'previous') | Out-Null
    $previous = Git-Calistir $mirror @('rev-parse', 'HEAD')
    foreach ($rel in $paths) { [IO.File]::WriteAllText((Join-Path $mirror $rel), "candidate $rel", $bom) }
    Git-Calistir $mirror @('add', '.') | Out-Null
    Git-Calistir $mirror @('commit', '-qm', 'candidate') | Out-Null
    $candidate = Git-Calistir $mirror @('rev-parse', 'HEAD')
    $newJournal = {
        param([string]$Name)
        Git-Calistir $mirror @('reset', '--hard', $candidate) | Out-Null
        $backup = Join-Path $live ('yedek\' + $Name)
        $record = [pscustomobject]@{ gorev = ''; baslik = 'Fixture'; zaman = (Simdi); yedek = $backup; onceki = $previous; birlestirme = $candidate
            degisen = $paths; eklenen = @(); silinen = @(); atlanan = @(); geri_alindi = $false; dogrulama = ''
            durum = 'kopyalaniyor'; aday = [ordered]@{}; onceki_ozet = [ordered]@{}; aday_klasoru = (Join-Path $backup 'aday') }
        foreach ($rel in $paths) {
            foreach ($dir in @($backup, $record.aday_klasoru)) { New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $dir $rel)) | Out-Null }
            [IO.File]::WriteAllText((Join-Path $backup $rel), "previous $rel", $bom)
            Copy-Item -LiteralPath (Join-Path $backup $rel) -Destination (Join-Path $live $rel)
            Copy-Item -LiteralPath (Join-Path $mirror $rel) -Destination (Join-Path $record.aday_klasoru $rel)
            $record.onceki_ozet[$rel] = Dosya-Ozeti (Join-Path $backup $rel)
            $record.aday[$rel] = Dosya-Ozeti (Join-Path $record.aday_klasoru $rel)
        }
        Write-DeploymentJournal $record -Suruyor
        return $record
    }
    $pointer = & $script:DeploymentPointerPath
    Dogrula 'no journal is a strict no-op' ((Resume-PendingDeployment) -eq '' -and -not (Test-Path -LiteralPath $pointer) -and $script:VerifyCalls -eq 0)

    $j = & $newJournal 'partial'
    Copy-Item -LiteralPath (Join-Path $j.aday_klasoru $paths[0]) -Destination (Join-Path $live $paths[0])
    $recovery = Resume-PendingDeployment
    $wrong = @($paths | Where-Object { (Dosya-Ozeti (Join-Path $live $_)) -cne [string]$j.onceki_ozet[$_] })
    Dogrula 'interruption after first copy restores both previous hashes' ($recovery -eq '' -and $wrong.Count -eq 0 -and -not (Test-Path -LiteralPath $pointer))
    Dogrula 'partial recovery resets mirror to previous commit' ((Git-Calistir $mirror @('rev-parse', 'HEAD')) -eq $previous)

    $j = & $newJournal 'complete'
    foreach ($rel in $paths) { Copy-Item -LiteralPath (Join-Path $j.aday_klasoru $rel) -Destination (Join-Path $live $rel) }
    $calls = $script:VerifyCalls
    $recovery = Resume-PendingDeployment
    $published = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'complete copy is verified once and published, without restore' ($recovery -eq '' -and $script:VerifyCalls -eq ($calls + 1) -and $published.durum -eq 'canlida' -and -not (Test-Path -LiteralPath $pointer))
    Dogrula 'published manifest equals every live candidate hash' (@($paths | Where-Object { (Dosya-Ozeti (Join-Path $live $_)) -cne [string]$published.aday.$_ }).Count -eq 0)

    $j = & $newJournal 'deletions'
    Git-Calistir $mirror @('reset', '--hard', $previous) | Out-Null
    Git-Calistir $mirror @('rm', '--', 'istemler/one.md', 'istemler/two.md') | Out-Null
    Git-Calistir $mirror @('commit', '-qm', 'deletions') | Out-Null
    $j.birlestirme = Git-Calistir $mirror @('rev-parse', 'HEAD')
    $j.degisen = @(); $j.silinen = $paths; $j.aday = [pscustomobject]@{}
    foreach ($rel in $paths) { Remove-Item -LiteralPath (Join-Path $live $rel) -Force }
    Write-DeploymentJournal $j
    $calls = $script:VerifyCalls
    $recovery = Resume-PendingDeployment
    $published = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'deletion-only candidate is verified and published with an empty hash map' ($recovery -eq '' -and $script:VerifyCalls -eq ($calls + 1) -and $published.durum -eq 'canlida' -and @($published.silinen).Count -eq 2 -and -not (Test-Path -LiteralPath $pointer))

    $j = & $newJournal 'invalid'
    foreach ($rel in $paths) { Copy-Item -LiteralPath (Join-Path $j.aday_klasoru $rel) -Destination (Join-Path $live $rel) }
    $script:VerifyOk = $false
    $recovery = Resume-PendingDeployment
    $script:VerifyOk = $true
    Dogrula 'fully copied candidate with failed verification restores complete previous tree' ($recovery -eq '' -and @($paths | Where-Object { (Dosya-Ozeti (Join-Path $live $_)) -cne [string]$j.onceki_ozet[$_] }).Count -eq 0)

    $j = & $newJournal 'missing-backup'
    Copy-Item -LiteralPath (Join-Path $j.aday_klasoru $paths[0]) -Destination (Join-Path $live $paths[0])
    Remove-Item -LiteralPath (Join-Path $j.yedek $paths[0]) -Force
    $recovery = Resume-PendingDeployment
    $failedJournal = Json-Oku (Join-Path $j.yedek 'canliya-alim.json')
    Dogrula 'incomplete restore is reported and retains the blocking pointer' ($recovery -and -not $failedJournal.geri_alindi -and $failedJournal.durum -eq 'geri_alma_basarisiz' -and (Test-Path -LiteralPath $pointer))
    [IO.File]::WriteAllText((Join-Path $j.yedek $paths[0]), "previous $($paths[0])", $bom)
    $recovery = Resume-PendingDeployment
    Dogrula 'repaired backup can be retried safely' ($recovery -eq '' -and -not (Test-Path -LiteralPath $pointer))

    $legacy = [pscustomobject]@{ gorev = ''; yedek = (Join-Path $live 'yedek\legacy'); degisen = @(); eklenen = @(); silinen = @() }
    Write-DeploymentJournal $legacy -Suruyor
    $recovery = Resume-PendingDeployment
    Dogrula 'legacy record without hash manifests does not crash or verify' ($recovery -eq '' -and -not (Test-Path -LiteralPath $pointer))

    [IO.File]::AppendAllText((Join-Path $mirror $paths[0]), 'dirty', $bom)
    Git-Calistir $mirror @('add', '.') | Out-Null
    Dogrula 'sync refuses dirty index before copying' ([bool](Ofis-Kaynagi-Esitle 'fixture'))
    Git-Calistir $mirror @('reset', '--hard', $previous) | Out-Null
    foreach ($marker in @('MERGE_HEAD', 'REVERT_HEAD', 'CHERRY_PICK_HEAD')) {
        $markerPath = Join-Path (Join-Path $mirror '.git') $marker
        [IO.File]::WriteAllText($markerPath, $previous + "`n", $bom)
        Dogrula "sync refuses pre-existing $marker" ([bool](Ofis-Kaynagi-Esitle 'fixture'))
        Remove-Item -LiteralPath $markerPath -Force
    }

    # ---------------------------------------------------------------- #0297 Part B: H07 verified rollback, H06 start-up failures
    # The mirror is switched off for these scenarios (no .git): only the live tree, the backup and the published record matter.
    $script:Ayar.kendini_gelistirme.kaynak_deposu = (Join-Path $testRoot 'no-mirror')
    $publishRecord = {
        param([string]$Name, [string[]]$Rel, [double]$AgeMinutes = 0)
        $backup = Join-Path $live ('yedek\' + $Name)
        $rec = [pscustomobject]@{ gorev = ''; baslik = 'Fixture'; zaman = (Get-Date).AddMinutes(-$AgeMinutes).ToString('o'); yedek = $backup; onceki = $previous; birlestirme = $candidate
            degisen = $Rel; eklenen = @(); silinen = @(); atlanan = @(); geri_alindi = $false; dogrulama = ''; durum = 'canlida'; aday = [ordered]@{}; onceki_ozet = [ordered]@{} }
        foreach ($r in $Rel) {
            New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $backup $r)) | Out-Null
            $rec.onceki_ozet[$r] = Dosya-Ozeti (Join-Path $backup $r)
        }
        Json-Yaz $rec (Canli-Kayit-Yolu)
        return $rec
    }
    # H07: one backup file missing -> rollback is reported as failed, never as complete, and the safety net does not count it
    $bk = Join-Path $live 'yedek\h07'
    foreach ($rel in $paths) {
        New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $bk $rel)) | Out-Null
        [IO.File]::WriteAllText((Join-Path $bk $rel), "previous $rel", $bom)
        [IO.File]::WriteAllText((Join-Path $live $rel), "candidate $rel", $bom)
    }
    $null = & $publishRecord 'h07' $paths
    Remove-Item -LiteralPath (Join-Path $bk $paths[1]) -Force
    $msg = Canliya-Alimi-Geri-Al '' 'fixture'
    $pub = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'H07: incomplete rollback returns an error and is recorded geri_alma_basarisiz (geri_alindi false, missing file listed)' ([bool]$msg -and -not $pub.geri_alindi -and $pub.durum -eq 'geri_alma_basarisiz' -and @($pub.geri_yukleme.eksik) -contains $paths[1])
    Dogrula 'H07: the file whose backup exists was restored' ((Dosya-Ozeti (Join-Path $live $paths[0])) -ceq [string]$pub.onceki_ozet.($paths[0]))
    Dogrula 'H07: safety net does not report an incomplete rollback as done' (-not (Canliya-Alim-Guvenlik-Agi 3))
    [IO.File]::WriteAllText((Join-Path $bk $paths[1]), "previous $($paths[1])", $bom)
    $msg = Canliya-Alimi-Geri-Al '' 'fixture retry'
    $pub = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'H07: retry after the backup is repaired completes and verifies every hash' (-not $msg -and $pub.geri_alindi -and @($paths | Where-Object { (Dosya-Ozeti (Join-Path $live $_)) -cne [string]$pub.onceki_ozet.$_ }).Count -eq 0)

    # H06 (engine): a failure before the loop's own try, within the safety window, rolls the last deployment back
    . (Join-Path $live 'rapor.ps1')
    . (Join-Path $live 'ekip.ps1')
    function Bildir {}
    function Gunluk {}
    function Panel-Yeniden-Baslat {}
    function Ayarlari-Yukle { throw 'fixture: settings unreadable' }
    $bk = Join-Path $live 'yedek\h06'
    foreach ($rel in $paths) {
        New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $bk $rel)) | Out-Null
        [IO.File]::WriteAllText((Join-Path $bk $rel), "previous $rel", $bom)
        [IO.File]::WriteAllText((Join-Path $live $rel), "candidate $rel", $bom)
    }
    $null = & $publishRecord 'h06' $paths
    $sonuc = $null; $hata = ''
    try { $sonuc = Ekip-Dongusu -BosBitir } catch { $hata = $_.Exception.Message }
    $pub = Json-Oku (Canli-Kayit-Yolu)
    Dogrula 'H06: start-up failure right after a deployment rolls it back and reloads (yeniden)' ($sonuc -eq 'yeniden' -and -not $hata -and $pub.geri_alindi -and @($paths | Where-Object { (Dosya-Ozeti (Join-Path $live $_)) -cne [string]$pub.onceki_ozet.$_ }).Count -eq 0)
    foreach ($rel in $paths) { [IO.File]::WriteAllText((Join-Path $live $rel), "candidate $rel", $bom) }
    $null = & $publishRecord 'h06' $paths 600
    $sonuc = $null; $hata = ''
    try { $sonuc = Ekip-Dongusu -BosBitir } catch { $hata = $_.Exception.Message }
    Dogrula 'H06: outside the safety window the start-up error is raised and nothing is rolled back' ($hata -match 'fixture: settings unreadable' -and -not (Json-Oku (Canli-Kayit-Yolu)).geri_alindi -and (Get-Content -Raw -LiteralPath (Join-Path $live $paths[0])) -match 'candidate')

    # H06 (launcher): a deployment that leaves ortak.ps1 unparsable is rolled back by baslat.ps1 without ortak.ps1
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $ortakYol = Join-Path $live 'ortak.ps1'
    $iyiOrtak = [IO.File]::ReadAllBytes($ortakYol)
    $bk = Join-Path $live 'yedek\h06b'
    New-Item -ItemType Directory -Force $bk | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $bk 'ortak.ps1'), $iyiOrtak)
    $runBaslat = {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $c = (& $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $live 'baslat.ps1') -BosBitir 2>&1 | Out-String); return [pscustomobject]@{ kod = $LASTEXITCODE; cikti = [string]$c } }
        finally { $ErrorActionPreference = $eap }
    }
    try {
        $null = & $publishRecord 'h06b' @('ortak.ps1') 600
        [IO.File]::WriteAllText($ortakYol, "function Bozuk-Fixture {`r`n    if (`$true) {`r`n", $bom)
        $null = & $runBaslat
        Dogrula 'H06 launcher: outside the safety window a broken ortak.ps1 is left alone' ((Get-Content -Raw -LiteralPath $ortakYol) -match 'Bozuk-Fixture' -and -not (Json-Oku (Canli-Kayit-Yolu)).geri_alindi)
        $null = & $publishRecord 'h06b' @('ortak.ps1')
        $r = & $runBaslat
        $pub = Json-Oku (Canli-Kayit-Yolu)
        Dogrula 'H06 launcher: within the window the previous ortak.ps1 is restored and verified' ((Dosya-Ozeti $ortakYol) -ceq [string]$pub.onceki_ozet.'ortak.ps1' -and $pub.geri_alindi -and $pub.durum -eq 'geri_alindi' -and $pub.baslat_geri_alma)
        Dogrula 'H06 launcher: the restore is recorded in the backup journal too' ([bool](Json-Oku (Join-Path $bk 'canliya-alim.json')).geri_alindi)
        # Incomplete launcher restore (backup missing) -> geri_alma_basarisiz, geri_alindi false
        $null = & $publishRecord 'h06b' @('ortak.ps1')
        [IO.File]::WriteAllText($ortakYol, "function Bozuk-Fixture {`r`n", $bom)
        Remove-Item -LiteralPath (Join-Path $bk 'ortak.ps1') -Force
        $null = & $runBaslat
        $pub = Json-Oku (Canli-Kayit-Yolu)
        Dogrula 'H06 launcher: a restore that cannot complete is recorded as geri_alma_basarisiz, never as rolled back' (-not $pub.geri_alindi -and $pub.durum -eq 'geri_alma_basarisiz' -and @($pub.baslat_geri_alma.geri_yukleme.eksik) -contains 'ortak.ps1')
    } finally { [IO.File]::WriteAllBytes($ortakYol, $iyiOrtak) }
} catch {
    $script:Failed++
    Write-Host ('[KALDI] Unexpected failure: ' + $_.Exception.Message + ' at ' + $_.InvocationInfo.ScriptLineNumber)
} finally {
    $env:AIEKIP_KAT = $envKat
    Write-Host ("Result: {0}/{1}; failures {2}" -f ($script:Total - $script:Failed), $script:Total, $script:Failed)
    # Only the generated sandbox is eligible for recursive cleanup.
    $resolvedRoot = [IO.Path]::GetFullPath($testRoot)
    $tempPrefix = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\aie-integrity-'
    if (-not $Koru -and $resolvedRoot.StartsWith($tempPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $resolvedRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
if ($script:Failed -gt 0 -or $script:Total -eq 0) { exit 1 }
exit 0
