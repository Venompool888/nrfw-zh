using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using AssetsTools.NET.Extra;
using Newtonsoft.Json;

namespace NrfwTools
{
    public class FontRecord
    {
        [JsonProperty("name")] public string Name { get; set; }
        [JsonProperty("file")] public string FileName { get; set; }
        [JsonProperty("path_id")] public long PathId { get; set; }
        [JsonProperty("format")] public string Format { get; set; }
        [JsonProperty("magic")] public string Magic { get; set; }
        [JsonProperty("byte_length")] public int ByteLength { get; set; }
        [JsonProperty("sha256")] public string Sha256 { get; set; }
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        static int Main(string[] args)
        {
            string gameDir = null;
            string outDir = null;
            string filter = "NotoSerifSC";

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--game-dir" && i + 1 < args.Length) gameDir = args[++i];
                else if (args[i] == "--out-dir" && i + 1 < args.Length) outDir = args[++i];
                else if (args[i] == "--filter" && i + 1 < args.Length) filter = args[++i];
            }

            if (string.IsNullOrEmpty(gameDir) || string.IsNullOrEmpty(outDir))
            {
                Console.Error.WriteLine("Usage: ExtractFonts.exe --game-dir <dir> --out-dir <dir> [--filter NotoSerifSC]");
                return 1;
            }

            string resPath = Path.Combine(gameDir, "NoRestForTheWicked_Data", "resources.assets");
            if (!File.Exists(resPath))
            {
                Console.Error.WriteLine("resources.assets not found: " + resPath);
                return 1;
            }

            Directory.CreateDirectory(outDir);

            var am = new AssetsManager();
            var afi = am.LoadAssetsFile(resPath, false);
            var af = afi.file;
            var r = af.Reader;
            var records = new List<FontRecord>();

            foreach (var info in af.AssetInfos)
            {
                if (info.TypeId != 128) continue; // Unity Font
                long start = info.GetAbsoluteByteOffset(af);
                r.Position = start;
                string name = r.ReadCountStringInt32();
                r.Align();

                if (!string.IsNullOrEmpty(filter) &&
                    name.IndexOf(filter, StringComparison.OrdinalIgnoreCase) < 0)
                {
                    continue;
                }

                long consumed = r.Position - start;
                int remaining = (int)(info.ByteSize - consumed);
                if (remaining <= 8) continue;

                byte[] rest = r.ReadBytes(remaining);
                int fontOffset = -1;
                int fontLen = 0;
                string ext = null;
                string magic = null;

                for (int i = 4; i <= rest.Length - 4; i++)
                {
                    bool isOtf = rest[i] == 0x4F && rest[i + 1] == 0x54 && rest[i + 2] == 0x54 && rest[i + 3] == 0x4F;
                    bool isTtf = rest[i] == 0x00 && rest[i + 1] == 0x01 && rest[i + 2] == 0x00 && rest[i + 3] == 0x00;
                    if (!isOtf && !isTtf) continue;

                    int len = BitConverter.ToInt32(rest, i - 4);
                    if (len > 100000 && i + len <= rest.Length)
                    {
                        fontOffset = i;
                        fontLen = len;
                        ext = isOtf ? ".otf" : ".ttf";
                        magic = isOtf ? "OTTO" : "00010000";
                        break;
                    }
                }

                if (fontOffset < 0)
                {
                    Console.Error.WriteLine("Warning: Could not locate font payload inside Font asset: " + name);
                    continue;
                }

                string safeName = name;
                foreach (char ch in Path.GetInvalidFileNameChars()) safeName = safeName.Replace(ch, '_');
                string outFileName = safeName + ext;
                string outPath = Path.Combine(outDir, outFileName);

                byte[] fontBytes = new byte[fontLen];
                Buffer.BlockCopy(rest, fontOffset, fontBytes, 0, fontLen);
                File.WriteAllBytes(outPath, fontBytes);

                string sha256;
                using (var sha = SHA256.Create())
                {
                    byte[] hash = sha.ComputeHash(fontBytes);
                    var sb = new StringBuilder(64);
                    foreach (byte b in hash) sb.Append(b.ToString("x2"));
                    sha256 = sb.ToString();
                }

                records.Add(new FontRecord
                {
                    Name = name,
                    FileName = outFileName,
                    PathId = info.PathId,
                    Format = ext.TrimStart('.').ToUpperInvariant(),
                    Magic = magic,
                    ByteLength = fontLen,
                    Sha256 = sha256
                });

                Console.WriteLine(string.Format("Extracted {0} ({1} bytes, magic={2}) -> {3}",
                    name, fontLen, magic, outPath));
            }

            am.UnloadAll(true);

            var manifest = new
            {
                extracted_at_utc = DateTime.UtcNow.ToString("o"),
                source_game_dir = gameDir,
                filter = filter,
                font_count = records.Count,
                fonts = records
            };

            File.WriteAllText(
                Path.Combine(outDir, "fonts_manifest.json"),
                JsonConvert.SerializeObject(manifest, Formatting.Indented),
                Utf8NoBom);

            return records.Count > 0 ? 0 : 2;
        }
    }
}
