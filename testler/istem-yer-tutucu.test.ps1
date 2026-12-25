<#
istem-yer-tutucu.test.ps1 - Yaratıcı hat istem şablonlarının yer tutucu sözleşmesi (#0244): yaratici.ps1'in Sablon-Doldur'a verdiği anahtar kümesi
betikten AYRIŞTIRILIR (adlar kodda sabit yazılmaz); yaratıcı hattın 7 şablonundaki (ve varsa kat geçersiz kılmalarındaki) her {YER_TUTUCU}
bu kümede olmalı, DOCUMENTS kümede bulunmalı ve gerçek Sablon-Doldur ile işlenen hiçbir şablonda çözülmemiş yer tutucu kalmamalı.
Çevrimdışıdır; canlı ofise dokunmaz.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\istem-yer-tutucu.test.ps1 [-Kaynak <betik klasörü>]
#>
param([string]$Kaynak = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
function Betik-Ayristir([string]$Yol) {
    $tok = $null; $hata = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Yol, [ref]$tok, [ref]$hata)
    if (@($hata).Count) { throw "ayrışmadı: $(Split-Path -Leaf $Yol)" }
    return $ast
}
try {
    Write-Host "Kaynak: $Kaynak"
    $utf8 = New-Object Text.UTF8Encoding($false)
    $yy = Join-Path $Kaynak 'yaratici.ps1'
    $astY = Betik-Ayristir $yy
    # 1) Sablon-Doldur çağrılarındaki anahtar kümesi (hashtable anahtarları), betikten ayrıştırılır
    $anahtar = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $cagrilar = @($astY.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Sablon-Doldur' }, $true))
    foreach ($c in $cagrilar) {
        foreach ($e in $c.CommandElements) {
            if ($e -is [Management.Automation.Language.HashtableAst]) { foreach ($kv in $e.KeyValuePairs) { [void]$anahtar.Add([string]$kv.Item1.Value) } }
        }
    }
    Dogrula 'yaratici.ps1 Sablon-Doldur çağrısı ve anahtar kümesi ayrıştırıldı' ($cagrilar.Count -ge 1 -and $anahtar.Count -ge 1) "çağrı $($cagrilar.Count), anahtar $($anahtar.Count)"
    Dogrula 'anahtar kümesinde DOCUMENTS var' ($anahtar.Contains('DOCUMENTS'))
    Dogrula 'her anahtar [A-Z_]+ desenine uyar (Sablon-Doldur onu değiştirir)' (@($anahtar | Where-Object { $_ -cnotmatch '^[A-Z_]+$' }).Count -eq 0)
    # 2) Yaratıcı hattın şablon adları: Yaratici-Rol-Calistir çağrılarının 3. argümanı (.md), betikten okunur
    $sablonlar = New-Object 'System.Collections.Generic.List[string]'
    foreach ($m in [regex]::Matches([IO.File]::ReadAllText($yy, $utf8), "Yaratici-Rol-Calistir\s+\`$G\s+'[^']+'\s+'([^']+\.md)'")) { if (-not $sablonlar.Contains($m.Groups[1].Value)) { $sablonlar.Add($m.Groups[1].Value) } }
    Dogrula 'yaratıcı hattın 7 şablonu betikten bulundu' ($sablonlar.Count -eq 7) "bulunan $($sablonlar.Count)"
    # 3) Şablonlardaki ve varsa kat geçersiz kılmalarındaki her {YER_TUTUCU} anahtar kümesinde mi
    $dosyalar = @()
    foreach ($s in $sablonlar) {
        $dosyalar += (Join-Path (Join-Path $Kaynak 'istemler') $s)
        $kat = Join-Path $Kaynak 'katlar'
        if (Test-Path -LiteralPath $kat) { foreach ($kd in @(Get-ChildItem -LiteralPath $kat -Directory)) { $g = Join-Path (Join-Path $kd.FullName 'istemler') $s; if (Test-Path -LiteralPath $g) { $dosyalar += $g } } }
    }
    $yok = @(); $kullanilan = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($d in $dosyalar) {
        if (-not (Test-Path -LiteralPath $d)) { $yok += (Split-Path -Leaf $d); continue }
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($d, $utf8), '\{([A-Z_]+)\}')) { [void]$kullanilan.Add($m.Groups[1].Value); if (-not $anahtar.Contains($m.Groups[1].Value)) { $yok += (Split-Path -Leaf $d) } }
    }
    Dogrula "$($dosyalar.Count) şablon dosyasındaki her yer tutucu anahtar kümesinde" ($yok.Count -eq 0 -and $dosyalar.Count -ge 7) "eksik $(@($yok | Select-Object -Unique).Count) dosya"
    Dogrula 'DOCUMENTS yer tutucusu en az bir şablonda kullanılıyor' ($kullanilan.Contains('DOCUMENTS'))
    # 4) Gerçek Sablon-Doldur ile işle (ortak.ps1'den ayrıştırılır): anahtar kümesinin her üyesine değer verilince çözülmemiş yer tutucu kalmamalı
    $astO = Betik-Ayristir (Join-Path $Kaynak 'ortak.ps1')
    $kod = ''
    foreach ($ad in @('Metin-Oku', 'Sablon-Doldur')) {
        $f = @($astO.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $ad }, $true)) | Select-Object -First 1
        if (-not $f) { throw "ortak.ps1 içinde $ad yok" }
        $kod += $f.Extent.Text + "`r`n"
    }
    $global:Utf8 = $utf8; $global:YolIstem = Join-Path $Kaynak 'istemler'; $global:YolKatIstem = $global:YolIstem
    Invoke-Expression ($kod -replace '(?m)^function (\S+)', 'function global:$1')
    $deg = @{}; foreach ($k in $anahtar) { $deg[$k] = "deneme-$($k.ToLowerInvariant())" }
    $kalanYer = @(); $bos = @()
    foreach ($s in $sablonlar) {
        $r = Sablon-Doldur $s $deg
        if (-not $r) { $bos += $s }
        foreach ($m in [regex]::Matches($r, '\{[A-Z_]+\}')) { $kalanYer += $s }
    }
    Dogrula 'işlenen 7 şablonda çözülmemiş {YER_TUTUCU} kalmadı' ($kalanYer.Count -eq 0 -and $bos.Count -eq 0 -and $sablonlar.Count -eq 7) "kalan $($kalanYer.Count), boş $($bos.Count)"
    $r2 = Sablon-Doldur 'karar-verici.md' $deg
    Dogrula 'DOCUMENTS değeri karar-verici şablonunda yerine konuyor' ($r2.Contains('deneme-documents'))
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    Write-Host ''
    Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
}
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
