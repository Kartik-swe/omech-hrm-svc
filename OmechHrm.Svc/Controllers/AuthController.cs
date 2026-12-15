using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Repositories.Auth;
using static OmechHrm.Svc.Models.Auth.AuthComModel;

namespace OmechHrm.Svc.Controllers;

/// <summary>
/// Login, relogin and logout. The only controller with anonymous APIs.
/// </summary>
[ApiController]
[Route("api/[controller]")]
[Tags("Auth")]
public class AuthController : ControllerBase
{
    private readonly IAuthRepositories _authRepositories;

    public AuthController(IAuthRepositories authRepositories) => _authRepositories = authRepositories;

    /// <summary>Logs a user in with user name and password, and returns the JWT token.</summary>
    /// <remarks>
    /// **Used by:** Login page, Sign in button.
    /// **SP:** GET_USER_LOGIN_DETAILS, then IU_LG_LOGIN (login log).
    ///
    /// **Request:**
    ///
    ///     { "SEC_KEY": "&lt;key&gt;", "USER_NAME": "admin", "PASSWORD": "&lt;password&gt;", "DEVICE_INFO": "Chrome on Windows" }
    ///
    /// **Response (msgId 1):** msg = { Token, Token_Exp_Duration (minutes), T0: [user: USER_SRNO, DISPLAY_NAME, ROLE_SRNO, ROLE_NAME ...],
    /// T1: [menu forms with CAN_VIEW / CAN_ADD / CAN_EDIT / CAN_DELETE] }.
    /// Send the token as "Authorization: Bearer &lt;token&gt;" on every other API, and call Get_user_Relogin before Token_Exp_Duration ends.
    ///
    /// **Response (msgId 0):** msg = "Invalid user name or password", or the block reason (e.g. inactive login).
    /// </remarks>
    [AllowAnonymous]
    [HttpPost("Get_user_login")]
    public async Task<ActionResult<MsgResponse>> Get_user_login([FromBody] GetUserLoginModel model)
    {
        var result = await _authRepositories.Get_user_login(model, ClientIp());
        return Ok(result);
    }

    /// <summary>Issues a fresh token from the current one, so the session stays alive.</summary>
    /// <remarks>
    /// **Used by:** the UI's timer, a few minutes before Token_Exp_Duration ends.
    /// **Response (msgId 1):** msg = { Token, Token_Exp_Duration }.
    /// </remarks>
    [Authorize]
    [HttpPost("Get_user_Relogin")]
    public async Task<ActionResult<MsgResponse>> Get_user_Relogin()
    {
        var result = await _authRepositories.Get_user_Relogin(ClientIp());
        return Ok(result);
    }

    /// <summary>Records the logout in the login log.</summary>
    /// <remarks>
    /// **Used by:** Logout menu item. The UI then deletes its token.
    /// **SP:** IU_LG_LOGIN (LOGIN_STATUS = Logout).
    /// **Response (msgId 1):** msg = "Logged out".
    /// </remarks>
    [Authorize]
    [HttpPost("Get_user_Logout")]
    public async Task<ActionResult<MsgResponse>> Get_user_Logout()
    {
        var result = await _authRepositories.Get_user_Logout(ClientIp());
        return Ok(result);
    }

    private string ClientIp() => HttpContext.Connection.RemoteIpAddress?.ToString() ?? "";
}
