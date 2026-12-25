<#
bekleyenler.ps1 - "Bekleyenler" kutusu (#0136, B1; #0142 B2 düzeltmeleri): kullanıcıdan bir şey bekleyen işlerin kartları.

  Kartlar görev kayıtlarından türetilir; ayrı bir merkezi liste yoktur:
    * asama = bekliyor_kullanici                                   -> soru kartı (sorular.md'nin ilk sorusu)
    * asama = takildi, cozum_durumu kullanici / incelenemedi / yardim_iptal -> soru kartı (Devam / not)
    * asama = onay_bekliyor                                        -> durum.json > kart (yalnız motor yazar); kartı yoksa ve
                                                                      başka bir işin kartına bağlı değilse soru kartı (#0142)
    * asama = tamam, canliya_alim.durum = bekliyor (eski kayıtlar)  -> onay kartı (canlıya alma)
    * bitmiş iş, programStop.state = waiting (#0375)                -> duran programın kartı (program-advance.ps1)
  Kart kimliği <görev no>-k<sayı>: motorun açtığı kartlarda durum.json > kart_sira, türetilen kartlarda olay zamanı.
  Her kartta "Kapat: artık gerekmiyor" (kapat) seçeneği vardır: yeni iş ya da düzeltme işi açmaz, işi "tamam" (kapatıldı) yapar.
  İptal edilmiş, kapatılmış, yerine yeni iş açılmış ya da programda geçildiği işaretlenmiş (program_gecildi) işler karta dönmez.

  Yanıt: panel (ofis\ofis.ps1 > POST /api/bekleyen-yanit) Bekleyen-Yanitla'yı çağırır. Yanıt gorevler\<id>\kart-<kart>.yanit.json
  dosyasına FileMode.CreateNew ile yazılır (ikinci yanıt 409) ve gorev.md'nin sonuna "### Yanıt (zaman · kaynak · seçim)" eklenir.
  "Sonra" yanıt sayılmaz: kart-<kart>.ertele.json yazılır, kart listede "ertelendi" kalır. Panel durum.json'a yazmaz.
  Yanıtlanan kart, döngü yanıtı işleyene kadar panelde "isleniyor" durumunda görünür (düğmesiz; sayaçlara girmez).
  Birden çok kararlı onay (ONAY_ISTE'nin üçüncü bölümü "adım 1 ; adım 2") kartta numaralı adımlarla gelir; "Onayla" hangi
  adımların onaylandığını (adimlar) ister ve her adım kayda ayrı yazılır.
  Döngü (ekip.ps1 > Bekleyenleri-Kontrol > Kart-Yanitlarini-Isle) işlenmemiş yanıtları uygular ve durum.json > kart_yanitlari'na işler.

  Bu dosyayı hem motor (ekip.ps1) hem panel sunucusu (ofis\ofis.ps1) dot-source eder. Panelin de kullandığı işlevler yalnız
  Json-Oku, Metin-Oku ve $YolGorev'e dayanır; "motor" diye işaretli işlevler ortak.ps1 / ekip.ps1 işlevlerini kullanır ve
  yalnız döngüden çağrılır. Üst düzeyde yalnız işlev ve $script: değişken tanımı vardır.
#>

# Birleşik kartlar: aynı işin iki görevi tek kartta gösterilebilir. '<no>' = @{ uyeler = @('<no>'); devam_baslik = '...'; proje_gorevi = '<no>' }
$script:BekleyenBirlesik = @{}
$script:BekleyenSecimler = @('onayla', 'reddet', 'yanit', 'kapat', 'sonra')
$script:BekleyenKullaniciCozum = @('kullanici', 'incelenemedi', 'yardim_iptal')
$script:BekleyenKapatMetni = 'Kart kapanır; yeni iş açılmaz, iş "Kapatıldı" olarak biter.'

# ---------------------------------------------------------------- ortak (panel + motor)
function Bekleyen-No([string]$Id) { if ($Id -match '^(\d{4})') { return $Matches[1] }; return '' }
function Bekleyen-Kisalt([string]$Metin, [int]$Uzunluk = 300) {
    if (-not $Metin) { return '' }
    $m = ($Metin -replace '\s+', ' ').Trim()
    if ($m.Length -le $Uzunluk) { return $m }
    return $m.Substring(0, $Uzunluk) + '...'
}
function Bekleyen-Zaman-Kimligi($Deger) {
    if (-not $Deger) { return '' }
    try { return ([datetime]$Deger).ToString('yyyyMMddHHmmss') } catch { return '' }
}
# sorular.md içindeki ilk soru satırı (madde imi / numara ve vurgu temizlenir)
function Bekleyen-Soru-Metni([string]$Metin) {
    foreach ($s in ([string]$Metin -split "`r?`n")) {
        $t = $s.Trim()
        if (-not $t -or $t.StartsWith('#') -or $t -match '^\W{0,4}KARAR\b') { continue }
        $t = ($t -replace '^([-*+]|\d+[.)])\s+', '').Trim('*', ' ', '_', '`')
        if ($t.Contains('?')) { return (Bekleyen-Kisalt $t 220) }
    }
    return ''
}
function Bekleyen-Canli-Secenekleri {
    return [ordered]@{
        onayla = 'Değişiklik yedek alınarak canlı ofise kopyalanır; sorun çıkarsa kendiliğinden geri alınır.'
        reddet = 'Değişiklik canlı ofise alınmaz; kod kendi dalında kalır.'
        kapat  = $BekleyenKapatMetni
        sonra  = 'Kart listede kalır, değişiklik beklemeye devam eder.'
    }
}
# Düğme listesine "kapat" (Sonra'dan önce) eklenir; eski kayıtlı kartlarda da görünsün diye kart okunurken uygulanır
function Bekleyen-Dugmeler([string[]]$Dugmeler) {
    $l = @(@($Dugmeler) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    if ($l -contains 'kapat') { return $l }
    $i = [array]::IndexOf($l, 'sonra')
    if ($i -lt 0) { return @($l + 'kapat') }
    $once = @(); if ($i -gt 0) { $once = @($l[0..($i - 1)]) }
    return @($once + 'kapat' + @($l[$i..($l.Count - 1)]))
}
function Bekleyen-Kart([string]$KartId, $G, [string]$Tur, [string]$Ne, [string]$Neden, $Secenekler, [string[]]$Dugmeler, [string]$Zaman, $Adimlar = $null) {
    $no = Bekleyen-No ([string]$G.id)
    $dg = @(Bekleyen-Dugmeler $Dugmeler)
    if ($Secenekler -is [Collections.IDictionary] -and $dg -contains 'kapat' -and -not $Secenekler.Contains('kapat')) { $Secenekler['kapat'] = $BekleyenKapatMetni }
    if ($script:FixedText) {
        $Ne = & $script:FixedText $Ne; $Neden = & $script:FixedText $Neden
        if ($Secenekler -is [Collections.IDictionary]) { foreach ($n in @($Secenekler.Keys)) { $Secenekler[$n] = & $script:FixedText ([string]$Secenekler[$n]) } }
    }
    $kart = [ordered]@{
        kart_id = $KartId; gorev = $no; gorev_id = [string]$G.id; gorev_adi = [string]$G.baslik; kat = ''
        tur = $Tur; ne = $Ne; neden = $Neden; secenekler = $Secenekler; dugmeler = $dg
        ac = [ordered]@{ gorev = $no; dosya = '' }; durum = 'acik'; zaman = $Zaman
    }
    $ad = @(@($Adimlar) | Where-Object { $_ })
    if ($ad.Count) { $kart['adimlar'] = @($ad | ForEach-Object { [ordered]@{ no = [int]$_.no; metin = [string]$_.metin } }) }
    return $kart
}
# Motorun durum.json > kart alanına yazdığı kart (panelin gördüğü biçime çevrilir; onay_sonrasi gibi iç alanlar dışarı çıkmaz)
function Bekleyen-Kayitli-Kart($G) {
    $k = $G.kart
    if (-not $k -or -not [string]$k.kart_id) { return $null }
    $sec = [ordered]@{}
    if ($k.secenekler) { foreach ($p in $k.secenekler.PSObject.Properties) { $sec[$p.Name] = [string]$p.Value } }
    $kart = Bekleyen-Kart ([string]$k.kart_id) $G ([string]$k.tur) ([string]$k.ne) ([string]$k.neden) $sec @(@($k.dugmeler) | Where-Object { $_ } | ForEach-Object { [string]$_ }) ([string]$k.zaman) $k.adimlar
    if ($k.ac) {
        if ([string]$k.ac.gorev) { $kart.ac.gorev = [string]$k.ac.gorev }
        $kart.ac.dosya = [string]$k.ac.dosya
    }
    return $kart
}
# Bu iş karta dönmez mi: iptal edilmiş, kapatılmış, yerine yeni iş açılmış (devam_gorevi; motorda ayrıca başka işin "Önceki iş"
# bağlantısı: $DevamHaritasi), programda geçildiği işaretlenmiş (program_gecildi). Panel yalnız kaydın kendi alanlarına bakar.
function Bekleyen-Karta-Donmez($G, $DevamHaritasi = $null) {
    if (-not $G) { return $true }
    $asama = [string]$G.asama
    if ($asama -eq 'iptal') { return $true }
    if ($G.kapatildi -or [string]$G.devam_gorevi -or $G.program_gecildi) { return $true }
    # Bitmiş / onay bekleyen işte geçmişteki iptal (sonra elle "tamam"a dönmüş eski kayıtlar) da karta dönmez
    if ($asama -eq 'tamam' -or $asama -eq 'onay_bekliyor') {
        foreach ($o in @($G.gecmis)) { if ($o -and [string]$o.olay -eq 'kullanıcı iptal etti') { return $true } }
    }
    if ($DevamHaritasi) {
        $no = Bekleyen-No ([string]$G.id)
        if ($no -and $DevamHaritasi.ContainsKey($no) -and [string]$DevamHaritasi[$no] -ne [string]$G.id) { return $true }
    }
    return $false
}
function Bekleyen-Son-Olay-Zamani($G) {
    $son = @(@($G.gecmis) | Where-Object { $_ -and $_.zaman } | Select-Object -Last 1)
    if ($son.Count) { return [string]$son[0].zaman }
    return [string]$G.guncelleme
}
# #0375: does this finished job carry the open card of a stopped programme (program-advance.ps1 writes programStop)? A job that runs
# again does not: its own card comes first. ofis.ps1 > Test-PendingCardPossible has the same condition.
$script:TestProgramStopCard = {
    param($G)
    return [bool]($G -and $G.programStop -and [string]$G.programStop.state -ceq 'waiting' -and @('tamam', 'iptal', 'reddedildi') -contains [string]$G.asama)
}
# Görevin şu anki kartı (yanıtlanmış olsa da); yoksa $null
function Bekleyen-Gorev-Karti($G, [string]$Gk) {
    if (-not $G -or -not [string]$G.id) { return $null }
    $no = Bekleyen-No ([string]$G.id)
    if (-not $no) { return $null }
    $asama = [string]$G.asama
    # Before Bekleyen-Karta-Donmez: a cancelled job can carry this card too. The texts were written in the floor's language by the engine
    if (& $script:TestProgramStopCard $G) {
        $ps = $G.programStop
        $zk = Bekleyen-Zaman-Kimligi $ps.time
        if (-not $zk) { return $null }
        $sec = [ordered]@{}
        if ($ps.options) { foreach ($p in $ps.options.PSObject.Properties) { $sec[$p.Name] = [string]$p.Value } }
        return (Bekleyen-Kart "$no-k$zk" $G 'soru' ([string]$ps.question) ([string]$ps.why) $sec @('onayla', 'yanit', 'kapat', 'sonra') ([string]$ps.time))
    }
    $sonra = 'Kart listede kalır, iş beklemeye devam eder.'
    if ($asama -eq 'onay_bekliyor') {
        $kk = Bekleyen-Kayitli-Kart $G
        if ($kk) { return $kk }
        # Kartı olmayan onay bekleyen iş (B1 kenar durumu): başka bir işin kartına bağlı değilse soru kartı
        if ([string]$G.onay_karti_gorev -or (Bekleyen-Karta-Donmez $G)) { return $null }
        $z = Bekleyen-Son-Olay-Zamani $G
        $zk = Bekleyen-Zaman-Kimligi $z
        if (-not $zk) { return $null }
        $ne = Bekleyen-Kisalt ([string]$G.ozet) 220
        if (-not $ne) { $ne = 'Bu iş senin kararını bekliyor; nasıl devam edilsin?' }
        return (Bekleyen-Kart "$no-k$zk" $G 'soru' $ne 'İş onayını bekliyor ama neyin onaylanacağı yazılmamış; notunla ekip işi yeniden ele alır.' `
            ([ordered]@{ yanit = 'Notun ekibe iletilir, iş yeniden planlanır.'; kapat = $BekleyenKapatMetni; sonra = $sonra }) @('yanit', 'kapat', 'sonra') $z)
    }
    if ($asama -eq 'bekliyor_kullanici') {
        if (Bekleyen-Karta-Donmez $G) { return $null }
        $zk = Bekleyen-Zaman-Kimligi $G.soru_zamani
        if (-not $zk) { return $null }
        $ne = Bekleyen-Soru-Metni (Metin-Oku (Join-Path $Gk 'sorular.md'))
        if (-not $ne) { $ne = 'Ekip bir soru sordu; ayrıntısı işin Soru bölümünde.' }
        $neden = 'Ekip devam etmek için senden bilgi bekliyor.'
        if ([string]$G.soru_soran -eq 'urun') { $neden = 'Ekip işe başlamadan önce isteği netleştirmek istiyor.' }
        return (Bekleyen-Kart "$no-k$zk" $G 'soru' $ne $neden ([ordered]@{ yanit = 'Yanıtın işe eklenir, ekip kaldığı yerden sürer.'; sonra = $sonra }) @('yanit', 'sonra') ([string]$G.soru_zamani))
    }
    if ($asama -eq 'takildi' -and $BekleyenKullaniciCozum -contains [string]$G.cozum_durumu) {
        if (Bekleyen-Karta-Donmez $G) { return $null }
        $z = $G.takildi_zamani; if (-not $z) { $z = $G.guncelleme }
        $zk = Bekleyen-Zaman-Kimligi $z
        if (-not $zk) { return $null }
        $ne = Bekleyen-Kisalt ([string]$G.cozum_kullaniciya) 300
        if (-not $ne) { $ne = 'İş kendi başına ilerleyemedi; devam etmesi için senden bir adım gerekiyor.' }
        return (Bekleyen-Kart "$no-k$zk" $G 'soru' $ne 'Ekip bu işte durdu ve kararı sana bıraktı.' `
            ([ordered]@{ onayla = 'İş kaldığı yerden yeniden denenir.'; yanit = 'Notun ekibe iletilir, iş kaldığı yerden sürer.'; sonra = $sonra }) @('onayla', 'yanit', 'sonra') ([string]$z))
    }
    if ($asama -eq 'tamam' -and $G.canliya_alim -and [string]$G.canliya_alim.durum -eq 'bekliyor') {
        if (Bekleyen-Karta-Donmez $G) { return $null }
        $zk = Bekleyen-Zaman-Kimligi $G.canliya_alim.zaman
        if (-not $zk) { return $null }
        return (Bekleyen-Kart "$no-k$zk" $G 'onay' 'Bu değişiklik canlı ofise alınsın mı?' 'Değişiklik hazır; kendiliğinden canlıya alma kapalı olduğu için onayın gerekiyor.' `
            (Bekleyen-Canli-Secenekleri) @('onayla', 'reddet', 'sonra') ([string]$G.canliya_alim.zaman))
    }
    return $null
}
# Görevin listede görünen kartları. Yanıtlanan kart (yanıt dosyası var) döngü işleyene kadar "isleniyor" olur: yalnız
# -IsleniyorDahil ile (panel listesi) düğmesiz döner; sayaçlar ve eski çağıranlar onu görmez. Ertelenen kart "ertelendi" kalır.
function Bekleyen-Gorev-Kartlari($G, [string]$Gk, [switch]$IsleniyorDahil) {
    $l = New-Object Collections.Generic.List[object]
    $kart = Bekleyen-Gorev-Karti $G $Gk
    if (-not $kart) { return , $l }
    if ([IO.File]::Exists((Join-Path $Gk "kart-$($kart.kart_id).yanit.json"))) {
        if (-not $IsleniyorDahil -or (@($G.kart_yanitlari) -contains [string]$kart.kart_id)) { return , $l }
        $kart.durum = 'isleniyor'
        $kart.dugmeler = @()
        $l.Add($kart)
        return , $l
    }
    if ([IO.File]::Exists((Join-Path $Gk "kart-$($kart.kart_id).ertele.json"))) { $kart.durum = 'ertelendi' }
    $l.Add($kart)
    return , $l
}
# Kullanıcı yanıt verdi, döngü henüz işlemedi mi (panel görev listesi: "İşleniyor")
function Bekleyen-Isleniyor-mi($G, [string]$Gk) {
    $kart = Bekleyen-Gorev-Karti $G $Gk
    if (-not $kart) { return $false }
    if (@($G.kart_yanitlari) -contains [string]$kart.kart_id) { return $false }
    return [IO.File]::Exists((Join-Path $Gk "kart-$($kart.kart_id).yanit.json"))
}
# Etkin katın ($YolGorev) bütün kartları. $Gorevler verilirse (panelin önbellekli listesi) diskten yeniden okunmaz.
# $KatEtiketi karta yazılır (gizli katta boş bırakılır). -IsleniyorDahil: yanıtı döngüyü bekleyen kartlar da (en sonda) gelir.
function Bekleyen-Kartlar($Gorevler = $null, [string]$KatEtiketi = '', [switch]$IsleniyorDahil) {
    $l = New-Object Collections.Generic.List[object]
    if (-not $YolGorev -or -not [IO.Directory]::Exists($YolGorev)) { return , $l }
    # Not: parametreyi yeniden atamak ve foreach (@($param)) PS 5.1'de panel sürecinde "Argument types do not match"
    # derleme hatası verdi; liste açıkça kurulur ve indisle dolaşılır.
    $kaynak = New-Object Collections.Generic.List[object]
    if ($null -eq $Gorevler) {
        foreach ($d in [IO.Directory]::GetDirectories($YolGorev)) {
            $okunan = Read-RecordView (Join-Path $d 'durum.json') 'task'
            if ($okunan) { $kaynak.Add($okunan) }
        }
    } elseif (($Gorevler -is [Collections.IEnumerable]) -and -not ($Gorevler -is [string]) -and -not ($Gorevler -is [Collections.IDictionary])) {
        $en = $Gorevler.GetEnumerator()
        while ($en.MoveNext()) { $kaynak.Add($en.Current) }
    } else { $kaynak.Add($Gorevler) }
    for ($i = 0; $i -lt $kaynak.Count; $i++) {
        $gv = $kaynak[$i]
        if (-not $gv -or -not [string]$gv.id) { continue }
        $gkl = Bekleyen-Gorev-Kartlari $gv (Join-Path $YolGorev ([string]$gv.id)) -IsleniyorDahil:$IsleniyorDahil
        for ($j = 0; $j -lt $gkl.Count; $j++) { $kt = $gkl[$j]; $kt.kat = $KatEtiketi; $l.Add($kt) }
    }
    $siraliDizi = @($l | Sort-Object @{ e = { $d = [string]$_.durum; if ($d -eq 'isleniyor') { 2 } elseif ($d -eq 'ertelendi') { 1 } else { 0 } } }, @{ e = { [string]$_.zaman } })
    $sirali = New-Object Collections.Generic.List[object]
    for ($i = 0; $i -lt $siraliDizi.Count; $i++) { $sirali.Add($siraliDizi[$i]) }
    return , $sirali
}
function Bekleyen-Gorev-Klasoru([string]$No) {
    if ($No -notmatch '^\d{4}$' -or -not $YolGorev -or -not [IO.Directory]::Exists($YolGorev)) { return '' }
    foreach ($d in @([IO.Directory]::GetDirectories($YolGorev, "$No-*") | Sort-Object)) { return $d }
    return ''
}
# gorev.md'nin sonuna yanıt bloğu (ofis.ps1 > Eylem-Yanit ile aynı güvenli yazım: geçici dosya + yedekli değiştirme)
function Bekleyen-Gorev-Md-Ekle([string]$Gk, [string]$Secim, [string]$Metin, [string]$Kaynak, [datetime]$Zaman) {
    $f = Join-Path $Gk 'gorev.md'
    $etiketler = @{ onayla = 'Onayladı'; reddet = 'Reddetti'; yanit = 'Yanıt'; kapat = 'Kapattı' }
    $varsayilan = @{ onayla = 'Onaylandı.'; reddet = 'Reddedildi.'; yanit = ''; kapat = 'Artık gerekmiyor.' }
    $etiket = [string]$etiketler[$Secim]
    $govde = ([string]$Metin -replace "`r`n", "`n").Trim()
    if (-not $govde) { $govde = [string]$varsayilan[$Secim] }
    $ek = "`n`n### Yanıt ({0} · {1} · {2})`n`n{3}`n" -f $Zaman.ToString('dd.MM.yyyy HH:mm'), $Kaynak, $etiket, $govde
    $mevcut = Metin-Oku $f
    $u8 = New-Object Text.UTF8Encoding $false
    $tmp = "$f.$PID.tmp"
    [IO.File]::WriteAllText($tmp, ([string]$mevcut).TrimEnd() + $ek, $u8)
    if ([IO.File]::Exists($f)) { [IO.File]::Replace($tmp, $f, "$f.bak") } else { [IO.File]::Move($tmp, $f) }
}
# Kartın sonucu canlıya almaya (ya da ondan vazgeçmeye) dokunuyor mu? Kısıtlı hesaplar /api/canliya-al'ı kullanamadığı gibi
# bu kartı da onaylayamaz / reddedemez / kapatamaz (yalnız "Sonra" serbest).
function Bekleyen-Kart-Canliya-mi($G) {
    if (-not $G) { return $false }
    $asama = [string]$G.asama
    if ($asama -eq 'tamam' -and $G.canliya_alim -and [string]$G.canliya_alim.durum -eq 'bekliyor') { return $true }
    if ($asama -eq 'onay_bekliyor' -and $G.kart) {
        foreach ($s in @($G.kart.onay_sonrasi, $G.kart.red_sonrasi)) {
            if ($s -and @('canliya_al', 'canliya_vazgec') -contains [string]$s.tur) { return $true }
        }
    }
    return $false
}
# Adımlı kartın "Onayla" yanıtındaki adım numaraları: 1..n arası, tekrarsız, en az bir. Hata: HTTP:400. Döner: sıralı int dizisi
function Bekleyen-Adim-Secimi($Adimlar, [int]$Sayi) {
    $secilen = @()
    foreach ($x in @($Adimlar)) {
        if ($null -eq $x) { continue }
        $t = ([string]$x).Trim()
        if ($t -notmatch '^\d{1,2}$') { throw 'HTTP:400:Geçersiz adım numarası' }
        $v = [int]$t
        if ($v -lt 1 -or $v -gt $Sayi) { throw 'HTTP:400:Geçersiz adım numarası' }
        if ($secilen -contains $v) { throw 'HTTP:400:Aynı adım iki kez seçilmiş' }
        $secilen += $v
    }
    if (-not $secilen.Count) { throw 'HTTP:400:Onaylanacak adımları seç (en az bir adım)' }
    return @($secilen | Sort-Object)
}
# Karta yanıt (panel çağırır). Hata: 'HTTP:<kod>:<mesaj>' fırlatır (400 geçersiz, 403 yetki yok, 404 kart yok, 409 zaten yanıtlandı).
# -CanliyaYasak: kısıtlı hesap (ofis geneli eylemlere izni yok); canlıya alma kartına onay / ret / kapat 403 alır, hiçbir dosya yazılmaz.
# -Adimlar: adımlı kartta "onayla" ile onaylanan adım numaraları (zorunlu); öbür kartlarda yok sayılır.
function Bekleyen-Yanitla([string]$KartId, [string]$Secim, [string]$Metin = '', [string]$Kaynak = 'panel', [switch]$CanliyaYasak, $Adimlar = $null) {
    $KartId = ([string]$KartId).Trim()
    $Secim = ([string]$Secim).Trim().ToLowerInvariant()
    $Metin = ([string]$Metin).Trim()
    if ($KartId -notmatch '^\d{4}-k\d{1,16}$') { throw 'HTTP:400:Geçersiz kart' }
    if ($BekleyenSecimler -notcontains $Secim) { throw 'HTTP:400:Geçersiz seçim (onayla | reddet | yanit | kapat | sonra)' }
    if ($Metin.Length -gt 8000) { throw 'HTTP:400:Yanıt çok uzun (en fazla 8000 karakter)' }
    if ($Secim -eq 'yanit' -and -not $Metin) { throw 'HTTP:400:Yanıt metni boş olamaz' }
    if (@('panel', 'telefon') -notcontains $Kaynak) { $Kaynak = 'panel' }
    $gk = Bekleyen-Gorev-Klasoru $KartId.Substring(0, 4)
    if (-not $gk) { throw 'HTTP:404:Kart bulunamadı' }
    $yanitYolu = Join-Path $gk "kart-$KartId.yanit.json"
    if ([IO.File]::Exists($yanitYolu)) { throw 'HTTP:409:Bu kart zaten yanıtlandı.' }
    $g = Read-RecordView (Join-Path $gk 'durum.json') 'task'
    $kart = Bekleyen-Gorev-Karti $g $gk
    if (-not $kart -or [string]$kart.kart_id -ne $KartId) { throw 'HTTP:404:Kart bulunamadı ya da artık geçerli değil' }
    if (@($kart.dugmeler) -notcontains $Secim) { throw 'HTTP:400:Bu kartta bu seçenek yok' }
    if ($CanliyaYasak -and $Secim -ne 'sonra' -and (Bekleyen-Kart-Canliya-mi $g)) { throw 'HTTP:403:Bu hesabın bu işleme yetkisi yok.' }
    $kartAdimlari = @(@($kart.adimlar) | Where-Object { $_ })
    $secilenAdimlar = @()
    $mdMetin = $Metin
    if ($Secim -eq 'onayla' -and $kartAdimlari.Count) {
        $secilenAdimlar = @(Bekleyen-Adim-Secimi $Adimlar $kartAdimlari.Count)
        $onayli = @(); $onaysiz = @()
        foreach ($a in $kartAdimlari) {
            $s = '- {0}. {1}' -f [int]$a.no, [string]$a.metin
            if ($secilenAdimlar -contains [int]$a.no) { $onayli += $s } else { $onaysiz += $s }
        }
        $parca = @()
        if ($Metin) { $parca += $Metin }
        $parca += ("Onaylanan adımlar:`n" + ($onayli -join "`n"))
        if ($onaysiz.Count) { $parca += ("Onaylanmayan adımlar:`n" + ($onaysiz -join "`n")) }
        $mdMetin = $parca -join "`n`n"
    }
    $zaman = Get-Date
    $u8 = New-Object Text.UTF8Encoding $false
    if ($Secim -eq 'sonra') {
        $j = [ordered]@{ kart_id = $KartId; zaman = $zaman.ToString('o'); kaynak = $Kaynak } | ConvertTo-Json -Compress
        [IO.File]::WriteAllText((Join-Path $gk "kart-$KartId.ertele.json"), $j, $u8)
        return [ordered]@{ basarili = $true; cikti = 'Kart ertelendi; iş seni beklemeye devam ediyor.'; hata = '' }
    }
    $kayitH = [ordered]@{ kart_id = $KartId; gorev = [string]$g.id; secim = $Secim; metin = $Metin; zaman = $zaman.ToString('o'); kaynak = $Kaynak }
    if ($kartAdimlari.Count -and $Secim -eq 'onayla') { $kayitH['adimlar'] = @($secilenAdimlar) }
    $kayit = $kayitH | ConvertTo-Json -Compress
    $bayt = $u8.GetBytes($kayit)
    # CreateNew: aynı anda gelen iki yanıttan (panel + telefon, iki süreç) yalnız biri dosyayı oluşturabilir
    $fs = $null
    try { $fs = [IO.File]::Open($yanitYolu, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None) }
    catch { if ([IO.File]::Exists($yanitYolu)) { throw 'HTTP:409:Bu kart zaten yanıtlandı.' }; throw }
    try { $fs.Write($bayt, 0, $bayt.Length) } finally { $fs.Dispose() }
    try { Bekleyen-Gorev-Md-Ekle $gk $Secim $mdMetin $Kaynak $zaman }
    catch { try { [IO.File]::Delete($yanitYolu) } catch {}; throw }
    $ertele = Join-Path $gk "kart-$KartId.ertele.json"
    if ([IO.File]::Exists($ertele)) { try { [IO.File]::Delete($ertele) } catch {} }
    $cikti = 'Yanıtın kaydedildi; ekip devam ediyor.'
    if ($Secim -eq 'kapat') {
        $cikti = 'Kart kapatıldı; iş "Kapatıldı" olarak bitecek, yeni iş açılmayacak.'
        if (& $script:TestProgramStopCard $g) { $cikti = 'Kart kapatıldı; program durdu, yeni iş açılmayacak.' }
    }
    return [ordered]@{ basarili = $true; cikti = $cikti; hata = '' }
}

# ---------------------------------------------------------------- motor (ekip.ps1; ortak.ps1 işlevlerini kullanır)
# Görevde yeni bir onay kartı açar (durum.json > kart). $OnaySonrasi / $RedSonrasi: { tur = asama|yeni_gorev|canliya_al|canliya_vazgec ... }
# $Adimlar: birden çok karar varsa adım metinleri (kartta 1..n numaralı)
function Bekleyen-Kart-Kur($G, [string]$Tur, [string]$Ne, [string]$Neden, $Secenekler, [string[]]$Dugmeler, $OnaySonrasi, $RedSonrasi, [string]$AcGorev = '', [string]$AcDosya = '', $Adimlar = $null) {
    $sira = [int]$G.kart_sira + 1
    Ayarla $G 'kart_sira' $sira
    $no = Bekleyen-No ([string]$G.id)
    if (-not $AcGorev) { $AcGorev = $no }
    $kart = [pscustomobject][ordered]@{
        kart_id = "$no-k$sira"; tur = $Tur; ne = $Ne; neden = $Neden; secenekler = [pscustomobject]$Secenekler; dugmeler = @($Dugmeler)
        ac = [pscustomobject][ordered]@{ gorev = $AcGorev; dosya = $AcDosya }; zaman = (Simdi); onay_sonrasi = $OnaySonrasi; red_sonrasi = $RedSonrasi
    }
    $ad = @(@($Adimlar) | Where-Object { $_ -and ([string]$_).Trim() })
    if ($ad.Count) {
        $liste = @()
        for ($i = 0; $i -lt $ad.Count; $i++) { $liste += [pscustomobject][ordered]@{ no = ($i + 1); metin = ([string]$ad[$i]).Trim() } }
        Ayarla $kart 'adimlar' @($liste)
    }
    Ayarla $G 'kart' $kart
    return $kart
}
# Bitmiş işin sıradaki aşaması: aynı projede devam (onay) ya da düzeltme (ret) işi
function Bekleyen-Devam-Tanimi($G, [string]$Sonrasi) {
    $no = Bekleyen-No ([string]$G.id)
    $is = $Sonrasi; if (-not $is) { $is = 'Onaylanan işin sıradaki aşamasını uygula.' }
    $yer = @()
    if ([string]$G.dal) { $yer += "dal $($G.dal)" }
    if ([string]$G.commit) { $yer += "commit $($G.commit)" }
    $yerMetni = ''; if ($yer.Count) { $yerMetni = ' (' + ($yer -join ', ') + ')' }
    $onay = [pscustomobject][ordered]@{ tur = 'yeni_gorev'; baslik = (Bekleyen-Kisalt ('Devam: ' + [string]$G.baslik) 110)
        metin = "Kullanıcı #$no$yerMetni işini onayladı. Sıradaki iş:`n`n$is"; proje = [string]$G.proje; bagli = @() }
    $red = [pscustomobject][ordered]@{ tur = 'yeni_gorev'; baslik = (Bekleyen-Kisalt ('Düzeltme: ' + [string]$G.baslik) 110)
        metin = "Kullanıcı #$no$yerMetni işini onaylamadı. Kullanıcının notuna göre düzelt ve yeniden onaya sun."; proje = [string]$G.proje; bagli = @() }
    return [pscustomobject]@{ onay = $onay; red = $red }
}
# ONAY_ISTE satırı: "tasarim|guvenlik|onay | <tek cümle soru> | <adım 1> ; <adım 2>" (tür ya da soru tek başına da olabilir;
# üçüncü bölüm yalnız birden çok ayrı karar varsa). Döner: @{ tur; soru; adimlar = @() } ya da $null
function Bekleyen-Onay-Istegi([string]$Satir) {
    $s = ([string]$Satir).Trim()
    if (-not $s -or $s -match '<[^>]*>' -or $s -match '^(yok|-|hayır|hayir|gerekmiyor)\W*$') { return $null }
    $p = @($s -split '\|', 3)
    $ilk = $p[0].Trim()
    $soru = ''; if ($p.Count -gt 1) { $soru = $p[1].Trim() }
    $adimlar = @()
    if ($p.Count -gt 2) { $adimlar = @(@($p[2] -split ';') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -First 10 | ForEach-Object { Bekleyen-Kisalt $_ 200 }) }
    if ($adimlar.Count -lt 2) { $adimlar = @() }   # tek adım: düz onay kartı
    $tur = 'onay'
    $anahtar = $ilk.ToLowerInvariant()
    if ($anahtar -match 'tasar') { $tur = 'tasarim_onayi' } elseif ($anahtar -match 'g(u|ü)venl') { $tur = 'guvenlik_onayi' }
    if (-not $soru -and $ilk -notmatch '^\S+$') { $soru = $ilk }   # tür yazılmamış, yalnız soru
    if (-not $soru) { $soru = 'Sıradaki aşamaya geçilsin mi?' }
    return [pscustomobject]@{ tur = $tur; soru = (Bekleyen-Kisalt $soru 240); adimlar = @($adimlar) }
}
# Dürüst bitiş: kullanıcının onayı istenmişse (ONAY_ISTE) iş "tamam" değil "onay_bekliyor" olur ve kart açılır; değilse iş
# teslim edilir (teslim.ps1 > Is-Teslim-Et: teslim kartı + "tamam" kapısı).
# Döner: $true (onaya alındı ya da kapı teslim kartını reddetti; çağıran "tamamlandı" bildirimi göndermez) ya da $false (tamam).
function Is-Bitir($G, [string]$Olay, [string]$Ayrinti = '') {
    $istek = Bekleyen-Onay-Istegi ([string]$G.onay_iste)
    if (-not $istek) {
        Is-Teslim-Et $G $Olay $Ayrinti
        return [bool]$script:TeslimReddedildi
    }
    $sonrasi = ([string]$G.onay_sonrasi_is).Trim()
    $neden = 'Sıradaki aşamaya geçmek için onayın gerekiyor.'
    if ($istek.tur -eq 'tasarim_onayi') { $neden = 'Tasarım hazır; geliştirmeye geçmek için onayın gerekiyor.' }
    elseif ($istek.tur -eq 'guvenlik_onayi') { $neden = 'Sıradaki adım güvenlikle ilgili; onayın olmadan yapılmaz.' }
    $adimlar = @($istek.adimlar)
    if ($adimlar.Count) { $neden += ' Kartta {0} ayrı adım var; onayladıklarını tek tek seç.' -f $adimlar.Count }
    $onayMetni = 'Sıradaki aşama kendiliğinden başlar.'
    if ($sonrasi) { $onayMetni = 'Sıradaki aşama kendiliğinden başlar: ' + (Bekleyen-Kisalt $sonrasi 160) }
    $devam = Bekleyen-Devam-Tanimi $G $sonrasi
    $kart = Bekleyen-Kart-Kur $G $istek.tur $istek.soru $neden ([ordered]@{ onayla = $onayMetni; reddet = 'Ekip notunla işi düzeltir.'; kapat = $BekleyenKapatMetni; sonra = 'Kart listede kalır, iş beklemeye devam eder.' }) @('onayla', 'reddet', 'kapat', 'sonra') $devam.onay $devam.red '' '' $adimlar
    # Kullanıcıdan bir şey bekleyen iş de teslim kartını alır ("Senden beklenen" bölümünde kart)
    try { [void](Teslim-Kart-Yaz $G) } catch { Gunluk ("Görev {0}: teslim kartı yazılamadı: {1}" -f $G.id, $_.Exception.Message) 'UYARI' }
    Asama-Gec $G 'onay_bekliyor' "$Olay; kullanıcının onayı bekleniyor" $Ayrinti
    Ayarla $G 'onay_iste' ''
    $m = & $script:OfficeTextOrLegacy 'notify.approvalPending.body' '#{NO}: {QUESTION} Panelde Bekleyenler kutusundan yanıtla.' @{ NO = (Bekleyen-No ([string]$G.id)); QUESTION = (Bekleyen-Kisalt $istek.soru 160) }
    if (Get-Command Gizli-Maskele -ErrorAction SilentlyContinue) { $m = Gizli-Maskele $m }
    Bekleyen-Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.approvalPending.title' 'Onayını bekliyor: {TITLE}' @{ TITLE = $G.baslik }) -Metin $m -Anahtar "kart-$($kart.kart_id)" -Onem 'yuksek'
    return $true
}
# Onaydan / retten sonra açılan iş: türü Engineering Manager seçer (is-ver.ps1 ile aynı kayıt), proje ipucu verilir
function Bekleyen-Devam-Gorevi-Ac([string]$Baslik, [string]$Metin, [string]$Proje, [string]$OncekiNo) {
    $id = Yeni-Gorev-Klasoru $Baslik
    $gk = Gorev-Klasoru $id
    $ipucuMetni = ''
    if ($Proje) {
        $p = $null; try { $p = Proje-Bul $Proje } catch {}
        if ($p) { $ipucuMetni = "$($p.ad) (``$($p.klasor)``)" } else { $ipucuMetni = $Proje }
    }
    $satirlar = @("# $Baslik", '', '- Tür: Engineering Manager yönlendirecek (yazılım, sunucu / kurulum ya da uzman işi)')
    if ($ipucuMetni) { $satirlar += "- İlgili proje / klasör: $ipucuMetni" }
    $satirlar += @("- Önceki iş: #$OncekiNo", '- Öncelik: 1', "- Eklenme: $((Get-Date).ToString('dd.MM.yyyy HH:mm'))", '',
        ('## ' + (& $script:OfficeTextOrLegacy 'task.section.description' 'Açıklama')), '', $Metin, '',
        ('## ' + (& $script:OfficeTextOrLegacy 'task.section.acceptance' 'Kabul ölçütleri')), '', '- (belirtilmedi; Engineering Manager planda test edilebilir ölçütler belirlesin)', '',
        ('## ' + (& $script:OfficeTextOrLegacy 'task.section.notes' 'Notlar ve yanıtlar')), '', '(Ekip soru sorarsa panelde Bekleyenler kutusundan yanıtla.)')
    Metin-Yaz (Join-Path $gk 'gorev.md') ($satirlar -join "`n")
    $maxTur = 3; try { if ([int]$Ayar.gorev.max_tur -gt 0) { $maxTur = [int]$Ayar.gorev.max_tur } } catch {}
    $durum = [pscustomobject][ordered]@{
        id = $id; baslik = $Baslik; tip = 'genel'; proje = 'Engineering Manager'; klasor = ''; ipucu = $Proje; istenen_rol = ''; oncelik = 1
        asama = 'yeni'; tur = 1; max_tur = $maxTur; deneme = 0; dogrulama = @(); olusturma = (Simdi); guncelleme = (Simdi); gecmis = @(); onceki_gorev = $OncekiNo
    }
    Json-Yaz $durum (Join-Path $gk 'durum.json')
    Gunluk "Onaydan sonra iş açıldı: $id (önceki #$OncekiNo)"
    return $id
}
function Bekleyen-Gorev-Oku([string]$No) {
    $d = Bekleyen-Gorev-Klasoru $No
    if (-not $d) { return $null }
    return (Gorev-Oku (Split-Path -Leaf $d))
}
function Bekleyen-Baslik-Normal([string]$Baslik) { return (([string]$Baslik -replace '\s+', ' ').Trim().ToLowerInvariant()) }
# gorev.md'deki "- Önceki iş: #NNNN" bağlantıları
function Bekleyen-Onceki-Isler([string]$Gk) {
    $md = Metin-Oku (Join-Path $Gk 'gorev.md')
    return @([regex]::Matches([string]$md, '(?m)^\s*-\s*Önceki iş:\s*#(\d{4})') | ForEach-Object { $_.Groups[1].Value })
}
# Önceki iş no -> onu devam ettiren (yerine açılmış) iş kimliği: kayıttaki onceki_gorev ve gorev.md'deki "Önceki iş" satırı
function Bekleyen-Devam-Haritasi($Liste) {
    $h = @{}
    foreach ($x in @($Liste)) {
        if (-not $x -or -not [string]$x.id) { continue }
        $nolar = @()
        if ([string]$x.onceki_gorev -match '^(\d{4})') { $nolar += $Matches[1] }
        $nolar += @(Bekleyen-Onceki-Isler (Gorev-Klasoru ([string]$x.id)))
        foreach ($n in $nolar) { if ($n -and $n -ne (Bekleyen-No ([string]$x.id)) -and -not $h.ContainsKey($n)) { $h[$n] = [string]$x.id } }
    }
    return $h
}
# Çift iş denetimi: aynı önceki işe (ya da birleşik karttaki bağlı işlere) bağlı, bitmemiş bir iş zaten var mı?
# Eşleşme: kayıttaki onceki_gorev, gorev.md'deki "Önceki iş" satırı ya da açılacak işle aynı başlık. Döner: iş kaydı ya da $null
function Bekleyen-Acik-Devam-Bul($G, $Ne) {
    $no = Bekleyen-No ([string]$G.id)
    $nolar = @($no) + @(@($Ne.bagli) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    if ($BekleyenBirlesik.ContainsKey($no) -and [string]$BekleyenBirlesik[$no].proje_gorevi) { $nolar += [string]$BekleyenBirlesik[$no].proje_gorevi }
    $hedefBaslik = Bekleyen-Baslik-Normal ([string]$Ne.baslik)
    foreach ($x in @(Gorevleri-Listele)) {
        if (-not $x -or [string]$x.id -eq [string]$G.id) { continue }
        if (@('tamam', 'iptal', 'reddedildi') -contains [string]$x.asama) { continue }
        if ($nolar -contains (Bekleyen-No ([string]$x.id))) { continue }   # aynı kartın bağlı işleri devam işi değildir
        $eslesti = $false
        if ([string]$x.onceki_gorev -match '^(\d{4})' -and $nolar -contains $Matches[1]) { $eslesti = $true }
        if (-not $eslesti) { foreach ($n in @(Bekleyen-Onceki-Isler (Gorev-Klasoru ([string]$x.id)))) { if ($nolar -contains $n) { $eslesti = $true; break } } }
        if (-not $eslesti -and $hedefBaslik -and (Bekleyen-Baslik-Normal ([string]$x.baslik)) -eq $hedefBaslik) { $eslesti = $true }
        if ($eslesti) { return $x }
    }
    return $null
}
# "Kapat: artık gerekmiyor": yeni iş / düzeltme işi açmaz; iş "tamam" (kapatildi; teslim kapısından muaf) olur, neden kayda yazılır.
# Birleşik kartta karta bağlı işler de aynı biçimde kapanır.
function Bekleyen-Kapat($G, [string]$Metin, [string]$Kaynak) {
    $neden = ([string]$Metin).Trim(); if (-not $neden) { $neden = 'Artık gerekmiyor.' }
    $neden = Bekleyen-Kisalt $neden 500
    $no = Bekleyen-No ([string]$G.id)
    $uyeler = @()
    if ($G.kart -and $G.kart.onay_sonrasi) { $uyeler = @(@($G.kart.onay_sonrasi.bagli) | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
    Ayarla $G 'kapatildi' ([pscustomobject][ordered]@{ zaman = (Simdi); neden = $neden; kaynak = $Kaynak })
    Ayarla $G 'kart' $null
    if ($G.canliya_alim -and [string]$G.canliya_alim.durum -eq 'bekliyor') { Ayarla $G.canliya_alim 'durum' 'kapatildi' }
    if ([string]$G.asama -eq 'tamam') { Gecmis-Ekle $G 'kullanıcı kapattı: artık gerekmiyor' $neden }
    else { Asama-Gec $G 'tamam' 'kullanıcı kapattı: artık gerekmiyor' $neden }
    foreach ($b in $uyeler) {
        $bg = Bekleyen-Gorev-Oku $b
        if (-not $bg -or [string]$bg.asama -ne 'onay_bekliyor') { continue }
        Ayarla $bg 'kapatildi' ([pscustomobject][ordered]@{ zaman = (Simdi); neden = "#$no kartında kapatıldı: $neden"; kaynak = $Kaynak })
        Ayarla $bg 'onay_karti_gorev' ''
        Asama-Gec $bg 'tamam' "kullanıcı kapattı: artık gerekmiyor (#$no kartında)" $neden
        Gorev-Kaydet $bg
    }
    Gunluk "Görev $($G.id): kullanıcı kartı kapattı (artık gerekmiyor; yeni iş açılmadı)"
}
# Adımlı onay: her adım kayda ayrı satırla yazılır; sıradaki işe yalnız onaylanan adımlar "yap", öbürleri "yapma" diye gider.
# $Onaylanan boşsa (eski yanıt kaydı) bütün adımlar onaylanmış sayılır. Döner: sonrası tanımının kopyası (metni adımlarla)
function Bekleyen-Adimli-Sonrasi($G, $Kart, $Onaylanan, $Ne) {
    $sec = @(@($Onaylanan) | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ })
    $hepsi = ($sec.Count -eq 0)
    $onayli = @(); $onaysiz = @()
    foreach ($a in @($Kart.adimlar)) {
        if (-not $a) { continue }
        $n = [int]$a.no
        if ($hepsi -or $sec -contains $n) { $onayli += "$n. $([string]$a.metin)"; Gecmis-Ekle $G "adım $n onaylandı" ([string]$a.metin) }
        else { $onaysiz += "$n. $([string]$a.metin)"; Gecmis-Ekle $G "adım $n onaylanmadı" ([string]$a.metin) }
    }
    if (-not $Ne) { return $Ne }
    $kopya = New-Object psobject
    foreach ($p in $Ne.PSObject.Properties) { $kopya | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value }
    $ek = "`n`nKullanıcının onayladığı adımlar (yalnız bunları yap):`n" + ($onayli -join "`n")
    if ($onaysiz.Count) { $ek += "`n`nKullanıcının onaylamadığı adımlar (bunları yapma):`n" + ($onaysiz -join "`n") }
    Ayarla $kopya 'metin' (([string]$kopya.metin) + $ek)
    return $kopya
}
# Onay kartının sonucu (kart.onay_sonrasi ya da kart.red_sonrasi)
function Bekleyen-Sonrasi-Uygula($G, $Ne, [string]$Secim, [string]$Metin, [string]$Kaynak = 'panel') {
    $no = Bekleyen-No ([string]$G.id)
    $onay = ($Secim -ne 'reddet')
    $baslikNot = 'Kullanıcı onayladı'; if (-not $onay) { $baslikNot = 'Kullanıcı reddetti' }
    switch ([string]$Ne.tur) {
        'asama' {
            $hedef = [string]$Ne.asama; if ($AktifAsamalar -notcontains $hedef) { $hedef = 'plan' }
            $icerik = (@([string]$Ne.metin, $Metin) | Where-Object { $_ -and $_.Trim() }) -join "`n`n"
            if (-not $icerik) { $icerik = "$baslikNot." }
            Yardim-Sonucu-Ekle $G $baslikNot $icerik
            $olay = 'kullanıcı onayladı; sıradaki aşama başladı'; if (-not $onay) { $olay = 'kullanıcı reddetti; ekip düzeltmeye döndü' }
            Asama-Gec $G $hedef $olay (Bekleyen-Kisalt $Metin 300)
        }
        'yeni_gorev' {
            # Önce iş teslim edilir (teslim kartı + "tamam" kapısı); kapı reddederse yeni iş açılmaz (iş takılır)
            $olay = 'kullanıcı onayladı'; if (-not $onay) { $olay = 'kullanıcı reddetti' }
            Is-Teslim-Et $G $olay (Bekleyen-Kisalt $Metin 300)
            if ($script:TeslimReddedildi) { return }
            # Çift iş: aynı önceki işe bağlı bitmemiş bir iş zaten yürüyorsa yenisi açılmaz, karar o işe bağlanır
            $mevcut = Bekleyen-Acik-Devam-Bul $G $Ne
            if ($mevcut) {
                $yid = [string]$mevcut.id; $yno = Bekleyen-No $yid
                $ne2 = 'onayladı'; if (-not $onay) { $ne2 = 'reddetti' }
                $not = "Kullanıcı #$no kartını $ne2. Bu iş zaten yürüdüğü için yeni iş açılmadı; karar bu işe eklendi.`n`n$([string]$Ne.metin)"
                if ($Metin) { $not += "`n`nKullanıcının notu:`n`n$Metin" }
                Bekleyen-Gorev-Md-Ekle (Gorev-Klasoru $yid) $Secim $not $Kaynak (Get-Date)
                $sonOlay = "onay var olan #$yno işine bağlandı (yeni iş açılmadı)"
                if (-not $onay) { $sonOlay = "ret var olan #$yno işine bağlandı (yeni iş açılmadı)" }
                Gunluk "Görev $($G.id): $sonOlay"
            } else {
                $tam = [string]$Ne.metin
                if ($Metin) { $tam += "`n`n## Kullanıcının notu`n`n$Metin" }
                $yid = Bekleyen-Devam-Gorevi-Ac ([string]$Ne.baslik) $tam ([string]$Ne.proje) $no
                $yno = Bekleyen-No $yid
                $sonOlay = "devam işi #$yno açıldı"; if (-not $onay) { $sonOlay = "düzeltme işi #$yno açıldı" }
            }
            Ayarla $G 'devam_gorevi' $yid
            Gecmis-Ekle $G $sonOlay
            # #0360: an approved delivery is merged by the main loop (birlestir.ps1 > InvokeAutoMerge); a rejected one is not
            $autoMerge = ($Secim -eq 'onayla' -and $script:SetAutoMergeWaiting)
            if ($autoMerge) { [void](& $script:SetAutoMergeWaiting $G) }
            foreach ($b in @($Ne.bagli | Where-Object { $_ })) {
                $bg = Bekleyen-Gorev-Oku ([string]$b)
                if (-not $bg -or [string]$bg.asama -ne 'onay_bekliyor') { continue }
                Ayarla $bg 'devam_gorevi' $yid
                Ayarla $bg 'onay_karti_gorev' ''
                Is-Teslim-Et $bg "$olay; $sonOlay (#$no kartında)"
                if ($autoMerge -and -not $script:TeslimReddedildi) { [void](& $script:SetAutoMergeWaiting $bg) }
                Gorev-Kaydet $bg
            }
        }
        'canliya_al' {
            Ayarla $G 'canliya_al_onaylandi' $true
            Asama-Gec $G 'canliya_al' 'kullanıcı canlıya almayı onayladı'
        }
        'canliya_vazgec' {
            if ($G.canliya_alim) { Ayarla $G.canliya_alim 'durum' 'vazgecildi' }
            Is-Teslim-Et $G 'kullanıcı canlıya almadı' (Bekleyen-Kisalt $Metin 300)
        }
        default { throw "Kartın sonrası tanımsız ($([string]$Ne.tur))" }
    }
}
# Tek bir kart yanıtını uygular (Kart-Yanitlarini-Isle çağırır; $G'yi kaydetmez)
function Kart-Yaniti-Uygula($G, [string]$Gk, [string]$KartId, $Y) {
    $secim = [string]$Y.secim; $metin = [string]$Y.metin; $kaynak = [string]$Y.kaynak
    $kart = Bekleyen-Gorev-Karti $G $Gk
    if (-not $kart -or [string]$kart.kart_id -ne $KartId) {
        Gecmis-Ekle $G 'kart yanıtı kayda geçti' "Kart $KartId artık geçerli değildi (iş başka yoldan sürmüş); yanıt yalnız kayda geçti."
        return
    }
    $etiketler = @{ onayla = 'onayladı'; reddet = 'reddetti'; yanit = 'yanıtladı'; kapat = 'kapattı' }
    $etiket = [string]$etiketler[$secim]
    Gecmis-Ekle $G "kullanıcı karttan $etiket" ("{0}: {1}" -f $kaynak, (Bekleyen-Kisalt $metin 300))
    # #0375: card of a stopped programme. Before "kapat" and "tamam" below: the answer changes neither the job's stage nor its deployment;
    # program-advance.ps1 reads it on the same loop turn
    if (& $script:TestProgramStopCard $G) {
        $programState = 'answered'; if ($secim -eq 'kapat') { $programState = 'closed' }
        Ayarla $G.programStop 'state' $programState
        Ayarla $G.programStop 'answer' $secim
        Gunluk "Task $($G.id): programme card answered ($secim)"
        return
    }
    if ($secim -eq 'kapat') { Bekleyen-Kapat $G $metin $kaynak; return }
    $asama = [string]$G.asama
    if ($asama -eq 'bekliyor_kullanici') {
        # ekip.ps1 > Bekleyenleri-Kontrol'ün gorev.md yolu ile aynı hedef
        $hedef = 'plan'
        if ($G.soru_donus_asama -and ($AktifAsamalar -contains [string]$G.soru_donus_asama)) {
            $hedef = [string]$G.soru_donus_asama
            Ayarla $G 'soru_donus_asama' ''
            if ($hedef -ne 'analiz') { Yardim-Sonucu-Ekle $G 'Kullanıcının yanıtı' $metin }
        }
        $G.asama = $hedef; $G.deneme = 0
        Gunluk "Görev $($G.id): kullanıcı karttan yanıt verdi, '$hedef' aşamasından sürecek"
        return
    }
    if ($asama -eq 'takildi') {
        $not = ''; if ($secim -eq 'yanit') { $not = $metin }
        Gorev-Surdur $G $not 'kullanıcı' 'Kullanıcının notu'
        Gunluk "Görev $($G.id): kullanıcı karttan devam ettirdi ($($G.asama))"
        return
    }
    if ($asama -eq 'tamam') {
        # Eski kayıt: otomatik kapalıyken canlıya alma bekleyen iş
        if ($secim -eq 'onayla') { Bekleyen-Sonrasi-Uygula $G ([pscustomobject]@{ tur = 'canliya_al' }) $secim $metin $kaynak }
        else { Bekleyen-Sonrasi-Uygula $G ([pscustomobject]@{ tur = 'canliya_vazgec' }) $secim $metin $kaynak }
        return
    }
    if ($asama -eq 'onay_bekliyor') {
        $k = $G.kart
        if (-not $k) {
            # Kartı olmayan onay bekleyen iş (türetilmiş soru kartı): not ekibe gider, iş yeniden planlanır
            $icerik = $metin; if (-not $icerik) { $icerik = 'Kullanıcı devam etmesini istedi.' }
            Yardim-Sonucu-Ekle $G 'Kullanıcının notu' $icerik
            Asama-Gec $G 'plan' 'kullanıcı yanıtladı; ekip işi yeniden ele alıyor' (Bekleyen-Kisalt $metin 300)
            return
        }
        $ne = $k.onay_sonrasi
        if ($secim -eq 'reddet') { $ne = $k.red_sonrasi; if (-not $ne) { $ne = [pscustomobject]@{ tur = 'asama'; asama = 'plan' } } }
        if (-not $ne) { throw 'Onaydan sonra ne yapılacağı kartta yazılı değil' }
        if ($secim -eq 'onayla' -and @(@($k.adimlar) | Where-Object { $_ }).Count) { $ne = Bekleyen-Adimli-Sonrasi $G $k $Y.adimlar $ne }
        # Kart sonuç uygulanmadan kapanır: teslim kartının "Senden beklenen" bölümü yanıtlanmış kartı göstermesin
        Ayarla $G 'kart' $null
        Bekleyen-Sonrasi-Uygula $G $ne $secim $metin $kaynak
        Gunluk "Görev $($G.id): kullanıcı onay kartını $etiket ($($G.asama))"
    }
}
# Döngü: işlenmemiş kart yanıtlarını uygular. Uygulama hata verirse iş "Devam edemedi: ..." ile takılır, "tamam" yazılmaz.
function Kart-Yanitlarini-Isle {
    foreach ($g in @(Gorevleri-Listele)) {
        $gk = Gorev-Klasoru $g.id
        # Most jobs have no answer file, and Get-ChildItem for every job took over a second per turn: ask the file system first
        $varMi = $false; try { $varMi = [IO.Directory]::GetFiles($gk, 'kart-*.yanit.json').Length -gt 0 } catch { $varMi = $false }
        if (-not $varMi) { continue }
        $dosyalar = @(Get-ChildItem -LiteralPath $gk -Filter 'kart-*.yanit.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
        if (-not $dosyalar.Count) { continue }
        $taze = $false
        $islenen = @(@($g.kart_yanitlari) | Where-Object { $_ } | ForEach-Object { [string]$_ })
        foreach ($f in $dosyalar) {
            if ($f.Name -notmatch '^kart-(\d{4}-k\d{1,16})\.yanit\.json$') { continue }
            $kid = $Matches[1]
            if ($islenen -contains $kid) { continue }
            if (Gorev-Kilitli-mi $g.id) { break }   # iş şu an başka bir süreçte; sonraki turda
            $y = Json-Oku $f.FullName
            if (-not $y) { continue }
            if (-not $taze) {
                # The list hands out a closed job as a shared object; the answer changes the record, so take it fresh from the disk
                $disk = Gorev-Diskten ([string]$g.id)
                if (-not $disk) { break }
                $g = $disk; $taze = $true
                $islenen = @(@($g.kart_yanitlari) | Where-Object { $_ } | ForEach-Object { [string]$_ })
                if ($islenen -contains $kid) { continue }
            }
            $islenen += $kid
            Ayarla $g 'kart_yanitlari' @($islenen)
            try { Kart-Yaniti-Uygula $g $gk $kid $y }
            catch {
                $h = Bekleyen-Kisalt $_.Exception.Message 200
                Gunluk "Görev $($g.id): kart yanıtı uygulanamadı: $h" 'UYARI'
                Takildi $g "Devam edemedi: $h"
            }
            Gorev-Kaydet $g
        }
    }
}
# Bir kez (yalnız ana kat): "tamam" görünüp özetinde onay beklediği yazan eski işler onay_bekliyor'a alınır ve kart açılır.
# Birleşik işler tek kart olur (BekleyenBirlesik). Yapıldığı durum\bekleyen-gecisi.json ile işaretlenir. İşaret tek koruma değildir:
# iptal edilmiş, kapatılmış, yerine yeni iş açılmış ya da programda geçilmiş işler hiçbir geçişte karta dönmez (Bekleyen-Karta-Donmez).
function Bekleyen-Gecisi {
    if ($KatKimligi -ne 'ana') { return }
    $isaret = Join-Path $YolDurum 'bekleyen-gecisi.json'
    if (Test-Path -LiteralPath $isaret) { return }
    $liste = @(Gorevleri-Listele)
    $devamH = Bekleyen-Devam-Haritasi $liste
    $noIle = @{}
    foreach ($g in $liste) { $n = Bekleyen-No ([string]$g.id); if ($n -and -not $noIle.ContainsKey($n)) { $noIle[$n] = $g } }
    $aday = @{}
    foreach ($g in $liste) {
        if ([string]$g.asama -ne 'tamam' -or $g.onay_gecisi) { continue }
        if (Bekleyen-Karta-Donmez $g $devamH) { continue }
        # "onayın bekleniyor", "onayınızı bekliyor"; "onayı beklemeden" gibi olumsuzlar sayılmaz
        if ([regex]::IsMatch([string]$g.ozet, 'onay\w*\s+bekl(?!emeden|enmeden|emeksizin)', 'IgnoreCase')) { $aday[(Bekleyen-No ([string]$g.id))] = $g }
    }
    $yapilan = @()
    $sonra = 'Kart listede kalır, iş beklemeye devam eder.'
    foreach ($ana in @($BekleyenBirlesik.Keys)) {
        $tanim = $BekleyenBirlesik[$ana]
        $grup = @($ana) + @($tanim.uyeler)
        if (-not @($grup | Where-Object { $aday.ContainsKey($_) }).Count) { continue }
        $ag = $noIle[$ana]
        if (-not $ag -or [string]$ag.asama -ne 'tamam' -or (Bekleyen-Karta-Donmez $ag $devamH)) { continue }
        $uyeler = @(@($tanim.uyeler) | Where-Object { $noIle.ContainsKey($_) -and [string]$noIle[$_].asama -eq 'tamam' -and -not (Bekleyen-Karta-Donmez $noIle[$_] $devamH) })
        $pg = $noIle[[string]$tanim.proje_gorevi]; $proje = ''; if ($pg) { $proje = [string]$pg.proje }
        if (-not $proje) { $proje = [string]$ag.proje }
        $onceki = @()
        foreach ($n in (@($uyeler) + @($ana))) {
            $x = $noIle[$n]; $yer = @()
            if ([string]$x.dal) { $yer += "dal $($x.dal)" }
            if ([string]$x.commit) { $yer += "commit $($x.commit)" }
            $yer += "kayıt gorevler\$($x.id)"
            $onceki += "- #$n $($x.baslik) ($($yer -join ', '))"
        }
        $metin = "Kullanıcı tasarımı onayladı. Önceki işler (en güncel tasarım #$ana):`n`n" + ($onceki -join "`n") + "`n`nOnaylanan tasarıma göre sıradaki aşamayı uygula: $($tanim.devam_baslik)."
        $onayS = [pscustomobject][ordered]@{ tur = 'yeni_gorev'; baslik = [string]$tanim.devam_baslik; metin = $metin; proje = $proje; bagli = @($uyeler) }
        $redS = [pscustomobject][ordered]@{ tur = 'yeni_gorev'; baslik = (Bekleyen-Kisalt ('Tasarım düzeltmesi: ' + [string]$ag.baslik) 110)
            metin = "Kullanıcı tasarımı onaylamadı. Önceki işler:`n`n" + ($onceki -join "`n") + "`n`nKullanıcının notuna göre tasarımı düzelt ve yeniden onaya sun."; proje = $proje; bagli = @($uyeler) }
        $bagliMetni = ''; if ($uyeler.Count) { $bagliMetni = ' #' + ($uyeler -join ', #') + " ve #$ana aynı iş; en güncel hali #$ana." }
        $kart = Bekleyen-Kart-Kur $ag 'tasarim_onayi' 'Tasarımı onaylıyor musun?' ('Tasarım hazır; geliştirmeye geçmek için onayın gerekiyor.' + $bagliMetni) `
            ([ordered]@{ onayla = "Geliştirme kendiliğinden başlar: $($tanim.devam_baslik)."; reddet = 'Ekip notunla tasarımı düzeltir.'; kapat = $BekleyenKapatMetni; sonra = $sonra }) @('onayla', 'reddet', 'kapat', 'sonra') $onayS $redS $ana
        Ayarla $ag 'onay_gecisi' $true
        Asama-Gec $ag 'onay_bekliyor' 'Bekleyenler kutusuna alındı: onayın bekleniyordu' $kart.kart_id
        Gorev-Kaydet $ag
        $yapilan += $ana
        foreach ($u in $uyeler) {
            $ug = $noIle[$u]
            Ayarla $ug 'onay_gecisi' $true
            Ayarla $ug 'onay_karti_gorev' $ana
            Asama-Gec $ug 'onay_bekliyor' "Bekleyenler kutusuna alındı: onay #$ana kartında"
            Gorev-Kaydet $ug
            $yapilan += $u
        }
    }
    foreach ($n in @($aday.Keys | Sort-Object)) {
        if ($yapilan -contains $n) { continue }
        $g = $aday[$n]
        $tur = 'onay'; $ne = 'Sıradaki aşamaya geçilsin mi?'
        if ([string]$g.ozet -match '(?i)tasar') { $tur = 'tasarim_onayi'; $ne = 'Tasarımı onaylıyor musun?' }
        $devam = Bekleyen-Devam-Tanimi $g ('Önceki işin özeti: ' + [string]$g.ozet + "`n`nOnaylanan haliyle sıradaki aşamayı uygula.")
        $kart = Bekleyen-Kart-Kur $g $tur $ne ('Ekip işi bitirdi; sıradaki aşama için onayın gerekiyor. ' + (Bekleyen-Kisalt ([string]$g.ozet) 200)) `
            ([ordered]@{ onayla = 'Sıradaki aşama kendiliğinden başlar.'; reddet = 'Ekip notunla işi düzeltir.'; kapat = $BekleyenKapatMetni; sonra = $sonra }) @('onayla', 'reddet', 'kapat', 'sonra') $devam.onay $devam.red
        Ayarla $g 'onay_gecisi' $true
        Asama-Gec $g 'onay_bekliyor' 'Bekleyenler kutusuna alındı: onayın bekleniyordu' $kart.kart_id
        Gorev-Kaydet $g
        $yapilan += $n
    }
    Json-Yaz ([pscustomobject][ordered]@{ zaman = (Simdi); gorevler = @($yapilan) }) $isaret
    if ($yapilan.Count) { Gunluk "Bekleyenler geçişi: $($yapilan.Count) iş onay bekliyor durumuna alındı ($($yapilan -join ', '))" }
}
