<#
bildirim-ntfy.test.ps1'in host kökü bulma ve [ATLANDI] yolunun testi (#0108). Çevrimdışı; alt süreçte asıl testi koşturur.
  powershell -NoProfile -ExecutionPolicy Bypass -File testler\bildirim-ntfy-ayna.test.ps1 [-Kaynak <betik klasörü>]
#>
param([string]$Kaynak = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$hedef = Join-Path $Kaynak 'testler\bildirim-ntfy.test.ps1'
$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
$ps = (Get-Command powershell.exe).Source
function Kos([string]$Kok, [string]$AynaKok, [string]$Ortam, [bool]$AynaGecir) {
    $eskiOrtam = $env:AIEKIP_AYNA
    $env:AIEKIP_AYNA = $Ortam
    $eskiEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        # -Command: boş -AynaKok '' değeri -File ile iletilemez (boş bağımsız değişken düşer)
        $komut = "& '" + $hedef.Replace("'", "''") + "' -Kaynak '" + $Kok.Replace("'", "''") + "'"
        if ($AynaGecir) { $komut += " -AynaKok '" + $AynaKok.Replace("'", "''") + "'" }
        $komut += '; exit $LASTEXITCODE'
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $komut)
        $cikti = (& $ps @a 2>&1 | Out-String)
        return [pscustomobject]@{ Cikis = $LASTEXITCODE; Cikti = $cikti }
    } finally { $env:AIEKIP_AYNA = $eskiOrtam; $ErrorActionPreference = $eskiEap }
}
function Sonuc([string]$Cikti) {
    $m = [regex]::Match($Cikti, 'Sonuç: (\d+)/(\d+) denetim geçti')
    if ($m.Success) { return @([int]$m.Groups[1].Value, [int]$m.Groups[2].Value) }
    return @(-1, -1)
}

Write-Host "Kaynak: $Kaynak"
Dogrula 'hedef test var' (Test-Path -LiteralPath $hedef)
$bayt = [IO.File]::ReadAllBytes($hedef)
Dogrula 'bildirim-ntfy.test.ps1 UTF-8 BOM ile' ($bayt.Length -gt 3 -and $bayt[0] -eq 0xEF -and $bayt[1] -eq 0xBB -and $bayt[2] -eq 0xBF)
$metin = [IO.File]::ReadAllText($hedef)
Dogrula "'Sonuç: X/Y denetim geçti' biçimi korunmuş" ($metin -match [regex]::Escape('Sonuç: {0}/{1} denetim geçti'))

# host'suz sahte kök: yalnız ortak.ps1 kopyası (kardeş 'ai-ekip-kaynak' da olmayacak biçimde ayrı üst klasör)
$ust = Join-Path $env:TEMP ('ai-ekip-ntfy-ayna-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$hostsuz = Join-Path $ust 'canli'
New-Item -ItemType Directory -Force $hostsuz | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $Kaynak 'ortak.ps1') -Destination $hostsuz
    # host kökü: önce -Kaynak, sonra kardeşi 'ai-ekip-kaynak' (canlıda ayna); asıl testin sezgisiyle aynı
    $hostKok = ''
    $kardesAday = ''; $kUst = Split-Path -Parent $Kaynak; if ($kUst) { $kardesAday = Join-Path $kUst 'ai-ekip-kaynak' }
    foreach ($aday in @($Kaynak, $kardesAday)) {
        if ($aday -and (Test-Path -LiteralPath (Join-Path $aday 'host\studio_yazici.py') -PathType Leaf)) { $hostKok = (Resolve-Path -LiteralPath $aday).Path; break }
    }
    $hostVar = [bool]$hostKok
    Write-Host ("Host kökü: {0}" -f $(if ($hostVar) { $hostKok } else { 'yok' }))

    Write-Host 'H1: host\ olmayan kök -> N5 host denetimi [ATLANDI], kalan 0'
    $r = Kos $hostsuz '' '' $false
    $s = Sonuc $r.Cikti
    Dogrula 'çıkış kodu 0' ($r.Cikis -eq 0) "çıkış $($r.Cikis)"
    Dogrula '[ATLANDI] satırı gerekçesiyle yazıldı' ($r.Cikti -match '\[ATLANDI\].*host\\ klasörü yok: ayna kökü bulunamadı')
    Dogrula 'Atlanan: 1 satırı var' ($r.Cikti -match '(?m)^Atlanan: 1\s*$')
    Dogrula 'Host kökü: yok yazıldı' ($r.Cikti -match 'Host kökü\s*: yok')
    Dogrula 'toplam > 0 ve geçen = toplam (kalan 0)' ($s[1] -gt 0 -and $s[0] -eq $s[1]) "$($s[0])/$($s[1])"
    Dogrula 'atlanan denetim geçti sayılmadı (KALDI yok)' ($r.Cikti -notmatch '\[KALDI\]')
    $toplamHostsuz = $s[1]

    Write-Host 'H2: boş -AynaKok host\ bulmaz, atlanır'
    $r = Kos $hostsuz '' '' $true
    $s = Sonuc $r.Cikti
    Dogrula 'boş -AynaKok: [ATLANDI], çıkış 0' ($r.Cikis -eq 0 -and $r.Cikti -match '\[ATLANDI\]') "çıkış $($r.Cikis)"
    Dogrula 'boş -AynaKok: toplam aynı' ($s[1] -eq $toplamHostsuz) "$($s[1])"

    if ($hostVar) {
        Write-Host 'H3: host\ bulunan kök (ayna / dal ya da kardeş ayna) -> host denetimi koşar, atlanmaz'
        $r = Kos $Kaynak '' '' $false
        $s = Sonuc $r.Cikti
        Dogrula 'çıkış 0, kalan 0' ($r.Cikis -eq 0 -and $s[0] -eq $s[1] -and $s[1] -gt 0) "$($s[0])/$($s[1]) çıkış $($r.Cikis)"
        Dogrula '[ATLANDI] yok, Atlanan satırı yok' ($r.Cikti -notmatch '\[ATLANDI\]' -and $r.Cikti -notmatch '(?m)^Atlanan:')
        Dogrula 'host denetimi gerçekten koşuldu (toplam, hostsuz koşudan 1 fazla)' ($s[1] -eq ($toplamHostsuz + 1)) "$($s[1]) / $toplamHostsuz"
        Dogrula 'Host kökü başlıkta yazılı' ($r.Cikti -match 'Host kökü\s*: \S')

        Write-Host 'H4: -AynaKok ile açık yol'
        $r = Kos $hostsuz $hostKok '' $true
        $s = Sonuc $r.Cikti
        Dogrula '-AynaKok: host denetimi koştu, atlanmadı, çıkış 0' ($r.Cikis -eq 0 -and $r.Cikti -notmatch '\[ATLANDI\]' -and $s[1] -eq ($toplamHostsuz + 1)) "$($s[0])/$($s[1])"

        Write-Host 'H5: AIEKIP_AYNA ortam değişkeni'
        $r = Kos $hostsuz '' $hostKok $false
        $s = Sonuc $r.Cikti
        Dogrula 'AIEKIP_AYNA: host denetimi koştu, atlanmadı, çıkış 0' ($r.Cikis -eq 0 -and $r.Cikti -notmatch '\[ATLANDI\]' -and $s[1] -eq ($toplamHostsuz + 1)) "$($s[0])/$($s[1])"

        Write-Host 'H6: geçersiz -AynaKok, sonraki adaya (ortam değişkeni) düşer'
        $r = Kos $hostsuz (Join-Path $ust 'yok-boyle-bir-klasor') $hostKok $true
        Dogrula 'geçersiz -AynaKok atlanıp AIEKIP_AYNA kullanıldı' ($r.Cikis -eq 0 -and $r.Cikti -notmatch '\[ATLANDI\]')
    } else {
        Write-Host '  [ATLANDI] H3-H6 (-Kaynak ve kardeşi ai-ekip-kaynak içinde host\studio_yazici.py yok: ayna kökü bulunamadı)'
    }
} finally {
    Remove-Item -LiteralPath $ust -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
