# 動画とHLSのfixture

`video.mp4` は動画表示の試験用に生成した，音声なしの2秒のH.264動画．
外部サイトへの通信を使わず，WebKitのインライン再生と再接続後の再生を確認する．

生成コマンド:

```sh
ffmpeg -hide_banner -nostdin -f lavfi -i testsrc2=size=320x180:rate=12 \
  -t 2 -an -c:v libx264 -profile:v baseline -pix_fmt yuv420p -crf 32 \
  -movflags +faststart video.mp4
```

`hls/` は同じ動画から生成した，音声なしのHLS VOD配信．
AVPlayerがHTTPでプレイリストと分割データを読み込み，消音で再生することを確認する．
実際のライブ配信の継続や配信サーバーの運用は，このfixtureの検証範囲に含めない．

生成コマンド（repositoryのルートで実行）:

```sh
ffmpeg -hide_banner -nostdin -n -i Tests/KioskNativeTests/Fixtures/video.mp4 \
  -c copy -f hls -hls_time 2 -hls_playlist_type vod \
  -hls_segment_filename Tests/KioskNativeTests/Fixtures/hls/segment-%02d.ts \
  Tests/KioskNativeTests/Fixtures/hls/index.m3u8
```
