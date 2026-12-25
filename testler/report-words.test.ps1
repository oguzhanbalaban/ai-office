<#
report-words.test.ps1 - the English panel shows the fixed Turkish words of a report in English (display only; no file is changed).
The agents and the engine write these words in Turkish because the engine reads them (KARAR: ONAY, "## Bulgular").

  RW-A  both panels carry the same "report words" block
  RW-B  reports are drawn with reportMd(); source files, instructions, deliveries, chat and an invalid plan show the real text
  RW-C  every label, value and heading of the engine's protocol table gets the English name of that table
  RW-D  every heading that a prompt asks for in an answer has an English name
  RW-E  the lines the engine writes itself: English text, and the Turkish side still exists in the engine source
  RW-F  code blocks, inline code, sentences, unknown headings and job titles stay; the Turkish panel shows the text unchanged
  RW-G  a decision is easy to read: two label lines in a row do not run together, staff keys become the names of the staff cards
  RW-H  the history of a job, the reasons of failed steps, the flow of floor messages and the notes above a diff are English, too; every
        such sentence that the engine writes needs a row (a missing one is named with its file and line). Read are the texts that stand
        directly in the known calls, returns and throws, not texts from a variable. Notes of the user and texts of agents stay

RW-C to RW-H run the real JavaScript of both panels and need node.exe.
Offline; writes only under %TEMP%; does not touch job folders.

  powershell -NoProfile -ExecutionPolicy Bypass -File testler\report-words.test.ps1 [-Kaynak <code folder>]
#>
param([string]$Kaynak = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
if (-not $Kaynak) { $Kaynak = Split-Path -Parent $PSScriptRoot }
$Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path
$utf8 = New-Object Text.UTF8Encoding $false
$tempFolder = Join-Path $env:TEMP ('ai-ekip-report-words-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

$script:Kalan = 0; $script:Toplam = 0
function Assert-Check([string]$Name, [bool]$Condition, [string]$Detail = '') {
    $script:Toplam++
    $label = 'GEÇTİ'; if (-not $Condition) { $label = 'KALDI'; $script:Kalan++ }
    $suffix = ''; if ($Detail) { $suffix = " ($Detail)" }
    Write-Host ("  [{0}] {1}{2}" -f $label, $Name, $suffix)
}
function Read-Source([string]$Relative) { return ([IO.File]::ReadAllText((Join-Path $Kaynak $Relative), $utf8) -replace "`r`n", "`n") }
$panelNames = @('panel.html', 'panel-innovation-lab.html')

try {
    New-Item -ItemType Directory -Force $tempFolder | Out-Null

    Write-Host 'RW-A panel blocks'
    $page = @{}; $block = @{}; $departments = @{}
    $staffName = @{}
    foreach ($s in $panelNames) {
        $page[$s] = Read-Source "ofis\$s"
        $block[$s] = [regex]::Match($page[$s], '(?s)// -{10,} report words \(.*?// -{10,} report words end').Value
        $departments[$s] = [regex]::Match($page[$s], '(?s)// -{10,} department labels \(#0271;.*?// -{10,} department labels end').Value
        $staffName[$s] = [regex]::Match($page[$s], "(?m)^const ROL_ADI = .*$").Value + "`n" + [regex]::Match($page[$s], '(?s)function rolAdi\(k\) \{.*?\n\}').Value + "`n" + (@([regex]::Matches($page[$s], '(?s)const ASAMA_(?:DEGERI|VARSAYILAN) = \{.*?\};|(?m)^const okunur = [^\n]*|function asamaAdi\(.*?\n\}') | ForEach-Object { $_.Value }) -join "`n")
    }
    Assert-Check 'report words block exists in both panels and is identical' ($block['panel.html'].Length -gt 300 -and ($block['panel.html'] -ceq $block['panel-innovation-lab.html']))

    Write-Host 'RW-B report places and raw places'
    $reports = @{
        'panel.html'                = @('d.gorev_md', 'd.sonuc_md', 'd.yonlendirme_md', 'c.md', 'y.md', 'd.gereksinimler_md', 'd.kesif_md', 'y.brif', 'y.sonuc.rapor', 'd.canliya_alim_md', 'd.plan_md', 'd.sorular_md', 'metin', 'd.ilkeler_md', 'd.rapor_md')
        'panel-innovation-lab.html' = @('d.gorev_md', 'd.sonuc_md', 'd.yonlendirme_md', 'c.md', 'y.md', 'd.kesif_md', 'd.plan_md', 'd.sorular_md', 'metin', 'm')
    }
    $lab = $page['panel-innovation-lab.html']
    foreach ($s in $panelNames) {
        $p = $page[$s]
        $missing = @($reports[$s] | Where-Object { $p -cnotmatch ('\breportMd\(' + [regex]::Escape($_) + '\b') })
        Assert-Check "${s}: every report place uses reportMd()" ($missing.Count -eq 0) ($missing -join ', ')
        $rawCalls = @([regex]::Matches($p, '(?<![\w.])md\(([^()]*)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
        $rawExpected = @('b.talimat', 'd.plan_gecersiz_md', 'kod.metin', 'm.metin', 'metin', 'reportWords', 't') | Sort-Object   # 'metin': function md(metin) itself
        Assert-Check "${s}: only chat, instructions, source files, deliveries and an invalid plan keep md()" (($rawCalls -join ',') -ceq ($rawExpected -join ',')) ($rawCalls -join ', ')
        Assert-Check "${s}: reportMd() is md() on the translated text" ($p.Contains('const reportMd = text => md(reportWords(text));'))
        Assert-Check "${s}: the last check result in the summary uses the same words" ($p.Contains("reportValue('KONTROL', g.son_kontrol)"))
        Assert-Check "${s}: history sentence and its details go through reportEvent(), the colour still comes from the stored sentence" ($p.Contains("class: 'zc-olay', text: reportEvent(x.olay)") -and $p.Contains(": '', reportDetail(x.olay, x.ayrinti)].filter(Boolean)") -and $p.Contains(".test(x.olay || '')"))
        Assert-Check "${s}: reason of a failed step in the summary and on the board" ($p.Contains("class: 'kutu hata', text: reportEvent(g.son_hata)") -and $p.Contains("class: 'gk-hata', text: kes(reportEvent(g.son_hata), 150)"))
        Assert-Check "${s}: notification, failed call in the usage window, closed job" ($p.Contains("class: 'b-metin', text: reportNotice(b.metin)") -and $p.Contains("class: 'hata-yazi', title: reportEvent(c.hata)") -and $p.Contains("' · ' + reportClosed(g.kapatildi.neden)"))
        Assert-Check "${s}: reason of a refused merge, reason why a tool is not available" ($p.Contains("class: 'birlestir-neden', text: reportEvent(s.neden)") -and $p.Contains("class: 'zneden', text: reportEvent(z.neden)") -and $p.Contains("title: reportEvent(z.neden) ||") -and $p.Contains("class: 'kz-neden', text: reportEvent(neden), title: reportEvent(neden)") -and $p.Contains('REASON: reportEvent(k.neden)'))
        Assert-Check "${s}: notes above a diff go through reportNote(), the lines of the diff do not" ($p.Contains("sp.textContent = (c === 'd-not' || satirlar.length === 1 ? reportNote(s) : s) + '\n';"))
    }

    $english = Read-Source 'lang\en.json'
    $turkishWords = @([regex]::Matches($english, '(?m)^\s*"(?!agent\.outputLanguage"|panel\.plan\.invalid"|innovationLab\.invalidPlan"|innovationLab\.moveDecision")([^"]+)": ".*\b(?:KARAR|ONAYLA|REVIZE|REDDET|DUZELT)\b') | ForEach-Object { $_.Groups[1].Value })
    Assert-Check 'no other English panel text names a Turkish decision word' ($turkishWords.Count -eq 0) ($turkishWords -join ', ')

    Assert-Check 'panel.html: reason on the Deploy to live tab goes through reportEvent()' ($page['panel.html'].Contains("(c.neden ? ' · ' + reportEvent(c.neden) : '')"))
    Assert-Check 'panel.html: reason of a failed CTO review goes through reportEvent()' ($page['panel.html'].Contains('{ ERROR: reportEvent(y.hata) }'))
    Assert-Check 'panel-innovation-lab.html: the scene gets the reason of a stuck idea through its callback' ($lab.Contains('ERROR: kisaBaslik((cb.reason || String)(g.son_hata), 50)') -and $lab.Contains("  olay: olayEkle, reason: reportEvent,"))
    Assert-Check 'panel.html: flow of a floor message goes through reportEvent()' ($page['panel.html'].Contains('${tarihSaat(o.zaman)} · ${reportEvent(o.olay)}'))

    Write-Host 'RW-C to RW-H JS behaviour (node.exe)'
    $node = Get-Command node.exe -ErrorAction SilentlyContinue
    if (-not $node) {
        Write-Host '  [ATLANDI] node.exe yok: JS davranışı tarayıcı testiyle doğrulanmalı'
    } elseif ($block['panel.html']) {
        # The engine's own table is the source of the names
        $definition = [regex]::Match((Read-Source 'ortak.ps1'), '(?s)\$script:ProtocolDefinition = (\[ordered\]@\{.*?\n\})').Groups[1].Value
        $protocol = & ([scriptblock]::Create($definition))
        Assert-Check "protocol table read from ortak.ps1 ($($protocol['labels'].Count) labels)" ($protocol['labels'].Count -ge 40 -and $protocol['headings'].Count -ge 20)

        # Headings of the answer format: the part of a prompt before its inputs (first "---" line followed by a "# " heading).
        # These headings introduce instructions or inputs inside a prompt; an agent never writes them into a report.
        $instructionOnly = @('Engineering Manager''ın senden istediği', 'Kurallar', 'Onaylı dokümanlar', 'Rolün', 'Tamam sayılma ölçütü', 'Tamamlanan ana ofis çıktısı', 'Yetkin')
        $asked = New-Object 'Collections.Generic.List[string]'
        $folders = @('istemler', 'katlar\data-analytics\istemler', 'katlar\innovation-lab\istemler')
        foreach ($folder in $folders) {
            $full = Join-Path $Kaynak $folder
            if (-not (Test-Path -LiteralPath $full)) { continue }
            foreach ($f in @(Get-ChildItem -LiteralPath $full -Filter '*.md' -File | Where-Object { $_.Name -notin 'danisman-claude.md', 'ofis-gelistirme.md' })) {
                $text = [IO.File]::ReadAllText($f.FullName, $utf8) -replace "`r`n", "`n"
                $format = [regex]::Split($text, '(?m)^---\n+(?=# )')[0]
                foreach ($m in [regex]::Matches($format, '(?m)^\s*#{2,4} (.+?)\s*$')) {
                    $h = $m.Groups[1].Value
                    if ($instructionOnly -cnotcontains $h -and -not $asked.Contains($h)) { $asked.Add($h) }
                }
            }
        }
        $inSentences = New-Object 'Collections.Generic.List[string]'
        foreach ($folder in $folders) {
            foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Kaynak $folder) -Filter '*.md' -File -ErrorAction SilentlyContinue)) {
                foreach ($m in [regex]::Matches([IO.File]::ReadAllText($f.FullName, $utf8), '"#{2,4} ([^"\r\n]+?)"')) { if (-not $inSentences.Contains($m.Groups[1].Value)) { $inSentences.Add($m.Groups[1].Value) } }
            }
        }
        foreach ($h in $inSentences) { if (-not $asked.Contains($h)) { $asked.Add($h) } }
        Assert-Check "headings that a prompt names inside a sentence ($($inSentences.Count))" ($inSentences.Count -ge 8)
        Assert-Check "answer headings read from the prompts ($($asked.Count))" ($asked.Count -ge 45)

        # Every sentence the engine writes into a history: the texts at the known places of these calls. Variables become 7.
        $places = @{ 'Gecmis-Ekle' = 1, 2; 'Asama-Gec' = 2, 3; 'Yeni-Tur' = @(2); 'Is-Bitir' = 1, 2; 'Is-Teslim-Et' = 1, 2; 'Yonlendirme-Bitir' = 1, 2; 'Altyapi-Soru' = @(3)
            'Altyapiya-Aktar' = @(1); 'Uzmana-Aktar' = @(1); 'Yardim-Yanitla' = @(4); 'Takildi' = @(1); 'Adim-Basarisiz' = @(1); 'Yazisma-Olay' = @(1); 'Kilit-Koy' = @(2); 'Birlestir-Sonuc-Yeni' = @(1); 'Sonuc' = @(2) }
        $returning = 'Arac-Uygun', 'Arac-Engeli', 'Kat-Gonderilebilir', 'Kat-Talebi-Gonder', 'Calisma-Agaci-Kur', 'Ofis-Kaynagi-Esitle', 'Resume-PendingDeployment', 'Test-MirrorClean'
        $throwing = 'yaratici.ps1', 'kopru.ps1', 'lean-flow.ps1'
        $plain = {
            param($Node)
            if ($Node -is [Management.Automation.Language.ParenExpressionAst]) { $Node = $Node.Pipeline.PipelineElements[0]; if ($Node -is [Management.Automation.Language.CommandExpressionAst]) { $Node = $Node.Expression } }
            if ($Node -is [Management.Automation.Language.BinaryExpressionAst]) {
                $left = & $plain $Node.Left
                if ($left -and $Node.Operator -eq 'Format') { return [regex]::Replace($left, '\{\d+(?::[^}]*)?\}', '7') }
                if ($left -and $Node.Operator -eq 'Plus') { return $left + '7' }
                return ''
            }
            if ($Node -is [Management.Automation.Language.StringConstantExpressionAst]) { return $Node.Value }
            if ($Node -is [Management.Automation.Language.ExpandableStringExpressionAst]) { $v = $Node.Value; foreach ($x in $Node.NestedExpressions) { $v = $v.Replace($x.Extent.Text, '7') }; return $v }
            return ''
        }
        # Events whose details the engine writes (third value 1). It separates words of the engine from words of the user or of an agent,
        # so a new or a lost value must be changed here, too
        $detailsByEngine = @(
            '{e}; kullanıcının onayı bekleniyor', 'keşif tamam', 'keşif gerekmedi', 'plan hazır', 'geliştirme bitti', 'iş yapıldı', 'iş tamamlandı', 'otomatik kontroller geçti',
            '{w} ek inceleme yapamadı', 'denetim ertelendi', 'QA testi atlandı', 'QA testleri geçti', '{w} payını bitirdi', '{w} işi uzman çalışana yönlendirdi', 'Engineering Manager yazılım ekibine verdi',
            'Engineering Manager altyapı ekibine verdi', 'Engineering Manager uzmana verdi', '{w} fikir hattına verdi', 'İK işe aldı: {} ({}, yetki: oku)',
            'İK işe aldı: {} ({}, yetki: yaz)', 'İK işe aldı: {} ({}, yetki: tam)', 'İK işe aldı: {} ({}, yetki: {})', 'Outsource Consultantʼa verildi', 'Outsource Consultant işi bitirdi',
            'Outsource Consultant işe dönüyor', '{w} ({} istedi) yardım işi açtı', '{w} yardım işi açtı', 'yardım geldi', 'yardım başka kata iletilemedi',
            'ekip içi yardım hakkı sıfırlandı', '{w} birlikte çalışamadı', 'Incident Manager inceleyemedi', 'Incident Manager işi uzmana aktardı', 'takıldı', 'sınır bekleniyor',
            'deneme başarısız', 'yeni tura dönüldü', 'günlük hak sıfırlandı', 'kart yanıtı kayda geçti', 'teslim kartı reddedildi', 'onay kapısı: commit edilmedi',
            'commit edildi; canlıya alma kullanıcının onayında', 'canlıya alındı', 'canlıya alma yarıda kesildi', 'canlıya alma geri alındı', 'taşıma sonrası adım sonucu yok sayıldı',
            'iptal sonrası adım sonucu yok sayıldı', 'yan hat durduruldu; adım sonucu yok sayıldı', 'paralel çalışma bitti', 'Birleştir: main''e birleştirildi', 'Birleştir: reddedildi',
            'Birleştir: dal zaten birleşik', 'Birleştir: dal yok', 'Birleştir: deneniyor', 'Birleştir: ertelendi', 'fikir hattına alındı', 'revizyon istendi', 'yerel teslim hazır',
            'AI Ofisʼe teslim edildi', 'AI Ofisʼte takıldı', 'AI Ofisʼte yeniden yürüyor', 'çıktı puanlandı', '{w} işi {} katına verdi; Comms iletti', 'Comms iptal etti')
        $sentences = New-Object 'Collections.Generic.List[object]'
        $pairs = New-Object 'Collections.Generic.List[object]'
        $keep = { param([string]$Text, [string]$At) if ($Text -match '\p{L}{3}') { $sentences.Add([pscustomobject]@{ at = $At; text = ($Text -replace '\s+', ' ').Trim() }) } }
        foreach ($f in @(Get-ChildItem -LiteralPath $Kaynak -Filter '*.ps1' -File) + @(Get-Item -LiteralPath (Join-Path $Kaynak 'ofis\ofis.ps1'))) {
            $tokens = $null; $problems = $null; $tree = [Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$problems)
            foreach ($call in $tree.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true)) {
                $name = $call.GetCommandName(); if (-not $name -or -not $places.ContainsKey($name)) { continue }
                $arguments = @($call.CommandElements | Select-Object -Skip 1)
                if (@($places[$name]).Count -eq 2 -and $arguments.Count -gt $places[$name][1]) {
                    $first, $second = @($places[$name] | ForEach-Object { ([string](& $plain $arguments[$_]) -replace '\s+', ' ').Trim() })
                    if ($first -and $second) { $pairs.Add([pscustomobject]@{ at = "$($f.Name):$($call.Extent.StartLineNumber)"; event = $first; text = $second }) }
                }
                foreach ($i in $places[$name]) {
                    if ($i -ge $arguments.Count) { continue }
                    & $keep ([string](& $plain $arguments[$i])) "$($f.Name):$($call.Extent.StartLineNumber)"
                }
            }
            # A reason that is written as a field: Ayarla $G 'birlestirme' ([pscustomobject]@{ durum = ...; neden = '...' })
            foreach ($table in $tree.FindAll({ param($n) $n -is [Management.Automation.Language.HashtableAst] }, $true)) {
                $up = $table.Parent; while ($up -and $up -isnot [Management.Automation.Language.CommandAst]) { $up = $up.Parent }
                if (-not $up -or $up.GetCommandName() -ne 'Ayarla' -or $up.CommandElements.Count -lt 4 -or $up.CommandElements[2].Extent.Text -notin "'birlestirme'", "'canliya_alim'") { continue }
                foreach ($pair in $table.KeyValuePairs) {
                    if ($pair.Item1.Extent.Text -ne 'neden' -or $pair.Item2 -isnot [Management.Automation.Language.PipelineAst] -or $pair.Item2.PipelineElements[0] -isnot [Management.Automation.Language.CommandExpressionAst]) { continue }
                    & $keep ([string](& $plain $pair.Item2.PipelineElements[0].Expression)) "$($f.Name):$($pair.Item1.Extent.StartLineNumber)"
                }
            }
            $statements = @($tree.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $returning -contains $n.Name }, $true) |
                ForEach-Object { $_.FindAll({ param($n) $n -is [Management.Automation.Language.ReturnStatementAst] }, $true) })
            # The same for reasons in a script block: $script:GetLaneRefusalText = { ... return '...' }
            $statements += @($tree.FindAll({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:GetLaneRefusalText' }, $true) |
                ForEach-Object { $_.Right.FindAll({ param($n) $n -is [Management.Automation.Language.ReturnStatementAst] }, $true) })
            if ($throwing -contains $f.Name) { $statements += @($tree.FindAll({ param($n) $n -is [Management.Automation.Language.ThrowStatementAst] }, $true)) }
            foreach ($one in $statements) {
                if (-not $one.Pipeline) { continue }
                $first = $one.Pipeline; if ($first -is [Management.Automation.Language.PipelineAst]) { $first = $first.PipelineElements[0] }
                if ($first -is [Management.Automation.Language.CommandExpressionAst]) { & $keep ([string](& $plain $first.Expression)) "$($f.Name):$($one.Extent.StartLineNumber)" }
            }
        }
        Assert-Check "history sentences read from the engine ($($sentences.Count))" ($sentences.Count -ge 300)

        $harness = @'
const fs = require('fs'), path = require('path');
const out = {};
const check = (name, ok, detail) => { out[name] = [!!ok, detail ? String(detail).slice(0, 400) : '']; };
const input = JSON.parse(fs.readFileSync(process.argv[2], 'utf8').replace(/^\uFEFF/, ''));
const turkish = /[\u00e7\u011f\u0131\u00f6\u015f\u00fc\u00c7\u011e\u0130\u00d6\u015e\u00dc]/;
const same = (name, text, expected) => { const got = reportWords(text); check(name, got === expected, got === expected ? '' : JSON.stringify(got)); };
const place = /\{[a-z]?\}/, fill = (text, en) => text.replace(/\{s\}/g, en ? 'Frontend Developer' : 'frontend').replace(/\{d\}/g, en ? 'C: 1 GB free' : 'C: 1 GB bo\u015f').replace(/\{n\}/g, 'Full-Stack Developer').replace(/\{\}/g, '7');
const inFile = text => /^#/.test(text) ? text : text.startsWith('- ') ? '# x\n' + text : '## x\n' + text;
DIL = { language: 'en', texts: { a: 'a' } };
if (process.argv[3] === 'speed') {
  const gap = ' '.repeat(100000), lines = ['', '- ', '> ', '# ', '## ', '**', '| ', '`', 'OZET: ', 'KARAR: ', 'SORUMLU: ', '**KARAR'].map(x => x + 'a' + gap + 'b')
    .concat(['## a' + ' ('.repeat(50000), 'SORUMLU: ' + 'a, '.repeat(33000) + '!', '**' + 'a '.repeat(50000), '#'.repeat(100000), '-'.repeat(100000)])
    .concat(reportLines.map(([tr]) => { const p = tr.split(place), middle = p.slice(1, -1).join('x') || ' '; return inFile(p[0] + middle.repeat(Math.ceil(30000 / middle.length)) + 'x'); }));
  let slowest = { ms: 0, line: '' };
  const events = typeof reportHistory === 'object' ? reportHistory.map(([tr]) => { const p = tr.split(place), middle = p.slice(1, -1).join('x') || ' '; return p[0] + middle.repeat(Math.ceil(30000 / middle.length)) + 'x'; }) : [];
  for (const cut of ['; ', ', ', ' | ', ': ']) events.push(('a' + cut).repeat(20000), ('plan haz\u0131r' + cut).repeat(5000), ('a' + cut).repeat(1600), ('plan haz\u0131r' + cut).repeat(380));
  for (const n of [20, 60, 90, 900]) for (const end of ['x', 'x; y', 'x, y; z | w']) events.push('a/b: '.repeat(n) + end, 'A \u00e7al\u0131\u015famad\u0131: '.repeat(Math.min(n, 300)) + end);
  events.push(...events.map(x => x.slice(0, 4990)));
  for (const line of events) { const start = Date.now(); reportEvent(line); const ms = Date.now() - start; if (ms > slowest.ms) slowest = { ms, line: 'history: ' + line.slice(0, 40) }; }
  for (const line of lines) { const start = Date.now(); reportWords(line); const ms = Date.now() - start; if (ms > slowest.ms) slowest = { ms, line: line.slice(0, 40) }; }
  console.log(JSON.stringify(slowest)); process.exit(0);
}

// RW-C protocol table
input.labels.TUR = 'TYPE';   // the only answer with TUR (Incident Manager) means the type of the job, not a round
const eventText = typeof reportEvent === 'function' ? reportEvent : x => x, noteText = typeof reportNote === 'function' ? reportNote : x => x;
const history = typeof reportHistory === 'object' ? reportHistory : [];
const labels = Object.entries(input.labels);
check('every protocol label', labels.every(([tr, en]) => reportWords(tr + ': x') === en + ': x'), labels.filter(([tr, en]) => reportWords(tr + ': x') !== en + ': x').map(x => x[0]));
const values = Object.entries(input.values).flatMap(([label, map]) => Object.entries(map).map(([tr, en]) => [label, tr, en]));
const badValues = values.filter(([label, tr, en]) => reportWords(label + ': ' + tr) !== input.labels[label] + ': ' + en);
check('every protocol value (' + values.length + ')', values.length >= 40 && !badValues.length, badValues.map(x => x[0] + ':' + x[1]));
const headings = Object.entries(input.headings).filter(([tr]) => tr.startsWith('## ') && /\s\S/.test(tr));
const badHeadings = headings.filter(([tr, en]) => reportWords(tr) !== en);
check('every protocol heading (' + headings.length + ')', headings.length >= 20 && !badHeadings.length, badHeadings.map(x => x[0]));

// RW-D prompts
const english = h => { const t = reportWords('## ' + h); return t !== '## ' + h && !turkish.test(t); };
check('every heading a prompt asks for', input.asked.length && input.asked.every(english), input.asked.filter(h => !english(h)).join(' | '));

// A review as the Code Reviewer writes it in an English office
same('review report', [
  'KARAR: DUZELT', '', '## Bulgular', '1. [high] src/import.ts:42: the file is read twice.', '', '## G\u00fcvenlik', 'No problem found.', '',
  '## Kabul \u00f6l\u00e7\u00fctleri', '- The button opens a file picker: met'].join('\n'), [
  'DECISION: FIX', '', '## Findings', '1. [high] src/import.ts:42: the file is read twice.', '', '## Security', 'No problem found.', '',
  '## Acceptance criteria', '- The button opens a file picker: met'].join('\n'));
same('decision in bold', '**KARAR: ONAY**', '**DECISION: APPROVE**');
same('bold label only', '**KARAR:** ONAY', '**DECISION:** APPROVE');
same('bold value', 'KARAR: **ONAY**', 'DECISION: **APPROVE**');
same('decision as heading', '## KARAR: ONAY', '## DECISION: APPROVE');
same('decision as code', '`KARAR: ONAY`', '`DECISION: APPROVE`');
same('decision in quotes or with a sign', 'KARAR: "ONAY"\n\nKARAR: \u2705 ONAY', 'DECISION: "APPROVE"\n\nDECISION: \u2705 APPROVE');
same('yes, no and none with a reason', 'QA_TESTI: hay\u0131r (documents only)\n\nGUVENLIK_HASSAS: evet, login form\n\nTEST_KOMUTU: yok (no tests)\n\nEK_INCELEME: yok, small change', 'QA_TEST: no (documents only)\n\nSECURITY_SENSITIVE: yes, login form\n\nTEST_COMMAND: none (no tests)\n\nEXTRA_REVIEW: none, small change');
same('request for approval', 'ONAY_ISTE: guvenlik | Open the port? | step 1', 'REQUEST_APPROVAL: security | Open the port? | step 1');
same('heading with a dash or bold word', '## Bulgular \u2014 none\n## Bulgular - 2 open\n## 1. **Bulgular**\n## **Bulgular** (2)', '## Findings \u2014 none\n## Findings - 2 open\n## 1. **Findings**\n## **Findings** (2)');
same('decision with a comment', 'KARAR: ONAY - all criteria are met', 'DECISION: APPROVE - all criteria are met');
same('Windows line ends', 'KARAR: ONAY\r\n## Bulgular\r\nnone', 'DECISION: APPROVE\n## Findings\nnone');
same('none, yes and no', '- INCELEYEN: yok\n- QA_TESTI: evet\n- GUVENLIK_HASSAS: hayir', '- REVIEWER: none\n- QA_TEST: yes\n- SECURITY_SENSITIVE: no');
same('report of Comms', 'DURUM: TAMAMLANDI', 'STATUS: COMPLETED');
same('heading in capitals or without Turkish letters', '## KABUL \u00d6L\u00c7\u00dcTLER\u0130\n## Kabul olcutleri', '## Acceptance criteria\n## Acceptance criteria');
same('heading with a count, a colon, a number', '## Bulgular (2)\n## \u00d6zet:\n## 1. Bulgular', '## Findings (2)\n## Summary:\n## 1. Findings');
same('heading with an English note', '## Kabul \u00f6l\u00e7\u00fctleri (Definition of Done)', '## Acceptance criteria (Definition of Done)');
same('heading in bold letters', '**Gerek\u00e7e**\n**Gerek\u00e7e:**', '**Rationale**\n**Rationale:**');

// RW-E engine lines
same('automatic check', [
  '## Otomatik kontrol: KALDI', '', '### Sorunlar', '- Korunan dosya de\u011fi\u015fmi\u015f: .env', '- Do\u011frulama ba\u015far\u0131s\u0131z: npm test (KALDI (kod 1))', '',
  '### De\u011fi\u015fen dosyalar (3)', 'Kod ve \u00f6b\u00fcr dosyalar: 3 / 60 \u00b7 kan\u0131t (cikti/): 0 / s\u0131n\u0131rs\u0131z', '- src/a.ts', '',
  '### Gizli bilgi taramas\u0131: temiz', '', '### Do\u011frulama komutlar\u0131', '- `npm test` -> **KALDI (kod 1)** (12 sn)', '- `npm run lint` -> **GE\u00c7T\u0130** (3 sn)', '- `npm run e2e` -> **ZAMAN A\u015eIMI** (600 sn)'].join('\n'), [
  '## Automatic check: FAILED', '', '### Problems', '- A protected file has changed: .env', '- Verification failed: npm test (FAILED (code 1))', '',
  '### Changed files (3)', 'Code and other files: 3 / 60 \u00b7 evidence (cikti/): 0 / no limit', '- src/a.ts', '',
  '### Secret scan: clean', '', '### Verification commands', '- `npm test` -> **FAILED (code 1)** (12 s)', '- `npm run lint` -> **PASSED** (3 s)', '- `npm run e2e` -> **TIMED OUT** (600 s)'].join('\n'));
same('feedback headings', '## Code Reviewer d\u00fczeltme istedi\n## QA Engineer hata buldu\n## Engineering Manager reddetti', '## Code Reviewer asked for changes\n## QA Engineer found a bug\n## Engineering Manager rejected the work');
same('answer of the user', '### Yan\u0131t (25.12.2026 10:00 \u00b7 panel \u00b7 Onaylad\u0131)', '### Answer (25.12.2026 10:00 \u00b7 panel \u00b7 Approved)');
same('job text', '# x\n\n- Proje: shop (`C:\\code\\shop`)\n- \u00d6ncelik: 1\n- Eklenme: 25.12.2026 10:00', '# x\n\n- Project: shop (`C:\\code\\shop`)\n- Priority: 1\n- Added: 25.12.2026 10:00');
const source = fs.readdirSync(input.root).filter(f => /\.ps1$/.test(f)).concat(['ofis/ofis.ps1']).map(f => fs.readFileSync(path.join(input.root, f), 'utf8')).join('\n');
// A row starts with "# " (title of a file), "## " (deeper heading), "- " (line between the title and the first heading) or nothing (any line).
// Places: {} any text, {s} a staff key, {n} the name of a staff member, {d} disks with their free space
veri = { roller: [{ anahtar: 'gelistirici', ad: 'Full-Stack Developer' }, { anahtar: 'frontend', ad: 'Frontend Developer' }] };
// Rows that the engine puts together from several texts: the texts to look for. Elsewhere every part of the row must be in the source.
const composed = { 'Outsource Consultant Dal: {} ({}); inceleyip birle\u015ftirebilirsin.': ["'Dal: ", '; inceleyip birle\u015ftirebilirsin.'], 'Outsource Consultant Kodda de\u011fi\u015fiklik yok.': ["'Kodda de\u011fi\u015fiklik yok.'"], '## Product Manager y\u00f6nlendirmesi': ["'Product Manager'", ' y\u00f6nlendirmesi"'], '## Kullan\u0131c\u0131n\u0131n do\u011frudan atamas\u0131 y\u00f6nlendirmesi': ["'Kullan\u0131c\u0131n\u0131n do\u011frudan atamas\u0131'", ' y\u00f6nlendirmesi"'],
  'Sorumlu: {s} ({}) | Destek: yok () | Engineering Manager: {} | Tur: {}': ['- Sorumlu: ', ' | Destek: '], 'Sorumlu: {} | \u0130nceleyen: yok [] | Engineering Manager: {} | Tur: {}': ['- Sorumlu: ', ' | \u0130nceleyen: '],
  'gereksinimler haz\u0131r (soru hakk\u0131 dolu; varsay\u0131mlarla)': ['"gereksinimler haz\u0131r', "' (soru hakk\u0131 dolu; varsay\u0131mlarla)'"], '{w} ek incelemesi: onaylad\u0131': [' ek incelemesi: ', "'onaylad\u0131'"],
  '{w} ek incelemesi: d\u00fczeltme istedi': [' ek incelemesi: ', "'d\u00fczeltme istedi'"], '{w} ({} istedi) yard\u0131m i\u015fi a\u00e7t\u0131': [' istedi)"', ' yard\u0131m i\u015fi a\u00e7t\u0131"'], 'kullan\u0131c\u0131 devam ettirdi': ["'kullan\u0131c\u0131'", ' devam ettirdi"'],
  'kullan\u0131c\u0131 karttan onaylad\u0131': ['"kullan\u0131c\u0131 karttan ', "'onaylad\u0131'"], 'kullan\u0131c\u0131 karttan reddetti': ['"kullan\u0131c\u0131 karttan ', "'reddetti'"], 'kullan\u0131c\u0131 karttan yan\u0131tlad\u0131': ['"kullan\u0131c\u0131 karttan ', "'yan\u0131tlad\u0131'"],
  'kullan\u0131c\u0131 karttan kapatt\u0131': ['"kullan\u0131c\u0131 karttan ', "'kapatt\u0131'"], '{} hakk\u0131 s\u0131f\u0131rland\u0131; beklemeden yeniden denenecek; s\u0131n\u0131r y\u00fcz\u00fcnden yanan {} deneme hakk\u0131 geri verildi': ['; s\u0131n\u0131r y\u00fcz\u00fcnden yanan ', ' deneme hakk\u0131 geri verildi'],
  "'{}' ad\u0131m\u0131 (tur {c}) iptalden sonra bitti; sonucu kaydedilmedi (ad\u0131m g\u00f6revi '{}', tur {c} durumuna ta\u015f\u0131yacakt\u0131)": ['iptalden sonra bitti; sonucu kaydedilmedi', "(ad\u0131m g\u00f6revi '", 'durumuna ta\u015f\u0131yacakt\u0131)'],
  'Testlerde say\u0131labilen bir sonu\u00e7 \u00e7\u0131kmad\u0131 (0 test ko\u015ftu); {} de\u011fi\u015fmedi. Ba\u015far\u0131s\u0131z komut: {k}': ["' Ba\u015far\u0131s\u0131z komut: '"], 'Testler ge\u00e7medi ({} test ge\u00e7ti); {} de\u011fi\u015fmedi. Ba\u015far\u0131s\u0131z komut: {k}': ["' Ba\u015far\u0131s\u0131z komut: '"],
  '\u0130K i\u015fe ald\u0131: {} ({}, yetki: oku)': ['\u0130K i\u015fe ald\u0131: ', ', yetki: '], '\u0130K i\u015fe ald\u0131: {} ({}, yetki: yaz)': ['\u0130K i\u015fe ald\u0131: ', ', yetki: '], '\u0130K i\u015fe ald\u0131: {} ({}, yetki: tam)': ['\u0130K i\u015fe ald\u0131: ', ', yetki: '],
  'Diskler: {d}': ['Diskler: ', ' GB bo\u015f'], '- T\u00fcr: yard\u0131m i\u015fi ({}); {} ({} istedi) a\u00e7t\u0131': ['- T\u00fcr: yard\u0131m i\u015fi (', 'istedi)"', ' a\u00e7t\u0131'],
  'System Administrator + Network Engineer ekibine verildi; hedef makineler: (Engineering Manager planda belirleyecek).': ['System Administrator + Network Engineer ekibine verildi; hedef makineler: ', "'(Engineering Manager planda belirleyecek)'"],
  'Uzman i\u015fi olarak verildi; sorumlu: (Engineering Manager uzman ak\u0131\u015f\u0131nda se\u00e7ecek).': ['Uzman i\u015fi olarak verildi; sorumlu: ', "'(Engineering Manager uzman ak\u0131\u015f\u0131nda se\u00e7ecek)'"],
  '\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; ayr\u0131 \u00e7al\u0131\u015fma klas\u00f6r\u00fcnde. Brif: plan.md.': ['\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; ', "'ayr\u0131 \u00e7al\u0131\u015fma klas\u00f6r\u00fcnde'", '. Brif: plan.md.'],
  '\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; proje: {}. Brif: plan.md.': ['\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; ', '"proje: ', '. Brif: plan.md.'] };
const parts = tr => composed[tr] || tr.replace(/^(?:##? |- )/, '').split(place).map(x => x.replace(/^[^\p{L}\p{N}#]+|[^\p{L}\p{N}#]+$/gu, '')).filter(x => x.length > 1);
// Texts of an engine job that is not live yet (#0378): the row may come first
const upcoming = ['Birle\u015ftir: ertelendi', 'Testler sonu\u00e7 vermeden durdu; {} de\u011fi\u015fmedi.', 'yan hat durduruldu; ad\u0131m sonucu yok say\u0131ld\u0131', "'{}' ad\u0131m\u0131 (tur {c}) yar\u0131da kesildi; ayn\u0131 a\u015famadan yeniden yap\u0131lacak",
  'denetim ertelendi',
  'Denetim tek ba\u015f\u0131na yinelenemedi; ayn\u0131 a\u015famadan yeniden denenecek. Tur ve deneme hakk\u0131 harcanmad\u0131.',
  'Birle\u015ftirme yar\u0131da durdu; {} de\u011fi\u015fmedi. Sonra yeniden denenecek.',
  'Ofiste ba\u015fka bir Birle\u015ftir s\u00fcr\u00fcyor; biraz sonra yeniden dene.',
  'ayn\u0131 anda en fazla {} paralel i\u015f y\u00fcr\u00fcyebilir',
  'ofisin kendi i\u015fleri yaln\u0131z ana s\u0131rada y\u00fcr\u00fcr',
  'i\u015fin hangi projeye ait oldu\u011fu belli de\u011fil',
  '{} projesinde ba\u015fka bir i\u015f s\u00fcr\u00fcyor',
  '\u015fu an s\u00fcren #{} i\u015fiyle ba\u011flant\u0131l\u0131',
  'bir ofis g\u00fcncellemesi bekliyor ya da s\u00fcr\u00fcyor',
  'ofis kay\u0131tlar\u0131 d\u00f6n\u00fc\u015ft\u00fcr\u00fcl\u00fcyor',
  'gerekli kaynak \u015fu an ba\u015fka bir i\u015fte kullan\u0131l\u0131yor ({})',
  'yan hattaki i\u015fle neyi payla\u015ft\u0131\u011f\u0131 bilinmiyor',
  'mesai bitti',
  'otomatik yan hat kapat\u0131ld\u0131',
  'ana s\u0131rada bekleyen bir i\u015fe yol verildi',
  'yapay zek\u00e2 kullan\u0131m hakk\u0131 ana s\u0131ra i\u00e7in korunuyor',
  'yapay zek\u00e2 kullan\u0131m hakk\u0131n\u0131n g\u00fcncel durumu bilinmiyor',
  'C: s\u00fcr\u00fcc\u00fcs\u00fcnde sanal makine i\u00e7in yeterli bo\u015f alan yok',
  'ba\u015far\u0131s\u0131z bir denetim tek ba\u015f\u0131na yineleniyor',
  'ba\u015fka kattan yard\u0131m bekleniyor',
  'g\u00f6rev kayd\u0131 okunamad\u0131 ya da yaz\u0131lamad\u0131',
  'paralel hat \u015fu an a\u00e7\u0131lam\u0131yor ({})'];
const quoted = source.replace(/''/g, "'");   // a quote inside a PowerShell text is written twice
const lost = reportLines.concat(history).filter(([tr]) => !upcoming.includes(tr) && parts(tr).some(x => !source.includes(x) && !quoted.includes(x)));
check('Turkish side of every engine line still exists in the engine (' + reportLines.length + ')', reportLines.length >= 100 && !lost.length, lost.map(x => x[0]).join(' | '));
const turkishLeft = reportLines.filter(([tr, en]) => turkish.test(en) || String(en.match(/\{[snd]?\}/g)) !== String(tr.match(/\{[snd]?\}/g)) || /^(?:##? |- )?/.exec(en)[0] !== /^(?:##? |- )?/.exec(tr)[0]);
check('English side has no Turkish letters, the same kind and the same places', !turkishLeft.length, turkishLeft.map(x => x[1]).join(' | '));
const shadowed = reportLines.filter(([tr, en]) => reportWords(inFile(fill(tr))) !== inFile(fill(en, true)));
check('no engine line is hidden by an earlier one', !shadowed.length, shadowed.map(x => x[0]).join(' | '));
const loose = reportLines.filter(([tr]) => tr.startsWith('- ')).map(([tr]) => '# x\n\n## y\n' + fill(tr)).filter(x => reportWords(x) !== x);
const empty = reportLines.filter(([tr]) => /^[^{]*: \{\}$/.test(tr)).filter(([tr, en]) => reportWords(inFile(tr.replace(' {}', ' '))).trimEnd() !== inFile(en.replace(' {}', '')));
check('lines without a value', !empty.length, empty.map(x => x[0]).join(' | '));
const dead = Object.keys(reportHeadings).filter(k => reportWords('## ' + k) === '## ' + k);
check('every heading of the table is found (' + Object.keys(reportHeadings).length + ')', !dead.length, dead.join(' | '));
same('help request without a helper', '# Yard\u0131m iste\u011fi 1 \u00b7 25.12.2026 10:00\n\n- \u00d6nerdi\u011fi ki\u015fi: (yok)\n\n## \u0130steyenin \u00e7\u0131kt\u0131s\u0131 (k\u0131rp\u0131lm\u0131\u015f)', '# Help request 1 \u00b7 25.12.2026 10:00\n\n- Suggested helper: (none)\n\n## Output of the requester (shortened)');
same('idea result without a score', '# x\n\nDurum: Reddedildi\nAI Ofis g\u00f6revi: \nPuan: ', '# x\n\nState: Rejected\nMain office job: \nScore: ');
check('the short lines of a file head do not change text below a heading', !loose.length, loose.join(' | '));
const stages = Object.entries(input.stages).filter(([code, name]) => reportWords('# x\n- \u0130steyen: 7 \u00b7 ad\u0131m: 7 \u00b7 a\u015fama: ' + name + ' \u00b7 ara\u00e7: 7') !== '# x\n- Requested by: 7 \u00b7 step: 7 \u00b7 stage: ' + ASAMA_VARSAYILAN[ASAMA_DEGERI[code]].replace('{LEAD}', 'Engineering Manager') + ' \u00b7 tool: 7');
check('every stage name (' + Object.keys(input.stages).length + ')', Object.keys(input.stages).length >= 25 && !stages.length, stages.join(' | '));
const causes = input.causes.filter(code => reportWords('KATEGORI: ' + code) === 'CATEGORY: ' + code);
check('every root cause code (' + input.causes.length + ')', input.causes.length >= 10 && !causes.length, causes.join(', '));
same('routing note', "## Engineering Manager\u02bc\u0131n y\u00f6nlendirmesi\n\nYaz\u0131l\u0131m ekibine verildi; proje: shop (`C:\\code\\shop`).", '## Routing by the Engineering Manager\n\nGiven to the software team; project: shop (`C:\\code\\shop`).');
same('server discovery', '# Ke\u015fif (talep ba\u015f\u0131)\n\nZaman: 25.12.2026 10:00:00\n\n| Makine | IP | VM | Ping |\n|---|---|---|---|\n| LAB-SRV | 192.0.2.10 | A\u00c7IK | yan\u0131t (1 ms) |\n| DB-SRV | 192.0.2.11 | kapal\u0131 | yan\u0131t yok |\n\nAna makine: bo\u015f RAM 12.3 GB / 64.0 GB\nDiskler: C: 120 GB bo\u015f, D: 40 GB bo\u015f, E: 1 GB bo\u015f, F: 2 GB bo\u015f, G: 3 GB bo\u015f',
  '# Discovery (start of the request)\n\nTime: 25.12.2026 10:00:00\n\n| Machine | IP | VM | Ping |\n|---|---|---|---|\n| LAB-SRV | 192.0.2.10 | on | reply (1 ms) |\n| DB-SRV | 192.0.2.11 | off | no reply |\n\nThis computer: 12.3 GB of 64.0 GB RAM free\nDisks: C: 120 GB free, D: 40 GB free, E: 1 GB free, F: 2 GB free, G: 3 GB free');
same('result line with staff', '- Sorumlu: gelistirici (claude/opus) | Destek: frontend (codex/gpt) | Engineering Manager: claude/opus | Tur: 1\n- Sorumlu: UI Designer (ui) [claude/opus] | \u0130nceleyen: yok [] | Engineering Manager: claude/opus | Tur: 2',
  '- Owner: Full-Stack Developer (claude/opus) | Support: Frontend Developer (codex/gpt) | Engineering Manager: claude/opus | Round: 1\n- Owner: UI Designer (ui) [claude/opus] | Reviewer: none | Engineering Manager: claude/opus | Round: 2');
same('help request', '# Yard\u0131m iste\u011fi 1 \u00b7 25.12.2026 10:00\n\n- \u0130steyen: Full-Stack Developer (gelistirici) \u00b7 ad\u0131m: gelistirme \u00b7 a\u015fama: Geli\u015ftiriliyor \u00b7 ara\u00e7: claude/opus\n- \u00d6nerdi\u011fi ki\u015fi: frontend\n\n## Neden\n\nFull-Stack Developer istedi: npm ci',
  '# Help request 1 \u00b7 25.12.2026 10:00\n\n- Requested by: Full-Stack Developer (gelistirici) \u00b7 step: development \u00b7 stage: In development \u00b7 tool: claude/opus\n- Suggested helper: Frontend Developer\n\n## Why\n\nAsked by Full-Stack Developer: npm ci');
same('parts of a split job', '# 1. par\u00e7a: Backend Developer\n\nPay\u0131: the API\n\n## Yap\u0131lanlar\nx\n\n# 2. par\u00e7a: Frontend Developer\n\nPay\u0131: the page\n\n(hen\u00fcz yap\u0131lmad\u0131)', '# Part 1: Backend Developer\n\nIts part: the API\n\n## Done\nx\n\n# Part 2: Frontend Developer\n\nIts part: the page\n\n(not done yet)');
same('approval', '### Yan\u0131t (25.12.2026 10:00 \u00b7 telefon \u00b7 Onaylad\u0131)\n\nOnayland\u0131.\n\nOnaylanan ad\u0131mlar:\n- 1. Open the port', '### Answer (25.12.2026 10:00 \u00b7 phone \u00b7 Approved)\n\nApproved.\n\nApproved steps:\n- 1. Open the port');
same('moved back on the board', '## Kullan\u0131c\u0131 i\u015fi panoda geri ald\u0131: Tamamland\u0131 -> Geli\u015ftiriliyor', '## The user moved the job back on the board: Done -> In development');
veri = null;

// RW-G the lines that decide what happens next
veri = { roller: [{ anahtar: 'gelistirici', ad: 'Full-Stack Developer' }, { anahtar: 'frontend', ad: 'Frontend Developer' }] };
same('decision and who fixes it', 'KARAR: DUZELT\nDUZELTECEK: gelistirici, frontend\n\n## Bulgular', 'DECISION: FIX\n\nFIX_BY: Full-Stack Developer, Frontend Developer\n\n## Findings');
same('final decision', 'KARAR: KABUL\nCOMMIT: Add the file picker\nOZET: The page has a file picker.', 'DECISION: ACCEPT\n\nCOMMIT: Add the file picker\n\nSUMMARY: The page has a file picker.');
same('share of the work', 'IS: frontend | the page, src/page.jsx', 'TASK: Frontend Developer | the page, src/page.jsx');
same('label lines in a list stay one list', '- SORUMLU: frontend\n- INCELEYEN: yok', '- OWNER: Frontend Developer\n- REVIEWER: none');
same('text after a decision stays in its paragraph', 'KARAR: ONAY\nAll tests passed.', 'DECISION: APPROVE\nAll tests passed.');
same('unknown staff key, machine name, sentence', 'SORUMLU: new-colleague\n\nHEDEF: LAB-SRV\n\nOZET: frontend and backend are done', 'OWNER: new-colleague\n\nTARGET: LAB-SRV\n\nSUMMARY: frontend and backend are done');
veri = null;
same('staff list not loaded yet', 'DUZELTECEK: gelistirici', 'FIX_BY: gelistirici');

// RW-H history, failed steps, floor messages, diff notes
veri = { roller: [{ anahtar: 'mimar', ad: 'Solution Architect' }, { anahtar: 'guvenlik', ad: 'Security Engineer' }] };
const sameEvent = (name, text, expected) => { const got = eventText(text); check(name, got === expected, got === expected ? '' : JSON.stringify(got)); };
// Texts that need no row: English, or only a name and numbers
const noRow = ['Outsource Consultant7', 'Rollback Git conflict: 7', 'Pending deployment is locked by another process; retry later.', 'private floor', 'invalid Antigravity model', 'Antigravity policy rejected', '#7 \u00b7 commit 7'];
const partLeft = (text, shown) => shown === text || text.split('; ').some(x => /\p{L}{3}.* /u.test(x) && shown.split('; ').includes(x));   // also one part of "a; b"
const missing = input.events.filter(x => !noRow.includes(x.text) && (turkish.test(eventText(x.text)) || partLeft(x.text, eventText(x.text))));
check('every history sentence of the engine has an English row (' + input.events.length + ')', input.events.length >= 300 && !missing.length, missing.length + ' missing: ' + missing.map(x => x.at + ' ' + x.text).join(' | '));
sameEvent('event', 'otomatik kontroller ge\u00e7ti', 'automatic checks passed');
sameEvent('event with two names', 'QA Engineer birlikte \u00e7al\u0131\u015ft\u0131; Full-Stack Developer s\u00fcr\u00fcyor', 'QA Engineer helped; Full-Stack Developer goes on');
sameEvent('two events in one', 'kullan\u0131c\u0131 onaylad\u0131; devam i\u015fi #0127 a\u00e7\u0131ld\u0131 (#0126 kart\u0131nda)', 'user approved; follow-up job #0127 opened (on card #0126)');
sameEvent('event that waits for the user', 'i\u015f tamamland\u0131; kullan\u0131c\u0131n\u0131n onay\u0131 bekleniyor', 'job done; waiting for the approval of the user');
sameEvent('command of the user', 'kullan\u0131c\u0131 komut verdi: Engineering Manager devam ettirdi (\u015fu anki ad\u0131m: Geli\u015ftiriliyor, yapan: Full-Stack Developer)', 'user gave a command: Engineering Manager moves the job on (current step: In development, done by: Full-Stack Developer)');
sameEvent('help job', 'Engineering Manager (Backend Developer istedi) yard\u0131m i\u015fi a\u00e7t\u0131', 'Engineering Manager opened a help job (asked by Backend Developer)');
sameEvent('details: owner and reviewer', 'sorumlu: mimar, inceleyen: yok', 'owner: Solution Architect, reviewer: none');
sameEvent('details: list of staff and yes', 'ek inceleme: guvenlik, mimar; QA testi: evet', 'extra review: Security Engineer, Solution Architect; QA test: yes');
sameEvent('details: counts', '3 teslim dosyas\u0131, 2 komut', 'deliverables: 3, commands: 2');
sameEvent('details: results of help jobs', '#0012 tamamland\u0131, #0013 iptal edildi', '#0012 done, #0013 cancelled');
sameEvent('details: parts', 'par\u00e7a 1/3; s\u0131rada Frontend Developer', 'part 1/3; next: Frontend Developer');
sameEvent('no tool available', "Deneme hakk\u0131 harcanmad\u0131; 25.12 15:22'de yeniden denenecek. Full-Stack Developer \u00e7al\u0131\u015famad\u0131: claude/claude-opus-5-6: g\u00fcnl\u00fck s\u0131n\u0131r doldu (80/80) | codex/gpt-6.2-sol: Codex kullan\u0131m s\u0131n\u0131r\u0131 (15:20'e kadar) | claude/sonnet: success You've hit your limit",
  "No attempt was used up; the next try is at 25.12 15:22. Full-Stack Developer could not work: claude/claude-opus-5-6: daily limit reached (80/80) | codex/gpt-6.2-sol: Codex usage limit (until 15:20) | claude/sonnet: success You've hit your limit");
sameEvent('stuck after failed checks', '3 turda tamamlanamad\u0131. Son sorun: otomatik kontroller kald\u0131: Do\u011frulama ba\u015far\u0131s\u0131z: npm test (KALDI (kod 1)); Korunan dosya de\u011fi\u015fmi\u015f: .env', 'Not finished in 3 rounds. Last problem: automatic checks failed: Verification failed: npm test (FAILED (code 1)); A protected file has changed: .env');
sameEvent('stuck after a rejection', '3 turda tamamlanamad\u0131. Son sorun: Engineering Manager reddetti', 'Not finished in 3 rounds. Last problem: Engineering Manager rejected the work');
sameEvent('end of a parallel lane', 'Engineering Manager, 2 ad\u0131m; Ekipten yard\u0131m bekliyor', 'Engineering Manager, steps: 2; Waiting for help from the team');
sameEvent('names of an earlier staff', 'lider kabul etti', 'lider accepted the work');
sameEvent('refused merge', 'Testler ge\u00e7medi (3/5 test ge\u00e7ti); main de\u011fi\u015fmedi. Ba\u015far\u0131s\u0131z komut: npm test (\u00e7\u0131k\u0131\u015f kodu 1) (main abc1234)', 'The tests did not pass (3/5 tests passed); main is unchanged. Failed command: npm test (exit code 1) (main abc1234)');
sameEvent('merge without a result, end of the output', "Testlerde say\u0131labilen bir sonu\u00e7 \u00e7\u0131kmad\u0131 (0 test ko\u015ftu); main de\u011fi\u015fmedi. Ba\u015far\u0131s\u0131z komut: npm test (\u00e7\u0131k\u0131\u015f kodu 1) \u00c7\u0131kt\u0131n\u0131n sonu: 'npm' is not recognized | operable program",
  "The tests gave no result that can be counted (0 tests ran); main is unchanged. Failed command: npm test (exit code 1) End of the output: 'npm' is not recognized | operable program");
sameEvent('merge with two failed commands', 'Testler ge\u00e7medi (3/5 test ge\u00e7ti); main de\u011fi\u015fmedi. Ba\u015far\u0131s\u0131z komut: npm test (zaman a\u015f\u0131m\u0131); npm run lint (\u00e7\u0131k\u0131\u015f kodu 2)', 'The tests did not pass (3/5 tests passed); main is unchanged. Failed command: npm test (timed out); npm run lint (exit code 2)');
sameEvent('bare lock reasons', 'Claude kullan\u0131m s\u0131n\u0131r\u0131', 'Claude usage limit');
sameEvent('lock reason with a time', "model kullan\u0131lam\u0131yor (17:10'e kadar)", 'the model is not available (until 17:10)');
sameEvent('sign-in with a time', "Claude CLI giri\u015fi ge\u00e7ersiz (17:10'e kadar)", 'Claude CLI sign-in not valid (next try at 17:10)');
sameEvent('programs that are not there', 'Full-Stack Developer \u00e7al\u0131\u015famad\u0131: claude/claude-opus-5-6: claude.exe bulunamad\u0131 | codex/gpt-6.2-sol: codex.exe bulunamad\u0131', 'Full-Stack Developer could not work: claude/claude-opus-5-6: claude.exe not found | codex/gpt-6.2-sol: codex.exe not found');
sameEvent('name with a dot', 'Node.js Developer birlikte \u00e7al\u0131\u015ft\u0131; Full-Stack Developer s\u00fcr\u00fcyor', 'Node.js Developer helped; Full-Stack Developer goes on');
sameEvent('command: take the job back', 'kullan\u0131c\u0131 komut verdi: Frontend Developer i\u015fi geri ald\u0131 (Full-Stack Developer b\u0131rakt\u0131)', 'user gave a command: Frontend Developer takes the job back from Full-Stack Developer');
sameEvent('help allowance used up', 'Full-Stack Developer \u00e7al\u0131\u015famad\u0131: yard\u0131m istendi: npm ci (ekip i\u00e7i yard\u0131m hakk\u0131 doldu)', 'Full-Stack Developer could not work: help requested: npm ci (team help allowance used up)');
sameEvent('missing approvals', 'eksik: Code Reviewer onay\u0131, QA Engineer onay\u0131', 'missing: approval of Code Reviewer, approval of QA Engineer');
sameEvent('HR could not work', '\u0130K \u00e7al\u0131\u015famad\u0131: claude/opus: zaman a\u015f\u0131m\u0131 (30 dk)', 'HR could not work: claude/opus: timed out (30 min)');
const problems = [['Hi\u00e7bir dosya de\u011fi\u015fmemi\u015f; g\u00f6rev uygulanmam\u0131\u015f g\u00f6r\u00fcn\u00fcyor.', 'No file has changed; the job does not seem to be done.'], ['\u00c7ok fazla dosya de\u011fi\u015fmi\u015f (80 kod ve \u00f6b\u00fcr dosya, s\u0131n\u0131r 60); kapsam ta\u015fm\u0131\u015f olabilir.', 'Too many files have changed (80 code and other files, limit 60); the work may go beyond the job.'],
  ['Korunan dosya de\u011fi\u015fmi\u015f: .env', 'A protected file has changed: .env'], ['Eklenen sat\u0131rlarda 2 olas\u0131 gizli bilgi (parola/anahtar) var; kald\u0131r\u0131lmal\u0131 ya da yap\u0131land\u0131rmaya ta\u015f\u0131nmal\u0131.', 'The added lines contain possible secrets (password or key): 2; remove them or move them to a configuration file.'],
  ['Do\u011frulama ba\u015far\u0131s\u0131z: npm test (KALDI (kod 1))', 'Verification failed: npm test (FAILED (code 1))'], ['Do\u011frulama ba\u015far\u0131s\u0131z: npm run e2e (ZAMAN A\u015eIMI)', 'Verification failed: npm run e2e (TIMED OUT)']];
const several = []; for (const a of problems) for (const b of problems) for (const c of [['', ''], ...problems]) if (a !== b) { const list = [a, b, c].filter(x => x[0]); several.push(list); }
const wrong = several.filter(list => eventText('3 turda tamamlanamad\u0131. Son sorun: otomatik kontroller kald\u0131: ' + list.map(x => x[0]).join('; ')) !== 'Not finished in 3 rounds. Last problem: automatic checks failed: ' + list.map(x => x[1]).join('; '));
check('several failed checks at once (' + several.length + ' lists)', !wrong.length, wrong.length + ' wrong, first: ' + (wrong[0] || []).map(x => x[0]).join('; '));
const detailText = typeof reportDetail === 'function' ? reportDetail : (event, x) => x;
const sameDetail = (name, event, text, expected) => { const got = detailText(event, text); check(name, got === expected, got === expected ? '' : JSON.stringify(got)); };
sameDetail('details that the engine writes', 'plan haz\u0131r', 'ek inceleme: guvenlik; QA testi: evet', 'extra review: Security Engineer; QA test: yes');
sameDetail('details of an event that waits for the user', 'i\u015f tamamland\u0131; kullan\u0131c\u0131n\u0131n onay\u0131 bekleniyor', '3 teslim dosyas\u0131', 'deliverables: 3');
sameDetail('answer of a helper: only the heading', 'QA Engineer birlikte \u00e7al\u0131\u015ft\u0131; Backend Developer s\u00fcr\u00fcyor', '## Yap\u0131lanlar Rapor bulunamad\u0131; plan haz\u0131r', '## Done Rapor bulunamad\u0131; plan haz\u0131r');
sameDetail('answer from the phone: only the source word', 'kullan\u0131c\u0131 karttan onaylad\u0131', 'telefon: evet, devam et', 'phone: evet, devam et');
for (const [event, text] of [['kullan\u0131c\u0131 karttan reddetti', 'panel: hay\u0131r, \u00f6nce testleri bitir'], ['kullan\u0131c\u0131 devam ettirdi', 'M\u00fc\u015fteri bu rengi reddetti'], ['kullan\u0131c\u0131 devam ettirdi', 'Yeni tasar\u0131m\u0131 Ay\u015fe onaylad\u0131'], ['ad\u0131m 1 onayland\u0131', 'Rapor dosyas\u0131 bulunamad\u0131'],
  ['kullan\u0131c\u0131 panoda ta\u015f\u0131d\u0131: Tak\u0131ld\u0131 -> Planlan\u0131yor', '\u00d6nce raporu oku; kullan\u0131c\u0131 onaylad\u0131'], ['kullan\u0131c\u0131 komut verdi: QA Engineer devrald\u0131 (Code Reviewer yerine)', 'hedef: 3 dakikan\u0131n alt\u0131nda a\u00e7\u0131l\u0131\u015f'], ['QA Engineer yard\u0131m istedi', 'Testleri ko\u015ftur; plan haz\u0131r'],
  ['gereksinimler haz\u0131r', 'Proje: tarif defteri; plan haz\u0131r'], ['Incident Manager yard\u0131m i\u015fi a\u00e7t\u0131', '#0013 \u2192 QA Engineer: npm bulunamad\u0131'], ['bilinmeyen olay', 'plan haz\u0131r']]) sameDetail('note stays: ' + event.slice(0, 26) + ' / ' + text.slice(0, 20), event, text, text);
sameDetail('approval from the phone without a text', 'kullan\u0131c\u0131 karttan onaylad\u0131', 'telefon:', 'phone:');
sameDetail('HR: whom we look for', 'Engineering Manager \u0130K\'dan i\u015fe al\u0131m istedi', 'aranan: Veri bilimci', 'wanted: Veri bilimci');
sameDetail('job closed without a note', 'kullan\u0131c\u0131 kapatt\u0131: art\u0131k gerekmiyor (#0126 kart\u0131nda)', 'Art\u0131k gerekmiyor.', 'No longer needed.');
sameDetail('closed box of a linked job', 'kullan\u0131c\u0131 kapatt\u0131: art\u0131k gerekmiyor', '#0126 kart\u0131nda kapat\u0131ld\u0131: m\u00fc\u015fteri vazge\u00e7ti', 'closed on card #0126: m\u00fc\u015fteri vazge\u00e7ti');
check('box of a closed job', reportClosed('Art\u0131k gerekmiyor.') === 'No longer needed.' && reportClosed('M\u00fc\u015fteri vazge\u00e7ti') === 'M\u00fc\u015fteri vazge\u00e7ti' && reportClosed(undefined) === '');
sameDetail('earlier delivery before the note of the user', 'kullan\u0131c\u0131 panoda ta\u015f\u0131d\u0131: Tak\u0131ld\u0131 -> Teslim haz\u0131rlan\u0131yor', 'eski teslim ar\u015fivlendi: teslim-1.json \u00b7 plan haz\u0131r', 'earlier delivery archived: teslim-1.json \u00b7 plan haz\u0131r');
sameDetail('help job done, then words of the agent', 'Incident Manager devam ettirdi', 'Tak\u0131lmay\u0131 gidermek i\u00e7in a\u00e7\u0131lan #0026-x (Yolu d\u00fczelt) tamamland\u0131. plan haz\u0131r', 'Job #0026-x (Yolu d\u00fczelt), opened to get this job going again, is done. plan haz\u0131r');
sameDetail('stage of the main office job', 'AI Ofis\u02bcte yeniden y\u00fcr\u00fcyor', 'tamamla', 'Committing');
sameDetail('result of a job on another floor', 'yard\u0131m geldi', '#0012 tamamland\u0131, #@20261225 tamamlanamad\u0131', '#0012 done, #@20261225 could not be completed');
sameDetail('no other floor', 'yard\u0131m ba\u015fka kata iletilemedi', 'Yard\u0131m ba\u015fka bir kattan istenemedi: Hedef kat bu kat\u0131n kendisi. Elinden gelen k\u0131sm\u0131 yap ya da ba\u015fka bir yol dene.', 'No other floor could be asked for help: The target floor is this floor itself. Do the part you can or try another way.');
sameDetail('note stays, too: telefon: alan\u0131 zorun', 'kullan\u0131c\u0131 devam ettirdi', 'telefon: alan\u0131 zorunlu olmas\u0131n', 'telefon: alan\u0131 zorunlu olmas\u0131n');
sameDetail('note stays, too: aranan: paketin ad\u0131n', 'QA Engineer yard\u0131m istedi', 'aranan: paketin ad\u0131n\u0131 bul', 'aranan: paketin ad\u0131n\u0131 bul');
sameDetail('note stays, too: M\u00fc\u015fteri vazge\u00e7ti', 'kullan\u0131c\u0131 kapatt\u0131: art\u0131k gerekmiyor', 'M\u00fc\u015fteri vazge\u00e7ti', 'M\u00fc\u015fteri vazge\u00e7ti');
sameDetail('note stays, too: telefonla konu\u015ftuk', 'kullan\u0131c\u0131 karttan onaylad\u0131', 'telefonla konu\u015ftuk', 'telefonla konu\u015ftuk');
sameEvent('words of an agent with a table', 'Ba\u015fka kata verilen i\u015f tamamlanamad\u0131: Yok (bitti). | Ad\u0131m | proje: x | evet |', 'Job given to another floor (could not be completed): Yok (bitti). | Ad\u0131m | proje: x | evet |');
sameEvent('command with a pipe', 'otomatik kontroller kald\u0131: Do\u011frulama ba\u015far\u0131s\u0131z: npm test | findstr PASS (KALDI (kod 1))', 'automatic checks failed: Verification failed: npm test | findstr PASS (FAILED (code 1))');
sameEvent('shortened reasons', 'codex/gpt-6.1-sol: atland\u0131 | codex/gpt-6-astra: Codex kullan\u0131m s\u0131n\u0131r\u0131 (05:31\'e kad...', 'codex/gpt-6.1-sol: skipped | codex/gpt-6-astra: Codex usage limit (05:31...');
sameEvent('reason of a refused deployment', 'Canl\u0131ya al\u0131namad\u0131: Ofisin kaynak deposu temiz de\u011fil (yar\u0131m kalm\u0131\u015f git i\u015flemi: MERGE_HEAD, sahnelenmi\u015f de\u011fi\u015fiklik); e\u015fitleme yap\u0131lmad\u0131, depo elle denetlenmeli', 'Not deployed: The source repository of the office is not clean (an unfinished git operation: MERGE_HEAD, staged changes); nothing was synchronised, check the repository by hand');
sameEvent('report of the check after a deployment', 'Canl\u0131ya alma do\u011frulamadan ge\u00e7medi; geri al\u0131nd\u0131. 38 betik ayr\u0131\u015ft\u0131r\u0131ld\u0131 Kat y\u00fcklendi: korunan kat #1 Kat y\u00fcklendi: ana Panel sayfas\u0131 a\u00e7\u0131lmad\u0131: /kat/ana/ (0); 3 deneme, 195 sn', 'The deployment did not pass the verification; it was rolled back. Scripts parsed: 38. Floor loaded: protected floor #1. Floor loaded: ana. Panel page did not open: /kat/ana/ (0); attempts: 3, 195 s');
sameEvent('error of a call without a result', 'QA Engineer \u00e7al\u0131\u015famad\u0131: claude/sonnet: \u00e7\u0131kt\u0131 \u00e7\u00f6z\u00fclemedi (kod 1): yok, ba\u011flant\u0131 kesildi', 'QA Engineer could not work: claude/sonnet: the output could not be read (code 1): yok, ba\u011flant\u0131 kesildi');
const frames = JSON.parse(fs.readFileSync(path.join(input.root, 'lang/en.json'), 'utf8').replace(/^\uFEFF/, '')), wrongNotice = [['#0378 waits until 25.12 13:32 and goes on by itself. Reason: codex/x: Codex kullan\u0131m s\u0131n\u0131r\u0131 (13:29\'e kadar) | claude/cla...', '#0378 waits until 25.12 13:32 and goes on by itself. Reason: codex/x: Codex usage limit (until 13:29) | claude/cla...'], ['#0386: plan haz\u0131r; proje: x', '#0386: plan haz\u0131r; proje: x']].filter(([tr, en]) => reportNotice(tr) !== en);
check('reason inside a notification, frame texts of the catalogue', !wrongNotice.length && reportFrames.every(([key, english]) => frames[key] === english), wrongNotice.map(x => reportNotice(x[0])).join(' | '));
check('event without details', !detailText('plan haz\u0131r', undefined) && !detailText(undefined, undefined));
sameDetail('delivery note of the consultant: files', 'i\u015f tamamland\u0131', 'Outsource Consultant 5 dosya; panelde \u00c7\u0131kt\u0131lar sekmesinde.', 'Files from the Outsource Consultant: 5; see the Outputs tab in the panel.');
sameDetail('delivery note of the consultant: branch', 'i\u015f tamamland\u0131', 'Outsource Consultant Dal: ekip/0042 (a1b2c3d); inceleyip birle\u015ftirebilirsin.', 'Outsource Consultant: branch ekip/0042 (a1b2c3d); you can review and merge it.');
sameDetail('delivery note of the consultant: no change', 'i\u015f tamamland\u0131', 'Outsource Consultant Kodda de\u011fi\u015fiklik yok.', 'Outsource Consultant: no code changes.');
sameEvent('floor message', 'Data and Analytics Office ekibi i\u015fe ba\u015flad\u0131', 'the team of the Data and Analytics Office floor started the work');
for (const text of ['Work in the folder x; run npm test, then write the report | done', '**\u00c7al\u0131\u015fma klas\u00f6r\u00fc:** `C:\\x`. B\u00fct\u00fcn komutlar bu klas\u00f6rde ko\u015facak; sonu\u00e7, rapora yaz\u0131l\u0131r.', 'Karar\u0131 ben verece\u011fim, \u00f6nce raporu g\u00f6ster', 'React, SQLite, 61 files'])
  sameEvent('text of an agent or the user: ' + text.slice(0, 24), text, text);
check('empty history text', eventText('') === '' && eventText(undefined) === '' && eventText(null) === '');
const event = (text, en) => text.replace(/\{e\}/g, en ? 'plan ready' : 'plan haz\u0131r').replace(/\{t\}/g, 'claude/opus').replace(/\{s\}/g, en ? 'Solution Architect' : 'mimar').replace(/\{p\}/g, en ? 'A protected file has changed: x' : 'Korunan dosya de\u011fi\u015fmi\u015f: x').replace(/\{k\}/g, 'npm test').replace(/\{[a-z]?\}/g, '7');
const hidden = history.filter(([tr, en]) => eventText(event(tr)) !== event(en, true));
check('no history row is hidden by an earlier one (' + history.length + ')', history.length >= 300 && !hidden.length, hidden.map(x => x[0] + ' => ' + eventText(event(x[0]))).join(' | '));
const kinds = history.filter(row => row[2] === 1).map(row => row[0]), moved = kinds.filter(x => !input.detailsByEngine.includes(x)).concat(input.detailsByEngine.filter(x => !kinds.includes(x)));
check('rows whose details the engine writes, too (' + kinds.length + ')', kinds.length >= 40 && !moved.length, moved.join(' | '));
const unread = input.pairs.filter(x => turkish.test(detailText(x.event, x.text)));
check('details that stand next to their event in the engine (' + input.pairs.length + ')', input.pairs.length >= 30 && !unread.length, unread.map(x => x.at + ' ' + x.event + ' / ' + x.text).join(' | '));
const badRows = history.filter(([tr, en]) => turkish.test(en) || String(en.match(/\{[a-z]?\}/g)) !== String(tr.match(/\{[a-z]?\}/g)));
check('English side of the history rows has no Turkish letters and the same places', !badRows.length, badRows.map(x => x[1]).join(' | '));
const notes = [['# \u00c7al\u0131\u015fma klas\u00f6r\u00fcndeki g\u00fcncel de\u011fi\u015fiklikler (abc1234..\u00e7al\u0131\u015fma a\u011fac\u0131)', '# Current changes in the working folder (abc1234..working tree)'], ["# Hen\u00fcz git'e eklenmemi\u015f yeni dosyalar:", '# New files that are not in git yet:'],
  ['#   src/yeni.js', '#   src/yeni.js'], ['# ekip/0012-dark-theme dal\u0131 (abc1234..ekip/0012-dark-theme)', '# Branch ekip/0012-dark-theme (abc1234..ekip/0012-dark-theme)'], ['# (de\u011fi\u015fiklik yok)', '# (no change)'],
  ['# \u2026 diff 600000 karakterde kesildi', '# \u2026 diff cut at 600000 characters'], ['Bu g\u00f6rev hen\u00fcz bir \u00e7al\u0131\u015fma dal\u0131 a\u00e7mad\u0131; g\u00f6sterilecek diff yok.', 'This job has no working branch yet; there is no diff to show.'],
  ['# Bu bir uzman i\u015fi; git diff yok. Teslimler i\u00e7in \u00c7\u0131kt\u0131lar sekmesine bak.', '# This is a specialist job; there is no git diff. The deliverables are on the Outputs tab.']];
const badNotes = notes.filter(([tr, en]) => noteText(tr) !== en);
check('notes above a diff', !badNotes.length, badNotes.map(x => noteText(x[0])).join(' | '));
veri = null;

// RW-F what must stay
const fence = '```\nKARAR: ONAY\n## Bulgular\n```';
same('code block', fence, fence);
same('text after a code block', fence + '\nKARAR: ONAY', fence + '\nDECISION: APPROVE');
same('sentence', 'The reviewer wrote KARAR: DUZELT in round 1.', 'The reviewer wrote KARAR: DUZELT in round 1.');
same('inline code in a sentence', 'Use `KARAR: ONAY` as the first line.', 'Use `KARAR: ONAY` as the first line.');
same('ordinary words', 'Karar: next week\nBulgular listed below', 'Karar: next week\nBulgular listed below');
same('unknown heading', '## Bulgular\u0131n \u00f6zeti ve notlar\n## My own heading', '## Bulgular\u0131n \u00f6zeti ve notlar\n## My own heading');
same('job title', '# Notlar\n# G\u00fcvenlik: login page\n# Sonu\u00e7: Notlar', '# Notlar\n# G\u00fcvenlik: login page\n# Result: Notlar');
same('sentence that ends like an engine heading', '- The user \u00f6neriyi reddetti', '- The user \u00f6neriyi reddetti');
same('names of built-in JavaScript members', '## constructor\nKARAR: constructor\n\nINCELEYEN: toString', '## constructor\nDECISION: constructor\n\nREVIEWER: toString');
same('job title that looks like an engine heading', '# Yard\u0131m iste\u011fi formu ekle\n# Test ekibi hata buldu', '# Yard\u0131m iste\u011fi formu ekle\n# Test ekibi hata buldu');
same('job text of the user', '# x\n\n## A\u00e7\u0131klama\n\n- Alan: m\u00fc\u015fteri ad\u0131 (zorunlu)\nHedef: Ziyaret\u00e7i say\u0131s\u0131n\u0131 art\u0131rmak.\n- Durum: a\u00e7\u0131k / kapal\u0131', '# x\n\n## Description\n\n- Alan: m\u00fc\u015fteri ad\u0131 (zorunlu)\nHedef: Ziyaret\u00e7i say\u0131s\u0131n\u0131 art\u0131rmak.\n- Durum: a\u00e7\u0131k / kapal\u0131');
same('text without a title', 'Hedef: Ziyaret\u00e7i say\u0131s\u0131n\u0131 art\u0131rmak.\n- Alan: m\u00fc\u015fteri ad\u0131', 'Hedef: Ziyaret\u00e7i say\u0131s\u0131n\u0131 art\u0131rmak.\n- Alan: m\u00fc\u015fteri ad\u0131');
const words = ['## Not (yet) implemented', '**Not (yet) tested**', '## 2. Not (yet) covered', '## Not: in scope', '## Is: the import safe?', '## IS'].join('\n');
same('English headings that start with Not or Is', words, words);
const quotes = ['- `KARAR: DUZELT` is shown twice.', '`KARAR: ONAY` and `KARAR: DUZELT` are the two answers.', '- `QA_TESTI: hayir` turns the test off', '-KARAR: ONAY', '+KARAR: DUZELT'].join('\n');
same('code at the start of a sentence, lines of a diff', quotes, quotes);
same('unknown value', 'KARAR: BELKI', 'DECISION: BELKI');
check('empty text', reportWords('') === '' && reportWords(null) === '' && reportWords(undefined) === '');
check('last check result', reportValue('KONTROL', 'GE\u00c7T\u0130') === 'PASSED' && reportValue('KONTROL', 'KALDI') === 'FAILED' && !reportValue('KONTROL', undefined));
const all = labels.map(([tr]) => tr + ': yok').concat(headings.map(x => x[0]), reportLines.map(([tr]) => tr)).join('\n');
DIL = null;
check('no catalog: the page is English', reportWords('KARAR: ONAY') === 'DECISION: APPROVE');
DIL = { language: 'tr', texts: { a: 'a' } };
check('Turkish panel shows the text unchanged', reportWords(all) === all && reportValue('KONTROL', 'GE\u00c7T\u0130') === 'GE\u00c7T\u0130' && history.every(([tr]) => eventText(tr) === tr) && notes.every(([tr]) => noteText(tr) === tr) && history.every(([tr]) => detailText(tr, 'plan haz\u0131r') === 'plan haz\u0131r') && detailText('x', 'telefon: evet') === 'telefon: evet');
DIL = { language: 'en', texts: { a: 'a' } };
const big = Array.from({ length: 20000 }, (_, i) => i % 5 ? '- line ' + i + ' of a long report: value | other' : '## Bulgular').join('\n');
const time = text => { const start = Date.now(); reportWords(text); return Date.now() - start; };
const long = time(big); check('20000 lines in under 2 s', long < 2000, long + ' ms');
// Slow regular expressions would stop the page on one long line, so this part runs in a process with a time limit
const speed = require('child_process').spawnSync(process.execPath, [__filename, process.argv[2], 'speed'], { encoding: 'utf8', timeout: 20000 });
let slowest = { ms: 99999, line: 'stopped after 20 s' }; try { slowest = JSON.parse(speed.stdout); } catch {}
check('one very long line of any kind in under 0.5 s', slowest.ms < 500, slowest.ms + ' ms: ' + slowest.line);
console.log(JSON.stringify(out));
'@
        $data = [ordered]@{ root = $Kaynak; labels = $protocol['labels']; values = $protocol['values']; headings = $protocol['headings']; asked = @($asked)
            stages = & ([scriptblock]::Create([regex]::Match((Read-Source 'ortak.ps1'), '(?s)\$script:AsamaAdlari = (@\{.*?\n\})').Groups[1].Value))
            events = $sentences.ToArray(); pairs = $pairs.ToArray(); detailsByEngine = $detailsByEngine
            causes = @((& ([scriptblock]::Create([regex]::Match((Read-Source 'cozucu.ps1'), '(?s)\$script:KokNedenKategorileri = (\[ordered\]@\{.*?\n\})').Groups[1].Value))).Keys) }
        $dataPath = Join-Path $tempFolder 'input.json'
        [IO.File]::WriteAllText($dataPath, (ConvertTo-Json -InputObject $data -Depth 5), $utf8)
        foreach ($s in $panelNames) {
            $jsPath = Join-Path $tempFolder ($s + '.js')
            [IO.File]::WriteAllText($jsPath, "let DIL = null, veri = null;`nconst dilMetni = (k, d) => d;`n$($staffName[$s])`n$($departments[$s])`n$($block[$s])`n$harness", $utf8)
            $ErrorActionPreference = 'Continue'
            $raw = & $node.Source $jsPath $dataPath 2>&1 | Out-String
            $code = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            $result = $null; try { $result = ($raw.Trim() -split "`n")[-1] | ConvertFrom-Json } catch {}
            Assert-Check "${s}: JS harness ran (exit $code)" ($code -eq 0 -and $null -ne $result) ($(if ($code -ne 0) { $raw.Trim() } else { '' }))
            if ($result) { foreach ($r in $result.PSObject.Properties) { Assert-Check "${s}: $($r.Name)" ([bool]$r.Value[0]) ([string]$r.Value[1]) } }
        }
    }
} catch {
    $script:Kalan++
    Write-Host ("BEKLENMEYEN HATA: {0}" -f $_.Exception.Message)
} finally {
    Remove-Item -LiteralPath $tempFolder -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
if ($script:Toplam -eq 0) { Write-Host 'HATA: 0 test koştu; hiç test çalışmaması başarısızlıktır.'; exit 1 }
Write-Host ("Sonuç: {0}/{1} denetim geçti" -f ($script:Toplam - $script:Kalan), $script:Toplam)
if ($script:Kalan -gt 0) { exit 1 }
exit 0
