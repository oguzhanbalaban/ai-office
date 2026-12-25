<#
claude-share.ps1 - How much of the Claude account the office may use. ortak.ps1 (engine) and ofis\ofis.ps1 (panel) dot-source it.

The real percentages decide, not a fixed number of calls a day. Every Claude call writes them to
durum\arac-haklari.json (used share and opening time of the 5-hour window and of the week).
  5-hour window : ayarlar.json > claude.min_kalan_yuzde percent (30) of every window stay for the owner.
  week          : the same share of the time that is left in the week, so the owner is never locked out for days: 30 % at the start of
                  the week, 15 % in the middle, almost nothing on the last evening.
A window whose opening time has passed counts as unused. Without a reading nothing is known: then the daily number of calls
(gunluk_sinir.claude) applies as before.
Top level: only $script: definitions.
#>
# -> $null (unknown) or @{ blocked; opens; left; leftWeek; reserve }
$script:ClaudeShare = {
    param($Rights, $Settings, [datetime]$Now)
    $c = $null; if ($Rights) { $c = $Rights.claude }
    if (-not $c -or (-not $c.bes_saat -and -not $c.haftalik)) { return $null }
    $reserve = 30.0
    if ($Settings -and $Settings.claude -and $null -ne $Settings.claude.min_kalan_yuzde) { $reserve = [Math]::Max(0.0, [Math]::Min(95.0, [double]$Settings.claude.min_kalan_yuzde)) }
    $read = {
        param($W)
        if (-not $W -or $null -eq $W.yuzde -or -not $W.sifirlanma) { return $null }
        $end = [datetime]::MinValue
        if ($W.sifirlanma -is [datetime]) { $end = $W.sifirlanma } elseif (-not [datetime]::TryParse([string]$W.sifirlanma, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$end)) { return $null }
        if ($end -le $Now) { return @{ left = 100.0; end = $end } }
        return @{ left = [Math]::Max(0.0, [Math]::Min(100.0, 100.0 - [double]$W.yuzde)); end = $end }
    }
    $h = & $read $c.bes_saat; $w = & $read $c.haftalik
    if (-not $h -and -not $w) { return $null }
    $opens = $null
    if ($h -and $h.end -gt $Now -and $h.left -le $reserve) { $opens = $h.end.AddMinutes(2) }
    if ($w -and $w.end -gt $Now) {
        $days = 7.0; $rest = [Math]::Min(1.0, ($w.end - $Now).TotalDays / $days)
        if ($w.left -le $reserve * $rest) {
            # The kept share shrinks with the week: this is when what is left is allowed again
            $t = $w.end; if ($reserve -gt 0) { $t = $w.end.AddDays(-$days * $w.left / $reserve) }
            $t = $t.AddMinutes(2); if (-not $opens -or $t -gt $opens) { $opens = $t }
        }
    }
    return [pscustomobject]@{ blocked = [bool]$opens; opens = $opens; left = $(if ($h) { [int][Math]::Round($h.left) } else { $null }); leftWeek = $(if ($w) { [int][Math]::Round($w.left) } else { $null }); reserve = [int]$reserve }
}
# The newest reading: all floors use the same account, so a floor may know less than the main floor
$script:NewestRights = {
    param([string[]]$Files)
    $best = $null; $time = [datetime]::MinValue
    foreach ($f in @($Files | Where-Object { $_ } | Select-Object -Unique)) {
        if (-not [IO.File]::Exists($f)) { continue }
        $j = $null; try { $j = Json-Oku $f } catch { $j = $null }
        $t = [datetime]::MinValue
        if ($j -and $j.claude -and [datetime]::TryParse([string]$j.claude.guncelleme, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$t) -and $t -gt $time) { $best = $j; $time = $t }
    }
    return $best
}
# The text belongs to the limit texts of ortak.ps1 (SinirHataDeseni: "kullanım hakkı az"): the job waits and keeps its attempts
$script:ClaudeShareText = {
    param($Share, [datetime]$Now)
    $when = $Share.opens.ToString('HH:mm'); if ($Share.opens.Date -ne $Now.Date) { $when = $Share.opens.ToString('dd.MM HH:mm') }
    return "Claude kullanım hakkı az (5 saatlik pencerede kalan %$($Share.left), haftalık %$($Share.leftWeek); %$($Share.reserve) sahibe ayrılır; $when'e kadar)"
}
