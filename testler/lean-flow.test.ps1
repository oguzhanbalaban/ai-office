<#
lean-flow.test.ps1 - Checks the one-call job flow (lean-flow.ps1, Ajan-Cagir -Lean). Offline: the job program, Claude and Codex are
fakes that record their command line and input.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\lean-flow.test.ps1 [-Kaynak <script folder>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-lean-flow-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue
$eskiHome = $env:CODEX_HOME
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false
$ascii = New-Object Text.ASCIIEncoding
function Yaz([string]$Ad, [string]$Metin, $Kod = $utf8) { [IO.File]::WriteAllText((Join-Path $kum $Ad), $Metin, $Kod) }
function Oku([string]$Ad) { $f = Join-Path $kum $Ad; if (Test-Path -LiteralPath $f) { return [IO.File]::ReadAllText($f, $utf8) }; return '' }

$a = [IO.File]::ReadAllText((Join-Path $Kaynak 'ayarlar.json'), $bom) | ConvertFrom-Json
foreach ($p in 'model_routing', 'lean_flow') { if ($a.PSObject.Properties[$p]) { $a.PSObject.Properties.Remove($p) } }
$a.claude.exe = Join-Path $kum 'fake-claude.cmd'
$a.claude.kullanim_dosyasi = Join-Path $kum 'none.json'
$a.gunluk_sinir = [pscustomobject]@{ claude = 100; codex = 100; gemini = 40 }
$a.zaman_asimi_dk.claude = 2; $a.zaman_asimi_dk.codex = 2
$a.roller = [pscustomobject]@{
    lider  = @([pscustomobject]@{ arac = 'codex'; model = 'fake-codex'; efor = 'low' }, [pscustomobject]@{ arac = 'claude'; model = 'fake-claude'; efor = 'low' })
}
$a.bildirim.masaustu = $false; $a.bildirim.telefon = $null
if ($a.PSObject.Properties['altyapi']) { $a.altyapi.makineler = @(); $a.altyapi.vmrun = '' }
$a | Add-Member -Force -NotePropertyName yonetim -NotePropertyValue ([pscustomobject]@{ etkin = $false })
$a | Add-Member -Force -NotePropertyName codex -NotePropertyValue ([pscustomobject]@{ home = (Join-Path $kum 'own-home') })
Yaz 'ayarlar.json' ($a | ConvertTo-Json -Depth 10) $bom
# The writer's models are only in the staff file, as on a real floor
Yaz 'kadro.json' '{ "surum": 1, "uyeler": [ { "anahtar": "writer", "ad": "Writer", "uzman_isi": true, "araclar": [ { "arac": "codex", "model": "fake-codex" }, { "arac": "claude", "model": "fake-claude" } ] } ] }' $bom
Yaz 'projeler.json' '{ "projeler": [] }' $bom

# The job program: prints program-first.json, or program-reply.json when it is given a reply
Yaz 'fake-tool.py' '' ; Yaz 'fake-python.cmd' ((@('@echo off', 'set D=%~dp0', '>> "%D%program-args.log" echo %*', 'if exist "%D%program-crash" (echo boom 1>&2 & exit /b 1)',
    'if "%~9"=="--reply" (type "%D%program-reply.json") else (type "%D%program-first.json")') -join "`r`n") + "`r`n") $ascii
Yaz 'fake-codex.cmd' ((@('@echo off', 'set D=%~dp0', '>> "%D%codex-args.log" echo %*', '> "%D%codex-home.txt" echo [%CODEX_HOME%]', 'findstr "^" > "%D%codex-stdin.txt"',
    'if exist "%D%codex-error.txt" (type "%D%codex-error.txt" 1>&2 & exit /b 1)', ':next', 'if "%~1"=="" exit /b 0', 'if "%~1"=="-o" copy /y "%D%model-reply.txt" "%~2" >nul', 'shift', 'goto next') -join "`r`n") + "`r`n") $ascii
Yaz 'fake-claude.cmd' ((@('@echo off', 'set D=%~dp0', '>> "%D%claude-args.log" echo %*', 'findstr "^" > "%D%claude-stdin.txt"', 'type "%D%claude-out.txt"') -join "`r`n") + "`r`n") $ascii
Yaz 'model-reply.txt' '{"answer":"from codex"}'
Yaz 'claude-out.txt' (([pscustomobject]@{ type = 'result'; subtype = 'success'; is_error = $false; result = '{"answer":"from claude"}' } | ConvertTo-Json -Compress) + "`n")
Yaz 'prompt.txt' "TASK {KAT_KOKU}`nÖrnek metin: şğıöçü ×"
Yaz 'schema.json' '{}'

. (Join-Path $kum 'ortak.ps1')
. (Join-Path $kum 'rapor.ps1')
. (Join-Path $kum 'ekip.ps1')
if ($Kok -ne $kum) { throw "The scripts use $Kok instead of the sandbox; test stopped" }
Ayarlari-Yukle
$script:CodexYolu = Join-Path $kum 'fake-codex.cmd'

$script:Kalan = 0; $script:Toplam = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $script:Toplam++
    $e = 'PASS'; if (-not $Ok) { $e = 'FAIL'; $script:Kalan++ }
    $d = ''; if ($Detail -and -not $Ok) { $d = " ($Detail)" }
    Write-Host ("  [{0}] {1}{2}" -f $e, $Name, $d)
}
function Lean([bool]$On) { $Ayar | Add-Member -Force -NotePropertyName lean_flow -NotePropertyValue ([pscustomobject]@{ enabled = $On; python = (Join-Path $kum 'fake-python.cmd'); tool = (Join-Path $kum 'fake-tool.py') }) }
function Program([hashtable]$First, [hashtable]$Reply = $null) {
    foreach ($f in 'program-args.log', 'codex-args.log', 'claude-args.log', 'codex-stdin.txt', 'claude-stdin.txt', 'codex-error.txt', 'program-crash') { Remove-Item -LiteralPath (Join-Path $kum $f) -Force -ErrorAction SilentlyContinue }
    Json-Yaz (New-Object psobject) (Join-Path $YolDurum 'kilitler.json')
    Yaz 'program-first.json' ($First | ConvertTo-Json -Depth 6 -Compress)
    if ($Reply) { Yaz 'program-reply.json' ($Reply | ConvertTo-Json -Depth 6 -Compress) }
}
function Job([string]$Id, [string]$Text = 'lean test', [string]$Tip = 'genel') {
    $gk = Gorev-Klasoru $Id; New-Item -ItemType Directory -Force $gk | Out-Null
    $wt = Join-Path $YolCalisma $Id; New-Item -ItemType Directory -Force (Join-Path $wt 'cikti') | Out-Null
    [IO.File]::WriteAllText((Join-Path $wt 'cikti\result.md'), 'ok')
    Metin-Yaz (Join-Path $gk 'gorev.md') "# $Text`n`n## Açıklama`n`n$Text"
    Json-Yaz ([pscustomobject][ordered]@{ id = $Id; baslik = $Text; proje = 'genel'; oncelik = 1; tip = $Tip; asama = 'yeni'; tur = 1; max_tur = 3; deneme = 0; dogrulama = @(); son_hata = ''; sonraki_deneme = $null
        olusturma = (Simdi); guncelleme = (Simdi); gecmis = @() }) (Join-Path $gk 'durum.json')
    return (Gorev-Oku $Id)
}
$done = @{ action = 'done'; role = 'writer'; summary_tr = 'Özet: iş hazır.'; remaining = @('bir nokta kaldı'); files = @('result.md'); calls = 0 }
$call = @{ action = 'call'; role = 'writer'; label = 'read'; attempt = 1; web = $false; images = @(); system = 'Reply only in the requested format.'; prompt_file = (Join-Path $kum 'prompt.txt'); schema_file = (Join-Path $kum 'schema.json') }

try {
    Write-Host 'L1: which jobs use the lean flow'
    $g = Job '9001-a'
    Check 'no setting: normal flow' (-not (& $script:TestLeanJob $g))
    Lean $false; Check 'enabled = false: normal flow' (-not (& $script:TestLeanJob $g))
    Lean $true; $Ayar.lean_flow.enabled = 'true'; Check 'enabled as text: normal flow' (-not (& $script:TestLeanJob $g))
    Lean $true; Check 'enabled: lean flow' (& $script:TestLeanJob $g)
    Check '"tam ekip" in the job: normal flow' (-not (& $script:TestLeanJob (Job '9002-b' 'not yaz, Tam Ekip çalışsın')))
    Check 'infrastructure job: normal flow' (-not (& $script:TestLeanJob (Job '9003-c' 'x' 'altyapi')))
    $Ayar.lean_flow.tool = 'C:\no\tool.py'; Check 'program missing: normal flow' (-not (& $script:TestLeanJob $g))

    Write-Host 'L2: a job without any model call'
    Lean $true; Program $done
    Gorev-Ilerlet-Adim $g; $g = Gorev-Oku '9001-a'
    Check 'job is finished' ($g.asama -eq 'tamam') "$($g.asama) $($g.son_hata)"
    $s = Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'sonuc.md')
    Check 'summary and file are in the result' ($s -match 'iş hazır' -and $s -match 'result\.md') $s
    Check 'delivery card holds the open point' ((Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'TESLIM.md')) -match 'bir nokta kaldı')
    Check 'no model was called' (-not (Oku 'codex-args.log') -and -not (Oku 'claude-args.log'))

    Write-Host 'L3: one call with Codex'
    New-Item -ItemType Directory -Force (Join-Path $kum 'own-home') | Out-Null
    $img = Join-Path $kum 'photo.png'; $c2 = $call.Clone(); $c2.images = @($img); $c2.web = $true
    Program $c2 $done
    $env:CODEX_HOME = 'C:\computer-home'
    $g = Job '9004-d'; Gorev-Ilerlet-Adim $g; $g = Gorev-Oku $g.id
    $arg = Oku 'codex-args.log'
    Check 'job is finished' ($g.asama -eq 'tamam') "$($g.asama) $($g.son_hata)"
    Check 'exactly one call' (@($arg.Trim() -split "`n").Count -eq 1)
    Check 'the prompt goes out unchanged' ((Oku 'codex-stdin.txt').Trim() -replace "`r", '' -ceq (Oku 'prompt.txt')) (Oku 'codex-stdin.txt')
    Check 'lean switches' ($arg -match '--ignore-user-config' -and $arg -match '--disable shell_tool' -and $arg -match '-s read-only' -and $arg -match '--output-schema "[^"]+schema\.json"' -and $arg -match '--effort low') $arg
    Check 'web and picture are passed' ($arg -match '--web-search live' -and $arg -match '-i "[^"]+photo\.png" --output-schema') $arg
    Check 'the computer sign-in is used when the floor has none' ((Oku 'codex-home.txt') -match 'computer-home')
    Check 'the reply reaches the program' ((Oku 'program-args.log') -match '--reply "[^"]+lean-reply\.txt"' -and (Metin-Oku (Join-Path (Kayit-Klasoru $g) 'lean-reply.txt')) -match 'from codex')

    Write-Host 'L4: own sign-in, Codex limit, Claude as backup'
    Yaz 'own-home\auth.json' '{}'
    Program $call $done
    Yaz 'codex-error.txt' ("ERROR: You" + [char]0x2019 + "ve hit your usage limit. Upgrade to Pro, or try again in 40 minutes.`r`n")
    $g = Job '9005-e'; Gorev-Ilerlet-Adim $g; $g = Gorev-Oku $g.id
    $arg = Oku 'claude-args.log'
    Check 'the floor sign-in is used and the old value comes back' ((Oku 'codex-home.txt') -match 'own-home' -and $env:CODEX_HOME -eq 'C:\computer-home')
    Check 'Claude finished the job' ($g.asama -eq 'tamam' -and [string]$g.uygulayan -eq 'claude/fake-claude') "$($g.asama) $($g.uygulayan) $($g.son_hata)"
    Check 'no tools, settings or MCP servers' ($arg -match '--tools "" ' -and $arg -match '--strict-mcp-config' -and $arg -match '--setting-sources ""' -and $arg -match '--system-prompt "Reply only') $arg

    Write-Host 'L5: every model is at its limit'
    Program $call $done
    Json-Yaz ([pscustomobject]@{ 'codex:fake-codex' = [pscustomobject]@{ bitis = (Get-Date).AddMinutes(50).ToString('o'); neden = 'Codex kullanım sınırı' }; claude = [pscustomobject]@{ bitis = (Get-Date).AddMinutes(90).ToString('o'); neden = 'Claude kullanım sınırı' } }) (Join-Path $YolDurum 'kilitler.json')
    $g = Job '9006-f'; Gorev-Ilerlet-Adim $g; $g = Gorev-Oku $g.id
    Check 'the job waits and loses no attempt' ($g.asama -eq 'yeni' -and [int]$g.deneme -eq 0 -and $g.sonraki_deneme) "$($g.asama) $($g.deneme) $($g.sonraki_deneme)"

    Write-Host 'L6: question and program fault'
    Program @{ action = 'ask'; role = 'writer'; text_tr = '1. Marj yüzde kaç?' }
    $g = Job '9007-g'; Gorev-Ilerlet-Adim $g; $g = Gorev-Oku $g.id
    Check 'the question waits for the user' ($g.asama -eq 'bekliyor_kullanici' -and (Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'sorular.md')) -match 'Marj yüzde kaç')
    $g.asama = 'plan'; Check 'after the answer the lean flow goes on' (& $script:TestLeanJob $g)
    $g.asama = 'gelistirme'; Check 'a job the user resumes stays in the lean flow' (& $script:TestLeanJob $g)
    Program @{ action = 'error'; message = 'KeyError: x' }
    $g = Job '9008-h'; Gorev-Ilerlet-Adim $g; $g = Gorev-Oku $g.id
    Check 'a program fault is told, not hidden' ($g.asama -eq 'bekliyor_kullanici' -and (Metin-Oku (Join-Path (Gorev-Klasoru $g.id) 'sorular.md')) -match 'KeyError: x[\s\S]+tam ekip')
    Program $done; Yaz 'program-crash' ''
    $g = Job '9009-i'; Gorev-Ilerlet-Adim $g; $g = Gorev-Oku $g.id
    Check 'a crash counts as a failed attempt with its reason' ($g.asama -eq 'yeni' -and [int]$g.deneme -eq 1 -and [string]$g.son_hata -match 'boom') "$($g.asama) $($g.deneme) $($g.son_hata)"
    Program $call $call
    $g = Job '9010-j'; Gorev-Ilerlet-Adim $g
    Check 'a program that never stops asking is stopped' (@((Oku 'codex-args.log').Trim() -split "`n").Count -eq 8)
} finally {
    $env:CODEX_HOME = $eskiHome
    if ($Koru) { Write-Host "Sandbox kept: $kum" } else { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ("{0}/{1} passed" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan) { exit 1 }
