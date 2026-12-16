-- 07_ATTENDANCE_PROCEDURES.sql
-- Omech HRM: stored procedures for Attendance (FID 2), the monthly muster roll and Holidays (FID 10). v1, 2026-12-16.
-- Same SP contract as 03_PROCEDURES.sql: page parameters first, then @FID, @CUST_SRNO, @UT_SRNO, @USER_SRNO, @ROLE_SRNO;
-- SPs only SELECT (T0, T1 ...); user errors via RAISERROR(..., 16, 1); IU_/DEL_ SPs never open a transaction (the API owns it).
-- Day status for a day with no attendance row: Holiday (5) if declared in M_HOLIDAY, Weekly off (6) if it is the
-- employee's WEEKLY_OFF_DAY, otherwise "Not marked" (status 0).
-- Weekday number: DATEDIFF(DAY, '19000107', <date>) % 7 gives 0 = Sunday ... 6 = Saturday whatever SET DATEFIRST is
-- (7 Jan 1900 was a Sunday), matching M_EMPLOYEE.WEEKLY_OFF_DAY.
USE [DV_OMECH_HRM];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================================================
   PL_AT_ATTENDANCE : Attendance page load
   T0 = day statuses (dropdown + legend), T1 = departments (filter), T2 = page settings (today, grace),
   T3 = active employees (manual / bulk entry picker)
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.PL_AT_ATTENDANCE
    @FID        NUMERIC(18,0),
    @CUST_SRNO  NUMERIC(18,0),
    @UT_SRNO    NUMERIC(18,0),
    @USER_SRNO  NUMERIC(18,0),
    @ROLE_SRNO  NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @TODAY DATE = CAST(DBO.GET_DT_TZ() AS DATE);
    BEGIN TRY
        ------------->  T0 : day statuses
        SELECT ATT_STATUS_SRNO, ATT_STATUS_NAME, SHORT_NAME, COLOR_HEX, DAY_VALUE
        FROM DBO.T_ATT_STATUS
        WHERE D_FLAG = 'N'
        ORDER BY DISPLAY_ORDER;

        ------------->  T1 : departments
        SELECT DEPARTMENT_SRNO, DEPARTMENT_CODE, DEPARTMENT_NAME
        FROM DBO.M_DEPARTMENT
        WHERE D_FLAG = 'N' AND IS_ACTIVE = 'Y'
        ORDER BY DEPARTMENT_NAME;

        ------------->  T2 : page settings
        SELECT CONVERT(NVARCHAR(10), @TODAY, 103) AS TODAY,
               MONTH(@TODAY) AS CURRENT_MONTH, YEAR(@TODAY) AS CURRENT_YEAR,
               ISNULL((SELECT TRY_CAST(CONFIG_VALUE AS NUMERIC(18,0)) FROM DBO.M_CONFIG WHERE CONFIG_SRNO = 1 AND D_FLAG = 'N'), 0) AS GRACE_MIN;

        ------------->  T3 : active employees
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DEPARTMENT_SRNO, D.DEPARTMENT_NAME,
               S.SHIFT_NAME, CONVERT(NVARCHAR(5), S.START_TIME, 108) + N' - ' + CONVERT(NVARCHAR(5), S.END_TIME, 108) AS SHIFT_TIME
        FROM DBO.M_EMPLOYEE E
        LEFT JOIN DBO.M_DEPARTMENT D ON D.DEPARTMENT_SRNO = E.DEPARTMENT_SRNO
        LEFT JOIN DBO.M_SHIFT S ON S.SHIFT_SRNO = E.SHIFT_SRNO
        WHERE E.D_FLAG = 'N' AND E.IS_ACTIVE = 'Y'
        ORDER BY E.EMPLOYEE_CODE;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   DG_AT_ATTENDANCE : daily attendance list for one date (every active employee, marked or not)
   T0 = one row per employee, T1 = summary counts for the day's cards
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.DG_AT_ATTENDANCE
    @ATT_DATE         DATE           = NULL,
    @DEPARTMENT_SRNO  NUMERIC(18,0)  = 0,
    @COM_SEARCH       NVARCHAR(100)  = '',
    @FID              NUMERIC(18,0),
    @CUST_SRNO        NUMERIC(18,0),
    @UT_SRNO          NUMERIC(18,0),
    @USER_SRNO        NUMERIC(18,0),
    @ROLE_SRNO        NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CAN_EDIT_DELETE NVARCHAR(3) = N'No';
    DECLARE @TODAY DATE = CAST(DBO.GET_DT_TZ() AS DATE);
    DECLARE @WEEKDAY NUMERIC(18,0), @HOLIDAY_NAME NVARCHAR(100), @HOLIDAY_PAID NVARCHAR(3);
    BEGIN TRY
        SET @ATT_DATE = ISNULL(@ATT_DATE, @TODAY);
        SET @COM_SEARCH = ISNULL(@COM_SEARCH, N'');
        SET @DEPARTMENT_SRNO = ISNULL(@DEPARTMENT_SRNO, 0);
        SET @WEEKDAY = DATEDIFF(DAY, '19000107', @ATT_DATE) % 7;

        ------------->  Edit button flag from the role's rights; no marking of future dates
        SELECT @CAN_EDIT_DELETE = CAN_EDIT FROM DBO.M_FORM_ROLE_MAP
        WHERE ROLE_SRNO = @ROLE_SRNO AND FORM_SRNO = @FID AND D_FLAG = 'N';
        IF @ATT_DATE > @TODAY SET @CAN_EDIT_DELETE = N'No';

        ------------->  Is the day a declared holiday?
        SELECT @HOLIDAY_NAME = HOLIDAY_NAME, @HOLIDAY_PAID = IS_PAID
        FROM DBO.M_HOLIDAY WHERE HOLIDAY_DATE = @ATT_DATE AND D_FLAG = 'N';

        ------------->  Employees on the roll that day, with their mark (or the derived status) -> reused by T0 and T1
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DESIGNATION, D.DEPARTMENT_NAME,
               ISNULL(A.SHIFT_SRNO, E.SHIFT_SRNO) AS SHIFT_SRNO,
               ISNULL(A.ATTENDANCE_SRNO, 0) AS ATTENDANCE_SRNO,
               CASE WHEN A.ATTENDANCE_SRNO IS NOT NULL THEN A.ATT_STATUS_SRNO
                    WHEN @HOLIDAY_NAME IS NOT NULL THEN 5
                    WHEN E.WEEKLY_OFF_DAY = @WEEKDAY THEN 6
                    ELSE 0 END AS ATT_STATUS_SRNO,
               A.IN_TIME, A.OUT_TIME, ISNULL(A.LATE_MIN, 0) AS LATE_MIN, ISNULL(A.WORK_MIN, 0) AS WORK_MIN,
               ISNULL(A.OT_MIN, 0) AS OT_MIN, A.REMARKS
        INTO #DAY
        FROM DBO.M_EMPLOYEE E
        LEFT JOIN DBO.M_DEPARTMENT D ON D.DEPARTMENT_SRNO = E.DEPARTMENT_SRNO
        LEFT JOIN DBO.AT_ATTENDANCE A ON A.EMPLOYEE_SRNO = E.EMPLOYEE_SRNO AND A.ATT_DATE = @ATT_DATE AND A.D_FLAG = 'N'
        WHERE E.D_FLAG = 'N' AND E.IS_ACTIVE = 'Y'
          AND E.JOINING_DATE <= @ATT_DATE
          AND (@DEPARTMENT_SRNO = 0 OR E.DEPARTMENT_SRNO = @DEPARTMENT_SRNO)
          AND (@COM_SEARCH = N''
               OR E.EMPLOYEE_CODE LIKE N'%' + @COM_SEARCH + N'%'
               OR E.EMPLOYEE_NAME LIKE N'%' + @COM_SEARCH + N'%');

        ------------->  T0 : one row per employee
        SELECT X.EMPLOYEE_SRNO, X.EMPLOYEE_CODE, X.EMPLOYEE_NAME, X.DESIGNATION, X.DEPARTMENT_NAME,
               S.SHIFT_NAME, CONVERT(NVARCHAR(5), S.START_TIME, 108) + N' - ' + CONVERT(NVARCHAR(5), S.END_TIME, 108) AS SHIFT_TIME,
               X.ATTENDANCE_SRNO, X.ATT_STATUS_SRNO,
               ISNULL(T.ATT_STATUS_NAME, N'Not marked') AS ATT_STATUS_NAME,
               ISNULL(T.SHORT_NAME, N'-') AS SHORT_NAME,
               ISNULL(T.COLOR_HEX, N'#9CA3AF') AS COLOR_HEX,
               ISNULL(CONVERT(NVARCHAR(5), X.IN_TIME, 108), N'') AS IN_TIME,
               ISNULL(CONVERT(NVARCHAR(5), X.OUT_TIME, 108), N'') AS OUT_TIME,
               X.LATE_MIN, CASE WHEN X.LATE_MIN > 0 THEN N'Yes' ELSE N'No' END AS IS_LATE,
               CAST(X.WORK_MIN / 60.0 AS NUMERIC(18,1)) AS WORK_HOURS,
               CAST(X.OT_MIN / 60.0 AS NUMERIC(18,1)) AS OT_HOURS,
               ISNULL(X.REMARKS, N'') AS REMARKS,
               CASE WHEN X.ATTENDANCE_SRNO > 0 THEN N'Yes' ELSE N'No' END AS IS_MARKED,
               @CAN_EDIT_DELETE AS CAN_EDIT_DELETE
        FROM #DAY X
        LEFT JOIN DBO.M_SHIFT S ON S.SHIFT_SRNO = X.SHIFT_SRNO
        LEFT JOIN DBO.T_ATT_STATUS T ON T.ATT_STATUS_SRNO = X.ATT_STATUS_SRNO
        ORDER BY X.EMPLOYEE_CODE;

        ------------->  T1 : summary counts for the day
        SELECT CONVERT(NVARCHAR(10), @ATT_DATE, 103) AS ATT_DATE,
               LEFT(DATENAME(WEEKDAY, @ATT_DATE), 3) AS DAY_NAME,
               CASE WHEN @HOLIDAY_NAME IS NOT NULL THEN N'Yes' ELSE N'No' END AS IS_HOLIDAY,
               ISNULL(@HOLIDAY_NAME, N'') AS HOLIDAY_NAME,
               COUNT(1) AS TOTAL_COUNT,
               SUM(CASE WHEN ATT_STATUS_SRNO = 1 THEN 1 ELSE 0 END) AS PRESENT_COUNT,
               SUM(CASE WHEN ATT_STATUS_SRNO = 2 THEN 1 ELSE 0 END) AS ABSENT_COUNT,
               SUM(CASE WHEN ATT_STATUS_SRNO = 3 THEN 1 ELSE 0 END) AS HALF_DAY_COUNT,
               SUM(CASE WHEN ATT_STATUS_SRNO = 4 THEN 1 ELSE 0 END) AS LEAVE_COUNT,
               SUM(CASE WHEN ATT_STATUS_SRNO IN (5, 6) THEN 1 ELSE 0 END) AS OFF_COUNT,
               SUM(CASE WHEN ATT_STATUS_SRNO = 0 THEN 1 ELSE 0 END) AS NOT_MARKED_COUNT,
               SUM(CASE WHEN LATE_MIN > 0 THEN 1 ELSE 0 END) AS LATE_COUNT
        FROM #DAY;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   DISP_AT_ATTENDANCE : one employee's day, for the day-detail / edit popup (works for unmarked days too)
   T0 = one row
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.DISP_AT_ATTENDANCE
    @EMPLOYEE_SRNO  NUMERIC(18,0)  = 0,
    @ATT_DATE       DATE           = NULL,
    @FID            NUMERIC(18,0),
    @CUST_SRNO      NUMERIC(18,0),
    @UT_SRNO        NUMERIC(18,0),
    @USER_SRNO      NUMERIC(18,0),
    @ROLE_SRNO      NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @WEEKDAY NUMERIC(18,0);
    BEGIN TRY
        IF @ATT_DATE IS NULL
        BEGIN RAISERROR('Date is required', 16, 1); RETURN; END
        IF NOT EXISTS (SELECT 1 FROM DBO.M_EMPLOYEE WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Worker not found', 16, 1); RETURN; END
        SET @WEEKDAY = DATEDIFF(DAY, '19000107', @ATT_DATE) % 7;

        ------------->  T0 : the day
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, D.DEPARTMENT_NAME,
               CONVERT(NVARCHAR(10), @ATT_DATE, 103) AS ATT_DATE,
               ISNULL(A.ATTENDANCE_SRNO, 0) AS ATTENDANCE_SRNO,
               S.SHIFT_NAME, CONVERT(NVARCHAR(5), S.START_TIME, 108) + N' - ' + CONVERT(NVARCHAR(5), S.END_TIME, 108) AS SHIFT_TIME,
               ISNULL(T.ATT_STATUS_SRNO, 0) AS ATT_STATUS_SRNO, ISNULL(T.ATT_STATUS_NAME, N'Not marked') AS ATT_STATUS_NAME,
               ISNULL(T.SHORT_NAME, N'-') AS SHORT_NAME, ISNULL(T.COLOR_HEX, N'#9CA3AF') AS COLOR_HEX,
               ISNULL(CONVERT(NVARCHAR(5), A.IN_TIME, 108), N'') AS IN_TIME,
               ISNULL(CONVERT(NVARCHAR(5), A.OUT_TIME, 108), N'') AS OUT_TIME,
               ISNULL(A.LATE_MIN, 0) AS LATE_MIN,
               CAST(ISNULL(A.WORK_MIN, 0) / 60.0 AS NUMERIC(18,1)) AS WORK_HOURS,
               CAST(ISNULL(A.OT_MIN, 0) / 60.0 AS NUMERIC(18,1)) AS OT_HOURS,
               ISNULL(A.REMARKS, N'') AS REMARKS,
               ISNULL(H.HOLIDAY_NAME, N'') AS HOLIDAY_NAME,
               CASE WHEN A.ATTENDANCE_SRNO IS NOT NULL THEN N'Yes' ELSE N'No' END AS IS_MARKED,
               ISNULL(CONVERT(NVARCHAR(10), A.M_DATE, 103) + N' ' + RIGHT(CONVERT(NVARCHAR(30), A.M_DATE, 100), 7),
                      ISNULL(CONVERT(NVARCHAR(10), A.C_DATE, 103) + N' ' + RIGHT(CONVERT(NVARCHAR(30), A.C_DATE, 100), 7), N'')) AS LAST_SAVED_ON
        FROM DBO.M_EMPLOYEE E
        LEFT JOIN DBO.M_DEPARTMENT D ON D.DEPARTMENT_SRNO = E.DEPARTMENT_SRNO
        LEFT JOIN DBO.AT_ATTENDANCE A ON A.EMPLOYEE_SRNO = E.EMPLOYEE_SRNO AND A.ATT_DATE = @ATT_DATE AND A.D_FLAG = 'N'
        LEFT JOIN DBO.M_HOLIDAY H ON H.HOLIDAY_DATE = @ATT_DATE AND H.D_FLAG = 'N'
        LEFT JOIN DBO.M_SHIFT S ON S.SHIFT_SRNO = ISNULL(A.SHIFT_SRNO, E.SHIFT_SRNO)
        ------------->  Status: the mark, else holiday, else weekly off (no match = Not marked)
        LEFT JOIN DBO.T_ATT_STATUS T ON T.ATT_STATUS_SRNO = CASE WHEN A.ATTENDANCE_SRNO IS NOT NULL THEN A.ATT_STATUS_SRNO
                                                                 WHEN H.HOLIDAY_SRNO IS NOT NULL THEN 5
                                                                 WHEN E.WEEKLY_OFF_DAY = @WEEKDAY THEN 6
                                                                 ELSE 0 END
        WHERE E.EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND E.D_FLAG = 'N';
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   IU_AT_ATTENDANCE : marks one employee for one day (adds the row, or updates that day's row)
   @ATT_STATUS_SRNO 0 = work it out from the times: in + out under half the shift = Half day, any time = Present, none = Absent.
   Late = in time after shift start + grace (LATE_MIN counted from shift start). Work = out - in (next day if out < in).
   OT = work beyond the shift length. The shift is the employee's current shift, copied onto the row.
   T0 = saved row summary, T1 = edit-log metadata
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.IU_AT_ATTENDANCE
    @EMPLOYEE_SRNO    NUMERIC(18,0)  = 0,
    @ATT_DATE         DATE           = NULL,
    @IN_TIME          TIME(0)        = NULL,
    @OUT_TIME         TIME(0)        = NULL,
    @ATT_STATUS_SRNO  NUMERIC(18,0)  = 0,
    @REMARKS          NVARCHAR(250)  = '',
    @FID              NUMERIC(18,0),
    @CUST_SRNO        NUMERIC(18,0),
    @UT_SRNO          NUMERIC(18,0),
    @USER_SRNO        NUMERIC(18,0),
    @ROLE_SRNO        NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @MSG NVARCHAR(300), @REF NVARCHAR(100), @ACTION CHAR(1);
    DECLARE @EMPLOYEE_CODE NVARCHAR(20), @JOINING_DATE DATE, @IS_ACTIVE CHAR(1), @SHIFT_SRNO NUMERIC(18,0);
    DECLARE @SHIFT_START TIME(0), @SHIFT_END TIME(0), @SHIFT_MIN NUMERIC(18,0), @GRACE_MIN NUMERIC(18,0);
    DECLARE @LATE_MIN NUMERIC(18,0) = 0, @WORK_MIN NUMERIC(18,0) = 0, @OT_MIN NUMERIC(18,0) = 0, @DIFF_MIN NUMERIC(18,0);
    DECLARE @ATTENDANCE_SRNO NUMERIC(18,0);
    DECLARE @TODAY DATE = CAST(DBO.GET_DT_TZ() AS DATE);
    BEGIN TRY
        SET @ATT_STATUS_SRNO = ISNULL(@ATT_STATUS_SRNO, 0);
        SET @REMARKS = LTRIM(RTRIM(ISNULL(@REMARKS, N'')));

        ------------->  Employee and date
        SELECT @EMPLOYEE_CODE = EMPLOYEE_CODE, @JOINING_DATE = JOINING_DATE, @IS_ACTIVE = IS_ACTIVE, @SHIFT_SRNO = SHIFT_SRNO
        FROM DBO.M_EMPLOYEE WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND D_FLAG = 'N';
        IF @EMPLOYEE_CODE IS NULL
        BEGIN RAISERROR('Worker not found', 16, 1); RETURN; END
        IF @ATT_DATE IS NULL
        BEGIN RAISERROR('Date is required', 16, 1); RETURN; END
        SET @REF = @EMPLOYEE_CODE + N' on ' + CONVERT(NVARCHAR(10), @ATT_DATE, 103);
        IF @IS_ACTIVE <> 'Y'
        BEGIN SET @MSG = @REF + N': worker is inactive'; RAISERROR(@MSG, 16, 1); RETURN; END
        IF @ATT_DATE > @TODAY
        BEGIN SET @MSG = @REF + N': attendance cannot be marked for a future date'; RAISERROR(@MSG, 16, 1); RETURN; END
        IF @ATT_DATE < @JOINING_DATE
        BEGIN SET @MSG = @REF + N': date is before the joining date'; RAISERROR(@MSG, 16, 1); RETURN; END

        ------------->  Status and times
        IF @ATT_STATUS_SRNO <> 0 AND NOT EXISTS (SELECT 1 FROM DBO.T_ATT_STATUS WHERE ATT_STATUS_SRNO = @ATT_STATUS_SRNO AND D_FLAG = 'N')
        BEGIN SET @MSG = @REF + N': select a valid status'; RAISERROR(@MSG, 16, 1); RETURN; END
        IF @OUT_TIME IS NOT NULL AND @IN_TIME IS NULL
        BEGIN SET @MSG = @REF + N': enter the in time before the out time'; RAISERROR(@MSG, 16, 1); RETURN; END
        IF @ATT_STATUS_SRNO IN (2, 4, 5, 6) AND @IN_TIME IS NOT NULL
        BEGIN SET @MSG = @REF + N': in and out times are only for Present or Half day'; RAISERROR(@MSG, 16, 1); RETURN; END

        ------------->  Shift and grace
        SELECT @SHIFT_START = START_TIME, @SHIFT_END = END_TIME FROM DBO.M_SHIFT WHERE SHIFT_SRNO = @SHIFT_SRNO AND D_FLAG = 'N';
        IF @SHIFT_START IS NULL
        BEGIN SET @MSG = @REF + N': worker has no valid shift. Set the shift on the Workers page'; RAISERROR(@MSG, 16, 1); RETURN; END
        SET @SHIFT_MIN = DATEDIFF(MINUTE, @SHIFT_START, @SHIFT_END);
        IF @SHIFT_MIN <= 0 SET @SHIFT_MIN = @SHIFT_MIN + 1440;
        SELECT @GRACE_MIN = ISNULL(TRY_CAST(CONFIG_VALUE AS NUMERIC(18,0)), 0) FROM DBO.M_CONFIG WHERE CONFIG_SRNO = 1 AND D_FLAG = 'N';
        SET @GRACE_MIN = ISNULL(@GRACE_MIN, 0);

        ------------->  Late minutes (in time compared with shift start; handles night shifts across midnight)
        IF @IN_TIME IS NOT NULL
        BEGIN
            SET @DIFF_MIN = DATEDIFF(MINUTE, @SHIFT_START, @IN_TIME);
            IF @DIFF_MIN < -720 SET @DIFF_MIN = @DIFF_MIN + 1440;
            IF @DIFF_MIN > 720 SET @DIFF_MIN = @DIFF_MIN - 1440;
            IF @DIFF_MIN > @GRACE_MIN SET @LATE_MIN = @DIFF_MIN;
        END

        ------------->  Work and OT minutes (out earlier than in = next day)
        IF @IN_TIME IS NOT NULL AND @OUT_TIME IS NOT NULL
        BEGIN
            SET @WORK_MIN = DATEDIFF(MINUTE, @IN_TIME, @OUT_TIME);
            IF @WORK_MIN < 0 SET @WORK_MIN = @WORK_MIN + 1440;
            IF @WORK_MIN > @SHIFT_MIN SET @OT_MIN = @WORK_MIN - @SHIFT_MIN;
        END

        ------------->  Status worked out from the times when not chosen
        IF @ATT_STATUS_SRNO = 0
            SET @ATT_STATUS_SRNO = CASE WHEN @IN_TIME IS NULL THEN 2
                                        WHEN @OUT_TIME IS NOT NULL AND @WORK_MIN < @SHIFT_MIN / 2.0 THEN 3
                                        ELSE 1 END;

        ------------->  That day's row, if any (locks held by the API's transaction)
        SELECT @ATTENDANCE_SRNO = ATTENDANCE_SRNO FROM DBO.AT_ATTENDANCE WITH (UPDLOCK, HOLDLOCK)
        WHERE EMPLOYEE_SRNO = @EMPLOYEE_SRNO AND ATT_DATE = @ATT_DATE AND D_FLAG = 'N';

        IF @ATTENDANCE_SRNO IS NULL
        BEGIN
            ------------->  Add
            SET @ACTION = 'A';
            SELECT @ATTENDANCE_SRNO = ISNULL(MAX(ATTENDANCE_SRNO), 0) + 1 FROM DBO.AT_ATTENDANCE WITH (UPDLOCK, HOLDLOCK);
            INSERT INTO DBO.AT_ATTENDANCE (ATTENDANCE_SRNO, EMPLOYEE_SRNO, ATT_DATE, SHIFT_SRNO, IN_TIME, OUT_TIME,
                ATT_STATUS_SRNO, LATE_MIN, WORK_MIN, OT_MIN, REMARKS, C_BY)
            VALUES (@ATTENDANCE_SRNO, @EMPLOYEE_SRNO, @ATT_DATE, @SHIFT_SRNO, @IN_TIME, @OUT_TIME,
                @ATT_STATUS_SRNO, @LATE_MIN, @WORK_MIN, @OT_MIN, NULLIF(@REMARKS, N''), @USER_SRNO);
        END
        ELSE
        BEGIN
            ------------->  Edit
            SET @ACTION = 'E';
            UPDATE DBO.AT_ATTENDANCE SET
                SHIFT_SRNO = @SHIFT_SRNO, IN_TIME = @IN_TIME, OUT_TIME = @OUT_TIME, ATT_STATUS_SRNO = @ATT_STATUS_SRNO,
                LATE_MIN = @LATE_MIN, WORK_MIN = @WORK_MIN, OT_MIN = @OT_MIN, REMARKS = NULLIF(@REMARKS, N''),
                M_DATE = DBO.GET_DT_TZ(), M_BY = @USER_SRNO
            WHERE ATTENDANCE_SRNO = @ATTENDANCE_SRNO;
        END

        ------------->  T0 : saved row summary
        SELECT @ATTENDANCE_SRNO AS ATTENDANCE_SRNO, @EMPLOYEE_SRNO AS EMPLOYEE_SRNO, @EMPLOYEE_CODE AS EMPLOYEE_CODE,
               CONVERT(NVARCHAR(10), @ATT_DATE, 103) AS ATT_DATE, T.ATT_STATUS_SRNO, T.ATT_STATUS_NAME, T.SHORT_NAME, T.COLOR_HEX,
               @LATE_MIN AS LATE_MIN, CAST(@WORK_MIN / 60.0 AS NUMERIC(18,1)) AS WORK_HOURS,
               CAST(@OT_MIN / 60.0 AS NUMERIC(18,1)) AS OT_HOURS, @ACTION AS ACTION_FLAG
        FROM DBO.T_ATT_STATUS T WHERE T.ATT_STATUS_SRNO = @ATT_STATUS_SRNO;
        ------------->  T1 : edit-log metadata
        SELECT N'AT_ATTENDANCE' AS TABLE_NAME, @ATTENDANCE_SRNO AS RECORD_SRNO, @REF AS RECORD_REF, @ACTION AS ACTION_FLAG;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   DEL_AT_ATTENDANCE : clears one day's mark (soft delete). The day goes back to Not marked / Holiday / Weekly off.
   T0 = deleted key, T1 = edit-log metadata
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.DEL_AT_ATTENDANCE
    @ATTENDANCE_SRNO  NUMERIC(18,0)  = 0,
    @FID              NUMERIC(18,0),
    @CUST_SRNO        NUMERIC(18,0),
    @UT_SRNO          NUMERIC(18,0),
    @USER_SRNO        NUMERIC(18,0),
    @ROLE_SRNO        NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @REF NVARCHAR(100);
    BEGIN TRY
        SELECT @REF = E.EMPLOYEE_CODE + N' on ' + CONVERT(NVARCHAR(10), A.ATT_DATE, 103)
        FROM DBO.AT_ATTENDANCE A
        JOIN DBO.M_EMPLOYEE E ON E.EMPLOYEE_SRNO = A.EMPLOYEE_SRNO
        WHERE A.ATTENDANCE_SRNO = @ATTENDANCE_SRNO AND A.D_FLAG = 'N';
        IF @REF IS NULL
        BEGIN RAISERROR('Attendance record not found', 16, 1); RETURN; END

        ------------->  Soft delete
        UPDATE DBO.AT_ATTENDANCE SET D_FLAG = 'Y', D_DATE = DBO.GET_DT_TZ(), D_BY = @USER_SRNO
        WHERE ATTENDANCE_SRNO = @ATTENDANCE_SRNO;

        ------------->  T0 : deleted key
        SELECT @ATTENDANCE_SRNO AS ATTENDANCE_SRNO;
        ------------->  T1 : edit-log metadata
        SELECT N'AT_ATTENDANCE' AS TABLE_NAME, @ATTENDANCE_SRNO AS RECORD_SRNO, @REF AS RECORD_REF;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   RPT_AT_MUSTER_ROLL : monthly muster roll (register) for one month
   T0 = days of the month (columns), T1 = one row per employee with month totals,
   T2 = one cell per employee per day, T3 = status legend
   Days before joining or after today are blank cells and are not counted.
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.RPT_AT_MUSTER_ROLL
    @MONTH_NO         NUMERIC(18,0)  = 0,
    @YEAR_NO          NUMERIC(18,0)  = 0,
    @DEPARTMENT_SRNO  NUMERIC(18,0)  = 0,
    @COM_SEARCH       NVARCHAR(100)  = '',
    @FID              NUMERIC(18,0),
    @CUST_SRNO        NUMERIC(18,0),
    @UT_SRNO          NUMERIC(18,0),
    @USER_SRNO        NUMERIC(18,0),
    @ROLE_SRNO        NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @TODAY DATE = CAST(DBO.GET_DT_TZ() AS DATE);
    DECLARE @FROM_DATE DATE, @TO_DATE DATE;
    BEGIN TRY
        IF ISNULL(@MONTH_NO, 0) = 0 SET @MONTH_NO = MONTH(@TODAY);
        IF ISNULL(@YEAR_NO, 0) = 0 SET @YEAR_NO = YEAR(@TODAY);
        IF @MONTH_NO NOT BETWEEN 1 AND 12 OR @YEAR_NO NOT BETWEEN 2000 AND 2100
        BEGIN RAISERROR('Select a valid month and year', 16, 1); RETURN; END
        SET @COM_SEARCH = ISNULL(@COM_SEARCH, N'');
        SET @DEPARTMENT_SRNO = ISNULL(@DEPARTMENT_SRNO, 0);
        SET @FROM_DATE = DATEFROMPARTS(@YEAR_NO, @MONTH_NO, 1);
        SET @TO_DATE = EOMONTH(@FROM_DATE);

        ------------->  Days of the month (numbers 1..31 from a constant list, no loop)
        SELECT N.DAY_NO, DATEADD(DAY, N.DAY_NO - 1, @FROM_DATE) AS ATT_DATE,
               DATEDIFF(DAY, '19000107', DATEADD(DAY, N.DAY_NO - 1, @FROM_DATE)) % 7 AS WEEKDAY_NO
        INTO #DAYS
        FROM (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),
                     (17),(18),(19),(20),(21),(22),(23),(24),(25),(26),(27),(28),(29),(30),(31)) N(DAY_NO)
        WHERE N.DAY_NO <= DAY(@TO_DATE);

        ------------->  Employees on the roll in the month
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DESIGNATION, E.JOINING_DATE, E.WEEKLY_OFF_DAY,
               D.DEPARTMENT_NAME, C.EMP_CATEGORY_NAME
        INTO #EMP
        FROM DBO.M_EMPLOYEE E
        LEFT JOIN DBO.M_DEPARTMENT D ON D.DEPARTMENT_SRNO = E.DEPARTMENT_SRNO
        LEFT JOIN DBO.T_EMP_CATEGORY C ON C.EMP_CATEGORY_SRNO = E.EMP_CATEGORY_SRNO
        WHERE E.D_FLAG = 'N' AND E.IS_ACTIVE = 'Y'
          AND E.JOINING_DATE <= @TO_DATE
          AND (@DEPARTMENT_SRNO = 0 OR E.DEPARTMENT_SRNO = @DEPARTMENT_SRNO)
          AND (@COM_SEARCH = N''
               OR E.EMPLOYEE_CODE LIKE N'%' + @COM_SEARCH + N'%'
               OR E.EMPLOYEE_NAME LIKE N'%' + @COM_SEARCH + N'%');

        ------------->  One cell per employee per day: the mark, else holiday / weekly off / not marked (used by T1 and T2)
        SELECT E.EMPLOYEE_SRNO, X.DAY_NO,
               CASE WHEN X.ATT_DATE < E.JOINING_DATE OR X.ATT_DATE > @TODAY THEN N'No' ELSE N'Yes' END AS IS_COUNTED,
               CASE WHEN A.ATTENDANCE_SRNO IS NOT NULL THEN A.ATT_STATUS_SRNO
                    WHEN X.ATT_DATE < E.JOINING_DATE OR X.ATT_DATE > @TODAY THEN 0
                    WHEN H.HOLIDAY_SRNO IS NOT NULL THEN 5
                    WHEN E.WEEKLY_OFF_DAY = X.WEEKDAY_NO THEN 6
                    ELSE 0 END AS ATT_STATUS_SRNO,
               CASE WHEN A.ATTENDANCE_SRNO IS NULL AND H.HOLIDAY_SRNO IS NOT NULL AND H.IS_PAID = N'No' THEN N'No' ELSE N'Yes' END AS IS_PAID_DAY,
               A.IN_TIME, A.OUT_TIME, ISNULL(A.LATE_MIN, 0) AS LATE_MIN, ISNULL(A.OT_MIN, 0) AS OT_MIN,
               CASE WHEN A.ATTENDANCE_SRNO IS NOT NULL THEN N'Yes' ELSE N'No' END AS IS_MARKED
        INTO #CELL
        FROM #EMP E
        CROSS JOIN #DAYS X
        LEFT JOIN DBO.AT_ATTENDANCE A ON A.EMPLOYEE_SRNO = E.EMPLOYEE_SRNO AND A.ATT_DATE = X.ATT_DATE AND A.D_FLAG = 'N'
        LEFT JOIN DBO.M_HOLIDAY H ON H.HOLIDAY_DATE = X.ATT_DATE AND H.D_FLAG = 'N';

        ------------->  T0 : days (grid columns)
        SELECT X.DAY_NO, CONVERT(NVARCHAR(10), X.ATT_DATE, 103) AS ATT_DATE, LEFT(DATENAME(WEEKDAY, X.ATT_DATE), 3) AS DAY_NAME,
               CASE WHEN H.HOLIDAY_SRNO IS NOT NULL THEN N'Yes' ELSE N'No' END AS IS_HOLIDAY,
               ISNULL(H.HOLIDAY_NAME, N'') AS HOLIDAY_NAME,
               CASE WHEN X.WEEKDAY_NO = 0 THEN N'Yes' ELSE N'No' END AS IS_SUNDAY
        FROM #DAYS X
        LEFT JOIN DBO.M_HOLIDAY H ON H.HOLIDAY_DATE = X.ATT_DATE AND H.D_FLAG = 'N'
        ORDER BY X.DAY_NO;

        ------------->  T1 : employees with month totals (PAYABLE_DAYS = sum of DAY_VALUE; unpaid holidays count 0)
        SELECT E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DESIGNATION, E.DEPARTMENT_NAME, E.EMP_CATEGORY_NAME,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 1 THEN 1 ELSE 0 END) AS PRESENT_DAYS,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 2 THEN 1 ELSE 0 END) AS ABSENT_DAYS,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 3 THEN 1 ELSE 0 END) AS HALF_DAYS,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 4 THEN 1 ELSE 0 END) AS LEAVE_DAYS,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 5 THEN 1 ELSE 0 END) AS HOLIDAY_DAYS,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 6 THEN 1 ELSE 0 END) AS WEEKLY_OFF_DAYS,
               SUM(CASE WHEN C.ATT_STATUS_SRNO = 0 AND C.IS_COUNTED = N'Yes' THEN 1 ELSE 0 END) AS NOT_MARKED_DAYS,
               CAST(SUM(CASE WHEN C.IS_PAID_DAY = N'Yes' THEN ISNULL(T.DAY_VALUE, 0) ELSE 0 END) AS NUMERIC(18,1)) AS PAYABLE_DAYS,
               SUM(CASE WHEN C.LATE_MIN > 0 THEN 1 ELSE 0 END) AS LATE_COUNT,
               CAST(SUM(C.OT_MIN) / 60.0 AS NUMERIC(18,1)) AS OT_HOURS
        FROM #EMP E
        JOIN #CELL C ON C.EMPLOYEE_SRNO = E.EMPLOYEE_SRNO
        LEFT JOIN DBO.T_ATT_STATUS T ON T.ATT_STATUS_SRNO = C.ATT_STATUS_SRNO
        GROUP BY E.EMPLOYEE_SRNO, E.EMPLOYEE_CODE, E.EMPLOYEE_NAME, E.DESIGNATION, E.DEPARTMENT_NAME, E.EMP_CATEGORY_NAME
        ORDER BY E.EMPLOYEE_CODE;

        ------------->  T2 : cells (EMPLOYEE_SRNO + DAY_NO); blank SHORT_NAME = before joining / future day
        SELECT C.EMPLOYEE_SRNO, C.DAY_NO, C.ATT_STATUS_SRNO,
               CASE WHEN C.IS_COUNTED = N'No' AND C.IS_MARKED = N'No' THEN N'' ELSE ISNULL(T.SHORT_NAME, N'-') END AS SHORT_NAME,
               CASE WHEN C.IS_COUNTED = N'No' AND C.IS_MARKED = N'No' THEN N'' ELSE ISNULL(T.COLOR_HEX, N'#9CA3AF') END AS COLOR_HEX,
               ISNULL(CONVERT(NVARCHAR(5), C.IN_TIME, 108), N'') AS IN_TIME,
               ISNULL(CONVERT(NVARCHAR(5), C.OUT_TIME, 108), N'') AS OUT_TIME,
               CASE WHEN C.LATE_MIN > 0 THEN N'Yes' ELSE N'No' END AS IS_LATE,
               C.IS_MARKED
        FROM #CELL C
        LEFT JOIN DBO.T_ATT_STATUS T ON T.ATT_STATUS_SRNO = C.ATT_STATUS_SRNO
        ORDER BY C.EMPLOYEE_SRNO, C.DAY_NO;

        ------------->  T3 : legend
        SELECT ATT_STATUS_SRNO, ATT_STATUS_NAME, SHORT_NAME, COLOR_HEX
        FROM DBO.T_ATT_STATUS WHERE D_FLAG = 'N' ORDER BY DISPLAY_ORDER;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   DG_M_HOLIDAY : holidays of one year (Settings > Holidays, FID 10)
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.DG_M_HOLIDAY
    @YEAR_NO    NUMERIC(18,0)  = 0,
    @FID        NUMERIC(18,0),
    @CUST_SRNO  NUMERIC(18,0),
    @UT_SRNO    NUMERIC(18,0),
    @USER_SRNO  NUMERIC(18,0),
    @ROLE_SRNO  NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CAN_EDIT_DELETE NVARCHAR(3) = N'No';
    DECLARE @FROM_DATE DATE;
    BEGIN TRY
        IF ISNULL(@YEAR_NO, 0) = 0 SET @YEAR_NO = YEAR(DBO.GET_DT_TZ());
        IF @YEAR_NO NOT BETWEEN 2000 AND 2100
        BEGIN RAISERROR('Select a valid year', 16, 1); RETURN; END
        SET @FROM_DATE = DATEFROMPARTS(@YEAR_NO, 1, 1);

        ------------->  Edit button flag
        SELECT @CAN_EDIT_DELETE = CAN_EDIT FROM DBO.M_FORM_ROLE_MAP
        WHERE ROLE_SRNO = @ROLE_SRNO AND FORM_SRNO = @FID AND D_FLAG = 'N';

        ------------->  T0 : holidays
        SELECT HOLIDAY_SRNO, CONVERT(NVARCHAR(10), HOLIDAY_DATE, 103) AS HOLIDAY_DATE,
               LEFT(DATENAME(WEEKDAY, HOLIDAY_DATE), 3) AS DAY_NAME, HOLIDAY_NAME, IS_PAID,
               @CAN_EDIT_DELETE AS CAN_EDIT_DELETE
        FROM DBO.M_HOLIDAY
        WHERE D_FLAG = 'N' AND HOLIDAY_DATE >= @FROM_DATE AND HOLIDAY_DATE < DATEADD(YEAR, 1, @FROM_DATE)
        ORDER BY HOLIDAY_DATE;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   DISP_M_HOLIDAY : one holiday (edit popup and edit log)
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.DISP_M_HOLIDAY
    @HOLIDAY_SRNO  NUMERIC(18,0)  = 0,
    @FID           NUMERIC(18,0),
    @CUST_SRNO     NUMERIC(18,0),
    @UT_SRNO       NUMERIC(18,0),
    @USER_SRNO     NUMERIC(18,0),
    @ROLE_SRNO     NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM DBO.M_HOLIDAY WHERE HOLIDAY_SRNO = @HOLIDAY_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Holiday not found', 16, 1); RETURN; END

        ------------->  T0 : the holiday
        SELECT HOLIDAY_SRNO, CONVERT(NVARCHAR(10), HOLIDAY_DATE, 103) AS HOLIDAY_DATE, HOLIDAY_NAME, IS_PAID
        FROM DBO.M_HOLIDAY WHERE HOLIDAY_SRNO = @HOLIDAY_SRNO AND D_FLAG = 'N';
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   IU_M_HOLIDAY : add (V_FLAG A) or edit (V_FLAG E) a holiday. One holiday per date.
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.IU_M_HOLIDAY
    @V_FLAG        CHAR(1)        = 'A',
    @HOLIDAY_SRNO  NUMERIC(18,0)  = 0,
    @HOLIDAY_DATE  DATE           = NULL,
    @HOLIDAY_NAME  NVARCHAR(100)  = '',
    @IS_PAID       NVARCHAR(3)    = N'Yes',
    @FID           NUMERIC(18,0),
    @CUST_SRNO     NUMERIC(18,0),
    @UT_SRNO       NUMERIC(18,0),
    @USER_SRNO     NUMERIC(18,0),
    @ROLE_SRNO     NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @MSG NVARCHAR(300);
    BEGIN TRY
        SET @HOLIDAY_NAME = LTRIM(RTRIM(ISNULL(@HOLIDAY_NAME, N'')));
        SET @IS_PAID = ISNULL(NULLIF(@IS_PAID, N''), N'Yes');

        ------------->  Required fields
        IF @V_FLAG NOT IN ('A', 'E')
        BEGIN RAISERROR('Invalid save flag', 16, 1); RETURN; END
        IF @HOLIDAY_DATE IS NULL
        BEGIN RAISERROR('Holiday date is required', 16, 1); RETURN; END
        IF @HOLIDAY_NAME = N''
        BEGIN RAISERROR('Holiday name is required', 16, 1); RETURN; END
        IF @IS_PAID NOT IN (N'Yes', N'No')
        BEGIN RAISERROR('Paid must be Yes or No', 16, 1); RETURN; END
        IF @V_FLAG = 'E' AND NOT EXISTS (SELECT 1 FROM DBO.M_HOLIDAY WHERE HOLIDAY_SRNO = @HOLIDAY_SRNO AND D_FLAG = 'N')
        BEGIN RAISERROR('Holiday not found', 16, 1); RETURN; END

        ------------->  One holiday per date
        IF EXISTS (SELECT 1 FROM DBO.M_HOLIDAY WHERE HOLIDAY_DATE = @HOLIDAY_DATE AND D_FLAG = 'N'
                   AND HOLIDAY_SRNO <> CASE WHEN @V_FLAG = 'E' THEN @HOLIDAY_SRNO ELSE 0 END)
        BEGIN
            SET @MSG = N'A holiday is already declared on ' + CONVERT(NVARCHAR(10), @HOLIDAY_DATE, 103);
            RAISERROR(@MSG, 16, 1); RETURN;
        END

        IF @V_FLAG = 'A'
        BEGIN
            ------------->  Add
            SELECT @HOLIDAY_SRNO = ISNULL(MAX(HOLIDAY_SRNO), 0) + 1 FROM DBO.M_HOLIDAY WITH (UPDLOCK, HOLDLOCK);
            INSERT INTO DBO.M_HOLIDAY (HOLIDAY_SRNO, HOLIDAY_DATE, HOLIDAY_NAME, IS_PAID, C_BY)
            VALUES (@HOLIDAY_SRNO, @HOLIDAY_DATE, @HOLIDAY_NAME, @IS_PAID, @USER_SRNO);
        END
        ELSE
        BEGIN
            ------------->  Edit
            UPDATE DBO.M_HOLIDAY SET HOLIDAY_DATE = @HOLIDAY_DATE, HOLIDAY_NAME = @HOLIDAY_NAME, IS_PAID = @IS_PAID,
                M_DATE = DBO.GET_DT_TZ(), M_BY = @USER_SRNO
            WHERE HOLIDAY_SRNO = @HOLIDAY_SRNO;
        END

        ------------->  T0 : saved key
        SELECT @HOLIDAY_SRNO AS HOLIDAY_SRNO;
        ------------->  T1 : edit-log metadata
        SELECT N'M_HOLIDAY' AS TABLE_NAME, @HOLIDAY_SRNO AS RECORD_SRNO, @HOLIDAY_NAME AS RECORD_REF;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO

/* =====================================================================================================
   DEL_M_HOLIDAY : soft-deletes a holiday. Marks already saved on that date stay as they are.
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE DBO.DEL_M_HOLIDAY
    @HOLIDAY_SRNO  NUMERIC(18,0)  = 0,
    @FID           NUMERIC(18,0),
    @CUST_SRNO     NUMERIC(18,0),
    @UT_SRNO       NUMERIC(18,0),
    @USER_SRNO     NUMERIC(18,0),
    @ROLE_SRNO     NUMERIC(18,0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @REF NVARCHAR(150);
    BEGIN TRY
        SELECT @REF = HOLIDAY_NAME + N' (' + CONVERT(NVARCHAR(10), HOLIDAY_DATE, 103) + N')'
        FROM DBO.M_HOLIDAY WHERE HOLIDAY_SRNO = @HOLIDAY_SRNO AND D_FLAG = 'N';
        IF @REF IS NULL
        BEGIN RAISERROR('Holiday not found', 16, 1); RETURN; END

        ------------->  Soft delete
        UPDATE DBO.M_HOLIDAY SET D_FLAG = 'Y', D_DATE = DBO.GET_DT_TZ(), D_BY = @USER_SRNO
        WHERE HOLIDAY_SRNO = @HOLIDAY_SRNO;

        ------------->  T0 : deleted key
        SELECT @HOLIDAY_SRNO AS HOLIDAY_SRNO;
        ------------->  T1 : edit-log metadata
        SELECT N'M_HOLIDAY' AS TABLE_NAME, @HOLIDAY_SRNO AS RECORD_SRNO, @REF AS RECORD_REF;
    END TRY
    BEGIN CATCH
        DECLARE @ERROR_MESSAGE NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@ERROR_MESSAGE, 16, 1);
    END CATCH
END
GO
