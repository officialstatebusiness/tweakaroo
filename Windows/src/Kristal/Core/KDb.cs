using System;
using System.Collections.Generic;
using System.Globalization;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace Tweakaroo.Kristal
{
    // Kristal Command's storage runs on the SQLite that ships with the
    // operating system (winsqlite3.dll on Windows 10/11), so the feature adds no
    // database engine to Tweakaroo. One connection in serialized mode, guarded
    // by a lock so sync (background) and the window (UI thread) can share it;
    // prepared statements are cached by their SQL.
    public sealed class KDb : IDisposable
    {
        const string Lib = "kristal_sqlite";
        static KDb()
        {
            NativeLibrary.SetDllImportResolver(typeof(KDb).Assembly, (name, asm, path) =>
            {
                if (name != Lib) return IntPtr.Zero;
                string file = OperatingSystem.IsWindows() ? "winsqlite3.dll" : OperatingSystem.IsMacOS() ? "/usr/lib/libsqlite3.dylib" : "libsqlite3.so.0";
                return NativeLibrary.Load(file, asm, DllImportSearchPath.System32);
            });
        }

        [DllImport(Lib)] static extern int sqlite3_open_v2(byte[] filename, out IntPtr db, int flags, IntPtr vfs);
        [DllImport(Lib)] static extern int sqlite3_close_v2(IntPtr db);
        [DllImport(Lib)] static extern int sqlite3_exec(IntPtr db, byte[] sql, IntPtr cb, IntPtr arg, out IntPtr err);
        [DllImport(Lib)] static extern void sqlite3_free(IntPtr p);
        [DllImport(Lib)] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int n, out IntPtr st, IntPtr tail);
        [DllImport(Lib)] static extern int sqlite3_finalize(IntPtr st);
        [DllImport(Lib)] static extern int sqlite3_reset(IntPtr st);
        [DllImport(Lib)] static extern int sqlite3_clear_bindings(IntPtr st);
        [DllImport(Lib)] static extern int sqlite3_step(IntPtr st);
        [DllImport(Lib)] static extern int sqlite3_bind_null(IntPtr st, int i);
        [DllImport(Lib)] static extern int sqlite3_bind_int64(IntPtr st, int i, long v);
        [DllImport(Lib)] static extern int sqlite3_bind_double(IntPtr st, int i, double v);
        [DllImport(Lib, CharSet = CharSet.Unicode)] static extern int sqlite3_bind_text16(IntPtr st, int i, string v, int n, IntPtr destructor);
        [DllImport(Lib)] static extern int sqlite3_column_count(IntPtr st);
        [DllImport(Lib)] static extern IntPtr sqlite3_column_name16(IntPtr st, int i);
        [DllImport(Lib)] static extern int sqlite3_column_type(IntPtr st, int i);
        [DllImport(Lib)] static extern long sqlite3_column_int64(IntPtr st, int i);
        [DllImport(Lib)] static extern double sqlite3_column_double(IntPtr st, int i);
        [DllImport(Lib)] static extern IntPtr sqlite3_column_text16(IntPtr st, int i);
        [DllImport(Lib)] static extern int sqlite3_column_bytes16(IntPtr st, int i);
        [DllImport(Lib)] static extern int sqlite3_changes(IntPtr db);
        [DllImport(Lib)] static extern long sqlite3_last_insert_rowid(IntPtr db);
        [DllImport(Lib)] static extern IntPtr sqlite3_errmsg16(IntPtr db);

        static readonly IntPtr Transient = new IntPtr(-1);
        static byte[] U8(string s) => Encoding.UTF8.GetBytes(s + "\0");

        IntPtr h;
        readonly Dictionary<string, IntPtr> cache = new();
        readonly object gate = new();
        int depth;

        public KDb(string path)
        {
            if (sqlite3_open_v2(U8(path), out h, 0x02 | 0x04 | 0x10000 /* READWRITE|CREATE|FULLMUTEX */, IntPtr.Zero) != 0) throw new InvalidOperationException("Could not open " + path);
            Exec("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA synchronous = NORMAL;");
        }

        public void Dispose()
        {
            lock (gate) { foreach (var st in cache.Values) sqlite3_finalize(st); cache.Clear(); if (h != IntPtr.Zero) sqlite3_close_v2(h); h = IntPtr.Zero; }
        }

        string Error() => Marshal.PtrToStringUni(sqlite3_errmsg16(h)) ?? "unknown";

        public void Exec(string sql)
        {
            lock (gate)
            {
                if (sqlite3_exec(h, U8(sql), IntPtr.Zero, IntPtr.Zero, out var err) != 0)
                {
                    string msg = err != IntPtr.Zero ? Marshal.PtrToStringUTF8(err) : "unknown";
                    sqlite3_free(err);
                    throw new InvalidOperationException(msg);
                }
            }
        }

        IntPtr Prepare(string sql)
        {
            if (cache.TryGetValue(sql, out var st)) { sqlite3_reset(st); sqlite3_clear_bindings(st); return st; }
            if (sqlite3_prepare_v2(h, U8(sql), -1, out st, IntPtr.Zero) != 0) throw new InvalidOperationException("SQL error: " + Error() + " in " + sql);
            cache[sql] = st;
            return st;
        }

        static void Bind(IntPtr st, object[] args)
        {
            for (int i = 0; i < args.Length; i++)
            {
                int idx = i + 1;
                switch (args[i])
                {
                    case null: sqlite3_bind_null(st, idx); break;
                    case int v: sqlite3_bind_int64(st, idx, v); break;
                    case long v: sqlite3_bind_int64(st, idx, v); break;
                    case bool v: sqlite3_bind_int64(st, idx, v ? 1 : 0); break;
                    case double v: sqlite3_bind_double(st, idx, v); break;
                    case string v: sqlite3_bind_text16(st, idx, v, v.Length * 2, Transient); break;
                    default: var s = Convert.ToString(args[i], CultureInfo.InvariantCulture); sqlite3_bind_text16(st, idx, s, s.Length * 2, Transient); break;
                }
            }
        }

        public int Run(string sql, params object[] args)
        {
            lock (gate)
            {
                var st = Prepare(sql);
                Bind(st, args);
                int rc = sqlite3_step(st);
                if (rc != 101 && rc != 100) { var e = Error(); sqlite3_reset(st); throw new InvalidOperationException("SQL step failed: " + e + " in " + sql); }
                sqlite3_reset(st);
                return sqlite3_changes(h);
            }
        }

        public List<KRow> Rows(string sql, params object[] args)
        {
            lock (gate)
            {
                var st = Prepare(sql);
                Bind(st, args);
                var outRows = new List<KRow>();
                int n = sqlite3_column_count(st);
                while (sqlite3_step(st) == 100)
                {
                    var r = new KRow();
                    for (int c = 0; c < n; c++)
                    {
                        string name = Marshal.PtrToStringUni(sqlite3_column_name16(st, c));
                        switch (sqlite3_column_type(st, c))
                        {
                            case 1: r[name] = sqlite3_column_int64(st, c); break;
                            case 2: r[name] = sqlite3_column_double(st, c); break;
                            case 3: r[name] = Marshal.PtrToStringUni(sqlite3_column_text16(st, c), sqlite3_column_bytes16(st, c) / 2); break;
                        }
                    }
                    outRows.Add(r);
                }
                sqlite3_reset(st);
                return outRows;
            }
        }

        public KRow One(string sql, params object[] args) { var r = Rows(sql, args); return r.Count > 0 ? r[0] : null; }
        public long LastRowId { get { lock (gate) return sqlite3_last_insert_rowid(h); } }

        // Nested calls become savepoints, so store helpers can each be atomic
        // and still compose into one larger transaction.
        public T Tx<T>(Func<T> body)
        {
            Monitor.Enter(gate);
            try
            {
                string name = "sp" + depth;
                Exec(depth == 0 ? "BEGIN IMMEDIATE" : "SAVEPOINT " + name);
                depth++;
                try
                {
                    var v = body();
                    depth--;
                    Exec(depth == 0 ? "COMMIT" : "RELEASE " + name);
                    return v;
                }
                catch
                {
                    depth--;
                    try { Exec(depth == 0 ? "ROLLBACK" : "ROLLBACK TO " + name + "; RELEASE " + name); } catch { }
                    throw;
                }
            }
            finally { Monitor.Exit(gate); }
        }
        public void Tx(Action body) => Tx(() => { body(); return 0; });

        public int UserVersion
        {
            get => (int)(One("PRAGMA user_version")?.I("user_version") ?? 0);
            set => Exec("PRAGMA user_version = " + value);
        }
    }

    public sealed class KRow : Dictionary<string, object>
    {
        public string S(string k) => TryGetValue(k, out var v) && v != null ? Convert.ToString(v, CultureInfo.InvariantCulture) : "";
        public string OS(string k) => TryGetValue(k, out var v) && v != null ? Convert.ToString(v, CultureInfo.InvariantCulture) : null;
        public long I(string k) => OI(k) ?? 0;
        public long? OI(string k) => TryGetValue(k, out var v) ? v switch { long l => l, double d => (long)d, _ => (long?)null } : null;
        public double D(string k) => OD(k) ?? 0;
        public double? OD(string k) => TryGetValue(k, out var v) ? v switch { double d => d, long l => l, _ => (double?)null } : null;
    }
}
