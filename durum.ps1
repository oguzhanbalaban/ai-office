<#
durum.ps1 - AI Ekip'in anlık durumu ve görev yönetimi.

  .\durum.ps1                       durum özeti
  .\durum.ps1 -Ac                   HTML raporu tarayıcıda aç
  .\durum.ps1 -Devam 0003           takılan/bekleyen görevi sürdür (gerekirse bir tur hakkı daha verir)
  .\durum.ps1 -Devam 0003 -Not "..."  sürdürürken Full-Stack Developerʼa kendi notunu ekle
  .\durum.ps1 -Iptal 0003           görevi iptal et (dal ve dosyalar silinmez)
  .\durum.ps1 -Tasi 0003 -Asama plan  görevi başka aşamaya taşı: yeni (baştan), plan, gelistirme, kontrol (incelemeye), tamamla
                                    (yazılım akışı: yeni > analiz > kesif > plan > gelistirme > kontrol > test > denetim > kabul > tamamla)
  .\durum.ps1 -Komut 0003 -Kim lider [-Emir devam|devral] [-Not "..."]
                                    çalışana doğrudan komut: devam = iş hemen ayrı hatta ilerler; devral = bu çalışan şu anki adımın
                                    sahibinin rolünü bu işte üstlenir (ayrıntı: komut.ps1). -Baslatma: hattı başlatma (panel başlatır)
  .\durum.ps1 -ParalelDurdur 0003   işin paralel hattını durdur (iş bulunduğu aşamada ana sıraya döner)
  .\durum.ps1 -Degerlendir          CTOʼdan yönetim değerlendirmesi iste (ofis boşalınca yapılır; rapor durum\yonetim\)
  .\durum.ps1 -Duraklat / -Surdur   tüm ekibi duraklat / sürdür (DURDUR dosyası)
  .\durum.ps1 -KilitleriSifirla     araç kilitlerini kaldır (ör. "claude auth login" yaptıktan sonra)
  .\durum.ps1 -KotaSifirla claude   ofisin günlük Claude hakkını sıfırla (claude | codex | gemini | hepsi): sayaç ve sınır kilitleri
                                    kalkar, sınır yüzünden takılan işler sürer; hesaptaki gerçek kota değişmez
  .\durum.ps1 -Birlestir 0003       kabul edilmiş işin dalını testler geçerse yereldeki main'e al (push yok; birlestir.ps1);
                                    sonuç "BIRLESTIR_SONUC: {json}" satırı olarak basılır ve görev kaydına yazılır
  .\durum.ps1 -YardimSifirla 0003   işin ekip içi yardım sayacını sıfırla (yedek alınır, geçmişe yazılır; iş yürütülüyorsa dokunulmaz);
                                    hak dolduğu için yanan deneme hakları geri verilir, bu yüzden takıldıysa sürdürülür (yardim.ps1)
#>
param([string]$YardimSifirla, [string]$Birlestir, [string]$GeriAl, [string]$CanliyaAl, [string]$Id, [string]$Devam, [string]$Not, [string]$Iptal, [string]$Tasi, [string]$Asama, [string]$Komut, [string]$Kim, [string]$Emir = 'devam',
    [switch]$Baslatma, [string]$ParalelDurdur, [switch]$Ac, [switch]$Duraklat, [switch]$Surdur, [switch]$KilitleriSifirla, [switch]$Degerlendir, [string]$KotaSifirla)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ortak.ps1')
. (Join-Path $PSScriptRoot 'rapor.ps1')
. (Join-Path $PSScriptRoot 'ekip.ps1')
Ayarlari-Yukle
# E03b: visible output from the catalog (cli.status.*) in the floor's language; stage names from stage.<value>. Machine lines read by
# the panel and tests (PARALEL:, BIRLESTIR_SONUC:) and the stored records (history, DURDUR file) are unchanged.
$mt = $script:OfficeTextOrLegacy
$asamaAdiYerel = $script:OfficeStageName
if (-not ($asamaAdiYerel -is [scriptblock])) { $asamaAdiYerel = { param([string]$Stage, [string]$Language = '') Asama-Adi $Stage } }
# One look-up per stage: each look-up reads the staff and settings files again, and the table below asks for every job
$asamaAdiArayan = $asamaAdiYerel; $asamaAdiBulunan = @{}
$asamaAdiYerel = { param([string]$Stage) if (-not $asamaAdiBulunan.ContainsKey($Stage)) { $asamaAdiBulunan[$Stage] = [string](& $asamaAdiArayan $Stage) }; $asamaAdiBulunan[$Stage] }

function Gorev-Bul([string]$Kisa) {
    $d = Get-ChildItem -LiteralPath $YolGorev -Directory | Where-Object { $_.Name -eq $Kisa -or $_.Name -like "$Kisa-*" } | Select-Object -First 1
    # Kept canonical for now: yardimlasma.test.ps1 asserts this text (E03b follow-up: pin that test to TR, then localize)
    if (-not $d) { throw "Görev bulunamadı: $Kisa" }
    return (Gorev-Oku $d.Name)
}

$durdurDosyasi = Join-Path $Kok 'DURDUR'
if ($Duraklat) { Metin-Yaz $durdurDosyasi "Ekip $((Get-Date).ToString('dd.MM.yyyy HH:mm'))'de duraklatıldı.`n"; Write-Host (& $mt 'cli.status.paused' 'Ekip duraklatıldı (çalışan adım bitince bekler).') }
if ($Surdur -and (Test-Path -LiteralPath $durdurDosyasi)) { Remove-Item -LiteralPath $durdurDosyasi -Force; Write-Host (& $mt 'cli.status.resumed' 'Ekip sürdürülüyor.') }
if ($Degerlendir) {
    [void](Yonetim-Klasoru)
    Metin-Yaz (Yonetim-Istek-Yolu) ("Kullanıcı {0}ʼde istedi.`n" -f (Get-Date).ToString('dd.MM.yyyy HH:mm'))
    Write-Host (& $mt 'cli.status.reviewRequested' 'CTO değerlendirmesi istendi: ofis boşalınca (sırada iş yokken) yapılır.')
}
if ($KilitleriSifirla) { $kilitDosyasi = Join-Path $YolDurum 'kilitler.json'; & $script:InvokeLockedUpdate $kilitDosyasi { Json-Yaz (New-Object psobject) $kilitDosyasi } | Out-Null; Gunluk 'Araç kilitleri kaldırıldı (kullanıcı)'
    foreach ($g in @(Gorevleri-Listele)) {
        # jobs that only waited for a tool do not wait any longer
        $so = @(@($g.gecmis) | Where-Object { $_ } | Select-Object -Last 1)
        if ($g.sonraki_deneme -and $AktifAsamalar -contains [string]$g.asama -and $so.Count -and [string]$so[0].olay -eq 'sınır bekleniyor') { Ayarla $g 'sonraki_deneme' $null; Gorev-Kaydet $g }
    }
    Write-Host (& $mt 'cli.status.locksCleared' 'Araç kilitleri kaldırıldı; ekip bir sonraki adımda tüm araçları yeniden dener.') }
if ($KotaSifirla) {
    # Ofisin günlük hakkı (panel ↺): sayaç ve sınır kilitleri sıfırlanır, sınır yüzünden takılan işler sürer, yeniden denemeyi
    # bekleyenler beklemez (ortak.ps1 > Kota-Sifirla, Sinirdan-Duran-Gorevler)
    $r = Kota-Sifirla $KotaSifirla
    $adlar = @{ claude = 'Claude'; codex = 'Codex'; gemini = 'Gemini' }
    foreach ($a in $r.araclar) {
        $sinir = 0; if ($Ayar.gunluk_sinir -and $Ayar.gunluk_sinir.PSObject.Properties[$a]) { $sinir = [int]$Ayar.gunluk_sinir.$a }
        $sinirMetni = $(if ($sinir -gt 0) { [string]$sinir } else { & $mt 'cli.status.quotaUnlimited' 'sınırsız' })
        Write-Host (& $mt 'cli.status.quotaReset' '{TOOL} günlük hakkı sıfırlandı: bugün {USED} çağrı yapılmıştı, şimdi 0/{LIMIT}.' @{ TOOL = $adlar[$a]; USED = $r.onceki.$a; LIMIT = $sinirMetni })
    }
    if ($r.kilitler.Count) { Write-Host (& $mt 'cli.status.limitLocksRemoved' 'Kaldırılan sınır kilitleri: {LOCKS}' @{ LOCKS = ($r.kilitler -join ', ') }) }
    $hakAdi = @($r.araclar | ForEach-Object { $adlar[$_] }) -join ', '
    $duran = @(Sinirdan-Duran-Gorevler $r.araclar)
    foreach ($g in $duran) {
        if ([string]$g.asama -eq 'takildi') {
            Gecmis-Ekle $g 'günlük hak sıfırlandı' "$hakAdi hakkı sıfırlandı; iş sınır yüzünden takıldığı yerden sürüyor"
            Gorev-Surdur $g '' 'kullanıcı'
            Gorev-Kaydet $g
            Write-Host (& $mt 'cli.status.quotaResuming' 'Sürdürülüyor: #{ID} {TITLE} ({STAGE})' @{ ID = (No-Kisa $g.id); TITLE = $g.baslik; STAGE = (& $asamaAdiYerel ([string]$g.asama)) })
        } else {
            # Bu aşamada yalnız sınır yüzünden yanan deneme hakları geri verilir (ortak.ps1 > Sinir-Denemelerini-Geri-Ver)
            $geri = Sinir-Denemelerini-Geri-Ver $g
            $hakNotu = ''; if ($geri) { $hakNotu = "; sınır yüzünden yanan $geri deneme hakkı geri verildi" }
            Gecmis-Ekle $g 'günlük hak sıfırlandı' "$hakAdi hakkı sıfırlandı; beklemeden yeniden denenecek$hakNotu"
            Ayarla $g 'sonraki_deneme' $null
            Gorev-Kaydet $g
            $ekNot = ''; if ($geri) { $ekNot = ' ' + (& $mt 'cli.status.quotaAttemptsReturned' '({RETURNED} deneme hakkı geri verildi, deneme {ATTEMPT}/{MAX})' @{ RETURNED = $geri; ATTEMPT = $g.deneme; MAX = $Ayar.dongu.max_adim_denemesi }) }
            Write-Host (& $mt 'cli.status.quotaRetrying' 'Beklemeden yeniden denenecek: #{ID} {TITLE}{NOTE}' @{ ID = (No-Kisa $g.id); TITLE = $g.baslik; NOTE = $ekNot })
        }
    }
    if (-not $duran.Count) { Write-Host (& $mt 'cli.status.noLimitStopped' 'Sınır yüzünden duran iş yok.') }
}

if ($Devam) {
    $g = Gorev-Bul $Devam
    $kk = Enter-TaskRecordLock (Join-Path (Gorev-Klasoru ([string]$g.id)) 'durum.json')
    if (-not $kk) { throw 'Task record is busy; retry resume later.' }
    try {
    $g = Gorev-Oku ([string]$g.id)
    $iptaldi = ([string]$g.asama -eq 'iptal')
    # Ortak sürdürme mantığı (cozucu.ps1 > Gorev-Surdur): soru bekliyorsa yeniden plan; tur sınırına takıldıysa bir tur
    # daha; değilse takıldığı aşamadan. Kullanıcının "Devam" demesi Incident Managerʼın hakkını da sıfırlar.
    Gorev-Surdur $g $Not 'kullanıcı' 'Kullanıcının notu'
    # #0297 H04: iptali yalnız kullanıcının iptal edilmiş gördüğü işi bilerek sürdürmesi kaldırır (araya giren yeni iptal ezilmez)
    $ks = Gorev-Kaydet $g -IptaliKaldir:$iptaldi -PassThru
    } finally { Exit-TaskRecordLock $kk }
    if (-not $ks.ok) { throw "Görev kaydı yazılamadı ($($ks.error))." }
    Write-Host (& $mt 'cli.status.taskResuming' 'Görev {ID} sürdürülüyor: {STAGE} (tur {ROUND}/{MAX})' @{ ID = $g.id; STAGE = (& $asamaAdiYerel ([string]$g.asama)); ROUND = $g.tur; MAX = $g.max_tur })
}
if ($Tasi) {
    $g = Gorev-Bul $Tasi
    $kk = Enter-TaskRecordLock (Join-Path (Gorev-Klasoru ([string]$g.id)) 'durum.json')
    if (-not $kk) { throw 'Task record is busy; retry stage move later.' }
    try {
    $g = Gorev-Oku ([string]$g.id)
    $iptaldi = ([string]$g.asama -eq 'iptal')
    $m = Gorev-Asamaya-Tasi $g $Asama $Not
    # #0297 H04: panoda iptalden başka aşamaya taşımak kullanıcının bilerek yeniden açmasıdır; yalnız o zaman iptal kaldırılır
    $ks = Gorev-Kaydet $g -IptaliKaldir:$iptaldi -PassThru
    } finally { Exit-TaskRecordLock $kk }
    if (-not $ks.ok) { throw "Görev kaydı yazılamadı ($($ks.error))." }
    Write-Host (& $mt 'cli.status.taskMoved' 'Görev taşındı: {SUMMARY}' @{ SUMMARY = $m })
}
if ($Komut) {
    $g = Gorev-Bul $Komut
    if (-not $Kim) { throw '-Kim <kadro anahtarı> gerekli' }
    $s = Gorev-Komut-Ver $g $Kim $Emir $Not
    Write-Host "Komut: #$(No-Kisa $g.id) $($s.ozet)"
    if ($s.karar -eq 'paralel') {
        if ($Baslatma) { Write-Host "PARALEL: $($g.id)" }
        else { $hp = Paralel-Baslat $g.id $Kim $Emir; Write-Host (& $mt 'cli.status.parallelStarted' 'Paralel hat başladı (PID {PID}): iş ana sırayı beklemeden ilerliyor.' @{ PID = $hp }) }
    } elseif ($s.karar -eq 'surer') { Write-Host (& $mt 'cli.status.commandNextStep' 'İş şu an yürütülüyor; komut sonraki adımdan geçerli.') }
    else { Write-Host (& $mt 'cli.status.movedUp' 'Sırada öne alındı ({REASON}); ana döngü bir sonraki adımda bu işe geçer.' @{ REASON = $s.neden }) }
}
if ($ParalelDurdur) {
    $g = Gorev-Bul $ParalelDurdur
    Write-Host (Paralel-Durdur $g)
}
if ($YardimSifirla) {
    # Ekip içi yardım hakkını sıfırla (panel ↺; yardim.ps1 > Yardim-Sifirla): iş yürütülüyorsa dokunma; kilit alındıktan sonra
    # görev diskten yeniden okunur ki bayat kayıt yazılmasın
    $g = Gorev-Bul $YardimSifirla
    $gm = Gorev-Kilidi-Al ([string]$g.id)
    if (-not $gm) { throw "#$(No-Kisa $g.id) şu an yürütülüyor; ekip içi yardım hakkına dokunulmadı. Biraz sonra yeniden deneyin." }
    try { $g = Gorev-Oku ([string]$g.id); $ys = Yardim-Sifirla $g 'kullanıcı' } finally { Gorev-Kilidi-Birak $gm }
    Write-Host $ys.mesaj
    return
}
if ($Birlestir) {
    # Birleştir (birlestir.ps1): iş yürütülüyorsa dokunma; sonuç tek satır JSON (panel ve testler okur), ardından sade mesaj
    $g = Gorev-Bul $Birlestir
    $gm = Gorev-Kilidi-Al ([string]$g.id)
    if (-not $gm) { throw 'Bu iş şu an yürütülüyor; Birleştir biraz sonra yeniden denenmeli.' }
    try { $bs = Is-Birlestir $g } finally { Gorev-Kilidi-Birak $gm }
    Write-Host ('BIRLESTIR_SONUC: ' + ($bs | ConvertTo-Json -Depth 5 -Compress))
    Write-Host ([string]$bs.neden)
    return
}
if ($Id) { Gorev-Bul $Id; return }
# Ofisin kendi kodu: son canlıya almayı geri al / onay bekleyen değişikliği canlıya al (kendini.ps1)
if ($GeriAl) { $h = Canliya-Alimi-Geri-Al $GeriAl 'kullanıcı geri aldı'; if ($h) { throw $h }; Write-Host (& $mt 'cli.status.rolledBack' 'Geri alındı: {ID}' @{ ID = $GeriAl }); return }
if ($CanliyaAl) {
    $g = Gorev-Bul $CanliyaAl
    if (-not $g.canliya_alim -or [string]$g.canliya_alim.durum -ne 'bekliyor') { throw (& $mt 'cli.status.noPendingDeploy' 'Bu görevde canlıya alınmayı bekleyen değişiklik yok.') }
    Ayarla $g 'canliya_al_onaylandi' $true
    Gecmis-Ekle $g 'kullanıcı canlıya almayı onayladı'
    $g.asama = 'canliya_al'
    Gorev-Kaydet $g
    Write-Host (& $mt 'cli.status.deployQueued' 'Canlıya alınacak: {ID}' @{ ID = $g.id })
    return
}
if ($Iptal) {
    $g = Gorev-Bul $Iptal
    if ([string]$g.tip -eq 'yaratici' -and @('tamam', 'reddedildi') -contains [string]$g.asama) { throw 'Kapanmış fikir hattı işi iptal edilemez.' }
    # #0297 H04: oku-değiştir-yaz kayıt kilidi altında; aradaki yazımı ezmemek için kayıt kilit alındıktan sonra yeniden okunur
    $kk = Enter-TaskRecordLock (Join-Path (Gorev-Klasoru ([string]$g.id)) 'durum.json')
    if (-not $kk) { throw 'Görev kaydı şu an yazılıyor; iptal biraz sonra yeniden denenmeli.' }
    try {
        $taze = Gorev-Oku ([string]$g.id); if ($taze) { $g = $taze }
        Gecmis-Ekle $g 'kullanıcı iptal etti'
        $g.asama = 'iptal'
        $ks = Gorev-Kaydet $g -PassThru
    } finally { Exit-TaskRecordLock $kk }
    if (-not $ks.ok) { throw "Görev kaydı yazılamadı ($($ks.error)); iş iptal edilmedi." }
    Write-Host (& $mt 'cli.status.taskCancelled' 'Görev {ID} iptal edildi. Dal ({BRANCH}) ve çalışma klasörü yerinde duruyor.' @{ ID = $g.id; BRANCH = $g.dal })
}

Rapor-Uret
if ($Ac) { Start-Process (Join-Path $YolRapor 'son-rapor.html') }

# ---- özet
$k = Json-Oku (Join-Path $YolDurum 'kalp.json')
$dongu = & $mt 'cli.status.loopNotRunning' 'çalışmıyor'
if ($k -and $k.zaman) {
    $dk = [int]((Get-Date) - [datetime]$k.zaman).TotalMinutes
    $canli = $false
    if ($k.pid) { $canli = [bool](Get-Process -Id ([int]$k.pid) -ErrorAction SilentlyContinue) }
    $surecYok = ''; if (-not $canli) { $surecYok = & $mt 'cli.status.processMissing' ', süreç yok' }
    $dongu = & $mt 'cli.status.loopState' '{STATE} ({MINUTES} dk önce, PID {PID}{MISSING})' @{ STATE = $k.durum; MINUTES = $dk; PID = $k.pid; MISSING = $surecYok }
}
Write-Host ''
Write-Host "$(Ofis-Adi) - $((Get-Date).ToString('dd.MM.yyyy HH:mm'))"
Write-Host (& $mt 'cli.status.loopLine' 'Döngü   : {LOOP}' @{ LOOP = $dongu })
if (Test-Path -LiteralPath $durdurDosyasi) { Write-Host (& $mt 'cli.status.pausedLine' 'DURUM   : DURAKLATILDI (durum.ps1 -Surdur ile sürdür)') }
Write-Host (& $mt 'cli.status.teamLine' 'Ekip    : {TEAM}' @{ TEAM = (Ekip-Durumu-Kisa) })
$s = Sayac-Oku
Write-Host (& $mt 'cli.status.todayLine' 'Bugün   : {DONE} tamamlandı, {STUCK} takıldı | Claude {CLAUDE}/{CLAUDE_LIMIT}, Codex {CODEX}/{CODEX_LIMIT} çağrı' @{ DONE = [int]$s.tamamlanan; STUCK = [int]$s.takilan; CLAUDE = [int]$s.claude; CLAUDE_LIMIT = $(if (& $script:ClaudeShareNow) { [string][char]0x221E } else { $Ayar.gunluk_sinir.claude }); CODEX = [int]$s.codex; CODEX_LIMIT = $Ayar.gunluk_sinir.codex })
$kl = Kilit-Oku
foreach ($p in $kl.PSObject.Properties) {
    if ($p.Value -and ([datetime]$p.Value.bitis) -gt (Get-Date)) { Write-Host (& $mt 'cli.status.restrictionLine' "Kısıt   : {TOOL} -> {REASON} ({UNTIL}'e kadar)" @{ TOOL = $p.Name; REASON = $p.Value.neden; UNTIL = ([datetime]$p.Value.bitis).ToString('dd.MM HH:mm') }) }
}
Write-Host ''
$liste = @(Gorevleri-Listele)
if ($liste.Count -eq 0) { Write-Host (& $mt 'cli.status.noTasks' 'Henüz görev yok. Eklemek için: .\gorev-ekle.ps1 -Proje <ad|klasör> -Baslik "..." -Aciklama "..."') }
else {
    # Column headings are visible text too; the row values keep the same order (No, stage, round, branch, note)
    $kolonNo = & $mt 'cli.status.columnNo' 'No'
    $kolonDurum = & $mt 'cli.status.columnStatus' 'Durum'
    $kolonTur = & $mt 'cli.status.columnRound' 'Tur'
    $kolonDal = & $mt 'cli.status.columnBranch' 'Dal'
    $kolonNot = & $mt 'cli.status.columnNote' 'Not'
    $liste | ForEach-Object {
        $satir = [ordered]@{}
        $satir[$kolonNo] = $_.id
        $satir[$kolonDurum] = (& $asamaAdiYerel ([string]$_.asama))
        $satir[$kolonTur] = ('{0}/{1}' -f $_.tur, $_.max_tur)
        $satir[$kolonDal] = $_.dal
        $satir[$kolonNot] = (Kisalt ([string]$_.son_hata) 70)
        [pscustomobject]$satir
    } | Format-Table -AutoSize | Out-String -Width 220 | Write-Host
}
Write-Host (& $mt 'cli.status.reportLine' 'Rapor   : {PATH}' @{ PATH = (Join-Path $YolRapor 'son-rapor.html') })
