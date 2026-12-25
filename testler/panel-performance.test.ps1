<#
panel-performance.test.ps1 - #0222: panel server load (ofis\ofis.ps1) and its caches.
Offline: no AI call, no team loop, the live office and its folders are never touched. The panel runs from a sandbox copy under
%TEMP% on its own port with a renamed mutex (like testler\bekleyenler.test.ps1).

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\panel-performance.test.ps1 [-Kaynak <source folder>] [-Koru] [-Port 8796]

  C1  two polls (X-Panel-Poll: 1) of /api/durum within the cache window: miss then hit, identical body
  C2  requests without the poll header are always computed (miss), so tools and other tests see fresh data at once
  C3  freshness: after a durum.json changes, a plain request sees it at once and a poll sees it within 2 s
  C4  floors: each floor's /api/durum and /api/bekleyenler carry only that floor's tasks (cache keyed per floor)
  C5  a half-written durum.json does not break the listener; after it is fixed the next poll returns correct data
  C6  slow-request log (AIEKIP_SLOW_REQUEST_MS=1): timestamp, method, path, ms only; no query, key, address or floor id
  C7  any POST clears the response cache (next poll is a miss)
  C8  every HTML response gets a fresh nonce (page template cache does not cache the final HTML)
  C9  status roles after the per-role precompute: question, retry wait, help wait, last used tool; task card fields
  C10 /api/kullanim: poll hit while usage files and task list are unchanged; new usage record, task change, other period,
      other floor and POST each give a miss
  C11 (#0286 E05b) the sandbox carries the deployed dictionary; with 300 finished TR tasks of 100 history entries each, the
      cold panel start (first page + first /api/durum) lists all 300 through the record boundary in under 10 s (printed as
      cold-read-ms) and a warm computed /api/durum stays under 5 s; the full cold read runs in the startup warm-up before the
      port is bound (logged as "Panel warm-up: N floor(s) read, 0 failed, X ms"), not inside a request
  C12 (#0293) with warm caches: a missing dictionary drops the versioned task record and reads unversioned ones as stored, an
      unreadable dictionary serves no record from the caches, and the restored dictionary is used on the next request
  C13 (#0297) backpressure: a client that never reads a 30 MB preview does not block other requests (answered < 15 s) and its
      connection is cut (AIEKIP_RESPONSE_SEND_TIMEOUT_MS=1000 for the test panel)
  C14 (#0297) /api/kaynak masks secret settings values whatever the key's letter case or compound form; ordinary values stay
  C15 (#0297) measurement only: 20 computed and 20 poll calls of each panel-polled endpoint, median / p95 printed as "perf" lines
#>
param([string]$Kaynak = '', [switch]$Koru, [int]$Port = 8796)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$ust = Join-Path $env:TEMP ('ai-ekip-panel-performance-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$kum = Join-Path $ust 'panel'
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Source  : $Kaynak"
Write-Host "Sandbox : $ust"
$env:AIEKIP_KAT = ''
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false

$script:Failed = 0; $script:Total = 0
function Assert-Check([string]$Name, [bool]$Condition, [string]$Detail = '') {
    $script:Total++
    $tag = 'GEÇTİ'; if (-not $Condition) { $tag = 'KALDI'; $script:Failed++ }
    $extra = ''; if ($Detail) { $extra = " ($Detail)" }
    Write-Host ("  [{0}] {1}{2}" -f $tag, $Name, $extra)
}
function Test-Contains([string]$Text, [string]$Value) { return ($Text.IndexOf($Value, [StringComparison]::Ordinal) -ge 0) }

$surec = $null
try {
    # ================================================================ sandbox
    Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
    Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
    foreach ($j in 'ayarlar.json', 'kadro.json') { Copy-Item -LiteralPath (Join-Path $Kaynak $j) -Destination $kum }
    $ay = [IO.File]::ReadAllText((Join-Path $kum 'ayarlar.json'), $utf8) | ConvertFrom-Json
    if ($ay.bildirim) { $ay.bildirim.masaustu = $false; if ($ay.bildirim.telefon) { $ay.bildirim.telefon.kanal = 'yok' } }
    if ($ay.PSObject.Properties['ajan_manifesti']) { $ay.PSObject.Properties.Remove('ajan_manifesti') }
    if ($ay.claude -and $ay.claude.PSObject.Properties['kullanim_dosyasi']) { $ay.claude.kullanim_dosyasi = '' }
    [IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ay | ConvertTo-Json -Depth 12), $utf8)
    # E05b (#0286): the deployed dictionary goes with the code (kendini.ps1 scope), so the panel reads task records through the
    # full boundary (fast path included) and not the dictionary-missing raw fallback. Missing dictionary = setup error.
    $szKaynak = Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk.json'
    if (-not (Test-Path -LiteralPath $szKaynak)) { throw 'deployed dictionary (programlar\ingilizce-gecis\plan\02-sozluk.json) not found in the source' }
    $szHedef = Join-Path $kum 'programlar\ingilizce-gecis\plan'; New-Item -ItemType Directory -Force $szHedef | Out-Null
    Copy-Item -LiteralPath $szKaynak -Destination $szHedef
    $uye ={ param($a, $ad) [pscustomobject][ordered]@{ anahtar = $a; ad = $ad; departman = 'Test'; yerlesik = $true; uzman_isi = $false; yetki = 'oku'; uzmanlik = "$ad work" } }
    $kadroJ = ([pscustomobject]@{ surum = 1; uyeler = @((& $uye 'lider' 'Engineering Manager'), (& $uye 'sorun-giderici' 'Incident Manager'), (& $uye 'gelistirici' 'Full-Stack Developer'), (& $uye 'denetci' 'Code Reviewer'), (& $uye 'tester' 'QA Engineer')) }) | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText((Join-Path $kum 'kadro.json'), $kadroJ, $bom)
    New-Item -ItemType Directory -Force (Join-Path $kum 'ofis') | Out-Null
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Kaynak 'ofis') -File | Where-Object { $_.Extension -in '.ps1', '.html', '.png', '.ico' })) {
        $hedef = Join-Path (Join-Path $kum 'ofis') $f.Name
        if ($f.Name -eq 'ofis.ps1') {
            $t = [IO.File]::ReadAllText($f.FullName, $utf8).Replace("'Local\AIEkipOfis'", "'Local\AIEkipOfisPanelPerformanceTest'")
            [IO.File]::WriteAllText($hedef, $t, $bom)
        } else { Copy-Item -LiteralPath $f.FullName -Destination $hedef }
    }
    # Two public test floors only: ana and test-kat
    $katlar = [ordered]@{ surum = 1; sirket = 'Test Company'; katlar = @(
            [ordered]@{ id = 'ana'; ad = 'Main'; kat_no = 1; tur = 'ekip'; kok = '' },
            [ordered]@{ id = 'test-kat'; ad = 'Floor B'; kisa_ad = 'B'; kat_no = 2; tur = 'ekip'; kok = 'katlar\test-kat' }) }
    [IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), ($katlar | ConvertTo-Json -Depth 6), $utf8)
    [IO.File]::WriteAllText((Join-Path $kum 'DURDUR'), 'Ofis kapatıldı ve durduruldu (test)', $utf8)
    $katB = Join-Path $kum 'katlar\test-kat'; New-Item -ItemType Directory -Force $katB | Out-Null
    [IO.File]::WriteAllText((Join-Path $katB 'kadro.json'), $kadroJ, $bom)
    [IO.File]::WriteAllText((Join-Path $katB 'ayarlar.json'), '{ "surum": 1 }', $utf8)
    [IO.File]::WriteAllText((Join-Path $katB 'DURDUR'), 'Ofis kapatıldı ve durduruldu (test)', $utf8)

    function New-TestTask([string]$FloorRoot, [string]$Id, [hashtable]$Fields) {
        $gk = Join-Path (Join-Path $FloorRoot 'gorevler') $Id; New-Item -ItemType Directory -Force $gk | Out-Null
        [IO.File]::WriteAllText((Join-Path $gk 'gorev.md'), "# $Id`n", $utf8)
        $d = [ordered]@{ id = $Id; baslik = "Task $Id"; proje = 'test'; asama = 'tamam'; tur = 1; max_tur = 3; gecmis = @(); guncelleme = '2026-12-01T10:00:00' }
        foreach ($k in $Fields.Keys) { $d[$k] = $Fields[$k] }
        [IO.File]::WriteAllText((Join-Path $gk 'durum.json'), ($d | ConvertTo-Json -Depth 6), $utf8)
        return (Join-Path $gk 'durum.json')
    }
    $anaTask = New-TestTask $kum '9801-ana-test' @{ baslik = 'Main floor task v1' }
    [void](New-TestTask $katB '9802-floor-b-test' @{ baslik = 'Floor B task'; asama = 'bekliyor_kullanici'; soru_zamani = '2026-12-02T09:00:00' })
    [IO.File]::WriteAllText((Join-Path $katB 'gorevler\9802-floor-b-test\sorular.md'), "KARAR: SORU_VAR`n`n1. Floor B question?", $utf8)
    $soru = New-TestTask $kum '9803-question' @{ asama = 'bekliyor_kullanici'; soru_zamani = '2026-12-02T09:00:00' }
    [IO.File]::WriteAllText((Join-Path $kum 'gorevler\9803-question\sorular.md'), "KARAR: SORU_VAR`n`n1. Main question?", $utf8)
    [void](New-TestTask $kum '9804-retry' @{ asama = 'gelistirme'; sonraki_deneme = (Get-Date).AddHours(2).ToString('o') })
    [void](New-TestTask $kum '9805-help' @{ asama = 'yardim_bekliyor'; yardim_isteyen = 'denetci'; yardim_istek = 'run tests'; yardim_donus_asama = 'denetim' })
    [void](New-TestTask $kum '9806-used' @{ asama = 'tamam'; gelistirici = 'claude/test-model'; guncelleme = '2026-12-05T10:00:00' })
    [void](New-TestTask $kum '9807-older' @{ asama = 'tamam'; gelistirici = 'codex/old-model'; guncelleme = '2026-11-01T10:00:00' })
    # C11 (#0286): 300 representative finished TR task records with 100 history entries each (synthetic values; the history
    # shape of ekip.ps1: zaman, asama, tur, olay, ayrinti). Written as text so the setup itself stays fast.
    $perfAsamalar = @('yeni', 'plan', 'gelistirme', 'kontrol', 'test', 'kabul', 'denetim', 'teslim', 'tamam', 'kesif')
    for ($n = 1; $n -le 300; $n++) {
        $pid4 = '{0:D4}-perf' -f (6000 + $n)
        $gk = Join-Path (Join-Path $kum 'gorevler') $pid4; New-Item -ItemType Directory -Force $gk | Out-Null
        $sb = New-Object Text.StringBuilder
        [void]$sb.Append('{"id":"').Append($pid4).Append('","baslik":"Perf task ').Append($n).Append('","proje":"test","asama":"tamam","tur":1,"max_tur":3,"guncelleme":"2026-10-01T10:00:00","gecmis":[')
        for ($i = 0; $i -lt 100; $i++) {
            if ($i) { [void]$sb.Append(',') }
            [void]$sb.Append('{"zaman":"2026-10-01T10:').Append(('{0:D2}' -f ($i % 60))).Append(':00","asama":"').Append($perfAsamalar[($n + $i) % $perfAsamalar.Count]).Append('","tur":1,"olay":"synthetic event ').Append($i).Append('","ayrinti":"synthetic detail"}')
        }
        [void]$sb.Append(']}')
        [IO.File]::WriteAllText((Join-Path $gk 'durum.json'), $sb.ToString(), $utf8)
    }

    # ================================================================ server (slow log threshold lowered to 1 ms for C6)
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $eskiEsik = $env:AIEKIP_SLOW_REQUEST_MS
    $env:AIEKIP_SLOW_REQUEST_MS = '1'
    $eskiGonderme = $env:AIEKIP_RESPONSE_SEND_TIMEOUT_MS
    $env:AIEKIP_RESPONSE_SEND_TIMEOUT_MS = '1000'   # C13: the stalled preview write gives up after 1 s instead of 15 s
    # An empty user folder: the panel counts the sessions under .claude and .codex, and the owner's own ones would be read here
    $profil = Join-Path $kum 'user'; [void][IO.Directory]::CreateDirectory($profil); $eskiProfil = $env:USERPROFILE; $eskiCodex = $env:CODEX_HOME
    $env:USERPROFILE = $profil; $env:CODEX_HOME = $null
    try { $surec = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $kum 'ofis\ofis.ps1'), '-Port', $Port, '-BosKapanDk', '0') -WindowStyle Hidden -PassThru }
    finally {
        $env:USERPROFILE = $eskiProfil; $env:CODEX_HOME = $eskiCodex
        if ($null -ne $eskiEsik) { $env:AIEKIP_SLOW_REQUEST_MS = $eskiEsik } else { Remove-Item -LiteralPath env:AIEKIP_SLOW_REQUEST_MS -ErrorAction SilentlyContinue }
        if ($null -ne $eskiGonderme) { $env:AIEKIP_RESPONSE_SEND_TIMEOUT_MS = $eskiGonderme } else { Remove-Item -LiteralPath env:AIEKIP_RESPONSE_SEND_TIMEOUT_MS -ErrorAction SilentlyContinue }
    }
    $sunucu = Join-Path $kum 'ofis\sunucu.json'
    $baslatma = [Diagnostics.Stopwatch]::StartNew()
    $son = (Get-Date).AddSeconds(60)
    while (-not (Test-Path -LiteralPath $sunucu) -and (Get-Date) -lt $son) { Start-Sleep -Milliseconds 300 }
    $baslatmaMs = $baslatma.ElapsedMilliseconds
    if (-not (Test-Path -LiteralPath $sunucu)) { throw 'test panel did not start (ofis\ofis.log)' }
    $p = [int](Get-Content -LiteralPath $sunucu -Raw | ConvertFrom-Json).port
    $taban = "http://127.0.0.1:$p"
    $script:Key = ''
    function Invoke-PanelRequest([string]$Path, [string]$Floor = '', [switch]$Poll, $Body = $null) {
        $rq = [Net.HttpWebRequest]::Create("$taban$Path"); $rq.Timeout = 60000; $rq.KeepAlive = $false; $rq.Proxy = $null
        if ($script:Key) { $rq.Headers.Add('X-Ofis-Anahtar', $script:Key) }
        if ($Floor) { $rq.Headers.Add('X-Ofis-Kat', $Floor) }
        if ($Poll) { $rq.Headers.Add('X-Panel-Poll', '1') }
        if ($null -ne $Body) {
            $rq.Method = 'POST'; $b = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Compress -Depth 6))
            $rq.ContentType = 'application/json; charset=utf-8'; $rq.ContentLength = $b.Length
            $s = $rq.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
        }
        try { $y = $rq.GetResponse() } catch [Net.WebException] { $y = $_.Exception.Response; if (-not $y) { throw } }
        try {
            $m = (New-Object IO.StreamReader($y.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd()
            return [pscustomobject]@{ kod = [int]$y.StatusCode; metin = $m; cache = [string]$y.Headers['X-Panel-Cache']; csp = [string]$y.Headers['Content-Security-Policy']; j = $(try { $m | ConvertFrom-Json } catch { $null }) }
        } finally { $y.Close() }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $sayfa = Invoke-PanelRequest '/'
    $sayfaMs = $sw.ElapsedMilliseconds
    $script:Key = [regex]::Match($sayfa.metin, "ANAHTAR\s*=\s*'([^']+)'").Groups[1].Value
    Assert-Check 'panel started, session key read' ($sayfa.kod -eq 200 -and $script:Key.Length -ge 32)

    # ================================================================ C1 / C2 (C11: the first /api/durum is the cold task-list read)
    Write-Host ''; Write-Host 'C1-C2: response cache'
    $sw.Restart()
    $r1 = Invoke-PanelRequest '/api/durum' -Poll
    $soguk = [long]$sw.ElapsedMilliseconds + [long]$sayfaMs
    $r2 = Invoke-PanelRequest '/api/durum' -Poll
    Assert-Check "first poll computes (miss: $($r1.cache)), second poll within the window is a hit ($($r2.cache))" ($r1.kod -eq 200 -and $r1.cache -eq 'miss' -and $r2.kod -eq 200 -and $r2.cache -eq 'hit')
    Assert-Check 'hit body is identical to the computed body' ($r1.metin -ceq $r2.metin)
    $r3 = Invoke-PanelRequest '/api/durum'
    Assert-Check "request without the poll header is computed (miss: $($r3.cache))" ($r3.kod -eq 200 -and $r3.cache -eq 'miss')
    $b1 = Invoke-PanelRequest '/api/bekleyenler' -Poll
    $b2 = Invoke-PanelRequest '/api/bekleyenler' -Poll
    $k1 = Invoke-PanelRequest '/api/katlar' -Poll
    $k2 = Invoke-PanelRequest '/api/katlar' -Poll
    Assert-Check "/api/bekleyenler and /api/katlar: second poll is a hit ($($b2.cache) / $($k2.cache))" ($b1.kod -eq 200 -and $b2.cache -eq 'hit' -and $b1.metin -ceq $b2.metin -and $k1.kod -eq 200 -and $k2.cache -eq 'hit')
    $s1 = Invoke-PanelRequest '/api/sahne' -Poll
    Assert-Check "other endpoints are not cached (no X-Panel-Cache on /api/sahne: '$($s1.cache)')" ($s1.kod -eq 200 -and -not $s1.cache)

    # ================================================================ C11
    Write-Host ''; Write-Host 'C11: cold task-list read with the deployed dictionary (300 tasks x 100 history entries)'
    $perfKart = @($r1.j.gorevler | Where-Object { [string]$_.id -like '6???-perf' })
    Assert-Check "cold /api/durum lists all 300 representative tasks through the boundary ($($perfKart.Count))" ($r1.kod -eq 200 -and $perfKart.Count -eq 300 -and [string]$perfKart[0].asama -ceq 'tamam')
    $sw.Restart(); $sicak = Invoke-PanelRequest '/api/durum'; $sicakMs = $sw.ElapsedMilliseconds
    $isitmaSatiri = ''
    $ofisLog = Join-Path $kum 'ofis\ofis.log'
    if (Test-Path -LiteralPath $ofisLog) { $isitmaSatiri = [string](@(Get-Content -LiteralPath $ofisLog -Encoding UTF8 | Where-Object { $_ -match 'Panel warm-up: \d+ floor\(s\) read, \d+ failed, \d+ ms' }) | Select-Object -Last 1) }
    $isitmaM = [regex]::Match($isitmaSatiri, 'Panel warm-up: (\d+) floor\(s\) read, (\d+) failed, (\d+) ms')
    Write-Host ("  startup-ms={0} (process start to sunucu.json, warm-up {1} ms before the port is bound)" -f $baslatmaMs, $isitmaM.Groups[3].Value)
    Write-Host ("  cold-read-ms={0} (page {1} + first /api/durum {2}); warm computed /api/durum ms={3}" -f $soguk, $sayfaMs, ($soguk - $sayfaMs), $sicakMs)
    Assert-Check "startup warm-up read both test floors through the boundary before the listener started, none failed ($($isitmaM.Groups[1].Value) read, $($isitmaM.Groups[2].Value) failed)" ($isitmaM.Success -and [int]$isitmaM.Groups[1].Value -eq 2 -and [int]$isitmaM.Groups[2].Value -eq 0)
    Assert-Check "cold panel start (first page + first /api/durum, dictionary load included) under 10 s: $soguk ms" ($soguk -lt 10000)
    Assert-Check "warm computed /api/durum under 5 s (records from the stamp cache): $sicakMs ms" ($sicak.kod -eq 200 -and $sicakMs -lt 5000)

    # ================================================================ C3
    Write-Host ''; Write-Host 'C3: freshness after a file change'
    [void](Invoke-PanelRequest '/api/durum' -Poll)
    $d = [IO.File]::ReadAllText($anaTask, $utf8) | ConvertFrom-Json
    $d.baslik = 'Main floor task v2'
    [IO.File]::WriteAllText($anaTask, ($d | ConvertTo-Json -Depth 6), $utf8)
    $r = Invoke-PanelRequest '/api/durum'
    Assert-Check 'plain request sees the changed durum.json at once' ((Test-Contains $r.metin 'Main floor task v2') -and -not (Test-Contains $r.metin 'Main floor task v1'))
    Start-Sleep -Milliseconds 2000
    $r = Invoke-PanelRequest '/api/durum' -Poll
    Assert-Check "poll 2 s after the change sees it ($($r.cache))" ((Test-Contains $r.metin 'Main floor task v2') -and -not (Test-Contains $r.metin 'Main floor task v1'))

    # ================================================================ C4
    Write-Host ''; Write-Host 'C4: per-floor separation'
    $ra = Invoke-PanelRequest '/api/durum' 'ana' -Poll
    $rb = Invoke-PanelRequest '/api/durum' 'test-kat' -Poll
    $ra2 = Invoke-PanelRequest '/api/durum' 'ana' -Poll
    $rb2 = Invoke-PanelRequest '/api/durum' 'test-kat' -Poll
    $idA = @($ra2.j.gorevler | ForEach-Object { [string]$_.id }); $idB = @($rb2.j.gorevler | ForEach-Object { [string]$_.id })
    Assert-Check 'ana status: own tasks only (cached or not)' ($idA -contains '9801-ana-test' -and $idA -notcontains '9802-floor-b-test' -and -not (Test-Contains $ra.metin '9802-floor-b-test') -and [string]$ra2.j.kat.id -eq 'ana') ($idA -join ',')
    Assert-Check 'test-kat status: own tasks only (cached or not)' ($idB -contains '9802-floor-b-test' -and $idB -notcontains '9801-ana-test' -and -not (Test-Contains $rb.metin '9801-ana-test') -and [string]$rb2.j.kat.id -eq 'test-kat') ($idB -join ',')
    $pa = Invoke-PanelRequest '/api/bekleyenler' 'ana' -Poll
    $pb = Invoke-PanelRequest '/api/bekleyenler' 'test-kat' -Poll
    $pa2 = Invoke-PanelRequest '/api/bekleyenler' 'ana' -Poll
    Assert-Check 'bekleyenler: each floor gets only its own cards' (-not (Test-Contains $pa2.metin 'Floor B question') -and (Test-Contains $pa2.metin 'Main question') -and (Test-Contains $pb.metin 'Floor B question') -and -not (Test-Contains $pb.metin 'Main question') -and [int]$pa.j.toplam_bina -eq 2) "$($pa.j.sayi)/$($pb.j.sayi)/$($pa.j.toplam_bina)"

    # ================================================================ C5
    Write-Host ''; Write-Host 'C5: half-written file'
    $saglam = [IO.File]::ReadAllText($anaTask, $utf8)
    [IO.File]::WriteAllText($anaTask, '{ "id": "9801-ana-test", "baslik": ', $utf8)
    $r = Invoke-PanelRequest '/api/durum'
    $m = Invoke-PanelRequest '/manifest.webmanifest'
    Assert-Check "listener keeps serving with a half-written durum.json (status $($r.kod), manifest $($m.kod))" ($r.kod -eq 200 -and $m.kod -eq 200)
    [IO.File]::WriteAllText($anaTask, $saglam.Replace('Main floor task v2', 'Main floor task v3'), $utf8)
    Start-Sleep -Milliseconds 1700
    $r = Invoke-PanelRequest '/api/durum' -Poll
    Assert-Check 'after the file is fixed the next poll returns the correct data (error was not cached)' ($r.kod -eq 200 -and (Test-Contains $r.metin 'Main floor task v3'))

    # ================================================================ C12 (#0293)
    Write-Host ''; Write-Host 'C12: dictionary removed, corrupted and restored while the caches are warm (#0293)'
    $verGk = Join-Path (Join-Path $kum 'gorevler') '9809-versioned'; New-Item -ItemType Directory -Force $verGk | Out-Null
    [IO.File]::WriteAllText((Join-Path $verGk 'gorev.md'), "# 9809-versioned`n", $utf8)
    [IO.File]::WriteAllText((Join-Path $verGk 'durum.json'), '{"schemaVersion":2,"id":"9809-versioned","title":"Versioned task","project":"test","stage":"plan","round":1,"history":[]}', $utf8)
    $szDosya = Join-Path $szHedef '02-sozluk.json'; $szBayt = [IO.File]::ReadAllBytes($szDosya)
    $idler = { param($R) @($R.j.gorevler | ForEach-Object { [string]$_.id }) }
    $v1 = Invoke-PanelRequest '/api/durum'; $v2 = Invoke-PanelRequest '/api/durum'
    Assert-Check 'versioned task record is listed through the boundary (cold and warm)' ((& $idler $v1) -contains '9809-versioned' -and (& $idler $v2) -contains '9809-versioned')
    [IO.File]::Delete($szDosya)
    $m1 = Invoke-PanelRequest '/api/durum'; $m2 = Invoke-PanelRequest '/api/durum'
    Assert-Check "missing dictionary with warm caches: versioned record fails closed, unversioned records read as stored (status $($m1.kod)/$($m2.kod))" ($m1.kod -eq 200 -and (& $idler $m1) -notcontains '9809-versioned' -and (& $idler $m1) -contains '9801-ana-test' -and (& $idler $m2) -notcontains '9809-versioned' -and ((& $idler $m1) -join ',') -ceq ((& $idler $m2) -join ','))
    [IO.File]::WriteAllText($szDosya, '{ "surum": ', $utf8)
    $u1 = Invoke-PanelRequest '/api/durum'; $mf = Invoke-PanelRequest '/manifest.webmanifest'
    Assert-Check "unreadable dictionary: no record served from the warm caches, listener keeps serving (status $($u1.kod), manifest $($mf.kod))" ($u1.kod -ne 0 -and $mf.kod -eq 200 -and -not (Test-Contains $u1.metin '9809-versioned') -and -not (Test-Contains $u1.metin '9801-ana-test'))
    [IO.File]::WriteAllBytes($szDosya, $szBayt)
    $f1 = Invoke-PanelRequest '/api/durum'
    Assert-Check 'restored dictionary: the next response lists the versioned record again (error was not cached)' ($f1.kod -eq 200 -and (& $idler $f1) -contains '9809-versioned' -and (& $idler $f1) -contains '9801-ana-test')
    # the extra task is removed again so the role checks below (C9) see the same task set as before
    Remove-Item -LiteralPath $verGk -Recurse -Force

    # ================================================================ C7
    Write-Host ''; Write-Host 'C7: POST clears the cache'
    [void](Invoke-PanelRequest '/api/durum' -Poll)
    $h = Invoke-PanelRequest '/api/durum' -Poll
    $post = Invoke-PanelRequest '/api/yok' '' -Body @{ x = 1 }
    $after = Invoke-PanelRequest '/api/durum' -Poll
    Assert-Check "hit before ($($h.cache)), POST answered ($($post.kod)), next poll is a miss ($($after.cache))" ($h.cache -eq 'hit' -and $post.kod -eq 404 -and $after.cache -eq 'miss')

    # ================================================================ C8
    Write-Host ''; Write-Host 'C8: fresh nonce per HTML response'
    $n = @()
    foreach ($yol in '/', '/', '/kat/ana/', '/kat/ana/') { $x = Invoke-PanelRequest $yol; $n += [regex]::Match($x.csp, "nonce-([0-9a-f]+)").Groups[1].Value }
    Assert-Check 'four HTML responses, four different nonces, each nonce present in its page' (@($n | Where-Object { $_ }).Count -eq 4 -and @($n | Sort-Object -Unique).Count -eq 4) ($n -join ' ')

    # ================================================================ C9
    Write-Host ''; Write-Host 'C9: status roles and task cards'
    $r = Invoke-PanelRequest '/api/durum'
    $rol = @{}; foreach ($x in @($r.j.roller)) { $rol[[string]$x.anahtar] = $x }
    Assert-Check 'lider: waits for the user answer (soru, task 9803)' ($rol['lider'] -and $rol['lider'].faaliyet -eq 'soru' -and [string]$rol['lider'].gorev.id -eq '9803-question')
    Assert-Check 'gelistirici: waits for the retry (bekliyor, task 9804)' ($rol['gelistirici'] -and $rol['gelistirici'].faaliyet -eq 'bekliyor' -and [string]$rol['gelistirici'].gorev.id -eq '9804-retry' -and [string]$rol['gelistirici'].not -match '\d\d:\d\d')
    Assert-Check 'denetci: waits for help (bekliyor, task 9805)' ($rol['denetci'] -and $rol['denetci'].faaliyet -eq 'bekliyor' -and [string]$rol['denetci'].gorev.id -eq '9805-help' -and (Test-Contains ([string]$rol['denetci'].not) 'run tests'))
    Assert-Check 'gelistirici: last used tool is from the most recently updated task' ([string]$rol['gelistirici'].son_kullanilan -eq 'claude/test-model') ([string]$rol['gelistirici'].son_kullanilan)
    Assert-Check 'tester: idle' ($rol['tester'] -and $rol['tester'].faaliyet -eq 'bosta')
    $kart = @($r.j.gorevler | Where-Object { $_.id -eq '9805-help' })[0]
    Assert-Check 'task card: sahip from yardim_isteyen, donus_asama, isleniyor false' ($kart -and [string]$kart.sahip -eq 'denetci' -and [string]$kart.donus_asama -eq 'denetim' -and $kart.isleniyor -eq $false -and $kart.aktif -eq $false)
    $kart = @($r.j.gorevler | Where-Object { $_.id -eq '9803-question' })[0]
    Assert-Check 'task card: question card label equals its stage name when not processing' ($kart -and [string]$kart.durum_etiketi -ceq [string]$kart.asama_adi -and $kart.isleniyor -eq $false)
    $r2 = Invoke-PanelRequest '/api/durum'
    Assert-Check 'two computed responses list the same task cards (per-task card cache is stable)' ((@($r.j.gorevler) | ConvertTo-Json -Depth 8 -Compress) -ceq (@($r2.j.gorevler) | ConvertTo-Json -Depth 8 -Compress))

    # ================================================================ C10
    Write-Host ''; Write-Host 'C10: /api/kullanim cache (usage files, task list, floor, POST)'
    $kulKlasor = Join-Path $kum 'durum\kullanim'; New-Item -ItemType Directory -Force $kulKlasor | Out-Null
    $kulDosya = Join-Path $kulKlasor ('kullanim-{0}.jsonl' -f (Get-Date).ToString('yyyyMM'))
    $kayit = { param([int]$n) ([ordered]@{ zaman = (Get-Date).AddMinutes(-$n).ToString('o'); rol = 'gelistirici'; arac = 'claude'; model = 'test-model'; toplam = 100; basarili = $true; gorev = '9806-used'; etiket = 'gelistirme' } | ConvertTo-Json -Compress) + "`n" }
    [IO.File]::AppendAllText($kulDosya, (& $kayit 5), $utf8)
    $u1 = Invoke-PanelRequest '/api/kullanim?gun=7' -Poll
    $u2 = Invoke-PanelRequest '/api/kullanim?gun=7' -Poll
    Assert-Check "usage: first poll computes ($($u1.cache)), second poll is a hit ($($u2.cache)) with the same body" ($u1.kod -eq 200 -and $u1.cache -eq 'miss' -and $u2.cache -eq 'hit' -and $u1.metin -ceq $u2.metin -and [int]$u1.j.ozet.cagri -ge 1) "calls $($u1.j.ozet.cagri)"
    $u3 = Invoke-PanelRequest '/api/kullanim?gun=7'
    Assert-Check "usage: request without the poll header is computed ($($u3.cache))" ($u3.kod -eq 200 -and $u3.cache -eq 'miss')
    [IO.File]::AppendAllText($kulDosya, (& $kayit 1), $utf8)
    $u4 = Invoke-PanelRequest '/api/kullanim?gun=7' -Poll
    Assert-Check "usage: a new usage record invalidates the cache at once ($($u4.cache), calls $($u4.j.ozet.cagri))" ($u4.cache -eq 'miss' -and [int]$u4.j.ozet.cagri -eq [int]$u1.j.ozet.cagri + 1)
    [void](New-TestTask $kum '9808-new-task' @{ baslik = 'Usage task change' })
    $u5 = Invoke-PanelRequest '/api/kullanim?gun=7' -Poll
    Assert-Check "usage: a changed task list invalidates the cache ($($u5.cache))" ($u5.cache -eq 'miss')
    $u6 = Invoke-PanelRequest '/api/kullanim?gun=1' -Poll
    $ub = Invoke-PanelRequest '/api/kullanim?gun=7' 'test-kat' -Poll
    Assert-Check "usage: other period ($($u6.cache)) and other floor ($($ub.cache)) are separate entries; floor B does not see main floor usage" ($u6.cache -eq 'miss' -and $ub.kod -eq 200 -and $ub.cache -eq 'miss' -and [int]$ub.j.ozet.cagri -eq 0) "B calls $($ub.j.ozet.cagri)"
    [void](Invoke-PanelRequest '/api/kullanim?gun=7' -Poll)
    [void](Invoke-PanelRequest '/api/yok' '' -Body @{ x = 1 })
    $u7 = Invoke-PanelRequest '/api/kullanim?gun=7' -Poll
    Assert-Check "usage: POST clears the usage cache ($($u7.cache))" ($u7.cache -eq 'miss')

    # ================================================================ C15 (#0297) measurement of the polled endpoints
    Write-Host ''; Write-Host 'C15: polled endpoints, 20 calls each on the warm panel (median / p95 ms)'
    $olc = { param([long[]]$L) $s = @($L | Sort-Object); [pscustomobject]@{ med = $s[[int][Math]::Floor(($s.Count - 1) / 2)]; p95 = $s[[int][Math]::Ceiling(0.95 * $s.Count) - 1] } }
    $perfHata = 0
    foreach ($uc in '/api/durum', '/api/bekleyenler', '/api/katlar', '/api/sahne', '/api/kullanim?gun=7') {
        $hesap = New-Object Collections.Generic.List[long]; $yokla = New-Object Collections.Generic.List[long]
        for ($i = 0; $i -lt 20; $i++) {
            $sw.Restart(); $x = Invoke-PanelRequest $uc; $hesap.Add($sw.ElapsedMilliseconds); if ($x.kod -ne 200) { $perfHata++ }
            $sw.Restart(); $x = Invoke-PanelRequest $uc -Poll; $yokla.Add($sw.ElapsedMilliseconds); if ($x.kod -ne 200) { $perfHata++ }
        }
        $h = & $olc $hesap.ToArray(); $y = & $olc $yokla.ToArray()
        Write-Host ("  perf {0} computed median={1} p95={2} poll median={3} p95={4}" -f $uc, $h.med, $h.p95, $y.med, $y.p95)
    }
    Assert-Check "every measured call answered 200 ($perfHata non-200)" ($perfHata -eq 0)

    # ================================================================ C14 (#0297) settings masking in /api/kaynak
    Write-Host ''; Write-Host 'C14: /api/kaynak masks secret settings values in any letter case'
    $ayYol = Join-Path $kum 'ayarlar.json'; $ayEski = [IO.File]::ReadAllText($ayYol, $utf8)
    $ayYeni = $ayEski.TrimEnd().TrimEnd('}') + ', "zz_mask_test": { "Password": "Pw1sahte", "SMTP_PAROLA": "Pw2sahte", "ApiKey": "Pw3sahte", "access_token": "Pw4\"sahte", "Ntfy_Konu": "Pw5sahte", "token_limit": 7, "gorunen": "acik-deger" } }'
    [IO.File]::WriteAllText($ayYol, $ayYeni, $utf8)
    $ky = Invoke-PanelRequest '/api/kaynak?yol=ayarlar.json'
    [IO.File]::WriteAllText($ayYol, $ayEski, $utf8)
    $sizan = @('Pw1sahte', 'Pw2sahte', 'Pw3sahte', 'sahte"', 'Pw5sahte') | Where-Object { Test-Contains $ky.metin $_ }
    Assert-Check "mixed-case and compound secret keys are masked, an escaped quote does not end the mask ($(@($sizan).Count) leaked)" ($ky.kod -eq 200 -and @($sizan).Count -eq 0 -and (Test-Contains $ky.metin '"Password": "***"'))
    Assert-Check 'ordinary values and numbers are still shown' ((Test-Contains $ky.metin 'acik-deger') -and (Test-Contains $ky.metin '"token_limit": 7'))

    # ================================================================ C13 (#0297) backpressure: a client that never reads a large preview
    Write-Host ''; Write-Host 'C13: a stalled reader on a large preview does not block other requests'
    $kat = Invoke-PanelRequest '/kat/ana/'
    $onKey = [regex]::Match($kat.metin, "ONIZLEME\s*=\s*'([0-9a-f]{32,64})'").Groups[1].Value
    $calis = Join-Path $kum 'calisma\9801-ana-test'; New-Item -ItemType Directory -Force $calis | Out-Null
    $buyuk = Join-Path $calis 'buyuk.bin'
    $fsB = [IO.File]::Create($buyuk); try { $fsB.SetLength(30MB) } finally { $fsB.Dispose() }
    $kucuk = Join-Path $calis 'kucuk.txt'; [IO.File]::WriteAllText($kucuk, 'onizleme-tamam', $utf8)
    $ok = Invoke-PanelRequest "/onizle/$onKey/9801-ana-test/kucuk.txt"
    Assert-Check "preview key read and a small preview works ($($ok.kod))" ($onKey.Length -ge 32 -and $ok.kod -eq 200 -and $ok.metin -ceq 'onizleme-tamam')
    $tc = New-Object Net.Sockets.TcpClient
    $tc.ReceiveBufferSize = 4096
    $tc.Connect('127.0.0.1', $p)
    $ns = $tc.GetStream()
    $istekB = [Text.Encoding]::ASCII.GetBytes("GET /onizle/$onKey/9801-ana-test/buyuk.bin HTTP/1.1`r`nHost: 127.0.0.1:$p`r`nConnection: close`r`n`r`n")
    $ns.Write($istekB, 0, $istekB.Length); $ns.Flush()
    Start-Sleep -Milliseconds 800     # the panel picks the stalled request up first and starts writing 30 MB that nobody reads
    $sw.Restart(); $ikinciKod = 0
    try {
        $rq = [Net.HttpWebRequest]::Create("$taban/api/durum"); $rq.Timeout = 20000; $rq.ReadWriteTimeout = 20000; $rq.KeepAlive = $false; $rq.Proxy = $null
        $rq.Headers.Add('X-Ofis-Anahtar', $script:Key)
        $yy = $rq.GetResponse(); $ikinciKod = [int]$yy.StatusCode; $yy.Close()
    } catch { $ikinciKod = -1 }
    $ikinciMs = $sw.ElapsedMilliseconds
    Write-Host ("  concurrent /api/durum during the stalled preview: status {0}, {1} ms" -f $ikinciKod, $ikinciMs)
    Assert-Check "another request is answered within 15 s while a client stalls on a 30 MB preview ($ikinciKod, $ikinciMs ms)" ($ikinciKod -eq 200 -and $ikinciMs -lt 15000)
    # the stalled connection is dropped by the panel: draining it now ends before the full body arrives (closed or reset)
    $alinan = [long]0; $tamp = New-Object byte[] 65536; $ns.ReadTimeout = 5000
    try { while ($true) { $n = $ns.Read($tamp, 0, $tamp.Length); if ($n -le 0) { break }; $alinan += $n } } catch {}
    try { $tc.Close() } catch {}
    Assert-Check "the stalled connection was cut before the whole body ($alinan of $(30MB) bytes)" ($alinan -lt 30MB)
    Remove-Item -LiteralPath $buyuk -Force -ErrorAction SilentlyContinue

    # ================================================================ C6 (read last, after all requests above)
    Write-Host ''; Write-Host 'C6: slow-request log'
    [void](Invoke-PanelRequest '/api/durum?anahtar=SECRET123&x=1')
    [void](Invoke-PanelRequest '/kat/test-kat/')
    Start-Sleep -Milliseconds 300
    $log = Join-Path $kum 'ofis\panel-slow-requests.log'
    $metin = ''; if (Test-Path -LiteralPath $log) { $metin = [IO.File]::ReadAllText($log, $utf8) }
    $satirlar = @($metin -split "`r?`n" | Where-Object { $_ })
    Assert-Check "log exists next to ofis.log with lines ($($satirlar.Count))" ($satirlar.Count -gt 5)
    $bicim = @($satirlar | Where-Object { $_ -notmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}[+-]\d\d:\d\d (GET|POST) /[A-Za-z0-9/._{}-]* \d+ms$' })
    Assert-Check 'every line is: timestamp method path duration' ($bicim.Count -eq 0) (($bicim | Select-Object -First 2) -join ' | ')
    Assert-Check 'the slow /api/durum call is logged by path' (@($satirlar | Where-Object { $_ -match ' GET /api/durum \d+ms$' }).Count -gt 0)
    Assert-Check 'no query string, key, session key, address or floor id in the log' (-not (Test-Contains $metin 'SECRET123') -and -not (Test-Contains $metin '?') -and -not (Test-Contains $metin $script:Key) -and -not (Test-Contains $metin '127.0.0.1') -and -not (Test-Contains $metin 'test-kat') -and (Test-Contains $metin '/kat/{floor}/'))
} catch {
    $script:Failed++; $script:Total++
    Write-Host "  [KALDI] unexpected error: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')"
} finally {
    $plog = Join-Path $kum 'ofis\ofis.log'
    if ($script:Failed -and (Test-Path -LiteralPath $plog)) {
        Write-Host ''; Write-Host 'Test panel errors (last 10):'
        @(Get-Content -LiteralPath $plog -Encoding UTF8 | Where-Object { $_ -match '\[HATA\]|\[UYARI\]' } | Select-Object -Last 10) | ForEach-Object { Write-Host "    $_" }
    }
    if ($surec) { try { Stop-Process -Id $surec.Id -Force -ErrorAction SilentlyContinue } catch {} }
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($ust) } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch {} }
    Start-Sleep -Milliseconds 500
    if (-not $Koru) { Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Result: $($script:Total - $script:Failed)/$($script:Total) checks passed"
if ($script:Failed -or $script:Total -eq 0) { exit 1 }
