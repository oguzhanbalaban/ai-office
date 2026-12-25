<#
ajan-manifesti.ps1 - Ajan manifesti servisi (isteğe bağlı; host\ bölümü bu depoda yoktur). Her ajanın tanımı ayrı bir dosyadır:
  <kat kökü>\ajanlar\<id>.json  (UTF-8, BOM'suz; şema: host\sema\ajan-manifest.schema.json, sürüm 1)

Kendi başına yüklenir (ortak.ps1'e bağımlı değil): ortak.ps1, ofis\ofis.ps1 ve host\tests\ps_kopru.ps1 dot-source eder.
Bağlam değişkenleri çağıranın kapsamından okunur: $KodKok (kod), $Kok (katın verisi), $AktifKatId / $KatKimligi, $Ayar.

Bayraklar (ayarlar.json > ajan_manifesti; blok yoksa varsayılan, yani canlı davranış değişmez):
  pilot  : []        manifestten okunacak ajan kimlikleri (boşsa hiçbir okuma yolu manifeste gitmez)
  yazici : false     İK (Ise-Al) ve model zinciri (panel) yazımları bu servisten (Manifest-Yaz) geçer
  klasor : "ajanlar" katın kökündeki manifest klasörü

Kurallar:
  * Doğrulama: gömülü JSON Schema (host\sema ile birebir aynı; testle denetlenir) + anlamsal kurallar. Karantina türleri:
      json (ayrıştırılamadı) | sir (sır biçimli değer) | sema | kimlik (id / kat) | yurutucu (yürütücü / sağlayıcı / zincir tekrarı)
      | yol (file_ref mutlak, '..', kök dışı ya da junction)
    Öncelik bu sıradadır; Python doğrulayıcısı (host\ajan_manifest.py) aynı fikstürlerde aynı (gecerli, tur) kararını verir.
  * Yükleme her çağrıda klasör imzasına (ad + LastWriteTimeUtc + boyut) bakar, yalnız değişen dosyayı yeniden okur; .tmp / .bak yok sayılır.
    Bozuk dosya yalnız o ajanı yeni işten çıkarır (kritik rol istisnası yok); son iyi revizyon saklanır. Hiçbir durumda throw etmez.
  * Başlamış iş: Manifest-Sabitle (görev, id) o anki geçerli revizyonu sabitler; görev bitene kadar o revizyon kullanılır.
    Sabit tanım diskte durur (<klasör>\.sabit\), süreçler arası geçerlidir (paralel hat -> ana döngü); Manifest-Birak siler.
  * Tek yazıcı: Manifest-Yaz adlı Mutex + beklenen revizyon (uyuşmazlıkta 'HTTP:409:...') + benzersiz geçici dosya ve Replace;
    eski görünüm (kadro.json üyesi, ayarlar.json > roller girdisi) aynı kilit altında yeniden üretilir. Üç dosya işlem kaydıyla
    (<klasör>\.islem\<id>.json) birlikte yazılır: hata ya da süreç kesintisinde hepsi önceki baytlarına döner (Manifest-Islem-Yaz).
    ayarlar.json için kayıtta dosyanın tamamı değil yalnız roller bloğunun önceki hali tutulur (diğer bloklar kayda kopyalanmaz).
  * İK işe alımı (Manifest-Ise-Al-Yaz): talimat dosyası ancak Manifest-Yaz başarıyla döndükten sonra yazılır.
  * Gizli katlar (katlar.json > gizli: true) aktarılmaz, manifestle yönetilmez; adları / kimlikleri hiçbir çıktıya yazılmaz.
#>

$script:ManifestOnbellek = if (Test-Path variable:script:ManifestOnbellek) { $script:ManifestOnbellek } else { @{} }
$script:ManifestSabit = if (Test-Path variable:script:ManifestSabit) { $script:ManifestSabit } else { [ordered]@{} }
$script:ManifestJsonOnbellek = @{}
$script:ManifestSabitSupurme = $null
$script:ManifestKilitDerinlik = 0   # bu süreç yazıcı kilidini tutuyorsa > 0 (kendi yürüyen işlemini okuyucu yolunda geri almasın)
# Yalnız testler: @{ adim = <n>; tur = 'hata' | 'kesinti' } verilirse Manifest-Yaz n. dosya yazımından önce hata fırlatır ya da süreci keser
$script:ManifestHataEnjekte = $null
$script:ManifestKatlar = $null
$script:ManifestKatlarDamga = ''
$script:ManifestSemaNesnesi = $null
$script:ManifestKayitNesnesi = $null
$script:ManifestSirDesenleri = $null
$script:ManifestUtf8 = New-Object Text.UTF8Encoding $false
$script:ManifestEnBuyuk = 262144
$script:ManifestRegexSecenek = [Text.RegularExpressions.RegexOptions]::CultureInvariant

# host\sema\ajan-manifest.schema.json ile birebir aynı (host\tests\test_a01_manifest.py denetler). Canlıya host\ kopyalanmadığı için gömülüdür.
$script:ManifestSemaMetni = @'
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:ofis:agent-manifest:1",
  "title": "Ofis ajan manifesti (A1)",
  "description": "0033 taslağından kopyalandı; geriye uyumlu iki isteğe bağlı ek: execution.provider_chain[].effort ve üst düzey legacy. Şema yanında kat, yürütücü, sağlayıcı, yol ve sır için anlamsal doğrulama yapılır (ajan-manifesti.ps1 ve host/ajan_manifest.py). ajan-manifesti.ps1 içindeki gömülü kopya bu dosyayla birebir aynı olmalıdır (test_sema_gomulu_kopya_esit).",
  "type": "object",
  "additionalProperties": false,
  "required": [
    "schema_version",
    "id",
    "revision",
    "floor_id",
    "title",
    "department",
    "enabled",
    "appearance",
    "capabilities",
    "execution",
    "prompt",
    "scene"
  ],
  "properties": {
    "schema_version": {
      "const": 1
    },
    "id": {
      "type": "string",
      "pattern": "^[a-z][a-z0-9-]{1,47}$"
    },
    "revision": {
      "type": "integer",
      "minimum": 1
    },
    "floor_id": {
      "type": "string",
      "pattern": "^[a-z0-9][a-z0-9-]{0,30}$"
    },
    "title": {
      "type": "string",
      "minLength": 1,
      "maxLength": 100
    },
    "department": {
      "type": "string",
      "minLength": 1,
      "maxLength": 100
    },
    "enabled": {
      "type": "boolean"
    },
    "appearance": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "sprite_ref",
        "shirt_color"
      ],
      "properties": {
        "sprite_ref": {
          "$ref": "#/$defs/reference"
        },
        "shirt_color": {
          "type": "string",
          "pattern": "^#[0-9A-Fa-f]{6}$"
        },
        "accessory_refs": {
          "type": "array",
          "maxItems": 8,
          "uniqueItems": true,
          "items": {
            "$ref": "#/$defs/reference"
          }
        }
      }
    },
    "capabilities": {
      "type": "array",
      "maxItems": 32,
      "uniqueItems": true,
      "items": {
        "$ref": "#/$defs/reference"
      }
    },
    "execution": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "executor_ref",
        "provider_chain",
        "tool_refs"
      ],
      "properties": {
        "executor_ref": {
          "$ref": "#/$defs/reference"
        },
        "provider_chain": {
          "type": "array",
          "minItems": 1,
          "maxItems": 4,
          "items": {
            "type": "object",
            "additionalProperties": false,
            "required": [
              "provider_ref",
              "model_ref"
            ],
            "properties": {
              "provider_ref": {
                "$ref": "#/$defs/reference"
              },
              "model_ref": {
                "$ref": "#/$defs/reference"
              },
              "effort": {
                "type": "string",
                "pattern": "^[a-z]{1,16}$"
              }
            }
          }
        },
        "tool_refs": {
          "type": "array",
          "maxItems": 32,
          "uniqueItems": true,
          "items": {
            "$ref": "#/$defs/reference"
          }
        },
        "secret_refs": {
          "type": "array",
          "maxItems": 16,
          "uniqueItems": true,
          "items": {
            "$ref": "#/$defs/reference"
          }
        },
        "timeout_seconds": {
          "type": "integer",
          "minimum": 10,
          "maximum": 7200
        }
      }
    },
    "prompt": {
      "type": "object",
      "additionalProperties": false,
      "oneOf": [
        {
          "required": [
            "inline"
          ],
          "not": {
            "required": [
              "file_ref"
            ]
          }
        },
        {
          "required": [
            "file_ref"
          ],
          "not": {
            "required": [
              "inline"
            ]
          }
        }
      ],
      "properties": {
        "inline": {
          "type": "string",
          "minLength": 1,
          "maxLength": 32000
        },
        "file_ref": {
          "type": "string",
          "minLength": 1,
          "maxLength": 180
        }
      }
    },
    "scene": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "station_ref",
        "routine_ref",
        "speed_tiles_per_second",
        "manual_lease_seconds"
      ],
      "properties": {
        "station_ref": {
          "$ref": "#/$defs/reference"
        },
        "routine_ref": {
          "$ref": "#/$defs/reference"
        },
        "speed_tiles_per_second": {
          "type": "number",
          "minimum": 0.25,
          "maximum": 4
        },
        "manual_lease_seconds": {
          "const": 15
        },
        "balloons": {
          "type": "array",
          "maxItems": 16,
          "items": {
            "type": "string",
            "maxLength": 180
          }
        }
      }
    },
    "legacy": {
      "type": "object"
    }
  },
  "$defs": {
    "reference": {
      "type": "string",
      "pattern": "^[a-z][a-z0-9._-]{0,79}$"
    }
  }
}
'@

# host\sema\yurutuculer.json ile birebir aynı (testle denetlenir)
$script:ManifestKayitMetni = @'
{
  "schema_version": 1,
  "aciklama": "İzinli yürütücü ve sağlayıcı kaydı. providers, ayarlar.json > roller içinde bugün geçen arac değerlerinden (claude, codex, gemini) türetildi; studio.yerel Creative Studio hattının kendi adımları içindir. Kayıtta olmayan executor_ref ya da provider_ref geçersiz çalıştırıcı referansıdır (karantina türü: yurutucu). secret_patterns: manifestteki herhangi bir metin değeri bunlardan birine uyarsa ajan karantinaya girer (tür: sir). ajan-manifesti.ps1 içindeki gömülü kopya bu dosyayla birebir aynı olmalıdır.",
  "executors": [
    "ofis.motor",
    "studio.pipeline"
  ],
  "providers": [
    "claude",
    "codex",
    "gemini",
    "studio.yerel"
  ],
  "secret_patterns": [
    "(?<![A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}",
    "(?<![A-Za-z0-9])gh[pousr]_[A-Za-z0-9]{30,}",
    "(?<![A-Za-z0-9])github_pat_[A-Za-z0-9_]{30,}",
    "(?<![A-Za-z0-9])AKIA[0-9A-Z]{16}",
    "(?<![A-Za-z0-9])AIza[0-9A-Za-z_-]{35}",
    "(?<![A-Za-z0-9])xox[abprs]-[A-Za-z0-9-]{10,}",
    "-----BEGIN [A-Z ]*PRIVATE KEY-----",
    "([Pp]assword|PASSWORD|[Pp]arola|PAROLA|[Ss]ecret|SECRET|[Aa]pi_?[Kk]ey|API_?KEY)\\s*[:=]\\s*[^\\s]{8,}"
  ]
}
'@

# ---------------------------------------------------------------- bağlam ve küçük yardımcılar
function Manifest-Gunluk([string]$Mesaj, [string]$Seviye = 'BILGI') {
    try {
        if (Get-Command -Name 'Gunluk' -CommandType Function -ErrorAction SilentlyContinue) { Gunluk $Mesaj $Seviye; return }
        if (Get-Command -Name 'Ofis-Kayit' -CommandType Function -ErrorAction SilentlyContinue) { Ofis-Kayit $Mesaj $Seviye }
    } catch {}
}
function Manifest-Kod-Koku {
    $k = Get-Variable -Name 'KodKok' -ValueOnly -ErrorAction SilentlyContinue
    if (-not $k) { $k = $PSScriptRoot }
    return [string]$k
}
function Manifest-Veri-Koku {
    $k = Get-Variable -Name 'Kok' -ValueOnly -ErrorAction SilentlyContinue
    if (-not $k) { $k = Manifest-Kod-Koku }
    return [string]$k
}
function Manifest-Kat-Kimligi {
    $k = [string](Get-Variable -Name 'AktifKatId' -ValueOnly -ErrorAction SilentlyContinue)
    if (-not $k) { $k = [string](Get-Variable -Name 'KatKimligi' -ValueOnly -ErrorAction SilentlyContinue) }
    if (-not $k) { $k = 'ana' }
    return $k
}
function Manifest-Aktif-Gorev { return [string](Get-Variable -Name 'AktifGorev' -ValueOnly -ErrorAction SilentlyContinue) }
# Paylaşımlı okuma (yazan süreç dosyayı açık tutsa da okunur); dosya yoksa $null. Kilitliyse IOException fırlatır.
function Manifest-Metin-Oku([string]$Yol) {
    if (-not $Yol -or -not [IO.File]::Exists($Yol)) { return $null }
    $fs = New-Object IO.FileStream($Yol, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { $sr = New-Object IO.StreamReader($fs, $script:ManifestUtf8, $true); return $sr.ReadToEnd() } finally { $fs.Dispose() }
}
# Değişmeyen JSON dosyaları için damgalı önbellek (ayarlar.json, kadro.json); okunamazsa $null
# #0293: $script:ManifestJsonGorunum (created on first use): family|full path -> @{ damga (file + .bak stamps); sozluk
# (dictionary object); nesne (validated view) }
function Manifest-Json-Dosya([string]$Yol, [switch]$LegacyOnly) {
    if (-not [IO.File]::Exists($Yol)) { return $null }
    # The standalone manifest service shares the deployed boundary; no raw-v2 fallback.
    if (-not (Get-Command Read-RecordView -CommandType Function -ErrorAction SilentlyContinue)) {
        try {
            . (Join-Path $PSScriptRoot 'record-compat.ps1')
            . (Join-Path $PSScriptRoot 'record-consumer.ps1')
        } catch { throw 'RecordBoundaryUnavailable' }
    }
    $aile = [string](Resolve-RecordFamily $Yol).family
    $sz = $null
    try { $sz = Get-RecordDictionary -Path (Join-Path $PSScriptRoot 'programlar\ingilizce-gecis\plan\02-sozluk.json') }
    catch {
        if (-not ([string]$_.Exception.Message).StartsWith('RecordDictionaryMissing', [StringComparison]::Ordinal)) { throw }
        # Dictionary not deployed: Read-RecordView reads only unversioned records (pre-E05b behaviour) and rejects versioned ones.
        if (-not $LegacyOnly) { return (Read-RecordView $Yol $aile '') }
        # Writers: the primary itself, never the backup.
        $v = $null
        try { $v = (Manifest-Metin-Oku $Yol) | ConvertFrom-Json } catch { $v = $null }
        if ($null -eq $v) { throw 'HTTP:409:RecordReadFailed' }
        if ($v.PSObject.Properties['schemaVersion']) { throw 'HTTP:409:RecordLegacyWriteRequired' }
        return $v
    }
    if (-not $LegacyOnly) {
        # #0293: the validated view is kept while the file, its .bak and the dictionary object (rebuilt by Get-RecordDictionary
        # only when 02-sozluk.json changes) stay the same. Errors and empty results are not cached; the object is shared and
        # read-only for callers. Writers (-LegacyOnly) never use this cache.
        $damga = ''
        foreach ($aday in @($Yol, ($Yol + '.bak'))) {
            $fi = $null; try { $fi = New-Object IO.FileInfo $aday } catch {}
            if ($fi -and $fi.Exists) {
                $damga += '{0}-{1};' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length
                # written in the last seconds: a rewrite may keep the same tick and length, so the content is part of the stamp
                if (([DateTime]::UtcNow - $fi.LastWriteTimeUtc).TotalSeconds -lt 3) {
                    $sha = [Security.Cryptography.SHA256]::Create()
                    try { $damga += [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($aday))) + ';' } catch { $damga += 'unreadable:' + [guid]::NewGuid().ToString('N') + ';' } finally { $sha.Dispose() }
                }
            } else { $damga += '0;' }
        }
        $anahtar = $aile + '|'
        try { $anahtar += [IO.Path]::GetFullPath($Yol).ToLowerInvariant() } catch { $anahtar += ([string]$Yol).ToLowerInvariant() }
        if ($null -eq $script:ManifestJsonGorunum) { $script:ManifestJsonGorunum = @{} }
        $o = $script:ManifestJsonGorunum[$anahtar]
        if ($o -and $o.damga -ceq $damga -and [object]::ReferenceEquals($o.sozluk, $sz)) { return $o.nesne }
        $script:ManifestJsonGorunum.Remove($anahtar)
        $g = Read-RecordView $Yol $aile '' $sz
        if ($null -ne $g) {
            if ($script:ManifestJsonGorunum.Count -gt 200) { $script:ManifestJsonGorunum.Clear() }
            $script:ManifestJsonGorunum[$anahtar] = @{ damga = $damga; sozluk = $sz; nesne = $g }
        }
        return $g
    }
    # Transaction writers remain legacy-only until the writer migration. Validate the primary itself,
    # never a backup or a normalized view which could conceal a canonical/mixed source.
    $lu = Read-RecordFile $Yol $aile '' $sz
    if (-not $lu.ok) { throw 'HTTP:409:RecordReadFailed' }
    $n = $lu.diagnostics
    $eski = (ConvertTo-CanonicalRecord $n.record $aile '' $sz 'legacy').record
    if ($lu.raw.PSObject.Properties['schemaVersion'] -or -not $n.writable -or
        (Manifest-Kanonik $lu.raw) -cne (Manifest-Kanonik $eski)) { throw 'HTTP:409:RecordLegacyWriteRequired' }
    return $lu.raw
}
function Manifest-Atomik-Yaz([string]$Yol, [string]$Metin) {
    # Süreç + rastgele ekli geçici dosya: aynı anda yazan iki süreç birbirinin geçici dosyasını ezmez
    $tmp = '{0}.{1}.{2}.tmp' -f $Yol, $PID, [guid]::NewGuid().ToString('N').Substring(0, 8)
    for ($i = 0; ; $i++) {
        try {
            [IO.File]::WriteAllText($tmp, $Metin, $script:ManifestUtf8)
            if ([IO.File]::Exists($Yol)) { [IO.File]::Replace($tmp, $Yol, "$Yol.bak") } else { [IO.File]::Move($tmp, $Yol) }
            return
        } catch [IO.IOException], [UnauthorizedAccessException] {
            if ($i -ge 6) { try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}; throw }
            Start-Sleep -Milliseconds (50 * ($i + 1))
        }
    }
}
function Manifest-Sema {
    if (-not $script:ManifestSemaNesnesi) { $script:ManifestSemaNesnesi = $script:ManifestSemaMetni | ConvertFrom-Json }
    return $script:ManifestSemaNesnesi
}
function Manifest-Kayit {
    if (-not $script:ManifestKayitNesnesi) { $script:ManifestKayitNesnesi = $script:ManifestKayitMetni | ConvertFrom-Json }
    return $script:ManifestKayitNesnesi
}
function Manifest-Sir-Desenleri {
    if (-not $script:ManifestSirDesenleri) {
        $l = New-Object Collections.Generic.List[regex]
        foreach ($d in @((Manifest-Kayit).secret_patterns)) { $l.Add((New-Object regex([string]$d, $script:ManifestRegexSecenek))) }
        $script:ManifestSirDesenleri = $l
    }
    return , $script:ManifestSirDesenleri
}

# ---------------------------------------------------------------- ayar bloğu (yoksa varsayılan)
function Manifest-Ayar-Blogu-Dosyadan {
    $veriK = Manifest-Veri-Koku; $kodK = Manifest-Kod-Koku
    $yollar = @((Join-Path $veriK 'ayarlar.json'))
    if ([IO.Path]::GetFullPath($veriK).TrimEnd('\') -ne [IO.Path]::GetFullPath($kodK).TrimEnd('\')) { $yollar += (Join-Path $kodK 'ayarlar.json') }
    foreach ($y in $yollar) {
        $j = Manifest-Json-Dosya $y
        if ($j -and $j.PSObject.Properties['ajan_manifesti']) { return $j.ajan_manifesti }
    }
    return $null
}
# $A verilmezse motorun yüklü ayarı ($script:Ayar), o da yoksa (panel, köprü) katın ayarlar.json'u (ana kattan miras) okunur
function Manifest-Ayari($A = $null) {
    $o = [ordered]@{ pilot = @(); yazici = $false; klasor = 'ajanlar' }
    $b = $null
    if ($null -eq $A -and (Test-Path variable:script:Ayar)) { $A = $script:Ayar }
    if ($A) { if ($A.PSObject.Properties['ajan_manifesti']) { $b = $A.ajan_manifesti } }
    else { $b = Manifest-Ayar-Blogu-Dosyadan }
    if ($b) {
        if ($b.PSObject.Properties['pilot']) { $o.pilot = @(@($b.pilot) | Where-Object { $_ -is [string] -and $_ -cmatch '^[a-z][a-z0-9-]{1,47}$' }) }
        if ($b.PSObject.Properties['yazici']) { $o.yazici = ($b.yazici -eq $true) }
        if ($b.PSObject.Properties['klasor'] -and ([string]$b.klasor) -cmatch '^[a-z0-9_-]{1,40}$') { $o.klasor = [string]$b.klasor }
    }
    return [pscustomobject]$o
}
function Manifest-Klasoru([string]$KatKoku = '') {
    if (-not $KatKoku) { $KatKoku = Manifest-Veri-Koku }
    return (Join-Path $KatKoku (Manifest-Ayari).klasor)
}
function Manifest-Pilot-mi([string]$Id) {
    if (-not $Id) { return $false }
    if (@((Manifest-Ayari).pilot) -cnotcontains $Id) { return $false }
    foreach ($k in @(Manifest-Katlar)) { if ([string]$k.id -ceq (Manifest-Kat-Kimligi) -and $k.gizli -eq $true) { return $false } }
    return $true
}
function Manifest-Yazici-Acik-mi { return [bool](Manifest-Ayari).yazici }

# ---------------------------------------------------------------- katlar
function Manifest-Katlar {
    $y = Join-Path (Manifest-Kod-Koku) 'katlar.json'
    $damga = '0'
    try { $fi = New-Object IO.FileInfo $y; if ($fi.Exists) { $damga = '{0}|{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length } } catch {}
    $anahtar = "$y|$damga"
    if ($null -ne $script:ManifestKatlar -and $script:ManifestKatlarDamga -eq $anahtar) { return $script:ManifestKatlar }
    $l = @()
    if ($damga -ne '0') {
        $j = Manifest-Json-Dosya $y
        $l = @($j.katlar | Where-Object { $_ -and ([string]$_.id) -cmatch '^[a-z0-9][a-z0-9-]{0,30}$' })
    }
    if (-not @($l | Where-Object { [string]$_.id -ceq 'ana' }).Count) { $l = @([pscustomobject]@{ id = 'ana'; tur = 'ekip'; kok = '' }) + $l }
    $script:ManifestKatlar = $l; $script:ManifestKatlarDamga = $anahtar
    return $l
}
function Manifest-Kat-Koku($K) {
    $kodK = Manifest-Kod-Koku
    if (-not $K -or [string]$K.id -ceq 'ana' -or -not ([string]$K.kok).Trim()) { return $kodK }
    $y = ([string]$K.kok).Trim()
    if (-not [IO.Path]::IsPathRooted($y)) { $y = Join-Path $kodK $y }
    return [IO.Path]::GetFullPath($y)
}
function Manifest-Baglam([string]$KatKoku = '', [string]$KatId = '') {
    if (-not $KatKoku) { $KatKoku = Manifest-Veri-Koku }
    if (-not $KatId) { $KatId = Manifest-Kat-Kimligi }
    $katlar = New-Object 'Collections.Generic.Dictionary[string,bool]' ([StringComparer]::Ordinal)
    foreach ($k in @(Manifest-Katlar)) { $katlar[[string]$k.id] = ($k.gizli -eq $true) }
    return [pscustomobject]@{
        kat_id = $KatId; kat_koku = [IO.Path]::GetFullPath($KatKoku).TrimEnd('\'); kod_kok = [IO.Path]::GetFullPath((Manifest-Kod-Koku)).TrimEnd('\'); katlar = $katlar
    }
}

# ---------------------------------------------------------------- şema doğrulayıcı (JSON Schema alt kümesi; host\ajan_manifest.py ile aynı kurallar)
# Desteklenen anahtar sözcükler: type, const, enum, pattern, minLength, maxLength, minimum, maximum, required, properties,
# additionalProperties (false ya da şema), items, minItems, maxItems, uniqueItems, $ref (#/$defs/...), oneOf, not
function Manifest-Sayi-mi($V) {
    return (($V -is [int]) -or ($V -is [long]) -or ($V -is [double]) -or ($V -is [decimal]) -or ($V -is [single]) -or ($V -is [int16]) -or ($V -is [byte]))
}
function Manifest-Tur-Uyar($V, [string]$Tur) {
    switch ($Tur) {
        'object'  { return ($V -is [Management.Automation.PSCustomObject]) }
        'array'   { return ($V -is [array]) }
        'string'  { return ($V -is [string]) }
        'boolean' { return ($V -is [bool]) }
        'integer' { return (($V -is [int]) -or ($V -is [long]) -or ($V -is [int16]) -or ($V -is [byte])) }
        'number'  { return (Manifest-Sayi-mi $V) }
        'null'    { return ($null -eq $V) }
    }
    return $false
}
function Manifest-Esit($A, $B) {
    if ($null -eq $A -or $null -eq $B) { return ($null -eq $A -and $null -eq $B) }
    if ($A -is [bool] -or $B -is [bool]) { return (($A -is [bool]) -and ($B -is [bool]) -and $A -eq $B) }
    if ((Manifest-Sayi-mi $A) -and (Manifest-Sayi-mi $B)) { return ([decimal]$A -eq [decimal]$B) }
    if ($A -is [string] -and $B -is [string]) { return ($A -ceq $B) }
    return $false
}
function Manifest-Kanonik($V) {
    if ($null -eq $V) { return 'z:' }
    if ($V -is [bool]) { return "b:$V" }
    if (Manifest-Sayi-mi $V) { return 'n:' + ([decimal]$V).ToString([Globalization.CultureInfo]::InvariantCulture) }
    if ($V -is [string]) { return "s:$V" }
    return 'j:' + ($V | ConvertTo-Json -Depth 20 -Compress)
}
function Manifest-Uzunluk([string]$S) {
    # Unicode kod noktası sayısı (Python len ile aynı): vekil çiftin ikinci yarısı sayılmaz
    $n = 0
    foreach ($c in $S.ToCharArray()) { if (-not [char]::IsLowSurrogate($c)) { $n++ } }
    return $n
}
function Manifest-Desen-Uyar([string]$S, [string]$Desen) {
    # JSON Schema deseni arama (search) anlamındadır; sondaki $ satır sonundan önce de eşleşmesin diye \z yapılır
    $d = $Desen; if ($d.EndsWith('$')) { $d = $d.Substring(0, $d.Length - 1) + '\z' }
    return [regex]::IsMatch($S, $d, $script:ManifestRegexSecenek)
}
function Manifest-Ad-Listesi($Nesne) { return @($Nesne.PSObject.Properties | ForEach-Object { $_.Name }) }
function Manifest-Sema-Dogrula($Deger, $Sema, $KokSema, [string]$Yol, $Hatalar) {
    if ($null -eq $Sema) { return }
    $sa = Manifest-Ad-Listesi $Sema
    if ($sa -ccontains '$ref') {
        $ad = ([string]$Sema.'$ref') -replace '^#/\$defs/', ''
        Manifest-Sema-Dogrula $Deger ($KokSema.'$defs'.PSObject.Properties[$ad].Value) $KokSema $Yol $Hatalar
        return
    }
    if ($sa -ccontains 'type') {
        if (-not (Manifest-Tur-Uyar $Deger ([string]$Sema.type))) { $Hatalar.Add(('{0}: tür {1} olmalı' -f $Yol, $Sema.type)); return }
    }
    if ($sa -ccontains 'const') { if (-not (Manifest-Esit $Deger $Sema.const)) { $Hatalar.Add("${Yol}: sabit değere eşit değil") } }
    if ($sa -ccontains 'enum') {
        $var = $false; foreach ($e in @($Sema.enum)) { if (Manifest-Esit $Deger $e) { $var = $true; break } }
        if (-not $var) { $Hatalar.Add("${Yol}: izinli değerlerden biri değil") }
    }
    if ($Deger -is [string]) {
        $n = $null
        if ($sa -ccontains 'minLength') { $n = Manifest-Uzunluk $Deger; if ($n -lt [int]$Sema.minLength) { $Hatalar.Add("${Yol}: çok kısa") } }
        if ($sa -ccontains 'maxLength') { if ($null -eq $n) { $n = Manifest-Uzunluk $Deger }; if ($n -gt [int]$Sema.maxLength) { $Hatalar.Add("${Yol}: çok uzun") } }
        if ($sa -ccontains 'pattern') { if (-not (Manifest-Desen-Uyar $Deger ([string]$Sema.pattern))) { $Hatalar.Add("${Yol}: desene uymuyor") } }
    }
    if ((Manifest-Sayi-mi $Deger) -and -not ($Deger -is [bool])) {
        if ($sa -ccontains 'minimum') { if ([decimal]$Deger -lt [decimal]$Sema.minimum) { $Hatalar.Add("${Yol}: en az $($Sema.minimum)") } }
        if ($sa -ccontains 'maximum') { if ([decimal]$Deger -gt [decimal]$Sema.maximum) { $Hatalar.Add("${Yol}: en çok $($Sema.maximum)") } }
    }
    if ($Deger -is [Management.Automation.PSCustomObject]) {
        $adlar = Manifest-Ad-Listesi $Deger
        if ($sa -ccontains 'required') { foreach ($r in @($Sema.required)) { if ($adlar -cnotcontains [string]$r) { $Hatalar.Add("${Yol}: zorunlu alan yok: $r") } } }
        $izinli = @(); $ozSema = $null
        if ($sa -ccontains 'properties') { $ozSema = $Sema.properties; $izinli = Manifest-Ad-Listesi $ozSema }
        foreach ($p in $Deger.PSObject.Properties) {
            $alt = '{0}.{1}' -f $Yol, $p.Name
            if ($izinli -ccontains $p.Name) { Manifest-Sema-Dogrula $p.Value ($ozSema.PSObject.Properties[$p.Name].Value) $KokSema $alt $Hatalar; continue }
            if ($sa -ccontains 'additionalProperties') {
                $ek = $Sema.additionalProperties
                if ($ek -is [bool]) { if (-not $ek) { $Hatalar.Add("${alt}: bilinmeyen alan") } }
                else { Manifest-Sema-Dogrula $p.Value $ek $KokSema $alt $Hatalar }
            }
        }
    }
    if ($Deger -is [array]) {
        if ($sa -ccontains 'minItems' -and $Deger.Count -lt [int]$Sema.minItems) { $Hatalar.Add("${Yol}: en az $($Sema.minItems) öge") }
        if ($sa -ccontains 'maxItems' -and $Deger.Count -gt [int]$Sema.maxItems) { $Hatalar.Add("${Yol}: en çok $($Sema.maxItems) öge") }
        if ($sa -ccontains 'uniqueItems' -and $Sema.uniqueItems -eq $true) {
            $gor = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
            foreach ($x in $Deger) { if (-not $gor.Add((Manifest-Kanonik $x))) { $Hatalar.Add("${Yol}: tekrar eden öge"); break } }
        }
        if ($sa -ccontains 'items') { for ($i = 0; $i -lt $Deger.Count; $i++) { Manifest-Sema-Dogrula $Deger[$i] $Sema.items $KokSema ('{0}[{1}]' -f $Yol, $i) $Hatalar } }
    }
    if ($sa -ccontains 'oneOf') {
        $gecen = 0
        foreach ($s in @($Sema.oneOf)) { $h = New-Object Collections.Generic.List[string]; Manifest-Sema-Dogrula $Deger $s $KokSema $Yol $h; if ($h.Count -eq 0) { $gecen++ } }
        if ($gecen -ne 1) { $Hatalar.Add("${Yol}: seçeneklerden tam olarak biri sağlanmalı ($gecen)") }
    }
    if ($sa -ccontains 'not') {
        $h = New-Object Collections.Generic.List[string]; Manifest-Sema-Dogrula $Deger $Sema.not $KokSema $Yol $h
        if ($h.Count -eq 0) { $Hatalar.Add("${Yol}: yasak biçim") }
    }
}

# ---------------------------------------------------------------- sır taraması ve anlamsal kurallar
function Manifest-Sir-Tara($Deger, [string]$Yol, $Bulunan) {
    if ($null -eq $Deger) { return }
    if ($Deger -is [string]) {
        foreach ($d in (Manifest-Sir-Desenleri)) { if ($d.IsMatch($Deger)) { $Bulunan.Add($Yol); return } }
        return
    }
    if ($Deger -is [Management.Automation.PSCustomObject]) { foreach ($p in $Deger.PSObject.Properties) { Manifest-Sir-Tara $p.Value ('{0}.{1}' -f $Yol, $p.Name) $Bulunan }; return }
    if ($Deger -is [array]) { for ($i = 0; $i -lt $Deger.Count; $i++) { Manifest-Sir-Tara $Deger[$i] ('{0}[{1}]' -f $Yol, $i) $Bulunan } }
}
# file_ref: göreli olmalı; mutlak yol, sürücü, '..', geçersiz karakter, kök dışı ve junction / sembolik bağ reddedilir.
# Çözüm katın kökünde, yoksa kodla gelen kökte aranır (Kok-Dosyasi kuralı); ikisinde de kök altında kalmalı.
function Manifest-Yol-Denetle([string]$Ref, $Baglam) {
    if ($Ref -match '^[\\/]' -or $Ref.Contains(':')) { return 'file_ref mutlak yol olamaz' }
    foreach ($c in $Ref.ToCharArray()) { if ([int]$c -lt 32 -or '"<>|*?'.IndexOf($c) -ge 0) { return 'file_ref geçersiz karakter içeriyor' } }
    foreach ($p in ($Ref -split '[\\/]')) { if ($p -eq '..') { return "file_ref üst klasöre çıkamaz ('..')" } }
    $kokler = @($Baglam.kat_koku); if ($Baglam.kod_kok -ne $Baglam.kat_koku) { $kokler += $Baglam.kod_kok }
    foreach ($kk in $kokler) {
        try { $tam = [IO.Path]::GetFullPath((Join-Path $kk $Ref)) } catch { return 'file_ref çözülemedi' }
        $on = $kk.TrimEnd('\') + '\'
        if (-not $tam.StartsWith($on, [StringComparison]::OrdinalIgnoreCase)) { return 'file_ref kat kökünün dışına çıkıyor' }
        $simdiki = $kk.TrimEnd('\')
        foreach ($p in ($tam.Substring($on.Length) -split '\\')) {
            if (-not $p) { continue }
            $simdiki = $simdiki + '\' + $p
            $fi = $null
            if ([IO.Directory]::Exists($simdiki)) { $fi = New-Object IO.DirectoryInfo $simdiki } elseif ([IO.File]::Exists($simdiki)) { $fi = New-Object IO.FileInfo $simdiki } else { break }
            if (($fi.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return 'file_ref bir bağlantı noktasından (junction / symlink) geçiyor' }
        }
    }
    return ''
}
function Manifest-Anlamsal($M, [string]$DosyaKimligi, $Baglam) {
    if ([string]$M.id -cne $DosyaKimligi) { return @{ tur = 'kimlik'; neden = 'id dosya adıyla aynı değil' } }
    $katId = [string]$M.floor_id
    if (-not $Baglam.katlar.ContainsKey($katId)) { return @{ tur = 'kimlik'; neden = "bilinmeyen kat: $katId" } }
    if ($Baglam.katlar[$katId]) { return @{ tur = 'kimlik'; neden = 'floor_id gizli bir kata ait; gizli katlar manifestle yönetilmez' } }
    if ($Baglam.kat_id -and $katId -cne [string]$Baglam.kat_id) { return @{ tur = 'kimlik'; neden = "floor_id bu klasörün katı değil: $katId" } }
    $kayit = Manifest-Kayit
    if (@($kayit.executors) -cnotcontains [string]$M.execution.executor_ref) { return @{ tur = 'yurutucu'; neden = "izinsiz yürütücü: $($M.execution.executor_ref)" } }
    $gor = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($a in @($M.execution.provider_chain)) {
        if (@($kayit.providers) -cnotcontains [string]$a.provider_ref) { return @{ tur = 'yurutucu'; neden = "izinsiz sağlayıcı: $($a.provider_ref)" } }
        if (-not $gor.Add(('{0}/{1}' -f $a.provider_ref, $a.model_ref))) { return @{ tur = 'yurutucu'; neden = "model zincirinde tekrar (döngü): $($a.provider_ref)/$($a.model_ref)" } }
    }
    if ($M.prompt.PSObject.Properties['file_ref']) {
        $h = Manifest-Yol-Denetle ([string]$M.prompt.file_ref) $Baglam
        if ($h) { return @{ tur = 'yol'; neden = $h } }
    }
    return $null
}
# Ayrıştırılmış nesneyi doğrular. Dönüş: gecerli, tur (json|sir|sema|kimlik|yurutucu|yol), neden, hatalar
function Manifest-Dogrula($Nesne, [string]$DosyaKimligi, $Baglam = $null) {
    if (-not $Baglam) { $Baglam = Manifest-Baglam }
    $sir = New-Object Collections.Generic.List[string]
    Manifest-Sir-Tara $Nesne '$' $sir
    if ($sir.Count) { return [pscustomobject]@{ gecerli = $false; tur = 'sir'; neden = ('sır biçimli değer: ' + ($sir -join ', ')); hatalar = @($sir) } }
    $h = New-Object Collections.Generic.List[string]
    $kokSema = Manifest-Sema
    Manifest-Sema-Dogrula $Nesne $kokSema $kokSema '$' $h
    if ($h.Count) { return [pscustomobject]@{ gecerli = $false; tur = 'sema'; neden = (@($h | Select-Object -First 3) -join '; '); hatalar = $h.ToArray() } }
    $a = Manifest-Anlamsal $Nesne $DosyaKimligi $Baglam
    if ($a) { return [pscustomobject]@{ gecerli = $false; tur = $a.tur; neden = $a.neden; hatalar = @($a.neden) } }
    return [pscustomobject]@{ gecerli = $true; tur = ''; neden = ''; hatalar = @() }
}
function Manifest-Json-Sozdizimi([string]$Metin) {
    # ConvertFrom-Json bazı JavaScript uzantılarını kabul eder. Python okuyucusuyla aynı katı JSON sınırı.
    $desen = '\G(?:[ \t\r\n]+|"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null|[{}\[\]:,])'
    $rx = New-Object regex($desen, $script:ManifestRegexSecenek)
    $yigin = New-Object 'Collections.Generic.Stack[object]'
    $i = 0; $once = ''
    while ($i -lt $Metin.Length) {
        $m = $rx.Match($Metin, $i)
        if (-not $m.Success) { return $false }
        $i += $m.Length; $t = $m.Value
        if (-not $t.Trim()) { continue }
        if ($t -eq '{') { $yigin.Push((New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase))) }
        elseif ($t -eq '[') { $yigin.Push($null) }
        elseif ($t -eq '}' -or $t -eq ']') {
            if ($once -eq ',' -or $yigin.Count -eq 0) { return $false }
            [void]$yigin.Pop()
        } elseif ($t.StartsWith('"') -and $yigin.Count -gt 0 -and $null -ne $yigin.Peek()) {
            if ($once -eq '{' -or $once -eq ',') {
                $ad = $t | ConvertFrom-Json
                if (-not $yigin.Peek().Add([string]$ad)) { return $false }
            }
        }
        $once = $t
    }
    return ($yigin.Count -eq 0)
}
function Manifest-Metin-Dogrula([string]$Metin, [string]$DosyaKimligi, $Baglam = $null) {
    $nesne = $null
    if ($null -eq $Metin -or -not $Metin.Trim()) { return [pscustomobject]@{ gecerli = $false; tur = 'json'; neden = 'boş dosya'; nesne = $null } }
    if ($Metin.Length -gt $script:ManifestEnBuyuk) { return [pscustomobject]@{ gecerli = $false; tur = 'json'; neden = 'dosya çok büyük'; nesne = $null } }
    try {
        if (-not (Manifest-Json-Sozdizimi $Metin)) { throw 'JSON' }
        $nesne = $Metin | ConvertFrom-Json -ErrorAction Stop
    } catch { return [pscustomobject]@{ gecerli = $false; tur = 'json'; neden = 'JSON ayrıştırılamadı (yarım ya da bozuk dosya)'; nesne = $null } }
    try { $s = Manifest-Dogrula $nesne $DosyaKimligi $Baglam }
    catch { return [pscustomobject]@{ gecerli = $false; tur = 'sema'; neden = 'tanım doğrulanamadı'; nesne = $null } }
    return [pscustomobject]@{ gecerli = $s.gecerli; tur = $s.tur; neden = $s.neden; nesne = $nesne }
}

# ---------------------------------------------------------------- yükleme, yenileme, karantina
# Dönüş: katın manifest durumu { klasor, ajanlar (id -> geçerli manifest), karantina (id -> tur, neden, zaman), son_iyi (id -> son geçerli) }
function Manifest-Yukle([string]$KatKoku = '', [string]$KatId = '') {
    if (-not $KatKoku) { $KatKoku = Manifest-Veri-Koku }
    if (-not $KatId) { $KatId = Manifest-Kat-Kimligi }
    $klasor = Manifest-Klasoru $KatKoku
    $anahtar = $klasor.ToLowerInvariant()
    $d = $script:ManifestOnbellek[$anahtar]
    if (-not $d) {
        $d = [pscustomobject]@{ klasor = $klasor; kat_id = $KatId; imzalar = @{}; ajanlar = @{}; karantina = @{}; son_iyi = @{}; katlar_damga = '' }
        $script:ManifestOnbellek[$anahtar] = $d
    }
    try {
        [void](Manifest-Katlar)
        if ($d.katlar_damga -ne $script:ManifestKatlarDamga -or $d.kat_id -cne $KatId) { $d.imzalar.Clear(); $d.katlar_damga = $script:ManifestKatlarDamga; $d.kat_id = $KatId }
        # Süren (ya da kesilmiş) yazım işlemi: kesilmişse geri alınır; sürüyorsa o ajanın son iyi durumu bu turda korunur
        $suren = @(Manifest-Islem-Yokla $klasor)
        $simdiki = @{}
        if ([IO.Directory]::Exists($klasor)) {
            foreach ($f in [IO.Directory]::GetFiles($klasor)) {
                $ad = [IO.Path]::GetFileName($f)
                if (-not $ad.EndsWith('.json', [StringComparison]::Ordinal) -or $ad.Length -le 5) { continue }
                $fi = New-Object IO.FileInfo $f
                $simdiki[$ad.Substring(0, $ad.Length - 5)] = @{ imza = ('{0}|{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length); yol = $f; ad = $ad }
            }
        }
        foreach ($id in @($d.imzalar.Keys)) { if (-not $simdiki.ContainsKey($id) -and $suren -cnotcontains $id) { $d.imzalar.Remove($id); $d.ajanlar.Remove($id); $d.karantina.Remove($id) } }
        $baglam = $null
        foreach ($id in @($simdiki.Keys)) {
            if ($suren -ccontains $id) { continue }
            $s = $simdiki[$id]
            if ($d.imzalar.ContainsKey($id) -and $d.imzalar[$id] -eq $s.imza) { continue }
            $metin = $null
            try { $metin = Manifest-Metin-Oku $s.yol } catch {
                # Okunamayan yeni tanım eski iyi tanımı yeni işlere açamaz. Sonraki çağrıda yeniden dene.
                $d.ajanlar.Remove($id)
                $d.karantina[$id] = [pscustomobject]@{ tur = 'json'; neden = 'manifest okunamadı'; zaman = (Get-Date).ToString('o'); dosya = $s.ad }
                Manifest-Gunluk "Ajan manifesti okunamadı; ajan yeni işlere kapatıldı: $id" 'UYARI'
                continue
            }
            if (-not $baglam) { $baglam = Manifest-Baglam $KatKoku $KatId }
            $v = Manifest-Metin-Dogrula $metin $id $baglam
            $d.imzalar[$id] = $s.imza
            if ($v.gecerli) {
                $d.ajanlar[$id] = $v.nesne; $d.son_iyi[$id] = $v.nesne
                if ($d.karantina.ContainsKey($id)) { $d.karantina.Remove($id); Manifest-Gunluk "Ajan manifesti karantinadan çıktı: $id (revizyon $($v.nesne.revision))" }
            } else {
                $d.ajanlar.Remove($id)
                $d.karantina[$id] = [pscustomobject]@{ tur = $v.tur; neden = $v.neden; zaman = (Get-Date).ToString('o'); dosya = $s.ad }
                Manifest-Gunluk "Ajan manifesti karantinada: $id ($($v.tur): $($v.neden)); ajan yeni işe alınmaz, diğer ajanlar etkilenmez" 'UYARI'
            }
        }
    } catch {
        Manifest-Gunluk "Ajan manifesti yüklenemedi ($($_.Exception.Message)); son bilinen durum kullanılıyor" 'UYARI'
    }
    return $d
}
# Başlamış iş: (görev, ajan) için sabitlenen revizyon; yoksa o anki geçerli manifest. Karantinadaki ajan için $null.
# Sabit tanım süreçten bağımsızdır: <manifest klasörü>\.sabit\<görev özeti>~<id>.json (ilk yazan kazanır). Ana döngü, paralel hat
# ve panel aynı dosyayı çözer; paralel hat adım sınırında çıkıp iş ana döngüye geçtiğinde de görev aynı revizyonla sürer.
function Manifest-Sabit-Anahtari([string]$Klasor, [string]$Gorev, [string]$Id) { return ('{0}|{1}|{2}' -f $Klasor.ToLowerInvariant(), $Gorev, $Id) }
function Manifest-Ozet([string]$Metin, [int]$Bayt = 8) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $b = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Metin)) } finally { $sha.Dispose() }
    return ((@($b[0..($Bayt - 1)]) | ForEach-Object { $_.ToString('x2') }) -join '')
}
function Manifest-Sabit-Dosyasi([string]$Klasor, [string]$Gorev, [string]$Id) {
    return (Join-Path (Join-Path $Klasor '.sabit') ('{0}~{1}.json' -f (Manifest-Ozet $Gorev), $Id))
}
# Diskteki sabit tanımı okur ve doğrular; yoksa / bozuksa $null (bozuk sabit dosya başlamış işi yeni revizyona açmaz, yok sayılır)
function Manifest-Sabit-Diskten([string]$Klasor, [string]$Gorev, [string]$Id, [string]$KatKoku = '') {
    $y = Manifest-Sabit-Dosyasi $Klasor $Gorev $Id
    try {
        $t = Manifest-Metin-Oku $y
        if (-not $t) { return $null }
        $s = $t | ConvertFrom-Json -ErrorAction Stop
        if ([string]$s.gorev -cne $Gorev -or [string]$s.id -cne $Id -or -not $s.manifest) { return $null }
        $v = Manifest-Dogrula $s.manifest $Id (Manifest-Baglam $KatKoku)
        if (-not $v.gecerli) { Manifest-Gunluk "Sabit revizyon dosyası geçersiz, yok sayıldı: $Id ($($v.tur))" 'UYARI'; return $null }
        return $s.manifest
    } catch { return $null }
}
function Manifest-Sabit-Oku([string]$Klasor, [string]$Gorev, [string]$Id, [string]$KatKoku = '') {
    if (-not $Gorev -or -not $Id) { return $null }
    $a = Manifest-Sabit-Anahtari $Klasor $Gorev $Id
    if ($script:ManifestSabit.Contains($a)) { return $script:ManifestSabit[$a] }
    $m = Manifest-Sabit-Diskten $Klasor $Gorev $Id $KatKoku
    if ($m) { $script:ManifestSabit[$a] = $m }
    return $m
}
function Manifest-Ajan([string]$Id, [string]$Gorev = '', [string]$KatKoku = '') {
    $d = Manifest-Yukle $KatKoku
    if ($Gorev) { $s = Manifest-Sabit-Oku $d.klasor $Gorev $Id $KatKoku; if ($s) { return $s } }
    if ($d.ajanlar.ContainsKey($Id)) { return $d.ajanlar[$Id] }
    return $null
}
function Manifest-Karantina([string]$Id, [string]$KatKoku = '') {
    $d = Manifest-Yukle $KatKoku
    if ($d.karantina.ContainsKey($Id)) { return $d.karantina[$Id] }
    if (-not $d.ajanlar.ContainsKey($Id)) { return [pscustomobject]@{ tur = 'kimlik'; neden = 'manifest dosyası bulunamadı (önce aktarım: Manifest-Aktar)'; zaman = (Get-Date).ToString('o'); dosya = "$Id.json" } }
    return $null
}
function Manifest-Sabitle([string]$Gorev, [string]$Id, [string]$KatKoku = '') {
    if (-not $Gorev -or -not $Id) { return $null }
    $d = Manifest-Yukle $KatKoku
    $a = Manifest-Sabit-Anahtari $d.klasor $Gorev $Id
    $var = Manifest-Sabit-Oku $d.klasor $Gorev $Id $KatKoku
    if ($var) { return $var }
    if (-not $d.ajanlar.ContainsKey($Id)) { return $null }
    $m = $d.ajanlar[$Id] | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    # Diske ilk yazan kazanır: hedef varsa (başka süreç aynı anda sabitledi) onunki kullanılır
    $y = Manifest-Sabit-Dosyasi $d.klasor $Gorev $Id
    $tmp = '{0}.{1}.{2}.tmp' -f $y, $PID, [guid]::NewGuid().ToString('N').Substring(0, 8)
    try {
        $dir = [IO.Path]::GetDirectoryName($y)
        if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        $kayit = [pscustomobject][ordered]@{ surum = 1; gorev = $Gorev; id = $Id; revizyon = $m.revision; zaman = (Get-Date).ToString('o'); manifest = $m }
        [IO.File]::WriteAllText($tmp, (($kayit | ConvertTo-Json -Depth 25) + "`n"), $script:ManifestUtf8)
        try { [IO.File]::Move($tmp, $y) } catch [IO.IOException] {
            try { [IO.File]::Delete($tmp) } catch {}
            $diger = Manifest-Sabit-Diskten $d.klasor $Gorev $Id $KatKoku
            if ($diger) { $script:ManifestSabit[$a] = $diger; return $diger }
            throw
        }
        Manifest-Sabit-Temizle $d.klasor
    } catch {
        try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}
        Manifest-Gunluk "Sabit revizyon diske yazılamadı ($Id): yalnız bu süreçte geçerli" 'UYARI'
    }
    $script:ManifestSabit[$a] = $m
    return $m
}
# Bitmiş işlerden kalmış (30 günden eski) sabit dosyalarını süpürür; saatte en çok bir kez
function Manifest-Sabit-Temizle([string]$Klasor) {
    $simdi = Get-Date
    if ($script:ManifestSabitSupurme -and ($simdi - $script:ManifestSabitSupurme).TotalHours -lt 1) { return }
    $script:ManifestSabitSupurme = $simdi
    try {
        $dir = Join-Path $Klasor '.sabit'
        if (-not [IO.Directory]::Exists($dir)) { return }
        foreach ($f in [IO.Directory]::GetFiles($dir)) {
            if (([datetime]::UtcNow - [IO.File]::GetLastWriteTimeUtc($f)).TotalDays -gt 30) { try { [IO.File]::Delete($f) } catch {} }
        }
    } catch {}
}
function Manifest-Birak([string]$Gorev) {
    if (-not $Gorev) { return }
    $klasorler = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    try { [void]$klasorler.Add((Manifest-Klasoru)) } catch {}
    foreach ($k in @($script:ManifestSabit.Keys)) {
        $p = ([string]$k).Split('|')
        if ($p.Count -ge 3 -and $p[1] -ceq $Gorev) { [void]$klasorler.Add($p[0]); $script:ManifestSabit.Remove($k) }
    }
    $on = (Manifest-Ozet $Gorev) + '~'
    foreach ($kl in $klasorler) {
        try {
            $dir = Join-Path $kl '.sabit'
            if (-not [IO.Directory]::Exists($dir)) { continue }
            foreach ($f in [IO.Directory]::GetFiles($dir)) {
                if ([IO.Path]::GetFileName($f).StartsWith($on, [StringComparison]::Ordinal)) { try { [IO.File]::Delete($f) } catch {} }
            }
        } catch {}
    }
}

# ---------------------------------------------------------------- eski görünüm (kadro.json üyesi ve ayarlar.json > roller girdisi)
function Manifest-Ozellik($Nesne, [string]$Ad) {
    if ($null -eq $Nesne) { return $null }
    $p = $Nesne.PSObject.Properties[$Ad]
    if ($p) { return , $p.Value }
    return $null
}
function Manifest-Zincirden([object[]]$Zincir) {
    $l = New-Object Collections.Generic.List[object]
    foreach ($g in @($Zincir)) {
        if (-not $g) { continue }
        $o = [ordered]@{ provider_ref = [string]$g.arac; model_ref = [string]$g.model }
        $e = [string](Manifest-Ozellik $g 'efor'); if ($e) { $o.effort = $e }
        $l.Add([pscustomobject]$o)
    }
    return , $l.ToArray()
}
function Manifest-Zincire($Saglayicilar) {
    $l = New-Object Collections.Generic.List[object]
    foreach ($a in @($Saglayicilar)) {
        if (-not $a) { continue }
        $o = [ordered]@{ arac = [string]$a.provider_ref; model = [string]$a.model_ref }
        $e = [string](Manifest-Ozellik $a 'effort'); if ($e) { $o.efor = $e }
        $l.Add([pscustomobject]$o)
    }
    return , $l.ToArray()
}
function Manifest-Zincir-Esit($Saglayicilar, $Eski) {
    $a = @($Saglayicilar | Where-Object { $_ }); $b = @($Eski | Where-Object { $_ })
    if ($a.Count -ne $b.Count) { return $false }
    for ($i = 0; $i -lt $a.Count; $i++) {
        if ([string]$a[$i].provider_ref -cne [string]$b[$i].arac -or [string]$a[$i].model_ref -cne [string]$b[$i].model) { return $false }
        if ([string](Manifest-Ozellik $a[$i] 'effort') -cne [string](Manifest-Ozellik $b[$i] 'efor')) { return $false }
    }
    return $true
}
function Manifest-Eski-Zincir($M) {
    $lg = Manifest-Ozellik $M 'legacy'
    $kaynak = [string](Manifest-Ozellik $lg 'roller')
    if ($kaynak -ne 'kat' -and $kaynak -ne 'miras') { return $null }
    $pc = @($M.execution.provider_chain)
    $girdi = Manifest-Ozellik $lg 'roller_girdisi'
    if ($null -ne $girdi -and (Manifest-Zincir-Esit $pc $girdi)) { return , @($girdi) }
    return , (Manifest-Zincire $pc)
}
# Ajan-Cagir ve $Ayar.roller için etkin zincir (eski biçim: arac / model / efor)
function Manifest-Etkin-Zincir($M) {
    $z = Manifest-Eski-Zincir $M
    if ($null -ne $z) { return , @($z) }
    $pc = @($M.execution.provider_chain)
    $u = Manifest-Ozellik (Manifest-Ozellik $M 'legacy') 'uye'
    $ar = Manifest-Ozellik $u 'araclar'
    if ($null -ne $ar -and (Manifest-Zincir-Esit $pc $ar)) { return , @($ar) }
    return , (Manifest-Zincire $pc)
}
# Manifestten kadro.json üyesini birebir geri üretir (alan sırası korunur; eşlenmeyen alanlar legacy.uye'den)
function Manifest-Eski-Uye($M) {
    $lg = Manifest-Ozellik $M 'legacy'
    $u = Manifest-Ozellik $lg 'uye'
    $esl = Manifest-Ozellik $lg 'eslenmeyen'
    $sira = Manifest-Ozellik $lg 'alan_sirasi'
    $harita = [ordered]@{ anahtar = [string]$M.id }
    if ($esl -cnotcontains 'ad') { $harita.ad = [string]$M.title }
    if ($esl -cnotcontains 'departman') { $harita.departman = [string]$M.department }
    if ($esl -cnotcontains 'renk') { $harita.renk = [string]$M.appearance.shirt_color }
    $fr = Manifest-Ozellik $M.prompt 'file_ref'; $il = Manifest-Ozellik $M.prompt 'inline'
    if ($null -ne $fr -and $esl -cnotcontains 'istem') { $harita.istem = [string]$fr }
    if ($null -ne $il -and $esl -cnotcontains 'uzmanlik' -and -not ($u -and $u.PSObject.Properties['uzmanlik'])) { $harita.uzmanlik = [string]$il }
    if ([string](Manifest-Ozellik $lg 'roller') -eq 'kadro') {
        $ar = Manifest-Ozellik $u 'araclar'; $pc = @($M.execution.provider_chain)
        if ($null -ne $ar -and (Manifest-Zincir-Esit $pc $ar)) { $harita.araclar = @($ar) } else { $harita.araclar = (Manifest-Zincire $pc) }
    }
    $o = [ordered]@{}
    foreach ($k in $sira) {
        $k = [string]$k
        if ($o.Contains($k)) { continue }
        if ($harita.Contains($k)) { $o[$k] = $harita[$k] }
        elseif ($u -and $u.PSObject.Properties[$k]) { $o[$k] = $u.PSObject.Properties[$k].Value }
    }
    if ($u) { foreach ($p in $u.PSObject.Properties) { if (-not $o.Contains($p.Name) -and -not $harita.Contains($p.Name)) { $o[$p.Name] = $p.Value } } }
    foreach ($k in @($harita.Keys)) { if (-not $o.Contains($k)) { $o[$k] = $harita[$k] } }
    return [pscustomobject]$o
}
# İstemciye gidebilecek görünüm: execution, prompt, secret_refs, capabilities ve legacy süzülür
function Manifest-Genel-Gorunum($M) {
    if (-not $M) { return $null }
    $sahne = [ordered]@{
        station_ref = [string]$M.scene.station_ref; routine_ref = [string]$M.scene.routine_ref
        speed_tiles_per_second = $M.scene.speed_tiles_per_second; manual_lease_seconds = $M.scene.manual_lease_seconds
    }
    $b = Manifest-Ozellik $M.scene 'balloons'; if ($null -ne $b) { $sahne.balloons = @($b) }
    $gor = [ordered]@{ sprite_ref = [string]$M.appearance.sprite_ref; shirt_color = [string]$M.appearance.shirt_color }
    $ak = Manifest-Ozellik $M.appearance 'accessory_refs'; if ($null -ne $ak) { $gor.accessory_refs = @($ak) }
    return [pscustomobject][ordered]@{
        schema_version = $M.schema_version; id = [string]$M.id; revision = $M.revision; floor_id = [string]$M.floor_id
        title = [string]$M.title; department = [string]$M.department; enabled = [bool]$M.enabled
        appearance = [pscustomobject]$gor; scene = [pscustomobject]$sahne
    }
}

# ---------------------------------------------------------------- tüketici bağlantıları (pilot ajanlar; pilot boşsa hiçbir şey okunmaz)
# Ajan-Cagir: pilot değilse $null (eski yol). Pilotsa { karantina; zincir; revizyon }; görev verilirse revizyon sabitlenir.
function Manifest-Cagri-Zinciri([string]$Id, [string]$Gorev = '') {
    if (-not (Manifest-Pilot-mi $Id)) {
        # Geri dönüşte pilot kapatılsa da başlamış iş kendi revizyonunu bitirir.
        if (-not $Gorev -or -not (Manifest-Sabit-Oku (Manifest-Klasoru) $Gorev $Id)) { return $null }
    }
    $m = $null
    if ($Gorev) { $m = Manifest-Sabitle $Gorev $Id } else { $m = Manifest-Ajan $Id }
    if (-not $m -or -not $m.enabled) {
        $kr = Manifest-Karantina $Id
        if ($m -and -not $m.enabled) { $kr = [pscustomobject]@{ tur = 'kapali'; neden = 'ajan devre dışı' } }
        if (-not $kr) { $kr = [pscustomobject]@{ tur = 'kimlik'; neden = 'manifest okunamadı'; zaman = (Get-Date).ToString('o'); dosya = "$Id.json" } }
        return [pscustomobject]@{ karantina = $kr; zincir = @(); revizyon = 0 }
    }
    $z = Manifest-Etkin-Zincir $m
    return [pscustomobject]@{ karantina = $null; zincir = $z; revizyon = $m.revision }
}
# Pilot ajan yeni iş için karantinadaysa { tur; neden }; değilse (ya da pilot değilse) $null
function Manifest-Rol-Karantina([string]$Id, [string]$Gorev = '') {
    if (-not (Manifest-Pilot-mi $Id)) { return $null }
    $g = $Gorev; if (-not $PSBoundParameters.ContainsKey('Gorev')) { $g = Manifest-Aktif-Gorev }
    $devam = $null; if ($g) { $devam = Manifest-Ajan $Id $g }
    if ($devam -and $devam.enabled) { return $null }   # başlamış iş kendi revizyonuyla sürer
    $m = Manifest-Ajan $Id
    if ($m -and -not $m.enabled) { return [pscustomobject]@{ tur = 'kapali'; neden = 'ajan devre dışı' } }
    return (Manifest-Karantina $Id)
}
# Pilot ajanın eski görünümdeki kadro üyesi (görevde sabitlenmiş revizyon önce); pilot değilse ya da karantinadaysa $null
function Manifest-Pilot-Uye([string]$Id) {
    if (-not (Manifest-Pilot-mi $Id)) { return $null }
    $m = Manifest-Ajan $Id (Manifest-Aktif-Gorev)
    if (-not $m) { return $null }
    $u = Manifest-Eski-Uye $m
    $k = Manifest-Json-Dosya (Join-Path (Manifest-Veri-Koku) 'kadro.json')
    $eski = @($k.uyeler | Where-Object { [string]$_.anahtar -ceq $Id } | Select-Object -First 1)
    if ($eski.Count) { return (Manifest-Yetki-Tavani $u $eski[0]) }
    return $u
}
# Manifest yetkiyi kadrodakinden yükseltemez (oku < yaz < tam): $Uye'nin yetkisi $Kadrodaki'ninkinden yüksekse onunkine indirilir
function Manifest-Yetki-Tavani($Uye, $Kadrodaki) {
    if (-not $Uye -or -not $Kadrodaki) { return $Uye }
    $sira = @{ oku = 0; yaz = 1; tam = 2 }
    $y = [string](Manifest-Ozellik $Uye 'yetki'); $k = [string](Manifest-Ozellik $Kadrodaki 'yetki')
    if ($y -ceq $k) { return $Uye }
    $yr = 3; if ($sira.ContainsKey($y)) { $yr = $sira[$y] }
    $kr = 0; if ($sira.ContainsKey($k)) { $kr = $sira[$k] }
    if ($yr -le $kr -and $sira.ContainsKey($y)) { return $Uye }
    Manifest-Gunluk "Ajan manifesti yetkiyi yükseltemez: $($Uye.anahtar) '$y' istedi, kadrodaki '$k' kullanılıyor" 'UYARI'
    if ($Kadrodaki.PSObject.Properties['yetki']) { $Uye | Add-Member -Force -NotePropertyName yetki -NotePropertyValue $k }
    elseif ($Uye.PSObject.Properties['yetki']) { $Uye.PSObject.Properties.Remove('yetki') }
    return $Uye
}
# Kadro listesindeki pilot ajanları manifestin eski görünümüyle değiştirir (karantinadakiler kadro.json'daki haliyle kalır)
function Manifest-Uyeleri-Birlestir($Uyeler) {
    $pilot = @((Manifest-Ayari).pilot)
    if (-not $pilot.Count) { return $Uyeler }
    foreach ($u in @($Uyeler)) {
        if ($u -and $pilot -ccontains [string]$u.anahtar) {
            $e = Manifest-Pilot-Uye ([string]$u.anahtar)
            if ($e) { Manifest-Yetki-Tavani $e $u; continue }
        }
        $u
    }
}
# Panel karakter kartı için salt bilgi
function Manifest-Karakter-Bilgisi([string]$Id) {
    if (-not (Manifest-Pilot-mi $Id)) { return $null }
    $m = Manifest-Ajan $Id
    $kr = $null; if (-not $m) { $kr = Manifest-Karantina $Id }
    $o = [ordered]@{ pilot = $true; karantina = $null; revizyon = 0; genel = $null }
    if ($kr) { $o.karantina = [ordered]@{ tur = [string]$kr.tur; neden = [string]$kr.neden; zaman = [string]$kr.zaman } }
    if ($m) { $o.revizyon = $m.revision; $o.genel = Manifest-Genel-Gorunum $m }
    return $o
}

# ---------------------------------------------------------------- aktarım (importer): kadro.json + ayarlar.json > roller + kat mirası
# Katın kadro üyeleri ve etkin roller kaynağı (Ayarlari-Yukle: katın dosyasında roller bloğu yoksa ana kattan gelir)
function Manifest-Kat-Kaynagi([string]$KatKoku) {
    $kodK = Manifest-Kod-Koku
    $kadro = $null; $ayar = $null
    $kadro = Manifest-Json-Dosya (Join-Path $KatKoku 'kadro.json')
    $ayar = Manifest-Json-Dosya (Join-Path $KatKoku 'ayarlar.json')
    $katR = $null; $mirasR = $null
    if ($ayar -and $ayar.PSObject.Properties['roller'] -and $null -ne $ayar.roller) { $katR = $ayar.roller }
    elseif ([IO.Path]::GetFullPath($KatKoku).TrimEnd('\') -ne [IO.Path]::GetFullPath($kodK).TrimEnd('\')) {
        $ana = Manifest-Json-Dosya (Join-Path $kodK 'ayarlar.json')
        if ($ana -and $ana.PSObject.Properties['roller']) { $mirasR = $ana.roller }
    }
    $uyeler = @(); if ($kadro) { $uyeler = @($kadro.uyeler | Where-Object { $_ -and $_.anahtar }) }
    return [pscustomobject]@{ uyeler = $uyeler; kat_roller = $katR; miras_roller = $mirasR }
}
# Kadro üyesinden manifest üretir. Dönüş: { manifest; hata }
function Manifest-Uyeden($Uye, $Kaynak, [string]$KatId) {
    $id = [string]$Uye.anahtar
    $zincir = $null; $rk = ''; $girdi = $null
    if ($Kaynak.kat_roller -and $Kaynak.kat_roller.PSObject.Properties[$id]) { $girdi = @($Kaynak.kat_roller.PSObject.Properties[$id].Value); $rk = 'kat' }
    elseif ($Kaynak.miras_roller -and $Kaynak.miras_roller.PSObject.Properties[$id]) { $girdi = @($Kaynak.miras_roller.PSObject.Properties[$id].Value); $rk = 'miras' }
    $ar = Manifest-Ozellik $Uye 'araclar'
    if ($rk) { $zincir = @($girdi | Where-Object { $_ }) } elseif ($null -ne $ar) { $zincir = @($ar | Where-Object { $_ }); $rk = 'kadro' }
    if (-not $zincir -or -not @($zincir).Count) { return @{ manifest = $null; hata = 'model zinciri yok (eski yolda kalır)' } }
    $sira = Manifest-Ad-Listesi $Uye
    $esl = New-Object Collections.Generic.List[string]
    $kalan = [ordered]@{}
    foreach ($p in $Uye.PSObject.Properties) { if ($p.Name -cne 'anahtar') { $kalan[$p.Name] = $p.Value } }
    $al = { param($ad) $v = Manifest-Ozellik $Uye $ad; if ($v -is [string] -and $v.Trim()) { return $v }; return $null }
    $baslik = & $al 'ad'
    if ($baslik -and (Manifest-Uzunluk $baslik) -le 100) { $kalan.Remove('ad') } else { $baslik = $id; $esl.Add('ad') }
    $dep = & $al 'departman'
    if ($dep -and (Manifest-Uzunluk $dep) -le 100) { $kalan.Remove('departman') } else { $dep = 'Genel'; $esl.Add('departman') }
    $renk = & $al 'renk'
    if ($renk -and $renk -cmatch '^#[0-9A-Fa-f]{6}\z') { $kalan.Remove('renk') } else { $renk = '#64748b'; $esl.Add('renk') }
    $istem = & $al 'istem'
    $prompt = [ordered]@{}
    if ($istem) {
        if ((Manifest-Uzunluk $istem) -gt 180) { return @{ manifest = $null; hata = 'istem yolu çok uzun' } }
        $prompt.file_ref = $istem; $kalan.Remove('istem')
    } else {
        $esl.Add('istem')
        $uz = & $al 'uzmanlik'
        if ($uz -and (Manifest-Uzunluk $uz) -le 32000) { $prompt.inline = $uz; $kalan.Remove('uzmanlik') } else { $prompt.inline = $baslik; $esl.Add('uzmanlik') }
    }
    $lg = [ordered]@{ uye = [pscustomobject]$kalan; alan_sirasi = @($sira); eslenmeyen = @($esl.ToArray()); roller = $rk }
    if ($rk -ne 'kadro') { $lg.roller_girdisi = @($girdi) }
    $m = [ordered]@{
        schema_version = 1; id = $id; revision = 1; floor_id = $KatId; title = $baslik; department = $dep; enabled = $true
        appearance = [pscustomobject][ordered]@{ sprite_ref = 'human.standard'; shirt_color = $renk; accessory_refs = @() }
        capabilities = @()
        execution = [pscustomobject][ordered]@{ executor_ref = 'ofis.motor'; provider_chain = (Manifest-Zincirden $zincir); tool_refs = @(); secret_refs = @() }
        prompt = [pscustomobject]$prompt
        scene = [pscustomobject][ordered]@{ station_ref = "desk.$id"; routine_ref = 'office.standard'; speed_tiles_per_second = 1.5; manual_lease_seconds = 15 }
        legacy = [pscustomobject]$lg
    }
    # Dosyaya yazılıp okunduğu biçime getir (doğrulama ve karşılaştırma ConvertFrom-Json nesneleriyle yapılır)
    return @{ manifest = (([pscustomobject]$m) | ConvertTo-Json -Depth 20 | ConvertFrom-Json); hata = '' }
}
function Manifest-Json-Metni($M) { return (($M | ConvertTo-Json -Depth 20) + "`n") }
# Kilit adı Local\ kapsamındadır: yalnız aynı Windows oturumundaki süreçler aynı Mutex'i görür. Bu, panelin (ofis\ofis.ps1) ve
# döngünün (ekip.ps1 / paralel hatlar) aynı kullanıcı oturumunda çalıştığı varsayımına dayanır (ofis bugün böyle başlatılır).
# Farklı oturumlardan (ör. hizmet olarak çalışan host, A2+) aynı klasöre yazılacaksa Global\ kapsamı gerekir; bu turda geçilmedi.
function Manifest-Kilit-Adi([string]$Klasor) {
    $sha = [Security.Cryptography.SHA1]::Create()
    try { $b = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($Klasor).TrimEnd('\').ToLowerInvariant())) } finally { $sha.Dispose() }
    return 'Local\AIEkipManifest_' + ((@($b[0..7]) | ForEach-Object { $_.ToString('x2') }) -join '')
}
function Manifest-Kilit-Al([string]$Klasor, [int]$Ms = 10000) {
    $mtx = New-Object Threading.Mutex($false, (Manifest-Kilit-Adi $Klasor))
    $alindi = $false
    try { $alindi = $mtx.WaitOne($Ms) } catch [Threading.AbandonedMutexException] { $alindi = $true }
    if (-not $alindi) { $mtx.Dispose(); throw 'HTTP:409:Manifest yazıcısı meşgul; az sonra yeniden dene' }
    $script:ManifestKilitDerinlik++
    return $mtx
}
function Manifest-Kilit-Birak($Mtx) { if ($Mtx) { $script:ManifestKilitDerinlik = [Math]::Max(0, $script:ManifestKilitDerinlik - 1); try { $Mtx.ReleaseMutex() } catch {}; $Mtx.Dispose() } }
# Bir katın kadrosunu manifest dosyalarına aktarır; kaynakları değiştirmez. Dönüş: [{ kat; id; durum (yazildi|mevcut|gecersiz|atlandi); neden }]
function Manifest-Kat-Aktar([string]$KatKoku, [string]$KatId, [string]$Hedef = '', [bool]$Uzerine = $false) {
    foreach ($k in @(Manifest-Katlar)) { if ([string]$k.id -ceq $KatId -and $k.gizli -eq $true) { return , @() } }
    if (-not $Hedef) { $Hedef = Manifest-Klasoru $KatKoku }
    $rapor = New-Object Collections.Generic.List[object]
    $kaynak = Manifest-Kat-Kaynagi $KatKoku
    $baglam = Manifest-Baglam $KatKoku $KatId
    if (-not [IO.Directory]::Exists($Hedef)) { [void][IO.Directory]::CreateDirectory($Hedef) }
    $mtx = Manifest-Kilit-Al $Hedef
    try {
        foreach ($u in @($kaynak.uyeler)) {
            $id = [string]$u.anahtar
            $r = Manifest-Uyeden $u $kaynak $KatId
            if (-not $r.manifest) { $rapor.Add([pscustomobject]@{ kat = $KatId; id = $id; durum = 'atlandi'; neden = $r.hata }); continue }
            $v = Manifest-Dogrula $r.manifest $id $baglam
            if (-not $v.gecerli) { $rapor.Add([pscustomobject]@{ kat = $KatId; id = $id; durum = 'gecersiz'; neden = "$($v.tur): $($v.neden)" }); continue }
            $yol = Join-Path $Hedef "$id.json"
            if ([IO.File]::Exists($yol) -and -not $Uzerine) { $rapor.Add([pscustomobject]@{ kat = $KatId; id = $id; durum = 'mevcut'; neden = '' }); continue }
            Manifest-Atomik-Yaz $yol (Manifest-Json-Metni $r.manifest)
            $rapor.Add([pscustomobject]@{ kat = $KatId; id = $id; durum = 'yazildi'; neden = '' })
        }
    } finally { Manifest-Kilit-Birak $mtx }
    return , $rapor.ToArray()
}
# Bütün gizli olmayan ekip katlarını aktarır. -Hedef verilirse <Hedef>\<kat>\, verilmezse her katın kendi manifest klasörü.
function Manifest-Aktar([string]$Hedef = '', [switch]$Uzerine) {
    $kayitlar = New-Object Collections.Generic.List[object]
    $gizli = 0
    foreach ($k in @(Manifest-Katlar)) {
        if ($k.gizli -eq $true) { $gizli++; continue }
        if ([string]$k.tur -and [string]$k.tur -ne 'ekip') { continue }
        $kid = [string]$k.id; $kk = Manifest-Kat-Koku $k
        if (-not [IO.File]::Exists((Join-Path $kk 'kadro.json'))) { continue }
        $h = ''; if ($Hedef) { $h = Join-Path $Hedef $kid }
        foreach ($r in (Manifest-Kat-Aktar $kk $kid $h ([bool]$Uzerine))) { $kayitlar.Add($r) }
    }
    return [pscustomobject]@{ kayitlar = $kayitlar.ToArray(); gizli_atlanan = $gizli }
}
# Gidiş-dönüş: her üye için manifest -> eski görünüm, kaynakla alan alan (JSON) karşılaştırılır. Pilot öncesi / sonrası %100 eşleşme kanıtı.
function Manifest-Gidis-Donus([string]$KatKoku, [string]$KatId) {
    $kaynak = Manifest-Kat-Kaynagi $KatKoku
    $toplam = 0; $eslesen = 0; $farklar = New-Object Collections.Generic.List[string]; $alan = 0
    foreach ($u in @($kaynak.uyeler)) {
        $id = [string]$u.anahtar
        $r = Manifest-Uyeden $u $kaynak $KatId
        if (-not $r.manifest) { continue }
        $toplam++
        $eski = Manifest-Eski-Uye $r.manifest
        $ok = (($u | ConvertTo-Json -Depth 10 -Compress) -ceq ($eski | ConvertTo-Json -Depth 10 -Compress))
        $alan += @($u.PSObject.Properties).Count
        $ez = Manifest-Eski-Zincir $r.manifest
        $kz = $null
        if ($kaynak.kat_roller -and $kaynak.kat_roller.PSObject.Properties[$id]) { $kz = @($kaynak.kat_roller.PSObject.Properties[$id].Value) }
        elseif ($kaynak.miras_roller -and $kaynak.miras_roller.PSObject.Properties[$id]) { $kz = @($kaynak.miras_roller.PSObject.Properties[$id].Value) }
        if ($null -eq $kz) { if ($null -ne $ez) { $ok = $false } }
        elseif ($null -eq $ez -or ((ConvertTo-Json -InputObject @($kz) -Depth 10 -Compress) -cne (ConvertTo-Json -InputObject @($ez) -Depth 10 -Compress))) { $ok = $false }
        if ($ok) { $eslesen++ } else { $farklar.Add($id) }
    }
    return [pscustomobject]@{ kat = $KatId; toplam = $toplam; eslesen = $eslesen; alan = $alan; farklar = $farklar.ToArray() }
}

# ---------------------------------------------------------------- tek yazıcı
# Katın kendi ayarlar.json'undaki roller bloğunda bir girdiyi değiştirir / siler (dosyanın geri kalanına dokunmaz)
function Manifest-Roller-Blogu-Metni($Roller) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append("{`r`n")
    $adlar = @($Roller.PSObject.Properties | ForEach-Object { $_.Name })
    for ($i = 0; $i -lt $adlar.Count; $i++) {
        $ad = $adlar[$i]
        [void]$sb.Append(('    "{0}": [' -f $ad) + "`r`n")
        $girisler = @($Roller.PSObject.Properties[$ad].Value | Where-Object { $_ })
        for ($j = 0; $j -lt $girisler.Count; $j++) {
            $son = ''; if ($j -lt $girisler.Count - 1) { $son = ',' }
            [void]$sb.Append('      ' + ($girisler[$j] | ConvertTo-Json -Depth 5 -Compress) + $son + "`r`n")
        }
        $son = ''; if ($i -lt $adlar.Count - 1) { $son = ',' }
        [void]$sb.Append('    ]' + $son + "`r`n")
    }
    [void]$sb.Append('  }')
    return $sb.ToString()
}
# "roller" değerinin metindeki aralığı: @{ bas; son } (son hariç); değer { ... } ya da null. Yoksa $null; kapanmıyorsa hata.
function Manifest-Roller-Araligi([string]$Metin) {
    $m = [regex]::Match($Metin, '"roller"\s*:\s*(?=[\{n])')
    if (-not $m.Success) { return $null }
    $bas = $m.Index + $m.Length
    if ($Metin[$bas] -ne '{') {
        if ($Metin.Length -ge $bas + 4 -and $Metin.Substring($bas, 4) -ceq 'null') { return @{ bas = $bas; son = $bas + 4 } }
        return $null
    }
    $derinlik = 0; $tirnak = $false; $son = -1
    for ($i = $bas; $i -lt $Metin.Length; $i++) {
        $c = $Metin[$i]
        if ($tirnak) { if ($c -eq '\') { $i++ } elseif ($c -eq '"') { $tirnak = $false }; continue }
        if ($c -eq '"') { $tirnak = $true } elseif ($c -eq '{') { $derinlik++ } elseif ($c -eq '}') { $derinlik--; if ($derinlik -eq 0) { $son = $i; break } }
    }
    if ($son -lt 0) { throw 'HTTP:500:ayarlar.json "roller" bloğu kapanmıyor' }
    return @{ bas = $bas; son = $son + 1 }
}
function Manifest-Roller-Blogu-Degistir([string]$Metin, [string]$Blok) {
    $a = Manifest-Roller-Araligi $Metin
    if (-not $a) { throw 'HTTP:500:ayarlar.json içinde "roller" bulunamadı' }
    return $Metin.Substring(0, $a.bas) + $Blok + $Metin.Substring($a.son)
}
# roller bloğu olmayan ayarlar.json'a bloğu kök nesnenin başına metin olarak ekler (dosyanın geri kalanı bayt bayt aynı kalır;
# böylece yazım işlemi geri alınırken yalnız bu ek çıkarılır, bkz. Manifest-Roller-Geri-Metin)
$script:ManifestRollerEkOnu = "`r`n  `"roller`": "
function Manifest-Roller-Ekle([string]$Metin, [string]$Blok) {
    $i = $Metin.IndexOf('{')
    if ($i -lt 0) { throw 'HTTP:500:ayarlar.json bir JSON nesnesi değil' }
    $virgul = ','; if ($Metin.Substring($i + 1).TrimStart().StartsWith('}')) { $virgul = '' }
    return $Metin.Substring(0, $i + 1) + $script:ManifestRollerEkOnu + $Blok + $virgul + $Metin.Substring($i + 1)
}
# Yazım işleminin geri alınması: yeni ayarlar metninden önceki metni üretir. $OnceDeger: önceki "roller" değerinin metni
# ({...} ya da null); $null ise önceki dosyada roller yoktu (Manifest-Roller-Ekle'nin eki çıkarılır). Üretilemezse $null.
function Manifest-Roller-Geri-Metin([string]$Metin, $OnceDeger) {
    $a = Manifest-Roller-Araligi $Metin
    if (-not $a) { return $null }
    if ($null -ne $OnceDeger) { return $Metin.Substring(0, $a.bas) + [string]$OnceDeger + $Metin.Substring($a.son) }
    $i = $Metin.IndexOf('{')
    $on = $script:ManifestRollerEkOnu
    if ($i -lt 0 -or $a.bas -ne $i + 1 + $on.Length -or $Metin.Substring($i + 1, $on.Length) -cne $on) { return $null }
    $son = $a.son; if ($son -lt $Metin.Length -and $Metin[$son] -eq ',') { $son++ }
    return $Metin.Substring(0, $i + 1) + $Metin.Substring($son)
}
function Manifest-Roller-Var-mi([string]$AyarYolu) {
    try { $t = Manifest-Metin-Oku $AyarYolu; if (-not $t) { return $false }; $a = $t | ConvertFrom-Json; return [bool]($a.PSObject.Properties['roller'] -and $null -ne $a.roller) } catch { return $false }
}
# Yeni ayarlar.json metni; değişiklik yoksa $null (yazım işlemi bu dosyayı atlar)
function Manifest-Roller-Metni([string]$AyarYolu, [string]$Id, $Zincir) {
    [void](Manifest-Json-Dosya $AyarYolu -LegacyOnly)
    $metin = Manifest-Metin-Oku $AyarYolu
    if (-not $metin) { if ($null -eq $Zincir) { return $null }; throw 'HTTP:409:Katın ayarlar.json dosyası yok' }
    $ayar = $metin | ConvertFrom-Json
    $ekBlok = $false
    $kokteVar = [bool]$ayar.PSObject.Properties['roller']
    if (-not $kokteVar -or $null -eq $ayar.roller) {
        if ($null -eq $Zincir) { return $null }
        # İlk kat düzenlemesinde mirasın diğer rollerini de koruyarak yerel blok oluştur.
        $ana = Manifest-Json-Dosya (Join-Path (Manifest-Kod-Koku) 'ayarlar.json')
        $r = [pscustomobject]@{}
        if ($ana -and $ana.roller) { $r = $ana.roller | ConvertTo-Json -Depth 10 | ConvertFrom-Json }
        $ayar | Add-Member -Force -NotePropertyName roller -NotePropertyValue $r
        $ekBlok = $true
    }
    $r = $ayar.roller
    if ($null -eq $Zincir) {
        if (-not $r.PSObject.Properties[$Id]) { return $null }
        $r.PSObject.Properties.Remove($Id)
    } elseif ($r.PSObject.Properties[$Id]) { $r.PSObject.Properties[$Id].Value = @($Zincir) }
    else { $r | Add-Member -NotePropertyName $Id -NotePropertyValue @($Zincir) }
    # Dosyanın yalnız roller bloğu metin olarak değişir (yoksa başa eklenir): işlem kaydı bu bloğun önceki halini tutar
    $blok = Manifest-Roller-Blogu-Metni $r
    if (-not $kokteVar) { $yeni = Manifest-Roller-Ekle $metin $blok }
    else { $yeni = Manifest-Roller-Blogu-Degistir $metin $blok }
    $kontrol = $yeni | ConvertFrom-Json
    if (-not $kontrol.PSObject.Properties['roller'] -or $null -eq $kontrol.roller) { throw 'HTTP:500:Yeni ayarlar doğrulanamadı' }
    if ([bool]$kontrol.roller.PSObject.Properties[$Id] -ne ($null -ne $Zincir)) { throw 'HTTP:500:Yeni ayarlar doğrulanamadı (roller bloğu)' }
    return [string]$yeni
}
# Yeni kadro.json metni (üye yerinde değiştirilir ya da sona eklenir; yetki kadrodakinden yükseltilemez)
function Manifest-Kadro-Metni([string]$KadroYolu, $Uye) {
    $k = Manifest-Json-Dosya $KadroYolu -LegacyOnly
    if (-not $k) { $k = [pscustomobject][ordered]@{ surum = 1; uyeler = @() } }
    $liste = @(); $bulundu = $false
    foreach ($u in @($k.uyeler)) {
        if ($u -and [string]$u.anahtar -ceq [string]$Uye.anahtar) { $liste += (Manifest-Yetki-Tavani $Uye $u); $bulundu = $true } else { $liste += $u }
    }
    if (-not $bulundu) { $liste += $Uye }
    if ($k.PSObject.Properties['uyeler']) { $k.uyeler = $liste } else { $k | Add-Member -NotePropertyName uyeler -NotePropertyValue $liste }
    return [string]($k | ConvertTo-Json -Depth 10)
}

# ---------------------------------------------------------------- yazım işlemi (manifest + kadro.json + ayarlar.json birlikte)
# Üç dosya tek tek atomik yazılır; birlikte tutarlılık işlem kaydıyla sağlanır:
#   1) Bütün yeni metinler bellekte hazırlanıp doğrulanır (hata olursa hiçbir dosyaya dokunulmaz).
#   2) <manifest klasörü>\.islem\<id>.json: manifest ve kadro.json için önceki baytlar (base64), ayarlar.json için yalnız
#      roller bloğunun önceki hali (dosyanın sır taşıyabilecek diğer blokları kopyalanmaz) + önceki / yeni SHA256, atomik yazılır.
#   3) Dosyalar sırayla atomik yazılır. 4) İşlem kaydı silinir: kayıt silindiği an işlem tamamlanmıştır (commit noktası).
# Yazımda hata olursa aynı çağrı geri alır; süreç kesilirse kayıt kalır ve kilidi alan ilk okuyucu ya da yazıcı geri alır
# (Manifest-Islem-Kurtar). Geri alma dosyayı yalnız içeriği hâlâ bu işlemin yazdığı haldeyse eski baytlarına döndürür; başka
# bir yazıcı değiştirdiyse dokunmaz ve günlüğe yazar. Kayıt dururken okuyucular o ajanın manifestinde son iyi revizyonu tutar.
function Manifest-Bayt-Oku([string]$Yol) {
    if (-not [IO.File]::Exists($Yol)) { return $null }
    $fs = New-Object IO.FileStream($Yol, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms); return , $ms.ToArray() } finally { $fs.Dispose() }
}
function Manifest-Sha([byte[]]$Bayt) {
    if ($null -eq $Bayt) { return '' }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash($Bayt) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sha.Dispose() }
}
function Manifest-Metin-Baytlari([string]$Metin) {
    $p = $script:ManifestUtf8.GetPreamble(); $g = $script:ManifestUtf8.GetBytes($Metin)
    if (-not $p.Length) { return , $g }
    $b = New-Object byte[] ($p.Length + $g.Length); [Array]::Copy($p, $b, $p.Length); [Array]::Copy($g, 0, $b, $p.Length, $g.Length)
    return , $b
}
# UTF-8 baytları -> @{ bom; metin } ve tersi (roller kipindeki geri alma bu ikisiyle bayt bayt aynı dosyayı üretir)
function Manifest-Bayt-Coz([byte[]]$Bayt) {
    $bom = ($Bayt.Length -ge 3 -and $Bayt[0] -eq 0xEF -and $Bayt[1] -eq 0xBB -and $Bayt[2] -eq 0xBF)
    $o = 0; if ($bom) { $o = 3 }
    return @{ bom = $bom; metin = $script:ManifestUtf8.GetString($Bayt, $o, $Bayt.Length - $o) }
}
function Manifest-Bayt-Kur([string]$Metin, [bool]$Bom) {
    $g = $script:ManifestUtf8.GetBytes($Metin)
    if (-not $Bom) { return , $g }
    $b = New-Object byte[] ($g.Length + 3); $b[0] = 0xEF; $b[1] = 0xBB; $b[2] = 0xBF; [Array]::Copy($g, 0, $b, 3, $g.Length)
    return , $b
}
# roller kipindeki kayıt girdisinden ve şimdiki dosya baytlarından önceki baytları üretir; üretilemez ya da SHA256 tutmazsa $null
function Manifest-Roller-Once-Bayt($Girdi, [byte[]]$Simdiki) {
    if ($null -eq $Simdiki) { return $null }
    $c = Manifest-Bayt-Coz $Simdiki
    $eski = Manifest-Roller-Geri-Metin $c.metin $Girdi.once_deger
    if ($null -eq $eski) { return $null }
    $b = Manifest-Bayt-Kur $eski ([bool]$Girdi.once_bom)
    if ((Manifest-Sha $b) -cne [string]$Girdi.once_sha) { return $null }
    return , $b
}
function Manifest-Atomik-Bayt-Yaz([string]$Yol, [byte[]]$Bayt) {
    $tmp = '{0}.{1}.{2}.tmp' -f $Yol, $PID, [guid]::NewGuid().ToString('N').Substring(0, 8)
    for ($i = 0; ; $i++) {
        try {
            [IO.File]::WriteAllBytes($tmp, $Bayt)
            if ([IO.File]::Exists($Yol)) { [IO.File]::Replace($tmp, $Yol, "$Yol.bak") } else { [IO.File]::Move($tmp, $Yol) }
            return
        } catch [IO.IOException], [UnauthorizedAccessException] {
            if ($i -ge 6) { try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}; throw }
            Start-Sleep -Milliseconds (50 * ($i + 1))
        }
    }
}
function Manifest-Islem-Klasoru([string]$Klasor) { return (Join-Path $Klasor '.islem') }
function Manifest-Islem-Kayitlari([string]$Klasor) {
    $dir = Manifest-Islem-Klasoru $Klasor
    if (-not [IO.Directory]::Exists($dir)) { return @() }
    return @([IO.Directory]::GetFiles($dir) | Where-Object { [IO.Path]::GetFileName($_).EndsWith('.json', [StringComparison]::Ordinal) })
}
function Manifest-Hata-Noktasi([int]$No) {
    $h = $script:ManifestHataEnjekte
    if (-not $h -or [int]$h.adim -ne $No) { return }
    if ([string]$h.tur -eq 'kesinti') { [Environment]::Exit(97) }
    throw "enjekte yazım hatası (adım $No)"
}
# Bir işlem kaydını geri alır (kilit altında çağrılır). Dönüş: { geri_alinan; dokunulmayan; cakisan }
function Manifest-Islem-Geri([string]$KayitYolu) {
    $o = [pscustomobject]@{ geri_alinan = 0; dokunulmayan = 0; cakisan = 0 }
    $kayit = $null
    try { $kayit = (Manifest-Metin-Oku $KayitYolu) | ConvertFrom-Json -ErrorAction Stop } catch { $kayit = $null }
    if ($kayit -and $kayit.dosyalar) {
        foreach ($f in @($kayit.dosyalar)) {
            $yol = [string]$f.yol
            $simdiBayt = Manifest-Bayt-Oku $yol
            $simdi = Manifest-Sha $simdiBayt
            if ($simdi -ceq [string]$f.once_sha) { $o.dokunulmayan++; continue }
            if ($simdi -cne [string]$f.yeni_sha) {
                $o.cakisan++
                Manifest-Gunluk "Manifest işlemi geri alınırken dosya başka bir yazıcıyca değişmiş, dokunulmadı: $([IO.Path]::GetFileName($yol))" 'UYARI'
                continue
            }
            if ($f.vardi -ne $true) { [IO.File]::Delete($yol) }
            elseif ([string]$f.kip -eq 'roller') {
                # ayarlar.json: kayıtta dosyanın tamamı değil yalnız önceki roller değeri vardır (sır alanları kopyalanmaz)
                $eski = Manifest-Roller-Once-Bayt $f $simdiBayt
                if ($null -eq $eski) {
                    $o.cakisan++
                    Manifest-Gunluk "Manifest işlemi geri alınırken roller bloğu eski haline getirilemedi, dokunulmadı: $([IO.Path]::GetFileName($yol))" 'HATA'
                    continue
                }
                Manifest-Atomik-Bayt-Yaz $yol $eski
            }
            else { Manifest-Atomik-Bayt-Yaz $yol ([Convert]::FromBase64String([string]$f.once)) }
            $o.geri_alinan++
        }
    }
    # Kayıt ayrıştırılamıyorsa hiçbir dosya yazılmamıştır (kayıt dosyalardan önce atomik yazılır)
    try { [IO.File]::Delete($KayitYolu) } catch {}
    return $o
}
# Yarım kalmış işlemleri geri alır; çağıran klasör kilidini tutmalıdır
function Manifest-Islem-Kurtar([string]$Klasor) {
    foreach ($k in @(Manifest-Islem-Kayitlari $Klasor)) {
        $r = Manifest-Islem-Geri $k
        $id = [IO.Path]::GetFileNameWithoutExtension($k)
        $kd = $script:ManifestOnbellek[$Klasor.ToLowerInvariant()]
        if ($kd) { $kd.imzalar.Remove($id) }
        Manifest-Gunluk "Yarım kalmış manifest yazımı geri alındı: $id ($($r.geri_alinan) dosya geri, $($r.cakisan) çakışma)" 'UYARI'
    }
}
# Okuyucular için: kayıt varsa kilidi beklemeden almayı dener; alırsa (yazıcı yok, süreç kesilmiş) geri alır.
# Dönüş: hâlâ süren işlemlerin ajan kimlikleri (okuyucu bunları bu turda yeniden okumaz)
function Manifest-Islem-Yokla([string]$Klasor) {
    $kayitlar = @(Manifest-Islem-Kayitlari $Klasor)
    if (-not $kayitlar.Count) { return @() }
    $kimlikler = @($kayitlar | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
    if ($script:ManifestKilitDerinlik -gt 0) { return $kimlikler }
    $mtx = $null; $alindi = $false; $kurtarildi = $false
    try {
        $mtx = New-Object Threading.Mutex($false, (Manifest-Kilit-Adi $Klasor))
        try { $alindi = $mtx.WaitOne(0) } catch [Threading.AbandonedMutexException] { $alindi = $true }
        if ($alindi) { Manifest-Islem-Kurtar $Klasor; $kurtarildi = $true }
    } catch {
        Manifest-Gunluk "Yarım manifest yazımı geri alınamadı ($($_.Exception.Message)); sonraki çağrıda yeniden denenecek" 'UYARI'
    } finally {
        if ($mtx) { if ($alindi) { try { $mtx.ReleaseMutex() } catch {} }; $mtx.Dispose() }
    }
    if ($kurtarildi) { return @() }
    return $kimlikler
}
# Dosyaları ($Dosyalar: @{ yol; metin }, metin $null ise atlanır) tek işlem olarak yazar; hata olursa geri alıp yeniden fırlatır
function Manifest-Islem-Yaz([string]$Klasor, [string]$Id, $Dosyalar) {
    # Check every legacy-view target before creating a journal or writing any of the three files.
    foreach ($d in @($Dosyalar)) {
        if ($d -and $null -ne $d.metin -and @('kadro.json', 'ayarlar.json') -contains [IO.Path]::GetFileName([string]$d.yol)) {
            [void](Manifest-Json-Dosya $d.yol -LegacyOnly)
        }
    }
    $girdiler = New-Object Collections.Generic.List[object]
    foreach ($d in @($Dosyalar)) {
        if (-not $d -or $null -eq $d.metin) { continue }
        $once = Manifest-Bayt-Oku $d.yol
        $yeni = Manifest-Metin-Baytlari ([string]$d.metin)
        $g = [pscustomobject][ordered]@{
            yol = [IO.Path]::GetFullPath($d.yol); vardi = ($null -ne $once); kip = 'tam'
            once = $(if ($null -ne $once) { [Convert]::ToBase64String($once) } else { '' })
            once_bom = $false; once_deger = $null
            once_sha = (Manifest-Sha $once); yeni_sha = (Manifest-Sha $yeni); bayt = $yeni
        }
        if ([string]$d.parca -eq 'roller' -and $null -ne $once) {
            # ayarlar.json başka bloklarda sır taşıyabilir: kayda yalnız roller bloğunun önceki hali yazılır. Geri alma bu
            # bilgiyle önceki baytları bayt bayt üretebilmelidir; üretemiyorsa hiçbir dosyaya dokunmadan yazım reddedilir.
            $c = Manifest-Bayt-Coz $once
            $kokteVar = $false
            try { $kokteVar = [bool](($c.metin | ConvertFrom-Json).PSObject.Properties['roller']) } catch { $kokteVar = $false }
            $a = $null; if ($kokteVar) { $a = Manifest-Roller-Araligi $c.metin }
            $g.kip = 'roller'; $g.once = ''; $g.once_bom = [bool]$c.bom
            $g.once_deger = $(if ($a) { $c.metin.Substring($a.bas, $a.son - $a.bas) } else { $null })
            if ($null -eq (Manifest-Roller-Once-Bayt $g $yeni)) { throw "HTTP:500:ayarlar.json için geri alınabilir yazım kaydı hazırlanamadı ($Id); hiçbir dosya değişmedi" }
        }
        $girdiler.Add($g)
    }
    $dir = Manifest-Islem-Klasoru $Klasor
    if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    $kayitYolu = Join-Path $dir "$Id.json"
    $kayit = [pscustomobject][ordered]@{
        surum = 1; id = $Id; pid = $PID; zaman = (Get-Date).ToString('o')
        dosyalar = @($girdiler | ForEach-Object {
            if ($_.kip -eq 'roller') { [pscustomobject][ordered]@{ yol = $_.yol; vardi = $_.vardi; kip = 'roller'; once_bom = $_.once_bom; once_deger = $_.once_deger; once_sha = $_.once_sha; yeni_sha = $_.yeni_sha } }
            else { [pscustomobject][ordered]@{ yol = $_.yol; vardi = $_.vardi; once = $_.once; once_sha = $_.once_sha; yeni_sha = $_.yeni_sha } }
        })
    }
    Manifest-Atomik-Yaz $kayitYolu (($kayit | ConvertTo-Json -Depth 6) + "`n")
    $no = 0
    try {
        foreach ($g in $girdiler) {
            $no++
            Manifest-Hata-Noktasi $no
            if ($g.once_sha -ceq $g.yeni_sha) { continue }
            Manifest-Atomik-Bayt-Yaz $g.yol $g.bayt
        }
        Manifest-Hata-Noktasi ($no + 1)
    } catch {
        $hata = $_.Exception.Message
        $r = $null
        try { $r = Manifest-Islem-Geri $kayitYolu } catch { Manifest-Gunluk "Manifest yazımı geri alınamadı: $Id ($($_.Exception.Message)); kayıt bir sonraki kilitte yeniden işlenecek" 'HATA' }
        $kd = $script:ManifestOnbellek[$Klasor.ToLowerInvariant()]; if ($kd) { $kd.imzalar.Remove($Id) }
        Manifest-Gunluk "Manifest yazımı tamamlanamadı, geri alındı: $Id ($hata)" 'UYARI'
        if ($hata.StartsWith('HTTP:')) { throw $hata }
        throw "HTTP:500:Manifest yazımı tamamlanamadı ve geri alındı ($Id): $hata"
    }
    try { [IO.File]::Delete($kayitYolu) } catch { throw "HTTP:500:Manifest işlem kaydı silinemedi ($Id); sonraki kilitte geri alınacak" }
}
# Tek yazıcı. Kip: -Manifest (tam manifest; yeni ya da onarım) | -Zincir (model zinciri) | -Sifirla (kadro varsayılan zincirine dön).
# Kilit altında: mevcut revizyon okunur, -BeklenenRevizyon (>= 0) uymazsa 'HTTP:409:...'; revizyon 1 artırılır; doğrulanır;
# geçici dosya + Replace ile yazılır; eski görünüm (kadro.json üyesi, ayarlar.json > roller) aynı kilit altında yeniden üretilir.
function Manifest-Yaz {
    param(
        [Parameter(Mandatory)][string]$Id,
        $Manifest = $null,
        $Zincir = $null,
        [switch]$Sifirla,
        [int]$BeklenenRevizyon = -1,
        [string]$KatKoku = '',
        [string]$KatId = '',
        [switch]$EskiGorunumYok
    )
    if ($Id -cnotmatch '^[a-z][a-z0-9-]{1,47}\z') { throw 'HTTP:400:Geçersiz ajan kimliği' }
    if (-not $KatKoku) { $KatKoku = Manifest-Veri-Koku }
    if (-not $KatId) { $KatId = Manifest-Kat-Kimligi }
    $klasor = Manifest-Klasoru $KatKoku
    if (-not [IO.Directory]::Exists($klasor)) { [void][IO.Directory]::CreateDirectory($klasor) }
    $baglam = Manifest-Baglam $KatKoku $KatId
    if ($baglam.katlar.ContainsKey($KatId) -and $baglam.katlar[$KatId]) { throw 'HTTP:403:Gizli kat manifestle yönetilmez' }
    $yol = Join-Path $klasor "$Id.json"
    $mtx = Manifest-Kilit-Al $klasor
    try {
        Manifest-Islem-Kurtar $klasor   # önceki yazıcı süreç işlem ortasında kesildiyse önce geri al
        $mevcut = $null; $mevcutRev = 0; $bozuk = $false
        if ([IO.File]::Exists($yol)) {
            $v = Manifest-Metin-Dogrula (Manifest-Metin-Oku $yol) $Id $baglam
            if ($v.gecerli) { $mevcut = $v.nesne; $mevcutRev = [int]$v.nesne.revision }
            else { $bozuk = $true; try { $mevcutRev = [int]$v.nesne.revision } catch { $mevcutRev = 0 } }
        }
        if ($BeklenenRevizyon -ge 0 -and $BeklenenRevizyon -ne $mevcutRev) { throw "HTTP:409:Revizyon uyuşmuyor (beklenen $BeklenenRevizyon, mevcut $mevcutRev); sayfayı yenileyip yeniden dene" }
        if ($null -ne $Manifest) {
            $yeni = ($Manifest | ConvertTo-Json -Depth 20 | ConvertFrom-Json)
        } else {
            $taban = $mevcut
            if (-not $taban) {
                if ($bozuk) { throw "HTTP:409:$Id manifesti karantinada; önce dosyayı düzelt" }
                $kaynak = Manifest-Kat-Kaynagi $KatKoku
                $uye = $null; foreach ($u in @($kaynak.uyeler)) { if ([string]$u.anahtar -ceq $Id) { $uye = $u } }
                if (-not $uye) { throw "HTTP:404:Kadroda böyle bir çalışan yok: $Id" }
                $r = Manifest-Uyeden $uye $kaynak $KatId
                if (-not $r.manifest) { throw "HTTP:400:$Id manifeste aktarılamadı: $($r.hata)" }
                $taban = $r.manifest
            }
            $yeni = ($taban | ConvertTo-Json -Depth 20 | ConvertFrom-Json)
            $lg = Manifest-Ozellik $yeni 'legacy'
            if (-not $lg) { $lg = [pscustomobject]@{ roller = 'kat' }; $yeni | Add-Member -NotePropertyName legacy -NotePropertyValue $lg }
            if ($Sifirla) {
                $ar = Manifest-Ozellik (Manifest-Ozellik $lg 'uye') 'araclar'
                if (-not @($ar | Where-Object { $_ }).Count) { throw 'HTTP:400:Bu rolün kadroda varsayılan zinciri yok; sıfırlanamaz' }
                $yeni.execution.provider_chain = (Manifest-Zincirden @($ar))
                $lg | Add-Member -Force -NotePropertyName roller -NotePropertyValue 'kadro'
                if ($lg.PSObject.Properties['roller_girdisi']) { $lg.PSObject.Properties.Remove('roller_girdisi') }
            } elseif ($null -ne $Zincir) {
                $yeni.execution.provider_chain = (Manifest-Zincirden @($Zincir))
                $lg | Add-Member -Force -NotePropertyName roller -NotePropertyValue 'kat'
                if ($lg.PSObject.Properties['roller_girdisi']) { $lg.PSObject.Properties.Remove('roller_girdisi') }
            }
        }
        if ($yeni.PSObject.Properties['revision']) { $yeni.revision = $mevcutRev + 1 } else { $yeni | Add-Member -NotePropertyName revision -NotePropertyValue ($mevcutRev + 1) }
        $v = Manifest-Dogrula $yeni $Id $baglam
        if (-not $v.gecerli) { throw "HTTP:400:Manifest geçersiz ($($v.tur)): $($v.neden)" }
        $rk = [string](Manifest-Ozellik (Manifest-Ozellik $yeni 'legacy') 'roller')
        $ayarYolu = Join-Path $KatKoku 'ayarlar.json'
        # Önce bütün yeni metinler hazırlanır (hata olursa hiçbir dosya değişmez), sonra tek işlem olarak yazılır
        $dosyalar = New-Object Collections.Generic.List[object]
        $dosyalar.Add(@{ yol = $yol; metin = (Manifest-Json-Metni $yeni) })
        if (-not $EskiGorunumYok) {
            $kadroYolu = Join-Path $KatKoku 'kadro.json'
            $dosyalar.Add(@{ yol = $kadroYolu; metin = (Manifest-Kadro-Metni $kadroYolu (Manifest-Eski-Uye $yeni)) })
            $ayarMetni = $null
            if ($rk -eq 'kat') { $ayarMetni = Manifest-Roller-Metni $ayarYolu $Id (Manifest-Eski-Zincir $yeni) }
            elseif ($rk -eq 'kadro') { $ayarMetni = Manifest-Roller-Metni $ayarYolu $Id $null }
            $dosyalar.Add(@{ yol = $ayarYolu; metin = $ayarMetni; parca = 'roller' })
        }
        Manifest-Islem-Yaz $klasor $Id $dosyalar.ToArray()
        Manifest-Gunluk "Ajan manifesti yazıldı: $Id (revizyon $($yeni.revision))"
        return $yeni
    } finally { Manifest-Kilit-Birak $mtx }
}
# İK işe alımı (yazıcı açıkken uzman.ps1 > Ise-Al): önce üyeden manifest üretilir ve Manifest-Yaz (yeni ajan, beklenen revizyon 0)
# çağrılır; talimat dosyası ancak bu yazım başarıyla döndükten sonra yazılır. Manifest üretilemez ya da yazılamazsa hata fırlatılır
# ve diskte artık talimat dosyası kalmaz. Talimat yolu manifestin doğrulanmış prompt.file_ref'idir (göreli, kat kökü içinde).
function Manifest-Ise-Al-Yaz($Uye, [string]$Talimat, [string]$KatKoku = '', [string]$KatId = '') {
    if (-not $KatKoku) { $KatKoku = Manifest-Veri-Koku }
    if (-not $KatId) { $KatId = Manifest-Kat-Kimligi }
    $kaynak = [pscustomobject]@{ uyeler = @($Uye); kat_roller = $null; miras_roller = $null }
    $aktarim = Manifest-Uyeden $Uye $kaynak $KatId
    if (-not $aktarim.manifest) { throw "HTTP:400:İK manifesti oluşturulamadı: $($aktarim.hata)" }
    $m = Manifest-Yaz -Id ([string]$Uye.anahtar) -Manifest $aktarim.manifest -BeklenenRevizyon 0 -KatKoku $KatKoku -KatId $KatId
    $ref = [string](Manifest-Ozellik $m.prompt 'file_ref')
    if ($ref) {
        $yol = Join-Path $KatKoku $ref
        $dir = Split-Path -Parent $yol
        if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        Manifest-Atomik-Yaz $yol $Talimat
    }
    return $m
}
