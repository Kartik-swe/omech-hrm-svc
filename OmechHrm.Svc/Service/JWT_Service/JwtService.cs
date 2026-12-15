using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;
using Newtonsoft.Json;
using OmechHrm.Svc.Models.DefaultParameters;
using OmechHrm.Svc.Models.Response_Model;
using OmechHrm.Svc.Service.DF_VD;

namespace OmechHrm.Svc.Service.JWT_Service;

/// <summary>Issues JWT tokens. Settings: Jwt:Key (32+ characters), Jwt:Issuer, Jwt:Audience, Jwt:DurationInMinutes.</summary>
public class JwtService
{
    private readonly IConfiguration _configuration;

    public JwtService(IConfiguration configuration) => _configuration = configuration;

    /// <summary>Token lifetime in minutes (Jwt:DurationInMinutes). Also returned to the UI as Token_Exp_Duration.</summary>
    public int DurationInMinutes => _configuration.GetValue("Jwt:DurationInMinutes", 480);

    /// <summary>
    /// Creates a token with the claims user_srno, ut_srno, role_srno, df_para, the user's name, and role_srno again
    /// as the standard Role claim (so [Authorize(Roles = "1")] works). Never put an OTP or password in a token.
    /// </summary>
    public string GenerateToken(DefaultParameterModel df, string userName)
    {
        var claims = new List<Claim>
        {
            new("user_srno", df.USER_SRNO.ToString()),
            new("ut_srno", df.UT_SRNO.ToString()),
            new("role_srno", df.ROLE_SRNO.ToString()),
            new(DFValidationService.DfParaClaim, df.ToDfPara()),
            new(ClaimTypes.Name, userName),
            new(ClaimTypes.Role, df.ROLE_SRNO.ToString())
        };

        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(_configuration["Jwt:Key"]!));
        var token = new JwtSecurityToken(
            issuer: _configuration["Jwt:Issuer"],
            audience: _configuration["Jwt:Audience"],
            claims: claims,
            expires: DateTime.UtcNow.AddMinutes(DurationInMinutes),
            signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256));

        return new JwtSecurityTokenHandler().WriteToken(token);
    }
}

/// <summary>JWT bearer setup.</summary>
public static class JwtServiceExtensions
{
    /// <summary>
    /// Validates issuer, audience, lifetime and signing key. A missing, bad or expired token returns HTTP 401 with
    /// the standard body { "msgId": -1, "msg": "Invalid or Expired Token" }.
    /// </summary>
    public static IServiceCollection AddJwtAuthentication(this IServiceCollection services, IConfiguration configuration)
    {
        string key = configuration["Jwt:Key"] ?? "";
        if (key.Length < 32)
            throw new InvalidOperationException("Jwt:Key must be set and at least 32 characters.");

        services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
            .AddJwtBearer(options =>
            {
                options.MapInboundClaims = false;   // keep claim names as written (user_srno, df_para ...)
                options.TokenValidationParameters = new TokenValidationParameters
                {
                    ValidateIssuer = true,
                    ValidateAudience = true,
                    ValidateLifetime = true,
                    ValidateIssuerSigningKey = true,
                    ValidIssuer = configuration["Jwt:Issuer"],
                    ValidAudience = configuration["Jwt:Audience"],
                    IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(key)),
                    ClockSkew = TimeSpan.FromMinutes(1),
                    NameClaimType = ClaimTypes.Name,
                    RoleClaimType = ClaimTypes.Role
                };
                options.Events = new JwtBearerEvents
                {
                    OnChallenge = async context =>
                    {
                        context.HandleResponse();
                        context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                        context.Response.ContentType = "application/json";
                        var body = new MsgResponse("Invalid or Expired Token", MsgResponse.Codes.Error);
                        await context.Response.WriteAsync(JsonConvert.SerializeObject(new { msgId = body.MsgId, msg = body.Msg }));
                    }
                };
            });

        services.AddScoped<JwtService>();
        return services;
    }
}
