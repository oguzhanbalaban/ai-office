<#
sql.ps1 - SQL Server'a (-Sunucu ya da DAO_DB_SUNUCU) ana makineden sorgu çalıştırır (.NET SqlClient; kurulum gerekmez).

  .\sql.ps1 -Sorgu "SELECT COUNT(*) AS n FROM dbo.FactSales" [-Veritabani DWH] [-Kullanici okuyucu] [-Sunucu 192.0.2.50,1433]
  .\sql.ps1 -Dosya .\sql\dogrulama.sql [-Csv .\kanitlar\sonuc.csv]
  .\sql.ps1 -Sorgu "..." -Yaz        # DDL/DML için (varsayılan salt okunur: SELECT/WITH dışındakini reddeder)

Parola: DAO_DB_PAROLA ortam değişkeni (dosyaya yazma). Çok sonuç kümesi desteklenir; her küme tablo olarak yazılır.
'GO' satırları toplu iş ayırıcı olarak işlenir.
#>
param(
    [string]$Sorgu,
    [string]$Dosya,
    [string]$Sunucu = $env:DAO_DB_SUNUCU,
    [string]$Veritabani = 'master',
    [string]$Kullanici = $env:DAO_DB_KULLANICI,
    [string]$Csv,
    [int]$ZamanAsimiSn = 600,
    [int]$EnFazlaSatir = 200,
    [switch]$Yaz
)
$ErrorActionPreference = 'Stop'
if ($Dosya) { $Sorgu = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Dosya).Path) }
if (-not $Sorgu) { Write-Host 'Sorgu yok: -Sorgu ya da -Dosya ver.'; exit 2 }
if (-not $Sunucu -or -not $Kullanici) { Write-Host 'Server or login missing: use -Sunucu and -Kullanici, or set DAO_DB_SUNUCU and DAO_DB_KULLANICI.'; exit 2 }
$toplular = [regex]::Split($Sorgu, '(?im)^\s*GO\s*$') | Where-Object { $_.Trim() }
if (-not $Yaz) {
    # #0297: the whole batch is checked, not only its first word ("SELECT 1; DROP TABLE t", "WITH c AS (...) DELETE FROM c" and
    # "SELECT * INTO t" were accepted before). String and bracketed-name contents are removed first so a word inside a literal
    # does not refuse a real read. The check runs before the password check, so it needs no server.
    foreach ($t in $toplular) {
        $temiz = [regex]::Replace($t, "(?s)/\*.*?\*/|--[^\r\n]*|'(?:[^']|'')*'|\[[^\]]*\]|""[^""]*""", ' ').Trim()
        $ilk = $temiz -match '^(?i)(SELECT|WITH|SET\s+NOCOUNT|DECLARE|EXEC\s+sp_help\w*\b|EXEC\s+sp_columns\b)'
        $govde = [regex]::Replace($temiz, '(?i)^EXEC\s+sp_(help\w*|columns)\b', ' ')
        $yazan = $govde -match '(?i)\b(INSERT|UPDATE|DELETE|MERGE|DROP|ALTER|CREATE|TRUNCATE|EXEC|EXECUTE|SP_EXECUTESQL|GRANT|REVOKE|DENY|BACKUP|RESTORE|INTO|DBCC|SHUTDOWN|KILL|BULK|OPENROWSET|OPENQUERY|OPENDATASOURCE|RECONFIGURE|USE)\b'
        if (-not $ilk -or $yazan) {
            Write-Host 'Salt okunur kip: yalnızca SELECT/WITH çalışır. Değişiklik için -Yaz kullan.'; exit 2
        }
    }
}
if (-not $env:DAO_DB_PAROLA) { Write-Host 'Parola yok: DAO_DB_PAROLA ortam değişkenini ayarla.'; exit 5 }
$b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
$b['Data Source'] = $Sunucu; $b['Initial Catalog'] = $Veritabani; $b['User ID'] = $Kullanici
$b['Password'] = $env:DAO_DB_PAROLA; $b['TrustServerCertificate'] = $true; $b['Connect Timeout'] = 20
$bag = New-Object System.Data.SqlClient.SqlConnection $b.ConnectionString
try {
    $bag.Open()
    $tumu = New-Object System.Collections.Generic.List[object]
    foreach ($t in $toplular) {
        $k = $bag.CreateCommand(); $k.CommandText = $t; $k.CommandTimeout = $ZamanAsimiSn
        $o = $k.ExecuteReader()
        # DataTable.Load okuyucuyu bir sonraki sonuç kümesine kendisi geçirir (son kümede kapatır)
        while (-not $o.IsClosed) {
            if ($o.FieldCount -gt 0) {
                $tablo = New-Object System.Data.DataTable; $tablo.Load($o)
                $tumu.Add($tablo)
                Write-Host ("-- {0} satır" -f $tablo.Rows.Count)
                $tablo | Select-Object -First $EnFazlaSatir -Property ($tablo.Columns | ForEach-Object { $_.ColumnName }) | Format-Table -AutoSize | Out-String -Width 250 | Write-Host
            } else {
                Write-Host ("-- etkilenen satır: {0}" -f $o.RecordsAffected)
                if (-not $o.NextResult()) { break }
            }
        }
        if (-not $o.IsClosed) { $o.Close() }
    }
    if ($Csv -and $tumu.Count) {
        $tumu[0] | Select-Object -Property ($tumu[0].Columns | ForEach-Object { $_.ColumnName }) | Export-Csv -LiteralPath $Csv -NoTypeInformation -Encoding UTF8
        Write-Host "CSV: $Csv"
    }
} catch {
    Write-Host "HATA: $($_.Exception.Message)"; exit 1
} finally { $bag.Dispose() }
