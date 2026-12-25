<#
loop-speed.test.ps1 - the main loop keeps job records in memory (ortak.ps1 > Gorevleri-Listele) and everything that depends on it:
  A  the list equals a plain read of every record (old format, new format, .bak, broken file, changed, deleted and new jobs)
  B  a failed save forgets the record; a closed job from the list is never changed by the loop without a fresh read
  C  after every loop function that uses the list, the kept list still equals a plain read, and the function did its work
  D  report page and status table look up each stage name once and show the same text
  E  the idle wait ends at the earliest retry time, and a changed job still ends it
  F  processor cores from ayarlar.json > office_processors.mask, inherited by started programs
  G  office calls of Claude start without the owner's connectors and start-up hooks
  H  the panel's usage summary skips old jobs and gives the same numbers
Offline: sandbox under %TEMP%, a fake claude, no agent, no network, no live file.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\loop-speed.test.ps1 [-Kaynak <code folder>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$script:Toplam = 0; $script:Kalan = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $script:Toplam++
    $e = 'GEÇTİ'; if (-not $Ok) { $e = 'KALDI'; $script:Kalan++ }
    $d = ''; if ($Detail -and -not $Ok) { $d = ' (' + $Detail.Substring(0, [Math]::Min(300, $Detail.Length)) + ')' }
    Write-Host ('  [{0}] {1}{2}' -f $e, $Name, $d)
}
$u8 = New-Object Text.UTF8Encoding $false
$kum = Join-Path $env:TEMP ('ai-ekip-loop-speed-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$katEnv = $env:AIEKIP_KAT; Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue
$code = 1
try {
    Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
    foreach ($d in @('istemler', 'lang', 'ofis')) { Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak $d) -Destination $kum }
    New-Item -ItemType Directory -Force (Join-Path $kum 'programlar\ingilizce-gecis\plan') | Out-Null
    Copy-Item -Path (Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk*.json') -Destination (Join-Path $kum 'programlar\ingilizce-gecis\plan')
    $yaz = { param($rel, $metin) $y = Join-Path $kum $rel; New-Item -ItemType Directory -Force (Split-Path -Parent $y) | Out-Null; [IO.File]::WriteAllText($y, $metin, $u8) }
    & $yaz 'katlar.json' '{ "surum": 1, "katlar": [ { "id": "ana", "ad": "Ana", "tur": "ekip", "kok": "" } ] }'
    & $yaz 'projeler.json' '{ "projeler": [] }'
    & $yaz 'kadro.json' '{ "uyeler": [ { "anahtar": "lider", "ad": "Engineering Manager" }, { "anahtar": "gelistirici", "ad": "Full-Stack Developer" }, { "anahtar": "tester", "ad": "QA Engineer" } ] }'
    # Fake claude: writes its arguments down and answers with one result line
    & $yaz 'fake-claude.cmd' ((@('@echo off', '>> "%~dp0claude-args.log" echo ARG=%*', 'type "%~dp0claude-answer.txt"', 'exit /b 0') -join "`r`n") + "`r`n")
    & $yaz 'claude-answer.txt' ('{"type":"result","subtype":"success","is_error":false,"result":"KARAR: ONAY","usage":{"input_tokens":1,"output_tokens":1}}' + "`n")
    $settings = {
        param([string]$Extra = '', [string]$Claude = '')
        & $yaz 'ayarlar.json' ('{ "language": "en", "surum": 1, "dongu": { "bos_bekleme_sn": 300, "adim_arasi_sn": 2, "hata_bekleme_dk": 10, "max_adim_denemesi": 4, "bekci_dk": 12, "calisma_saatleri": "00:00-24:00" },' +
            '"claude": { "exe": "' + (Join-Path $kum 'fake-claude.cmd').Replace('\', '\\') + '"' + $Claude + ' }, "bildirim": { "masaustu": false, "ozet_saatleri": [] }, "gunluk_sinir": { "claude": 0, "codex": 0, "gemini": 0 },' +
            '"zaman_asimi_dk": { "claude": 2, "codex": 2, "gemini": 2 }, "sorun_giderici": { "etkin": true }, "gorev": { "max_tur": 3 }, "yonetim": { "etkin": false },' +
            '"roller": { "lider": [ { "arac": "claude", "model": "fake" } ], "gelistirici": [ { "arac": "claude", "model": "fake" } ], "sorun-giderici": [ { "arac": "claude", "model": "fake" } ] }' + $Extra + ' }')
    }
    & $settings
    . (Join-Path $kum 'ortak.ps1')
    . (Join-Path $kum 'rapor.ps1')
    . (Join-Path $kum 'ekip.ps1')
    Ayarlari-Yukle
    if ($script:Kok -ne $kum) { throw "wrong root: $($script:Kok)" }
    function Bildir { }

    # The plain read: the function as it was before the memory
    function Plain-List {
        $liste = @()
        foreach ($d in (Get-ChildItem -LiteralPath $YolGorev -Directory -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $g = Json-Oku (Join-Path $d.FullName 'durum.json')
            if ($g -and $g.PSObject.Properties['schemaVersion'] -and (Get-Command ConvertTo-LegacyRecord -ErrorAction SilentlyContinue)) { $g = ConvertTo-LegacyRecord $g 'task' }
            if ($g) { $liste += $g }
        }
        return $liste
    }
    $flat = { param($l) (@($l) | ForEach-Object { $_ | ConvertTo-Json -Depth 12 -Compress }) -join "`n" }
    $path = { param([string]$Id) Join-Path (Join-Path $YolGorev $Id) 'durum.json' }
    $age = { param([string]$Id, [int]$Minutes = 60) [IO.File]::SetLastWriteTimeUtc((& $path $Id), [DateTime]::UtcNow.AddMinutes(-$Minutes)) }
    $record = {
        param([string]$Id, [string]$Stage, [hashtable]$More = @{})
        $r = [ordered]@{
            id = $Id; baslik = "İş ğüşıöç $Id"; tip = 'yazilim'; proje = 'deneme'; oncelik = 2; asama = $Stage; tur = 1; max_tur = 3; deneme = 0; dogrulama = @()
            guncelleme = (Get-Date).AddHours(-2).ToString('o'); sonraki_deneme = $null; son_hata = ''; ozet = 'özet "tırnak" \ ters bölü'; puan = 2.5; bayrak = $true
            birlikte = @([pscustomobject]@{ rol = 'tester'; zaman = (Get-Date).AddHours(-3).ToString('o') })
            gecmis = @([pscustomobject]@{ zaman = (Get-Date).AddHours(-3).ToString('o'); asama = 'yeni'; tur = 1; olay = 'başladı'; ayrinti = "satır`niki" }, [pscustomobject]@{ zaman = (Get-Date).AddHours(-2).ToString('o'); asama = $Stage; tur = 1; olay = 'sürüyor'; ayrinti = '' })
        }
        foreach ($k in $More.Keys) { $r[$k] = $More[$k] }
        & $yaz "gorevler\$Id\durum.json" ([pscustomobject]$r | ConvertTo-Json -Depth 10)
        if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $YolGorev $Id) 'gorev.md'))) { & $yaz "gorevler\$Id\gorev.md" "# $Id`n" }
    }
    $canonical = {
        param([string]$Id)
        $c = ConvertTo-CanonicalRecord (Json-Oku (& $path $Id)) 'task'
        if (-not $c.writable) { throw "record $Id could not be converted" }
        & $yaz "gorevler\$Id\durum.json" ($c.record | ConvertTo-Json -Depth 12)
    }

    Write-Host 'A: the list equals a plain read'
    foreach ($x in @(@('9001-kapali', 'tamam'), @('9002-acik', 'gelistirme'), @('9003-iptal', 'iptal'), @('9004-yeni', 'yeni'), @('9005-v2-kapali', 'tamam'), @('9006-v2-acik', 'plan'), @('9007-yalniz-bak', 'tamam'), @('9008-bozuk', 'test'))) { & $record $x[0] $x[1] }
    & $canonical '9005-v2-kapali'; & $canonical '9006-v2-acik'
    Move-Item -LiteralPath (& $path '9007-yalniz-bak') ((& $path '9007-yalniz-bak') + '.bak')
    Copy-Item -LiteralPath (& $path '9008-bozuk') ((& $path '9008-bozuk') + '.bak'); & $yaz 'gorevler\9008-bozuk\durum.json' '{ "id": "9008-bozuk", '
    New-Item -ItemType Directory -Force (Join-Path $YolGorev '9009-bos') | Out-Null
    foreach ($x in @('9001-kapali', '9002-acik', '9003-iptal', '9004-yeni', '9005-v2-kapali', '9006-v2-acik', '9008-bozuk')) { & $age $x }
    $expected = & $flat (Plain-List)
    $l1 = @(Gorevleri-Listele); $l2 = @(Gorevleri-Listele)
    Check 'eight records, in folder order' ($l1.Count -eq 8 -and (($l1 | ForEach-Object { $_.id }) -join ',') -ceq '9001-kapali,9002-acik,9003-iptal,9004-yeni,9005-v2-kapali,9006-v2-acik,9007-yalniz-bak,9008-bozuk') (($l1 | ForEach-Object { $_.id }) -join ',')
    Check 'first call: same content as a plain read' ((& $flat $l1) -ceq $expected)
    Check 'second call (from memory): same content' ((& $flat $l2) -ceq $expected)
    Check 'a new-format record reaches the loop in the old form' ([string]$l2[4].asama -ceq 'tamam' -and [string]$l2[5].asama -ceq 'plan' -and -not $l2[5].PSObject.Properties['schemaVersion'])
    $locked = [IO.File]::Open((& $path '9001-kapali'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
    $l3 = @(); $fault = ''; try { $l3 = @(Gorevleri-Listele) } catch { $fault = $_.Exception.Message } finally { $locked.Dispose() }
    Check 'an unchanged closed record is not read again (its file was locked)' ($l3.Count -eq 8 -and -not $fault) $fault
    Check 'a closed record is one shared object' ([object]::ReferenceEquals($l2[0], $l3[0]))
    ($l3 | Where-Object { $_.id -eq '9002-acik' }).asama = 'bozuldu'; Ayarla ($l3 | Where-Object { $_.id -eq '9006-v2-acik' }) 'ek' 1
    ($l3 | Where-Object { $_.id -eq '9002-acik' }).gecmis[0].olay = 'bozuldu'
    Check 'an open record is the caller''s own copy (old and new format)' ((& $flat @(Gorevleri-Listele)) -ceq $expected)
    & $record '9001-kapali' 'gelistirme' @{ ozet = 'yeniden açıldı' }; & $age '9001-kapali' 30
    Check 'a changed file is read again' ([string](@(Gorevleri-Listele)[0]).asama -ceq 'gelistirme' -and (& $flat @(Gorevleri-Listele)) -ceq (& $flat (Plain-List)))
    & $record '9001-kapali' 'tamam' @{ ozet = 'AAAA' }; $t = [IO.File]::GetLastWriteTimeUtc((& $path '9001-kapali')); $n = (New-Object IO.FileInfo (& $path '9001-kapali')).Length
    $a = [string](@(Gorevleri-Listele)[0]).ozet
    [IO.File]::WriteAllText((& $path '9001-kapali'), [IO.File]::ReadAllText((& $path '9001-kapali')).Replace('AAAA', 'BBBB'), $u8); [IO.File]::SetLastWriteTimeUtc((& $path '9001-kapali'), $t)
    $b = [string](@(Gorevleri-Listele)[0]).ozet
    Check 'two quick writes with the same time and size: the second one is seen' ($a -ceq 'AAAA' -and $b -ceq 'BBBB' -and (New-Object IO.FileInfo (& $path '9001-kapali')).Length -eq $n) "$a $b"
    & $age '9001-kapali' 40; $a = [string](@(Gorevleri-Listele)[0]).ozet
    [IO.File]::WriteAllText((& $path '9001-kapali'), [IO.File]::ReadAllText((& $path '9001-kapali')).Replace('BBBB', 'CCCC'), $u8); & $age '9001-kapali' 39
    Check 'a change that keeps the size is seen by its time' ($a -ceq 'BBBB' -and [string](@(Gorevleri-Listele)[0]).ozet -ceq 'CCCC') "$a $([string](@(Gorevleri-Listele)[0]).ozet)"
    $bak = (& $path '9008-bozuk') + '.bak'; [IO.File]::WriteAllText($bak, [IO.File]::ReadAllText($bak).Replace('"test"', '"plan"'), $u8)
    Check 'a changed .bak of a broken record is seen' ([string](@(Gorevleri-Listele) | Where-Object { $_.id -eq '9008-bozuk' }).asama -ceq 'plan' -and (& $flat @(Gorevleri-Listele)) -ceq (& $flat (Plain-List)))
    & $record '9008-bozuk' 'denetim' @{ ozet = 'onarıldı' }; & $age '9008-bozuk'
    Check 'a record that came from its .bak is not kept' ([string](@(Gorevleri-Listele) | Where-Object { $_.id -eq '9008-bozuk' }).asama -ceq 'denetim')
    [IO.Directory]::Delete((Join-Path $YolGorev '9003-iptal'), $true); & $record '9000-ilk' 'yeni'; & $age '9000-ilk'
    $ids = (@(Gorevleri-Listele) | ForEach-Object { $_.id }) -join ','
    Check 'a deleted job is gone and a new one is in its place' ($ids -ceq '9000-ilk,9001-kapali,9002-acik,9004-yeni,9005-v2-kapali,9006-v2-acik,9007-yalniz-bak,9008-bozuk') $ids
    $o1 = @(Gorevleri-Listele) | Where-Object { $_.id -eq '9005-v2-kapali' }
    $dict = Join-Path $kum 'programlar\ingilizce-gecis\plan\02-sozluk.json'; [IO.File]::SetLastWriteTimeUtc($dict, [DateTime]::UtcNow.AddMinutes(-7))
    $o2 = @(Gorevleri-Listele) | Where-Object { $_.id -eq '9005-v2-kapali' }; $o3 = @(Gorevleri-Listele) | Where-Object { $_.id -eq '9005-v2-kapali' }
    Check 'a new dictionary file converts new-format records again, once' (-not [object]::ReferenceEquals($o1, $o2) -and [object]::ReferenceEquals($o2, $o3) -and (& $flat $o1) -ceq (& $flat $o2))
    # New format: deep fields survive in the kept copy, and a record that could not be converted for a moment is not kept
    $deep = [pscustomobject]@{ x = 'end' }; foreach ($i in 1..12) { $deep = [pscustomobject]@{ x = $deep } }
    & $record '9006-v2-acik' 'plan' @{ ek_alan = 1 }; & $canonical '9006-v2-acik'; $j = Json-Oku (& $path '9006-v2-acik'); $j | Add-Member -NotePropertyName deepField -NotePropertyValue $deep; & $yaz 'gorevler\9006-v2-acik\durum.json' ($j | ConvertTo-Json -Depth 40); & $age '9006-v2-acik'
    $end = { param($l) $o = ($l | Where-Object { $_.id -eq '9006-v2-acik' }).deepField; foreach ($i in 1..12) { $o = $o.x }; [string]$o.x }
    $d1 = & $end @(Gorevleri-Listele); $d2 = & $end @(Gorevleri-Listele)
    Check 'a field 13 levels deep is the same in the first and the kept copy' ($d1 -ceq 'end' -and $d2 -ceq 'end') "$d1 / $d2"
    & $age '9006-v2-acik' 61; $keepDict = ${function:Get-RecordDictionary}; $script:dictCalls = 0
    ${function:Get-RecordDictionary} = { $script:dictCalls++; if ($script:dictCalls -eq 1) { throw 'dictionary is being replaced' }; & $keepDict @args }
    try { [void]@(Gorevleri-Listele) } finally { ${function:Get-RecordDictionary} = $keepDict }
    Check 'a record that could not be converted for a moment is read again' ([string](@(Gorevleri-Listele) | Where-Object { $_.id -eq '9006-v2-acik' }).asama -ceq 'plan')
    & $record '9006-v2-acik' 'plan'; & $canonical '9006-v2-acik'; & $age '9006-v2-acik'
    $script:YolGorev = Join-Path $kum 'yok'; $none = @(Gorevleri-Listele).Count; $script:YolGorev = Join-Path $kum 'gorevler'
    Check 'no job folder: empty list' ($none -eq 0)

    Write-Host 'B: a change that did not reach the disk is never handed out'
    & $age '9001-kapali' 45
    $g = @(Gorevleri-Listele)[1]; $before = & $flat (Plain-List)
    Check 'the job is closed and in memory' ($g.id -ceq '9001-kapali' -and $g.asama -ceq 'tamam' -and [object]::ReferenceEquals($g, @(Gorevleri-Listele)[1]))
    $keepLock = ${function:Enter-TaskRecordLock}
    ${function:Enter-TaskRecordLock} = { param([string]$Yol, [int]$ZamanAsimiMs = 10000) return $null }
    try { $g.asama = 'gelistirme'; $r = Gorev-Kaydet $g -PassThru } finally { ${function:Enter-TaskRecordLock} = $keepLock }
    $script:TaskRecordWriteFailure = $null
    Check 'the save failed' (-not $r.ok -and $r.error -ceq 'lockTimeout') "$($r.ok) $($r.error)"
    Check 'the next list shows the disk again' ((& $flat @(Gorevleri-Listele)) -ceq $before)
    # A card answer for a closed job: the loop must work on a fresh copy, not on the shared object
    & $yaz 'gorevler\9001-kapali\kart-9001-k1.yanit.json' '{ "secim": "onayla", "metin": "", "zaman": "2026-12-24T10:00:00" }'
    $shared = @(Gorevleri-Listele)[1]; $sharedText = & $flat $shared; $script:seen = $null
    $keepCard = ${function:Kart-Yaniti-Uygula}
    ${function:Kart-Yaniti-Uygula} = { param($G, [string]$Gk, [string]$KartId, $Y) $script:seen = $G; Ayarla $G 'ozet' "card $KartId" }
    try { Kart-Yanitlarini-Isle; $first = $script:seen; $script:seen = $null; Kart-Yanitlarini-Isle } finally { ${function:Kart-Yaniti-Uygula} = $keepCard }
    Check 'the answer is applied to a fresh copy' ($first -and -not [object]::ReferenceEquals($first, $shared) -and (& $flat $shared) -ceq $sharedText)
    Check 'the answer is saved and applied once' (-not $script:seen -and [string](Gorev-Oku '9001-kapali').ozet -ceq 'card 9001-k1' -and @((Gorev-Oku '9001-kapali').kart_yanitlari) -contains '9001-k1')

    Write-Host 'C: every loop function that uses the list'
    & $record '9010-takili' 'takildi' @{ cozum_durumu = 'yardim_bekleniyor'; yardim_gorevi = '9011-yardim-bitti'; takildi_asama = 'gelistirme'; takildi_zamani = (Get-Date).AddHours(-1).ToString('o') }
    & $record '9011-yardim-bitti' 'tamam' @{ ozet = 'yardım tamam' }
    & $record '9012-elle-kapandi' 'tamam' @{ cozum_durumu = 'yardim_bekleniyor'; yardim_gorevi = '9011-yardim-bitti' }
    & $record '9013-yardim-bekler' 'yardim_bekliyor' @{ yardim_bekleyen = @('9011-yardim-bitti'); yardim_donus_asama = 'gelistirme' }
    & $record '9014-soru' 'bekliyor_kullanici' @{ soru_zamani = (Get-Date).AddHours(-1).ToString('o'); soru_donus_asama = 'plan' }
    & $record '9015-takili-yeni' 'takildi' @{ takildi_asama = 'test'; takildi_zamani = (Get-Date).AddMinutes(-20).ToString('o') }
    foreach ($x in @('9000-ilk', '9001-kapali', '9002-acik', '9004-yeni', '9005-v2-kapali', '9006-v2-acik', '9008-bozuk', '9010-takili', '9011-yardim-bitti', '9012-elle-kapandi', '9013-yardim-bekler', '9014-soru', '9015-takili-yeni')) { & $age $x }
    [void]@(Gorevleri-Listele)
    $same = {
        param([string]$Name)
        $kept = & $flat @(Gorevleri-Listele); $plain = & $flat (Plain-List)
        Check "${Name}: the kept list equals a plain read" ($kept -ceq $plain)
    }
    Bekleyenleri-Kontrol; & $same 'answers of the owner'
    Check 'the answered question goes on' ([string](Gorev-Oku '9014-soru').asama -ceq 'plan')
    & $script:InvokeAutoMerge; & $same 'automatic merge'
    Yardim-Gorevleri-Kontrol; & $same 'help for stuck jobs'
    Check 'the stuck job goes on after its help job' ([string](Gorev-Oku '9010-takili').asama -ceq 'gelistirme' -and [string](Gorev-Oku '9012-elle-kapandi').cozum_durumu -ceq '')
    Yardim-Bekleyenleri-Kontrol; & $same 'jobs that wait for help'
    Check 'the waiting job goes on' ([string](Gorev-Oku '9013-yardim-bekler').asama -ceq 'gelistirme')
    $stuck = Cozulecek-Gorev; & $same 'job for the Incident Manager'
    Check 'the stuck job is found' ($stuck -and [string]$stuck.id -ceq '9015-takili-yeni')
    [void](Kategorilenecek-Gorev); & $same 'root cause pick'
    $next = Siradaki-Gorev; & $same 'next job'
    Check 'a started job comes before a new one' ($next -and [string]$next.id -ceq '9002-acik') ([string]$next.id)
    $next.asama = 'kontrol'; Check 'the next job is a copy of its own' ([string](@(Gorevleri-Listele) | Where-Object { $_.id -eq '9002-acik' }).asama -ceq 'gelistirme')
    [void](Ozet-Metni); [void](Sinirdan-Duran-Gorevler @('claude')); Rapor-Uret; & $same 'report and summary'
    # Another process writes a record between two calls
    $child = "`$env:AIEKIP_KAT = ''; . '" + (Join-Path $kum 'ortak.ps1') + "'; Ayarlari-Yukle; `$g = Gorev-Oku '9004-yeni'; `$g.asama = 'iptal'; Gorev-Kaydet `$g"
    & $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $child | Out-Null
    & $same 'a change by another process'
    Check 'the change is seen at once' ([string](@(Gorevleri-Listele) | Where-Object { $_.id -eq '9004-yeni' }).asama -ceq 'iptal')

    Write-Host 'D: one look-up per stage name'
    $keepName = $script:OfficeStageName; $script:asked = @()
    $script:OfficeStageName = { param([string]$Stage, [string]$Language = '') $script:asked += $Stage; & $keepName $Stage $Language }
    try { Rapor-Uret } finally { $script:OfficeStageName = $keepName }
    $stages = @(@(Gorevleri-Listele) | ForEach-Object { [string]$_.asama } | Select-Object -Unique)
    Check 'the report asks once per stage' ($script:asked.Count -eq $stages.Count -and @($script:asked | Select-Object -Unique).Count -eq $stages.Count) "$($script:asked.Count) / $($stages.Count)"
    $html = [IO.File]::ReadAllText((Join-Path $YolRapor 'son-rapor.html'))
    $wrong = @(@(Gorevleri-Listele) | Where-Object { $row = [regex]::Match($html, '<tr><td>' + [regex]::Escape([string]$_.id) + '</td>.*?</tr>').Value; -not $row.Contains('>' + (HtmlK (& $keepName ([string]$_.asama))) + '</span>') })
    Check 'every row shows the name of its stage' ($wrong.Count -eq 0) (($wrong | ForEach-Object { $_.id }) -join ',')
    $table = (& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $kum 'durum.ps1') 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $wrong = @(@(Gorevleri-Listele) | Where-Object { $table -notmatch ('(?m)^' + [regex]::Escape([string]$_.id) + '\s+' + [regex]::Escape((& $keepName ([string]$_.asama)))) })
    Check 'the status table shows every job with the name of its stage' ($wrong.Count -eq 0) (($wrong | ForEach-Object { $_.id }) -join ',')

    Write-Host 'E: idle wait'
    foreach ($x in @(@(Gorevleri-Listele) | Where-Object { $AktifAsamalar -contains [string]$_.asama })) { $x.asama = 'iptal'; Gorev-Kaydet $x }
    & $record '9020-bekler' 'gelistirme' @{ sonraki_deneme = (Get-Date).AddSeconds(5).ToString('o') }; & $age '9020-bekler'
    $s = [Diagnostics.Stopwatch]::StartNew(); Bekle 60; $sec = $s.Elapsed.TotalSeconds
    Check 'the wait ends at the retry time (5 s, not 60 s)' ($sec -ge 3 -and $sec -lt 15) ('{0:n1} s' -f $sec)
    $pick = Siradaki-Gorev; Check 'the job can be taken then' ($pick -and [string]$pick.id -ceq '9020-bekler')
    $s = [Diagnostics.Stopwatch]::StartNew(); Bekle 3; $sec = $s.Elapsed.TotalSeconds
    Check 'a retry time in the past does not turn the wait into a busy loop' ($sec -ge 2.5) ('{0:n1} s' -f $sec)
    $script:LastPickTime = (Get-Date).AddSeconds(-3); & $record '9020-bekler' 'gelistirme' @{ sonraki_deneme = (Get-Date).AddSeconds(-1).ToString('o') }; & $age '9020-bekler'
    $s = [Diagnostics.Stopwatch]::StartNew(); Bekle 30; $sec = $s.Elapsed.TotalSeconds; $script:LastPickTime = Get-Date
    Check 'a retry time that passed since the last pick is not missed' ($sec -lt 5) ('{0:n1} s' -f $sec)
    $touch = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-NonInteractive', '-Command', "Start-Sleep -Seconds 2; [IO.File]::WriteAllText('$(Join-Path $YolGorev '9020-bekler\yeni-dosya.txt')', 'x')") -WindowStyle Hidden -PassThru
    $s = [Diagnostics.Stopwatch]::StartNew(); Bekle 45; $sec = $s.Elapsed.TotalSeconds; [void]$touch.WaitForExit(10000)
    Check 'a new file in a job folder ends the wait' ($sec -lt 40) ('{0:n1} s' -f $sec)
    $touch = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-NonInteractive', '-Command', "Start-Sleep -Seconds 2; [IO.File]::AppendAllText('$(Join-Path $YolGorev '9020-bekler\gorev.md')', 'yanit')") -WindowStyle Hidden -PassThru
    $s = [Diagnostics.Stopwatch]::StartNew(); Bekle 45; $sec = $s.Elapsed.TotalSeconds; [void]$touch.WaitForExit(10000)
    Check 'a changed gorev.md still ends the wait' ($sec -lt 40) ('{0:n1} s' -f $sec)
    $touch = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-NonInteractive', '-Command', "Start-Sleep -Seconds 2; [IO.File]::SetLastWriteTime('$(& $path '9020-bekler')', (Get-Date))") -WindowStyle Hidden -PassThru
    $s = [Diagnostics.Stopwatch]::StartNew(); Bekle 45; $sec = $s.Elapsed.TotalSeconds; [void]$touch.WaitForExit(10000)
    Check 'a changed durum.json ends the wait' ($sec -lt 40) ('{0:n1} s' -f $sec)
    & $same 'idle wait'

    Write-Host 'F: processor cores'
    $n = [int]$env:NUMBER_OF_PROCESSORS; $all = ([long]1 -shl $n) - 1
    $mine = [int64][Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity   # what a started program inherits here
    $probe = {
        param([string]$Mask)
        & $settings ', "office_processors": { "mask": "FIRST" }'.Replace('FIRST', $Mask)
        $c = "`$env:AIEKIP_KAT = ''; . '" + (Join-Path $kum 'ortak.ps1') + "'; Ayarlari-Yukle; & `$script:SetOfficeProcessors; & `$script:SetOfficeProcessors; 'own ' + [int64][Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity; " +
            "'child ' + (& '$psExe' -NoProfile -Command '[int64][Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity'); `$Ayar.office_processors.mask = ''; & `$script:SetOfficeProcessors; 'reset ' + [int64][Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity"
        (& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $c 2>&1 | ForEach-Object { "$_" }) -join ' | '
    }
    if ($n -ge 2 -and $n -lt 63) {
        $o = & $probe '2'; Check 'the mask is applied, started programs inherit it, an empty value frees all cores' ($o -ceq "own 2 | child 2 | reset $all") $o
        & $settings ', "office_processors": { "mask": "2" }'
        $c = "`$env:AIEKIP_KAT = ''; . '" + (Join-Path $kum 'ortak.ps1') + "'; Ayarlari-Yukle; & `$script:SetOfficeProcessors; . '" + (Join-Path $kum 'ortak.ps1') + "'; Ayarlari-Yukle; `$Ayar.office_processors.mask = ''; & `$script:SetOfficeProcessors; [int64][Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity"
        $o = (& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $c 2>&1 | ForEach-Object { "$_" }) -join ' '
        Check 'removing the mask frees the cores also when the scripts were loaded again meanwhile' ($o -ceq "$all") $o
        $o = & $probe 'ZZ'; Check 'a value that is no mask changes nothing' ($o -ceq "own $mine | child $mine | reset $mine") $o
        $log = Get-ChildItem -LiteralPath (Join-Path $kum 'gunluk') -Filter 'ekip-*.log' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }
        Check 'the refused value is logged once' (@([regex]::Matches(($log -join "`n"), "Processor mask 'ZZ' was not applied")).Count -eq 1)
    } else { Write-Host '  [ATLANDI] one processor or more than 62' }
    & $settings; Ayarlari-Yukle
    & $script:SetOfficeProcessors
    Check 'no setting: this process is not touched' ([int64][Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity -eq $mine)

    Write-Host 'G: Claude calls of the office'
    $m = [pscustomobject]@{ arac = 'claude'; model = 'fake'; efor = 'high' }; $p = Join-Path $kum 'prompt.txt'; [IO.File]::WriteAllText($p, 'x', $u8)
    $call = {
        param([bool]$Write, [bool]$Full, [string]$Profile, [hashtable]$Lean = $null)
        $f = Join-Path $kum 'claude-args.log'; if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) }
        $r = Claude-Calistir $m $p (Join-Path $kum 'o.txt') (Join-Path $kum 'e.txt') $kum $Write $Full $Profile @() $Lean
        if (-not $r.basarili) { return 'FAILED ' + $r.hata }
        return [IO.File]::ReadAllText($f)
    }
    $want = '--strict-mcp-config --settings "{\"disableAllHooks\":true}"'
    foreach ($x in @(@('reading', $false, $false, ''), @('writing', $true, $false, ''), @('full rights', $true, $true, ''), @('consultant', $true, $false, 'danisman'))) {
        $c = & $call $x[1] $x[2] $x[3]
        Check "$($x[0]) call: no connectors, no start-up hooks, effort kept" ($c.Contains($want) -and $c.Contains('--effort high')) $c
    }
    $c = & $call $false $false '' @{ system = 'one'; images = @(); web = $false }
    Check 'the lean call keeps its own switches' (@([regex]::Matches($c, '--strict-mcp-config')).Count -eq 1 -and -not $c.Contains('disableAllHooks')) $c
    & $settings '' ', "load_owner_tools": true'; Ayarlari-Yukle
    $c = & $call $false $false ''; Check 'load_owner_tools = true brings the old call back' (-not $c.StartsWith('FAILED') -and -not $c.Contains('--strict-mcp-config') -and -not $c.Contains('--settings')) $c
    & $settings; Ayarlari-Yukle

    Write-Host 'H: usage summary of the panel'
    Get-ChildItem -LiteralPath $YolGorev -Directory | ForEach-Object { [IO.Directory]::Delete($_.FullName, $true) }
    $ev = { param([int]$Days, [string]$What) [pscustomobject]@{ zaman = (Get-Date).AddDays(-$Days).ToString('o'); asama = 'gelistirme'; tur = 1; olay = $What; ayrinti = '' } }
    & $record '9101-eski' 'tamam' @{ guncelleme = (Get-Date).AddDays(-20).ToString('o'); gecmis = @((& $ev 21 'deneme başarısız'), (& $ev 20 'takıldı')); birlikte = @() }
    & $record '9102-karisik' 'gelistirme' @{ guncelleme = (Get-Date).AddDays(-1).ToString('o'); gecmis = @((& $ev 15 'deneme başarısız'), (& $ev 2 'deneme başarısız'), (& $ev 1 'takıldı')) }
    & $record '9103-biten' 'tamam' @{ guncelleme = (Get-Date).AddDays(-3).ToString('o'); gelistirici = 'claude/fake'; gecmis = @((& $ev 4 'deneme başarısız')); birlikte = @() }
    $ask = "`$env:AIEKIP_KAT = ''; `$env:USERPROFILE = '$kum'; . '" + (Join-Path $kum 'ofis\ofis.ps1') + "' -YalnizIslevler; (Kullanim-Ozeti 7).performans | ConvertTo-Json -Depth 8 -Compress"
    $sum1 = (& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $ask 2>&1 | ForEach-Object { "$_" }) -join ''
    # The same jobs without guncelleme: nothing can be skipped, so this is the full count
    foreach ($x in @('9101-eski', '9102-karisik')) { $j = Json-Oku (& $path $x); $j.PSObject.Properties.Remove('guncelleme'); Json-Yaz $j (& $path $x) }
    $sum2 = (& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $ask 2>&1 | ForEach-Object { "$_" }) -join ''
    Check 'the summary has numbers' ($sum1 -match '"hata":2' -and $sum1 -match '"takilma":1') $sum1
    Check 'the skip changes no number' ($sum1 -ceq $sum2) $sum2

    Write-Host 'I: transcripts outside the office are read in short pieces'
    $line = { param([string]$Id, [int]$In, [int]$Out, [string]$Text)
        '{"type":"assistant","timestamp":"' + (Get-Date).AddHours(-1).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ') + '","message":{"id":"' + $Id + '","content":"' + $Text +
        '","usage":{"input_tokens":' + $In + ',"cache_read_input_tokens":5,"cache_creation_input_tokens":0,"output_tokens":' + $Out + '}}}' }
    $noise = '{"type":"user","message":{"content":"Işığı aç, İstanbul ığüşöç"}}'
    $pr = Join-Path $kum '.claude\projects'; foreach ($x in @('bir', 'iki')) { [void][IO.Directory]::CreateDirectory((Join-Path $pr $x)) }
    # one: two messages, the first written twice, and a last line that is still being written; two and three: one message each
    $first = & $line 'm1' 100 10 'İlk ışık'
    [IO.File]::WriteAllText((Join-Path $pr 'bir\one.jsonl'), ((@($first, $noise, $first, (& $line 'm2' 200 20 'x')) -join "`n") + "`n" + (& $line 'm3' 900 90 'half').Substring(0, 60)), $u8)
    [IO.File]::WriteAllText((Join-Path $pr 'bir\two.jsonl'), ((& $line 'm4' 1000 0 'y') + "`r`n" + $noise + "`r`n"), $u8)
    [IO.File]::WriteAllText((Join-Path $pr 'iki\three.jsonl'), ((& $line 'm5' 5000 0 'z') + "`n"), $u8)
    $codex = { param([int]$Days, [int]$Minutes, [string]$Name, [string]$Cwd, [int]$Tokens, [int]$Percent)
        $d = (Get-Date).AddDays(-$Days).AddMinutes(-$Minutes); $kl = Join-Path $kum ('.codex\sessions\{0:yyyy}\{0:MM}\{0:dd}' -f $d); [void][IO.Directory]::CreateDirectory($kl)
        $l1 = '{"timestamp":"' + $d.ToString('o') + '","type":"session_meta","payload":{"cwd":' + (ConvertTo-Json $Cwd) + '}}'
        $l2 = '{"timestamp":"' + $d.ToString('o') + '","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":' + $Tokens +
            '}},"rate_limits":{"primary":{"used_percent":' + $Percent + ',"window_minutes":300,"resets_at":1800000000},"secondary":null}}}'
        [IO.File]::WriteAllText((Join-Path $kl "rollout-$Name.jsonl"), "$l1`n$l2`n", $u8) }
    & $codex 1 0 'older' 'C:\elsewhere' 70 11; & $codex 0 2 'office' $kum 999 5; & $codex 0 1 'newer' 'C:\elsewhere' 30 22
    $run = { param([string]$Body)
        $f = Join-Path $kum 'part-i.ps1'
        [IO.File]::WriteAllText($f, ("`$env:AIEKIP_KAT = ''; `$env:CODEX_HOME = ''; `$env:USERPROFILE = '$kum'; . '" + (Join-Path $kum 'ofis\ofis.ps1') + "' -YalnizIslevler`r`n`$b = (Get-Date).Date.AddDays(-6)`r`n" + $Body), (New-Object Text.UTF8Encoding $true))
        (& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $f 2>&1 | ForEach-Object { "$_" }) -join ' ' }
    $all = '6350/4/3 100/2 22'   # 115 + 225 + 1005 + 5005 tokens in 4 messages of 3 sessions; Codex 70 + 30 in 2 sessions, newest limit 22 %
    $r = & $run '$c = Claude-Oturum-Tuketimi $b; $x = Codex-Oturum-Tuketimi $b; "$($c.toplam)/$($c.mesaj)/$($c.oturum) $($x.dis)/$($x.dis_oturum) $($x.haklar.bes_saat.yuzde) $($c.eksik) $($x.eksik)"'
    Check 'one call without a limit reads everything' ($r -ceq "$all False False") $r
    $r = & $run @'
$n = 0; do { $n++; $c = Claude-Oturum-Tuketimi $b 1 } while ($c.eksik -and $n -lt 9)
$k = 0; $h = 0; do { $k++; $x = Codex-Oturum-Tuketimi $b 1; if ($k -eq 1) { $h = $x.haklar.bes_saat.yuzde } } while ($x.eksik -and $k -lt 9)
"$($c.toplam)/$($c.mesaj)/$($c.oturum) $($x.dis)/$($x.dis_oturum) $($x.haklar.bes_saat.yuzde) calls $n $k first limit $h"
'@
    $m = [regex]::Match($r, '^(\S+ \S+ \d+) calls (\d) (\d) first limit (\d+)$')
    Check 'with a limit every call reads on, to the same numbers' ($m.Success -and $m.Groups[1].Value -ceq $all -and @('2', '3') -contains $m.Groups[2].Value -and @('2', '3') -contains $m.Groups[3].Value) $r
    Check 'the current Codex limits are known after the first call' ($m.Success -and @('5', '22') -contains $m.Groups[4].Value) $r
    $r = & $run @'
$script:UsageTranscriptMs = 1; $i = @{ basliklar = @{ 'x-panel-poll' = '1' }; sorgu = @{} }; $o = @()
for ($n = 0; $n -lt 6; $n++) {
    $ms = New-Object IO.MemoryStream; Send-UsageSummary $ms $i 7; $t = [Text.Encoding]::UTF8.GetString($ms.ToArray())
    $o += '{0}:{1}:{2}' -f [regex]::Match($t, 'X-Panel-Cache: (\w+)').Groups[1].Value, [regex]::Match($t, '"claude_dis":(\w+)').Groups[1].Value, [regex]::Match($t, '"codex_dis":(\w+)').Groups[1].Value
}
"$($o -join ' ') limit back to $script:TranscriptReadMs"
'@
    Check 'the page never gets a figure that is too small' ($r -match '^miss:null:null ' -and $r -match ' miss:6350:100 ' -and $r -notmatch ':(?!6350|null)\d+:|:(?!100\b|null)\d+ ') $r
    Check 'an incomplete answer is not kept, a complete one is' ($r -match ' miss:6350:100 hit:6350:100( hit:6350:100)* limit back to 0$' -and $r -notmatch 'hit:null|hit:\d+:null') $r
    $code = 0
} catch {
    Write-Host "  [KALDI] $($_.Exception.Message) @ line $($_.InvocationInfo.ScriptLineNumber)"; $script:Kalan++; $script:Toplam++
} finally {
    if ($katEnv) { $env:AIEKIP_KAT = $katEnv }
    if (-not $Koru) { try { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } catch {} } else { Write-Host "sandbox kept: $kum" }
}
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0) { $code = 1 }
exit $code
