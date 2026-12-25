# SAP toolkit

Small command line tools for the Data and Analytics team. They need your own SAP servers; describe them in `bilgi\sap-ortami.md`.
Run them from the floor folder:

```powershell
cd {KAT_KOKU}
. .\araclar\sap\parola-yukle.ps1        # connection data into this session, from your own file outside the repository
```

| Tool | What it does | Needs |
|---|---|---|
| `bo_rest.py` | BusinessObjects REST: sign-in test, CMS queries, universes, create and refresh Web Intelligence documents, export | Python 3, `DAO_BO_URL`, `DAO_BO_KULLANICI`, `DAO_BO_PAROLA` |
| `sql.ps1` | Queries on SQL Server; read-only unless `-Yaz` is given | `DAO_DB_SUNUCU`, `DAO_DB_KULLANICI`, `DAO_DB_PAROLA` |
| `sap-java.ps1` | Compiles and runs a Java program on BO-SERVER with the SAP Java SDKs | BO-SERVER as a VMware guest, `DAO_BO_YONETIM`, `DAO_BO_VMX` |
| `boe\BoeTool.java` | Creates folders and deletes the team's own objects (what REST cannot do) | `sap-java.ps1` |
| `unx\UnxBuilder.java` | Builds a UNX universe from a text definition, see `unx\ornek-groupo.unxspec` | `sap-java.ps1`, Semantic Layer Java SDK |

Examples:

```powershell
python -I araclar\sap\bo_rest.py ping
python -I araclar\sap\bo_rest.py sorgu "SELECT SI_ID, SI_NAME FROM CI_INFOOBJECTS WHERE SI_KIND='Webi'"
.\araclar\sap\sql.ps1 -Veritabani DWH -Sorgu "SELECT COUNT(*) AS n FROM dbo.FactSales"
.\araclar\sap\sap-java.ps1 -Kaynak .\araclar\sap\unx\UnxBuilder.java -Ek .\araclar\sap\unx\ornek-groupo.unxspec -Arguman ornek-groupo.unxspec
```

Rules: keep passwords in environment variables only; try new things in the test folders named in `bilgi\sap-ortami.md`; these tools were
used in one lab with BI 2025 and Data Services 4.3, so test each one in your environment first.
