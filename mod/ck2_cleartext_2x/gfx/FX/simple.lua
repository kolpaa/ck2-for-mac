-- ClearText for CK2. Use 2x coverage for marked glyph sheets only.
Samplers = {
    SimpleTexture = {
        Index = 0, MagFilter = "Linear", MinFilter = "Linear",
        MipFilter = "Linear", AddressU = "Wrap", AddressV = "Wrap"
    }
}
AddSamplers()
Includes = {}
BlendState = {
    BlendEnable = true, AlphaTest = false,
    SourceBlend = "SRC_ALPHA", DestBlend = "INV_SRC_ALPHA"
}
Defines = {}
DeclareVertex([[
struct VS_INPUT
{
    float4 position : POSITION;
    float2 uv : TEXCOORD0;
    float4 tint : COLOR;
};
]])
DeclareVertex([[
struct VS_OUTPUT
{
    float4 position : POSITION;
    float2 uv : TEXCOORD0;
    float4 tint : TEXCOORD1;
};
]])
DeclareShared([[
CONSTANT_BUFFER( 0, 0 )
{
    float4x4 Matrix;
};
]])
Simple = {
    VertexShader = "ClearVertex", PixelShader = "ClearFragment", ShaderModel = 3
}
DeclareShader("ClearVertex", [[
VS_OUTPUT main( VS_INPUT inputData )
{
    VS_OUTPUT result;
    result.position = mul(inputData.position, Matrix);
    result.uv = inputData.uv;
    result.tint = inputData.tint;
    return result;
}
]])
DeclareShader("ClearFragment", [[
#ifdef CT_CACHE
// Integrate a screen pixel over the 2x sheet between 1x and 2x. Its span is
// at most three texels per axis. Two linear samples per axis give the exact
// box weights (one tap on each side, both sharing the centre texel).
float ctGlyph(float2 uv, float2 span)
{
    float2 size = float2(textureSize2D(SimpleTexture,0));
    float2 t = uv*size;
    float2 centre = floor(t)+0.5;
    float2 offset = 2.0*(t-centre);
    float2 left = max(1.0-(1.0+offset)/span,0.0);
    float2 right = max(1.0-(1.0-offset)/span,0.0);
    float2 lo = (centre-left)/size;
    float2 hi = (centre+right)/size;
    return 0.25*(tex2D(SimpleTexture,lo).a + tex2D(SimpleTexture,hi).a
               + tex2D(SimpleTexture,float2(lo.x,hi.y)).a
               + tex2D(SimpleTexture,float2(hi.x,lo.y)).a);
}
#endif
float paletteIndex(float3 rgbColor)
{
    float3 c = rgbColor*255.0;
    if (distance(c, float3(255.0, 255.0, 255.0)) < 1.0) return 0.0;
    if (distance(c, float3(0.0, 0.0, 0.0)) < 1.0) return 1.0;
    if (distance(c, float3(255.0, 189.0, 0.0)) < 1.0) return 2.0;
    if (distance(c, float3(219.0, 203.0, 71.0)) < 1.0) return 3.0;
    if (distance(c, float3(0.0, 159.0, 3.0)) < 1.0) return 4.0;
    if (distance(c, float3(44.0, 171.0, 50.0)) < 1.0) return 5.0;
    if (distance(c, float3(255.0, 50.0, 50.0)) < 1.0) return 6.0;
    if (distance(c, float3(181.0, 61.0, 61.0)) < 1.0) return 7.0;
    if (distance(c, float3(176.0, 176.0, 176.0)) < 1.0) return 8.0;
    if (distance(c, float3(195.0, 176.0, 145.0)) < 1.0) return 9.0;
    if (distance(c, float3(0.0, 0.0, 255.0)) < 1.0) return 10.0;
    if (distance(c, float3(100.0, 100.0, 255.0)) < 1.0) return 11.0;
    if (distance(c, float3(24.0, 112.0, 26.0)) < 1.0) return 12.0;
    if (distance(c, float3(124.0, 24.0, 24.0)) < 1.0) return 13.0;
    if (distance(c, float3(50.0, 255.0, 50.0)) < 1.0) return 14.0;
    if (distance(c, float3(255.0, 0.0, 255.0)) < 1.0) return 15.0;
    return -1.0;
}
float4 main( VS_OUTPUT data ) : COLOR
{
    // Each atlas is 1024 texels wide. Cached button labels may be
    // drawn into a logical-resolution buffer before GUI scaling.
    float inCache = ddy(data.uv.y);
    float footprint = abs(ddx(data.uv.x)) * 1024.0;
    float4 sampleColor = tex2D(SimpleTexture, data.uv);
    float3 key = sampleColor.rgb * 255.0 - float3(254.0, 252.0, 249.0);
    if (data.uv.x < 0.25 && data.uv.y < 0.5 && dot(key, key) < 0.02)
    {
        // An independent tag in unused atlas space prevents false matches on artwork.
        float4 tag = tex2D(SimpleTexture, float2(0.375, 0.75)) * 255.0;
        float4 delta = tag - float4(35.0, 174.0, 113.0, 219.0);
        if (dot(delta, delta) < 0.1)
        {
#ifdef CT_CACHE
            // Offscreen render targets have positive V derivatives in CK2 OpenGL.
            // A cached texel stores two 3-bit coverage pairs and a palette index.
            // Ordinary UI text and custom colours still follow the normal paths.
            if (inCache > 0.0 && footprint > 0.90 && footprint < 1.10 && data.tint.a > 0.999)
            {
                float index = paletteIndex(data.tint.rgb);
                if (index >= 0.0)
                {
                    float2 mid = data.uv*2.0 + float2(0.5, 0.0);
                    float2 offset = float2(0.5/1024.0, inCache*0.5);
                    float4 cell;
                    cell.x = tex2D(SimpleTexture, mid - offset).a;
                    cell.y = tex2D(SimpleTexture, mid + float2(offset.x, -offset.y)).a;
                    cell.z = tex2D(SimpleTexture, mid + float2(-offset.x, offset.y)).a;
                    cell.w = tex2D(SimpleTexture, mid + offset).a;
                    cell = floor(cell * 7.0 + 0.5);
                    if (dot(cell,cell) < 0.5) return float4(0.0, 0.0, 0.0, 0.0);
                    return float4(192.0+cell.x*8.0+cell.y, 8.0+cell.z*8.0+cell.w, 228.0+index, 255.0)/255.0;
                }
            }
#endif
            if (footprint >= 0.999)
            {
                // Preserve the hinted layer at native size.
                sampleColor.rgb = float3(1.0, 1.0, 1.0);
            }
            else
            {
                float2 hi = data.uv * 2.0 + float2(0.5, 0.0);
#ifdef CT_CACHE
                float2 span = float2(footprint,abs(inCache)*float(textureSize2D(SimpleTexture,0).y))*2.0;
                if (max(span.x,span.y) > 1.001)
                    sampleColor = float4(1.0,1.0,1.0,ctGlyph(hi,clamp(span,1.0,2.0)));
                else
#endif
                    sampleColor = tex2D(SimpleTexture,hi);
            }
        }
    }
    return data.tint * sampleColor;
}
]])
