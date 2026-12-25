<#
teslim.ps1 - Teslim kartı ve teslimler dizini (#0142, B2).

  Her iş bittiğinde görev klasörüne beş bölümlü bir TESLIM.md yazılır:
    ## Ne üretildi · ## Nerede · ## Nasıl açılır · ## Senden beklenen · ## Kalan / bilinen sorunlar
  (E03: başlıklar ve kart metni katın seçili dilinde yazılır, EN: What was produced · Where · How to open · What you need to do ·
  Remaining / known issues. Ayrıştırma ve TeslimBolumleri makine anahtarları dilden bağımsızdır; eski TR kartlar okunmaya devam eder.
  Yeni kart ilk satırda "<!-- delivery-card:v1" zarfıyla başlar: beş değer sabit TR başlıklarla zarfta, görünür gövde seçili dilde;
  geri alınmış E03 öncesi okuyucu da zarftaki değerleri okur. Ayrıntı: aşağıda $script:TeslimKartZarfi.)
  "Tamam" aşamasına geçiş tek kapıdan yapılır (ekip.ps1 > Asama-Gec -> Teslim-Kapisi): kartı olmayan ya da bölümlerinden biri
  boş olan iş "tamam" olmaz; kapı reddeder, nedenini kayda yazar ve işi takılı yapar. Kapıdan yalnız "Kapat: artık gerekmiyor"
  ile kapatılan işler (durum.json > kapatildi) muaftır.
  Bitiş yolları kartı Is-Teslim-Et ile yazar (kart -> kapı -> teslimler klasörü + dizin). Geriye dönük kart üretilmez: kart yalnız
  bitiş anında yazılır.

  Teslimler klasörü (ayar: ayarlar.json > teslim.klasor; boşsa <ofis kodu>\teslimler):
    teslimler\<YYYY-MM-DD>-<no>-<kısa-ad>\  TESLIM.md, sonuc.md, canliya-alim.md ve ana çıktıların kopyası (cikti\)
    teslimler\TESLIMLER.md                  en yeni iş en üstte; aynı iş ikinci kez teslim edilirse satırı yerinde güncellenir
  Gizli katta (katlar.json > gizli: true) ortak klasöre, dizine ve bildirime hiçbir şey gitmez; kart yalnız görev klasöründe kalır.
  Ayrı katların aynı numaralı işleri karışmasın diye her teslim klasöründe .teslim.json (kat + görev) durur ve dizin satırının
  sonunda <!-- teslim:<kat>:<no> --> anahtarı bulunur.

  Bu dosyayı hem motor (ekip.ps1) hem panel sunucusu (ofis\ofis.ps1) dot-source eder. "Ortak" işlevler yalnız Metin-Oku /
  Json-Oku'ya dayanır; "motor" işlevleri ortak.ps1 / ekip.ps1 işlevlerini kullanır. Üst düzeyde yalnız işlev ve $script: tanımı vardır.
  Ad çakışması uyarısı: fikir hattının "teslim" aşaması (yaratici.ps1) ve uzman.ps1 > Teslim-Listesi ayrı şeylerdir; buradaki
  işlevler Teslim-Kart-* / Teslimler-* / Teslim-* (Listesi dışında) adlarını taşır.
#>

$script:TeslimBolumleri = [ordered]@{ ne = 'Ne üretildi'; nerede = 'Nerede'; nasil = 'Nasıl açılır'; beklenen = 'Senden beklenen'; kalan = 'Kalan / bilinen sorunlar' }
# E03: makine anahtarları (ne, nerede ...) dilden bağımsızdır. Yeni kartın görünür başlığı katalogdan (delivery.section.*, seçili dil);
# ayrıştırıcı başlığı seçili dile bakmadan şu sırayla tanır: yukarıdaki TR sabitleri (eski kartlar), aşağıdaki EN sabitleri
# (lang\en.json ile aynı; katalog bozuk / yokken de EN kart ayrışsın), sonra iki katalogdaki delivery.section.* metinleri.
$script:TeslimBolumleriEn = [ordered]@{ ne = 'What was produced'; nerede = 'Where'; nasil = 'How to open'; beklenen = 'What you need to do'; kalan = 'Remaining / known issues' }
$script:TeslimBolumMetinAnahtari = [ordered]@{ ne = 'delivery.section.produced'; nerede = 'delivery.section.location'; nasil = 'delivery.section.howToOpen'; beklenen = 'delivery.section.expected'; kalan = 'delivery.section.remaining' }
# E03 (mimari karar, sözlük 2.5): yeni kart, ilk satırdan başlayan sürümlü bir HTML yorum zarfı taşır. Zarfın içinde beş bölüm, eski
# (E03 öncesi) okuyucunun tanıdığı sabit TR başlıklarla ve sırayla yazılır; tanınmayan "## delivery-card:end" başlığı kalan bölümünü
# yorum kapanmadan bitirir. Böylece geri alınmış eski okuyucu da yeni EN / TR kartı aynı değerlerle okur. Zarfın ardından seçili dilde
# görünür başlık ve bölümler gelir. Zarf katalog okumadan ayrıştırılır; bozuk ya da desteklenmeyen zarf görünür başlıklardan geçemez.
$script:TeslimKartZarfi = [ordered]@{ ac = '<!-- delivery-card:v1'; onek = '<!-- delivery-card:'; son = '## delivery-card:end'; kapat = '-->' }
# Son ayrıştırmanın zarf hatası (boşsa hata yok); Teslim-Kart-Gecerli-mi ve Teslim-Kapisi nedeni buradan okur
$script:TeslimKartHatasi = ''
# Son kapı denetimi reddettiyse $true (Asama-Gec değer döndürmez; çağıranlar bu bayrağa bakar)
$script:TeslimReddedildi = $false

# ---------------------------------------------------------------- ortak (panel + motor)
function Teslim-Ayari {
    $s = [ordered]@{ klasor = ''; kopya_ust_mb = 500; github_ust_mb = 50 }
    try {
        if ($Ayar -and $Ayar.teslim) { foreach ($p in $Ayar.teslim.PSObject.Properties) { if ($s.Contains($p.Name) -and $null -ne $p.Value) { $s[$p.Name] = $p.Value } } }
    } catch {}
    return [pscustomobject]$s
}
function Teslim-Kok {
    $y = ([string](Teslim-Ayari).klasor).Trim()
    if (-not $y) { return (Join-Path $KodKok 'teslimler') }
    if (-not [IO.Path]::IsPathRooted($y)) { $y = Join-Path $KodKok $y }
    return [IO.Path]::GetFullPath($y)
}
# Görev kimliğinden klasör adı: no'dan sonraki kısım, Türkçe harfler ASCII'ye (İ/I -> i, ı -> i), en fazla 40 karakter
function Teslim-Kisa-Ad([string]$Id) {
    $t = ([string]$Id) -replace '^\d{4}-?', ''
    $t = $t.Replace('İ', 'i').Replace('I', 'i').ToLowerInvariant()
    foreach ($c in @(@('ç', 'c'), @('ğ', 'g'), @('ı', 'i'), @('ö', 'o'), @('ş', 's'), @('ü', 'u'), @('â', 'a'), @('î', 'i'), @('û', 'u'))) { $t = $t.Replace($c[0], $c[1]) }
    $t = ($t -replace '[^a-z0-9-]+', '-') -replace '-{2,}', '-'
    $t = $t.Trim('-')
    if ($t.Length -gt 40) { $t = $t.Substring(0, 40).Trim('-') }
    if (-not $t) { $t = 'is' }
    return $t
}
function Teslim-Bolum-Anahtari([string]$Baslik) {
    $t = (([string]$Baslik) -replace '\s+', ' ').Trim().TrimEnd(':').Trim()
    if (-not $t) { return '' }
    foreach ($tablo in @($TeslimBolumleri, $TeslimBolumleriEn)) {
        foreach ($k in @($tablo.Keys)) {
            if ($t.StartsWith([string]$tablo[$k], [StringComparison]::OrdinalIgnoreCase)) { return [string]$k }
        }
    }
    # Katalog başlıkları (ileride değişen metinler); seçili dilden bağımsız olarak iki dil de denenir. Servis yoksa atlanır.
    if (Get-Command Get-OfficeTextCatalog -CommandType Function -ErrorAction SilentlyContinue) {
        foreach ($dil in @('en', 'tr')) {
            $metinler = $null
            try { $metinler = (Get-OfficeTextCatalog -Language $dil).texts } catch { $metinler = $null }
            if ($null -eq $metinler) { continue }
            foreach ($k in @($TeslimBolumMetinAnahtari.Keys)) {
                $ad = [string]$TeslimBolumMetinAnahtari[$k]
                if (-not $metinler.Contains($ad)) { continue }
                $b = (([string]$metinler[$ad]) -replace '\s+', ' ').Trim()
                if ($b -and $t.StartsWith($b, [StringComparison]::OrdinalIgnoreCase)) { return [string]$k }
            }
        }
    }
    return ''
}
# TESLIM.md'yi beş bölüme ayırır. Döner: [ordered] ne / nerede / nasil / beklenen / kalan (bölüm yoksa $null)
# Zarflı kart (ilk satır "<!-- delivery-card:"): yalnız zarf okunur; dilbilgisine uymazsa bütün bölümler $null olur ve neden
# $script:TeslimKartHatasi'na yazılır. Zarfsız (E03 öncesi) kart: eski başlık okuyucusu; ayrılmış belirteç taşıyorsa geçersizdir.
function Teslim-Kart-Ayristir([string]$Metin) {
    $script:TeslimKartHatasi = ''
    $b = [ordered]@{}
    foreach ($k in @($TeslimBolumleri.Keys)) { $b[[string]$k] = $null }
    $z = $TeslimKartZarfi
    $ham = [string]$Metin
    if ($ham.Length -gt 0 -and $ham[0] -eq [char]0xFEFF) { $ham = $ham.Substring(1) }
    $tum = @($ham.Replace("`r`n", "`n").Split([char]"`n"))
    if ($tum[0].StartsWith([string]$z.onek, [StringComparison]::Ordinal)) {
        $hata = ''
        $deger = [ordered]@{}
        $i = 1
        if ($tum[0] -cne [string]$z.ac) { $hata = 'desteklenmeyen zarf sürümü' }
        if (-not $hata) {
            foreach ($k in @($TeslimBolumleri.Keys)) {
                if ($i -ge $tum.Count -or $tum[$i] -cne ('## ' + [string]$TeslimBolumleri[$k])) { $hata = "bölüm sırası bozuk ($k)"; break }
                $i++
                $parca = New-Object Collections.Generic.List[string]
                while ($i -lt $tum.Count -and $tum[$i] -notmatch '^##\s+(.+?)\s*$') {
                    if ($tum[$i].Contains('-->') -or $tum[$i].Contains('--!>') -or $tum[$i].Contains('<!--')) { $hata = "bölüm içinde yorum sınırı ($k)"; break }
                    $parca.Add($tum[$i]); $i++
                }
                if ($hata) { break }
                $v = ($parca -join "`n").Trim()
                if (-not $v) { $hata = "boş bölüm ($k)"; break }
                $deger[[string]$k] = $v
            }
        }
        if (-not $hata -and ($i -ge $tum.Count -or $tum[$i] -cne [string]$z.son)) { $hata = 'zarfın bitiş başlığı yok ya da zarfta beklenmeyen başlık var' }
        if (-not $hata) { $i++; if ($i -ge $tum.Count -or $tum[$i] -cne [string]$z.kapat) { $hata = 'zarfın kapanışı eksik' } }
        if (-not $hata) {
            for ($i++; $i -lt $tum.Count; $i++) {
                if ($tum[$i].StartsWith([string]$z.onek, [StringComparison]::Ordinal) -or $tum[$i] -ceq [string]$z.son) { $hata = 'ikinci zarf ya da sahipsiz bitiş başlığı'; break }
            }
        }
        if ($hata) { $script:TeslimKartHatasi = $hata; return $b }
        foreach ($k in @($deger.Keys)) { $b[$k] = $deger[$k] }
        return $b
    }
    foreach ($s in $tum) {
        if ($s.StartsWith([string]$z.onek, [StringComparison]::Ordinal) -or $s -ceq [string]$z.son) {
            $script:TeslimKartHatasi = 'zarfsız kartta ayrılmış teslim kartı belirteci'
            return $b
        }
    }
    $anahtar = ''
    $satirlar = New-Object Collections.Generic.List[string]
    foreach ($s in $tum) {
        if ($s -match '^##\s+(.+?)\s*$') {
            if ($anahtar -and $null -eq $b[$anahtar]) { $b[$anahtar] = ($satirlar -join "`n").Trim() }
            $anahtar = Teslim-Bolum-Anahtari $Matches[1]
            $satirlar.Clear()
            continue
        }
        if ($anahtar) { $satirlar.Add($s) }
    }
    if ($anahtar -and $null -eq $b[$anahtar]) { $b[$anahtar] = ($satirlar -join "`n").Trim() }
    return $b
}
# Beş bölümün hepsi var ve boşluk dışında metin içeriyor mu. Döner: @{ gecerli; eksik = @(bölüm adları); bolumler }
# E03: hata, zarf dilbilgisi bozuksa nedeni taşır (o durumda bütün bölümler eksik sayılır); zarfsız ya da geçerli kartta boştur.
function Teslim-Kart-Gecerli-mi([string]$Metin) {
    $b = Teslim-Kart-Ayristir $Metin
    $hata = [string]$script:TeslimKartHatasi
    $eksik = @()
    foreach ($k in @($TeslimBolumleri.Keys)) {
        $v = [string]$b[[string]$k]
        if (-not $v.Trim()) { $eksik += [string]$TeslimBolumleri[$k] }
    }
    return [pscustomobject]@{ gecerli = ($eksik.Count -eq 0 -and -not $hata); eksik = @($eksik); bolumler = $b; hata = $hata }
}
function Teslim-Kart-Oku([string]$Gk) {
    $f = Join-Path $Gk 'TESLIM.md'
    if (-not $Gk -or -not [IO.File]::Exists($f)) { return [pscustomobject]@{ var = $false; yol = $f; metin = ''; bolumler = (Teslim-Kart-Ayristir '') } }
    $m = Metin-Oku $f
    return [pscustomobject]@{ var = $true; yol = $f; metin = $m; bolumler = (Teslim-Kart-Ayristir $m) }
}
# Panelde görünen durum adı: kapatılan iş "Kapatıldı", teslim kartı olan iş "Teslim edildi", yanıtı döngüyü bekleyen iş "İşleniyor"
function Teslim-Durum-Etiketi($G, [string]$Temel = '', [bool]$Isleniyor = $false) {
    if ($Isleniyor) { return 'İşleniyor' }
    if ($G -and [string]$G.asama -eq 'tamam') {
        if ($G.kapatildi) { return 'Kapatıldı' }
        if ($G.teslim -and [string]$G.teslim.yol) { return 'Teslim edildi' }
        if (-not $Temel) { $Temel = 'Tamamlandı' }
    }
    return $Temel
}
# GET /api/gorev > teslim alanı. $Gizli: istek gizli bir katın (teslim klasörü hiç yoktur, gösterilmez)
function Teslim-Panel-Bilgisi($G, [string]$Gk, [bool]$Gizli = $false) {
    $k = Teslim-Kart-Oku $Gk
    $bol = [ordered]@{}
    foreach ($a in @($TeslimBolumleri.Keys)) { $bol[[string]$a] = [string]$k.bolumler[[string]$a] }
    $klasor = ''; $yerel = $false
    $dosyalar = New-Object Collections.Generic.List[object]
    if ($G -and $G.teslim) {
        if (-not $Gizli) { $klasor = [string]$G.teslim.klasor }
        $yerel = [bool]$G.teslim.yalniz_yerel
        foreach ($d in @($G.teslim.dosyalar)) {
            if (-not $d) { continue }
            $dosyalar.Add([ordered]@{ yol = [string]$d.yol; github_disi = [bool]$d.github_disi; neden = [string]$d.neden })
        }
    }
    return [ordered]@{ var = [bool]$k.var; yol = $k.yol; klasor = $klasor; yalniz_yerel = $yerel; bolumler = $bol; dosyalar = $dosyalar }
}

# ---------------------------------------------------------------- motor (ekip.ps1; ortak.ps1 işlevlerini kullanır)
function Teslim-Maskele([string]$Metin) {
    if (Get-Command Gizli-Maskele -ErrorAction SilentlyContinue) { return (Gizli-Maskele $Metin) }
    return $Metin
}
# Metnin ilk en fazla $Adet cümlesi (tek satır)
function Teslim-Cumleler([string]$Metin, [int]$Adet = 3) {
    $m = (([string]$Metin) -replace '\s+', ' ').Trim()
    if (-not $m) { return '' }
    $c = @([regex]::Matches($m, '[^.!?]+[.!?]*') | ForEach-Object { $_.Value.Trim() } | Where-Object { $_ })
    $s = (@($c | Select-Object -First $Adet) -join ' ').Trim()
    if ($s.Length -gt 600) { $s = $s.Substring(0, 600) + '...' }
    return $s
}
function Teslim-Yalniz-Yerel-mi($G) {
    try { if ($script:Kat -and $script:Kat.yalniz_yerel -eq $true) { return $true } } catch {}
    try {
        if ([string]$G.proje) { $p = Proje-Bul ([string]$G.proje); if ($p -and $p.yalniz_yerel -eq $true) { return $true } }
    } catch {}
    return $false
}
# Kabul edilmiş, dalı olan ve henüz birleştirilmemiş iş (ofisin kendi işleri canlıya alınırken zaten birleşir)
function Teslim-Birlestir-Uygun-mi($G) {
    if (-not $G -or -not [string]$G.dal -or -not [string]$G.commit -or $G.kapatildi) { return $false }
    if ($G.birlestirme -and @('birlestirildi', 'zaten_birlesik') -contains [string]$G.birlestirme.durum) { return $false }
    if ((Get-Command Kendi-Projesi-mi -ErrorAction SilentlyContinue) -and (Kendi-Projesi-mi $G)) { return $false }
    return $true
}
# Ana dosyalar: yazılım işinde dalın değiştirdiği dosyalar (git diff, yalnız ad), uzman / danışman işinde çıktı klasörünün dosyaları.
# Her öğe: yol (gösterilen), tam (yerel tam yol; kopyalanabilir dosyalarda), boyut (bayt; bilinmiyorsa -1), goreli
function Teslim-Ana-Dosyalar($G, [int]$EnFazla = 200) {
    $l = New-Object Collections.Generic.List[object]
    $depo = [string]$G.klasor
    if ([string]$G.dal -and $depo -and [string]$G.temel_commit -and [string]$G.commit -and (Test-Path -LiteralPath $depo)) {
        $ad = Git-Calistir $depo @('diff', '--name-only', ([string]$G.temel_commit), ([string]$G.commit)) -Sessiz
        if ($script:GitKod -eq 0) {
            foreach ($s in @(([string]$ad) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First $EnFazla)) {
                $l.Add([pscustomobject]@{ yol = $s.Trim(); tam = ''; boyut = -1; goreli = '' })
            }
        }
        return , $l
    }
    $c = Join-Path (Join-Path $YolCalisma ([string]$G.id)) 'cikti'
    if (@('uzman', 'danisman') -contains [string]$G.tip -and [IO.Directory]::Exists($c)) {
        foreach ($f in @(Get-ChildItem -LiteralPath $c -Recurse -File -ErrorAction SilentlyContinue | Sort-Object FullName | Select-Object -First $EnFazla)) {
            $l.Add([pscustomobject]@{ yol = $f.FullName; tam = $f.FullName; boyut = [long]$f.Length; goreli = $f.FullName.Substring($c.Length + 1) })
        }
    }
    return , $l
}
# Bu katın bu iş için var olan teslim klasörü ($KatId + görev no .teslim.json'da); yoksa ''
function Teslim-Klasor-Bul([string]$No, [string]$KatId = 'ana') {
    $tk = Teslim-Kok
    if ($No -notmatch '^\d{4}$' -or -not [IO.Directory]::Exists($tk)) { return '' }
    foreach ($d in @([IO.Directory]::GetDirectories($tk, "*-$No-*") | Sort-Object)) {
        if ((Split-Path -Leaf $d) -notmatch ('^\d{4}-\d{2}-\d{2}-' + $No + '-')) { continue }
        $m = Json-Oku (Join-Path $d '.teslim.json')
        if ($m -and [string]$m.kat -eq $KatId -and ((([string]$m.gorev) -split '-')[0]) -eq $No) { return $d }
    }
    return ''
}
function Teslim-Hedef-Klasoru($G) {
    $no = (([string]$G.id) -split '-')[0]
    $var = Teslim-Klasor-Bul $no $KatKimligi
    if ($var) { return $var }
    $ad = Teslim-Kisa-Ad ([string]$G.id)
    if ($KatKimligi -ne 'ana') { $ad = Teslim-Kisa-Ad ("$KatKimligi-$ad") }
    return (Join-Path (Teslim-Kok) ('{0}-{1}-{2}' -f (Get-Date).ToString('yyyy-MM-dd'), $no, $ad))
}
# Görev klasörüne TESLIM.md yazar (alanlar kayıttan; bütün metin Gizli-Maskele'den geçer). Döner: dosya yolu
function Teslim-Kart-Yaz($G) {
    $gk = Gorev-Klasoru ([string]$G.id)
    # E03: görünür metinler katalogdan (seçili dil); servis / katalog yoksa eski TR metin. Makine bölüm anahtarları değişmez.
    $mt = $script:OfficeTextOrLegacy
    $ne = Teslim-Cumleler ([string]$G.ozet) 3
    if (-not $ne) { $ne = & $mt 'delivery.card.defaultProduced' '{TITLE}: iş tamamlandı.' @{ TITLE = [string]$G.baslik } }
    $nr = New-Object Collections.Generic.List[string]
    $nr.Add('- ' + (& $mt 'delivery.card.taskRecord' 'Görev kaydı: {PATH}' @{ PATH = "``$gk``" }))
    if ([string]$G.klasor) { $nr.Add('- ' + (& $mt 'delivery.card.projectFolder' 'Proje klasörü: {PATH}' @{ PATH = "``$([string]$G.klasor)``" })) }
    $wt = [string]$G.calisma_klasoru
    if ($wt -and (Test-Path -LiteralPath $wt)) { $nr.Add('- ' + (& $mt 'delivery.card.workFolder' 'Çalışma klasörü: {PATH}' @{ PATH = "``$wt``" })) }
    if ([string]$G.dal) { $nr.Add('- ' + (& $mt 'delivery.card.branch' 'Dal: {BRANCH}' @{ BRANCH = "``$([string]$G.dal)``" })) }
    if ([string]$G.commit) { $nr.Add('- ' + (& $mt 'delivery.card.commit' 'Commit: {COMMIT}' @{ COMMIT = "``$([string]$G.commit)``" })) }
    $cikti = Join-Path (Join-Path $YolCalisma ([string]$G.id)) 'cikti'
    $ciktiVar = [IO.Directory]::Exists($cikti)
    if ($ciktiVar) { $nr.Add('- ' + (& $mt 'delivery.card.outputFolder' 'Çıktı klasörü: {PATH}' @{ PATH = "``$cikti``" })) }
    if (-not (Kat-Gizli-mi)) { $nr.Add('- ' + (& $mt 'delivery.card.deliveryFolder' 'Teslim klasörü: {PATH}' @{ PATH = "``$(Teslim-Hedef-Klasoru $G)``" })) }
    $dosyalar = Teslim-Ana-Dosyalar $G 200
    if ($dosyalar.Count) {
        $nr.Add('- ' + (& $mt 'delivery.card.mainFiles' 'Ana dosyalar:'))
        for ($i = 0; $i -lt [Math]::Min(20, $dosyalar.Count); $i++) { $nr.Add("  - ``$([string]$dosyalar[$i].yol)``") }
        if ($dosyalar.Count -gt 20) { $nr.Add('  - ' + (& $mt 'delivery.card.moreFiles' '... ve {COUNT} dosya daha' @{ COUNT = ($dosyalar.Count - 20) })) }
    }
    $nasil = ([string]$G.nasil_acilir).Trim()
    if (-not $nasil -or $nasil -match '<[^>]*>') {
        if ([string]$G.dal -and [string]$G.klasor) { $nasil = 'git -C "{0}" diff main...{1}' -f [string]$G.klasor, [string]$G.dal }
        elseif ($ciktiVar) { $nasil = 'explorer "{0}"' -f $cikti }
        else { $nasil = 'explorer "{0}"' -f $gk }
        $nasil = '`' + $nasil + '`'
    }
    $bk = @()
    if ($G.kart -and [string]$G.kart.kart_id) {
        # "Bekleyenler kartı <kimlik>:" işareti panelin sözleşmesidir (panel.html bu metinle kart düğmesini gösterir); dil seçimiyle değişmez
        $bk += ('Bekleyenler kartı {0}: {1}' -f [string]$G.kart.kart_id, [string]$G.kart.ne)
        foreach ($ad in @($G.kart.adimlar)) { if ($ad) { $bk += ('  {0}. {1}' -f [int]$ad.no, [string]$ad.metin) } }
    } elseif (Teslim-Birlestir-Uygun-mi $G) { $bk += (& $mt 'delivery.card.mergeHint' "Birleştir düğmesiyle dalı main'e alabilirsin.") }
    $yok = & $mt 'delivery.card.none' 'Yok'
    $beklenen = $yok; if ($bk.Count) { $beklenen = $bk -join "`n" }
    $kalan = ([string]$G.kalan_sorunlar).Trim()
    if (-not $kalan -or $kalan -match '<[^>]*>' -or $kalan -match '^(yok|none|-|hayır|hayir|no)\W*$') { $kalan = $yok }
    # Görünür başlıklar seçili dilde (delivery.section.*); katalog yoksa TR sabiti. Ayrıştırma her iki dili de tanır.
    $bas = [ordered]@{}
    foreach ($k in @($TeslimBolumleri.Keys)) { $bas[[string]$k] = [string](& $mt ([string]$TeslimBolumMetinAnahtari[$k]) ([string]$TeslimBolumleri[$k])) }
    # E03 zarfı (delivery-card:v1): değerler önce maskelenir, sonra bir kez kaçırılır; zarf ve görünür gövde aynı kaçırılmış değeri taşır.
    # Kaçış (özgün karakterlere bakılır, üretilen kaçış yeniden işlenmez): satır başında "##" + boşluk -> "&#35;#", "<!--" -> "&lt;!--",
    # "-->" / "--!>" kapanışındaki ">" -> "&gt;", metindeki hazır "&amp;", "&lt;", "&gt;", "&#35;" başındaki "&" -> "&amp;".
    $kacir = {
        param([string]$M)
        $sb = New-Object Text.StringBuilder
        $n = $M.Length
        for ($j = 0; $j -lt $n; $j++) {
            $c = $M[$j]
            if ($c -eq [char]'&') {
                $hazir = $false
                foreach ($v in @('&amp;', '&lt;', '&gt;', '&#35;')) { if ($j + $v.Length -le $n -and $M.Substring($j, $v.Length) -ceq $v) { $hazir = $true } }
                if ($hazir) { [void]$sb.Append('&amp;') } else { [void]$sb.Append($c) }
                continue
            }
            if ($c -eq [char]'#' -and ($j -eq 0 -or $M[$j - 1] -eq [char]"`n") -and $j + 2 -lt $n -and $M[$j + 1] -eq [char]'#' -and [char]::IsWhiteSpace($M[$j + 2])) { [void]$sb.Append('&#35;'); continue }
            if ($c -eq [char]'<' -and $j + 4 -le $n -and $M.Substring($j, 4) -ceq '<!--') { [void]$sb.Append('&lt;'); continue }
            if ($c -eq [char]'>' -and (($j -ge 2 -and $M.Substring($j - 2, 2) -ceq '--') -or ($j -ge 3 -and $M.Substring($j - 3, 3) -ceq '--!'))) { [void]$sb.Append('&gt;'); continue }
            [void]$sb.Append($c)
        }
        return $sb.ToString()
    }
    $deger = [ordered]@{ ne = $ne; nerede = ($nr -join "`n"); nasil = $nasil; beklenen = $beklenen; kalan = $kalan }
    $ser = [ordered]@{}
    foreach ($k in @($TeslimBolumleri.Keys)) {
        $v = ([string](Teslim-Maskele ([string]$deger[[string]$k]))).Replace("`r`n", "`n").Replace("`r", "`n").Trim()
        if (-not $v) { $v = $yok }
        $e = [string](& $kacir $v)
        # Kopyalanabilir komut ve Bekleyenler kartı eylemi kaçışla anlam değiştirecekse kart yayımlanmaz (yarım geçerli kart yok)
        if (($k -eq 'nasil' -or ($k -eq 'beklenen' -and $G.kart -and [string]$G.kart.kart_id)) -and $e -cne $v) {
            throw "teslim kartı yazılmadı: '$k' bölümündeki komut / eylem güvenli biçimde temsil edilemiyor"
        }
        $ser[[string]$k] = $e
    }
    $baslikMetni = & $mt 'delivery.card.title' 'Teslim: #{NO} {TITLE}' @{ NO = ((([string]$G.id) -split '-')[0]); TITLE = [string]$G.baslik }
    $baslikMetni = [string](& $kacir ((([string](Teslim-Maskele $baslikMetni)) -replace '\s*[\r\n]+\s*', ' ').Trim()))
    $z = $TeslimKartZarfi
    $sat = New-Object Collections.Generic.List[string]
    $sat.Add([string]$z.ac)
    foreach ($k in @($TeslimBolumleri.Keys)) { $sat.Add('## ' + [string]$TeslimBolumleri[$k]); $sat.Add([string]$ser[[string]$k]) }
    $sat.Add([string]$z.son); $sat.Add([string]$z.kapat); $sat.Add('')
    $sat.Add('# ' + $baslikMetni); $sat.Add('')
    foreach ($k in @($TeslimBolumleri.Keys)) { $sat.Add('## ' + [string]$bas[[string]$k]); $sat.Add(''); $sat.Add([string]$ser[[string]$k]); $sat.Add('') }
    $md = $sat -join "`n"
    # Yazmadan önce kendi okuyucumuzla doğrula: zarf geçerli ve beş değer birebir
    $dogrulama = Teslim-Kart-Gecerli-mi $md
    $farkli = @(@($TeslimBolumleri.Keys) | Where-Object { [string]$dogrulama.bolumler[[string]$_] -cne [string]$ser[[string]$_] })
    if (-not $dogrulama.gecerli -or $farkli.Count) { throw ('teslim kartı yazılmadı: zarf doğrulanamadı (' + [string]$dogrulama.hata + ' ' + ($farkli -join ', ') + ')') }
    $f = Join-Path $gk 'TESLIM.md'
    # Tek seferde, geçici dosya + değiştir ile (Metin-Yaz); aynı içerik zaten yazılmışsa dokunulmaz (yeniden deneme)
    if ([IO.File]::Exists($f) -and (Metin-Oku $f) -ceq $md) { return $f }
    Metin-Yaz $f $md
    return $f
}
# "Tamam" kapısı (Asama-Gec çağırır). Döner: @{ gecti; neden }
function Teslim-Kapisi($G) {
    if ($G.kapatildi) { return [pscustomobject]@{ gecti = $true; neden = 'kapatıldı (teslim kartından muaf)' } }
    $f = Join-Path (Gorev-Klasoru ([string]$G.id)) 'TESLIM.md'
    if (-not [IO.File]::Exists($f)) { return [pscustomobject]@{ gecti = $false; neden = 'TESLIM.md yok' } }
    $d = Teslim-Kart-Gecerli-mi (Metin-Oku $f)
    if ($d.gecerli) { return [pscustomobject]@{ gecti = $true; neden = '' } }
    if ([string]$d.hata) { return [pscustomobject]@{ gecti = $false; neden = ('teslim kartı zarfı geçersiz: ' + [string]$d.hata) } }
    return [pscustomobject]@{ gecti = $false; neden = ('boş ya da eksik bölüm: ' + ($d.eksik -join ', ')) }
}
# Biten işi teslim eder: kart -> kapı (Asama-Gec 'tamam') -> teslimler klasörü + dizin. Değer döndürmez; kapı reddettiyse
# $script:TeslimReddedildi $true olur ve iş takılır (tamam olmaz).
function Is-Teslim-Et($G, [string]$Olay, [string]$Ayrinti = '', $Sonuc = $null) {
    $script:TeslimReddedildi = $false
    try { [void](Teslim-Kart-Yaz $G) } catch { Gunluk ("Görev {0}: teslim kartı yazılamadı: {1}" -f $G.id, $_.Exception.Message) 'UYARI' }
    Asama-Gec $G 'tamam' $Olay $Ayrinti $Sonuc
    if ($script:TeslimReddedildi -or [string]$G.asama -ne 'tamam') { return }
    try { Teslimler-Yayinla $G } catch { Gunluk ("Görev {0}: teslim klasörüne kopyalanamadı: {1}" -f $G.id, $_.Exception.Message) 'UYARI' }
}
# Teslim kaydı (durum.json > teslim) + gizli olmayan katta teslimler klasörü ve dizin
function Teslimler-Yayinla($G) {
    $gk = Gorev-Klasoru ([string]$G.id)
    $yerel = Teslim-Yalniz-Yerel-mi $G
    Ayarla $G 'teslim' ([pscustomobject][ordered]@{ yol = (Join-Path $gk 'TESLIM.md'); klasor = ''; zaman = (Simdi); yalniz_yerel = $yerel; dosyalar = @() })
    if (Kat-Gizli-mi) { return }
    $a = Teslim-Ayari
    $hedef = Teslim-Hedef-Klasoru $G
    [void][IO.Directory]::CreateDirectory($hedef)
    Json-Yaz ([pscustomobject][ordered]@{ kat = $KatKimligi; gorev = [string]$G.id; zaman = (Simdi) }) (Join-Path $hedef '.teslim.json')
    foreach ($ad in @('TESLIM.md', 'sonuc.md', 'canliya-alim.md')) {
        $f = Join-Path $gk $ad
        if ([IO.File]::Exists($f)) { Copy-Item -LiteralPath $f -Destination (Join-Path $hedef $ad) -Force }
    }
    $ust = [double]$a.kopya_ust_mb * 1MB
    $gh = [double]$a.github_ust_mb * 1MB
    $liste = New-Object Collections.Generic.List[object]
    foreach ($d in (Teslim-Ana-Dosyalar $G 200)) {
        if (-not $d.tam) { continue }
        $isaret = ''
        if ([string]$d.yol -match '(?i)\.exe$') { $isaret = 'exe' } elseif ([double]$d.boyut -gt $gh) { $isaret = '50MB+' }
        $yol = [string]$d.yol
        if ([double]$d.boyut -le $ust -and [string]$d.goreli) {
            $h = Join-Path (Join-Path $hedef 'cikti') ([string]$d.goreli)
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $h))
            Copy-Item -LiteralPath ([string]$d.tam) -Destination $h -Force
            $yol = $h
        }
        $liste.Add([pscustomobject][ordered]@{ yol = $yol; github_disi = [bool]$isaret; neden = $isaret })
    }
    $kayitli = @(@($liste | Where-Object { $_.github_disi }) + @($liste | Where-Object { -not $_.github_disi }) | Select-Object -First 60)
    Ayarla $G 'teslim' ([pscustomobject][ordered]@{ yol = (Join-Path $gk 'TESLIM.md'); klasor = $hedef; zaman = (Simdi); yalniz_yerel = $yerel; dosyalar = @($kayitli) })
    try { Teslimler-Dizin-Guncelle $G $hedef $liste.ToArray() $yerel }
    catch { Gunluk ("Görev {0}: TESLIMLER.md güncellenemedi: {1} @ {2} | {3}" -f $G.id, $_.Exception.Message, ($_.InvocationInfo.PositionMessage -replace '\s+', ' '), ($_.ScriptStackTrace -replace '\s+', ' ')) 'UYARI' }
    Gunluk "Görev $($G.id): teslim klasörü $hedef"
}
# TESLIMLER.md: en yeni iş en üstte; satır anahtarı <!-- teslim:<kat>:<no> -->; var olan satır yerinde güncellenir.
# Yazım adlandırılmış kilit + geçici dosya / Replace ile yapılır (katlar ve paralel hatlar aynı anda yazmaz).
function Teslimler-Dizin-Guncelle($G, $Hedef, $Dosyalar, $YalnizYerel) {
    # Parametreler bilerek türsüz: PS 5.1'de değer türü kısıtlı parametre ([bool]) + try/finally bir arada
    # işlev derlenirken "Argument types do not match" veriyordu (hata çağrı satırında görünür).
    $hedefYol = [string]$Hedef
    $yalnizYerelMi = $false; if ($YalnizYerel) { $yalnizYerelMi = $true }
    $tk = Teslim-Kok
    [void][IO.Directory]::CreateDirectory($tk)
    $f = Join-Path $tk 'TESLIMLER.md'
    $no = (([string]$G.id) -split '-')[0]
    $anahtar = "teslim:$($KatKimligi):$no"
    $leaf = Split-Path -Leaf $hedefYol
    $parca = @((Get-Date).ToString('yyyy-MM-dd'), "#$no", (Teslim-Kisa-Ad ([string]$G.id)), ('[{0}]({0}/)' -f $leaf))
    if ($KatKimligi -ne 'ana' -and $script:Kat) {
        $ka = [string]$script:Kat.kisa_ad; if (-not $ka) { $ka = [string]$script:Kat.ad }
        if ($ka) { $parca += $ka }
    }
    if ($yalnizYerelMi) { $parca += 'yalnız yerel' }
    $gd = @(@($Dosyalar) | Where-Object { $_ -and $_.github_disi })
    if ($gd.Count) { $parca += ("GitHub'a gitmez: " + ((@($gd | Select-Object -First 5) | ForEach-Object { [string]$_.yol }) -join ', ')) }
    $satir = [string](Teslim-Maskele ('- ' + ($parca -join ' · ') + " <!-- $anahtar -->"))
    $isaret = "<!-- $anahtar -->"
    # Kilit ayrı işlevde (iç içe try / tür süzgeçli catch / döngü içinde continue bir arada PS 5.1'de
    # "Argument types do not match" derleme hatası veriyordu). Kilit kurulamazsa dizin kilitsiz yazılır.
    # try/finally yerine yakala-bırak-yeniden at (aynı derleme hatasından kaçınmak için).
    $mx = Teslimler-Kilit-Al
    $yazimHatasi = $null
    try { Metin-Yaz $f (Teslimler-Dizin-Metni ([string](Metin-Oku $f)) $satir $isaret) }
    catch { $yazimHatasi = $_ }
    Teslimler-Kilit-Birak $mx
    if ($null -ne $yazimHatasi) { throw $yazimHatasi }
}
# Adlandırılmış mutex; kurulamazsa $null (kilitsiz yazım). 15 sn içinde alınamazsa hata verir.
function Teslimler-Kilit-Al {
    $mx = $null
    try { $mx = New-Object System.Threading.Mutex($false, 'Local\AIEkipTeslimlerDizini') }
    catch { Gunluk ("TESLIMLER.md kilidi kurulamadı, kilitsiz yazılıyor: {0}" -f $_.Exception.Message) 'UYARI'; return $null }
    $al = $false
    # Terk edilmiş mutex (AbandonedMutexException) sahipliği bize geçirir: alınmış say
    try { $al = $mx.WaitOne(15000) } catch { $al = $true }
    if (-not $al) {
        try { $mx.Dispose() } catch {}
        throw 'TESLIMLER.md kilidi alınamadı (başka bir yazım sürüyor)'
    }
    return $mx
}
function Teslimler-Kilit-Birak($Mx) {
    if ($null -eq $Mx) { return }
    try { $Mx.ReleaseMutex() } catch {}
    try { $Mx.Dispose() } catch {}
}
# Dizin metnini günceller (yan etkisiz; test edilebilir): başlık korunur, $Isaret taşıyan satır yerinde $Satir olur
# (fazla kopyalar atılır), yoksa $Satir öğelerin en üstüne eklenir.
function Teslimler-Dizin-Metni([string]$Eski, [string]$Satir, [string]$Isaret) {
    $bas = New-Object Collections.Generic.List[string]
    $ogeler = New-Object Collections.Generic.List[string]
    $ogeBasladi = $false
    foreach ($s in ($Eski -split "`r?`n")) {
        if ($s.StartsWith('- ')) { $ogeBasladi = $true; $ogeler.Add($s) }
        elseif (-not $ogeBasladi) { $bas.Add($s) }
        elseif ($s.Trim()) { $ogeler.Add($s) }
    }
    if (-not (($bas.ToArray() -join '').Trim())) {
        # E03b: the descriptive header is written once, in the writing floor's language; an existing header is kept as it is
        # (no bulk translation). Row lines and their markers (<!-- teslim:... -->, "yalnız yerel", "GitHub'a gitmez") are unchanged.
        $mt = $script:OfficeTextOrLegacy
        if (-not ($mt -is [scriptblock])) { $mt = { param([string]$Key, [string]$Legacy) $Legacy } }
        $bas.Clear()
        $bas.Add('# ' + (& $mt 'delivery.index.heading' 'Teslimler')); $bas.Add('')
        $bas.Add((& $mt 'delivery.index.intro' 'Biten işlerin teslim klasörleri; en yeni iş en üstte. Her klasörde TESLIM.md ve ana çıktıların kopyası bulunur.'))
    }
    while ($bas.Count -gt 0 -and -not $bas[$bas.Count - 1].Trim()) { $bas.RemoveAt($bas.Count - 1) }
    $bas.Add('')
    $yeni = New-Object Collections.Generic.List[string]
    $bulundu = $false
    foreach ($o in $ogeler) {
        if ($o.Contains($Isaret)) {
            if (-not $bulundu) { $yeni.Add($Satir); $bulundu = $true }
        } else { $yeni.Add($o) }
    }
    if (-not $bulundu) { $yeni.Insert(0, $Satir) }
    return ((@($bas.ToArray()) + @($yeni.ToArray())) -join "`n") + "`n"
}
# İş bitti bildiriminin eki: teslim klasörü (gizli katta ya da klasör yoksa görev klasörü) ve dal adı
function Teslim-Bildirim-Eki($G) {
    $k = ''
    if ($G.teslim) { $k = [string]$G.teslim.klasor }
    if (-not $k) { $k = Gorev-Klasoru ([string]$G.id) }
    $p = @(& $script:OfficeTextOrLegacy 'notify.deliveryAttachment.folder' 'Teslim: {PATH}' @{ PATH = $k })
    if ([string]$G.dal) { $p += (& $script:OfficeTextOrLegacy 'notify.deliveryAttachment.branch' 'Dal: {BRANCH}' @{ BRANCH = [string]$G.dal }) }
    return (' ' + ($p -join ' · ') + '.')
}
# İş bitti bildirimi: gizli katta hiçbir yere gitmez (kart yalnız kendi panelinde); metin maskelenir, yollar ve dal eklenir
function Teslim-Bildir($G, [string]$Baslik, [string]$Metin, [string]$Anahtar = '') {
    if (Kat-Gizli-mi) { Gunluk "Görev $($G.id): iş bitti bildirimi gizli katta gönderilmedi"; return }
    $m = Teslim-Maskele (([string]$Metin).TrimEnd() + (Teslim-Bildirim-Eki $G))
    Bildir -Baslik (Teslim-Maskele $Baslik) -Metin $m -Anahtar $Anahtar
}
