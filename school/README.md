# د سمّاع ښوونځی

خلک سمّاع ته ژبه ور زده کوي. په Android او Windows کې چلېږي، او له هېڅ بل اپ سره تړاو نه لري.

## کارکوونکی

1. **زه بلل شوی یم** ټک کړئ او هغه بلنه ولیکئ چې مدیر درلېږلې ده.
2. غږ ثبت کړئ، فایل راوړئ، یا د راډیو چمتو ټوټې واخلئ. سمّاع لومړی پخپله لیکي.
3. غږ واورئ، تېروتنې سمې کړئ، او ویې لېږئ.

## مدیر

په خپل Hugging Face «Read» ټوکن ننوځي. په تخته هر وخت بل کار لیکل شوی وي، له یوې تڼۍ سره.

- **کتنه**: د هر کس کار اورئ او منئ یې، سموئ یې، یا یې ردوئ. ګورئ چې څومره غږ دی، په کومه ژبه، پاک دی که شور لري.
- **کارکوونکي**: کس ورزیات کړئ او بلنه یې په واټساپ ورولېږئ. څوک بندولای یا لرې کولای هم شئ.
- **روزنه**: ټاکئ چې د چا کار پکې شامل شي، او چمتو کوئ یې. بیا په Kaggle کې د روزنې نوټبوک چلوئ. پایله بېرته همدلته راځي.
- **زما ښوونه**: پخپله هم کار کولای شئ.

مخکې له هر څه د ښوونځي سرور یو ځل جوړ کړئ: [`asr/notebooks/kaggle_space.ipynb`](../asr/notebooks/kaggle_space.ipynb).

## For developers

Flutter, Android and Windows (the web build is only for looking at the pages).

- `lib/core/`: `class_room.dart` talks to the server (`asr/ghag/classroom.py`), `teacher.dart` holds who is here and what is on its way (a recording is kept on the device until it has arrived), `voice.dart` is the microphone, `wave.dart` reads a FLAC file to draw it.
- `lib/ui/`: `look.dart` colours and typefaces, `kit.dart` the parts, then one file for each kind of page.
- `tool/icon.py` draws the icons.

```
cd school
flutter pub get && flutter analyze && flutter test
```

`.github/workflows/build.yml` makes the APK and the Windows zip. Fonts: Noto Kufi Arabic and Noto Naskh Arabic (SIL Open Font License 1.1).
