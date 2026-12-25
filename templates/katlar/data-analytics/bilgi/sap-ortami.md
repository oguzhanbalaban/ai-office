# Your SAP environment (template)

The Data and Analytics team reads this file before every job. Replace the examples with your own servers.
Never write a password here: passwords stay in your own file, see `araclar\sap\parola-yukle.ps1`.

## Servers

| Name | Address | What runs there |
|---|---|---|
| BO-SERVER | 192.0.2.11 | SAP BusinessObjects BI: CMS 6400, Tomcat 8080 (CMC, BI launch pad, `/biprws`); SQL Server 1433 |
| DS-SERVER | 192.0.2.12 | SAP Data Services: Job Server, Management Console 8080, CMS 6400 |
| DB-SERVER | 192.0.2.13 | Source or warehouse database (for example SAP IQ 2638) |

Say here which server must be running first and who may start it.

## Allowed

- Reading: metadata, repository tables, report definitions.
- Writing: only in the test folders and test databases named here: `DA Office` (CMS folder), `DWH_TEST` (database).
- Not allowed without a question to the user: production systems, users and rights, deleting existing content.

## Data Services

Repository, job server name and port, file locations, naming rules (`JOB_`, `WF_`, `DF_`).

## BusinessObjects

REST address `http://192.0.2.11:8080/biprws`, folders for universes, connections and reports, naming rules.

## Databases

For each database: server, name, what it holds, how large it is, which tables are safe to read completely.
