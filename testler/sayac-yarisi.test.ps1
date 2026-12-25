<#
sayac-yarisi.test.ps1 - #0297 H08: concurrent updates of the shared state files (durum\sayaclar.json, durum\kilitler.json) lose
nothing. Several powershell.exe child processes dot-source the sandbox copy of ortak.ps1 and, at the same time:
  * P1, P2: Sayac-Artir 'tamamlanan' N times each and Kilit-Koy with their own keys M times each;
  * P3: Kota-Sifirla 'gemini' repeatedly (a reset writer re-reading under the same locks) while the others write;
  * P4: rapor.ps1 is not involved (Ozet-Kontrol reads the clock), its writer is covered by the static check below.
Expected: tamamlanan = 2 x N exactly, every Kilit-Koy key present, gemini = 0, and the pre-existing limit lock removed by the reset.
On the pre-fix code (no update lock) the read-modify-write races lose increments, so the total check fails.
Offline; no agent, no network. Sandbox under %TEMP%.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\sayac-yarisi.test.ps1 [-Kaynak <script folder>] [-Adet 150] [-Koru]
#>
param([string]$Kaynak = '', [int]$Adet = 150, [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-sayac-yarisi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"

$bom = New-Object Text.UTF8Encoding $true
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
foreach ($d in @('istemler', 'lang')) { if (Test-Path -LiteralPath (Join-Path $Kaynak $d)) { Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak $d) -Destination $kum } }
foreach ($f in @('kadro.json', 'ayarlar.json')) { if (Test-Path -LiteralPath (Join-Path $Kaynak $f)) { Copy-Item -LiteralPath (Join-Path $Kaynak $f) -Destination $kum } }
$durum = Join-Path $kum 'durum'; New-Item -ItemType Directory -Force $durum | Out-Null
$bugun = (Get-Date).ToString('yyyy-MM-dd')
[IO.File]::WriteAllText((Join-Path $durum 'sayaclar.json'), (([ordered]@{ tarih = $bugun; claude = 0; codex = 0; gemini = 7; tamamlanan = 0; takilan = 0; ozet_gonderilen = @() }) | ConvertTo-Json), $bom)
[IO.File]::WriteAllText((Join-Path $durum 'kilitler.json'), (([ordered]@{ gemini = [ordered]@{ bitis = (Get-Date).AddHours(3).ToString('o'); neden = 'Gemini kota sınırı' } }) | ConvertTo-Json -Depth 5), $bom)

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}

$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$ortak = Join-Path $kum 'ortak.ps1'
$basla = Join-Path $kum 'basla.txt'
# Each child waits for the start file so that all of them really overlap
$bekle = "while (-not (Test-Path -LiteralPath '$basla')) { Start-Sleep -Milliseconds 20 }"
$kilitAdet = [Math]::Max(5, [int]($Adet / 5))
$yazici = {
    param([string]$Ad)
    "`$ErrorActionPreference = 'Stop'; . '$ortak'; $bekle; " +
    "for (`$i = 0; `$i -lt $Adet; `$i++) { Sayac-Artir 'tamamlanan'; if (`$i % 5 -eq 0) { Kilit-Koy ('$Ad' + ':k' + `$i) (Get-Date).AddHours(1) 'deneme' } }; 'BITTI'"
}
$sifirlayici = "`$ErrorActionPreference = 'Stop'; . '$ortak'; $bekle; for (`$i = 0; `$i -lt 25; `$i++) { [void](Kota-Sifirla 'gemini'); Start-Sleep -Milliseconds 10 }; 'BITTI'"

try {
    Write-Host "S1: 2 writers x $Adet increments, $kilitAdet provider locks each, 1 reset writer in parallel"
    $eskiKat = $env:AIEKIP_KAT; Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue
    $surecler = @()
    try {
        foreach ($k in @(@('p1', (& $yazici 'p1')), @('p2', (& $yazici 'p2')), @('p3', $sifirlayici))) {
            $cikti = Join-Path $kum ($k[0] + '.out.txt')
            $proc = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', $k[1]) -RedirectStandardOutput $cikti -RedirectStandardError ($cikti + '.err') -WindowStyle Hidden -PassThru
            # PowerShell 5.1: without reading .Handle right away, ExitCode stays empty after the child exits
            $null = $proc.Handle
            $surecler += [pscustomobject]@{ ad = $k[0]; cikti = $cikti; p = $proc }
        }
        Start-Sleep -Milliseconds 1500   # let every child load ortak.ps1
        [IO.File]::WriteAllText($basla, 'go')
        foreach ($s in $surecler) {
            if ($s.p.WaitForExit(300000)) { $s.p.WaitForExit() } else { try { $s.p.Kill() } catch {} }
        }
    } finally { if ($eskiKat) { $env:AIEKIP_KAT = $eskiKat } }
    foreach ($s in $surecler) {
        $o = ''; if (Test-Path -LiteralPath $s.cikti) { $o = [IO.File]::ReadAllText($s.cikti) }
        $e = ''; if (Test-Path -LiteralPath ($s.cikti + '.err')) { $e = [IO.File]::ReadAllText($s.cikti + '.err') }
        Dogrula "child $($s.ad) finished without error" ($s.p.HasExited -and $s.p.ExitCode -eq 0 -and $o -match 'BITTI') ("exit $($s.p.ExitCode); " + (($e -replace '\s+', ' ').Trim() | ForEach-Object { if ($_.Length -gt 200) { $_.Substring(0, 200) } else { $_ } }))
    }
    $sj = [IO.File]::ReadAllText((Join-Path $durum 'sayaclar.json'), $bom) | ConvertFrom-Json
    Dogrula "counter: no increment lost (tamamlanan = 2 x $Adet)" ([int]$sj.tamamlanan -eq (2 * $Adet)) ("tamamlanan $($sj.tamamlanan), expected $(2 * $Adet)")
    Dogrula 'reset writer: gemini counter is 0' ([int]$sj.gemini -eq 0) ("gemini $($sj.gemini)")
    $kj = [IO.File]::ReadAllText((Join-Path $durum 'kilitler.json'), $bom) | ConvertFrom-Json
    $adlar = @($kj.PSObject.Properties | ForEach-Object { $_.Name })
    $eksik = @()
    foreach ($p in @('p1', 'p2')) { for ($i = 0; $i -lt $Adet; $i += 5) { if ($adlar -notcontains ($p + ':k' + $i)) { $eksik += ($p + ':k' + $i) } } }
    Dogrula 'provider locks: every Kilit-Koy key is present' ($eksik.Count -eq 0) ("missing $($eksik.Count): " + (($eksik | Select-Object -First 5) -join ', '))
    Dogrula 'reset writer: the Gemini limit lock was removed' ($adlar -notcontains 'gemini') ($adlar -join ', ' | ForEach-Object { if ($_.Length -gt 120) { $_.Substring(0, 120) } else { $_ } })
    $tmp = @(Get-ChildItem -LiteralPath $durum -Filter '*.tmp' -File -ErrorAction SilentlyContinue)
    Dogrula 'no temporary files left behind' ($tmp.Count -eq 0) (($tmp | ForEach-Object { $_.Name }) -join ', ')

    Write-Host 'S2: every writer of the two files uses the update lock (static)'
    $ortakMetni = [IO.File]::ReadAllText((Join-Path $Kaynak 'ortak.ps1'), $bom)
    $raporMetni = [IO.File]::ReadAllText((Join-Path $Kaynak 'rapor.ps1'), $bom)
    $durumMetni = [IO.File]::ReadAllText((Join-Path $Kaynak 'durum.ps1'), $bom)
    Dogrula 'ortak.ps1 defines $script:InvokeLockedUpdate (script block, no new function name)' ($ortakMetni -match '(?m)^\$script:InvokeLockedUpdate = \{' -and $ortakMetni -notmatch '(?m)^function Invoke-LockedUpdate')
    foreach ($f in @(@('ortak.ps1', $ortakMetni), @('rapor.ps1', $raporMetni), @('durum.ps1', $durumMetni))) {
        $ac = @([regex]::Matches($f[1], "Json-Yaz[^\r\n]*(sayaclar|kilitler)\.json")).Count
        Dogrula "$($f[0]): no direct Json-Yaz to sayaclar.json / kilitler.json outside the lock" ($ac -eq 0) "$ac"
    }
    Dogrula 'rapor.ps1 Ozet-Kontrol writes through the lock' ($raporMetni.Contains('& $script:InvokeLockedUpdate $sayacDosyasi'))
    Dogrula 'durum.ps1 -KilitleriSifirla writes through the lock' ($durumMetni.Contains('& $script:InvokeLockedUpdate $kilitDosyasi'))
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    Write-Host ''
    Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "Kum havuzu korundu: $kum" }
}
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
