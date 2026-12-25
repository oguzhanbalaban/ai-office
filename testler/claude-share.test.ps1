<#
claude-share.test.ps1 - Tests claude-share.ps1: the real percentages of the Claude account decide, 30 % stay for the owner.
Offline: a sandbox under %TEMP%, no AI tool, no notification.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\claude-share.test.ps1 [-Kaynak <folder>] [-Koru]
#>
param([string]$Kaynak = (Split-Path -Parent $PSScriptRoot), [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$script:Toplam = 0; $script:Kalan = 0; $code = 1; $u8 = New-Object Text.UTF8Encoding $false
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $script:Toplam++; if ($Ok) { Write-Host "  [GEÇTİ] $Name" } else { $script:Kalan++; Write-Host "  [KALDI] $Name $(if ($Detail) { "($Detail)" })" }
}
$kum = Join-Path ([IO.Path]::GetTempPath()) ('claude-share-' + [guid]::NewGuid().ToString('N').Substring(0, 10))
$katEnv = $env:AIEKIP_KAT; $env:AIEKIP_KAT = ''
try {
    foreach ($d in @('', 'gorevler', 'durum', 'gunluk', 'raporlar', 'calisma', 'ofis', 'programlar\ingilizce-gecis\plan')) { [void][IO.Directory]::CreateDirectory((Join-Path $kum $d)) }
    Get-ChildItem -LiteralPath $Kaynak -Filter '*.ps1' -File | Copy-Item -Destination $kum
    foreach ($d in @('istemler', 'lang')) { Copy-Item -LiteralPath (Join-Path $Kaynak $d) -Destination $kum -Recurse }
    Copy-Item -LiteralPath (Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk.json') -Destination (Join-Path $kum 'programlar\ingilizce-gecis\plan')
    foreach ($f in @('ofis\ofis.ps1', 'kadro.json', 'projeler.json')) { Copy-Item -LiteralPath (Join-Path $Kaynak $f) -Destination (Join-Path $kum $f) }
    [IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), '{ "sirket": "Test", "katlar": [ { "id": "ana", "ad": "Office", "kisa_ad": "Office", "kat_no": 0, "tur": "ekip", "kok": "" } ] }', $u8)
    $a = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json')) | ConvertFrom-Json
    $exe = Join-Path $kum 'claude.exe'; [IO.File]::WriteAllBytes($exe, [byte[]](1)); $a.claude.exe = $exe; $a.claude.min_kalan_yuzde = 30; $a.claude.kullanim_dosyasi = ''; $a.gunluk_sinir.claude = 100
    if ($a.PSObject.Properties['model_routing']) { $a.PSObject.Properties.Remove('model_routing') }; $a.bildirim.masaustu = $false; $a.bildirim.telefon.ntfy_konu = ''
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($a | ConvertTo-Json -Depth 30), $u8)
    . (Join-Path $kum 'ortak.ps1'); Ayarlari-Yukle
    if ($KodKok -ne $kum) { throw "wrong root: $KodKok" }

    Write-Host 'A: the rule'
    $now = [datetime]'2026-12-25T10:00:00'; $set = [pscustomobject]@{ claude = [pscustomobject]@{ min_kalan_yuzde = 30 } }
    $r = { param($Five, $FiveEnd, $Week, $WeekEnd) $o = [pscustomobject]@{ claude = [pscustomobject]@{ guncelleme = '2026-12-25T09:50:00'; bes_saat = $null; haftalik = $null } }
        if ($null -ne $Five) { $o.claude.bes_saat = [pscustomobject]@{ yuzde = $Five; sifirlanma = $FiveEnd } }; if ($null -ne $Week) { $o.claude.haftalik = [pscustomobject]@{ yuzde = $Week; sifirlanma = $WeekEnd } }; return $o }
    $end5 = '2026-12-25T12:30:00'; $mid = '2026-12-28T22:00:00'   # half a week left
    $p = & $script:ClaudeShare (& $r 69 $end5 20 $mid) $set $now; Check '69 % used: allowed, 31 % left' (-not $p.blocked -and $p.left -eq 31 -and $null -eq $p.opens)
    $p = & $script:ClaudeShare (& $r 70 $end5 20 $mid) $set $now; Check '70 % used: stops, goes on two minutes after the window opens' ($p.blocked -and $p.opens -eq [datetime]'2026-12-25T12:32:00') "$($p.opens)"
    $p = & $script:ClaudeShare (& $r 100 '2026-12-25T09:59:00' 20 $mid) $set $now; Check 'a window that has opened again counts as unused' (-not $p.blocked -and $p.left -eq 100)
    $p = & $script:ClaudeShare (& $r 10 $end5 84 $mid) $set $now; Check 'week: 16 % left with half a week to go is allowed (15 % are kept)' (-not $p.blocked -and $p.leftWeek -eq 16)
    $p = & $script:ClaudeShare (& $r 10 $end5 90 $mid) $set $now; Check 'week: 10 % left in the middle stops until a third of the week is left' ($p.blocked -and [Math]::Abs(($p.opens - ([datetime]$mid).AddDays(-7.0 / 3).AddMinutes(2)).TotalMinutes) -lt 1) "$($p.opens)"
    $p = & $script:ClaudeShare (& $r 10 $end5 97 '2026-12-25T20:00:00') $set $now; Check 'week: 3 % left on the last evening is allowed' (-not $p.blocked)
    $p = & $script:ClaudeShare (& $r 100 $end5 100 $mid) $set $now; Check 'both used up: the later opening counts' ($p.blocked -and $p.opens -eq ([datetime]$mid).AddMinutes(2)) "$($p.opens)"
    $set.claude.min_kalan_yuzde = 0; $p = & $script:ClaudeShare (& $r 99 $end5 99 $mid) $set $now; Check 'reserve 0: only a full window stops' (-not $p.blocked); $p = & $script:ClaudeShare (& $r 100 $end5 50 $mid) $set $now; Check 'reserve 0: a full window stops' $p.blocked
    $set.claude.min_kalan_yuzde = 30
    Check 'no reading, half a reading, unreadable time: unknown' ($null -eq (& $script:ClaudeShare $null $set $now) -and $null -eq (& $script:ClaudeShare ([pscustomobject]@{ codex = 1 }) $set $now) -and $null -eq (& $script:ClaudeShare (& $r 50 'soon' $null $null) $set $now))

    Write-Host 'B: the engine'
    $rights = Join-Path $YolDurum 'arac-haklari.json'; $g = [pscustomobject]@{ arac = 'claude'; model = 'opus' }; $day = (Get-Date).ToString('yyyy-MM-dd')
    $put = { param($Five, $Week, [int]$Calls) $o = & $r $Five ((Get-Date).AddHours(2).ToString('o')) $Week ((Get-Date).AddDays(3.5).ToString('o')); $o.claude.guncelleme = (Get-Date).ToString('o'); [IO.File]::WriteAllText($rights, ($o | ConvertTo-Json -Depth 5), $u8)
        [IO.File]::WriteAllText((Join-Path $YolDurum 'sayaclar.json'), "{ ""tarih"": ""$day"", ""claude"": $Calls, ""codex"": 0, ""gemini"": 0, ""tamamlanan"": 0, ""takilan"": 0, ""ozet_gonderilen"": [] }", $u8) }
    & $put 40 30 250; Check 'the number of calls does not stop Claude any more' ($null -eq (Arac-Uygun $g) -and $null -eq (Sinir-Acilisi $g)) "$(Arac-Uygun $g)"
    & $put 75 30 3; $why = Arac-Uygun $g; $at = Sinir-Acilisi $g $why
    Check 'at 25 % left the engine waits until the window opens' ($why -match 'kullanım hakkı az' -and $why.Contains('%25') -and $at -and [Math]::Abs(($at - (Get-Date).AddMinutes(122)).TotalMinutes) -lt 1) "$why | $at"
    Check 'the reason is a limit text, so no attempt is used up' ([regex]::IsMatch($why, $SinirHataDeseni)) $why
    Remove-Item -LiteralPath $rights; & { [IO.File]::WriteAllText((Join-Path $YolDurum 'sayaclar.json'), "{ ""tarih"": ""$day"", ""claude"": 100, ""codex"": 0, ""gemini"": 0, ""tamamlanan"": 0, ""takilan"": 0, ""ozet_gonderilen"": [] }", $u8) }
    Check 'without a reading the daily number applies as before' ((Arac-Uygun $g) -match 'günlük sınır doldu \(100/100\)') "$(Arac-Uygun $g)"
    Check 'other tools keep their number' ((Arac-Uygun ([pscustomobject]@{ arac = 'codex'; model = 'x' })) -notmatch 'hakkı az')

    Write-Host 'C: the panel says the same'
    & $put 75 30 250
    $t = "`$env:AIEKIP_KAT = ''; . '$(Join-Path $kum 'ofis\ofis.ps1')' -YalnizIslevler; `$ay = Kat-Ayar-Oku; `$x = Arac-Engeli ([pscustomobject]@{ arac = 'claude'; model = 'opus' }) (Sayac-Bugun) `$null `$ay `$null (Get-Date); `$d = Durum-Uret; ""`$x # `$(`$d.sayaclar.pay.claude.kalan) `$(`$d.sayaclar.pay.claude.ayrilan) `$(`$d.sayaclar.pay.claude.kapali)"""
    [IO.File]::WriteAllText((Join-Path $kum 'panel.ps1'), $t, (New-Object Text.UTF8Encoding $true))
    $o = (& (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding = [Text.Encoding]::UTF8; & '$(Join-Path $kum 'panel.ps1')'" 2>&1 | ForEach-Object { "$_" }) -join ' '
    Check 'reason and numbers for the page' ($o -match 'kullanım hakkı az' -and $o -match '# 25 30 True$') $o
    foreach ($l in @('en', 'tr')) { $j = [IO.File]::ReadAllText((Join-Path $Kaynak "lang\$l.json"), $u8) | ConvertFrom-Json; Check "$l texts exist" ($j.'panel.hud.shareTitle' -and $j.'panel.hud.shareOpens' -and $j.'panel.hud.shareClosed') }
    $code = 0
} catch {
    Write-Host "  [KALDI] $($_.Exception.Message) @ line $($_.InvocationInfo.ScriptLineNumber)"; $script:Kalan++; $script:Toplam++
} finally {
    if ($katEnv) { $env:AIEKIP_KAT = $katEnv }
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "sandbox kept: $kum" }
}
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0) { $code = 1 }
exit $code
