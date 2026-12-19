using System.Diagnostics;

const int maxPhotoBytes = 2 * 1024 * 1024;
var listenAddress = Environment.GetEnvironmentVariable("HIK_ENROLLER_LISTEN_ADDRESS") ?? "127.0.0.1";
if (!System.Net.IPAddress.TryParse(listenAddress, out var listenIp) ||
    (listenIp.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork) ||
    (listenIp.Equals(System.Net.IPAddress.Any) || listenIp.Equals(System.Net.IPAddress.Broadcast)))
{
    Console.Error.WriteLine("La IP de escucha debe ser una dirección IPv4 concreta de esta PC.");
    return;
}
var listenUrl = $"http://{listenAddress}:49176";
var allowedOrigins = (Environment.GetEnvironmentVariable("HIK_ENROLLER_ALLOWED_ORIGINS") ?? "")
    .Split(';', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
    .Select(value => value.TrimEnd('/'))
    .ToHashSet(StringComparer.Ordinal);
var sdkDir = Environment.GetEnvironmentVariable("HIK_ENROLLER_SDK_DIR") ?? "";
var captureExe = Path.Combine(AppContext.BaseDirectory, "HikEnroller.exe");
if (allowedOrigins.Count == 0 || !File.Exists(captureExe) ||
    !File.Exists(Path.Combine(sdkDir, "HCNetSDK.dll")))
{
    Console.Error.WriteLine("Faltan orígenes autorizados, ejecutable o HCNetSDK.dll.");
    return;
}

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls(listenAddress == "127.0.0.1" ? [listenUrl] : [listenUrl, "http://127.0.0.1:49176"]);
var app = builder.Build();
var captureLock = new SemaphoreSlim(1, 1);

app.Use(async (context, next) =>
{
    var origin = context.Request.Headers.Origin.ToString().TrimEnd('/');
    if (origin.Length == 0 || !allowedOrigins.Contains(origin))
    {
        context.Response.StatusCode = StatusCodes.Status403Forbidden;
        return;
    }
    context.Response.Headers.AccessControlAllowOrigin = origin;
    context.Response.Headers.Vary = "Origin";
    context.Response.Headers["Access-Control-Allow-Private-Network"] = "true";
    context.Response.Headers.CacheControl = "no-store";
    if (context.Request.Method == "OPTIONS")
    {
        context.Response.Headers.AccessControlAllowMethods = "GET, POST, OPTIONS";
        context.Response.Headers.AccessControlAllowHeaders = "X-Hik-Enroller-Key";
        context.Response.StatusCode = StatusCodes.Status204NoContent;
        return;
    }
    await next();
});

app.MapGet("/health", () => Results.Json(new { available = true }));
app.MapPost("/capture", (Delegate)((HttpContext context) => RunEnroller("capture", context)));
app.MapPost("/read-card", (Delegate)((HttpContext context) => RunEnroller("read-card", context)));

async Task<IResult> RunEnroller(string action, HttpContext context)
{
    if (!await captureLock.WaitAsync(0))
        return Results.Json(new { error = "El enrollador está ocupado." }, statusCode: 409);
    var output = Path.Combine(Path.GetTempPath(), $"hik-face-{Guid.NewGuid():N}.jpg");
    try
    {
        using var process = new Process();
        process.StartInfo = new ProcessStartInfo(captureExe, action)
        {
            WorkingDirectory = sdkDir,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardError = true,
            RedirectStandardOutput = true,
        };
        process.StartInfo.Environment["HIK_ENROLLER_OUTPUT"] = output;
        process.Start();
        var stderr = process.StandardError.ReadToEndAsync();
        var stdout = process.StandardOutput.ReadToEndAsync();
        try { await process.WaitForExitAsync(context.RequestAborted).WaitAsync(TimeSpan.FromSeconds(action == "read-card" ? 65 : 55)); }
        catch
        {
            if (!process.HasExited) process.Kill(entireProcessTree: true);
            throw new Exception(action == "read-card" ? "La lectura de tarjeta excedió el tiempo de espera." : "La captura excedió el tiempo de espera.");
        }
        var outputText = await stdout;
        var error = await stderr;
        if (process.ExitCode != 0) throw new Exception(error.Trim().Length > 0 ? error.Trim() : action == "read-card" ? "No se pudo leer la tarjeta." : "El enrollador no pudo capturar la foto.");
        if (action == "read-card")
        {
            const string cardMarker = "HIK_CARD_NUMBER:";
            var cardLine = outputText.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                .FirstOrDefault(line => line.StartsWith(cardMarker, StringComparison.Ordinal));
            if (cardLine is null)
                throw new Exception("El SDK respondió, pero el agente no pudo identificar el número de tarjeta. Vuelve a intentar la lectura.");
            var cardNumber = cardLine[cardMarker.Length..].Trim();
            if (cardNumber.Length is < 1 or > 32 || cardNumber.Any(ch => !char.IsAsciiLetterOrDigit(ch)))
                throw new Exception("El enrollador no devolvió un número de tarjeta válido.");
            return Results.Json(new { cardNumber });
        }
        var photo = await File.ReadAllBytesAsync(output);
        if (photo.Length < 4 || photo.Length > maxPhotoBytes || photo[0] != 0xff || photo[1] != 0xd8)
            throw new Exception("El enrollador no devolvió una foto JPEG válida.");
        return Results.File(photo, "image/jpeg");
    }
    catch (Exception error)
    {
        return Results.Json(new { error = error.Message }, statusCode: 502);
    }
    finally
    {
        if (File.Exists(output)) File.Delete(output);
        captureLock.Release();
    }
}

Console.WriteLine($"Agente del enrollador activo en {listenUrl}. Orígenes permitidos: {string.Join(", ", allowedOrigins)}");
await app.RunAsync();
