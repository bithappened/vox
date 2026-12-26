// swift-format-ignore-file

// MARK: - Growing the hair
//
// Metal source, after a figure's shape and groom. It runs once, before the figure is drawn
// for the first time.
//
// Every hair starts at a chance place on the skin. It grows step by step: it follows the
// direction in which the coat is combed there, hangs down under its own weight and stays
// outside of the body. Neighboring hairs are then drawn toward one of them, more so at
// their tips. That makes locks, and locks are what tells fur from grass.

enum FurGrowth {
  static let source = """
  // Mirrors FurRenderer.Batch.
  struct Batch { uint firstPoint; uint points; uint isLong; uint strands; };

  // One hair. Its points are in a list of their own.
  struct Strand {
    packed_float3 normal; float occlusion;
    packed_float3 root;   float width;
    packed_float3 tip;    float flex;
    packed_float2 weight; uint bones; float chance;
  };

  // Two bones move each hair. Returns them, and how much of the second one counts at `p`.
  static uint bonesOf(int part, float3 p, float side) {
    int right = side > 0.0 ? 1 : 0;
    // From the shoulder to the wrist, and from the wrist down.
    if (part == legPart && hasShoulders) {
      return p.y >= wristHeight ? uint(bodyBone | (armBone + right) << 8) : uint((armBone + right) | (pawBone + right) << 8);
    }
    switch (part) {
      case bodyPart: return uint(bodyBone | bodyBone << 8);
      case jawPart: return uint(jawBone | jawBone << 8);
      case earPart: return uint(headBone | (earBone + right) << 8);
      case legPart: return uint(bodyBone | (pawBone + right) << 8);
      case hindPart: return uint(groundBone | bodyBone << 8);
      case tailPart: return uint(bodyBone | tailBone << 8);
      case lidPart: return uint((lidBone + right) | (lidBone + right) << 8);
      case underPart: return uint((underBone + right) | (underBone + right) << 8);
      default: return uint(headBone | headBone << 8);
    }
  }

  // Every part can be seen whole from its center, so a direction names a place on it.
  // The feet have a center of their own.
  static float3 land(int part, float3 direction) {
    float3 center = partCenter(part), ray = normalize(direction * partStretch(part));
    float t = 1.0;
    for (int i = 0; i < 60; i++) {
      float d = partShape(part, center + ray * t);
      t -= d * 0.92;
      if (d < 0.0002 || t < 0.001) break;
    }
    return center + ray * max(t, 0.001);
  }

  // ---- Growing ------------------------------------------------------------

  constant uint mostPoints = 12;

  static void grow(thread float3 *at, uint count, int part, float3 p, float3 n, float along, Style s, float phase) {
    if (part == earPart) n = normalize(float3(max(n.x, 0.2), 0.0, n.z));
    float3 lies = part == tailPart ? normalize(tailLine(min(along + 0.02, 1.0)) - tailLine(along - 0.02)) : combed(part, p, n);
    float3 direction = normalize(lies * cos(s.lift) + n * sin(s.lift));
    float stride = s.length / float(count - 1);
    float3 here = p - n * 0.006, up = n;
    at[0] = here;
    for (uint j = 1; j < count; j++) {
      float t = float(j) / float(count - 1);
      here += direction * stride;
      if (part != tailPart) {
        float need = 0.010 + 0.25 * s.lift * s.length * t * (part == earPart ? 0.0 : 1.0), d = partShape(part, here);
        up = partNormal(part, here, 0.004);
        if (d < need) here += up * (need - d) * 0.8;
        lies = combed(part, here, up);
      }
      if (part == headPart) {
        // At the side of the head the coat falls over the roots of the ears.
        float3 q = mirrored(here);
        float d = earShape(q) - 0.045 * t;
        if (d < 0.0 && coversEars) here -= partNormal(earPart, q, 0.004) * float3(here.x < 0.0 ? -1.0 : 1.0, 1.0, 1.0) * d;
      }
      if (part == earPart) {
        // The ears hang over the cheeks and the shoulders.
        float d = headShape(here) - 0.060;
        if (d < 0.0) here -= partNormal(headPart, here, 0.004) * d;
        d = bodyShape(here) - 0.09;
        if (d < 0.0) here -= partNormal(bodyPart, here, 0.004) * d * 0.7;
      }
      if (here.y < 0.012) here.y = 0.012;
      at[j] = here;
      direction = normalize(direction + (lies * 0.55 + float3(0.0, -s.weight, 0.0)) * 5.0 / float(count - 1) * 0.5);
    }
    // Waves, the same in a whole lock.
    float3 before = at[0];
    for (uint j = 1; j < count; j++) {
      float t = float(j) / float(count - 1);
      float3 next = at[min(j + 1, count - 1)], line = normalize(next - before);
      before = at[j];
      float3 side = cross(line, n);
      side /= max(length(side), 1e-3);
      float turn = phase + t * s.waves * 6.2831853;
      at[j] += (side * sin(turn) + cross(side, line) * cos(turn) * 0.6) * s.curl * slope(0.0, 0.5, t);
    }
  }

  // The middle of the lock that a place belongs to.
  static float3 lockAt(float3 p, float size, thread float &name) {
    float3 q = p / size, best = q;
    int3 cell = int3(floor(q));
    float nearest = 1e3;
    for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      int3 c = cell + int3(x, y, z);
      float3 place = float3(c) + cellPoint(c);
      float d = distance_squared(place, q);
      if (d < nearest) { nearest = d; best = place; name = cellPoint(c + 17).y; }
    }
    return best * size;
  }

  static float openness(int part, float3 p, float3 n) {
    float open = 1.0;
    for (int i = 0; i < 4; i++) {
      float h = 0.05 * pow(1.9, float(i));
      open *= 1.0 - 0.42 * saturate((h * 0.85 - wholeShape(p + n * h)) / h);
    }
    // The floor.
    return open * mix(0.55, 1.0, slope(0.0, 0.35, p.y + 0.12 * n.y));
  }

  // Where a hair's tip counts as being when it is given to the bones. It has to stay with
  // the two bones that its root belongs to.
  static float3 tipOf(int part, float3 root, float3 tip) {
    if (part == legPart && hasShoulders && root.y >= wristHeight) tip.y = max(tip.y, wristHeight);
    return tip;
  }

  kernel void growFur(device Strand *strands [[buffer(0)]], device packed_float3 *points [[buffer(1)]],
                      constant Batch &batch [[buffer(2)]], constant uint &start [[buffer(6)]],
                      uint place [[thread_position_in_grid]]) {
    uint id = start + place;
    Dice dice = { scramble(id * 2 + batch.isLong + 11) };
    bool isLong = batch.isLong != 0;
    // Which part a hair belongs to follows from its number, spread so evenly that the
    // first half of all hairs is a thinner coat, not half a dog.
    float pick = fract((float(id % 65536) + 0.5) * 0.61803399 + float(id / 65536) * 0.37), side = dice.roll() < 0.5 ? -1.0 : 1.0;
    int part;
    if (isLong) part = pick < 0.62 ? earPart : pick < 0.978 ? tailPart : headPart;
    else part = pick < 0.40 ? headPart : pick < 0.435 ? jawPart : pick < 0.735 ? bodyPart : pick < 0.845 ? legPart
         : pick < 0.885 ? footPart : pick < 0.945 ? hindPart : pick < 0.97 ? hindFootPart : pick < 0.985 ? lidPart : underPart;

    // Of a few places that chance offers, take one with the odds of its size and density.
    float3 p = float3(0.0), n = float3(0.0, 1.0, 0.0);
    float total = 0.0, along = 0.0;
    if (part == tailPart) {
      along = dice.roll();
      float a = dice.roll() * 6.2831853;
      float3 line = normalize(tailLine(along + 0.01) - tailLine(along - 0.01));
      float3 u = normalize(cross(line, float3(0.0, 1.0, 0.0))), v = cross(u, line);
      n = u * cos(a) + v * sin(a);
      p = tailLine(along) + n * mix(0.065, 0.035, along);
      n = normalize(mix(n, line, slope(0.72, 1.0, along) * 0.8));
    } else for (int i = 0; i < (isLong && part == headPart ? 64 : 8); i++) {
      float3 d = dice.direction();
      if (part == lidPart) d.y = abs(d.y);
      if (part == underPart) d.y = -abs(d.y);
      float3 a = normalize(cross(d, abs(d.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0))), b = cross(d, a);
      float3 at = land(part, d);
      float size = length(cross(land(part, d + a * 0.02) - at, land(part, d + b * 0.02) - at));
      float3 out = partNormal(part, at, 0.004);
      float odds = abs(partShape(part, at)) > 0.003 ? 0.0 : size * density(part, at, out, isLong);
      total += odds;
      if (dice.roll() * total < odds) { p = at; n = out; }
    }
    bool isBare = part != tailPart && total <= 0.0;
    if (part == footPart) part = legPart;
    if (part == hindFootPart) part = hindPart;
    if (part == lidPart || part == underPart) p = eyeAt + normalize(p - eyeAt) * eyeSize * 1.05;

    Style s = styled(part, p, n, along, isLong);
    float lock = 0.5;
    float3 middle = lockAt(p, s.lockSize, lock), middleNormal = n;
    if (part != tailPart) {
      for (int i = 0; i < 3; i++) middle -= partNormal(part, middle, 0.004) * partShape(part, middle);
      middleNormal = partNormal(part, middle, 0.004);
      // In a fold the way back to the skin can lead somewhere else.
      if (distance(middle, p) > 1.3 * s.lockSize) { middle = p; middleNormal = n; }
    } else {
      middle = p + (middle - p) * 0.6;
    }
    Style own = s;
    // Cut by hand: no two hairs are equally long.
    own.length *= ownLength(part, dice.roll());
    own.lift += looseness * dice.spread();
    own.curl *= 0.7 + 0.6 * dice.roll();
    bool isStray = dice.roll() < (part == tailPart ? 0.03 : 0.025) * strays && part != earPart;
    if (part == headPart && (isLong || isFace(p))) isStray = false;
    if (isStray) { own.lift += 0.35; own.curl *= 2.2; own.length *= 1.12; own.width *= 0.7; }

    float3 hair[mostPoints], guide[mostPoints];
    float phase = lock * 25.0;
    grow(hair, batch.points, part, p, n, along, own, phase + 0.7 * dice.spread());
    Style lead = s;
    lead.length *= 0.90 + 0.25 * fract(lock * 5.1);
    lead.lift += 0.22 * (fract(lock * 9.7) - 0.5);
    grow(guide, batch.points, part, middle, middleNormal, along, lead, phase);
    float hold = isStray ? 0.1 : s.lock * (0.7 + 0.5 * dice.roll());

    float mirror = part == headPart || part == jawPart || part == bodyPart || part == tailPart ? 1.0 : side;
    float3 flip = float3(mirror, 1.0, 1.0);
    for (uint j = 0; j < batch.points; j++) {
      float t = float(j) / float(batch.points - 1);
      float3 at = mix(hair[j], guide[j], saturate(hold * pow(t, 1.4)));
      points[batch.firstPoint + id * batch.points + j] = packed_float3(at * flip);
    }

    // The colors know left from right, so her sides differ a little, as on every dog.
    Coat c = coat(part, p * flip, lock, dice);
    if (isLong && part == headPart) c = moustache(lock, dice);
    Strand hairOut;
    float open = openness(part, p, n);
    // Hairs at the side of a lock face sideways, so that every lock looks round.
    float bulge = bulgeOf(part);
    if (part == earPart || part == tailPart) middle += (p - middle) * float3(0.0, 1.0, 0.0);
    n = normalize(n + bulge * (p - middle) / s.lockSize);
    hairOut.normal = packed_float3(n * flip);
    // Ears move away from the head they lie against while growing, and light gets behind them.
    hairOut.occlusion = part == earPart ? mix(0.75, 1.0, open) : open;
    hairOut.root = packed_float3(c.root);
    hairOut.tip = packed_float3(c.tip);
    hairOut.width = isBare ? 0.0 : own.width * (0.75 + 0.5 * dice.roll());
    hairOut.flex = s.flex;
    hairOut.weight = packed_float2(weightOf(part, p, along), weightOf(part, tipOf(part, p, hair[batch.points - 1]), min(along + 0.2, 1.0)));
    hairOut.bones = bonesOf(part, p, side);
    hairOut.chance = dice.roll();
    strands[id] = hairOut;
  }

  // ---- Skin ---------------------------------------------------------------

  // Mirrors FurRenderer.Mold.
  struct Mold { uint columns; uint rows; uint parts; };
  struct Skin {
    packed_float3 at;     float occlusion;
    packed_float3 normal; float weight;
    packed_float3 color;  uint bones;
    uint part; uint side; float2 grid;
  };

  // The parts below the hair and the ones without any, as grids of points.
  kernel void moldSkin(device Skin *skins [[buffer(0)]], constant Mold &mold [[buffer(1)]],
                       uint id [[thread_position_in_grid]]) {
    uint perPart = mold.columns * mold.rows, index = id / perPart, place = id % perPart;
    const int parts[22] = { bodyPart, headPart, jawPart, earPart, earPart, legPart, legPart, hindPart, hindPart,
                            footPart, footPart, hindFootPart, hindFootPart, lidPart, lidPart, underPart, underPart,
                            eyePart, eyePart, nosePart, mouthPart, tonguePart };
    float2 grid = float2(float(place % mold.columns) / float(mold.columns - 1), float(place / mold.columns) / float(mold.rows - 1));
    Skin skin;
    int part = parts[index];
    bool isPair = (part >= earPart && part < nosePart) || part >= footPart;
    float side = isPair && index % 2 == 1 ? -1.0 : 1.0;
    float a = grid.x * 6.2831853, b = grid.y * M_PI_F;
    float3 p, n;
    if (part == tonguePart) {
      p = float3(cos(a), sin(a), grid.y);
      n = float3(0.0, 1.0, 0.0);
    } else if (part == lidPart || part == underPart) {
      float up = part == lidPart ? 1.0 : -1.0;
      n = float3(sin(b * 0.5) * cos(a), up * cos(b * 0.5), sin(b * 0.5) * sin(a));
      p = eyeAt + n * eyeSize * 1.045;
    } else if (part == eyePart || part == nosePart) {
      p = land(part, float3(sin(b) * cos(a), sin(b) * sin(a), cos(b)));
      n = partNormal(part, p, 0.003);
    } else {
      p = land(part, float3(sin(b) * cos(a), cos(b), sin(b) * sin(a)));
      n = partNormal(part, p, 0.004);
    }
    if (part == footPart) part = legPart;
    if (part == hindFootPart) part = hindPart;
    float3 flip = float3(side, 1.0, 1.0);
    Dice dice = { 7 };
    skin.at = packed_float3(part == tonguePart ? p : p * flip);
    skin.normal = packed_float3(n * flip);
    skin.occlusion = part == tonguePart || part >= eyePart ? 1.0 : openness(part, p, n);
    skin.weight = weightOf(part, p, 0.0);
    skin.bones = bonesOf(part, p, side);
    skin.color = packed_float3(part >= eyePart ? float3(0.0) : coat(part, p * flip, 0.5, dice).root);
    skin.part = uint(part);
    skin.side = side > 0.0 ? 1 : 0;
    skin.grid = grid;
    skins[id] = skin;
  }

  """
}
