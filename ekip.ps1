<#
ekip.ps1 - AI Ekip görev adımları ve ana döngü (baslat.ps1 dot-source eder).

Görev yaşam döngüsü (gorevler\<id>\durum.json -> asama). Engineering Manager = rol anahtarı "lider".
  "İş ver" ile gelen işler (tip = genel): önce Product Manager talebi netleştirir (analiz), sonra Engineering Manager işi
  yazılım / altyapı / uzman akışına yönlendirir (yonlendirme.ps1)
  yeni (çalışma dalı) -> analiz (Product Manager: gereksinimler, kabul ölçütleri) -> kesif (Codebase Explorer: depo haritası)
       -> plan (Engineering Manager: plan + iş dağılımı) -> gelistirme (Full-Stack Developer ya da sırayla Backend / Frontend
       Developer) -> kontrol (betik: testler + taramalar) -> test (QA Engineer: birim / entegrasyon testi yazar, koşturur)
       -> denetim (Code Reviewer [+ Security Engineer / Solution Architect]) -> kabul (Engineering Manager)
       -> tamamla (onay kapısı + commit) -> tamam                                     (katmanlar: planlama.ps1)
  Kontrol/test/denetim/kabul geçmezse geri bildirimle yeni tura, ilgili geliştiriciye dönülür (en fazla gorev.max_tur).
  Bir adım tekrar tekrar başarısız olursa ya da tur sınırı dolarsa: takildi. Incident Manager (cozucu.ps1) takılmayı
  inceler: kadrodan birine yardım işi açar, yeniden dener, işi doğru ekibe aktarır ya da kullanıcıya ne yapacağını bildirir.
  Engineering Manager soru sorarsa: bekliyor_kullanici (gorev.md güncellenince kendiliğinden plan'a döner).
#>

# 'yardim': ekip içi yardım isteğini Engineering Manager değerlendiriyor (yardim.ps1). 'yardim_bekliyor' etkin değildir (yardım işleri sürüyor).
# Fikir hattı (tip yaratici, yaratici.ps1) aşamaları da etkindir; yalnızca fikir hattı olan katta bu aşamada iş bulunur
$script:AktifAsamalar = @('canliya_al', 'fikir', 'elestiri', 'poc_plan', 'maliyet', 'karar', 'teslim', 'bekleme', 'puanlama') + @('yeni', 'analiz', 'kesif', 'plan', 'gelistirme', 'kontrol', 'test', 'denetim', 'kabul', 'tamamla', 'yardim')
# Sunucu / kurulum talepleri (tip = altyapi): System Administrator + Network Engineer rolleri
. (Join-Path $PSScriptRoot 'altyapi.ps1')
# Kadro, uzman işleri (tip = uzman), İK işe alımı, e-posta: uzman.ps1 (+ posta.ps1)
. (Join-Path $PSScriptRoot 'uzman.ps1')
# Model lists of Claude / Codex / Gemini and the move to the newest version of the same family (daily)
. (Join-Path $PSScriptRoot 'model-updates.ps1')
. (Join-Path $PSScriptRoot 'ajan-manifesti.ps1')
# E05b: ortak.ps1 also supports standalone tools; load the new module here only when it is not already loaded.
if (-not (Get-Command Read-RecordView -CommandType Function -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'record-consumer.ps1') }
# TR/EN metin servisi (panel ve ortak.ps1 de tek başına kullanabilir).
try { . (Join-Path $PSScriptRoot 'office-text.ps1') } catch { }
# Türü seçilmeden verilen işler (tip = genel): Engineering Managerʼın yönlendirmesi
. (Join-Path $PSScriptRoot 'yonlendirme.ps1')
# One-call job flow of a floor with its own job program (ayarlar.json > lean_flow; off without the setting)
. (Join-Path $PSScriptRoot 'lean-flow.ps1')
# Takılan işler: Incident Manager
. (Join-Path $PSScriptRoot 'cozucu.ps1')
# Ekip içi yardımlaşma (ajan iş sırasında Engineering Managerʼdan yardım ister) ve QA Engineer
. (Join-Path $PSScriptRoot 'yardim.ps1')
# Kullanıcının çalışanlara doğrudan komutu (Devam et / Devral) ve paralel çalışma hatları (paralel.ps1)
. (Join-Path $PSScriptRoot 'komut.ps1')
# İşi alma ve planlama katmanı (Product Manager, Codebase Explorer), iş dağılımı, QA testi ve onay kapısı
. (Join-Path $PSScriptRoot 'planlama.ps1')
# Yönetim katmanı: CTOʼnun dönemsel değerlendirmesi, ekip ilkeleri, önceliklendirme
. (Join-Path $PSScriptRoot 'yonetim.ps1')
# Outsource Consultant: tek parça işler terminal yetkili Claude Codeʼa (tip = danisman)
. (Join-Path $PSScriptRoot 'danisman.ps1')
# Şirket binası: katlar arası iletişim (Comms; KARAR: KAT, sirket\yazismalar)
. (Join-Path $PSScriptRoot 'iletisim.ps1')
# Fikir hattı (tip = yaratici; Innovation Lab katı) ve ana kata POC köprüsü (kopru.ps1)
. (Join-Path $PSScriptRoot 'yaratici.ps1')
# Ofisin kendi kendini geliştirmesi: ayna depo, canlıya alma, geri alma (kendini.ps1)
. (Join-Path $PSScriptRoot 'kendini.ps1')
# Bekleyenler kutusu: kullanıcıdan bir şey bekleyen işlerin kartları, kart yanıtları, dürüst bitiş (Is-Bitir; bekleyenler.ps1)
. (Join-Path $PSScriptRoot 'bekleyenler.ps1')
# Teslim kartı (TESLIM.md), "tamam" kapısı, teslimler klasörü ve dizini (teslim.ps1)
. (Join-Path $PSScriptRoot 'teslim.ps1')
# Birleştir: kabul edilmiş işin dalını testler geçerse yereldeki main'e alır, push yapmaz (birlestir.ps1; durum.ps1 -Birlestir)
. (Join-Path $PSScriptRoot 'birlestir.ps1')
# Next step of an enabled programme (programlar\<name>\PROGRAM.md; ayarlar.json > program_ilerlet.etkin; off without the setting)
. (Join-Path $PSScriptRoot 'program-advance.ps1')

# ---------------------------------------------------------------- yardımcılar
function Tur-Klasoru($G) {
    $k = Join-Path (Gorev-Klasoru $G.id) ('tur{0}' -f $G.tur)
    if (-not (Test-Path -LiteralPath $k)) { New-Item -ItemType Directory -Force $k | Out-Null }
    return $k
}
function Gorev-Ham-Metni($G) { Metin-Oku (Join-Path (Gorev-Klasoru $G.id) 'gorev.md') }
# Görev metni + Product Managerʼın gereksinimleri (varsa): her istemde işin tanımı ve Definition of Done birlikte gider
function Gorev-Metni($G) {
    $m = Gorev-Ham-Metni $G
    $gr = Metin-Oku (Join-Path (Gorev-Klasoru $G.id) 'gereksinimler.md')
    if ($gr.Trim()) { $m = $m.TrimEnd() + "`n`n---`n`n# GEREKSİNİMLER (Product Manager netleştirdi; kabul ölçütleri = Definition of Done)`n`n" + (Kirp $gr.Trim() 9000) }
    return $m
}
function Plan-Metni($G)  { Metin-Oku (Join-Path (Gorev-Klasoru $G.id) 'plan.md') }

function Gecmis-Ekle($G, [string]$Olay, [string]$Ayrinti = '', $Sonuc = $null) {
    $k = [ordered]@{ zaman = (Simdi); asama = $G.asama; tur = $G.tur; olay = $Olay; ayrinti = (Kisalt $Ayrinti 400) }
    if ($Sonuc) { $k.arac = '{0}/{1}' -f $Sonuc.arac, $Sonuc.model; $k.sure_sn = $Sonuc.sure_sn }
    $liste = @()
    if ($G.gecmis) { $liste = @($G.gecmis) }
    Ayarla $G 'gecmis' ($liste + ([pscustomobject]$k))
}
function Asama-Gec($G, [string]$Yeni, [string]$Olay, [string]$Ayrinti = '', $Sonuc = $null) {
    # "Tamam" kapısı (teslim.ps1): teslim kartı eksik ya da bölümü boşsa iş tamam olmaz, takılır. Kapı hata verirse de geçilmez.
    # Değer döndürmez (çağıranların dönüş değeri bozulmasın); sonuç $script:TeslimReddedildi bayrağında.
    if ($Yeni -eq 'tamam') {
        $kapi = $null
        try { $kapi = Teslim-Kapisi $G } catch { $kapi = [pscustomobject]@{ gecti = $false; neden = "teslim kartı denetlenemedi: $($_.Exception.Message)" } }
        if (-not $kapi -or -not $kapi.gecti) {
            $neden = 'teslim kartı denetlenemedi'; if ($kapi) { $neden = [string]$kapi.neden }
            $script:TeslimReddedildi = $true
            Gecmis-Ekle $G 'teslim kartı reddedildi' $neden
            Takildi $G "Teslim kartı eksik: $neden"
            return
        }
    }
    Gecmis-Ekle $G $Olay $Ayrinti $Sonuc
    $G.asama = $Yeni
    $G.deneme = 0
    Ayarla $G 'sonraki_deneme' $null
    Ayarla $G 'son_hata' ''
    Gunluk "Görev $($G.id): -> $Yeni ($Olay)"
}
function Takildi($G, [string]$Neden) {
    Gecmis-Ekle $G 'takıldı' $Neden
    Ayarla $G 'takildi_asama' $G.asama
    $G.asama = 'takildi'
    Ayarla $G 'son_hata' (Kisalt $Neden 500)
    Ayarla $G 'sonraki_deneme' $null
    Ayarla $G 'takildi_zamani' (Simdi)
    if ([string]$G.cozum_durumu -ne 'yardim_bekleniyor') { Ayarla $G 'cozum_durumu' '' }
    Sayac-Artir 'takilan'
    Gunluk "Görev $($G.id) TAKILDI: $Neden" 'UYARI'
    # Incident Manager üstlenecekse kullanıcıyı hemen rahatsız etme; kararına göre o bildirir (cozucu.ps1)
    if (Cozucu-Ustlenir $G) { Gunluk "Görev $($G.id): takılma Incident Managerʼa bırakıldı"; return }
    Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.taskStuck.title' 'Görev takıldı: {TITLE}' @{ TITLE = $G.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.taskStuck.body' '#{ID}: {REASON} Devam için panelde "Devam" ya da durum.ps1 -Devam {ID}' @{ ID = $G.id; REASON = (Kisalt $Neden 160) }) -Anahtar "takildi-$($G.id)" -Onem 'yuksek' -AralikDk 30
}
function Adim-Basarisiz($G, [string]$Hata) {
    # Görev adım sürerken iptal edildiyse başarısızlık sayma: yeniden deneme planlama, "takıldı" bildirimi gönderme
    if (Gorev-Iptal-mi $G.id) { Gunluk "Görev $($G.id): '$($G.asama)' adımı iptal edilmiş görevde sona erdi; başarısız sayılmadı ($(Kisalt $Hata 160))" 'UYARI'; return }
    # Ajan ekip içi yardım istediyse başarısızlık sayma: istek Engineering Managerʼa gider (yardim.ps1)
    if ($script:YardimIstegi -and [string]$script:YardimIstegi.gorev -eq [string]$G.id) {
        $y = $script:YardimIstegi; $script:YardimIstegi = $null
        if (Yardim-Istegi-Kaydet $G $y) { return }
        $Hata = "$Hata ($script:YardimHakkiDolduMetni)"   # yardim.ps1: yardım hakkını sıfırlama bu metinden tanır
    }
    # Zincirdeki araçların hepsi yalnız sınır yüzünden kapalıysa (günlük sınır, kullanım / kota sınırı) deneme hakkı harcanmaz: iş en
    # erken açılışta yeniden denenir (ortak.ps1 > Ajan-Cagir, Sinir-Acilisi). Kullanıcı günlük hakkı sıfırlarsa beklemez (durum.ps1).
    $sb = $script:SinirBeklemesi; $script:SinirBeklemesi = $null
    if ($sb -and [string]$sb.gorev -eq [string]$G.id -and [string]$sb.hata -and $Hata.Contains([string]$sb.hata)) {
        $acilis = [datetime]$sb.acilis
        $saat = $acilis.ToString('dd.MM HH:mm')
        Ayarla $G 'son_hata' (Kisalt $Hata 500)
        Ayarla $G 'sonraki_deneme' ($acilis.ToString('o'))
        $son = @(@($G.gecmis) | Where-Object { $_ } | Select-Object -Last 1)
        # The owner hears about a long standstill: the first tool opens in more than 2 hours, or the job has waited for more than 2 hours
        $basladi = Get-Date; if ($son.Count -and [string]$son[0].olay -eq 'sınır bekleniyor') { try { $basladi = [datetime]$son[0].zaman } catch {} }
        if (($acilis - $basladi).TotalHours -ge 2) {
            Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.jobWaits.title' 'Açık yapay zekâ aracı yok: {TITLE}' @{ TITLE = $G.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.jobWaits.body' '#{ID} {TIME}''e kadar bekliyor, sonra kendiliğinden sürer. Neden: {REASON}' @{ ID = (No-Kisa $G.id); TIME = $saat; REASON = (Kisalt $Hata 160) }) -Anahtar ('is-bekliyor-' + $acilis.ToString('yyyyMMdd')) -Onem 'yuksek' -AralikDk 720   # another opening day: another message
        }
        if (-not ($son.Count -and [string]$son[0].olay -eq 'sınır bekleniyor')) { Gecmis-Ekle $G 'sınır bekleniyor' "Deneme hakkı harcanmadı; $saat'de yeniden denenecek. $Hata" }
        Gunluk ("Görev {0}: '{1}' için bütün araçlar sınırda; deneme hakkı harcanmadı ({2}/{3}), {4}'de yeniden denenecek" -f $G.id, $G.asama, [int]$G.deneme, [int]$Ayar.dongu.max_adim_denemesi, $saat) 'UYARI'
        return
    }
    $G.deneme = [int]$G.deneme + 1
    Ayarla $G 'son_hata' (Kisalt $Hata 500)
    Gecmis-Ekle $G 'deneme başarısız' $Hata
    $max = [int]$Ayar.dongu.max_adim_denemesi
    if ($G.deneme -ge $max) {
        Takildi $G ("'{0}' aşaması {1} denemede tamamlanamadı: {2}" -f (Asama-Adi $G.asama), $G.deneme, (Kisalt $Hata 200))
        return
    }
    $bekle = [int]$Ayar.dongu.hata_bekleme_dk * [int]$G.deneme
    Ayarla $G 'sonraki_deneme' ((Get-Date).AddMinutes($bekle).ToString('o'))
    Gunluk "Görev $($G.id): '$($G.asama)' başarısız ($($G.deneme)/$max), $bekle dk sonra yeniden denenecek" 'UYARI'
}
function Yeni-Tur($G, [string]$GeriBildirim, [string]$Neden) {
    if ([int]$G.tur -ge [int]$G.max_tur) {
        # Kullanıcı "durum.ps1 -Devam" derse bu geri bildirimle yeni tur açılır
        Metin-Yaz (Join-Path (Gorev-Klasoru $G.id) 'bekleyen-geri-bildirim.md') $GeriBildirim
        Takildi $G ('{0} turda tamamlanamadı. Son sorun: {1}' -f $G.tur, (Kisalt $Neden 200))
        return
    }
    Gecmis-Ekle $G 'yeni tura dönüldü' $Neden
    $G.tur = [int]$G.tur + 1
    $tk = Tur-Klasoru $G
    Metin-Yaz (Join-Path $tk 'geri-bildirim.md') $GeriBildirim
    $G.asama = 'gelistirme'
    $G.deneme = 0
    Ayarla $G 'sonraki_deneme' $null
    Gunluk "Görev $($G.id): $($G.tur). tur başlıyor ($Neden)"
}
function Diff-Hazirla($G) {
    $wt = $G.calisma_klasoru
    $tk = Tur-Klasoru $G
    Git-Calistir $wt @('add', '-A') | Out-Null
    $stat = Git-Calistir $wt @('diff', '--cached', '--stat')
    $diff = Diff-Kod-Once (Git-Dosyaya $wt 'diff --cached --no-color' (Join-Path $tk 'degisiklik.diff'))
    $sinir = [int]$Ayar.gorev.diff_karakter_siniri
    if ($diff.Length -gt $sinir) { $diff = $diff.Substring(0, $sinir) + "`n... (diff $sinir karakterde kesildi; tamamı için dosyaları oku)" }
    return @{ stat = $stat; diff = $diff }
}
function Kayit-Klasoru($G) { Join-Path (Gorev-Klasoru $G.id) 'kayitlar' }

# ---------------------------------------------------------------- adımlar
# Görevin git dalını ve çalışma ağacını (calisma\<no>) hazırlar; sorun varsa açıklamasını döndürür, yoksa ''
function Calisma-Agaci-Kur($G) {
    if (-not $G.klasor -or -not (Test-Path -LiteralPath $G.klasor)) { return "Proje klasörü bulunamadı: $($G.klasor)" }
    Git-Calistir $G.klasor @('rev-parse', '--show-toplevel') -Sessiz | Out-Null
    if ($script:GitKod -ne 0) { return "Proje bir git deposu değil: $($G.klasor)" }
    # Ofisin kendi kodu: iş başlamadan ayna canlıyla eşitlenir (canlıda dışarıdan yapılmış değişiklikler önce aynaya)
    if (Kendi-Projesi-mi $G) { $h = Ofis-Kaynagi-Esitle "#$($G.id) başlangıcı"; if ($h) { return $h } }
    $dal = "ekip/$($G.id)"
    $wt = Join-Path $YolCalisma $G.id
    $gecerli = $false
    if (Test-Path -LiteralPath $wt) {
        Git-Calistir $wt @('rev-parse', '--is-inside-work-tree') -Sessiz | Out-Null
        $gecerli = ($script:GitKod -eq 0)
    }
    if (-not $gecerli) {
        if (Test-Path -LiteralPath $wt) { Remove-Item -LiteralPath $wt -Recurse -Force }
        Git-Calistir $G.klasor @('worktree', 'prune') -Sessiz | Out-Null
        Git-Calistir $G.klasor @('rev-parse', '--verify', '--quiet', "refs/heads/$dal") -Sessiz | Out-Null
        if ($script:GitKod -eq 0) {
            Git-Calistir $G.klasor @('worktree', 'add', $wt, $dal) | Out-Null
        } else {
            $temel = 'HEAD'
            $p = Proje-Bul $G.proje
            if ($p -and $p.temel_dal) { $temel = [string]$p.temel_dal }
            Git-Calistir $G.klasor @('worktree', 'add', '-b', $dal, $wt, $temel) | Out-Null
        }
    }
    Ayarla $G 'dal' $dal
    Ayarla $G 'calisma_klasoru' $wt
    Ayarla $G 'calisma_klasoru_kaldirildi' $false
    Ayarla $G 'temel_commit' (Git-Calistir $wt @('rev-parse', 'HEAD'))
    return ''
}
function Adim-Hazirla($G) {
    $h = Calisma-Agaci-Kur $G
    if ($h) { Takildi $G $h; return }
    # Sıradaki: gereksinim analizi (Product Manager), kod tabanı keşfi (Codebase Explorer) ya da doğrudan plan (planlama.ps1)
    Asama-Gec $G (Hazirlik-Sonraki $G) 'çalışma dalı hazır' ('{0} @ {1}' -f $G.dal, ([string]$G.temel_commit).Substring(0, 8))
}

function Adim-Plan($G) {
    Kadro-Rolleri-Yukle
    $istem = Sablon-Doldur 'lider-plan.md' @{
        GOREV = (Gorev-Metni $G); KADRO = (Kadro-Metni); KESIF = (Kesif-Metni $G 8000)
        GELISTIRICILER = (Gelistiriciler-Metni); EN_FAZLA = [string](Planlama-Ayari).en_fazla_parca
    }
    $r = Ajan-Cagir -Rol 'lider' -Istem $istem -Klasor $G.calisma_klasoru -KayitKlasoru (Kayit-Klasoru $G) -Etiket 'plan'
    if (-not $r.basarili) { Adim-Basarisiz $G "Engineering Manager plan yazamadı: $($r.hata)"; return }
    $gk = Gorev-Klasoru $G.id
    Ayarla $G 'lider' ('{0}/{1}' -f $r.arac, $r.model)
    switch (Karar-Oku $r.metin) {
        'PLAN_HAZIR' {
            Metin-Yaz (Join-Path $gk 'plan.md') $r.metin
            # Engineering Manager güvenlik / mimari gibi ek uzman incelemesi istediyse (uzman.ps1 > Ek-Incelemeler)
            $ek = Ek-Inceleme-Coz (Alan-Oku $r.metin 'EK_INCELEME')
            # İş dağılımı (IS:), QA testi (QA_TESTI:), doğrulama komutu (DOGRULAMA_EKLE:) (planlama.ps1)
            $pk = Plan-Kararlarini-Uygula $G $r.metin $ek
            $ek = @($pk.ek)
            Ayarla $G 'ek_inceleme' @($ek)
            $parca = @(); if ($ek.Count) { $parca += 'ek inceleme: ' + ($ek -join ', ') }
            if ($pk.not) { $parca += $pk.not }
            $ayrinti = $parca -join '; '
            # Planda ön işler istendiyse ("YARDIM: <anahtar> | <iş>") önce onlar yapılır, sonra geliştirme başlar
            $isler = Plan-Yardimlari $G $r.metin
            if ($isler.Count) { Gecmis-Ekle $G 'plan hazır' $ayrinti $r; [void](Yardim-Isleri-Ac $G $isler 'Engineering Manager (plan)' 'gelistirme'); return }
            Asama-Gec $G 'gelistirme' 'plan hazır' $ayrinti $r
        }
        'UZMAN' {
            # Kod değil, başka bir uzmanlık işi (tasarım, mimari belge, güvenlik denetimi, iletişim…)
            Metin-Yaz (Join-Path $gk 'yonlendirme.md') $r.metin
            Uzmana-Aktar $G 'Engineering Manager işi uzman çalışana yönlendirdi' $r (Kadro-Anahtar-Coz (Alan-Oku $r.metin 'SORUMLU')) ''
        }
        'ISE_ALIM' {
            # Kadroda bu işi yapabilecek kimse yok: İK işe alır, görev uzman akışında yeniden planlanır
            Metin-Yaz (Join-Path $gk 'yonlendirme.md') $r.metin
            $aranan = Alan-Oku $r.metin 'ARANAN'; if (-not $aranan) { $aranan = Kisalt $r.metin 500 }
            Uzmana-Aktar $G 'Engineering Manager İK''dan işe alım istedi' $r '' $aranan
        }
        'ALTYAPI' {
            # Sunucu / kurulum / ağ işi: System Administrator + Network Engineer ekibine aktar (altyapi.ps1)
            Metin-Yaz (Join-Path $gk 'yonlendirme.md') $r.metin
            Altyapiya-Aktar $G 'Engineering Manager işi altyapı ekibine yönlendirdi' $r
        }
        'SORU_VAR' {
            Metin-Yaz (Join-Path $gk 'sorular.md') $r.metin
            Ayarla $G 'soru_soran' 'lider'
            Gecmis-Ekle $G 'Engineering Manager soru sordu' '' $r
            $G.asama = 'bekliyor_kullanici'
            $G.deneme = 0
            Ayarla $G 'soru_zamani' (Simdi)
            Bekleyen-Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.managerQuestion.title' 'Engineering Manager soru soruyor: {TITLE}' @{ TITLE = $G.baslik }) -Metin (& $script:OfficeTextOrLegacy 'notify.managerQuestion.body' '#{NO}: ekip devam etmek için senden bilgi istiyor. Panelde Bekleyenler kutusundan yanıtla; ekip kendiliğinden devam eder.' @{ NO = (No-Kisa $G.id) }) -Anahtar "soru-$($G.id)" -Onem 'yuksek'
        }
        default {
            Metin-Yaz (Join-Path $gk 'plan-gecersiz.md') $r.metin
            Adim-Basarisiz $G "Plan çıktısında KARAR satırı yok ($($r.arac))"
        }
    }
}

# Plan işi böldüyse ("IS:" satırları) parçalar sırayla, her adımda bir parça yapılır; bölmediyse Full-Stack Developer işin tamamını yapar
function Adim-Gelistirme($G) {
    Kadro-Rolleri-Yukle
    $tk = Tur-Klasoru $G
    $gb = Metin-Oku (Join-Path $tk 'geri-bildirim.md')
    Gelistirme-Turunu-Hazirla $G $gb   # yeni turda geri bildirimin istediği parçaları (DUZELTECEK) yeniden açar
    if (-not $gb) { $gb = '(Yok; bu ilk tur.)' }
    $isler = Gelistirme-Isleri $G
    $no = Gelistirme-Sira-No $G
    if ($isler.Count -and $no -eq 0) { Asama-Gec $G 'kontrol' 'geliştirme bitti' ('{0} parça' -f $isler.Count); return }
    $rol = 'gelistirici'; if ($no -gt 0) { $rol = [string]$isler[$no - 1].rol }
    $uye = Kadro-Uye $rol
    $rolAdi = Calisan-Adi $rol
    $istem = Sablon-Doldur 'gelistirici.md' @{
        ROL_ADI = $rolAdi; ROL_TALIMATI = (Rol-Talimati $uye); PAY = (Gelistirme-Payi-Metni $G $no $isler)
        GOREV = (Gorev-Metni $G); PLAN = (Plan-Metni $G); KESIF = (Kesif-Metni $G 5000); GERI_BILDIRIM = $gb; TUR = [string]$G.tur
    }
    $p = @{ Rol = $rol; Istem = $istem; Klasor = $G.calisma_klasoru; KayitKlasoru = $tk; Etiket = 'gelistirme' }
    if ($uye -and [string]$uye.yetki -eq 'tam') { $p.TamYetki = $true } else { $p.Yazabilir = $true }
    $r = Ajan-Cagir @p
    if (-not $r.basarili) { Adim-Basarisiz $G "$rolAdi çalışamadı: $($r.hata)"; return }
    $kimlik = '{0}/{1}' -f $r.arac, $r.model
    Ayarla $G 'gelistirici' $kimlik
    if ($no -eq 0) {
        Metin-Yaz (Join-Path $tk 'gelistirici-ozet.md') $r.metin
        Asama-Gec $G 'kontrol' 'geliştirme bitti' '' $r
        return
    }
    Metin-Yaz (Join-Path $tk (Parca-Ozet-Adi $no $rol)) $r.metin
    $parca = $isler[$no - 1]
    $parca.durum = 'tamam'; $parca.tur = [int]$G.tur; $parca.arac = $kimlik
    Ayarla $G 'gelistirme_isleri' @($isler)
    Metin-Yaz (Join-Path $tk 'gelistirici-ozet.md') (Gelistirme-Ozetleri $G $isler)
    $kalan = Gelistirme-Sira-No $G
    if ($kalan -gt 0) {
        $sonraki = Calisan-Adi ([string]$isler[$kalan - 1].rol)
        Gecmis-Ekle $G "$rolAdi payını bitirdi" ('parça {0}/{1}; sırada {2}' -f $no, $isler.Count, $sonraki) $r
        Gunluk "Görev $($G.id): geliştirme parçası $no/$($isler.Count) bitti ($rolAdi); sırada $sonraki"
        return
    }
    Asama-Gec $G 'kontrol' 'geliştirme bitti' ('{0} parça: {1}' -f $isler.Count, (($isler | ForEach-Object { Calisan-Adi ([string]$_.rol) }) -join ' → ')) $r
}

# Gizli bilgi taraması: diff'in yalnızca eklenen satırları (kontrol adımı ve QA Engineerʼın test dosyaları)
$script:GizliDesenler = @(
    '-----BEGIN [A-Z ]*PRIVATE KEY-----', 'AKIA[0-9A-Z]{16}', 'gh[pousr]_[A-Za-z0-9]{30,}', 'github_pat_[A-Za-z0-9_]{20,}',
    'sk-(ant-)?[A-Za-z0-9_-]{20,}', 'xox[baprs]-[A-Za-z0-9-]{10,}', 'AIza[0-9A-Za-z_-]{35}',
    '(?i)(password|passwd|parola|sifre|şifre|secret|api[_-]?key|token)\s*[:=]\s*[''"][^''"\s]{6,}[''"]'
)
function Gizli-Satir-Sayisi([string]$U0) {
    $n = 0
    foreach ($satir in ($U0 -split "`n")) {
        if ($satir -notmatch '^\+' -or $satir -match '^\+\+\+ ') { continue }
        foreach ($d in $GizliDesenler) { if ($satir -match $d) { $n++; break } }
    }
    return $n
}
function Adim-Kontrol($G) {
    $wt = $G.calisma_klasoru
    $tk = Tur-Klasoru $G
    $sorunlar = New-Object 'Collections.Generic.List[string]'
    $rapor = New-Object Text.StringBuilder

    Git-Calistir $wt @('add', '-A') | Out-Null
    # --no-renames: kanıt klasörüne taşınan kod dosyası, eski yolundan da sayılır
    $dosyalar = @((Git-Calistir $wt @('diff', '--cached', '--name-only', '--no-renames')) -split "`n" | Where-Object { $_.Trim() })
    $sinir = Dosya-Siniri-Denetle $dosyalar
    [void]$rapor.AppendLine($sinir.rapor)
    if ($dosyalar.Count -eq 0) { $sorunlar.Add('Hiçbir dosya değişmemiş; görev uygulanmamış görünüyor.') }
    foreach ($s in $sinir.sorunlar) { $sorunlar.Add($s) }

    foreach ($f in $dosyalar) {
        $ad = Split-Path $f -Leaf
        foreach ($d in @($Ayar.korunan_desenler)) { if ($ad -like $d) { $sorunlar.Add("Korunan dosya değişmiş: $f"); break } }
    }

    # Gizli bilgi taraması: yalnızca eklenen satırlar
    $u0 = Git-Dosyaya $wt 'diff --cached -U0 --no-color' (Join-Path $tk 'degisiklik-u0.diff')
    $supheli = Gizli-Satir-Sayisi $u0
    if ($supheli -gt 0) { $sorunlar.Add("Eklenen satırlarda $supheli olası gizli bilgi (parola/anahtar) var; kaldırılmalı ya da yapılandırmaya taşınmalı.") }
    $taramaSonuc = 'temiz'
    if ($supheli -gt 0) { $taramaSonuc = "$supheli şüpheli satır" }
    [void]$rapor.AppendLine('')
    [void]$rapor.AppendLine("### Gizli bilgi taraması: $taramaSonuc")

    # Doğrulama komutları (projeler.json ve görev tanımından; yapay zeka üretmez)
    $komutlar = @()
    $p = Proje-Bul $G.proje
    if ($p -and $p.dogrulama) { $komutlar += @($p.dogrulama) }
    if ($G.dogrulama) { $komutlar += @($G.dogrulama) }
    [void]$rapor.AppendLine('')
    [void]$rapor.AppendLine('### Doğrulama komutları')
    if (-not $komutlar) { [void]$rapor.AppendLine('- (bu projede tanımlı doğrulama komutu yok)') }
    $i = 0
    foreach ($k in $komutlar) {
        $i++
        $cik = Join-Path $tk "dogrulama-$i.txt"
        $s = Surec-Calistir -Komut $k -Cikti $cik -Klasor $wt -ZamanAsimiDk ([int]$Ayar.zaman_asimi_dk.dogrulama) -Etiket "doğrulama $i"
        $durum = "KALDI (kod $($s.kod))"
        if ($s.zaman_asimi) { $durum = 'ZAMAN AŞIMI' } elseif ($s.kod -eq 0) { $durum = 'GEÇTİ' }
        [void]$rapor.AppendLine("- ``$k`` -> **$durum** ($($s.sure_sn) sn)")
        [void]$rapor.AppendLine('```')
        [void]$rapor.AppendLine((Son-Satirlar (Metin-Oku $cik) 25))
        [void]$rapor.AppendLine('```')
        if ($s.zaman_asimi -or $s.kod -ne 0) { $sorunlar.Add("Doğrulama başarısız: $k ($durum)") }
    }

    $gecti = ($sorunlar.Count -eq 0)
    $baslik = 'KALDI'; if ($gecti) { $baslik = 'GEÇTİ' }
    $metin = "## Otomatik kontrol: $baslik`n`n"
    if (-not $gecti) { $metin += "### Sorunlar`n" + (($sorunlar | ForEach-Object { "- $_" }) -join "`n") + "`n`n" }
    $metin += $rapor.ToString()
    Metin-Yaz (Join-Path $tk 'kontrol.md') $metin
    Ayarla $G 'son_kontrol' $baslik
    # Engineering Manager planda QA testini açtıysa önce QA Engineer test yazıp koşturur (planlama.ps1 > Adim-Test)
    $sonraki = 'denetim'; if (QA-Testi-Var $G) { $sonraki = 'test' }
    if ($gecti) { Asama-Gec $G $sonraki 'otomatik kontroller geçti' ('{0} dosya, {1} komut' -f $dosyalar.Count, @($komutlar).Count) }
    else { Yeni-Tur $G $metin ('otomatik kontroller kaldı: ' + ($sorunlar -join '; ')) }
}

function Adim-Denetim($G) {
    $tk = Tur-Klasoru $G
    $d = Diff-Hazirla $G
    $istem = Sablon-Doldur 'denetci.md' @{
        GOREV = (Gorev-Metni $G); PLAN = (Plan-Metni $G)
        GELISTIRICI_OZET = (Metin-Oku (Join-Path $tk 'gelistirici-ozet.md'))
        KONTROL = (Metin-Oku (Join-Path $tk 'kontrol.md')); TEST = (Test-Raporu-Metni $G)
        DIFF_OZET = $d.stat; DIFF = $d.diff
    }
    # Yazar kendi işini denetlemesin
    $haric = @(); if ($G.gelistirici) { $haric = @([string]$G.gelistirici) }
    $r = Ajan-Cagir -Rol 'denetci' -Istem $istem -Klasor $G.calisma_klasoru -KayitKlasoru $tk -Etiket 'denetim' -Haric $haric
    if (-not $r.basarili) { Adim-Basarisiz $G "Code Reviewer çalışamadı: $($r.hata)"; return }
    Metin-Yaz (Join-Path $tk 'denetim.md') $r.metin
    Ayarla $G 'denetci' ('{0}/{1}' -f $r.arac, $r.model)
    switch (Karar-Oku $r.metin) {
        'ONAY' {
            if (@($G.ek_inceleme | Where-Object { $_ }).Count) {
                # Code Reviewer onayladı; lider güvenlik / mimari ek incelemesi istemişti
                $ek = Ek-Incelemeler $G $tk $d
                if ($ek.yardim) { Adim-Basarisiz $G 'ek inceleme ekip içi yardım istedi'; return }
                if ($ek.duzelt) {
                    Gecmis-Ekle $G 'ek inceleme düzeltme istedi' '' $r
                    Yeni-Tur $G ("## Ek inceleme düzeltme istedi`n`n" + $ek.duzelt_metni) 'ek inceleme düzeltme istedi'
                    return
                }
            }
            $sonraki = 'tamamla'; if ($Ayar.gorev.lider_kabul) { $sonraki = 'kabul' }
            Asama-Gec $G $sonraki 'Code Reviewer onayladı' '' $r
        }
        'DUZELT' {
            Gecmis-Ekle $G 'Code Reviewer düzeltme istedi' '' $r
            Yeni-Tur $G ("## Code Reviewer düzeltme istedi`n`n" + $r.metin) 'Code Reviewer düzeltme istedi'
        }
        default { Adim-Basarisiz $G "Denetim çıktısında KARAR satırı yok ($($r.arac))" }
    }
}

function Adim-Kabul($G) {
    $tk = Tur-Klasoru $G
    $d = Diff-Hazirla $G
    $istem = Sablon-Doldur 'lider-kabul.md' @{
        GOREV = (Gorev-Metni $G); PLAN = (Plan-Metni $G)
        GELISTIRICI_OZET = (Metin-Oku (Join-Path $tk 'gelistirici-ozet.md'))
        KONTROL = (Metin-Oku (Join-Path $tk 'kontrol.md'))
        DENETIM = ((Metin-Oku (Join-Path $tk 'denetim.md')) + (Ek-Inceleme-Raporlari $tk)); TEST = (Test-Raporu-Metni $G)
        DIFF_OZET = $d.stat; DIFF = $d.diff
    }
    $r = Ajan-Cagir -Rol 'lider' -Istem $istem -Klasor $G.calisma_klasoru -KayitKlasoru $tk -Etiket 'kabul'
    if (-not $r.basarili) { Adim-Basarisiz $G "Engineering Manager son kararı veremedi: $($r.hata)"; return }
    Metin-Yaz (Join-Path $tk 'kabul.md') $r.metin
    switch (Karar-Oku $r.metin) {
        'KABUL' {
            Ayarla $G 'commit_mesaji' (Alan-Oku $r.metin 'COMMIT')
            Ayarla $G 'ozet' (Alan-Oku $r.metin 'OZET')
            # Sıradaki aşama için kullanıcının onayı gerekiyorsa iş bitince "tamam" değil "onay_bekliyor" olur (bekleyenler.ps1 > Is-Bitir)
            Ayarla $G 'onay_iste' (Alan-Oku $r.metin 'ONAY_ISTE')
            Ayarla $G 'onay_sonrasi_is' (Alan-Oku $r.metin 'ONAY_SONRASI')
            # Teslim kartı (teslim.ps1): isteğe bağlı "nasıl açılır" ve "kalan / bilinen sorunlar" satırları
            Ayarla $G 'nasil_acilir' (Alan-Oku $r.metin 'NASIL_ACILIR')
            Ayarla $G 'kalan_sorunlar' (Alan-Oku $r.metin 'KALAN')
            Asama-Gec $G 'tamamla' 'Engineering Manager kabul etti' '' $r
        }
        'RET' {
            Gecmis-Ekle $G 'Engineering Manager reddetti' '' $r
            Yeni-Tur $G ("## Engineering Manager reddetti`n`n" + $r.metin) 'Engineering Manager reddetti'
        }
        default { Adim-Basarisiz $G "Kabul çıktısında KARAR satırı yok ($($r.arac))" }
    }
}

function Adim-Tamamla($G) {
    $wt = $G.calisma_klasoru
    $gk = Gorev-Klasoru $G.id
    # Onay kapısı: bu turda Code Reviewer (QA testi yapıldıysa QA Engineer da) onaylamadan commit yok (planlama.ps1 > Onay-Durumu)
    $od = Onay-Durumu $G
    if ((Planlama-Ayari).onay_kapisi -and $od.eksik.Count -and -not $od.kullanici) {
        $geri = 'denetim'; if ($od.eksik -contains 'QA Engineer onayı') { $geri = 'test' }
        Asama-Gec $G $geri 'onay kapısı: commit edilmedi' ('eksik: ' + ($od.eksik -join ', '))
        Gunluk "Görev $($G.id): onay kapısı commit'i durdurdu (eksik: $($od.eksik -join ', '))" 'UYARI'
        return
    }
    $onayMetni = ''
    if ($od.onay.Count) { $onayMetni = 'Approvals: ' + ((($od.onay -join ' · ') -creplace '\bONAY\b', 'APPROVED') -creplace '\bKABUL\b', 'ACCEPTED') }
    if ($od.eksik.Count -and $od.kullanici) { $onayMetni = ($onayMetni + "`n" + 'Approval gate: completed by the user on the board (missing: ' + (($od.eksik -join ', ') -replace ' onayı', '') + ')').Trim() }
    $gelistirenler = "Full-Stack Developer: $($G.gelistirici)"
    $isler = Gelistirme-Isleri $G
    if ($isler.Count) { $gelistirenler = 'Development: ' + (($isler | ForEach-Object { '{0} ({1})' -f (Calisan-Adi ([string]$_.rol)), $_.arac }) -join ' → ') }
    Git-Calistir $wt @('add', '-A') | Out-Null
    Git-Calistir $wt @('diff', '--cached', '--quiet') -Sessiz | Out-Null
    $bekleyenVar = ($script:GitKod -ne 0)
    if ($bekleyenVar) {
        $baslik = [string]$G.commit_mesaji
        if (-not $baslik) { $baslik = [string]$G.baslik }
        if ($baslik.Length -gt 72) { $baslik = $baslik.Substring(0, 72) }
        $govde = @(
            $baslik, '',
            "AI Office job: $($G.id)",
            "Engineering Manager: $($G.lider) | $gelistirenler | Code Reviewer: $($G.denetci) | Round: $($G.tur)"
        )
        if ($onayMetni) { $govde += $onayMetni }
        $govde = $govde -join "`n"
        $mf = Join-Path $gk 'commit-mesaji.txt'
        Metin-Yaz $mf $govde
        $kimlik = @()
        $eposta = Git-Calistir $wt @('config', 'user.email') -Sessiz
        if (-not $eposta) { $kimlik = @('-c', 'user.name=AI Office', '-c', 'user.email=ai-office@localhost') }
        Git-Calistir $wt ($kimlik + @('commit', '-q', '-F', $mf)) | Out-Null
    }
    $commit = Git-Calistir $wt @('rev-parse', '--short', 'HEAD')
    if ($commit -eq ([string]$G.temel_commit).Substring(0, $commit.Length)) { Takildi $G 'Commit edilecek değişiklik bulunamadı.'; return }
    Ayarla $G 'commit' $commit
    Git-Calistir $G.klasor @('worktree', 'remove', $wt) -Sessiz | Out-Null
    Ayarla $G 'calisma_klasoru_kaldirildi' ($script:GitKod -eq 0)
    # Ofisin kendi kodu: commit'ten sonra canlıya alma aşaması (kendini.ps1 > Adim-CanliyaAl)
    if (Kendi-Projesi-mi $G) { Asama-Gec $G 'canliya_al' 'commit edildi; canlıya alınacak' "$($G.dal) @ $commit"; return }
    # Dürüst bitiş: kullanıcının onayı istendiyse iş "Onayını bekliyor"da kalır, kart açılır ve "tamamlandı" bildirimi gitmez
    # Kapı teslim kartını reddettiyse Is-Bitir $true döner (iş takıldı; "tamamlandı" bildirimi gitmez)
    if (Is-Bitir $G 'commit edildi' "$($G.dal) @ $commit") { return }
    Sayac-Artir 'tamamlanan'
    # #0360: the main loop merges the branch and then sends the message with the result (birlestir.ps1 > InvokeAutoMerge);
    # a job that is not merged automatically gets its message now
    if (& $script:SetAutoMergeWaiting $G) { return }
    & $script:SendTaskCompleted $G
}

# ---------------------------------------------------------------- görev seçimi ve ilerletme
# Kullanıcının komutla değiştirdiği alanlar: adım sürerken diske yazılmış olabilir, adım sonucu bunları ezmesin
$script:KomutAlanlari = @('devralan', 'komutlar')
$script:IlerletmeAtlandi = $false
function Kayit-Daha-Yeni($A, $B) { try { return ([datetime][string]$A.guncelleme -gt [datetime][string]$B.guncelleme) } catch { return $false } }
# Görevin bir adımını yürütür. Görev kilidini tutar: işi aynı anda başka bir süreç (paralel hat) yürütüyorsa hiçbir şey yapmaz
# ($script:IlerletmeAtlandi). Sıra seçildikten sonra kayıt değiştiyse (komut, taşıma) bellekteki kopya diskten tazelenir.
function Gorev-Ilerlet($G) {
    $script:IlerletmeAtlandi = $false
    $kilit = Gorev-Kilidi-Al $G.id
    if (-not $kilit) {
        $script:IlerletmeAtlandi = $true
        Gunluk "Görev $($G.id) şu an başka bir süreçte (paralel hat) yürütülüyor; bu turda atlandı"
        return
    }
    try {
        $d = Gorev-Diskten $G.id
        if ($d -and ([string]$d.asama -eq 'iptal' -or (Kayit-Daha-Yeni $d $G))) { foreach ($p in $d.PSObject.Properties) { Ayarla $G $p.Name $p.Value } }
        if ($AktifAsamalar -notcontains [string]$G.asama) { $script:IlerletmeAtlandi = $true; return }
        $recordKey = '{0}|{1}' -f $G.asama, $G.tur
        if ($script:TaskRecordWriteBlocks.ContainsKey([string]$G.id) -and [string]$script:TaskRecordWriteBlocks[[string]$G.id] -ceq $recordKey) {
            $script:IlerletmeAtlandi = $true
            Gunluk "Task $($G.id): previous stage result could not be saved; refusing to execute the same stage again." 'HATA'
            return
        }
        # E05a: a canonical record with an alias conflict, an unknown workflow stage or an unsupported schemaVersion is held for review
        if (Get-Command Test-RecordAdvanceable -ErrorAction SilentlyContinue) {
            $ham = Json-Oku (Join-Path (Gorev-Klasoru $G.id) 'durum.json')
            if ($ham -and -not (Test-RecordAdvanceable $ham 'task')) {
                $script:IlerletmeAtlandi = $true
                Gunluk "Task $($G.id): record held for review (alias conflict, unknown stage or unsupported schemaVersion); not advanced" 'UYARI'
                return
            }
        }
        $script:TaskRecordWriteFailure = $null
        $script:TaskRecordWriteResult = $null
        Gorev-Ilerlet-Adim $G
        if ($script:TaskRecordWriteFailure) {
            $script:TaskRecordWriteBlocks[[string]$G.id] = $recordKey
            # Parallel callers already stop on this flag; the main loop below additionally counts and reports the write failure.
            $script:IlerletmeAtlandi = $true
        }
    } finally {
        $script:RolDegisimi = $null
        Gorev-Kilidi-Birak $kilit
    }
}
function Gorev-Ilerlet-Adim($G) {
    $script:AktifGorev = $G.id
    $script:AktifAdim = $G.asama
    $kr = Manifest-Rol-Karantina (Adim-Sahibi $G) -Gorev ([string]$G.id)
    if ($kr) {
        Ayarla $G 'manifest_bekleme' ("karantinada: $($kr.tur)")
        Gunluk "Görev $($G.id) bekliyor: karantinada: $($kr.tur)" 'UYARI'
        Gorev-Kaydet $G
        return
    }
    if ($G.PSObject.Properties['manifest_bekleme']) { $G.PSObject.Properties.Remove('manifest_bekleme') }
    $basAsama = [string]$G.asama
    $basTur = $G.tur
    $script:YardimIstegi = $null
    $script:SinirBeklemesi = $null
    $script:BekleyenPuan = $null
    $script:AdimBaslangic = Get-Date
    if ($G.one_al) { Ayarla $G 'one_al' $false }
    Rol-Degisimi-Kur $G
    Kalp 'çalışıyor'
    $ek = ''; if ($script:RolDegisimi) { $ek = ' (devralan: ' + (($script:RolDegisimi.GetEnumerator() | ForEach-Object { "$($_.Key) -> $($_.Value)" }) -join ', ') + ')' }
    Gunluk "Görev $($G.id) [$($G.asama), tur $($G.tur)] ilerletiliyor$ek"
    try {
        if ($G.asama -eq 'yardim') { Yardim-Yonlendir $G }
        elseif ($G.asama -eq 'analiz' -and @('altyapi', 'uzman') -notcontains [string]$G.tip) { Adim-Analiz $G }
        elseif ($G.tip -eq 'altyapi') { Altyapi-Adim $G }
        elseif ($G.tip -eq 'uzman') { Uzman-Adim $G }
        elseif ($G.tip -eq 'danisman') { Danisman-Adim $G }
        elseif ($G.tip -eq 'genel') { Genel-Adim $G }
        elseif ($G.tip -eq 'yaratici') { Yaratici-Adim $G }   # fikir hattı (yaratici.ps1)
        else { switch ($G.asama) {
            'yeni'       { Adim-Hazirla $G }
            'kesif'      { Adim-Kesif $G }
            'plan'       { Adim-Plan $G }
            'gelistirme' { Adim-Gelistirme $G }
            'kontrol'    { Adim-Kontrol $G }
            'test'       { Adim-Test $G }
            'denetim'    { Adim-Denetim $G }
            'kabul'      { Adim-Kabul $G }
            'tamamla'    { Adim-Tamamla $G }
            'canliya_al' { Adim-CanliyaAl $G }
        } }
    } catch {
        $h = $_.Exception.Message
        Gunluk ("Görev {0} '{1}' hata: {2} @ {3}" -f $G.id, $G.asama, $h, ($_.InvocationInfo.PositionMessage -replace '\s+', ' ')) 'HATA'
        Adim-Basarisiz $G $h
    }
    # Adım (ajan çağrısı) sürerken kullanıcı görevi iptal ettiyse bellekteki eski kopya iptali ezmesin:
    # diskteki kaydı yeniden oku; iptalse adımın sonucunu yazma, yalnızca geçmişe not düş.
    $disk = Gorev-Diskten $G.id
    $tasindi = Gorev-Elle-Tasindi-mi $disk
    $script:AdimBaslangic = $null
    if ($disk -and [string]$disk.asama -ne 'iptal' -and $tasindi) {
        # Kullanıcı adım sürerken işi panoda başka aşamaya taşıdı: adımın sonucu taşımayı ezmesin
        $ne = "'{0}' adımı (tur {1}) panoda taşındıktan sonra bitti; sonucu kaydedilmedi" -f (Asama-Adi $basAsama), $basTur
        Gecmis-Ekle $disk 'taşıma sonrası adım sonucu yok sayıldı' $ne
        $script:BekleyenPuan = $null
        Gorev-Kaydet $disk
        Gunluk "Görev $($G.id) adım sürerken panoda taşınmış ($($disk.elle_tasima.onceki) -> $($disk.asama)); adım sonucu yok sayıldı" 'UYARI'
        return
    }
    if ($disk -and [string]$disk.asama -eq 'iptal') {
        $ne = "'{0}' adımı (tur {1}) iptalden sonra bitti; sonucu kaydedilmedi" -f (Asama-Adi $basAsama), $basTur
        if ([string]$G.asama -ne $basAsama -or [string]$G.tur -ne [string]$basTur) { $ne += " (adım görevi '{0}', tur {1} durumuna taşıyacaktı)" -f (Asama-Adi $G.asama), $G.tur }
        Gecmis-Ekle $disk 'iptal sonrası adım sonucu yok sayıldı' $ne
        Gorev-Kaydet $disk
        Gunluk "Görev $($G.id) adım sürerken iptal edilmiş; adım sonucu yok sayıldı, görev iptalde kaldı" 'UYARI'
        return
    }
    # Adım sürerken kullanıcı komut verdiyse (devralma, komut geçmişi) adım sonucu bunları ezmesin
    if ($disk) { foreach ($a in $KomutAlanlari) { if ($disk.PSObject.Properties[$a]) { Ayarla $G $a $disk.$a } } }
    Gorev-Kaydet $G
}
# #0297 H05: kaydı yazılamayan adım (görev kimliği -> "aşama|tur") aynı aşamada yeniden yürütülmez; diskteki kayıt değişince
# (kullanıcı taşıdı, başka yol yazdı) ya da başarılı bir yazımdan sonra engel kalkar. Bellekte tutulur (döngü yeniden yüklenince sıfırlanır).
$script:TaskRecordWriteBlocks = @{}
function Siradaki-Gorev {
    $simdi = Get-Date
    $script:LastPickTime = $simdi   # Bekle
    $adaylar = @(Gorevleri-Listele | Where-Object {
        ($AktifAsamalar -contains $_.asama) -and (-not $_.sonraki_deneme -or ([datetime]$_.sonraki_deneme) -le $simdi) -and
        -not (Gorev-Kilitli-mi $_.id) -and   # paralel hatta yürüyen işi alma
        -not ($script:TaskRecordWriteBlocks.ContainsKey([string]$_.id) -and [string]$script:TaskRecordWriteBlocks[[string]$_.id] -ceq ('{0}|{1}' -f $_.asama, $_.tur))
    })
    if ($adaylar.Count -eq 0) { return $null }
    $hazir = @()
    foreach ($aday in $adaylar) {
        $kr = Manifest-Rol-Karantina (Adim-Sahibi $aday) -Gorev ([string]$aday.id)
        if ($kr) {
            $neden = "karantinada: $($kr.tur)"
            if ([string]$aday.manifest_bekleme -cne $neden) {
                Ayarla $aday 'manifest_bekleme' $neden
                Gorev-Kaydet $aday
                Gunluk "Görev $($aday.id) bekliyor: $neden" 'UYARI'
            }
            continue
        }
        if ($aday.PSObject.Properties['manifest_bekleme']) {
            $aday.PSObject.Properties.Remove('manifest_bekleme'); Gorev-Kaydet $aday
        }
        $hazir += $aday
    }
    $adaylar = $hazir
    # Önce kullanıcının komutla öne aldığı işler, sonra başlamış işleri bitir, sonra öncelik (1 en yüksek), sonra eklenme sırası
    return ($adaylar | Sort-Object @{ e = { if ($_.one_al) { 0 } else { 1 } } }, @{ e = { if ($_.asama -eq 'yeni') { 1 } else { 0 } } }, @{ e = { [int]$_.oncelik } }, @{ e = { $_.id } } | Select-Object -First 1)
}
function Bekleyenleri-Kontrol {
    # Önce Bekleyenler kartlarından gelen yanıtlar (bekleyenler.ps1); kart yanıtı gorev.md'ye de eklendiğinden aşağıdaki eski
    # gorev.md yolu aynı yanıtı ikinci kez işlemez (iş artık bekliyor_kullanici değildir). Hata döngüyü durdurmaz.
    try { Kart-Yanitlarini-Isle } catch { Gunluk "Kart yanıtları işlenemedi: $($_.Exception.Message)" 'UYARI' }
    foreach ($g in (Gorevleri-Listele)) {
        if ($g.asama -ne 'bekliyor_kullanici' -or -not $g.soru_zamani) { continue }
        $f = Join-Path (Gorev-Klasoru $g.id) 'gorev.md'
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).LastWriteTime -gt [datetime]$g.soru_zamani) {
            Gecmis-Ekle $g 'kullanıcı gorev.md dosyasını güncelledi'
            # Ekip içi yardım isteği kullanıcıya sorulduysa iş kaldığı aşamadan sürer; değilse yeniden planlanır
            $hedef = 'plan'
            if ($g.soru_donus_asama -and ($AktifAsamalar -contains [string]$g.soru_donus_asama)) {
                $hedef = [string]$g.soru_donus_asama
                Ayarla $g 'soru_donus_asama' ''
                # Product Managerʼın sorusuysa yanıtı görev metninden okur; ekip içi yardım sonuçlarına ekleme
                if ($hedef -ne 'analiz') { Yardim-Sonucu-Ekle $g 'Kullanıcının yanıtı' 'Kullanıcı yanıtını görev tanımının "Notlar ve yanıtlar" bölümüne yazdı (GÖREV metnine bak).' }
            }
            $g.asama = $hedef; $g.deneme = 0
            Gorev-Kaydet $g
            Gunluk "Görev $($g.id): kullanıcı yanıt verdi, '$hedef' aşamasından sürecek"
        }
    }
}
function Mesaide-mi {
    $s = [string]$Ayar.dongu.calisma_saatleri
    if (-not $s -or $s -eq '00:00-24:00') { return $true }
    $p = $s -split '-'
    $an = (Get-Date).TimeOfDay
    $b = [timespan]::Parse($p[0])
    $e = [timespan]::FromHours(24); if ($p[1] -ne '24:00') { $e = [timespan]::Parse($p[1]) }
    if ($b -le $e) { return ($an -ge $b -and $an -lt $e) }
    return ($an -ge $b -or $an -lt $e)
}
function Betik-Damgasi {
    $f = Get-ChildItem -LiteralPath $KodKok -Filter '*.ps1' | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
    return $f.LastWriteTimeUtc.Ticks
}
function Bekle([int]$Sn) {
    $bas = Get-Date
    $bitis = $bas.AddSeconds($Sn)
    # A job whose retry time comes earlier ends the wait at that time (it used to start up to $Sn seconds late). Counted from the moment
    # the last job was picked, so a time that passed since then is not missed.
    $secim = $bas; if ($script:LastPickTime -and $script:LastPickTime -lt $bas) { $secim = $script:LastPickTime }
    foreach ($g in @(Gorevleri-Listele)) {
        if ($AktifAsamalar -notcontains [string]$g.asama -or -not $g.sonraki_deneme) { continue }
        $sd = $null; try { $sd = [datetime]$g.sonraki_deneme } catch { $sd = $null }
        if ($sd -and $sd -gt $secim -and $sd -lt $bitis) { $bitis = $sd }
    }
    $pilotAcik = @((Manifest-Ayari).pilot | Where-Object { Manifest-Pilot-mi ([string]$_) }).Count -gt 0
    $manifestDamga = ''; if ($pilotAcik) { $manifestDamga = (Manifest-Yukle).imzalar | ConvertTo-Json -Compress }
    while ((Get-Date) -lt $bitis) {
        $beklemeSn = 20; if ($pilotAcik) { $beklemeSn = 1 }
        $kalanSn = [int][Math]::Ceiling(($bitis - (Get-Date)).TotalSeconds)
        Start-Sleep -Seconds ([Math]::Max(1, [Math]::Min($beklemeSn, $kalanSn)))
        if ($pilotAcik -and $manifestDamga -cne ((Manifest-Yukle).imzalar | ConvertTo-Json -Compress)) { return }
        Kalp 'boşta'
        if (Test-Path (Join-Path $Kok 'DURDUR')) { return }
        if (Test-Path -LiteralPath (Yonetim-Istek-Yolu)) { return }   # panelden CTO değerlendirmesi istendi
        # Yeni görev eklendiyse ya da bir görev düzenlendiyse beklemeyi kes
        # (both files are at the top of the job folder; a search through all files of all jobs took seconds every 20 s)
        $isler = @(); try { $isler = [IO.Directory]::GetDirectories($YolGorev) } catch { $isler = @() }
        foreach ($d in $isler) {
            # the folder's own time changes when a file appears in it (a card answer, a stop file)
            if ([IO.Directory]::GetLastWriteTime($d) -gt $bas -or [IO.File]::GetLastWriteTime([IO.Path]::Combine($d, 'durum.json')) -gt $bas -or [IO.File]::GetLastWriteTime([IO.Path]::Combine($d, 'gorev.md')) -gt $bas) { return }
        }
    }
}
function Ekip-Durumu-Kisa {
    $parca = @()
    foreach ($rol in @('cto', 'lider', 'gelistirici', 'denetci', 'sistem', 'ag', 'fikirci', 'elestirmen', 'planlamaci', 'maliyet', 'karar-verici', 'puanlayici', 'sorun-giderici')) {
        if (-not $Ayar.roller.$rol) { continue }
        $ilk = $null
        foreach ($g in @($Ayar.roller.$rol)) { if (-not (Arac-Uygun $g)) { $ilk = $g; break } }
        $ad = $rol; if ($rol -eq 'lider') { $ad = Calisan-Adi 'lider' } elseif ($rol -eq 'cto') { $ad = 'CTO' }
        if ($ilk) { $parca += ('{0}: {1}' -f $ad, $ilk.arac) } else { $parca += "${ad}: YOK" }
    }
    return ($parca -join ', ')
}

# ---------------------------------------------------------------- ana döngü
function Ekip-Dongusu {
    param([int]$AdimSiniri = 0, [switch]$BosBitir)
    $damga = Betik-Damgasi
    # #0297 H06: a failure before the loop's own try (settings, startup report, first notification) used to end the process without
    # reaching the safety net, so a deployment that broke start-up was never rolled back. Within guvenlik_agi_dk of the last deployment
    # such a failure now counts as a loop failure: the last deployment is rolled back and the loop reloads the previous code.
    # The pending-deployment recovery below throws on purpose and is not routed here (its own restore already failed).
    $kurtarmaHatasi = ''
    try {
        Ayarlari-Yukle
        # #0297 H01: yarım kalmış bir canlıya alma (kendini.ps1 günlüğü) her eşitlemeden önce tamamlanır ya da geri alınır. Günlük yoksa
        # (eski kayıtlar dahil) hiçbir şey yapmaz. Kurtarma başarısızsa karışık sürümle döngüye girilmez.
        if (Get-Command Resume-PendingDeployment -ErrorAction SilentlyContinue) {
            $yk = Resume-PendingDeployment
            if ($yk) { Gunluk "Yarım canlıya alma: $yk" 'HATA'; $kurtarmaHatasi = "Pending deployment recovery failed: $yk"; throw $kurtarmaHatasi }
        }
        # Ofisin kendi kodu için ayna depo ve proje kaydı (yalnızca ana kat; yoksa oluşturur)
        try { Kendi-Projesi-Hazirla } catch { Gunluk "Ofisin kaynak deposu hazırlanamadı: $($_.Exception.Message)" 'UYARI' }
        # Bir kez (yalnız ana kat): "tamam" görünüp onay bekleyen eski işler Bekleyenler kutusuna alınır (bekleyenler.ps1)
        try { Bekleyen-Gecisi } catch { Gunluk "Bekleyenler geçişi yapılamadı: $($_.Exception.Message)" 'UYARI' }
        $script:JobListCache = $null   # this move changes closed jobs from the list; start the loop with what is on the disk
        Gunluk "=== $(Ofis-Adi) döngüsü başladı (PID $PID, kat: $KatKimligi) ==="
        $sirada = @(Gorevleri-Listele | Where-Object { $AktifAsamalar -contains $_.asama }).Count
        Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.officeStarted.title' '{OFFICE} mesaiye başladı' @{ OFFICE = (Ofis-Adi) }) -Metin (& $script:OfficeTextOrLegacy 'notify.officeStarted.body' 'Sırada {COUNT} görev var. Ekip: {TEAM}' @{ COUNT = $sirada; TEAM = (Ekip-Durumu-Kisa) }) -Anahtar 'mesai' -AralikDk 240
        Rapor-Uret
    } catch {
        $baslangicHatasi = $_
        if (-not $kurtarmaHatasi) {
            Gunluk ('Döngü başlatılamadı: {0}' -f $baslangicHatasi.Exception.Message) 'HATA'
            $geriAlindi = $false
            # Start-up failure = the loop cannot run at all, so it counts as the safety net's threshold (3) at once
            try { $geriAlindi = [bool](Canliya-Alim-Guvenlik-Agi 3) } catch { Gunluk "Güvenlik ağı çalışamadı: $($_.Exception.Message)" 'HATA' }
            if ($geriAlindi) { Gunluk 'Son canlıya alma geri alındı (döngü başlatılamıyordu); önceki kodla yeniden yükleniyor' 'UYARI'; return 'yeniden' }
        }
        throw $baslangicHatasi
    }
    $adim = 0
    $hataSayisi = 0
    $sonRapor = Get-Date
    $durdurGunlendi = $false
    while ($true) {
        try {
            Ayarlari-Yukle
            & $script:SetOfficeProcessors
            Kalp 'döngü'
            if ((Betik-Damgasi) -ne $damga) { Gunluk 'Betikler güncellendi; döngü yeni sürümle yeniden yükleniyor'; return 'yeniden' }
            if (Test-Path (Join-Path $Kok 'DURDUR')) {
                # Alt katlar kapatılınca döngü çıkar; kat yeniden açılınca panel ya da bina bekçisi (ana katın baslat.ps1'i) başlatır
                if ($KatKimligi -ne 'ana' -and (Kat-Kapali-mi)) { Gunluk 'Kat kapatıldı; döngü çıkıyor'; return 'kapandi' }
                if (-not $durdurGunlendi) { Gunluk 'DURDUR dosyası var; ekip bekliyor'; $durdurGunlendi = $true }
                Kalp 'durduruldu'
                if ($BosBitir) { return 'bitti' }
                Start-Sleep -Seconds 60
                continue
            }
            $durdurGunlendi = $false
            Ozet-Kontrol
            if (-not (Mesaide-mi)) { Kalp 'mesai dışı'; Start-Sleep -Seconds 300; continue }
            # Daily model check (model-updates.ps1). Not with -BosBitir: a one-shot run makes no outside calls. An error does not stop the loop.
            if (-not $BosBitir) { try { & $script:InvokeModelUpdate } catch { Gunluk "Model update failed: $($_.Exception.Message)" 'UYARI' } }
            Bekleyenleri-Kontrol
            # #0360: merge accepted project jobs before the next job starts (birlestir.ps1); an error does not stop the loop
            try { [void](& $script:InvokeAutoMerge) } catch { Gunluk "Automatic merge failed: $($_.Exception.Message)" 'UYARI' }
            # Incident Manager: biten yardım işlerinin takılan işlerini sürdür, incelenmemiş takılma varsa önce onu incele
            Yardim-Gorevleri-Kontrol
            # Katlar arası yazışmalar: başka katlara giden işlerin durumu (iletisim.ps1); hata döngüyü durdurmaz
            try { Kat-Yazismalari-Senkron } catch { Gunluk "Kat yazışmaları izlenemedi: $($_.Exception.Message)" 'UYARI' }
            # Ekip içi yardım: yardım işleri biten görevler kaldıkları aşamadan sürer (yardim.ps1); başka kattan dönenler de
            Yardim-Bekleyenleri-Kontrol
            # #0375: a finished job of an enabled programme opens the next one (program-advance.ps1); an error does not stop the loop
            try { [void](& $script:InvokeProgramAdvance) } catch { Gunluk "Programme advance failed: $($_.Exception.Message)" 'UYARI' }
            $tg = Cozulecek-Gorev
            if ($tg) {
                Sorun-Gider $tg
                Rapor-Uret
                $sonRapor = Get-Date
                $hataSayisi = 0
                Start-Sleep -Seconds ([int]$Ayar.dongu.adim_arasi_sn)
                continue
            }
            $g = Siradaki-Gorev
            if (-not $g) {
                $script:AktifGorev = ''; $script:AktifAdim = ''
                if (((Get-Date) - $sonRapor).TotalMinutes -ge 10) { Rapor-Uret; $sonRapor = Get-Date }
                if ($BosBitir) { Gunluk 'Hazır görev kalmadı; döngüden çıkılıyor (-BosBitir)'; Rapor-Uret; return 'bitti' }
                # Ofis boştayken Incident Manager başarısız / iptal edilen işlerin kök nedenini kategorilere ayırır (cozucu.ps1)
                $kg = Kategorilenecek-Gorev
                if ($kg) { Kok-Neden-Belirle $kg; Start-Sleep -Seconds ([int]$Ayar.dongu.adim_arasi_sn); continue }
                # Ofis boştayken CTO dönemsel yönetim değerlendirmesi yapar (yonetim.ps1; hata döngüyü durdurmaz)
                if (Yonetim-Degerlendirmesi-Gerekli) { Yonetim-Degerlendir; Rapor-Uret; Start-Sleep -Seconds ([int]$Ayar.dongu.adim_arasi_sn); continue }
                Kalp 'boşta'
                Bekle ([int]$Ayar.dongu.bos_bekleme_sn)
                continue
            }
            $script:TaskRecordWriteFailure = $null
            $script:TaskRecordWriteResult = $null
            $basAnahtar = '{0}|{1}' -f $g.asama, $g.tur   # diskteki aşama: adım bellekteki kopyayı değiştirir
            Gorev-Ilerlet $g
            if ($script:TaskRecordWriteFailure) {
                # #0297 H05: adımın kaydı yazılamadı. Aynı aşama bu kayıt değişmeden yeniden yürütülmez, ardışık hata sayısı sıfırlanmaz
                $hataSayisi++
                $script:TaskRecordWriteBlocks[[string]$g.id] = $basAnahtar
                Gunluk ('Görev {0}: adımın kaydı yazılamadı ({1}); aynı aşama yeniden yürütülmeyecek ({2}. ardışık hata)' -f $g.id, $script:TaskRecordWriteFailure.error, $hataSayisi) 'HATA'
                if ($hataSayisi -ge 5) {
                    try { Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.loopError.title' '{OFFICE} hata veriyor' @{ OFFICE = (Ofis-Adi) }) -Metin (& $script:OfficeTextOrLegacy 'notify.loopError.body' 'Döngü üst üste {COUNT} kez hata verdi: {MESSAGE}' @{ COUNT = $hataSayisi; MESSAGE = (Kisalt ("görev kaydı yazılamadı: " + [string]$script:TaskRecordWriteFailure.error) 150) }) -Anahtar 'dongu-hata' -Onem 'yuksek' -AralikDk 120 } catch {}
                }
                Start-Sleep -Seconds ([Math]::Min(600, 30 * $hataSayisi))
                continue
            }
            $script:TaskRecordWriteBlocks.Remove([string]$g.id)
            Rapor-Uret
            $sonRapor = Get-Date
            $hataSayisi = 0
            $adim++
            if ($AdimSiniri -gt 0 -and $adim -ge $AdimSiniri) { Gunluk "Adım sınırına ulaşıldı ($AdimSiniri)"; return 'bitti' }
            Start-Sleep -Seconds ([int]$Ayar.dongu.adim_arasi_sn)
        } catch {
            $hataSayisi++
            $mesaj = $_.Exception.Message
            # Güvenlik ağı: son canlıya almadan sonra döngü üst üste hata veriyorsa geri al ve eski kodla yeniden yükle
            try { if (Canliya-Alim-Guvenlik-Agi $hataSayisi) { Gunluk 'Son canlıya alma geri alındı (döngü hata veriyordu); yeniden yükleniyor' 'UYARI'; return 'yeniden' } } catch {}
            Gunluk ('Döngü hatası ({0}. ardışık): {1} @ {2}' -f $hataSayisi, $mesaj, ($_.InvocationInfo.PositionMessage -replace '\s+', ' ')) 'HATA'
            if ($hataSayisi -ge 5) {
                try { Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.loopError.title' '{OFFICE} hata veriyor' @{ OFFICE = (Ofis-Adi) }) -Metin (& $script:OfficeTextOrLegacy 'notify.loopError.body' 'Döngü üst üste {COUNT} kez hata verdi: {MESSAGE}' @{ COUNT = $hataSayisi; MESSAGE = (Kisalt $mesaj 150) }) -Anahtar 'dongu-hata' -Onem 'yuksek' -AralikDk 120 } catch {}
            }
            Start-Sleep -Seconds ([Math]::Min(600, 30 * $hataSayisi))
        }
    }
}
