# غږ — زموږ خپل د ژوندي کپشن موډل

د غږ یا ویډیو څخه دقیق متن، کرښه په کرښه او ژوندی. پښتو لومړی، بیا دري/فارسي،
عربي او انګلیسي. *(English summary at the end.)*

## ۱. لنډه پایله

له صفره روزل پکار نه دي. تر ټولو ښه پیل دا دی:

| | |
|---|---|
| **اساس موډل** | [`omniASR-CTC-1B-v2`](https://huggingface.co/hf-audio/omniasr-ctc-1b-v2) (Meta). جواز Apache-2.0: سوداګریز کار هم روا دی. څلور واړه ژبې له مخکې پېژني |
| **وړه نسخه** | [`omniASR-CTC-300M-v2`](https://huggingface.co/hf-audio/omniasr-ctc-300m-v2)، د وړیا GPU او کمزورو کمپیوټرونو لپاره |
| **د پښتو ډیټا** | په یوه ناسته کې شاوخوا ۸۵۰ ساعته پښتو غږ، او نورې سرچینې (۳ برخه) |
| **املا** | د ۴۷۴ میلیونه پښتو کلمو حافظه (لاندې)؛ د دري لپاره بله حافظه |
| **روزنه** | په Kaggle کې وړیا: لوی موډل په TPU کې، او یو ځل بیا په GPU کې (۴ برخه) |

### موږ دا موډلونه پخپله وازمویل

پښتو، پرته له روزنې، هر ځای هماغه ۱۵ کلپونه (WER = د غلطو کلمو سلنه، CER = د
غلطو تورو سلنه؛ لږ ښه دی):

| موډل | Common Voice WER / CER | FLEURS WER / CER |
|---|---|---|
| **omniASR-CTC-1B** | **۲۱٫۵ / ۶٫۶** | **۳۱٫۱ / ۱۱٫۷** |
| omniASR-CTC-300M | ۳۶٫۲ / ۱۲٫۶ | ۴۱٫۲ / ۱۴٫۷ |
| [Katib-ASR](https://huggingface.co/uzair0/Katib-ASR) (Whisper large، د پښتو لپاره روزل شوی) | ۳۶٫۲ / ۱۲٫۴ | ۵۰٫۴ / ۱۷٫۸ |

۳۰ کلپونه د غږ په بېلابېلو حالتونو کې (300M، پرته له روزنې). دا حالتونه موږ پخپله
جوړوو، نو ریښتینې خپرونه یې نه ده، خو سټونزه ښکاره کوي:

| حالت | WER | CER |
|---|---|---|
| پاک | ۳۹٫۷ | ۱۳٫۹ |
| موسیقي شاته | ۴۵٫۱ | ۱۸٫۰ |
| راډیو | ۵۲٫۷ | ۲۴٫۷ |
| تلیفون | ۵۵٫۲ | ۲۶٫۸ |
| نشید (انګازه او شاته غږونه) | ۵۵٫۶ | ۲۴٫۸ |
| میدان (باد، سړک) | ۶۱٫۴ | ۳۲٫۶ |

نورې ژبې، 300M، ۱۲ کلپونه: انګلیسي ۱۹٫۶، عربي ۱۷٫۸، فارسي ۲۹٫۰ WER (د فارسي CER
یوازې ۴٫۳ دی: ډېرې تېروتنې د کلمو تر منځ تشه ده).

> دا نمونې وړې دي (۱۲–۳۰ کلپونه). د موډلونو پرتلې ته بس دي، خو د ۲–۵ سلنې توپیر
> پرې مه ثابتوئ. بشپړه اندازه د نوټبوک په پای کې کېږي.

### وړه آزمایښتي روزنه: موډل لا نه دی ښه شوی

300M، پر CPU، ۲۰۰ ګامه (شاوخوا ۲۰ دقیقې)، یوازې د Common Voice 22 د ۶٫۴ ساعتو څخه.
موخه یې دا وه چې د روزنې کوډ وازمویل شي، نه دا چې موډل ښه شي. مخکې ← وروسته، WER،
پر جلا کلپونو (۶۰ او ۴۷):

| حالت | Common Voice | FLEURS |
|---|---|---|
| پاک | ۴۵٫۰ ← ۴۶٫۰ | ۴۰٫۷ ← ۵۰٫۶ |
| موسیقي شاته | ۴۸٫۵ ← ۵۱٫۱ | ۴۴٫۰ ← ۵۳٫۷ |
| راډیو | ۵۵٫۹ ← ۵۴٫۸ | ۴۷٫۴ ← ۵۸٫۴ |
| تلیفون | ۶۰٫۹ ← ۵۹٫۴ | ۴۹٫۰ ← ۵۹٫۰ |
| نشید | ۵۷٫۲ ← ۵۸٫۸ | ۴۶٫۰ ← ۵۸٫۳ |
| میدان | ۶۳٫۶ ← ۶۰٫۷ | ۵۰٫۸ ← ۶۱٫۶ |

پر Common Voice شاوخوا هماغسې پاتې شو، خو پر FLEURS شاوخوا ۱۰ سلنه بدتر شو. ډېر
احتمال لري لامل یې دا وي چې یوازې د یوې سرچینې لنډ لوستل شوي کلپونه یې اورېدلي
وو. دوه پایلې:

- **له یوې سرچینې مه روزئ.** نوټبوک FLEURS، Omnilingual او Common Voice یوځای کاروي.
- `best/` اوس د **ټولو** پښتو سرچینو د WER پر منځنۍ کچه ټاکل کېږي، نو یوه سرچینه د
  بلې په زیان نه شي ښه کېدای. که `score` له لومړي (0) ګام څخه ټیټ نه شي، `best/`
  هماغه اصلي موډل پاتې کېږي.

### املا: څنګه یې سمه کړو

دوه لاملونه وو چې موډل غلط لیکل:

1. **په ډیټا کې یوه کلمه په څو ډوله لیکل شوې وه** (کیږي، کېږي). `ghag/ps_spelling.tsv` اوس ۵۰٬۵۱۴
   کلمې یوې بڼې ته اړوي: `کیږي→کېږي`، `پدې→په دې`، `دکابل→د کابل`. دا بڼه مو نه ده خوښه کړې:
   هغه ده چې ډېرې سمې پاڼې یې لیکي. روزنه، کپشن او ازموینه ټول همدا کاروي.
2. **موډل یوازې توري اوري، نه پوهېږي چې کومه کلمه شته.** `ghag/ps_words.bin` (۵٫۲ MB) په ۴۷۴
   میلیونه سمو لیکل شویو کلمو کې شمېرلي چې کومې کلمې شته او کومه پر کومې پسې راځي. دا پخوا ۷۳
   میلیونه وې.

پر داسې کلپونو چې د تنظیم لپاره نه وو کارول شوي (پرته له روزنې):

| | غلطې کلمې | داسې «کلمې» چې نشته |
|---|---|---|
| 1B یوازې | ۲۵٫۷٪ | ۵٫۴٪ |
| 1B او د کلمو حافظه | **۲۳٫۰٪** | **۱٫۳٪** |
| 300M یوازې | ۳۴٫۴٪ | ۸٫۷٪ |
| 300M او د کلمو حافظه | **۲۶٫۰٪** | **۲٫۳٪** |

د یوې ثانیې غږ لپاره ۰٫۰۰۴ ثانیې وخت اخلي. د راډیو اپ د کلمو لیست ([`assets/ps_lexicon.bin`](https://github.com/ElyasOmarcodes/TV-System/blob/claude/ghaglik-radio/assets/ps_lexicon.bin)) هم له
همدې شمېرو جوړ شوی دی.

## ۲. څه جوړ دي

| فایل | دنده |
|---|---|
| `ghag/data.py` | ډیټا راوړي، پاکوي، او د ازموینې غږونه له روزنې جلا ساتي |
| `ghag/text.py` | د پښتو لیکدود یو کوي: `ك→ک`، `گ→ګ`، `ٹ→ټ`، `ے→ی` … |
| `ghag/align.py` | اوږد غږ د خپل متن سره په کلمو برابروي او په وقفو یې پرې کوي |
| `ghag/augment.py` | پاک غږ د تلیفون، میدان، موسیقۍ، نشید او راډیو په څېر کوي |
| `ghag/record.py` | د پښتو راډیوګانې ثبتوي او ستاسو شخصي Hugging Face ته یې لېږي (`kaggle_radio.ipynb`، بې GPU) |
| `ghag/label.py` | نا تایید شوی متن ازمويي؛ د خپلو ثبتونو لپاره متن جوړوي |
| `ghag/packs.py` | سلګونه ساعته غږ په لویو فایلونو کې راوړي (Common Voice 26 او 24، LibriSpeech) |
| `ghag/session.py` | **د Kaggle یوه بشپړه ناسته پخپله چلوي**: ډیټا، روزنه، ازموینه، ساتنه |
| `ghag/tpu.py`, `jaxmodel.py`, `feed.py` | روزنه په TPU کې (JAX) |
| `ghag/train.py` | روزنه په GPU کې (PyTorch) |
| `ghag/words.py`, `ps_words.bin`, `fa_words.bin`, `ps_spelling.tsv` | د کلمو حافظه، یوه املا، او پښتو له دري بېلول |
| `tools/collect_words.py` | دا دواړه، او د راډیو اپ د کلمو لیست، له ویب څخه جوړوي |
| `ghag/evaluate.py` | WER او CER، د هرې سرچینې او هر حالت لپاره جلا |
| `ghag/live.py` | ژوندی متن، یا له فایل څخه SRT / VTT |
| `ghag/server.py` | WebSocket سرور، چې د راډیو اپ ورسره ونښلي |
| `ghag/space.py`, `space/`, `serving.py` | موډل په Hugging Face کې چالانوي: د ازمویلو پاڼه، او هغه پته چې اپ ورته غږ لېږي |
| `ghag/classroom.py`, `door.py`, `class/` | **ښوونځی**: خلک غږ او سم شوی متن لېږي، مدیر یې مني یا ردوي، او روزنه چمتو کوي |
| `ghag/lessons.py` | منل شوي کارونه د Kaggle ناستې ته وړي، او پایله یې بېرته پروګرام ته لیکي |
| `notebooks/kaggle_tpu.ipynb` | قوي روزنه، د وړیا TPU لپاره |
| `notebooks/kaggle_train.ipynb` | همدا روزنه د وړیا GPU لپاره |
| `notebooks/kaggle_hear.ipynb` | یوازې د راډیو ثبتونه لیکي (GPU)؛ موډل نه روزي |
| `notebooks/kaggle_compare.ipynb` | همدا پرتله په Kaggle کې، چې پاڼه بندولی شئ |
| `notebooks/colab_compare.ipynb` | په Google Colab کې سمّاع له نورو موډلونو سره پرتله کوي؛ هېڅ نه روزي |
| `notebooks/kaggle_space.ipynb` | روزل شوی موډل په یوه تڼۍ Hugging Face ته وړي |

## ۳. ډیټا

| سرچینه | څومره | ډول | جواز | کیلي |
|---|---|---|---|---|
| **[Common Voice 28](https://mozilladatacollective.com/datasets/cmxnwyrtq00hl06mnd2vqupqy)** `--mozilla full` | ۹۸ GB: ۵۳۱۵ ساعته، ۳۴۰۹ تایید شوي، ۸۴۸۰ کسان. یوازې ټاکلې برخه (`--full-hours 400`) د ډاونلوډ پر مهال ساتل کېږي؛ بل ځای یې بیا ایښودل منع دي | لوستل | CC0 | هو |
| [وېډیو بلاګ](https://mozilladatacollective.com/datasets/cmw55bnm300vs07nukjj2iykd) | ۱٫۹ ساعته | **میدان، سړک، خپلسرې خبرې** | CC0 | هو |
| [پنځه وړاندې کوونکي](https://mozilladatacollective.com/datasets/cmvgn9zo7000x07o4w7lexs8z) | ۸٫۹ ساعته | **د راپور ډول**؛ ژوب، کابل، کندهار، شمال، پکتیا | CC0 | هو |
| [شعر](https://mozilladatacollective.com/datasets/cmw24dnk8000q08mqbqk2x6kz) | ۰٫۶ ساعته | **ترنم ته نږدې** | CC0 | هو |
| [کتابونه](https://mozilladatacollective.com/datasets/cmvgn8l8u000t08nwtq4u9tr6) | ۵٫۵ ساعته | روایت | CC0 | هو |
| [غږ او ویډیو](https://mozilladatacollective.com/datasets/cmuzrhfbd006l07nxoe3inrzq) | ۱۲٫۷ ساعته، ۹ کسان | لوستل | CC0 | هو |
| [Common Voice خپلسرې خبرې](https://mozilladatacollective.com/datasets/cmxnwwv3n00he06mn3uug53ec) | ۳۹ ساعته، ۱۱۰ کسان؛ اوږد ځوابونه پخپله په درزونو کې پرې کېږي | خپلسرې خبرې | CC0 | هو |
| [Omnilingual corpus](https://huggingface.co/datasets/facebook/omnilingual-asr-corpus) | ۴۵۰۰ ځوابونه، هر یو ۲۵–۴۵ ث | خپلسرې؛ **جنوبي، شمالي، منځنۍ لهجې** | CC-BY | نه |
| [FLEURS](https://huggingface.co/datasets/google/fleurs) | څلور واړه ژبې؛ پښتو ۳۲۴۲ کلپونه | لوستل | CC-BY | نه |
| [Common Voice 26](https://www.kaggle.com/datasets/karimnaimy/pashto-common-voice-26-0-preprocessed) `packs --cv26` | ۲۵۶ ساعته، ۲۴۷٬۰۰۰ بېلې جملې | لوستل | CC BY-SA | نه |
| [Common Voice 24](https://huggingface.co/datasets/Adnan666/pashto-cv24-1m-processed) `packs --cv24 120` | تر ۱۱۳۶ ساعتو؛ په یوه ناسته کې شاوخوا ۴۵۰ | لوستل | CC0 | نه |
| [Neyshekar](https://huggingface.co/datasets/shekar-ai/Neyshekar) `packs --neyshekar 22` | ۹۰ ساعته فارسي | لوستل | CC0 | نه |
| [Common Voice 25 فارسي](https://huggingface.co/datasets/Peacockery/farsi-asr-corpus-v4) `packs --facv 287` | تر ۳۲۴ ساعتو فارسي | لوستل | CC0 | نه |
| [Common Voice 18 عربي](https://huggingface.co/datasets/MohamedRashad/common-voice-18-arabic) `packs --arcv 3` | شاوخوا ۵ ساعته عربي | لوستل | CC0 | نه |
| [LibriSpeech](https://huggingface.co/datasets/openslr/librispeech_asr) `packs --libri 14` | ۱۰۰ ساعته انګلیسي | کتابونه | CC-BY | نه |
| [Common Voice 22](https://huggingface.co/datasets/fsicoli/common_voice_22_0) (عامه نقل) | ۶٫۴ ساعته د روزنې + ۵۵ ساعته نا تایید شوي | لوستل | CC0 | نه |

- **ریښتیا:** د پښتو **نشید، سندرو یا تلیفون پرانیستې او لیکل شوې ډیټا مو ونه موندله**.
  د تلیفون لویه ټولګه ([IARPA Babel، LDC2016S09](https://catalog.ldc.upenn.edu/LDC2016S09))
  شته، خو له LDC څخه اخیستل کېږي او محدود جواز لري. نو دا تشه په درې لارو ډکوو: جوړ شوي حالتونه
  (`augment.py`)، ستاسو خپل غږونه (`--folder`)، او `label.py pseudo`.
- **تر ټولو لوی ګټه ستاسو په لاس کې ده:** که ۲–۵ ساعته ریښتیني نشیدونه، تلیفوني
  مرکې او راپورونه د سم متن سره برابر کړئ، د هماغو حالتونو لپاره تر سلګونو ساعتونو
  د لوستل شوي غږ ارزښتناک دي. یو پوښۍ جوړه کړئ: `a.mp3` او څنګ ته یې `a.txt`.
- د Gemini لیکل شوي کپشنونه د روزنې متن مه ګرځوئ: د Google
  [شرطونه](https://ai.google.dev/gemini-api/terms) له دې خدمته د سیال موډل جوړول منعوي.
- د نورو چینلونو غږ د روزنې لپاره یوازې د حق د څښتن په اجازه وکاروئ.

### له راډیو څخه د روزنې مثالونه (`ghag/radio.py`)

`record.py` غږونه ثبتوي، `radio.py hear` یې په GPU کې لیکي، او `radio.py pack` ترې د روزنې ټوټې جوړوي:

1. غږ په درزونو کې پرې کېږي؛ چوپتیا، موسیقي او شور لرې کېږي.
2. د هرې ټوټې ژبه پېژندل کېږي: پښتو، دري، عربي یا انګلیسي.
3. دوه بېل موډلونه یې متن لیکي. **یوازې چې دواړه سره نږدې یو شان ولیکي، ټوټه منل کېږي.** د موډل خپل ډاډ په دې کې
   مرسته نه کوي: په ۷۲ ازمویل شویو ټوټو کې یې ډاډ لوړ و، خو ۲۷٪ کلمې یې له انساني متن سره یو شان نه وې.
4. اعلان چې بیا بیا راځي یوازې دوه ځله اخیستل کېږي، او هېڅ چینل یا ژبه پر نورو نه غالبېږي.
5. له شلو ثبتونو یو (`held`) هېڅکله نه روزل کېږي: د ازموینې لپاره دی.

متنونه د ثبتونو تر څنګ په `heard/` کې پاتې کېږي، نو هېڅ ناسته یې دوه ځله نه لیکي، او TPU یې هم کاروي.

**د کابل خودماني دري:** زموږ روزنې موډل دې ته اړ کړی و چې ځینې وخت دا دري په پښتو بڼه ولیکي (`کې علمي فکر درست یې`).
لومړنی موډل یې سم لیکي (`این می فکر درست`). اوس چې پښتو کلمې نااشنا وي، له هغه هم پوښتل کېږي (`hear.as_dari`)، او د
راډیو دري هم د هغه په متن روزل کېږي.

## ۴. روزنه: ګام په ګام

### الف) وړیا، په Kaggle کې (له دې پیل وکړئ)

1. په [Kaggle](https://www.kaggle.com) کې حساب جوړ او د تلیفون شمېره تایید کړئ.
2. په [Hugging Face](https://huggingface.co/settings/tokens) کې د **Write** کیلي جوړه کړئ.
3. په [Mozilla Data Collective](https://mozilladatacollective.com) کې حساب جوړ کړئ، پورته
   پاڼې پرانیزئ، شرطونه ومنئ، او API کیلي واخلئ.
4. دواړه کتابچې په Kaggle کې پورته کړئ او هره یوه په `Save & Run All (Commit)` سره وچلوئ. په یوه وخت
   چلېدلی شي، ځکه د TPU او GPU ساعتونه جلا حساب لري:

| کتابچه | Accelerator | وخت | د اوونۍ حد | موډل چېرته ځي |
|---|---|---|---|---|
| `kaggle_tpu.ipynb` | TPU v5e-8 | ۸ نیم ساعته | ۲۰ ساعته | هماغه `ghag-ps-1b-gpu` |
| `kaggle_train.ipynb` | GPU T4 x2 | ۱۱ ساعته | ۳۰ ساعته | `ghag-ps-1b-gpu` |

**ډیسک:** Kaggle ۲۷۰۰ GB تش ځای ښيي، خو هغه نوټبوک بندوي چې له شاوخوا ۵۰ GB (زموږ اټکل) زیات وکاروي. لومړۍ TPU ناسته په
همدې ودرېده. اوس `packs --most` زموږ خپل ځای شمېري، او که ماشین ډېره حافظه ولري، فایلونه په `/dev/shm` کې ږدي.

ښه شوی موډل هر ۲۰ دقیقې وروسته ستاسو په Hugging Face حساب کې **شخصي** ساتل کېږي، او بله ناسته ترې
دوام کوي. د لاګ په پای کې یو لنډ جدول دی: غلطې کلمې مخکې، وروسته، او د کلمو له حافظې سره.

Mozilla د ورځې اوه وړیا ډاونلوډونه پرېږدي (د کابل په وخت سهار ۴:۳۰ له سره پیلېږي): TPU څلور اخلي او
GPU درې. نو په یوه ورځ کې هره کتابچه یو ځل وچلوئ.

**د ۲۰۲۶/۱۲/۲۵ د GPU روزنه** (`ghag-ps-1b-gpu`، ۱۰٫۵ ساعته، شاوخوا ۳۰۰ ساعته پښتو). د پښتو غلطې کلمې؛ د دوو
موډلونو د ازموینې غږونه یو ډول خو کټ مټ یو شان نه دي، نو پرتله نږدې ده. د غږ حالتونه مصنوعي دي:

| حالت | سمّاع 300M | نوی 1B | 1B او د کلمو حافظه |
|---|---|---|---|
| پاک | ۲۸٫۹٪ | ۲۱٫۹٪ | **۱۷٫۸٪** |
| تلیفون | ۳۴٫۶٪ | ۲۴٫۶٪ | **۱۹٫۵٪** |
| موسیقي | ۳۰٫۳٪ | ۲۲٫۴٪ | **۱۸٫۴٪** |

په تنظیمي کلپونو کې همدا 1B له ۲۲٫۹٪ (بې روزنې) څخه ۱۹٫۹٪ ته راښکته شو.

**نورې ژبې:** په همدې روزنه کې دري ښه شوه (FLEURS: ۲۲٫۸ ← ۱۳٫۵٪)، خو عربي ۸٫۷ ← ۱۰٫۶٪ او انګلیسي ۱۱٫۳ ← ۱۲٫۶٪
شوه. ځکه اوس د روزنې ۹۰٪ پښتو او دري دي، او عربي او انګلیسي هغه اصلي موډل لیکي چې هېڅ نه دی بدل شوی
(`ghag/hear.py`). زموږ موډل پېژني چې کومه ژبه ده (`words.language`): د ازموینې ټول ۴۰ پښتو او ۳۴ انګلیسي، او له ۳۶ عربي کلپونو ۳۵ یې سم وپېژندل. `best/` ته هغه موډل نه ځي چې پښتو یې د دري په تاوان ښه شوې وي.

**دري:** موډل به د ملي راډیو دري په پښتو تورو لیکله (`مې تواند`, `زندګی`). اوس هره ټوټه لومړی پېژندل کېږي
(`words.tongue`) او دري په خپلو تورو او خپله حافظه لیکل کېږي. پر ۳۰ ایراني کلپونو غلطې کلمې ۲۴٫۳ ← ۱۹٫۹٪ شوې؛ له ۴۰ پښتو
کلپونو هېڅ یو دري ونه ګڼل شو.

**د کلمو لویه حافظه وازمویل شوه، ګټه یې ونه کړه (۲۰۲۶/۱۲/۳۱):** PashtoCorp (`ihanif/pashto-corpus`، ۱۲۵۰ میلیونه کلمې) له
زړو متنونو سره یوځای، د تکراري کرښو او د PDF د ماتو متنونو له لرې کولو وروسته شاوخوا ۵۰۰ میلیونه کلمې پاتې شوې (زاړه متنونه په همدې
حساب ۳۳۰). پر ۶۲۱ غږونو (۲٫۳ ساعته، ۲۴۰ یې د راډیو) غلطې کلمې ۱۳٫۰۹ ← ۱۲٫۹۸٪: توپیر ۰٫۱۱، ۹۵٪ حد ‎−۰٫۲۰ تر ‎+۰٫۴۴‎،
یعنې تصادف هم کېدای شي؛ په راډیو کې ۸٫۲ ← ۸٫۴٪. زاړه حافظه له مخکې د راډیو د سمو متنونو ۹۹٫۷٪ کلمې پېژني. نو `ps_words.bin` بدل نه شو.

**یو موډل:** GPU او TPU دواړه له تر ټولو نوي 1B څخه پیل کوي. د GPU هره ناسته د CV 24 نور ۸۰ فایلونه (شاوخوا ۳۰۰ ساعته)
اوري، او اصلي خبرې او مرکې درې ځله، هر ځل په بل حالت کې.

**3B وروسته:** `python -m ghag.session tpu --big` یې روزي؛ اوس نه کارول کېږي. ولې ښه ښکاري: پر ۴۰ یو شان پښتو کلپونو بې روزنې 3B له روزل شوي 1B څخه لږې غلطۍ وکړې (۱۸٫۲٪ د ۲۰٫۰٪ پر ځای؛ د کلمو له
حافظې سره ۱۵٫۹٪ د ۱۸٫۴٪ پر ځای). کلپونه لږ دي، نو دا نښه ده، ثبوت نه.

### ب) په کرایه GPU کې، د بشپړې ډیټا سره (وروستی کیفیت)

د Common Voice 28 لپاره لږ تر لږه ۳۰۰ GB ډیسک پکار دی، نو وړیا ځای ورته بس نه دی.
د RunPod [بیه](https://www.runpod.io/pricing) (۲۰۲۶ دسمبر): A100 80 GB په ساعت کې شاوخوا ۲٫۰۹ ډالره.

```bash
git clone https://github.com/elyasomarcodes/tv-system && cd tv-system/asr
pip install -e .[train,mozilla]
export MDC_API_KEY=...

python -m ghag.data  --out data --mozilla small,full
python -m ghag.align --model hf-audio/omniasr-ctc-1b-v2 --manifest data/train.jsonl --out data/train-cut.jsonl --clips data/audio/cut
python -m ghag.align --model hf-audio/omniasr-ctc-1b-v2 --manifest data/dev.jsonl   --out data/dev-cut.jsonl   --clips data/audio/cut
python -m ghag.train --config configs/a100-1b.json --set 'train=["data/train-cut.jsonl"]' --set dev=data/dev-cut.jsonl
python -m ghag.evaluate --model out/ps-1b/best --manifest data/test.jsonl --scenes clean,phone,field,music,nasheed,radio
```

لومړی ۳۰ دقیقې وګورئ: `sec_per_step` × `max_steps` ټول وخت (او لګښت) ښيي.

### ج) د خپلو خپرونو زده کول

```bash
# خپل غږونه د خپل متن سره
python -m ghag.data --out data --folder nasheed=/my/nasheeds --folder phone=/my/calls
# بې متنه ثبتونه: یوازې هغه کرښې ساتي چې دوه بېل موډلونه پرې یو خوله وي
python -m ghag.label pseudo --model out/ps-1b/best --second whisper:uzair0/Katib-ASR \
    --audio /my/recordings --out data/tv.jsonl --clips data/audio/tv
```

## ۵. کارول

### الف) په Hugging Face کې (سمّاع)

`notebooks/kaggle_space.ipynb` په Kaggle کې وچلوئ (بې GPU، یوازې `HF_TOKEN` غواړي). شاوخوا ۱۵ دقیقې
وروسته ستاسو په حساب کې یوه **شخصي** پاڼه جوړېږي (او ۱۵ دقیقې نورې وروسته ښوونځی، لاندې وګورئ): هلته فایل، مایکروفون یا ژوندۍ راډیو ازمویلی
شئ. اپ همدې پتې ته غږ لېږي:

```
POST https://USER-sammaa.hf.space/caption?langs=ps,fa     Authorization: Bearer <Read ټوکن>
  → {"text": "…", "words": [["کلمه", پیل, پای, ډاډ], …], "seconds": 8.5, "took": 0.9}
GET  https://USER-sammaa.hf.space/about
```

- وړیا حساب دوه داسې پاڼې لرلی شي (ZeroGPU)، که حساب له ۳۰ ورځو زوړ وي. له ۴۸ ساعتو بې کارۍ
  وروسته ویده کېږي، او په لومړۍ غوښتنه بېرته ویښېږي.
- د اپ لنډ کلپونه په CPU لیکل کېږي (۸ بټه موډل)، نو د ورځې د GPU دقیقې نه لګوي. GPU یوازې تر یوې
  دقیقې اوږدو ثبتونو ته کارېږي؛ که نه وي، CPU یې لیکي.
- موډل په خپل شخصي ځای کې پاتې کېږي او پاڼې ته یوازې د لوستلو په بڼه نښلول کېږي. په پاڼه کې هېڅ
  ټوکن نشته.

### ب) ښوونځی: خلک سمّاع ته ور زده کوي

همدا نوټبوک دویم سرور هم جوړوي، `USER-sammaa-class`. د [«سمّاع ښوونځی»](../school/README.md) پروګرام ورسره خبرې کوي:

1. **مدیر** (د Hugging Face د حساب خاوند) په خپل Read ټوکن ننوځي، کسان ورزیاتوي او هر چا ته بلنه لېږي.
2. **کارکوونکی** په خپله بلنه ننوځي؛ Hugging Face حساب ته اړتیا نه لري. غږ ثبتوي، فایل راوړي، یا د راډیو
   هغه ټوټې اخلي چې دوه موډلونه پرې یو خوله نه وو. سمّاع لومړی متن لیکي، او دی یې سموي.
3. مدیر هره ټوټه اوري او مني یې، سموي یې، یا یې ردوي. ګوري چې چا څو ساعته، په کومو ژبو او په کوم حالت کې غږ لېږلی.
4. مدیر «روزنه چمتو کړئ» ټک کوي، او بیا په Kaggle کې د GPU یا TPU نوټبوک چلوي. ناسته نوی امر پخپله مومي
   (`lessons.py`)، درې ځله یې اوري، او له روزنې مخکې او وروسته شمېرې بېرته پروګرام ته لیکي. Kaggle له پروګرامه نه شي
   پیلېدلای، ځکه چې له بهره پیل شوې ناسته `HF_TOKEN` نه ویني.

- سرور عام دی، خو بې بلنې یا د مدیر له ټوکنه هېڅ نه ورکوي. کارکوونکی یوازې خپل کار ویني. په سرور کې هېڅ ټوکن نشته.
- هر څه د مدیر په شخصي صندوق (bucket) `ghag-class` کې دي: `people.json`، `book/`، `sound/`، `orders/`، `trained/`.
  چې یو کس لرې شي، ټول غږونه یې هم پاکېږي.
- له هرو شلو ټوټو یوه نه روزل کېږي؛ په هغې ازمویل کېږي چې د ښوونځي کار ګټه کوي که نه.
- یوه روزنه د Kaggle شاوخوا ۱۱ ساعته لګوي، نو د منل شوي نوي غږ پنځه ساعته ښه اندازه ده.

### ج) په خپل کمپیوټر کې

همدا نن، پرته له روزنې، هم کار کوي (`hf-audio/omniasr-ctc-1b-v2` پر ځای خپل موډل ورکړئ):

```bash
python -m ghag.live --model hf-audio/omniasr-ctc-1b-v2 news.mp4 --format srt > news.srt
python -m ghag.live --model hf-audio/omniasr-ctc-1b-v2 --langs ps --stream https://stream.live.vc.bbcmedia.co.uk/bbc_pashto_radio
python -m ghag.server --model hf-audio/omniasr-ctc-1b-v2       # ws://127.0.0.1:8765
```

د ژوندۍ BBC پښتو راډیو یوه تلیفوني مرکه، 1B، پرته له روزنې:

> `[12.1–15.1]` تاسو په کندهار کې هستئ که د کندهار په اړه باندې راته اووایاس
> `[16.8–20.8]` ستاسو په کم تاسو د کمې سیمې نه د کندهار د کم ځای خبري راسره کوی

- په نعت او سندره کې اساس موډل لا کمزوری دی: د RTA په یوه نعت کې یې «محمد رسول الله»
  سم ولیکل، خو ډېر نور یې غلط.
- 1B د ژوندي کار لپاره GPU غواړي: په ۴ هستو CPU کې د ۲۵ ثانیو غږ ۳۴ ثانیې وخت واخیست.
- متن بې ټکو او کامو راځي، او شمېرې په کلمو («دوه زره»).

## ۶. نقشه

| پړاو | کار | حالت |
|---|---|---|
| ۱ | څېړنه، د موډلونو ازموینه، د ډیټا موندل | ✅ |
| ۲ | د ډیټا، روزنې، اندازې او ژوندي متن کوډ | ✅ |
| ۳ | په Kaggle کې د 300M روزل | ✅ لومړی موډل جوړ شو |
| ۴ | د 1B روزل په TPU او GPU کې، له ۸۵۰ ساعتونو پښتو سره | روان |
| ۵ | موډل په Hugging Face کې، او اپ ورسره نښلول | ✅ |
| ۶ | **ریښتینی streaming:** [Nemotron 3.5 ASR](https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b) د پښتو لپاره، ځنډ ۰٫۳–۱٫۱ ث | وروسته له ۴ |

پر ۶ پړاو باور لرو، ځکه یو چا همدا کار په [فارسي](https://huggingface.co/mehdi-hf/nemotron-asr-streaming-farsi)
کړی دی: ۱۱۸۱ ساعته ډیټا، ۸ × H100، ۸٫۹ ساعته، او په FLEURS کې ۸٫۸٪ WER. د پښتو ډیټا اوس تر دې ډېره ده.
هغه کار لوی GPU غواړي، او د ۴ پړاو موډل به یې د متن ښوونکی وي.

## English

`asr/` trains our own live-caption model: Pashto first, plus Dari/Persian, Arabic
and English. It fine-tunes Meta's omniASR-CTC (Apache-2.0), which beat the
Pashto-specific Katib-ASR in our small test before any training (WER 21.5 vs 36.2
on Common Voice, 31.1 vs 50.4 on FLEURS, 15 clips each). Clean speech is degraded
in training to sound like phone calls, field reports, music beds, nasheeds and
radio. One session hears about 850 hours of Pashto: Common Voice 26 and 24
without an account, FLEURS, the Omnilingual corpus, and Mozilla's smaller sets.
We found no open transcribed Pashto nasheed, song or phone corpus; your own
recordings with text (`--folder`) are the best fix. `ghag.session` runs a whole
training on Kaggle's free machines: the 1B model on a TPU in JAX
(`notebooks/kaggle_tpu.ipynb`) or on two T4 in PyTorch (`kaggle_train.ipynb`).
Labels, captions and scores share one spelling (`ps_spelling.tsv`), and Pashto is
written with the help of word counts from 474 million words (`words.py`).
`ghag/space.py` puts the trained model on a private Hugging Face Space, with a page to
try it and the HTTP address the app sends its sound to.

```bash
pip install -e .[dev] && pytest
```

## یو موډل، دوه ماشینونه

GPU او TPU اوس **یو** موډل روزي (`ghag-ps-1b-gpu`)، یو په بل پسې. هره ناسته له وروستي موډل پیلېږي او که یې ښه کړ، پر هماغه ځای یې ږدي. که یو ماشین روزنه کوي او بل پیل شي، هغه بل پخپله ودرېږي (`session.claim`)، چې موډل دوه نه شي.

## چې ژبه په منځ کې بدله شي

کله چې د پښتو ویناوال پسې سمدستي د دري راپور راشي، موډل به یو ویناوال پرېښود. اوس `hear.speakers` لومړی لنډې ټوټې جلا اوري چې ژبه یې وپېژني، او بیا هره ژبه په خپل وار لیکي. ۲۱ نښلول شوي پښتو/فارسي کلپونه: د غلطو کلمو سلنه ۳۹٫۵ ← ۲۵٫۴؛ ۲۶ یو‌ژبي کلپونه: ۲۱٫۱ ← ۲۱٫۶. په روزنه کې هم اوس ۱۲٪ کلپونه (`join`) دوه ژبې یو په بل پسې لري.

## Gemini املا سموي، مانا نه

په اپ کې Gemini یوازې د سمّاع متن ویني، غږ نه. ځکه یې ځواب پټ نه منل کېږي؛ [`careful.dart`](https://github.com/ElyasOmarcodes/TV-System/blob/claude/ghaglik-radio/lib/captions/careful.dart) یې کلمه په کلمه له کپشن سره پرتله کوي:

- هماغه غږ په سمه املا (ډیر ← ډېر، ندي ← نه دي): منل کېږي.
- بله ورته‌غږې کلمه: یوازې هلته چې سمّاع پخپله ډاډمن نه و (ډاډ له ۰٫۹ کم).
- د «نه» زیاتول یا لرې کول، بدل عدد، نوې یا ورکه کلمه: نه منل کېږي او د سمّاع متن پاتې کېږي.

په ۵۵ رښتینو کلپونو کې له ۰٫۹ کمه ډاډ لرونکې پښتو کلمې له درېیو دوه غلطې وې، نورې له پنځو یوه.
