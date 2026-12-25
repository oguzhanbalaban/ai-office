<#
birlestir.ps1 - Birleştir (#0142, B2): kabul edilmiş bir işin dalını yereldeki main'e yalnız testler geçerse alır.

  Sıra (Is-Birlestir):
    a) uygunluk: iş "tamam", dalı var, kapatılmamış / iptal edilmemiş, ofisin kendi işi değil (o canlıya alınırken birleşir),
       dal adı güvenli; daha önce birleşmemiş ve şu an başka bir Birleştir sürmüyor
    b) dal yoksa "dal_yok", c) dal zaten main'in içindeyse "zaten_birlesik" (ikisinde de hiçbir yan etki yok)
    d) birleşik hal main'e DOKUNMADAN geçici bir worktree'de (%TEMP%\ai-ekip-birlestir-<no>-<rastgele>) denenir;
       çakışma varsa merge --abort, sonuç "reddedildi" + çakışan dosyalar
    e) doğrulama komutları (projeler.json > dogrulama + görevin dogrulama alanı; istekten komut alınmaz) geçici worktree'de koşar;
       çıkış kodu 0, sayılan test > 0 ve kalan = 0 değilse "reddedildi" (0 test koşması geçti sayılmaz)
    f) main hâlâ denemenin tabanındaysa ilerletilir: main bir çalışma ağacında açıksa o ağaç temiz olmalı ve orada merge --ff-only,
       açık değilse update-ref (atomik karşılaştırmalı)
    g) geçici worktree her durumda kaldırılır, h) sonuç görev kaydına (durum.json > birlestirme) ve geçmişe yazılır
  Push / fetch / remote / pull hiçbir koşulda çalışmaz (Birlestir-Git bu argümanlarda durur). Aynı depoda aynı anda tek Birleştir
  çalışır (depo başına adlandırılmış mutex).

  Komut: durum.ps1 -Birlestir <no>   (panel: POST /api/birlestir arka planda bunu başlatır; sonuç GET /api/gorev > birlestir.son)

  Automatic merge (#0360, end of this file): an accepted software job of another project is marked (durum.json > autoMerge.state =
  waiting) and the main loop merges it through the same Is-Birlestir, then sends the one completion message. On by default; off with
  ayarlar.json > birlestir.otomatik = false or, per project, projeler.json > otomatik_birlestir = false.

  Bu dosyayı hem motor (ekip.ps1 -> durum.ps1) hem panel sunucusu (ofis\ofis.ps1) dot-source eder. "Ortak" işlevler yalnız
  Json-Oku ve $Kok'a dayanır, git çağırmaz; "motor" işlevleri ortak.ps1 / ekip.ps1 işlevlerini kullanır.
  Üst düzeyde yalnız işlev ve $script: tanımı vardır.
#>

$script:BirlestirYasakArglar = @('push', 'fetch', 'pull', 'remote', 'ls-remote', 'clone', 'send-pack', 'fetch-pack')
$script:BirlestirBitti = @('birlestirildi', 'zaten_birlesik')

# ---------------------------------------------------------------- ortak (panel + motor; git çağırmaz)
# Is a switch value an explicit "off"? Missing / unknown values are not (the default stays on); the text "false" counts as off.
$script:TestSwitchOff = {
    param($Value)
    if ($null -eq $Value) { return $false }
    if ($Value -is [bool]) { return (-not $Value) }
    return (@('false', '0', 'no', 'off', 'hayır', 'hayir') -contains ([string]$Value).Trim().ToLowerInvariant())
}
function Birlestir-Ayari($AyarNesnesi = $null) {
    $s = [ordered]@{ zaman_asimi_dk = 20; otomatik = $true }
    $a = $AyarNesnesi
    if (-not $a) { try { $a = $script:Ayar } catch {} }
    try {
        if ($a -and $a.birlestir) { foreach ($p in $a.birlestir.PSObject.Properties) { if ($s.Contains($p.Name) -and $null -ne $p.Value) { $s[$p.Name] = $p.Value } } }
    } catch {}
    $dk = 20; try { $dk = [int]$s.zaman_asimi_dk } catch {}
    if ($dk -lt 1) { $dk = 20 }
    $s.zaman_asimi_dk = $dk
    $s.otomatik = -not (& $script:TestSwitchOff $s.otomatik)
    return [pscustomobject]$s
}
function Birlestir-Alan($Nesne, [string]$Ad) {
    if ($null -eq $Nesne) { return $null }
    $p = $Nesne.PSObject.Properties[$Ad]
    if ($p) { return $p.Value }
    return $null
}
# Git başvuru adı olarak güvenli mi: seçenek gibi başlamaz, '..' ve boşluk içermez
function Birlestir-Dal-Gecerli-mi([string]$Dal) {
    if (-not $Dal -or $Dal.Length -gt 200) { return $false }
    if ($Dal -notmatch '^[A-Za-z0-9._/-]+$') { return $false }
    if ($Dal.StartsWith('-') -or $Dal.StartsWith('/') -or $Dal.EndsWith('/') -or $Dal.EndsWith('.') -or $Dal.EndsWith('.lock')) { return $false }
    if ($Dal.Contains('..') -or $Dal.Contains('//')) { return $false }
    return $true
}
function Birlestir-Proje($G) {
    $ad = [string](Birlestir-Alan $G 'proje')
    if (-not $ad) { return $null }
    try {
        $pj = Read-RecordView (Join-Path $Kok 'projeler.json') 'project'
        foreach ($x in @($pj.projeler)) { if ($x -and [string]$x.ad -eq $ad) { return $x } }
    } catch {}
    return $null
}
# Ana dal: projeler.json > temel_dal (güvenliyse), yoksa main
function Birlestir-Ana-Dal($G) {
    $p = Birlestir-Proje $G
    $d = ''; if ($p) { $d = [string](Birlestir-Alan $p 'temel_dal') }
    if ($d -and (Birlestir-Dal-Gecerli-mi $d)) { return $d }
    return 'main'
}
# Ofisin kendi işi: canlıya alınırken aynanın main'ine zaten birleşir (kendini.ps1); Birleştir bu işlerde çalışmaz
function Birlestir-Kendi-Isi-mi($G) {
    $p = Birlestir-Proje $G
    return [bool]($p -and (Birlestir-Alan $p 'kendi') -eq $true)
}
# Son "deneniyor" işareti hâlâ geçerli mi (süreç ölmüşse bütçe + 10 dk sonra eskimiş sayılır)
function Birlestir-Suruyor-mu($G, $AyarNesnesi = $null) {
    $b = Birlestir-Alan $G 'birlestirme'
    if (-not $b -or [string](Birlestir-Alan $b 'durum') -ne 'deneniyor') { return $false }
    $dk = (Birlestir-Ayari $AyarNesnesi).zaman_asimi_dk + 10
    try { return (((Get-Date) - [datetime][string](Birlestir-Alan $b 'zaman')).TotalMinutes -lt $dk) } catch { return $false }
}
# Düğme görünür mü. Döner: @{ uygun; neden } (neden: uygun değilse sade Türkçe açıklama)
function Birlestir-Uygun($G, $AyarNesnesi = $null) {
    $sonuc = { param($u, $n) [pscustomobject]@{ uygun = [bool]$u; neden = [string]$n } }
    if (-not $G) { return (& $sonuc $false 'İş bulunamadı.') }
    $asama = [string](Birlestir-Alan $G 'asama')
    if ($asama -eq 'iptal') { return (& $sonuc $false 'İş iptal edilmiş.') }
    if (Birlestir-Alan $G 'kapatildi') { return (& $sonuc $false 'İş kapatılmış (artık gerekmiyor).') }
    if ($asama -ne 'tamam') { return (& $sonuc $false 'İş henüz kabul edilip bitmedi.') }
    $dal = [string](Birlestir-Alan $G 'dal')
    if (-not $dal) { return (& $sonuc $false 'Bu işin git dalı yok.') }
    if (-not (Birlestir-Dal-Gecerli-mi $dal)) { return (& $sonuc $false 'Dal adı geçersiz; Birleştir çalışmaz.') }
    if (Birlestir-Kendi-Isi-mi $G) { return (& $sonuc $false 'Ofisin kendi işleri canlıya alınırken main''e birleşir.') }
    $b = Birlestir-Alan $G 'birlestirme'
    if ($b -and $BirlestirBitti -contains [string](Birlestir-Alan $b 'durum')) { return (& $sonuc $false 'Dal zaten main''e birleşti.') }
    if (Birlestir-Suruyor-mu $G $AyarNesnesi) { return (& $sonuc $false 'Birleştir şu an deneniyor.') }
    return (& $sonuc $true '')
}
# Son Birleştir sonucu (görev kaydından) ya da $null
function Birlestir-Son($G) {
    $b = Birlestir-Alan $G 'birlestirme'
    if (-not $b) { return $null }
    $toplam = 0; $gecen = 0
    try { $gecen = [int](Birlestir-Alan $b 'gecen') } catch {}
    try { $toplam = [int](Birlestir-Alan $b 'toplam') } catch {}
    return [ordered]@{
        durum = [string](Birlestir-Alan $b 'durum'); neden = [string](Birlestir-Alan $b 'neden'); main_commit = [string](Birlestir-Alan $b 'main_commit')
        gecen = $gecen; toplam = $toplam; cakisan = @(@(Birlestir-Alan $b 'cakisan') | Where-Object { $_ } | ForEach-Object { [string]$_ })
        zaman = [string](Birlestir-Alan $b 'zaman')
    }
}
# GET /api/gorev > birlestir alanı
function Birlestir-Panel-Bilgisi($G, $AyarNesnesi = $null) {
    $u = Birlestir-Uygun $G $AyarNesnesi
    return [ordered]@{ uygun = $u.uygun; neden = $u.neden; son = (Birlestir-Son $G) }
}
# Test çıktısından geçen / toplam. Tanınan biçimler (son eşleşme geçerli):
#   "Sonuç: 40/40 denetim geçti" / "3/3 gecti" / "5/5 passed"  ·  Jest "Tests: 1 failed, 4 passed, 5 total"
#   pytest "5 passed, 1 failed, 2 errors"  ·  satır satır "[GEÇTİ]" / "[KALDI]"
# Döner: @{ okundu; gecen; toplam }
function Birlestir-Test-Say([string]$Metin) {
    $t = [string]$Metin
    $sonuc = { param($o, $g, $tp) [pscustomobject]@{ okundu = [bool]$o; gecen = [int]$g; toplam = [int]$tp } }
    # Kültürden bağımsız büyük / küçük harf (Türkçe kültürde "I" -> "ı" olur); i harfleri açıkça [iıİI] ile yazıldı
    $se = [Text.RegularExpressions.RegexOptions]'IgnoreCase, CultureInvariant, Multiline'
    $m = [regex]::Matches($t, '(\d+)\s*/\s*(\d+)\s+(?:denet[iıİI]m\s+|test\s+|testler\s+)?(?:ge[cç]t[iıİI]|passed)', $se)
    if ($m.Count) { $x = $m[$m.Count - 1]; return (& $sonuc $true ([int]$x.Groups[1].Value) ([int]$x.Groups[2].Value)) }
    $j = [regex]::Matches($t, '^\s*Tests:\s+(.*?\d+\s+total)', $se)
    if ($j.Count) {
        $s = $j[$j.Count - 1].Groups[1].Value
        $tp = [int]([regex]::Match($s, '(\d+)\s+total', $se).Groups[1].Value)
        $g = 0; $gm = [regex]::Match($s, '(\d+)\s+passed', $se); if ($gm.Success) { $g = [int]$gm.Groups[1].Value }
        return (& $sonuc $true $g $tp)
    }
    $p = [regex]::Matches($t, '\b(\d+)\s+passed\b', $se)
    if ($p.Count) {
        $g = [int]$p[$p.Count - 1].Groups[1].Value
        $f = 0; $fm = [regex]::Matches($t, '\b(\d+)\s+fa[iıİI]led\b', $se); if ($fm.Count) { $f = [int]$fm[$fm.Count - 1].Groups[1].Value }
        $e = 0; $em = [regex]::Matches($t, '\b(\d+)\s+errors?\b', $se); if ($em.Count) { $e = [int]$em[$em.Count - 1].Groups[1].Value }
        return (& $sonuc $true $g ($g + $f + $e))
    }
    $ge = [regex]::Matches($t, '\[(GEÇTİ|GECTI|GEÇTI)\]').Count
    $ka = [regex]::Matches($t, '\[KALDI\]').Count
    if ($ge + $ka -gt 0) { return (& $sonuc $true $ge ($ge + $ka)) }
    return (& $sonuc $false 0 0)
}

# ---------------------------------------------------------------- motor (durum.ps1 -Birlestir; ortak.ps1 / ekip.ps1 işlevleri)
# Bütün git çağrıları buradan: uzak depoya giden komutlar hiçbir koşulda çalışmaz
function Birlestir-Git([string]$Klasor, [string[]]$Arg, [switch]$Sessiz) {
    foreach ($a in @($Arg)) {
        if ($BirlestirYasakArglar -contains ([string]$a).Trim().ToLowerInvariant()) { throw "Birleştir uzak depoya giden git komutu çalıştırmaz: $a" }
    }
    return (Git-Calistir $Klasor $Arg -Sessiz:$Sessiz)
}
# Dalın açık olduğu çalışma ağacının yolu (yoksa '')
function Birlestir-Dal-Agaci([string]$Depo, [string]$Dal) {
    $o = Birlestir-Git $Depo @('worktree', 'list', '--porcelain') -Sessiz
    $yol = ''
    foreach ($s in (([string]$o) -split "`r?`n")) {
        if ($s -match '^worktree (.+)$') { $yol = $Matches[1].Trim(); continue }
        if ($s.Trim() -eq "branch refs/heads/$Dal" -and $yol) { return ($yol -replace '/', '\') }
    }
    return ''
}
function Birlestir-Kilit-Adi([string]$Depo) {
    $tam = $Depo
    try { $tam = [IO.Path]::GetFullPath($Depo) } catch {}
    $b = [Text.Encoding]::UTF8.GetBytes($tam.TrimEnd('\').ToLowerInvariant())
    $h = (New-Object Security.Cryptography.SHA1Managed).ComputeHash($b)
    return 'Local\AIEkipBirlestir_' + ([BitConverter]::ToString($h) -replace '-', '').Substring(0, 16)
}
function Birlestir-Sonuc-Yeni([string]$Durum, [string]$Neden, [string]$MainCommit = '', [int]$Gecen = 0, [int]$Toplam = 0, $Cakisan = @(), [string]$TestCikti = '') {
    return [pscustomobject][ordered]@{ durum = $Durum; neden = $Neden; main_commit = $MainCommit; gecen = $Gecen; toplam = $Toplam
        cakisan = @(@($Cakisan) | Where-Object { $_ } | ForEach-Object { [string]$_ }); zaman = (Simdi); test_cikti = $TestCikti }
}
$script:BirlestirOlaylari = @{ birlestirildi = 'Birleştir: main''e birleştirildi'; reddedildi = 'Birleştir: reddedildi'; zaten_birlesik = 'Birleştir: dal zaten birleşik'
    dal_yok = 'Birleştir: dal yok'; deneniyor = 'Birleştir: deneniyor' }
# Sonucu görevin diskteki güncel kaydına yazar (deneme sürerken kayıt başka yerden değişmiş olabilir)
function Birlestir-Kaydet($G, $S) {
    $d = $null
    try { $d = Gorev-Diskten ([string]$G.id) } catch {}
    if (-not $d) { $d = $G }
    $k = [pscustomobject][ordered]@{ durum = [string]$S.durum; neden = [string]$S.neden; main_commit = [string]$S.main_commit; gecen = [int]$S.gecen
        toplam = [int]$S.toplam; cakisan = @($S.cakisan); zaman = [string]$S.zaman }
    Ayarla $d 'birlestirme' $k
    $olay = [string]$BirlestirOlaylari[[string]$S.durum]; if (-not $olay) { $olay = "Birleştir: $($S.durum)" }
    $ayr = [string]$S.neden; if ($S.main_commit) { $ayr = "$ayr (main $([string]$S.main_commit))" }
    Gecmis-Ekle $d $olay $ayr
    Gorev-Kaydet $d
    if (-not [object]::ReferenceEquals($d, $G)) { Ayarla $G 'birlestirme' $k }
    Gunluk "Görev $($G.id): $olay. $(Kisalt $ayr 200)"
}
function Birlestir-Kisa([string]$Sha) { if ($Sha.Length -gt 8) { return $Sha.Substring(0, 8) }; return $Sha }

# Kabul edilmiş işin dalını main'e alır. Döner: Birlestir-Sonuc-Yeni nesnesi (durum: birlestirildi | reddedildi | zaten_birlesik |
# dal_yok | uygun_degil | mesgul). uygun_degil ve mesgul kayda yazılmaz (hiçbir şey denenmedi); öbürleri yazılır.
function Is-Birlestir($G) {
    $u = Birlestir-Uygun $G
    if (-not $u.uygun) { return (Birlestir-Sonuc-Yeni 'uygun_degil' $u.neden) }
    $no = (([string]$G.id) -replace '^(\d{4}).*$', '$1')
    $dal = [string]$G.dal
    $ana = Birlestir-Ana-Dal $G
    $depo = [string]$G.klasor
    if (-not $depo -or -not (Test-Path -LiteralPath $depo)) {
        $s = Birlestir-Sonuc-Yeni 'reddedildi' "Proje klasörü bulunamadı: $depo"; Birlestir-Kaydet $G $s; return $s
    }
    Birlestir-Git $depo @('rev-parse', '--git-dir') -Sessiz | Out-Null
    if ($script:GitKod -ne 0) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "Proje klasörü bir git deposu değil: $depo"; Birlestir-Kaydet $G $s; return $s }

    $mx = New-Object Threading.Mutex($false, (Birlestir-Kilit-Adi $depo))
    $alindi = $false
    try { $alindi = $mx.WaitOne(0) } catch [Threading.AbandonedMutexException] { $alindi = $true }
    if (-not $alindi) { $mx.Dispose(); return (Birlestir-Sonuc-Yeni 'mesgul' 'Bu depoda başka bir Birleştir sürüyor; biraz sonra yeniden dene.') }
    try {
        Birlestir-Git $depo @('worktree', 'prune') -Sessiz | Out-Null
        # b) dal yok
        Birlestir-Git $depo @('rev-parse', '--verify', '--quiet', "refs/heads/$dal") -Sessiz | Out-Null
        if ($script:GitKod -ne 0) { $s = Birlestir-Sonuc-Yeni 'dal_yok' "Dal ($dal) artık yok; birleştirilecek bir şey kalmadı."; Birlestir-Kaydet $G $s; return $s }
        $taban = Birlestir-Git $depo @('rev-parse', '--verify', '--quiet', "refs/heads/$ana") -Sessiz
        if ($script:GitKod -ne 0 -or -not $taban) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "Ana dal ($ana) bu depoda yok; main değişmedi."; Birlestir-Kaydet $G $s; return $s }
        $taban = ([string]$taban).Trim()
        # c) zaten birleşik
        Birlestir-Git $depo @('merge-base', '--is-ancestor', "refs/heads/$dal", "refs/heads/$ana") -Sessiz | Out-Null
        if ($script:GitKod -eq 0) {
            $s = Birlestir-Sonuc-Yeni 'zaten_birlesik' "Dal ($dal) zaten $ana'e birleştirilmiş; yapılacak bir şey yok." $taban
            Birlestir-Kaydet $G $s; return $s
        }
        # Ana dal açık bir ağaçta kirliyse boşuna test koşturma
        $acik = Birlestir-Dal-Agaci $depo $ana
        if ($acik -and (Test-Path -LiteralPath $acik)) {
            $kirli = Birlestir-Git $acik @('status', '--porcelain', '--untracked-files=no') -Sessiz
            if ($kirli) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "Ana klasörde ($acik) kaydedilmemiş değişiklik var; $ana değişmedi. Önce o değişiklikleri kaydet ya da geri al."; Birlestir-Kaydet $G $s; return $s }
        }
        Birlestir-Kaydet $G (Birlestir-Sonuc-Yeni 'deneniyor' "Birleşik hal geçici klasörde deneniyor ($dal -> $ana)." $taban)

        # d) geçici deneme
        $tmp = Join-Path $env:TEMP ('ai-ekip-birlestir-{0}-{1}' -f $no, [guid]::NewGuid().ToString('N').Substring(0, 8))
        try {
            Birlestir-Git $depo @('worktree', 'add', '--detach', $tmp, $taban) -Sessiz | Out-Null
            if ($script:GitKod -ne 0) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "Geçici deneme klasörü açılamadı; $ana değişmedi."; Birlestir-Kaydet $G $s; return $s }
            $kimlik = @()
            $eposta = Birlestir-Git $tmp @('config', 'user.email') -Sessiz
            if (-not $eposta) { $kimlik = @('-c', 'user.name=AI Office', '-c', 'user.email=ai-office@localhost') }
            $mesaj = (Kisalt ("Merge: #{0} {1}" -f $no, [string]$G.baslik) 72).Replace('"', "'")
            $mc = Birlestir-Git $tmp ($kimlik + @('merge', '--no-ff', '-q', '-m', $mesaj, "refs/heads/$dal")) -Sessiz
            if ($script:GitKod -ne 0) {
                $cak = @(([string](Birlestir-Git $tmp @('diff', '--name-only', '--diff-filter=U') -Sessiz)) -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() })
                Birlestir-Git $tmp @('merge', '--abort') -Sessiz | Out-Null
                if ($cak.Count) { $neden = "Çakışma var; $ana değişmedi. Çakışan dosyalar: " + ((@($cak) | Select-Object -First 20) -join ', ') }
                else { $neden = "Birleştirme yapılamadı; $ana değişmedi. " + (Kisalt ([string]$mc) 300) }
                $s = Birlestir-Sonuc-Yeni 'reddedildi' $neden $taban 0 0 $cak
                Birlestir-Kaydet $G $s; return $s
            }
            $yeni = ([string](Birlestir-Git $tmp @('rev-parse', 'HEAD'))).Trim()

            # e) testler: yalnız kayıttaki komutlar (istekten komut alınmaz)
            $komutlar = @()
            $p = $null; try { $p = Proje-Bul ([string]$G.proje) } catch {}
            if ($p -and $p.dogrulama) { $komutlar += @($p.dogrulama) }
            if ($G.dogrulama) { $komutlar += @($G.dogrulama) }
            $komutlar = @($komutlar | Where-Object { $_ -and ([string]$_).Trim() } | ForEach-Object { ([string]$_).Trim() })
            if (-not $komutlar.Count) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "Test komutu tanımlı değil; 0 test koştu. $ana değişmedi."; Birlestir-Kaydet $G $s; return $s }
            $ck = Join-Path (Gorev-Klasoru ([string]$G.id)) 'birlestir'
            if (-not (Test-Path -LiteralPath $ck)) { New-Item -ItemType Directory -Force $ck | Out-Null }
            $butce = (Birlestir-Ayari).zaman_asimi_dk
            $bas = Get-Date
            $gecen = 0; $toplam = 0; $kalanKomut = @(); $okunamayan = @(); $sonCikti = ''
            $i = 0
            foreach ($k in $komutlar) {
                $i++
                $kalanDk = [int][math]::Ceiling($butce - ((Get-Date) - $bas).TotalMinutes)
                if ($kalanDk -lt 1) { $kalanKomut += "$k (süre doldu, koşmadı)"; continue }
                $cik = Join-Path $ck "test-$i.txt"
                # NoDefaultCurrentDirectoryInExePath tanımlıysa cmd, geçerli klasördeki betiği (ör. "kontrol.cmd")
                # yalın adla bulamaz. Test komutları depo kökünde koştuğu için alt süreçte bu değişken kaldırılır.
                $ndcd = $env:NoDefaultCurrentDirectoryInExePath
                try {
                    if ($null -ne $ndcd) { Remove-Item Env:\NoDefaultCurrentDirectoryInExePath -ErrorAction SilentlyContinue }
                    $sr = Surec-Calistir -Komut $k -Cikti $cik -Klasor $tmp -ZamanAsimiDk $kalanDk -Etiket "birleştir testi $i"
                } finally {
                    if ($null -ne $ndcd) { $env:NoDefaultCurrentDirectoryInExePath = $ndcd }
                }
                $metin = Metin-Oku $cik
                $sonCikti = Son-Satirlar $metin 20
                $say = Birlestir-Test-Say $metin
                if ($say.okundu) { $gecen += $say.gecen; $toplam += $say.toplam } else { $okunamayan += $k }
                if ($sr.zaman_asimi) { $kalanKomut += "$k (zaman aşımı)" }
                elseif ($sr.kod -ne 0) { $kalanKomut += "$k (çıkış kodu $($sr.kod))" }
            }
            $durumMetni = "$gecen/$toplam test geçti"
            if ($kalanKomut.Count -or $toplam -le 0 -or $gecen -lt $toplam) {
                if ($toplam -le 0) { $neden = "Testlerde sayılabilen bir sonuç çıkmadı (0 test koştu); $ana değişmedi." }
                else { $neden = "Testler geçmedi ($durumMetni); $ana değişmedi." }
                if ($kalanKomut.Count) { $neden += ' Başarısız komut: ' + ($kalanKomut -join '; ') }
                # Komut sayılabilen bir şey basmadıysa çıktının sonu nedene eklenir (komut bulunamadı / erişim reddedildi gibi durumlar görünsün)
                if ($okunamayan.Count -and ([string]$sonCikti).Trim()) {
                    $son3 = @(([string]$sonCikti) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 3) -join ' | '
                    $neden += ' Çıktının sonu: ' + (Kisalt $son3 300)
                }
                $s = Birlestir-Sonuc-Yeni 'reddedildi' $neden $taban $gecen $toplam @() $sonCikti
                Birlestir-Kaydet $G $s; return $s
            }

            # f) main'i ilerlet (yalnız hâlâ denemenin tabanındaysa)
            $simdi = ([string](Birlestir-Git $depo @('rev-parse', "refs/heads/$ana"))).Trim()
            if ($simdi -ne $taban) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "$ana deneme sırasında değişti; hiçbir şey yapılmadı. Birleştir'i yeniden dene." $simdi $gecen $toplam; Birlestir-Kaydet $G $s; return $s }
            $acik = Birlestir-Dal-Agaci $depo $ana
            if ($acik -and (Test-Path -LiteralPath $acik)) {
                $kirli = Birlestir-Git $acik @('status', '--porcelain', '--untracked-files=no') -Sessiz
                if ($kirli) { $s = Birlestir-Sonuc-Yeni 'reddedildi' "Ana klasörde ($acik) kaydedilmemiş değişiklik var; $ana değişmedi." $taban $gecen $toplam; Birlestir-Kaydet $G $s; return $s }
                $ff = Birlestir-Git $acik @('merge', '--ff-only', '-q', $yeni) -Sessiz
                if ($script:GitKod -ne 0) { $s = Birlestir-Sonuc-Yeni 'reddedildi' ("$ana ileri alınamadı; değişmedi. " + (Kisalt ([string]$ff) 300)) $taban $gecen $toplam; Birlestir-Kaydet $G $s; return $s }
            } else {
                $ur = Birlestir-Git $depo @('update-ref', "refs/heads/$ana", $yeni, $taban) -Sessiz
                if ($script:GitKod -ne 0) { $s = Birlestir-Sonuc-Yeni 'reddedildi' ("$ana ileri alınamadı; değişmedi. " + (Kisalt ([string]$ur) 300)) $taban $gecen $toplam; Birlestir-Kaydet $G $s; return $s }
            }
            $s = Birlestir-Sonuc-Yeni 'birlestirildi' ("Birleştirildi: $ana artık {0}. Testler: {1}." -f (Birlestir-Kisa $yeni), $durumMetni) $yeni $gecen $toplam
            Birlestir-Kaydet $G $s
            return $s
        } finally {
            # g) geçici worktree her durumda kaldırılır
            try { Birlestir-Git $depo @('worktree', 'remove', '--force', $tmp) -Sessiz | Out-Null } catch {}
            try { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } } catch {}
            try { Birlestir-Git $depo @('worktree', 'prune') -Sessiz | Out-Null } catch {}
        }
    } finally {
        try { $mx.ReleaseMutex() } catch {}
        $mx.Dispose()
    }
}

# ---------------------------------------------------------------- automatic merge (#0360; main loop)
# Script blocks, not functions: the engine opens no new function names (English-transition dictionary). The merge itself is only
# Is-Birlestir above. Lock order: task lock, then the repository mutex inside Is-Birlestir (same as durum.ps1 -Birlestir).
$script:AutoMergeFinal = @('birlestirildi', 'zaten_birlesik', 'reddedildi', 'dal_yok')

# May this job be merged without the user? Any doubt (unreadable projects file, missing approval, error) means no.
$script:TestAutoMergeAllowed = {
    param($G)
    try {
        if (-not $G -or -not (Birlestir-Ayari).otomatik) { return $false }
        if (@('', 'yazilim') -notcontains [string](Birlestir-Alan $G 'tip')) { return $false }
        if (-not [string](Birlestir-Alan $G 'dal') -or -not [string](Birlestir-Alan $G 'commit')) { return $false }
        if (Birlestir-Alan $G 'kapatildi') { return $false }
        $projectFile = Join-Path $Kok 'projeler.json'
        if ((Test-Path -LiteralPath $projectFile) -and -not (Read-RecordView $projectFile 'project')) { return $false }
        # A job may store the project's folder instead of its name
        $project = Birlestir-Proje $G
        foreach ($ref in @('proje', 'klasor')) {
            $value = [string](Birlestir-Alan $G $ref)
            if (-not $project -and $value) { $project = Proje-Bul $value }
        }
        if ($project -and (Birlestir-Alan $project 'kendi') -eq $true) { return $false }
        if ($project -and (& $script:TestSwitchOff (Birlestir-Alan $project 'otomatik_birlestir'))) { return $false }
        if (Kendi-Projesi-mi $G) { return $false }
        $od = Onay-Durumu $G
        return [bool](@($od.eksik).Count -eq 0 -and @($od.onay) -contains 'Engineering Manager KABUL')
    } catch {
        Gunluk "Task $($G.id): automatic merge check failed, the job is not merged automatically: $($_.Exception.Message)" 'UYARI'
        return $false
    }
}
# Marks a job that has just become "tamam" for the main loop; the caller saves the record. Returns whether it was marked.
$script:SetAutoMergeWaiting = {
    param($G)
    if (-not (& $script:TestAutoMergeAllowed $G)) {
        # Reopened job: a mark left from its earlier delivery must not merge this one
        if ([string](Birlestir-Alan (Birlestir-Alan $G 'autoMerge') 'state') -ceq 'waiting') { Ayarla $G 'autoMerge' ([pscustomobject][ordered]@{ state = 'cancelled'; time = (Simdi) }) }
        return $false
    }
    # Reopened job: the result of its earlier merge does not describe the new commit
    if ($G.PSObject.Properties['birlestirme']) { $G.PSObject.Properties.Remove('birlestirme') }
    Ayarla $G 'autoMerge' ([pscustomobject][ordered]@{ state = 'waiting'; time = (Simdi) })
    return $true
}
# The one "task completed" message. $Result: merge result, or $null when no merge was tried (the message then points to Merge).
$script:SendTaskCompleted = {
    param($G, $Result = $null)
    $state = [string](Birlestir-Alan $Result 'durum')
    $merged = ($BirlestirBitti -contains $state)
    $ozet = [string]$G.ozet
    # Already in main: a sentence asking the user to merge would be wrong
    if ($merged) { $ozet = (@($ozet -split '(?<=[.!?])\s+' | Where-Object { $_ -and $_ -notmatch 'birleştir|\bmerge' }) -join ' ').Trim() }
    if (-not $ozet) { $ozet = & $script:OfficeTextOrLegacy 'notify.taskCompleted.defaultSummary' 'Değişiklik hazır.' }
    if ($state -eq 'birlestirildi') {
        $kapanis = & $script:OfficeTextOrLegacy 'notify.taskCompleted.merged' 'Değişiklik {BRANCH} dalında; {PASSED}/{TOTAL} test geçti.' @{ BRANCH = (Birlestir-Ana-Dal $G); PASSED = [int](Birlestir-Alan $Result 'gecen'); TOTAL = [int](Birlestir-Alan $Result 'toplam') }
    } elseif ($merged) {
        $kapanis = & $script:OfficeTextOrLegacy 'notify.taskCompleted.alreadyMerged' 'Değişiklik zaten {BRANCH} dalındaydı.' @{ BRANCH = (Birlestir-Ana-Dal $G) }
    } elseif ($state) {
        # The message leaves this machine (phone push): the raw test output that Is-Birlestir may append stays in the record and the panel
        $neden = @(([string](Birlestir-Alan $Result 'neden')) -csplit ' Çıktının sonu: ')[0]
        $neden = Kisalt $neden 600
        if ($neden -notmatch '[.!?]$') { $neden += '.' }
        $kapanis = & $script:OfficeTextOrLegacy 'notify.taskCompleted.notMerged' 'Birleştirilmedi: {REASON} Nedeni giderince panelde Birleştir ile yeniden deneyebilirsin.' @{ REASON = $neden }
    } elseif ($ozet -match 'birleştir|\bmerge') { $kapanis = '' }
    else { $kapanis = & $script:OfficeTextOrLegacy 'notify.taskCompleted.mergeHint' 'Panelde Birleştir ile main''e alabilirsin.' }
    if ($kapanis) { $kapanis = ' ' + $kapanis }
    # Bildirimde teslim klasörü ve dal adı (teslim.ps1 > Teslim-Bildir; gizli katta gönderilmez)
    Teslim-Bildir $G (& $script:OfficeTextOrLegacy 'notify.taskCompleted.title' 'Görev tamamlandı: {TITLE}' @{ TITLE = $G.baslik }) ((Kisalt $ozet 140) + $kapanis) "tamam-$($G.id)"
}
# Still an accepted job? Otherwise (cancelled, closed, reopened) the mark is closed without a merge and without a message.
$script:TestAutoMergeOpen = {
    param($G)
    if ([string]$G.asama -eq 'tamam' -and -not (Birlestir-Alan $G 'kapatildi')) { return $true }
    Ayarla $G 'autoMerge' ([pscustomobject][ordered]@{ state = 'cancelled'; time = (Simdi) })
    Gorev-Kaydet $G
    Gunluk "Task $($G.id): automatic merge dropped (stage '$($G.asama)'; cancelled, closed or reopened)"
    return $false
}
# Runs Is-Birlestir for one waiting job. Returns its final result, or $null when the repository is busy (a later pass retries).
$script:RunAutoMerge = {
    param($G)
    $id = [string]$G.id
    $result = $null; $failure = ''
    try { $result = Is-Birlestir $G } catch { $failure = [string]$_.Exception.Message; if (-not $failure) { $failure = '?' } }
    if (-not $failure -and [string]$result.durum -eq 'mesgul') { return $null }
    if (-not $failure -and $AutoMergeFinal -contains [string]$result.durum) { return $result }
    # Unexpected error, or not eligible any more: a result already on disk (e.g. a manual Merge) wins
    if ($failure) { Gunluk "Task ${id}: automatic merge failed: $failure" 'HATA' }
    $disk = Gorev-Diskten $id
    $stored = Birlestir-Alan $disk 'birlestirme'
    if ($stored -and $AutoMergeFinal -contains [string](Birlestir-Alan $stored 'durum')) { return $stored }
    if (-not $failure -and (Birlestir-Suruyor-mu $disk)) { return $null }
    # The error may have come after main moved, so the text does not say that main is unchanged
    if ($failure) { $neden = & $script:OfficeTextOrLegacy 'notify.taskCompleted.mergeError' 'Birleştirme beklenmeyen bir hatayla durdu: {ERROR}' @{ ERROR = (Kisalt (Teslim-Maskele $failure) 300) } }
    else { $neden = [string]$result.neden }
    $result = Birlestir-Sonuc-Yeni 'reddedildi' $neden
    Birlestir-Kaydet $G $result
    return $result
}
# One waiting job, under its task lock: merge (unless a result is already recorded), refresh the card, close the mark, send the message.
$script:CompleteAutoMerge = {
    param([string]$Id)
    $kilit = Gorev-Kilidi-Al $Id
    if (-not $kilit) { return }
    $previousTask = $script:AktifGorev; $previousStep = $script:AktifAdim
    try {
        $g = Gorev-Diskten $Id
        if (-not $g -or [string](Birlestir-Alan (Birlestir-Alan $g 'autoMerge') 'state') -cne 'waiting') { return }
        if (-not (& $script:TestAutoMergeOpen $g)) { return }
        $result = Birlestir-Alan $g 'birlestirme'
        if (-not $result -or $AutoMergeFinal -notcontains [string](Birlestir-Alan $result 'durum')) {
            if (Birlestir-Suruyor-mu $g) { return }
            $result = $null
            if (& $script:TestAutoMergeAllowed $g) {
                # Surec-Calistir watches this job: cancelling it stops the running tests
                $script:AktifGorev = $Id; $script:AktifAdim = 'kontrol'
                Kalp 'birleştiriliyor'
                $result = & $script:RunAutoMerge $g
                if (-not $result) { return }
            }
        }
        # The merge wrote the record and the user may have changed it meanwhile
        $g = Gorev-Diskten $Id
        if (-not $g -or -not (& $script:TestAutoMergeOpen $g)) { return }
        if ($result -and $BirlestirBitti -contains [string](Birlestir-Alan $result 'durum')) {
            try { [void](Teslim-Kart-Yaz $g); Teslimler-Yayinla $g } catch { Gunluk "Task ${Id}: delivery card not refreshed after the merge: $($_.Exception.Message)" 'UYARI' }
        }
        Ayarla $g 'autoMerge' ([pscustomobject][ordered]@{ state = 'done'; time = (Simdi) })
        $saved = Gorev-Kaydet $g -PassThru
        if ($saved.ok) { & $script:SendTaskCompleted $g $result }
    } finally {
        $script:AktifGorev = $previousTask; $script:AktifAdim = $previousStep
        Gorev-Kilidi-Birak $kilit
    }
}
# Main loop: every waiting job, one after the other. An error in one job is logged and does not stop the others.
$script:InvokeAutoMerge = {
    foreach ($job in @(Gorevleri-Listele)) {
        if ([string](Birlestir-Alan (Birlestir-Alan $job 'autoMerge') 'state') -cne 'waiting') { continue }
        if (Test-Path -LiteralPath (Join-Path $Kok 'DURDUR')) { return }
        try { & $script:CompleteAutoMerge ([string]$job.id) }
        catch { Gunluk "Task $($job.id): automatic merge step failed: $($_.Exception.Message)" 'HATA' }
    }
}
