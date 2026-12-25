# AI Ekip Ofisi: guide to working on our own code

This repository is **the mirror of the AI Ekip Ofisi's own code** (mirror: `{AYNA}`, live office: `{CANLI}`). You are now working on a task branch in this
repository. Do not touch the live office directly: once your change passes the tests, QA and the Code Reviewer's approval, **the engine itself**
merges it into the mirror's main, copies it to live and verifies it; if verification fails, it rolls back. Your job: a small, backward-compatible, tested change.

## Yapı
- Company building: `katlar.json` (main floor = AI Team Office; other floors `katlar\<id>`: Data and Analytics, Innovation Lab).
  The code is shared; each floor runs in its own loop with its own data (staff, settings, tasks).
- Engine (Windows PowerShell 5.1): `ortak.ps1` (file / JSON, floor resolution `AIEKIP_KAT` → `$Kok` data, `$KodKok` code; Ajan-Cagir, notifications),
  `ekip.ps1` (stages, main loop), `planlama.ps1` (Product Manager, Explorer, QA), `yonlendirme.ps1` (assign work), `uzman.ps1`,
  `altyapi.ps1`, `yardim.ps1`, `cozucu.ps1` (Incident Manager), `komut.ps1` / `paralel.ps1`, `yonetim.ps1` (CTO),
  `danisman.ps1`, `iletisim.ps1` (Comms between floors), `yaratici.ps1` / `kopru.ps1` (idea pipeline), `kendini.ps1` (this flow: mirror and deployment to live).
- Panel: `ofis\ofis.ps1` (127.0.0.1 TcpListener; floor chosen per request), `ofis\bina.html` (floor selector shell), `ofis\panel.html`
  (floor panel; the first `<script>` is the PikselOfis scene engine IIFE, the second script wires up the panel), `ofis\panel-innovation-lab.html`, `ofis\sohbet.ps1`.
- Prompts are `istemler\*.md` (template variables such as `{GOREV}`), role instructions are in `istemler\kadro\`. If a floor has a file with the same name
  under `katlar\<id>\istemler\`, that one is used.
- Settings files (`ayarlar.json`, `kadro.json`, `projeler.json`, and those of the floors) exist in the mirror for the tests but **are not deployed to live**
  (they change while the office runs). If a new setting is needed, the code must work with a sensible default when the setting is missing (when reading `ayarlar.json > blok`,
  use a default if it is missing). If a settings change is needed in live, say so clearly in your report.

## Kurallar (bunlar canlıyı bozar)
- `.ps1` files must be saved with **UTF-8 BOM** (non-ASCII characters); Windows PowerShell 5.1 syntax (no `?.`, `??`, `&&`).
- PowerShell variables are case-insensitive: writing `$kok` in a function shadows `$Kok`. In a script that dot-sources ortak.ps1
  do not use parameters named `[string]$Kat` / `$Kok`. Do not name a function `H`.
- The main loop reloads itself when a `.ps1` in the root folder changes: code that fails while loading stops the office.
  Every new module is dot-sourced in `ekip.ps1`; at the top level only function and `$script:` variable definitions.
- Do not write to task / state files (`gorevler\`, `durum\`, `calisma\`, `katlar\*\gorevler` ...) or to the live folder; do not write passwords / keys.
- Inline scripts in the panel HTML run under a nonce-based CSP; do not add external resources. Variables in the first script (PikselOfis) are not visible
  from the second script; access them through `PikselOfis.*`.
- Keep the change small; for the place whose behaviour changes, look at its test or add one (`testler\*.test.ps1`, offline, sandbox with a fake agent).
- The English panel shows the fixed Turkish texts of reports, of a job's history and of failed steps in English. The table is the "report words" block of
  `ofis\panel.html` and `ofis\panel-innovation-lab.html` (both copies stay identical); files and records keep the Turkish text. A job that adds or changes such
  a text in the engine adds or changes its row, too. `testler\report-words.test.ps1` names the sentences without a row that stand directly in a call such as
  `Gecmis-Ekle` or `Takildi`; it does not see a text that comes from a variable, so check those by hand. A history row with a third value 1 also translates the
  details of its event (also add it to the list `$detailsByEngine` of the test); without it they stay as they are: words of the user or of an agent.

## Testler (kontrol aşamasında otomatik koşar; sen de koşabilirsin)
    powershell -NoProfile -ExecutionPolicy Bypass -File testler\ofis-duman.test.ps1     (parsing, BOM, JSON, page scripts, floor loading)
    powershell -NoProfile -ExecutionPolicy Bypass -File testler\katlar.test.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File testler\planlama-katmani.test.ps1
The tests set up their own sandboxes under `%TEMP%`; they do not touch the live office.

For more than one suite use the shared runner; do not write your own loop:
    powershell -NoProfile -ExecutionPolicy Bypass -File testler\run-suites.ps1 -Source <work folder> -Out <new folder outside the work folder> [-Set k2 | -Suites a,b]
Without `-Set` or `-Suites` it runs all current suites and `host\tests`, several at a time (about 10 minutes); the table names what is left out. It makes the
fresh clone of the K2 rule by itself (last commit plus uncommitted and new files), starts each suite from cmd.exe, records every exit code, runs a red suite once
more alone and writes one table, `results.md`. Start it first and in the background. While it runs, start no other suite, neither by hand nor through a helper
(two copies of one suite disturb each other): read, use the panel or write the report. Wait until the process has ended, not for a fixed time; its last line must
be `RUN COMPLETE: GREEN`. That line decides: known old failures are listed by name in `testler\known-failures.ps1`, which only the owner's decision changes.
A second run waits for the first one. A helper runs only the suites the change touches; the full run belongs to the QA stage.

K2 rule (#0228, extended by #0282): a job that touches `ofis\`, `kendini.ps1`, `lang\` or any engine `.ps1` at the repository root (for example `ortak.ps1`,
`durum.ps1`, `ekip.ps1`) must, before acceptance, run `testler\english-transition.test.ps1` with `-Suite E03`, `-Suite E03b`, `-Suite E04A`, `-Suite E04d`
and `-Suite E05a`, plus `testler\ofis-duman.test.ps1`, `testler\katlar.test.ps1`, `testler\planlama-katmani.test.ps1` and `testler\gorunen-ad.test.ps1`.
Run them with `testler\run-suites.ps1 -Set k2`, or by hand in a fresh clone of the candidate branch with `core.autocrlf=false` set before checkout, from cmd.exe,
and record each real exit code right away.
A KALDI line, a non-zero exit code or a zero test count blocks acceptance. A new engine function needs an approved Verb-Noun name registered in the
English-transition dictionary (both `02-sozluk.json` and `02-sozluk.md`, same version) before the guards accept it.

## Where things are (do not search the disk for them)
- Search only in the working folder and in folders named in the job, never from the office root, `calisma\` or the user folder: hundreds of old work folders make such a search take minutes.

## Canlıya alma
After the approval gate the stage is `canliya_al`: the branch is merged into the mirror's main, the files in scope (root `.ps1`, `ofis\`, `istemler\`,
`testler\`, `araclar\`, `katlar.json`, `katlar\<id>\istemler|bilgi|araclar`) are backed up and copied to live; the scripts are parsed,
each floor is loaded in a separate process, and if the panel changed it is restarted and the page and API are checked. If this fails, live is restored from the backup.
If the loop fails repeatedly in the hour after a deployment, the last deployment is rolled back automatically.
