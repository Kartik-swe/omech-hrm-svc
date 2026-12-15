-- 04_SEED.sql
-- Omech HRM: starting rights for HR (v1, 2026-12-15). Admin rights are seeded in script 01.
-- The Admin login itself is NOT created here: the API creates it on first start from the server .env
-- (AdminSetup__UserName / AdminSetup__InitialPassword), so no password or hash is ever in a script.
USE [DV_OMECH_HRM];
GO

------------->  HR (ROLE_SRNO 2): view Dashboard; view, add and edit Workers. No delete yet.
------------->  Keys continue after Admin's rows (Admin used FORM_ROLE_MAP_SRNO 1-9 in script 01)
IF NOT EXISTS (SELECT 1 FROM DBO.M_FORM_ROLE_MAP WHERE ROLE_SRNO = 2)
BEGIN
    DECLARE @NEXT NUMERIC(18,0);
    SELECT @NEXT = ISNULL(MAX(FORM_ROLE_MAP_SRNO), 0) FROM DBO.M_FORM_ROLE_MAP;

    INSERT INTO DBO.M_FORM_ROLE_MAP (FORM_ROLE_MAP_SRNO, ROLE_SRNO, FORM_SRNO, CAN_VIEW, CAN_ADD, CAN_EDIT, CAN_DELETE) VALUES
     (@NEXT + 1, 2, 1, N'Yes', N'No',  N'No',  N'No'),
     (@NEXT + 2, 2, 4, N'Yes', N'Yes', N'Yes', N'No');
END
GO

------------->  Check
SELECT R.ROLE_NAME, F.FORM_NAME, M.CAN_VIEW, M.CAN_ADD, M.CAN_EDIT, M.CAN_DELETE
FROM DBO.M_FORM_ROLE_MAP M
JOIN DBO.T_USER_ROLE R ON R.ROLE_SRNO = M.ROLE_SRNO
JOIN DBO.M_FORM_MASTER F ON F.FORM_SRNO = M.FORM_SRNO
WHERE M.D_FLAG = 'N'
ORDER BY M.ROLE_SRNO, F.DISPLAY_ORDER;
GO
