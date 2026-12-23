using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading.Tasks;

namespace Tweakaroo.Kristal
{
    // JSON over HTTP for the connectors. Network trouble becomes KOffline,
    // which the scheduler retries without counting as a failure.
    public static class KHttp
    {
        public sealed class Reply { public int Status; public JsonObject Json; public HttpResponseMessage Raw; }

        static readonly HttpClient Client = new(new SocketsHttpHandler { PooledConnectionLifetime = TimeSpan.FromMinutes(5) }) { Timeout = TimeSpan.FromSeconds(30) };
        static KHttp() { Client.DefaultRequestHeaders.UserAgent.ParseAdd("Tweakaroo-Kristal/1"); }

        // Tests swap this for a fake platform.
        public static Func<HttpRequestMessage, Task<HttpResponseMessage>> Transport = r => Client.SendAsync(r);

        public static async Task<Reply> Send(HttpRequestMessage req)
        {
            HttpResponseMessage resp;
            try { resp = await Transport(req); }
            catch (HttpRequestException) { throw new KOffline(); }
            catch (TaskCanceledException) { throw new KOffline(); }
            string body = await resp.Content.ReadAsStringAsync();
            JsonObject json;
            try { json = JsonNode.Parse(body) as JsonObject ?? new JsonObject(); } catch { json = new JsonObject(); }
            return new Reply { Status = (int)resp.StatusCode, Json = json, Raw = resp };
        }

        public static HttpRequestMessage Request(string url, string method = "GET", IDictionary<string, string> query = null, IDictionary<string, string> headers = null,
                                                 IDictionary<string, string> form = null, JsonNode json = null)
        {
            if (query != null && query.Count > 0)
                url += (url.Contains('?') ? "&" : "?") + string.Join("&", query.OrderBy(k => k.Key, StringComparer.Ordinal).Select(k => Uri.EscapeDataString(k.Key) + "=" + Uri.EscapeDataString(k.Value)));
            var r = new HttpRequestMessage(new HttpMethod(method), url);
            if (headers != null) foreach (var h in headers) r.Headers.TryAddWithoutValidation(h.Key, h.Value);
            if (form != null) r.Content = new FormUrlEncodedContent(form);
            if (json != null) r.Content = new StringContent(json.ToJsonString(), Encoding.UTF8, "application/json");
            return r;
        }
    }

    public static class J
    {
        public static JsonObject O(this JsonNode n, string k) => n?[k] as JsonObject ?? new JsonObject();
        public static List<JsonObject> A(this JsonNode n, string k) => (n?[k] as JsonArray)?.OfType<JsonObject>().ToList() ?? new List<JsonObject>();
        public static string S(this JsonNode n, string k)
        {
            var v = n?[k];
            if (v is JsonValue jv) { if (jv.TryGetValue<string>(out var s)) return s; if (jv.TryGetValue<long>(out var l)) return l.ToString(); if (jv.TryGetValue<double>(out var d)) return d.ToString(System.Globalization.CultureInfo.InvariantCulture); if (jv.TryGetValue<bool>(out var b)) return b ? "true" : "false"; }
            return null;
        }
        public static long? N(this JsonNode n, string k)
        {
            var v = n?[k];
            if (v is JsonValue jv) { if (jv.TryGetValue<long>(out var l)) return l; if (jv.TryGetValue<double>(out var d)) return (long)d; if (jv.TryGetValue<string>(out var s) && long.TryParse(s, out var p)) return p; }
            return null;
        }
        public static double? Dbl(this JsonNode n, string k)
        {
            var v = n?[k];
            if (v is JsonValue jv) { if (jv.TryGetValue<double>(out var d)) return d; if (jv.TryGetValue<string>(out var s) && double.TryParse(s, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var p)) return p; }
            return null;
        }
        public static bool B(this JsonNode n, string k) => n?[k] is JsonValue jv && jv.TryGetValue<bool>(out var b) && b;
    }

    // Desktop sign-in: open the platform's consent page in the default browser,
    // receive the one-time code on a throwaway port on 127.0.0.1 (a plain socket,
    // so no URL reservation or admin rights are needed), and prove possession
    // with PKCE. Platforms differ only in the authorize URL and how the challenge
    // is encoded (base64url per RFC 7636; the short-video app's desktop docs ask for hex).
    public static class KLoopback
    {
        public sealed class Result { public string Code, RedirectUri, Verifier; }

        public static async Task<Result> Authorize(bool hexChallenge, Action<string> open, Func<string, string, string, string> build)
        {
            string verifier = KID.B64Url(RandomNumberGenerator.GetBytes(48));
            var digest = SHA256.HashData(Encoding.ASCII.GetBytes(verifier));
            string challenge = hexChallenge ? Convert.ToHexString(digest).ToLowerInvariant() : KID.B64Url(digest);
            string state = KID.B64Url(RandomNumberGenerator.GetBytes(16));
            var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            try
            {
                int port = ((IPEndPoint)listener.LocalEndpoint).Port;
                string redirect = $"http://127.0.0.1:{port}/callback";
                open(build(redirect, state, challenge));
                var deadline = Task.Delay(TimeSpan.FromMinutes(5));
                while (true)
                {
                    var accept = listener.AcceptTcpClientAsync();
                    if (await Task.WhenAny(accept, deadline) == deadline) throw new KAuthBroken("Sign-in timed out after 5 minutes");
                    using var client = accept.Result;
                    using var stream = client.GetStream();
                    var buf = new byte[16384];
                    int n = await stream.ReadAsync(buf, 0, buf.Length);
                    string head = Encoding.UTF8.GetString(buf, 0, n).Split("\r\n")[0];
                    string path = head.Split(' ').Skip(1).FirstOrDefault() ?? "/";
                    var uri = new Uri("http://127.0.0.1" + path);
                    if (uri.AbsolutePath != "/callback")
                    {
                        var nf = Encoding.UTF8.GetBytes("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                        await stream.WriteAsync(nf, 0, nf.Length);
                        continue;
                    }
                    var q = uri.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries).Select(p => p.Split('=', 2))
                        .ToDictionary(p => Uri.UnescapeDataString(p[0]), p => p.Length > 1 ? Uri.UnescapeDataString(p[1].Replace('+', ' ')) : "");
                    bool ok = q.GetValueOrDefault("state") == state && !string.IsNullOrEmpty(q.GetValueOrDefault("code"));
                    string msg = ok ? "Connected. You can close this tab and return to Tweakaroo." : "Sign-in was cancelled or did not match. Return to Tweakaroo and try again.";
                    string body = "<!doctype html><meta charset=utf-8><title>Tweakaroo</title><body style=\"font:16px system-ui;background:#0d1117;color:#e6edf3;display:grid;place-items:center;height:100vh\"><div>" + msg + "</div>";
                    var resp = Encoding.UTF8.GetBytes($"HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {Encoding.UTF8.GetByteCount(body)}\r\nConnection: close\r\n\r\n{body}");
                    await stream.WriteAsync(resp, 0, resp.Length);
                    if (!ok) throw new KAuthBroken(q.GetValueOrDefault("error_description") ?? q.GetValueOrDefault("error") ?? "Authorization did not complete");
                    return new Result { Code = q["code"], RedirectUri = redirect, Verifier = verifier };
                }
            }
            finally { listener.Stop(); }
        }

        public static string Url(string baseUrl, params (string, string)[] q) => baseUrl + "?" + string.Join("&", q.Select(p => Uri.EscapeDataString(p.Item1) + "=" + Uri.EscapeDataString(p.Item2)));
    }
}
