// Compiled by the out-of-process SMTC worker. Unused methods preserve COM slot order.
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class SessionVolume {
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    class Enumerator {}
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Devices {
        void EnumAudioEndpoints();
        void GetDefaultAudioEndpoint(int flow, int role, out Device device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Device {
        void Activate(ref Guid iid, uint context, IntPtr args, [MarshalAs(UnmanagedType.IUnknown)] out object manager);
    }
    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Manager {
        void GetAudioSessionControl();
        void GetSimpleAudioVolume();
        void GetSessionEnumerator(out Sessions sessions);
    }
    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Sessions {
        void GetCount(out int count);
        void GetSession(int index, [MarshalAs(UnmanagedType.IUnknown)] out object session);
    }
    [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Control {
        void GetState(out int state);
        void GetDisplayName();
        void SetDisplayName();
        void GetIconPath();
        void SetIconPath();
        void GetGroupingParam();
        void SetGroupingParam();
        void RegisterAudioSessionNotification();
        void UnregisterAudioSessionNotification();
        void GetSessionIdentifier();
        void GetSessionInstanceIdentifier();
        [PreserveSig] int GetProcessId(out int pid);
    }
    [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface Volume {
        void SetMasterVolume(float level, ref Guid context);
        void GetMasterVolume(out float level);
    }

    public static string Player(string id) {
        string key = id.ToLowerInvariant();
        if (key.StartsWith("wimpmusic.") && key.EndsWith("!tidal")) return "tidal";
        if (key.StartsWith("spotifyab.spotifymusic_")) return "spotify";
        if (key.StartsWith("appleinc.applemusic_")) return "applemusic";
        if (key.StartsWith("firefox-")) return "firefox";
        if (key == "google.chrome" || key.StartsWith("chrome.")) return "chrome";
        if (key.StartsWith("msedge.")) return "msedge";
        if (key.EndsWith(".exe")) key = key.Substring(0, key.Length - 4);
        switch (key) {
            case "tidal": case "spotify": case "chrome": case "msedge":
            case "firefox": case "vlc": case "applemusic": case "itunes": return key;
            default: return "";
        }
    }

    // Only one active session of the current SMTC player may be adjusted.
    // A zero delta reads the level without changing it.
    public static int Adjust(string id, int delta) {
        string player = Player(id);
        if (player.Length == 0) return -1;
        Devices devices = (Devices)new Enumerator();
        Device device = null;
        object manager = null, match = null;
        Sessions sessions = null;
        try {
            devices.GetDefaultAudioEndpoint(0, 1, out device);
            Guid iid = typeof(Manager).GUID;
            device.Activate(ref iid, 23, IntPtr.Zero, out manager);
            ((Manager)manager).GetSessionEnumerator(out sessions);
            int count;
            sessions.GetCount(out count);
            for (int i = 0; i < count; ++i) {
                object session = null;
                try {
                    sessions.GetSession(i, out session);
                    Control control = (Control)session;
                    int pid, state;
                    control.GetState(out state);
                    if (state != 1 || control.GetProcessId(out pid) != 0 || pid <= 0) continue;
                    using (Process p = Process.GetProcessById(pid)) {
                        // The packaged TIDAL app delegates playback to TIDALPlayer.
                        string name = p.ProcessName.ToLowerInvariant();
                        if (name != player && !(player == "tidal" && name == "tidalplayer")) continue;
                    }
                    if (match != null) return -1;
                    match = session;
                    session = null;
                } catch (ArgumentException) {
                    // Process exited during enumeration.
                } finally {
                    if (session != null) Marshal.ReleaseComObject(session);
                }
            }
            if (match == null) return -1;
            Volume volume = (Volume)match;
            float level;
            volume.GetMasterVolume(out level);
            if (delta != 0) {
                Guid context = Guid.Empty;
                volume.SetMasterVolume(Math.Max(0f, Math.Min(1f, level + delta / 100f)), ref context);
                volume.GetMasterVolume(out level);
            }
            return (int)Math.Round(level * 100);
        } finally {
            if (match != null) Marshal.ReleaseComObject(match);
            if (sessions != null) Marshal.ReleaseComObject(sessions);
            if (manager != null) Marshal.ReleaseComObject(manager);
            if (device != null) Marshal.ReleaseComObject(device);
            Marshal.ReleaseComObject(devices);
        }
    }
}
