<#
record-compat.ps1 - E05a (#0273): JSON field and enum compatibility boundary (ADR-01, 03-gecis-stratejisi.md; names: 02-sozluk.json 2.7).

Reads legacy Turkish and canonical English records of six families (task, settings, staff, floor, project, JSONL log) and normalises
them, by dictionary context, to one canonical English model with schemaVersion 2. Rules (ADR-01 table):
  - legacy-only field -> canonical name; canonical-only field -> used as is;
  - both aliases with equal normalised values -> canonical value, $script:RecordCompatibilityReads is increased;
  - both aliases with different values -> nothing is selected, the record is not writable, a masked report (paths + short hashes) is built;
  - unknown field / enum value -> kept without loss and flagged for review; an unknown workflow stage makes the record non-advanceable;
  - invalid JSON -> the file is not changed; the error names the backup (.bak) and whether it is valid.
Writes: per-file named mutex, optional compare-and-swap (SHA256 read earlier), unique same-directory temporary file, validation, atomic
replace (previous version kept as .bak). Legacy consumers get a transient legacy view (ConvertTo-LegacyRecord); no dual writing.
The engine activates canonical task writes only when ayarlar.json > recordSchemaVersion is 2 or more (missing / invalid: 1 = legacy writes).
Top level: only function and $script: definitions (loaded by ortak.ps1; the main loop reloads it).
#>

# Record family -> dictionary context prefixes (02-sozluk.json "file:fieldPath"; first prefix wins). {name}: JSONL file base name.
$script:RecordFamilyDefinition = [ordered]@{
    task     = @('gorevler/*/durum.json:', 'durum.json:')
    settings = @('ayarlar.json:')
    staff    = @('kadro.json:')
    floor    = @('katlar.json:')
    project  = @('projeler.json:')
    log      = @('durum/{name}.jsonl:', 'katlar/durum/{name}.jsonl:', 'durum/{file}.jsonl:', 'katlar/durum/{file}.jsonl:')
}
# Canonical field path -> value kind. stage: asama-degeri; role: rol-anahtari; decision: KARAR values ($script:ProtocolDefinition);
# value:<field>: json-degeri "<field>=<value>"; rolemap: object whose keys are role keys (camelCase encoding of rol-anahtari).
$script:RecordValueContext = [ordered]@{
    task     = [ordered]@{
        'stage' = 'stage'; 'history[].stage' = 'stage'; 'stuckStage' = 'stage'; 'questionReturnStage' = 'stage'; 'helpReturnStage' = 'stage'
        'manualMove.stage' = 'stage'; 'manualMove.previous' = 'stage'
        'ownerRole' = 'role'; 'targetRole' = 'role'; 'requestedRole' = 'role'; 'reviewerRole' = 'role'; 'helpRequester' = 'role'
        'devAssignments[].role' = 'role'; 'collaborations[].role' = 'role'; 'collaborations[].requester' = 'role'; 'extraReviews[]' = 'role'
        'type' = 'value:tip'; 'scope' = 'value:kapsam'; 'lastCheck' = 'value:son_kontrol'; 'deployment.state' = 'value:canliya_alim.durum'
        'resolutionState' = 'value:cozum_durumu'; 'requirementsState' = 'value:*_durumu'; 'discoveryState' = 'value:*_durumu'
        'resolutionDecision' = 'decision'; 'routingDecision' = 'decision'; 'helpDecision' = 'decision'
    }
    settings = [ordered]@{ 'roles' = 'rolemap' }
    staff    = [ordered]@{ 'members[].key' = 'role'; 'members[].permission' = 'value:yetki' }
    floor    = [ordered]@{ 'floors[].type' = 'value:katlar.tur' }
    project  = [ordered]@{}
    log      = [ordered]@{ 'role' = 'role' }
}
$script:RecordDictionary = $null
$script:RecordCompatibilityReads = 0
# Test hook: scriptblock called with the temporary file path after it is written and before it replaces the record (interrupted write).
$script:RecordWriteFaultHook = $null

# Loads 02-sozluk.json and builds ordinal mapping tables. -Path: another dictionary file (tests, agent manifest service);
# -Refresh: reload. #0293: both forms are cached by file stamp (full path, LastWriteTimeUtc ticks, length), so the same object -
# with its lazily built field maps and legacy-identity pattern - is reused until the file changes. A missing file or a read /
# parse error is never served from the cache: the entry is dropped and the error is thrown, exactly as on a cold read.
function Get-RecordDictionary([string]$Path = '', [switch]$Refresh) {
    # Cache state (created on first use, not at load time): RecordDictionaryByPath = '<default|path>|<full lower-case path>' ->
    # @{ taban = '<ticks>-<length>|<protocol table identity>'; ozet = content hash while the file was freshly written; dict }.
    # The default form answers from it only while $script:RecordDictionary is that same object (tests reset it to $null to reload).
    if ($null -eq $script:RecordDictionaryByPath) { $script:RecordDictionaryByPath = @{} }
    $yol = $Path
    if (-not $yol) {
        $taban = $PSScriptRoot
        if ($script:KodKok) { $taban = [string]$script:KodKok }
        $yol = Join-Path $taban 'programlar\ingilizce-gecis\plan\02-sozluk.json'
    }
    $anahtar = 'path|'; if (-not $Path) { $anahtar = 'default|' }
    try { $anahtar += [IO.Path]::GetFullPath($yol).ToLowerInvariant() } catch { $anahtar += ([string]$yol).ToLowerInvariant() }
    if (-not (Test-Path -LiteralPath $yol)) {
        $script:RecordDictionaryByPath.Remove($anahtar); if (-not $Path) { $script:RecordDictionary = $null }
        throw "RecordDictionaryMissing: $(Split-Path -Leaf $yol)"
    }
    # Stamp: only rooted paths (a relative path is resolved by the provider below and never cached). A file written in the last
    # seconds may be rewritten within the same timestamp tick, so its content hash is compared too; once it has aged, one hash
    # check keeps the object (no rebuild, no invalidation of the views built with it).
    $damga = ''; $genc = $false; $ozet = ''
    $hesapla = { $sha = [Security.Cryptography.SHA256]::Create(); try { [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($yol))) } finally { $sha.Dispose() } }
    try {
        $fi = $null; if ([IO.Path]::IsPathRooted($yol)) { $fi = New-Object IO.FileInfo $yol }
        if ($fi -and $fi.Exists) {
            $pdKimlik = 0; if ($null -ne $script:ProtocolDefinition) { $pdKimlik = [Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($script:ProtocolDefinition) }
            $damga = '{0}-{1}|{2}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length, $pdKimlik
            $genc = (([DateTime]::UtcNow - $fi.LastWriteTimeUtc).TotalSeconds -lt 3)
            if ($genc) { $ozet = [string](& $hesapla) }
        }
    } catch { $damga = '' }
    $e = $script:RecordDictionaryByPath[$anahtar]
    if (-not $Refresh -and $damga -and $e -and $e.taban -ceq $damga -and ($Path -or ($null -ne $script:RecordDictionary -and [object]::ReferenceEquals($e.dict, $script:RecordDictionary)))) {
        if ($genc) { if ($e.ozet -and $e.ozet -ceq $ozet) { return $e.dict } }
        elseif (-not $e.ozet) { return $e.dict }
        else {
            $simdi = ''; try { $simdi = [string](& $hesapla) } catch { $simdi = '' }
            if ($simdi -and $simdi -ceq $e.ozet) { $e.ozet = ''; return $e.dict }
        }
    }
    $sz = $null
    try { $sz = [IO.File]::ReadAllText($yol, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json }
    catch {
        $script:RecordDictionaryByPath.Remove($anahtar); if (-not $Path) { $script:RecordDictionary = $null }
        throw
    }
    $harita = { @{ forward = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)); reverse = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)) } }
    $deve = { param([string]$S) $p = $S.Split('-'); $o = $p[0]; for ($i = 1; $i -lt $p.Count; $i++) { if ($p[$i]) { $o += $p[$i].Substring(0, 1).ToUpperInvariant() + $p[$i].Substring(1) } }; return $o }
    $alanlar = New-Object 'System.Collections.Generic.List[object]'
    $genel = & $harita
    $degerler = @{ stage = (& $harita); role = (& $harita); roleKey = (& $harita); decision = (& $harita) }
    $ciftler = New-Object 'System.Collections.Generic.List[object]'   # (map key, tr, en)
    foreach ($g in @($sz.girdiler)) {
        $kat = [string]$g.kategori; $tr = [string]$g.tr; $en = [string]$g.en
        if ($tr.StartsWith($kat + '::', [StringComparison]::Ordinal) -and $g.kaynak) { $tr = [string]$g.kaynak }
        if ($kat -ceq 'json-alani' -or $kat -ceq 'ayar-anahtari') {
            if ($tr.StartsWith('*:', [StringComparison]::Ordinal)) {
                $t = $tr.Substring(2)
                if (-not $genel.forward.ContainsKey($t)) { $genel.forward[$t] = $en }
                if (-not $genel.reverse.ContainsKey($en)) { $genel.reverse[$en] = $t }
            } elseif ($tr.IndexOf(':') -gt 0) { $alanlar.Add([pscustomobject]@{ tr = $tr; en = $en }) }
        }
        elseif ($kat -ceq 'asama-degeri') { $ciftler.Add(@('stage', $tr, $en)) }
        elseif ($kat -ceq 'rol-anahtari') { $ciftler.Add(@('role', $tr, $en)); $ciftler.Add(@('roleKey', $tr, (& $deve $en))) }
        elseif ($kat -ceq 'json-degeri') {
            $i = $tr.IndexOf('=')
            if ($i -gt 0) { $k = 'value:' + $tr.Substring(0, $i); if (-not $degerler.ContainsKey($k)) { $degerler[$k] = (& $harita) }; $ciftler.Add(@($k, $tr.Substring($i + 1), $en)) }
        }
    }
    $pd = $null
    try { if ($script:ProtocolDefinition) { $pd = $script:ProtocolDefinition['values']['KARAR'] } } catch { $pd = $null }
    # #0372: the panel and the host bridge load this module without ortak.ps1. Read the decision values from their single definition
    # there; only that table is evaluated, ortak.ps1 is not run. No file: the values stay unknown. File present but values not
    # obtained (e.g. locked or half copied during a deployment): unknown too, and not cached, so the next call tries again.
    if (-not $script:ProtocolDefinition -and $PSScriptRoot -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'ortak.ps1'))) {
        try {
            $tanim = [regex]::Match([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'ortak.ps1'), [Text.Encoding]::UTF8), '(?ms)^\$script:ProtocolDefinition = (\[ordered\]@\{.*?^\})')
            if ($tanim.Success) { $pd = (& ([scriptblock]::Create($tanim.Groups[1].Value)))['values']['KARAR'] }
        } catch { $pd = $null }
        if (-not ($pd -is [System.Collections.IDictionary])) { $pd = $null; $damga = '' }
    }
    if ($pd) { foreach ($k in @($pd.Keys)) { $ciftler.Add(@('decision', [string]$k, [string]$pd[$k])) } }
    # first pass: legacy -> canonical (first wins); second pass: canonical names map to themselves
    foreach ($c in $ciftler) { $h = $degerler[$c[0]]; if (-not $h.forward.ContainsKey($c[1])) { $h.forward[$c[1]] = $c[2] }; if (-not $h.reverse.ContainsKey($c[2])) { $h.reverse[$c[2]] = $c[1] } }
    foreach ($c in $ciftler) { $h = $degerler[$c[0]]; if (-not $h.forward.ContainsKey($c[2])) { $h.forward[$c[2]] = $c[2] } }
    foreach ($en in @($genel.reverse.Keys)) { if (-not $genel.forward.ContainsKey($en)) { $genel.forward[$en] = $en } }
    $d = [pscustomobject]@{ version = [string]$sz.surum; fields = $alanlar; common = $genel; values = $degerler; fieldMaps = @{} }
    if (-not $Path) { $script:RecordDictionary = $d }
    $script:RecordDictionaryByPath.Remove($anahtar)
    if ($damga) {
        if ($script:RecordDictionaryByPath.Count -gt 16) { $script:RecordDictionaryByPath.Clear() }
        $script:RecordDictionaryByPath[$anahtar] = @{ taban = $damga; ozet = $ozet; dict = $d }
    }
    return $d
}

# Family of a record file from its name: task (gorevler\<id>\durum.json), settings, staff, floor, project, log (*.jsonl, context = base name).
function Resolve-RecordFamily([string]$Path) {
    $ad = ([IO.Path]::GetFileName([string]$Path)).ToLowerInvariant()
    if ($ad.EndsWith('.jsonl')) { return [pscustomobject]@{ family = 'log'; context = [IO.Path]::GetFileNameWithoutExtension($ad) } }
    $aile = ''
    switch ($ad) { 'durum.json' { $aile = 'task' } 'ayarlar.json' { $aile = 'settings' } 'kadro.json' { $aile = 'staff' } 'katlar.json' { $aile = 'floor' } 'projeler.json' { $aile = 'project' } }
    return [pscustomobject]@{ family = $aile; context = '' }
}

# Normalises a legacy (TR), canonical (EN) or mixed record. Returns record (canonical, schemaVersion 2 first) and diagnostics:
# conflicts (masked), unknownFields (paths), unknownValues (path, kind, hash), compatibilityReads, review, advanceable, writable.
# -Direction legacy: the reverse walk used by ConvertTo-LegacyRecord (input must be canonical).
function ConvertTo-CanonicalRecord {
    param($Record, [string]$Family = 'task', [string]$Context = '', $Dictionary = $null, [string]$Direction = 'canonical')
    if (-not $script:RecordFamilyDefinition.Contains($Family)) { throw "RecordFamilyUnknown: $Family" }
    $sozluk = $Dictionary; if ($null -eq $sozluk) { $sozluk = Get-RecordDictionary }
    $onekler = @($script:RecordFamilyDefinition[$Family] | ForEach-Object { if ($_.Contains('{name}')) { if ($Context) { $_.Replace('{name}', $Context) } } else { $_ } } | Where-Object { $_ })
    $onbellek = $Family + '|' + $Context
    $fm = $sozluk.fieldMaps[$onbellek]
    if ($null -eq $fm) {
        $fm = @{ forward = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)); reverse = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal))
            objects = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)); dynamic = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)) }
        [void]$fm.objects.Add('')
        foreach ($p in $onekler) {
            foreach ($e in $sozluk.fields) {
                if (-not $e.tr.StartsWith($p, [StringComparison]::Ordinal)) { continue }
                $ts = $e.tr.Substring($p.Length).Split('.'); $es = $e.en.Split('.')
                if ($ts.Count -ne $es.Count) { continue }
                $ebas = ''
                for ($i = 0; $i -lt $es.Count; $i++) {
                    $tAd = $ts[$i] -replace '\[\]$', ''; $eAd = $es[$i] -replace '\[\]$', ''
                    if ($eAd -ceq '{key}') { [void]$fm.dynamic.Add($ebas) }
                    else {
                        $k1 = $ebas + '|' + $tAd; if (-not $fm.forward.ContainsKey($k1)) { $fm.forward[$k1] = $eAd }
                        $k2 = $ebas + '|' + $eAd; if (-not $fm.reverse.ContainsKey($k2)) { $fm.reverse[$k2] = $tAd }
                    }
                    [void]$fm.objects.Add($ebas)
                    if ($ebas) { $ebas = $ebas + '.' + $es[$i] } else { $ebas = $es[$i] }
                }
            }
        }
        # A {key} entry makes a path a dynamic-key map (roles.{key}) only when that path has no named fields; next to named fields
        # (gorevler/*/durum.json:{key}) it is an inventory catch-all: other keys stay unknown and are flagged for review.
        # A role map (value context rolemap, e.g. settings roles) stays dynamic: its keys are role keys (rol-anahtari), the named
        # per-role entries (roller.gelistirici ...) are inventory samples of the same map, and all children use the {key} entries.
        $rolYol = $script:RecordValueContext[$Family]
        foreach ($dy in @($fm.dynamic)) {
            if ($rolYol.Contains($dy) -and [string]$rolYol[$dy] -ceq 'rolemap') { continue }
            $on = $dy + '|'
            if (@($fm.reverse.Keys | Where-Object { $_.StartsWith($on, [StringComparison]::Ordinal) }).Count -gt 0) { [void]$fm.dynamic.Remove($dy) }
        }
        foreach ($k in @($fm.reverse.Keys)) { if (-not $fm.forward.ContainsKey($k)) { $fm.forward[$k] = $k.Substring($k.IndexOf('|') + 1) } }
        $sozluk.fieldMaps[$onbellek] = $fm
    }
    $vc = $script:RecordValueContext[$Family]
    $geri = ($Direction -ceq 'legacy')
    $st = @{ conflicts = (New-Object 'System.Collections.Generic.List[object]'); unknownFields = (New-Object 'System.Collections.Generic.List[string]')
        unknownValues = (New-Object 'System.Collections.Generic.List[object]'); reads = 0; workflow = $false; sourceVersion = $null }
    $ozet = { param([string]$S) $sha = [Security.Cryptography.SHA256]::Create(); try { $b = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($S)) } finally { $sha.Dispose() }; return (-join ($b[0..5] | ForEach-Object { $_.ToString('x2') })) }
    $yolEkle = { param([string]$P, [string]$A) if ($P) { return $P + '.' + $A }; return $A }
    $nesneMi = { param($V) return (($V -is [System.Management.Automation.PSCustomObject]) -or ($V -is [System.Collections.IDictionary])) }
    # order-independent canonical JSON text (object keys sorted ordinally) for alias equality and masked hashes
    $kanon = {
        param($V)
        if ($null -eq $V) { return 'null' }
        if ($V -is [string]) { return (ConvertTo-Json -InputObject $V -Compress) }
        if ($V -is [System.Collections.IList]) { $p = New-Object 'System.Collections.Generic.List[string]'; foreach ($e in $V) { $p.Add((& $kanon $e)) }; return ('[' + ($p -join ',') + ']') }
        if (& $nesneMi $V) {
            $ad = @(); if ($V -is [System.Collections.IDictionary]) { $ad = @($V.Keys | ForEach-Object { [string]$_ }) } else { $ad = @($V.PSObject.Properties | ForEach-Object { [string]$_.Name }) }
            $dizi = [string[]]$ad; [Array]::Sort($dizi, [StringComparer]::Ordinal)
            $p = New-Object 'System.Collections.Generic.List[string]'
            foreach ($a in $dizi) { $dv = $null; if ($V -is [System.Collections.IDictionary]) { $dv = $V[$a] } else { $dv = $V.PSObject.Properties[$a].Value }; $p.Add((ConvertTo-Json -InputObject $a -Compress) + ':' + (& $kanon $dv)) }
            return ('{' + ($p -join ',') + '}')
        }
        return (ConvertTo-Json -InputObject $V -Compress)
    }
    $gez = {
        param($Node, [string]$Path, [int]$Depth, [bool]$Verbatim)
        if ($Depth -gt 30) { throw 'RecordTooDeep' }
        if ($null -eq $Node) { return @{ v = $null } }
        if ($Node -is [string]) {
            if ($Verbatim -or -not $vc.Contains($Path)) { return @{ v = $Node } }
            $tur = [string]$vc[$Path]; $h = $null
            if ($tur.StartsWith('value:', [StringComparison]::Ordinal) -or @('stage', 'role', 'decision') -ccontains $tur) { if ($sozluk.values.ContainsKey($tur)) { $h = $sozluk.values[$tur] } }
            if ($null -eq $h) { return @{ v = $Node } }
            if ($geri) { if ($h.reverse.ContainsKey($Node)) { return @{ v = $h.reverse[$Node] } }; return @{ v = $Node } }
            if ($h.forward.ContainsKey($Node)) { return @{ v = $h.forward[$Node] } }
            if ($Node -ne '') {
                $st.unknownValues.Add([pscustomobject]@{ path = $Path; kind = $tur; hash = (& $ozet $Node) })
                if ($tur -ceq 'stage') { $st['workflow'] = $true }
            }
            return @{ v = $Node }
        }
        if ($Node -is [System.Collections.IList]) {
            $liste = New-Object 'System.Collections.Generic.List[object]'
            foreach ($e in $Node) { $r = & $gez $e ($Path + '[]') ($Depth + 1) $Verbatim; $liste.Add($r.v) }
            return @{ v = $liste.ToArray() }
        }
        if (-not (& $nesneMi $Node)) { return @{ v = $Node } }
        if ($Verbatim -or -not $fm.objects.Contains($Path)) { if ($Depth -gt 0) { return @{ v = $Node } } }
        $ozellik = New-Object 'System.Collections.Generic.List[object]'
        if ($Node -is [System.Collections.IDictionary]) { foreach ($k in @($Node.Keys)) { $ozellik.Add(@([string]$k, $Node[$k])) } }
        else { foreach ($p in @($Node.PSObject.Properties)) { $ozellik.Add(@([string]$p.Name, $p.Value)) } }
        $dinamik = $fm.dynamic.Contains($Path)
        $rolHarita = ($vc.Contains($Path) -and [string]$vc[$Path] -ceq 'rolemap')
        $cikti = New-Object System.Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
        $ilkAd = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
        $ilkHam = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
        $ekHam = New-Object 'System.Collections.Generic.List[object]'
        foreach ($oz in $ozellik) {
            $ad = [string]$oz[0]; $deger = $oz[1]
            if ($Depth -eq 0 -and $ad -ceq 'schemaVersion') { $st['sourceVersion'] = $deger; continue }
            $hedef = $null; $bilinmeyen = $false; $cocuk = ''
            if ($dinamik) {
                $hedef = $ad
                if ($rolHarita) {
                    $rk = $sozluk.values['roleKey']
                    if ($geri) { if ($rk.reverse.ContainsKey($ad)) { $hedef = $rk.reverse[$ad] } }
                    elseif ($rk.forward.ContainsKey($ad)) { $hedef = $rk.forward[$ad] }
                    else { $st.unknownValues.Add([pscustomobject]@{ path = (& $yolEkle $Path '{key}'); kind = 'roleKey'; hash = (& $ozet $ad) }) }
                }
                $cocuk = & $yolEkle $Path '{key}'
            } else {
                $k = $Path + '|' + $ad
                if ($geri) {
                    if ($fm.reverse.ContainsKey($k)) { $hedef = $fm.reverse[$k] } elseif ($genel.reverse.ContainsKey($ad)) { $hedef = $genel.reverse[$ad] } else { $hedef = $ad; $bilinmeyen = $true }
                    $cocuk = & $yolEkle $Path $ad
                } else {
                    if ($fm.forward.ContainsKey($k)) { $hedef = $fm.forward[$k] } elseif ($genel.forward.ContainsKey($ad)) { $hedef = $genel.forward[$ad] }
                    if ($null -eq $hedef) { $hedef = $ad; $bilinmeyen = $true; $st.unknownFields.Add((& $yolEkle $Path $ad)) }
                    $cocuk = & $yolEkle $Path $hedef
                }
            }
            $r = & $gez $deger $cocuk ($Depth + 1) $bilinmeyen
            if ($cikti.Contains($hedef)) {
                $a = & $kanon $cikti[$hedef]; $b = & $kanon $r.v
                if ([string]::Equals($a, $b, [StringComparison]::Ordinal)) {
                    $st['reads'] = [int]$st['reads'] + 1
                    if ($ad -ceq $hedef) { $cikti[$hedef] = $r.v }
                } else {
                    $st.conflicts.Add([pscustomobject]@{ path = $cocuk; kind = 'alias'; first = $ilkAd[$hedef]; second = $ad; firstHash = (& $ozet $a); secondHash = (& $ozet $b) })
                    # keep both source values under their own names; the record is not writable
                    if ($ad -cne $hedef) { $ekHam.Add(@($ad, $deger)) }
                    else { $ekHam.Add(@([string]$ilkAd[$hedef], $ilkHam[$hedef])); $cikti[$hedef] = $r.v }
                }
            } else { $cikti[$hedef] = $r.v; $ilkAd[$hedef] = $ad; $ilkHam[$hedef] = $deger }
        }
        $o = [pscustomobject]@{}
        if ($Depth -eq 0 -and -not $geri) { $o.PSObject.Properties.Add((New-Object Management.Automation.PSNoteProperty('schemaVersion', 2))) }
        foreach ($k in @($cikti.Keys)) { $o.PSObject.Properties.Add((New-Object Management.Automation.PSNoteProperty([string]$k, $cikti[$k]))) }
        foreach ($e in $ekHam) { if (-not $o.PSObject.Properties[[string]$e[0]]) { $o.PSObject.Properties.Add((New-Object Management.Automation.PSNoteProperty([string]$e[0], $e[1]))) } }
        return @{ v = $o }
    }
    $genel = $sozluk.common
    if ($null -eq $Record -or -not (& $nesneMi $Record)) { throw 'RecordNotObject' }
    $sonuc = & $gez $Record '' 0 $false
    $surum = 1; $surumTamam = $true
    if ($null -ne $st.sourceVersion) { $n = 0; if ([int]::TryParse([string]$st.sourceVersion, [ref]$n)) { $surum = $n } else { $surumTamam = $false } }
    if ($surum -gt 2 -or $surum -lt 1) { $surumTamam = $false }
    if (-not $geri) { $script:RecordCompatibilityReads += $st.reads }
    $inceleme = ($st.conflicts.Count -gt 0 -or $st.unknownFields.Count -gt 0 -or $st.unknownValues.Count -gt 0 -or -not $surumTamam)
    return [pscustomobject]@{
        record = $sonuc.v; family = $Family; dictionaryVersion = $sozluk.version; sourceSchemaVersion = $surum; versionSupported = $surumTamam
        conflicts = $st.conflicts.ToArray(); unknownFields = $st.unknownFields.ToArray(); unknownValues = $st.unknownValues.ToArray(); compatibilityReads = $st.reads
        review = $inceleme; advanceable = ($surumTamam -and $st.conflicts.Count -eq 0 -and -not $st.workflow); writable = ($surumTamam -and $st.conflicts.Count -eq 0)
    }
}

# Transient legacy (TR) view for unchanged consumers. Records without schemaVersion are returned as they are (fast path, no dictionary).
# A conflicted, unsupported-version or unreadable-dictionary record is returned raw (Test-RecordAdvanceable keeps it out of the flow).
function ConvertTo-LegacyRecord {
    param($Record, [string]$Family = 'task', [string]$Context = '', $Dictionary = $null)
    if ($null -eq $Record) { return $null }
    $surumVar = $false
    if ($Record -is [System.Collections.IDictionary]) { $surumVar = $Record.Contains('schemaVersion') } else { $surumVar = [bool]$Record.PSObject.Properties['schemaVersion'] }
    if (-not $surumVar) { return $Record }
    try {
        $n = ConvertTo-CanonicalRecord $Record $Family $Context $Dictionary
        if (-not $n.writable) { return $Record }
        $g = ConvertTo-CanonicalRecord $n.record $Family $Context $Dictionary 'legacy'
        return $g.record
    } catch { return $Record }
}

# Advancement guard for the workflow: legacy records (no schemaVersion) keep today's behaviour; canonical records advance only when they
# have no alias conflict, a supported schemaVersion and a known workflow stage. If the dictionary cannot be read the answer is $false.
function Test-RecordAdvanceable($Record, [string]$Family = 'task') {
    if ($null -eq $Record) { return $false }
    $surumVar = $false
    if ($Record -is [System.Collections.IDictionary]) { $surumVar = $Record.Contains('schemaVersion') } else { $surumVar = [bool]$Record.PSObject.Properties['schemaVersion'] }
    if (-not $surumVar) { return $true }
    try { return [bool](ConvertTo-CanonicalRecord $Record $Family).advanceable } catch { return $false }
}

# Reads one JSON record file. Never changes the file. Returns ok, error (missing | invalidJson | unknownFamily), hash (SHA256 of the bytes
# read, for Write-RecordFile -ExpectedHash), raw, record (canonical), diagnostics, backupPath and backupValid (invalid JSON only).
function Read-RecordFile {
    param([string]$Path, [string]$Family = '', [string]$Context = '', $Dictionary = $null)
    $sonuc = [pscustomobject]@{ ok = $false; error = ''; path = $Path; hash = ''; raw = $null; record = $null; diagnostics = $null; backupPath = ''; backupValid = $false }
    if (-not $Family) { $rf = Resolve-RecordFamily $Path; $Family = $rf.family; if (-not $Context) { $Context = $rf.context } }
    if (-not $Family) { $sonuc.error = 'unknownFamily'; return $sonuc }
    if (-not (Test-Path -LiteralPath $Path)) { $sonuc.error = 'missing'; $sonuc.hash = 'absent'; return $sonuc }
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms); $bayt = $ms.ToArray() } finally { $fs.Dispose() }
    $sha = [Security.Cryptography.SHA256]::Create(); try { $sonuc.hash = -join ($sha.ComputeHash($bayt) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    $metin = [Text.Encoding]::UTF8.GetString($bayt).TrimStart([char]0xFEFF)
    $ham = $null
    try { if ($metin.Trim()) { $ham = $metin | ConvertFrom-Json } } catch { $ham = $null }
    if ($null -eq $ham -or -not (($ham -is [System.Management.Automation.PSCustomObject]) -or ($ham -is [System.Collections.IDictionary]))) {
        $sonuc.error = 'invalidJson'
        $bak = $Path + '.bak'
        if (Test-Path -LiteralPath $bak) {
            $sonuc.backupPath = $bak
            try { $bm = [IO.File]::ReadAllText($bak, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF); if ($bm.Trim()) { $null = $bm | ConvertFrom-Json; $sonuc.backupValid = $true } } catch { $sonuc.backupValid = $false }
        }
        return $sonuc
    }
    $n = ConvertTo-CanonicalRecord $ham $Family $Context $Dictionary
    $sonuc.ok = $true; $sonuc.raw = $ham; $sonuc.record = $n.record; $sonuc.diagnostics = $n
    return $sonuc
}

# Writes a record as canonical schemaVersion 2 (legacy, canonical or legacy-view input). Refuses conflicts (error conflict, masked report),
# unsupported versions and stale writes (-ExpectedHash: hash from Read-RecordFile, or 'absent' for a new file). Under a per-file mutex:
# unique temporary file in the same directory, read-back validation, atomic replace (previous version kept as .bak).
function Write-RecordFile {
    param([string]$Path, $Record, [string]$Family = '', [string]$ExpectedHash = '', [string]$Context = '', $Dictionary = $null, [switch]$IptaliKaldir)
    $sonuc = [pscustomobject]@{ ok = $false; error = ''; path = $Path; hash = ''; previousHash = ''; conflicts = @(); report = '' }
    try {
    if (-not $Family) { $rf = Resolve-RecordFamily $Path; $Family = $rf.family; if (-not $Context) { $Context = $rf.context } }
    if (-not $Family -or $Family -ceq 'log') { $sonuc.error = 'unknownFamily'; return $sonuc }
    try { $n = ConvertTo-CanonicalRecord $Record $Family $Context $Dictionary } catch { $sonuc.error = 'normalizationFailed'; $sonuc.report = [string]$_.Exception.Message; return $sonuc }
    if ($n.conflicts.Count -gt 0) {
        $sonuc.error = 'conflict'; $sonuc.conflicts = $n.conflicts
        $sonuc.report = 'record conflict (' + $Family + '): ' + ((@($n.conflicts) | ForEach-Object { '{0} [{1}/{2}]' -f $_.path, $_.firstHash, $_.secondHash }) -join '; ')
        return $sonuc
    }
    if (-not $n.versionSupported) { $sonuc.error = 'unsupportedVersion'; return $sonuc }
    $metin = ConvertTo-Json -InputObject $n.record -Depth 32
    try { $null = $metin | ConvertFrom-Json } catch { $sonuc.error = 'serializationFailed'; return $sonuc }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $kimlik = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([IO.Path]::GetFullPath($Path)).ToLowerInvariant()))[0..7] | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    # Task writers share Gorev-Kaydet's short lock, including standalone record consumers. The absolute path includes the
    # floor identity, so Comms writing another floor uses that floor's lock too. Order: task lock, then record-file lock.
    $taskLock = $null
    if ($Family -eq 'task') {
        $taskLock = New-Object Threading.Mutex($false, ('Local\AIEkipGorevKayit_' + $kimlik))
        $taskAcquired = $false
        try { $taskAcquired = $taskLock.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $taskAcquired = $true }
        if (-not $taskAcquired) { $taskLock.Dispose(); $sonuc.error = 'lockTimeout'; return $sonuc }
    }
    try {
    $m = New-Object Threading.Mutex($false, ('Local\AIEkipRecord_' + $kimlik))
    $al = $false
    try { $al = $m.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $al = $true }
    if (-not $al) { $m.Dispose(); $sonuc.error = 'lockTimeout'; return $sonuc }
    $u8 = New-Object Text.UTF8Encoding $false
    $ozet = { param([string]$Y) $s = [Security.Cryptography.SHA256]::Create(); try { $fs = New-Object IO.FileStream($Y, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)); try { return (-join ($s.ComputeHash($fs) | ForEach-Object { $_.ToString('x2') })) } finally { $fs.Dispose() } } finally { $s.Dispose() } }
    $tmp = '{0}.{1}.{2}.tmp' -f $Path, $PID, ([guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        $simdiki = 'absent'; if (Test-Path -LiteralPath $Path) { $simdiki = & $ozet $Path }
        $sonuc.previousHash = $simdiki
        if ($Family -eq 'task' -and -not $IptaliKaldir -and $simdiki -ne 'absent') {
            $diskTask = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
            # Check both representations; an ambiguous mixed record must never erase a cancellation either.
            if (([string]$diskTask.asama -eq 'iptal' -or [string]$diskTask.stage -eq 'cancelled') -and [string]$n.record.stage -ne 'cancelled') {
                $sonuc.error = 'iptal_korundu'; return $sonuc
            }
        }
        if ($ExpectedHash -and $ExpectedHash -cne $simdiki) { $sonuc.error = 'stale'; return $sonuc }
        [IO.File]::WriteAllText($tmp, $metin, $u8)
        $null = [IO.File]::ReadAllText($tmp, $u8) | ConvertFrom-Json
        if ($script:RecordWriteFaultHook) { & $script:RecordWriteFaultHook $tmp }
        for ($i = 0; ; $i++) {
            try {
                if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp, $Path, ($Path + '.bak')) } else { [IO.File]::Move($tmp, $Path) }
                break
            } catch [IO.IOException], [UnauthorizedAccessException] {
                if ($i -ge 6) { throw }
                Start-Sleep -Milliseconds (50 * ($i + 1))
            }
        }
        $sonuc.hash = & $ozet $Path
        $sonuc.ok = $true
    } catch {
        $sonuc.error = 'writeFailed'; $sonuc.report = [string]$_.Exception.Message
    } finally {
        try { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } } catch { }
        try { $m.ReleaseMutex() } catch { }
        $m.Dispose()
    }
    return $sonuc
    } finally {
        if ($taskLock) { try { $taskLock.ReleaseMutex() } finally { $taskLock.Dispose() } }
    }
    } catch {
        $sonuc.ok = $false; $sonuc.error = 'writeFailed'; $sonuc.report = [string]$_.Exception.Message
        return $sonuc
    }
}

# Reads a JSONL log: every line in file order with its line number; a line that is not a JSON object is reported (invalidJson) with its
# raw text and is not presented as processed. Event identities (id) and order are kept; the file is not changed.
function Read-RecordLog {
    param([string]$Path, [string]$Context = '', $Dictionary = $null)
    $sonuc = [pscustomobject]@{ ok = $false; error = ''; path = $Path; entries = @(); invalidCount = 0 }
    if (-not $Context) { $Context = (Resolve-RecordFamily $Path).context }
    if (-not (Test-Path -LiteralPath $Path)) { $sonuc.error = 'missing'; return $sonuc }
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true); $metin = $sr.ReadToEnd() } finally { $fs.Dispose() }
    $liste = New-Object 'System.Collections.Generic.List[object]'
    $satirlar = $metin -split "`n"
    for ($i = 0; $i -lt $satirlar.Count; $i++) {
        $s = $satirlar[$i].TrimEnd("`r")
        if (-not $s.Trim()) { continue }
        $ham = $null; try { $ham = $s | ConvertFrom-Json } catch { $ham = $null }
        if ($null -eq $ham -or -not ($ham -is [System.Management.Automation.PSCustomObject])) {
            $sonuc.invalidCount++
            $liste.Add([pscustomobject]@{ line = $i + 1; ok = $false; error = 'invalidJson'; raw = $s; record = $null; diagnostics = $null }); continue
        }
        $n = ConvertTo-CanonicalRecord $ham 'log' $Context $Dictionary
        $liste.Add([pscustomobject]@{ line = $i + 1; ok = $true; error = ''; raw = $ham; record = $n.record; diagnostics = $n })
    }
    $sonuc.entries = $liste.ToArray(); $sonuc.ok = $true
    return $sonuc
}

# Appends one canonical event (schemaVersion 2) to a JSONL log under the per-file mutex, in one write. A conflicted event is refused.
# If the previous write was cut short (no final line break) a line break is written first, so the partial line stays a separate line.
function Add-RecordLog {
    param([string]$Path, $Record, [string]$Context = '', $Dictionary = $null)
    $sonuc = [pscustomobject]@{ ok = $false; error = ''; path = $Path; conflicts = @(); report = '' }
    if (-not $Context) { $Context = (Resolve-RecordFamily $Path).context }
    try { $n = ConvertTo-CanonicalRecord $Record 'log' $Context $Dictionary } catch { $sonuc.error = 'normalizationFailed'; return $sonuc }
    if ($n.conflicts.Count -gt 0) {
        $sonuc.error = 'conflict'; $sonuc.conflicts = $n.conflicts
        $sonuc.report = 'record conflict (log): ' + ((@($n.conflicts) | ForEach-Object { '{0} [{1}/{2}]' -f $_.path, $_.firstHash, $_.secondHash }) -join '; ')
        return $sonuc
    }
    $satir = ConvertTo-Json -InputObject $n.record -Depth 32 -Compress
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $kimlik = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([IO.Path]::GetFullPath($Path)).ToLowerInvariant()))[0..7] | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    $m = New-Object Threading.Mutex($false, ('Local\AIEkipRecord_' + $kimlik))
    $al = $false
    try { $al = $m.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $al = $true }
    if (-not $al) { $m.Dispose(); $sonuc.error = 'lockTimeout'; return $sonuc }
    try {
        $on = ''
        if (Test-Path -LiteralPath $Path) {
            $fi = New-Object IO.FileInfo($Path)
            if ($fi.Length -gt 0) {
                $fr = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                try { [void]$fr.Seek(-1, [IO.SeekOrigin]::End); if ($fr.ReadByte() -ne 10) { $on = "`n" } } finally { $fr.Dispose() }
            }
        }
        $bayt = (New-Object Text.UTF8Encoding $false).GetBytes($on + $satir + "`n")
        $fw = New-Object IO.FileStream($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
        try { $fw.Write($bayt, 0, $bayt.Length); $fw.Flush() } finally { $fw.Dispose() }
        $sonuc.ok = $true
    } catch { $sonuc.error = 'writeFailed'; $sonuc.report = [string]$_.Exception.Message }
    finally { try { $m.ReleaseMutex() } catch { }; $m.Dispose() }
    return $sonuc
}

# Rollback floor (ADR-01: never roll code back below the last release that reads schemaVersion 2). Given a deployment record
# (durum\son-canliya-alim.json), returns '' when the rollback is allowed, otherwise the reason. Blocked only when the rollback would remove
# this module (added by that deployment, or an older ortak.ps1 without it) while canonical writes are enabled or a task record already
# carries schemaVersion 2 or more. Reads only the first bytes of task records; writes nothing.
function Test-RecordRollbackFloor($Deployment) {
    if ($null -eq $Deployment) { return '' }
    $kaybolur = (@($Deployment.eklenen) -contains 'record-compat.ps1')
    if (-not $kaybolur -and (@($Deployment.degisen) -contains 'ortak.ps1')) {
        $eski = Join-Path ([string]$Deployment.yedek) 'ortak.ps1'
        if ((Test-Path -LiteralPath $eski) -and -not ([IO.File]::ReadAllText($eski).Contains('record-compat.ps1'))) { $kaybolur = $true }
    }
    if (-not $kaybolur) { return '' }
    $etkin = $false
    try { if ($script:Ayar -and $script:Ayar.PSObject.Properties['recordSchemaVersion'] -and [int]$script:Ayar.recordSchemaVersion -ge 2) { $etkin = $true } } catch { $etkin = $false }
    $v2 = $false
    if (-not $etkin) {
        $koklar = @()
        if ($script:Kok) { $koklar += [string]$script:Kok }
        if (Get-Command Katlar-Oku -ErrorAction SilentlyContinue) { foreach ($kt in @(Katlar-Oku)) { try { $koklar += [string](Kat-Koku $kt) } catch { } } }
        foreach ($taban in @($koklar | Where-Object { $_ } | Select-Object -Unique)) {
            $gk = Join-Path $taban 'gorevler'
            if (-not (Test-Path -LiteralPath $gk)) { continue }
            foreach ($d in @(Get-ChildItem -LiteralPath $gk -Directory -ErrorAction SilentlyContinue)) {
                $f = Join-Path $d.FullName 'durum.json'
                if (-not (Test-Path -LiteralPath $f)) { continue }
                $bas = ''
                try { $fs = New-Object IO.FileStream($f, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)); try { $b = New-Object byte[] 512; $n = $fs.Read($b, 0, 512); $bas = [Text.Encoding]::UTF8.GetString($b, 0, $n) } finally { $fs.Dispose() } } catch { $bas = '' }
                if ($bas -match '"schemaVersion"\s*:\s*([2-9]|[1-9][0-9])') { $v2 = $true; break }
            }
            if ($v2) { break }
        }
    }
    if ($etkin -or $v2) { return 'Rollback blocked: it would remove the schemaVersion 2 reader (record-compat.ps1) while canonical records are enabled or present; roll forward or restore the v2-compatible release instead.' }
    return ''
}
