<#
program-advance.test.ps1 - #0375: the next step of an enabled programme opens by itself (program-advance.ps1).
Offline: no agent is called, no message leaves the sandbox, the live office and its programmes are not touched. Everything lies under
%TEMP%. Needs: git (one small repository for the merged-by-hand check).

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\program-advance.test.ps1 [-Kaynak <script folder>] [-Koru]

  P  parser: contradictions, missing parts, prose, counting of failures
  S  the four steps, exact text, creation through is-ver.ps1, engine variables untouched
  W  waiting: open job, follow-ups, help jobs, cards, merges, a job named in the "Yapıldı" line
  X  stops: one message, one card, also across passes and a restart; ways to continue; no deployment through the card
  R  restart before and after the job was created; unreadable state file
  O  off: setting missing, empty, other programme, invalid name; other jobs; floor without the programme; DURDUR
  L  the real main loop (Ekip-Dongusu -BosBitir)
  U  panel functions: card and counts
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-program-advance-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$kum = Join-Path $ust 'motor'
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $ust"
$env:AIEKIP_KAT = ''
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}

# ---- sandbox (with katlar.json and the dictionary, as in the live office: is-ver.ps1 reads both)
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
foreach ($d in @('istemler', 'lang')) { Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak $d) -Destination $kum }
New-Item -ItemType Directory -Force (Join-Path $kum 'ofis'), (Join-Path $kum 'programlar\ingilizce-gecis\plan') | Out-Null
Copy-Item -Path (Join-Path $Kaynak 'ofis\*.ps1') -Destination (Join-Path $kum 'ofis')
Copy-Item -LiteralPath (Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk.json') -Destination (Join-Path $kum 'programlar\ingilizce-gecis\plan')
[IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), '{ "sirket": "Test", "katlar": [ { "id": "ana", "ad": "AI Team Office", "kisa_ad": "AI Team", "kat_no": 0, "tur": "ekip", "kok": "" } ] }', $utf8)
$ayarJ = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
foreach ($n in @('model_routing', 'program_ilerlet', 'language')) { if ($ayarJ.PSObject.Properties[$n]) { $ayarJ.PSObject.Properties.Remove($n) } }
$ayarJ | Add-Member -NotePropertyName language -NotePropertyValue 'en'
$ayarJ.bildirim.masaustu = $false
$ayarJ.bildirim.telefon = $null
$ayarJ.bildirim.ayni_bildirim_arasi_dk = 0   # a repeated message must not be hidden by the suppression window
$ayarJ.dongu.adim_arasi_sn = 0
$settingsText = $ayarJ | ConvertTo-Json -Depth 12
$settingsFile = Join-Path $kum 'ayarlar.json'
[IO.File]::WriteAllText($settingsFile, $settingsText, $bom)
[IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), '{ "surum": 1, "uyeler": [ { "anahtar": "lider", "ad": "Engineering Manager", "departman": "Test", "yerlesik": true, "uzman_isi": false, "yetki": "oku", "uzmanlik": "x" } ] }', $bom)
$repo = Join-Path $ust 'depo'
[IO.File]::WriteAllText((Join-Path $kum 'projeler.json'), (([pscustomobject]@{ projeler = @([pscustomobject]@{ ad = 'demo'; klasor = $repo; temel_dal = 'main' }) }) | ConvertTo-Json -Depth 5), $bom)

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "The scripts use $Kok and not the sandbox; test stopped" }
Ayarlari-Yukle

# ---- sample programme
$applyTitle = 'Demo programme: carry out the next stage'; $checkTitle = 'Demo programme: check the last stage'
$applyBody = "Carry out the next stage of the demo programme.`nİşaret: `"Yapıldı`" kutusu, ğüşiöç ĞÜŞİÖÇ ı/I.`n`n  indented line with `$HOME, %PATH%, 'quotes' & <tags>`nLast line."
$checkBody = "Check the last stage of the demo programme.`nKONTROL: GEÇTİ ya da `"KALDI`"."
$sample = @'
# Demo programme

Prose: a stage is "Yapıldı" first; "Kontrol sonucu" KALDI means a correction.
- [x] Yapıldı (only an example in the rules, not a stage line)

## Aşamalar

### Aşama 0 · First
{S0}

### Aşama 1 · İkinci aşama
- Görev metinleri: `x.md` (KALDI, GEÇTİ and "Yapıldı" in prose)
{S1}

### Aşama 2 · Third
{S2}

## Ofise verilecek metinler

**Uygula**
- Başlık: `{AT}`
- Açıklama:

```text
{AB}
```

**Kontrol**
- Başlık: `{CT}`
- Açıklama:

```text
{CB}
```
'@
$programDir = Join-Path $kum 'programlar\demo'; $programFile = Join-Path $programDir 'PROGRAM.md'
$stage = {
    param([string]$Done = '', [string]$Result = '', [string]$ResultJob = '', [bool]$Checked = $false, [string]$History = '')
    $a = ' '; if ($Done) { $a = 'x' }; $b = ' '; if ($Checked) { $b = 'x' }; $r = $Result; if ($r) { $r += ' ' }
    return "- [$a] Yapıldı · iş no: $Done`n- Kontrol sonucu: $r· kontrol iş no: $ResultJob`n- [$b] Kontrol edildi`n- Geçmiş: $History"
}
$passed = & $stage '#8001' 'GEÇTİ' '#8002' $true
$empty = & $stage
$compose = {
    param([string]$S1 = $empty, [string]$S2 = $empty, [string]$S0 = $passed)
    return $sample.Replace("`r`n", "`n").Replace('{S0}', $S0).Replace('{S1}', $S1).Replace('{S2}', $S2).Replace('{AT}', $applyTitle).Replace('{AB}', $applyBody).Replace('{CT}', $checkTitle).Replace('{CB}', $checkBody)
}
$write = { param([string]$Text) [void][IO.Directory]::CreateDirectory($programDir); [IO.File]::WriteAllText($programFile, $Text, $utf8) }
$setStages = { param([string]$S1 = $empty, [string]$S2 = $empty, [string]$S0 = $passed) & $write (& $compose $S1 $S2 $S0) }
$setSettings = {
    param($Value)
    $s = $settingsText | ConvertFrom-Json
    if ($null -ne $Value) { $s | Add-Member -NotePropertyName program_ilerlet -NotePropertyValue $Value }
    [IO.File]::WriteAllText($settingsFile, ($s | ConvertTo-Json -Depth 12), $bom)
    Ayarlari-Yukle
}
$on = [pscustomobject]@{ etkin = @('demo') }

# ---- jobs, messages, passes
$script:Made = @{}
$job = {
    param([string]$Id, [string]$Kind, [hashtable]$Extra = @{}, [string]$MdExtra = '')
    $title = "Other $Id"; $first = 'Something else.'
    if ($Kind -eq 'apply') { $title = $applyTitle; $first = $applyBody } elseif ($Kind -eq 'check') { $title = $checkTitle; $first = $checkBody }
    $d = [ordered]@{ id = $Id; baslik = $title; tip = 'yazilim'; proje = 'demo'; klasor = $repo; ipucu = 'demo'; oncelik = 2; asama = 'tamam'; tur = 1; max_tur = 3
        deneme = 0; dogrulama = @(); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }
    foreach ($k in $Extra.Keys) { $d[$k] = $Extra[$k] }
    [void][IO.Directory]::CreateDirectory((Gorev-Klasoru $Id))
    Metin-Yaz (Join-Path (Gorev-Klasoru $Id) 'gorev.md') "# $($d.baslik)`n`n- Öncelik: 1`n$MdExtra`n## Description`n`n$first`n"
    Json-Yaz ([pscustomobject]$d) (Join-Path (Gorev-Klasoru $Id) 'durum.json')
    $script:Made[$Id] = $true
}
$change = { param([string]$Id, [hashtable]$Values) $g = Gorev-Oku $Id; foreach ($k in $Values.Keys) { Ayarla $g $k $Values[$k] }; Json-Yaz $g (Join-Path (Gorev-Klasoru $Id) 'durum.json') }
$opened = { foreach ($d in @([IO.Directory]::GetDirectories($YolGorev) | Sort-Object)) { $n = Split-Path -Leaf $d; if (-not $script:Made.ContainsKey($n)) { Gorev-Oku $n } } }
$messages = {
    $f = Join-Path $YolDurum 'bildirimler.jsonl'
    if (-not (Test-Path -LiteralPath $f)) { return }
    foreach ($l in [IO.File]::ReadAllLines($f, $utf8)) { if ($l.Trim()) { $m = $l | ConvertFrom-Json; if (([string]$m.baslik).StartsWith('Programme ')) { $m } } }
}
$pass = { param([int]$Times = 1) for ($i = 0; $i -lt $Times; $i++) { & $script:InvokeProgramAdvance } }
$reset = {
    foreach ($d in [IO.Directory]::GetDirectories($YolGorev)) { Remove-Item -LiteralPath $d -Recurse -Force }
    foreach ($n in @('program-advance.json', 'program-advance.json.bak', 'bildirimler.jsonl', 'bildirim_zamanlari.json', 'bildirim_zamanlari.json.bak')) { $f = Join-Path $YolDurum $n; if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }
    $script:JobListCache = $null; $script:Made = @{}
    $script:ProgramAdvanceLogged = @{}; $script:ProgramAdvanceParents = @{}; $script:ProgramAdvanceMerged = @{}
    & $setSettings $on
}
$restartFile = Join-Path $ust 'restart.ps1'
[IO.File]::WriteAllText($restartFile, @'
param([string]$Root, [string]$Floor = '')
$env:AIEKIP_KAT = $Floor
. (Join-Path $Root 'ortak.ps1')
. (Join-Path $Root 'rapor.ps1')
. (Join-Path $Root 'ekip.ps1')
Ayarlari-Yukle
& $script:InvokeProgramAdvance
& $script:InvokeProgramAdvance
'@, $bom)
$restart = { $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & $ps -NoProfile -ExecutionPolicy Bypass -File $restartFile $kum 2>&1 | ForEach-Object { Write-Host "    $_" } } finally { $ErrorActionPreference = $e } }
$cardOf = { param([string]$Id) Bekleyen-Gorev-Karti (Gorev-Oku $Id) (Gorev-Klasoru $Id) }
$answer = {
    param([string]$Id, [string]$Choice, [string]$Text = '')
    $c = & $cardOf $Id
    [void](Bekleyen-Yanitla ([string]$c.kart_id) $Choice $Text)
    Kart-Yanitlarini-Isle
}
$count = { return ('opened {0}, messages {1}: {2}' -f @(& $opened).Count, @(& $messages).Count, ((@(& $messages) | ForEach-Object { $_.metin }) -join ' || ')) }
# Nothing opened, exactly one message with the text, the same after more passes and a restart
$expectStop = {
    param([string]$Name, [string]$Text, [bool]$WithRestart = $true)
    & $pass 3
    if ($WithRestart) { & $restart; $script:JobListCache = $null }
    $m = @(& $messages)
    Dogrula "${Name}: nothing opens, exactly one message with the reason" (@(& $opened).Count -eq 0 -and $m.Count -eq 1 -and ([string]$m[0].baslik) -ceq 'Programme stopped: demo' -and ([string]$m[0].metin).Contains($Text)) (& $count)
}

try {
    # ------------------------------------------------------------ P
    Write-Host ''; Write-Host 'P: parser'
    $r = & $script:ReadProgramText (& $compose)
    Dogrula 'sample: text exact, prose with KALDI / Yapıldı has no effect' ($r.ok -and $r.current.number -eq 1 -and -not $r.current.done -and $r.texts.applyBody -ceq $applyBody -and $r.texts.checkBody -ceq $checkBody) "$($r.code) $($r.detail)"
    $r = & $script:ReadProgramText ((& $compose).Replace("`n", "`r`n"))
    Dogrula 'sample with CRLF: same text' ($r.ok -and $r.texts.applyBody -ceq $applyBody)
    $good = & $compose
    $bad = @(
        @('checked without a passed result', (& $compose (& $stage '#1111' '' '' $true)), 'contradiction'),
        @('checked with KALDI', (& $compose (& $stage '#1111' 'KALDI' '#1112' $true)), 'contradiction'),
        @('passed but not checked', (& $compose (& $stage '#1111' 'GEÇTİ' '#1112')), 'contradiction'),
        @('result without "Yapıldı"', (& $compose (& $stage '' 'KALDI' '#1112')), 'contradiction'),
        @('"Yapıldı" without a job number', (& $compose (& $stage 'soon')), 'contradiction'),
        @('later stage checked first', (& $compose $empty $passed), 'contradiction'),
        @('unknown result', (& $compose (& $stage '#1111' 'BELKI' '#1112')), 'stages'),
        @('missing "Kontrol edildi" line', $good.Replace("- [x] Kontrol edildi`n", ''), 'stages'),
        @('doubled "Geçmiş" line', $good.Replace("### Aşama 1 ·", "- Geçmiş: x`n### Aşama 1 ·"), 'stages'),
        @('stage number missing', $good.Replace('### Aşama 2 ·', '### Aşama 3 ·'), 'stages'),
        @('unexpected stage heading', $good.Replace('### Aşama 2 ·', '### Stage 2 ·'), 'stages'),
        @('no stages section', $good.Replace('## Aşamalar', '## Stages'), 'stages'),
        @('no text section', $good.Replace('## Ofise verilecek metinler', '## Texts'), 'texts'),
        @('missing title', $good.Replace("- Başlık: ``$checkTitle``", ''), 'texts'),
        @('missing text', $good.Replace($checkBody, ''), 'texts'),
        @('missing label', $good.Replace('**Kontrol**', 'Kontrol'), 'texts'),
        @('open code block', ($good.TrimEnd().TrimEnd([char]96)), 'texts'))
    foreach ($b in $bad) { $r = & $script:ReadProgramText $b[1]; Dogrula "error, no guess: $($b[0])" (-not $r.ok -and $r.code -ceq $b[2]) "$($r.code): $($r.detail)" }
    $f = { param([string]$Text) (& $script:ReadProgramText (& $compose $Text)).current.failures }
    Dogrula 'failures in a row: current + history, same number once, counted after the last GEÇTİ' ((& $f (& $stage '#1111' 'KALDI' '#1112')) -eq 1 -and (& $f (& $stage '#1111' 'KALDI' '#1114' $false 'KALDI #1112, KALDI #1113')) -eq 3 -and
        (& $f (& $stage '#1111' 'KALDI' '#1113' $false 'KALDI #1112, KALDI #1113')) -eq 2 -and (& $f (& $stage '#1111' 'KALDI' '#1119' $false 'KALDI #1112, KALDI #1113; GEÇTİ #1114; KALDI #1118')) -eq 2 -and (& $f (& $stage '#1111' 'KALDI' '' $false 'KALDI #1112')) -eq 2)

    # ------------------------------------------------------------ S
    Write-Host ''; Write-Host 'S: the four steps'
    & $reset; & $setStages (& $stage '#9001'); & $job '9001-a' 'apply'
    $settingsBefore = [IO.File]::ReadAllText($settingsFile); $settingsObject = $Ayar; $script:AktifGorev = 'marker'; $ErrorActionPreference = 'Continue'
    & $pass
    $kept = $ErrorActionPreference -eq 'Continue' -and [object]::ReferenceEquals($settingsObject, $Ayar) -and $script:AktifGorev -ceq 'marker' -and $Kok -eq $kum
    $ErrorActionPreference = 'Stop'; $script:AktifGorev = ''
    $o = @(& $opened)
    Dogrula '1. marked, no result: exactly one Kontrol job' ($o.Count -eq 1 -and $o[0].baslik -ceq $checkTitle) (& $count)
    $md = ''; if ($o.Count) { $md = Metin-Oku (Join-Path (Gorev-Klasoru $o[0].id) 'gorev.md') }
    Dogrula 'description exact, hint = programme, priority 2, normal new job without a jump in the queue' ($md.Contains("## Description`n`n$checkBody`n`n## ") -and $o[0].ipucu -ceq 'demo' -and [int]$o[0].oncelik -eq 2 -and $o[0].asama -ceq 'yeni' -and $o[0].tip -ceq 'genel' -and -not $o[0].one_al)
    Dogrula 'the engine''s own variables are unchanged; ayarlar.json is unchanged' ($kept -and [IO.File]::ReadAllText($settingsFile) -ceq $settingsBefore)
    & $pass 3
    Dogrula 'more passes open nothing else and send nothing' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 0) (& $count)

    & $reset; & $setStages (& $stage '#9001' 'KALDI' '#9002'); & $job '9001-a' 'apply'; & $job '9002-b' 'check'
    & $pass 3; $o = @(& $opened)
    Dogrula '2. KALDI: exactly one Uygula job with the exact text' ($o.Count -eq 1 -and $o[0].baslik -ceq $applyTitle -and (Metin-Oku (Join-Path (Gorev-Klasoru $o[0].id) 'gorev.md')).Contains("`n`n$applyBody`n`n")) (& $count)
    & $reset; & $setStages (& $stage '#9001' 'GEÇTİ' '#9002' $true); & $job '9001-a' 'apply'; & $job '9002-b' 'check'
    & $pass 3; $o = @(& $opened)
    Dogrula '3. passed: exactly one Uygula job for the next stage' ($o.Count -eq 1 -and $o[0].baslik -ceq $applyTitle) (& $count)
    & $reset; & $setStages $passed $passed; & $job '9001-a' 'apply'; & $job '9002-b' 'check'
    & $pass 3; & $restart; $m = @(& $messages)
    Dogrula '4. all checked: no job, one "finished" message, also after a restart' (@(& $opened).Count -eq 0 -and $m.Count -eq 1 -and $m[0].baslik -ceq 'Programme finished: demo') (& $count)
    $src = [IO.File]::ReadAllText((Join-Path $Kaynak 'program-advance.ps1'), $utf8)
    Dogrula 'one creation path: is-ver.ps1 only; nothing writes ayarlar.json or a job folder' ($src.Contains("'is-ver.ps1'") -and -not $src.Contains('Yeni-Gorev-Klasoru') -and -not $src.Contains("'ayarlar.json'") -and -not $src.Contains('New-Item'))

    # ------------------------------------------------------------ W
    Write-Host ''; Write-Host 'W: waiting'
    $waits = {
        param([string]$Name)
        & $pass 2
        Dogrula "waits silently: $Name" (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 0) (& $count)
    }
    $merged = [pscustomobject]@{ durum = 'birlestirildi'; neden = ''; zaman = (Simdi) }
    foreach ($s in @('yeni', 'gelistirme', 'bekliyor_kullanici', 'onay_bekliyor', 'yardim_bekliyor', 'kat_bekliyor')) { & $reset; & $setStages (& $stage '#9001'); & $job '9001-a' 'apply' @{ asama = $s }; & $waits "programme job in '$s'" }
    & $reset; & $setStages (& $stage '#9001'); & $job '9001-a' 'apply'
    & $job '9002-b' '' @{ baslik = "Devam: $applyTitle"; onceki_gorev = '9001' }; & $job '9003-c' '' @{ baslik = "Devam: Devam: $applyTitle"; asama = 'plan' } '- Önceki iş: #9002'
    & $waits 'follow-up of a follow-up (linked only in gorev.md)'
    & $change '9003-c' @{ asama = 'tamam' }; & $pass; Dogrula 'the follow-up is finished: the step opens' (@(& $opened).Count -eq 1) (& $count)
    & $reset; & $setStages (& $stage '#9001'); & $job '9001-a' 'apply'; & $job '9002-h' '' @{ ana_gorev = '9001-a' }; & $job '9003-h' '' @{ ana_gorev = '9002-h'; asama = 'gelistirme' }
    & $waits 'help job of a help job'
    & $reset; & $setStages (& $stage '#9001'); & $job '9001-a' 'apply' @{ canliya_alim = [pscustomobject]@{ durum = 'bekliyor'; zaman = (Simdi) } }
    & $waits 'open card on a finished job'
    [void](Bekleyen-Yanitla ([string](& $cardOf '9001-a').kart_id) 'sonra'); & $waits 'postponed card'
    & $reset; & $setStages (& $stage '#9001'); & $job '9001-a' 'apply' @{ dal = 'ekip/x'; commit = 'abc1234'; autoMerge = [pscustomobject]@{ state = 'waiting' } }
    & $waits 'automatic merge waiting'
    & $change '9001-a' @{ autoMerge = $null }; & $waits 'branch without a merge result'
    & $change '9001-a' @{ birlestirme = [pscustomobject]@{ durum = 'deneniyor'; zaman = (Simdi) } }; & $waits 'merge in progress'
    & $change '9001-a' @{ birlestirme = $merged }; & $pass; Dogrula 'merged: the step opens' (@(& $opened).Count -eq 1) (& $count)
    & $reset; & $setStages (& $stage '#9001, düzeltme #9002'); & $job '9001-a' 'apply'; & $job '9002-other' '' @{ asama = 'test' }
    & $waits 'another job named in the "Yapıldı" line is unfinished'
    & $change '9002-other' @{ asama = 'tamam'; dal = 'ekip/y'; commit = 'abc1234' }; & $waits 'the named job is not merged'
    & $change '9002-other' @{ asama = 'iptal' }; & $pass; Dogrula 'a cancelled named job does not block, and the unrelated job is not the last job' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 0) (& $count)
    # Merged by hand, no merge record (as with #0327): the repository answers
    & $reset
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & git init -q $repo 2>&1 | Out-Null; & git -C $repo symbolic-ref HEAD refs/heads/main 2>&1 | Out-Null
    & git -C $repo -c user.name=Test -c user.email=test@localhost commit -q --allow-empty -m first 2>&1 | Out-Null
    $sha = ([string](& git -C $repo rev-parse --short HEAD)).Trim(); $ErrorActionPreference = $e
    & $setStages (& $stage '#9001'); & $job '9001-a' 'apply' @{ dal = 'ekip/gone'; commit = $sha }; & $pass
    Dogrula 'merged by hand without a record: the commit in main counts' (@(& $opened).Count -eq 1) "$sha; $(& $count)"
    # A check and its "Devam:" correction, as with #0361 and #0369
    & $reset; & $setStages (& $stage '#9001' '' '' $false 'KALDI #8003'); & $job '9001-a' 'apply'; & $job '9002-b' 'check' @{ asama = 'yeni' } "Notes added by hand`n"
    & $pass
    & $setStages (& $stage '#9001' 'KALDI' '#9002' $false 'KALDI #8003'); & $change '9002-b' @{ asama = 'tamam'; devam_gorevi = '9003-c' }; & $job '9003-c' '' @{ baslik = "Devam: $checkTitle"; onceki_gorev = '9002'; asama = 'gelistirme' }
    & $waits 'correction as a follow-up of the check'
    & $setStages (& $stage '#9001, düzeltme #9003' '' '' $false 'KALDI #8003, KALDI #9002'); & $change '9003-c' @{ asama = 'tamam' }; & $pass; $o = @(& $opened)
    Dogrula 'correction finished: Kontrol opens' ($o.Count -eq 1 -and $o[0].baslik -ceq $checkTitle) (& $count)

    # ------------------------------------------------------------ X
    Write-Host ''; Write-Host 'X: stops'
    $marked = & $stage '#9001'
    & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ asama = 'takildi'; takildi_zamani = (Simdi); takildi_asama = 'gelistirme'; cozum_durumu = '' }
    & $waits 'stuck, still with the Incident Manager'
    & $change '9001-a' @{ cozum_durumu = 'kullanici'; cozum_kullaniciya = 'x' }
    & $expectStop 'a. stuck and left to the owner' '#9001'
    Dogrula 'a. the stuck job keeps its own card, no second one' (-not (Gorev-Oku '9001-a').programStop -and [bool](& $cardOf '9001-a'))
    & $answer '9001-a' 'onayla'; & $pass
    Dogrula 'a. resumed: still nothing opens while it runs' ((Gorev-Oku '9001-a').asama -eq 'gelistirme' -and @(& $opened).Count -eq 0)
    & $change '9001-a' @{ asama = 'tamam'; cozum_durumu = '' }; & $pass
    Dogrula 'a. finished after that: the step opens, no further message' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 1) (& $count)

    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'iptal' }
    & $expectStop 'b. cancelled' 'cancelled'
    $c = & $cardOf '9001-a'
    Dogrula 'b. card on the cancelled job: question, four choices' ($c -and $c.durum -eq 'acik' -and $c.ne.Contains('Aşama 1') -and (@($c.dugmeler) -join ',') -ceq 'onayla,yanit,kapat,sonra' -and @($c.secenekler.Keys).Count -eq 4)
    & $answer '9001-a' 'onayla'; & $pass 2; $g = Gorev-Oku '9001-a'
    Dogrula 'b. continue: one Uygula job, the old job stays cancelled, no second stop' ($g.asama -eq 'iptal' -and @(& $opened).Count -eq 1 -and @(& $messages).Count -eq 1) (& $count)
    & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ kapatildi = [pscustomobject]@{ zaman = (Simdi) }; dal = 'ekip/x'; commit = 'abc1234' }
    & $expectStop 'b. closed by the owner' 'closed' $false

    & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ dal = 'ekip/x'; commit = 'abc1234'; birlestirme = [pscustomobject]@{ durum = 'reddedildi'; neden = 'x'; zaman = (Simdi) } }
    & $expectStop 'c. not merged' 'merged'
    & $answer '9001-a' 'onayla'; & $pass 2
    Dogrula 'c. "continue" without a merge: stops again with a new message and a new card' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 2 -and [bool](& $cardOf '9001-a') -and (Bekleyen-Gorev-Kartlari (Gorev-Oku '9001-a') (Gorev-Klasoru '9001-a')).Count -eq 1) (& $count)
    & $change '9001-a' @{ birlestirme = $merged }; & $pass 2
    Dogrula 'c. merged by hand: the programme goes on and the old card is gone' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 2 -and -not (& $cardOf '9001-a')) (& $count)

    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'yeni' }; & $pass; & $change '9001-a' @{ asama = 'tamam' }
    & $expectStop 'd. lines unchanged' 'without changing'
    $before = [string](Gorev-Oku '9001-a').asama
    & $answer '9001-a' 'yanit' 'The approval is recorded now.'; & $pass 2; $g = Gorev-Oku '9001-a'
    Dogrula 'd. reply: one job opens; the card never starts a deployment' ($before -eq 'tamam' -and $g.asama -eq 'tamam' -and -not $g.canliya_al_onaylandi -and $g.programStop.state -ceq 'answered' -and @(& $opened).Count -eq 1 -and @(& $messages).Count -eq 1 -and (Metin-Oku (Join-Path (Gorev-Klasoru '9001-a') 'gorev.md')).Contains('The approval is recorded now.')) (& $count)
    & $reset; & $setStages $marked; & $job '9001-a' 'check'
    & $expectStop 'd. enabled later, the check wrote no result' 'without changing' $false
    & $answer '9001-a' 'kapat'; & $pass 2; & $restart; $script:JobListCache = $null
    Dogrula 'd. closed card: the programme stays stopped, the job is not closed' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 1 -and -not (Gorev-Oku '9001-a').kapatildi -and -not (& $cardOf '9001-a')) (& $count)
    & $setStages (& $stage '#9001' 'KALDI' '#9002'); & $job '9002-b' 'check'; & $pass 2
    Dogrula 'd. a new programme job finished: the programme goes on' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 1) (& $count)

    & $reset; & $setStages (& $stage '#9001' 'KALDI' '#9002' $false 'KALDI #8003, KALDI #8004'); & $job '9001-a' 'apply'; & $job '9002-b' 'check'
    & $expectStop 'e. third failure in a row' 'three times'
    & $answer '9002-b' 'onayla'; & $pass 2; $o = @(& $opened)
    Dogrula 'e. continue: exactly one more Uygula' ($o.Count -eq 1 -and $o[0].baslik -ceq $applyTitle -and @(& $messages).Count -eq 1) (& $count)
    foreach ($x in $o) { $script:Made[[string]$x.id] = $true; & $change ([string]$x.id) @{ asama = 'tamam' } }
    & $job '9010-d' 'check'; & $setStages (& $stage '#9001, düzeltme #9003' 'KALDI' '#9010' $false 'KALDI #8003, KALDI #8004, KALDI #9002'); & $pass 2
    Dogrula 'e. another failure stops again with a new message' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 2) (& $count)

    & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ asama = 'gelistirme' }; & $pass; & $change '9001-a' @{ asama = 'tamam' }
    [IO.File]::Delete($programFile)
    & $expectStop 'f. file missing' 'not found'
    & $setStages $marked; & $pass 2
    Dogrula 'f. repairing the file alone does not continue' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 1) (& $count)
    & $answer '9001-a' 'onayla'; & $pass 2
    Dogrula 'f. repaired and answered: the step opens' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 1) (& $count)
    foreach ($x in @(@('contradictory', (& $compose (& $stage '#9001' 'GEÇTİ' '#9002')), 'contradict'), @('without a fixed title', (& $compose $marked).Replace("- Başlık: ``$checkTitle``", ''), 'fixed title'), @('unexpected stage lines', (& $compose $marked).Replace('- [x] Kontrol edildi', '- [?] Kontrol edildi'), 'expected form'))) {
        & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ asama = 'gelistirme' }; & $pass; & $change '9001-a' @{ asama = 'tamam' }; & $write $x[1]
        & $expectStop "f. file $($x[0])" $x[2] $false
    }
    & $reset; & $write 'nothing here'; & $job '9001-a' 'apply'; & $expectStop 'f. never readable, no job known' 'expected form'
    & $setStages $marked; & $pass 2
    Dogrula 'f. readable now: the card goes to the last job, without a second message or a step' ([bool](& $cardOf '9001-a') -and @(& $opened).Count -eq 0 -and @(& $messages).Count -eq 1) (& $count)
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'; $real = $script:OpenProgramJob
    try { $script:OpenProgramJob = { throw 'simulated failure' }; & $pass 6 } finally { $script:OpenProgramJob = $real }
    Dogrula 'job cannot be opened: one message after three attempts' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 1 -and ([string]@(& $messages)[0].metin).Contains('three attempts')) (& $count)
    & $answer '9001-a' 'onayla'; & $pass 2; Dogrula 'answered: it is tried again and opens' (@(& $opened).Count -eq 1) (& $count)

    # ------------------------------------------------------------ R
    Write-Host ''; Write-Host 'R: restart'
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'
    & $restart; $script:JobListCache = $null; & $restart; & $pass 2
    Dogrula 'restart before the job was created: opened once' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 0) (& $count)
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'
    [void](& $script:OpenProgramJob 'demo' $checkTitle $checkBody)   # created, but the office stopped before the state was saved
    & $restart; $script:JobListCache = $null; & $pass 2
    Dogrula 'restart after the job was created, state not saved: not opened again' (@(& $opened).Count -eq 1 -and @(& $messages).Count -eq 0) (& $count)
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'; [IO.File]::WriteAllText((Join-Path $YolDurum 'program-advance.json'), '{ broken', $utf8)
    & $pass 2; Dogrula 'unreadable state file: nothing opens, no message' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 0) (& $count)

    # ------------------------------------------------------------ O
    Write-Host ''; Write-Host 'O: off and other jobs'
    foreach ($x in @(@('setting missing', $null), @('list missing', [pscustomobject]@{}), @('list empty', [pscustomobject]@{ etkin = @() }), @('another programme', [pscustomobject]@{ etkin = @('ingilizce') }), @('invalid names', [pscustomobject]@{ etkin = @('..\programlar\demo', '../demo', 'a..b', '', $true) }))) {
        & $reset; & $setStages $marked; & $job '9001-a' 'apply'; & $setSettings $x[1]; & $pass 2
        Dogrula "off: $($x[0])" (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $YolDurum 'program-advance.json'))) (& $count)
    }
    & $reset; & $setSettings ([pscustomobject]@{ etkin = 'demo' }); & $setStages $marked; & $job '9001-a' 'apply'; & $pass 2
    Dogrula 'a single name instead of a list works' (@(& $opened).Count -eq 1) (& $count)
    & $reset; & $setStages $marked; & $job '9001-other' ''; & $job '9002-title' '' @{ baslik = $checkTitle }; & $waits 'other jobs of the project: other title, or the title without the fixed text'
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'; Remove-Item -LiteralPath $programDir -Recurse -Force; & $waits 'floor without the programme folder'
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'; $durdur = Join-Path $kum 'DURDUR'; [IO.File]::WriteAllText($durdur, 'test'); & $waits 'paused office'

    # ------------------------------------------------------------ L
    Write-Host ''; Write-Host 'L: main loop'
    $saved = @{}; $results = @()
    $stubs = @('Kendi-Projesi-Hazirla', 'Bekleyen-Gecisi', 'Rapor-Uret', 'Mesaide-mi', 'Cozulecek-Gorev', 'Yardim-Gorevleri-Kontrol', 'Yardim-Bekleyenleri-Kontrol', 'Kat-Yazismalari-Senkron', 'Ozet-Kontrol',
        'Kategorilenecek-Gorev', 'Yonetim-Degerlendirmesi-Gerekli', 'Ekip-Durumu-Kisa', 'Siradaki-Gorev')
    foreach ($fn in $stubs) { $saved[$fn] = (Get-Item -LiteralPath "function:$fn").ScriptBlock }
    try {
        # Kendi-Projesi-Hazirla must never run here (real mirror); Siradaki-Gorev would start the opened job with a real agent
        function Kendi-Projesi-Hazirla {}; function Bekleyen-Gecisi {}; function Rapor-Uret {}; function Mesaide-mi { $true }; function Cozulecek-Gorev { $null }
        function Yardim-Gorevleri-Kontrol {}; function Yardim-Bekleyenleri-Kontrol {}; function Kat-Yazismalari-Senkron {}; function Ozet-Kontrol {}
        function Kategorilenecek-Gorev { $null }; function Yonetim-Degerlendirmesi-Gerekli { $false }; function Ekip-Durumu-Kisa { 'test' }; function Siradaki-Gorev { $null }
        try { $results += [string](Ekip-Dongusu -BosBitir) } catch { $results += "error: $($_.Exception.Message)" }
        $paused = @(& $opened).Count
        Remove-Item -LiteralPath $durdur -Force
        foreach ($i in 1..2) { try { $results += [string](Ekip-Dongusu -BosBitir) } catch { $results += "error: $($_.Exception.Message)" } }
    } finally {
        foreach ($fn in $stubs) { Set-Item -Path "function:$fn" -Value $saved[$fn] }
        if (Test-Path -LiteralPath $durdur) { Remove-Item -LiteralPath $durdur -Force }
    }
    Dogrula 'the loop opens nothing while paused and exactly one step afterwards' (($results -join ',') -ceq 'bitti,bitti,bitti' -and $paused -eq 0 -and @(& $opened).Count -eq 1) "$($results -join ','); paused $paused; $(& $count)"

    # ------------------------------------------------------------ U
    Write-Host ''; Write-Host 'U: panel functions'
    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'iptal' }; & $job '9000-old' '' @{ asama = 'iptal' }; & $pass
    $panelFile = Join-Path $ust 'panel.ps1'; $panelOut = Join-Path $ust 'panel.json'
    [IO.File]::WriteAllText($panelFile, @'
param([string]$Root, [string]$Out)
. (Join-Path $Root 'ofis\ofis.ps1') -YalnizIslevler
Kat-Sec 'ana'
$first = Bekleyenler-Bilgisi
$card = $first.kartlar[0]
[void](Bekleyen-Yanitla ([string]$card.kart_id) 'onayla')
$second = Bekleyenler-Bilgisi
$r = [ordered]@{ count = $first.sayi; building = $first.toplam_bina; job = [string]$card.gorev_id; question = [string]$card.ne; after = $second.sayi; state = [string]$second.kartlar[0].durum }
[IO.File]::WriteAllText($Out, ($r | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
'@, $bom)
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { & $ps -NoProfile -ExecutionPolicy Bypass -File $panelFile $kum $panelOut 2>&1 | ForEach-Object { Write-Host "    $_" } } finally { $ErrorActionPreference = $e }
    $u = Json-Oku $panelOut
    Dogrula 'card of the cancelled job in the list and in both counts; after the answer "isleniyor" and not counted' ($u -and [int]$u.count -eq 1 -and [int]$u.building -eq 1 -and $u.job -ceq '9001-a' -and ([string]$u.question).Contains('demo') -and [int]$u.after -eq 0 -and $u.state -ceq 'isleniyor') ($u | ConvertTo-Json -Compress)
    $script:JobListCache = $null; Kart-Yanitlarini-Isle; & $pass 2
    Dogrula 'the loop applies the panel answer: one step opens' (@(& $opened).Count -eq 1) (& $count)

    # ------------------------------------------------------------ Q (QA)
    Write-Host ''; Write-Host 'Q: message content, later, queue order, two programmes, floors'
    # Criterion 10: the one message names the programme, the stage, the reason and what to do
    $full = {
        param([string]$Name, [string]$Reason, [string]$Todo)
        & $pass 2
        $m = @(& $messages)
        $text = ''; if ($m.Count) { $text = [string]$m[0].metin }
        Dogrula "message complete (programme, stage, reason, action): $Name" ($m.Count -eq 1 -and ([string]$m[0].baslik).Contains('demo') -and $text.Contains('Aşama 1 · İkinci aşama') -and $text.Contains($Reason) -and $text.Contains($Todo) -and (Kullanici-Metni-Temiz $text)) (& $count)
    }
    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'iptal' }; & $full 'cancelled' 'cancelled or closed' 'approve continuing on the programme card'
    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'reddedildi' }; & $full 'rejected' 'cancelled or closed' 'approve continuing'
    & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ asama = 'takildi'; takildi_zamani = (Simdi); takildi_asama = 'gelistirme'; cozum_durumu = 'incelenemedi' }; & $full 'stuck' 'is stuck' 'press "Continue"'
    & $reset; & $setStages $marked; & $job '9001-a' 'apply' @{ dal = 'ekip/x'; commit = 'abc1234'; birlestirme = [pscustomobject]@{ durum = 'dal_yok'; neden = 'x'; zaman = (Simdi) } }; & $full 'branch gone' 'could not be merged' 'retry Merge'
    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'yeni' }; & $pass; & $change '9001-a' @{ asama = 'tamam' }; & $full 'unchanged' 'without changing' 'approve continuing'
    & $reset; & $setStages (& $stage '#9001' 'KALDI' '#9002' $false 'KALDI #8003, KALDI #8004'); & $job '9002-b' 'check'; & $full 'third failure' 'three times' 'approve continuing'

    # "Later" keeps the card and the stop; nothing is repeated
    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'iptal' }; & $pass
    & $answer '9001-a' 'sonra'; & $pass 3; & $restart; $script:JobListCache = $null
    Dogrula '"later": card stays postponed, nothing opens, no second message' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 1 -and @(Bekleyen-Kartlar).Count -eq 1 -and (Bekleyen-Gorev-Kartlari (Gorev-Oku '9001-a') (Gorev-Klasoru '9001-a'))[0].durum -ceq 'ertelendi') (& $count)

    # Criterion 15: the opened job waits its turn behind an older job of the same priority
    & $reset; & $setStages $marked; & $job '9001-a' 'apply'; & $job '9002-other' '' @{ asama = 'yeni'; oncelik = 2 }; & $pass
    $next = Siradaki-Gorev
    Dogrula 'queue: an older waiting job of the same priority is picked first' (@(& $opened).Count -eq 1 -and $next -and $next.id -ceq '9002-other') "next $($next.id)"

    # Two programmes in the list: a finished job advances only its own programme
    & $reset
    $secondDir = Join-Path $kum 'programlar\second'; [void][IO.Directory]::CreateDirectory($secondDir)
    $secondText = (& $compose $marked).Replace($applyTitle, 'Second programme: carry out').Replace($checkTitle, 'Second programme: check').Replace($applyBody, 'Second apply text.').Replace($checkBody, 'Second check text.')
    [IO.File]::WriteAllText((Join-Path $secondDir 'PROGRAM.md'), $secondText, $utf8)
    & $setStages $marked; & $setSettings ([pscustomobject]@{ etkin = @('demo', 'second') }); & $job '9001-a' 'apply'; & $pass 3; $o = @(& $opened)
    Dogrula 'two programmes: only the one with the finished job advances' ($o.Count -eq 1 -and $o[0].ipucu -ceq 'demo' -and $o[0].baslik -ceq $checkTitle -and @(& $messages).Count -eq 0) (& $count)
    Remove-Item -LiteralPath $secondDir -Recurse -Force

    # Turkish floor: the stop message and card come from tr.json
    & $reset; & $setStages $empty; & $job '9001-a' 'apply' @{ asama = 'iptal' }
    $t = [IO.File]::ReadAllText($settingsFile, $bom) | ConvertFrom-Json; $t.language = 'tr'
    [IO.File]::WriteAllText($settingsFile, ($t | ConvertTo-Json -Depth 12), $bom); Ayarlari-Yukle
    & $pass 2
    $all = @(Get-Content -LiteralPath (Join-Path $YolDurum 'bildirimler.jsonl') -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json })
    $c = & $cardOf '9001-a'
    Dogrula 'Turkish: message and card in Turkish' ($all.Count -eq 1 -and $all[0].baslik -ceq 'Program durdu: demo' -and ([string]$all[0].metin).Contains('iptal edildi ya da kapatıldı') -and $c -and $c.neden.Contains('program kartında')) "$($all[0].baslik) | $($all[0].metin)"

    # A second team floor with its own programme: the job is created on that floor, the main floor gets nothing
    $floorsFile = Join-Path $kum 'katlar.json'; $floorsBefore = [IO.File]::ReadAllText($floorsFile, $utf8)
    try {
        [IO.File]::WriteAllText($floorsFile, '{ "sirket": "Test", "katlar": [ { "id": "ana", "ad": "AI Team Office", "kisa_ad": "AI Team", "kat_no": 0, "tur": "ekip", "kok": "" }, { "id": "lab", "ad": "Lab", "kisa_ad": "Lab", "kat_no": 1, "tur": "ekip", "kok": "katlar\\lab" } ] }', $utf8)
        & $reset
        $floor = Join-Path $kum 'katlar\lab'
        New-Item -ItemType Directory -Force (Join-Path $floor 'programlar\demo'), (Join-Path $floor 'gorevler\9001-a'), (Join-Path $floor 'durum') | Out-Null
        foreach ($n in @('ayarlar.json', 'kadro.json', 'projeler.json')) { Copy-Item -LiteralPath (Join-Path $kum $n) -Destination $floor }
        [IO.File]::WriteAllText((Join-Path $floor 'programlar\demo\PROGRAM.md'), (& $compose $marked), $utf8)
        & $job '9001-a' 'apply'
        foreach ($n in @('gorev.md', 'durum.json')) { Copy-Item -LiteralPath (Join-Path (Gorev-Klasoru '9001-a') $n) -Destination (Join-Path $floor 'gorevler\9001-a') }
        Remove-Item -LiteralPath (Gorev-Klasoru '9001-a') -Recurse -Force; $script:Made = @{}
        Remove-Item -LiteralPath $programDir -Recurse -Force
        & $pass 2
        Dogrula 'floor without the programme (main): nothing' (@(& $opened).Count -eq 0 -and @(& $messages).Count -eq 0) (& $count)
        $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & $ps -NoProfile -ExecutionPolicy Bypass -File $restartFile $kum 'lab' 2>&1 | ForEach-Object { Write-Host "    $_" } } finally { $ErrorActionPreference = $e }
        $labJobs = @(Get-ChildItem -LiteralPath (Join-Path $floor 'gorevler') -Directory)
        $mainJobs = @(Get-ChildItem -LiteralPath $YolGorev -Directory)
        Dogrula 'other floor: exactly one job, created in that floor''s own folder' ($labJobs.Count -eq 2 -and $mainJobs.Count -eq 0) "lab: $(($labJobs.Name) -join ', '); main: $($mainJobs.Count)"
    } finally { $env:AIEKIP_KAT = ''; [IO.File]::WriteAllText($floorsFile, $floorsBefore, $utf8) }
} catch {
    $script:Kalan++; $script:Toplam++
    Write-Host "  [KALDI] unexpected error: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')"
} finally {
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $($script:Toplam - $script:Kalan)/$($script:Toplam) denetim geçti"
if ($script:Kalan -or $script:Toplam -eq 0) { exit 1 }
exit 0
