# Security

AI Office starts AI agents on your computer. Read this before you give it a real job.

## Who may do what

| Rights (`yetki` in `kadro.json`) | Roles | What that means |
|---|---|---|
| Read (`oku`) | CTO, Engineering Manager, Product Manager, Codebase Explorer, Code Reviewer, Incident Manager, HR | Reading tools only. They can read every file your Windows account can read |
| Write (`yaz`) | Developers, Solution Architect, designers, Communications Coordinator | Change files. They are told to stay in the folder of the job; with Claude Code this is an instruction, not a barrier |
| **Full (`tam`)** | **QA Engineer, Security Engineer** | **Run any command without asking and without a sandbox**, with the rights of your Windows account. QA does this in every ordinary software job, because it runs your tests |
| **Full, off at first** | **System Administrator, Network Engineer** | The same. They stay switched off until a machine is named in `ayarlar.json > altyapi.makineler`; the setup asks you |
| **Full, off at first** | **Outsource Consultant** | Does small jobs alone, without QA and without a review. Claude Code: any command except a short list that can be avoided. Codex: sandbox with network. Gemini: no limits. Switch: `danisman.etkin` |

On the Data and Analytics floor most employees have full rights, because they work on servers. That floor is closed until you open it.

`yetki` is a ceiling: with `oku` or `yaz` a role gets no more than that. `planlama.qa_testi: false` switches the QA tests off. Employees that HR hires get at most `yaz`, unless you allow more with `ik.tam_yetki_verebilir`. Prompts guide an agent, but they are not a technical barrier.

## Safe start

- Begin with a test project, not with your most important repository.
- **Give the office only repositories whose code you would run yourself.** Their tests, settings and texts can start programs on your computer, also during a step that only reads.
- Do not run the office from an administrator window, and not on a computer you share with others.
- Add only machines you own, and keep backups of them.
- Read the change before you merge it. The office commits to its own branch and never pushes. Agents that can run commands are told not to push, but a command line can get around that.
- Keep passwords out of job descriptions. The automatic check stops a commit with typical keys and tokens; it does not find everything.
- To stop everything at once, press Ctrl+C in the window of the team; a running agent is ended too.

## The panel

- It listens on `127.0.0.1` only, so other computers cannot reach it.
- A key, the host name and the origin check keep other web pages out. They do **not** protect against other programs or other Windows accounts on the same computer.
- `ofis\telefon-kur.ps1` can open it to your own devices through Tailscale and registers a task that keeps it running. It is off until you run it, and it does not open the panel to the internet.

## What leaves your computer

- Prompts, and the files the agents read, go to the provider of the AI tool you use (Anthropic, OpenAI, Google), under your account and its terms.
- Notifications go to ntfy.sh only if you set a topic. They contain job titles, summaries and folder names, and whoever knows the topic can read them.
- Mail is used only after you run `eposta-kur.ps1` (Gmail with an app password). Then every mail job sends the last 25 messages to your AI provider, and the Communications Coordinator sends up to 30 messages a day without asking you first. Use a separate mailbox if that is a problem. The password is stored encrypted for your Windows account.
- AI Office itself sends no usage data anywhere.

## Switched off by default

| Setting | When switched on |
|---|---|
| `birlestir.otomatik` | Accepted jobs are merged into your main branch by themselves when the tests pass |
| `kendini_gelistirme.etkin` | The team may work on the code of this office, in a second repository beside this folder that also holds a copy of your settings. With `otomatik`, accepted changes go live without a question |
| `model_updates.enabled` | Once a day the office updates the Claude CLI and moves roles to newer models |

## What Git ignores

Your settings, the description of your SAP servers, jobs, records, logs, reports, work folders, mail and phone settings, keys and `.env` files. Prompts of employees that HR hires (`istemler\kadro\`) are not ignored.

## Reporting a problem

Open an issue in this repository. Please leave out personal data and do not post a working attack.
