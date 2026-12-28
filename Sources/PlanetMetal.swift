import Foundation
import Metal

/// One immutable pipeline and a thread-safe Metal queue. No filesystem shaders or plug-ins.
/// The app and the offline icon generator submit the same scene to the GPU.
final class PlanetMetal: @unchecked Sendable {
    enum Failure: Error { case noDevice, invalidKernel, submission }
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw Failure.noDevice
        }
        let library = try device.makeLibrary(source: Self.scene, options: nil)
        guard let function = library.makeFunction(name: "yskPlanet") else { throw Failure.invalidKernel }
        self.device = device
        self.queue = queue
        self.pipeline = try device.makeComputePipelineState(function: function)
    }

    /// The caller commits the buffer after attaching presentation or a readback handler.
    func encode(to target: MTLTexture, aim: SIMD2<Float>, icon: Bool = false,
                samples: Int = 1) throws -> MTLCommandBuffer {
        guard target.width > 0, target.height > 0, target.width <= 4096, target.height <= 4096,
              aim.x.isFinite, aim.y.isFinite, let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeComputeCommandEncoder() else { throw Failure.submission }
        var parameters = SIMD4<Float>(min(1.1, max(-1.1, aim.x)), min(1.1, max(-1.1, aim.y)),
                                      icon ? 1 : 0, Float(max(1, min(4, samples))))
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(target, index: 0)
        encoder.setBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        let x = pipeline.threadExecutionWidth
        let y = max(1, min(8, pipeline.maxTotalThreadsPerThreadgroup / x))
        encoder.dispatchThreadgroups(MTLSize(width: (target.width+x-1)/x, height: (target.height+y-1)/y, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: x, height: y, depth: 1))
        encoder.endEncoding()
        return buffer
    }

    private static let scene = #"""
    #include <metal_stdlib>
    using namespace metal;
    constant float PI = 3.14159265359f;
    float2 rot(float2 p, float angle) {
        float c; float s = sincos(angle, c);
        return float2(c*p.x-s*p.y, s*p.x+c*p.y);
    }
    float3 turn(float3 p, float2 aim) {
        p.xz = rot(p.xz, -aim.x);
        p.yz = rot(p.yz, -aim.y);
        return p;
    }
    float3 localNormal(float3 p, float2 aim) {
        p.yz = rot(p.yz, aim.y);
        p.xz = rot(p.xz, aim.x);
        return p;
    }
    float sat(float x) { return clamp(x, 0.f, 1.f); }
    float sq(float x) { return x*x; }
    float gauss(float x) { return exp2(-x*x); }
    float strip(float v, float width, float feather) {
        return 1.f - smoothstep(max(0.f,width-feather), width+feather, abs(v));
    }
    float3 studio(float3 n, float3 base) {
        float3 r = reflect(float3(0,0,-1),n);
        float top = smoothstep(0.06f,0.65f,r.y);
        float rim = powr(sat(1.f-n.z), 3.f);
        float grad = 0.15f + 0.48f*top + 0.27f*smoothstep(-.8f,.3f,-r.x);
        float panel = (1.f-smoothstep(.15f,.44f,abs(r.x+.47f*r.y+.31f))) * smoothstep(.16f,.53f,r.y);
        float stripLight = gauss((r.x+.46f*r.y+.22f)*19.f)*smoothstep(.17f,.55f,r.y);
        float bar = gauss((r.y-.29f*r.x+.56f)*15.f)*smoothstep(.15f,.73f,r.x);
        float toe = gauss((r.y+.87f)*11.f) * smoothstep(.7f,1.f,1.f-r.x);
        float3 col = base*(grad + panel*.8f + toe*.59f);
        col += float3(1.f,.94f,.84f)*(panel*.35f+stripLight*.58f+bar*.78f);
        col += float3(.46f,.64f,1.f)*rim*(.43f+.57f*top);
        return col;
    }
    float3 copper(float3 n) {
        float3 c = studio(n, float3(1.14f,.485f,.151f));
        c += float3(.23f,.077f,.014f)*gauss((n.z-.32f)*5.6f);
        c += float3(.48f,.37f,.23f)*gauss((n.y-.71f)*11.f);
        return c;
    }
    float3 enamel(float3 n, float3 m, float aa) {
        float3 key = normalize(float3(-.72f,.87f,.52f));
        float3 right = normalize(float3(.9f,.52f,-.41f));
        float3 d = normalize(float3(.45f,-.82f,-.24f));
        float edge = powr(sat(1.f-n.z), 2.3f);
        float keyL = max(0.f,dot(n,key));
        float blue = max(0.f,dot(n,d));
        float fire = max(0.f,dot(n,right));
        float3 col = float3(.022f,.049f,.103f)+float3(.021f,.058f,.132f)*n.z;
        col += float3(.036f,.17f,.465f)*keyL*keyL;
        col += float3(.035f,.12f,.405f)*blue;
        col += float3(.94f,.286f,.046f)*fire*fire;
        col += mix(float3(.31f,.68f,1.f),float3(1.f,.57f,.24f),sat(1.6f*fire))*edge;
        float3 e = m;
        e.xy = rot(e.xy,-.50f);
        e.yz = rot(e.yz,-.24f);
        float u = atan2(e.x,e.z);
        float v = asin(clamp(e.y,-1.f,1.f));
        float lat = v + .245f*sin(2.f*u+.45f)*cos(v);
        float crossLat = v - .30f*cos(1.f*u-1.10f)*cos(v);
        float dist = aa*1.3f/max(.17f, n.z);
        float slow = sat(1.4f-12.f*dist);
        float band = abs(fract(lat * (16.f/PI)+.5f)-.5f);
        float line = strip(band,.034f,dist*3.9f)*slow;
        float crossing = abs(fract(crossLat*(19.f/PI)+.5f)-.5f);
        float line2 = strip(crossing,.022f,dist*4.f)*slow;
        float2 uv = float2((u+.15f*lat) * (35.f/PI),lat*(29.f/PI));
        float dotD = length(fract(uv+.5f)-.5f);
        float sparkle = strip(dotD,.119f,dist*5.f)*sat(1.25f-dist*28.f);
        float warm = smoothstep(.03f,.64f, .33f*e.x-.32f*e.y+.58f*sin(lat*4.f+1.24f));
        float3 pigment = mix(float3(.16f,.58f,1.f),float3(1.f,.51f,.18f),warm);
        col += pigment*(.24f*line+.26f*line2+.97f*sparkle)*(.66f+.34f*n.z);
        float spec = powr(sat(dot(n,normalize(float3(-.43f,.68f,.65f)))),24.f);
        col += float3(.23f,.405f,.57f)*spec;
        float3 catchLight = reflect(float3(0,0,-1),n);
        col += float3(.19f,.26f,.34f)*gauss((catchLight.y-.16f*catchLight.x-.766f)*23.f)
               *gauss((catchLight.x+.465f)*3.f)*smoothstep(.1f,.52f,catchLight.z);
        col += float3(.32f,.11f,.039f)*gauss((fire-.56f)*17.f)*gauss((n.x-.8f)*6.f);
        return col;
    }
    struct Surface { float4 pixel; float z; };
    void cover(thread Surface &d, float depth, float3 col, float alpha) {
        if (depth < d.z || alpha <= .0001f) return;
        d.pixel = mix(d.pixel, float4(saturate(col),1.f),alpha);
        if (alpha >= .5f) d.z = depth;
    }
    void satellite(thread Surface &s, float2 uv, float3 origin, float radius, float aa, int kind) {
        float2 p = (uv-origin.xy)/radius;
        float len = length(p);
        if (len>1.f+aa/radius) return;
        float3 n = normalize(float3(p,sqrt(sat(1.f-len*len))));
        float3 col = kind == 0 ? copper(n) : studio(n,kind == 1 ? float3(.11f,.42f,1.05f) : float3(.83f,.91f,1.04f));
        col += float3(.28f,.42f,.75f)*gauss((n.z-.25f)*14.f);
        cover(s,origin.z+n.z*radius,col,1.f-smoothstep(radius-aa,radius+aa,len*radius));
    }

    // Orthographic ring with a circular section. Projecting the ray to the nearest point
    // of the ellipse gives the transverse normal. Depth selects the visible half at a crossing.
    struct Track {
        float3 pt;
        float3 normal;
        float dist;
    };
    Track orbit(float2 uv, float angle, float roll, float radius) {
        float2 p = rot(uv,-angle);
        float2 q = abs(p);
        float ax = radius;
        float ay = radius*roll;
        float t = atan2(max(q.y,1.e-6f),max(q.x*roll,1.e-6f));
        for (int i=0;i<3;i++) {
            float c; float v = sincos(t,c);
            float2 v0 = float2(ax*c,ay*v);
            float2 v1 = float2(-ax*v,ay*c);
            float e = dot(v0-q,v1);
            float de = dot(v1,v1)-dot(v0,v0-q);
            t = clamp(t-e/max(.01f,de),0.f,.5f*PI);
        }
        float c; float v = sincos(t,c);
        c = copysign(c,p.x); v = copysign(v,p.y);
        float3 center = float3(rot(float2(c*ax,v*ay),angle), -v*radius*sqrt(1.f-roll*roll));
        float3 tangent = normalize(float3(rot(float2(-v,c*roll),angle),-c*sqrt(1.f-roll*roll)));
        float2 offset = uv-center.xy;
        float2 norm = normalize(float2(tangent.y,-tangent.x));
        return Track{ center,tangent,dot(offset,norm) };
    }
    void race(thread Surface &s, Track ring, float width, float aa, float offset, int kind) {
        float delta = ring.dist-offset;
        if (abs(delta) > width+aa) return;
        float3 t = ring.normal;
        float3 crossRay = normalize(float3(t.y,-t.x,0.f));
        float3 toEye = normalize(float3(0,0,1)-t.z*t);
        float d = clamp(delta/width,-1.f,1.f);
        float rise = sqrt(sat(1.f-d*d));
        float3 n = crossRay*d+toEye*rise;
        float3 col = kind==0 ? copper(n) : studio(n,float3(.40f,.69f,1.f));
        col += (kind==0 ? float3(.16f,.066f,.024f) : float3(.16f,.24f,.37f))*(.66f + .34f*n.z);
        col += float3(.55f,.49f,.42f)*gauss((d-.41f)*8.f)*(.30f+.7f*sat(.5f+ring.pt.x));
        float depth = ring.pt.z+width*rise/max(.1f,toEye.z);
        cover(s,depth,col,strip(delta,width,aa));
    }
    float3 bead(float longitude, float angle, float roll, float radius) {
        float c; float v = sincos(longitude,c);
        return radius*float3(rot(float2(c,v*roll),angle),-v*sqrt(1.f-roll*roll));
    }
    float4 plate(float2 uv, float aa) {
        float2 q = uv*uv;
        float d = powr(max(1.e-12f,dot(q,q)),.25f)-.894f;
        float3 col = float3(.018f,.038f,.085f);
        col += float3(.054f,.106f,.183f)*gauss(length(uv-float2(-.61f,.79f))*.98f);
        col += float3(.013f,.058f,.138f)*gauss(length(uv-float2(.54f,-.41f))*1.74f);
        col += float3(.17f,.24f,.34f)*gauss((d+.009f)*140.f)*sat(.49f+.70f*uv.y-.22f*uv.x);
        col += float3(.10f,.19f,.32f)*gauss((d+.003f)*115.f)*sat(-uv.y+.1f);
        return float4(col,1.f)*(1.f-smoothstep(-aa,aa,d));
    }
    float4 scene(float2 uv, float aa, float2 aim, bool icon) {
        Surface s = {icon ? plate(uv,aa) : float4(0.f),-5.f};
        float scale = icon ? 1.47f : 1.35f;
        float2 p = uv*scale-aim*float2(.061f,.067f);
        aa *= scale;
        if (icon) p.x += .016f;
        float angle = .449f+.21f*aim.x+.085f*aim.y;
        float roll = .35f+.19f*aim.y-.045f*aim.x;
        float rr = 1.175f;
        float r = .887f;
        float len = length(p);
        if (len > 1.35f+aa) return s.pixel;
        Track ring = orbit(p,angle,roll,rr);
        float3 a = bead(-.88f+aim.x*.46f+aim.y*.065f,angle,roll,rr);
        float3 b = bead(3.39f+aim.x*.55f,angle,roll,rr);
        float3 c = turn(float3(-.584f,.925f,.39f),aim*float2(.425f,.34f));
        a.z += .106f;
        b.z += .087f;
        if (icon) {
            float shadow = .66f*sat(2.6f-2.f*length(p+float2(-.035f,.09f)));
            s.pixel.rgb *= 1.f-shadow;
        }
        if (len <= r+aa) {
            float3 n = normalize(float3(p/r,sqrt(sat(1.f-sq(len/r)))));
            float3 m = localNormal(n,float2(aim.x*.96f,aim.y*.69f));
            float3 color = enamel(n,m,aa);
            float front = smoothstep(-.05f,.24f,ring.pt.z-r*n.z);
            color *= 1.f-.62f*front*gauss((ring.dist-.067f)*16.f);
            color += float3(.48f,.147f,.019f)*front*gauss(ring.dist*8.f)*(.33f+.67f*sat(ring.pt.x+.37f));
            if (a.z > r*n.z) color *= 1.f-.6f*gauss(length(p-a.xy+float2(-.025f,.055f))*5.f);
            cover(s,r*n.z,color,1.f-smoothstep(r-aa,r+aa,len));
        }
        race(s,ring,.033f,aa,0.f,0);
        race(s,ring,.0065f,aa,-.054f,1);
        satellite(s,p,a,.161f,aa,0);
        satellite(s,p,b,.106f,aa,1);
        satellite(s,p,c,.083f,aa,2);
        return s.pixel;
    }
    kernel void yskPlanet(texture2d<half,access::write> outTex [[texture(0)]],
                          constant float4 &settings [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
        uint2 size = uint2(outTex.get_width(),outTex.get_height());
        if (any(id>=size)) return;
        float pixel = 2.f/float(min(size.x,size.y));
        int samples = int(settings.w);
        float4 color = 0.f;
        for (int y=0;y<samples;y++) for (int x=0;x<samples;x++) {
            float2 uv = ((float2(id) + (float2(x,y)+.5f)/float(samples))-.5f*float2(size))*pixel;
            uv.y = -uv.y;
            color += scene(uv,.67f*pixel/float(samples),settings.xy,settings.z>.5f);
        }
        outTex.write(half4(color/float(samples*samples)),id);
    }
    """#
}
