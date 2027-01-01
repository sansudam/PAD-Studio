#version 330 core
in vec2 v_texCoord; out vec4 fragColor;
uniform sampler2D u_currentTexture;
uniform float exposure; uniform float contrast; uniform float highlights; uniform float shadows;
uniform float whites; uniform float blacks;
uniform float temperature; uniform float tint; uniform float saturation; uniform float vibrance;
uniform vec2 lift; uniform float liftLuma; uniform vec2 gamma; uniform float gammaLuma;
uniform vec2 gain; uniform float gainLuma;
uniform sampler2D curveMaster; uniform sampler2D curveR; uniform sampler2D curveG; uniform sampler2D curveB;
uniform sampler2D look; uniform float lookAmount;
uniform sampler2D curveHueHue; uniform sampler2D curveHueSat; uniform sampler2D curveHueLum;
uniform float hslRedHue; uniform float hslRedSat; uniform float hslRedLum;
uniform float hslOrangeHue; uniform float hslOrangeSat; uniform float hslOrangeLum;
uniform float hslYellowHue; uniform float hslYellowSat; uniform float hslYellowLum;
uniform float hslGreenHue; uniform float hslGreenSat; uniform float hslGreenLum;
uniform float hslAquaHue; uniform float hslAquaSat; uniform float hslAquaLum;
uniform float hslBlueHue; uniform float hslBlueSat; uniform float hslBlueLum;
uniform float hslPurpleHue; uniform float hslPurpleSat; uniform float hslPurpleLum;
uniform float hslMagentaHue; uniform float hslMagentaSat; uniform float hslMagentaLum;
uniform float qualifierEnabled; uniform float qualifierShowMatte; uniform float qualifierInvert;
uniform float qualifierHue; uniform float qualifierHueWidth; uniform float qualifierHueSoft;
uniform float qualifierSatLow; uniform float qualifierSatHigh; uniform float qualifierSatSoft;
uniform float qualifierLumLow; uniform float qualifierLumHigh; uniform float qualifierLumSoft;
// Set by the runtime when a curve bakes to the identity, or when no look resolves.
uniform float curveMaster_identity; uniform float curveR_identity; uniform float curveG_identity;
uniform float curveB_identity; uniform float curveHueHue_identity; uniform float curveHueSat_identity;
uniform float curveHueLum_identity; uniform float look_identity;
uniform float cstEnabled; uniform float cstBypass;
uniform float cstInputSpace; uniform float cstInputGamma;
uniform float cstOutputSpace; uniform float cstOutputGamma;
uniform float cstToneMap; uniform float cstGamutMap; uniform float cstMaxNits;

float Y(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

vec3 srgbToLinear(vec3 c) {
    return mix(pow(max((c + 0.055) / 1.055, 0.0), vec3(2.4)), c / 12.92, lessThanEqual(c, vec3(0.04045)));
}

vec3 linearToSrgb(vec3 c) {
    return mix(1.055 * pow(max(c, 0.0), vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThanEqual(c, vec3(0.0031308)));
}

// Krystek's rational fit of the Planckian locus in CIE 1960 uv, as linear sRGB with Y = 1.
vec3 planckRGB(float T) {
    float u = (0.860117757 + 1.54118254e-4 * T + 1.28641212e-7 * T * T) / (1.0 + 8.42420235e-4 * T + 7.08145163e-7 * T * T);
    float v = (0.317398726 + 4.22806245e-5 * T + 4.20481691e-8 * T * T) / (1.0 - 2.89741816e-5 * T + 1.61456053e-7 * T * T);
    float den = 2.0 * u - 8.0 * v + 4.0;
    float x = 3.0 * u / den;
    float y = 2.0 * v / den;
    vec3 XYZ = vec3(x / y, 1.0, (1.0 - x - y) / y);
    return mat3(3.2406, -0.9689, 0.0557, -1.5372, 1.8758, -0.2040, -0.4986, 0.0415, 1.0570) * XYZ;
}

vec3 off(vec2 v) {
    vec3 yiq = vec3(0.0, 0.5957 * v.x, 0.5226 * v.y);
    return vec3(yiq.x + 0.956 * yiq.y + 0.619 * yiq.z,
                yiq.x - 0.272 * yiq.y - 0.647 * yiq.z,
                yiq.x - 1.106 * yiq.y + 1.703 * yiq.z);
}

float cv(sampler2D s, float x) {
    return texture(s, vec2((clamp(x, 0.0, 1.0) * 255.0 + 0.5) / 256.0, 0.5)).r;
}

float hueOf(vec3 c, float mx, float chroma) {
    float d = max(chroma, 1e-5);
    float h;
    if (c.r >= mx) h = (c.g - c.b) / d;
    else if (c.g >= mx) h = 2.0 + (c.b - c.r) / d;
    else h = 4.0 + (c.r - c.g) / d;
    return fract(h / 6.0);
}

// Rotates around the grey axis, so neutrals stay put; luma is then restored exactly.
vec3 hueRotate(vec3 c, float turns) {
    float a = turns * 6.2831853;
    const vec3 n = vec3(0.57735027);
    vec3 r = c * cos(a) + cross(n, c) * sin(a) + n * dot(n, c) * (1.0 - cos(a));
    return r + (Y(c) - Y(r));
}

// The bake rounds y = 0.5 to byte 128, so a flat hue curve reads back as 128/255, not 0.5.
float hueCv(sampler2D s, float identity, float x) {
    return identity > 0.5 ? 0.5 : cv(s, x) + 0.5 - 128.0 / 255.0;
}

vec3 hueGrade(vec3 c) {
    float mx = max(c.r, max(c.g, c.b));
    float chroma = mx - min(c.r, min(c.g, c.b));
    // Absolute chroma, not chroma / max: near-black noise has a high HSV saturation.
    float sw = smoothstep(0.0, 0.2, chroma);
    float h = hueOf(c, mx, chroma);

    const float centre[9] = float[9](0.0, 1.0 / 12.0, 1.0 / 6.0, 1.0 / 3.0, 0.5, 0.625, 0.75, 5.0 / 6.0, 1.0);
    float hueP[9] = float[9](hslRedHue, hslOrangeHue, hslYellowHue, hslGreenHue, hslAquaHue, hslBlueHue, hslPurpleHue, hslMagentaHue, hslRedHue);
    float satP[9] = float[9](hslRedSat, hslOrangeSat, hslYellowSat, hslGreenSat, hslAquaSat, hslBlueSat, hslPurpleSat, hslMagentaSat, hslRedSat);
    float lumP[9] = float[9](hslRedLum, hslOrangeLum, hslYellowLum, hslGreenLum, hslAquaLum, hslBlueLum, hslPurpleLum, hslMagentaLum, hslRedLum);
    float wHue = 0.0, wSat = 0.0, wLum = 0.0;
    for (int i = 0; i < 8; ++i) {
        if (h >= centre[i] && h < centre[i + 1]) {
            float t = smoothstep(centre[i], centre[i + 1], h);
            wHue = mix(hueP[i], hueP[i + 1], t);
            wSat = mix(satP[i], satP[i + 1], t);
            wLum = mix(lumP[i], lumP[i + 1], t);
        }
    }

    c = hueRotate(c, hueCv(curveHueHue, curveHueHue_identity, h) - 0.5 + wHue / 12.0);

    float satMul = mix(1.0, 2.0 * hueCv(curveHueSat, curveHueSat_identity, h) * max(1.0 + wSat, 0.0), sw);
    float yc = Y(c);
    c = yc + (c - yc) * satMul;
    c *= exp2(sw * ((hueCv(curveHueLum, curveHueLum_identity, h) - 0.5) * 2.0 + wLum * 0.6));
    return c;
}

float rampUp(float v, float edge, float soft) {
    return soft <= 1e-4 ? step(edge, v) : smoothstep(edge - soft, edge, v);
}

float rampDown(float v, float edge, float soft) {
    return soft <= 1e-4 ? step(v, edge) : 1.0 - smoothstep(edge, edge + soft, v);
}

// 1 inside the keyed hue / saturation / luma ranges, falling to 0 across each softness. The defaults
// span everything, so enabling the qualifier alone keys the whole picture.
float qualifierMatte(vec3 c) {
    float mx = max(c.r, max(c.g, c.b));
    float chroma = mx - min(c.r, min(c.g, c.b));
    float hueDeg = hueOf(c, mx, chroma) * 360.0;
    float d = abs(mod(hueDeg - qualifierHue + 180.0, 360.0) - 180.0);
    float m = rampDown(d, 0.5 * qualifierHueWidth, qualifierHueSoft);
    float sat = chroma / max(mx, 1e-5);
    m *= rampUp(sat, qualifierSatLow, qualifierSatSoft) * rampDown(sat, qualifierSatHigh, qualifierSatSoft);
    float yl = Y(c);
    m *= rampUp(yl, qualifierLumLow, qualifierLumSoft) * rampDown(yl, qualifierLumHigh, qualifierLumSoft);
    return qualifierInvert > 0.5 ? 1.0 - m : m;
}

vec3 lutSample(sampler2D t, vec3 c) {
    float bz = c.b * 32.0;
    float b0 = floor(bz);
    float b1 = min(b0 + 1.0, 32.0);
    float f = bz - b0;
    float v = (c.g * 32.0 + 0.5) / 33.0;
    float u0 = (b0 * 33.0 + c.r * 32.0 + 0.5) / 1089.0;
    float u1 = (b1 * 33.0 + c.r * 32.0 + 0.5) / 1089.0;
    return mix(texture(t, vec2(u0, v)).rgb, texture(t, vec2(u1, v)).rgb, f);
}

// Schlick's bias on each side of the pivot: slope k at the pivot and 1/k at black and white, and
// contrast -c is the exact inverse of +c. Above white it continues with the slope it ends on.
const float kPivot = 0.435;
float contrastCurve(float x, float k) {
    float s = k - 1.0;
    if (x < kPivot) {
        float t = x / kPivot;
        return kPivot * t / (s * (1.0 - t) + 1.0);
    }
    if (x <= 1.0) {
        float t = (1.0 - x) / (1.0 - kPivot);
        return 1.0 - (1.0 - kPivot) * t / (s * (1.0 - t) + 1.0);
    }
    return 1.0 + (x - 1.0) / k;
}

float hermite(float x, float x0, float x1, float y0, float y1, float m0, float m1) {
    float h = x1 - x0;
    float t = (x - x0) / h;
    float t2 = t * t, t3 = t2 * t;
    return (2.0 * t3 - 3.0 * t2 + 1.0) * y0 + (t3 - 2.0 * t2 + t) * h * m0
         + (3.0 * t2 - 2.0 * t3) * y1 + (t3 - t2) * h * m1;
}

// Black and the top stay pinned and 0.5 is the hinge. Shadows sets the slope at black, Highlights
// the slope at the top, each within [0.5, 2], which keeps both Hermite segments monotone. Pulling
// Highlights down also raises the top towards the brightest luma Exposure can produce, so
// overexposed values roll back under 1 rather than clipping.
float shadowsHighlights(float y, float top) {
    const float hinge = 0.5;
    if (y < hinge)
        return hermite(y, 0.0, hinge, 0.0, hinge, exp2(shadows), 1.0);
    float d = (1.0 - hinge) / (top - hinge);
    float m1 = d * d * exp2(-highlights);
    if (y <= top)
        return hermite(y, hinge, top, hinge, 1.0, 1.0, m1);
    return 1.0 + (y - top) * m1;
}

// GLSL ES 3.00 §8.2: pow(0.0, y) can be undefined (NaN) on mobile GPUs such as Adreno/Mali.
float cstPow(float x, float p) {
    return x <= 0.0 ? 0.0 : pow(max(x, 1e-7), p);
}

// ── Color Space Transform (CST) ──────────────────────────────────────────────
// Matrices computed to CIE XYZ (D65); DCI-P3 (D63) is Bradford-adapted to D65.
mat3 cstToXyz(int s) {
    // 0: Rec.709
    if (s == 0) return mat3(0.4123908, 0.2126390, 0.0193308, 0.3575843, 0.7151687, 0.1191948, 0.1804808, 0.0721923, 0.9505322);
    // 1: Rec.2020
    if (s == 1) return mat3(0.6369580, 0.2627002, 0.0000000, 0.1446169, 0.6779981, 0.0280727, 0.1688810, 0.0593017, 1.0609851);
    // 2: DCI-P3 (D63->D65)
    if (s == 2) return mat3(0.4592517, 0.2151505, 0.0002720, 0.2957918, 0.7091336, 0.0469395, 0.1954125, 0.0757159, 1.0418462);
    // 3: sRGB
    if (s == 3) return mat3(0.4123908, 0.2126390, 0.0193308, 0.3575843, 0.7151687, 0.1191948, 0.1804808, 0.0721923, 0.9505322);
    // 4: DaVinci Wide Gamut
    if (s == 4) return mat3(0.7006224, 0.2741185, -0.0989629, 0.1487748, 0.8736319, -0.1378953, 0.1010587, -0.1477504, 1.3259160);
    // 5: ARRI Wide Gamut 3
    if (s == 5) return mat3(0.6380076, 0.2919538, 0.0027983, 0.2147039, 0.8238410, -0.0670342, 0.0977445, -0.1157948, 1.1532937);
    // 6: Sony S-Gamut3.Cine
    if (s == 6) return mat3(0.5990839, 0.2150758, -0.0320658, 0.2489255, 0.8850685, -0.0276584, 0.1024465, -0.1001443, 1.1487820);
    // 7: Canon Cinema Gamut
    if (s == 7) return mat3(0.7160496, 0.2612614, -0.0096763, 0.1296835, 0.8696421, -0.2364816, 0.1047228, -0.1309035, 1.3352157);
    // 8: Blackmagic Wide Gamut Gen 4/5
    if (s == 8) return mat3(0.6065384, 0.2679929, -0.0294426, 0.2204127, 0.8327484, -0.0866124, 0.1235048, -0.1007413, 1.2051127);
    // 9: DJI D-Gamut (official DJI Cinema Color System whitepaper, D65)
    if (s == 9) return mat3(0.6481720, 0.2830047, -0.0182584, 0.1940581, 0.8131961, -0.0831678, 0.1082258, -0.0962007, 1.1904839);
    // 10: DJI D-Log M Gamut (measured fit to official DJI D-Log M LUTs, D65)
    if (s == 10) return mat3(0.4814696, 0.2212958, -0.0212351, 0.2487195, 0.7052059, -0.0691509, 0.2202669, 0.0734983, 1.1794438);
    // 11: Sony S-Gamut (official Sony whitepaper, D65: R 0.730/0.280, G 0.140/0.855, B 0.100/-0.050)
    if (s == 11) return mat3(0.7064827, 0.2709797, -0.0096778, 0.1288010, 0.7866064, 0.0046000, 0.1151722, -0.0575861, 1.0941356);
    // 12: Panasonic V-Gamut (official Panasonic whitepaper, D65: R 0.730/0.280, G 0.165/0.840, B 0.100/-0.030)
    if (s == 12) return mat3(0.6796445, 0.2606856, -0.0093102, 0.1522114, 0.7748945, -0.0046125, 0.1186000, -0.0355800, 1.1029804);
    return mat3(0.4123908, 0.2126390, 0.0193308, 0.3575843, 0.7151687, 0.1191948, 0.1804808, 0.0721923, 0.9505322);
}

mat3 cstFromXyz(int s) {
    // 0: Rec.709
    if (s == 0) return mat3(3.2409699, -0.9692436, 0.0556301, -1.5373832, 1.8759675, -0.2039770, -0.4986108, 0.0415551, 1.0569715);
    // 1: Rec.2020
    if (s == 1) return mat3(1.7166512, -0.6666844, 0.0176399, -0.3556708, 1.6164812, -0.0427706, -0.2533663, 0.0157685, 0.9421031);
    // 2: DCI-P3 (D63->D65)
    if (s == 2) return mat3(2.6902259, -0.8200822, 0.0362458, -1.0940019, 1.7504809, -0.0785808, -0.4250823, 0.0266020, 0.9587470);
    // 3: sRGB
    if (s == 3) return mat3(3.2409699, -0.9692436, 0.0556301, -1.5373832, 1.8759675, -0.2039770, -0.4986108, 0.0415551, 1.0569715);
    // 4: DaVinci Wide Gamut
    if (s == 4) return mat3(1.5166720, -0.4649171, 0.0648490, -0.2814780, 1.2514238, 0.1091393, -0.1469636, 0.1748846, 0.7614146);
    return mat3(3.2409699, -0.9692436, 0.0556301, -1.5373832, 1.8759675, -0.2039770, -0.4986108, 0.0415551, 1.0569715);
}

vec3 cstLumaWeights(int s) {
    if (s == 1) return vec3(0.2627002, 0.6779981, 0.0593017);
    if (s == 2) return vec3(0.2151505, 0.7091336, 0.0757159);
    if (s == 4) return vec3(0.2741185, 0.8736319, -0.1477504);
    return vec3(0.2126390, 0.7151687, 0.0721923);
}

float cstDecodeScalar(float x, int g) {
    if (g == 0) { // Rec.709
        return x < 0.081 ? x / 4.5 : cstPow((x + 0.099) / 1.099, 1.0 / 0.45);
    }
    if (g == 1) { // Gamma 2.4
        return cstPow(x, 2.4);
    }
    if (g == 2) { // Gamma 2.2
        return cstPow(x, 2.2);
    }
    if (g == 3) { // sRGB
        return x <= 0.04045 ? x / 12.92 : cstPow((x + 0.055) / 1.055, 2.4);
    }
    if (g == 4) { // Cineon Film Log
        float bo = 0.0107978;
        return (pow(10.0, (clamp(x, -0.5, 1.5) * 1023.0 - 685.0) / 300.0) - bo) / (1.0 - bo);
    }
    if (g == 5) { // ARRI LogC3 (EI 800)
        return x > 0.1496582 ? (pow(10.0, (clamp(x, -0.5, 1.5) - 0.385537) / 0.247190) - 0.052272) / 5.555556
                             : (x - 0.092809) / 5.367655;
    }
    if (g == 6) { // ARRI LogC4
        float a = 2231.8263091;
        float b = 0.9071359;
        float c = 0.0928641;
        return x >= 0.0 ? (pow(2.0, clamp(14.0 * ((x - c) / b) + 6.0, -30.0, 20.0)) - 64.0) / a
                        : x * 0.1135972 - 0.0180570;
    }
    if (g == 7) { // Sony S-Log3
        float cut = 171.2102947 / 1023.0;
        return x >= cut ? pow(10.0, (clamp(x, 0.0, 1.5) * 1023.0 - 420.0) / 261.5) * 0.19 - 0.01
                        : (x * 1023.0 - 95.0) * 0.01125 / (171.2102947 - 95.0);
    }
    if (g == 8) { // Canon Log 2
        float cut = 0.0928641;
        return x >= cut ? (pow(10.0, clamp((x - cut) / 0.2413608, -10.0, 10.0)) - 1.0) / 87.099375
                        : -(pow(10.0, clamp((cut - x) / 0.2413608, -10.0, 10.0)) - 1.0) / 87.099375;
    }
    if (g == 9) { // Canon Log 3
        if (x > 0.1527789)
            return (pow(10.0, clamp((x - 0.1278390) / 0.3672685, -10.0, 10.0)) - 1.0) / 14.98325;
        if (x < 0.0974655)
            return -(pow(10.0, clamp((0.1278390 - x) / 0.3672685, -10.0, 10.0)) - 1.0) / 14.98325;
        return (x - 0.1251222) / 1.9754798;
    }
    if (g == 10) { // Blackmagic Film Gen 5
        float logCut = 8.2836059 * 0.005 + 0.0924658;
        return x < logCut ? (x - 0.0924658) / 8.2836059
                          : exp(clamp((x - 0.5300133) / 0.0869288, -20.0, 15.0)) - 0.0054941;
    }
    if (g == 11) { // DaVinci Intermediate
        return x <= 0.0274067 ? x / 10.4442686
                              : pow(2.0, clamp(x / 0.0732925 - 7.0, -30.0, 20.0)) - 0.0075;
    }
    if (g == 12) { // DJI D-Log (official DJI Cinema Color System whitepaper)
        return x <= 0.14 ? (x - 0.0929) / 6.025
                         : (pow(10.0, clamp(3.89616 * x - 2.27752, -10.0, 10.0)) - 0.0108) / 0.9892;
    }
    if (g == 13) { // DJI D-Log M (measured fit to official DJI D-Log M LUTs)
        return x <= 0.09 ? max(0.0, (x - 0.051945) * 0.144279)
                         : pow(10.0, clamp((x - 0.652) / 0.35, -10.0, 10.0)) - 0.0193;
    }
    if (g == 14) { // Sony S-Log2 (official Sony whitepaper)
        float cut = 0.030001222851889303;
        return x >= cut ? (pow(10.0, clamp((x - 0.646596) / 0.432699, -10.0, 10.0)) - 0.037584) * (155.0 / 219.0)
                        : (x - cut) / 3.53881278538813 * (155.0 / 219.0);
    }
    if (g == 15) { // Canon Log (official Canon whitepaper)
        float cut = 0.1251221899;
        return x >= cut ? (pow(10.0, clamp((x - cut) / 0.529136, -10.0, 10.0)) - 1.0) / 10.1596
                        : -(pow(10.0, clamp((cut - x) / 0.529136, -10.0, 10.0)) - 1.0) / 10.1596;
    }
    if (g == 16) { // Panasonic V-Log (official Panasonic whitepaper)
        return x < 0.181 ? (x - 0.125) / 5.6
                         : pow(10.0, clamp((x - 0.598206) / 0.241514, -10.0, 10.0)) - 0.00873;
    }
    return cstPow(x, 2.4);
}

vec3 cstDecodeGamma(vec3 c, int g) {
    return vec3(cstDecodeScalar(c.r, g), cstDecodeScalar(c.g, g), cstDecodeScalar(c.b, g));
}

float cstEncodeScalar(float x, int g) {
    if (g == 0) { // Gamma 2.4
        return cstPow(x, 1.0 / 2.4);
    }
    if (g == 1) { // Gamma 2.2
        return cstPow(x, 1.0 / 2.2);
    }
    if (g == 2) { // Rec.709
        float v = max(x, 0.0);
        return v < 0.018 ? 4.5 * v : 1.099 * cstPow(v, 0.45) - 0.099;
    }
    if (g == 3) { // sRGB
        float v = max(x, 0.0);
        return v <= 0.0031308 ? 12.92 * v : 1.055 * cstPow(v, 1.0 / 2.4) - 0.055;
    }
    if (g == 4) { // PQ (SMPTE ST 2084), reference white 1.0 = 203 nits (ITU-R BT.2408)
        float L = clamp(x * (203.0 / 10000.0), 0.0, 1.0);
        float m1 = 2610.0 / 16384.0;
        float m2 = 2523.0 / 4096.0 * 128.0;
        float c1 = 3424.0 / 4096.0;
        float c2 = 2413.0 / 4096.0 * 32.0;
        float c3 = 2392.0 / 4096.0 * 32.0;
        float Lm = cstPow(L, m1);
        return cstPow((c1 + c2 * Lm) / (1.0 + c3 * Lm), m2);
    }
    if (g == 5) { // HLG (ITU-R BT.2100 OETF), diffuse white 1.0 -> 0.75 code value
        float E = clamp(x * 0.2649626, 0.0, 1.0);
        return E <= (1.0 / 12.0) ? sqrt(3.0 * E)
                                 : 0.17883277 * log(max(12.0 * E - 0.28466892, 1e-6)) + 0.55991073;
    }
    return cstPow(x, 1.0 / 2.4);
}

vec3 cstEncodeGamma(vec3 c, int g) {
    return vec3(cstEncodeScalar(c.r, g), cstEncodeScalar(c.g, g), cstEncodeScalar(c.b, g));
}

// Extended sRGB transfer preserving >1.0 HDR values for working-space grading.
vec3 cstLinToSrgbExt(vec3 c) {
    return vec3(
        c.r <= 0.0031308 ? c.r * 12.92 : 1.055 * cstPow(c.r, 1.0 / 2.4) - 0.055,
        c.g <= 0.0031308 ? c.g * 12.92 : 1.055 * cstPow(c.g, 1.0 / 2.4) - 0.055,
        c.b <= 0.0031308 ? c.b * 12.92 : 1.055 * cstPow(c.b, 1.0 / 2.4) - 0.055
    );
}

vec3 cstSrgbToLinExt(vec3 c) {
    return vec3(
        c.r <= 0.04045 ? c.r / 12.92 : cstPow((c.r + 0.055) / 1.055, 2.4),
        c.g <= 0.04045 ? c.g / 12.92 : cstPow((c.g + 0.055) / 1.055, 2.4),
        c.b <= 0.04045 ? c.b / 12.92 : cstPow((c.b + 0.055) / 1.055, 2.4)
    );
}

float cstHableCurve(float x) {
    const float A = 0.15;
    const float B = 0.50;
    const float C = 0.10;
    const float D = 0.20;
    const float E = 0.02;
    const float F = 0.30;
    return ((x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F)) - E / F;
}

vec3 cstApplyToneMap(vec3 lin, int method, float peak) {
    if (method == 4) return lin; // None
    float lum = dot(lin, vec3(0.2126390, 0.7151687, 0.0721923));
    if (lum <= 1e-6) return vec3(0.0);
    float yOut = lum;
    if (method == 0) {
        // DaVinci-style smooth C1 luminance shoulder keeping shadows & mid-grey faithful.
        float y = lum / peak;
        const float knee = 0.65;
        if (y > knee) {
            float d = 1.0 - knee;
            float e = y - knee;
            y = knee + d * e / (e + d);
        }
        yOut = y * peak;
    } else if (method == 1) {
        // Extended Reinhard luminance roll-off.
        float w = 4.0 * peak;
        float r = lum * (1.0 + lum / (w * w)) / (1.0 + lum / peak);
        yOut = clamp(r, 0.0, peak);
    } else if (method == 2) {
        // Hable (Uncharted 2) filmic luminance curve.
        float wNorm = max(cstHableCurve(11.2), 1e-5);
        yOut = clamp(peak * cstHableCurve(2.0 * lum / peak) / wNorm, 0.0, peak);
    } else if (method == 3) {
        // Simple rational compression.
        yOut = lum / (1.0 + lum / peak);
    }
    return lin * (yOut / lum);
}

vec3 cstApplyGamutMap(vec3 rgb, int mode, int outSpace, float peak) {
    if (mode == 0) { // None
        return clamp(rgb, 0.0, peak);
    }
    vec3 lw = cstLumaWeights(outSpace);
    float luma = dot(rgb, lw);
    if (luma <= 0.0) return vec3(0.0);
    if (luma >= peak) return vec3(peak);
    float minC = min(rgb.r, min(rgb.g, rgb.b));
    float maxC = max(rgb.r, max(rgb.g, rgb.b));
    if (mode == 1) {
        // Saturation Compression: smooth C1 knee starting at 80% chroma toward boundary.
        float bLow = (minC < luma) ? ((luma - minC) / max(luma, 1e-5)) : 0.0;
        float bHigh = (maxC > luma) ? ((maxC - luma) / max(peak - luma, 1e-5)) : 0.0;
        float ext = max(bLow, bHigh);
        const float t0 = 0.80;
        if (ext <= t0) return clamp(rgb, 0.0, peak);
        float span = 1.0 - t0;
        float excess = ext - t0;
        float compressed = t0 + span * excess / (excess + span);
        float scale = compressed / max(ext, 1e-5);
        return clamp(luma + (rgb - luma) * scale, 0.0, peak);
    }
    // mode == 2: Luminance-Preserving gamut projection along constant luma vector.
    float aLow = (minC < 0.0) ? (luma / (luma - minC)) : 1.0;
    float aHigh = (maxC > peak) ? ((peak - luma) / (maxC - luma)) : 1.0;
    float a = min(aLow, aHigh);
    return clamp(luma + (rgb - luma) * a, 0.0, peak);
}

void main() {
    vec4 src = texture(u_currentTexture, v_texCoord);
    float a = max(src.a, 1e-5);
    vec3 c = src.rgb / a;
    vec3 original = c;

    bool useCst = (cstEnabled > 0.5) && (cstBypass < 0.5);
    int inSpace = int(floor(cstInputSpace + 0.5));
    int inGamma = int(floor(cstInputGamma + 0.5));
    int outSpace = int(floor(cstOutputSpace + 0.5));
    int outGamma = int(floor(cstOutputGamma + 0.5));
    int toneMap = int(floor(cstToneMap + 0.5));
    int gamutMap = int(floor(cstGamutMap + 0.5));

    vec3 lin;
    if (useCst) {
        // 1. Decode input transfer function -> scene/display linear.
        vec3 inLin = cstDecodeGamma(c, inGamma);
        // 2. Convert input primaries -> CIE XYZ (D65) -> Rec.709 linear working space (unclamped).
        vec3 xyz = cstToXyz(inSpace) * inLin;
        lin = cstFromXyz(0) * xyz;
    } else {
        lin = srgbToLinear(c);
    }

    // 3. Linear exposure and Planckian white balance.
    lin *= exp2(exposure);

    // Linear in mireds around 6500 K: about 4200 K at +1 and 14500 K at -1.
    float T = 1.0e6 / (1.0e6 / 6500.0 + 85.0 * temperature);
    vec3 wb = planckRGB(T) / planckRGB(6500.0);
    wb /= Y(wb);
    vec3 tintV = vec3(1.0, exp2(-0.5 * tint), 1.0);
    tintV /= Y(tintV);
    lin *= wb * tintV;

    // 4. Existing grade stack (extended sRGB keeps >1.0 HDR highlights alive in CST mode).
    c = useCst ? cstLinToSrgbExt(lin) : linearToSrgb(max(lin, 0.0));

    float k = exp2(contrast);
    c = vec3(contrastCurve(c.r, k), contrastCurve(c.g, k), contrastCurve(c.b, k));

    float brightest = max(contrastCurve(linearToSrgb(vec3(exp2(exposure))).x, k), 1.0);
    float top = mix(1.0, brightest, max(-highlights, 0.0));
    float y0 = Y(c);
    float y1 = shadowsHighlights(y0, top);
    vec3 cScaled = c * (y1 / max(y0, 1e-4));
    vec3 cAdd = c + (y1 - y0);
    c = mix(cAdd, cScaled, smoothstep(0.03, 0.08, y0));

    float tlo = 0.15 * blacks;
    float thi = 1.0 + 0.15 * whites;
    c = tlo + c * (thi - tlo);

    vec3 L = 0.25 * (off(lift) + vec3(liftLuma));
    vec3 Gm = 0.5 * (off(gain) + vec3(gainLuma));
    vec3 G = 0.5 * (off(gamma) + vec3(gammaLuma));
    c = pow(max(c * (1.0 + Gm - L) + L, 1e-6), exp2(-G));

    if (useCst) {
        vec3 base = clamp(c, 0.0, 1.0);
        vec3 excess = c - base;
        vec3 graded = base;
        if (curveMaster_identity < 0.5)
            graded = vec3(cv(curveMaster, graded.r), cv(curveMaster, graded.g), cv(curveMaster, graded.b));
        if (curveR_identity < 0.5) graded.r = cv(curveR, graded.r);
        if (curveG_identity < 0.5) graded.g = cv(curveG, graded.g);
        if (curveB_identity < 0.5) graded.b = cv(curveB, graded.b);
        c = graded + excess;
    } else {
        if (curveMaster_identity < 0.5)
            c = vec3(cv(curveMaster, c.r), cv(curveMaster, c.g), cv(curveMaster, c.b));
        if (curveR_identity < 0.5) c.r = cv(curveR, c.r);
        if (curveG_identity < 0.5) c.g = cv(curveG, c.g);
        if (curveB_identity < 0.5) c.b = cv(curveB, c.b);
    }

    c = hueGrade(c);

    float yy = Y(c);
    float s = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    c = yy + (c - yy) * saturation * (1.0 + vibrance * (1.0 - s));

    if (useCst) {
        // Apply look LUT on [0,1] base while preserving HDR highlight delta.
        if (look_identity < 0.5) {
            vec3 lutBase = clamp(c, 0.0, 1.0);
            vec3 lutOut = mix(lutBase, lutSample(look, lutBase), lookAmount);
            c = c + (lutOut - lutBase);
        }
        // 5. Return to linear working space, apply Tone Mapping relative to output peak.
        float peak = 1.0;
        if (outGamma == 4)      peak = clamp(cstMaxNits / 203.0, 1.0, 49.2610837);
        else if (outGamma == 5) peak = clamp(cstMaxNits / 203.0, 1.0, 3.7741181);
        vec3 workLin = cstSrgbToLinExt(c);
        workLin = cstApplyToneMap(workLin, toneMap, peak);
        // 6. Convert working Rec.709 -> CIE XYZ (D65) -> Output Color Space.
        vec3 outLin = cstFromXyz(outSpace) * (cstToXyz(0) * workLin);
        // 7. Gamut Mapping in output linear space (avoids hard clipping & preserves skin tones).
        outLin = cstApplyGamutMap(outLin, gamutMap, outSpace, peak);
        // 8. Encode Output Gamma.
        c = clamp(cstEncodeGamma(outLin, outGamma), 0.0, 1.0);
    } else {
        // Over white: keep luma and give up chroma, so a warmed white clips to white, not yellow.
        yy = Y(c);
        float mx = max(c.r, max(c.g, c.b));
        if (mx > 1.0)
            c = yy >= 1.0 ? vec3(1.0) : yy + (c - yy) * ((1.0 - yy) / (mx - yy));
        c = clamp(c, 0.0, 1.0);

        if (look_identity < 0.5)
            c = mix(c, lutSample(look, c), lookAmount);
    }

    if (qualifierEnabled > 0.5) {
        float m = qualifierMatte(original);
        c = qualifierShowMatte > 0.5 ? vec3(m) : mix(original, c, m);
    }

    fragColor = vec4(c * src.a, src.a);
}
