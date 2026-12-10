// shader-paper-data: Proof.shaderdata 10485760 b19ce08ef6d1a46493fd72f748089945aefac8dce63536fc8e1efcd34b2b9fe3
// shader-paper-static: rgba16Float rgba8Unorm rgba8Unorm
#include <metal_stdlib>
using namespace metal;

// Proof — the AgentMail mark struck as a proof-finish nickel seal resting on honed basalt.
//
// fragment_static ray-casts the unmoving seal and table once per display size into a small G-buffer:
//   target 0  normal.xy, surface height, occlusion          (coin)
//   target 1  roughness, coin coverage, reflection spread, frost (coin)
//   target 2  slate albedo, slate normal.xy, slate gloss          (table)
// Sixteen rays per pixel, spread over a Gaussian reconstruction filter, give the silhouette coverage and
// the spread of reflected directions under the pixel. Lighting widens every lobe by that spread and by how
// fast the cached reflection turns between neighbouring pixels, so thin highlights on the rim, bevels,
// fillets and engraving are integrated over the pixel instead of point-sampled.
//
// fragment_main lights the cache with a softbox that swings behind the seal, drifting strip and kicker
// lights, fill and overhead cards, and low window light through venetian blinds whose slats glide across
// the slate and the frosted relief. Reflections integrate each rectangular light over a Gaussian approximation of
// the GGX lobe, scaled by the split-sum environment BRDF; the table gets Lambert light, a glossy sheen and
// analytic soft shadows of the cylinder for every light.
//
// Mark: the official AgentMail SVG paths, flattened into the polygon table below.
// Sidecar: 8-bit tiling maps (slate height, handling wear, polish hairlines, frost stipple).

// Official AgentMail mark, flattened from its SVG paths (421 vertices).
// Pieces: brim, collarL, collarR, face, crown.
constant int MARK_PIECES = 5;
constant int2 MARK_RANGE[5] = {int2(0,136), int2(136,24), int2(160,24), int2(184,112), int2(296,125)};
constant float4 MARK_BOX[5] = {float4(-0.565000,0.017384,0.565000,0.261538), float4(-0.340435,-0.545765,-0.077194,-0.246643), float4(0.076042,-0.545765,0.339283,-0.246643), float4(-0.286175,-0.431296,0.285023,-0.052499), float4(-0.309609,0.264996,0.308449,0.545765)};
constant float2 MARK_CENTER[5] = {float2(0.000527,0.131864), float2(-0.207418,-0.412655), float2(0.206265,-0.412655), float2(-0.000576,-0.213678), float2(-0.000520,0.389944)};
constant float2 MARK_PTS[421] = {
    float2(0.460720,0.260879), float2(0.436541,0.255551), float2(0.412995,0.250451), float2(0.390055,0.245577),
    float2(0.367693,0.240930), float2(0.345883,0.236510), float2(0.324596,0.232316), float2(0.303807,0.228349),
    float2(0.283488,0.224609), float2(0.263611,0.221096), float2(0.244150,0.217810), float2(0.225077,0.214750),
    float2(0.206365,0.211917), float2(0.187988,0.209311), float2(0.169917,0.206931), float2(0.152127,0.204779),
    float2(0.134589,0.202852), float2(0.117277,0.201153), float2(0.100163,0.199681), float2(0.083220,0.198435),
    float2(0.066422,0.197416), float2(0.049740,0.196623), float2(0.033148,0.196058), float2(0.016619,0.195719),
    float2(0.000126,0.195606), float2(-0.016359,0.195721), float2(-0.032863,0.196062), float2(-0.049413,0.196630),
    float2(-0.066035,0.197425), float2(-0.082758,0.198446), float2(-0.099609,0.199694), float2(-0.116613,0.201169),
    float2(-0.133800,0.202870), float2(-0.151195,0.204798), float2(-0.168826,0.206953), float2(-0.186720,0.209335),
    float2(-0.204904,0.211943), float2(-0.223406,0.214778), float2(-0.242252,0.217839), float2(-0.261470,0.221128),
    float2(-0.281086,0.224643), float2(-0.301128,0.228384), float2(-0.321624,0.232353), float2(-0.342600,0.236548),
    float2(-0.364083,0.240969), float2(-0.386100,0.245618), float2(-0.408679,0.250493), float2(-0.431847,0.255594),
    float2(-0.455631,0.260922), float2(-0.460214,0.261538), float2(-0.464763,0.261346), float2(-0.469173,0.260387),
    float2(-0.473341,0.258697), float2(-0.477164,0.256314), float2(-0.480537,0.253275), float2(-0.483357,0.249620),
    float2(-0.561048,0.127240), float2(-0.563092,0.123330), float2(-0.564398,0.119286), float2(-0.565000,0.115185),
    float2(-0.564931,0.111102), float2(-0.564223,0.107112), float2(-0.562911,0.103291), float2(-0.561028,0.099714),
    float2(-0.558606,0.096456), float2(-0.555679,0.093594), float2(-0.552280,0.091203), float2(-0.548442,0.089358),
    float2(-0.544199,0.088135), float2(-0.515156,0.082365), float2(-0.486927,0.076840), float2(-0.459476,0.071560),
    float2(-0.432768,0.066525), float2(-0.406767,0.061735), float2(-0.381438,0.057191), float2(-0.356746,0.052892),
    float2(-0.332656,0.048839), float2(-0.309131,0.045031), float2(-0.286137,0.041468), float2(-0.263638,0.038151),
    float2(-0.241598,0.035079), float2(-0.219984,0.032253), float2(-0.198758,0.029673), float2(-0.177885,0.027338),
    float2(-0.157331,0.025249), float2(-0.137060,0.023405), float2(-0.117036,0.021807), float2(-0.097224,0.020455),
    float2(-0.077588,0.019349), float2(-0.058094,0.018489), float2(-0.038706,0.017875), float2(-0.019388,0.017506),
    float2(-0.000106,0.017384), float2(0.019177,0.017507), float2(0.038496,0.017877), float2(0.057886,0.018493),
    float2(0.077382,0.019354), float2(0.097020,0.020462), float2(0.116836,0.021817), float2(0.136864,0.023417),
    float2(0.157140,0.025264), float2(0.177700,0.027357), float2(0.198578,0.029696), float2(0.219811,0.032282),
    float2(0.241434,0.035115), float2(0.263481,0.038193), float2(0.285989,0.041519), float2(0.308992,0.045090),
    float2(0.332527,0.048909), float2(0.356628,0.052974), float2(0.381331,0.057286), float2(0.406672,0.061844),
    float2(0.432685,0.066649), float2(0.459407,0.071701), float2(0.486872,0.077000), float2(0.515116,0.082546),
    float2(0.544174,0.088338), float2(0.548346,0.089538), float2(0.552130,0.091342), float2(0.555494,0.093677),
    float2(0.558404,0.096473), float2(0.560828,0.099658), float2(0.562732,0.103160), float2(0.564084,0.106907),
    float2(0.564851,0.110827), float2(0.565000,0.114849), float2(0.564498,0.118902), float2(0.563313,0.122913),
    float2(0.561410,0.126811), float2(0.488749,0.248921), float2(0.485971,0.252731), float2(0.482602,0.255909),
    float2(0.478752,0.258416), float2(0.474529,0.260208), float2(0.470043,0.261244), float2(0.465404,0.261481),
    float2(-0.319943,-0.249571), float2(-0.081438,-0.459399), float2(-0.078790,-0.462695), float2(-0.077386,-0.466588),
    float2(-0.077194,-0.470742), float2(-0.078180,-0.474822), float2(-0.080313,-0.478491), float2(-0.083560,-0.481413),
    float2(-0.180774,-0.543856), float2(-0.184507,-0.545477), float2(-0.188330,-0.545765), float2(-0.191966,-0.544796),
    float2(-0.195139,-0.542642), float2(-0.197571,-0.539380), float2(-0.338861,-0.267104), float2(-0.340220,-0.263269),
    float2(-0.340435,-0.259506), float2(-0.339664,-0.255962), float2(-0.338066,-0.252782), float2(-0.335797,-0.250114),
    float2(-0.333018,-0.248104), float2(-0.329884,-0.246898), float2(-0.326555,-0.246643), float2(-0.323189,-0.247485),
    float2(0.318789,-0.249571), float2(0.080287,-0.459399), float2(0.077639,-0.462695), float2(0.076235,-0.466588),
    float2(0.076042,-0.470742), float2(0.077027,-0.474822), float2(0.079160,-0.478491), float2(0.082406,-0.481413),
    float2(0.179620,-0.543856), float2(0.183354,-0.545477), float2(0.187178,-0.545765), float2(0.190815,-0.544796),
    float2(0.193987,-0.542642), float2(0.196418,-0.539380), float2(0.337709,-0.267104), float2(0.339068,-0.263269),
    float2(0.339283,-0.259506), float2(0.338513,-0.255962), float2(0.336914,-0.252782), float2(0.334645,-0.250114),
    float2(0.331865,-0.248104), float2(0.328731,-0.246898), float2(0.325402,-0.246643), float2(0.322035,-0.247485),
    float2(-0.117527,-0.094339), float2(-0.073384,-0.076635), float2(-0.066842,-0.074649), float2(-0.061068,-0.073629),
    float2(-0.056503,-0.073253), float2(-0.053586,-0.073200), float2(-0.048719,-0.073374), float2(-0.043866,-0.073533),
    float2(-0.039024,-0.073675), float2(-0.034194,-0.073801), float2(-0.029373,-0.073910), float2(-0.024560,-0.074003),
    float2(-0.019755,-0.074080), float2(-0.014955,-0.074140), float2(-0.010159,-0.074184), float2(-0.005367,-0.074211),
    float2(-0.000577,-0.074222), float2(0.004213,-0.074211), float2(0.009006,-0.074184), float2(0.013801,-0.074140),
    float2(0.018602,-0.074080), float2(0.023407,-0.074003), float2(0.028220,-0.073910), float2(0.033041,-0.073801),
    float2(0.037872,-0.073675), float2(0.042713,-0.073533), float2(0.047566,-0.073374), float2(0.052433,-0.073200),
    float2(0.055349,-0.073253), float2(0.059915,-0.073629), float2(0.065690,-0.074649), float2(0.072233,-0.076635),
    float2(0.116376,-0.094339), float2(0.120876,-0.095900), float2(0.125480,-0.096973), float2(0.130165,-0.097487),
    float2(0.135092,-0.097637), float2(0.140045,-0.097622), float2(0.144992,-0.097418), float2(0.149900,-0.097001),
    float2(0.154737,-0.096347), float2(0.159471,-0.095432), float2(0.162884,-0.094425), float2(0.166187,-0.093033),
    float2(0.169386,-0.091349), float2(0.218870,-0.063091), float2(0.223224,-0.060879), float2(0.227733,-0.059123),
    float2(0.232367,-0.057831), float2(0.237096,-0.057015), float2(0.267992,-0.052499), float2(0.271108,-0.052499),
    float2(0.285023,-0.052499), float2(0.282304,-0.070126), float2(0.262841,-0.209641), float2(0.261943,-0.214027),
    float2(0.260779,-0.218385), float2(0.259321,-0.222702), float2(0.257538,-0.226967), float2(0.255402,-0.231169),
    float2(0.252882,-0.235294), float2(0.249950,-0.239332), float2(0.246575,-0.243272), float2(0.242728,-0.247100),
    float2(0.039312,-0.419414), float2(0.035293,-0.422500), float2(0.031057,-0.425141), float2(0.026633,-0.427327),
    float2(0.022051,-0.429047), float2(0.017342,-0.430289), float2(0.012534,-0.431043), float2(0.007658,-0.431296),
    float2(-0.000577,-0.431296), float2(-0.008808,-0.431296), float2(-0.013685,-0.431043), float2(-0.018494,-0.430289),
    float2(-0.023203,-0.429047), float2(-0.027785,-0.427327), float2(-0.032208,-0.425141), float2(-0.036444,-0.422500),
    float2(-0.040462,-0.419414), float2(-0.243878,-0.247100), float2(-0.247726,-0.243272), float2(-0.251101,-0.239332),
    float2(-0.254034,-0.235294), float2(-0.256554,-0.231169), float2(-0.258691,-0.226967), float2(-0.260473,-0.222702),
    float2(-0.261932,-0.218385), float2(-0.263095,-0.214027), float2(-0.263994,-0.209641), float2(-0.283455,-0.070126),
    float2(-0.286175,-0.052499), float2(-0.272259,-0.052499), float2(-0.269143,-0.052499), float2(-0.238247,-0.057015),
    float2(-0.233518,-0.057831), float2(-0.228885,-0.059123), float2(-0.224377,-0.060879), float2(-0.220023,-0.063091),
    float2(-0.170539,-0.091349), float2(-0.167339,-0.093033), float2(-0.164035,-0.094425), float2(-0.160621,-0.095432),
    float2(-0.155887,-0.096347), float2(-0.151050,-0.097001), float2(-0.146143,-0.097418), float2(-0.141197,-0.097622),
    float2(-0.136245,-0.097637), float2(-0.131319,-0.097487), float2(-0.126634,-0.096973), float2(-0.122028,-0.095900),
    float2(-0.234544,0.543078), float2(-0.214418,0.534414), float2(-0.195516,0.526141), float2(-0.177788,0.518256),
    float2(-0.161182,0.510758), float2(-0.145648,0.503646), float2(-0.131134,0.496918), float2(-0.117588,0.490572),
    float2(-0.104960,0.484607), float2(-0.093198,0.479022), float2(-0.082251,0.473814), float2(-0.072068,0.468983),
    float2(-0.062597,0.464526), float2(-0.053787,0.460443), float2(-0.045587,0.456731), float2(-0.037946,0.453389),
    float2(-0.030813,0.450415), float2(-0.024135,0.447809), float2(-0.017863,0.445568), float2(-0.011944,0.443691),
    float2(-0.006327,0.442176), float2(-0.000962,0.441022), float2(0.004204,0.440227), float2(0.009220,0.439790),
    float2(0.014140,0.439708), float2(0.019013,0.439982), float2(0.023891,0.440608), float2(0.028826,0.441586),
    float2(0.033869,0.442913), float2(0.039070,0.444589), float2(0.044481,0.446612), float2(0.050154,0.448980),
    float2(0.056139,0.451691), float2(0.062489,0.454745), float2(0.069253,0.458139), float2(0.076484,0.461873),
    float2(0.084232,0.465944), float2(0.092550,0.470350), float2(0.101487,0.475091), float2(0.111096,0.480165),
    float2(0.121428,0.485570), float2(0.132534,0.491305), float2(0.144464,0.497368), float2(0.157272,0.503758),
    float2(0.171007,0.510472), float2(0.185720,0.517510), float2(0.201464,0.524871), float2(0.218290,0.532551),
    float2(0.236248,0.540550), float2(0.240232,0.542502), float2(0.244299,0.543582), float2(0.248371,0.543831),
    float2(0.252370,0.543292), float2(0.256217,0.542007), float2(0.259831,0.540019), float2(0.263136,0.537369),
    float2(0.266052,0.534101), float2(0.268501,0.530255), float2(0.270402,0.525875), float2(0.271679,0.521002),
    float2(0.303340,0.348519), float2(0.308449,0.320714), float2(0.285139,0.314154), float2(0.285106,0.314145),
    float2(0.270589,0.310104), float2(0.256454,0.306237), float2(0.242684,0.302544), float2(0.229261,0.299025),
    float2(0.216169,0.295681), float2(0.203388,0.292510), float2(0.190901,0.289513), float2(0.178691,0.286689),
    float2(0.166741,0.284039), float2(0.155032,0.281562), float2(0.143547,0.279258), float2(0.132268,0.277127),
    float2(0.121177,0.275169), float2(0.110258,0.273383), float2(0.099492,0.271771), float2(0.088861,0.270330),
    float2(0.078349,0.269062), float2(0.067937,0.267966), float2(0.057607,0.267042), float2(0.047343,0.266290),
    float2(0.037126,0.265709), float2(0.026940,0.265300), float2(0.016765,0.265062), float2(0.006585,0.264996),
    float2(-0.003618,0.265101), float2(-0.013862,0.265377), float2(-0.024164,0.265823), float2(-0.034542,0.266441),
    float2(-0.045014,0.267229), float2(-0.055597,0.268187), float2(-0.066309,0.269315), float2(-0.077168,0.270614),
    float2(-0.088190,0.272083), float2(-0.099395,0.273721), float2(-0.110798,0.275529), float2(-0.122419,0.277507),
    float2(-0.134275,0.279654), float2(-0.146383,0.281971), float2(-0.158761,0.284456), float2(-0.171427,0.287111),
    float2(-0.184398,0.289934), float2(-0.197691,0.292926), float2(-0.211326,0.296087), float2(-0.225318,0.299416),
    float2(-0.239687,0.302913), float2(-0.254448,0.306579), float2(-0.269621,0.310412), float2(-0.285223,0.314413),
    float2(-0.309609,0.320710), float2(-0.303818,0.349489), float2(-0.268830,0.523494), float2(-0.267538,0.528159),
    float2(-0.265670,0.532365), float2(-0.263298,0.536074), float2(-0.260490,0.539245), float2(-0.257318,0.541839),
    float2(-0.253851,0.543817), float2(-0.250159,0.545138), float2(-0.246312,0.545765), float2(-0.242381,0.545657),
    float2(-0.238435,0.544774)};

struct VOut { float4 position [[position]]; };

vertex VOut vertex_main(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

// ---------------------------------------------------------------------------------------------------
// Scene

constant float PI = 3.14159265;
constant float CAM_EL = 0.855;          // camera elevation (rad)
constant float CAM_DIST = 10.0;
constant float COIN_SPAN = 0.47;        // coin diameter as a fraction of the reference height
constant float2 COIN_SCREEN = float2(0.38, 0.5);

constant float T_BASE = 0.112;          // field plane height above the table
constant float R_FIELD = 0.705;
constant float BEAD_C = 0.721;
constant float BEAD_W = 0.016;
constant float BAND_IN = 0.737;
constant float BAND_OUT = 0.902;
constant float LIP_IN = 0.946;
constant float LIP = 0.034;
constant float RHO = 0.012;             // rounded outer edge radius
constant float RELIEF_H = 0.0235;
constant float CHAMFER_W = 0.0105;
constant float FILLET = 0.38;           // fraction of the chamfer width rounded into the field
constant float PILLOW = 0.0035;
constant float DISH = 0.012;   // gentle convex field
constant float GROOVE_SP = 0.024;
constant float GROOVE_D = 0.0012;
constant float NREED = 180.0;
constant float H_WALL = T_BASE + LIP - RHO;
constant float Z_TOP = T_BASE + 0.052;

constant float2 MARK_TILT[5] = { float2(0.010, -0.012), float2(-0.022, 0.010), float2(0.020, 0.012),
                                 float2(-0.010, 0.018), float2(0.016, 0.010) };

constant uint SLATE_OFF = 0;       constant int SLATE_N = 2048;
constant uint WEAR_OFF = 4194304;  constant int WEAR_N = 2048;
constant uint BRUSH_OFF = 8388608; constant int BRUSH_N = 1024;
constant uint FROST_OFF = 9437184; constant int FROST_N = 1024;

struct Cam { float3 pos; float3 fwd; float3 right; float3 up; float f; float2 c; };

Cam makeCam(float2 res) {
    Cam k;
    float3 target = float3(0.0, 0.0, 0.06);
    k.pos = target + float3(0.0, -cos(CAM_EL), sin(CAM_EL)) * CAM_DIST;
    k.fwd = normalize(target - k.pos);
    k.right = normalize(cross(k.fwd, float3(0, 0, 1)));
    k.up = cross(k.right, k.fwd);
    float span = min(res.y, res.x / 1.45);
    k.f = COIN_SPAN * span * CAM_DIST * 0.5;
    k.c = res * COIN_SCREEN;
    return k;
}

float3 camRay(Cam k, float2 px) {
    return normalize(k.fwd * k.f + k.right * (px.x - k.c.x) - k.up * (px.y - k.c.y));
}

float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float tex(constant uchar *d, uint off, int n, float2 uv) {
    float2 x = uv * float(n) - 0.5;
    float2 f = fract(x);
    int2 i = int2(floor(x));
    int m = n - 1;
    int x0 = i.x & m, x1 = (i.x + 1) & m, y0 = i.y & m, y1 = (i.y + 1) & m;
    float a = d[off + uint(y0 * n + x0)], b = d[off + uint(y0 * n + x1)];
    float c = d[off + uint(y1 * n + x0)], e = d[off + uint(y1 * n + x1)];
    return mix(mix(a, b, f.x), mix(c, e, f.x), f.y) * (1.0 / 255.0);
}

// ---------------------------------------------------------------------------------------------------
// Geometry

// Signed distance to the mark (negative inside) with its gradient and the nearest piece.
float markSDF(float2 p, thread float2 &grad, thread int &piece) {
    float best = 1e6;
    float2 bv = float2(0.0, 1.0);
    bool inside = false;
    piece = 0;
    for (int i = 0; i < MARK_PIECES; ++i) {
        float4 b = MARK_BOX[i];
        float2 q = max(max(b.xy - p, p - b.zw), 0.0);
        if (dot(q, q) >= best) continue;
        int s = MARK_RANGE[i].x, n = MARK_RANGE[i].y;
        float2 a = MARK_PTS[s + n - 1];
        bool in = false;
        for (int k = 0; k < n; ++k) {
            float2 c = MARK_PTS[s + k];
            float2 e = c - a, w = p - a;
            float2 v = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
            float d2 = dot(v, v);
            if (d2 < best) { best = d2; bv = v; piece = i; }
            bool c1 = p.y >= a.y, c2 = p.y < c.y, c3 = e.x * w.y > e.y * w.x;
            if ((c1 && c2 && c3) || (!c1 && !c2 && !c3)) in = !in;
            a = c;
        }
        if (in) inside = true;
    }
    float d = sqrt(best);
    grad = (d > 1e-7 ? bv / d : float2(0.0, 1.0)) * (inside ? -1.0 : 1.0);
    return inside ? -d : d;
}

bool nearMark(float2 p, float margin) {
    for (int i = 0; i < MARK_PIECES; ++i) {
        float4 b = MARK_BOX[i];
        if (all(p > b.xy - margin) && all(p < b.zw + margin)) return true;
    }
    return false;
}

// Struck relief: steep polished chamfer rolling into a gently pillowed, individually tilted top.
float reliefHeight(float2 p, float d, float2 gd, int piece, thread float2 &g, thread float &s) {
    g = float2(0.0);
    s = 0.0;
    if (d >= 0.0) return 0.0;
    s = clamp(-d / CHAMFER_W, 0.0, 1.0);
    float om = 1.0 - s;
    float P0 = 1.0 - pow(om, 2.4);
    float dP0 = s < 1.0 ? 2.4 * pow(om, 1.4) : 0.0;
    // Fillet where the chamfer meets the field: the die's edge is never a perfect crease, and a crease
    // would leave pixels that straddle it with a blended normal that catches lights neither face sees.
    float x = min(s / FILLET, 1.0);
    float q = x * x * (3.0 - 2.0 * x), dq = s < FILLET ? 6.0 * x * (1.0 - x) / FILLET : 0.0;
    float P = P0 * q;
    float dP = dP0 * q + P0 * dq;
    float ex = exp(d / 0.05);
    float2 tilt = MARK_TILT[piece];
    float top = RELIEF_H + dot(tilt, p - MARK_CENTER[piece]) + PILLOW * (1.0 - ex);
    float2 gTop = tilt - (PILLOW / 0.05) * ex * gd;
    float2 gs = s < 1.0 ? -gd / CHAMFER_W : float2(0.0);
    g = top * dP * gs + P * gTop;
    return top * P;
}

// Rotationally symmetric die: dished field, beaded ring, guilloché band, bevel up to a rounded rim.
float radialHeight(float r, thread float &dh, thread int &zone) {
    if (r < R_FIELD) {
        zone = 0; dh = -DISH * 2.0 * r / (R_FIELD * R_FIELD);
        return DISH * (1.0 - r * r / (R_FIELD * R_FIELD));
    }
    if (r < BAND_IN) {
        zone = 1;
        float x = (r - BEAD_C) / BEAD_W, c = cos(x * PI * 0.5), sn = sin(x * PI * 0.5);
        dh = -0.0055 * 2.0 * c * sn * (PI * 0.5) / BEAD_W;
        return 0.0055 * c * c;
    }
    if (r < BAND_OUT) { zone = 2; dh = 0.0; return 0.0; }
    if (r < LIP_IN) {
        zone = 3;
        float x = (r - BAND_OUT) / (LIP_IN - BAND_OUT);
        dh = LIP * 6.0 * x * (1.0 - x) / (LIP_IN - BAND_OUT);
        return LIP * x * x * (3.0 - 2.0 * x);
    }
    if (r < 1.0 - RHO) { zone = 4; dh = 0.0; return LIP; }
    zone = 5;
    float u = min(r, 1.0) - (1.0 - RHO);
    float root = sqrt(max(RHO * RHO - u * u, 1e-7));
    dh = -u / root;
    return LIP - RHO + root;
}

float guilloche(float2 p) {
    float r = length(p);
    if (r < BAND_IN || r > BAND_OUT) return 0.0;
    float th = atan2(p.y, p.x);
    float u = (r - BAND_IN) / GROOVE_SP;
    float w1 = 0.55 * sin(36.0 * th), w2 = 0.55 * cos(36.0 * th);
    float h = 0.25 * ((1.0 + cos(2.0 * PI * (u + w1))) + (1.0 + cos(2.0 * PI * (u + w2))));
    float fade = smoothstep(BAND_IN, BAND_IN + 0.022, r) * (1.0 - smoothstep(BAND_OUT - 0.022, BAND_OUT, r));
    return -GROOVE_D * h * fade;
}

float heightAt(float2 p) {
    float r = length(p), dh;
    int zone;
    float h = radialHeight(r, dh, zone);
    if (zone == 2) h += guilloche(p);
    if (zone == 0 && nearMark(p, 0.002)) {
        float2 gd, g;
        int piece;
        float s;
        float d = markSDF(p, gd, piece);
        h += reliefHeight(p, d, gd, piece, g, s);
    }
    return h;
}

struct CoinSurf { float3 n; float rough; float ao; float wear; float frost; };

CoinSurf coinTop(float2 p, float pw, constant uchar *data) {
    CoinSurf o;
    float r = max(length(p), 1e-5), dh;
    int zone;
    radialHeight(r, dh, zone);
    float2 radial = p / r;
    float2 g = radial * dh;
    float th = atan2(p.y, p.x);
    float ao = 1.0, frost = 0.0;
    float rough = zone == 0 ? 0.032 : zone == 1 ? 0.055 : zone == 2 ? 0.16 : zone == 3 ? 0.05 : zone == 4 ? 0.085 : 0.065;

    if (zone == 2) {
        // Engraving a pixel cannot resolve fades into equivalent roughness instead of aliasing.
        float resolve = smoothstep(4.0, 9.0, GROOVE_SP / pw);
        float e = 0.0006;
        float gh = guilloche(p);
        g += resolve * float2(guilloche(p + float2(e, 0)) - guilloche(p - float2(e, 0)),
                              guilloche(p + float2(0, e)) - guilloche(p - float2(0, e))) / (2.0 * e);
        rough += 0.12 * (1.0 - resolve);
        ao *= 1.0 - 0.22 * (gh / -GROOVE_D) * mix(0.5, 1.0, resolve);
    }
    if (zone == 0 && nearMark(p, 0.04)) {
        float2 gd, gm;
        int piece;
        float s;
        float d = markSDF(p, gd, piece);
        reliefHeight(p, d, gd, piece, gm, s);
        g += gm;
        if (d < 0.0) {
            frost = smoothstep(0.80, 0.97, s);
            rough = mix(0.06, 0.58, frost);
            ao *= mix(0.78, 1.0, smoothstep(0.0, 0.35, s));
        } else {
            ao *= (1.0 - 0.48 * exp(-d / 0.0055)) * (1.0 - 0.12 * exp(-d / 0.03));
        }
    }
    ao *= (1.0 - 0.30 * exp(-abs(r - R_FIELD) / 0.004)) * (1.0 - 0.22 * exp(-abs(r - BAND_IN) / 0.004))
        * (1.0 - 0.35 * exp(-abs(r - BAND_OUT) / 0.005));

    // Die polish: fine concentric hairlines on the mirror field and rim.
    if (zone == 0 || zone == 4) {
        float bl = tex(data, BRUSH_OFF, BRUSH_N, float2(th * (8.0 / (2.0 * PI)), r * 0.62)) - 0.5;
        rough = max(0.018, rough + bl * (zone == 0 ? 0.03 : 0.06));
        g += radial * bl * 0.0018;
    }
    // Bead-blasted stipple on the relief tops.
    if (frost > 0.0) {
        float2 fu = p * 2.2;
        float e = 1.0 / (FROST_N * 2.2);
        float f0 = tex(data, FROST_OFF, FROST_N, fu);
        float fx = tex(data, FROST_OFF, FROST_N, fu + float2(1.0 / FROST_N, 0)) - tex(data, FROST_OFF, FROST_N, fu - float2(1.0 / FROST_N, 0));
        float fy = tex(data, FROST_OFF, FROST_N, fu + float2(0, 1.0 / FROST_N)) - tex(data, FROST_OFF, FROST_N, fu - float2(0, 1.0 / FROST_N));
        g += float2(fx, fy) * (0.00006 / e) * frost;
        rough += (f0 - 0.5) * 0.16 * frost;
    }
    // Handling: hairline scratches, polishing swirls, a faint thumbprint.
    float2 wu = float2(p.x * 0.94 - p.y * 0.34, p.x * 0.34 + p.y * 0.94) * 0.48 + 0.5;
    float wear = saturate(tex(data, WEAR_OFF, WEAR_N, wu) * 2.2);
    rough = mix(rough, rough + 0.16, wear * (1.0 - 0.6 * frost));

    o.n = normalize(float3(-g, 1.0));
    o.rough = saturate(rough);
    o.ao = ao;
    o.wear = wear;
    o.frost = frost;
    return o;
}

CoinSurf coinWall(float3 P) {
    CoinSurf o;
    float th = atan2(P.y, P.x);
    float2 radial = float2(cos(th), sin(th)), tang = float2(-radial.y, radial.x);
    float reed = sin(NREED * th);
    float2 h = radial + tang * 0.42 * reed;
    float tilt = -0.35 * exp(-P.z / 0.004) + 0.25 * exp(-(H_WALL - P.z) / 0.003);
    o.n = normalize(float3(h, tilt));
    o.rough = 0.15;
    o.ao = 1.0 - 0.55 * exp(-P.z / 0.014);
    o.wear = 0.0;
    o.frost = 0.0;
    return o;
}

bool traceCoin(float3 ro, float3 rd, float pixelF, constant uchar *data, thread CoinSurf &s, thread float &zHit) {
    float a = dot(rd.xy, rd.xy), b = dot(ro.xy, rd.xy), c = dot(ro.xy, ro.xy) - 1.0;
    float disc = b * b - a * c;
    if (disc <= 0.0) return false;
    float sq = sqrt(disc);
    float tIn = (-b - sq) / a, tOut = (-b + sq) / a;
    float zIn = ro.z + rd.z * tIn;
    if (zIn < 0.0) return false;
    if (zIn <= H_WALL) {
        float3 P = ro + rd * tIn;
        s = coinWall(P);
        zHit = P.z;
        return true;
    }
    float tA = max(tIn, (Z_TOP - ro.z) / rd.z);
    float tB = min(tOut, (T_BASE - GROOVE_D - 0.003 - ro.z) / rd.z);
    if (tA >= tB) return false;
    const int N = 44;
    float dt = (tB - tA) / float(N);
    float t0 = tA, t1 = tA;
    bool found = false;
    for (int i = 1; i <= N; ++i) {
        float t = tA + dt * float(i);
        float3 P = ro + rd * t;
        if (P.z - (T_BASE + heightAt(P.xy)) <= 0.0) { t0 = t - dt; t1 = t; found = true; break; }
    }
    if (!found) return false;
    for (int j = 0; j < 9; ++j) {
        float tm = 0.5 * (t0 + t1);
        float3 P = ro + rd * tm;
        if (P.z - (T_BASE + heightAt(P.xy)) > 0.0) t0 = tm; else t1 = tm;
    }
    float3 P = ro + rd * t1;
    s = coinTop(P.xy, length(P - ro) / pixelF / max(-rd.z, 0.35), data);   // footprint, foreshortened
    zHit = P.z;
    return true;
}

struct GOut { float4 g0 [[color(0)]]; float4 g1 [[color(1)]]; float4 g2 [[color(2)]]; };

// Pixel reconstruction filter: a Gaussian (sigma in pixels), importance-sampled with equal weights on a
// golden-angle spiral. Neighbouring footprints overlap, so the cached normal, coverage and reflection
// spread change smoothly from pixel to pixel instead of stepping with the pixel grid.
constant int AA_N = 16;
constant float AA_SIGMA = 0.42;
constant float AA_GAIN = 1.5;      // lobe widening per unit of measured spread
constant float AA_CAP = 0.50;      // widest added lobe (rad) at Retina sizes; less on small previews, so
                                   // thumbnails keep the dark mirror instead of averaging the rim to satin

fragment GOut fragment_static(VOut in [[stage_in]], constant uchar *data [[buffer(2)]],
                              constant float4 &viewport [[buffer(3)]]) {
    float2 res = viewport.xy, px = in.position.xy;
    Cam k = makeCam(res);
    float3 rd0 = camRay(k, px);
    float3 nSum = 0.0, rSum = 0.0;
    float zSum = 0.0, aoSum = 0.0, a2Sum = 0.0, wearSum = 0.0, frostSum = 0.0;
    int hits = 0;
    for (int i = 0; i < AA_N; ++i) {
        float fi = float(i);
        float rr = AA_SIGMA * sqrt(-2.0 * log(1.0 - (fi + 0.5) / float(AA_N)));
        float ang = fi * 2.39996;
        CoinSurf s;
        float z;
        if (traceCoin(k.pos, camRay(k, px + float2(cos(ang), sin(ang)) * rr), k.f, data, s, z)) {
            float a = s.rough * s.rough;
            nSum += s.n; rSum += reflect(rd0, s.n);
            zSum += z; aoSum += s.ao; a2Sum += a * a; wearSum += s.wear; frostSum += s.frost;
            hits++;
        }
    }
    GOut o;
    o.g0 = float4(0.0, 0.0, 0.0, 1.0);
    o.g1 = float4(0.5, 0.0, 0.0, 0.0);
    if (hits > 0) {
        float inv = 1.0 / float(hits);
        float3 n = normalize(nSum);
        // Spread of reflected directions across the footprint, per tangent axis (radians). Lighting widens
        // each lobe by it, so a highlight on a tight curve is integrated over the pixel, not point-sampled.
        float3 rAvg = rSum * inv;
        float cap = AA_CAP * clamp(k.f / 4600.0, 0.15, 1.0);
        float spread = min(AA_GAIN * sqrt(max(0.0, 1.0 - dot(rAvg, rAvg)) * 0.5), cap);
        float wear = wearSum * inv;
        o.g0 = float4(n.x, n.y, zSum * inv, aoSum * inv * (1.0 - 0.07 * wear));
        o.g1 = float4(sqrt(sqrt(a2Sum * inv)), float(hits) / float(AA_N), sqrt(min(spread, 1.0)), frostSum * inv);
    }

    // Table: honed basalt, softly defocused with distance from the seal.
    float3 rd = camRay(k, px);
    float t = -k.pos.z / rd.z;
    float2 tp = (k.pos + rd * t).xy;
    float span = min(res.y, res.x / 1.45);
    float pixelWorld = t / k.f;
    float coc = span * 0.0042 * abs(t - CAM_DIST) / t;
    float2 uv = tp * 0.30 + float2(0.37, 0.61);
    float radius = (0.6 * pixelWorld / max(-rd.z, 0.25) + coc * pixelWorld) * 0.30;
    float acc = 0.0;
    for (int i = 0; i < 12; ++i) {
        float ang = float(i) * 2.39996, rr = sqrt((float(i) + 0.5) / 12.0);
        acc += tex(data, SLATE_OFF, SLATE_N, uv + float2(cos(ang), sin(ang)) * rr * radius);
    }
    float sl = acc / 12.0;
    float e = max(radius, 1.0 / SLATE_N);
    float sx = tex(data, SLATE_OFF, SLATE_N, uv + float2(e, 0)) - tex(data, SLATE_OFF, SLATE_N, uv - float2(e, 0));
    float sy = tex(data, SLATE_OFF, SLATE_N, uv + float2(0, e)) - tex(data, SLATE_OFF, SLATE_N, uv - float2(0, e));
    float2 sn = -float2(sx, sy) * 0.35 / (1.0 + radius * SLATE_N * 0.5);
    o.g2 = float4(sl, sn * 0.5 + 0.5, tex(data, SLATE_OFF, SLATE_N, uv * 0.23 + 0.11));
    return o;
}

// ---------------------------------------------------------------------------------------------------
// Lighting

struct Light { float3 c; float3 u; float3 v; float2 hs; float3 L; };

Light makeLight(float az, float el, float dist, float2 hs, float3 L) {
    float3 n = float3(cos(el) * cos(az), cos(el) * sin(az), sin(el));
    Light l;
    l.c = n * dist;
    l.u = normalize(cross(float3(0, 0, 1), n));
    l.v = cross(n, l.u);
    l.hs = hs;
    l.L = L;
    return l;
}

float erfA(float x) { x = clamp(x, -3.0, 3.0); return tanh(1.1283792 * x + 0.1009140 * x * x * x); }

float boxConv(float x, float h, float s) {
    float k = 0.70710678 / s;
    return 0.5 * (erfA((h - x) * k) + erfA((h + x) * k));
}

// Fraction of a Gaussian lobe (angular sigma) around R covered by the softbox, seen from P. dRx and dRy are
// the change of the reflection to the neighbouring pixels: projected into the light's plane they widen the
// lobe per axis, so the edge of a light's reflection is spread over about a pixel even where the cached
// reflection turns quickly from one pixel to the next (fillets, rounded rims).
constant float AA_VAR = 0.25;   // reconstruction filter variance, px^2
constant float AA_MAX = 0.10;   // added variance clamp
constant float AA_RATE0 = 0.12; // reflection turn per pixel (rad) below which no widening is added
constant float AA_EDGE = 0.15;  // reflection turn to a neighbour (rad) that marks an edge pixel for shading resolve

float lightCov(float3 R, float3 P, Light l, float sigma, float3 dRx, float3 dRy) {
    float3 toC = l.c - P;
    float dist = length(toC);
    float3 D = toC / dist;
    float cs = dot(R, D);
    if (cs <= 0.04) return 0.0;
    float2 g = float2(dot(R, l.u), dot(R, l.v)) / cs;
    float2 gx = (float2(dot(dRx, l.u), dot(dRx, l.v)) - g * dot(dRx, D)) / cs;
    float2 gy = (float2(dot(dRy, l.u), dot(dRy, l.v)) - g * dot(dRy, D)) / cs;
    float2 s = sqrt(sigma * sigma + min(AA_VAR * (gx * gx + gy * gy), AA_MAX));
    float2 h = l.hs / dist;
    float c = boxConv(g.x, h.x, s.x) * boxConv(g.y, h.y, s.y);
    c *= 1.0 + 0.12 * clamp(g.y / h.y, -1.0, 1.0);
    return c * smoothstep(0.04, 0.3, cs);
}

float lightCov(float3 R, float3 P, Light l, float sigma) { return lightCov(R, P, l, sigma, float3(0.0), float3(0.0)); }

// Dark studio, plus a dim graded flag hung where the mirror field looks, so the field reads as a
// rich gradient rather than dead black.
float3 room(float3 R) {
    float up = R.z;
    float3 ceil = float3(0.020, 0.019, 0.018), hor = float3(0.0065, 0.006, 0.0056), flo = float3(0.0026, 0.0024, 0.0022);
    float3 c = up > 0.0 ? mix(hor, ceil, smoothstep(0.0, 0.85, up)) : mix(hor, flo, smoothstep(0.0, 0.2, -up));
    float flag = smoothstep(0.52, 0.86, up) * smoothstep(0.05, 0.65, R.y) * (1.0 - smoothstep(0.86, 0.97, up));
    return c + float3(0.010, 0.0095, 0.009) * flag;
}

float2 envBRDF(float rough, float NoV) {
    const float4 c0 = float4(-1.0, -0.0275, -0.572, 0.022);
    const float4 c1 = float4(1.0, 0.0425, 1.04, -0.04);
    float4 r = rough * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    return float2(-1.04, 1.04) * a004 + r.zw;
}

// Soft shadow of the seal's cylinder on the table for a light.
float coinShadow(float2 p, Light l) {
    float3 toC = l.c - float3(p, 0.0);
    float dist = length(toC);
    float3 Ld = toC / dist;
    float hc = H_WALL + 0.012;
    float2 m = Ld.xy * hc / max(Ld.z, 0.05);
    float2 pa = -p;
    float t = clamp(dot(pa, m) / max(dot(m, m), 1e-6), 0.0, 1.0);
    float dseg = length(p + m * t);
    float w = 0.003 + max(l.hs.x, l.hs.y) / dist * hc / max(Ld.z, 0.1) * 0.8;
    return smoothstep(1.0 - w, 1.0 + w, dseg);
}

// Honeycomb grid on the key and overhead: a pool of light on the slate that falls off to the frame edges.
float pool(float3 P, Light l, float inner, float outer) {
    float3 axis = normalize(float3(0.0, -0.35, 0.0) - l.c);
    float c = dot(normalize(P - l.c), axis);
    return mix(0.16, 1.0, smoothstep(cos(outer), cos(inner), c));
}

struct Rig { Light l[5]; Light sun; float blind; float frameX; };

Rig makeRig(float time) {
    Rig rig;
    // Each light moves on its own period, so the highlights never fall into an obvious loop.
    float ph = 2.0 * PI * fract(time / 64.0);
    float az = (90.0 + 46.0 * sin(ph)) * PI / 180.0;
    float el = (47.0 + 7.0 * sin(2.0 * ph + 0.6)) * PI / 180.0;
    float sAz = (168.0 + 14.0 * sin(2.0 * PI * fract(time / 47.0))) * PI / 180.0;
    float sEl = (26.0 + 5.0 * sin(2.0 * PI * fract(time / 71.0) + 1.1)) * PI / 180.0;
    float kAz = (14.0 + 12.0 * sin(2.0 * PI * fract(time / 59.0) + 2.3)) * PI / 180.0;
    rig.l[0] = makeLight(az, el, 6.5, float2(0.28, 1.2), float3(10.0, 9.7, 9.2));                       // key strip softbox
    rig.l[1] = makeLight(sAz, sEl, 6.0, float2(0.2, 1.5), float3(3.4, 3.6, 3.9)); // strip
    rig.l[2] = makeLight(kAz, 16.0 * PI / 180.0, 6.0, float2(0.25, 1.1), float3(2.0, 2.0, 2.0)); // kicker
    rig.l[3] = makeLight(-90.0 * PI / 180.0, 60.0 * PI / 180.0, 9.0, float2(2.6, 1.2), float3(0.42, 0.41, 0.40)); // fill card
    rig.l[4] = makeLight(100.0 * PI / 180.0, 76.0 * PI / 180.0, 7.0, float2(2.0, 2.0), float3(1.1, 1.08, 1.05));  // overhead diffuser
    // Low window light through venetian blinds; the slats drift as if the sun were moving.
    rig.sun = makeLight(152.0 * PI / 180.0, 31.0 * PI / 180.0, 40.0, float2(0.9, 0.9), float3(470.0, 450.0, 415.0));
    rig.blind = fract(time / 48.0);
    rig.frameX = 0.55 * sin(2.0 * PI * fract(time / 150.0));
    return rig;
}

// Fraction of window light reaching P through the blinds (soft slat edges, soft window frame).
float blinds(float3 P, Rig rig) {
    float3 Ls = normalize(rig.sun.c);
    float3 uW = normalize(cross(float3(0, 0, 1), Ls)), vW = cross(Ls, uW);
    float y = dot(P, vW), x = dot(P, uW);
    float f = fract(y / 0.42 + rig.blind);
    float open = smoothstep(0.0, 0.11, f) * (1.0 - smoothstep(0.50, 0.61, f));
    float frame = smoothstep(-0.45, 0.45, 1.75 - abs(x - rig.frameX - 0.35)) * smoothstep(-0.5, 0.5, 1.45 - abs(y - 0.15));
    return open * frame;
}

void basis(float3 n, thread float3 &t, thread float3 &b) {
    t = normalize(abs(n.z) < 0.9 ? cross(n, float3(0, 0, 1)) : cross(n, float3(1, 0, 0)));
    b = cross(n, t);
}

// Sparse mirror micro-facets (bead-blast pits, mica flecks): each cell may hold one tiny facet with its
// own orientation, which flashes when a softbox passes through its reflection. Deterministic per cell,
// energy-scaled by the pixel footprint so small renders do not sparkle harder than large ones.
float3 glints(float2 q, float3 P, float3 N, float3 V, float cell, float spread, float density, float pw,
              Rig rig, int lights, float shadowed) {
    float2 c = floor(q / cell);
    if (hash12(c * 1.37 + 11.1) > density) return float3(0.0);
    float2 j = float2(hash12(c + 3.7), hash12(c + 9.1));
    float2 centre = (c + 0.25 + 0.5 * j) * cell;
    float size = cell * 0.2;
    float foot = max(size, pw * 1.3);
    float d = length(q - centre);
    float spot = exp(-d * d / (foot * foot)) * min(1.0, (size * size) / (foot * foot));
    if (spot < 1e-3) return float3(0.0);
    float3 t, b;
    basis(N, t, b);
    float2 r2 = float2(hash12(c + 5.3), hash12(c + 17.9)) * 2.0 - 1.0;
    float3 nG = normalize(N + (t * r2.x + b * r2.y) * spread);
    float3 R = reflect(-V, nG);
    float3 L = float3(0.0);
    for (int i = 0; i < lights; ++i) {
        float sh = shadowed > 0.5 ? coinShadow(P.xy, rig.l[i]) : 1.0;
        L += rig.l[i].L * lightCov(R, P, rig.l[i], 0.012) * sh;
    }
    return L * spot;
}

float3 shadeTable(float3 P, float3 N, float3 V, float albedoT, float gloss, float pw, Rig rig) {
    float q = max(length(P.xy) - 1.0, 0.0);
    float ao = (1.0 - 0.72 * exp(-q / 0.010)) * (1.0 - 0.22 * exp(-q / 0.10));
    float3 albedo = float3(0.030, 0.027, 0.0245) * (0.62 + 0.76 * albedoT);
    float rough = 0.66 + 0.12 * (gloss - 0.5);
    float NoV = max(dot(N, V), 1e-3);
    float3 R = reflect(-V, N);
    float sigma = rough * rough * 0.9 + 0.002;
    float3 diff = albedo * room(float3(0, 0, 1)) * 1.4;
    float3 spec = room(R);
    float2 dir2 = P.xy / max(length(P.xy), 1e-4);
    for (int i = 0; i < 5; ++i) {
        Light l = rig.l[i];
        float3 toC = l.c - P;
        float dist = length(toC);
        float3 D = toC / dist;
        float omega = 4.0 * l.hs.x * l.hs.y / (dist * dist) * saturate(dot(D, normalize(l.c)));
        float sh = coinShadow(P.xy, l);
        float gridded = i == 0 ? pool(P, l, 0.16, 0.62) : i == 4 ? pool(P, l, 0.22, 0.70) * 1.35 : 1.0;
        float3 E = l.L * omega * gridded;
        diff += albedo / PI * E * saturate(dot(N, D)) * sh;
        spec += l.L * gridded * lightCov(R, P, l, sigma) * sh;
        // Light thrown back off the polished edge lands in a soft crescent on the lit side.
        if (i < 3) {
            float face = saturate(dot(dir2, normalize(D.xy)));
            diff += albedo / PI * E * 0.9 * face * face * exp(-q / 0.07) * step(1e-4, q);
        }
    }
    {
        Light l = rig.sun;
        float3 D = normalize(l.c - P);
        float lit = blinds(P, rig) * coinShadow(P.xy, l);
        float omega = 4.0 * l.hs.x * l.hs.y / dot(l.c - P, l.c - P);
        diff += albedo / PI * l.L * omega * saturate(dot(N, D)) * lit;
        spec += l.L * lightCov(R, P, l, sigma) * lit;
    }
    float2 ab = envBRDF(rough, NoV);
    float3 col = (diff + spec * (0.04 * ab.x + ab.y)) * ao;
    return col;
}

float3 shadeCoin(float3 P, float3 N, float3 V, float3 dRx, float3 dRy, float rough, float spread, float ao, float frost,
                 float pw, Rig rig) {
    float NoV = max(dot(N, V), 1e-4);
    float3 R = reflect(-V, N);
    float a = rough * rough;
    float sigma = length(float2(a * 0.9 + 0.0015, spread));
    float3 rad = room(R);
    for (int i = 0; i < 5; ++i) rad += rig.l[i].L * lightCov(R, P, rig.l[i], sigma, dRx, dRy);
    float sunLit = blinds(P, rig);
    rad += rig.sun.L * lightCov(R, P, rig.sun, sigma, dRx, dRy) * sunLit;
    float3 F0 = float3(0.72, 0.69, 0.63) * (1.0 - 0.08 * frost);
    // Bead-blasting scatters some light broadly, so the frost also answers lights outside its lobe.
    float3 E = float3(0.0);
    for (int i = 0; i < 5; ++i) {
        float3 toC = rig.l[i].c - P;
        float d2 = dot(toC, toC);
        E += rig.l[i].L * (4.0 * rig.l[i].hs.x * rig.l[i].hs.y / d2) * saturate(dot(N, toC * rsqrt(d2)));
    }
    {
        float3 toC = rig.sun.c - P;
        float d2 = dot(toC, toC);
        E += rig.sun.L * (4.0 * rig.sun.hs.x * rig.sun.hs.y / d2) * saturate(dot(N, toC * rsqrt(d2))) * sunLit;
    }
    float3 frostDiffuse = F0 * 0.24 * frost * E / PI;
    float2 ab = envBRDF(rough, NoV);
    float specOcc = mix(1.0, ao, 0.85) * saturate(0.4 + 0.6 * ao + NoV * 0.2);
    float3 col = rad * (F0 * ab.x + ab.y) * specOcc + frostDiffuse * ao;
    // Bead-blast sparkle on the frosted relief.
    if (frost > 0.05) col += glints(P.xy, P, N, V, 0.0045, 0.38, 0.35, pw, rig, 1, 0.0) * F0 * 0.30 * frost * ao;
    return col;
}

// Halation: the brightest reflection, the softbox in the mirror field, veils its surroundings slightly.
float3 fieldGlare(float3 ro, float3 rd, Rig rig) {
    float t = (T_BASE + 0.006 - ro.z) / rd.z;
    float3 P = ro + rd * t;
    float r = length(P.xy);
    float mask = 1.0 - smoothstep(0.55, 0.95, r);
    if (mask <= 0.0) return float3(0.0);
    float2 grad = -P.xy * (min(r, R_FIELD) / max(r, 1e-4)) * (2.0 * DISH / (R_FIELD * R_FIELD));
    float3 R = reflect(rd, normalize(float3(-grad, 1.0)));
    Light l = rig.l[0];
    float c = 0.8 * lightCov(R, P, l, 0.025) + 0.2 * lightCov(R, P, l, 0.07);
    return l.L * c * mask * mask;
}

float3 tonemap(float3 c) {
    c *= 1.9;
    float L = dot(c, float3(0.2126, 0.7152, 0.0722));
    float Lw = 7.0;
    float Ld = L * (1.0 + L / (Lw * Lw)) / (1.0 + L);
    float3 o = c * (Ld / max(L, 1e-6));
    return mix(o, float3(Ld), smoothstep(0.7, 1.0, Ld) * 0.6);
}

// Cached coin normal at a pixel; ok is false where the pixel is mostly table.
float3 cachedNormal(texture2d<float> g0t, texture2d<float> g1t, sampler sm, float2 p, thread bool &ok) {
    float2 n = g0t.sample(sm, p).xy;
    ok = g1t.sample(sm, p).y > 0.5;
    return normalize(float3(n, sqrt(saturate(1.0 - dot(n, n)))));
}

// Change of the cached reflection per pixel along one screen axis: a central difference of the smoothly
// filtered cache, falling back to one side next to the table.
// turn returns the larger one-sided change, which also sees a one-pixel crest or trough.
float3 reflectionStep(texture2d<float> g0t, texture2d<float> g1t, sampler sm, float2 px, float2 step, float3 rd, float3 R,
                      thread float &turn) {
    bool okP, okM;
    float3 rP = reflect(rd, cachedNormal(g0t, g1t, sm, px + step, okP));
    float3 rM = reflect(rd, cachedNormal(g0t, g1t, sm, px - step, okM));
    turn = max(okP ? length(rP - R) : 0.0, okM ? length(R - rM) : 0.0);
    float3 d = okP && okM ? 0.5 * (rP - rM) : okP ? rP - R : okM ? R - rM : float3(0.0);
    // Only fast turns need it: resolved engraving turns slowly and keeps its crisp pattern.
    float m = length(d);
    return d * max(0.0, 1.0 - AA_RATE0 / max(m, 1e-6));
}

// Coin shading at another pixel straight from the cache.
float3 coinAt(texture2d<float> g0t, texture2d<float> g1t, sampler sm, Cam k, float2 p, float2 scale,
              float3 dRx, float3 dRy, Rig rig) {
    float4 g0 = g0t.sample(sm, p), g1 = g1t.sample(sm, p);
    float3 rd = camRay(k, p);
    float t = (g0.z - k.pos.z) / rd.z;
    float3 P = k.pos + rd * t;
    float3 N = normalize(float3(g0.xy, sqrt(saturate(1.0 - dot(g0.xy, g0.xy)))));
    float pw = t / k.f * max(scale.x, 1.0);
    return shadeCoin(P, N, -rd, dRx, dRy, g1.x, g1.z * g1.z, g0.w, g1.w, pw, rig);
}

float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

float3 toSrgb(float3 c) { return select(1.055 * pow(c, 1.0 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }
float3 toLinear(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }

fragment float4 fragment_main(VOut in [[stage_in]], constant float &time [[buffer(0)]],
                              constant float4 &viewport [[buffer(3)]],
                              texture2d<float> g0t [[texture(0)]], texture2d<float> g1t [[texture(1)]],
                              texture2d<float> g2t [[texture(2)]]) {
    constexpr sampler sm(coord::pixel, filter::linear, address::clamp_to_edge);
    float2 scale = viewport.xy / viewport.zw;
    float2 px = in.position.xy * scale;
    float4 g0 = g0t.sample(sm, px), g1 = g1t.sample(sm, px), g2 = g2t.sample(sm, px);
    Cam k = makeCam(viewport.xy);
    float3 rd = camRay(k, px);
    Rig rig = makeRig(time);
    float cov = g1.y;
    float3 col = float3(0.0);
    if (cov < 0.999) {
        float t = -k.pos.z / rd.z;
        float3 P = k.pos + rd * t;
        float2 sn = g2.yz * 2.0 - 1.0;
        float3 N = normalize(float3(sn, 1.0));
        float pw = t / k.f * max(scale.x, 1.0);
        col += (1.0 - cov) * shadeTable(P, N, -rd, g2.x, g2.w, pw, rig);
    }
    if (cov > 0.001) {
        float t = (g0.z - k.pos.z) / rd.z;
        float3 P = k.pos + rd * t;
        float3 N = normalize(float3(g0.xy, sqrt(saturate(1.0 - dot(g0.xy, g0.xy)))));
        float3 R = reflect(rd, N);
        // Small previews keep their crisp mirror look, as with the cached spread cap.
        float aaScale = clamp(k.f / 4600.0, 0.15, 1.0);
        float turnX, turnY;
        float3 dRx = reflectionStep(g0t, g1t, sm, px, float2(scale.x, 0.0), rd, R, turnX) * aaScale;
        float3 dRy = reflectionStep(g0t, g1t, sm, px, float2(0.0, scale.y), rd, R, turnY) * aaScale;
        float pw = t / k.f * max(scale.x, 1.0);
        float3 c = shadeCoin(P, N, -rd, dRx, dRy, g1.x, g1.z * g1.z, g0.w, g1.w, pw, rig);
        // Edge pixels (the reflection turns sharply to a neighbour): where a chamfer and fillet shrink to
        // a pixel each, no single normal can shade them, so the lit result is resolved over this pixel and
        // its eight neighbours with a 3x3 tent, in a range-compressed space so bright lines do not bloom.
        if (cov > 0.999 && max(turnX, turnY) * aaScale > AA_EDGE) {
            float3 acc = c / (1.0 + luma(c)) * 0.25;
            float wsum = 0.25;
            for (int j = -1; j <= 1; ++j) {
                for (int i = -1; i <= 1; ++i) {
                    if (i == 0 && j == 0) continue;
                    float2 q = px + float2(i, j) * scale;
                    if (g1t.sample(sm, q).y < 0.999) continue;
                    float w = (i == 0 || j == 0) ? 0.125 : 0.0625;
                    float3 cq = coinAt(g0t, g1t, sm, k, q, scale, dRx, dRy, rig);
                    acc += cq / (1.0 + luma(cq)) * w;
                    wsum += w;
                }
            }
            acc /= wsum;
            c = acc / max(1.0 - luma(acc), 1e-3);
        }
        col += cov * c;
    }
    col += fieldGlare(k.pos, rd, rig) * 0.016;
    float2 uv = px / viewport.xy;
    col *= 1.0 - 0.24 * smoothstep(0.3, 1.25, length((uv - float2(0.40, 0.5)) * float2(1.0, 1.3)));
    float3 s = toSrgb(saturate(tonemap(col)));
    float2 ip = floor(px);
    float grain = hash12(ip) - 0.5, dither = hash12(ip + 71.3) - hash12(ip + 19.1);
    s += grain * 0.010 * (1.0 - s) + dither * (0.9 / 255.0);
    return float4(toLinear(saturate(s)), 1.0);
}
