<#
model-updates.ps1 - Keeps the model lists and the employees' models current. ekip.ps1 and ofis\ofis.ps1 dot-source it.

  1. Once a day the main floor's loop updates the Claude and Antigravity (Gemini) CLIs and asks Claude, Codex and Gemini for their model
     lists. None of these calls runs a model. The Codex CLI is part of the Codex app, which updates itself.
  2. The lists go to durum\model-registry.json. The character card and the panel's save check use them on every floor; the hand-written
     model_katalogu in ayarlar.json is the fallback for a tool that could not answer.
  3. A chosen model moves to the newest version of the SAME family: claude-opus-5-5 -> claude-opus-5-6, gpt-6.1-sol -> gpt-6.2-sol,
     agy-gemini-4-carbon-medium -> agy-gemini-4.5-carbon-medium. Never to another family, never to a lower version. A new model first has
     to answer one short trial call; if it cannot, the current model stays. Aliases (opus, sonnet) follow the CLI by themselves.

Settings (ayarlar.json > model_updates, optional): enabled (default true), interval_hours (default 24).
Script blocks, not functions: no new engine function name (dictionary guard). Protected floors are updated like the others but are never
named in the log, the notification or the registry.
E05b exception (legacy writer, moves with E05c): the chains are edited in place in the legacy record text. A versioned / canonical record,
or a floor whose manifest writer is on, is left alone.
#>
$script:ModelTools = @('claude', 'codex', 'gemini')
$script:ModelRegistryCache = $null

# The panel does not load ortak.ps1: same lock, same mutex name as ortak.ps1 > $script:InvokeLockedUpdate
if (-not $script:InvokeLockedUpdate) {
    $script:InvokeLockedUpdate = {
        param([string]$Dosya, [scriptblock]$Guncelle, [int]$ZamanAsimiMs = 15000)
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $kimlik = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([IO.Path]::GetFullPath($Dosya)).ToLowerInvariant()))[0..7] | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
        $m = New-Object Threading.Mutex($false, ('Local\AIEkipDosya_' + $kimlik))
        $al = $false
        try { $al = $m.WaitOne($ZamanAsimiMs) } catch [Threading.AbandonedMutexException] { $al = $true }
        if (-not $al) { $m.Dispose(); throw ('Paylaşılan durum dosyası kilitlenemedi ({0} ms): {1}' -f $ZamanAsimiMs, (Split-Path -Leaf $Dosya)) }
        try { & $Guncelle } finally { try { $m.ReleaseMutex() } catch {}; $m.Dispose() }
    }
}

# ---------------------------------------------------------------- names and versions
# { family; version } of a pinned model id, $null for an alias or an unknown form
$script:GetModelFamily = {
    param([string]$Tool, [string]$Model)
    $desen = switch ($Tool) {
        'claude' { '^claude-(?<aile>[a-z]+)-(?<b>\d{1,2})(?:-(?<k>\d{1,2}))?(?:-\d{8})?$' }
        'codex' { '^gpt-(?<b>\d{1,2})(?:\.(?<k>\d{1,2}))?(?:-(?<aile>[a-z][a-z-]*))?$' }
        'gemini' { '^(?<on>agy-)?gemini-(?:(?<b>\d{1,2})(?:[.-](?<k>\d{1,2}))?-)?(?<aile>[a-z][a-z-]*)$' }
    }
    if (-not $desen) { return $null }
    $e = [regex]::Match($Model, $desen)
    if (-not $e.Success) { return $null }
    $b = 0; $k = 0
    if ($e.Groups['b'].Success) { $b = [int]$e.Groups['b'].Value }
    if ($e.Groups['k'].Success) { $k = [int]$e.Groups['k'].Value }
    return [pscustomobject]@{ family = ($e.Groups['on'].Value + $e.Groups['aile'].Value); version = (New-Object Version $b, $k) }
}
# Raw CLI output -> @{ model; label; note }; unreadable output gives an empty list
$script:ReadModelList = {
    param([string]$Tool, [string]$Text)
    $liste = New-Object Collections.Generic.List[object]; $gorulen = @{}
    $ekle = {
        param([string]$Model, [string]$Label, [string]$Note)
        if ($Model -cnotmatch '^[A-Za-z0-9._-]{1,60}$' -or $gorulen.ContainsKey($Model)) { return }
        $gorulen[$Model] = $true
        $liste.Add([pscustomobject][ordered]@{ model = $Model; label = $Label; note = $Note })
    }
    if ($Tool -eq 'claude') {
        foreach ($satir in ($Text -split "`r?`n")) {
            if ($satir -notmatch '"control_response"') { continue }
            $j = $null; try { $j = $satir | ConvertFrom-Json } catch { continue }
            foreach ($m in @($j.response.response.models | Where-Object { $_ })) {
                if ([string]$m.value -eq 'default') { continue }
                $id = [string]$m.resolvedModel; if (-not $id) { $id = [string]$m.value }
                if ($id -cmatch '^claude-') { & $ekle $id ('Claude ' + [string]$m.displayName) ([string]$m.description) }
            }
        }
    } elseif ($Tool -eq 'codex') {
        $j = $null; try { $j = $Text | ConvertFrom-Json } catch {}
        foreach ($m in @($j.models | Where-Object { $_ -and [string]$_.visibility -eq 'list' })) { & $ekle ([string]$m.slug) (([string]$m.display_name) -replace '^(GPT-[\d.]+)-', '$1 ') ([string]$m.description) }
    } elseif ($Tool -eq 'gemini') {
        foreach ($satir in ($Text -split "`r?`n")) {
            # Only the Gemini models themselves: agy also offers other vendors' models and multi-agent orchestrators
            $e = [regex]::Match($satir, '^(gemini-[a-z0-9.-]{1,48})\t(.+)$')
            if (-not $e.Success -or $e.Groups[1].Value -match 'orchestrator') { continue }
            $id = 'agy-' + $e.Groups[1].Value; $ad = $e.Groups[2].Value.Trim()
            $f = & $script:GetModelFamily 'gemini' $id
            if ($f -and $f.version.Major -gt 0) { $v = [string]$f.version.Major; if ($f.version.Minor) { $v = [string]$f.version }; $ad = $ad -replace '^Gemini ', "Gemini $v " }
            & $ekle $id $ad ''
        }
    }
    return $liste.ToArray()
}

# ---------------------------------------------------------------- registry (durum\model-registry.json of the main floor)
$script:ReadModelRegistry = {
    $yol = Join-Path (Join-Path $KodKok 'durum') 'model-registry.json'
    $damga = ''; try { $fi = New-Object IO.FileInfo $yol; if ($fi.Exists) { $damga = '{0}|{1}|{2}' -f $yol, $fi.LastWriteTimeUtc.Ticks, $fi.Length } } catch {}
    if (-not $damga) { return $null }
    if ($script:ModelRegistryCache -and $script:ModelRegistryCache.damga -eq $damga) { return $script:ModelRegistryCache.kayit }
    $k = $null; try { $k = (Metin-Oku $yol) | ConvertFrom-Json } catch { return $null }
    $script:ModelRegistryCache = [pscustomobject]@{ damga = $damga; kayit = $k }
    return $k
}
$script:GetLiveModels = {
    param($Registry, [string]$Tool)
    if (-not $Registry -or -not $Registry.tools -or -not $Registry.tools.PSObject.Properties[$Tool]) { return @() }
    return @($Registry.tools.$Tool.models | Where-Object { $_ })
}
$script:GetTrialStatus = {
    param($Registry, [string]$Tool, [string]$Model)
    if (-not $Registry -or -not $Registry.trials) { return '' }
    $p = $Registry.trials.PSObject.Properties["$Tool/$Model"]
    if (-not $p) { return '' }
    return [string]$p.Value.status
}
# Live models of the same family with a higher version, newest first
$script:GetNewerModels = {
    param($Registry, [string]$Tool, [string]$Model)
    $f = & $script:GetModelFamily $Tool $Model
    if (-not $f) { return @() }
    $l = foreach ($m in @(& $script:GetLiveModels $Registry $Tool)) {
        $y = & $script:GetModelFamily $Tool ([string]$m.model)
        if ($y -and $y.family -ceq $f.family -and $y.version -gt $f.version) { [pscustomobject]@{ model = [string]$m.model; version = $y.version } }
    }
    return @($l | Sort-Object version -Descending | ForEach-Object { $_.model })
}
# Newest version that passed its trial call; the given model when there is none (used for models written in the code)
$script:GetCurrentModel = {
    param([string]$Tool, [string]$Model)
    if ($Ayar -and $Ayar.model_updates -and $Ayar.model_updates.enabled -eq $false) { return $Model }
    $reg = & $script:ReadModelRegistry
    foreach ($a in @(& $script:GetNewerModels $reg $Tool $Model)) { if ((& $script:GetTrialStatus $reg $Tool $a) -eq 'passed') { return $a } }
    return $Model
}

# ---------------------------------------------------------------- panel: card list and save check
# { claude; codex; gemini } -> @{ model; ad; not }: the newest version of each family (plus the next one while the newest fails its
# trial), then the aliases of the hand-written list. With model_updates off every live version is offered.
$script:SelectModelCatalog = {
    param($Settings, [bool]$ProtectedFloor)
    $sonuc = [ordered]@{}
    $reg = & $script:ReadModelRegistry
    $hepsi = [bool]($Settings -and $Settings.model_updates -and $Settings.model_updates.enabled -eq $false)
    foreach ($arac in $script:ModelTools) {
        $elle = @(); if ($Settings -and $Settings.model_katalogu -and $Settings.model_katalogu.PSObject.Properties[$arac]) { $elle = @($Settings.model_katalogu.$arac | Where-Object { $_ }) }
        $canli = @(& $script:GetLiveModels $reg $arac)
        # Protected floors may not use Gemini (ortak.ps1 > Arac-Uygun), so it is not offered there
        if (-not $canli.Count -or ($ProtectedFloor -and $arac -eq 'gemini')) { if ($elle.Count) { $sonuc[$arac] = $elle }; continue }
        $aileler = [ordered]@{}
        foreach ($m in $canli) {
            $f = & $script:GetModelFamily $arac ([string]$m.model)
            $ad = [string]$m.model; $v = New-Object Version 0, 0; if ($f) { $ad = 'aile:' + $f.family; $v = $f.version }
            if (-not $aileler.Contains($ad)) { $aileler[$ad] = New-Object Collections.Generic.List[object] }
            $aileler[$ad].Add([pscustomobject]@{ kayit = $m; version = $v })
        }
        $liste = New-Object Collections.Generic.List[object]
        foreach ($ad in $aileler.Keys) {
            $not = ''
            foreach ($x in $elle) { $f = & $script:GetModelFamily $arac ([string]$x.model); if ($f -and ('aile:' + $f.family) -ceq $ad -and $x.not) { $not = [string]$x.not; break } }
            foreach ($s in @($aileler[$ad] | Sort-Object version -Descending)) {
                $n = $not; if (-not $n) { $n = [string]$s.kayit.note }
                $liste.Add([ordered]@{ model = [string]$s.kayit.model; ad = [string]$s.kayit.label; not = $n })
                if (-not $hepsi -and (& $script:GetTrialStatus $reg $arac ([string]$s.kayit.model)) -ne 'failed') { break }
            }
        }
        foreach ($x in $elle) { if (-not (& $script:GetModelFamily $arac ([string]$x.model))) { $liste.Add($x) } }
        $sonuc[$arac] = $liste.ToArray()
    }
    return $sonuc
}
$script:GetAllowedModels = {
    param([string]$Tool, $Settings)
    $l = @(& $script:GetLiveModels (& $script:ReadModelRegistry) $Tool | ForEach-Object { [string]$_.model })
    if ($Settings -and $Settings.model_katalogu -and $Settings.model_katalogu.PSObject.Properties[$Tool]) { $l += @($Settings.model_katalogu.$Tool | Where-Object { $_ } | ForEach-Object { [string]$_.model }) }
    return @($l | Select-Object -Unique)
}

# ---------------------------------------------------------------- chains in ayarlar.json (roller) and kadro.json (araclar)
# A chain is an array of flat objects that all have "arac" and "model". Only the model value changes; an entry that would repeat an
# earlier one is dropped. $Seen (a list) collects the "tool/model" pairs; an empty $Map changes nothing.
$script:EditModelChains = {
    param([string]$Text, [hashtable]$Map, $Seen)
    $parcalar = New-Object Text.StringBuilder; $son = 0
    foreach ($dizi in [regex]::Matches($Text, '\[\s*(?>\{[^{}\[\]]*\}\s*(?:,\s*)?)+\]')) {
        $nesneler = @([regex]::Matches($dizi.Value, '\{[^{}\[\]]*\}'))
        $yeni = New-Object Collections.Generic.List[string]; $gorulen = @{}; $degisti = $false; $zincirMi = $true
        foreach ($n in $nesneler) {
            $a = [regex]::Match($n.Value, '"arac"\s*:\s*"([a-z]+)"'); $m = [regex]::Match($n.Value, '"model"\s*:\s*"([^"\\]+)"')
            if (-not $a.Success -or -not $m.Success) { $zincirMi = $false; break }
            $arac = $a.Groups[1].Value; $model = $m.Groups[1].Value; $metin = $n.Value
            if ($null -ne $Seen -and -not $Seen.Contains("$arac/$model")) { $Seen.Add("$arac/$model") }
            $hedef = [string]$Map["$arac/$model"]
            if ($hedef) { $metin = $metin.Substring(0, $m.Groups[1].Index) + $hedef + $metin.Substring($m.Groups[1].Index + $m.Groups[1].Length); $model = $hedef; $degisti = $true }
            if ($gorulen.ContainsKey("$arac/$model")) { continue }
            $gorulen["$arac/$model"] = $true; $yeni.Add($metin)
        }
        if (-not $zincirMi -or -not $degisti) { continue }
        $ilk = $nesneler[0]; $sonuncu = $nesneler[$nesneler.Count - 1]
        $ara = ', '; if ($nesneler.Count -gt 1) { $b = $ilk.Index + $ilk.Length; $ara = $dizi.Value.Substring($b, $nesneler[1].Index - $b) }
        [void]$parcalar.Append($Text, $son, $dizi.Index - $son)
        [void]$parcalar.Append($dizi.Value.Substring(0, $ilk.Index) + ($yeni -join $ara) + $dizi.Value.Substring($sonuncu.Index + $sonuncu.Length))
        $son = $dizi.Index + $dizi.Length
    }
    [void]$parcalar.Append($Text, $son, $Text.Length - $son)
    return $parcalar.ToString()
}
# Editable chain files of all floors; a record this legacy writer must not touch is skipped (the floor is not named)
$script:GetModelChainFiles = {
    $anaAyar = Read-RecordView (Join-Path $KodKok 'ayarlar.json') 'settings'
    foreach ($kat in @(Katlar-Oku)) {
        if ([string]$kat.tur -eq 'uygulama') { continue }
        $kk = Kat-Koku $kat
        $dosyalar = @('ayarlar.json', 'kadro.json' | ForEach-Object { Join-Path $kk $_ } | Where-Object { [IO.File]::Exists($_) })
        $atla = $false; $yazici = $null
        foreach ($d in $dosyalar) {
            $j = $null; try { $j = (Metin-Oku $d) | ConvertFrom-Json } catch {}
            if (-not $j -or $j.PSObject.Properties['schemaVersion']) { $atla = $true; break }
            if ($j.PSObject.Properties['ajan_manifesti']) { $yazici = $j.ajan_manifesti.yazici }
        }
        if ($null -eq $yazici -and $anaAyar -and $anaAyar.ajan_manifesti) { $yazici = $anaAyar.ajan_manifesti.yazici }
        if ($atla -or $yazici -eq $true) { Gunluk 'Model update: the records of one floor are not in the legacy form; its models were left as they are' 'UYARI'; continue }
        $dosyalar
    }
}
$script:WriteModelChains = {
    param([string]$ChainFile, [hashtable]$Map)
    & $script:InvokeLockedUpdate $ChainFile {
        $eskiMetin = Metin-Oku $ChainFile
        $yeniMetin = & $script:EditModelChains $eskiMetin $Map $null
        if ($yeniMetin -ceq $eskiMetin) { return }
        # Never write a file that does not parse to the same top-level blocks
        $e = $eskiMetin | ConvertFrom-Json; $y = $yeniMetin | ConvertFrom-Json
        if ((@($e.PSObject.Properties | ForEach-Object { $_.Name }) -join '|') -cne (@($y.PSObject.Properties | ForEach-Object { $_.Name }) -join '|')) { throw 'the edited record does not match the original' }
        $ilkBaytlar = New-Object byte[] 3; $fs = [IO.File]::Open($ChainFile, 'Open', 'Read', 'ReadWrite, Delete'); try { [void]$fs.Read($ilkBaytlar, 0, 3) } finally { $fs.Dispose() }
        if ($ilkBaytlar[0] -eq 0xEF -and $ilkBaytlar[1] -eq 0xBB) { $yeniMetin = [string][char]0xFEFF + $yeniMetin }
        Metin-Yaz $ChainFile $yeniMetin
    }
}

# ---------------------------------------------------------------- outside calls (replaced in the offline test)
$script:GetModelWorkFolder = { $k = Join-Path $YolDurum 'model-updates'; if (-not [IO.Directory]::Exists($k)) { [void][IO.Directory]::CreateDirectory($k) }; return $k }
$script:RunModelToolUpdate = {
    $k = & $script:GetModelWorkFolder
    $komutlar = [ordered]@{}
    if (Test-Path -LiteralPath $Ayar.claude.exe) { $komutlar.claude = (Q $Ayar.claude.exe) + ' update' }
    $agy = Get-Command agy.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($agy) { $komutlar.gemini = (Q $agy.Source) + ' update' }
    foreach ($arac in $komutlar.Keys) {
        $c = Join-Path $k "$arac-update.txt"
        $s = Surec-Calistir -Komut $komutlar[$arac] -Cikti $c -Klasor $k -ZamanAsimiDk 10 -Etiket "$arac update"
        $seviye = 'BILGI'; if ($s.zaman_asimi -or $s.kod -ne 0) { $seviye = 'UYARI' }
        Gunluk ('Model update: {0} CLI: {1}' -f $arac, (Kisalt (Son-Satirlar (Metin-Oku $c) 2) 200)) $seviye
    }
}
$script:RunModelListCommand = {
    param([string]$Tool)
    $k = & $script:GetModelWorkFolder; $girdi = ''; $komut = ''
    if ($Tool -eq 'claude') {
        # The start-up handshake of the CLI returns the model list; no prompt follows, so no model runs
        $girdi = Join-Path $k 'claude-list-request.jsonl'
        [IO.File]::WriteAllText($girdi, '{"type":"control_request","request_id":"models","request":{"subtype":"initialize"}}' + "`n", $Utf8)
        $komut = (Q $Ayar.claude.exe) + ' -p --input-format stream-json --output-format stream-json --verbose --no-session-persistence'
    } elseif ($Tool -eq 'codex') {
        $exe = Codex-Exe; if (-not $exe) { throw 'codex.exe not found' }
        $komut = (Q $exe) + ' debug models'
    } else {
        $agy = Get-Command agy.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $agy) { throw 'agy.exe not found' }
        $komut = (Q $agy.Source) + ' models'
    }
    $c = Join-Path $k "$Tool-list.txt"; $h = Join-Path $k "$Tool-list-error.txt"
    $s = Surec-Calistir -Komut $komut -Girdi $girdi -Cikti $c -Hata $h -Klasor $k -ZamanAsimiDk 2 -Etiket "$Tool models"
    if ($s.zaman_asimi) { throw 'timeout' }
    if ($s.kod -ne 0) { throw ('code {0}: {1}' -f $s.kod, (Kisalt (Son-Satirlar (Metin-Oku $h) 2) 200)) }
    return (Metin-Oku $c)
}
# One short call through the gate for agent calls (Ajan-Cagir: limits, locks, usage record) with a temporary one-model chain in memory.
# status: passed | failed (the model does not work) | later (limit, sign-in, network)
$script:RunModelTrial = {
    param([string]$Tool, [string]$Model, [string]$Effort)
    $rol = 'modelTrial'
    $giris = [pscustomobject]@{ arac = $Tool; model = $Model }; if ($Effort) { Ayarla $giris 'efor' $Effort }
    Ayarla $Ayar.roller $rol @($giris)
    $k = & $script:GetModelWorkFolder
    try { $r = Ajan-Cagir -Rol $rol -Istem 'Reply with exactly OFFICE_OK. Do not use any tool.' -Klasor $k -KayitKlasoru $k -Etiket 'modelTrial' }
    finally { $Ayar.roller.PSObject.Properties.Remove($rol) }
    if ($r.basarili) { return [pscustomobject]@{ status = 'passed'; error = '' } }
    $durum = 'failed'
    if ($r.sinir_acilis -or [string]$r.hata -match '(?i)limit|sınır|kota|quota|\b429\b|\b529\b|overloaded|\b401\b|log ?in|giriş|authenticat|zaman aşımı|timed? ?out|network|connect|ENOTFOUND') { $durum = 'later' }
    return [pscustomobject]@{ status = $durum; error = (Kisalt ([string]$r.hata) 200) }
}

# ---------------------------------------------------------------- daily check (main floor loop)
$script:InvokeModelUpdate = {
    param([switch]$Force)
    if ($KatKimligi -ne 'ana') { return }
    $ay = $Ayar.model_updates
    if ($ay -and $ay.enabled -eq $false) { return }
    $saat = 24; if ($ay -and [double]$ay.interval_hours -gt 0) { $saat = [double]$ay.interval_hours }
    $kayitYolu = Join-Path (Join-Path $KodKok 'durum') 'model-registry.json'
    $reg = & $script:ReadModelRegistry
    if (-not $reg -or -not $reg.tools -or -not $reg.trials) { $reg = [pscustomobject][ordered]@{ version = 1; checkedAt = ''; nextCheck = ''; tools = (New-Object psobject); trials = (New-Object psobject) } }
    $simdi = Get-Date
    $sonraki = [datetime]::MinValue; try { if ($reg.nextCheck) { $sonraki = [datetime]$reg.nextCheck } } catch {}
    if (-not $Force -and $simdi -lt $sonraki) { return }
    # Written first: whatever goes wrong below, the next try is hours away, not in the next loop round
    $reg.nextCheck = $simdi.AddHours(3).ToString('o'); Json-Yaz $reg $kayitYolu
    $eskiGorev = $script:AktifGorev; $eskiAdim = $script:AktifAdim
    $script:AktifGorev = ''; $script:AktifAdim = 'model list'
    try {
        try { & $script:RunModelToolUpdate } catch { Gunluk "Model update: the CLIs could not be updated: $($_.Exception.Message)" 'UYARI' }
        $tam = $true
        foreach ($arac in $script:ModelTools) {
            try {
                $liste = @(& $script:ReadModelList $arac (& $script:RunModelListCommand $arac))
                if (-not $liste.Count) { throw 'no model in the answer' }
                Ayarla $reg.tools $arac ([pscustomobject][ordered]@{ refreshedAt = (Simdi); models = $liste })
            } catch { $tam = $false; Gunluk "Model update: no $arac list: $($_.Exception.Message)" 'UYARI' }
        }
        # Models in use on all floors -> the newest version that passes its trial call
        $dosyalar = @(& $script:GetModelChainFiles)
        $kullanilan = New-Object Collections.Generic.List[string]
        foreach ($d in $dosyalar) { [void](& $script:EditModelChains (Metin-Oku $d) @{} $kullanilan) }
        if ($Ayar.model_routing -and $Ayar.model_routing.enabled -eq $true -and -not $kullanilan.Contains('gemini/agy-gemini-4-carbon-medium')) { $kullanilan.Add('gemini/agy-gemini-4-carbon-medium') }
        $harita = @{}
        foreach ($k in $kullanilan) {
            $arac, $model = $k -split '/', 2
            foreach ($aday in @(& $script:GetNewerModels $reg $arac $model)) {
                $p = $reg.trials.PSObject.Properties["$arac/$aday"]
                $durum = ''; if ($p) { $durum = [string]$p.Value.status; if ($durum -eq 'failed' -and ((Get-Date) - [datetime]$p.Value.at).TotalHours -ge 20) { $durum = '' } }
                if (-not $durum) {
                    $efor = ''; if ($arac -eq 'codex') { $efor = 'high' }
                    $r = & $script:RunModelTrial $arac $aday $efor
                    $durum = [string]$r.status
                    $ek = ''; if ($r.error) { $ek = " ($($r.error))" }
                    Gunluk "Model update: trial call $arac/${aday}: $durum$ek"
                    if ($durum -eq 'later') { $tam = $false; break }
                    Ayarla $reg.trials "$arac/$aday" ([pscustomobject][ordered]@{ status = $durum; at = (Simdi); error = [string]$r.error })
                }
                if ($durum -eq 'passed') { $harita[$k] = $aday; break }
            }
        }
        $reg.checkedAt = (Simdi)
        if ($tam) { $reg.nextCheck = $simdi.AddHours($saat).ToString('o') }
        Json-Yaz $reg $kayitYolu
        if (-not $harita.Count) { Gunluk 'Model update: lists refreshed, every model in use is the newest of its family'; return }
        foreach ($d in $dosyalar) { & $script:WriteModelChains $d $harita }
        Ayarlari-Yukle   # the rest of this loop round already works with the new models
        $adlar = @{}; foreach ($arac in $script:ModelTools) { foreach ($m in @(& $script:GetLiveModels $reg $arac)) { $adlar["$arac/$($m.model)"] = [string]$m.label } }
        $degisen = foreach ($k in @($harita.Keys | Sort-Object)) {
            $e = $adlar[$k]; if (-not $e) { $e = ($k -split '/', 2)[1] }
            $e + ' → ' + $adlar[($k -split '/', 2)[0] + '/' + $harita[$k]]
        }
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.modelsUpdated.title' 'Çalışanların modelleri güncellendi') -Metin (& $script:OfficeTextOrLegacy 'notify.modelsUpdated.body' '{CHANGES}. Sonraki adımlarda yeni modeller kullanılır.' @{ CHANGES = ($degisen -join ', ') })
    } finally { $script:AktifGorev = $eskiGorev; $script:AktifAdim = $eskiAdim }
}
