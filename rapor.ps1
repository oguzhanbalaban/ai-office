<#
rapor.ps1 - AI Ekip rapor ve özetleri (baslat.ps1 / durum.ps1 dot-source eder).
  Rapor-Uret   : raporlar\son-rapor.html (her adımdan sonra güncellenir; tarayıcıda kendini yeniler)
  Ozet-Kontrol : ayarlar.bildirim.ozet_saatleri geldiğinde kısa özet bildirimi + raporlar\summary-<tarih>-<reportId>.md
                 (E03; eski raporlar\ozet-<tarih>.md dosyaları olduğu gibi kalır)
#>

function HtmlK([string]$s) { [Net.WebUtility]::HtmlEncode([string]$s) }

function Ozet-Metni {
    $liste = @(Gorevleri-Listele)
    $s = Sayac-Oku
    $bugun = (Get-Date).Date
    $tamamBugun = @($liste | Where-Object { $_.asama -eq 'tamam' -and $_.guncelleme -and ([datetime]$_.guncelleme) -ge $bugun })
    $suren = @($liste | Where-Object { $AktifAsamalar -contains $_.asama -and $_.asama -ne 'yeni' })
    $sirada = @($liste | Where-Object { $_.asama -eq 'yeni' })
    $bekleyen = @($liste | Where-Object { $_.asama -eq 'takildi' -or $_.asama -eq 'bekliyor_kullanici' })
    # E03: metinler katalogdan (katın seçili dili); servis / katalog yoksa eski TR metin. Var olan özet dosyalarına yalnız eklenir,
    # eski bölümler yeniden yazılmaz ya da çevrilmez.
    $mt = $script:OfficeTextOrLegacy
    $kisa = & $mt 'report.summary.short' 'Bugün {DONE} görev tamamlandı, {RUNNING} sürüyor, {QUEUED} sırada, {WAITING} senden işlem bekliyor. Çağrı: Claude {CLAUDE}, Codex {CODEX}.' `
        @{ DONE = $tamamBugun.Count; RUNNING = $suren.Count; QUEUED = $sirada.Count; WAITING = $bekleyen.Count; CLAUDE = [int]$s.claude; CODEX = [int]$s.codex }
    $uzun = New-Object Text.StringBuilder
    [void]$uzun.AppendLine('## ' + (& $mt 'report.summary.heading' 'Özet - {TIME}' @{ TIME = (Get-Date).ToString('dd.MM.yyyy HH:mm') }))
    [void]$uzun.AppendLine('')
    [void]$uzun.AppendLine($kisa)
    [void]$uzun.AppendLine('')
    foreach ($g in $tamamBugun) { [void]$uzun.AppendLine('- ' + (& $mt 'report.summary.done' 'Tamamlandı: #{ID} {TITLE} -> dal {BRANCH} ({COMMIT}). {SUMMARY}' @{ ID = $g.id; TITLE = $g.baslik; BRANCH = "``$($g.dal)``"; COMMIT = $g.commit; SUMMARY = $g.ozet })) }
    # E03b: stage names in the summary come from the catalog (stage.<value>) in the floor's language; stored values do not change
    $asamaAdiYerel = $script:OfficeStageName
    if (-not ($asamaAdiYerel -is [scriptblock])) { $asamaAdiYerel = { param([string]$Stage, [string]$Language = '') Asama-Adi $Stage } }
    foreach ($g in $suren) { [void]$uzun.AppendLine('- ' + (& $mt 'report.summary.running' 'Sürüyor: #{ID} {TITLE} [{STAGE}, tur {ROUND}]' @{ ID = $g.id; TITLE = $g.baslik; STAGE = (& $asamaAdiYerel ([string]$g.asama)); ROUND = $g.tur })) }
    foreach ($g in $bekleyen) { [void]$uzun.AppendLine('- ' + (& $mt 'report.summary.waiting' 'Seni bekliyor: #{ID} {TITLE} [{STAGE}] {ERROR}' @{ ID = $g.id; TITLE = $g.baslik; STAGE = (& $asamaAdiYerel ([string]$g.asama)); ERROR = $g.son_hata })) }
    foreach ($g in $sirada) { [void]$uzun.AppendLine('- ' + (& $mt 'report.summary.queued' 'Sırada: #{ID} {TITLE}' @{ ID = $g.id; TITLE = $g.baslik })) }
    return [pscustomobject]@{ kisa = $kisa; uzun = $uzun.ToString() }
}

# E03: her özet kendi değişmez dosyasına yazılır: raporlar\summary-<yyyy-MM-dd>-<reportId>.md (sözlük 2.5). reportId, katın özet
# olayının kimliğinin (tür, kat, çıktı dili, tarih, özet saati) SHA256'sıdır (64 küçük onaltılık); aynı olay yeniden denenirse aynı ad
# çıkar. Yazım "var olanın üzerine yazmadan oluştur"dur: aynı içerik başarılı tekrar sayılır, farklı içerik çakışmadır (asıl dosya
# korunur, uyarı yazılır). Tekrarda bildirim yeniden gitmez. Eski ozet-<tarih>.md dosyalarına artık eklenmez (tarihî kayıt değişmez).
function Ozet-Gonder([string]$Saat = '') {
    $m = Ozet-Metni
    $an = Get-Date
    if (-not $Saat) { $Saat = $an.ToString('HH:mm') }
    $dil = 'en'
    if (Get-Command Get-OfficeLanguage -CommandType Function -ErrorAction SilentlyContinue) {
        try { $dil = [string](Get-OfficeLanguage) } catch { $dil = 'en' }
        if ($dil -cne 'en' -and $dil -cne 'tr') { $dil = 'en' }
    }
    $tarih = $an.ToString('yyyy-MM-dd')
    $kimlik = 'summary|' + [string]$KatKimligi + '|' + $dil + '|' + $tarih + '|' + $Saat
    $ozetSha = [Security.Cryptography.SHA256]::Create()
    try { $reportId = -join @($ozetSha.ComputeHash([Text.Encoding]::UTF8.GetBytes($kimlik)) | ForEach-Object { $_.ToString('x2') }) } finally { $ozetSha.Dispose() }
    $yol = Join-Path $YolRapor ('summary-{0}-{1}.md' -f $tarih, $reportId)
    $govde = ([string]$m.uzun).Replace("`r`n", "`n")
    $tekrar = $false
    try {
        [void][IO.Directory]::CreateDirectory($YolRapor)
        if ([IO.File]::Exists($yol)) { $tekrar = $true }
        else {
            $tmp = "$yol.$PID.tmp"
            [IO.File]::WriteAllText($tmp, $govde, $Utf8)
            try { [IO.File]::Move($tmp, $yol) }
            catch {
                try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}
                if (-not [IO.File]::Exists($yol)) { throw }
                $tekrar = $true
            }
        }
        if ($tekrar -and [IO.File]::ReadAllText($yol, $Utf8) -cne $govde) {
            Gunluk "Özet dosyası çakışması: $(Split-Path -Leaf $yol) farklı içerikle zaten var; asıl dosya korundu" 'UYARI'
        }
    } catch { Gunluk "Özet dosyası yazılamadı: $($_.Exception.Message)" 'UYARI' }
    if ($tekrar) { return }
    Bildir -Baslik (& $script:OfficeTextOrLegacy 'notify.summary.title' '{OFFICE} özeti' @{ OFFICE = (Ofis-Adi) }) -Metin $m.kisa
}

function Ozet-Kontrol {
    $s = Sayac-Oku
    $gonderilen = @()
    if ($s.ozet_gonderilen) { $gonderilen = @($s.ozet_gonderilen) }
    foreach ($saat in @($Ayar.bildirim.ozet_saatleri)) {
        if (-not $saat -or $gonderilen -contains $saat) { continue }
        $hedef = (Get-Date).Date + [timespan]::Parse([string]$saat)
        $an = Get-Date
        if ($an -lt $hedef) { continue }
        $gonderilen += [string]$saat
        # #0297 H08: re-read under the counter lock and add only this hour, so a concurrent Sayac-Artir is not overwritten
        $sayacDosyasi = Join-Path $YolDurum 'sayaclar.json'
        & $script:InvokeLockedUpdate $sayacDosyasi {
            $g = Sayac-Oku
            $liste = @(); if ($g.ozet_gonderilen) { $liste = @($g.ozet_gonderilen) }
            if ($liste -notcontains [string]$saat) { $liste += [string]$saat }
            Ayarla $g 'ozet_gonderilen' $liste
            Json-Yaz $g $sayacDosyasi
        } | Out-Null
        # Bilgisayar o saatte kapalıysa bayat özeti sonradan atma
        if (($an - $hedef).TotalHours -le 3) { Ozet-Gonder -Saat ([string]$saat) }
    }
}

function Rapor-Uret {
    try {
        $liste = @(Gorevleri-Listele | Sort-Object id -Descending)
        $s = Sayac-Oku
        $k = Json-Oku (Join-Path $YolDurum 'kalp.json')
        $kilitler = Kilit-Oku
        # E03: new report labels use the selected catalogue, with English recovery text. Historical reports are preserved.
        $mt = $script:OfficeTextOrLegacy
        $etk = @{}
        foreach ($giris in @(@('doneToday', 'Bugün tamamlanan'), @('stuckToday', 'Bugün takılan'), @('claudeCalls', 'Claude çağrısı (bugün)'), @('codexCalls', 'Codex çağrısı (bugün)'),
                @('tasks', 'Görevler'), @('colNo', 'No'), @('colTask', 'Görev'), @('colProject', 'Proje'), @('colStatus', 'Durum'), @('colRound', 'Tur'), @('colBranch', 'Dal'),
                @('colLastEvent', 'Son olay'), @('colTeam', 'Engineering Manager / Full-Stack Developer / Code Reviewer'), @('restrictedTools', 'Kısıtlı araçlar'),
                @('recentNotifications', 'Son bildirimler'), @('rollingView', 'Sürekli güncellenen görünüm: bu sayfa her adımdan sonra yeniden yazılır. Kalıcı özetler summary-*.md dosyalarındadır.'), @('stopHint', 'Durdurmak için klasöre DURDUR adlı boş bir dosya koy'), @('statusHint', 'Durum: durum.ps1'))) {
            $etk[$giris[0]] = HtmlK (& $mt ('report.html.' + $giris[0]) $giris[1])
        }
        $htmlDil = 'en'
        if (Get-Command Get-OfficeLanguage -CommandType Function -ErrorAction SilentlyContinue) {
            try { $htmlDil = [string](Get-OfficeLanguage) } catch { $htmlDil = 'en' }
            if ($htmlDil -cne 'en' -and $htmlDil -cne 'tr') { $htmlDil = 'en' }
        }
        $kalpMetni = & $mt 'report.html.heartbeatUnknown' 'bilinmiyor'
        if ($k -and $k.zaman) {
            $dk = [int]((Get-Date) - [datetime]$k.zaman).TotalMinutes
            $kalpMetni = & $mt 'report.html.heartbeat' '{STATE} ({MINUTES} dk önce, PID {PID})' @{ STATE = $k.durum; MINUTES = $dk; PID = $k.pid }
            if ($k.gorev) { $kalpMetni += ' - ' + (& $mt 'report.html.heartbeatTask' 'görev {TASK}: {STEP}' @{ TASK = $k.gorev; STEP = $k.adim }) }
        }
        $kilitSatirlari = ''
        foreach ($p in $kilitler.PSObject.Properties) {
            $v = $p.Value
            if ($v -and ([datetime]$v.bitis) -gt (Get-Date)) {
                $kilitSatirlari += '<li><b>{0}</b>: {1} ({2})</li>' -f (HtmlK $p.Name), (HtmlK $v.neden), (HtmlK (& $mt 'report.html.lockUntil' "{UNTIL}'e kadar" @{ UNTIL = ([datetime]$v.bitis).ToString('dd.MM HH:mm') }))
            }
        }
        if (-not $kilitSatirlari) { $kilitSatirlari = '<li>' + (HtmlK (& $mt 'report.html.noLocks' 'Yok - tüm araçlar kullanılabilir')) + '</li>' }

        $satirlar = New-Object Text.StringBuilder
        # E03b: localized stage name (catalog stage.<value>); legacy name if the helper is missing
        $asamaAdiHtml = $script:OfficeStageName
        if (-not ($asamaAdiHtml -is [scriptblock])) { $asamaAdiHtml = { param([string]$Stage, [string]$Language = '') Asama-Adi $Stage } }
        $asamaMetni = @{}   # one look-up per stage and report: each look-up reads the staff and settings files again
        foreach ($g in $liste) {
            $asamaKodu = [string]$g.asama
            if (-not $asamaMetni.ContainsKey($asamaKodu)) { $asamaMetni[$asamaKodu] = HtmlK (& $asamaAdiHtml $asamaKodu) }
            $sinif = 'surer'
            switch ($g.asama) { 'tamam' { $sinif = 'tamam' } 'takildi' { $sinif = 'hata' } 'bekliyor_kullanici' { $sinif = 'hata' } 'iptal' { $sinif = 'pasif' } 'yeni' { $sinif = 'pasif' } }
            $son = ''
            if ($g.gecmis) { $x = @($g.gecmis)[-1]; $son = '{0}: {1}' -f ([datetime]$x.zaman).ToString('dd.MM HH:mm'), $x.olay }
            $ek = ''
            if ($g.son_hata) { $ek = '<div class="not">' + (HtmlK (Kisalt $g.son_hata 220)) + '</div>' }
            if ($g.asama -eq 'tamam' -and $g.ozet) { $ek = '<div class="not">' + (HtmlK $g.ozet) + '</div>' }
            $ekip = @($g.lider, $g.gelistirici, $g.denetci | Where-Object { $_ }) -join ' / '
            [void]$satirlar.AppendLine(('<tr><td>{0}</td><td><b>{1}</b>{2}</td><td>{3}</td><td><span class="rozet {4}">{5}</span></td><td>{6}</td><td><code>{7}</code></td><td>{8}</td><td class="kucuk">{9}</td></tr>' -f `
                (HtmlK $g.id), (HtmlK $g.baslik), $ek, (HtmlK $g.proje), $sinif, $asamaMetni[$asamaKodu], $g.tur, (HtmlK $g.dal), (HtmlK $son), (HtmlK $ekip)))
        }
        if ($liste.Count -eq 0) { [void]$satirlar.AppendLine('<tr><td colspan="8">' + (HtmlK (& $mt 'report.html.noTasks' 'Henüz görev yok. Görev eklemek için: gorev-ekle.ps1')) + '</td></tr>') }

        $bildirimler = ''
        $by = Join-Path $YolDurum 'bildirimler.jsonl'
        if (Test-Path -LiteralPath $by) {
            $son20 = @(Get-Content -LiteralPath $by -Encoding UTF8 -Tail 20)
            [array]::Reverse($son20)
            foreach ($l in $son20) {
                try { $b = $l | ConvertFrom-Json; $bildirimler += '<li><span class="kucuk">{0}</span> <b>{1}</b> - {2}</li>' -f ([datetime]$b.zaman).ToString('dd.MM HH:mm'), (HtmlK $b.baslik), (HtmlK $b.metin) } catch {}
            }
        }
        if (-not $bildirimler) { $bildirimler = '<li>' + (HtmlK (& $mt 'report.html.noNotifications' 'Henüz bildirim yok')) + '</li>' }
        $sonGuncelleme = HtmlK (& $mt 'report.html.lastUpdate' 'Son güncelleme: {TIME}' @{ TIME = (Get-Date).ToString('dd.MM.yyyy HH:mm:ss') })
        $donguEtiketi = HtmlK (& $mt 'report.html.loop' 'Döngü: {LOOP}' @{ LOOP = $kalpMetni })
        $klasorEtiketi = HtmlK (& $mt 'report.html.folder' 'Klasör: {FOLDER}' @{ FOLDER = $Kok })

        $html = @"
<!doctype html>
<html lang="$htmlDil"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="60"><title>$(Ofis-Adi)</title>
<style>
:root { --zemin:#f6f7f9; --kart:#fff; --yazi:#1d2330; --soluk:#667085; --cizgi:#e4e7ec; --yesil:#127a46; --yesil-z:#e3f5ea; --kirmizi:#b42318; --kirmizi-z:#fde8e6; --mavi:#1f5fbf; --mavi-z:#e6eefb; --gri-z:#eef0f3; }
@media (prefers-color-scheme: dark) { :root { --zemin:#14171c; --kart:#1c2027; --yazi:#e6e8eb; --soluk:#98a2b3; --cizgi:#2d333d; --yesil:#5fd394; --yesil-z:#163626; --kirmizi:#ff8a7a; --kirmizi-z:#3d1d1a; --mavi:#8ab4ff; --mavi-z:#1b2a44; --gri-z:#262b33; } }
body { margin:0; background:var(--zemin); color:var(--yazi); font:14px/1.5 "Segoe UI", system-ui, sans-serif; }
main { max-width:1200px; margin:0 auto; padding:20px 16px 40px; }
h1 { font-size:22px; margin:0 0 4px; } h2 { font-size:16px; margin:24px 0 8px; }
.soluk, .kucuk { color:var(--soluk); } .kucuk { font-size:12px; }
.izgara { display:grid; grid-template-columns:repeat(auto-fit, minmax(170px, 1fr)); gap:10px; margin-top:16px; }
.kart { background:var(--kart); border:1px solid var(--cizgi); border-radius:10px; padding:12px 14px; }
.kart .sayi { font-size:24px; font-weight:600; }
.tablo { overflow-x:auto; background:var(--kart); border:1px solid var(--cizgi); border-radius:10px; }
table { border-collapse:collapse; width:100%; min-width:760px; }
th, td { text-align:left; padding:8px 10px; border-bottom:1px solid var(--cizgi); vertical-align:top; }
th { font-size:12px; color:var(--soluk); font-weight:600; }
.rozet { display:inline-block; padding:2px 8px; border-radius:999px; font-size:12px; white-space:nowrap; }
.tamam { background:var(--yesil-z); color:var(--yesil); } .hata { background:var(--kirmizi-z); color:var(--kirmizi); }
.surer { background:var(--mavi-z); color:var(--mavi); } .pasif { background:var(--gri-z); color:var(--soluk); }
.not { color:var(--soluk); font-size:12px; margin-top:2px; }
ul { margin:0; padding-left:18px; } li { margin:3px 0; }
code { font-size:12px; }
</style></head><body><main>
<h1>$(Ofis-Adi)</h1>
<div class="soluk">$sonGuncelleme &middot; $donguEtiketi</div>
<p class="kucuk">$($etk.rollingView)</p>
<div class="izgara">
  <div class="kart"><div class="kucuk">$($etk.doneToday)</div><div class="sayi">$([int]$s.tamamlanan)</div></div>
  <div class="kart"><div class="kucuk">$($etk.stuckToday)</div><div class="sayi">$([int]$s.takilan)</div></div>
  <div class="kart"><div class="kucuk">$($etk.claudeCalls)</div><div class="sayi">$([int]$s.claude) <span class="kucuk">/ $($Ayar.gunluk_sinir.claude)</span></div></div>
  <div class="kart"><div class="kucuk">$($etk.codexCalls)</div><div class="sayi">$([int]$s.codex) <span class="kucuk">/ $($Ayar.gunluk_sinir.codex)</span></div></div>
</div>
<h2>$($etk.tasks)</h2>
<div class="tablo"><table>
<tr><th>$($etk.colNo)</th><th>$($etk.colTask)</th><th>$($etk.colProject)</th><th>$($etk.colStatus)</th><th>$($etk.colRound)</th><th>$($etk.colBranch)</th><th>$($etk.colLastEvent)</th><th>$($etk.colTeam)</th></tr>
$($satirlar.ToString())
</table></div>
<h2>$($etk.restrictedTools)</h2>
<div class="kart"><ul>$kilitSatirlari</ul></div>
<h2>$($etk.recentNotifications)</h2>
<div class="kart"><ul>$bildirimler</ul></div>
<p class="kucuk">$klasorEtiketi &middot; $($etk.stopHint) &middot; $($etk.statusHint)</p>
</main></body></html>
"@
        Metin-Yaz (Join-Path $YolRapor 'son-rapor.html') $html
    } catch { Gunluk "Rapor üretilemedi: $($_.Exception.Message)" 'UYARI' }
}
