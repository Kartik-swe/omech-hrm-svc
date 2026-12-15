-- 02_EMPLOYEE_TABLES.sql
-- Omech HRM: employee registration (v1, 2026-12-15). Follows sql-server-table-design (new-project style).
-- Keys are NUMERIC(18,0), filled with MAX + 1 in the save SP (no IDENTITY). No FK constraints: save SPs check parent rows.
USE [DV_OMECH_HRM];
GO

------------->  Plant-wide settings, one row per setting, so settings can be added or removed without changing the table. Code reads a setting by its fixed CONFIG_SRNO.
CREATE TABLE DBO.M_CONFIG (
    CONFIG_SRNO          NUMERIC(18,0)  NOT NULL,
    CONFIG_NAME          NVARCHAR(100)  NOT NULL,
    CONFIG_VALUE         NVARCHAR(200)  NOT NULL,
    VALUE_TYPE           NVARCHAR(10)   NOT NULL,
    CONFIG_GROUP         NVARCHAR(50)   NOT NULL,
    DISPLAY_ORDER        NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_CONFIG_DISPLAY_ORDER DEFAULT (0),
    CONFIG_DESC          NVARCHAR(300)  NULL    ,
    IS_ACTIVE            CHAR(1)        NOT NULL CONSTRAINT DF_M_CONFIG_IS_ACTIVE DEFAULT ('Y'),
    C_DATE               DATETIME       NOT NULL CONSTRAINT DF_M_CONFIG_C_DATE DEFAULT (DBO.GET_DT_TZ()),
    C_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_CONFIG_C_BY DEFAULT (0),
    M_DATE               DATETIME       NULL    ,
    M_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_CONFIG_M_BY DEFAULT (0),
    D_FLAG               CHAR(1)        NOT NULL CONSTRAINT DF_M_CONFIG_D_FLAG DEFAULT ('N'),
    D_DATE               DATETIME       NULL    ,
    D_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_CONFIG_D_BY DEFAULT (0),
    CONSTRAINT PK_M_CONFIG PRIMARY KEY (CONFIG_SRNO),
    CONSTRAINT UQ_M_CONFIG_CONFIG_NAME UNIQUE (CONFIG_NAME)
);
GO

------------->  Workforce category: 1 = Permanent staff (monthly salary), 2 = Contractual, 3 = Contractual worker (daily wage). Changed only by script.
CREATE TABLE DBO.T_EMP_CATEGORY (
    EMP_CATEGORY_SRNO    NUMERIC(18,0)  NOT NULL,
    EMP_CATEGORY_NAME    NVARCHAR(100)  NOT NULL,
    IS_ACTIVE            CHAR(1)        NOT NULL CONSTRAINT DF_T_EMP_CATEGORY_IS_ACTIVE DEFAULT ('Y'),
    C_DATE               DATETIME       NOT NULL CONSTRAINT DF_T_EMP_CATEGORY_C_DATE DEFAULT (DBO.GET_DT_TZ()),
    C_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_T_EMP_CATEGORY_C_BY DEFAULT (0),
    M_DATE               DATETIME       NULL    ,
    M_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_T_EMP_CATEGORY_M_BY DEFAULT (0),
    D_FLAG               CHAR(1)        NOT NULL CONSTRAINT DF_T_EMP_CATEGORY_D_FLAG DEFAULT ('N'),
    D_DATE               DATETIME       NULL    ,
    D_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_T_EMP_CATEGORY_D_BY DEFAULT (0),
    CONSTRAINT PK_T_EMP_CATEGORY PRIMARY KEY (EMP_CATEGORY_SRNO),
    CONSTRAINT UQ_T_EMP_CATEGORY_EMP_CATEGORY_NAME UNIQUE (EMP_CATEGORY_NAME)
);
GO

------------->  Plant departments, picked in the employee form.
CREATE TABLE DBO.M_DEPARTMENT (
    DEPARTMENT_SRNO      NUMERIC(18,0)  NOT NULL,
    DEPARTMENT_CODE      NVARCHAR(20)   NOT NULL,
    DEPARTMENT_NAME      NVARCHAR(150)  NOT NULL,
    HEAD_EMPLOYEE_SRNO   NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_DEPARTMENT_HEAD_EMPLOYEE_SRNO DEFAULT (0),
    IS_ACTIVE            CHAR(1)        NOT NULL CONSTRAINT DF_M_DEPARTMENT_IS_ACTIVE DEFAULT ('Y'),
    C_DATE               DATETIME       NOT NULL CONSTRAINT DF_M_DEPARTMENT_C_DATE DEFAULT (DBO.GET_DT_TZ()),
    C_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_DEPARTMENT_C_BY DEFAULT (0),
    M_DATE               DATETIME       NULL    ,
    M_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_DEPARTMENT_M_BY DEFAULT (0),
    D_FLAG               CHAR(1)        NOT NULL CONSTRAINT DF_M_DEPARTMENT_D_FLAG DEFAULT ('N'),
    D_DATE               DATETIME       NULL    ,
    D_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_DEPARTMENT_D_BY DEFAULT (0),
    CONSTRAINT PK_M_DEPARTMENT PRIMARY KEY (DEPARTMENT_SRNO),
    CONSTRAINT UQ_M_DEPARTMENT_DEPARTMENT_CODE UNIQUE (DEPARTMENT_CODE),
    CONSTRAINT UQ_M_DEPARTMENT_DEPARTMENT_NAME UNIQUE (DEPARTMENT_NAME)
);
GO
CREATE INDEX IX_M_DEPARTMENT_HEAD_EMPLOYEE_SRNO ON DBO.M_DEPARTMENT (HEAD_EMPLOYEE_SRNO);
GO

------------->  Shift timings, picked in the employee form (Settings > Plant Shifts). Grace is plant-wide, in M_CONFIG.
CREATE TABLE DBO.M_SHIFT (
    SHIFT_SRNO           NUMERIC(18,0)  NOT NULL,
    SHIFT_CODE           NVARCHAR(20)   NOT NULL,
    SHIFT_NAME           NVARCHAR(100)  NOT NULL,
    START_TIME           TIME(0)        NOT NULL,
    END_TIME             TIME(0)        NOT NULL,
    IS_ACTIVE            CHAR(1)        NOT NULL CONSTRAINT DF_M_SHIFT_IS_ACTIVE DEFAULT ('Y'),
    C_DATE               DATETIME       NOT NULL CONSTRAINT DF_M_SHIFT_C_DATE DEFAULT (DBO.GET_DT_TZ()),
    C_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_SHIFT_C_BY DEFAULT (0),
    M_DATE               DATETIME       NULL    ,
    M_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_SHIFT_M_BY DEFAULT (0),
    D_FLAG               CHAR(1)        NOT NULL CONSTRAINT DF_M_SHIFT_D_FLAG DEFAULT ('N'),
    D_DATE               DATETIME       NULL    ,
    D_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_SHIFT_D_BY DEFAULT (0),
    CONSTRAINT PK_M_SHIFT PRIMARY KEY (SHIFT_SRNO),
    CONSTRAINT UQ_M_SHIFT_SHIFT_CODE UNIQUE (SHIFT_CODE)
);
GO

------------->  One row per worker or staff member: job, wage, bank and statutory (UAN / PF / ESI) details.
CREATE TABLE DBO.M_EMPLOYEE (
    EMPLOYEE_SRNO        NUMERIC(18,0)  NOT NULL,
    EMPLOYEE_CODE        NVARCHAR(20)   NOT NULL,
    EMPLOYEE_NAME        NVARCHAR(150)  NOT NULL,
    DESIGNATION          NVARCHAR(100)  NULL    ,
    EMP_CATEGORY_SRNO    NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_EMP_CATEGORY_SRNO DEFAULT (0),
    DEPARTMENT_SRNO      NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_DEPARTMENT_SRNO DEFAULT (0),
    SHIFT_SRNO           NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_SHIFT_SRNO DEFAULT (0),
    WAGE_AMT             NUMERIC(18,2)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_WAGE_AMT DEFAULT (0),
    JOINING_DATE         DATE           NOT NULL,
    MOBILE_NO            NVARCHAR(20)   NULL    ,
    EMAIL                NVARCHAR(150)  NULL    ,
    WEEKLY_OFF_DAY       NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_WEEKLY_OFF_DAY DEFAULT (0),
    UAN_NO               NVARCHAR(12)   NULL    ,
    PF_NO                NVARCHAR(30)   NULL    ,
    ESI_NO               NVARCHAR(20)   NULL    ,
    BANK_NAME            NVARCHAR(100)  NULL    ,
    BANK_ACC_NO          NVARCHAR(30)   NULL    ,
    IFSC_CODE            NVARCHAR(11)   NULL    ,
    IS_ACTIVE            CHAR(1)        NOT NULL CONSTRAINT DF_M_EMPLOYEE_IS_ACTIVE DEFAULT ('Y'),
    C_DATE               DATETIME       NOT NULL CONSTRAINT DF_M_EMPLOYEE_C_DATE DEFAULT (DBO.GET_DT_TZ()),
    C_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_C_BY DEFAULT (0),
    M_DATE               DATETIME       NULL    ,
    M_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_M_BY DEFAULT (0),
    D_FLAG               CHAR(1)        NOT NULL CONSTRAINT DF_M_EMPLOYEE_D_FLAG DEFAULT ('N'),
    D_DATE               DATETIME       NULL    ,
    D_BY                 NUMERIC(18,0)  NOT NULL CONSTRAINT DF_M_EMPLOYEE_D_BY DEFAULT (0),
    CONSTRAINT PK_M_EMPLOYEE PRIMARY KEY (EMPLOYEE_SRNO),
    CONSTRAINT UQ_M_EMPLOYEE_EMPLOYEE_CODE UNIQUE (EMPLOYEE_CODE)
);
GO
CREATE INDEX IX_M_EMPLOYEE_EMP_CATEGORY_SRNO ON DBO.M_EMPLOYEE (EMP_CATEGORY_SRNO);
GO
CREATE INDEX IX_M_EMPLOYEE_DEPARTMENT_SRNO ON DBO.M_EMPLOYEE (DEPARTMENT_SRNO);
GO
CREATE INDEX IX_M_EMPLOYEE_SHIFT_SRNO ON DBO.M_EMPLOYEE (SHIFT_SRNO);
GO

------------->  Seed data. T_EMP_CATEGORY numbers are fixed; code uses them directly
INSERT INTO DBO.T_EMP_CATEGORY (EMP_CATEGORY_SRNO, EMP_CATEGORY_NAME) VALUES
 (1, N'Permanent staff'), (2, N'Contractual'), (3, N'Contractual worker');
------------->  Settings rows. CONFIG_SRNO is fixed: code reads each setting by this number, never reuse one
INSERT INTO DBO.M_CONFIG (CONFIG_SRNO, CONFIG_NAME, CONFIG_VALUE, VALUE_TYPE, CONFIG_GROUP, DISPLAY_ORDER, CONFIG_DESC) VALUES
 (1, N'Grace minutes', N'15', N'Number', N'Late-Mark & Grace', 1, N'Minutes after shift start before a late mark'),
 (2, N'Staff code prefix', N'OM-1', N'Text', N'Employee', 1, N'Employee code prefix for permanent staff'),
 (3, N'Contract code prefix', N'OM-2', N'Text', N'Employee', 2, N'Employee code prefix for contractual workers'),
 (4, N'Basic % of gross', N'45', N'Percent', N'Payroll', 1, N'Basic = monthly gross x this %'),
 (5, N'HRA % of basic', N'20', N'Percent', N'Payroll', 2, N'HRA = basic x this %'),
 (6, N'DA % of basic', N'15', N'Percent', N'Payroll', 3, N'DA = basic x this %');
------------->  Starting departments and shifts (same as the app's current data; edit later from Settings)
INSERT INTO DBO.M_DEPARTMENT (DEPARTMENT_SRNO, DEPARTMENT_CODE, DEPARTMENT_NAME) VALUES
 (1, N'MILL-01', N'Tube Mill #1 (ERW High Frequency)'), (2, N'MILL-02', N'Tube Mill #2 (Seamless Heavy Gauge)'),
 (3, N'GALV-01', N'Galvanizing & Zinc Coating Unit'), (4, N'PICK-01', N'Pickling & Chemical Treatment'),
 (5, N'QA-HYDRO', N'Hydro-Testing & Ultrasonic QA'), (6, N'MAINT-01', N'Maintenance & Electrical Utilities'),
 (7, N'LOG-YARD', N'Logistics, Yard & Pipe Bundling'), (8, N'ADMIN-HR', N'Plant Administration & Accounts');
INSERT INTO DBO.M_SHIFT (SHIFT_SRNO, SHIFT_CODE, SHIFT_NAME, START_TIME, END_TIME) VALUES
 (1, N'SH-A', N'Shift A (Morning)', '06:00', '14:00'), (2, N'SH-B', N'Shift B (Evening)', '14:00', '22:00'),
 (3, N'SH-C', N'Shift C (Night)', '22:00', '06:00'), (4, N'SH-GEN', N'General Shift (Office)', '09:00', '17:30');
GO
