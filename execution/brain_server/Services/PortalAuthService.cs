using System.Security.Cryptography;
using System.Text;

namespace SipeAgentBrain.Server.Services;

public static class PortalAuthService
{
    public const string SessionCookieName = "sipe_portal_session";
    private const int SaltSize = 16;
    private const int KeySize = 32;
    private const int Iterations = 100_000;
    private const int MinIterations = 10_000;
    private const int MaxIterations = 500_000;

    public const int MinPasswordLength = 10;
    public const int MaxPasswordLength = 128;

    public static (bool Ok, string? Error) ValidatePasswordPolicy(string? password)
    {
        if (string.IsNullOrEmpty(password) || password.Length < MinPasswordLength)
            return (false, $"La contraseña debe tener al menos {MinPasswordLength} caracteres.");
        if (password.Length > MaxPasswordLength)
            return (false, $"La contraseña no debe exceder {MaxPasswordLength} caracteres.");

        int classes = 0;
        if (password.Any(char.IsUpper)) classes++;
        if (password.Any(char.IsLower)) classes++;
        if (password.Any(char.IsDigit)) classes++;
        if (password.Any(c => !char.IsLetterOrDigit(c))) classes++;

        if (classes < 3)
            return (false, "La contraseña debe combinar al menos 3 de 4 tipos: mayúsculas, minúsculas, números y símbolos.");

        return (true, null);
    }

    public static bool FixedTimeEquals(string? provided, string? expected)
    {
        if (string.IsNullOrEmpty(provided) || string.IsNullOrEmpty(expected))
            return false;

        var providedDigest = SHA256.HashData(Encoding.UTF8.GetBytes(provided));
        var expectedDigest = SHA256.HashData(Encoding.UTF8.GetBytes(expected));
        return CryptographicOperations.FixedTimeEquals(providedDigest, expectedDigest);
    }

    public static string HashPassword(string password)
    {
        var salt = RandomNumberGenerator.GetBytes(SaltSize);
        var key = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, HashAlgorithmName.SHA256, KeySize);
        return $"PBKDF2${Iterations}${Convert.ToBase64String(salt)}${Convert.ToBase64String(key)}";
    }

    public static bool VerifyPassword(string password, string? storedHash)
    {
        if (string.IsNullOrWhiteSpace(password) || password.Length > MaxPasswordLength || string.IsNullOrWhiteSpace(storedHash))
            return false;

        var parts = storedHash.Split('$');
        if (parts.Length != 4 || parts[0] != "PBKDF2")
            return false;

        if (!int.TryParse(parts[1], out var iterations) || iterations < MinIterations || iterations > MaxIterations)
            return false;

        try
        {
            var salt = Convert.FromBase64String(parts[2]);
            var expectedKey = Convert.FromBase64String(parts[3]);
            var actualKey = Rfc2898DeriveBytes.Pbkdf2(password, salt, iterations, HashAlgorithmName.SHA256, expectedKey.Length);
            return CryptographicOperations.FixedTimeEquals(actualKey, expectedKey);
        }
        catch
        {
            return false;
        }
    }

    public static (string RawToken, string TokenHash) GenerateSessionToken()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        var raw = Convert.ToBase64String(bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=');
        return (raw, HashToken(raw));
    }

    public static string HashToken(string rawToken)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(rawToken));
        return Convert.ToHexString(hash);
    }
}
