<#
otomatik-birlestir-qa.test.ps1 - #0360 (QA): integration cases beyond otomatik-birlestir.test.ps1.
Offline: no agent is called; a sandbox under %TEMP% holds a copy of the engine, a temporary repository and a fake bare remote.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\otomatik-birlestir-qa.test.ps1 [-Kaynak <script folder>] [-Koru]

  K  real card flow: Is-Bitir opens the card, the answer file is applied by Kart-Yanitlarini-Isle (approve, stepped approve, reject, close)
  M  manual Merge before the loop pass (merged / refused); a second merge on the same repository while one runs
  I  cancel through durum.ps1 -Iptal while the tests run
  R  branch deleted, base branch missing, project folder missing
  T  stale / fresh "deneniyor" mark after a crash
  V  schemaVersion 2 records; temel_dal other than main; switches written as the text "false"
  N  raw test output is left out of the message (mixed commands; result of a manual Merge)
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-otomatik-qa-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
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

Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
# Canonical (schemaVersion 2) writes need the dictionary next to the engine
$dictionaryDir = Join-Path $kum 'programlar\ingilizce-gecis\plan'
New-Item -ItemType Directory -Force $dictionaryDir | Out-Null
Copy-Item -LiteralPath (Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk.json') -Destination $dictionaryDir
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
if ($ayarJ.PSObject.Properties['model_routing']) { $ayarJ.PSObject.Properties.Remove('model_routing') }
if ($ayarJ.PSObject.Properties['birlestir']) { $ayarJ.PSObject.Properties.Remove('birlestir') }
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
$ayarJ.bildirim.ayni_bildirim_arasi_dk = 0
$ayarJ.dongu.adim_arasi_sn = 0
$settingsFile = Join-Path $kum 'ayarlar.json'
$settingsText = $ayarJ | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($settingsFile, $settingsText, $bom)
$uye = { param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad işleri" } }
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), (([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'gelistirici' 'Full-Stack Developer')) }) | ConvertTo-Json -Depth 5), $bom)
$repo = Join-Path $ust 'depo'
$repo2 = Join-Path $ust 'depo-develop'
$uzak = Join-Path $ust 'uzak.git'
$projectsFile = Join-Path $kum 'projeler.json'
$projects = [pscustomobject]@{ projeler = @(
        [pscustomobject]@{ ad = 'test'; klasor = $repo; temel_dal = 'main' }
        [pscustomobject]@{ ad = 'dev'; klasor = $repo2; temel_dal = 'develop' }
        [pscustomobject]@{ ad = 'textoff'; klasor = 'C:\yok\textoff'; otomatik_birlestir = 'false' }) }
[IO.File]::WriteAllText($projectsFile, ($projects | ConvertTo-Json -Depth 5), $bom)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "Betikler kum havuzunu değil $Kok klasörünü kullanıyor; test durduruldu" }
Ayarlari-Yukle

function New-Repo([string]$Path, [string]$Base) {
    New-Item -ItemType Directory -Force $Path | Out-Null
    [void](Gt init -q $Path)
    [void](Gt -C $Path symbolic-ref HEAD "refs/heads/$Base")
    foreach ($c in @(@('user.name', 'Test'), @('user.email', 'test@localhost'), @('core.autocrlf', 'false'))) { [void](Gt -C $Path config $c[0] $c[1]) }
    [IO.File]::WriteAllText((Join-Path $Path 'kontrol.cmd'), "@echo off`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n", $utf8)
    [void](Gt -C $Path add -A); [void](Gt -C $Path commit -q -m ilk)
}
New-Repo $repo 'main'
New-Repo $repo2 'develop'
[void](Gt init -q --bare $uzak)
[void](Gt -C $repo remote add origin $uzak)
[void](Gt -C $repo push -q origin main)   # set-up only
$uzakOnce = Gt -C $uzak for-each-ref
function Main { return (Gt -C $repo rev-parse refs/heads/main) }
function Branch-Make([string]$Id, [string]$File, [string]$Path = $repo, [string]$Base = 'main') {
    [void](Gt -C $Path checkout -q -b "ekip/$Id" $Base)
    [IO.File]::WriteAllText((Join-Path $Path $File), "$Id`n", $utf8)
    [void](Gt -C $Path add -A); [void](Gt -C $Path commit -q -m "dal $Id")
    [void](Gt -C $Path checkout -q $Base)
}
function New-Job([string]$Id, [hashtable]$Extra = @{}) {
    $gk = Gorev-Klasoru $Id
    New-Item -ItemType Directory -Force (Join-Path $gk 'tur1') | Out-Null
    Metin-Yaz (Join-Path $gk 'gorev.md') "# Test $Id`n`n## Açıklama`n`nDeneme işi.`n"
    Metin-Yaz (Join-Path $gk 'tur1\denetim.md') "KARAR: ONAY`n"
    Metin-Yaz (Join-Path $gk 'tur1\kabul.md') "KARAR: KABUL`n"
    $d = [ordered]@{ id = $Id; baslik = "Test $Id"; proje = 'test'; klasor = $repo; oncelik = 2; asama = 'tamam'; tur = 1; max_tur = 3
        deneme = 0; dal = "ekip/$Id"; commit = 'abc1234'; dogrulama = @('kontrol.cmd'); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }
    foreach ($k in $Extra.Keys) { $d[$k] = $Extra[$k] }
    Json-Yaz ([pscustomobject]$d) (Join-Path $gk 'durum.json')
    return (Gorev-Oku $Id)
}
$newWaiting = {
    param([string]$Id, [hashtable]$Extra = @{})
    $job = New-Job $Id $Extra
    [void](& $script:SetAutoMergeWaiting $job)
    Gorev-Kaydet $job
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
$inMain = { param([string]$File) [void](Gt -C $repo cat-file -e "refs/heads/main:$File"); return ($script:GtKod -eq 0) }
$hint = 'with Merge in the panel'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$durum = Join-Path $kum 'durum.ps1'

# Ends the job through the engine's own "honest finish": a card is opened, the job waits
$openCard = {
    param([string]$Id, [string]$Request)
    $job = New-Job $Id @{ asama = 'tamamla'; onay_iste = $Request }
    $waiting = Is-Bitir $job 'commit edildi' "$($job.dal)"
    Gorev-Kaydet $job
    return (Gorev-Oku $Id)
}
$answer = {
    param([string]$Id, [string]$Choice, $Steps = @())
    $job = Gorev-Oku $Id
    $card = [string]$job.kart.kart_id
    Json-Yaz ([pscustomobject]@{ secim = $Choice; metin = ''; kaynak = 'panel'; adimlar = @($Steps) }) (Join-Path (Gorev-Klasoru $Id) "kart-$card.yanit.json")
    Kart-Yanitlarini-Isle
}

try {
    # ------------------------------------------------------------ K
    Write-Host ''; Write-Host 'K: real card flow'
    $cases = @(
        @{ id = '9701-ok'; choice = 'onayla'; request = 'onay | Devam edilsin mi?'; steps = @(); merged = $true }
        @{ id = '9702-steps'; choice = 'onayla'; request = 'onay | Hangileri? | birinci adım ; ikinci adım'; steps = @(1); merged = $true }
        @{ id = '9703-no'; choice = 'reddet'; request = 'onay | Devam edilsin mi?'; steps = @(); merged = $false }
        @{ id = '9704-close'; choice = 'kapat'; request = 'onay | Devam edilsin mi?'; steps = @(); merged = $false })
    foreach ($c in $cases) {
        $id = [string]$c.id; $file = "$id.txt"
        Branch-Make $id $file
        $job = & $openCard $id ([string]$c.request)
        $m0 = Main
        & $script:InvokeAutoMerge
        Dogrula "${id}: waits for the owner, not merged, no completion message" ($job.asama -eq 'onay_bekliyor' -and $job.kart -and (Main) -eq $m0 -and @(& $messagesOf $id).Count -eq 0) $job.asama
        & $answer $id ([string]$c.choice) $c.steps
        & $script:InvokeAutoMerge
        & $script:InvokeAutoMerge
        $job = Gorev-Oku $id; $msg = @(& $messagesOf $id)
        if ($c.merged) {
            Dogrula "${id}: merged after the approval, one message with the count" ($job.asama -eq 'tamam' -and (& $inMain $file) -and $msg.Count -eq 1 -and (Var-mi $msg[0] '3/3 tests passed')) "$($job.asama) $($msg -join ' || ')"
        } else {
            Dogrula "${id}: '$($c.choice)' ends as tamam but is not merged and sends no completion message" ($job.asama -eq 'tamam' -and -not (& $inMain $file) -and $msg.Count -eq 0) "$($job.asama) $($msg -join ' || ')"
        }
    }

    # ------------------------------------------------------------ M
    Write-Host ''; Write-Host 'M: manual Merge next to the automatic one'
    Branch-Make '9711-manual' 'manual.txt'
    [void](& $newWaiting '9711-manual')
    $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $durum -Birlestir 9711
    $m1 = Main
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9711-manual')
    Dogrula 'manual Merge before the loop pass: not merged twice, one message with that result' ((& $inMain 'manual.txt') -and (Main) -eq $m1 -and $msg.Count -eq 1 -and (Var-mi $msg[0] '3/3 tests passed') -and (& $stateOf '9711-manual') -ceq 'done') ($msg -join ' || ')
    Branch-Make '9712-manualfail' 'manualfail.txt'
    [void](& $newWaiting '9712-manualfail' @{ dogrulama = @() })
    $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $durum -Birlestir 9712
    $m1 = Main
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9712-manualfail')
    Dogrula 'manual Merge refused before the loop pass: no second attempt, one message with the reason' ((Main) -eq $m1 -and $msg.Count -eq 1 -and (Var-mi $msg[0] 'Test komutu') -and @(@((Gorev-Oku '9712-manualfail').gecmis) | Where-Object { $_.olay -eq 'Birleştir: reddedildi' }).Count -eq 1) ($msg -join ' || ')

    # While job A is being tested (automatic), a second process presses Merge on job B of the same repository
    Branch-Make '9714-second' 'second.txt'
    [void](New-Job '9714-second')
    $secondOut = Join-Path $ust 'second.txt'
    [IO.File]::WriteAllText((Join-Path $repo 'parallel.cmd'), "@echo off`r`n`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$durum`" -Birlestir 9714 > `"$secondOut`" 2>&1`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n", $utf8)
    [void](Gt -C $repo add parallel.cmd); [void](Gt -C $repo commit -q -m parallel)
    Branch-Make '9713-first' 'first.txt'
    [void](& $newWaiting '9713-first' @{ dogrulama = @('parallel.cmd') })
    & $script:InvokeAutoMerge
    $second = [string](Metin-Oku $secondOut)
    Dogrula 'a second merge on the same repository is refused as busy while the first one runs' ((Var-mi $second '"durum":"mesgul"') -and -not (& $inMain 'second.txt') -and (& $inMain 'first.txt')) $second

    # ------------------------------------------------------------ I
    Write-Host ''; Write-Host 'I: durum.ps1 -Iptal during the tests'
    [IO.File]::WriteAllText((Join-Path $repo 'iptal.cmd'), "@echo off`r`n`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$durum`" -Iptal 9721`r`n`"$ps`" -NoProfile -Command Start-Sleep -Seconds 90`r`necho Sonuc: 3/3 denetim gecti`r`nexit /b 0`r`n", $utf8)
    [void](Gt -C $repo add iptal.cmd); [void](Gt -C $repo commit -q -m iptal)
    Branch-Make '9721-cancel' 'cancel.txt'
    [void](& $newWaiting '9721-cancel' @{ dogrulama = @('iptal.cmd') })
    $m0 = Main; $start = Get-Date
    & $script:InvokeAutoMerge
    $sn = [int]((Get-Date) - $start).TotalSeconds
    Dogrula 'cancelled by the user while testing: stopped early, main unchanged, no message, iptal kept' ($sn -lt 80 -and (Main) -eq $m0 -and @(& $messagesOf '9721-cancel').Count -eq 0 -and (Gorev-Oku '9721-cancel').asama -eq 'iptal' -and (& $stateOf '9721-cancel') -ceq 'cancelled') "$sn s"

    # ------------------------------------------------------------ R
    Write-Host ''; Write-Host 'R: missing branch, base branch, folder'
    Branch-Make '9731-gone' 'gone.txt'
    [void](& $newWaiting '9731-gone'); [void](Gt -C $repo branch -q -D 'ekip/9731-gone')
    [void](& $newWaiting '9732-nofolder' @{ klasor = (Join-Path $ust 'no-such-folder') })
    $m0 = Main
    & $script:InvokeAutoMerge
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9731-gone')
    Dogrula 'branch no longer exists: one message with the reason, main unchanged, still tamam' ((Main) -eq $m0 -and $msg.Count -eq 1 -and (Var-mi $msg[0] 'artık yok') -and (Gorev-Oku '9731-gone').asama -eq 'tamam') ($msg -join ' || ')
    $msg = @(& $messagesOf '9732-nofolder')
    Dogrula 'project folder missing: one message with the reason' ($msg.Count -eq 1 -and (Var-mi $msg[0] 'Proje klasörü bulunamadı')) ($msg -join ' || ')

    # ------------------------------------------------------------ T
    Write-Host ''; Write-Host 'T: leftover "deneniyor" mark'
    Branch-Make '9741-crash' 'crash.txt'
    $job = & $newWaiting '9741-crash'
    $mark = [pscustomobject]@{ durum = 'deneniyor'; neden = 'x'; main_commit = ''; gecen = 0; toplam = 0; cakisan = @(); zaman = (Simdi) }
    Ayarla $job 'birlestirme' $mark; Gorev-Kaydet $job
    & $script:InvokeAutoMerge
    Dogrula 'fresh mark (merge maybe running): waits silently' ((& $stateOf '9741-crash') -ceq 'waiting' -and -not (& $inMain 'crash.txt') -and @(& $messagesOf '9741-crash').Count -eq 0)
    $job = Gorev-Oku '9741-crash'; $job.birlestirme.zaman = (Get-Date).AddMinutes(-31).ToString('s'); Gorev-Kaydet $job
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9741-crash')
    Dogrula 'stale mark after a crash: merged by itself, one message' ((& $inMain 'crash.txt') -and $msg.Count -eq 1 -and (Var-mi $msg[0] '3/3 tests passed')) ($msg -join ' || ')

    # ------------------------------------------------------------ V
    Write-Host ''; Write-Host 'V: record schema 2, other base branch, text switches'
    Branch-Make '9751-dev' 'dev.txt' $repo2 'develop'
    [void](& $newWaiting '9751-dev' @{ proje = 'dev'; klasor = $repo2; ozet = 'Added the page. Please merge the branch.' })
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9751-dev')
    [void](Gt -C $repo2 cat-file -e 'refs/heads/develop:dev.txt')
    Dogrula 'temel_dal develop: merged into develop, message names it and drops the merge request' ($script:GtKod -eq 0 -and $msg.Count -eq 1 -and (Var-mi $msg[0] 'in develop') -and (Var-mi $msg[0] 'Added the page.') -and -not (Var-mi $msg[0] 'Please merge')) ($msg -join ' || ')

    $s = $settingsText | ConvertFrom-Json
    Ayarla $s 'recordSchemaVersion' 2
    [IO.File]::WriteAllText($settingsFile, ($s | ConvertTo-Json -Depth 12), $bom); Ayarlari-Yukle
    Branch-Make '9752-v2' 'v2.txt'
    [void](& $newWaiting '9752-v2')
    $raw = [IO.File]::ReadAllText((Join-Path (Gorev-Klasoru '9752-v2') 'durum.json'), $utf8)
    $stored = & $stateOf '9752-v2'
    & $script:InvokeAutoMerge
    & $script:InvokeAutoMerge
    $msg = @(& $messagesOf '9752-v2')
    Dogrula 'schemaVersion 2 record: mark survives the canonical write, merged once, one message' ((Var-mi $raw 'schemaVersion') -and $stored -ceq 'waiting' -and (& $inMain 'v2.txt') -and $msg.Count -eq 1 -and (& $stateOf '9752-v2') -ceq 'done' -and (Gorev-Oku '9752-v2').birlestirme.durum -eq 'birlestirildi') "$stored; $(& $stateOf '9752-v2'); $($msg -join ' || ')"
    [IO.File]::WriteAllText($settingsFile, $settingsText, $bom); Ayarlari-Yukle

    $job = New-Job '9753-textoff' @{ proje = 'textoff' }
    Dogrula 'project switch written as the text "false" counts as off' (-not (& $script:TestAutoMergeAllowed $job))
    $s = $settingsText | ConvertFrom-Json
    Ayarla $s 'birlestir' ([pscustomobject]@{ otomatik = 'false' })
    [IO.File]::WriteAllText($settingsFile, ($s | ConvertTo-Json -Depth 12), $bom); Ayarlari-Yukle
    $job = New-Job '9754-officeoff'
    Dogrula 'office switch written as the text "false" counts as off; the time limit keeps its default' (-not (& $script:TestAutoMergeAllowed $job) -and (Birlestir-Ayari).zaman_asimi_dk -eq 20)
    [IO.File]::WriteAllText($settingsFile, $settingsText, $bom); Ayarlari-Yukle

    # ------------------------------------------------------------ N
    Write-Host ''; Write-Host 'N: raw test output stays out of the message'
    [IO.File]::WriteAllText((Join-Path $repo 'noisy.cmd'), "@echo off`r`necho QA-RAW-LINE-ONE`r`necho QA-RAW-LINE-TWO`r`necho QA-RAW-LINE-THREE`r`nexit /b 7`r`n", $utf8)
    [void](Gt -C $repo add noisy.cmd); [void](Gt -C $repo commit -q -m noisy)
    Branch-Make '9761-mixed' 'mixed.txt'
    [void](& $newWaiting '9761-mixed' @{ dogrulama = @('kontrol.cmd', 'noisy.cmd') })
    Branch-Make '9762-manualnoisy' 'manualnoisy.txt'
    [void](& $newWaiting '9762-manualnoisy' @{ dogrulama = @('noisy.cmd') })
    $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $durum -Birlestir 9762
    $m0 = Main
    & $script:InvokeAutoMerge
    foreach ($id in @('9761-mixed', '9762-manualnoisy')) {
        $msg = @(& $messagesOf $id)
        $record = [string](Gorev-Oku $id).birlestirme.neden
        Dogrula "${id}: the record keeps the output, the one message has the reason and exit code without it" ((Main) -eq $m0 -and (Var-mi $record 'QA-RAW-LINE') -and $msg.Count -eq 1 -and (Var-mi $msg[0] 'noisy.cmd') -and (Var-mi $msg[0] '7)') -and -not (Var-mi $msg[0] 'QA-RAW-LINE')) ($msg -join ' || ')
    }

    Write-Host ''; Write-Host 'U: remote'
    Dogrula 'the fake remote is unchanged' ((Gt -C $uzak for-each-ref) -ceq $uzakOnce)
} finally {
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $($script:Toplam - $script:Kalan)/$($script:Toplam) denetim geçti"
if ($script:Kalan -or $script:Toplam -eq 0) { exit 1 }
exit 0
