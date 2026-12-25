<#
parola-yukle.ps1 - Puts the connection data of the toolkit into environment variables of THIS PowerShell session only.
It prints no value and writes no file. Call it with a leading dot:

  . .\araclar\sap\parola-yukle.ps1                    reads %USERPROFILE%\.ai-office\sap.env
  . .\araclar\sap\parola-yukle.ps1 -Dosya <file>      another file

The file belongs to you and stays outside the repository. One NAME=value per line, for example:

  DAO_BO_URL=http://192.0.2.11:8080/biprws
  DAO_BO_KULLANICI=Administrator
  DAO_BO_PAROLA=...
  DAO_DB_SUNUCU=192.0.2.11,1433
  DAO_DB_KULLANICI=...
  DAO_DB_PAROLA=...

Only names that begin with DAO_ are read. Restrict the file to your own Windows account.
#>
param([string]$Dosya = (Join-Path $env:USERPROFILE '.ai-office\sap.env'))
if (-not (Test-Path -LiteralPath $Dosya -PathType Leaf)) { Write-Host "Connection file not found: $Dosya" }
else {
    foreach ($daoSatir in [IO.File]::ReadAllLines($Dosya, [Text.Encoding]::UTF8)) {
        $daoM = [regex]::Match($daoSatir, '^\s*(DAO_[A-Z0-9_]+)\s*=\s*(.*?)\s*$')
        if ($daoM.Success) { [Environment]::SetEnvironmentVariable($daoM.Groups[1].Value, $daoM.Groups[2].Value, 'Process') }
    }
    Remove-Variable daoSatir, daoM -ErrorAction SilentlyContinue
}
foreach ($daoAd in @('DAO_BO_PAROLA', 'DAO_DB_PAROLA')) { if (-not [Environment]::GetEnvironmentVariable($daoAd, 'Process')) { Write-Host "$daoAd is empty." } }
Remove-Variable daoAd -ErrorAction SilentlyContinue
