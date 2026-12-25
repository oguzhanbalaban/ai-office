<#
model-updates.test.ps1 - model-updates.ps1: the model list of Claude, Codex and Gemini refreshes itself, and the models chosen for the
employees move to the newest version of the SAME family (Opus 5.5 -> Opus 5.6, GPT-6.1 Sol -> GPT-6.2 Sol, Gemini 4 Carbon -> 4.5 Carbon).
Offline. A sandbox office with three floors (main, one open floor, one protected floor with a made-up id) is built under %TEMP%; only the
outside calls (CLI list, CLI update, trial call) are replaced with recorded samples, everything else is the real code on real files.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\model-updates.test.ps1 [-Kaynak <code folder>]
#>
param([string]$Kaynak = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$script:Toplam = 0; $script:Kalan = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti -and -not $Kosul) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
$u8 = New-Object Text.UTF8Encoding $false
$kum = Join-Path $env:TEMP ('ai-ekip-model-updates-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
$katEnv = $env:AIEKIP_KAT; Remove-Item env:AIEKIP_KAT -ErrorAction SilentlyContinue
$exit = 1
try {
    Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
    Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'lang') -Destination $kum
    New-Item -ItemType Directory -Force (Join-Path $kum 'programlar\ingilizce-gecis\plan') | Out-Null
    Copy-Item -Path (Join-Path $Kaynak 'programlar\ingilizce-gecis\plan\02-sozluk*.json') -Destination (Join-Path $kum 'programlar\ingilizce-gecis\plan')
    $yaz = { param($yol, $metin, [switch]$Bom) New-Item -ItemType Directory -Force (Split-Path -Parent $yol) | Out-Null; [IO.File]::WriteAllText($yol, $metin, (New-Object Text.UTF8Encoding ([bool]$Bom))) }
    & $yaz (Join-Path $kum 'katlar.json') '{ "surum": 1, "katlar": [ { "id": "ana", "ad": "Ana", "tur": "ekip", "kok": "" }, { "id": "acik-kat", "ad": "Açık", "tur": "ekip", "kok": "katlar\\acik-kat" }, { "id": "korunan-kat-x", "ad": "Korunan", "tur": "ekip", "gizli": true, "kok": "katlar\\korunan-kat-x" }, { "id": "uyg", "ad": "Uygulama", "tur": "uygulama", "kok": "" } ] }'
    $ayarAna = @'
{
    "surum": 1,
    "claude": { "exe": "C:\\yok\\claude.exe" },
    "bildirim": { "masaustu": false, "ayni_bildirim_arasi_dk": 60 },
    "gunluk_sinir": { "claude": 0, "codex": 0, "gemini": 0 },
    "zaman_asimi_dk": { "claude": 1, "codex": 1, "gemini": 1 },
    "roller": {
        "lider": [
            {
                "arac": "claude",
                "model": "claude-opus-5-5"
            },
            {
                "arac": "codex",
                "model": "gpt-6.1-sol",
                "efor": "high"
            }
        ],
        "kasif": [ { "arac": "claude", "model": "claude-sonnet-5-5" }, { "arac": "claude", "model": "sonnet" } ],
        "mimar": [ { "arac": "codex", "model": "gpt-6.2-astra", "efor": "high" }, { "arac": "codex", "model": "gpt-6-astra", "efor": "xhigh" }, { "arac": "gemini", "model": "agy-gemini-4-carbon-medium" } ]
    },
    "not_metni": "claude-opus-5-5 burada yalnız açıklamadır [ { } ]",
    "model_katalogu": {
        "claude": [ { "model": "claude-opus-5-5", "ad": "Claude Opus 5.5", "not": "en güçlü genel model" }, { "model": "opus", "ad": "Opus (en güncel)", "not": "takma ad" } ],
        "codex": [ { "model": "gpt-6.1-sol", "ad": "GPT-6.1 Sol", "not": "Codex" } ],
        "gemini": [ { "model": "agy-gemini-4-carbon-medium", "ad": "Gemini 4 Carbon (Medium)", "not": "" } ]
    }
}
'@
    $kadroAna = '{ "uyeler": [ { "anahtar": "lider", "ad": "Engineering Manager" }, { "anahtar": "ses", "ad": "Ses", "uzmanlik": "ı, ş, ğ [ { \"arac\" } ]", "araclar": [ { "arac": "claude", "model": "opus" }, { "arac": "codex", "model": "gpt-6.1-sol", "efor": "high" } ] } ] }'
    $ayarKat = '{ "roller": { "lider": [ { "arac": "claude", "model": "claude-opus-5-5" } ] }, "model_katalogu": { "claude": [ { "model": "claude-opus-5-5", "ad": "Claude Opus 5.5" } ] } }'
    $kur = {
        & $yaz (Join-Path $kum 'ayarlar.json') $ayarAna -Bom
        & $yaz (Join-Path $kum 'kadro.json') $kadroAna
        & $yaz (Join-Path $kum 'katlar\acik-kat\ayarlar.json') $ayarKat
        & $yaz (Join-Path $kum 'katlar\acik-kat\kadro.json') $kadroAna
        & $yaz (Join-Path $kum 'katlar\korunan-kat-x\ayarlar.json') $ayarKat
        & $yaz (Join-Path $kum 'katlar\korunan-kat-x\kadro.json') '{ "uyeler": [] }'
        Remove-Item -LiteralPath (Join-Path $kum 'durum\model-registry.json'), (Join-Path $kum 'durum\model-registry.json.bak'), (Join-Path $kum 'durum\bildirimler.jsonl'), (Join-Path $kum 'durum\bildirim_zamanlari.json') -Force -ErrorAction SilentlyContinue
    }
    & $kur
    . (Join-Path $kum 'ortak.ps1')
    . (Join-Path $kum 'rapor.ps1')
    . (Join-Path $kum 'ekip.ps1')
    Ayarlari-Yukle
    $modHam = [IO.File]::ReadAllText((Join-Path $Kaynak 'model-updates.ps1'))
    $zincir = { param($yol, $rol) $o = [IO.File]::ReadAllText($yol, $u8).TrimStart([char]0xFEFF) | ConvertFrom-Json; if ($o.uyeler) { return ((@($o.uyeler | Where-Object { $_.anahtar -eq $rol })[0].araclar | ForEach-Object { $_.arac + '/' + $_.model }) -join ',') }; return ((@($o.roller.$rol) | ForEach-Object { $_.arac + '/' + $_.model }) -join ',') }
    $yolAyar = Join-Path $kum 'ayarlar.json'; $yolKadro = Join-Path $kum 'kadro.json'
    $yolKatAyar = Join-Path $kum 'katlar\acik-kat\ayarlar.json'; $yolKorunan = Join-Path $kum 'katlar\korunan-kat-x\ayarlar.json'

    Write-Host '1. Same family, numeric version'
    foreach ($o in @(
            @('claude', 'claude-opus-5-5', 'opus', '5.5'), @('claude', 'claude-haiku-4-5-20251001', 'haiku', '4.5'), @('claude', 'claude-sonnet-5', 'sonnet', '5.0'),
            @('codex', 'gpt-6.1-sol', 'sol', '6.1'), @('codex', 'gpt-6-astra', 'astra', '6.0'), @('codex', 'gpt-6.10-sol', 'sol', '6.10'),
            @('gemini', 'agy-gemini-4-carbon-medium', 'agy-carbon-medium', '4.0'), @('gemini', 'agy-gemini-4.5-carbon-medium', 'agy-carbon-medium', '4.5'), @('gemini', 'agy-gemini-helium-high', 'agy-helium-high', '0.0'))) {
        $f = & $script:GetModelFamily $o[0] $o[1]
        Dogrula "$($o[1]) = $($o[2]) $($o[3])" ($f -and $f.family -ceq $o[2] -and [string]$f.version -ceq $o[3]) ("$($f.family) $($f.version)")
    }
    Dogrula 'an alias (opus) has no pinned version' ($null -eq (& $script:GetModelFamily 'claude' 'opus'))

    Write-Host '2. Lists from the three tools'
    $claudeHam = '{"type":"system","subtype":"hook_started"}' + "`n" + '{"type":"control_response","response":{"subtype":"success","request_id":"m1","response":{"models":[{"value":"default","resolvedModel":"claude-opus-5-6","displayName":"Default (recommended)"},{"value":"opus","resolvedModel":"claude-opus-5-6","displayName":"Opus 5.6","description":"For complex work"},{"value":"claude-opus-5-5","resolvedModel":"claude-opus-5-5","displayName":"Opus 5.5"},{"value":"sonnet","resolvedModel":"claude-sonnet-5-6","displayName":"Sonnet 5.6"},{"value":"haiku","resolvedModel":"claude-haiku-5-5","displayName":"Haiku 5.5"},{"value":"claude-opus-5","resolvedModel":"claude-opus-5","displayName":"Opus 5"}]}}}'
    $codexHam = '{"models":[{"slug":"gpt-6.3-astra","display_name":"GPT-6.3-Astra","visibility":"list"},{"slug":"gpt-6.2-astra","display_name":"GPT-6.2-Astra","visibility":"list"},{"slug":"gpt-6.2-sol","display_name":"GPT-6.2-Sol","visibility":"list"},{"slug":"gpt-9-sol","display_name":"Hidden","visibility":"hide"},{"slug":"gpt-6.1-sol","display_name":"GPT-6.1-Sol","visibility":"list"},{"slug":"gpt-6-astra","display_name":"GPT-6-Astra","visibility":"list"}]}'
    $geminiHam = "Fetching available models...`r`ngemini-4.5-carbon-medium`tGemini Carbon (Medium)`r`ngemini-4-carbon-medium`tGemini Carbon (Medium)`r`ngemini-helium-high`tGemini Helium (High)`r`ngemini-pro-orchestrator`tOrchestrator (Carbon)`r`nclaude-opus-5-5-high`tClaude Opus 5.5 (High)`r`n"
    $lc = @(& $script:ReadModelList 'claude' $claudeHam); $lx = @(& $script:ReadModelList 'codex' $codexHam); $lg = @(& $script:ReadModelList 'gemini' $geminiHam)
    Dogrula 'claude: the pinned id behind an alias is in the list, "default" is not' (($lc.model -join ',') -ceq 'claude-opus-5-6,claude-opus-5-5,claude-sonnet-5-6,claude-haiku-5-5,claude-opus-5') ($lc.model -join ',')
    Dogrula 'claude: readable name' ($lc[0].label -ceq 'Claude Opus 5.6') $lc[0].label
    Dogrula 'codex: hidden models are left out' (($lx.model -join ',') -ceq 'gpt-6.3-astra,gpt-6.2-astra,gpt-6.2-sol,gpt-6.1-sol,gpt-6-astra') ($lx.model -join ',')
    Dogrula 'codex: readable name' ($lx[2].label -ceq 'GPT-6.2 Sol') $lx[2].label
    Dogrula 'gemini: only Gemini models, agy- prefix, version in the name' ((($lg | ForEach-Object { $_.model + '=' + $_.label }) -join ',') -ceq 'agy-gemini-4.5-carbon-medium=Gemini 4.5 Carbon (Medium),agy-gemini-4-carbon-medium=Gemini 4 Carbon (Medium),agy-gemini-helium-high=Gemini Helium (High)') (($lg | ForEach-Object { $_.model + '=' + $_.label }) -join ',')
    Dogrula 'broken output gives an empty list, not an error' (@(& $script:ReadModelList 'claude' 'not json').Count -eq 0 -and @(& $script:ReadModelList 'codex' '{"models":').Count -eq 0 -and @(& $script:ReadModelList 'gemini' '').Count -eq 0)

    $gercekDeneme = $script:RunModelTrial   # the real trial code, run in section 8
    # Outside calls: recorded samples. Everything after this line runs the real engine code on the sandbox files.
    $script:ornek = @{ claude = $claudeHam; codex = $codexHam; gemini = $geminiHam }
    $script:denenen = New-Object Collections.Generic.List[string]; $script:kirik = @{}; $script:guncelleme = 0
    $script:RunModelListCommand = { param([string]$Tool) if ($null -eq $script:ornek[$Tool]) { throw 'tool not available' }; return $script:ornek[$Tool] }
    $script:RunModelToolUpdate = { $script:guncelleme++ }
    $script:RunModelTrial = { param([string]$Tool, [string]$Model, [string]$Effort) $script:denenen.Add("$Tool/$Model"); $d = $script:kirik["$Tool/$Model"]; if ($d) { return [pscustomobject]@{ status = $d; error = 'sample' } }; return [pscustomobject]@{ status = 'passed'; error = '' } }

    Write-Host '3. Chosen models move to the newest version of the same family, on every floor'
    & $script:InvokeModelUpdate
    Dogrula 'main floor: Opus 5.5 -> 5.6, GPT-6.1 Sol -> 6.2 Sol' ((& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-6,codex/gpt-6.2-sol') (& $zincir $yolAyar 'lider')
    Dogrula 'Sonnet 5.5 -> 5.6 and the alias stays as it is' ((& $zincir $yolAyar 'kasif') -ceq 'claude/claude-sonnet-5-6,claude/sonnet') (& $zincir $yolAyar 'kasif')
    Dogrula 'two versions of one family become one entry; Gemini 4 -> 4.5 keeps its effort' ((& $zincir $yolAyar 'mimar') -ceq 'codex/gpt-6.3-astra,gemini/agy-gemini-4.5-carbon-medium') (& $zincir $yolAyar 'mimar')
    Dogrula 'staff file: pinned Codex model moved, alias kept' ((& $zincir $yolKadro 'ses') -ceq 'claude/opus,codex/gpt-6.2-sol') (& $zincir $yolKadro 'ses')
    Dogrula 'the other open floor moved too' ((& $zincir $yolKatAyar 'lider') -ceq 'claude/claude-opus-5-6')
    Dogrula 'the protected floor moved too' ((& $zincir $yolKorunan 'lider') -ceq 'claude/claude-opus-5-6')
    $ham = [IO.File]::ReadAllBytes($yolAyar); $metin = [IO.File]::ReadAllText($yolAyar)
    Dogrula 'the rest of the file is untouched (BOM, notes, manual catalogue)' ($ham[0] -eq 0xEF -and $metin.Contains('"not_metni": "claude-opus-5-5 burada yalnız açıklamadır [ { } ]"') -and $metin.Contains('{ "model": "claude-opus-5-5", "ad": "Claude Opus 5.5", "not": "en güçlü genel model" }'))
    Dogrula 'effort is kept' (([IO.File]::ReadAllText($yolAyar) | ConvertFrom-Json).roller.lider[1].efor -ceq 'high')
    Dogrula 'every new model was tried once before the switch' ((($script:denenen | Sort-Object) -join ',') -ceq 'claude/claude-opus-5-6,claude/claude-sonnet-5-6,codex/gpt-6.2-sol,codex/gpt-6.3-astra,gemini/agy-gemini-4.5-carbon-medium') ($script:denenen -join ',')
    $bild = [IO.File]::ReadAllText((Join-Path $kum 'durum\bildirimler.jsonl'))
    $gun = (Get-ChildItem (Join-Path $kum 'gunluk') -Filter '*.log' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
    Dogrula 'one notification names the change' ((@($bild -split "`n" | Where-Object { $_ }).Count -eq 1) -and $bild.Contains('Claude Opus 5.5') -and $bild.Contains('Claude Opus 5.6')) $bild
    Dogrula 'the protected floor is not named in the log, the notification or the registry' (-not ($gun + $bild + [IO.File]::ReadAllText((Join-Path $kum 'durum\model-registry.json'))).Contains('korunan-kat-x'))

    Write-Host '4. Daily rhythm'
    $script:denenen.Clear()
    & $script:InvokeModelUpdate
    Dogrula 'no second check on the same day' ($script:guncelleme -eq 1 -and $script:denenen.Count -eq 0)
    & $script:InvokeModelUpdate -Force
    Dogrula 'a forced check with nothing new tries no model again' ($script:guncelleme -eq 2 -and $script:denenen.Count -eq 0)

    Write-Host '5. The list on the character card'
    $kat = & $script:SelectModelCatalog ([IO.File]::ReadAllText($yolAyar) | ConvertFrom-Json) $false
    Dogrula 'newest version of each family, then the aliases of the manual list' ((@($kat.claude | ForEach-Object { $_.model }) -join ',') -ceq 'claude-opus-5-6,claude-sonnet-5-6,claude-haiku-5-5,opus') (@($kat.claude | ForEach-Object { $_.model }) -join ',')
    Dogrula 'codex and gemini come from the live list' ((@($kat.codex | ForEach-Object { $_.model }) -join ',') -ceq 'gpt-6.3-astra,gpt-6.2-sol' -and (@($kat.gemini | ForEach-Object { $_.model }) -join ',') -ceq 'agy-gemini-4.5-carbon-medium,agy-gemini-helium-high')
    Dogrula 'the note of the manual list is carried to the new version' (@($kat.claude)[0].not -ceq 'en güçlü genel model' -and @($kat.claude)[0].ad -ceq 'Claude Opus 5.6')
    Dogrula 'a protected floor is not offered Gemini' (-not (& $script:SelectModelCatalog ([IO.File]::ReadAllText($yolKorunan) | ConvertFrom-Json) $true).Contains('gemini'))
    $izinli = @(& $script:GetAllowedModels 'claude' ([IO.File]::ReadAllText($yolAyar) | ConvertFrom-Json))
    Dogrula 'saving accepts live and manual models, nothing else' ($izinli -ccontains 'claude-opus-5-6' -and $izinli -ccontains 'opus' -and $izinli -cnotcontains 'claude-opus-9')
    Dogrula 'default model of a new employee follows the newest tried version' ((& $script:GetCurrentModel 'codex' 'gpt-6.1-sol') -ceq 'gpt-6.2-sol' -and (& $script:GetCurrentModel 'claude' 'sonnet') -ceq 'sonnet' -and (& $script:GetCurrentModel 'codex' 'gpt-5-luna') -ceq 'gpt-5-luna')

    # The panel's own save function, taken from ofis.ps1 and run on the sandbox files (only its request / staff helpers are replaced)
    $kaydet = {
        param([string]$FloorRoot, [bool]$Protected, [string]$Tool, [string]$Model)
        $agac = [Management.Automation.Language.Parser]::ParseFile((Join-Path $Kaynak 'ofis\ofis.ps1'), [ref]$null, [ref]$null)
        foreach ($f in $agac.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and @('Eylem-ModelZinciri', 'Roller-Blogu-Degistir', 'Roller-Blogu-Metni', 'Ozellik') -contains $n.Name }, $true)) { . ([scriptblock]::Create($f.Extent.Text)) }
        function Sohbet-Rolu { 'lider' }; function Metin-Alani { 'lider' }; function Kadro-Listesi { @() }; function Kadro-Bul { $null }; function Ofis-Kayit { }; function Manifest-Yazici-Acik-mi { $false }
        $Kok = $FloorRoot; $AktifKat = [pscustomobject]@{ gizli = $Protected }
        try { [void](Eylem-ModelZinciri ([pscustomobject]@{ rol = 'lider'; zincir = @([pscustomobject]@{ arac = $Tool; model = $Model }) })); return 'saved' } catch { return $_.Exception.Message }
    }
    $sonuc = & $kaydet $kum $false 'claude' 'claude-haiku-5-5'
    Dogrula 'the card can save a model that only the live list has' ($sonuc -ceq 'saved' -and (& $zincir $yolAyar 'lider') -ceq 'claude/claude-haiku-5-5') $sonuc
    $sonuc = & $kaydet $kum $false 'claude' 'claude-opus-9'
    Dogrula 'an unknown model is refused' ($sonuc -match '^HTTP:400' -and (& $zincir $yolAyar 'lider') -ceq 'claude/claude-haiku-5-5') $sonuc
    $sonuc = & $kaydet (Join-Path $kum 'katlar\korunan-kat-x') $true 'gemini' 'agy-gemini-4.5-carbon-medium'
    Dogrula 'a protected floor refuses Gemini' ($sonuc -match '^HTTP:400' -and (& $zincir $yolKorunan 'lider') -ceq 'claude/claude-opus-5-6') $sonuc

    Write-Host '6. A new model that does not work'
    & $kur; $script:denenen.Clear(); $script:kirik = @{ 'claude/claude-opus-5-6' = 'failed'; 'codex/gpt-6.3-astra' = 'failed'; 'codex/gpt-6.2-sol' = 'later' }
    & $script:InvokeModelUpdate
    Dogrula 'Opus 5.6 failed the trial: Opus 5.5 stays' ((& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-5,codex/gpt-6.1-sol') (& $zincir $yolAyar 'lider')
    Dogrula 'newest failed, next one works: 6-astra -> 6.2-astra' ((& $zincir $yolAyar 'mimar') -ceq 'codex/gpt-6.2-astra,gemini/agy-gemini-4.5-carbon-medium') (& $zincir $yolAyar 'mimar')
    $kat = & $script:SelectModelCatalog ([IO.File]::ReadAllText($yolAyar) | ConvertFrom-Json) $false
    Dogrula 'the card still offers the version that works' (@($kat.claude | ForEach-Object { $_.model }) -ccontains 'claude-opus-5-5')
    $reg = [IO.File]::ReadAllText((Join-Path $kum 'durum\model-registry.json')) | ConvertFrom-Json
    Dogrula 'a limit during the trial is not a failure: tried again within hours' (([datetime]$reg.nextCheck - (Get-Date)).TotalHours -lt 4 -and -not $reg.trials.PSObject.Properties['codex/gpt-6.2-sol'])
    $script:kirik = @{ 'claude/claude-opus-5-6' = 'failed'; 'codex/gpt-6.3-astra' = 'failed' }; $script:denenen.Clear()
    & $script:InvokeModelUpdate -Force
    Dogrula 'the limit is over: GPT-6.2 Sol is in use, a failed model is not tried twice a day' ((& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-5,codex/gpt-6.2-sol' -and ($script:denenen -join ',') -ceq 'codex/gpt-6.2-sol') ($script:denenen -join ',')

    Write-Host '7. Failures and switches'
    & $kur; $script:kirik = @{}; $script:ornek = @{ claude = $claudeHam; codex = 'error: network'; gemini = $null }
    & $script:InvokeModelUpdate
    $kat = & $script:SelectModelCatalog ([IO.File]::ReadAllText($yolAyar) | ConvertFrom-Json) $false
    Dogrula 'one tool answering is enough for that tool; the others keep the manual list' ((& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-6,codex/gpt-6.1-sol' -and @($kat.codex)[0].model -ceq 'gpt-6.1-sol' -and @($kat.gemini)[0].model -ceq 'agy-gemini-4-carbon-medium')
    $script:ornek = @{ claude = $claudeHam.Replace('claude-opus-5-6', 'claude-opus-5-4'); codex = $codexHam; gemini = $geminiHam }
    & $script:InvokeModelUpdate -Force
    Dogrula 'never goes down a version' ((& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-6,codex/gpt-6.2-sol') (& $zincir $yolAyar 'lider')
    & $kur; $script:ornek = @{ claude = $claudeHam; codex = $codexHam; gemini = $geminiHam }
    & $yaz $yolAyar ($ayarAna.Replace('"surum": 1,', '"surum": 1, "model_updates": { "enabled": false },')) -Bom
    Ayarlari-Yukle; $script:guncelleme = 0
    & $script:InvokeModelUpdate
    Dogrula 'model_updates.enabled = false switches everything off' ((& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-5,codex/gpt-6.1-sol' -and $script:guncelleme -eq 0)
    & $kur; Ayarlari-Yukle
    & $yaz $yolKatAyar ('{ "schemaVersion": 2, ' + $ayarKat.TrimStart('{'))
    $once = [IO.File]::ReadAllText($yolKatAyar)
    & $script:InvokeModelUpdate
    Dogrula 'a versioned (canonical) settings record is not rewritten in the old form' ([IO.File]::ReadAllText($yolKatAyar) -ceq $once -and (& $zincir $yolAyar 'lider') -ceq 'claude/claude-opus-5-6,codex/gpt-6.2-sol')

    Write-Host '8. The trial call itself (real code; only the function that starts the Claude CLI is replaced)'
    $script:cevap = $null; $script:cagrilan = ''
    function Claude-Calistir($G) { $script:cagrilan = $G.model; return $script:cevap }
    Ayarlari-Yukle; $Ayar.claude.exe = Join-Path $PSHOME 'powershell.exe'   # any existing file: it is not started
    $once = ($Ayar.roller.PSObject.Properties | ForEach-Object { $_.Name }) -join ','
    foreach ($o in @(@($true, '', 'passed'), @($false, "There's an issue with the selected model (claude-opus-5-6). It may not exist or you may not have access to it.", 'failed'), @($false, "You've hit your session limit", 'later'), @($false, 'zaman aşımı', 'later'))) {
        $script:cevap = [pscustomobject]@{ basarili = $o[0]; metin = 'OFFICE_OK'; hata = $o[1]; sure_sn = 1; arac = ''; model = '' }
        $r = & $gercekDeneme 'claude' 'claude-opus-5-6' ''
        Dogrula "trial answer '$($o[1])' = $($o[2])" ($r.status -ceq $o[2] -and $script:cagrilan -ceq 'claude-opus-5-6') "$($r.status) / $($r.error)"
        Remove-Item -LiteralPath (Join-Path $kum 'durum\kilitler.json') -ErrorAction SilentlyContinue
    }
    Dogrula 'the trial goes through the one gate for agent calls and leaves no role behind' ((($Ayar.roller.PSObject.Properties | ForEach-Object { $_.Name }) -join ',') -ceq $once -and $modHam -match 'Ajan-Cagir' -and $modHam -notmatch '(Claude|Codex|Gemini)-Calistir')

    Write-Host '9. Wiring'
    $ekipM = [IO.File]::ReadAllText((Join-Path $Kaynak 'ekip.ps1')); $ofisM = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\ofis.ps1')); $modM = [IO.File]::ReadAllText((Join-Path $Kaynak 'model-updates.ps1'))
    Dogrula 'the loop runs the daily check' ($ekipM -match '& \$script:InvokeModelUpdate')
    Dogrula 'the panel builds the card list and checks a saved chain with the live list' ($ofisM -match '& \$script:SelectModelCatalog' -and $ofisM -match '& \$script:GetAllowedModels')
    Dogrula 'no new engine function name (dictionary guard)' ($modM -notmatch '(?m)^\s*function\s')
    $uyeSonuc = Uye-Dogrula ([pscustomobject]@{ ad = 'Deneme Uzmanı'; uzmanlik = 'deneme'; yetki = 'yaz'; araclar = @([pscustomobject]@{ arac = 'codex'; model = 'gpt-6.1-sol' }) }) '' $false
    Dogrula 'a new employee starts on the newest tried version' ($uyeSonuc.uye.araclar[0].model -ceq 'gpt-6.2-sol') ([string]$uyeSonuc.uye.araclar[0].model)
    $exit = 0
} catch {
    Write-Host "  [KALDI] $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; $script:Kalan++; $script:Toplam++
} finally {
    if ($katEnv) { $env:AIEKIP_KAT = $katEnv }
    Remove-Item -Recurse -Force -LiteralPath $kum -ErrorAction SilentlyContinue
}
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -or $exit) { exit 1 }
exit 0
