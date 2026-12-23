using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Tweakaroo.Kristal
{
    // Protects the vault's data key. On Windows that's the Data Protection API
    // bound to the signed-in user, so the Windows password already guards the
    // sign-ins and there's no extra passphrase. Tests use an in-memory guard.
    public interface IKeyGuard
    {
        byte[] Protect(byte[] key);
        byte[] Unprotect(byte[] blob);
    }

    public sealed class KMemoryGuard : IKeyGuard
    {
        public byte[] Protect(byte[] key) => (byte[])key.Clone();
        public byte[] Unprotect(byte[] blob) => (byte[])blob.Clone();
    }

    public sealed class KUserGuard : IKeyGuard
    {
        [StructLayout(LayoutKind.Sequential)] struct Blob { public int cbData; public IntPtr pbData; }
        [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool CryptProtectData(ref Blob input, string desc, IntPtr entropy, IntPtr reserved, IntPtr prompt, int flags, ref Blob output);
        [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool CryptUnprotectData(ref Blob input, IntPtr desc, IntPtr entropy, IntPtr reserved, IntPtr prompt, int flags, ref Blob output);
        [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);

        static byte[] Call(byte[] data, bool protect)
        {
            var input = new Blob { cbData = data.Length, pbData = Marshal.AllocHGlobal(data.Length) };
            var output = new Blob();
            try
            {
                Marshal.Copy(data, 0, input.pbData, data.Length);
                const int UiForbidden = 0x1;
                bool ok = protect ? CryptProtectData(ref input, "Tweakaroo Kristal vault key", IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, UiForbidden, ref output)
                                  : CryptUnprotectData(ref input, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, UiForbidden, ref output);
                if (!ok) throw new CryptographicException("Windows refused to " + (protect ? "protect" : "open") + " the vault key (" + Marshal.GetLastWin32Error() + ")");
                var result = new byte[output.cbData];
                Marshal.Copy(output.pbData, result, 0, output.cbData);
                return result;
            }
            finally { Marshal.FreeHGlobal(input.pbData); if (output.pbData != IntPtr.Zero) LocalFree(output.pbData); }
        }

        public byte[] Protect(byte[] key) => Call(key, true);
        public byte[] Unprotect(byte[] blob) => Call(blob, false);
    }

    // Credential vault. A random 256-bit data key, protected by the guard, seals
    // every entry with AES-GCM using the entry's own name as associated data,
    // so an entry copied into another slot fails to open instead of being misread.
    public sealed class KVault
    {
        sealed class FileShape { public string Format { get; set; } = "kristal-vault-1"; public string Key { get; set; } public Dictionary<string, string> Entries { get; set; } = new(); }

        readonly string path;
        readonly IKeyGuard guard;
        readonly object gate = new();
        FileShape file;
        byte[] key;

        public KVault(string path, IKeyGuard guard)
        {
            this.path = path; this.guard = guard;
            try { file = File.Exists(path) ? JsonSerializer.Deserialize<FileShape>(File.ReadAllText(path)) : null; } catch { file = null; }
            file ??= new FileShape();
        }

        byte[] DataKey()
        {
            if (key != null) return key;
            if (file.Key != null) return key = guard.Unprotect(Convert.FromBase64String(file.Key));
            key = RandomNumberGenerator.GetBytes(32);
            file.Key = Convert.ToBase64String(guard.Protect(key));
            Persist();
            return key;
        }

        public T Get<T>(string name) where T : class
        {
            lock (gate)
            {
                try
                {
                    if (!file.Entries.TryGetValue(name, out var b64)) return null;
                    var blob = Convert.FromBase64String(b64);
                    var nonce = blob.AsSpan(0, 12); var tag = blob.AsSpan(12, 16); var data = blob.AsSpan(28);
                    var plain = new byte[data.Length];
                    using var gcm = new AesGcm(DataKey(), 16);
                    gcm.Decrypt(nonce, data, tag, plain, Encoding.UTF8.GetBytes("entry:" + name));
                    return JsonSerializer.Deserialize<T>(plain);
                }
                catch { return null; }
            }
        }

        public void Put<T>(string name, T value)
        {
            lock (gate)
            {
                var plain = JsonSerializer.SerializeToUtf8Bytes(value);
                var nonce = RandomNumberGenerator.GetBytes(12); var tag = new byte[16]; var data = new byte[plain.Length];
                using (var gcm = new AesGcm(DataKey(), 16)) gcm.Encrypt(nonce, plain, data, tag, Encoding.UTF8.GetBytes("entry:" + name));
                var blob = new byte[28 + data.Length];
                nonce.CopyTo(blob, 0); tag.CopyTo(blob, 12); data.CopyTo(blob, 28);
                file.Entries[name] = Convert.ToBase64String(blob);
                Persist();
            }
        }

        public void Remove(string name) { lock (gate) { file.Entries.Remove(name); Persist(); } }
        public bool Has(string name) { lock (gate) return file.Entries.ContainsKey(name); }

        // Write-then-replace so a crash mid-save never leaves a half-written file.
        void Persist()
        {
            string tmp = path + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(file));
            File.Move(tmp, path, true);
        }
    }
}
