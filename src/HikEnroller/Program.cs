using System.Runtime.InteropServices;
using System.Text.Json;

internal static class Program
{
    private const uint CaptureFaceCommand = 2510; // NET_DVR_CAPTURE_FACE_INFO, HCNetSDK.h
    private const uint CallbackStatus = 0;
    private const uint CallbackData = 2;
    private const uint StatusFailed = 1002;
    private const int MaxFaceBytes = 2 * 1024 * 1024;
    private static RemoteConfigCallback? callback;

    private static async Task<int> Main(string[] args)
    {
        if (args.Length != 1 || (args[0] != "probe" && args[0] != "capture" && args[0] != "read-card"))
        {
            Console.Error.WriteLine("Uso: HikEnroller probe|capture|read-card");
            return 2;
        }

        string? sdkDir = Environment.GetEnvironmentVariable("HIK_ENROLLER_SDK_DIR");
        string? host = Environment.GetEnvironmentVariable("HIK_ENROLLER_HOST");
        string? username = Environment.GetEnvironmentVariable("HIK_ENROLLER_USER");
        string? password = Environment.GetEnvironmentVariable("HIK_ENROLLER_PASSWORD");
        if (string.IsNullOrWhiteSpace(sdkDir) || !File.Exists(Path.Combine(sdkDir, "HCNetSDK.dll")) ||
            string.IsNullOrWhiteSpace(host) || string.IsNullOrWhiteSpace(username) || string.IsNullOrEmpty(password))
        {
            Console.Error.WriteLine("Falta configurar el SDK, la IP o las credenciales del enrollador.");
            return 2;
        }
        if (!System.Net.IPAddress.TryParse(host, out _))
        {
            Console.Error.WriteLine("La IP del enrollador no es válida.");
            return 2;
        }

        NativeLibrary.SetDllImportResolver(typeof(Program).Assembly, (library, _, _) =>
            library == "HCNetSDK" ? NativeLibrary.Load(Path.Combine(sdkDir, "HCNetSDK.dll")) : IntPtr.Zero);
        Environment.CurrentDirectory = sdkDir;
        Environment.SetEnvironmentVariable("PATH", sdkDir + Path.PathSeparator + Environment.GetEnvironmentVariable("PATH"));

        int userId = -1;
        int remoteHandle = -1;
        IntPtr deviceInfo = IntPtr.Zero;
        IntPtr condition = IntPtr.Zero;
        try
        {
            if (!Native.NET_DVR_Init()) throw new Exception($"No se inició HCNetSDK ({Native.NET_DVR_GetLastError()}).");
            Native.NET_DVR_SetConnectTime(5000, 1);
            deviceInfo = Marshal.AllocHGlobal(512); // NET_DVR_DEVICEINFO_V30 is smaller; SDK fills it.
            for (int i = 0; i < 512; i++) Marshal.WriteByte(deviceInfo, i, 0);
            ushort port = ushort.TryParse(Environment.GetEnvironmentVariable("HIK_ENROLLER_PORT"), out var p) ? p : (ushort)8000;
            userId = Native.NET_DVR_Login_V30(host, port, username, password, deviceInfo);
            if (userId < 0) throw new Exception($"No se pudo iniciar sesión en el enrollador (SDK {Native.NET_DVR_GetLastError()}).");
            if (args[0] == "probe")
            {
                Console.WriteLine("OK");
                return 0;
            }
            if (args[0] == "read-card")
            {
                var cardNumber = await ReadCard(userId);
                Console.WriteLine($"HIK_CARD_NUMBER:{cardNumber}");
                return 0;
            }

            var captured = new TaskCompletionSource<byte[]>(TaskCreationOptions.RunContinuationsAsynchronously);
            callback = (type, buffer, length, _) =>
            {
                if (type == CallbackStatus && length >= 4 && Marshal.ReadInt32(buffer) == StatusFailed)
                {
                    captured.TrySetException(new Exception("El enrollador rechazó la captura facial."));
                    return;
                }
                if (type != CallbackData || length < 52) return;
                try
                {
                    var face = Marshal.PtrToStructure<CaptureFace>(buffer);
                    if (face.Progress < 100 || face.PictureSize == 0 || face.Picture == IntPtr.Zero) return;
                    if (face.PictureSize > MaxFaceBytes) throw new Exception("La foto supera el límite de 2 MB.");
                    var bytes = new byte[face.PictureSize];
                    Marshal.Copy(face.Picture, bytes, 0, bytes.Length);
                    if (bytes.Length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8)
                        throw new Exception("El enrollador devolvió una imagen que no es JPEG.");
                    captured.TrySetResult(bytes);
                }
                catch (Exception error) { captured.TrySetException(error); }
            };
            condition = Marshal.AllocHGlobal(132); // NET_DVR_CAPTURE_FACE_COND: DWORD dwSize + BYTE byRes[128]
            for (int i = 0; i < 132; i++) Marshal.WriteByte(condition, i, 0);
            Marshal.WriteInt32(condition, 132);
            remoteHandle = Native.NET_DVR_StartRemoteConfig(userId, CaptureFaceCommand, condition, 132, callback, IntPtr.Zero);
            if (remoteHandle < 0) throw new Exception($"El enrollador no inició la captura (SDK {Native.NET_DVR_GetLastError()}).");
            var photo = await captured.Task.WaitAsync(TimeSpan.FromSeconds(45));
            string? outputPath = Environment.GetEnvironmentVariable("HIK_ENROLLER_OUTPUT");
            if (string.IsNullOrWhiteSpace(outputPath)) throw new Exception("Falta la ruta temporal para la captura.");
            await File.WriteAllBytesAsync(outputPath, photo);
            return 0;
        }
        catch (TimeoutException error)
        {
            Console.Error.WriteLine(args[0] == "read-card"
                ? error.Message
                : "La captura tardó demasiado. Colócate frente al enrollador y vuelve a intentar.");
            return 1;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error.Message);
            return 1;
        }
        finally
        {
            if (remoteHandle >= 0) Native.NET_DVR_StopRemoteConfig(remoteHandle);
            if (userId >= 0) Native.NET_DVR_Logout(userId);
            if (condition != IntPtr.Zero) Marshal.FreeHGlobal(condition);
            if (deviceInfo != IntPtr.Zero) Marshal.FreeHGlobal(deviceInfo);
            Native.NET_DVR_Cleanup();
            callback = null;
        }
    }

    private static async Task<string> ReadCard(int userId)
    {
        return await Task.Run(() =>
        {
            // Hikvision's HCNetSDK guide specifies CaptureCardInfo to begin a
            // remote card collection and return CardInfo.cardNo. ACS alarm
            // subscription alone only receives unrelated device events.
            var url = Marshal.StringToHGlobalAnsi("GET /ISAPI/AccessControl/CaptureCardInfo?format=json");
            var response = Marshal.AllocHGlobal(64 * 1024);
            var status = Marshal.AllocHGlobal(4096);
            var input = new XmlConfigInput
            {
                Size = (uint)Marshal.SizeOf<XmlConfigInput>(),
                RequestUrl = url,
                RequestUrlLength = (uint)"GET /ISAPI/AccessControl/CaptureCardInfo?format=json".Length,
                ReceiveTimeout = 20000,
                Reserved = new byte[16],
            };
            var output = new XmlConfigOutput
            {
                Size = (uint)Marshal.SizeOf<XmlConfigOutput>(),
                OutputBuffer = response,
                OutputBufferSize = 64 * 1024,
                StatusBuffer = status,
                StatusBufferSize = 4096,
                Reserved = new byte[23],
            };
        try
        {
            for (var i = 0; i < 64 * 1024; i++) Marshal.WriteByte(response, i, 0);
            for (var i = 0; i < 4096; i++) Marshal.WriteByte(status, i, 0);
            if (!Native.NET_DVR_STDXMLConfig(userId, ref input, ref output))
                throw new Exception($"El enrollador no inició la lectura (SDK {Native.NET_DVR_GetLastError()}). Revisa el protocolo SDK y el tipo de tarjeta en HikCentral.");

            var responseLength = (int)Math.Min(output.ReturnedXmlSize, 64 * 1024);
            var json = responseLength > 0
                ? Marshal.PtrToStringUTF8(response, responseLength)
                : Marshal.PtrToStringUTF8(response);
            if (string.IsNullOrWhiteSpace(json))
                throw new Exception("El enrollador no devolvió datos. Verifica la lectura de tarjetas RF y el tipo de tarjeta configurado.");
            using var document = JsonDocument.Parse(json.TrimEnd('\0'));
            if (!TryGetString(document.RootElement, "cardNo", out var cardNumber) ||
                cardNumber.Length is < 1 or > 32 || cardNumber.Any(ch => !char.IsAsciiLetterOrDigit(ch)))
                throw new Exception("El enrollador respondió, pero no devolvió un número de tarjeta válido.");
            return cardNumber;
        }
        finally
        {
            Marshal.FreeHGlobal(url);
            Marshal.FreeHGlobal(response);
            Marshal.FreeHGlobal(status);
        }
        });
    }

    private static bool TryGetString(JsonElement element, string propertyName, out string value)
    {
        if (element.ValueKind == JsonValueKind.Object)
        {
            foreach (var property in element.EnumerateObject())
            {
                if (property.Name.Equals(propertyName, StringComparison.OrdinalIgnoreCase) && property.Value.ValueKind == JsonValueKind.String)
                {
                    value = property.Value.GetString()?.Trim() ?? "";
                    return value.Length > 0;
                }
                if (property.Value.ValueKind == JsonValueKind.Object && TryGetString(property.Value, propertyName, out value)) return true;
            }
        }
        value = "";
        return false;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct XmlConfigInput
    {
        public uint Size;
        public IntPtr RequestUrl;
        public uint RequestUrlLength;
        public IntPtr InputBuffer;
        public uint InputBufferSize;
        public uint ReceiveTimeout;
        public byte ForceEncrypt;
        public byte NumOfMultiPart;
        public byte MimeType;
        public byte Reserved1;
        public uint SendTimeout;
        public IntPtr Password;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)] public byte[] Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct XmlConfigOutput
    {
        public uint Size;
        public IntPtr OutputBuffer;
        public uint OutputBufferSize;
        public uint ReturnedXmlSize;
        public IntPtr StatusBuffer;
        public uint StatusBufferSize;
        public IntPtr DataBuffer;
        public byte NumOfMultiPart;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 23)] public byte[] Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct CaptureFace
    {
        public uint Size;
        public uint Template1Size;
        public IntPtr Template1;
        public uint Template2Size;
        public IntPtr Template2;
        public uint PictureSize;
        public IntPtr Picture;
        public byte Quality1;
        public byte Quality2;
        public byte Progress;
        public byte PictureQuality;
    }

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate void RemoteConfigCallback(uint type, IntPtr buffer, uint length, IntPtr userData);

    private static class Native
    {
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        [return: MarshalAs(UnmanagedType.Bool)] public static extern bool NET_DVR_Init();
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        [return: MarshalAs(UnmanagedType.Bool)] public static extern bool NET_DVR_Cleanup();
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)] public static extern uint NET_DVR_GetLastError();
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        [return: MarshalAs(UnmanagedType.Bool)] public static extern bool NET_DVR_SetConnectTime(uint waitTime, uint tryTimes);
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall, CharSet = CharSet.Ansi)]
        public static extern int NET_DVR_Login_V30(string ip, ushort port, string username, string password, IntPtr deviceInfo);
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        [return: MarshalAs(UnmanagedType.Bool)] public static extern bool NET_DVR_Logout(int userId);
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        public static extern int NET_DVR_StartRemoteConfig(int userId, uint command, IntPtr condition, uint length, RemoteConfigCallback callback, IntPtr userData);
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        [return: MarshalAs(UnmanagedType.Bool)] public static extern bool NET_DVR_StopRemoteConfig(int handle);
        [DllImport("HCNetSDK", CallingConvention = CallingConvention.StdCall)]
        [return: MarshalAs(UnmanagedType.Bool)] public static extern bool NET_DVR_STDXMLConfig(int userId, ref XmlConfigInput input, ref XmlConfigOutput output);
    }
}
