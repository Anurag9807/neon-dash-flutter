import 'dart:math';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const leaf = Color(0xFF35C46A), sun = Color(0xFFFFC53D), ink = Color(0xFF0B2A22);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(MaterialApp(
      title: 'Jungle Dash',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const Game()));
}

enum Screen { splash, menu, play, paused, over }

class Item {
  Item(this.lane, this.z, this.type); // 0 log, 1 branch, 2 rock, 3 coin
  final int lane, type;
  double z;
}

class Game extends StatefulWidget {
  const Game({super.key});
  @override
  State<Game> createState() => GameState();
}

class GameState extends State<Game> with SingleTickerProviderStateMixin {
  Screen screen = Screen.splash;
  final rng = Random();
  final items = <Item>[];
  late final Ticker ticker;
  Duration last = Duration.zero;
  int lane = 0, coins = 0, best = 0;
  double x = 0, jump = 0, slide = 0, dist = 0, next = 0, clock = 0;
  Offset drag = Offset.zero;
  bool swiped = false, revived = false;
  int bonus = 0, combo = 0, bank = 0, row = 0;
  double mode = 1, nitro = 0, cool = 0;
  double magnet = 0, shield = 0, twice = 0, ready = 0, safe = 0;
  int get level => 1 + dist ~/ 500;

  int get score => dist.toInt() + coins * 10 + bonus;
  double get height => jump > 0 ? sin(pi * (1 - jump / .7)) * 1.8 : 0;
  double get night => (1 - cos(clock * pi / 30)) / 2; // 60 s day-night cycle

  @override
  void initState() {
    super.initState();
    ticker = createTicker(tick)..start();
    SharedPreferences.getInstance().then((p) {
      best = p.getInt('best') ?? 0;
      bank = p.getInt('bank') ?? 0;
    });
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) screen = Screen.menu;
    });
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  void start() {
    items.clear();
    lane = coins = 0;
    x = jump = slide = dist = next = 0;
    bonus = combo = row = 0;
    magnet = shield = twice = safe = 0;
    revived = false;
    nitro = cool = 0;
    ready = 3;
    screen = Screen.play;
  }

  void tick(Duration now) {
    final dt = min((now - last).inMicroseconds / 1e6, .05);
    last = now;
    if (screen == Screen.paused) return;
    setState(() {
      clock += dt;
      if (screen != Screen.play) return;
      if (ready > 0) {
        ready = max(0, ready - dt);
        return;
      }
      magnet = max(0, magnet - dt);
      shield = max(0, shield - dt);
      twice = max(0, twice - dt);
      safe = max(0, safe - dt);
      nitro = max(0, nitro - dt);
      cool = max(0, cool - dt);
      final step = min(15 + dist / 100, 32.0) * mode * (nitro > 0 ? 1.6 : 1) * dt;
      dist += step;
      x += (lane - x) * min(1, dt * 14);
      jump = max(0, jump - dt);
      slide = max(0, slide - dt);
      next -= step;
      if (next <= 0) {
        next = 15;
        if (++row % 6 == 0) items.add(Item(rng.nextInt(3) - 1, 77, 4 + rng.nextInt(3)));
        final l = rng.nextInt(3) - 1;
        items.add(Item(l, 70, rng.nextInt(3)));
        for (var i = 0; i < 4; i++) {
          items.add(Item((l + 2) % 3 - 1, 70 + i * 2.0, 3));
        }
      }
      for (final o in items.toList()) {
        o.z -= step;
        final near = o.z.abs() < .7 && (o.lane == lane || (magnet > 0 && o.type == 3));
        if (near && o.type == 3) {
          coins++;
          bank++;
          combo++;
          bonus += (combo ~/ 10 + (twice > 0 ? 1 : 0)) * 10;
          if (coins == 30) bonus += 200;
          save();
          items.remove(o);
        } else if (near && o.type > 3) {
          if (o.type == 4) magnet = 8;
          if (o.type == 5) shield = 10;
          if (o.type == 6) twice = 10;
          items.remove(o);
        } else if (near && safe == 0 &&
            (o.type == 2 || (o.type == 0 && height < .6) || (o.type == 1 && slide == 0))) {
          if (shield > 0) {
            shield = 0;
            safe = 1;
            items.remove(o);
            continue;
          }
          screen = Screen.over;
          HapticFeedback.heavyImpact();
          if (score > best) {
            best = score;
            SharedPreferences.getInstance().then((p) => p.setInt('best', best));
          }
        } else if (o.z < -5) {
          if (o.type == 3) combo = 0;
          items.remove(o);
        }
      }
    });
  }

  void save() => SharedPreferences.getInstance().then((p) => p.setInt('bank', bank));

  void revive() {
    bank -= 50;
    revived = true;
    items.clear();
    screen = Screen.play;
    ready = 3;
    save();
  }

  Widget hud() => Align(
      alignment: const Alignment(0, -.68),
      child: ready > 0
          ? title('${ready.ceil()}', 90)
          : title(
              'Level $level   Mission ${min(coins, 30)}/30\n'
              '${magnet > 0 ? "Magnet ${magnet.ceil()}  " : ""}'
              '${shield > 0 ? "Shield ${shield.ceil()}  " : ""}'
              '${twice > 0 ? "2x ${twice.ceil()}  " : ""}'
              '${combo >= 10 ? "Combo $combo" : ""}',
              18));

  void swipe(Offset d) {
    if (screen != Screen.play) return;
    if (d.dx.abs() > d.dy.abs()) {
      lane = (lane + d.dx.sign.toInt()).clamp(-1, 1);
    } else if (d.dy < 0 && jump == 0) {
      jump = .7;
      slide = 0;
    } else if (d.dy > 0) {
      slide = .7;
      jump = 0;
    }
  }

  Widget glass(Widget child) => ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
              padding: const EdgeInsets.all(20),
              color: const Color(0x660B2A22),
              child: child)));

  Widget title(String t, double size) => Text(t,
      textAlign: TextAlign.center,
      style: TextStyle(
          fontSize: size,
          height: 1,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          shadows: const [Shadow(color: ink, offset: Offset(0, 5), blurRadius: 8)]));

  Widget card(String head, String sub, String action, VoidCallback onTap) => Align(
      alignment: const Alignment(0, -.25),
      child: glass(Column(mainAxisSize: MainAxisSize.min, children: [
        title(head, 46),
        const SizedBox(height: 14),
        Text(sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 24),
        FilledButton.icon(
            onPressed: onTap,
            icon: const Icon(Icons.play_arrow_rounded, size: 30),
            label: Text(action, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            style: FilledButton.styleFrom(
                backgroundColor: sun,
                foregroundColor: ink,
                minimumSize: const Size(220, 60))),
      ])));

  Widget overlay() => switch (screen) {
        Screen.splash => Container(
            color: ink,
            alignment: Alignment.center,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.forest_rounded, size: 120, color: leaf),
              title('Jungle Dash', 40),
            ])),
        Screen.menu => card('Jungle\nDash', 'Best score: $best   Coins: $bank\nSwipe to move, jump and slide', 'Play', start),
        Screen.paused => card('Paused', 'Score: $score', 'Resume', () => setState(() => screen = Screen.play)),
        Screen.over => Stack(children: [
            card('Game over', 'Score: $score\nBest: $best\nCoin bank: $bank', 'Retry', start),
            if (!revived && bank >= 50)
              Align(
                  alignment: const Alignment(0, .6),
                  child: FilledButton.icon(
                      onPressed: revive,
                      icon: const Icon(Icons.favorite),
                      label: const Text('Revive for 50 coins'))),
          ]),
        Screen.play => SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Align(
                    alignment: Alignment.topCenter,
                    child: glass(Row(children: [
                      title('$score', 30),
                      const Spacer(),
                      const Icon(Icons.monetization_on, color: sun),
                      Text(' $coins', style: const TextStyle(fontSize: 22)),
                      const SizedBox(width: 12),
                      IconButton.filledTonal(
                          icon: const Icon(Icons.pause_rounded),
                          onPressed: () => setState(() => screen = Screen.paused)),
                    ]))))),
      };

  @override
  Widget build(BuildContext context) => Scaffold(
      body: GestureDetector(
          onPanStart: (_) {
            drag = Offset.zero;
            swiped = false;
          },
          onPanUpdate: (d) {
            drag += d.delta;
            if (swiped || drag.distance < 24) return;
            swiped = true;
            swipe(drag);
          },
          child: Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: World(this)),
            overlay(),
            if (screen == Screen.play) hud(),
            if (screen == Screen.menu)
              Align(
                  alignment: const Alignment(0, .55),
                  child: SegmentedButton<double>(
                      style: SegmentedButton.styleFrom(
                          backgroundColor: ink,
                          selectedBackgroundColor: sun,
                          selectedForegroundColor: ink),
                      segments: const [
                        ButtonSegment(value: 1, label: Text('Normal')),
                        ButtonSegment(value: 1.4, label: Text('Fast')),
                        ButtonSegment(value: 1.8, label: Text('Turbo')),
                      ],
                      selected: {mode},
                      onSelectionChanged: (v) => mode = v.first)),
            if (screen == Screen.play)
              Align(
                  alignment: const Alignment(.9, .92),
                  child: FloatingActionButton.extended(
                      backgroundColor: cool == 0 ? sun : Colors.grey,
                      foregroundColor: ink,
                      onPressed: () {
                        if (cool == 0 && ready == 0) {
                          nitro = 3;
                          cool = 10;
                        }
                      },
                      icon: const Icon(Icons.local_fire_department),
                      label: Text(cool == 0 ? 'Nitro' : '${cool.ceil()}'))),
          ])));
}

class World extends CustomPainter {
  World(this.g);
  final GameState g;

  @override
  void paint(Canvas canvas, Size s) {
    final n = g.night, hz = s.height * .34, unit = min(s.width * .27, 150.0);
    double k(double z) => 7 / (max(z, -4) + 7);
    Offset p(double x, double y, double z) =>
        Offset(s.width / 2 + x * unit * k(z), hz + (s.height * .78 - hz - y * unit) * k(z));
    Color tint(int c) => Color.lerp(Color(c), const Color(0xFF07142E), n * .65)!;
    Paint fill(Color c) => Paint()..color = c;
    void poly(List<Offset> pts, Color c) => canvas.drawPath(Path()..addPolygon(pts, true), fill(c));
    void oval(Offset c, double w, double h, Color col) =>
        canvas.drawOval(Rect.fromCenter(center: c, width: w, height: h), fill(col));
    void limb(Offset a, Offset b, double w, Color c) => canvas.drawLine(
        a,
        b,
        Paint()
          ..color = c
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round);

    // sky, stars, sun and moon
    canvas.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.center, colors: [
            Color.lerp(const Color(0xFF3FA9F5), const Color(0xFF050B24), n)!,
            Color.lerp(const Color(0xFFCFF3FF), const Color(0xFF27356B), n)!,
          ]).createShader(Offset.zero & s));
    if (n > .5) {
      for (var i = 0; i < 50; i++) {
        oval(Offset((i * 97.0) % s.width, (i * 53.0) % hz), 2, 2, Colors.white.withAlpha(((n - .5) * 500).toInt()));
      }
    }
    final orb = Offset(s.width * .78, hz * (.35 + .3 * (n > .5 ? 1 - n : n)));
    oval(orb, 90, 90, (n > .5 ? Colors.white : sun).withAlpha(40));
    oval(orb, 50, 50, n > .5 ? const Color(0xFFE8EEFF) : sun);

    // mountain with waterfall
    void fall(double cx, double top, double bottom, double w) {
      poly([Offset(cx - w / 2, top), Offset(cx + w / 2, top), Offset(cx + w, bottom), Offset(cx - w, bottom)], tint(0xFF8FE3F5));
      for (var i = 0; i < 14; i++) {
        final t = (g.clock * .9 + i * .37) % 1;
        final a = Offset(cx + ((i % 5) - 2) * w * .2 * (1 + t), top + (bottom - top) * t);
        limb(a, a + Offset(0, (bottom - top) * .08), max(1, w * .06), Colors.white70);
      }
      oval(Offset(cx, bottom), w * 3, w * .6, Colors.white38);
    }

    poly([Offset(0, hz), Offset(0, hz * .62), Offset(s.width * .22, hz * .45), Offset(s.width * .55, hz)], tint(0xFF4E8F7A));
    poly([Offset(s.width * .4, hz), Offset(s.width * .8, hz * .55), Offset(s.width, hz * .7), Offset(s.width, hz)], tint(0xFF3D7A68));
    fall(s.width * .2, hz * .52, hz, s.width * .04);

    for (var i = 0; i < 5 && n < .5; i++) {
      final b = Offset((g.clock * 40 + i * 37) % (s.width + 60) - 30, hz * .25 + (i % 3) * 18);
      final flap = sin(g.clock * 8 + i) * 5;
      limb(b, b + Offset(-9, -flap), 2, ink);
      limb(b, b + Offset(9, -flap), 2, ink);
    }

    // ground and path
    canvas.drawRect(Rect.fromLTRB(0, hz, s.width, s.height), fill(tint(0xFF2E8B45)));
    for (var i = 15; i >= 0; i--) {
      final a = i * 6 - g.dist % 6, odd = (i + g.dist ~/ 6).isOdd;
      poly([p(-1.6, 0, a), p(1.6, 0, a), p(1.6, 0, a + 6), p(-1.6, 0, a + 6)], tint(odd ? 0xFFC99A62 : 0xFFBA8A55));
    }
    for (final lx in [-.5, .5]) {
      limb(p(lx, 0, -3), p(lx, 0, 60), 2, Colors.white24);
    }

    // forest and side waterfalls, far to near
    for (var i = 13; i >= 0; i--) {
      final z = i * 7 - g.dist % 7, id = i + g.dist ~/ 7;
      for (final side in [-1, 1]) {
        final base = p(side * (2.5 + (id % 3) * .4), 0, z), u = unit * k(z);
        if (id % 9 == (side < 0 ? 2 : 6)) {
          poly([base + Offset(-u, 0), base + Offset(-u * .7, -u * 3), base + Offset(u * .7, -u * 3.2), base + Offset(u, 0)], tint(0xFF6B7B6E));
          fall(base.dx, base.dy - u * 3, base.dy, u * .5);
          continue;
        }
        limb(base, base + Offset(0, -u), u * .22, tint(0xFF6B4226));
        for (var t = 0; t < 3; t++) {
          final y = base.dy - u * (.7 + t * .6), w = u * (1.1 - t * .25);
          poly([Offset(base.dx - w, y), Offset(base.dx, y - u * 1.1), Offset(base.dx + w, y)], tint([0xFF146B3A, 0xFF1F8A4C, 0xFF35A862][t]));
        }
      }
    }

    // original hero: hooded jungle runner with a scarf and backpack
    void hero() {
      final low = g.slide > 0, y = g.height;
      Offset q(double dx, double dy) => p(g.x + dx, y + dy * (low ? .55 : 1), 0);
      oval(p(g.x, 0, 0), unit * 1.0, unit * .2, Colors.black45);
      // wheels
      for (final d in [-1, 1]) {
        limb(q(d * .38, .12), q(d * .38, .3), unit * .18, const Color(0xFF15151A));
      }
      // nitro flames
      if (g.nitro > 0) {
        final f = .25 + sin(g.clock * 40) * .08;
        for (final d in [-1, 1]) {
          poly([q(d * .26, .26), q(d * .12, .26), q(d * .19, -f)], sun);
        }
      }
      // body, roof, rear window
      poly([q(-.45, .2), q(.45, .2), q(.43, .6), q(.3, .72), q(-.3, .72), q(-.43, .6)], tint(0xFFE5303A));
      poly([q(-.33, .7), q(.33, .7), q(.22, 1.08), q(-.22, 1.08)], tint(0xFFB81D2B));
      poly([q(-.27, .74), q(.27, .74), q(.18, 1.0), q(-.18, 1.0)], tint(0xFF9ADCF5));
      // spoiler, tail lights, number plate
      limb(q(-.44, .76), q(.44, .76), unit * .07, tint(0xFF20222B));
      for (final d in [-1, 1]) {
        limb(q(d * .36, .48), q(d * .24, .48), unit * .08, const Color(0xFFFFE066));
      }
      limb(q(-.09, .34), q(.09, .34), unit * .1, Colors.white);
    }

    var drawn = false;
    for (final o in g.items.toList()..sort((a, b) => b.z.compareTo(a.z))) {
      if (!drawn && o.z < 0) {
        hero();
        drawn = true;
      }
      final x = o.lane.toDouble(), u = unit * k(o.z);
      if (o.type == 0) {
        limb(p(x - .3, .25, o.z), p(x + .3, .25, o.z), u * .45, tint(0xFF8B5A2B));
        oval(p(x + .38, .25, o.z), u * .28, u * .4, tint(0xFFE0B27A));
      } else if (o.type == 1) {
        limb(p(x - .42, 0, o.z), p(x - .42, 1.4, o.z), u * .1, tint(0xFF6B4226));
        limb(p(x + .42, 0, o.z), p(x + .42, 1.4, o.z), u * .1, tint(0xFF6B4226));
        limb(p(x - .35, 1.2, o.z), p(x + .35, 1.2, o.z), u * .7, tint(0xFF1F8A4C));
      } else if (o.type == 2) {
        poly([p(x - .45, 0, o.z), p(x - .35, 1.1, o.z), p(x, 1.6, o.z), p(x + .4, 1, o.z), p(x + .45, 0, o.z)], tint(0xFF7D8590));
        poly([p(x - .35, 1.1, o.z), p(x, 1.6, o.z), p(x, .6, o.z)], tint(0xFFA8B0BB));
      } else if (o.type > 3) {
        final c = p(x, .7, o.z);
        oval(c, u * .6, u * .6, const [Color(0xFFE5484D), Color(0xFF2F80ED), Color(0xFF9B51E0)][o.type - 4]);
        final t = TextPainter(
            text: TextSpan(
                text: const ['M', 'S', '2x'][o.type - 4],
                style: TextStyle(fontSize: u * .3, fontWeight: FontWeight.bold, color: Colors.white)),
            textDirection: TextDirection.ltr)
          ..layout();
        t.paint(canvas, c - Offset(t.width / 2, t.height / 2));
      } else {
        final spin = (cos(g.clock * 6 + o.z * .1)).abs() * .7 + .3;
        oval(p(x, .5, o.z), u * .32 * spin, u * .32, sun);
        oval(p(x, .5, o.z), u * .14 * spin, u * .18, const Color(0xFFFFE9A8));
      }
    }
    if (!drawn) hero();

    if (g.shield > 0) oval(p(g.x, .8, 0), unit * 1.1, unit * 1.8, const Color(0x552F80ED));
    if (g.clock % 45 > 30) {
      for (var i = 0; i < 90; i++) {
        final a = Offset((i * 83.0) % s.width, (i * 131 + g.clock * 700) % s.height);
        limb(a, a + const Offset(-4, 16), 1.5, Colors.white38);
      }
    }

    // fireflies at night
    for (var i = 0; i < 20 && n > .5; i++) {
      final a = Offset((i * 131 + sin(g.clock + i) * 30) % s.width, hz + (i * 71) % (s.height - hz));
      oval(a, 9, 9, sun.withAlpha(50));
      oval(a, 3, 3, sun);
    }
  }

  @override
  bool shouldRepaint(World old) => true;
}