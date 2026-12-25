# native/rust_core/tests/fixtures — S1-01 元数据/封面测试夹具

供 `src/metadata.rs` 单测使用的合成音频夹具（3 个，均 <150 KB，可入库）。
全部音频来自仓库既有的合成音 `fixtures/audio/tone_44100_stereo.wav` / `tone_44100_mono.wav`（440 Hz 正弦、1.5 s、16-bit PCM），**不含真实音乐或个人信息**。

| 文件 | 大小（字节） | 格式/音频 | 标签 | 封面 | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| `tagged_cover.mp3` | 12949 | MP3 44.1 kHz stereo（libmp3lame 64k） | title=`Tagged Probe Song`、artist=`Probe Artist`、album=`Probe Album`、album_artist=`Probe Album Artist`、genre=`Test Genre`、date=`2024`、track=`3/12`、disc=`2/3` | PNG 32×32 front cover（APIC，`image/png`） | `eab81de879400e2290e8abc69e12ba18433ac6af14f1a7e32e8d3adec6bde04e` |
| `tagged_cover.flac` | 29953 | FLAC 44.1 kHz stereo 16-bit | title=`Tagged FLAC Song`、artist=`Probe Artist`、album=`Probe Album`、album_artist=`Probe Album Artist`、genre=`Test Genre`、date=`2025`、track=`7/10`、disc=`1/2` | JPEG 32×32 front cover（PICTURE 块，`image/jpeg`） | `f914d4eb1f337a97d1fe9c240732d01ced1ca0f02d0c35762c90ee8cec1e76f7` |
| `tagged_nocover.wav` | 133546 | WAV PCM16 44.1 kHz mono（复制自 `tone_44100_mono.wav`） | title=`Tagged WAV Song`、artist=`Probe Artist`、album=`Probe Album`、album_artist=`Probe Album Artist`、genre=`Test Genre`、date=`2023`、track=`5`、disc=`1` | 无 | `aa0cec1ae8386733a9ae34411df8b7b93f91eed94f65335d568cdd42129f9aad` |

补充说明：
- MP3 解码帧数/时长由 lofty 音频属性给出（约 1.54 s，含编码器延迟）；测试只要求 1300–1700 ms。
- FLAC 音频时长 1500 ms、bit_depth=16；WAV 时长 1500 ms、channels=1、bit_depth=16；MP3 为有损格式，bit_depth 为 `None`。
- `track=`3/12`` 之类由 lofty 读成 `track_number=3`（总数不计入 `TrackMetadata`）。

## 生成方式（开发期一次性生成，不是产品依赖）

仅使用开发机上的 FFmpeg 夹具编码器（`D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe`，`ffmpeg version N-92722-gf22fcd4483`，不是产品 sidecar）与 lofty 0.26.0 写入标签；封面图由 .NET System.Drawing 临时生成 32×32 PNG/JPEG，不随夹具入库。

```powershell
# 合成封面（临时目录，不入库）
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap(32,32); $g=[System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::FromArgb(30,90,180)); $g.Dispose()
$bmp.Save('cover.png',[System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Save('cover.jpg',[System.Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose()

$ff = 'D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe'
$src = 'fixtures\audio\tone_44100_stereo.wav'
$out = 'native\rust_core\tests\fixtures'

# MP3：ID3v2.3 + APIC(PNG front cover)
& $ff -y -hide_banner -loglevel error -i $src -i cover.png -map 0:a -map 1:v `
  -c:a libmp3lame -b:a 64k -ar 44100 -ac 2 -c:v copy -id3v2_version 3 -disposition:v attached_pic `
  -metadata 'title=Tagged Probe Song' -metadata 'artist=Probe Artist' -metadata 'album=Probe Album' `
  -metadata 'album_artist=Probe Album Artist' -metadata 'genre=Test Genre' -metadata 'date=2024' `
  -metadata 'track=3/12' -metadata 'disc=2/3' `
  -metadata:s:v 'title=Album cover' -metadata:s:v 'comment=Cover (front)' `
  "$out\tagged_cover.mp3"

# FLAC：Vorbis comments + PICTURE(JPEG front cover)
& $ff -y -hide_banner -loglevel error -i $src -i cover.jpg -map 0:a -map 1:v `
  -c:a flac -compression_level 8 -c:v copy -disposition:v attached_pic `
  -metadata 'title=Tagged FLAC Song' -metadata 'artist=Probe Artist' -metadata 'album=Probe Album' `
  -metadata 'album_artist=Probe Album Artist' -metadata 'genre=Test Genre' -metadata 'date=2025' `
  -metadata 'track=7/10' -metadata 'disc=1/2' `
  -metadata:s:v 'title=Album cover' -metadata:s:v 'comment=Cover (front)' `
  "$out\tagged_cover.flac"
```

`tagged_nocover.wav`：开发期 FFmpeg（2018 构建）的 WAV muxer 不支持写 ID3v2 chunk（无 `-write_id3v2` 选项），因此由一次性临时 Rust 程序完成：复制 `fixtures/audio/tone_44100_mono.wav`，再用 lofty 0.26.0 的 `Tag::new(TagType::Id3v2)` 写入 `title/artist/album/album_artist/genre/date/track/disc` 并 `TagExt::save_to_path`（默认 `WriteOptions`）；临时生成程序未入库。当前文件仅含一个 ID3v2 标签（无封面），测试已验证 lofty 可原样读回。

## 未覆盖

- 未生成/测试多图（front+back）、无 MIME 的图片、超大封面；`pick_cover` 仅按“优先 CoverFront，其次首个非空图”实现（由带单封面的夹具和 `include_cover=false` 路径测试）。
- 未生成带 RIFF INFO 的 WAV；WAV 仅验证 ID3v2 标签与无标签两种情况。
- 未为 AAC/MP4/OGG 等 lofty 其它格式生成夹具；本任务仅要求 MP3/FLAC/WAV。
