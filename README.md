# AI Office

[Türkçe](README.tr.md)

AI Office is a Windows program that runs the AI command line tools you already have (Claude Code, Codex, Gemini CLI) as a team. You describe a job. An Engineering Manager plans it, developers write it, QA tests it, a Code Reviewer checks it, and only an approved change is committed to the branch of the job. A local web page shows who is working on what.

![The office panel with made-up jobs](docs/panel.png)

It is written in Windows PowerShell with a plain HTML panel. There is no server to rent and nothing to compile.

## What it does

- **Plans before it codes.** A Product Manager turns your request into testable requirements, and a Codebase Explorer reads your project first.
- **Works on a branch.** Every software job gets its own Git branch and work folder. Your main branch stays as it is until you press Merge. The office itself never pushes.
- **Keeps writer and reviewer apart.** The reviewer uses a different model than the developer. Without its approval a team job is not committed.
- **Asks when it needs you.** Questions and approvals appear as cards in the panel. The team continues when you answer.
- **Leaves part of your plan to you.** With Claude, the office stops when 30 % of the current 5-hour window is left, and goes on by itself when the next window opens. Jobs also wait when any other tool is at its limit.
- **Does more than code.** Specialists for design, sound, security and communication, and system administrators for machines you name.
- **Has floors.** Separate teams with their own staff and jobs: software, SAP data and analytics, ideas and proofs of concept.

## How a job runs

```mermaid
flowchart LR
  A[Your request] --> B[Requirements]
  B --> C[Code scan]
  C --> D[Plan]
  D --> E[Development]
  E --> F[Automatic checks]
  F --> G[QA tests]
  G --> H[Code review]
  H -->|changes needed| E
  H -->|approved| I[Acceptance]
  I --> J[Commit on the job branch]
```

If you allow it in the setup, small jobs go to the Outsource Consultant instead: one agent that finishes them alone, without QA and without a review. Read such a change yourself before you merge it.

## What you need

- Windows 10 or 11 with Windows PowerShell 5.1 (part of Windows)
- [Git for Windows](https://git-scm.com/download/win), with your name and e-mail set in Git
- At least one of these tools, installed and signed in with your own account: [Claude Code](https://code.claude.com/docs/en/setup), [Codex](https://learn.chatgpt.com/docs/codex/cli), [Gemini CLI](https://geminicli.com/) (needs a paid API key or a Code Assist licence)
- Optional: Python 3 (mail, SAP tools), VMware (virtual machines), Tailscale (panel on your phone)

The AI tools use your own subscription or API account, with its limits and costs.

## Installation

1. Get the code. Choose a folder where it can stay.

   ```powershell
   git clone https://github.com/oguzhanbalaban/ai-office.git
   cd ai-office
   ```

2. Allow scripts in this window only, then run the setup. It asks a few questions; Enter accepts the suggestion.

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
   .\setup.ps1
   ```

3. Open the panel. Keep this window open. The address is http://127.0.0.1:8765/; the panel closes after an hour without a visit, and the same command opens it again.

   ```powershell
   .\ofis\ofis.ps1 -Ac
   ```

4. Start the team in a second window, in the same folder. Ctrl+C stops it, together with the agent that is working.

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
   .\baslat.ps1 -Konsol
   ```

Read [SECURITY.md](SECURITY.md) before the first real job: some roles run commands without asking.

## Your first job

Use **+ New task** in the panel, or the command line in a third window. Begin with a small test project: a Git repository with at least one commit.

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\is-ver.ps1 -Baslik "Add a dark theme" -Aciklama "The settings page needs a switch between light and dark." -Ipucu C:\Projects\my-app -Dogrulama "npm test"
```

`-Ipucu` is the project folder, `-Dogrulama` the command that runs its tests. The board shows where every job is:

![The task board with made-up jobs](docs/board.png)

When the job is finished, open it in the panel: you see the plan, the changes, the test report and the review. **Merge** takes the branch into your main branch if the tests pass there too. It needs a test command whose result it can count (Jest, Vitest, pytest and cargo work) and a branch called `main`, or its name as `temel_dal` in `projeler.json`. Otherwise merge the branch yourself with Git; its name begins with `ekip/`.

## Daily use

Every new window first needs the `Set-ExecutionPolicy` line from step 2.

| You want to | Command |
|---|---|
| See the state | `.\durum.ps1` |
| Pause and go on | `.\durum.ps1 -Duraklat` and `.\durum.ps1 -Surdur` |
| Start with Windows, or stop that | `.\kur.ps1` and `.\kaldir.ps1` |
| Let the Communications Coordinator use a mailbox (Gmail with an app password, needs Python 3) | `.\eposta-kur.ps1` |
| Open the panel on your phone through Tailscale | `.\ofis\telefon-kur.ps1` |

For Claude the office reads the real percentages of your plan. For Codex and Gemini it counts its own calls per day (`gunluk_sinir`); when the count is reached, the tool rests until midnight, and the panel has a button to reset it.

## Settings

`setup.ps1` creates your settings from `templates\`. They are ignored by Git. The main ones in `ayarlar.json`:

| Setting | Meaning |
|---|---|
| `language` | `en` or `tr` |
| `claude.min_kalan_yuzde` | Percent of every 5-hour Claude window that stays for you (30); of the week, the same share of the time that is left |
| `gunluk_sinir` | Calls per day for each tool; for Claude only until its real percentages are known |
| `roller` | Models of each role, in order of preference (easier: the character card in the panel) |
| `dongu.calisma_saatleri` | Working hours of the team |
| `gorev.yeni_proje_kok` | Folder for new projects the team creates; empty: `ai-ekip-projeler` in your user folder |
| `planlama` | Which planning steps are used |
| `birlestir.otomatik` | Off by default. `true`: an accepted job is merged into your local main branch by itself when the tests pass there |
| `danisman.etkin` | The Outsource Consultant for small jobs; the setup asks |
| `altyapi.makineler` | Machines the System Administrator and the Network Engineer may work on; empty: both are switched off |
| `kendini_gelistirme.etkin` | Off by default. `true`: the team may also work on the code of this office |
| `bildirim` | Desktop and phone notifications |
| `model_updates.enabled` | Off by default. `true`: once a day the office updates the Claude CLI and moves the roles to newer models of the same family |
| `office_processors.mask` | Optional: limits the office to some processor cores, for example `"FF00"` |

## Folders

| Folder | Content |
|---|---|
| root `*.ps1` | The engine: main loop, planning, review, limits, records |
| `ofis\` | Panel server and pages |
| `istemler\` | Prompts of the team |
| `katlar\` | The other floors |
| `lang\` | English and Turkish texts |
| `templates\` | Settings templates |
| `testler\` | Test suites; run them all with `testler\run-suites.ps1` (5 to 10 minutes, no AI calls) |

## Good to know

- Windows only.
- The project began in Turkish. File names, function names and most code comments are Turkish. The panel and the prompts are English, with a switch to Turkish. The report files keep fixed Turkish words, headings and short notes of the engine, for example `KARAR: ONAY` and `KARAR: DUZELT`; the English panel shows them in English (`DECISION: APPROVE`, `DECISION: FIX`). The window of the team, the log, the history of a job, the notes above a diff and most error reasons are still in Turkish.
- The Data and Analytics floor needs your own SAP servers; describe them in `katlar\data-analytics\bilgi\sap-ortami.md`.
- Use one copy per Windows account: a second copy shares the names of the locks and of the automatic start.
- AI makes mistakes. Read a change before you merge it.
- This is a personal project, not a product of Anthropic, OpenAI, Google or SAP.

## Licence

[MIT](LICENSE)
