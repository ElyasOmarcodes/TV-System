import 'package:material_ui/material_ui.dart';

import 'kit.dart';
import 'look.dart';
import 'scope.dart';
import 'words.dart';

const _forAll = [
  (Icons.mic_rounded, Tone.rose, 'غږ څنګه ثبت کړم؟', 'د (+) تڼۍ ټک کړئ، بیا «غږ ثبت کړئ». پر لوی دایره ټک کړئ او خبرې وکړئ. چې بس شو، «بس، ولېږئ» ټک کړئ. سمّاع یې لیکي او تاسو یې سموئ.'),
  (Icons.menu_book_rounded, Tone.amber, 'جملې لوستل څه دي؟', 'یوه لیکلې جمله درته ښکاري. په لوړ غږ یې ولولئ او «سم مې ولوست» ټک کړئ. متن له مخکې سم دی، نو سمون نه غواړي.'),
  (Icons.edit_note_rounded, Tone.violet, 'متن څنګه سم کړم؟', 'غږ واورئ، او هماغه څه ولیکئ چې اورئ. ټکي لرونکې کلمې سمّاع ته روښانه نه وې. که املا بله وي، شنه وړاندیز ټک کړئ.'),
  (Icons.content_cut_rounded, Tone.sea, 'که په ټوټه کې بل غږ وي؟', 'پورته قیچي ټک کړئ، دواړه څنډې راکاږئ، او یوازې ښه برخه پرېږدئ. که ټول غږ خراب وي، «پاکه یې کړئ» ټک کړئ.'),
  (Icons.format_list_numbered_rounded, Tone.violet, 'بلې ټوټې ته څنګه لاړ شم؟', 'پورته د لېست تڼۍ ټک کړئ او هره ټوټه چې غواړئ، پر هغې ټک کړئ. یا د ټوټې د شمېرې تر څنګ غشي ووهئ. پاتې ټوټې پر خپل ځای پاتې کېږي.'),
  (Icons.speed_rounded, Tone.sky, 'غږ ډېر چټک دی', 'د غږ لاندې ۱× ټک کړئ؛ ورو کېږي. پر څپو هر ځای ټک کړئ، غږ له هماغه ځایه پیلېږي.'),
  (Icons.wifi_off_rounded, Tone.slate, 'که انټرنېټ پرې شي؟', 'ثبت شوی غږ په وسیله کې پاتې کېږي او بیا پخپله لېږل کېږي.'),
];

const _forOwner = [
  (Icons.person_add_rounded, Tone.sky, 'کارکوونکی څنګه راولم؟', '«کسان» پرانیزئ، «نوی کس ور وبولئ» ټک کړئ، نوم ولیکئ او بلنه په واټس‌اپ ور ولېږئ.'),
  (Icons.swipe_rounded, Tone.coral, 'کتنه څنګه چټکه کړم؟', 'غږ واورئ. کارت ښي خوا ته کش کړئ، منل کېږي؛ کیڼې خوا ته یې کش کړئ، رد کېږي. پر کمپیوټر Enter منل او Delete ردول دي.'),
  (Icons.verified_rounded, Tone.leaf, 'باوري کس څه دی؟', 'چې کار یې تل سم وي، د هغه پاڼه پرانیزئ او «باوري کس» روښانه کړئ. نور به یې کار بې کتنې منل کېږي.'),
  (Icons.fact_check_rounded, Tone.coral, 'نور هم کتنه کولای شي؟', 'هو. «کسان» پرانیزئ، پر نوم یې ټک وکړئ، او «کتونکی» وټاکئ. هغه به د نورو ټوټې منلای او ردولای شي، خپلې نه.'),
  (Icons.shield_rounded, Tone.violet, 'خپل ځای‌ناستی څنګه وټاکم؟', '«کسان» پرانیزئ، پر نوم یې ټک وکړئ، او «مرستیال مدیر» وټاکئ. هغه به ستاسو په شان ټوله اداره کولای شي. که یوازې یو څو واکونه ورکوئ، «هر واک جلا وټاکئ» ټک کړئ.'),
  (Icons.groups_rounded, Tone.sky, 'که څو کسان په یوه وخت کتنه وکړي؟', 'ستونزه نشته. سرور هر کتونکي ته بېلې ټوټې ورکوي؛ یوه ټوټه هېڅکله دوو کسانو ته نه ځي. په «کتنه» کې وینئ چې همدا اوس څوک ګوري. څوک چې ووځي، پاتې ټوټې یې سمدستي نورو ته ورکول کېږي.'),
  (Icons.inventory_2_rounded, Tone.leaf, 'بسته څه ده؟', 'هر ځل چې روزنه چمتو کوئ، ټول نوي منل شوي غږونه یوه بسته کېږي او تړل کېږي. له هغې وروسته نوي غږونه راتلونکې بستې ته ځي. ټولې بستې په «روزنه» کې وینئ.'),
  (Icons.rocket_launch_rounded, Tone.violet, 'روزنه څنګه پیل کړم؟', 'چې کړۍ ډکه شي، «دا بسته روزنې ته چمتو کړئ» ټک کړئ. بیا په کېګل کې خپل نوټبوک یو ځل وچلوئ. پایله همدلته راځي.'),
  (Icons.campaign_rounded, Tone.rose, 'ټولو ته پیغام', '«تنظیمات» پرانیزئ، «ټولو ته پیغام» ولیکئ. د هر چا په کور پاڼه کې ښکاري.'),
];

/// Short answers to what people ask.
class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), owner = Scope.of(context).teacher.me?.isOwner ?? false;
    return Stage(
      'لارښود',
      tone: Tone.orchid,
      icon: Icons.help_rounded,
      body: Pages([
        for (final (title, all) in [if (owner) ('د مدیر لپاره', _forOwner), ('د ټولو لپاره', _forAll)]) ...[
          Part(title, top: 10),
          for (final (icon, tone, q, a) in all)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Leaf(
                pad: EdgeInsets.zero,
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    leading: Gem(icon, tone, size: 40),
                    title: Text(q, style: l.title),
                    iconColor: l.key,
                    collapsedIconColor: l.dim,
                    childrenPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 18),
                    children: [SizedBox(width: double.infinity, child: Text(a, style: l.body))],
                  ),
                ),
              ),
            ),
        ],
        const Part('پر کمپیوټر د کیبورډ لارې'),
        Rows([
          for (final (k, what) in const [('Ctrl + Space', 'غږول یا درول، د سمولو پر مهال'), ('Ctrl + Enter', 'سم شوی متن لېږل'), ('Space', 'غږول، په کتنه کې'), ('Enter', 'منل'), ('Delete', 'ردول'), ('E', 'په کتنه کې متن سمول')])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(children: [
                Expanded(child: Text(what, style: l.body)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
                  decoration: ShapeDecoration(color: l.sunk, shape: Look.round(11)),
                  child: Text(k, textDirection: TextDirection.ltr, style: l.label),
                ),
              ]),
            ),
        ]),
        const SizedBox(height: 18),
        Text('$programName · سمّاع ته زموږ ژبه ور زده کوو', textAlign: TextAlign.center, style: l.small),
      ]),
    );
  }
}
