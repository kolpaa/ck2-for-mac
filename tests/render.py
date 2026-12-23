"""Offscreen macOS regression tests for CK2 text. Run with python3 tests/render.py."""
from ctypes import CDLL, byref, c_char_p, c_float, c_int, c_uint, c_void_p, create_string_buffer
from pathlib import Path
import unittest


FX = Path(__file__).resolve().parents[1] / "mod/ck2_cleartext_2x/gfx/FX"
GL = CDLL("/System/Library/Frameworks/OpenGL.framework/OpenGL")
TEXTURE, FRAMEBUFFER, RGBA8, RGBA, UBYTE = 0x0DE1, 0x8D40, 0x8058, 0x1908, 0x1401
SIDE, PATCH = 384, 16
SCALES = tuple(i / 100 for i in range(100, 301))


def shader(entry):
    # Mirror the GLSL aliases used in CK2's defines.fxh, then run the real Lua shader body.
    header = """#version 120
#extension GL_EXT_gpu_shader4 : require
#define CT_CACHE
#define tex2D texture2D
#define float2 vec2
#define float3 vec3
#define float4 vec4
#define int2 ivec2
#define ddx dFdx
#define ddy dFdy
#define frac fract
#define lerp mix
#define saturate(x) clamp(x, 0.0, 1.0)
uniform sampler2D MapTexture;
uniform float scale;
"""
    if entry == "ctGlyph":
        # Exercise the whole path, including atlas detection and the signed UV derivatives.
        code = (FX / "simple.lua").read_text().split('DeclareShader("ClearFragment", [[', 1)[1]
        code = code.split("]])", 1)[0].replace("main( VS_OUTPUT data ) : COLOR", "glyph(VS_OUTPUT data)")
        return (header + """
#define SimpleTexture MapTexture
struct VS_OUTPUT { vec2 uv; vec4 tint; };
""" + code + """
void main() {
    vec2 size = vec2(textureSize2D(MapTexture, 0));
    vec2 pos = vec2(560.25, 64.75) + gl_FragCoord.xy * vec2(2.0, -2.0) / scale;
    vec2 uv = (pos / size - vec2(0.5, 0.0)) * 0.5;
    gl_FragColor = glyph(VS_OUTPUT(uv, vec4(1.0)));
}
""").encode()
    code = (FX / "buttonstate_linear.lua").read_text().split("DeclareShader(frag, [[", 1)[1]
    # For linear, centre the patch where the inset and diagonal shift cancel at 2x.
    # For point, sample away from texel centres to expose any accidental interpolation.
    origin = "vec2(319.625, 320.375)" if entry == "resolvePoint" else "vec2(120.0, 248.0)"
    return (header + code.split("float4 main(", 1)[0] + f"""
void main() {{
    vec2 size = vec2(textureSize2D(MapTexture, 0));
    vec2 uv = ({origin} + gl_FragCoord.xy / scale) / size;
    gl_FragColor = {entry}(uv, texture2D(MapTexture, uv));
}}
""").encode()


def texture(width, data=None, height=None, point=False):
    tex = c_uint()
    GL.glGenTextures(1, byref(tex))
    GL.glBindTexture(TEXTURE, tex)
    for param in (0x2800, 0x2801):  # MAG/MIN_FILTER = NEAREST or LINEAR, no mipmaps
        GL.glTexParameteri(TEXTURE, param, 0x2600 if point else 0x2601)
    GL.glTexImage2D(TEXTURE, 0, RGBA8, width, height or width, 0, RGBA, UBYTE, data)
    return tex


class TextShaders(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        fmt, ctx = c_void_p(), c_void_p()
        accelerated = (c_int * 2)(73, 0)  # kCGLPFAAccelerated, default legacy profile
        if (GL.CGLChoosePixelFormat(accelerated, byref(fmt), byref(c_int()))
                or GL.CGLCreateContext(fmt, None, byref(ctx)) or GL.CGLSetCurrentContext(ctx)):
            raise RuntimeError("Cannot create a macOS OpenGL compatibility context")
        GL.CGLReleasePixelFormat(fmt)
        cls.addClassCleanup(GL.CGLReleaseContext, ctx)
        cls.addClassCleanup(GL.CGLSetCurrentContext, None)

        output = texture(int(PATCH * max(SCALES)))
        fb = c_uint()
        GL.glGenFramebuffersEXT(1, byref(fb))
        GL.glBindFramebufferEXT(FRAMEBUFFER, fb)
        GL.glFramebufferTexture2DEXT(FRAMEBUFFER, 0x8CE0, TEXTURE, output, 0)
        if GL.glCheckFramebufferStatusEXT(FRAMEBUFFER) != 0x8CD5:
            raise RuntimeError("Incomplete offscreen framebuffer")

    def use(self, entry):
        frag = GL.glCreateShader(0x8B30)  # FRAGMENT_SHADER
        GL.glShaderSource(frag, 1, byref(c_char_p(shader(entry))), None)
        GL.glCompileShader(frag)
        prog = GL.glCreateProgram()
        GL.glAttachShader(prog, frag)
        GL.glLinkProgram(prog)
        ok = c_int()
        GL.glGetProgramiv(prog, 0x8B82, byref(ok))  # LINK_STATUS
        if not ok.value:
            log = create_string_buffer(8192)
            GL.glGetShaderInfoLog(frag, len(log), None, log)
            errors = log.value
            GL.glGetProgramInfoLog(prog, len(log), None, log)
            raise RuntimeError((errors + log.value).decode())
        GL.glUseProgram(prog)
        self.scale = GL.glGetUniformLocation(prog, b"scale")

    def render(self, scale):
        n = int(PATCH * scale)
        GL.glViewport(0, 0, n, n)
        GL.glUniform1f(self.scale, c_float(scale))
        GL.glRecti(-1, -1, 1, 1)
        data = create_string_buffer(n * n * 4)
        GL.glReadPixels(0, 0, n, n, RGBA, UBYTE, data)
        self.assertEqual(GL.glGetError(), 0)
        return data.raw

    def check_stroke(self, axis, offset, scale):
        data = self.render(scale)
        gray = data[::4]
        self.assertTrue(gray == data[1::4] == data[2::4], "marker colour leaked")
        self.assertEqual(min(data[3::4]), 255)
        self.assertAlmostEqual(sum(gray) / (len(gray) * 255), 0.25, delta=0.035)
        if scale == 2:
            n = PATCH * 2
            expected = (255 if (i % n, i // n)[axis] % 4 == offset else 0 for i in range(n * n))
            error = sum(abs(g - e) for g, e in zip(gray, expected)) / (len(gray) * 255)
            self.assertLess(error, 0.05, "2x stroke shifted or blurred")
        else:
            self.assertGreater(sum(8 < g < 247 for g in gray), len(gray) * 0.1, "aliased edges")

    def test_half_texel_strokes(self):
        # A white half-width stroke on black every two cached texels. Exercise
        # both orientations and both halves of each packed coverage pair.
        self.use("resolveText")
        black = bytes((0, 0, 0, 255))
        vertical = ((56, 56), (7, 7))
        horizontal = ((63, 0), (0, 63))
        for axis, pairs in enumerate((vertical, horizontal)):
            for offset, (a, b) in enumerate(pairs):
                mark = bytes((192 + a, 8 + b, 228, 255))
                tile = (mark + black) * SIDE if axis == 0 else mark * SIDE + black * SIDE
                tex = texture(SIDE, tile * (SIDE // 2))
                for scale in SCALES:
                    with self.subTest(axis="xy"[axis], offset=offset, scale=scale):
                        self.check_stroke(axis, offset, scale)
                GL.glDeleteTextures(1, byref(tex))

    def test_native_point(self):
        self.use("resolvePoint")
        half = bytes((248, 64, 228, 255))
        black = bytes((0, 0, 0, 255))
        art = black + bytes((255, 71, 243, 254)) + black  # close to a marker, but translucent
        tex = texture(SIDE, (half + art) * (SIDE * SIDE // 4), point=True)
        data = self.render(1)
        GL.glDeleteTextures(1, byref(tex))
        for i in range(0, len(data), 16):
            self.assertEqual(data[i + 3:i + 16], b"\xff" + art)
            for value in data[i:i + 3]:
                self.assertAlmostEqual(value / 255, 0.6375, delta=1 / 255)

    def test_direct_glyph_coverage(self):
        def overlap(pixel, start, scale):
            # Intersect a screen pixel with the projected texel along one axis.
            lo = start * scale / 2
            return max(0, min(pixel + 1, lo + scale / 2) - max(pixel, lo))

        self.use("ctGlyph")
        for height in (256, 512, 1024):
            # Tagged 1x atlas and a single opaque texel in the 2x sheet.
            tex = texture(1024, bytes((254, 252, 249, 0)) * (1024 * height), height)
            GL.glTexSubImage2D(TEXTURE, 0, 383, height * 3 // 4 - 1, 2, 2, RGBA, UBYTE,
                               bytes((35, 174, 113, 219)) * 4)
            GL.glTexSubImage2D(TEXTURE, 0, 571, 54, 1, 1, RGBA, UBYTE, b"\xff" * 4)
            for scale in (1.01, 1.1, 1.25, 1.5, 1.75, 1.9, 2):
                with self.subTest(height=height, scale=scale):
                    n = int(PATCH * scale)
                    alpha = self.render(scale)[3::4]
                    for i, value in enumerate(alpha):
                        x = overlap(i % n, 571 - 560.25, scale)
                        y = overlap(i // n, 64.75 - 55, scale)
                        self.assertAlmostEqual(value / 255, x * y, delta=2 / 255)
            GL.glDeleteTextures(1, byref(tex))


if __name__ == "__main__":
    unittest.main(verbosity=2)
