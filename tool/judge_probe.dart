// ignore_for_file: avoid_print
// Asks the real judge about a few made-up passages:
//   GEMINI_API_KEY=… dart run tool/judge_probe.dart
import 'dart:io';

import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/rules/judge.dart';
import 'package:tv_system/rules/rule.dart';

Future<void> main() async {
  final router = ModelRouter(apiKey: Platform.environment['GEMINI_API_KEY']!);
  const water = Rule(id: 'water', name: 'اوبه', topic: 'د اوبو کموالی او وچکالي');
  const school = Rule(id: 'school', name: 'ښوونځي', topic: 'د نجونو زده کړې');
  const angry = Rule(id: 'angry', name: 'قهر', moods: {Mood.angry});
  const happy = Rule(id: 'happy', name: 'خوشحالي', moods: {Mood.happy});
  const rules = [water, school, angry, happy];
  const passages = {
    'water': ['سلام، زه له کندهار څخه یم.', 'زموږ په کلي کې څاګانې وچې شوې دي، درې کاله باران نه دی شوی.', 'خلک اوبه په ټانکر راوړي.'],
    'happy': ['ډېر ډېر مبارک شه!', 'زه نن دومره خوشحاله یم چې له خوښۍ مې ژړا راځي، زموږ ټیم وګټله!', 'هههه، ژوندي دې وي زلمي!'],
    'angry': ['ته ولې دروغ وایې؟', 'بس کړه! دا خیانت دی، شرم وکړه، موږ دې نور نه پرېږدو!'],
    'none (weather)': ['سبا به په کابل کې هوا صافه وي.', 'د تودوخې درجه به اتلس وي.'],
    'none (calm news of deaths)': ['په ټرافیکي پېښه کې درې کسان مړه شول.', 'ټپیان روغتون ته ولېږدول شول.'],
    'none (word water only)': ['د اوبو او برېښنا وزیر نن له خپل ازبک سیال سره وکتل.', 'دواړو پر سوداګرۍ خبرې وکړې.'],
  };
  final list = [
    for (final p in passages.entries) Passage(channelId: p.key, channelName: 'ازموینه', lines: p.value, rules: rules),
  ];
  final judge = Judge(router: () => router);
  final at = DateTime.now();
  final out = await judge.judge(list);
  print('${DateTime.now().difference(at).inMilliseconds} ms, ${judge.requests} requests');
  for (final p in list) {
    print('${p.channelId}: ${[for (final v in out ?? <Verdict>[]) if (v.passage == p) '${v.rule.id} ${v.sure} «${v.why}»']}');
  }
  if (out == null) print('no answer');
  exit(0);
}
