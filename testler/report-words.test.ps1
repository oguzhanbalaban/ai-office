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

RW-C to RW-F run the real JavaScript of both panels and need node.exe.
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
        $staffName[$s] = [regex]::Match($page[$s], "(?m)^const ROL_ADI = .*$").Value + "`n" + [regex]::Match($page[$s], '(?s)function rolAdi\(k\) \{.*?\n\}').Value + "`n" + (@([regex]::Matches($page[$s], '(?s)const ASAMA_(?:DEGERI|VARSAYILAN) = \{.*?\};') | ForEach-Object { $_.Value }) -join "`n")
    }
    Assert-Check 'report words block exists in both panels and is identical' ($block['panel.html'].Length -gt 300 -and ($block['panel.html'] -ceq $block['panel-innovation-lab.html']))

    Write-Host 'RW-B report places and raw places'
    $reports = @{
        'panel.html'                = @('d.gorev_md', 'd.sonuc_md', 'd.yonlendirme_md', 'c.md', 'y.md', 'd.gereksinimler_md', 'd.kesif_md', 'y.brif', 'y.sonuc.rapor', 'd.canliya_alim_md', 'd.plan_md', 'd.sorular_md', 'metin', 'd.ilkeler_md', 'd.rapor_md')
        'panel-innovation-lab.html' = @('d.gorev_md', 'd.sonuc_md', 'd.yonlendirme_md', 'c.md', 'y.md', 'd.kesif_md', 'd.plan_md', 'd.sorular_md', 'metin', 'm')
    }
    foreach ($s in $panelNames) {
        $p = $page[$s]
        $missing = @($reports[$s] | Where-Object { $p -cnotmatch ('\breportMd\(' + [regex]::Escape($_) + '\b') })
        Assert-Check "${s}: every report place uses reportMd()" ($missing.Count -eq 0) ($missing -join ', ')
        $rawCalls = @([regex]::Matches($p, '(?<![\w.])md\(([^()]*)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
        $rawExpected = @('b.talimat', 'd.plan_gecersiz_md', 'kod.metin', 'm.metin', 'metin', 'reportWords', 't') | Sort-Object   # 'metin': function md(metin) itself
        Assert-Check "${s}: only chat, instructions, source files, deliveries and an invalid plan keep md()" (($rawCalls -join ',') -ceq ($rawExpected -join ',')) ($rawCalls -join ', ')
        Assert-Check "${s}: reportMd() is md() on the translated text" ($p.Contains('const reportMd = text => md(reportWords(text));'))
        Assert-Check "${s}: the last check result in the summary uses the same words" ($p.Contains("reportValue('KONTROL', g.son_kontrol)"))
    }

    $english = Read-Source 'lang\en.json'
    $turkishWords = @([regex]::Matches($english, '(?m)^\s*"(?!agent\.outputLanguage"|panel\.plan\.invalid"|innovationLab\.invalidPlan")([^"]+)": ".*\b(?:KARAR|ONAYLA|REVIZE|REDDET|DUZELT)\b') | ForEach-Object { $_.Groups[1].Value })
    Assert-Check 'no other English panel text names a Turkish decision word' ($turkishWords.Count -eq 0) ($turkishWords -join ', ')

    Write-Host 'RW-C to RW-G JS behaviour (node.exe)'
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
        $folders = @('istemler') + @(Get-ChildItem -LiteralPath (Join-Path $Kaynak 'katlar') -Directory | ForEach-Object { "katlar\$($_.Name)\istemler" })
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

        $harness = @'
const fs = require('fs'), path = require('path');
const out = {};
const check = (name, ok, detail) => { out[name] = [!!ok, detail ? String(detail).slice(0, 400) : '']; };
const input = JSON.parse(fs.readFileSync(process.argv[2], 'utf8').replace(/^\uFEFF/, ''));
const turkish = /[\u00e7\u011f\u0131\u00f6\u015f\u00fc\u00c7\u011e\u0130\u00d6\u015e\u00dc]/;
const same = (name, text, expected) => { const got = reportWords(text); check(name, got === expected, got === expected ? '' : JSON.stringify(got)); };
const place = /\{[snd]?\}/, fill = (text, en) => text.replace(/\{s\}/g, en ? 'Frontend Developer' : 'frontend').replace(/\{d\}/g, en ? 'C: 1 GB free' : 'C: 1 GB bo\u015f').replace(/\{n\}/g, 'Full-Stack Developer').replace(/\{\}/g, '7');
const inFile = text => /^#/.test(text) ? text : text.startsWith('- ') ? '# x\n' + text : '## x\n' + text;
DIL = { language: 'en', texts: { a: 'a' } };
if (process.argv[3] === 'speed') {
  const gap = ' '.repeat(100000), lines = ['', '- ', '> ', '# ', '## ', '**', '| ', '`', 'OZET: ', 'KARAR: ', 'SORUMLU: ', '**KARAR'].map(x => x + 'a' + gap + 'b')
    .concat(['## a' + ' ('.repeat(50000), 'SORUMLU: ' + 'a, '.repeat(33000) + '!', '**' + 'a '.repeat(50000), '#'.repeat(100000), '-'.repeat(100000)])
    .concat(reportLines.map(([tr]) => { const p = tr.split(place), middle = p.slice(1, -1).join('x') || ' '; return inFile(p[0] + middle.repeat(Math.ceil(30000 / middle.length)) + 'x'); }));
  let slowest = { ms: 0, line: '' };
  for (const line of lines) { const start = Date.now(); reportWords(line); const ms = Date.now() - start; if (ms > slowest.ms) slowest = { ms, line: line.slice(0, 40) }; }
  console.log(JSON.stringify(slowest)); process.exit(0);
}

// RW-C protocol table
input.labels.TUR = 'TYPE';   // the only answer with TUR (Incident Manager) means the type of the job, not a round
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
const composed = { '## Product Manager y\u00f6nlendirmesi': ["'Product Manager'", ' y\u00f6nlendirmesi"'], '## Kullan\u0131c\u0131n\u0131n do\u011frudan atamas\u0131 y\u00f6nlendirmesi': ["'Kullan\u0131c\u0131n\u0131n do\u011frudan atamas\u0131'", ' y\u00f6nlendirmesi"'],
  'Sorumlu: {s} ({}) | Destek: yok () | Engineering Manager: {} | Tur: {}': ['- Sorumlu: ', ' | Destek: '], 'Sorumlu: {} | \u0130nceleyen: yok [] | Engineering Manager: {} | Tur: {}': ['- Sorumlu: ', ' | \u0130nceleyen: '],
  'Diskler: {d}': ['Diskler: ', ' GB bo\u015f'], '- T\u00fcr: yard\u0131m i\u015fi ({}); {} ({} istedi) a\u00e7t\u0131': ['- T\u00fcr: yard\u0131m i\u015fi (', 'istedi)"', ' a\u00e7t\u0131'],
  'System Administrator + Network Engineer ekibine verildi; hedef makineler: (Engineering Manager planda belirleyecek).': ['System Administrator + Network Engineer ekibine verildi; hedef makineler: ', "'(Engineering Manager planda belirleyecek)'"],
  'Uzman i\u015fi olarak verildi; sorumlu: (Engineering Manager uzman ak\u0131\u015f\u0131nda se\u00e7ecek).': ['Uzman i\u015fi olarak verildi; sorumlu: ', "'(Engineering Manager uzman ak\u0131\u015f\u0131nda se\u00e7ecek)'"],
  '\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; ayr\u0131 \u00e7al\u0131\u015fma klas\u00f6r\u00fcnde. Brif: plan.md.': ['\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; ', "'ayr\u0131 \u00e7al\u0131\u015fma klas\u00f6r\u00fcnde'", '. Brif: plan.md.'],
  '\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; proje: {}. Brif: plan.md.': ['\u0130\u015f tek par\u00e7a olarak Outsource Consultant\u02bca (terminal yetkili yapay zeka ajan\u0131) verildi; ', '"proje: ', '. Brif: plan.md.'] };
const parts = tr => composed[tr] || tr.replace(/^(?:##? |- )/, '').split(place).map(x => x.replace(/^[^\p{L}\p{N}#]+|[^\p{L}\p{N}#]+$/gu, '')).filter(x => x.length > 1);
const lost = reportLines.filter(([tr]) => parts(tr).some(x => !source.includes(x)));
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
check('Turkish panel shows the text unchanged', reportWords(all) === all && reportValue('KONTROL', 'GE\u00c7T\u0130') === 'GE\u00c7T\u0130');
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
