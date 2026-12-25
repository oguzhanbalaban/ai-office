<#
office-text.ps1 - E01b · TR/EN metin servisi (İngilizce geçiş programı). ortak.ps1 (motor) ve ofis\ofis.ps1 (panel) dot-source eder.
Üst düzeyde yalnız fonksiyon ve $script: tanımı vardır; dosya okuma / yazma yalnız fonksiyonlar çağrılınca olur. Windows PowerShell 5.1.

  Katalog    : lang\en.json ve lang\tr.json (kod kökünde; düz "anahtar": "metin" nesnesi, UTF-8). İç içe nesne ve boş metin yok
               sayılır. Hata fırlatılmaz.
  Kurtarma   : (ADR-05, düzeltme #0171) Dosya YOKSA o dil boş ve geçersizdir (son geçerli kopya silinir; belgelenmiş EN varsayılanı).
               Dosya VAR ama bozuksa (JSON değil, nesne değil, geçersiz UTF-8, boş) ya da o an okunamıyorsa, aynı kökte bu süreçte son
               doğrulanmış kopyası (önbellekteki lastValid) varsa o kullanılır ve dil geçerli sayılır; yoksa boş ve geçersizdir.
               Son geçerli kopya $script:OfficeTextCache içindedir: önbellek $null yapılınca (soğuk başlangıç) o da gider.
  Etkin dil  : katın ayarlar.json > language ("en" | "tr"; boşluk kırpılır, harf küçültme kültürden bağımsız). Anahtar yoksa, değer
               geçersizse ya da ayar / seçili katalog yok veya (son geçerli kopyası olmadan) bozuksa "en". Alt kat ana katın dilini
               miras almaz.
  Geri düşme : seçili dil -> en -> tr -> gömülü küçük EN hata kataloğu ($script:OfficeTextBuiltIn; lang\en.json'daki metinlerin
               birebir aynısı, yalnız hata / çekirdek anahtarlar) -> anahtarın kendisi. Gömülü katalog /api/lang gövdesine girmez.
  Eksik sayaç: (ADR-05, düzeltme #0174) Get-OfficeText anahtarı hiçbir katalogda ve gömülü katalogda bulamayıp anahtarın kendisini
               döndürdüğünde $script:OfficeTextMissCount[<dil>] her çağrıda 1 artar (aynı anahtar tekrar ederse yine sayılır). <dil>,
               katalogun etkin dilidir ('en' | 'tr'; seçili katalog geçersizse 'en'). Geri düşmeyle ya da gömülü katalogdan çözülen
               anahtar, boş anahtar ve iç hata yolu sayılmaz. Maskelidir: yalnız iki sayı tutulur; anahtar adı, yol, kat bilgisi
               tutulmaz. Yalnız süreç içinden okunur (dosyayı dot-source eden betik $script:OfficeTextMissCount okur); diske yazılmaz,
               /api/lang gövdesine ve arayüze girmez; süreç başlayınca ya da dosya yeniden yüklenince sıfırlanır. Sayma hata
               fırlatmaz ve dönen metni değiştirmez.
  Yer tutucu : {ad} (ASCII harf, rakam, _). -Values içinde değeri olan (null olmayan) yer tutucu o değerle değişir; değeri verilmeyen
               olduğu gibi {AD} kalır; fazladan verilen değerler yok sayılır.
  Önbellek   : katalog, iki dosyanın LastWriteTimeUtc + Length damgasıyla tutulur; biri değişince yeniden okunur. Sürüm (version) iki
               dosyanın baytlarının SHA256 özetinin ilk 12 onaltılık hanesidir; katalog değişince değişir, eski içerik sunulmaz.
  Kayıt      : Set-OfficeLanguage yalnız üst düzey "language" anahtarını metin üzerinde değiştirir ya da ekler (diğer alanlar, biçim ve BOM
               korunur), sonucu doğrular; yazıcıları model / kadro yazıcılarıyla ortak kilitle (Manifest-Kilit-Al; modül yüklü değilse
               yerel yedek mutex) sıralar. İçerik karşılaştırmasından sonra Metin-Yaz ile atomik yazar.
               Hatalar panel sözleşmesiyle (HTTP:<kod>:<katalog metni>) fırlatılır; iletide yol ya da kat adı yoktur.
#>
$script:OfficeTextRoot = $PSScriptRoot
$script:OfficeTextCache = $null
$script:OfficeTextStrictUtf8 = New-Object Text.UTF8Encoding $false, $true
# ADR-05 maskeli eksik anahtar sayacı (iç üye; yalnız dil başına sayı)
$script:OfficeTextMissCount = @{ en = 0; tr = 0 }
# ADR-05 gömülü EN hata kataloğu: bütün kataloglar bozukken (soğuk başlangıç) hata ve çekirdek metinler okunur kalsın. Anahtar araması
# ordinal; metinler lang\en.json ile birebir aynıdır (ET-E01b-N denetler). Yeni anahtar açılmaz.
$script:OfficeTextBuiltIn = & {
    $d = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $d['agent.outputLanguage'] = '# OUTPUT LANGUAGE' + "`n`n" + 'The office language of this floor is English. Write the free-text prose of your answer (explanations, summaries, reports, questions to the user) in English. Do not translate or change the protocol: lines that start with a fixed upper-case label such as KARAR:, KAPSAM:, ATAMA:, PUAN:, PUAN_GEREKCE:, IS:, YARDIM:, EK_INCELEME:, QA_TESTI:, SORUMLU:, KONTROL: or AŞAMA:, their values (for example PLAN_HAZIR, ONAY, DUZELT, GEÇTİ, KALDI), the yardim block and the section headings the instructions require stay exactly as the instructions give them, in Turkish.'
    $d['language.invalid'] = 'Invalid language. Choose en or tr.'
    $d['language.label'] = 'Language'
    $d['language.saveError'] = 'The language could not be saved; the settings file was left unchanged.'
    $d['language.saved'] = 'Language saved: {LANGUAGE}.'
    $d['language.unauthorized'] = 'You are not allowed to change the language of this floor.'
    , $d
}

# Katın etkin dili: 'en' ya da 'tr'. -SettingsPath verilmezse etkin katın ($script:Kok) ayarlar.json dosyası okunur.
function Get-OfficeLanguage {
    param([string]$SettingsPath = '')
    try {
        if (-not $SettingsPath) {
            $root = [string]$script:Kok
            if (-not $root) { return 'en' }
            $SettingsPath = Join-Path $root 'ayarlar.json'
        }
        $fi = New-Object IO.FileInfo $SettingsPath
        if (-not $fi.Exists) { return 'en' }
        $bytes = $null
        try { $bytes = [IO.File]::ReadAllBytes($fi.FullName) } catch { return 'en' }
        $language = 'en'
        try {
            $offset = 0
            if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $offset = 3 }
            $settings = $script:OfficeTextStrictUtf8.GetString($bytes, $offset, $bytes.Length - $offset) | ConvertFrom-Json
            if ($settings -is [Management.Automation.PSCustomObject]) {
                $p = $settings.PSObject.Properties['language']
                if ($p -and $p.Value -is [string]) {
                    $v = $p.Value.Trim().ToLowerInvariant()
                    if ($v -ceq 'en' -or $v -ceq 'tr') { $language = $v }
                }
            }
        } catch { $language = 'en' }
        return (Get-OfficeTextCatalog -Language $language).language
    } catch { return 'en' }
}

# Katalog: { language; version; texts }. texts, istenen dil için geri düşme uygulanmış anahtar -> metin haritasıdır (anahtar sırası ordinal).
# -Language geçerli değilse (boş, 'de'...) etkin dil kullanılır. /api/lang yanıtının gövdesi budur.
function Get-OfficeTextCatalog {
    param([string]$Language = '')
    $lang = ([string]$Language).Trim().ToLowerInvariant()
    if ($lang -cne 'en' -and $lang -cne 'tr') { $lang = Get-OfficeLanguage }
    $catalog = $null
    try {
        $root = [string]$script:OfficeTextRoot
        $paths = [ordered]@{ en = (Join-Path $root 'lang\en.json'); tr = (Join-Path $root 'lang\tr.json') }
        $parts = @($root)
        foreach ($d in @($paths.Keys)) {
            $fi = New-Object IO.FileInfo $paths[$d]
            if ($fi.Exists) { $parts += ('{0}:{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length) } else { $parts += '-' }
        }
        $stamp = $parts -join '|'
        if ($script:OfficeTextCache -and $script:OfficeTextCache.stamp -ceq $stamp) { $catalog = $script:OfficeTextCache }
        else {
            $raw = @{}; $valid = @{}; $complete = $true
            # ADR-05: aynı kökün önceki önbelleğindeki son doğrulanmış kopyalar (soğuk başlangıçta ya da kök değişince yok)
            $prevValid = $null
            if ($script:OfficeTextCache -and [string]$script:OfficeTextCache.root -ceq $root -and $null -ne $script:OfficeTextCache.lastValid) { $prevValid = $script:OfficeTextCache.lastValid }
            $lastValid = @{ en = $null; tr = $null }
            $hashInput = New-Object IO.MemoryStream
            foreach ($d in @($paths.Keys)) {
                $valid[$d] = $false
                $dict = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
                $bytes = [byte[]]@()
                $exists = [IO.File]::Exists($paths[$d])
                if ($exists) {
                    try { $bytes = [IO.File]::ReadAllBytes($paths[$d]) } catch { $complete = $false; $bytes = [byte[]]@() }
                }
                $hashInput.Write($bytes, 0, $bytes.Length); $hashInput.WriteByte(0)
                try {
                    $offset = 0
                    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $offset = 3 }
                    if ($bytes.Length - $offset -gt 0) {
                        $j = $script:OfficeTextStrictUtf8.GetString($bytes, $offset, $bytes.Length - $offset) | ConvertFrom-Json
                        if ($j -is [Management.Automation.PSCustomObject]) {
                            foreach ($p in $j.PSObject.Properties) { if ($p.Value -is [string] -and $p.Value.Trim()) { $dict[$p.Name] = [string]$p.Value } }
                            $valid[$d] = $true
                        }
                    }
                } catch { $dict.Clear() }
                if ($valid[$d]) { $lastValid[$d] = $dict }
                elseif ($exists -and $null -ne $prevValid -and $null -ne $prevValid[$d]) {
                    # Var ama bozuk / okunamadı: son doğrulanmış kopya sunulur, dil geçerli kalır (dosya yoksa bu dala girilmez)
                    $dict = $prevValid[$d]; $valid[$d] = $true; $lastValid[$d] = $dict
                }
                $raw[$d] = $dict
            }
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $digest = $sha.ComputeHash($hashInput.ToArray()) } finally { $sha.Dispose(); $hashInput.Dispose() }
            $version = (-join ($digest | ForEach-Object { $_.ToString('x2') })).Substring(0, 12)
            $keys = New-Object 'Collections.Generic.SortedSet[string]' ([StringComparer]::Ordinal)
            foreach ($d in @($raw.Keys)) { foreach ($k in $raw[$d].Keys) { [void]$keys.Add($k) } }
            $merged = @{}
            foreach ($sel in @('en', 'tr')) {
                $m = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
                foreach ($k in $keys) {
                    foreach ($d in @($sel, 'en', 'tr')) { if ($raw[$d].ContainsKey($k)) { $m[$k] = $raw[$d][$k]; break } }
                }
                $merged[$sel] = $m
            }
            $catalog = [pscustomobject]@{ stamp = $stamp; version = $version; merged = $merged; valid = $valid; root = $root; lastValid = $lastValid }
            # Okuma yarıda kaldıysa (dosya o an kilitli) önbelleğe alma: bir sonraki çağrı yeniden dener
            if ($complete) { $script:OfficeTextCache = $catalog }
        }
    } catch { $catalog = $null }
    if (-not $catalog) {
        return [ordered]@{ language = 'en'; version = ''; texts = (New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)) }
    }
    if (-not $catalog.valid[$lang]) { $lang = 'en' }
    return [ordered]@{ language = $lang; version = [string]$catalog.version; texts = $catalog.merged[$lang] }
}

# Anahtarın metni: seçili dil (-Language ya da etkin dil) -> en -> tr -> gömülü EN hata kataloğu -> anahtarın kendisi. Hata fırlatmaz.
function Get-OfficeText {
    param([string]$Key = '', [hashtable]$Values = $null, [string]$Language = '')
    try {
        if (-not $Key) { return '' }
        $cat = Get-OfficeTextCatalog -Language $Language
        $texts = $cat.texts
        if ($texts.Contains($Key)) { $text = [string]$texts[$Key] }
        elseif ($null -ne $script:OfficeTextBuiltIn -and $script:OfficeTextBuiltIn.ContainsKey($Key)) { $text = [string]$script:OfficeTextBuiltIn[$Key] }
        else {
            # ADR-05 eksik sayaç: gerçek eksik; yalnız dil başına sayı artar, anahtar saklanmaz. Sayaç bozuksa onarılır, hata yutulur.
            try {
                $missLang = 'en'
                if ([string]$cat.language -ceq 'tr') { $missLang = 'tr' }
                if (-not ($script:OfficeTextMissCount -is [hashtable])) { $script:OfficeTextMissCount = @{ en = 0; tr = 0 } }
                $missN = [long]0
                if (-not [long]::TryParse([string]$script:OfficeTextMissCount[$missLang], [ref]$missN) -or $missN -lt 0) { $missN = [long]0 }
                $script:OfficeTextMissCount[$missLang] = $missN + 1
            } catch { }
            return $Key
        }
        if ($null -ne $Values -and $Values.Count -gt 0) {
            $given = $Values
            $evaluator = [Text.RegularExpressions.MatchEvaluator]{
                param($m)
                $name = $m.Groups[1].Value
                if ($given.ContainsKey($name) -and $null -ne $given[$name]) { return [string]$given[$name] }
                return $m.Value
            }.GetNewClosure()
            $text = [regex]::Replace($text, '\{([A-Za-z_][A-Za-z0-9_]*)\}', $evaluator)
        }
        return $text
    } catch { return $Key }
}

# Katın dilini kaydeder; kaydedilen dili ('en' | 'tr') döner. Geçersiz değer: HTTP:400; dosya yok / bozuk / yazılamadı: HTTP:409.
# -SettingsPath verilmezse etkin katın ($script:Kok) ayarlar.json dosyası.
function Set-OfficeLanguage {
    param($Language, [string]$SettingsPath = '')
    $lang = ''
    if ($Language -is [string]) { $lang = $Language.Trim().ToLowerInvariant() }
    if ($lang -cne 'en' -and $lang -cne 'tr') { throw ('HTTP:400:' + (Get-OfficeText -Key 'language.invalid')) }
    $saveError = 'HTTP:409:' + (Get-OfficeText -Key 'language.saveError')
    if (-not $SettingsPath) {
        if (-not [string]$script:Kok) { throw $saveError }
        $SettingsPath = Join-Path ([string]$script:Kok) 'ayarlar.json'
    }
    # Aynı ayara yazan süreçler bütün oku/doğrula/değiştir adımı boyunca tek yazıcıdır. Panel ve motor ajan-manifesti.ps1'i yüklediği
    # için yalnız ortak model / kadro kilidi (Manifest-Kilit-Al) alınır; paralel bir dil kilidi açılmaz. Yerel mutex yalnız o modül
    # yüklü değilken (tek başına kullanım) yedek olarak kullanılır; kimliği yolun SHA256'sıdır, kat kimliği / yolu adına taşınmaz.
    $mutex = $null; $locked = $false; $manifestMutex = $null
    try {
        if (Get-Command Manifest-Kilit-Al -CommandType Function -ErrorAction SilentlyContinue) {
            $manifestDir = Manifest-Klasoru (Split-Path -Parent $SettingsPath)
            $manifestMutex = Manifest-Kilit-Al $manifestDir 5000
            Manifest-Islem-Kurtar $manifestDir
        } else {
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $pathHash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($SettingsPath).ToLowerInvariant())) }
            finally { $sha.Dispose() }
            $mutex = New-Object Threading.Mutex $false, ('Local\OfficeLanguage_' + [BitConverter]::ToString($pathHash).Replace('-', ''))
            try { $locked = $mutex.WaitOne(5000) } catch [Threading.AbandonedMutexException] { $locked = $true }
            if (-not $locked) { throw $saveError }
        }
    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        if (-not [IO.File]::Exists($SettingsPath)) { throw $saveError }
        $before = $null
        try { $before = [IO.File]::ReadAllBytes($SettingsPath) } catch { Start-Sleep -Milliseconds 60; continue }
        $bom = ($before.Length -ge 3 -and $before[0] -eq 0xEF -and $before[1] -eq 0xBB -and $before[2] -eq 0xBF)
        $offset = 0; if ($bom) { $offset = 3 }
        $text = ''; $old = $null
        try {
            $text = $script:OfficeTextStrictUtf8.GetString($before, $offset, $before.Length - $offset)
            $old = $text | ConvertFrom-Json
        } catch { $old = $null }
        if (-not ($old -is [Management.Automation.PSCustomObject])) { throw $saveError }
        # Üst düzey "language" anahtarını metin üzerinde bul: dize içleri atlanır; derinlik 1'de, ardından ':' gelen dize bir anahtardır
        $open = -1
        for ($i = 0; $i -lt $text.Length; $i++) {
            if (-not [char]::IsWhiteSpace($text[$i])) { if ($text[$i] -eq [char]'{') { $open = $i }; break }
        }
        if ($open -lt 0) { throw $saveError }
        $depth = 0; $i = $open; $valueStart = -1; $valueEnd = -1
        while ($i -lt $text.Length) {
            $ch = $text[$i]
            if ($ch -eq [char]'"') {
                $j = $i + 1
                while ($j -lt $text.Length -and $text[$j] -ne [char]'"') { if ($text[$j] -eq [char]'\') { $j++ }; $j++ }
                if ($depth -eq 1) {
                    $k = $j + 1
                    while ($k -lt $text.Length -and [char]::IsWhiteSpace($text[$k])) { $k++ }
                    if ($k -lt $text.Length -and $text[$k] -eq [char]':' -and [string]::Equals($text.Substring($i + 1, $j - $i - 1), 'language', [StringComparison]::Ordinal)) {
                        $v = $k + 1
                        while ($v -lt $text.Length -and [char]::IsWhiteSpace($text[$v])) { $v++ }
                        if ($v -ge $text.Length -or $text[$v] -eq [char]'{' -or $text[$v] -eq [char]'[') { throw $saveError }
                        if ($text[$v] -eq [char]'"') {
                            $e = $v + 1
                            while ($e -lt $text.Length -and $text[$e] -ne [char]'"') { if ($text[$e] -eq [char]'\') { $e++ }; $e++ }
                            $e++
                        } else {
                            $e = $v
                            while ($e -lt $text.Length -and ',}]'.IndexOf($text[$e]) -lt 0 -and -not [char]::IsWhiteSpace($text[$e])) { $e++ }
                        }
                        $valueStart = $v; $valueEnd = $e
                        break
                    }
                }
                $i = $j + 1
                continue
            }
            if ($ch -eq [char]'{' -or $ch -eq [char]'[') { $depth++ } elseif ($ch -eq [char]'}' -or $ch -eq [char]']') { $depth-- }
            $i++
        }
        $quoted = '"' + $lang + '"'
        if ($valueStart -ge 0) { $newText = $text.Substring(0, $valueStart) + $quoted + $text.Substring($valueEnd) }
        else {
            # Anahtar yok (eski şema): açılış süslüsünden hemen sonra, dosyanın kendi girintisiyle eklenir
            $f = $open + 1
            while ($f -lt $text.Length -and [char]::IsWhiteSpace($text[$f])) { $f++ }
            if ($f -lt $text.Length -and $text[$f] -eq [char]'}') { $newText = $text.Substring(0, $open + 1) + ' "language": ' + $quoted + ' ' + $text.Substring($f) }
            else {
                $gap = $text.Substring($open + 1, $f - $open - 1)
                $newText = $text.Substring(0, $open + 1) + $gap + '"language": ' + $quoted + ',' + $text.Substring($open + 1)
            }
        }
        # Doğrula: yeni metin geçerli JSON, language doğru, diğer bütün alanlar eskisiyle derinlemesine aynı
        $new = $null
        try { $new = $newText | ConvertFrom-Json } catch { $new = $null }
        if (-not ($new -is [Management.Automation.PSCustomObject]) -or -not ($new.language -is [string]) -or $new.language -cne $lang) { throw $saveError }
        $old.PSObject.Properties.Remove('language'); $new.PSObject.Properties.Remove('language')
        if (($old | ConvertTo-Json -Depth 64 -Compress) -cne ($new | ConvertTo-Json -Depth 64 -Compress)) { throw $saveError }
        # CAS: okuduğumuz içerik yazmadan hemen önce hâlâ aynı mı (motor ya da başka bir istek araya girdiyse yeniden dene)
        $now = $null
        try { $now = [IO.File]::ReadAllBytes($SettingsPath) } catch { Start-Sleep -Milliseconds 60; continue }
        if ([Convert]::ToBase64String($now) -cne [Convert]::ToBase64String($before)) { Start-Sleep -Milliseconds 60; continue }
        $out = $newText
        if ($bom) { $out = [string][char]0xFEFF + $newText }
        try {
            if (Get-Command Metin-Yaz -CommandType Function -ErrorAction SilentlyContinue) { Metin-Yaz $SettingsPath $out }
            else {
                $tmp = '{0}.{1}.{2}.tmp' -f $SettingsPath, $PID, [guid]::NewGuid().ToString('N').Substring(0, 8)
                try { [IO.File]::WriteAllText($tmp, $out, (New-Object Text.UTF8Encoding $false)); [IO.File]::Replace($tmp, $SettingsPath, "$SettingsPath.bak") }
                finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
            }
        } catch { throw $saveError }
        return $lang
    }
    throw $saveError
    } catch {
        # Kök neden yalnız istisna türüyle günlüğe düşer (ileti yol içerebilir); yanıt her durumda aynı 409'dur.
        if ([string]$_.Exception.Message -cne $saveError -and (Get-Command Gunluk -CommandType Function -ErrorAction SilentlyContinue)) {
            try { Gunluk ('Set-OfficeLanguage: ' + $_.Exception.GetType().FullName) 'UYARI' } catch { }
        }
        throw $saveError
    }
    finally {
        if ($manifestMutex) { Manifest-Kilit-Birak $manifestMutex }
        if ($mutex) { if ($locked) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
    }
}

# Fixed activity and card texts of the engine are Turkish in the code. Here they get the language of the floor: the Turkish catalogue
# (fixed.*) is the lookup, an unknown text stays as it is.
$script:FixedTextKeys = $null
$script:FixedText = {
    param([string]$S)
    if (-not $S) { return $S }
    if ($null -eq $script:FixedTextKeys) {
        $h = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
        $tr = (Get-OfficeTextCatalog -Language 'tr').texts
        foreach ($k in @($tr.Keys)) { if (([string]$k).StartsWith('fixed.', [StringComparison]::Ordinal)) { $h[[string]$tr[$k]] = [string]$k } }
        $script:FixedTextKeys = $h
    }
    $k = ''; if ($script:FixedTextKeys.TryGetValue($S, [ref]$k)) { return (Get-OfficeText -Key $k) }
    return $S
}
