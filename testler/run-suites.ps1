<#
run-suites.ps1 - runs the office's own test suites side by side and writes ONE result table. It is the shared runner, not a suite.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\run-suites.ps1                    every suite
      -Set k2                       the K2 list (istemler\ofis-gelistirme.md)
      -Set check                    the four suites of the automatic check
      -Suites teslim,loop-speed     only these
      -Source <folder>              repository or work folder to test (default: the one this script is in)
      -Out <folder>                 logs and results (default: a new folder under %TEMP%)
      -Lanes 4                      suites at the same time
      -InPlace                      test the folder as it is, without a clone

What it does:
  * Tests a fresh clone of the candidate: the last commit of -Source plus its uncommitted and new files, core.autocrlf=false. model_routing
    is switched off in the clone's ayarlar.json, so a sandbox built from it cannot reach a real AI tool.
  * Starts every suite from cmd.exe as its own process, longest first. Suites that use the same port or lock never run together, the
    same suite never runs twice at the same time, and suites with their own time limits run alone at the end. host\tests runs as
    four pytest processes; the number of tests must be the same as one full collection.
  * A suite that fails beside others runs once more alone. That run counts (it is how suites always ran), and the table shows both.
  * A suite is red with a non-zero or missing exit code, a KALDI line, no checks, or when it runs into the time limit. Checks listed by
    name in testler\known-failures.ps1 are shown as known; a new failure, a vanished one or a suite that breaks off is red.
  * One run at a time in this Windows session: a second one waits for the first, with the files as they were when it was started. Start
    no other suite by hand meanwhile: two copies of the same suite disturb each other.
Output: a line per finished suite, <Out>\results.md, <Out>\results.json (with the tree id of the tested files) and at the very end
the line "RUN COMPLETE: GREEN" or "RUN COMPLETE: RED". Wait until the process has ended; without that line the run does not count.
Exit code 0 = everything green or known, 1 = red, 2 = the runner could not work or was stopped. After a green run the clone is removed.
#>
param([ValidateSet('all', 'k2', 'check')][string]$Set = 'all', [string[]]$Suites = @(), [string]$Source = '', [string]$Out = '',
    [ValidateRange(1, 12)][int]$Lanes = 4, [int]$TimeoutMin = 20, [switch]$InPlace, [switch]$NoLock)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$utf8 = New-Object Text.UTF8Encoding $false
$started = Get-Date
$say = { param([string]$Text) Write-Host ('[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss'), $Text) }
# git writes hints to stderr; with "Stop" that would end the script
$git = {
    param([string[]]$Arguments, [switch]$MayFail)
    $keep = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $text = (& git -c core.quotepath=off @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n"; $exit = $LASTEXITCODE } finally { $ErrorActionPreference = $keep }
    if ($exit -ne 0 -and -not $MayFail) { throw "git $($Arguments -join ' ') failed ($exit): $text" }
    return $text
}
# Expected seconds (only for the order) and what a suite must not share. Unknown suites: 30 s, nothing shared.
$seconds = @{ 'panel-performance' = 320; 'host:2' = 200; 'host:1' = 190; 'host:4' = 180; 'kendini-gelistirme' = 168; 'english-transition:E05b' = 125; 'host:3' = 120; 'english-transition:E03' = 80
    'otomatik-birlestir' = 78; 'iptal-yarisi' = 68; 'otomatik-birlestir-qa' = 66; 'english-transition:E05c' = 62; 'loop-speed' = 60; 'komut-paralel' = 50; 'birlestir' = 45; 'yardimlasma' = 38; 'kat-durdur' = 35; 'ofis-duman' = 30; 'planlama-katmani' = 26 }
$shared = @{ 'model-zinciri-api' = @('port 8796'); 'panel-performance' = @('port 8796'); 'bekleyenler' = @('port 8797', 'pending cards'); 'uzak-kat-kisiti' = @('port 8797')
    'bekleyenler-kenar' = @('port 8798', 'pending cards'); 'kat-durdur' = @('port 8798') }
$alone = @('panel-performance', 'iptal-yarisi', 'otomatik-birlestir-qa')
$hostParts = [ordered]@{ 'host:1' = '^test_a01_manifest'; 'host:2' = '^test_a05_'; 'host:3' = '^test_(a02_scene|a08_|a01_studio_qa|a03_)'; 'host:4' = '' }
# Suites of finished stages: they compare the files changed inside their own stage and are red on every later commit
$stageOnly = @('english-transition:E01a', 'english-transition:E01b', 'english-transition:E02b', 'english-transition:E02c', 'english-transition:E04b', 'english-transition:E04c')
$k2 = @('english-transition:E03', 'english-transition:E03b', 'english-transition:E04A', 'english-transition:E04d', 'english-transition:E05a', 'english-transition:E05b',
    'ofis-duman', 'katlar', 'planlama-katmani', 'gorunen-ad', 'protected-floor-routing')

$mutex = $null; $running = New-Object 'System.Collections.Generic.List[object]'; $exitCode = 2; $ended = $false
try {
    if (-not $Source) { $Source = Split-Path -Parent $PSScriptRoot }
    $Source = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\')
    if (-not $Out) { $Out = Join-Path $env:TEMP ('ai-ekip-suites-' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
    $Out = [IO.Path]::GetFullPath($Out).TrimEnd('\')
    if (($Out + '\').StartsWith($Source + '\', [StringComparison]::OrdinalIgnoreCase) -and -not $InPlace) {
        # results inside the work folder would become part of the candidate
        if ($Out.Length -eq $Source.Length -or (& $git @('-C', $Source, 'check-ignore', '-q', $Out) -MayFail) -or $LASTEXITCODE -ne 0) { throw "-Out must be outside the work folder or in an ignored folder: $Out" }
    }
    $logs = Join-Path $Out 'logs'; [void][IO.Directory]::CreateDirectory($logs)
    foreach ($f in @('results.md', 'results.json')) { if ([IO.File]::Exists((Join-Path $Out $f))) { [IO.File]::Delete((Join-Path $Out $f)) } }   # an old table must not pass for the new one
    foreach ($n in @(Get-ChildItem env: | Where-Object { $_.Name -match '^(CLAUDE|ANTHROPIC)' -or $_.Name -eq 'AIEKIP_KAT' } | ForEach-Object { $_.Name })) { Remove-Item -LiteralPath "env:$n" -ErrorAction SilentlyContinue }

    # ---------------------------------------------------------------- the candidate
    $head = ''; $tree = ''; $root = $Source
    if ($InPlace) { $head = & $git @('-C', $Source, 'rev-parse', 'HEAD') -MayFail }
    else {
        $root = Join-Path $Out 'repo'
        if (Test-Path -LiteralPath $root) { throw "the output folder is not empty: $Out" }
        $head = & $git @('-C', $Source, 'rev-parse', 'HEAD')
        [void](& $git @('clone', '-q', '--no-hardlinks', '--no-checkout', '-c', 'core.autocrlf=false', $Source, $root))
        [void](& $git @('-C', $root, 'checkout', '-q', '--detach', $head))
        $patch = Join-Path $Out 'uncommitted.patch'
        [void](& $git @('-C', $Source, '-c', 'diff.autoRefreshIndex=false', 'diff', 'HEAD', '--binary', '--no-color', '--no-ext-diff', "--output=$patch"))
        if ((New-Object IO.FileInfo $patch).Length -gt 0) { [void](& $git @('-C', $root, 'apply', '--whitespace=nowarn', $patch)) }
        foreach ($f in @((& $git @('-C', $Source, 'ls-files', '--others', '--exclude-standard')) -split "`n" | Where-Object { $_.Trim() })) {
            $to = Join-Path $root $f; [void][IO.Directory]::CreateDirectory((Split-Path -Parent $to)); Copy-Item -LiteralPath (Join-Path $Source $f) -Destination $to -Force
        }
        [void](& $git @('-C', $root, 'add', '-A')); $tree = & $git @('-C', $root, 'write-tree')
        # A fresh clone has no settings yet: create them from the templates, without a question
        if (-not [IO.File]::Exists((Join-Path $root 'ayarlar.json')) -and [IO.File]::Exists((Join-Path $root 'setup.ps1'))) {
            [void](& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $root 'setup.ps1') -TemplatesOnly)
        }
        $sf = Join-Path $root 'ayarlar.json'
        # The infrastructure roles rest until a machine is defined; the suites test them with a sample machine
        if ([IO.File]::Exists($sf)) { $st = [IO.File]::ReadAllText($sf); $sn = [regex]::Replace($st, '"makineler":\s*\[\s*\]', '"makineler": [ { "ad": "LAB-SRV", "ip": "192.0.2.10", "isletim": "test", "vmx": "", "yonetim": "", "aciklama": "sample" } ]'); if ($sn -cne $st) { [IO.File]::WriteAllText($sf, $sn, (New-Object Text.UTF8Encoding $false)) } }
        if ([IO.File]::Exists($sf)) {
            $bytes = [IO.File]::ReadAllBytes($sf); $text = [Text.Encoding]::UTF8.GetString($bytes); $new = [regex]::Replace($text, '"model_routing"(\s*:)', '"model_routing_off_in_tests"$1')
            if ($new -cne $text) {
                [IO.File]::WriteAllBytes($sf, [Text.Encoding]::UTF8.GetBytes($new))
                [void](& $git @('-C', $root, 'update-index', '--assume-unchanged', 'ayarlar.json'))   # suites that list the changed files must not see this
            }
        }
    }

    # ---------------------------------------------------------------- one run at a time
    $waited = 0
    if (-not $NoLock) {
        $mutex = New-Object Threading.Mutex($false, 'Local\AIEkipSuiteRun')
        $got = $false; $w = [Diagnostics.Stopwatch]::StartNew(); $told = $false
        while (-not $got) {
            try { $got = $mutex.WaitOne(5000) } catch [Threading.AbandonedMutexException] { $got = $true }
            if (-not $got -and -not $told) { & $say 'another suite run is active on this computer; waiting for it'; $told = $true }
            if (-not $got -and $w.Elapsed.TotalMinutes -gt 90) { $mutex.Dispose(); $mutex = $null; throw 'another suite run did not end within 90 minutes' }
        }
        $waited = [int]$w.Elapsed.TotalSeconds
    }

    $testDir = Join-Path $root 'testler'; $hostDir = Join-Path $root 'host\tests'

    # ---------------------------------------------------------------- what to run
    $wanted = New-Object 'System.Collections.Generic.List[string]'; $left = ''
    $etFile = Join-Path $testDir 'english-transition.test.ps1'
    $etSuites = @(); if ([IO.File]::Exists($etFile)) { $etSuites = @([regex]::Matches((([IO.File]::ReadAllLines($etFile) | Select-Object -First 60) -join "`n"), '-Suite\s+(E\d\d[A-Za-z]?)\b') | ForEach-Object { 'english-transition:' + $_.Groups[1].Value } | Where-Object { $stageOnly -cnotcontains $_ } | Select-Object -Unique) }
    $given = @($Suites | ForEach-Object { ([string]$_) -split ',' } | ForEach-Object { $_.Trim() -replace '\.test\.ps1$', '' } | Where-Object { $_ })
    if ($given.Count) { $wanted.AddRange([string[]]$given) }
    elseif ($Set -eq 'k2') { $wanted.AddRange([string[]]$k2); foreach ($x in $etSuites) { if (-not $wanted.Contains($x)) { $wanted.Add($x) } } }
    elseif ($Set -eq 'check') { $wanted.AddRange([string[]]@('ofis-duman', 'katlar', 'planlama-katmani', 'yardimlasma')) }
    else {
        foreach ($f in (Get-ChildItem -LiteralPath $testDir -Filter '*.test.ps1' -File | Sort-Object Name)) { $n = $f.Name -replace '\.test\.ps1$', ''; if ($n -ne 'english-transition') { $wanted.Add($n) } }
        if ($etSuites.Count) { foreach ($x in @($k2 | Where-Object { $_ -like 'english-transition:*' }) + $etSuites) { if (-not $wanted.Contains($x)) { $wanted.Add($x) } } }
        if ([IO.Directory]::Exists($hostDir)) { $wanted.Add('host') }
        if ($etSuites.Count) { $left = "not run (they belong to finished stages): $((@($stageOnly) | ForEach-Object { $_ -replace '^english-transition:', '' }) -join ', ')" }
    }
    $deeper = @(Get-ChildItem -LiteralPath $testDir -Filter '*.test.ps1' -File -Recurse | Where-Object { $_.DirectoryName.TrimEnd('\') -ne $testDir.TrimEnd('\') })
    if ($deeper.Count) { throw "suites must lie directly in testler: $(($deeper | ForEach-Object { $_.Name }) -join ', ')" }
    $jobs = New-Object 'System.Collections.Generic.List[object]'; $collected = -1
    $taken = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($w in @($wanted | Where-Object { $taken.Add($_) })) {
        if ($w -eq 'host') {
            $files = @(Get-ChildItem -LiteralPath $hostDir -Filter 'test_*.py' -File | ForEach-Object { $_.Name })
            $keep = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            Push-Location -LiteralPath $root
            try { $c = (& python -m pytest --collect-only -q -p no:cacheprovider host/tests 2>&1 | ForEach-Object { "$_" }) -join "`n" } finally { Pop-Location; $ErrorActionPreference = $keep }
            $m = [regex]::Match($c, '(\d+) tests? collected'); if (-not $m.Success) { throw 'host\tests could not be collected: ' + $c.Substring([Math]::Max(0, $c.Length - 400)) }
            $collected = [int]$m.Groups[1].Value
            $open = New-Object 'System.Collections.Generic.List[string]' (, [string[]]$files)
            foreach ($p in $hostParts.Keys) {
                $rx = $hostParts[$p]; $mine = @($open | Where-Object { -not $rx -or $_ -match $rx })
                foreach ($x in $mine) { [void]$open.Remove($x) }
                if ($mine.Count) { $jobs.Add([pscustomobject]@{ name = $p; command = 'python -m pytest ' + (($mine | ForEach-Object { 'host/tests/' + $_ }) -join ' ') + ' -q -p no:cacheprovider -rfE --basetemp "' + (Join-Path $Out ('t' + $p.Substring(5))) + '"' }) }
            }
            continue
        }
        $parts = $w -split ':', 2; $file = "testler\$($parts[0]).test.ps1"
        if ($parts[0] -notmatch '^[A-Za-z0-9._-]+$' -or ($parts.Count -gt 1 -and $parts[1] -notmatch '^[A-Za-z0-9]+$') -or -not [IO.File]::Exists((Join-Path $root $file))) { throw "unknown suite: $w" }
        $jobs.Add([pscustomobject]@{ name = $w; command = "powershell -NoProfile -ExecutionPolicy Bypass -File $file" + $(if ($parts.Count -gt 1) { " -Suite $($parts[1])" }) })
    }
    foreach ($j in $jobs) {
        $s = 30; if ($seconds.ContainsKey($j.name)) { $s = $seconds[$j.name] }
        $h = @(); if ($shared.ContainsKey($j.name)) { $h = @($shared[$j.name]) }
        $j | Add-Member -NotePropertyMembers @{ expected = $s; shares = $h; runs = @() }
    }
    $known = @{}; $kf = Join-Path $testDir 'known-failures.ps1'
    if ([IO.File]::Exists($kf)) { $known = & $kf }
    & $say ('{0} suites, {1} at a time; commit {2}, tree {3}; output {4}' -f $jobs.Count, $Lanes, $head.Substring(0, [Math]::Min(8, $head.Length)), $tree.Substring(0, [Math]::Min(8, $tree.Length)), $Out)

    # ---------------------------------------------------------------- start, end, judge
    $start = {
        param($Job)
        $no = $Job.runs.Count + 1; $base = ($Job.name -replace '[^A-Za-z0-9._-]', '-') + $(if ($no -gt 1) { "-run$no" })
        $log = Join-Path $logs "$base.log"; $cmd = Join-Path $logs "$base.cmd"
        [IO.File]::WriteAllText($cmd, "@echo off`r`nchcp 65001 >nul`r`ncd /d `"$root`"`r`n$($Job.command) > `"$log`" 2>&1`r`nexit /b %errorlevel%`r`n", $utf8)
        $i = New-Object Diagnostics.ProcessStartInfo (Join-Path $env:SystemRoot 'System32\cmd.exe'), "/d /c `"$cmd`""
        $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.WorkingDirectory = $root
        $p = [Diagnostics.Process]::Start($i)
        return [pscustomobject]@{ job = $Job; process = $p; log = $log; clock = [Diagnostics.Stopwatch]::StartNew(); start = (Get-Date); beside = 0 }
    }
    $judge = {
        param($R, [bool]$TimedOut)
        $sec = [Math]::Round($R.clock.Elapsed.TotalSeconds, 1); $exit = $null; if (-not $TimedOut) { $exit = $R.process.ExitCode }
        # a process the suite left behind can still hold the log open
        $text = ''; if ([IO.File]::Exists($R.log)) { $fs = New-Object IO.FileStream($R.log, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)); try { $text = (New-Object IO.StreamReader($fs, $utf8, $true)).ReadToEnd() } finally { $fs.Dispose() } }
        $passed = 0; $total = 0; $failed = @(); $finished = $false
        if ($R.job.name -like 'host:*') {
            $line = [regex]::Match($text, '(?m)^=*\s*((?:\d+ [a-z]+(?:, )?)+) in [\d.]+s'); $sum = $line.Groups[1].Value
            foreach ($m in [regex]::Matches($sum, '(\d+) ([a-z]+)')) { $n = [int]$m.Groups[1].Value; if (@('warning', 'warnings') -contains $m.Groups[2].Value) { continue }; $total += $n; if (@('passed', 'skipped', 'xfailed') -contains $m.Groups[2].Value) { $passed += $n } }
            $failed = @([regex]::Matches($text, '(?m)^(?:FAILED|ERROR) (\S+)') | ForEach-Object { $_.Groups[1].Value })
        } else {
            $m = @([regex]::Matches($text, '(?m)^\s*(?:Sonu\S+|Result)\s*:?\s*(\d+)/(\d+)|^\s*(\d+)/(\d+) passed'))
            if ($m.Count) { $finished = $true; $g = $m[$m.Count - 1].Groups; if ($g[1].Success) { $passed = [int]$g[1].Value; $total = [int]$g[2].Value } else { $passed = [int]$g[3].Value; $total = [int]$g[4].Value } }
            else { $ok = [regex]::Matches($text, '(?m)^\s*\[?GE\u00C7T\u0130').Count; $bad = [regex]::Matches($text, '(?m)^\s*\[KALDI\]').Count; $passed = $ok; $total = $ok + $bad }
            $failed = @([regex]::Matches($text, '(?m)^\s*\[KALDI\]\s*(.+?)\s*$') | ForEach-Object { $_.Groups[1].Value })
        }
        $state = 'green'; $why = ''
        if ($TimedOut) { $state = 'red'; $why = "stopped after $TimeoutMin min" }
        elseif ($total -eq 0) { $state = 'red'; $why = 'no checks' }
        elseif ($exit -ne 0 -or $failed.Count -or $passed -ne $total) {
            $state = 'red'; $why = "exit $exit, $($total - $passed) failed"
            if ($known.ContainsKey($R.job.name)) {
                $now = @($failed | Select-Object -Unique); $list = $known[$R.job.name]
                $extra = @($now | Where-Object { $list -cnotcontains $_ }); $gone = @($list | Where-Object { $now -cnotcontains $_ })
                if (-not $extra.Count -and -not $gone.Count -and $finished -and ($total - $passed) -eq $failed.Count) { $state = 'known'; $why = "$($now.Count) known failures" }
                else { $why += "; new: $($extra.Count), no longer failing: $($gone.Count) (testler\known-failures.ps1)" }
            }
        }
        elseif ($known.ContainsKey($R.job.name)) { $state = 'red'; $why = 'all checks pass now: remove this suite from testler\known-failures.ps1' }
        $run = [pscustomobject][ordered]@{ state = $state; why = $why; exit = $exit; passed = $passed; total = $total; seconds = $sec; beside = $R.beside; start = $R.start.ToString('HH:mm:ss'); failed = $failed; log = $R.log }
        $R.job.runs = @($R.job.runs) + $run
        & $say ('{0,-6} {1,-28} {2,5}/{3,-5} {4,6:n0} s  {5}' -f $state, $R.job.name, $passed, $total, $sec, $why)
        return $run
    }
    $finish = {
        foreach ($r in $running.ToArray()) {
            $late = $r.clock.Elapsed.TotalMinutes -ge $TimeoutMin
            if (-not $r.process.HasExited -and -not $late) { continue }
            if (-not $r.process.HasExited) { & $say "$($r.job.name) ran into the time limit; its processes are stopped"; $keep = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $r.process.Id 2>&1 | Out-Null } catch {} finally { $ErrorActionPreference = $keep }; [void]$r.process.WaitForExit(15000); [void](& $judge $r $true) }
            else { $r.process.WaitForExit(); [void](& $judge $r $false) }
            $r.process.Dispose(); [void]$running.Remove($r)
        }
    }
    $solo = { param($Job) $running.Add((& $start $Job)); while ($running.Count) { Start-Sleep -Milliseconds 250; & $finish } }

    $queue = New-Object 'System.Collections.Generic.List[object]'
    foreach ($j in @($jobs | Where-Object { $Lanes -eq 1 -or $alone -notcontains $_.name } | Sort-Object @{ e = 'expected'; Descending = $true }, name)) { $queue.Add($j) }
    while ($queue.Count -or $running.Count) {
        & $finish
        while ($running.Count -lt $Lanes -and $queue.Count) {
            $busy = @($running | ForEach-Object { $_.job.shares })
            $next = $queue | Where-Object { $x = $_; -not @($x.shares | Where-Object { $busy -contains $_ }).Count } | Select-Object -First 1
            if (-not $next) { break }
            [void]$queue.Remove($next); $r = & $start $next; $running.Add($r)
            foreach ($o in $running) { $o.beside = [Math]::Max($o.beside, $running.Count - 1) }
        }
        Start-Sleep -Milliseconds 250
    }
    if ($Lanes -gt 1) { foreach ($j in @($jobs | Where-Object { $alone -contains $_.name })) { & $solo $j } }
    $again = @($jobs | Where-Object { $_.runs[-1].state -eq 'red' -and $_.runs[-1].beside -gt 0 })
    if ($again.Count) { & $say "$($again.Count) red suite(s) run once more alone"; foreach ($j in $again) { & $solo $j } }

    # ---------------------------------------------------------------- the table
    $red = @($jobs | Where-Object { $_.runs[-1].state -eq 'red' }); $unstable = @($jobs | Where-Object { $_.runs.Count -gt 1 -and $_.runs[-1].state -ne 'red' })
    $hostRun = 0; foreach ($j in @($jobs | Where-Object { $_.name -like 'host:*' })) { $hostRun += $j.runs[-1].total }
    $hostNote = ''; if ($collected -ge 0 -and $hostRun -ne $collected) { $hostNote = "host\tests: $collected tests exist, $hostRun ran" }
    $min = [Math]::Round(((Get-Date) - $started).TotalMinutes, 1)
    $serial = [Math]::Round((($jobs | ForEach-Object { $_.runs } | ForEach-Object { $_.seconds } | Measure-Object -Sum).Sum) / 60, 1)
    $sum = '{0} suites: {1} green, {2} known, {3} red, {4} green only when run alone; {5} min (one after another: {6} min)' -f $jobs.Count, @($jobs | Where-Object { $_.runs[-1].state -eq 'green' }).Count, @($jobs | Where-Object { $_.runs[-1].state -eq 'known' }).Count, $red.Count, $unstable.Count, $min, $serial
    $md = New-Object Text.StringBuilder
    [void]$md.AppendLine("# Suite run $($started.ToString('yyyy-MM-dd HH:mm'))"); [void]$md.AppendLine('')
    [void]$md.AppendLine("- Result: **$(if ($red.Count -or $hostNote) { 'RED' } else { 'GREEN' })** - $sum")
    [void]$md.AppendLine("- Tested: ``$Source``, commit ``$head``, tree of the tested files ``$tree``$(if ($InPlace) { ' (in place, no clone)' })")
    [void]$md.AppendLine("- Suites at the same time: $Lanes$(if ($waited -gt 5) { "; waited $waited s for another run" })"); if ($hostNote) { [void]$md.AppendLine("- **$hostNote**") }; if ($left) { [void]$md.AppendLine("- $left") }
    [void]$md.AppendLine(''); [void]$md.AppendLine('| Suite | Result | Checks | Exit | Seconds | Started | Note |'); [void]$md.AppendLine('|---|---|---|---|---|---|---|')
    foreach ($j in ($jobs | Sort-Object @{ e = { @('red', 'known', 'green').IndexOf([string]$_.runs[-1].state) } }, name)) {
        for ($i = 0; $i -lt $j.runs.Count; $i++) { $r = $j.runs[$i]; [void]$md.AppendLine("| $($j.name)$(if ($j.runs.Count -gt 1) { $(if ($i) { ' (alone)' } else { ' (beside others)' }) }) | $($r.state) | $($r.passed)/$($r.total) | $($r.exit) | $($r.seconds) | $($r.start) | $($r.why) |") }
    }
    foreach ($j in @($red) + @($unstable)) { [void]$md.AppendLine(''); [void]$md.AppendLine("## $($j.name)"); foreach ($r in $j.runs) { [void]$md.AppendLine("- $($r.state): $($r.why) - ``$($r.log)``"); foreach ($f in @($r.failed | Select-Object -First 15)) { [void]$md.AppendLine("  - $(([string]$f).Substring(0, [Math]::Min(300, ([string]$f).Length)))") } } }
    [IO.File]::WriteAllText((Join-Path $Out 'results.md'), $md.ToString(), $utf8)
    $exitCode = 0; if ($red.Count -or $hostNote) { $exitCode = 1 }
    $res = [ordered]@{ started = $started.ToString('o'); ended = (Get-Date).ToString('o'); minutes = $min; exit = $exitCode; source = $Source; commit = $head; tree = $tree; lanes = $Lanes; waitedSeconds = $waited; hostCollected = $collected; hostRun = $hostRun
        suites = @($jobs | ForEach-Object { [ordered]@{ name = $_.name; state = $_.runs[-1].state; runs = @($_.runs) } }) }
    [IO.File]::WriteAllText((Join-Path $Out 'results.json'), ($res | ConvertTo-Json -Depth 8), $utf8)
    if ($hostNote) { & $say $hostNote }; if ($left) { & $say $left }
    # 12: the clone and the pytest folders are large; keep them only when something has to be looked at
    if (-not $exitCode -and -not $InPlace) { foreach ($d in @('repo', 't1', 't2', 't3', 't4')) { $x = Join-Path $Out $d; if ([IO.Directory]::Exists($x)) { Remove-Item -LiteralPath $x -Recurse -Force -ErrorAction SilentlyContinue } } }
    & $say $sum
    Write-Host "RUN COMPLETE: $(if ($exitCode) { 'RED' } else { 'GREEN' }) - $(Join-Path $Out 'results.md')"
    $ended = $true
} catch {
    Write-Host "RUN COMPLETE: the runner failed - $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"; $exitCode = 2; $ended = $true
} finally {
    foreach ($r in $running.ToArray()) { if (-not $r.process.HasExited) { $ErrorActionPreference = 'Continue'; try { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $r.process.Id 2>&1 | Out-Null } catch {} } }
    if ($mutex) { try { $mutex.ReleaseMutex() } catch {}; $mutex.Dispose() }
    if (-not $ended) { [Environment]::Exit(2) }   # Ctrl+C runs only this block; powershell would report 0
}
exit $exitCode
