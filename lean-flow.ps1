<#
lean-flow.ps1 - One-call job flow for a floor that brings its own job program (ayarlar.json > lean_flow).

The normal flow uses about five agent calls per job (routing, plan, work, review, acceptance). A floor with lean_flow.enabled = true
hands the job to its own program instead: the program recognises the job, does everything that needs no model by itself, and asks
for a model call only where one is needed (usually none or one). This module makes that call through Ajan-Cagir, so limits, locks,
counters, cancelling and the usage log work as for every other job.

  ayarlar.json > lean_flow = { "enabled": true, "python": "...python.exe", "tool": "...office.py" }

  Program:  <python> <tool> step --task <calisma\no> --job <gorev.md> [--reply <file>]   prints one JSON object:
    action = call   { role, label, attempt, web, images, system, prompt_file, schema_file }   one model call, then step again with the reply
    action = done   { role, summary_tr, remaining, files }                            files are in <task>\cikti
    action = ask    { role, text_tr }                                                 the job waits for the user
    action = error  { message }                                                       a fault in the program

A job whose text contains "tam ekip" (full team) uses the normal flow. Without the setting nothing changes on a floor.
#>

# Script blocks, not functions: a new engine function name needs an entry in the dictionary (istemler\ofis-gelistirme.md, K2 rule)
$script:TestLeanJob = {
    param($G)
    $l = $Ayar.lean_flow
    if (-not $l -or $l.enabled -isnot [bool] -or -not $l.enabled) { return $false }
    # Every stage: a job the user resumes comes back as 'gelistirme', an answered one as 'plan'
    if ([string]$G.tip -ne 'genel') { return $false }
    foreach ($y in @($l.python, $l.tool)) {
        if (-not $y -or -not (Test-Path -LiteralPath ([string]$y) -PathType Leaf)) { Gunluk "Lean flow is on but its program was not found; the normal flow is used [$($G.id)]" 'UYARI'; return $false }
    }
    return ((Gorev-Ham-Metni $G) -notmatch '(?i)\btam ekip')
}

# One step of the floor's program. Returns its answer or throws with the reason.
$script:InvokeLeanStep = {
    param($G, [string]$ReplyFile = '')
    $l = $Ayar.lean_flow
    $kk = Kayit-Klasoru $G
    if (-not (Test-Path -LiteralPath $kk)) { New-Item -ItemType Directory -Force $kk | Out-Null }
    $out = Join-Path $kk 'lean-step.json'; $err = Join-Path $kk 'lean-step.err.txt'
    $komut = (Q $l.python) + ' -X utf8 ' + (Q $l.tool) + ' step --task ' + (Q (Uzman-Calisma-Klasoru $G)) + ' --job ' + (Q (Join-Path (Gorev-Klasoru $G.id) 'gorev.md'))
    if ($ReplyFile) { $komut += ' --reply ' + (Q $ReplyFile) }
    $s = Surec-Calistir -Komut $komut -Cikti $out -Hata $err -Klasor (Split-Path -Parent ([string]$l.tool)) -ZamanAsimiDk 10 -Etiket 'lean'
    if ($s.iptal) { throw 'görev iptal edildi' }
    $r = $null
    try { $r = (Metin-Oku $out) | ConvertFrom-Json } catch { }
    if (-not $r -or -not $r.action) { throw ('iş programı cevap vermedi (kod {0}): {1}' -f $s.kod, (Kisalt (Son-Satirlar (Metin-Oku $err) 4) 300)) }
    return $r
}

$script:InvokeLeanJob = {
    param($G)
    Kadro-Rolleri-Yukle   # the model chains of the staff (kadro.json) join $Ayar.roller
    $kk = Kayit-Klasoru $G
    $son = $null
    $r = & $script:InvokeLeanStep $G
    # The program limits its own calls; the counter here only stops a faulty program
    for ($i = 0; [string]$r.action -eq 'call'; $i++) {
        if ($i -ge 8) { throw 'iş programı çok fazla yapay zekâ çağrısı istedi' }
        $lean = @{ web = [bool]$r.web; schema = [string]$r.schema_file; images = @($r.images | Where-Object { $_ }); system = [string]$r.system }
        $c = Ajan-Cagir -Rol ([string]$r.role) -Istem (Metin-Oku ([string]$r.prompt_file)) -Klasor (Uzman-Calisma-Klasoru $G) -KayitKlasoru $kk -Etiket ('lean-{0}-{1}' -f $r.label, $r.attempt) -Lean $lean
        # The program keeps its state: after a limit or a failed call the job goes on from this call, earlier replies are not paid again
        if (-not $c.basarili) { Adim-Basarisiz $G ([string]$c.hata); return }
        $son = $c
        $f = Join-Path $kk 'lean-reply.txt'
        Metin-Yaz $f ([string]$c.metin)
        $r = & $script:InvokeLeanStep $G $f
    }
    $rol = [string]$r.role; if (-not $rol) { $rol = 'lider' }
    if ([string]$r.action -eq 'ask') { Altyapi-Soru $G ([string]$r.text_tr) $son 'bilgi istendi'; return }
    if ([string]$r.action -ne 'done') {
        Gunluk "Lean flow: program fault in job $($G.id): $(Kisalt ([string]$r.message) 200)" 'HATA'
        Altyapi-Soru $G ("Programdaki bir hata yüzünden işi tamamlayamadım: $($r.message)`n`nYeniden denemem için bir not yazın. İşi eski yöntemle, bütün ekiple yaptırmak isterseniz **tam ekip** yazın (çok daha fazla yapay zekâ hakkı harcar).") $son 'program hatası'
        return
    }
    $G.tip = 'uzman'
    Ayarla $G 'proje' 'uzman'
    Ayarla $G 'sorumlu' $rol
    Ayarla $G 'inceleyen' 'yok'
    Ayarla $G 'inceleyen_arac' ''
    $uygulayan = 'kural (yapay zekâ çağrısı yok)'; if ($son) { $uygulayan = '{0}/{1}' -f $son.arac, $son.model }
    Ayarla $G 'uygulayan' $uygulayan
    Ayarla $G 'ozet' ([string]$r.summary_tr)
    Ayarla $G 'kalan_sorunlar' ((@($r.remaining | Where-Object { $_ }) | ForEach-Object { "- $_" }) -join "`n")
    Gecmis-Ekle $G 'iş yapıldı' ('{0} yapay zekâ çağrısı' -f [int]$r.calls) $son
    Uzman-Tamamla $G
}
