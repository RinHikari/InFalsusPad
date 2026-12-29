using System;
using System.IO;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Threading;
using System.Threading.Tasks;
using InFalsusPad.Models;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;

namespace InFalsusPad.Services
{
    public sealed class RenderedBackgroundBuffer
    {
        public int Width { get; init; }
        public int Height { get; init; }
        public byte[] PixelsBgra { get; init; } = Array.Empty<byte>();
    }

    /// <summary>
    /// Handles background-thread photo import (proportional scale <= 2560px to custom_bg.jpg)
    /// and cached fast 3-pass separable BoxBlur rendering (strictly off UI thread, never using WPF BlurEffect).
    /// </summary>
    public static class BackgroundImageService
    {
        private const uint MaxImportedLongEdge = 2560;
        private const uint MaxBlurWorkingLongEdge = 1600;

        public static async Task<bool> ImportPhotoAsync(StorageFile sourceFile)
        {
            return await Task.Run(async () =>
            {
                try
                {
                    using IRandomAccessStream inStream = await sourceFile.OpenAsync(FileAccessMode.Read);
                    BitmapDecoder decoder = await BitmapDecoder.CreateAsync(inStream);

                    uint srcW = decoder.OrientedPixelWidth;
                    uint srcH = decoder.OrientedPixelHeight;
                    if (srcW == 0 || srcH == 0) return false;

                    double scale = 1.0;
                    uint longEdge = Math.Max(srcW, srcH);
                    if (longEdge > MaxImportedLongEdge)
                    {
                        scale = (double)MaxImportedLongEdge / longEdge;
                    }

                    uint dstW = Math.Max(1, (uint)Math.Round(srcW * scale));
                    uint dstH = Math.Max(1, (uint)Math.Round(srcH * scale));

                    var transform = new BitmapTransform
                    {
                        ScaledWidth = dstW,
                        ScaledHeight = dstH,
                        InterpolationMode = BitmapInterpolationMode.Fant
                    };

                    PixelDataProvider pixelData = await decoder.GetPixelDataAsync(
                        BitmapPixelFormat.Bgra8,
                        BitmapAlphaMode.Ignore,
                        transform,
                        ExifOrientationMode.RespectExifOrientation,
                        ColorManagementMode.DoNotColorManage);

                    byte[] pixels = pixelData.DetachPixelData();

                    string tmpPath = AppConfig.CustomBackgroundPath + ".tmp";
                    using (var outFs = new FileStream(tmpPath, FileMode.Create, FileAccess.ReadWrite, FileShare.None))
                    using (IRandomAccessStream outStream = outFs.AsRandomAccessStream())
                    {
                        var props = new BitmapPropertySet
                        {
                            { "ImageQuality", new BitmapTypedValue(0.92f, Windows.Foundation.PropertyType.Single) }
                        };
                        BitmapEncoder encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.JpegEncoderId, outStream, props);
                        encoder.SetPixelData(
                            BitmapPixelFormat.Bgra8,
                            BitmapAlphaMode.Ignore,
                            dstW,
                            dstH,
                            96.0,
                            96.0,
                            pixels);
                        await encoder.FlushAsync();
                    }

                    File.Move(tmpPath, AppConfig.CustomBackgroundPath, overwrite: true);
                    return true;
                }
                catch
                {
                    return false;
                }
            }).ConfigureAwait(false);
        }

        public static void DeleteCustomBackground()
        {
            try
            {
                if (File.Exists(AppConfig.CustomBackgroundPath))
                {
                    File.Delete(AppConfig.CustomBackgroundPath);
                }
            }
            catch
            {
                // Best-effort delete
            }
        }

        public static async Task<RenderedBackgroundBuffer?> RenderBackgroundBufferAsync(
            string imagePath,
            int blurRadius,
            CancellationToken ct)
        {
            if (!File.Exists(imagePath)) return null;

            return await Task.Run(async () =>
            {
                ct.ThrowIfCancellationRequested();
                using var fs = new FileStream(imagePath, FileMode.Open, FileAccess.Read, FileShare.Read);
                using IRandomAccessStream stream = fs.AsRandomAccessStream();
                BitmapDecoder decoder = await BitmapDecoder.CreateAsync(stream);

                uint srcW = decoder.OrientedPixelWidth;
                uint srcH = decoder.OrientedPixelHeight;
                if (srcW == 0 || srcH == 0) return null;

                int clampedRadius = Math.Clamp(blurRadius, 0, 25);
                uint targetMaxEdge = clampedRadius > 0 ? MaxBlurWorkingLongEdge : MaxImportedLongEdge;
                double scale = 1.0;
                uint longEdge = Math.Max(srcW, srcH);
                if (longEdge > targetMaxEdge)
                {
                    scale = (double)targetMaxEdge / longEdge;
                }

                uint w = Math.Max(1, (uint)Math.Round(srcW * scale));
                uint h = Math.Max(1, (uint)Math.Round(srcH * scale));

                var transform = new BitmapTransform
                {
                    ScaledWidth = w,
                    ScaledHeight = h,
                    InterpolationMode = BitmapInterpolationMode.Linear
                };

                PixelDataProvider provider = await decoder.GetPixelDataAsync(
                    BitmapPixelFormat.Bgra8,
                    BitmapAlphaMode.Premultiplied,
                    transform,
                    ExifOrientationMode.RespectExifOrientation,
                    ColorManagementMode.DoNotColorManage);

                byte[] pixels = provider.DetachPixelData();
                ct.ThrowIfCancellationRequested();

                if (clampedRadius > 0)
                {
                    ApplyFastThreePassBoxBlur(pixels, (int)w, (int)h, clampedRadius, ct);
                }

                return new RenderedBackgroundBuffer
                {
                    Width = (int)w,
                    Height = (int)h,
                    PixelsBgra = pixels
                };
            }, ct).ConfigureAwait(false);
        }

        public static WriteableBitmap CreateWriteableBitmapOnUiThread(RenderedBackgroundBuffer buffer)
        {
            var wb = new WriteableBitmap(buffer.Width, buffer.Height);
            using Stream pixelStream = wb.PixelBuffer.AsStream();
            pixelStream.Write(buffer.PixelsBgra, 0, buffer.PixelsBgra.Length);
            wb.Invalidate();
            return wb;
        }

        /// <summary>
        /// O(W*H) 3-pass separable BoxBlur (approximates Gaussian blur smoothly at any radius 1..25).
        /// </summary>
        private static void ApplyFastThreePassBoxBlur(byte[] src, int width, int height, int radius, CancellationToken ct)
        {
            byte[] temp = new byte[src.Length];
            int effectiveR = Math.Max(1, radius);

            for (int pass = 0; pass < 3; pass++)
            {
                ct.ThrowIfCancellationRequested();
                BoxBlurHorizontal(src, temp, width, height, effectiveR);
                ct.ThrowIfCancellationRequested();
                BoxBlurVertical(temp, src, width, height, effectiveR);
            }
        }

        private static void BoxBlurHorizontal(byte[] src, byte[] dst, int width, int height, int r)
        {
            int window = r * 2 + 1;
            for (int y = 0; y < height; y++)
            {
                int rowOffset = y * width * 4;
                int sumB = 0, sumG = 0, sumR = 0;

                // Prime accumulator with clamped left pixels
                for (int i = -r; i <= r; i++)
                {
                    int x = Math.Clamp(i, 0, width - 1);
                    int idx = rowOffset + x * 4;
                    sumB += src[idx];
                    sumG += src[idx + 1];
                    sumR += src[idx + 2];
                }

                for (int x = 0; x < width; x++)
                {
                    int dstIdx = rowOffset + x * 4;
                    dst[dstIdx] = (byte)(sumB / window);
                    dst[dstIdx + 1] = (byte)(sumG / window);
                    dst[dstIdx + 2] = (byte)(sumR / window);
                    dst[dstIdx + 3] = 255;

                    int removeX = Math.Clamp(x - r, 0, width - 1);
                    int addX = Math.Clamp(x + r + 1, 0, width - 1);
                    int remIdx = rowOffset + removeX * 4;
                    int addIdx = rowOffset + addX * 4;

                    sumB += src[addIdx] - src[remIdx];
                    sumG += src[addIdx + 1] - src[remIdx + 1];
                    sumR += src[addIdx + 2] - src[remIdx + 2];
                }
            }
        }

        private static void BoxBlurVertical(byte[] src, byte[] dst, int width, int height, int r)
        {
            int window = r * 2 + 1;
            int stride = width * 4;

            for (int x = 0; x < width; x++)
            {
                int colOffset = x * 4;
                int sumB = 0, sumG = 0, sumR = 0;

                for (int i = -r; i <= r; i++)
                {
                    int y = Math.Clamp(i, 0, height - 1);
                    int idx = y * stride + colOffset;
                    sumB += src[idx];
                    sumG += src[idx + 1];
                    sumR += src[idx + 2];
                }

                for (int y = 0; y < height; y++)
                {
                    int dstIdx = y * stride + colOffset;
                    dst[dstIdx] = (byte)(sumB / window);
                    dst[dstIdx + 1] = (byte)(sumG / window);
                    dst[dstIdx + 2] = (byte)(sumR / window);
                    dst[dstIdx + 3] = 255;

                    int removeY = Math.Clamp(y - r, 0, height - 1);
                    int addY = Math.Clamp(y + r + 1, 0, height - 1);
                    int remIdx = removeY * stride + colOffset;
                    int addIdx = addY * stride + colOffset;

                    sumB += src[addIdx] - src[remIdx];
                    sumG += src[addIdx + 1] - src[remIdx + 1];
                    sumR += src[addIdx + 2] - src[remIdx + 2];
                }
            }
        }
    }
}
