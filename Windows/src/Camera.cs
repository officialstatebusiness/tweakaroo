using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace Tweakaroo
{
    /// Reads frames from the first camera with Media Foundation (built into Windows), as 32-bit BGR.
    /// Talks to the COM objects through their function tables directly, which keeps Tweakaroo free of
    /// the 25 MB Windows Runtime projection the camera API would otherwise pull in.
    public sealed unsafe class CameraReader : IDisposable
    {
        [DllImport("mfplat.dll")] static extern int MFStartup(uint version, uint flags);
        [DllImport("mfplat.dll")] static extern int MFShutdown();
        [DllImport("mfplat.dll")] static extern int MFCreateAttributes(out IntPtr attrs, uint size);
        [DllImport("mfplat.dll")] static extern int MFCreateMediaType(out IntPtr type);
        [DllImport("mf.dll")] static extern int MFEnumDeviceSources(IntPtr attrs, out IntPtr activates, out uint count);
        [DllImport("mfreadwrite.dll")] static extern int MFCreateSourceReaderFromMediaSource(IntPtr source, IntPtr attrs, out IntPtr reader);
        [DllImport("ole32.dll")] static extern void CoTaskMemFree(IntPtr p);

        static readonly Guid SOURCE_TYPE = new("c60ac5fe-252a-478f-a0ef-bc8fa5f7cad3");
        static readonly Guid SOURCE_TYPE_VIDCAP = new("8ac3587a-4ae7-42d8-99e0-0a6013eef90f");
        static readonly Guid IID_IMFMediaSource = new("279a808d-aec7-40c8-9c6b-a6b492c78a66");
        static readonly Guid ENABLE_VIDEO_PROCESSING = new("fb394f3d-ccf1-42ee-bbb3-f9b845d5681d");
        static readonly Guid MT_MAJOR_TYPE = new("48eba18e-f8c9-4687-bf11-0a74c9f96a8f");
        static readonly Guid MT_SUBTYPE = new("f7e34c9a-42e8-4714-b74b-cb29d72c35e5");
        static readonly Guid MT_FRAME_SIZE = new("1652c33d-d6b2-4012-b834-72030849a37d");
        static readonly Guid MT_DEFAULT_STRIDE = new("644b4e48-1e02-4516-b0eb-c01ca9d49ac6");
        static readonly Guid Video = new("73646976-0000-0010-8000-00AA00389B71");
        static readonly Guid RGB32 = new("00000016-0000-0010-8000-00AA00389B71");
        const uint FirstVideoStream = 0xFFFFFFFC;

        // vtable slot helpers (IUnknown 0-2, IMFAttributes 3-32, then the interface's own methods)
        static void** V(IntPtr p) => *(void***)p;
        static void Release(IntPtr p) { if (p != IntPtr.Zero) ((delegate* unmanaged[Stdcall]<IntPtr, uint>)V(p)[2])(p); }
        static int SetUINT32(IntPtr a, Guid k, uint v) => ((delegate* unmanaged[Stdcall]<IntPtr, Guid*, uint, int>)V(a)[21])(a, &k, v);
        static int SetGUID(IntPtr a, Guid k, Guid v) => ((delegate* unmanaged[Stdcall]<IntPtr, Guid*, Guid*, int>)V(a)[24])(a, &k, &v);
        static int GetUINT32(IntPtr a, Guid k, out uint v) { uint x; int hr = ((delegate* unmanaged[Stdcall]<IntPtr, Guid*, uint*, int>)V(a)[7])(a, &k, &x); v = x; return hr; }
        static int GetUINT64(IntPtr a, Guid k, out ulong v) { ulong x; int hr = ((delegate* unmanaged[Stdcall]<IntPtr, Guid*, ulong*, int>)V(a)[8])(a, &k, &x); v = x; return hr; }

        IntPtr source, reader;
        Thread thread;
        volatile bool running;
        public int Width, Height;
        int stride;
        /// Called on the reader thread with each frame (top-down BGR32 rows, Width*4 bytes each).
        public Action<byte[]> Frame;

        /// Opens the first camera. Returns null when it worked, otherwise what went wrong.
        public string Open()
        {
            MFStartup(0x00020070, 0);
            IntPtr attrs = IntPtr.Zero, list = IntPtr.Zero, type = IntPtr.Zero, current = IntPtr.Zero, rattrs = IntPtr.Zero;
            uint count = 0;
            try
            {
                MFCreateAttributes(out attrs, 1);
                SetGUID(attrs, SOURCE_TYPE, SOURCE_TYPE_VIDCAP);
                if (MFEnumDeviceSources(attrs, out list, out count) < 0 || count == 0) return "No camera found.";
                var activates = (IntPtr*)list;
                var iid = IID_IMFMediaSource;
                IntPtr src;
                int hr = ((delegate* unmanaged[Stdcall]<IntPtr, Guid*, IntPtr*, int>)V(activates[0])[33])(activates[0], &iid, &src);
                if (hr == unchecked((int)0x80070005)) return "Camera access is off. Turn it on in Settings › Privacy & security › Camera › Let desktop apps access your camera.";
                if (hr < 0) return $"Camera couldn't start (0x{hr:X8}).";
                source = src;

                MFCreateAttributes(out rattrs, 1);
                SetUINT32(rattrs, ENABLE_VIDEO_PROCESSING, 1);   // lets the reader convert to RGB for us
                if (MFCreateSourceReaderFromMediaSource(source, rattrs, out reader) < 0) return "Camera couldn't start.";

                MFCreateMediaType(out type);
                SetGUID(type, MT_MAJOR_TYPE, Video);
                SetGUID(type, MT_SUBTYPE, RGB32);
                hr = ((delegate* unmanaged[Stdcall]<IntPtr, uint, IntPtr, IntPtr, int>)V(reader)[7])(reader, FirstVideoStream, IntPtr.Zero, type);
                if (hr < 0) return $"This camera can't give colour frames (0x{hr:X8}).";
                ((delegate* unmanaged[Stdcall]<IntPtr, uint, IntPtr*, int>)V(reader)[6])(reader, FirstVideoStream, &current);
                GetUINT64(current, MT_FRAME_SIZE, out ulong size);
                Width = (int)(size >> 32); Height = (int)(size & 0xFFFFFFFF);
                stride = GetUINT32(current, MT_DEFAULT_STRIDE, out uint st) >= 0 ? (int)st : Width * 4;
                if (Width <= 0 || Height <= 0) return "Camera gave no picture size.";
            }
            finally
            {
                Release(attrs); Release(rattrs); Release(type); Release(current);
                if (list != IntPtr.Zero) { for (int i = 0; i < count; i++) Release(((IntPtr*)list)[i]); CoTaskMemFree(list); }
            }
            running = true;
            thread = new Thread(Loop) { IsBackground = true, Name = "Tweakaroo camera" };
            thread.Start();
            return null;
        }

        void Loop()
        {
            var frame = new byte[Width * Height * 4];
            long last = 0;
            while (running)
            {
                uint index, flags; long time; IntPtr sample = IntPtr.Zero;
                int hr = ((delegate* unmanaged[Stdcall]<IntPtr, uint, uint, uint*, uint*, long*, IntPtr*, int>)V(reader)[9])(reader, FirstVideoStream, 0, &index, &flags, &time, &sample);
                if (hr < 0 || (flags & 2 /*end of stream*/) != 0) break;
                if (sample == IntPtr.Zero) continue;
                try
                {
                    long now = Environment.TickCount64;
                    if (now - last < 33) continue;   // 30 fps is plenty
                    last = now;
                    IntPtr buf;
                    if (((delegate* unmanaged[Stdcall]<IntPtr, IntPtr*, int>)V(sample)[41])(sample, &buf) < 0) continue;
                    byte* data; uint max, len;
                    if (((delegate* unmanaged[Stdcall]<IntPtr, byte**, uint*, uint*, int>)V(buf)[3])(buf, &data, &max, &len) >= 0)
                    {
                        int row = Width * 4, abs = Math.Abs(stride);
                        if ((long)abs * Height <= len)
                            fixed (byte* dst = frame)
                                for (int y = 0; y < Height; y++)
                                {
                                    // a negative stride means the picture is stored bottom row first
                                    byte* from = stride >= 0 ? data + (long)y * abs : data + (long)(Height - 1 - y) * abs;
                                    Buffer.MemoryCopy(from, dst + (long)y * row, row, row);
                                }
                        ((delegate* unmanaged[Stdcall]<IntPtr, int>)V(buf)[4])(buf);
                        Frame?.Invoke(frame);
                    }
                    Release(buf);
                }
                finally { Release(sample); }
            }
        }

        public void Dispose()
        {
            running = false;
            thread?.Join(500);
            Release(reader); reader = IntPtr.Zero;
            if (source != IntPtr.Zero) { ((delegate* unmanaged[Stdcall]<IntPtr, int>)V(source)[12])(source); Release(source); source = IntPtr.Zero; }   // IMFMediaSource::Shutdown
            MFShutdown();
        }
    }
}
