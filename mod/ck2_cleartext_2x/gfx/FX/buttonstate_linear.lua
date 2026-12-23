-- ClearText 4.1. CK2 selects buttonstate.lua at 1x and the linear variant
-- when scaling. The installer generates the Point variant from this file.
local filter = "Linear"
local resolve = filter == "Point" and "resolvePoint" or "resolveText"
Samplers = {
    MapTexture = {
        Index = 0, MinFilter = filter, MagFilter = filter, MipFilter = "None",
        AddressU = "Clamp", AddressV = "Clamp"
    }
}
AddSamplers()
Includes = {}
Defines = {}
BlendState = {
    BlendEnable = true, AlphaTest = false, SourceBlend = "src_alpha", DestBlend = "inv_src_alpha"
}
DeclareShared([[
CONSTANT_BUFFER( 0, 0 )
{
    float4x4 WorldViewProjectionMatrix;
    float4 Color;
    float vXOffset;
};
]])
DeclareVertex([[
struct VS_INPUT
{
    float3 pos : POSITION;
    float2 uv : TEXCOORD0;
};
]])
DeclareVertex([[
struct VS_OUTPUT
{
    float4 pos : POSITION;
    float2 uv : TEXCOORD0;
};
]])
DeclareShader("ButtonVertex", [[
VS_OUTPUT main( VS_INPUT data )
{
    VS_OUTPUT result;
    result.pos = mul(float4(data.pos, 1.0), WorldViewProjectionMatrix);
    result.uv = data.uv + float2(vXOffset, 0.0);
    return result;
}
]])
local function makePass(name, effect)
    local frag = "Button"..name
    DeclareShader(frag, [[
#ifdef CT_CACHE
float3 inkColor(float idx)
{
    if (idx < 0.5) return float3(255.0, 255.0, 255.0)/255.0;
    if (idx < 1.5) return float3(0.0, 0.0, 0.0)/255.0;
    if (idx < 2.5) return float3(255.0, 189.0, 0.0)/255.0;
    if (idx < 3.5) return float3(219.0, 203.0, 71.0)/255.0;
    if (idx < 4.5) return float3(0.0, 159.0, 3.0)/255.0;
    if (idx < 5.5) return float3(44.0, 171.0, 50.0)/255.0;
    if (idx < 6.5) return float3(255.0, 50.0, 50.0)/255.0;
    if (idx < 7.5) return float3(181.0, 61.0, 61.0)/255.0;
    if (idx < 8.5) return float3(176.0, 176.0, 176.0)/255.0;
    if (idx < 9.5) return float3(195.0, 176.0, 145.0)/255.0;
    if (idx < 10.5) return float3(0.0, 0.0, 255.0)/255.0;
    if (idx < 11.5) return float3(100.0, 100.0, 255.0)/255.0;
    if (idx < 12.5) return float3(24.0, 112.0, 26.0)/255.0;
    if (idx < 13.5) return float3(124.0, 24.0, 24.0)/255.0;
    if (idx < 14.5) return float3(50.0, 255.0, 50.0)/255.0;
    if (idx < 15.5) return float3(255.0, 0.0, 255.0)/255.0;
    return float3(1.0,1.0,1.0);
}
// The reserved colour range excludes CK2 UI artwork, including the frame masks.
bool marked(float4 c)
{
    return c.r > 191.5/255.0 && c.g > 7.5/255.0 && c.g < 71.5/255.0 && c.b > 227.5/255.0 && c.b < 243.5/255.0 && c.a > 0.999;
}
float4 tap(float2 p, float2 dims)
{
    return texelFetch2D(MapTexture, int2(clamp(p, float2(0.0,0.0), dims - 1.0)), 0);
}
// Reconstruct the background locally only on partially covered character edges.
float4 nearby(float2 p, float2 dims, float radius)
{
    float4 a=tap(p+float2(-radius,0.0),dims);
    float4 b=tap(p+float2(radius,0.0),dims);
    float4 c=tap(p+float2(0.0,-radius),dims);
    float4 d=tap(p+float2(0.0,radius),dims);
    float4 ok = float4(marked(a)?0.0:1.0,marked(b)?0.0:1.0,marked(c)?0.0:1.0,marked(d)?0.0:1.0);
    float count = dot(ok,float4(1.0,1.0,1.0,1.0));
    if (count < 0.5) return float4(0.0,0.0,0.0,-1.0);
    return (a*ok.x+b*ok.y+c*ok.z+d*ok.w)/count;
}
// Work in premultiplied colour. Hidden RGB in transparent padding must stay hidden.
float4 ctPremul(float4 s)
{
    return float4(s.rgb*s.a,s.a);
}
// Exclude encoded text even on the outer ring of the reconstruction stencil.
float4 ctOuter(float2 p, float2 dims, float4 inner)
{
    float4 v=tap(p,dims);
    return marked(v) ? inner : ctPremul(v);
}
// The structure tensor includes the alpha gradient so silhouettes are treated
// like interior contours. The two components encode double the edge angle.
float3 ctTensor(float4 x, float4 y)
{
    float xx=dot(x,x), yy=dot(y,y);
    return float3(xx-yy,2.0*dot(x,y),xx+yy);
}
// A compact two-lobe radial kernel. Stretch parallel to a line, narrow across it.
float ctWeight(float2 p, float3 metric)
{
    float q=min(1.0,0.25*dot(float3(p.x*p.x, p.x*p.y, p.y*p.y),metric));
    float u=1.0-q;
    return u*u*u*u*(1.0-4.0*q);
}
float4 refineUI(float2 n, float2 dims, float2 f, float4 a, float4 b, float4 c, float4 d)
{
    a=ctPremul(a);
    b=ctPremul(b);
    c=ctPremul(c);
    d=ctPremul(d);
    float4 lo=min(min(a,b),min(c,d));
    float4 hi=max(max(a,b),max(c,d));
    if (hi.a < 0.001) return float4(0.0,0.0,0.0,0.0);
    if (all(equal(lo,hi))) return float4(a.rgb/a.a,a.a);

    float4 wa=ctOuter(n+float2(-1,0),dims,a);
    float4 wc=ctOuter(n+float2(-1,1),dims,c);
    float4 eb=ctOuter(n+float2(2,0),dims,b);
    float4 ed=ctOuter(n+float2(2,1),dims,d);
    float4 na=ctOuter(n+float2(0,-1),dims,a);
    float4 nb=ctOuter(n+float2(1,-1),dims,b);
    float4 sc=ctOuter(n+float2(0,2),dims,c);
    float4 sd=ctOuter(n+float2(1,2),dims,d);


    float3 tensor = lerp(
        lerp(ctTensor(b-wa,c-na),ctTensor(eb-a,d-nb),f.x),
        lerp(ctTensor(d-wc,sc-a),ctTensor(ed-c,sd-b),f.x),f.y);
    float2 orientation = tensor.xy/(tensor.z+0.013);
    float3 metric = float3(1.0,0.0,1.0)
         + 0.37*float3(orientation.x,2.0*orientation.y,-orientation.x);
    float4 sum = float4(0.0,0.0,0.0,0.0);
    float2 moment=float2(0.0,0.0);
    float norm = 0.0;
    float w;
    w=ctWeight(float2(0,0)-f,metric); sum+=w*a; norm+=w; moment+=w*float2(0,0);
    w=ctWeight(float2(1,0)-f,metric); sum+=w*b; norm+=w; moment+=w*float2(1,0);
    w=ctWeight(float2(0,1)-f,metric); sum+=w*c; norm+=w; moment+=w*float2(0,1);
    w=ctWeight(float2(1,1)-f,metric); sum+=w*d; norm+=w; moment+=w*float2(1,1);
    w=ctWeight(float2(0,-1)-f,metric); sum+=w*na; norm+=w; moment+=w*float2(0,-1);
    w=ctWeight(float2(1,-1)-f,metric); sum+=w*nb; norm+=w; moment+=w*float2(1,-1);
    w=ctWeight(float2(0,2)-f,metric); sum+=w*sc; norm+=w; moment+=w*float2(0,2);
    w=ctWeight(float2(1,2)-f,metric); sum+=w*sd; norm+=w; moment+=w*float2(1,2);
    w=ctWeight(float2(-1,0)-f,metric); sum+=w*wa; norm+=w; moment+=w*float2(-1,0);
    w=ctWeight(float2(-1,1)-f,metric); sum+=w*wc; norm+=w; moment+=w*float2(-1,1);
    w=ctWeight(float2(2,0)-f,metric); sum+=w*eb; norm+=w; moment+=w*float2(2,0);
    w=ctWeight(float2(2,1)-f,metric); sum+=w*ed; norm+=w; moment+=w*float2(2,1);

    // A truncated ellipse is not symmetric between samples. Cancel the bias
    // of its first moment on ramps, using central differences for stability.
    moment = (moment-f*norm)*0.5;
    float4 gx = lerp(lerp(b-wa,eb-a,f.x),lerp(d-wc,ed-c,f.x),f.y);
    float4 gy = lerp(lerp(c-na,d-nb,f.x),lerp(sc-a,sd-b,f.x),f.y);
    sum -= moment.x*gx+moment.y*gy;

    // Stop negative lobes from drawing dark or bright outlines beyond the local range.
    float4 extra=min(0.05*(hi-lo),float4(0.012,0.012,0.012,0.0));
    float4 result=clamp(sum/max(norm,0.05),lo-extra,hi+extra);
    return float4(saturate(result.rgb/max(result.a,0.0001)),result.a);
}
// Two 3-bit pairs in RG represent a 2x2 block in reading order.
// Accumulate premultiplied ink so adjacent colours keep their own weight.
float4 ctInk(float4 value, float2 wx, float2 wy)
{
    if (!marked(value)) return float4(0.0,0.0,0.0,0.0);
    float3 code = floor(value.rgb*255.0 + 0.5) - float3(192.0,8.0,228.0);
    float2 rows = wx.x*floor(code.xy/8.0) + wx.y*mod(code.xy,8.0);
    return float4(inkColor(code.z),1.0)*(dot(rows,wy)/7.0);
}

float4 ctBackground(float2 p, float2 dims)
{
    float4 bg = nearby(p,dims,1.0);
    if (bg.a<0.0) bg=nearby(p,dims,2.0);
    if (bg.a<0.0) bg=nearby(p,dims,3.0);
    if (bg.a<0.0) bg=float4(0.04,0.04,0.06,0.9);
    return bg;
}

float4 resolvePoint(float2 uv, float4 original)
{
    // At 1:1, CK2 already selects the right texel. Keep all other art exact.
    if (!marked(original)) return original;
    float2 halfWeights = float2(0.5,0.5);
    float4 ink = ctInk(original,halfWeights,halfWeights);
    if (ink.a >= 1.0) return ink;
    float2 dims = float2(textureSize2D(MapTexture,0));
    // Match the weight of the hinted 1x font on thin, partially covered stems.
    ink *= 1.0 + 0.55*(1.0-ink.a);
    return ink + (1.0-ink.a)*ctBackground(floor(uv*dims),dims);
}

float4 resolveText(float2 uv, float4 original)
{
    float2 dims = float2(textureSize2D(MapTexture,0));
    float2 pos = uv*dims;
    float2 hx = ddx(pos), hy = ddy(pos);
    float step2 = max(dot(hx,hx),dot(hy,hy));
    float zoom = 1.0 - smoothstep(0.35,0.86,step2);
    // Undo the half-texel inset and CK2's diagonal offset in cache units.
    float2 grid = uv*(dims - 1.0) + 0.5 + float2(-0.5,0.5)*min(uv.x,uv.y);
    float2 width = clamp(abs(float2(ddx(grid.x),ddy(grid.y))),0.5,1.0);
    float2 p = floor(grid);
    float4 value=tap(p,dims);

    // Per-axis overlap of one output pixel with up to three half-texels.
    // The minimum width gives bilinear interpolation above 2x. At aligned
    // 2x centres a single quadrant has unit weight and no neighbours are read.
    float2 f = frac(grid)-0.5;
    float2 side = step(float2(0.0,0.0),f);
    float2 dir = side*2.0-1.0;
    float2 across = max(0.5-abs(f)/width,0.0);
    float2 outer = max(0.5-(0.5-abs(f))/width,0.0);
    float2 own = 1.0-across-outer;
    float2 wx = lerp(float2(own.x,across.x),float2(across.x,own.x),side.x);
    float2 wy = lerp(float2(own.y,across.y),float2(across.y,own.y),side.y);
    float2 nx = float2(side.x,1.0-side.x)*outer.x;
    float2 ny = float2(side.y,1.0-side.y)*outer.y;
    float4 ink = ctInk(value,wx,wy);
    if (outer.x > 0.001) ink += ctInk(tap(p+float2(dir.x,0.0),dims),nx,wy);
    if (outer.y > 0.001) ink += ctInk(tap(p+float2(0.0,dir.y),dims),wx,ny);
    if (outer.x*outer.y > 0.001) ink += ctInk(tap(p+dir,dims),nx,ny);
    if (ink.a >= 0.999) return ink;
    if (marked(value)) return ink + (1.0-ink.a)*ctBackground(p,dims);
    if (ink.a > 0.0) return ink + (1.0-ink.a)*value;

    // The hardware-filtered sample can still include a neighbouring marker.
    float2 n=floor(pos-0.5);
    float4 a=tap(n,dims), b=tap(n+float2(1.0,0.0),dims);
    float4 c=tap(n+float2(0.0,1.0),dims), d=tap(n+float2(1.0,1.0),dims);
    if (marked(a) || marked(b) || marked(c) || marked(d)) return value;
    if (zoom <= 0.0) return original;
    return lerp(original, refineUI(n,dims,pos-0.5-n,a,b,c,d),zoom);
}
#endif
float4 main( VS_OUTPUT data ) : COLOR
{
    float4 sampleColor = tex2D(MapTexture, data.uv);
#ifdef CT_CACHE
    sampleColor = ]] .. resolve .. [[(data.uv, sampleColor);
#endif
    ]] .. effect .. [[
    return sampleColor * Color;
}
]])
    return { VertexShader = "ButtonVertex", PixelShader = frag, ShaderModel = 3 }
end
Up = makePass("Up","")
Over = makePass("Over","sampleColor.rgb += float3(0.1, 0.1, 0.1);")
Down = makePass("Down","sampleColor.rgb -= float3(0.1, 0.1, 0.1);")
Disable = makePass("Disable","float grey = dot(sampleColor.rgb, float3(0.212671, 0.715160, 0.072169)); sampleColor.rgb = float3(grey, grey, grey);")
