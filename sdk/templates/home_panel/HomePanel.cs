// Build with the .NET Framework C# compiler on Windows. No NuGet packages.
using System;
using System.IO;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Collections.Generic;

class HomePanel {
    public class Manifest { public string slug, name, version; }
    public class Layout { public string[][] pages; }
    public class PhoneEvent { public string kind; public int page; }
    public class Reply {
        public string type, token, code;
        public bool layout, app_open;
        public PhoneEvent[] events;
    }
    static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    static readonly Encoding Utf8 = new UTF8Encoding(false);
    static Manifest app;
    static Layout view;
    static int page;
    static string token;
    static StreamReader input;
    static StreamWriter output;

    static Reply Send(string kind, object fields = null) {
        var request = new Dictionary<string, object> {
            {"v", 1}, {"type", kind}, {"slug", app.slug}
        };
        if (token != null) request.Add("token", token);
        if (fields != null)
            foreach (var field in fields.GetType().GetProperties())
                request.Add(field.Name, field.GetValue(fields, null));
        output.WriteLine(Json.Serialize(request));
        string line = input.ReadLine();
        if (line == null) throw new EndOfStreamException();
        var reply = Json.Deserialize<Reply>(line);
        if (reply.code == "unauthorized") Environment.Exit(0);
        if (reply.type == "error") throw new InvalidDataException(reply.code);
        return reply;
    }

    // Only local sample values change. Never execute commands received as text.
    static bool Apply(PhoneEvent e) {
        if (e.page != page) return false;
        string[] fields = view.pages[page];
        switch (e.kind) {
            case "client_act_0":
            case "client_act_1":
                int index = e.kind == "client_act_0" ? 3 : 5;
                fields[index] = fields[index] == "On" ? "Off" : "On";
                break;
            case "client_act_2":
            case "client_act_3":
                int brightness = int.Parse(fields[7]);
                brightness += e.kind == "client_act_2" ? -10 : 10;
                fields[7] = Math.Max(0, Math.Min(100, brightness)).ToString();
                break;
            case "client_act_4":
                fields[3] = fields[5] = "Off";
                break;
            case "client_act_5":
                page = (page + 1) % view.pages.Length;
                break;
            default: return false;
        }
        return true;
    }

    static void Publish() {
        Send("set_view", new {page = page, texts = view.pages[page]});
    }

    static int Main(string[] args) {
        Directory.SetCurrentDirectory(AppDomain.CurrentDomain.BaseDirectory);
        app = Json.Deserialize<Manifest>(File.ReadAllText("manifest.json", Utf8));
        view = Json.Deserialize<Layout>(File.ReadAllText("layout.json", Utf8));
        if (args.Length == 1 && args[0] == "--self-test") {
            string before = view.pages[0][3];
            Apply(new PhoneEvent {kind="client_act_0"});
            if (view.pages[0][3] == before) return 1;
            Apply(new PhoneEvent {kind="client_act_3"});
            if (view.pages[0][7] != "60") return 1;
            Apply(new PhoneEvent {kind="client_act_5"});
            if (page != 1 || Apply(new PhoneEvent {kind="client_act_1",page=0})) return 1;
            return 0;
        }
        int delay = 250;
        while (true) {
            try {
                using (var socket = new TcpClient("127.0.0.1", 9121)) {
                    socket.ReceiveTimeout = socket.SendTimeout = 3000;
                    var stream = socket.GetStream();
                    input = new StreamReader(stream, Utf8);
                    output = new StreamWriter(stream, Utf8) {AutoFlush=true};
                    token = null;
                    Reply ack = Send("register", new {name=app.name, version=app.version});
                    token = ack.token;
                    if (!ack.layout) {
                        Send("set_text", new {slot=0, value="Layout unavailable"});
                        Send("set_text", new {slot=1, value="Check layout.json and update the host."});
                        return 2;
                    }
                    delay = 250;
                    Publish();
                    while (true) {
                        Reply batch = Send("poll_events");
                        bool changed = false;
                        if (batch.app_open)
                            foreach (var e in batch.events) changed |= Apply(e);
                        if (changed) Publish();
                        Thread.Sleep(200);
                    }
                }
            } catch (SocketException) {
            } catch (IOException) {
            }
            Thread.Sleep(delay);
            delay = Math.Min(5000, delay * 2);
        }
    }
}
