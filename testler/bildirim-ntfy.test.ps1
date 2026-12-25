<#
bildirim-ntfy.test.ps1 - A8: uygulama kapalıyken bildirim yolu (motorun mevcut ntfy yolu, değişmeden) ve uygulama açıkken
host'un okuduğu bildirim dosyası. ortak.ps1'deki gerçek Bildir / Ntfy-Gonder işlevleri ayrıştırılıp (AST) kum havuzunda
çalıştırılır; ntfy sunucusu 127.0.0.1'de rastgele portta sahte bir TcpListener'dır. Gerçek ntfy konusu, ayarlar.json ve canlı
ofis hiç okunmaz; internete çıkılmaz.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\bildirim-ntfy.test.ps1 [-Kaynak <betik klasörü>] [-AynaKok <ayna deposu>] [-Koru]

host\ klasörü (Python host) yalnız ayna deposundadır; canlı ofiste yoktur. N5'in host denetimi için kök sırayla aranır:
-AynaKok, $env:AIEKIP_AYNA, -Kaynak, -Kaynak'ın kardeşi 'ai-ekip-kaynak'. Hiçbirinde host\studio_yazici.py yoksa o denetim
gerekçesiyle [ATLANDI] yazılır: kalanı artırmaz, geçti de sayılmaz (toplama girmez).
#>
param([string]$Kaynak = '', [string]$AynaKok = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path

function Host-Kok-Bul([string[]]$Adaylar) {
    foreach ($a in $Adaylar) {
        if (-not $a) { continue }
        $py = Join-Path $a 'host\studio_yazici.py'
        if (Test-Path -LiteralPath $py -PathType Leaf) { return (Resolve-Path -LiteralPath $a).Path }
    }
    return $null
}
$kaynakUst = Split-Path -Parent $Kaynak
$kardes = ''; if ($kaynakUst) { $kardes = Join-Path $kaynakUst 'ai-ekip-kaynak' }
$hostAdaylari = @($AynaKok, $env:AIEKIP_AYNA, $Kaynak, $kardes)
$hostKok = Host-Kok-Bul $hostAdaylari
$hostAranan = (@($hostAdaylari | Where-Object { $_ }) | ForEach-Object { Join-Path $_ 'host' }) -join '; '

$kum = Join-Path $env:TEMP ('ai-ekip-bildirim-ntfy-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
if ($hostKok) { Write-Host "Host kökü  : $hostKok" } else { Write-Host 'Host kökü  : yok' }
Write-Host "Kum havuzu : $kum"

$script:Kalan = 0; $script:Toplam = 0; $script:Atlanan = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}
# Koşulamayan denetim: Toplam / Kalan değişmez, ayrıca sayılır ve gerekçesi yazılır
function Atla([string]$Ad, [string]$Gerekce) {
    $script:Atlanan++
    Write-Host ("  [ATLANDI] {0} ({1})" -f $Ad, $Gerekce)
}

# ---------------------------------------------------------------- ortak.ps1'den yalnız iki işlev (gerçek kod) + küçük sahteler
$ortak = Join-Path $Kaynak 'ortak.ps1'
$hata = $null
$agac = [System.Management.Automation.Language.Parser]::ParseFile($ortak, [ref]$null, [ref]$hata)
foreach ($ad in @('Ntfy-Gonder', 'Bildir')) {
    $f = $agac.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $ad }.GetNewClosure(), $true)
    if (-not $f) { throw "ortak.ps1 içinde $ad bulunamadı" }
    . ([scriptblock]::Create($f.Extent.Text))
}
$script:Utf8 = New-Object Text.UTF8Encoding $false
$script:YolDurum = Join-Path $kum 'durum'
New-Item -ItemType Directory -Force $script:YolDurum | Out-Null
$script:KatKimligi = 'ana'
$script:Kat = $null
$script:Gunlukler = New-Object System.Collections.ArrayList
function Gunluk([string]$Mesaj, [string]$Seviye = 'BILGI') { [void]$script:Gunlukler.Add("$Seviye $Mesaj") }
function Simdi { (Get-Date).ToString('o') }
function Json-Oku([string]$Yol) { if (Test-Path -LiteralPath $Yol) { return ([IO.File]::ReadAllText($Yol) | ConvertFrom-Json) }; return $null }
function Json-Yaz($Nesne, [string]$Yol) { [IO.File]::WriteAllText($Yol, ($Nesne | ConvertTo-Json -Depth 10)) }
function Ayarla($Nesne, [string]$Ad, $Deger) { $Nesne | Add-Member -Force -NotePropertyName $Ad -NotePropertyValue $Deger }
function Toast-Goster([string]$Baslik, [string]$Metin) { [void]$script:Gunlukler.Add('TOAST') }

function Ayar-Kur([string]$Kanal, [int]$Port) {
    $script:Ayar = [pscustomobject]@{ bildirim = [pscustomobject]@{
        masaustu = $false; ayni_bildirim_arasi_dk = 0
        telefon = [pscustomobject]@{ kanal = $Kanal; ntfy_sunucu = "http://127.0.0.1:$Port"; ntfy_konu = 'a8-sahte-konu' } } }
}

# Sahte ntfy: tek bağlantıyı kabul eder, istek satırını ve gövdeyi döndürür, 200 yanıtlar (ayrı runspace'te)
$dinleyici = {
    param($l)
    $c = $l.AcceptTcpClient()
    try {
        $c.ReceiveTimeout = 10000
        $s = $c.GetStream()
        $tampon = New-Object byte[] 65536
        $ham = New-Object System.Collections.Generic.List[byte]
        $uzunluk = -1; $basSonu = -1
        while ($true) {
            $n = $s.Read($tampon, 0, $tampon.Length)
            if ($n -le 0) { break }
            $ham.AddRange([byte[]]$tampon[0..($n - 1)])
            $metin = [Text.Encoding]::ASCII.GetString($ham.ToArray())
            if ($basSonu -lt 0) {
                $basSonu = $metin.IndexOf("`r`n`r`n")
                if ($basSonu -ge 0 -and $metin -match '(?im)^Content-Length:\s*(\d+)') { $uzunluk = [int]$Matches[1] }
            }
            if ($basSonu -ge 0 -and $ham.Count -ge $basSonu + 4 + [math]::Max(0, $uzunluk)) { break }
        }
        $dizi = $ham.ToArray()
        $bas = [Text.Encoding]::ASCII.GetString($dizi, 0, $basSonu)
        $govde = [Text.Encoding]::UTF8.GetString($dizi, $basSonu + 4, $dizi.Length - $basSonu - 4)
        $yanit = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: 2`r`nConnection: close`r`n`r`n{}")
        $s.Write($yanit, 0, $yanit.Length)
        $s.Flush()
        return [pscustomobject]@{ ilk = ($bas -split "`r`n")[0]; govde = $govde }
    } finally { $c.Close() }
}

$l = $null; $rs = $null
try {
    $l = New-Object System.Net.Sockets.TcpListener ([Net.IPAddress]::Parse('127.0.0.1')), 0
    $l.Start()
    $port = ([Net.IPEndPoint]$l.LocalEndpoint).Port

    Write-Host 'N1: kanal ntfy -> motor sahte ntfy sunucusuna yollar (uygulama kapalıyken yol)'
    Ayar-Kur 'ntfy' $port
    $rs = [powershell]::Create()
    [void]$rs.AddScript($dinleyici).AddArgument($l)
    $is = $rs.BeginInvoke()
    Bildir -Baslik 'Görev #0042 tamamlandı' -Metin 'İnceleme geçti; ışıklar yeşil.' -Onem 'yuksek'
    $bitti = $is.AsyncWaitHandle.WaitOne(15000)
    Dogrula 'sahte ntfy isteği aldı' $bitti
    $sonuc = $null
    if ($bitti) { $sonuc = @($rs.EndInvoke($is))[0] }
    Dogrula 'yöntem POST, kök yol' ($sonuc -and $sonuc.ilk -match '^POST / HTTP/1\.1$') ([string]$sonuc.ilk)
    $j = $null; try { $j = $sonuc.govde | ConvertFrom-Json } catch {}
    Dogrula 'gövde: konu, başlık, metin, öncelik (yüksek = 4)' ($j -and $j.topic -eq 'a8-sahte-konu' -and $j.title -eq 'Görev #0042 tamamlandı' -and $j.message -eq 'İnceleme geçti; ışıklar yeşil.' -and [int]$j.priority -eq 4)
    Dogrula 'gönderim hatası günlüğe düşmedi' (-not ($script:Gunlukler | Where-Object { $_ -match 'Telefon bildirimi gönderilemedi' }))

    Write-Host 'N2: aynı satır host''un okuduğu dosyaya yazıldı (uygulama açıkken yol)'
    $dosya = Join-Path $script:YolDurum 'bildirimler.jsonl'
    $satirlar = @([IO.File]::ReadAllLines($dosya, $script:Utf8) | Where-Object { $_ })
    $s1 = $satirlar[-1] | ConvertFrom-Json
    Dogrula 'bildirimler.jsonl: {zaman, baslik, metin, onem}' ($s1.baslik -eq 'Görev #0042 tamamlandı' -and $s1.metin -eq 'İnceleme geçti; ışıklar yeşil.' -and $s1.onem -eq 'yuksek' -and [string]$s1.zaman)
    $bomYok = [IO.File]::ReadAllBytes($dosya)
    Dogrula 'dosya BOM''suz UTF-8 ve satır \n ile biter' ($bomYok[0] -ne 0xEF -and $bomYok[-1] -eq 10)

    Write-Host 'N3: kanal yok -> hiçbir istek gelmez (kanal kapalı)'
    $rs.Dispose(); $rs = $null
    Ayar-Kur 'yok' $port
    Bildir -Baslik 'Kanal kapalı' -Metin 'gitmemeli'
    $gelen = $false
    $son = (Get-Date).AddSeconds(2)
    while ((Get-Date) -lt $son) { if ($l.Pending()) { $gelen = $true; break }; Start-Sleep -Milliseconds 100 }
    Dogrula 'sahte ntfy''ye bağlantı yok' (-not $gelen)
    Dogrula 'dosya satırı yine yazıldı (uygulama açıkken bant)' ((@([IO.File]::ReadAllLines($dosya, $script:Utf8) | Where-Object { $_ })[-1] | ConvertFrom-Json).baslik -eq 'Kanal kapalı')

    Write-Host 'N4: ntfy sunucusu kapalı (host / ağ yok) -> motor çökmez, uyarı günlüğe'
    $l.Stop(); $l = $null
    Ayar-Kur 'ntfy' $port
    $patladi = $false
    try { Bildir -Baslik 'Sunucu yok' -Metin 'ulaşılamaz' } catch { $patladi = $true }
    Dogrula 'Bildir hata fırlatmadı' (-not $patladi)
    Dogrula 'gönderilemedi uyarısı günlükte' ([bool]($script:Gunlukler | Where-Object { $_ -match '^UYARI Telefon bildirimi gönderilemedi' }))

    Write-Host 'N5: Creative Studio telefon bildirimi varsayılan kapalı (sahip kararı)'
    $n5Ad = 'host Studio eylem tablosunda bildirim / telefon yazan eylem yok'
    if ($hostKok) {
        $sozlesme = Join-Path $hostKok 'host\studio_yazici.py'
        $py = [IO.File]::ReadAllText($sozlesme)
        $eylemler = [regex]::Match($py, '(?s)EYLEMLER = \{(.*?)\n\}').Groups[1].Value
        Dogrula $n5Ad ($eylemler -and $eylemler -notmatch '(?i)notify|bildirim|telefon')
    } else {
        Atla $n5Ad "host\ klasörü yok: ayna kökü bulunamadı (aranan: $hostAranan)"
    }
    Dogrula 'motor yolu Studio uygulama katına dokunmaz (Bildir yalnız ekip katının durum klasörüne yazar)' ((Get-Command Bildir).Definition -notmatch '(?i)studio')
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    if ($rs) { $rs.Dispose() }
    if ($l) { $l.Stop() }
    Write-Host ''
    Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
    if ($script:Atlanan -gt 0) { Write-Host ("Atlanan: {0}" -f $script:Atlanan) }
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "Kum havuzu korundu: $kum" }
}
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
