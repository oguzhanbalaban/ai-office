<#
otomatik-birlestir.test.ps1 - #0360: automatic merge of accepted project jobs (birlestir.ps1 > InvokeAutoMerge).
Offline: no agent is called, the live office and real repositories are not touched. A sandbox under %TEMP% holds a copy of the engine,
a temporary git repository (main) and a fake bare remote. Needs: git.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\otomatik-birlestir.test.ps1 [-Kaynak <script folder>] [-Koru]

  F  full path: tamamla -> tamam + waiting mark -> merged, one message; already merged branch
  R  refusals: failing tests, conflict, no test command, dirty main, main moved during the trial; no repeat; manual retry
  B  busy repository: no message, later one final message
  C  cancelled / closed: before the merge, while busy, while the tests run
  A  approval cards: approve (with a linked job), reject, close
  P  bypass: missing reviewer approval or KABUL, approval gate off
  S  settings: defaults, both switches, own code, unreadable projeler.json, DURDUR
  L  the job lock is held during the merge and free afterwards
  E  an unexpected error does not stop the other jobs
  O  reopened job, old completed job, recorded result with an open mark
  D  the real main loop (Ekip-Dongusu -BosBitir)
  U  the remote is unchanged, no temporary worktree is left
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-otomatik-birlestir-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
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
function Gt {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $o = & git @args 2>&1 | ForEach-Object { "$_" }; $script:GtKod = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    return ((@($o) -join "`n").Trim())
}

# ---- sandbox
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
# No test prompt may reach a real provider
if ($ayarJ.PSObject.Properties['model_routing']) { $ayarJ.PSObject.Properties.Remove('model_routing') }
# Both switches must be missing: the default is what is tested
if ($ayarJ.PSObject.Properties['birlestir']) { $ayarJ.PSObject.Properties.Remove('birlestir') }
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
$ayarJ.bildirim.ayni_bildirim_arasi_dk = 0   # a repeated message must not be hidden by the suppression window
$ayarJ.dongu.adim_arasi_sn = 0
$settingsFile = Join-Path $kum 'ayarlar.json'
$settingsText = $ayarJ | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($settingsFile, $settingsText, $bom)
$uye = { param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad işleri" } }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'gelistirici' 'Full-Stack Developer')) }) | ConvertTo-Json -Depth 5), $bom)
$repo = Join-Path $ust 'depo'
$uzak = Join-Path $ust 'uzak.git'
$projectsFile = Join-Path $kum 'projeler.json'
$projectsText = ([pscustomobject]@{ projeler = @(
            [pscustomobject]@{ ad = 'test'; klasor = $repo; temel_dal = 'main' }
            [pscustomobject]@{ ad = 'ofis-kendi'; klasor = 'C:\yok\ayna'; kendi = $true }
            [pscustomobject]@{ ad = 'switched-off'; klasor = 'C:\yok\off'; otomatik_birlestir = $false }) }) | ConvertTo-Json -Depth 5
[IO.File]::WriteAllText($projectsFile, $projectsText, $bom)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle

# ---- repository and fake remote
New-Item -ItemType Directory -Force $repo | Out-Null
[void](Gt init -q $repo)
[void](Gt -C $repo symbolic-ref HEAD refs/heads/main)
foreach ($c in @(@('user.name', 'Test'), @('user.email', 'test@localhost'), @('core.autocrlf', 'false'))) { [void](Gt -C $repo config $c[0] $c[1]) }
function Yaz([string]$Goreli, [string]$Metin) { [IO.File]::WriteAllText((Join-Path $repo $Goreli), $Metin, $utf8) }
Yaz 'kontrol.cmd' "@echo off`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n"
Yaz 'c.txt' "ana`n"
[void](Gt -C $repo add -A); [void](Gt -C $repo commit -q -m ilk)
[void](Gt init -q --bare $uzak)
[void](Gt -C $repo remote add origin $uzak)
[void](Gt -C $repo push -q origin main)   # set-up only
$uzakOnce = Gt -C $uzak for-each-ref
function Main { return (Gt -C $repo rev-parse refs/heads/main) }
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

# ---- helpers (script blocks)
# Round reports of an accepted job; $Skip leaves one of them out
$writeReports = {
    param([string]$Id, [string]$Skip = '')
    $tk = Join-Path (Gorev-Klasoru $Id) 'tur1'
    New-Item -ItemType Directory -Force $tk | Out-Null
    if ($Skip -ne 'denetim') { Metin-Yaz (Join-Path $tk 'denetim.md') "KARAR: ONAY`n" }
    if ($Skip -ne 'kabul') { Metin-Yaz (Join-Path $tk 'kabul.md') "KARAR: KABUL`n" }
}
# An accepted job with its reports, marked by the engine itself
$newWaitingJob = {
    param([string]$Id, [hashtable]$Extra = @{})
    $job = Test-Gorevi $Id $Extra
    & $writeReports $Id
    [void](& $script:SetAutoMergeWaiting $job)
    Gorev-Kaydet $job
    return (Gorev-Oku $Id)
}
# A job at the commit stage with a real work tree and one new file
$newCommitJob = {
    param([string]$Id, [string]$File, [string]$Skip = '')
    $job = Test-Gorevi $Id @{ asama = 'tamamla'; dal = ''; commit = '' }
    & $writeReports $Id $Skip
    $problem = Calisma-Agaci-Kur $job
    if ($problem) { throw "Work tree of ${Id}: $problem" }
    Gorev-Kaydet $job
    [IO.File]::WriteAllText((Join-Path $job.calisma_klasoru $File), "$Id`n", $utf8)
    return (Gorev-Oku $Id)
}
$messagesOf = {
    param([string]$Id)
    $f = Join-Path $YolDurum 'bildirimler.jsonl'
    if (-not (Test-Path -LiteralPath $f)) { return }
    foreach ($line in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) {
        if (-not $line.Trim()) { continue }
        $m = $line | ConvertFrom-Json
        if ([string]$m.baslik -ceq "Task completed: Test $Id") { [string]$m.metin }
    }
}
$stateOf = { param([string]$Id) return [string](Birlestir-Alan (Birlestir-Alan (Gorev-Oku $Id) 'autoMerge') 'state') }
$branchExists = { param([string]$Id) [void](Gt -C $repo rev-parse --verify --quiet "refs/heads/ekip/$Id"); return ($script:GtKod -eq 0) }
$inMain = { param([string]$File) [void](Gt -C $repo cat-file -e "refs/heads/main:$File"); return ($script:GtKod -eq 0) }
$setSettings = {
    param([hashtable]$Change = @{})
    $s = $settingsText | ConvertFrom-Json
    foreach ($k in $Change.Keys) { Ayarla $s $k $Change[$k] }
    [IO.File]::WriteAllText($settingsFile, ($s | ConvertTo-Json -Depth 12), $bom)
    Ayarlari-Yukle
}
$hint = 'with Merge in the panel'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$tryLock = Join-Path $ust 'try-lock.ps1'
[IO.File]::WriteAllText($tryLock, @'
param([string]$Name, [string]$Out)
$m = New-Object Threading.Mutex($false, $Name)
$ok = $false
try { $ok = $m.WaitOne(0) } catch [Threading.AbandonedMutexException] { $ok = $true }
if ($ok) { $m.ReleaseMutex() }
[IO.File]::WriteAllText($Out, [string]$ok)
'@, $bom)
$holdLock = Join-Path $ust 'hold-lock.ps1'
[IO.File]::WriteAllText($holdLock, @'
param([string]$Name, [string]$Ready, [string]$Release)
$m = New-Object Threading.Mutex($false, $Name)
if (-not $m.WaitOne(10000)) { exit 1 }
[IO.File]::WriteAllText($Ready, 'ok')
$end = (Get-Date).AddSeconds(180)
while ((Get-Date) -lt $end -and -not [IO.File]::Exists($Release)) { Start-Sleep -Milliseconds 200 }
$m.ReleaseMutex()
'@, $bom)
$cancelJob = Join-Path $ust 'cancel-job.ps1'
[IO.File]::WriteAllText($cancelJob, @'
param([string]$Path)
$u = New-Object Text.UTF8Encoding $false
$j = [IO.File]::ReadAllText($Path, $u) | ConvertFrom-Json
$j.asama = 'iptal'
[IO.File]::WriteAllText($Path, ($j | ConvertTo-Json -Depth 12), $u)
Start-Sleep -Seconds 90
'@, $bom)
$holder = $null; $releaseFile = Join-Path $ust 'release'

try {
    # ------------------------------------------------------------ F
    Write-Host ''; Write-Host 'F: full path'
    $m0 = Main
    $g = & $newCommitJob '9801-full' 'full.txt'
    Gorev-Ilerlet $g
    $g = Gorev-Oku '9801-full'
    Dogrula 'after the commit: tamam, waiting mark on disk, no message yet, main unchanged' ($g.asama -eq 'tamam' -and (& $stateOf '9801-full') -ceq 'waiting' -and @(& $messagesOf '9801-full').Count -eq 0 -and (Main) -eq $m0) "$($g.asama) $($g.son_hata)"
    & $script:InvokeAutoMerge
    $g = Gorev-Oku '9801-full'; $m1 = Main; $msg = @(& $messagesOf '9801-full')
    Dogrula 'merged into the local main, job still tamam' ($m1 -ne $m0 -and (& $inMain 'full.txt') -and $g.asama -eq 'tamam')
    Dogrula 'record: birlestirildi, main commit, 3/3, mark done' ($g.birlestirme.durum -eq 'birlestirildi' -and $g.birlestirme.main_commit -eq $m1 -and [int]$g.birlestirme.gecen -eq 3 -and [int]$g.birlestirme.toplam -eq 3 -and (& $stateOf '9801-full') -ceq 'done')
    $events = @(@($g.gecmis) | ForEach-Object { [string]$_.olay })
    Dogrula 'history keeps both the commit and the merge' ($events -contains 'commit edildi' -and $events -contains 'Birleştir: main''e birleştirildi') ($events -join ' | ')
    Dogrula 'exactly one message, with 3/3 and without a request to press Merge' ($msg.Count -eq 1 -and (Var-mi $msg[0] '3/3 tests passed') -and -not (Var-mi $msg[0] $hint)) ($msg -join ' || ')
    & $script:InvokeAutoMerge
    Dogrula 'a second pass changes nothing and sends nothing' ((Main) -eq $m1 -and @(& $messagesOf '9801-full').Count -eq 1)

    [void](& $newWaitingJob '9802-already' @{ dal = 'ekip/9801-full' })
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9802-already')
    Dogrula 'already merged branch: one message without an invented count, main unchanged' ((Gorev-Oku '9802-already').birlestirme.durum -eq 'zaten_birlesik' -and (Main) -eq $m1 -and $msg.Count -eq 1 -and (Var-mi $msg[0] 'already in main') -and -not (Var-mi $msg[0] 'tests passed')) ($msg -join ' || ')

    # ------------------------------------------------------------ R
    Write-Host ''; Write-Host 'R: refusals'
    Dal-Kur 'ekip/9811-failing' { Yaz 'failing.cmd' "@echo off`r`necho [KALDI] x`r`necho Sonuc: 2/3 denetim gecti`r`nexit /b 1`r`n" }
    Dal-Kur 'ekip/9812-conflict' { Yaz 'c.txt' "dal`n" }
    Dal-Kur 'ekip/9813-nocommand' { Yaz 'nocommand.txt' "x`n" }
    Dal-Kur 'ekip/9814-dirty' { Yaz 'dirty.txt' "x`n" }
    Yaz 'c.txt' "ana-2`n"; [void](Gt -C $repo commit -q -am 'main c.txt')
    $cases = @(
        @{ id = '9811-failing'; extra = @{ dogrulama = @('failing.cmd') }; text = '2/3' }
        @{ id = '9812-conflict'; extra = @{}; text = 'c.txt' }
        @{ id = '9813-nocommand'; extra = @{ dogrulama = @() }; text = 'Test komutu tanımlı değil' }
        @{ id = '9814-dirty'; extra = @{}; text = 'kaydedilmemiş' })
    foreach ($case in $cases) {
        $cid = [string]$case.id
        [void](& $newWaitingJob $cid $case.extra)
        $dirty = ($cid -eq '9814-dirty')
        if ($dirty) { Yaz 'c.txt' "unsaved`n" }
        $m0 = Main; $tree0 = Gt -C $repo status --porcelain
        & $script:InvokeAutoMerge
        $g = Gorev-Oku $cid; $msg = @(& $messagesOf $cid)
        Dogrula "${cid}: refused, main commit and files unchanged, branch kept, still tamam" ($g.birlestirme.durum -eq 'reddedildi' -and (Main) -eq $m0 -and (Gt -C $repo status --porcelain) -ceq $tree0 -and (& $branchExists $cid) -and $g.asama -eq 'tamam') "$($g.birlestirme.durum)"
        Dogrula "${cid}: one message with the reason and the way to retry" ($msg.Count -eq 1 -and (Var-mi $msg[0] 'Not merged:') -and (Var-mi $msg[0] ([string]$case.text)) -and (Var-mi $msg[0] $hint)) ($msg -join ' || ')
        if ($dirty) {
            Dogrula 'dirty main: the unsaved change is still there' ([IO.File]::ReadAllText((Join-Path $repo 'c.txt')) -ceq "unsaved`n")
            [void](Gt -C $repo checkout -- c.txt)
        }
        & $script:InvokeAutoMerge
        Dogrula "${cid}: no automatic retry and no second message" ((Main) -eq $m0 -and @(& $messagesOf $cid).Count -eq 1 -and (& $stateOf $cid) -ceq 'done')
    }
    $s = Is-Birlestir (Gorev-Oku '9814-dirty')
    Dogrula 'the manual Merge works after the cause is fixed' ($s.durum -eq 'birlestirildi' -and (& $inMain 'dirty.txt')) "$($s.durum): $($s.neden)"
    $g = Gorev-Oku '9813-nocommand'; Ayarla $g 'dogrulama' @('kontrol.cmd'); Gorev-Kaydet $g
    $s = Is-Birlestir (Gorev-Oku '9813-nocommand')
    & $script:InvokeAutoMerge
    Dogrula 'the manual Merge works after a test command is added; no further automatic message' ($s.durum -eq 'birlestirildi' -and @(& $messagesOf '9813-nocommand').Count -eq 1) "$($s.durum): $($s.neden)"

    # The test command itself commits to main while the trial runs
    Dal-Kur 'ekip/9815-moved' { Yaz 'moved.cmd' "@echo off`r`ngit -C `"$repo`" commit -q --allow-empty -m moved`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n" }
    $m0 = Main
    [void](& $newWaitingJob '9815-moved' @{ dogrulama = @('moved.cmd') })
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9815-moved')
    Dogrula 'main moved during the trial: the other change is kept, nothing merged' ((Gt -C $repo log -1 --format=%s main) -ceq 'moved' -and (Gt -C $repo rev-parse 'main^') -eq $m0 -and -not (& $inMain 'moved.cmd'))
    Dogrula 'main moved during the trial: one message with the reason' ($msg.Count -eq 1 -and (Var-mi $msg[0] 'deneme sırasında değişti')) ($msg -join ' || ')

    # A command without a countable result: its raw output stays in the record, the message leaves the machine without it
    Dal-Kur 'ekip/9816-nocount' { Yaz 'nocount.cmd' "@echo off`r`necho RAW-OUTPUT-MARKER`r`nexit /b 1`r`n" }
    $m0 = Main
    [void](& $newWaitingJob '9816-nocount' @{ dogrulama = @('nocount.cmd') })
    & $script:InvokeAutoMerge
    $g = Gorev-Oku '9816-nocount'; $msg = @(& $messagesOf '9816-nocount')
    Dogrula 'no countable result: refused, the record keeps the end of the output' ($g.birlestirme.durum -eq 'reddedildi' -and (Main) -eq $m0 -and (Var-mi ([string]$g.birlestirme.neden) 'RAW-OUTPUT-MARKER')) ([string]$g.birlestirme.neden)
    Dogrula 'no countable result: one message with the reason and the failed command, without raw output' ($msg.Count -eq 1 -and (Var-mi $msg[0] '0 test koştu') -and (Var-mi $msg[0] 'nocount.cmd') -and (Var-mi $msg[0] $hint) -and -not (Var-mi $msg[0] 'RAW-OUTPUT-MARKER') -and -not (Var-mi $msg[0] 'Çıktının sonu')) ($msg -join ' || ')

    # ------------------------------------------------------------ B
    Write-Host ''; Write-Host 'B: busy repository'
    Dal-Kur 'ekip/9821-busy' { Yaz 'busy.txt' "x`n" }
    Dal-Kur 'ekip/9822-busycancel' { Yaz 'busycancel.txt' "x`n" }
    [void](& $newWaitingJob '9821-busy'); [void](& $newWaitingJob '9822-busycancel')
    $readyFile = Join-Path $ust 'ready'
    $holder = Start-Process -FilePath $ps -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" "{1}" "{2}" "{3}"' -f $holdLock, (Birlestir-Kilit-Adi $repo), $readyFile, $releaseFile)
    $null = $holder.Handle
    for ($i = 0; $i -lt 150 -and -not (Test-Path -LiteralPath $readyFile); $i++) { Start-Sleep -Milliseconds 200 }
    Dogrula 'another process holds the repository lock' (Test-Path -LiteralPath $readyFile)
    $m0 = Main
    & $script:InvokeAutoMerge
    & $script:InvokeAutoMerge
    Dogrula 'busy: still waiting on disk, no message, main unchanged' ((& $stateOf '9821-busy') -ceq 'waiting' -and @(& $messagesOf '9821-busy').Count -eq 0 -and (Main) -eq $m0 -and -not (Gorev-Oku '9821-busy').birlestirme)
    $g = Gorev-Oku '9822-busycancel'; $g.asama = 'iptal'; Gorev-Kaydet $g
    [IO.File]::WriteAllText($releaseFile, 'ok')
    [void]$holder.WaitForExit(30000)
    & $script:InvokeAutoMerge
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9821-busy')
    Dogrula 'released: merged on a later pass with one final message' ((& $inMain 'busy.txt') -and $msg.Count -eq 1 -and (Var-mi $msg[0] '3/3 tests passed')) ($msg -join ' || ')
    Dogrula 'cancelled while the repository was busy: not merged, no message, still iptal' (-not (& $inMain 'busycancel.txt') -and @(& $messagesOf '9822-busycancel').Count -eq 0 -and (Gorev-Oku '9822-busycancel').asama -eq 'iptal' -and (& $stateOf '9822-busycancel') -ceq 'cancelled')

    # ------------------------------------------------------------ C
    Write-Host ''; Write-Host 'C: cancelled and closed'
    Dal-Kur 'ekip/9831-cancel' { Yaz 'cancel.txt' "x`n" }
    Dal-Kur 'ekip/9832-close' { Yaz 'close.txt' "x`n" }
    $g = & $newWaitingJob '9831-cancel'; $g.asama = 'iptal'; Gorev-Kaydet $g
    $g = & $newWaitingJob '9832-close'; Bekleyen-Kapat $g '' 'panel'; Gorev-Kaydet $g
    $m0 = Main
    & $script:InvokeAutoMerge
    foreach ($cid in @('9831-cancel', '9832-close')) {
        Dogrula "${cid}: not merged, no message, mark cancelled" ((Main) -eq $m0 -and @(& $messagesOf $cid).Count -eq 0 -and (& $stateOf $cid) -ceq 'cancelled')
    }
    $recordPath = Join-Path (Gorev-Klasoru '9833-midway') 'durum.json'
    Dal-Kur 'ekip/9833-midway' { Yaz 'midway.cmd' "@echo off`r`n`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$cancelJob`" `"$recordPath`"`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n" }
    [void](& $newWaitingJob '9833-midway' @{ dogrulama = @('midway.cmd') })
    $m0 = Main; $started = Get-Date
    & $script:InvokeAutoMerge
    $seconds = [int]((Get-Date) - $started).TotalSeconds
    Dogrula 'cancelled while the tests run: tests stopped, not merged, no message, still iptal' ($seconds -lt 80 -and (Main) -eq $m0 -and @(& $messagesOf '9833-midway').Count -eq 0 -and (Gorev-Oku '9833-midway').asama -eq 'iptal') "$seconds s"

    # ------------------------------------------------------------ P
    Write-Host ''; Write-Host 'P: missing approvals'
    foreach ($skip in @('denetim', 'kabul')) {
        $cid = "9841-no-$skip"
        $g = Test-Gorevi $cid
        & $writeReports $cid $skip
        Dogrula "report $skip missing: not marked" (-not (& $script:SetAutoMergeWaiting $g) -and -not (Birlestir-Alan $g 'autoMerge'))
    }
    $gateOff = $ayarJ.planlama | ConvertTo-Json -Depth 6 | ConvertFrom-Json
    if (-not $gateOff) { $gateOff = [pscustomobject]@{} }
    Ayarla $gateOff 'onay_kapisi' $false
    & $setSettings @{ planlama = $gateOff }
    $g = & $newCommitJob '9842-gateoff' 'gateoff.txt' 'denetim'
    Gorev-Ilerlet $g
    $m0 = Main
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9842-gateoff')
    Dogrula 'approval gate off: job done, not merged, one message that points to Merge' ((Gorev-Oku '9842-gateoff').asama -eq 'tamam' -and (Main) -eq $m0 -and $msg.Count -eq 1 -and (Var-mi $msg[0] $hint)) ($msg -join ' || ')
    & $setSettings

    # ------------------------------------------------------------ S
    Write-Host ''; Write-Host 'S: settings'
    Dogrula 'both switches missing: on' ((Birlestir-Ayari).otomatik -eq $true -and (& $stateOf '9801-full') -ceq 'done')
    Dal-Kur 'ekip/9851-setting' { Yaz 'setting.txt' "x`n" }
    [void](& $newWaitingJob '9851-setting')
    & $setSettings @{ birlestir = [pscustomobject]@{ otomatik = $false } }
    $g = & $newCommitJob '9852-off' 'off.txt'
    Gorev-Ilerlet $g
    $m0 = Main
    & $script:InvokeAutoMerge
    foreach ($cid in @('9851-setting', '9852-off')) {
        $msg = @(& $messagesOf $cid)
        Dogrula "office switch off, ${cid}: not merged, one message that points to Merge" ((Main) -eq $m0 -and $msg.Count -eq 1 -and (Var-mi $msg[0] $hint) -and (& $stateOf $cid) -cne 'waiting') ($msg -join ' || ')
    }
    & $setSettings
    $g = Test-Gorevi '9853-project' @{ proje = 'switched-off' }; & $writeReports '9853-project'
    Dogrula 'project switch off: this project is not merged automatically' (-not (& $script:TestAutoMergeAllowed $g))
    $g = Test-Gorevi '9854-other'; & $writeReports '9854-other'
    Dogrula 'project switch off: another project is not affected' (& $script:TestAutoMergeAllowed $g)
    $own = Test-Gorevi '9855-own' @{ proje = 'ofis-kendi' }; & $writeReports '9855-own'
    Dogrula 'the office''s own code keeps its go-live path' (-not (& $script:TestAutoMergeAllowed $own))
    [IO.File]::WriteAllText($projectsFile, '{ "projeler": [ ', $bom)
    $allowed = & $script:TestAutoMergeAllowed $g
    [IO.File]::WriteAllText($projectsFile, $projectsText, $bom)
    Dogrula 'unreadable projeler.json: not merged automatically' (-not $allowed)

    Dal-Kur 'ekip/9856-paused' { Yaz 'paused.txt' "x`n" }
    [void](& $newWaitingJob '9856-paused')
    [IO.File]::WriteAllText((Join-Path $kum 'DURDUR'), 'test')
    & $script:InvokeAutoMerge
    $pausedState = & $stateOf '9856-paused'; $pausedMerged = & $inMain 'paused.txt'
    Remove-Item -LiteralPath (Join-Path $kum 'DURDUR') -Force
    & $script:InvokeAutoMerge
    Dogrula 'paused office: merge waits, then continues' ($pausedState -ceq 'waiting' -and -not $pausedMerged -and (& $inMain 'paused.txt') -and @(& $messagesOf '9856-paused').Count -eq 1)

    # ------------------------------------------------------------ L
    Write-Host ''; Write-Host 'L: job lock'
    $lockName = Gorev-Kilit-Adi '9861-lock'; $during = Join-Path $ust 'lock-during.txt'; $after = Join-Path $ust 'lock-after.txt'
    Dal-Kur 'ekip/9861-lock' { Yaz 'lock.cmd' "@echo off`r`n`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$tryLock`" `"$lockName`" `"$during`"`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n" }
    [void](& $newWaitingJob '9861-lock' @{ dogrulama = @('lock.cmd') })
    & $script:InvokeAutoMerge
    & $ps -NoProfile -ExecutionPolicy Bypass -File $tryLock $lockName $after
    Dogrula 'another process cannot take the job lock during the merge, and can afterwards' ((Metin-Oku $during).Trim() -eq 'False' -and (Metin-Oku $after).Trim() -eq 'True' -and (& $inMain 'lock.cmd')) "during=$(Metin-Oku $during) after=$(Metin-Oku $after)"

    # ------------------------------------------------------------ E
    Write-Host ''; Write-Host 'E: unexpected error'
    Dal-Kur 'ekip/9871-error' { Yaz 'error.txt' "x`n" }
    Dal-Kur 'ekip/9872-next' { Yaz 'next.txt' "x`n" }
    [void](& $newWaitingJob '9871-error'); [void](& $newWaitingJob '9872-next')
    $realMerge = ${function:Is-Birlestir}
    try {
        function Is-Birlestir($G) { if ([string]$G.id -eq '9871-error') { throw 'simulated failure' }; return (& $realMerge $G) }
        & $script:InvokeAutoMerge
        & $script:InvokeAutoMerge
    } finally { Set-Item -Path 'function:Is-Birlestir' -Value $realMerge }
    $g = Gorev-Oku '9871-error'; $msg = @(& $messagesOf '9871-error')
    Dogrula 'error: job stays tamam, one message with the error, Merge stays available' ($g.asama -eq 'tamam' -and $msg.Count -eq 1 -and (Var-mi $msg[0] 'simulated failure') -and (Birlestir-Uygun $g).uygun) ($msg -join ' || ')
    Dogrula 'error: the next job is still merged' ((& $inMain 'next.txt') -and @(& $messagesOf '9872-next').Count -eq 1)
    & $ps -NoProfile -ExecutionPolicy Bypass -File $tryLock (Gorev-Kilit-Adi '9871-error') $after
    Dogrula 'error: the job lock is free afterwards' ((Metin-Oku $after).Trim() -eq 'True')

    # ------------------------------------------------------------ O
    Write-Host ''; Write-Host 'O: reopened, old and already recorded jobs'
    [void](Gt -C $repo checkout -q 'ekip/9872-next'); Yaz 'next-2.txt' "x`n"
    [void](Gt -C $repo add -A); [void](Gt -C $repo commit -q -m 'second delivery'); [void](Gt -C $repo checkout -q main)
    $g = Gorev-Oku '9872-next'
    [void](& $script:SetAutoMergeWaiting $g); Gorev-Kaydet $g
    & $script:InvokeAutoMerge
    Dogrula 'reopened job: the new commit is really merged, one more message' ((& $inMain 'next-2.txt') -and (Gorev-Oku '9872-next').birlestirme.main_commit -eq (Main) -and @(& $messagesOf '9872-next').Count -eq 2)
    Dal-Kur 'ekip/9881-old' { Yaz 'old.txt' "x`n" }
    [void](Test-Gorevi '9881-old'); & $writeReports '9881-old'
    [void](Test-Gorevi '9882-recorded' @{ dal = 'ekip/9881-old'; autoMerge = [pscustomobject]@{ state = 'waiting'; time = (Simdi) }
            birlestirme = [pscustomobject]@{ durum = 'birlestirildi'; neden = 'x'; main_commit = (Main); gecen = 5; toplam = 5; cakisan = @(); zaman = (Simdi) } })
    & $writeReports '9882-recorded'
    $m0 = Main
    & $script:InvokeAutoMerge
    & $script:InvokeAutoMerge
    Dogrula 'old completed job without a mark: untouched' (-not (Gorev-Oku '9881-old').birlestirme -and @(& $messagesOf '9881-old').Count -eq 0 -and (Main) -eq $m0)
    $msg = @(& $messagesOf '9882-recorded')
    Dogrula 'result recorded before a restart: not merged again, one message with that result' ((Main) -eq $m0 -and $msg.Count -eq 1 -and (Var-mi $msg[0] '5/5 tests passed')) ($msg -join ' || ')

    # ------------------------------------------------------------ A (last: approving opens follow-up jobs)
    Write-Host ''; Write-Host 'A: approval cards'
    foreach ($cid in @('9891-approve', '9892-linked', '9893-reject', '9894-closecard', '9895-noreview')) {
        $slug = $cid.Substring(5)
        Dal-Kur "ekip/$cid" { Yaz "$slug.txt" "x`n" }
        [void](Test-Gorevi $cid @{ asama = 'onay_bekliyor' })
        $skip = ''; if ($cid -eq '9895-noreview') { $skip = 'denetim' }
        & $writeReports $cid $skip
    }
    $m0 = Main
    & $script:InvokeAutoMerge
    Dogrula 'waiting for approval: nothing merged, no message' ((Main) -eq $m0 -and @(& $messagesOf '9891-approve').Count -eq 0)
    $next = { param([string]$Title, $Linked = @()) [pscustomobject]@{ tur = 'yeni_gorev'; baslik = $Title; metin = 'Next step.'; proje = 'test'; bagli = @($Linked) } }
    $g = Gorev-Oku '9893-reject'; Bekleyen-Sonrasi-Uygula $g (& $next 'Follow-up reject') 'reddet' 'no'; Gorev-Kaydet $g
    $g = Gorev-Oku '9894-closecard'; Bekleyen-Kapat $g '' 'panel'; Gorev-Kaydet $g
    $g = Gorev-Oku '9895-noreview'; Bekleyen-Sonrasi-Uygula $g (& $next 'Follow-up noreview') 'onayla' ''; Gorev-Kaydet $g
    & $script:InvokeAutoMerge
    Dogrula 'rejected card, closed card, approved card without the required review: not merged, no message' ((Main) -eq $m0 -and @(& $messagesOf '9893-reject').Count -eq 0 -and @(& $messagesOf '9894-closecard').Count -eq 0 -and @(& $messagesOf '9895-noreview').Count -eq 0 -and
        (Gorev-Oku '9893-reject').asama -eq 'tamam' -and (Gorev-Oku '9895-noreview').asama -eq 'tamam')
    $g = Gorev-Oku '9891-approve'; Bekleyen-Sonrasi-Uygula $g (& $next 'Follow-up approve' @('9892')) 'onayla' ''; Gorev-Kaydet $g
    Dogrula 'approved card: the job and its linked job are waiting' ((& $stateOf '9891-approve') -ceq 'waiting' -and (& $stateOf '9892-linked') -ceq 'waiting') "$((Gorev-Oku '9891-approve').asama) $((Gorev-Oku '9892-linked').asama)"
    & $script:InvokeAutoMerge
    Dogrula 'approved card: both merged, one message each' ((& $inMain 'approve.txt') -and (& $inMain 'linked.txt') -and @(& $messagesOf '9891-approve').Count -eq 1 -and @(& $messagesOf '9892-linked').Count -eq 1)
    $follow = [string](Gorev-Oku '9891-approve').devam_gorevi
    Dogrula 'the follow-up job exists and has not started' ($follow -and (Gorev-Oku $follow).asama -eq 'yeni') $follow
    $engine = [IO.File]::ReadAllText((Join-Path $kum 'ekip.ps1'), $utf8)
    $loopStart = $engine.IndexOf('function Ekip-Dongusu', [StringComparison]::Ordinal)
    $mergeAt = $engine.IndexOf('$script:InvokeAutoMerge', $loopStart, [StringComparison]::Ordinal)
    Dogrula 'the loop merges before it picks the next job' ($mergeAt -gt $loopStart -and $mergeAt -lt $engine.IndexOf('Siradaki-Gorev', $loopStart, [StringComparison]::Ordinal))

    # ------------------------------------------------------------ D
    Write-Host ''; Write-Host 'D: main loop'
    foreach ($x in @(Gorevleri-Listele)) { if (@('tamam', 'iptal') -notcontains [string]$x.asama) { $x.asama = 'iptal'; Gorev-Kaydet $x } }
    $g = & $newCommitJob '9899-loop' 'loop.txt'
    $saved = @{}; $loopResult = ''; $script:LoopSleeps = 0
    foreach ($fn in @('Kendi-Projesi-Hazirla', 'Bekleyen-Gecisi', 'Rapor-Uret', 'Mesaide-mi', 'Cozulecek-Gorev', 'Yardim-Gorevleri-Kontrol', 'Yardim-Bekleyenleri-Kontrol',
            'Kat-Yazismalari-Senkron', 'Ozet-Kontrol', 'Kategorilenecek-Gorev', 'Yonetim-Degerlendirmesi-Gerekli', 'Ekip-Durumu-Kisa')) { $saved[$fn] = (Get-Item -LiteralPath "function:$fn").ScriptBlock }
    try {
        # Kendi-Projesi-Hazirla must never run here: it would open the real mirror
        function Kendi-Projesi-Hazirla {}; function Bekleyen-Gecisi {}; function Rapor-Uret {}; function Mesaide-mi { $true }
        function Cozulecek-Gorev { $null }; function Yardim-Gorevleri-Kontrol {}; function Yardim-Bekleyenleri-Kontrol {}; function Kat-Yazismalari-Senkron {}
        function Ozet-Kontrol {}; function Kategorilenecek-Gorev { $null }; function Yonetim-Degerlendirmesi-Gerekli { $false }; function Ekip-Durumu-Kisa { 'test' }
        function Start-Sleep([int]$Seconds = 0, [int]$Milliseconds = 0) { if ($Seconds -gt 0) { $script:LoopSleeps++; if ($script:LoopSleeps -gt 6) { throw 'test loop limit' } } }
        $script:TaskRecordWriteBlocks = @{}
        try { $loopResult = [string](Ekip-Dongusu -BosBitir) } catch { $loopResult = 'error: ' + $_.Exception.Message }
    } finally {
        Remove-Item -Path 'function:Start-Sleep' -ErrorAction SilentlyContinue
        foreach ($fn in @($saved.Keys)) { Set-Item -Path "function:$fn" -Value $saved[$fn] }
    }
    $g = Gorev-Oku '9899-loop'; $msg = @(& $messagesOf '9899-loop')
    Dogrula 'the loop commits, merges and sends one message, then ends' ($loopResult -ceq 'bitti' -and $g.asama -eq 'tamam' -and $g.birlestirme.durum -eq 'birlestirildi' -and (& $inMain 'loop.txt') -and $msg.Count -eq 1 -and (Var-mi $msg[0] '3/3 tests passed')) "$loopResult; $($g.asama); $($msg -join ' || ')"

    # ------------------------------------------------------------ U
    Write-Host ''; Write-Host 'U: remote and leftovers'
    Dogrula 'the fake remote is unchanged' ((Gt -C $uzak for-each-ref) -ceq $uzakOnce)
    Dogrula 'no temporary merge worktree is registered' (-not (Var-mi (Gt -C $repo worktree list --porcelain) 'ai-ekip-birlestir-98'))
} finally {
    if ($holder -and -not $holder.HasExited) {
        try { [IO.File]::WriteAllText($releaseFile, 'ok'); [void]$holder.WaitForExit(5000); if (-not $holder.HasExited) { $holder.Kill() } } catch {}
    }
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $($script:Toplam - $script:Kalan)/$($script:Toplam) denetim geçti"
if ($script:Kalan -or $script:Toplam -eq 0) { exit 1 }
exit 0
