using System;
using System.IO;

namespace Tweakaroo.Tests
{
    /// A fresh folder for one test, removed afterwards.
    public sealed class TempFolder : IDisposable
    {
        public string Root { get; } = Directory.CreateTempSubdirectory("tweakaroo-tests-").FullName;
        public string File(string name) => Path.Combine(Root, name);
        public string Write(string name, string text) { var p = File(name); System.IO.File.WriteAllText(p, text); return p; }
        public void Dispose() { try { Directory.Delete(Root, true); } catch { } }
    }
}
