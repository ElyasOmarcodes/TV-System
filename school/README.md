# د سمّاع ښوونځی

خلک سمّاع ته ژبه ور زده کوي. په Android او Windows کې چلېږي، او له هېڅ بل اپ سره تړاو نه لري.

## کارکوونکی

1. **زه بلل شوی یم** ټک کړئ او هغه بلنه ولیکئ چې مدیر درلېږلې ده.
2. د **+** تڼۍ ټک کړئ: غږ ثبت کړئ، جملې په لوړ غږ ولولئ، فایل راوړئ، یا د راډیو چمتو ټوټې واخلئ. سمّاع لومړی پخپله لیکي.
3. غږ واورئ، تېروتنې سمې کړئ، او ویې لېږئ. که غږ اوږد وي، پیل او پای یې پرې کولای شئ.

## مدیر

په خپل Hugging Face «Read» ټوکن ننوځي. په کور پاڼه هر وخت بل کار لیکل شوی وي، له یوې تڼۍ سره.

- **کتنه**: هره ټوټه واورئ او کارت یې ښي لوري ته (ومنئ) یا کیڼ لوري ته (رد) وغورځوئ. چې غږ چلېږي، هماغه کلمه رڼا کېږي چې ویل کېږي. څو کسان یو ځای کتنه کولای شي؛ سرور هر یو ته بېلې ټوټې ورکوي.
- **کسان**: بلنه ورکړئ، د هر چا ساعتونه، ژبې او شور وګورئ. هر چا ته واک وټاکئ: **کارکوونکی**، **کتونکی**، یا **مرستیال مدیر**؛ یا هر واک جلا.
- **کتابتون**: ټول غږونه، په لټون او چاڼ. څو یې یو ځای منلی یا ردولای شئ.
- **جملې**: هغه متنونه راوړئ چې کارکوونکي یې په لوړ غږ لولي.
- **روزنه**: نوي منل شوي غږونه په **راتلونکې بسته** کې راټولېږي. چې یې چمتو کړئ، بسته تړل کېږي، او نوي غږونه بلې ته ځي. په Kaggle کې د روزنې نوټبوک چلوئ. پایله بېرته همدلته راځي.
- **ازموینه**: خبرې وکړئ او وګورئ چې سمّاع یې څنګه لیکي.
- **تنظیمات**: رڼا، رنګ، د لیکو اندازه، غږ، او د ټولو لپاره قواعد.

مخکې له هر څه د ښوونځي سرور یو ځل جوړ کړئ: [`asr/notebooks/kaggle_space.ipynb`](../asr/notebooks/kaggle_space.ipynb).

## For developers

Flutter, Android and Windows (the web build is only for looking at the pages).

- `lib/core/`: `class_room.dart` talks to the server (`asr/ghag/classroom.py`), `teacher.dart` holds who is here and what is on its way (a recording is kept on the device until it has arrived), `voice.dart` is the microphone, `wave.dart` reads a FLAC file to draw it, `said.dart` knows when each word of a text is said.
- `lib/ui/`: `look.dart` colours and letters, `motion.dart` what moves (and stands still when the person wants it so), `lit.dart` the word that is heard, `strength.dart` judges whether the device carries the flowing colours, `kit.dart` the parts, `shell.dart` the ways between the pages, `words.dart` numbers and dates in words, then one file for each kind of page.
- `shaders/`: the silk behind the headings and the orb of the microphone.
- `tool/icon.py` draws the icons.

```
cd school
flutter pub get && flutter analyze && flutter test
```

`.github/workflows/build.yml` makes the APK and the Windows zip. Font: IBM Plex Sans Arabic (SIL Open Font License 1.1, `assets/fonts/OFL.txt`).
