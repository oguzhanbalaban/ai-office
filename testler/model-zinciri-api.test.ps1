<#
model-zinciri-api.test.ps1 - panelin /api/model-zinciri ucunu çalışan bir panel kopyasında sınar (ENV-045) ve
"Katı kapat", "Durdur / Başlat", "Ofisi kapat" etiketlerinin Türkçe karakterleriyle birebir korunduğunu denetler (ölçüt 11).
  * Etiketler: bina.html ve panel.html içinde sıralı (ordinal, büyük/küçük harf duyarlı) arama; I/İ ve ı/i ayrımı ayrıca sınanır.
  * Yazıcı bayrağı kapalı (varsayılan, canlı davranış): geçerli zincir 200 ile ayarlar.json > roller'a yazılır, diğer bloklar
    değişmez, artık .tmp kalmaz; bilinmeyen araç 400 döner ve dosya değişmez.
  * Yazıcı bayrağı açık (yalnız kum havuzunda): sayı olmayan / mantıksal / negatif revizyon 400, eski revizyon 409 döner ve
    hiçbir dosya değişmez; doğru revizyonla yazım manifest revizyonunu 1 artırır, eski görünüm (roller) aynı değeri taşır.
Panelin bir kopyası kum havuzunda ayrı kilit adı ve ayrı portla çalışır; canlı panele ve canlı katlara dokunmaz. Yapay zeka aracı
çağrılmaz, ekip döngüsü başlatılmaz (kum havuzunda DURDUR dosyası vardır). Bütün sonuçlar simüledir.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\model-zinciri-api.test.ps1 [-Kaynak <betik klasörü>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru, [int]$Port = 8796)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-model-zinciri-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"
$utf8 = New-Object Text.UTF8Encoding $false
$bom = New-Object Text.UTF8Encoding $true
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

$gecen = 0; $kalan = 0
function Denetim([string]$Ad, [bool]$Sonuc) {
    if ($Sonuc) { $script:gecen++; Write-Host "  [GEÇTİ] (simüle) $Ad" -ForegroundColor Green } else { $script:kalan++; Write-Host "  [KALDI] $Ad" -ForegroundColor Red }
}
function Bekle([scriptblock]$Kosul, [int]$Sn = 15) {
    $son = (Get-Date).AddSeconds($Sn)
    while ((Get-Date) -lt $son) { if (& $Kosul) { return $true }; Start-Sleep -Milliseconds 250 }
    return [bool](& $Kosul)
}
function Sha([string]$Yol) {
    $h = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($h.ComputeHash([IO.File]::ReadAllBytes($Yol)))).Replace('-', '') } finally { $h.Dispose() }
}
function Var-mi([string]$Metin, [string]$Aranan) { return ($Metin.IndexOf($Aranan, [StringComparison]::Ordinal) -ge 0) }

# --- 1. Etiketler ve Türkçe harf ayrımı (ölçüt 11)
$bina = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\bina.html'), $utf8)
$panel = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\panel.html'), $utf8)
# E02a (#0178): bina.html görünür metni katalogda (lang\tr.json); Türkçe etiketler katalogda birebir, sayfa katalog anahtarını kullanır
$trKatalog = [IO.File]::ReadAllText((Join-Path $Kaynak 'lang\tr.json'), $utf8)
Denetim 'etiket "Katı kapat" TR kataloğunda birebir, bina.html anahtarı kullanıyor' ((Var-mi $trKatalog '"building.closeFloor": "Katı kapat"') -and (Var-mi $bina "dilMetni('building.closeFloor'"))
Denetim 'etiket "⏹ Durdur" ve "▶ Başlat" TR kataloğunda birebir, bina.html anahtarları kullanıyor' ((Var-mi $trKatalog '"building.stop": "⏹ Durdur"') -and (Var-mi $trKatalog '"building.start": "▶ Başlat"') -and (Var-mi $bina "dilMetni('building.stop'") -and (Var-mi $bina "dilMetni('building.start'"))
Denetim 'etiket "Ofisi kapat" TR kataloğunda birebir, panel katalog anahtarını kullanıyor' ((Var-mi $trKatalog '"panel.closeOffice": "🌙 Ofisi kapat"') -and (Var-mi $panel 'data-i18n="panel.closeOffice"'))
Denetim 'noktalı i ile yazılmış yanlış etiket yok ("Kati kapat", "Baslat")' (-not (Var-mi $trKatalog '"Kati kapat"') -and -not (Var-mi $trKatalog '"▶ Baslat"') -and -not (Var-mi $bina "'Kati kapat'") -and -not (Var-mi $bina "'▶ Baslat'"))
# Ordinal karşılaştırma ı/i ve I/İ'yi ayırır; OrdinalIgnoreCase ise ı ile i'yi aynı sayar (etiket aramasında kullanılmamalı)
Denetim 'I/İ ve ı/i: sıralı karşılaştırma ayırır' (-not [string]::Equals('Katı kapat', 'Kati kapat', [StringComparison]::Ordinal) -and -not [string]::Equals('İ', 'I', [StringComparison]::Ordinal) -and ('ı' -cne 'i'))
# Türkçe kültürde ı↔I ve i↔İ eşleşir; değişmez (invariant) kültürde i→I olur, İ hiçbir zaman i'ye inmez.
# Not: .NET Framework 4'te ToUpperInvariant noktasız ı'yı olduğu gibi bırakır, bu yüzden ı için tr-TR kullanılır.
$tr = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')
Denetim 'I/İ ve ı/i: tr-TR büyük/küçük harf çevirmesi Türkçe kurala uyar' (('Katı kapat'.ToUpper($tr) -ceq 'KATI KAPAT') -and ('kati'.ToUpper($tr) -ceq 'KATİ') -and ('KATI'.ToLower($tr) -ceq 'katı') -and ('İ'.ToLower($tr) -ceq 'i'))
Denetim 'I/İ ve ı/i: değişmez kültür Türkçe kuralı uygulamaz' (('i'.ToUpperInvariant() -ceq 'I') -and ('İ'.ToLowerInvariant() -cne 'i') -and ('kati'.ToUpperInvariant() -cne 'KATİ'))

# --- 2. kum havuzu: kod + ana kat
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
foreach ($j in 'ayarlar.json', 'kadro.json') { Copy-Item -LiteralPath (Join-Path $Kaynak $j) -Destination $kum }
$yolAyar = Join-Path $kum 'ayarlar.json'
$ay = [IO.File]::ReadAllText($yolAyar, $utf8) | ConvertFrom-Json
if ($ay.bildirim) { $ay.bildirim.masaustu = $false; if ($ay.bildirim.telefon) { $ay.bildirim.telefon.kanal = 'yok' } }
if ($ay.PSObject.Properties['ajan_manifesti']) { $ay.PSObject.Properties.Remove('ajan_manifesti') }
[IO.File]::WriteAllText($yolAyar, ($ay | ConvertTo-Json -Depth 12), $utf8)
New-Item -ItemType Directory -Force (Join-Path $kum 'ofis') | Out-Null
foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Kaynak 'ofis') -File | Where-Object { $_.Extension -in '.ps1', '.html', '.png', '.ico' })) {
    $hedef = Join-Path (Join-Path $kum 'ofis') $f.Name
    if ($f.Name -eq 'ofis.ps1') {
        $t = [IO.File]::ReadAllText($f.FullName, $utf8).Replace("'Local\AIEkipOfis'", "'Local\AIEkipOfisModelZinciriTesti'")
        [IO.File]::WriteAllText($hedef, $t, $bom)
    } else { Copy-Item -LiteralPath $f.FullName -Destination $hedef }
}
$katlar = [ordered]@{ surum = 1; sirket = 'Test Şirketi'; katlar = @([ordered]@{ id = 'ana'; ad = 'Ana'; kat_no = 1; tur = 'ekip'; kok = '' }) }
[IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), ($katlar | ConvertTo-Json -Depth 6), $utf8)
# Ekip döngüsü başlatılmasın (bekçi durdurulmuş katı başlatmaz)
[IO.File]::WriteAllText((Join-Path $kum 'DURDUR'), 'Ofis kapatıldı ve durduruldu (test)', $utf8)

# Sınanacak rol: kadroda olan, tercihen kritik olmayan pilot rolü
$kadro = [IO.File]::ReadAllText((Join-Path $kum 'kadro.json'), $utf8) | ConvertFrom-Json
$adaylar = @(@($kadro.uyeler) | ForEach-Object { [string]$_.anahtar } | Where-Object { $_ -cmatch '^[a-z0-9-]{1,40}$' })
$rol = $(if ($adaylar -ccontains 'ses-tasarimci') { 'ses-tasarimci' } else { $adaylar[0] })
$modeller = @('sonnet', 'opus')
if ($ay.model_katalogu -and $ay.model_katalogu.PSObject.Properties['claude']) {
    $km = @(@($ay.model_katalogu.claude) | ForEach-Object { [string]$_.model } | Where-Object { $_ -cmatch '^[A-Za-z0-9._-]{1,60}$' })
    if ($km.Count -ge 2) { $modeller = @($km[0], $km[1]) } elseif ($km.Count -eq 1) { $modeller = @($km[0], $km[0]) }
}
Write-Host "Rol        : $rol"

function Ust-Bloklar-Rollersiz([string]$Yol) {
    $o = [IO.File]::ReadAllText($Yol, $utf8) | ConvertFrom-Json
    $o.PSObject.Properties.Remove('roller')
    return ($o | ConvertTo-Json -Depth 12 -Compress)
}
function Roller-Ilk-Model([string]$Yol) {
    $o = [IO.File]::ReadAllText($Yol, $utf8) | ConvertFrom-Json
    if (-not $o.roller.PSObject.Properties[$rol]) { return '' }
    return [string](@($o.roller.$rol)[0].model)
}

$surec = $null
try {
    $surec = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $kum 'ofis\ofis.ps1'), '-Port', $Port, '-BosKapanDk', '0') -WindowStyle Hidden -PassThru
    $sunucu = Join-Path $kum 'ofis\sunucu.json'
    if (-not (Bekle { Test-Path -LiteralPath $sunucu } 40)) { throw 'test sunucusu başlamadı (ofis\ofis.log)' }
    $p = [int](Get-Content -LiteralPath $sunucu -Raw | ConvertFrom-Json).port
    $taban = "http://127.0.0.1:$p"
    $sayfa = Invoke-WebRequest -Uri "$taban/" -UseBasicParsing -TimeoutSec 20
    $anahtar = [regex]::Match($sayfa.Content, "ANAHTAR\s*=\s*'([^']+)'").Groups[1].Value
    function Api([string]$Yol, $Govde = $null) {
        $rq = [Net.HttpWebRequest]::Create("$taban$Yol"); $rq.Timeout = 30000; $rq.KeepAlive = $false; $rq.Proxy = $null
        $rq.Headers.Add('X-Ofis-Anahtar', $anahtar)
        if ($null -ne $Govde) {
            $rq.Method = 'POST'; $b = [Text.Encoding]::UTF8.GetBytes(($Govde | ConvertTo-Json -Compress -Depth 6))
            $rq.ContentType = 'application/json; charset=utf-8'; $rq.ContentLength = $b.Length
            $s = $rq.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
        }
        try { $y = $rq.GetResponse() } catch [Net.WebException] { $y = $_.Exception.Response; if (-not $y) { throw } }
        try { $m = (New-Object IO.StreamReader($y.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd(); return [pscustomobject]@{ kod = [int]$y.StatusCode; j = $(try { $m | ConvertFrom-Json } catch { $null }) } } finally { $y.Close() }
    }
    $pidOnce = $surec.Id
    Denetim 'sunulan bina sayfası "Katı kapat" / "Başlat" etiketlerini taşır' ((Var-mi $sayfa.Content 'Katı kapat') -and (Var-mi $sayfa.Content 'Başlat'))

    # --- 3. yazıcı kapalı (varsayılan)
    $ustOnce = Ust-Bloklar-Rollersiz $yolAyar
    $r = Api '/api/model-zinciri' @{ rol = $rol; zincir = @(@{ arac = 'claude'; model = $modeller[0] }) }
    Denetim "bayrak kapalı: geçerli zincir 200 ($($r.kod))" ($r.kod -eq 200 -and $r.j.basarili -eq $true)
    Denetim 'bayrak kapalı: ayarlar.json > roller güncellendi, JSON geçerli' ((Roller-Ilk-Model $yolAyar) -ceq $modeller[0])
    Denetim 'bayrak kapalı: roller dışındaki bloklar değişmedi' ((Ust-Bloklar-Rollersiz $yolAyar) -ceq $ustOnce)
    Denetim 'bayrak kapalı: kök klasörde artık .tmp yok' (@(Get-ChildItem -LiteralPath $kum -File -Filter '*.tmp*').Count -eq 0)
    Denetim 'bayrak kapalı: manifest klasörü oluşturulmadı' (-not (Test-Path -LiteralPath (Join-Path $kum 'ajanlar')))
    $sOnce = Sha $yolAyar
    $r = Api '/api/model-zinciri' @{ rol = $rol; zincir = @(@{ arac = 'bilinmeyen'; model = 'x' }) }
    Denetim "bayrak kapalı: bilinmeyen araç 400 ($($r.kod)), dosya değişmedi" ($r.kod -eq 400 -and (Sha $yolAyar) -ceq $sOnce)
    $r = Api '/api/model-zinciri' @{ rol = 'yok-boyle-rol'; zincir = @(@{ arac = 'claude'; model = $modeller[0] }) }
    Denetim "bayrak kapalı: kadroda olmayan rol 404 ($($r.kod))" ($r.kod -eq 404 -and (Sha $yolAyar) -ceq $sOnce)

    # --- 4. yazıcı açık (yalnız kum havuzu): önce aktarım, sonra bayrak
    $yardimci = Join-Path $kum 'yardimci'; New-Item -ItemType Directory -Force $yardimci | Out-Null
    $aktarBetigi = Join-Path $yardimci 'aktar.ps1'
    [IO.File]::WriteAllText($aktarBetigi, @'
$ErrorActionPreference = 'Stop'
$env:AIEKIP_KAT = ''
$kodKlasoru = Split-Path -Parent $PSScriptRoot
. (Join-Path $kodKlasoru 'ortak.ps1')
. (Join-Path $kodKlasoru 'ekip.ps1')
function Gunluk([string]$Mesaj, [string]$Seviye = 'BILGI') {}
Ayarlari-Yukle
$r = Manifest-Aktar
Write-Output ('AKTARILAN=' + @($r.kayitlar).Count)
'@, $bom)
    $aktarCikti = & $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $aktarBetigi 2>&1 | Out-String
    $manifestYolu = Join-Path $kum "ajanlar\$rol.json"
    Denetim 'aktarım manifest dosyasını üretti' ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $manifestYolu))
    $rev0 = [int](([IO.File]::ReadAllText($manifestYolu, $utf8) | ConvertFrom-Json).revision)
    $ay = [IO.File]::ReadAllText($yolAyar, $utf8) | ConvertFrom-Json
    $ay | Add-Member -NotePropertyName ajan_manifesti -NotePropertyValue ([pscustomobject]@{ pilot = @(); yazici = $true }) -Force
    [IO.File]::WriteAllText($yolAyar, ($ay | ConvertTo-Json -Depth 12), $utf8)
    $uc = { (@($manifestYolu, (Join-Path $kum 'kadro.json'), $yolAyar) | ForEach-Object { Sha $_ }) -join '|' }

    $once = & $uc
    foreach ($kotu in @('abc', $true, -1, '1.5')) {
        $r = Api '/api/model-zinciri' @{ rol = $rol; zincir = @(@{ arac = 'claude'; model = $modeller[1] }); revizyon = $kotu }
        Denetim "bayrak açık: geçersiz revizyon [$kotu] 400 ($($r.kod)), dosyalar değişmedi" ($r.kod -eq 400 -and (& $uc) -ceq $once)
    }
    $r = Api '/api/model-zinciri' @{ rol = $rol; zincir = @(@{ arac = 'claude'; model = $modeller[1] }); revizyon = ($rev0 + 50) }
    Denetim "bayrak açık: eski / uyuşmayan revizyon 409 ($($r.kod)), dosyalar değişmedi" ($r.kod -eq 409 -and (& $uc) -ceq $once)
    $r = Api '/api/model-zinciri' @{ rol = $rol; zincir = @(@{ arac = 'claude'; model = $modeller[1] }); revizyon = $rev0 }
    $m = [IO.File]::ReadAllText($manifestYolu, $utf8) | ConvertFrom-Json
    Denetim "bayrak açık: doğru revizyonla 200 ($($r.kod)), manifest revizyonu $rev0 -> $($m.revision)" ($r.kod -eq 200 -and [int]$m.revision -eq ($rev0 + 1))
    Denetim 'bayrak açık: manifest zinciri ve eski görünüm (roller) aynı değeri taşır' ([string](@($m.execution.provider_chain)[0].model_ref) -ceq $modeller[1] -and (Roller-Ilk-Model $yolAyar) -ceq $modeller[1])
    Denetim 'bayrak açık: kadro.json geçerli JSON ve rol yerinde' (@(([IO.File]::ReadAllText((Join-Path $kum 'kadro.json'), $utf8) | ConvertFrom-Json).uyeler | Where-Object { $_.anahtar -ceq $rol }).Count -eq 1)
    Denetim 'bayrak açık: yarım işlem kaydı kalmadı' (@(Get-ChildItem -LiteralPath (Join-Path $kum 'ajanlar\.islem') -File -ErrorAction SilentlyContinue).Count -eq 0)
    Denetim 'panel süreci yeniden başlamadı (PID aynı)' ([bool](Get-Process -Id $pidOnce -ErrorAction SilentlyContinue) -and [int](Get-Content -LiteralPath $sunucu -Raw | ConvertFrom-Json).port -eq $p)
} catch {
    $script:kalan++; Write-Host "  [KALDI] beklenmeyen hata: $($_.Exception.Message)" -ForegroundColor Red
    if ($aktarCikti) { Write-Host $aktarCikti }
} finally {
    if ($surec) { try { Stop-Process -Id $surec.Id -Force -ErrorAction SilentlyContinue } catch {} }
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($kum) } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch {} }
    Start-Sleep -Milliseconds 500
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $gecen/$($gecen + $kalan) denetim geçti (simüle)"
if ($kalan) { exit 1 }
