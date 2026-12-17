#include <metal_stdlib>
using namespace metal;

// Body reflects warm sandstone, Air catches the violet of a deep sunset.
// Pulse records follow the contact array, so short clicks are still visible
// if a finger left the sensor between two display frames.
float3 stageTint(float stage) {
    return abs(stage) < 1.5 ? float3(1., .59, .125) : float3(.61, .45, 1.);
}

// Water height and momentum share a square, point-spaced grid, independent
// of Retina scale. Evaluate the pressure field once for every display frame.
// A fingertip depresses the water and pushes a bow wave in front of it.
kernel void wakeField(constant float4 *p [[buffer(0)]],
                      texture2d<half, access::write> forcing [[texture(0)]],
                      uint2 id [[thread_position_in_grid]]) {
    if (any(id >= uint2(p[1].xy))) return;
    float2 uv = (float2(id) + .5) / p[1].xy;
    float2 dim = p[0].yz / p[1].w;
    float pressure = 0., contact = 0.;
    for (uint i=0; i<uint(p[1].z); ++i) {
        constant float4 *a = p + 14 + 9*i;
        float4 pt = a[0], tone = a[1], motion = a[2], note = a[3];
        float4 force = a[6], shape = a[8];
        float2 d = (uv - pt.xy) * dim;
        float width = max(9., note.w * (.68 + .06*tone.y) / p[1].w);
        if (dot(d,d) > width*width*25.) continue;
        // Preserve the contact's orientation. A broader ellipse moves more
        // water without tying its pitch or the dry note level to that area.
        float2 across = float2(-shape.y,shape.x);
        float aspect = 1. + .77 * max(0.,shape.z-1.);
        float2 local = float2(dot(d,shape.xy)/aspect, dot(d,across)*aspect) / width;
        float r2 = dot(local,local);
        float contactWeight = exp(-r2*.87) * pt.w;
        float front = dot(d/width,motion.xy);
        float energy = .92 + 1.46*pt.z + .41*force.x + .24*note.x + .25*tone.w;
        float phase = note.y*3. - .65*r2;
        float spectrum = dot(a[4],cos(phase * float4(1,2,3,4))*float4(.47,.34,.18,.11))
                       + dot(a[5],cos(phase * float4(5,6,7,8))*float4(.07,.05,.04,.03));
        float beat = (.47+.27*pt.z+.13*force.x)*sin(phase) + (.48+.24*tone.z+.12*tone.x)*spectrum;
        float2 tail = (uv - mix(a[7].xy,a[7].zw,.24))*dim/width;
        float drag = exp(-.75*dot(tail,tail))*motion.z*pt.w;
        pressure += contactWeight*(-energy + beat + .84*front + motion.w*local.x*.42)
                  - .54*drag;
        contact += contactWeight + .28*drag;
    }
    // A short displacement around the actual point of impact feeds the same
    // wave equation as the fingertips. Its reflection outlives the color.
    constant float4 *events = p + 14 + 9*uint(p[1].z);
    if (p[2].w == 0.) {
        for (uint i=1; i<=uint(events[0].x); ++i) {
            float4 tap = events[i];
            if (tap.z >= .11) continue;
            float deep = step(1.5,abs(tap.w));
            float2 d = (uv-tap.xy)*dim;
            float width = 19. + 6.*deep;
            float r2 = dot(d,d)/(width*width);
            float impulse = exp(-r2*.58)*(1.-smoothstep(.014,.11,tap.z));
            pressure += impulse*(tap.w > 0. ? -3.8-2.3*deep : 1.05)*(1.-.67*r2);
            contact += impulse*.5;
        }
    }
    forcing.write(half4(pressure,contact,0.,0.),id);
}

// A two-dimensional damped wave equation. Use both diagonals to keep the
// front circular. Lifting a finger frees the local depression, sending a real
// reflected crest through neighbouring contacts instead of drawing rings.
kernel void propagate(constant float4 *p [[buffer(0)]], constant uint &clear [[buffer(1)]],
                      texture2d<half, access::read> forcing [[texture(0)]],
                      texture2d<half, access::read> previous [[texture(1)]],
                      texture2d<half, access::write> next [[texture(2)]],
                      uint2 id [[thread_position_in_grid]]) {
    uint2 dims = uint2(p[1].xy);
    if (any(id >= dims)) return;
    float2 input = float2(forcing.read(id).xy);
    float2 state = 0.;
    float lap = 0.;
    if (clear == 0) {
        state = float2(previous.read(id).xy);
        uint2 lo = max(id,uint2(1))-1u;
        uint2 hi = min(id+1u,dims-1u);
        float axial = float(previous.read(uint2(id.x,lo.y)).r) + float(previous.read(uint2(id.x,hi.y)).r)
                    + float(previous.read(uint2(lo.x,id.y)).r) + float(previous.read(uint2(hi.x,id.y)).r);
        float corner = float(previous.read(lo).r) + float(previous.read(hi).r)
                     + float(previous.read(uint2(lo.x,hi.y)).r) + float(previous.read(uint2(hi.x,lo.y)).r);
        lap = (4.*axial + corner - 20.*state.x)/6.;
    }
    float2 edge = float2(min(id,dims-1u-id));
    float margin = 1.-smoothstep(0.,12.,min(edge.x,edge.y));
    float pull = .065 * saturate(input.y);
    float target = input.x / max(.28,input.y);
    float damping = .984 - .26 * margin - .18 * saturate(input.y);
    float velocity = damping*state.y + .367*lap + pull*(target-state.x);
    float height = (state.x + velocity)*.999;
    if (p[2].w > 0.) { height = input.x; velocity = 0.; }
    next.write(half4(height,velocity,0.,0.),id);
}

struct Quad {
    float4 pos [[position]];
    float2 uv;
};
Quad cover(uint i) {
    float2 xy = float2(i==1 ? 2. : 0., i==2 ? 2. : 0.);
    return {float4(xy.x*2.-1.,1.-xy.y*2.,0.,1.),xy};
}
vertex Quad contour(uint i [[vertex_id]]) { return cover(i); }
vertex Quad plane(uint i [[vertex_id]]) { return cover(i); }

constexpr sampler linearFilter(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
constexpr sampler bilinear(coord::normalized,address::clamp_to_edge,filter::linear);

// Broad slopes carry suspended points of light and bend the capillary
// crest from each detent. Evaluate in points so Retina scale has no effect.
float2 swell(float2 x, float time) {
    float4 a = cos(x.x * float4(.018,.026,.041,.063) +
                   x.y * float4(.041,-.038,.036,-.055) +
                   time * float4(.46,-.51,.57,-.66));
    return float2(dot(a,float4(.031,.038,-.008,.024)),
                  dot(a,float4(.059,-.022,.042,.009)));
}

float2 seafoam(float2 p, float time) {
    // Wavelets trail each breaker. The higher frequencies follow its arc.
    float2 coords = float2(.073*p.x,.19*p.y);
    float surface = 0.;
    float amp = .59;
    for (int i=0; i<4; ++i) {
        float3 h = sin(coords.x*float3(.72,-1.11,1.6) + coords.y*float3(.81,1.53,1.11)
                       + time*float3(.7,-.9,.4));
        surface += dot(h,float3(.63,.42,.57))*amp;
        coords = coords * float2(2.22,2.63) + .63*h.xy;
        amp *= .52;
        time *= 1.33;
    }
    return float2(surface,coords.y);
}

float3 drift(float2 pos, float time, float energy, float foam) {
    float x = pos.x;
    // Four sets pass over one another in depth. Evaluate all four crests
    // together, with distinct amplitudes, wavelengths and periods.
    float4 phase = x * float4(11.,12.5,9.8,10.3) + time * float4(.19,-.26,.29,-.33);
    const float4 center = float4(.208,.355,.508,.734);
    float4 y = center;
    y += float4(.054,.063,.067,.092)*sin(phase+float4(2.9,-.4,3.9,1.8));
    y += .035*sin(phase*float4(1.9,1.67,2.52,1.61)+time*.31+float4(1.2,2.9,-1.2,-2.9));
    y += .011*sin(phase*float4(4.6,3.4,4.9,3.14)-time*.71+float4(2.,3.,1.,.2));
    y += .004*sin(phase*float4(12.1,12.5,11.6,9.1)+time*.59);
    // A steeper face near the crest and long, soft trailing slope.
    y -= .017 * smoothstep(.01,.117,center-y);
    float4 distance = pos.y - y;
    // Deform a single patch of capillary detail continuously across the
    // crests, avoiding a visible seam when two sets cross.
    float4 proximity = exp(-612.*distance*distance);
    float closest = dot(proximity,distance) / max(.06,dot(proximity,float4(1.)));
    float2 u = float2(740.*pos.x,440.*(closest*.62+.38*pos.y));
    float2 ripples = seafoam(u,time);
    float4 edge = distance + ripples.x*.008;
    float4 shine = .5+.5*cos(phase*1.91+float4(-1.,3.,-.5,2.6)+time*.31);
    float mask = saturate(dot(proximity,float4(1.)));
    float strength = saturate(dot(proximity,shine));
    float4 key = float4(.32,.96,.58,1.);
    float crest = saturate(dot(exp(-abs(edge)*240.),key*shine));
    float sky = saturate(dot(exp(-abs(edge)*42.),key));
    float broad = saturate(.44+.38*ripples.x);
    float threads = pow(.5+.5*sin(ripples.y*.14+ripples.x*1.7),5.);
    float facing = smoothstep(-.033,.002,closest+(.011*ripples.x));
    float3 water = float3(.006,.031,.054);
    float sheen = saturate(.51+.89*ripples.x);
    float ridge = saturate(-dfdy(ripples.x) * 4. - dfdx(ripples.x)*1.5);
    water += float3(.024,.215,.236)*ridge*sky*(.3+strength);
    water += float3(.12,.35,.57)*mask*mask*(1.-facing)*threads*sheen;
    water += float3(.019,.245,.255) * mask * (1.-facing) * (.13+strength+sheen*.75);
    water += float3(.019,.11,.20) * broad * threads * (.06 + .69*mask);
    water += float3(.01,.083,.13)*(.42+.62*ripples.x)*broad;
    water += float3(.05,.24,.3)*sky*(.39+threads)*(.27+strength+.51*energy);
    water += float3(.25,.9,.84)*crest*(1.+threads*.75);
    water += float3(.43,1.,.87)*foam*(mask*.52+sky+2.*crest+.22)*(.44+strength);
    return water;
}

fragment half4 glint(Quad q [[stage_in]], constant float4 *p [[buffer(0)]],
                      texture2d<float> surface [[texture(0)]], texture2d<half> bed [[texture(1)]]) {
    float2 x = q.uv;
    float2 dim = p[0].yz / p[1].w;
    float time = p[0].x * .74;
    float2 tx = float2(1./p[1].x,0.);
    float2 ty = float2(0.,1./p[1].y);
    // Keep surface derivatives at full precision so the optical gain does
    // not amplify rounding noise across quiet water.
    float2 dh = .5*float2(surface.sample(bilinear,x+tx).r-surface.sample(bilinear,x-tx).r,
                          surface.sample(bilinear,x+ty).r-surface.sample(bilinear,x-ty).r);
    float2 position = x * dim;
    // A bounded optical gain brings out even the tail of a soft aftertouch
    // without turning overlapping high-speed swipes into texture tears.
    dh *= 3.6 * rsqrt(1.+48.*dot(dh,dh));
    float2 waves = swell(position,time);
    // Water flecks at sub-wave scales. The offsets follow the displacement
    // field and leave a pointillist wake where a finger passes.
    float2 particle = position + 34.*waves + 9.*dh + float2(7.,13.) * sin(float2(.31,.27)*time);
    float2 cell = floor(particle * .51);
    float3 rng = fract(cell.xyx*float3(.1031,.1177,.0973));
    rng += dot(rng,rng.yzx+33.33);
    rng = fract((rng.xxy+rng.yzz)*rng.zyx);
    float2 dust = fract(particle*.51) - .18 - .64*rng.xy;
    float scattering = exp(-dot(dust,dust)*(32.+23.*rng.x-17.*rng.y))*pow(rng.z,6.);
    // A colored capillary crest travels out of the glass footprint.
    // Existing waves displace it slightly, and it refracts the seabed in
    // turn. Returning through a detent sends a much quieter response.
    float3 colorLight = 0.;
    float colorWeight = 0.;
    float2 capillary = 0.;
    constant float4 *events = p + 14 + 9*uint(p[1].z);
    for (uint i=1; i<=uint(events[0].x); ++i) {
        float4 tap = events[i];
        float deep = step(1.5,abs(tap.w));
        float returning = step(tap.w,0.);
        float t = tap.z;
        float fade = (1.-smoothstep(.04, .63+.19*deep-.22*returning, t))*(1.-.66*returning);
        float2 delta = (x-tap.xy)*dim;
        float r = length(delta);
        float travel = (1.-exp(-t*2.7))*(131.+84.*deep)*(1.-.48*returning);
        float crest = 26.+travel;
        if (r > crest+70. || fade <= 0.) continue;
        float2 radial = delta / max(1.,r);
        float d = r - crest + dot(radial, waves*23.+dh*5.);
        float width = 4.5+2.5*deep+7.*t;
        float u = d/width;
        float line = exp(-u*u*37.);
        float shoulder = exp(-u*u*.12);
        float wake = exp(-max(0.,-d)*.026) * (1.-smoothstep(0.,.75,u));
        float strength = fade*(.82+.18*deep);
        float radiance = (.41*line+.185*shoulder+.17*wake)*strength;
        if (p[2].w > 0.) {
            radiance = .62*exp(-r*r*.00026)*strength;
        } else {
            capillary += radial*(.18*line-.085*shoulder)*strength;
            colorLight += float3(1.,.98,.89)*line*strength*(.05+.23*saturate(dot(radial,float2(-.6,-.8))));
        }
        colorLight += stageTint(tap.w)*radiance;
        colorWeight += radiance;
    }
    float2 slope = waves + dh + capillary;
    float agitation = saturate(length(dh)*4.1);
    float2 rippled = x - (dh + capillary)*33./dim;
    float3 water = drift(rippled, time, p[0].w, scattering);
    float3 lagoon = float3(bed.sample(linearFilter,x + slope*.09).rgb);
    water += lagoon * float3(.015,.05,.073)*(.4+agitation);
    float sheen = max(0.,.17 - abs(dh.y-.18)) * 5.8;
    water += (float3(.04,.25,.32) + float3(.19,.46,.53)*sheen+scattering*.32)*agitation;
    water = water*(1.-min(.79,colorWeight*.81)) + colorLight/max(1.,colorWeight);
    return half4(half3(water),1.);
}

// Constant pitch class across keys and octaves.
constant float3 coast[12] = {
    {.15,.62,.94}, {.61,.61,.92}, {.20,.78,.71}, {.74,.74,.44},
    {.36,.49,.97}, {.39,.76,.88}, {.66,.78,.34}, {.12,.52,.86},
    {.75,.59,.47}, {.10,.76,.82}, {.48,.66,.64}, {.52,.52,.89}
};
fragment half4 sea(Quad q [[stage_in]], texture2d<float> water [[texture(0)]],
                   constant float4 *p [[buffer(0)]]) {
    float2 uv = q.uv;
    float h = p[0].z;
    float scale = p[1].w;
    float3 c = water.sample(linearFilter,uv,level(0.)).rgb;
    float3 bloom = water.sample(linearFilter,uv,level(3.)).rgb;
    c += max(bloom-.68,0.)*.19;
    float lane = uv.x*p[2].y;
    float4 key = p[3+min(int(lane),int(p[2].y)-1)];
    float3 tint = coast[int(key.x)];
    float dist = abs(fract(lane)-.5);
    float bank = 1.-smoothstep(.38,.5,dist);
    float margin = min(q.pos.y,h-q.pos.y)/scale;
    // A band of darker glass behind the printed pitch and key legends.
    float3 bed = float3(.015,.036,.056);
    float clear = smoothstep(17.,min(91.,h*.34/scale),margin);
    c = mix(bed, c, .32+.68*clear);
    // Wash the entire lane, gently enough to preserve the dark blue depth.
    c = mix(c,tint,.006+.030*bank+key.y*.052);
    c += key.y * bank * float3(.02,.042,.030);
    float px = p[0].y/p[2].y;
    float bend = .37*tanh(key.z*2.)*(1.-smoothstep(47.,148.,q.pos.y/scale));
    float axis = abs(fract(lane) - .5 - bend)*px;
    float line = 1.-smoothstep(.0,max(1.,scale*.68),axis);
    float guide = smoothstep(38.,49.,margin) * (1.-.31*smoothstep(55.,144.,margin));
    c = mix(c, mix(float3(.74,.93,1.),float3(.6,1.,.86),key.y), guide*line*(.14+.38*key.y));
    float2 rim = min(uv,1.-uv)*p[0].yz/scale;
    float inward = min(rim.x,rim.y);
    c *= .91 + .09*smoothstep(0.,7.,inward);
    c += (fract(52.982 * fract(dot(q.pos.xy,float2(.06711056,.00583715))))-.5)*.006;
    return half4(half3(c),1.);
}

struct Drop {
    float4 pos [[position]];
    float2 local;
    uint slot [[flat]];
};

vertex Drop contact(uint corner [[vertex_id]], uint slot [[instance_id]], constant float4 *p [[buffer(0)]]) {
    constant float4 *a = p + 14 + 9*slot;
    float2 local = float2(float(corner&1),float(corner>>1))*2.-1.;
    local *= 1.85 * max(1.,a[8].z);
    // Leave the impulse at true sensor coordinates. Ease only the lens centre
    // away from the bevel so a pitch is still readable at all four corners.
    float2 inset = min(float2(18.,17.)*p[1].w, p[0].yz*.25);
    float2 center = clamp(a[0].xy*p[0].yz, inset, p[0].yz-inset);
    float2 edge = min(center,p[0].yz-center)/p[1].w;
    float radius = p[0].y / p[1].w * .041;
    float2 arc = min(edge-radius,0.);
    if (all(edge<radius) && length(arc)>max(0.,radius-17.)) {
        edge = radius + normalize(arc)*max(0.,radius-17.);
        center = select(edge*p[1].w,p[0].yz-edge*p[1].w,a[0].xy>.5);
    }
    float2 pixel = center + local*a[3].w;
    float2 uv = pixel/float2(p[0].y,p[2].z);
    return {float4(2.*uv.x-1.,1.-2.*uv.y,0.,1.),local,slot};
}

fragment half4 lens(Drop q [[stage_in]], texture2d<float> lines [[texture(0)]],
                    texture2d<float> labels [[texture(1)]], constant float4 *p [[buffer(0)]]) {
    constant float4 *a = p + 14 + 9*q.slot;
    float4 pt = a[0], tone = a[1], movement = a[2], note = a[3], gesture = a[6];
    float2 dims = float2(p[0].y,p[2].z);
    float2 u = q.local;
    float time = p[0].x*.62 + gesture.z;
    float live = step(0.,note.z);
    float2 velocity = movement.xy * (1.-p[2].w);
    float bend = movement.w;
    float4 shape = a[8];
    float2 axis = shape.xy;
    float aspect = max(1.,shape.z);
    float2 across = float2(-axis.y, axis.x);
    float2 uv = float2(dot(u,axis)/aspect, dot(u,across)*aspect);
    float angle = atan2(uv.y,uv.x);
    float contour = 1. + (.043 + gesture.y*.05)*sin(angle*2. + time)
                   + (.037 + .03*a[4].z)*cos(angle*3. - .87*time + .31*bend)
                   + (.017 + .024*a[5].x)*sin(angle*5. + 1.32*time)
                   + .013*tone.w*cos(angle*7. - .7*time);
    float2 dir = u / max(.001,length(u));
    contour += .039*dot(dir,velocity) + .06*bend*dir.x + .025*dot(dir,velocity)*dot(dir,velocity);
    // The measured footprint defines the rim. Keep the organic silhouette
    // for keys, older takes and contacts missing their two sensor axes.
    if (shape.z > 0.) {
        contour = 1.;
        float2 normal = uv.x*axis/aspect + uv.y*across*aspect;
        dir = normal/max(.001,length(normal));
    }
    float r = length(uv)/contour;
    float d = r-1.;
    float aa = max(.012,.75*fwidth(d));
    float coverage = 1.-smoothstep(-aa,aa,d);
    float3 salt = mix(float3(.24,.71,1.),float3(.17,1.,.84),live);
    float held = saturate(gesture.x);
    float3 accent = stageTint(gesture.x);
    float3 ice = mix(float3(.54,.94,1.), float3(.93,1.,.90), saturate(gesture.x-1.));
    salt = mix(salt, float3(.94,.99,.65), shape.w*.54);
    salt = mix(salt,accent,held);
    ice = mix(ice,mix(accent,float3(1.),.35),held);
    angle = atan2(dir.y,dir.x);
    float3 iridescence = mix(ice,salt,.5+.5*sin(angle*2. + time*.16));
    float2 sampleUV = (q.pos.xy - u*note.w*(.39-.68*r*r))/dims;
    float3 refraction = lines.sample(linearFilter,sampleUV,level(.7)).rgb;
    float fresnel = smoothstep(.43,.99,r);
    float glint = max(0.,dot(dir,float2(-.48,-.877)));
    float focus = pow(glint, 6.) + .48*pow(max(0.,dot(dir,float2(.68,.73))),10.);
    // The curved glass catches two opposed reflections. Keep the centre
    // optically quiet so the note remains legible across a passing caustic.
    float3 body = mix(float3(.004,.04,.09), float3(.01,.18,.23),saturate(.48-.48*u.y));
    float3 coloredBody = mix(float3(.26,.066,.008),float3(.15,.028,.31),step(1.5,gesture.x));
    body = mix(body,coloredBody + accent*(.14*pt.z+.23*fresnel),held);
    body += refraction*(.16 + fresnel*.34) + iridescence*(.04+.08*pt.z)*fresnel;
    body += (.055+.16*focus+.065*gesture.x)*iridescence*smoothstep(.71,1.,r);
    body *= 1.-.39*exp(-abs(d+.08)*21.);
    float lip = exp(-abs(d)*note.w*.63);
    body = mix(body, mix(iridescence,float3(.97,1.,.94),focus), lip);
    body += float3(.79,.94,1.)*exp(-abs(d+.067)*17.)*focus*.59;
    float shadow = exp(-max(0.,d)*9.)*(.54+.17*dir.y);
    float halo = exp(-max(0.,d)*5.)*(.045+.045*pt.z+.06*tone.w+.09*shape.w);
    float3 shine = iridescence*(halo+lip*.18) + accent*held*.36*exp(-max(0.,d)*3.6);
    // SF glyphs are stored at 44 px. The ink bounds stay at the true
    // fingertip centre while the surrounding water deforms independently.
    float typeScale = min(mix(12.,14.5,live)*p[1].w, note.w*.70/aspect)/44.;
    float2 glyph = u*note.w/typeScale/float2(128.,64.)+.5;
    uint midi = uint(gesture.w);
    float2 cell = float2(midi%16,7-midi/16);
    constexpr sampler glyphSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    float ink = labels.sample(glyphSampler,(cell+clamp(glyph,.01,.99))/float2(16.,8.)).r;
    ink *= float(all(abs(glyph-.5)<.49));
    body = mix(body,float3(.98,1.,1.),ink);
    float alpha = coverage + (1.-coverage)*shadow;
    return half4(half3(body*coverage + shine*(1.-coverage)),half(alpha));
}
