-- 03_PROCEDURES.sql
-- Omech HRM: stored procedures for login, permission and employee registration (v1, 2026-12-15).
-- Follows the SVC template doc (ROCHE_MP_SVC pattern), "SP contract the API expects":
--   * SET NOCOUNT ON; page parameters first (with defaults), default parameters last:
--       @FID, @CUST_SRNO, @UT_SRNO, @USER_SRNO, @ROLE_SRNO   (filled by the API from the token's df_para, never by the UI)
--   * SPs only SELECT data. First SELECT = T0, next = T1 ... Never reorder; add new SELECTs at the end.
--   * User-facing errors: RAISERROR('<message>', 16, 1); RETURN;  -> the UI gets { msgId: -1, msg: '<message>' }
--   * IU_ SPs called by the API do NOT open a transaction: the API owns it.
-- SQL Server 2022, so CREATE OR ALTER is used.
USE [DV_OMECH_HRM];
GO

/* =====================================================================================
   LOGIN AND PERMISSION
   ===================================================================================== */

------------->  Login: user row for a user name. The API checks PASSWORD_HASH (BCrypt), so no plain password reaches SQL.
------------->  Called before login, so it takes only @USER_NAME. Block reasons are decided here, as clear messages.
CREATE OR ALTER PROCEDURE DBO.GET_USER_LOGIN_DETAILS
    @USER_NAME  NVARCHAR(50) = ''
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        ------------->  Unknown user: same text as a wrong password, so user names can't be guessed
        IF NOT EXISTS (SELECT 1 FROM DBO.M_USER WHERE USER_NAME = @USER_NAME AND D_FLAG = 'N')
        BEGIN RAISERROR('Invalid user name or password', 16, 1); RETURN; END

        IF EXISTS (SELECT 1 FROM DBO.M_USER WHERE USER_NAME = @USER_NAME AND D_FLAG = 'N' AND IS_ACTIVE <> 'Y')
        BEGIN RAISERROR('Your login is inactive. Please contact HR.', 16, 1); RETURN; END

        ------------->  T0 : user and role (the API removes PASSWORD_HASH before replying)
        SELECT U.USER_SRNO, U.USER_NAME, U.PASSWORD_HASH, U.DISPLAY_NAME, U.EMAIL, U.MOBILE_NO,
               U.UT_SRNO, U.ROLE_SRNO, R.ROLE_NAME, U.EMPLOYEE_SRNO
        FROM DBO.M_USER U
        JOIN DBO.T_USER_ROLE R ON R.ROLE_SRNO = U.ROLE_SRNO
        WHERE U.USER_NAME = @USER_NAME AND U.D_FLAG = 'N';

        ------------->  T1 : forms this role can open, with rights ('Yes' / 'No'), for the menu
        SELECT F.FORM_SRNO, F.FORM_NAME, F.FORM_URL, F.MODULE_SRNO, M.MODULE_NAME,
               FR.CAN_VIEW, FR.CAN_ADD, FR.CAN_EDIT, FR.CAN_DELETE
        FROM DBO.M_USER U
        JOIN DBO.M_FORM_ROLE_MAP FR ON FR.ROLE_SRNO = U.ROLE_SRNO AND FR.D_FLAG = 'N' AND FR.CAN_VIEW = N'Yes'
        JOIN DBO.M_FORM_MASTER F ON F.FORM_SRNO = FR.FORM_SRNO AND F.D_FLAG = 'N' AND F.IS_ACTIVE = 'Y'
        JOIN DBO.M_MODULE M ON M.MODULE_SRNO = F.MODULE_SRNO
        WHERE U.USER_NAME = @USER_NAME AND U.D_FLAG = 'N'
        ORDER BY M.DISPLAY_ORDER, F.DISPLAY_ORDER;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  Login log: one row per attempt (Success / Failed / Logout). On success also stamps M_USER.LAST_LOGIN_DATE.
CREATE OR ALTER PROCEDURE DBO.IU_LG_LOGIN
    @USER_SRNO     NUMERIC(18,0) = 0,
    @USER_NAME     NVARCHAR(50)  = '',
    @LOGIN_STATUS  NVARCHAR(20)  = '',
    @FAIL_REASON   NVARCHAR(200) = '',
    @IP_ADDRESS    NVARCHAR(45)  = '',
    @DEVICE_INFO   NVARCHAR(300) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @LOGIN_SRNO NUMERIC(18,0);
    BEGIN TRY
        ------------->  Logout closes the user's last open login row
        IF @LOGIN_STATUS = N'Logout'
        BEGIN
            UPDATE DBO.LG_LOGIN SET LOGOUT_DATE = DBO.GET_DT_TZ(), M_DATE = DBO.GET_DT_TZ(), M_BY = @USER_SRNO
            WHERE LOGIN_SRNO = (SELECT MAX(LOGIN_SRNO) FROM DBO.LG_LOGIN
                                WHERE USER_SRNO = @USER_SRNO AND LOGIN_STATUS = N'Success' AND LOGOUT_DATE IS NULL);
            ------------->  T0 : done
            SELECT @USER_SRNO AS USER_SRNO;
            RETURN;
        END

        ------------->  Next key
        SELECT @LOGIN_SRNO = ISNULL(MAX(LOGIN_SRNO), 0) + 1 FROM DBO.LG_LOGIN WITH (UPDLOCK, HOLDLOCK);

        INSERT INTO DBO.LG_LOGIN (LOGIN_SRNO, USER_SRNO, USER_NAME, LOGIN_STATUS, FAIL_REASON, IP_ADDRESS, DEVICE_INFO, C_BY)
        VALUES (@LOGIN_SRNO, @USER_SRNO, @USER_NAME, @LOGIN_STATUS, @FAIL_REASON, @IP_ADDRESS, @DEVICE_INFO, @USER_SRNO);

        ------------->  Last login date on success
        IF @LOGIN_STATUS = N'Success'
            UPDATE DBO.M_USER SET LAST_LOGIN_DATE = DBO.GET_DT_TZ() WHERE USER_SRNO = @USER_SRNO;

        ------------->  T0 : new log key
        SELECT @LOGIN_SRNO AS LOGIN_SRNO;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  Permission check used by the API before every call. @PERM_FLAG: L = load / view, S = save (add or edit), D = delete.
------------->  T0 returns IS_PERMITTED 'Yes' / 'No'. Admin (ROLE_SRNO 1) gets rights through its M_FORM_ROLE_MAP rows like any role.
CREATE OR ALTER PROCEDURE DBO.GET_USER_PERMISSION
    @PERM_FLAG  CHAR(1)       = 'L',
    @FID        NUMERIC(18,0),
    @CUST_SRNO  NUMERIC(18,0),
    @UT_SRNO    NUMERIC(18,0),
    @USER_SRNO  NUMERIC(18,0),
    @ROLE_SRNO  NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        ------------->  T0 : permitted or not
        SELECT CASE WHEN EXISTS (
                   SELECT 1 FROM DBO.M_FORM_ROLE_MAP
                   WHERE ROLE_SRNO = @ROLE_SRNO AND FORM_SRNO = @FID AND D_FLAG = 'N'
                     AND ((@PERM_FLAG = 'L' AND CAN_VIEW = N'Yes')
                       OR (@PERM_FLAG = 'S' AND (CAN_ADD = N'Yes' OR CAN_EDIT = N'Yes'))
                       OR (@PERM_FLAG = 'D' AND CAN_DELETE = N'Yes')))
               THEN N'Yes' ELSE N'No' END AS IS_PERMITTED;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  First start only: create the Admin login when no Admin exists yet. Called by the API at startup with a
------------->  BCrypt hash of the initial password from the server .env, so no password is ever written in a script.
CREATE OR ALTER PROCEDURE DBO.IU_M_USER_FIRST_ADMIN
    @USER_NAME      NVARCHAR(50)  = '',
    @PASSWORD_HASH  NVARCHAR(255) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @USER_SRNO NUMERIC(18,0) = 0;
    BEGIN TRY
        ------------->  Only when no Admin exists yet
        IF NOT EXISTS (SELECT 1 FROM DBO.M_USER WHERE ROLE_SRNO = 1 AND D_FLAG = 'N')
        BEGIN
            SELECT @USER_SRNO = ISNULL(MAX(USER_SRNO), 0) + 1 FROM DBO.M_USER WITH (UPDLOCK, HOLDLOCK);
            INSERT INTO DBO.M_USER (USER_SRNO, USER_NAME, PASSWORD_HASH, DISPLAY_NAME, UT_SRNO, ROLE_SRNO)
            VALUES (@USER_SRNO, @USER_NAME, @PASSWORD_HASH, N'Administrator', 2, 1);
        END
        ------------->  T0 : new key (0 = Admin already existed, nothing changed)
        SELECT @USER_SRNO AS USER_SRNO;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================
   WORKERS (employee registration, FID 4)
   ===================================================================================== */

------------->  Add / edit worker page load: dropdown lists.
CREATE OR ALTER PROCEDURE DBO.PL_M_EMPLOYEE
    @FID        NUMERIC(18,0),
    @CUST_SRNO  NUMERIC(18,0),
    @UT_SRNO    NUMERIC(18,0),
    @USER_SRNO  NUMERIC(18,0),
    @ROLE_SRNO  NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        ------------->  T0 : workforce categories
        SELECT EMP_CATEGORY_SRNO, EMP_CATEGORY_NAME
        FROM DBO.T_EMP_CATEGORY WHERE D_FLAG = 'N' AND IS_ACTIVE = 'Y' ORDER BY EMP_CATEGORY_SRNO;

        ------------->  T1 : departments
        SELECT DEPARTMENT_SRNO, DEPARTMENT_CODE, DEPARTMENT_NAME
        FROM DBO.M_DEPARTMENT WHERE D_FLAG = 'N' AND IS_ACTIVE = 'Y' ORDER BY DEPARTMENT_NAME;

        ------------->  T2 : shifts, times formatted for display
        SELECT SHIFT_SRNO, SHIFT_CODE, SHIFT_NAME,
               CONVERT(NVARCHAR(5), START_TIME, 108) AS START_TIME, CONVERT(NVARCHAR(5), END_TIME, 108) AS END_TIME
        FROM DBO.M_SHIFT WHERE D_FLAG = 'N' AND IS_ACTIVE = 'Y' ORDER BY START_TIME;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  Workers grid. @COM_SEARCH matches code, name, designation or mobile ('' = all).
CREATE OR ALTER PROCEDURE DBO.DG_M_EMPLOYEE
    @COM_SEARCH NVARCHAR(100) = '',
    @FID        NUMERIC(18,0),
    @CUST_SRNO  NUMERIC(18,0),
    @UT_SRNO    NUMERIC(18,0),
    @USER_SRNO  NUMERIC(18,0),
    @ROLE_SRNO  NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CAN_EDIT_DELETE NVARCHAR(3) = N'No';
    BEGIN TRY
        SET @COM_SEARCH = ISNULL(@COM_SEARCH, N'');

        ------------->  Edit button flag from the role's rights on this form
        SELECT @CAN_EDIT_DELETE = CAN_EDIT FROM DBO.M_FORM_ROLE_MAP
        WHERE ROLE_SRNO = @ROLE_SRNO AND FORM_SRNO = @FID AND D_FLAG = 'N';

        ------------->  T0 : workers list
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DESIGNATION,
               C.EMP_CATEGORY_NAME, D.DEPARTMENT_NAME, S.SHIFT_NAME,
               E.WAGE_AMT, CONVERT(NVARCHAR(10), E.JOINING_DATE, 103) AS JOINING_DATE, E.MOBILE_NO,
               CASE WHEN E.IS_ACTIVE = 'Y' THEN N'Active' ELSE N'Inactive' END AS STATUS_NAME,
               @CAN_EDIT_DELETE AS CAN_EDIT_DELETE
        FROM DBO.M_EMPLOYEE E
        LEFT JOIN DBO.T_EMP_CATEGORY C ON C.EMP_CATEGORY_SRNO = E.EMP_CATEGORY_SRNO
        LEFT JOIN DBO.M_DEPARTMENT D ON D.DEPARTMENT_SRNO = E.DEPARTMENT_SRNO
        LEFT JOIN DBO.M_SHIFT S ON S.SHIFT_SRNO = E.SHIFT_SRNO
        WHERE E.D_FLAG = 'N'
          AND (@COM_SEARCH = N''
               OR E.EMPLOYEE_CODE LIKE N'%' + @COM_SEARCH + N'%'
               OR E.EMPLOYEE_NAME LIKE N'%' + @COM_SEARCH + N'%'
               OR E.DESIGNATION   LIKE N'%' + @COM_SEARCH + N'%'
               OR E.MOBILE_NO     LIKE N'%' + @COM_SEARCH + N'%')
        ORDER BY E.EMPLOYEE_CODE;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  One worker, for the view / edit form (and for the edit log's "old" values).
CREATE OR ALTER PROCEDURE DBO.DISP_M_EMPLOYEE
    @EMPLOYEE_SRNO NUMERIC(18,0) = 0,
    @FID           NUMERIC(18,0),
    @CUST_SRNO     NUMERIC(18,0),
    @UT_SRNO       NUMERIC(18,0),
    @USER_SRNO     NUMERIC(18,0),
    @ROLE_SRNO     NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM DBO.M_EMPLOYEE WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Worker not found', 16, 1); RETURN; END

        ------------->  T0 : worker with names for display; dates dd/MM/yyyy
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DESIGNATION,
               E.EMP_CATEGORY_SRNO, C.EMP_CATEGORY_NAME, E.DEPARTMENT_SRNO, D.DEPARTMENT_NAME, E.SHIFT_SRNO, S.SHIFT_NAME,
               E.WAGE_AMT, CONVERT(NVARCHAR(10), E.JOINING_DATE, 103) AS JOINING_DATE, E.MOBILE_NO, E.EMAIL, E.WEEKLY_OFF_DAY,
               E.UAN_NO, E.PF_NO, E.ESI_NO, E.BANK_NAME, E.BANK_ACC_NO, E.IFSC_CODE, E.IS_ACTIVE
        FROM DBO.M_EMPLOYEE E
        LEFT JOIN DBO.T_EMP_CATEGORY C ON C.EMP_CATEGORY_SRNO = E.EMP_CATEGORY_SRNO
        LEFT JOIN DBO.M_DEPARTMENT D ON D.DEPARTMENT_SRNO = E.DEPARTMENT_SRNO
        LEFT JOIN DBO.M_SHIFT S ON S.SHIFT_SRNO = E.SHIFT_SRNO
        WHERE E.EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND E.D_FLAG = 'N';
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  Save worker. @V_FLAG A = add, E = edit. No transaction here: the API owns it.
------------->  Code is generated on add: prefix from M_CONFIG (2 = staff, 3 = contract) + running number per prefix,
------------->  at least 3 digits (OM-1001, OM-2014 ...). Code and category do not change on edit.
CREATE OR ALTER PROCEDURE DBO.IU_M_EMPLOYEE
    @V_FLAG             CHAR(1)        = 'A',
    @EMPLOYEE_SRNO      NUMERIC(18,0)  = 0,
    @EMPLOYEE_NAME      NVARCHAR(150)  = '',
    @DESIGNATION        NVARCHAR(100)  = '',
    @EMP_CATEGORY_SRNO  NUMERIC(18,0)  = 0,
    @DEPARTMENT_SRNO    NUMERIC(18,0)  = 0,
    @SHIFT_SRNO         NUMERIC(18,0)  = 0,
    @WAGE_AMT           NUMERIC(18,2)  = 0,
    @JOINING_DATE       DATE           = NULL,
    @MOBILE_NO          NVARCHAR(20)   = '',
    @EMAIL              NVARCHAR(150)  = '',
    @WEEKLY_OFF_DAY     NUMERIC(18,0)  = 0,
    @UAN_NO             NVARCHAR(12)   = '',
    @PF_NO              NVARCHAR(30)   = '',
    @ESI_NO             NVARCHAR(20)   = '',
    @BANK_NAME          NVARCHAR(100)  = '',
    @BANK_ACC_NO        NVARCHAR(30)   = '',
    @IFSC_CODE          NVARCHAR(11)   = '',
    @IS_ACTIVE          CHAR(1)        = 'Y',
    @FID                NUMERIC(18,0),
    @CUST_SRNO          NUMERIC(18,0),
    @UT_SRNO            NUMERIC(18,0),
    @USER_SRNO          NUMERIC(18,0),
    @ROLE_SRNO          NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @EMPLOYEE_CODE NVARCHAR(20), @PREFIX NVARCHAR(20), @NEXT_NO NUMERIC(18,0);
    DECLARE @MSG NVARCHAR(300);
    BEGIN TRY
        ------------->  Required fields
        IF @V_FLAG NOT IN ('A', 'E')
        BEGIN RAISERROR('Invalid save flag', 16, 1); RETURN; END
        IF LTRIM(RTRIM(ISNULL(@EMPLOYEE_NAME, N''))) = N''
        BEGIN RAISERROR('Worker name is required', 16, 1); RETURN; END
        IF @JOINING_DATE IS NULL
        BEGIN RAISERROR('Joining date is required', 16, 1); RETURN; END
        IF @WAGE_AMT < 0
        BEGIN RAISERROR('Wage cannot be negative', 16, 1); RETURN; END

        ------------->  Parent rows must exist (no FK constraints)
        IF NOT EXISTS (SELECT 1 FROM DBO.T_EMP_CATEGORY WHERE EMP_CATEGORY_SRNO = @EMP_CATEGORY_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Select a valid workforce category', 16, 1); RETURN; END
        IF NOT EXISTS (SELECT 1 FROM DBO.M_DEPARTMENT WHERE DEPARTMENT_SRNO = @DEPARTMENT_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Select a valid department', 16, 1); RETURN; END
        IF NOT EXISTS (SELECT 1 FROM DBO.M_SHIFT WHERE SHIFT_SRNO = @SHIFT_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Select a valid shift', 16, 1); RETURN; END
        IF @V_FLAG = 'E' AND NOT EXISTS (SELECT 1 FROM DBO.M_EMPLOYEE WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Worker not found', 16, 1); RETURN; END

        ------------->  Duplicate UAN (when given)
        IF ISNULL(@UAN_NO, N'') <> N'' AND EXISTS (SELECT 1 FROM DBO.M_EMPLOYEE
            WHERE UAN_NO = @UAN_NO AND D_FLAG = 'N' AND EMPLOYEE_SRNO <> ISNULL(@EMPLOYEE_SRNO, 0))
        BEGIN
            SET @MSG = N'UAN ' + @UAN_NO + N' is already used by another worker';
            RAISERROR(@MSG, 16, 1); RETURN;
        END

        IF @V_FLAG = 'A'
        BEGIN
            ------------->  Next key and code (locks held by the API's transaction)
            SELECT @EMPLOYEE_SRNO = ISNULL(MAX(EMPLOYEE_SRNO), 0) + 1 FROM DBO.M_EMPLOYEE WITH (UPDLOCK, HOLDLOCK);
            SELECT @PREFIX = CONFIG_VALUE FROM DBO.M_CONFIG
            WHERE CONFIG_SRNO = CASE WHEN @EMP_CATEGORY_SRNO = 1 THEN 2 ELSE 3 END;
            SELECT @NEXT_NO = COUNT(1) + 1 FROM DBO.M_EMPLOYEE WITH (UPDLOCK, HOLDLOCK)
            WHERE EMPLOYEE_CODE LIKE @PREFIX + N'%';
            SET @EMPLOYEE_CODE = @PREFIX + CASE WHEN @NEXT_NO < 1000 THEN RIGHT(N'00' + CAST(@NEXT_NO AS NVARCHAR(18)), 3)
                                                ELSE CAST(@NEXT_NO AS NVARCHAR(18)) END;

            INSERT INTO DBO.M_EMPLOYEE (EMPLOYEE_SRNO, EMPLOYEE_CODE, EMPLOYEE_NAME, DESIGNATION, EMP_CATEGORY_SRNO,
                DEPARTMENT_SRNO, SHIFT_SRNO, WAGE_AMT, JOINING_DATE, MOBILE_NO, EMAIL, WEEKLY_OFF_DAY,
                UAN_NO, PF_NO, ESI_NO, BANK_NAME, BANK_ACC_NO, IFSC_CODE, IS_ACTIVE, C_BY)
            VALUES (@EMPLOYEE_SRNO, @EMPLOYEE_CODE, LTRIM(RTRIM(@EMPLOYEE_NAME)), @DESIGNATION, @EMP_CATEGORY_SRNO,
                @DEPARTMENT_SRNO, @SHIFT_SRNO, @WAGE_AMT, @JOINING_DATE, @MOBILE_NO, @EMAIL, @WEEKLY_OFF_DAY,
                @UAN_NO, @PF_NO, @ESI_NO, @BANK_NAME, @BANK_ACC_NO, @IFSC_CODE, ISNULL(@IS_ACTIVE, 'Y'), @USER_SRNO);
        END
        ELSE
        BEGIN
            ------------->  Edit
            UPDATE DBO.M_EMPLOYEE SET
                EMPLOYEE_NAME = LTRIM(RTRIM(@EMPLOYEE_NAME)), DESIGNATION = @DESIGNATION,
                DEPARTMENT_SRNO = @DEPARTMENT_SRNO, SHIFT_SRNO = @SHIFT_SRNO, WAGE_AMT = @WAGE_AMT,
                JOINING_DATE = @JOINING_DATE, MOBILE_NO = @MOBILE_NO, EMAIL = @EMAIL, WEEKLY_OFF_DAY = @WEEKLY_OFF_DAY,
                UAN_NO = @UAN_NO, PF_NO = @PF_NO, ESI_NO = @ESI_NO, BANK_NAME = @BANK_NAME,
                BANK_ACC_NO = @BANK_ACC_NO, IFSC_CODE = @IFSC_CODE, IS_ACTIVE = ISNULL(@IS_ACTIVE, 'Y'),
                M_DATE = DBO.GET_DT_TZ(), M_BY = @USER_SRNO
            WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO;
            SELECT @EMPLOYEE_CODE = EMPLOYEE_CODE FROM DBO.M_EMPLOYEE WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO;
        END

        ------------->  T0 : saved key and code
        SELECT @EMPLOYEE_SRNO AS EMPLOYEE_SRNO, @EMPLOYEE_CODE AS EMPLOYEE_CODE;
        ------------->  T1 : edit-log metadata (what the API needs to write LG_EDIT_LOG after commit)
        SELECT N'M_EMPLOYEE' AS TABLE_NAME, @EMPLOYEE_SRNO AS RECORD_SRNO, @EMPLOYEE_CODE AS RECORD_REF;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO
