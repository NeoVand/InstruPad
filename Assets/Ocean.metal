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
    float pressure = 0., contact = 0., warmth = 0., stir = 0.;
    for (uint i=0; i<uint(p[1].z); ++i) {
        constant float4 *a = p + 14 + 9*i;
        float4 pt = a[0], tone = a[1], motion = a[2], note = a[3];
        float4 force = a[6], shape = a[8];
        float2 d = (uv - pt.xy) * dim;
        float width = max(9., note.w * (.68 + .06*tone.y) / p[1].w);
        float range = dot(d,d)/(width*width);
        if (range > 64.) continue;
        // Preserve the contact's orientation. A broader ellipse moves more
        // water without tying its pitch or the dry note level to that area.
        float2 across = float2(-shape.y,shape.x);
        float aspect = 1. + .77 * max(0.,shape.z-1.);
        float2 local = float2(dot(d,shape.xy)/aspect, dot(d,across)*aspect) / width;
        float r2 = dot(local,local);
        // Store the colour of this patch of water, not a screen-space tint.
        // Soft notes catch opal. Pressing through a detent reflects sunset.
        float heat = .84*smoothstep(.36,.83,pt.z) + .42*note.x + .30*force.x;
        float amount = pt.w * (1.-smoothstep(33.,64.,range));
        warmth = max(warmth, amount * saturate(heat) * exp(-.030*(r2+range)));
        stir = max(stir, amount * exp(-.052*r2) * (.24+.39*pt.z+.53*motion.z+.13*force.x));
        if (range > 25.) continue;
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
    forcing.write(half4(pressure,contact,warmth,stir),id);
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
    float target = input.x * rsqrt(.0784 + input.y*input.y);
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

// Gradient and height for four directions of deep water gravity waves.
// k is the angular wave number per point. Shorter waves have faster phases.
float3 waveBand(float2 x, float time, float4 dx, float4 dy, float4 k, float4 phase, float4 slope) {
    k *= 1.65;
    phase += (dx*x.x + dy*x.y)*k - time*sqrt(7.*k);
    float4 grad = slope*cos(phase);
    return float3(dot(dx,grad),dot(dy,grad),dot(slope/k,sin(phase)));
}

struct Sun {
    float4 pos [[position]];
    float2 incident;
    float tint;
};

vertex Sun solarRay(uint v [[vertex_id]], uint row [[instance_id]],
                    constant float4 *p [[buffer(0)]], constant float4 &optics [[buffer(1)]],
                    texture2d<float> surface [[texture(0)]], texture2d<float> forcing [[texture(1)]]) {
    float2 uv = (float2(v>>1,row+(v&1))-optics.x)/p[1].xy;
    float2 dim = p[0].yz / p[1].w;
    float2 x = uv * dim;
    float t = p[0].x;
    float3 wave = waveBand(x,t,float4(.94,-.57,-.83,.12),float4(.34,.82,-.56,-.993),
        float4(.032,.044,.038,.054),float4(.6,4.3,1.2,2.8),float4(.136,.122,.11,.107));
    wave += waveBand(x,t,float4(.71,-.21,-.992,.47),float4(.704,-.978,.125,-.883),
        float4(.065,.087,.059,.078),float4(3.7,.2,4.9,2.),float4(.094,.08,.088,.072));
    wave += waveBand(x,t,float4(-.67,.89,.06,-.38),float4(.742,-.456,.998,.925),
        float4(.118,.098,.132,.106),float4(2.5,5.2,3.2,.1),float4(.038,.042,.031,.037));
    wave += waveBand(x,t,float4(-.41,.27,.74,-.93),float4(.912,-.963,.673,-.368),
        float4(.181,.158,.149,.204),float4(.25,1.72,4.21,.91),float4(.009,.014,.011,.007));
    wave *= optics.y;
    float2 dx = float2(1.5/p[1].x,0.);
    float2 dy = float2(0.,1.5/p[1].y);
    float2 slope = float2(surface.sample(bilinear,uv+dx).r-surface.sample(bilinear,uv-dx).r,
                          surface.sample(bilinear,uv+dy).r-surface.sample(bilinear,uv-dy).r);
    slope *= p[1].xy / (3.*dim);
    // Saturate only the steepest contact walls to keep rays inside the apron.
    const float relief = 1.9;
    wave.xy += relief*slope*rsqrt(1.+18.*dot(slope,slope));
    wave.z += relief*surface.sample(bilinear,uv).r;
    float3 normal = normalize(float3(-wave.xy,1.));
    float3 sun = normalize(float3(-.19,.24,-1.));
    float3 ray = refract(sun,normal,1./1.333);
    float3 flat = refract(sun,float3(0.,0.,1.),1./1.333);
    const float depth = 166.;
    // Intersect the transmitted ray with the floor, relative to still water.
    float2 hit = x + (depth+wave.z)*ray.xy/(-ray.z) - depth*flat.xy/(-flat.z);
    return {float4(hit/dim*float2(2.,-2.) + float2(-1.,1.),0.,1.),uv*optics.zw,forcing.sample(bilinear,uv).b};
}

fragment half4 irradiance(Sun patch [[stage_in]]) {
    // The inverse area ratio conserves flux. Bound the singularity where
    // a triangle collapses to a hairline, approximating a finite sun disc.
    float2 a = dfdx(patch.incident), b = dfdy(patch.incident);
    float flux = min(14.,abs(a.x*b.y - a.y*b.x));
    return half4(flux,flux*patch.tint,0.,1.);
}

// Broad slopes carry suspended points of light and bend the capillary
// crest from each detent. Evaluate in points so Retina scale has no effect.
float2 swell(float2 x, float time) {
    float4 a = cos(x.x * float4(.018,.026,.041,.063) +
                   x.y * float4(.041,-.038,.036,-.055) +
                   time * float4(.46,-.51,.57,-.66));
    return float2(dot(a,float4(.031,.038,-.008,.024)),
                  dot(a,float4(.059,-.022,.042,.009)));
}


fragment half4 glint(Quad q [[stage_in]], constant float4 *p [[buffer(0)]],
                     texture2d<float> surface [[texture(0)]], texture2d<half> bed [[texture(1)]],
                     texture2d<float> light [[texture(2)]], texture2d<float> forcing [[texture(3)]]) {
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
        float d = r - crest + dot(radial, waves*43.+dh*10.);
        float width = 6.+3.*deep+7.*t;
        float u = d/width;
        // Only sun-facing portions of a ripple catch a bright reflection.
        float caustic = light.sample(bilinear,x).r;
        float glancing = smoothstep(-.02,.115,dot(radial,waves)-.043*radial.y);
        float line = exp(-u*u*9.)*(.12+.64*glancing+.55*smoothstep(1.,6.,caustic));
        float shoulder = exp(-u*u*.12);
        float wake = exp(-max(0.,-d)*.026) * (1.-smoothstep(0.,.75,u));
        float strength = fade*(.82+.18*deep);
        float radiance = (.36*line+.112*shoulder+.09*wake)*strength;
        if (p[2].w > 0.) {
            radiance = .62*exp(-r*r*.00026)*strength;
        } else {
            capillary += radial*(.12*line-.042*shoulder)*strength;
            colorLight += float3(1.,.98,.89)*line*strength*(.05+.24*glancing);
        }
        colorLight += stageTint(tap.w)*radiance;
        colorWeight += radiance;
    }
    float2 slope = waves + dh + capillary;
    float agitation = saturate(length(dh)*3.4);
    float2 material = forcing.sample(bilinear,x).ba;
    float stir = saturate(material.y + agitation*.39);
    float2 h = .96/float2(light.get_width(),light.get_height());
    float2 uv = x - (.36*dh + capillary)*17./dim;
    float2 beam = light.sample(bilinear,uv).rg*.24;
    beam += .08*(light.sample(bilinear,uv+h).rg + light.sample(bilinear,uv-h).rg
                 +light.sample(bilinear,uv+float2(h.x,-h.y)).rg + light.sample(bilinear,uv+float2(-h.x,h.y)).rg);
    beam += .11*(light.sample(bilinear,uv+float2(h.x,0.)).rg + light.sample(bilinear,uv-float2(h.x,0.)).rg
                +light.sample(bilinear,uv+float2(0.,h.y)).rg + light.sample(bilinear,uv-float2(0.,h.y)).rg);
    float warmth = smoothstep(.065,.65, .51*beam.g/max(.08,beam.r)+.79*material.x);
    // Let the refracted light, seabed and fingertip wakes define the surface.
    float3 lagoon = float3(bed.sample(linearFilter,x + slope*.047).rgb);
    float depth = smoothstep(.03,.82,x.y);
    float transmission = .49+.48*depth+.51*stir;
    float3 water = mix(float3(.004,.038,.091),float3(.005,.082,.115),depth);
    water += lagoon * float3(.096,.165,.176) * (.68 + .66*lagoon.r);
    float opal = saturate(.42+2.2*waves.x-1.7*waves.y + dh.x + .28*cos(12.*x.x));
    float3 aqua = mix(float3(.026,.43,.78),float3(.035,.96,.61),saturate(opal+.29*depth));
    float3 sunset = mix(float3(.98,.27,.24),float3(1.,.54,.24),opal);
    float3 tint = mix(aqua,sunset,warmth);
    float flux = max(0.,beam.r-.76);
    float filament = .198*flux/(1.+flux*.092);
    float3 inner = mix(float3(.33,.8,.92),float3(1.,.83,.39),warmth);
    water += transmission*(tint*filament+inner*(.45*smoothstep(6.,19.,flux)));
    // Glancing reflections flicker on the actual slopes around each hand.
    float shine = exp(-31.*abs(dh.y-.22+waves.x*.68));
    float opaline = saturate(.5+.5*sin(dot(slope,float2(13.,9.))+x.x*17.-time*.42));
    float3 rim = mix(tint,mix(float3(.68,.34,1.),float3(1.,.28,.29),warmth),opaline*.62);
    water += rim*(agitation*.34 + shine*(stir+agitation)*.61 + warmth*.25);
    water += (.12 + .65*stir)*scattering*inner + stir*shine*shine*float3(.85,.85,.75);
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
    // Only the central fraction of the water has strings. Refraction and
    // caustics can travel continuously across both sides of the sensor.
    float fraction = p[2].z;
    float sensorX = (uv.x-.5)/fraction+.5;
    float lane = sensorX*p[2].y;
    float4 key = p[3+clamp(int(lane),0,int(p[2].y)-1)];
    // One float4 per column keeps the full 26-contact buffer under 4 KB.
    bool split = key.w > .5;
    bool upper = split && uv.y < .5;
    float activity = upper ? key.z : key.y;
    key.y = step(.5, activity);
    key.z = key.y * (activity - 4.);
    float3 tint = coast[int(key.x)];
    float dist = abs(fract(lane)-.5);
    float bank = 1.-smoothstep(.38,.5,dist);
    float margin = min(q.pos.y,h-q.pos.y)/scale;
    // A band of darker glass behind the printed pitch and key legends.
    float3 bed = float3(.034,.084,.119);
    float labelInset = split && !upper ? 46. : 17.;
    float fadeEnd = split && !upper ? min(120., h*.40/scale) : min(91., h*.34/scale);
    float clear = smoothstep(labelInset, max(labelInset+1.,fadeEnd), margin);
    c = mix(bed, c, .32+.68*clear);
    float3 outside = c;
    // Wash the entire lane, gently enough to preserve the dark blue depth.
    c = mix(c,tint,.009+.026*bank+key.y*.066);
    c += key.y * bank * float3(.012,.034,.022);
    float px = p[0].y*fraction/p[2].y;
    float fromNote = (split && !upper ? h-q.pos.y : q.pos.y)/scale;
    float bend = .37*tanh(key.z*2.)*(1.-smoothstep(47.,148.,fromNote));
    float axis = abs(fract(lane) - .5 - bend)*px;
    float line = 1.-smoothstep(.0,max(1.,scale*.68),axis);
    float guideInset = split && !upper ? 71. : 38.;
    float guide = smoothstep(guideInset,guideInset+11.,margin) * (1.-.31*smoothstep(55.,144.,margin));
    if (split) {
        // One optically sharp equator through both registers. The pitch
        // centers stay fixed when a note bends away from the grid.
        float d = abs(q.pos.y-.5*h)/scale;
        float mid = 1.-smoothstep(.25, 1.12, d);
        float lip = 1.-smoothstep(0., 6., d);
        float tick = 1.-smoothstep(.30,1.05,dist*px/scale);
        float3 seam = upper ? float3(.44,.78,.99) : float3(.31,.94,.84);
        float weight = .56*mid + .053*lip + tick*(1.-smoothstep(2.,4.5,d))*.32;
        c = mix(c, seam, weight);
        guide *= smoothstep(3.,19.,d);
    }
    // Vertical dividers run behind the lenses, on the same boundaries
    // as the pitch quantizer. A dark shoulder keeps them legible over light.
    float distance = (.5-dist)*px/scale;
    float boundary = 1.-smoothstep(.08,.93,distance);
    if (lane > .5 && lane < p[2].y-.5) {
        c *= 1.-.19*(1.-smoothstep(.62,1.75,distance));
        c = mix(c, float3(.58,.81,.91), boundary*(.36+.1*key.y));
    }
    c = mix(c, float3(.6,1.,.86), guide*line*(.015+.31*key.y));
    float2 rim = min(uv,1.-uv)*p[0].yz/scale;
    float inset = (1.-fraction)*.5*p[0].y/scale;
    float edge = rim.x-inset;
    c = mix(outside, c, smoothstep(-2.,2.,edge));
    c += (fract(52.982 * fract(dot(q.pos.xy,float2(.06711056,.00583715))))-.5)*.006;
    // Fade the outer water under the controls without a rectangular bezel.
    // The lens is drawn in its own pass so it stays clear up to every edge.
    float feather = smoothstep(0.,inset+21.,rim.x);
    float alpha = fraction < 1. ? feather*feather*smoothstep(0.,17.,rim.y) : 1.;
    return half4(half3(c*alpha),half(alpha));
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
    float2 uv = pixel/p[0].yz;
    return {float4(2.*uv.x-1.,1.-2.*uv.y,0.,1.),local,slot};
}

fragment half4 lens(Drop q [[stage_in]], texture2d<float> lines [[texture(0)]],
                    texture2d<float> labels [[texture(1)]], constant float4 *p [[buffer(0)]]) {
    constant float4 *a = p + 14 + 9*q.slot;
    float4 pt = a[0], tone = a[1], movement = a[2], note = a[3], gesture = a[6];
    float2 dims = p[0].yz;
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
    float contour = 1. + (.012 + gesture.y*.042)*sin(angle*2. + time)
                   + (.011 + .031*a[4].z)*cos(angle*3. - .87*time + .31*bend)
                   + (.005 + .016*a[5].x)*sin(angle*5. + 1.32*time)
                   + .009*tone.w*cos(angle*7. - .7*time);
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
    float held = saturate(gesture.x);
    float3 accent = stageTint(gesture.x);
    float hot = smoothstep(.4,.84,pt.z+.23*note.x);
    float3 salt = mix(float3(.18,.59,1.),float3(.08,.95,.84),live);
    salt = mix(salt,float3(1.,.59,.29),hot);
    salt = mix(salt,accent,held);
    angle = atan2(dir.y,dir.x);
    float2 sampleUV = (q.pos.xy - u*note.w*(.37-.59*r*r))/dims;
    float3 refraction = lines.sample(linearFilter,sampleUV,level(.84)).rgb;
    float caustic = smoothstep(.21,.82,max(refraction.g,refraction.r));
    float fresnel = smoothstep(.48,1.,r);
    float glint = max(0.,dot(dir,float2(-.48,-.877)));
    float focus = pow(glint, 7.) + .65*pow(max(0.,dot(dir,float2(.68,.73))),8.);
    float3 opal = mix(float3(.59,.41,1.),float3(1.,.52,.39),hot);
    float3 iridescence = mix(salt,opal,(.23+.15*shape.w)*(.5+.5*sin(angle*3.+time*.31)));
    // A deep centre and a translucent meniscus. Reflections can flow into
    // the footprint, but never through the letterforms in the centre.
    float3 body = mix(float3(.023,.057,.09), float3(.068,.112,.17),saturate(.44-.56*u.y));
    float glass = exp(-24.*pow(abs(.48 + .46*u.x+u.y),2.));
    body += min(refraction,1.)*(.043+fresnel*.16) + salt*(.018+.04*held+.04*pt.z);
    body += float3(.25,.28,.31) * glass * smoothstep(.16,.93,r);
    body += iridescence*pow(max(0.,dot(dir,float2(.38,.925))),3.)*exp(-abs(r-.79)*6.)*.35;
    float lip = exp(-abs(d)*note.w*.52);
    float shineLevel = .79+.55*focus+.21*caustic+.19*held;
    body += (float3(.86,.96,1.)*focus+.18*iridescence)*exp(-abs(d+.10)*24.)*.42;
    body = mix(body, mix(iridescence,float3(1.),focus), saturate(lip*shineLevel));
    float outside = max(0.,d);
    float shadow = exp(-outside*5.)*(.45+.13*dir.y);
    float halo = exp(-outside*3.6)*(.068+.06*pt.z+.051*tone.w+.04*shape.w+.13*held);
    // Low, oblique ripples travel around the contact ellipse. Keep their
    // spacing in screen points and let pressure alter the wavelength.
    float film = (outside*note.w/p[1].w) / (3.7+1.3*pt.z);
    film += .19*sin(3.*angle + time) + .10*sin(5.*angle - time*1.21);
    float ridges = 1.-smoothstep(.017,.19,abs(fract(film)-.5));
    float reflected = ridges*(.38+.62*focus)*exp(-3.35*outside)*(1.-smoothstep(.54,.78,outside));
    float2 spot = dir*r - float2(.62,-.79);
    float jewel = exp(-dot(spot,spot)*161.);
    float3 shine = iridescence*(halo+lip*shineLevel+1.12*reflected)+refraction*.06*shadow;
    shine += float3(1.,.89,.72)*jewel;
    body += float3(1.,.89,.72)*jewel;
    // SF glyphs are stored at 44 px. The ink bounds stay at the true
    // fingertip centre while the surrounding water deforms independently.
    float typeScale = min(mix(12.,14.5,live)*p[1].w, note.w*.70/aspect)/44.;
    float2 glyph = u*note.w/typeScale/float2(128.,64.)+.5;
    uint index = uint(gesture.w);
    uint rows = labels.get_height() / 64;
    float2 cell = float2(index%16,rows-1-index/16);
    constexpr sampler glyphSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    float ink = labels.sample(glyphSampler,(cell+clamp(glyph,.01,.99))/float2(16.,rows)).r;
    ink *= float(all(abs(glyph-.5)<.49));
    body = mix(body,float3(.98,1.,1.),ink);
    float alpha = coverage + (1.-coverage)*shadow;
    return half4(half3(body*coverage + shine*(1.-coverage)),half(alpha));
}
