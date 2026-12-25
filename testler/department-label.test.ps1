<#
department-label.test.ps1 - #0271: English department labels in the floor panels (display only; kadro.json is not changed).
Checks: dept.* keys in lang\en.json and lang\tr.json (same key set, canonical EN names, TR value equals the stored name),
every stored department of the main floor, data-analytics and innovation-lab kadro.json maps to a key, both panels carry the same
"department labels" block, the scene sign / staff card / character card / staff list go through the label functions, grouping and
layout signatures keep the stored value, and (when node.exe exists) the real JS block: English labels, Turkish mode keeps the stored
spelling, unknown department / missing key / missing catalog fall back to the stored name (never blank, undefined, dept.* or '...').
Offline; writes only under %TEMP%; does not touch live or task folders.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\department-label.test.ps1 [-Kaynak <code folder>]
#>
param([string]$Kaynak = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$utf8 = New-Object Text.UTF8Encoding $false
$trCulture = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')
$tempFolder = Join-Path $env:TEMP ('ai-ekip-department-label-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

$script:Kalan = 0; $script:Toplam = 0
function Assert-Check([string]$Name, [bool]$Condition, [string]$Detail = '') {
    $script:Toplam++
    $label = 'GEÇTİ'; if (-not $Condition) { $label = 'KALDI'; $script:Kalan++ }
    $suffix = ''; if ($Detail) { $suffix = " ($Detail)" }
    Write-Host ("  [{0}] {1}{2}" -f $label, $Name, $suffix)
}
# Same normalisation as normalizeDepartment in the panels: trim, tr-TR lower case, ASCII fold (diacritics removed, dotless i -> i), single spaces
function Get-NormalizedDepartment([string]$Value) {
    $lower = $trCulture.TextInfo.ToLower($Value.Trim()).Normalize([Text.NormalizationForm]::FormD)
    $folded = -join @($lower.ToCharArray() | Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne [Globalization.UnicodeCategory]::NonSpacingMark })
    return ($folded.Replace([string][char]0x131, 'i') -replace '\s+', ' ')
}

$expectedEnglish = [ordered]@{
    'dept.biDevelopment' = 'BI Development'; 'dept.dataIntegration' = 'Data Integration'; 'dept.design' = 'Design'
    'dept.externalConsulting' = 'External Consulting'; 'dept.hrAndCommunications' = 'HR and Communications'; 'dept.ideaPipeline' = 'Idea Pipeline'
    'dept.infrastructureAndSecurity' = 'Infrastructure and Security'; 'dept.intakeAndPlanning' = 'Intake and Planning'; 'dept.management' = 'Management'
    'dept.platformAndDatabase' = 'Platform and Database'; 'dept.qualityAndReview' = 'Quality and Review'; 'dept.software' = 'Software'
    'dept.technicalCoordination' = 'Technical Coordination'
}
$panelNames = @('panel.html', 'panel-innovation-lab.html')

try {
    New-Item -ItemType Directory -Force $tempFolder | Out-Null
    Write-Host 'DL-A catalog keys'
    $catalog = @{}
    foreach ($lang in @('en', 'tr')) {
        $catalog[$lang] = @{}
        $json = [IO.File]::ReadAllText((Join-Path $Kaynak "lang\$lang.json"), $utf8) | ConvertFrom-Json
        foreach ($p in $json.PSObject.Properties) { $catalog[$lang][$p.Name] = [string]$p.Value }
    }
    $deptKeys = @{}
    foreach ($lang in @('en', 'tr')) { $deptKeys[$lang] = @($catalog[$lang].Keys | Where-Object { $_ -clike 'dept.*' } | Sort-Object) }
    Assert-Check "13 dept.* keys in en.json ($($deptKeys['en'].Count))" ($deptKeys['en'].Count -eq 13)
    Assert-Check 'en.json and tr.json have the same dept.* key set' ((($deptKeys['en'] -join ',') -ceq ($deptKeys['tr'] -join ',')))
    $englishDiff = @($expectedEnglish.Keys | Where-Object { -not $catalog['en'].ContainsKey($_) -or $catalog['en'][$_] -cne $expectedEnglish[$_] })
    Assert-Check 'EN values are the canonical English names' ($englishDiff.Count -eq 0) ($englishDiff -join ', ')
    $emptyTr = @($deptKeys['tr'] | Where-Object { -not $catalog['tr'][$_].Trim() })
    Assert-Check 'TR values are not empty' ($emptyTr.Count -eq 0) ($emptyTr -join ', ')
    $trLetters = @($deptKeys['en'] | Where-Object { $catalog['en'][$_] -cmatch '[çğıöşüÇĞİÖŞÜ]' })
    Assert-Check 'EN values have no Turkish letters' ($trLetters.Count -eq 0) ($trLetters -join ', ')
    Assert-Check 'panel.card.specialists exists (EN Specialists, TR Uzmanlar)' ($catalog['en']['panel.card.specialists'] -ceq 'Specialists' -and $catalog['tr']['panel.card.specialists'] -ceq 'Uzmanlar')

    Write-Host 'DL-B panel blocks'
    $page = @{}; $block = @{}; $keyMap = @{}
    foreach ($s in $panelNames) {
        $page[$s] = [IO.File]::ReadAllText((Join-Path $Kaynak "ofis\$s"), $utf8) -replace "`r`n", "`n"
        $block[$s] = [regex]::Match($page[$s], '(?s)// -{10,} department labels \(#0271;.*?// -{10,} department labels end').Value
        $keyMap[$s] = @{}
        $keysText = [regex]::Match($block[$s], '(?s)const departmentKeys = \{(.*?)\};').Groups[1].Value
        foreach ($m in [regex]::Matches($keysText, "'([^']+)': '(\w+)'")) { $keyMap[$s][$m.Groups[1].Value] = $m.Groups[2].Value }
    }
    Assert-Check 'department labels block exists in both panels and is identical' ($block['panel.html'].Length -gt 300 -and ($block['panel.html'] -ceq $block['panel-innovation-lab.html']))
    Assert-Check "departmentKeys has 13 entries ($($keyMap['panel.html'].Count))" ($keyMap['panel.html'].Count -eq 13)
    $mapKeys = @($keyMap['panel.html'].Values | ForEach-Object { 'dept.' + $_ } | Sort-Object)
    Assert-Check 'every departmentKeys id has a dept.* catalog key (and back)' (($mapKeys -join ',') -ceq ($deptKeys['en'] -join ','))
    $notNormalized = @($keyMap['panel.html'].Keys | Where-Object { $_ -cne (Get-NormalizedDepartment $_) })
    Assert-Check 'departmentKeys names are normalised (trim, tr-TR lower case, ASCII fold)' ($notNormalized.Count -eq 0) ($notNormalized -join ', ')
    $nonAscii = @($keyMap['panel.html'].Keys | Where-Object { $_ -cmatch '[^\x20-\x7E]' })
    Assert-Check 'departmentKeys names are ASCII (no Turkish literals in panel code, E02a)' ($nonAscii.Count -eq 0) ($nonAscii -join ', ')
    Assert-Check 'normaliser: dotless and dotted I meet the same key (BI Geliştirme, BI GELİŞTİRME, İK ve iletişim)' ((Get-NormalizedDepartment 'BI Geliştirme') -ceq 'bi gelistirme' -and (Get-NormalizedDepartment ' BI GELİŞTİRME ') -ceq 'bi gelistirme' -and (Get-NormalizedDepartment 'İK VE İLETİŞİM') -ceq 'ik ve iletisim')

    Write-Host 'DL-C stored department names (main floor, data-analytics, innovation-lab)'
    $storedNames = New-Object 'Collections.Generic.List[string]'
    foreach ($rel in @('kadro.json', 'katlar\data-analytics\kadro.json', 'katlar\innovation-lab\kadro.json')) {
        $path = Join-Path $Kaynak $rel
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $staff = [IO.File]::ReadAllText($path, $utf8) | ConvertFrom-Json
        foreach ($u in @($staff.uyeler)) { if ($u.departman -and -not $storedNames.Contains([string]$u.departman)) { $storedNames.Add([string]$u.departman) } }
    }
    Assert-Check "stored department names read ($($storedNames.Count))" ($storedNames.Count -ge 8)
    $unmapped = @($storedNames | Where-Object { -not $keyMap['panel.html'].ContainsKey((Get-NormalizedDepartment $_)) })
    Assert-Check 'every stored department name has a key' ($unmapped.Count -eq 0) ($unmapped -join ', ')
    $trMismatch = @($storedNames | Where-Object { $id = $keyMap['panel.html'][(Get-NormalizedDepartment $_)]; $id -and $catalog['tr']['dept.' + $id] -cne $_ })
    Assert-Check 'TR catalog value equals the stored name (Turkish mode unchanged)' ($trMismatch.Count -eq 0) ($trMismatch -join ', ')

    Write-Host 'DL-D display surfaces and stored-value grouping'
    foreach ($s in $panelNames) {
        $p = $page[$s]
        Assert-Check "${s}: scene sign text goes through sceneDepartmentLabel" ($p.Contains('sceneDepartmentLabel(b.ad).toLocaleUpperCase('))
        Assert-Check "${s}: scene has sceneDepartmentLabel reading SAHNE_METIN.departments" ($p -cmatch 'function sceneDepartmentLabel\(name\) \{\n  const d = SAHNE_METIN\.departments;')
        Assert-Check "${s}: sahneMetinleri passes departments to the scene" ($p.Contains('departments: departmentLabels(),'))
        Assert-Check "${s}: bolumlere groups by the stored value" ($p.Contains("const ad = r.departman || sm('specialists');"))
        Assert-Check "${s}: staff card (kk-dep2) uses departmentLabel" ($p.Contains("class: 'kk-dep2', text: [departmentLabel(r.departman),"))
        Assert-Check "${s}: character card (kr-dep) uses departmentLabel" ($p.Contains("class: 'kr-dep', text: r.departman ? departmentLabel(r.departman) : dilMetni('panel.card.specialists', 'Specialists')"))
        Assert-Check "${s}: staff list (kk-dep) uses departmentLabel" ($p.Contains("class: 'kk-dep', text: departmentLabel(r.departman || '')"))
        $signatures = [regex]::Matches($p, [regex]::Escape('${r.anahtar}:${r.departman || ''''}:')).Count
        Assert-Check "${s}: layout signatures keep the stored value ($signatures)" ($signatures -eq 2)
        Assert-Check "${s}: department count keeps the stored value" ($p.Contains("new Set(v.roller.map(r => r.departman || ''))"))
        Assert-Check "${s}: no hard-coded 'Uzmanlar' group name" (-not $p.Contains("'Uzmanlar'"))
    }

    $lab = $page['panel-innovation-lab.html']
    Assert-Check 'panel-innovation-lab.html: scoreboard wall sign comes from the catalog (no PUANLAR literal)' ($lab.Contains("ustYazi(sm('scoresSign'),") -and $lab.Contains("scoresSign: dilMetni('innovationLab.scoresSign', 'SCORES'),") -and -not $lab.Contains("'PUANLAR'") -and $catalog['en']['innovationLab.scoresSign'] -ceq 'SCORES' -and $catalog['tr']['innovationLab.scoresSign'] -ceq 'PUANLAR')

    Write-Host 'DL-E JS behaviour (node.exe)'
    $node = Get-Command node.exe -ErrorAction SilentlyContinue
    if (-not $node) {
        Write-Host '  [ATLANDI] node.exe yok: JS davranışı tarayıcı testiyle doğrulanmalı'
    } else {
        $harness = @'
const out = {};
const check = (n, c) => { out[n] = !!c; };
const bad = v => typeof v !== 'string' || !v.trim() || v.indexOf('dept.') >= 0 || v.indexOf('…') >= 0 || v.indexOf('undefined') >= 0;
const stored = STORED_NAMES;
DIL = null;
check('noCatalogStoredName', stored.every(n => departmentLabel(n) === n));
check('noCatalogEmptySceneMap', Object.keys(departmentLabels()).length === 0);
DIL = { language: 'en', texts: CATALOG_EN };
check('enEnglishName', departmentLabel('Yazılım') === 'Software');
check('enCaseAndSpace', departmentLabel(' YAZILIM ') === 'Software' && departmentLabel('İK VE İLETİŞİM') === 'HR and Communications');
check('enEveryStoredNameTranslated', stored.every(n => !bad(departmentLabel(n)) && departmentLabel(n) !== n));
check('enDotlessI', departmentLabel('BI Geliştirme') === 'BI Development' && departmentLabel('BI GELİŞTİRME') === 'BI Development' && departmentLabel('bi  geliştirme') === 'BI Development');
check('enUnknownDepartment', departmentLabel('Test') === 'Test');
check('enEmptyValues', departmentLabel('') === '' && departmentLabel(undefined) === undefined && departmentLabel(null) === null);
const partial = Object.assign({}, CATALOG_EN); delete partial['dept.software'];
DIL = { language: 'en', texts: partial };
check('enMissingKeyStoredName', departmentLabel('Yazılım') === 'Yazılım');
DIL = { language: 'en', texts: CATALOG_EN };
SAHNE_METIN = { departments: departmentLabels() };
check('sceneEnglishSign', sceneDepartmentLabel('Yazılım') === 'Software' && sceneDepartmentLabel('İK ve iletişim').toLocaleUpperCase('en-US') === 'HR AND COMMUNICATIONS');
check('sceneEveryStoredName', stored.every(n => !bad(sceneDepartmentLabel(n)) && sceneDepartmentLabel(n) !== n));
check('sceneDotlessI', sceneDepartmentLabel('BI Geliştirme').toLocaleUpperCase('en-US') === 'BI DEVELOPMENT');
check('sceneUnknownDepartment', sceneDepartmentLabel('Test') === 'Test');
check('sceneStationSignUnchanged', sceneDepartmentLabel('1 · Fikir hattı') === '1 · Fikir hattı');
SAHNE_METIN = {};
check('sceneNoMapStoredName', sceneDepartmentLabel('Yazılım') === 'Yazılım');
SAHNE_METIN = { departments: 'broken' };
check('sceneBrokenMapStoredName', sceneDepartmentLabel('Tasarım') === 'Tasarım');
DIL = { language: 'tr', texts: CATALOG_TR };
check('trStoredSpelling', stored.every(n => departmentLabel(n) === n) && departmentLabel('YAZILIM') === 'YAZILIM');
check('trEmptySceneMap', Object.keys(departmentLabels()).length === 0);
SAHNE_METIN = { departments: departmentLabels() };
check('trSceneSignUnchanged', sceneDepartmentLabel('İK ve iletişim').toLocaleUpperCase('tr-TR') === 'İK VE İLETİŞİM');
console.log(JSON.stringify(out));
'@
        $storedJson = ConvertTo-Json -InputObject @($storedNames) -Compress
        $enJson = ConvertTo-Json -InputObject ([pscustomobject]$catalog['en']) -Compress
        $trJson = ConvertTo-Json -InputObject ([pscustomobject]$catalog['tr']) -Compress
        foreach ($s in $panelNames) {
            $dilMetni = [regex]::Match($page[$s], '(?s)function dilMetni\(k, d, v\) \{.*?\n\}').Value
            $sceneFn = [regex]::Match($page[$s], '(?s)function sceneDepartmentLabel\(name\) \{.*?\n\}').Value
            $js = "let DIL = null, dilEksikSayisi = 0; let SAHNE_METIN = {};`n$dilMetni`n$sceneFn`n$($block[$s])`n" +
                ($harness.Replace('STORED_NAMES', $storedJson).Replace('CATALOG_EN', $enJson).Replace('CATALOG_TR', $trJson))
            $jsPath = Join-Path $tempFolder ($s + '.js')
            [IO.File]::WriteAllText($jsPath, $js, $utf8)
            $ErrorActionPreference = 'Continue'
            $raw = & $node.Source $jsPath 2>&1 | Out-String
            $code = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            $result = $null; try { $result = ($raw.Trim() -split "`n")[-1] | ConvertFrom-Json } catch {}
            Assert-Check "${s}: JS harness ran (exit $code)" ($code -eq 0 -and $null -ne $result) ($(if ($code -ne 0) { $raw.Trim() } else { '' }))
            if ($result) { foreach ($p in $result.PSObject.Properties) { Assert-Check "${s}: $($p.Name)" ([bool]$p.Value) } }
        }
    }
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0}" -f $_.Exception.Message)
} finally {
    Remove-Item -LiteralPath $tempFolder -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
if ($script:Toplam -eq 0) { Write-Host 'HATA: 0 test koştu; hiç test çalışmaması başarısızlıktır.'; exit 1 }
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0) { exit 1 }
exit 0
