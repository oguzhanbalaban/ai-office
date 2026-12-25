<#
uzak-kat-kisiti.test.ps1 - Panelin hesap bazlı kat kısıtını (ofis\uzak.json > kat_kisitlari) sınar: kısıtlı hesap yalnız izinli katın
sayfasını / API'sini görür; bina listesi süzülür, bina geneli yazışmalar boş döner; başka kat, kat aç-kapat, kod çekmecesi ve ofis geneli
eylemler 403; kısıtsız hesap ve yerel istek eskisi gibi; listede olmayan hesap 403.
Panelin bir kopyası kum havuzunda ayrı kilit adı ve ayrı portla çalışır; canlı panele ve canlı katlara dokunmaz.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\uzak-kat-kisiti.test.ps1 [-Kaynak <betik klasörü>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru, [int]$Port = 8797)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-uzak-kisit-testi-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"
$utf8 = New-Object Text.UTF8Encoding $false
$bom = New-Object Text.UTF8Encoding $true

# --- kum havuzu: kod + ana kat + iki alt kat (biri kısıtlı hesabın katı)
Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum
foreach ($j in 'ayarlar.json', 'kadro.json') { Copy-Item -LiteralPath (Join-Path $Kaynak $j) -Destination $kum }
# Kum havuzundan hiçbir bildirim çıkmasın (alt katlar ana ayarları miras alır)
$ay = [IO.File]::ReadAllText((Join-Path $kum 'ayarlar.json'), $utf8) | ConvertFrom-Json
$ay.bildirim.masaustu = $false
if ($ay.bildirim.telefon) { $ay.bildirim.telefon.kanal = 'yok' }
[IO.File]::WriteAllText((Join-Path $kum 'ayarlar.json'), ($ay | ConvertTo-Json -Depth 12), $utf8)
New-Item -ItemType Directory -Force (Join-Path $kum 'ofis') | Out-Null
foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Kaynak 'ofis') -File | Where-Object { $_.Extension -in '.ps1', '.html', '.png', '.ico' })) {
    $hedef = Join-Path (Join-Path $kum 'ofis') $f.Name
    if ($f.Name -eq 'ofis.ps1') {
        # Canlı panelin kilidiyle karışmasın
        $t = [IO.File]::ReadAllText($f.FullName, $utf8).Replace("'Local\AIEkipOfis'", "'Local\AIEkipOfisKisitTesti'")
        [IO.File]::WriteAllText($hedef, $t, $bom)
    } else { Copy-Item -LiteralPath $f.FullName -Destination $hedef }
}
$katlar = [ordered]@{ surum = 1; sirket = 'Test Şirketi'; katlar = @(
        [ordered]@{ id = 'ana'; ad = 'Ana'; kat_no = 3; tur = 'ekip'; kok = '' },
        [ordered]@{ id = 'ozel'; ad = 'Özel Kat'; kat_no = 4; tur = 'ekip'; kok = 'katlar\ozel'; gizli = $true },
        [ordered]@{ id = 'diger'; ad = 'Diğer Kat'; kat_no = 2; tur = 'ekip'; kok = 'katlar\diger' }) }
[IO.File]::WriteAllText((Join-Path $kum 'katlar.json'), ($katlar | ConvertTo-Json -Depth 6), $utf8)
foreach ($k in 'ozel', 'diger') {
    $kk = Join-Path $kum "katlar\$k"; New-Item -ItemType Directory -Force $kk | Out-Null
    Copy-Item -LiteralPath (Join-Path $Kaynak 'kadro.json') -Destination $kk
    [IO.File]::WriteAllText((Join-Path $kk 'ayarlar.json'), '{ "surum": 1 }', $utf8)
    [IO.File]::WriteAllText((Join-Path $kk 'DURDUR'), 'Ofis kapatıldı (test)', $utf8)
}
$uzakHost = 'test-makine.tailtest.ts.net'
# #0297 G02: bos@ is BOTH an allowed account and has an empty restriction (the reported case: it used to become unrestricted);
# yok@ has null, bozuk@ has an invalid floor id, nesne@ has an object instead of a list. All must be denied (fail closed).
$uzak = [ordered]@{ hostlar = @($uzakHost); kullanicilar = @('sahip@test.example', 'bos@test.example')
    kat_kisitlari = [ordered]@{ 'kisitli@test.example' = @('ozel'); 'bos@test.example' = @(); 'yok@test.example' = $null; 'bozuk@test.example' = @('ozel', 'x y'); 'nesne@test.example' = [ordered]@{ kat = 'ozel' } } }
[IO.File]::WriteAllText((Join-Path $kum 'ofis\uzak.json'), ($uzak | ConvertTo-Json -Depth 5), $utf8)
# #0297 G03: a task workspace (main floor) with a file, a junction that leaves the workspace and a junction that stays inside
$onizWt = Join-Path $kum 'calisma\0001-onizleme'
New-Item -ItemType Directory -Force (Join-Path $onizWt 'alt') | Out-Null
New-Item -ItemType Directory -Force (Join-Path $kum 'disari') | Out-Null
[IO.File]::WriteAllText((Join-Path $onizWt 'icerde.txt'), 'ICERDE-ISARET', $utf8)
[IO.File]::WriteAllText((Join-Path $onizWt 'alt\x.txt'), 'ALT-ISARET', $utf8)
[IO.File]::WriteAllText((Join-Path $kum 'disari\gizli.txt'), 'DISARIDAKI-ISARET', $utf8)
$bagKod = @()
foreach ($b in @(@('bag', (Join-Path $kum 'disari')), @('ic-bag', (Join-Path $onizWt 'alt')))) {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { & cmd.exe /c ('mklink /J "{0}" "{1}"' -f (Join-Path $onizWt $b[0]), $b[1]) 2>&1 | Out-Null; $bagKod += $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
}

# --- sunucu
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$surec = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $kum 'ofis\ofis.ps1'), '-Port', $Port, '-BosKapanDk', '0') -WindowStyle Hidden -PassThru
$sunucu = Join-Path $kum 'ofis\sunucu.json'
$son = (Get-Date).AddSeconds(40)
while (-not (Test-Path -LiteralPath $sunucu) -and (Get-Date) -lt $son) { Start-Sleep -Milliseconds 300 }
$gecen = 0; $kalan = 0
function Denetim([string]$Ad, [bool]$Sonuc) {
    if ($Sonuc) { $script:gecen++; Write-Host "  [GEÇTİ] $Ad" -ForegroundColor Green } else { $script:kalan++; Write-Host "  [KALDI] $Ad" -ForegroundColor Red }
}
try {
    if (-not (Test-Path -LiteralPath $sunucu)) { throw 'test sunucusu başlamadı (ofis\ofis.log)' }
    $p = [int](Get-Content -LiteralPath $sunucu -Raw | ConvertFrom-Json).port
    $taban = "http://127.0.0.1:$p"
    function Istek([string]$Yol, [string]$Hesap = '', [string]$Kat = '', [string]$Yontem = 'GET', $Govde = $null, [switch]$Yerel) {
        # PS 5.1'de Invoke-WebRequest Host başlığını değiştiremez: HttpWebRequest.Host kullanılır (Tailscale serve'ün ilettiği Host)
        $rq = [Net.HttpWebRequest]::Create("$taban$Yol")
        $rq.Method = $Yontem; $rq.Timeout = 30000; $rq.KeepAlive = $false
        if (-not $Yerel) { $rq.Host = $uzakHost }
        if ($Hesap) { $rq.Headers.Add('Tailscale-User-Login', $Hesap) }
        if ($script:Anahtar) { $rq.Headers.Add('X-Ofis-Anahtar', $script:Anahtar) }
        if ($Kat) { $rq.Headers.Add('X-Ofis-Kat', $Kat) }
        if ($null -ne $Govde) {
            $bayt = [Text.Encoding]::UTF8.GetBytes(($Govde | ConvertTo-Json -Compress))
            $rq.ContentType = 'application/json; charset=utf-8'; $rq.ContentLength = $bayt.Length
            $ak = $rq.GetRequestStream(); $ak.Write($bayt, 0, $bayt.Length); $ak.Close()
        }
        try { $yan = $rq.GetResponse() } catch [Net.WebException] { $yan = $_.Exception.Response; if (-not $yan) { throw } }
        try {
            $okuyucu = New-Object IO.StreamReader($yan.GetResponseStream(), [Text.Encoding]::UTF8)
            return [pscustomobject]@{ kod = [int]$yan.StatusCode; metin = $okuyucu.ReadToEnd() }
        } finally { $yan.Close() }
    }
    $sayfa = Istek '/' -Yerel
    $script:Anahtar = [regex]::Match($sayfa.metin, "ANAHTAR\s*=\s*'([^']+)'").Groups[1].Value
    Denetim 'yerel bina sayfası ve oturum anahtarı' ($sayfa.kod -eq 200 -and $script:Anahtar.Length -ge 32)
    $yerel = (Istek '/api/katlar' -Yerel).metin | ConvertFrom-Json
    Denetim 'yerel istek bütün katları görür' ((@($yerel.katlar).id -join ',') -match 'ana' -and (@($yerel.katlar).id -join ',') -match 'diger')

    # #0297 G03: preview through junctions (local request, main floor)
    Denetim 'G03 hazırlık: iki junction (mklink /J) oluşturuldu' (@($bagKod | Where-Object { $_ -ne 0 }).Count -eq 0 -and (Test-Path -LiteralPath (Join-Path $onizWt 'bag\gizli.txt')))
    $panelSayfasi = Istek '/kat/ana/' -Yerel
    $onizAnahtar = [regex]::Match($panelSayfasi.metin, "ONIZLEME\s*=\s*'([0-9a-f]{32,64})'").Groups[1].Value
    Denetim 'G03: önizleme anahtarı panel sayfasında' ($onizAnahtar.Length -ge 32)
    $o1 = Istek "/onizle/$onizAnahtar/0001-onizleme/icerde.txt" -Yerel
    Denetim 'G03: çalışma klasörü içindeki dosyanın önizlemesi 200' ($o1.kod -eq 200 -and $o1.metin -match 'ICERDE-ISARET')
    $o2 = Istek "/onizle/$onizAnahtar/0001-onizleme/bag/gizli.txt" -Yerel
    Denetim 'G03: dışarı çıkan junction üzerinden önizleme reddedilir (403, içerik yok)' ($o2.kod -eq 403 -and $o2.metin -notmatch 'DISARIDAKI-ISARET')
    $o3 = Istek "/onizle/$onizAnahtar/0001-onizleme/ic-bag/x.txt" -Yerel
    Denetim 'G03: içeride kalan junction üzerinden önizleme çalışır (200)' ($o3.kod -eq 200 -and $o3.metin -match 'ALT-ISARET')

    $uzakDeneme = Istek '/api/katlar' 'sahip@test.example'
    if ($uzakDeneme.kod -eq 403 -and $uzakDeneme.metin -match 'yerel') { Write-Host '  (Host başlığı iletilemedi; uzak senaryolar atlanıyor)' -ForegroundColor Yellow; $kalan++ }
    else {
        $s = $uzakDeneme.metin | ConvertFrom-Json
        Denetim 'kısıtsız uzak hesap bütün katları görür' ($uzakDeneme.kod -eq 200 -and @($s.katlar).Count -eq 3)
        $e = Istek '/api/katlar' 'kisitli@test.example'
        $ej = $e.metin | ConvertFrom-Json
        Denetim 'kısıtlı hesap: bina listesinde yalnız izinli kat' ($e.kod -eq 200 -and (@($ej.katlar).id -join ',') -eq 'ozel')
        Denetim 'kısıtlı hesap: bina geneli yazışmalar boş' (@($ej.yazismalar).Count -eq 0)
        Denetim 'kısıtlı hesap: yazışma listesi boş' (((Istek '/api/yazismalar' 'kisitli@test.example').metin | ConvertFrom-Json).yazismalar.Count -eq 0)
        Denetim 'kısıtlı hesap: izinli katın sayfası 200' ((Istek '/kat/ozel/' 'kisitli@test.example').kod -eq 200)
        Denetim 'kısıtlı hesap: ana katın sayfası 403' ((Istek '/kat/ana/' 'kisitli@test.example').kod -eq 403)
        Denetim 'kısıtlı hesap: başka katın sayfası 403' ((Istek '/kat/diger/' 'kisitli@test.example').kod -eq 403)
        Denetim 'kısıtlı hesap: izinli katın durumu 200' ((Istek '/api/durum' 'kisitli@test.example' 'ozel').kod -eq 200)
        Denetim 'kısıtlı hesap: kat başlığı yoksa (ana) 403' ((Istek '/api/durum' 'kisitli@test.example').kod -eq 403)
        Denetim 'kısıtlı hesap: başka katın durumu 403' ((Istek '/api/durum' 'kisitli@test.example' 'diger').kod -eq 403)
        Denetim 'kısıtlı hesap: başka katı kapatamaz' ((Istek '/api/kat-kapat' 'kisitli@test.example' 'ozel' 'POST' @{ kat = 'diger' }).kod -eq 403)
        Denetim 'kısıtlı hesap: ana katı kapatamaz' ((Istek '/api/ofis-kapat' 'kisitli@test.example' '' 'POST' @{}).kod -eq 403)
        Denetim 'kısıtlı hesap: kod çekmecesi 403' ((Istek '/api/kaynak' 'kisitli@test.example' 'ozel').kod -eq 403)
        Denetim 'kısıtlı hesap: model zinciri değiştiremez' ((Istek '/api/model-zinciri' 'kisitli@test.example' 'ozel' 'POST' @{ rol = 'lider'; zincir = @() }).kod -eq 403)
        Denetim 'kısıtlı hesap: başka katın önizlemesi 403' ((Istek ('/onizle/' + ('a' * 40) + '/@diger/0001-x/a.txt') 'kisitli@test.example').kod -eq 403)
        Denetim 'kısıtlı hesap: başka katı açamaz (DURDUR yerinde)' ((Istek '/api/kat-ac' 'kisitli@test.example' 'ozel' 'POST' @{ kat = 'diger' }).kod -eq 403 -and (Test-Path -LiteralPath (Join-Path $kum 'katlar\diger\DURDUR')))
        Denetim 'kısıtlı hesap: izinli katın panosu (görev listesi) 200' ((Istek '/api/kullanim?gun=1' 'kisitli@test.example' 'ozel').kod -eq 200)
        Denetim 'listede olmayan hesap 403' ((Istek '/api/katlar' 'yabanci@test.example').kod -eq 403)
        Denetim 'kimliksiz uzak istek 403' ((Istek '/api/katlar').kod -eq 403)
        Denetim 'kısıtsız hesap ana katın durumunu görür' ((Istek '/api/durum' 'sahip@test.example').kod -eq 200)
        # #0297 G02: empty / null / invalid / non-list restriction -> denied everywhere (fail closed), also for an allowed account
        foreach ($h in @('bos@test.example', 'yok@test.example', 'bozuk@test.example', 'nesne@test.example')) {
            $r1 = Istek '/api/katlar' $h
            $r2 = Istek '/kat/ozel/' $h
            $r3 = Istek '/api/durum' $h 'ozel'
            $r4 = Istek ('/onizle/' + ('a' * 40) + '/@ozel/0001-x/a.txt') $h
            $r5 = Istek '/' $h
            Denetim "G02: $h -> bina listesi, kat sayfası, kat API'si, önizleme ve bina sayfası 403" ($r1.kod -eq 403 -and $r2.kod -eq 403 -and $r3.kod -eq 403 -and $r4.kod -eq 403 -and $r5.kod -eq 403)
        }
        Denetim 'G02: geçerli kısıt eskisi gibi (kisitli@ izinli kat 200, başka kat 403)' ((Istek '/api/durum' 'kisitli@test.example' 'ozel').kod -eq 200 -and (Istek '/api/durum' 'kisitli@test.example' 'diger').kod -eq 403)
    }
    # #0297 G02: a kat_kisitlari block that is not an object denies every remote request (static: needs another server instance)
    $ofisMetni = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\ofis.ps1'), $utf8)
    Denetim 'G02: bozuk kat_kisitlari bloğu bütün uzak istekleri reddeder (RemoteRestrictionInvalid)' ($ofisMetni.Contains('if ($script:RemoteRestrictionInvalid) { Yanit-Metin $Akis 403') -and $ofisMetni.Contains('$script:RemoteRestrictionInvalid = $true'))
} finally {
    try { Stop-Process -Id $surec.Id -Force -ErrorAction SilentlyContinue } catch {}
    # Test sunucusunun açtığı kat döngüsünü durdur (kat-ac denetimi)
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($kum) } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch {} }
    Start-Sleep -Milliseconds 500
    # Junctions first (rmdir removes the link only, never the target's content)
    foreach ($b in @('bag', 'ic-bag')) { $bj = Join-Path $onizWt $b; if (Test-Path -LiteralPath $bj) { try { & cmd.exe /c ('rmdir "{0}"' -f $bj) 2>&1 | Out-Null } catch {} } }
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "Sonuç: $gecen/$($gecen + $kalan) denetim geçti"
if ($kalan) { exit 1 }
