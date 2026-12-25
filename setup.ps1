<#
setup.ps1 - Sets up AI Office on this computer. Windows PowerShell 5.1 or newer.

  .\setup.ps1                  asks a few questions and writes your own settings files
  .\setup.ps1 -TemplatesOnly   creates the missing settings files from templates\ without a question (tests, developers)

It downloads nothing and signs in nowhere: install Git and at least one AI tool first and sign in there.
Your settings (ayarlar.json, kadro.json, projeler.json here and in katlar\<floor>\) are ignored by Git; templates\ stays unchanged.
Dot-sourced, this file only defines its functions (tests).
#>
[CmdletBinding()]
param([switch]$TemplatesOnly)

$script:Root = $PSScriptRoot
$script:Tools = @('claude', 'codex', 'gemini')
$script:Utf8 = New-Object Text.UTF8Encoding $false

# ---------------------------------------------------------------- questions
function Read-Answer([string]$Question, [string]$Default = '', [scriptblock]$Check, [switch]$AllowEmpty) {
    while ($true) {
        $label = $Question
        if ($Default) { $label += " [$Default]" }
        if ($AllowEmpty) { $label += ' (- = leave empty)' }
        $a = ([string](Read-Host $label)).Trim()
        if (-not $a) { $a = $Default }
        if ($AllowEmpty -and $a -eq '-') { $a = '' }
        if (-not $a -and -not $AllowEmpty) { Write-Host 'Please enter a value.'; continue }
        if ($a -and $Check -and -not (& $Check $a)) { Write-Host 'That does not fit; please try again.'; continue }
        return $a
    }
}
function Read-YesNo([string]$Question, [bool]$Default = $false) {
    $d = 'n'; if ($Default) { $d = 'y' }
    return ((Read-Answer "$Question (y/n)" $d { param($s) $s -match '^(y|n|yes|no)$' }) -match '^y')
}
function Test-File([string]$Path) {
    if (-not $Path) { return $false }
    try { return [bool](Test-Path -LiteralPath $Path -PathType Leaf -ErrorAction Stop) } catch { return $false }
}

# ---------------------------------------------------------------- settings files
# Template -> your own file: templates\ayarlar.json -> ayarlar.json, templates\katlar\<floor>\kadro.json -> katlar\<floor>\kadro.json ...
function Get-TemplateFiles {
    $t = Join-Path $script:Root 'templates'
    return @(Get-ChildItem -LiteralPath $t -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($t.Length + 1); [pscustomobject]@{ name = $rel; template = $_.FullName; file = (Join-Path $script:Root $rel) } })
}
function Copy-MissingTemplates {
    $n = 0
    foreach ($x in Get-TemplateFiles) {
        if (Test-Path -LiteralPath $x.file) { continue }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $x.file))
        [IO.File]::WriteAllBytes($x.file, [IO.File]::ReadAllBytes($x.template)); $n++
    }
    return $n
}
# A damaged file of your own stops the setup; it is never silently replaced by the template
function Read-Settings([string]$Name) {
    $p = Join-Path $script:Root $Name
    if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path (Join-Path $script:Root 'templates') $Name }
    return ([IO.File]::ReadAllText($p, $script:Utf8) | ConvertFrom-Json -ErrorAction Stop)
}
function Write-Settings($Value, [string]$Name) {
    $p = Join-Path $script:Root $Name; $tmp = "$p.tmp"
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $p))
    [IO.File]::WriteAllText($tmp, ($Value | ConvertTo-Json -Depth 30), $script:Utf8)
    if (Test-Path -LiteralPath $p) { [IO.File]::Replace($tmp, $p, "$p.bak") } else { [IO.File]::Move($tmp, $p) }
}
function Set-Field($Object, [string]$Name, $Value) { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }

# ---------------------------------------------------------------- AI tools
function Find-Command([string[]]$Names, [string[]]$Paths = @()) {
    foreach ($n in $Names) { $c = Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c) { return $c.Source } }
    foreach ($p in $Paths) { if (Test-File $p) { return $p } }
    return ''
}
function Find-Tools {
    $codex = Find-Command @('codex.exe', 'codex.cmd')
    if (-not $codex -and (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
        $pkg = Get-AppxPackage -Name OpenAI.Codex -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
        if ($pkg) { $codex = Find-Command @() @((Join-Path $pkg.InstallLocation 'app\resources\codex.exe')) }
    }
    return @{ claude = (Find-Command @('claude.exe', 'claude.cmd') @((Join-Path $env:USERPROFILE '.local\bin\claude.exe'))); codex = $codex; gemini = (Find-Command @('gemini.cmd', 'gemini.exe')) }
}
# Every role keeps the order of its template chain; tools you did not choose are removed, chosen ones that are missing are added at the end.
# With one tool only, two different models keep writer and reviewer apart.
function Set-RoleChains($Settings, $Staff, [hashtable]$Models, [string[]]$Order) {
    $new = {
        param($Old)
        $tools = @(); foreach ($g in @($Old)) { if ($g -and $Order -contains $g.arac -and $tools -notcontains $g.arac) { $tools += [string]$g.arac } }
        foreach ($t in $Order) { if ($tools -notcontains $t) { $tools += $t } }
        foreach ($t in $tools) {
            $had = @(@($Old) | Where-Object { $_ -and $_.arac -eq $t -and $Models[$t] -contains $_.model } | ForEach-Object { [string]$_.model })
            foreach ($m in @($had + $Models[$t] | Select-Object -Unique)) {
                $g = [ordered]@{ arac = $t; model = $m }; if ($t -eq 'codex') { $g.efor = 'high' }; [pscustomobject]$g
            }
        }
    }
    if ($Settings.roller) { foreach ($p in @($Settings.roller.PSObject.Properties)) { $Settings.roller.($p.Name) = @(& $new $p.Value) } }
    foreach ($u in @($Staff.uyeler)) { if ($u.PSObject.Properties['araclar']) { $u.araclar = @(& $new $u.araclar) } }
    # The panel offers only models of the catalogue
    if ($Settings.model_katalogu) {
        foreach ($t in $Order) {
            $l = @(); if ($Settings.model_katalogu.PSObject.Properties[$t]) { $l = @($Settings.model_katalogu.$t | Where-Object { $_ }) }
            foreach ($m in $Models[$t]) { if (-not @($l | Where-Object { [string]$_.model -eq $m }).Count) { $l += [pscustomobject][ordered]@{ model = $m; ad = $m; not = 'chosen during setup' } } }
            Set-Field $Settings.model_katalogu $t @($l)
        }
    }
}

# ---------------------------------------------------------------- machines (optional)
function Get-HostMachine {
    $os = 'Windows'; $about = ''
    try {
        $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $c = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $os = [string]$o.Caption; $about = '{0}; {1:N0} GB RAM' -f ([string]$c.Name).Trim(), ($o.TotalVisibleMemorySize / 1MB)
    } catch { }
    return [pscustomobject][ordered]@{ ad = 'HOST'; ip = '127.0.0.1'; isletim = $os; vmx = ''; yonetim = ''; aciklama = $about }
}
function Read-Machine([string[]]$Taken) {
    $name = Read-Answer 'Machine name' '' { param($s) $s -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,40}$' -and $Taken -notcontains $s }.GetNewClosure()
    $ip = Read-Answer 'IP address' '' { param($s) $x = $null; [Net.IPAddress]::TryParse($s, [ref]$x) } -AllowEmpty
    $os = Read-Answer 'Operating system' 'Windows Server'
    $vmx = Read-Answer 'VMware .vmx file (empty for a physical machine)' '' { param($s) (Test-File $s) -and $s -like '*.vmx' } -AllowEmpty
    $about = Read-Answer 'What runs there' '' $null -AllowEmpty
    return [pscustomobject][ordered]@{ ad = $name; ip = $ip; isletim = $os; vmx = $vmx; yonetim = ''; aciklama = $about }
}

# The branch that is checked out: jobs start from it and Merge goes back to it
function Get-CurrentBranch([string]$Dir) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $b = [string](& git.exe -C $Dir symbolic-ref --quiet --short HEAD 2>$null); if ($LASTEXITCODE -eq 0) { return $b.Trim() }; return '' } finally { $ErrorActionPreference = $old }
}

# ---------------------------------------------------------------- the wizard
function Start-Setup {
    $ErrorActionPreference = 'Stop'
    if ($env:OS -ne 'Windows_NT') { throw 'AI Office runs on Windows.' }
    Write-Host 'AI Office setup'; Write-Host 'Nothing is downloaded. Press Enter to accept the value in brackets.'; Write-Host ''
    if (-not (Find-Command @('git.exe'))) { throw 'Git was not found. Install Git for Windows (https://git-scm.com/download/win) and open a new terminal.' }
    if (Test-Path -LiteralPath (Join-Path $script:Root 'ayarlar.json')) {
        if (-not (Read-YesNo 'Settings already exist. Change them? (a .bak copy is kept)')) { Write-Host 'Nothing was changed.'; return }
    }
    $a = Read-Settings 'ayarlar.json'; $k = Read-Settings 'kadro.json'; $projects = Read-Settings 'projeler.json'

    $lang = (Read-Answer 'Language of the panel and the reports: en or tr' ([string]$a.language) { param($s) $s -match '^(en|tr)$' }).ToLowerInvariant()
    Set-Field $a 'language' $lang

    $found = Find-Tools
    foreach ($t in $script:Tools) { if ($found[$t]) { Write-Host ('  {0,-7} {1}' -f $t, $found[$t]) } else { Write-Host ('  {0,-7} not found' -f $t) } }
    Write-Host '  Install and sign in: Claude Code https://code.claude.com/docs/en/setup | Codex https://learn.chatgpt.com/docs/codex/cli | Gemini CLI (needs a paid API key or a Code Assist licence) https://geminicli.com/'
    $def = @($script:Tools | Where-Object { $found[$_] }) -join ','; if (-not $def) { $def = 'claude' }
    $chosen = @((Read-Answer 'AI tools to use, separated by commas' $def {
        param($s) $x = @($s.ToLowerInvariant().Split(',') | ForEach-Object { $_.Trim() }); @($x | Where-Object { @('claude', 'codex', 'gemini') -notcontains $_ }).Count -eq 0
    }).ToLowerInvariant().Split(',') | ForEach-Object { $_.Trim() } | Select-Object -Unique)

    $defaults = @{ claude = 'opus,sonnet'; codex = 'gpt-6.2-sol,gpt-6.3-astra'; gemini = 'gemini-2.5-pro,gemini-2.5-flash' }
    $models = @{}
    foreach ($t in $chosen) {
        $exe = [string]$found[$t]; if ($a.PSObject.Properties[$t] -and (Test-File $a.$t.exe)) { $exe = [string]$a.$t.exe }
        $exe = Read-Answer "Full path of $t (.exe, .cmd or .bat)" $exe { param($s) (Test-File $s) -and @('.exe', '.cmd', '.bat') -contains [IO.Path]::GetExtension($s).ToLowerInvariant() }
        if (-not $a.PSObject.Properties[$t]) { Set-Field $a $t ([pscustomobject]@{ exe = '' }) }
        Set-Field $a.$t 'exe' $exe
        $m = Read-Answer "Two or more $t models your account can use: first choice, then reviewer / reserve" $defaults[$t] {
            param($s) $x = @($s.Split(',') | ForEach-Object { $_.Trim() }); @($x | Where-Object { $_ -notmatch '^[A-Za-z0-9][A-Za-z0-9._:/-]*$' }).Count -eq 0 -and @($x | Select-Object -Unique).Count -ge 2 }
        $models[$t] = @($m.Split(',') | ForEach-Object { $_.Trim() } | Select-Object -Unique)
    }
    Set-RoleChains $a $k $models $chosen
    Write-Host ''; Write-Host 'Small jobs can be done by one agent alone, the Outsource Consultant. It is faster, but it runs commands without asking and without a review.'
    $a.danisman.etkin = Read-YesNo 'Use the Outsource Consultant for small jobs?' ([bool]$a.danisman.etkin)
    if ($a.danisman.etkin -and $chosen.Count -gt 1 -and $a.roller.PSObject.Properties['danisman']) {
        $list = $chosen
        $c = (Read-Answer "Which tool should the Outsource Consultant use (small jobs done alone in the terminal): $($chosen -join ', ')" $chosen[0] { param($s) $list -contains $s.Trim().ToLowerInvariant() }.GetNewClosure()).Trim().ToLowerInvariant()
        $z = @($a.roller.danisman); $a.roller.danisman = @(@($z | Where-Object { $_.arac -eq $c }) + @($z | Where-Object { $_.arac -ne $c }))
    }

    Write-Host ''; Write-Host 'The System Administrator and the Network Engineer install and configure things and run commands without asking.'
    Write-Host 'They stay switched off until you name a machine they may work on. Add only machines you own.'
    $other = @($a.altyapi.makineler | Where-Object { $_ -and $_.ad -ne 'HOST' }); $had = @($a.altyapi.makineler | Where-Object { $_ -and $_.ad -eq 'HOST' }).Count -gt 0
    if (Read-YesNo 'May they work on this computer?' $had) { $a.altyapi.makineler = @(Get-HostMachine) + $other } else { $a.altyapi.makineler = $other }
    if (Read-YesNo 'Do you want to add a server or a virtual machine?') {
        $a.altyapi.vmrun = Read-Answer 'VMware vmrun.exe' (Find-Command @('vmrun.exe') @("${env:ProgramFiles(x86)}\VMware\VMware Workstation\vmrun.exe", "${env:ProgramFiles(x86)}\VMware\VMware Player\vmrun.exe", "$env:ProgramFiles\VMware\VMware Workstation\vmrun.exe")) { param($s) Test-File $s } -AllowEmpty
        do { $a.altyapi.makineler = @($a.altyapi.makineler) + @(Read-Machine @($a.altyapi.makineler | ForEach-Object { $_.ad })) } while (Read-YesNo 'Another machine?')
    }

    $a.bildirim.masaustu = Read-YesNo 'Desktop notifications?' ([bool]$a.bildirim.masaustu)
    if (Read-YesNo 'Notifications on your phone with the free ntfy app?' ([bool]$a.bildirim.telefon.ntfy_konu)) {
        $topic = [string]$a.bildirim.telefon.ntfy_konu; if (-not $topic) { $topic = 'ai-office-' + [guid]::NewGuid().ToString('N') }
        $a.bildirim.telefon.ntfy_konu = Read-Answer 'ntfy topic (keep the random one: whoever knows it can read the messages)' $topic { param($s) $s -match '^[A-Za-z0-9_-]{8,128}$' }
        Write-Host "  In the ntfy app, subscribe to this topic on $($a.bildirim.telefon.ntfy_sunucu): $($a.bildirim.telefon.ntfy_konu)"
    } else { $a.bildirim.telefon.ntfy_konu = '' }
    $a.dongu.calisma_saatleri = Read-Answer 'Working hours of the team (HH:mm-HH:mm, may pass midnight)' ([string]$a.dongu.calisma_saatleri) {
        param($s) $s -match '^([01]\d|2[0-3]):[0-5]\d-(([01]\d|2[0-3]):[0-5]\d|24:00)$' -and $s.Split('-')[0] -ne $s.Split('-')[1] }

    if (Read-YesNo 'Add a first project now (an existing Git repository with at least one commit)?') {
        $dir = Read-Answer 'Project folder' '' {
            param($s) if (-not (Test-Path -LiteralPath $s -PathType Container -ErrorAction SilentlyContinue)) { return $false }
            $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { $null = & git.exe -C $s rev-parse --show-toplevel 2>&1; return ($LASTEXITCODE -eq 0) } finally { $ErrorActionPreference = $old } }
        $dir = (Resolve-Path -LiteralPath $dir).Path
        if (-not @($projects.projeler | Where-Object { $_ -and $_.klasor -ieq $dir }).Count) {
            $projects.projeler = @($projects.projeler | Where-Object { $_ }) + @([pscustomobject][ordered]@{ ad = (Read-Answer 'Project name' (Split-Path $dir -Leaf)); klasor = $dir; temel_dal = (Get-CurrentBranch $dir)
                dogrulama = @(@(Read-Answer 'Command that runs its tests, for example npm test. The Merge button needs it' '' $null -AllowEmpty) | Where-Object { $_ }) })
        }
    }

    # ---- write
    Write-Settings $a 'ayarlar.json'; Write-Settings $k 'kadro.json'; Write-Settings $projects 'projeler.json'
    foreach ($d in @('gorevler', 'durum', 'gunluk', 'raporlar', 'calisma', 'programlar')) { [void][IO.Directory]::CreateDirectory((Join-Path $script:Root $d)) }
    foreach ($f in @((Read-Settings 'katlar.json').katlar | Where-Object { $_.id -ne 'ana' -and $_.tur -eq 'ekip' })) {
        $rel = [string]$f.kok; $fa = Read-Settings (Join-Path $rel 'ayarlar.json'); $fk = Read-Settings (Join-Path $rel 'kadro.json')
        Set-Field $fa 'language' $lang; Set-RoleChains $fa $fk $models $chosen
        Write-Settings $fa (Join-Path $rel 'ayarlar.json'); Write-Settings $fk (Join-Path $rel 'kadro.json')
        foreach ($d in @('gorevler', 'durum', 'gunluk', 'raporlar', 'calisma')) { [void][IO.Directory]::CreateDirectory((Join-Path (Join-Path $script:Root $rel) $d)) }
        $stop = Join-Path (Join-Path $script:Root $rel) 'DURDUR'
        if (-not (Test-Path -LiteralPath $stop)) { [IO.File]::WriteAllText($stop, "Ofis kapatıldı (setup). Open the floor from the building view of the panel.`n", $script:Utf8) }
    }
    [void](Copy-MissingTemplates)
    Write-Host ''; Write-Host 'Your settings are saved. They are ignored by Git; the templates did not change.'

    if (Read-YesNo 'Put a shortcut to the office panel on the desktop?' $true) {
        try { & (Join-Path $script:Root 'ofis\kisayol-olustur.ps1') } catch { Write-Warning "The shortcut could not be created: $($_.Exception.Message)" }
    }
    if (Read-YesNo 'Start the team automatically a few minutes after you sign in to Windows?') {
        try { & (Join-Path $script:Root 'kur.ps1') } catch { Write-Warning "The automatic start could not be set up: $($_.Exception.Message)" }
    }
    Write-Host ''; Write-Host 'Next steps. In every new window first run: Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force'
    Write-Host '  .\ofis\ofis.ps1 -Ac          opens the panel (keep the window open)'
    Write-Host '  .\baslat.ps1 -Konsol         starts the team in a second window (Ctrl+C stops it)'
    Write-Host '  .\is-ver.ps1 -Baslik "First job" -Aciklama "What you want" -Ipucu <project folder>'
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($TemplatesOnly) { Write-Host "Settings files created from templates: $(Copy-MissingTemplates)" } else { Start-Setup }
}
