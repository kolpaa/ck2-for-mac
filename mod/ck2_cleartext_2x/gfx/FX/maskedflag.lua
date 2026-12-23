-- ClearText 3.0. Banner layers on a magnified interface.
Samplers = {
    BaseTexture = { Index = 0, MinFilter = "Linear", MagFilter = "Linear", MipFilter = "None", AddressU = "Clamp", AddressV = "Clamp" },
    MaskTexture = { Index = 1, MinFilter = "Linear", MagFilter = "Linear", MipFilter = "None", AddressU = "Clamp", AddressV = "Clamp" }
}
AddSamplers()
Defines = {}
Includes = {}
BlendState = { BlendEnable = true, AlphaTest = false, SourceBlend = "src_alpha", DestBlend = "inv_src_alpha" }
DeclareShared([[
CONSTANT_BUFFER( 0, 0 )
{
    float4x4 WorldViewProjectionMatrix;
    float4 FlagCoords;
    float4 FlagSize;
};
]])
DeclareVertex([[
struct VS_INPUT
{
    float4 pos : POSITION;
    float4 uv : TEXCOORD0;
};
]])
DeclareVertex([[
struct VS_OUTPUT
{
    float4 pos : POSITION;
    float4 uv : TEXCOORD0;
};
]])
DeclareShader("BannerUV", [[
VS_OUTPUT main( VS_INPUT v )
{
    VS_OUTPUT r;
    r.pos = mul(v.pos, WorldViewProjectionMatrix);
    r.uv.xy = FlagCoords.zw + v.uv.xy/FlagCoords.xy + (float2(0.5,0.5)-v.uv.xy)/FlagSize.xy;
    r.uv.zw = v.uv.zw;
    return r;
}
]])
local function layer(name, adjust)
    local shader = "Banner"..name
    DeclareShader(shader, [[
// Lightweight cubic magnification for layered artwork in an atlas.
// Combine the two positive lobes into one bilinear fetch per axis.
// Keep colour changes small on transparent edges and stay inside one cell.
float4 ctLayer(float2 uv)
{
    float4 raw = tex2D(BaseTexture,uv);
#ifdef CT_CACHE
    float2 sz = float2(textureSize2D(BaseTexture,0));
    float2 p = uv*sz;
    float2 dx = ddx(p), dy = ddy(p);
    float power = 1.0-smoothstep(0.42,0.98,max(dot(dx,dx),dot(dy,dy)));
    if (power < 0.001) return raw;
    float2 low = FlagCoords.zw*sz+0.5;
    float2 high = low+sz/FlagCoords.xy-1.0;
    float2 a = floor(p-0.5)+0.5;
    float2 f = p-a;
    float2 tail = 0.72*f*(1.0-f);
    float2 ratio = (f*f*(3.0-2.0*f)+tail*(1.0-f))/(1.0+tail);
    float2 mid = clamp(a+ratio,low,high)/sz;
    float2 left = clamp(a-1.0,low,high)/sz;
    float2 right = clamp(a+2.0,low,high)/sz;
    float4 core = tex2D(BaseTexture,mid);
    float4 x = lerp(tex2D(BaseTexture,float2(left.x,mid.y)),tex2D(BaseTexture,float2(right.x,mid.y)),f.x);
    float4 y = lerp(tex2D(BaseTexture,float2(mid.x,left.y)),tex2D(BaseTexture,float2(mid.x,right.y)),f.y);
    float4 lift = tail.x*(core-x)+tail.y*(core-y);
    return lerp(raw, saturate(core+clamp(lift,-0.072,0.072)),power);
#else
    return raw;
#endif
}

float4 main( VS_OUTPUT data ) : COLOR
{
    float4 c = ctLayer(data.uv.xy);
    ]] .. adjust .. [[
    c.a = tex2D(MaskTexture,data.uv.zw).a;
    return c;
}
]])
    return { VertexShader = "BannerUV", PixelShader = shader, ShaderModel = 3 }
end
Up = layer("Up","")
Over = layer("Over","c.rgb += float3(0.1,0.1,0.1);")
Down = layer("Down","c.rgb -= float3(0.1,0.1,0.1);")
Disable = layer("Disable","float grey=dot(c.rgb,float3(0.212671,0.715160,0.072169)); c.rgb=float3(grey,grey,grey);")
