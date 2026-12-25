<#
setup.test.ps1 - Tests setup.ps1 and the settings templates. Offline: no AI tool, no scheduled task, no shortcut, nothing outside a
temporary folder.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\setup.test.ps1 [-Kaynak <folder>] [-Koru]
#>
param([string]$Kaynak = (Split-Path -Parent $PSScriptRoot), [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$script:Toplam = 0; $script:Kalan = 0; $code = 1
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $script:Toplam++
    if ($Ok) { Write-Host "  [GEÇTİ] $Name" } else { $script:Kalan++; Write-Host "  [KALDI] $Name $(if ($Detail) { "($Detail)" })" }
}
$box = Join-Path ([IO.Path]::GetTempPath()) ('ai office setup ' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'; $u8 = New-Object Text.UTF8Encoding $false
$floors = @('data-analytics', 'innovation-lab')
$copy = {
    param([string]$To)
    [void][IO.Directory]::CreateDirectory($To)
    foreach ($d in @('templates', 'lang', 'istemler', 'ofis', 'programlar')) { Copy-Item -LiteralPath (Join-Path $Kaynak $d) -Destination $To -Recurse }
    foreach ($f in $floors) { [void][IO.Directory]::CreateDirectory((Join-Path $To "katlar\$f")); Copy-Item -LiteralPath (Join-Path $Kaynak "katlar\$f\istemler") -Destination (Join-Path $To "katlar\$f") -Recurse }
    Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $To; Copy-Item -LiteralPath (Join-Path $Kaynak 'katlar.json') -Destination $To
    # The two scripts that touch Windows itself are replaced: the test only sees that they are called
    foreach ($x in @('kur.ps1', 'ofis\kisayol-olustur.ps1')) { [IO.File]::WriteAllText((Join-Path $To $x), "[IO.File]::AppendAllText('$(Join-Path $To 'called.txt')', '$x;')", (New-Object Text.UTF8Encoding $true)) }
}
$json = { param([string]$P) [IO.File]::ReadAllText($P, $u8) | ConvertFrom-Json }
# Runs the wizard in its own process with prepared answers; every question takes the next one
$wizard = {
    param([string]$Dir, [string[]]$Answers)
    [IO.File]::WriteAllLines((Join-Path $Dir 'answers.txt'), $Answers, $u8)
    $t = ". '$(Join-Path $Dir 'setup.ps1')'`r`n`$script:Answers = New-Object Collections.Queue (, [IO.File]::ReadAllLines('$(Join-Path $Dir 'answers.txt')'))`r`n" +
        "function Read-Host([string]`$Prompt) { Write-Output-Line `$Prompt; if (-not `$script:Answers.Count) { throw `"no answer left for: `$Prompt`" }; `$x = `$script:Answers.Dequeue(); if (`$x -eq '.') { return '' }; return `$x }`r`n" +
        "function Write-Output-Line([string]`$s) { [Console]::WriteLine('? ' + `$s) }`r`nStart-Setup`r`n[Console]::WriteLine('answers left: ' + `$script:Answers.Count)"
    [IO.File]::WriteAllText((Join-Path $Dir 'run-wizard.ps1'), $t, (New-Object Text.UTF8Encoding $true))
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { return ((& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Dir 'run-wizard.ps1') 2>&1 | ForEach-Object { "$_" }) -join "`n") } finally { $ErrorActionPreference = $old }
}
$used = { param($Settings, $Staff) $l = @(); foreach ($p in $Settings.roller.PSObject.Properties) { $l += @($p.Value) }; foreach ($m in $Staff.uyeler) { if ($m.PSObject.Properties['araclar']) { $l += @($m.araclar) } }; return @($l | Where-Object { $_ }) }

try {
    Write-Host 'A: templates'
    $s = & $json (Join-Path $Kaynak 'templates\ayarlar.json'); $k = & $json (Join-Path $Kaynak 'templates\kadro.json')
    Check 'neutral: no path, topic, machine or project' (-not $s.claude.exe -and -not $s.bildirim.telefon.ntfy_konu -and @($s.altyapi.makineler | Where-Object { $_ }).Count -eq 0 -and @((& $json (Join-Path $Kaynak 'templates\projeler.json')).projeler | Where-Object { $_ }).Count -eq 0)
    foreach ($f in @('') + $floors) {
        $base = $(if ($f) { "templates\katlar\$f" } else { 'templates' }); $home0 = $(if ($f) { Join-Path $Kaynak "katlar\$f" } else { $Kaynak })
        $s = & $json (Join-Path $Kaynak "$base\ayarlar.json"); $k = & $json (Join-Path $Kaynak "$base\kadro.json"); $keys = @($k.uyeler | ForEach-Object { [string]$_.anahtar })
        $bad = @($s.roller.PSObject.Properties | Where-Object { $keys -notcontains $_.Name } | ForEach-Object { $_.Name })
        Check "$(if ($f) { $f } else { 'main floor' }): every role has an employee, keys are unique" ($bad.Count -eq 0 -and @($keys | Select-Object -Unique).Count -eq $keys.Count) ($bad -join ',')
        $none = @($k.uyeler | Where-Object { -not $s.roller.PSObject.Properties[[string]$_.anahtar] -and -not @($_.araclar | Where-Object { $_ }).Count } | ForEach-Object { $_.anahtar })
        Check "$(if ($f) { $f } else { 'main floor' }): every employee has a model chain" ($none.Count -eq 0) ($none -join ',')
        $lost = @($k.uyeler | Where-Object { $_.istem -and -not (Test-Path -LiteralPath (Join-Path $home0 $_.istem)) -and -not (Test-Path -LiteralPath (Join-Path $Kaynak $_.istem)) } | ForEach-Object { $_.istem })
        Check "$(if ($f) { $f } else { 'main floor' }): every prompt file exists" ($lost.Count -eq 0) ($lost -join ',')
    }

    Write-Host 'B: -TemplatesOnly'
    $a = Join-Path $box 'templates only'; & $copy $a
    $o1 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $a 'setup.ps1') -TemplatesOnly) -join ''
    [IO.File]::WriteAllText((Join-Path $a 'projeler.json'), '{ "projeler": [ { "ad": "mine" } ] }', $u8)
    $o2 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $a 'setup.ps1') -TemplatesOnly) -join ''
    Check 'creates ten files, then none, and overwrites nothing' ($o1 -match ': 10$' -and $o2 -match ': 0$' -and [IO.File]::ReadAllText((Join-Path $a 'projeler.json')).Contains('mine')) "$o1 | $o2"

    Write-Host 'C: wizard, one tool'
    $b = Join-Path $box 'one tool'; & $copy $b; $tool = Join-Path $b 'claude.exe'; [IO.File]::WriteAllBytes($tool, [byte[]](1))
    # language, tools, path, models, consultant, this computer, servers, desktop, phone, hours, project, shortcut, autostart ('.' accepts the value in brackets)
    $o = & $wizard $b @('en', 'claude', $tool, 'opus,sonnet', '.', '.', '.', 'n', '.', '.', '.', 'n', 'n')
    Check 'finishes and uses every prepared answer' ($o -match 'answers left: 0' -and $o -match 'Your settings are saved') ($o.Substring([Math]::Max(0, $o.Length - 400)))
    $s = & $json (Join-Path $b 'ayarlar.json'); $k = & $json (Join-Path $b 'kadro.json')
    Check 'path, language and notifications as answered' ($s.claude.exe -ceq $tool -and $s.language -ceq 'en' -and -not $s.bildirim.masaustu -and -not $s.bildirim.telefon.ntfy_konu)
    Check 'nothing powerful without a yes: consultant, infrastructure roles, own code, automatic merge, hiring with full rights' (-not $s.danisman.etkin -and @($s.altyapi.makineler | Where-Object { $_ }).Count -eq 0 -and -not $s.kendini_gelistirme.etkin -and -not $s.birlestir.otomatik -and -not $s.ik.tam_yetki_verebilir)
    $u = @(& $used $s $k); $bad = @($u | Where-Object { $_.arac -ne 'claude' -or @('opus', 'sonnet') -notcontains $_.model })
    Check 'every chain uses only the chosen tool, with two models' ($u.Count -ge 40 -and $bad.Count -eq 0 -and @($s.roller.PSObject.Properties | Where-Object { @($_.Value).Count -ne 2 }).Count -eq 0) "$($bad.Count) of $($u.Count)"
    $fine = $true; foreach ($f in $floors) { $fs = & $json (Join-Path $b "katlar\$f\ayarlar.json"); $fk = & $json (Join-Path $b "katlar\$f\kadro.json"); if (@(& $used $fs $fk | Where-Object { $_.arac -ne 'claude' }).Count -or -not (Test-Path -LiteralPath (Join-Path $b "katlar\$f\DURDUR"))) { $fine = $false } }
    Check 'floors use the same tool and start closed' $fine
    Check 'no shortcut and no automatic start without a yes' (-not (Test-Path -LiteralPath (Join-Path $b 'called.txt')))
    $o = & $wizard $b @('.')
    Check 'existing settings stay unless the user says yes' ($o -match 'Nothing was changed' -and (& $json (Join-Path $b 'ayarlar.json')).claude.exe -ceq $tool)

    Write-Host 'D: wizard, three tools, server, phone, project'
    $c = Join-Path $box 'three tools'; & $copy $c; $exe = @{}
    foreach ($t in @('claude', 'codex', 'gemini')) { $exe[$t] = Join-Path $c "$t.exe"; [IO.File]::WriteAllBytes($exe[$t], [byte[]](1)) }
    $repo = Join-Path $box 'sample project'; [void][IO.Directory]::CreateDirectory($repo); & git.exe -C $repo init -q; & git.exe -C $repo symbolic-ref HEAD refs/heads/master
    $o = & $wizard $c @('tr', 'claude,codex,gemini', $exe.claude, '.', $exe.codex, '.', $exe.gemini, '.', 'y', 'codex', 'y', 'y', '-', 'LAB-SRV', '192.0.2.10', '.', '-', 'test server', 'n', 'y', 'y', 'my-random-topic-1', '22:00-06:00', 'y', $repo, '.', 'npm test', 'y', 'y')
    Check 'finishes and uses every prepared answer' ($o -match 'answers left: 0' -and $o -match 'Your settings are saved') ($o.Substring([Math]::Max(0, $o.Length - 400)))
    $s = & $json (Join-Path $c 'ayarlar.json'); $k = & $json (Join-Path $c 'kadro.json'); $u = @(& $used $s $k)
    Check 'all three tools are in every chain' (@($s.roller.PSObject.Properties | Where-Object { @(@($_.Value) | ForEach-Object { $_.arac } | Select-Object -Unique).Count -ne 3 }).Count -eq 0)
    Check 'the consultant starts with the chosen tool' (@($s.roller.danisman)[0].arac -ceq 'codex')
    Check 'server, phone topic, hours, language' (@($s.altyapi.makineler | ForEach-Object { $_.ad }) -join ',' -ceq 'HOST,LAB-SRV' -and $s.bildirim.telefon.ntfy_konu -ceq 'my-random-topic-1' -and $s.dongu.calisma_saatleri -ceq '22:00-06:00' -and $s.language -ceq 'tr')
    $pr = (& $json (Join-Path $c 'projeler.json')).projeler[0]; Check 'the project has its branch and its test command' ($pr.temel_dal -ceq 'master' -and @($pr.dogrulama) -join '' -ceq 'npm test') "$($pr.temel_dal) $($pr.dogrulama)"
    Check 'the project is registered once' (@((& $json (Join-Path $c 'projeler.json')).projeler).Count -eq 1 -and (& $json (Join-Path $c 'projeler.json')).projeler[0].klasor -ieq $repo)
    Check 'shortcut and automatic start are called after a yes' ((Get-Content -LiteralPath (Join-Path $c 'called.txt') -Raw) -match 'kisayol' -and (Get-Content -LiteralPath (Join-Path $c 'called.txt') -Raw) -match 'kur\.ps1')

    Write-Host 'E: the engine starts with these settings'
    foreach ($f in @('') + $floors) {
        $t = "`$env:AIEKIP_KAT = '$f'; . '$(Join-Path $c 'ortak.ps1')'; . '$(Join-Path $c 'rapor.ps1')'; . '$(Join-Path $c 'ekip.ps1')'; Ayarlari-Yukle; Kadro-Rolleri-Yukle; 'loaded ' + @(`$Ayar.roller.PSObject.Properties).Count + ' ' + `$Ayar.dongu.adim_arasi_sn"
        [IO.File]::WriteAllText((Join-Path $c 'load.ps1'), $t, (New-Object Text.UTF8Encoding $true))
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { $r = (& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $c 'load.ps1') 2>&1 | ForEach-Object { "$_" }) -join ' ' } finally { $ErrorActionPreference = $old }
        Check "$(if ($f) { $f } else { 'main floor' }) loads, floors inherit the main settings" ($r -match 'loaded \d\d? 2$') $r
    }
    # The rights in kadro.json and the list of machines are a ceiling for every call; the exe is one byte, so no tool can start
    $t = "`$env:AIEKIP_KAT = ''; . '$(Join-Path $b 'ortak.ps1')'; . '$(Join-Path $b 'rapor.ps1')'; . '$(Join-Path $b 'ekip.ps1')'; Ayarlari-Yukle; Kadro-Rolleri-Yukle; `$w = '$b'; " +
        "`$x = Ajan-Cagir -Rol 'sistem' -Istem 'x' -Klasor `$w -KayitKlasoru (Join-Path `$w 'r1') -Etiket 'uygulama' -TamYetki; 'A ' + `$x.hata; " +
        "`$x = Ajan-Cagir -Rol 'denetci' -Istem 'x' -Klasor `$w -KayitKlasoru (Join-Path `$w 'r2') -Etiket 'denetim' -Yazabilir; 'B ' + `$x.hata; " +
        "`$x = Ajan-Cagir -Rol 'frontend' -Istem 'x' -Klasor `$w -KayitKlasoru (Join-Path `$w 'r3') -Etiket 'uygulama' -TamYetki; 'C ' + `$x.hata"
    [IO.File]::WriteAllText((Join-Path $b 'rights.ps1'), $t, (New-Object Text.UTF8Encoding $true))
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { $r = (& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $b 'rights.ps1') 2>&1 | ForEach-Object { "$_" }) -join ' ' } finally { $ErrorActionPreference = $old }
    Check 'no machine: infrastructure roles are off; read stays read, write stays write' ($r -match 'A sistem is switched off' -and $r -match "B denetci may not change files" -and $r -match "C frontend may not run commands") $r
    Remove-Item -LiteralPath (Join-Path $a 'ayarlar.json')
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { $r = (& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $a 'durum.ps1') 2>&1 | ForEach-Object { "$_" }) -join ' ' } finally { $ErrorActionPreference = $old }
    Check 'without settings the office says what to do' ($r -match 'Run \.\\setup\.ps1 first') ($r.Substring(0, [Math]::Min(200, $r.Length)))
    $code = 0
} catch {
    Write-Host "  [KALDI] $($_.Exception.Message) @ line $($_.InvocationInfo.ScriptLineNumber)"; $script:Kalan++; $script:Toplam++
} finally {
    if (-not $Koru) { Remove-Item -LiteralPath $box -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "kept: $box" }
}
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0) { $code = 1 }
exit $code
