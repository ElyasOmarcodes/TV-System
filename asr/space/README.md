---
title: سمّاع
emoji: 🎙️
colorFrom: green
colorTo: indigo
sdk: gradio
sdk_version: 6.34.0
python_version: 3.12.12
app_file: app.py
startup_duration_timeout: 1h
pinned: false
short_description: Pashto speech to captions
---

# سمّاع

پښتو، دري، عربي او انګلیسي غږ په لیکلي متن اړوي، او پخپله پېژني چې کومه ژبه ده. دا پاڼه د موډل د ازمویلو لپاره ده، او د «غږلیک» اپ هم همدلته غږ رالېږي.

Made by `asr/ghag/space.py` in the TV-System repository; change it there, not here.

```
curl -H "Authorization: Bearer $HF_TOKEN" --data-binary @speech.flac "https://USER-sammaa.hf.space/caption"
```

`sample.flac` is a clip of [FLEURS](https://huggingface.co/datasets/google/fleurs) by Google, CC-BY-4.0.
