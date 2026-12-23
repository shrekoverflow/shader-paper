// Perspectives • Belisarius in cut, silvered glass
#include <metal_stdlib>
using namespace metal;

struct Vertex { float4 position [[position]]; float2 uv; };
vertex Vertex vertex_main(uint i [[vertex_id]]) {
    float2 uv = float2((i << 1u) & 2u, i & 2u);
    return { float4(uv * 2 - 1, 0, 1), float2(uv.x, 1 - uv.y) };
}

// Coordinates on the glass, in a 1000-unit high study. Clockwise cuts.
// Each side may bow out (+) or in (-) by a signed distance at its midpoint.
// Q and T take the corners, the bows in edge order, then depth (positive
// towards the viewer), opacity, glass tint and the relief on that piece.
enum Tint { pearl, fog, slate, ink, tide, pool, steel, silver, smoke, denim, mist };
enum Relief { plain, gaze, sleep, farEye, bridge, profile, mouth, lip, beard,
              shell, scales, clasp, orbit, ridge };
struct Piece {
    float2 a,b,c,d;
    float4 bow;
    float z, opacity;
    Tint tint;
    Relief relief;
};
#define Q(a,b,c,d,e,f,g,h,i,j,k,l,z,o,t,r) {{a,b},{c,d},{e,f},{g,h},{i,j,k,l},z,o,t,r}
#define T(a,b,c,d,e,f,i,j,k,z,o,t,r) Q(a,b,c,d,e,f,e,f,i,j,0,k,z,o,t,r)
constant Piece pieces[] = {
    // Outer reflections and the broken sweep behind the head.
    Q(308,790, 712,114, 647,450, 410,649, 91,0,40,0, -356,.37,fog,plain),
    T(486,520, 534,64, 763,315, 12,-38,25, -218,.44,pearl,plain),
    Q(623,260, 650,-169, 958,54, 801,272, 0,-64,0,54, -250,.64,mist,plain),
    Q(1015,34, 1298,-135, 1348,345, 1239,461, 0,32,0,34, -310,.81,tide,plain),
    Q(1242,313, 1725,-105, 1571,179, 1312,449, 69,0,34,0, -165,.68,pool,plain),
    Q(1244,535, 1668,157, 1910,159, 1350,604, 32,0,-75,0, -265,.78,slate,plain),
    T(1283,717, 1470,218, 1544,524, -24,38,78, -193,.53,silver,plain),
    Q(90,1090, 623,426, 801,389, 433,910, 107,0,-60,0, -219,.66,pool,plain),
    Q(305,796, 697,198, 763,354, 567,611, 110,0,-44,0, -126,.49,fog,plain),
    Q(486,697, 624,269, 760,172, 603,604, 31,0,-47,0, -76,.72,steel,plain),
    T(549,421, 516,733, 242,816, 32,0,-70, -33,.46,pearl,plain),

    // The neck, nape and the far side of the cuirass.
    Q(688,315, 1134,116, 1203,537, 885,730, 112,57,27,-34, -197,.93,ink,plain),
    Q(711,542, 1103,391, 1084,814, 802,852, -34,0,13,32, -104,.94,tide,plain),
    T(783,569, 1105,490, 949,802, 35,-25,-24, -7,.81,slate,plain),
    Q(1093,508, 1395,353, 1268,643, 1053,810, -24,0,12,26, -119,.79,ink,plain),
    Q(927,759, 1229,448, 1153,772, 1016,913, 46,0,-34,0, -49,.78,pool,plain),
    T(1007,566, 1125,811, 862,731, 0,27,0, 37,.75,silver,plain),
    Q(1133,793, 1592,514, 2030,619, 1410,823, 78,0,-74,0, -105,.82,tide,plain),

    // Vault and crest. The first edge of a cut catches the long reflection.
    Q(566,409, 864,-139, 1088,-99, 772,220, 103,0,59,0, -112,.84,tide,plain),
    Q(684,216, 1048,-157, 1087,145, 848,203, 105,0,0,0, -73,.86,slate,plain),
    T(670,277, 780,-138, 878,136, 28,-35,43, 23,.64,fog,plain),
    Q(926,131, 1182,-102, 1347,303, 1164,173, 36,55,45,0, -61,.91,ink,plain),
    Q(903,134, 1044,-36, 1314,263, 1164,180, 28,92,-34,0, 39,.76,silver,ridge),
    T(810,176, 962,-160, 930,188, -23,8,8, 105,.78,pool,plain),
    Q(603,317, 863,74, 1141,85, 766,220, 61,28,-36,0, 11,.74,pearl,ridge),
    T(990,216, 1104,-146, 1120,99, 0,0,-18, 166,.56,smoke,plain),

    // Planes underneath the two expressions.
    Q(710,292, 794,152, 1059,304, 829,528, 24,0,13,54, -83,.92,silver,plain),
    Q(818,503, 946,199, 1034,293, 997,511, 0,0,0,38, -31,.83,ink,plain),
    Q(938,274, 1154,124, 1244,332, 1089,543, 26,17,35,0, -94,.91,slate,plain),
    T(875,534, 1038,240, 1052,473, 20,0,-13, 4,.85,smoke,plain),
    T(949,315, 988,107, 1124,149, 23,0,0, 43,.86,ink,plain),
    Q(1202,255, 1348,202, 1310,411, 1207,470, 32,12,0,-25, -45,.76,silver,shell),

    // Left-facing profile, the shut lid above it, and a second, returning gaze.
    Q(716,256, 803,224, 903,386, 760,341, 23,0,12,3, 31,.91,silver,gaze),
    T(636,347, 722,111, 764,257, 8,0,3, 93,.71,pearl,plain),
    Q(770,186, 973,148, 918,287, 808,247, 11,0,0,2, 49,.87,fog,sleep),
    Q(1004,226, 1181,138, 1142,254, 1048,321, 16,1,0,0, -8,.78,slate,farEye),
    T(1061,293, 1206,236, 1137,320, 10,0,0, 97,.57,pearl,plain),
    Q(681,437, 754,295, 802,411, 716,454, -5,0,6,8, 72,.93,silver,bridge),
    T(767,316, 901,364, 818,471, -4,0,2, -4,.70,silver,plain),
    T(799,460, 927,249, 870,422, -12,2,0, 102,.82,pearl,plain),
    Q(879,402, 1023,327, 993,466, 917,511, 0,0,0,0, 59,.75,fog,plain),
    Q(1072,361, 1161,255, 1215,402, 1130,450, 0,-6,0,0, -13,.82,fog,profile),
    T(999,392, 1136,280, 1104,460, 0,0,0, 30,.77,pool,plain),
    T(1121,370, 1204,257, 1216,390, -12,0,1, -22,.73,smoke,plain),
    Q(1024,554, 1178,394, 1145,479, 1050,537, 0,8,0,0, 22,.83,silver,lip),
    T(1189,511, 1266,329, 1320,448, 0,-12,0, 79,.60,fog,plain),

    // Moustache, lips, cheek and the underside of the jaw.
    Q(723,449, 840,430, 924,540, 731,522, 8,0,-18,6, 58,.92,ink,beard),
    Q(741,518, 881,482, 792,566, 747,582, 0,1,0,6, -12,.83,smoke,mouth),
    Q(754,583, 895,502, 1040,539, 813,675, 13,0,36,17, -5,.87,slate,plain),
    T(813,592, 1073,443, 989,571, 0,0,19, 39,.81,pearl,plain),
    T(802,655, 932,591, 865,717, 14,0,0, 84,.73,denim,plain),
    T(697,539, 790,497, 706,680, 0,-7,0, -18,.76,tide,plain),

    // The shoulder. Rows of chased metal, broken by the outer bands.
    Q(108,1200, 549,709, 856,617, 622,1150, 77,15,-65,0, -95,.89,ink,plain),
    Q(367,1122, 572,749, 805,656, 711,974, 24,12,0,0, -21,.95,slate,scales),
    Q(544,1123, 780,774, 1156,729, 1001,1008, 46,32,0,0, -64,.90,tide,plain),
    Q(439,1215, 893,767, 1223,729, 740,1149, 94,41,-85,0, 19,.83,fog,ridge),
    Q(575,1196, 1375,676, 1783,700, 1021,1162, 125,24,-109,0, -14,.94,ink,plain),
    Q(696,1138, 1444,710, 1890,792, 1054,1116, 97,35,-88,0, 71,.88,tide,ridge),
    Q(887,1054, 1298,766, 1726,824, 1223,945, 67,27,-64,0, 125,.75,pool,plain),
    Q(1086,754, 1332,651, 1390,899, 1152,1004, 18,20,0,0, 71,.74,steel,clasp),
    T(1191,856, 1724,883, 1800,1220, 23,0,-50, 212,.82,denim,plain),
    Q(80,1199, 476,684, 709,572, 317,1143, 92,0,-94,0, 45,.68,fog,ridge),

    // Out of focus cuts close to the lens.
    T(330,761, 667,347, 589,577, 52,0,0, 334,.57,pearl,plain),
    T(1289,712, 1644,176, 1528,527, 51,0,-18, 302,.57,mist,plain),
    T(858,111, 1010,-204, 1041,55, 15,0,0, 342,.55,silver,plain),
    T(824,832, 966,585, 961,735, 9,0,0, 226,.50,pearl,plain),
    Q(332,27, 1513,27, 1513,1170, 332,1170, 10,0,0,0, -20,.66,steel,orbit),

    // Brow, temple and reflected fragments of the surrounding planes.
    T(711,251, 841,216, 863,289, 12,0,-9, 88,.75,slate,plain),
    T(917,243, 1104,113, 1068,191, 36,0,2, 72,.83,denim,plain),
    T(934,407, 1214,139, 1093,327, -17,0,16, 53,.72,fog,ridge),
    T(1228,491, 1335,145, 1373,304, -4,0,-11, 137,.62,pool,plain),
    T(667,574, 866,318, 781,507, 0,0,-7, 135,.54,fog,plain),
    T(708,628, 934,480, 811,598, 0,0,6, 105,.62,silver,plain),
    T(906,513, 884,224, 957,404, 0,12,0, 69,.60,pearl,plain),
    T(1045,478, 1142,316, 1110,515, 14,0,-13, 112,.53,mist,plain),
    T(583,536, 679,366, 687,461, -9,0,0, 56,.62,slate,plain),
    T(780,626, 1102,505, 880,640, -15,0,13, 52,.64,tide,plain),
    Q(1182,705, 1722,329, 1812,358, 1407,605, 81,0,-44,0, 12,.78,pearl,ridge),
    Q(1275,433, 1697,-10, 1867,42, 1411,293, 73,0,-32,0, 25,.74,slate,plain),
    T(1238,636, 1354,420, 1330,563, 0,0,0, 149,.78,steel,plain),
    T(1204,708, 1556,479, 1422,630, 51,0,0, 32,.77,denim,plain),
    T(410,659, 621,179, 575,401, 52,0,-29, 82,.66,pearl,plain),
    Q(202,901, 480,559, 706,463, 325,828, 54,0,-68,0, 64,.66,fog,plain),
    T(478,800, 750,540, 629,717, 44,0,0, 43,.86,tide,plain),
    T(307,1002, 578,628, 424,910, 49,-35,13, 117,.83,steel,ridge),
    Q(564,1149, 915,807, 1225,769, 868,948, 89,9,-36,0, 103,.73,pearl,ridge),
    T(949,821, 1323,599, 1150,774, 60,0,0, 39,.62,slate,plain),
    T(1246,869, 1757,740, 1755,829, 42,0,-34, 82,.60,silver,ridge),
    // Long, nearly edge-on reflections between the larger cuts.
    T(362,622, 674,192, 565,387, 72,-11,-28, 38,.61,pool,ridge),
    T(1008,846, 1428,336, 1414,382, 113,0,-86, 67,.78,steel,ridge),
    T(502,937, 885,614, 788,712, 63,0,-40, 78,.59,pearl,ridge),
    T(870,401, 1006,112, 970,248, 22,0,-1, 104,.72,ink,plain),
    T(626,219, 974,21, 787,139, 49,-5,-3, 47,.57,steel,ridge),
    T(818,711, 1178,526, 1033,631, 4,0,20, 178,.52,pearl,plain),
    T(1376,766, 1764,491, 1724,603, 66,0,-48, 127,.81,pool,ridge),
};
#undef T
#undef Q

// Widths include the local circle of confusion, also for interior details.
float ramp(float d, float w) { return smoothstep(-w,w,d); }
float sq(float x) { return x*x; }
float bell(float d, float r) { return exp2(-sq(d/r)); }
float line(float d, float r, float w) {
    return bell(d,sqrt(r*r+w*w*.36f)) * r/sqrt(r*r+w*w*.36f);
}
// The relief and the bevels share a silvery light. The deepest blue
// belongs to the thicker glass around the head and shoulders.
constant float3 silverLight = float3(.965,.976,.991);
float3 grey(float v) { return mix(float3(.043,.068,.103), silverLight,v); }

// A common optical construction with different foreshortening, sockets,
// lid arcs and gaze direction on the two open eyes.
float3 eye(float2 p, float w, bool far) {
    float2 q = far ? (p-float2(1105,240))*float2(-1.24,1.24) : p-float2(789,301);
    q.y -= q.x * (far ? -.064 : .238);
    float u = q.x/46;
    float upper = q.y + 9 - 11*sq(u+.06);
    float lower = q.y - 10 + 9*sq(u-.08);
    float inside = min(upper,-lower);
    float socket = q.y+28-6*sq(u+.13);
    float v = .74 + .17*ramp(socket,48+w) - .52*bell(socket-4,19+w)
        - .28*bell(lower-3,11+w) + .13*line(lower-7,3,w)
        - .13*line(lower-13,1.3,w)*bell(u+.18,.89);
    v += .09*ramp(-socket-7,7+w) - .20*line(upper+8,2.5,w);
    v -= .16*line(socket+4,3,w)*bell(u+.12,1);
    v -= .21*ramp(-q.x-29+.4*q.y,25+w);
    float3 c = grey(saturate(v));
    float2 r = q - (far ? float2(1,-5) : float2(-13,-5));
    float radius = length(r);
    float3 white = grey(.32+.54*ramp(upper-8,14+w) - .21*abs(u));
    float3 irisColor = mix(float3(.065,.088,.116),float3(.382,.472,.548),
        ramp(r.y-6,12+w)*ramp(16-radius,5+w));
    irisColor = mix(irisColor,grey(.0),ramp(8-radius,w+1));
    irisColor += .68*line(length(r-float2(6,-2)),2.8,w);
    white = mix(white,irisColor,ramp(14-radius,w+.6));
    c = mix(c,white,ramp(inside,w+.5));
    c = mix(c,grey(.005),line(upper+1,2.2,w)*ramp(1.14-abs(u),.18+w*.01));
    c += .13*line(lower-1,1.1,w)*bell(u,.65);
    return c * (far ? float3(.65,.71,.775) : float3(.974));
}

float3 nose(float2 p, float w, bool right) {
    float2 q = right ? (p-float2(1215,402))*float2(-1.1,1) : p-float2(681,437);
    float k = q.x + q.y*(right ? .33 : .48);
    float side = k-39 + .16*q.y;
    float v = .76+.19*bell(k-13,25) - .36*ramp(side,10+w)
        +.25*ramp(side-29,30+w);
    float wing = length((q-float2(74,-14))*float2(.89,1.1))-33;
    v += .19*line(wing+14,15,w) - .095*line(wing-2,6,w)*ramp(q.x-75,19+w);
    float base = q.y+1 + .08*q.x - .003*sq(q.x-51);
    v -= .29*ramp(base,4+w) + .10*line(base-6,13,w);
    v += .12*line(base+5,5,w);
    float nostril = max(abs(base-3+.003*sq(q.x-56))-4.5+.009*sq(q.x-54),abs(q.x-54)-22);
    return grey(mix(saturate(v),.09f,ramp(-nostril,1.6+w))) * .966;
}

float3 lips(float2 p, float w, bool right) {
    float2 q = right ? (p-float2(1162,452))*float2(-1,1) : p-float2(741,536);
    float x = q.x;
    float seam = q.y + 2.7*bell(x-25,13)-.05*x;
    float v = .71 - .25*bell(seam+8,8+w) - .19*bell(seam-22,9+w)
        + .21*line(seam-10,7,w) + .12*ramp(seam-29,9+w);
    v = mix(v,.045f,line(seam,2.1,w)*ramp(65-x,22+w));
    v -= .26*ramp(x-45+q.y*.42,21+w);
    return grey(saturate(v))*.911;
}

// Alternating rows of small convex plates. The light catches the rolled
// bottom edge of each scale and falls off into the overlap above.
float3 lamellae(float2 p, float w) {
    float2 q = p-float2(595,790);
    float2 grid = float2(.90*q.x-.44*q.y,.44*q.x+.90*q.y);
    grid.x += grid.y*.78;
    // Layer the bottom of a row over the next one. Work across the cell
    // boundaries as well so the highlights filter through the same lens.
    float y = grid.y/64;
    float row = floor(y+.18);
    float v = .07;
    for (int i=1; i>=-1; --i) {
        float j = row+i;
        float x = fract(grid.x/81+.5*j)-.5;
        float d = (1-y+j-.36*sq(2*x))*64;
        float seam = (.5-abs(x))*81;
        float l = .14+.58*ramp(39-d,46+w) + .18*sin(6.28*x)
                 +.13*line(d-12,11,w) + .19*line(d-1.5,1.4,w)
                 -.19*line(d-54,12,w) - .30*line(seam,1.4,w);
        v = mix(v,l,ramp(d,w*1.28));
    }
    return grey(saturate(v))*float3(.945,.962,.985);
}

float3 carving(Relief kind, float2 p, float w, float3 c) {
    switch (kind) {
        case gaze: case farEye: return eye(p,w,kind==farEye);
        case bridge: case profile: return nose(p,w,kind==profile);
        case mouth: case lip: return lips(p,w,kind==lip);
        case sleep: {
            float2 q = p-float2(873,221);
            float lid = q.y - 20 + .0057*q.x*q.x + .12*q.x;
            float v = .83 - .64*ramp(-lid-30,33+w) - .34*ramp(lid,6+w)
                + .35*ramp(lid-16,15+w) - .35*line(lid,2.3,w) - .17*line(lid-5,6,w);
            return grey(saturate(v))*.93;
        }
        case beard: {
            float2 q = p-float2(781,447);
            float k = q.x-.48*q.y-.003*q.y*q.y;
            float d = q.y-50-.004*sq(q.x-12);
            float v = .06+.19*bell(d+24,23)
                +.075*cos(k*.22+1.3*sin(.068*k))*bell(w,9)
                +.08*bell(k+15,18)
                -.10*ramp(d+15,12+w);
            return mix(c,grey(v),.81f);
        }
        case shell: {
            float2 q = p-float2(1261,323);
            float d = length(float2(q.x+.26*q.y,q.y*.76));
            float v = .72-.49*ramp(37-d,4+w)+.17*line(d-48,8,w)
                +.31*line(d-27,10,w)*ramp(-q.x,21+w) - .24*ramp(q.y+18,47+w)
                +.31*ramp(q.x+.47*q.y-2,5+w)*bell(d,36);
            return mix(c,grey(v),.79f);
        }
        case scales: return lamellae(p,w);
        case clasp: {
            float2 q = p-float2(1233,815);
            float d = length(q);
            float l = dot(q,float2(.67,.74))/max(1.f,d);
            float v = .42-.32*l+.18*line(d-94,4,w)-.35*line(d-82,5,w)
                +.32*line(d-77,2,w)+.17*line(d-98,2,w);
            v += .31*line(d-89,1,w) + .19*bell(l-.15,.13);
            return mix(c,grey(saturate(v))*float3(.83,.91,.974),.82f);
        }
        default: return c;
    }
}

// Each cut travels from shadow to light within one blue-grey family.
struct Glass { float3 shadow, highlight; };
constant Glass glass[] = {
    {{.558,.592,.624}, {.980,.990,1.00}},  // pearl
    {{.232,.284,.344}, {.933,.966,.988}},  // fog
    {{.055,.082,.133}, {.718,.777,.850}},  // slate
    {{.016,.030,.054}, {.264,.343,.447}},  // ink
    {{.025,.090,.160}, {.388,.574,.709}},  // tide
    {{.094,.246,.336}, {.755,.898,.970}},  // pool
    {{.190,.277,.354}, {.792,.875,.944}},  // steel
    {{.335,.365,.398}, {.943,.960,.976}},  // silver
    {{.204,.241,.310}, {.793,.852,.931}},  // smoke
    {{.108,.178,.306}, {.590,.724,.861}},  // denim
    {{.322,.371,.458}, {.883,.925,.974}},  // mist
};

float edge(float2 p, float2 a, float2 b, float bow) {
    float2 e=b-a, q=p-a;
    float inv = rsqrt(max(dot(e,e),1.f));
    // Continue along the tangent beyond either end of the parabolic cut.
    float t = dot(e,q)*inv*inv, u = saturate(t);
    float d = dot(q,float2(-e.y,e.x))*inv + 4*bow*(u*u + t*(1-2*u));
    return d*rsqrt(1+sq(4*bow*(1-2*u)*inv));
}

struct Layer { float z; float4 rgba; };
void deposit(thread Layer &front, thread Layer &next) {
    if (front.z < next.z) {
        Layer old = front;
        front = next;
        next = old;
    }
}

// A thin transition through each crossing avoids sudden order changes.
// Each neighbour attenuates a pane in proportion to how far in front it is.
float transmission(Layer sheet, float z) {
    return 1-sheet.rgba.a*ramp(sheet.z-z,16.f);
}
float4 visible(Layer x, Layer a, Layer b, Layer c, Layer d) {
    return x.rgba*transmission(a,x.z)*transmission(b,x.z)*transmission(c,x.z)*transmission(d,x.z);
}

fragment float4 fragment_main(Vertex in [[stage_in]], constant float &time [[buffer(0)]]) {
    float2 size = 1/float2(dfdx(in.uv.x),dfdy(in.uv.y));
    float ratio = size.x/size.y;
    float unit = max(1040.f/size.y,820.f/size.x);
    float2 anchor = float2(mix(945.f,777.f,smoothstep(.79f,1.69f,ratio)),500);
    float2 screen = (in.uv-.5)*size*unit + anchor;
    float2 center = float2(946,436);
    float focal = 1980;
    float3 ray = float3((screen-center)/focal,1);
    float t = time-18; // The gallery thumbnail samples this pose.
    float focus = 35+62*sin(.05472*t+.51)+28*sin(.09273*t-.16);

    float3 sky = mix(float3(.946,.950,.955),float3(.819,.856,.886),
                     smoothstep(-140.f,1280.f,screen.y+.16*screen.x));
    sky += .048*bell(length((screen-float2(484,382))*float2(.72,1)),485);
    sky -= float3(.127,.116,.101)*bell(length(screen-float2(1030,455)),523);
    Layer empty = {-1e4,float4(0)};
    Layer a=empty,b=empty,c=empty,d=empty,e=empty;
    float3 tail = sky;
    for (uint i=0; i<sizeof(pieces)/sizeof(Piece); i++) {
        constant Piece &f = pieces[i];
        float2 lo = min(min(f.a,f.b),min(f.c,f.d));
        float2 hi = max(max(f.a,f.b),max(f.c,f.d));
        float2 span = hi-lo;
        float pad = max(max(f.bow.x,f.bow.y),max(f.bow.z,f.bow.w));
        if (any(abs(screen-(lo+hi)*.5) > .5*span+pad+102+.17*max(span.x,span.y))) continue;

        // Suspend each cut about its own eccentric pin. At rest the pin
        // projects to its design point regardless of the depth of the glass.
        float4 seed = fract((float(i)+1)*float4(.75487767,.438351,.5698403,.32849));
        float2 pin = mix(lo,hi,.27+.46*seed.xy);
        float4 phase = (seed-.5)*6.2831853;
        float4 swing = sin(phase+t*(.034+.051*seed.wxyz));
        float3 drift = sin(phase.zyw + t*(.049+.046*seed.yzx));
        float quiet = (f.relief==plain || f.relief==ridge) ? 1.f : .76f;
        float z = f.z + (86*drift.z + 38*swing.x)*quiet;
        float3 origin = float3((pin-center)*(1-f.z/focal) +
                               float2(53,37)*quiet*drift.xy, focal-z);
        float3 angles = float3(.31,.48,.117)*swing.xyz*quiet;
        float3 cs=cos(angles), sn=sin(angles);
        float3 u=float3(cs.y*cs.z,cs.y*sn.z,-sn.y);
        float3 v=float3(sn.x*sn.y*cs.z-cs.x*sn.z,sn.x*sn.y*sn.z+cs.x*cs.z,sn.x*cs.y);
        float3 n=cross(u,v);
        // Intersect the viewing ray with this tilted plane, then return to
        // its own coordinates to evaluate the outline and the relief.
        float distance = dot(n,origin)/dot(n,ray);
        float3 offset = ray*distance-origin;
        float2 p = pin+float2(dot(offset,u),dot(offset,v))/(1-f.z/focal);
        float depth = focal-distance;
        // Project defocus in front of and behind a narrow sharp interval.
        float blur = max(0.f,abs(depth-focus)-35)*.040*focal/distance;
        float w = sqrt(sq(.66*unit)+blur*blur);

        float4 side = float4(edge(p,f.a,f.b,f.bow.x),edge(p,f.b,f.c,f.bow.y),
            all(f.c==f.d) ? 1e4f : edge(p,f.c,f.d,f.bow.z),edge(p,f.d,f.a,f.bow.w));
        float cut = min(min(side.x,side.y),min(side.z,side.w));
        if (f.relief==clasp) cut = min(cut,14.5f-abs(length(p-float2(1233,815))-86.5f));
        if (f.relief==orbit) cut=1-abs(length(p-float2(922,601))-546);
        if (cut < -w) continue;

        float along = dot(p-f.a,normalize(f.b-f.a));
        float breadth = max(44.f,min(span.x,span.y));
        float h = side.x/breadth;
        float refl = .30+.42*n.x-.24*n.y+.23*seed.x+.17*along/max(span.x,span.y);
        float tone = .10+.82*ramp(h-refl,.56)+.40*bell(h-refl+.34,.21)
                   +.31*n.x+.13*sn.x-.27*bell(h-refl+.13,.14)
                   +.17*bell(h,.128);
        if (f.relief==ridge) tone += .51*line(side.x-7,3,w)+.26*bell(side.x-21,13);
        float3 color = mix(glass[f.tint].shadow,glass[f.tint].highlight,saturate(tone));
        color = carving(f.relief,p,w,color);
        // Reflections from a broad window and a narrow bevel on the lit edge.
        float glint = line(side.x-breadth*(refl-.32),.073*breadth,w);
        float beam = dot(p-pin, float2(.71,.704)) + breadth*(.42-seed.w+n.y-.63*n.x);
        float reflection = .13*bell(beam,.19*breadth) + .085*line(beam-7,4,w);
        float fresnel = 1-saturate(dot(n,normalize(ray)));
        color += float3(.93,.971,1)*(.126*glint + reflection + .28*fresnel)
               + .056*dot(n,float3(-.6,-.8,0));
        color *= 1-.13*line(cut-6,6,w);
        color += float3(.93,.971,1)*(.13+.13*swing.w)*line(cut-1.5,2,w);
        if (f.relief==ridge) {
            color += silverLight*.264*line(side.x-13,.9,w);
        }
        color = mix(color,silverLight,(.57+.37*swing.w)*line(cut-.45,.78,w));
        color *= 1-.08*line(cut-2,1.1,w);
        float coverage = ramp(cut,w);
        if (f.relief==orbit) coverage = line(cut-1,.79,w);
        float alpha = coverage*mix(f.opacity,.97f,.58*fresnel);
        Layer hit = {depth,float4(color*alpha,alpha)};
        // Keep the nearest five hits in depth order. Composite the dimmer
        // remainder immediately to bound storage in the densest overlaps.
        deposit(a,hit); deposit(b,hit); deposit(c,hit); deposit(d,hit); deposit(e,hit);
        tail = hit.rgba.rgb+(1-hit.rgba.a)*tail;
    }
    float4 sum = visible(a,b,c,d,e) + visible(b,a,c,d,e) + visible(c,a,b,d,e)
               + visible(d,a,b,c,e) + visible(e,a,b,c,d);
    float background = (1-a.rgba.a)*(1-b.rgba.a)*(1-c.rgba.a)*(1-d.rgba.a)*(1-e.rgba.a);
    float3 col = mix(sum.rgb/max(sum.a,1e-6f),tail,background);
    col += .041*sin((col-.48)*5.9);
    return float4(pow(saturate(col),float3(2.2)),1);
}
