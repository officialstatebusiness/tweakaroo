using System.IO;

namespace Tweakaroo
{
    /// What happens to something dropped on a stash folder.
    public static class StashRules
    {
        /// Moves a file or folder into the stash. It never overwrites: if the name is already taken
        /// (or the dropped item is the stash itself), nothing happens and the result is false.
        public static bool MoveIn(string source, string stash)
        {
            var dest = Path.Combine(stash, Path.GetFileName(source));
            if (File.Exists(dest) || Directory.Exists(dest) || Path.GetFullPath(source).TrimEnd('\\') == Path.GetFullPath(stash).TrimEnd('\\')) return false;
            if (Directory.Exists(source)) Directory.Move(source, dest); else File.Move(source, dest);
            return true;
        }
    }
}
