/// What the graphics chip does for each corner and each pixel. Compiled at the start, as `swift build` does not compile Metal files.
enum LanternShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    // The same as LanternRenderer.Scene.
    struct Scene {
        float4x4 camera;
        float2 slope;          // from the middle of the screen to its corner, one unit away
        float2 sway;           // where the eye is
        float time, flame, turn;
        float pixels;          // on the screen, for one unit at a distance of one
    };

    // The same as LanternRenderer.Print.
    struct Print {
        float4 place;          // its middle, and how far it leans
        float2 size;
        float change;          // from 0 to 1 while one photo turns into another
        float comes;           // 1 for the photo that comes, 0 for the one that goes, and -1 where there is none and sparks rise from the flame
        float light, seed;
    };

    // The same as LanternRenderer.Panel.
    struct Panel { float angle, y, width, height, shown, seed; };

    constant float radius = 9;
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);

    float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

    float hash3(float3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }

    float noise(float3 x) {
        float3 i = floor(x), f = fract(x);
        f = f * f * (3 - 2 * f);
        return mix(mix(mix(hash3(i), hash3(i + float3(1, 0, 0)), f.x), mix(hash3(i + float3(0, 1, 0)), hash3(i + float3(1, 1, 0)), f.x), f.y),
                   mix(mix(hash3(i + float3(0, 0, 1)), hash3(i + float3(1, 0, 1)), f.x), mix(hash3(i + float3(0, 1, 1)), hash3(i + float3(1, 1, 1)), f.x), f.y), f.z);
    }

    // A flow without sources, so that the sparks swirl and do not gather in clumps.
    float3 flow(float3 p) {
        const float e = 0.1;
        float3 dx = float3(e, 0, 0), dy = float3(0, e, 0), dz = float3(0, 0, e), q = p + 31.4, r = p - 17.7;
        float x = (noise(r + dy) - noise(r - dy)) - (noise(q + dz) - noise(q - dz));
        float y = (noise(p + dz) - noise(p - dz)) - (noise(r + dx) - noise(r - dx));
        float z = (noise(q + dx) - noise(q - dx)) - (noise(p + dy) - noise(p - dy));
        return float3(x, y, z) / (2 * e);
    }

    // Dull and warm like something half forgotten, or as it was.
    float3 graded(float3 color, float vivid) {
        float gray = dot(color, float3(0.2126, 0.7152, 0.0722));
        float3 faded = mix(float3(gray), color, 0.45) * float3(1.05, 0.86, 0.66) * 0.8 + float3(0.02, 0.012, 0.006);
        return mix(faded, color, vivid);
    }

    // When each part of the photo leaves and arrives: in drifts, and not all at once.
    float leaving(float2 uv, float seed) { return 0.02 + 0.30 * clamp(noise(float3(uv * 3.5, seed + 1.7)) * 0.7 + noise(float3(uv * 11, seed + 5)) * 0.15 + uv.x * 0.25, 0.0, 1.0); }
    float arriving(float2 uv, float seed) { return 0.66 + 0.30 * clamp(noise(float3(uv * 3.5, seed + 8.3)) * 0.7 + noise(float3(uv * 11, seed + 2)) * 0.15 + (1 - uv.x) * 0.25, 0.0, 1.0); }

    // ---- The paper of the lantern

    struct Full { float4 position [[position]]; float2 uv; };

    vertex Full full(uint id [[vertex_id]]) {
        float2 uv = float2((id << 1) & 2, id & 2);
        return { float4(uv * 2 - 1, 0, 1), float2(uv.x, 1 - uv.y) };
    }

    // How much of the flame reaches a part of the wall.
    float glow(float2 screen, constant Scene& s) {
        float2 p = screen * s.slope / s.slope.y;
        float2 middle = float2(0.12 * sin(s.time * 0.13), -0.25 + 0.05 * sin(s.time * 0.21));
        float d = length((p - middle) * float2(0.62, 0.85));
        return s.flame * (exp(-d * d * 1.5) + 0.10 * exp(-d * 1.2));
    }

    fragment float4 paper(Full in [[stage_in]], constant Scene& s [[buffer(0)]]) {
        float2 screen = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2);
        float3 ray = normalize(float3(screen * s.slope, -1));
        // Where the line of sight meets the wall around the viewer.
        float flat = length(ray.xz), y = s.sway.y + ray.y / flat * radius, angle = atan2(ray.x, -ray.z) - s.turn;
        float2 sheet = float2(angle * radius, y);
        // Cloudy as handmade paper is, with single long fibers across it in all directions.
        float cloud = noise(float3(sheet * 0.9, 3)) * 0.6 + noise(float3(sheet * 2.7, 9)) * 0.4, fibers = 0;
        for (int i = 0; i < 3; i++) {
            float a = 0.5 + i * 1.1;
            float2 along = float2(sheet.x * cos(a) + sheet.y * sin(a), sheet.y * cos(a) - sheet.x * sin(a));
            float bend = noise(float3(along * float2(0.5, 0.8), i * 7)) * 1.6;
            fibers += smoothstep(0.035, 0.0, abs(noise(float3(along.x * 0.5, (along.y + bend) * 2.4, i * 13 + 1)) - 0.5)) * noise(float3(along * 1.3, i + 20));
        }
        // A thin wooden frame every 60 degrees, its edges lost in the light.
        float post = abs(fract(angle / (M_PI_F / 3)) - 0.5) * (M_PI_F / 3) * radius;
        float wood = 1 - smoothstep(0.02, 0.09, M_PI_F / 6 * radius - post);
        float light = glow(screen, s) * 0.6;
        // Yellow where the flame is near, and red like embers where it fades.
        float3 color = float3(1.0, 0.50, 0.17) * pow(light, 1.3) * 0.54 + float3(0.30, 0.055, 0.008) * sqrt(light) * 0.16;
        color *= 0.80 + 0.34 * cloud - 0.07 * fibers;
        return float4(color * (1 - 0.8 * wood) + float3(0.003, 0.0018, 0.003), 1);
    }

    // ---- The photos on it

    struct OnWall { float4 position [[position]]; float2 uv; float2 screen; };

    vertex OnWall onWall(uint id [[vertex_id]], constant Scene& s [[buffer(0)]], constant Panel& p [[buffer(1)]]) {
        float2 uv = float2((id / 2) / 16.0, id % 2);
        float angle = p.angle + (uv.x - 0.5) * p.width;
        float3 place = float3(sin(angle) * radius, p.y + (0.5 - uv.y) * p.height, -cos(angle) * radius);
        float4 position = s.camera * float4(place, 1);
        return { position, uv, position.xy / position.w };
    }

    fragment float4 wall(OnWall in [[stage_in]], constant Scene& s [[buffer(0)]], constant Panel& p [[buffer(1)]], texture2d<float> photo [[texture(0)]]) {
        // Out of focus, as the eye rests on the photo in front.
        float3 color = 0;
        for (int i = 0; i < 12; i++) {
            float a = i * 2.39996, r = sqrt((i + 0.5) / 12) * 0.016;
            color += photo.sample(smooth, in.uv + float2(cos(a) * p.height / (p.width * radius), sin(a)) * r, level(1.0)).rgb;
        }
        color /= 12;
        float2 edge = min(in.uv, 1 - in.uv) * float2(p.width * radius, p.height);
        float ragged = noise(float3(in.uv * 7, p.seed)) * 0.22;
        float alpha = smoothstep(0.02, 0.5, edge.x - ragged) * smoothstep(0.02, 0.5, edge.y - ragged) * p.shown;
        float gray = dot(color, float3(0.2126, 0.7152, 0.0722));
        float light = glow(in.screen, s);
        // The flame shines through the picture, so its dark parts stay paper colored and not black.
        float3 lit = mix(float3(gray), color, 0.6) * float3(1.3, 0.86, 0.52) * (0.06 + 1.25 * light) + float3(0.10, 0.04, 0.010) * light;
        alpha *= 0.65;
        return float4(lit * 0.55 * alpha, alpha);
    }

    // ---- The photos before it

    struct OnPrint { float4 position [[position]]; float2 uv; float2 size; };

    float2 leaned(float2 corner, float lean) {
        float c = cos(lean), n = sin(lean);
        return float2(corner.x * c - corner.y * n, corner.x * n + corner.y * c);
    }

    vertex OnPrint onPrint(uint id [[vertex_id]], constant Scene& s [[buffer(0)]], constant Print& p [[buffer(1)]]) {
        float2 uv = float2(id % 2, id / 2), corner = leaned(float2(uv.x - 0.5, 0.5 - uv.y) * p.size, p.place.w);
        return { s.camera * float4(p.place.xy + corner, p.place.z, 1), uv, p.size };
    }

    fragment float4 print(OnPrint in [[stage_in]], constant Print& p [[buffer(1)]], texture2d<float> photo [[texture(0)]]) {
        float since = p.change - (p.comes > 0 ? arriving(in.uv, p.seed) : leaving(in.uv, p.seed));
        float alpha = p.comes > 0 ? smoothstep(-0.11, 0.0, since) : 1 - smoothstep(0.0, 0.13, since);
        // The parts about to leave, or just arrived, still glow.
        float ember = p.comes > 0 ? smoothstep(0.14, 0.0, since) : smoothstep(-0.08, 0.06, since);
        if (p.change >= 1) { alpha = 1; ember = 0; }
        float2 edge = min(in.uv, 1 - in.uv) * in.size;
        alpha *= smoothstep(0.0, 0.03, edge.x) * smoothstep(0.0, 0.03, edge.y);
        float vivid = p.comes > 0 ? smoothstep(0.8, 1.0, p.change) : 1 - smoothstep(0.0, 0.25, p.change);
        float3 color = graded(photo.sample(smooth, in.uv).rgb, vivid) * p.light;
        color = mix(color, color * 0.5 + float3(0.62, 0.34, 0.13) * p.light, ember * 0.7);
        return float4(color * alpha, alpha);
    }

    // ---- The sparks between two photos

    struct Spark { float4 position [[position]]; float size [[point_size]]; float4 color; float soft; };

    vertex Spark spark(uint id [[vertex_id]], constant Scene& s [[buffer(0)]], constant Print& a [[buffer(1)]], constant Print& b [[buffer(2)]], constant uint2& grid [[buffer(3)]],
                       texture2d<float> before [[texture(0)]], texture2d<float> after [[texture(1)]]) {
        Spark out;
        out.position = float4(0, 0, -2, 1);
        out.size = 0; out.color = 0; out.soft = 0;
        float2 cell = float2(id % grid.x, id / grid.x), uv = (cell + 0.5) / float2(grid);
        float h = hash(cell + 0.37), k = hash(cell.yx + 7.91);
        float from = a.comes >= 0 ? leaving(uv, a.seed) + 0.02 * h : 0.30 * h, to = arriving(uv, b.seed) - 0.02 * k;
        float way = (b.change - from) / (to - from);
        if (way <= 0 || way >= 1) return out;
        float e = way * way * way * (way * (way * 6 - 15) + 10), lift = sin(M_PI_F * way);
        lift *= lift;

        float2 corner = (uv - 0.5) * float2(1, -1);
        float3 end = b.place.xyz + float3(leaned(corner * b.size, b.place.w), 0), start;
        if (a.comes >= 0) {
            start = a.place.xyz + float3(leaned(corner * a.size, a.place.w), 0);
        } else {
            // Out of the flame below.
            float turn = h * 2 * M_PI_F;
            start = float3(cos(turn) * 0.12 * k, -2.1 + 0.25 * k, -5 + sin(turn) * 0.12 * k);
        }
        float3 place = mix(start, end, e);
        float3 drift = flow(float3(place.xy * 0.55, s.time * 0.05 + b.seed)) + 0.45 * flow(float3(place.xy * 1.7 + 9, s.time * 0.08 + h * 0.3));
        place += drift * lift * float3(0.75, 0.6, 0.5);
        place.y += lift * (0.15 + 0.25 * k);
        // Some of them close past the eye.
        place.z += lift * h * h * 1.3;

        out.position = s.camera * float4(place, 1);
        float2 step = mix(a.comes >= 0 ? a.size : b.size, b.size, e) / float2(grid);
        float whole = max(step.x, step.y) * 1.6;
        out.size = max(1.5, mix(whole, 0.0085 + 0.012 * pow(k, 12), lift) * s.pixels / out.position.w);

        float3 old = graded(before.sample(smooth, uv, level(1)).rgb, 0.3), young = graded(after.sample(smooth, uv, level(1)).rgb, 0.3);
        float3 color = a.comes >= 0 ? mix(old, young, smoothstep(0.35, 0.65, way)) : mix(float3(1.6, 0.6, 0.14), young, smoothstep(0.45, 0.95, way));
        float twinkle = 0.75 + 0.5 * sin(s.time * (2 + 5 * k) + h * 40);
        color = mix(color, (color * 1.5 + float3(0.16, 0.065, 0.016)) * twinkle, lift);
        color += pow(k, 24) * lift * float3(3.0, 1.5, 0.5);
        // In flight they add their light, at rest they cover.
        float cover = 1 - 0.8 * lift;
        // The photo below is still there at first, and already there at the end, so the sparks come out of its light and sink into it.
        float there = smoothstep(0.0, 0.16, way) * smoothstep(1.0, 0.90, way);
        out.color = float4(color * mix(1.0, 0.45, lift) * b.light, cover) * there;
        out.soft = lift;
        return out;
    }

    fragment float4 sparkle(Spark in [[stage_in]], float2 p [[point_coord]]) {
        float d = length(p - 0.5) * 2, round = smoothstep(1.0, 0.1, d);
        return in.color * mix(1.0, round, smoothstep(0.0, 0.03, in.soft));
    }

    // ---- Dust in the light

    vertex Spark dust(uint id [[vertex_id]], constant Scene& s [[buffer(0)]]) {
        float h = hash(float2(id, 3.1)), k = hash(float2(id, 8.7)), m = hash(float2(id, 15.3));
        float3 place = float3((h - 0.5) * 9, fract(k + s.time * (0.004 + 0.008 * m)) * 6 - 3, -2.2 - 5 * m);
        place += 0.35 * float3(sin(s.time * 0.17 + h * 50), sin(s.time * 0.11 + k * 50), 0);
        Spark out;
        out.position = s.camera * float4(place, 1);
        out.size = clamp((0.008 + 0.02 * k * k) * s.pixels / out.position.w, 1.5, 24.0);
        float light = glow(out.position.xy / out.position.w, s) * (0.5 + 0.5 * sin(s.time * (0.4 + m) + h * 30));
        out.color = float4(float3(0.75, 0.36, 0.11) * light * 0.5, 0);
        out.soft = 1;
        return out;
    }

    // ---- The light that spreads, and the finished picture

    fragment float4 bright(Full in [[stage_in]], texture2d<float> scene [[texture(0)]]) {
        float3 color = scene.sample(smooth, in.uv).rgb;
        // A photo at rest stays below this, so that it is never hazy.
        return float4(max(0, color - 1.02) + color * 0.02, 1);
    }

    fragment float4 finish(Full in [[stage_in]], constant Scene& s [[buffer(0)]], texture2d<float> scene [[texture(0)]], texture2d<float> light [[texture(1)]]) {
        float3 color = scene.sample(smooth, in.uv).rgb + light.sample(smooth, in.uv).rgb * 1.1;
        // Only what is brighter than white bends, so that the colors of the photo stay as they are.
        color = mix(color, 1 - 0.15 * exp(-(color - 0.85) / 0.15), step(0.85, color));
        // Fine grain hides the steps between dark tones.
        color += (hash(in.position.xy + fract(s.time) * 61) - 0.5) * 0.004 * (0.3 + sqrt(max(color, 0)));
        return float4(max(color, 0), 1);
    }
    """
}
