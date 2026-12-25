<#
gorunen-ad.test.ps1 - #0264: kat ve bina görünen adları (İngilizce) ve yerel görünen ad geçersiz kılması (gorunen-ad.json).
Sınar: ortak.ps1 > Katlar-Oku / Kat-Gorunen-Ad (geçerli / eksik / bozuk / uzun / denetim karakterli dosya; ana kat geçersiz
kılınmaz; gizli bayrağı, kimlik, kok ve kat_no değişmez; asla kimliğe düşülmez), kendini.ps1 > Gizli-Maskele (eski ve yeni ad
maskelenir), İngilizce geri düşmeler (katlar.json yokken), Ofis-Adi ve Comms (iletisim.ps1 > Kat-Adi), yeni süreçte yükleme
(yeniden başlatma), ofis.ps1 kat listesi (aynı kural, önbellek gorunen-ad.json değişince tazelenir) ve görünen ad kaynak denetimleri
(katlar.json ana kat ve bina adı, lang\tr.json = lang\en.json ad anahtarları, telefon manifesti, panel başlığı, host geri düşmesi).
Çevrimdışıdır; yalnız %TEMP% altında uydurma kat kimlikleriyle çalışır, canlıya ve görev klasörlerine dokunmaz.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\gorunen-ad.test.ps1 [-Kaynak <betik klasörü>] [-Koru]
#>
param([string]$Kaynak = '', [switch]$Koru)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$kum = Join-Path $env:TEMP ('ai-ekip-gorunen-ad-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $kum | Out-Null
Write-Host "Kaynak     : $Kaynak"
Write-Host "Kum havuzu : $kum"
$eskiKat = $env:AIEKIP_KAT
$env:AIEKIP_KAT = ''
$bom = New-Object Text.UTF8Encoding $true
$utf8 = New-Object Text.UTF8Encoding $false

$script:Kalan = 0; $script:Toplam = 0
function Dogrula([string]$Ad, [bool]$Kosul, [string]$Ayrinti = '') {
    $script:Toplam++
    $et = 'GEÇTİ'; if (-not $Kosul) { $et = 'KALDI'; $script:Kalan++ }
    $ek = ''; if ($Ayrinti) { $ek = " ($Ayrinti)" }
    Write-Host ("  [{0}] {1}{2}" -f $et, $Ad, $ek)
}

try {
    Copy-Item -Path (Join-Path $Kaynak '*.ps1') -Destination $kum
    New-Item -ItemType Directory -Force (Join-Path $kum 'ofis') | Out-Null
    Copy-Item -LiteralPath (Join-Path $Kaynak 'ofis\ofis.ps1') -Destination (Join-Path $kum 'ofis\ofis.ps1')
    if (Test-Path -LiteralPath (Join-Path $Kaynak 'lang')) { Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'lang') -Destination $kum }
    if (Test-Path -LiteralPath (Join-Path $Kaynak 'istemler')) { Copy-Item -Recurse -LiteralPath (Join-Path $Kaynak 'istemler') -Destination $kum }
    # Canlı döngü kilitleriyle karışmasın
    foreach ($f in @(Get-ChildItem -LiteralPath $kum -Filter '*.ps1' -File)) {
        $t = [IO.File]::ReadAllText($f.FullName, $bom)
        $y = $t.Replace('Local\AIEkipDongusu', 'Local\AIEkipAdTestDongusu').Replace("'Local\AIEkipGorev'", "'Local\AIEkipAdTestGorev'").Replace('Local\AIEkipGorevNo_', 'Local\AIEkipAdTestGorevNo_')
        if ($y -cne $t) { [IO.File]::WriteAllText($f.FullName, $y, $bom) }
    }
    # Uydurma bina: ana kat, bir açık kat ve bir gizli kat (kimlikler gerçek katlarla ilgisiz)
    $katlarYol = Join-Path $kum 'katlar.json'
    $katlarJ = [ordered]@{ surum = 1; sirket = 'Sandbox Company'; katlar = @(
        [ordered]@{ id = 'ana'; ad = 'AI Team Office'; kisa_ad = 'AI Team'; kat_no = 3; tur = 'ekip'; kok = '' }
        [ordered]@{ id = 'acik-qx'; ad = 'Acik QX Eski'; kisa_ad = 'QX Eski'; kat_no = 2; tur = 'ekip'; kok = 'katlar\acik-qx' }
        [ordered]@{ id = 'zqx-kat-9'; ad = 'ZQX Eski Kat'; kisa_ad = 'ZQX Eski'; kat_no = 1; tur = 'ekip'; kok = 'katlar\zqx-kat-9'; gizli = $true }
    ) }
    [IO.File]::WriteAllText($katlarYol, ($katlarJ | ConvertTo-Json -Depth 6), $bom)
    $acikK = Join-Path $kum 'katlar\acik-qx'; $gizliK = Join-Path $kum 'katlar\zqx-kat-9'
    New-Item -ItemType Directory -Force $acikK, $gizliK | Out-Null
    $acikDosya = Join-Path $acikK 'gorunen-ad.json'; $gizliDosya = Join-Path $gizliK 'gorunen-ad.json'
    $yaz = { param($Yol, $Metin, $Kodlama) if ($null -eq $Kodlama) { $Kodlama = $utf8 }; [IO.File]::WriteAllText($Yol, $Metin, $Kodlama) }
    $sil = { param($Yol) if (Test-Path -LiteralPath $Yol) { Remove-Item -LiteralPath $Yol -Force } }

    . (Join-Path $kum 'ortak.ps1')
    if ($KodKok -ne $kum) { throw "ortak.ps1 kum havuzunu değil $KodKok klasörünü kullanıyor; test durduruldu" }
    . (Join-Path $kum 'iletisim.ps1')
    . (Join-Path $kum 'kendini.ps1')

    Write-Host 'GA-1 geçersiz kılma yokken katlar.json adları'
    $g = Kat-Bul 'zqx-kat-9'
    Dogrula 'dosya yokken gizli katın adı katlar.json adı, kaynak alanı yok' ([string]$g.ad -ceq 'ZQX Eski Kat' -and -not $g.PSObject.Properties['ad_kaynak'] -and -not $g.PSObject.Properties['kisa_ad_kaynak'])
    Dogrula 'ana kat ve Ofis-Adi İngilizce (AI Team Office)' ([string](Kat-Bul 'ana').ad -ceq 'AI Team Office' -and (Ofis-Adi) -ceq 'AI Team Office')

    Write-Host 'GA-2 geçerli geçersiz kılma (gizli kat)'
    & $yaz $gizliDosya '{ "ad": "  ZQX New Floor  ", "kisa_ad": "ZQX New" }' $bom
    $g = Kat-Bul 'zqx-kat-9'
    Dogrula 'ad ve kısa ad geçersiz kılındı (kırpılmış, BOM lu dosya okunur)' ([string]$g.ad -ceq 'ZQX New Floor' -and [string]$g.kisa_ad -ceq 'ZQX New') "$($g.ad) / $($g.kisa_ad)"
    Dogrula 'eski adlar ad_kaynak / kisa_ad_kaynak alanında' ([string]$g.ad_kaynak -ceq 'ZQX Eski Kat' -and [string]$g.kisa_ad_kaynak -ceq 'ZQX Eski')
    Dogrula 'kimlik, kok, kat_no ve gizli bayrağı değişmedi' ([string]$g.id -ceq 'zqx-kat-9' -and [string]$g.kok -ceq 'katlar\zqx-kat-9' -and [int]$g.kat_no -eq 1 -and $g.gizli -eq $true)
    $gorunur = @(Katlar-Oku | Where-Object { -not $_.gizli } | ForEach-Object { [string]$_.id })
    Dogrula 'görünürlük aynı: gizli kat gizli listede, açık katlar açık' (($gorunur -join ',') -ceq 'ana,acik-qx') ($gorunur -join ',')
    Dogrula 'Katlar-Oku kat sayısı aynı (3)' (@(Katlar-Oku).Count -eq 3)

    Write-Host 'GA-3 maskeleme eski ve yeni adı kapsar'
    $b = @(Gizli-Kat-Belirtecleri)
    Dogrula 'belirteçlerde eski ve yeni ad, eski ve yeni kısa ad ve kimlik var' ($b -ccontains 'ZQX New Floor' -and $b -ccontains 'ZQX New' -and $b -ccontains 'ZQX Eski Kat' -and $b -ccontains 'ZQX Eski' -and $b -ccontains 'zqx-kat-9')
    $m = Gizli-Maskele 'rapor: ZQX New Floor / ZQX Eski Kat / zqx-new / ZQX ESKI / katlar\zqx-kat-9 / AI Team Office'
    $iz = @('ZQX New', 'ZQX Eski', 'zqx-kat-9') | Where-Object { $m.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
    Dogrula 'Gizli-Maskele sonrası gizli katın eski / yeni adı ve kimliği metinde yok; açık ad korunur' (@($iz).Count -eq 0 -and $m.Contains('AI Team Office') -and $m.Contains('[korunan kat]')) "$(@($iz).Count) iz"

    Write-Host 'GA-4 geçersiz dosyalar: katlar.json adı kalır, asla kimliğe düşülmez'
    $durumlar = [ordered]@{
        'bozuk JSON'               = '{ "ad": "ZQX Broken"'
        'boş dosya'                = '   '
        'boş ad'                   = '{ "ad": "   ", "kisa_ad": "" }'
        '61 karakter'              = '{ "ad": "' + ('A' * 61) + '" }'
        'denetim karakteri'        = '{ "ad": "ZQX\u0007Bell", "kisa_ad": "ZQX\nNL" }'
        'sayı değer'               = '{ "ad": 42, "kisa_ad": true }'
        'dizi kök'                 = '[ { "ad": "ZQX Array" } ]'
        'metin kök'                = '"ZQX Text"'
        'nesne değer'              = '{ "ad": { "x": "ZQX Obj" } }'
    }
    foreach ($ad in $durumlar.Keys) {
        & $yaz $gizliDosya $durumlar[$ad] $null
        $hata = ''
        try { $g = Kat-Bul 'zqx-kat-9' } catch { $hata = $_.Exception.Message; $g = $null }
        Dogrula "$ad -> katlar.json adı, çökme yok" ($hata -eq '' -and $g -and [string]$g.ad -ceq 'ZQX Eski Kat' -and [string]$g.kisa_ad -ceq 'ZQX Eski' -and -not $g.PSObject.Properties['ad_kaynak']) $hata
    }
    & $yaz $gizliDosya ('{ "ad": "' + ('B' * 60) + '", "kisa_ad": "ZQX\tTab" }') $null
    $g = Kat-Bul 'zqx-kat-9'
    Dogrula '60 karakter sınırda kabul; geçersiz kısa ad katlar.json değerinde kalır' ([string]$g.ad -ceq ('B' * 60) -and [string]$g.kisa_ad -ceq 'ZQX Eski' -and -not $g.PSObject.Properties['kisa_ad_kaynak'])
    & $sil $gizliDosya

    Write-Host 'GA-5 ana kat geçersiz kılınmaz; açık kat ve Comms (Kat-Adi)'
    & $yaz (Join-Path $kum 'gorunen-ad.json') '{ "ad": "Should Not Apply", "kisa_ad": "No" }' $null
    Dogrula 'ana kat kökündeki gorunen-ad.json yok sayılır' ([string](Kat-Bul 'ana').ad -ceq 'AI Team Office')
    & $sil (Join-Path $kum 'gorunen-ad.json')
    & $yaz $acikDosya '{ "ad": "Open QX Floor" }' $null
    Dogrula 'Comms kat adı (iletisim.ps1 > Kat-Adi) geçersiz kılınan adı ve ana katın İngilizce adını kullanır' ((Kat-Adi 'acik-qx') -ceq 'Open QX Floor' -and (Kat-Adi 'ana') -ceq 'AI Team Office' -and [string](Kat-Bul 'acik-qx').kisa_ad -ceq 'QX Eski')
    $b = @(Gizli-Kat-Belirtecleri)
    Dogrula 'açık katın adları maske belirteci olmaz (yalnız gizli katlar)' (-not ($b -ccontains 'Open QX Floor') -and -not ($b -ccontains 'Acik QX Eski'))

    Write-Host 'GA-6 yeni süreçte yükleme (yeniden başlatma sonrası)'
    & $yaz $gizliDosya '{ "ad": "ZQX New Floor", "kisa_ad": "ZQX New" }' $null
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $komut = "`$env:AIEKIP_KAT = 'zqx-kat-9'; . '$((Join-Path $kum 'ortak.ps1').Replace("'", "''"))'; Write-Output ('AD=' + (Ofis-Adi)); Write-Output ('ANA=' + [string](Kat-Bul 'ana').ad)"
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $cikti = @(& $ps -NoProfile -ExecutionPolicy Bypass -Command $komut 2>&1 | ForEach-Object { [string]$_ }); $kod = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    Dogrula 'yeni süreç: gizli kat Ofis-Adi geçersiz kılınan ad, ana kat İngilizce' (($cikti -ccontains 'AD=ZQX New Floor') -and ($cikti -ccontains 'ANA=AI Team Office') -and $kod -eq 0) "çıkış $kod"

    Write-Host 'GA-7 ofis.ps1 kat listesi ve bina adı (aynı kural, önbellek tazelenir)'
    $tok = $null; $phata = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $kum 'ofis\ofis.ps1'), [ref]$tok, [ref]$phata)
    $istenen = @('Gorunen-Ad-Gecerli-P', 'Gorunen-Ad-Yolu-P', 'Kat-Gorunen-Ad-P', 'Gorunen-Ad-Damgasi-P', 'Katlar-Listesi', 'Bina-Bilgisi', 'Kat-Koku-P', 'Kat-Bul-P')
    $tanimlar = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $istenen -contains $n.Name }, $true))
    Dogrula 'ofis.ps1 ayrışıyor ve 8 işlev bulundu' (@($phata).Count -eq 0 -and $tanimlar.Count -eq 8) "$($tanimlar.Count) işlev"
    foreach ($t in $tanimlar) { . ([scriptblock]::Create($t.Extent.Text)) }
    $script:KatlarOnbellek = $null; $script:KatlarDamga = -1
    $pg = Kat-Bul-P 'zqx-kat-9'
    Dogrula 'panel: gizli kat geçersiz kılınan adla, gizli bayrağı ve kimlik aynı' ([string]$pg.ad -ceq 'ZQX New Floor' -and $pg.gizli -eq $true -and [string]$pg.id -ceq 'zqx-kat-9' -and [string]$pg.ad_kaynak -ceq 'ZQX Eski Kat')
    Dogrula 'panel: bina adı katlar.json sirket değeri' ((Bina-Bilgisi) -ceq 'Sandbox Company')
    & $yaz $gizliDosya '{ "ad": "ZQX Newer Floor" }' $null
    (New-Object IO.FileInfo $gizliDosya).LastWriteTimeUtc = [DateTime]::UtcNow.AddMinutes(5)
    Dogrula 'panel: gorunen-ad.json değişince önbellek tazelenir' ([string](Kat-Bul-P 'zqx-kat-9').ad -ceq 'ZQX Newer Floor')
    & $sil $gizliDosya
    Dogrula 'panel: dosya silinince katlar.json adına döner' ([string](Kat-Bul-P 'zqx-kat-9').ad -ceq 'ZQX Eski Kat')

    Write-Host 'GA-8 katlar.json yokken İngilizce geri düşmeler'
    Move-Item -LiteralPath $katlarYol -Destination ($katlarYol + '.gizlendi')
    $ana = Kat-Bul 'ana'
    Dogrula 'ortak.ps1: ana kat geri düşmesi AI Team Office / AI Team' ([string]$ana.ad -ceq 'AI Team Office' -and [string]$ana.kisa_ad -ceq 'AI Team')
    $kat0 = $script:Kat; $script:Kat = $null
    Dogrula 'ortak.ps1: Ofis-Adi geri düşmesi AI Team' ((Ofis-Adi) -ceq 'AI Team')
    $script:Kat = $kat0
    $script:KatlarOnbellek = $null; $script:KatlarDamga = -1
    Dogrula 'ofis.ps1: ana kat geri düşmesi AI Team Office ve bina AI Team Company' ([string](Kat-Bul-P 'ana').ad -ceq 'AI Team Office' -and [string](Kat-Bul-P 'ana').kisa_ad -ceq 'AI Team' -and (Bina-Bilgisi) -ceq 'AI Team Company')
    Move-Item -LiteralPath ($katlarYol + '.gizlendi') -Destination $katlarYol

    Write-Host 'GA-9 kaynak denetimleri (görünen adlar)'
    $kj = [IO.File]::ReadAllText((Join-Path $Kaynak 'katlar.json'), $utf8).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $kAna = @($kj.katlar | Where-Object { [string]$_.id -eq 'ana' })[0]
    Dogrula 'katlar.json: bina AI Team Company, ana kat AI Team Office / AI Team, kimlik ve kok aynı' ([string]$kj.sirket -ceq 'AI Team Company' -and [string]$kAna.ad -ceq 'AI Team Office' -and [string]$kAna.kisa_ad -ceq 'AI Team' -and [string]$kAna.kok -ceq '')
    $acikAdlar = @($kj.katlar | Where-Object { -not $_.gizli } | ForEach-Object { [string]$_.ad })
    Dogrula 'katlar.json: Data and Analytics Office ve Innovation Lab adları aynı' (($acikAdlar -ccontains 'Data and Analytics Office') -and ($acikAdlar -ccontains 'Innovation Lab'))
    $en = [IO.File]::ReadAllText((Join-Path $Kaynak 'lang\en.json'), $utf8).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $tr = [IO.File]::ReadAllText((Join-Path $Kaynak 'lang\tr.json'), $utf8).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $adAnahtarlari = @('building.companyName', 'client.app.name', 'panel.defaultOfficeName')
    $farkli = @($adAnahtarlari | Where-Object { [string]$tr.$_ -cne [string]$en.$_ })
    Dogrula 'lang: TR ad anahtarları EN ile aynı (AI Team Company / AI Team Office)' ($farkli.Count -eq 0 -and [string]$en.'building.companyName' -ceq 'AI Team Company' -and [string]$en.'panel.defaultOfficeName' -ceq 'AI Team Office') ($farkli -join ', ')
    Dogrula 'lang: TR başlık İngilizce ürün adıyla başlar, Türkçe kalan kısmı korunur' ([string]$tr.'client.app.title' -ceq 'AI Team Company · Salt izleme' -and [string]$tr.'client.app.mode' -ceq 'Salt izleme')
    $eskiAdlar = @('AI Ekip Ofisi', 'AI Ekip Şirketi')
    $trHit = @($tr.PSObject.Properties | Where-Object { $v = [string]$_.Value; @($eskiAdlar | Where-Object { $v.Contains($_) }).Count -gt 0 } | ForEach-Object { $_.Name })
    Dogrula 'lang\tr.json: eski adlar yalnız masaüstü kısayol metninde (panel.alert.noServerText)' (($trHit -join ',') -ceq 'panel.alert.noServerText') ($trHit -join ',')
    $ofisK = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\ofis.ps1'), $utf8)
    Dogrula 'ofis.ps1: telefon manifesti AI Team Office / AI Team, lang en' ($ofisK.Contains("name = 'AI Team Office'; short_name = 'AI Team'; lang = 'en'"))
    Dogrula 'ofis.ps1: eski görünen adlar kodda yok' (-not $ofisK.Contains("'AI Ekip Ofisi'") -and -not $ofisK.Contains("'AI Ekip Şirketi'") -and -not $ofisK.Contains("'AI Ofis'"))
    $panelK = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\panel.html'), $utf8)
    Dogrula 'panel.html: telefon başlığı AI Team' ($panelK.Contains('<meta name="apple-mobile-web-app-title" content="AI Team">'))
    $ortakK = [IO.File]::ReadAllText((Join-Path $Kaynak 'ortak.ps1'), $utf8)
    Dogrula 'ortak.ps1: eski görünen ad geri düşmeleri yok' (-not $ortakK.Contains("ad = 'AI Ekip Ofisi'") -and -not $ortakK.Contains("return 'AI Ekip' }"))
    $sohbetK = [IO.File]::ReadAllText((Join-Path $Kaynak 'ofis\sohbet.ps1'), $utf8)
    Dogrula 'sohbet.ps1: ana kat AI Team Office diye anılır' ($sohbetK.Contains('(AI Team Office)') -and -not $sohbetK.Contains('(AI Ekip Ofisi)'))
    $pyYol = Join-Path $Kaynak 'host\ps_adaptor.py'
    if (Test-Path -LiteralPath $pyYol) {
        $py = [IO.File]::ReadAllText($pyYol, $utf8)
        Dogrula 'host\ps_adaptor.py: ana kat geri düşmesi İngilizce' ($py.Contains('"ad": "AI Team Office", "kisa_ad": "AI Team"') -and -not $py.Contains('AI Ekip Ofisi'))
    }
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0} @ {1}" -f $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '))
} finally {
    $env:AIEKIP_KAT = $eskiKat
    Write-Host ''
    Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
    if (-not $Koru) { Remove-Item -LiteralPath $kum -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "Kum havuzu korundu: $kum" }
}
if ($script:Kalan -gt 0 -or $script:Toplam -eq 0) { exit 1 }
exit 0
