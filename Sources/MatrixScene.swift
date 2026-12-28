import Metal
import Foundation

/// The small versions have a lower sampling density so the icon remains legible at 1x.
enum StudioMark:String,CaseIterable,Identifiable,Sendable {
    case fold,layers,knot,orbit,quiet
    var id:String {rawValue}
    var isMatrix:Bool {self != .orbit && self != .quiet}
    var asset:String {switch self {
    case .fold:"MatrixFold"
    case .layers:"MatrixLayers"
    case .knot:"MatrixKnot"
    case .orbit:"PlanetStill"
    case .quiet:""
    }}
    func name(_ ru:Bool)->String {
        switch self {
        case .fold:ru ? "Лента":"Ribbon"
        case .layers:ru ? "Слои":"Layers"
        case .knot:ru ? "Узел":"Knot"
        case .orbit:ru ? "Сфера":"Globe"
        case .quiet:ru ? "Без знака":"No mark"
        }
    }
}

/// Depth-tested parametric point surfaces. All geometry and light come from equations below.
/// The offscreen tool and the interactive viewport use the same path and sRGB color values.
final class MatrixScene:@unchecked Sendable {
    enum Failure:Error {case device,geometry,encode}
    let device:MTLDevice
    private let queue:MTLCommandQueue
    private let pipeline:MTLRenderPipelineState
    private let depth:MTLDepthStencilState

    init() throws {
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else {throw Failure.device}
        let library=try device.makeLibrary(source:Self.code,options:nil)
        let setup=MTLRenderPipelineDescriptor()
        setup.vertexFunction=library.makeFunction(name:"field")
        setup.fragmentFunction=library.makeFunction(name:"sampleBead")
        setup.depthAttachmentPixelFormat = .depth32Float
        let color=setup.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled=true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let ds=MTLDepthStencilDescriptor()
        ds.isDepthWriteEnabled=true
        ds.depthCompareFunction = .lessEqual
        guard let depth=device.makeDepthStencilState(descriptor:ds) else {throw Failure.device}
        self.device=device
        self.queue=queue
        self.depth=depth
        pipeline=try device.makeRenderPipelineState(descriptor:setup)
    }

    func depthTexture(_ side:Int) throws ->MTLTexture {
        guard (24...2048).contains(side) else {throw Failure.geometry}
        let info=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,width:side,height:side,mipmapped:false)
        info.usage = .renderTarget
        info.storageMode = .private
        guard let texture=device.makeTexture(descriptor:info) else {throw Failure.device}
        return texture
    }

    func encode(to target:MTLTexture,depthTexture z:MTLTexture,mark:StudioMark,aim:SIMD2<Float>,compact:Bool=false) throws -> MTLCommandBuffer {
        let w=target.width
        guard (24...2048).contains(w),target.height==w,z.width==w,z.height==w,
              target.pixelFormat == .bgra8Unorm,z.pixelFormat == .depth32Float,mark.isMatrix,
              aim.x.isFinite,aim.y.isFinite,let command=queue.makeCommandBuffer() else {throw Failure.geometry}
        let pass=MTLRenderPassDescriptor()
        let color=pass.colorAttachments[0]!
        color.clearColor=MTLClearColorMake(0,0,0,0)
        color.texture=target
        color.loadAction = .clear
        color.storeAction = .store
        pass.depthAttachment.texture=z
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth=1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else {throw Failure.encode}
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        let count:Int
        let mode:Int
        switch mark {
        case .fold:mode=0;count=compact ? 36*9:126*26
        case .layers:mode=1;count=3*(compact ? 8*8:23*23)
        case .knot:mode=2;count=compact ? 72*10:246*24
        case .orbit,.quiet:encoder.endEncoding();throw Failure.geometry
        }
        var settings=SIMD4<Float>(min(1.05,max(-1.05,aim.x)),min(1.05,max(-1.05,aim.y)),Float(w),Float(mode+(compact ? 10:0)))
        encoder.setVertexBytes(&settings,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
        encoder.drawPrimitives(type:.point,vertexStart:0,vertexCount:count)
        encoder.endEncoding()
        return command
    }

    private static let code = #"""
    #include <metal_stdlib>
    using namespace metal;
    constant float tau=6.28318530718f;
    struct Bead {
        float4 clip [[position]];
        float size [[point_size]];
        float3 rgb;
        float coverage;
        float edge;
        float3 tile;
    };
    float2 spin(float2 v,float a) {
        float c;float s=sincos(a,c);
        return float2(v.x*c-v.y*s,v.x*s+v.y*c);
    }
    float3 knot(float t) {
        float shaft=.475f+.214f*cos(3.f*t);
        return float3(shaft*sin(2.f*t),shaft*cos(2.f*t),.335f*sin(3.f*t));
    }
    float3 colorFor(float orange,float energy) {
        float3 blue=mix(float3(.038f,.085f,.23f),float3(.62f,.81f,1.f),energy*energy);
        float3 gold=mix(float3(.34f,.086f,.014f),float3(1.f,.83f,.63f),energy*energy);
        gold+=float3(.46f,.14f,.02f)*sin(energy*3.141593f);
        blue+=float3(.016f,.119f,.276f)*sin(energy*3.141593f);
        return mix(blue,gold,orange);
    }
    vertex Bead field(uint id [[vertex_id]],constant float4 &s [[buffer(0)]]) {
        bool small=s.w>9.f;
        int kind=int(s.w)%10;
        float3 p;
        float orange=0.f;
        float energy=.5f;
        float d=0.f;
        float2 steer=s.xy;
        float3 tile=0.f;
        if(kind==0) {
            // A half-twisted ribbon. Opposite endpoints meet with reversed cross-section.
            uint cols=small ? 36u:126u;
            uint rows=small ? 9u:26u;
            float t=tau*float(id%cols)/float(cols);
            float j=2.f*float(id/cols)/float(rows-1u)-1.f;
            float f=t*.5f+.44f+.30f*steer.x;
            float radius=.566f+j*.269f*cos(f);
            p=float3(radius*cos(t),radius*sin(t),j*.269f*sin(f)+.14f*sin(2.f*t-.33f));
            p.yz=spin(p.yz,.778f-.23f*steer.y);
            p.xz=spin(p.xz,-.24f-.41f*steer.x);
            p.xy=spin(p.xy,.41f);
            orange=smoothstep(-.18f,.18f,j*sin(f+.55f)-.15f+.49f*cos(t+.28f));
            energy=clamp(.53f+.29f*j*cos(f-.44f)+.28f*sin(t*2.f+.53f*steer.x)+.22f*p.z,.08f,1.f);
            d=(small ? .084f:.022f)*(1.f+.25f*abs(j))*(.8f+.38f*energy);
            if(abs(j)>.979f) {d*=1.24f;energy=clamp(energy+.20f,0.f,1.f);}
        } else if(kind==1) {
            uint n=small ? 8u:23u;
            int layer=int(id/(n*n));
            float2 uv=2.f*float2(id%n,(id/n)%n)/float(n-1u)-1.f;
            float angle=.68f-.36f*steer.x;
            float2 xy=spin(uv*.539f,angle);
            float h=float(layer-1);
            p=float3(xy,h*.387f);
            p.yz=spin(p.yz,-1.05f-.165f*steer.y);
            p.xy=spin(p.xy,-.09f+.078f*steer.x);
            float beam=exp2(-13.f*powr(abs(uv.y-.64f*uv.x+.14f-.37f*steer.x),2.f));
            bool border=max(abs(uv.x),abs(uv.y))>.98f;
            orange=layer==1 ? 1.f:(layer==2 && !border ? smoothstep(.49f,.65f,beam):0.f);
            energy=clamp(.43f-.22f*uv.x+.27f*uv.y+.13f*h+.35f*beam,.1f,.96f);
            if(border) {energy=clamp(energy+.28f,.47f,1.f);}
            d=(small ? .146f:.0505f)*(border ? 1.10f:.73f+.23f*energy);
            tile=float3(angle,-.09f+.078f*steer.x,cos(1.05f+.165f*steer.y));
        } else {
            uint rows=small ? 10u:24u;
            uint cols=small ? 72u:246u;
            float t=tau*float(id/rows)/float(cols);
            float a=tau*float(id%rows)/float(rows);
            float3 center=knot(t);
            float3 tangent=normalize(knot(t+.001f)-knot(t-.001f));
            float3 e=normalize(cross(tangent,float3(0,0,1)));
            float3 normal=e*cos(a)+cross(tangent,e)*sin(a);
            p=center+normal*.145f;
            p.xz=spin(p.xz,-.16f-.48f*steer.x);
            p.yz=spin(p.yz,.095f-.44f*steer.y);
            p.xy=spin(p.xy,.11f);
            orange=smoothstep(-.08f,.055f,.44f*cos(2.f*t+.12f)+.27f*sin(a+2.f*t)-.19f);
            energy=clamp(.54f+.34f*dot(normal,normalize(float3(-.6f,.87f,.82f)))+.36f*p.z,.08f,1.f);
            d=(small ? .075f:.023f)*(.81f+.45f*energy);
        }
        float scale=(kind==1 ? 1.065f:1.04f)/(1.f-p.z*.19f);
        float2 pos=p.xy*scale+.04f*s.xy;
        float size=d*s.z*scale*.5f;
        Bead o;
        o.tile=tile;
        o.clip=float4(pos,.5f-.42f*p.z,1);
        o.rgb=colorFor(orange,energy);
        o.rgb*=clamp(.90f+.43f*p.z,.52f,1.12f);
        o.size=max(1.45f,size);
        o.coverage=min(1.f,size/1.26f);
        o.edge=clamp(1.42f/o.size,.08f,.98f);
        return o;
    }
    fragment half4 sampleBead(Bead bead [[stage_in]],float2 uv [[point_coord]]) {
        float2 v=uv*2.f-1.f;
        bool tile=bead.tile.z>.02f;
        if(tile) {
            v=spin(float2(v.x,-v.y),-bead.tile.y);
            v.y/=bead.tile.z;
            v=spin(v,-bead.tile.x)*1.31f;
        }
        float r=tile ? powr(dot(v*v,v*v),.25f):length(v);
        float alpha=(1.f-smoothstep(1.f-bead.edge,1.f,r))*bead.coverage;
        if(alpha<.012f) discard_fragment();
        float3 n=float3(v.x,-v.y,sqrt(max(.0f,1.f-dot(v,v))));
        float light=dot(n,normalize(float3(-.32f,.45f,.824f)));
        float3 c=bead.rgb*(.65f+.45f*light);
        c+=float3(.39f,.39f,.42f)*powr(max(.0f,light),23.f);
        if(tile) {
            c=bead.rgb*(.94f+.21f*v.y+.2f*saturate(.5f-v.x));
            c+=float3(.31f,.29f,.26f)*saturate(2.f*v.y-1.f);
        }
        return half4(half3(saturate(c))*half(alpha),half(alpha));
    }
    """#
}
