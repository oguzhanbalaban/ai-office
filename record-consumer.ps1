<#
record-consumer.ps1 - E05b (#0286): consumer side of the record compatibility boundary (ADR-01; names: 02-sozluk.json 2.9).

Engine, panel and host consumers read records of the six ADR-01 families (task, settings, staff, floor, project, log) through
this module instead of reading Turkish JSON fields straight from disk. It builds only on record-compat.ps1 (E05a) and, for the
role model, on the agent manifest service (ajan-manifesti.ps1). It never writes a record.
  - Read-RecordView:        Read-RecordFile, with .bak fallback for missing/invalid JSON, then validated legacy (TR) view.
                            Unversioned EN and mixed records are normalized too. No raw fallback on missing dependencies.
                            Cold-read fast path: an unversioned record proven to be its own legacy view (token scan + stage
                            values) is returned without the two walks; everything else takes the full validated path.
  - Get-RecordRequestShape: validates the marker against the route's authoritative shape; absent marker uses the route default.
                            Empty, duplicate, unsupported or conflicting markers are invalid (caller answers 400).
  - Select-RecordShape:     a record in the requested response shape (legacy or en).
  - Test-RecordLanguage, Test-RecordSchemaVersion, Test-RecordIdentity: three separate per-consumer checks; none calls another.
  - Resolve-RoleModel:      a role key bound to its staff entry, prompt file and agent manifest entry as one model, read under the
                            manifest writer lock; any missing or mismatched binding throws one error and returns nothing.
                            Production callers: Rol-Talimati (prompt) and Ajan-Cagir (provider chain) for manifest-backed roles.
Top level: only function definitions (loaded by ortak.ps1 and ofis\ofis.ps1; the main loop reloads it).
#>

# Shared-access E05a reader plus legacy view. Only parse/missing errors may fall back to .bak; semantic failures stop the read.
# A missing module/dictionary fails explicitly. Unknown non-workflow data is retained without changing the source file.
function Read-RecordView {
    param([string]$Path, [string]$Family = '', [string]$Context = '', $Dictionary = $null)
    if (-not $Path) { return $null }
    foreach ($ad in @('Read-RecordFile', 'ConvertTo-CanonicalRecord', 'Resolve-RecordFamily')) {
        if (-not (Get-Command $ad -CommandType Function -ErrorAction SilentlyContinue)) { throw 'RecordBoundaryUnavailable' }
    }
    if (-not $Family) { $rf = Resolve-RecordFamily $Path; $Family = [string]$rf.family; if (-not $Context) { $Context = [string]$rf.context } }
    if (-not $Family -or $Family -ceq 'log') { throw 'RecordFamilyUnknown' }
    if ($null -eq $Dictionary) {
        try { $Dictionary = Get-RecordDictionary }
        catch {
            if (-not ([string]$_.Exception.Message).StartsWith('RecordDictionaryMissing', [StringComparison]::Ordinal)) { throw }
            # Dictionary not deployed (legacy sandboxes, half-deployed code): only unversioned records are read, exactly as before
            # E05b (#0273 readers converted only versioned records). A versioned record still fails; nothing is normalised or written.
            foreach ($aday in @($Path, ($Path + '.bak'))) {
                if (-not (Test-Path -LiteralPath $aday)) { continue }
                $ham = $null
                try {
                    $fs = New-Object IO.FileStream($aday, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                    try { $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true); $ham = $sr.ReadToEnd() | ConvertFrom-Json } finally { $fs.Dispose() }
                } catch { $ham = $null }
                if ($null -eq $ham) { continue }
                if ($ham.PSObject.Properties['schemaVersion']) { throw 'RecordDictionaryMissing' }
                return $ham
            }
            return $null
        }
    }
    # Cold-read fast path (#0286 round 6; the panel reads every task once per change). An unversioned record whose JSON text holds
    # no name or value token that the round trip would change (canonical names, secondary legacy aliases, values whose reverse
    # differs) and whose stage values (the family's stage paths) are all known IS its own legacy view: the canonical walk would
    # report no alias conflict (two source names can reach one target only through a changing name), version 1 and no unknown
    # stage, and the reverse walk would rebuild the same names and values. Such a record is returned as read; any other record,
    # or any doubt (escapes that cannot be decoded, a token match, an unknown or non-mapped stage), takes the full path below,
    # which reads the same candidate again (primary, else .bak) and validates exactly as before.
    $kimlik = $Dictionary.fieldMaps[$Family + '|' + $Context + '|legacyIdentity']
    if ($null -eq $kimlik) {
        [void](ConvertTo-CanonicalRecord ([pscustomobject]@{}) $Family $Context $Dictionary)
        $fmK = $Dictionary.fieldMaps[$Family + '|' + $Context]
        $genelK = $Dictionary.common
        $degisen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $geriAd = {
            param([string]$Ust, [string]$Hedef)
            if ($fmK.reverse.ContainsKey($Ust + '|' + $Hedef)) { return $fmK.reverse[$Ust + '|' + $Hedef] }
            if ($genelK.reverse.ContainsKey($Hedef)) { return $genelK.reverse[$Hedef] }
            return $Hedef
        }
        foreach ($k in @($fmK.forward.Keys)) {
            $i = $k.IndexOf('|'); $ad = $k.Substring($i + 1)
            if ((& $geriAd $k.Substring(0, $i) $fmK.forward[$k]) -cne $ad) { [void]$degisen.Add($ad) }
        }
        foreach ($ust in @($fmK.objects)) {
            foreach ($ad in @($genelK.forward.Keys)) {
                if ($fmK.forward.ContainsKey($ust + '|' + $ad)) { continue }
                if ((& $geriAd $ust $genelK.forward[$ad]) -cne $ad) { [void]$degisen.Add($ad) }
            }
        }
        foreach ($k in @($fmK.reverse.Keys)) { $ad = $k.Substring($k.IndexOf('|') + 1); if ([string]$fmK.reverse[$k] -cne $ad) { [void]$degisen.Add($ad) } }
        foreach ($ad in @($genelK.reverse.Keys)) { if ([string]$genelK.reverse[$ad] -cne $ad) { [void]$degisen.Add($ad) } }
        foreach ($h in @($Dictionary.values.Values)) {
            foreach ($t in @($h.forward.Keys)) { $e = $h.forward[$t]; $g = $e; if ($h.reverse.ContainsKey($e)) { $g = $h.reverse[$e] }; if ($g -cne $t) { [void]$degisen.Add($t) } }
            foreach ($e in @($h.reverse.Keys)) { if ([string]$h.reverse[$e] -cne $e) { [void]$degisen.Add($e) } }
        }
        # Same language as '"(?:tok1|tok2|...)"', built as a prefix tree: a flat alternation of several hundred tokens is tried
        # branch by branch at every quote of the record (the measured cold-read cost); the tree tries one branch per character,
        # and the first-character lookahead rejects closing quotes in one step.
        $desen = $null
        $kok = @{ son = $false; cocuk = [System.Collections.Generic.Dictionary[char,object]]::new() }
        foreach ($t in $degisen) {
            if (-not $t) { continue }
            $d = $kok
            foreach ($c in ([string]$t).ToCharArray()) {
                if (-not $d.cocuk.ContainsKey($c)) { $d.cocuk[$c] = @{ son = $false; cocuk = [System.Collections.Generic.Dictionary[char,object]]::new() } }
                $d = $d.cocuk[$c]
            }
            $d.son = $true
        }
        if ($kok.cocuk.Count -gt 0) {
            $yaz = {
                param($n)
                $alt = [System.Collections.Generic.List[string]]::new()
                foreach ($c in @($n.cocuk.Keys)) { $alt.Add([regex]::Escape([string]$c) + (& $yaz $n.cocuk[$c])) }
                if ($alt.Count -eq 0) { return '' }
                if ($n.son) { $alt.Add('') }
                if ($alt.Count -eq 1) { return $alt[0] }
                return '(?:' + ($alt -join '|') + ')'
            }
            $sinif = (@($kok.cocuk.Keys) | ForEach-Object { if ('\]^-['.IndexOf([char]$_) -ge 0) { '\' + [string]$_ } else { [string]$_ } }) -join ''
            $desen = New-Object Text.RegularExpressions.Regex(('"(?=[' + $sinif + '])' + (& $yaz $kok) + '"'), [Text.RegularExpressions.RegexOptions]::CultureInvariant)
        }
        $asamaYollari = @()
        $vcTum = $script:RecordValueContext
        if ($vcTum -and $vcTum.Contains($Family)) { $asamaYollari = @($vcTum[$Family].Keys | Where-Object { [string]$vcTum[$Family][$_] -ceq 'stage' } | ForEach-Object { [string]$_ }) }
        # the fast path needs the value-context table and the stage map; without them every record takes the full path
        $kullan = ($null -ne $vcTum -and $Dictionary.values.ContainsKey('stage') -and -not (@($asamaYollari) -match '\{key\}'))
        $kimlik = @{ desen = $desen; asamaYollari = $asamaYollari; kullan = $kullan; fm = $fmK }
        $Dictionary.fieldMaps[$Family + '|' + $Context + '|legacyIdentity'] = $kimlik
    }
    if ($kimlik.kullan) {
        foreach ($aday in @($Path, ($Path + '.bak'))) {
            if (-not (Test-Path -LiteralPath $aday)) { continue }
            $metin = ''; $ham = $null
            # an I/O failure is not a parse failure: the full path reproduces it (no silent switch to the backup here)
            try {
                $fs = New-Object IO.FileStream($aday, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms); $metin = [Text.Encoding]::UTF8.GetString($ms.ToArray()).TrimStart([char]0xFEFF) } finally { $fs.Dispose() }
            } catch { break }
            try { if ($metin.Trim()) { $ham = $metin | ConvertFrom-Json } } catch { $ham = $null }
            if (-not ($ham -is [System.Management.Automation.PSCustomObject])) { continue }   # invalid: the next candidate, as below
            if ($ham.PSObject.Properties['schemaVersion']) { break }
            $tara = $metin
            if ($tara.IndexOf([char]92) -ge 0) { try { $tara = [regex]::Unescape($tara) } catch { break } }
            if ($null -ne $kimlik.desen -and $kimlik.desen.IsMatch($tara)) { break }
            $sorun = $false
            $fmK = $kimlik.fm; $genelK = $Dictionary.common; $asamaH = $Dictionary.values['stage']
            foreach ($yol in $kimlik.asamaYollari) {
                $dugum = New-Object 'System.Collections.Generic.List[object]'; $dugum.Add($ham); $ust = ''
                foreach ($parca in $yol.Split('.')) {
                    $dizi = $parca.EndsWith('[]'); $ad = $parca; if ($dizi) { $ad = $parca.Substring(0, $parca.Length - 2) }
                    $eski = $ad
                    if ($fmK.reverse.ContainsKey($ust + '|' + $ad)) { $eski = $fmK.reverse[$ust + '|' + $ad] } elseif ($genelK.reverse.ContainsKey($ad)) { $eski = $genelK.reverse[$ad] }
                    $yeni = New-Object 'System.Collections.Generic.List[object]'
                    foreach ($n in $dugum) {
                        if (-not ($n -is [System.Management.Automation.PSCustomObject])) { continue }
                        $p = $n.PSObject.Properties[$eski]; if (-not $p) { continue }
                        if (-not $dizi) { $yeni.Add($p.Value) } elseif ($p.Value -is [System.Collections.IList]) { foreach ($e in $p.Value) { $yeni.Add($e) } }
                    }
                    if ($ust) { $ust = $ust + '.' + $parca } else { $ust = $parca }
                    $dugum = $yeni
                }
                foreach ($v in $dugum) { if ($v -is [string] -and $v -ne '' -and -not $asamaH.forward.ContainsKey($v)) { $sorun = $true } }
            }
            if ($sorun) { break }
            return $ham
        }
    }
    $lu = $null
    foreach ($aday in @($Path, ($Path + '.bak'))) {
        if (-not (Test-Path -LiteralPath $aday)) { continue }
        $lu = Read-RecordFile $aday $Family $Context $Dictionary
        if ($lu.ok) { break }
        if ($lu.error -cne 'invalidJson' -and $lu.error -cne 'missing') { throw 'RecordReadFailed' }
    }
    if ($null -eq $lu -or -not $lu.ok) { return $null }
    $n = $lu.diagnostics
    if (-not (Test-RecordSchemaVersion $lu.raw).ok -or -not $n.versionSupported) { throw 'RecordSchemaUnsupported' }
    if ($n.conflicts.Count -gt 0) { throw 'RecordAliasConflict' }
    if (-not $n.advanceable) { throw 'RecordWorkflowUnknown' }
    # Every record not proven above traverses the canonical model, including records without a schema marker.
    return (ConvertTo-CanonicalRecord $n.record $Family $Context $Dictionary 'legacy').record
}

# Route contract + optional exact marker. Only absent, or the route's exact version, is valid; supplied values are never returned.
function Get-RecordRequestShape {
    param([AllowNull()][object]$Marker = $null, [ValidateSet('legacy', 'en')][string]$Shape = 'legacy')
    # Shape comes from the authoritative route table. A marker cannot change a route's DTO contract.
    if ($null -eq $Marker -or ($Marker -is [string] -and (($Shape -ceq 'legacy' -and $Marker -ceq '1') -or ($Shape -ceq 'en' -and $Marker -ceq '2')))) {
        return [pscustomobject]@{ ok = $true; shape = $Shape; schemaVersion = $(if ($Shape -ceq 'en') { 2 } else { 1 }); error = '' }
    }
    return [pscustomobject]@{ ok = $false; shape = ''; schemaVersion = 0; error = 'invalidSchemaMarker' }
}

# Validated response shape. Unknown fields survive; unknown enums, conflicts and unsupported versions cannot become successful DTOs.
function Select-RecordShape {
    param($Record, [string]$Shape = 'legacy', [string]$Family = 'task', [string]$Context = '', [int]$SchemaVersion = 0)
    if ($Shape -cne 'legacy' -and $Shape -cne 'en') { throw 'RecordShapeUnknown' }
    if ($SchemaVersion -ne 0 -and $SchemaVersion -ne $(if ($Shape -ceq 'en') { 2 } else { 1 })) { throw 'RecordSchemaUnsupported' }
    if ($null -eq $Record) { return $null }
    if (-not (Get-Command ConvertTo-CanonicalRecord -CommandType Function -ErrorAction SilentlyContinue)) { throw 'RecordBoundaryUnavailable' }
    if (-not (Test-RecordSchemaVersion $Record).ok) { throw 'RecordSchemaUnsupported' }
    $n = ConvertTo-CanonicalRecord $Record $Family $Context
    if (-not $n.versionSupported) { throw 'RecordSchemaUnsupported' }
    if ($n.conflicts.Count -gt 0) { throw 'RecordAliasConflict' }
    if ($n.unknownValues.Count -gt 0) { throw 'RecordEnumUnknown' }
    if ($Shape -ceq 'legacy') { return (ConvertTo-CanonicalRecord $n.record $Family $Context $null 'legacy').record }
    return $n.record
}

# Language check: top-level field names against the dictionary of the family. legacy-only names -> tr, canonical-only -> en,
# both -> mixed, only shared / unknown names -> none. -Expected '' (any but mixed), 'tr' or 'en' (that language or none).
function Test-RecordLanguage {
    param($Record, [string]$Family = 'task', [string]$Expected = '', [string]$Context = '')
    if (@('', 'tr', 'en') -cnotcontains $Expected) { throw 'RecordLanguageUnknown' }
    $sonuc = [pscustomobject]@{ ok = $false; language = 'none'; expected = $Expected; legacyFields = @(); canonicalFields = @() }
    if ($null -eq $Record -or -not (($Record -is [System.Management.Automation.PSCustomObject]) -or ($Record -is [System.Collections.IDictionary]))) { return $sonuc }
    $sozluk = Get-RecordDictionary
    # builds (and caches) the family field map without reading the record
    [void](ConvertTo-CanonicalRecord ([pscustomobject]@{}) $Family $Context $sozluk)
    $fm = $sozluk.fieldMaps[$Family + '|' + $Context]
    $genel = $sozluk.common
    $adlar = @()
    if ($Record -is [System.Collections.IDictionary]) { $adlar = @($Record.Keys | ForEach-Object { [string]$_ }) } else { $adlar = @($Record.PSObject.Properties | ForEach-Object { [string]$_.Name }) }
    $eski = New-Object 'System.Collections.Generic.List[string]'
    $yeni = New-Object 'System.Collections.Generic.List[string]'
    foreach ($ad in $adlar) {
        if ($ad -ceq 'schemaVersion') { continue }
        $k = '|' + $ad
        if ($fm.forward.ContainsKey($k)) {
            if ($fm.forward[$k] -cne $ad) { $eski.Add($ad) }
            elseif ($fm.reverse.ContainsKey($k) -and $fm.reverse[$k] -cne $ad) { $yeni.Add($ad) }
        } elseif ($genel.forward.ContainsKey($ad)) {
            if ($genel.forward[$ad] -cne $ad) { $eski.Add($ad) }
            elseif ($genel.reverse.ContainsKey($ad) -and $genel.reverse[$ad] -cne $ad) { $yeni.Add($ad) }
        }
    }
    if ($eski.Count -gt 0 -and $yeni.Count -gt 0) { $sonuc.language = 'mixed' } elseif ($eski.Count -gt 0) { $sonuc.language = 'tr' } elseif ($yeni.Count -gt 0) { $sonuc.language = 'en' }
    $sonuc.legacyFields = $eski.ToArray(); $sonuc.canonicalFields = $yeni.ToArray()
    if ($Expected) { $sonuc.ok = (@($Expected, 'none') -ccontains $sonuc.language) } else { $sonuc.ok = ($sonuc.language -cne 'mixed') }
    return $sonuc
}

# Schema-version check: a missing schemaVersion is version 1 (legacy record); the value must be a whole number in -Supported.
function Test-RecordSchemaVersion {
    param($Record, [int[]]$Supported = @(1, 2))
    $sonuc = [pscustomobject]@{ ok = $false; version = 0; present = $false; valid = $false; supported = @($Supported) }
    if ($null -eq $Record -or -not (($Record -is [System.Management.Automation.PSCustomObject]) -or ($Record -is [System.Collections.IDictionary]))) { return $sonuc }
    $deger = $null
    if ($Record -is [System.Collections.IDictionary]) { if ($Record.Contains('schemaVersion')) { $sonuc.present = $true; $deger = $Record['schemaVersion'] } }
    elseif ($Record.PSObject.Properties['schemaVersion']) { $sonuc.present = $true; $deger = $Record.PSObject.Properties['schemaVersion'].Value }
    if (-not $sonuc.present) { $sonuc.version = 1; $sonuc.valid = $true }
    else {
        $n = 0
        if (($deger -is [int] -or $deger -is [long] -or $deger -is [string]) -and [int]::TryParse([string]$deger, [ref]$n)) { $sonuc.version = $n; $sonuc.valid = $true }
    }
    $sonuc.ok = ($sonuc.valid -and (@($Supported) -contains $sonuc.version))
    return $sonuc
}

# Identity check: the record is an object of a known family; with -Key, the family's identity holds that key exactly once
# (task: id; staff: member key; floor: floor id; project: project name; settings: role key in the role map). Legacy and canonical
# field names are both accepted. reason: unknownFamily | notObject | missingId | invalidId | keyMismatch | keyNotFound | keyDuplicate
function Test-RecordIdentity {
    param($Record, [string]$Family = 'task', [string]$Key = '')
    $sonuc = [pscustomobject]@{ ok = $false; family = $Family; key = $Key; reason = '' }
    if (@('task', 'settings', 'staff', 'floor', 'project') -cnotcontains $Family) { $sonuc.reason = 'unknownFamily'; return $sonuc }
    if ($null -eq $Record -or -not (($Record -is [System.Management.Automation.PSCustomObject]) -or ($Record -is [System.Collections.IDictionary]))) { $sonuc.reason = 'notObject'; return $sonuc }
    $al = {
        param($O, [string[]]$Adlar)
        foreach ($a in $Adlar) {
            if ($O -is [System.Collections.IDictionary]) { if ($O.Contains($a)) { return , $O[$a] } }
            elseif ($O -is [System.Management.Automation.PSCustomObject] -and $O.PSObject.Properties[$a]) { return , $O.PSObject.Properties[$a].Value }
        }
        return $null
    }
    if ($Family -ceq 'task') {
        $id = & $al $Record @('id')
        if ($null -eq $id -or -not ($id -is [string]) -or -not $id) { $sonuc.reason = 'missingId'; return $sonuc }
        if ($id -cnotmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,119}$') { $sonuc.reason = 'invalidId'; return $sonuc }
        if ($Key -and $id -cne $Key) { $sonuc.reason = 'keyMismatch'; return $sonuc }
        $sonuc.ok = $true; return $sonuc
    }
    if (-not $Key) { $sonuc.ok = $true; return $sonuc }
    $say = 0
    if ($Family -ceq 'settings') {
        $roller = & $al $Record @('roller', 'roles')
        if ($null -ne $roller -and ($roller -is [System.Management.Automation.PSCustomObject] -or $roller -is [System.Collections.IDictionary])) { if ($null -ne (& $al $roller @($Key))) { $say = 1 } }
    } else {
        $liste = $null; $alan = @()
        if ($Family -ceq 'staff') { $liste = & $al $Record @('uyeler', 'members'); $alan = @('anahtar', 'key') }
        elseif ($Family -ceq 'floor') { $liste = & $al $Record @('katlar', 'floors'); $alan = @('id') }
        else { $liste = & $al $Record @('projeler', 'projects'); $alan = @('ad', 'name') }
        foreach ($e in @($liste)) {
            if ($null -eq $e) { continue }
            $v = & $al $e $alan
            if ($v -is [string] -and $v -ceq $Key) { $say++ }
        }
    }
    if ($say -eq 0) { $sonuc.reason = 'keyNotFound'; return $sonuc }
    if ($say -gt 1) { $sonuc.reason = 'keyDuplicate'; return $sonuc }
    $sonuc.ok = $true
    return $sonuc
}

# Atomic role model. Reads, under the agent manifest writer lock, the staff entry (kadro.json of the floor), the prompt file named by
# the entry (floor copy first, then the code copy; file name = role key) and the agent manifest entry (<floor>\<manifest folder>\
# <role key>.json). Returns { roleKey, floorId, staffEntry, promptPath, manifestEntry, manifestState (valid) } only when
# every binding agrees. Otherwise throws 'RoleModelMismatch: <role key>: <reason>' (no paths, no floor names) and returns nothing.
# Supported cases (as the agent manifest service defines them): a staff entry without a prompt file is bound to the manifest's inline
# prompt (promptPath ''); while a task is active and has a pinned manifest revision, that revision is the manifest entry (a started
# task finishes on its revision; staff fields are not compared with an older revision, identity and prompt rules still apply).
# No missing-service, absent-manifest or blank-prompt fallback is implied. Production callers: Rol-Talimati (uzman.ps1, prompt) and
# Ajan-Cagir (ortak.ps1, provider chain) for manifest-backed roles; roles without a manifest keep the legacy dispatch.
# The lock is held only while reading; no agent is called under it.
function Resolve-RoleModel {
    param([string]$RoleKey, [string]$FloorRoot = '', [string]$CodeRoot = '', [string]$FloorId = '')
    if ($RoleKey -cnotmatch '^[a-z][a-z0-9-]{1,47}$') { throw 'RoleModelInvalidKey' }
    if (-not $CodeRoot) { $CodeRoot = [string]$script:KodKok; if (-not $CodeRoot) { $CodeRoot = $PSScriptRoot } }
    if (-not $FloorRoot) { $FloorRoot = [string]$script:Kok; if (-not $FloorRoot) { $FloorRoot = $CodeRoot } }
    if (-not $FloorId -and (Get-Command Manifest-Kat-Kimligi -CommandType Function -ErrorAction SilentlyContinue)) { $FloorId = [string](Manifest-Kat-Kimligi) }
    if (-not $FloorId) { $FloorId = [string]$script:KatKimligi; if (-not $FloorId) { $FloorId = 'ana' } }
    $uyusmaz = { param([string]$Neden) throw ('RoleModelMismatch: {0}: {1}' -f $RoleKey, $Neden) }
    foreach ($ad in @('Manifest-Kilit-Al', 'Manifest-Kilit-Birak', 'Manifest-Ayari', 'Manifest-Metin-Dogrula', 'Manifest-Baglam', 'Manifest-Sabit-Oku', 'Manifest-Aktif-Gorev')) {
        if (-not (Get-Command $ad -CommandType Function -ErrorAction SilentlyContinue)) { & $uyusmaz 'agent manifest service unavailable' }
    }
    $ayar = Read-RecordView (Join-Path $FloorRoot 'ayarlar.json') 'settings'
    if ($null -eq $ayar) { $ayar = [pscustomobject]@{} }
    if (-not $ayar.PSObject.Properties['ajan_manifesti'] -and $FloorRoot -ne $CodeRoot) {
        $ana = Read-RecordView (Join-Path $CodeRoot 'ayarlar.json') 'settings'
        if ($ana -and $ana.PSObject.Properties['ajan_manifesti']) { $ayar | Add-Member -NotePropertyName ajan_manifesti -NotePropertyValue $ana.ajan_manifesti }
    }
    $klasor = Join-Path $FloorRoot ([string](Manifest-Ayari $ayar).klasor)
    $kilit = $null
    try { $kilit = Manifest-Kilit-Al $klasor 10000 } catch { throw ('RoleModelLockTimeout: {0}' -f $RoleKey) }
    try {
        # 1) staff entry
        $kadro = Read-RecordView (Join-Path $FloorRoot 'kadro.json') 'staff'
        if ($null -eq $kadro) { & $uyusmaz 'staff file unreadable' }
        $uyeler = $null
        foreach ($a in @('uyeler', 'members')) { if ($kadro.PSObject.Properties[$a]) { $uyeler = $kadro.PSObject.Properties[$a].Value; break } }
        $bulunan = @(@($uyeler) | Where-Object { $_ -and (([string]$_.anahtar -ceq $RoleKey) -or ([string]$_.key -ceq $RoleKey)) })
        if ($bulunan.Count -eq 0) { & $uyusmaz 'staff entry missing' }
        if ($bulunan.Count -gt 1) { & $uyusmaz 'staff entry duplicated' }
        $uye = $bulunan[0]
        # 2) prompt file (relative, named after the role, floor copy first)
        $istemBul = {
            param([string]$Goreli)
            if ([IO.Path]::IsPathRooted($Goreli) -or $Goreli.Contains(':') -or @($Goreli -split '[\\/]') -contains '..') { & $uyusmaz 'prompt path is not relative' }
            if ([IO.Path]::GetFileNameWithoutExtension($Goreli) -cne $RoleKey) { & $uyusmaz 'prompt file bound to another role' }
            foreach ($taban in @(@($FloorRoot, $CodeRoot) | Select-Object -Unique)) {
                $aday = Join-Path $taban $Goreli
                if (Test-Path -LiteralPath $aday -PathType Leaf) { return $aday }
            }
            & $uyusmaz 'prompt file missing'
        }
        $istem = ''
        foreach ($a in @('istem', 'prompt')) { if ($uye.PSObject.Properties[$a] -and [string]$uye.PSObject.Properties[$a].Value) { $istem = [string]$uye.PSObject.Properties[$a].Value; break } }
        $istemYolu = ''
        if ($istem) { $istemYolu = [string](& $istemBul $istem) }
        # 3) agent manifest entry: the revision pinned for the active task, otherwise the manifest file (fresh bytes)
        $sabit = $null
        $gorev = [string](Manifest-Aktif-Gorev)
        if ($gorev) { $sabit = Manifest-Sabit-Oku $klasor $gorev $RoleKey $FloorRoot }
        $mYol = Join-Path $klasor ($RoleKey + '.json')
        # a staff entry without a prompt file needs the manifest's inline prompt; with no manifest at all the staff prompt is missing
        if (-not $istem -and -not $sabit -and -not (Test-Path -LiteralPath $mYol -PathType Leaf)) { & $uyusmaz 'staff prompt missing' }
        $manifest = $null; $durum = 'valid'
        if ($sabit) {
            $manifest = $sabit
        } else {
            if (Test-Path -LiteralPath (Join-Path (Join-Path $klasor '.islem') ($RoleKey + '.json'))) { & $uyusmaz 'agent manifest write pending' }
            if (-not (Test-Path -LiteralPath $mYol -PathType Leaf)) { & $uyusmaz 'agent manifest missing' }
            # Validate fresh bytes while holding the writer lock; no timestamp cache can hide a changed binding.
            $d = Manifest-Metin-Dogrula (Manifest-Metin-Oku $mYol) $RoleKey (Manifest-Baglam $FloorRoot $FloorId)
            if (-not $d.gecerli) { & $uyusmaz 'agent manifest invalid or quarantined' }
            $manifest = $d.nesne
        }
        if ([string]$manifest.id -cne $RoleKey) { & $uyusmaz 'agent manifest id differs' }
        if ([string]$manifest.floor_id -cne $FloorId) { & $uyusmaz 'agent manifest floor differs' }
        if (-not $sabit) {
            $eski = Manifest-Eski-Uye $manifest
            $sozlukVar = $true
            try { [void](Get-RecordDictionary) }
            catch { if (-not ([string]$_.Exception.Message).StartsWith('RecordDictionaryMissing', [StringComparison]::Ordinal)) { throw }; $sozlukVar = $false }
            if ($sozlukVar) {
                $eslesme = ConvertTo-CanonicalRecord ([pscustomobject]@{ uyeler = @($uye); members = @($eski) }) 'staff'
                if ($eslesme.conflicts.Count -gt 0) { & $uyusmaz 'agent manifest staff differs' }
            } else {
                # Dictionary not deployed (half-deployed code, legacy sandboxes): Read-RecordView returned the unversioned staff file as
                # stored, so both sides carry legacy names. Every field must match (ordinal names, equal JSON values); no alias is guessed.
                $adlar = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
                foreach ($p in @($uye.PSObject.Properties) + @($eski.PSObject.Properties)) { [void]$adlar.Add([string]$p.Name) }
                foreach ($ad in $adlar) {
                    $pa = $uye.PSObject.Properties[$ad]; $pb = $eski.PSObject.Properties[$ad]
                    if (-not $pa -or -not $pb -or [string]$pa.Name -cne [string]$pb.Name) { & $uyusmaz 'agent manifest staff differs' }
                    if ((ConvertTo-Json -InputObject $pa.Value -Compress -Depth 20) -cne (ConvertTo-Json -InputObject $pb.Value -Compress -Depth 20)) { & $uyusmaz 'agent manifest staff differs' }
                }
            }
        }
        $ref = ''; $satirIci = $false
        if ($manifest.prompt) {
            if ($manifest.prompt.PSObject.Properties['file_ref']) { $ref = [string]$manifest.prompt.file_ref }
            $satirIci = [bool]$manifest.prompt.PSObject.Properties['inline']
        }
        if ($sabit) {
            # pinned revision: its own prompt (file named after the role, or inline)
            if ($ref) { $istemYolu = [string](& $istemBul $ref) }
            elseif ($satirIci) { $istemYolu = '' }
            else { & $uyusmaz 'agent manifest prompt missing' }
        } elseif ($istem) {
            if (-not $ref -or -not [string]::Equals(($ref -replace '/', '\'), ($istem -replace '/', '\'), [StringComparison]::OrdinalIgnoreCase)) { & $uyusmaz 'agent manifest prompt differs from staff prompt' }
        } else {
            if ($ref) { & $uyusmaz 'agent manifest prompt differs from staff prompt' }
            if (-not $satirIci) { & $uyusmaz 'staff prompt missing' }
        }
        return [pscustomobject]@{ roleKey = $RoleKey; floorId = $FloorId; staffEntry = $uye; promptPath = $istemYolu; manifestEntry = $manifest; manifestState = $durum }
    } finally {
        if ($kilit) { Manifest-Kilit-Birak $kilit }
    }
}
