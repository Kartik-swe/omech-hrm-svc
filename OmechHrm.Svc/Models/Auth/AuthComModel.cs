namespace OmechHrm.Svc.Models.Auth;

/// <summary>Request models of AuthController, one nested class per API.</summary>
public class AuthComModel
{
    /// <summary>Get_user_login request. Anonymous, so it does not inherit DefaultComParaModel; SEC_KEY is still required.</summary>
    public class GetUserLoginModel
    {
        /// <summary>Shared API key (AppSettings:SecKey).</summary>
        public string SEC_KEY { get; set; } = "";

        /// <summary>Login user name (M_USER.USER_NAME), e.g. admin.</summary>
        public string USER_NAME { get; set; } = "";

        /// <summary>Password as typed. Checked against the BCrypt hash; never stored, logged or sent to SQL.</summary>
        public string PASSWORD { get; set; } = "";

        /// <summary>Optional: browser / device text, saved in the login log.</summary>
        public string? DEVICE_INFO { get; set; }
    }
}
