<#
program-advance.ps1 - Opens the next step of an enabled programme by itself (#0375). ekip.ps1 dot-sources it.

  A programme is a folder programlar\<name> with a PROGRAM.md checklist. When the last job of the programme is finished (and its branch
  is merged), the main loop reads the live PROGRAM.md and opens the next job with the fixed title and text written there:
    "Yapıldı" marked, no result -> Kontrol   ·   result KALDI -> Uygula   ·   untouched stage -> Uygula   ·   all checked -> message only

  Setting : ayarlar.json > program_ilerlet.etkin (list of folder names). Missing or empty = off. Only the owner changes the list; nothing
            here writes to it. A floor without the folder does nothing.
  Jobs    : created only by is-ver.ps1. A programme job (root) has a fixed title and the first line of that fixed text; its follow-ups
            (onceki_gorev, "Önceki iş") and help jobs (ana_gorev) belong to it at any depth. The project or hint never decides.
  One job : nothing opens while a job of the programme is open, has a waiting card or waits for its merge.
  Stops   : stuck (left to the owner), cancelled, not merged, stage lines unchanged, third failure in a row, PROGRAM.md not readable in the
            expected form, job could not be opened. One message and one card (durum.json > programStop of the last job; the card itself is
            derived in bekleyenler.ps1). Only the owner's answer or a newly finished programme job continues the programme.
  State   : durum\program-advance.json. An unreadable state file opens nothing.
  It grants no permission: approvals, cards, limits and the queue work as for every other job.

Script blocks, not functions (the engine opens no new function names, English-transition dictionary). Definitions only at the top level.
#>

$script:ProgramAdvanceLogged = @{}     # one log line per problem and process, not one per loop turn
$script:ProgramAdvanceParents = @{}    # job id -> "Önceki iş" numbers of old follow-ups (the line is written once, when the job is created)
$script:ProgramAdvanceMerged = @{}     # "folder|commit" known to be in the main branch
$script:ProgramAdvanceStateFile = 'program-advance.json'

$script:WriteProgramLogOnce = {
    param([string]$Key, [string]$Text)
    if ($script:ProgramAdvanceLogged.ContainsKey($Key)) { return }
    $script:ProgramAdvanceLogged[$Key] = $true
    Gunluk $Text 'UYARI'
}
# Enabled programme names that exist on this floor
$script:GetEnabledPrograms = {
    $names = New-Object 'System.Collections.Generic.List[string]'
    if (-not $Ayar -or -not $Ayar.program_ilerlet) { return }
    foreach ($entry in @($Ayar.program_ilerlet.etkin)) {
        if ($null -eq $entry) { continue }
        $name = ''; if ($entry -is [string]) { $name = $entry.Trim() }
        if (-not $name -and $entry -is [string]) { continue }
        if ($name -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$' -or $name.Contains('..')) {
            & $script:WriteProgramLogOnce "name|$entry" 'Programme advance: an invalid name in program_ilerlet.etkin was skipped'
            continue
        }
        if (@($names | Where-Object { $_ -eq $name }).Count) { continue }
        if ([IO.Directory]::Exists((Join-Path (Join-Path $Kok 'programlar') $name))) { $names.Add($name) }
    }
    foreach ($name in $names) { $name }
}

# ---------------------------------------------------------------- PROGRAM.md
# Text -> { ok; code; detail; stageText; stages; current; texts }. Strict: anything unexpected is an error (code: stages | texts |
# contradiction), never a guess. Regular expressions are case-sensitive .NET calls, so the Windows culture does not matter.
$script:ReadProgramText = {
    param([string]$Text)
    $fail = { param([string]$Code, [string]$Detail, [string]$Stage = '') [pscustomobject]@{ ok = $false; code = $Code; detail = $Detail; stageText = $Stage; stages = @(); current = $null; texts = $null } }
    $lines = $Text.Replace("`r`n", "`n").Split([char]10)
    $fenced = New-Object 'bool[]' $lines.Count
    $inside = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ([regex]::IsMatch($lines[$i], '^\s*```')) { $fenced[$i] = $true; $inside = -not $inside } else { $fenced[$i] = $inside }
    }
    if ($inside) { return (& $fail 'texts' 'a code block is not closed') }
    # First and one-past-last line of a "## " section; nothing when the heading is missing or doubled
    $section = {
        param([string]$Heading)
        $at = @(for ($k = 0; $k -lt $lines.Count; $k++) { if (-not $fenced[$k] -and $lines[$k].TrimEnd() -ceq $Heading) { $k } })
        if ($at.Count -ne 1) { return }
        $last = $lines.Count
        for ($k = $at[0] + 1; $k -lt $lines.Count; $k++) { if (-not $fenced[$k] -and $lines[$k].StartsWith('## ', [StringComparison]::Ordinal)) { $last = $k; break } }
        ($at[0] + 1); $last
    }

    # ---- stages
    $range = @(& $section '## Aşamalar')
    if ($range.Count -ne 2) { return (& $fail 'stages' 'the stages section is missing or doubled') }
    $raw = New-Object 'System.Collections.Generic.List[object]'
    $open = $null
    for ($i = $range[0]; $i -lt $range[1]; $i++) {
        if ($fenced[$i]) { continue }
        $l = $lines[$i].TrimEnd()
        if ($l.StartsWith('### ', [StringComparison]::Ordinal)) {
            $m = [regex]::Match($l, '^### (Aşama (\d{1,3}) · .*\S)$')
            if (-not $m.Success) { return (& $fail 'stages' "unexpected heading in line $($i + 1)") }
            $n = [int]$m.Groups[2].Value
            if ($raw.Count -and $n -ne $raw[$raw.Count - 1].number + 1) { return (& $fail 'stages' "stage numbers are not consecutive (line $($i + 1))") }
            $open = @{ number = $n; text = $m.Groups[1].Value; done = @(); result = @(); checked = @(); history = @() }
            $raw.Add($open)
            continue
        }
        if (-not $open) { continue }
        if ([regex]::IsMatch($l, '^\s*-\s*\[[^\]]*\]\s*Yapıldı')) { $open.done += $l }
        elseif ([regex]::IsMatch($l, '^\s*-\s*Kontrol sonucu\s*:')) { $open.result += $l }
        elseif ([regex]::IsMatch($l, '^\s*-\s*\[[^\]]*\]\s*Kontrol edildi')) { $open.checked += $l }
        elseif ([regex]::IsMatch($l, '^\s*-\s*Geçmiş\s*:')) { $open.history += $l }
    }
    if (-not $raw.Count) { return (& $fail 'stages' 'no stage found') }
    $stages = New-Object 'System.Collections.Generic.List[object]'
    foreach ($r in $raw) {
        foreach ($part in @('done', 'result', 'checked', 'history')) { if (@($r[$part]).Count -ne 1) { return (& $fail 'stages' "stage $($r.number): the '$part' line is missing or doubled" $r.text) } }
        $doneLine = [string]$r.done[0]; $resultLine = [string]$r.result[0]; $checkedLine = [string]$r.checked[0]; $historyLine = [string]$r.history[0]
        $d = [regex]::Match($doneLine, '^- \[( |x)\] Yapıldı(?: · iş no:(.*))?$')
        $s = [regex]::Match($resultLine, '^- Kontrol sonucu:\s*([^·]*?)\s*(?:·(.*))?$')
        $c = [regex]::Match($checkedLine, '^- \[( |x)\] Kontrol edildi$')
        if (-not $d.Success -or -not $s.Success -or -not $c.Success) { return (& $fail 'stages' "stage $($r.number): a stage line has an unexpected form" $r.text) }
        $result = $s.Groups[1].Value
        if (@('', 'GEÇTİ', 'KALDI') -cnotcontains $result) { return (& $fail 'stages' "stage $($r.number): unknown check result" $r.text) }
        $done = $d.Groups[1].Value -ceq 'x'; $checked = $c.Groups[1].Value -ceq 'x'
        $jobNumbers = @([regex]::Matches($d.Groups[2].Value, '#(\d{4})(?!\d)') | ForEach-Object { $_.Groups[1].Value })
        $problem = ''
        if ($result -and -not $done) { $problem = 'a result is written but the work is not marked' }
        elseif ($checked -and ($result -cne 'GEÇTİ' -or -not $done)) { $problem = 'checked without a passed result' }
        elseif ($result -ceq 'GEÇTİ' -and -not $checked) { $problem = 'passed but the box is empty' }
        elseif ($done -and -not $jobNumbers.Count) { $problem = 'marked without a job number' }
        elseif ($checked -and $stages.Count -and -not $stages[$stages.Count - 1].checked) { $problem = 'checked while an earlier stage is not' }
        if ($problem) { return (& $fail 'contradiction' "stage $($r.number): $problem" $r.text) }
        # Failures in a row: this KALDI plus the different ones in the history line, counted after the last GEÇTİ there
        $failures = 0
        if ($result -ceq 'KALDI') {
            $history = $historyLine; $p = $history.LastIndexOf('GEÇTİ', [StringComparison]::Ordinal); if ($p -ge 0) { $history = $history.Substring($p) }
            $seen = @{}
            foreach ($m in [regex]::Matches($history, 'KALDI\s+#(\d{4})(?!\d)')) { $seen[$m.Groups[1].Value] = $true }
            $own = [regex]::Match($s.Groups[2].Value, '#(\d{4})(?!\d)')
            if ($own.Success) { $seen[$own.Groups[1].Value] = $true; $failures = $seen.Keys.Count } else { $failures = $seen.Keys.Count + 1 }
        }
        $stages.Add([pscustomobject]@{ number = $r.number; text = $r.text; done = $done; jobs = $jobNumbers; result = $result; checked = $checked; failures = $failures
                lines = (@($doneLine, $resultLine, $checkedLine, $historyLine) -join "`n") })
    }

    # ---- fixed texts
    $range = @(& $section '## Ofise verilecek metinler')
    if ($range.Count -ne 2) { return (& $fail 'texts' 'the section with the fixed texts is missing or doubled') }
    $found = @{}
    foreach ($label in @('Uygula', 'Kontrol')) {
        $at = @(for ($i = $range[0]; $i -lt $range[1]; $i++) { if (-not $fenced[$i] -and $lines[$i].TrimEnd() -ceq "**$label**") { $i } })
        if ($at.Count -ne 1) { return (& $fail 'texts' "the text '$label' is missing or doubled") }
        $stop = $range[1]
        for ($i = $at[0] + 1; $i -lt $range[1]; $i++) { if (-not $fenced[$i] -and [regex]::IsMatch($lines[$i], '^\*\*[^*]+\*\*\s*$')) { $stop = $i; break } }
        $titles = @(); $marks = @()
        for ($i = $at[0] + 1; $i -lt $stop; $i++) {
            if ($fenced[$i]) { if ([regex]::IsMatch($lines[$i], '^\s*```')) { $marks += $i }; continue }
            $m = [regex]::Match($lines[$i], '^- Başlık:\s*`([^`]*\S[^`]*)`\s*$'); if ($m.Success) { $titles += $m.Groups[1].Value }
        }
        if ($titles.Count -ne 1) { return (& $fail 'texts' "the title of '$label' is missing or doubled") }
        if ($marks.Count -ne 2 -or $lines[$marks[0]].TrimEnd() -cne '```text' -or $lines[$marks[1]].TrimEnd() -cne '```' -or $marks[1] -le $marks[0] + 1) { return (& $fail 'texts' "the text block of '$label' is missing or doubled") }
        $body = @($lines[($marks[0] + 1)..($marks[1] - 1)])
        $first = @($body | Where-Object { $_.Trim() } | Select-Object -First 1)
        if (-not $first.Count) { return (& $fail 'texts' "the text of '$label' is empty") }
        $found[$label] = @{ title = [string]$titles[0]; first = ([string]$first[0]).Trim(); body = ($body -join "`n") }
    }
    $texts = [pscustomobject]@{ applyTitle = $found['Uygula'].title; applyFirst = $found['Uygula'].first; applyBody = $found['Uygula'].body
        checkTitle = $found['Kontrol'].title; checkFirst = $found['Kontrol'].first; checkBody = $found['Kontrol'].body }
    if ((& $script:GetPlainTitle $texts.applyTitle) -ceq (& $script:GetPlainTitle $texts.checkTitle)) { return (& $fail 'texts' 'both fixed texts have the same title') }
    $current = $null
    foreach ($s in $stages) { if (-not $s.checked) { $current = $s; break } }
    $stageText = ''; if ($current) { $stageText = $current.text }
    return [pscustomobject]@{ ok = $true; code = ''; detail = ''; stageText = $stageText; stages = $stages.ToArray(); current = $current; texts = $texts }
}
$script:GetPlainTitle = { param([string]$Title) return ([regex]::Replace($Title, '\s+', ' ')).Trim() }
# Reads the live file. With -Retry an unreadable or invalid file is read once more after a short wait (an agent may be writing it).
$script:ReadProgramFile = {
    param([string]$Path, [bool]$Retry)
    for ($try = 0; ; $try++) {
        $read = $null
        try {
            $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms) } finally { $fs.Dispose() }
            # Strict UTF-8: a damaged character must not end up in a job text
            $read = & $script:ReadProgramText ((New-Object Text.UTF8Encoding $false, $true).GetString($ms.ToArray()).TrimStart([char]0xFEFF))
        } catch { $read = [pscustomobject]@{ ok = $false; code = 'missing'; detail = $_.Exception.GetType().Name; stageText = ''; stages = @(); current = $null; texts = $null } }
        if ($read.ok -or -not $Retry -or $try -ge 1) { return $read }
        Start-Sleep -Milliseconds 700
    }
}

# ---------------------------------------------------------------- jobs of the programme
# "Önceki iş" numbers of an old follow-up without onceki_gorev in its record
$script:GetProgramParents = {
    param($Job)
    $id = [string]$Job.id
    if (-not $script:ProgramAdvanceParents.ContainsKey($id)) { $script:ProgramAdvanceParents[$id] = @(Bekleyen-Onceki-Isler (Gorev-Klasoru $id)) }
    return $script:ProgramAdvanceParents[$id]
}
# $Texts: every known pair of fixed titles and first lines. Returns the members { job; id; no; root; kind; help } in job order.
$script:GetProgramJobs = {
    param($Jobs, $Texts)
    $members = @{}
    $rest = New-Object 'System.Collections.Generic.List[object]'
    $fixed = @(foreach ($t in $Texts) {
            [pscustomobject]@{ kind = 'apply'; title = (& $script:GetPlainTitle ([string]$t.applyTitle)); first = [string]$t.applyFirst }
            [pscustomobject]@{ kind = 'check'; title = (& $script:GetPlainTitle ([string]$t.checkTitle)); first = [string]$t.checkFirst } })
    foreach ($job in $Jobs) {
        $no = Bekleyen-No ([string]$job.id)
        if (-not $no -or $members.ContainsKey($no)) { continue }
        $title = & $script:GetPlainTitle ([string]$job.baslik)
        $kind = ''; $md = $null
        foreach ($f in $fixed) {
            if ($kind -or $title -cne $f.title) { continue }
            if ($null -eq $md) { $md = @((Metin-Oku (Join-Path (Gorev-Klasoru ([string]$job.id)) 'gorev.md')).Split([char]10) | ForEach-Object { $_.Trim() }) }
            if ($md -ccontains $f.first) { $kind = $f.kind }
        }
        if ($kind) { $members[$no] = [pscustomobject]@{ job = $job; id = [string]$job.id; no = [int]$no; root = [string]$job.id; kind = $kind; help = $false }; continue }
        $parents = @(); $help = $false
        if ([string]$job.ana_gorev -match '^(\d{4})') { $parents = @($Matches[1]); $help = $true }
        elseif ([string]$job.onceki_gorev -match '^(\d{4})') { $parents = @($Matches[1]) }
        elseif ($title.StartsWith('Devam:', [StringComparison]::Ordinal) -or $title.StartsWith('Düzeltme:', [StringComparison]::Ordinal)) { $parents = @(& $script:GetProgramParents $job) }
        if ($parents.Count) { $rest.Add(@{ job = $job; no = $no; parents = $parents; help = $help }) }
    }
    # Add children until nothing changes: every job joins at most once, so a loop in the links ends too
    do {
        $added = $false
        foreach ($r in $rest) {
            if ($members.ContainsKey($r.no)) { continue }
            foreach ($p in $r.parents) {
                if (-not $members.ContainsKey($p)) { continue }
                $parent = $members[$p]
                $members[$r.no] = [pscustomobject]@{ job = $r.job; id = [string]$r.job.id; no = [int]$r.no; root = $parent.root; kind = $parent.kind; help = ($r.help -or $parent.help) }
                $added = $true
                break
            }
        }
    } while ($added)
    foreach ($m in @($members.Values | Sort-Object no)) { $m }
}
# Is the stuck job really in the owner's hands (the Incident Manager gave it up, is off, or no longer looks at it)?
$script:TestLeftToOwner = {
    param($G)
    if ([string]$G.asama -ne 'takildi') { return $false }
    if ($BekleyenKullaniciCozum -contains [string]$G.cozum_durumu) { return $true }
    if ([string]$G.cozum_durumu) { return $false }
    if (-not (Cozucu-Ustlenir $G)) { return $true }
    return (((Get-Date) - (Takilma-Zamani $G)).TotalHours -gt (Cozucu-Ayari).en_eski_saat)
}
# Is the job's commit in the main branch? The merge record, or (merged by hand, old job without a record) the repository itself
$script:TestJobMerged = {
    param($G)
    if ($BirlestirBitti -contains [string](Birlestir-Alan (Birlestir-Alan $G 'birlestirme') 'durum')) { return $true }
    $folder = [string]$G.klasor; $commit = [string]$G.commit
    if ($commit -cnotmatch '^[0-9a-f]{7,40}$' -or -not $folder -or -not (Test-Path -LiteralPath $folder)) { return $false }
    $key = "$folder|$commit"
    if ($script:ProgramAdvanceMerged.ContainsKey($key)) { return $true }
    Birlestir-Git $folder @('merge-base', '--is-ancestor', $commit, ('refs/heads/' + (Birlestir-Ana-Dal $G))) -Sessiz | Out-Null
    if ($script:GitKod -ne 0) { return $false }
    $script:ProgramAdvanceMerged[$key] = $true
    return $true
}
$script:TestMergeNeeded = { param($G) return ([string]$G.asama -eq 'tamam' -and -not $G.kapatildi -and [bool][string]$G.dal -and [bool][string]$G.commit) }
# Does something of the programme still wait (card, merge, unfinished job named in the stage's "Yapıldı" line)?
$script:TestProgramWaiting = {
    param($Members, $Last, [bool]$LastLeft, $Read, $Jobs)
    foreach ($m in $Members) {
        if ([string](Birlestir-Alan (Birlestir-Alan $m.job 'autoMerge') 'state') -ceq 'waiting' -or (Birlestir-Suruyor-mu $m.job)) { return $true }
        if (& $script:TestProgramStopCard $m.job) { continue }   # the programme's own card is handled with the stop
        $cards = Bekleyen-Gorev-Kartlari $m.job (Gorev-Klasoru $m.id) -IsleniyorDahil
        for ($i = 0; $i -lt $cards.Count; $i++) {
            if ($LastLeft -and $m.id -ceq $Last.id -and [string]$cards[$i].durum -ne 'isleniyor') { continue }   # the stuck job's own card: that is the stop
            return $true
        }
    }
    if ($Read.ok -and $Read.current) {
        foreach ($no in @($Read.current.jobs)) {
            foreach ($job in $Jobs) {
                if ((Bekleyen-No ([string]$job.id)) -cne $no -or ($LastLeft -and [string]$job.id -ceq $Last.id)) { continue }
                if ($JobListClosedStages -notcontains [string]$job.asama) { return $true }
                # The last job's own merge is judged with the stops
                if ([string]$job.id -cne $Last.id -and (& $script:TestMergeNeeded $job) -and -not (& $script:TestJobMerged $job)) { return $true }
            }
        }
    }
    return $false
}

# ---------------------------------------------------------------- state
$script:ReadProgramState = {
    $path = Join-Path $YolDurum $script:ProgramAdvanceStateFile
    if (-not [IO.File]::Exists($path) -and -not [IO.File]::Exists("$path.bak")) { return [pscustomobject]@{ programmes = [pscustomobject]@{} } }
    $state = Json-Oku $path
    if (-not ($state -is [Management.Automation.PSCustomObject]) -or -not ($state.programmes -is [Management.Automation.PSCustomObject])) { return $null }
    return $state
}
# Writes only when something changed since the last write
$script:SaveProgramState = {
    param($Context)
    $text = $Context.state | ConvertTo-Json -Depth 10
    if ($text -ceq $Context.saved) { return }
    Metin-Yaz (Join-Path $YolDurum $script:ProgramAdvanceStateFile) $text
    $Context.saved = $text
}

# ---------------------------------------------------------------- stop, message and card
$script:GetProgramStopTexts = {
    param([string]$Reason, [string]$No)
    $v = @{ NO = $No }
    $why = ''; $todo = & $script:OfficeTextOrLegacy 'notify.programAdvance.actionContinue' 'Nedeni gider, sonra Bekleyenler kutusundaki program kartında devam etmeyi onayla.'
    switch ($Reason) {
        'stuck' {
            $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonStuck' 'Son iş (#{NO}) takıldı ve kararı sana bırakıldı.' $v
            $todo = & $script:OfficeTextOrLegacy 'notify.programAdvance.actionStuck' 'Panelde o işi aç ve "Devam" de; iş bitince program kendiliğinden sürer.'
        }
        'cancelled' { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonCancelled' 'Son iş (#{NO}) iptal edildi ya da kapatıldı.' $v }
        'notMerged' {
            $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonNotMerged' 'Son işin (#{NO}) dalı ana dala birleştirilemedi.' $v
            $todo = & $script:OfficeTextOrLegacy 'notify.programAdvance.actionMerge' 'Nedeni gider ve panelde o işte Birleştir''i yeniden dene; birleşince program kendiliğinden sürer.'
        }
        'unchanged' { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonUnchanged' 'Son iş (#{NO}) aşamanın satırlarını değiştirmeden bitti; bir onay eksik olabilir ya da bir kural başlamaya izin vermemiş olabilir.' $v }
        'failedThree' { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonFailedThree' 'Aynı aşama art arda en az üç kez kontrolden geçemedi. Onaylarsan bir düzeltme işi daha açılır.' }
        'openFailed' { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonOpenFailed' 'Sıradaki iş üç denemede açılamadı.' }
        default {
            if ($Reason -eq 'texts') { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonFileTexts' 'PROGRAM.md içindeki sabit başlık ya da metinlerden biri eksik veya beklenen biçimde değil.' }
            elseif ($Reason -eq 'contradiction') { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonFileContradiction' 'PROGRAM.md içindeki aşama işaretleri birbiriyle çelişiyor.' }
            elseif ($Reason -eq 'stages') { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonFileStages' 'PROGRAM.md içindeki aşama satırları beklenen biçimde değil.' }
            else { $why = & $script:OfficeTextOrLegacy 'notify.programAdvance.reasonFileMissing' 'PROGRAM.md bulunamadı ya da okunamadı.' }
            $todo = & $script:OfficeTextOrLegacy 'notify.programAdvance.actionFile' 'Dosyayı düzelt, sonra Bekleyenler kutusundaki program kartında devam etmeyi onayla.'
        }
    }
    return [pscustomobject]@{ why = $why; todo = $todo }
}
# Changes programStop of one job under its lock, on a fresh copy. $Change gets that copy and returns whether to save it. Returns success.
$script:UpdateProgramStop = {
    param([string]$Id, [scriptblock]$Change)
    $lock = Gorev-Kilidi-Al $Id
    if (-not $lock) { return $false }
    try {
        $g = Gorev-Diskten $Id
        if (-not $g) { return $false }
        if (-not (& $Change $g)) { return $true }
        return [bool](Gorev-Kaydet $g -PassThru).ok
    } finally { Gorev-Kilidi-Birak $lock }
}
# An unanswered card that no longer applies (new job, resumed job, merged by hand). A missing job counts as done.
$script:ClearProgramStop = {
    param($P)
    $id = [string]$P.stop.job
    if ($id -and [IO.Directory]::Exists((Gorev-Klasoru $id))) {
        $ok = & $script:UpdateProgramStop $id { param($g) if ([string]$g.programStop.state -cne 'waiting') { return $false }; Ayarla $g.programStop 'state' 'superseded'; return $true }
        if (-not $ok) { return $false }
    }
    $P.stop = $null
    return $true
}
# Finishes a recorded stop: card on the last job, then the one message. Runs again on the next pass if the card could not be written.
$script:CompleteProgramStop = {
    param($Context, [string]$Name, $P, $Last)
    $stop = $P.stop
    $no = ''; if ($Last) { $no = Bekleyen-No $Last.id }
    $texts = & $script:GetProgramStopTexts ([string]$stop.reason) $no
    $stage = [string]$stop.stage
    if (-not $stage) { $stage = & $script:OfficeTextOrLegacy 'notify.programAdvance.stageUnknown' 'aşama okunamadı' }
    if ($Last -and [string]$stop.reason -cne 'stuck') {
        $options = [pscustomobject][ordered]@{
            onayla = & $script:OfficeTextOrLegacy 'notify.programAdvance.cardContinue' 'Program yeniden değerlendirilir; engel kalmadıysa sıradaki iş açılır. Başka bir onay verilmiş olmaz.'
            yanit = & $script:OfficeTextOrLegacy 'notify.programAdvance.cardReply' 'Notun bu işin kaydına eklenir ve program devam eder; sıradaki işin metni değişmez.'
            kapat = & $script:OfficeTextOrLegacy 'notify.programAdvance.cardClose' 'Kart kapanır ve program durur; elle verilen yeni bir program işi bitince yeniden sürer.'
            sonra = & $script:OfficeTextOrLegacy 'notify.programAdvance.cardLater' 'Kart listede kalır, program beklemeye devam eder.'
        }
        $written = & $script:UpdateProgramStop $Last.id {
            param($g)
            # The card number is made of the time to the second: a second stop of the same job must get another one
            $time = Get-Date
            if ($g.programStop -and [string]$g.programStop.time) { try { $next = ([datetime][string]$g.programStop.time).AddSeconds(1); if ($next -gt $time) { $time = $next } } catch {} }
            Ayarla $g 'programStop' ([pscustomobject][ordered]@{ state = 'waiting'; key = [string]$stop.time; reason = [string]$stop.reason; time = $time.ToString('o'); programme = $Name; stage = $stage
                    question = "${Name} · ${stage}: $($texts.why)"; why = $texts.todo; options = $options })
            return $true
        }
        if (-not $written) { return }
    }
    if ($stop.notified) { return }
    $stop.notified = $true
    & $script:SaveProgramState $Context
    Bekleyen-Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.programAdvance.stoppedTitle' 'Program durdu: {PROGRAMME}' @{ PROGRAMME = $Name }) -Metin (& $script:OfficeTextOrLegacy 'notify.programAdvance.stoppedBody' '{STAGE}: {REASON} {ACTION}' @{ STAGE = (Kisalt $stage 120); REASON = $texts.why; ACTION = $texts.todo }) -Anahtar "program-$Name-$($stop.reason)-$($stop.time)" -Onem 'yuksek'
}
$script:StopProgram = {
    param($Context, [string]$Name, $P, $Last, [string]$Reason, $Read)
    $job = ''; $stuck = ''; if ($Last) { $job = $Last.id; if ($Reason -ceq 'stuck') { $stuck = [string]$Last.job.takildi_zamani } }
    $P.stop = [pscustomobject][ordered]@{ reason = $Reason; job = $job; stuck = $stuck; stage = [string]$Read.stageText; time = (Simdi); notified = $false }
    & $script:SaveProgramState $Context
    Gunluk "Programme ${Name}: stopped ($Reason$(if ($Read.detail) { "; $($Read.detail)" }); last job: $(if ($job) { $job } else { 'none' }))" 'UYARI'
    & $script:CompleteProgramStop $Context $Name $P $Last
}

# ---------------------------------------------------------------- decision
# Did the last job leave the stage lines as they were when its root was first seen? $Step: what would be opened now
$script:TestStageUnchanged = {
    param($P, $Read, $Last, [string]$Step)
    $b = $P.baseline
    if ($b -and [string]$b.root -ceq $Last.root) {
        $now = ''; foreach ($s in $Read.stages) { if ($s.number -eq [int]$b.stage) { $now = $s.lines } }
        if ($now -cne [string]$b.lines) { return $false }
        if (-not $b.late) { return $true }
    }
    # No trustworthy starting point (enabled while the job was running): a root job that would only be repeated changed nothing
    return ($Last.id -ceq $Last.root -and $Last.kind -ceq $Step)
}
$script:SetProgramBaseline = {
    param($P, [string]$Root, $Read, [bool]$Late)
    $stage = -1; $lines = ''; if ($Read.current) { $stage = $Read.current.number; $lines = $Read.current.lines }
    $P.baseline = [pscustomobject][ordered]@{ root = $Root; stage = $stage; lines = $lines; late = $Late }
}
# The one way to create the job: is-ver.ps1, in this process (no command line that could change the text) but in its own runspace. Called
# directly it would find the engine's record functions without their $script: tables and fail to read katlar.json. The runspace starts as
# clean as a new process and leaves the engine's variables alone; the floor comes from AIEKIP_KAT as usual. Returns the job id.
$script:OpenProgramJob = {
    param([string]$Name, [string]$Title, [string]$Body)
    $shell = [Management.Automation.PowerShell]::Create()
    try {
        [void]$shell.AddCommand((Join-Path $KodKok 'is-ver.ps1')).AddParameter('Baslik', $Title).AddParameter('Aciklama', $Body).AddParameter('Ipucu', $Name).AddParameter('Oncelik', 2)
        [void]$shell.Invoke()
        foreach ($line in @($shell.Streams.Information)) { $m = [regex]::Match([string]$line, '^İş eklendi: (\d{4}-\S+)\s*$'); if ($m.Success) { return $m.Groups[1].Value } }
        $problem = 'no job number returned'; if ($shell.Streams.Error.Count) { $problem = [string]$shell.Streams.Error[0] }
        throw "is-ver.ps1: $problem"
    } finally { $shell.Dispose() }
}
# One programme, one pass. The order matters: an open job of the programme is looked at before everything else, so a job that was created
# just before a restart (state not saved yet) can never be opened again.
$script:AdvanceProgram = {
    param($Context, [string]$Name, $P, $Jobs)
    $read = & $script:ReadProgramFile (Join-Path (Join-Path (Join-Path $Kok 'programlar') $Name) 'PROGRAM.md') (-not $P.stop)
    if ($read.ok) {
        $t = $read.texts
        if (-not @($P.texts | Where-Object { $_ -and $_.applyTitle -ceq $t.applyTitle -and $_.applyFirst -ceq $t.applyFirst -and $_.checkTitle -ceq $t.checkTitle -and $_.checkFirst -ceq $t.checkFirst }).Count) {
            # Older texts stay known: jobs opened with them still belong to the programme
            $P.texts = @(@($P.texts | Where-Object { $_ }) + ([pscustomobject][ordered]@{ applyTitle = $t.applyTitle; applyFirst = $t.applyFirst; checkTitle = $t.checkTitle; checkFirst = $t.checkFirst }))
        }
    }
    $members = @(); $known = @($P.texts | Where-Object { $_ }); if ($known.Count) { $members = @(& $script:GetProgramJobs $Jobs $known) }
    $last = $null; foreach ($m in $members) { if (-not $m.help) { $last = $m } }

    if (-not $last) {
        # No programme job yet: the first one is given by hand
        if ($read.ok) { if ($P.stop) { [void](& $script:ClearProgramStop $P) }; return }
        if (-not $P.stop) { & $script:StopProgram $Context $Name $P $null ([string]$read.code) $read }
        elseif (-not $P.stop.notified) { & $script:CompleteProgramStop $Context $Name $P $null }
        return
    }

    # 1. An open job of the programme: remember how the stage looked when its root was first seen, and wait
    $lastOpen = $JobListClosedStages -notcontains [string]$last.job.asama
    $lastLeft = $lastOpen -and (& $script:TestLeftToOwner $last.job)
    $openJobs = @($members | Where-Object { $JobListClosedStages -notcontains [string]$_.job.asama -and -not ($lastLeft -and $_.id -ceq $last.id) })
    if ($openJobs.Count) {
        if ($read.ok -and (-not $P.baseline -or [string]$P.baseline.root -cne $last.root)) {
            & $script:SetProgramBaseline $P $last.root $read (-not ($last.id -ceq $last.root -and [string]$last.job.asama -ceq 'yeni'))
        }
        if ($lastOpen -and -not $lastLeft) {
            # Resumed or new job: earlier answers and events do not describe its result
            $P.waive = $null
            if (([string]$P.handledKey).StartsWith("$($last.id)|", [StringComparison]::Ordinal)) { $P.handledKey = '' }
        }
        if ($P.stop -and (([string]$P.stop.job -cne $last.id) -or ($lastOpen -and -not $lastLeft))) { [void](& $script:ClearProgramStop $P) }
        return
    }

    # 2. Something waits (card, merge)
    if (& $script:TestProgramWaiting $members $last $lastLeft $read $Jobs) { return }

    # 3. An earlier stop: only the owner's answer, a merge by hand or a newer job ends it
    if ($P.stop) {
        $stop = $P.stop
        # Only the card of this very stop counts: an answer to an earlier one must not continue the programme
        $cardState = ''; if ([string]$last.job.programStop.key -ceq [string]$stop.time) { $cardState = [string]$last.job.programStop.state }
        if ([string]$stop.job -ceq '') {
            # The file was unreadable before any job was known. Readable now: the card goes to the last job, without a second message
            if (-not $read.ok) { if (-not $stop.notified) { & $script:CompleteProgramStop $Context $Name $P $null }; return }
            $stop.job = $last.id
            & $script:CompleteProgramStop $Context $Name $P $last
            return
        }
        if ([string]$stop.job -cne $last.id) { if (-not (& $script:ClearProgramStop $P)) { return } }
        elseif ([string]$stop.reason -ceq 'stuck' -or $lastLeft) {
            if ($lastLeft -and [string]$stop.reason -ceq 'stuck' -and [string]$stop.stuck -ceq [string]$last.job.takildi_zamani) {
                if (-not $stop.notified) { & $script:CompleteProgramStop $Context $Name $P $last }
                return
            }
            if (-not (& $script:ClearProgramStop $P)) { return }
        }
        elseif ($cardState -ceq 'closed') { return }
        elseif ([string]$stop.reason -ceq 'notMerged' -and (& $script:TestJobMerged $last.job)) { if (-not (& $script:ClearProgramStop $P)) { return } }
        elseif ($cardState -ceq 'answered') {
            # The answer covers the reason that was asked, for this job only. A missing merge or an invalid file is looked at again.
            $reasons = @(); if ($P.waive -and [string]$P.waive.job -ceq $last.id) { $reasons = @($P.waive.reasons | Where-Object { $_ }) }
            $P.waive = [pscustomobject][ordered]@{ job = $last.id; reasons = @($reasons + [string]$stop.reason) }
            $P.stop = $null; $P.openFailures = 0
            & $script:SaveProgramState $Context
        }
        else {
            if ($cardState -cne 'waiting' -or -not $stop.notified) { & $script:CompleteProgramStop $Context $Name $P $last }
            return
        }
    }

    # 4. Reasons to stop
    $waived = @(); if ($P.waive -and [string]$P.waive.job -ceq $last.id) { $waived = @($P.waive.reasons | Where-Object { $_ }) }
    $g = $last.job; $mergeState = ''
    if ($lastLeft) { & $script:StopProgram $Context $Name $P $last 'stuck' $read; return }
    $cancelled = [string]$g.asama -ne 'tamam' -or [bool]$g.kapatildi
    if ($cancelled -and $waived -cnotcontains 'cancelled') { & $script:StopProgram $Context $Name $P $last 'cancelled' $read; return }
    if (& $script:TestMergeNeeded $g) {
        if (-not (& $script:TestJobMerged $g)) {
            if (@('reddedildi', 'dal_yok') -contains [string](Birlestir-Alan (Birlestir-Alan $g 'birlestirme') 'durum')) { & $script:StopProgram $Context $Name $P $last 'notMerged' $read }
            return   # no merge result yet: wait without a message
        }
        $mergeState = 'merged'
    }
    if (-not $read.ok) { & $script:StopProgram $Context $Name $P $last ([string]$read.code) $read; return }

    # 5. Every stage is checked
    if (-not $read.current) {
        if ($P.finished) { return }
        $P.finished = $true
        & $script:SaveProgramState $Context
        Gunluk "Programme ${Name}: every stage is checked"
        Bekleyen-Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.programAdvance.finishedTitle' 'Program bitti: {PROGRAMME}' @{ PROGRAMME = $Name }) -Metin (& $script:OfficeTextOrLegacy 'notify.programAdvance.finishedBody' 'Bütün aşamalar kontrolden geçti. Yeni iş açılmaz; yapman gereken bir şey yok.') -Anahtar "program-$Name-finished-$(Simdi)"
        return
    }
    $P.finished = $false

    $step = 'apply'; if ($read.current.done -and -not $read.current.result) { $step = 'check' }
    # A cancelled job the owner has already answered for is not expected to have changed the file
    if (-not $cancelled -and $waived -cnotcontains 'unchanged' -and (& $script:TestStageUnchanged $P $read $last $step)) { & $script:StopProgram $Context $Name $P $last 'unchanged' $read; return }
    if ($read.current.failures -ge 3 -and $waived -cnotcontains 'failedThree') { & $script:StopProgram $Context $Name $P $last 'failedThree' $read; return }

    # 6. This event has already opened its job
    $key = '{0}|{1}|{2}|{3}' -f $last.id, $read.current.number, [string]$g.takildi_zamani, $mergeState
    if ([string]$P.handledKey -ceq $key) { return }

    # 7. Open the step
    $title = $read.texts.applyTitle; $body = $read.texts.applyBody
    if ($step -ceq 'check') { $title = $read.texts.checkTitle; $body = $read.texts.checkBody }
    $id = ''
    try { $id = [string](& $script:OpenProgramJob $Name $title $body) }
    catch {
        $P.openFailures = [int]$P.openFailures + 1
        Gunluk "Programme ${Name}: the next job could not be opened (attempt $($P.openFailures)): $($_.Exception.Message)" 'UYARI'
        if ([int]$P.openFailures -ge 3) { & $script:StopProgram $Context $Name $P $last 'openFailed' $read }
        return
    }
    $P.handledKey = $key; $P.openFailures = 0
    & $script:SetProgramBaseline $P $id $read $false
    & $script:SaveProgramState $Context
    Gunluk "Programme ${Name}: $step opened as $id ($($read.current.text))"
}
# Main loop entry. Off without the setting: returns before it reads a single job.
$script:InvokeProgramAdvance = {
    $names = @(& $script:GetEnabledPrograms)
    if (-not $names.Count -or (Test-Path -LiteralPath (Join-Path $Kok 'DURDUR'))) { return }
    $state = & $script:ReadProgramState
    if (-not $state) { & $script:WriteProgramLogOnce 'state' "Programme advance: durum\$($script:ProgramAdvanceStateFile) cannot be read; no step is opened until it is repaired or removed"; return }
    $script:ProgramAdvanceLogged.Remove('state')
    $context = @{ state = $state; saved = ($state | ConvertTo-Json -Depth 10) }
    $jobs = @(Gorevleri-Listele)
    foreach ($name in $names) {
        try {
            $p = $state.programmes.$name
            if (-not $p) { $p = [pscustomobject]@{}; Ayarla $state.programmes $name $p }
            foreach ($d in @(@('texts', @()), @('baseline', $null), @('handledKey', ''), @('stop', $null), @('waive', $null), @('finished', $false), @('openFailures', 0))) { if (-not $p.PSObject.Properties[$d[0]]) { Ayarla $p $d[0] $d[1] } }
            try { & $script:AdvanceProgram $context $name $p $jobs } finally { & $script:SaveProgramState $context }
        } catch { Gunluk "Programme ${name}: next step not checked: $($_.Exception.Message) @ line $($_.InvocationInfo.ScriptLineNumber)" 'UYARI' }
    }
}
