-- 05_USER_PROCEDURES.sql
-- Omech HRM: login users (Settings > Users, FID 9). No table change: uses M_USER, T_USER_ROLE, M_EMPLOYEE.
-- Same SP contract as 03_PROCEDURES.sql. The API hashes passwords (BCrypt); SQL only ever sees the hash.
-- @v_ROLE_SRNO is the role being given to the user; @ROLE_SRNO (last) is the logged-in user's role.
USE [DV_OMECH_HRM];
GO

------------->  Add / edit user page load.
CREATE OR ALTER PROCEDURE DBO.PL_M_USER
    @FID        NUMERIC(18,0),
    @CUST_SRNO  NUMERIC(18,0),
    @UT_SRNO    NUMERIC(18,0),
    @USER_SRNO  NUMERIC(18,0),
    @ROLE_SRNO  NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        ------------->  T0 : roles
        SELECT ROLE_SRNO, ROLE_NAME, UT_SRNO
        FROM DBO.T_USER_ROLE WHERE D_FLAG = 'N' AND IS_ACTIVE = 'Y' ORDER BY ROLE_SRNO;

        ------------->  T1 : active workers that can be linked to a login (not linked to another user yet)
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.MOBILE_NO, E.EMAIL
        FROM DBO.M_EMPLOYEE E
        WHERE E.D_FLAG = 'N' AND E.IS_ACTIVE = 'Y'
          AND NOT EXISTS (SELECT 1 FROM DBO.M_USER U WHERE U.EMPLOYEE_SRNO = E.EMPLOYEE_SRNO AND U.D_FLAG = 'N')
        ORDER BY E.EMPLOYEE_CODE;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  Users grid. @COM_SEARCH matches user name, display name, role or worker code ('' = all).
CREATE OR ALTER PROCEDURE DBO.DG_M_USER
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

        ------------->  T0 : users (never the password hash)
        SELECT U.USER_SRNO, U.USER_NAME, U.DISPLAY_NAME, R.ROLE_NAME, U.MOBILE_NO, U.EMAIL,
               E.EMPLOYEE_CODE, E.EMPLOYEE_NAME,
               CONVERT(NVARCHAR(10), U.LAST_LOGIN_DATE, 103) + N' ' + RIGHT(CONVERT(NVARCHAR(30), U.LAST_LOGIN_DATE, 100), 7) AS LAST_LOGIN_DATE,
               CASE WHEN U.IS_ACTIVE = 'Y' THEN N'Active' ELSE N'Inactive' END AS STATUS_NAME,
               @CAN_EDIT_DELETE AS CAN_EDIT_DELETE
        FROM DBO.M_USER U
        JOIN DBO.T_USER_ROLE R ON R.ROLE_SRNO = U.ROLE_SRNO
        LEFT JOIN DBO.M_EMPLOYEE E ON E.EMPLOYEE_SRNO = U.EMPLOYEE_SRNO
        WHERE U.D_FLAG = 'N'
          AND (@COM_SEARCH = N''
               OR U.USER_NAME     LIKE N'%' + @COM_SEARCH + N'%'
               OR U.DISPLAY_NAME  LIKE N'%' + @COM_SEARCH + N'%'
               OR R.ROLE_NAME     LIKE N'%' + @COM_SEARCH + N'%'
               OR E.EMPLOYEE_CODE LIKE N'%' + @COM_SEARCH + N'%')
        ORDER BY U.ROLE_SRNO, U.USER_NAME;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  One user, for the edit form (and the edit log's "old" values). Never returns the password hash.
CREATE OR ALTER PROCEDURE DBO.DISP_M_USER
    @v_USER_SRNO NUMERIC(18,0) = 0,
    @FID         NUMERIC(18,0),
    @CUST_SRNO   NUMERIC(18,0),
    @UT_SRNO     NUMERIC(18,0),
    @USER_SRNO   NUMERIC(18,0),
    @ROLE_SRNO   NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM DBO.M_USER WHERE USER_SRNO = @v_USER_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('User not found', 16, 1); RETURN; END

        ------------->  T0 : user
        SELECT U.USER_SRNO, U.USER_NAME, U.DISPLAY_NAME, U.EMAIL, U.MOBILE_NO,
               U.ROLE_SRNO, R.ROLE_NAME, U.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, U.IS_ACTIVE
        FROM DBO.M_USER U
        JOIN DBO.T_USER_ROLE R ON R.ROLE_SRNO = U.ROLE_SRNO
        LEFT JOIN DBO.M_EMPLOYEE E ON E.EMPLOYEE_SRNO = U.EMPLOYEE_SRNO
        WHERE U.USER_SRNO = @v_USER_SRNO AND U.D_FLAG = 'N';
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

------------->  Save user. @V_FLAG A = add, E = edit. No transaction here: the API owns it.
------------->  @PASSWORD_HASH: required on add; on edit '' keeps the current password. UT_SRNO follows the role.
CREATE OR ALTER PROCEDURE DBO.IU_M_USER
    @V_FLAG         CHAR(1)        = 'A',
    @v_USER_SRNO    NUMERIC(18,0)  = 0,
    @USER_NAME      NVARCHAR(50)   = '',
    @PASSWORD_HASH  NVARCHAR(255)  = '',
    @DISPLAY_NAME   NVARCHAR(150)  = '',
    @EMAIL          NVARCHAR(150)  = '',
    @MOBILE_NO      NVARCHAR(20)   = '',
    @v_ROLE_SRNO    NUMERIC(18,0)  = 0,
    @EMPLOYEE_SRNO  NUMERIC(18,0)  = 0,
    @IS_ACTIVE      CHAR(1)        = 'Y',
    @FID            NUMERIC(18,0),
    @CUST_SRNO      NUMERIC(18,0),
    @UT_SRNO        NUMERIC(18,0),
    @USER_SRNO      NUMERIC(18,0),
    @ROLE_SRNO      NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @NEW_UT_SRNO NUMERIC(18,0) = 0, @MSG NVARCHAR(300);
    BEGIN TRY
        SET @USER_NAME = LTRIM(RTRIM(ISNULL(@USER_NAME, N'')));

        ------------->  Required fields
        IF @V_FLAG NOT IN ('A', 'E')
        BEGIN RAISERROR('Invalid save flag', 16, 1); RETURN; END
        IF @USER_NAME = N''
        BEGIN RAISERROR('User name is required', 16, 1); RETURN; END
        IF LTRIM(RTRIM(ISNULL(@DISPLAY_NAME, N''))) = N''
        BEGIN RAISERROR('Display name is required', 16, 1); RETURN; END
        IF @V_FLAG = 'A' AND ISNULL(@PASSWORD_HASH, N'') = N''
        BEGIN RAISERROR('Password is required', 16, 1); RETURN; END

        ------------->  Role must exist; its user type goes with it
        SELECT @NEW_UT_SRNO = UT_SRNO FROM DBO.T_USER_ROLE WHERE ROLE_SRNO = @v_ROLE_SRNO AND D_FLAG = 'N';
        IF @NEW_UT_SRNO = 0
        BEGIN RAISERROR('Select a valid role', 16, 1); RETURN; END

        IF @V_FLAG = 'E' AND NOT EXISTS (SELECT 1 FROM DBO.M_USER WHERE USER_SRNO = @v_USER_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('User not found', 16, 1); RETURN; END

        ------------->  A user cannot deactivate or change the role of their own login (avoids locking out the last Admin)
        IF @V_FLAG = 'E' AND @v_USER_SRNO = @USER_SRNO
           AND (ISNULL(@IS_ACTIVE, 'Y') <> 'Y' OR @v_ROLE_SRNO <> @ROLE_SRNO)
        BEGIN RAISERROR('You cannot change the role or status of your own login', 16, 1); RETURN; END

        ------------->  Unique user name
        IF EXISTS (SELECT 1 FROM DBO.M_USER WHERE USER_NAME = @USER_NAME AND D_FLAG = 'N' AND USER_SRNO <> ISNULL(@v_USER_SRNO, 0))
        BEGIN
            SET @MSG = N'User name ' + @USER_NAME + N' is already taken';
            RAISERROR(@MSG, 16, 1); RETURN;
        END

        ------------->  Linked worker (optional): must exist and not already have a login
        IF ISNULL(@EMPLOYEE_SRNO, 0) <> 0
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM DBO.M_EMPLOYEE WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND D_FLAG = 'N')
            BEGIN RAISERROR('Select a valid worker', 16, 1); RETURN; END
            IF EXISTS (SELECT 1 FROM DBO.M_USER WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND D_FLAG = 'N' AND USER_SRNO <> ISNULL(@v_USER_SRNO, 0))
            BEGIN RAISERROR('This worker already has a login', 16, 1); RETURN; END
        END

        IF @V_FLAG = 'A'
        BEGIN
            ------------->  Next key (lock held by the API's transaction)
            SELECT @v_USER_SRNO = ISNULL(MAX(USER_SRNO), 0) + 1 FROM DBO.M_USER WITH (UPDLOCK, HOLDLOCK);

            INSERT INTO DBO.M_USER (USER_SRNO, USER_NAME, PASSWORD_HASH, DISPLAY_NAME, EMAIL, MOBILE_NO,
                UT_SRNO, ROLE_SRNO, EMPLOYEE_SRNO, IS_ACTIVE, C_BY)
            VALUES (@v_USER_SRNO, @USER_NAME, @PASSWORD_HASH, LTRIM(RTRIM(@DISPLAY_NAME)), @EMAIL, @MOBILE_NO,
                @NEW_UT_SRNO, @v_ROLE_SRNO, ISNULL(@EMPLOYEE_SRNO, 0), ISNULL(@IS_ACTIVE, 'Y'), @USER_SRNO);
        END
        ELSE
        BEGIN
            ------------->  Edit; password only when a new one was given
            UPDATE DBO.M_USER SET
                USER_NAME = @USER_NAME,
                PASSWORD_HASH = CASE WHEN ISNULL(@PASSWORD_HASH, N'') = N'' THEN PASSWORD_HASH ELSE @PASSWORD_HASH END,
                DISPLAY_NAME = LTRIM(RTRIM(@DISPLAY_NAME)), EMAIL = @EMAIL, MOBILE_NO = @MOBILE_NO,
                UT_SRNO = @NEW_UT_SRNO, ROLE_SRNO = @v_ROLE_SRNO, EMPLOYEE_SRNO = ISNULL(@EMPLOYEE_SRNO, 0),
                IS_ACTIVE = ISNULL(@IS_ACTIVE, 'Y'), M_DATE = DBO.GET_DT_TZ(), M_BY = @USER_SRNO
            WHERE USER_SRNO = @v_USER_SRNO;
        END

        ------------->  T0 : saved key
        SELECT @v_USER_SRNO AS USER_SRNO, @USER_NAME AS USER_NAME;
        ------------->  T1 : edit-log metadata
        SELECT N'M_USER' AS TABLE_NAME, @v_USER_SRNO AS RECORD_SRNO, @USER_NAME AS RECORD_REF;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO
