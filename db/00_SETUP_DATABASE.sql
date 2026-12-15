-- 00_SETUP_DATABASE.sql
-- Omech HRM: one-time setup on the shared MediLink SQL Server 2022 (droplet). Run as sa in SSMS through the SSH tunnel.
-- Creates the database, the app login (never sa in the app) and DBO.GET_DT_TZ(), which every table default uses.
-- Replace <strong password> before running. Do NOT save the real password in this file or commit it.

------------->  1. Database
IF DB_ID(N'DV_OMECH_HRM') IS NULL
    CREATE DATABASE [DV_OMECH_HRM];
GO

------------->  2. App login (server level)
USE [master];
GO
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'omechhrm_app')
    CREATE LOGIN [omechhrm_app] WITH PASSWORD = N'<strong password>', CHECK_POLICY = ON, DEFAULT_DATABASE = [DV_OMECH_HRM];
GO

------------->  3. App user in the database: read, write and run SPs only (no DDL)
USE [DV_OMECH_HRM];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'omechhrm_app')
    CREATE USER [omechhrm_app] FOR LOGIN [omechhrm_app];
GO
ALTER ROLE db_datareader ADD MEMBER [omechhrm_app];
ALTER ROLE db_datawriter ADD MEMBER [omechhrm_app];
GRANT EXECUTE TO [omechhrm_app];
GO

------------->  4. Current plant time (India, UTC+5:30). Used by every C_DATE default, so it must exist before script 01
CREATE OR ALTER FUNCTION DBO.GET_DT_TZ()
RETURNS DATETIME
AS
BEGIN
    RETURN DATEADD(MINUTE, 330, GETUTCDATE());
END
GO
