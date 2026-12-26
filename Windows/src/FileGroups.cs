using System.IO;
using System.Linq;

namespace Tweakaroo
{
    /// Which "tidy desktop" stash a file belongs in. No window code, so it can be unit tested on any system.
    public static class FileGroups
    {
        public static string GroupOf(string path)
        {
            if (Directory.Exists(path)) return "Folders";
            var ext = Path.GetExtension(path).ToLowerInvariant();
            if (new[] { ".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".heic", ".tif", ".tiff", ".svg" }.Contains(ext)) return "Pictures";
            if (new[] { ".mp4", ".mov", ".mkv", ".avi", ".mp3", ".wav", ".flac", ".m4a", ".ogg", ".webm" }.Contains(ext)) return "Media";
            if (new[] { ".exe", ".lnk", ".url", ".msi", ".bat", ".cmd" }.Contains(ext)) return "Apps";
            if (new[] { ".zip", ".7z", ".rar", ".tar", ".gz", ".iso" }.Contains(ext)) return "Archives";
            if (new[] { ".pdf", ".doc", ".docx", ".txt", ".rtf", ".md", ".xls", ".xlsx", ".csv", ".ppt", ".pptx", ".odt" }.Contains(ext)) return "Documents";
            return "Other";
        }
    }
}
