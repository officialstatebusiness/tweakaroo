using System;
using System.IO;
using System.Text;
using Tweakaroo.Kristal;
using Xunit;

namespace Tweakaroo.Tests
{
    public sealed class FileSafetyTests : IDisposable
    {
        readonly TempFolder temp = new();
        readonly string stash;

        public FileSafetyTests() => stash = Directory.CreateDirectory(temp.File("stash")).FullName;
        public void Dispose() => temp.Dispose();

        [Fact]
        public void StashMovesAFileIn()
        {
            var source = temp.Write("note.txt", "hello");
            Assert.True(StashRules.MoveIn(source, stash));
            Assert.False(File.Exists(source));
            Assert.Equal("hello", File.ReadAllText(Path.Combine(stash, "note.txt")));
        }

        [Fact]
        public void StashMovesAFolderIn()
        {
            var source = Directory.CreateDirectory(temp.File("folder")).FullName;
            File.WriteAllText(Path.Combine(source, "a.txt"), "a");
            Assert.True(StashRules.MoveIn(source, stash));
            Assert.True(File.Exists(Path.Combine(stash, "folder", "a.txt")));
        }

        [Fact]
        public void StashNeverOverwrites()
        {
            var source = temp.Write("note.txt", "new");
            File.WriteAllText(Path.Combine(stash, "note.txt"), "old");
            Assert.False(StashRules.MoveIn(source, stash));
            Assert.Equal("new", File.ReadAllText(source));
            Assert.Equal("old", File.ReadAllText(Path.Combine(stash, "note.txt")));
        }

        [Fact]
        public void StashIgnoresBeingDroppedOnItself()
        {
            Assert.False(StashRules.MoveIn(stash, stash));
            Assert.True(Directory.Exists(stash));
        }

        [Fact]
        public void VaultRoundTripsWithoutStoringPlainText()
        {
            var path = temp.File("vault.json");
            new KVault(path, new KMemoryGuard()).Put("account", "plain-secret-value");
            var raw = File.ReadAllText(path);
            Assert.DoesNotContain("plain-secret-value", raw);
            Assert.DoesNotContain(Convert.ToBase64String(Encoding.UTF8.GetBytes("\"plain-secret-value\"")), raw);
            Assert.Equal("plain-secret-value", new KVault(path, new KMemoryGuard()).Get<string>("account"));
            Assert.False(File.Exists(path + ".tmp"));
        }

        [Fact]
        public void VaultEntryCopiedToAnotherNameDoesNotOpen()
        {
            var path = temp.File("vault.json");
            new KVault(path, new KMemoryGuard()).Put("first", "value");
            File.WriteAllText(path, File.ReadAllText(path).Replace("\"first\"", "\"second\""));
            var vault = new KVault(path, new KMemoryGuard());
            Assert.True(vault.Has("second"));
            Assert.Null(vault.Get<string>("second"));
        }

        [Fact]
        public void DamagedVaultFileOpensEmpty()
        {
            var vault = new KVault(temp.Write("vault.json", "{ broken"), new KMemoryGuard());
            Assert.False(vault.Has("account"));
            Assert.Null(vault.Get<string>("account"));
        }

        [Fact]
        public void RemovedVaultEntryStaysRemoved()
        {
            var path = temp.File("vault.json");
            var vault = new KVault(path, new KMemoryGuard());
            vault.Put("account", "value");
            vault.Remove("account");
            Assert.False(new KVault(path, new KMemoryGuard()).Has("account"));
        }

        [Fact]
        public void ImportingTheSameFileTwiceChangesNothing()
        {
            using var store = new KStore(temp.File("kristal.db"));
            var account = store.UpsertAccount(KPlatform.ShortVideo, "sample-id", "sample", "Sample", "import");
            var csv = temp.Write("posts.csv", "Video link,Post time,Video views\nhttps://videos.example/v/111,2026-01-02 10:00,12.5K\n");
            var before = File.ReadAllText(csv);

            var first = KImport.Commit(store, csv, account.Id);
            var second = KImport.Commit(store, csv, account.Id);

            Assert.Equal("imported", first.Status);
            Assert.Equal(1, first.Applied);
            Assert.Equal("duplicate", second.Status);
            Assert.Equal(0, second.Applied);
            Assert.Equal(before, File.ReadAllText(csv));   // the source file is only ever read
        }

        [Fact]
        public void ImportingSkipsARowWithAnImpossibleDate()
        {
            using var store = new KStore(temp.File("kristal.db"));
            var account = store.UpsertAccount(KPlatform.ShortVideo, "sample-id", "sample", "Sample", "import");
            // Day-first 25/12/2026 reads as month 25 in the month-first order the importer expects.
            var csv = temp.Write("posts.csv", "Video link,Post time,Video views\n" +
                                              "https://videos.example/v/111,25/12/2026,100\n" +
                                              "https://videos.example/v/222,12/24/2026,200\n");

            var result = KImport.Commit(store, csv, account.Id);

            Assert.Equal("imported", result.Status);
            Assert.Equal(1, result.Applied);
            Assert.Equal(1, result.Skipped);
            var post = Assert.Single(KViews.Posts(store.Db));
            Assert.Equal("https://videos.example/v/222", post.Permalink);
            Assert.Equal(200, post.Views);
        }
    }
}
