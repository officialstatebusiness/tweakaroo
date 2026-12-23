using System;

namespace Tweakaroo.Kristal
{
    static class Program
    {
        static int Main() => KChecks.Run(Console.WriteLine, new KMemoryGuard()).GetAwaiter().GetResult();
    }
}
