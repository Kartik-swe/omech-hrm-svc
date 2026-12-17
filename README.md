# Omech HRM SVC

.NET 8 API for Omech HRM. Follows the "SVC (.NET API) – Structure & Best Practices" template (ROCHE_MP_SVC pattern).
Runs as one Docker container on the shared MediLink droplet, using the shared SQL Server 2022 (database `DV_OMECH_HRM`).

## Layout
```
OmechHrm.Svc/
  Controllers/      AuthController (login, relogin, logout) + HrmController (all other APIs, [Tags] per module)
  Database/         DbConnectionFactory, DapperRepository.MultiTableData (T0..Tn), SpParams (default params)
  Models/           DefaultParameters, Response_Model (MsgResponse), Auth/, Workers/, Settings/ (one nested class per API)
  Repositories/     Auth/, Workers/, Settings/ — one method per API, same name as the API
  Service/          Api_Executor (the one common function: log, DF_PARA, SEC_KEY, permission, SP, errors),
                    JWT_Service, Swagger_Services, DF_VD, UserPermission, Log_Service, EditLog_Service,
                    Background_Task, ServiceExtention (all DI), Startup_Task (first Admin)
  Utils/            CommonUtils (dd/MM/yyyy dates, log key)
db/                 00_SETUP_DATABASE, 01-02 tables, 03 procedures, 04 seed, 05 user procedures, fixes/ (later changes: 06-07 attendance, muster roll, holidays)
deploy/             docker-compose.yml, db-migrate.sh
.github/workflows/  ci.yml, deploy.yml, deploy-ui.yml
```

## Contract
- 1 API = 1 SP (`Iu_M_Employee` -> `IU_M_EMPLOYEE`). No SQL in C#.
- Every response: HTTP 200 `{ "msgId": 1 | 0 | -1 | -2, "msg": ... }`. Success data is `{ "T0": [...], "T1": [...] }`
  straight from the SP, so a new column or SELECT needs no API change.
- SP errors: `RAISERROR('<message>', 16, 1)` -> `{ msgId: -1, msg: '<message>' }`. Other errors -> short text; detail in the server log.
- Default parameters come from the token claim `df_para` = `CUST_SRNO~UT_SRNO~USER_SRNO~ROLE_SRNO` and go last to every SP:
  `@FID, @CUST_SRNO, @UT_SRNO, @USER_SRNO, @ROLE_SRNO`. The UI sends only `SEC_KEY` and `FID`.

## Settings (environment variables on the server; never commit values)
| Variable (.env)          | App key                         |
|--------------------------|---------------------------------|
| DB_CONNECTION            | ConnectionStrings:DBWeb         |
| JWT_SECRET (32+ chars)   | Jwt:Key                         |
| SEC_KEY                  | AppSettings:SecKey              |
| CORS_ORIGINS (comma-separated list; default `*` = any, dev only) | AppSettings:AllowedOrigins[0]   |
| ENABLE_SWAGGER (Y/N)     | AppSettings:EnableSwagger       |
| ADMIN_INITIAL_PASSWORD   | AdminSetup:InitialPassword (first start only; remove after) |

## Run locally
Set the variables above with `dotnet user-secrets` or environment variables, then `dotnet run` in `OmechHrm.Svc` and open `/swagger`.

## Web UI
The React UI lives in `Kartik-swe/omech-hrm-aistudio` (pushed by Google AI Studio). The **Deploy UI** workflow checks its
`main` every 5 minutes, builds it (`VITE_API_BASE` = this site, `VITE_SEC_KEY` read from the droplet's `.env`) and copies the
files to `/opt/omechhrm/ui`, which this container serves as `wwwroot`:
- UI: https://omechhrm.142.93.213.61.sslip.io/
- API: https://omechhrm.142.93.213.61.sslip.io/api/... (same site, so no CORS needed for the UI)
