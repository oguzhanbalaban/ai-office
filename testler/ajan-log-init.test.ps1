<#
ajan-log-init.test.ps1 - The stored Claude agent log must not keep the CLI start-up (system/init) line, which lists every tool
of the session. Checks Remove-AgentLogInitLine directly (removal, byte-identical output when there is no init line, narrow
detection, no .bak / .tmp left behind) and Claude-Calistir end to end with a fake agent (.cmd): success, non-zero exit
without a result line, init line on stderr. Offline: no real Claude call; the sandbox lives under %TEMP%.
The fixture uses only a made-up connector tool name.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\ajan-log-init.test.ps1 [-Kaynak <script folder>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-log-init-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Source  : $Kaynak"
Write-Host "Sandbox : $kum"
$env:AIEKIP_KAT = ''
# Only the engine scripts: no katlar.json in the sandbox, so ortak.ps1 resolves the main floor to the sandbox itself
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
$utf8 = New-Object Text.UTF8Encoding $false
$ascii = New-Object Text.ASCIIEncoding

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'PASS'; if (-not $Kosul) { $et = 'FAIL'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}

# ---------------------------------------------------------------- fixture (made-up connector tool name only)
$sahteArac = 'mcp__ornek_baglayici__sahte_arac'
$gTr = [string][char]0x011F   # non-ASCII text in the agent output must survive a rewrite
$initSatiri = '{"type":"system","subtype":"init","cwd":"C:\\ornek","session_id":"s-1","tools":["Read","Glob","Grep","' + $sahteArac + '"],"mcp_servers":[{"name":"ornek","status":"connected"}],"model":"sahte-model"}'
$initFarkli = '  { "session_id" : "s-2", "tools" : [ "' + $sahteArac + '" ], "subtype" : "init", "model":"m", "type" : "system" }'
$asistan = '{"type":"assistant","message":{"id":"msg-1","content":[{"type":"text","text":"the \"tools\" list at init ' + $gTr + ': {\"type\":\"system\",\"subtype\":\"init\"}"}],"usage":{"input_tokens":5,"cache_read_input_tokens":10,"cache_creation_input_tokens":0,"output_tokens":5}}}'
$baskaSistem = '{"type":"system","subtype":"status","note":"tools ready after init"}'
$duzMetin = 'plain text: "type":"system" "subtype":"init" tools'
$bozukInit = '{"type":"system","subtype":"init" truncated'
$sonuc = '{"type":"result","subtype":"success","is_error":false,"num_turns":1,"result":"SAHTE YANIT ' + $gTr + '","usage":{"input_tokens":5,"cache_read_input_tokens":10,"cache_creation_input_tokens":0,"output_tokens":5}}'

function Yaz([string]$Ad, [string]$Metin) { $y = Join-Path $kum $Ad; [IO.File]::WriteAllText($y, $Metin, $utf8); return $y }
function Bayt([string]$Yol) { return [IO.File]::ReadAllBytes($Yol) }
function Ayni([byte[]]$A, [byte[]]$B) { if ($A.Length -ne $B.Length) { return $false }; for ($i = 0; $i -lt $A.Length; $i++) { if ($A[$i] -ne $B[$i]) { return $false } }; return $true }
function Artik([string]$Klasor) { return @(Get-ChildItem -LiteralPath $Klasor -File | Where-Object { $_.Name -like '*.bak' -or $_.Name -like '*.tmp' }) }

$hata = $null
try {
    . (Join-Path $kum 'ortak.ps1')
    if ($KodKok -ne $kum) { throw "scripts resolved $KodKok instead of the sandbox; test stopped" }

    Write-Host ''; Write-Host 'A: Remove-AgentLogInitLine on fixture files'
    $kayit = Join-Path $kum 'kayit'; New-Item -ItemType Directory -Force $kayit | Out-Null
    # A1 init line followed by normal output (LF)
    $girdi = ($initSatiri, $asistan, $baskaSistem, $sonuc) -join "`n"
    $beklenen = ($asistan, $baskaSistem, $sonuc) -join "`n"
    $y = Join-Path $kayit 'a1.out.txt'; [IO.File]::WriteAllText($y, $girdi + "`n", $utf8)
    $don = Remove-AgentLogInitLine $y
    $simdi = [IO.File]::ReadAllText($y, $utf8)
    Dogrula 'A1 init line removed from the stored log' (-not $simdi.Contains($sahteArac) -and -not $simdi.Contains('"subtype":"init","cwd"'))
    Dogrula 'A1 everything else is byte-identical (only the init line differs)' (Ayni (Bayt $y) ($utf8.GetBytes($beklenen + "`n")))
    Dogrula 'A1 returned text equals the stored text' ($don -ceq $simdi)
    Dogrula 'A1 no .bak / .tmp left next to the log' ((Artik $kayit).Count -eq 0) ((Artik $kayit | ForEach-Object Name) -join ', ')

    # A2 same output without an init line: file untouched byte for byte (CRLF, no trailing newline)
    $y2 = Join-Path $kayit 'a2.out.txt'
    $girdi2 = ($asistan, $baskaSistem, $duzMetin, $sonuc) -join "`r`n"
    [IO.File]::WriteAllText($y2, $girdi2, $utf8)
    $once = Bayt $y2; $onceZaman = (Get-Item -LiteralPath $y2).LastWriteTimeUtc
    $don2 = Remove-AgentLogInitLine $y2
    Dogrula 'A2 input without an init line is byte-identical after the call' (Ayni $once (Bayt $y2))
    Dogrula 'A2 file not rewritten' ((Get-Item -LiteralPath $y2).LastWriteTimeUtc -eq $onceZaman)
    Dogrula 'A2 returned text equals the input' ($don2 -ceq $girdi2)

    # A3 different field order, extra whitespace, CRLF; similar-looking lines stay
    $y3 = Join-Path $kayit 'a3.out.txt'
    [IO.File]::WriteAllText($y3, (($duzMetin, $initFarkli, $asistan, $bozukInit, $baskaSistem, $sonuc) -join "`r`n") + "`r`n", $utf8)
    $null = Remove-AgentLogInitLine $y3
    $s3 = [IO.File]::ReadAllText($y3, $utf8)
    Dogrula 'A3 reordered / spaced init line removed' (-not $s3.Contains($sahteArac))
    Dogrula 'A3 other lines kept exactly, with CRLF' ($s3 -ceq ((($duzMetin, $asistan, $bozukInit, $baskaSistem, $sonuc) -join "`r`n") + "`r`n"))
    Dogrula 'A3 agent text mentioning "tools" and init kept' ($s3.Contains('the \"tools\" list at init') -and $s3.Contains($duzMetin))
    Dogrula 'A3 non-init system line kept' ($s3.Contains($baskaSistem))
    Dogrula 'A3 unparsable init-like line without a tool list kept' ($s3.Contains($bozukInit))

    # A4 only an init line; empty and missing files
    $y4 = Join-Path $kayit 'a4.out.txt'; [IO.File]::WriteAllText($y4, $initSatiri + "`n", $utf8)
    $don4 = Remove-AgentLogInitLine $y4
    Dogrula 'A4 log with only an init line becomes empty' ($don4 -eq '' -and (Test-Path -LiteralPath $y4) -and (Get-Item -LiteralPath $y4).Length -eq 0)
    $y5 = Join-Path $kayit 'a5.out.txt'; [IO.File]::WriteAllText($y5, '', $utf8)
    $ok = $true; try { $d5 = Remove-AgentLogInitLine $y5; $d6 = Remove-AgentLogInitLine (Join-Path $kayit 'yok.out.txt') } catch { $ok = $false }
    Dogrula 'A4 empty / missing file: no exception, empty text' ($ok -and $d5 -eq '' -and $d6 -eq '')
    Dogrula 'A4 missing file is not created' (-not (Test-Path -LiteralPath (Join-Path $kayit 'yok.out.txt')))
    Dogrula 'A no .bak / .tmp left after all calls' ((Artik $kayit).Count -eq 0) ((Artik $kayit | ForEach-Object Name) -join ', ')

    Write-Host ''; Write-Host 'B: Claude-Calistir with a fake agent'
    $sahteAjan = Join-Path $kum 'sahte-ajan.cmd'
    [IO.File]::WriteAllText($sahteAjan, (@(
        '@echo off', 'set D=%~dp0', '>> "%D%cagrilar.log" echo ARG=%*',
        'type "%D%sahte-cikti.txt"',
        'if exist "%D%sahte-hata.txt" type "%D%sahte-hata.txt" 1>&2',
        'if defined SAHTE_KOD exit /b %SAHTE_KOD%', 'exit /b 0'
    ) -join "`r`n") + "`r`n", $ascii)
    $script:Ayar = [pscustomobject]@{ claude = [pscustomobject]@{ exe = $sahteAjan }; zaman_asimi_dk = [pscustomobject]@{ claude = 2 } }
    $istem = Yaz 'istem.md' 'test prompt'
    $G = [pscustomobject]@{ arac = 'claude'; model = 'sahte-model'; efor = '' }
    $ajanKayit = Join-Path $kum 'ajan'; New-Item -ItemType Directory -Force $ajanKayit | Out-Null

    # B1 success: init line + assistant + result; also an init line on stderr
    $null = Yaz 'sahte-cikti.txt' ((($initSatiri, $asistan, $sonuc) -join "`n") + "`n")
    $null = Yaz 'sahte-hata.txt' ($initSatiri + "`nwarning: sahte uyari`n")
    Remove-Item -LiteralPath Env:SAHTE_KOD -ErrorAction SilentlyContinue
    $o1 = Join-Path $ajanKayit 'b1.out.txt'; $e1 = Join-Path $ajanKayit 'b1.err.txt'
    $r1 = Claude-Calistir $G $istem $o1 $e1 $kum $false
    $so1 = [IO.File]::ReadAllText($o1, $utf8); $se1 = [IO.File]::ReadAllText($e1, $utf8)
    Dogrula 'B1 call succeeds and the result is parsed' ($r1.basarili -and $r1.metin -ceq ('SAHTE YANIT ' + $gTr)) ("$($r1.basarili) / $($r1.hata)")
    Dogrula 'B1 token usage still parsed' ($null -ne $r1.kullanim)
    Dogrula 'B1 .out.txt has no init line' (-not $so1.Contains($sahteArac))
    Dogrula 'B1 .out.txt keeps assistant and result lines' ($so1.Contains('"type":"assistant"') -and $so1.Contains('"type":"result"'))
    Dogrula 'B1 .err.txt has no init line, keeps other stderr text' (-not $se1.Contains($sahteArac) -and $se1.Contains('warning: sahte uyari'))
    $cagri = [IO.File]::ReadAllText((Join-Path $kum 'cagrilar.log'), $utf8)
    Dogrula 'B1 CLI command line unchanged (stream-json, verbose, model, tools)' ($cagri.Contains('-p --output-format stream-json --verbose --no-session-persistence --model sahte-model --tools Read,Glob,Grep'))

    # B2 failure: init line + error text, no result line, non-zero exit
    $null = Yaz 'sahte-cikti.txt' ($initSatiri + "`nagent crashed before result`n")
    Remove-Item -LiteralPath (Join-Path $kum 'sahte-hata.txt') -Force
    $env:SAHTE_KOD = '3'
    $o2 = Join-Path $ajanKayit 'b2.out.txt'; $e2 = Join-Path $ajanKayit 'b2.err.txt'
    $r2 = $null; $ok2 = $true
    try { $r2 = Claude-Calistir $G $istem $o2 $e2 $kum $false } catch { $ok2 = $false; Write-Host "    exception: $($_.Exception.Message)" }
    Remove-Item -LiteralPath Env:SAHTE_KOD -ErrorAction SilentlyContinue
    $so2 = [IO.File]::ReadAllText($o2, $utf8)
    Dogrula 'B2 failing agent: no exception, unsuccessful result returned' ($ok2 -and $r2 -and -not $r2.basarili)
    Dogrula 'B2 failure message carries the exit code and the kept output' ($r2 -and $r2.hata -match 'kod 3' -and $r2.hata.Contains('agent crashed before result')) ([string]$r2.hata)
    Dogrula 'B2 log still written, init line removed' ((Test-Path -LiteralPath $o2) -and -not $so2.Contains($sahteArac) -and $so2.Contains('agent crashed before result'))

    # B3 output without an init line is stored unchanged
    $girdi3 = (($asistan, $sonuc) -join "`n") + "`n"
    $null = Yaz 'sahte-cikti.txt' $girdi3
    $o3 = Join-Path $ajanKayit 'b3.out.txt'; $e3 = Join-Path $ajanKayit 'b3.err.txt'
    $r3 = Claude-Calistir $G $istem $o3 $e3 $kum $false
    Dogrula 'B3 no init line: stored log identical to the agent output' ($r3.basarili -and (Ayni (Bayt $o3) ($utf8.GetBytes($girdi3))))
    Dogrula 'B no .bak / .tmp left next to the agent logs' ((Artik $ajanKayit).Count -eq 0) ((Artik $ajanKayit | ForEach-Object Name) -join ', ')
} catch {
    $hata = $_
    $script:Kalan++
    Write-Host "  [FAIL] unexpected error: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
} finally {
    Remove-Item -LiteralPath Env:SAHTE_KOD -ErrorAction SilentlyContinue
    if (-not $Koru) { try { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } catch {} } else { Write-Host "Sandbox kept: $kum" }
}
Write-Host ''
Write-Host ("Result: {0}/{1} checks passed" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
